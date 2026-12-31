-- `:BL /resume` on the command line. Neovim's completion menu lists the conversations' ids; a
-- window beside it names each one, in the color `/color` gave it, and marks the one selected or
-- typed. The menu opens by itself as soon as the command is typed.
local M = {}
local api = vim.api
local resume = require('bureauless.resume')

local ns = api.nvim_create_namespace('bureauless.cmdline')
-- `/color` names, close to how Claude draws them
local COLORS = { red = '#e06c75', orange = '#e5a050', yellow = '#e5c07b', green = '#98c379', cyan = '#56b6c2',
  blue = '#61afef', purple = '#c678dd', pink = '#f0a0c8' }

local list, buf, win -- the conversations are read once per command line
local wildmode -- the user's 'wildmode', while the menu opens without taking an id

local function group(color) return 'BureaulessColor' .. color:gsub('^%l', string.upper) end

--- How many ids the menu shows without scrolling: the names beside it go row by row.
function M.room()
  local rows = vim.o.lines - vim.o.cmdheight - 1
  return math.max(1, vim.o.pumheight > 0 and math.min(vim.o.pumheight, rows) or rows)
end

local function close()
  vim.on_key(nil, ns)
  if win and api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
  win = nil
end

--- Shows the names beside the menu, or takes them away when it is gone.
function M.update()
  local arg = resume.arg(vim.fn.getcmdline())
  local pos = vim.fn.pum_getpos()
  if not arg or vim.tbl_isempty(pos) then return close() end
  local info = vim.fn.cmdcomplete_info()
  list = list or resume.list()
  local by_id = {}
  for _, s in ipairs(list) do by_id[s.id] = s end
  -- each name, then when a prompt was last typed in it, in a column of their own
  local lines, width, names = {}, 1, 0
  for _, id in ipairs(info.matches or {}) do
    names = math.max(names, vim.fn.strdisplaywidth((by_id[id] or {}).title or ''))
  end
  for i, id in ipairs(info.matches or {}) do
    local s = by_id[id] or { title = '' }
    lines[i] = ' ' .. s.title .. (' '):rep(names - vim.fn.strdisplaywidth(s.title))
      .. (s.used and '  ' .. resume.when(s.used) or '') .. ' '
    width = math.max(width, vim.fn.strdisplaywidth(lines[i]))
  end
  if #lines == 0 then return close() end
  if not (buf and api.nvim_buf_is_valid(buf)) then buf = api.nvim_create_buf(false, true) end
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local typed = vim.trim(arg)
  for i, id in ipairs(info.matches) do
    local s = by_id[id] or {}
    local current = info.selected == i - 1 or info.selected < 0 and (id == typed or s.title == typed)
    -- the menu's colors first, the name's own over them
    api.nvim_buf_set_extmark(buf, ns, i - 1, 0,
      { end_row = i, hl_eol = true, priority = 100, hl_group = current and 'PmenuSel' or 'Pmenu' })
    local title = 1 + #(s.title or '')
    if s.used then
      api.nvim_buf_set_extmark(buf, ns, i - 1, title,
        { end_col = #lines[i], priority = 150, hl_group = current and 'PmenuExtraSel' or 'PmenuExtra' })
    end
    if s.color and COLORS[s.color] then
      api.nvim_set_hl(0, group(s.color), { fg = COLORS[s.color], default = true })
      api.nvim_buf_set_extmark(buf, ns, i - 1, 1, { end_col = title, priority = 200, hl_group = group(s.color) })
    end
  end
  local col = pos.col + pos.width + (pos.scrollbar and 1 or 0)
  local cfg = { relative = 'editor', row = pos.row, col = col, height = math.min(#lines, pos.height),
    width = math.min(width, math.max(1, vim.o.columns - col)), style = 'minimal', focusable = false, zindex = 300 }
  if win and api.nvim_win_is_valid(win) then
    api.nvim_win_set_config(win, cfg)
  else
    win = api.nvim_open_win(buf, false, vim.tbl_extend('force', cfg, { noautocmd = true }))
    vim.wo[win].winhighlight = 'Normal:Pmenu'
    -- keys like <Down> or <Up> close the menu without changing the command line: after any key,
    -- the names follow the menu, or go with it
    vim.on_key(function() vim.schedule(M.update) end, ns)
  end
  vim.cmd.redraw()
end

function M.on_changed()
  local arg = resume.arg(vim.fn.getcmdline())
  if not arg then return close() end
  -- The menu opens by itself once the command is typed. Not while a filter is typed after it:
  -- with 'wildmode' "longest" the only match would take the place of the typed word.
  -- only the menu that opens by itself selects nothing: <Tab> does what the user set again
  if arg ~= '' and wildmode then vim.o.wildmode, wildmode = wildmode, nil end
  if arg == '' and vim.fn.wildmenumode() == 0 then
    -- with "full" first (Neovim's own) opening the menu would put the first id on the line, and
    -- what is typed after would go after it instead of narrowing the list
    local first = vim.o.wildmode:match('^[^,]*')
    if not wildmode and not first:find('noselect') and not first:find('longest') then
      wildmode = vim.o.wildmode
      vim.o.wildmode = 'noselect:' .. vim.o.wildmode
    end
    vim.fn.wildtrigger()
  end
  vim.schedule(M.update)
end

function M.on_leave()
  close()
  list = nil
  if wildmode then vim.o.wildmode, wildmode = wildmode, nil end
end

return M
