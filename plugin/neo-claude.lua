if vim.g.loaded_neo_claude then return end
vim.g.loaded_neo_claude = true

vim.api.nvim_create_user_command('NeoClaude', function(cmd)
  require('neo-claude').open(cmd.fargs)
end, { nargs = '*', desc = 'Open Claude Code in the current window' })

vim.api.nvim_create_user_command('NeoClaudeClose', function()
  require('neo-claude').close()
end, { desc = 'End the Claude Code session of this buffer and close it' })

vim.api.nvim_create_user_command('NeoClaudeReload', function()
  require('neo-claude').reload()
end, { desc = 'Reload neo-claude and restart its sessions on the same conversations' })
