-- The session as two windows on its one buffer: the log above (the conversation, scrolled
-- freely) and the box below (from the prompt box's top border, or a dialog's, to the end,
-- always in view). Window keys (<C-w>j, <C-w>k) move between them; j and k past the edge
-- carry on in the other one; coming from any other window lands in the box.
local api = vim.api
local M = {}

local ns = api.nvim_create_namespace('bureauless_focus')
local MIN_LOG = 3 -- fewer rows than this for the log: one window, as without the split

api.nvim_set_hl(0, 'BureaulessFocus', { default = true, link = 'Special' })

--- The rows between the two take the buffer's background, not the status line's.
local function separator_colors()
  local bg = api.nvim_get_hl(0, { name = 'Normal', link = false }).bg
  local fg = api.nvim_get_hl(0, { name = 'BureaulessFocus', link = false }).fg
  api.nvim_set_hl(0, 'BureaulessSeparator', { bg = bg })
  api.nvim_set_hl(0, 'BureaulessFocusRule', { fg = fg, bg = bg })
end
separator_colors()
api.nvim_create_autocmd('ColorScheme', {
  group = api.nvim_create_augroup('bureauless.panes', {}), callback = separator_colors,
})

local function valid(win) return win and api.nvim_win_is_valid(win) end

--- Whether `s` shows as a pair right now.
function M.active(s) return valid(s.box_win) and valid(s.log_win) end

--- Height of the whole area: what the emulator is sized to.
function M.height(s)
  if not M.active(s) then return nil end
  return api.nvim_win_get_height(s.box_win) + api.nvim_win_get_height(s.log_win) + 1
end

local function separator(s)
  if not valid(s.log_win) then return end
  local focused = api.nvim_get_current_win() == s.log_win
  vim.wo[s.log_win].statusline = focused and '%#BureaulessFocusRule#%{repeat("─", winwidth(0))}'
    or '%#BureaulessSeparator# '
end

--- Marks the box's top border when the box has the focus.
local function mark(s)
  api.nvim_buf_clear_namespace(s.buf, ns, 0, -1)
  if s.box_top and api.nvim_get_current_win() == s.box_win then
    api.nvim_buf_set_extmark(s.buf, ns, s.box_top, 0, { line_hl_group = 'BureaulessFocus', priority = 200 })
  end
  separator(s)
end

--- Opens the log above the box, when there is room for both.
local function split(s)
  if not valid(s.box_win) or valid(s.log_win) or api.nvim_win_get_height(s.box_win) < MIN_LOG + 5 then return end
  s.log_win = api.nvim_open_win(s.buf, false, { split = 'above', win = s.box_win, height = MIN_LOG })
  s:setup_window(s.log_win)
  s.box_top = nil
end

