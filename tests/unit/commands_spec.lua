-- The user commands, with the plugin's functions replaced by recorders.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h')

local function setup()
  local calls = {}
  package.loaded.bureauless = {
    open = function(args) calls[#calls + 1] = { 'open', args } end,
    close = function() calls[#calls + 1] = { 'close' } end,
    reload = function() calls[#calls + 1] = { 'reload' } end,
  }
  vim.g.loaded_bureauless = nil
  dofile(root .. '/plugin/bureauless.lua')
  return calls
end

local function teardown()
  package.loaded.bureauless = nil
  pcall(vim.api.nvim_del_user_command, 'BL')
  pcall(vim.api.nvim_del_user_command, 'Bureauless')
end

return {
  [':BL opens, with shorthands and claude arguments'] = function(t)
    local calls = setup()
    vim.cmd('BL')
    vim.cmd('BL resume')
    vim.cmd('BL continue --model haiku')
    vim.cmd('BL --model haiku')
    vim.cmd('BL close the file') -- a prompt that starts with a subcommand word
    vim.cmd('BL close')
    vim.cmd('BL exit')
    teardown()
    t.eq({
      { 'open', {} },
      { 'open', { '--resume' } },
      { 'open', { '--continue', '--model', 'haiku' } },
      { 'open', { '--model', 'haiku' } },
      { 'open', { 'close', 'the', 'file' } },
      { 'close' },
      { 'close' },
    }, calls)
  end,
  [':Bureauless runs the plugin commands, and only those'] = function(t)
    local calls = setup()
    vim.cmd('Bureauless reload')
    local warned
    local notify = vim.notify
    vim.notify = function(msg, _) warned = msg end
    vim.cmd('Bureauless')
    vim.notify = notify
    t.eq({ 'BL', 'close', 'continue', 'exit', 'resume' },
      vim.list_extend({ 'BL' }, vim.fn.getcompletion('BL ', 'cmdline')))
    t.eq({ 'reload' }, vim.fn.getcompletion('Bureauless re', 'cmdline'))
    t.eq({ 'health' }, vim.fn.getcompletion('Bureauless he', 'cmdline'))
    t.eq({ 'debug' }, vim.fn.getcompletion('Bureauless de', 'cmdline'))
    local config = vim.env.CLAUDE_CONFIG_DIR
    vim.env.CLAUDE_CONFIG_DIR = vim.fn.tempname() -- no saved conversations to complete
    local titles = vim.fn.getcompletion('BL resume ', 'cmdline')
    vim.env.CLAUDE_CONFIG_DIR = config
    t.eq({}, titles)
    teardown()
    t.eq({ { 'reload' } }, calls)
    t.ok(warned and warned:find(':BL', 1, true), warned)
  end,
}
