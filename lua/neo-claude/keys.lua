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

local function encode_one(mods, name)
  local shift, alt, ctrl = mods:find('S') ~= nil, mods:find('[MA]') ~= nil, mods:find('C') ~= nil
  if name == 'Tab' and shift and not alt and not ctrl then return '\27[Z' end
  if csi_final[name] and (shift or alt or ctrl) then
    return ('\27[1;%d%s'):format(1 + (shift and 1 or 0) + (alt and 2 or 0) + (ctrl and 4 or 0), csi_final[name])
  end
  local base = named[name] or (vim.fn.strchars(name) == 1 and name) or nil
  if not base then return nil end
  if ctrl and #base == 1 then
    local b = base:lower():byte()
    if b >= 97 and b <= 122 then base = string.char(b - 96)
    elseif base == ' ' or base == '@' then base = '\0'
    elseif base == '[' then base = '\27'
    elseif base == '\\' then base = '\28'
    elseif base == ']' then base = '\29'
    elseif base == '^' then base = '\30'
    elseif base == '_' then base = '\31'
    else return nil end
  end
  if alt then base = '\27' .. base end
  return base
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
