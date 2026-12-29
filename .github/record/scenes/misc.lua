-- A link in an answer; opening it is shown instead of starting a browser.
local fake = _G.demo.fake
fake.on('docs', { { chunks = 6, pause = 40, text = 'The retry policy is described here: https://example.com/docs/retry' } })
vim.ui.open = function(url) vim.notify('Opening ' .. url) return {}, nil end
