-- The back bumper and the road, for a car with its front up (the same file in ViceDrag and ViceUnleashed).
--
-- The pushes that hold a drag wheelie take the nose to any angle asked for, and took the tail into the road with it.
-- So the car's own tail is measured while it stands on both pedals: rays at its back, at every height, find the
-- shape the game itself has for it. With the front up one ray a frame finds the road under the tail, and from the two
-- comes the angle at which the bumper touches: M.stop, which the nose is never taken past. It goes with the slope, the
-- load on the springs and the car. Hit hard or leant on, the bumper costs the car some of the game's own body health.
--
-- Wheelie bars are a part put on the car: a thin rail with a small wheel, behind the bumper and close over the road.
-- Rays from behind go past one, so rays from side to side look for it too. They roll, so they cost no health.
--
-- A tail on the road is carried by it. Without that the back springs sink under the whole car's weight, and a car on
-- bars had its front wheels on the road for good: M.carry says how much of the weight the road takes.

local C = require("core")
local try = C.try
local TAG = C.TAG
local RAD = math.pi / 180

local M = {stop = nil, gap = nil, press = 0, touching = false, onBars = false}

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function vec(v)
  return type(v) == "table" and type(v.x) == "number" and type(v.y) == "number" and type(v.z) == "number" and
    v.x == v.x and v.y == v.y and v.z == v.z
end

local LOOK = {FROM = 0.06, STEP = 0.04,  -- heights over the road looked at (metres), from the lowest up
  N = 34, MORE = 8,                              -- so many at most, and so many over the first that finds the tail
  SIDE = {0, 0.4}, EACH = 10,                    -- metres from the car's middle line; rays a frame
  BARS = {FROM = 0.04, STEP = 0.04, N = 5, LONG = 0.06, PAST = 0.3, WIDE = 1.3, OUT = 0.05, FAR = 0.25},
  FINE = 0.005,                                  -- the lowest point's height is found to this (metres)
  HANG = 0.95, UNDER = 0.30,                     -- a usual car: its tail behind the back axle, the bumper over the road
  BEHIND = 0.35}                                 -- less than this behind the axle is no bumper
local STOP = {EASE = 0.06, SLOW = 1.0, TOUCH = 0.02, FIRM = 0.7, PAST = 3 * RAD, LEAST = 6 * RAD, PRESS = 3 * RAD,
  BARS = 2 * RAD, BACK = 0.6, USUAL = 14 * RAD, MOST = 30 * RAD}
-- Damage, of a whole body's 1000: a knock for every m/s the bumper comes down at over KNOCK, and so much a second of
-- scraping. Never under LEFT: a scraped bumper alone wrecks no car.
local HURT = {KNOCK = 0.25, EACH = 80, MOST = 80, SCRAPE = 40, EVERY_MS = 250, LEFT = 300}

