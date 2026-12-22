if vim.g.loaded_bureauless then return end
vim.g.loaded_bureauless = true

local function complete(words)
  return function(lead, line)
    if line:find('^%s*%S+%s+%S*$') then
      return vim.tbl_filter(function(w) return vim.startswith(w, lead) end, words)
    end
    return {}
  end
end

-- `:BL` talks to Claude: the words below are shorthands, anything else goes to `claude` as is.
local FLAGS = { resume = '--resume', continue = '--continue' }
vim.api.nvim_create_user_command('BL', function(cmd)
  local args = cmd.fargs
  if args[1] == 'close' and #args == 1 then return require('bureauless').close() end
  if FLAGS[args[1]] then args[1] = FLAGS[args[1]] end
  require('bureauless').open(args)
end, {
  nargs = '*',
  complete = complete({ 'close', 'continue', 'resume' }),
  desc = 'Open Claude Code in the current window (close, resume, continue, or claude arguments)',
})

-- `:Bureauless` is about the plugin itself.
local META = {
  reload = function() require('bureauless').reload() end,
  health = function() vim.cmd.checkhealth('bureauless') end,
  debug = function() require('bureauless').debug() end,
}
vim.api.nvim_create_user_command('Bureauless', function(cmd)
  local fn = META[cmd.fargs[1]]
  if not fn then
    return vim.notify('bureauless: :Bureauless ' .. table.concat(vim.tbl_keys(META), '|')
      .. '. Claude itself is :BL', vim.log.levels.WARN)
  end
  fn()
end, { nargs = '?', complete = complete(vim.tbl_keys(META)), desc = 'Manage the bureauless plugin' })
