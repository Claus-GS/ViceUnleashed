-- Beside other mods: this menu says it is open and closed, as ViceMenu does; the pad's own names; a ViceHook that
-- can't draw it all; and what a frame costs.
local H = dofile("tests/support/bikesim.lua")
local function state() return fake.mod_vh.exports.state().bike end
-- what another mod that listens believes: is a menu open?
local function believes()
  local open, n = false, 0
  for _, e in ipairs(fake.emitted) do
    if e.name == "menu_opened" then open, n = true, n + 1 elseif e.name == "menu_closed" then open, n = false, n + 1 end
  end
  return open, n
end

test("the menu says when it is open, and closed: once each", function()
  local w = H.sim()
  w.step(30)
  eq(select(2, believes()), 0, "nothing said before it was ever open")
  fake.press("F12")
  w.step(60)
  local open, n = believes()
  ok(open and n == 1, "open, said once")
  fake.press("F12")
  w.step(60)
  open, n = believes()
  ok(not open and n == 2, "closed, said once")
end)

test("Circle shuts the menu and is nobody else's until it is let go", function()
  local w = H.sim()
  w.step(30)
  fake.press("F12")
  w.step(10)
  w.hold("b", true)
  w.step(5)
  ok(not w.menuUp(), "shut")
  ok(believes(), "another mod is still told to keep still")
  ok(w.st.hide & 2 ~= 0, "and the game doesn't get the press")
  w.hold("b", false)
  w.step(3)
  ok(not believes(), "closed once it is up")
  eq(w.st.hide & 2, 0, "the button is the game's again")
end)

test("a game's screen, an error-free unload and a reload of the others leave nobody waiting", function()
  local w = H.sim()
  w.step(30)
  fake.press("F12")
  w.step(5)
  fake.pad_state.start = true
  w.step(2)
  fake.pad_state.start = false
  ok(not believes(), "the pause menu shut it: said at once")
  w.step(200)
  fake.press("F12")
  w.step(5)
  local _, n = believes()
  fake.event("mod_loaded", '{"mod":"another"}')
  w.step(3)
  local open, m = believes()
  ok(open and m == n + 1, "a mod that has just come is told again")
  fake.event("menu_closed", '{}')
  w.step(3)
  ok(believes(), "another menu closing under it: told again")
  for _, f in ipairs(fake.unloadFns) do f() end
  ok(not believes(), "unloaded: closed")
end)

test("while another menu is open its closing is left to it", function()
  local w = H.sim()
  w.step(30)
  fake.event("menu_opened", '{}')  -- (ViceMenu's)
  w.step(2)
  fake.press("F12")
  w.step(5)
  fake.press("F12")
  w.step(5)
  local closed = 0
  for _, e in ipairs(fake.emitted) do if e.name == "menu_closed" then closed = closed + 1 end end
  eq(closed, 0, "not said over the other's head")
end)

test("the buttons have the names on the pad in use", function()
  local function closing(kind)
    fake.reset()
    local w = H.sim({pluginJson = '{"version":2,"build":"1.5.0","hooked":true,"pad":' .. kind .. '}'})
    w.step(30, 1)
    fake.press("F12")
    w.step(5, 0)
    if not w.menuUp() then return "no menu" end
    if w.text(function(d) return d.text == "B" end) then return "B" elseif w.label("Esc") then return "Esc" end
    for _, d in ipairs(fake.draws) do  -- (a PlayStation pad's: a ring, 14 of 720 wide)
      if d.kind == "gradient" and d.line and d.line > 0 and math.abs(d.h - 14 / 720) < 1e-6 then return "Circle" end
    end
  end
  eq(closing(2), "Circle", "PlayStation")
  eq(closing(1), "B", "Xbox")
  eq(closing(3), "B", "another")
  eq(closing(0), "Circle", "not known yet")
  fake.reset()
  local w = H.sim()
  w.st.noPad = true
  w.step(30)
  fake.press("F12")
  w.step(5)
  ok(w.label("Esc") and w.label("Enter"), "on the keyboard its keys")
end)

test("a ViceHook that lacks the round dots gets square ones, and the dial is there", function()
  local w = H.sim({pluginJson = '{"version":2,"build":"1.5.0","hooked":true,"pad":0,"gradient":false,"styled":false}'})
  w.step(30)
  w.rollTo(9)
  for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end
  local rects = 0
  for _, d in ipairs(fake.draws) do
    ok(d.kind ~= "gradient" and d.kind ~= "text_styled", "nothing it can't draw: " .. d.kind)
    if d.kind == "rect" then rects = rects + 1 end
  end
  ok(rects >= 2, "the spot and the needle")
  ok(w.has(" m"), "and the metres")
end)

test("the keyboard's map key and arrow keys clear the screen like the pad's buttons", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(9)
  for _ = 1, 60 do w.step(1, 1, 0, 0, 1) end
  ok(#fake.draws > 0, "the dial is up")
  for _, k in ipairs({"DOWN", "V"}) do
    fake.key(k, true)
    w.step(2, 0.7, 0, 0, 0.5)
    if k == "DOWN" then
      ok(#fake.draws > 0, "a tap on an arrow key hides nothing")
      w.step(12, 0.7, 0, 0, 0.5)
    end
    eq(#fake.draws, 0, k .. ": nothing drawn")
    fake.key(k, false)
    w.step(30, 0.7, 0, 0, 0.5)
  end
end)

-- The cost of a frame, counted in calls into ViceHook and the game: a mod that asks for more each frame costs frames.
test("a frame stays cheap: on foot, switched off, in a car, riding, in a wheelie", function()
  local function cost(w, frames, step)
    local vh, n, saved = fake.mod_vh, 0, {}
    for _, t in ipairs({vh, vh.draw}) do
      for k, f in pairs(t) do
        if type(f) == "function" and k ~= "has" then
          saved[#saved + 1] = {t, k, f}
        end
      end
    end
    for _, s in ipairs(saved) do s[1][s[2]] = function(...) n = n + 1 return s[3](...) end end
    for _ = 1, frames do step(w) end
    for _, s in ipairs(saved) do s[1][s[2]] = s[3] end
    return n / frames
  end
  local function check(what, most, w, step)
    for _ = 1, 60 do step(w) end
    local c = cost(w, 120, step)
    ok(c <= most, string.format("%s: %.1f calls a frame, %d at most", what, c, most))
  end
  local w = H.sim()
  fake.enter(nil)
  check("on foot", 9, w, function() fake.frame(1) end)
  fake.reset()
  check("switched off", 7, H.sim({config = H.with({mod_on = false})}), function(v) v.step(1, 0.5) end)
  fake.reset()
  check("in a car", 26, H.sim({name = "sultan", gameSaysBike = false, doors = 4}), function(v) v.step(1, 0.5) end)
  fake.reset()
  check("riding", 26, H.sim(), function(v) v.step(1, 0.5) end)
  fake.reset()
  w = H.sim({config = H.with({wheelie_difficulty = 1})})
  w.rollTo(9)
  check("a wheelie", 38, w, function(v) v.step(1, 1, 0, 0, 1) end)
  eq(state().wheelie, "wheelie", "it was one")
end)
