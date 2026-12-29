# Quickstart: type a prompt and send it.
from rec import Scene

s = Scene('qs-prompt', lua='weather.lua')
s.ready()
s.begin()
s.cap('', 'Type the prompt'); s.pause(0.4)
s.type('add retry to fetch_forecast'); s.pause(0.5)
s.cap('<CR>', 'Send it'); s.press('Enter', 6)
s.cap('', 'The answer streams into the buffer'); s.pause(1)
s.finish()
