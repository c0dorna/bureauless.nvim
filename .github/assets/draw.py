#!/usr/bin/env python3
"""Draws the README illustrations, one idea each, in an aurora style.

Usage: python3 .github/assets/draw.py .github/assets
"""
import html
import os
import sys

S = 240                    # square side
FS = 20                    # font size; a monospace advance is 0.6 em
GAP = 14                   # empty space under the card, between stacked pictures
FONT = "'JetBrains Mono','Fira Code',ui-monospace,SFMono-Regular,Menlo,Consolas,monospace"
C = dict(text='#e2f2ff', dim='#7c93c4', green='#5dffb1', teal='#3fe0d6', violet='#b09cff', ink='#04102a')


def frame(body, tilt=0):
    """Night sky with two aurora curtains, a horizon glow and a few stars."""
    a = [(-10, 60, 20, 30), (10, 20, 70, 50)][tilt % 2]
    curtains = (
        f'<path d="M-30 {a[0] + 70} C 60 {a[1]}, 160 {a[2] + 60}, 270 {a[3]}" stroke="url(#g1)" stroke-width="46" '
        f'fill="none" opacity=".55" filter="url(#blur)"/>'
        f'<path d="M-30 {a[1] + 40} C 90 {a[3] + 50}, 170 {a[0] + 20}, 270 {a[2] + 30}" stroke="url(#g2)" '
        f'stroke-width="30" fill="none" opacity=".4" filter="url(#blur)"/>')
    stars = ''.join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#dff1ff" opacity="{o}"/>'
                    for x, y, r, o in [(200, 16, 1.1, .8), (222, 44, .7, .6), (160, 10, .8, .6), (30, 14, .7, .5),
                                       (96, 24, .6, .5), (214, 118, .6, .35), (12, 98, .6, .35)])
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S + GAP}" viewBox="0 0 {S} {S + GAP}" font-family="{FONT}" font-size="{FS}">
<defs>
<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#030818"/><stop offset=".7" stop-color="#0a1a42"/><stop offset="1" stop-color="#0e2a55"/></linearGradient>
<linearGradient id="g1" x1="0" x2="1"><stop offset="0" stop-color="#2bffa0" stop-opacity="0"/><stop offset=".3" stop-color="#2bffa0"/><stop offset=".7" stop-color="#22d3c5"/><stop offset="1" stop-color="#7c5cff" stop-opacity=".3"/></linearGradient>
<linearGradient id="g2" x1="0" x2="1"><stop offset="0" stop-color="#7c5cff" stop-opacity=".2"/><stop offset=".5" stop-color="#22d3c5"/><stop offset="1" stop-color="#2bffa0" stop-opacity="0"/></linearGradient>
<radialGradient id="horizon" cx=".5" cy="1" r=".8"><stop offset="0" stop-color="#2bffa0" stop-opacity=".18"/><stop offset="1" stop-color="#2bffa0" stop-opacity="0"/></radialGradient>
<filter id="blur" x="-30%" y="-100%" width="160%" height="300%"><feGaussianBlur stdDeviation="12"/></filter>
<filter id="glow" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="2.2" result="b"/><feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge></filter>
<marker id="tip" viewBox="0 0 8 8" refX="5" refY="4" markerWidth="5" markerHeight="5" orient="auto"><path d="M0 0 L8 4 L0 8 z" fill="{C['green']}"/></marker>
<clipPath id="round"><rect width="{S}" height="{S}" rx="22"/></clipPath>
</defs>
<g clip-path="url(#round)">
<rect width="{S}" height="{S}" fill="url(#sky)"/>
{curtains}<rect width="{S}" height="{S}" fill="url(#horizon)"/>{stars}
<rect x=".75" y=".75" width="{S - 1.5}" height="{S - 1.5}" rx="22" fill="none" stroke="#5dffb1" stroke-opacity=".25" stroke-width="1.5"/>
{body}
</g>
</svg>
'''


def t(x, y, s, color='text', size=FS, **kw):
    extra = ''.join(f' {k.replace("_", "-")}="{v}"' for k, v in kw.items())
    return (f'<text x="{x:.1f}" y="{y:.1f}" fill="{C.get(color, color)}" font-size="{size}" xml:space="preserve"{extra}>'
            f'{html.escape(s)}</text>')


def w(s, size=FS): return len(s) * size * .6


def box(x, y, width, height, color, opacity=1, r=5):
    return f'<rect x="{x:.1f}" y="{y:.1f}" width="{width:.1f}" height="{height:.1f}" rx="{r}" fill="{C.get(color, color)}" fill-opacity="{opacity}"/>'


def chip(cx, y, label, color='green', solid=True, size=FS):
    """A key label centered on cx, baseline y."""
    width = w(label, size) + 14
    x = cx - width / 2
    return (box(x, y - size + 1, width, size + 9, color, .95 if solid else .22, 6)
            + (f'<rect x="{x:.1f}" y="{y - size + 1:.1f}" width="{width:.1f}" height="{size + 9}" rx="6" fill="none" '
               f'stroke="{C[color]}" stroke-opacity=".7"/>' if not solid else '')
            + t(x + 7, y + 2, label, 'ink' if solid else color, size, font_weight='700'))


def block(x, y, ch='', color='green', size=FS):
    """A glowing block cursor over `ch`."""
    return (f'<rect x="{x:.1f}" y="{y - size + 2:.1f}" width="{size * .6:.1f}" height="{size + 4}" fill="{C[color]}" filter="url(#glow)"/>'
            + (t(x, y, ch, 'ink', size, font_weight='700') if ch else ''))


def arrow(d, color='green'):
    return f'<path d="{d}" stroke="{C[color]}" stroke-width="2.4" fill="none" stroke-linecap="round" marker-end="url(#tip)" filter="url(#glow)"/>'


X = 20  # left margin
arts = {}

# Normal, insert, visual and visual-line modes behave as in any buffer
arts['modes'] = frame(
    t(X, 74, '❯', 'green') + box(X + w('❯ fix the '), 56, w('parser'), 24, 'green', .28)
    + t(X + w('❯ '), 74, 'fix the parser')
    + chip(120, 128, 'NORMAL', 'dim', False) + chip(120, 166, 'INSERT', 'teal', False)
    + chip(120, 204, 'VISUAL', 'green'), 0)

# The whole conversation lives in the buffer: gg, / searches all of it
arts['history'] = frame(
    t(X, 70, '●', 'green') + t(X + w('● '), 70, 'Read ', 'dim') + box(X + w('● Read '), 52, w('parser'), 24, 'green', .9)
    + t(X + w('● Read '), 70, 'parser', 'ink', font_weight='700')
    + t(X, 106, '●', 'green') + t(X + w('● '), 106, 'Fixed ', 'dim') + box(X + w('● Fixed '), 88, w('parser'), 24, 'green', .9)
    + t(X + w('● Fixed '), 106, 'parser', 'ink', font_weight='700')
    + t(X, 192, '/parser', 'teal', 26, font_weight='700') + block(X + w('/parser', 26), 192, '', 'green', 26)
    + chip(198, 190, 'gg', 'teal', False), 1)

# a A i I o O from anywhere jump to the prompt box
arts['jump'] = frame(
    t(X, 60, '●', 'green') + t(X + w('● '), 60, 'Done, 3 files', 'dim') + block(X + w('● Done, 3 f'), 60, 'i', 'dim')
    + arrow(f'M {X + w("● Done, 3 fi"):.0f} 72 C 150 110, 150 150, {X + w("❯ add tests") + 18:.0f} 178')
    + t(X, 196, '❯', 'green') + t(X + w('❯ '), 196, 'add tests') + block(X + w('❯ add tests'), 196)
    + chip(190, 120, 'A', 'green', size=24), 0)

# Edits in the prompt box are sent to Claude as keystrokes
arts['edits'] = frame(
    t(X, 62, '❯', 'green') + t(X + w('❯ '), 62, 'fix the ', 'dim')
    + t(X + w('❯ fix the '), 62, 'bug', 'violet', text_decoration='line-through')
    + chip(120, 100, 'ciw', 'violet', False)
    + t(X, 142, '❯', 'green') + t(X + w('❯ '), 142, 'fix the ')
    + t(X + w('❯ fix the '), 142, 'test', 'green', font_weight='700', filter='url(#glow)')
    + ''.join(box(22 + i * 30, 184, 24, 24, 'teal', .22, 6)
              + f'<rect x="{22 + i * 30}" y="184" width="24" height="24" rx="6" fill="none" stroke="{C["teal"]}" stroke-opacity=".7"/>'
              + t(34 + i * 30, 202, '⌫', 'teal', 15, text_anchor='middle', font_weight='700') for i in range(3))
    + ''.join(chip(130 + i * 27, 200, k, 'green', False, 16) for i, k in enumerate('test')), 1)

# <CR> on a link opens it
arts['links'] = frame(
    t(X, 70, 'see the', 'dim') + t(X, 100, 'settings guide', 'teal', font_weight='700')
    + f'<line x1="{X}" x2="{X + w("settings guide"):.1f}" y1="105" y2="105" stroke="{C["teal"]}" stroke-width="2" filter="url(#glow)"/>'
    + block(X + w('set'), 100, 't', 'teal')
    + chip(62, 186, '<CR>', 'green', size=22)
    + arrow('M 110 178 L 140 178')
    + box(150, 146, 66, 56, 'ink', .85, 7)
    + f'<rect x="150" y="146" width="66" height="56" rx="7" fill="none" stroke="{C["teal"]}" stroke-width="1.5" filter="url(#glow)"/>'
    + f'<line x1="150" x2="216" y1="160" y2="160" stroke="{C["teal"]}" stroke-opacity=".6"/>'
    + ''.join(f'<circle cx="{158 + i * 7}" cy="153" r="2" fill="{c}"/>' for i, c in enumerate((C['violet'], C['teal'], C['green'])))
    + t(172, 192, '↗', 'green', 24, filter='url(#glow)'), 0)

# Claude's keys you choose are passed straight through
arts['passthrough'] = frame(
    chip(120, 76, '<S-Tab>', 'green', size=22)
    + arrow('M 120 96 L 120 136')
    + t(X + 4, 176, '⏵', 'green', 18, filter='url(#glow)') + t(X + 18, 176, '⏵', 'green', 18, filter='url(#glow)') + t(X + 40, 176, 'accept edits', 'green', 20, filter='url(#glow)')
    + t(X + 4, 206, "Claude's own key", 'dim', 16), 1)

os.makedirs(sys.argv[1], exist_ok=True)
for name, svg in arts.items():
    with open(os.path.join(sys.argv[1], name + '.svg'), 'w') as f:
        f.write(svg)
print('\n'.join(sorted(arts)))
