-- config.lua and the kept menu values: mistakes fall back safely and are named in ViceHook.log.
local H = dofile("tests/support/carsim.lua")

test("a config.lua with a mistake falls back to the defaults", function()
  local w = H.sim({config = "return { gears = "})
  fake.enter(w.car)
  w.step(2)
  ok(fake.noted("config.lua has a mistake"), "notified")
  ok(w.logged("6 gears"), "defaults")
end)

test("unknown settings, wrong types and wrong choices are named and ignored", function()
  local text = H.with({gear_panel = '"yes"', units = '"knots"'})
  text = text:gsub("return {", "return {\n  gearz = 4,")
  local w = H.sim({config = text})
  w.step(1)
  ok(w.logged("unknown setting gearz"), "unknown")
  ok(w.logged("gear_panel should be a boolean"), "type")
  ok(w.logged("units can't be \"knots\""), "choice")
end)

-- The two-camera chase cam left the mod with 1.6.0 (his word, Dec 23: "get rid of it from the mod and store it"). A
-- config.lua kept from before still has its settings: they are passed over without a word.

test("values out of range are brought into it", function()
  local w = H.sim({config = H.with({gears = 40, shift_time = 3, low_gear_torque = 0.2})})
  fake.enter(w.car)
  w.step(2)
  ok(w.logged("banshee, car (its doors), 10 gears"), "ten at most")
end)

test("a pad button that doesn't exist, or the same one twice, goes back to Circle and Square", function()
  local w = H.sim({config = H.with({pad_up = '"circle"'})})
  w.step(1)
  ok(w.logged("pad_up \"circle\" isn't a pad button name"), "named")
  ok(w.press("b") == nil and w.logged("isn't a pad button name"), "back to Circle")
  fake.reset()
  local s = H.sim({config = H.with({pad_up = '"x"'})})
  s.step(1)
  ok(s.logged("pad_up and pad_down are the same button"), "same")
end)

test("no pad shifting at all, when asked", function()
  local w = H.sim({config = H.with({pad_up = '""', pad_down = '""'})})
  fake.enter(w.car)
  w.step(60 * 4, 1)
  w.press("b")
  eq(w.gear(), "1", "Circle does nothing")
  eq(w.st.hide, 0, "nothing hidden from the game")
end)

test("a key name that doesn't exist is named, and the rest works", function()
  local w = H.sim({config = H.with({key_menu = '"F99"'})})
  fake.enter(w.car)
  w.step(60 * 3, 1)
  ok(w.logged("can't use key F99"), "named")
  ok(w.label("LIMITER"), "still drives")
end)

test("a kept menu value of the wrong type is ignored", function()
  local w = H.sim({store = '{"menu":{"gears":"lots","gear_panel":false}}'})
  fake.enter(w.car)
  w.step(5, 1)
  ok(w.logged("gears should be a number"), "named")
  ok(w.logged("6 gears"), "default gears")
  eq(w.gear(), nil, "but the panel's off, as kept")
end)

test("the 1.2 settings file still loads (its retired lines are only named)", function()
  local old = H.CONFIG:gsub("return {", "return {\n  probe_controls = false,")
  local w = H.sim({config = old})
  fake.enter(w.car)
  w.step(5, 1)
  ok(w.logged("unknown setting probe_controls"), "named")
  ok(w.label("LIMITER") or w.gear(), "drives")
end)

test("a clutch button that's a shift button too is dropped, and a clutch key that isn't a key is named", function()
  local w = H.sim({config = H.with({clutch = true, pad_clutch = '"b"', key_clutch = '"NOTAKEY"'})})
  fake.enter(w.car)
  w.step(5, 0)
  ok(w.logged("pad_clutch is a shift button too: no clutch button"), "the button")
  w.step(60, 1)
  ok(w.st.speed > 3, "no clutch held: " .. w.kmh())
  eq(w.count("key_clutch \"NOTAKEY\" isn't a key name: no clutch key"), 1, "the key, once")
  w.press("b")
  eq(w.gear(), "2", "Circle still shifts")
end)

