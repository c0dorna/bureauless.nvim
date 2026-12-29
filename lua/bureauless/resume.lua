-- The conversations `claude --resume` offers for the current folder, newest first, so `:BL /resume`
-- can take one by position or title.
local M = {}

-- The first prompt is near the start of a conversation's file, titles near its end: they are
-- added as it goes on, and the last one counts.
local HEAD, TAIL = 64 * 1024, 256 * 1024

local function dir()
  local root = require('bureauless.config').options.env.CLAUDE_CONFIG_DIR or vim.env.CLAUDE_CONFIG_DIR
    or vim.fs.joinpath(vim.uv.os_homedir(), '.claude')
  -- Claude names the folder after the real path, links resolved
  local cwd = vim.uv.fs_realpath(vim.fn.getcwd()) or vim.fn.getcwd()
  return vim.fs.joinpath(root, 'projects', (cwd:gsub('[^%w]', '-')))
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

--- Seconds between UTC and local time, for the times Claude writes in UTC.
function M.utc_offset()
  local now = os.time()
  return os.time(os.date('*t', now)) - os.time(os.date('!*t', now))
end

--- An ISO time Claude wrote ("2026-12-29T12:00:00.000Z") in seconds since the epoch.
local function epoch(iso)
  local y, mo, d, h, mi, sec = (iso or ''):match('^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)')
  if not y then return nil end
  return os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = sec, isdst = false }) + M.utc_offset()
end

--- When the user last typed a prompt among `chunk`'s records (not a tool's result, nor Claude's own).
local function last_prompt(chunk)
  local at
  for rec in records(chunk, '"user"') do
    local c = not rec.isMeta and rec.type == 'user' and type(rec.message) == 'table' and rec.message.content
    if type(c) == 'table' then c = vim.iter(c):find(function(b) return b.type == 'text' end) end
    at = c and epoch(rec.timestamp) or at
  end
  return at
end

--- `time` as a date and how long before `now` it was: "2026-12-29 14:03 · 2h ago".
function M.when(time, now)
  local ago = math.max(0, (now or os.time()) - time)
  local rel = ago < 60 and 'now' or ago < 3600 and ('%dm ago'):format(ago / 60)
    or ago < 86400 and ('%dh ago'):format(ago / 3600) or ('%dd ago'):format(ago / 86400)
  return os.date('%Y-%m-%d %H:%M', time) .. ' · ' .. rel
end

--- How the picker names a conversation: the name given to it, else the last title Claude gave it,
--- else its first prompt. Nil for one the picker leaves out: no prompt, no message under a name,
--- or started by a program through the SDK. Also the color `/color` gave it last, if any, and
--- when a prompt was last typed in it.
local function title(path, size)
  local fd = io.open(path, 'rb')
  if not fd then return nil end
  local head = fd:read(HEAD) or ''
  fd:seek('set', math.max(0, size - TAIL))
  local tail = fd:read('*a') or ''
  fd:close()
  local started = records(head, '"entrypoint"'):find(function(rec) return type(rec.entrypoint) == 'string' end)
  if started and started.entrypoint:find('^sdk') then return nil end
  local prompt, name, ai, color = first_prompt(head), nil, nil, nil
  for rec in records(tail, 'Title"') do name, ai = rec.customTitle or name, rec.aiTitle or ai end
  for rec in records(tail, '"agentColor"') do color = type(rec.agentColor) == 'string' and rec.agentColor or color end
  if prompt or size > HEAD or name and head:find('"uuid"', 1, true) then
    return name or ai or prompt or vim.fs.basename(path):sub(1, -7), color, last_prompt(tail)
  end
end

--- @return { id: string, title: string, color: string?, used: integer }[]
function M.list()
  local d, out = dir(), {}
  for file, kind in vim.fs.dir(d) do
    local id = kind == 'file' and file:match('^(%x+%-[%x%-]+)%.jsonl$')
    local st = id and vim.uv.fs_stat(vim.fs.joinpath(d, file))
    if st then out[#out + 1] = { id = id, path = vim.fs.joinpath(d, file), size = st.size, at = st.mtime } end
  end
  table.sort(out, function(a, b) return a.at.sec > b.at.sec or a.at.sec == b.at.sec and a.at.nsec > b.at.nsec end)
  return vim.iter(out):map(function(s)
    local t, color, used = title(s.path, s.size)
    return t and { id = s.id, title = t, color = color, used = used or s.at.sec } or nil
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
