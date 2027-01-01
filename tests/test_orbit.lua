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
  w.step(3, 1)
  eq(sent(w).sx, 1, "let go of both: the stick is his again")
end)

-- claus, Jan 1, 2:41 PM: "once you're done holding R3, it should instantly come back and recenter smoothly." The thumb
-- that clicks R3 has the stick, which is still a little way over as the click is let go of. Taken for a look of his own it
-- held the view behind him for a second or two, and for good standing still.
test("the stick still over as R3 is let go of is no look: the view sets off back at once", function()
  for _, at in ipairs({{0.2, 0.1}, {-0.45, 0.3}, {0.9, -0.2}, {1, 0}}) do
    fake.reset()
    local w = start({drift_cam = true})
    fake.pad_state.rx, fake.pad_state.ry, fake.pad_state.rs = at[1], at[2], true
    w.step(30, 1)
    fake.pad_state.rs = false
    for i = 1, 6 do  -- (the stick springs back to its middle within a tenth of a second)
      w.step(1, 1)
      eq(sent(w).look, 0, "the way back from the first frame")
      -- (under 0.12 of its way the stick is at rest: orbitfx.h)
      if (sent(w).sx ^ 2 + sent(w).sy ^ 2) ^ 0.5 >= 0.12 then error("frame " .. i .. ": a look: " .. sent(w).sx) end
      eq(sent(w).orb, 1, "(looking round, with the stick at rest)")
      fake.pad_state.rx, fake.pad_state.ry = at[1] * (1 - i / 6), at[2] * (1 - i / 6)
    end
    fake.pad_state.rx, fake.pad_state.ry = 0, 0
    w.step(2, 1)
    fake.pad_state.rx = 0.3
    w.step(2, 1)
    eq(sent(w).sx, 0.3, "let go of once, the stick is his again, pushed ever so little")
  end
end)

test("the log has the first few times the stick was over as R3 was let go of, and how he got it back", function()
  local w = start({drift_cam = true})
  local function lines(what)
    local n = 0
    for _, l in ipairs(fake.logs) do if l:find(what, 1, true) then n = n + 1 end end
    return n
  end
  for i = 1, 9 do
    fake.pad_state.rx, fake.pad_state.ry, fake.pad_state.rs = 0.4, 0.3, true
    w.step(10, 1)
    fake.pad_state.rs = false
    w.step(3, 1)
    fake.pad_state.rx, fake.pad_state.ry = i == 2 and 1 or 0, 0
    w.step(3, 1)
    fake.pad_state.rx = 0
    w.step(30, 1)
  end
  eq(lines("R3 let go of with the stick 0.50 over: no look of the player's."), 6, "six times and no more")
  eq(lines("(it is at rest)"), 5) eq(lines("(it is pushed anew)"), 1)
  fake.pad_state.rs = true
  w.step(10, 1)
  fake.pad_state.rs = false
  w.step(10, 1)
  eq(lines("R3 let go of"), 6, "and the stick at rest all along is nothing to say")
end)

test("after R3 a stick that stays a little over does nothing; pushed anew, or held well over, it turns the view", function()
  local w = start({drift_cam = true})
  local function click(x, y)
    fake.pad_state.rx, fake.pad_state.ry, fake.pad_state.rs = x, y, true
    w.step(20, 1)
    fake.pad_state.rs = false
  end
  click(0.3, 0)
  for i = 1, 300 do
    w.step(1, 1)
    if sent(w).sx ~= 0 then error("frame " .. i .. ": the thumb resting on the stick turned the view") end
  end
  fake.pad_state.rx = 0.7
  w.step(1, 1)
  eq(sent(w).sx, 0.7, "pushed on from there: his at once")
  click(0.5, 0)
  fake.pad_state.rx = -0.6
  w.step(1, 1)
  eq(sent(w).sx, -0.6, "pushed the other way: his at once")
  click(1, 0)
  local after = 0
  for _ = 1, 60 do
    if sent(w).sx ~= 0 then break end
    w.step(1, 1)
    after = after + 1
  end
  ok(after >= 10 and after <= 27, "held at its end all along: his after 0.4 s: " .. after .. " frames")
  eq(sent(w).sx, 1)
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
