-- Hidden terminal emulator: Neovim's own libvterm, driven through LuaJIT FFI.
--
-- Neovim links libvterm statically and exports its symbols, so the same emulator
-- that powers `:terminal` is reachable without any extra dependency. None of this
-- is a public API: struct layouts below mirror src/nvim/vterm/vterm_defs.h and are
-- checked at startup by `M.check()` and by the compatibility test suite.
local ffi = require('ffi')
local bit = require('bit')

local ok_cdef, cdef_err = pcall(ffi.cdef, [[
typedef struct VTerm VTerm;
typedef struct VTermState VTermState;
typedef struct VTermScreen VTermScreen;
typedef struct { int row; int col; } VTermPos;
typedef struct { int start_row; int end_row; int start_col; int end_col; } VTermRect;
typedef union {
  uint8_t type;
  struct { uint8_t type, red, green, blue; } rgb;
  struct { uint8_t type, idx; } indexed;
} VTermColor;
typedef struct {
  unsigned int bold:1; unsigned int underline:2; unsigned int italic:1; unsigned int blink:1;
  unsigned int reverse:1; unsigned int conceal:1; unsigned int strike:1; unsigned int font:4;
  unsigned int dwl:1; unsigned int dhl:2; unsigned int small:1; unsigned int baseline:2;
  unsigned int dim:1; unsigned int overline:1;
} VTermScreenCellAttrs;
typedef struct {
  uint32_t schar; char width; VTermScreenCellAttrs attrs; VTermColor fg, bg; int uri;
} VTermScreenCell;
typedef union {
  int boolean; int number; struct { const char *str; uint64_t bits; int t; } string; VTermColor color;
} VTermValue;
typedef struct {
  void *damage, *moverect, *movecursor, *settermprop, *bell, *resize, *theme;
  int (*sb_pushline)(int cols, const VTermScreenCell *cells, void *user);
  void *sb_popline;
  int (*sb_clear)(void *user);
} VTermScreenCallbacks;
typedef void VTermOutputCallback(const char *s, size_t len, void *user);

VTerm *vterm_new(int rows, int cols);
void vterm_free(VTerm *vt);
void vterm_set_utf8(VTerm *vt, int is_utf8);
void vterm_set_size(VTerm *vt, int rows, int cols);
size_t vterm_input_write(VTerm *vt, const char *bytes, size_t len);
VTermScreen *vterm_obtain_screen(VTerm *vt);
VTermState *vterm_obtain_state(VTerm *vt);
void vterm_screen_set_damage_merge(VTermScreen *screen, int size);
void vterm_screen_flush_damage(VTermScreen *screen);
void vterm_screen_reset(VTermScreen *screen, int hard);
void vterm_screen_enable_altscreen(VTermScreen *screen, int altscreen);
void vterm_screen_set_callbacks(VTermScreen *screen, const VTermScreenCallbacks *cbs, void *user);
int vterm_screen_get_cell(const VTermScreen *screen, VTermPos pos, VTermScreenCell *cell);
void vterm_screen_convert_color_to_rgb(const VTermScreen *screen, VTermColor *col);
void vterm_state_get_cursorpos(const VTermState *state, VTermPos *cursorpos);
int vterm_state_set_penattr(VTermState *state, int attr, int type, VTermValue *val);
void vterm_output_set_callback(VTerm *vt, VTermOutputCallback *func, void *user);
void vterm_mouse_move(VTerm *vt, int row, int col, int mod);
void vterm_mouse_button(VTerm *vt, int button, bool pressed, int mod);
size_t schar_get(char *buf_out, uint32_t sc);
]])

local C = ffi.C
local osc = require('bureauless.osc')

local VTERM_ATTR_URI, VTERM_VALUETYPE_INT = 13, 2
local VTERM_PROP_CURSORVISIBLE, VTERM_PROP_TITLE = 1, 4
local VTERM_DAMAGE_ROW = 1
local COLOR_INDEXED, COLOR_DEFAULT_FG, COLOR_DEFAULT_BG = 0x01, 0x02, 0x04

local M = {}
M.__index = M

--- Returns nil when the FFI bindings are usable, or an error message.
function M.check()
  if not ok_cdef and not tostring(cdef_err):match('attempt to redefine') then
    return 'ffi.cdef failed: ' .. tostring(cdef_err)
  end
  for _, sym in ipairs({ 'vterm_new', 'vterm_screen_get_cell', 'vterm_state_set_penattr', 'schar_get' }) do
    if not pcall(function() return C[sym] end) then
      return ('symbol %s not exported by this nvim binary (libvterm builds, 0.12 and 0.13, are supported)'):format(sym)
    end
  end
  if ffi.sizeof('VTermScreenCell') ~= 24 then
    return ('unexpected VTermScreenCell size %d'):format(ffi.sizeof('VTermScreenCell'))
  end
end

local scratch_cell = ffi.new('VTermScreenCell')
local scratch_pos = ffi.new('VTermPos')
local scratch_color = ffi.new('VTermColor')
local schar_buf = ffi.new('char[32]')

