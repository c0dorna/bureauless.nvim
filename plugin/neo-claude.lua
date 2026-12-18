if vim.g.loaded_neo_claude then return end
vim.g.loaded_neo_claude = true

vim.api.nvim_create_user_command('NeoClaude', function(cmd)
  require('neo-claude').open(cmd.fargs)
end, { nargs = '*', desc = 'Open Claude Code in the current window' })
