# Quickstart: answer a permission prompt.
from rec import Scene

s = Scene('qs-permission', lua='permission.lua')
s.ready()
s.type('create the notes file'); s.press('Enter', 0.3)
s.wait_for('Do you want to proceed')
s.pause(1.3)
s.begin()
s.cap('', 'Claude asks before running a command'); s.pause(1.5)
s.cap('j k', 'Pick an option'); s.press('j', 0.6); s.press('k', 0.8)
s.cap('<CR>', 'Confirm'); s.press('Enter', 3)
s.finish()
