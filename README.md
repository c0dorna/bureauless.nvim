# <img src=".github/assets/bureauless.png" height="120" align="center" alt=""> Bureauless

**Claude Code without the terminal bureaucracy.**

[![tests](https://github.com/c0dorna/bureauless.nvim/actions/workflows/tests.yml/badge.svg)](https://github.com/c0dorna/bureauless.nvim/actions/workflows/tests.yml)
[![claude-code compatibility](https://github.com/c0dorna/bureauless.nvim/actions/workflows/compat.yml/badge.svg)](https://github.com/c0dorna/bureauless.nvim/actions/workflows/compat.yml)

<sub>Claude Code in a dedicated Neovim buffer, not a terminal buffer.</sub>

An unofficial plugin, not affiliated with or endorsed by Anthropic. Claude and Claude Code are trademarks of Anthropic.

Claude's own interface keeps running and keeps its own keys, but what you look at is a normal buffer: every motion, search, visual mode, yank and register works on the whole conversation, and Claude's prompt box is just a few editable lines in it.

![Typing a prompt, editing it with Vim motions, sending it, then searching the answer and yanking its code before typing a follow-up](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/demo.gif)

<img align="left" width="200" src=".github/assets/modes.svg" alt="Prompt text with a word selected, and the NORMAL, INSERT and VISUAL modes">

**Neovim's own modes.** Normal, insert, visual and visual-line modes behave as in any buffer. `jk`, `<Esc>` or whatever you use to leave insert mode works, because it is real insert mode. Normal mode moves around, insert mode talks to Claude.

<br clear="left">

<img align="left" width="200" src=".github/assets/history.svg" alt="A search for a word, found all through the conversation">

**The whole conversation.** Everything Claude prints lands in the buffer and stays there: `gg` goes to the start of the session, `/` searches all of it, and yanks and registers work on any of it.

<br clear="left">

<img align="left" width="200" src=".github/assets/jump.svg" alt="The A key jumping from the conversation to the end of the prompt">

**Back to the prompt from anywhere.** `a`, `A`, `i`, `I`, `o` and `O` jump to the last position you had in the prompt box and act from there, wherever the cursor is in the conversation.

<br clear="left">

<img align="left" width="200" src=".github/assets/edits.svg" alt="ciw changing a word in the prompt, sent to Claude as the keys for the difference">

**Edits as keystrokes.** Edits in the prompt box (`ciw`, `dd`, `"ap`, `.`, macros...) are sent to Claude as keystrokes, only the difference.

<br clear="left">

<img align="left" width="200" src=".github/assets/links.svg" alt="Enter on a link label opening it in the browser">

**Links.** `<CR>` on a link opens it, even when Claude shows only the label.

<br clear="left">

<img align="left" width="200" src=".github/assets/passthrough.svg" alt="Shift+Tab switching Claude's mode to accept edits">

**Claude's own keys.** The ones you choose (`<S-Tab>`, `<M-p>`, `<M-t>` by default) are passed straight through: switch Claude's mode, pick a model or turn thinking on without leaving the buffer.

<br clear="left">

## Requirements

- Neovim 0.12, 0.13 or 0.14 (nightly), built with LuaJIT (the official builds are).
- [Claude Code](https://code.claude.com) installed as `claude` and logged in.

## Install

With lazy.nvim:

```lua
{ 'c0dorna/bureauless.nvim', cmd = { 'BL', 'Bureauless' }, opts = {} }
```

With Neovim's own `vim.pack`:

```lua
vim.pack.add({ 'https://github.com/c0dorna/bureauless.nvim' })
```

`require('bureauless').setup({ ... })` is only needed to change the defaults (see [Configuration](#configuration)).

## Usage

There are only Neovim's own modes: normal mode moves around, insert mode talks to Claude. The keys the plugin adds:

| Mode | Key | Action |
|---|---|---|
| normal | `a` `A` `i` `I` `o` `O` | Insert in the prompt box, from the last known position when the cursor is elsewhere |
| normal | `<CR>` | Open the link under the cursor, otherwise the normal `<CR>` |
| normal | `u` `<C-r>` | Undo and redo changes to the prompt, one step per insert or normal command, from anywhere in the buffer |
| normal | `gg` `G` | First and last line of the prompt box (a count picks a line of it) |
| normal | `\g` `\G` | First and last line of the conversation (`conversation_top`, `conversation_bottom`) |
| insert | `<CR>` | Send the prompt, confirm in a dialog |
| insert | `<Up>` `<Down>` | Move in the prompt; on its first or last line, recall Claude's prompt history. In a dialog, pick an option |
| normal, insert | `<C-c>` | Interrupt Claude, close a dialog |
| normal, insert | `<C-g>` | Give the prompt box the whole window, and give it back |
| normal, insert | `<S-Tab>` `<M-p>` `<M-t>` | Passed to Claude (mode cycle, model picker, thinking). In a dialog only from insert mode |
| insert | `<M-Del>` | Delete to the end of the line; at the end of a line, join the next one to it |
| insert | `<C-a>` `<C-e>` | Go to the start or end of the line |
| insert | `<C-Left>` `<C-Right>` | Move by word as Claude does, forward to the end of the word. Also with Alt, and `<M-b>` `<M-f>` |
| insert | `<M-BS>` `<M-d>` `<C-Del>` | Delete back to the start of the word, or on to its end |
| insert | `<Tab>` | Passed to Claude (completion) |
| insert | `<C-_>` `<C-S-->` | Undo the last edit of the prompt |
| insert | `<C-s>` | Put the draft aside; on an empty prompt, bring it back |
| insert | `<C-b>` | Move the running command or agent to the background |
| insert | `<C-t>` | Show or hide Claude's task list |
| insert | `<M-v>` | Paste an image from the clipboard |
| insert | `<M-s>`, or `<C-CR>` while messages are queued | Send queued messages and the draft now |
| insert | `<M-r>` | Search earlier prompts |

### 1. Start a session

`:BL` (or `:Bureauless`) turns the current window into a Claude Code session: the conversation above, the prompt box below, already in insert mode.

![:BL turning a window with a file into a session](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/qs-start.gif)

### 2. Type and send

Type as in any buffer; `<CR>` sends. The answer streams into the buffer.

![Typing a prompt and sending it; the answer streams in](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/qs-prompt.gif)

### 3. Answer Claude

When Claude asks before running a command, `j` and `k` pick an option and `<CR>` confirms. Nothing is picked by accident.

![A permission prompt answered with j, k and Enter](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/qs-permission.gif)

### 4. Read the conversation, then type again

`<Esc>` and `<C-w>k` go up to the conversation, which is a buffer like any other: search it, yank from it. A type key goes straight back to the prompt box.

![Searching the conversation, yanking a line, and i going back to the prompt](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/qs-browse.gif)

### 5. Come back later

`:BL /r ` lists this folder's conversations, newest first; `<Tab>` picks one and `<CR>` resumes it.

![The :BL /r completion menu with each conversation's name, color and when it was last used](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-completion.png)

### 6. End it

`:BL /close` ends Claude and puts back what the window showed before. The conversation stays saved for later.

![:BL /close ending the session and going back to the file](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/qs-close.gif)

## Features

### The status line

The session's name on the left, `Bureauless @ <directory>` on the right: in Neovim's own status line and in vim-airline's (in place of the file name and type). The buffer is named `Bureauless | <session name>`, so `:b Bureauless` finds it.

![The status line showing the session name and Bureauless @ ~/projects/weather](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-statusline.png)

![The same status line in vim-airline](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/airline.png)

- `b:bureauless_name`, `b:bureauless_place`: the two parts, for any other status line.

### Editing the prompt

The prompt box is a few lines of the buffer: every motion, operator, register, macro and undo works on it, and Claude receives only the keystrokes for the difference.

![Word motions, ciw, dw, undo and o on the prompt](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-motions.gif)

- `keys.submit` (`<CR>`): send the prompt.
- `keys.newline` (`<C-j>`, `<M-CR>`, `<S-CR>`, `<C-CR>`): a new line in the prompt. `<S-CR>` and `<C-CR>` need a terminal that tells them apart from `<CR>`; inside tmux, `set -s extended-keys on`.
- `keys.motions`: insert-mode moves and deletes as Claude does them (`<C-a>`, `<C-e>`, `<C-Left>`, `<M-BS>`...); `false` gives a key back to Neovim.
- `keys.delete_to_end` (`<M-Del>`): delete to the end of the line.
- `type_chunk` (64): how many characters go to Claude per write.

### Back to the prompt from anywhere

Wherever the cursor is in the conversation, a type key (`a` `A` `i` `I` `o` `O`) goes to the prompt box and acts from where typing stopped last time.

![A in the conversation jumping to the prompt box, and i going back where typing stopped](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-insert-jump.gif)

### Two windows on one buffer

The conversation above, the prompt box (or a dialog) below, always in view. The prompt box takes at most half the session and scrolls within that, so a long prompt or answer leaves the conversation readable; a panel you open (`/resume`, `/config`) takes what it needs. A question from Claude taller than that keeps its question on top while the options scroll under it, the one picked always in view; while you type an answer, all the options stay on top and only the answer scrolls. `<C-w>k` and `<C-w>j`, or any motion past the border, move between them; coming from another window always lands on the prompt. The focused one gets a frame: cyan around the prompt box (`BureaulessFocus`), yellow around the conversation (`BureaulessFocusLog`). `:q` in either closes both. Splitting either divides the whole session, a split that opens a file (`:vsplit file`) too, and another buffer opened in the prompt box's window (`:enew`, `:b`) takes the place of both.

![Moving between the prompt box and the conversation, with their frames](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-panes.gif)

- `split` (`true`): `false` keeps one window.
- `on_split` (`nil`): `function(win)`, called in a window split off the session, which starts on an empty buffer. Not called for a split that opened a file.
- `keys.conversation_top`, `keys.conversation_bottom` (`\g`, `\G`): first and last line of the conversation.

### With and without Iris

[Iris](https://github.com/c0dorna/iris.nvim) puts color effects on Neovim's windows and highlight groups. Bureauless needs nothing from it, and gives it something to aim at: the session's windows have the filetype `bureauless`, and their frames are the `BureaulessFocus` and `BureaulessFocusLog` groups. Without Iris, the frame alone tells which of the session's windows has the focus.

![Without Iris: the session next to a file, moving between its windows and the file](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-focus.gif)

With the setup below, any window without the focus is dimmed unless it belongs to the session, the session's window flashes for a moment as it gets the focus, and the frame breathes.

![With Iris: the file dimmed while the session has the focus, and the frame breathing](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-focus-iris.gif)

```lua
local n, when = require('iris.node'), require('iris').when
require('iris').setup({
  bindings = {
    -- a window without the focus is dimmed, unless it is one of the session's
    {
      when = when.all_of('unfocused', when.not_('filetype:bureauless')),
      target = 'window',
      graph = n.brightness({ factor = 0.5, color = n.saturation({ factor = 0.5 }) }),
    },
    -- a short flash on the session window that gets the focus
    {
      when = when.all_of('focused', 'filetype:bureauless'),
      once = 0.15,
      target = 'window',
      graph = n.brightness({ factor = n.since({ from = 1.45, to = 1.0 }) }),
    },
    -- the focused window's frame breathes
    {
      when = 'always',
      target = 'group:bureauless_focus',
      graph = n.brightness({
        factor = n.math({ a = 0.8, b = n.math({ a = n.wave({ frequency = 0, speed = 0.35 }), b = 0.45, op = 'mul' }) }),
      }),
    },
  },
  groups = { bureauless_focus = { 'BureaulessFocus', 'BureaulessFocusLog' } },
})
```

### The view stays where you read

Scrolled up, the conversation stays put while an answer streams in, and the prompt box stays in view. `G` follows the end again.

![Scrolling up while an answer streams; the view stays, G follows again](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-scroll.gif)

- `full_history` (`true`): keep the whole conversation in the buffer. With `false` Claude runs fullscreen and the buffer only mirrors its screen.
- `fullscreen` (`false`): run Claude's fullscreen renderer, which `/buddy` needs, and still keep the whole conversation in the buffer. Claude gets a screen taller than the window, the blank rows between its conversation and its prompt box are left out, and the rows that leave the top of its view go to the history. A conversation resumed in this mode shows at first as far as that taller screen reaches; the rest is filled in at its start in the background, a page at a time while Claude is idle and nothing is typed (Claude's view pages back through it, unseen).
- `fullscreen_rows` (`1000`): how many rows taller than the window that screen is. Taller shows more of a resumed conversation at once and keeps more of what one redraw scrolls past, at some cost per redraw.

### Motions stay in their window

`gg` and `G` in the prompt box go to its first and last line; in the conversation, to its own. The page keys (`<C-d>`, `<C-u>`, `<C-f>`, `<C-b>`, `<PageUp>`, `<PageDown>`) scroll the window they are typed in, and a selection stays in the window it started in.

![gg and G in each window, page keys and a selection staying in the conversation](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-contained.gif)

### A bigger prompt box

`<C-g>` gives the prompt box the whole session, for a long prompt without the conversation in view; again to give it back. Claude's own ctrl+g, which opens an editor inside Claude, is not used.

![ctrl+g maximizing the prompt box and giving the space back](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-maximize.gif)

- `keys.maximize` (`<C-g>`).

### Questions from Claude

In insert mode, `j` and `k` (and the arrow keys) pick, option numbers pick, `<Space>` checks where several can be picked, `<CR>` confirms; other letters do nothing. On the free text option, typing starts after a second there, or at once with a type key or `<CR>`. The option keeps a cursor of its own: `<Esc>` goes back to picking without losing it, `h` `l` `w` `b` `e` `^` `$` `f` `t` move it, and `i`, `a`, `A`, `c`... type from it. While typing, the other options are dimmed; while picking, the typed text is (`BureaulessDim`).

![Picking with j and k, typing a free text answer, moving its cursor with ^ and typing there](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-question.gif)

- `auto_insert` (`true`): a dialog that opens while you are in normal mode in the session puts you in insert mode, and back when it closes. Ones Claude opens by itself ignore keys for a moment, so a key meant for normal mode cannot answer them.

### Permission prompts

`<Tab>` adds a note to the answer, which edits like the prompt, motions included.

![Tab amending a permission answer, edited with ciw](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-amend.gif)

### Resuming a conversation

As soon as `:BL /r ` (or `/resume`, or `--resume`) is typed, Neovim's completion menu lists this folder's conversations, newest first, each with its name in the color `/color` gave it (`BureaulessColorRed`, `BureaulessColorGreen`, ...) and when a prompt was last typed in it. Like Claude's own picker, it leaves out conversations that programs started through the SDK. `<Tab>` picks; the start of an id or a part of a name narrows the list. `:BL /r 0` takes the newest, `:BL /r <title>` one by its title.

`:BL /resume` with nothing after it opens Claude's own picker, where ctrl+a shows every folder. A conversation from another folder resumes in the same window, with Claude in that folder: no `cd`, no copying its id.

![The :BL /r menu, then Claude's picker taking a conversation from another folder, resumed in that folder](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-resume.gif)

### Links

`<CR>` on a link opens it, even where Claude shows only its label.

![Enter on a link opening it](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-links.gif)

- `keys.open_link` (`<CR>`). Others that work if `<CR>` is taken: `gx` (overrides Neovim's own URL opener with the hidden link target), `<leader>o`.

### Earlier prompts

`<M-r>` searches the prompts sent before, in this folder.

![M-r searching earlier prompts and taking one into the prompt](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-history.gif)

- `keys.shortcuts`: insert-mode keys and what Claude gets for them (`<M-r>` is ctrl+r, `<C-s>` puts the draft aside, `<C-t>` the task list, `<M-v>` pastes an image...).

### Claude's commands and panels

A `/command` typed in the prompt runs as in Claude, and the panels it opens take keys at once.

![/model opening its panel, picked with j and k, closed with ctrl+c](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-panels.gif)

- `keys.passthrough`: keys passed straight to Claude (`<S-Tab>`, `<M-p>`, `<M-t>`, and `<Tab>` in insert mode). Add `<C-n>` and `<C-p>` to `passthrough.i` to move through Claude's menus with them too.
- `keys.interrupt` (`<C-c>`): interrupt Claude, close a dialog. Where a dialog says "esc to close", the buffer shows this key instead.
- `keys.esc_interrupts` (`false`): also interrupt with `<Esc>` in normal mode.

### Files for an editor

Files Claude hands to `$EDITOR` (`/memory`, `/keybindings`) open in a split of this Neovim; closing it goes back to Claude.

![/memory opening the memory file in a split, edited and saved](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-editor.gif)

- `editor` (`true`): `false` leaves `$EDITOR` alone.

### Pastes

A terminal paste of many lines becomes Claude's `[Pasted text #N]` placeholder, as in Claude. Smaller pastes and puts are typed in, so every line stays editable.

![A 120-line paste folding into a placeholder, and three lines staying text](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/f-paste.gif)

- `fold_pastes` (100): how many lines make a paste a placeholder; `false` for never.

### Closing

Closing the window (`:q`) only hides the buffer, and Claude keeps running: `:b Bureauless` brings it back. `:BL /close` (or `/exit`) ends Claude, stops its background commands and puts back the buffer the window showed before; Claude's own `/exit` asks first when something still runs. Quitting Neovim ends Claude too, so Neovim refuses `:qa` while Claude is replying, waits for permission or has something in the background, like it does for unsaved changes; `:qa!` quits anyway.

`/background` moves Claude out of Neovim, so the buffer closes too. What Claude printed about it stays in a small buffer: Enter copies `claude attach <id>` to the clipboard and closes it. `:BL /attach <id>` brings the session back into a buffer.

- `on_close_pane` (`'hide'`): what closing the session's last window does. `'end'` ends Claude as `:BL /close` does (one still working keeps running, with a warning); a function is called with the session and decides:
  ```lua
  on_close_pane = function(session) if session.shadow == '' then session:close() end end,
  ```
- `on_close` (`nil`): `function(win, empty)`, called in each window a closed session showed, back on its earlier buffer (`empty` when there was none):
  ```lua
  on_close = function(win, empty) if empty then vim.cmd.edit('.') end end,
  ```
- `close_on_exit` (`true`): close the buffer when Claude ends by itself without an error, as after `/exit`.
- `guard_quit` (`true`): refuse `:qa` while Claude works.

### Commands

`:BL` starts a session; its own commands start with a `/`:

- `/resume [n|title|id]` (`/r`), `/continue`: start with `--resume` or `--continue`.
- `/close` (`/exit`): end the session.
- `/attach <id>`: bring back a session that went to the background.
- `/health`: `:checkhealth bureauless` (Neovim version, the terminal library, `claude`, tmux settings).
- `/debug`, `/reload`, `/reload!`: see [Reporting a bug](#reporting-a-bug) and [Working on the plugin](#working-on-the-plugin).

Anything else is a prompt: `:BL fix the tests` sends it to the session shown in the tab while that session has had only commands so far, and otherwise starts a new session with it. Any other `/word` is one of Claude's commands, sent the same way (`:BL /init`); one that Claude does not know is an error. Leading `-` words are `claude` flags and start a new session, with a prompt after `--`: `:BL --model haiku -- fix the tests`. `:help bureauless` has the reference.

### Terminal mappings

Mappings you made for terminal mode work in insert mode here too, as in a terminal: a key that opens a floating terminal opens it from the prompt as well.

- `terminal_maps` (`true`): `true` for all, a list of keys (`{ '<F12>' }`) for some, `false` for none. Keys the plugin maps itself keep their meaning.

## Configuration

Defaults:

```lua
require('bureauless').setup({
  cmd = { 'claude' },
  full_history = true,   -- keep the whole conversation in the buffer
  fullscreen = false,    -- Claude's fullscreen renderer (/buddy), the whole conversation still kept
  fullscreen_rows = 1000, -- rows its screen gets beyond the window's
  split = true,          -- the conversation and the prompt box as two windows
  editor = true,         -- open files for $EDITOR in a split of this Neovim
  close_on_exit = true,  -- close the buffer after /exit
  guard_quit = true,     -- no `:qa` while Claude works
  on_close = nil,        -- function(win, empty), see "Closing"
  on_close_pane = 'hide', -- 'hide', 'end' or function(session), see "Closing"
  on_split = nil,        -- function(win), see "Two windows on one buffer"
  env = {},
  auto_insert = true,    -- insert mode on start, and for dialogs opened in normal mode
  terminal_maps = true,  -- terminal-mode mappings in insert mode: true, false or a list of keys
  keys = {
    open_link = '<CR>',
    submit = '<CR>',
    newline = { '<C-j>', '<M-CR>', '<S-CR>', '<C-CR>' },
    delete_to_end = '<M-Del>',
    motions = {              -- insert mode, `false` gives a key back to Neovim
      ['<C-a>'] = 'line_start', ['<C-e>'] = 'line_end',
      ['<C-Right>'] = 'word_end', ['<M-Right>'] = 'word_end', ['<M-f>'] = 'word_end',
      ['<C-Left>'] = 'word_start', ['<M-Left>'] = 'word_start', ['<M-b>'] = 'word_start',
      ['<M-BS>'] = 'delete_word_start', ['<M-d>'] = 'delete_word_end', ['<C-Del>'] = 'delete_word_end',
    },
    conversation_top = '\\g', conversation_bottom = '\\G',
    interrupt = '<C-c>',
    maximize = '<C-g>', -- the prompt box takes the whole window, or gives it back
    esc_interrupts = false, -- also interrupt with <Esc> in normal mode
    passthrough = {
      n = { '<S-Tab>', '<M-p>', '<M-t>' },
      i = { '<S-Tab>', '<M-p>', '<M-t>', '<Tab>' },
    },
    shortcuts = {            -- insert mode: key = what Claude gets
      ['<C-_>'] = '<C-_>', ['<C-S-->'] = '<C-_>', ['<C-s>'] = '<C-s>', ['<C-b>'] = '<C-b>', ['<C-t>'] = '<C-t>',
      ['<M-v>'] = '<C-v>', ['<M-s>'] = '<C-x><C-s>', ['<M-r>'] = '<C-r>',
    },
  },
  redraw_interval = 16,
  fold_pastes = 100, -- a terminal paste of this many lines becomes Claude's placeholder (false: never)
  type_chunk = 64,
})
```

Set any key to `false` to disable it.

## How it works

The plugin starts `claude` itself and reads everything it prints. That output goes through a terminal emulator you never see: the one Neovim itself uses for `:terminal`, called through LuaJIT FFI (libvterm up to 0.13, libghostty-vt from 0.14). On every redraw (batched to about 60 per second, so Claude's animations stay smooth), the emulator's screen is copied into the buffer with its colors, and lines that scroll off the top are kept above it as the conversation history.

Each character of a link label (OSC 8) knows its target: libghostty-vt keeps links itself, and for libvterm, which drops them, they are read from the output stream before it reaches the emulator. They become extmarks with a `url`, which is also what makes them clickable in terminals that support it.

The prompt box rows are replaced by the prompt text, one buffer line per prompt line. When you edit those lines, the plugin compares the text before and after and sends Claude only the keystrokes for the difference (arrows to get there, backspaces, the new text). When Claude changes the prompt itself (history, completion, submit), the plugin reads it back from the screen.

`full_history = true` runs Claude with `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1`, which keeps it out of fullscreen mode so its output scrolls like a normal program's. `fullscreen = true` sets it to `0` and `CLAUDE_CODE_NO_FLICKER=1` instead, and gives Claude a screen 300 rows taller than the window: Claude draws its conversation only where it shows, so what scrolls past between two redraws is only ever seen on a screen that tall. The rows that leave the top of that screen are kept as history by comparing each redraw with the one before.

Each session buffer has `vim.b.bureauless_job_pid`, the pid of the `claude` process it shows, for tools that look at what Neovim has open. It is cleared when Claude exits. `vim.b.terminal_job_pid` is not set, since plugins take it to mean a real `:terminal`.

## Limitations

- Relies on Neovim internals (the terminal emulator's symbols and struct layouts; libghostty-vt's are checked against its own description when the plugin loads) and on an undocumented Claude Code environment variable. Both are covered by the test suite, which also runs on a schedule against the latest Claude Code.
- Neovim's own undo history is off in the buffer: `u` and `<C-r>` in normal mode and `<C-_>` in insert mode undo and redo edits of the prompt instead.
- Claude is started with an empty `TMUX` variable, because it stops marking its redraws inside tmux. Set `env = { TMUX = vim.env.TMUX }` to pass it on.
- Claude wraps long prompt lines itself. When it fills the prompt on its own with one from an earlier session, a wrapped line cannot always be told apart from a real line break, so the buffer may show a space where the prompt has a line break. Editing sends only the difference and leaves the rest as Claude has it.
- In the buffer a paste placeholder acts as in Claude: text typed into it goes after it, and deleting part of it deletes the whole paste, which `<C-_>` brings back. Tabs become blanks, since Claude takes none.
- History lines keep the width they had when they scrolled off.

## Working on the plugin

`:BL /reload` reloads the plugin's Lua code and moves every open session onto it, in the same window. Claude keeps running, so a reply in progress goes on, and the screen, the conversation and the prompt typed so far stay as they were. `:BL /reload!` restarts Claude as well, on the same conversation (`claude --resume`) and with the prompt typed so far; a reply in progress is cut off. A session started before updating the plugin is restarted on its first reload either way.

![A half typed prompt, :BL /reload, and the same session going on with typing](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/dev-reload.gif)

The recordings in this README are made by `.github/record/run.sh` from a real Neovim and Claude Code, answered by the test suite's stand-in API, and published with `.github/record/publish.sh`.

## Reporting a bug

When the buffer and Claude disagree, run `:BL /debug` right away, before closing or reloading anything. It saves Claude's hidden screen, the plugin's state, the keys it sent and Claude's recent raw output to a file in Neovim's state folder (`~/.local/state/nvim/bureauless/`), readable only by you, and prints its path. The file holds conversation text: read it before attaching it to an issue.

![:BL /debug writing a report, then the report opened](https://raw.githubusercontent.com/c0dorna/bureauless.nvim/assets/dev-debug.gif)

## Tests

```sh
nvim --headless --clean -l tests/run.lua unit
nvim --headless --clean -l tests/run.lua integration  # needs claude installed
```

The integration tests run the real `claude` with a configuration of its own, against a local stand-in for the API (`tests/fake_api.lua`) that gives the answers written in the tests. They need no login and use no tokens.

## License

MIT
