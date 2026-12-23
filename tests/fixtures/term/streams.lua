-- Byte streams both emulators must turn into the same screen, history and title.
-- `claude` is real Claude Code output (startup and one answer), read from claude.bin.
local dir = vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2))
local f = assert(io.open(dir .. '/claude.bin', 'rb'))
local claude = f:read('a')
f:close()

local lines = {}
for i = 1, 30 do lines[i] = ('row %02d \27[3%dmcolored\27[0m tail'):format(i, i % 8) end

return {
  colors = { rows = 6, cols = 40, data = '\27[31mred\27[0m \27[1;32mbold\27[0m \27[38;5;208m208\27[0m '
    .. '\27[38;5;245mgray\27[0m\r\n\27[48;2;10;20;30m rgb bg \27[0m \27[3mit\27[23m \27[4mun\27[24m '
    .. '\27[7mrev\27[27m \27[9mst\27[29m\r\n\27[44m\27[K\27[0mafter an erase with a background' },
  wide = { rows = 6, cols = 12, data = 'a界b─c 😀 x\r\nabcdefghijk界\r\n漢字漢字漢字漢\r\n⚠️ ✔️ 👍🏽 🇧🇷 👨‍👩‍👧 z' },
  dim = { rows = 6, cols = 40, data = '\27[2mTry "write a test"\27[22m\r\nnormal \27[2mdim\27[0m' },
  links = { rows = 6, cols = 40, data = 'see \27]8;;https://example.com/a\27\\the docs\27]8;;\27\\ and '
    .. '\27]8;id=1;https://example.com/b\7more\27]8;;\7 ok' },
  title = { rows = 6, cols = 40, data = '\27]0;first\7text\27]2;second ✳\27\\ more' },
  scroll = { rows = 6, cols = 40, data = table.concat(lines, '\r\n') },
  erase = { rows = 4, cols = 20, data = 'e1\r\ne2\r\ne3\r\ne4\r\ne5\r\ne6\27[3J\r\ne7\r\ne8' },
  claude = { rows = 22, cols = 80, data = claude },
}
