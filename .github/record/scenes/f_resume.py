# :BL /r with its completion menu, and the /resume picker taking a conversation from another folder.
from rec import Scene

s = Scene('f-resume', start=False, session=None, cwd='projects/notes', rows=30)


def session(name, prompt, color=None):
    s.keys(':'); s.type(f'BL --name {name}', 0.01); s.press('Enter', 0.2)
    s.ready()
    s.type(prompt, 0.01); s.press('Enter', 0.3); s.wait_for('ok', 20); s.pause(0.5)
    if color:
        s.type(f'/color {color}', 0.01); s.press('Enter', 1)
    s.press('Escape', 0.3)
    s.keys(':'); s.type('BL /close', 0.01); s.press('Enter', 1)


s.wait_for('~')
session('tidy-notes', 'tidy the notes folder')
s.keys(':'); s.type('cd ~/projects/weather', 0.01); s.press('Enter', 0.3)
session('cache-design', 'design the forecast cache', 'purple')
session('retry-work', 'add retry to fetch_forecast', 'green')
s.keys(':'); s.type('enew', 0.01); s.press('Enter', 0.3)
s.begin()
s.cap(':BL /r', 'The conversations of this folder, newest first'); s.keys(':'); s.pause(0.2); s.type('BL /r ', 0.08); s.pause(1.5)
s.still('f-completion')
s.cap('<Tab> <Tab>', 'Pick one'); s.press('Tab', 0.7); s.press('Tab', 0.9)
s.cap('<CR>', 'It resumes'); s.press('Enter', 0.3); s.wait_for('design the forecast cache'); s.pause(1.5)
s.press('Escape', 0.3)
s.cap(':BL /resume', "Claude's own picker"); s.keys(':'); s.type('BL /resume', 0.05); s.press('Enter', 0.3)
s.wait_for('⌕'); s.pause(2)
s.cap('<C-a>', 'Every folder')
for _ in range(5):  # right after it opens, the picker may still ignore keys
    s.press('C-a', 0.8)
    if 'only show current' in s.run('capture-pane', '-p', '-t', 'd'):
        break
s.pause(1)
s.cap('i', 'A type key starts the search'); s.press('i', 0.3); s.type('tidy', 0.1); s.pause(1)
s.cap('<CR> <CR>', 'From another folder: resumed here, in its folder'); s.press('Enter', 1); s.press('Enter', 0.3)
s.wait_for('Bureauless @ ~/projects/notes', 30); s.pause(2.5)
s.finish()
