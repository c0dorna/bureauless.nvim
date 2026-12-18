local M = {}

--- @param opts table? see `require('neo-claude.config').defaults`
function M.setup(opts)
  require('neo-claude.config').setup(opts)
end

--- Starts Claude Code in the current window.
--- @param args string[]? extra arguments for the `claude` command
function M.open(args)
  return require('neo-claude.session').open(args)
end

--- Session of the given buffer (default: current), if any.
function M.get(buf)
  return require('neo-claude.session').by_buf[buf or vim.api.nvim_get_current_buf()]
end

return M
