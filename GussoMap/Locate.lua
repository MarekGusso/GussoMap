-- Gusso Map: where you are inside a dungeon or raid. The game tells addons nothing of it there, but its
-- navigation still says how far you are from what it guides you to. So flight masters, whose spots are
-- known (DungeonFrames.lua), are guided to in turn, a moment each, the nearest one each way round the
-- dungeon; every distance read goes into a Kalman filter (where you are, your height, which way and how
-- fast you go) at once, and so does the game's word on your speed (GetUnitSpeed: standing still, or how
-- fast you run). Found in under a second, then many times a second.
-- It runs while the dungeon's map is open - or, followed all the time (the setting: L.follow, Dungeon.lua),
-- from the moment you're in the dungeon till you leave it, the map closed too: what the game guided you to
-- is put aside and its guide on the screen hidden, both back as the map closes (as you leave). Guided to
-- something else meanwhile (by you, or another addon), it stops measuring and leaves that be; followed, that's
-- put aside too a moment later, till you leave (Sight.lua). The place found is kept a while, for the next opening -
-- and, while you stay in the dungeon, where you were found last with how far you've gone since (L.lastPlace):
-- the map opening again shows it at once, and you're found from there.
-- Flight masters the game won't guide to from there are dropped, and remembered.
-- Since Forever 1.60.1 (build 71309) the game gives no distance inside: then it goes by sight (Sight.lua: where
-- the navigation's marker stands on the screen), from then on - in that build of the game, remembered: by
-- sight at once the next time, no flight master tried for a distance first.
--   Locate.start(key, frames, continent, zmid, zspan) -> started (zmid, zspan: the dungeon's height, when
--   it's known, and how far from it you may be);  Locate.stop();  Locate.get(now) -> x, y, z, facing
--   (yards: x north, y west; facing as GetPlayerFacing's, nil while it isn't known) | nil (not found);
--   Locate.state: "off", "finding", "found", "paused" (the game guides you elsewhere), "none" (no flight
--   master answers)
--   Locate.note(key, x, y, z) (found there: kept);  Locate.lastPlace(key, now, any) -> place { x, y, z },
--   seconds since, yards you may be from it now (nil: not known) | nil
--   Locate.claim() (the map opened: on again at once);  Locate.guiding() (the game's guide turned by us now)
--   Locate.follow, Locate.watching (set by Dungeon.lua: followed all the time; the dungeon's map open on it)

local _, ns = ...
local plain, call, isSecret = ns.plain, ns.call, ns.isSecret
local sqrt, abs, exp, pi = math.sqrt, math.abs, math.exp, math.pi
local atan2 = math.atan2 or math.atan

local L = { state = "off", running = false }
ns.Locate = L

local FLIGHTS = 8           -- flight masters guided to in turn
local NEAR = 300            -- yards: none nearer than this to the dungeon's middle (its height would matter)
local GAP = 0.1             -- seconds at least on each one: the game's guide takes a moment to turn to it
local WAIT = 0.9            -- seconds at most for its distance, else it's missed
local WAIT_ZERO = 0.3       -- ... where the game says 0 (no way there from here)
local OURS_AFTER = 0.25     -- seconds after turning to one, by when the game must be guiding to it
local NOISE = 1.5 ^ 2       -- a distance's error (yards²)
local ACCEL = 30            -- how sharply you change speed (yards²/s³)
local DRIFT = 4             -- how fast your height may change (yards²/s)
local HEIGHT = 150          -- yards your height may be from the flight masters' (it tells little)
local FIT = 5               -- yards: a first fix that fits worse than this isn't one
local GATE = 16             -- a distance more than 4 sigma off isn't believed
local LOST = 8              -- this many in a row not believed: found again from scratch
local KEEP = 120            -- seconds a place found is kept for the next opening
local SURE = 12             -- yards: you're shown once the filter's doubt is less than this
local RUN = 7               -- yards a second you might have run since
local SNAP = 25             -- yards: a jump this big is shown at once, a smaller one eased into
local EASE, EASE_TURN = 0.12, 0.1  -- seconds the place and the facing shown ease in
local TAXI = Enum and Enum.SuperTrackingMapPinType and Enum.SuperTrackingMapPinType.TaxiNode or 2
local MAPPIN = Enum and Enum.SuperTrackingType and Enum.SuperTrackingType.MapPin or 6

-- the filter: x, y, z (yards), vx, vy (yards a second), carried forward to `at`; P its covariance, 5 x 5
local X, P = { 0, 0, 0, 0, 0 }, {}
local at = 0
local found, doubts = false, 0
local good = 0               -- distances believed since the filter was set going
local mid = { 0, 0, 0 }      -- the dungeon's middle, the flight masters' height (or the dungeon's own)
local box = { 0, 0, 0, 0 }   -- the dungeon's floors, all of them: x0, y0, x1, y1
local zKnown, height = false, HEIGHT   -- (the dungeon's height known, and how far from it you may be)
local onCont                           -- the continent whose flight masters the game guides to here (nil: not known yet)
local heardAny, silent, markedNow = false, {}, {}   -- (a distance heard yet; those that gave none at all; marked bad now)
local flights, spare, mine = {}, {}, {}
local turn, turnedAt, before, last = 0, 0, nil, nil
local holdUntil, lastHeard, nextSpeed = 0, 0, 0
local lag = 0.12             -- seconds the game's guide takes to turn to the next one, as seen
local saved, yielded = nil, false
local shown                  -- { x, y, facing, at }: what was last given out, eased
local driver = CreateFrame("Frame")
driver:Hide()

local function I(i, j) return (i - 1) * 5 + j end

local function db() return ns.db and ns.db() end

---------------------------------------------------------------------------------------------------
-- the filter
---------------------------------------------------------------------------------------------------
local function reset(x, y, z, vx, vy, sxy, sz, sv)
  X[1], X[2], X[3], X[4], X[5] = x, y, z, vx or 0, vy or 0
  for k = 1, 25 do P[k] = 0 end
  P[I(1, 1)], P[I(2, 2)], P[I(3, 3)] = sxy * sxy, sxy * sxy, sz * sz
  P[I(4, 4)], P[I(5, 5)] = sv * sv, sv * sv
end

-- carried forward to now: moved by its speed; the doubt grown (the speed's by ACCEL, the height's by DRIFT)
local function forward(now)
  local dt = now - at
  if dt <= 0 then return end
  at = now
  X[1], X[2] = X[1] + X[4] * dt, X[2] + X[5] * dt
  for j = 1, 5 do
    P[I(1, j)] = P[I(1, j)] + dt * P[I(4, j)]
    P[I(2, j)] = P[I(2, j)] + dt * P[I(5, j)]
  end
  for i = 1, 5 do
    P[I(i, 1)] = P[I(i, 1)] + dt * P[I(i, 4)]
    P[I(i, 2)] = P[I(i, 2)] + dt * P[I(i, 5)]
  end
  local q3, q2, q1 = ACCEL * dt * dt * dt / 3, ACCEL * dt * dt / 2, ACCEL * dt
  P[I(1, 1)], P[I(2, 2)] = P[I(1, 1)] + q3, P[I(2, 2)] + q3
  P[I(1, 4)], P[I(4, 1)] = P[I(1, 4)] + q2, P[I(4, 1)] + q2
  P[I(2, 5)], P[I(5, 2)] = P[I(2, 5)] + q2, P[I(5, 2)] + q2
  P[I(4, 4)], P[I(5, 5)] = P[I(4, 4)] + q1, P[I(5, 5)] + q1
  P[I(3, 3)] = P[I(3, 3)] + DRIFT * dt
end

-- one measurement: off by `miss` from what the filter expects, its slope H, its error `var`. Put right by
-- it, unless (`gate`) it's too far off to believe: false. `dry`: only whether it would be believed
local H, PH = { 0, 0, 0, 0, 0 }, {}
local function measure(miss, var, gate, dry)
  local s = var
  for i = 1, 5 do
    local v = 0
    for j = 1, 5 do v = v + P[I(i, j)] * H[j] end
    PH[i] = v
    s = s + H[i] * v
  end
  if s <= 0 then return false end
  if gate and miss * miss > gate * s then return false end
  if dry then return true end
  for i = 1, 5 do X[i] = X[i] + PH[i] / s * miss end
  for i = 1, 5 do
    for j = 1, 5 do P[I(i, j)] = P[I(i, j)] - PH[i] * PH[j] / s end
  end
  return true
end

-- a flight master's distance read: believed (and put in), or not
local function distance(f, d, now, dry)
  forward(now)
  local dx, dy, dz = X[1] - f.x, X[2] - f.y, X[3] - f.z
  local r = sqrt(dx * dx + dy * dy + dz * dz)
  if r < 1 then return false end
  H[1], H[2], H[3], H[4], H[5] = dx / r, dy / r, dz / r, 0, 0
  return measure(d - r, NOISE, GATE, dry)
end

-- the game's word on your speed: standing still is the surest thing there is; running, how fast
local function speed(now)
  local v = plain(call(GetUnitSpeed, "player"))
  if type(v) ~= "number" then return end
  forward(now)
  if v < 0.05 then
    H[1], H[2], H[3], H[4], H[5] = 0, 0, 0, 1, 0
    measure(-X[4], 0.04)
    H[4], H[5] = 0, 1
    measure(-X[5], 0.04)
  else
    local s = sqrt(X[4] * X[4] + X[5] * X[5])
    if s > 0.5 then
      H[1], H[2], H[3], H[4], H[5] = 0, 0, 0, X[4] / s, X[5] / s
      measure(v - s, 0.25)
    end
  end
end

-- found from scratch: the spot that best fits the last distance from each flight master (four at least,
-- in the last two seconds), by least squares from the dungeon's middle, the height held near the flight
-- masters' own. A poor fit drops the oldest of them and waits for more
local function solve3(a11, a12, a13, a22, a23, a33, b1, b2, b3)
  local c11, c12, c13 = a22 * a33 - a23 * a23, a12 * a33 - a23 * a13, a12 * a23 - a22 * a13
  local det = a11 * c11 - a12 * c12 + a13 * c13
  if det == 0 or det ~= det then return end
  local x = (b1 * c11 - a12 * (b2 * a33 - a23 * b3) + a13 * (b2 * a23 - a22 * b3)) / det
  local y = (a11 * (b2 * a33 - a23 * b3) - b1 * c12 + a13 * (a12 * b3 - b2 * a13)) / det
  local z = (a11 * (a22 * b3 - b2 * a23) - a12 * (a12 * b3 - b2 * a13) + b1 * c13) / det
  return x, y, z
end

local function fix(now)
  local list = {}
  for _, f in ipairs(flights) do
    if f.d and now - f.at < 2 then list[#list + 1] = f end
  end
  if #list < 4 then return end
  local px, py, pz = mid[1], mid[2], mid[3]
  local w = NOISE / (height * height)
  for _ = 1, 12 do
    local a11, a12, a13, a22, a23, a33, b1, b2, b3 = 0, 0, 0, 0, 0, 0, 0, 0, 0
    for _, f in ipairs(list) do
      local dx, dy, dz = px - f.x, py - f.y, pz - f.z
      local r = sqrt(dx * dx + dy * dy + dz * dz)
      local h1, h2, h3, e = dx / r, dy / r, dz / r, f.d - r
      a11, a12, a13 = a11 + h1 * h1, a12 + h1 * h2, a13 + h1 * h3
      a22, a23, a33 = a22 + h2 * h2, a23 + h2 * h3, a33 + h3 * h3
      b1, b2, b3 = b1 + h1 * e, b2 + h2 * e, b3 + h3 * e
    end
    a33, b3 = a33 + w, b3 + w * (mid[3] - pz)
    local dx, dy, dz = solve3(a11, a12, a13, a22, a23, a33, b1, b2, b3)
    if not dx then return end
    px, py, pz = px + dx, py + dy, pz + dz
    if abs(dx) + abs(dy) + abs(dz) < 0.01 then break end
  end
  local sum, oldest = 0, nil
  for _, f in ipairs(list) do
    local dx, dy, dz = px - f.x, py - f.y, pz - f.z
    sum = sum + (f.d - sqrt(dx * dx + dy * dy + dz * dz)) ^ 2
    if not oldest or f.at < oldest.at then oldest = f end
  end
  local fit = sqrt(sum / #list)
  if fit ~= fit or fit > FIT then
    oldest.d = nil
    return
  end
  reset(px, py, pz, 0, 0, math.max(2, fit), 40, 3)
  at, found, doubts, good = now, true, 0, #list
end

local function lose()
  found, doubts, good = false, 0, 0
  for _, f in ipairs(flights) do f.d = nil end
  L.state = "finding"
end

---------------------------------------------------------------------------------------------------
-- the flight masters guided to
---------------------------------------------------------------------------------------------------
-- the nearest one each way (eight ways round the dungeon's middle), on the dungeon's continent before
-- the other's; none the game wouldn't guide to before. The rest kept, nearest first, for one that fails
local function choose(cx, cy, cont)
  local bad = db() and db().taxiBad or {}
  local all = {}
  for id, p in pairs(ns.TaxiSpots or {}) do
    local dx, dy = p[1] - cx, p[2] - cy
    local d = sqrt(dx * dx + dy * dy)
    if d >= NEAR and (bad[id] or 0) < 3 then
      local cost = d + (p[4] == cont and 0 or 30000) + (bad[id] or 0) * 10000
      all[#all + 1] = { id = id, x = p[1], y = p[2], z = p[3], c = p[4], way = (atan2(dy, dx) + pi) / (2 * pi), cost = cost,
        dist = d + (bad[id] or 0) * 10000 }
    end
  end
  table.sort(all, function(a, b) return a.cost < b.cost end)
  local chosen, rest, taken = {}, {}, {}
  for _, f in ipairs(all) do
    local w = math.floor(f.way * FLIGHTS) % FLIGHTS
    if not taken[w] then
      taken[w] = true
      chosen[#chosen + 1] = f
    else
      rest[#rest + 1] = f
    end
  end
  -- (fewer ways than that covered: the nearest of the rest)
  while #chosen < FLIGHTS and #rest > 0 do chosen[#chosen + 1] = table.remove(rest, 1) end
  -- turned to in an order that swings round, from one side to the other: each one's distance far from
  -- the last one's
  table.sort(chosen, function(a, b) return a.way < b.way end)
  local order, half = {}, math.ceil(#chosen / 2)
  for k = 1, half do
    order[#order + 1] = chosen[k]
    if chosen[half + k] then order[#order + 1] = chosen[half + k] end
  end
  return order, rest
end

-- the dungeon's continent not known (one of Forever's own, its entrance not in the places' list): half
-- of each continent's (the game guides to one of them), side by side; the rest by distance alone
local function chooseBoth(cx, cy)
  local o0, r0 = choose(cx, cy, 0)
  local o1, r1 = choose(cx, cy, 1)
  local own = { [0] = {}, [1] = {} }   -- (each continent's own, the nearest each way, in their order)
  for _, f in ipairs(o0) do if f.c == 0 then own[0][#own[0] + 1] = f end end
  for _, f in ipairs(o1) do if f.c == 1 then own[1][#own[1] + 1] = f end end
  local chosen, used, rest = {}, {}, {}
  local i = 1
  while #chosen < FLIGHTS and (own[0][i] or own[1][i]) do
    for c = 0, 1 do
      local f = own[c][i]
      if f and #chosen < FLIGHTS then
        chosen[#chosen + 1] = f
        used[f.id] = true
      end
    end
    i = i + 1
  end
  for _, list in ipairs({ o0, r0, o1, r1 }) do
    for _, f in ipairs(list) do
      if not used[f.id] then
        used[f.id] = true
        rest[#rest + 1] = f
      end
    end
  end
  table.sort(rest, function(a, b) return a.dist < b.dist end)
  return chosen, rest
end

local function mark(id, ok)
  local d = db()
  if not d then return end
  d.taxiBad = d.taxiBad or {}
  if ok then d.taxiBad[id] = nil else d.taxiBad[id] = (d.taxiBad[id] or 0) + 1 end
  if not ok then markedNow[id] = true end
end

-- the game's build (GetBuildInfo's second): where it gave no distance inside, it won't in the same build
local function build()
  local ok, _, b = pcall(GetBuildInfo)
  b = ok and plain(b) or nil
  return b ~= nil and tostring(b) or nil
end

-- the game gives no distance at all, to any flight master: since Forever 1.60.1 (build 71309) it gives
-- none where it keeps where you are from addons - in a dungeon. Given up on, in this build of the game
-- (remembered); the flight masters aren't to blame (their marks let go of), the game's guide given back
local function blocked()
  local d = db()
  if d then d.taxiBad, d.navBlocked = nil, build() end
  local ctx = L.ctx
  L.stop()
  L.blocked, L.state = true, "blocked"
  -- (where the marker stands on the screen it still says: by sight, from here on)
  if ctx and ns.Sight then ns.Sight.start(unpack(ctx, 1, 5)) end
end

-- the distances a flight master can be at, from anywhere in the dungeon (at any height near its own)
local function spread(f)
  local lo, hi = math.huge, 0
  for _, cx in ipairs({ box[1], box[3] }) do
    for _, cy in ipairs({ box[2], box[4] }) do
      local d = sqrt((cx - f.x) ^ 2 + (cy - f.y) ^ 2)
      if d > hi then hi = d end
    end
  end
  local nx = math.min(math.max(f.x, box[1]), box[3])
  local ny = math.min(math.max(f.y, box[2]), box[4])
  lo = sqrt((nx - f.x) ^ 2 + (ny - f.y) ^ 2)
  local dz = zKnown and abs(f.z - mid[3]) + height or HEIGHT
  f.lo, f.hi = lo - 10, sqrt(hi * hi + dz * dz) + 10
end

local function nextFlight(now)
  if #flights == 0 then return end
  last = flights[turn]
  turn = turn % #flights + 1
  local d = plain(call(C_Navigation.GetDistance))
  before = type(d) == "number" and d > 0 and d or nil
  if not pcall(C_SuperTrack.SetSuperTrackedMapPin, TAXI, flights[turn].id) then holdUntil = now + 1 end
  turnedAt = now
end

-- one the game won't guide to (or says 0, or no distance) twice: another in its place
local function missed(f, now)
  f.miss = (f.miss or 0) + 1
  if f.miss >= 2 then
    mark(f.id, false)
    local r = table.remove(spare, 1)
    for i, g in ipairs(flights) do
      if g == f then
        if r then
          spread(r)
          flights[i] = r
        else
          table.remove(flights, i)
          if turn > i then turn = turn - 1 end
        end
        break
      end
    end
    if #flights < 4 then L.state = "none" end
  end
  nextFlight(now)
end

-- what the game guides to now: ours (the one turned to, or one of ours it hasn't turned from yet), nothing,
-- or something else (yours, another addon's)
local function guided(f, set)
  set = set or mine
  local kind, id = call(C_SuperTrack.GetSuperTrackedMapPin)
  kind, id = plain(kind), plain(id)
  if kind == TAXI and set[id] then
    local top = plain(call(C_SuperTrack.GetHighestPrioritySuperTrackingType))
    if top == nil or top == MAPPIN then return id == f.id and "ours" or "turning" end
    return "other"
  end
  if kind == nil and id == nil then
    local top = plain(call(C_SuperTrack.GetHighestPrioritySuperTrackingType))
    return top == nil and "nothing" or "other"
  end
  return "other"
end

-- the game's on-screen guide: hidden while we measure (it would jump from one flight master to the next)
local function guide(on)
  local f = rawget(_G, "SuperTrackedFrame")
  local S = Enum and Enum.NavigationState
  if type(f) ~= "table" or type(f.SetTargetAlphaForState) ~= "function" or not S then return end
  call(f.SetTargetAlphaForState, f, S.Occluded, on and 0.6 or 0)
  call(f.SetTargetAlphaForState, f, S.InRange, on and 1 or 0)
end

-- what the game guided you to, put aside and back again
local function remember(set)
  set = set or mine
  local T, s = C_SuperTrack, {}
  s.quest = plain(call(T.GetSuperTrackedQuestID))
  s.waypoint = plain(call(T.IsSuperTrackingUserWaypoint)) == true
  local kind, id = call(T.GetSuperTrackedMapPin)
  kind, id = plain(kind), plain(id)
  if kind and id and not (kind == TAXI and set[id]) then s.kind, s.id = kind, id end
  return s
end

local function giveBack(s, set)
  set = set or mine
  local T = C_SuperTrack
  local kind, id = call(T.GetSuperTrackedMapPin)
  if plain(kind) == TAXI and set[plain(id)] then call(T.ClearSuperTrackedMapPin) end
  if not s then return end
  if s.kind then
    call(T.SetSuperTrackedMapPin, s.kind, s.id)
  elseif s.waypoint then
    call(T.SetSuperTrackedUserWaypoint, true)
  elseif type(s.quest) == "number" and s.quest > 0 then
    call(T.SetSuperTrackedQuestID, s.quest)
  end
end

---------------------------------------------------------------------------------------------------
-- reading the distances
---------------------------------------------------------------------------------------------------
local function heard(f, now)
  heardAny = true
  f.miss, lastHeard = 0, now
  if not f.ok then
    f.ok = true
    mark(f.id, true)
  end
  -- (the continent the game guides to here, now known: its flight masters first among the spare ones)
  if onCont == nil and f.c ~= nil then
    onCont = f.c
    table.sort(spare, function(a, b)
      local x, y = a.c == onCont and 0 or 1, b.c == onCont and 0 or 1
      if x ~= y then return x < y end
      return a.dist < b.dist
    end)
  end
  if L.state == "none" then L.state = "finding" end
  -- (sure enough where you are, and three distances agreeing: shown, with a ping)
  if found and L.state == "finding" and good >= 3 and sqrt(math.max(P[I(1, 1)], P[I(2, 2)])) < SURE then
    L.state, L.foundAt = "found", now
  end
  nextFlight(now)
end

local function step(now)
  if now < holdUntil or yielded then return end
  local f = flights[turn]
  if not f then return nextFlight(now) end
  local waited = now - turnedAt
  if found and now >= nextSpeed then
    nextSpeed = now + 0.1
    speed(now)
  end
  if waited < 0.03 then return end
  if waited > OURS_AFTER then
    local g = guided(f)
    if g == "other" then
      -- (guided elsewhere: yours now; we stop measuring, and leave it be)
      yielded, L.state = true, "paused"
      guide(true)
      return
    elseif (g == "nothing" and waited > WAIT_ZERO) or (g == "turning" and waited > 2 * WAIT_ZERO) then
      -- (the game won't guide to this one)
      return missed(f, now)
    end
  end
  local ok, d = pcall(C_Navigation.GetDistance)
  if not ok then
    holdUntil = now + 1
    return
  end
  if isSecret(d) then
    holdUntil = now + 2
    return
  end
  if type(d) ~= "number" or d <= 0 then
    if waited > ((d == 0) and WAIT_ZERO or WAIT) then
      -- (nothing at all - not even 0 - from three in turn, none heard before: the game keeps it from us)
      if d == nil and not heardAny then
        silent[f.id] = true
        local n = 0
        for _ in pairs(silent) do n = n + 1 end
        if n >= 3 then return blocked() end
      end
      missed(f, now)
    end
    return
  end
  if waited < GAP then return end
  if found then
    -- this one's distance, or still the last one's (the game's guide not turned yet)? Where it could be
    -- either's, it's taken once the guide has surely turned (the time it takes learnt from the others)
    local this = distance(f, d, now, true)
    local that = last and last ~= f and distance(last, d, now, true)
    if this and (not that or waited >= lag + 0.05) then
      if not that then lag = lag + 0.2 * (math.min(waited, WAIT) - lag) end
      distance(f, d, now)
      doubts, good = 0, good + 1
      return heard(f, now)
    end
    if (that or waited < lag + 0.05) and waited < WAIT then return end
    -- a distance not to believe (three in a row, before any three agreed: where it started from is wrong)
    doubts = doubts + 1
    if doubts >= (good < 3 and 3 or LOST) then lose() end
    return heard(f, now)
  end
  -- finding you: a distance it can be at from the dungeon, and not the last one's (one the last one
  -- can't be at, or that's moved on from it more than you can run); else, after a while, taken as it is
  if f.lo and (d < f.lo or d > f.hi) then
    if waited < WAIT then return end
    return missed(f, now)
  end
  -- (as far from the last one's as you could have run, and a few yards more: what it read may waver)
  local fresh = not before or (last and last.lo and (d < last.lo or d > last.hi)) or abs(d - before) > RUN * waited + 5
  if not fresh and waited < 0.5 then return end
  f.d, f.at = d, now
  fix(now)
  heard(f, now)
end

driver:SetScript("OnUpdate", function()
  local now = GetTime()
  local ok, err = pcall(step, now)
  if not ok then
    holdUntil = now + 1
    if ns.debug then geterrorhandler()(err) end
  end
end)

-- which way you face: the game's, where it says; else the way you go (turned back by the keys you hold:
-- backwards, sideways), kept while you stand
local keys = { f = 0, b = 0, l = 0, r = 0, tl = 0, tr = 0, auto = 0 }
for name, set in pairs({ MoveForwardStart = { "f", 1 }, MoveForwardStop = { "f", 0 }, MoveBackwardStart = { "b", 1 },
  MoveBackwardStop = { "b", 0 }, StrafeLeftStart = { "l", 1 }, StrafeLeftStop = { "l", 0 }, StrafeRightStart = { "r", 1 },
  StrafeRightStop = { "r", 0 }, TurnLeftStart = { "tl", 1 }, TurnLeftStop = { "tl", 0 }, TurnRightStart = { "tr", 1 },
  TurnRightStop = { "tr", 0 }, StartAutoRun = { "auto", 1 }, StopAutoRun = { "auto", 0 } }) do
  if type(_G[name]) == "function" then
    hooksecurefunc(name, function()
      keys[set[1]] = set[2]
      -- (running on its own stopped by going ahead or back yourself)
      if set[2] == 1 and (set[1] == "f" or set[1] == "b") then keys.auto = 0 end
    end)
  end
end
if type(ToggleAutoRun) == "function" then hooksecurefunc("ToggleAutoRun", function() keys.auto = 1 - keys.auto end) end

-- which way the keys (and the mouse) move you: ahead, to the left (each -1, 0, 1). The turning keys
-- go sideways while the right mouse button turns the camera; both buttons, or running on its own, ahead
local function way(ml, lb, rb)
  local ahead, side = keys.f - keys.b, keys.l - keys.r
  if ml or rb then side = math.max(-1, math.min(1, side + keys.tl - keys.tr)) end
  if ahead == 0 and ((lb and rb) or keys.auto == 1) then ahead = 1 end
  return ahead, side
end

-- (what finding you by sight shares: Sight.lua)
L.h = { remember = function(set) return remember(set) end, giveBack = function(s, set) return giveBack(s, set) end,
  guide = function(on) return guide(on) end, guided = function(f, set) return guided(f, set) end, mark = function(id, ok) return mark(id, ok) end,
  keys = keys, way = way, db = db }

local function facing(vx, vy)
  local f = plain(call(GetPlayerFacing))
  if type(f) == "number" then return f end
  if sqrt(vx * vx + vy * vy) < 1.5 then return shown and shown.facing end
  local way = atan2(vy, vx)
  local ahead, side = keys.f - keys.b, keys.l - keys.r
  if ahead ~= 0 or side ~= 0 then way = way - atan2(side, ahead) end
  return way
end

---------------------------------------------------------------------------------------------------
-- outside
---------------------------------------------------------------------------------------------------
function L.available()
  return C_SuperTrack ~= nil and C_SuperTrack.SetSuperTrackedMapPin ~= nil and C_Navigation ~= nil
    and C_Navigation.GetDistance ~= nil and ns.TaxiSpots ~= nil
end

-- the older dungeons: how high they lie (yards: from the lowest creature in them to the highest; Forever's own
-- have their maps' heights), and where you're put as you come in (x north, y west, height)
local PLACES = {
  [33] = { 74, 156, { -228, 2111, 77 } },   -- Shadowfang Keep
  [34] = { -36, -16, { 49, 0, -16 } },   -- The Stockade
  [36] = { 1, 62, { -15, -385, 62 } },   -- The Deadmines
  [43] = { -119, -28, { -158, 132, -74 } },   -- Wailing Caverns
  [47] = { 47, 87, { 1942, 1544, 83 } },   -- Razorfen Kraul
  [48] = { -77, -18, { -150, 107, -40 } },   -- Blackfathom Deeps
  [70] = { -57, -26, { -229, 46, -46 }, { -213, 382, -39 } },   -- Uldaman
  [90] = { -332, -151, { -329, -3, -153 }, { -734, 2, -249 } },   -- Gnomeregan
  [109] = { -190, -53, { -316, 100, -132 } },   -- Sunken Temple
  [129] = { 23, 64, { 2594, 1111, 51 } },   -- Razorfen Downs
  [189] = { -8, 33, { 1687, 1050, 19 }, { 853, 1319, 19 }, { 1608, -319, 19 }, { 254, -207, 19 } },   -- Scarlet Monastery
  [209] = { 8, 55, { 1213, 842, 9 } },   -- Zul'Farrak
  [229] = { -19, 123, { 78, -227, 50 } },   -- Blackrock Spire
  [230] = { -121, -34, { 457, 34, -68 } },   -- Blackrock Depths
  [249] = { -90, -5, { 31, -54, -5 } },   -- Onyxia's Lair
  [289] = { 70, 141, { 191, 126, 137 } },   -- Scholomance
  [309] = { -15, 161, { -11917, -1244, 93 } },   -- Zul'Gurub
  [329] = { 115, 196, { 3591, -3643, 138 }, { 3393, -3395, 143 }, { 3393, -3364, 143 } },   -- Stratholme
  [349] = { -209, 52, { 1017, -459, -43 }, { 755, -618, -33 } },   -- Maraudon
  [389] = { -64, 8, { 1, -8, -16 } },   -- Ragefire Chasm
  [409] = { -228, -105, { 1092, -467, -105 } },   -- Molten Core
  [429] = { -120, 41, { 47, -154, -3 }, { -203, -323, -3 }, { 11, -837, -32 }, { -66, 160, -3 }, { 33, 159, -3 }, { 255, -19, -3 } },   -- Dire Maul
  [469] = { 397, 483, { -7672, -1107, 397 } },   -- Blackwing Lair
  [509] = { -65, 106, { -8437, 1519, 32 } },   -- Ruins of Ahn'Qiraj
  [531] = { -113, 145, { -8221, 2014, 129 } },   -- Temple of Ahn'Qiraj
  -- (Forever's raids: the ways in, as their maps have them)
  [2981] = { 268, 1432, { -5047, 5128, 1162 } },   -- Hyjal Summit
  [3052] = { 523, 738, { 512, 697, 650 }, { 1207, 777, 701 }, { 179, 165, 628 } },   -- The Barrow Deeps
}

-- where you came in, most likely, when it's not long ago: this dungeon's doors, as known, and as found before
-- (GussoMapDB.navDoors: where you were found first, coming in) - and how long ago
local HERE_FOR = 15      -- seconds after the loading screen the place found first is taken for a door
function L.doors(key, now)
  if not L.cameIn or now - L.cameIn > 60 then return end
  local list = {}
  local p, d = PLACES[key], db()
  for i = 3, p and #p or 0 do list[#list + 1] = p[i] end
  local own = d and type(d.navDoors) == "table" and d.navDoors[tostring(key)]
  for _, q in ipairs(type(own) == "table" and own or {}) do
    if type(q) == "table" and tonumber(q[1]) and tonumber(q[2]) then list[#list + 1] = q end
  end
  if #list > 0 then return list, now - L.cameIn end
end

-- found, a moment after you came in, went yards from where you did: a door, where none's known there
function L.door(key, now, x, y, z, went)
  local d = db()
  if not (d and L.cameIn) or now - L.cameIn > HERE_FOR or went > 20 then return end
  for _, q in ipairs(L.doors(key, now) or {}) do
    if (q[1] - x) ^ 2 + (q[2] - y) ^ 2 < 60 * 60 then return end
  end
  d.navDoors = type(d.navDoors) == "table" and d.navDoors or {}
  local own = type(d.navDoors[tostring(key)]) == "table" and d.navDoors[tostring(key)] or {}
  if #own >= 8 then table.remove(own, 1) end
  own[#own + 1] = { math.floor(x + 0.5), math.floor(y + 0.5), z and math.floor(z + 0.5) or nil }
  d.navDoors[tostring(key)] = own
end

-- key: the dungeon (its mapID); frames: its floors' boxes (DungeonFrames.lua, DungeonTiles.lua, RaidMaps.lua - .find:
-- where in the world it is, part by part), for its middle; continent of its entrance (0, 1); zmid, zspan: its height, when that's known
function L.start(key, frames, continent, zmid, zspan)
  if L.running and L.key == key then return true end
  if L.running then L.stop() end
  local p = PLACES[key]
  if p and not zmid then zmid, zspan = (p[1] + p[2]) / 2, (p[2] - p[1]) / 2 + 20 end
  -- (none given in this build of the game before: by sight at once)
  if not L.blocked then
    local d, b = db(), build()
    if d and b and d.navBlocked == b then L.blocked = true end
  end
  -- (the game gives no distance inside any more: by sight - Sight.lua)
  if L.blocked then return ns.Sight ~= nil and ns.Sight.start(key, frames, continent, zmid, zspan) end
  if not L.available() or type(frames) ~= "table" then return false end
  L.ctx = { key, frames, continent, zmid, zspan }
  local cx, cy, n = 0, 0, 0
  -- (its parts lying far apart: the main one's middle)
  local parts = type(frames.find) == "table" and frames.find or nil
  for _, f in ipairs(parts and { parts[1] } or frames) do
    if f then cx, cy, n = cx + (f[1] + f[3]) / 2, cy + (f[2] + f[4]) / 2, n + 1 end
  end
  if n == 0 then return false end
  cx, cy = cx / n, cy / n
  onCont = continent
  heardAny, silent, markedNow = false, {}, {}
  if continent == nil then
    flights, spare = chooseBoth(cx, cy)
  else
    flights, spare = choose(cx, cy, continent)
  end
  if #flights < 4 then return false end
  mine = {}
  local hz = 0
  for _, f in ipairs(flights) do mine[f.id], hz = true, hz + f.z end
  for _, f in ipairs(spare) do mine[f.id] = true end
  mid[1], mid[2], mid[3] = cx, cy, zmid or hz / #flights
  zKnown, height = zmid ~= nil, zmid and zspan or HEIGHT
  box[1], box[2], box[3], box[4] = math.huge, math.huge, -math.huge, -math.huge
  for _, f in ipairs(parts or frames) do
    if f then
      box[1], box[2] = math.min(box[1], f[1]), math.min(box[2], f[2])
      box[3], box[4] = math.max(box[3], f[3]), math.max(box[4], f[4])
    end
  end
  for _, f in ipairs(flights) do spread(f) end
  for _, f in ipairs(spare) do spread(f) end
  local now = GetTime()
  saved = remember()
  -- (the game guiding you to a quest or your waypoint: let go of, for ours; back as the map closes)
  if type(saved.quest) == "number" and saved.quest > 0 then call(C_SuperTrack.SetSuperTrackedQuestID, 0) end
  if saved.waypoint then call(C_SuperTrack.SetSuperTrackedUserWaypoint, false) end
  guide(false)
  L.running, L.key, yielded, holdUntil, lastHeard, turn, last = true, key, false, 0, now, 0, nil
  shown = nil
  -- (found here a moment ago: from there, the doubt grown by how far you could have run since; shown
  -- once a few distances have made sure)
  local k = L.kept
  found, doubts, L.state = false, 0, "finding"
  if k and k.key == key and now - k.at < KEEP then
    reset(k.x, k.y, k.z, 0, 0, 5 + RUN * (now - k.at), 40, 3)
    at, found, good = now, true, 0
  end
  L.kept = nil
  nextFlight(now)
  driver:Show()
  return true
end

function L.stop()
  if L.mode == "sight" then return ns.Sight.stop() end
  if not L.running then return end
  driver:Hide()
  if found then
    L.kept = { key = L.key, x = X[1], y = X[2], z = X[3], at = at }
    L.note(L.key, X[1], X[2], X[3])
  end
  -- (yours given back, unless you've had the game guide you to something else meanwhile)
  local yours = not yielded and saved or nil
  L.running, L.key, L.state, saved, found, yielded = false, nil, "off", nil, false, false
  shown = nil
  giveBack(yours)
  guide(true)
end

-- the map opened where you're followed (the setting): finding you, stopped for something else the game was
-- turned to, taken up again at once (by distance: started anew)
function L.claim()
  if L.mode == "sight" then return ns.Sight.claim() end
  if L.running and yielded and L.ctx then
    local ctx = L.ctx
    L.stop()
    L.start(unpack(ctx, 1, 5))
  end
end

-- the game's guide is turned by us now (not stopped for something else)
function L.guiding() return L.running and L.state ~= "paused" end

---------------------------------------------------------------------------------------------------
-- where you were found last in this dungeon, for as long as you stay in it (a loading screen forgets it, a
-- /reload doesn't: the saved variables), with how far you've gone since by the game's word on your speed
-- (false: it didn't say) and the floor and the place's name there then: the map opening again shows it at
-- once, till you're found, and you're found from there
---------------------------------------------------------------------------------------------------
local mover = CreateFrame("Frame")
mover:Hide()
local movedAt, nextMove = nil, 0
local function here()
  return plain(call(C_Map and C_Map.GetBestMapForUnit, "player")), plain(call(GetSubZoneText))
end
function L.note(key, x, y, z)
  local d = db()
  if not (d and key and x and y) then return end
  local function r(v) return v and math.floor(v * 10 + 0.5) / 10 end
  local best, sub = here()
  d.navLast = { key = key, x = r(x), y = r(y), z = r(z), at = GetTime(), moved = 0, best = best, sub = sub ~= "" and sub or nil }
  movedAt = GetTime()
  mover:Show()
end
-- (how far you go: added up as you go, a tenth of a second at a time)
mover:SetScript("OnUpdate", function()
  local now = GetTime()
  if now < nextMove then return end
  nextMove = now + 0.1
  local d = db()
  local p = d and d.navLast
  if type(p) ~= "table" then return mover:Hide() end
  local dt = now - (movedAt or now)
  movedAt = now
  if dt <= 0 or type(p.moved) ~= "number" then return end
  local spd = plain(call(GetUnitSpeed, "player"))
  if type(spd) ~= "number" then
    p.moved = false
  else
    p.moved = p.moved + (dt > 2 and RUN or spd) * dt   -- (a long hitch: as far as you could have run)
  end
end)
mover:RegisterEvent("PLAYER_ENTERING_WORLD")
mover:RegisterEvent("PLAYER_LOGOUT")
-- (you may be elsewhere at once - through a portal, up a lift: the name of the place changes, or a loading screen's
-- gone by)
for _, e in ipairs({ "LOADING_SCREEN_DISABLED", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS" }) do pcall(mover.RegisterEvent, mover, e) end
mover:SetScript("OnEvent", function(_, event, login, reload)
  if event == "LOADING_SCREEN_DISABLED" or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
    if L.mode == "sight" and ns.Sight then ns.Sight.suspect(event == "LOADING_SCREEN_DISABLED" and 6 or 3) end
    return
  end
  -- (out of the game, or a /reload: what the game guided you to given back)
  if event == "PLAYER_LOGOUT" then return L.stop() end
  -- (through a door, not into the game or by a /reload: you're at one of the dungeon's)
  L.cameIn = not login and not reload and GetTime() or nil
  local d = db()
  if not d then return end
  if reload and type(d.navLast) == "table" then
    movedAt = GetTime()
    mover:Show()
  else
    d.navLast, L.kept = nil, nil
  end
end)
-- where you were found last in this dungeon (key), how long ago, how far you may be from it now (5 yards
-- and as far as you've gone since; the game not saying your speed: as far as you could have run, a while
-- only). Unless `any`: only while you're on the floor, in the place, the game named then - still about there
function L.lastPlace(key, now, any)
  local d = db()
  local p = d and d.navLast
  if type(p) ~= "table" or p.key ~= key or type(p.x) ~= "number" or type(p.at) ~= "number" then return end
  now = now or GetTime()
  local ago = now - p.at
  if ago < 0 then return end
  if not any then
    local best, sub = here()
    if (p.best and best and best ~= p.best) or (p.sub and sub and sub ~= "" and sub ~= p.sub) then return end
  end
  local sd = type(p.moved) == "number" and 5 + 1.2 * p.moved or (ago < KEEP and 5 + RUN * ago or nil)
  return p, ago, sd
end

-- where you are now: the filter's place carried on by your speed (half a second at most), eased into
-- from what was given out last (a big jump at once), and the way you face
function L.get(now)
  if L.mode == "sight" then return ns.Sight.get(now) end
  if not (L.running and found) or L.state ~= "found" then return end
  local dt = math.min(math.max(now - at, 0), 0.5)
  local x, y = X[1] + X[4] * dt, X[2] + X[5] * dt
  local face = facing(X[4], X[5])
  if shown and now > shown.at then
    local dx, dy = x - shown.x, y - shown.y
    if dx * dx + dy * dy < SNAP * SNAP then
      local k = 1 - exp(-(now - shown.at) / EASE)
      x, y = shown.x + dx * k, shown.y + dy * k
    end
    if face and shown.facing then
      local turnBy = (face - shown.facing + pi) % (2 * pi) - pi
      face = shown.facing + turnBy * (1 - exp(-(now - shown.at) / EASE_TURN))
    end
  elseif shown then
    x, y, face = shown.x, shown.y, shown.facing
  end
  shown = { x = x, y = y, facing = face, at = now }
  return x, y, X[3], face
end

-- how it goes (for /gmap where): the filter's counts, the flight masters
function L.info()
  if L.mode == "sight" then return ns.Sight.info() end
  local ids = {}
  for _, f in ipairs(flights) do ids[#ids + 1] = f.id .. (f.ok and "" or "?") .. (f.miss and f.miss > 0 and ("x" .. f.miss) or "") end
  return { found = found, good = good, doubts = doubts, lag = lag, flights = table.concat(ids, " "), yielded = yielded,
    x = found and X[1] or nil, y = found and X[2] or nil, z = found and X[3] or nil }
end

-- how sure: the filter's doubt across (yards)
function L.doubt()
  if L.mode == "sight" then return ns.Sight.doubt() end
  if not found then return end
  return sqrt(math.max(P[I(1, 1)], P[I(2, 2)]))
end