-- The road under the tail: how far up it may take the back axle over where it stands (BAR: on wheelie bars), and the
-- push (m/s2, of gravity's 9.8: the back wheels keep enough to drive on)
local CARRY = {UP = 0, BAR = 0.08, KP = 60, KI = 150, KD = 9, MOST = 7, NEAR = 0.05, OUT = 0.15}

local S = {}
local box
function M.reset()
  M.finish()
  S = {said = S.said or 0, hitSaid = S.hitSaid}
  M.stop, M.gap, M.press, M.touching, M.onBars = nil, nil, 0, false, false
end

local function world(o, y, z, x)
  local p, F, U, R = o.pos, o.F, o.U, o.R
  x = x or 0
  return {x = p.x + F.x * y + U.x * z + R.x * x, y = p.y + F.y * y + U.y * z + R.y * x,
    z = p.z + F.z * y + U.z * z + R.z * x}
end

local function ray(from, to, ignore)
  if not vh.raycast or S.noRay then return nil end
  local good, hit, why = pcall(vh.raycast, from, to, {ignore = ignore})
  if not good then
    S.noRay = true
    vh.log(TAG .. ": bumper: no rays: " .. tostring(hit))
    return nil
  end
  return hit and vec(hit.pos) and hit or nil, why
end

-- the road under a place of the car: {at, n}, or nil
local function road(car, at)
  local hit = ray({x = at.x, y = at.y, z = at.z + 0.6}, {x = at.x, y = at.y, z = at.z - 1.5}, car)
  if not hit or hit.entity then return nil end
  local n = vec(hit.normal) and hit.normal or nil
  if not n or n.z < 0.7 then n = {x = 0, y = 0, z = 1} end
  return {at = hit.pos, n = n}
end

-- the car's tail from its box, and its back axle from its wheels (or from a usual car's), both in the car's own axes
local function sizes(m, car, o)
  box = box or {vh.buffer(16), vh.buffer(16)}
  if not C.call("ENTITY::VI_GET_ENTITY_BOUNDING_BOX", car, box[1], box[2]) then return false end
  local tail, long = -box[1]:f32(4), box[2]:f32(4) - box[1]:f32(4)
  if not (long > 1.5 and long < 60 and tail > long * 0.2 and tail < long * 0.8) then return false end
  m.tail, m.axle, m.how = tail, nil, "its wheels"
  for _, name in ipairs({"wheel_lr", "wheel_rr"}) do
    local i = try("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", car, vh.joaat(name))
    local p = type(i) == "number" and i >= 0 and try("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", car, i)
    if vec(p) then
      local d = {x = p.x - o.pos.x, y = p.y - o.pos.y, z = p.z - o.pos.z}
      local y, z = dot(d, o.F), dot(d, o.U)
      if y < -0.3 and y > -tail and math.abs(z) < 2 then m.axle = {y = y, z = z} break end
    end
  end
  if not m.axle then m.axle, m.how = {y = -math.max(tail - LOOK.HANG, 0.3), z = nil}, "a usual car's axle" end
  return true
end

-- The angle the car would have to turn up by about its back axle for the first of its POINTS to touch the road G: with
-- how far over the road that point is, how far behind the axle, whether it is a wheelie bar's, the axle's height and
-- the point
local function room(o, g, points, a)
  local n = g.n
  local f, u = dot(o.F, n), dot(o.U, n)
  local over = (o.pos.x - g.at.x) * n.x + (o.pos.y - g.at.y) * n.y + (o.pos.z - g.at.z) * n.z
  local base = over + a.y * f + a.z * u  -- (the axle over the road)
  local least, gap, arm, bar, first
  for _, p in ipairs(points) do
    local y, z = p.y - a.y, p.z - a.z
    local d = base + y * f + z * u
    -- base + y (f cos t + u sin t) + z (u cos t - f sin t) = 0, for the t nearest to none
    local A, B = y * f + z * u, y * u - z * f
    local R = math.sqrt(A * A + B * B)
    local t
    if R > math.abs(base) then
      local mid, half = math.atan(B, A), math.acos(clamp(-base / R, -1, 1))
      -- (of the two it is the one where the point is on its way down)
      for _, c in ipairs({mid - half, mid + half}) do
        c = (c + math.pi) % (2 * math.pi) - math.pi
        if B * math.cos(c) - A * math.sin(c) < 0 then t = c end
      end
    end
    if t and (not least or t < least) then least, gap, arm, bar, first = t, d, -y, p.bar, p end
  end
  return least, gap, arm, bar, base, first
end

-- He stands on both pedals once more: it is measured again (parts come and go in the shops)
function M.again() S.m = nil S.done = false end

