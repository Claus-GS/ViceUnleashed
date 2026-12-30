-- How a motorboat with trim rides: the numbers only, no word to the game. motorboat.lua measures the boat, asks this
-- file what to add and does the pushing.
--
--   local ride = hull.new(length)        metres, bow to stern
--   local a = ride:step(dt, now)         dt in seconds; now: what the boat does (below)
--   a.ahead, a.up                        m/s2 along the nose and upwards
--   a.pitch, a.roll                      rad/s2: the bow up, the right side down
--
-- NOW: speed (m/s ahead), acc (m/s2 ahead), pitch and roll (degrees: bow up, right side down), wet, throttle and brake
-- (0 to 1), steer (-1 to 1, right is more), trim (0: all the way in, 1: all the way out), power, bounce (1: as made).
--
-- The game's own engine, water and waves stay as they are and all this comes on top of them. How hard a boat's hull
-- holds its angle in the game's water isn't known, so the pushes that turn it feel their way: each goes on from the
-- last one, changed by what was missing, and none goes over its limit. The angle they go by is the mean over a second
-- or so, which leaves the waves to the game.
--
-- What a real one does, and here too:
--   pulling away   the bow comes up and the hull ploughs until it climbs over its own bow wave and planes
--   trim in        bow down: quickest onto the plane, but wet and slow once there
--   trim out       bow up: less hull in the water and more speed, up to a point (BEST)
--   too far out    the bow begins to bounce (porpoising), more the faster it goes, and the propeller comes too near
--                  the surface, sucks air and slips (ventilation). Trim in, or ease off, and both stop
--   turning        it leans into the turn and loses some speed; hard over with the trim far out the propeller slips
local M = {BEST = 0.55}

local RAD = math.pi / 180
local PLANE_ON, PLANE_OFF = 8.5, 6.5   -- m/s, for a boat of 7 m
local PUSH = 2.4                       -- m/s2 on the plane with the throttle down
local PITCH_MOST, ROLL_MOST, BOUNCE_MOST = 2.0, 2.5, 6.0  -- rad/s2
local HOLD = 5                         -- rad/s2 for each radian of the bow's angle: a soft hull
local LOOSE = 3                         -- degrees
local MEAN = 0.8                       -- seconds the angles are taken over

local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function ramp(x, a, b) return clamp((x - a) / (b - a), 0, 1) end
local function follow(x, to, up, down, dt) return x + clamp(to - x, -(down or up) * dt, up * dt) end

local Ride = {}
Ride.__index = Ride

function M.new(length)
  local long = clamp(length or 7, 3, 20)
  local r = setmetatable({
    k = clamp(math.sqrt(long / 7), 0.8, 1.4),    -- a longer hull planes later
    size = clamp(7 / long, 0.4, 1.1),            -- and moves less
  }, Ride)
  r:rest()
  return r
end

function Ride:rest()
  self.planing, self.lift, self.power, self.slip, self.bounce = false, 0, 0, 0, 0
  self.phase, self.drive, self.swing = 0, 0, 0
  self.f, self.rollF, self.mean, self.roll, self.was = 0, 0, nil, nil, nil
end

-- From where on the trim is too much at this speed: the bow bounces past it
function M.limit(speed) return 0.9 - 0.25 * ramp(speed, 12, 30) end

local OUT = {ahead = 0, up = 0, pitch = 0, roll = 0}
local function none() OUT.ahead, OUT.up, OUT.pitch, OUT.roll = 0, 0, 0, 0 return OUT end

