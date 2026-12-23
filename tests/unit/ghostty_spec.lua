-- The libghostty-vt bindings (Neovim 0.14). Skipped where Neovim still has libvterm.
local ffi = require('ffi')
pcall(ffi.cdef, 'const char *ghostty_type_json(void);')
local has = pcall(function() return ffi.C.ghostty_type_json end)

local function ghostty(t)
  if not has then t.skip('no libghostty-vt in this Neovim') end
  return require('bureauless.term.ghostty')
end

return {
  ['layouts match this Neovim'] = function(t)
    t.eq(nil, ghostty(t).check())
  end,
  ['a different layout is refused'] = function(t)
    local g = ghostty(t)
    local info = vim.json.decode(ffi.string(ffi.C.ghostty_type_json()))
    info.types.GhosttyStyle.size = info.types.GhosttyStyle.size + 4
    local err = g.check(vim.json.encode(info))
    t.ok(err and err:find('GhosttyStyle layout differs', 1, true), tostring(err))
  end,
  ['the version is named'] = function(t)
    t.ok(ghostty(t).version():find('^libghostty%-vt %d'), ghostty(t).version())
  end,
}
