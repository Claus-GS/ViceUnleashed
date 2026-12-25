-- The gearbox: the limiter, shifting, the bog, the shift gap, low-gear torque, slides, vehicles left automatic.
local H = dofile("tests/support/carsim.lua")
local T = H.T

test("loads, finds the plugin, and draws nothing on foot", function()
  local w = H.sim()
  w.step(5)
  ok(w.logged("ViceUnleashed 0.5.0 loaded: the key off in cars, the kickstart off on bikes, manual gears on / on, menu on F12"),
    "load line")
  ok(w.logged("ViceUnleashed.asi 0.1.0 is there") and w.logged("the mod's buttons are kept from the game"), "plugin found")
  eq(#fake.draws, 0, "draws on foot")
end)

test("on the limiter the car gains no speed, and the mod never sets the car's speed", function()
  local w = H.sim()
  fake.enter(w.car)
  local peak = 0
  for _ = 1, 60 * 12 do w.step(1, 1) peak = math.max(peak, w.st.speed) end
  ok(peak <= T[1] * 1.001, string.format("never past first's top: %.2f against %.2f km/h", peak * 3.6, T[1] * 3.6))
  ok(w.st.speed >= T[1] * 0.99, "sits on it: " .. w.kmh())
  ok(w.label("LIMITER"), "LIMITER shows")
  eq(w.st.setSpeeds, 0, "speed never set")
end)

test("Circle shifts up, Square down, one gear per press", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 6, 1)
  w.press("b")
  eq(w.gear(), "2", "after Circle")
  w.step(10, 1)
  fake.pad_state.b = true
  w.step(30, 1)
  fake.pad_state.b = false
  w.step(1, 1)
  eq(w.gear(), "3", "holding Circle shifts once")
  w.step(10, 0)
  w.press("x")
  eq(w.gear(), "2", "after Square")
end)

test("both buttons at once do nothing", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 3, 1)
  fake.pad_state.b, fake.pad_state.x = true, true
  w.step(3, 1)
  fake.pad_state.b, fake.pad_state.x = false, false
  w.step(1, 1)
  eq(w.gear(), "1", "still first")
end)

test("Page Up and Page Down shift too", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 4, 1)
  fake.press("PAGEUP")
  w.step(2, 1)
  eq(w.gear(), "2", "up")
  fake.press("PAGEDOWN")
  w.step(2, 0)
  eq(w.gear(), "1", "down")
end)

test("past the top gear and below first: nothing, just a flash", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(2)
  w.press("x")
  eq(w.gear(), "1", "no gear below first")
  for _ = 1, 8 do w.press("b") end
  eq(w.gear(), "6", "no gear above sixth")
end)

test("a downshift past the limiter is refused; with that off the limit comes down gently", function()
  local w = H.sim()
  fake.enter(w.car)
  H.upTo(w, 4)
  w.step(60 * 6, 1)
  eq(w.gear(), "4", "in fourth")
  ok(w.st.speed > T[3] * 1.1, "fast: " .. w.kmh())
  w.press("x")
  eq(w.gear(), "4", "refused")
  ok(w.label("REV LIMIT"), "REV LIMIT shows")
  fake.reset()
  local f = H.sim({config = H.with({protect_downshift = false})})
  fake.enter(f.car)
  H.upTo(f, 4)
  f.step(60 * 6, 1)
  local before = f.st.speed
  f.press("x")
  f.press("x")  -- second: well past its limit
  f.step(2, 1)
  local drop = before - f.st.speed
  ok(drop < 2.0, string.format("no sudden stop: %.2f m/s lost in 8 frames", drop))
  f.step(60 * 6, 1)
  ok(f.st.speed <= T[2] * 1.01, "down to second's limit after a while: " .. f.kmh())
end)

test("pulling away in sixth bogs", function()
  local a = H.sim()
  fake.enter(a.car)
  a.step(60 * 3, 1)
  local inFirst = a.st.speed
  fake.reset()
  local b = H.sim({config = H.with({stall = false})})  -- the bog alone (with it, the engine would stall here)
  fake.enter(b.car)
  b.step(2)
  for _ = 1, 5 do b.press("b") end
  eq(b.gear(), "6", "in sixth")
  b.step(60 * 3, 1)
  ok(b.st.speed < inFirst * 0.6, string.format("sixth %.1f km/h against first %.1f", b.st.speed * 3.6, inFirst * 3.6))
end)

