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
  fake.pad_state.rs = false
  w.step(3, 1)
  eq(sent(w).orb, 1) eq(sent(w).sx, 1)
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