local function schar_str(sc)
  if sc == 0 then return ' ' end
  return ffi.string(schar_buf, C.schar_get(schar_buf, sc))
end

--- @class bureauless.VtermOpts
--- @field rows integer
--- @field cols integer
--- @field on_output? fun(s: string)
--- @field on_scrollback? fun(line: table)
--- @field on_clear? fun()
--- @field on_clipboard? fun(base64: string) text a program put on the clipboard (OSC 52)

--- @param opts bureauless.VtermOpts
function M.new(opts)
  local self = setmetatable({ rows = opts.rows, cols = opts.cols, urls = {}, url_ids = {}, lines = {},
    on_clipboard = opts.on_clipboard }, M)
  self.vt = ffi.gc(C.vterm_new(opts.rows, opts.cols), C.vterm_free)
  C.vterm_set_utf8(self.vt, 1)
  self.screen = C.vterm_obtain_screen(self.vt)
  self.state = C.vterm_obtain_state(self.vt)
  -- Callbacks must be set before the reset so the screen allocates scrollback handling.
  self.cbs = ffi.new('VTermScreenCallbacks')
  if opts.on_scrollback then
    self.sb_cb = ffi.cast('int (*)(int, const VTermScreenCell*, void*)', function(cols, cells)
      opts.on_scrollback(self:_cells_to_line(cols, function(i) return cells[i] end))
      return 1
    end)
    self.cbs.sb_pushline = self.sb_cb
  end
  if opts.on_clear then
    self.clear_cb = ffi.cast('int (*)(void*)', function() opts.on_clear(); return 1 end)
    self.cbs.sb_clear = self.clear_cb
  end
  -- Claude shows the cursor only while a text field has the focus.
  self.cursor_visible = true
  self.prop_cb = ffi.cast('int (*)(int, VTermValue*, void*)', function(prop, val)
    if prop == VTERM_PROP_CURSORVISIBLE then
      self.cursor_visible = val.boolean ~= 0
    elseif prop == VTERM_PROP_TITLE then
      -- may come in pieces; `bits` is the length (30 bits), then "first" and "last" flags
      local bits = tonumber(val.string.bits % 2 ^ 32)
      local text = ffi.string(val.string.str, bits % 2 ^ 30)
      self.title_part = bit.band(bits, 2 ^ 30) ~= 0 and text or (self.title_part or '') .. text
      if bit.band(bits, 2 ^ 31) ~= 0 then self.title, self.title_part = self.title_part, nil end
    end
    return 1
  end)
  self.cbs.settermprop = ffi.cast('void*', self.prop_cb)
  -- Rows that change are read again; `lines` keeps the others. The callback takes a struct
  -- of four ints by value, which LuaJIT cannot receive: it arrives in two registers, except
  -- on Windows, where a pointer is passed.
  -- The first row always counts: libvterm can merge a change into an empty area before it
  -- and then report that area as still empty (\e[1J on the top row).
  local function damage(first, last)
    for r = first, math.max(first, last - 1) do self.lines[r] = nil end
    return 1
  end
  if ffi.os == 'Windows' then
    self.damage_cb = ffi.cast('int (*)(const int*, void*)', function(rect) return damage(rect[0], rect[1]) end)
  else
    self.damage_cb = ffi.cast('int (*)(uint64_t, uint64_t, void*)', function(rows)
      return damage(tonumber(rows % 2 ^ 32), tonumber(rows / 2 ^ 32))
    end)
  end
  self.cbs.damage = ffi.cast('void*', self.damage_cb)
  C.vterm_screen_set_callbacks(self.screen, self.cbs, nil)
  C.vterm_screen_set_damage_merge(self.screen, VTERM_DAMAGE_ROW)
  C.vterm_screen_enable_altscreen(self.screen, 1)
  C.vterm_screen_reset(self.screen, 1)
  if opts.on_output then
    self.out_cb = ffi.cast('VTermOutputCallback*', function(s, len) opts.on_output(ffi.string(s, len)) end)
    C.vterm_output_set_callback(self.vt, self.out_cb, nil)
  end
  self.splitter = osc.new()
  return self
end

function M:close()
  for _, k in ipairs({ 'sb_cb', 'clear_cb', 'prop_cb', 'damage_cb', 'out_cb' }) do
    if self[k] then self[k]:free(); self[k] = nil end
  end
end

function M:resize(rows, cols)
  self.rows, self.cols = rows, cols
  C.vterm_set_size(self.vt, rows, cols)
  C.vterm_screen_flush_damage(self.screen)
  self.lines = {}
end

local function seturl(self, url)
  local id = 0
  if url ~= '' then
    id = self.url_ids[url]
    if not id then
      id = #self.urls + 1
      self.urls[id], self.url_ids[url] = url, id
    end
  end
  local v = ffi.new('VTermValue')
  v.number = id
  C.vterm_state_set_penattr(self.state, VTERM_ATTR_URI, VTERM_VALUETYPE_INT, v)
end

--- Feeds program output. OSC 8 and OSC 52 are handled here because LuaJIT cannot
--- receive libvterm's by-value string fragments in a callback.
function M:write(data)
  for _, part in ipairs(self.splitter:feed(data)) do
    if part.text then
      C.vterm_input_write(self.vt, part.text, #part.text)
    elseif part.url then
      seturl(self, part.url)
    elseif self.on_clipboard then
      self.on_clipboard(part.clip)
    end
  end
  C.vterm_screen_flush_damage(self.screen)
end

-- These call C functions that call back into Lua, which LuaJIT does not support from
-- compiled code. So they are only ever interpreted.
for _, f in ipairs({ M.new, M.resize, M.write }) do jit.off(f, true) end

local function color_key(self, col, is_fg)
  if bit.band(col.type, is_fg and COLOR_DEFAULT_FG or COLOR_DEFAULT_BG) ~= 0 then return nil end
  if bit.band(col.type, COLOR_INDEXED) ~= 0 and col.indexed.idx < 16 then
    return col.indexed.idx -- resolved against g:terminal_color_N by the renderer
  end
  scratch_color.type = col.type
  scratch_color.rgb.red, scratch_color.rgb.green, scratch_color.rgb.blue = col.rgb.red, col.rgb.green, col.rgb.blue
  if bit.band(col.type, COLOR_INDEXED) ~= 0 then scratch_color.indexed.idx = col.indexed.idx end
  C.vterm_screen_convert_color_to_rgb(self.screen, scratch_color)
  return ('#%02x%02x%02x'):format(scratch_color.rgb.red, scratch_color.rgb.green, scratch_color.rgb.blue)
end

local function attr_key(self, cell)
  local a = cell.attrs
  return {
    fg = color_key(self, cell.fg, true),
    bg = color_key(self, cell.bg, false),
    bold = a.bold == 1 or nil,
    italic = a.italic == 1 or nil,
    underline = a.underline > 0 or nil,
    reverse = a.reverse == 1 or nil,
    strikethrough = a.strike == 1 or nil,
    dim = a.dim == 1 or nil,
    url = cell.uri > 0 and self.urls[cell.uri] or nil,
  }
end

local function same_attrs(a, b)
  return a.fg == b.fg and a.bg == b.bg and a.bold == b.bold and a.italic == b.italic
    and a.underline == b.underline and a.reverse == b.reverse
    and a.strikethrough == b.strikethrough and a.dim == b.dim and a.url == b.url
end

--- Builds { text = string, runs = { {start_byte, end_byte, attrs}... }, cols = { byte offset per cell } }.
function M:_cells_to_line(ncols, get)
  local parts, runs, cur, nbytes = {}, {}, nil, 0
  local col_bytes = {}
  local i = 0
  while i < ncols do
    local cell = get(i)
    local ch = schar_str(cell.schar)
    local attrs = attr_key(self, cell)
    col_bytes[i] = nbytes
    if cur and same_attrs(cur[3], attrs) then
      cur[2] = nbytes + #ch
    else
      cur = { nbytes, nbytes + #ch, attrs }
      runs[#runs + 1] = cur
    end
    parts[#parts + 1] = ch
    nbytes = nbytes + #ch
    local w = cell.width > 1 and cell.width or 1
    for k = 1, w - 1 do col_bytes[i + k] = col_bytes[i] end
    i = i + w
  end
  local text = table.concat(parts)
  -- Drop trailing blanks so buffer lines are not padded to the width, unless they are
  -- visibly styled (background, reverse video, underline).
  local keep = #text:match('^(.-)%s*$')
  for _, run in ipairs(runs) do
    local a = run[3]
    if a.bg or a.reverse or a.underline then keep = math.max(keep, run[2]) end
  end
  local clipped = {}
  for _, run in ipairs(runs) do
    if run[1] < keep then clipped[#clipped + 1] = { run[1], math.min(run[2], keep), run[3] } end
  end
  runs = clipped
  return { text = text:sub(1, keep), runs = runs, col_bytes = col_bytes }
end

--- One screen row as a line table (see `_cells_to_line`). The same table is returned until
--- the row changes, so do not write to its fields.
function M:row(r)
  if not self.lines[r] then self.lines[r] = self:_read_row(r) end
  return self.lines[r]
end

function M:_read_row(r)
  scratch_pos.row = r
  return self:_cells_to_line(self.cols, function(c)
    scratch_pos.col = c
    C.vterm_screen_get_cell(self.screen, scratch_pos, scratch_cell)
    return scratch_cell
  end)
end

function M:cell_dim(r, c)
  scratch_pos.row, scratch_pos.col = r, c
  C.vterm_screen_get_cell(self.screen, scratch_pos, scratch_cell)
  return scratch_cell.attrs.dim == 1
end

--- 0-based cursor row and column.
function M:cursor()
  C.vterm_state_get_cursorpos(self.state, scratch_pos)
  return scratch_pos.row, scratch_pos.col
end

--- Encodes a mouse event in whatever protocol the program enabled. 0-based.
function M:mouse(button, pressed, row, col)
  C.vterm_mouse_move(self.vt, row, col, 0)
  C.vterm_mouse_button(self.vt, button, pressed, 0)
end

return M
