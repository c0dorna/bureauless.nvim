-- Hidden terminal emulator on Neovim 0.14: its bundled libghostty-vt, through LuaJIT FFI.
--
-- The declarations below follow libghostty-vt 1.1.0's public headers. The library
-- describes its own types at run time (`ghostty_type_json`), so `M.check()` compares every
-- struct declared here with it and refuses to run on a layout it does not match.
local ffi = require('ffi')
local bit = require('bit')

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
typedef struct { uint16_t mode; bool value; } GhosttyTerminalModeConfig;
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
GhosttyResult ghostty_grid_ref_row(const GhosttyGridRef *ref, GhosttyRow *out_row);
GhosttyResult ghostty_row_get(GhosttyRow row, int32_t data, void *out);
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
  'GhosttyRenderStateCursor', 'GhosttyRenderStateColors', 'GhosttyTerminalModeConfig',
}

-- Enum values read, by type. Their numbers come from the library's description.
local ENUMS = {
  Result = 'OUT_OF_SPACE',
  TerminalOption = 'SCROLLBACK_MAX_LINES SCROLLBACK_MAX_BYTES MODE_DEFAULT RESIZE_PULL_SCROLLBACK'
    .. ' WRITE_PTY TITLE_CHANGED',
  TerminalData = 'COLS SCROLLBACK_ROWS ACTIVE_SCREEN CURSOR_VISIBLE CURSOR_X CURSOR_Y TITLE',
  TerminalScreen = 'ALTERNATE',
  PointTag = 'VIEWPORT HISTORY',
  RowData = 'WRAP_CONTINUATION',
  CellData = 'WIDE CONTENT_TAG COLOR_PALETTE COLOR_RGB HAS_HYPERLINK',
  CellWide = 'WIDE SPACER_HEAD SPACER_TAIL',
  CellContentTag = 'BG_COLOR_PALETTE BG_COLOR_RGB',
  RenderStateData = 'ROW_ITERATOR',
  RenderStateDirty = 'FALSE',
  RenderStateOption = 'DIRTY',
  RenderStateRowData = 'CELLS DIRTY',
  RenderStateRowOption = 'DIRTY',
  RenderStateRowCellsData = 'RAW STYLE GRAPHEMES_BUF',
}

--- ENUMS with their values from a type description, or nil and the first name it lacks.
local function enums(t)
  local k = {}
  for name, list in pairs(ENUMS) do
    local values = (t.types['Ghostty' .. name] or {}).values or {}
    k[name] = {}
    for v in list:gmatch('%S+') do
      if not values[v] then return nil, name .. '.' .. v end
      k[name][v] = values[v]
    end
  end
  return k
end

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
  local _, missing = enums(t)
  if missing then
    return ('libghostty-vt %s: no %s; this Neovim is newer than Bureauless supports')
      :format(t.library_version or '?', missing)
  end
end

-- Enum constants come from the library's own description (see `consts`), these are #defines.
local FLAG_BOLD, FLAG_ITALIC, FLAG_FAINT, FLAG_INVERSE, FLAG_STRIKE = 1, 2, 4, 16, 64
local COLOR_NONE, COLOR_PALETTE = 0, 1
local SCROLLBACK_LINES = 10000
local ERASE_HISTORY = '\27[3J'
local MODE_GRAPHEME_CLUSTER = 2027 -- DEC private mode: emoji sequences take the width Claude expects

local K -- ENUMS read from the library, once
local function consts()
  K = K or assert(enums(type_info()))
  return K
end

--- UTF-8 for one codepoint.
local function utf8(cp)
  if cp < 0x80 then return string.char(cp) end
  if cp < 0x800 then return string.char(0xc0 + bit.rshift(cp, 6), 0x80 + bit.band(cp, 0x3f)) end
  if cp < 0x10000 then
    return string.char(0xe0 + bit.rshift(cp, 12), 0x80 + bit.band(bit.rshift(cp, 6), 0x3f), 0x80 + bit.band(cp, 0x3f))
  end
  return string.char(0xf0 + bit.rshift(cp, 18), 0x80 + bit.band(bit.rshift(cp, 12), 0x3f),
    0x80 + bit.band(bit.rshift(cp, 6), 0x3f), 0x80 + bit.band(cp, 0x3f))
