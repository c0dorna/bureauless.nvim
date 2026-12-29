-- `:BL /reload` restarts the session on the same conversation, with the prompt as it was.
local api = vim.api
local h = dofile(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)) .. '/../claude.lua')

return {
  ['a reload keeps the conversation and the prompt typed so far'] = function(t)
    local s = h.start(t)
    h.fake.on('remember me', { { text = 'Remembered' } })
    h.feed('iremember me<CR><Esc>')
    t.ok(h.shows('Remembered', 20000), h.screen())
    vim.wait(1000)
    h.feed('ihalf typed<C-j>second line<Esc>')
    t.eq('half typed\nsecond line', h.wait_prompt('half typed\nsecond line'))
    local win = api.nvim_get_current_win()
    require('bureauless').reload()
    local new
    t.ok(vim.wait(20000, function()
      new = require('bureauless').get(api.nvim_win_get_buf(win))
      return new and new ~= s and new.region ~= nil
    end, 100), 'no session after the reload')
    h.session = new
    t.ok(h.shows('Remembered', 10000), 'not the same conversation:' .. h.screen())
    t.eq('half typed\nsecond line', h.wait_prompt('half typed\nsecond line'), 'the prompt was lost')
    t.ok(vim.wait(3000, function() return new.shadow == 'half typed\nsecond line' end, 50), 'not in the buffer')
  end,
}
