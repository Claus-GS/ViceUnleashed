-- More traffic ahead, for cut up. The game takes a lower number of cars from a mod but no higher one (ViceHook's
-- packed-city example), and making new ones stops every mod's frames for as long as the game loads them. So no car is
-- made: the game's own that you have passed, out of sight behind you, are put on the road ahead again, driver and all.
-- The game has as many cars to run as before.
--
-- Left alone: anything a mission or another mod has, parked cars, and police and rescue. A car is only moved from where
-- you can't see it to where you can't make it out yet.
local C = require("core")
local SET = require("settings")
local cfg = SET.cfg

local M = {}

local EVERY = 250              -- ms between two moves at most
local LIST = 1000              -- ms between two looks round
local MIN_SPEED = 15           -- m/s: only on the move
local BEHIND, ROUND = 45, 220  -- metres: a car is taken from this far behind on; how far round is looked
local NEAR, FAR = 130, 210     -- metres along the road that it is put down at
local HOP = 60                 -- metres from one point of the road to the next on the way there
local MOST = 24                -- cars moved ahead at 200 %
local FREE = 14                -- metres of free road a car needs
local STYLE = 0x104087         -- drives like the game's own traffic (ViceHook's DRIVING.md)
local FALLS = 4                -- so many cars fallen through the road end it for this run

local moved = {}               -- [id] = {car, z, at}: the cars put ahead that are still there
local queue = {}               -- cars behind that may be taken
local lookAt, moveAt = -1e9, -1e9
local falls, put, off = 0, 0, false
local outs

local function native(name, ...)
  local ok, r = C.call(name, ...)
  if ok then return r end
end
local function place(e)
  local p = native("ENTITY::GET_ENTITY_COORDS", e, true)
  if type(p) == "table" and type(p.x) == "number" and not (p.x == 0 and p.y == 0) then return p end
end

local OFFICIAL = {"police", "sheriff", "ambul", "fire", "riot", "swat", "fib", "tow"}
local function free(car)
  if vh.entity_owner and vh.entity_owner(car) ~= nil then return nil end
  if native("ENTITY::IS_ENTITY_A_MISSION_ENTITY", car) ~= false then return nil end
  local known, name = pcall(function() return vh.model_name(vh.model_key(car)) end)  -- (it may be gone by now)
  if not known or type(name) ~= "string" then return nil end
  for _, o in ipairs(OFFICIAL) do if name:find(o, 1, true) then return nil end end
  if C.kindOf(name) ~= nil then return nil end  -- (no bikes, boats or aircraft: cars)
  local speed = native("ENTITY::GET_ENTITY_SPEED", car)
  if type(speed) ~= "number" or speed < 3 then return nil end
  local driver = native("VEHICLE::GET_PED_IN_VEHICLE_SEAT", car, -1)
  if not driver or driver == 0 then return nil end
  return driver
end

