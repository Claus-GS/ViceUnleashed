-- Standing aside in a shop or a garage: the game's camera, no panel, no shifting, and Circle is the game's again.
local H = dofile("tests/support/carsim.lua")
local CAM = H.with({drift_cam = true})
local KEPT = 6 | 1 << 8  -- Circle and Square, and with the drift camera showing R3, its look behind (HAND.lookTick)

local function parked(opts)
  local w = H.sim(opts or {config = CAM})
  fake.enter(w.car)
  w.step(60 * 3, 1)   -- drive
  for _ = 1, 400 do   -- and stop
    if w.st.speed < 0.05 then break end
    w.step(1, 0, 1)
  end
  w.st.speed = 0
  return w
end

test("standing inside a building, the mod stands aside: the game's camera, no panel, Circle is the game's", function()
  local w = parked()
  ok(w.camOn(), "the drift camera shows while standing outside")
  fake.natives["INTERIOR::GET_INTERIOR_FROM_ENTITY"] = function() return 77 end
  w.step(60 * 2, 0)
  ok(not w.camOn(), "the drift camera is off")
  eq(w.gear(), nil, "no gear panel")
  eq(w.st.hide, 0, "no button is kept from the game")
  ok(w.logged("standing inside a building"), "the log says why")
  w.press("b")
  w.step(5, 0)
  eq(w.gear(), nil, "Circle doesn't shift either")
  -- out of the shop and away
  fake.natives["INTERIOR::GET_INTERIOR_FROM_ENTITY"] = function() return 0 end
  w.step(60 * 2, 1)
  ok(w.st.speed > 3, "driving: " .. w.kmh())
  ok(w.camOn(), "the drift camera is back")
  eq(w.gear(), "1", "the panel is back, still in first")
  eq(w.st.hide, KEPT, "Circle and Square are kept again")
  ok(w.logged("driving again"), "logged")
end)

test("a fade to black with the car standing: aside after it too, until the car drives off", function()
  local w = parked()
  fake.natives["CAM::IS_SCREEN_FADED_OUT"] = function() return true end
  w.step(60, 0)
  fake.natives["CAM::IS_SCREEN_FADED_OUT"] = function() return false end
  w.step(60, 0)
  ok(not w.camOn(), "the drift camera stays off after the fade")
  eq(w.gear(), nil, "no panel")
  eq(w.st.hide, 0, "no button kept")
  ok(w.logged("standing after a fade"), "the log says why")
  w.step(60 * 2, 1)
  ok(w.camOn(), "back once it drives")
  eq(w.st.hide, KEPT, "buttons kept again")
end)

test("a fade at speed (a tunnel's cut, a mission's) doesn't stand the mod aside", function()
  local w = H.sim({config = CAM})
  fake.enter(w.car)
  w.step(60 * 3, 1)
  fake.natives["CAM::IS_SCREEN_FADED_OUT"] = function() return true end
  w.step(30, 1)
  fake.natives["CAM::IS_SCREEN_FADED_OUT"] = function() return false end
  w.step(60, 1)
  ok(w.camOn(), "the camera is back")
  ok(not w.logged("stands aside until the car drives off"), "not aside")
end)

