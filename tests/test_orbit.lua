-- The right stick turns the drift camera all the way round, and a weapon may stay out with it up (HAND.ORBIT; the rule
-- itself is plugin/orbitfx.h and has tests of its own: plugin/test/orbit_test.cpp). claus, Jan 1: "when clutch is
-- disabled, we can use L1 to pick a gun and use the drift camera, but still have controls over our view and slowly aim".
local H = dofile("tests/support/carsim.lua")
local NEW = H.PLUGIN:gsub("}$", ',"orbit":true}')
local L1 = 1 << 9

local function start(config, plugin, out, bike, noPad)
  local w = H.sim({bike = bike, noPad = noPad, config = H.with(config), pluginJson = plugin or NEW})
  local gun = {held = out and 0x1234 or 0xAAAA, bare = 0xAAAA, shooting = false, aiming = false, sets = 0}
  fake.natives["WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH"] = function() return gun.bare end
  fake.natives["WEAPON::_GET_PED_CURRENT_HELD_WEAPON"] = function() return gun.held end
  fake.natives["PED::IS_PED_SHOOTING"] = function() return gun.shooting end
  fake.natives["PLAYER::GET_PLAYER_INDEX"] = function() return 0 end
  fake.natives["PLAYER::IS_PLAYER_FREE_AIMING"] = function() return gun.aiming end
  fake.natives["WEAPON::SET_CURRENT_PED_WEAPON"] = function(_, hash) gun.sets, gun.held = gun.sets + 1, hash end
  fake.enter(w.car)
  w.step(out and 10 or 60, 1)
  return w, gun
end
local function sent(w) return w.st.chase end

test("the stick goes to the plugin as it is pushed, both ways, and no quarter turn is asked for", function()
  local w = start({drift_cam = true})
  ok(w.camOn(), "the drift camera is on")
  eq(sent(w).orb, 1, "looking round")
  fake.pad_state.rx, fake.pad_state.ry = 0.4, -0.7
  w.step(3, 1)
  eq(sent(w).sx, 0.4) eq(sent(w).sy, -0.7)
  eq(sent(w).look, 0, "no look to a side")
  fake.pad_state.rx = 1
  w.step(3, 1)
  eq(sent(w).sx, 1) eq(sent(w).look, 0, "at the stick's end neither")
  eq(w.st.camOffs, 0, "the camera never went off")
end)

test("cam_look_invert turns up and down about", function()
  local w = start({drift_cam = true, cam_look_invert = true})
  fake.pad_state.ry = 0.5
  w.step(3, 1)
  eq(sent(w).sy, -0.5)
end)

test("R3 looks behind, and the stick does nothing meanwhile", function()
  local w = start({drift_cam = true})
  fake.pad_state.rx, fake.pad_state.rs = 1, true
  w.step(3, 1)
  ok(math.abs(math.abs(sent(w).look) - math.pi) < 1e-6, "behind")
  eq(sent(w).orb, 0, "the view isn't the stick's") eq(sent(w).sx, 0)
  fake.pad_state.rx, fake.pad_state.rs = 0, false
  w.step(3, 1)
  eq(sent(w).orb, 1)
  fake.pad_state.rx = 1
  w.step(20, 1)
  eq(sent(w).sx, 1, "let go of both, and pushed again: the stick is his again")
end)

-- claus, Jan 1, 2:41 PM: "once you're done holding R3, it should instantly come back and recenter smoothly." The thumb
-- that clicks R3 has the stick, and that isn't still as the click is let go of. Taken for a look of his own it held the
-- view behind him for a second or two, and for good standing still. And 3:33 PM, with the stick his again once it was at
-- rest: "it's angled on a side and it's not self-centered, but it seems to happen a lot less".
-- HOW: where the stick is, by the seconds since R3 was let go of; FOR: this long. Does the plugin hear of a push?
local function click(w, x, y, frames)
  fake.pad_state.rx, fake.pad_state.ry, fake.pad_state.rs = x, y, true
  w.step(frames or 30, 1)
  fake.pad_state.rs = false
