-- Claude's commands that open panels or end the session, through the plugin, in a session
-- of their own: one MCP server, one skill and one earlier conversation set up before Claude
-- starts. `/ide` is left out: with an editor on the PATH it installs an extension into it.
local api = vim.api
local h = dofile(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)) .. '/../claude.lua')
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h')
local fake, feed, shows, command = h.fake, h.feed, h.shows, h.command
local session

local function prepare(env)
  -- no display: Claude copies through the terminal everywhere, never to the machine's clipboard
  env.DISPLAY, env.WAYLAND_DISPLAY = '', ''
  local dir = env.CLAUDE_CONFIG_DIR
  vim.fn.mkdir(dir .. '/skills/greet', 'p')
  vim.fn.writefile({ '---', 'name: greet', 'description: Says hello in a friendly way', '---', 'Say hello.' },
    dir .. '/skills/greet/SKILL.md')
  vim.fn.writefile({ vim.json.encode({ mcpServers = { fake = { command = vim.v.progpath,
    args = { '--headless', '--clean', '-l', root .. '/tests/fake_mcp.lua' } } } }) }, dir .. '/mcp.json')
end

local function setup(t)
  if session then return end
  session = h.start(t, nil, prepare)
  -- a first conversation, for /resume to find; Claude is started again with the MCP server
  -- of the configuration made by `prepare`
  fake.on('an earlier talk', { { text = 'remembered answer' } })
  feed('ian earlier talk<CR><Esc>')
  t.ok(shows('remembered answer', 8000), 'no answer' .. h.screen())
  session:close()
  require('bureauless').setup(vim.tbl_extend('force', require('bureauless.config').options,
    { cmd = { 'claude', '--model', 'haiku', '--permission-mode', 'default', '--mcp-config', h.env.CLAUDE_CONFIG_DIR .. '/mcp.json' } }))
  session = require('bureauless').open()
  h.session = session
  t.ok(vim.wait(20000, function() return session.region ~= nil end, 100), 'prompt box never appeared')
  vim.wait(1000)
end

--- A dialog with `title` is open and holds the keys.
local function in_dialog(t, title)
  t.ok(vim.wait(8000, function() return session.dialog and session.where == 'dialog' end, 20), 'no dialog: ' .. vim.inspect(session.where) .. h.screen())
  t.ok((session.dialog_title or ''):find(title, 1, true), session.dialog_title)
end

--- The dialog closes with <C-c> and leaves an empty prompt box, in step with the buffer.
local function closes(t)
  t.ok(h.close_dialog(), 'did not close' .. h.screen())
  t.eq('', h.wait_prompt(''))
  t.eq('', session.shadow)
end

