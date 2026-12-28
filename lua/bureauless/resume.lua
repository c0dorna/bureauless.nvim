-- The conversations `claude --resume` offers for the current folder, newest first, so `:BL /resume`
-- can take one by position or title.
local M = {}

-- The first prompt is near the start of a conversation's file, titles near its end: they are
-- added as it goes on, and the last one counts.
local HEAD, TAIL = 64 * 1024, 256 * 1024

local function dir()
  local root = require('bureauless.config').options.env.CLAUDE_CONFIG_DIR or vim.env.CLAUDE_CONFIG_DIR
    or vim.fs.joinpath(vim.uv.os_homedir(), '.claude')
  return vim.fs.joinpath(root, 'projects', (vim.fn.getcwd():gsub('[^%w]', '-')))
end

--- Records of `chunk` (one JSON object per line) that contain `key`; a line cut at either
--- end does not decode and is skipped.
local function records(chunk, key)
  return vim.iter(chunk:gmatch('[^\n]+')):map(function(line)
    if not line:find(key, 1, true) then return nil end
    local ok, rec = pcall(vim.json.decode, line)
    return ok and type(rec) == 'table' and rec or nil
  end)
end

--- The first prompt typed, as the picker shows it: a command by its name.
local function first_prompt(head)
  return records(head, '"user"'):map(function(rec)
    local c = not rec.isMeta and rec.type == 'user' and type(rec.message) == 'table' and rec.message.content
    if type(c) == 'table' then c = (vim.iter(c):find(function(b) return b.type == 'text' end) or {}).text end
    if type(c) ~= 'string' then return nil end
    return vim.trim((c:match('<command%-name>(.-)</command%-name>') or c):gsub('%s+', ' '))
  end):find(function(p) return p ~= '' end)
end

--- How the picker names a conversation: the name given to it, else the last title Claude gave it,
--- else its first prompt. Nil for one the picker leaves out: no prompt, and no message under a name.
--- Also the color `/color` gave it last, if any.
local function title(path, size)
  local fd = io.open(path, 'rb')
  if not fd then return nil end
  local head = fd:read(HEAD) or ''
  fd:seek('set', math.max(0, size - TAIL))
  local tail = fd:read('*a') or ''
  fd:close()
  local prompt, name, ai, color = first_prompt(head), nil, nil, nil
  for rec in records(tail, 'Title"') do name, ai = rec.customTitle or name, rec.aiTitle or ai end
  for rec in records(tail, '"agentColor"') do color = type(rec.agentColor) == 'string' and rec.agentColor or color end
  if prompt or size > HEAD or name and head:find('"uuid"', 1, true) then
    return name or ai or prompt or vim.fs.basename(path):sub(1, -7), color
  end
end

--- @return { id: string, title: string, color: string? }[]
function M.list()
  local d, out = dir(), {}
  for file, kind in vim.fs.dir(d) do
    local id = kind == 'file' and file:match('^(%x+%-[%x%-]+)%.jsonl$')
    local st = id and vim.uv.fs_stat(vim.fs.joinpath(d, file))
    if st then out[#out + 1] = { id = id, path = vim.fs.joinpath(d, file), size = st.size, at = st.mtime } end
  end
  table.sort(out, function(a, b) return a.at.sec > b.at.sec or a.at.sec == b.at.sec and a.at.nsec > b.at.nsec end)
  return vim.iter(out):map(function(s)
    local t, color = title(s.path, s.size)
    return t and { id = s.id, title = t, color = color } or nil
  end):totable()
end

local ID = '%x+%-%x+%-%x+%-%x+%-%x+'

--- The session id for a position (0 is the newest), a title, or text with an id in it; anything
--- else as given.
function M.resolve(arg)
  local id = arg:match('%f[%x]' .. ID .. '%f[^%x%-]')
  if id then return id end
  local list, n = M.list(), tonumber(arg:match('^%d+$'))
  if n then return list[n + 1] and list[n + 1].id or arg end
  for _, s in ipairs(list) do if s.title == arg then return s.id end end
  return arg
end

--- What follows `/resume` or `/r` (first after the command name), or `--resume`, on a command
--- line; nil elsewhere.
function M.arg(line)
  local rest = line:match('^%s*%S+%s+(.*)$')
  return rest and (rest:match('^/resume%s+(.*)$') or rest:match('^/r%s+(.*)$') or rest:match('%-%-resume%s+(%S*)$'))
end

--- Conversations whose id starts with `typed`, or whose name has it (case ignored), newest first.
--- At most `max`.
function M.matches(typed, max)
  local want, out = typed:lower(), {}
  for _, s in ipairs(M.list()) do
    if max and #out >= max then break end
    if typed == '' or vim.startswith(s.id, typed) or s.title:lower():find(want, 1, true) then out[#out + 1] = s end
  end
  return out
end

--- Completion of `:BL /resume`: the ids of the conversations that match what follows it. The
--- command line's menu shows them, and `bureauless.cmdline` their names beside it.
function M.complete(_, line)
  local arg = M.arg(line)
  if not arg then return {} end
  local ok, cmdline = pcall(require, 'bureauless.cmdline')
  return vim.tbl_map(function(s) return s.id end, M.matches(vim.trim(arg), ok and cmdline.room() or nil))
end

return M
