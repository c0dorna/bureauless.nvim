# Two windows on one buffer: the conversation and the prompt box, with a frame on the focused one.
from rec import Scene

s = Scene('f-panes', lua='long.lua', rows=22)
s.ready()
s.type('explain the forecast module'); s.press('Enter', 0.2)
s.wait_for('That is the whole flow'); s.pause(1)
s.press('Escape', 0.5)
s.begin()
s.cap('', 'The prompt box has the focus: a cyan frame'); s.pause(1.5)
s.cap('<C-w>k', 'The conversation: a yellow frame'); s.press('C-w', 0.1); s.press('k', 1.4)
s.cap('<C-w>j', 'Back to the prompt box'); s.press('C-w', 0.1); s.press('j', 1.2)
s.cap('k', 'A motion past the border crosses it too'); s.press('k', 0.4); s.press('k', 1)
s.cap('j', ''); s.press('j', 0.4); s.press('j', 1)
s.finish()
