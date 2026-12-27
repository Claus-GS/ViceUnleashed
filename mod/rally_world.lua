-- Rally: the time of day a stage is run at, and the state of its road. The weather is rally.lua's own.
--
-- The clock is set when a stage is picked up, stands still while the stage is on, and is given back after.
--
-- The road is a choice of its own, whatever falls from the sky. Two things make it:
--   * its look: the game has no switch for a wet road, but a road stays wet for a while after rain. So for a wet road
--     under a sky without rain, the game's rain is on from the moment the stage is picked until the lights go green.
--   * its grip: the game has no switch for that either. A car turns and brakes with what its tyres hold, so part of
--     what they did in the last moment is pushed back against: across the way the car goes, and along it when it
--     slows down. With a push of K times what is left, the tyres' hold comes to 1 / (1 + K) of what it was. In the
--     air, standing or going straight on there is nothing to take, and nothing is pushed.
-- On a road "as it is", or a dry one, nothing is pushed and no rain is made.
local C = require("core")
local rally = require("rally_sums")

local M = {}
local N = vh.native

local function log(text) vh.log(C.TAG .. ": rally: " .. text) end
local told = {}
local function ask(name, ...)
  local ok, v = pcall(N, name, ...)
  if ok then return v end
  if not told[name] then
    told[name] = true
    log(name .. " failed: " .. tostring(v))
  end
end

-- ---- the clock ----------------------------------------------------------------------------------------------------

local CLOCK = {}  -- was: {h, m} before the stages; h, m: what is set; held: it stands still

local function reads(h, m)
  return ask("CLOCK::GET_CLOCK_HOURS") == h and ask("CLOCK::GET_CLOCK_MINUTES") == m
end

-- Gives whether the game's clock says so after it. (What the last argument means isn't known: the other way is tried
-- when the first does nothing.)
local function put(h, m)
  for _, last in ipairs({false, true}) do
    ask("CLOCK::SET_CLOCK_TIME", h, m, 0, last)
    if reads(h, m) then return true end
  end
  return false
end

-- The clock runs on (a stage is over, but its rally goes on).
function M.clockRun()
  if not CLOCK.held then return end
  CLOCK.held = false
  ask("CLOCK::PAUSE_CLOCK", false, false)
end

function M.clockBack()
  M.clockRun()
  local was = CLOCK.was
  CLOCK = {}
  if was then put(was.h, was.m) end
end

-- ID: one of rally.TIMES. "keep" gives back what an earlier stage had set.
function M.clockSet(id)
  local t = rally.TIME_BY_ID[id]
  if not t or not t.h then return M.clockBack() end
  if not CLOCK.was then
    local h, m = ask("CLOCK::GET_CLOCK_HOURS"), ask("CLOCK::GET_CLOCK_MINUTES")
    if math.type(h) ~= "integer" or math.type(m) ~= "integer" then
      return log("the game's clock can't be read, so the time of day is left as it is")
    end
    CLOCK.was = {h = h, m = m}
  end
  CLOCK.h, CLOCK.m = t.h, t.m
  local ok = put(t.h, t.m)
  CLOCK.held = true
  ask("CLOCK::PAUSE_CLOCK", true, false)
  log(("time of day: %s, %02d:%02d%s"):format(t.name, t.h, t.m, ok and "" or ", but the game's clock doesn't say so"))
end

-- Once a second in a stage: should the clock run on in spite of the pause, it is put back.
function M.clockTick()
  if not CLOCK.held or reads(CLOCK.h, CLOCK.m) then return end
  if not CLOCK.said then
    CLOCK.said = true
    log("the game's clock runs on although it is paused: it is put back each time")
  end
  put(CLOCK.h, CLOCK.m)
end

-- ---- the road's look ------------------------------------------------------------------------------------------------

local RAIN = {on = false}

