-- Translates Neovim key notation into the bytes a terminal program expects.
local M = {}

local named = {
  CR = '\r', Enter = '\r', Return = '\r', Esc = '\27', Tab = '\t', BS = '\127', Space = ' ',
  Up = '\27[A', Down = '\27[B', Right = '\27[C', Left = '\27[D',
  Home = '\27[H', End = '\27[F', Del = '\27[3~', Insert = '\27[2~',
  PageUp = '\27[5~', PageDown = '\27[6~', Bslash = '\\', lt = '<', Bar = '|',
}

-- xterm modifier parameter: 1 + shift(1) + alt(2) + ctrl(4)
local csi_final = { Up = 'A', Down = 'B', Right = 'C', Left = 'D', Home = 'H', End = 'F' }

-- ctrl with a symbol: the control characters that are not ctrl+letter
local ctrl_char = { [' '] = '\0', ['@'] = '\0', ['['] = '\27', ['\\'] = '\28', [']'] = '\29', ['^'] = '\30',
  ['_'] = '\31' }

local function encode_one(mods, name)
  local shift, alt, ctrl = mods:find('S') ~= nil, mods:find('[MA]') ~= nil, mods:find('C') ~= nil
  if name == 'Tab' and shift and not alt and not ctrl then return '\27[Z' end
  if csi_final[name] and (shift or alt or ctrl) then
    return ('\27[1;%d%s'):format(1 + (shift and 1 or 0) + (alt and 2 or 0) + (ctrl and 4 or 0), csi_final[name])
  end
  local base = named[name] or (vim.fn.strchars(name) == 1 and name) or nil
  if not base then return nil end
  if ctrl and #base == 1 then
    base = base:lower():find('%l') and string.char(base:lower():byte() - 96) or ctrl_char[base]
    if not base then return nil end
  end
  return alt and '\27' .. base or base
end

--- @param lhs string Neovim key notation, e.g. "<M-p>", "<S-Tab>", "x", "<C-Home>"
--- @return string? bytes
function M.encode(lhs)
  local out = {}
  local i = 1
  while i <= #lhs do
    local inner = lhs:match('^<([^<>]+)>', i)
    if inner then
      local mods, name = '', inner
      while true do
        local m, rest = name:match('^([SCMAD])%-(.+)$')
        if not m then break end
        mods, name = mods .. m, rest
      end
      local enc = encode_one(mods, name)
      if not enc then return nil end
      out[#out + 1] = enc
      i = i + #inner + 2
    else
      local ch = lhs:sub(i):match('^[%z\1-\127\194-\244][\128-\191]*')
      out[#out + 1] = ch
      i = i + #ch
    end
  end
  return table.concat(out)
end

return M
