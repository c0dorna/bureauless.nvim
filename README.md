# <img src=".github/assets/bureauless.png" height="120" align="center" alt=""> Bureauless

**Claude Code without the terminal bureaucracy.**

[![tests](https://github.com/c0dorna/bureauless.nvim/actions/workflows/tests.yml/badge.svg)](https://github.com/c0dorna/bureauless.nvim/actions/workflows/tests.yml)
[![claude-code compatibility](https://github.com/c0dorna/bureauless.nvim/actions/workflows/compat.yml/badge.svg)](https://github.com/c0dorna/bureauless.nvim/actions/workflows/compat.yml)

<sub>Claude Code in a dedicated Neovim buffer, not a terminal buffer.</sub>

An unofficial plugin, not affiliated with or endorsed by Anthropic. Claude and Claude Code are trademarks of Anthropic.

Claude's own interface keeps running and keeps its own keys, but what you look at is a normal buffer: every motion, search, visual mode, yank and register works on the whole conversation, and Claude's prompt box is just a few editable lines in it.

![Typing a prompt, editing it with Vim motions, sending it, then searching the answer and yanking its code before typing a follow-up](.github/assets/demo.gif)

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

`:BL` (or `:Bureauless`, the same command) starts Claude Code in the current window. Its own commands start with a `/`: `:BL /resume` (or `/r`) and `:BL /continue` start it with `--resume` or `--continue`, and `:BL /close` (or `/exit`) ends it (see [Closing](#closing)). `:BL /resume` also takes a conversation by its place in Claude's list, `0` being the newest, by its title, or by its id. As soon as `:BL /resume ` (or `/r`, or `--resume`) is typed, Neovim's completion menu lists the ids, newest first, with each conversation's name beside it in the color `/color` gave it (`BureaulessColorRed`, `BureaulessColorGreen`, ...), when a prompt was last typed in it ("2026-12-29 14:52 · 1h ago"), and the selected one marked. Like Claude's own picker, it lists only the current folder's conversations, leaving out those that programs started through the SDK; `<Tab>` picks, and typing the start of an id or a part of a name narrows the list (Neovim 0.12 and later).

Anything else is a prompt: `:BL fix the tests` sends it to the session shown in the tab while that session has had only commands so far, and otherwise starts a new session with it. Any other `/word` is one of Claude's commands, sent the same way (`:BL /init`); one that Claude does not know is an error. Leading `-` words are `claude` flags and start a new session, with a prompt after `--`: `:BL --model haiku -- fix the tests`.

For the plugin itself: `:BL /health` runs `:checkhealth bureauless` (Neovim version, the terminal library, `claude`, tmux settings), `:BL /debug` saves a report for a bug report (see [Reporting a bug](#reporting-a-bug)), and `:BL /reload` is for [working on the plugin](#working-on-the-plugin). `:help bureauless` has the reference.

The session shows as two windows on its buffer: the conversation above, and below it the prompt box with Claude's mode line, or a dialog when one is open, always in view however far up the conversation is scrolled. `<C-w>k` and `<C-w>j` (and any mapping of yours to them) move between the two, as do `j`, `k` and any motion past the border between them; coming from another window always lands on the prompt. The one with the focus gets a frame in the background, the text keeping its colors: the prompt box's border rows and the window's first and last columns in `BureaulessFocus` (cyan), or the conversation's first and last rows and columns in `BureaulessFocusLog` (yellow). A selection stays in the window it started in, and the page keys (`<PageUp>`, `<PageDown>`, `<C-f>`, `<C-b>`, `<C-d>`, `<C-u>`) scroll the window they are typed in without leaving it. `:q` in either closes both. Splitting either one divides the whole session and opens an empty buffer in the new window, which `on_split = function(win) ... end` can change. `split = false` keeps one window.

There are only Neovim's own modes. Normal mode moves around, insert mode talks to Claude:

| | Normal mode | Insert mode |
|---|---|---|
| Prompt box | Every motion, scrolling, search, yank, in the whole buffer | Types the prompt; the cursor stays in the box |
| Question, permission prompt, menu | The same; nothing is picked by accident | Arrow keys, `j` and `k` pick an option, `<CR>` confirms (or checks it, where several can be picked); nothing is typed until a type key asks for it |
| ...with a text field in focus | The same, and the field can be edited like any text | Types into the field; `<Up>` and `<Down>` at its edges go to the other options, `<Esc>` and `<C-c>` go back to picking |

The buffer is named after the session, `Bureauless | <session name>`. The status line shows the session's name on the left and `Bureauless @ <directory>` on the right: Neovim's own, and vim-airline's in place of the file name and type. For any other status line, `b:bureauless_name` and `b:bureauless_place` hold the same two parts.

Each session runs in Neovim's current directory when it starts. A conversation from another directory, picked in `/resume` after ctrl+a shows every project, resumes in the same window, in its own directory: Claude would exit and ask for `cd <directory> && claude --resume <id>`, and the session runs that for you, without copying it or changing Neovim's own directory.

A new session starts in insert mode in the prompt box, ready for typing. When a dialog opens while you are in normal mode in Claude's window, you go to insert mode, where it takes keys, and back to normal mode when it closes (`auto_insert = false` turns both off). Dialogs you open yourself, like a `/` command's panel or the picker of `:BL /resume`, take keys at once. Ones Claude opens by itself, such as permission prompts, ignore keys for a second, so a key meant for normal mode cannot answer them; `:` still opens the command line. In insert mode, a dialog that opens or closes leaves you there.

Mappings you made for terminal mode work in insert mode here too, as in a terminal: a key that opens a floating terminal opens it from the prompt as well (`terminal_maps`).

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
| normal, insert | `<C-g>` | Give the prompt box the whole window, for typing without the conversation in view; again to give it back. Claude's own ctrl+g, an editor inside Claude, is not used |
| normal, insert | `<S-Tab>` `<M-p>` `<M-t>` | Passed to Claude (mode cycle, model picker, thinking). In a dialog only from insert mode |
| insert | `<M-Del>` | Delete to the end of the line; at the end of a line, join the next one to it |
| insert | `<C-a>` `<C-e>` | Go to the start or end of the line |
| insert | `<C-Left>` `<C-Right>` | Move by word as Claude does, forward to the end of the word. Also with Alt, and `<M-b>` `<M-f>` |
| insert | `<M-BS>` `<M-d>` | Delete back to the start of the word, or on to its end |
| insert | `<Tab>` | Passed to Claude (completion) |
| insert | `<C-_>` `<C-S-->` | Undo the last edit of the prompt |
| insert | `<C-s>` | Put the draft aside; on an empty prompt, bring it back |
| insert | `<C-b>` | Move the running command or agent to the background |
| insert | `<C-t>` | Show or hide Claude's task list |
| insert | `<M-v>` | Paste an image from the clipboard |
| insert | `<M-s>`, or `<C-CR>` while messages are queued | Send queued messages and the draft now |
| insert | `<M-r>` | Search earlier prompts |

In a dialog, insert mode picks and types nothing by accident. `<Up>`, `<Down>`, `j` and `k` move between the options (also `<PageUp>` and `<PageDown>`), `<Left>`, `<Right>`, `<Tab>` and `<S-Tab>` between the questions of a set, `<Space>` toggles, option numbers pick, `<CR>` confirms (or checks, where several can be picked) and `<Esc>` goes to normal mode. Other menus also take their own ctrl and alt chords (ctrl+a "all projects" in `/resume`); questions take none, and ctrl+g, which would open an editor inside Claude, does nothing anywhere. Other letters do nothing. Where the last line of a dialog says "esc to close", the buffer shows the key that does it here, `<C-c>`. While picking, the cursor is hidden (needs `termguicolors`), except on a free text option.

Typing only starts on purpose. On a question's free text option ("Type something else"), a type key (`a` `i` `A` `I` `o` `O` `c` `C`) or `<CR>` starts typing, and so does staying on the option for a second. The option keeps a cursor of its own, shown while picking: where typing stopped, or normal mode left it, even after moving off the option and back. `<CR>`, the second and `i` type there; the other type keys do what they do in normal mode from it (`a` after it, `A` at the end of its line, `c` waits for a motion). While picking on the option, `h` `l` `w` `b` `e` `W` `B` `E` `^` `$` `f` `F` `t` `T` `;` `,` `<Home>` and `<End>` move that cursor; `j`, `k` and the other keys above still pick. While typing into it the other options are dimmed (not the question or its tabs), and otherwise its text is (`BureaulessDim`). A search, such as the one in `/resume`, takes typing after a type key too (or `/` where the menu says "/ to search"), since `<CR>` confirms the selected entry. Leaving insert mode while typing (`<Esc>`, `<C-c>`, or a mapping such as `jk`) goes back to picking, and on the free text option the second starts again only once you move off it and back; another `<Esc>` goes to normal mode. In normal mode on the free text option, `i`, `a` and `A` type into it at once.

When a dialog comes up while you are typing, it ignores your keys until you pause for a moment, so that they cannot answer a question you have not read. Panels you open yourself with a command, such as `/usage`, take keys at once.

Files that Claude hands to an editor (`/memory`, `/keybindings`) open in a split of your Neovim. Close the split to go back to Claude.

## Closing

Closing the window (`:q`) only hides the buffer, and Claude keeps running: `:b Bureauless` brings it back. To end Claude with its last window instead, set `on_close_pane = 'end'` (a session that is still working keeps running, with a warning), or give a function, called with the session:

```lua
on_close_pane = 'end',
-- or decide yourself, e.g. end it only when nothing is typed in the prompt:
on_close_pane = function(session) if session.shadow == '' then session:close() end end,
```
 Quitting Neovim ends it, together with the reply and the commands it is running; `/resume` brings back the conversation, not those. So Neovim refuses `:qa` while Claude is replying, waits for permission or has something in the background, like it does for unsaved changes. `:qa!` quits anyway, and `guard_quit = false` turns this off.

`:BL /close` ends Claude, stops its background commands, removes the buffer and puts back the buffer the window showed before. `/exit` does the same, but Claude asks first when something still runs. The conversation is kept by Claude, for `/resume`. To do something else with the window, for example open the file explorer when there was nothing in it before:

```lua
on_close = function(win, empty) if empty then vim.cmd.edit('.') end end
```

`/background` moves Claude out of Neovim, so the buffer closes too. What Claude printed about it stays in a small buffer: Enter copies `claude attach <id>` to the clipboard and closes it. `:BL /attach <id>` brings the session back into a buffer.

## Configuration

Defaults:

```lua
require('bureauless').setup({
  cmd = { 'claude' },
  full_history = true,   -- keep the whole conversation in the buffer (see below)
  split = true,          -- the conversation and the prompt box as two windows
  editor = true,         -- open files for $EDITOR in a split of this Neovim
  close_on_exit = true,  -- close the buffer after /exit
  guard_quit = true,     -- no `:qa` while Claude works
  on_close = nil,        -- function(win, empty), see "Closing"
  on_close_pane = 'hide', -- 'hide', 'end' or function(session), see "Closing"
  on_split = nil,        -- function(win), see "Usage"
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
      ['<M-BS>'] = 'delete_word_start', ['<M-d>'] = 'delete_word_end',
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

Add `'<C-n>'` and `'<C-p>'` to `passthrough.i` to move through Claude's menus and prompt history with them as well.

`<C-j>` and `<M-CR>` start a new line in any terminal. `<S-CR>` and `<C-CR>` only work where the terminal tells them apart from `<CR>`; inside tmux that needs `set -s extended-keys on`.

Set any key to `false` to disable it. Other keys that work as link openers if `<CR>` is taken: `gx` (overrides Neovim's own URL opener with the hidden link target), `<leader>o`.

## How it works

The plugin starts `claude` itself and reads everything it prints. That output goes through a terminal emulator you never see: the one Neovim itself uses for `:terminal`, called through LuaJIT FFI (libvterm up to 0.13, libghostty-vt from 0.14). On every redraw (batched to about 60 per second, so Claude's animations stay smooth), the emulator's screen is copied into the buffer with its colors, and lines that scroll off the top are kept above it as the conversation history.

Each character of a link label (OSC 8) knows its target: libghostty-vt keeps links itself, and for libvterm, which drops them, they are read from the output stream before it reaches the emulator. They become extmarks with a `url`, which is also what makes them clickable in terminals that support it.

The prompt box rows are replaced by the prompt text, one buffer line per prompt line. When you edit those lines, the plugin compares the text before and after and sends Claude only the keystrokes for the difference (arrows to get there, backspaces, the new text). When Claude changes the prompt itself (history, completion, submit), the plugin reads it back from the screen.

`full_history = true` runs Claude with `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1`, which keeps it out of fullscreen mode so its output scrolls like a normal program's. With `false`, Claude runs fullscreen and the buffer only mirrors what is on screen.

Each session buffer has `vim.b.bureauless_job_pid`, the pid of the `claude` process it shows, for tools that look at what Neovim has open. It is cleared when Claude exits. `vim.b.terminal_job_pid` is not set, since plugins take it to mean a real `:terminal`.

## Limitations

- Relies on Neovim internals (the terminal emulator's symbols and struct layouts; libghostty-vt's are checked against its own description when the plugin loads) and on an undocumented Claude Code environment variable. Both are covered by the test suite, which also runs on a schedule against the latest Claude Code.
- Neovim's undo is disabled in the buffer. `<C-_>` in insert mode undoes edits of the prompt through Claude.
- Claude is started with an empty `TMUX` variable, because it stops marking its redraws inside tmux. Set `env = { TMUX = vim.env.TMUX }` to pass it on.
- Claude wraps long prompt lines itself. When it fills the prompt on its own with one from an earlier session, a wrapped line cannot always be told apart from a real line break, so the buffer may show a space where the prompt has a line break. Editing sends only the difference and leaves the rest as Claude has it.
- Text put or pasted into the prompt is typed into Claude like any edit, so every line of it stays editable. Only a terminal paste of `fold_pastes` lines or more (100) reaches Claude as a paste and becomes its `[Pasted text #N]` placeholder, as in Claude itself. In the buffer the placeholder acts as in Claude: text typed into it goes after it, and deleting part of it deletes the whole paste, which `<C-_>` brings back. Tabs become blanks, since Claude takes none.
- History lines keep the width they had when they scrolled off.

## Working on the plugin

`:BL /reload` reloads the plugin's Lua code and restarts every open session on it, in the same window, on the same conversation (`claude --resume`) and with the prompt typed so far. A reply in progress is cut off.

## Reporting a bug

When the buffer and Claude disagree, run `:BL /debug` right away, before closing or reloading anything. It saves Claude's hidden screen, the plugin's state, the keys it sent and Claude's recent raw output to a file readable only by you, and prints its path. The file holds conversation text: read it before attaching it to an issue.

## Tests

```sh
nvim --headless --clean -l tests/run.lua unit
nvim --headless --clean -l tests/run.lua integration  # needs claude installed
```

The integration tests run the real `claude` with a configuration of its own, against a local stand-in for the API (`tests/fake_api.lua`) that gives the answers written in the tests. They need no login and use no tokens.

## License

MIT
