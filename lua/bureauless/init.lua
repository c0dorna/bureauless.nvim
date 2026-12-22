local M = {}

--- @param opts table? see `require('bureauless.config').defaults`
function M.setup(opts)
  require('bureauless.config').setup(opts)
end

--- Starts Claude Code in the current window.
--- @param args string[]? extra arguments for the `claude` command
function M.open(args)
  return require('bureauless.session').open(args)
end

--- Ends the session of the given buffer (default: current) and goes back to what its window
--- showed before. Closing only the window keeps Claude running, like any hidden buffer.
function M.close(buf)
  local s = M.get(buf)
  if not s then return vim.notify('bureauless: no session in this buffer', vim.log.levels.WARN) end
  s:close()
end

--- Reloads the plugin's Lua code and restarts every open session on the code just
--- loaded, in the same window and on the same conversation (`claude --resume`).
--- Meant for working on the plugin itself.
function M.reload()
  local api = vim.api
  local opts = require('bureauless.config').options
  local todo = {}
  for buf, s in pairs(require('bureauless.session').by_buf) do
    todo[#todo + 1] = { buf = buf, win = s:win(), args = s:resume_args(), prev = s.prev }
    s:destroy()
  end
  for name in pairs(package.loaded) do
    if name:find('^bureauless') then package.loaded[name] = nil end
  end
  require('bureauless.config').setup(opts)
  for _, t in ipairs(todo) do
    if t.win and api.nvim_win_is_valid(t.win) then
      api.nvim_win_call(t.win, function()
        -- The old buffer goes first, so the new one can take its name.
        local tmp = api.nvim_create_buf(false, true)
        vim.bo[tmp].bufhidden = 'wipe'
        api.nvim_win_set_buf(t.win, tmp)
        pcall(api.nvim_buf_delete, t.buf, { force = true })
        require('bureauless.session').open(t.args, t.prev)
      end)
    else
      pcall(api.nvim_buf_delete, t.buf, { force = true })
    end
  end
end

--- Writes a debug report of the session in the given buffer (default: current, or the only one)
--- to Neovim's state folder, and returns its path. The report holds conversation text; it stays
--- on this machine unless sent on purpose.
---@return string? path
function M.debug(buf)
  local s = M.get(buf)
  if not s then
    local all = vim.tbl_values(require('bureauless.session').by_buf)
    s = #all == 1 and all[1] or nil
  end
  if not s then return vim.notify('bureauless: no session to report on', vim.log.levels.WARN) end
  -- owner-only: the report holds conversation text
  local uv = vim.uv or vim.loop
  local dir = vim.fn.stdpath('state') .. '/bureauless'
  vim.fn.mkdir(dir, 'p', 448) -- 0700
  uv.fs_chmod(dir, 448)
  local path = ('%s/debug-%s.txt'):format(dir, os.date('%Y%m%d-%H%M%S'))
  local fd, err = uv.fs_open(path, 'w', 384) -- 0600
  if not fd then
    return vim.notify('bureauless: cannot write the debug report: ' .. tostring(err), vim.log.levels.ERROR)
  end
  uv.fs_write(fd, s:debug_report())
  uv.fs_close(fd)
  vim.g.bureauless_last_debug = path
  vim.notify('bureauless: debug report written to ' .. path .. ' (it holds conversation text)')
  return path
end

--- Session of the given buffer (default: current), if any.
function M.get(buf)
  return require('bureauless.session').by_buf[buf or vim.api.nvim_get_current_buf()]
end

return M
