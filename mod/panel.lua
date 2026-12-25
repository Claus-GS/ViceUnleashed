-- How the menu looks and how it is worked: the sunset at the top, a list of rows, and a foot that says what the row
-- under the cursor does. menu.lua and the pages of the other parts say which rows there are, afresh on every frame;
-- this file has the cursor, the scrolling and the drawing, and knows nothing of what a row is for.
--
-- A frame: P.begin(how) looks at the keys, the pad and the mouse; P.row(r) is called for each row from the top and says
-- what was done to it; P.finish() draws them all. The design is claus's pick of Dec 24 (sizes in pixels of a window
-- 720 high).
local C = require("core")
local L = require("letters")
local HAS = C.HAS

local P = {hot = 1}  -- hot: the row the cursor is on, counted over the rows it can stand on

local X, Y, W = 48, 40, 360
local BANNER, STATUS, LIST = 84, 36, 352
local ROW, LABEL, LINE = 44, 26, 13
local WHITE, SUN, TIP, HINT = 0xFFF4F8FF, 0xFFD45AFF, 0xFFD3E4FF, 0xE8BFD4FF
local BACK, FOOT, HOT, OFF, TRACK = 0x1C0B26F2, 0x120619FF, 0xD01870FF, 0xB98AA8FF, 0xFFFFFF33
local INK, SHADE = 0x1C0B26FF, 0x3A1040FF
local HOLD, AGAIN = 400, 80  -- (ms: an arrow held goes on by itself after the first, and then at every one of these)

-- ---- drawing in the design's pixels --------------------------------------------------------------------------------

local kx, ky = 1 / 1280, 1 / 720
local function size()
  local w, h = C.screen()
  kx, ky = 1 / 1280, 1 / 720
  if w and h and w > 0 and h > 0 then kx = ky * h / w end
end

local function box(x, y, w, h, color, r, line)
  if HAS.gradient and (r or line) then
    vh.draw.gradient(x * kx, y * ky, w * kx, h * ky, color, color, false, (r or 0) * ky, (line or 0) * ky)
  elseif not line then
    vh.draw.rect(x * kx, y * ky, w * kx, h * ky, color)
  else
    vh.draw.rect(x * kx, y * ky, w * kx, line * ky, color)
    vh.draw.rect(x * kx, (y + h - line) * ky, w * kx, line * ky, color)
    vh.draw.rect(x * kx, y * ky, line * kx, h * ky, color)
    vh.draw.rect((x + w - line) * kx, y * ky, line * kx, h * ky, color)
  end
end
local function shape(color, ...)
  local p = {...}
  for i = 1, #p, 2 do p[i], p[i + 1] = p[i] * kx, p[i + 1] * ky end
  vh.draw.poly(p, color)