-- Every second: which of the moved ones are still ahead, and which cars are behind and out of sight
local function lookRound(now, me, at, front)
  local list = vh.nearby("vehicle", at, ROUND)
  queue = {}
  if not list then return end
  for id, m in pairs(moved) do
    local p = place(m.car)
    if p and not m.seen and now - m.at > 1500 then
      m.seen = true
      if p.z < m.z - 6 then  -- (it fell: the ground there wasn't loaded)
        falls = falls + 1
        if falls >= FALLS then
          off = true
          vh.log(string.format("%s: more traffic: %d of %d cars fell through the road: off for this run", C.TAG, falls,
            put))
        end
      end
    end
    if not p or (p.x - at.x) * front.x + (p.y - at.y) * front.y < 0 or
       (p.x - at.x) ^ 2 + (p.y - at.y) ^ 2 > (FAR + 150) ^ 2 then moved[id] = nil end
  end
  for i = #list, 1, -1 do  -- (the farthest first: the last to be missed)
    local car = list[i]
    if car ~= me and #queue < 6 then
      local p = place(car)
      if p and (p.x - at.x) * front.x + (p.y - at.y) * front.y < -BEHIND and not vh.world_to_screen(p) and
         free(car) then
        queue[#queue + 1] = car
      end
    end
  end
end

-- How the game writes a road's heading. ViceHook's pages say radians, and nobody has read one in the game yet; the
-- games before this one wrote degrees. The numbers say which: a turn in radians never goes over 6.3, and in degrees
-- hardly one in fifty stays under it. So the first few are only read, and no car is put down before SURE of them
-- have agreed. A car is given the heading as the game wrote it, whichever it is.
local SURE = 4
local read, degrees = 0, false
local function unit(a)
  read = read + 1
  if not degrees and math.abs(a) > 6.6 then
    degrees = true
    vh.log(C.TAG .. ": more traffic: the game writes a road's heading in degrees")
  end
  return degrees and math.rad(a) or a
end

-- The road at AT: the place, which way it goes and its heading
local function road(at)
  outs = outs or {vh.buffer(16), vh.buffer(16)}
  local p, h = outs[1], outs[2]
  if native("PATHFIND::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING", at, p, h, 1, 3.0, false) ~= true then return nil end
  local raw = h:f32(0)
  if raw ~= raw then return nil end
  local a = unit(raw)
  return {x = p:f32(0), y = p:f32(4), z = p:f32(8)}, -math.sin(a), math.cos(a), raw
end

-- Along the road from AT, the way you go, to a point NEAR to FAR metres on, on either side of it
local function ahead(at, front)
  local dx, dy = front.x, front.y
  local n = math.sqrt(dx * dx + dy * dy)
  if n < 0.1 then return nil end
  dx, dy = dx / n, dy / n
  local want, gone, here = NEAR + math.random() * (FAR - NEAR), 0, {x = at.x, y = at.y, z = at.z}
  while want - gone > HOP do
    local p, rx, ry = road({x = here.x + dx * HOP, y = here.y + dy * HOP, z = here.z})
    if not p then return nil end
    local same = rx * dx + ry * dy
    if math.abs(same) < 0.7 then return nil end  -- (another road, across this one)
    if same < 0 then rx, ry = -rx, -ry end
    here, dx, dy, gone = p, rx, ry, gone + HOP
  end
  local rest, side = want - gone, (math.random() - 0.5) * 30
  local was = degrees
  local p, rx, ry, a = road({x = here.x + dx * rest + dy * side, y = here.y + dy * rest - dx * side, z = here.z})
  if read < SURE or was ~= degrees then return nil end  -- (not sure yet of what was read on the way here)
  if not p or math.abs(rx * dx + ry * dy) < 0.7 then return nil end
  -- (the point is the middle of the road: a lane is to its right)
  return {x = p.x + ry * 2, y = p.y - rx * 2, z = p.z + 0.5}, a
end

local function move(now, at, front, speed)
  local car = table.remove(queue)
  if not car or native("ENTITY::DOES_ENTITY_EXIST", car) ~= true then return end
  local was = place(car)
  if not was or vh.world_to_screen(was) then return end
  local driver = free(car)
  if not driver then return end
  local to, heading = ahead(at, front)
  if not to or (to.x - at.x) ^ 2 + (to.y - at.y) ^ 2 < (NEAR * 0.7) ^ 2 then return end
  if #(vh.nearby("vehicle", to, FREE) or {}) > 0 then return end
  native("ENTITY::SET_ENTITY_COORDS", car, to, false, false, false, false, -1.0)
  native("ENTITY::SET_ENTITY_HEADING", car, heading)
  native("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", car, true, 0, false)
  local go = math.max(12.0, math.min(27.0, speed * 0.6)) + 0.0
  native("VEHICLE::SET_VEHICLE_FORWARD_SPEED", car, go, false)
  -- (its way was planned from where it was)
  native("TASK::TASK_VEHICLE_DRIVE_WANDER", driver, car, go, STYLE, false)
  moved[tostring(car)] = {car = car, z = to.z, at = now}
  put = put + 1
  if put == 1 or put % 50 == 0 then
    vh.log(string.format("%s: more traffic: %d cars put on the road ahead so far, %d fell", C.TAG, put, falls))
  end
  return car
end

local able
function M.can()
  if able == nil then able = vh.has("nearby") and vh.has("world_to_screen") end
  return able and not off
end

-- CAR: yours, at AT with its nose along FRONT, SPEED m/s. Returns a car that was put ahead in this frame
function M.frame(now, car, at, front, speed)
  if cfg.cutup_traffic <= 100 or speed < MIN_SPEED or not M.can() then return end
  if now - lookAt >= LIST then
    lookAt = now
    return lookRound(now, car, at, front)
  end
  if now - moveAt < EVERY or #queue == 0 then return end
  moveAt = now
  local n = 0
  for _ in pairs(moved) do n = n + 1 end
  if n < MOST * (cfg.cutup_traffic - 100) / 100 then return move(now, at, front, speed) end
end

function M.stop() moved, queue, lookAt = {}, {}, -1e9 end
function M.inside()
  return {moved = moved, queue = queue, put = put, falls = falls, off = off, degrees = degrees, read = read}
end

return M
