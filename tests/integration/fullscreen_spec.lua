-- `fullscreen = true`: Claude's fullscreen renderer, and still the whole conversation in the buffer.
local api = vim.api
local h = dofile(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)) .. '/../claude.lua')

--- How many times each line matching `pat` is in the buffer, by its capture.
local function counts(pat)
  local c = {}
  for _, l in ipairs(api.nvim_buf_get_lines(h.session.buf, 0, -1, false)) do
    local k = l:match(pat)
    if k then c[k] = (c[k] or 0) + 1 end
  end
  return c
end

local function once(t, pat, keys, what)
  local c = counts(pat)
  for _, k in ipairs(keys) do t.eq(1, c[k], what .. ': ' .. k) end
end

--- Reloads, restarting Claude on the same conversation, and waits for the new session.
local function restart(t, s)
  local win = api.nvim_get_current_win()
  require('bureauless').reload(true)
  local new
  t.ok(vim.wait(20000, function()
    new = require('bureauless').get(api.nvim_win_get_buf(win))
    return new and new ~= s and new.region ~= nil
  end, 100), 'no session after the reload')
  h.session = new
  return new
end

return {
  ['a conversation resumed in fullscreen comes back whole, filled in while Claude is idle'] = function(t)
    vim.cmd('silent! only')
    -- a screen only a little taller than the window: most of the conversation is off it
    local s = h.start(t, nil, nil, { fullscreen = true, fullscreen_rows = 5 })
    t.ok(vim.wait(5000, function() return s.vt.altscreen end, 50), 'not fullscreen')
    local lines, keys = {}, {}
    for i = 1, 150 do lines[i], keys[i] = ('resumed row %d of an answer'):format(i), ('resumed row %d '):format(i) end
    h.fake.on('resume me', { { chunks = 30, pause = 20, text = table.concat(lines, '\n') } })
    h.feed('iresume me<CR><Esc>')
    t.ok(h.shows('resumed row 150 of', 30000), 'no answer:' .. h.screen())
    vim.wait(1500)
    local new = restart(t, s)
    t.ok(vim.wait(30000, function() return counts('(resumed row %d+ )of')['resumed row 1 '] == 1 end, 100),
      'the start of the conversation did not come back')
    vim.wait(1000)
    once(t, '(resumed row %d+ )of an answer', keys, 'resumed')
    once(t, '^❯ (resume me)', { 'resume me' }, 'resumed')
    -- typed while it fills in: it gives way, and goes on after
    new = restart(t, new)
    t.ok(vim.wait(10000, function() return new.rewind and new.rewind.waiting end, 20), 'no walk after the restart')
    h.feed('ityped meanwhile<Esc>', 0)
    t.eq('typed meanwhile', h.wait_prompt('typed meanwhile'), 'what was typed')
    t.ok(vim.wait(30000, function() return new.rewind == nil end, 100), 'it did not go on')
    vim.wait(1000)
    once(t, '(resumed row %d+ )of an answer', keys, 'typed meanwhile')
    new:goto_lkl(0)
    h.feed('dd')
    t.eq('', h.wait_prompt(''))
    -- back at the end, and still answering
    h.fake.on('after it', { { text = 'Answered after' } })
    h.feed('iafter it<CR><Esc>')
    t.ok(h.shows('Answered after', 20000), h.screen())
    once(t, '(resumed row %d+ )of an answer', keys, 'after a new answer')
    t.ok(new.rewind == nil, 'still walking')
  end,
  ['fullscreen keeps every line once, through answers longer than its screen, a resize and a dialog'] = function(t)
    vim.cmd('silent! only')
    local s = h.start(t, nil, nil, { fullscreen = true })
    t.ok(vim.wait(5000, function() return s.vt.altscreen end, 50), 'not fullscreen')
    t.eq(1000, s.extra_rows, 'the default rows beyond the window')
    local lines, keys = {}, {}
    for i = 1, 1200 do lines[i], keys[i] = ('line %d of a long answer'):format(i), ('line %d '):format(i) end
    h.fake.on('long answer', { { chunks = 40, pause = 20, text = table.concat(lines, '\n') } })
    h.feed('ilong answer<CR><Esc>')
    t.ok(h.shows('line 1200 of', 60000), 'no answer:' .. h.screen())
    vim.wait(1500)
    t.ok(s.hist_n > 0, 'nothing went to the history')
    once(t, '(line %d+ )of a long answer', keys, 'answered')
    once(t, '^❯ (long answer)', { 'long answer' }, 'answered')
    -- the conversation window follows the end
    t.ok(vim.fn.getwininfo(s.log_win)[1].botline >= s.box_top - 1, 'the conversation window left the end')
    vim.cmd('belowright 8split | enew')
    local other = api.nvim_get_current_win()
    api.nvim_set_current_win(s.box_win)
    s:resize() -- WinResized comes from the main loop, which the tests never reach
    vim.wait(2000)
    once(t, '(line %d+ )of a long answer', keys, 'shorter')
    api.nvim_win_close(other, true)
    s:resize()
    vim.wait(2000)
    once(t, '(line %d+ )of a long answer', keys, 'taller')
    h.fake.on('notes file', { { tool = 'Bash', input = { command = 'touch ' .. vim.fn.tempname(), description = 'Create it' } } })
    h.feed('inotes file<CR><Esc>')
    t.ok(vim.wait(20000, function() return s.where and s.where ~= 'prompt' end, 50), 'no dialog')
    h.feed('i<CR><Esc>', 3000)
    once(t, '(line %d+ )of a long answer', keys, 'after the dialog')
    once(t, '^❯ (notes file)', { 'notes file' }, 'after the dialog')
  end,
}
