-- The wheelie's angle (the menu's "Wheelie angle").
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

for _, kind in ipairs({"motorbike", "quad", "bicycle"}) do
  test("the angle is how high the front rides: " .. kind, function()
    local key = kind == "motorbike" and "balance_point" or "balance_point_" .. kind
    local was = 0
    for _, angle in ipairs({20, 32, 45, 55}) do
      fake.reset()
      local w = up({kind = kind}, {[key] = angle})
      -- (at 60 km/h all along: the green spot goes up with the speed, and the nose with it)
      local function at60() w.st.s = 60 / 3.6 return 0.8 end
      ride(w, 180, at60)
      local _, _, _, nose = ride(w, 120, at60)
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

test("the menu: the angle of what is ridden, and no speed to hold any more", function()
  local w = H.sim({kind = "quad", store = '{"menu":{"wheelie_hold_speed":true,"wheelie_speed":40}}'})
  w.step(30)
  fake.press("F12")
  w.step(5)
  w.go("Bikes >", "Wheelie settings >")
  local rows = table.concat(w.rows(), "|")
  ok(rows:find("Wheelie angle: 30\u{B0}", 1, true), rows)
  ok(not rows:find("medium speed", 1, true) and not rows:find("Wheelie speed", 1, true), rows)
end)

test("a config.lua from 1.6.0 with the medium speed on: nothing is held, and no word about it", function()
  local w = H.sim({config = (H.with({balance_assist = 100}):gsub("(\n%s*)balance_point = ",
    "%1wheelie_hold_speed = true, wheelie_speed = 40,%1balance_point = "))})
  w.step(30)
  ok(not w.logged("unknown setting"))
  w.rollTo(14)
  w.step(400, 1, 0, 0, 1)
  ok(w.speed() * 3.6 > 60, "the rider's speed: " .. w.speed() * 3.6)
  eq(w.st.pacePushes, nil, "\"You balance\": no push along the path")
end)
