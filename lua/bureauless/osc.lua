-- Splits a terminal byte stream into plain text, OSC 8 hyperlink markers and OSC 52
-- clipboard writes, which the emulator cannot hand to Lua itself. Sequences cut across
-- chunk boundaries are buffered until complete.
local M = {}
M.__index = M

local LINK, CLIP = '\27]8;', '\27]52;'
-- An unterminated sequence longer than this is not one: hand it to the emulator as is.
-- Clipboard writes carry whole answers in base64, so they may be much longer than links.
local MAX = { [LINK] = 4096, [CLIP] = 16 * 1024 * 1024 }

--- @param opts? { links?: boolean } `links = false` leaves OSC 8 to the emulator
function M.new(opts)
  return setmetatable({ pending = '', links = not (opts and opts.links == false) }, M)
end

--- Length of the longest end of `data` that could start an introducer.
local function partial(data, pos, links)
  for k = math.min(#CLIP - 1, #data - pos + 1), 1, -1 do
    local tail = data:sub(-k)
    if (links and tail == LINK:sub(1, k)) or tail == CLIP:sub(1, k) then return k end
  end
  return 0
end

--- @param data string
--- @return { text?: string, url?: string, clip?: string }[] parts in stream order; `url == ''`
--- closes a link, `clip` is the base64 text a program put on the clipboard
function M:feed(data)
  data = self.pending .. data
  self.pending = ''
  local out, pos = {}, 1
  while true do
    local l, c = self.links and data:find(LINK, pos, true), data:find(CLIP, pos, true)
    local s = l and (not c or l < c) and l or c
    if not s then
      local hold = partial(data, pos, self.links)
      if #data - hold >= pos then out[#out + 1] = { text = data:sub(pos, #data - hold) } end
      if hold > 0 then self.pending = data:sub(-hold) end
      return out
    end
    local intro = s == l and LINK or CLIP
    if s > pos then out[#out + 1] = { text = data:sub(pos, s - 1) } end
    local bel, st = data:find('\7', s, true), data:find('\27\\', s, true)
    local e, elen = bel, 1
    if st and (not bel or st < bel) then e, elen = st, 2 end
    if not e then
      if #data - s < MAX[intro] then self.pending = data:sub(s) else out[#out + 1] = { text = data:sub(s) } end
      return out
    end
    local body = data:sub(s + #intro, e - 1):match('^[^;]*;(.*)$') or ''
    if intro == LINK then
      out[#out + 1] = { url = (body:gsub('%c', '')) } -- OSC 8 ; params ; URI (control characters dropped)
    elseif body ~= '?' then -- OSC 52 ; selections ; base64, or `?` to read it, which is never answered
      out[#out + 1] = { clip = body }
    end
    pos = e + elen
  end
end

return M
