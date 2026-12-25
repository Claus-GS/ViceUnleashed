-- Working the one menu in the tests, on either stand-in world: M(w) gives w its hands.
--   w.menuUp()          is the menu on the screen?
--   w.go("Cars >", ...) from any page to the first one, then into each page named
--   w.click(LABEL)      a click with the mouse on the row that says LABEL. The rows of Vice Shift's and Vice
--                       Wheelie's own menus, which their tests name, are found where they are now (WHERE).
local WHERE = {
  ["Gearing >"] = {"Cars >", "Gear settings >"}, ["Braking >"] = {"Cars >", "Brakes and drifting >"},
  ["Ignition start"] = {"Cars >", "Turn the key to start"}, ["Manual gears"] = {"Cars >", "Manual gears"},
  ["Drift camera settings >"] = {"Camera >", "Drift camera settings >"},
  ["In-car view settings >"] = {"Camera >", "In-car view settings >"},
  ["Reset to config.lua"] = {"Reset all settings", "Sure? Press again"},
}
return function(w)
  local stopped = fake.game_time  -- (a test that runs the game's clock: it runs on while the menu is worked)
  local step = w.step
  local function run(n) for _ = 1, n do
    if fake.game_time ~= stopped then fake.game_time = fake.game_time + 16 end
    step(1, 1)
  end end
  local function label(s)
    for _, d in ipairs(fake.draws) do
      if (d.kind == "text" or d.kind == "text_styled") and d.text == s then return d end
    end
  end
  local function mouse(s)
    local b = label(s)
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
  function w.menuUp() return label("ViceUnleashed") ~= nil end
  function w.key(k, n)
    for _ = 1, n or 1 do fake.key(k, true) run(1) fake.key(k, false) run(1) end
  end
  function w.home()
    for _ = 1, 4 do if not mouse("Back") then break end end
    return label("Cars >") ~= nil
  end
  function w.go(...)
    w.home()
    for _, s in ipairs({...}) do if not mouse(s) then return false end end
    return true
  end
  function w.click(s)
    if s == "In-car view" or s == "Drift camera" then  -- (switches once: the Camera row now)
      if not w.go("Camera >") then return false end
      local on = label("Camera: " .. s) ~= nil
      w.key("LEFT", on and s == "Drift camera" and 1 or on and 1 or 2)
      if not on then w.key("RIGHT", s == "Drift camera" and 1 or 2) end
      return true
    end
    if WHERE[s] and not (label(s) and #WHERE[s] == 1) then return w.go(table.unpack(WHERE[s])) end
    return mouse(s)
  end
end
