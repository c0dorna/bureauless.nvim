# Typing always goes to the prompt box, wherever the cursor is.
from rec import Scene

s = Scene('f-insert-jump', lua='long.lua', rows=22)
s.ready()
s.type('explain the forecast module'); s.press('Enter', 0.2)
s.wait_for('That is the whole flow'); s.pause(1)
s.press('Escape', 0.3); s.press('C-w', 0.1); s.press('k', 0.3); s.press('g', 0.1); s.press('g', 0.3)
s.begin()
s.cap('', 'Reading the top of the conversation'); s.pause(1.2)
s.cap('A', 'A type key: straight to the prompt box'); s.press('A', 0.6); s.type('make step 3 async'); s.pause(0.8)
s.cap('<Esc> <C-w>k 5k', 'Back up the conversation'); s.press('Escape', 0.3); s.press('C-w', 0.1); s.press('k', 0.3)
for _ in range(5):
    s.press('k', 0.12)
s.pause(0.6)
s.cap('i', 'And back where typing stopped'); s.press('i', 0.6); s.type(' and cached'); s.pause(1)
s.finish()
