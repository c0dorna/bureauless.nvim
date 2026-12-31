-- `:BL /resume` on the command line: the menu opens by itself and names each id beside it, in its
-- `/color`, with the current one marked. Runs in a second Neovim with a screen.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h:h')
local ID = { 'aaaaaaaa-0000-4000-8000-000000000001', 'bbbbbbbb-0000-4000-8000-000000000002' }

local function start(wildmode)
  local ch = vim.fn.jobstart({ vim.v.progpath, '--embed', '--clean' }, { rpc = true })
  local e = {}
  function e.lua(code, ...) return vim.rpcrequest(ch, 'nvim_exec_lua', code, { ... }) end
  function e.keys(k, ms) vim.rpcrequest(ch, 'nvim_input', k); vim.wait(ms or 150) end
  function e.stop() vim.fn.jobstop(ch) end
  vim.rpcrequest(ch, 'nvim_ui_attach', 100, 20, {})
  local config = vim.fn.tempname()
  e.lua([[
    local root, config, ids, wildmode = ...
    vim.opt.rtp:prepend(root)
    if wildmode ~= vim.NIL then vim.o.wildmode = wildmode end
    local dir = vim.fs.joinpath(config, 'projects', (vim.fn.getcwd():gsub('[^%w]', '-')))
    vim.fn.mkdir(dir, 'p')
    local names, colors = { 'Fix the parser', 'Tidy the panes' }, { 'purple' }
    for i, id in ipairs(ids) do
      local at = os.date('!%Y-%m-%dT%H:%M:%S.000Z', os.time() - i * 7200)
      local recs = { { type = 'user', message = { content = 'hi' }, timestamp = at },
        { type = 'custom-title', customTitle = names[i] } }
      if colors[i] then recs[#recs + 1] = { type = 'agent-color', agentColor = colors[i] } end
      local path = vim.fs.joinpath(dir, id .. '.jsonl')
      vim.fn.writefile(vim.tbl_map(vim.json.encode, recs), path)
      vim.uv.fs_utime(path, 1000 - i, 1000 - i)
    end
    require('bureauless').setup({ env = { CLAUDE_CONFIG_DIR = config } })
    vim.cmd.runtime('plugin/bureauless.lua')
  ]], root, config, ID, wildmode or vim.NIL)
  return e
end

--- The names window: its lines, and the highlight groups on each.
local NAMES = [[
  local ns = vim.api.nvim_get_namespaces()['bureauless.cmdline']
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= '' then
      local buf = vim.api.nvim_win_get_buf(win)
      local groups = {}
      -- by priority: the last one is drawn over the others
      local marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
      table.sort(marks, function(a, b) return (a[4].priority or 4096) < (b[4].priority or 4096) end)
      for _, m in ipairs(marks) do
        groups[m[2] + 1] = (groups[m[2] + 1] or '') .. m[4].hl_group .. ' '
      end
      return { lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false), groups = groups,
        pum = vim.fn.cmdcomplete_info().matches }
    end
  end
  return vim.NIL
]]

return {
  ['typing /resume opens the menu, with each id named beside it in its color'] = function(t)
    local e = start('longest:full,full')
    local ok, err = xpcall(function()
      e.keys(':BL /resume ', 300)
      local got = e.lua(NAMES)
      t.ok(got ~= vim.NIL, 'no names beside the menu')
      t.eq(ID, got.pum)
      local when = e.lua('local r = require("bureauless.resume"); return { r.when(os.time() - 7200), '
        .. 'r.when(os.time() - 14400) }')
      t.eq({ ' Fix the parser  ' .. when[1] .. ' ', ' Tidy the panes  ' .. when[2] .. ' ' }, got.lines)
      t.eq('Pmenu PmenuExtra BureaulessColorPurple ', got.groups[1], 'the color is drawn over the menu')
      t.eq('Pmenu PmenuExtra ', got.groups[2])
      e.keys('<Tab>', 300) -- the menu is open already: the first id
      got = e.lua(NAMES)
      t.eq('BL /resume ' .. ID[1], e.lua('return vim.fn.getcmdline()'))
      t.ok(got.groups[1]:find('PmenuSel', 1, true), vim.inspect(got.groups))
      e.keys('<Esc>', 200)
      t.eq(vim.NIL, e.lua(NAMES), 'the names stay after the command line')
      e.keys(':BL /resume Tidy<Tab>', 300) -- a part of the name
      t.eq('BL /resume ' .. ID[2], e.lua('return vim.fn.getcmdline()'))
    end, debug.traceback)
    e.stop()
    if not ok then error(err, 0) end
  end,
  ["with Neovim's own 'wildmode' the menu opens without taking an id, and puts it back after"] = function(t)
    local e = start()
    local ok, err = xpcall(function()
      e.keys(':BL /resume ', 300)
      t.ok(e.lua(NAMES) ~= vim.NIL, 'no menu')
      t.eq('BL /resume ', e.lua('return vim.fn.getcmdline()'), 'an id was taken before any key')
      e.keys('Tidy<Tab>', 300) -- what is typed narrows the list, not lengthens an id
      t.eq('BL /resume ' .. ID[2], e.lua('return vim.fn.getcmdline()'))
      e.keys('<Esc>', 200)
      t.eq('full', e.lua('return vim.o.wildmode'))
    end, debug.traceback)
    e.stop()
    if not ok then error(err, 0) end
  end,
  ['a key that closes the menu takes the names away with it'] = function(t)
    local e = start('longest:full,full')
    local ok, err = xpcall(function()
      for _, key in ipairs({ '<Down>', '<Up>' }) do
        e.keys(':BL /resume ', 300)
        t.ok(e.lua(NAMES) ~= vim.NIL, 'no names beside the menu')
        e.keys(key, 300)
        t.eq(true, vim.tbl_isempty(e.lua('return vim.fn.pum_getpos()')), key .. ' left the menu open')
        t.eq(vim.NIL, e.lua(NAMES), 'the names stay after ' .. key)
        e.keys('<Esc>', 200)
      end
    end, debug.traceback)
    e.stop()
    if not ok then error(err, 0) end
  end,
}
