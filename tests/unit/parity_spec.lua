-- The active emulator against what libvterm made of the same streams (see record_term.lua).
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h')
local term = require('bureauless.term')
local record = loadfile(root .. '/tests/record_term.lua')
local streams = dofile(root .. '/tests/fixtures/term/streams.lua')

local specs = {}
for name, s in pairs(streams) do
  specs['the same as libvterm: ' .. name] = function(t)
    local run = record('use').run
    local want = dofile(('%s/tests/fixtures/term/%s.expected.lua'):format(root, name))
    local got = run(term, s)
    for r = 1, #want.rows do t.eq(want.rows[r], got.rows[r], name .. ', row ' .. (r - 1)) end
    t.eq(#want.pushed, #got.pushed, name .. ': history rows')
    for i = 1, #want.pushed do t.eq(want.pushed[i], got.pushed[i], name .. ', history row ' .. i) end
    t.eq({ want.cleared, want.title, want.cursor, want.cursor_visible },
      { got.cleared, got.title, got.cursor, got.cursor_visible }, name .. ': clears, title, cursor')
  end
end
return specs
