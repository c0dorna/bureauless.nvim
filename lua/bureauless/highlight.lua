-- Turns terminal cell attributes into highlight groups, created once and reused.
local M = {}

local by_key, defs = {}, {}

local xterm16 = {
  '#000000', '#cd0000', '#00cd00', '#cdcd00', '#0000ee', '#cd00cd', '#00cdcd', '#e5e5e5',
  '#7f7f7f', '#ff0000', '#00ff00', '#ffff00', '#5c5cff', '#ff00ff', '#00ffff', '#ffffff',
}

local function resolve(c)
  if type(c) == 'number' then return vim.g['terminal_color_' .. c] or xterm16[c + 1] end
  return c
end

local function hex(n) return n and ('#%06x'):format(n) or nil end

local function blend(a, b)
  local function ch(s, i) return tonumber(s:sub(i, i + 1), 16) end
  local out = '#'
  for i = 2, 6, 2 do out = out .. ('%02x'):format(math.floor((ch(a, i) + ch(b, i)) / 2)) end
  return out
end

local function define(name, a)
  local normal = vim.api.nvim_get_hl(0, { name = 'Normal', link = false })
  local fg = resolve(a.fg)
  if a.dim then
    fg = blend(fg or hex(normal.fg) or '#d0d0d0', hex(normal.bg) or '#000000')
  end
  vim.api.nvim_set_hl(0, name, {
    fg = fg,
    bg = resolve(a.bg),
    ctermfg = type(a.fg) == 'number' and a.fg or nil,
    ctermbg = type(a.bg) == 'number' and a.bg or nil,
    bold = a.bold,
    italic = a.italic,
    underline = a.underline,
    reverse = a.reverse,
    strikethrough = a.strikethrough,
    default = false,
  })
end

--- @return string? group name, nil for default attributes
function M.group(a)
  if not (a.fg or a.bg or a.bold or a.italic or a.underline or a.reverse or a.strikethrough or a.dim) then
    return nil
  end
  local key = ('%s|%s|%s%s%s%s%s%s'):format(tostring(a.fg), tostring(a.bg), a.bold and 'b' or '',
    a.italic and 'i' or '', a.underline and 'u' or '', a.reverse and 'r' or '',
    a.strikethrough and 's' or '', a.dim and 'd' or '')
  local name = by_key[key]
  if not name then
    name = 'Bureauless' .. (#defs + 1)
    by_key[key] = name
    defs[#defs + 1] = { name, a }
    define(name, a)
  end
  return name
end

--- `BureaulessDim`, for what is not being worked on: Normal's color halfway to its background.
local function dim()
  local normal = vim.api.nvim_get_hl(0, { name = 'Normal', link = false })
  vim.api.nvim_set_hl(0, 'BureaulessDim', { fg = blend(hex(normal.fg) or '#d0d0d0', hex(normal.bg) or '#000000'),
    default = true })
end
dim()

--- Re-applies every group, e.g. after a colorscheme change.
function M.refresh()
  for _, d in ipairs(defs) do define(d[1], d[2]) end
  dim()
end

return M
