-- Pure helpers for Claude's prompt box: finding it on screen, reading its text,
-- and planning the keystrokes that turn Claude's text into the buffer's text.
local M = {}

M.KEY = { left = '\27[D', right = '\27[C', backspace = '\127', newline = '\n' }
local PASTE, PASTE_MIN = { '\27[200~', '\27[201~' }, 16

--- Whether keys from `plan` hold a paste.
function M.has_paste(keys) return keys:find(PASTE[1], 1, true) ~= nil end

--- Whether Claude may fold the paste in `keys` (it does from about 800 characters or a few lines).
function M.may_fold(keys)
  local text = keys:match('\27%[200~(.-)\27%[201~') or ''
  return #text > 400 or select(2, text:gsub('\n', '')) > 1
end

local CHAR = '[%z\1-\127\194-\244][\128-\191]*'

--- Claude folds a large paste into a placeholder, which its cursor keys, Backspace and
--- Delete treat as one character.
local FOLDS = { '^%[Pasted text #%d+%]', '^%[Pasted text #%d+ %+%d+ lines%]', '^%[Image #%d+%]' }

local function fold_at(s, i)
  for _, p in ipairs(FOLDS) do
    local tok = s:match(p, i)
    if tok then return tok end
  end
end

--- Splits a UTF-8 string into characters, each placeholder being one. A byte that is not
--- valid UTF-8 is no character; `ends` also gets the byte where each character ends.
function M.chars(s, ends)
  local t = {}
  if not (ends or s:find('[', 1, true)) then
    for ch in s:gmatch(CHAR) do t[#t + 1] = ch end
    return t
  end
  local i = 1
  while i <= #s do
    local tok = s:byte(i) == 91 and fold_at(s, i) or s:match('^' .. CHAR, i)
    if tok then
      t[#t + 1] = tok
      if ends then ends[#t] = i + #tok - 1 end
      i = i + #tok
    else
      i = i + 1
    end
  end
  return t
end

function M.len(s)
  if s:find('[', 1, true) then return #M.chars(s) end
  local n = 0
  for _ in s:gmatch(CHAR) do n = n + 1 end
  return n
end

--- Number of placeholders in `s`.
function M.folds(s)
  local n = 0
  for _, ch in ipairs(M.chars(s)) do if #ch > 4 then n = n + 1 end end
  return n
end

--- Characters of `line` that end at or before byte `col`: a cursor inside a placeholder
--- stands before it.
local function chars_before(line, col)
  if not line:find('[', 1, true) then return M.len(line:sub(1, col)) end
  local ends, n = {}, 0
  M.chars(line, ends)
  while ends[n + 1] and ends[n + 1] <= col do n = n + 1 end
  return n
end

local function is_rule(text, cols)
  local n = M.len(text)
  return n >= math.max(10, math.floor(cols / 2)) and text:gsub('─', '') == ''
end

--- The rule above the prompt box of a named session holds its title ("───── title ─").
--- It is also drawn on its own, below a dialog.
local function is_title_rule(text, cols)
  if not text:find('^─') then return false end
  local label = text:gsub('─', '')
  return text:find('─$') ~= nil and label:find('^ .* $') ~= nil and vim.fn.strdisplaywidth(text) >= cols - 1
end

--- Locates the prompt box: the rows between the two horizontal rules around the cursor.
--- @param rows string[] screen row texts, 1-based list for screen rows 0..n-1
--- @param cursor_row integer 0-based cursor row
--- @param cols integer screen width
--- @param tall boolean? the box may be taller than the screen: without a rule above the
--- cursor, it starts on the first row and is `cut`
--- @return { first: integer, last: integer, cut: true? }? 0-based inclusive content rows
function M.find_region(rows, cursor_row, cols, tall)
  -- in a framed panel's own input (the side chat /btw opens): never the prompt
  if (rows[cursor_row + 1] or ''):find('^│') then return nil end
  local top, bottom
  for r = cursor_row - 1, 0, -1 do
    local row = rows[r + 1] or ''
    if is_rule(row, cols) or is_title_rule(row, cols) then top = r; break end
  end
  for r = cursor_row + 1, #rows - 1 do
    if is_rule(rows[r + 1] or '', cols) then bottom = r; break end
  end
  if tall and not top and bottom then return { first = 0, last = bottom - 1, cut = true } end
  if not top or not bottom or bottom - top < 2 then return nil end
  return { first = top + 1, last = bottom - 1 }
end

--- Row above the dialog on screen: the lowest horizontal rule with anything under it.
--- Also returns the first non-blank row under it. Both 1-based.
local function dialog_top(rows, cols)
  local below, last = nil, #rows
  -- A prompt box Claude keeps drawn under a panel (while it is busy) is not part of it.
  local rule = function(r) return is_rule(rows[r], cols) or is_title_rule(rows[r], cols) end
  local b = last
  while b > 1 and not rule(b) do b = b - 1 end
  local t = b - 1
  while t > 1 and not rule(t) do t = t - 1 end
  if t > 1 and t < b - 1 and rows[t + 1]:find('^❯') and not rows[t + 1]:find('^❯%s*%d+%.') then last = t - 1 end
  for r = last, 1, -1 do
    -- a framed panel's top border is one too
    if is_rule(rows[r], cols) or is_title_rule(rows[r], cols) or rows[r]:find('^╭─') then
      if below then return r, below end
    elseif rows[r]:find('%S') then
      below = r
    end
  end
end

local function is_word(ch) return ch ~= nil and ch ~= '_' and vim.fn.charclass(ch) >= 2 end

--- Where Claude's word motions and line keys go from character offset `off` in `text`.
--- @param to 'line_start'|'line_end'|'word_start'|'word_end'
--- @return integer offset in characters
function M.motion(text, off, to)
  local ch = M.chars(text)
  if to == 'line_start' then
    while off > 0 and ch[off] ~= '\n' do off = off - 1 end
  elseif to == 'line_end' then
    while off < #ch and ch[off + 1] ~= '\n' do off = off + 1 end
  elseif to == 'word_end' then
    while off < #ch and not is_word(ch[off + 1]) do off = off + 1 end
    while is_word(ch[off + 1]) do off = off + 1 end
  else
    while off > 0 and not is_word(ch[off]) do off = off - 1 end
    while is_word(ch[off]) do off = off - 1 end
  end
  return off
end

local scratch
--- Where Neovim's own motion `keys` (`w`, `$`, `fx`, `;` ...) go from character offset `at` in
--- `text`, which is in no buffer. One past the end of a line is a place, as typing leaves it.
--- @return integer offset in characters
function M.normal_motion(text, at, keys)
  if not (scratch and vim.api.nvim_buf_is_valid(scratch)) then scratch = vim.api.nvim_create_buf(false, true) end
  local lines = vim.split(text, '\n', { plain = true })
  vim.api.nvim_buf_set_lines(scratch, 0, -1, false, lines)
  local row, col = M.position(lines, at)
  return vim.api.nvim_buf_call(scratch, function()
    local ve = vim.wo.virtualedit
    vim.wo.virtualedit = 'onemore'
    vim.api.nvim_win_set_cursor(0, { row + 1, col })
    vim.cmd('silent! keepjumps normal! ' .. keys)
    local c = vim.api.nvim_win_get_cursor(0)
    vim.wo.virtualedit = ve
    return M.offset(lines, c[1] - 1, c[2])
  end)
end

--- 0-based row of the border above the dialog on screen, or of the prompt line a panel
--- without a border follows, if any.
function M.dialog_rule(rows, cols)
  local r = dialog_top(rows, cols)
  if r then return r - 1 end
  -- /btw while Claude is busy: its panel sits on the prompt box Claude keeps drawn, from its
  -- question (the prompt it answers may be long gone)
  for i = #rows, 1, -1 do
    if rows[i]:find('to close%s*$') then
      local b = i + 1
      while rows[b] and not rows[b]:find('%S') do b = b + 1 end
      if not (rows[b] and (is_rule(rows[b], cols) or is_title_rule(rows[b], cols))) then break end
      for j = i - 1, math.max(i - 40, 1), -1 do
        if rows[j]:find('^%s+/btw ') then return j - 1 end
      end
      break
    end
  end
  -- a panel without a border, as /btw draws one: from the prompt it answers
  for i = #rows, 1, -1 do
    if rows[i]:find('^❯ ') then return i - 1 end
  end
end

--- Identity of the dialog on screen: its first non-blank row (its title, e.g. "Resume
--- session", "Bash command"), digits removed so counters like "(3 of 48)" do not change it.
--- @param rows string[] screen row texts
--- @return string? id, integer? row 0-based
function M.dialog_id(rows, cols)
  local _, first = dialog_top(rows, cols)
  if first then return (rows[first]:gsub('%d', '')), first - 1 end
end

function M.without_checks(text) return (text:gsub('✔', ''):gsub('☐', ''):gsub('☒', ''):gsub('[ \t]+', ' ')) end

-- Rows that identify a dialog whose top is off the screen. Not all of them: the rows still
-- visible change when an option below gets taller.
local TALL_HEAD = 10

--- Whether the rows under the prompt box say that Claude is replying or has commands or
--- agents in the background.
--- @param last integer 0-based last row of the prompt box
function M.footer_busy(rows, last)
  for r = last + 2, #rows do
    local row = rows[r]
    if row:find('esc to interrupt', 1, true) or row:find('↓ to manage', 1, true) or row:find('%f[%w]%d+ shells?%f[%W]')
        or row:find('^%s*◯ ') then
      return true
    end
  end
  return false
end

--- Screen rows where "esc to close" and the like is Claude's own key legend: the last
--- paragraph, a row with nothing else, and the /diff panel. Text above them may be a command
--- waiting for permission or an answer, which must be shown as it is.
--- @return table<integer, integer> legend row to byte position of "esc", both 1-based
function M.esc_hints(rows, cols)
  local out, last = {}, #rows
  while last > 0 and not rows[last]:find('%S') do last = last - 1 end
  local first = last
  while first > 1 and rows[first - 1]:find('%S') and not is_rule(rows[first - 1], cols) do first = first - 1 end
  local numbered = M.dialog_head(rows, cols) ~= nil
  local panel = false
  for r, row in ipairs(rows) do
    if row:find('✕─╮$') then panel = true elseif row:find('^╰') then panel = false end
    if r >= first and r <= last or panel and row:find('^│') or not numbered and row:find('^%s*esc to %l+$') then
      local at = row:find('%f[%w][Ee]sc to%f[%W]')
      -- a legend separates its keys with dots
      local before = at and row:sub(1, at - 1):gsub('^│', '')
      if at and (not before:find('%S') or before:find('· $')) then out[r] = at end
    end
  end
  return out
end

--- What a dialog with numbered options is about: its text above them, without check marks.
--- Nil for other dialogs.
function M.dialog_head(rows, cols)
  local top = dialog_top(rows, cols)
  local first = (top or 0) + 1
  for r = first, #rows do
    -- the selected option; without the title, a numbered list in the text looks like the options
    if rows[r]:find('^%s*❯%s*%d+%.%s') or top and rows[r]:find('^%s*%d+%.%s') then
      if not top and not rows[r]:find('❯%s*1%.') then
        for q = r - 1, 1, -1 do if rows[q]:find('^%s*1%.%s') then r = q; break end end
      end
      return M.without_checks(table.concat(rows, '\n', top and first or math.max(first, r - TALL_HEAD), r - 1))
    end
  end
end

--- Locates the free text field of a menu ("❯ 3. Type something else") around the cursor:
--- the selected, numbered option plus the rows its text continues on.
--- @param rows string[] screen row texts
--- @param crow integer 0-based cursor row
--- @param ccol integer 0-based cursor column
--- @param known table<string, integer>? option number to text column, where already known
--- @return { first: integer, last: integer, prefix: integer, num: string }?
function M.find_field(rows, crow, ccol, known)
  local first, prefix, num
  for r = crow, 0, -1 do
    local row = (rows[r + 1] or '') .. ' '
    local head = row:match('^%s*❯%s*%d+%.%s')
    if head then
      num = head:match('%d+')
      prefix = known and known[num] or M.len(row:match('^%s*❯%s*%d+%.%s%[[^%]]*%]%s') or head)
      first = r
      break
    elseif row:find('^%s?%s?%S') then
      return nil
    end
  end
  if not first or ccol < prefix then return nil end
  local last = first
  for r = first + 1, #rows - 1 do
    local row = rows[r + 1]
    if row:find('%S') then
      if #row:match('^ *') < prefix then break end
      last = r
    end
  end
  if crow > last then
    for r = last + 1, crow do if rows[r + 1]:find('%S') then return nil end end
    last = crow
  end
  return { first = first, last = last, prefix = prefix, num = num }
end

--- Rows of option `num` of a menu, selected or not: its numbered row plus the rows its text
--- continues on, from column `prefix`.
--- @param from integer? first 0-based row to look at
--- @return integer? first, integer? last
function M.option_rows(rows, num, prefix, from)
  for r = from or 0, #rows - 1 do
    if (rows[r + 1]:gsub('^%s*❯', '', 1)):find('^%s*' .. num .. '%.%s') then
      local last = r
      for q = r + 1, #rows - 1 do
        local row = rows[q + 1]
        if row:find('%S') then
          if #row:match('^ *') < prefix then break end
          last = q
        end
      end
      return r, last
    end
  end
end

--- 0-based row of what is selected in the dialog on screen: where Claude leaves its hidden
--- cursor, or else the "❯" marker.
--- @param crow integer? 0-based row of that cursor
function M.find_selected(rows, cols, crow)
  if crow and crow >= (dialog_top(rows, cols) or 0) and (rows[crow + 1] or ''):find('%S') then return crow end
  for r = dialog_top(rows, cols) or #rows, #rows - 1 do
    if rows[r + 1]:find('^%s*❯') then return r end
  end
end

--- Reads the prompt text from the box's rows (already stripped of the 2-column prefix).
--- Claude wraps long lines itself, at words, 2 columns short of the box width. A row
--- whose next word would not have fit is taken as wrapped.
--- @param rows string[] stripped row texts
--- @param width integer usable text width (screen cols minus prefix)
--- @return string text
function M.read_text(rows, width)
  local out = {}
  for i, row in ipairs(rows) do
    out[#out + 1] = row
    if i < #rows then
      local len, word = M.len(row), M.len(rows[i + 1]:match('^%S*'))
      if word > 0 and len + 1 + word > width - 2 then
        -- a single word longer than a row is cut without a space
        local cut = len >= width - 3 and M.len(row:match('%S*$')) + word > width - 3
        if not cut and not row:find('%s$') then out[#out + 1] = ' ' end
      else
        out[#out + 1] = '\n'
      end
    end
  end
  return table.concat(out)
end

--- Position in `text` that matches Claude's cursor, given what its screen shows before
--- the cursor. Only non-blank characters are compared, because the screen does not tell
--- blanks, line breaks and wrapping apart. `expected` wins when it agrees with them.
--- @param text string
--- @param expected integer? position the cursor should be at
--- @param before string screen text before the cursor, rows joined by '\n'
--- @return integer offset in characters
function M.screen_cursor(text, expected, before)
  local n = M.len((before:gsub('%s', '')))
  local lo, hi, seen = 0, nil, 0
  for i, ch in ipairs(M.chars(text)) do
    if not ch:find('^%s$') then
      if seen >= n then hi = i - 1; break end
      seen = seen + (#ch > 4 and M.len((ch:gsub('%s', ''))) or 1) -- a placeholder counts as drawn
      if seen >= n then lo = i end
    end
  end
  hi = hi or M.len(text)
  if expected and expected >= lo and expected <= hi then return expected end
  return math.min(lo + #before:match('%s*$'), hi)
end

--- Character offset of (row, byte col) in a list of lines joined by '\n'.
function M.offset(lines, row, col)
  local n = 0
  for i = 1, row do n = n + M.len(lines[i]) + 1 end
  return n + chars_before(lines[row + 1] or '', col)
end

--- Inverse of `offset`: returns 0-based row and byte col.
function M.position(lines, off)
  for i, line in ipairs(lines) do
    local n = M.len(line)
    if off <= n then
      local chars = M.chars(line)
      local col = 0
      for k = 1, off do col = col + #chars[k] end
      return i - 1, col
    end
    off = off - n - 1
  end
  local last = #lines
  return math.max(last - 1, 0), #(lines[last] or '')
end

--- An edit inside a placeholder cannot be made in Claude, where the placeholder is one
--- character. Makes it one that can, as Claude would: text typed into it goes after it,
--- and deleting part of it deletes all of it.
--- @param old string text before the edit
--- @param new string text after it
--- @param at integer? cursor byte offset in `new`
--- @return string new, integer? at
function M.mend(old, new, at)
  if not old:find('[', 1, true) then return new, at end
  local p, s = 0, 0
  while p < #old and p < #new and old:byte(p + 1) == new:byte(p + 1) do p = p + 1 end
  while s < #old - p and s < #new - p and old:byte(#old - s) == new:byte(#new - s) do s = s + 1 end
  local a, b = p + 1, #old - s -- changed bytes of `old`; none for an insertion before `a`
  local ends, from, to = {}, nil, nil
  for i, tok in ipairs(M.chars(old, ends)) do
    local e = ends[i]
    local st = e - #tok + 1
    if #tok > 4 and (b >= a and st <= b and e >= a and not (a <= st and b >= e) or b < a and st < a and a <= e) then
      from, to = math.min(from or st, st, a), math.max(to or e, e, b)
    end
  end
  if not from then return new, at end
  local whole, part = old:sub(from, to), new:sub(from, #new - (#old - to))
  -- Typed into: all of `whole` is still in `part`, in order, with the typed text between.
  -- Otherwise only what is not left of `whole` was typed.
  local left, j = {}, 1
  for ch in part:gmatch(CHAR) do
    if whole:sub(j, j + #ch - 1) == ch then j = j + #ch else left[#left + 1] = ch end
  end
  local kept = j > #whole
  if not kept then
    left, j = {}, 1
    for ch in part:gmatch(CHAR) do
      local k = whole:find(ch, j, true)
      if k then j = k + #ch else left[#left + 1] = ch end
    end
  end
  local mid = (kept and whole or '') .. table.concat(left)
  local out = new:sub(1, from - 1) .. mid .. new:sub(#new - (#old - to) + 1)
  if at and at >= from then at = at > #new - (#old - to) and at + #out - #new or from - 1 + #mid end
  return out, at
end

local function move(from, to)
  if to > from then return M.KEY.right:rep(to - from) end
  if to < from then return M.KEY.left:rep(from - to) end
  return ''
end

local function typed(chars, i, j)
  local t = {}
  -- Control characters would act as keys (ESC, ctrl chords), so only newline and tab survive.
  for k = i, j do
    local c = chars[k]
    t[#t + 1] = c == '\n' and M.KEY.newline or (c == '\t' or not c:find('^[%z\1-\31\127]$')) and c or nil
  end
  return table.concat(t)
end

--- `text` with each tab replaced by blanks up to the next stop of `ts` columns: Claude drops a
--- typed tab, so the prompt never holds one. `at` (a byte offset, or nil) moves along.
--- @return string text, integer? at
function M.expand_tabs(text, at, ts)
  if not text:find('\t', 1, true) then return text, at end
  local out, col, pos, moved = {}, 0, 0, 0 -- pos: bytes of `text` read so far
  for ch in text:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
    if ch == '\t' then
      local n = ts - col % ts
      if at and pos < at then moved = moved + n - 1 end
      out[#out + 1], col = (' '):rep(n), col + n
    else
      out[#out + 1] = ch
      col = ch == '\n' and 0 or col + vim.fn.strdisplaywidth(ch)
    end
    pos = pos + #ch
  end
  return table.concat(out), at and at + moved
end

--- Keystrokes that make Claude's prompt go from `old` (cursor `old_cur`) to `new`
--- (cursor `new_cur`). Offsets are in characters. Only the changed middle is retyped.
--- @param pasted? fun(text: string): boolean? whether the text put in was pasted
--- @return string keys
function M.plan(old, old_cur, new, new_cur, pasted)
  local a, b = M.chars(old), M.chars(new)
  local p = 0
  while p < #a and p < #b and a[p + 1] == b[p + 1] do p = p + 1 end
  local s = 0
  while s < #a - p and s < #b - p and a[#a - s] == b[#b - s] do s = s + 1 end
  local del_end = #a - s
  local keys = {}
  if del_end > p or #b - s > p then
    keys[#keys + 1] = move(old_cur, del_end)
    keys[#keys + 1] = M.KEY.backspace:rep(del_end - p)
    local text = typed(b, p + 1, #b - s)
    -- Pasted text goes as a paste, which Claude folds into a placeholder when large, as it
    -- does in a terminal. Typed or edited text never does, however much changed at once.
    if (#text > PASTE_MIN or text:find('\n.')) and pasted and pasted(text) then text = PASTE[1] .. text .. PASTE[2] end
    keys[#keys + 1] = text
    old_cur = #b - s
  end
  keys[#keys + 1] = move(old_cur, new_cur)
  return table.concat(keys)
end

--- Puts what was typed into `old` meanwhile (which made it `edited`) into `new` at `cur`.
--- @param at integer? cursor offset in `edited`
--- @return string text, integer cursor
function M.merge(old, edited, new, cur, at)
  local a, b, c = M.chars(old), M.chars(edited), M.chars(new)
  local p, s = 0, 0
  while p < #a and p < #b and a[p + 1] == b[p + 1] do p = p + 1 end
  while s < #a - p and s < #b - p and a[#a - s] == b[#b - s] do s = s + 1 end
  local typed_text = table.concat(b, '', p + 1, #b - s)
  local n = #b - s - p
  return table.concat(c, '', 1, cur) .. typed_text .. table.concat(c, '', cur + 1),
    cur + math.min(math.max((at or p + n) - p, 0), n)
end

return M