test("with the bog off, sixth pulls away as well as the game's automatic", function()
  local b = H.sim({config = H.with({lug = false})})
  fake.enter(b.car)
  b.step(2)
  for _ = 1, 5 do b.press("b") end
  b.step(60 * 3, 1)
  ok(b.st.speed > T[1] * 0.8, "pulls away: " .. b.kmh())
end)

test("a good run through the gears gets well past fourth's limit", function()
  local w = H.sim()
  fake.enter(w.car)
  H.upTo(w, 6)
  w.step(60 * 8, 1)
  ok(w.st.speed > T[4] * 1.05, "well past fourth's limit: " .. w.kmh())
end)

test("each shift holds the speed for the shift time", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 1, 1)
  fake.pad_state.b = true
  w.step(1, 1)
  local at = w.st.speed
  w.step(4, 1)
  ok(w.st.speed <= at + 0.05, string.format("no gain during the shift: %.2f -> %.2f", at, w.st.speed))
  fake.pad_state.b = false
  w.step(30, 1)
  ok(w.st.speed > at + 0.5, "pulling again after")
end)

test("a short gear pulls harder than the game's automatic, up to the setting", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 12, 1)
  ok(w.st.power > 1.2 and w.st.power <= 1.4001, "power in first at its limit: " .. w.st.power)
  fake.reset()
  local off = H.sim({config = H.with({low_gear_torque = 1.0})})
  fake.enter(off.car)
  off.step(60 * 12, 1)
  eq(off.st.powerSets, 0, "with 1.0 the power is never touched")
end)

-- Drives in first until the car is at SHARE of first's top, then holds a slide 6 m/s sideways for 6 s. Returns the
-- slide's whole speed when it began, the most it reached, and the least after its most.
local function slide(w, share)
  fake.enter(w.car)
  local guard = 0
  while w.st.speed < T[1] * share and guard < 60 * 30 do w.step(1, 1) guard = guard + 1 end
  w.st.holdLateral = 6
  w.step(1, 1)
  local function total() return math.sqrt(w.st.speed ^ 2 + w.st.lateral ^ 2) end
  local from, most, least = total(), 0, math.huge
  for _ = 1, 60 * 6 do
    w.step(1, 1)
    if total() > most then most, least = total(), total() end
    least = math.min(least, total())
  end
  return from, most, least
end

test("drift mode: sliding, the revs run ahead, so the limiter comes sooner, but the wheels keep pulling to its top",
  function()
  local w = H.sim()
  local _, most, least = slide(w, 0.8)
  ok(w.label("LIMITER"), "the limiter shows in the slide")
  ok(most >= T[1] * 0.98, string.format("the slide pulls on to first's top: %.1f of %.1f km/h", most * 3.6,
    T[1] * 3.6))
  ok(least >= most - 0.3, "and isn't braked")
  eq(w.st.setSpeeds, 0, "speed never set")
end)

test("race mode: wheelspin that reaches the limiter gains no more speed, and isn't braked", function()
  local w = H.sim({config = H.with({race = true})})
  local from, most, least = slide(w, 0.8)
  ok(w.label("LIMITER"), "the limiter shows in the slide")
  ok(most > from and most <= T[1] * 0.96, string.format("held below first's top: %.1f of %.1f km/h", most * 3.6,
    T[1] * 3.6))
  ok(least >= most - 0.3, string.format("not braked: %.2f after %.2f", least, most))
end)

test("race mode: a short gear gets no extra pull", function()
  local w = H.sim({config = H.with({race = true})})
  fake.enter(w.car)
  w.step(60 * 12, 1)
  eq(w.st.powerSets, 0, "the power is never touched")
  ok(w.label("LIMITER"), "the limiter still works")
end)

