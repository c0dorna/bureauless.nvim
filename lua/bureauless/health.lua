-- :checkhealth bureauless
local M = {}

function M.check()
  local h = vim.health
  h.start('Neovim')
  local v = vim.version()
  local version = ('%d.%d.%d'):format(v.major, v.minor, v.patch)
  if v.major == 0 and v.minor >= 12 and v.minor <= 14 then
    h.ok('Neovim ' .. version)
  else
    h.warn('Neovim ' .. version .. ' is not supported', 'Use Neovim 0.12, 0.13 or 0.14')
  end
  local ok, term = pcall(require, 'bureauless.term')
  local err = not ok and tostring(term) or term.check()
  if err then
    h.error('Terminal emulator not usable: ' .. err, 'Use an official Neovim 0.12, 0.13 or 0.14 build (LuaJIT)')
  else
    h.ok('Terminal emulator: ' .. term.version() .. ' through LuaJIT FFI')
    for name, why in pairs(term.skipped or {}) do h.info(('Not used: %s (%s)'):format(name, why)) end
  end

  h.start('Claude Code')
  local cmd = require('bureauless.config').options.cmd
  if vim.fn.executable(cmd[1]) == 0 then
    h.error(('`%s` not found'):format(cmd[1]), 'Install Claude Code, or set `cmd` in setup()')
  else
    local res = vim.system({ cmd[1], '--version' }, { text = true }):wait(10000)
    local out = vim.trim(res.stdout or '')
    if res.code == 0 and out ~= '' then
      h.ok(('`%s`: %s'):format(cmd[1], out))
    else
      h.warn(('`%s --version` failed: %s'):format(cmd[1], vim.trim(res.stderr or '')))
    end
  end

  h.start('tmux')
  if not vim.env.TMUX then
    return h.info('Not inside tmux')
  end
  local res = vim.system({ 'tmux', 'show', '-s', 'extended-keys' }, { text = true }):wait(5000)
  local value = res.code == 0 and (res.stdout or ''):match('extended%-keys%s+(%S+)')
  if value == 'on' or value == 'always' then
    h.ok('extended-keys is ' .. value)
  else
    h.warn('extended-keys is off: <S-CR> and <C-CR> arrive as <CR>, which sends the prompt',
      { 'Add `set -s extended-keys on` to the tmux configuration', 'Or use <C-j> or <M-CR> for a new line' })
  end
end

return M
