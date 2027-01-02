-- The cameras on bikes and in boats: a row of their own each, on the same button as the cars' (gears.lua, HAND.cams).
-- claus, Dec 30: "I also want to rework the boat camera and a switchable like the others from own to ours then first
-- then maybe bow. And I also want a the drift cam on bikes and own and 1st".
local H = dofile("tests/support/carsim.lua")
local OLD = '{"version":2,"build":"1.6.0","hooked":true,"native":true,"inside":true,"back":true,"chase":true,' ..
  '"rule":true,"looks":true,"brief":true,"glides":true}'
local NEW = (OLD:gsub("}$", ',"bow":true}'))
local BOX = "ENTITY::VI_GET_ENTITY_BOUNDING_BOX"

local function last(name)
  for i = #fake.emitted, 1, -1 do
    local e = fake.emitted[i]
    if e.name == "viceunleashed:" .. name and (name ~= "chase" or e.json:find('"dist"', 1, true) or
       e.json:find('"on":0', 1, true)) then
      local v = {}
      for k, n in e.json:gmatch('"(%w+)":(%-?[%d%.]+e?[%+%-]?%d*)') do v[k] = tonumber(n) end
      return v
    end
  end
  return {}
end
-- BOX: {width, length, metres from its middle to its back, lowest, highest}
local function drive(opts, changes, box)
  fake.reset()
  local c = {drift_cam = true}
  for k, v in pairs(changes or {}) do c[k] = v end
  opts.config, opts.pluginJson = H.with(c), opts.pluginJson or NEW
  local w = H.sim(opts)
  if box then
    fake.natives[BOX] = function(_, a, b)
      a:set_f32(0, -box[1] / 2) a:set_f32(4, -box[3]) a:set_f32(8, box[4])
      b:set_f32(0, box[1] / 2) b:set_f32(4, box[2] - box[3]) b:set_f32(8, box[5])
    end
  end
  fake.enter(w.car)
  w.step(90, 1)
  return w
end
local function next_(w)
  fake.pad_state.rb = true
  w.step(3, 1)
  fake.pad_state.rs = true
  w.step(3, 1)
  fake.pad_state.rb, fake.pad_state.rs = false, false
  w.step(5, 1)
end
local function view(w, key) return tonumber(w.store():match('"' .. key .. '":(%d)')) end
local BLADE, DINGHY = {4.2, 17, 8.5, -1, 2.6}, {1.9, 4.6, 2.3, -0.4, 0.8}

test("a bike: the game's own as it comes, then the drift camera, first person, and round again", function()
  local w = drive({bike = true})
  ok(not w.camOn(), "the car's drift camera isn't the bike's")
  next_(w)
  eq(view(w, "bike_view"), 2, "kept") ok(w.camOn(), "the drift camera is on")
  local m = last("chase")
  eq(m.dist, 4.2, "nearer than a car's") eq(m.heave, 0, "nothing of a boat's")
  next_(w)
  eq(view(w, "bike_view"), 3, "kept") ok(not w.camOn(), "the drift camera is off")
  eq(last("neck")["in"], 1, "first person is asked for") eq(last("neck").view, 0, "from the rider's eyes")
  next_(w)
  eq(view(w, "bike_view"), 1, "the game's own again") eq(last("neck")["in"], 0, "first person given back")
  eq(w.store():find('"drift_cam"', 1, true), nil, "the car's camera wasn't touched")
end)

