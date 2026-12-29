# Scrolled up, the conversation stays put while the answer streams; the prompt stays in view.
from rec import Scene

s = Scene('f-scroll', lua='long.lua', rows=22)
s.ready()
s.type('explain the forecast module'); s.press('Enter', 0.2)
s.wait_for('That is the whole flow'); s.pause(1)
s.type('summarize it'); s.press('Enter', 0.4)
s.press('Escape', 0.2)
s.begin()
s.cap('<C-w>k <C-u>', 'Scroll up while the answer comes'); s.press('C-w', 0.1); s.press('k', 0.4); s.press('C-u', 0.6); s.press('C-u', 1)
s.cap('', 'The view stays where you are; the prompt box stays in view'); s.pause(3)
s.cap('G', 'G: back to the end, following it again'); s.press('G', 2.5)
s.finish()
