-- One Claude Code process mirrored into a regular buffer.
--
-- Layout of the buffer:
--   [0, hist_n)        lines that scrolled off Claude's screen (the conversation)
--   [hist_n, end)      the live screen, with the prompt box rows replaced by the
--                      prompt text itself (the "shadow"), one buffer line per line
--
-- Only the prompt box lines are editable. Edits there are turned into keystrokes for
-- Claude; Claude's own changes to the prompt (history, completion, submit) are read
-- back from the screen whenever no keystrokes are in flight.
--
-- Only Neovim's own modes exist. Normal mode moves around and never sends a menu key.
-- Insert mode types: into the prompt box or, while Claude shows a dialog or menu
-- (permission prompts, /resume, /model), into that. A free text option that has the focus
-- becomes the editable region, exactly like the prompt box (one reached while picking is
-- passed over until asked for, see `park_field`). Anywhere else in a dialog each key
-- goes to Claude instead of the buffer. The mode is the user's: it never changes because
-- of something Claude shows.
local config = require('bureauless.config')
local vterm = require('bureauless.term')
local input = require('bureauless.input')
local keys = require('bureauless.keys')
local highlight = require('bureauless.highlight')
local panes = require('bureauless.panes')
local rewind = require('bureauless.rewind')

local api, uv = vim.api, vim.uv
local bit = require('bit')
local ns_hl = api.nvim_create_namespace('bureauless.hl')
local ns_link = api.nvim_create_namespace('bureauless.link')
local ns_prefix = api.nvim_create_namespace('bureauless.prefix')
local ns_dim = api.nvim_create_namespace('bureauless.dim')

local PREFIX_COLS = 2
-- How long after the last keystroke Claude's screen is compared with the buffer, how long
-- a difference must hold still before it is believed, and how long Claude gets to catch
-- up when the last thing sent was plain typing (which it has no reason to change).
local SETTLE_MS, STILL_MS, LAG_MS = 250, 100, 1500
-- A key such as the one for the prompt history may change Claude's prompt. Until it is read
-- back, what is typed stays in the buffer: for this long at most, and after an interrupt for
-- at least CANCEL_MS, since Claude takes a moment to put the canceled prompt back.
local HOLD_MAX_MS, CANCEL_MS = 2000, 500
-- The emulator gets GROW_ROWS more rows when the prompt box comes this close to its height:
-- what scrolls off its top could not be read back.
local GROW_ROWS, GROW_MAX, BOX_MARGIN = 50, 1000, 8
local REDRAW_MS = 1000 -- how long Claude may take to draw on a resized screen
local MOVE_MS = 10000 -- how soon after the picker of `/resume` Claude's exit may name another directory
local HINT_MS = 2500
local ECHO_MS = 2000 -- longest wait for typed text to show up before a key like <CR>
local PASTE_MS = 2000 -- a paste counts for the sync that follows it, never for later edits
-- The prompt box must stay gone this long before it counts as a dialog: it may only be a
-- frame caught mid-redraw.
local DIALOG_MS = 150
-- A dialog that opens while the user is typing ignores keys until a pause this long, unless
-- it came within OWN_MS of a /command. One without numbered options cannot be a permission
-- prompt, and some take a while to open, so those get longer.
local GUARD_MS, OWN_MS, OWN_PANEL_MS = 400, 1000, 5000
-- After `auto_insert` switches to insert mode for a dialog Claude opened by itself, keys
-- meant for normal mode must not answer it.
local MUTE_MS = 1000
-- While picking, a free text option is one more option: typing starts after this long on it,
-- or at once with one of TYPE_KEYS (or <CR>). A search field takes typing only after one.
local FIELD_MS = 1000
local TYPE_KEYS = 'aiAIoOcC'
-- On a free text option, what else moves the cursor it keeps of its own, as in normal mode.
local FIELD_MOTIONS = { h = 'h', l = 'l', w = 'w', b = 'b', e = 'e', W = 'W', B = 'B', E = 'E', ['^'] = '^',
  ['$'] = '$', [';'] = ';', [','] = ',', [keys.encode('<Home>')] = '0', [keys.encode('<End>')] = '$l' }
local FIND_KEYS = 'fFtT'
-- What else picking passes on: moves, <Tab> <S-Tab>, <Space>, option numbers, <CR>.
local PICK_KEYS = { ['\27[A'] = true, ['\27[B'] = true, ['\27[C'] = true, ['\27[D'] = true, ['\27[5~'] = true,
  ['\27[6~'] = true, ['\t'] = true, ['\27[Z'] = true, [' '] = true, ['\r'] = true }
local KEY_UP, KEY_DOWN = '\27[A', '\27[B'
-- Flags that already pick which conversation Claude opens.
local SESSION_FLAGS = { ['--resume'] = true, ['-r'] = true, ['--continue'] = true, ['-c'] = true,
  ['--session-id'] = true, ['--from-pr'] = true, ['--teleport'] = true }

local Session = {}
Session.__index = Session

local M = { by_buf = {} }

--- The directory and conversation id in `cd <dir> && claude --resume <id>`, the command Claude
--- gives for a conversation from another directory, if `text` is that and the directory exists.
local function moved_session(text)
  local dir, id = text:match('^%s*cd%s+(.-)%s*&&%s*claude%s*%-%-resume%s*([%w-]+)%s*$')
  -- only a conversation id: screen text must not slip a flag in
  if not (dir and id:find('^%x+%-%x+%-%x+%-%x+%-%x+$')) then return nil end
  if dir:find("^'.*'$") then
    dir = dir:sub(2, -2):gsub("'\\''", "'")
  elseif dir:find('^".*"$') then
    dir = dir:sub(2, -2):gsub('\\(.)', '%1')
  else
    dir = dir:gsub('\\(.)', '%1')
  end
  if vim.fn.isdirectory(dir) == 0 then return nil end
  return dir, id
end
M.moved_session = moved_session

-- Pastes from the terminal (<C-S-v>, a middle click) arrive through vim.paste: note them for
-- the session whose buffer takes them. Wrapped once, whatever the reloads. A paste that
-- landed in the prompt has its sync waiting; one that did not (the read-only conversation)
-- is forgotten, or the next edit typed, however much later, would go to Claude as a paste.
vim._bureauless_paste = vim._bureauless_paste or vim.paste
vim.paste = function(lines, phase)
  local s = M.by_buf[api.nvim_get_current_buf()]
  if s then
    s.pasted = uv.now()
    -- scheduled first: the paste throws where the buffer is read-only
    vim.schedule(function() if not s.dirty_edit then s.pasted = nil end end)
  end
  return vim._bureauless_paste(lines, phase)
end

local hide_cursor, airline -- defined further down

-- Claude's processes, by channel: where their output goes. Outside the modules, so a reload
-- finds them and the new code takes over a running Claude. Output that comes while nobody
-- takes it waits in `queue`.
local jobs = _G._bureauless_jobs or {}
_G._bureauless_jobs = jobs

