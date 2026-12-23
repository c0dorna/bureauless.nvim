-- :checkhealth bureauless on the running Neovim.
local function run()
  local seen = { ok = {}, warn = {}, error = {}, info = {} }
  local real = vim.health
  vim.health = setmetatable({}, { __index = function(_, k)
    if k == 'start' then return function() end end
    return function(msg) table.insert(seen[k] or seen.info, msg) end
  end })
  local ok, err = pcall(require('bureauless.health').check)
  vim.health = real
  assert(ok, err)
  return seen
end

return {
  ['the running Neovim and its emulator are supported'] = function(t)
    local seen = run()
    local emulator = vim.iter(seen.ok):find(function(m) return m:find('^Terminal emulator: ') end)
    t.ok(emulator and emulator:find(require('bureauless.term').version(), 1, true), vim.inspect(seen.ok))
    t.ok(not vim.iter(seen.warn):find(function(m) return m:find('Neovim') end), vim.inspect(seen.warn))
    t.eq({}, vim.tbl_filter(function(m) return m:find('emulator') end, seen.error))
  end,
}
