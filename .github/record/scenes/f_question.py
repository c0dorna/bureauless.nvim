# A question from Claude: j and k pick, the free text option keeps a cursor of its own.
from rec import Scene

s = Scene('f-question', lua='dialogs.lua', rows=24)
s.ready()
s.type('which cache should we use?'); s.press('Enter', 0.2)
s.wait_for('Where should the forecast cache live'); s.pause(1.5)
s.begin()
s.cap('j k', 'Pick with j and k, nothing typed by accident'); s.press('j', 0.6); s.press('k', 0.6); s.press('j', 0.5)
s.cap('j', 'On the free text option, a moment later typing starts'); s.press('j', 1.6)
s.type('Redis, shared by workers'); s.pause(0.6)
s.cap('<Esc>', 'Back to picking: the text is dimmed, its cursor kept'); s.press('Escape', 1.2)
s.cap('^', 'Motions move that cursor'); s.press('^', 0.9)
s.cap('i', 'And typing starts there; the other options dim'); s.press('i', 0.5); s.type('Use '); s.pause(1.4)
s.finish()
