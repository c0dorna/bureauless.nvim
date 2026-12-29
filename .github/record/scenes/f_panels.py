# A command's panel takes keys at once.
from rec import Scene

s = Scene('f-panels', rows=22)
s.ready()
s.begin()
s.cap('/model <CR>', "Claude's commands open their panels"); s.type('/model', 0.08); s.pause(0.4); s.press('Enter', 1.5)
s.cap('j k', 'Pick in it'); s.press('j', 0.6); s.press('j', 0.6); s.press('k', 0.8)
s.cap('<C-c>', 'Close it'); s.press('C-c', 1.2)
s.finish()