end
-- (a line as a thin four-cornered shape: vh.draw.line isn't in every stand-in for ViceHook)
local function stroke(x1, y1, x2, y2, w, color)
  local dx, dy = x2 - x1, y2 - y1
  local n = w / 2 / math.sqrt(dx * dx + dy * dy)
  local nx, ny = -dy * n, dx * n
  shape(color, x1 + nx, y1 + ny, x2 + nx, y2 + ny, x2 - nx, y2 - ny, x1 - nx, y1 - ny)
end
-- Text with the middle of its capitals at MID; ALIGN: X is its left (0), middle (1) or right (2)
local function words(font, text, x, mid, px, color, align)
  vh.draw.text(text, x * kx, (mid - font.mid * px) * ky, px * ky, color, align or 0, font.id)
end

-- A picture of the mod's folder; false if it can't be had, and then the menu does without
local pictures = {}
local function picture(name)
  if pictures[name] == nil then
    local ok, id
    if vh.has("texture") and vh.has("draw.image") then ok, id = pcall(vh.texture, name) end
    pictures[name] = ok and math.type(id) == "integer" and id or false
    if not pictures[name] then vh.log(C.TAG .. ": the menu's picture " .. name .. " can't be loaded") end
  end
  return pictures[name]
end

-- ---- what is pressed -----------------------------------------------------------------------------------------------

local KEYS = {up = "UP", down = "DOWN", left = "LEFT", right = "RIGHT", a = "RETURN", b = "ESCAPE"}
local pads, since, mouse = {}, {}, {}

-- The menu comes up: whatever is down now was pressed for something else
function P.open()
  local pad, m = C.pad() or {}, vh.has("mouse") and vh.mouse() or nil
  for b in pairs(KEYS) do pads[b], since[b] = pad[b] == true, nil end
  mouse = {x = m and m.x, y = m and m.y, left = m and m.left}
  P.shown = nil
end

local function pressed(b, pad, now)
  local down, was = pad[b] == true, pads[b]
  pads[b] = down
  if (down and not was) or vh.key_pressed(KEYS[b]) then
    since[b] = now + HOLD
    return true
  end
  if b == "a" or b == "b" or not since[b] then return false end
  if not down and not (HAS.key_down and vh.key_down(KEYS[b])) then since[b] = nil return false end
  if now < since[b] then return false end
  since[b] = now + AGAIN
  return true
end

local F = nil          -- this frame: the rows and what was pressed
local tops, last = 1, {}  -- the first row shown; where the rows were drawn, for the mouse

-- HOW: title, stage (the orange one), status and status_color (the line under the banner, nil: none), home (the
-- first page), still (a row waits for a button: nothing here works), mute (the arrows are the menu's own combo now)
function P.begin(how)
  local now, pad = C.now or vh.ticks(), C.pad() or {}
  size()
  F = {how = how, rows = {}, n = 0}
  local up, down = pressed("up", pad, now), pressed("down", pad, now)
  local left, right = pressed("left", pad, now), pressed("right", pad, now)
  local a, b = pressed("a", pad, now), pressed("b", pad, now)
  local out = vh.key_pressed("ESCAPE") or vh.key_pressed("BACK")
  b = b or out
  if HAS.block then
    for _, k in ipairs({"UP", "DOWN", "LEFT", "RIGHT", "RETURN", "ESCAPE", "BACK"}) do vh.block_input(k) end
    vh.block_input("pad")
  end
  local m = vh.has("mouse") and vh.mouse() or nil
  local click, over = false, nil
  if m then
    click = m.left and not mouse.left
    local moved = m.x ~= mouse.x or m.y ~= mouse.y
    mouse = {x = m.x, y = m.y, left = m.left}
    local x, y = (m.x or -1) / kx, (m.y or -1) / ky
    if m.inside ~= false and P.shown and x >= X and x <= X + W and y >= Y and y <= last.foot then
      if HAS.block then vh.block_input("mouse") end
      if not how.still then
        for _, r in ipairs(last) do if y >= r.y and y < r.y + ROW then over = r end end
        if over and (moved or click) then P.hot, P.peek = over.i, nil end
        if click and last.back and y >= last.back[1] and x >= last.back[2] and x <= last.back[3] then b = true end
        F.x = x
      end
    end
  end
  F.escape, F.over = out, over
  if how.still then
    for k in pairs(since) do since[k] = nil end
    return
  end
  if how.mute then up, down, left, right = false, false, false, false end
  F.back = b
  F.step = (right and 1 or 0) - (left and 1 or 0)
  F.enter = a
  if over and click then F.click = true end
  local n = P.count or 0
  if up or down then
    local more = last.more
    if down and (n == 0 or P.hot >= n) and more then P.peek, tops = true, tops + 3
    elseif up and (P.peek or n == 0) then
      P.peek = nil
      tops = math.max(1, tops - 3)
    elseif n > 0 then P.hot = (P.hot - 1 + (down and 1 or -1)) % n + 1 end
  end
  if P.peek and (F.enter or F.step ~= 0) then P.peek, F.enter, F.step = nil, false, 0 end
end

-- The rows once more from the top, for another page (this frame's press has done its work)
function P.again(how)
  F.how, F.rows, F.n = how, {}, 0
  F.enter, F.click, F.step, F.back = false, false, 0, false
end

-- The cursor to a row, on a page just opened (1) or come back to
function P.to(i) P.hot, P.peek, P.asked, tops, P.count = i, nil, nil, 1, nil end

-- A row that is pressed twice: true with the second press. ID: which one. Moved off, or left for SURE ms, it asks
-- again.
local SURE = 5000
function P.asks(id)
  local q = P.asked
  return q ~= nil and q.id == id and q.hot == P.hot and (C.now or vh.ticks()) - q.at < SURE
end
function P.sure(id, enter)
  if not enter then return false end
  if P.asks(id) then P.asked = nil return true end
  P.asked = {id = id, hot = P.hot, at = C.now or vh.ticks()}
  return false
end

-- A row: kind (label, line, page, action, switch, pick, slider), text, tip, value (a text at its right), color, icon,
-- on (a switch), part (a slider: how far along, 0 to 1). Gives whether it was pressed, and which way it was stepped.
function P.row(r)
  F.rows[#F.rows + 1] = r
  if r.kind == "label" or r.kind == "line" then return false, 0 end
  F.n = F.n + 1
  r.i = F.n
  if r.i ~= P.hot or F.how.still then return false, 0 end
  local enter, step = F.enter, F.step or 0
  local ranged = r.kind == "pick" or r.kind == "slider"
  if F.click then
    local less = F.over.less
    if ranged and less and F.x >= less and F.x < less + 28 then step = -1
    elseif ranged and F.x >= X + W - 8 - 28 then step = 1
    else enter = true end
  end
  if r.kind == "page" and step > 0 then enter = true end
  if r.kind == "pick" and enter then enter, step = false, 1 end
  if r.kind == "switch" and step ~= 0 then enter = true end
  return enter and r.kind ~= "slider", step
end

-- ---- the picture ---------------------------------------------------------------------------------------------------

local ROWS, SMALL, BIG

local function banner(how)
  local id = picture(how.stage and "banner-stage.png" or "banner.png")
  if id then
    vh.draw.image(id, X * kx, Y * ky, W * kx, BANNER * ky, 1)
  elseif HAS.gradient then
    local a, b, c = 0x3B1360FF, 0xD63A86FF, 0xFFA15EFF
    if how.stage then a, b, c = 0x5A1B3AFF, 0xD9542BFF, 0xFFB03AFF end
    vh.draw.gradient(X * kx, Y * ky, W * kx, 60 * ky, a, b, false, 10 * ky)
    vh.draw.gradient(X * kx, (Y + 50) * ky, W * kx, (BANNER - 50) * ky, b, c, false)
  else
    box(X, Y, W, BANNER, how.stage and 0xD9542BFF or 0xD63A86FF)
  end
  local text, px = L.fit(BIG, how.title, 37, 24, W - 36 - (id and 60 or 0))
  local mid = Y + 39
  words(BIG, text, X + 18, mid + 2, px, SHADE)
  words(BIG, text, X + 19, mid + 1, px, SHADE)
  words(BIG, text, X + 18, mid, px, WHITE)
end

local function height(r) return r.kind == "label" and LABEL or r.kind == "line" and LINE or ROW end

-- Which rows are shown: from TOPS on as many as fit, the cursor's always (but while he looks past the last one)
local function scroll(rows)
  local n, at = #rows, nil
  for i, r in ipairs(rows) do if r.i == P.hot then at = i end end
  local function fits(from, to)
    local h = 0
    for i = from, to do h = h + height(rows[i]) end
    return h <= LIST
  end
  local low = n  -- (the least row to begin with that shows the last)
  while low > 1 and fits(low - 1, n) do low = low - 1 end
  tops = math.max(1, math.min(tops, low))
  if at and not P.peek then
    if P.hot == 1 and fits(1, at) then tops = 1
    elseif P.hot == F.n and low <= at then tops = low
    else
      if tops > at then tops = at end
      while not fits(tops, at) do tops = tops + 1 end
      -- (the words over a row come with it)
      while tops > 1 and tops == at and rows[tops - 1].kind == "label" and fits(tops - 1, at) do tops = tops - 1 end
    end
  end
  local to, h = tops, 0
  while to <= n and h + height(rows[to]) <= LIST do h, to = h + height(rows[to]), to + 1 end
  return tops, to - 1, low > 1 and LIST or h, low
end

local function switch(r, y, hot)
  local x = X + W - 8 - 10 - 38
  local c = r.on and SUN or hot and TIP or OFF
  if r.on then box(x, y + 12, 38, 20, c, 10) else box(x, y + 12, 38, 20, c, 10, 2) end
  box(r.on and x + 22 or x + 4, y + 16, 12, 12, r.on and INK or c, 6)
  return x
end

local function drawRow(r, y, hot)
  local x, right, mid = X + 18, X + W - 18, y + ROW / 2
  local ink = hot and WHITE or SUN
  if hot then box(X + 8, y, W - 16, ROW, HOT, 6) end
  if r.icon then
    local id = picture("icon-" .. r.icon .. (hot and "-on.png" or ".png"))
    if id then vh.draw.image(id, x * kx, (y + 10) * ky, 24 * kx, 24 * ky, 1) end
    x = x + 36
  end
  if r.kind == "switch" then right = switch(r, y, hot) - 10
  elseif r.kind == "page" then
    stroke(right - 7, mid - 6, right - 1, mid, 2, WHITE)
    stroke(right - 1, mid, right - 7, mid + 6, 2, WHITE)
    right = right - 20
  end
  local ranged = r.kind == "pick" or r.kind == "slider"
  local value, room = r.value, right - x
  local wide = L.width(ROWS, r.text, 17)
  if ranged then
    -- (the value between two arrows; its box is 44 wide at the least, so a number that grows moves nothing)
    local text, px, w = L.fit(ROWS, value or "", 16, 12, math.max(60, W - 36 - wide - 58))
    w = math.max(44, w)
    local edge = X + W - 8
    r.less = edge - 56 - w
    shape(ink, edge - 18, mid - 7, edge - 18, mid + 7, edge - 10, mid)
    shape(ink, r.less + 18, mid - 7, r.less + 18, mid + 7, r.less + 10, mid)
    words(ROWS, text, edge - 28 - w / 2, mid, px, ink, 1)
    room = r.less - x + 4
  elseif value and value ~= "" then
    local font = r.icon and SMALL or ROWS
    local text, px, w = L.fit(font, value, 15, 12, math.max(room * 0.4, room - wide - 12))
    words(font, text, right, mid, px, r.color or ink, 2)
    room = room - w - 10
  end
  local text, px = L.fit(ROWS, r.text, 17, 13, room)
  words(ROWS, text, x, mid, px, WHITE)
  if r.kind == "slider" then
    box(X + 18, y + ROW - 7, W - 36, 3, TRACK, 1.5)
    local w = (W - 36) * math.max(0, math.min(1, r.part or 0))
    if w >= 1 then box(X + 18, y + ROW - 7, w, 3, ink, w >= 3 and 1.5 or nil) end
  end
end

local function drawLabel(r, y)
  local x, right, mid = X + 18, X + W - 18, y + LABEL / 2
  local room = right - x
  if r.value and r.value ~= "" then
    local text, px, w = L.fit(SMALL, r.value, 15, 12, room * 0.6)
    words(SMALL, text, right, mid, px, r.color or TIP, 2)
    room = room - w - 10
  end
  local text, px = L.fit(SMALL, r.text, 15, 12, room)
  words(SMALL, text, x, mid, px, r.color or TIP)
end

-- The foot's little pictures of the buttons, as on the pad in use, or the keys' names. Each gives its width.
local GLYPH = {}
function GLYPH.a(x, mid)
  stroke(x + 2, mid - 4.5, x + 11, mid + 4.5, 2, WHITE)
  stroke(x + 11, mid - 4.5, x + 2, mid + 4.5, 2, WHITE)
  return 13
end
function GLYPH.b(x, mid)
  box(x, mid - 7, 14, 14, WHITE, 7, 2)
  return 14
end
function GLYPH.arrows(x, mid)
  shape(WHITE, x + 7, mid - 6, x + 7, mid + 6, x, mid)
  shape(WHITE, x + 11, mid - 6, x + 11, mid + 6, x + 18, mid)
  return 18
end
local function glyph(b, x, mid)
  if b == "arrows" then return GLYPH.arrows(x, mid) end
  if not C.onPad() then
    local name = b == "a" and "Enter" or "Esc"
    words(ROWS, name, x, mid, 14, WHITE)
    return L.width(ROWS, name, 14)
  end
  local name = C.button(b)
  if #name == 1 then  -- (an Xbox pad's letters)
    box(x, mid - 8, 16, 16, WHITE, 8, 1.5)
    words(ROWS, name, x + 8, mid, 11, WHITE, 1)
    return 16
  end
  return GLYPH[b](x, mid)
end

-- Draws the frame's rows. TIP_ and COLOR: the foot's line in place of the row's own.
function P.finish(tip, color)
  local how, rows = F.how, F.rows
  ROWS, SMALL, BIG = L.load(L.ROW), L.load(L.TEXT), L.load(L.TITLE)
  P.count = F.n
  if F.n > 0 and P.hot > F.n then P.hot = F.n end
  local from, to, h, low = scroll(rows)
  local top = Y + BANNER + (how.status and STATUS or 0) + 6
  local foot = top + h + 6
  local FOOT_H = 66
  box(X, Y + 4, W, foot + FOOT_H - Y - 4, BACK, 10)
  banner(how)
  if how.status then
    local mid = Y + BANNER + 21
    box(X + 18, mid - 4, 8, 8, how.status_color or SUN, 4)
    local text, px = L.fit(ROWS, how.status, 15, 12, W - 54)
    words(ROWS, text, X + 36, mid, px, how.status_color or SUN)
  end
  local y, cur = top, nil
  last = {foot = foot + FOOT_H, more = to < #rows}
  for i = from, to do
    local r = rows[i]
    if r.kind == "line" then box(X + 18, y + LINE / 2, W - 36, 1, TRACK)
    elseif r.kind == "label" then drawLabel(r, y)
    else
      drawRow(r, y, r.i == P.hot)
      r.y, last[#last + 1] = y, r
      if r.i == P.hot then cur = r end
    end
    y = y + height(r)
  end
  if low > 1 then  -- (more than fits: how far down the list he is)
    local part = (to - from + 1) / #rows
    box(X + W - 5, top + h * (from - 1) / #rows, 3, h * part, 0x8A4A80FF, 1.5)
  end
  -- the foot: its upper corners are square
  box(X, foot, W, FOOT_H, FOOT, 10)
  if HAS.gradient then box(X, foot, W, 20, FOOT) end
  local says = tip or cur and cur.tip or ""
  if says ~= "" then
    local text, px = L.fit(SMALL, says, 15, 12, W - 36)
    words(SMALL, text, X + 18, foot + 19, px, color or TIP)
  end
  local mid, x = foot + 45, X + 18
  local function hint(b, text)
    local x0 = x
    x = x + glyph(b, x, mid) + 6
    words(ROWS, text, x, mid, 14, HINT)
    x = x + L.width(ROWS, text, 14) + 18
    return {foot + 34, x0 - 6, x - 10}
  end
  if not how.still then
    local kind = cur and cur.kind
    if kind == "page" then hint("a", "Open") elseif kind == "switch" then hint("a", "Change")
    elseif kind == "action" then hint("a", "Select") end
    last.back = hint("b", (how.home or how.stage) and "Close" or "Back")
    if kind == "pick" or kind == "slider" then hint("arrows", "Change") end
  end
  P.shown = true
  C.menuRight = (X + W) * kx
  return X * kx, Y * ky, (X + W) * kx
end

-- Was the way back pressed (Circle, Escape, Backspace, the foot's own word)? And while a row waits for a button, Escape
function P.wantsBack() return F.back == true end
function P.wantsOut() return F.escape == true end

return P
