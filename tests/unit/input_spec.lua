local input = require('bureauless.input')
local K = input.KEY

--- Simulates Claude's prompt editing (verified behavior: arrows cross lines,
--- backspace at offset 0 is a no-op, ctrl-j inserts a newline).
local function apply(text, cur, keys)
  local chars = input.chars(text)
  local i = 1
  while i <= #keys do
    if keys:find('^\27%[20[01]~', i) then i = i + 6 -- a paste: its text is typed below
    elseif keys:sub(i, i + 2) == K.left then cur = math.max(cur - 1, 0); i = i + 3
    elseif keys:sub(i, i + 2) == K.right then cur = math.min(cur + 1, #chars); i = i + 3
    elseif keys:sub(i, i) == K.backspace then
      if cur > 0 then table.remove(chars, cur); cur = cur - 1 end
      i = i + 1
    else
      local ch = keys:match('^[%z\1-\127\194-\244][\128-\191]*', i)
      table.insert(chars, cur + 1, ch)
      cur = cur + 1
      i = i + #ch
    end
  end
  return table.concat(chars), cur
end

return {
  ['plan: insert in the middle'] = function(t)
    local k = input.plan('hello world', 11, 'hello big world', 9)
    t.eq({ 'hello big world', 9 }, { apply('hello world', 11, k) })
  end,
  ['plan: delete across lines'] = function(t)
    local old, new = 'one\ntwo\nthree', 'one\nthree'
    local k = input.plan(old, 0, new, 4)
    t.eq({ new, 4 }, { apply(old, 0, k) })
  end,
  ['plan: multibyte characters'] = function(t)
    local old, new = 'café ☕', 'café au lait ☕'
    local k = input.plan(old, 2, new, input.len(new))
    t.eq({ new, input.len(new) }, { apply(old, 2, k) })
  end,
  ['plan: cursor move only'] = function(t)
    t.eq(K.left:rep(3), input.plan('abcdef', 6, 'abcdef', 3))
  end,
  ['plan: text goes as a paste only when it was pasted'] = function(t)
    local old, new, pasted = 'ab', 'a\none\ntwo\nb', function() return true end
    local k = input.plan(old, 1, new, 8, pasted)
    t.ok(k:find('^\27%[200~[^\27]+\27%[201~'), k)
    t.eq({ new, 8 }, { apply(old, 1, k) })
    t.eq(false, input.has_paste(input.plan(old, 1, new, 8)), 'many lines typed or edited at once')
    t.eq(false, input.has_paste(input.plan('', 0, ('x'):rep(17), 17)))
    local seen
    input.plan('a', 1, 'a' .. ('x'):rep(17), 18, function(text) seen = text end)
    t.eq(('x'):rep(17), seen, 'asked about the text put in')
    t.eq(false, input.has_paste(input.plan('ab', 1, 'a\nb', 2, pasted)), 'a line break on its own')
    t.eq(false, input.has_paste(input.plan('', 0, ('x'):rep(16), 16, pasted)))
    t.eq(false, input.may_fold(input.plan('', 0, 'one\ntwo', 7, pasted)))
    t.ok(input.may_fold(input.plan('', 0, 'one\ntwo\nthree', 13, pasted)))
    t.ok(input.may_fold(input.plan('', 0, ('x'):rep(801), 801, pasted)))
    t.eq(1, input.folds('a [Pasted text #2 +29 lines] [b]'))
  end,
  ['a placeholder for a paste is one character'] = function(t)
    local text = 'a [Pasted text #2 +29 lines]b[Image #1] [Pasted text #13][x]'
    t.eq({ 'a', ' ', '[Pasted text #2 +29 lines]', 'b', '[Image #1]', ' ', '[Pasted text #13]', '[', 'x', ']' }, input.chars(text))
    t.eq(10, input.len(text))
    local lines = { 'é [Pasted text #1]z' }
    t.eq(2, input.offset(lines, 0, 4)) -- inside the placeholder: before it
    t.eq(3, input.offset(lines, 0, 19))
    t.eq({ 0, 19 }, { input.position(lines, 3) })
    -- Backspace after a placeholder deletes all of it, as in Claude
    local k = input.plan('x[Pasted text #1]y', 2, 'xy', 1)
    t.eq(K.backspace, k)
    t.eq(2, input.screen_cursor('x[Pasted text #1]y', nil, 'x[Pasted text #1]'))
  end,
  ['tabs become blanks up to the next tab stop, the cursor kept on the same character'] = function(t)
    t.eq({ 'a   b\n    c', 5 }, { input.expand_tabs('a\tb\n\tc', 3, 4) })
    t.eq({ 'é   x', 5 }, { input.expand_tabs('é\tx', 3, 4) }) -- stops by width, the cursor in bytes
    t.eq({ 'no tabs', 2 }, { input.expand_tabs('no tabs', 2, 4) })
    t.eq({ '  x', nil }, { input.expand_tabs('\tx', nil, 2) })
  end,
  ['normal_motion: motions move a position in a text that is in no buffer'] = function(t)
    local m = input.normal_motion
    t.eq(0, m('one two', 4, '^'))
    t.eq(6, m('one two', 0, '$')) -- on the last character
    t.eq(7, m('one two', 6, 'l'), 'one more: past the end, as typing left it')
    t.eq(6, m('one two', 7, 'h'))
    t.eq(4, m('one two', 0, 'w'))
    t.eq(4, m('one two', 7, 'b'))
    t.eq(2, m('one two', 0, 'e'))
    t.eq(5, m('one two', 0, 'fw'))
    t.eq(4, m('one two', 0, 'tw'))
    t.eq(1, m('one two', 6, 'Fn'))
    t.eq(3, m('ab\ncd', 0, 'w'), 'w goes on to the next line')
    t.eq(3, m('ab\ncd', 5, '^'), 'line keys stay on their line')
    t.eq(0, m('', 0, 'w'))
    t.eq(2, m('é x', 0, 'w'), 'in characters')
  end,
  ['option_rows: a menu option, selected or not, with the rows its text goes on'] = function(t)
    local rows = { '3. not the menu', '  ❯ 1. Red', '    2. Blue', '    3. my long', '       answer', '', 'Enter to select' }
    t.eq({ 3, 4 }, { input.option_rows(rows, '3', 7, 1) })
    t.eq({ 1, 1 }, { input.option_rows(rows, '1', 7, 1) })
    t.eq({ 0, 0 }, { input.option_rows(rows, '3', 3) }, 'from the top without a start')
    t.eq({}, { input.option_rows(rows, '4', 7, 1) })
  end,
  ['mend: an edit inside a placeholder is made as Claude would'] = function(t)
    local P = '[Pasted text #1 +29 lines]'
    local old = 'a ' .. P .. ' b'
    -- typed into it: after it
    t.eq({ 'a ' .. P .. '!e b', 30 }, { input.mend(old, 'a [P!asted tex' .. 'et #1 +29 lines] b', 14) })
    -- part of it deleted or changed: all of it, keeping what was typed
    t.eq({ 'a  b', 2 }, { input.mend(old, 'a [asted text #1 +29 lines] b', 3) })
    t.eq({ 'a foo b', 5 }, { input.mend(old, 'a [foo text #1 +29 lines] b', 6) })
    -- deleted whole, or edited next to it: as it is
    t.eq({ 'a  b', 2 }, { input.mend(old, 'a  b', 2) })
    t.eq({ 'a ' .. P .. 'x b', 29 }, { input.mend(old, 'a ' .. P .. 'x b', 29) })
    t.eq({ 'ax' .. P .. ' b', 2 }, { input.mend(old, 'ax' .. P .. ' b', 2) })
    t.eq({ 'plain', 3 }, { input.mend('plan', 'plain', 3) })
  end,
  ['find_region: a box taller than the screen starts on the first row'] = function(t)
    local rule = ('─'):rep(40)
    local rows = { '  line 30', '  line 31', rule, '  ⏸ manual mode on' }
    t.eq(nil, input.find_region(rows, 1, 40))
    t.eq({ first = 0, last = 1, cut = true }, input.find_region(rows, 1, 40, true))
    t.eq({ first = 1, last = 1 }, input.find_region({ rule, '❯ x', rule }, 1, 40, true))
  end,
  ['plan: no change, no keys'] = function(t)
    t.eq('', input.plan('abc', 1, 'abc', 1))
  end,
  ['merge: what was typed meanwhile goes in at the cursor'] = function(t)
    t.eq({ 'old prompt and', 14 }, { input.merge('', ' and', 'old prompt', 10) })
    t.eq({ 'old prompt and', 12 }, { input.merge('', ' and', 'old prompt', 10, 2) })
    t.eq({ 'reXcalled', 3 }, { input.merge('draft', 'dXraft', 'recalled', 2) })
    t.eq({ 'recalled', 2 }, { input.merge('draft', 'drft', 'recalled', 2) })
  end,
  ['offset and position round-trip'] = function(t)
    local lines = { 'ab', 'cdé', '' }
    for _, rc in ipairs({ { 0, 0 }, { 0, 2 }, { 1, 0 }, { 1, 2 }, { 1, 4 }, { 2, 0 } }) do
      local off = input.offset(lines, rc[1], rc[2])
      t.eq(rc, { input.position(lines, off) })
    end
  end,
  ['find_region: between the rules around the cursor'] = function(t)
    local rule = ('─'):rep(40)
    local rows = { 'chat', 'more chat', rule, '❯ hello', '  world', rule, '  status' }
    t.eq({ first = 3, last = 4 }, input.find_region(rows, 3, 40))
    t.eq(nil, input.find_region(rows, 0, 40))
  end,
  ['find_region: short dashes are not rules'] = function(t)
    local rows = { '──', '❯ x', '──' }
    t.eq(nil, input.find_region(rows, 1, 40))
  end,
  ['find_region: the rule above the prompt box may carry the session title'] = function(t)
    local rule = ('─'):rep(40)
    for _, title in ipairs({ ' api ', ' a title that takes most of it ', ' 日本語 ' }) do
      local top = ('─'):rep(39 - vim.fn.strdisplaywidth(title)) .. title .. '─'
      t.eq({ first = 2, last = 2 }, input.find_region({ 'chat', top, '❯ hello', rule, '  status' }, 2, 40), title)
    end
    t.eq(nil, input.find_region({ '── note ──', '❯ x', rule }, 1, 40))
    t.eq(nil, input.find_region({ '  ★ Note ' .. ('─'):rep(31), '❯ x', rule }, 1, 40))
  end,
  ['a dialog above the title rule is not a prompt box'] = function(t)
    local rows = { ('─'):rep(40), '  Resume session', '  ⌕ zq', '  esc to clear', ('─'):rep(31) .. ' a title ─', '' }
    t.eq(nil, input.find_region(rows, 2, 40))
    t.eq('  Resume session', input.dialog_id(rows, 40))
    t.eq(nil, input.find_selected(rows, 40))
    rows[3] = '❯ 1. Yes'
    t.eq(2, input.find_selected(rows, 40))
  end,
  ['dialog_head: tells prompts with the same title apart, not steps within one'] = function(t)
    local R = ('─'):rep(20)
    local function head(cmd, sel)
      return input.dialog_head({ 'chat', R, ' Bash command', ' ' .. cmd, sel == 1 and ' ❯ 1. Yes' or '   1. Yes',
        sel == 2 and ' ❯ 2. No' or '   2. No', '' }, 20)
    end
    t.eq(head('ls', 1), head('ls', 2))
    t.ok(head('rm a1', 1) ~= head('rm a2', 1))
    t.ok(head('rm é', 1) ~= head('rm ü', 1))
    t.eq(nil, input.dialog_head({ R, ' Settings', ' ❯ Theme', '   Model' }, 20))
  end,
  ['read_text: newline vs soft wrap'] = function(t)
    t.eq('abc\ndef', input.read_text({ 'abc', 'def' }, 10))
    t.eq('123456789xyz', input.read_text({ '123456789', 'xyz' }, 10))
  end,
  ['plan: control characters are not typed as keys'] = function(t)
    t.eq('a\tb\nc', input.plan('', 0, 'a\27\tb\nc\3', 7):gsub(K.newline, '\n'):gsub('\27%[[CD]', ''):gsub('\27%[20[01]~', ''))
  end,
  ['dialog_id: a prompt box Claude keeps under a panel is not the panel'] = function(t)
    local R = ('─'):rep(20)
    local rows = { '❯ /usage', R, '  Settings  Usage', '  Session', '  ←/→ to switch · esc to close', R, '❯ ', R,
      '  ⏸ manual mode on · 2 shells', '      this command will move to the background' }
    t.eq('  Settings  Usage', input.dialog_id(rows, 20))
    t.eq({ '  Resume session', 1 }, { input.dialog_id({ R, '  Resume session', '  ❯ 1. one', '    2. two' }, 20) })
  end,
  ['dialog_id: title under the lowest rule, digits ignored'] = function(t)
    local R = ('─'):rep(20)
    t.eq('  Resume session ( of )', input.dialog_id({ 'x', R, '', '  Resume session (3 of 48)', '  ⌕' }, 20))
    t.eq(input.dialog_id({ R, 'Resume session (1 of 9)' }, 20), input.dialog_id({ R, 'Resume session (2 of 9)' }, 20))
    t.eq(nil, input.dialog_id({ 'no rule here' }, 20))
  end,
  ['read_text: words wrapped at the edge are joined with a space'] = function(t)
    -- width 20: rows hold 18 columns
    t.eq('aaaa bbbb cccc dddd eeee', input.read_text({ 'aaaa bbbb cccc', 'dddd eeee' }, 20))
    t.eq('aaaa\ndddd', input.read_text({ 'aaaa', 'dddd' }, 20))
    t.eq('aaaa bbbb cccc\n\ndddd', input.read_text({ 'aaaa bbbb cccc', '', 'dddd' }, 20))
    t.eq(('x'):rep(27), input.read_text({ ('x'):rep(17), ('x'):rep(10) }, 20))
  end,
  ['screen_cursor: the expected position wins where blanks are ambiguous'] = function(t)
    t.eq(6, input.screen_cursor('hello ', 6, 'hello'))
    t.eq(5, input.screen_cursor('hello world', 5, 'hello'))
    t.eq(6, input.screen_cursor('hello world', 6, 'hello'))
  end,
  ['screen_cursor: follows the screen where it disagrees'] = function(t)
    t.eq(3, input.screen_cursor('hello world', 11, 'hel'))
    t.eq(8, input.screen_cursor('hello world', nil, 'hello\nwo'))
    t.eq(6, input.screen_cursor('hello world', 11, 'hello '))
    t.eq(0, input.screen_cursor('hello', nil, ''))
  end,
  ['word motions stop where Claude stops'] = function(t)
    -- positions read from Claude Code's own cursor
    for text, want in pairs({
      ['first word then others'] = { { 5, 10, 15, 22 }, { 16, 11, 6, 0 } },
      ['a, b.c foo_bar-baz (x)  two'] = { { 1, 4, 6, 10, 14, 18, 21, 27 }, { 24, 20, 15, 11, 7, 5, 3, 0 } },
      ["don't ção/été 12.5 -> x"] = { { 3, 5, 9, 13, 16, 18, 23 }, { 22, 17, 14, 10, 6, 4, 0 } },
    }) do
      for i, to in ipairs({ 'word_end', 'word_start' }) do
        local at, got = i == 1 and 0 or input.len(text), {}
        for _ = 1, #want[i] do at = input.motion(text, at, to); got[#got + 1] = at end
        t.eq(want[i], got, text .. ' ' .. to)
        t.eq(at, input.motion(text, at, to), 'stays at the edge')
      end
    end
  end,
  ['line motions stay on their line'] = function(t)
    t.eq(4, input.motion('one\ntwo\nsix', 6, 'line_start'))
    t.eq(7, input.motion('one\ntwo\nsix', 5, 'line_end'))
    t.eq(7, input.motion('one\ntwo\nsix', 7, 'line_end'))
  end,
  ['a dialog taller than the screen keeps its identity while the selection moves'] = function(t)
    local function head(a, b) return input.dialog_head({ 'rm x', '', 'Proceed?', a .. ' 1. Yes', '     always', b .. ' 2. No' }, 40) end
    t.ok(head('❯', ' '))
    t.eq(head('❯', ' '), head(' ', '❯'))
    t.ok(head('❯', ' ') ~= input.dialog_head({ 'ls', '', 'Proceed?', '❯ 1. Yes', '  2. No' }, 40))
  end,
  ['only the key legend counts as a hint for esc'] = function(t)
    local rule = ('─'):rep(40)
    local function hints(rows) return input.esc_hints(rows, 40) end
    t.eq({ [6] = 25 }, hints({ 'esc to close', rule, ' Bash', '❯ 1. Yes', '', ' ↑/↓ to navigate · Esc to cancel' }))
    t.eq({}, hints({ rule, ' Bash command', '   esc to close', ' echo · esc to x', '', '❯ 1. Yes', '  2. No' }))
    t.eq({ [3] = 3, [5] = 7 }, hints({ rule, ' Scan', '  esc to close', '', ' a · esc to', ' close' }))
    t.eq({ [3] = 14 }, hints({ '╭───✕─╮', '│ esc today │', '│ enter · esc to close │', '╰─╯', rule, '❯ ', rule, ' ok' }))
    t.eq({}, hints({ 'chat', rule, '❯ esc to close', rule, '  press esc to go' }))
  end,
  ['the footer tells whether Claude works'] = function(t)
    local rule = ('─'):rep(40)
    local function busy(...) return input.footer_busy({ 'esc to interrupt', rule, '❯ 2 shells', rule, ... }, 2) end
    for _, row in ipairs({ ' ⏸ manual · esc to interrupt', ' ⏸ · 1 shell · ← for agents', ' ⏸ · 2 tasks · ↓ to manage' }) do
      t.eq(true, busy(row), row)
    end
    t.eq(true, busy('  ● main', '  ◯ general-purpose  Do it  3s'))
    t.eq(false, busy(' ⏸ manual mode on · ? for shortcuts', ' /tasks to see subagents'))
  end,
  ['dialog_rule: a panel without a border starts at the prompt it answers, as /btw'] = function(t)
    local R = ('─'):rep(20)
    t.eq(2, input.dialog_rule({ ' banner', '', '❯ /btw a', '', '  /btw a', '    * Answering…', '',
      '  c to copy · f to fork · esc to close' }, 20))
    -- while Claude is busy it keeps the prompt box drawn under the panel, which then starts at its
    -- question (the prompt it answers scrolled off, or is further up)
    t.eq(3, input.dialog_rule({ '❯ summarize it', '  Line 1', '✻ Sautéed for 7s', '  /btw b', '    Side answer',
      '  c to copy · f to fork · esc to close', R, '❯', R, '  ⏸ manual mode on' }, 20), 'busy')
    t.eq(1, input.dialog_rule({ '✻ Sautéed for 7s', '  /btw b', '    Side answer', '  esc to close', '',
      ('─'):rep(12) .. ' name ─', '❯', R }, 20), 'busy, a blank row, the prompt box titled with the session name')
    t.eq(1, input.dialog_rule({ 'x', R, '  Resume session', '  ❯ 1. one' }, 20), 'a border goes first')
    t.eq(nil, input.dialog_rule({ 'x', '  y' }, 20))
  end,
  ['a framed side chat (/btw with its own input) is a dialog, not the prompt'] = function(t)
    local W = 40
    local function framed(text) return '│ ' .. text .. (' '):rep(W - 3 - vim.fn.strdisplaywidth(text)) .. '│' end
    local R = ('─'):rep(W)
    local rows = { ' banner', '', '', '', '╭' .. ('─'):rep(W - 2) .. '╮', framed('❯ what is 2+2?'), framed(''),
      framed('● 1: Four'), framed(('─'):rep(W - 4)), framed('❯ Ask a side question ⏎'),
      framed('  esc to go back · ctrl+x x to close'), '╰' .. ('─'):rep(W - 2) .. '╯', '', R, '❯ ', R,
      '  ⏵⏵ auto mode on' }
    -- Claude's cursor is in the side chat's input, inside the frame
    t.eq(nil, input.find_region(rows, 9, W, true))
    t.eq(4, input.dialog_rule(rows, W))
    local id, row = input.dialog_id(rows, W)
    t.eq(5, row)
    t.ok(id:find('what is', 1, true), id)
  end,
}