end

-- Colors 16 to 255 as libvterm computes them, so 0.14 shows what 0.12 and 0.13 show.
local PALETTE = {}
for i = 16, 231 do
  local n = i - 16
  PALETTE[i] = ('#%02x%02x%02x'):format(math.floor(n / 36) * 0x33, math.floor(n / 6) % 6 * 0x33, n % 6 * 0x33)
end
for i = 232, 255 do
  local v = math.floor((i - 232) * 255 / 23)
  PALETTE[i] = ('#%02x%02x%02x'):format(v, v, v)
end

local function color(tag, value)
  if tag == COLOR_NONE then return nil end
  if tag == COLOR_PALETTE then return value.palette < 16 and value.palette or PALETTE[value.palette] end
  return ('#%02x%02x%02x'):format(value.rgb.r, value.rgb.g, value.rgb.b)
end

local scratch = {
  style = ffi.new('GhosttyStyle'), cell = ffi.new('GhosttyCell[1]'), u32 = ffi.new('uint32_t[1]'),
  i32 = ffi.new('int32_t[1]'), u16 = ffi.new('uint16_t[1]'), u64 = ffi.new('uint64_t[1]'), bool = ffi.new('bool[1]'),
  graphemes = ffi.new('GhosttyCodepointBuffer'), str = ffi.new('GhosttyString'), point = ffi.new('GhosttyPoint'),
  ref = ffi.new('GhosttyGridRef'), written = ffi.new('size_t[1]'), rgb = ffi.new('GhosttyColorRgb'),
  u8 = ffi.new('uint8_t[1]'), row = ffi.new('GhosttyRow[1]'), coord = ffi.new('GhosttyPointCoordinate'),
}

-- Buffers that grow when the library answers OUT_OF_SPACE with the size it needs.
local cps, uri, uri_cap = nil, ffi.new('uint8_t[1024]'), 1024
local function grow_cps(n)
  cps = ffi.new('uint32_t[?]', n)
  scratch.graphemes.ptr, scratch.graphemes.cap = cps, n
end
grow_cps(8)

--- The first n codepoints of `cps` as UTF-8, or a space when there are none.
local function grapheme(n)
  if n < 2 then return n == 1 and utf8(cps[0]) or ' ' end
  local parts = {}
  for i = 0, n - 1 do parts[i + 1] = utf8(cps[i]) end
  return table.concat(parts)
end

