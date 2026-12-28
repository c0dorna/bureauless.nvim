-- $EDITOR for Claude: opens the file in the Neovim the plugin runs in, instead of one more
-- editor inside Claude's screen, where keys like <Esc> could not reach it.
--
-- Claude runs this file with `nvim -l`; that process only asks the outer Neovim to open the
-- file and waits until its window is closed, which tells Claude that editing is over.
local M = {}

--- Shell command for $EDITOR.
function M.command()
  local function quote(s) return s:find('[^%w%./_+-]') and vim.fn.shellescape(s) or s end
  return ('%s --clean --headless -l %s'):format(quote(vim.v.progpath),
    quote(vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p')))
end

--- Opens `file` in a split above the window of Claude's buffer (above both, when split).
--- Returns the file's buffer.
function M.open(claude, file)
  local s = require('bureauless.session').by_buf[claude]
  local win = s and (require('bureauless.panes').active(s) and s.log_win or s:win())
  if win then vim.api.nvim_set_current_win(win) end
  vim.cmd.stopinsert()
  vim.cmd('aboveleft split ' .. vim.fn.fnameescape(file))
  return vim.api.nvim_get_current_buf()
end

function M.is_open(buf) return #vim.fn.win_findbuf(buf) > 0 end

--- Runs in the process Claude started.
local function main(args)
  local ch = vim.fn.sockconnect('pipe', vim.env.NVIM or '', { rpc = true })
  local function ask(fn, ...)
    return vim.rpcrequest(ch, 'nvim_exec_lua', ("return require('bureauless.editor').%s(...)"):format(fn), { ... })
  end
  local buf = ask('open', tonumber(vim.env.BUREAULESS_BUF), vim.fn.fnamemodify(args[#args], ':p'))
  repeat
    vim.uv.sleep(100)
    local ok, open = pcall(ask, 'is_open', buf)
  until not ok or not open
end

if _G.arg and _G.arg[0] and _G.arg[0]:find('bureauless/editor%.lua$') then main(_G.arg) end

return M
