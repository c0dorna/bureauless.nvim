-- The Neovim the recordings show: no config of anyone's, Claude answered by the test suite's
-- stand-in API. A scene's file (DEMO_LUA) adds answers and options before the plugin starts.
local root = vim.env.DEMO_ROOT
vim.opt.rtp:prepend(root)
vim.o.termguicolors, vim.o.laststatus, vim.o.number = true, 2, false
local plugins = vim.env.HOME .. '/../plugins'

-- a clipboard of its own: what Claude copies in a scene stays out of the machine's
local clip = {}
vim.g.clipboard = { name = 'demo',
  copy = { ['+'] = function(l) clip['+'] = l end, ['*'] = function(l) clip['*'] = l end },
  paste = { ['+'] = function() return clip['+'] or {} end, ['*'] = function() return clip['*'] or {} end } }

local fake = dofile(root .. '/tests/fake_api.lua')
local env = fake.env()
env.HOME = vim.env.HOME
-- Claude's config under the demo home, so no path of the machine's shows (a temp folder names
-- its user); one per Neovim, as the stand-in API's
do
  local dir = vim.env.HOME .. '/.claude-' .. vim.fn.getpid()
  vim.fn.mkdir(dir, 'p')
  vim.fn.writefile(vim.fn.readfile(env.CLAUDE_CONFIG_DIR .. '/.claude.json'), dir .. '/.claude.json')
  env.CLAUDE_CONFIG_DIR = dir
end
-- every demo project is trusted, as after answering Claude's folder question once
do
  local path = env.CLAUDE_CONFIG_DIR .. '/.claude.json'
  local cfg = vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
  for _, dir in ipairs(vim.fn.glob(vim.env.HOME .. '/projects/*', false, true)) do
    cfg.projects[vim.uv.fs_realpath(dir)] = { hasTrustDialogAccepted = true }
  end
  vim.fn.writefile({ vim.json.encode(cfg) }, path)
end
_G.demo = { fake = fake, opts = { cmd = { 'claude', '--model', 'haiku', '--permission-mode', 'default' }, env = env } }
if (vim.env.DEMO_NAME or '') ~= '' then vim.list_extend(_G.demo.opts.cmd, { '--name', vim.env.DEMO_NAME }) end
if (vim.env.DEMO_FILE or '') ~= '' then vim.cmd.edit(vim.env.DEMO_FILE) end

if vim.env.DEMO_AIRLINE == '1' then
  vim.opt.rtp:prepend(plugins .. '/vim-airline')
  vim.cmd.runtime('plugin/airline.vim')
end
if vim.env.DEMO_IRIS == '1' then
  vim.opt.rtp:prepend(plugins .. '/iris.nvim')
  dofile(vim.env.DEMO_ROOT .. '/.github/record/iris.lua')
end
if (vim.env.DEMO_LUA or '') ~= '' then dofile(vim.env.DEMO_LUA) end
require('bureauless').setup(_G.demo.opts)
if vim.env.DEMO_START == '1' then vim.schedule(function() vim.cmd('BL') end) end
