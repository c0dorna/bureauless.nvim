-- The session as two windows on its one buffer: the log above (the conversation, scrolled
-- freely) and the box below (from the prompt box's top border, or a dialog's, to the end,
-- always in view). Window keys (<C-w>j, <C-w>k) move between them; j and k past the edge
-- carry on in the other one; coming from any other window lands in the box.
local api = vim.api
local M = {}

local ns = api.nvim_create_namespace('bureauless_focus')
local MIN_LOG = 3 -- fewer rows than this for the log: one window, as without the split

-- The focused one's frame, in the background only: the box's border rows, or the log's first
-- and last rows, and the first and last columns of either.
api.nvim_set_hl(0, 'BureaulessFocus', { default = true, bg = '#006f7a', ctermbg = 30 })
api.nvim_set_hl(0, 'BureaulessFocusLog', { default = true, bg = '#6f6000', ctermbg = 58 })

--- The rows between the two take the buffer's background, not the status line's.
local function separator_colors()
  api.nvim_set_hl(0, 'BureaulessSeparator', { bg = api.nvim_get_hl(0, { name = 'Normal', link = false }).bg })
end
separator_colors()
api.nvim_create_autocmd('ColorScheme', {
  group = api.nvim_create_augroup('bureauless.panes', {}), callback = separator_colors,
})

local function valid(win) return win and api.nvim_win_is_valid(win) end

--- Whether `s` shows as a pair right now.
function M.active(s)
  -- both still show the session: another one may have taken the window since (`:BL` in it)
  return valid(s.box_win) and valid(s.log_win) and api.nvim_win_get_buf(s.box_win) == s.buf
    and api.nvim_win_get_buf(s.log_win) == s.buf
end

--- Height of the whole area: what the emulator is sized to.
function M.height(s)
  if not M.active(s) then return nil end
  return api.nvim_win_get_height(s.box_win) + api.nvim_win_get_height(s.log_win) + 1
end

local sessions = setmetatable({}, { __mode = 'v' }) -- buffer -> session, for drawing the frame

--- Byte range of the character on display column `col` (0-based) of `line`, if it reaches it.
local function cell(line, col)
  local w, i = 0, 1
  while i <= #line do
    local ch = line:match('^[%z\1-\127\194-\244][\128-\191]*', i) or line:sub(i, i)
    local cw = ch == '\t' and 8 - w % 8 or vim.fn.strdisplaywidth(ch)
    if col < w + cw then return i - 1, i - 1 + #ch end
    w, i = w + cw, i + #ch
  end
end

--- The inline text drawn before `row`'s text (the prompt's marker or indent), as chunks.
local function prefix(buf, row)
  local chunks = {}
  local marks = api.nvim_buf_get_extmarks(buf, -1, { row, 0 }, { row, 0 }, { details = true, type = 'virt_text' })
  for _, m in ipairs(marks) do
    if m[4].virt_text_pos == 'inline' then vim.list_extend(chunks, m[4].virt_text) end
  end
  return chunks
end

