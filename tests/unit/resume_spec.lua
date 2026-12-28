-- :BL /resume picks a saved conversation by position or title, as Claude's picker lists them.
local resume = require('bureauless.resume')

local ID = { 'aaaaaaaa-0000-4000-8000-000000000001', 'bbbbbbbb-0000-4000-8000-000000000002',
  'cccccccc-0000-4000-8000-000000000003', 'dddddddd-0000-4000-8000-000000000004',
  'eeeeeeee-0000-4000-8000-000000000005' }

local function user(content, meta) return { type = 'user', isMeta = meta, message = { content = content } } end

--- A config folder with conversations for the current folder, the first the newest. The last has
--- neither a prompt nor a message, so Claude's picker leaves it out.
local function setup()
  local root = vim.fn.tempname()
  local dir = vim.fs.joinpath(root, 'projects', (vim.fn.getcwd():gsub('[^%w]', '-')))
  vim.fn.mkdir(dir, 'p')
  local lines = {
    { user('first'), { type = 'ai-title', aiTitle = 'old guess' }, { type = 'ai-title', aiTitle = 'Fix the "parser"' } },
    { user('x'), { type = 'ai-title', aiTitle = 'ignored' }, { type = 'custom-title', customTitle = 'named one' } },
    { user('a caveat', true), user({ { type = 'text', text = '<command-name>/clear</command-name>\n  <command-args>' } }) },
    { { type = 'attachment', uuid = 'u1' }, { type = 'custom-title', customTitle = 'named, no prompt' } },
    { { type = 'custom-title', customTitle = 'empty' } },
  }
  for i, id in ipairs(ID) do
    local path = vim.fs.joinpath(dir, id .. '.jsonl')
    vim.fn.writefile(vim.tbl_map(vim.json.encode, lines[i]), path)
    vim.uv.fs_utime(path, 1000 - i, 1000 - i)
  end
  vim.fn.writefile({}, vim.fs.joinpath(dir, 'not-a-session.txt'))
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
  ['titles complete in list order, from the word being typed'] = function(t)
    setup()
    t.eq({ 'Fix the "parser"', 'named one', '/clear', 'named, no prompt' }, resume.complete('', 'BL /resume '))
    t.eq({ 'the "parser"' }, resume.complete('the', 'BL /r Fix the'))
    t.eq({}, resume.complete('x', 'BL /resume x'))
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
}
