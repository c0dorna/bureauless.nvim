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
local function title(path, size)
  local fd = io.open(path, 'rb')
  if not fd then return nil end
  local head = fd:read(HEAD) or ''
  fd:seek('set', math.max(0, size - TAIL))
  local tail = fd:read('*a') or ''
  fd:close()
  local prompt, name, ai = first_prompt(head), nil, nil
  for rec in records(tail, 'Title"') do name, ai = rec.customTitle or name, rec.aiTitle or ai end
  if prompt or size > HEAD or name and head:find('"uuid"', 1, true) then
    return name or ai or prompt or vim.fs.basename(path):sub(1, -7)
  end
end

--- @return { id: string, title: string }[]
function M.list()
  local d, out = dir(), {}
  for file, kind in vim.fs.dir(d) do
    local id = kind == 'file' and file:match('^(%x+%-[%x%-]+)%.jsonl$')
    local st = id and vim.uv.fs_stat(vim.fs.joinpath(d, file))
    if st then out[#out + 1] = { id = id, path = vim.fs.joinpath(d, file), size = st.size, at = st.mtime } end
  end
  table.sort(out, function(a, b) return a.at.sec > b.at.sec or a.at.sec == b.at.sec and a.at.nsec > b.at.nsec end)
  return vim.iter(out):map(function(s)
    local t = title(s.path, s.size)
    return t and { id = s.id, title = t } or nil
  end):totable()
end

--- The session id for a position (0 is the newest) or a title; anything else as given.
function M.resolve(arg)
  local list, n = M.list(), tonumber(arg:match('^%d+$'))
  if n then return list[n + 1] and list[n + 1].id or arg end
  for _, s in ipairs(list) do if s.title == arg then return s.id end end
  return arg
end

--- Completion of `:BL /resume <title>`: titles that start with what follows the command, each
--- from the word being typed on.
function M.complete(lead, line)
  local typed = line:match('^%s*%S+%s+%S+%s+(.*)$') or ''
  local out = {}
  for _, s in ipairs(M.list()) do
    if vim.startswith(s.title, typed) then out[#out + 1] = s.title:sub(#typed - #lead + 1) end
  end
  return out
end

return M
