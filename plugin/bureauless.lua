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
-- `:BL resume` also takes a conversation's position in Claude's list (0 is the newest) or title.
local FLAGS = { resume = '--resume', r = '--resume', continue = '--continue' }
local words = complete({ 'close', 'continue', 'exit', 'resume' })
vim.api.nvim_create_user_command('BL', function(cmd)
  local args = cmd.fargs
  if (args[1] == 'close' or args[1] == 'exit') and #args == 1 then return require('bureauless').close() end
  if FLAGS[args[1]] == '--resume' and args[2] and not args[2]:find('^-') then
    args = { '--resume', require('bureauless.resume').resolve(cmd.args:match('^%S+%s+(.-)%s*$')) }
  elseif FLAGS[args[1]] then
    args[1] = FLAGS[args[1]]
  end
  require('bureauless').open(args)
end, {
  nargs = '*',
  complete = function(lead, line)
    local sub = line:match('^%s*%S+%s+(%S+)%s')
    if sub == 'resume' or sub == 'r' then return require('bureauless.resume').complete(lead, line) end
    return words(lead, line)
  end,
  desc = 'Open Claude Code in the current window (close or exit, resume, continue, or claude arguments)',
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
