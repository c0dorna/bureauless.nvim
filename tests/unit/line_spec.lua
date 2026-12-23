-- The conversion from emulator cells to buffer lines both backends share.
local line = require('bureauless.term.line')

local function cells(list)
  return function(i) return list[i + 1] end
end
local function cell(text, attrs, width) return { text = text, attrs = attrs or {}, width = width or 1 } end

return {
  ['runs split where attrs change'] = function(t)
    local l = line.build(3, cells({ cell('a'), cell('b'), cell('c', { bold = true }) }))
    t.eq('abc', l.text)
    t.eq({ { 0, 2, {} }, { 2, 3, { bold = true } } }, l.runs)
  end,
  ['a wide cell spans two columns'] = function(t)
    local l = line.build(3, cells({ cell('界', nil, 2), cell(''), cell('x') }))
    t.eq('界x', l.text)
    t.eq({ 0, 0, 3 }, { l.col_bytes[0], l.col_bytes[1], l.col_bytes[2] })
  end,
  ['trailing blanks are dropped unless styled'] = function(t)
    t.eq('a', line.build(3, cells({ cell('a'), cell(' '), cell(' ') })).text)
    local bg = { bg = '#000000' }
    t.eq('a  ', line.build(3, cells({ cell('a'), cell(' ', bg), cell(' ', bg) })).text)
  end,
}
