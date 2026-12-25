-- When a wheelie is over: its length for a moment under where the dial was, and the longest one kept.
local H = dofile("tests/support/bikesim.lua")
local function state() return fake.mod_vh.exports.state().bike end

-- a rider who keeps the needle on the green spot
local function balance(w, frames)
  for _ = 1, frames do
    local s = state()
    local b = s.needle and s.needle - (s.spot or 0)
    if b and s.wheelie == "stoppie" then
      w.step(1, 0, math.max(0, math.min(1, (s.hold or 0.5) - b)), 0, math.max(-1, math.min(1, 3 * b)))
    elseif b then
      w.step(1, math.max(0, math.min(1, (s.hold or 0.6) - b)), b > 0.5 and 1 or 0, 0, math.max(-1, math.min(1, -3 * b)))
    else
      w.step(1, 0.6, 0, 0, 0)
    end
    if not s.wheelie then return end
  end
end
-- A wheelie kept up for so many frames and then put down (the stick forward on a little throttle). Returns its
-- metres as the dial last showed them.
local function wheelie(w, frames)
  if w.speed() < 8 then w.rollTo(8) end
  local guard = 0
  while not (state().wheelie and state().needle) and guard < 150 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  eq(state().wheelie, "wheelie", "up")
  balance(w, frames)
  eq(state().wheelie, "wheelie", "still up after " .. frames .. " frames")
  local metres
  guard = 0
  while state().wheelie and guard < 400 do
    metres = state().distance
    w.step(1, 0.2, 0, 0, -1)
    guard = guard + 1
  end
  eq(state().wheelie, nil, "put down")
  return metres
end
-- back to a slow roll, both wheels down, the line of the last wheelie gone
local function settle(w)
  local guard = 0
  while w.speed() > 6 and guard < 900 do w.step(1, 0, 0.6) guard = guard + 1 end
  w.step(200, 0.2)
