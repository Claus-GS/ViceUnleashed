-- The back bumper and the road, for a car with its front up (the same file in ViceDrag and ViceUnleashed).
--
-- The pushes that hold a drag wheelie take the nose to any angle asked for, and took the tail into the road with it.
-- So the car's own tail is measured while it stands on both pedals: rays at its back, at every height, find the
-- shape the game itself has for it. With the front up one ray a frame finds the road under the tail, and from the two
-- comes the angle at which the bumper touches: M.stop, which the nose is never taken past. It goes with the slope, the
-- load on the springs and the car. Hit hard or leant on, the bumper costs the car some of the game's own body health.

local C = require("core")
local SET = require("settings")
local cfg, try = SET.cfg, C.try
local TAG = C.TAG
local RAD = math.pi / 180

local M = {stop = nil, gap = nil, press = 0, touching = false}

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function vec(v)
  return type(v) == "table" and type(v.x) == "number" and type(v.y) == "number" and type(v.z) == "number" and
    v.x == v.x and v.y == v.y and v.z == v.z
end

local LOOK = {FROM = 0.06, STEP = 0.04,  -- heights over the road looked at (metres), from the lowest up
  N = 34, MORE = 8,                              -- so many at most, and so many over the first that finds the tail
  SIDE = {0, 0.4}, EACH = 4,                     -- metres from the car's middle line; rays a frame
  HANG = 0.95, UNDER = 0.30,                     -- a usual car: its tail behind the back axle, the bumper over the road
  BEHIND = 0.35}                                 -- less than this behind the axle is no bumper
local STOP = {EASE = 0.06, SLOW = 1.0, TOUCH = 0.02, FIRM = 0.7, PAST = 3 * RAD, LEAST = 6 * RAD, PRESS = 3 * RAD}
-- Damage, of a whole body's 1000: a knock for every m/s the bumper comes down at over KNOCK, and so much a second of
-- scraping. Never under LEFT: a scraped bumper alone wrecks no car.
local HURT = {KNOCK = 0.25, EACH = 80, MOST = 80, SCRAPE = 40, EVERY_MS = 250, LEFT = 300}

local S = {}
local box
function M.reset()
  M.finish()
  S = {said = S.said or 0, hitSaid = S.hitSaid}
  M.stop, M.gap, M.press, M.touching = nil, nil, 0, false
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
local function sizes(car, o)
  box = box or {vh.buffer(16), vh.buffer(16)}
  if not C.call("ENTITY::VI_GET_ENTITY_BOUNDING_BOX", car, box[1], box[2]) then return false end
  local tail, long = -box[1]:f32(4), box[2]:f32(4) - box[1]:f32(4)
  if not (long > 1.5 and long < 60 and tail > long * 0.2 and tail < long * 0.8) then return false end
  S.tail, S.axle, S.how = tail, nil, "its wheels"
  for _, name in ipairs({"wheel_lr", "wheel_rr"}) do
    local i = try("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", car, vh.joaat(name))
    local p = type(i) == "number" and i >= 0 and try("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", car, i)
    if vec(p) then
      local d = {x = p.x - o.pos.x, y = p.y - o.pos.y, z = p.z - o.pos.z}
      local y, z = dot(d, o.F), dot(d, o.U)
      if y < -0.3 and y > -tail and math.abs(z) < 2 then S.axle = {y = y, z = z} break end
    end
  end
  if not S.axle then S.axle, S.how = {y = -math.max(tail - LOOK.HANG, 0.3), z = nil}, "a usual car's axle" end
  return true
end

-- The angle the car would have to turn up by about its back axle for the first of its points to touch the road G
local function room(o, g)
  local n = g.n
  local f, u = dot(o.F, n), dot(o.U, n)
  local a = S.axle
  local over = (o.pos.x - g.at.x) * n.x + (o.pos.y - g.at.y) * n.y + (o.pos.z - g.at.z) * n.z - cfg.drag_bumper_height
  local base = over + a.y * f + a.z * u  -- (the axle over the road)
  local least, gap, arm
  for _, p in ipairs(S.points) do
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
    if t and (not least or t < least) then least, gap, arm = t, d, -y end
  end
  return least, gap, arm
end

