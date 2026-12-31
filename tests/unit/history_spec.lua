-- The conversation history, from a stand-in for Claude: a shell script that prints colored,
-- linked lines until they scroll off, then draws a prompt box below them.
local api = vim.api

local SCRIPT = [[
stty raw -echo
rule=$(printf '─%.0s' $(seq 60))
i=0
while [ $i -lt "$1" ]; do
  i=$((i+1))
  printf '\033[1;31mred\033[0m %d \033]8;;https://x.y/%d\033\\link\033]8;;\033\\\r\n' $i $i
done
printf '%s\r\n❯ \r\n%s\r\n  footer\033[2A\r\033[2C' "$rule" "$rule"
sleep 30
]]

local function open(t, n)
  vim.o.columns, vim.o.lines = 60, 20
  -- no insert mode at start: its keys would wait for the next test run in this Neovim
  require('bureauless').setup({ cmd = { 'sh', '-c', SCRIPT, 'sh', tostring(n) }, auto_insert = false })
  local s = require('bureauless').open()
  t.ok(vim.wait(10000, function() return s.region ~= nil and s.hist_n >= n - 20 end, 20), 'no history')
  return s
end

--- Highlight and link extmarks of a buffer row, as { start, end, bold, fg, url }.
local function marks(buf, row)
  local out = {}
  for _, m in ipairs(api.nvim_buf_get_extmarks(buf, -1, { row, 0 }, { row, -1 }, { details = true })) do
    local d = m[4]
    if d.hl_group then
      local hl = api.nvim_get_hl(0, { name = d.hl_group, link = false })
      out[#out + 1] = { m[3], d.end_col, hl.bold or false, hl.fg ~= nil }
    elseif d.url then
      out[#out + 1] = { m[3], d.end_col, d.url }
    end
  end
  table.sort(out, function(a, b) return a[1] < b[1] or a[1] == b[1] and #a > #b end)
  return out
end

-- As Claude when what it draws gets shorter again: lines that scrolled off first, then a jump to
-- the top, every row erased and all of it drawn again from its first line.
local REPAINT = [[
stty raw -echo
rows=$(stty size | cut -d' ' -f1)
rule=$(printf '─%.0s' $(seq 60))
box() { printf '%s\r\n❯ \r\n%s\r\n  footer\033[2A\r\033[2C' "$rule" "$rule"; }
for i in $(seq 1 "$rows"); do printf 'line %d\r\n' $i; done
box
sleep 0.5
printf '\033[H'
for i in $(seq 1 "$rows"); do printf '\033[2K\033[1B'; done
printf '\033[H'
for i in $(seq 1 $((rows - 5))); do printf 'line %d\r\n' $i; done
box
sleep 30
]]

return {
  ['a repaint from the top leaves what had scrolled off once in the history'] = function(t)
    vim.o.columns, vim.o.lines = 60, 20
    vim.cmd('silent! only | enew') -- the windows an earlier test left
    require('bureauless').setup({ cmd = { 'sh', '-c', REPAINT }, auto_insert = false, split = false })
    local s = require('bureauless').open()
    local function count(text)
      local n = 0
      for _, l in ipairs(api.nvim_buf_get_lines(s.buf, 0, s.region and s.region.start or -1, false)) do
        if l == text then n = n + 1 end
      end
      return n
    end
    local last = 'line ' .. (s.vt.rows - 5)
    t.ok(vim.wait(5000, function() return s.region ~= nil and s.hist_n > 0 and count(last) > 0 end, 20), 'no repaint')
    vim.wait(800)
    for i = 1, s.vt.rows - 5 do t.eq(1, count('line ' .. i), 'line ' .. i) end
    s:destroy()
  end,
  ['history lines keep their colors and links after an edit runs into them'] = function(t)
    local s = open(t, 40)
    local before = { lines = api.nvim_buf_get_lines(s.buf, 0, -1, false), first = marks(s.buf, 0), last = marks(s.buf, s.hist_n - 1) }
    t.eq({ { 0, 3, true, true }, { 6, 10, 'https://x.y/1' } }, before.first)
    vim.bo[s.buf].modifiable = true
    api.nvim_buf_set_lines(s.buf, 0, s.region.start + 1, false, {}) -- as `dgg` from the prompt
    t.ok(vim.wait(3000, function()
      return vim.deep_equal(before.lines, api.nvim_buf_get_lines(s.buf, 0, -1, false))
    end, 20), 'the conversation was not put back')
    t.eq(before.first, marks(s.buf, 0))
    t.eq(before.last, marks(s.buf, s.hist_n - 1))
    s:destroy()
  end,
  ['a long history stays small in memory'] = function(t)
    collectgarbage('collect')
    local before = collectgarbage('count')
    local s = open(t, 5000)
    collectgarbage('collect')
    local per_line = (collectgarbage('count') - before) * 1024 / s.hist_n
    s:destroy()
    t.ok(per_line < 1024, ('%d bytes per history line'):format(per_line))
  end,
}
