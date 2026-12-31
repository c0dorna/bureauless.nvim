-- Modes and dialogs, from a stand-in for Claude: a shell script that draws a prompt box
-- or a dialog and writes down the keys it gets. A second Neovim runs the plugin, because
-- only a Neovim with a user interface stays in insert mode between keys.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h')

-- Keys P, N, L, H, X, Y, S, Q, R, V, W, T, U, E, G, J and K come from the test and change the screen; they are not recorded.
local SCRIPT = [[
stty raw -echo
rule=$(printf '─%.0s' $(seq 80))
draw() { printf '\033[?2026h\033[H\033[2J%b\033[?2026l' "$1"; }
prompt() { draw "chat\r\n$rule\r\n❯ \r\n$rule\r\n  footer\033[3;3H\033[?25h"; }
options() { draw "chat\r\n$rule\r\n $1\r\n\r\n❯ 1. Yes\r\n  2. No\r\n\r\nEsc to cancel\033[5;3H\033[?25l"; }
search() { draw "chat\r\n$rule\r\n Search\r\n\r\n ⌕ \r\n\r\nEsc to cancel\033[5;4H\033[?25h"; }
panel() { draw "$1\r\n\r\nfooter esc to close\033[1;3H\033[?25l"; }
busy() { draw "chat\r\n$rule\r\n❯ \r\n$rule\r\n  mode · esc to interrupt\033[3;3H\033[?25h"; }
case " $0 $* " in *' --resume '*) options 'Resume?' ;; *' trust '*) options 'Trust this folder?' ;; *) prompt ;; esac # as `claude --resume`, or a first start in a folder
while IFS= read -rsn1 k; do
  case $k in
    P) prompt ;; N) busy ;; H) options "Tall?$(printf '\\r\\n  more %s' $(seq 10))" ;; L) printf 'line %s\r\n' $(seq 60); printf '%b' "$rule\r\n❯ \r\n$rule\r\n  footer\033[2A\033[3G" ;; X) options 'First?' ;; Y) options 'Second?' ;; S) search ;;
    Q) options 'Ask  Color   Pets\r\n Color?' ;; R) options 'Ask  Color ✔  Pets\r\n Pets?' ;;
    V) options 'Bash command\r\n ls' ;; W) options 'Bash command\r\n rm (all) 2' ;;
    T) panel "chat\r\n$rule\r\n  Settings  Usage  Stats" ;; U) panel 'tall page' ;;
    E) draw "chat\r\n\r\n╭$(printf '─%.0s' $(seq 76))╮\r\n│ ❯ what is 2+2?\r\n│\r\n│ ● 1: Four\r\n│ $(printf '─%.0s' $(seq 70))\r\n│ ❯ Ask a side question ⏎\r\n│   esc to go back · ctrl+x x to close\r\n╰$(printf '─%.0s' $(seq 76))╯\r\n\r\n$rule\r\n❯ \r\n$rule\r\n  footer\033[8;5H\033[?25h" ;;
    K) exit 0 ;;
    J) printf '\033]52;c;%s\007' "$(printf 'copied\r\n\033[31mtext\t!' | base64)" ;;
    G) draw "chat\r\n❯ /background\r\n· Moving to the background…\r\nbackgrounded · 5792b7c5\r\n  claude attach 5792b7c5    open in this terminal\r\n  claude stop 5792b7c5      stop this session\r\n"; exit 0 ;;
    *) printf '%q\n' "$k" >> "$LOG" ;;
  esac
done
]]

