-- A long answer to scroll through, and a slow one that streams while you read.
local fake = _G.demo.fake
local lines = { 'Here is how the forecast module fits together, step by step:', '' }
for i = 1, 40 do lines[#lines + 1] = ('%2d. Step %d of the request: check the cache, then ask the API for city data.'):format(i, i) end
lines[#lines + 1] = ''
lines[#lines + 1] = 'That is the whole flow.'
fake.on('explain', { { chunks = 30, pause = 20, text = table.concat(lines, '\n') } })
local slow = {}
for i = 1, 30 do slow[#slow + 1] = ('Line %d of a long reply that keeps coming while you read above.'):format(i) end
fake.on('summarize', { { chunks = 60, pause = 120, text = table.concat(slow, '\n') } })
