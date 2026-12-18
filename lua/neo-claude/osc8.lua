-- Splits a terminal byte stream into plain text and OSC 8 hyperlink markers.
-- Sequences cut across chunk boundaries are buffered until complete.
local M = {}
M.__index = M

local INTRO = '\27]8;'
-- An unterminated link longer than this is not a link: hand it to the emulator as is.
local MAX = 4096

function M.new()
  return setmetatable({ pending = '' }, M)
end

--- @param data string
--- @return { text?: string, url?: string }[] parts in stream order; `url == ''` closes a link
function M:feed(data)
  data = self.pending .. data
  self.pending = ''
  local out, pos = {}, 1
  while true do
    local s = data:find(INTRO, pos, true)
    if not s then
      -- Hold back a trailing prefix of the introducer for the next chunk.
      local hold = 0
      for k = math.min(#INTRO - 1, #data - pos + 1), 1, -1 do
        if data:sub(-k) == INTRO:sub(1, k) then hold = k; break end
      end
      if #data - hold >= pos then out[#out + 1] = { text = data:sub(pos, #data - hold) } end
      if hold > 0 then self.pending = data:sub(-hold) end
      return out
    end
    if s > pos then out[#out + 1] = { text = data:sub(pos, s - 1) } end
    local bel, st = data:find('\7', s, true), data:find('\27\\', s, true)
    local e, elen = bel, 1
    if st and (not bel or st < bel) then e, elen = st, 2 end
    if not e then
      if #data - s < MAX then self.pending = data:sub(s) else out[#out + 1] = { text = data:sub(s) } end
      return out
    end
    -- OSC 8 ; params ; URI (control characters dropped)
    out[#out + 1] = { url = (data:sub(s + #INTRO, e - 1):match('^[^;]*;(.*)$') or ''):gsub('%c', '') }
    pos = e + elen
  end
end

return M
