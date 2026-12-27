-- A stage driven in the stand-in world: D(w) gives w.follow, which carries the car along a stage's own line.
local FILES = {}
do
  local p = io.popen("ls mod/stage-*.lua")
  for f in p:lines() do
    local h = assert(io.open(f, "rb"))
    FILES[f:match("[^/]+$")] = h:read("a")
    h:close()
  end
  p:close()
end
local D = {}
function D.files() for k, v in pairs(FILES) do fake.files[k] = v end end
-- a straight, flat road from (0, 0, Z), HEADING degrees from north, as a recording of the player's own
function D.straight(heading, z)
  local a, t = math.rad(heading), {}
  for d = 0, 2500, 5 do t[#t + 1] = ("%.2f,%.2f,%.2f"):format(math.sin(a) * d, math.cos(a) * d, z) end
  fake.files["stage-custom-1.txt"] = 'return {format = 1, id = "custom-1", name = "Straight", width = 12, line = {' ..
    table.concat(t, ", ") .. "}}"
end
function D.on(w)
  local st, car = w.st, w.car or w.bike
  local N = fake.natives
  N["ENTITY::SET_ENTITY_ROTATION"] = function(e, r)
    e.rot = {x = r.x, y = r.y, z = r.z}
    local a = math.rad(r.z)
    if st.fwd then st.fwd = {x = -math.sin(a), y = math.cos(a)} end
  end
  N["ENTITY::SET_ENTITY_VELOCITY"] = function(_, v) if v.x == 0 and v.y == 0 and st.speed then st.speed = 0 end end
  N["ENTITY::SET_ENTITY_ANGULAR_VELOCITY"] = function() end
  N["MISC::GET_RAIN_LEVEL"] = function() return st.rain or 0 end
  N["MISC::GET_PREV_WEATHER_TYPE_HASH_NAME"] = function() return st.weather or 77 end
  N["MISC::SET_WEATHER_TYPE"] = function(h) st.weather = h end
  N["MISC::CLEAR_WEATHER_TYPE_PERSIST"] = function() st.weatherFree = (st.weatherFree or 0) + 1 end
  N["MISC::SET_RAIN"] = function(v) st.rainSet = v st.rain = v > 0 and v or 0 end
  N["CLOCK::GET_CLOCK_HOURS"] = function() return st.hour or 13 end
  N["CLOCK::GET_CLOCK_MINUTES"] = function() return st.minute or 37 end
  N["CLOCK::SET_CLOCK_TIME"] = function(h, m) st.hour, st.minute = h, m end
  N["CLOCK::PAUSE_CLOCK"] = function(on) st.clockHeld = on end
  fake.game_time = fake.game_time or 1000
  local step = w.step
  -- (the game's clock runs)
  function w.step(n, ...)
    for _ = 1, n or 1 do
      fake.game_time = fake.game_time + 16
      step(1, ...)
    end
  end
  local S = {}
  function w.stage(id)
    local t = dofile("mod/stage-" .. id .. ".lua")
    S.x, S.y, S.z, S.d = {}, {}, {}, {0}
    if t.loop then  -- (a lap: round to its start again, and a little on)
      for i = 1, 60 do t.line[#t.line + 1] = t.line[i] end
    end
    for i = 1, #t.line // 3 do
      S.x[i], S.y[i], S.z[i] = t.line[i * 3 - 2], t.line[i * 3 - 1], t.line[i * 3]
      if i > 1 then S.d[i] = S.d[i - 1] + math.sqrt((S.x[i] - S.x[i - 1]) ^ 2 + (S.y[i] - S.y[i - 1]) ^ 2) end
    end
    S.at, S.i = 0, 1
    return t, S.d[#S.d]
  end
  -- on along the line at V m/s until DONE says so, or its end. SIDE: metres off the line.
  function w.follow(v, done, side, throttle)
    while S.at < S.d[#S.d] - 0.5 do
      S.at = S.at + v * 0.016
      while S.i < #S.d - 1 and S.d[S.i + 1] < S.at do S.i = S.i + 1 end
      local i = S.i
      local len = S.d[i + 1] - S.d[i]
      local f = (S.at - S.d[i]) / len
      local dx, dy = (S.x[i + 1] - S.x[i]) / len, (S.y[i + 1] - S.y[i]) / len
      car.pos = {x = S.x[i] + dx * len * f + dy * (side or 0), y = S.y[i] + dy * len * f - dx * (side or 0),
        z = S.z[i] + (S.z[i + 1] - S.z[i]) * f}
      st.fwd, st.speed = {x = dx, y = dy}, v
      w.step(1, throttle or 0.6)
      if done and done(S.at) then return S.at end
    end
    return S.at
  end
  function w.back(at) S.at = at S.i = 1 end
  function w.stopCar() st.speed = 0 end
  return w
end
return D
