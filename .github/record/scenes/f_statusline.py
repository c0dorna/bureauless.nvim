# The status line: the session's name, and where it runs.
from rec import Scene

s = Scene('f-statusline', lua='weather.lua', rows=14)
s.ready()
s.still('f-statusline')
s.finish(gif=False)
