-- What the mod says on ViceHook's event bus while a bike is ridden. (More of it: tests/test_both.lua)
local H = dofile("tests/support/bikesim.lua")
H.onR3()

local function emitted(name)
  local n, last = 0, nil
  for _, e in ipairs(fake.emitted) do if e.name == name then n, last = n + 1, e.json end end
  return n, last
end

test("paused, the mod stops telling the plugin, so the buttons are the game's again", function()
  local w = H.sim()
  w.step(60)
  local n = emitted("viceunleashed:state")
  -- the game's own clock stands still: paused
  local t = fake.game_time
  for _ = 1, 120 do
    fake.pad_state = fake.pad_state or {}
    fake.game_time = t
    fake.frame(1)
  end
  local after = emitted("viceunleashed:state")
  ok(after - n <= 2, "no more than a last word: " .. (after - n))
end)