--- The frame of the focused one of the pair `win`, rows `top` to `last` (0-based) shown: as
--- { row, col, end_col } for text, or { row, win_col, text, hl } for cells drawn over (inline
--- text, or past the text's end). Marks of a row painted edge to edge carry `whole`.
function M.frame(s, win, top, last)
  local out, lines = {}, api.nvim_buf_get_lines(s.buf, top, last + 1, false)
  local width = api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
  -- the box's frame ends at its second border (the prompt box's bottom one), not its footer
  if win == s.box_win then
    local borders = 0
    for i, line in ipairs(lines) do
      if line:find('^─') then borders = borders + 1 end
      if borders == 2 then
        lines, last = vim.list_slice(lines, 1, i), top + i - 1
        break
      end
    end
  end
  for i, line in ipairs(lines) do
    local row = top + i - 1
    local pre = prefix(s.buf, row)
    if win == s.log_win and (row == top or row == last) or win == s.box_win and line:find('^─') then
      -- the whole row: its text, then blanks to the edge (ephemeral marks cannot fill a row)
      local used = vim.fn.strdisplaywidth(line)
      for _, chunk in ipairs(pre) do used = used + vim.fn.strdisplaywidth(chunk[1]) end
      if #line > 0 then out[#out + 1] = { row, col = 0, end_col = #line, whole = true } end
      if used < width then out[#out + 1] = { row, win_col = used, text = (' '):rep(width - used), whole = true } end
    end
    for _, c in ipairs({ 0, width - 1 }) do
      local at, done = 0, false
      for _, chunk in ipairs(pre) do
        local b, e = cell(chunk[1], c - at)
        if b then
          out[#out + 1] = { row, win_col = c, text = chunk[1]:sub(b + 1, e), hl = chunk[2] }
          done = true
          break
        end
        at = at + vim.fn.strdisplaywidth(chunk[1])
      end
      if not done then
        local b, e = cell(line, c - at)
        out[#out + 1] = b and { row, col = b, end_col = e } or { row, win_col = c, text = ' ' }
      end
    end
  end
  return out
end

-- Above the colors of Claude's text (extmarks of the default priority), so its background wins.
local PRIORITY = 10000
local drawing = {} -- window -> { group, row -> marks } for the redraw going on

api.nvim_set_decoration_provider(ns, {
  on_win = function(_, win, buf, top)
    drawing[win] = nil
    local s = sessions[buf]
    if s and win == s.head_win and s.head_last and M.active(s) and s.box_win == api.nvim_get_current_win() then
      -- the head of a question over the box: framed as the box's rows it covers
      local rows = { group = 'BureaulessFocus' }
      for _, m in ipairs(M.frame(s, s.box_win, s.box_top, s.head_last - 1)) do
        local row = m[1] - s.box_top
        rows[row] = rows[row] or {}
        table.insert(rows[row], m)
      end
      drawing[win] = rows
      return true
    end
    if not (s and not s.destroyed and M.active(s) and win == api.nvim_get_current_win()) then return false end
    if win ~= s.log_win and win ~= s.box_win then return false end
    local last = win == s.box_win and api.nvim_buf_line_count(buf) - 1
      or api.nvim_win_text_height(win, { start_row = top, max_height = api.nvim_win_get_height(win) }).end_row
    if win == s.log_win and s.box_top then last = math.min(last, s.box_top - 1) end
    local rows = { group = win == s.box_win and 'BureaulessFocus' or 'BureaulessFocusLog' }
    for _, m in ipairs(M.frame(s, win, top, last)) do
      rows[m[1]] = rows[m[1]] or {}
      table.insert(rows[m[1]], m)
    end
    drawing[win] = rows
    return true
  end,
  -- highlights put in place by the line being drawn, which is where they take effect
  on_line = function(_, win, buf, row)
    local rows = drawing[win]
    local group = rows and rows.group
    for _, m in ipairs(rows and rows[row] or {}) do
      local opts = { ephemeral = true, priority = PRIORITY }
      if m.col then
        opts.end_col, opts.hl_group = m.end_col, group
      else
        local hl = type(m.hl) == 'table' and vim.list_extend(vim.deepcopy(m.hl), { group }) or { m.hl, group }
        opts.virt_text, opts.virt_text_win_col = { { m.text, m.hl and hl or group } }, m.win_col
      end
      pcall(api.nvim_buf_set_extmark, buf, ns, row, m.col or 0, opts)
    end
  end,
})

local function separator(s)
  if valid(s.log_win) then vim.wo[s.log_win].statusline = '%#BureaulessSeparator# ' end
end

--- After a focus change: both windows are drawn again, with or without their frame.
local function mark(s)
  separator(s)
  for _, w in ipairs({ s.box_win, s.log_win }) do
    if valid(w) then pcall(api.nvim__redraw, { win = w, valid = false, flush = false }) end
  end
end

--- Opens the log above the box, when there is room for both.
local function split(s)
  if not valid(s.box_win) or valid(s.log_win) or api.nvim_win_get_height(s.box_win) < MIN_LOG + 5 then return end
  s.splitting = true
  s.log_win = api.nvim_open_win(s.buf, false, { split = 'above', win = s.box_win, height = MIN_LOG })
  s.splitting = nil
  s:setup_window(s.log_win)
  vim.w[s.log_win].airline_disabled = 1 -- its status line is the rule above the box
  s.box_top = nil
end

--- First line (1-based) of the box the cursor may stand on: the prompt's, or the dialog's
--- below its border.
local function box_first(s)
  return math.min(s.region and s.region.start + 1 or s.box_top + 2, api.nvim_buf_line_count(s.buf))
end

--- Whether window `w` cuts the pair: beside one of the two only, or between them.
local function cut(s, w)
  if not M.active(s) then return false end
  local lp, bp = api.nvim_win_get_position(s.log_win), api.nvim_win_get_position(s.box_win)
  if lp[2] ~= bp[2] or api.nvim_win_get_width(s.log_win) ~= api.nvim_win_get_width(s.box_win) then return true end
  local row = api.nvim_win_get_position(w)[1]
  return row > lp[1] and row < bp[1]
end

--- Splits the session's window `win` into the pair; `win` becomes the box.
function M.attach(s, win)
  sessions[s.buf] = s
  s.box_win = win
  split(s)
  local group = s.augroup
  api.nvim_create_autocmd('QuitPre', {
    group = group, callback = function()
      s.quitting = true
      vim.schedule(function() s.quitting = nil end)
    end,
  })
  api.nvim_create_autocmd('WinEnter', {
    group = group, callback = function()
      local cur, prev = api.nvim_get_current_win(), vim.fn.win_getid(vim.fn.winnr('#'))
      -- from another window the pair is one window: always the box
      if cur == s.log_win and prev ~= s.box_win and valid(s.box_win) then
        vim.schedule(function()
          if valid(s.box_win) and api.nvim_get_current_win() == s.log_win then api.nvim_set_current_win(s.box_win) end
        end)
      elseif cur == s.box_win and s.box_top and api.nvim_win_get_cursor(cur)[1] <= s.box_top + 1 then
        api.nvim_win_set_cursor(cur, { box_first(s), 0 }) -- not on the border
      end
      mark(s)
    end,
  })
  -- One closed closes both. When the other is the last window, :q goes on to quit Neovim
  -- (as from one window, Claude's work guards it); anything else leaves the pair as it was.
  api.nvim_create_autocmd('WinClosed', {
    group = group, callback = function(ev)
      local closed = tonumber(ev.match)
      if closed ~= s.box_win and closed ~= s.log_win then return end
      M.close_head(s) -- not one more window, to the check below
      local other, quitting = closed == s.box_win and s.log_win or s.box_win, s.quitting
      s.box_win, s.log_win = other, nil
      vim.schedule(function()
        if not valid(other) or s.destroyed then return end
        if #api.nvim_list_wins() > 1 then return pcall(api.nvim_win_close, other, false) end
        if quitting then pcall(api.nvim_win_call, other, vim.cmd.quit) end
        split(s)
      end)
    end,
  })
  -- Another buffer in the box (`:enew`, a new session) takes the place of the pair: the log
  -- goes with it, rather than staying behind as a window of its own.
  api.nvim_create_autocmd('BufWinEnter', {
    group = group, callback = function()
      local cur = api.nvim_get_current_win()
      if s.splitting or cur ~= s.box_win or api.nvim_win_get_buf(cur) == s.buf then return end
      M.close_head(s)
      local log = s.log_win
      s.box_win, s.log_win = nil, nil
      if valid(log) and api.nvim_win_get_buf(log) == s.buf and #api.nvim_tabpage_list_wins(0) > 1 then
        if not pcall(api.nvim_win_close, log, false) then
          vim.schedule(function() if valid(log) then pcall(api.nvim_win_close, log, false) end end)
        end
      end
    end,
  })
  -- nested: entering the other window is seen by WinEnter handlers (focus marks, status lines)
  api.nvim_create_autocmd('CursorMoved', {
    group = group, buffer = s.buf, nested = true, callback = function() M.cross(s) end,
  })
  api.nvim_create_autocmd('WinNew', {
    group = group, callback = function()
      if s.splitting then return end
      -- split off the pair: it shows the session now, though `:vsplit file` puts the file in it
      -- before the split can be moved
      local cur = api.nvim_get_current_win()
      local off = api.nvim_win_get_buf(cur) == s.buf and cur or nil
      vim.schedule(function()
        for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do
          -- a split moved before this one closes windows on the way
          if valid(w) and (api.nvim_win_get_buf(w) == s.buf or w == off and cut(s, w)) and w ~= s.box_win
              and w ~= s.log_win and api.nvim_win_get_config(w).relative == ''
              and valid(s.box_win) and api.nvim_win_get_tabpage(w) == api.nvim_win_get_tabpage(s.box_win) then
            M.resplit(s, w)
          end
        end
      end)
    end,
  })
end

--- The session shown again in `win` after another buffer took its pair's place: a pair again.
function M.show(s, win)
  if not sessions[s.buf] or s.splitting or s.destroyed or M.active(s) then return end
  if valid(s.box_win) and api.nvim_win_get_buf(s.box_win) == s.buf then return end
  s.box_win = win
  split(s)
end

--- Whether `win` sits in a row (side by side with its neighbours) in the layout.
local function in_row(win, node, kind)
  if node[1] == 'leaf' then return node[2] == win and kind == 'row' or nil end
  for _, child in ipairs(node[2]) do
    local found = in_row(win, child, node[1])
    if found ~= nil then return found end
  end
end

--- A window split off one of the pair: the split goes around the pair instead, and shows
--- what the split opened (`:vsplit file`) or else what `on_split` opens in it, rather than the
--- session a second time. The new window is the side the cursor is on after the split.
function M.resplit(s, new)
  if not (valid(new) and M.active(s)) or s.destroyed then return end
  local p, lp, bp = api.nvim_win_get_position(new), api.nvim_win_get_position(s.log_win),
    api.nvim_win_get_position(s.box_win)
  local vertical = in_row(new, vim.fn.winlayout()) or false
  -- beside the one it was split off, which may stand further right than the other
  local dir = vertical and (p[2] < math.max(lp[2], bp[2]) and 'left' or 'right') or (p[1] < lp[1] and 'above' or 'below')
  local size = vertical and api.nvim_win_get_width(new) or api.nvim_win_get_height(new)
  local cur = api.nvim_get_current_win()
  local enter = cur == new
  -- the cursor already went back to the session's side (as `:vs<CR><C-w>w` does): the new window
  -- is taken to be that side, and the session the other one
  if cur == s.box_win or cur == s.log_win then
    dir, enter = ({ left = 'right', right = 'left', above = 'below', below = 'above' })[dir], true
  end
  -- what the split opened already (`:vsplit file`) goes along, where it was in it
  local shown = api.nvim_win_get_buf(new)
  local opened, at = shown ~= s.buf and shown or nil, api.nvim_win_get_cursor(new)
  pcall(api.nvim_win_close, new, true)
  M.detach(s) -- the box alone, so the split divides the whole pair
  local buf = opened or api.nvim_create_buf(true, false)
  s.splitting = true
  local win = api.nvim_open_win(buf, true, { split = dir, win = s.box_win, [vertical and 'width' or 'height'] = size })
  split(s)
  s.splitting = nil
  if opened then
    pcall(api.nvim_win_set_cursor, win, at)
  elseif s.opts.on_split then -- with the new window current, as commands like :edit act on that one
    s.opts.on_split(win)
  end
  if not enter and valid(s.box_win) then api.nvim_set_current_win(s.box_win) end
  if not opened and api.nvim_win_get_buf(win) ~= buf and api.nvim_buf_is_valid(buf) then
    pcall(api.nvim_buf_delete, buf, {})
  end
end

local function set_top(win, top)
  api.nvim_win_call(win, function() vim.fn.winrestview({ topline = top, skipcol = 0 }) end)
end

--- Runs a scrolling command (`keys`, e.g. <PageDown>) in the focused one of the pair, leaving
--- the cursor in that one: a page up or down does not carry on into the other.
function M.scroll(s, keys)
  local cur = api.nvim_get_current_win()
  vim.cmd('normal! ' .. (vim.v.count > 0 and vim.v.count or '') .. api.nvim_replace_termcodes(keys, true, false, true))
  if not (M.active(s) and s.box_top) or api.nvim_get_current_win() ~= cur then return end
  local row = api.nvim_win_get_cursor(cur)[1]
  if cur == s.log_win and row > s.box_top then
    api.nvim_win_set_cursor(cur, { math.max(s.box_top, 1), 0 })
  elseif cur == s.box_win and row <= s.box_top then
    api.nvim_win_set_cursor(cur, { s.box_top + 1, 0 })
  end
  M.pin(s)
end

--- j, k or any motion past the edge between the two continues in the other window. A
--- selection cannot span two windows: in Visual mode the cursor stops at the edge.
function M.cross(s)
  if not (M.active(s) and s.box_top) then return end
  local cur = api.nvim_get_current_win()
  local row = api.nvim_win_get_cursor(cur)[1] - 1
  local to
  if cur == s.log_win and row >= s.box_top then to = s.box_win
  elseif cur == s.box_win and row < s.box_top then to = s.log_win end
  if not to then return end
  -- an edit may have taken lines away since the box was laid out
  local n = api.nvim_buf_line_count(s.buf)
  local edge = math.min(cur == s.log_win and math.max(s.box_top, 1) or s.box_top + 1, n)
  if api.nvim_get_mode().mode:find('^[vV\22]') then
    local line = api.nvim_buf_get_lines(s.buf, edge - 1, edge, false)[1] or ''
    return api.nvim_win_set_cursor(cur, { edge, math.min(api.nvim_win_get_cursor(cur)[2], math.max(#line - 1, 0)) })
  end
  local col = api.nvim_win_get_cursor(cur)[2]
  -- the window left keeps its view: its cursor back inside its own part
  api.nvim_win_set_cursor(cur, { edge, 0 })
  if cur == s.box_win then M.pin(s) end
  local land = to == s.box_win and math.max(row + 1, box_first(s)) or row + 1 -- past the border
  api.nvim_win_set_cursor(to, { math.min(land, n), land == row + 1 and col or 0 })
  api.nvim_set_current_win(to)
end

--- Top line that puts line `last` (1-based) on the last row of `win`.
local function top_for(win, last)
  local h, top = api.nvim_win_get_height(win), math.max(1, last - api.nvim_win_get_height(win) + 1)
  while top < last and api.nvim_win_text_height(win, { start_row = top - 1, end_row = last - 1 }).all > h do
    top = top + 1
  end
  return top
end

--- Rows lines `a` to `b` (1-based) take in `win`.
local function rows(win, a, b)
  return b < a and 0 or api.nvim_win_text_height(win, { start_row = a - 1, end_row = b - 1 }).all
end

function M.close_head(s)
  if valid(s.head_win) then pcall(api.nvim_win_close, s.head_win, true) end
  s.head_win, s.head_last = nil, nil
end

--- A question taller than the box keeps its head on the box's top rows, in a window of its own
--- over them, while the rest scrolls under it: the question and its options while an answer is
--- typed (only the question when those take too much room), the question alone while one is
--- chosen. `s.keep` (the option chosen) or else the cursor stays in view below it.
local function head(s)
  local first, h, last = s.box_top + 1, 0, nil
  local room = api.nvim_win_get_height(s.box_win) - 2
  for _, l in ipairs(not s.box_fits and { s.head, s.head_min } or {}) do
    h = rows(s.box_win, first, l)
    if h > 0 and h <= room then last = l; break end
  end
  if not last then return M.close_head(s) end
  -- a copy of those lines, with their colors: another window on the buffer would be one more
  -- for everything that looks for the windows showing it
  local buf = s.head_buf
  if not (buf and api.nvim_buf_is_valid(buf)) then
    buf = api.nvim_create_buf(false, true)
    s.head_buf, sessions[buf] = buf, s
  end
  api.nvim_buf_set_lines(buf, 0, -1, false, api.nvim_buf_get_lines(s.buf, first - 1, last, false))
  api.nvim_buf_clear_namespace(buf, -1, 0, -1)
  for _, m in ipairs(api.nvim_buf_get_extmarks(s.buf, -1, { first - 1, 0 }, { last - 1, -1 },
    { details = true, overlap = true })) do
    local row, col, d = m[2] - first + 1, m[3], m[4]
    local id = d.ns_id
    d.ns_id, d.invalid = nil, nil
    if row < 0 then row, col = 0, 0 end
    if d.end_row then d.end_row, d.strict = d.end_row - first + 1, false end
    pcall(api.nvim_buf_set_extmark, buf, id, row, col, d)
  end
  local cfg = { relative = 'win', win = s.box_win, row = 0, col = 0, width = api.nvim_win_get_width(s.box_win),
    height = h, focusable = false, style = 'minimal', zindex = 10 }
  if valid(s.head_win) then
    api.nvim_win_set_config(s.head_win, cfg)
  else
    cfg.noautocmd = true
    s.head_win = api.nvim_open_win(buf, false, cfg)
    local wo = vim.wo[s.head_win][0]
    wo.wrap, wo.fillchars = true, 'eob: '
    local hl = vim.wo[s.box_win].winhighlight
    wo.winhighlight = 'NormalFloat:Normal' .. (hl ~= '' and ',' .. hl or '')
  end
  s.head_last = last
  -- what is worked on stays in view under it
  local box = s.box_win
  local cur, keep = api.nvim_win_get_cursor(box), s.keep
  if not (keep and keep[1] and keep[2]) then
    -- the cursor, in what is typed: one line wrapped on many rows, so by rows
    local row = vim.fn.screenpos(box, cur[1], cur[2] + 1).row - api.nvim_win_get_position(box)[1] - 1
    if row >= 0 and row < h then
      vim.wo[box].smoothscroll = true
      api.nvim_win_call(box, function() vim.cmd('normal! ' .. (h - row) .. '\25') end)
    end
    return
  end
  cur = cur[1]
  local top = vim.fn.line('w0', box)
  if rows(box, top, keep[1] - 1) < h or rows(box, top, keep[2]) > api.nvim_win_get_height(box) then
    top = math.max(top_for(box, keep[2]), first)
    if rows(box, top, keep[1] - 1) < h then -- taller than the rows left: from its start
      top = keep[1]
      while top > first and rows(box, top, keep[1] - 1) < h do top = top - 1 end
    end
    if cur < top or cur > keep[2] then api.nvim_win_set_cursor(box, { keep[1], 0 }) end
    set_top(box, top)
  end
end

--- After a redraw: the box shows from `top` (0-based line) to the end, as tall as it needs
--- (scrolling within that when it cannot fit); the log never shows the box's lines, and keeps
--- following the end if it showed it. `first`: the box's first line the cursor may be on.
function M.layout(s, top, first)
  if not M.active(s) then return M.close_head(s) end
  local n = api.nvim_buf_line_count(s.buf)
  local follow = s.follow or s.chase or not s.box_top or vim.fn.line('w$', s.log_win) >= s.box_top
  s.follow = nil
  top = math.min(top or s.box_top or n - 1, n - 1)
  s.box_top = top
  local total = M.height(s)
  local need = api.nvim_win_text_height(s.box_win, { start_row = top }).all
  -- a conversation shorter than the log leaves the box the rows it does not use (each line
  -- takes a row at least, so a long one is never measured)
  local log_need = top >= total and total
    or top > 0 and api.nvim_win_text_height(s.log_win, { start_row = 0, end_row = top - 1 }).all or 1
  -- at most half, scrolling within, so the conversation stays readable however much is typed;
  -- a panel the user opened takes what it needs
  local most = s.own and total - 1 - MIN_LOG or math.max(math.floor((total - 1) / 2), 1)
  local box_h = s.maximized and total - 2 or math.max(1, math.min(need, most), total - 1 - log_need)
  if api.nvim_win_get_height(s.box_win) ~= box_h then
    api.nvim_win_set_height(s.box_win, box_h)
  end
  s.box_fits = need <= box_h
  M.pin(s)
  head(s)
  if top == 0 then
    set_top(s.log_win, 1)
    s.follow = follow -- nothing above the box for a moment (Claude drawing all again): keeps following
  elseif follow or vim.fn.line('w$', s.log_win) > top then
    set_top(s.log_win, top_for(s.log_win, top))
    -- with its cursor at the end too, a resize (which keeps the cursor in view) keeps it there
    if follow and api.nvim_get_current_win() ~= s.log_win then api.nvim_win_set_cursor(s.log_win, { top, 0 }) end
  end
  -- each window's cursor stays in its own part, or entering it would carry on into the other
  if api.nvim_win_get_cursor(s.log_win)[1] > top then api.nvim_win_set_cursor(s.log_win, { math.max(top, 1), 0 }) end
  if api.nvim_win_get_cursor(s.box_win)[1] <= top then
    api.nvim_win_set_cursor(s.box_win, { math.min(first or top + 2, n), 0 })
  end
  s.log_seen = vim.fn.line('w0', s.log_win)
  mark(s)
end

--- After scrolling: the box stays on its lines, and the log may not scroll into them.
function M.pin(s)
  if not (M.active(s) and s.box_top) then return end
  local box_top = vim.fn.getwininfo(s.box_win)[1].topline
  if box_top < s.box_top + 1 or s.box_fits and box_top ~= s.box_top + 1 then
    set_top(s.box_win, s.box_top + 1)
  elseif not s.box_fits then
    -- never past its end, blank rows under the prompt (Neovim keeps the view it had while the
    -- box was shorter, its cursor at the end, when it grows back)
    local last = top_for(s.box_win, api.nvim_buf_line_count(s.buf))
    if box_top > last then set_top(s.box_win, math.max(last, s.box_top + 1)) end
  end
  if vim.fn.line('w$', s.log_win) > s.box_top and s.box_top > 0 then
    set_top(s.log_win, top_for(s.log_win, s.box_top))
  end
  s.log_seen = vim.fn.line('w0', s.log_win) -- where it was left, to tell the user's scrolling
end

--- Back to the box's window alone, for closing.
function M.detach(s)
  M.close_head(s)
  if valid(s.log_win) and #api.nvim_tabpage_list_wins(0) > 1 then
    local log = s.log_win
    s.log_win = nil
    pcall(api.nvim_win_close, log, true)
  end
  s.log_win = nil
end

return M