--- Splits the session's window `win` into the pair; `win` becomes the box.
function M.attach(s, win)
  s.box_win = win
  split(s)
  local group = s.augroup
  api.nvim_create_autocmd('QuitPre', {
    group = group, callback = function()
      s.quitting = true
      vim.schedule(function() s.quitting = nil end)
    end,
  })
  api.nvim_create_autocmd('WinEnter', {
    group = group, callback = function()
      local cur, prev = api.nvim_get_current_win(), vim.fn.win_getid(vim.fn.winnr('#'))
      -- from another window the pair is one window: always the box
      if cur == s.log_win and prev ~= s.box_win and valid(s.box_win) then
        vim.schedule(function() if valid(s.box_win) then api.nvim_set_current_win(s.box_win) end end)
      end
      mark(s)
    end,
  })
  -- One closed closes both. When the other is the last window, :q goes on to quit Neovim
  -- (as from one window, Claude's work guards it); anything else leaves the pair as it was.
  api.nvim_create_autocmd('WinClosed', {
    group = group, callback = function(ev)
      local closed = tonumber(ev.match)
      if closed ~= s.box_win and closed ~= s.log_win then return end
      local other, quitting = closed == s.box_win and s.log_win or s.box_win, s.quitting
      s.box_win, s.log_win = other, nil
      vim.schedule(function()
        if not valid(other) or s.destroyed then return end
        if #api.nvim_list_wins() > 1 then return pcall(api.nvim_win_close, other, false) end
        if quitting then pcall(api.nvim_win_call, other, vim.cmd.quit) end
        split(s)
      end)
    end,
  })
  api.nvim_create_autocmd('CursorMoved', {
    group = group, buffer = s.buf, callback = function() M.cross(s) end,
  })
end

local function set_top(win, top)
  api.nvim_win_call(win, function() vim.fn.winrestview({ topline = top, skipcol = 0 }) end)
end

--- j, k or any motion past the edge between the two continues in the other window.
function M.cross(s)
  if not (M.active(s) and s.box_top) then return end
  local cur = api.nvim_get_current_win()
  local row = api.nvim_win_get_cursor(cur)[1] - 1
  local to
  if cur == s.log_win and row >= s.box_top then to = s.box_win
  elseif cur == s.box_win and row < s.box_top then to = s.log_win end
  if not to then return end
  local col = api.nvim_win_get_cursor(cur)[2]
  -- the window left keeps its view: its cursor back inside its own part
  api.nvim_win_set_cursor(cur, { cur == s.log_win and math.max(s.box_top, 1) or s.box_top + 1, 0 })
  if cur == s.box_win then M.pin(s) end
  api.nvim_win_set_cursor(to, { row + 1, col })
  api.nvim_set_current_win(to)
end

--- Top line that puts line `last` (1-based) on the last row of `win`.
local function top_for(win, last)
  local h, top = api.nvim_win_get_height(win), math.max(1, last - api.nvim_win_get_height(win) + 1)
  while top < last and api.nvim_win_text_height(win, { start_row = top - 1, end_row = last - 1 }).all > h do
    top = top + 1
  end
  return top
end

--- After a redraw: the box shows from `top` (0-based line) to the end, as tall as it needs
--- (scrolling within that when it cannot fit); the log never shows the box's lines, and keeps
--- following the end if it showed it. `first`: the box's first line the cursor may be on.
function M.layout(s, top, first)
  if not M.active(s) then return end
  local n = api.nvim_buf_line_count(s.buf)
  local follow = s.follow or not s.box_top or vim.fn.getwininfo(s.log_win)[1].botline >= s.box_top
  s.follow = nil
  top = math.min(top or s.box_top or n - 1, n - 1)
  s.box_top = top
  local total = M.height(s)
  local need = api.nvim_win_text_height(s.box_win, { start_row = top }).all
  -- a conversation shorter than the log leaves the box the rows it does not use (each line
  -- takes a row at least, so a long one is never measured)
  local log_need = top >= total and total
    or top > 0 and api.nvim_win_text_height(s.log_win, { start_row = 0, end_row = top - 1 }).all or 1
  local box_h = math.max(1, math.min(need, total - 1 - MIN_LOG), total - 1 - log_need)
  if api.nvim_win_get_height(s.box_win) ~= box_h then
    api.nvim_win_set_height(s.box_win, box_h)
  end
  s.box_fits = need <= box_h
  M.pin(s)
  local info = vim.fn.getwininfo(s.log_win)[1]
  if top == 0 then
    set_top(s.log_win, 1)
  elseif follow or info.botline > top then
    set_top(s.log_win, top_for(s.log_win, top))
  end
  -- each window's cursor stays in its own part, or entering it would carry on into the other
  if api.nvim_win_get_cursor(s.log_win)[1] > top then api.nvim_win_set_cursor(s.log_win, { math.max(top, 1), 0 }) end
  if api.nvim_win_get_cursor(s.box_win)[1] <= top then
    api.nvim_win_set_cursor(s.box_win, { math.min(first or top + 2, n), 0 })
  end
  mark(s)
end

--- After scrolling: the box stays on its lines, and the log may not scroll into them.
function M.pin(s)
  if not (M.active(s) and s.box_top) then return end
  local box_top = vim.fn.getwininfo(s.box_win)[1].topline
  if box_top < s.box_top + 1 or s.box_fits and box_top ~= s.box_top + 1 then set_top(s.box_win, s.box_top + 1) end
  if vim.fn.getwininfo(s.log_win)[1].botline > s.box_top and s.box_top > 0 then
    set_top(s.log_win, top_for(s.log_win, s.box_top))
  end
end

--- Back to the box's window alone, for closing.
function M.detach(s)
  if valid(s.log_win) and #api.nvim_tabpage_list_wins(0) > 1 then
    local log = s.log_win
    s.log_win = nil
    pcall(api.nvim_win_close, log, true)
  end
  s.log_win = nil
end

return M
