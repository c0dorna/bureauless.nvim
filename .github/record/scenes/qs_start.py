# Quickstart: `:BL` in a window turns it into a Claude Code session.
from rec import Scene

s = Scene('qs-start', start=False, file='src/api.lua')
s.wait_for('fetch_forecast')
s.pause(0.5)
s.begin()
s.pause(1)
s.ex('BL', 'Start Claude Code in this window', 0.5)
s.wait_for('❯')
s.cap('', 'Conversation above, prompt box below, already in insert mode')
s.pause(2.5)
s.finish()