test("standing outside with nothing pressed: after three seconds Circle and Square, tapped too, are the game's and " ..
  "the panel is off, the camera stays; a pedal or the clutch brings both back", function()
  -- (the card before one of the game's races, which nothing gives away. His words, Dec 27: "im on the screen cant get
  -- out", "let's make sure the overlays are off when those screens come up". Two seconds after a stop it is as he
  -- wanted it on Dec 22: "completely disabled")
  local w = parked()
  w.step(30, 0)
  eq(w.st.hide, KEPT, "kept at first")
  w.step(60 * 2, 0)
  eq(w.st.hide, KEPT, "and two seconds on")
  w.press("b")  -- (a try at the card's way out: a shift, and the wait goes on)
  eq(w.gear(), "2", "a shift")
  w.step(60, 0)
  eq(w.st.hide & 6, 0, "three seconds: Circle and Square are the game's")
  eq(w.gear(), nil, "no panel")
  ok(w.camOn(), "the drift camera stays")
  w.press("b")
  w.press("x") w.press("x")
  w.step(60, 0)
  eq(w.st.hide & 6, 0, "taps of them don't take them back")
  fake.pad_state.lx = 1
  w.step(5, 0)
  fake.pad_state.lx = -1
  w.step(5, 0)
  fake.pad_state.lx = nil
  eq(w.st.hide & 6, 0, "nor the stick, that picks a race")
  fake.pad_state.lb = true
  w.step(3, 0)
  fake.pad_state.lb = nil
  eq(w.gear(), "2", "the clutch: the panel is back, and no tap shifted")
  eq(w.st.hide & 6, 6, "and the buttons are the mod's")
  w.press("x")
  w.step(60 * 4, 0)
  eq(w.st.hide & 6, 0, "standing again")
  w.step(2, 0, 0.2)
  eq(w.st.hide, KEPT, "the brake: the mod's again")
  eq(w.gear(), "1", "the panel stays")
  w.press("b")
  w.step(3, 0)
  eq(w.gear(), "2", "and the mod shifts")
  w.step(10, 1, 1)
  eq(w.st.hide, KEPT, "kept with the throttle in too (a launch)")
  ok(not w.logged("stands aside"), "never aside")
end)

test("a respawn in a race (a fade, standing in a high gear): the throttle brings the mod back in 1st", function()
  local w = H.sim({config = CAM})
  fake.enter(w.car)
  w.step(60 * 2, 1)
  for _ = 1, 3 do w.press("b") w.step(20, 1) end
  eq(w.gear(), "4", "in fourth at speed")
  fake.natives["CAM::IS_SCREEN_FADED_OUT"] = function() return true end
  w.st.speed = 0
  w.step(30, 0)
  fake.natives["CAM::IS_SCREEN_FADED_OUT"] = function() return false end
  w.step(30, 0)
  ok(w.logged("standing after a fade"), "aside after the fade")
  eq(w.gear(), nil, "no panel while aside")
  eq(w.st.cap, 0, "and no limit on the car from the mod's gear")
  w.step(3, 1)
  eq(w.gear(), "1", "the throttle brings the panel back at once, in first")
  w.step(60 * 2, 1)
  ok(w.st.speed > 5, "and the car pulls away: " .. w.kmh())
  ok(w.camOn(), "the drift camera is back")
end)

test("a respawn without a fade (the car is put back on the road, standing): first gear, the mod never left", function()
  local w = H.sim({config = CAM})
  fake.enter(w.car)
  w.step(60 * 2, 1)
  for _ = 1, 3 do w.press("b") w.step(20, 1) end
  eq(w.gear(), "4", "in fourth at speed")
  w.car.pos.x, w.car.pos.y = w.car.pos.x + 40, w.car.pos.y - 120
  w.st.speed = 0
  w.step(2, 0)
  eq(w.gear(), "1", "first, at once")
  ok(w.logged("the car was put back on the road"), "the log says why")
  ok(not w.logged("stands aside until the car drives off"), "without standing aside")
  w.step(60 * 2, 1)
  ok(w.st.speed > 5, "and the car pulls away: " .. w.kmh())
  eq(w.count("the car was put back on the road"), 1, "said once")
end)

test("a respawn that leaves the car rolling gives the gear for its speed; hard driving is not taken for one", function()
  local w = H.sim({config = CAM})
  fake.enter(w.car)
  w.step(60 * 2, 1)
  for _ = 1, 4 do w.press("b") w.step(40, 1) end
  eq(w.gear(), "5", "in fifth")
  w.step(60 * 8, 1)
  ok(not w.logged("the car was put back on the road"), "driving flat out isn't a respawn: " .. w.kmh())
  w.car.pos.y = w.car.pos.y + 300
  w.st.speed = 12
  w.step(2, 0.2)
  ok(w.gear() == "1" or w.gear() == "2", "a low gear for 43 km/h: " .. tostring(w.gear()))
  ok(w.logged("the car was put back on the road"), "seen")
end)

test("standing with a camera of the game's own up (a race's pop-up): no panel, no button kept, back when it is gone", function()
  local w = parked()
  fake.natives["CAM::IS_GAMEPLAY_CAM_RENDERING"] = function() return false end
  w.step(60, 0)
  eq(w.gear(), nil, "no panel")
  eq(w.st.hide, 0, "no button kept")
  w.press("b")
  w.step(5, 0)
  ok(w.logged("a camera of the game's own"), "the log says why")
  fake.natives["CAM::IS_GAMEPLAY_CAM_RENDERING"] = function() return true end
  w.step(60, 0)
  eq(w.gear(), "1", "the panel is back, and Circle didn't shift")
  ok(w.st.hide & 6 == 6, "the buttons are kept again")
end)

test("Circle held at a standstill is the game's until it is let go, and the shift is taken back; a tap isn't", function()
  local w = parked()
  w.press("b")
  w.step(10, 0)
  eq(w.gear(), "2", "a tap shifts")
  ok(w.st.hide & 2 == 2, "and is kept from the game")
  fake.pad_state.b = true
  w.step(12, 0)
  ok(w.st.hide & 2 == 2, "held for a moment: still kept")
  w.step(30, 0)
  eq(w.st.hide & 2, 0, "held on: the game's")
  eq(w.st.hide & 4, 4, "Square isn't")
  eq(w.gear(), "2", "its shift taken back")
  fake.pad_state.b = nil
  w.step(5, 0)
  ok(w.st.hide & 2 == 2, "let go: kept again")
  fake.pad_state.b = true
  w.step(60, 1)
  ok(w.st.hide & 2 == 2, "with the throttle in it stays the mod's")
  fake.pad_state.b = nil
end)

test("the map asked for and the car stays where it is: Circle and Square are the game's until it moves", function()
  local w = parked()
  ok(w.st.hide & 6 == 6, "kept, before it")
  fake.pad_state.back = true
  w.step(5, 0)
  fake.pad_state.back = nil
  w.step(60, 0)
  eq(w.st.hide, 0, "no button kept")
  local gear = w.gear()
  eq(gear, nil, "no panel")
  w.step(60 * 5, 0)
  eq(w.st.hide, 0, "however long it is up")
  w.step(60 * 2, 1)
  ok(w.st.hide & 6 == 6, "driving: kept again")
  eq(w.gear(), "1", "the panel is back")
end)

test("the pause button at speed changes nothing when no screen comes", function()
  local w = H.sim({config = CAM})
  fake.enter(w.car)
  w.step(60 * 3, 1)
  fake.pad_state.back = true
  w.step(5, 1)
  fake.pad_state.back = nil
  w.step(60, 1)
  ok(w.st.hide & 6 == 6, "Circle and Square still the mod's")
end)

test("rolling with no pedal down (after the finish line) Circle held for 0.8 s is the game's; on the throttle never",
function()
  local w = parked()
  w.step(60 * 3, 1)
  ok(w.st.speed > 5, "driving")
  fake.pad_state.b = true
  w.step(30, 0)
  eq(w.st.hide & 2, 2, "half a second: a shift button")
  w.step(30, 0)
  eq(w.st.hide & 2, 0, "a second: the game has it")
  fake.pad_state.b = nil
  w.step(3, 0)
  eq(w.st.hide & 2, 2, "let go: the mod's again")
  fake.pad_state.b = true
  w.step(90, 1)
  eq(w.st.hide & 2, 2, "on the throttle: never")
  fake.pad_state.b = nil
end)