--- @param opts bureauless.VtermOpts
function M.new(opts)
  local k = consts()
  local self = setmetatable({ rows = opts.rows, cols = opts.cols, lines = {}, dims = {}, cursor_visible = true,
    on_clipboard = opts.on_clipboard, on_scrollback = opts.on_scrollback, on_clear = opts.on_clear, held = '',
    cur = { 0, 0 } }, M)
  local h = ffi.new('void*[1]')
  assert(C.ghostty_terminal_new(nil, h, opts.cols, opts.rows) == 0, 'ghostty_terminal_new failed')
  self.t = h[0]
  assert(C.ghostty_render_state_new(nil, h) == 0)
  self.state = h[0]
  assert(C.ghostty_render_state_row_iterator_new(nil, h) == 0)
  self.iter = ffi.new('void*[1]', h[0])
  assert(C.ghostty_render_state_row_cells_new(nil, h) == 0)
  self.cells = ffi.new('void*[1]', h[0])
  local opt = k.TerminalOption
  C.ghostty_terminal_set(self.t, opt.SCROLLBACK_MAX_LINES, ffi.new('uint64_t[1]', SCROLLBACK_LINES))
  -- The byte limit (10,000 by default) would otherwise cap the history at a few hundred rows.
  C.ghostty_terminal_set(self.t, opt.SCROLLBACK_MAX_BYTES, ffi.new('uint64_t[1]', 0xffffffffffffffffULL))
  -- Also the default a full reset (RIS) goes back to.
  C.ghostty_terminal_set(self.t, opt.MODE_DEFAULT, ffi.new('GhosttyTerminalModeConfig', MODE_GRAPHEME_CLUSTER, true))
  -- like libvterm here: a taller screen does not take rows back from the history
  C.ghostty_terminal_set(self.t, opt.RESIZE_PULL_SCROLLBACK, ffi.new('bool[1]', false))
  if opts.on_output then
    self.out_cb = ffi.cast('GhosttyTerminalWritePtyFn', function(_, _, data, len)
      opts.on_output(ffi.string(data, len))
    end)
    C.ghostty_terminal_set(self.t, opt.WRITE_PTY, self.out_cb)
  end
  self.title_cb = ffi.cast('GhosttyTerminalTitleChangedFn', function() self.title_changed = true end)
  C.ghostty_terminal_set(self.t, opt.TITLE_CHANGED, self.title_cb)
  self.row_ref = ffi.new('GhosttyGridRef')
  self.splitter = require('bureauless.osc').new({ links = false })
  self:_update()
  return self
end

function M:close()
  if not self.t then return end
  for _, cb in ipairs({ 'out_cb', 'title_cb' }) do if self[cb] then self[cb]:free(); self[cb] = nil end end
  if self.anchor then C.ghostty_tracked_grid_ref_free(self.anchor[0]); self.anchor = nil end
  C.ghostty_render_state_row_cells_free(self.cells[0])
  C.ghostty_render_state_row_iterator_free(self.iter[0])
  C.ghostty_render_state_free(self.state)
  C.ghostty_terminal_free(self.t)
  self.t = nil
end

--- The URI of the link on cell (x, y) of the viewport, or of the history, or nil.
function M:_uri(x, y, viewport)
  local k = consts()
  scratch.point.tag = viewport == false and k.PointTag.HISTORY or k.PointTag.VIEWPORT
  scratch.point.value.coordinate.x, scratch.point.value.coordinate.y = x, y
  if C.ghostty_terminal_grid_ref(self.t, scratch.point, scratch.ref) ~= 0 then return nil end
  local r = C.ghostty_grid_ref_hyperlink_uri(scratch.ref, uri, uri_cap, scratch.written)
  if r == k.Result.OUT_OF_SPACE then
    uri_cap = tonumber(scratch.written[0])
    uri = ffi.new('uint8_t[?]', uri_cap)
    r = C.ghostty_grid_ref_hyperlink_uri(scratch.ref, uri, uri_cap, scratch.written)
  end
  return r == 0 and ffi.string(uri, scratch.written[0]) or nil
end

--- Reads the row the iterator is on into a line table, and the dim flag of each column.
function M:_read_current(y)
  local k = consts()
  local cd, wide = k.RenderStateRowCellsData, k.CellWide
  C.ghostty_render_state_row_get(self.iter[0], k.RenderStateRowData.CELLS, self.cells)
  local cells, dims, x = {}, {}, 0
  while x < self.cols and C.ghostty_render_state_row_cells_next(self.cells[0]) do
    C.ghostty_render_state_row_cells_get(self.cells[0], cd.RAW, scratch.cell)
    C.ghostty_render_state_row_cells_get(self.cells[0], cd.STYLE, scratch.style)
    C.ghostty_cell_get(scratch.cell[0], k.CellData.WIDE, scratch.i32)
    local w, s = scratch.i32[0], ' '
    if w ~= wide.SPACER_HEAD and w ~= wide.SPACER_TAIL then
      local g = scratch.graphemes
      if C.ghostty_render_state_row_cells_get(self.cells[0], cd.GRAPHEMES_BUF, g) == k.Result.OUT_OF_SPACE then
        grow_cps(tonumber(g.len))
        C.ghostty_render_state_row_cells_get(self.cells[0], cd.GRAPHEMES_BUF, g)
      end
      s = grapheme(tonumber(g.len))
    end
    local cell, dim = self:_cell(s, w, x, y, scratch.cell[0], scratch.style, true)
    cells[x + 1] = cell
    dims[x] = dim
    x = x + 1
  end
  for i = x, self.cols - 1 do cells[i + 1] = { text = ' ', width = 1, attrs = {} } end
  return require('bureauless.term.line').build(self.cols, function(i) return cells[i + 1] end), dims
