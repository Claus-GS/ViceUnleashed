-- Rally: the sums of a rally. Rivals are times, never cars: each rival's time on a stage comes from the stage's
-- reference time, how quick that rival is, the weather and a seed, so the same rally gives the same times however
-- often it is loaded. Points, classifications and the weather forecast are here too. Nothing calls the game.
local M = {}

local floor = math.floor

M.POINTS = {25, 18, 15, 12, 10, 8, 6, 4, 2, 1}   -- for the rally's first ten
M.POWER = {5, 4, 3, 2, 1}                         -- for the first five of the last stage, the power stage
M.RETIRE = 600000      -- ms on top of the stage's fastest time for a stage that was not finished
M.PENALTY = 10000      -- ms: a jump start, a reset to the road

-- The rivals: invented names. pace: their time against the reference on a good day (1 is the reference itself).
M.DRIVERS = {
  {name = "K. Lindqvist", pace = 1.000},
  {name = "T. Okonjo", pace = 1.008},
  {name = "R. Valderrama", pace = 1.015},
  {name = "J. Hartwell", pace = 1.024},
  {name = "M. Saarinen", pace = 1.031},
  {name = "D. Beaumont", pace = 1.042},
  {name = "L. Petrakis", pace = 1.055},
  {name = "S. Dupree", pace = 1.068},
  {name = "A. Castellano", pace = 1.085},
  {name = "B. Whitlock", pace = 1.105},
  {name = "E. Marchetti", pace = 1.130},
}

-- How quick the field is: the quickest rival's time against the stage's reference.
M.LEVELS = {
  {id = "clubman", name = "Clubman", f = 1.10},
  {id = "national", name = "National", f = 1.03},
  {id = "world", name = "World", f = 0.97},
}

-- The weather a stage can be run in: the game's own types, by the names ViceMenu's Weather page gives them.
-- game: the type's name in the game's files. slow: what it does to a rival's time, the road it wets with it; see: what
-- it does without the road, for a stage whose road was picked by itself. rain: it rains.
M.WEATHER = {
  {id = "keep", name = "As it is"},
  {id = "sunny", name = "Sunny", game = "sunny", slow = 1.00},
  {id = "clear", name = "Clear", game = "am_clear", slow = 1.00},
  {id = "highpressure", name = "High pressure", game = "highpressure", slow = 1.00},
  {id = "mixed", name = "Mixed", game = "am_mixed", slow = 1.01, see = 1.01},
  {id = "fog", name = "Fog", game = "fog", slow = 1.03, see = 1.03},
  {id = "heavyfog", name = "Heavy fog", game = "am_fog", slow = 1.06, see = 1.06},
  {id = "rain", name = "Heavy rain", game = "am_heavyrain", slow = 1.08, see = 1.02, rain = true},
  {id = "thunder", name = "Thunderstorm", game = "am_thunder_storm", slow = 1.10, see = 1.03, rain = true},
  {id = "lightning", name = "Lightning", game = "am_thunder_lightning_au", slow = 1.05, see = 1.02},
  {id = "tropical", name = "Tropical storm", game = "am_tropical_storm", slow = 1.13, see = 1.05, rain = true},
  {id = "hurricane", name = "Hurricane", game = "hurricane", slow = 1.18, see = 1.08, rain = true},
}
M.WET_SLOW = 1.08  -- for weather the mod did not choose, when it rains
M.WEATHER_BY_ID = {}
for i, w in ipairs(M.WEATHER) do w.index = i M.WEATHER_BY_ID[w.id] = w end

-- The time of day a stage can be run at: h, m on the game's clock. slow: as the weather's.
M.TIMES = {
  {id = "keep", name = "As it is"},
  {id = "dawn", name = "Dawn", h = 6, m = 15, slow = 1.00},
  {id = "morning", name = "Morning", h = 9, m = 0, slow = 1.00},
  {id = "noon", name = "Noon", h = 12, m = 30, slow = 1.00},
  {id = "afternoon", name = "Afternoon", h = 16, m = 0, slow = 1.00},
  {id = "sunset", name = "Sunset", h = 19, m = 0, slow = 1.00},
  {id = "dusk", name = "Dusk", h = 20, m = 15, slow = 1.01},
  {id = "night", name = "Night", h = 23, m = 30, slow = 1.02},
}
M.TIME_BY_ID = {}
for _, t in ipairs(M.TIMES) do M.TIME_BY_ID[t.id] = t end

