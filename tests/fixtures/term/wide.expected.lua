-- Recorded by tests/record_term.lua from libvterm.
return {
  cleared = 0,
  cursor = { 4, 2 },
  cursor_visible = true,
  pushed = {},
  rows = { {
      col_bytes = { 1, 1, 4, 5, 8, 9, 10, 10, 14, 15, 16,
        [0] = 0
      },
      runs = { { 0, 16, {} } },
      text = "a界b─c 😀 x"
    }, {
      col_bytes = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11,
        [0] = 0
      },
      runs = { { 0, 11, {} } },
      text = "abcdefghijk"
    }, {
      col_bytes = { 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
        [0] = 0
      },
      runs = { { 0, 3, {} } },
      text = "界"
    }, {
      col_bytes = { 0, 3, 3, 6, 6, 9, 9, 12, 12, 15, 15,
        [0] = 0
      },
      runs = { { 0, 18, {} } },
      text = "漢字漢字漢字"
    }, {
      col_bytes = { 0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
        [0] = 0
      },
      runs = { { 0, 3, {} } },
      text = "漢"
    }, {
      col_bytes = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11,
        [0] = 0
      },
      runs = {},
      text = ""
    } }
}
