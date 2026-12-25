-- The rally side: a stage. A stage file holds the centre line of a road as it was driven once (a point every 5 m) and
-- what goes with it; this file reads one, makes it ready to run (forwards or backwards), and follows a car along
-- it. Nothing in here calls the game, so the tests run it with plain Lua.
local geom = require("rally_geom")
local notes = require("rally_notes")

local M = {}

local sqrt, floor, pi, abs = math.sqrt, math.floor, math.pi, math.abs

M.FORMAT = 1
M.RUNOFF = 40        -- metres of line left after the finish line of a stage that is not a lap: room to brake
M.MIN_LENGTH = 150   -- metres: a line shorter than this is no stage
M.LOOP_GAP = 25      -- metres: a recording that ends this close to its start is a lap
M.MARGIN = 3         -- metres past half the width before the car counts as off the route
M.CUT = 40           -- metres of line a car may skip at once (a cut corner) and still be on the stage
M.BACK = 50          -- metres behind where it left the route that a car may join it again
M.WIDTH = 14         -- metres, where a file gives none

-- A stage file's text as its table. The file runs with nothing to call, so it can only be data.
function M.parse(text)
  if type(text) ~= "string" or text == "" then return nil, "the file is empty" end
  local f, err = load(text, "=stage", "t", {})
  if not f then return nil, "it isn't Lua (" .. tostring(err) .. ")" end
  local ok, t = pcall(f)
  if not ok then return nil, "it stopped with an error (" .. tostring(t) .. ")" end
  if type(t) ~= "table" then return nil, "it doesn't return a table" end
  return t
end

local function num(v, lo, hi, default)
  if type(v) ~= "number" or v ~= v then return default end
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function rotOf(t)
  if type(t) ~= "table" then return nil end
  local x, y, z = t.x or t[1], t.y or t[2], t.z or t[3]
  if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return nil end
  return {x = x + 0.0, y = y + 0.0, z = z + 0.0}
end

