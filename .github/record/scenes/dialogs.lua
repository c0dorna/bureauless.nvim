-- A question with a free text option, and a command to approve.
local fake = _G.demo.fake
fake.on('which cache', { { tool = 'AskUserQuestion', input = { questions = { {
  question = 'Where should the forecast cache live?', header = 'Cache', multiSelect = false,
  options = { { label = 'Memory', description = 'Fast, gone on restart' },
    { label = 'Disk', description = 'Kept between runs' } } } } } } })
fake.on('run the tests', { { tool = 'Bash', input = { command = 'make test', description = 'Run the test suite' } } })
