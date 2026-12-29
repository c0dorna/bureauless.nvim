-- Iris effects on a Bureauless session, for the recordings that show them.
local n = require('iris.node')
require('iris').setup({
  fps = 30,
  pause_on_focus_lost = false,
  bindings = {
    -- a window without the focus is dimmed, unless it is one of the session's
    {
      when = require('iris').when.all_of('unfocused', require('iris').when.not_('filetype:bureauless')),
      target = 'window',
      graph = n.brightness({ factor = 0.5, color = n.saturation({ factor = 0.5 }) }),
    },
    -- a short flash on the session window that gets the focus
    {
      when = require('iris').when.all_of('focused', 'filetype:bureauless'),
      once = 0.15,
      target = 'window',
      graph = n.brightness({ factor = n.since({ from = 1.45, to = 1.0 }) }),
    },
    -- the focused window's frame breathes
    {
      when = 'always',
      target = 'group:bureauless_focus',
      graph = n.brightness({
        factor = n.math({ a = 0.8, b = n.math({ a = n.wave({ frequency = 0, speed = 0.35 }), b = 0.45, op = 'mul' }) }),
      }),
    },
  },
  groups = { bureauless_focus = { 'BureaulessFocus', 'BureaulessFocusLog' } },
})

-- the session defines its frame's highlights when it opens: Iris reads them again then
vim.api.nvim_create_autocmd('FileType', { pattern = 'bureauless', callback = function()
  vim.defer_fn(function() require('iris').refresh() end, 500)
end })
