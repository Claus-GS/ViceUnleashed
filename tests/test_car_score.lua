-- The drift score: points while sliding, the multiplier, the grace time and banking, a hit, the setting, the box.
local H = dofile("tests/support/carsim.lua")

-- a slide of `deg` degrees to the right (left with a negative angle) at `speed` m/s, for `secs` seconds (`brake`:
-- with the brake pedal in)
local function slide(w, secs, deg, speed, brake)
  local a = math.rad(deg)
  w.st.travel = {x = math.sin(a), y = math.cos(a)}
  for _ = 1, math.floor(secs * 60) do
    w.st.speed = speed or 20
    w.step(1, 0, brake)
  end
end

local function straight(w, secs)
  w.st.travel = nil
  for _ = 1, math.floor(secs * 60) do
    w.st.speed = 20
    w.step(1, 0)
  end
end

-- the number the box shows for a running chain (the one with a multiplier beside it), or nil
local W  -- the world driven now
local function points()
  local alive
  for _, t in ipairs(W.texts()) do if t.text:match("^x%d$") then alive = true end end
  if not alive then return nil end
  for _, t in ipairs(W.texts()) do
    if t.align == 0 and tonumber(t.text) then return tonumber(t.text) end
  end
end

-- the gear panel is off unless a test asks for it, so that what is drawn is the box alone
local function drive(opts)
  fake.reset()  -- (a test may drive more than one car, one after the other)
  opts = opts or {config = H.with({gear_panel = false})}
  local w = H.sim(opts)
  W = w
  fake.enter(w.car)
  w.step(30, 0)
  return w
end

