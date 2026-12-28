-- The wheelie's angle (the menu's "Wheelie angle") and the medium speed held in one (wheelie_hold_speed).
local H = dofile("tests/support/bikesim.lua")
local function state() return fake.mod_vh.exports.state().bike end

local function up(opts, changes)
  H.DT = (opts.ms or 16) > 20 and 1 / 30 or 1 / 60
  local c = {balance_assist = 100}
  for k, v in pairs(changes or {}) do c[k] = v end
  opts.config = H.with(c)
  local w = H.sim(opts)
  fake.frame_ms = opts.ms or 16
  w.step(30)
  w.rollTo(opts.speed or 14)
  for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end
  eq(state().wheelie, "wheelie", "the front is up")
  return w
end
local function kmh(w) return w.speed() * 3.6 end
-- N frames on the throttle: the mean, least and most of the speed and the mean nose
local function ride(w, n, throttle, ly)
  local sum, least, most, nose = 0, 1e9, 0, 0
  for i = 1, n do
    w.step(1, type(throttle) == "function" and throttle(i) or throttle, 0, 0, ly or 1)
    local v = kmh(w)
    sum, least, most, nose = sum + v, math.min(least, v), math.max(most, v), nose + w.pitch()
  end
  return sum / n, least, most, nose / n
end

test("as it comes nothing is held: no push along the path, and the wheelie gathers speed", function()
  local w = up({})
  local before = kmh(w)
  ride(w, 180, 1)
  eq(w.st.pacePushes, nil)
  eq(state().pace, nil)
  ok(kmh(w) > before + 5, before .. " to " .. kmh(w))
end)

for _, kind in ipairs({"motorbike", "quad", "bicycle"}) do
  for _, ms in ipairs({16, 33}) do
    test("held at its speed on any throttle: " .. kind .. ", " .. ms .. " ms", function()
      for _, want in ipairs({40, 60, 80}) do
        for _, from in ipairs({7, 14, 25}) do
          fake.reset()
          local w = up({kind = kind, speed = from, ms = ms}, {wheelie_hold_speed = true, wheelie_speed = want})
          local fps = ms > 20 and 30 or 60
          ride(w, 8 * fps, 0.8)
          local mean, least, most = ride(w, 2 * fps, 1)
          local what = want .. " from " .. from .. ": "
          eq(state().wheelie, "wheelie", what .. "still up")
          ok(math.abs(mean - want) < 3 and most - least < 5, what .. mean .. ", " .. least .. " to " .. most)
          ok(not w.st.badPush and w.st.mostPace <= 0.41, what .. "gentle: " .. w.st.mostPace)
        end
      end
    end)
  end
end

test("held too on a throttle worked in bursts, as it is ridden", function()
  local w = up({}, {wheelie_hold_speed = true})
  local burst = function(i) return i % 40 < 24 and 1 or 0 end
  ride(w, 360, burst)
  local mean, least, most = ride(w, 240, burst)
  ok(math.abs(mean - 60) < 5 and most - least < 12, mean .. ", " .. least .. " to " .. most)
end)

test("faster than that, it comes down to it gently", function()
  local w = up({speed = 28}, {wheelie_hold_speed = true})
  local hardest, was = 0, kmh(w)
  for _ = 1, 240 do
    w.step(1, 0.8, 0, 0, 1)
    hardest = math.max(hardest, (was - kmh(w)) / 3.6 * 60)
    was = kmh(w)
  end
  ok(hardest < 9, "slowed by at most " .. hardest .. " m/s2")
end)

test("the brake still slows it, and nothing pushes on against it", function()
  local w = up({}, {wheelie_hold_speed = true})
  ride(w, 240, 0.8)
  local at = kmh(w)
  for _ = 1, 25 do w.step(1, 0, 0.5, 0, 1) end
  ok(kmh(w) < at - 5, at .. " to " .. kmh(w))
end)

test("on all wheels, in the air and in a stoppie the speed is the rider's", function()
  local w = H.sim({config = H.with({wheelie_hold_speed = true, balance_assist = 100})})
  w.step(30)
  w.rollTo(25)
  w.step(120, 1)
  eq(w.st.pacePushes, nil, "riding")
  w.launch(8)
  while w.st.air do w.step(1, 1, 0, 0, 1) end
  eq(w.st.pacePushes, nil, "in the air")
  local seen
  for _ = 1, 60 do
    w.step(1, 0, 0.9, 0, -1)
    seen = seen or state().wheelie
  end
  eq(seen, "stoppie")
  eq(w.st.pacePushes, nil, "in a stoppie")
end)

