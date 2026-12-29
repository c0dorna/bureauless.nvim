# One look with vim-airline, to show the status line there.
from rec import Scene

s = Scene('airline', lua='weather.lua', rows=16, env={'DEMO_AIRLINE': '1'})
s.ready()
s.type('add retry to fetch_forecast'); s.press('Enter', 0.2)
s.wait_for('which city failed'); s.pause(1)
s.press('Escape', 0.6)
s.still('airline')
s.finish(gif=False)
