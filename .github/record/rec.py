"""Records the README's captures and GIFs from a real Neovim and Claude Code.

Neovim runs in a detached tmux pane with `init.lua` (a clean config, Claude answered by the
test suite's stand-in API), a scene script drives it with keys, and every few milliseconds the
pane is captured with its colors. Frames become SVG, then PNG (rsvg-convert), then a GIF
(ffmpeg). Run a scene with `.github/record/run.sh <scene>`; files land in $BUILD.
"""
import html
import json
import os
import re
import subprocess
import threading
import time
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.environ.get('BUILD') or f'/tmp/bureauless-record-{os.getuid()}'

FS, LH = 14, 18
CW = FS * 0.6021
PAD, TOP, CAP = 18, 34, 52
BG, FG = '#14161b', '#e0e2ea'
FONT = "DejaVuSansM Nerd Font Mono, DejaVu Sans Mono, monospace"
BASE16 = ['#07080d', '#ffc0b9', '#b3f6c0', '#fce094', '#a6dbff', '#ffcaff', '#8cf8f7', '#eef1f8',
          '#4f5258', '#ffc0b9', '#b3f6c0', '#fce094', '#a6dbff', '#ffcaff', '#8cf8f7', '#eef1f8']


def c256(n):
    if n < 16:
        return BASE16[n]
    if n < 232:
        n -= 16
        s = [0, 95, 135, 175, 215, 255]
        return '#%02x%02x%02x' % (s[n // 36], s[n // 6 % 6], s[n % 6])
    v = 8 + (n - 232) * 10
    return '#%02x%02x%02x' % (v, v, v)


def width(ch):
    return 2 if unicodedata.east_asian_width(ch) in 'WF' else 1


def parse(ans, cols, rows):
    """The cells of a `capture-pane -e` dump: (character, style) per column."""
    grid = [[(' ', {}) for _ in range(cols)] for _ in range(rows)]
    # Neovim hands links on to tmux, which dumps them as OSC 8: only the text shows
    ans = re.sub(r'\x1b\][^\x07\x1b]*(\x07|\x1b\\)', '', ans)
    for y, line in enumerate(ans.split('\n')[:rows]):
        st, x = {}, 0
        for m in re.finditer(r'\x1b\[([0-9;:]*)m|([^\x1b])', line):
            if m.group(2) is not None:
                ch = m.group(2)
                if x < cols:
                    grid[y][x] = (ch, dict(st))
                if width(ch) == 2 and x + 1 < cols:
                    grid[y][x + 1] = ('', dict(st))
                x += width(ch)
                continue
            ps = [int(p or 0) for p in re.split('[;:]', m.group(1) or '0')]
            i = 0
            while i < len(ps):
                p = ps[i]
                if p == 0: st = {}
                elif p == 1: st['b'] = 1
                elif p == 2: st['dim'] = 1
                elif p == 3: st['i'] = 1
                elif p == 4: st['u'] = 1
                elif p == 7: st['rev'] = 1
                elif p == 9: st['s'] = 1
                elif p == 22: st.pop('b', None); st.pop('dim', None)
                elif p == 23: st.pop('i', None)
                elif p == 24: st.pop('u', None)
                elif p == 27: st.pop('rev', None)
                elif p == 29: st.pop('s', None)
                elif p in (38, 48):
                    key = 'fg' if p == 38 else 'bg'
                    if ps[i + 1] == 2:
                        st[key] = '#%02x%02x%02x' % tuple(ps[i + 2:i + 5]); i += 4
                    else:
                        st[key] = c256(ps[i + 2]); i += 2
                elif p == 39: st.pop('fg', None)
                elif p == 49: st.pop('bg', None)
                elif 30 <= p <= 37: st['fg'] = BASE16[p - 30]
                elif 90 <= p <= 97: st['fg'] = BASE16[p - 82]
                elif 40 <= p <= 47: st['bg'] = BASE16[p - 40]
                elif 100 <= p <= 107: st['bg'] = BASE16[p - 92]
                i += 1
    return grid


def colors(st):
    fg, bg = st.get('fg', FG), st.get('bg')
    if st.get('rev'):
        fg, bg = bg or BG, fg
    return fg, bg


def svg(frame, caption, cols, rows, title):
    w = int(cols * CW + 2 * PAD)
    h = int(TOP + rows * LH + PAD + (CAP if caption is not None else 0))
    body = h - (CAP if caption is not None else 0)
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" font-family="{FONT}" font-size="{FS}">',
           f'<rect width="{w}" height="{h}" rx="12" fill="#0b0c10"/>',
           f'<rect x="1" y="1" width="{w - 2}" height="{body - 2}" rx="11" fill="{BG}"/>']
    for i, c in enumerate(('#ff5f57', '#febc2e', '#28c840')):
        out.append(f'<circle cx="{PAD + 6 + i * 20}" cy="17" r="6" fill="{c}"/>')
    out.append(f'<text x="{w / 2}" y="22" fill="#6b7180" font-size="13" text-anchor="middle">{html.escape(title)}</text>')
    for y, row in enumerate(parse(frame['ans'], cols, rows)):
        ty = TOP + y * LH
        x = 0
        while x < cols:  # backgrounds
            bg = colors(row[x][1])[1]
            e = x
            while e < cols and colors(row[e][1])[1] == bg:
                e += 1
            if bg:
                out.append(f'<rect x="{PAD + x * CW:.2f}" y="{ty}" width="{(e - x) * CW + .5:.2f}" height="{LH}" fill="{bg}"/>')
            x = e
        x = 0
        while x < cols:  # runs of text in one style
            ch, st = row[x]
            if ch in (' ', ''):
                x += 1
                continue
            e, xs, text = x, [], ''
            while e < cols and row[e][1] == st and row[e][0] not in (' ', ''):
                xs.append(f'{PAD + e * CW:.2f}')
                text += row[e][0]
                e += 1
            attrs = f'fill="{colors(st)[0]}"'
            if st.get('b'): attrs += ' font-weight="bold"'
            if st.get('i'): attrs += ' font-style="italic"'
            if st.get('dim'): attrs += ' fill-opacity=".6"'
            if st.get('u'): attrs += ' text-decoration="underline"'
            if st.get('s'): attrs += ' text-decoration="line-through"'
            out.append(f'<text x="{" ".join(xs)}" y="{ty + 13.5}" {attrs} xml:space="preserve">{html.escape(text)}</text>')
            x = e
    if frame.get('cursor', True):
        px, py = PAD + frame['cx'] * CW, TOP + frame['cy'] * LH
        if frame['mode'][:1] in ('i', 'c'):
            out.append(f'<rect x="{px:.2f}" y="{py + 1}" width="2" height="{LH - 2}" fill="{FG}"/>')
        else:
            out.append(f'<rect x="{px:.2f}" y="{py}" width="{CW:.2f}" height="{LH}" fill="{FG}" fill-opacity=".55"/>')
    if caption:
        cy = h - CAP / 2
        kx = PAD
        for k in [k for k in caption['keys'].split(' ') if k]:
            kw = len(k) * 9 + 18
            out.append(f'<rect x="{kx}" y="{cy - 14}" width="{kw}" height="28" rx="7" fill="#1f2a3a" stroke="#5b8def" stroke-opacity=".8"/>')
            out.append(f'<text x="{kx + kw / 2}" y="{cy + 5}" fill="#a6dbff" font-size="15" font-weight="bold" text-anchor="middle">{html.escape(k)}</text>')
            kx += kw + 8
        out.append(f'<text x="{kx + 8}" y="{cy + 5}" fill="#c3c8d4" font-size="15" font-family="DejaVu Sans, sans-serif">{html.escape(caption["text"])}</text>')
    out.append('</svg>')
    return '\n'.join(out)


class Scene:
    """One recording: Neovim started in tmux, driven by keys, captured all along.

    `lua` names a file under scenes/ run after init.lua (answers for the stand-in API, options).
    `env` adds variables for Neovim (DEMO_IRIS=1, DEMO_AIRLINE=1, ...).
    """

    def __init__(self, name, cols=100, rows=26, lua=None, env=None, cwd='projects/weather', title=None,
                 start=True, session='weather', file=''):
        self.name, self.cols, self.rows = name, cols, rows
        self.dir = os.path.join(BUILD, name)
        os.makedirs(self.dir, exist_ok=True)
        self.home = os.path.join(BUILD, 'home')
        self.sock = os.path.join(self.dir, 'nv.sock')
        self.tmux = ['tmux', '-L', 'bl-' + name]
        self.frames, self.captions, self.stills = [], [], []
        self.title = title or 'nvim · Bureauless'
        self.t0, self.stop = None, False
        self.run('kill-server')
        if os.path.exists(self.sock):
            os.remove(self.sock)
        # the plugin through a link in the build folder: paths Claude shows (its editor command) name
        # that folder, not where the checkout lives
        root = os.path.join(BUILD, 'bureauless.nvim')
        if not os.path.islink(root):
            os.symlink(os.path.dirname(os.path.dirname(HERE)), root)
        envs = {'HOME': self.home, 'TERM': 'tmux-256color', 'DEMO_ROOT': root,
                'DEMO_LUA': os.path.join(HERE, 'scenes', lua) if lua else '', 'DEMO_START': '1' if start else '',
                'DEMO_NAME': session or '', 'DEMO_FILE': file}
        envs.update(env or {})
        prefix = ' '.join(f"{k}='{v}'" for k, v in envs.items())
        subprocess.run(self.tmux + ['-f', '/dev/null', 'new-session', '-d', '-s', 'd', '-x', str(cols), '-y', str(rows),
                                    f"{prefix} nvim --clean --listen {self.sock} -u {HERE}/init.lua",
                                    ';', 'set', '-g', 'default-terminal', 'tmux-256color',
                                    ';', 'set', '-ga', 'terminal-overrides', ',*:RGB', ';', 'set', '-g', 'status', 'off'],
                       cwd=os.path.join(self.home, cwd), check=True)

    def run(self, *a):
        return subprocess.run(self.tmux + list(a), capture_output=True, text=True).stdout

    def expr(self, e):
        return subprocess.run(['nvim', '--server', self.sock, '--remote-expr', e],
                              capture_output=True, text=True).stdout.strip()

    def lua(self, code):
        return self.expr(f'luaeval("{code}")'.replace('\n', ' '))

    def wait_for(self, text, timeout=30):
        """Until `text` shows in the pane."""
        end = time.time() + timeout
        while time.time() < end:
            if text in self.run('capture-pane', '-p', '-t', 'd'):
                return True
            time.sleep(0.1)
        screen = self.run('capture-pane', '-p', '-t', 'd')
        self.run('kill-server')
        raise RuntimeError(f'{self.name}: "{text}" never showed:\n' + screen)

    def frame(self):
        ans = self.run('capture-pane', '-e', '-p', '-t', 'd')
        cx, cy = map(int, self.run('display', '-p', '-t', 'd', '#{cursor_x} #{cursor_y}').split())
        mode = self.expr('mode()') or 'n'
        hidden = self.expr('&guicursor') == 'a:BureaulessHiddenCursor'
        return {'t': time.time() - (self.t0 or time.time()), 'ans': ans, 'cx': cx, 'cy': cy, 'mode': mode,
                'cursor': not hidden}

    def _capture(self):
        while not self.stop:
            self.frames.append(self.frame())
            time.sleep(0.06)

    def begin(self):
        """Starts recording frames for the GIF."""
        self.t0 = time.time()
        self.thread = threading.Thread(target=self._capture, daemon=True)  # an error must not hang it
        self.thread.start()

    # input ------------------------------------------------------------------------
    def keys(self, *k):
        self.run('send-keys', '-t', 'd', *k)

    def type(self, s, delay=0.055):
        for ch in s:
            self.run('send-keys', '-t', 'd', '-l', ch)
            time.sleep(delay)

    def press(self, k, pause=0.5):
        self.keys(k)
        time.sleep(pause)

    def cap(self, keys, text):
        """The caption under the window from now on: keys pressed, and what they do."""
        self.captions.append({'t': time.time() - (self.t0 or time.time()), 'keys': keys, 'text': text})

    def pause(self, s):
        time.sleep(s)

    def ex(self, cmd, text, pause=1.0):
        """Types an Ex command on the command line, captioned, and runs it."""
        self.cap(':' + cmd.split(' ')[0], text)
        self.keys(':')
        self.pause(0.2)
        self.type(cmd, 0.06)
        self.pause(0.4)
        self.press('Enter', pause)

    def ready(self):
        """Until the prompt box shows, then a moment more."""
        self.wait_for('❯')
        self.pause(1)
        # typing only once the session has put Neovim in insert mode in its prompt box
        end = time.time() + 5
        while time.time() < end and not self.expr('mode()').startswith('i'):
            time.sleep(0.1)
        if not self.expr('mode()').startswith('i'):
            self.press('A', 0.4)

    # output -----------------------------------------------------------------------
    def still(self, name, caption=None):
        """A PNG of the pane right now."""
        f = self.frame()
        path = os.path.join(BUILD, name + '.svg')
        with open(path, 'w') as fh:
            fh.write(svg(f, caption, self.cols, self.rows, self.title))
        subprocess.run(['rsvg-convert', path, '-o', os.path.join(BUILD, name + '.png')], check=True)
        os.remove(path)

    def finish(self, gif=True):
        """Stops Neovim and turns the frames into `<name>.gif`."""
        if self.t0:
            time.sleep(0.8)
            self.stop = True
            self.thread.join()
        self.run('kill-server')
        if gif and self.frames:
            self.render()

    def render(self):
        frames = os.path.join(self.dir, 'frames')
        os.makedirs(frames, exist_ok=True)
        for f in os.listdir(frames):
            os.remove(os.path.join(frames, f))

        def caption_at(t):
            c = None
            for cc in self.captions:
                if cc['t'] <= t:
                    c = cc
            return c or {'keys': '', 'text': ''}
        seq, last = [], None
        for f in self.frames:
            cap = caption_at(f['t'])
            key = (f['ans'], f['cx'], f['cy'], f['mode'][:1], f['cursor'], json.dumps(cap))
            if key == last:
                continue
            last = key
            n = len(seq)
            with open(os.path.join(frames, f'{n:04d}.svg'), 'w') as fh:
                fh.write(svg(f, cap, self.cols, self.rows, self.title))
            seq.append((n, f['t']))
        end = self.frames[-1]['t'] + 1.5
        with open(os.path.join(frames, 'list.txt'), 'w') as fh:
            for j, (n, t) in enumerate(seq):
                dur = (seq[j + 1][1] if j + 1 < len(seq) else end) - t
                fh.write(f"file '{n:04d}.png'\nduration {max(dur, 0.01):.3f}\n")
            fh.write(f"file '{seq[-1][0]:04d}.png'\n")
        subprocess.run(f"find {frames} -name '*.svg' -print0 | xargs -0 -P 8 -I{{}} sh -c 'rsvg-convert \"$1\" -o \"${{1%.svg}}.png\"' _ {{}}",
                       shell=True, check=True)
        subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-f', 'concat', '-i', 'list.txt', '-vf',
                        'fps=15,split[a][b];[a]palettegen=max_colors=96:stats_mode=diff[p];'
                        '[b][p]paletteuse=dither=none:diff_mode=rectangle',
                        '-loop', '0', os.path.join(self.dir, 'raw.gif')], cwd=frames, check=True)
        # ffmpeg writes whole frames: keeping only what changes makes it some 40 times smaller
        subprocess.run(['magick', os.path.join(self.dir, 'raw.gif'), '-layers', 'Optimize',
                        os.path.join(BUILD, self.name + '.gif')], check=True)
        size = os.path.getsize(os.path.join(BUILD, self.name + '.gif'))
        print(f'{self.name}.gif: {len(seq)} frames, {self.frames[-1]["t"]:.1f} s, {size // 1024} KB')