end
local function pushes(w, how, secs)
  local t0, at = fake.now, nil
  while fake.now - t0 < secs * 1000 do
    fake.pad_state.rx, fake.pad_state.ry = how((fake.now - t0) / 1000)
    w.step(1, 1)
    eq(sent(w).look, 0, "the way back from the first frame on")
    eq(sent(w).orb, 1, "(looking round)")
    if sent(w).sx ~= 0 or sent(w).sy ~= 0 then at = at or (fake.now - t0) / 1000 end
  end
  return at
end

test("the stick isn't still as R3 is let go of: no look, and the view goes all the way back at once", function()
  local thumbs = {
    -- (his own, 3:31 PM: 0.06 to 0.14 over as he let go, and past 0.12 within a fifth of a second)
    {"a thumb that lies on it", 0.09, 0, function(t) return 0.1 + 0.06 * math.sin(9 * t), 0.03 end},
    {"one that slips off it", 0.08, 0.02, function(t) return t < 0.06 and 0.08 or t < 0.22 and 0.45 or 0, 0 end},
    {"one that flicks it to its end", 0.06, 0, function(t) return 0, t > 0.05 and t < 0.25 and -1 or 0 end},
    {"one that leaves it over, and it springs back", 0.9, -0.2, function(t) return 0.9 * math.max(0, 1 - 12 * t), 0 end},
    {"one that taps at it", 0, 0, function(t) return t < 0.6 and t % 0.16 < 0.09 and 0.7 or 0, 0 end},
    {"one that leans on it all the way", 0.3, 0.2, function() return 0.3, 0.2 end, 0.8},
  }
  for _, T in ipairs(thumbs) do
    fake.reset()
    local w = start({drift_cam = true})
    click(w, T[2], T[3])
    local at = pushes(w, T[4], T[5] or 2.5)
    if at then error(T[1] .. ": a look " .. at .. " s after he let go") end
  end
end)

test("the game paused while he looks behind, and R3 let go of under it: the view still goes all the way back", function()
  -- (his log, 3:53 PM: two and a half minutes, and the stick 0.36 over on the first frame after)
  local w = start({drift_cam = true})
  fake.pad_state.rs = true
  w.step(30, 1)
  fake.now = fake.now + 150000
  fake.pad_state.rs, fake.pad_state.rx = false, 0.36
  local at = pushes(w, function(t) return t < 0.2 and 0.4 or 0, 0 end, 1.5)
  if at then error("a look " .. at .. " s after the pause") end
end)

test("pushed well over for a moment the stick is his on the way back too, and once the view is ahead as ever", function()
  for _, T in ipairs({{"from rest", 0, 0.1}, {"over all along", 1, 0}, {"the other way", -0.5, 0.05}}) do
    fake.reset()
    local w = start({drift_cam = true})
    click(w, T[2], 0)
    local at = pushes(w, function(t) return t >= T[3] and 0.8 or T[2], 0 end, 0.7)
    ok(at and at - T[3] > 0.2 and at - T[3] < 0.32, T[1] .. ": his after a quarter of a second: " .. tostring(at))
    eq(sent(w).sx, 0.8)
    click(w, 0.8, 0)  -- (behind again, with the stick still where it was)
    at = pushes(w, function() return 0.8, 0 end, 0.7)
    ok(at and at > 0.2 and at < 0.32, T[1] .. ", once more: " .. tostring(at))
  end
  for _, tilt in ipairs({0.3, 0.45}) do  -- (a light push: once the view is back. 0.45 s of Smooth switching: 0.67 s)
    fake.reset()
    local w = start({drift_cam = true})
    click(w, 0, 0)
    local at = pushes(w, function(t) return t > 0.1 and tilt or 0, 0 end, 1.5)
    ok(at and at > 0.85 and at < 1, tilt .. ": his once the view is ahead: " .. tostring(at))
    eq(sent(w).sx, tilt)
  end
end)

test("a thumb that only lies on the stick begins no look at any time; one begun goes on till it is let go of", function()
  local w = start({drift_cam = true})
  w.step(60, 1)
  for i = 1, 200 do
    fake.pad_state.rx, fake.pad_state.ry = 0.14 * math.sin(i / 7), 0.16
    w.step(1, 1)
    if sent(w).sx ~= 0 or sent(w).sy ~= 0 then error("frame " .. i .. ": the thumb turned the view") end
  end
  fake.pad_state.rx, fake.pad_state.ry = 0, 0.26
  w.step(1, 1)
  eq(sent(w).sy, 0.26, "a push is there on its first frame")
  fake.pad_state.ry = 0.13
  w.step(5, 1)
  eq(sent(w).sy, 0.13, "and as fine as he likes from there")
  fake.pad_state.ry = 0.1
  w.step(1, 1)
  eq(sent(w).sy, 0, "let go of")
  fake.pad_state.ry = 0.2
  w.step(5, 1)
  eq(sent(w).sy, 0)
end)