-- claus, Dec 31, after a ride on a dirt bike in first person: "the in-bike camera needs to be way smoother. It is super
-- aggressive and moves left to right a lot. Make it so it is very smooth for the bike and not twitchy", and: "take a
-- look into first-person bike racing, into other first-person racing games such as MotoGP, and take inspiration".
test("first person on a bike is the rider's view: no look into slides, little of the head, the plugin told to build it", function()
  drive({bike = true}, {bike_view = 3})
  local m = last("neck")
  eq(m["in"], 1, "first person") eq(m.view, 0, "from the rider's eyes")
  eq(m.slide, 0, "no look into a slide") eq(m.track, 0, "nor into a bend") eq(m.steer, 0, "nor after the wheels")
  eq(m.inertia, 1, "the head goes by inertia") eq(m.velocity, nil, "nor the car's look") eq(m.horizon, nil)
  eq(m.lean, 0.5, "half the car's lean") eq(m.tilt, 0.5, "tilt") eq(m.push, 0.5, "braking") eq(m.bumps, 0.5, "bumps")
  eq(m.qswing, 0, "the head's heading is the rider's view's") eq(m.qhold, 0)
  eq(m.qrest, 0.6) eq(m.qneck, 0.12, "a neck that gives slowly") eq(m.qspring, 0.14)
  eq(m.qbrake, 0.025, "the body's numbers as they were on a bike") eq(m.qbob, 0.015)
  eq(m.qlean, nil, "what a bike has no number of its own for isn't said: the plugin's")
  eq(m.rider, 1, "the rider's view") eq(m.rlevel, 0.3, "the horizon takes three tenths of the lean") eq(m.rpitch, 0.3, "and of a wheelie")
  eq(m.rcalm, 0.2, "softly") eq(m.rsoft, 0.16, "a nose that wiggles is smoothed over") eq(m.rfirm, 0.035)
  eq(m.rdrift, 0.5, "half way to where the bike is going when its tail steps out")
  eq(m.rstill, 0.25, "the head's place smoothed on the bike") eq(m.rhang, 0.3, "three tenths of its swing kept")
  eq(m.rreach, 0.3, "never far from the rider's eyes")
  eq(m.nose, nil, "the words of the build before aren't said any more") eq(m.calm, nil) eq(m.still, nil) eq(m.reach, nil)
  eq(m.look, 1, "he doesn't aim")
end)

test("a car's in-car view is as it was: nothing of the bike's is said", function()
  drive({}, {cam_inside = true, drift_cam = false})
  local m = last("neck")
  eq(m["in"], 1, "the in-car view") eq(m.slide, 0.6, "it looks into a slide") eq(m.lean, 1, "the whole lean")
  eq(m.rider, nil, "no rider's view") eq(m.rlevel, nil) eq(m.rcalm, nil) eq(m.rstill, nil) eq(m.rreach, nil)
  eq(m.qswing, nil, "the plugin's own numbers")
end)

test("a boat's first person is the car's too", function()
  drive({name = "dinghy"}, {boat_view = 3})
  local m = last("neck")
  eq(m["in"], 1, "first person") eq(m.slide, 0.6, "it looks into a slide") eq(m.rider, nil, "nothing of the bike's")
end)

test("the bike's numbers can be set in config.lua, and the car's own go on for what a bike has none of", function()
  drive({bike = true}, {bike_view = 3, bike_neck_tune = '{swing = 0.05, body = 0.25, slide = 0.5, level = 0.5, ' ..
    'calm = 0.3, reach = "far", lean = 0.01, bogus = 2, rider = 0.5, hang = 0}',
    neck_tune = '{lean = 0.02, bob = 0.01, swing = 0.2}'})
  local m = last("neck")
  eq(m.qswing, 0.05, "the bike's own swing, not the car's") eq(m.lean, 0.25, "a quarter of the body") eq(m.slide, 0.3, "half the slide look")
  eq(m.rlevel, 0.5) eq(m.rcalm, 0.3) eq(m.rstill, 0.25, "not named: as built") eq(m.rreach, 0.3, "not a number: as built")
  eq(m.rider, 0.5, "half of the rider's view") eq(m.rhang, 0, "a 0 is said too") eq(m.rpitch, 0.3)
  eq(m.qlean, 0.01, "a head's number named for the bike") eq(m.qbob, 0.01, "one named for the car only: the car's")
  eq(m.qbogus, nil, "none of its: not said")
end)

