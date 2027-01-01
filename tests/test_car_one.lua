-- The drift camera: the game's own third-person camera, placed by ViceUnleashed.asi on every frame the game draws. The
-- plugin works the view out there with this mod's rule, from where the car is on that frame, and swings the player's
-- looks (behind, to a side, the view behind while backing up) round the car there too. This side says the rule's
-- numbers and the look on each of its frames, and its own swing (worked out as ever) for the plugin's to begin from.
-- There are no script cameras, and no other chase camera: where the plugin can't place the view, the game's own
-- camera shows and the log says why. (The rule, the looks' swing and the placing are the plugin's:
-- plugin/chasefx.h, plugin/test/hook_test.cpp.)
local H = dofile("tests/support/carsim.lua")
local CHASE = '{"version":2,"build":"1.6.0","hooked":true,"native":true,"inside":true,"back":true,"chase":true,' ..
  '"rule":true,"looks":true}'
-- the plugin of the first one camera (Dec 23), and the one of 1.5.0
local FIRST = '{"version":2,"build":"1.5.0","hooked":true,"native":true,"inside":true,"back":true,"chase":true}'
local OLD = '{"version":2,"build":"1.5.0","hooked":true,"native":true,"inside":true,"back":true}'
local PLACED, NONE = H.PLACED, '{"ok":true,"frames":0,"calls":60,"first":false,"lens":true,"far":0}'
local CANT = "the drift camera can't be placed"

