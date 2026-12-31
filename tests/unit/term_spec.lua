-- Exercises the terminal emulator this Neovim has (libvterm up to 0.13, libghostty-vt
-- from 0.14) through FFI. A failure here usually means a Neovim release changed it.
local vterm = require('bureauless.term')

return {
  ['ffi bindings match this nvim'] = function(t)
    t.eq(nil, vterm.check())
  end,
  ['the backend is chosen and named'] = function(t)
    t.eq(nil, vterm.check())
    t.ok(vterm.backend == 'libvterm' or vterm.backend == 'ghostty', tostring(vterm.backend))
    t.ok(type(vterm.version()) == 'string')
  end,
  ['no usable backend gives one clear error'] = function(t)
    local failing = { check = function() return 'nope' end }
    local none = vterm._select({ { 'ghostty', function() return failing end }, { 'libvterm', function() return failing end } })
    local err = none.check()
    t.ok(err:find('ghostty: nope', 1, true) and err:find('libvterm: nope', 1, true), err)
    t.ok(not pcall(none.new, { rows = 1, cols = 1 }), 'new should fail')
  end,
  ['the alternate screen is told apart from the main one'] = function(t)
    local vt = vterm.new({ rows = 4, cols = 30 })
    t.ok(not vt.altscreen, 'starts on the main screen')
    vt:write('\27[?1049h')
    t.eq(true, vt.altscreen)
    vt:write('\27[?1049l')
    t.eq(false, vt.altscreen)
    vt:close()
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
  ['a long link keeps its whole url'] = function(t)
    -- libghostty-vt keeps OSC sequences of up to 2 KB
    local url, pushed = 'https://example.com/' .. ('x'):rep(2000), {}
    local vt = vterm.new({ rows = 2, cols = 20, on_scrollback = function(l) pushed[#pushed + 1] = l end })
    local link = '\27]8;;' .. url .. '\27\\link\27]8;;\27\\'
    vt:write(link .. '\r\n' .. link .. '\r\n')
    t.eq({ true, true }, { pushed[1].runs[1][3].url == url, vt:row(0).runs[1][3].url == url })
    vt:close()
  end,
  ['calls after close do nothing'] = function(t)
    local vt = vterm.new({ rows = 2, cols = 10, on_output = function() end, on_scrollback = function() end })
    vt:write('one')
    vt:close()
    vt:write('\27[6n two\r\n\r\nthree')
    vt:resize(3, 12)
    vt:close()
    t.eq('one', vt:row(0).text)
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
  ['rows kept from before match the screen after any output'] = function(t)
    math.randomseed(7)
    local vt = vterm.new({ rows = 12, cols = 30 })
    local n = math.random
    local ops = {
      function() return ('\27[%d;%dH'):format(n(12), n(30)) end,
      function() return ('word é 漢字 '):rep(n(3)) end,
      function() return '\27[' .. n(0, 2) .. 'J' end,
      function() return '\27[' .. n(0, 2) .. 'K' end,
      function() return '\27[' .. n(4) .. ({ 'L', 'M', 'P', '@', 'S', 'T', 'X' })[n(7)] end,
      function() return ('\r\n'):rep(n(4)) end,
      function() return ('\27[%d;%dr'):format(n(5), n(6, 12)) end,
      function() return '\27[' .. n(0, 9) .. 'm' end,
      function() return '\27]8;;https://x.y/' .. n(9) .. '\27\\link\27]8;;\27\\' end,
      function() return ({ '\27[?1049h', '\27[?1049l', '\27M', '\27D' })[n(4)] end,
    }
    for i = 1, 3000 do
      vt:write(ops[n(#ops)]())
      if i % 500 == 0 then vt:resize(n(8, 14), n(20, 40)) end
      if i % 3 == 0 then
        for r = 0, vt.rows - 1 do t.eq(vt:_read_row(r), vt:row(r), 'step ' .. i .. ', row ' .. r) end
      end
    end
    vt:close()
  end,
  ['the window title is kept, also when it comes in pieces'] = function(t)
    local vt = vterm.new({ rows = 2, cols = 10 })
    vt:write('\27]0;✳ fir')
    t.eq(nil, vt.title)
    vt:write('st\7')
    t.eq('✳ first', vt.title)
    vt:write('\27]0;second\7')
    t.eq('second', vt.title)
    vt:close()
  end,
  ['a wide character that does not fit wraps whole'] = function(t)
    local vt = vterm.new({ rows = 3, cols = 4 })
    vt:write('abc界')
    t.eq('abc', vt:row(0).text)
    t.eq('界', vt:row(1).text)
    t.eq({ 0, 0, 3 }, { vt:row(1).col_bytes[0], vt:row(1).col_bytes[1], vt:row(1).col_bytes[2] })
    vt:close()
  end,
  ['the title comes in pieces across writes, with any text'] = function(t)
    local vt = vterm.new({ rows = 2, cols = 20 })
    vt:write('\27]0;Bur')
    vt:write('eauless ✳\7')
    t.eq('Bureauless ✳', vt.title)
    vt:close()
  end,
  ['replies to queries go to on_output'] = function(t)
    local out = {}
    local vt = vterm.new({ rows = 4, cols = 20, on_output = function(s) out[#out + 1] = s end })
    vt:write('ab\27[6n')
    t.eq('\27[1;3R', table.concat(out))
    vt:close()
  end,
  ['palette and rgb colors, and attributes'] = function(t)
    local vt = vterm.new({ rows = 1, cols = 30 })
    vt:write('\27[31ma\27[38;5;208mb\27[48;2;1;2;3mc\27[0;3;4;7;9md')
    local by = {}
    for _, run in ipairs(vt:row(0).runs) do by[vt:row(0).text:sub(run[1] + 1, run[2])] = run[3] end
    t.eq(1, by.a.fg)
    t.eq('#ff6600', by.b.fg) -- libvterm's palette, kept on every backend
    t.eq('#010203', by.c.bg)
    t.eq({ true, true, true, true }, { by.d.italic, by.d.underline, by.d.reverse, by.d.strikethrough })
    vt:close()
  end,
  ['the cursor hides and shows'] = function(t)
    local vt = vterm.new({ rows = 2, cols = 10 })
    vt:write('\27[?25l')
    t.eq(false, vt.cursor_visible)
    vt:write('\27[?25h')
    t.eq(true, vt.cursor_visible)
    vt:close()
  end,
  ['a write that scrolls many screens reports every row once, in order'] = function(t)
    local pushed, lines = {}, {}
    local vt = vterm.new({ rows = 5, cols = 10, on_scrollback = function(l) pushed[#pushed + 1] = l.text end })
    for i = 1, 50 do lines[i] = 'line' .. i end
    vt:write(table.concat(lines, '\r\n'))
    t.eq(vim.list_slice(lines, 1, 45), pushed)
    vt:close()
  end,
  ['erasing history then writing reports the clear first'] = function(t)
    local events = {}
    local vt = vterm.new({ rows = 3, cols = 10, on_scrollback = function(l) events[#events + 1] = l.text end,
      on_clear = function() events[#events + 1] = 'clear' end })
    local lines = {}
    for i = 1, 10 do lines[i] = 'a' .. i end
    vt:write(table.concat(lines, '\r\n'))
    vt:write('\27[3J\r\nx\r\ny\r\nz\r\nw')
    t.eq({ 'a1', 'a2', 'a3', 'a4', 'a5', 'a6', 'a7', 'clear', 'a8', 'a9', 'a10', 'x' }, events)
    vt:close()
  end,
  ['a resize resends nothing'] = function(t)
    local pushed = {}
    local vt = vterm.new({ rows = 3, cols = 10, on_scrollback = function(l) pushed[#pushed + 1] = l.text end })
    vt:write('b1\r\nb2\r\nb3\r\nb4\r\nb5\r\nb6')
    t.eq({ 'b1', 'b2', 'b3' }, pushed)
    vt:resize(5, 12)
    vt:write('')
    vt:resize(3, 10)
    vt:write('!')
    t.eq({ 'b1', 'b2', 'b3' }, pushed)
    vt:close()
  end,
  ['one large write after some history reports every row, without a clear'] = function(t)
    local pushed, cleared, lines = {}, 0, {}
    local vt = vterm.new({ rows = 10, cols = 120, on_scrollback = function(l) pushed[#pushed + 1] = l.text end,
      on_clear = function() cleared = cleared + 1 end })
    for i = 1, 110 do lines[i] = 'before ' .. i end
    vt:write(table.concat(lines, '\r\n') .. '\r\n')
    local big = {}
    for i = 1, 1600 do big[i] = ('line %04d '):format(i) .. ('x'):rep(30) end
    vt:write(table.concat(big, '\r\n'))
    t.eq(0, cleared)
    t.eq(110 + 1600 - 10, #pushed)
    t.eq('line 1590 ' .. ('x'):rep(30), pushed[#pushed])
    vt:close()
  end,
  ['the alternate screen adds nothing to the history, and leaving it repeats nothing'] = function(t)
    local pushed = {}
    local vt = vterm.new({ rows = 4, cols = 20, on_scrollback = function(l) pushed[#pushed + 1] = l.text end })
    local lines = {}
    for i = 1, 12 do lines[i] = 'l' .. i end
    vt:write(table.concat(lines, '\r\n'))
    vt:write('\27[?1049h\27[Hfull\r\nscreen\r\n1\r\n2\r\n3\r\n4')
    vt:write('\27[?1049l\r\nm1')
    t.eq({ 'l1', 'l2', 'l3', 'l4', 'l5', 'l6', 'l7', 'l8', 'l9' }, pushed)
    vt:close()
  end,
  ['emoji with modifiers and joiners take the columns Claude expects'] = function(t)
    for _, e in ipairs({ '⚠️', '✔️', '👍🏽', '🇧🇷', '👨‍👩‍👧' }) do
      local vt = vterm.new({ rows = 2, cols = 20 })
      vt:write(e .. 'x')
      t.eq({ 0, 3 }, { vt:cursor() }, e)
      vt:close()
    end
  end,
  ['a skipped backend says why'] = function(t)
    if vterm.backend == 'libvterm' then
      t.ok((vterm.skipped.ghostty or ''):find('ghostty_type_json', 1, true), vim.inspect(vterm.skipped))
    end
  end,
}
