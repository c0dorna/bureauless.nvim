-- Conversations started in another directory, picked in `/resume`.
local api = vim.api
local h = dofile(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)) .. '/../claude.lua')
local fake, feed = h.fake, h.feed

return {
  ['a conversation from another directory resumes in the same window, in its directory'] = function(t)
    local home = vim.fn.getcwd()
    -- a clipboard of its own: Claude copies the command it prints, which must stay off the real one
    local copies = {}
    local function copy(lines) copies[#copies + 1] = table.concat(lines, '\n') end
    vim.g.clipboard = { name = 'test', copy = { ['+'] = copy, ['*'] = copy },
      paste = { ['+'] = function() return {} end, ['*'] = function() return {} end } }
    local root = vim.fn.tempname()
    local alpha, beta = root .. '/alpha', root .. '/beta'
    vim.fn.mkdir(alpha, 'p')
    vim.fn.mkdir(beta, 'p')
    alpha, beta = vim.uv.fs_realpath(alpha), vim.uv.fs_realpath(beta)
    vim.fn.chdir(alpha)
    local ok, err = pcall(function()
      local first = h.start(t)
      t.eq(alpha, first.cwd)
      fake.on('hello from alpha', { { text = 'Hi, alpha here' } })
      feed('ihello from alpha<CR><Esc>')
      t.ok(h.shows('Hi, alpha here', 20000), h.screen())
      vim.wait(1000) -- the conversation is on disk
      first:close()
      local env = h.env
      local path = env.CLAUDE_CONFIG_DIR .. '/.claude.json'
      local cfg = vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
      cfg.projects[beta] = { hasTrustDialogAccepted = true }
      vim.fn.writefile({ vim.json.encode(cfg) }, path)
      vim.fn.chdir(beta)
      local s = require('bureauless').open({ '--resume' })
      h.session = s
      local win = api.nvim_get_current_win()
      t.ok(h.shows('Resume session', 20000), h.screen())
      t.eq(beta, s.cwd)
      t.eq('Bureauless @ ' .. vim.fn.fnamemodify(beta, ':~'), require('bureauless.session').status(s).right)
      vim.wait(1000)
      s:send('\1', true) -- ctrl+a: every project
      t.ok(h.shows('hello from alpha'), h.screen())
      vim.wait(500)
      s:send('\r', true)
      local new
      t.ok(vim.wait(20000, function()
        new = require('bureauless').get(api.nvim_win_get_buf(win))
        return new and new ~= s and new.region ~= nil
      end, 100), 'no session took the window')
      h.session = new
      t.eq(alpha, new.cwd)
      t.ok(h.shows('Hi, alpha here', 10000), 'not the same conversation:' .. h.screen())
      t.eq({}, copies, 'the command to run was copied anyway')
      t.eq('Bureauless @ ' .. vim.fn.fnamemodify(alpha, ':~'), require('bureauless.session').status(new).right)
      t.eq(beta, vim.fn.getcwd(), "Neovim's own directory stays")
      local line = api.nvim_eval_statusline(vim.wo[win].statusline, { winid = win }).str
      t.ok(line:find('Bureauless @ ' .. vim.fn.fnamemodify(alpha, ':~'), 1, true), line)
    end)
    vim.fn.chdir(home)
    if not ok then error(err, 0) end
  end,
  ["Claude's own /resume in a running session takes one from another directory too"] = function(t)
    local home = vim.fn.getcwd()
    local root = vim.fn.tempname()
    local alpha, beta = root .. '/alpha', root .. '/beta'
    vim.fn.mkdir(alpha, 'p')
    vim.fn.mkdir(beta, 'p')
    alpha, beta = vim.uv.fs_realpath(alpha), vim.uv.fs_realpath(beta)
    local copy = function() end
    vim.g.clipboard = { name = 'test', copy = { ['+'] = copy, ['*'] = copy },
      paste = { ['+'] = function() return {} end, ['*'] = function() return {} end } }
    vim.fn.chdir(alpha)
    local ok, err = pcall(function()
      local first = h.start(t)
      fake.on('note from alpha', { { text = 'Alpha noted' } })
      feed('inote from alpha<CR><Esc>')
      t.ok(h.shows('Alpha noted', 20000), h.screen())
      vim.wait(1000)
      first:close()
      local path = h.env.CLAUDE_CONFIG_DIR .. '/.claude.json'
      local cfg = vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
      cfg.projects[beta] = { hasTrustDialogAccepted = true }
      vim.fn.writefile({ vim.json.encode(cfg) }, path)
      vim.fn.chdir(beta)
      local s = require('bureauless').open()
      h.session = s
      local win = api.nvim_get_current_win()
      t.ok(vim.wait(20000, function() return s.region ~= nil end, 100), 'no prompt box')
      vim.wait(500)
      h.command('resume')
      t.ok(h.shows('Resume session', 10000), h.screen())
      vim.wait(1000)
      s:send('\1', true)
      t.ok(h.shows('note from alpha'), h.screen())
      vim.wait(500)
      s:send('\r', true)
      local new
      t.ok(vim.wait(20000, function()
        new = require('bureauless').get(api.nvim_win_get_buf(win))
        return new and new ~= s and new.region ~= nil
      end, 100), 'the session did not follow it: ' .. vim.inspect({ destroyed = s.destroyed, moving = s.moving })
        .. h.screen())
      h.session = new
      t.eq(alpha, new.cwd)
      t.ok(h.shows('Alpha noted', 10000), h.screen())
      t.ok(s.destroyed, 'the old Claude still runs')
    end)
    vim.fn.chdir(home)
    if not ok then error(err, 0) end
  end,
  ['in the /resume picker one <CR> after a search resumes the conversation found'] = function(t)
    for _, left in pairs(require('bureauless.session').by_buf) do left:close() end -- from the tests before
    vim.cmd('silent! only')
    local first = h.start(t, { '--name', 'pear-talk' })
    fake.on('about pears', { { text = 'Pears noted' } })
    feed('iabout pears<CR><Esc>')
    t.ok(h.shows('Pears noted', 20000), h.screen())
    vim.wait(1000)
    first:close()
    local s = require('bureauless').open({ '--resume' })
    h.session = s
    t.ok(h.shows('Resume session', 20000), h.screen())
    vim.wait(1500)
    s:set_dialog_insert(true)
    for _, key in ipairs({ 'i', 'p', 'e', 'a', 'r' }) do s:dialog_send(key); vim.wait(150) end
    t.ok(h.shows('pear-talk'), h.screen())
    s:dialog_send('\r', true)
    t.ok(h.shows('Pears noted', 10000), 'one <CR> did not resume it:' .. h.screen())
  end,
}
