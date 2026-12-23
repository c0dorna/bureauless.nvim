-- Recorded by tests/record_term.lua from libvterm.
return {
  cleared = 0,
  cursor = { 5, 4 },
  cursor_visible = true,
  pushed = { {
      col_bytes = { 1, 1, 4, 5, 8, 9, 10, 10, 14, 15, 16,
        [0] = 0
      },
      runs = { { 0, 16, {} } },
      text = "a界b─c 😀 x"
    } },
  rows = { {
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
      col_bytes = { 0, 6, 7, 7, 13, 14, 14, 22, 23, 23, 31,
        [0] = 0
      },
      runs = { { 0, 31, {} } },
      text = "⚠️ ✔️ 👍🏽 🇧🇷"
    }, {
      col_bytes = { 0, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27,
        [0] = 0
      },
      runs = { { 0, 20, {} } },
      text = "👨‍👩‍👧 z"
    } }
}
