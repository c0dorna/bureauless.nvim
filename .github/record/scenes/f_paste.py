# A big paste folds into a placeholder; a small one stays text.
import subprocess
from rec import Scene

s = Scene('f-paste', rows=18)
s.ready()
big = '\n'.join(f'log line {i}: GET /forecast?city=Lima 503' for i in range(1, 121))
s.begin()
s.cap('', 'Paste 120 lines of a log: one placeholder'); s.pause(0.5)
subprocess.run(s.tmux + ['set-buffer', big]); s.run('paste-buffer', '-p', '-t', 'd'); s.pause(1.8)
s.cap('', 'Paste three lines: they stay text, editable'); s.pause(0.3)
subprocess.run(s.tmux + ['set-buffer', '\nwhy do these fail?\nonly for Lima\nsince Monday']); s.run('paste-buffer', '-p', '-t', 'd')
s.pause(2)
s.finish()
