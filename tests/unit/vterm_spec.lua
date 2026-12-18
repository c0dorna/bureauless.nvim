-- Exercises Neovim's internal libvterm through FFI. A failure here usually means a
-- Neovim release changed the emulator's internals.
local vterm = require('neo-claude.vterm')

return {
  ['ffi bindings match this nvim'] = function(t)
    t.eq(nil, vterm.check())
  end,
  ['text, colors and cursor'] = function(t)
    local vt = vterm.new({ rows = 4, cols = 30 })
    vt:write('plain \27[1;38;2;255;0;0mRED\27[0m\r\nsecond')
    local row = vt:row(0)
    t.eq('plain RED', row.text)
    local red
    for _, run in ipairs(row.runs) do if run[1] == 6 then red = run[3] end end
    t.eq({ '#ff0000', true }, { red.fg, red.bold })
    t.eq({ 1, 6 }, { vt:cursor() })
    vt:close()
  end,
  ['links carry their url per cell'] = function(t)
    local vt = vterm.new({ rows = 2, cols = 40 })
    vt:write('see \27]8;;https://example.com/a\27\\the docs\27]8;;\27\\ ok')
    local row = vt:row(0)
    t.eq('see the docs ok', row.text)
    local linked = {}
    for _, run in ipairs(row.runs) do
      if run[3].url then linked[#linked + 1] = { row.text:sub(run[1] + 1, run[2]), run[3].url } end
    end
    t.eq({ { 'the docs', 'https://example.com/a' } }, linked)
    vt:close()
  end,
  ['wide and multibyte characters keep byte offsets'] = function(t)
    local vt = vterm.new({ rows = 1, cols = 20 })
    vt:write('a界b─c')
    local row = vt:row(0)
    t.eq('a界b─c', row.text)
    t.eq({ 0, 1, 1, 4, 5, 8 }, { row.col_bytes[0], row.col_bytes[1], row.col_bytes[2], row.col_bytes[3],
      row.col_bytes[4], row.col_bytes[5] })
    vt:close()
  end,
  ['scrollback lines are handed over'] = function(t)
    local pushed = {}
    local vt = vterm.new({ rows = 2, cols = 10, on_scrollback = function(l) pushed[#pushed + 1] = l.text end })
    vt:write('one\r\ntwo\r\nthree\r\nfour')
    t.eq({ 'one', 'two' }, pushed)
    vt:close()
  end,
  ['dim attribute is reported'] = function(t)
    local vt = vterm.new({ rows = 1, cols = 10 })
    vt:write('\27[2mhint')
    t.ok(vt:cell_dim(0, 0))
    vt:close()
  end,
}