-- The state of the road, by itself: any of them under any weather. grip: what the tyres hold of what they do on a dry
-- road; slow: what that does to a rival's time (corners are taken at the root of the grip, straights as ever); rain:
-- how hard it rains before the start to wet the road; key: what its records are kept under, a dry road's having none.
M.ROADS = {
  {id = "keep", name = "As it is"},
  {id = "dry", name = "Dry", key = "", grip = 1.00, slow = 1.00},
  {id = "damp", name = "Damp", key = "~damp", grip = 0.90, slow = 1.03, rain = 0.3},
  {id = "wet", name = "Wet", key = "~wet", grip = 0.80, slow = 1.07, rain = 1.0},
  {id = "soaked", name = "Soaked", key = "~soaked", grip = 0.68, slow = 1.12, rain = 1.0},
}
M.ROAD_BY_ID = {}
for _, r in ipairs(M.ROADS) do M.ROAD_BY_ID[r.id] = r end

-- What a stage's conditions do to a rival's time. WET: it rains, for a stage whose weather and road are the game's.
function M.slow(weather, road, time, wet)
  local w, r, t = M.WEATHER_BY_ID[weather], M.ROAD_BY_ID[road], M.TIME_BY_ID[time]
  local f
  if r and r.slow then f = r.slow * (w and (w.see or w.slow) or 1)
  else f = w and w.slow or wet and M.WET_SLOW or 1 end
  return f * (t and t.slow or 1)
end

-- How often the forecast picks each type, out of 100.
local FORECAST = {
  {"sunny", 26}, {"clear", 20}, {"mixed", 14}, {"fog", 8}, {"heavyfog", 3}, {"rain", 15}, {"thunder", 8},
  {"lightning", 2}, {"tropical", 3}, {"hurricane", 1},
}

-- Random numbers that come out the same for the same seed on every machine: integers only, 0 <= r < 1.
function M.rng(seed)
  local s = (floor(seed) % 2147483646) + 1
  return function()
    s = (s * 48271) % 2147483647
    return (s - 1) / 2147483646
  end
end

-- A seed of its own for each (rally, stage, driver, purpose).
local function mix(seed, a, b, c)
  local h = (seed * 31 + a * 7919 + b * 104729 + (c or 0) * 1299709) % 2147483629
  local r = M.rng(h)
  r() r()
  return r
end

-- The weather of each stage of a rally, as ids: it tends to stay as it is from one stage to the next.
function M.forecast(seed, count)
  local r = mix(seed, 977, 3)
  local out, last = {}, nil
  for i = 1, count do
    if last and r() < 0.5 then
      out[i] = last
    else
      local roll, sum = r() * 100, 0
      out[i] = FORECAST[1][1]
      for _, f in ipairs(FORECAST) do
        sum = sum + f[2]
        if roll < sum then out[i] = f[1] break end
      end
    end
    last = out[i]
  end
  return out
end