end

--- One cell as line.build takes it, and whether it is dim. `viewport`: (x, y) is a viewport
--- position (for its link), else a history one.
function M:_cell(text, w, x, y, cellval, st, viewport)
  local k = consts()
  local wide = k.CellWide
  local flags = st.flags
  local bg = color(st.bg_color.tag, st.bg_color.value)
  if not bg then -- an erase with a background color leaves it in the cell, not the style
    C.ghostty_cell_get(cellval, k.CellData.CONTENT_TAG, scratch.i32)
    local tag = scratch.i32[0]
    if tag == k.CellContentTag.BG_COLOR_PALETTE then
      C.ghostty_cell_get(cellval, k.CellData.COLOR_PALETTE, scratch.u8)
      bg = scratch.u8[0] < 16 and scratch.u8[0] or PALETTE[scratch.u8[0]]
    elseif tag == k.CellContentTag.BG_COLOR_RGB then
      C.ghostty_cell_get(cellval, k.CellData.COLOR_RGB, scratch.rgb)
      bg = ('#%02x%02x%02x'):format(scratch.rgb.r, scratch.rgb.g, scratch.rgb.b)
    end
  end
  C.ghostty_cell_get(cellval, k.CellData.HAS_HYPERLINK, scratch.bool)
  local dim = bit.band(flags, FLAG_FAINT) ~= 0
  return { text = text, width = w == wide.WIDE and 2 or 1, attrs = {
    fg = color(st.fg_color.tag, st.fg_color.value),
    bg = bg,
    bold = bit.band(flags, FLAG_BOLD) ~= 0 or nil,
    italic = bit.band(flags, FLAG_ITALIC) ~= 0 or nil,
    underline = bit.band(bit.rshift(flags, 8), 7) ~= 0 or nil,
    reverse = bit.band(flags, FLAG_INVERSE) ~= 0 or nil,
    strikethrough = bit.band(flags, FLAG_STRIKE) ~= 0 or nil,
    dim = dim or nil,
    url = scratch.bool[0] and self:_uri(x, y, viewport) or nil,
  } }, dim
end

--- History row y (0 is the oldest) as a line table.
function M:_history_row(y)
  local k = consts()
  local wide = k.CellWide
  local cells, ref = {}, self.row_ref
  scratch.point.tag = k.PointTag.HISTORY
  scratch.point.value.coordinate.x, scratch.point.value.coordinate.y = 0, y
  -- Looking a cell up walks the history pages: look the row up once, then step along it.
  local found = C.ghostty_terminal_grid_ref(self.t, scratch.point, ref) == 0
  -- Never step past the row Ghostty has, whatever width this side expects.
  C.ghostty_terminal_get(self.t, k.TerminalData.COLS, scratch.u16)
  local width = math.min(self.cols, scratch.u16[0])
  for x = 0, self.cols - 1 do
    ref.x = x
    local cell = { text = ' ', width = 1, attrs = {} }
    if found and x < width and C.ghostty_grid_ref_cell(ref, scratch.cell) == 0
      and C.ghostty_grid_ref_style(ref, scratch.style) == 0 then
      C.ghostty_cell_get(scratch.cell[0], k.CellData.WIDE, scratch.i32)
      local w, s, n = scratch.i32[0], ' ', scratch.written
      if w ~= wide.SPACER_HEAD and w ~= wide.SPACER_TAIL then
        local r = C.ghostty_grid_ref_graphemes(ref, cps, scratch.graphemes.cap, n)
        if r == k.Result.OUT_OF_SPACE then
          grow_cps(tonumber(n[0]))
          r = C.ghostty_grid_ref_graphemes(ref, cps, scratch.graphemes.cap, n)
        end
        if r == 0 then s = grapheme(tonumber(n[0])) end
      end
      cell = self:_cell(s, w, x, y, scratch.cell[0], scratch.style, false)
    end
    cells[x + 1] = cell
  end
  return require('bureauless.term.line').build(self.cols, function(i) return cells[i + 1] end)
