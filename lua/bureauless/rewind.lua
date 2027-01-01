-- In fullscreen Claude draws only the part of the conversation its screen shows, so one that is
-- resumed comes back only as far as that reaches. Its view scrolls back to the start, though:
-- while Claude is idle and nothing is typed, this pages through it from the top and puts what
-- comes before the conversation already in the buffer at its start. Anything typed, a dialog
-- or an answer stops it, back at the end; it goes on later, with what it found kept. Pages
-- that do not line up with what came before end it, with nothing guessed.
local uv = vim.uv
local M = {}

local HOME, PAGE_DOWN, END = '\27[1;5H', '\27[6~', '\27[1;5F'
local IDLE_MS = 1500 -- since the last key typed
local RETRY_MS = 1000 -- between checks for a quiet moment
local STEP_MS = 1500 -- for a page to come
local LATE_MAX = 3 -- pages that did not come before it gives up
local MATCH = 3 -- rows two pages must share, two of them not blank
local ANCHOR = 6 -- rows of the conversation already in the buffer looked for in the pages
local MAX_ROWS = 100000
local SETTLE_MS = 2000 -- for the view to be back at its end
-- The view's last rows are not always the conversation's: a line about the model, and, while
-- scrolled up, "Jump to bottom" drawn over the last row. The next page has them again.
local TAIL = 2

local function bare(text) return (text:gsub('%s+$', '')) end

local function busy(s)
  return s.destroyed or s.exited or s:working() or uv.now() - s.last_send < IDLE_MS or #s.queue > 0
    or s.hold ~= nil or s.where ~= 'prompt' or not s.region or s.region.field or s.dialog
end

local function solid(texts)
  local n = 0
  for _, t in ipairs(texts) do if t:find('%S') then n = n + 1 end end
  return n
end

--- The first rows of the conversation in the buffer, from its first one not blank.
local function anchor(s)
  local from = s.hist_n > 0 and s.hist or (s.view and s.view.texts) or {}
  local n = s.hist_n > 0 and s.hist_n or #from
  local out, i = {}, 1
  while i <= n and not from[i]:find('%S') do i = i + 1 end
  for k = i, math.min(n, i + ANCHOR - 1) do out[#out + 1] = from[k] end
  return solid(out) >= 2 and out or nil
end

local send

local function stop(s, w)
  if s.rewind ~= w then return end
  w.waiting, w.step = false, (w.step or 0) + 1
  if s.chan and not s.exited then vim.fn.chansend(s.chan, END) end
  s.settling = uv.now()
  s:schedule_flush()
end

local function finish(s, w, older)
  stop(s, w)
  s.rewind = nil
  if older and #older > 0 and not s.destroyed then s:prepend_history(older) end
end

--- Tries again once Claude is idle and nothing is being typed.
function M.try(s)
  local w = s.rewind
  if not w or w.waiting or s.destroyed then return end
  if busy(s) then return vim.defer_fn(function() M.try(s) end, RETRY_MS) end
  w.anchor = w.anchor or anchor(s)
  if not w.anchor then return finish(s, w) end
  w.pos, w.last, w.top = 1, nil, true
  send(s, w, HOME)
end

send = function(s, w, key)
  w.waiting, w.step = true, (w.step or 0) + 1
  local step = w.step
  vim.fn.chansend(s.chan, key)
  vim.defer_fn(function()
    if not (s.rewind == w and w.waiting and w.step == step) then return end
    -- no page came (a slow moment): later, a few times
    w.late = (w.late or 0) + 1
    if w.late >= LATE_MAX then return finish(s, w) end
    stop(s, w)
    vim.defer_fn(function() M.try(s) end, RETRY_MS)
  end, STEP_MS)
end

--- Where `page` (from its row `from` on) lines up with `found`, around `pos`: the index in
--- `found` of its row `from`, and how many rows match. Nil when no place, or more than one.
local function line_up(found, page, from, pos)
  local best, at, twice = 0, nil, false
  for j = pos, math.min(#found, pos + #page) do
    local n = 0
    while page[from + n] and found[j + n] and bare(found[j + n].text) == page[from + n] do n = n + 1 end
    -- to the end of either: what follows is new, or all of it was seen
    if (j + n - 1 == #found or from + n - 1 == #page) and n >= MATCH
        and solid(vim.list_slice(page, from, from + n - 1)) >= 2 then
      if n > best then best, at, twice = n, j, false elseif n == best then twice = true end
    end
  end
  if at and not twice then return at, best end
end

--- A frame of Claude's screen, while a page is awaited: taken here, not shown. Returns true
--- when it was.
function M.frame(s, rows, texts, reg)
  if s.settling then
    -- back to the end: until the view shows it, a frame of a page would look like a scroll
    local scrolled = reg and not reg.field
      and table.concat(texts, '\n', 1, math.max(reg.first, 1)):find('Jump to bottom', 1, true)
    if scrolled and uv.now() - s.settling < SETTLE_MS then return true end
    s.settling, s.view = nil, nil
  end
  local w = s.rewind
  if not (w and w.waiting) then return false end
  if s.exited or s.destroyed or uv.now() - s.last_send < IDLE_MS or #s.queue > 0 or not reg or reg.field then
    stop(s, w) -- given way: shown as usual
    vim.defer_fn(function() M.try(s) end, RETRY_MS)
    return false
  end
  -- "Jump to bottom" is drawn only while scrolled up: without it the view is at its end, and
  -- what came before was not found
  local up = table.concat(texts, '\n', 1, math.max(reg.first, 1)):find('Jump to bottom', 1, true)
  if not up and not w.top then return finish(s, w) or true end
  local top = math.max(reg.first - 1 - TAIL, 0)
  local page = vim.tbl_map(bare, vim.list_slice(texts, 1, top))
  if w.last and vim.deep_equal(page, w.last) then return true end -- not the next page yet
  w.last, w.waiting = page, false
  local found = w.found
  if #found == 0 then
    for i = 1, top do found[i] = rows[i] end
  else
    -- a page after the first may start with the prompt Claude keeps in view: from the row after
    local from = w.top and 1 or 2
    local at, n = line_up(found, page, from, w.pos)
    if not at then return finish(s, w) or true end
    w.pos = at
    if at + n - 1 == #found then
      for i = from + n, top do found[#found + 1] = rows[i] end
    end
  end
  w.top = false
  -- the conversation already in the buffer reached: what comes before it is what was missing
  local a = w.anchor
  for i = math.max(1, w.checked or 1), #found - #a + 1 do
    local k = 1
    while k <= #a and bare(found[i + k - 1].text) == bare(a[k]) do k = k + 1 end
    if k > #a then return finish(s, w, vim.list_slice(found, 1, i - 1)) or true end
  end
  w.checked = math.max(1, #found - #a + 2)
  if #found > MAX_ROWS then return finish(s, w) or true end
  if busy(s) then
    stop(s, w)
    vim.defer_fn(function() M.try(s) end, RETRY_MS)
  else
    send(s, w, PAGE_DOWN)
  end
  return true
end

--- For a session resumed in fullscreen: starts looking for what its screen does not show.
function M.start(s)
  s.rewind = { found = {} }
  vim.defer_fn(function() M.try(s) end, IDLE_MS)
end

return M
