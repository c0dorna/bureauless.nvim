-- Helpers for the integration tests: start the real `claude` through the plugin against
-- the stand-in API, send keys as a user would, and read what Claude shows.
local api = vim.api
local M = { fake = dofile(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)) .. '/fake_api.lua') }

function M.termcodes(s) return api.nvim_replace_termcodes(s, true, false, true) end

function M.feed(keys, pause)
  api.nvim_feedkeys(M.termcodes(keys), 'mx', false)
  -- `nvim -l` never reaches the main loop, where CursorMoved is normally fired.
  if api.nvim_buf_is_valid(M.session.buf) then api.nvim_exec_autocmds('CursorMoved', { buffer = M.session.buf }) end
  vim.wait(pause or 400)
end

--- Prompt text as Claude itself shows it on its screen.
function M.claude_prompt()
  local vt = M.session.vt
  local texts = {}
  for r = 0, vt.rows - 1 do texts[r + 1] = vt:row(r).text end
  local reg = require('bureauless.input').find_region(texts, (vt:cursor()), vt.cols)
  if not reg then return nil end
  if reg.first == reg.last and vt:cell_dim(reg.first, 2) then return '' end
  local out = {}
  -- drop the 2-column prefix ("❯ " or "  ")
  for r = reg.first, reg.last do out[#out + 1] = vim.fn.strcharpart(texts[r + 1], 2) end
  return (require('bureauless.input').read_text(out, vt.cols - 2))
end

function M.wait_prompt(expected)
  local got
  vim.wait(5000, function() got = M.claude_prompt(); return got == expected end, 50)
  return got
end

--- Whether `text` shows anywhere on Claude's screen within `ms`.
function M.shows(text, ms)
  return vim.wait(ms or 5000, function()
    for r = 0, M.session.vt.rows - 1 do if M.session.vt:row(r).text:find(text, 1, true) then return true end end
  end, 20)
end

--- Claude's screen as text, for failure messages.
function M.screen()
  local out = {}
  for r = 0, M.session.vt.rows - 1 do
    local text = M.session.vt:row(r).text:gsub('%s+$', '')
    if text ~= '' then out[#out + 1] = text end
  end
  return '\n' .. table.concat(out, '\n')
end

--- Sends a slash command; keys typed in one stay in insert mode, as they come from a user.
function M.command(cmd)
  M.feed('i/' .. cmd .. ' <Esc>')
  M.feed('i<CR><Esc>', 0)
end

--- Closes whatever dialog is open with <C-c>, until the prompt box is back.
function M.close_dialog()
  for _ = 1, 6 do -- each closes one page of a panel
    if M.session.region and not M.session.dialog then return true end
    M.feed('<C-c>', 600)
  end
  return M.session.region ~= nil and not M.session.dialog
end

--- Starts Claude in the current window with a configuration of its own, made by
--- `prepare(env)` before it starts, extra `args` for the command and `opts` for the plugin.
function M.start(t, args, prepare, opts)
  if vim.fn.executable('claude') == 0 then t.skip('claude not installed') end
  vim.o.columns, vim.o.lines = 120, 40
  for _, k in ipairs({ 'CLAUDE_CODE_CHILD_SESSION', 'CLAUDECODE', 'CLAUDE_CODE_SESSION_ID', 'CLAUDE_PID',
    'CLAUDE_CODE_MESSAGING_SOCKET', 'CLAUDE_CODE_MESSAGING_TOKEN', 'CLAUDE_CODE_ENTRYPOINT',
    'CLAUDE_CODE_OAUTH_TOKEN', 'ANTHROPIC_AUTH_TOKEN', 'ANTHROPIC_MODEL' }) do
    vim.env[k] = nil
  end
  local env = M.fake.env()
  if prepare then prepare(env) end
  M.env = env
  require('bureauless').setup(vim.tbl_extend('force', {
    cmd = vim.list_extend({ 'claude', '--model', 'haiku', '--permission-mode', 'default' }, args or {}),
    env = env,
    -- the tests never run the insert mode it would switch to; the unit tests cover it
    auto_insert = false }, opts or {}))
  M.session = require('bureauless').open()
  t.ok(vim.wait(20000, function() return M.session.region ~= nil end, 100), 'prompt box never appeared')
  vim.wait(500)
  return M.session
end

return M
