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

return {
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
