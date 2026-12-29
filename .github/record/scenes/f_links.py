# Links in the conversation open with Enter.
from rec import Scene

s = Scene('f-links', lua='misc.lua', rows=14)
s.ready()
s.type('where are the docs?'); s.press('Enter', 0.2)
s.wait_for('example.com'); s.pause(1)
s.press('Escape', 0.3); s.press('C-w', 0.1); s.press('k', 0.3)
s.begin()
s.cap('/example', 'Find the link'); s.keys('/'); s.pause(0.2); s.type('example', 0.06); s.press('Enter', 0.8)
s.cap('<CR>', 'Enter opens it in the browser'); s.press('Enter', 2)
s.finish()
