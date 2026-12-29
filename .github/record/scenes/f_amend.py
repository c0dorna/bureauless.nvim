# A permission prompt: Tab adds a note to the answer, edited like the prompt.
from rec import Scene

s = Scene('f-amend', lua='dialogs.lua', rows=24)
s.ready()
s.type('run the tests'); s.press('Enter', 0.2)
s.wait_for('Do you want to proceed'); s.pause(1.5)
s.begin()
s.cap('<Tab> i', 'Amend the answer: a type key starts typing'); s.press('Tab', 0.8); s.press('i', 0.4)
s.type('only the fast ones'); s.pause(0.6)
s.cap('<Esc> b ciw', 'Edit it with motions'); s.press('Escape', 0.4); s.press('Escape', 0.4); s.press('b', 0.4)
s.press('c', 0.1); s.press('i', 0.1); s.press('w', 0.3); s.type('unit'); s.pause(1.2)
s.finish()
