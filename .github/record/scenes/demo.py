# The README's opening GIF: a prompt typed, edited and sent, the answer searched and yanked,
# and a follow-up sent from outside the prompt box.
from rec import Scene

s = Scene('demo', cols=110, rows=24, lua='weather.lua')
s.wait_for('❯')
s.pause(1)
s.begin()
s.pause(1.5)
s.cap('', 'A new session starts in insert mode, in the prompt box'); s.pause(0.8)
s.type('add retry to fetch_forecast in src/api.lua'); s.pause(0.6)
s.cap('<Esc> 0w', 'Normal mode: real Vim motions on the prompt'); s.press('Escape', 0.7); s.press('0'); s.press('w', 0.8)
s.cap('i', 'Edit anywhere in it'); s.press('i', 0.3); s.type('a '); s.pause(0.5)
s.cap('<Esc> A', 'Append at the end'); s.press('Escape'); s.press('A', 0.4); s.type(' with backoff'); s.pause(0.6)
s.cap('<CR>', 'Send it'); s.press('Enter', 6.5)
s.cap('<Esc> <C-w>k gg', 'The whole conversation is a buffer'); s.press('Escape'); s.press('C-w', 0.1); s.press('k', 0.5)
s.press('g', 0.1); s.press('g', 1.3)
s.cap('/function', 'Search it'); s.keys('/'); s.pause(0.2); s.type('function', 0.08); s.pause(0.3); s.press('Enter', 1.2)
s.cap('V7j y', 'Select and yank like any text'); s.press('V', 0.4)
for _ in range(7):
    s.press('j', 0.12)
s.pause(0.6); s.press('y', 1.4)
s.cap('A', 'Back to the prompt from anywhere'); s.press('A', 0.6); s.type('also add jitter'); s.pause(0.5)
s.cap('<CR>', 'Send it'); s.press('Enter', 4.5)
s.cap('', '')
s.finish()