local function start(t, opts, args)
  t.eq(nil, require('bureauless.term').check()) -- or the second Neovim would stop at an error prompt
  local log = vim.fn.tempname()
  local ch = vim.fn.jobstart({ vim.v.progpath, '--embed', '--clean' }, { rpc = true })
  local e = { ch = ch }
  local function rpc(...) return vim.rpcrequest(ch, ...) end
  function e.lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
  function e.keys(k, ms) rpc('nvim_input', k); vim.wait(ms or 60) end
  function e.screen(k) e.lua('vim.fn.chansend(S.chan, ...)', k); vim.wait(350) end
  function e.mode() return rpc('nvim_get_mode').mode end
  function e.hidden() return rpc('nvim_get_option_value', 'guicursor', {}):find('Hidden') ~= nil end
  --- Keys Claude got since the last call, arrows as one.
  function e.sent()
    vim.wait(120)
    local f = io.open(log)
    local text = f and f:read('a') or ''
    if f then f:close(); os.remove(log) end
    return (text:gsub("%$'\\E'\n\\%[\n(%u)\n", '<%1>'):gsub("''\n", '<CR>'):gsub("%$'\\r'\n", '<CR>')
      :gsub("%$'\\E'\n", '<Esc>'):gsub("%$'\\(%d+)'\n", '<%1>'):gsub('\n', ''))
  end
  function e.stop() vim.fn.jobstop(ch) end
  rpc('nvim_ui_attach', 80, 20, {})
  e.lua([[
    vim.opt.rtp:prepend((...))
    -- a clipboard of its own, as in the runner; specs that check copies set theirs
    vim.g.clipboard = { name = 'tests', copy = { ['+'] = function() end, ['*'] = function() end },
      paste = { ['+'] = function() return {} end, ['*'] = function() return {} end } }
    vim.keymap.set('i', 'jk', '<Esc>')
    vim.o.timeoutlen = 200
    local _, script, log, opts, args = ...
    require('bureauless').setup(vim.tbl_extend('force',
      { cmd = { 'bash', '-c', script }, env = { LOG = log }, auto_insert = false }, opts))
    S = require('bureauless').open(args)
  ]], root, SCRIPT, log, opts or vim.empty_dict(), args or {})
  -- a dialog with a title, as a blank screen while the script starts also counts as a dialog
  t.ok(vim.wait(5000, function() return e.lua('return S.region ~= nil or S.where ~= nil') end, 20), 'no prompt box')
  return e
end

local function with(fn, opts, args)
  return function(t)
    local e = start(t, opts, args)
    local ok, err = xpcall(fn, debug.traceback, t, e)
    e.stop()
    if not ok then error(err, 0) end
  end
end

local function wait_mode(e, mode)
  vim.wait(1000, function() return e.mode() == mode end, 20)
  return e.mode()
end

