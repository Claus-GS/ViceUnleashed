-- The rally side: the geometry of a stage's centre line, in the plan view (x east, y north, metres). Nothing in here
-- calls the game, so the tests run it with plain Lua.
local M = {}

local sqrt, pi, atan, floor, abs = math.sqrt, math.pi, math.atan, math.floor, math.abs

-- An angle brought into -pi .. pi.
function M.wrap(a) return (a + pi) % (2 * pi) - pi end

-- The heading the game gives an entity that points along (dx, dy): radians, 0 = north, counter-clockwise
-- (ViceHook's wiki: "the heading and rotation of an entity are in radians", and its cookbook's heading arrow).
function M.heading(dx, dy) return atan(-dx, dy) end

-- A stage file's line, {x1, y1, z1, x2, y2, z2, ...}, as three lists. nil and why when it isn't one.
function M.split(flat)
  if type(flat) ~= "table" then return nil, "the line is not a list of numbers" end
  local n = #flat
  if n % 3 ~= 0 then return nil, "the line's numbers don't come in threes (x, y, z)" end
  local X, Y, Z = {}, {}, {}
  for i = 1, n // 3 do
    local x, y, z = flat[i * 3 - 2], flat[i * 3 - 1], flat[i * 3]
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or x ~= x or y ~= y or z ~= z or
       abs(x) > 1e6 or abs(y) > 1e6 or abs(z) > 1e6 then
      return nil, "point " .. i .. " of the line isn't three numbers"
    end
    X[i], Y[i], Z[i] = x + 0.0, y + 0.0, z + 0.0
  end
  return X, Y, Z
end

-- The same line without the points that sit closer than `least` metres to the one kept before them (a car that
-- stood still while it was recorded leaves a heap of them). The last point is always kept.
function M.thin(X, Y, Z, least)
  local n = #X
  local x, y, z = {X[1]}, {Y[1]}, {Z[1]}
  local m, l2 = 1, least * least
  for i = 2, n do
    local dx, dy = X[i] - x[m], Y[i] - y[m]
    if dx * dx + dy * dy >= l2 then
      m = m + 1
      x[m], y[m], z[m] = X[i], Y[i], Z[i]
    elseif i == n and m > 1 then
      x[m], y[m], z[m] = X[i], Y[i], Z[i]  -- the end itself, in place of a point just short of it
    end
  end
  return x, y, z
end

-- The way along the line to each point: S[1] = 0, S[#S] its whole length.
function M.along(X, Y)
  local S = {0.0}
  for i = 2, #X do
    local dx, dy = X[i] - X[i - 1], Y[i] - Y[i - 1]
    S[i] = S[i - 1] + sqrt(dx * dx + dy * dy)
  end
  return S
end

-- The line the other way round.
function M.reverse(X, Y, Z)
  local n = #X
  local x, y, z = {}, {}, {}
  for i = 1, n do x[i], y[i], z[i] = X[n + 1 - i], Y[n + 1 - i], Z[n + 1 - i] end
  return x, y, z
end

-- The line again with a point every `step` metres, from its first point on. What is left over at the end (under a
-- step) is dropped unless `keepEnd`, which adds the last point as it is.
function M.resample(X, Y, Z, step, keepEnd)
  local n = #X
  local x, y, z = {X[1]}, {Y[1]}, {Z[1]}
  local m, need = 1, step
  for i = 2, n do
    local ax, ay, az = X[i - 1], Y[i - 1], Z[i - 1]
    local dx, dy, dz = X[i] - ax, Y[i] - ay, Z[i] - az
    local len = sqrt(dx * dx + dy * dy)
    local at = 0.0
    while len - at >= need do
      at = at + need
      local f = at / len
      m = m + 1
      x[m], y[m], z[m] = ax + dx * f, ay + dy * f, az + dz * f
      need = step
    end
    need = need - (len - at)
  end
  if keepEnd and (x[m] ~= X[n] or y[m] ~= Y[n]) then
    m = m + 1
    x[m], y[m], z[m] = X[n], Y[n], Z[n]
  end
  return x, y, z
end

-- A running mean over `reach` points either side (fewer at the ends).
function M.smooth(V, reach)
  if reach < 1 then return V end
  local n, out = #V, {}
  local sum, lo, hi = 0.0, 1, 0
  for i = 1, n do
    local a, b = i - reach, i + reach
    if a < 1 then a = 1 end
    if b > n then b = n end
    while hi < b do hi = hi + 1 sum = sum + V[hi] end
    while lo < a do sum = sum - V[lo] lo = lo + 1 end
    out[i] = sum / (hi - lo + 1)
  end
  return out
end

-- How the line bends at each point of an evenly spaced line: 1 / radius in 1/m, to the left above 0. The bend is
-- the turn between the chord from `reach` points back and the chord to `reach` points on, so the wobble of a line
-- that was driven by hand (a few decimetres) counts for little; then smoothed over `soft` points either side.
function M.curvature(X, Y, step, reach, soft)
  local n, K = #X, {}
  for i = 1, n do
    local r = reach
    if i - r < 1 then r = i - 1 end
    if i + r > n then r = n - i end
    if r < 1 then
      K[i] = 0.0
    else
      local ax, ay = X[i] - X[i - r], Y[i] - Y[i - r]
      local bx, by = X[i + r] - X[i], Y[i + r] - Y[i]
      -- the angle from the chord behind to the chord ahead
      local turn = atan(ax * by - ay * bx, ax * bx + ay * by)
      K[i] = turn / (r * step)
    end
  end
  return M.smooth(K, soft or 0)
end

-- How steeply the line climbs at each point of an evenly spaced line (rise over run), over `reach` points either
-- side.
function M.slope(Z, step, reach)
  local n, G = #Z, {}
  for i = 1, n do
    local a, b = i - reach, i + reach
    if a < 1 then a = 1 end
    if b > n then b = n end
    G[i] = b > a and (Z[b] - Z[a]) / ((b - a) * step) or 0.0
  end
  return G
end

-- The index of the last point at or before `s` metres along (S from M.along): S[i] <= s < S[i + 1].
function M.find(S, s)
  local lo, hi = 1, #S
  if s <= 0 then return 1 end
  if s >= S[hi] then return hi end
  while hi - lo > 1 do
    local mid = floor((lo + hi) / 2)
    if S[mid] <= s then lo = mid else hi = mid end
  end
  return lo
end

return M
