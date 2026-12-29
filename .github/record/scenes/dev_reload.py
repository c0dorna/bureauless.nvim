# :BL /reload restarts the session on the plugin's code just loaded, on the same conversation.
from rec import Scene

s = Scene('dev-reload', lua='weather.lua', rows=20)
s.ready()
s.type('add retry to fetch_forecast'); s.press('Enter', 0.2)
s.wait_for('which city failed'); s.pause(1)
s.begin()
s.cap('', 'A prompt half typed'); s.type('now add jitter to'); s.pause(0.6)
s.cap('<Esc>', ''); s.press('Escape', 0.5)
s.ex('BL /reload', 'Reload the plugin and restart the session', 0.3)
s.wait_for('which city failed'); s.pause(1.5)
s.cap('A', 'Same conversation, back to typing'); s.press('A', 0.5); s.type(' each wait'); s.pause(1.2)
s.finish()
