-- Records what the emulator makes of each stream in tests/fixtures/term/streams.lua, as the
-- expected result for tests/unit/parity_spec.lua. Run it on a libvterm Neovim (0.12, 0.13):
--   nvim --headless --clean -l tests/record_term.lua
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
vim.opt.rtp:prepend(root)
package.path = root .. '/lua/?.lua;' .. root .. '/lua/?/init.lua;' .. package.path
local term = require('bureauless.term')

local M = {}

--- What `term` makes of a stream fed in 64-byte chunks.
function M.run(t, s)
  local pushed, cleared = {}, 0
  local vt = t.new({ rows = s.rows, cols = s.cols, on_scrollback = function(l) pushed[#pushed + 1] = l end,
    on_clear = function() cleared = cleared + 1 end })
  for at = 1, #s.data, 64 do vt:write(s.data:sub(at, at + 63)) end
  local rows = {}
  for r = 0, s.rows - 1 do rows[r + 1] = vt:row(r) end
  local out = { rows = rows, pushed = pushed, cleared = cleared, title = vt.title, cursor = { vt:cursor() },
    cursor_visible = vt.cursor_visible }
  vt:close()
  return out
end

if not ... or ... == 'record' then
  assert(term.backend == 'libvterm', 'record with libvterm, not ' .. tostring(term.backend))
  local streams = dofile(root .. '/tests/fixtures/term/streams.lua')
  for name, s in pairs(streams) do
    local path = ('%s/tests/fixtures/term/%s.expected.lua'):format(root, name)
    local f = assert(io.open(path, 'w'))
    f:write('-- Recorded by tests/record_term.lua from libvterm.\nreturn ', vim.inspect(M.run(term, s)), '\n')
    f:close()
    io.write('recorded ', name, '\n')
  end
end

return M
