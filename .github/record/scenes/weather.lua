-- Answers about the weather project, shared by several scenes.
local fake = _G.demo.fake
fake.on('retry', { { chunks = 40, pause = 35, text = [[
I'll wrap the request in a retry loop with exponential backoff:

```lua
function M.fetch_forecast(city, tries)
  for attempt = 1, tries or 3 do
    local ok, res = pcall(http.get, '/forecast?city=' .. city)
    if ok then return res end
    vim.wait(100 * 2 ^ attempt) -- backoff: 200, 400, 800 ms
  end
  error('forecast unavailable for ' .. city)
end
```

Failed calls wait twice as long each time, and after the last attempt the
error says which city failed.]] } })
fake.on('jitter', { { chunks = 20, pause = 35, text = [[
Done: each wait now adds up to 50 ms of random jitter, so clients that failed
together do not all retry at the same moment.]] } })