test("pushes the game doesn't take as meant are rested, and the log says so", function()
  local w = up({speed = 22, paceGain = -0.3}, {wheelie_hold_speed = true, wheelie_speed = 40})
  for _ = 1, 600 do w.step(1, 1, 0, 0, 1) end
  ok(w.logged("the medium speed isn't held"))
end)

test("the wheelie's line in the log says how the speed was held", function()
  local w = up({}, {wheelie_hold_speed = true})
  ride(w, 300, 0.8)
  local guard = 0
  while state().wheelie and guard < 400 do w.step(1, 0, 0, 0, -1) guard = guard + 1 end
  ok(w.logged(", asked for 60 km/h: "))
end)

for _, kind in ipairs({"motorbike", "quad", "bicycle"}) do
  test("the angle is how high the front rides: " .. kind, function()
    local key = kind == "motorbike" and "balance_point" or "balance_point_" .. kind
    local was = 0
    for _, angle in ipairs({20, 32, 45, 55}) do
      fake.reset()
      local w = up({kind = kind}, {[key] = angle, wheelie_hold_speed = true})
      ride(w, 180, 0.8)
      local _, _, _, nose = ride(w, 120, 0.8)
      eq(state().wheelie, "wheelie", angle .. " degrees: still up")
      ok(nose > was + 5 and math.abs(nose - angle) < 8, angle .. " degrees: the nose at " .. nose)
      ok(not w.st.badPush)
      was = nose
    end
  end)
end

test("at any angle the start assist brings it up, a shut throttle lets it down and too much loops it", function()
  for _, angle in ipairs({20, 60}) do
    for _, level in ipairs({1, 7, 10}) do
      fake.reset()
      H.DT = 1 / 60
      local w = H.sim({config = H.with({balance_point = angle, wheelie_difficulty = level})})
      w.step(30)
      w.rollTo(12)
      local what = angle .. " degrees, difficulty " .. level .. ": "
      local guard = 0
      while not state().needle and guard < 240 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
      ok(state().needle, what .. "up")
      guard = 0
      while state().wheelie and guard < 400 do w.step(1, 0, 0, 0, -0.5) guard = guard + 1 end
      eq(state().wheelie, nil, what .. "down")
      ok(not w.st.looped, what .. "and not over")
    end
  end
end)

test("the menu: the angle of what is ridden, the switch, and its speed only with it on, in mph too", function()
  local w = H.sim({kind = "quad"})
  w.step(30)
  fake.press("F12")
  w.step(5)
  w.go("Bikes >", "Wheelie settings >")
  local rows = table.concat(w.rows(), "|")
  ok(rows:find("Wheelie angle: 30\u{B0}", 1, true), rows)
  ok(rows:find("Hold a medium speed", 1, true) and not rows:find("Wheelie speed", 1, true), rows)
  w.click("Hold a medium speed")
  w.step(3)
  rows = table.concat(w.rows(), "|")
  ok(rows:find("Wheelie speed: 60 km/h", 1, true), rows)
  ok(w.store():find('"wheelie_hold_speed":true', 1, true), "kept")
  fake.reset()
  w = H.sim({config = H.with({units = '"mph"', wheelie_hold_speed = true})})
  w.step(30)
  fake.press("F12")
  w.step(5)
  w.go("Bikes >", "Wheelie settings >")
  rows = table.concat(w.rows(), "|")
  ok(rows:find("Wheelie angle: 32\u{B0}", 1, true) and rows:find("Wheelie speed: 37 mph", 1, true), rows)
end)

test("holding the speed costs one call a frame at most", function()
  local function calls(on)
    fake.reset()
    local w = up({}, {wheelie_hold_speed = on})
    ride(w, 240, 1)
    local n, real = 0, {}
    for k, f in pairs(fake.natives) do
      if type(f) == "function" then real[k] = f fake.natives[k] = function(...) n = n + 1 return f(...) end end
    end
    ride(w, 120, 1)
    for k, f in pairs(real) do fake.natives[k] = f end
    return n / 120
  end
  local off, on = calls(false), calls(true)
  ok(on <= off + 1.01, off .. " to " .. on)
end)
