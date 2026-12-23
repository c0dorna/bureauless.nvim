-- The hidden terminal emulator: libghostty-vt on Neovim 0.14, libvterm on 0.12 and 0.13.
-- Both backends have the same interface; the first one whose `check()` passes is used.
local M = {}

--- Picks the first usable backend of `candidates` ({ name, loader } pairs, in order of
--- preference). Returns its module with `backend`, and `skipped` (name -> reason) set; or,
--- when none loads, a stand-in whose `check()` and `new()` report why.
function M._select(candidates)
  local skipped, reasons = {}, {}
  for _, c in ipairs(candidates) do
    local ok, mod = pcall(c[2])
    local err = not ok and tostring(mod) or mod.check()
    if not err then
      mod.backend, mod.skipped, mod._select = c[1], skipped, M._select
      return mod
    end
    skipped[c[1]] = err
    reasons[#reasons + 1] = c[1] .. ': ' .. err
  end
  local msg = ('no usable terminal emulator: %s (Neovim 0.12, 0.13 and 0.14 are supported)')
    :format(table.concat(reasons, '; '))
  return {
    skipped = skipped, _select = M._select,
    check = function() return msg end,
    version = function() return 'none' end,
    new = function(_) error(msg, 2) end,
  }
end

local ffi = require('ffi')
pcall(ffi.cdef, 'const char *ghostty_type_json(void);')
local candidates = { { 'libvterm', function() return require('bureauless.term.libvterm') end } }
if pcall(function() return ffi.C.ghostty_type_json end) then
  table.insert(candidates, 1, { 'ghostty', function() return require('bureauless.term.ghostty') end })
end
return M._select(candidates)
