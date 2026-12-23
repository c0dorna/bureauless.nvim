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
  ['a missing enum name is refused'] = function(t)
    local g = ghostty(t)
    local info = vim.json.decode(ffi.string(ffi.C.ghostty_type_json()))
    info.types.GhosttyTerminalOption.values.WRITE_PTY = nil
    local err = g.check(vim.json.encode(info))
    t.ok(err and err:find('TerminalOption.WRITE_PTY', 1, true), tostring(err))
  end,
  ['a grapheme of more than 32 codepoints is kept whole'] = function(t)
    local g, pushed = ghostty(t), {}
    local e = 'e' .. ('\204\129'):rep(40)
    local vt = g.new({ rows = 1, cols = 10, on_scrollback = function(l) pushed[#pushed + 1] = l.text end })
    vt:write(e .. '\r\n' .. e)
    t.eq({ e, e }, { pushed[1], vt:row(0).text })
    vt:close()
  end,
  ['narrowing reports the rows it pushes into the history, once'] = function(t)
    local g, pushed = ghostty(t), {}
    local vt = g.new({ rows = 2, cols = 10, on_scrollback = function(l) pushed[#pushed + 1] = l.text end })
    vt:write('xxxxxxxx\r\naaaaaaaa\r\nbb')
    vt:resize(2, 4)
    t.eq({ 'xxxxxxxx', 'aaaa' }, pushed)
    vt:close()
  end,
  ['the version is named'] = function(t)
    t.ok(ghostty(t).version():find('^libghostty%-vt %d'), ghostty(t).version())
  end,
}