test("the car's own numbers change nothing on the bike: it is calm all the same", function()
  drive({bike = true}, {bike_view = 3, neck_inertia = 0, neck_velocity = 2, neck_horizon = 1})
  local m = last("neck")
  eq(m.inertia, 1, "by inertia") eq(m.slide, 0) eq(m.track, 0) eq(m.steer, 0)
end)

test("a boat: the game's own, the boat camera, first person, the bow, and round again", function()
  local w = drive({name = "blade500"}, nil, BLADE)
  ok(not w.camOn(), "the game's own as it comes")
  next_(w)
  ok(w.camOn() and view(w, "boat_view") == 2, "the boat camera")
  local m = last("chase")
  eq(m.dist, 13.5, "5 m behind the stern") ok(math.abs(m.height - 3.8) < 0.01, "over its top: " .. m.height)
  ok(m.heave > 2, "with the waves left out")
  ok(m.gx == 0 and m.gy == 0, "and no hills on the water")
  next_(w)
  eq(last("neck")["in"], 1, "first person") eq(last("neck").view, 0, "from the driver's eyes")
  next_(w)
  eq(view(w, "boat_view"), 4, "the bow") eq(last("neck").view, 3, "the plugin's number for it")
  ok(math.abs(last("neck").bow - 7.9) < 0.01, "just short of the boat's tip: " .. last("neck").bow)
  next_(w)
  eq(view(w, "boat_view"), 1, "and round")
end)

test("a small boat: the same view, nearer", function()
  drive({name = "dinghy"}, {boat_view = 2}, DINGHY)
  local m = last("chase")
  ok(math.abs(m.dist - 7.3) < 0.01 and math.abs(m.height - 2) < 0.01, m.dist .. ", " .. m.height)
  drive({name = "dinghy"}, {boat_view = 2})  -- (a game that doesn't say its size)
  ok(last("chase").dist == 8, "no size: a usual one's")
end)

test("the ViceUnleashed.asi of before has no bow: the button goes past it, and nothing wrong is shown", function()
  local w = drive({name = "blade500", pluginJson = OLD}, {boat_view = 3}, BLADE)
  eq(last("neck")["in"], 1, "first person works")
  next_(w)
  eq(view(w, "boat_view"), 1, "on to the game's own")
  drive({name = "blade500", pluginJson = OLD}, {boat_view = 4}, BLADE)
  ok(last("neck")["in"] ~= 1, "the bow picked in the menu: the game's own until the restart")
end)

test("aiming on a bike or in a boat: the game's own camera, and ours back after", function()
  for _, o in ipairs({{bike = true}, {name = "blade500"}}) do
    local w = drive(o, {bike_view = 2, boat_view = 2, manual_bikes = false})
    ok(w.camOn(), "on")
    fake.natives["PLAYER::IS_PLAYER_FREE_AIMING"] = function() return true end
    fake.natives["WEAPON::_GET_PED_CURRENT_HELD_WEAPON"] = function() return 0x1234 end
    fake.natives["WEAPON::_IS_PED_CURRENT_WEAPON_HOLSTERED"] = function() return false end
    w.step(20, 1)
    ok(w.camOn(), "a weapon only held changes nothing")
    fake.pad_state.rb = true
    w.step(12, 1)
    ok(not w.camOn(), "aimed: the game's own")
    fake.pad_state.rb = false
    w.step(12, 1)
    ok(w.camOn(), "and back")
  end
end)

test("config.lua's old drift_cam_bikes is the drift camera on bikes", function()
  fake.reset()
  local text = H.with({}):gsub("\n%s*bike_view = [^\n]+", "\n  drift_cam_bikes = true,")
  local w = H.sim({config = text, pluginJson = NEW, bike = true})
  fake.enter(w.car)
  w.step(90, 1)
  ok(w.camOn(), "on") ok(not w.logged("unknown setting"), "and no complaint")
end)
