-- The user commands, with the plugin's functions replaced by recorders.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h')

local function setup()
  local calls = {}
  package.loaded.bureauless = {
    open = function(args) calls[#calls + 1] = { 'open', args } end,
    close = function() calls[#calls + 1] = { 'close' } end,
    reload = function() calls[#calls + 1] = { 'reload' } end,
    debug = function() calls[#calls + 1] = { 'debug' } end,
  }
  package.loaded['bureauless.session'] = { by_buf = {} }
  vim.g.loaded_bureauless = nil
  dofile(root .. '/plugin/bureauless.lua')
  return calls
end

local function teardown()
  package.loaded.bureauless = nil
  package.loaded['bureauless.session'] = nil
  pcall(vim.api.nvim_del_user_command, 'BL')
  pcall(vim.api.nvim_del_user_command, 'Bureauless')
end

return {
  [':BL and :Bureauless take the same commands, claude flags and prompts'] = function(t)
    local calls = setup()
    for _, name in ipairs({ 'BL', 'Bureauless' }) do
      vim.cmd(name)
      vim.cmd(name .. ' /resume')
      vim.cmd(name .. ' /continue --model haiku')
      vim.cmd(name .. ' --model haiku')
      vim.cmd(name .. ' --model haiku -- fix the bug')
      vim.cmd(name .. ' close the file') -- a prompt that starts with a command's name
      vim.cmd(name .. ' reload')
      vim.cmd(name .. ' /close')
      vim.cmd(name .. ' /exit')
      vim.cmd(name .. ' /reload')
      vim.cmd(name .. ' /debug')
      vim.cmd(name .. ' /attach 5792b7c5')
      vim.cmd(name .. ' /init')
    end
    teardown()
    local once = {
      { 'open', {} },
      { 'open', { '--resume' } },
      { 'open', { '--continue', '--model', 'haiku' } },
      { 'open', { '--model', 'haiku' } },
      { 'open', { '--model', 'haiku', 'fix the bug' } },
      { 'open', { 'close the file' } },
      { 'open', { 'reload' } },
      { 'close' },
      { 'close' },
      { 'reload' },
      { 'debug' },
      { 'open', { 'attach', '5792b7c5' } },
      { 'open', { '/init' } }, -- one of Claude's commands
    }
    t.eq(vim.list_extend(vim.deepcopy(once), once), calls)
  end,
  ['a prompt goes to the session in the tab until it has had a text prompt'] = function(t)
    local calls = setup()
    local said, watched = {}, {}
    local s = { prompted = false }
    function s.fresh() return not s.prompted end
    function s.say(_, text) said[#said + 1] = text; if not text:find('^/') then s.prompted = true end end
    function s.watch_unknown(_, command, close) watched[#watched + 1] = { command, close } end
    local buf = vim.api.nvim_create_buf(false, true)
    package.loaded['bureauless.session'].by_buf[buf] = s
    vim.cmd('vsplit')
    vim.api.nvim_win_set_buf(0, buf)
    vim.cmd('wincmd p') -- another window of the tab is current
    vim.cmd('BL /model')
    vim.cmd('Bureauless fix the bug')
    t.eq(buf, vim.api.nvim_get_current_buf(), 'the session window takes the focus')
    vim.cmd('BL another one')
    vim.cmd('BL --model haiku -- with flags') -- flags always start a new session
    vim.cmd('only')
    teardown()
    t.eq({ '/model', 'fix the bug' }, said)
    t.eq({ { '/model', false } }, watched)
    t.eq({ { 'open', { 'another one' } }, { 'open', { '--model', 'haiku', 'with flags' } } }, calls)
  end,
  ['completion offers the commands, and conversations after /resume'] = function(t)
    setup()
    local names = vim.fn.getcompletion('BL ', 'cmdline')
    local some = vim.fn.getcompletion('Bureauless /re', 'cmdline')
    local config = vim.env.CLAUDE_CONFIG_DIR
    vim.env.CLAUDE_CONFIG_DIR = vim.fn.tempname() -- no saved conversations to complete
    local titles = vim.fn.getcompletion('BL /resume ', 'cmdline')
    vim.env.CLAUDE_CONFIG_DIR = config
    teardown()
    t.eq({ '/attach', '/close', '/continue', '/debug', '/exit', '/health', '/r', '/reload', '/reload!', '/resume' }, names)
    t.eq({ '/reload', '/reload!', '/resume' }, some)
    t.eq({}, titles)
  end,
}
