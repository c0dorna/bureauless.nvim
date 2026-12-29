# Quickstart: read the conversation like any buffer, then go back to typing.
from rec import Scene

s = Scene('qs-browse', lua='weather.lua')
s.ready()
s.type('add retry to fetch_forecast'); s.press('Enter', 0.2)
s.wait_for('which city failed'); s.pause(1.5)
s.begin()
s.cap('<Esc>', 'Normal mode'); s.press('Escape', 0.8)
s.cap('<C-w>k', 'Up to the conversation'); s.press('C-w', 0.1); s.press('k', 1)
s.cap('/pcall', 'Search it'); s.keys('/'); s.pause(0.2); s.type('pcall', 0.08); s.press('Enter', 1)
s.cap('yy', 'Yank a line'); s.press('y', 0.1); s.press('y', 1)
s.cap('i', 'Type: back in the prompt box'); s.press('i', 0.6); s.type('also log each retry'); s.pause(1.2)
s.finish()
