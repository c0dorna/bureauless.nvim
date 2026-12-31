-- Drives a real `claude` through the plugin. Needs Claude Code installed, but no login:
-- it talks to a stand-in for the API that gives the answers written here.
local api = vim.api
local h = dofile(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)) .. '/../claude.lua')
local fake, termcodes, feed, claude_prompt, wait_prompt = h.fake, h.termcodes, h.feed, h.claude_prompt, h.wait_prompt
local session

--- The same while the cursor is in a search line below the box.
local function wait_prompt_text(expected)
  local got
  vim.wait(5000, function()
    for r = 0, session.vt.rows - 1 do -- the box is the lowest row with the marker
      local text = session.vt:row(r).text
      if text:find('^❯') then got = vim.trim(vim.fn.strcharpart(text, 2)) end
    end
    return got == expected
  end, 50)
  return got
end

local function setup(t)
  if session then return end
  session = h.start(t, { '--name', 'a title' })
end

return {
  ['1 prompt box is found and placeholder reads as empty'] = function(t)
    setup(t)
    t.eq('', session.shadow)
    t.eq('', wait_prompt(''))
  end,
  ['2 typing in insert mode reaches Claude'] = function(t)
    setup(t)
    feed('ihello world<Esc>')
    t.eq('hello world', wait_prompt('hello world'))
  end,
  ['3 normal-mode motion then insert edits at the cursor'] = function(t)
    setup(t)
    feed('0wibig <Esc>')
    t.eq('hello big world', wait_prompt('hello big world'))
  end,
  ['4 A from outside the prompt box goes to the last known line end'] = function(t)
    setup(t)
    feed('\\g')
    t.ok(not session:cursor_in_region(), 'cursor should be outside the prompt box')
    t.eq(false, vim.bo.modifiable)
    feed('A!<Esc>')
    t.eq('hello big world!', wait_prompt('hello big world!'))
  end,
  ['5 multi-line edits with o and dd'] = function(t)
    setup(t)
    feed('osecond line<Esc>')
    t.eq('hello big world!\nsecond line', wait_prompt('hello big world!\nsecond line'))
    feed('kdd')
    t.eq('second line', wait_prompt('second line'))
  end,
  ['6 paste from a register at the cursor'] = function(t)
    setup(t)
    vim.fn.setreg('a', 'PASTED ')
    feed('0"aP')
    t.eq('PASTED second line', wait_prompt('PASTED second line'))
  end,
  ['7 clearing the prompt'] = function(t)
    setup(t)
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7a backspace at the start of the prompt stays in it'] = function(t)
    setup(t)
    feed('ia<BS><BS><BS>b<Esc>')
    t.eq('b', wait_prompt('b'))
    t.ok(session:cursor_in_region() ~= nil, 'cursor left the prompt box')
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7b a dialog search field takes typing, and the prompt comes back after'] = function(t)
    setup(t)
    feed('i/resume<CR><Esc>')
    t.ok(vim.wait(8000, function() return session.dialog end, 50), 'the /resume list never became a dialog')
    local function screen_has(s)
      for r = 0, session.vt.rows - 1 do
        if session.vt:row(r).text:find(s, 1, true) then return r end
      end
    end
    feed('izq<Esc>')
    vim.wait(500)
    t.ok(not screen_has('zq'), 'letters reached the search before a type key')
    feed('iizq<Esc>') -- the second i asks for the search
    t.ok(vim.wait(3000, function() return screen_has('zq') end, 50), 'typing did not reach the dialog search')
    t.eq(false, session.dialog_insert)
    -- Claude's Esc: clear the search, leave the search field, close the list
    for _ = 1, 4 do
      if session.region then break end
      feed('<C-c>')
      vim.wait(800, function() return session.region ~= nil end, 50)
    end
    t.ok(session.region ~= nil, 'the prompt box did not come back')
    t.eq('', wait_prompt(''))
    t.ok(vim.wait(2000, function() return session.shadow == '' end, 50), 'stale prompt: ' .. session.shadow)
  end,
  ['7c leaving insert right after submitting keeps the session in front'] = function(t)
    setup(t)
    -- The submit empties Claude's prompt before the buffer shows it; the cursor
    -- step of <Esc> must not reach Claude as Left, which on an empty prompt opens
    -- the agents view and sends the session to the background.
    feed('i/clear<CR><Esc>')
    vim.wait(2000)
    for r = 0, session.vt.rows - 1 do
      t.ok(not session.vt:row(r).text:find('moved to the background', 1, true), 'session went to the background')
    end
    t.ok(vim.wait(3000, function() return session.region ~= nil end, 50), 'the prompt box did not come back')
    t.eq('', wait_prompt(''))
  end,
  ['7d fast typing with mode switches loses and moves nothing'] = function(t)
    setup(t)
    local expect = {}
    local pauses = { 0, 20, 200, 270, 300, 0, 60 }
    for i = 1, 35 do
      local w = 'w' .. i .. ('abcdefgh'):sub(1, i % 8)
      feed((i == 1 and 'i' or 'A ') .. w .. '<Esc>', pauses[i % 7 + 1])
      expect[#expect + 1] = w
      if i % 6 == 0 then
        local k = i % 4 + 2
        feed('0' .. (k - 1) .. 'WiMID' .. i .. ' <Esc>', pauses[i % 5 + 1])
        table.insert(expect, k, 'MID' .. i)
      end
    end
    local want = table.concat(expect, ' ')
    t.eq(want, table.concat(session:region_lines(), '\n'))
    t.eq(want, wait_prompt(want))
    vim.wait(2000) -- the later comparison with the screen must not disturb it either
    t.eq(want, table.concat(session:region_lines(), '\n'))
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7e delete at the end and edits across the border keep the box out of the prompt'] = function(t)
    setup(t)
    feed('iab<Del><Del><Esc>')
    t.eq('ab', wait_prompt('ab'))
    feed('J')
    t.eq('ab', table.concat(session:region_lines(), '\n'))
    local before = api.nvim_buf_get_lines(session.buf, 0, -1, false)
    feed('dgg')
    t.eq(before, api.nvim_buf_get_lines(session.buf, 0, -1, false))
    t.eq('ab', wait_prompt('ab'))
  end,
  ['7f newline keys break the line instead of submitting'] = function(t)
    setup(t)
    feed('A<C-j>cd<M-CR>ef<Esc>')
    t.eq('ab\ncd\nef', wait_prompt('ab\ncd\nef'))
    feed('dd') -- on the last line: the cursor stays in the prompt, one line up
    t.eq('ab\ncd', wait_prompt('ab\ncd'))
    feed('dd')
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7f2 alt+delete deletes to the end of the line'] = function(t)
    setup(t)
    feed('ione two<C-j>three<Esc>')
    feed('k0wi<M-Del><Esc>')
    t.eq('one \nthree', table.concat(session:region_lines(), '\n'))
    t.ok(vim.wait(3000, function() return claude_prompt():gsub(' \n', '\n') == 'one\nthree' end, 50), claude_prompt())
    feed('dd')
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7f3 the buffer is named after the session'] = function(t)
    setup(t)
    local function name() return vim.fs.basename(api.nvim_buf_get_name(session.buf)) end
    t.eq('Bureauless | a title', name())
    feed('i/rename b title<CR><Esc>')
    t.ok(vim.wait(5000, function() return name() == 'Bureauless | b title' end, 50), name())
    for _, b in ipairs(api.nvim_list_bufs()) do
      t.ok(not api.nvim_buf_get_name(b):find('a title', 1, true), 'a buffer with the old name is left')
    end
    t.eq('', wait_prompt(''))
    vim.wait(1500) -- Claude repaints once it is idle
  end,
  ['7g edit keys outside the prompt only show a hint'] = function(t)
    setup(t)
    local before = api.nvim_buf_get_lines(session.buf, 0, -1, false)
    for _, keys in ipairs({ 'x', 'dd', 'ciw', 'p', 'vd<Esc>', 'K' }) do
      api.nvim_win_set_cursor(0, { 1, 0 })
      api.nvim_exec_autocmds('CursorMoved', { buffer = session.buf })
      vim.v.errmsg = ''
      feed(keys, 20)
      t.eq('', vim.v.errmsg, keys)
      t.eq('n', api.nvim_get_mode().mode, keys)
    end
    t.eq(before, api.nvim_buf_get_lines(session.buf, 0, -1, false))
  end,
  ['7h the window cannot scroll past the end'] = function(t)
    setup(t)
    vim.cmd.split()
    api.nvim_win_set_height(0, 5)
    vim.wait(800)
    local n = api.nvim_buf_line_count(session.buf)
    vim.fn.winrestview({ topline = n, lnum = n })
    session:pin(api.nvim_get_current_win())
    t.ok(vim.fn.winsaveview().topline < n, 'window still shows blank space after the end')
    vim.cmd.close()
    vim.wait(800)
  end,
  ['7i a dialog search field takes blanks and cursor steps from mappings'] = function(t)
    setup(t)
    feed('i/resume<CR><Esc>')
    t.ok(vim.wait(8000, function() return session.dialog end, 50), 'the /resume list never became a dialog')
    vim.wait(500)
    local function search()
      for r = 0, session.vt.rows - 1 do
        local text = session.vt:row(r).text:match('⌕ (.*)')
        if text then return text end
      end
    end
    vim.keymap.set('i', '(', '()<C-g>U<Left>', { buffer = session.buf })
    feed('iazq <Esc>')
    feed('ia(in<Esc>')
    vim.keymap.del('i', '(', { buffer = session.buf })
    t.ok(vim.wait(3000, function() return search() == 'zq (in)' end, 50), 'search shows ' .. tostring(search()))
    for _ = 1, 4 do
      if session.region then break end
      feed('<C-c>')
      vim.wait(800, function() return session.region ~= nil end, 50)
    end
    t.eq('', wait_prompt(''))
  end,
  ['7j pairs inserted by a mapping keep the cursor between them'] = function(t)
    setup(t)
    vim.keymap.set('i', '(', '()<C-g>U<Left>', { buffer = session.buf })
    local want = {}
    for i, pause in ipairs({ 0, 60, 270, 400, 1700 }) do
      -- `feed` ends insert mode, so each step re-enters it where it was: between the pair
      feed((i == 1 and 'i' or 'A ') .. '(<Esc>', pause)
      feed('aa(b' .. i .. '<Esc>', pause) -- 1700: the screen was compared since
      want[i] = '(a(b' .. i .. '))'
    end
    vim.keymap.del('i', '(', { buffer = session.buf })
    want = table.concat(want, ' ')
    t.eq(want, table.concat(session:region_lines(), '\n'))
    t.eq(want, wait_prompt(want))
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7k enter submits even when Claude is too busy to read the text first'] = function(t)
    setup(t)
    local pid = vim.fn.jobpid(session.chan)
    vim.uv.kill(pid, 'sigstop')
    feed('i/clear' .. (' some longer words'):rep(7) .. '<CR><Esc>', 300)
    vim.uv.kill(pid, 'sigcont')
    t.eq('', wait_prompt(''))
    vim.wait(500)
    t.eq('', wait_prompt(''))
  end,
  ['7l undo and stash go through Claude and come back to the buffer'] = function(t)
    setup(t)
    local function both(text)
      t.eq(text, wait_prompt(text))
      t.ok(vim.wait(3000, function() return table.concat(session:region_lines(), '\n') == text end, 50),
        table.concat(session:region_lines(), '\n'))
    end
    feed('ione two<Esc>', 1200) -- Claude undoes what was typed without a pause at once
    feed('A three<Esc>', 1200)
    feed('A<C-_><Esc>')
    both('one two')
    feed('A<C-s><Esc>')
    both('')
    feed('i<C-s><Esc>')
    both('one two')
    feed('cc<Esc>')
    both('')
  end,
  ['7l2 u and <C-r> undo and redo the prompt, one step per insert or normal command'] = function(t)
    setup(t)
    feed('ione two<Esc>')
    feed('A three<Esc>')
    feed('0cwONE<Esc>')
    t.eq('ONE two three', wait_prompt('ONE two three'))
    feed('u')
    t.eq('one two three', wait_prompt('one two three'))
    t.eq('one two three', session:region_lines()[1])
    feed('2u')
    t.eq('', wait_prompt(''))
    feed('<C-r>')
    t.eq('one two', wait_prompt('one two'))
    feed('2<C-r>')
    t.eq('ONE two three', wait_prompt('ONE two three'))
    feed('<C-r>') -- nothing left to redo
    t.eq('ONE two three', wait_prompt('ONE two three'))
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
    -- each line keeps the prefix Claude draws before it (the marker, the indent), also right
    -- after an undo rewrote the lines, before Claude redraws
    local ns = api.nvim_get_namespaces()['bureauless.prefix']
    local function prefixes()
      local r, out = session.region, {}
      for i = 1, r.count do
        local marks = api.nvim_buf_get_extmarks(session.buf, ns, { r.start + i - 1, 0 }, { r.start + i - 1, -1 },
          { details = true })
        local vt = {}
        for _, m in ipairs(marks) do
          if m[4].virt_text_pos == 'inline' then vt[#vt + 1] = m[4].virt_text[1][1] end
        end
        out[i] = table.concat(vt, '|')
      end
      return out
    end
    feed('ione<C-j>two<C-j>three<Esc>')
    t.eq('one\ntwo\nthree', wait_prompt('one\ntwo\nthree'))
    vim.wait(500)
    local before = prefixes()
    feed('kdd')
    t.eq('one\nthree', wait_prompt('one\nthree'))
    feed('u', 0)
    t.eq(before, prefixes(), 'right after u')
    t.eq('one\ntwo\nthree', wait_prompt('one\ntwo\nthree'))
    feed('ggdddd')
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7l3 gg and G stay in the prompt box, \\g and \\G go to the ends of the conversation'] = function(t)
    setup(t)
    feed('i  one<C-j>two<C-j>three<Esc>')
    t.eq('  one\ntwo\nthree', wait_prompt('  one\ntwo\nthree'))
    local r = session.region
    feed('gg')
    t.eq({ r.start + 1, 2 }, api.nvim_win_get_cursor(0), 'gg: first prompt line, first non-blank')
    feed('G')
    t.eq(r.start + r.count, api.nvim_win_get_cursor(0)[1], 'G: last prompt line')
    feed('2gg')
    t.eq(r.start + 2, api.nvim_win_get_cursor(0)[1], 'a count is a line of the prompt')
    feed('\\g')
    t.eq(1, api.nvim_win_get_cursor(0)[1])
    feed('\\G') -- the last line of the conversation, above the prompt box when split
    t.eq(session.log_win and session.box_top or api.nvim_buf_line_count(session.buf), api.nvim_win_get_cursor(0)[1])
    feed('i<Esc>') -- back to the prompt box
    feed('G')
    feed('cc<Esc>')
    feed('kdd')
    feed('kdd')
    t.eq('', wait_prompt(''))
  end,
  ['7l4 the conversation and the prompt box are two windows on the buffer'] = function(t)
    setup(t)
    local box, log = session.box_win, session.log_win
    t.ok(box and log, 'not split')
    t.eq(box, api.nvim_get_current_win())
    local top = session.box_top
    t.eq(session.region.start - 1, top, 'the box starts at the prompt box border')
    t.eq(top + 1, vim.fn.getwininfo(box)[1].topline)
    t.ok(vim.fn.getwininfo(log)[1].botline <= top, 'the log shows none of the box')
    -- rows past a short conversation stay blank, as in a terminal, not Neovim's `~`
    for _, w in ipairs({ box, log }) do t.ok(vim.wo[w].fillchars:find('eob: ') ~= nil, vim.wo[w].fillchars) end
    feed('<C-w>k')
    t.eq(log, api.nvim_get_current_win())
    feed('<C-w>j')
    t.eq(box, api.nvim_get_current_win())
    api.nvim_win_set_cursor(box, { session.region.start + 1, 0 })
    feed('2k') -- past the border: on in the log
    t.eq(log, api.nvim_get_current_win())
    t.eq(top, api.nvim_win_get_cursor(log)[1]) -- the line above the border
    t.eq(top + 1, vim.fn.getwininfo(box)[1].topline, 'the box did not move')
    feed('3j')
    t.eq(box, api.nvim_get_current_win())
    vim.cmd('botright new')
    local other = api.nvim_get_current_win()
    api.nvim_set_current_win(log) -- from another window: the box
    vim.wait(500, function() return api.nvim_get_current_win() == box end, 10)
    t.eq(box, api.nvim_get_current_win())
    api.nvim_win_close(other, true)
    t.ok(session.box_win == box and session.log_win == log, 'closing another window left the pair')
    local many = {}
    for i = 1, 80 do many[i] = 'answer line ' .. i end
    fake.on('long one', { { text = table.concat(many, '\n') } })
    feed('ilong one<CR><Esc>')
    t.ok(vim.wait(10000, function() return h.screen():find('answer line 80', 1, true) ~= nil end, 50), 'no long answer')
    feed('\\g') -- the log scrolled to the top, then a prompt sent: it shows the answer
    t.ok(vim.fn.getwininfo(log)[1].botline < session.box_top - 1, 'the log did not scroll up')
    fake.on('follow me', { { text = 'followed' } })
    feed('ifollow me<CR><Esc>')
    t.ok(vim.wait(10000, function()
      return session.box_top and vim.fn.getwininfo(log)[1].botline >= session.box_top - 1
        and h.screen():find('followed', 1, true) ~= nil
    end, 50), 'the log stayed scrolled up')
  end,
  ['7l4b a tall prompt sent: the log follows the answer to its end'] = function(t)
    setup(t)
    local log = session.log_win
    local many = {}
    for i = 1, 60 do many[i] = 'filler line ' .. i end
    fake.on('fill it', { { text = table.concat(many, '\n') } })
    feed('ifill it<CR><Esc>')
    t.ok(vim.wait(10000, function() return h.screen():find('filler line 60', 1, true) ~= nil end, 50), 'no filler')
    local answer = {}
    for i = 1, 40 do answer[i] = 'tall answer ' .. i end
    fake.on('TALLPROMPT', { { text = table.concat(answer, '\n'), chunks = 20, pause = 150 } })
    feed('iTALLPROMPT<Esc>', 100)
    for i = 1, 30 do feed('A<C-j>prompt row ' .. i .. '<Esc>', 20) end
    vim.wait(1000)
    t.ok(api.nvim_win_get_height(session.box_win) > 10, 'the box did not grow')
    feed('A<CR><Esc>', 300)
    -- whatever moves the view meanwhile (not the user: they did not scroll), it ends at the answer
    api.nvim_win_call(log, function() vim.fn.winrestview({ topline = 1, lnum = 1 }) end)
    session.log_seen = 1
    t.ok(vim.wait(10000, function() return h.screen():find('tall answer 40', 1, true) ~= nil end, 50), 'no answer')
    vim.wait(800)
    local bot, top = vim.fn.getwininfo(log)[1].botline, session.box_top
    local last = api.nvim_buf_get_lines(session.buf, top - 1, top, false)[1]
    t.ok(bot >= top - 1, ('the log stopped short of the end: shows to %d, box at %d'):format(bot, top))
    t.ok(vim.iter(api.nvim_buf_get_lines(session.buf, bot - 6, bot, false)):any(function(l)
      return l:find('tall answer', 1, true) ~= nil
    end), 'the log does not show the answer: ' .. tostring(last))
    -- the user scrolling it up stops that until the next prompt
    fake.on('MOREPLEASE', { { text = table.concat(answer, '\n'), chunks = 10, pause = 300 } })
    feed('iMOREPLEASE<CR><Esc>', 600)
    api.nvim_win_call(log, function() vim.fn.winrestview({ topline = 1, lnum = 1 }) end)
    api.nvim_exec_autocmds('WinScrolled', {})
    vim.wait(4000)
    t.eq(1, vim.fn.getwininfo(log)[1].topline, 'the log was pulled down while the user read above')
  end,
  ['7l4c a tall prompt sent and cancelled comes back with no blank rows under it'] = function(t)
    setup(t)
    fake.on('mark the end', { { text = 'marked row A\nmarked row B' } })
    feed('imark the end<CR><Esc>')
    t.ok(h.shows('marked row B', 10000), 'no answer')
    vim.wait(1500)
    fake.on('CANCELTALL', { { text = 'too late', pause = 5000 } })
    feed('iCANCELTALL<Esc>', 100)
    for i = 1, 30 do feed('A<C-j>prompt row ' .. i .. '<Esc>', 20) end
    vim.wait(1000)
    feed('A<CR>', 500)
    feed('<C-c><Esc>', 0)
    -- drawn all along, as on a screen: a window's view follows its cursor only when drawn
    t.ok(vim.wait(5000, function()
      vim.cmd('redraw')
      return (session:region_lines()[31] or ''):find('prompt row 30', 1, true) ~= nil
    end, 20), 'the prompt did not come back')
    vim.wait(1000, function() vim.cmd('redraw') end, 20)
    local box = session.box_win
    local function filled()
      local info = vim.fn.getwininfo(box)[1]
      return api.nvim_win_text_height(box, { start_row = info.topline - 1 }).all >= info.height, info
    end
    t.ok(filled(), 'blank rows under the prompt')
    -- the conversation as before: the rows the prompt pushed off come back once, without it
    vim.wait(1000)
    local seen, echo = 0, false
    for _, l in ipairs(api.nvim_buf_get_lines(session.buf, 0, session.box_top, false)) do
      if l:find('marked row B', 1, true) then seen = seen + 1 end
      echo = echo or l:find('^❯ CANCELTALL') ~= nil
    end
    t.eq(1, seen, 'the rows above the prompt, after it was cancelled')
    t.ok(not echo, 'the cancelled prompt stays in the conversation')
    -- as Neovim leaves it when the box was short while its cursor went to the end, then grew:
    -- scrolled past the end, which the next scroll check pulls back
    api.nvim_win_call(box, function() vim.fn.winrestview({ topline = api.nvim_buf_line_count(session.buf) - 2 }) end)
    api.nvim_exec_autocmds('WinScrolled', {})
    local ok, info = filled()
    t.ok(ok, ('the box shows from line %d of %d in %d rows'):format(info.topline, api.nvim_buf_line_count(session.buf), info.height))
    for _ = 1, 3 do feed('ggd9j', 100) end
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7l5 crossing between the two is a window change, selections stay, splits go around both'] = function(t)
    setup(t)
    local box, log = session.box_win, session.log_win
    local entered = {}
    local id = api.nvim_create_autocmd('WinEnter', { callback = function() entered[#entered + 1] = api.nvim_get_current_win() end })
    api.nvim_set_current_win(box)
    api.nvim_win_set_cursor(box, { session.region.start + 1, 0 })
    entered = {}
    feed('2k')
    t.eq(log, api.nvim_get_current_win())
    t.eq({ log }, entered, 'WinEnter on crossing')
    t.eq(1, vim.w[log].airline_disabled)
    feed('3j')
    t.eq(box, api.nvim_get_current_win())
    api.nvim_del_autocmd(id)
    -- the focused one is framed: the box on its border rows, the log on its first and last
    -- rows, both on their first and last columns
    local panes = require('bureauless.panes')
    local function whole(win, top, last) -- rows painted edge to edge
      local out = {}
      for _, m in ipairs(panes.frame(session, win, top, last)) do
        if m.whole and out[#out] ~= m[1] then out[#out + 1] = m[1] end
      end
      return out
    end
    local n = api.nvim_buf_line_count(session.buf)
    local rows = whole(box, session.box_top, n - 1)
    t.eq(2, #rows, 'the box: its two borders')
    t.eq(session.box_top, rows[1])
    local below = 0
    for _, m in ipairs(panes.frame(session, box, session.box_top, n - 1)) do
      if m[1] > rows[2] then below = below + 1 end
    end
    t.eq(0, below, 'the frame goes on under the bottom border')
    local last = math.min(9, session.box_top - 1)
    t.eq({ 0, last }, whole(log, 0, last), 'the log: its first and last rows')
    local edges = 0
    for _, m in ipairs(panes.frame(session, log, 0, last)) do
      if m.win_col == 0 or m.col == 0 or (m.win_col or -1) > 0 and #m.text == 1 or m.col and m.col > 0 then edges = edges + 1 end
    end
    t.ok(edges >= 2 * (last + 1), 'the log: both columns on every row')
    -- Visual mode: G in the log, k out of the box stop at the edge
    feed('<C-w>k\\gvG')
    t.eq(log, api.nvim_get_current_win())
    t.eq(math.max(session.box_top, 1), api.nvim_win_get_cursor(log)[1])
    feed('j')
    t.eq(log, api.nvim_get_current_win(), 'j in Visual mode left the log')
    feed('<Esc>')
    feed('<C-w>j')
    api.nvim_win_set_cursor(box, { session.region.start + 1, 0 })
    feed('v3k')
    t.eq(box, api.nvim_get_current_win(), 'k in Visual mode left the box')
    feed('<Esc>')
    -- page keys scroll the window they are typed in, and leave the cursor there
    feed('\\g')
    for _, k in ipairs({ '<PageDown>', '<PageDown>', '<PageDown>', '<C-d>', '<C-f>', '5<PageDown>' }) do
      feed(k)
      t.eq(log, api.nvim_get_current_win(), k .. ' in the log went to the box')
      t.ok(api.nvim_win_get_cursor(log)[1] <= math.max(session.box_top, 1), k .. ': the cursor is past the log')
    end
    feed('v<PageDown>')
    t.eq(log, api.nvim_get_current_win(), 'Visual <PageDown> went to the box')
    feed('<Esc><C-w>j')
    for _, k in ipairs({ '<PageUp>', '<C-u>', '<C-b>', '3<PageUp>' }) do
      feed(k)
      t.eq(box, api.nvim_get_current_win(), k .. ' in the box went to the log')
      t.ok(api.nvim_win_get_cursor(box)[1] > session.box_top, k .. ': the cursor is above the box')
    end
    -- a split of either one divides the pair as a whole, on another buffer
    local before = #api.nvim_tabpage_list_wins(0)
    local called
    session.opts.on_split = function(win)
      called = { win, api.nvim_get_current_win() }
      vim.cmd.enew()
      vim.bo.buftype = 'nofile'
    end
    vim.o.splitright = true
    for _, cmd in ipairs({ 'vsplit', 'split' }) do
      feed('<C-w>k')
      vim.cmd(cmd)
      vim.wait(300)
      t.eq(before + 1, #api.nvim_tabpage_list_wins(0), cmd)
      t.eq(0, #vim.tbl_filter(function(w) return w ~= session.box_win and w ~= session.log_win end,
        vim.fn.win_findbuf(session.buf)), cmd .. ': the session shows twice')
      local new = api.nvim_get_current_win()
      t.eq(called[1], called[2], cmd .. ': on_split ran in another window than the new one')
      t.eq(new, called[1], cmd .. ': the focus is not on the new window')
      t.ok(vim.fn.getwininfo(new)[1].wincol > vim.fn.getwininfo(session.log_win)[1].wincol or cmd == 'split',
        cmd .. ': splitright, the new window is not on the right')
      t.ok(api.nvim_win_get_buf(new) ~= session.buf, cmd .. ': the new window shows the session'
        .. vim.inspect({ new, session.box_win, session.log_win, vim.fn.winlayout() }))
      local lp, bp = api.nvim_win_get_position(session.log_win), api.nvim_win_get_position(session.box_win)
      t.eq(lp[2], bp[2], cmd .. ': the pair was cut')
      api.nvim_win_close(new, true)
      api.nvim_set_current_win(session.box_win)
    end
    -- a split that opens a file at once: around the pair as well, with the file in it
    local file = vim.fn.tempname()
    vim.fn.writefile({ 'split file' }, file)
    called = nil
    vim.cmd('vsplit ' .. file)
    vim.wait(300)
    local opened = api.nvim_get_current_win()
    t.eq(vim.fn.fnamemodify(file, ':p'), api.nvim_buf_get_name(api.nvim_win_get_buf(opened)), 'the file is gone')
    t.eq(nil, called, 'on_split ran for a split that opened a file')
    local lp, bp = api.nvim_win_get_position(session.log_win), api.nvim_win_get_position(session.box_win)
    t.eq(lp[2], bp[2], ':vsplit <file>: the pair was cut ' .. vim.inspect(vim.fn.winlayout()))
    t.eq(api.nvim_win_get_width(session.log_win), api.nvim_win_get_width(session.box_win), ':vsplit <file>: widths')
    t.ok(vim.fn.getwininfo(opened)[1].wincol > vim.fn.getwininfo(session.box_win)[1].wincol, 'splitright: not on the right')
    api.nvim_win_close(opened, true)
    api.nvim_set_current_win(session.box_win)
    vim.o.splitright = false
    vim.cmd('vsplit ' .. file)
    vim.wait(300)
    opened = api.nvim_get_current_win()
    t.ok(vim.fn.getwininfo(opened)[1].wincol < vim.fn.getwininfo(session.box_win)[1].wincol, 'not on the left')
    t.eq(api.nvim_win_get_width(session.log_win), api.nvim_win_get_width(session.box_win), 'on the left: widths')
    api.nvim_win_close(opened, true)
    api.nvim_set_current_win(session.box_win)
    vim.o.splitright = true
    -- the cursor back on the session's side right after (`:vs<CR><C-w>w`): that side is the new one
    feed('<C-w>j')
    vim.cmd('vsplit')
    vim.cmd('wincmd w')
    vim.wait(300)
    local new = api.nvim_get_current_win()
    t.ok(api.nvim_win_get_buf(new) ~= session.buf, 'the session took the side the cursor went to')
    t.ok(vim.fn.getwininfo(new)[1].wincol < vim.fn.getwininfo(session.box_win)[1].wincol,
      'the new window is not on the left, where the cursor went')
    api.nvim_win_close(new, true)
    api.nvim_set_current_win(session.box_win)
    vim.o.splitright, session.opts.on_split = false, nil
  end,
  ['7m searching earlier prompts'] = function(t)
    setup(t)
    feed('ifind me later<CR><Esc>', 2500)
    feed('i<Up><Esc>', 900)
    t.eq('find me later', table.concat(session:region_lines(), '\n')) -- recalled without a long wait
    feed('a!<Esc>')
    t.eq('find me later!', wait_prompt('find me later!')) -- with the cursor at its end
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
    feed('i<M-r><Esc>')
    t.ok(vim.wait(3000, function() return session.dialog end, 50), 'no search')
    feed('ime late<Esc>')
    t.eq('find me later', wait_prompt_text('find me later'))
    feed('i<Tab><Esc>')
    t.ok(vim.wait(3000, function() return session.region ~= nil end, 50), 'the prompt box did not come back')
    t.eq('find me later', wait_prompt('find me later'))
    vim.wait(1000)
    t.eq('find me later', table.concat(session:region_lines(), '\n'))
    session:goto_lkl(0) -- `feed` left insert mode before the box was back
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7n the hint after a command is not taken for typed text'] = function(t)
    setup(t)
    feed('i/model <Esc>', 2500)
    t.eq({ '/model ' }, session:region_lines())
    local marks = api.nvim_buf_get_extmarks(session.buf, -1, { session.region.start, 0 }, { session.region.start, -1 }, { details = true })
    t.ok(vim.iter(marks):any(function(m) return vim.deep_equal((m[4].virt_text or {})[1], { '[model]', 'Comment' }) end), vim.inspect(marks))
    feed('A[x]<Esc>', 2500)
    t.eq({ '/model [x]' }, session:region_lines())
    t.eq('/model [x]', wait_prompt('/model [x]'))
    feed('cc/model <Esc>')
    local start = vim.uv.now()
    feed('i<CR><Esc>', 0)
    t.ok(vim.wait(5000, function() return session.dialog end, 10), 'no dialog')
    t.ok(vim.uv.now() - start < 1500, 'sent late')
    feed('<C-c>')
    t.ok(vim.wait(3000, function() return session.region ~= nil end, 50), 'still open')
    t.eq('', wait_prompt(''))
  end,
  ['7o2 many lines typed, block-edited, put or pasted stay text'] = function(t)
    setup(t)
    vim.fn.setreg('"', 'two') -- a register holding part of the text does not make it a paste
    feed('ione<C-j>two<C-j>three<C-j>four<C-j>five<Esc>')
    t.eq('one\ntwo\nthree\nfour\nfive', wait_prompt('one\ntwo\nthree\nfour\nfive'))
    api.nvim_win_set_cursor(0, { session.region.start + 1, 0 })
    feed('<C-v>4jIx<Esc>')
    t.eq('xone\nxtwo\nxthree\nxfour\nxfive', wait_prompt('xone\nxtwo\nxthree\nxfour\nxfive'))
    vim.fn.setreg('"', { 'a1', 'a2', 'a3', 'a4', 'a5' }, 'l')
    api.nvim_win_set_cursor(0, { session.region.start + 5, 0 })
    feed('p')
    local put = 'xone\nxtwo\nxthree\nxfour\nxfive\na1\na2\na3\na4\na5'
    t.eq(put, wait_prompt(put)) -- a put is an edit like any other, never folded
    for _ = 1, 10 do feed('dd', 50) end
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
    -- a paste smaller than `fold_pastes` is typed, so its lines can be edited at once (indented)
    local lines = {}
    for i = 1, 12 do lines[i] = ('- pasted bullet %02d'):format(i) end
    _G.BUREAULESS_PASTE = table.concat(lines, '\n')
    feed('i- master<Esc>', 800)
    feed('o<Cmd>lua vim.api.nvim_paste(_G.BUREAULESS_PASTE, true, -1)<CR><Esc>', 30)
    feed('ggjVG>', 30)
    feed('Gotail<Esc>', 30)
    local pad = (' '):rep(vim.fn.shiftwidth())
    local want = '- master\n' .. pad .. table.concat(lines, '\n' .. pad) .. '\ntail'
    t.eq(want, table.concat(session:region_lines(), '\n')) -- blanks: Claude takes no tabs
    t.eq(want, wait_prompt(want))
    -- a tab that still gets in (typed literally) becomes blanks too, so the lines after it
    -- keep their places in Claude
    feed('ggA<C-v><Tab>x<Esc>', 300)
    t.eq('- master' .. (' '):rep(8 - 8 % 8) .. 'x', session:region_lines()[1])
    for _ = 1, 20 do
      if session.region.count <= 1 then break end
      feed('dd', 150)
    end
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
    -- a paste where it cannot land (the read-only conversation) leaves nothing behind that
    -- would make later typing a paste
    feed('\\g')
    pcall(api.nvim_paste, 'pasted where it cannot go', true, -1)
    feed('<C-w>j')
    feed('i' .. ('a typed line<C-j>'):rep(20) .. 'end<Esc>', 1500)
    t.ok(not (claude_prompt() or ''):find('[Pasted text', 1, true), claude_prompt())
    feed('ggdddd')
    for _ = 1, 10 do feed('2dd', 50) end
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['7o a paste of `fold_pastes` lines or more is folded as in Claude and sent whole'] = function(t)
    setup(t)
    local lines = {}
    for i = 1, 120 do lines[i] = ('pasted line %03d'):format(i) end
    _G.BUREAULESS_PASTE = table.concat(lines, '\n')
    fake.on('before \n\n<pasted_content', { { text = 'the paste arrived' } })
    feed('ibefore <Esc>', 800)
    feed('A<Cmd>lua vim.api.nvim_paste(_G.BUREAULESS_PASTE, true, -1)<CR><Esc>', 800)
    feed('A after<Esc>')
    local folded = 'before [Pasted text #1 +119 lines] after'
    t.eq(folded, wait_prompt(folded))
    t.ok(vim.wait(3000, function() return table.concat(session:region_lines(), '\n') == folded end, 50),
      table.concat(session:region_lines(), '\n'))
    feed('0f[a<Right>!<Esc>') -- one step crosses the whole placeholder
    t.eq('before [Pasted text #1 +119 lines]! after', wait_prompt('before [Pasted text #1 +119 lines]! after'))
    feed('A<CR><Esc>')
    t.ok(vim.wait(8000, function()
      for r = 0, session.vt.rows - 1 do
        if session.vt:row(r).text:find('the paste arrived', 1, true) then return true end
      end
    end, 50), 'the paste was not sent')
    t.eq('', wait_prompt(''))
  end,
  ['7p a prompt taller than the window stays the prompt'] = function(t)
    setup(t)
    local lines = {}
    for i = 1, 45 do lines[i] = ('line %02d'):format(i) end
    feed('i<Esc>', 0)
    for _, l in ipairs(lines) do feed('A' .. l .. '<C-j><Esc>', 40) end
    feed('Alast<Esc>', 2500)
    t.ok(session.region and not session.dialog, 'taken for a dialog')
    t.eq(46, session.region.count)
    feed('5kA!<Esc>', 1500) -- moving must not reach Claude's prompt history
    lines[41] = lines[41] .. '!'
    lines[46] = 'last'
    fake.on(table.concat(lines, '\n'), { { text = 'all lines arrived' } })
    feed('A<CR><Esc>')
    t.ok(vim.wait(8000, function()
      for r = 0, session.vt.rows - 1 do
        if session.vt:row(r).text:find('all lines arrived', 1, true) then return true end
      end
    end, 50), 'the prompt was not sent as typed')
    t.eq('', wait_prompt(''))
  end,
  ['7q a reload resumes the conversation from the configured directory'] = function(t)
    setup(t)
    feed('ikeep this conversation<CR><Esc>', 2500)
    local args = session:resume_args()
    t.eq('--resume', args[#args - 1], vim.inspect(args))
    t.ok(args[#args]:find('^%x+%-%x+%-'), args[#args])
  end,
  ['7r a canceled prompt comes back whole, and typing goes on in it'] = function(t)
    setup(t)
    fake.on('CANCELME', { { text = 'too late', pause = 4000 } })
    local long = {}
    for i = 1, 60 do long[i] = ('word%d%s'):format(i, ('xyzabc'):sub(1, i % 6)) end
    local tall = {}
    for i = 1, 45 do tall[i] = ('- item %d'):format(i) end
    _G.BUREAULESS_PASTE = table.concat(tall, '\n')
    for name, case in pairs({
      short = { 'CANCELME now' },
      wrapped = { 'CANCELME ' .. table.concat(long, ' ') },
      tall = { 'CANCELME\n' .. table.concat(tall, '\n') },
      pasted = { 'CANCELME with ', '<Cmd>lua vim.api.nvim_paste(_G.BUREAULESS_PASTE, true, -1)<CR>', ' after it' },
    }) do
      for _, pause in ipairs({ 0, 120, 900 }) do -- before, around and after Claude puts it back
        local at = name .. ' ' .. pause
        for _, part in ipairs(case) do
          if part:find('^<Cmd>') then
            feed('A' .. part .. '<Esc>', 900)
          else
            for _, word in ipairs(vim.split(part, '\n')) do
              if word ~= part and word ~= 'CANCELME' then feed('A<C-j><Esc>', 5) end
              for i = 1, #word, 12 do feed('A' .. word:sub(i, i + 11) .. '<Esc>', 5) end
            end
          end
        end
        vim.wait(name == 'pasted' and 1200 or 700)
        local want = table.concat(session:region_lines(), '\n')
        feed('A<CR><Esc>', 500)
        feed('i<C-c><Esc>', pause)
        for _, c in ipairs({ ' and', ' then', ' more' }) do want = want .. c; feed('A' .. c .. '<Esc>', 60) end
        vim.wait(1800)
        local have = table.concat(session:region_lines(), '\n')
        local function unnumbered(x) return (x:gsub('text #%d+', 'text #')) end -- Claude may count on
        t.eq(unnumbered(want), unnumbered(have), at)
        fake.prompts = {}
        feed('A<CR><Esc>', 700)
        local sent = fake.prompts[#fake.prompts] or ''
        if name == 'pasted' then
          t.ok(sent:find(_G.BUREAULESS_PASTE, 1, true) and sent:find('CANCELME with ', 1, true) and sent:find(' after it and then more', 1, true),
            at .. ': sent ' .. sent)
        else
          -- Claude may put a reminder of its own before it
          t.eq('\n' .. want, ('\n' .. sent):sub(-#want - 1), at)
        end
        feed('i<C-c><Esc>', 1000)
        feed('cc<Esc>', 0)
        local first = session.region.start
        api.nvim_buf_set_lines(session.buf, first, first + session.region.count, false, { '' })
        t.eq('', wait_prompt(''), at)
        vim.wait(500)
      end
    end
  end,
  ['7s typing on a recalled prompt changes only what is typed'] = function(t)
    setup(t)
    local long = {}
    for i = 1, 60 do long[i] = ('recall%d%s'):format(i, ('xyzabc'):sub(1, i % 6)) end
    local text = table.concat(long, ' ')
    for i = 1, #text, 12 do feed('A' .. text:sub(i, i + 11) .. '<Esc>', 5) end
    feed('A<CR><Esc>', 1500)
    session.sent = {} -- as for one from an earlier session: known only from the screen
    feed('i<Up><Esc>', 20)
    feed('A now<Esc>', 1500)
    feed('0wiX<Esc>', 1800)
    local want = text:gsub(' ', ' X', 1) .. ' now'
    t.eq(want, (table.concat(session:region_lines(), '\n')))
    fake.prompts = {}
    feed('A<CR><Esc>', 1200)
    t.eq(want, (fake.prompts[#fake.prompts] or ''):sub(-#want))
  end,
  ['7t the history has every line once after a tall prompt and after resizing'] = function(t)
    setup(t)
    for i = 1, 4 do feed('imessage ' .. i .. '<CR><Esc>', 900) end
    feed('ilong one<Esc>', 0)
    for i = 1, 50 do feed('A<C-j><Esc>', 0); feed('Arow ' .. i .. '<Esc>', 25) end
    vim.wait(1500)
    local function once(what)
      vim.wait(1500)
      local seen = {}
      for _, l in ipairs(api.nvim_buf_get_lines(session.buf, 0, -1, false)) do
        local key = l:match('^  (row %d+)%s*$') or l:match('^(row %d+)$') or l:match('^❯ (message %d)%s*$')
        if key then seen[key] = (seen[key] or 0) + 1 end
      end
      -- the whole buffer on failure: this has failed only on CI, now and then
      local dump = '\n' .. table.concat(api.nvim_buf_get_lines(session.buf, 0, -1, false), '\n')
      for i = 1, 50 do t.eq(1, seen['row ' .. i], what .. ', row ' .. i .. dump) end
      for i = 1, 4 do t.eq(1, seen['message ' .. i], what .. ', message ' .. i) end
    end
    once('typed')
    feed('A<CR><Esc>', 1500)
    once('sent')
    t.eq(0, session.extra_rows)
    vim.cmd('belowright split | enew | resize 8 | wincmd p')
    once('window made smaller')
    vim.cmd('wincmd j | close!')
    once('window made taller')
  end,
  ['7v a dialog taller than the screen leaves what it pushed up once in the history'] = function(t)
    setup(t)
    -- a new tab is a tab of its own, though its window shows the session for a moment
    vim.cmd('tabnew')
    vim.wait(300)
    t.eq(2, #api.nvim_list_tabpages(), 'the new tab was taken into the session')
    vim.cmd('tabclose')
    -- a session of its own: the shared one holds earlier tests' conversation, banner included
    session:close()
    session = nil
    vim.cmd('silent! only')
    setup(t)
    -- a short session: a window below takes most of the screen
    vim.cmd('botright 16new')
    local below = api.nvim_get_current_win()
    api.nvim_set_current_win(session.box_win)
    session:resize() -- WinResized comes from the main loop, which `nvim -l` never reaches
    vim.wait(1500)
    local ok, err = pcall(function()
      -- a file of its own: the command really runs, in the folder the tests run in
      fake.on('notes file', { { tool = 'Bash', input = { command = 'touch ' .. vim.fn.tempname(), description = 'Create the notes file' } } })
      feed('icreate the notes file<CR><Esc>')
      t.ok(h.shows('Do you want to proceed', 20000), h.screen())
      vim.wait(1000)
      t.ok(session.hist_n > 0, 'the dialog pushed nothing up: the screen is too tall for this test: ' .. session.vt.rows)
      feed('i<CR><Esc>', 3000)
      local lines = api.nvim_buf_get_lines(session.buf, 0, -1, false)
      local count = #vim.tbl_filter(function(l) return l:find('Claude Code v', 1, true) ~= nil end, lines)
      t.eq(1, count, '\n' .. table.concat(lines, '\n'))
    end)
    pcall(api.nvim_win_close, below, true)
    if not ok then error(err, 0) end
  end,
  ['7u up and down in the prompt keep the column, wrapped lines too'] = function(t)
    setup(t)
    local long = ('wordy '):rep(40)
    feed('i' .. long .. '<C-j>short<C-j>' .. long .. '<Esc>', 1500)
    local first = session.region.start + 1
    local function at() local c = api.nvim_win_get_cursor(0) return { c[1] - first, c[2] } end
    api.nvim_win_set_cursor(0, { first, 150 }) -- past the wrap
    feed('', 300)
    for _, step in ipairs({ { 'j', { 1, 4 } }, { 'j', { 2, 150 } }, { 'k', { 1, 4 } }, { 'k', { 0, 150 } } }) do
      feed(step[1], 300)
      t.eq(step[2], at(), step[1])
    end
    feed('h', 300) -- a sideways move sets the column anew
    feed('jj', 300)
    t.eq({ 2, 149 }, at(), 'after h')
    feed('cc<Esc>', 0)
    local region = session.region
    api.nvim_buf_set_lines(session.buf, region.start, region.start + region.count, false, { '' })
    t.eq('', wait_prompt(''))
  end,
  ['8 links open with <CR>, and history is kept'] = function(t)
    setup(t)
    local url = 'https://example.com/bureauless-test'
    fake.on('show the docs', { { text = '[the docs](' .. url .. ')' .. ('\n\nfiller'):rep(50), chunks = 80, pause = 50 } })
    feed('ishow the docs<CR><Esc>')
    -- typing while the answer comes in lands where it should
    local typed = {}
    for i = 1, 60 do
      typed[i] = 'n' .. i
      feed((i == 1 and 'i' or 'A ') .. typed[i] .. '<Esc>', 60)
    end
    t.eq(table.concat(typed, ' '), table.concat(session:region_lines(), '\n'))
    t.eq(table.concat(typed, ' '), wait_prompt(table.concat(typed, ' ')))
    local ns = api.nvim_get_namespaces()['bureauless.link']
    local mark
    t.ok(vim.wait(90000, function()
      for _, m in ipairs(api.nvim_buf_get_extmarks(session.buf, ns, 0, -1, { details = true })) do
        if m[4].url == url then mark = m; return true end
      end
    end, 200), 'link never appeared; buffer tail:\n'
      .. table.concat(api.nvim_buf_get_lines(session.buf, -30, -1, false), '\n'))
    vim.wait(4000)
    t.ok(session.hist_n > 0, 'conversation history should have scrolled into the buffer')
    local opened
    local orig = vim.ui.open
    vim.ui.open = function(u) opened = u end
    -- the link may have moved into history since; find it again
    for _, m in ipairs(api.nvim_buf_get_extmarks(session.buf, ns, 0, -1, { details = true })) do
      if m[4].url == url then mark = m end
    end
    api.nvim_win_set_cursor(0, { mark[2] + 1, mark[3] })
    feed('<CR>')
    vim.ui.open = orig
    t.eq(url, opened)
  end,
  ['9 the free text option of a question edits like the prompt'] = function(t)
    setup(t)
    -- what Claude shows in the field, and where its cursor is in that text
    local function field()
      local rows, texts = {}, {}
      for r = 0, session.vt.rows - 1 do
        rows[r + 1] = session.vt:row(r)
        texts[r + 1] = rows[r + 1].text
      end
      local crow, ccol = session.vt:cursor()
      local reg = session:locate(texts, crow, ccol)
      if not reg or not reg.field then return nil end
      local text, before = session:read_screen(reg, rows, crow, ccol)
      return text, before
    end
    local function shows(text, before)
      local got, at
      vim.wait(3000, function() got, at = field(); return got == text and (not before or at == before) end, 50)
      t.eq({ text, before }, { got, before and at })
      vim.wait(1800) -- the comparison with the screen must not disturb the buffer
      t.eq(text, (table.concat(session:region_lines(), '\n'):gsub('%s+$', '')))
    end
    fake.on('ask me', { { tool = 'AskUserQuestion', input = { questions = { { question = 'Favourite color?',
      header = 'Color', multiSelect = false, options = { { label = 'Red', description = 'Like a rose' },
        { label = 'Blue', description = 'Like the sky' } } } } } } })
    feed('iask me<CR><Esc>')
    local function option() return session.selected and session.live[session.selected + 1].text:match('❯ *(%d)') end
    local function selects(n) return vim.wait(3000, function() return option() == n end, 20) end
    t.ok(vim.wait(20000, function() return option() end, 50), 'no question appeared')
    vim.wait(500)
    feed('jk<CR>')
    t.eq('1', option(), 'normal mode leaves the question alone')
    feed('ijk<Esc>')
    t.ok(selects('1'), 'j and k move without picking an option')
    feed('i<Down><Esc>')
    t.ok(selects('2'), 'down did not move the selection')
    feed('i<Up><Esc>')
    t.ok(selects('1'), 'up did not move the selection')
    feed('i<Down><Down><Esc>')
    t.ok(vim.wait(2000, function() return session.region and session.region.field end, 50), 'no field')
    feed('ione two <Esc>')
    t.eq('one two ', session:region_lines()[1])
    feed('Athree<Esc>')
    shows('one two three')
    feed('Izero <Esc>')
    shows('zero one two three', 'zero')
    feed('wcwONE<Esc>')
    shows('zero ONE two three', 'zero ON')
    -- `v$` takes the line break too, the border under the answer: the delete stops before it
    feed('$bv$d')
    feed('athree<Esc>')
    shows('zero ONE two three')
    vim.keymap.set('i', '(', '()<C-g>U<Left>', { buffer = session.buf })
    feed('A (in<Esc>')
    shows('zero ONE two three (in)', 'zero ONE two three (i')
    feed('A<C-j>next line<Esc>')
    shows('zero ONE two three (in)\nnext line')
    feed('kA<BS>]<Esc>')
    shows('zero ONE two three (in]\nnext line')
    feed('\\g')
    t.eq(1, api.nvim_win_get_cursor(0)[1], 'the cursor is free to leave the dialog')
    feed('i!<Esc>')
    shows('zero ONE two three (in!]\nnext line')
    local long = 'zero ONE two three (in!]\nnext line' .. (' word'):rep(40)
    feed('jA' .. (' word'):rep(40) .. '<Esc>')
    shows(long)
    -- leave the field and come back: the text is still there
    feed('kk')
    t.ok(session.region and session.region.field, 'motions must not leave the field')
    api.nvim_win_set_cursor(0, { session.region.start + 1, 0 })
    feed('0')
    feed('i<Up><Esc>')
    t.ok(selects('2'), 'up on the first line did not leave the field')
    feed('i<Down><Esc>')
    t.ok(vim.wait(2000, function() return session.region ~= nil end, 50), 'down did not come back')
    shows(long)
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    t.eq(long, wait_prompt(long)) -- Claude keeps the unsent answer in the prompt
    t.ok(vim.wait(3000, function() return session.shadow == long end, 50), 'buffer did not take it over')
    session:goto_lkl(0)
    feed('dd')
    feed('dd')
    t.eq('', wait_prompt(''))
  end,
  ['9 a long answer to a question keeps the whole question on the screen'] = function(t)
    setup(t)
    fake.on('ask long', { { tool = 'AskUserQuestion', input = { questions = { { question = 'Favourite cloud?',
      header = 'Cloud', multiSelect = false, options = { { label = 'Cirrus', description = 'High' },
        { label = 'Cumulus', description = 'Puffy' } } } } } } })
    feed('iask long<CR><Esc>')
    t.ok(vim.wait(20000, function() return session.selected ~= nil end, 50), 'no question appeared')
    vim.wait(500)
    feed('i<Down><Down><Esc>')
    t.ok(vim.wait(2000, function() return session.region and session.region.field end, 50), 'no field')
    local rows = session.vt.rows
    -- more text than Claude's screen has rows for
    feed('A' .. ('word '):rep(math.ceil(rows * session.vt.cols / 5)) .. '<Esc>')
    t.ok(vim.wait(10000, function() return session.vt.rows > rows end, 50), 'the screen did not grow')
    local function on_screen()
      for r = 0, session.vt.rows - 1 do
        if session.vt:row(r).text:find('Favourite cloud?', 1, true) then return true end
      end
    end
    t.ok(vim.wait(5000, on_screen, 50), 'the question scrolled off the screen')
    local n = 0
    for _, line in ipairs(api.nvim_buf_get_lines(session.buf, 0, -1, false)) do
      if line:find('Favourite cloud?', 1, true) then n = n + 1 end
    end
    t.eq(1, n, 'the question shows more than once')
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    -- Claude keeps the answer in the prompt; once that is cleared, the screen is short again
    session:send('\3', true)
    t.eq('', wait_prompt(''))
    t.ok(vim.wait(5000, function() return session.extra_rows == 0 end, 50), 'the screen stayed tall')
  end,
  ['9 a question taller than the box keeps its question in view, and the option chosen or typed'] = function(t)
    setup(t)
    local many = {}
    for i = 1, 60 do many[i] = 'filler line ' .. i end
    fake.on('fill more', { { text = table.concat(many, '\n') } })
    feed('ifill more<CR><Esc>')
    t.ok(h.shows('filler line 60', 10000), 'no filler')
    local box = session.box_win
    --- Whether the box shows line `l` (1-based), above or below the question's head kept on top.
    local function shown(l)
      local head = session.head_win and api.nvim_win_is_valid(session.head_win) and session.head_win
      local covered = head and api.nvim_win_get_height(head) or 0
      if head and l > session.box_top and l <= session.box_top + covered and l <= (session.head_last or 0) then
        return true
      end
      local w0, w9 = vim.fn.line('w0', box), vim.fn.line('w$', box)
      return l >= w0 and l <= w9 and (l == w0 and 0 or api.nvim_win_text_height(box, { start_row = w0 - 1,
        end_row = l - 2 }).all) >= covered
    end
    local function line_of(text)
      for i, l in ipairs(api.nvim_buf_get_lines(session.buf, session.box_top, -1, false)) do
        if l:find(text, 1, true) then return session.box_top + i end
      end
    end
    local function visible(text) local l = line_of(text); return l ~= nil and shown(l) end
    local long = {}
    for i = 1, 4 do -- the most a question takes
      long[i] = { label = 'Long ' .. i, description = ('Option %d goes on and on, so that it wraps. '):format(i):rep(8) }
    end
    fake.on('ask tall', { { tool = 'AskUserQuestion', input = { questions = { {
      question = 'Which of these long options fits?', header = 'Tall', multiSelect = false, options = long } } } } })
    feed('iask tall<CR><Esc>')
    t.ok(vim.wait(20000, function() return session.selected ~= nil end, 50), 'no question appeared')
    vim.wait(500)
    t.ok(not session.box_fits, 'the question fits the box: nothing to test')
    for i = 2, 4 do
      feed('i<Down><Esc>', 500)
      t.ok(visible('Which of these long options fits?'), 'the question left the box at option ' .. i)
      local first = line_of(i .. '. Long ' .. i)
      t.ok(first and shown(first) and shown(first + 4), 'option ' .. i .. ' is not all in view')
    end
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    session:send('\3', true)
    t.eq('', wait_prompt(''))
    local short = {}
    for i = 1, 3 do short[i] = { label = 'Short ' .. i, description = 'One row ' .. i } end
    fake.on('ask typed', { { tool = 'AskUserQuestion', input = { questions = { {
      question = 'Which short option fits?', header = 'Short', multiSelect = false, options = short } } } } })
    feed('iask typed<CR><Esc>')
    t.ok(vim.wait(20000, function() return session.selected ~= nil end, 50), 'no question appeared')
    vim.wait(500)
    feed('i<Down><Down><Down><Esc>')
    t.ok(vim.wait(2000, function() return session.region and session.region.field end, 50), 'no field')
    feed('A' .. ('typed words '):rep(150) .. '<Esc>', 3000)
    t.ok(not session.box_fits, 'the answer fits the box: nothing to test')
    t.ok(visible('Which short option fits?'), 'the question left the box while typing')
    for i = 1, 3 do t.ok(visible(i .. '. Short ' .. i), 'option ' .. i .. ' left the box while typing') end
    -- what is typed is one line wrapped on many rows: the cursor's row, below the head
    local cur = api.nvim_win_get_cursor(box)
    local row = vim.fn.screenpos(box, cur[1], cur[2] + 1).row - api.nvim_win_get_position(box)[1] - 1
    t.ok(row >= api.nvim_win_get_height(session.head_win) and row < api.nvim_win_get_height(box),
      'the cursor is out of view, on row ' .. row)
    feed('0', 300) -- its start, under the head unless the box scrolls
    cur = api.nvim_win_get_cursor(box)
    row = vim.fn.screenpos(box, cur[1], cur[2] + 1).row - api.nvim_win_get_position(box)[1] - 1
    t.ok(row >= api.nvim_win_get_height(session.head_win) and row < api.nvim_win_get_height(box),
      'the cursor at the start is out of view, on row ' .. row)
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    session:send('\3', true)
    t.eq('', wait_prompt(''))
    t.ok(not (session.head_win and api.nvim_win_is_valid(session.head_win)), 'the head stays after the question')
  end,
  ['9 letters typed in a question reach nothing'] = function(t)
    setup(t)
    fake.on('ask again', { { tool = 'AskUserQuestion', input = { questions = { { question = 'Favourite fruit?',
      header = 'Fruit', multiSelect = false, options = { { label = 'Apple', description = 'Crisp' },
        { label = 'Pear', description = 'Soft' } } } } } } })
    feed('iask again<CR><Esc>')
    t.ok(vim.wait(20000, function() return session.selected ~= nil end, 50), 'no question appeared')
    vim.wait(1200) -- a dialog Claude opens by itself ignores keys for a moment
    feed('imango<C-g><Esc>')
    vim.wait(800)
    t.ok(not (session.region and session.region.field), 'a letter went to the free text option')
    t.ok(not h.screen():find('mango', 1, true), h.screen())
    t.ok(not h.screen():find('Nvim', 1, true) or h.screen():find('edit in Nvim', 1, true), 'ctrl+g opened an editor')
    t.eq(true, session.maximized, 'ctrl+g is the box maximizing, here too')
    feed('i<C-g><Esc>') -- back, for the tests after
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    t.eq('', wait_prompt(''))
  end,
  ['9 j and k move through a question; its free text option waits before it takes typing'] = function(t)
    setup(t)
    _G.bl_session, _G.snaps = session, {}
    -- insert mode ends with each feed, so what happens inside it is noted along the way
    local function wait(ms) return '<Cmd>lua vim.wait(' .. ms .. ')<CR>' end
    local snap = '<Cmd>lua local s = _G.bl_session; _G.snaps[#_G.snaps + 1] = '
      .. '{ typing = s.region and s.region.field or false, mode = vim.api.nvim_get_mode().mode }<CR>'
    local function snaps() local got = _G.snaps; _G.snaps = {}; return got end
    local function screen_has(text) return vim.wait(3000, function() return h.screen():find(text, 1, true) ~= nil end, 50) end
    fake.on('ask with keys', { { tool = 'AskUserQuestion', input = { questions = { { question = 'Favourite tree?',
      header = 'Tree', multiSelect = false, options = { { label = 'Oak', description = 'Strong' },
        { label = 'Elm', description = 'Tall' } } } } } } })
    feed('iask with keys<CR><Esc>')
    local function option() return session.selected and session.live[session.selected + 1].text:match('❯ *(%d)') end
    local function selects(n) return vim.wait(3000, function() return option() == n end, 20) end
    t.ok(vim.wait(20000, function() return option() end, 50), 'no question appeared')
    vim.wait(500)
    feed('il<Esc>')
    vim.wait(300)
    t.eq('1', option(), 'a letter must do nothing')
    t.ok(not h.screen():find('3. l', 1, true), 'a letter must not reach the free text option')
    feed('ij<Esc>')
    t.ok(selects('2'), 'j did not move down')
    feed('ik<Esc>')
    t.ok(selects('1'), 'k did not move up')
    -- on the free text option j and k still move, until a second has passed; <C-c> stops typing
    -- and a digit does nothing, though Claude would type it into the option
    feed('ijj' .. wait(400) .. snap .. '5' .. wait(1000) .. snap .. 'abc' .. wait(500) .. '<C-c>' .. wait(400) .. snap
      .. wait(1300) .. snap .. '<Esc>' .. wait(300) .. snap)
    t.eq({ { typing = false, mode = 'i' }, { typing = true, mode = 'i' }, { typing = false, mode = 'i' },
      { typing = false, mode = 'i' }, { typing = true, mode = 'n' } }, snaps())
    t.ok(screen_has('3. abc'), h.screen())
    -- from normal mode on the field, typing starts at once; leaving it, k and j still move
    feed('Ad' .. wait(300) .. snap .. '<Esc>' .. wait(400) .. 'k' .. wait(400) .. snap)
    t.ok(selects('2'), 'k did not leave the field')
    -- a letter or a digit on the field does nothing; a type key starts typing where it stopped, as <CR> does
    feed('ij' .. wait(400) .. snap .. 'x7' .. wait(400) .. snap .. 'I' .. wait(400) .. snap .. 'x' .. wait(500)
      .. '<Esc>' .. wait(400) .. '<CR>' .. wait(400) .. snap)
    t.eq({ { typing = true, mode = 'i' }, { typing = false, mode = 'i' }, { typing = false, mode = 'i' },
      { typing = false, mode = 'i' }, { typing = true, mode = 'i' }, { typing = true, mode = 'i' } }, snaps())
    t.ok(screen_has('3. xabcd'), h.screen())
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    t.eq('xabcd', wait_prompt('xabcd')) -- Claude keeps the unsent answer in the prompt
    t.ok(vim.wait(3000, function() return session.shadow == 'xabcd' end, 50), 'buffer did not take it over')
    session:goto_lkl(0)
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['9 the free text option keeps its own cursor: motions move it while picking, type keys start from it'] = function(t)
    setup(t)
    _G.bl_session, _G.snaps = session, {}
    local function wait(ms) return '<Cmd>lua vim.wait(' .. ms .. ')<CR>' end
    -- `nvim -l` never reaches the main loop, where the cursor moves are told
    local moved = '<Cmd>lua vim.api.nvim_exec_autocmds("CursorMoved", { buffer = 0 })<CR>'
    -- which buffer lines are dimmed, and which hold the text being typed
    local snap = '<Cmd>lua local s, ns = _G.bl_session, vim.api.nvim_get_namespaces()["bureauless.dim"]; '
      .. 'local d = {}; for _, m in ipairs(vim.api.nvim_buf_get_extmarks(s.buf, ns or -1, 0, -1, {})) do '
      .. 'd[m[2]] = true end; _G.snaps[#_G.snaps + 1] = { dim = d, region = s.region and s.region.field '
      .. 'and s.region.start, row = s.hist_n + (s.selected or 0), '
      .. 'ask = vim.fn.match(vim.api.nvim_buf_get_lines(s.buf, 0, -1, false), "Favourite stone") }<CR>'
    fake.on('ask with a cursor', { { tool = 'AskUserQuestion', input = { questions = { { question = 'Favourite stone?',
      header = 'Stone', multiSelect = false, options = { { label = 'Onyx', description = 'Black' },
        { label = 'Opal', description = 'Pale' } } } } } } })
    feed('iask with a cursor<CR><Esc>')
    local function option() return session.selected and session.live[session.selected + 1].text:match('❯ *(%d)') end
    t.ok(vim.wait(20000, function() return option() end, 50), 'no question appeared')
    vim.wait(500)
    local function key(k, ms) return k .. wait(ms or 400) end
    feed('ijj' .. wait(300) .. key('<CR>') .. key('one two three', 600) .. key('<Esc>') .. moved .. snap
      -- <Esc> leaves the cursor where typing stopped
      .. key('i') .. key('!', 600) .. snap .. key('<Esc>')
      .. key('^') .. key('w') .. key('a') .. key('X', 600) .. key('<Esc>') -- one tXwo three!
      .. key('$') .. key('i') .. key('Y', 600) .. key('<Esc>') -- one tXwo threeY!
      .. key('F') .. key('o') .. key('C') .. key('Z', 600) .. key('<Esc>') -- one tXwZ
      .. key('I') .. key('A', 600) .. key('<Esc>') .. key('A') .. key('.', 600) .. key('<Esc>') -- Aone tXwZ.
      -- off the option and back: still there
      .. key('k') .. key('j', 300) .. key('h') .. key('i') .. key('-', 600) .. key('<Esc>') -- Aone tXwZ-.
      -- and where normal mode left it
      .. key('<Esc>') .. key('0w') .. moved .. key('i') .. key('<Esc>') .. moved .. key('i') .. key('N', 600))
    t.ok(vim.wait(3000, function()
      return session.region and session.region.field and session:region_lines()[1] == 'Aone NtXwZ-.'
    end, 50), vim.inspect(session.region and session:region_lines()))
    local picking, typing = _G.snaps[1], _G.snaps[2]
    t.ok(picking.dim[picking.row] and not picking.region, 'the answer is dimmed while picking')
    t.ok(typing.region and not typing.dim[typing.region], 'the answer is not dimmed while typing')
    t.ok(typing.dim[typing.region - 1], 'the other options are dimmed while typing')
    t.ok(typing.ask > 0 and not typing.dim[typing.ask], 'the question itself is not dimmed')
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    t.ok(vim.wait(3000, function() return session.shadow ~= '' end, 50), 'Claude kept no answer')
    session:goto_lkl(0)
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['9 a question with several answers: <CR> checks, j and k move, the free text option checks itself'] = function(t)
    setup(t)
    _G.bl_session, _G.snaps = session, {}
    local function wait(ms) return '<Cmd>lua vim.wait(' .. ms .. ')<CR>' end
    local snap = '<Cmd>lua local s = _G.bl_session; _G.snaps[#_G.snaps + 1] = '
      .. '{ typing = s.region and s.region.field or false, mode = vim.api.nvim_get_mode().mode }<CR>'
    local function screen_has(text) return vim.wait(3000, function() return h.screen():find(text, 1, true) ~= nil end, 50) end
    fake.on('ask for several', { { tool = 'AskUserQuestion', input = { questions = { { question = 'Which birds?',
      header = 'Birds', multiSelect = true, options = { { label = 'Crow', description = 'Black' },
        { label = 'Wren', description = 'Small' } } } } } } })
    feed('iask for several<CR><Esc>')
    t.ok(vim.wait(20000, function() return session.selected ~= nil end, 50), 'no question appeared')
    vim.wait(500)
    feed('i<CR><Esc>')
    t.ok(screen_has('[✔] Crow'), h.screen())
    feed('ij<CR><Esc>')
    t.ok(screen_has('[✔] Wren'), h.screen())
    feed('ij' .. wait(300) .. snap .. '<CR>' .. wait(300) .. snap .. 'kiwi' .. wait(500) .. '<Esc>' .. wait(400) .. snap
      .. '<Esc>' .. wait(300) .. snap)
    t.eq({ { typing = false, mode = 'i' }, { typing = true, mode = 'i' }, { typing = false, mode = 'i' },
      { typing = true, mode = 'n' } }, _G.snaps)
    t.ok(screen_has('[✔] kiwi'), h.screen())
    local legend = ''
    for _, l in ipairs(api.nvim_buf_get_lines(session.buf, session.hist_n, -1, false)) do
      if l:find('to navigate', 1, true) then legend = l end
    end
    t.ok(legend:find('ctrl+g to maximize', 1, true), legend)
    t.ok(screen_has('Submit'), 'the answer must not have been sent')
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    t.eq('kiwi', wait_prompt('kiwi')) -- Claude keeps the unsent answer in the prompt
    t.ok(vim.wait(3000, function() return session.shadow == 'kiwi' end, 50), 'buffer did not take it over')
    session:goto_lkl(0)
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['9 the text added to a permission prompt edits like the prompt, without its label'] = function(t)
    setup(t)
    local file = vim.fn.tempname()
    fake.on('amend this', { { tool = 'Bash', input = { command = 'touch ' .. file, description = 'Create a file' } } })
    feed('iamend this<CR><Esc>')
    t.ok(vim.wait(20000, function() return session.dialog and session.selected ~= nil end, 50), 'no permission prompt')
    vim.wait(1200)
    feed('i<Tab><Esc>', 800) -- "tab to amend": the first option takes a text after its label
    feed('iuse ls<Esc>')
    t.ok(vim.wait(3000, function() return session.region and session.region.field end, 50), 'the text was not taken as a field')
    t.eq('use ls', session:region_lines()[1])
    feed('0cwrun<Esc>')
    t.ok(vim.wait(3000, function() return h.screen():find('Yes, run ls', 1, true) ~= nil end, 50), h.screen())
    t.eq('run ls', session:region_lines()[1])
    session:send('\27', true)
    vim.wait(800)
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    t.eq(0, vim.fn.filereadable(file), 'the command must not have run')
    vim.wait(3000, function() return not session.hold end, 50) -- Claude puts the canceled text back first
    session:goto_lkl(0)
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['9 a command that reads like a hint of Claude shows as it is'] = function(t)
    setup(t)
    local file = vim.fn.tempname()
    fake.on('echo a hint', { { tool = 'Bash', input = { command = 'touch ' .. file .. ' # ctrl+g to edit in Nvim · esc to cancel',
      description = 'Create a file' } } })
    feed('iecho a hint<CR><Esc>')
    t.ok(vim.wait(20000, function() return session.dialog and session.selected ~= nil end, 50), 'no permission prompt')
    local shown = table.concat(api.nvim_buf_get_lines(session.buf, 0, -1, false), '\n')
    t.ok(shown:find('# ctrl+g to edit in Nvim', 1, true), shown)
    session:send('\27', true)
    t.ok(vim.wait(5000, function() return session.region and not session.region.field end, 50), 'no prompt after')
    vim.wait(3000, function() return not session.hold end, 50)
    session:goto_lkl(0)
    feed('cc<Esc>')
    t.eq('', wait_prompt(''))
  end,
  ['9a a permission prompt waits for the draft, then takes the answer'] = function(t)
    setup(t)
    local file = vim.fn.tempname()
    fake.on('make a file', { { text = 'Making it.', pause = 300 },
      { tool = 'Bash', input = { command = 'touch ' .. file, description = 'Create a file' } } })
    feed('imake a file<CR><Esc>', 50)
    feed('i1<Esc>')
    local function asks()
      for r = 0, session.vt.rows - 1 do
        if session.vt:row(r).text:find('Do you want to proceed?', 1, true) then return true end
      end
    end
    t.ok(vim.wait(10000, asks, 50), 'no permission prompt')
    feed('A 1 2<Esc>')
    t.eq('1 1 2', wait_prompt('1 1 2')) -- Claude keeps the prompt box in use while it holds text
    t.eq(0, vim.fn.filereadable(file), 'typing answered the permission prompt')
    feed('cc<Esc>')
    t.ok(vim.wait(5000, function() return session.dialog end, 50), 'the permission prompt did not take over')
    vim.wait(500)
    feed('j1<CR>')
    t.eq(0, vim.fn.filereadable(file), 'normal mode answered the permission prompt')
    feed('i1<Esc>')
    t.ok(vim.wait(5000, function() return vim.fn.filereadable(file) == 1 end, 50), '1 did not allow it')
    t.ok(vim.wait(5000, function() return session.region ~= nil end, 50), 'the prompt box did not come back')
  end,
  ['9b queued messages go out early, commands go to the background'] = function(t)
    setup(t)
    local function shows(text, ms)
      return vim.wait(ms or 10000, function()
        for r = 0, session.vt.rows - 1 do if session.vt:row(r).text:find(text, 1, true) then return true end end
      end, 50)
    end
    fake.on('run slowly', { { tool = 'Bash', input = { command = 'sleep 20', description = 'Wait' } } })
    local early = { 'answered early', 'sent at once' }
    for i, text in ipairs(early) do fake.on('in between ' .. i, { { text = text } }) end
    -- <C-CR> starts a new line, except while messages are queued: then it sends them, as in Claude
    for i, key in ipairs({ '<M-s>', '<C-CR>', '<C-b>' }) do
      feed('irun slowly ' .. i .. '<CR><Esc>')
      t.ok(shows('Running…'), 'the command does not run')
      if early[i] then
        feed('iin between ' .. i .. '<CR><Esc>')
        t.ok(shows('Queued'), 'not queued')
      else
        vim.wait(2500) -- Claude offers this after a moment
      end
      t.eq(true, session:working())
      feed('i' .. key .. '<Esc>')
      t.ok(shows(early[i] or 'background', 8000), key .. ' did nothing')
      t.ok(vim.wait(8000, function() return not session.vt.title:find('◐', 1, true) end, 50), 'still busy')
      t.eq('', wait_prompt(''))
    end
    t.eq(true, session:working(), 'a background command counts') -- `sleep 20` from just now
  end,
  ['9c panels opened by a command take keys at once'] = function(t)
    setup(t)
    -- From 2.1.358 a panel opened while a command still runs is drawn above the prompt box:
    -- wait for the one left by the test before
    t.ok(vim.wait(30000, function() return not h.screen():find('move to the background', 1, true) end, 100), h.screen())
    -- keys typed in one stay in insert mode, as they come from a user
    local function open(cmd, title)
      feed('i/' .. cmd .. ' <Esc>')
      feed('i<CR><Esc>', 0)
      t.ok(vim.wait(8000, function() return session.dialog and session.where == 'dialog' end, 20), cmd .. ': ' .. vim.inspect(session.where))
      t.ok((session.dialog_title or ''):find(title, 1, true), tostring(session.dialog_title) .. h.screen())
    end
    local function close()
      for _ = 1, 4 do
        if session.region then return end
        feed('<C-c>', 600)
      end
      t.ok(session.region, 'did not close')
    end
    local function shows(text)
      return vim.wait(4000, function()
        for r = 0, session.vt.rows - 1 do if session.vt:row(r).text:find(text, 1, true) then return true end end
      end, 20)
    end
    open('usage', 'Settings')
    feed('i<Right><Esc>')
    t.ok(shows('Sessions:') or shows('No stats yet'), 'no Stats tab') -- empty from Claude Code 2.1.357
    feed('i<Left><Esc>')
    t.ok(shows('Estimated cost:'), 'not back on Usage')
    close()
    open('config', 'Settings')
    feed('iajk<Esc>') -- `a` asks for the search
    t.ok(shows('⌕ jk'), 'the search did not get its letters')
    close()
    open('permissions', 'Permissions')
    feed('i<Right><Esc>')
    t.ok(shows('always ask for confirmation'), 'no Ask tab')
    close()
  end,
  ['9c2 the /btw panel, which has no border, shows in the box'] = function(t)
    setup(t)
    local many = {}
    for i = 1, 60 do many[i] = 'filler line ' .. i end
    fake.on('fill the log', { { text = table.concat(many, '\n') } })
    feed('ifill the log<CR><Esc>')
    t.ok(h.shows('filler line 60', 10000), h.screen())
    fake.on('side question', { { text = 'the side answer' } })
    feed('i/btw side question<CR><Esc>')
    t.ok(h.shows('the side answer', 10000), h.screen())
    t.ok(vim.wait(3000, function()
      local box = session.box_win
      local first = vim.fn.getwininfo(box)[1].topline
      local shown = table.concat(api.nvim_buf_get_lines(session.buf, first - 1, -1, false), '\n')
      return shown:find('the side answer', 1, true) and shown:find('/btw side question', 1, true)
    end, 50), 'the box does not start at the panel: '
      .. table.concat(api.nvim_buf_get_lines(session.buf, vim.fn.getwininfo(session.box_win)[1].topline - 1, -1, false), '\n'))
    h.close_dialog()
    t.eq('', wait_prompt(''))
  end,
  ['9c3 /btw while Claude answers: its panel shows in the box, the conversation above it'] = function(t)
    setup(t)
    local slow = {}
    for i = 1, 30 do slow[i] = 'slow line ' .. i end
    fake.on('answer slowly', { { chunks = 60, pause = 150, text = table.concat(slow, '\n') } })
    fake.on('quick side', { { text = 'the quick side answer' } })
    feed('ianswer slowly<CR><Esc>')
    t.ok(h.shows('slow line 3', 10000), h.screen())
    feed('i/btw quick side<CR><Esc>')
    t.ok(h.shows('the quick side answer', 10000), h.screen())
    t.ok(vim.wait(3000, function()
      local top = vim.fn.getwininfo(session.box_win)[1].topline
      return (api.nvim_buf_get_lines(session.buf, top - 1, top, false)[1] or ''):find('/btw quick side', 1, true) ~= nil
    end, 50), 'the box does not start at the panel: '
      .. table.concat(api.nvim_buf_get_lines(session.buf, vim.fn.getwininfo(session.box_win)[1].topline - 1, -1, false), '\n'))
    t.ok(api.nvim_win_get_height(session.log_win) > 3, 'the conversation was squeezed')
    h.close_dialog()
    t.ok(h.shows('slow line 30', 20000), h.screen())
  end,
  ['9d files for $EDITOR open in a split'] = function(t)
    setup(t)
    local win = api.nvim_get_current_win()
    if #vim.api.nvim_list_uis() == 0 and vim.v.servername == '' then vim.fn.serverstart() end
    feed('i/keybindings <Esc>')
    feed('i<CR><Esc>')
    t.ok(vim.wait(8000, function() return vim.fn.expand('%:t') == 'keybindings.json' end, 50), vim.fn.expand('%'))
    t.eq(session.log_win and 3 or 2, #api.nvim_tabpage_list_wins(0))
    vim.cmd.quit()
    vim.wait(500, function() return api.nvim_get_current_win() == win end, 10) -- back in the box, not the log
    t.eq(win, api.nvim_get_current_win())
    t.ok(vim.wait(8000, function() return session.region ~= nil and not session.dialog end, 50), 'Claude is still waiting')
  end,
  ['9e /exit closes the buffer'] = function(t)
    setup(t)
    local buf, closed = session.buf, nil
    session.opts.on_close = function(_, empty) closed = { empty } end
    -- Claude emptied its prompt after the editor of the test before; the buffer follows once it settles
    t.ok(vim.wait(5000, function() return table.concat(session:region_lines(), '\n') == (claude_prompt() or '') end, 50),
      vim.inspect(session:region_lines()))
    feed('i/exit <Esc>')
    api.nvim_feedkeys(termcodes('i<CR><Esc>'), 'mx', false)
    -- Claude asks first while a command from an earlier test still runs
    if vim.wait(3000, function() return closed or session.dialog end, 50) and not closed then
      api.nvim_feedkeys(termcodes('i<CR><Esc>'), 'mx', false)
    end
    t.ok(vim.wait(8000, function() return closed end, 50), 'not closed' .. h.screen())
    t.eq(false, api.nvim_buf_is_valid(buf))
    session = nil
  end,
}
