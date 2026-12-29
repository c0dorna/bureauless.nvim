# <M-r> searches the prompts sent before.
from rec import Scene

s = Scene('f-history', lua='history.lua', rows=18)
s.ready()
s.begin()
s.cap('<M-r>', 'Search earlier prompts'); s.press('M-r', 0.8)
s.type('retry', 0.1); s.pause(1)
s.cap('<Tab>', 'Take it into the prompt'); s.press('Tab', 1.4)
s.finish()
