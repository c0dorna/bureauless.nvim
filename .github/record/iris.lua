-- Iris effects on a Bureauless session, for the recordings that show them.
local n = require('iris.node')
require('iris').setup({
  fps = 30,
  pause_on_focus_lost = false,
  bindings = {
    -- the window without the focus is dimmed, unless it is the session's other window
    {
      when = function(s) return not s.focused and not (s.filetype == 'bureauless' and vim.bo.filetype == 'bureauless') end,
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
