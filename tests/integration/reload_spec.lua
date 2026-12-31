-- `:BL /reload` moves the session onto the code just loaded with Claude still running;
-- `:BL /reload!` restarts Claude on the same conversation, with the prompt as it was.
local api = vim.api
local h = dofile(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)) .. '/../claude.lua')

--- Reloads and waits for the session that takes the window's place.
local function reload(t, s, restart)
  local win = api.nvim_get_current_win()
  require('bureauless').reload(restart)
  local new
  t.ok(vim.wait(20000, function()
    new = require('bureauless').get(api.nvim_win_get_buf(win))
    return new and new ~= s and new.region ~= nil
  end, 100), 'no session after the reload')
  h.session = new
  return new
end

return {
  ['a reload keeps Claude running, with the conversation and the prompt typed so far'] = function(t)
    local s = h.start(t)
    h.fake.on('remember me', { { text = 'Remembered' } })
    h.feed('iremember me<CR><Esc>')
    t.ok(h.shows('Remembered', 20000), h.screen())
    vim.wait(1000)
    h.feed('ihalf typed<C-j>second line<Esc>')
    t.eq('half typed\nsecond line', h.wait_prompt('half typed\nsecond line'))
    local pid = vim.b[s.buf].bureauless_job_pid
    local new = reload(t, s)
    t.eq(pid, vim.b[new.buf].bureauless_job_pid, 'Claude was restarted')
    t.ok(h.shows('Remembered', 10000), 'the conversation is not shown again:' .. h.screen())
    t.eq('half typed\nsecond line', h.wait_prompt('half typed\nsecond line'), 'the prompt was lost')
    t.ok(vim.wait(3000, function() return new.shadow == 'half typed\nsecond line' end, 50), 'not in the buffer')
    -- and it still answers
    h.fake.on('after reload', { { text = 'Still here' } })
    new:goto_lkl(0)
    h.feed('dd')
    h.feed('dd')
    t.eq('', h.wait_prompt(''))
    h.feed('iafter reload<CR><Esc>')
    t.ok(h.shows('Still here', 20000), h.screen())
  end,
  ['a reload with ! restarts Claude on the same conversation, with the prompt typed so far'] = function(t)
    local s = h.start(t)
    h.fake.on('keep me', { { text = 'Kept' } })
    h.feed('ikeep me<CR><Esc>')
    t.ok(h.shows('Kept', 20000), h.screen())
    vim.wait(1000)
    h.feed('ihalf typed<Esc>')
    t.eq('half typed', h.wait_prompt('half typed'))
    local pid = vim.b[s.buf].bureauless_job_pid
    local new = reload(t, s, true)
    t.ok(vim.b[new.buf].bureauless_job_pid ~= pid, 'Claude was not restarted')
    t.ok(h.shows('Kept', 10000), 'not the same conversation:' .. h.screen())
    t.eq('half typed', h.wait_prompt('half typed'), 'the prompt was lost')
  end,
}