-- While it stands on both pedals: some rays a frame, once each time. O: where it is and its axes.
function M.measure(car, o, name)
  if S.done or not o then return end
  local m = S.m
  if not m then
    m = {n = 0, most = LOOK.N * #LOOK.SIDE, found = {}, o = o, name = name}
    if not sizes(m, car, o) then S.done = true return end
    m.ground = road(car, world(o, -m.tail + 0.1, 0))
    if m.ground then
      local g = m.ground
      local u = dot(o.U, g.n)
      local foot = world(o, -m.tail, 0)
      -- (the road's height in the car's axes at its tail)
      m.low = -((foot.x - g.at.x) * g.n.x + (foot.y - g.at.y) * g.n.y + (foot.z - g.at.z) * g.n.z) / math.max(u, 0.5)
    end
    if not m.ground or m.low < -3 or m.low > 0.3 then S.done = true return end
    if not m.axle.z then m.axle.z = m.low + 0.34 end
    S.m = m
    return
  end
  for _ = 1, LOOK.EACH do
    if m.n < m.most then
      local i = m.n % #LOOK.SIDE + 1
      local x, h = LOOK.SIDE[i], LOOK.FROM + LOOK.STEP * (m.n // #LOOK.SIDE)
      m.n = m.n + 1
      local z = m.low + h
      local hit = ray(world(o, -m.tail - 0.4, z, x), world(o, m.axle.y - LOOK.BEHIND, z, x), false)
      if hit and hit.entity == car then
        if #m.found == 0 then m.most = math.min(m.most, m.n + LOOK.MORE * #LOOK.SIDE) end
        local d = {x = hit.pos.x - o.pos.x, y = hit.pos.y - o.pos.y, z = hit.pos.z - o.pos.z}
        -- (its edge is somewhere between this height and the one under it: M.fine finds where)
        local p = {y = dot(d, o.F), z = z - LOOK.STEP, x = x, lo = h - LOOK.STEP, hi = h, middle = i == 1, h = h}
        m.found[#m.found + 1] = p
        -- (the bumper's place is from the rays off the middle: a single bar is in the middle)
        if i > 1 then m.face = math.min(m.face or 0, p.y) end
      end
    elseif not (M.bars(car, o, m) or M.fine(car, o, m)) then
      M.settle(o, name)
      return
    end
  end
end

-- One ray across behind the bumper, for wheelie bars: from behind the car's box forward to the bumper, at each place
-- from the road up. False with nothing left to look at.
function M.bars(car, o, m)
  local B = LOOK.BARS
  if not m.face then return false end
  m.by, m.bh = m.by or -m.tail - B.PAST, m.bh or 0
  if m.by > m.face - B.OUT then return false end
  local z = m.low + B.FROM + B.STEP * m.bh
  local hit = ray(world(o, m.by, z, B.WIDE), world(o, m.by, z, -B.WIDE), false)
  local found = hit and hit.entity == car
  if found then
    m.bar = (m.bar or 0) + 1
    m.found[#m.found + 1] = {y = m.by - B.LONG / 2, z = z - B.STEP, at = m.by, bar = true,
      lo = z - m.low - B.STEP, hi = z - m.low}
  end
  m.bh = m.bh + 1
  if found or m.bh >= B.N then m.by, m.bh = m.by + B.LONG, 0 end
  return true
end

-- One ray to say closer how high the lowest point is, the one that touches first: halfway between the height that hit
-- it and the one that went by under it. Once that is known to LOOK.FINE, and the point still is the first, false.
function M.fine(car, o, m)
  if #m.found == 0 then return false end
  local _, _, _, _, _, p = room(o, m.ground, m.found, m.axle)
  if not p or p.hi - p.lo <= LOOK.FINE then return false end
  local h = (p.lo + p.hi) / 2
  local z = m.low + h
  local from, to
  if p.at then from, to = world(o, p.at, z, LOOK.BARS.WIDE), world(o, p.at, z, -LOOK.BARS.WIDE)
  else from, to = world(o, -m.tail - 0.4, z, p.x), world(o, math.min(p.y + 0.1, m.axle.y - LOOK.BEHIND), z, p.x) end
  local hit = ray(from, to, false)
  if hit and hit.entity == car then p.hi = h else p.lo = h end
  -- (the lower of the two until it is known: another point comes first only when it really does)
  p.z = m.low + p.lo
  return true
end

-- The points found, or for a car no ray found those of a usual one; and the angle they touch at, standing
function M.settle(o, name)
  local m = S.m
  if S.done or not m then return end
  S.done, S.m = true, nil
  local real = #m.found > 0
  local points = real and m.found or {{y = -m.tail + 0.05, z = m.low + LOOK.UNDER}}
  for _, p in ipairs(points) do
    -- (in the middle only, and well behind the bumper: a single bar, however high. The ruiner's is solid from 20 cm up:
    -- the little wheel under it is only a picture, and no ray finds it)
    local out = m.face and p.middle and m.face - p.y or 0
    if out > LOOK.BARS.FAR or out > LOOK.BARS.OUT and p.h < 0.25 then p.bar = true end
  end
  local t, gap, arm, bar, base = room(o, m.ground, points, m.axle)
  if not t then S.points = nil return end
  local was = S.rest
  S.points, S.axle, S.tail, S.stands = points, m.axle, m.tail, base
  S.level = math.asin(clamp(dot(o.F, m.ground.n), -1, 1))  -- (how it stands on the road)
  S.rest = math.asin(clamp(o.F.z, -1, 1)) + t
  if S.said < 20 and not (was and math.abs(was - S.rest) < 0.5 * RAD) then
    S.said = S.said + 1
    local seen = real and #points .. " points of its shape" or "no ray found it: as a usual car of its length"
    vh.log(string.format("%s: bumper: %s touches the road at %.1f degrees standing%s (%s, %.2f m behind the axle " ..
      "and %.0f cm over the road, from %s; its bumper %.2f, its box %.2f; %d places of bars)", TAG,
      name or "this car", S.rest / RAD, bar and ", on its wheelie bars" or "", seen, arm, gap * 100, m.how,
      m.axle.y - (m.face or m.axle.y), m.axle.y + m.tail, m.bar or 0))
  end
end

-- Each frame of a run, before the nose is pushed. PITCH: how far up the nose is (radians), TURN: how fast it goes up
-- (rad/s).
function M.look(now, dt, car, o, pitch, turn)
  local press = M.press
  M.press = 0
  -- (off before every place was looked at: what there is, but for a car measured before)
  if S.m and not S.points and #S.m.found > 0 then M.settle(S.m.o, S.m.name) end
  if not (S.points and o) then
    M.stop, M.gap, M.touching, M.onBars = nil, nil, false, false
    return
  end
  local g = road(car, world(o, -S.tail + 0.1, 0))
  if g then S.seen, S.seenAt = g, now end
  local raw, gap, arm, bar, base
  if S.seen and now - S.seenAt < 200 then
    local t
    t, gap, arm, bar, base = room(o, S.seen, S.points, S.axle)
    raw = t and pitch + t
    -- (a launch sinks the springs at once: that never pushes the nose down under where it stands)
    S.flat = pitch - math.asin(clamp(dot(o.F, S.seen.n), -1, 1)) + S.level
    if raw then raw = math.max(raw, S.flat) end
  else
    raw = S.rest  -- (no road found there for a while: the angle it touches at on the level)
  end
  M.gap, M.onBars = gap, bar == true
  S.arm, S.sunk, S.rise = arm, nil, 0
  if base then
    S.sunk = S.stands + (bar and CARRY.BAR or CARRY.UP) - base  -- (the axle lower than it may be taken up to)
    S.rise = S.baseWas and dt > 0 and clamp((base - S.baseWas) / dt, -2, 2) or 0
  end
  S.baseWas = base
  if not raw then M.stop, M.touching = nil, false return end
  M.stop = M.stop and M.stop + (raw - M.stop) * math.min(1, dt / STOP.EASE) or raw
  -- (what the dial is laid out by. On bars: the angle it touches at once the road has lifted the back up again. By the
  -- angle of the moment, its springs sunk, the dial asked for too little, and the front wheels hardly left the road)
  local most = raw + (bar and S.sunk and arm and arm > 0.3 and math.max(S.sunk, 0) / arm or 0)
  S.slow = (S.slow or S.rest) + (most - (S.slow or S.rest)) * math.min(1, dt / STOP.SLOW)
  -- (how fast the bumper came down a moment ago: by the time it is there it has been slowed for the road)
  S.down = math.max((S.down or 0) * math.max(0, 1 - dt / 0.15), turn * (arm or 1))
  local was = M.touching
  M.touching = gap ~= nil and gap < STOP.TOUCH and (press > 0 or gap < 0)
  if not M.touching then return end
  local n = S.run or {n = 0, t = 0, hit = 0, lost = 0, owed = 0}
  S.run = n
  if not was and now - (n.at or -1e9) > 300 then
    n.n, n.hit = n.n + 1, math.max(n.hit, S.down)
    if not M.onBars then n.owed = n.owed + clamp((S.down - HURT.KNOCK) * HURT.EACH, 0, HURT.MOST) end
    n.knock = S.down
  end
  n.at, n.t, n.owed = now, n.t + dt, n.owed + (M.onBars and 0 or HURT.SCRAPE * press * dt)
  n.bars = n.bars or M.onBars
  n.least = math.min(n.least or gap, gap)
  n.felt = n.felt or try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", car) == true
  if n.owed >= 1 and now - (n.paidAt or -1e9) >= HURT.EVERY_MS then
    local h = try("VEHICLE::GET_VEHICLE_BODY_HEALTH", car)
    n.paidAt = now
    if type(h) == "number" and h > HURT.LEFT then
      local to = math.max(HURT.LEFT, h - n.owed)
      n.from, n.to = n.from or h, to
      try("VEHICLE::SET_VEHICLE_BODY_HEALTH", car, to + 0.0)
    end
    n.owed = 0
  end
end

-- The front this far up (radians) is a wheelie: MOST, and on wheelie bars, which hold it low, less
function M.least(most) return M.onBars and M.touching and math.min(most, STOP.BARS) or most end

-- The bumper came down this hard (m/s) since it was last asked, or nil (for the pad's rumble)
function M.knocked()
  local k = S.run and S.run.knock
  if k then S.run.knock = nil end
  return k
end

-- The nose asked for GOAL (radians): that, or the angle the bumper touches at. What is asked for past it presses the
-- bumper on the road.
function M.limit(goal)
  local stop = M.stop
  if not stop or goal <= stop then return goal end
  M.press = clamp((goal - stop) / STOP.PRESS, 0.05, 1)
  return stop
end

-- What the road carries of the car with its tail on it: a push up (m/s this frame). Only as far as the angle asked for
-- (GOAL, radians) needs it, and never past the height the axle may have.
function M.carry(goal, dt)
  local was = S.held or 0
  S.held = was * math.max(0, 1 - dt / CARRY.OUT)
  if not (M.stop and M.gap and S.sunk) or M.gap > CARRY.NEAR then return 0 end
  local need = math.min(S.sunk, (goal - M.stop) * S.arm)
  S.held = clamp(was + CARRY.KI * need * dt, 0, CARRY.MOST)
  local a = clamp(CARRY.KP * need - CARRY.KD * S.rise + S.held, 0, CARRY.MOST)
  if S.run then S.run.carried = math.max(S.run.carried or 0, a) end
  return a * dt
end

-- The push U (m/s at each end, nose up), eased off or turned round so that the bumper comes to rest on the road and
-- doesn't go through. GAIN: the turning (rad/s) a push of 1 m/s gives.
function M.ease(u, gain, pitch, turn, dt)
  if not M.stop or dt <= 0 then return u end
  local most = math.max((M.stop - pitch) / (2 * dt), -STOP.BACK)  -- rad/s: half the way left in one frame
  local over = turn + u * gain - most
  if over <= 0 then return u end
  local eased = u - over / gain * STOP.FIRM
  -- (the front no higher than it stands: nothing is pushed down)
  return S.flat and pitch <= S.flat and math.max(eased, math.min(u, 0)) or eased
end

-- The dial's middle angle for this car: as high as it can be with the dial's far end (SPAN(mid) further up) a little
-- past the angle the bumper touches at. So the green can be held clear of the road and the last of the red scrapes.
-- Never over STOP.MOST, for a car that sits high. A car that can't be measured has STOP.USUAL.
function M.middle(span)
  if not S.points then return STOP.USUAL end
  local top, mid = (S.slow or S.rest) + STOP.PAST, STOP.MOST
  while mid > STOP.LEAST and mid + span(mid) > top do mid = mid - 0.1 * RAD end
  return mid
end

-- The run is over: what the bumper went through, in the log
function M.finish()
  local n = S.run
  S.run, S.slow, S.seen, S.down = nil, nil, nil, nil
  S.held, S.baseWas, S.flat = nil, nil, nil
  M.stop, M.gap, M.press, M.touching, M.onBars = nil, nil, 0, false, false
  if not n or (S.hitSaid or 0) >= 20 then return end
  S.hitSaid = (S.hitSaid or 0) + 1
  vh.log(string.format("%s: bumper: %s on the road %d times, %.1f s in all, at most %.1f m/s, " ..
    "%.0f cm into it, %.1f m/s2 carried, the game %s a touch%s", TAG, n.bars and "the wheelie bars" or "the bumper",
    n.n, n.t, n.hit, math.max(0, -(n.least or 0)) * 100, n.carried or 0, n.felt and "felt" or "didn't feel",
    n.from and string.format(", body %.0f to %.0f", n.from, n.to) or ", no damage"))
end

return M
