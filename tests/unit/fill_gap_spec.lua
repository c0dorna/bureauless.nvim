-- After the screen gets shorter, Claude draws its last lines again and one row above them can be
-- overwritten instead of moved to the history; `fill_gap` takes it back from the screen before.
local api = vim.api
local Session = require('bureauless.session').Session

--- A session with only what `fill_gap` reads: the history, and the screen from before it shrank.
local function session(old, hist)
  local s = setmetatable({ buf = api.nvim_create_buf(false, true), hist = {}, hist_hl = {} }, { __index = Session })
  for i, text in ipairs(hist) do s.hist[i], s.hist_hl[i] = text, '' end
  s.hist_n = #hist
  api.nvim_buf_set_lines(s.buf, 0, -1, false, hist)
  local rows = vim.tbl_map(function(text) return { text = text, runs = {} } end, old)
  s.shrunk = { rows = rows, hist_n = 0 }
  return s
end

local function old_rows(n)
  local out = {}
  for i = 1, n do out[i] = 'old ' .. i end
  return out
end

return {
  ['the row lost above the screen comes back when the rows after it are on the screen'] = function(t)
    -- old 1-4 moved to the history, old 5 was overwritten, the screen starts at old 6
    local s = session(old_rows(10), { 'old 1', 'old 2', 'old 3', 'old 4' })
    s:fill_gap({ 'old 6', 'old 7', 'old 8', 'old 9' })
    t.eq({ 'old 1', 'old 2', 'old 3', 'old 4', 'old 5' }, vim.list_slice(s.hist, 1, s.hist_n))
    t.eq(s.hist, api.nvim_buf_get_lines(s.buf, 0, -1, false))
  end,
  ['the row lost above the screen comes back when the rows after it scrolled off too'] = function(t)
    -- Claude printed on before the next redraw: old 6-9 and more went to the history as well
    local s = session(old_rows(10), { 'old 1', 'old 2', 'old 3', 'old 4', 'old 6', 'old 7', 'old 8', 'old 9', 'new 1' })
    s:fill_gap({ 'new 2', 'new 3', 'new 4' })
    t.eq({ 'old 1', 'old 2', 'old 3', 'old 4', 'old 5', 'old 6', 'old 7', 'old 8', 'old 9', 'new 1' },
      vim.list_slice(s.hist, 1, s.hist_n))
    t.eq(s.hist, api.nvim_buf_get_lines(s.buf, 0, -1, false))
  end,
  ['nothing changes when no row was lost'] = function(t)
    local hist = { 'old 1', 'old 2', 'old 3', 'old 4', 'old 5', 'old 6', 'old 7', 'old 8' }
    local s = session(old_rows(10), hist)
    s:fill_gap({ 'old 9', 'old 10', 'new 1' })
    t.eq(hist, vim.list_slice(s.hist, 1, s.hist_n))
    s:fill_gap({ 'new 2', 'new 3' })
    t.eq(hist, vim.list_slice(s.hist, 1, s.hist_n))
  end,
}
