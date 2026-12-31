-- Working the one menu in the tests, on either stand-in world: M(w) gives w its hands.
--   w.menuUp()          is the menu on the screen?
--   w.rows()            the menu's texts as they are drawn, a row's value with it ("Gears: Manual")
--   w.go("Cars >", ...) from any page to the first one, then into each page named
--   w.click(LABEL)      a click with the mouse on the row that says LABEL
--   w.power()           the whole mod switched off, or on again: the menu opened for it and shut after
--   w.label(LABEL)      the text on the screen; for a row with a value "Name: value"
-- The tests that came with Vice Shift and Vice Wheelie name the rows of those menus: they are found where they are now
-- (WHERE: the way to one, NOW: what it is called).
local WHERE = {
  ["Gearing >"] = {"Cars >", "Gear settings >"}, ["Braking >"] = {"Cars >", "Brakes and drift >"},
  ["Ignition start"] = {"Cars >", "Starting the car >", "Turn the key to start"}, ["Manual gears"] = {"Cars >", "Gears"},
  ["Drift camera settings >"] = {"Camera >", "Car camera >"},
  ["In-car view settings >"] = {"Camera >", "Car camera >"},
  ["Buttons >"] = {"Options >", "Buttons >"},
  ["Reset all settings"] = {"Options >", "Reset all settings"},
  ["Reset to config.lua"] = {"Options >", "Reset all settings", "Sure? Press again"},
}
local NOW = {["Brakes and drifting"] = "Brakes and drift", ["Screen and rumble"] = "Screen",
  ["Drift score (cars)"] = "Drift score", ["Balance dial (bikes)"] = "Balance dial",
  ["Wheelie length (bikes)"] = "Wheelie length", ["Ignition start"] = "Turn the key to start"}
local function plain(s)
  s = s:gsub(" >$", "")
  if not s:find(": ", 1, true) then s = s:gsub(" %%$", "") end
  return NOW[s] or s
end
return function(w)
  local stopped = fake.game_time  -- (a test that runs the game's clock: it runs on while the menu is worked)
  local step, others = w.step, w.label
  local function run(n) for _ = 1, n do
    if fake.game_time ~= stopped then fake.game_time = fake.game_time + 16 end
    if w.each then w.each() end  -- (what goes on meanwhile)
    step(1, w.hand or 1)
  end end
  -- the menu's own texts: they are in the fonts that come with the mod
  local function texts()
    local t = {}
    for _, d in ipairs(fake.draws) do
      if d.kind == "text" and (d.font or 0) >= 64 then t[#t + 1] = d end
    end
    return t
  end
  local function middle(d) return d.y + 0.65 * d.size end
  local function value(d)
    for _, v in ipairs(texts()) do
      if v ~= d and v.align ~= 0 and math.abs(middle(v) - middle(d)) < 0.002 and v.x > d.x + 0.05 then return v.text end
    end
  end
  -- ROW: not the page's title, which can be the same word
  local function label(s, row)
    s = plain(s)
    local name, val = s:match("^(.-): (.+)$")
    for _, d in ipairs(texts()) do
      if d.text == s and d.align == 0 and not (row and middle(d) < 124 / 720) then return d end
      if name and d.text == name and d.align == 0 and value(d) == val then return d end
    end
  end
  function w.rows()
    local t = {}
    for _, d in ipairs(texts()) do
      if d.align == 0 then
        local v = value(d)
        t[#t + 1] = v and d.text .. ": " .. v or d.text
      end
    end
    return t
  end
  -- the row the cursor is on, its value with it; and the line at the foot
  function w.hot()
    for _, d in ipairs(fake.draws) do
      if (d.kind == "gradient" and d.from or d.color) == 0xD01870FF then
        for _, t in ipairs(texts()) do
          if t.align == 0 and middle(t) > d.y and middle(t) < d.y + d.h then
            local v = value(t)
            return v and t.text .. ": " .. v or t.text
          end
        end
      end
    end
  end
  function w.foot()
    local at
    for _, d in ipairs(fake.draws) do
      if (d.kind == "gradient" and d.from or d.color) == 0x120619FF then at = at or d.y end
    end
    if not at then return nil end
    for _, t in ipairs(texts()) do
      if t.align == 0 and math.abs(middle(t) - at - 19 / 720) < 0.003 then return t.text, t.color end
    end
  end
  function w.label(s) return label(s) or others and others(s) end
  -- the row on the screen: down a long page with the arrow until it shows
  local function seek(s)
    local b = label(s, true)
    if b then return b end
    local first = w.rows()[2]
    for _ = 1, 40 do
      w.key("DOWN")
      b = label(s, true)
      if b then return b end
      if w.rows()[2] ~= first then first = nil elseif first == nil then break end
    end
  end
  w.seek = seek
  local function mouse(s)
    local b = seek(s)
    if not b then return false end
    fake.mouse_state = {x = b.x + 0.01, y = b.y + 0.005, left = false, inside = true}
    run(1)
    fake.mouse_state.left = true
    run(1)
    fake.mouse_state.left = false
    run(3)
    fake.mouse_state = {x = 0.9, y = 0.9}
    run(1)
    return true
  end
  function w.menuUp() return label("Close") ~= nil or label("Back") ~= nil or label("Wait: as it was") ~= nil end
  function w.key(k, n)
    for _ = 1, n or 1 do fake.key(k, true) run(1) fake.key(k, false) run(1) end
  end
  function w.home()
    for _ = 1, 5 do if not mouse("Back") then break end end
    return label("Cars >") ~= nil
  end
  function w.go(...)
    w.home()
    for _, s in ipairs({...}) do
      if s == "Buttons >" and not label(s) then mouse("Options >") end
      if not mouse(s) then return false end
    end
    return true
  end
  function w.power()
    if not w.menuUp() then fake.press("F12") run(3) end
    w.go("Options >")
    mouse("ViceUnleashed")
    fake.press("F12")
    run(3)
  end
  function w.click(s)
    if s == "In-car view" or s == "Drift camera" then  -- (switches once: the row on the car camera's page now)
      if not w.go("Camera >", "Car camera >") then return false end
      -- (the choices in their order: the game's own, drift, in-car. Off is the one before.)
      local want = s == "Drift camera" and "Camera: Drift" or "Camera: In-car"
      if label(want) then w.key("LEFT") else
        for _ = 1, 2 do if not label(want) then w.key("RIGHT") end end
      end
      return true
    end
    if WHERE[s] and not (label(s) and not s:find(">$")) then return w.go(table.unpack(WHERE[s])) end
    return mouse(s)
  end
end
