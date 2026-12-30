-- Cut up: weaving through traffic for points. A pass counts when a moving car that was ahead is behind, and how close
-- it was is measured from the side of your car to the side of theirs. Close passes, two cars at once (a gap) and the
-- wrong way pay more, passes in a row raise the multiplier, and a crash ends the run.
--
-- How the traffic is seen. The game lists only the cars it has given its scripts a handle for (ViceHook counted 117 of
-- 209), so a list misses passes. A ray misses none: one goes out of each side of the car on every frame, and one ahead
-- for the car that comes next. It gives the car it meets and the place, so the distance is the real one and no car's
-- size has to be guessed. Three rays a frame, only while this is on and the car is moving.
--
-- Cars and motorbikes. It only looks: nothing is changed on the car, so no other part of the mod can notice it.
local C = require("core")
local SET = require("settings")
local L = require("letters")
local menu = require("menu")
local traffic = require("traffic")
local row, cfg, try = menu.row, SET.cfg, C.try

local M = {}

local REACH = 4.5        -- metres to the side that a car is looked for: the next lane
local AHEAD = 70         -- metres ahead for the next car
local MIN_SPEED = 13.9   -- m/s (50 km/h): slower than this nothing counts
local MIN_FASTER = 2     -- m/s you have to be quicker than the car you pass
local MOVING = 1         -- m/s: a parked car or one that waits is no traffic to weave through
local NEAR, INCHES, CLOSE = 1.0, 0.4, 2.0  -- metres: a near miss, a hair's breadth, close enough for a gap
local GAP_TIME = 0.45    -- seconds between the two sides of a gap
local WAIT = 1.5         -- seconds a car lost from the side has to fall behind
local AGAIN = 10         -- seconds before the same car counts again
local COMBO = 5          -- seconds from one pass to the next
local PER_STEP, MOST = 4, 10  -- links for each step of the multiplier, and its end
local BRAKING, KNOCK, TOUCH = 14, 2, 0.12  -- a crash: slowed harder than brakes do, or a car right at the side
local SHOW = 1.6         -- seconds a pass stays on the screen
local LOST = 3           -- seconds a run's end does

local WHITE, SUN, PINK, GOOD, RED = 0xFFF4F8FF, 0xFFD45AFF, 0xFF4FA3FF, 0x7DF5B0FF, 0xFF6B5BFF
local GLASS = 0x1C0B26C8

-- ---- the run and its points ----------------------------------------------------------------------------------------

local best        -- {score =, combo =, close =}: the player's records
local R           -- the run
local function fresh()
  R = {score = 0, links = 0, passes = 0, chain = 0, left = 0, side = {}, recent = {}, events = {}, news = false}
end
fresh()

