-- Hidden terminal emulator on Neovim 0.14: its bundled libghostty-vt, through LuaJIT FFI.
--
-- The declarations below follow libghostty-vt 1.1.0's public headers. The library
-- describes its own types at run time (`ghostty_type_json`), so `M.check()` compares every
-- struct declared here with it and refuses to run on a layout it does not match.
local ffi = require('ffi')

local ok_cdef, cdef_err = pcall(ffi.cdef, [[
typedef int32_t GhosttyResult;
typedef void *GhosttyTerminal;
typedef void *GhosttyRenderState;
typedef void *GhosttyRenderStateRowIterator;
typedef void *GhosttyRenderStateRowCells;
typedef void *GhosttyTrackedGridRef;
typedef uint64_t GhosttyCell;
typedef uint64_t GhosttyRow;
typedef struct { uint8_t r, g, b; } GhosttyColorRgb;
typedef union { uint8_t palette; GhosttyColorRgb rgb; } GhosttyStyleColorValue;
typedef struct { uint8_t tag; GhosttyStyleColorValue value; } GhosttyStyleColor;
typedef struct {
  GhosttyStyleColor fg_color, bg_color, underline_color; uint16_t flags; uint16_t reserved;
} GhosttyStyle;
typedef struct { const uint8_t *ptr; size_t len; } GhosttyString;
typedef struct { uint32_t *ptr; size_t cap; size_t len; } GhosttyCodepointBuffer;
typedef struct { uint16_t x; uint32_t y; } GhosttyPointCoordinate;
typedef union { GhosttyPointCoordinate coordinate; uint64_t _padding[2]; } GhosttyPointValue;
typedef struct { int32_t tag; GhosttyPointValue value; } GhosttyPoint;
typedef struct { void *node; uint16_t x; uint16_t y; } GhosttyGridRef;
typedef struct {
  size_t size; bool viewport_has_value; uint16_t viewport_x; uint16_t viewport_y; bool wide_tail;
  bool visible; bool blinking; bool password_input; int32_t visual_style;
} GhosttyRenderStateCursor;
typedef struct {
  size_t size; GhosttyColorRgb background, foreground, cursor; bool cursor_has_value;
  GhosttyColorRgb palette[256];
} GhosttyRenderStateColors;
typedef void (*GhosttyTerminalWritePtyFn)(GhosttyTerminal, void *, const uint8_t *, size_t);
typedef void (*GhosttyTerminalTitleChangedFn)(GhosttyTerminal, void *);

const char *ghostty_type_json(void);
GhosttyResult ghostty_terminal_new(const void *allocator, GhosttyTerminal *terminal, uint16_t cols, uint16_t rows);
void ghostty_terminal_free(GhosttyTerminal terminal);
GhosttyResult ghostty_terminal_resize(GhosttyTerminal terminal, uint16_t cols, uint16_t rows, uint32_t cw, uint32_t ch);
GhosttyResult ghostty_terminal_set(GhosttyTerminal terminal, int32_t option, const void *value);
GhosttyResult ghostty_terminal_get(GhosttyTerminal terminal, int32_t data, void *out);
void ghostty_terminal_vt_write(GhosttyTerminal terminal, const uint8_t *data, size_t len);
GhosttyResult ghostty_terminal_grid_ref(GhosttyTerminal terminal, GhosttyPoint point, GhosttyGridRef *out_ref);
GhosttyResult ghostty_terminal_grid_ref_track(GhosttyTerminal terminal, GhosttyPoint point, GhosttyTrackedGridRef *out);
GhosttyResult ghostty_render_state_new(const void *allocator, GhosttyRenderState *state);
void ghostty_render_state_free(GhosttyRenderState state);
GhosttyResult ghostty_render_state_update(GhosttyRenderState state, GhosttyTerminal terminal);
GhosttyResult ghostty_render_state_get(GhosttyRenderState state, int32_t data, void *out);
GhosttyResult ghostty_render_state_set(GhosttyRenderState state, int32_t option, const void *value);
GhosttyResult ghostty_render_state_row_iterator_new(const void *allocator, GhosttyRenderStateRowIterator *out);
void ghostty_render_state_row_iterator_free(GhosttyRenderStateRowIterator iterator);
bool ghostty_render_state_row_iterator_next(GhosttyRenderStateRowIterator iterator);
GhosttyResult ghostty_render_state_row_get(GhosttyRenderStateRowIterator iterator, int32_t data, void *out);
GhosttyResult ghostty_render_state_row_set(GhosttyRenderStateRowIterator iterator, int32_t option, const void *value);
GhosttyResult ghostty_render_state_row_cells_new(const void *allocator, GhosttyRenderStateRowCells *out);
void ghostty_render_state_row_cells_free(GhosttyRenderStateRowCells cells);
bool ghostty_render_state_row_cells_next(GhosttyRenderStateRowCells cells);
GhosttyResult ghostty_render_state_row_cells_get(GhosttyRenderStateRowCells cells, int32_t data, void *out);
GhosttyResult ghostty_grid_ref_cell(const GhosttyGridRef *ref, GhosttyCell *out_cell);
GhosttyResult ghostty_grid_ref_style(const GhosttyGridRef *ref, GhosttyStyle *out_style);
GhosttyResult ghostty_grid_ref_graphemes(const GhosttyGridRef *ref, uint32_t *buf, size_t len, size_t *out_written);
GhosttyResult ghostty_grid_ref_hyperlink_uri(const GhosttyGridRef *ref, uint8_t *buf, size_t len, size_t *out_written);
void ghostty_tracked_grid_ref_free(GhosttyTrackedGridRef ref);
bool ghostty_tracked_grid_ref_has_value(GhosttyTrackedGridRef ref);
GhosttyResult ghostty_tracked_grid_ref_point(GhosttyTrackedGridRef ref, int32_t tag, GhosttyPointCoordinate *out);
GhosttyResult ghostty_tracked_grid_ref_set(GhosttyTrackedGridRef ref, GhosttyTerminal terminal, GhosttyPoint point);
GhosttyResult ghostty_cell_get(GhosttyCell cell, int32_t data, void *out);
]])

