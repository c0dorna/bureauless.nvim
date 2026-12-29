# Quickstart: end the session; the window goes back to what it showed.
from rec import Scene

s = Scene('qs-close', start=False, file='src/api.lua')
s.wait_for('fetch_forecast')
s.keys(':'); s.type('BL', 0.01); s.press('Enter', 0.2)
s.ready()
s.press('Escape', 0.3)
s.begin()
s.pause(0.8)
s.ex('BL /close', 'End Claude, back to the file', 2)
s.finish()
