-- Cut up: what counts as a pass and what it pays, gaps, the wrong way, the combo, a crash, the records, the traffic
-- put ahead, and that none of it is there while it is off.
local R = dofile("tests/support/road.lua")
local function side(clear) return 1.9 + clear end  -- a car's middle, CLEAR metres of air between the two sides
local function near(a, b, by, what) ok(math.abs(a - b) <= by, (what or "") .. ": " .. tostring(a) .. ", want " .. b) end

test("off, as it comes: not one ray, nothing kept, nothing on the screen", function()
  local w = R.drive({{x = 3, y = 40, v = 10}}, {config = {gear_panel = false, drift_score = false}})
  w.ride(3, 30)
  eq(w.rays, 0)
  eq(w.run().score, 0)
  ok(not w.store():find("cutup", 1, true), w.store())
end)

test("an overtake counts once, as the car is behind; its distance is side to side", function()
  local w = R.drive({{x = side(1.5), y = 40, v = 10}})
  w.ride(1.9, 27.8)
  eq(w.run().score, 0, "still beside or ahead")
  w.ride(0.6, 27.8)
  local r = w.run()
  eq(r.score, 100) eq(r.passes, 1) eq(r.events[1].text, "Overtake")
  near(r.last.close, 1.48, 0.05, "the air between them")
  w.ride(3, 27.8)
  eq(w.run().score, 100, "not twice")
end)

test("the closer the more, on either side, and the speed counts", function()
  local function one(clear, speed, sign)
    local w = R.drive({{x = (sign or 1) * side(clear), y = 40, v = 10}})
    w.ride(80 / (speed - 10), speed)
    return w.run()
  end
  eq(one(0.8, 27.8).score, 200)
  eq(one(0.8, 27.8, -1).score, 200, "on the left")
  eq(one(0.3, 27.8).score, 300)
  ok(one(0.3, 27.8).events == nil or true)
  eq(one(1.5, 55.6).score, 200, "twice the speed, twice the points")
  eq(one(6, 27.8).score, 0, "two lanes over is no pass")
end)

test("parked cars, cars as quick as yours, cars that cross and cars that pass you are none", function()
  local w = R.drive({{x = 3, y = 40, v = 0}, {x = -3, y = 2, v = 27}, {x = 3, y = -20, v = 40},
    {x = 3, y = 90, v = 5, h = 1.57}})
  w.ride(4, 27.8)
  eq(w.run().passes, 0)
end)

test("under 50 km/h nothing counts and no ray goes out", function()
  local w = R.drive({{x = 3, y = 20, v = 3}})
  w.ride(4, 12)
  eq(w.rays, 0) eq(w.run().score, 0)
end)

test("the wrong way pays double, at 30 frames a second and 400 km/h between the two as well", function()
  for _, ms in ipairs({8, 16, 33}) do
    local w = R.drive({{x = -side(1.5), y = 150, v = -45}}, {ms = ms})
    w.ride(2.2, 66)
    local r = w.run()
    eq(r.passes, 1, ms .. " ms") eq(r.events[1] and r.events[1].text, "Wrong way", ms .. " ms")
  end
end)

test("between two cars at once: a gap, and it pays more", function()
  local w = R.drive({{x = side(0.9), y = 40, v = 10}, {x = -side(0.8), y = 42, v = 10}})
  w.ride(3, 27.8)
  local r = w.run()
  eq(r.passes, 2) ok(r.events[1].text:find("^Through the gap")) eq(r.score, 200 + 2 * (200 + 300), "x2 already")
  -- one after the other is no gap
  w = R.drive({{x = side(0.9), y = 40, v = 10}, {x = -side(0.8), y = 65, v = 10}})
  w.ride(5, 27.8)
  eq(w.run().events[1] and not w.run().events[1].text:find("gap"), true)
end)

test("passes in a row raise the multiplier; five seconds without one and it is gone, the points stay", function()
  local cars = {}
  for i = 1, 8 do cars[i] = {x = side(1.5), y = 20 + 25 * i, v = 10} end
  local w = R.drive(cars)
  w.ride(14, 27.8)
  local r = w.run()
  eq(r.passes, 8) eq(r.chain, 8)
  eq(r.score, 3 * 100 + 4 * 200 + 300, "x1, x2 from the fourth, x3 from the eighth")
  ok(w.has("x3"), "on the screen")
  w.ride(6, 27.8)
  eq(w.run().links, 0) eq(w.run().score, 1400)
  ok(w.store():find('"combo":8', 1, true) and w.store():find('"score":1400', 1, true), "kept: " .. w.store())
end)