local C = ffi.C

local M = {}
M.__index = M

-- Structs declared above, checked against the library's own description of them.
local STRUCTS = {
  'GhosttyColorRgb', 'GhosttyStyleColorValue', 'GhosttyStyleColor', 'GhosttyStyle', 'GhosttyString',
  'GhosttyCodepointBuffer', 'GhosttyPointCoordinate', 'GhosttyPointValue', 'GhosttyPoint', 'GhosttyGridRef',
  'GhosttyRenderStateCursor', 'GhosttyRenderStateColors',
}

local info -- the decoded type description, once read
local function type_info(json)
  if json then return vim.json.decode(json) end
  info = info or vim.json.decode(ffi.string(C.ghostty_type_json()))
  return info
end

function M.version()
  local ok, t = pcall(type_info)
  return 'libghostty-vt ' .. (ok and t.library_version or '?')
end

--- Returns nil when the bindings match this Neovim's libghostty-vt, or why not.
--- @param json? string a type description to check against instead of the library's
function M.check(json)
  if not ok_cdef and not tostring(cdef_err):match('attempt to redefine') then
    return 'ffi.cdef failed: ' .. tostring(cdef_err)
  end
  if not pcall(function() return C.ghostty_type_json end) then
    return 'symbol ghostty_type_json not exported by this nvim binary (libghostty-vt builds, 0.14, are supported)'
  end
  local ok, t = pcall(type_info, json)
  if not ok or type(t) ~= 'table' or type(t.types) ~= 'table' then
    return 'unreadable libghostty-vt type description'
  end
  local function differs(name, what, got, want)
    return ('libghostty-vt %s: %s layout differs (%s: %s vs %s); this Neovim is newer than Bureauless supports')
      :format(t.library_version or '?', name, what, tostring(got), tostring(want))
  end
  for _, name in ipairs(STRUCTS) do
    local d = t.types[name]
    if not d then return differs(name, 'missing', 'none', 'struct') end
    if d.size ~= ffi.sizeof(name) then return differs(name, 'size', d.size, ffi.sizeof(name)) end
    for field, f in pairs(d.fields or {}) do
      local off = ffi.offsetof(name, field)
      if off ~= f.offset then return differs(name, field, f.offset, off) end
    end
  end
end

function M.new()
  error('the libghostty-vt backend is not complete yet', 2)
end

return M