end
local function texts()
  local t = {}
  for _, d in ipairs(fake.draws) do
    if d.kind == "text" or d.kind == "text_styled" then t[#t + 1] = d end
  end
  return t
end
local function drawn(s)
  for _, d in ipairs(texts()) do if d.text == s then return d end end
end
local function colour(d)
  if d.kind == "text" then return d.color end
  return fake.text_styles[d.style + 1].color
end

test("a wheelie ridden out shows its length, and the first one is the best", function()
  local w = H.sim()
  w.step(30)
  local metres = wheelie(w, 240)
  local sh = state().shown
  ok(sh and sh.metres, "a length is shown")
  ok(math.abs(sh.metres - metres) <= 1, "the wheelie's own: " .. sh.metres .. " for " .. metres)
  ok(sh.best, "the best so far")
  eq(state().best.wheelie, sh.metres, "and kept as the longest")
  w.step(2, 0.2)
  ok(drawn(sh.metres .. " m"), "drawn: the metres")
  ok(drawn("WHEELIE  NEW BEST"), "and that it is the best")
  ok(not w.store():find('"best"', 1, true), "no file is written while he rides")
  fake.pad_state.start = true
  w.step(1, 0.2)
  fake.pad_state.start = false
  ok(w.store():find('"best":{', 1, true) and w.store():find('"wheelie":' .. sh.metres, 1, true),
    "in store.json: " .. w.store())
end)

test("a shorter one after it shows the length to beat, a longer one is the new best", function()
  local w = H.sim()
  w.step(30)
  wheelie(w, 300)
  local first = state().shown.metres
  settle(w)
  wheelie(w, 90)
  local sh = state().shown
  ok(sh.metres < first, "shorter: " .. sh.metres .. " after " .. first)
  ok(not sh.best, "not the best")
  w.step(2, 0.2)
  ok(drawn("WHEELIE  BEST " .. first .. " m"), "the one to beat is shown")
  eq(state().best.wheelie, first, "the best stays")
  settle(w)
  wheelie(w, 600)
  sh = state().shown
  ok(sh.metres > first and sh.best, "longer: the new best, " .. sh.metres)
  eq(state().best.wheelie, sh.metres)
end)

test("the line goes after a few seconds, and at once when the next wheelie starts", function()
  local w = H.sim()
  w.step(30)
  wheelie(w, 200)
  local m = state().shown.metres
  w.step(60, 0.2)
  ok(drawn(m .. " m"), "there a second later")
  w.step(140, 0.2)
  eq(state().shown, nil, "gone after three seconds and a bit")
  ok(not drawn(m .. " m") and not drawn("WHEELIE  NEW BEST"), "nothing left on the screen")
  -- the next wheelie takes its place at once
  fake.reset()
  w = H.sim()
  w.step(30)
  wheelie(w, 200)
  ok(state().shown, "shown")
  w.step(20, 0.5, 0, 0, 0)
  local guard = 0
  while not state().wheelie and guard < 150 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  eq(state().wheelie, "wheelie", "up again")
  eq(state().shown, nil, "the old line is gone: the dial is back")
end)

test("a nose up for a moment is no wheelie to count: nothing is shown and nothing kept", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(8)
  local guard = 0
  while not state().wheelie and guard < 150 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  eq(state().wheelie, "wheelie", "up")
  w.step(20, 0, 0, 0, -1)  -- and straight down again: a third of a second
  guard = 0
  while state().wheelie and guard < 60 do w.step(1, 0, 0, 0, -1) guard = guard + 1 end
  eq(state().wheelie, nil, "down")
  eq(state().shown, nil, "nothing shown")
  eq(state().best.wheelie, 0, "nothing kept")
  ok(not w.store():find('"best"', 1, true), "nor written")
end)

test("looped out, the wheelie is lost: it says so in red, and nothing counts", function()
  local w = H.sim({store = '{"best":{"wheelie":3,"stoppie":0}}'})
  w.step(30)
  w.rollTo(8)
  local guard = 0
  while not (state().wheelie and state().needle) and guard < 150 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  balance(w, 240)
  ok(state().distance > 20, "a long one: " .. state().distance)
  guard = 0
  while state().wheelie and guard < 300 do w.step(1, 1, 0, 0, 1) guard = guard + 1 end
  ok(w.logged("ended: loop"), "over the back")
  local sh = state().shown
  ok(sh and sh.lost == "LOOPED OUT" and not sh.metres, "lost")
  local d = drawn("LOOPED OUT")
  ok(d, "drawn")
  eq(colour(d), 0xFF3B30FF, "in red")
  eq(state().best.wheelie, 3, "the best is as it was")
  ok(not w.store():find('"wheelie":[1-9]%d'), "nothing longer written: " .. w.store())
end)

test("a stoppie has its own best", function()
  local w = H.sim()
  w.step(30)
  w.rollTo(24)
  local guard = 0
  while not (state().wheelie and state().needle) and guard < 120 do w.step(1, 0, 1, 0, -1) guard = guard + 1 end
  eq(state().wheelie, "stoppie", "a stoppie")
  guard = 0
  while state().wheelie and guard < 400 do balance(w, 1) guard = guard + 1 end
  local sh = state().shown
  ok(sh and sh.metres and sh.metres > 0, "its metres are shown: " .. tostring(sh and sh.metres))
  w.step(2)
  ok(drawn("STOPPIE  NEW BEST"), "as a stoppie's")
  eq(state().best.stoppie, sh.metres, "kept as the longest stoppie")
  eq(state().best.wheelie, 0, "and not as a wheelie")
end)

test("the longest ones are there again after a restart", function()
  local w = H.sim()
  w.step(30)
  wheelie(w, 300)
  local m = state().best.wheelie
  ok(m > 0)
  fake.enter(nil)
  w.step(3)
  fake.restart(true)
  w = H.sim({store = fake.files["store.json"]})
  w.step(30)
  eq(state().best.wheelie, m, "kept")
  wheelie(w, 60)
  w.step(2, 0.2)
  ok(drawn("WHEELIE  BEST " .. m .. " m"), "and the one to beat")
end)

test("a broken store is no trouble: the longest start from nothing", function()
  for _, store in ipairs({'{"best":7}', '{"best":{"wheelie":"far","stoppie":-4}}', '{"best":[]}'}) do
    fake.reset()
    local w = H.sim({store = store})
    w.step(30)
    eq(state().best.wheelie, 0, "wheelie, from " .. store)
    eq(state().best.stoppie, 0, "stoppie, from " .. store)
    ok(not w.logged("stopped after an error"), "and it runs")
  end
end)

test("with 'Show each wheelie's length' off nothing is drawn, and the longest is still kept", function()
  local w = H.sim({config = H.with({wheelie_length = false})})
  w.step(30)
  wheelie(w, 240)
  w.step(2, 0.2)
  for _, d in ipairs(texts()) do
    ok(not d.text:find("BEST", 1, true) and not d.text:find(" m$"), "nothing of it drawn: " .. d.text)
  end
  ok(state().best.wheelie > 0, "kept all the same")
end)

test("the line is small, under where the dial was, on no background: white metres, green for a new best", function()
  local w = H.sim()
  w.step(30)
  wheelie(w, 240)
  w.step(2, 0.2)
  local m = state().shown.metres
  local big, small = drawn(m .. " m"), drawn("WHEELIE  NEW BEST")
  ok(big and small, "both lines")
  eq(colour(big), 0xFFFFFFFF, "the metres in white")
  eq(colour(small), 0x6CF08AFF, "the new best in green")
  for _, d in ipairs({big, small}) do
    ok(math.abs(d.x - 0.61) < 0.001, "centred where the dial is: " .. d.x)
    ok(d.y > 0.58 and d.y < 0.75, "under it: " .. d.y)
    local st = fake.text_styles[d.style + 1]
    eq(st.font, 1, "in Impact")
    ok(st.outline > 0, "outlined, so it reads with no box behind it")
    eq(st.align, 1, "centred")
  end
  ok(fake.text_styles[big.style + 1].size < 0.05, "small: " .. fake.text_styles[big.style + 1].size)
  -- nothing is drawn behind it, and there is no orange anywhere
  for _, d in ipairs(fake.draws) do
    ok(d.kind == "text" or d.kind == "text_styled", "only text on the screen: " .. d.kind)
    ok(colour(d) ~= 0xFFB300FF, "no orange")
  end
  -- a wheelie that isn't the best: the line under the metres is dim
  settle(w)
  wheelie(w, 80)
  w.step(2, 0.2)
  local dim
  for _, d in ipairs(texts()) do if d.text:find("^WHEELIE  BEST ") then dim = d end end
  ok(dim, "the one to beat")
  eq(colour(dim), 0xFFFFFFA0, "in dim white")
end)

test("the mod switched off takes the line off the screen", function()
  local w = H.sim()
  w.step(30)
  wheelie(w, 240)
  w.step(2, 0.2)
  ok(drawn("WHEELIE  NEW BEST"), "shown")
  fake.press("F12")
  w.step(3)
  fake.key("RETURN", true) w.step(1) fake.key("RETURN", false) w.step(1)  -- the top switch
  fake.press("F12")
  w.step(3)
  ok(not drawn("WHEELIE  NEW BEST"), "gone with the mod off")
end)