test("engine braking slows the car off the throttle, most in a low gear", function()
  local w = H.sim({config = H.with({engine_braking = 3.0})})
  fake.enter(w.car)
  w.step(60 * 6, 1)
  local before = w.st.speed
  w.step(60, 0)
  local lostFirst = before - w.st.speed
  fake.reset()
  local n = H.sim()
  fake.enter(n.car)
  n.step(60 * 6, 1)
  before = n.st.speed
  n.step(60, 0)
  local lostNone = before - n.st.speed
  ok(lostFirst > lostNone + 1, string.format("%.2f m/s lost with it, %.2f without", lostFirst, lostNone))
end)

test("a keyboard's throttle counts as the throttle (the game's own control)", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(2)
  for _ = 1, 5 do w.press("b") end
  w.st.keyThrottle = true
  w.step(60 * 3, 1)
  ok(w.st.speed < T[1] * 0.6, "sixth bogs with the keyboard's throttle too: " .. w.kmh())
end)

test("without the plugin: said in the log, no cap, and the backup limiter only when asked for", function()
  local w = H.sim({plugin = false})
  fake.enter(w.car)
  w.step(60 * 45, 1)
  ok(w.logged("ViceUnleashed.asi didn't answer"), "logged")
  ok(w.st.speed > T[1] * 1.2, "no limit without it: " .. w.kmh())
  fake.reset()
  local b = H.sim({plugin = false, config = H.with({hard_limiter = true})})
  fake.enter(b.car)
  b.step(60 * 70, 1)
  ok(b.st.speed <= T[1] * 1.045, "backup holds: " .. b.kmh())
end)

test("the plugin can come late: it's found when it answers", function()
  local w = H.sim({plugin = false})
  w.step(60 * 40)
  ok(w.logged("didn't answer"), "gave up asking")
  fake.event("viceunleashed:plugin", '{"version":2,"build":"1.5.0","hooked":true}')
  w.step(2)
  ok(w.logged("ViceUnleashed.asi 1.5.0 is there"), "found late")
end)

test("an older plugin is named in the log", function()
  local w = H.sim({pluginJson = '{"version":1,"hooked":true}'})
  w.step(3)
  ok(w.logged("ViceUnleashed.asi is older than these scripts"), "warned")
end)

test("Circle and Square are kept from the game while driving in manual, and given back", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(5, 1)
  eq(w.st.hide, 6, "Circle (bit 1) and Square (bit 2)")
  fake.press("F12")
  w.step(2)
  eq(w.st.hide & (1 << 11), 1 << 11, "while the menu is open its own buttons are kept instead (d-pad up)")
  fake.press("F12")
  w.step(2)
  eq(w.st.hide, 6, "kept again")
  fake.enter(nil)
  w.step(2)
  eq(w.st.hide, 0, "given back out of the car")
  eq(w.st.cap, 0, "no cap out of the car")
end)

test("other shift buttons hide those buttons instead", function()
  local w = H.sim({config = H.with({pad_up = '"rb"', pad_down = '"lb"'})})
  fake.enter(w.car)
  w.step(60 * 4, 1)
  eq(w.st.hide, (1 << 10) | (1 << 9), "R1 and L1")
  w.press("rb")
  eq(w.gear(), "2", "R1 shifts up")
end)

test("the mod keeps telling the plugin, so a stop lets the buttons go", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(2, 1)
  local n = w.st.states
  w.step(60, 1)
  ok(w.st.states - n >= 4, "state sent a few times a second: " .. (w.st.states - n))
end)

test("a bicycle, an EV and a skipped model stay automatic", function()
  for _, name in ipairs({"bmx", "raiden", "mule"}) do
    fake.reset()
    local w = H.sim({name = name, config = H.CONFIG:gsub('%-%- "bus", "faggio",', '"mule",')})
    fake.enter(w.car)
    w.step(60 * 4, 1)
    eq(w.st.powerSets, 0, name .. ": power")
    eq(w.st.cap, 0, name .. ": cap")
    eq(w.st.hide, 0, name .. ": buttons")
    eq(w.gear(), nil, name .. ": no panel")
  end
end)

