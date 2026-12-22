-- A tiny MCP server over stdio for the tests: one tool, nothing else. Run it with
--   nvim --headless --clean -l tests/fake_mcp.lua
-- Messages are JSON-RPC, one per line.
local function send(msg)
  msg.jsonrpc = '2.0'
  io.stdout:write(vim.json.encode(msg), '\n')
  io.stdout:flush()
end

local results = {
  initialize = function(p)
    return { protocolVersion = p.protocolVersion or '2025-06-18', capabilities = { tools = vim.empty_dict() },
      serverInfo = { name = 'fake', version = '1.0.0' } }
  end,
  ['tools/list'] = function()
    return { tools = { { name = 'echo', description = 'Says the text back',
      inputSchema = { type = 'object', properties = { text = { type = 'string' } } } } } }
  end,
  ['tools/call'] = function(p)
    return { content = { { type = 'text', text = (p.arguments or {}).text or '' } } }
  end,
  ping = function() return vim.empty_dict() end,
}

for line in io.stdin:lines() do
  local ok, msg = pcall(vim.json.decode, line)
  if ok and type(msg) == 'table' and msg.id ~= nil then -- notifications have no id and get no answer
    local f = results[msg.method]
    if f then
      send({ id = msg.id, result = f(msg.params or {}) })
    else
      send({ id = msg.id, error = { code = -32601, message = 'unknown method ' .. tostring(msg.method) } })
    end
  end
end
