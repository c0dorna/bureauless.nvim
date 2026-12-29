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
}
