-- The same rides once more with the manual gears on, as the mod comes: the wheelies, the guide, the pushes, the kick
-- and the hop have to come out the same with the gears at the same bike. Left out are the tests of exactly what is on
-- the screen and which buttons are kept: with the gears on, the gear panel and the shift buttons are there as well
-- (tests/test_both.lua has those).
local LEFT_OUT = {"the meter is a small round dial", "until it is kicked over there is no wheelie",
  "one quick stroke of the left stick", "the kick goes from the top to the bottom", "the menu open while the engine",
  "a key can hop too", "R3 is kept from the game only", "as the mod comes only the flick hops"}
local all = test
function test(name, f)  -- luacheck: ignore 121
  for _, s in ipairs(LEFT_OUT) do if name:sub(1, #s) == s then return end end
  all("geared: " .. name, f)
end
GEARED = true
for _, name in ipairs({"wheelie", "guide", "physics", "kick", "walk", "hop"}) do
  dofile("tests/test_bike_" .. name .. ".lua")
end
GEARED, test = nil, all  -- luacheck: ignore 121
