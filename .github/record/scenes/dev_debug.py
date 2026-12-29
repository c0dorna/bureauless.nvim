# :BL /debug writes a report for a bug report, and says where.
from rec import Scene

s = Scene('dev-debug', lua='weather.lua', rows=20)
s.ready()
s.type('add retry to fetch_forecast'); s.press('Enter', 0.2)
s.wait_for('which city failed'); s.pause(1)
s.press('Escape', 0.4)
s.begin()
s.ex('BL /debug', 'Write a debug report', 2)
s.cap(':e', 'It is a text file in Neovim\'s state folder')
s.keys(':'); s.type('execute "edit" g:bureauless_last_debug', 0.03); s.press('Enter', 2.5)
s.finish()
