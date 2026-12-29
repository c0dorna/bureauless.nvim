# Moving between the session's windows and a file, with or without Iris (DEMO_IRIS).
import os
import sys
from rec import Scene

iris = len(sys.argv) > 1
s = Scene('f-focus-iris' if iris else 'f-focus', lua='long.lua', rows=24, file='src/api.lua',
          env={'DEMO_IRIS': '1'} if iris else None)
s.ready()
s.type('explain the forecast module'); s.press('Enter', 0.2)
s.wait_for('That is the whole flow'); s.pause(0.8)
s.press('Escape', 0.3)
s.keys(':'); s.type('vsplit src/api.lua', 0.01); s.press('Enter', 0.5)
s.press('C-w', 0.1); s.press('l', 0.8)
s.begin()
s.cap('', 'The prompt box has the focus'); s.pause(2)
s.cap('<C-w>k', 'The conversation'); s.press('C-w', 0.1); s.press('k', 2)
s.cap('<C-w>h', 'A file: the session keeps its look'); s.press('C-w', 0.1); s.press('h', 2)
s.cap('<C-w>l', 'Back to the session'); s.press('C-w', 0.1); s.press('l', 2.2)
s.finish()