test("with a weapon out he aims as finely as before, and R3 then holds nothing either", function()
  local w = start({drift_cam = true}, nil, true)
  fake.pad_state.rx = 0.13
  w.step(2, 1)
  eq(sent(w).orb, 2) eq(sent(w).sx, 0.13)
  fake.pad_state.rs = true
  w.step(20, 1)
  fake.pad_state.rs = false
  for i = 1, 30 do
    w.step(1, 1)
    if sent(w).sx ~= 0 then error("frame " .. i .. " of the way back") end
  end
  w.step(40, 1)
  eq(sent(w).sx, 0.13, "once the view is ahead")
end)

test("R1 + R3 to the drift camera: the thumb's slip on the stick doesn't turn it aside", function()
  local w = start({drift_cam = false, cam_inside = false})
  fake.pad_state.rb = true
  w.step(5, 1)
  fake.pad_state.rs, fake.pad_state.rx = true, 0.1
  w.step(6, 1)
  ok(w.camOn(), "the drift camera is on")
  fake.pad_state.rs, fake.pad_state.rb = false, false
  for i = 1, 12 do
    fake.pad_state.rx = 0.4
    w.step(1, 1)
    eq(sent(w).orb, 1)
    if sent(w).sx ~= 0 then error("frame " .. i .. ": a look") end
  end
  local at = pushes(w, function() return 1, 0 end, 0.5)
  ok(at and at > 0.2 and at < 0.32, "pushed well over it is his: " .. tostring(at))
  fake.pad_state.rx = 0
  w.step(60, 1)
  fake.pad_state.rx = 0.4
  w.step(1, 1)
  eq(sent(w).sx, 0.4, "and a moment later the stick is his as ever")
end)

test("the log says what the stick did after R3 was let go of, a dozen times", function()
  local w = start({drift_cam = true})
  local function lines(what)
    local n = 0
    for _, l in ipairs(fake.logs) do if l:find(what, 1, true) then n = n + 1 end end
    return n
  end
  for i = 1, 15 do
    click(w, 0.08, 0, 10)
    w.step(2, 1)
    fake.pad_state.rx, fake.pad_state.ry = 0.3, i == 2 and 1 or 0.4
    w.step(i == 2 and 20 or 6, 1)
    fake.pad_state.rx, fake.pad_state.ry = 0, 0
    w.step(70, 1)
  end
  eq(lines("R3 let go of with the stick 0.08 over; in the "), 12)
  eq(lines("0.50 at the most: no look of the player's"), 11)
  eq(lines("pushed on purpose, the view is the player's from here"), 1)
  click(w, 0.05, 0, 10)
  w.step(90, 1)
  eq(lines("R3 let go of"), 12, "and a stick at rest all along is nothing to say")
end)

test("a weapon fired as R3 is let go of doesn't hold the view behind: it does once the view is ahead again", function()
  local w = start({drift_cam = true}, nil, true)
  fake.pad_state.rs = true
  w.step(40, 1)
  eq(sent(w).orb, 0, "looking behind")
  fake.pad_state.rb = true
  w.step(20, 1)
  fake.pad_state.rs = false
  w.step(1, 1)
  eq(sent(w).look, 0, "back from the first frame")
  eq(sent(w).orb, 2, "a weapon out, and the view not held")
  w.step(30, 1)
  eq(sent(w).orb, 2, "nor half way")
  w.step(30, 1)
  eq(sent(w).orb, 3, "ahead again: held while he fires")
end)

test("an arrow held: the stick is the game's", function()
  local w = start({drift_cam = true})
  fake.pad_state.down = true
  w.step(2, 1)
  fake.pad_state.rx = 1
  w.step(3, 1)
  eq(sent(w).sx, 0) eq(sent(w).orb, 1)
end)