--- Escape sequences that draw `screen` (from `handover()`) on an emulator of the same size.
local function redraw(screen)
  local out = { '\27[0m\27[H\27[2J' }
  local function color(c, base, bright, ext, sgr)
    if type(c) == 'number' then
      sgr[#sgr + 1] = tostring(c < 8 and base + c or bright + c - 8)
    elseif type(c) == 'string' then
      sgr[#sgr + 1] = ('%d;2;%d;%d;%d'):format(ext, tonumber(c:sub(2, 3), 16), tonumber(c:sub(4, 5), 16),
        tonumber(c:sub(6, 7), 16))
    end
  end
  for r, row in ipairs(screen.rows) do
    out[#out + 1] = ('\27[%d;1H'):format(r)
    for _, run in ipairs(row.runs) do
      local a, sgr = run[3], { '0' }
      color(a.fg, 30, 90, 38, sgr)
      color(a.bg, 40, 100, 48, sgr)
      for key, code in pairs({ bold = 1, dim = 2, italic = 3, underline = 4, reverse = 7, strikethrough = 9 }) do
        if a[key] then sgr[#sgr + 1] = tostring(code) end
      end
      out[#out + 1] = '\27[' .. table.concat(sgr, ';') .. 'm'
      if a.url then out[#out + 1] = '\27]8;;' .. a.url .. '\27\\' end
      out[#out + 1] = row.text:sub(run[1] + 1, run[2])
      if a.url then out[#out + 1] = '\27]8;;\27\\' end
    end
    -- text after the last run has no attributes
    local last = row.runs[#row.runs]
    out[#out + 1] = '\27[0m' .. row.text:sub((last and last[2] or 0) + 1)
  end
  out[#out + 1] = ('\27[0m\27[%d;%dH'):format(screen.cursor[1] + 1, screen.cursor[2] + 1)
  out[#out + 1] = screen.cursor_visible and '\27[?25h' or '\27[?25l'
  if screen.title then out[#out + 1] = '\27]0;' .. screen.title .. '\7' end
  return table.concat(out)
end

local function termcodes(s) return api.nvim_replace_termcodes(s, true, false, true) end

local function uuid()
  local b = { uv.random(16):byte(1, 16) }
  b[7], b[9] = bit.bor(bit.band(b[7], 0x0f), 0x40), bit.bor(bit.band(b[9], 0x3f), 0x80)
  return ('%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x'):format(unpack(b))
end

-- Session lifecycle ---------------------------------------------------------------

--- @param prev integer? buffer to go back to when the session is closed (default: the one shown now)
--- @param cwd string? directory Claude runs in (default: Neovim's)
--- @param job table? a running Claude to take over, from `Session:handover()`, instead of starting one
function M.open(args, prev, cwd, job)
  local err = vterm.check()
  if err then
    vim.notify('bureauless: ' .. err, vim.log.levels.ERROR)
    return
  end
  local opts = config.options
  args = vim.deepcopy(args or {})
  local self = setmetatable({
    opts = opts, hist_n = 0, hist = {}, hist_hl = {}, live = {}, name = '', pending_sb = {}, queue = {}, last_send = 0,
    fields = {}, saved = {}, typed = {}, undos = {}, dialog_typed = '', region_key = 'prompt',
    waiting = {}, shadow = '', claude_cur = 0, lkl = 0, dirty_edit = false, args = args,
    sent = {}, extra_rows = opts.fullscreen and opts.fullscreen_rows or 0, cwd = cwd or vim.fn.getcwd(),
  }, Session)
  -- A known session id lets `:BL /reload!` reopen the same conversation.
  if job then
    self.args, self.session_id, self.prompted, self.ready = job.args, job.session_id, job.prompted, job.ready
    self.extra_rows, self.shadow = job.extra_rows or 0, job.shadow or ''
  elseif vim.iter(args):any(function(a) return SESSION_FLAGS[a:match('^[^=]*')] end) then
    self.prompted = true -- an earlier conversation: a prompt from the command line starts a new one
  else
    self.session_id = uuid()
    args = vim.list_extend({ '--session-id', self.session_id }, args)
  end
  -- `--resume` without an id opens a picker, asked for like a panel
  for i, a in ipairs(args) do
    local picks = a == '--resume' or a == '-r'
    if picks and (not args[i + 1] or args[i + 1]:find('^%-')) then self.expect_dialog = true end
  end

  self.buf = api.nvim_create_buf(true, true)
  M.by_buf[self.buf] = self
  local bo = vim.bo[self.buf]
  bo.bufhidden, bo.swapfile, bo.undolevels = 'hide', false, -1
  bo.textwidth, bo.formatoptions, bo.autoindent = 0, '', false -- the prompt holds exactly what was typed
  bo.expandtab = true -- Claude takes no tabs: `>` and <C-t> indent with blanks
  -- Completion plugins would mix their suggestions into the prompt, and Copilot would
  -- receive the conversation.
  vim.b[self.buf].copilot_enabled = false
  vim.b[self.buf].airline_whitespace_checks = {} -- this is not a file to keep tidy
  self:set_name('Bureauless')
  local win = api.nvim_get_current_win()
  self.prev = prev or api.nvim_win_get_buf(win)
  api.nvim_win_set_buf(win, self.buf)
  self:setup_window(win)
  bo.filetype = 'bureauless'
  self:show_status()
  airline()

  local rows, cols = self:size(win)
  self.vt = vterm.new({
    rows = rows, cols = cols,
    on_output = function(s) if self.chan then vim.fn.chansend(self.chan, s) end end,
    on_scrollback = function(line) self.pending_sb[#self.pending_sb + 1] = line end,
    on_clear = function() self.clear_hist, self.pending_sb = true, {} end,
    -- Without a clipboard tool Claude copies through the terminal: Neovim's clipboard takes it.
    -- Control characters other than tab and newline are dropped, so a paste cannot carry
    -- escapes, and each write is announced, so one nobody asked for does not go unnoticed.
    on_clipboard = function(b64)
      local ok, text = pcall(vim.base64.decode, b64)
      if not ok then return end
      text = text:gsub('\r\n', '\n'):gsub('[%z\1-\8\11-\31\127]', ''):gsub('\194[\128-\159]', '')
      if moved_session(text) then return end -- the command for another directory: run here instead
      vim.schedule(function()
        if pcall(vim.fn.setreg, vim.fn.has('clipboard') == 1 and '+' or '"', text) then
          pcall(vim.notify, ('bureauless: Claude copied %d characters'):format(vim.fn.strchars(text)))
        end
      end)
    end,
  })

  -- The native cursor shows where Claude's text cursor is, and whether a text field has the
  -- focus at all. By default Claude hides it and paints a block of its own into the text.
  local env = vim.tbl_extend('force', { TERM = 'xterm-256color', COLORTERM = 'truecolor',
    CLAUDE_CODE_NATIVE_CURSOR = '1' }, opts.env)
  if opts.editor and not opts.env.EDITOR and not opts.env.VISUAL then
    env.EDITOR = require('bureauless.editor').command()
    env.VISUAL, env.BUREAULESS_BUF = env.EDITOR, tostring(self.buf)
  end
  -- Claude marks where each redraw starts and ends, but not inside tmux. It is not: its
  -- terminal is this plugin.
  if not opts.env.TMUX then env.TMUX = '' end
  if opts.fullscreen then
    -- set, not left out: a Claude started from inside another one would inherit its '1'
    env.CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN, env.CLAUDE_CODE_NO_FLICKER = '0', '1'
  elseif opts.full_history then
    env.CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN = '1'
  end
  local to = function(data) if not self.destroyed then self:feed(data) end end
  local exit = function(code) vim.schedule(function() self:on_exit(code) end) end
  local chan = job and job.chan
  if chan then
    local j = jobs[chan]
    -- the screen and the history as they were, then what Claude wrote meanwhile
    self.hist, self.hist_hl, self.hist_n, self.hist_damaged = job.hist, job.hist_hl, #job.hist, true
    if job.screen.rows[1] and #job.screen.rows == rows and self.vt.cols == cols then
      self.vt:write(redraw(job.screen))
    end
    j.to, j.exit = to, exit
    for _, data in ipairs(j.queue) do to(data) end
    j.queue = {}
    if j.code then exit(j.code) end
    pcall(vim.fn.jobresize, chan, cols, rows) -- the window may have changed meanwhile
    vim.schedule(function() if not self.destroyed then self:flush() end end)
  else
    local cmd = vim.list_extend(vim.deepcopy(opts.cmd), args)
    local ok
    ok, chan = pcall(vim.fn.jobstart, cmd, {
      pty = true, width = cols, height = rows, env = env, cwd = self.cwd,
      on_stdout = function(c, data)
        local j = jobs[c]
        if not j then return end
        data = table.concat(data, '\n')
        if j.to then j.to(data) else j.queue[#j.queue + 1] = data end
      end,
      on_exit = function(c, code)
        local j = jobs[c]
        if not j then return end
        j.code = code
        if j.exit then j.exit(code) end
      end,
    })
    if not ok or chan <= 0 then
      vim.notify('bureauless: failed to start ' .. table.concat(cmd, ' '), vim.log.levels.ERROR)
      return
    end
    jobs[chan] = { to = to, exit = exit, queue = {} }
  end
  self.chan = chan
  -- The pid of the Claude process this buffer shows, for other tools. Not `terminal_job_pid`,
  -- which plugins take to mean a real :terminal.
  vim.b[self.buf].bureauless_job_pid = vim.fn.jobpid(chan)

  self:attach()
  self:keymaps()
  if opts.split then panes.attach(self, win) end
  return self
end

--- Names the buffer, with a number added when another one has that name.
function Session:set_name(name)
  local old = api.nvim_buf_get_name(self.buf)
  local n = 1
  while not pcall(api.nvim_buf_set_name, self.buf, n == 1 and name or name .. ' ' .. n) and n < 100 do n = n + 1 end
  -- Neovim keeps the old name as an empty, unlisted buffer
  if old == '' then return end
  for _, b in ipairs(api.nvim_list_bufs()) do
    if b ~= self.buf and api.nvim_buf_get_name(b) == old and not api.nvim_buf_is_loaded(b) then
      pcall(api.nvim_buf_delete, b, { force = true })
    end
  end
end

--- Shows the session's name in the buffer's. Claude puts it in the window title, after a
--- symbol for its state.
function Session:update_name()
  if self.vt.title == self.title then return end
  self.title = self.vt.title
  local name = self.title:gsub('^[\194-\244][\128-\191]* ', ''):gsub('/', '-')
  name = name == 'Claude Code' and '' or vim.trim(name)
  if name == self.name then return end
  self.name = name
  vim.schedule(function()
    if self.destroyed or not api.nvim_buf_is_valid(self.buf) then return end
    self:set_name(name == '' and 'Bureauless' or 'Bureauless | ' .. name)
    self:show_status()
    if #api.nvim_list_uis() > 0 then vim.cmd.redrawstatus() end -- crashes without a screen
  end)
end

-- Claude's window title starts with one of these while it works.
local TITLE_BUSY = { ['◐'] = true, ['◑'] = true, ['◒'] = true, ['◓'] = true }

--- Whether quitting now would cut something off. While a dialog hides Claude's footer, what
--- it said last counts: a permission prompt is part of a reply.
function Session:working()
  return not self.exited and not self.destroyed
    and (self.busy or TITLE_BUSY[self.vt.title:match('^[\194-\244][\128-\191]*')] or false)
end

local WORKING = 'Claude is still working: :qa! stops it and quits'

--- Neovim does not quit while a buffer has unsaved changes, so this one claims to have some,
--- only for as long as the quit command takes.
function Session:guard_quit()
  if not self:working() then return end
  local alone = not vim.iter(api.nvim_list_bufs()):any(function(b)
    return vim.bo[b].modified and (vim.bo[b].buftype == '' or vim.bo[b].buftype == 'acwrite')
  end)
  local bo, before = vim.bo[self.buf], vim.v.errmsg
  bo.buftype, bo.modified, vim.v.errmsg = 'acwrite', true, ''
  vim.schedule(function()
    if api.nvim_buf_is_valid(self.buf) then bo.modified, bo.buftype = false, 'nofile' end
  end)
  local function explain()
    if vim.v.errmsg == '' then -- not refused: it only closed a window
      vim.v.errmsg = before
    elseif alone then
      vim.cmd.redraw()
      api.nvim_echo({ { vim.fn.strcharpart(WORKING, 0, vim.v.echospace), 'WarningMsg' } }, false, {})
    end
  end
  -- Neovim's message comes with a "Press ENTER" prompt, which would also wipe ours. A timer
  -- can answer it. Messages about other unsaved buffers are left alone.
  local timer = assert(uv.new_timer())
  timer:start(20, 20, function()
    if api.nvim_get_mode().mode == 'r' then
      if alone then api.nvim_input('<CR>') end
      return
    end
    timer:close()
    vim.schedule(explain)
  end)
end

function Session:size(win)
  local info = vim.fn.getwininfo(win)[1]
  return math.max(panes.height(self) or api.nvim_win_get_height(win), 5) + self.extra_rows,
    math.max(api.nvim_win_get_width(win) - info.textoff, 20)
end

function Session:setup_window(win)
  local wo = vim.wo[win][0]
  wo.number, wo.relativenumber, wo.signcolumn, wo.foldcolumn = false, false, 'no', '0'
  wo.list, wo.spell, wo.wrap, wo.statuscolumn = false, false, true, ''
  wo.scrolloff = 0 -- would pull the view away from the bottom when the cursor is high up
  -- rows past a short conversation stay blank, as in a terminal
  if not wo.fillchars:find('eob:') then wo.fillchars = (wo.fillchars == '' and '' or wo.fillchars .. ',') .. 'eob: ' end
  -- Neovim's own status line names the buffer: the session's name and where it runs instead
  -- (status line plugins have theirs, and the conversation's window has only its rule)
  if vim.go.statusline == api.nvim_get_option_info2('statusline', {}).default and win ~= self.log_win then
    wo.statusline = ' %{get(b:, "bureauless_name", "")}%= %{get(b:, "bureauless_place", "")} '
  end
end

--- Top line that puts the end of the buffer on the last row of the window.
local function bottom_top(win)
  local h, n = api.nvim_win_get_height(win), api.nvim_buf_line_count(api.nvim_win_get_buf(win))
  local top = math.max(1, n - h + 1)
  while top < n and api.nvim_win_text_height(win, { start_row = top - 1 }).all > h do top = top + 1 end
  return top
end

local function set_top(win, top)
  api.nvim_win_call(win, function() vim.fn.winrestview({ topline = top, skipcol = 0 }) end)
end

--- Undoes scrolling past the end of the buffer, as a terminal does not allow it.
function Session:pin(win)
  local top = bottom_top(win)
  if vim.fn.getwininfo(win)[1].topline > top then set_top(win, top) end
end

function Session:win()
  if panes.active(self) then
    local cur = api.nvim_get_current_win()
    return (cur == self.log_win or cur == self.box_win) and cur or self.box_win
  end
  local cur = api.nvim_get_current_win()
  if api.nvim_win_get_buf(cur) == self.buf then return cur end
  return vim.fn.win_findbuf(self.buf)[1]
end

function Session:on_exit(code)
  self.exited = true
  if not api.nvim_buf_is_valid(self.buf) then return end
  vim.b[self.buf].bureauless_job_pid = nil
  self:flush()
  if self:follow_move() then return end
  if code == 0 and self.ready and self:show_background() then return end
  if code == 0 and self.opts.close_on_exit and self.ready then return self:close() end
  self.rendering = true
  vim.bo[self.buf].modifiable = true
  api.nvim_buf_set_lines(self.buf, -1, -1, false, { '', ('[claude exited with code %d]'):format(code) })
  vim.bo[self.buf].modifiable = false
  self.rendering = false
end

--- After `/background` Claude leaves its process and prints how to come back to it. That
--- output replaces the buffer, in a plain one where Enter copies `claude attach <id>` to
--- the clipboard and closes it. Returns false when the last screen is not that output.
function Session:show_background()
  local rows, first, id = {}, nil, nil
  for r = 0, self.vt.rows - 1 do
    rows[#rows + 1] = self.vt:row(r).text:gsub('%s+$', '')
    first = first or (rows[#rows]:find('Moving to the background', 1, true) and #rows)
    id = id or rows[#rows]:match('claude attach (%x+)')
  end
  if not (id and first) then return false end
  while rows[#rows] == '' do rows[#rows] = nil end
  local cmd = 'claude attach ' .. id
  local lines = vim.list_extend(vim.list_slice(rows, first), { '', ('Enter: close and copy "%s"'):format(cmd) })
  local buf, prev = api.nvim_create_buf(false, true), self.prev
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable, vim.bo[buf].bufhidden = false, 'wipe'
  vim.keymap.set('n', '<CR>', function()
    pcall(vim.fn.setreg, vim.fn.has('clipboard') == 1 and '+' or '"', cmd)
    if not (prev and api.nvim_buf_is_valid(prev)) then prev = api.nvim_create_buf(true, false) end
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do api.nvim_win_set_buf(win, prev) end
    pcall(api.nvim_buf_delete, buf, { force = true })
    pcall(vim.notify, 'Copied: ' .. cmd)
  end, { buffer = buf, desc = 'Close and copy ' .. cmd })
  self.prev = buf -- close() puts it in every window that showed Claude
  self:close()
  return true
end

--- Arguments that start Claude on this session's current conversation: the one it
--- runs now (Claude records it per process, and it changes on /resume), else the id
--- it was started with. Without a saved conversation, the original arguments.
--- `args` without those that pick a conversation.
local function fresh_args(a)
  local out, i = {}, 1
  while i <= #a do
    if SESSION_FLAGS[a[i]] then
      -- drop the flag and its value, if it has one
      if a[i] ~= '-c' and a[i] ~= '--continue' and a[i + 1] and not a[i + 1]:find('^%-') then i = i + 1 end
    elseif not SESSION_FLAGS[a[i]:match('^[^=]*')] then
      out[#out + 1] = a[i]
    end
    i = i + 1
  end
  return out
end

function Session:resume_args()
  local id = self.session_id
  local dir = self.opts.env.CLAUDE_CONFIG_DIR or vim.env.CLAUDE_CONFIG_DIR or (vim.env.HOME .. '/.claude')
  pcall(function()
    local f = ('%s/sessions/%d.json'):format(dir, vim.fn.jobpid(self.chan))
    id = vim.json.decode(table.concat(vim.fn.readfile(f), '\n')).sessionId or id
  end)
  if not id or #vim.fn.glob(vim.fn.fnameescape(dir) .. '/projects/*/' .. id .. '.jsonl', false, true) == 0 then
    return self.args
  end
  return vim.list_extend(fresh_args(self.args), { '--resume', id })
end

--- After a conversation from another directory is picked in `/resume`, Claude prints the
--- command that resumes it there: it exits when the picker was the one it started with, or goes
--- on with the conversation it had. The session runs that command instead, in the same window.
--- Returns true when it does.
function Session:follow_move()
  if self.moving then return true end
  -- only right after the picker of `/resume`, with its message on the screen
  if not (self.picker_at and uv.now() - self.picker_at < MOVE_MS) then return false end
  local rows = {}
  for r = 0, self.vt.rows - 1 do rows[#rows + 1] = self.vt:row(r).text end
  local text = table.concat(rows, '\n')
  if not text:find('This session is from a different directory.', 1, true) then return false end
  -- the command may be wrapped over several rows
  local dir, id = moved_session((text:match('To resume, run:(.*)') or ''):gsub('%(Command.*', ''):gsub('\n', ''))
  -- and only one that is saved for that directory: the text alone does not start anything
  local home = self.opts.env.CLAUDE_CONFIG_DIR or vim.env.CLAUDE_CONFIG_DIR or (vim.env.HOME .. '/.claude')
  local real = dir and vim.uv.fs_realpath(dir)
  if not (real and vim.uv.fs_stat(('%s/projects/%s/%s.jsonl'):format(home, real:gsub('[^%w]', '-'), id))) then
    return false
  end
  self.moving = true
  local t = { buf = self.buf, win = self:win(), prev = self.prev, cwd = real,
    args = vim.list_extend(fresh_args(self.args), { '--resume', id }) }
  vim.schedule(function() M.reopen(t) end) -- not from inside a redraw
  return true
end

--- The prompt typed so far, even while a dialog hides the prompt box.
function Session:draft()
  if self.region_key == 'prompt' then return self.shadow end
  return (self.saved.prompt or {})[1] or ''
end

--- What a session started by other code needs to take over this one's running Claude, or nil
--- when it cannot (Claude has exited, or was started before Claude's output could be handed on).
--- Its screen goes along, as Claude never draws what it printed before again, and the history.
function Session:handover()
  local j = self.chan and jobs[self.chan]
  if self.exited or not j or j.code then return end
  pcall(self.apply_history, self) -- lines that scrolled off since the last redraw
  local rows = {}
  for r = 0, self.vt.rows - 1 do rows[r + 1] = self.vt:row(r) end
  return { chan = self.chan, args = self.args, session_id = self.session_id, prompted = self.prompted,
    ready = self.ready, extra_rows = self.extra_rows, hist = self.hist, hist_hl = self.hist_hl,
    shadow = self.shadow,
    screen = { rows = rows, cursor = { self.vt:cursor() }, cursor_visible = self.vt.cursor_visible,
      title = self.vt.title } }
end

--- Starts a session in the window of an old one, which goes first so the new one can take
--- its name. `t`: { buf, win, args, prev, cwd, draft, job }; the draft is typed into its prompt,
--- and `job`, from `Session:handover()`, is a running Claude the new one takes over.
function M.reopen(t)
  local old = M.by_buf[t.buf]
  if old then old:destroy() end
  if not (t.win and api.nvim_win_is_valid(t.win)) then
    if t.job then -- nobody takes it over
      jobs[t.job.chan] = nil
      pcall(vim.fn.jobstop, t.job.chan)
    end
    return pcall(api.nvim_buf_delete, t.buf, { force = true })
  end
  api.nvim_win_call(t.win, function()
    local tmp = api.nvim_create_buf(false, true)
    vim.bo[tmp].bufhidden = 'wipe'
    api.nvim_win_set_buf(t.win, tmp)
    pcall(api.nvim_buf_delete, t.buf, { force = true })
    local new = M.open(t.args, t.prev, t.cwd, t.job)
    if new and not t.job and (t.draft or '') ~= '' then new.restore = t.draft end
  end)
end

--- What the status line shows for a session: its name, and where it runs.
function M.status(self)
  return { left = self.name ~= '' and self.name or 'Claude Code',
    right = 'Bureauless @ ' .. vim.fn.fnamemodify(self.cwd, ':~') }
end

--- Keeps the status line's parts in buffer variables, `b:bureauless_name` and
--- `b:bureauless_place`, for any status line to show.
function Session:show_status()
  local st = M.status(self)
  vim.b[self.buf].bureauless_name, vim.b[self.buf].bureauless_place = st.left, st.right
end

--- vim-airline builds its sections anew for each window it draws: in a session's, the name
--- goes on the left and where it runs on the right, in place of the buffer and file type.
function M.airline_sections(_, ctx)
  if M.by_buf[ctx.bufnr] then
    local win = vim.fn.win_getid(ctx.winnr)
    vim.w[win].airline_section_c = '%{get(b:, "bureauless_name", "")}'
    vim.w[win].airline_section_x = '%{get(b:, "bureauless_place", "")}'
  end
  return 0
end

-- Once, whatever the reloads: airline keeps what it is given.
airline = function()
  if vim.g.bureauless_airline or not vim.g.loaded_airline then return end
  vim.g.bureauless_airline = true
  local function sections(b, c) return require('bureauless.session').airline_sections(b, c) end
  vim.fn['airline#add_statusline_funcref'](sections)
  vim.fn['airline#add_inactive_statusline_funcref'](sections)
end

--- Ends Claude and removes the buffer. Windows that showed it go back to the buffer from
--- before, or to an empty one.
function Session:close()
  if not api.nvim_buf_is_valid(self.buf) then return self:destroy() end
  local prev = self.prev
  if not (prev and api.nvim_buf_is_valid(prev) and prev ~= self.buf) then prev = nil end
  if not prev then prev = api.nvim_create_buf(true, false) end
  local empty = api.nvim_buf_get_name(prev) == '' and vim.bo[prev].buftype == '' and not vim.bo[prev].modified
  if api.nvim_get_current_buf() == self.buf then vim.cmd.stopinsert() end
  panes.detach(self)
  local wins = vim.fn.win_findbuf(self.buf)
  for _, win in ipairs(wins) do api.nvim_win_set_buf(win, prev) end
  self:destroy()
  pcall(api.nvim_buf_delete, self.buf, { force = true })
  if not self.opts.on_close then return end
  for _, win in ipairs(wins) do
    if api.nvim_win_is_valid(win) then
      api.nvim_win_call(win, function() self.opts.on_close(win, empty) end)
    end
  end
end

--- @param keep boolean? leave Claude running, its output waiting for whoever takes it over
function Session:destroy(keep)
  if self.destroyed then return end
  self.destroyed = true
  hide_cursor(false)
  local j = self.chan and jobs[self.chan]
  if keep and j then
    j.to, j.exit = nil, nil
  else
    if self.chan then jobs[self.chan] = nil end
    if self.chan and not self.exited then pcall(vim.fn.jobstop, self.chan) end
  end
  if self.vt then self.vt:close() end
  panes.close_head(self)
  if self.head_buf then pcall(api.nvim_buf_delete, self.head_buf, { force = true }) end
  pcall(api.nvim_del_augroup_by_id, self.augroup)
  M.by_buf[self.buf] = nil
end

-- Rendering ------------------------------------------------------------------------

-- Claude wraps each redraw in these, so a terminal never shows half of one.
local FRAME_START, FRAME_END = '\27[?2026h', '\27[?2026l'
local FRAME_MAX_MS = 200 -- a frame open for longer is shown as it is

-- What `:BL /debug` keeps of the traffic: the last bytes of output and keys sent.
local LOG_BYTES, LOG_KEYS = 200000, 300

--- Remembers recent output for `:BL /debug`, dropping the oldest beyond LOG_BYTES.
function Session:log_output(data)
  local log = self.out_log or { size = 0 }
  self.out_log = log
  log[#log + 1] = data
  log.size = log.size + #data
  while log.size > LOG_BYTES and #log > 1 do
    log.size = log.size - #table.remove(log, 1)
  end
end

--- Passes output to the emulator, stopping after each finished frame to show it.
function Session:feed(data)
  self:log_output(data)
  data = (self.partial or '') .. data
  -- a marker cut in two by the read waits for its other half
  local cut = data:match('\27%[?%??2?0?2?6?$') or ''
  self.partial = cut
  data = data:sub(1, #data - #cut)
  if cut ~= '' then
    vim.defer_fn(function()
      if self.partial == cut and not self.destroyed then
        self.partial = ''
        self.vt:write(cut)
        self:schedule_flush()
      end
    end, 50)
  end
  local from = 1
  while true do
    local _, stop = data:find(FRAME_END, from, true)
    local part = data:sub(from, stop or #data)
    if part:find(FRAME_START, 1, true) then self.frame_since = self.frame_since or uv.now() end
    -- A jump to the top: Claude erases every row and draws all again, which brings back lines
    -- that had scrolled off, as on a taller screen. The older copy goes.
    if not self.grown and not self.vt.altscreen and part:find('\27%[1?;?1?H') then
      self.grown = { at = uv.now(), hist_n = self.hist_n + #self.pending_sb }
    end
    self.vt:write(part)
    if not stop then break end
    self.frame_since = nil
    from = stop + 1
    if uv.now() - (self.flushed_at or 0) >= self.opts.redraw_interval then
      if api.nvim_buf_is_valid(self.buf) then self:flush() end
    else
      self:schedule_flush()
    end
  end
  if not self.frame_since then self:schedule_flush() end
end

--- Whether the emulator holds a redraw that is not finished yet.
function Session:mid_frame()
  return self.frame_since ~= nil and uv.now() - self.frame_since < FRAME_MAX_MS
end

function Session:schedule_flush()
  if self.flush_pending then return end
  self.flush_pending = true
  vim.defer_fn(function()
    self.flush_pending = false
    if api.nvim_buf_is_valid(self.buf) then self:flush() end
  end, self.opts.redraw_interval)
end

local function line_sig(line)
  local t = { line.text }
  for _, run in ipairs(line.runs or {}) do
    t[#t + 1] = ('%d:%d:%s:%s'):format(run[1], run[2], highlight.group(run[3]) or '', run[3].url or '')
  end
  return table.concat(t, '\0')
end

--- A line's highlights and links as one string, the form the history keeps them in: the
--- garbage collector never looks inside a string, so a long history costs it nothing.
local function pack(runs)
  local out = {}
  for _, run in ipairs(runs or {}) do
    local group, url = highlight.group(run[3]), run[3].url
    if group or url then out[#out + 1] = ('%d\0%d\0%s\0%s\1'):format(run[1], run[2], group or '', url or '') end
  end
  return table.concat(out)
end

--- Puts the highlights and links of `pack` on a buffer row.
function Session:paint_packed(row, packed)
  for s, e, group, url in packed:gmatch('(%d+)%z(%d+)%z([^%z]*)%z([^\1]*)\1') do
    s, e = tonumber(s), tonumber(e)
    if group ~= '' then api.nvim_buf_set_extmark(self.buf, ns_hl, row, s, { end_col = e, hl_group = group }) end
    if url ~= '' then api.nvim_buf_set_extmark(self.buf, ns_link, row, s, { end_col = e, url = url }) end
  end
end

function Session:paint(row, line)
  self:paint_packed(row, pack(line.runs))
  if line.prefix then
    api.nvim_buf_set_extmark(self.buf, ns_prefix, row, 0, {
      virt_text = line.prefix, virt_text_pos = 'inline', right_gravity = false,
    })
  end
  if line.placeholder then
    api.nvim_buf_set_extmark(self.buf, ns_prefix, row, 0, {
      virt_text = { { line.placeholder, 'Comment' } }, virt_text_pos = 'eol',
    })
  end
end

local function clear(buf, first, last)
  for _, ns in ipairs({ ns_hl, ns_link, ns_prefix }) do api.nvim_buf_clear_namespace(buf, ns, first, last) end
end

--- A copy of a screen row with the three bytes at `at` ("esc") replaced by `key`.
local function rekey(line, at, key, len)
  len = len or 3
  local grow, text = #key - len, line.text
  local tail = text:sub(at + len)
  if tail:find(' │$') then tail = tail:gsub((' '):rep(math.max(grow, 0)) .. '│$', '│') end -- keep the border in place
  local runs = {}
  for i, run in ipairs(line.runs or {}) do
    local past = at + len - 1
    runs[i] = { run[1] >= past and run[1] + grow or run[1], run[2] >= past and run[2] + grow or run[2], run[3] }
  end
  text = text:sub(1, at - 1) .. key .. tail
  for _, run in ipairs(runs) do run[1], run[2] = math.min(run[1], #text), math.min(run[2], #text) end
  return { text = text, runs = runs, col_bytes = line.col_bytes }
end

--- Strips the prefix columns of the prompt box or field from a screen row.
local function strip(line, prefix)
  local b = line.col_bytes[prefix] or #line.text
  return line.text:sub(b + 1)
end

--- A dialog's identity without the parts that change while it is being used: check marks
--- and counters.
local function dialog_name(id)
  return (input.without_checks(id:gsub('%b()', '')):gsub(' $', ''))
end

--- What is editable on Claude's screen: the prompt box, or the focused free text option
--- of a dialog. An option's text starts where the cursor was when it was seen empty (only a
--- placeholder after it), or where what was just typed into the dialog starts (a letter
--- typed on another option moves there). A label before that ("Yes, ") is not editable.
function Session:locate(texts, crow, ccol)
  local vt = self.vt
  -- A prompt taller than the screen has its top scrolled off.
  local tall = vt.cursor_visible and self.region and not self.region.field
  local reg = input.find_region(texts, crow, vt.cols, tall)
  if reg then
    reg.prefix, reg.key = PREFIX_COLS, 'prompt'
    return reg
  end
  if not (self.dialog and vt.cursor_visible) then return nil end
  local id = input.dialog_id(texts, vt.cols)
  if not id then return nil end
  local name = dialog_name(id)
  local known = self.fields[name] or {}
  reg = input.find_field(texts, crow, ccol, known)
  if not reg then return nil end
  if not known[reg.num] then
    if crow ~= reg.first then return nil end
    local row, typed = texts[crow + 1], self.dialog_typed
    local before = vim.fn.strcharpart(row, reg.prefix, ccol - reg.prefix)
    local start = (vt:cell_dim(crow, ccol) or not vim.fn.strcharpart(row, ccol):find('%S')) and ccol
    -- after typing, only once all of it is drawn
    if typed ~= '' then start = vim.endswith(before, typed) and ccol - vim.fn.strchars(typed) or nil end
    if not start then return nil end
    known[reg.num], reg.prefix = start, start
    self.fields[name] = known
  end
  reg.field, reg.id, reg.key = true, id, name .. reg.num
  return reg
end

--- Where in the buffer the cursor that free text option `reg` keeps stands, while the option
--- shows as Claude draws it. Only non-blank characters are counted, as wrapping hides blanks.
function Session:field_place(reg, texts, live_row)
  local saved = self.saved[reg.key]
  local before = saved and vim.fn.strcharpart(saved[1], 0, saved[3]) or ''
  local n, blanks = input.len((before:gsub('%s', ''))), #before:match('%s*$')
  for r = reg.first, reg.last do
    local col = reg.prefix
    for ch in vim.fn.strcharpart(texts[r + 1], reg.prefix):gmatch('[%z\1-\127\194-\244][\128-\191]*') do
      if n == 0 then break end
      if ch:find('%S') then n = n - 1 end
      col = col + 1
    end
    if (n == 0 or r == reg.last) and live_row[r] then
      local line = self.live[live_row[r] + 1].text
      return { self.hist_n + live_row[r] + 1, #vim.fn.strcharpart(line, 0, col + blanks) }
    end
  end
end

--- Dims what is not being worked on in a question: the other options while typing into its free
--- text option, or else the text such an option holds.
function Session:dim(texts, live_row)
  api.nvim_buf_clear_namespace(self.buf, ns_dim, self.hist_n, -1)
  if not self.dialog then return end
  local h, cols, region = self.hist_n, self.vt.cols, self.region
  local function mark(r, col) -- screen row `r`, from character `col` on
    local i = live_row[r]
    if not i or region and h + i >= region.start and h + i < region.start + region.count then return end
    local line = self.live[i + 1].text
    local from = #vim.fn.strcharpart(line, 0, col)
    if from < #line then
      api.nvim_buf_set_extmark(self.buf, ns_dim, h + i, from, { end_col = #line, hl_group = 'BureaulessDim',
        priority = 4200 })
    end
  end
  local top = input.dialog_rule(texts, cols)
  if not top then return end
  if region and region.field then -- the other options, not the question or the tabs above it
    for r = top, #texts - 1 do
      local head = (texts[r + 1]:gsub('^%s*❯', ' ', 1)):match('^%s*%d+%.%s')
      if head then
        local first, last = input.option_rows(texts, head:match('%d+'), #head, r)
        for q = first, last do mark(q, 0) end
      end
    end
    return
  end
  local id = input.dialog_id(texts, cols)
  local name = id and dialog_name(id)
  for num, prefix in pairs(name and self.fields[name] or {}) do
    local saved = self.saved[name .. num]
    if saved and saved[1] ~= '' then
      local first, last = input.option_rows(texts, num, prefix, top)
      for r = first or 1, first and last or 0 do mark(r, prefix) end
    end
  end
end

--- The argument hint Claude shows after a command ("/model [model]"), which nobody typed. It
--- has a color; typed arguments have none. Returns the text before it, with the prefix.
local function arg_hint(reg, row)
  if reg.key ~= 'prompt' then return nil end
  local head, run = row.text:match('^❯[^/%w]*/%S+ '), row.runs[#row.runs]
  if head and run and run[1] == #head and next(run[3]) and row.text:find('^[%[<]', #head + 1) then
    return head, row.text:sub(#head + 1)
  end
end

--- Text and cursor of the prompt box or field as Claude's screen shows them.
function Session:read_screen(reg, rows, crow, ccol)
  local stripped = {}
  for r = reg.first, reg.last do stripped[#stripped + 1] = strip(rows[r + 1], reg.prefix) end
  if self.vt:cell_dim(reg.first, reg.prefix) then return '', '' end -- dim placeholder
  local head = arg_hint(reg, rows[reg.first + 1])
  if head then stripped = { strip({ text = head, col_bytes = rows[reg.first + 1].col_bytes }, reg.prefix) } end
  local text = input.read_text(stripped, self.vt.cols - reg.prefix)
  if crow < reg.first or crow > reg.last then return text, nil end
  local before = vim.list_slice(stripped, 1, crow - reg.first)
  local line = rows[crow + 1]
  local from, to = line.col_bytes[reg.prefix] or #line.text, line.col_bytes[ccol] or #line.text
  before[#before + 1] = line.text:sub(from + 1, to)
    .. (' '):rep(ccol - math.max(vim.fn.strdisplaywidth(line.text), reg.prefix))
  return text, table.concat(before, '\n')
end

--- Makes the prompt box or a dialog field the text being edited. Each keeps its own copy.
function Session:switch_region(reg, rows, crow, ccol)
  if self.region_key then
    self.saved[self.region_key] = { self.shadow, self.claude_cur, self.lkl }
  end
  self.region_key = reg and reg.key or nil
  self.seen, self.submitted = nil, nil
  if not reg then return end
  local saved = self.saved[reg.key]
  if saved then self.shadow, self.claude_cur, self.lkl = unpack(saved) end
  if not reg.field then return end
  local text, before = self:read_screen(reg, rows, crow, ccol)
  if not saved or text:gsub('%s', '') ~= self.shadow:gsub('%s', '') then
    self.shadow = text
  end
  self.claude_cur = input.screen_cursor(self.shadow, saved and self.claude_cur, before or text)
  -- typing goes on where it stopped, or at the start of a field never typed into
  self.lkl = saved and math.min(self.lkl, input.len(self.shadow)) or 0
  self.stale, self.dirty_edit = false, false
end

--- Looks again later: Claude may not draw anything more by itself.
function Session:recheck(ms)
  vim.defer_fn(function() if not self.destroyed then self:schedule_flush() end end, ms)
end

--- Compares the prompt on Claude's screen with the buffer's copy. The copy is what the
--- user typed, so it wins until the screen has clearly settled on something else: a
--- frame caught mid-redraw, or Claude being busy and drawing late, must not undo typing
--- or move the insertion point. Returns true when the text was taken over from Claude.
function Session:read_back(reg, rows, crow, ccol)
  if #self.queue > 0 or self.dirty_edit and not self.hold then return end
  if reg.cut then -- only part of the text is on the screen
    if self.extra_rows >= GROW_MAX or not self.opts.full_history then self:release() end
    return
  end
  local now = uv.now()
  local idle = now - self.last_send
  if idle < SETTLE_MS then return self:recheck(SETTLE_MS - idle + 10) end
  local text, before = self:read_screen(reg, rows, crow, ccol)
  local squeezed = text:gsub('%s', '')
  -- A prompt sent before is known exactly, which its wrapped rows do not tell. Blanks at its
  -- end only count if Claude's cursor is after them.
  local known = self.sent[squeezed]
  if known and before then
    local at_end = before:gsub('%s', '') == squeezed
    text = at_end and known:gsub('%s+$', '') .. before:match('%s*$') or known
  end
  local same = squeezed == self.shadow:gsub('%s', '')
  local cur = self.claude_cur
  if text == '' then
    cur = same and cur or 0
  elseif before then
    cur = input.screen_cursor(same and self.shadow or text, same and cur or nil, before)
  end
  if same and cur == self.claude_cur then
    if self.hold and self.hold.cancel and (idle < CANCEL_MS or self:working() and idle < HOLD_MAX_MS) then
      return self:recheck(STILL_MS)
    end
    self.stale, self.seen = false, nil
    self:release()
    return
  end
  -- Right after a submit Claude may still show the text it was sent.
  if self.submitted and squeezed == self.submitted and idle < LAG_MS then return self:recheck(STILL_MS) end
  local sig = ('%s\0%d\0%d'):format(text, crow, ccol)
  if sig ~= self.seen then self.seen, self.seen_at = sig, now end
  local folded = self.hold and self.hold.paste and input.folds(text) > input.folds(self.shadow)
  if idle < ((self.last_alone or folded) and SETTLE_MS or LAG_MS) or now - self.seen_at < STILL_MS then
    return self:recheck(STILL_MS)
  end
  self.claude_cur, self.stale, self.seen, self.submitted = cur, false, nil, nil
  local old, edited = self.shadow, self.hold and self.dirty_edit and self.edited
  self:release()
  if same then return end
  self.shadow, self.lkl = text, cur
  if edited then -- typed meanwhile: goes in where Claude's cursor is
    self.edited, self.lkl = input.merge(old, edited, text, cur, self.edited_at)
  end
  return true
end

--- Runs `fn`, which needs Claude to have the buffer's text, once that can be sent.
function Session:when_synced(fn)
  if self.hold then
    self.waiting[#self.waiting + 1] = fn
    return self:schedule_flush()
  end
  self:sync()
  fn()
end

--- Claude's prompt is known again: sends what was typed meanwhile.
function Session:release()
  if not self.hold then return end
  self.hold = nil
  local waiting = self.waiting
  self.waiting = {}
  vim.schedule(function()
    if self.destroyed or not api.nvim_buf_is_valid(self.buf) then return end
    self:sync()
    for _, fn in ipairs(waiting) do
      if self.region and not self.region.field then fn() end
    end
  end)
end

--- On a taller screen Claude also draws lines from before, which are in the history already,
--- and may push some of them into it again: drops the older ones. Returns true when it did.
function Session:drop_overlap(texts)
  if self.grown.sent then return self:drop_unsent(texts) end
  local before = math.min(self.grown.hist_n, self.hist_n)
  local drawn = {}
  for i = before + 1, self.hist_n do drawn[#drawn + 1] = self.hist[i] end
  vim.list_extend(drawn, texts)
  for n = math.min(before, #drawn), 1, -1 do
    local blank, i = true, 1
    while i <= n and self.hist[before - n + i] == drawn[i] do
      blank = blank and not drawn[i]:find('%S')
      i = i + 1
    end
    if i > n and not blank then
      api.nvim_buf_set_lines(self.buf, before - n, before, false, {})
      for k = before + 1, self.hist_n + n do self.hist[k - n], self.hist_hl[k - n] = self.hist[k], self.hist_hl[k] end
      self.hist_n = self.hist_n - n
      return true
    end
  end
end

--- A prompt sent, pushed into the history while Claude showed it, then interrupted and put
--- back in the box: Claude draws again what was above it. When the screen starts with the
--- rows before that prompt in the history, the prompt and what followed it there go, and so
--- does the older copy of those rows.
function Session:drop_unsent(texts)
  local e
  for i = self.hist_n, math.max(self.grown.sent, 0) + 1, -1 do
    if self.hist[i]:find('^❯ ') then e = i; break end
  end
  if not e then return false end
  local before = e - 1
  for n = math.min(before, #texts), 2, -1 do
    local blank, i = true, 1
    while i <= n and self.hist[before - n + i] == texts[i] do
      blank = blank and not texts[i]:find('%S')
      i = i + 1
    end
    if i > n and not blank then
      api.nvim_buf_set_lines(self.buf, before - n, self.hist_n, false, {})
      for k = before - n + 1, self.hist_n do self.hist[k], self.hist_hl[k] = nil, nil end
      self.hist_n = before - n
      return true
    end
  end
  return false
end

--- On a shorter screen Claude draws only its last lines, and a line above those may have been
--- overwritten instead of moved to the history: takes it from the screen before. The rows that
--- follow it are looked for on the screen, or in the history when Claude printed on before the
--- next redraw and they scrolled off too.
function Session:fill_gap(texts)
  local old, base = self.shrunk.rows, self.shrunk.hist_n
  local moved = self.hist_n - base
  if moved < 0 then return end
  -- what was drawn since: the lines that reached the history, then the screen
  local drawn = {}
  for i = base + 1, self.hist_n do drawn[#drawn + 1] = self.hist[i] end
  vim.list_extend(drawn, texts)
  -- They agree with the old rows up to a point; a lost row is one they skip there: what is drawn
  -- from that point on is found again among the old rows further down.
  local same = 0
  while drawn[same + 1] and old[same + 1] and drawn[same + 1] == old[same + 1].text do same = same + 1 end
  local p = same + 1
  if p > moved + 1 or not drawn[p] then return end
  local best, q0 = 2, nil -- a match needs three rows
  for q = p + 1, #old do
    local n, blank = 0, true
    while drawn[p + n] and old[q + n] and old[q + n].text == drawn[p + n] do
      blank = blank and not drawn[p + n]:find('%S')
      n = n + 1
    end
    if n > best and not blank then best, q0 = n, q end
  end
  if not q0 then return end
  local from, to, lines = base + same, base + same, {}
  for i = p, q0 - 1 do lines[#lines + 1] = { text = old[i].text, runs = old[i].runs } end
  api.nvim_buf_set_lines(self.buf, from, to, false, vim.tbl_map(function(l) return l.text end, lines))
  clear(self.buf, from, from + #lines)
  local hist, hl = vim.list_slice(self.hist, 1, from), vim.list_slice(self.hist_hl, 1, from)
  for i, line in ipairs(lines) do
    hist[from + i], hl[from + i] = line.text, pack(line.runs)
    self:paint(from + i - 1, line)
  end
  for i = to + 1, self.hist_n do hist[#hist + 1], hl[#hl + 1] = self.hist[i], self.hist_hl[i] end
  self.hist, self.hist_hl, self.hist_n = hist, hl, #hist
end

--- Makes the emulator tall enough for the whole prompt box, or the whole question an answer
--- is being typed into, and puts it back once the prompt box is short again. Claude draws a
--- dialog taller than its screen over the rows it pushed into the history, which then show
--- twice, while its top is gone. Panels the user opened size themselves to the screen, so
--- they would grow with it without end: those are left alone.
function Session:fit(reg, texts)
  if not self.opts.full_history or self.opts.fullscreen or not reg or reg.field and self.own then return end
  local height = reg.last - reg.first + 1
  if reg.field then -- from the dialog's border, or the top when it is gone, to its last row
    local last = #texts
    while last > 0 and not texts[last]:find('%S') do last = last - 1 end
    height = last - (input.dialog_rule(texts, self.vt.cols) or 0)
  end
  local base = self.vt.rows - self.extra_rows
  if height > 1 and height + BOX_MARGIN > self.vt.rows and self.extra_rows < GROW_MAX then
    self.extra_rows = self.extra_rows + GROW_ROWS
  elseif self.extra_rows > 0 and not reg.field and (height == 1 or height + BOX_MARGIN + 4 <= base) then
    self.extra_rows = 0
  else
    return
  end
  vim.schedule(function() if not self.destroyed then self:resize() end end)
end

--- Claude's fullscreen view keeps no scrollback: it scrolls the conversation itself. Rows that
--- leave the top of its view between two frames are kept as history, as a terminal would.
--- The view is the rows above the prompt box; a shift is taken when the rows now at the top
--- were, in the last frame, some rows further down.
local SCROLL_MATCH = 4
function Session:catch_scroll(rows, texts, reg)
  if not self.vt.altscreen then self.view = nil; return end
  local top = reg and not reg.field and reg.first - 1 or #texts
  local prev = self.view
  self.view = { rows = vim.list_slice(rows, 1, top), texts = vim.list_slice(texts, 1, top) }
  if not prev or #prev.texts == 0 then return end
  local cur = self.view.texts
  local function same(k)
    local m, solid = math.min(#prev.texts - k, #cur), 0
    if m < SCROLL_MATCH then return false end
    for i = 1, m do
      if prev.texts[k + i] ~= cur[i] then return i > SCROLL_MATCH and solid >= 2 end
      if cur[i]:find('%S') then solid = solid + 1 end
    end
    return solid >= 2
  end
  if same(0) then return end
  for k = 1, #prev.texts - SCROLL_MATCH do
    if same(k) then
      for i = 1, k do self.pending_sb[#self.pending_sb + 1] = prev.rows[i] end
      return
    end
  end
end

function Session:flush()
  -- Keys typed since the last sync are only in the buffer; redrawing would erase them.
  if self.tainted then
    -- The edit crossed the edge of the prompt box: drop all of it and restore the
    -- prompt from its copy.
    self.tainted, self.dirty_edit, self.live = false, false, {}
  else
    self:sync()
  end
  if self:mid_frame() then
    -- shown when it ends; this is for a frame that never does
    if not self.frame_timer then
      self.frame_timer = true
      vim.defer_fn(function()
        self.frame_timer = false
        if not self.destroyed then self:schedule_flush() end
      end, FRAME_MAX_MS)
    end
    return
  end
  self.flushed_at = uv.now()
  self:update_name()
  self.edited = self.hold and self.dirty_edit and self.region and table.concat(self:region_lines(), '\n') or nil
  local buf, vt = self.buf, self.vt
  local rows, texts = {}, {}
  for r = 0, vt.rows - 1 do
    rows[r + 1] = vt:row(r)
    texts[r + 1] = rows[r + 1].text
  end
  local crow, ccol = vt:cursor()
  self:check_unknown(texts)
  -- `/resume` in a conversation, with one from another directory picked: Claude stays
  if self.picker_at and not self.exited and self:follow_move() then return end
  local reg = self:locate(texts, crow, ccol)
  -- paging back through a resumed conversation (fullscreen): those frames are not shown
  if (self.rewind or self.settling) and rewind.frame(self, rows, texts, reg) then return end
  self:catch_scroll(rows, texts, reg)
  self:park_field(reg)
  local parked = self.park and reg
  if parked then reg = nil end -- still choosing: the field is one more option
  local old = self.region
  if reg then
    if not self.ready and not reg.field then self:started() end
    self.no_region_since, self.ready = nil, true
    if not reg.field then
      -- the list of commands takes the footer's place
      self.busy = input.footer_busy(texts, reg.last) or self.busy and self.shadow:find('^/') ~= nil
    end
  elseif not self.exited then
    -- Keep the last frame until the prompt box is gone for good: a frame caught
    -- mid-redraw would make the prompt read-only under the user's fingers.
    self.no_region_since = self.no_region_since or uv.now()
    if old and not old.field and uv.now() - self.no_region_since < DIALOG_MS and #self.live > 0 then
      return self:recheck(DIALOG_MS / 3)
    end
  end

  local win = self:win()
  local cursor = win and api.nvim_win_get_cursor(win)
  local rel -- cursor position relative to the prompt box
  if cursor and self.region and cursor[1] - 1 >= self.region.start
      and cursor[1] - 1 < self.region.start + self.region.count then
    rel = { cursor[1] - 1 - self.region.start, cursor[2] }
  end
  self.edited_at = rel and self.edited and input.offset(self:region_lines(), rel[1], rel[2]) or nil
  local inserting = win and win == api.nvim_get_current_win() and api.nvim_get_mode().mode:find('^i') ~= nil
  -- Stay at the bottom while typing, or when the window already shows the end.
  local follow = cursor and cursor[1] - 1 >= self.hist_n
    and (inserting or vim.fn.getwininfo(win)[1].topline >= bottom_top(win))

  -- the same for the conversation's window, measured before lines above its view are rewritten
  -- (history taken back after the screen grew), which moves the view to the first of them
  if panes.active(self) and self.box_top and vim.fn.line('w$', self.log_win) >= self.box_top then
    self.follow = true
  end

  self.rendering = true
  vim.bo[buf].modifiable = true

  self:apply_history()

  if self.grown then
    if self:drop_overlap(texts) or uv.now() - self.grown.at > REDRAW_MS then
      self.grown = nil
    end
  end
  if self.shrunk then
    self:fill_gap(texts)
    if uv.now() - self.shrunk.at > REDRAW_MS then self.shrunk = nil end
  end

  -- The prompt box keeps its place while a dialog hides it; a field is read anew.
  if (reg and reg.key ~= self.region_key) or (not reg and old and old.field) then
    self:switch_region(reg, rows, crow, ccol)
  end
  self:fit(reg, texts)
  if not reg and (self.dialog or self.exited) then self:release() end
  local taken = reg and self:read_back(reg, rows, crow, ccol)
  local body = reg and not reg.field and self.edited or self.shadow
  local live_row = {} -- screen row to index in `live`

  -- Claude's "esc" is another key here: <Esc> only leaves insert mode
  local interrupt = self.opts.keys.interrupt
  local hints = interrupt and input.esc_hints(texts, vt.cols) or {}
  -- Claude's legend names its own ctrl+g, which `keys.maximize` replaces: only there, never in
  -- what a dialog shows (a command may read like a hint)
  local legend
  if self.opts.keys.maximize == '<C-g>' then
    legend = #texts
    -- the last row, above the rule that may close the screen
    while legend > 0 and (not texts[legend]:find('%S') or texts[legend]:find('^─')) do legend = legend - 1 end
  end

  local live, region_start, region_count = {}, nil, 0
  local last = #rows
  while last > 0 and rows[last].text == '' and not (reg and last - 1 <= reg.last) do last = last - 1 end
  -- Claude's fullscreen view draws the conversation from its top and the prompt box at its
  -- bottom: the blank rows between, on a screen taller than the window, are left out but one.
  local gap_from, gap_to
  if vt.altscreen then
    local top = reg and not reg.field and reg.first or input.dialog_rule(texts, vt.cols) or #texts
    local g = top - 1 -- 0-based rows: the status line above the box stays
    while g >= 0 and texts[g + 1]:find('%S') do g = g - 1 end
    local blank = g
    while blank >= 0 and not texts[blank + 1]:find('%S') do blank = blank - 1 end
    if g - blank > 1 then gap_from, gap_to = blank + 2, g end
  end
  local r = 0
  while r < last do
    if r == gap_from then r = gap_to + 1 end
    live_row[r] = #live
    if reg and r == reg.first then
      region_start = #live
      region_count = self:prompt_lines(live, reg, rows[r + 1], body)
      r = reg.last + 1
    else
      local line = rows[r + 1]
      if r == crow and self.dialog and vt.cursor_visible then
        -- blanks typed at the end of a search field, so the cursor has where to stand
        local blanks = (' '):rep(ccol - vim.fn.strdisplaywidth(line.text))
        line = { text = line.text .. blanks, runs = line.runs, col_bytes = line.col_bytes }
      end
      if hints[r + 1] then line = rekey(line, hints[r + 1], interrupt) end
      local edit_at, edit_to
      if r + 1 == legend then edit_at, edit_to = line.text:find('ctrl%+g to edit in [%w._-]+') end
      local before = edit_at and line.text:sub(1, edit_at - 1)
      if before and (before:find('^%s*$') or before:find('· $'))
        and (line.text:find('^%s*$', edit_to + 1) or line.text:find('^ ·', edit_to + 1)) then
        line = rekey(line, edit_at + 10, 'maximize', edit_to - edit_at - 9)
      end
      line.sig = line.sig or line_sig(line)
      live[#live + 1] = line
      r = r + 1
    end
  end

  local h = self.hist_n
  self:write_live(live)
  self.live = live
  self.region = region_start and { start = h + region_start, count = region_count,
    field = reg.field, key = reg.key, id = reg.id } or nil
  -- index in `live`
  self.selected = not reg and live_row[input.find_selected(texts, vt.cols, not vt.cursor_visible and crow or nil) or -1]
    or nil
  self.park_at = parked and self:field_place(parked, texts, live_row) or nil
  self:dim(texts, live_row)

  if self.region then
    self.dialog = self.region.field or false
  elseif not self.exited and not self.dialog then
    if uv.now() - self.no_region_since < DIALOG_MS then
      self:recheck(DIALOG_MS)
    else
      self.dialog = true
      self:schedule_flush() -- it may open with a text field in focus
    end
  end
  self:arrive(texts, inserting)
  if self.unparked and self.region then
    -- the cursor stood on the option while picking: back to where typing stopped
    self.unparked = nil
    if win then rel = nil; self:goto_lkl(win) end
  end

  local typing = inserting and self.dialog and not self.region
  if typing ~= (self.dialog_insert or false) and (typing or inserting) then
    self:set_dialog_insert(typing)
    if self.region then -- back in a text box: carry on where it was left
      rel = nil
      self:goto_lkl(win)
    end
  end
  if self.dialog_insert and inserting then self:goto_claude_cursor(win, rows, crow, ccol) end
  if rel and not inserting and self.dialog and not self.region then self:goto_selection(win) end

  if win and not self.dialog_insert then
    if rel and self.region and taken then
      self:goto_lkl(win) -- text from Claude (history, completion) comes with its cursor
    elseif rel and self.region then
      local row = self.region.start + math.min(rel[1], self.region.count - 1)
      local len = #(api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or '')
      local pos, now = { row + 1, math.min(rel[2], len) }, api.nvim_win_get_cursor(win)
      if pos[1] ~= now[1] or pos[2] ~= now[2] then
        -- setting the cursor forgets the column that up and down aim for; keep it
        api.nvim_win_call(win, function()
          local want = vim.fn.winsaveview().curswant
          pcall(api.nvim_win_set_cursor, win, pos)
          vim.fn.winrestview({ curswant = want })
        end)
      end
    end
  end
  for _, w in ipairs(vim.fn.win_findbuf(buf)) do
    local top = bottom_top(w)
    local now_top = vim.fn.getwininfo(w)[1].topline
    if (w ~= self.box_win and w ~= self.log_win or not panes.active(self))
      and (now_top > top or (w == win and follow and now_top < top and api.nvim_win_get_cursor(w)[1] >= top)) then
      set_top(w, top)
    end
  end
  if panes.active(self) then
    -- the box starts at the prompt box's top border (its first line when the border scrolled
    -- off a tall prompt), or else the dialog's
    local rule = reg and not reg.field and math.max(reg.first - 1, 0) or input.dialog_rule(texts, vt.cols)
    self:question_head(texts, live_row, rule, reg)
    panes.layout(self, rule and live_row[rule] and h + live_row[rule], self.region and self.region.start + 1)
  end
  if inserting and self.region and not self.dialog_insert and not self:cursor_in_region(win) then
    self:goto_lkl(win) -- the box was gone for a moment: back to where typing stopped
  end
  self:update_modifiable()
  self:update_cursor_shape()
  self.rendering = false
end

--- Puts `lines` (screen rows) before the whole history: the start of a conversation that was
--- not on the screen.
function Session:prepend_history(lines)
  local k, texts, packed = #lines, {}, {}
  for i, l in ipairs(lines) do texts[i], packed[i] = l.text, pack(l.runs) end
  vim.bo[self.buf].modifiable = true
  api.nvim_buf_set_lines(self.buf, 0, 0, false, texts)
  for i = 1, k do self:paint_packed(i - 1, packed[i]) end
  for i = 1, self.hist_n do texts[k + i], packed[k + i] = self.hist[i], self.hist_hl[i] end
  self.hist, self.hist_hl, self.hist_n = texts, packed, self.hist_n + k
  if self.region then self.region.start = self.region.start + k end
  if self.box_top then self.box_top = self.box_top + k end
  if self.sent_hist then self.sent_hist = self.sent_hist + k end
  self.grown, self.shrunk = nil, nil
  self:update_modifiable()
  self:schedule_flush()
end

--- Brings the conversation history in the buffer up to date: puts it back after an edit
--- reached it, then adds the lines that scrolled off (or, after a clear, the reprint).
function Session:apply_history()
  if self.hist_damaged then
    -- An edit that started in the prompt box reached the conversation: put it back.
    self.hist_damaged = false
    api.nvim_buf_set_lines(self.buf, 0, -1, false, self.hist)
    clear(self.buf, 0, -1)
    for i, packed in ipairs(self.hist_hl) do self:paint_packed(i - 1, packed) end
    self.live = {}
  end
  if self.clear_hist or #self.pending_sb > 0 then
    -- After a clear Claude prints the conversation again. Lines that come out the same
    -- are kept, so the window does not jump.
    local keep, old_n = self.hist_n, self.hist_n
    if self.clear_hist then
      keep = 0
      while self.hist[keep + 1] and self.pending_sb[keep + 1]
          and self.hist[keep + 1] == self.pending_sb[keep + 1].text do keep = keep + 1 end
    end
    local skip = self.clear_hist and keep or 0
    local lines = {}
    for i = keep + 1, old_n do self.hist[i], self.hist_hl[i] = nil, nil end
    for i = skip + 1, #self.pending_sb do
      local line = self.pending_sb[i]
      lines[#lines + 1] = line.text
      self.hist[keep + #lines], self.hist_hl[keep + #lines] = line.text, pack(line.runs)
    end
    api.nvim_buf_set_lines(self.buf, keep, old_n, false, lines)
    for i = 1, #lines do self:paint_packed(keep + i - 1, self.hist_hl[keep + i]) end
    self.hist_n, self.pending_sb, self.clear_hist = keep + #lines, {}, false
  end
end

--- Appends the prompt box rows to `live`: the text of the first screen row up to the box, then
--- one line per prompt line. Returns how many.
function Session:prompt_lines(live, reg, first_row, body)
  local pb = first_row.col_bytes[reg.prefix] or #first_row.text
  local head, at = {}, 0
  for _, run in ipairs(first_row.runs) do
    if run[1] >= pb then break end
    if run[1] > at then head[#head + 1] = { first_row.text:sub(at + 1, run[1]), 'Normal' } end
    at = math.min(run[2], pb)
    head[#head + 1] = { first_row.text:sub(run[1] + 1, at), highlight.group(run[3]) or 'Normal' }
  end
  if at < pb then head[#head + 1] = { first_row.text:sub(at + 1, pb), 'Normal' } end
  local width = vim.fn.strdisplaywidth(first_row.text:sub(1, pb))
  if width < reg.prefix then head[#head + 1] = { (' '):rep(reg.prefix - width), 'Normal' } end
  if reg.field then for _, chunk in ipairs(head) do chunk[2] = 'BureaulessDim' end end -- only its text stands out
  local plines = vim.split(body, '\n', { plain = true })
  local placeholder = reg.field and self.shadow == '' and self.vt:cell_dim(reg.first, reg.prefix)
    and strip(first_row, reg.prefix) or nil
  local command, hint = arg_hint(reg, first_row)
  if hint and command:sub(pb + 1) == body then placeholder = hint end
  for i, l in ipairs(plines) do
    local prefix = i == 1 and head or { { (' '):rep(reg.prefix), 'Normal' } }
    live[#live + 1] = { text = l, prefix = prefix, placeholder = placeholder,
      sig = 'P' .. vim.inspect(prefix) .. (placeholder or '') .. '\0' .. l }
  end
  return #plines
end

--- Writes the screen part of the buffer below the history, only the lines that changed when
--- the shape is the same.
function Session:write_live(live)
  local h = self.hist_n
  if #live == #self.live and api.nvim_buf_line_count(self.buf) == h + #live then
    for i, line in ipairs(live) do
      if line.sig ~= self.live[i].sig then
        if api.nvim_buf_get_lines(self.buf, h + i - 1, h + i, false)[1] ~= line.text then
          api.nvim_buf_set_lines(self.buf, h + i - 1, h + i, false, { line.text })
        end
        clear(self.buf, h + i - 1, h + i)
        self:paint(h + i - 1, line)
      end
    end
  else
    -- the lines the same as before stay, so windows showing them do not move (with no history
    -- yet, as in Claude's fullscreen view, they are the whole buffer)
    local same = 0
    if api.nvim_buf_line_count(self.buf) == h + #self.live then
      while live[same + 1] and self.live[same + 1] and live[same + 1].sig == self.live[same + 1].sig do
        same = same + 1
      end
    end
    local t = {}
    for i = same + 1, #live do t[#t + 1] = live[i].text end
    api.nvim_buf_set_lines(self.buf, h + same, -1, false, t)
    clear(self.buf, h + same, -1)
    for i = same + 1, #live do self:paint(h + i - 1, live[i]) end
  end
end

--- Notes where keys typed from now on will go: the prompt box or a certain dialog. Titles
--- are not enough to tell permission prompts apart ("Bash command"), so everything above
--- numbered options counts too.
function Session:arrive(texts, inserting)
  local where, name = self.region and not self.region.field and 'prompt', nil
  local searches = false
  if not where and self.dialog then
    local id, row = input.dialog_id(texts, self.vt.cols)
    name = dialog_name(id or '')
    -- a text field on the first line ("search prompts: ..."): what is typed is not its name
    if self.vt.cursor_visible and row == self.vt:cursor() then name, searches = name:match('^[^:]*'), true end
    local all = table.concat(texts, '\n')
    if all:find('\n%s*Resume session%s*\n') then self.picker_at = uv.now() end -- last seen
    -- where "/" starts the search, letters are not text until then
    if all:find('⌕', 1, true) and not all:find('/ to search', 1, true) then searches = true end
    local head = input.dialog_head(texts, self.vt.cols)
    if not head and (self.own or uv.now() - (self.command_at or -OWN_PANEL_MS) < OWN_PANEL_MS) then
      -- A panel the user opened stays one place, whatever page of it is shown.
      self.own, self.guard, self.command_at = true, nil, nil
      if self.where ~= 'dialog' then self:dialog_opened(true) end
      self.where, self.dialog_title, self.searches = 'dialog', name, searches
      return
    end
    where = 'dialog ' .. (not searches and head or name)
  elseif where then
    self.own, self.expect_dialog = false, nil
    if self.where and self.where ~= 'prompt' then
      self:dialog_closed()
      -- A dialog taller than the screen pushed lines into the history, and Claude draws them
      -- again from the top once it is gone: as on a taller screen, the older copy goes.
      self.grown = { at = uv.now(), hist_n = self.hist_n + #self.pending_sb }
      self:schedule_flush()
    end
  end
  self.searches = searches
  if not where or where == self.where then return end
  -- No pause is needed after a command that opens a dialog, nor between the questions of
  -- one set. Anything else may be a permission prompt that nobody has read yet.
  local expected = uv.now() - (self.command_at or -OWN_MS) < OWN_MS
    or name ~= nil and name == self.dialog_title and name:find('^ ?Ask ') ~= nil
    or self.expect_dialog
  self.guard = name and inserting and not expected and uv.now() + GUARD_MS or nil
  if where ~= 'prompt' then self:dialog_opened(expected) end
  self.where, self.dialog_title, self.command_at, self.expect_dialog = where, name, nil, nil
  self.dialog_typed, self.search_typing = '', false
end

--- A dialog came up while in normal mode in Claude's window: answering it needs insert mode.
--- One that Claude opened by itself ignores keys for a moment; on the first screen (the
--- folder trust question) only for as long as keys typed before it could still be arriving.
function Session:dialog_opened(expected)
  if not self.opts.auto_insert or self.auto_inserted then return end
  local win = self:win()
  if win ~= api.nvim_get_current_win() or api.nvim_get_mode().mode ~= 'n' then return end
  self.auto_inserted = true
  if not expected then self.mute = uv.now() + (self.ready and MUTE_MS or GUARD_MS) end
  vim.schedule(function()
    if self.dialog and not self.region and api.nvim_get_current_buf() == self.buf
      and api.nvim_get_mode().mode == 'n' then
      self:enter_insert('i')
    end
  end)
end

--- The prompt box shows for the first time: a new session is for typing at once.
function Session:started()
  if self.opts.fullscreen and vim.iter(self.args):any(function(a)
    return a == '--resume' or a == '-r' or a == '--continue' or a == '-c'
  end) then
    rewind.start(self)
  end
  if self.restore then -- the prompt the session this one replaces had
    local draft = self.restore
    self.restore = nil
    self:send(input.plan('', 0, draft, input.len(draft)))
  end
  if not self.opts.auto_insert then return end
  vim.schedule(function()
    if self.region and self:win() == api.nvim_get_current_win() and api.nvim_get_mode().mode == 'n' then
      self:enter_insert('A')
    end
  end)
end

--- Back from a dialog that `dialog_opened` went to insert mode for: back to normal mode.
function Session:dialog_closed()
  if not self.auto_inserted then return end
  self.auto_inserted, self.mute = nil, nil
  vim.schedule(function()
    if api.nvim_get_current_buf() == self.buf and api.nvim_get_mode().mode:find('^i') then vim.cmd.stopinsert() end
  end)
end

--- Whether a key typed into a dialog must be ignored, because the dialog came up in the
--- middle of typing and the user has not paused since.
function Session:guarded()
  if self.mute and uv.now() < self.mute then
    -- and after it, until a pause: keys still coming are not an answer either
    self.guard = uv.now() + GUARD_MS
    self:echo('New dialog: keys are ignored for a moment')
    return true
  end
  if not self.guard then return false end
  if uv.now() >= self.guard then
    self.guard = nil
    return false
  end
  self.guard = uv.now() + GUARD_MS
  self:echo('New dialog: keys are ignored until you pause typing')
  return true
end

--- Notes which free text option has the focus. One that gets it while picking is parked:
--- insert mode keeps picking on it until `FIELD_MS` pass or a type key comes (`unpark`). Claude's
--- cursor stays visible while it has the focus, even between frames that show no field.
function Session:park_field(reg)
  local key = reg and reg.field and reg.key or reg == nil and self.dialog and self.vt.cursor_visible and self.field_on
    or nil
  if key == self.field_on then return end
  self.field_on, self.park, self.finding = key, nil, nil
  if key and self.dialog_insert then
    local park = { key = key }
    self.park = park
    vim.defer_fn(function() if self.park == park and not park.left then self:unpark() end end, FIELD_MS)
  end
end

--- Stops choosing on the free text option in focus: insert mode types into it.
function Session:unpark()
  self.park, self.unparked, self.finding = nil, true, nil
  if not self.destroyed then self:schedule_flush() end
end

--- A type key on the free text option while picking: what it does in normal mode, from the
--- cursor the option keeps (`a` types after it, `A` at the end of its line, `c` takes a motion).
function Session:retype(key)
  self.park, self.finding = nil, nil
  vim.cmd.stopinsert()
  -- before any key typed after it
  api.nvim_feedkeys(vim.keycode(('<Cmd>lua require("bureauless.session").retype(%d, %q)<CR>'):format(self.buf, key)),
    'ni', false)
end

function M.retype(buf, key)
  local self = M.by_buf[buf]
  if not self then return end
  self:flush()
  local win = self:win()
  if not (win and self.region and self.region.field) then return end
  local lines, row, col = self:goto_lkl(win)
  -- normal mode has no place after the last character: `i` there is `a`, and `C` changes nothing
  if (key == 'i' or key == 'C') and col >= #lines[row + 1] and col > 0 then key = 'a' end
  api.nvim_feedkeys(key, 'ni', false)
end

--- Moves the cursor that the free text option in focus keeps, while picking.
function Session:field_motion(motion)
  self.finding = nil
  local saved = self.park and self.saved[self.park.key]
  if not saved or motion:find('%c') then return end
  saved[3] = input.normal_motion(saved[1], math.min(saved[3], input.len(saved[1])), motion)
  self:schedule_flush()
end

--- Whether insert mode picks options while Claude's text cursor is out: on a free text
--- option not yet typed into, or in a list whose search has not been asked for.
function Session:aside()
  return self.park ~= nil or self.searches and not self.search_typing or false
end

--- Leaving insert mode while typing into a free text option or a search goes back to
--- picking, still in insert mode. Only moving off the option and back starts the wait for
--- typing again.
function M.choose(buf)
  local self = M.by_buf[buf]
  if not (self and self.repick and api.nvim_get_current_buf() == buf and api.nvim_get_mode().mode == 'n') then
    if self then self.park, self.repick = nil, nil end
    return
  end
  self.repick = nil
  self:flush()
  self:enter_insert('i')
end

--- Characters and cursor steps in a dialog are noticed where nothing may be sent yet
--- (InsertCharPre), so they wait, in order.
function Session:type_later(fn)
  self.typed[#self.typed + 1] = fn
  vim.schedule(function() self:send_typed() end)
end

function Session:send_typed()
  local typed = self.typed
  self.typed = {} -- first: what is called here comes back to this function
  for _, fn in ipairs(typed) do fn() end
end

--- Types into a dialog (outside of a text field that is edited in the buffer).
function Session:dialog_send(bytes, alone)
  self:send_typed() -- a key with a mapping must not overtake them
  if self:guarded() then return end
  bytes = self:pick_key(bytes)
  if not bytes then return end
  self.dialog_typed = bytes:find('%c') and '' or (self.dialog_typed or '') .. bytes
  self:send(bytes, alone)
end

--- What a key typed while picking sends: nothing unless it moves, picks or starts typing.
--- Typing into a search, everything is text; a command's panel without options keeps its
--- own letter keys.
function Session:pick_key(bytes)
  local type_key = #bytes == 1 and TYPE_KEYS:find(bytes, 1, true)
  if self.search_typing and bytes == '\r' and (self.dialog_title or ''):find('Resume session', 1, true) then
    -- in Claude's picker the first Enter only leaves the search; the entry found is what is meant
    self.search_typing = false
    vim.defer_fn(function() if not self.destroyed then self:send('\r', true) end end, 150)
    return bytes
  end
  if self.search_typing or self.vt.cursor_visible and not self:aside() then return bytes end
  if self.park and self.finding then return self:field_motion(self.finding .. bytes) end
  if bytes == 'j' or bytes == 'k' then return bytes == 'j' and KEY_DOWN or KEY_UP end
  if self.park then
    -- on the free text option Claude types a digit into it instead of picking: neither happens
    if bytes:find('^%d$') then return end
    if bytes == '\r' then return self:unpark() end
    if type_key then return self:retype(bytes) end
    if FIND_KEYS:find(bytes, 1, true) and #bytes == 1 then self.finding = bytes; return end
    if FIELD_MOTIONS[bytes] then return self:field_motion(FIELD_MOTIONS[bytes]) end
  end
  if self.searches and type_key then
    self.search_typing = true
    return self:flush()
  end
  if bytes == '/' and not self:question() then
    self.search_typing = true -- the key that opens the search, where there is one
    return bytes
  end
  if PICK_KEYS[bytes] or bytes:find('^%d$') or self.own and not self.searches and bytes ~= '\7' then return bytes end
  -- ctrl and alt chords only outside questions, as `/resume` has its own; never ctrl+g, which
  -- would edit the text in an editor inside Claude
  local chord = #bytes == 1 and bytes < ' ' or bytes:find('^\27%a$')
  if chord and bytes ~= '\7' and not self:question() then return bytes end
end

--- What of a question stays on top of the box when it does not fit (1-based buffer lines, for
--- panes.layout): `head`, its last line while an answer is typed (the question and every
--- option), `head_min`, the question's last (what stays when all that takes too much room),
--- and `keep`, the option chosen, which stays in view under it.
function Session:question_head(texts, live_row, rule, reg)
  self.head, self.head_min, self.keep = nil, nil, nil
  if not (rule and self.dialog ~= nil and self:question()) then return end
  local h = self.hist_n
  local function line(r) return live_row[r] and h + live_row[r] + 1 end
  local opt, sel
  for r = rule + 1, #texts - 1 do
    local text = texts[r + 1]
    if not opt and (text:find('^%s*%d+%.%s') or text:find('^%s*❯%s*%d+%.%s')) then opt = r end
    if text:find('^%s*❯%s*%d+%.%s') then sel = r; break end
  end
  if not opt or opt <= rule + 1 then return end
  self.head_min = line(opt - 1)
  self.head = reg and reg.field and reg.first > opt and line(reg.first - 1) or self.head_min
  if sel and not (reg and reg.field) then
    local head = (texts[sel + 1]:gsub('^%s*❯', ' ', 1)):match('^%s*%d+%.%s')
    local num = head:match('%d+')
    local first, last = input.option_rows(texts, num, #head, sel)
    if first then self.keep = { line(first), line(last) } end
    -- a text option chosen, with what was typed in it: the options above it stay too
    local id = input.dialog_id(texts, self.vt.cols)
    local fields = id and self.fields[dialog_name(id)]
    if fields and fields[num] and sel > opt then self.head = line(sel - 1) end
  end
end

--- Whether the dialog is one of Claude's questions to the user.
function Session:question()
  return (self.dialog_title or ''):find('^ ?Ask ') ~= nil
end

function Session:set_dialog_insert(on)
  if (self.dialog_insert or false) == on then return end
  self.dialog_insert = on
  self:dialog_keys(on)
end

-- Without a text field there is nothing for the cursor to point at in insert mode. The
-- option is global, so it is put back as soon as that ends or the buffer loses the focus.
local HIDDEN = 'a:BureaulessHiddenCursor'
local shown_guicursor
function hide_cursor(on)
  if on and not shown_guicursor then
    api.nvim_set_hl(0, 'BureaulessHiddenCursor', { blend = 100, nocombine = true })
    shown_guicursor = vim.go.guicursor
    vim.go.guicursor = HIDDEN
  elseif not on and shown_guicursor then
    if vim.go.guicursor == HIDDEN then vim.go.guicursor = shown_guicursor end
    shown_guicursor = nil
  end
end

function Session:update_cursor_shape()
  if api.nvim_get_current_buf() ~= self.buf then return end
  hide_cursor(self.dialog_insert and not self.park_at and (self:aside() or not self.vt.cursor_visible)
    and not self.destroyed or false)
end

--- Moves the cursor back into the prompt box (nearest edge). Insert mode never leaves
--- it: backspacing over its start or arrowing past its edges would otherwise land on
--- read-only lines where typing does nothing.
function Session:clamp(win)
  local c = api.nvim_win_get_cursor(win)
  local first, last = self.region.start, self.region.start + math.max(self.region.count, 1) - 1
  local row = math.min(math.max(c[1] - 1, first), last)
  local line = api.nvim_buf_get_lines(self.buf, row, row + 1, false)[1] or ''
  pcall(api.nvim_win_set_cursor, win, { row + 1, c[1] - 1 < first and 0 or #line })
end

function Session:goto_lkl(win)
  local lines = self:region_lines()
  local row, col = input.position(lines, math.min(self.lkl, input.len(table.concat(lines, '\n'))))
  api.nvim_win_set_cursor(win, { self.region.start + row + 1, col })
  self:update_modifiable()
  return lines, row, col
end

--- Puts the cursor on the selected option of the dialog, or on its last line.
function Session:goto_selection(win)
  local row = self.hist_n + (self.selected or #self.live - 1)
  local text = api.nvim_buf_get_lines(self.buf, row, row + 1, false)[1] or ''
  pcall(api.nvim_win_set_cursor, win, { row + 1, (text:find('%S') or 1) - 1 })
end

--- Puts the cursor where Claude's own cursor is (a dialog's search field). While Claude
--- hides it, the selected option is the place.
function Session:goto_claude_cursor(win, rows, crow, ccol)
  if self.park_at then -- picking on a free text option: the cursor it keeps
    self.expect_cursor = nil
    return pcall(api.nvim_win_set_cursor, win, self.park_at)
  end
  if not self.vt.cursor_visible or self:aside() then
    self.expect_cursor = nil
    return self:goto_selection(win)
  end
  local line = rows[crow + 1]
  local row = math.min(self.hist_n + crow + 1, api.nvim_buf_line_count(self.buf))
  pcall(api.nvim_win_set_cursor, win, { row, line and (line.col_bytes[ccol] or #line.text) or 0 })
  self.expect_cursor = api.nvim_win_get_cursor(win)
end

--- Text in the prompt box or field right now on Claude's screen, if there is one.
function Session:screen_text()
  local vt, rows, texts = self.vt, {}, {}
  for r = 0, vt.rows - 1 do
    rows[r + 1] = vt:row(r)
    texts[r + 1] = rows[r + 1].text
  end
  local crow, ccol = vt:cursor()
  local reg = self:locate(texts, crow, ccol)
  return reg and (self:read_screen(reg, rows, crow, ccol)), reg and reg.cut
end

function Session:claude_prompt_empty()
  local text, cut = self:screen_text()
  return not cut and text ~= nil and not text:find('%S')
end

--- Whether a prompt from the command line may go to this session instead of a new one: it
--- has had no text prompt yet (commands only), and nothing is typed in its prompt box.
function Session:fresh()
  return not (self.prompted or self.exited or self.destroyed) and self.region ~= nil and not self.region.field
    and self.shadow == '' and not self.dirty_edit
end

--- Submits `text` as a prompt, as if typed into the prompt box. Control characters become
--- blanks: they would reach Claude as keys (Esc, Enter, arrows), not as text.
function Session:say(text)
  text = text:gsub('%c', ' ')
  if text:find('^/') then self.command_at = uv.now() else self.prompted = true end
  self.follow, self.chase = true, true
  self:send(text)
  self:send('\r', true)
end

--- Watches for Claude's answer to an unknown command, `command` (`/name`), to report it as an
--- error. `close`: the session was opened only for it, and goes with it.
function Session:watch_unknown(command, close)
  self.unknown = { text = 'Unknown command: ' .. command, close = close, till = uv.now() + 15000 }
end

function Session:check_unknown(texts)
  local u = self.unknown
  if not u then return end
  if uv.now() > u.till then self.unknown = nil return end
  for _, t in ipairs(texts) do
    local _, e = t:find(u.text, 1, true)
    if e and not t:sub(e + 1, e + 1):find('%S') then -- `/x` is not `/xy`
      self.unknown = nil
      vim.schedule(function()
        vim.notify('bureauless: ' .. u.text:gsub('^Unknown', 'unknown'), vim.log.levels.ERROR)
        if u.close and not self.destroyed then self:close() end
      end)
      return
    end
  end
end

--- Whether messages wait in Claude's queue, for sending once it is done.
function Session:queued()
  for r = 0, self.vt.rows - 1 do
    if self.vt:row(r).text:find('to send now', 1, true) then return true end
  end
  return false
end

--- Whether Claude has drawn `text` (without blanks) in its prompt box. Long text may be
--- shown as a placeholder.
function Session:shows(text)
  local now, cut = self:screen_text()
  return cut or now ~= nil and (now:gsub('%s', '') == text or now:find('[Pasted text', 1, true) ~= nil)
end

-- Prompt box editing ---------------------------------------------------------------

function Session:cursor_in_region(win)
  win = win or self:win()
  if not (win and self.region) then return nil end
  local c = api.nvim_win_get_cursor(win)
  local rel = c[1] - 1 - self.region.start
  if rel >= 0 and rel < math.max(self.region.count, 1) then return rel, c[2] end
end

function Session:update_modifiable()
  -- While typing into a dialog the buffer must accept insert mode, but InsertCharPre
  -- swallows every character, so nothing actually changes.
  local on = not self.exited and (self.dialog_insert or self:cursor_in_region() ~= nil)
  if on and not self.dialog_insert and api.nvim_get_current_buf() == self.buf
      and api.nvim_get_mode().mode:find('^[vV\22]') then
    -- a selection must lie in the prompt box with both ends
    local other = vim.fn.line('v') - 1 - self.region.start
    on = other >= 0 and other < math.max(self.region.count, 1)
  end
  vim.bo[self.buf].modifiable = on
  self:block_edits(not on)
end

--- Puts `lines` in place of the region's, each row keeping the prefix Claude draws before
--- it (the marker, the indent of the lines after the first): replaced lines lose their marks,
--- which would shift them sideways until Claude draws them again.
function Session:set_region(lines)
  local r = self.region
  local pre = {}
  if r.count > 0 then
    for _, m in ipairs(api.nvim_buf_get_extmarks(self.buf, ns_prefix, { r.start, 0 }, { r.start + r.count - 1, -1 },
      { details = true })) do
      if m[4].virt_text_pos == 'inline' then pre[m[2] - r.start + 1] = m[4].virt_text end
    end
  end
  api.nvim_buf_set_lines(self.buf, r.start, r.start + r.count, false, lines)
  api.nvim_buf_clear_namespace(self.buf, ns_prefix, r.start, r.start + #lines)
  local more = pre[2] or pre[1] and { { (' '):rep(vim.fn.strdisplaywidth(pre[1][1][1])) } }
  for i = 1, #lines do
    local vt = pre[i] or i > 1 and more
    if vt then
      api.nvim_buf_set_extmark(self.buf, ns_prefix, r.start + i - 1, 0,
        { virt_text = vt, virt_text_pos = 'inline', right_gravity = false })
    end
  end
  r.count = #lines
end

function Session:region_lines()
  return api.nvim_buf_get_lines(self.buf, self.region.start, self.region.start + self.region.count, false)
end

--- Tokenizes keystrokes so chunks never split an escape sequence or a character.
local function chunks(s, size)
  local out, cur = {}, {}
  local n, i = 0, 1
  while i <= #s do
    local tok = s:match('^\27%[[%d;]*[%a~]', i) or s:match('^[%z\1-\127\194-\244][\128-\191]*', i)
      or s:sub(i, i) -- a byte that is not valid UTF-8
    if n + #tok > size and n > 0 then
      out[#out + 1] = table.concat(cur)
      cur, n = {}, 0
    end
    cur[#cur + 1] = tok
    n = n + #tok
    i = i + #tok
  end
  if n > 0 then out[#out + 1] = table.concat(cur) end
  return out
end

--- Queues keystrokes for Claude. Text goes out in small chunks; `alone` keys (submit,
--- interrupt, passthrough) get a write of their own with a pause before it, because
--- Claude reads a multi-byte write as pasted text and would insert a newline instead
--- of submitting. Keys only go where they were typed: when a dialog has opened or closed
--- since, they are dropped, unless they are for `anywhere`.
function Session:send(bytes, alone, anywhere)
  if bytes == '' or not self.chan or self.exited then return end
  local keys_log = self.keys_log or {}
  self.keys_log = keys_log
  keys_log[#keys_log + 1] = ('%d %s %s'):format(uv.now(), alone and 'alone' or 'typed', vim.inspect(bytes))
  if #keys_log > LOG_KEYS then table.remove(keys_log, 1) end
  local where = not anywhere and self.where or nil
  -- Keys sent alone (submit, interrupt, history) change Claude's prompt in ways the
  -- buffer's copy cannot predict; it is stale until the next read-back.
  if alone then
    local text = self.region and (self.submitted or not self.stale) and self.shadow:gsub('%s', '') or nil
    self.stale = true
    self.submitted = nil -- if the text just sent shows up again, this key brought it back
    if bytes ~= '\r' and self.region and not self.region.field then self.hold = { cancel = bytes == '\27' } end
    if bytes == '\r' and self.region and not self.region.field then
      self.sent_hist = self.hist_n + #self.pending_sb
    elseif (bytes == '\3' or bytes == '\27') and self.sent_hist then
      -- an interrupt may put the prompt just sent back in the box: Claude then draws again
      -- what was above it, which may have gone to the history with it
      self.grown = { at = uv.now(), hist_n = self.hist_n + #self.pending_sb, sent = self.sent_hist }
    end
    self.queue[#self.queue + 1] = { bytes, 30, true, text, where }
  else
    for _, c in ipairs(chunks(bytes, self.opts.type_chunk)) do
      self.queue[#self.queue + 1] = { c, 2, false, nil, where }
    end
  end
  if self.pumping then return end
  self.pumping = true
  local function step()
    local item = self.queue[1]
    if not item or self.exited then
      self.pumping = false
      return
    end
    local wait, is_alone, meant = item[2], item[3], item[5]
    if meant == 'prompt' and not self.dialog and self.no_region_since then
      return vim.defer_fn(step, 10) -- the prompt box is gone: wait to see what comes
    end
    -- Text meant for a dialog that closed is fine in the prompt box, but <CR> or an arrow
    -- there would submit it or recall another prompt.
    if meant and meant ~= self.where and (is_alone or self.where ~= 'prompt') then
      table.remove(self.queue, 1)
      self.stale, self.last_alone = true, true
      self:schedule_flush()
      return step()
    end
    item[2] = 0
    if wait > 2 and uv.now() - self.last_send < wait then
      return vim.defer_fn(step, wait)
    end
    -- A busy Claude reads this key together with the text before it, and takes both for
    -- a paste. So the text has to be on its screen first.
    if item[4] and uv.now() - self.last_send < ECHO_MS and not self:shows(item[4]) then
      return vim.defer_fn(step, 10)
    end
    table.remove(self.queue, 1)
    -- Left on an empty prompt opens Claude's agents view and sends this session to
    -- the background. It is never meant here; it only happens when the buffer's copy
    -- of the prompt is stale, so drop it once Claude has settled on an empty prompt.
    -- Only a write of nothing but Lefts: one that also types text has text to move in.
    if item[1]:gsub('\27%[D', '') == '' and uv.now() - self.last_send > LAG_MS and self.region
        and self:claude_prompt_empty() then
      self:schedule_flush()
      return vim.defer_fn(step, 2)
    end
    vim.fn.chansend(self.chan, item[1])
    self.last_send, self.last_alone = uv.now(), is_alone
    vim.defer_fn(step, 2)
  end
  step()
end

function Session:sync()
  if self.tainted or not self.region or not self.dirty_edit then return end
  if self.hold and (#self.queue > 0 or uv.now() - self.last_send < HOLD_MAX_MS) then
    return self:recheck(STILL_MS)
  end
  self:release()
  self.dirty_edit = false
  if self.region.count == 0 then
    self.rendering = true
    api.nvim_buf_set_lines(self.buf, self.region.start, self.region.start, false, { '' })
    self.region.count = 1
    self.rendering = false
  end
  local win = self:win()
  if win and api.nvim_win_get_cursor(win)[1] - 1 == self.region.start + self.region.count then
    -- The last line was deleted: go to the one above, as at the end of any buffer.
    self:clamp(win)
    self:update_modifiable()
  end
  local lines = self:region_lines()
  local new = table.concat(lines, '\n')
  local rel, col = self:cursor_in_region()
  local at = rel and #table.concat(vim.list_slice(lines, 1, rel), '\n') + (rel > 0 and 1 or 0) + col
  -- Claude drops a typed tab: blanks take its place in the buffer too, or every position after
  -- it would be off by the difference and later edits would land elsewhere
  local spaced, at1 = input.expand_tabs(new, at, vim.bo[self.buf].tabstop)
  local fixed, at2 = input.mend(self.shadow, spaced, at1)
  if fixed ~= new then
    new, lines = fixed, vim.split(fixed, '\n', { plain = true })
    self.rendering = true
    self:set_region(lines)
    self.rendering = false
    if rel then
      local before = vim.split(fixed:sub(1, at2), '\n', { plain = true })
      rel, col = #before - 1, #before[#before]
      pcall(api.nvim_win_set_cursor, win, { self.region.start + rel + 1, col })
    end
  end
  local cur = rel and input.offset(lines, rel, col) or math.min(self.lkl, input.len(new))
  if new ~= self.shadow and not self.undoing then self:checkpoint() end
  local k = input.plan(self.shadow, self.claude_cur, new, cur, function(text) return self:was_pasted(text) end)
  self.shadow, self.claude_cur, self.lkl, self.pasted = new, cur, cur, nil
  -- Claude may fold the paste into a placeholder, which the buffer takes over once shown
  if input.has_paste(k) then self.stale = true end
  if input.may_fold(k) then self.hold = { paste = true } end
  self:send(k)
end

--- The undo history of the prompt box or field being edited (Vim's own is off: the buffer is
--- rewritten all the time).
function Session:history()
  local key = self.region and self.region.key or ''
  self.undos[key] = self.undos[key] or { back = {}, fwd = {} }
  return self.undos[key]
end

--- Before a change: keeps the text as an undo step, one per insert session or normal command.
function Session:checkpoint()
  local h = self:history()
  if not self.step_open then h.back[#h.back + 1], h.fwd = { self.shadow, self.claude_cur }, {} end
  self.step_open = api.nvim_get_mode().mode:find('^i') ~= nil
end

--- `u` (or `<C-r>` with `redo`) `n` times, from anywhere in the buffer: puts the text back and
--- sends Claude the difference.
function Session:undo(n, redo)
  if not self.region then return end
  self:sync()
  local h = self:history()
  local from, to = redo and h.fwd or h.back, redo and h.back or h.fwd
  if #from == 0 then return self:echo(redo and 'Already at newest change' or 'Already at oldest change') end
  local text, cur = self.shadow, self.claude_cur
  for _ = 1, math.min(n, #from) do
    to[#to + 1] = { text, cur }
    text, cur = unpack(table.remove(from))
  end
  local lines = vim.split(text, '\n', { plain = true })
  self.rendering = true
  vim.bo[self.buf].modifiable = true
  self:set_region(lines)
  self.rendering = false
  local win, row, col = self:win(), input.position(lines, cur)
  if win then pcall(api.nvim_win_set_cursor, win, { self.region.start + row + 1, col }) end
  self.lkl, self.dirty_edit, self.undoing = cur, true, true
  self:sync()
  self.undoing = nil
  self:update_modifiable()
end

--- Whether `text`, put into the prompt at once, goes to Claude as a paste, which it folds into
--- a placeholder: only a terminal paste (see `vim.paste` above) of `fold_pastes` lines or more.
--- Anything else is typed, so that every line of it stays editable in the buffer.
function Session:was_pasted(text)
  local min = self.opts.fold_pastes
  return min and self.pasted and uv.now() - self.pasted < PASTE_MS
    and select(2, text:gsub('\n', '')) + 1 >= min or false
end

--- Something moved the cursor while typing into a dialog, such as an auto-pairs plugin
--- stepping back between the brackets: move Claude's cursor as far.
function Session:follow_cursor()
  local c, e = api.nvim_win_get_cursor(0), self.expect_cursor
  if not (e and self.vt.cursor_visible and c[1] == e[1] and c[2] ~= e[2]) then return end
  local line = api.nvim_get_current_line()
  local n = input.len(line:sub(1, c[2])) - input.len(line:sub(1, e[2]))
  self.expect_cursor = c
  self:type_later(function() self:send((n < 0 and input.KEY.left or input.KEY.right):rep(math.abs(n))) end)
end

function Session:on_cursor()
  if self.rendering then return end
  if self.dialog_insert then
    self:follow_cursor()
    return
  end
  if self.park then return end -- <Esc> steps back, but the field keeps where typing stopped
  if self.region and not self.dialog_insert and api.nvim_get_mode().mode:find('^i')
      and not self:cursor_in_region() then
    self:clamp(api.nvim_get_current_win())
  end
  self:update_modifiable()
  -- A stale copy would turn the cursor step into keys for a prompt that is gone
  -- (Left on an empty one sends the session to the background).
  if self.dirty_edit or self.stale then return end
  local rel, col = self:cursor_in_region()
  if not rel then return end
  local cur = input.offset(self:region_lines(), rel, col)
  self.lkl = cur
  if cur ~= self.claude_cur then
    self:send(input.plan(self.shadow, self.claude_cur, self.shadow, cur))
    self.claude_cur = cur
  end
end

function Session:attach()
  api.nvim_buf_attach(self.buf, false, {
    on_lines = function(_, _, _, first, last_old, last_new)
      if self.rendering then return end
      local reg = self.region
      if reg and first >= reg.start and last_old <= reg.start + reg.count then
        reg.count = reg.count + last_new - last_old
        self.dirty_edit = true
        vim.schedule(function() self:sync() end)
      else
        -- Edits outside the prompt box (e.g. a visual selection that crossed its
        -- border) are undone by redrawing everything from the emulator.
        self.tainted = true
        if first < self.hist_n then self.hist_damaged = true end
        vim.schedule(function()
          if self.destroyed then return end
          if self.tainted then self:flush() end
          self:hint()
        end)
      end
    end,
    on_detach = function() self:destroy() end,
  })

  self.augroup = api.nvim_create_augroup('bureauless.' .. self.buf, { clear = true })
  api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI' }, {
    group = self.augroup, buffer = self.buf, callback = function() self:on_cursor() end,
  })
  -- Typing into a dialog: each character goes to Claude instead of the buffer.
  api.nvim_create_autocmd('InsertCharPre', {
    group = self.augroup, buffer = self.buf, callback = function()
      if not self.dialog_insert then return end
      self:follow_cursor() -- a step made since the last character comes first
      local c = vim.v.char
      vim.v.char = ''
      if c == ':' and self.mute and uv.now() < self.mute then
        -- typed for normal mode, just as the dialog came up: still a command
        return vim.schedule(function() vim.cmd.stopinsert(); api.nvim_feedkeys(':', 'n', false) end)
      end
      self:type_later(function() self:dialog_send(c) end)
    end,
  })
  api.nvim_create_autocmd('InsertEnter', {
    group = self.augroup, buffer = self.buf, callback = function()
      self:update_cursor_shape()
      self:terminal_maps()
    end,
  })
  api.nvim_create_autocmd('InsertLeave', {
    group = self.augroup, buffer = self.buf, callback = function()
      local field = not self.dialog_insert and self.region and self.region.field and self.region.key
      local search = self.dialog_insert and self.search_typing
      self.search_typing = false
      if self.dialog_insert then
        self:set_dialog_insert(false)
        self:update_modifiable()
      end
      self.guard, self.auto_inserted, self.mute, self.step_open = nil, nil, nil, nil
      hide_cursor(false)
      if field or search then
        -- back to picking, before any key still waiting (a second <Esc> leaves for good)
        if field then self.park = { key = field, left = true } end
        self.repick = true
        local back = ('<Cmd>lua require("bureauless.session").choose(%d)<CR>'):format(self.buf)
        api.nvim_feedkeys(vim.keycode(back), 'ni', false)
      elseif self.park then
        self:unpark() -- normal mode edits the field
      end
    end,
  })
  api.nvim_create_autocmd({ 'BufLeave', 'WinLeave' }, {
    group = self.augroup, buffer = self.buf, callback = function() hide_cursor(false) end,
  })
  api.nvim_create_autocmd({ 'BufEnter', 'WinEnter' }, {
    group = self.augroup, buffer = self.buf, callback = function() self:schedule_flush() end,
  })
  api.nvim_create_autocmd('BufWinEnter', {
    group = self.augroup, buffer = self.buf,
    callback = function()
      local win = api.nvim_get_current_win()
      self:setup_window(win)
      panes.show(self, win)
      self:resize()
    end,
  })
  local function pin()
    if self.destroyed then return end
    for _, win in ipairs(vim.fn.win_findbuf(self.buf)) do
      if not panes.active(self) or win ~= self.log_win and win ~= self.box_win then self:pin(win) end
    end
    panes.pin(self)
  end
  api.nvim_create_autocmd('WinScrolled', {
    group = self.augroup, callback = function()
      -- the user scrolled the conversation up: it stops following what comes after a prompt
      if self.chase and self.log_seen and panes.active(self) and vim.fn.line('w0', self.log_win) < self.log_seen then
        self.chase = nil
      end
      pin()
      -- and again once Neovim has handled the keys already waiting: it tells a scroll from
      -- where the windows were before this undid it, so the next turn of the wheel, landing
      -- back there, would pass unseen and stay
      vim.schedule(pin)
    end,
  })
  api.nvim_create_autocmd('ModeChanged', {
    group = self.augroup, buffer = self.buf, callback = function()
      if not self.rendering then self:update_modifiable() end
    end,
  })
  api.nvim_create_autocmd({ 'WinResized', 'VimResized' }, {
    group = self.augroup, callback = function() self:resize() end,
  })
  api.nvim_create_autocmd('ColorScheme', { group = self.augroup, callback = highlight.refresh })
  if self.opts.guard_quit then
    api.nvim_create_autocmd('QuitPre', { group = self.augroup, callback = function() self:guard_quit() end })
    api.nvim_create_autocmd('BufWriteCmd', { -- `:wqa`: not written, so Neovim stays
      group = self.augroup, buffer = self.buf, callback = function()
        api.nvim_echo({ { WORKING } }, false, { err = true })
      end,
    })
  end
  api.nvim_create_autocmd('BufWipeout', {
    group = self.augroup, buffer = self.buf, callback = function() self:destroy() end,
  })
  -- No window shows the session any more: `on_close_pane` decides
  api.nvim_create_autocmd('BufHidden', {
    group = self.augroup, buffer = self.buf, callback = function()
      vim.schedule(function()
        local how = self.opts.on_close_pane
        if self.destroyed or #vim.fn.win_findbuf(self.buf) > 0 or not how or how == 'hide' then return end
        if type(how) == 'function' then return how(self) end
        if self:working() then
          return vim.notify('bureauless: Claude is still working, so it keeps running: :BL /close ends it',
            vim.log.levels.WARN)
        end
        self:close()
      end)
    end,
  })
end

function Session:resize()
  local win = self:win()
  if not win or self.exited then return end
  local rows, cols = self:size(win)
  if rows == self.vt.rows and cols == self.vt.cols then return end
  if rows > self.vt.rows then
    self.grown = { at = uv.now(), hist_n = self.hist_n + #self.pending_sb }
  elseif rows < self.vt.rows and cols == self.vt.cols then
    self.shrunk = { at = uv.now(), hist_n = self.hist_n + #self.pending_sb, rows = {} }
    for r = 0, self.vt.rows - 1 do self.shrunk.rows[r + 1] = self.vt:row(r) end
  end
  self.vt:resize(rows, cols)
  pcall(vim.fn.jobresize, self.chan, cols, rows)
  self:schedule_flush()
end

-- Keys -------------------------------------------------------------------------------

function Session:link_under_cursor()
  local c = api.nvim_win_get_cursor(0)
  local row, col = c[1] - 1, c[2]
  for _, m in ipairs(api.nvim_buf_get_extmarks(self.buf, ns_link, { row, 0 }, { row, -1 }, { details = true })) do
    local d = m[4]
    if m[3] <= col and col < (d.end_col or m[3] + 1) and d.url then return d.url end
  end
end

--- Opens a link target. Web and mail links go to the system opener; file links open
--- in Neovim, so a link can never launch a local program; anything else is refused.
local function open_url(url)
  if url:find('^https?://') or url:find('^mailto:') then return vim.ui.open(url) end
  local path = url:match('^file://[^/]*(/.*)$')
  if not path then
    return vim.notify('bureauless: not opening ' .. url, vim.log.levels.WARN)
  end
  path = path:gsub('#.*$', ''):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)
  if #api.nvim_tabpage_list_wins(0) > 1 then vim.cmd.wincmd('p') else vim.cmd.vsplit() end
  vim.cmd.edit(vim.fn.fnameescape(path))
end

--- One spelling for a key, whichever way it was written ("<f12>", "<F12>").
local function key_id(lhs) return vim.fn.keytrans(api.nvim_replace_termcodes(lhs, true, true, true)) end

--- Terminal-mode mappings, copied to insert mode for this buffer: Claude's prompt is where a
--- terminal's input would be. Read again each time, for mappings made since.
function Session:terminal_maps()
  local want = self.opts.terminal_maps
  for _, lhs in ipairs(self.tmaps or {}) do pcall(vim.keymap.del, 'i', lhs, { buffer = self.buf }) end
  self.tmaps = {}
  if not want then return end
  local only = type(want) == 'table' and {} or nil
  for _, k in ipairs(only and want or {}) do only[key_id(k)] = true end
  local taken = {}
  for _, m in ipairs(api.nvim_buf_get_keymap(self.buf, 'i')) do taken[key_id(m.lhs)] = true end
  for _, m in ipairs(api.nvim_get_keymap('t')) do
    local lhs = key_id(m.lhs)
    if not taken[lhs] and (not only or only[lhs]) then
      vim.keymap.set('i', m.lhs, m.callback or m.rhs or '', {
        buffer = self.buf, remap = m.noremap ~= 1, expr = m.expr == 1, silent = m.silent == 1,
        nowait = m.nowait == 1, replace_keycodes = m.replace_keycodes == 1,
        desc = 'bureauless: terminal mapping' .. (m.desc and ': ' .. m.desc or ''),
      })
      self.tmaps[#self.tmaps + 1] = m.lhs
    end
  end
end

--- `a A i I o O`. In the prompt box from anywhere: jump to the last known position
--- first. In a dialog: use it (InsertCharPre forwards every character).
function Session:enter_insert(key)
  if panes.active(self) and api.nvim_get_current_win() ~= self.box_win then
    api.nvim_set_current_win(self.box_win)
    self:update_modifiable()
  end
  local win = api.nvim_get_current_win()
  if not self.region and not self.dialog then
    -- The prompt box just disappeared: wait to see whether a dialog really took over.
    vim.wait(DIALOG_MS * 2, function() return self.region ~= nil or self.dialog end, 10)
  end
  if self.dialog and not self.region then
    self:set_dialog_insert(true)
    self:update_modifiable()
    local rows, crow, ccol = {}, self.vt:cursor()
    rows[crow + 1] = self.vt:row(crow)
    self:goto_claude_cursor(win, rows, crow, ccol)
    return api.nvim_feedkeys('i', 'ni', false)
  end
  if not self.region then return end -- still neither: nothing to type into
  if not self:cursor_in_region() then
    local lines, row, col = self:goto_lkl(win)
    if key == 'i' and col >= #lines[row + 1] and col > 0 then key = 'a' end
  end
  api.nvim_feedkeys(key, 'ni', false)
end

-- Keys with no character that a dialog may use. Without a mapping they would move the cursor
-- in the buffer, and an Alt key would end insert mode.
local DIALOG_KEYS = { '<PageUp>', '<PageDown>', '<Insert>', '<Home>', '<End>' }
for _, mod in ipairs({ 'S', 'C', 'M' }) do
  for _, key in ipairs({ 'Up', 'Down', 'Left', 'Right', 'Home', 'End' }) do
    DIALOG_KEYS[#DIALOG_KEYS + 1] = ('<%s-%s>'):format(mod, key)
  end
end
for b = 97, 122 do DIALOG_KEYS[#DIALOG_KEYS + 1] = ('<M-%s>'):format(string.char(b)) end

--- Other keys while typing into a dialog: those above, and Ctrl chords (ctrl+a "all
--- projects" in /resume, ...).
--- Mapped only for that time, so insert mode in the prompt box keeps the user's own
--- mappings. <C-h>, <C-i> and <C-m> are left alone: they are <BS>, <Tab> and
--- <CR>, which have mappings of their own. <C-n> and <C-p> do nothing: Claude would
--- move the selection, which is what the arrow keys are for.
function Session:dialog_keys(on)
  local interrupt = self.opts.keys.interrupt and keys.encode(self.opts.keys.interrupt)
  for _, lhs in ipairs(DIALOG_KEYS) do
    local bytes = keys.encode(lhs)
    if bytes ~= interrupt and not self.imap_keys[lhs] then
      if on then
        vim.keymap.set('i', lhs, function() self:dialog_send(bytes, true) end,
          { buffer = self.buf, nowait = true, desc = 'bureauless dialog' })
      else
        pcall(vim.keymap.del, 'i', lhs, { buffer = self.buf })
      end
    end
  end
  for b = 1, 26 do
    local ch = string.char(96 + b)
    local lhs = '<C-' .. ch .. '>'
    if not ('him'):find(ch, 1, true) and string.char(b) ~= interrupt and not self.imap_keys[lhs] then
      if on then
        vim.keymap.set('i', lhs, function()
          if ch ~= 'n' and ch ~= 'p' then self:dialog_send(string.char(b), true) end
        end,
          { buffer = self.buf, nowait = true, desc = 'bureauless dialog' })
      else
        pcall(vim.keymap.del, 'i', lhs, { buffer = self.buf })
      end
    end
  end
end

--- Short message on the command line, gone by itself after a moment.
function Session:echo(msg)
  self.hint_n = (self.hint_n or 0) + 1
  local n = self.hint_n
  -- a longer message would stop everything with a "Press ENTER" prompt
  api.nvim_echo({ { vim.fn.strcharpart(msg, 0, math.max(vim.v.echospace, 0)), 'Comment' } }, false, {})
  vim.defer_fn(function()
    if n == self.hint_n and api.nvim_get_mode().mode:find('^[niv]') then api.nvim_echo({ { '' } }, false, {}) end
  end, HINT_MS)
end

function Session:hint()
  self:echo(self.exited and 'Claude has exited, this buffer is read-only'
    or self.dialog and 'Read-only here: press i to use the dialog'
    or 'Read-only here: press i to go to the prompt')
end

function M.ignore_motion() end

-- Keys that change text, by how they read what follows them: nothing, a motion, a character.
local EDIT_KEYS = {
  n = { plain = { 'x', 'X', 's', 'S', 'D', 'C', 'R', 'p', 'P', 'J', '~', 'U', '.', '&', '<C-a>', '<C-x>',
    '<Del>', 'gp', 'gP', 'gJ' },
    motion = { 'c', 'd', '>', '<lt>', '=', '!', 'gq', 'gw', 'gu', 'gU', 'g~', 'g?' }, char = { 'r', 'gr' } },
  x = { plain = { 'c', 'd', 'x', 'X', 's', 'S', 'D', 'C', 'R', 'p', 'P', 'J', '~', 'u', 'U', 'I', 'A', '>', '<lt>', '=',
    '!', '<Del>', '<C-a>', '<C-x>', 'gq', 'gw', 'gu', 'gU', 'g~', 'g?', 'gp', 'gP', 'gJ' },
    motion = {}, char = { 'r' } },
}

--- While the cursor is outside the prompt box, keys that change text show a hint instead
--- of Neovim's "modifiable is off" error. The mappings only exist there, so inside the
--- prompt box the user's own mappings apply.
function Session:block_edits(on)
  if not self.imap_keys or (self.blocking or false) == on then return end
  self.blocking = on
  for mode, kinds in pairs(EDIT_KEYS) do
    for kind, list in pairs(kinds) do
      for _, lhs in ipairs(list) do
        if not on then
          pcall(vim.keymap.del, mode, lhs, { buffer = self.buf })
        else
          vim.keymap.set(mode, lhs, function()
            vim.schedule(function() self:hint() end)
            if kind == 'char' then
              pcall(vim.fn.getcharstr)
            elseif kind == 'motion' then -- swallow the motion too, or `ciw` would run `i`
              vim.go.operatorfunc = "v:lua.require'bureauless.session'.ignore_motion"
              return 'g@'
            end
            return ''
          end, { buffer = self.buf, expr = true, nowait = not lhs:find('^g') and lhs ~= '<lt>',
            desc = 'bureauless: read-only' })
        end
      end
    end
  end
end

--- A plain-text report of what the plugin sees and did, for bug reports: its state, Claude's
--- hidden screen, the end of the buffer, the keys it sent and Claude's recent raw output.
---@return string
function Session:debug_report()
  local out = { '== bureauless debug report', os.date('%Y-%m-%d %H:%M:%S'), 'nvim ' .. tostring(vim.version()), '' }
  local function add(title, lines)
    out[#out + 1] = '== ' .. title
    vim.list_extend(out, lines)
    out[#out + 1] = ''
  end
  local state = {}
  for _, k in ipairs({ 'where', 'dialog', 'dialog_title', 'dialog_insert', 'park', 'search_typing', 'own', 'guard',
    'mute', 'hold', 'stale', 'dirty_edit', 'shadow', 'claude_cur', 'lkl', 'submitted', 'extra_rows', 'hist_n', 'exited',
    'session_id' }) do
    state[#state + 1] = ('%s = %s'):format(k, vim.inspect(self[k], { newline = ' ', indent = '' }))
  end
  local r = self.region
  state[#state + 1] = 'region = ' .. (r and vim.inspect(r, { newline = ' ', indent = '' }) or 'nil')
  state[#state + 1] = ('screen = %dx%d, cursor %s, cursor visible %s'):format(self.vt.rows, self.vt.cols,
    vim.inspect({ self.vt:cursor() }), tostring(self.vt.cursor_visible))
  state[#state + 1] = 'mode = ' .. api.nvim_get_mode().mode
  add('state', state)
  local screen = {}
  for row = 0, self.vt.rows - 1 do screen[#screen + 1] = ('%3d|%s'):format(row, self.vt:row(row).text) end
  add('screen', screen)
  local valid = api.nvim_buf_is_valid(self.buf)
  add('buffer (last 60 lines)', valid and api.nvim_buf_get_lines(self.buf, -61, -1, false) or {})
  add('keys sent (oldest first)', self.keys_log or {})
  local raw = table.concat(self.out_log or {})
  add('output (last ' .. #raw .. ' bytes, escaped)', { (raw:gsub('[%z\1-\8\11-\31\127]', function(c)
    return ('\\x%02x'):format(c:byte())
  end)) })
  return table.concat(out, '\n')
end

--- Sends a key of Claude's that works on the prompt, after what was typed before it.
function Session:press(bytes)
  if self.hold and self.dirty_edit then return self:when_synced(function() self:send(bytes, true) end) end
  self:sync()
  self:send(bytes, true)
end

--- Sends the prompt. Claude empties its box, so the buffer does too, right away: text
--- typed next is a new prompt even if Claude is slow to redraw.
function Session:submit()
  if self.hold and not self.region.field then return self:when_synced(function() self:submit() end) end
  self:sync()
  if self.region.field then
    if not self:guarded() then self:send('\r', true) end
    return
  end
  local lines = self:region_lines()
  local rel, col = self:cursor_in_region()
  local before = rel and lines[rel + 1]:sub(1, col) or ''
  if self.shadow:find('^/') then self.command_at = uv.now() end -- may open a dialog
  if self.shadow:find('%S') and not self.shadow:find('^/') then self.prompted = true end
  -- the conversation shows the answer, however far up it was scrolled, and keeps following it
  -- till the user scrolls it
  self.follow, self.chase = true, true
  self:send('\r', true)
  -- Enter can also pick a completion (/command, @file) or, after a backslash, break the
  -- line. Then the new text is read from the screen.
  if self.shadow:find('^/') or before:find('@%S*$') or before:find('\\$') then
    self.hold = {}
    return
  end
  self.submitted = self.shadow:gsub('%s', '')
  self.sent[self.submitted] = self.shadow
  self.shadow, self.claude_cur, self.lkl, self.undos.prompt = '', 0, 0, nil
  -- Not left to `flush`, which may wait for a frame: until then the sent text would still be
  -- here, and one more character would make it a new prompt.
  self.rendering = true
  vim.bo[self.buf].modifiable = true
  api.nvim_buf_set_text(self.buf, self.region.start, 0, self.region.start + #lines - 1, #lines[#lines], {})
  self.region.count = 1
  self.rendering = false
  self:flush()
end

--- Moves the cursor in the prompt box as Claude would, or deletes up to there.
function Session:edit_motion(to)
  local lines, rel, col = self:region_lines(), self:cursor_in_region()
  local from = input.offset(lines, rel, col)
  local kind = to:gsub('^delete_', '')
  local row2, col2 = input.position(lines, input.motion(table.concat(lines, '\n'), from, kind))
  local top = self.region.start
  if kind == to then return api.nvim_win_set_cursor(0, { top + row2 + 1, col2 }) end
  if row2 < rel or row2 == rel and col2 < col then rel, col, row2, col2 = row2, col2, rel, col end
  api.nvim_buf_set_text(self.buf, top + rel, col, top + row2, col2, {})
end

function Session:keymaps()
  local o = self.opts.keys
  local function map(mode, lhs, fn, expr)
    vim.keymap.set(mode, lhs, fn, { buffer = self.buf, nowait = true, expr = expr, desc = 'bureauless' })
  end
  local function fallback(lhs) api.nvim_feedkeys(termcodes(lhs), 'ni', false) end
  local function at_start()
    local rel, col = self:cursor_in_region()
    return rel == 0 and col == 0
  end

  for _, k in ipairs({ 'a', 'A', 'i', 'I', 'o', 'O' }) do
    map('n', k, function() self:enter_insert(k) end)
  end

  -- gg and G stay in the prompt box, a count being a line of it; in the log they go to its ends.
  local function log_end(last)
    if panes.active(self) then api.nvim_set_current_win(self.log_win) end
    if last and panes.active(self) then return api.nvim_win_set_cursor(0, { math.max(self.box_top, 1), 0 }) end
    vim.cmd('normal! ' .. (last and 'G' or 'gg'))
  end
  for lhs, last in pairs({ gg = false, G = true }) do
    map({ 'n', 'x' }, lhs, function()
      local r, n = self.region, vim.v.count
      if panes.active(self) and api.nvim_get_current_win() == self.log_win and n == 0 then
        -- a selection stays in its window
        if api.nvim_get_mode().mode ~= 'n' then
          return api.nvim_win_set_cursor(0, { last and math.max(self.box_top, 1) or 1, 0 })
        end
        return log_end(last)
      end
      if not r then return vim.cmd('normal! ' .. (n > 0 and n or '') .. lhs) end
      local row = r.start + (n > 0 and math.min(n, r.count) or last and r.count or 1)
      local line = api.nvim_buf_get_lines(self.buf, row - 1, row, false)[1] or ''
      api.nvim_win_set_cursor(0, { row, #line:match('^%s*') })
    end)
  end
  if o.conversation_top then map('n', o.conversation_top, function() log_end(false) end) end
  if o.conversation_bottom then map('n', o.conversation_bottom, function() log_end(true) end) end
  for _, lhs in ipairs({ '<PageUp>', '<PageDown>', '<C-f>', '<C-b>', '<C-d>', '<C-u>' }) do
    map({ 'n', 'x' }, lhs, function() panes.scroll(self, lhs) end)
  end
  -- In Visual mode `$` takes the line break too, and on the last line of the prompt (or of an
  -- answer) that is the border under it: a delete would reach outside and be undone. There it
  -- stops on the last character.
  map('x', '$', function()
    local rel = vim.v.count1 == 1 and self:cursor_in_region()
    if not (rel and rel == math.max(self.region.count, 1) - 1) then return '$' end
    return '<Cmd>call cursor(0, max([1, col("$") - 1]))<CR>'
  end, true)
  map('n', 'u', function() self:undo(vim.v.count1) end)
  map('n', '<C-r>', function() self:undo(vim.v.count1, true) end)
  map('n', 'gi', function() self:enter_insert('i') end)
  map('n', 'gI', function() self:enter_insert('I') end)
  -- Looking up the word under the cursor has nothing to look in here.
  map({ 'n', 'x' }, 'K', function() end)

  if o.open_link then
    map('n', o.open_link, function()
      local url = self:link_under_cursor()
      if url then open_url(url) else fallback(o.open_link) end
    end)
  end

  -- Insert mode. `prompt` handles the key inside the prompt box and returns true when
  -- it did; otherwise the key keeps its usual meaning. In a dialog every key here is
  -- sent to Claude (`dialog` bytes, or the key itself).
  local imaps = {
    ['<BS>'] = { prompt = at_start }, -- nothing to delete before the start
    ['<C-w>'] = { prompt = at_start },
    ['<C-u>'] = { prompt = at_start },
    ['<Up>'] = { prompt = function() -- first line: Claude's history, as in Claude
      if self:cursor_in_region() ~= 0 then return false end
      self:press(KEY_UP)
      return true
    end },
    ['<Down>'] = { prompt = function()
      if self:cursor_in_region() ~= self.region.count - 1 then return false end
      self:press(KEY_DOWN)
      return true
    end },
    ['<Left>'] = {}, ['<Right>'] = {}, ['<Home>'] = {}, ['<End>'] = {},
    ['<Del>'] = { prompt = function() -- nothing to delete after the end
      local rel, col = self:cursor_in_region()
      return rel == self.region.count - 1 and col >= #self:region_lines()[rel + 1]
    end },
  }
  if o.submit then
    imaps[o.submit] = { dialog = '\r', prompt = function() self:submit(); return true end }
  end
  local opens = { ['\27p'] = true, ['\27t'] = true, ['\18'] = true } -- keys that open a dialog, like a /command
  local function pass(lhs, to)
    local bytes = to and keys.encode(to)
    if bytes then
      imaps[lhs] = { dialog = bytes, prompt = function()
        if opens[bytes] then self.command_at = uv.now() end
        self:press(bytes)
        return true
      end }
    end
  end
  for lhs, to in pairs(o.shortcuts or {}) do pass(lhs, to) end
  for _, lhs in ipairs(o.passthrough.i or {}) do pass(lhs, config.insert_remap[lhs] or lhs) end
  if o.delete_to_end then
    imaps[o.delete_to_end] = { dialog = '\11', prompt = function()
      local c, line = api.nvim_win_get_cursor(0), api.nvim_get_current_line()
      if c[2] < #line then
        api.nvim_buf_set_text(self.buf, c[1] - 1, c[2], c[1] - 1, #line, {})
      elseif self:cursor_in_region() < self.region.count - 1 then
        api.nvim_buf_set_text(self.buf, c[1] - 1, c[2], c[1], 0, {})
      end
      return true
    end }
  end
  for lhs, to in pairs(o.motions or {}) do
    if to then
      imaps[lhs] = { prompt = function()
        if to == 'line_end' and vim.fn.pumvisible() == 1 then return false end -- <C-e> closes the menu
        self:edit_motion(to)
        return true
      end }
    end
  end
  for _, lhs in ipairs(o.newline or {}) do
    imaps[lhs] = { dialog = '\n', prompt = function()
      -- while messages wait in Claude's queue, its ctrl+enter sends them now
      if lhs == '<C-CR>' and self:queued() then self:press('\24\19') else fallback('<CR>') end
      return true
    end }
  end
  self.imap_keys = imaps
  for lhs, h in pairs(imaps) do
    local dialog = h.dialog or keys.encode(lhs)
    map('i', lhs, function()
      if self.dialog_insert then
        if dialog then self:dialog_send(dialog, true) end
      elseif not (h.prompt and self:cursor_in_region() and h.prompt()) then
        fallback(lhs)
      end
    end)
  end

  if o.interrupt then
    map({ 'n', 'i' }, o.interrupt, function()
      if api.nvim_get_mode().mode:find('^i') then
        if self.search_typing then -- typing into a search or a free text option: back to picking
          self.search_typing = false
          return self:flush()
        elseif not self.dialog_insert and self.region and self.region.field then
          return api.nvim_feedkeys(vim.keycode('<Esc>'), 'ni', false) -- before keys still waiting
        end
      end
      self:sync()
      self:send('\27', true, true)
    end)
  end
  if o.maximize then
    imaps[o.maximize] = {} -- the dialog keys leave it alone
    map({ 'n', 'i' }, o.maximize, function()
      self.maximized = not self.maximized
      panes.layout(self)
    end)
  end
  if o.esc_interrupts then map('n', '<Esc>', function() self:send('\27', true, true) end) end
  for _, lhs in ipairs(o.passthrough.n or {}) do
    local bytes = keys.encode(lhs)
    if bytes then
      -- in a dialog these can pick an option, which is for insert mode
      map('n', lhs, function() if self.dialog then self:hint() else self:send(bytes, true) end end)
    end
  end
  self:update_modifiable()
end

M.Session = Session
return M