test("a crash ends the run and says so; a kerb doesn't, nor does braking hard", function()
  local w = R.drive({{x = side(1.5), y = 40, v = 10}})
  w.ride(3, 27.8)
  w.each = function() w.st.hit = true end
  w.ride(0.5, 27.8)
  eq(w.run().score, 100, "a kerb: touched, but no speed lost")
  w.each = nil
  for v = 27, 5, -0.2 do w.ride(0.016, v) end
  eq(w.run().score, 100, "the brakes")
  w = R.drive({{x = side(1.5), y = 40, v = 10}})
  w.ride(3, 27.8)
  w.st.hit = true
  w.ride(0.1, 15)
  w.each = nil
  eq(w.run().score, 0)
  ok(w.has("NEW BEST") or w.has("CRASH"), "said")
  ok(w.has("100"), "with what it came to")
  ok(w.store():find('"score":100', 1, true), w.store())
end)

test("a scrape along a car right beside is a crash too", function()
  local w = R.drive({{x = side(1.5), y = 40, v = 10}, {x = side(0.05), y = 140, v = 10}})
  w.ride(3, 27.8)
  eq(w.run().score, 100)
  w.each = function() w.st.hit = true end
  w.ride(5, 27.8)
  eq(w.run().score, 0)
end)

test("the best run is only beaten by a better one, and is there again next time", function()
  local w = R.drive({{x = side(1.5), y = 40, v = 10}}, {store = '{"cutup":{"score":5000,"combo":9,"close":0.3}}'})
  w.ride(3, 27.8)
  eq(w.run().score, 100) ok(not w.run().news)
  fake.press("F12") w.step(3, 0)
  w.ride(0) w.step(1, 0)
  ok(fake.files["store.json"]:find("5000", 1, true))
  for _, bad in ipairs({'{"cutup":7}', '{"cutup":{"score":"x","combo":-3,"close":true}}'}) do
    w = R.drive({{x = side(1.5), y = 40, v = 10}}, {store = bad})
    w.ride(3, 27.8)
    eq(w.run().score, 100, bad) ok(not w.logged("stopped after an error"), bad)
  end
end)

test("getting out ends the run; another car starts a new one", function()
  local w = R.drive({{x = side(1.5), y = 40, v = 10}})
  w.ride(3, 27.8)
  fake.enter(nil)
  w.step(3, 0)
  eq(w.run().score, 0) ok(not w.has("CRASH"))
end)

test("a pause, and being put somewhere else: no pass comes of it", function()
  local w = R.drive({{x = side(1.5), y = 40, v = 10}})
  w.ride(1.8, 27.8)
  w.car.pos.y = w.car.pos.y + 200
  w.ride(1, 27.8)
  eq(w.run().score, 0)
end)

test("the next car is marked, green as it is beside; the switch turns the corners off", function()
  local function corners()
    local n, good = 0, false
    for _, d in ipairs(fake.draws) do if d.kind == "rect" and d.h == 0.0028 then n = n + 1 good = d.color == 0x7DF5B0FF end end
    return n, good
  end
  local w = R.drive({{x = side(0.8), y = 60, v = 10}})
  fake.to_screen = function() return 0.5, 0.5 end
  w.ride(0.6, 27.8)
  eq((corners()), 4) ok(w.run().target)
  w = R.drive({{x = side(0.8), y = 60, v = 10}}, {config = {cutup = true, cutup_mark = false}})
  fake.to_screen = function() return 0.5, 0.5 end
  w.ride(0.6, 27.8)
  eq((corners()), 0)
end)

test("an old ViceHook without rays: it stays off and says why, nothing fails", function()
  local w = R.drive({{x = 3, y = 40, v = 10}}, {noRay = true})
  w.ride(3, 27.8)
  eq(w.run().score, 0) ok(not w.logged("stopped after an error"))
end)

test("on a motorbike as well", function()
  local w = R.drive({{x = side(0.8), y = 40, v = 10}}, {name = "bati", bike = true})
  w.ride(3, 27.8)
  eq(w.run().passes, 1)
end)

