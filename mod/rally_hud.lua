-- The rally side: what is drawn while a stage is on.
--
-- The look is the family's, Vice Shift's and Vice Wheelie's: dark glass with round corners and a thin lit rim, a
-- bar of leaning segments, a striped sun low over the horizon, heavy Impact letters with a dark outline and a fade.
-- As each of those two has a colour of its own (sunset pink, sea green), so has this one: rally dust, brown glass
-- with orange and gold, and for the sun's palms a ridge with pines. Settings can put it in either of the others'
-- colours instead (M.LOOKS).
--
-- What it costs (read off ViceHook 0.24.0's src/overlay.cpp): the overlay paints on a thread of its own, and only
-- the part of the window whose list of drawings changed since the frame before. So a piece that shows the same as
-- last frame costs nothing to paint, and what a frame costs the game is the calls it makes. Hence:
--   each piece (the clock, the pace notes, the start lights, a message, the result) is recorded once as a layer and
--   recorded again only when what it shows changes; a frame is then one call for each piece on the screen;
--   the clock's time changes ten times a second, so its digits are a small layer of their own over the rest of the
--   clock (a layer may hold a layer), and each digit is a letter drawn singly: ViceHook makes an outlined text into
--   a picture once, and ten digits are ten pictures for every time there is, as Vice Shift draws its speed;
--   a piece that comes on slides into place: the same layer, drawn a little to the side for a few frames.
-- ViceHook keeps 512 such pictures for all mods together and drops the least used, giving its number to the next
-- one made; a layer still showing a dropped picture would show another text's. So every layer on the screen is
-- recorded again in turn every second and a half: the same drawings change nothing and cost no painting, and they
-- mark its pictures as in use.
-- Nothing is drawn in the world, and nothing at all while no stage is on.
--
-- Measures are in pixels of a 1080 line high window times the display's size, from the piece's own corner (frame).
-- A text's place is the middle of its capitals, not the top of its line: Impact's capitals and digits stand from
-- 0.22 to 1.01 of the size below the line's top (CAP is their middle).
local M = {}

local vh = vh
local sin, cos, rad, floor = math.sin, math.cos, math.rad, math.floor

-- What this ViceHook can do. Without one of these the piece is drawn the plain way: a flat box, plain Impact.
local has = vh.has
local CAN = {
  gradient = has and has("draw.gradient") or false,
  styled = has and has("text_style") and has("draw.text_styled") or false,
  tint = has and has("ui.push_color") and has("ui.pop_color") or false,
}
local TICKS = vh.ticks

-- ---- the colours ------------------------------------------------------------------------------------------------

-- What a colour says is the same in every look.
local GOOD, BAD, WARN = 0x7DF5B0FF, 0xFF5A4DFF, 0xFFC23DFF
M.GOOD, M.BAD, M.WARN = GOOD, BAD, WARN

-- A look. The glass (left to right) and its rim; A and B, the two colours of fades and marks; the bar's two ends;
-- the letters' outline (INK); the sun's top and foot, the ridge before it (DARK) and the slits between a bar's
-- segments (GAP); and the menu window's own colours. In MENU every colour is one no other has, text among them:
-- the window is told from its drawings' colours which part it is drawing (M.window).
-- 2 and 3 are Vice Shift's and Vice Wheelie's colours, number for number.
local LOOKS = {
  {name = "Rally dust", GLASS_A = 0x1C1007EA, GLASS_B = 0x40220EB8, RIM_A = 0xFF8A1F70, RIM_B = 0xFFC83D48,
   A = 0xFF8A1FFF, B = 0xFFC83DFF, BAR_A = 0xFFC83DFF, BAR_B = 0xFF6A1FFF, INK = 0x160C04FF, WHITE = 0xFFF6E8FF,
   DIM = 0xF4DEC4B8, TITLE = 0xFFC83DFF, BLUSH = 0xFFDDB0FF, TRACK = 0xFFFFFF26, GAP = 0x1E1208FF,
   SUN_A = 0xFFD45A, SUN_B = 0xFF5A2A, DARK = 0x120904F4,
   MENU = {bg = 0x1C1007EE, bar = 0x4A2810FF, accent = 0xD86A12FF, hot = 0xFF8A1F38, box = 0x5E3A22FF,
           dim = 0xEBD2B8FF, text = 0xFFF6E8FE}, BG2 = 0x2E190BE4},
  {name = "Vice Shift sunset", GLASS_A = 0x1C0B26E8, GLASS_B = 0x3A0F2EA8, RIM_A = 0xFF4FA360, RIM_B = 0xFF9A3C48,
   A = 0xFF4FA3FF, B = 0xFFD45AFF, BAR_A = 0xB44BE1FF, BAR_B = 0xFF4FA3FF, INK = 0x12061AFF, WHITE = 0xFFF4F8FF,
   DIM = 0xFFD3E4B8, TITLE = 0xFFD45AFF, BLUSH = 0xFFB3D4FF, TRACK = 0xFFFFFF26, GAP = 0x1A0A22FF,
   SUN_A = 0xFFD45A, SUN_B = 0xFF4FA3, DARK = 0x12061AF4,
   MENU = {bg = 0x1C0B26EC, bar = 0x4A1640FF, accent = 0xD81B78FF, hot = 0xFF4FA338, box = 0x5A2A55FF,
           dim = 0xE8BFD4FF, text = 0xFFF4F8FE}, BG2 = 0x2E1238E2},
  {name = "Vice Wheelie sea", GLASS_A = 0x062420E8, GLASS_B = 0x0C4F45A8, RIM_A = 0x6CF08A60, RIM_B = 0x1FCF9648,
   A = 0x1FCF96FF, B = 0x6CF08AFF, BAR_A = 0x6CF08AFF, BAR_B = 0x1FCF96FF, INK = 0x06201CFF, WHITE = 0xFFFFFFFF,
   DIM = 0xFFFFFFB0, TITLE = 0x6CF08AFF, BLUSH = 0xC2ECDFFF, TRACK = 0xFFFFFF26, GAP = 0x06201CFF,
   SUN_A = 0xC8F5A0, SUN_B = 0x1FCF96, DARK = 0x041A16F4,
   MENU = {bg = 0x062420EC, bar = 0x0C4F45FF, accent = 0x1FCF96FF, hot = 0x6CF08A38, box = 0x1F5E55FF,
           dim = 0xC2ECDFFF, text = 0xFFFFFFFE}, BG2 = 0x0A3832E2},
}
M.LOOKS = {}
for i, l in ipairs(LOOKS) do M.LOOKS[i] = l.name end

-- A corner's colour by its number: 0 hairpin and 1 red, up to 6 and flat green.
local GRADE_COLOR = {[0] = 0xE0263CFF, 0xEE3B30FF, 0xF2692EFF, 0xF5A623FF, 0xEFD23CFF, 0xA6D94AFF, 0x5CD66EFF,
                     0x5CD6B0FF}
-- How far a corner's arrow turns, in degrees, and how wide its bend is drawn (in the arrow's own measure).
local GRADE_TURN = {[0] = 180, 116, 92, 70, 52, 36, 22, 12}
local GRADE_BEND = {[0] = 0.44, 0.50, 0.62, 0.80, 1.00, 1.20, 1.50, 1.60}

local S = {scale = 1.0, ax = 9 / 16, layers = false, clock_x = 0.02, clock_y = 0.03, notes_x = 0.5, notes_y = 0.04,
           look = 0, outline = true, styles = {}, made = 0, now = 0, freshAt = 0, freshK = 0}
local STYLES = {}  -- the letter styles made so far, for each look
local L = LOOKS[1]
local E = {clock = {}, strip = {}, lamps = {}, msg = {}, card = {}}
local ORDER = {E.clock, E.strip, E.lamps, E.msg, E.card}

local function tint(color, alpha) return (color & 0xFFFFFF00) | alpha end

-- The colour f of the way from a to b (0xRRGGBBAA each).
local function mix(a, b, f)
  local out = 0
  for shift = 24, 0, -8 do
    local ca, cb = (a >> shift) & 0xFF, (b >> shift) & 0xFF
    out = out | (floor(ca + (cb - ca) * f + 0.5) << shift)
  end
  return out
end

local function soil()
  for _, e in ipairs(ORDER) do e.dirty = true end
  E.clock.dirtyT = true
end

