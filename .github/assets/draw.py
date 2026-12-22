#!/usr/bin/env python3
"""Draws the README illustrations: three lines of a Bureauless buffer each, aurora style.

Usage: python3 .github/assets/draw.py .github/assets
"""
import html, sys, os

OUT = sys.argv[1]
W, H = 360, 92
FS, CW = 13, 7.8          # font size and monospace advance (0.6 em)
X0, Y = 16, [31, 53, 75]  # text start and baselines
FONT = "'JetBrains Mono','Fira Code',ui-monospace,SFMono-Regular,Menlo,Consolas,monospace"
C = dict(text='#d6ecff', dim='#6c84b8', green='#5dffb1', teal='#3fd8d0', violet='#a08cff',
         ink='#061229', sel='#5dffb1')


def x(col): return X0 + col * CW


def frame(body, seed=0):
    ribbons = [
        ('M-20 {a} C 80 {b}, 170 {c}, 380 {d}', 'g1', .55),
        ('M-20 {e} C 100 {f}, 220 {g}, 380 {h}', 'g2', .35),
    ]
    v = [(10, -6, 30, 4), (28, 6, 40, 20)][seed % 2] + (34, 14, 52, 26)
    paths = ''.join(
        f'<path d="{d.format(a=v[0], b=v[1], c=v[2], d=v[3], e=v[4], f=v[5], g=v[6], h=v[7])}" '
        f'stroke="url(#{g})" stroke-width="18" fill="none" opacity="{o}" filter="url(#blur)"/>'
        for d, g, o in ribbons)
    stars = ''.join(f'<circle cx="{sx}" cy="{sy}" r="{r}" fill="#cfe8ff" opacity="{o}"/>'
                    for sx, sy, r, o in [(302, 12, .9, .7), (338, 30, .6, .5), (250, 8, .7, .6),
                                         (322, 64, .5, .4), (190, 14, .5, .45)])
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="{FONT}" font-size="{FS}">
<defs>
<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#040a1c"/><stop offset="1" stop-color="#0b1c44"/></linearGradient>
<linearGradient id="g1" x1="0" x2="1"><stop offset="0" stop-color="#2bffa0" stop-opacity="0"/><stop offset=".35" stop-color="#2bffa0"/><stop offset=".7" stop-color="#22d3c5"/><stop offset="1" stop-color="#7c5cff" stop-opacity=".2"/></linearGradient>
<linearGradient id="g2" x1="0" x2="1"><stop offset="0" stop-color="#7c5cff" stop-opacity=".1"/><stop offset=".5" stop-color="#22d3c5"/><stop offset="1" stop-color="#2bffa0" stop-opacity="0"/></linearGradient>
<filter id="blur" x="-20%" y="-200%" width="140%" height="500%"><feGaussianBlur stdDeviation="7"/></filter>
<filter id="glow" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="1.6" result="b"/><feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge></filter>
<marker id="tip" viewBox="0 0 8 8" refX="6" refY="4" markerWidth="7" markerHeight="7" orient="auto"><path d="M0 0 L8 4 L0 8 z" fill="{C['green']}"/></marker>
<clipPath id="round"><rect width="{W}" height="{H}" rx="12"/></clipPath>
</defs>
<g clip-path="url(#round)">
<rect width="{W}" height="{H}" fill="url(#sky)"/>
{paths}{stars}
<rect x=".5" y=".5" width="{W - 1}" height="{H - 1}" rx="12" fill="none" stroke="#5dffb1" stroke-opacity=".18"/>
{body}
</g>
</svg>
'''


def t(row, col, s, color='text', **kw):
    extra = ''.join(f' {k.replace("_", "-")}="{v}"' for k, v in kw.items())
    return f'<text x="{x(col):.1f}" y="{Y[row]}" fill="{C.get(color, color)}" xml:space="preserve"{extra}>{html.escape(s)}</text>'


def box(row, col, n, color, opacity=1, pad=1.5):
    return (f'<rect x="{x(col) - pad:.1f}" y="{Y[row] - 13}" width="{n * CW + 2 * pad:.1f}" height="17" rx="3" '
            f'fill="{C.get(color, color)}" fill-opacity="{opacity}"/>')


def chip(row, col, label, color='green', dark=True):
    return box(row, col, len(label), color, .9 if dark else .25) + t(row, col, label, 'ink' if dark else color, font_weight='700')


def cursor(row, col, color='green', ch=''):
    rect = f'<rect x="{x(col):.1f}" y="{Y[row] - 12}" width="{CW:.1f}" height="16" fill="{C[color]}" filter="url(#glow)"/>'
    return rect + (t(row, col, ch, 'ink', font_weight='700') if ch else '')


def under(row, col, n, color='teal'):
    return f'<line x1="{x(col):.1f}" x2="{x(col + n):.1f}" y1="{Y[row] + 3}" y2="{Y[row] + 3}" stroke="{C[color]}" stroke-width="1.3"/>'


arts = {}

# 1. Normal, insert, visual and visual-line modes behave as in any buffer
arts['modes'] = frame(
    t(0, 0, '❯', 'green') + box(0, 11, 15, 'sel', .22) + t(0, 2, 'make the parser stricter')
    + t(1, 2, 'and name every rejected token') + cursor(1, 7, 'teal', 'a')
    + chip(2, 0, 'NORMAL', 'dim', False) + chip(2, 8, 'INSERT', 'teal', False) + chip(2, 16, 'VISUAL', 'green')
    + t(2, 24, 'V  vip  ciw  .', 'dim'), 0)

# 2. The whole conversation lives in the buffer
arts['history'] = frame(
    t(0, 0, '●', 'green') + t(0, 2, 'Read lua/parser.lua', 'dim')
    + t(1, 0, '●', 'green') + box(1, 6, 9, 'green', .85) + t(1, 2, 'The ') + t(1, 6, 'tokenizer', 'ink', font_weight='700')
    + t(1, 16, 'drops the last line.')
    + t(2, 0, '/tokenizer', 'teal') + cursor(2, 10) + t(2, 26, 'gg  G  n  N', 'dim'), 1)

# 3. a A i I o O from anywhere jump to the prompt box
arts['jump'] = frame(
    t(0, 0, '●', 'green') + t(0, 2, 'Done. 3 files changed.', 'dim') + cursor(0, 12, 'dim', 'l')
    + t(1, 2, '...', 'dim')
    + t(2, 0, '❯', 'green') + t(2, 2, 'now add tests') + cursor(2, 15)
    + f'<path d="M {x(13):.1f} {Y[0] + 5} C {x(22):.1f} {Y[0] + 18}, {x(23):.1f} {Y[2] - 22}, {x(16.5):.1f} {Y[2] - 10}" '
      f'stroke="{C["green"]}" stroke-width="1.6" fill="none" marker-end="url(#tip)" filter="url(#glow)"/>'
    + chip(1, 26, 'A', 'green') + t(1, 29, 'i  o  I  O', 'dim'), 0)

# 4. Edits in the prompt box are sent to Claude as keystrokes
arts['edits'] = frame(
    t(0, 0, '❯', 'green') + t(0, 2, 'fix the ', 'dim') + t(0, 10, 'bug', 'violet', text_decoration='line-through')
    + chip(0, 24, 'ciw', 'violet', False)
    + t(1, 0, '❯', 'green') + t(1, 2, 'fix the ') + t(1, 10, 'test', 'green', font_weight='700', filter='url(#glow)')
    + t(2, 2, '→', 'teal') + ''.join(chip(2, 4 + i * 3, k, 'teal', False) for i, k in enumerate(['⌫', '⌫', '⌫']))
    + ''.join(chip(2, 14 + i * 2, k, 'green', False) for i, k in enumerate('test'))
    + t(2, 23, 'only the diff', 'dim'), 1)

# 5. <CR> on a link opens it
arts['links'] = frame(
    t(0, 0, '●', 'green') + t(0, 2, 'See the ') + t(0, 10, 'settings guide', 'teal') + under(0, 10, 14)
    + cursor(0, 13, 'teal', 't')
    + chip(1, 2, '<CR>', 'green') + t(1, 8, '↗', 'green', filter='url(#glow)')
    + t(1, 10, 'code.claude.com/docs/…', 'dim')
    + t(2, 0, '●', 'green') + t(2, 2, 'Sources: ', 'dim') + t(2, 11, 'release notes', 'teal') + under(2, 11, 13), 0)

# 6. Claude's keys are passed straight through
arts['passthrough'] = frame(
    t(0, 0, '❯', 'green') + t(0, 2, 'rename the module') + cursor(0, 19)
    + t(1, 2, '⏵⏵ accept edits on', 'green', filter='url(#glow)') + t(1, 23, '(shift+tab)', 'dim')
    + chip(2, 2, '<S-Tab>', 'green') + chip(2, 11, '<M-p>', 'teal', False) + chip(2, 18, '<M-t>', 'violet', False)
    + t(2, 25, 'mode model think', 'dim'), 1)

os.makedirs(OUT, exist_ok=True)
for name, svg in arts.items():
    with open(os.path.join(OUT, name + '.svg'), 'w') as f:
        f.write(svg)
print('\n'.join(sorted(arts)))