test("with the clutch off a weapon stays out, the camera stays up, and the plugin is told", function()
  local w, gun = start({drift_cam = true, clutch = false})
  gun.held = 0x1234
  w.step(60 * 5, 1)
  eq(gun.sets, 0, "never put away")
  eq(sent(w).orb, 2, "a weapon is out")
  ok(w.camOn(), "the camera is up") eq(w.st.camOffs, 0, "and never went off")
  fake.pad_state.rb = true
  w.step(20, 1)
  eq(sent(w).orb, 3, "R1: he fires, the view stays put")
  fake.pad_state.rb = false
  w.step(20, 1)
  eq(sent(w).orb, 2)
  gun.shooting = true
  w.step(20, 1)
  eq(sent(w).orb, 3, "firing, whatever the button")
  gun.shooting, gun.held = false, gun.bare
  w.step(20, 1)
  eq(sent(w).orb, 1, "put away: looking round again")
end)

test("getting in with a weapon out: the drift camera doesn't wait for it", function()
  local w = start({drift_cam = true, clutch = false}, nil, true)
  ok(w.camOn(), "up at once") eq(sent(w).orb, 2)
end)

test("L1 held for the game's wheel: the camera stays, the stick is the wheel's", function()
  local w, gun = start({drift_cam = true, clutch = false})
  fake.pad_state.lb, fake.pad_state.rx = true, 1
  w.step(5, 1)
  eq(sent(w).sx, 1, "not for a tap")
  w.step(20, 1)
  eq(sent(w).sx, 0, "held: the stick is the wheel's")
  ok(w.camOn(), "the camera is up") eq(w.st.camOffs, 0)
  gun.held = 0x1234
  gun.aiming = true  -- (picked; the game calls a weapon held at the wheel aimed)
  w.step(20, 1)
  eq(sent(w).sx, 0, "a weapon picked with this hold: still the wheel's")
  fake.pad_state.lb = false
  w.step(3, 1)
  eq(sent(w).sx, 1, "L1 let go: he aims")
  fake.pad_state.lb = true
  w.step(30, 1)
  eq(sent(w).sx, 0, "held again to change it: the wheel's again") eq(sent(w).orb, 2)
  fake.pad_state.rb = true
  w.step(3, 1)
  eq(sent(w).sx, 1, "but he fires: he aims") eq(sent(w).orb, 3)
end)

test("L1 isn't kept from the game with the clutch off", function()
  local w, gun = start({drift_cam = true, clutch = false})
  eq((w.st.hide or 0) & L1, 0, "no weapon out")
  gun.held = 0x1234
  w.step(30, 1)
  eq((w.st.hide or 0) & L1, 0, "nor with one")
end)

test("with L1 the clutch a weapon left out is put away as before", function()
  local w, gun = start({drift_cam = true, clutch = true})
  gun.held = 0x1234
  w.step(60 * 2, 1)
  eq(gun.sets, 1) eq(gun.held, gun.bare)
  eq(sent(w).orb, 1, "the stick looks round all the same")
end)

test("an older plugin in the game's memory: the looks to a side and the weapon as before", function()
  local w, gun = start({drift_cam = true, clutch = false}, H.PLUGIN)
  fake.pad_state.rx = 1
  w.step(3, 1)
  ok(math.abs(sent(w).look + math.pi / 2) < 1e-6, "a quarter turn") eq(sent(w).orb, nil)
  fake.pad_state.rx = 0
  gun.held = 0x1234
  w.step(60 * 2, 1)
  eq(gun.sets, 1, "put away")
end)

test("Look speed, Aim speed and cam_orbit_tune reach the plugin", function()
  local w = start({drift_cam = true, cam_look_speed = 2, cam_aim_speed = 0.5,
    cam_orbit_tune = "{lift = 0.8, gunyaw = 60}"})
  eq(w.st.chaseWhole.oyaw, 340) eq(w.st.chaseWhole.ogunyaw, 30) eq(w.st.chaseWhole.olift, 0.8)
  eq(w.st.chaseWhole.ogunpitch, 22.5) eq(w.st.chaseWhole.owait, nil, "what isn't named is the plugin's own")
end)