end

--- Number of rows in the history.
function M:_history_count()
  C.ghostty_terminal_get(self.t, consts().TerminalData.SCROLLBACK_ROWS, scratch.u64)
  return tonumber(scratch.u64[0])
end

--- Puts the anchor on the newest history row, or drops it when there is no history.
function M:_set_anchor(count)
  local k = consts()
  if count == 0 then
    if self.anchor then C.ghostty_tracked_grid_ref_free(self.anchor[0]); self.anchor = nil end
    return
  end
  local p = ffi.new('GhosttyPoint')
  p.tag = k.PointTag.HISTORY
  p.value.coordinate.x, p.value.coordinate.y = 0, count - 1
  if self.anchor then
    C.ghostty_tracked_grid_ref_set(self.anchor[0], self.t, p)
  else
    local h = ffi.new('void*[1]')
    if C.ghostty_terminal_grid_ref_track(self.t, p, h) == 0 then self.anchor = h end
  end
end

--- Whether history row y continues the row above it.
function M:_continues(y)
  local k = consts()
  scratch.point.tag = k.PointTag.HISTORY
  scratch.point.value.coordinate.x, scratch.point.value.coordinate.y = 0, y
  return C.ghostty_terminal_grid_ref(self.t, scratch.point, scratch.ref) == 0
    and C.ghostty_grid_ref_row(scratch.ref, scratch.row) == 0
    and C.ghostty_row_get(scratch.row[0], k.RowData.WRAP_CONTINUATION, scratch.bool) == 0 and scratch.bool[0]
end

--- Reports the history rows added since the last call, oldest first. The anchor sits on the
--- newest row reported: rows after it are new; when it is gone (dropped at the cap, or erased,
--- which `write` reports itself), every row the history has now is new. After a resize, rows
--- that continue the anchor's are its own, rewrapped, and a lost anchor leaves nothing to tell
--- new rows by. Nothing is reported while the alternate screen is shown: like libvterm, it has
--- no history of its own.
function M:_report_history(resized)
  local k = consts()
  C.ghostty_terminal_get(self.t, k.TerminalData.ACTIVE_SCREEN, scratch.i32)
  if scratch.i32[0] == k.TerminalScreen.ALTERNATE then return end
  local count, from = self:_history_count(), resized and math.huge or 0
  if self.anchor and C.ghostty_tracked_grid_ref_has_value(self.anchor[0])
    and C.ghostty_tracked_grid_ref_point(self.anchor[0], k.PointTag.HISTORY, scratch.coord) == 0 then
    from = scratch.coord.y + 1
    while resized and from < count and self:_continues(from) do from = from + 1 end
  end
  if self.on_scrollback then
    for y = from, count - 1 do self.on_scrollback(self:_history_row(y)) end
  end
  self:_set_anchor(count)
end

