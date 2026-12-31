-- Minimal test runner, no dependencies. Usage:
--   nvim --headless --clean -l tests/run.lua [unit|integration|<file>...]
-- Each spec file returns a table of { ["name"] = function(t) ... end }.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')

-- `nvim -l` runs a script while Neovim is still starting, and then setting 'lines' changes
-- the number but not the screen: windows laid out for the new size are drawn past its end
-- (an assertion in builds that check, out of bounds in the others). So the tests run in a
-- second Neovim, started once that one's startup is over, its output passed through.
if not vim.env.BUREAULESS_TEST_ARGS then
  vim.env.BUREAULESS_TEST_ARGS = vim.json.encode({ unpack(_G.arg or {}) })
  local code
  vim.uv.spawn(vim.v.progpath, {
    args = { '--headless', '--clean', '-c', 'luafile ' .. vim.fn.fnameescape(root .. '/tests/run.lua') },
    stdio = { 0, 1, 2 },
  }, function(c) code = c end)
  vim.wait(4 * 3600 * 1000, function() return code ~= nil end, 50)
  os.exit(code or 1)
end
_G.arg = vim.json.decode(vim.env.BUREAULESS_TEST_ARGS)
vim.opt.rtp:prepend(root)
package.path = root .. '/lua/?.lua;' .. root .. '/lua/?/init.lua;' .. package.path
-- A clipboard of the tests' own: nothing they do reaches the machine's. Specs that check
-- copies set theirs.
local clip = {}
vim.g.clipboard = { name = 'tests',
  copy = { ['+'] = function(l) clip['+'] = l end, ['*'] = function(l) clip['*'] = l end },
  paste = { ['+'] = function() return clip['+'] or {} end, ['*'] = function() return clip['*'] or {} end } }

local t = {}
function t.eq(expected, actual, msg)
  if not vim.deep_equal(expected, actual) then
    error(('%sexpected %s, got %s'):format(msg and (msg .. ': ') or '', vim.inspect(expected), vim.inspect(actual)), 2)
  end
end
function t.ok(v, msg) if not v then error(msg or 'expected truthy value', 2) end end
function t.skip(why) error({ skip = why }, 0) end

local targets = _G.arg and #_G.arg > 0 and _G.arg or { 'unit' }
local files = {}
for _, a in ipairs(targets) do
  if a == 'unit' or a == 'integration' then
    vim.list_extend(files, vim.fn.glob(root .. '/tests/' .. a .. '/*_spec.lua', false, true))
  else
    files[#files + 1] = a
  end
end

local passed, failed, skipped = 0, 0, 0
for _, file in ipairs(files) do
  local specs = dofile(file)
  local names = vim.tbl_keys(specs)
  table.sort(names)
  for _, name in ipairs(names) do
    local ok, err = xpcall(specs[name], function(e)
      if type(e) == 'table' and e.skip then return e end
      return debug.traceback(tostring(e), 2)
    end, t)
    local label = vim.fn.fnamemodify(file, ':t:r') .. ' :: ' .. name
    if ok then
      passed = passed + 1
      io.stdout:write('ok    ' .. label .. '\n')
    elseif type(err) == 'table' then
      skipped = skipped + 1
      io.stdout:write('skip  ' .. label .. ' (' .. err.skip .. ')\n')
    else
      failed = failed + 1
      io.stdout:write('FAIL  ' .. label .. '\n' .. err .. '\n')
    end
  end
end
io.stdout:write(('\n%d passed, %d failed, %d skipped\n'):format(passed, failed, skipped))
-- cquit, unlike os.exit, removes the temp dir holding the configs the tests made
vim.cmd.cquit(failed == 0 and 0 or 1)
