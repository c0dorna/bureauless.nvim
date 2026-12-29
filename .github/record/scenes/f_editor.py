# Files Claude hands to $EDITOR open in a split of this Neovim.
from rec import Scene

s = Scene('f-editor', rows=24)
s.ready()
s.begin()
s.cap('/memory <CR>', 'Edit a memory file'); s.type('/memory', 0.08); s.pause(0.4); s.press('Enter', 1.5)
s.cap('<CR>', 'It opens in a split'); s.press('Enter', 1.8)
s.cap('o', ''); s.press('o', 0.3); s.type('Run make test before committing.'); s.press('Escape', 0.6)
s.cap(':wq', 'Save and close: back to Claude'); s.keys(':'); s.type('wq', 0.1); s.press('Enter', 2)
s.finish()
