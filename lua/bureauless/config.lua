local M = {}

M.defaults = {
  --- Command used to start Claude Code. `:BL` flags are appended.
  cmd = { 'claude' },
  --- Keep Claude out of fullscreen mode so the whole conversation lands in the buffer
  --- (sets CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1). With `false`, the buffer only
  --- mirrors the visible screen.
  full_history = true,
  --- Run Claude's fullscreen renderer (`/tui fullscreen`), which `/buddy` needs, and still keep
  --- the whole conversation in the buffer: Claude gets a screen taller than the window, and the
  --- rows that leave its top are kept as history. Overrides `full_history`.
  fullscreen = false,
  --- Rows Claude's fullscreen view gets beyond the window's. Its conversation is drawn only where
  --- it shows, so this is how much of a resumed conversation shows at once (the rest is filled
  --- in while Claude is idle), and how much one redraw can scroll past and still be kept.
  --- Taller costs more per redraw.
  fullscreen_rows = 1000,
  --- Open files that Claude hands to $EDITOR (/memory, /keybindings) in a split of this
  --- Neovim. Closing the split goes back to Claude. `false` leaves $EDITOR alone.
  editor = true,
  --- Show the session as two windows on its buffer: the conversation above, the prompt box
  --- (or a dialog) below, always in view. `false` keeps one window.
  split = true,
  --- Close the buffer when Claude ends by itself without an error, as after /exit.
  close_on_exit = true,
  --- Refuse to quit Neovim, as for a file with changes, while Claude is replying, waits for
  --- permission, or runs something in the background. `:qa!` quits anyway.
  guard_quit = true,
  --- Called in each window that showed a closed session, as on_close(win, empty). The window
  --- is back on the buffer it had before; `empty` is true when there was none.
  on_close = nil,
  --- What closing the last window that shows a session does: 'hide' keeps Claude running in
  --- the hidden buffer (`:b Bureauless` brings it back), 'end' ends it as `:BL /close` does
  --- (unless it is still working), or a function, called as on_close_pane(session).
  on_close_pane = 'hide',
  --- Called in the window split off a session's window, as on_split(win). The split divides
  --- the whole session (both its windows) and starts on an empty buffer, which this may change.
  on_split = nil,
  --- Extra environment variables for the Claude process.
  env = {},
  --- Go to insert mode when a session starts, in its prompt box, and when a dialog opens while
  --- in normal mode in Claude's window (and back when it closes). A dialog Claude opens by
  --- itself ignores keys for a moment, except `:`.
  auto_insert = true,
  --- Make terminal-mode mappings work in insert mode in Claude's buffer, as they would in a
  --- terminal: `true` for all, a list of keys (`{ '<F12>' }`) for some, `false` for none.
  --- Keys that the plugin maps itself keep their own meaning.
  terminal_maps = true,
  keys = {
    --- Normal mode: open the link under the cursor, falling back to the key's default.
    open_link = '<CR>',
    --- Insert mode inside the prompt box: send the prompt.
    submit = '<CR>',
    --- Insert mode inside the prompt box: start a new line. Many terminals (and tmux
    --- without `extended-keys`) send a plain <CR> for <S-CR> and <C-CR>.
    newline = { '<C-j>', '<M-CR>', '<S-CR>', '<C-CR>' },
    --- Insert mode: delete from the cursor to the end of the line.
    --- At the end of a line, join the next one to it.
    delete_to_end = '<M-Del>',
    --- Insert mode: moving and deleting as in Claude, where a word is letters and digits only
    --- and moving forward stops after the word. `false` gives a key back to Neovim.
    motions = {
      ['<C-a>'] = 'line_start',
      ['<C-e>'] = 'line_end',
      ['<C-Right>'] = 'word_end',
      ['<M-Right>'] = 'word_end',
      ['<M-f>'] = 'word_end',
      ['<C-Left>'] = 'word_start',
      ['<M-Left>'] = 'word_start',
      ['<M-b>'] = 'word_start',
      ['<M-BS>'] = 'delete_word_start',
      ['<M-d>'] = 'delete_word_end',
      ['<C-Del>'] = 'delete_word_end',
    },
    --- Normal mode: first and last line of the conversation (`gg` and `G` stay in the prompt box).
    conversation_top = '\\g',
    conversation_bottom = '\\G',
    --- Any mode: interrupt Claude (sends Esc to it).
    interrupt = '<C-c>',
    --- Normal and insert mode: give the prompt box the whole window, for typing without the
    --- conversation in view; again to give it back. Takes the place of Claude's ctrl+g, which
    --- would open an editor inside Claude.
    maximize = '<C-g>',
    --- Normal mode <Esc> also interrupts Claude when true.
    esc_interrupts = false,
    --- Keys forwarded to Claude as-is. `n` applies in normal mode anywhere in the
    --- buffer, `i` in insert mode inside the prompt box.
    passthrough = {
      n = { '<S-Tab>', '<M-p>', '<M-t>' },
      i = { '<S-Tab>', '<M-p>', '<M-t>', '<Tab>' },
    },
    --- Insert mode: more of Claude's shortcuts, as key = what Claude gets. `false` disables one.
    shortcuts = {
      ['<C-_>'] = '<C-_>', -- undo the last edit of the prompt
      ['<C-S-->'] = '<C-_>', -- the same, as ctrl+shift+minus arrives with extended keys
      ['<C-s>'] = '<C-s>', -- put the draft aside; on an empty prompt, bring it back
      ['<C-b>'] = '<C-b>', -- move the running command or agent to the background
      ['<C-t>'] = '<C-t>', -- show or hide the task list
      ['<M-v>'] = '<C-v>', -- paste an image from the clipboard
      ['<M-s>'] = '<C-x><C-s>', -- send queued messages and the draft now
      ['<M-r>'] = '<C-r>', -- search earlier prompts
    },
  },
  --- Milliseconds between screen refreshes while Claude is drawing.
  redraw_interval = 16,
  --- A terminal paste (<C-S-v>, a middle click) of at least this many lines goes to Claude as a
  --- paste, which it folds into a "[Pasted text]" placeholder. Lines inside a placeholder can
  --- no longer be edited in the buffer. Smaller pastes, and puts from a register (`p`), are
  --- typed like any edit. `false`: never fold.
  fold_pastes = 100,
  --- Bytes per write when typing into Claude. Larger single writes are treated by
  --- Claude as a paste and may be collapsed into a "[Pasted text]" placeholder.
  type_chunk = 64,
}

--- What `<C-n>`/`<C-p>` send when added to `passthrough.i`: they move through Claude's menus
--- and its prompt history.
M.insert_remap = { ['<C-n>'] = '<Down>', ['<C-p>'] = '<Up>' }

M.options = vim.deepcopy(M.defaults)

function M.setup(opts)
  M.options = vim.tbl_deep_extend('force', vim.deepcopy(M.defaults), opts or {})
  return M.options
end

return M
