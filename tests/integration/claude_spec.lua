-- Drives a real `claude` through the plugin. Needs Claude Code installed and logged
-- in. Tests that make Claude answer (and spend tokens) also need NEO_CLAUDE_LIVE=1.
local api = vim.api
local session

local function termcodes(s) return api.nvim_replace_termcodes(s, true, false, true) end
local function feed(keys)
  api.nvim_feedkeys(termcodes(keys), 'mx', false)
  -- `nvim -l` never reaches the main loop, where CursorMoved is normally fired.
  api.nvim_exec_autocmds('CursorMoved', { buffer = session.buf })
  vim.wait(400)
end

--- Prompt text as Claude itself shows it on its screen.
local function claude_prompt()
  local vt = session.vt
  local texts = {}
  for r = 0, vt.rows - 1 do texts[r + 1] = vt:row(r).text end
  local reg = require('neo-claude.input').find_region(texts, (vt:cursor()), vt.cols)
  if not reg then return nil end
  if reg.first == reg.last and vt:cell_dim(reg.first, 2) then return '' end
  local out = {}
  -- drop the 2-column prefix ("❯ " or "  ")
  for r = reg.first, reg.last do out[#out + 1] = vim.fn.strcharpart(texts[r + 1], 2) end
  return table.concat(out, '\n')
end

local function wait_prompt(expected)
  local got
  vim.wait(5000, function() got = claude_prompt(); return got == expected end, 50)
  return got
end

local function setup(t)
  if session then return end
  if vim.fn.executable('claude') == 0 then t.skip('claude not installed') end
  vim.o.columns, vim.o.lines = 120, 40
  for _, k in ipairs({ 'CLAUDE_CODE_CHILD_SESSION', 'CLAUDECODE', 'CLAUDE_CODE_SESSION_ID', 'CLAUDE_PID',
    'CLAUDE_CODE_MESSAGING_SOCKET', 'CLAUDE_CODE_MESSAGING_TOKEN', 'CLAUDE_CODE_ENTRYPOINT' }) do
    vim.env[k] = nil
  end
  require('neo-claude').setup({ cmd = { 'claude', '--model', 'haiku' } })
  session = require('neo-claude').open()
  t.ok(vim.wait(20000, function() return session.region ~= nil end, 100), 'prompt box never appeared')
  vim.wait(500)
end

return {
  ['1 prompt box is found and placeholder reads as empty'] = function(t)
    setup(t)
    t.eq('', session.shadow)
    t.eq('', wait_prompt(''))
  end,
  ['2 typing in insert mode reaches Claude'] = function(t)
    setup(t)
    feed('ihello world<Esc>')
    t.eq('hello world', wait_prompt('hello world'))
  end,
  ['3 normal-mode motion then insert edits at the cursor'] = function(t)
    setup(t)
    feed('0wibig <Esc>')
    t.eq('hello big world', wait_prompt('hello big world'))
  end,
  ['4 A from outside the prompt box goes to the last known line end'] = function(t)
    setup(t)
    feed('gg')
    t.ok(not session:cursor_in_region(), 'cursor should be outside the prompt box')
    t.eq(false, vim.bo.modifiable)
    feed('A!<Esc>')
    t.eq('hello big world!', wait_prompt('hello big world!'))
  end,
  ['5 multi-line edits with o and dd'] = function(t)
    setup(t)
    feed('osecond line<Esc>')
    t.eq('hello big world!\nsecond line', wait_prompt('hello big world!\nsecond line'))
    feed('kdd')
    t.eq('second line', wait_prompt('second line'))
  end,
  ['6 paste from a register at the cursor'] = function(t)
    setup(t)
    vim.fn.setreg('a', 'PASTED ')
    feed('0"aP')
    t.eq('PASTED second line', wait_prompt('PASTED second line'))
  end,
  ['7 clearing the prompt'] = function(t)
    setup(t)
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['8 links open with <CR>, and history is kept'] = function(t)
    setup(t)
    if vim.env.NEO_CLAUDE_LIVE ~= '1' then t.skip('set NEO_CLAUDE_LIVE=1 to let Claude answer') end
    local url = 'https://example.com/neo-claude-test'
    feed('iReply with exactly one markdown link labeled "the docs" pointing to ' .. url
      .. ' then 50 lines each containing only the word filler. Do not use tools.<CR><Esc>')
    local ns = api.nvim_get_namespaces()['neo-claude.link']
    local mark
    t.ok(vim.wait(90000, function()
      for _, m in ipairs(api.nvim_buf_get_extmarks(session.buf, ns, 0, -1, { details = true })) do
        if m[4].url == url then mark = m; return true end
      end
    end, 200), 'link never appeared; buffer tail:\n'
      .. table.concat(api.nvim_buf_get_lines(session.buf, -30, -1, false), '\n'))
    vim.wait(4000)
    t.ok(session.hist_n > 0, 'conversation history should have scrolled into the buffer')
    local opened
    local orig = vim.ui.open
    vim.ui.open = function(u) opened = u end
    -- the link may have moved into history since; find it again
    for _, m in ipairs(api.nvim_buf_get_extmarks(session.buf, ns, 0, -1, { details = true })) do
      if m[4].url == url then mark = m end
    end
    api.nvim_win_set_cursor(0, { mark[2] + 1, mark[3] })
    feed('<CR>')
    vim.ui.open = orig
    t.eq(url, opened)
  end,
}