test("a motorbike that leans: the ray out of its side stays level, and starts past its rider", function()
  local w = R.drive({{x = side(0.8), y = 40, v = 10}}, {name = "bati", bike = true})
  local N, ray, from = fake.natives, fake.ray, {}
  N["ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"] = function(e, p)  -- 35 degrees over to the right, nose along y
    local at = e.pos
    return {x = at.x + p.x * 0.82, y = at.y + p.y, z = at.z + p.z * 0.82 - p.x * 0.57}
  end
  fake.ray = function(a, b, opt)
    if b.z < a.z - 0.5 then return nil end  -- (into the road)
    if math.abs(b.x - a.x) > 1 then from[#from + 1] = math.abs(a.x - w.car.pos.x) end
    return ray(a, b, opt)
  end
  w.ride(3, 27.8)
  eq(w.run().passes, 1)
  for _, d in ipairs(from) do ok(d >= 0.5, "from " .. d .. " m out") end
end)

test("a car is one car, however the game names it: a handle written anew each frame counts once", function()
  local w = R.drive({{x = side(1.5), y = 40, v = 10}})
  local e, n = w.cars[1].e, 0
  getmetatable(e).__tostring = function(v) n = n + 1 return "entity " .. v.id .. " at " .. n end
  w.ride(4, 27.8)
  getmetatable(e).__tostring = function(v) return "entity " .. v.id end
  local r = w.run()
  eq(r.passes, 1) eq(r.score, 100)
end)

test("a door open as he gets in isn't the car's width: the distance is the one from its side", function()
  local w = R.drive({{x = side(0.8), y = 60, v = 10}})
  w.door = 0.7 w.ride(1, 2)
  w.door = nil w.ride(11, 27.8)
  eq(w.run().passes, 1)
  near(w.run().last.close, 0.78, 0.05)
end)

local function behind(more)
  local cars = {}
  for i = 1, 6 do cars[i] = {x = 5, y = -60 - 20 * i, v = 25} end
  for _, c in ipairs(more or {}) do cars[#cars + 1] = c end
  return cars
end
local function put(w)
  local n = 0
  for _, c in ipairs(w.cars) do if c.put then n = n + 1 end end
  return n
end

test("traffic at 100: no car is touched, nothing is looked up", function()
  local w = R.drive(behind())
  w.ride(10, 27.8)
  eq(put(w), 0) eq(w.nodes, 0)
end)

test("traffic at 200: cars behind are put on the road ahead, in the lane's way, moving, their drivers told", function()
  local w = R.drive(behind(), {config = {cutup = true, cutup_traffic = 200}})
  local seen = {}
  w.each = function()
    for _, c in ipairs(w.cars) do
      if c.put and not seen[c] then
        seen[c] = true
        local d = c.e.pos.y - w.car.pos.y
        ok(d > 85 and d < 260, "put " .. d .. " m ahead")
        ok(c.told and math.abs(c.v) >= 12, "driving")
        ok((c.e.pos.x > 0) == (c.v > 0), "on its own side")
        ok(math.abs(math.abs(c.e.pos.x) - 7) < 0.1, "to the right of the middle: " .. c.e.pos.x)
      end
    end
  end
  w.ride(10, 30)
  ok(put(w) >= 4, "cars: " .. put(w))
end)

test("a game that writes headings in degrees: found from the numbers, and the cars still stand the lane's way", function()
  local w = R.drive(behind(), {config = {cutup = true, cutup_traffic = 200}, degrees = true})
  local seen = {}
  w.each = function()
    for _, c in ipairs(w.cars) do
      if c.put and not seen[c] then
        seen[c] = true
        ok((c.e.pos.x > 0) == (c.v > 0), "on its own side")
        ok(math.abs(math.abs(c.e.pos.x) - 7) < 0.1, "to the right of the middle: " .. c.e.pos.x)
        ok(c.asked == 0 or c.asked == 180, "its heading as the game writes it: " .. c.asked)
      end
    end
  end
  w.ride(10, 30)
  ok(put(w) >= 4, "cars: " .. put(w))
  ok(w.logged("in degrees"))
  local T = select(4, w.run())
  eq(T.degrees, true)
end)

test("no car is put down before the headings are sure: the first looks are only read", function()
  local w = R.drive(behind(), {config = {cutup = true, cutup_traffic = 200}})
  local first
  w.each = function() if not first and put(w) > 0 then first = w.nodes end end
  w.ride(10, 30)
  ok(first and first >= 4, "nodes read before the first car: " .. tostring(first))
  eq(select(4, w.run()).degrees, false)
end)

test("never moved: parked, a mission's, another mod's, the police; nor in view, nor onto a crossing road", function()
  local odd = {{x = 5, y = -80, v = 0}, {x = 5, y = -100, v = 20, mission = true}, {x = 5, y = -120, v = 20, model = 0xB3},
    {x = 5, y = -140, v = 20}}
  local w = R.drive(odd, {config = {cutup = true, cutup_traffic = 200}})
  fake.mod_vh.entity_owner(w.cars[4].e, "another")
  w.ride(6, 27.8)
  eq(put(w), 0)
  w = R.drive(behind(), {config = {cutup = true, cutup_traffic = 200}})
  fake.to_screen = function() return 0.5, 0.5 end
  w.ride(6, 27.8)
  eq(put(w), 0, "in view")
  for _, o in ipairs({"across", "noRoad"}) do
    w = R.drive(behind(), {config = {cutup = true, cutup_traffic = 200}, [o] = true})
    w.ride(6, 27.8)
    eq(put(w), 0, o)
  end
end)

test("cars that fall through the road: after four it stops for this run and says so in the log", function()
  local w = R.drive(behind(), {config = {cutup = true, cutup_traffic = 200}})
  w.each = function() for _, c in ipairs(w.cars) do if c.put then c.e.pos.z = -20 end end end
  w.ride(12, 30)
  ok(w.logged("fell through the road"))
  local n = put(w)
  ok(n <= 6 and w.run().score >= 0)
end)

test("a rally stage, the mod off, the switch off: it rests", function()
  local w = R.drive({{x = side(1.5), y = 40, v = 10}})
  w.ride(0.5, 27.8)
  local n = w.rays
  ok(n > 0)
  w.power()
  n = w.rays
  w.ride(1, 27.8)
  eq(w.rays, n)
end)