-- ---- a line of config.lua edited after the menu set that setting (the review's point 4, Dec 24) ----

-- the mod loaded again with the store it left, and CONFIG as the file now
local function again(w, config)
  local kept = w.store()
  fake.reset()
  local w2 = H.sim({config = config, store = kept})
  fake.enter(w2.car)
  w2.step(5, 1)
  return w2
end
local function first(config, store)
  local w = H.sim({config = config, store = store})
  fake.enter(w.car)
  w.step(5, 1)
  return w
end
local OLD = '{"menu":{"gears":8,"gear_panel":false}}'  -- (as an older build kept it: the values alone)

test("a store kept by an older build: the menu's values win as ever, and what the file says is noted beside them",
  function()
  local w = first(H.with({gears = 5}), OLD)
  ok(w.logged("8 gears"), "the menu's eight gears")
  eq(w.gear(), nil, "and its panel off")
  ok(not w.logged("was changed since the menu set it"), "nothing taken for an edit")
  ok(w.store():find('"_file"', 1, true) and w.store():find('"gears":"n:5"', 1, true),
    "the file's five noted: " .. w.store())
  ok(w.store():find('"gears":8', 1, true), "the menu's eight still kept")
  -- and again, the file as it was: the same, and nothing more is written
  local kept = w.store()
  local w2 = again(w, H.with({gears = 5}))
  ok(w2.logged("8 gears") and not w2.logged("was changed since the menu set it"), "the menu's eight again")
  eq(w2.store(), kept, "the store as it was")
end)

test("a line edited after the menu set that setting wins, and the log and a note say so; the other settings keep " ..
  "the menu's values", function()
  local w = first(H.with({gears = 5}), OLD)
  local w2 = again(w, H.with({gears = 7}))
  ok(w2.logged("7 gears"), "the file's seven gears")
  ok(w2.logged("config.lua's gears was changed since the menu set it (it says 7 now, 5 then): the file's value is " ..
    "used, and the menu's (8) is let go"), "logged")
  ok(fake.noted("config.lua's new gears is used"), "and said")
  eq(w2.gear(), nil, "the panel off still: the menu's value for a line that wasn't touched")
  ok(not w2.store():find('"gears"', 1, true), "the menu's gears let go: " .. w2.store())
  ok(w2.store():find('"gear_panel":false', 1, true), "its panel kept")
  -- loaded again: the file's seven, and nothing said twice
  local w3 = again(w2, H.with({gears = 7}))
  ok(w3.logged("7 gears") and not w3.logged("was changed since the menu set it"), "seven again, quietly")
  ok(not fake.noted("config.lua's new"), "no note")
end)

test("a value set in the menu after the edit wins again, until the line is edited once more", function()
  local w = first(H.with({drift_score = false}), nil)
  fake.press("F12")
  w.step(2, 1)
  ok(w.go("Screen and rumble >", "Drift score (cars)"), "Drift score ticked in the menu")
  ok(w.store():find('"drift_score":true', 1, true) and w.store():find('"drift_score":"b:false"', 1, true),
    "kept, with the file's line beside it: " .. w.store())
  -- the file as it was: the menu's
  local w2 = again(w, H.with({drift_score = false}))
  ok(w2.store():find('"drift_score":true', 1, true) and not w2.logged("was changed since"), "the menu's value stays")
  -- the line edited (to what the menu says, even): the file's from here, the menu's let go
  local w3 = again(w2, H.with({drift_score = true}))
  ok(w3.logged("config.lua's drift_score was changed since the menu set it (it says true now, false then)"), "logged")
  ok(not w3.store():find('"drift_score":true', 1, true), "let go: " .. w3.store())
  -- and edited back: the file's again, with nothing of the menu's in the way
  local w4 = again(w3, H.with({drift_score = false}))
  ok(not w4.logged("was changed since"), "nothing to let go")
  fake.press("F12")
  w4.step(2, 1)
  ok(w4.go("Screen and rumble >", "Drift score (cars)"), "(the box is there)")
  ok(w4.store():find('"drift_score":true', 1, true), "off as the file says: a click turns it on: " .. w4.store())
end)

test("a line taken out of the file is an edit too: the default, not the menu's old value; the same number spelt " ..
  "another way is none", function()
  local w = first(H.with({gears = 5}), OLD)
  local w2 = again(w, H.with({gears = "5.0"}))
  ok(w2.logged("8 gears") and not w2.logged("was changed since"), "5.0 for 5: no edit, the menu's eight")
  local gone = H.with({gears = 5}):gsub("\n%s*gears = 5,[^\n]*", "")
  ok(not gone:find("\n%s*gears = "), "(the line is out)")
  local w3 = again(w2, gone)
  ok(w3.logged("config.lua's gears was changed since the menu set it (it says nothing now, 5 then)"), "logged")
  ok(w3.logged("6 gears"), "the default six")
end)

test("the first run of another version takes nothing for an edit: an update's zip brings its own config.lua",
  function()
  local w = first(H.with({gears = 7}),
    '{"menu":{"gears":8,"_file":{"gears":"n:5"},"_version":"1.5.0"}}')
  ok(w.logged("8 gears"), "the menu's eight, though the file says another thing than it did")
  ok(not w.logged("was changed since"), "no edit taken")
  ok(w.store():find('"gears":"n:7"', 1, true) and not w.store():find('"_version":"1.5.0"', 1, true),
    "what the file says now is noted, under this version: " .. w.store())
  -- from here an edit is told
  local w2 = again(w, H.with({gears = 4}))
  ok(w2.logged("4 gears") and w2.logged("it says 4 now, 7 then"), "the next edit wins")
end)
