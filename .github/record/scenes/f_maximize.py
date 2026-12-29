# ctrl+g makes the prompt box take the whole session, and back.
from rec import Scene

s = Scene('f-maximize', lua='long.lua', rows=22)
s.ready()
s.type('explain the forecast module'); s.press('Enter', 0.2)
s.wait_for('That is the whole flow'); s.pause(1)
for i in range(1, 6):
    s.type(f'point {i} of a long prompt')
    if i < 5:
        s.press('C-j', 0.05)
s.begin()
s.pause(0.8)
s.cap('<C-g>', 'Maximize the prompt box'); s.press('C-g', 1.6)
s.cap('<C-g>', 'And back'); s.press('C-g', 1.4)
s.finish()