local function records()
  if best then return best end
  local t = vh.store.get("cutup", {})  -- (store.json is the player's to edit: anything may be in it)
  if type(t) ~= "table" then t = {} end
  local function num(v, none) return type(v) == "number" and v == v and v >= 0 and v < 1e12 and v or none end
  best = {score = math.floor(num(t.score, 0)), combo = math.floor(num(t.combo, 0)), close = num(t.close, nil)}
  return best
end
local kept = true
local function keep()
  if kept then return end
  kept = true
  vh.store.set("cutup", {score = best.score, combo = best.combo, close = best.close})
end
local function multiplier() return math.min(MOST, 1 + R.links // PER_STEP) end

local function say(text, points, color)
  table.insert(R.events, 1, {text = text, points = points, color = color, left = SHOW})
  R.events[4] = nil
end

-- A pass is certain. P: {close, side, wrong}; SPEED: yours, m/s
local function award(p, speed)
  local b = records()
  R.passes, R.chain = R.passes + 1, R.chain + 1
  local points, links, text, color = 100, 1, "Overtake", WHITE
  if p.close <= INCHES then points, links, text, color = 300, 3, "By a hair", SUN
  elseif p.close <= NEAR then points, links, text, color = 200, 2, "Near miss", PINK end
  if p.wrong then
    points, links = points * 2, links + 1
    text = text == "Overtake" and "Wrong way" or "Wrong way, " .. text:lower()
    if color == WHITE then color = PINK end
  end
  local o = R.last
  if o and o.side ~= p.side and p.close <= CLOSE and o.close <= CLOSE and R.t - o.t <= GAP_TIME then
    points, links, text, color = points + 300, links + 2, "Through the gap", GOOD
    R.last = nil
  else
    R.last = {side = p.side, close = p.close, t = p.t}
  end
  R.links, R.left = R.links + links, COMBO
  points = math.floor(points * math.max(0.5, math.min(3, speed / 27.8)) * multiplier() / 10 + 0.5) * 10
  R.score = R.score + points
  say(p.close <= NEAR and string.format("%s  %.1f m", text, p.close) or text, points, color)
  if R.score > b.score then b.score, R.news, kept = R.score, true, false end
  if R.chain > b.combo then b.combo, kept = R.chain, false end
  if not b.close or p.close < b.close then b.close, kept = math.floor(p.close * 100 + 0.5) / 100, false end
end

local function comboOver() R.links, R.chain, R.left = 0, 0, 0 end

-- The run is over: WHY is shown with what it came to (nil: without a word)
local function over(why)
  keep()
  local was = R
  if was.rays then
    vh.log(string.format("%s: cut up: %s: %d points, %d passes; %d rays met a vehicle %d times, %d cars came beside",
      C.TAG, why and why:lower() or "over", was.score, was.passes, was.rays or 0, was.met or 0, was.seen or 0))
  end
  fresh()
  if why and was.score > 0 then R.done = {why = why, score = was.score, news = was.news, left = LOST} end
end

-- ---- what is beside and ahead --------------------------------------------------------------------------------------

local me = {}  -- the car driven: {car, half (its half width), nose, fast, x, y, z}

local boxes
local function sizeOf(car)
  boxes = boxes or {vh.buffer(16), vh.buffer(16)}
  local low, high = boxes[1], boxes[2]
  local ok = C.call("ENTITY::VI_GET_ENTITY_BOUNDING_BOX", car, low, high)  -- (ViceHook 0.35 and newer know its name)
  if ok then
    local w, l = (high:f32(0) - low:f32(0)) / 2, high:f32(4)
    if w > 0.2 and w < 3 and l > 0.5 and l < 10 then return w, l end
  end
  local two = C.isBike((C.nowOn(car) or {}).kind)
  return two and 0.4 or 0.95, two and 1.1 or 2.3
end
local RIDER = 0.5  -- metres from a bike's middle to past its rider's knees: a ray from nearer in would meet him


local function vector(v) return type(v) == "table" and type(v.x) == "number" and v end
local RIGHT, FRONT = {x = 1, y = 0, z = 0}, {x = 0, y = 1, z = 0}
local OFFSET = "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"

-- A ray from S metres to the right and F ahead of the car's middle, REACH metres on along X, Y, Z: what it meets
local OPT = {}
local function ray(s, f, x, y, z, reach)
  local a, r, n = me.at, me.right, me.front
  local from = {x = a.x + r.x * s + n.x * f, y = a.y + r.y * s + n.y * f, z = a.z + r.z * s + n.z * f + 0.1}
  local to = {x = from.x + x * reach, y = from.y + y * reach, z = from.z + z * reach}
  OPT.ignore = me.car
  R.rays = (R.rays or 0) + 1
  local hit = vh.raycast(from, to, OPT)
  local e = hit and hit.entity
  if not e or try("ENTITY::IS_ENTITY_A_VEHICLE", e) ~= true then return nil end
  R.met = (R.met or 0) + 1
  local p = hit.pos
  return e, math.sqrt((p.x - from.x) ^ 2 + (p.y - from.y) ^ 2 + (p.z - from.z) ^ 2)
end

-- How far a car is ahead of yours (metres along your nose, behind: less than 0), or nil if it is gone
local function aheadOf(e)
  local ok, p = C.call("ENTITY::GET_ENTITY_COORDS", e, true)
  if not ok or not vector(p) or (p.x == 0 and p.y == 0) then return nil end
  return (p.x - me.at.x) * me.front.x + (p.y - me.at.y) * me.front.y, p
end

-- Is it traffic you are passing? Yes or no, and whether it comes towards you
local function passing(e, speed)
  local ok, v = C.call("ENTITY::GET_ENTITY_SPEED", e)
  local good, f = C.call("ENTITY::GET_ENTITY_FORWARD_VECTOR", e)
  if not (ok and good and type(v) == "number" and vector(f)) or v < MOVING then return false end
  local along = f.x * me.front.x + f.y * me.front.y
  if math.abs(along) < 0.6 then return false end  -- (it crosses the road)
  return speed - v * along >= MIN_FASTER, along < 0
end

-- A car's name in the lists below. ViceHook writes a handle the same way each time, and should one ever not, the
-- car is known by being the same one: a pass must never count once for every frame the car is beside you.
local names, named = {}, 0
local function nameOf(e)
  local id = tostring(e)
  local n = names[id]
  if n then return n.id end
  for _, o in pairs(names) do if o.car == e then return o.id end end
  if named >= 200 then names, named = {}, 0 end
  names[id], named = {car = e, id = id}, named + 1
  return id
end

local waiting = {}  -- cars seen at a side, until they are behind: {car, side, close, wrong, till}
local function look(speed, sign)
  local r = me.right
  local e, d = ray(sign * (me.half + 0.02), 0, sign * r.x, sign * r.y, sign * r.z, REACH)
  if not e then return nil end
  local id = nameOf(e)
  local w = waiting[id]
  if w then
    if w.side == sign then w.close, w.till = math.min(w.close, d), R.t + WAIT end
  elseif not R.recent[id] then
    local yes, wrong = passing(e, speed)
    if yes then
      waiting[id] = {car = e, side = sign, close = d, wrong = wrong, till = R.t + WAIT, t = R.t}
      R.seen = (R.seen or 0) + 1
      if R.target and R.target.id == id then R.target.sure = R.t end
    end
  end
  return d
end

local function settle(speed)
  for id, w in pairs(waiting) do
    local ahead = aheadOf(w.car)
    if not ahead or R.t > w.till then waiting[id] = nil
    elseif ahead < -1 then
      waiting[id] = nil
      R.recent[id] = R.t + AGAIN
      w.t = R.t
      award(w, speed)
    end
  end
end

-- The next car in your way: three lines ahead, one of them a frame
local LANES = {0, 2.2, 0, -2.2}
local turn = 0
local function seek(speed)
  turn = turn % #LANES + 1
  local n = me.front
  local e, d = ray(LANES[turn], me.nose + 0.1, n.x, n.y, n.z, AHEAD)
  local T = R.target
  if e and (not T or d < T.d + 3 or R.t - T.seen > 0.3) then
    local id = nameOf(e)
    if not R.recent[id] and passing(e, speed) then
      if T and T.id == id then T.d, T.seen = d, R.t
      else R.target = {id = id, car = e, d = d, seen = R.t, since = R.t} end
    end
  end
  T = R.target
  if T and (R.t - T.seen > 0.7 and not waiting[T.id] or R.recent[T.id]) then R.target = nil end
end

-- ---- the screen ----------------------------------------------------------------------------------------------------

local sw, sh = 16, 9
local function text(s, x, y, size, color, align, font)
  font = L.load(font or L.ROW)
  vh.draw.text(s, x, y, size, color, align or 1, font.id)
end
local function thousands(n)
  local s = tostring(math.floor(n))
  local k
  repeat s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2") until k == 0
  return s
end
local function fade(color, part)
  return color & 0xFFFFFF00 | math.floor((color & 0xFF) * math.max(0, math.min(1, part)))
end
M.TOP = 0.095  -- (under the mod's own notes)

local function plate(x, y, w, h, color)
  if C.HAS.gradient then vh.draw.gradient(x, y, w, h, color, color, false, h * 0.3)
  else vh.draw.rect(x, y, w, h, color) end
end

-- Four corners round the next car: pink, and green as it is beside you
local function bracket()
  local T = R.target
  if not (cfg.cutup_mark and T and vh.world_to_screen) or R.t - T.since < 0.1 then return end
  local ahead, p = aheadOf(T.car)
  if not ahead or ahead < 4 then return end
  local x, y = vh.world_to_screen(p)
  if not x then return end
  C.drew = true
  local h = math.max(0.018, math.min(0.16, 1.1 / ahead))
  local w = h * sh / sw * 1.25
  local color = T.sure and GOOD or fade(PINK, 0.9)
  local t, arm = 0.0028, h * 0.3
  local tx, ax = t * sh / sw, arm * sh / sw
  for i = -1, 1, 2 do
    local cx = x + i * w
    for j = -1, 1, 2 do
      local cy = y + j * h
      vh.draw.rect(i < 0 and cx or cx - ax, cy - t / 2, ax, t, color)
      vh.draw.rect(cx - tx / 2, j < 0 and cy or cy - arm, tx, arm, color)
    end
  end
end

local function draw()
  if not C.HAS.draw then return end
  sw, sh = C.screen()
  if not (sw and sh and sw > 0 and sh > 0) then sw, sh = 16, 9 end
  local k, y = sh / sw, M.TOP
  local D = R.done
  if D and R.score == 0 then
    local a = math.min(1, D.left / 0.5)
    C.drew = true
    plate(0.5 - 0.17 * k, y, 0.34 * k, 0.088, fade(GLASS, a))
    text(thousands(D.score), 0.5, y + 0.004, 0.05, fade(WHITE, a))
    text(D.news and "NEW BEST" or D.why, 0.5, y + 0.055, 0.024, fade(D.news and GOOD or RED, a))
    return
  end
  bracket()
  if R.score == 0 then return end
  C.drew = true
  plate(0.5 - 0.17 * k, y, 0.34 * k, 0.068, GLASS)
  text(thousands(R.score), 0.5 - 0.15 * k, y + 0.004, 0.05, R.news and GOOD or WHITE, 0)
  if R.left > 0 then
    text("x" .. multiplier(), 0.5 + 0.15 * k, y + 0.006, 0.046, SUN, 2)
    vh.draw.rect(0.5 - 0.15 * k, y + 0.059, 0.30 * k * R.left / COMBO, 0.0035, PINK)
  end
  for i, e in ipairs(R.events) do
    local a = math.min(1, e.left / 0.4) * (i == 1 and 1 or 0.6)
    text(e.text .. "   +" .. thousands(e.points), 0.5, y + 0.046 + i * 0.03, i == 1 and 0.028 or 0.022,
      fade(e.color, a))
  end
end

-- ---- each frame ----------------------------------------------------------------------------------------------------

local able
local function can()
  if able == nil then able = vh.has("raycast") and type(vh.raycast) == "function" end
  return able
end
local live, was = false, nil

-- (more traffic is a thing of its own: should it fail, the points go on)
local function traffics(now, car, speed)
  if traffic.failed then return end
  local ok, put = pcall(traffic.frame, now, car, me.at, me.front, speed)
  if not ok then
    traffic.failed = true
    vh.log(C.TAG .. ": more traffic stopped after an error: " .. tostring(put))
  elseif put then
    local id = nameOf(put)
    waiting[id], R.recent[id] = nil, nil  -- (it is ahead again: another car to pass)
  end
end

local function forget() waiting, me.at, was, R.target = {}, nil, nil, nil end
function M.stop()
  if not live then return end
  live = false
  over()
  forget()
  traffic.stop()
  me = {}
end

local function drive(now, car)
  local pos, r, f = try("ENTITY::GET_ENTITY_COORDS", car, true), try(OFFSET, car, RIGHT), try(OFFSET, car, FRONT)
  local speed = try("ENTITY::GET_ENTITY_SPEED", car)
  if not (vector(pos) and vector(r) and vector(f) and type(speed) == "number") then return forget() end
  local old, dt = me.at, was and (now - was) / 1000 or 0
  was = now
  -- (a pause, or a hitch: nothing is known of what was beside)
  if dt > 0.4 then old, waiting, R.target = nil, {}, nil end
  me.at = pos
  me.right = {x = r.x - pos.x, y = r.y - pos.y, z = r.z - pos.z}
  if me.two then
    -- (a bike leans: its own right points at the road in a turn, and the ray would end there. Level, it meets cars)
    local flat = math.sqrt(me.right.x ^ 2 + me.right.y ^ 2)
    if flat < 0.3 then return forget() end  -- (it lies on its side)
    me.right = {x = me.right.x / flat, y = me.right.y / flat, z = 0}
  end
  me.front = {x = f.x - pos.x, y = f.y - pos.y, z = f.z - pos.z}
  dt = math.min(dt, 0.1)
  R.t = (R.t or 0) + dt
  for _, e in ipairs(R.events) do e.left = e.left - dt end
  while #R.events > 0 and R.events[#R.events].left <= 0 do R.events[#R.events] = nil end
  if R.done then
    R.done.left = R.done.left - dt
    if R.done.left <= 0 then R.done = nil end
  end
  if not old then me.fast = speed return end
  local moved = (pos.x - old.x) * me.front.x + (pos.y - old.y) * me.front.y
  if (pos.x - old.x) ^ 2 + (pos.y - old.y) ^ 2 > (5 + speed * 0.4) ^ 2 then  -- (put somewhere else)
    waiting, R.target, me.fast = {}, nil, speed
    return
  end

  local left, right
  if speed >= MIN_SPEED and moved > 0 then
    if not me.half then
      -- (only now: a door still open as he gets in is in the box, and a caracara4x4 was 3.4 m wide with one, not 2.5)
      me.half, me.nose = sizeOf(car)
      if me.two then me.half = math.max(me.half, RIDER) end
    end
    left, right = look(speed, -1), look(speed, 1)
    seek(speed)
  else
    R.target = nil
  end

  -- a crash: the car lost more speed than brakes take, or touched a car that is right beside it. The game's word for
  -- a touch alone is no crash: a kerb is one too
  me.fast = math.max(speed, (me.fast or speed) - BRAKING * dt)
  local knock = speed < me.fast - KNOCK
  if knock or (left and left < TOUCH) or (right and right < TOUCH) then
    if try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", car) == true then
      if R.score > 0 then over("CRASH") end
      waiting, me.fast = {}, speed
      return
    end
  end
  settle(speed)
  traffics(now, car, speed)
  for id, till in pairs(R.recent) do if R.t > till then R.recent[id] = nil end end
  if R.left > 0 then
    -- (under the speed that counts the combo runs out three times as fast)
    R.left = R.left - dt * (speed < MIN_SPEED and 3 or 1)
    if R.left <= 0 then comboOver() keep() end
  end
end

function M.frame(now)
  if not (cfg.mod_on and cfg.cutup) or C.rival or C.staging or not can() then return M.stop() end
  if C.paused or C.faded then return end
  if C.aside then forget() return end
  local ped, car, driving = C.seat()
  local kind = driving and C.vehicle(car, ped).kind
  if kind ~= "car" and kind ~= "motorbike" and kind ~= "quad" then
    if me.car then over() forget() me = {} end
    return
  end
  live = true
  if me.car ~= car then
    if me.car then over() end
    forget()
    me = {car = car}
    me.two = C.isBike(kind)
  end
  drive(now, car)
  if not (C.shy or C.menuOpen) then draw() end
end
M.unload = M.stop

-- ---- the menu ------------------------------------------------------------------------------------------------------

function M.sum()
  if not cfg.cutup then return "Off" end
  return records().score > 0 and "Best " .. thousands(best.score) or "On"
end
M.pages = {cutup = {title = "Cut up", up = "cars", sum = M.sum, draw = function()
  if not can() then
    return row.button("Needs a newer ViceHook", "Cut up works from ViceHook 0.32 on")
  end
  row.switch("cutup", "Cut up", "Weave through traffic: close passes score")
  if not cfg.cutup then return end
  if traffic.can() and not traffic.failed then
    row.slider("cutup_traffic", "Traffic", "More cars on the road ahead. 100: the game's own")
  else
    row.label("Traffic", nil, "the game's own")
  end
  row.switch("cutup_mark", "Mark the next car", "Corners round the car you are about to pass")
  local b = records()
  row.label("Best run", nil, thousands(b.score))
  row.label("Most passes in a row", nil, tostring(b.combo))
  row.label("Closest pass", nil, b.close and string.format("%.2f m", b.close) or "none yet")
  if row.sure("cutup", "Reset records", "Best run, passes in a row, closest pass",
     "All three records will be lost") then
    best = {score = 0, combo = 0}
    R.news, kept = false, false
    keep()
  end
end}}

function M.inside() return R, me, waiting, traffic.inside() end  -- (for the tests)

return M
