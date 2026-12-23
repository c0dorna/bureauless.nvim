-- Turns a row of emulator cells into a buffer line, the same way for every backend.
local M = {}

local function same_attrs(a, b)
  return a.fg == b.fg and a.bg == b.bg and a.bold == b.bold and a.italic == b.italic
    and a.underline == b.underline and a.reverse == b.reverse
    and a.strikethrough == b.strikethrough and a.dim == b.dim and a.url == b.url
end

--- Builds { text, runs = { {start_byte, end_byte, attrs}... }, col_bytes = { [col] = byte offset } }
--- from `n` columns. `get(i)` returns the cell at 0-based column i as { text, width, attrs },
--- `attrs` with the keys fg, bg, bold, italic, underline, reverse, strikethrough, dim, url.
--- The column after a wide cell is skipped and shares its byte offset. The cell table may be
--- reused between calls: only its fields are kept.
function M.build(n, get)
  local parts, runs, cur, nbytes = {}, {}, nil, 0
  local col_bytes = {}
  local i = 0
  while i < n do
    local cell = get(i)
    local ch, attrs = cell.text, cell.attrs
    col_bytes[i] = nbytes
    if cur and same_attrs(cur[3], attrs) then
      cur[2] = nbytes + #ch
    else
      cur = { nbytes, nbytes + #ch, attrs }
      runs[#runs + 1] = cur
    end
    parts[#parts + 1] = ch
    nbytes = nbytes + #ch
    local w = cell.width > 1 and cell.width or 1
    for k = 1, w - 1 do col_bytes[i + k] = col_bytes[i] end
    i = i + w
  end
  local text = table.concat(parts)
  -- Drop trailing blanks so buffer lines are not padded to the width, unless they are
  -- visibly styled (background, reverse video, underline).
  local keep = #text:match('^(.-)%s*$')
  for _, run in ipairs(runs) do
    local a = run[3]
    if a.bg or a.reverse or a.underline then keep = math.max(keep, run[2]) end
  end
  local clipped = {}
  for _, run in ipairs(runs) do
    if run[1] < keep then clipped[#clipped + 1] = { run[1], math.min(run[2], keep), run[3] } end
  end
  return { text = text:sub(1, keep), runs = clipped, col_bytes = col_bytes }
end

return M
