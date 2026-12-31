if vim.g.loaded_bureauless then return end
vim.g.loaded_bureauless = true

-- `:BL` and `:Bureauless` are one command. A first word with a `/` is one of the plugin's
-- commands below, or else one of Claude's, sent as a prompt. Leading `-` words are `claude`
-- flags, up to a `--` after which the prompt starts. Anything else is a prompt: for the
-- session shown in this tab while it has had no text prompt yet, otherwise for a new one.

--- The session shown in the current tab, the current window's first.
local function tab_session()
  local by_buf = require('bureauless.session').by_buf
  local wins = vim.api.nvim_tabpage_list_wins(0)
  table.insert(wins, 1, vim.api.nvim_get_current_win())
  for _, win in ipairs(wins) do
    local s = by_buf[vim.api.nvim_win_get_buf(win)]
    if s then return s, win end
  end
end

local function open(args) return require('bureauless').open(args) end

--- `rest`: the words after the command, as typed.
local COMMANDS = {
  ['/close'] = function() require('bureauless').close() end,
  ['/resume'] = function(rest)
    if rest == '' or rest:find('^%-') then -- the picker, with flags
      return open(vim.list_extend({ '--resume' }, vim.split(rest, '%s+', { trimempty = true })))
    end
    open({ '--resume', require('bureauless.resume').resolve(rest) })
  end,
  ['/continue'] = function(rest)
    open(vim.list_extend({ '--continue' }, vim.split(rest, '%s+', { trimempty = true })))
  end,
  ['/attach'] = function(rest) open({ 'attach', rest }) end,
  ['/reload'] = function() require('bureauless').reload() end,
  ['/reload!'] = function() require('bureauless').reload(true) end,
  ['/health'] = function() vim.cmd.checkhealth('bureauless') end,
  ['/debug'] = function() require('bureauless').debug() end,
}
COMMANDS['/exit'], COMMANDS['/r'] = COMMANDS['/close'], COMMANDS['/resume']

local function run(cmd)
  local line = vim.trim(cmd.args)
  local first, rest = line:match('^(%S+)%s*(.*)$')
  if COMMANDS[first] then return COMMANDS[first](rest) end
  local flags, prompt = {}, line
  if line:find('^%-') then
    local f, p = line:match('^(.-)%s*%-%-%s+(.*)$')
    if line:match('^.-%s%-%-$') then f, p = line:sub(1, -4), '' end
    flags, prompt = vim.split(f or line, '%s+', { trimempty = true }), f and p or ''
  end
  local s, win = tab_session()
  if prompt ~= '' and #flags == 0 and s and s:fresh() then
    vim.api.nvim_set_current_win(win)
    if prompt:find('^/') then s:watch_unknown(prompt:match('^%S+'), false) end
    return s:say(prompt)
  end
  if prompt ~= '' then flags[#flags + 1] = prompt end
  local new = open(flags)
  if new and prompt ~= '' then
    new.prompted = not prompt:find('^/')
    if prompt:find('^/') then new:watch_unknown(prompt:match('^%S+'), true) end
  end
end

local NAMES = vim.tbl_keys(COMMANDS)
table.sort(NAMES)

local function complete(lead, line)
  local words = vim.split(line, '%s+')
  if #words == 2 then -- the command itself
    return vim.tbl_filter(function(w) return vim.startswith(w, lead) end, NAMES)
  end
  local sub = words[2]
  if sub == '/resume' or sub == '/r' or vim.tbl_contains(words, '--resume') then
    return require('bureauless.resume').complete(lead, line)
  end
  return {}
end

-- `/resume` names the conversations beside the menu of ids (functions from Neovim 0.12)
if vim.fn.exists('*wildtrigger') == 1 and vim.fn.exists('*cmdcomplete_info') == 1 then
  local group = vim.api.nvim_create_augroup('bureauless.cmdline', { clear = true })
  local function ours() return vim.fn.getcmdline():find('^%s*B[Lu]') ~= nil end
  vim.api.nvim_create_autocmd('CmdlineChanged', { group = group, pattern = ':', callback = function()
    if ours() then require('bureauless.cmdline').on_changed() end
  end })
  vim.api.nvim_create_autocmd('CmdlineLeave', { group = group, pattern = ':', callback = function()
    if package.loaded['bureauless.cmdline'] then require('bureauless.cmdline').on_leave() end
  end })
end

for _, name in ipairs({ 'BL', 'Bureauless' }) do
  vim.api.nvim_create_user_command(name, run, {
    nargs = '*', complete = complete,
    desc = 'Claude Code: /close /exit /resume /continue /attach /reload /reload! /health /debug, claude flags, '
      .. 'or a prompt',
  })
end