-- the "viceunleashed:chase" events since the test began
local function said()
  local t = {}
  for _, e in ipairs(fake.emitted) do
    if e.name == "viceunleashed:chase" then
      local v = {}
      for k, n in e.json:gmatch('"(%w+)":(%-?[%d%.]+e?[%+%-]?%d*)') do v[k] = tonumber(n) end
      t[#t + 1] = v
    end
  end
  return t
end
local function last() local t = said() return t[#t] end
local function wrapDeg(a) return (a + 180) % 360 - 180 end

-- (the plugin's answers are each test's own here: drive's ANSWER)
local function start(changes, hello, store)
  local c = {drift_cam = true}
  for k, v in pairs(changes or {}) do c[k] = v end
  local w = H.sim({config = H.with(c), pluginJson = hello or CHASE, chased = false, store = store})
  fake.enter(w.car)
  return w
end
-- driving for N frames, the plugin answering ANSWER twice a second (nil: it says nothing)
local function drive(w, n, answer, throttle, brake)
  for i = 1, n do
    if answer and i % 30 == 1 then fake.event("viceunleashed:chased", answer) end
    w.step(1, throttle or 1, brake)
  end
end
-- one frame more: is the view asked of the plugin on it (and no script camera)?
local function plugins(w)
  local n = #said()
  w.step(1, 1)
  local t = said()
  return #t == n + 1 and t[#t].on == 1 and #w.st.cams == 0
end
-- a slide: the nose 45 degrees left of where the car goes, which has turned 20 degrees with it
local function slide(w)
  w.st.steady = true
  w.st.travel = {x = math.cos(math.rad(110)), y = math.sin(math.rad(110))}
  w.st.fwd = {x = math.cos(math.rad(155)), y = math.sin(math.rad(155))}
end

test("the drift camera: no script camera at all, the view said to the plugin on every frame", function()
  local w = start()
  drive(w, 120, PLACED)
  eq(#w.st.cams, 0, "no script camera is made")
  eq(w.st.rendering, nil, "the game's own camera shows")
  local t = said()
  ok(#t >= 110, "said on every frame of driving: " .. #t)
  local a = t[#t]
  eq(a.on, 1, "on")
  ok(math.abs(wrapDeg(math.deg(a.yaw) - 90)) < 0.5, "straight: the view looks along the nose (90): " .. math.deg(a.yaw))
  ok(math.abs(a.rate) < 0.01, "and doesn't turn")
  eq(a.dist, 5.5, "the menu's distance") eq(a.fov, 62, "its field of view")
  ok(math.abs(a.height - 1.6) < 1e-9, "its height")
  -- the plugin is asked to work the view out itself, and is given the rule's numbers and where this side's swing is
  eq(a.rule, 1, "the rule is the plugin's to work out") eq(a.look, 0, "no look held")
  eq(a.swing, 0.9, "cam_swing") eq(a.lag, 5, "cam_lag") eq(a.ease, 8, "the aim's ease")
  ok(math.abs(a.dead - math.rad(8)) < 1e-9 and a.din == 0.8 and a.still == 0.7,
    "the dead point, its catch-up, the rest")
  ok(math.abs(a.quiet - math.rad(2.5)) < 1e-9 and math.abs(a.turn - math.rad(8)) < 1e-9 and
     math.abs(a.dslide - math.rad(6)) < 1e-9 and math.abs(a.straight - math.rad(1)) < 1e-9 and
     math.abs(a.doff - math.rad(1)) < 1e-9 and math.abs(a.far - math.rad(120)) < 1e-9,
    "and the rest of the hold's numbers")
  local tv = math.sqrt(a.tvx * a.tvx + a.tvy * a.tvy)
  ok(math.abs(tv - w.st.speed) < 0.5 and a.tvy > 0 and math.abs(a.tvx) < 0.1,
    "the car's travel as this side has it: " .. a.tvx .. ", " .. a.tvy)
  eq(a.anew, 1, "this side's swing begun once")
  ok(math.abs(a.aim - 0.7) < 1e-9, "looking at the car's middle, 0.7 m up")
  ok(w.logged("the game's own camera, placed by ViceUnleashed.asi"), "the log says which camera it is, once")
  local n = #said()
  fake.enter(nil)
  w.step(5)
  t = said()
  eq(t[#t].on, 0, "out of the car: off")
  w.step(30)
  eq(#said(), #t, "and nothing more is said")
  ok(#t - n <= 2, "(once)")
end)

test("a slide swings the view, between where the car goes and the nose", function()
  local w = start()
  drive(w, 120, PLACED)
  slide(w)
  drive(w, 60 * 3, PLACED)
  local view = math.deg(last().yaw)
  ok(view > 111 and view < 132, "between the travel (110) and the nose (155), nearer the travel: " .. view)
  eq(#w.st.cams, 0, "with no script camera")
end)

test("the swing goes on from frame to frame: no jump in the view, and its turning speed is said with it", function()
  local w = start()
  drive(w, 120, PLACED)
  slide(w)
  local n = #said()
  drive(w, 90, PLACED)
  local t = said()
  local worst, off = 0, 0
  for i = n + 2, #t do
    local step = wrapDeg(math.deg(t[i].yaw - t[i - 1].yaw))
    worst = math.max(worst, math.abs(step))
    -- the turning speed said is the step that follows it
    off = math.max(off, math.abs(step - math.deg(t[i].rate) * H.DT))
  end
  ok(worst < 1.5, "no frame turns the view more than a degree and a half: " .. worst)
  ok(worst > 0.1, "(and it does turn)")
  ok(off < 0.05, "the turning speed said matches the turn: " .. off)
end)

-- The view behind takes as long as Smooth switching says (1.75 times its seconds, half a second at the least), the way
-- back a little less, and takes hold bit by bit.
local function behindPace(out, what, smooth)
  local s = math.max(1.75 * (smooth or 0.45), 0.5)
  if not out then s = math.max(0.85 * s, 0.5) end
  ok(math.abs(last().looks - s) < 1e-6, string.format("%s: %s s, want %.3f", what, last().looks, s))
  eq(last().soft, 1, what .. ": softly")
end

-- His word (Dec 23, 3:35 AM): "make sure there is no more camera switches ... the reverse camera is still a switch. I
-- think the left and right aren't. So, but if they are, make sure they aren't switches, and it is using the new frame
-- by frame method". The looks were cuts: an angle the plugin added at once. Now the plugin swings the view round the
-- car on every frame drawn, in about the seconds this side says ("looks").
test("R3 and the right stick: the look goes to the plugin with the seconds its swing takes; no camera is cut to",
function()
  local w = start()
  drive(w, 120, PLACED)
  local ahead = last().yaw
  eq(last().looks, 0.3, "the swing's time is said with every word")
  fake.pad_state.rs = true  -- R3: the look behind
  drive(w, 5, PLACED)
  ok(math.abs(math.abs(last().look) - math.pi) < 1e-6, "a look behind: " .. tostring(last().look))
  -- (his word, Dec 24: held with R3 it was "an actual camera switch", come by itself in reverse it was none. Now it
  -- is one move, at one pace. And Jan 1: "the reverse camera is too aggressive of a switch. It needs to be smoother")
  behindPace(true, "swung round as when backing up")
  ok(math.abs(wrapDeg(math.deg(last().yaw - last().look - ahead))) < 0.5, "the yaw less the look is the swing itself")
  eq(last().anew, 1, "this side's swing isn't begun anew for a look: the plugin's rule goes on under it")
  fake.pad_state.rs = false
  drive(w, 5, PLACED)
  eq(last().look, 0, "let go: no look") behindPace(false, "swung back a little quicker")
  fake.pad_state.rx = 1
  drive(w, 3, PLACED)
  ok(math.abs(last().look + math.pi / 2) < 1e-6, "the stick to the right: a quarter turn to the right: " .. last().look)
  eq(last().looks, 0.3, "swung") eq(last().soft, 0, "as ever")
  fake.pad_state.rx = -1
  drive(w, 3, PLACED)
  ok(math.abs(last().look - math.pi / 2) < 1e-6, "to the left: a quarter turn to the left")
  fake.pad_state.rs = true
  drive(w, 3, PLACED)
  ok(math.abs(math.abs(last().look) - math.pi) < 1e-6, "R3 with the stick held: behind wins")
  behindPace(true, "from a side to behind: behind's pace")
  fake.pad_state.rs = false
  drive(w, 3, PLACED)
  ok(math.abs(last().look - math.pi / 2) < 1e-6, "R3 let go, the stick still held: the side again")
  behindPace(false, "from behind to a side: behind's pace too")
  fake.pad_state.rs, fake.pad_state.rx = false, 0
  drive(w, 3, PLACED)
  eq(last().look, 0, "all let go")
  eq(#w.st.cams, 0, "never a script camera") eq(w.starts(), 1, "and the camera never went off for a look")
end)

test("the look behind takes as long as Smooth switching says: never under half a second, nor over 1.6", function()
  for _, c in ipairs({{0, 0.5, 0.5}, {0.2, 0.5, 0.5}, {0.45, 0.7875, 0.669375}, {0.55, 0.9625, 0.818125},
    {1.5, 1.6, 1.36}}) do
    fake.reset()
    local w = start({cam_smooth = c[1]})
    drive(w, 60, PLACED)
    fake.pad_state.rs = true
    drive(w, 2, PLACED)
    ok(math.abs(last().looks - c[2]) < 1e-9, c[1] .. ": there in " .. last().looks)
    fake.pad_state.rs = false
    drive(w, 2, PLACED)
    ok(math.abs(last().looks - c[3]) < 1e-9, c[1] .. ": back in " .. last().looks)
  end
end)

test("the right stick's resting noise is no look, and a stick held near the line doesn't flicker", function()
  local w = start()
  drive(w, 120, PLACED)
  fake.pad_state.rx = 0.2
  drive(w, 10, PLACED)
  eq(last().look, 0, "a fifth of the way: nothing")
  fake.pad_state.rx = 0.7
  drive(w, 3, PLACED)
  ok(last().look ~= 0, "past 0.6: a look")
  fake.pad_state.rx = 0.45
  drive(w, 10, PLACED)
  ok(last().look ~= 0, "back to 0.45: still the look")
  fake.pad_state.rx = 0.3
  drive(w, 3, PLACED)
  eq(last().look, 0, "under 0.35: let go")
end)

-- 2:47 AM: "I assume the look backward reversing is also a switch in the camera. So can we fix that to accommodate and
-- just be included with the drift camera and make sure that it has that one function where it's only used where
-- it's needed."
test("backing up on purpose the view swings round to where the car goes, at its own pace, and back when it drives off",
function()
  local w = start()
  w.step(30, 0)
  local function back(speed, frames)  -- backwards with the brake (the reverse) held, as in the game
    for i = 1, frames do
      if i % 30 == 1 then fake.event("viceunleashed:chased", PLACED) end
      w.st.speed = speed
      w.step(1, 0, speed < 0 and 1 or 0)
    end
  end
  back(-4, 10)
  eq(last().look, 0, "not at once (a sixth of a second)")
  back(-4, 40)
  ok(math.abs(math.abs(last().look) - math.pi) < 1e-6, "backing up from a stop with the brake held: the view behind")
  behindPace(true, "swung round at the reversing view's own pace")
  eq(last().anew, 1, "the swing isn't begun anew") eq(w.starts(), 1, "and the camera never went off")
  fake.pad_state.rs = true
  w.step(3, 0, 1)
  eq(last().look, 0, "R3 held while backing up: the other way, ahead")
  behindPace(false, "at the same pace")
  fake.pad_state.rs = false
  w.step(3, 0, 1)
  ok(math.abs(math.abs(last().look) - math.pi) < 1e-6, "let go: behind again")
  behindPace(true, "and again")
  back(0, 30)
  ok(math.abs(math.abs(last().look) - math.pi) < 1e-6, "stopped: the view stays where it is")
  for _ = 1, 40 do w.st.speed = 5 w.step(1, 1) end
  eq(last().look, 0, "driving off forwards: back behind the car")
  behindPace(false, "at the reversing view's pace")
  eq(#w.st.cams, 0, "never a script camera")
end)

test("only where it's needed: not after a hit, not rolling back, not in a spin, not fast", function()
  local w = start()
  drive(w, 60 * 2, PLACED)  -- driving forwards
  for _ = 1, 90 do w.st.speed = -5 w.step(1, 0, 1) end  -- a hit sends it backwards, the brake held: not from a stop
  eq(last().look, 0, "knocked backwards by a hit: no turn round")
  fake.reset()
  local r = start()
  r.step(30, 0)
  for _ = 1, 90 do r.st.speed = -3 r.step(1, 0, 0) end  -- rolls back down a slope, nothing held
  eq(last().look, 0, "rolling back with nothing held: none")
  fake.reset()
  local s = start()
  drive(s, 60 * 2, PLACED)
  for i = 1, 40 do  -- the car spins round once in two thirds of a second at speed
    local a = math.rad(90 + i * 9)
    s.st.fwd = {x = math.cos(a), y = math.sin(a)}
    s.st.travel = {x = 0, y = 1}
    s.st.speed = 18
    s.step(1, 0, 1)
    eq(last().look, 0, "a spin through backwards: none")
  end
  fake.reset()
  local f = start()
  f.step(30, 0)
  for _ = 1, 90 do f.st.speed = -14 f.step(1, 0, 1) end  -- 50 km/h backwards (a J-turn's run-up)
  eq(last().look, 0, "backwards faster than 40 km/h: none")
end)

test("the reverse view is a switch on the drift camera's page, on as it comes, and kept", function()
  local w = start()
  w.step(30, 0)
  fake.press("F12")
  w.step(2, 0)
  ok(w.click("Drift camera settings >"), "the camera's page")
  w.step(2, 0)
  ok(w.label("Reverse view"), "its row")
  ok(w.click("Reverse view"), "unticked")
  ok(w.store():find('"cam_reverse":false', 1, true), "kept: " .. w.store())
  for _ = 1, 60 do w.st.speed = -4 w.step(1, 0, 1) end
  eq(last().look, 0, "off: backing up, the view stays behind the nose")
  fake.pad_state.rs = true
  w.step(3, 0, 1)
  ok(math.abs(math.abs(last().look) - math.pi) < 1e-6, "and R3 looks where the car goes, as ever")
  fake.pad_state.rs = false
  ok(w.click("Reverse view"), "ticked again")
  for _ = 1, 30 do w.st.speed = 0 w.step(1, 0, 1) end
  for _ = 1, 60 do w.st.speed = -4 w.step(1, 0, 1) end
  ok(math.abs(math.abs(last().look) - math.pi) < 1e-6, "on: the view behind again")
  fake.reset()
  local c = start({cam_reverse = false})
  c.step(30, 0)
  for _ = 1, 60 do c.st.speed = -4 c.step(1, 0, 1) end
  eq(last().look, 0, "cam_reverse = false in config.lua: none")
end)

test("the menu's distance, height and field of view go to the plugin", function()
  local w = start({cam_distance = 7, cam_height = 2.2, cam_fov = 75})
  drive(w, 60, PLACED)
  local a = last()
  eq(a.dist, 7, "distance") eq(a.height, 2.2, "height") eq(a.fov, 75, "field of view")
end)

test("the menu's swing and lag go to the plugin's rule", function()
  local w = start({cam_swing = 0.6, cam_lag = 8})
  drive(w, 60, PLACED)
  eq(last().swing, 0.6, "cam_swing") eq(last().lag, 8, "cam_lag")
end)

test("the camera keeps the same height above the road on a low car: the height said allows for how the car sits",
function()
  local function height(ride)
    fake.reset()
    local w = start()
    fake.natives["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function() return ride end
    w.step(70, 0)  -- standing: the ride height is measured
    drive(w, 60 * 2, PLACED)
    return last().height + ride, last().aim + ride, w.logged("sits 0.30 m up")
  end
  local low, lowAim, logged = height(0.29)
  local usual, usualAim = height(0.45)
  ok(math.abs(low - usual) < 0.03, string.format("above the road: %.2f on the low car, %.2f on the usual", low, usual))
  ok(math.abs(lowAim - usualAim) < 0.03, string.format("and the point it looks at: %.2f and %.2f", lowAim, usualAim))
  ok(math.abs(usual - (1.6 + 0.45)) < 0.01, "cam_height from the middle of a usual car: " .. usual)
  ok(logged, "the ride height is logged, to 5 cm")
end)

test("a car's ride height is remembered: next time the camera is in place from the first frame", function()
  local w = start()
  fake.natives["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function() return 0.29 end
  w.step(70, 0)
  local function kept() return tonumber((fake.files["store.json"] or ""):match('"banshee":([%d.]+)')) end
  eq(kept(), 0.30, "kept for the model")
  fake.reload()
  fake.natives["ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND"] = function() return 0.33 end  -- the odd few cm: no change
  local n = #said()
  drive(w, 60 * 3, PLACED)
  local first
  for i = n + 1, #said() do
    if said()[i].on == 1 then first = said()[i] break end
  end
  ok(first, "asked of the plugin again after the reload")
  ok(math.abs(first.height - (1.6 + 0.45 - 0.30)) < 0.001, "in place from its first frame: " .. tostring(first.height))
  w.step(80, 0)
  eq(kept(), 0.30, "the remembered height stays")
  ok(not w.logged("sits 0.35 m up"), "no new height")
end)

test("on a hill the road's rise goes to the plugin with the view; cam_follow_road = false says none", function()
  local rise = math.tan(math.rad(8))
  local function climb(follow)
    fake.reset()
    local w = start({cam_follow_road = follow})
    local y0, z0 = w.car.pos.y, w.car.pos.z or 0
    for i = 1, 60 * 5 do  -- north, up a slope of 8 degrees
      if i % 30 == 1 then fake.event("viceunleashed:chased", PLACED) end
      w.step(1, 1)
      w.car.pos.z = z0 + rise * (w.car.pos.y - y0)
    end
    return last(), w
  end
  local a, w = climb(true)
  ok(w.st.speed > 10, "driving: " .. w.kmh())
  ok(math.abs(a.gy - rise) < 0.02, string.format("the rise along the way driven: %.3f for %.3f", a.gy, rise))
  ok(math.abs(a.gx) < 0.02, "none across it: " .. a.gx)
  local b = climb(false)
  eq(b.gx, 0, "cam_follow_road = false: level") eq(b.gy, 0, "both ways")
end)

test("another camera of the game's showing as the drift camera would start: nothing is asked until it is gone",
function()
  local w = start()
  drive(w, 60 * 3, PLACED)
  fake.enter(nil)
  w.step(2)
  w.cutscene(true)
  fake.enter(w.car)
  local n = #said()
  drive(w, 60, PLACED)
  local asked = 0
  for i = n + 1, #said() do if said()[i].on == 1 then asked = asked + 1 end end
  eq(asked, 0, "not asked for while the other camera shows")
  ok(not w.camOn(), "the drift camera is not on")
  w.cutscene(false)
  drive(w, 60, PLACED)
  ok(w.camOn(), "on once the game's own camera is back")
  eq(#w.st.cams, 0, "no script camera")
end)

test("the car's drift camera is no boat's: that has a row of its own", function()
  local w = H.sim({config = H.with({drift_cam = true}), pluginJson = CHASE, chased = false, name = "seashark"})
  fake.enter(w.car)
  drive(w, 60, PLACED)
  ok(not w.camOn(), "none")
  for _, v in ipairs(said()) do eq(v.on, 0, "never asked of the plugin") end
  eq(#w.st.cams, 0, "and no script camera")
end)

test("it stands aside for the phone, and is straight back", function()
  local w = start()
  drive(w, 120, PLACED)
  fake.phone_open = true
  drive(w, 5, PLACED)
  eq(last().on, 0, "the phone out: off")
  local n = #said()
  drive(w, 60, PLACED)
  eq(#said(), n, "and nothing said while it is out")
  fake.phone_open = false
  drive(w, 5, PLACED)
  eq(last().on, 1, "put away: straight back")
  eq(last().anew, 2, "this side's swing begun anew: the plugin's begins there too")
  eq(#w.st.cams, 0, "with no script camera in between")
end)

-- 3:43 AM: "I just want race mode to get rid of the Drift Torque and then have the chase cam still on."
test("race mode keeps the drift camera", function()
  local w = start({race = true})
  drive(w, 120, PLACED)
  ok(#said() >= 110 and last().on == 1, "asked of the plugin on every frame, as in drift mode: " .. #said())
  eq(#w.st.cams, 0, "and no script camera")
  slide(w)
  drive(w, 60 * 3, PLACED)
  local view = math.deg(last().yaw)
  ok(view > 111 and view < 132, "and it swings into a slide as in drift mode: " .. view)
end)
test("the drift camera switched off: nothing asked", function()
  local w = start({drift_cam = false})
  drive(w, 120, PLACED)
  eq(#said(), 0, "nothing asked of the plugin")
  eq(#w.st.cams, 0, "and no script camera")
end)
test("the in-car view: the drift camera isn't asked for while it is there", function()
  local w = start({cam_inside = true})
  for k = 1, 120 do
    if k % 12 == 1 then fake.event("viceunleashed:view", '{"ok":true,"first":true}') end
    w.step(1, 1)
  end
  local t = said()
  ok(#t == 0 or t[#t].on == 0, "not asked for: " .. #t)
  eq(#w.st.cams, 0, "and no script camera")
end)

-- There is no other chase camera to fall back on (his word, Dec 23, 3:36 AM: "the other one ... just get rid of it
-- from the mod and store it"): where the plugin can't place the view, the game's own camera shows.
test("the plugin can't (another game build, another mod on that camera): the game's own camera, and the log says why",
function()
  local w = start()
  drive(w, 90, '{"ok":false,"why":"another mod already works the game\'s third-person camera"}')
  eq(w.count("no drift camera (another mod already works the game's third-person camera): the game's own camera " ..
    "shows"), 1, "told why, in the log, once")
  local t = said()
  eq(t[#t].on, 0, "the plugin was told off")
  local n = #t
  drive(w, 240)
  eq(#said(), n, "and isn't asked again")
  eq(#w.st.cams, 0, "no script camera") eq(w.st.rendering, nil, "the game's own camera shows")
  eq(w.count("no drift camera"), 1, "(said once)")
end)
test("the plugin doesn't answer: said after two seconds, tried on, and said again when the view is placed", function()
  local w = start()
  drive(w, 60 * 3)
  eq(w.count(CANT .. " (ViceUnleashed.asi doesn't answer): the game's own camera shows until it can"), 1,
    "no answer for two seconds: said, once")
  eq(#w.st.cams, 0, "no script camera")
  ok(plugins(w), "and it goes on asking")
  drive(w, 60 * 3)
  eq(w.count(CANT), 1, "(still said once)")
  drive(w, 90, PLACED)
  eq(w.count("the drift camera is placed again"), 1, "it answers after all: said")
  ok(plugins(w), "and the view is the plugin's")
end)
-- His first drive on the one camera (Dec 23, 1:38 AM): 9.6 s in the pause menu's Options, and on the first frame
-- back "ViceUnleashed.asi doesn't answer": the camera was given up for the rest of the drive. The mod isn't run in the
-- pause menu, on the map or with the game out of front, and the plugin, hearing nothing, says nothing.
for _, away in ipairs({450, 1600, 9600, 600000}) do  -- (ms; 9600 is his pause)
  test("back from the pause menu, the map or the game out of front, " .. away .. " ms: the camera stays the plugin's",
    function()
      local w = start()
      drive(w, 60 * 4, PLACED)
      ok(plugins(w), "the drift camera shows")
      fake.now = fake.now + away  -- (the mod isn't run, the clock goes on)
      ok(plugins(w), "the first frame back: still the plugin's")
      ok(not w.logged(CANT), "nothing wrong said")
      drive(w, 60 * 4, PLACED)  -- (it answers again, as it does once it hears)
      ok(plugins(w), "and it stays so")
      fake.now = fake.now + away  -- (and a second time)
      drive(w, 60 * 4, PLACED)
      ok(plugins(w) and not w.logged(CANT), "nor the second time")
    end)
end
test("a plugin that stays silent after the pause is still found out, two seconds on", function()
  local w = start()
  drive(w, 60 * 4, PLACED)
  fake.now = fake.now + 9600
  drive(w, 100)  -- (1.6 s back, nothing heard: still waited for)
  ok(plugins(w) and not w.logged("ViceUnleashed.asi doesn't answer"), "waited for anew, for two seconds")
  drive(w, 60)
  ok(w.logged("ViceUnleashed.asi doesn't answer"), "then said")
  eq(#w.st.cams, 0, "no script camera")
end)
test("a long frame is no pause: the plugin's answers still count as they came", function()
  local w = start()
  drive(w, 60 * 4, PLACED)
  for _ = 1, 20 do  -- (frames of a third of a second, as a loading stutter: under the gap, the answers go on)
    fake.now = fake.now + 300
    fake.event("viceunleashed:chased", PLACED)
    w.step(1, 1)
  end
  ok(plugins(w) and not w.logged(CANT), "nothing wrong said")
end)
test("the plugin answers but places no frame, with the game's own camera showing: said, and tried on", function()
  local w = start()
  drive(w, 60 * 5, NONE)
  eq(w.count(CANT .. " (the game's own camera wasn't reached"), 1, "no frame placed for two seconds: said, once")
  ok(plugins(w), "and it goes on asking")
  eq(#w.st.cams, 0, "no script camera")
  drive(w, 90, PLACED)
  eq(w.count("the drift camera is placed again"), 1, "placed after all: said")
end)
test("no frame placed because the game is in first person (the runner's own view): no fault", function()
  local w = start()
  drive(w, 60 * 6, '{"ok":true,"frames":0,"calls":60,"first":true,"lens":true,"far":0}')
  ok(not w.logged(CANT), "first person: left as it is")
  eq(#w.st.cams, 0, "no script camera")
end)
test("nor in a cutscene, where another camera of the game's shows", function()
  local w = start()
  drive(w, 120, PLACED)
  w.cutscene(true)
  drive(w, 60 * 6, NONE)
  ok(not w.logged(CANT), "a cutscene: left as it is")
  w.cutscene(false)
  drive(w, 60, PLACED)
  eq(last().on, 1, "and on afterwards")
  eq(#w.st.cams, 0, "no script camera")
end)

test("an older ViceUnleashed.asi in the game's memory: nothing asked of it, the game's own camera, the log says why",
function()
  for _, hello in ipairs({OLD, FIRST}) do
    fake.reset()
    local w = start(nil, hello)
    drive(w, 120)
    eq(#said(), 0, "nothing asked")
    eq(#w.st.cams, 0, "no script camera") eq(w.st.rendering, nil, "the game's own camera shows")
    eq(w.count("no drift camera (the ViceUnleashed.asi in the game's memory is an older one: start the game again)"), 1,
      "said once")
  end
end)
test("no ViceUnleashed.asi: the game's own camera, never a script camera", function()
  local w = H.sim({config = H.with({drift_cam = true}), plugin = false})
  fake.enter(w.car)
  w.step(60 * 4, 1)
  eq(#said(), 0, "nothing asked")
  eq(#w.st.cams, 0, "no script camera") eq(w.st.rendering, nil, "the game's own camera shows")
  w.step(60 * 30, 1)
  eq(w.count("no drift camera (ViceUnleashed.asi is missing): the game's own camera shows"), 1, "said once it is sure")
end)

-- the words between carry only what moves, for a plugin that says it keeps the rest
test("a plugin that keeps the settings: whole words twice a second, only what moves between them", function()
  local w = start(nil, (CHASE:gsub("}$", ',"brief":true}')))
  drive(w, 120, PLACED)
  local t = said()
  ok(#t >= 110, "still said on every frame of driving: " .. #t)
  eq(t[1].part, nil, "the camera comes on with a whole word") eq(t[1].dist, 5.5, "the settings in it")
  local wholes, between = 0, nil
  for _, v in ipairs(t) do
    if v.part == 1 then
      between = v
      eq(v.on, 1, "on") eq(v.dist, nil, "no settings between")
      ok(v.yaw and v.rate and v.look and v.anew and v.gx and v.gy and v.tvx and v.tvy, "all of what moves")
    else
      wholes = wholes + 1
      eq(v.rule, 1, "a whole word")
    end
  end
  ok(between and wholes >= 4 and wholes <= 6, "two whole words a second: " .. wholes)
  -- backing up from a stop the view swings at another pace, one of the settings: a whole word on that very frame
  fake.reset()
  w = start(nil, (CHASE:gsub("}$", ',"brief":true}')))
  w.step(35, 0)
  local looks, fresh = said()[1].looks, nil
  for _ = 1, 50 do w.st.speed = -4 w.step(1, 0, 1) end
  for _, v in ipairs(said()) do
    if v.look ~= 0 and not fresh then fresh = v end
  end
  ok(fresh, "the view behind")
  eq(fresh.part, nil, "whole") ok(fresh.looks and fresh.looks ~= looks, "with the new pace")
end)
test("a plugin that doesn't say it keeps the settings gets the whole word on every frame", function()
  local w = start()
  drive(w, 60, PLACED)
  for _, v in ipairs(said()) do eq(v.part, nil, "whole") eq(v.dist, 5.5, "its distance") end
end)

-- ---- the Developer page

-- ---- the developer's own tools (not in the release: tests/test_release.lua)

-- his word (Dec 23, 1:40 AM): the recorder on for his test of the new camera

-- his report (Dec 23, 2:49 AM): "with the frame by frame chase cam, I lose about 20 FPS. What is the reason for that?"
-- The plugin's own time is in the developer's log from then on, with the camera it was measured on.