--- Brings the render state up to date and reads the rows that changed.
function M:_update()
  local k = consts()
  C.ghostty_render_state_update(self.state, self.t)
  C.ghostty_render_state_get(self.state, k.RenderStateData.ROW_ITERATOR, self.iter)
  local y, no = 0, ffi.new('bool[1]', false)
  while C.ghostty_render_state_row_iterator_next(self.iter[0]) do
    C.ghostty_render_state_row_get(self.iter[0], k.RenderStateRowData.DIRTY, scratch.bool)
    if scratch.bool[0] or not self.lines[y] then
      self.lines[y], self.dims[y] = self:_read_current(y)
      C.ghostty_render_state_row_set(self.iter[0], k.RenderStateRowOption.DIRTY, no)
    end
    y = y + 1
  end
  scratch.i32[0] = k.RenderStateDirty.FALSE
  C.ghostty_render_state_set(self.state, k.RenderStateOption.DIRTY, scratch.i32)
  local td = k.TerminalData
  C.ghostty_terminal_get(self.t, td.CURSOR_VISIBLE, scratch.bool)
  self.cursor_visible = scratch.bool[0]
  C.ghostty_terminal_get(self.t, td.CURSOR_Y, scratch.u16)
  self.cur[1] = scratch.u16[0]
  C.ghostty_terminal_get(self.t, td.CURSOR_X, scratch.u16)
  self.cur[2] = scratch.u16[0]
  if self.title_changed then
    self.title_changed = false
    if C.ghostty_terminal_get(self.t, td.TITLE, scratch.str) == 0 then
      self.title = ffi.string(scratch.str.ptr, scratch.str.len)
    end
  end
end

--- Feeds program output. OSC 52 is taken out first so both backends treat it alike.
function M:write(data)
  if not self.t then return end
  for _, part in ipairs(self.splitter:feed(data)) do
    if part.text then
      -- History rows pushed before an erase (CSI 3J) in the same write are reported first, then
      -- the clear. An erase cut across two writes is held back until it is whole.
      local text, at = self.held .. part.text, 1
      self.held = ''
      while true do
        local e = text:find(ERASE_HISTORY, at, true)
        if not e then break end
        C.ghostty_terminal_vt_write(self.t, text:sub(at, e - 1), e - at)
        self:_report_history()
        C.ghostty_terminal_vt_write(self.t, ERASE_HISTORY, #ERASE_HISTORY)
        if self.on_clear then self.on_clear() end
        self:_set_anchor(0)
        at = e + #ERASE_HISTORY
      end
      for n = #ERASE_HISTORY - 1, 1, -1 do
        if #text - at + 1 >= n and text:sub(-n) == ERASE_HISTORY:sub(1, n) then
          self.held = text:sub(-n)
          text = text:sub(1, -n - 1)
          break
        end
      end
      C.ghostty_terminal_vt_write(self.t, text:sub(at), #text - at + 1)
    elseif self.on_clipboard then
      self.on_clipboard(part.clip)
    end
  end
  self:_report_history()
  local k = consts()
  C.ghostty_terminal_get(self.t, k.TerminalData.ACTIVE_SCREEN, scratch.i32)
  self.altscreen = scratch.i32[0] == k.TerminalScreen.ALTERNATE
  self:_update()
end

function M:resize(rows, cols)
  if not self.t or C.ghostty_terminal_resize(self.t, cols, rows, 1, 1) ~= 0 then return end
  self.rows, self.cols = rows, cols
  self:_report_history(true)
  self.lines, self.dims = {}, {}
  self:_update()
end

-- These call C functions that call back into Lua, which LuaJIT does not support from
-- compiled code. So they are only ever interpreted.
for _, f in ipairs({ M.new, M.resize, M.write }) do jit.off(f, true) end

--- Row r read afresh from the screen, bypassing the kept rows (for tests).
function M:_read_row(r)
  local k = consts()
  C.ghostty_render_state_update(self.state, self.t)
  C.ghostty_render_state_get(self.state, k.RenderStateData.ROW_ITERATOR, self.iter)
  for _ = 0, r do C.ghostty_render_state_row_iterator_next(self.iter[0]) end
  return (self:_read_current(r))
end

--- One screen row as a line table. The same table is returned until the row changes.
function M:row(r) return self.lines[r] end

function M:cell_dim(r, c) return (self.dims[r] or {})[c] == true end

--- 0-based cursor row and column.
function M:cursor() return self.cur[1], self.cur[2] end

return M