return {
  ['0 a prompt goes to the session in the tab until it has a text prompt; an unknown command is an error'] = function(t)
    setup(t)
    local errors, notify = {}, vim.notify
    vim.notify = function(msg, level) if level == vim.log.levels.ERROR then errors[#errors + 1] = msg end end
    vim.g.loaded_bureauless = nil
    dofile(root .. '/plugin/bureauless.lua')
    local ok, err = xpcall(function()
      local buf = session.buf
      vim.cmd('BL /nosuchcmd')
      t.ok(vim.wait(8000, function() return #errors > 0 end, 50), 'no error' .. h.screen())
      t.eq({ 'bureauless: unknown command: /nosuchcmd' }, errors)
      t.eq(buf, api.nvim_get_current_buf())
      fake.on('first words', { { text = 'the first answer' } })
      vim.cmd('Bureauless first words')
      t.ok(shows('the first answer', 8000), 'the prompt did not reach the session' .. h.screen())
      -- after a text prompt, a new session takes the next one: here an unknown command, which
      -- closes it again
      vim.cmd('BL /nosuchcmd2')
      t.ok(api.nvim_get_current_buf() ~= buf, 'no new session')
      t.ok(vim.wait(20000, function() return #errors > 1 end, 50), 'no error for the new session')
      t.eq('bureauless: unknown command: /nosuchcmd2', errors[2])
      t.ok(vim.wait(5000, function() return api.nvim_get_current_buf() == buf end, 50), 'the new session stayed')
      t.eq('', h.wait_prompt(''))
      vim.wait(1000) -- settled, as after `setup`
    end, debug.traceback)
    vim.notify = notify
    if not ok then error(err, 0) end
  end,
  ['1 /mcp lists the configured server and opens its page'] = function(t)
    setup(t)
    command('mcp')
    in_dialog(t, 'MCP servers')
    t.ok(shows('fake') and shows('1 tool'), 'the server is not listed')
    feed('i<CR><Esc>')
    t.ok(shows('Status:') and shows('View tools'), 'no server page' .. h.screen())
    feed('i<CR><Esc>')
    t.ok(shows('echo'), 'the tool is not listed' .. h.screen())
    closes(t)
  end,
  ['2 /skills lists skills and searches them'] = function(t)
    setup(t)
    command('skills')
    in_dialog(t, 'Skills')
    t.ok(shows('greet'), 'the skill is not listed')
    feed('i/zz<Esc>')
    t.ok(shows('⌕ zz'), 'the search did not get its letters')
    closes(t)
  end,
  ['3 /copy picks one code block of the answer'] = function(t)
    setup(t)
    fake.on('code please', { { text = 'Here:\n\n```lua\nprint(1)\n```\n\nand\n\n```sh\necho 2\n```' } })
    feed('icode please<CR><Esc>')
    t.ok(shows('echo 2', 8000), 'no answer' .. h.screen())
    command('copy')
    in_dialog(t, 'Copy response')
    vim.g.clipboard = { name = 'test', copy = { ['+'] = function(lines) vim.g.copied = lines end, ['*'] = function() end },
      paste = { ['+'] = function() return {} end, ['*'] = function() return {} end } }
    feed('i<Down><CR><Esc>')
    t.ok(vim.wait(5000, function() return session.region ~= nil and not session.dialog end, 50), 'the picker stayed')
    t.ok(shows("terminal's clipboard"), 'not copied through the terminal' .. h.screen())
    t.ok(vim.wait(2000, function() return vim.g.copied ~= nil end, 20), 'the + register did not get it')
    t.eq({ 'print(1)' }, vim.g.copied)
    t.eq('', h.wait_prompt(''))
  end,
  ['4 /tasks shows a command running in the background'] = function(t)
    setup(t)
    fake.on('wait in the background', { { tool = 'Bash',
      input = { command = 'sleep 25', description = 'Wait', run_in_background = true } } })
    feed('iwait in the background<CR><Esc>')
    if shows('Do you want to proceed?', 3000) then feed('i1<Esc>') end -- Claude may not ask for `sleep`
    t.ok(shows('Running in the background', 10000), 'not running' .. h.screen())
    t.ok(vim.wait(10000, function() return session.region ~= nil end, 50), 'the prompt box did not come back')
    command('tasks')
    in_dialog(t, '') -- with one task, its own page: titled with the command's description
    t.ok(shows('sleep 25'), 'the command is not listed' .. h.screen())
    closes(t)
  end,
  ['5 /resume opens the earlier conversation'] = function(t)
    setup(t)
    command('resume')
    in_dialog(t, 'Resume session')
    t.ok(shows('an earlier talk'), 'the earlier conversation is not listed' .. h.screen())
    feed('i<CR><Esc>')
    t.ok(vim.wait(10000, function() return session.region ~= nil and not session.dialog end, 50), 'did not resume')
    t.ok(shows('remembered answer'), 'the earlier answer is not shown' .. h.screen())
    t.eq('', h.wait_prompt(''))
  end,
  ['6 commands needing an account or the network say so and leave the prompt usable'] = function(t)
    setup(t)
    for _, cmd in ipairs({ 'feedback', 'privacy-settings', 'advisor', 'import', 'teleport' }) do
      command(cmd)
      t.ok(vim.wait(5000, function() return session.region ~= nil and not session.dialog end, 50), cmd .. ': no prompt box' .. h.screen())
      t.eq('', h.wait_prompt(''), cmd .. h.screen())
      vim.wait(3000, function() return session.shadow == '' end, 20) -- the buffer follows once Claude settles
      t.eq('', session.shadow, cmd)
      feed('ihi<Esc>')
      t.eq('hi', h.wait_prompt('hi'), cmd .. ': typing does not reach Claude')
      feed('cc<Esc>')
      t.eq('', h.wait_prompt(''), cmd)
    end
  end,
  ['7 /background leaves the attach command, and :BL /attach brings the session back'] = function(t)
    setup(t)
    local notify = vim.notify
    vim.notify = function() end -- "Copied: ..."
    local ok, err = xpcall(function()
      vim.g.clipboard = { name = 'test', copy = { ['+'] = function(lines) vim.g.copied = lines end, ['*'] = function() end },
        paste = { ['+'] = function() return {} end, ['*'] = function() return {} end } }
      local buf = session.buf
      command('background')
      t.ok(vim.wait(15000, function() return not api.nvim_buf_is_valid(buf) end, 50), 'the buffer stayed' .. h.screen())
      local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n')
      local id = text:match('claude attach (%x+)')
      t.ok(id and text:find('backgrounded', 1, true), 'no attach command in:\n' .. text)
      feed('<CR>')
      t.eq({ 'claude attach ' .. id }, vim.g.copied)
      -- `:BL /attach <id>` is `claude attach <id>` with the plain command
      require('bureauless').setup(vim.tbl_extend('force', require('bureauless.config').options, { cmd = { 'claude' } }))
      session = require('bureauless').open({ 'attach', id })
      h.session = session
      t.ok(vim.wait(20000, function() return session.region ~= nil end, 100), 'no prompt box after attach' .. h.screen())
      t.ok(shows('/teleport', 8000), 'not the same conversation' .. h.screen()) -- its last command
      feed('ihi<Esc>')
      t.eq('hi', h.wait_prompt('hi'))
    end, debug.traceback)
    -- stop the background session and the service Claude started for it (one per configuration)
    if session and api.nvim_buf_is_valid(session.buf) then session:close() end
    vim.system({ 'claude', 'daemon', 'stop', '--any' }, { env = h.env }):wait(30000)
    vim.notify = notify
    if not ok then error(err, 0) end
  end,
}