test("a passenger gets nothing", function()
  local w = H.sim()
  w.st.driver = false
  fake.enter(w.car)
  w.step(30, 1)
  eq(w.st.cap, 0, "cap")
  eq(#fake.draws, 0, "draws")
end)

test("motorbikes and quads get the bike gears; a model can have its own", function()
  local w = H.sim({bike = true, name = "sanchez"})
  fake.enter(w.car)
  w.step(2)
  ok(w.logged("sanchez, motorbike, 5 gears"), "bike")
  fake.reset()
  -- (the game says "no bike" of a Sanchez and a Manchez: his log, Dec 21, 2:22 AM, "sanchez, car, 6 gears")
  local s = H.sim({bike = false, name = "sanchez", config = H.with({ignition = true})})
  s.step(5)
  fake.enter(s.car)
  s.step(5)
  ok(s.logged("sanchez, motorbike, 5 gears"), "a motorbike by its name, whatever the game calls it")
  eq(s.st.engine, true, "and no key to turn on a bike: its engine runs")
  fake.reset()
  local q = H.sim({name = "verus"})
  fake.enter(q.car)
  q.step(2)
  ok(q.logged("verus, quad, 5 gears"), "quad")
  fake.reset()
  local m = H.sim({config = H.CONFIG:gsub("%-%- banshee = 7,", "banshee = 8,")})
  fake.enter(m.car)
  m.step(2)
  ok(m.logged("banshee, car (its doors), 8 gears"), "per model")
end)

test("reversing shows R and isn't capped", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(2)
  for _ = 1, 3 do w.press("b") end
  w.step(60 * 2, 0, 1)
  ok(w.st.speed < -0.7, "backwards")
  eq(w.gear(), "R", "R")
  eq(w.st.cap, 0, "no cap")
end)

test("turned on or reloaded at speed, it picks the gear that fits", function()
  local w = H.sim({config = H.with({key_toggle = '"F10"'})})
  fake.enter(w.car)
  w.step(2)
  fake.press("F10")
  w.step(60 * 25, 1)
  ok(w.st.speed > T[3], "fast with manual off: " .. w.kmh())
  eq(w.st.cap, 0, "no cap with manual off")
  fake.press("F10")
  w.step(2, 1)
  ok(tonumber(w.gear()) >= 4, "gear after turning on: " .. tostring(w.gear()))
  local before = w.st.speed
  w.step(10, 1)
  ok(w.st.speed >= before - 0.5, "no slowdown when turning on")
  fake.reload()
  w.step(2, 1)
  ok(tonumber(w.gear()) >= 4, "after a reload: " .. tostring(w.gear()))
end)

test("a new car starts fresh: its own gears, the right gear for its speed", function()
  local w = H.sim()
  fake.enter(w.car)
  H.upTo(w, 3)
  w.step(30, 1)
  local other = fake.vehicle(0xB1, {x = 50, y = 0, z = 0}, 0)
  fake.natives["VEHICLE::GET_PED_IN_VEHICLE_SEAT"] = function(_, seat) if seat == -1 then return fake.player end end
  w.st.speed = 0
  fake.enter(other)
  w.step(2)
  eq(w.gear(), "1", "first in a car standing still")
end)

test("an error in a frame stops the mod safely", function()
  local w = H.sim({config = H.with({drift_cam = true})})
  fake.enter(w.car)
  w.step(60 * 12, 1)
  fake.natives["ENTITY::GET_ENTITY_SPEED"] = function() error("boom") end
  w.step(2, 1)
  eq(w.st.power, 1.0, "power back")
  eq(w.st.cap, 0, "cap off")
  ok(not w.camOn(), "camera off")
  ok(fake.noted("stopped after an error"), "notified")
end)

test("a frame costs few natives and draws, and the panel stays on screen", function()
  local w = H.sim({config = H.with({drift_cam = true})})
  fake.enter(w.car)
  w.step(60 * 5, 1)
  local n = #w.calls(1)
  ok(n <= 14, "natives in a frame: " .. n)
  ok(#fake.draws <= 16, "draw calls (the speed digit by digit): " .. #fake.draws)
  for _, d in ipairs(fake.draws) do
    if d.kind == "rect" then ok(d.x >= 0 and d.y >= 0 and d.x + d.w <= 1 and d.y + d.h <= 1, "rect on screen") end
    if d.kind == "text" then ok(d.x >= 0 and d.x <= 1 and d.y >= 0 and d.y + d.size <= 1, "text on screen") end
  end
end)

test("the bar's track is tinted where amber and red begin, and the bar blinks at the shift point", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(30, 1)
  local tint = {}
  for _, l in pairs(fake.layers) do
    for _, d in ipairs(type(l) == "table" and (l.draws or l) or {}) do
      if d.kind == "rect" then tint[d.color] = d end
    end
  end
  ok(tint[0xFFB00050] and tint[0xFF2E3B68], "amber and red on the track")
  ok(math.abs(tint[0xFFB00050].x + tint[0xFFB00050].w - tint[0xFF2E3B68].x) < 1e-9, "red starts where amber ends")
  local function blinks(frames)
    local n = 0
    for _ = 1, frames do
      w.step(1, 1)
      for _, d in ipairs(fake.draws) do if d.kind == "rect" and d.color == 0xFFF4F8FF then n = n + 1 break end end
    end
    return n
  end
  w.step(60 * 6, 1)  -- on first gear's limiter
  ok(blinks(60) > 10, "blinks at the top of a gear")
  -- the blink is shift lights across the whole bar: yellow at the ends, red inside them, blue in the middle
  local lights
  for _ = 1, 20 do
    w.step(1, 1)
    lights = {}
    for _, d in ipairs(fake.draws) do
      if d.kind == "rect" and (d.color == 0xFFD400FF or d.color == 0xFF2E3BFF or d.color == 0xFFF4F8FF) then
        lights[#lights + 1] = d
      end
    end
    if #lights == 5 then break end
  end
  eq(#lights, 5, "five bands")
  table.sort(lights, function(a, b) return a.x < b.x end)
  local order = {}
  for i, d in ipairs(lights) do order[i] = string.format("%X", d.color) end
  eq(table.concat(order, " "), "FFD400FF FF2E3BFF FFF4F8FF FF2E3BFF FFD400FF", "yellow, red, white, red, yellow")
  for i = 1, 4 do
    ok(math.abs(lights[i].x + lights[i].w - lights[i + 1].x) < 1e-9, "band " .. i .. " ends where the next starts")
  end
  ok(math.abs(lights[1].w - lights[5].w) < 1e-9 and math.abs(lights[2].w - lights[4].w) < 1e-9, "the same both sides")
end)

test("in the top gear the bar stays red at the top instead of blinking: there's nothing to shift to", function()
  local w = H.sim({vmax = 90})  -- a car faster than the gears: 324 km/h
  fake.enter(w.car)
  H.upTo(w, 6)
  local guard = 0
  while w.st.speed < H.T[6] * 1.01 and guard < 60 * 60 do w.step(1, 1) guard = guard + 1 end
  ok(w.st.speed >= H.T[6], "past the top gear's speed: " .. w.kmh())
  local blue, red = 0, 0
  for _ = 1, 60 do
    w.step(1, 1)
    for _, d in ipairs(fake.draws) do
      if d.kind == "rect" and d.color == 0xFFF4F8FF then blue = blue + 1 end
      if d.kind == "rect" and d.color == 0xFF2E3BFF then red = red + 1 end
    end
  end
  eq(blue, 0, "no blinking")
  eq(red, 60, "red every frame")
end)

test("after a shift the gear's number swells a little and settles", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60, 1)
  local function size() return w.text(function(d) return d.text == w.gear() end).size end
  local usual = size()
  w.press("b")
  w.step(1, 1)
  ok(size() > usual * 1.05, "bigger just after: " .. size() / usual)
  w.step(30, 1)
  eq(size(), usual, "back to its size")
end)

test("mph shows on the panel", function()
  local w = H.sim({config = H.with({units = '"mph"'})})
  fake.enter(w.car)
  w.step(60 * 4, 1)
  local unit = false
  for _, l in pairs(fake.layers) do
    for _, d in ipairs(type(l) == "table" and (l.draws or l) or {}) do if d.text == "MPH" then unit = true end end
  end
  ok(unit, "unit")
  eq(w.speed(), math.floor(w.st.speed * 2.23694 + 0.5), "speed in mph")
end)

test("the pause menu gets Circle and Square back, and the cap goes; both return after it", function()
  local w = H.sim()
  fake.enter(w.car)
  for _ = 1, 60 * 3 do fake.game_time = fake.game_time + 16 w.step(1, 1) end
  eq(w.st.hide, 6, "hidden while driving")
  ok(w.st.cap > 0, "capped while driving")
  w.step(20, 0)  -- the game's clock stops: paused
  eq(w.st.hide, 0, "given back in the pause menu")
  eq(w.st.cap, 0, "no cap while paused")
  eq(w.gear(), nil, "no panel over the pause menu")
  for _ = 1, 10 do fake.game_time = fake.game_time + 16 w.step(1, 1) end
  eq(w.st.hide, 6, "hidden again")
  ok(w.gear(), "panel back")
end)

test("a game clock that never moves isn't taken for a pause", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 3, 1)
  eq(w.st.hide, 6, "hidden")
  ok(w.label("LIMITER"), "driving as usual")
end)

test("a pad the game reads another way: after a few shifts with nothing kept, the menu and the log say so", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60 * 3, 1)
  for _ = 1, 4 do w.press("b") w.step(10, 1) end
  fake.event("viceunleashed:buttons", '{"reads":0,"kept":0}')
  w.step(2, 1)
  ok(w.logged("the game reads this pad some other way") and w.logged("System > Runtimes"), "logged")
  ok(w.has("SDL3 is required"), "said on the screen, with what it needs")
  fake.press("F12")
  w.step(2, 1)
  ok(w.label("Car: banshee, PlayStation pad needs SDL3"), "menu says so")
end)

test("no SDL3 at all: said after a few shifts with the pad, never to a keyboard", function()
  for _, pad in ipairs({true, false}) do
    local w = H.sim()
    fake.enter(w.car)
    w.step(5, 1)
    fake.event("viceunleashed:plugin", '{"version":2,"build":"1.5.0","hooked":false}')
    w.step(5, 1)
    local function shifts()
      for _ = 1, 5 do
        if pad then w.press("b") else fake.press("PAGEUP") end
        w.step(10, 1)
      end
    end
    shifts()
    ok(not w.has("SDL3 is required"), "not while the plugin still looks for it")
    fake.now = fake.now + 140000
    w.step(5, 1)
    shifts()
    eq(not not w.has("SDL3 is required"), pad, "said with a pad only")
    fake.reset()
  end
end)

test("a pad whose presses were kept: the menu has no warning about the buttons (the car's line shows)", function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(60, 1)
  fake.event("viceunleashed:buttons", '{"reads":900,"kept":3}')
  w.step(2, 1)
  fake.press("F12")
  w.step(2, 1)
  ok(not w.has("can't be hidden") and not w.has("ViceUnleashed.asi"), "no warning")
  ok(w.label("Car: banshee"), "this car's line in its place")
end)

test("a first hello from before the plugin hooked doesn't leave the menu saying the buttons can't be hidden",
  function()
  local w = H.sim()
  fake.enter(w.car)
  w.step(5, 1)
  fake.event("viceunleashed:plugin", '{"version":2,"build":"1.5.0","hooked":false}')
  w.step(2, 1)
  fake.event("viceunleashed:buttons", '{"reads":9800,"kept":0}')
  w.step(2, 1)
  fake.press("F12")
  w.step(2, 1)
  ok(not w.has("can't be hidden") and not w.has("ViceUnleashed.asi"), "no warning in the menu")
end)

test("same gears on every car: a fast car and a slow one get the same gear speeds", function()
  local function first(vmax)
    local w = H.sim({vmax = vmax})
    fake.enter(w.car)
    w.step(5, 0)
    return w.logged("6 gears, top speeds 64/108/147/182/215/247 km/h")
  end
  ok(first(60), "a slow car: spread over 247 km/h")
  ok(first(88), "a fast car: the same")
end)
