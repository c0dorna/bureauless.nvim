# Motions stay in the window they are typed in.
from rec import Scene

s = Scene('f-contained', lua='long.lua', rows=22)
s.ready()
s.type('explain the forecast module'); s.press('Enter', 0.2)
s.wait_for('That is the whole flow'); s.pause(1)
s.type('first line of a draft'); s.press('C-j', 0.1); s.type('second line'); s.press('Escape', 0.3)
s.begin()
s.cap('gg G', 'In the prompt box: its first and last line'); s.press('g', 0.1); s.press('g', 0.8); s.press('G', 0.9)
s.cap('<C-w>k gg', 'In the conversation: its own top'); s.press('C-w', 0.1); s.press('k', 0.5); s.press('g', 0.1); s.press('g', 1)
s.cap('<C-d> <C-d>', 'Page keys scroll it without leaving'); s.press('C-d', 0.6); s.press('C-d', 1)
s.cap('V 6j', 'A selection stays in its window'); s.press('V', 0.3)
for _ in range(6):
    s.press('j', 0.12)
s.pause(1)
s.press('Escape', 0.5)
s.finish()
