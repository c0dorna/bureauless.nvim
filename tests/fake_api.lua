-- Stand-in for Anthropic's API on localhost, so tests can drive the real `claude`
-- without an account: what Claude "answers" is written in the test.
local uv = vim.uv
local M = { replies = {}, prompts = {} } -- `prompts`: every prompt Claude sent, in order

local KEY = 'sk-ant-fake-key-for-the-test-suite'

--- Answers the next prompts that contain `pattern` (plain text) with `blocks`: a list of
--- { text = '...', chunks = n?, pause = ms? } or { tool = 'Name', input = {...} }.
function M.on(pattern, blocks) table.insert(M.replies, 1, { pattern, blocks }) end

--- Text of the last user message, without tool results. Claude may add system messages
--- after it.
local function last_prompt(body)
  local msg = vim.iter(body.messages or {}):rev():find(function(m) return m.role == 'user' end) or {}
  if type(msg.content) == 'string' then return msg.content end
  local out = {}
  for _, b in ipairs(msg.content or {}) do
    out[#out + 1] = b.text
  end
  return table.concat(out, '\n')
end

local function blocks_for(body)
  local prompt = last_prompt(body)
  if body.tools and #body.tools > 0 then M.prompts[#M.prompts + 1] = prompt end
  for _, r in ipairs(body.tools and #body.tools > 0 and M.replies or {}) do
    if prompt:find(r[1], 1, true) then return r[2] end
  end
  return { { text = 'ok' } }
end

--- The answer as a list of { bytes, pause before them }.
local function stream(body)
  local out = {}
  local function event(type, data, pause)
    data.type = type
    out[#out + 1] = { ('event: %s\ndata: %s\n\n'):format(type, vim.json.encode(data)), pause or 0 }
  end
  local stop = 'end_turn'
  event('message_start', { message = { id = 'msg_' .. uv.hrtime(), type = 'message', role = 'assistant',
    model = body.model, content = {}, usage = { input_tokens = 1, output_tokens = 1 } } })
  for i, b in ipairs(blocks_for(body)) do
    local index = i - 1
    if b.tool then
      stop = 'tool_use'
      event('content_block_start', { index = index, content_block = { type = 'tool_use', id = 'toolu_' .. uv.hrtime(),
        name = b.tool, input = vim.empty_dict() } })
      event('content_block_delta', { index = index, delta = { type = 'input_json_delta',
        partial_json = vim.json.encode(b.input) } })
    else
      event('content_block_start', { index = index, content_block = { type = 'text', text = '' } })
      local size = math.ceil(#b.text / (b.chunks or 1))
      for at = 1, #b.text, size do
        event('content_block_delta', { index = index, delta = { type = 'text_delta',
          text = b.text:sub(at, at + size - 1) } }, b.pause)
      end
    end
    event('content_block_stop', { index = index })
  end
  event('message_delta', { delta = { stop_reason = stop }, usage = { output_tokens = 1 } })
  event('message_stop', {})
  return out
end

local function write_all(sock, parts, i)
  local part = parts[i]
  if sock:is_closing() then return end
  if not part then return sock:shutdown(function() if not sock:is_closing() then sock:close() end end) end
  local function go() if not sock:is_closing() then sock:write(part[1], function() write_all(sock, parts, i + 1) end) end end
  if part[2] == 0 then return go() end
  local timer = uv.new_timer()
  timer:start(part[2], 0, function() timer:close(); go() end)
end

local function answer(sock, method, path, body)
  if method == 'POST' and path:find('^/v1/messages') and not path:find('count_tokens', 1, true) then
    local ok, req = pcall(vim.json.decode, body)
    local parts = stream(ok and req or {})
    table.insert(parts, 1, { 'HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\nconnection: close\r\n\r\n', 0 })
    return write_all(sock, parts, 1)
  end
  local found = path:find('count_tokens', 1, true) or method == 'HEAD'
  local text = method == 'HEAD' and '' or found and '{"input_tokens":1}' or '{}'
  write_all(sock, { { ('HTTP/1.1 %s\r\ncontent-type: application/json\r\ncontent-length: %d\r\nconnection: close\r\n\r\n%s')
    :format(found and '200 OK' or '404 Not Found', #text, text), 0 } }, 1)
end

local function serve()
  local server = assert(uv.new_tcp())
  assert(server:bind('127.0.0.1', 0))
  assert(server:listen(64, function()
    local sock, data, done = uv.new_tcp(), '', false
    server:accept(sock)
    sock:read_start(function(err, chunk)
      if err or not chunk then return not sock:is_closing() and not done and sock:close() end
      if done then return end
      data = data .. chunk
      local head, body = data:match('^(.-)\r\n\r\n(.*)$')
      if not head or #body < tonumber(head:lower():match('content%-length: *(%d+)') or 0) then return end
      done = true
      local method, path = head:match('^(%S+) (%S+)')
      vim.schedule(function() answer(sock, method, path, body) end)
    end)
  end))
  return server:getsockname().port
end

--- Starts the server and returns the environment that makes `claude` use it, with a
--- configuration of its own: none of the machine's login, settings, hooks or sessions.
function M.env()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  vim.fn.writefile({ vim.json.encode({
    hasCompletedOnboarding = true,
    customApiKeyResponses = { approved = { KEY:sub(-20) }, rejected = {} },
    projects = { [uv.cwd()] = { hasTrustDialogAccepted = true } },
  }) }, dir .. '/.claude.json')
  return {
    CLAUDE_CONFIG_DIR = dir, ANTHROPIC_BASE_URL = 'http://127.0.0.1:' .. serve(), ANTHROPIC_API_KEY = KEY,
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = '1', DISABLE_AUTOUPDATER = '1',
    -- no display: Claude copies through the terminal, never to the machine's clipboard
    DISPLAY = '', WAYLAND_DISPLAY = '',
  }
end

return M
