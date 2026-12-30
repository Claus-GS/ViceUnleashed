-- cam_fit: the drift camera's distance and height go with the size of the vehicle driven (HAND.fit in mod/gears.lua).
-- claus, Dec 30: "automatically adjust to the height and distance of the car that I'm using, so I don't have to
-- manually change if I'm in a truck or a car". What is set is for a usual car, which keeps exactly those numbers.
local H = dofile("tests/support/carsim.lua")
local CHASE = '{"version":2,"build":"1.6.0","hooked":true,"native":true,"inside":true,"back":true,"chase":true,' ..
  '"rule":true,"looks":true,"brief":true,"glides":true}'
local BOX, HEIGHT = "ENTITY::VI_GET_ENTITY_BOUNDING_BOX", "ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"

-- the last whole word to the plugin
local function last()
  for i = #fake.emitted, 1, -1 do
    local e = fake.emitted[i]
    if e.name == "viceunleashed:chase" and e.json:find('"dist"', 1, true) then
      local v = {}
      for k, n in e.json:gmatch('"(%w+)":(%-?[%d%.]+e?[%+%-]?%d*)') do v[k] = tonumber(n) end
      return v
    end
  end
end
-- BOX: {width, length, metres from its middle to its back, lowest, highest}; RIDE: its middle over the road
local function drive(box, ride, changes)
  fake.reset()
  local c = {drift_cam = true, cam_distance = 5, cam_height = 1.9}
  for k, v in pairs(changes or {}) do c[k] = v end
  local w = H.sim({config = H.with(c), pluginJson = CHASE, chased = false})
  local asked = 0
  fake.natives[HEIGHT] = function() return ride or 0.45 end
  if box then
    fake.natives[BOX] = function(_, a, b)
      asked = asked + 1
      a:set_f32(0, -box[1] / 2) a:set_f32(4, -box[3]) a:set_f32(8, box[4])
      b:set_f32(0, box[1] / 2) b:set_f32(4, box[2] - box[3]) b:set_f32(8, box[5])
    end
  end
  fake.enter(w.car)
  w.step(70, 0)
  for i = 1, 90 do
    if i % 30 == 1 then fake.event("viceunleashed:chased", H.PLACED) end
    w.step(1, 1)
  end
  local m = last()
  return {dist = m.dist, up = m.height + (ride or 0.45), aim = m.aim + (ride or 0.45), w = w, asked = asked}
end
local function near(a, b, what) ok(math.abs(a - b) < 0.02, string.format("%s: got %.3f, want %.3f", what, a, b)) end
local SEDAN, SPORT = {1.95, 4.7, 2.35, -0.45, 1.0}, {2.0, 4.4, 2.15, -0.3, 0.9}
local PICKUP, BOXTRUCK, KART = {2.3, 6.0, 3.0, -0.8, 0.85}, {2.5, 8.5, 4.5, -0.8, 2.5}, {1.2, 2.4, 1.2, -0.3, 0.7}

test("a usual car, low or not, has exactly the distance and the height set", function()
  for _, c in ipairs({{SEDAN, 0.45}, {SPORT, 0.3}}) do
    local v = drive(c[1], c[2])
    eq(v.dist, 5, "distance") near(v.up, 1.9 + 0.45, "over the road") near(v.aim, 0.7 + 0.45, "the point looked at")
    ok(v.w.logged("the camera is as set"), "and the log says so")
  end
end)

test("bigger vehicles: further back and higher, the more so the bigger, and over the roof as on a car", function()
  local car, pickup, truck = drive(SEDAN), drive(PICKUP, 1.35), drive(BOXTRUCK, 0.8)
  ok(pickup.dist > car.dist + 0.8 and pickup.dist < car.dist + 2.5, "a pickup: " .. pickup.dist)
  ok(truck.dist > pickup.dist + 1 and truck.dist < 12, "a box truck: " .. truck.dist)
  ok(pickup.up > 2.2 * 1.3 and truck.up > 3.3 * 1.3, string.format("over the roofs: %.2f, %.2f", pickup.up, truck.up))
  ok(truck.dist - 4.5 > car.dist - 2.35, "the room behind its bumper is more, not less")
  -- the view's tilt stays about that of a car's
  local function tilt(v) return math.deg(math.atan(v.up - v.aim, v.dist)) end
  ok(math.abs(tilt(truck) - tilt(car)) < 5, string.format("tilt: %.1f and %.1f", tilt(truck), tilt(car)))
end)

test("a tiny one: a little nearer and lower, never into it", function()
  local v = drive(KART, 0.3)
  ok(v.dist < 5 and v.dist > 3, "nearer: " .. v.dist) ok(v.up < 2.35 and v.up > 1.8, "lower: " .. v.up)
  local close = drive(KART, 0.3, {cam_distance = 2.5})
  ok(close.dist >= 1.5, "at the least distance: " .. close.dist)
end)

test("the sliders still count on a truck", function()
  ok(drive(BOXTRUCK, 0.8, {cam_distance = 7}).dist > drive(BOXTRUCK, 0.8).dist + 2, "distance")
  ok(drive(BOXTRUCK, 0.8, {cam_height = 2.4}).up > drive(BOXTRUCK, 0.8).up + 0.5, "height")
end)

test("cam_fit off, no answer, or an answer that makes no sense: the camera as set", function()
  for what, v in pairs({off = drive(BOXTRUCK, 0.8, {cam_fit = false}), silent = drive(nil, 0.8),
      zero = drive({0, 0, 0, 0, 0}, 0.8), odd = drive({2.5, 8.5, -900, 20, 30}, 0.8),
      nan = drive({0 / 0, 8.5, 4, -1, 2}, 0.8)}) do
    eq(v.dist, 5, what .. ": distance") near(v.up, 2.35, what .. ": height")
  end
end)

test("the size is asked twice for a car, as he sits down and as he drives off, not while driving", function()
  eq(drive(BOXTRUCK, 0.8).asked, 2, "asked")
end)

test("a door open as he gets in is no width: the camera glides to the car's own size as he drives off", function()
  local box = {3.4, 6.5, 3.2, -0.8, 1.4}
  fake.reset()
  local w = H.sim({config = H.with({drift_cam = true, cam_distance = 5}), pluginJson = CHASE, chased = false})
  fake.natives[HEIGHT] = function() return 1.35 end
  fake.natives[BOX] = function(_, a, b)
    a:set_f32(0, -box[1] / 2) a:set_f32(4, -box[3]) a:set_f32(8, box[4])
    b:set_f32(0, box[1] / 2) b:set_f32(4, box[2] - box[3]) b:set_f32(8, box[5])
  end
  fake.enter(w.car)
  w.step(70, 0)
  local open = last().dist
  box[1] = 2.5
  local glides = false
  for i = 1, 90 do
    if i % 30 == 1 then fake.event("viceunleashed:chased", H.PLACED) end
    w.step(1, 1)
    if last().dist < open - 0.3 and last().glide > 1 then glides = true end
  end
  near(last().dist, drive({2.5, 6.5, 3.2, -0.8, 1.4}, 1.35).dist, "as with the doors shut")
  ok(glides, "in a glide, not a jump")
end)

test("a truck's middle over 1.5 m up is measured too", function()
  local v = drive({3, 8, 4, -1.8, 2}, 1.8)
  ok(v.w.logged("sits 1.80 m up"), "measured") ok(v.up > 5, "and the height is over the road: " .. v.up)
end)