test("the same on a bike; with L1 the clutch there, he aims with the game's own camera as before", function()
  for _, clutch in ipairs({false, true}) do
    fake.reset()
    local w, gun = start({drift_cam = false, bike_view = 2, clutch = clutch, manual_bikes = true}, nil, true, true)
    gun.aiming, fake.pad_state.rb = true, true
    w.step(60, 1)
    eq(gun.sets, 0)
    eq(w.camOn(), not clutch, "clutch " .. tostring(clutch))
  end
end)

test("without a pad the weapon is put away as before: the mouse doesn't turn this camera", function()
  local w, gun = start({drift_cam = true, clutch = false}, nil, nil, nil, true)
  gun.held = 0x1234
  w.step(60 * 2, 1)
  eq(gun.sets, 1)
end)

test("R1 + R3 with a weapon out is no change of camera", function()
  local w = start({drift_cam = true, clutch = false}, nil, true)
  fake.pad_state.rb = true
  w.step(5, 1)
  fake.pad_state.rs = true
  w.step(5, 1)
  fake.pad_state.rs, fake.pad_state.rb = false, false
  w.step(30, 1)
  ok(w.camOn(), "the drift camera still")
end)

test("a number without an end in cam_orbit_tune is passed over", function()
  local w = start({drift_cam = true, cam_orbit_tune = "{yaw = 1/0}"})
  ok(w.camOn()) eq(w.st.chaseWhole.oyaw, 170)
end)

-- ---- the views from inside, and aircraft ("make this change to all the other cameras for every other vehicle")

local AIM = NEW:gsub("}$", ',"aim":true,"inside":true,"bow":true}')
local function aims()  -- the words for a view from inside, or an aircraft, since the test began
  local t = {}
  for _, e in ipairs(fake.emitted) do
    if e.name == "viceunleashed:aim" then t[#t + 1] = fake.mod_vh.json.decode(e.json) end
  end
  return t
end
local function inside(w, n)
  for i = 1, n do
    if i % 12 == 1 then fake.event("viceunleashed:view", '{"ok":true,"first":true}') end
    w.step(1, 0.6)
  end
end

test("a weapon out on the hood, at the bumper and in the seat: the right stick aims there", function()
  for view = 1, 3 do
    fake.reset()
    local w, gun = start({cam_inside = true, drift_cam = false, neck_view = view, clutch = false}, AIM)
    inside(w, 60)
    eq(#aims(), 0, "no weapon: nothing is said")
    gun.held = 0x1234
    fake.pad_state.rx, fake.pad_state.ry = -0.5, 0.25
    inside(w, 30)
    local a = aims()[#aims()]
    eq(a.orb, 2) eq(a.sx, -0.5) eq(a.sy, 0.25) eq(a.air, nil) eq(a.ogunyaw, 75)
    eq(gun.sets, 0, "not put away")
    fake.pad_state.rb = true
    inside(w, 5)
    eq(aims()[#aims()].orb, 3, "he fires")
    fake.pad_state.rb = false
    gun.held = gun.bare
    inside(w, 30)
    local n = #aims()
    eq(aims()[n].orb, 0, "away")
    inside(w, 30)
    eq(#aims(), n, "said once")
  end
end)

test("first person on a bike, in a boat's seat and on its bow too; not with L1 the clutch, nor with an older plugin", function()
  local function out(config, plugin, bike)
    fake.reset()
    local w, gun = start(config, plugin, nil, bike)
    gun.held = 0x1234
    inside(w, 60)
    return #aims() > 0 and aims()[#aims()].orb
  end
  eq(out({bike_view = 3, clutch = false}, AIM, true), 2)
  eq(out({cam_inside = true, drift_cam = false, clutch = true}, AIM), false)
  eq(out({cam_inside = true, drift_cam = false, clutch = false}, NEW), false)
end)

test("from the hood back to the drift camera with the weapon out: the drift camera has it", function()
  local w, gun = start({cam_inside = true, drift_cam = false, neck_view = 3, clutch = false, key_view = '"F9"'}, AIM)
  gun.held = 0x1234
  inside(w, 60)
  for _ = 1, 2 do fake.press("F9") w.step(60, 1) end  -- (the bumper's view, the game's own, the drift camera)
  eq(aims()[#aims()].orb, 0) ok(w.camOn()) eq(sent(w).orb, 2)
end)
