-- :BL /resume picks a saved conversation by position or title, as Claude's picker lists them.
local resume = require('bureauless.resume')

local ID = { 'aaaaaaaa-0000-4000-8000-000000000001', 'bbbbbbbb-0000-4000-8000-000000000002',
  'cccccccc-0000-4000-8000-000000000003', 'dddddddd-0000-4000-8000-000000000004',
  'eeeeeeee-0000-4000-8000-000000000005' }

local function user(content, meta, at)
  return { type = 'user', isMeta = meta, message = { content = content }, timestamp = at }
end

--- A config folder with conversations for the current folder, the first the newest. The last has
--- neither a prompt nor a message, so Claude's picker leaves it out.
local function setup()
  local root = vim.fn.tempname()
  local dir = vim.fs.joinpath(root, 'projects', (vim.fn.getcwd():gsub('[^%w]', '-')))
  vim.fn.mkdir(dir, 'p')
  local lines = {
    { user('first'), { type = 'ai-title', aiTitle = 'old guess' }, { type = 'ai-title', aiTitle = 'Fix the "parser"' },
      { type = 'agent-color', agentColor = 'red' }, { type = 'agent-color', agentColor = 'green' } },
    { user('x'), { type = 'ai-title', aiTitle = 'ignored' }, { type = 'custom-title', customTitle = 'named one' } },
    { user('a caveat', true), user({ { type = 'text', text = '<command-name>/clear</command-name>\n  <command-args>' } }) },
    { { type = 'attachment', uuid = 'u1' }, { type = 'custom-title', customTitle = 'named, no prompt' } },
    { { type = 'custom-title', customTitle = 'empty' } },
  }
  -- the last prompt typed, then only tool results after it
  table.insert(lines[1], 2, user('second', nil, '2026-12-29T12:00:00.000Z'))
  table.insert(lines[1], 3, user({ { type = 'tool_result', content = 'x' } }, nil, '2026-12-29T13:00:00.000Z'))
  for i, id in ipairs(ID) do
    local path = vim.fs.joinpath(dir, id .. '.jsonl')
    vim.fn.writefile(vim.tbl_map(vim.json.encode, lines[i]), path)
    vim.uv.fs_utime(path, 1000 - i, 1000 - i)
  end
  vim.fn.writefile({}, vim.fs.joinpath(dir, 'not-a-session.txt'))
  -- started by a program through the SDK: Claude's picker leaves it out
  local sdk = vim.fs.joinpath(dir, 'ffffffff-0000-4000-8000-000000000006.jsonl')
  vim.fn.writefile(vim.tbl_map(vim.json.encode, { vim.tbl_extend('force', user('review'), { entrypoint = 'sdk-py' }) }),
    sdk)
  vim.uv.fs_utime(sdk, 2000, 2000)
  require('bureauless.config').setup({ env = { CLAUDE_CONFIG_DIR = root } })
end

return {
  ['conversations are listed newest first, with their titles'] = function(t)
    setup()
    t.eq({ { ID[1], 'Fix the "parser"' }, { ID[2], 'named one' }, { ID[3], '/clear' }, { ID[4], 'named, no prompt' } },
      vim.tbl_map(function(s) return { s.id, s.title } end, resume.list()))
  end,
  ['a position or a title becomes the session id; anything else is passed on'] = function(t)
    setup()
    t.eq({ ID[1], ID[2], ID[2], 'some words', '9' },
      { resume.resolve('0'), resume.resolve('1'), resume.resolve('named one'), resume.resolve('some words'),
        resume.resolve('9') })
  end,
  ['the color /color gave a conversation is the last one'] = function(t)
    setup()
    t.eq({ 'green', vim.NIL }, vim.tbl_map(function(s) return s.color or vim.NIL end, { unpack(resume.list(), 1, 2) }))
  end,
  ['ids complete in list order, by their start or by a part of the name'] = function(t)
    setup()
    t.eq({ ID[1], ID[2], ID[3], ID[4] }, resume.complete('', 'BL /resume '))
    t.eq({ ID[1] }, resume.complete('PARSER', 'BL /r PARSER'))
    t.eq({ ID[2], ID[4] }, resume.complete('named', 'Bureauless /resume named'))
    t.eq({ ID[2] }, resume.complete('bbbb', 'BL --model haiku --resume bbbb'))
    t.eq({}, resume.complete('zzz', 'BL /resume zzz'))
  end,
  ['an id anywhere in what follows /resume is the one'] = function(t)
    setup()
    t.eq(ID[3], resume.resolve('named one ' .. ID[3]))
  end,
  ['no saved conversations lists none'] = function(t)
    require('bureauless.config').setup({ env = { CLAUDE_CONFIG_DIR = vim.fn.tempname() } })
    t.eq({}, resume.list())
    t.eq('0', resume.resolve('0'))
  end,
  [':BL /r and :BL /resume open the resolved conversation'] = function(t)
    setup()
    local bl, got = require('bureauless'), {}
    local real = bl.open
    bl.open = function(args) got[#got + 1] = args end
    vim.g.loaded_bureauless = nil
    vim.cmd.runtime('plugin/bureauless.lua')
    vim.cmd('BL /r 1')
    vim.cmd('BL /resume Fix the "parser"')
    vim.cmd('BL /resume')
    vim.cmd('Bureauless /resume --model haiku')
    bl.open = real
    t.eq({ { '--resume', ID[2] }, { '--resume', ID[1] }, { '--resume' }, { '--resume', '--model', 'haiku' } }, got)
  end,
  ['the command Claude gives for another directory reads back as directory and id'] = function(t)
    local moved = require('bureauless.session').moved_session
    local dir = vim.fn.tempname() .. "/it's here"
    vim.fn.mkdir(dir, 'p')
    local id = ID[1]
    t.eq({ dir, id }, { moved(' cd ' .. dir:gsub(' ', '\\ ') .. ' && claude --resume ' .. id) })
    t.eq({ dir, id }, { moved("cd '" .. dir:gsub("'", "'\\''") .. "' && claude --resume " .. id .. '  ') })
    t.eq({ dir, id }, { moved('cd "' .. dir .. '" && claude --resume ' .. id) })
    t.eq({}, { moved('cd /no/such/dir && claude --resume ' .. id) }, 'only a directory that exists')
    t.eq({}, { moved('some other text') })
    t.eq({}, { moved('cd ' .. dir:gsub(' ', '\\ ') .. ' && claude --resume --dangerously-skip-permissions') },
      'only a conversation id')
  end,
  ['the last prompt typed is when a conversation was last used; without one, its last change'] = function(t)
    setup()
    local list = resume.list()
    t.eq(os.time({ year = 2026, month = 12, day = 29, hour = 12, isdst = false }) + resume.utc_offset(), list[1].used)
    t.eq(1000 - 2, list[2].used)
  end,
  ['a time reads as a date and how long ago it was'] = function(t)
    local now = os.time({ year = 2026, month = 12, day = 29, hour = 15 })
    t.eq(os.date('%Y-%m-%d %H:%M', now - 30) .. ' · now', resume.when(now - 30, now))
    t.eq(os.date('%Y-%m-%d %H:%M', now - 300) .. ' · 5m ago', resume.when(now - 300, now))
    t.eq(os.date('%Y-%m-%d %H:%M', now - 7200) .. ' · 2h ago', resume.when(now - 7200, now))
    t.eq(os.date('%Y-%m-%d %H:%M', now - 3 * 86400) .. ' · 3d ago', resume.when(now - 3 * 86400, now))
  end,
}
