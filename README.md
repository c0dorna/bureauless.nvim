# neo-claude

[![tests](https://github.com/paulo-granthon/neo-claude/actions/workflows/tests.yml/badge.svg)](https://github.com/paulo-granthon/neo-claude/actions/workflows/tests.yml)
[![claude-code compatibility](https://github.com/paulo-granthon/neo-claude/actions/workflows/compat.yml/badge.svg)](https://github.com/paulo-granthon/neo-claude/actions/workflows/compat.yml)

Claude Code inside a regular Neovim buffer, not a terminal buffer.

Claude's own interface keeps running and keeps its own keys, but what you look at is a normal buffer: every motion, search, visual mode, yank and register works on the whole conversation, and Claude's prompt box is just a few editable lines in it.

- Normal, insert, visual and visual-line modes behave as in any buffer. `jk`, `<Esc>` or whatever you use to leave insert mode works, because it is real insert mode.
- The whole conversation lives in the buffer: `gg` goes to the start of the session, `/` searches all of it.
- `a`, `A`, `i`, `I`, `o` and `O` from anywhere jump to the last position you had in the prompt box and act from there.
- Edits in the prompt box (`ciw`, `dd`, `"ap`, `.`, macros...) are sent to Claude as keystrokes.
- `<CR>` on a link opens it, even when Claude shows only the label.
- Claude's keys you choose (`<S-Tab>`, `<M-p>`, `<M-t>` by default) are passed straight through.

## Requirements

- Neovim 0.12 or later, built with LuaJIT (the official builds are).
- [Claude Code](https://code.claude.com) installed as `claude` and logged in.

## Install

With lazy.nvim:

```lua
{ 'paulo-granthon/neo-claude', cmd = 'NeoClaude', opts = {} }
```

## Usage

`:NeoClaude [args]` starts Claude Code in the current window. Arguments go to `claude`, e.g. `:NeoClaude --model haiku` or `:NeoClaude --resume`.

| Mode | Key | Action |
|---|---|---|
| normal | `a` `A` `i` `I` `o` `O` | Insert in the prompt box, from the last known position when the cursor is elsewhere |
| normal | `<CR>` | Open the link under the cursor, otherwise the normal `<CR>` |
| insert (prompt box) | `<CR>` | Send the prompt |
| normal, insert | `<C-c>` | Interrupt Claude |
| normal, insert | `<S-Tab>` `<M-p>` `<M-t>` | Passed to Claude (mode cycle, model picker, thinking) |
| insert (prompt box) | `<Tab>` `<C-n>` `<C-p>` | Passed to Claude (completion, menu down/up) |

Insert mode inside the prompt box never leaves it: backspace at its start does nothing, and `<Up>` on its first line or `<Down>` on its last go to Claude, which recalls its prompt history.

When Claude shows a dialog or menu instead of the prompt box (permission prompts, `/resume`, `/model`...), you land in normal mode:

| Mode | Key | Action |
|---|---|---|
| normal | `j` `k` `<Down>` `<Up>` | Move through the menu while the cursor is on its options; elsewhere, and up from the first option, they move the cursor as usual |
| normal | `<CR>` | Select |
| normal | `a` `i`... | Type into the dialog (a search field, numbered choices): characters, arrows, `<BS>`, `<CR>` and ctrl chords go to Claude |
| insert | your usual way out (`<Esc>`, `jk`...) | Back to normal mode in the dialog |
| normal, insert | `<C-c>` | Esc for Claude: clears the search, then closes the dialog |

A free text option that is selected ("Type something else" in a question) is edited like the prompt box: motions, operators, registers and insert mode mappings all work in it. `<CR>` in insert mode sends the answer.

When the dialog closes while you type into it, you continue in the prompt box.

## Configuration

Defaults:

```lua
require('neo-claude').setup({
  cmd = { 'claude' },
  full_history = true,   -- keep the whole conversation in the buffer (see below)
  env = {},
  keys = {
    open_link = '<CR>',
    submit = '<CR>',
    newline = { '<C-j>', '<M-CR>', '<S-CR>', '<C-CR>' },
    interrupt = '<C-c>',
    esc_interrupts = false, -- also interrupt with <Esc> in normal mode
    passthrough = {
      n = { '<S-Tab>', '<M-p>', '<M-t>' },
      i = { '<S-Tab>', '<M-p>', '<M-t>', '<Tab>', '<C-n>', '<C-p>' },
    },
  },
  redraw_interval = 16,
  type_chunk = 64,
})
```

`<C-j>` and `<M-CR>` start a new line in any terminal. `<S-CR>` and `<C-CR>` only work where the terminal tells them apart from `<CR>`; inside tmux that needs `set -s extended-keys on`.

Set any key to `false` to disable it. Other keys that work as link openers if `<CR>` is taken: `gx` (overrides Neovim's own URL opener with the hidden link target), `<leader>o`.

## How it works

The plugin starts `claude` itself and reads everything it prints. That output goes through a terminal emulator you never see: Neovim's own libvterm, the one behind `:terminal`, called through LuaJIT FFI. On every redraw (batched to about 60 per second, so Claude's animations stay smooth), the emulator's screen is copied into the buffer with its colors, and lines that scroll off the top are kept above it as the conversation history.

Links are read from the output stream (OSC 8) before they reach the emulator, so each character of a link label knows its target. They become extmarks with a `url`, which is also what makes them clickable in terminals that support it.

The prompt box rows are replaced by the prompt text, one buffer line per prompt line. When you edit those lines, the plugin compares the text before and after and sends Claude only the keystrokes for the difference (arrows to get there, backspaces, the new text). When Claude changes the prompt itself (history, completion, submit), the plugin reads it back from the screen.

`full_history = true` runs Claude with `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1`, which keeps it out of fullscreen mode so its output scrolls like a normal program's. With `false`, Claude runs fullscreen and the buffer only mirrors what is on screen.

## Limitations

- Relies on Neovim internals (libvterm symbols and struct layouts) and on an undocumented Claude Code environment variable. Both are covered by the test suite, which also runs on a schedule against the latest Claude Code.
- Undo is disabled in the buffer.
- Claude is started with an empty `TMUX` variable, because it stops marking its redraws inside tmux. Set `env = { TMUX = vim.env.TMUX }` to pass it on.
- Claude wraps long prompt lines itself. When it fills the prompt on its own (history recall, for example), a wrapped line cannot always be told apart from a real line break; the next edit then rewrites the whole prompt instead of just the difference.
- Large pastes become Claude's `[Pasted text #N]` placeholder, as they do in Claude itself.
- History lines keep the width they had when they scrolled off.

## Working on the plugin

`:NeoClaudeReload` reloads the plugin's Lua code and restarts every open session on it, in the same window and on the same conversation (`claude --resume`). A reply in progress is cut off.

## Tests

```sh
nvim --headless --clean -l tests/run.lua unit
nvim --headless --clean -l tests/run.lua integration  # needs claude installed
```

The integration tests run the real `claude` with a configuration of its own, against a local stand-in for the API (`tests/fake_api.lua`) that gives the answers written in the tests. They need no login and use no tokens.

## License

MIT
