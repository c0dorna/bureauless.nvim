-- What closing a session's windows does, by `on_close_pane`.
local api = vim.api
local h = dofile(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)) .. '/../claude.lua')

--- Starts a session with `on_close_pane` set, next to an empty window, and closes its windows.
local function close_panes(t, value)
  local s = h.start(t)
  require('bureauless.config').options.on_close_pane = value
  local keep = api.nvim_get_current_win()
  vim.cmd('topleft new')
  local other = api.nvim_get_current_win()
  api.nvim_set_current_win(keep)
  for _, win in ipairs(vim.fn.win_findbuf(s.buf)) do api.nvim_win_close(win, false) end
  api.nvim_set_current_win(other)
  vim.wait(500)
  return s
end

return {
  ['by default closing the windows only hides the session'] = function(t)
    local s = close_panes(t, nil)
    t.ok(not s.destroyed and api.nvim_buf_is_valid(s.buf), 'the session ended')
    s:close()
  end,
  ["on_close_pane = 'end' ends the session with its last window"] = function(t)
    local s = close_panes(t, 'end')
    t.ok(vim.wait(3000, function() return s.destroyed and not api.nvim_buf_is_valid(s.buf) end, 50), 'still running')
  end,
  ['on_close_pane as a function is called with the session'] = function(t)
    local got
    local s = close_panes(t, function(session) got = session end)
    t.ok(vim.wait(3000, function() return got ~= nil end, 50), 'not called')
    t.eq(s, got)
    t.ok(not s.destroyed, 'a function decides by itself')
    s:close()
  end,
  ['another buffer in the box takes the place of both windows'] = function(t)
    for _, left in pairs(require('bureauless.session').by_buf) do left:close() end -- from the tests before
    vim.cmd('silent! only')
    local s = h.start(t)
    t.ok(s.box_win and s.log_win, 'not split')
    local box = s.box_win
    api.nvim_set_current_win(box)
    vim.cmd('enew')
    vim.wait(500)
    t.eq({ box }, api.nvim_tabpage_list_wins(0), 'the log stayed')
    t.ok(not s.destroyed, 'the session ended')
    -- a new session in the box: it gets the whole place, as a pair of its own
    api.nvim_win_set_buf(box, s.buf)
    t.ok(vim.wait(2000, function() return #api.nvim_tabpage_list_wins(0) == 2 end, 20), 'not split again')
    api.nvim_set_current_win(s.box_win)
    local new = require('bureauless').open()
    h.session = new
    t.ok(vim.wait(20000, function() return new.region ~= nil end, 100), 'prompt box never appeared')
    vim.wait(500)
    local wins = api.nvim_tabpage_list_wins(0)
    t.eq(2, #wins, vim.inspect(vim.tbl_map(function(w) return api.nvim_win_get_buf(w) end, wins)))
    for _, w in ipairs(wins) do t.eq(new.buf, api.nvim_win_get_buf(w)) end
    s:close()
    new:close()
  end,
}