-- While it stands on both pedals: a few rays a frame, once for a car. O: where it is and its axes.
function M.measure(car, o, name)
  if S.done or not (cfg.drag_bumper and o) then return end
  if not S.axle then
    if not sizes(car, o) then S.done = true return end
    S.n, S.most, S.found = 0, LOOK.N * #LOOK.SIDE, {}
    S.ground = road(car, world(o, -S.tail + 0.1, 0))
    if S.ground then
      local g = S.ground
      local u = dot(o.U, g.n)
      local foot = world(o, -S.tail, 0)
      -- (the road's height in the car's axes at its tail)
      S.low = -((foot.x - g.at.x) * g.n.x + (foot.y - g.at.y) * g.n.y + (foot.z - g.at.z) * g.n.z) / math.max(u, 0.5)
    end
    if not S.ground or S.low < -3 or S.low > 0.3 then S.axle, S.done = nil, true return end
    if not S.axle.z then S.axle.z = S.low + 0.34 end
    return
  end
  for _ = 1, LOOK.EACH do
    if S.n >= S.most then break end
    local x, h = LOOK.SIDE[S.n % #LOOK.SIDE + 1], LOOK.FROM + LOOK.STEP * (S.n // #LOOK.SIDE)
    S.n = S.n + 1
    local z = S.low + h
    local hit = ray(world(o, -S.tail - 0.4, z, x), world(o, S.axle.y - LOOK.BEHIND, z, x), false)
    if hit and hit.entity == car then
      if #S.found == 0 then S.most = math.min(S.most, S.n + LOOK.MORE * #LOOK.SIDE) end
      local d = {x = hit.pos.x - o.pos.x, y = hit.pos.y - o.pos.y, z = hit.pos.z - o.pos.z}
      -- (its edge is somewhere between this height and the one under it)
      S.found[#S.found + 1] = {y = dot(d, o.F), z = dot(d, o.U) - LOOK.STEP / 2}
    end
  end
  S.o, S.name = o, name
  if S.n >= S.most then M.settle(o, name) end
end

-- The points found, or for a car no ray found those of a usual one; and the angle they touch at, standing
function M.settle(o, name)
  if S.done then return end
  S.done = true
  local real = #S.found > 0
  S.points = real and S.found or {{y = -S.tail + 0.05, z = S.low + LOOK.UNDER}}
  local t, _, arm = room(o, S.ground)
  if not t then S.points = nil return end
  S.rest = math.asin(clamp(o.F.z, -1, 1)) + t
  if S.said < 20 then
    S.said = S.said + 1
    vh.log(string.format("%s: bumper: %s touches the road at %.1f degrees standing (%s, %.2f m behind the axle, " ..
      "from %s)", TAG, name or "this car", S.rest / RAD,
      real and #S.found .. " points of its shape" or "no ray found it: as a usual car of its length", arm, S.how))
  end
end

-- Each frame of a run, before the nose is pushed. PITCH: how far up the nose is (radians), TURN: how fast it goes up
-- (rad/s).
function M.look(now, dt, car, o, pitch, turn)
  local press = M.press
  M.press = 0
  if not S.done and S.o and #S.found > 0 then M.settle(S.o, S.name) end  -- (off before every height was looked at)
  if not (S.points and cfg.drag_bumper and o) then M.stop, M.gap, M.touching = nil, nil, false return end
  local g = road(car, world(o, -S.tail + 0.1, 0))
  if g then S.seen, S.seenAt = g, now end
  local raw, gap, arm
  if S.seen and now - S.seenAt < 200 then
    local t
    t, gap, arm = room(o, S.seen)
    raw = t and pitch + t
  else
    raw = S.rest  -- (no road found there for a while: the angle it touches at on the level)
  end
  M.gap = gap
  if not raw then M.stop, M.touching = nil, false return end
  M.stop = M.stop and M.stop + (raw - M.stop) * math.min(1, dt / STOP.EASE) or raw
  S.slow = (S.slow or S.rest) + (raw - (S.slow or S.rest)) * math.min(1, dt / STOP.SLOW)
  -- (how fast the bumper came down a moment ago: by the time it is there it has been slowed for the road)
  S.down = math.max((S.down or 0) * math.max(0, 1 - dt / 0.15), turn * (arm or 1))
  local was = M.touching
  M.touching = gap ~= nil and gap < STOP.TOUCH and (press > 0 or gap < 0)
  if not M.touching then return end
  local n = S.run or {n = 0, t = 0, hit = 0, lost = 0, owed = 0}
  S.run = n
  if not was and now - (n.at or -1e9) > 300 then
    n.n, n.hit = n.n + 1, math.max(n.hit, S.down)
    n.owed = n.owed + clamp((S.down - HURT.KNOCK) * HURT.EACH, 0, HURT.MOST)
    n.knock = S.down
  end
  n.at, n.t, n.owed = now, n.t + dt, n.owed + HURT.SCRAPE * press * dt
  n.least = math.min(n.least or gap, gap)
  n.felt = n.felt or try("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", car) == true
  if cfg.drag_damage and n.owed >= 1 and now - (n.paidAt or -1e9) >= HURT.EVERY_MS then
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

-- The push U (m/s at each end, nose up), eased off or turned round so that the bumper comes to rest on the road and
-- doesn't go through. GAIN: the turning (rad/s) a push of 1 m/s gives.
function M.ease(u, gain, pitch, turn, dt)
  if not M.stop or dt <= 0 then return u end
  local most = math.max(M.stop - pitch, -4 * RAD) / (2 * dt)  -- rad/s: half the way left in one frame
  local over = turn + u * gain - most
  return over > 0 and u - over / gain * STOP.FIRM or u
end

-- The dial's middle angle MID for this car: lower than asked for where the dial's far end (SPAN(mid) further up) would
-- be well past the bumper. So the green can be held clear of the road and the last of the red scrapes.
function M.middle(mid, span)
  if not (S.points and cfg.drag_bumper) then return mid end
  local top = (S.slow or S.rest) + STOP.PAST
  while mid > STOP.LEAST and mid + span(mid) > top do mid = mid - 0.1 * RAD end
  return mid
end

-- The run is over: what the bumper went through, in the log
function M.finish()
  local n = S.run
  S.run, S.slow, S.seen, S.down = nil, nil, nil, nil
  M.stop, M.gap, M.press, M.touching = nil, nil, 0, false
  if not n or (S.hitSaid or 0) >= 20 then return end
  S.hitSaid = (S.hitSaid or 0) + 1
  vh.log(string.format("%s: bumper: on the road %d times, %.1f s in all, at most %.1f m/s, %.0f cm into it, the " ..
    "game %s a touch%s", TAG, n.n, n.t, n.hit, math.max(0, -(n.least or 0)) * 100, n.felt and "felt" or "didn't feel",
    n.from and string.format(", body %.0f to %.0f", n.from, n.to) or ", no damage"))
end

return M