-- The look (1 to #M.LOOKS) and whether the big letters are outlined. Everything is drawn again after a change.
function M.look(n, outline)
  n = LOOKS[n] and n or 1
  outline = outline ~= false
  if n == S.look and outline == S.outline then return end
  S.look, S.outline, L = n, outline, LOOKS[n]
  M.WHITE, M.DIM = L.WHITE, L.MENU.dim
  STYLES[n] = STYLES[n] or {}
  S.styles = STYLES[n]
  soil()
end
M.look(1, true)

-- The window's shape and the settings. Everything is drawn again after it.
function M.setup(o)
  S.scale = o.scale or S.scale
  S.clock_x, S.clock_y = o.clock_x or S.clock_x, o.clock_y or S.clock_y
  S.notes_x, S.notes_y = o.notes_x or S.notes_x, o.notes_y or S.notes_y
  S.layers = o.layers == true
  local w, h = nil, nil
  if o.screen then w, h = o.screen[1], o.screen[2] end
  S.ax = (w and h and w > 0 and h > 0) and h / w or 9 / 16
  if o.look then M.look(o.look, o.outline) end
  S.wantScale = nil
  soil()
end

-- ---- measures and letters ---------------------------------------------------------------------------------------

-- The frame a piece is drawn in: its corner (parts of the window) and how big one of its pixels is.
local OX, OY, KX, KY = 0, 0, 9 / 16 / 1080, 1 / 1080
local SHX, SHY = 0, 0  -- how far the piece being drawn is from its place: while it slides, where there are no layers
local function frame(ox, oy, k)
  OX, OY = ox + SHX, oy + SHY
  KY = (k or 1) * S.scale / 1080
  KX = KY * S.ax
end
-- The menu's frame: the display's size does not change the menu.
local function frameRaw(ox, oy)
  OX, OY, KY = ox, oy, 1 / 1080
  KX = KY * S.ax
end

-- How much smaller a piece `wide` is drawn to go in `room`: in steps of a twentieth (each size makes letter styles
-- of its own, and ViceHook keeps only so many), and no smaller than 0.6 (smaller than that nobody reads it).
local function shrunk(wide, room)
  if wide <= room then return 1 end
  local k = floor(room / wide * 20) / 20
  if k < 0.6 then k = 0.6 end
  return k
end

-- How far a piece still is from the new place it glides to (a part of the window's width): 0 once it is there.
local function glide(e, now)
  local from = e.from
  if not from then return 0 end
  local t = (now - e.fromAt) / 200
  if t >= 1 or t < 0 or now == 0 then e.from = nil return 0 end
  t = 1 - t
  return from * t * t * t
end

-- The piece e is drawn with its left at `left`; `key` says which place that is (in the middle, beside the menu).
-- When the place changes while the piece is shown, it glides there from where it was.
local function settle(e, left, key)
  if e.key and e.key ~= key and e.left then
    e.from, e.fromAt = glide(e, S.now) + e.left - left, S.now
  end
  e.key, e.left = key, left
  if not S.layers then left = left + glide(e, S.now) end  -- (with layers the glide is the layer's, in show)
  return left
end

-- The menu's window while it is drawn (M.window sets S.menu), with a little room around it: its left, top and
-- right. The display makes room for it: a piece that would lie over it stands beside it or is drawn smaller.
local function menuBox()
  local m = S.menu
  if not m then return nil end
  local gap = 16 / 1080 * S.ax
  return m[1] - gap, m[2], m[3] + gap
end

-- The frame of a piece in the middle of the window: w by h of its own pixels, its top at `top` (a part of the
-- window's height), its middle at `axis` (the window's, when left out). It is drawn smaller where the window is
-- too narrow for it, and beside the menu while that is open under it. Gives how much smaller it is, or nil where
-- there is not even the room for it at its smallest (a narrow window, the menu and its card open).
local function centred(e, w, h, top, axis)
  local kx, ky = S.scale / 1080 * S.ax, S.scale / 1080
  local wide = w * kx
  axis = axis or 0.5
  local lo, hi, key = 0.008, 0.992, axis
  local ml, mt, mr = menuBox()
  if ml and axis - wide / 2 < mr and axis + wide / 2 > ml and top + h * ky > mt then
    if (ml + mr) / 2 <= axis then lo = mr else hi = ml end
    key = key + 8
  end
  local k = shrunk(wide, hi - lo)
  local tight = wide * k > hi - lo + 0.002
  wide = wide * k
  local left = axis - wide / 2
  if left + wide > hi then left = hi - wide end
  if left < lo then left = lo end
  if left + wide > 0.992 then left = 0.992 - wide end  -- (in the window before all else)
  if left < 0.008 then left = 0.008 end
  e.mid = left + wide / 2
  frame(settle(e, left, key), top, k)
  return not tight and k or nil
end

-- How wide each of Impact's letters is, in thousandths of the text's size, from the space (32) to the tilde (126).
local ADV = {}
do
  local list = {176, 270, 370, 626, 547, 693, 576, 185, 313, 313, 281, 533, 168, 294, 185, 396, 536, 381, 502, 530,
    500, 537, 542, 392, 535, 542, 202, 202, 533, 533, 533, 525, 775, 508, 552, 554, 553, 416, 398, 551, 555, 288, 331,
    537, 380, 717, 542, 546, 502, 546, 539, 517, 461, 547, 523, 814, 482, 473, 397, 282, 396, 282, 483, 552, 333, 504,
    520, 495, 520, 511, 289, 519, 524, 274, 280, 478, 274, 771, 523, 511, 519, 518, 358, 471, 305, 522, 437, 669, 434,
    448, 351, 370, 271, 370, 525}
  for i = 1, #list do ADV[31 + i] = list[i] end
end
local CAP = 0.6135
local DIGIT = 0.545  -- the room each digit of a running number gets, so the number stands still as it counts

-- How wide a text px high is, in the frame's pixels.
local function tw(t, px)
  local w = 0
  for i = 1, #t do w = w + (ADV[t:byte(i)] or 520) end
  return w * px / 1000
end

-- The text, cut short with two dots if it is wider than the room it has.
local function fit(t, px, room)
  if tw(t, px) <= room then return t end
  local n = #t
  local dots = tw("..", px)
  while n > 1 and tw(t:sub(1, n), px) + dots > room do n = n - 1 end
  return t:sub(1, n) .. ".."
end

-- The text and the size it is to be drawn at to go in the room it has: smaller, down to `least`, before it is cut.
local function fitTo(t, px, least, room)
  while px > least and tw(t, px) > room do px = px - 1 end
  return fit(t, px, room), px
end

-- Small words and numbers: plain Impact (ViceHook's font 1). x: its left, middle or right by `align` (0, 1, 2).
local function T(t, x, mid, px, color, align)
  vh.draw.text(t, OX + x * KX, OY + (mid - CAP * px) * KY, px * KY, color, align or 0, 1)
end

-- Words that stand out: Impact with a dark outline and a fade from `color` at the top to `fade` at the foot, like
-- the other two mods' and the game's own logos; with `deep` a soft shadow under them. A style is made once for each
-- size, colour and place and kept. ViceHook keeps 256 styles for all mods together and never lets one go, so this
-- mod makes few (about two dozen for one display size) and stops at 120: past that the letters are plain.
local function style(size, color, align, fade, deep)
  local by = S.styles[fade]
  if not by then by = {} S.styles[fade] = by end
  local key = ((floor(size * 100000 + 0.5) * 4 + align) * 2 + (deep and 1 or 0)) * 0x100000000 + color
  local st = by[key]
  if st == nil then
    st = false
    if S.made < 120 then
      S.made = S.made + 1
      local outline = size * 0.05
      if outline < 0.0014 then outline = 0.0014 end
      st = vh.text_style({size = size, font = 1, color = color, gradient = fade, align = align, outline = outline,
                          outline_color = L.INK, shadow_x = 0, shadow_y = deep and size * 0.06 or 0,
                          shadow_blur = deep and size * 0.05 or 0, shadow_color = deep and 0x00000090 or 0}) or false
    end
    by[key] = st
  end
  return st
end
local function Wt(t, x, mid, px, color, align, fade, deep)
  align = align or 0
  if CAN.styled and S.outline then
    local st = style(px * KY, color, align, fade or color, deep)
    if st then return vh.draw.text_styled(t, OX + x * KX, OY + (mid - CAP * px) * KY, 0, 0, st) end
  end
  vh.draw.text(t, OX + x * KX, OY + (mid - CAP * px) * KY, px * KY, color, align, 1)
end

-- ---- shapes -----------------------------------------------------------------------------------------------------

local function R(x, y, w, h, color) vh.draw.rect(OX + x * KX, OY + y * KY, w * KX, h * KY, color) end

-- A box filled with a fade from c1 to c2 (top to bottom, or left to right with `across`), its corners r round;
-- with `line` only its edge, that thick.
local function G(x, y, w, h, c1, c2, across, r, line)
  if CAN.gradient then
    vh.draw.gradient(OX + x * KX, OY + y * KY, w * KX, h * KY, c1, c2, across == true, (r or 0) * KY, (line or 0) * KY)
  elseif not line then
    vh.draw.rect(OX + x * KX, OY + y * KY, w * KX, h * KY, c1)
  end
end

-- A filled shape: p = {x1, y1, x2, y2, ...} in the frame's pixels (it is changed in place).
local function P(color, p)
  for i = 1, #p, 2 do p[i], p[i + 1] = OX + p[i] * KX, OY + p[i + 1] * KY end
  vh.draw.poly(p, color)
end

-- A line w thick.
local function Ln(x1, y1, x2, y2, w, color)
  if vh.draw.line then
    return vh.draw.line(OX + x1 * KX, OY + y1 * KY, OX + x2 * KX, OY + y2 * KY, w * KY, color)
  end
  local dx, dy = x2 - x1, y2 - y1
  local len = (dx * dx + dy * dy) ^ 0.5
  if len <= 0 then return end
  local nx, ny = -dy / len * w / 2, dx / len * w / 2
  P(color, {x1 + nx, y1 + ny, x2 + nx, y2 + ny, x2 - nx, y2 - ny, x1 - nx, y1 - ny})
end

-- A round spot d across around (cx, cy); with `ring` only its edge, that thick.
local function disc(cx, cy, d, color, ring)
  if CAN.gradient then
    G(cx - d / 2, cy - d / 2, d, d, color, color, false, d / 2, ring)
  elseif not ring then
    R(cx - d / 2, cy - d / 2, d, d, color)
  end
end

-- The dark glass every piece stands on, with a soft shadow under it. With a colour its rim is lit in it (a
-- corner's colour, a warning's).
local function glass(x, y, w, h, color, alpha, r)
  r = r or 12
  if not CAN.gradient then
    R(x, y, w, h, L.GLASS_A)
    if color then R(x, y, w, 4, color) end
    return
  end
  G(x - 6, y - 1, w + 12, h + 11, 0x00000010, 0x00000010, false, r + 7)
  G(x - 4, y, w + 8, h + 7, 0x00000018, 0x00000018, false, r + 4)
  G(x - 2, y + 1, w + 4, h + 4, 0x00000028, 0x00000028, false, r + 2)
  G(x, y, w, h, L.GLASS_A, L.GLASS_B, true, r)
  if color then
    alpha = alpha or 0xB0
    G(x, y, w, h, tint(color, alpha), tint(color, alpha // 2), true, r, 2)
  else
    G(x, y, w, h, L.RIM_A, L.RIM_B, true, r, 1.5)
  end
  R(x + r, y + 2.5, w - 2 * r, 1, 0xFFFFFF16)  -- the glass's top edge catches the light
end

-- A bar of n leaning segments, `lit` of them lit: from the look's one bar colour to the other, or all in `color`.
local function segbar(x, y, w, h, n, lit, color)
  R(x, y, w, h, L.TRACK)
  if lit > 0 then
    local lw = w * lit / n
    if color or not CAN.gradient then
      R(x, y, lw, h, color or L.A)
    else
      G(x, y, lw, h, L.BAR_A, mix(L.BAR_A, L.BAR_B, lit / n), true)
    end
  end
  for i = 1, n - 1 do
    local gx = x + w * i / n
    Ln(gx + 1.4, y - 0.5, gx - 1.4, y + h + 0.5, 2, L.GAP)
  end
end

-- A pill with words in it, its right end at xr: a penalty, a gap to the best, a tag. Gives how wide it is.
local function chip(xr, mid, t, px, color)
  local w, h = tw(t, px) + 18, px + 7
  if CAN.gradient then
    G(xr - w, mid - h / 2, w, h, tint(color, 0x44), tint(color, 0x26), false, h / 2)
    G(xr - w, mid - h / 2, w, h, tint(color, 0xC0), tint(color, 0x70), false, h / 2, 1.2)
  else
    R(xr - w, mid - h / 2, w, h, tint(color, 0x38))
  end
  T(t, xr - w / 2, mid, px, color, 1)
  return w
end

-- The squares of a finish flag: cols by rows of them s wide, every other one drawn.
local function checker(x, y, cols, rows, s, color)
  for r = 0, rows - 1 do
    for k = r % 2, cols - 1, 2 do R(x + k * s, y + r * s, s, s, color) end
  end
end

-- Leaning stripes, a warning tape h high.
local function hazard(x, y, w, h, color)
  local sx = x
  while sx + h * 1.7 <= x + w do
    P(color, {sx + h * 0.7, y, sx + h * 1.7, y, sx + h, y + h, sx, y + h})
    sx = sx + h * 2
  end
end

-- A chevron pointing right (or left with s under 0): s half as high as wide, t thick.
local function chevron(cx, cy, s, t, color)
  P(color, {cx - s / 2, cy - s, cx - s / 2 + t, cy - s, cx + s / 2 + t, cy, cx - s / 2 + t, cy + s,
            cx - s / 2, cy + s, cx + s / 2, cy})
end

-- A warning's triangle with its mark.
local function warning(cx, cy, s, color)
  P(color, {cx, cy - s * 0.60, cx + s * 0.62, cy + s * 0.46, cx - s * 0.62, cy + s * 0.46})
  T("!", cx, cy + s * 0.10, s * 0.70, L.INK, 1)
end

local function tick(cx, cy, s, color)
  P(color, {cx - s * 0.52, cy + s * 0.02, cx - s * 0.30, cy - s * 0.20, cx - s * 0.12, cy + s * 0.04,
            cx + s * 0.36, cy - s * 0.46, cx + s * 0.56, cy - s * 0.26, cx - s * 0.12, cy + s * 0.46})
end

-- A pine's shape: its foot at (x, y), h high.
local function pine(x, y, h, color)
  R(x - h * 0.05, y - h * 0.22, h * 0.10, h * 0.22, color)
  P(color, {x, y - h, x + h * 0.26, y - h * 0.50, x - h * 0.26, y - h * 0.50})
  P(color, {x, y - h * 0.72, x + h * 0.36, y - h * 0.16, x - h * 0.36, y - h * 0.16})
end

-- The family's sun, half set: strips from the look's sun colour at the top to its foot colour at the horizon
-- (cx, cy), the gaps wider the lower they are (Vice Shift's, with this look's colours). alpha: how strong.
local function sunset(cx, cy, r, alpha)
  local step = r / 7
  local function half(y)
    local d = r * r - (cy - y) * (cy - y)
    return d > 0 and d ^ 0.5 or 0
  end
  for i = 0, 6 do
    local y = cy - r + i * step
    local y2 = y + step - 0.066 * step * i
    if y2 > cy then y2 = cy end
    local ym = y + step * 0.3
    if ym > y2 then ym = y2 end
    local a, m, b = half(y), half(ym), half(y2)
    if a < r * 0.08 then a = r * 0.08 end
    P(mix(L.SUN_A << 8, L.SUN_B << 8, i / 6) | alpha,
      {cx - a, y, cx + a, y, cx + m, ym, cx + b, y2, cx - b, y2, cx - m, ym})
  end
end

-- The ridge the sun sets behind, with its pines: from x to x + w along the horizon y, h high at its highest.
local function ridge(x, y, w, h)
  P(L.DARK, {x, y, x + w * 0.10, y - h * 0.42, x + w * 0.19, y - h * 0.28, x + w * 0.31, y - h * 0.86,
             x + w * 0.42, y - h * 0.48, x + w * 0.52, y - h * 0.66, x + w * 0.63, y - h * 0.30, x + w * 0.76,
             y - h, x + w * 0.88, y - h * 0.52, x + w, y - h * 0.74, x + w, y})
  pine(x + w * 0.145, y - h * 0.30, h * 1.25, L.DARK)
  pine(x + w * 0.90, y - h * 0.52, h * 1.5, L.DARK)
  pine(x + w * 0.575, y - h * 0.46, h * 0.95, L.DARK)
  R(x, y - 0.6, w, 1.2, tint(L.A, 0xA0))
end

-- ---- the clock --------------------------------------------------------------------------------------------------

local CLOCK_W, CLOCK_H, SEGS = 320, 116, 40

-- All of the clock but its time.
local function paintClock(e)
  frame(S.clock_x, S.clock_y, e.small)
  glass(0, 0, CLOCK_W, e.k and CLOCK_H or CLOCK_H - 12, e.color, 0x90)
  sunset(264, 76, 28, 0xB8)
  ridge(198, 76, 110, 13)
  -- the stage's name, and a penalty at its right
  local room = CLOCK_W - 28 - 10
  R(14, 10, 3, 14, e.color or L.A)
  if e.tag then room = room - chip(CLOCK_W - 14, 17, e.tag, 15, e.tag_color or WARN) - 8 end
  local title, size = fitTo(e.title or "", 16, 13, room)
  T(title, 24, 17, size, L.DIM)
  -- what there is to say under the time, and the gap to the best at its right
  local right = 0
  if e.right then
    local c = e.right_color
    if c == GOOD or c == BAD or c == WARN then
      right = chip(CLOCK_W - 14, 89.5, e.right, 14, c) + 8
    else
      T(e.right, CLOCK_W - 14, 89.5, 15, c or L.DIM, 2)
      right = tw(e.right, 15) + 8
    end
  end
  if e.line then T(fit(e.line, 16, CLOCK_W - 28 - right), 14, 89.5, 16, e.line_color or L.DIM) end
  -- how far along the stage: the bar, the splits as notches over it, the finish flag at its end
  if e.k then
    local bw = CLOCK_W - 28 - 14
    segbar(14, 103, bw, 7, SEGS, e.k, e.color)
    if e.marks then
      for i = 1, #e.marks do
        local f = e.marks[i]
        if f > 0 and f < 1 then
          local mx = 14 + bw * f
          P(e.k >= f * SEGS and L.B or L.WHITE, {mx - 3.5, 99, mx + 3.5, 99, mx, 104})
        end
      end
    end
    checker(CLOCK_W - 14 - 10, 102.5, 3, 3, 3.2, L.WHITE)
  end
end

-- The time: each digit a letter of its own, in the room a digit gets.
local function paintTime(e)
  frame(S.clock_x, S.clock_y, e.small)
  local t = e.time or ""
  if not (CAN.styled and S.outline) then return T(t, 14, 54, 50, L.WHITE) end
  local x, i = 14, 1
  while i <= #t do
    local b = t:byte(i)
    local cell
    if b >= 48 and b <= 57 then cell = DIGIT
    elseif b == 58 or b == 46 then cell = ADV[b] / 1000 + 0.03
    else break end
    Wt(t:sub(i, i), x + cell * 26, 54, 52, L.WHITE, 1, L.B, true)
    x, i = x + cell * 52, i + 1
  end
  if i <= #t then  -- what comes after the number (a recording's "m"): whole, as it never changes
    local rest = t:sub(i)
    Wt(rest, x + tw(rest, 52) / 2, 54, 52, L.WHITE, 1, L.B, true)
  end
end

local function sameMarks(a, b)
  if a == b then return true end
  if not a or not b or #a ~= #b then return false end
  for i = 1, #a do
    if a[i] ~= b[i] then return false end
  end
  return true
end

-- The clock panel's contents: {title, tag, tag_color, time, line, line_color, right, right_color, progress, color,
-- marks}; nil hides it. progress: 0 to 1 of the stage. marks: where the split times are taken, as parts of the
-- stage ({0.33, 0.67}). The panel is recorded again only when something other than the time changed.
function M.clock(d)
  local e = E.clock
  if not d then e.on = false return end
  local k = nil
  if d.progress then
    local p = d.progress
    if p < 0 then p = 0 elseif p > 1 then p = 1 end
    k = floor(p * SEGS + 0.5)
    if k == 0 and p > 0.004 then k = 1 end
  end
  if not e.on then e.on, e.dirty, e.dirtyT, e.slide = true, true, true, true end
  if e.title ~= d.title or e.tag ~= d.tag or e.tag_color ~= d.tag_color or e.line ~= d.line
     or e.line_color ~= d.line_color or e.right ~= d.right or e.right_color ~= d.right_color or e.k ~= k
     or e.color ~= d.color or not sameMarks(e.marks, d.marks) then
    e.dirty = true
    e.title, e.tag, e.tag_color = d.title, d.tag, d.tag_color
    e.line, e.line_color, e.right, e.right_color = d.line, d.line_color, d.right, d.right_color
    e.k, e.color, e.marks = k, d.color, d.marks
  end
  if e.time ~= d.time then e.time, e.dirtyT = d.time, true end
end

-- ---- the pace notes ---------------------------------------------------------------------------------------------

-- The first note, the one being called, is the big card; those after it are smaller.
local CARD1_W, CARD1_H, CARD2 = 178, 128, 0.8
local LINK_W = 74  -- (after the big card; after a smaller one it is as much smaller)

-- A corner's arrow in a box b high around (cx, cy): from the foot it goes up, bends as far as the corner turns and
-- ends in a head. Its line is worked out in a measure of its own and then put into the box, so every corner, a
-- flat one and a hairpin alike, fills its box. side: -1 left, 1 right. half: "+" or "-", the faster or the slower
-- end of the number: the arrow is drawn a third of the way to the next number's.
local function arrow(cx, cy, b, side, grade, square, color, half)
  local turn = square and 90 or GRADE_TURN[grade] or 52
  local bend = square and 0.24 or GRADE_BEND[grade] or 1.0
  if half and not square then
    local to = half == "+" and grade + 1 or grade - 1
    if GRADE_TURN[to] then
      turn, bend = turn + (GRADE_TURN[to] - turn) / 3, bend + (GRADE_BEND[to] - bend) / 3
    end
  end
  turn = rad(turn)
  local hw = 0.20  -- half the line's width
  -- the line's middle: a stem, the bend, a short run to the head
  local mx, my, n = {0, 0}, {0, -0.7}, 2
  local steps = floor(turn / rad(11)) + 1
  local ccx, ccy = bend, -0.7  -- the bend's centre, to the right of the stem
  for i = 1, steps do
    local a = turn * i / steps
    n = n + 1
    mx[n], my[n] = ccx - bend * cos(a), ccy - bend * sin(a)
  end
  local hx, hy = sin(turn), -cos(turn)  -- which way the line runs at its end
  n = n + 1
  mx[n], my[n] = mx[n - 1] + hx * 0.30, my[n - 1] + hy * 0.30
  local tipx, tipy = mx[n] + hx * 0.62, my[n] + hy * 0.62
  -- its two edges
  local lx, ly, rx, ry = {}, {}, {}, {}
  for i = 1, n do
    local dx, dy
    if i == 1 then dx, dy = mx[2] - mx[1], my[2] - my[1]
    elseif i == n then dx, dy = mx[n] - mx[n - 1], my[n] - my[n - 1]
    else dx, dy = mx[i + 1] - mx[i - 1], my[i + 1] - my[i - 1] end
    local len = (dx * dx + dy * dy) ^ 0.5
    local nx, ny = -dy / len * hw, dx / len * hw
    lx[i], ly[i], rx[i], ry[i] = mx[i] + nx, my[i] + ny, mx[i] - nx, my[i] - ny
  end
  local px, py = -hy * 0.46, hx * 0.46  -- across the head
  local ex, ey = mx[n], my[n]
  -- the box it fills
  local x0, y0, x1, y1 = tipx, tipy, tipx, tipy
  local function reach(x, y)
    if x < x0 then x0 = x elseif x > x1 then x1 = x end
    if y < y0 then y0 = y elseif y > y1 then y1 = y end
  end
  for i = 1, n do reach(lx[i], ly[i]) reach(rx[i], ry[i]) end
  reach(ex + px, ey + py) reach(ex - px, ey - py)
  local span = x1 - x0
  if y1 - y0 > span then span = y1 - y0 end
  local k = b * 0.84 / span
  local ox, oy = cx - side * (x0 + x1) / 2 * k, cy - (y0 + y1) / 2 * k
  local function shape(c, dx, dy)
    local p = {}
    for i = 1, n do p[#p + 1], p[#p + 2] = ox + side * lx[i] * k + dx, oy + ly[i] * k + dy end
    for i = n, 1, -1 do p[#p + 1], p[#p + 2] = ox + side * rx[i] * k + dx, oy + ry[i] * k + dy end
    P(c, p)
    P(c, {ox + side * (ex + px) * k + dx, oy + (ey + py) * k + dy, ox + side * tipx * k + dx, oy + tipy * k + dy,
          ox + side * (ex - px) * k + dx, oy + (ey - py) * k + dy})
  end
  shape(0x00000070, b * 0.025, b * 0.03)  -- its shadow on the glass
  shape(color, 0, 0)
end

-- A feature's sign in a box b high around (cx, cy), by the note's label.
local SIGNS = {}
local function sign(name, cx, cy, b, color)
  local u = b / 2
  local w = u * 0.20
  local function ln(x1, y1, x2, y2) Ln(cx + x1 * u, cy + y1 * u, cx + x2 * u, cy + y2 * u, w, color) end
  local function run(p)  -- a line through points, its joints filled
    for i = 1, #p - 3, 2 do
      ln(p[i], p[i + 1], p[i + 2], p[i + 3])
      if i > 1 then disc(cx + p[i] * u, cy + p[i + 1] * u, w, color) end
    end
  end
  local draw = SIGNS[name]
  if draw then return draw(cx, cy, u, color, ln, run) end
  -- anything else: a hazard's diamond
  P(color, {cx, cy - u * 0.95, cx + u * 0.95, cy, cx, cy + u * 0.95, cx - u * 0.95, cy})
  P(L.GAP, {cx, cy - u * 0.70, cx + u * 0.70, cy, cx, cy + u * 0.70, cx - u * 0.70, cy})
  T("!", cx, cy + u * 0.04, u * 1.05, color, 1)
end
function SIGNS.CREST(_, _, _, _, _, run) run({-1, 0.55, -0.5, 0.35, 0, -0.45, 0.5, 0.35, 1, 0.55}) end
function SIGNS.DIP(_, _, _, _, _, run) run({-1, -0.45, -0.5, -0.25, 0, 0.5, 0.5, -0.25, 1, -0.45}) end
-- A jump: a ramp, and off its lip the way the car flies. rise: how high the ramp is (and so how steep); far: how
-- long the flight's line is; down: how far the sign is set down in its box, so that a low one and a high one both
-- stand in its middle; heads: how many heads the flight has. A small jump is a low ramp and a short flight, a big
-- one a steep ramp and a long flight with two heads.
local function jump(rise, far, down, heads)
  return function(cx, cy, u, color)
    cy = cy + down * u
    local lipx, lipy = 0.05, 0.7 - rise
    P(color, {cx - u * 0.95, cy + u * 0.7, cx + u * lipx, cy + u * 0.7, cx + u * lipx, cy + u * lipy})
    local len = (1 + rise * rise) ^ 0.5
    local dx, dy = 1 / len, -rise / len  -- the way the ramp points
    local px, py = dy, -dx               -- across it, upward
    local sx, sy = lipx + dx * 0.27 + px * 0.10, lipy + dy * 0.27 + py * 0.10
    local ex, ey = sx + dx * far, sy + dy * far
    Ln(cx + sx * u, cy + sy * u, cx + ex * u, cy + ey * u, u * 0.20, color)
    for k = 1, heads do
      local hx, hy = ex - dx * (k - 1) * 0.46, ey - dy * (k - 1) * 0.46
      P(color, {cx + (hx + dx * 0.34) * u, cy + (hy + dy * 0.34) * u,
                cx + (hx - px * 0.31 - dx * 0.05) * u, cy + (hy - py * 0.31 - dy * 0.05) * u,
                cx + (hx + px * 0.31 - dx * 0.05) * u, cy + (hy + py * 0.31 - dy * 0.05) * u})
    end
  end
end
SIGNS["SMALL JUMP"], SIGNS.JUMP = jump(0.40, 0.44, -0.20, 1), jump(0.75, 0.67, 0, 1)
SIGNS["BIG JUMP"] = jump(0.95, 0.86, 0.16, 2)
function SIGNS.BUMPS(_, _, _, _, _, run) run({-1, 0.35, -0.6, -0.25, -0.2, 0.35, 0.2, -0.25, 0.6, 0.35, 1, -0.25}) end
SIGNS.BUMP, SIGNS.BUMPY = SIGNS.BUMPS, SIGNS.BUMPS
function SIGNS.WATER(_, _, _, _, _, run)
  for y = -0.5, 0.5, 0.5 do run({-0.9, y + 0.14, -0.45, y - 0.14, 0, y + 0.14, 0.45, y - 0.14, 0.9, y + 0.14}) end
end
function SIGNS.NARROWS(_, _, _, _, ln)
  ln(-0.85, 0.9, -0.28, -0.9) ln(0.85, 0.9, 0.28, -0.9)
end
-- A junction: the road forks. With a side to keep (-1 left, 1 right) that way is the arrow and the other way is
-- faint and barred; with none both ways are alike.
local function fork(side)
  return function(cx, cy, u, color, ln, run)
    local ax, ay = 0.62, -0.62  -- where an arm ends, from the fork at (0, 0.12)
    if side == 0 then
      run({0, 0.9, 0, 0.12, -ax, ay})
      return ln(0, 0.12, ax, ay)
    end
    local dim = tint(color, 0x78)
    local len = (ax * ax + (ay - 0.12) ^ 2) ^ 0.5
    local dx, dy = ax / len, (ay - 0.12) / len  -- along the right arm
    -- the way not to take: thinner, faint, a bar across its end
    local ox, oy = -side * ax, ay
    local bx, by = dy * 0.24, side * dx * 0.24  -- half the bar
    Ln(cx, cy + 0.12 * u, cx + ox * u, cy + oy * u, u * 0.13, dim)
    Ln(cx + (ox + bx) * u, cy + (oy + by) * u, cx + (ox - bx) * u, cy + (oy - by) * u, u * 0.13, dim)
    -- the way to keep: the stem and its arm, with a head
    run({0, 0.9, 0, 0.12, side * ax * 0.86, 0.12 + (ay - 0.12) * 0.86})
    local hx, hy = side * ax * 0.80, 0.12 + (ay - 0.12) * 0.80
    local ux, uy = side * dx, dy
    P(color, {cx + (hx + ux * 0.50) * u, cy + (hy + uy * 0.50) * u,
              cx + (hx - uy * 0.34) * u, cy + (hy + ux * 0.34) * u,
              cx + (hx + uy * 0.34) * u, cy + (hy - ux * 0.34) * u})
  end
end
SIGNS.JUNCTION, SIGNS["JUNCTION LEFT"], SIGNS["JUNCTION RIGHT"] = fork(0), fork(-1), fork(1)
function SIGNS.BRIDGE(_, _, _, _, ln)
  ln(-0.5, 0.6, -0.5, -0.6) ln(0.5, 0.6, 0.5, -0.6)
  ln(-0.5, 0.6, -0.9, 0.9) ln(0.5, 0.6, 0.9, 0.9) ln(-0.5, -0.6, -0.9, -0.9) ln(0.5, -0.6, 0.9, -0.9)
end
function SIGNS.FINISH(cx, cy, u, color, ln)
  ln(-0.75, 0.95, -0.75, -0.95)
  local s = u * 0.36
  for r = 0, 2 do
    for k = r % 2, 3, 2 do R(cx - u * 0.62 + k * s, cy - u * 0.9 + r * s, s, s, color) end
  end
  G(cx - u * 0.62, cy - u * 0.9, s * 4, s * 3, color, color, false, 0, u * 0.08)
end
function SIGNS.STRAIGHT(cx, cy, u, color, ln)
  ln(0, 0.9, 0, -0.3)
  P(color, {cx, cy - u * 0.95, cx + u * 0.5, cy - u * 0.25, cx - u * 0.5, cy - u * 0.25})
end
function SIGNS.BRAKE(cx, cy, u, color)
  disc(cx, cy, u * 1.8, color)
  R(cx - u * 0.55, cy - u * 0.16, u * 1.1, u * 0.32, L.GAP)
end
function SIGNS.CAUTION(cx, cy, u, color) warning(cx, cy, u * 1.5, color) end
SIGNS["DOUBLE CAUTION"], SIGNS["TRIPLE CAUTION"] = SIGNS.CAUTION, SIGNS.CAUTION
local function keep(at)
  return function(cx, cy, u, _, ln)
    ln(-0.8, 0.9, -0.8, -0.9) ln(0.8, 0.9, 0.8, -0.9)
    Ln(cx + at * u, cy + u * 0.8, cx + at * u, cy - u * 0.2, u * 0.26, L.WHITE)
    P(L.WHITE, {cx + at * u, cy - u * 0.85, cx + (at + 0.36) * u, cy - u * 0.2, cx + (at - 0.36) * u, cy - u * 0.2})
  end
end
SIGNS["KEEP LEFT"], SIGNS["KEEP RIGHT"], SIGNS["KEEP MIDDLE"] = keep(-0.38), keep(0.38), keep(0)

-- ---- the words under a note ---------------------------------------------------------------------------------------

-- What the road does under the car (a crest, a jump, water) is told apart from how the corner goes: those words
-- are drawn in the look's second colour. These are notes.lua's words for it, without their spaces.
local ROAD = {overcrest = true, crest = true, jump = true, smalljump = true, bigjump = true, dip = true, bump = true,
              bumps = true, bumpy = true, water = true, mud = true, slippy = true, narrows = true, junction = true,
              bridge = true, gate = true, rocks = true, logs = true, ditch = true, fence = true, tree = true,
              brake = true, badcamber = true}
-- The side a junction's words say to keep, as its sign's name.
local KEEP = {keepleft = "JUNCTION LEFT", keepright = "JUNCTION RIGHT"}
local SUB_ROOM = CARD1_W - 30  -- how wide the words may be on the first card; the smaller cards are that card small

-- Words a to b of a note's words, with their commas.
local function join(w, a, b)
  local s = w[a]
  for i = a + 1, b do s = s .. ", " .. w[i] end
  return s
end

-- A note's words (nt.sub, such as "long, tightens 3, over crest") taken apart at the commas, with how they go on
-- a card: the letters' size (on the first card) and the last word of the first line. They stay on one line while
-- they fit there, a little smaller if that is all it takes; else they go on two, the road's words on the second
-- where both have room that way and otherwise broken at the comma that leaves the shorter lines, and smaller again
-- while those are too wide. What is too wide even then is cut short where it is drawn. Kept, since a stage says
-- the same words again and again.
local SUBS, SUBS_N = {}, 0
local function subWords(sub)
  local w = SUBS[sub]
  if w then return w end
  w = {n = 0, road = {}}
  for part in sub:gmatch("[^,]+") do
    part = part:gsub("^%s+", "")
    part = part:gsub("%s+$", "")
    if part ~= "" then
      local n = w.n + 1
      local plain = part:lower():gsub("[%s'%-_]", "")
      w.n, w[n], w.road[n] = n, part, ROAD[plain] == true
      w.keep = w.keep or KEEP[plain]
    end
  end
  local n = w.n
  if n > 0 then
    local size, at = 15, n
    local unit = tw(join(w, 1, n), 1)
    local least = n > 1 and 14 or 11  -- (a single word has its one line to shrink on)
    while size > least and unit * size > SUB_ROOM do size = size - 1 end
    if n > 1 and unit * size > SUB_ROOM then
      local best
      for i = 2, n do  -- the road's words on a line of their own, when both lines have room that way
        if w.road[i] and not w.road[i - 1] then
          local a, b = tw(join(w, 1, i - 1), 1), tw(join(w, i, n), 1)
          if b > a then a = b end
          if a * 14 <= SUB_ROOM then best, at = a, i - 1 end
          break
        end
      end
      for i = 1, best and 0 or n - 1 do
        local a, b = tw(join(w, 1, i), 1), tw(join(w, i + 1, n), 1)
        if b > a then a = b end
        if not best or a < best then best, at = a, i end
      end
      size = 14
      while size > 11 and best * size > SUB_ROOM do size = size - 1 end
    end
    w.size, w.at = size, at
  end
  if SUBS_N >= 200 then SUBS, SUBS_N = {}, 0 end
  SUBS[sub], SUBS_N = w, SUBS_N + 1
  return w
end

-- Words a to b on one line, its middle at (cx, mid): the road's words in `gold`, the others in `color`.
local function subLine(w, a, b, cx, mid, px, room, color, gold)
  local text = join(w, a, b)
  local wide = tw(text, px)
  local road = w.road
  local one = true  -- all of one colour: one text, as it is when it has to be cut short
  for i = a + 1, b do
    if road[i] ~= road[a] then one = false break end
  end
  if one or wide > room then
    return T(fit(text, px, room), cx, mid, px, one and road[a] and gold or color, 1)
  end
  local x, i = cx - wide / 2, a
  while i <= b do
    local j = i
    while j < b and road[j + 1] == road[i] do j = j + 1 end
    local run = join(w, i, j)
    T(run, x, mid, px, road[i] and gold or color, 0)
    x = x + tw(run, px)
    if j < b then
      T(",", x, mid, px, color, 0)
      x = x + tw(", ", px)
    end
    i = j + 1
  end
end

-- One note's card, its corner at (x, y) in the strip's frame, f its size beside the first card's.
local function noteCard(nt, x, y, f, first)
  local w, h = CARD1_W * f, CARD1_H * f
  local color = nt.dir and (GRADE_COLOR[nt.square and 1 or nt.grade] or WARN) or (nt.level > 0 and BAD or L.B)
  -- the card being driven has its rim lit bright in the corner's colour, the ones after it faintly
  glass(x, y, w, h, color, first and 0xE8 or 0x60, 12 * f)
  G(x + 8 * f, y + 13 * f, 5 * f, h - 26 * f, color, tint(color, 0x90), false, 2.5 * f)
  -- a caution: its triangles in the card's top right corner, one for each strength (three at most), in a red light
  local level = nt.level
  if level > 0 and CAN.gradient then
    G(x + w - (32 + 19 * level) * f, y + 3 * f, (29 + 19 * level) * f, 24 * f, tint(BAD, 0x00), tint(BAD, 0x58),
      true, 9 * f)
  end
  local words = nt.sub and subWords(tostring(nt.sub)) or nil
  if words and words.n == 0 then words = nil end
  local two = words ~= nil and words.at < words.n  -- two lines of words: what is over them makes room
  local low = nt.sub and 0 or 8 * f  -- (no words under it: the sign sits a little lower)
  if nt.dir then
    local mid = y + (two and 50 or 54) * f + low
    local g = nt.gtxt
    arrow(x + 60 * f, mid, (two and 78 or 86) * f, nt.dir == "L" and -1 or 1, nt.grade, nt.square, color, nt.half)
    if level > 0 then mid = mid + (two and 5 or 2) * f end  -- (the number stands clear of the triangles)
    if #g == 1 then
      Wt(g, x + 132 * f, mid, 68 * f, L.WHITE, 1, L.B, first)
    elseif #g == 2 then  -- ("3+", "HP": as big as goes between the arrow and the card's edge)
      Wt(g, x + 136 * f, mid, 58 * f, L.WHITE, 1, L.B, first)
    elseif #g > 2 then
      Wt(g, x + 134 * f, mid, 28 * f, L.WHITE, 1, L.B, first)
    end
  else
    local name = nt.label
    if name == "JUNCTION" and words and words.keep then name = words.keep end  -- (the side to keep, in its sign)
    sign(name, x + w / 2, y + (two and 37 or 42) * f + low, (two and 50 or 56) * f, color)
    Wt(fit(nt.label, 24 * f, w - 26 * f), x + w / 2 + 2 * f, y + (two and 76 or 84) * f + low, 24 * f, L.WHITE, 1, L.B)
  end
  for k = 1, level do warning(x + w - (16 + (k - 1) * 19) * f, y + 14.5 * f, 15 * f, BAD) end
  if words then
    local cx, px, room = x + w / 2 + 2 * f, words.size * f, SUB_ROOM * f
    local c, gold = first and L.WHITE or L.DIM, first and L.B or tint(L.B, 0xD0)
    if two then
      subLine(words, 1, words.at, cx, y + h - 31 * f, px, room, c, gold)
      subLine(words, words.at + 1, words.n, cx, y + h - 14 * f, px, room, c, gold)
    else
      subLine(words, 1, words.n, cx, y + h - 15 * f, px, room, c, gold)
    end
  end
end

-- What comes after a note, as a rally note has it ("6 right 200"): "into", "and", or the metres to the next note,
-- under a chevron. It stands after every card, the last one too, so a note shows how far it is to the next before
-- that one is called. f: the size of the card it follows. The metres are the big thing in it.
local function noteLink(link, cx, y, f)
  if not link or link == "" then return end
  local metres = tonumber(link) ~= nil
  local mid = y + CARD1_H * f / 2
  chevron(cx - 2 * f, mid - 26 * f, 10 * f, 4.5 * f, tint(L.WHITE, 0xA0))
  if metres then
    local t, px = fitTo(link, 40 * f, 24 * f, LINK_W * f - 4)
    Wt(t, cx, mid + 8 * f, px, L.WHITE, 1, L.B, f == 1)
    T("M", cx, mid + 34 * f, 13 * f, L.DIM, 1)
  else
    Wt(link, cx, mid + 6 * f, 22 * f, L.WHITE, 1, L.BLUSH)
  end
end

local function paintStrip(e)
  local n = e.n
  if n == 0 then return end
  -- how wide it is: each card and, after it, what leads to the next note (the last card has it too, when there is
  -- a note after it)
  local total = 0
  for k = 1, n do
    local f = k == 1 and 1 or CARD2
    total = total + CARD1_W * f
    if k < n or (e[k].link and e[k].link ~= "") then total = total + LINK_W * f end
  end
  -- Its middle is at notes_x. But where it would lie over the clock (a big display, a narrow window), or over the
  -- menu while that is open, it moves aside, as far as the window has room, and is made smaller when that is not
  -- enough.
  local kx, ky = S.scale / 1080 * S.ax, S.scale / 1080  -- a pixel of the display, as a part of the window
  local wide = total * kx
  local top, low = S.notes_y, S.notes_y + CARD1_H * ky
  local lo, hi, key = 0.008, 0.992, 0  -- the room the notes have, from left to right
  local c = E.clock
  if c.on then
    local ck = c.small or 1
    local cl, cr = S.clock_x - 18 * kx, S.clock_x + (CLOCK_W * ck + 18) * kx  -- the clock, and the room it is left
    if top < S.clock_y + CLOCK_H * ck * ky and low > S.clock_y then
      if (cl + cr) / 2 <= S.notes_x then  -- the clock is on the left: the notes begin to the right of it
        if cr > lo then lo = cr end
      elseif cl < hi then
        hi = cl
      end
    end
  end
  local ml, mt, mr = menuBox()
  if ml and low > mt then
    if (ml + mr) / 2 <= S.notes_x then
      if mr > lo then lo = mr end
    elseif ml < hi then
      hi = ml
    end
    key = 1
  end
  local left, small = S.notes_x - wide / 2, 1
  if left < lo or left + wide > hi then
    small = shrunk(wide, hi - lo)
    if left + wide * small > hi then left = hi - wide * small end
    if left < lo then left = lo end
  end
  frame(settle(e, left, key), S.notes_y, small)
  local x = 0
  for k = 1, n do
    local nt = e[k]
    local f = k == 1 and 1 or CARD2
    noteCard(nt, x, 0, f, k == 1)
    x = x + CARD1_W * f
    if nt.link and nt.link ~= "" then noteLink(nt.link, x + LINK_W * f / 2, 0, f) end
    x = x + LINK_W * f
  end
end

-- The notes on the strip: the first three of `shown` (a list of notes); an empty list hides it.
function M.strip(shown)
  local e = E.strip
  local n = #shown
  if n > 3 then n = 3 end
  if n > 0 and shown[1] ~= e[1] then e.slide = true end  -- (a new first note: the strip slides up to its place)
  if not e.on then e.key, e.from = nil, nil end
  e.n, e.dirty, e.on = n, true, n > 0
  for k = 1, 3 do e[k] = shown[k] end
end

-- ---- the start lights -------------------------------------------------------------------------------------------

local LAMP_RED, LAMP_GO = 0xFF2E3BFF, 0x6CF08AFF
local LAMP, LAMP_GAP, PLATE = 40, 17, 62
local GANTRY_H = LAMP + 28

-- Where the start lights' top is (a part of the window's height): under the pace notes, when those are where they
-- are at first, at the top in the middle. A message goes under the lights, whether they are on or not.
local CARD_TOP = 0.34  -- the result card's top, a part of the window's height
local function under()
  local top = 0.172
  if S.notes_y < 0.3 and S.notes_x > 0.25 and S.notes_x < 0.75 then
    local low = S.notes_y + (CARD1_H + 14) * S.scale / 1080
    if low > top then top = low end
  end
  return top
end

-- The lights in their housing, and at its right end the seconds left; all green and GO at the start.
local function paintLamps(e)
  local lamps = e.total * LAMP + (e.total - 1) * LAMP_GAP
  local total = lamps + (e.text and 18 + PLATE or 0)
  centred(e, total + 40, GANTRY_H, under())
  OX, OY = OX + 20 * KX, OY + 14 * KY
  glass(-20, -14, total + 40, GANTRY_H, e.go and LAMP_GO or nil, 0xC0, 18)
  if e.text then  -- the plate the number stands on
    local px = lamps + 18
    G(px, -5, PLATE, LAMP + 10, 0x00000078, 0x00000040, false, 9)
    G(px, -5, PLATE, LAMP + 10, tint(e.go and LAMP_GO or L.B, 0x90), tint(e.go and LAMP_GO or L.A, 0x50), false, 9, 1.4)
    if e.go then
      Wt(e.text, px + PLATE / 2, LAMP / 2 + 0.5, 34 + (e.pop or 0) * 6, GOOD, 1, L.WHITE, true)
    else
      Wt(e.text, px + PLATE / 2, LAMP / 2 + 0.5, #e.text > 1 and 38 or 46, L.WHITE, 1, L.B, true)
    end
  end
  for k = 1, e.total do
    local cx, cy = (k - 1) * (LAMP + LAMP_GAP) + LAMP / 2, LAMP / 2
    local color = e.go and LAMP_GO or (k <= e.lit and LAMP_RED or nil)
    if not CAN.gradient then
      R(cx - LAMP / 2, 0, LAMP, LAMP, color or 0x3A4048FF)
    elseif color then
      disc(cx, cy, LAMP + 20, tint(color, 0x26))  -- its glow
      disc(cx, cy, LAMP + 9, tint(color, 0x40))
      disc(cx, cy, LAMP + 5, 0x0A0604FF)          -- the lamp's housing
      disc(cx, cy, LAMP, color)
      disc(cx - LAMP * 0.15, cy - LAMP * 0.17, LAMP * 0.30, 0xFFFFFF58)
    else
      disc(cx, cy, LAMP + 5, 0x0A0604FF)
      disc(cx, cy, LAMP, 0xFFFFFF16)
      disc(cx, cy, LAMP, 0xFFFFFF38, 2)
    end
  end
end

-- The start lights: `lit` of `total` red, or all green when go; nil hides them.
function M.lamps(lit, total, go, label)
  local e = E.lamps
  if not lit then e.on = false return end
  go = go == true
  if go and not e.go then e.pop, e.popAt = 2, nil end  -- (the word swells as the lights go green, then settles)
  if not go then e.pop = nil end
  if not e.on then e.key, e.from = nil, nil end
  e.on, e.dirty, e.lit, e.total, e.go, e.text = true, true, lit, total, go, label
end

-- ---- a message --------------------------------------------------------------------------------------------------

-- A long line under a message goes on two lines, so the plate is not a ribbon half the window wide: broken after
-- the sentence or the colon nearest its middle, or at the space nearest its middle where it has neither there.
local LINE_ROOM = 560
local function halves(s)
  if tw(s, 18) <= LINE_ROOM then return s, nil end
  local n = #s
  local mid, best, at = n / 2, nil, nil
  local i = s:find("[%.:;] ", 1)
  while i do
    local d = i + 1 - mid
    if d < 0 then d = -d end
    if d < n * 0.3 and (not best or d < best) then best, at = d, i + 1 end
    i = s:find("[%.:;] ", i + 1)
  end
  if not at then
    i = s:find(" ", 1, true)
    while i do
      local d = i - mid
      if d < 0 then d = -d end
      if not best or d < best then best, at = d, i end
      i = s:find(" ", i + 1, true)
    end
  end
  if not at then return s, nil end
  return s:sub(1, at - 1), s:sub(at + 1)
end

local function paintMsg(e)
  local color = e.color or L.WHITE
  local alarm = e.color == BAD or e.color == WARN
  local wide = tw(e.text, 34)
  if e.sub then
    local w2 = tw(e.sub, 18)
    if w2 > wide then wide = w2 end
    if e.sub2 then
      w2 = tw(e.sub2, 18)
      if w2 > wide then wide = w2 end
    end
  end
  local h = e.sub and (e.sub2 and 108 or 86) or 60
  local w = 70 + wide + 26
  local ky = S.scale / 1080
  local top, axis = under() + (GANTRY_H + 16) * ky, nil  -- (under the start lights)
  local card = E.card
  if card.on then  -- over the result card and in line with it, whatever the display's size
    axis = card.mid
    local high = CARD_TOP - (h + 12) * ky
    -- (but under what is above it: the start lights, the notes, the clock)
    local least = 0.008
    if E.lamps.on then
      least = top
    elseif E.strip.on then
      least = under()
    end
    local kx, small = ky * S.ax, E.clock.small or 1
    if E.clock.on and S.clock_y < 0.3 and (axis or 0.5) - w * kx / 2 < S.clock_x + (CLOCK_W * small + 8) * kx then
      local low = S.clock_y + (CLOCK_H * small + 6) * ky  -- (the clock reaches under where the message is)
      if low > least then least = low end
    end
    if high < least then high = least end
    if high < top then top = high end
  end
  centred(e, w, h, top, axis)
  glass(0, 0, w, h, e.color, 0xB0, 14)
  -- its sign, on a block of its colour
  G(8, 8, 48, h - 16, tint(color, 0x48), tint(color, 0x22), false, 9)
  if alarm then
    warning(32, h / 2, 30, color)
  elseif e.color == GOOD then
    tick(32, h / 2, 28, color)
  else
    chevron(26, h / 2, 9, 5, color) chevron(37, h / 2, 9, 5, tint(color, 0x80))
  end
  Wt(e.text, 70, e.sub and 31 or 30, 34, color, 0, e.color and L.WHITE or L.BLUSH, true)
  if e.sub then T(e.sub, 70, 63, 18, L.DIM) end
  if e.sub2 then T(e.sub2, 70, 85, 18, L.DIM) end
  if alarm then hazard(70, h - 9, wide, 3.5, tint(color, 0xA0)) end
end

-- A line in the middle of the screen, with a smaller one under it (on two lines where it is long); nil hides it.
function M.message(t, color, sub)
  local e = E.msg
  if not t then e.on = false return end
  if e.on and e.text == t and e.color == color and e.said == sub then return end
  if not e.on or e.text ~= t then e.slide = true end
  if not e.on then e.key, e.from = nil, nil end
  e.on, e.dirty, e.text, e.color, e.said = true, true, t, color, sub
  e.sub, e.sub2 = nil, nil
  if sub then e.sub, e.sub2 = halves(sub) end
end

-- ---- the course's shape -----------------------------------------------------------------------------------------

-- A course's line made ready to draw small: X, Y (the stage's line, metres) as 72 points evenly along it, in a
-- box one wide (north up). upto: metres from the start to draw (the finish), all of it when left out.
-- Or M.shape(line, upto), line as a stage file has it: x, y, z of each point after one another.
-- Gives nil for a line that is no line.
local function shapeOf(X, Y, upto)
  if Y == nil or math.type(Y) then  -- (a stage file's line)
    local xs, ys = {}, {}
    for i = 1, #X // 3 do xs[i], ys[i] = X[i * 3 - 2], X[i * 3 - 1] end
    X, Y, upto = xs, ys, Y
  end
  local n = #X
  if n < 2 or #Y < n then return nil end
  local D, total = {0}, 0
  for i = 2, n do
    local dx, dy = X[i] - X[i - 1], Y[i] - Y[i - 1]
    total = total + (dx * dx + dy * dy) ^ 0.5
    D[i] = total
  end
  if upto and upto > 0 and upto < total then total = upto end
  if total <= 0 or total ~= total then return nil end
  local N = 72
  local xs, ys, k = {}, {}, 1
  local x0, y0, x1, y1
  for j = 1, N do
    local d = total * (j - 1) / (N - 1)
    while k < n - 1 and D[k + 1] < d do k = k + 1 end
    local seg = D[k + 1] - D[k]
    local t = seg > 0 and (d - D[k]) / seg or 0
    if t > 1 then t = 1 end
    local x, y = X[k] + (X[k + 1] - X[k]) * t, Y[k] + (Y[k + 1] - Y[k]) * t
    xs[j], ys[j] = x, y
    if j == 1 then x0, y0, x1, y1 = x, y, x, y end
    if x < x0 then x0 = x elseif x > x1 then x1 = x end
    if y < y0 then y0 = y elseif y > y1 then y1 = y end
  end
  local span = x1 - x0
  if y1 - y0 > span then span = y1 - y0 end
  if span <= 0 or span ~= span then return nil end
  for j = 1, N do
    xs[j], ys[j] = (xs[j] - x0) / span, (y1 - ys[j]) / span
  end
  return {n = N, x = xs, y = ys, w = (x1 - x0) / span, h = (y1 - y0) / span}
end
function M.shape(X, Y, upto)
  local good, shape = pcall(shapeOf, X, Y, upto)  -- (anything that is no line of numbers: no shape)
  return good and shape or nil
end

-- The shape in the box (x, y, w, h) of the frame: the line, the start as a ring, the finish as a spot, the
-- splits (marks, parts of the way) as small diamonds. back: the stage is driven from the line's end to its start.
local function map(sh, x, y, w, h, marks, color, back)
  local k = w / (sh.w > 0.05 and sh.w or 0.05)
  local kh = h / (sh.h > 0.05 and sh.h or 0.05)
  if kh < k then k = kh end
  local ox, oy = x + (w - sh.w * k) / 2, y + (h - sh.h * k) / 2
  local xs, ys = sh.x, sh.y
  for i = 1, sh.n - 1 do
    local ax, ay, bx, by = ox + xs[i] * k, oy + ys[i] * k, ox + xs[i + 1] * k, oy + ys[i + 1] * k
    local dx, dy = bx - ax, by - ay
    local len = (dx * dx + dy * dy) ^ 0.5
    if len > 0 then  -- (a little longer than it is, so the joints close)
      dx, dy = dx / len * 0.7, dy / len * 0.7
      Ln(ax - dx, ay - dy, bx + dx, by + dy, 2.6, color)
    end
  end
  if marks then
    for i = 1, #marks do
      local f = marks[i]
      if f > 0 and f < 1 then
        local j = floor(1 + f * (sh.n - 1) + 0.5)
        local mx, my = ox + xs[j] * k, oy + ys[j] * k
        P(L.B, {mx, my - 5, mx + 5, my, mx, my + 5, mx - 5, my})
      end
    end
  end
  -- the finish a spot, the start a ring (around the finish's spot, where a lap ends as it began)
  local sx, sy, fx, fy = ox + xs[1] * k, oy + ys[1] * k, ox + xs[sh.n] * k, oy + ys[sh.n] * k
  if back then sx, sy, fx, fy = fx, fy, sx, sy end
  local lap = (sx - fx) * (sx - fx) + (sy - fy) * (sy - fy) < 100
  if lap then sx, sy = fx, fy end
  disc(fx, fy, 10, L.A)
  disc(fx, fy, 4, L.GAP)
  if not lap then disc(sx, sy, 12, L.GAP) end
  disc(sx, sy, lap and 16 or 12, GOOD, 2.4)
end

-- ---- the result -------------------------------------------------------------------------------------------------

local CARD_W = 660
local MEDAL = {0xFFC83DFF, 0xD8DEE6FF, 0xD0803CFF}

local function paintCard(e)
  local lines = e.lines
  local hero = lines[1] and lines[1][2] and lines[1] or nil  -- the time: the first line, drawn big
  local rows = #lines - (hero and 1 or 0)
  local h = 80 + (hero and 96 or 0) + rows * 30 + (e.foot and 48 or 12)
  local top = CARD_TOP
  if E.lamps.on then  -- (under the start lights, should they be on)
    local low = under() + (GANTRY_H + 10) * S.scale / 1080
    if low > top then top = low end
  end
  -- (where it has no room beside the menu and its card, it is not drawn until the menu is shut: the menu's own
  -- pages have the time)
  if not centred(e, CARD_W, h, top) then return end
  glass(0, 0, CARD_W, h, e.color, 0xA0, 14)
  checker(15, 9, 63, 2, 10, tint(L.WHITE, 0x34))  -- the finish flag along its top
  -- the stage's name and what kind of run it was
  local room = CARD_W - 40
  if e.tag then
    local c = e.tag_color or L.B
    room = room - chip(CARD_W - 20, 52, e.tag, 16, c == L.MENU.dim and L.B or c) - 14
  end
  Wt(fit(e.title or "", 34, room), 20, 52, 34, L.TITLE, 0, L.WHITE, true)
  R(20, 75, CARD_W - 40, 1.4, tint(e.color or L.A, 0xB0))
  local y = 80
  if hero then
    T(hero[1] or "", 22, y + 13, 15, L.DIM)
    Wt(hero[2], 20, y + 56, 62, L.WHITE, 0, hero[3] == GOOD and GOOD or L.B, true)
    local right = CARD_W - 20
    if e.map then
      G(right - 190, y + 4, 190, 86, 0x00000048, 0x00000028, false, 8)
      G(right - 190, y + 4, 190, 86, tint(L.WHITE, 0x30), tint(L.WHITE, 0x18), false, 8, 1)
      map(e.map, right - 180, y + 12, 170, 70, e.marks, L.WHITE)
    else
      sunset(right - 92, y + 84, 44, 0xB0)
      ridge(right - 186, y + 84, 186, 20)
    end
    right = right - 204
    if e.place then  -- where the run came in: a medal's ring for the first three
      local cx, cy = right - 40, y + 47
      local ring = MEDAL[e.place] or tint(L.WHITE, 0x70)
      disc(cx, cy, 80, 0x00000050)
      disc(cx, cy, 78, ring, 4)
      if MEDAL[e.place] then disc(cx, cy, 66, tint(ring, 0x50), 1.5) end
      Wt(tostring(e.place), cx, cy - (e.field and 6 or 0), 38, L.WHITE, 1, MEDAL[e.place] or L.BLUSH)
      if e.field then T("OF " .. e.field, cx, cy + 22, 13, L.DIM, 1) end
    end
    y = y + 96
  end
  -- the rest of what there is to say, in rows
  for i = hero and 2 or 1, #lines do
    local l = lines[i]
    local c = l[3]
    if (i - (hero and 2 or 1)) % 2 == 0 then G(14, y, CARD_W - 28, 30, 0xFFFFFF10, 0xFFFFFF10, false, 5) end
    if c == GOOD or c == BAD or c == WARN then G(18, y + 6, 3.5, 18, c, c, false, 1.7) end
    T(l[1] or "", 30, y + 15, 20, c or L.WHITE)
    if l[2] then T(l[2], CARD_W - 28, y + 15, 20, c or L.WHITE, 2) end
    y = y + 30
  end
  if e.foot then
    G(14, y + 10, CARD_W - 28, 28, 0x00000050, 0x00000030, false, 8)
    chevron(CARD_W / 2 - tw(e.foot, 16) / 2 - 16, y + 24, 5, 3, tint(L.A, 0xD0))
    T(e.foot, CARD_W / 2, y + 24, 16, L.DIM, 1)
  end
end

-- The result card: {title, tag, tag_color, lines = {{left, right, color}, ...}, foot, color, place, field, map,
-- marks}; nil hides it. The first line (the time) is drawn big. place, field: where the run came in and of how
-- many, for the medal. map: the course's shape (M.shape), marks: its splits as parts of the way.
function M.card(d)
  local e = E.card
  E.msg.dirty = true  -- (a message goes over the card, in line with it)
  if not d then e.on = false return end
  if not e.on then e.slide, e.key, e.from = true, nil, nil end
  e.on, e.dirty = true, true
  e.title, e.tag, e.tag_color, e.lines, e.foot, e.color = d.title, d.tag, d.tag_color, d.lines or {}, d.foot, d.color
  e.place, e.field, e.map, e.marks = d.place, d.field, d.map, d.marks
end

-- ---- every frame ------------------------------------------------------------------------------------------------

-- How far along a piece's slide into place it is: 1 at the start, 0 when it is there.
local function slide(e, now, ms)
  if e.slide then e.slide, e.slideAt = nil, now end
  local at = e.slideAt
  if not at then return 0 end
  local t = (now - at) / ms
  if t >= 1 or t < 0 or now == 0 then e.slideAt = nil return 0 end
  t = 1 - t
  return t * t * t
end

local function show(e, paint, dx, dy)
  dx, dy = dx or 0, dy or 0
  if not S.layers then  -- (drawn straight: the frame itself is away from its place by the slide)
    SHX, SHY = dx, dy
    paint(e)
    SHX, SHY = 0, 0
    return
  end
  if e.dirty or not e.layer then
    local l = vh.layer_begin(e.layer)
    if not l then return paint(e) end  -- (no layer to be had: drawn straight, this frame)
    paint(e)
    vh.layer_end()
    e.layer, e.dirty = l, false
  end
  vh.draw.layer(e.layer, dx + glide(e, S.now), dy)
end

-- The clock: the panel a layer, and the time a layer that holds the panel's and the digits over it.
local function showClock(e, dx)
  if not S.layers then paintClock(e) return paintTime(e) end
  if e.dirty or not e.back then
    local l = vh.layer_begin(e.back)
    if not l then paintClock(e) return paintTime(e) end
    paintClock(e)
    vh.layer_end()
    e.back, e.dirty, e.dirtyT = l, false, true
  end
  if e.dirtyT or not e.layer then
    local l = vh.layer_begin(e.layer)
    if not l then paintClock(e) return paintTime(e) end
    vh.draw.layer(e.back, 0, 0)
    paintTime(e)
    vh.layer_end()
    e.layer, e.dirtyT = l, false
  end
  vh.draw.layer(e.layer, dx, 0)
end

-- What is on is drawn: one call a piece, unless a piece changed since it was last recorded. now: the time in
-- ms (vh.ticks), for the slides; left out, it is asked for.
function M.draw(now)
  local clock, strip, lamps, msg, card = E.clock, E.strip, E.lamps, E.msg, E.card
  -- the menu, while its window is drawn: the pieces make room for it, laid out again when it comes, goes or moves
  local menu = S.menu
  if menu then
    S.menuLife = S.menuLife - 1
    if S.menuLife < 0 then menu, S.menu = nil, nil end
  end
  local sig = menu and menu[1] + menu[2] * 3 + menu[3] * 7 or -1
  if sig ~= S.menuSig then
    S.menuSig = sig
    soil()
  end
  if not (clock.on or strip.on or lamps.on or msg.on or card.on) then return end
  now = now or (TICKS and TICKS()) or 0
  S.now = now
  -- a piece in turn is recorded again, so the pictures of its letters stay ViceHook's (see the top of the file)
  if now - S.freshAt >= 300 or now < S.freshAt then
    S.freshAt = now
    S.freshK = S.freshK % #ORDER + 1
    if CAN.styled and S.outline then ORDER[S.freshK].dirty = true end
  end
  local kx = S.scale / 1080 * S.ax
  local ky = S.scale / 1080
  -- (the menu stands where the clock is: the clock waits)
  if clock.on and not menu then
    showClock(clock, -40 * kx * slide(clock, now, 220))
  end
  if strip.on then show(strip, paintStrip, 44 * kx * slide(strip, now, 170), 0) end
  if lamps.on then
    if lamps.pop and lamps.go then  -- the word swells and settles: three sizes, each recorded once
      if not lamps.popAt then lamps.popAt = now end
      local pop = now - lamps.popAt < 70 and 2 or (now - lamps.popAt < 150 and 1 or 0)
      if now == 0 then pop = 0 end
      if pop ~= lamps.pop then lamps.pop, lamps.dirty = pop, true end
      if pop == 0 then lamps.pop = nil end
    end
    show(lamps, paintLamps)
  end
  if card.on then show(card, paintCard, 0, 26 * ky * slide(card, now, 220)) end
  if msg.on then show(msg, paintMsg, 0, -18 * ky * slide(msg, now, 150)) end  -- (last: over the card, if they meet)
end

-- The whole window dark, for the moment the car is moved to a start far away. a: 0 to 1.
function M.curtain(a)
  local alpha = floor(a * 255 + 0.5)
  if alpha <= 0 then return end
  if alpha > 255 then alpha = 255 end
  vh.draw.rect(0, 0, 1, 1, alpha)
end

-- Everything off the screen.
function M.clear()
  for _, e in ipairs(ORDER) do e.on = false end
end

-- Whether anything is on.
function M.any()
  return E.clock.on or E.strip.on or E.lamps.on or E.msg.on or E.card.on or false
end

-- Whether the pace notes are on the screen.
function M.stripOn() return E.strip.on == true end

-- The layers given back, when the mod closes.
function M.free()
  for _, e in ipairs(ORDER) do
    if e.layer then pcall(vh.layer_free, e.layer) end
    if e.back then pcall(vh.layer_free, e.back) end
    e.layer, e.back, e.on = nil, nil, false
  end
end

-- ---- beside the menu ---------------------------------------------------------------------------------------------

-- The course's card beside the menu (M.side): its corner at the frame's.
local SIDE_W = 310
local function paintSide(d)
  local rows = d.rows or {}
  local h = 46 + (d.map and 176 or 0) + #rows * 27 + (d.foot and 34 or 8)
  if CAN.gradient then
    G(-3, 0, SIDE_W + 6, h + 7, 0x00000026, 0x00000026, false, 4)
    G(0, 0, SIDE_W, h, L.MENU.bg, L.BG2, false)
    G(0, 0, SIDE_W, h, L.RIM_A, L.RIM_B, true, 0, 1.5)
    G(0, 0, SIDE_W, 35, L.MENU.bar, tint(L.MENU.bar, 0x40), true)
  else
    R(0, 0, SIDE_W, h, L.MENU.bg)
  end
  local room = SIDE_W - 28
  if d.tag then room = room - chip(SIDE_W - 12, 17, d.tag, 14, d.tag_color or L.B) - 10 end
  T(fit(d.title or "", 20, room), 14, 17, 20, L.TITLE)
  local y = 44
  if d.map then
    G(12, y, SIDE_W - 24, 166, 0x00000050, 0x00000028, false, 8)
    G(12, y, SIDE_W - 24, 166, tint(L.WHITE, 0x30), tint(L.WHITE, 0x14), false, 8, 1)
    map(d.map, 26, y + 14, SIDE_W - 52, 138, d.marks, L.WHITE, d.reverse)
    y = y + 176
  end
  for i = 1, #rows do
    local r = rows[i]
    if i % 2 == 1 then R(8, y, SIDE_W - 16, 27, 0xFFFFFF0C) end
    T(r[1] or "", 16, y + 13.5, 17, L.MENU.dim)
    if r[2] then T(fit(r[2], 17, SIDE_W - 40 - tw(r[1] or "", 17)), SIDE_W - 16, y + 13.5, 17, r[3] or L.WHITE, 2) end
    y = y + 27
  end
  if d.foot then T(fit(d.foot, 15, SIDE_W - 28), 14, y + 17, 15, L.BLUSH) end
end

-- The menu is open at this place (parts of the window): the pieces make room for it while it is (M.draw), and D, if
-- there is one, is drawn beside it: {title, tag, tag_color, map (M.shape), marks, reverse, rows = {{left, right,
-- color}, ...}, foot}. Called on every frame the menu is open.
local MBOX = {0, 0, 0}
function M.beside(d, left, top, right, sw, sh)
  if sw and sh and sw > 0 and sh > 0 then S.ax = sh / sw end
  if d then
    frameRaw(right, top)
    OX = OX + 12 * KX
    paintSide(d)
    right = OX + SIDE_W * KX
  end
  MBOX[1], MBOX[2], MBOX[3] = left, top, right
  S.menu, S.menuLife = MBOX, 2
end

return M
