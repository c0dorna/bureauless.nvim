-- Prompts from earlier sessions in this project, for the history search.
dofile(vim.env.DEMO_ROOT .. '/.github/record/scenes/weather.lua')
local project, lines = vim.uv.fs_realpath(vim.fn.getcwd()), {}
for i, p in ipairs({ 'add retry to fetch_forecast', 'write tests for the retry loop', 'explain the cache layer' }) do
  lines[i] = vim.json.encode({ display = p, pastedContents = vim.empty_dict(), project = project,
    timestamp = (os.time() - (4 - i) * 3600) * 1000, sessionId = ('0000000%d-0000-4000-8000-000000000000'):format(i) })
end
vim.fn.writefile(lines, _G.demo.opts.env.CLAUDE_CONFIG_DIR .. '/history.jsonl')