test("points build while sliding and not while straight", function()
  local w = drive()
  straight(w, 1)
  eq(points(), nil, "nothing on a straight")
  ok(not w.has("x1"), "no multiplier shown")
  slide(w, 2, 30)
  local p = points()
  ok(p and p > 60 and p < 120, "about 40 a second at 30 degrees and 20 m/s: " .. tostring(p))
  ok(w.label("x1"), "multiplier shown")
  slide(w, 1, 30)
  ok(points() > p, "still building")
  straight(w, 0.5)  -- (the car's smoothed direction takes a moment to straighten)
  local before = points()
  straight(w, 0.3)
  eq(points(), before, "no points while the grace runs")
  slide(w, 1, 8)  -- a slide under 12 degrees is no drift
  w.step(100, 0)
  eq(points(), nil, "banked after that, the chain's number is gone")
end)

test("slow and wheels-off slides give nothing", function()
  local w = drive()
  slide(w, 1, 30, 5)
  eq(points(), nil, "too slow")
  w.st.wheels = false
  slide(w, 1, 30)
  eq(points(), nil, "off its wheels")
end)

test("the multiplier rises when the slide changes side, and with time", function()
  local w = drive()
  slide(w, 1, 30)
  ok(w.label("x1"), "x1 at first")
  slide(w, 1, -30)
  ok(w.label("x2"), "x2 after a change of side: " .. tostring(w.has("x")))
  slide(w, 0.2, 30)
  ok(w.label("x3"), "x3 after another change")
  slide(w, 0.2, -30)
  slide(w, 1, 30)
  ok(w.label("x3"), "flicking within 0.4 s counts nothing")
  slide(w, 6, 30)
  ok(w.label("x4"), "time: one for every 5 s of drifting")
  for _ = 1, 6 do slide(w, 1, 30) slide(w, 1, -30) end
  ok(w.label("x9"), "at most 9")
end)

test("the grace time keeps a chain, then banks it with its grade", function()
  local w = drive()
  slide(w, 3, 40)
  straight(w, 0.5)
  local p = points()
  straight(w, 0.3)
  eq(points(), p, "kept through the grace")
  local lines = 0
  for _, d in ipairs(fake.draws) do if d.kind == "rect" and d.h < 0.01 then lines = lines + 1 end end
  eq(lines, 1, "the grace line is drawn")
  slide(w, 1, 40)
  ok(points() > p, "drifting again within the grace continues the chain")
  straight(w, 2)
  eq(points(), nil, "grace over: banked")
  ok(w.has("NICE") or w.has("BEST"), "total shown with its grade or BEST")
  ok(w.has("BEST"), "BEST for the first one")
  straight(w, 3)
  eq(#fake.draws, 0, "gone after 2.5 s")
end)

test("grades by points", function()
  local w = drive()
  for _ = 1, 20 do slide(w, 1, 60) slide(w, 1, -60) end
  straight(w, 1.5)
  ok(w.has("LEGENDARY"), "a long wide drift with changes of side")
  local small = drive()
  slide(small, 2, 30)
  straight(small, 2.2)
  ok(not small.has("NICE") and not small.has("GREAT"), "a small chain has no grade word")
  ok(small.has("BEST"), "but a first best")
end)

test("a twitch under 50 points is dropped silently", function()
  local w = drive()
  slide(w, 0.3, 30)
  straight(w, 1.5)
  eq(#fake.draws, 0, "nothing banked or shown")
  eq(w.store():find("score", 1, true), nil, "nothing stored")
end)

test("a hit loses the chain: a sudden loss of speed with something touched, and the game is asked only then", function()
  local w = drive()
  straight(w, 1)
  slide(w, 2, 30)
  eq(w.st.hitChecks, nil, "not asked while nothing knocks the car")
  w.st.hit = true  -- a kerb, a brush: touched, no speed lost
  slide(w, 0.2, 30)
  ok(points(), "the chain lives through a touch that costs no speed")
  w.st.speed = 12  -- a knock: 8 m/s gone in a frame
  w.step(1, 0)
  w.st.hit = false
  ok(w.st.hitChecks and w.st.hitChecks > 0, "asked on the knock")
  ok(w.label("LOST"), "LOST shows")
  eq(points(), nil, "no number")
  local red
  for _, d in ipairs(W.texts()) do if d.text == "LOST" then red = d.color end end
  eq(red, 0xFF2E3BFF, "in red")
  slide(w, 0.5, 30)
  ok(w.label("LOST"), "no new chain at once")
  straight(w, 2)
  eq(#fake.draws, 0, "gone after 1.5 s")
  eq(w.store():find("score", 1, true), nil, "nothing banked")
end)

test("a spin or reversing loses the chain", function()
  local w = drive()
  slide(w, 2, 30)
  slide(w, 0.5, 160)
  ok(w.label("LOST"), "spun out")
  -- backing up: against the nose with the brake in (at 130 degrees, short of a spin: it is the reversing)
  local v = drive()
  slide(v, 2, 30)
  slide(v, 0.5, 130, 20, 1)
  ok(v.label("LOST"), "reversing")
end)

-- The review of Dec 24: past 107 degrees a slide counted as reversing, so the chain was lost there, short of the 120
-- degrees a slide scores to and the 150 that are a spin.
test("a slide past 107 degrees is a slide still: it scores to 120 degrees, and the chain lives to 150", function()
  local w = drive()
  slide(w, 2, 30)
  local p = points()
  ok(p and p > 0, "(a chain: " .. tostring(p) .. ")")
  slide(w, 1, 115)
  ok(not w.label("LOST"), "115 degrees: not lost")
  ok(points() and points() > p, "and it scores: " .. tostring(points()))
  slide(w, 0.4, 140)  -- (the travel swings round to it through the last scoring degrees)
  p = points()
  slide(w, 0.4, 140)
  ok(not w.label("LOST"), "140 degrees: not lost")
  eq(points(), p, "no points past 120, the chain waiting")
  slide(w, 1, 40)
  ok(points() and points() > p, "back in a slide within the wait: the same chain goes on: " .. tostring(points()))
end)

test("race mode and drift_score = false show nothing", function()
  for _, c in ipairs({H.with({race = true}), H.with({drift_score = false})}) do
    local w = drive({config = c})
    slide(w, 3, 40)
    eq(points(), nil, "no number")
    eq(w.st.hitChecks, nil, "no chain, no native")
    straight(w, 2)
    eq(w.store():find("score", 1, true), nil, "nothing stored")
  end
end)

test("the score shows with the gear panel off, and leaving the car clears the chain", function()
  local w = drive({config = H.with({gear_panel = false})})
  slide(w, 2, 30)
  ok(points(), "shown without the panel")
  w.st.travel = nil
  fake.enter(nil)
  w.step(5, 0)
  fake.enter(w.car)
  w.step(5, 0)
  eq(points(), nil, "chain cleared")
  w.step(200, 0)
  eq(w.store():find("score", 1, true), nil, "and not banked")
end)

test("the best is stored once, when a new best is banked, and survives a reload", function()
  local w = drive()
  slide(w, 4, 40)
  eq(w.store():find("score", 1, true), nil, "not while the chain runs")
  straight(w, 2)
  local best = w.store():match('"best":(%d+)')
  ok(best and tonumber(best) > 50, "stored at the bank: " .. w.store())
  local file = w.store()
  slide(w, 1.5, 30)
  straight(w, 2)
  eq(w.store(), file, "a smaller chain stores nothing")
  fake.reload()
  w.step(30, 0)
  slide(w, 2, 30)
  straight(w, 2)
  ok(not w.has("BEST"), "the old best still stands after a reload")
  eq(w.store():match('"best":(%d+)'), best, "the file kept it")
end)

test("the box stays on screen, above the panel, or below it when hud_y is near 0", function()
  for _, y in ipairs({0.8, 0.5, 0.0, 0.01}) do
    local w = drive({config = H.with({panel_y = y, gear_panel = false})})
    slide(w, 2, 30)
    local n = #fake.draws
    ok(n <= 5, "the box is at most 5 draws: " .. n)
    for _, d in ipairs(fake.draws) do
      if d.kind == "rect" then ok(d.x >= 0 and d.y >= 0 and d.x + d.w <= 1 and d.y + d.h <= 1, "rect on screen") end
      if d.kind == "text" then ok(d.x >= 0 and d.x <= 1 and d.y >= 0 and d.y + d.size <= 1, "text on screen") end
    end
    ok(points(), "shown at hud_y " .. y)
  end
  local w = drive({config = H.CONFIG})
  slide(w, 2, 30)
  local panelTop = 0.80
  local scoreText
  for _, d in ipairs(w.texts()) do if d.text and d.text:match("^x%d") then scoreText = d end end
  ok(scoreText.y + scoreText.size < panelTop, "above the panel at 0.8")
end)

test("a best score in store.json that isn't one (edited by hand) doesn't stop the mod", function()
  local w = H.sim({store = '{"score":5}'})
  fake.enter(w.car)
  slide(w, 2, 25)
  ok(not fake.noted("stopped after an error"), "still running")
  ok(w.gear() ~= nil, "the panel still shows")
end)
