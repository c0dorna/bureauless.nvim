-- Redraws that arrive in pieces, from a stand-in for Claude: a shell script that draws a
-- prompt box and a growing answer above it, pausing halfway through each frame.
local api = vim.api

local SCRIPT = [[
stty raw -echo
rule=$(printf '─%.0s' $(seq 60))
box() { printf '%s\r\n❯ draft\r\n%s\r\n  footer' "$rule" "$rule"; }
printf 'line 0\r\n'; box; printf '\033[2A\r\033[4C'
sleep 0.5
for i in $(seq 1 25); do
  printf '\033[?20'; sleep 0.01
  printf '26h\033[1A\r\033[Jline %d\r\n' $i
  sleep 0.03
  box; printf '\033[2A\r\033[4C'
  printf '\0337\033[2B\r  HALF\033[K\0338'; sleep 0.03 # complete box, unfinished footer
  printf '\0337\033[2B\r  footer\033[K\0338\033[?2026l'
  sleep 0.01
done
sleep 30
]]

return {
  ['half-drawn frames never reach the buffer'] = function(t)
    vim.o.columns, vim.o.lines = 60, 20
    require('bureauless').setup({ cmd = { 'sh', '-c', SCRIPT, 'sh' }, auto_insert = false })
    local s = require('bureauless').open()
    t.ok(vim.wait(3000, function() return s.region and s.shadow == 'draft' end, 10), 'no prompt box')
    api.nvim_win_set_cursor(0, { s.region.start + 1, 2 })
    local frames, last = 0, nil
    vim.wait(20000, function()
      local lines = api.nvim_buf_get_lines(s.buf, 0, -1, false)
      local text = table.concat(lines, '\n')
      if text ~= last then
        frames, last = frames + 1, text
        t.ok(not text:find('HALF', 1, true), 'half a frame was shown')
        t.ok(s.region, 'the prompt box vanished')
        t.eq('  footer', lines[#lines])
        t.eq('draft', lines[s.region.start + 1])
        t.eq({ s.region.start + 1, 2 }, api.nvim_win_get_cursor(0))
        t.eq(#lines, vim.fn.line('w$'), 'the window shows the end')
      end
      return text:find('line 25', 1, true) ~= nil
    end, 2)
    s:destroy()
    t.ok(frames > 15, 'only ' .. frames .. ' frames seen')
    t.ok(last:find('line 0\nline 1\nline 2\n', 1, true) and last:find('line 24\nline 25\n', 1, true), last)
  end,
}