-- The time of day of each stage of a rally, as ids: from the morning on, the last stage in the dark.
function M.day(count)
  local out = {}
  for i = 1, count do
    out[i] = M.TIMES[count == 1 and 3 or 3 + floor((i - 1) * (#M.TIMES - 3) / (count - 1) + 0.5)].id
  end
  return out
end

-- The road of each stage of a rally, as ids: another one each time, the dry one as often as not.
function M.roads(seed, count)
  local r = mix(seed, 983, 5)
  local out = {}
  for i = 1, count do
    local roll = r()
    out[i] = roll < 0.4 and "dry" or roll < 0.65 and "damp" or roll < 0.88 and "wet" or "soaked"
  end
  return out
end

-- The rivals' times on one stage, in ms, in the order of M.DRIVERS. ref: the stage's reference in seconds;
-- level: one of M.LEVELS; slow: the conditions' factor (M.slow).
function M.stage_times(seed, index, ref, level, slow)
  local out = {}
  local bad = (slow or 1) > 1.04
  for d, driver in ipairs(M.DRIVERS) do
    local form = 1 + (mix(seed, 0, d, 1)() - 0.5) * 0.016      -- this rally: up to 0.8 % either way
    local r = mix(seed, index, d, 2)
    local noise = 1 + (r() + r() + r() - 1.5) * 0.014          -- this stage: about 1 % either way
    local t = ref * level.f * driver.pace * (slow or 1) * form * noise
    local roll = r()
    if roll < 0.02 then
      t = t + 90 + r() * 240                                    -- a puncture, a long stop
    elseif roll < (bad and 0.12 or 0.07) then
      t = t + 4 + r() * 26                                      -- a spin, an overshoot
    end
    out[d] = floor(t * 1000 + 0.5)
  end
  return out
end

-- The time a stage that was not finished counts as: the fastest rival's and ten minutes.
function M.retired_time(times)
  local best = math.huge
  for _, t in ipairs(times) do if t < best then best = t end end
  return best + M.RETIRE
end

-- A classification: rows {name, time (ms), you} by time, each with its place and its gap to the first.
function M.classify(rows)
  table.sort(rows, function(a, b)
    if a.time ~= b.time then return a.time < b.time end
    return (a.you and 0 or 1) < (b.you and 0 or 1)
  end)
  for i, r in ipairs(rows) do
    r.pos, r.gap = i, r.time - rows[1].time
  end
  return rows
end

-- One stage's classification from the rivals' times and yours.
function M.stage_table(times, yours)
  local rows = {}
  for d, t in ipairs(times) do rows[d] = {name = M.DRIVERS[d].name, time = t, driver = d} end
  rows[#rows + 1] = {name = "You", time = yours, you = true}
  return M.classify(rows)
end

-- The rally's classification after the stages run so far. stages: a list of {times = rivals' ms, yours = ms}.
function M.overall(stages)
  local rows = {}
  for d, driver in ipairs(M.DRIVERS) do rows[d] = {name = driver.name, time = 0, driver = d} end
  local you = {name = "You", time = 0, you = true}
  for _, st in ipairs(stages) do
    for d = 1, #M.DRIVERS do rows[d].time = rows[d].time + st.times[d] end
    you.time = you.time + st.yours
  end
  rows[#rows + 1] = you
  return M.classify(rows)
end

-- The points of a finished rally: by the final classification, and by the last stage's for the power stage.
-- Gives {you = points, [driver index] = points} and the same split in two for the result's lines.
function M.points(stages)
  local got = {you = 0}
  for d = 1, #M.DRIVERS do got[d] = 0 end
  local function give(rows, scale)
    for i, r in ipairs(rows) do
      local p = scale[i]
      if not p then break end
      local key = r.you and "you" or r.driver
      got[key] = got[key] + p
    end
  end
  local final = M.overall(stages)
  give(final, M.POINTS)
  local power
  if #stages > 1 then
    local last = stages[#stages]
    power = M.stage_table(last.times, last.yours)
    give(power, M.POWER)
  end
  return got, final, power
end

-- A championship's table: rows {name, points, you} by points. totals: {you =, [driver index] =}.
function M.table(totals)
  local rows = {}
  for d, driver in ipairs(M.DRIVERS) do rows[d] = {name = driver.name, points = totals[d] or 0, driver = d} end
  rows[#rows + 1] = {name = "You", points = totals.you or 0, you = true}
  table.sort(rows, function(a, b)
    if a.points ~= b.points then return a.points > b.points end
    if a.you ~= b.you then return a.you == true end
    return (a.driver or 0) < (b.driver or 0)
  end)
  for i, r in ipairs(rows) do r.pos = i end
  return rows
end

-- ---- how a time is written -------------------------------------------------------------------------------------

-- 83456 ms as "1:23.456" (places 3), "1:23.4" (places 1).
function M.clock(ms, places)
  ms = floor(ms + 0.5)
  if ms < 0 then ms = 0 end
  places = places or 3
  local unit = places == 3 and 1 or places == 2 and 10 or 100
  local n = ms // unit
  local per = 1000 // unit
  local whole, frac = n // per, n % per
  local m, s = whole // 60, whole % 60
  if places == 3 then return ("%d:%02d.%03d"):format(m, s, frac) end
  if places == 2 then return ("%d:%02d.%02d"):format(m, s, frac) end
  return ("%d:%02d.%d"):format(m, s, frac)
end

-- A gap: +1.234, -0.210 (places 3), +1.2 (places 1); over a minute +1:05.2.
function M.gap(ms, places)
  ms = floor(ms + 0.5)
  local sign = ms < 0 and "-" or "+"
  if ms < 0 then ms = -ms end
  if ms >= 60000 then return sign .. M.clock(ms, places or 3) end
  places = places or 3
  if places == 3 then return ("%s%d.%03d"):format(sign, ms // 1000, ms % 1000) end
  if places == 2 then return ("%s%d.%02d"):format(sign, ms // 1000, (ms % 1000) // 10) end
  return ("%s%d.%d"):format(sign, ms // 1000, (ms % 1000) // 100)
end

return M