-- What a stage file's table says about itself without making it ready: for the menu's lists.
function M.describe(raw)
  local X, Y = geom.split(raw.line)
  if not X then return nil, Y end
  if #X < 8 then return nil, "the line has only " .. #X .. " points" end
  local S = geom.along(X, Y)
  local total = S[#S]
  if total < M.MIN_LENGTH then return nil, ("the line is only %d m long"):format(floor(total)) end
  local loop = raw.loop == true
  local length
  if loop then
    local gx, gy = X[1] - X[#X], Y[1] - Y[#X]
    local gap = sqrt(gx * gx + gy * gy)
    if gap > 3 * M.LOOP_GAP then
      return nil, ("it is marked as a lap, but its end is %d m from its start"):format(floor(gap))
    end
    length = total + gap
  else
    length = total - M.runoff(total)
  end
  return {
    id = type(raw.id) == "string" and raw.id or nil,
    name = type(raw.name) == "string" and raw.name ~= "" and raw.name or nil,
    length = length, loop = loop, points = #X,
    x = X[1], y = Y[1],
  }
end

-- How much of a line that is not a lap is left for braking after the finish.
function M.runoff(total)
  if total >= 10 * M.RUNOFF then return M.RUNOFF end
  return total * 0.1
end

-- Where the split times are taken, in metres from the start: the file's own, else at thirds (or the half) of the way.
local function splitsFor(list, finish, mirror)
  local out = {}
  if type(list) == "table" then
    for _, s in ipairs(list) do
      if type(s) == "number" then
        if mirror then s = mirror - s end
        if s > 30 and s < finish - 30 then out[#out + 1] = s + 0.0 end
      end
    end
    table.sort(out)
  end
  if #out == 0 and list == nil then
    if finish >= 900 then
      out = {floor(finish / 30 + 0.5) * 10.0, floor(finish * 2 / 30 + 0.5) * 10.0}
    elseif finish >= 400 then
      out = {floor(finish / 20 + 0.5) * 10.0}
    end
  end
  return out
end

-- How the game writes which way a car faces. ViceHook's pages say radians, 0 north, turning left counts up; the
-- stage file says how the car stood at each end of the recording, and the line says which way it drove there, so
-- the rule is checked against both and another one is taken if the documented one does not fit: degrees, turning
-- right counts up, 0 somewhere else. samples: {heading as geom.heading gives it, the game's yaw} each.
local RULES = {}
for _, unit in ipairs({1, 180 / pi}) do
  for _, sign in ipairs({1, -1}) do
    for _, off in ipairs({0, pi / 2, -pi / 2, pi}) do
      RULES[#RULES + 1] = {unit = unit, sign = sign, off = off}
    end
  end
end
function M.yaw_rule(samples)
  for _, r in ipairs(RULES) do
    local fits = true
    for _, sm in ipairs(samples) do
      if abs(geom.wrap(r.sign * sm[1] + r.off - sm[2] / r.unit)) > 0.35 then fits = false break end
    end
    if fits then return r, r == RULES[1] end
  end
  return RULES[1], false, true
end

local function yawOf(rule, heading) return geom.wrap(rule.sign * heading + rule.off) * rule.unit end

-- Which way the line goes at its first point (from = 1) or its last (from = n), over 8 m: a heading.
local function headingAt(X, Y, S, last)
  local n = #X
  if last then
    local j = n - 1
    while j > 1 and S[n] - S[j] < 8 do j = j - 1 end
    return geom.heading(X[n] - X[j], Y[n] - Y[j])
  end
  local j = 2
  while j < n and S[j] < 8 do j = j + 1 end
  return geom.heading(X[j] - X[1], Y[j] - Y[1])
end

-- A rotation turned to face the other way on the same ground.
local function turned(r, rule) return {x = -r.x, y = -r.y, z = geom.wrap(r.z / rule.unit + pi) * rule.unit} end

-- A stage file's table made ready to run. opts.reverse runs it from its other end.
-- Gives the stage, or nil and why it can't be run.
function M.prepare(raw, opts)
  opts = opts or {}
  if type(raw) ~= "table" then return nil, "no stage" end
  local info, why = M.describe(raw)
  if not info then return nil, why end
  local X, Y, Z = geom.split(raw.line)
  X, Y, Z = geom.thin(X, Y, Z, 0.5)
  local n0 = #X
  local reverse = opts.reverse == true
  local loop = info.loop
  -- how the game writes a yaw, from how the car stood at the ends of the recording
  local S0 = geom.along(X, Y)
  local startRot, endRot = rotOf(raw.start_rot), rotOf(raw.end_rot)
  local samples = {}
  if startRot then samples[#samples + 1] = {headingAt(X, Y, S0, false), startRot.z} end
  if endRot and not loop then samples[#samples + 1] = {headingAt(X, Y, S0, true), endRot.z} end
  local rule, documented, unsure = M.yaw_rule(samples)
  if loop then  -- the lap closed: its first point again at its end
    local gx, gy = X[1] - X[n0], Y[1] - Y[n0]
    if gx * gx + gy * gy > 0.25 then
      X[n0 + 1], Y[n0 + 1], Z[n0 + 1] = X[1], Y[1], Z[1]
    end
  end
  if reverse then X, Y, Z = geom.reverse(X, Y, Z) end
  local S = geom.along(X, Y)
  local total = S[#S]
  local finish
  if loop then
    -- the line goes on past the finish, over the start of the lap again, for the run-off
    finish = total
    local k, n = 2, #X
    while k < n and S[k] <= M.RUNOFF do
      local m = #X + 1
      X[m], Y[m], Z[m] = X[k], Y[k], Z[k]
      k = k + 1
    end
    S = geom.along(X, Y)
  else
    finish = total - M.runoff(total)
  end

  local side = reverse and type(raw.reverse) == "table" and raw.reverse or nil
  local width = num(raw.width, 6, 80, M.WIDTH)
  local st = {
    id = info.id or "stage", name = info.name or info.id or "Stage",
    reverse = reverse, loop = loop,
    X = X, Y = Y, Z = Z, S = S, n = #X,
    finish = finish, length = finish, total = S[#S],
    width = width, half = width / 2,
  }
  st.reach2 = (st.half + M.MARGIN) ^ 2
  st.half2 = st.half ^ 2

  if reverse then
    st.splits = splitsFor(side and side.splits or raw.splits, finish, not (side and side.splits) and total or nil)
  else
    st.splits = splitsFor(raw.splits, finish)
  end

  -- the pace notes: the file's own for this direction, else read off the line
  local list = reverse and (side and side.notes) or (not reverse and raw.notes) or nil
  local made
  if type(list) ~= "table" then
    list, made = notes.generate(X, Y, Z, {finish = finish}), true
  end
  st.notes, st.note_warnings = notes.prepare(list, finish, opts.order)
  st.notes_made = made == true

  -- where the dots on the minimap are: the file's checkpoints for this direction, else one every 300 m
  local cps = reverse and (side and side.checkpoints) or (not reverse and raw.checkpoints) or nil
  st.checks = {}
  if type(cps) == "table" then
    for _, s in ipairs(cps) do
      if type(s) == "number" and s > 30 and s < finish - 30 then st.checks[#st.checks + 1] = s + 0.0 end
    end
    table.sort(st.checks)
  else
    for s = 300, finish - 150, 300 do st.checks[#st.checks + 1] = s + 0.0 end
  end

  local ref = reverse and side and side.reference or raw.reference
  st.reference = num(ref, 5, 36000, nil)
  if not st.reference then st.reference, st.reference_made = notes.estimate(X, Y, Z, finish), true end

  -- where the car is put: the line's first point, as the car stood there when the line was recorded if the file
  -- says so, else level and facing along the line
  st.yaw, st.yaw_documented = rule, documented
  local h = headingAt(X, Y, S, false)
  local rot
  if unsure then
    st.rot_warning = "how the car stood at the ends of the recording does not fit the line: it is put down facing " ..
      "along the line by ViceHook's documented rule"
  elseif not reverse then rot = startRot
  elseif loop then rot = startRot and turned(startRot, rule)
  else rot = endRot and turned(endRot, rule) end
  st.start = {x = X[1], y = Y[1], z = Z[1], rot = rot or {x = 0.0, y = 0.0, z = yawOf(rule, h)},
              recorded = rot ~= nil, dx = -math.sin(h), dy = math.cos(h)}
  return st
end

-- ---- following a car ------------------------------------------------------------------------------------------

-- A cursor: where on the stage's line the car is. s: metres from the start; on: whether it is on the route; off:
-- metres driven since it left the route.
function M.cursor()
  return {i = 1, t = 0.0, s = 0.0, on = true, off = 0.0, lat2 = 0.0, scan = 0, joined = false}
end

-- The car is at (px, py): the cursor moves with it. Gives the metres from the start and whether the car is on the
-- route. One step is a handful of sums: the cursor looks only at the piece of line it is on and its neighbours,
-- going on while the car is past the piece's end, back while it is before its start. A car further from the line
-- than the road is wide has left the route: the cursor waits where it left, and every fourth frame the line is
-- searched for it, from 50 m back to as far ahead as a cut corner goes (40 m) plus what it has driven since. So a
-- car that ran wide and comes back is taken up again where it joins, and a short cut that saves more than 40 m of
-- road is never taken up: that car goes back to where it left, or is put back with a penalty.
function M.advance(st, c, px, py)
  local X, Y, S, last = st.X, st.Y, st.S, st.n - 1
  local i, dir = c.i, 0
  local t, ax, ay, dx, dy
  for _ = 1, 24 do
    ax, ay = X[i], Y[i]
    dx, dy = X[i + 1] - ax, Y[i + 1] - ay
    t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
    if t > 1 and i < last and dir >= 0 then
      i, dir = i + 1, 1
    elseif t < 0 and i > 1 and dir <= 0 then
      i, dir = i - 1, -1
    else
      break
    end
  end
  if t < 0 then t = 0.0 elseif t > 1 then t = 1.0 end
  local ex, ey = px - (ax + dx * t), py - (ay + dy * t)
  local lat2 = ex * ex + ey * ey
  if lat2 <= st.reach2 then
    c.i, c.t, c.lat2 = i, t, lat2
    c.s = S[i] + t * (S[i + 1] - S[i])
    if not c.on then c.on, c.off = true, 0.0 end
    c.joined = false
    return c.s, true
  end

  -- off the route
  if c.on then c.on, c.off, c.ox, c.oy, c.scan = false, 0.0, px, py, 0 end
  local mx, my = px - c.ox, py - c.oy
  local moved2 = mx * mx + my * my
  if moved2 > 1 then c.off, c.ox, c.oy = c.off + sqrt(moved2), px, py end
  c.lat2 = lat2
  c.scan = c.scan + 1
  if c.scan % 4 == 0 then
    local at = S[c.i]
    local extra = c.off
    if extra > 1500 then extra = 1500 end
    local ahead, behind = at + M.CUT + extra, at - M.BACK
    local j = c.i
    while j > 1 and S[j] > behind do j = j - 1 end
    local best, bestT, bestLat = nil, 0.0, st.half2
    while j <= last and S[j] <= ahead do
      ax, ay = X[j], Y[j]
      dx, dy = X[j + 1] - ax, Y[j + 1] - ay
      t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
      if t < 0 then t = 0.0 elseif t > 1 then t = 1.0 end
      ex, ey = px - (ax + dx * t), py - (ay + dy * t)
      lat2 = ex * ex + ey * ey
      if lat2 < bestLat then best, bestT, bestLat = j, t, lat2 end
      j = j + 1
    end
    if best then
      c.i, c.t, c.lat2 = best, bestT, bestLat
      c.s = S[best] + bestT * (S[best + 1] - S[best])
      c.on, c.off, c.joined = true, 0.0, true
      return c.s, true
    end
  end
  return c.s, false
end

-- The place on the line s metres from the start, and the rotation of a car that stands level there, facing along it.
function M.place(st, s)
  local X, Y, Z, S = st.X, st.Y, st.Z, st.S
  if s < 0 then s = 0 end
  if s > st.total then s = st.total end
  local i = geom.find(S, s)
  if i >= st.n then i = st.n - 1 end
  local len = S[i + 1] - S[i]
  local t = len > 0 and (s - S[i]) / len or 0
  local dx, dy, dz = X[i + 1] - X[i], Y[i + 1] - Y[i], Z[i + 1] - Z[i]
  return {x = X[i] + dx * t, y = Y[i] + dy * t, z = Z[i] + dz * t},
         {x = 0.0, y = 0.0, z = yawOf(st.yaw, geom.heading(dx, dy))}
end

-- ---- a stage file's text ---------------------------------------------------------------------------------------

local function q(s) return (("%q"):format(tostring(s)):gsub("\\\n", "\\n")) end
local function f1(v) return ("%.1f"):format(v) end
local function f2(v) return ("%.2f"):format(v) end
local function f3(v) return ("%.3f"):format(v) end

local function noteText(nt)
  local parts = {"d = " .. floor(nt.d + 0.5)}
  if nt.len and nt.len >= 1 then parts[#parts + 1] = "len = " .. floor(nt.len + 0.5) end
  for _, w in ipairs(nt) do
    parts[#parts + 1] = type(w) == "number" and tostring(w) or q(w)
  end
  return "{ " .. table.concat(parts, ", ") .. " }"
end

local function notesText(list, indent)
  local out = {}
  for _, nt in ipairs(list) do out[#out + 1] = indent .. noteText(nt) .. "," end
  return table.concat(out, "\n")
end

local function numbers(list)
  local t = {}
  for i, v in ipairs(list) do t[i] = tostring(floor(v + 0.5)) end
  return table.concat(t, ", ")
end

-- The text of a stage file for a recorded line. rec: {id, name, X, Y, Z, start_rot, end_rot, car, driven (seconds),
-- date}. The line is thinned, a lap is noticed, and pace notes, split points and a reference time are worked out
-- from the line for both directions and written in, to be changed by hand. Gives the text and what it holds.
-- A line that does not come from a drive (tools/make-premade.lua) may also give: source (lines of text for the
-- file's head, in place of "Recorded ..."), width, reference and reference_rev (seconds), more(list, stage,
-- reverse), which gives the drafted notes back with its own added, and checks(stage, reverse), which gives where
-- the race's checkpoints are (metres from the start).
function M.compose(rec)
  local X, Y, Z = geom.thin(rec.X, rec.Y, rec.Z, 0.5)
  if #X < 8 then return nil, "the recording is too short" end
  local S = geom.along(X, Y)
  local total = S[#S]
  if total < M.MIN_LENGTH then
    return nil, ("the recording is only %d m long (a stage needs %d m)"):format(floor(total), M.MIN_LENGTH)
  end
  local gx, gy = X[1] - X[#X], Y[1] - Y[#X]
  local loop = total >= 300 and sqrt(gx * gx + gy * gy) <= M.LOOP_GAP

  local width = num(rec.width, 6, 80, M.WIDTH)
  local raw = {id = rec.id, name = rec.name, loop = loop, line = {}, start_rot = rec.start_rot, end_rot = rec.end_rot,
               width = width}
  for i = 1, #X do
    raw.line[i * 3 - 2], raw.line[i * 3 - 1], raw.line[i * 3] = X[i], Y[i], Z[i]
  end
  local fwd, why = M.prepare(raw, {})
  if not fwd then return nil, why end
  local rev = M.prepare(raw, {reverse = true})

  local function drafted(st, reverse)
    local list = notes.generate(st.X, st.Y, st.Z, {finish = st.finish})
    if rec.more then list = rec.more(list, st, reverse) or list end
    return list
  end
  local fwdNotes, revNotes = drafted(fwd, false), rev and drafted(rev, true) or nil
  local fwdChecks = rec.checks and rec.checks(fwd, false) or nil
  local revChecks = rev and rec.checks and rec.checks(rev, true) or nil
  local fwdRef = num(rec.reference, 5, 36000, fwd.reference)
  local revRef = rev and num(rec.reference_rev, 5, 36000, rev.reference) or nil

  local out = {}
  local function add(s) out[#out + 1] = s end
  add("-- ViceUnleashed rally stage: " .. tostring(rec.name))
  if type(rec.source) == "table" then
    for _, l in ipairs(rec.source) do add("-- " .. l) end
    add(("-- %d m, %d points%s."):format(floor(total), #X, loop and ", a lap" or ""))
  else
    add(("-- Recorded%s%s: %d m, %d points%s."):format(rec.date and " " .. rec.date or "",
        rec.car and " in a " .. rec.car or "", floor(total), #X, loop and ", a lap" or ""))
  end
  add("-- The notes, the splits and the reference time below were worked out from the line. Change them as you like:")
  add("-- saving this file loads it again. The words a note can hold are in the README (\"Pace notes\").")
  add("return {")
  add("  format = " .. M.FORMAT .. ",")
  add("  id = " .. q(rec.id) .. ",")
  add("  name = " .. q(rec.name) .. ",")
  add("  loop = " .. tostring(loop) .. ",            -- true: a lap, timed from its start line round to it again")
  if type(rec.source) == "table" then
    add("  premade = true,          -- this line comes with the mod and was not driven by you")
  end
  add("  width = " .. floor(width + 0.5) ..
    ",              -- metres: the road. Half of it and 3 m from the line is off route")
  if rec.start_rot then
    add(("  start_rot = { %s, %s, %s },  -- how the car stood at the start (radians)"):format(
      f3(rec.start_rot.x), f3(rec.start_rot.y), f3(rec.start_rot.z)))
  end
  if rec.end_rot then
    add(("  end_rot = { %s, %s, %s },    -- and at the end, for the stage run backwards"):format(
      f3(rec.end_rot.x), f3(rec.end_rot.y), f3(rec.end_rot.z)))
  end
  if rec.driven then add("  driven = " .. f1(rec.driven) .. ",          -- seconds the recording drive took") end
  add("  reference = " .. f1(fwdRef) .. ",       -- seconds: a quick, clean run. The rivals' times come from it")
  add("  splits = { " .. numbers(fwd.splits) .. " },  -- metres from the start")
  add("  notes = {")
  add(notesText(fwdNotes, "    "))
  add("  },")
  if fwdChecks then
    add("  checkpoints = { " .. numbers(fwdChecks) .. " },  -- metres from the start: the dots on the minimap")
  end
  if rev then
    add("  reverse = {             -- the same road from its other end")
    add("    reference = " .. f1(revRef) .. ",")
    add("    splits = { " .. numbers(rev.splits) .. " },")
    add("    notes = {")
    add(notesText(revNotes, "      "))
    add("    },")
    if revChecks then add("    checkpoints = { " .. numbers(revChecks) .. " },") end
    add("  },")
  end
  add("  line = {")
  local row = {}
  for i = 1, #X do
    row[#row + 1] = f2(X[i]) .. "," .. f2(Y[i]) .. "," .. f2(Z[i])
    if #row == 6 or i == #X then
      add("    " .. table.concat(row, ", ") .. ",")
      row = {}
    end
  end
  add("  },")
  add("}")
  add("")
  return table.concat(out, "\n"), {length = fwd.length, loop = loop, points = #X, notes = #fwdNotes,
                                    reference = fwdRef, checks = fwdChecks and #fwdChecks or nil}
end

return M