return {
  ['auto_insert: a new session starts in insert mode in the prompt box'] = with(function(t, e)
    t.eq('i', wait_mode(e, 'i'))
    e.keys('hi', 300)
    t.eq('hi', e.lua('return table.concat(S:region_lines(), "\\n")'))
  end, { auto_insert = true }),
  ['auto_insert: a dialog from Claude goes to insert mode, deaf for a moment'] = with(function(t, e)
    t.eq('i', wait_mode(e, 'i')) -- as it starts
    e.keys('<Esc>')
    t.eq('n', wait_mode(e, 'n'))
    e.screen('V')
    t.eq('i', wait_mode(e, 'i'))
    e.keys('1')
    t.eq('', e.sent(), 'typed while the dialog came up')
    for _ = 1, 4 do e.keys('1', 300) end -- still typing as the moment ends
    t.eq('', e.sent(), 'typed without a pause')
    vim.wait(500)
    e.keys('2')
    t.eq('2', e.sent())
    e.screen('P')
    t.eq('n', wait_mode(e, 'n'), 'back when it closes')
    e.screen('V')
    t.eq('i', wait_mode(e, 'i'))
    e.keys(':')
    t.eq('c', wait_mode(e, 'c'), '":" still opens the command line')
    e.keys('<Esc>')
    t.eq('', e.sent())
  end, { auto_insert = true }),
  ['auto_insert: a picker asked for takes keys at once, insert mode stays insert'] = with(function(t, e)
    t.eq('i', wait_mode(e, 'i'), 'the picker `--resume` opens with')
    e.keys('2')
    t.eq('2', e.sent())
    e.screen('P')
    t.eq('n', wait_mode(e, 'n'))
    e.keys('i')
    e.screen('V')
    e.screen('P')
    t.eq('i', e.mode(), 'not switched, so not switched back')
  end, { auto_insert = true }, { '--resume' }),
  ['auto_insert: a dialog Claude starts with takes keys at once'] = with(function(t, e)
    t.eq('i', wait_mode(e, 'i'), 'the trust dialog opens with')
    e.keys('1', 0)
    t.eq('', e.sent(), 'a key already on its way must not answer it')
    vim.wait(500)
    e.keys('2')
    t.eq('2', e.sent())
  end, { auto_insert = true }, { 'trust' }),
  [':BL /debug writes a report of the screen, the state and recent traffic'] = with(function(t, e)
    e.keys('ihi')
    e.screen('X')
    -- the path message is long enough to wait for a key, which would block the next request
    e.lua("vim.notify = function() end; vim.env.XDG_STATE_HOME = vim.fn.tempname(); "
      .. "vim.cmd.runtime('plugin/bureauless.lua'); vim.cmd('BL /debug')")
    local path = e.lua("return vim.g.bureauless_last_debug")
    t.ok(path and vim.fn.filereadable(path) == 1, 'no report: ' .. tostring(path))
    local text = table.concat(vim.fn.readfile(path), '\n')
    t.eq('rw-------', vim.fn.getfperm(path), 'only the owner may read it')
    t.eq('rwx------', vim.fn.getfperm(vim.fn.fnamemodify(path, ':h')), 'nor list the folder')
    for _, want in ipairs({ '== state', 'where = "dialog', '== screen', 'First?', '== buffer', '== keys sent', 'typed "hi"', '== output' }) do
      t.ok(text:find(want, 1, true), 'missing ' .. want .. ' in\n' .. text:sub(1, 1500))
    end
  end),
  ['/background leaves its output in a buffer; Enter copies the attach command and closes it'] = with(function(t, e)
    e.lua([[
      vim.g.clipboard = { name = 'test', copy = { ['+'] = function(lines) vim.g.copied = lines end, ['*'] = function() end },
        paste = { ['+'] = function() return {} end, ['*'] = function() return {} end } }
      vim.notify = function() end
    ]])
    e.screen('G')
    t.ok(vim.wait(3000, function() return e.lua('return not vim.api.nvim_buf_is_valid(S.buf)') end, 20), 'Claude\'s buffer stayed')
    local lines = e.lua('return vim.api.nvim_buf_get_lines(0, 0, -1, false)')
    t.eq({ '· Moving to the background…', 'backgrounded · 5792b7c5', '  claude attach 5792b7c5    open in this terminal',
      '  claude stop 5792b7c5      stop this session', '', 'Enter: close and copy "claude attach 5792b7c5"' }, lines)
    t.eq(false, e.lua('return vim.bo.modifiable'))
    local buf = e.lua('return vim.api.nvim_get_current_buf()')
    e.keys('<CR>', 200)
    t.eq({ 'claude attach 5792b7c5' }, e.lua('return vim.g.copied'))
    t.eq(false, e.lua('return vim.api.nvim_buf_is_valid(...)', buf), 'still open')
  end),
  ['text Claude sends to the terminal clipboard (OSC 52) lands in the + register'] = with(function(t, e)
    e.lua([[
      vim.g.clipboard = { name = 'test', copy = { ['+'] = function(lines) vim.g.copied = lines end, ['*'] = function() end },
        paste = { ['+'] = function() return {} end, ['*'] = function() return {} end } }
      vim.notify = function(msg) vim.g.said = msg end
    ]])
    e.screen('J')
    t.eq({ 'copied', '[31mtext\t!' }, e.lua('return vim.g.copied'), 'control characters but tab and newline dropped')
    t.eq('bureauless: Claude copied 17 characters', e.lua('return vim.g.said'))
  end),
  ['the buffer names the pid of Claude while it runs'] = with(function(t, e)
    local pid = e.lua('return vim.b[S.buf].bureauless_job_pid')
    t.eq(e.lua('return vim.fn.jobpid(S.chan)'), pid)
    t.eq('number', type(pid))
    t.eq(true, e.lua('return vim.b[S.buf].terminal_job_pid == nil'), 'not taken for a real :terminal')
    e.screen('K')
    t.ok(vim.wait(3000, function() return e.lua('return S.exited') end, 20), 'did not exit')
    t.eq(true, e.lua('return vim.b[S.buf].bureauless_job_pid == nil'), 'still set after exit')
  end, { close_on_exit = false }),
  ['terminal mappings work in insert mode, plugin keys stay'] = with(function(t, e)
    e.lua([[
      vim.keymap.set('t', '<F12>', '<Cmd>let g:hit = get(g:, "hit", 0) + 1<CR>')
      vim.keymap.set('t', '<C-c>', '<Cmd>let g:stolen = 1<CR>')
    ]])
    e.keys('iab<F12>')
    vim.wait(300)
    t.eq(1, e.lua('return vim.g.hit'))
    t.eq(true, e.lua('return vim.g.stolen == nil'))
    t.eq('ab', e.sent())
    e.lua([[vim.keymap.set('t', '<F11>', '<Cmd>let g:late = 1<CR>')]])
    e.keys('<Esc>a<F11>') -- made since the last insert
    vim.wait(300)
    t.eq(1, e.lua('return vim.g.late'))
  end),
  ['terminal mappings: only the listed ones'] = with(function(t, e)
    e.lua([[
      vim.keymap.set('t', '<F12>', '<Cmd>let g:hit = 1<CR>')
      vim.keymap.set('t', '<F11>', '<Cmd>let g:other = 1<CR>')
    ]])
    e.keys('i<f12><F11>')
    vim.wait(300)
    t.eq({ 1, vim.NIL }, e.lua('return { vim.g.hit, vim.g.other or vim.NIL }'))
  end, { terminal_maps = { '<f12>' } }),
  ['insert mode stays on when a dialog opens, changes and closes'] = with(function(t, e)
    e.keys('i')
    for _, screen in ipairs({ 'X', 'Y', 'S', 'X', 'P' }) do
      e.screen(screen)
      t.eq('i', e.mode(), screen)
      t.eq(screen ~= 'P', e.hidden(), 'hidden cursor on ' .. screen) -- a search waits for a type key
    end
    e.keys('x')
    t.eq('x', e.sent())
    t.eq('x', e.lua('return vim.api.nvim_get_current_line()'))
  end),
  ['normal mode moves in a dialog and sends nothing'] = with(function(t, e)
    e.keys('i<Esc>')
    e.screen('X')
    t.eq('n', e.mode())
    t.eq('❯ 1. Yes', e.lua('return vim.api.nvim_get_current_line()'))
    e.keys('k')
    t.eq('', e.lua('return vim.api.nvim_get_current_line()'))
    for _, k in ipairs({ 'j', 'j', 'k', '<Down>', '<Up>', '<CR>', '<S-Tab>', 'x', 'gg' }) do e.keys(k) end
    t.eq(1, e.lua('return vim.fn.line(".")'))
    t.eq('', e.sent())
    t.eq(false, e.hidden())
  end),
  ['a new session takes prompts from the command line, through commands'] = with(function(t, e)
    t.eq(true, e.lua('return S:fresh()'))
    e.keys('i/model<CR>', 200)
    t.eq(false, e.lua('return S.prompted or false'), 'a command is not a prompt')
  end),
  ['a prompt from the command line reaches Claude as text, never as keys'] = with(function(t, e)
    t.eq({ 'x [Ay  z', '\r' }, e.lua([[
      local got, send = {}, S.send
      S.send = function(_, bytes) got[#got + 1] = bytes end
      S:say('x\27[Ay\r\tz')
      S.send = send
      return got
    ]]))
  end),
  ['a typed prompt ends that'] = with(function(t, e)
    e.keys('ihi<CR>', 200)
    t.eq(true, e.lua('return S.prompted'))
  end),
  ['a resumed session is an earlier conversation, never fresh'] = with(function(t, e)
    t.eq(true, e.lua('return S.prompted'))
  end, nil, { '--resume' }),
  ['entering the box lands on the prompt, not on its border'] = with(function(t, e)
    local function at() return e.lua('return { vim.api.nvim_get_current_win() == S.box_win, '
      .. 'vim.api.nvim_win_get_cursor(0)[1] - 1 - S.region.start }') end
    t.ok(e.lua('return S.log_win ~= nil'), 'no log window')
    e.keys('<C-w>k')
    e.lua('vim.api.nvim_win_set_cursor(S.box_win, { S.box_top + 1, 0 })') -- left on the border
    e.keys('<C-w>j', 200)
    t.eq({ true, 0 }, at())
    e.keys('<C-w>k')
    e.lua('vim.api.nvim_win_set_cursor(0, { S.box_top, 0 })') -- the log's last line
    e.keys('j', 200)
    t.eq({ true, 0 }, at())
  end),
  ['the conversation window never scrolls onto the prompt box'] = with(function(t, e)
    e.screen('L')
    t.ok(e.lua('return S.log_win ~= nil and S.box_top > 20'), 'no long conversation')
    -- queued in one go, so no request of the test's wakes Neovim between them: up a little,
    -- then down past the end, where each turn of the wheel is undone
    e.lua([[
      local row = vim.api.nvim_win_get_position(S.log_win)[1] + 1
      for _, dir in ipairs({ 'up', 'up', 'up', 'down', 'down', 'down', 'down', 'down', 'down' }) do
        vim.api.nvim_input_mouse('wheel', dir, '', 0, row, 5)
      end
    ]])
    vim.wait(300)
    t.eq(e.lua('return S.box_top'), e.lua('return vim.fn.getwininfo(S.log_win)[1].botline'))
  end),
  ['a tall dialog takes half the session at most, the conversation the rest'] = with(function(t, e)
    e.screen('L') -- a conversation longer than the window
    e.screen('H')
    t.ok(vim.wait(2000, function() return e.lua('return S.box_fits == false') end, 50), 'the dialog fits')
    local total = e.lua('return require("bureauless.panes").height(S)')
    t.eq(math.floor((total - 1) / 2), e.lua('return vim.api.nvim_win_get_height(S.box_win)'))
  end),
  ['<C-g> gives the prompt box the whole window, and gives it back'] = with(function(t, e)
    local function heights() return e.lua('return { vim.api.nvim_win_get_height(S.box_win), '
      .. 'require("bureauless.panes").height(S) }') end
    t.ok(e.lua('return S.log_win ~= nil'), 'no log window')
    local before = heights()
    e.keys('i<C-g>', 200)
    t.eq('i', e.mode())
    local max = heights()
    t.eq(max[2] - 2, max[1]) -- one row of the conversation stays, and its status line
    e.keys('<Esc><C-g>', 200)
    t.eq(before, heights())
    t.eq('', e.sent())
  end),
  ['insert mode picks options with the arrow keys, j and k'] = with(function(t, e)
    e.screen('X')
    e.keys('i')
    t.eq(true, e.hidden())
    for _, k in ipairs({ '<Down>', '<C-n>', '<C-p>', '<Up>', '2', '<CR>' }) do e.keys(k) end
    e.keys('j', 300) -- long enough for the jk mapping to give up
    e.keys('k', 300)
    t.eq('<B><A>2<CR><B><A>', e.sent())
    e.keys('jk')
    t.eq('n', e.mode())
    t.eq(false, e.hidden())
    t.eq('', e.sent())
  end),
  ['jk writes and sends nothing wherever it is typed'] = with(function(t, e)
    for _, screen in ipairs({ 'P', 'X', 'S' }) do
      e.screen(screen)
      for _ = 1, 3 do
        e.keys('i')
        t.eq('i', e.mode(), screen)
        e.keys('j', 40)
        e.keys('k')
        t.eq('n', e.mode(), screen)
      end
      t.eq('', e.sent(), screen)
    end
  end),
  ['a search field takes every letter once a type key asks for it'] = with(function(t, e)
    e.screen('S')
    e.keys('i')
    e.keys('j', 300)
    e.keys('k', 300)
    e.keys('q')
    t.eq('<B><A>', e.sent())
    t.eq(true, e.hidden())
    e.keys('a')
    t.eq(false, e.hidden())
    e.keys('j', 300)
    e.keys('k', 300)
    e.keys('q')
    t.eq('jkq', e.sent())
  end),
  ['a search line under the prompt box stays one dialog while its text changes'] = with(function(t, e)
    e.keys('i')
    e.lua([[
      S.dialog, S.region, S.vt.cursor_visible = true, nil, true
      S.vt.cursor = function() return 1 end
      for _, text in ipairs({ '', 'f', 'fi' }) do
        S:arrive({ ('─'):rep(S.vt.cols), '  search prompts: ' .. text .. '  status' }, true)
        NAMES = (NAMES or '') .. S.where .. '|'
      end
    ]])
    t.eq(('dialog  search prompts|'):rep(3), e.lua('return NAMES'))
  end),
  ['typing does not answer a dialog that opens meanwhile'] = with(function(t, e)
    e.keys('i')
    e.keys('a')
    e.lua('vim.fn.chansend(S.chan, "X")')
    for _ = 1, 12 do e.keys('1', 40) end
    e.keys('<CR>', 40)
    t.eq('a', e.sent():match('^a1*$') and 'a' or 'more')
    t.eq(true, e.lua('return S.dialog'))
    vim.wait(500) -- the pause
    e.keys('2')
    t.eq('2', e.sent())
  end),
  ['an answer does not carry over to the next permission prompt'] = with(function(t, e)
    e.screen('V')
    e.keys('i')
    e.keys('1')
    e.lua('vim.fn.chansend(S.chan, "W")') -- same title, another command
    vim.wait(200)
    e.keys('1')
    e.keys('<CR>')
    t.eq('1', e.sent())
    vim.wait(500)
    e.keys('<Down>')
    e.keys('2')
    t.eq('<B>2', e.sent())
  end),
  ['the next question of a set takes keys at once'] = with(function(t, e)
    e.screen('Q')
    e.keys('i')
    e.keys('1')
    e.lua('vim.fn.chansend(S.chan, "R")')
    vim.wait(200)
    e.keys('2')
    t.eq('12', e.sent())
  end),
  ['keys for a dialog that closed do not reach the prompt'] = with(function(t, e)
    e.screen('X')
    e.keys('i')
    e.lua('S.last_send = vim.uv.now() S:send("\27[A", true) S.where = "prompt"')
    t.eq('', e.sent())
  end),
  ['a panel opened by a command takes every key, on every page'] = with(function(t, e)
    e.keys('i/usage<CR>')
    e.sent()
    vim.wait(1200) -- some take longer to open than the pause for other dialogs allows
    e.screen('T')
    e.keys('<Right>', 0) e.keys('d', 0) e.keys('<PageDown>')
    t.eq('<C>d<Esc>\\[6\\~', e.sent())
    e.screen('U') -- its top is off the screen
    e.keys('<Left>')
    t.eq('<D>', e.sent())
    e.keys('<M-x><C-Right>')
    t.eq('i', e.mode())
    t.ok(e.sent():find('<Esc>x', 1, true))
    e.lua([[vim.fn.chansend(S.chan, 'V') -- a permission prompt right behind it still waits for a pause
      vim.wait(2000, function() return S.guard ~= nil end, 5)]])
    e.keys('1')
    t.eq('', e.sent())
  end),
  ['a side chat in a frame (/btw) is a dialog: shown in the box, keys go to Claude'] = with(function(t, e)
    e.screen('E')
    t.ok(vim.wait(2000, function() return e.lua('return S.dialog == true and S.region == nil') end, 20),
      vim.inspect(e.lua('return { S.dialog, S.region }')))
    local lines = e.lua('return vim.api.nvim_buf_get_lines(S.buf, 0, -1, false)')
    t.ok(vim.iter(lines):any(function(l) return l:find('Four', 1, true) ~= nil end), table.concat(lines, '\n'))
    t.ok(e.lua([[return vim.api.nvim_buf_get_lines(S.buf, S.box_top, S.box_top + 1, false)[1] ]]):find('^╭') ~= nil,
      'the box does not start at the frame')
    e.keys('ix', 0) e.keys('<C-c>')
    local sent = e.sent()
    t.ok(sent:find('x', 1, true) and sent:find('<Esc>', 1, true), sent)
  end),
  ['fullscreen_rows sets how much taller than the window Claude\'s fullscreen screen is'] = with(function(t, e)
    t.eq(40, e.lua('return S.extra_rows'))
    t.ok(vim.wait(2000, function() return e.lua('return S.vt.rows - vim.api.nvim_win_get_height(0)') >= 40 end, 20),
      e.lua('return S.vt.rows'))
  end, { fullscreen = true, fullscreen_rows = 40 }),
  ['Claude\'s editing keys in the prompt'] = with(function(t, e)
    local function line() return e.lua('return table.concat(S:region_lines(), "\\n")') end
    e.keys('ifirst word then others<C-a><C-Right>1')
    t.eq('first1 word then others', line())
    e.keys('<C-e>.<C-Left>2')
    t.eq('first1 word then 2others.', line())
    e.keys('<M-BS><C-e><M-b><M-d>')
    t.eq('first1 word then .', line())
    e.keys('<C-j>second<C-j>third<Up><Up><C-e><M-Del>')
    t.eq('first1 word then second\nthird.', line())
    e.keys('<M-Del>')
    t.eq('first1 word then \nthird.', line())
    e.keys('<C-e><Down><C-e><M-Del>')
    t.eq('first1 word then \nthird.', line())
    e.keys('<Up><C-a><C-Del>') -- as <M-d>
    t.eq(' word then \nthird.', line())
    t.eq('i', e.mode())
  end),
  ['closing ends Claude and goes back to the buffer from before'] = with(function(t, e)
    local pid = e.lua('return vim.fn.jobpid(S.chan)')
    e.keys('idraft')
    e.lua([[
      S.opts.on_close = function(win, empty) CLOSED = { win == vim.api.nvim_get_current_win(), empty } end
      BUF = S.buf
      require('bureauless').close()
    ]])
    t.eq({ true, true }, e.lua('return CLOSED'))
    t.eq({ false, '', 0 }, e.lua('return { vim.api.nvim_buf_is_valid(BUF), vim.fn.bufname(), vim.tbl_count(require("bureauless.session").by_buf) }'))
    t.ok(vim.wait(4000, function() return vim.uv.kill(pid, 0) ~= 0 end, 20), 'Claude still runs')
    vim.wait(50)
    t.eq('n', e.mode())
  end),
  ['the key legend names the key that works here'] = with(function(t, e)
    e.screen('U')
    t.eq('footer esc to close', e.lua('return vim.api.nvim_buf_get_lines(0, -2, -1, false)[1]')) -- not a legend
    e.screen('X')
    t.eq('<C-c> to cancel', e.lua('return vim.api.nvim_buf_get_lines(0, -2, -1, false)[1]'))
    e.lua("S.opts.keys.interrupt = false; S.live = {}; S:flush()")
    t.eq('Esc to cancel', e.lua('return vim.api.nvim_buf_get_lines(0, -2, -1, false)[1]'))
  end),
  ['Neovim does not quit while Claude works'] = with(function(t, e)
    --- Runs a quit command. Returns the message line, after checking that nothing is left behind.
    local function refused(cmd)
      e.keys(':' .. cmd .. '<CR>', 300)
      t.eq({ mode = 'n', blocking = false }, vim.fn.rpcrequest(e.ch, 'nvim_get_mode'), cmd)
      t.eq({ false, 'nofile' }, e.lua('return { vim.bo[S.buf].modified, vim.bo[S.buf].buftype }'), cmd)
      return e.lua("local l = '' for c = 1, 79 do l = l .. vim.fn.screenstring(20, c) end return vim.trim(l)")
    end
    local message = 'Claude is still working: :qa! stops it and quits'
    e.screen('N')
    for _, cmd in ipairs({ 'qa', 'q', 'wqa', 'x' }) do t.eq(message, refused(cmd), cmd) end
    e.screen('V') -- a permission prompt during the reply
    t.eq(message, refused('qa'))
    e.lua('vim.cmd.vsplit()')
    t.ok(refused('q') ~= message) -- only closes a window
    t.eq(e.lua('return S.log_win and 2 or 1'), e.lua('return #vim.api.nvim_list_wins()')) -- the log and the box
    e.lua('vim.cmd.enew()') -- hidden sessions count too
    t.eq(message, refused('qa'))
    -- Neovim's own message about another unsaved buffer stays until it is read
    e.lua('OTHER = vim.api.nvim_create_buf(true, false) vim.bo[OTHER].modified = true')
    e.keys(':qa<CR>', 300)
    t.eq('r', vim.fn.rpcrequest(e.ch, 'nvim_get_mode').mode)
    e.keys('<CR>', 200)
    e.lua('vim.bo[OTHER].modified = false')
    t.eq({ false, 'nofile' }, e.lua('return { vim.bo[S.buf].modified, vim.bo[S.buf].buftype }'))
    e.screen('P')
    vim.fn.rpcnotify(e.ch, 'nvim_input', ':qa<CR>')
    t.eq(0, vim.fn.jobwait({ e.ch }, 3000)[1])
  end),
}