function M.rainStop()
  if not RAIN.on then return end
  RAIN.on = false
  local level = ask("MISC::GET_RAIN_LEVEL")
  log(("the rain that wets the road stops (it was at %s)"):format(type(level) == "number" and
    ("%.2f"):format(level) or "?"))
  ask("MISC::SET_RAIN", -1.0)  -- (under 0: the weather's own again)
end

-- ROAD: one of rally.ROADS, or nil; WEATHER: the stage's own, one of rally.WEATHER, or nil
function M.rainStart(road, weather)
  M.rainStop()
  if not road or not road.rain then return end
  local rains
  if weather and weather.game then
    rains = weather.rain == true
  else
    local level = ask("MISC::GET_RAIN_LEVEL")
    rains = type(level) == "number" and level > 0.2
  end
  if rains then return end  -- (the sky does it)
  RAIN.on = true
  ask("MISC::SET_RAIN", road.rain)
end

-- ---- the road's grip ------------------------------------------------------------------------------------------------

local GRIP = {
  STEP = 15,              -- ms from one look at what the car does to the next, at least
  EVEN = 50,              -- ms over which what the tyres do is evened out
  MOST = 14, HIT = 40,    -- m/s2: more than any tyre holds; and a hit, not a tyre
  COAST = 1.5,            -- m/s2 of slowing down that is the engine and the air, not the brakes
  SLOW = 2, FULL = 6,     -- m/s from which it begins, and is whole
  BIKE = 0.6,             -- a bike leans on its grip: less of it is taken
}

-- For one run. Nil for a road that takes nothing.
function M.grip(road, kind)
  if not road or not road.grip or road.grip >= 1 then return nil end
  local k = 1 / road.grip - 1
  if kind == "motorbike" or kind == "bicycle" then k = k * GRIP.BIKE end
  return {k = k, t = 0, side = 0, brake = 0, side_most = 0, brake_most = 0}
end

function M.gripRest(g) if g then g.x, g.h, g.side, g.brake = nil, nil, 0, 0 end end

-- What the tyres did since it was last asked, evened out. (The game gives no velocity that can be relied on, so: its
-- speed, and the way from one place to the next for where the car goes. Over GRIP.STEP at least, as the places are
-- only good to half a millimetre.)
local function measure(g, dt, x, y, speed)
  local dx, dy, was, h0 = x - (g.x or x), y - (g.y or y), g.v, g.h
  g.x, g.y, g.v = x, y, speed
  if speed < GRIP.SLOW or dt > 100 or dx * dx + dy * dy < 1e-6 then g.h, g.side, g.brake = nil, 0, 0 return end
  local h = math.atan(dx, dy)  -- (from north, clockwise)
  g.h = h
  if not h0 then return end
  local turn = h - h0
  if turn > math.pi then turn = turn - 2 * math.pi elseif turn < -math.pi then turn = turn + 2 * math.pi end
  local side, slows = turn * speed * 1000 / dt, (was - speed) * 1000 / dt  -- (to the right; slowing down)
  if side * side + slows * slows > GRIP.HIT * GRIP.HIT then g.side, g.brake = 0, 0 return end
  local brake = slows - GRIP.COAST
  if brake < 0 then brake = 0 elseif brake > GRIP.MOST then brake = GRIP.MOST end
  if side > GRIP.MOST then side = GRIP.MOST elseif side < -GRIP.MOST then side = -GRIP.MOST end
  local f = dt / (GRIP.EVEN + dt)
  g.side, g.brake = g.side + (side - g.side) * f, g.brake + (brake - g.brake) * f
  if g.side > g.side_most then g.side_most = g.side elseif -g.side > g.side_most then g.side_most = -g.side end
  if g.brake > g.brake_most then g.brake_most = g.brake end
end

-- One frame of it. DT: milliseconds of the game's time since the last; X, Y, SPEED: the car's, in this frame.
function M.gripTick(g, car, dt, x, y, speed)
  if dt <= 0 then return end
  g.t = g.t + dt
  if g.t >= GRIP.STEP or not g.x then
    measure(g, g.t, x, y, speed)
    g.t = 0
  end
  if not g.h or speed < GRIP.SLOW or dt > 100 then return end
  local much = (speed - GRIP.SLOW) / (GRIP.FULL - GRIP.SLOW)
  if much > 1 then much = 1 end
  much = much * g.k * dt / 1000
  local out, on = -g.side * much, g.brake * much
  if out * out + on * on < 1e-6 then return end
  local ux, uy = math.sin(g.h), math.cos(g.h)
  -- (an impulse in the world's axes at the car's middle, scaled by its mass)
  local ok, err = pcall(N, "ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS", car, 1,
    {x = out * uy + on * ux, y = -out * ux + on * uy, z = 0.0}, false, false, true, false)
  if not ok then
    g.k = 0
    log("the road's grip can't be changed here: " .. tostring(err))
  end
end

return M
