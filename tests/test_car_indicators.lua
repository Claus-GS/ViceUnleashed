-- The six gear indicators (his pick, Dec 21 7:27 PM): each shows the gear and the speed, stays on screen, and costs
-- a frame few draws (what doesn't change is in layers).
local H = dofile("tests/support/carsim.lua")

local NAMES = {"Sunset", "Analog", "Rev arc", "Minimal", "Retro LCD", "Rally bar"}

for style = 1, 6 do
  test("gear indicator " .. style .. " (" .. NAMES[style] .. "): the gear and speed, on screen, few draws", function()
    fake.reset()
    local w = H.sim({config = H.with({panel_style = style})})
    fake.enter(w.car)
    w.step(60 * 3, 1)
    local kmh = math.floor(w.st.speed * 3.6 + 0.5)
    local texts, got = w.texts(), {}
    for _, d in ipairs(texts) do got[#got + 1] = d.text end
    local all = table.concat(got, " ")
    -- the gear shown is the gearbox's (the log says which), the speed's digits are all there
    local shownGear
    for _, d in ipairs(texts) do if d.text:match("^%d$") and (d.size or 0) >= 0.03 then shownGear = d.text end end
    ok(shownGear ~= nil, "a big gear number: " .. all)
    for ch in tostring(kmh):gmatch("%d") do ok(all:find(ch, 1, true), "speed digit " .. ch .. " of " .. kmh) end
    ok(#fake.draws <= 16, "draws in a frame: " .. #fake.draws)
    for _, d in ipairs(fake.draws) do
      if d.x then ok(d.x >= 0 and d.x <= 1 and d.y >= 0 and d.y <= 1, "on screen: " .. d.kind) end
    end
  end)
end

-- His word (Dec 22, 12:09 AM): "on the gear panel rev arc number 3, the shift number is over the 4,000 RPM bar".
test("Rev arc: none of the scale's numbers is under the gear or the speed", function()
  fake.reset()
  local w = H.sim({config = H.with({panel_style = 3})})
  fake.enter(w.car)
  w.step(60 * 3, 1)
  -- the scale's numbers are in the layer of what doesn't move: 0 to 8, small, once each
  local scale, off = {}, {}
  for _, d in ipairs(fake.draws) do
    if d.kind == "layer" then off[d.layer] = {d.dx or 0, d.dy or 0} end
  end
  for id, layer in pairs(fake.layers) do
    if layer and off[id] then
      for _, d in ipairs(layer) do
        if d.kind == "text" and tostring(d.text):match("^[0-8]$") and (d.size or 1) < 0.02 then
          scale[#scale + 1] = {text = d.text, x = d.x + off[id][1], y = d.y + off[id][2], size = d.size}
        end
      end
    end
  end
  eq(#scale, 9, "the scale's nine numbers")
  -- what moves: the gear (big) and the speed's digits. A letter is about 0.6 of its height wide; x is in screen
  -- widths, y and sizes in screen heights
  local wide = 0.6 * 9 / 16
  local n = 0
  for _, d in ipairs(w.texts()) do
    if type(d.text) == "string" and d.text:match("^%d$") and (d.size or 0) >= 0.015 then
      n = n + 1
      for _, k in ipairs(scale) do
        local apartX = math.abs(d.x - k.x) >= (d.size + k.size) * wide / 2
        local apartY = k.y + k.size <= d.y + d.size * 0.12 or k.y >= d.y + d.size
        ok(apartX or apartY, string.format("the scale's %s (%.4f, %.4f) is clear of \"%s\" (%.4f, %.4f, size %.4f)",
          k.text, k.x, k.y, d.text, d.x, d.y, d.size))
      end
    end
  end
  ok(n >= 2, "the gear and the speed were looked at: " .. n)
end)

test("the gear indicator is picked on the Gear panel row; leftmost is off", function()
  fake.reset()
  local w = H.sim()
  fake.enter(w.car)
  w.step(10, 1)
  fake.press("F12")
  w.step(2, 1)
  ok(w.go("Screen and rumble >"), "its page")
  ok(w.label("Gear panel: Sunset"), "the first row")
  local seen = false
  for _ = 1, 2 do
    if w.has("Gear panel: Sunset") then
      fake.key("RIGHT", true) w.step(1, 1) fake.key("RIGHT", false) w.step(2, 1)
      if w.has("Gear panel: Analog") then seen = true break end
    end
  end
  ok(seen, "right picks the next: " .. w.store())
  ok(w.store():find('"panel_style":2', 1, true), "kept")
end)

-- (found in the rework, Dec 21: with any indicator but the first, each frame the score box showed made every
-- lettering style again, and ViceHook gives a mod 256 of them: after a few frames all lettering went plain)
for _, style in ipairs({1, 3, 6}) do
  test("indicator " .. style .. " with the drift score showing: no lettering style is made twice", function()
    fake.reset()
    local w = H.sim({config = H.with({panel_style = style, drift_score = true})})
    fake.enter(w.car)
    w.step(60, 1)
    local a = math.rad(30)
    w.st.travel = {x = math.sin(a), y = math.cos(a)}
    for _ = 1, 120 do w.st.speed = 20 w.step(1, 0) end
    ok(w.label("x1"), "the score box shows")
    local made = #fake.text_styles
    for _ = 1, 120 do w.st.speed = 20 w.step(1, 0) end
    ok(#fake.text_styles <= made + 2, "styles made in two more seconds of it: " .. (#fake.text_styles - made))
    ok(#fake.text_styles < 60, "styles in all: " .. #fake.text_styles)
  end)
end

test("going through all six indicators and back: each one's layers are its own", function()
  fake.reset()
  local w = H.sim({config = H.with({panel_style = 1})})
  fake.enter(w.car)
  w.step(30, 1)
  local function firstLayer()  -- how much is in the layer a frame draws first (the indicator's still art)
    for _, d in ipairs(fake.draws) do if d.kind == "layer" then return #fake.layers[d.layer] end end
  end
  local sunset, layersBefore = firstLayer(), #fake.layers
  ok(sunset and sunset > 20, "the sunset panel's art is in a layer: " .. tostring(sunset))
  fake.press("F12") w.step(2, 1)
  ok(w.go("Screen and rumble >"), "its page")
  local at  -- (down the rows, trying right on each, until the Gear panel row answers)
  for _ = 1, 2 do
    fake.key("RIGHT", true) w.step(1, 1) fake.key("RIGHT", false) w.step(3, 1)
    if w.has("Gear panel: Analog") then at = true break end
  end
  ok(at, "on the Gear panel row")
  local seen = {}
  for _ = 1, 4 do
    fake.key("RIGHT", true) w.step(1, 1) fake.key("RIGHT", false) w.step(3, 1)
    for _, n in ipairs(NAMES) do if w.has("Gear panel: " .. n) then seen[n] = true end end
    ok(w.gear() ~= nil, "a gear shows")
  end
  ok(seen["Rev arc"] and seen["Minimal"] and seen["Retro LCD"] and seen["Rally bar"], "went through them all")
  for _ = 1, 5 do fake.key("LEFT", true) w.step(1, 1) fake.key("LEFT", false) w.step(3, 1) end
  ok(w.has("Gear panel: Sunset"), "back on the first")
  eq(firstLayer(), sunset, "the sunset panel's own art is in its layer again, not the last indicator's")
  ok(#fake.text_styles < 120, "styles in all: " .. #fake.text_styles)
  local made, freed = #fake.layers - layersBefore, 0
  for i = layersBefore + 1, #fake.layers do if not fake.layers[i] then freed = freed + 1 end end
  -- (a lit layer for each count of lit segments, up to the longest scale's 30, and the shift lights')
  ok(made <= 40 and freed == 0, "layers made going through them all: " .. made .. ", thrown away: " .. freed)
end)

-- His word (Dec 22, 1:40 AM): "the left foot and the clutch things is 2. It's off now. So I want you to rework all
-- of them". Each indicator keeps a place for the status word; here every word is put in every indicator, with the
-- gear at one digit and at two (swollen, as after a shift) and the speed at three digits and four, and measured
-- against all else that is drawn: no lettering under it, nothing that moves across it, all of it on the screen.
-- A stand-in for rally.lua (which can reach the gears' state) holds the indicator in the state asked for.
local HOLD = [[
local G = require("gears")
local S, HAND = G.S, G.HAND
local want = {word = %s, gear = %d, pop = %d, speed = %f}
local common, sunset = HAND.UI.common, HAND.UI.sunset
local function hold()
  S.gear, S.n, S.reversing, S.speed, S.rpm = want.gear, 10, false, want.speed, 0.5
  S.stalled, S.keyOff, S.launching, S.lfb, S.limiting, S.clutchIn, S.flashUntil = false, false, false, false, false,
    false, 0
  local w = want.word
  if w == "REV LIMIT" then S.flashUntil, S.flash = math.huge, "rev"
  elseif w == "ENGINE OFF" then S.stalled, S.keyOff = true, true
  elseif w == "STALLED" then S.stalled = true
  elseif w == "LAUNCH" then S.launching = true
  elseif w == "LEFT FOOT" then S.lfb = true
  elseif w == "LIMITER" then S.limiting = true
  elseif w == "CLUTCH" then S.clutchIn = true end
end
function HAND.UI.common(now)
  hold()
  local c = common(now)
  c.pop = want.pop
  return c
end
function HAND.UI.sunset(now, g)
  hold()
  if want.pop > 0 then S.flashUntil, S.flash, S.flashAt = math.max(S.flashUntil, now + 1), S.flash or "up", now end
  return sunset(now, g)
end
return {frame = function() end, stop = function() end}
]]
local WORDS = {"REV LIMIT", "ENGINE OFF", "STALLED", "LAUNCH", "LEFT FOOT", "LIMITER", "CLUTCH"}
local WIDE = 0.6 * 9 / 16  -- a letter is at most about 0.6 of its height wide; x is in screen widths

-- every lettering of the frame (the layers' too) as a box, and every moving shape's box
local function boxes()
  local texts, shapes = {}, {}
  local function text(d, dx, dy, still)
    local size = d.size
    local wd = #tostring(d.text) * size * WIDE
    local x = d.x + dx - (d.align == 1 and wd / 2 or d.align == 2 and wd or 0)
    texts[#texts + 1] = {text = tostring(d.text), x0 = x, x1 = x + wd, y0 = d.y + dy + size * 0.12,
      y1 = d.y + dy + size, still = still}
  end
  local function styled(d)
    local sty = fake.text_styles[d.style + 1] or {}
    return {text = d.text, x = d.x, y = d.y, size = sty.size, align = sty.align or 0}
  end
  for _, d in ipairs(fake.draws) do
    if d.kind == "layer" and fake.layers[d.layer] then
      for _, l in ipairs(fake.layers[d.layer]) do
        if l.kind == "text" then text(l, d.dx or 0, d.dy or 0, true)
        elseif l.kind == "text_styled" then text(styled(l), d.dx or 0, d.dy or 0, true) end
      end
    elseif d.kind == "text" then text(d, 0, 0)
    elseif d.kind == "text_styled" then text(styled(d), 0, 0)
    elseif d.kind == "poly" then
      local b = {x0 = 1, x1 = 0, y0 = 1, y1 = 0, kind = "poly"}
      for i = 1, #d.points, 2 do
        b.x0, b.x1 = math.min(b.x0, d.points[i]), math.max(b.x1, d.points[i])
        b.y0, b.y1 = math.min(b.y0, d.points[i + 1]), math.max(b.y1, d.points[i + 1])
      end
      shapes[#shapes + 1] = b
    end
  end
  return texts, shapes
end
local function apart(a, b) return a.x1 <= b.x0 or b.x1 <= a.x0 or a.y1 <= b.y0 or b.y1 <= a.y0 end

for style = 1, 6 do
  test("gear indicator " .. style .. " (" .. NAMES[style] .. "): every status word has a place of its own", function()
    local looked = 0
    for _, word in ipairs(WORDS) do
      for _, case in ipairs({{3, 0, 128}, {10, 3, 128}, {10, 0, 1234}, {1, 0, 0}, {5, 3, 61}}) do
        fake.reset()
        fake.files["rally.lua"] = string.format(HOLD, string.format("%q", word), case[1], case[2], case[3] / 3.6)
        local w = H.sim({config = H.with({panel_style = style})})
        fake.enter(w.car)
        w.step(6, 0)
        local texts, shapes = boxes()
        local parts, said = {}, {}
        for part in word:gmatch("%S+") do parts[part] = true end
        for _, t in ipairs(texts) do
          if not t.still and (t.text == word or parts[t.text]) then said[#said + 1] = t end
        end
        local what = string.format("%s, gear %d, %d km/h", word, case[1], case[3])
        ok(#said >= 1, "the word shows: " .. what)
        for _, s in ipairs(said) do
          ok(s.x0 >= 0 and s.x1 <= 1 and s.y0 >= 0 and s.y1 <= 1, "on the screen: " .. what)
          for _, t in ipairs(texts) do
            if t ~= s then
              ok(apart(s, t), string.format("\"%s\" is clear of \"%s\" (%s)", s.text, t.text, what))
              looked = looked + 1
            end
          end
          for _, b in ipairs(shapes) do
            ok(apart(s, b), "nothing that moves crosses \"" .. s.text .. "\" (" .. what .. ")")
          end
        end
        ok(#fake.draws <= 16, "draws in a frame: " .. #fake.draws .. " (" .. what .. ")")
      end
    end
    ok(looked > 100, "letterings measured: " .. looked)
  end)
end

-- the gear and the speed keep clear of each other and of the still lettering too, at their biggest
for style = 1, 6 do
  test("gear indicator " .. style .. " (" .. NAMES[style] .. "): the gear, the speed and the labels don't touch",
  function()
    for _, case in ipairs({{3, 0, 94}, {10, 3, 1234}, {10, 0, 246}, {8, 3, 999}}) do
      fake.reset()
      fake.files["rally.lua"] = string.format(HOLD, "nil", case[1], case[2], case[3] / 3.6)
      local w = H.sim({config = H.with({panel_style = style})})
      fake.enter(w.car)
      w.step(6, 0)
      local texts = boxes()
      local what = string.format("gear %d, %d km/h", case[1], case[3])
      local n = 0
      for i = 1, #texts do
        for j = i + 1, #texts do
          local a, b = texts[i], texts[j]
          -- (the speed's own digits stand side by side by design: a digit is narrower than WIDE allows for)
          local digits = a.text:match("^%d$") and b.text:match("^%d$") and a.y0 == b.y0 and not a.still and not b.still
          if not digits and not (a.still and b.still) then
            ok(apart(a, b), string.format("\"%s\" is clear of \"%s\" (%s)", a.text, b.text, what))
            n = n + 1
          end
        end
      end
      ok(n >= 3, "pairs measured: " .. n)
    end
  end)
end