function Ride:step(dt, n)
  local v, trim = n.speed, n.trim
  local throttle = n.brake > 0.1 and 0 or n.throttle
  self.power = follow(self.power, throttle, 3, 5, dt)
  local th = self.power
  -- on the plane or not: two speeds, so that it doesn't flicker between them
  local on = self.k * (1 + 0.35 * math.max(0, trim - 0.4))
  self.planing = v >= (self.planing and PLANE_OFF * self.k or PLANE_ON * on)
  self.lift = follow(self.lift, self.planing and 1 or 0, 0.9, 1.2, dt)
  local lift = self.lift

  -- the propeller: out of the water, or near its surface with the trim far out. Its grip comes back slower than it goes
  local air = n.wet and math.max(ramp(trim, 0.85, 1) * ramp(v, 10, 20),
    ramp(trim, 0.55, 0.85) * ramp(math.abs(n.steer), 0.6, 1) * lift) * ramp(throttle, 0.3, 0.6) or 1
  self.slip = follow(self.slip, air, 4, 1.2, dt)

  if not self.mean then self.mean, self.roll = n.pitch, n.roll end
  local rate = self.was and (n.pitch - self.was) / dt or 0   -- degrees a second
  self.was = n.pitch
  local share = math.min(1, dt / MEAN)
  self.mean = self.mean + (n.pitch - self.mean) * share
  self.roll = self.roll + (n.roll - self.roll) * share
  if not n.wet then
    -- (off a wave: it flies as the game has it, and what was found on the water is kept for coming down)
    self.bounce = follow(self.bounce, 0, 1, 1, dt)
    return none()
  end

  -- ---- along the nose
  local wrong = (trim - M.BEST) / M.BEST
  local good = 1 - 0.55 * wrong * wrong
  local ahead = PUSH * n.power * th * (0.3 * (1 - lift) + lift * good) * (1 - self.slip)
  ahead = ahead - 0.9 * th * (1 - lift) * ramp(v, 2, 5)                    -- its own bow wave to climb
  ahead = ahead - lift * ramp(v, 6, 18) * (0.7 * wrong * wrong + 0.9 * math.abs(n.steer) * (1 - 0.4 * trim))
  ahead = ahead - lift * self.bounce * 1.2 - 3 * self.slip * th * ramp(v, 6, 12)

  -- ---- the bow's angle
  local moving = math.max(ramp(v, 0.5, 2), th)
  local want = self.size * ((1 - lift) * th * ramp(v, 0.5, 5) * (4 + 3 * trim) + lift * (0.5 + 5 * trim) +
    clamp(n.acc / 3, -1.2, 1) * 1.2)
  if moving < 0.05 or v < -0.5 then
    self.f = follow(self.f, 0, 2, 2, dt)
  else
    self.f = clamp(self.f + 2 * RAD * (want - self.mean) * dt, -PITCH_MOST, PITCH_MOST)
  end
  -- (a good guess at once, HOLD, and what it is out by found from there)
  local first = HOLD * RAD * want * moving
  local pitch = clamp(self.f + first, -PITCH_MOST, PITCH_MOST)
  -- (never far past it, whatever the water does: from LOOSE degrees on it is held back. And a hull with weight in it:
  -- small quick nods are damped, but for the bounce)
  local past = (n.pitch + self.mean) / 2 - want
  past = past > LOOSE and past - LOOSE or past < -LOOSE and past + LOOSE or 0
  pitch = pitch - (clamp(8 * RAD * past, -1.5, 1.5) + clamp(1.2 * RAD * rate, -1, 1)) * (1 - self.bounce) * moving

  -- ---- porpoising: a swing of the bow, driven until it is as big as it is to be
  local most = M.limit(v)
  local over = ramp(trim, most, most + 0.2) * lift * ramp(v, 11, 16) * ramp(throttle, 0.1, 0.4)
  self.bounce = follow(self.bounce, over, 0.6, 1.5, dt)
  local up = 0
  self.swing = math.max(math.abs(n.pitch - self.mean), self.swing * (1 - math.min(1, dt / 0.8)))
  if self.bounce > 0.02 and n.bounce > 0 then
    self.phase = (self.phase + dt * 2 * math.pi * (0.9 + 0.3 * ramp(v, 12, 30))) % (2 * math.pi)
    local goal = 5 * self.size * self.bounce * n.bounce
    local miss = goal - self.swing
    self.drive = clamp(self.drive + 6 * RAD * miss * (miss < 0 and 4 or 1) * dt, 0, BOUNCE_MOST)
    pitch = pitch + self.drive * math.sin(self.phase)
    up = 1.5 * self.bounce * math.min(n.bounce, 1.5) * math.cos(self.phase)
  else
    self.drive, self.phase = 0, 0
  end

  -- ---- into the turn: only ever more lean than the game gives, never less
  local lean = 10 * self.size * n.steer * lift * ramp(v, 6, 18)
  local side = n.steer > 0 and 1 or -1
  if math.abs(lean) < 0.5 then
    self.rollF = follow(self.rollF, 0, 4, 4, dt)
  else
    self.rollF = clamp(self.rollF + 10 * RAD * (lean - self.roll) * dt, side > 0 and 0 or -ROLL_MOST,
      side > 0 and ROLL_MOST or 0)
  end

  OUT.ahead, OUT.up, OUT.pitch, OUT.roll = ahead, up, pitch, self.rollF
  return OUT
end

-- In a word, for the gauge and the log: what the boat does now
function Ride:says()
  if self.slip > 0.4 and self.power > 0.2 then return "slip" end
  if self.bounce > 0.25 then return "bounce" end
  return self.planing and "plane" or "plough"
end

return M
