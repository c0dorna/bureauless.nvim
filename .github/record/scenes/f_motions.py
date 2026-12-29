# The prompt edits like any text: motions, operators, undo.
from rec import Scene

s = Scene('f-motions', lua='weather.lua', rows=16)
s.ready()
s.type('add retry to the function in src/api.lua'); s.pause(0.4)
s.begin()
s.cap('<Esc> 0 4w', 'Normal mode, word motions'); s.press('Escape', 0.6); s.press('0', 0.4); s.press('4', 0.1); s.press('w', 0.8)
s.cap('ciw', 'Change a word'); s.press('c', 0.1); s.press('i', 0.1); s.press('w', 0.4); s.type('fetch_forecast'); s.press('Escape', 0.8)
s.cap('0 dw', 'Delete a word'); s.press('0', 0.4); s.press('d', 0.1); s.press('w', 0.8)
s.cap('u', 'Undo'); s.press('u', 1)
s.cap('o', 'A new line'); s.press('o', 0.4); s.type('keep the old signature'); s.press('Escape', 1.2)
s.finish()
