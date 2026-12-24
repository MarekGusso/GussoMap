-- Gusso Map: where you are inside a dungeon or raid, by sight. Since Forever 1.60.1 (build 71309) the game
-- tells addons nothing of how far its navigation's target is, inside; where its marker stands on the
-- screen it still does (C_Navigation.GetFrame: the game itself puts it where the target is seen). So
-- flight masters, whose spots are known (DungeonFrames.lua), are guided to in turn, a moment each, and
-- where each one's marker stands is read: the way to it, as the camera sees it.
-- The camera turns round a point above you, its zoom behind it along the way it looks; which way it
-- looks, how it tilts and where you are, are found together: first from a few markers read while the
-- camera stands still (least squares, tried from several spots of the dungeon) - or, the camera turning,
-- by Kalman filters started all over the dungeon, the one that alone fits taken - then followed by a
-- Kalman filter - you (where, how high, how fast you go) and the camera (which way, how fast it turns,
-- its tilt) - that every marker read puts right. Whenever the camera stands still a while, the markers
-- read since are fitted all at once again: where they fit you clearly better than the filter has you
-- (gone astray, yet sure of itself), you're taken from them. The flight masters guided to are then the
-- ones the camera should see, the others now and then. Your height, found sure, is remembered for the
-- dungeon.
-- A marker off the screen is pinned to its edge (8 in), as measured outdoors where you're known: above
-- or below the screen along the line from its middle; behind the camera to the bottom edge, as far from
-- its middle as the way to the flight master is from straight behind (a scale as measured on a 21:9
-- screen, learnt on others; remembered); to the side, by a rule not known - not used. The game turns its
-- marker to the next flight master at once (the next frame), so a few frames of each are enough (how long
-- it takes is learnt, and remembered).
-- Followed all the time (Locate.follow: the setting), the map closed: once you're found, the game's guide is
-- turned a few times a second only, and not at all while nothing moves (other addons, and the game's own
-- tracker, heed each turn). Whatever you have the game guide you to meanwhile waits till you're out of the
-- dungeon; Blizzard's map open (or the Dungeon Journal's window), its guide is left to that.
-- The camera counts as still while the marker read stands on the screen, whatever you hold (the right mouse
-- button is held as you run): so two flight masters' markers a moment apart say where you are as you go too.
-- What it reads and finds can go to a log (the saved variables, the last few minutes': /gmap navlog), to
-- be looked at when it doesn't find you; /gmap navtest logs it outdoors, where where you are is known.
--   Sight.start(key, frames, continent, zmid, zspan) -> started (frames.find: where in the world the dungeon is,
--   part by part, its parts far from one another);  Sight.stop();  Sight.get(now) -> x, y, z, facing | nil;  Sight.info() -> { ... text };  Sight.doubt() -> yards;  Sight.test() (on / off);
--   Sight.claim() (the map opened: on again at once, stopped for something else)
-- The state's Locate's (ns.Locate): running, key, state ("finding", "found", "paused", "none"), mode "sight"

local _, ns = ...
local plain, call, isSecret = ns.plain, ns.call, ns.isSecret
local sqrt, abs, cos, sin, tan, asin, exp, pi = math.sqrt, math.abs, math.cos, math.sin, math.tan, math.asin, math.exp, math.pi
local atan2, atan, fmt, max, min, floor = math.atan2 or math.atan, math.atan, string.format, math.max, math.min, math.floor
local L = ns.Locate

local S = {}
ns.Sight = S

local FOV_PART = 0.6     -- the camera's angle of view, top to bottom: this part of the cameraFov setting
local PIVOT = 2          -- yards above your feet the camera turns round (and looks at)
local TILT, TILT_W = -0.3, 1 / 0.4 ^ 2   -- radians: the camera's tilt as it mostly is, and (one over its square) how surely
local SIG = 0.0003       -- a marker's error: the tangent of its angle off the screen's middle (under a pixel)
local PIN = 0.0005       -- radians: the error of the way to a marker pinned to the top or bottom edge
local BACK_SIG = 0.0007   -- ... of the way to one behind the camera (once the bottom edge's scale is learnt;
local BACK_GUESS = 0.02  -- this before)
local TURNING = 9        -- the errors' squares, the camera turning (the marker a frame behind it)
local BACK_END = 1.47    -- radians off straight behind: further round, near the corner, the scale isn't that (as measured)
local PER = 2            -- markers read of one flight master in a row count as this many fewer (alike)
local TWICE = 6          -- ... and no more than this many, while neither you nor the camera moves: they say nothing new
local INSET = 8          -- screen units a marker pinned to the edge is from it
local GATE = 25          -- a marker further off than this (sigmas squared, both ways) isn't believed
local TURN_MAX = 6       -- radians a second the camera turns at most
local CALM, CALM_GO = 0.2, 12   -- screen units: a marker that moves no more than this (and this much a second more, as
                         -- you go by), the camera stands still - as measured: still, a marker stands to 0.1; the mouse
                         -- turns the camera by 2 units a step at least
local CALM_FOR = 0.024   -- ... seconds at least it has to stand so
local LOOSE = 0.25       -- radians: the camera's way not known better than this - taken again from a marker
local ACCEL, DRIFT = 30, 4   -- how sharply you change speed (yards²/s³); your height (yards²/s)
local SURE = 20          -- yards: you're shown once the filter's doubt is less than this
local FIRM = 25          -- ... and a first fix taken once it's less than this
local LOST = 6           -- flight masters in a row whose markers aren't believed: found again from scratch
local SETTLE = 0.005     -- seconds at least after turning to a flight master before its marker is read
local LAG_MAX = 0.6      -- seconds at most the game's marker takes to turn; taken as turned then
local DWELL = 0.04       -- seconds a flight master's marker is read, once it's turned to it (2-3 frames)
local SLOW = 0.06        -- ... and where the marker's slower than this to turn: 0.12 s, kept while you turn
local WAIT = 1.2         -- seconds with no marker: the game won't guide to that one
local WAIT_ZERO = 0.4    -- ... with nothing guided to at all
local WAIT_QUICK = 0.6   -- ... the marker known to turn the next frame
local JUMP = 10          -- screen units (768 high): a marker that moves this much at once has turned
local WINDOW = 2.5       -- seconds of markers a first fix is found from (the camera still meanwhile)
local JUMP_SURE = 12     -- yards: a fit this much further off than you may be is believed the second time in a row
local FIT = 3            -- a first fix fitting worse than this (sigmas, on the whole) isn't one
local FIT_MOST = 16      -- flight masters' markers in a fit at most (the last ones read): more say little more
local EDGE = 30          -- screen units: a marker this near the screen's edge is pinned to it
local NEAR = 120         -- yards: no flight master nearer than this to the dungeon's floors
local FAR = 14000        -- ... nor further than this from its middle
local SLIDE = 0.2        -- going, not quite the way nor as fast as said (walls slid along, slopes): this part of your
                         -- speed's square a second, on where you may be
local SHIFT = 12         -- (squared sigmas) a marker this far off, the camera thought still: it had turned a step
local HEIGHT = 400       -- yards your height may be from the flight masters', where the dungeon's isn't known
local UNSURE = 9         -- yards: found less surely than this, other places that may fit better are looked for too
local STAND = 14         -- ... from the ground's, where that's known (RaidMaps.lua): a cell's ground isn't flat, there's
                         -- a roof or a bridge over it
local KEEP, RUN = 120, 7 -- seconds a place found is kept for the next opening; yards a second you may run
local SNAP = 25          -- yards: a jump this big is shown at once, a smaller one eased into
local EASE, EASE_TURN = 0.12, 0.1
local QUIET = {   -- followed with the map closed:
  burst = 4,       -- found: this many flight masters read one after another (two at least while the camera stands still
                   -- say where you are), then the next one's marker held: the game's guide turned a few times a second
                   -- on the whole (whatever else heeds it has less to do)
  hold = 0.6, most = 1.2,   -- ... held so many seconds, and till the camera stands still a moment; at most
  off = 0.15,      -- ... one that's to a side, or in a corner
  settle = 0.7,    -- seconds after you've stopped (and the camera) the markers are read as fast as ever: then, found
                   -- well, none is till something stirs
  doubt = 6,       -- yards: less sure than this, as fast as ever
  look = 0.2,      -- seconds between looks, meanwhile, whether the marker still stands where it stood
  grace = 1,       -- seconds what the game was turned to elsewhere has to stand, before following goes on
  note = 2,        -- seconds between notes of where you're found (followed): kept for a /reload
}
local LOG_MAX = 20000    -- lines of the log kept (a few minutes')
-- markers behind the camera: how far from the bottom edge's middle, a radian from straight behind - as
-- measured, screens this wide (768 high: 3440 x 1440)
local BACKS = { ["1835"] = 582.09 }
local TAXI = Enum and Enum.SuperTrackingMapPinType and Enum.SuperTrackingMapPinType.TaxiNode or 2

local K = { f = { s = {}, P = {}, at = 0 }, cands = {}, around = {}, mine = {}, recent = {}, backs = {}, lags = {}, status = {},
  contMiss = {}, nameIn = {} }
local scr = { at = -10 }   -- (the screen: below)
local driver = CreateFrame("Frame")
driver:Hide()

local function db() return ns.db and ns.db() end
local function wrap(a) return (a + pi) % (2 * pi) - pi end

---------------------------------------------------------------------------------------------------
-- the camera: where a spot is seen
---------------------------------------------------------------------------------------------------
-- u, v (the tangents right and up of the way to it, off the way the camera looks) of spot t, seen by
-- the camera of you at x, y, z (your feet), looking psi (as facing: 0 north, west on), tilted phi (up), d
-- yards behind the point it turns round; and their slopes by x, y, z, psi, phi. nil (and how far in
-- front) where it's behind the camera
local function proj(x, y, z, psi, phi, d, tx, ty, tz)
  local cp, sp, cy, sy = cos(phi), sin(phi), cos(psi), sin(psi)
  local fx, fy, fz = cp * cy, cp * sy, sp
  local Dx, Dy, Dz = tx - (x - d * fx), ty - (y - d * fy), tz - (z + PIVOT - d * fz)
  local X = Dx * sy - Dy * cy
  local Y = -Dx * sp * cy - Dy * sp * sy + Dz * cp
  local Z = Dx * fx + Dy * fy + Dz * fz
  if Z <= 1 then return nil, X, Y, Z end
  local u, v, iz = X / Z, Y / Z, 1 / Z
  return u, v, Z, (-sy + u * fx) * iz, (cy + u * fy) * iz, u * fz * iz, cp * (1 + u * u) - sp * v - d * cp * iz, -u * v,
    (sp * cy + v * fx) * iz, (sp * sy + v * fy) * iz, (-cp + v * fz) * iz, u * (sp + v * cp), -(1 + v * v) + d * iz
end
S.proj = proj

-- spot t in the camera's own frame: X right, Y up, Z ahead (yards); and their slopes by x, y, z, psi, phi
local function camx(x, y, z, psi, phi, d, tx, ty, tz)
  local cp, sp, cy, sy = cos(phi), sin(phi), cos(psi), sin(psi)
  local fx, fy, fz = cp * cy, cp * sy, sp
  local Dx, Dy, Dz = tx - (x - d * fx), ty - (y - d * fy), tz - (z + PIVOT - d * fz)
  local X = Dx * sy - Dy * cy
  local Y = -Dx * sp * cy - Dy * sp * sy + Dz * cp
  local Z = Dx * fx + Dy * fy + Dz * fz
  return X, Y, Z,
    -sy, cy, 0, -d * cp + cp * Z - sp * Y, 0,
    sp * cy, sp * sy, -cp, sp * X, d - Z,
    -fx, -fy, -fz, -cp * X, Y
end
S.camx = camx

-- a marker above or below the screen stands on its edge about where the line to it from the middle meets it: a
-- little further out, the further off the screen it is (as measured) - this many times as far. v: the tangent up to it
local function onEdge(v)
  local hh = scr.H / 2 - INSET
  local off = hh / (scr.F * abs(v))
  return off < 1 and 1 + INSET / hh * (1 - off) or 1
end

-- where marker t would stand as seen by the camera of you at x, y, z looking psi, tilted phi: screen units
-- from the screen's middle, and how - "seen", pinned to the "top" or "bottom" edge (along the line from the
-- middle), "behind" the camera (on the bottom edge), or to a "side" (x only)
local function expect(x, y, z, psi, phi, d, t)
  local X, Y, Z = camx(x, y, z, psi, phi, d, t.x, t.y, t.z)
  local hw, hh = scr.W / 2 - INSET, scr.H / 2 - INSET
  if Z > 1 then
    local px, py = scr.F * X / Z, scr.F * Y / Z
    local ax, ay = scr.cx - scr.W / 2 + px, scr.cy - scr.H / 2 + py
    if abs(ax) <= hw and abs(ay) <= hh then return px, py, "seen" end
    local sx, sy = hw / max(abs(px), 1e-9), hh / max(abs(py), 1e-9)
    if sy <= sx then return max(-hw, min(hw, px * sy * onEdge(Y / Z))), py * sy, py > 0 and "top" or "bottom" end
    return px > 0 and hw or -hw, nil, "side"
  end
  local a = atan2(X, Z)
  local bx = ((a >= 0) and pi or -pi) - a
  local px = (K.back or 580) * bx
  if abs(px) > hw or abs(bx) > BACK_END then return max(-hw, min(hw, px)), -hh, "corner" end
  return px, -hh, "behind"
end

-- where the camera would look from (x, y, z) to see marker r where it was
local function aim(x, y, z, r)
  local t = r.t
  local dx, dy = t.x - x, t.y - y
  if r.cl then
    -- (behind the camera: its way from straight behind; the tilt not known)
    return wrap(atan2(dy, dx) + ((r.x >= 0) and pi or -pi) - r.x / (K.back or 580)), -0.35
  end
  local e = atan2(t.z - z - PIVOT, sqrt(dx * dx + dy * dy))
  local phi = e - atan(r.v)
  return wrap(atan2(dy, dx) + atan(r.u * cos(phi))), phi
end

---------------------------------------------------------------------------------------------------
-- the filter: x, y, z, vx, vy (you), psi, om (which way the camera looks, how fast it turns), phi (its tilt)
---------------------------------------------------------------------------------------------------
local N = 8
local function I(i, j) return (i - 1) * N + j end

local function newFilter(x, y, z, psi, phi, cov, at)
  local f = { s = { x, y, z, 0, 0, psi, 0, phi }, P = {}, at = at, score = 0, good = 0 }
  local P = f.P
  for k = 1, N * N do P[k] = 0 end
  for k = 1, N do P[I(k, k)] = cov[k] end
  return f
end

-- carried forward to now; q: how much it may have changed - { you (speed), height, the camera's turning
-- (its speed), which way it looks, its tilt }
local function forward(f, now, q)
  local dt = now - f.at
  if dt <= 0 then return end
  if dt > 1 then dt = 1 end
  f.at = now
  local s, P = f.s, f.P
  s[1], s[2], s[6] = s[1] + s[4] * dt, s[2] + s[5] * dt, wrap(s[6] + s[7] * dt)
  for j = 1, N do
    P[I(1, j)] = P[I(1, j)] + dt * P[I(4, j)]
    P[I(2, j)] = P[I(2, j)] + dt * P[I(5, j)]
    P[I(6, j)] = P[I(6, j)] + dt * P[I(7, j)]
  end
  for i = 1, N do
    P[I(i, 1)] = P[I(i, 1)] + dt * P[I(i, 4)]
    P[I(i, 2)] = P[I(i, 2)] + dt * P[I(i, 5)]
    P[I(i, 6)] = P[I(i, 6)] + dt * P[I(i, 7)]
  end
  local qa, qz, qw, qpsi, qphi = q[1], q[2], q[3], q[4], q[5]
  local d2, d3 = dt * dt / 2, dt * dt * dt / 3
  P[I(1, 1)], P[I(2, 2)] = P[I(1, 1)] + qa * d3, P[I(2, 2)] + qa * d3
  P[I(1, 4)], P[I(4, 1)] = P[I(1, 4)] + qa * d2, P[I(4, 1)] + qa * d2
  P[I(2, 5)], P[I(5, 2)] = P[I(2, 5)] + qa * d2, P[I(5, 2)] + qa * d2
  P[I(4, 4)], P[I(5, 5)] = P[I(4, 4)] + qa * dt, P[I(5, 5)] + qa * dt
  P[I(3, 3)] = P[I(3, 3)] + qz * dt
  P[I(6, 6)] = P[I(6, 6)] + qw * d3 + qpsi * dt
  P[I(6, 7)], P[I(7, 6)] = P[I(6, 7)] + qw * d2, P[I(7, 6)] + qw * d2
  P[I(7, 7)] = P[I(7, 7)] + qw * dt
  P[I(8, 8)] = P[I(8, 8)] + qphi * dt
  -- (no less sure how fast the camera turns, or which way it looks, than it can be: unread for long, they'd grow
  -- past all reason)
  if P[I(7, 7)] > 16 or P[I(6, 6)] > 4 then
    local a, b = P[I(6, 6)] > 4 and sqrt(4 / P[I(6, 6)]) or 1, P[I(7, 7)] > 16 and sqrt(16 / P[I(7, 7)]) or 1
    for j = 1, N do
      P[I(6, j)], P[I(7, j)] = P[I(6, j)] * a, P[I(7, j)] * b
    end
    for i = 1, N do
      P[I(i, 6)], P[I(i, 7)] = P[I(i, 6)] * a, P[I(i, 7)] * b
    end
  end
end

-- one measurement, off by e from what the filter expects; h its slopes (pairs: which, how much); r its
-- error². Put right by it (unless dry); how far off it is (squared sigmas)
local PH = {}
local function update(f, e, h, r, dry)
  local P, s = f.P, f.s
  local S2 = r
  for i = 1, N do
    local v = 0
    for k = 1, #h, 2 do v = v + P[I(i, h[k])] * h[k + 1] end
    PH[i] = v
  end
  for k = 1, #h, 2 do S2 = S2 + h[k + 1] * PH[h[k]] end
  if S2 <= 0 then return math.huge end
  if not dry then
    for i = 1, N do s[i] = s[i] + PH[i] / S2 * e end
    for i = 1, N do
      local a = PH[i] / S2
      for j = 1, N do P[I(i, j)] = P[I(i, j)] - a * PH[j] end
    end
    s[6] = wrap(s[6])
    if s[7] > TURN_MAX then s[7] = TURN_MAX elseif s[7] < -TURN_MAX then s[7] = -TURN_MAX end
  end
  return e * e / S2
end

-- a marker's rows: what it says, put as up to two measurements { e, slopes (5: x y z psi phi), sigma }.
-- Seen: both tangents. Pinned to the top or bottom edge, the camera seeing it ahead: the way from the
-- screen's middle. On the bottom edge, behind the camera: how far its way is from straight behind (the
-- bottom edge's scale learnt). To a side, or behind the camera where the marker says ahead: nothing
local rowA, rowB = { 0, {}, 0 }, { 0, {}, 0 }
local function rows(q1, q2, q3, q4, q5, r)
  local kind = r.kind
  if kind ~= "seen" and kind ~= "top" and kind ~= "bottom" then return 0 end
  local t = r.t
  -- (read a moment ago, as you went: from where you were then - m1 yards further back the way the camera looks,
  -- m2 to its right)
  local m1, m2, w1, w2 = r.m1, r.m2, nil, nil
  if m1 then
    local c, sn = cos(q4), sin(q4)
    q1, q2, w1, w2 = q1 - c * m1 + sn * m2, q2 - sn * m1 - c * m2, sn * m1 + c * m2, sn * m2 - c * m1
  end
  local X, Y, Z, Xx, Xy, Xz, Xp, Xf, Yx, Yy, Yz, Yp, Yf, Zx, Zy, Zz, Zp, Zf = camx(q1, q2, q3, q4, q5, r.d, t.x, t.y, t.z)
  local A, B = rowA[2], rowB[2]
  if Z > 1 then
    local u, v, iz = X / Z, Y / Z, 1 / Z
    local ux, uy, uz, up, uf = (Xx - u * Zx) * iz, (Xy - u * Zy) * iz, (Xz - u * Zz) * iz, (Xp - u * Zp) * iz, (Xf - u * Zf) * iz
    local vx, vy, vz, vp, vf = (Yx - v * Zx) * iz, (Yy - v * Zy) * iz, (Yz - v * Zz) * iz, (Yp - v * Zp) * iz, (Yf - v * Zf) * iz
    if kind == "seen" then
      if m1 then up, vp = up + ux * w1 + uy * w2, vp + vx * w1 + vy * w2 end
      rowA[1], rowA[3], A[1], A[2], A[3], A[4], A[5] = r.u - u, SIG, ux, uy, uz, up, uf
      rowB[1], rowB[3], B[1], B[2], B[3], B[4], B[5] = r.v - v, SIG, vx, vy, vz, vp, vf
      return 2
    end
    local n2 = u * u + v * v
    if n2 < 0.01 then return 0 end
    rowA[1], rowA[3] = wrap(atan2(r.v, r.u) - atan2(v, u * onEdge(v))), PIN
    A[1], A[2], A[3] = (u * vx - v * ux) / n2, (u * vy - v * uy) / n2, (u * vz - v * uz) / n2
    A[4], A[5] = (u * vp - v * up) / n2, (u * vf - v * uf) / n2
    if m1 then A[4] = A[4] + A[1] * w1 + A[2] * w2 end
    return 1
  end
  if kind ~= "bottom" then return 0 end
  local h2 = X * X + Z * Z
  if h2 < 1 then return 0 end
  -- (the way from straight behind, as the marker's place on the bottom edge has it)
  local a = atan2(X, Z)
  local seenA = ((r.x >= 0) and pi or -pi) - r.x / (K.back or 580)
  rowA[1], rowA[3] = wrap(seenA - a), K.backSure and BACK_SIG or BACK_GUESS
  A[1], A[2], A[3] = (Z * Xx - X * Zx) / h2, (Z * Xy - X * Zy) / h2, (Z * Xz - X * Zz) / h2
  A[4], A[5] = (Z * Xp - X * Zp) / h2, (Z * Xf - X * Zf) / h2
  if m1 then A[4] = A[4] + A[1] * w1 + A[2] * w2 end
  return 1
end

-- (for the tests)
S._t = { rows = rows, rowA = rowA, rowB = rowB, K = K, scr = scr }
local T_ = S._t

local SLOTS = { 1, 2, 3, 6, 8 }
local hrow = {}
-- a marker put into the filter (dry: only how far off it is). Off by more than GATE: not believed
local function look(f, r, scale, dry)
  local s = f.s
  local n = rows(s[1], s[2], s[3], s[6], s[8], r)
  if n == 0 then return nil end
  local m = 0
  -- (how far off, both rows, before either's put in)
  for k = 1, n do
    local row = k == 1 and rowA or rowB
    for j = 1, 5 do hrow[2 * j - 1], hrow[2 * j] = SLOTS[j], row[2][j] end
    m = m + update(f, row[1], hrow, row[3] * row[3] * scale, true)
  end
  if dry or m > GATE then return m end
  for k = 1, n do
    if k == 2 then rows(s[1], s[2], s[3], s[6], s[8], r) end
    local row = k == 1 and rowA or rowB
    for j = 1, 5 do hrow[2 * j - 1], hrow[2 * j] = SLOTS[j], row[2][j] end
    update(f, row[1], hrow, row[3] * row[3] * scale)
  end
  return m
end

-- the game's word on your speed: standing still is the surest thing there is; running, how fast
local hspd, hrun, hom = { 4, 1 }, { 4, 0, 5, 0 }, { 7, 1 }
local function speed(f, spd)
  local s = f.s
  if spd < 0.05 then
    hspd[1], hspd[2] = 4, 1
    update(f, -s[4], hspd, 0.04)
    hspd[1] = 5
    update(f, -s[5], hspd, 0.04)
    return
  end
  local v = sqrt(s[4] * s[4] + s[5] * s[5])
  if v > 0.5 then
    hrun[2], hrun[4] = s[4] / v, s[5] / v
    update(f, spd - v, hrun, 0.25)
  end
end

-- running with the keys, the camera behind you (turned by the right mouse button, or by the keys): you go
-- the way it looks (turned by the keys you hold: backwards, sideways). off: that turn; spd: how fast
local hgo = { 4, 1, 6, 0 }
local function heading(f, spd, off)
  local s = f.s
  local a = s[6] + off
  local c, sn = cos(a), sin(a)
  local r = (spd * 0.15) ^ 2 + 0.1
  hgo[1], hgo[3], hgo[4] = 4, 6, spd * sn
  update(f, spd * c - s[4], hgo, r)
  hgo[1], hgo[4] = 5, -spd * cos(s[6] + off)
  update(f, spd * sin(s[6] + off) - s[5], hgo, r)
end

local function doubtOf(f)
  return sqrt(max(f.P[I(1, 1)], f.P[I(2, 2)]))
end

-- the camera's way lost (turned while no marker was seen): taken again from marker r as seen from where you're
-- thought to be - where you are kept as it is. Seen: its way and tilt; pinned to the top edge, or behind the
-- camera: its way, the tilt as known (or as one mostly is). (On the bottom edge it can't be one in front, below
-- it: not looking up that far)
local function wayFrom(t, r, s, far, phi)
  local te = (t.z - s[3] - PIVOT) / far
  local w = atan2(t.y - s[2], t.x - s[1])
  if r.kind == "bottom" then
    local a = ((r.x >= 0) and pi or -pi) - r.x / (K.back or 580)
    local sa, ca, cp = sin(a), cos(a), cos(phi)
    local A = sqrt(ca * ca + sa * sa * cp * cp)
    return w + atan2(sa * cp, ca) + asin(max(-1, min(1, sa * sin(phi) * te / A)))
  end
  local k = r.u / r.v
  local ks = k * sin(phi)
  return w + asin(max(-1, min(1, k * cos(phi) * te / sqrt(1 + ks * ks)))) - atan(ks)
end
local function anchor(f, r)
  if not scr.F then return false end
  local s, P = f.s, f.P
  local t = r.t
  local far = max(sqrt((t.x - s[1]) ^ 2 + (t.y - s[2]) ^ 2), 100)
  local place = doubtOf(f) / far
  if r.kind == "seen" then
    s[6], s[8] = aim(s[1], s[2], s[3], r)
    for _, i in ipairs({ 6, 7, 8 }) do for j = 1, N do P[I(i, j)], P[I(j, i)] = 0, 0 end end
    -- (as sure of its way as where you are makes the marker's way: some yards across that far)
    P[I(6, 6)], P[I(7, 7)], P[I(8, 8)] = place * place + 1e-4, 1, place * place + 1e-4
    s[7] = 0
    return true
  end
  local phi, sd = s[8], sqrt(max(P[I(8, 8)], 0))
  if sd > 0.3 or phi > 0.6 or phi < -1.5 then phi, sd = TILT, 0.3 end
  if r.kind == "bottom" then
    if atan2(t.z - s[3] - PIVOT, far) < phi - atan((scr.H / 2 - INSET) / scr.F) + 0.15 then return false end
  elseif r.kind ~= "top" or r.v <= 0 or sd > 0.15 then
    return false
  end
  local psi = wayFrom(t, r, s, far, phi)
  local by = (wrap(wayFrom(t, r, s, far, phi + 0.05) - psi)) / 0.05 * sd
  local b = r.kind == "top" and PIN or K.backSure and BACK_SIG or BACK_GUESS
  for _, i in ipairs({ 6, 7, 8 }) do for j = 1, N do P[I(i, j)], P[I(j, i)] = 0, 0 end end
  s[6], s[7], s[8] = wrap(psi), 0, phi
  P[I(6, 6)], P[I(7, 7)], P[I(8, 8)] = min(place * place + by * by + b * b + 1e-4, 0.06), 1, sd * sd + 1e-4
  return true
end
local function lostWay(f) return f.P[I(6, 6)] > LOOSE * LOOSE end
-- which way the camera may look, from marker r on the top or bottom edge, tilted phi (nil: no telling)
local function wayAt(s, r, phi)
  local t = r.t
  if r.kind == "seen" then return (aim(s[1], s[2], s[3], r)) end
  if r.kind ~= "bottom" and not (r.kind == "top" and r.v > 0) then return end
  return wayFrom(t, r, s, max(sqrt((t.x - s[1]) ^ 2 + (t.y - s[2]) ^ 2), 100), phi)
end

---------------------------------------------------------------------------------------------------
-- a first fix: x y z psi phi from the markers of the last few seconds, the camera still meanwhile
---------------------------------------------------------------------------------------------------
local A5, b5, M5 = {}, {}, {}
local function solve5(A, b)
  for i = 1, 5 do
    M5[i] = M5[i] or {}
    for j = 1, 5 do M5[i][j] = A[(i - 1) * 5 + j] end
    M5[i][6] = b[i]
  end
  for c = 1, 5 do
    local p, best = c, abs(M5[c][c])
    for r = c + 1, 5 do if abs(M5[r][c]) > best then p, best = r, abs(M5[r][c]) end end
    if best < 1e-15 then return end
    M5[c], M5[p] = M5[p], M5[c]
    for r = c + 1, 5 do
      local k = M5[r][c] / M5[c][c]
      for j = c, 6 do M5[r][j] = M5[r][j] - k * M5[c][j] end
    end
  end
  local x = {}
  for i = 5, 1, -1 do
    local v = M5[i][6]
    for j = i + 1, 5 do v = v - M5[i][j] * x[j] end
    x[i] = v / M5[i][i]
  end
  return x
end

-- the misfit (squared sigmas) at q, and the normal equations (A5, b5)
local function normal(q, list, prior)
  for k = 1, 25 do A5[k] = 0 end
  for k = 1, 5 do b5[k] = 0 end
  local cost = 0
  for _, r in ipairs(list) do
    local n = rows(q[1], q[2], q[3], q[4], q[5], r)
    if n == 0 and not r.cl then return math.huge end
    for k = 1, n do
      local row = k == 1 and rowA or rowB
      local e, J, w = row[1], row[2], 1 / (row[3] * row[3])
      cost = cost + e * e * w
      for i = 1, 5 do
        b5[i] = b5[i] + J[i] * e * w
        for j = 1, 5 do A5[(i - 1) * 5 + j] = A5[(i - 1) * 5 + j] + J[i] * J[j] * w end
      end
    end
  end
  -- (your height near the dungeon's; the camera tilted as one mostly is - markers behind it alone tell little of
  -- either)
  local wz = 1 / (prior.zs * prior.zs)
  local ez, ef = prior.z - q[3], TILT - q[5]
  cost = cost + ez * ez * wz + ef * ef * TILT_W
  A5[13], b5[3] = A5[13] + wz, b5[3] + ez * wz
  A5[25], b5[5] = A5[25] + TILT_W, b5[5] + ef * TILT_W
  -- (where you were a moment ago, or came in: near that)
  if prior.xs then
    local wx = 1 / (prior.xs * prior.xs)
    local ex, ey = prior.x - q[1], prior.y - q[2]
    cost = cost + (ex * ex + ey * ey) * wx
    A5[1], b5[1], A5[7], b5[2] = A5[1] + wx, b5[1] + ex * wx, A5[7] + wx, b5[2] + ey * wx
  end
  return cost
end

-- a search is some dozens of fits, a fit some dozens of steps: so many of them a frame, the rest of the search in the
-- frames after (K.work: a coroutine; what's found carried on by what you did meanwhile)
local SHARE = 50
local steps = 0
local function breathe()
  steps = steps + 1
  if steps >= SHARE and K.work and K.work.on then coroutine.yield() end
end
local function goOn()
  local w = K.work
  if not w then return end
  steps, w.on = 0, true
  local ok, err = coroutine.resume(w.co, w.at)
  w.on = false
  if K.work == w and (not ok or coroutine.status(w.co) == "dead") then K.work = nil end
  if not ok then error(err, 0) end
end
local function begin(fn, now)
  K.work = { co = coroutine.create(fn), at = now }
  goOn()
end

local function fitFrom(start, list, prior)
  local q = { start[1], start[2], start[3], start[4], start[5] }
  local cost = normal(q, list, prior)
  if cost == math.huge then return end
  local A, b = {}, {}
  local lambda, dull = 1e-3, 0
  for _ = 1, 40 do
    for k = 1, 25 do A[k] = A5[k] end
    for k = 1, 5 do b[k] = b5[k] end
    breathe()   -- (nothing shared - A5, b5 - kept over it)
    for i = 1, 5 do A[(i - 1) * 6 + 1] = A5[(i - 1) * 6 + 1] * (1 + lambda) + 1e-9 end
    local dq = solve5(A, b)
    if not dq then return end
    local q2 = { q[1] + dq[1], q[2] + dq[2], q[3] + dq[3], wrap(q[4] + dq[4]), q[5] + dq[5] }
    local c2 = normal(q2, list, prior)
    if c2 < cost then
      -- (hardly better, time and again: near enough)
      dull = cost - c2 < 0.01 and dull + 1 or 0
      q, cost, lambda = q2, c2, max(lambda / 10, 1e-9)
      if dull >= 3 or abs(dq[1]) + abs(dq[2]) + abs(dq[3]) < 0.005 and abs(dq[4]) + abs(dq[5]) < 1e-7 then break end
    else
      -- (no better, by nothing: there already)
      if c2 - cost < 1e-6 * (1 + cost) then break end
      normal(q, list, prior)
      lambda = lambda * 10
      if lambda > 1e9 then break end
    end
  end
  normal(q, list, prior)
  -- (how sure: the normal equations' inverse, x and y)
  local cov = { m = {} }
  for i = 1, 5 do
    local e = { 0, 0, 0, 0, 0 }
    e[i] = 1
    local x = solve5(A5, e)
    if not x then return end
    cov[i], cov.m[i] = x[i], x
  end
  return q, cost, cov
end

-- a filter going from a fix (q, how sure: cov, whole - how its errors go together too: twice that, and a little
-- more), as fast as you go
local function filterFrom(q, cov, now, vx, vy, vv)
  local f = newFilter(q[1], q[2], q[3], q[4], q[5], { 1, 1, 4, vv, vv, 1e-5, 0.25, 1e-5 }, now)
  for i = 1, 5 do
    for j = 1, 5 do
      local k = I(SLOTS[i], SLOTS[j])
      f.P[k] = f.P[k] + 2 * cov.m[i][j]
    end
  end
  f.s[4], f.s[5] = vx, vy
  return f
end

-- the dungeon's parts (K.areas: { x0, y0, x1, y1, z, zs }: its box; or where it lies far apart, a box and a height
-- for each part, the ground's in it where known - RaidMaps.lua): is a place in one of them, give or take `room` yards
local function within(x, y, room)
  for _, a in ipairs(K.areas) do
    if x > a[1] - room and x < a[3] + room and y > a[2] - room and y < a[4] + room then return true end
  end
  return false
end
-- how high the ground is at x, y in part a; nil: nothing to stand on there, nor next to it. (Not known in that part:
-- the height given for it)
local function cellOf(g, r, c)
  if r < 0 or c < 0 or c >= g[4] then return end
  local b = g[7]:byte(r * g[4] + c + 1)
  if b and b ~= 32 then return g[5] + (b - (b > 92 and 36 or 35)) * g[6] end
end
local function groundAt(a, x, y)
  local g = a.ground
  if not g then return a[5] end
  local r, c = floor((g[1] - x) / g[3]), floor((g[2] - y) / g[3])
  local z = cellOf(g, r, c)
  if z then return z end
  local sum, n = 0, 0
  for i = -1, 1 do
    for j = -1, 1 do
      z = cellOf(g, r + i, c + j)
      if z then sum, n = sum + z, n + 1 end
    end
  end
  return n > 0 and sum / n or nil
end
-- the part a place is in, or nearest to (z: its height, where known)
local function areaOf(x, y, z)
  local best, bd = K.areas[1], nil
  for _, a in ipairs(#K.areas > 1 and K.areas or {}) do
    local dx, dy = max(a[1] - x, 0, x - a[3]), max(a[2] - y, 0, y - a[4])
    local dz = z and z - (groundAt(a, x, y) or a[5]) or 0
    local d = dx * dx + dy * dy + dz * dz
    if not bd or d < bd then best, bd = a, d end
  end
  return best
end
-- (in a part far from the flight masters, all of them one way from it: where you are can't be told as surely; on ground
-- that's known, nowhere else on it fitting (K.only), it's mostly surer than it's thought)
local function farther(q)
  local m = K.mid2
  return m and (q[1] - m[1]) ^ 2 + (q[2] - m[2]) ^ 2 < 1500 * 1500 and 2 or K.only and 1.4 or 1
end
-- the parts to look in: those that have the game's name for the place (a while: it may be wrong; always: whenever);
-- else all
local function partsNow(now, always)
  if #K.areas > 1 and (always or now - (K.findingAt or now) < 8) then
    local name, some = plain(call(GetSubZoneText)), {}
    for _, a in ipairs(type(name) == "string" and name ~= "" and K.areas or {}) do
      local has = false
      for _, n in ipairs(a.subs or {}) do has = has or n == name end
      if has then some[#some + 1] = a end
    end
    -- (and those you've been found in by that name)
    for a in pairs(#some > 0 and K.nameIn[name] or {}) do some[#some + 1] = a end
    if #some > 0 then return some end
  end
  return K.areas
end
-- does the game's name for the place say you're in another part than q is in
local function namedOff(q, now)
  local parts = partsNow(now, true)
  if parts == K.areas then return false end
  local here = areaOf(q[1], q[2], q[3])
  for _, a in ipairs(parts) do if a == here then return false end end
  return true
end
-- (found, looked for all over: where the name still says otherwise, it's this part's name too)
local function heedName(q, now)
  if #K.areas > 1 and namedOff(q, now) then
    local name = plain(call(GetSubZoneText))
    K.nameIn[name] = K.nameIn[name] or {}
    K.nameIn[name][areaOf(q[1], q[2], q[3])] = true
  end
end

-- the markers to fix from: the last of each flight master's, seen (or pinned, the clamp known) since the
-- camera last turned (and not too long ago, if you've moved)
local function fixList(now, own)
  local since = max(now - WINDOW, K.turnAt or 0)
  if K.moveAt and now - K.moveAt < WINDOW then since = max(since, now - 1, own and K.strayAt or 0) end
  local by, list, seen = {}, {}, 0
  for i = #K.recent, 1, -1 do
    local r = K.recent[i]
    if r.at < since then break end
    if not by[r.t] and r.kind ~= "side" and r.kind ~= "corner" then
      by[r.t] = true
      list[#list + 1] = r
      if not r.cl then seen = seen + 1 end
      if #list >= FIT_MOST then break end
    end
  end
  return list, seen
end

-- a filter going from a fix, you going the way the keys have it
local function goFrom(q, cov, now)
  local vx, vy = 0, 0
  if K.vel then
    local c, sn = cos(q[4]), sin(q[4])
    vx, vy = c * K.vel[1] - sn * K.vel[2], sn * K.vel[1] + c * K.vel[2]
  end
  return filterFrom(q, cov, now, vx, vy, (K.vel or not K.moving) and 2 or 25)
end

-- a filter going from a fix from the markers up to a moment ago (was: then): as far on as you've gone since; the camera
-- turned since, its way taken again from the next marker
local function stamp(now) return { at = now, turn = K.turnAt or 0, oa = K.oa, os = K.os } end
local function carried(q, cov, was, now)
  local c, sn, a, b = cos(q[4]), sin(q[4]), K.oa - was.oa, K.os - was.os
  local f = goFrom({ q[1] + c * a - sn * b, q[2] + sn * a + c * b, q[3], q[4], q[5] }, cov, now)
  if (K.turnAt or 0) ~= was.turn then
    local P, by = f.P, a * a + b * b + (now - was.at) ^ 2
    P[I(1, 1)], P[I(2, 2)], P[I(6, 6)], P[I(8, 8)] = P[I(1, 1)] + by, P[I(2, 2)] + by, P[I(6, 6)] + 1, P[I(8, 8)] + 0.1
  end
  return f
end

-- a marker read as you went: from where you were then
local function asWent(r)
  local m1, m2 = K.oa - (r.oa or K.oa), K.os - (r.os or K.os)
  if abs(m1) + abs(m2) <= 0.05 then return r end
  return { t = r.t, at = r.at, d = r.d, cl = r.cl, u = r.u, v = r.v, x = r.x, kind = r.kind, m1 = m1, m2 = m2 }
end

-- how far you may be by now from where you were thought to be (a hint): as far as you've gone since
local function hintDoubt(h, now)
  return max(h.sd or 0, 15) + (h.went and K.went - h.went or RUN * (now - (h.at or now)))
end

-- fitted from start; one that doesn't fit, but for one marker of several (taken for another's, say): without it
local function fitWell(start, list, prior, rows_)
  local q, cost, cov = fitFrom(start, list, prior)
  if not q or cost <= FIT * FIT * rows_ or #list < 7 then return q, cost, cov, rows_, list end
  local worst, most, part = nil, 0, 0
  for k, r in ipairs(list) do
    local n, c = rows(q[1], q[2], q[3], q[4], q[5], r), 0
    if n >= 1 then c = (rowA[1] / rowA[3]) ^ 2 end
    if n == 2 then c = c + (rowB[1] / rowB[3]) ^ 2 end
    if c > most then worst, most, part = k, c, n end
  end
  if not worst or most < cost * 0.3 then return q, cost, cov, rows_, list end
  local rest = {}
  for k, r in ipairs(list) do if k ~= worst then rest[#rest + 1] = r end end
  local q2, cost2, cov2 = fitFrom(q, rest, prior)
  if not q2 or cost2 > FIT * FIT * (rows_ - part) then return q, cost, cov, rows_, list end
  return q2, cost2, cov2, rows_ - part, rest
end

-- where to try from: the middle of each part of the dungeon, round the middle of the big ones, (more:) other places
local function startsFrom(more, parts)
  local starts = {}
  for _, p in ipairs(more or {}) do starts[#starts + 1] = p end
  for _, a in ipairs(parts) do
    local ax, ay, sx, sy = (a[1] + a[3]) / 2, (a[2] + a[4]) / 2, (a[3] - a[1]) / 4, (a[4] - a[2]) / 4
    starts[#starts + 1] = { ax, ay, a[5], area = a }
    -- (of several parts: round the middle of the big ones, from two sides)
    local round = #K.areas == 1 and { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } or min(sx, sy) > 100 and { { -1, 1 }, { 1, -1 } } or {}
    for _, c in ipairs(round) do starts[#starts + 1] = { ax + c[1] * sx, ay + c[2] * sy, a[5], area = a } end
  end
  return starts
end

-- the ground known in part a: you on it - its height where the fit (q) has you, fitted again from there, till it stays
-- (x, y, xs: near that place too). nil: nothing to stand on there
local function settled(a, q, list, rows_, x, y, xs)
  local cost, cov, n
  for k = 1, 5 do
    local gz = groundAt(a, max(a[1], min(a[3], q[1])), max(a[2], min(a[4], q[2])))
    if not gz and k > 2 then return end
    local x0, y0 = q[1], q[2]
    q, cost, cov, n = fitWell(q, list, { z = gz or a[5], zs = gz and STAND or a[6], x = x, y = y, xs = xs }, rows_)
    if not q then return end
    if gz and abs(q[1] - x0) + abs(q[2] - y0) < 3 then break end
  end
  if groundAt(a, q[1], q[2]) then return q, cost, cov, n end
end

-- the markers (list: rows_ rows, first: one seen) fitted from each of the starts: into so = { best, second (elsewhere) }
local function tryFrom(p, list, rows_, first, so)
  local prior = K.prior
  local pr = #K.areas > 1 and p.area and { z = p.area[5], zs = p.area[6] } or prior
  -- (a small part: about its middle)
  local wide = pr ~= prior and max(p.area[3] - p.area[1], p.area[4] - p.area[2])
  if wide and wide < 200 then pr.x, pr.y, pr.xs = (p.area[1] + p.area[3]) / 2, (p.area[2] + p.area[4]) / 2, wide / 2 end
  local z, psi, phi = p[3] or pr.z, p[4], p[5]
  if not psi then psi, phi = aim(p[1], p[2], z, first) end
  local q, cost, cov, n = fitWell({ p[1], p[2], z, psi, phi }, list, pr, rows_)
  local a = p.area
  if q and a and #K.areas > 1 then
    if q[1] < a[1] - 60 or q[1] > a[3] + 60 or q[2] < a[2] - 60 or q[2] > a[4] + 60 then return end
    if a.ground then
      q, cost, cov, n = settled(a, q, list, rows_)
      if not q then return end
    end
  end
  if not (q and within(q[1], q[2], 60) and cov[1] > 0 and cov[2] > 0) then return end
  local c = { q = q, cost = cost, cov = cov, n = n, part = a }
  local function into(o)
    local best = o.best
    local far = best and (best.q[1] - q[1]) ^ 2 + (best.q[2] - q[2]) ^ 2 > 400
    if not best or cost < best.cost then
      if far then o.second = best end
      o.best = c
    elseif far and (not o.second or cost < o.second.cost) then
      o.second = c
    end
  end
  into(so)
  -- (each part's own: which of two that fit as well is told by the part)
  if a and #K.areas > 1 then
    so.by = so.by or {}
    so.by[a] = so.by[a] or {}
    into(so.by[a])
  end
end
-- one found on the ground from markers all off the screen: another place on it, higher up or lower down, that they
-- fit as well (they say more of where you are the surer your height is)? Looked for from there
local function another(c, list, rows_)
  local a, q = c.part, c.q
  if not (a and a.ground) then return false end
  for _, dz in ipairs({ -45, 45, -95, 95 }) do
    local q2 = fitWell({ q[1], q[2], q[3] + dz, q[4], q[5] }, list, { z = q[3] + dz, zs = 5 }, rows_)
    if q2 and q2[1] > a[1] - 30 and q2[1] < a[3] + 30 and q2[2] > a[2] - 30 and q2[2] < a[4] + 30 then
      local q3, cost = settled(a, q2, list, rows_)
      if q3 and cost < c.cost * 2 + 12 and (q3[1] - q[1]) ^ 2 + (q3[2] - q[2]) ^ 2 > 400 then return true end
    end
  end
  return false
end
-- is the best of a search the only one that fits you (nothing elsewhere fits nearly as well)
local function lone(o) return not o.second or o.second.cost > o.best.cost * 2 + 12 end
-- two parts of the dungeon that fit as well (one over the other, the markers all off the screen: they say little of
-- your height), a moment on end: the part you were in last, else the one you're mostly in. nil: not told
local function tieBreak(so, now)
  if not (so.by and so.best and so.second) or lone(so) then K.tie = nil return end
  K.tie = K.tie and now - K.tie[2] < 1.5 and { K.tie[1], now } or { now, now }
  if now - K.tie[1] < 1 then return end
  local function good(a)
    local o = a and so.by[a]
    return o and o.best and o.best.cost <= so.best.cost * 2 + 12 and lone(o) and o.best or nil
  end
  local c = good(K.lastPart)
  for _, a in ipairs(c and {} or K.areas) do
    c = good(a)
    if c then break end
  end
  return c
end

-- tried from the dungeon's middle, its corners' and where you were last: the best fit, if it's a good one,
-- the only one, and in the dungeon - or the one near where you were last, where nothing else fits clearly
-- better. Sets the filter going from it
local function fix(now)
  local list, seen = fixList(now, true)
  local rows_, first, back = 0, nil, nil
  for i, r in ipairs(list) do
    rows_ = rows_ + (r.cl and 1 or 2)
    if not r.cl and not first then first = r end
    if r.kind == "bottom" and not back then back = r end
    list[i] = asWent(r)
  end
  first = first or back
  local hints, was = K.hint and { K.hint } or K.doors, stamp(now)
  if rows_ < (hints and 5 or 7) or not first then K.judges = false return end
  -- (spread enough round you, as seen from the dungeon's middle)
  local m = K.mid
  local lo, hi = math.huge, -math.huge
  local w0 = atan2(list[1].t.y - m[2], list[1].t.x - m[1])
  for _, r in ipairs(list) do
    local w = wrap(atan2(r.t.y - m[2], r.t.x - m[1]) - w0)
    lo, hi = min(lo, w), max(hi, w)
  end
  if hi - lo < 0.05 then K.judges = false return end
  local prior = K.prior
  local function inside(q) return within(q[1], q[2], 60) end
  local best, second, near
  if rows_ >= 7 then
    local h, more = K.hint, {}
    if h then more[1] = { h[1], h[2], h.z, area = areaOf(h[1], h[2], h.z) } end
    -- (and from the best few of the filters finding you meanwhile, as they have it)
    for k = 1, min(4, K.hyps and #K.hyps or 0) do
      local f = K.hyps[k].s
      more[#more + 1] = { f[1], f[2], f[3], f[6], f[8], area = areaOf(f[1], f[2], f[3]) }
    end
    local so = {}
    for _, p in ipairs(startsFrom(more, partsNow(now))) do tryFrom(p, list, rows_, first, so) end
    best, second = so.best, so.second
    now = GetTime()
    local told = tieBreak(so, now)
    if told then best, second = told, nil end
  end
  -- (where you were last - or came in: you're not far from it, most likely)
  for _, hint in ipairs(hints or {}) do
    local sd = hintDoubt(hint, now)
    local tries = { false }
    if #K.areas > 1 then
      -- (on the ground of each part there: the one at that height, where it's known)
      tries = {}
      for _, a in ipairs(K.areas) do
        local z = hint[1] > a[1] - 30 and hint[1] < a[3] + 30 and hint[2] > a[2] - 30 and hint[2] < a[4] + 30 and groundAt(a, hint[1], hint[2])
        if z and (not hint.z or abs(z - hint.z) < 60) then tries[#tries + 1] = { a, z } end
      end
    end
    for _, t in ipairs(tries) do
      local pr = { z = prior.z, zs = prior.zs, x = hint[1], y = hint[2], xs = sd }
      if t then pr.z, pr.zs = t[2], t[1].ground and STAND or t[1][6] elseif hint.z then pr.z, pr.zs = hint.z, min(prior.zs, max(12, sd / 2)) end
      local psi, phi = aim(hint[1], hint[2], pr.z, first)
      local q, cost, cov, n = fitWell({ hint[1], hint[2], pr.z, psi, phi }, list, pr, rows_)
      if q and t and t[1].ground then q, cost, cov, n = settled(t[1], q, list, rows_, hint[1], hint[2], sd) end
      if q and inside(q) and cov[1] > 0 and cov[2] > 0 and (q[1] - hint[1]) ^ 2 + (q[2] - hint[2]) ^ 2 < 9 * sd * sd
        and cost <= FIT * FIT * n and (not best or cost < best.cost + 10) and (not near or cost < near.cost) then
        near = { q = q, cost = cost, cov = cov, n = n }
      end
    end
  end
  now = GetTime()
  -- (it fits a good deal worse than another place: not at once)
  if near and best and near.cost > best.cost + 6 then
    K.nearAt = K.nearAt and now - K.nearAt < 4 and K.nearAt or now
    if now - K.nearAt < 1.5 then near = nil end
  end
  local got = near or best
  if not got then K.judges = false return end
  local fit = sqrt(got.cost / got.n)
  -- (the markers since the camera stood still fit you somewhere: the filters finding you aren't taken
  -- meanwhile - this is surer, all of them at once. Where it is, roughly, kept a while: a filter taken
  -- later must be there too)
  K.judges = fit <= FIT
  local doubt = sqrt(max(got.cov[1], got.cov[2]))
  if K.judges then K.near = { got.q[1], got.q[2], doubt, now } end
  local alone = near ~= nil or not second or second.cost > best.cost * 2 + 12
  S.log(fmt("F,%.3f,%d,%d,%.2f,%.1f,%s,%.1f,%.1f,%.1f,%.3f,%.3f", now - K.t0, #list, seen, fit, doubt, near and "h" or alone and "1" or "0",
    got.q[1], got.q[2], got.q[3], got.q[4], got.q[5]))
  K.only = not near and alone and K.areas[1].ground ~= nil
  if fit > FIT or doubt > FIRM * farther(got.q) or not alone then return end
  if seen == 0 and not near then
    if now < (K.nextProbe or 0) then return end
    K.nextProbe = now + 0.6
    if another(got, list, rows_) then return end
    now = GetTime()
  end
  K.f, K.only, K.rival = carried(got.q, got.cov, was, now), not near and K.areas[1].ground ~= nil, nil
  heedName(got.q, now)
  -- (made sure of a moment, where the dungeon has other parts it could be)
  if #K.areas > 1 then K.suspect, K.swift = now + 3, max(K.swift or 0, now + 3) end
  K.found, K.good, K.doubts, K.fixedAt, K.hyps = true, #list, 0, now, nil
  K.hint, K.doors = nil, nil
end

---------------------------------------------------------------------------------------------------
-- finding you as the camera turns: a filter from each of many spots round the dungeon, each turned the
-- way that sees the first marker where it was; every marker after into all of them. The one that fits
-- best, sure enough and the others far worse (or gone the same way), is you
---------------------------------------------------------------------------------------------------
local HYPS = {
  most = 150,       -- filters at most
  judge = 50,       -- yards: a filter's markers count against it once it's this sure where you are
  bad = 6,          -- (squared sigmas a marker, on the whole) a filter fitting worse is let go of
  ahead = 1.5,      -- ... the best better than this than any other elsewhere, all of them sure: it's you
  well = 1.5,       -- (squared sigmas a marker) ... and fitting better than this itself
  recent = 1,       -- seconds: a filter's fit is its markers' of about this long ago on
  settled = 0.6,    -- seconds at least of the filters before one is taken
}

T_.fitFrom, T_.fixList, T_.normal, T_.newFilter = fitFrom, fixList, normal, newFilter

-- the camera's way lost, and no one marker telling it (looking far down, say: all on the top edge): from all of
-- them since it stood still, you where you're thought to be, about
local function reway(now)
  local list = fixList(now, true)
  local n = 0
  for i, r in ipairs(list) do n, list[i] = n + (r.cl and 1 or 2), asWent(r) end
  if #list < 3 or n < 4 then return false end
  local f = K.f
  local s = f.s
  local pr = { z = s[3], zs = sqrt(f.P[I(3, 3)]) + 2, x = s[1], y = s[2], xs = doubtOf(f) + 2 }
  local best, other
  for _, phi in ipairs({ -0.15, -0.5, -0.9 }) do
    local psi
    for _, r in ipairs(list) do
      psi = wayAt(s, r, phi)
      if psi then break end
    end
    local q, cost, cov, k = nil, nil, nil, nil
    if psi then q, cost, cov, k = fitWell({ s[1], s[2], s[3], wrap(psi), phi }, list, pr, n) end
    if q and cov[1] > 0 and cov[2] > 0 and cov[4] > 0 then
      local c = { q = q, cost = cost, cov = cov, n = k }
      if best and abs(wrap(best.q[4] - q[4])) < 0.1 then
        if cost < best.cost then best = c end
      elseif not best or cost < best.cost then
        best, other = c, best
      elseif not other or cost < other.cost then
        other = c
      end
    end
  end
  if not best or best.cost > FIT * FIT * best.n or best.cov[4] > 0.01 or (other and other.cost < best.cost * 2 + 12) then return false end
  S.log(fmt("w,%.3f,%d,%.2f,%.1f,%.1f,%.3f,%.3f", now - K.t0, #list, sqrt(best.cost / best.n), best.q[1], best.q[2], best.q[4], best.q[5]))
  K.f = goFrom(best.q, best.cov, now)
  return true
end

-- found, the camera still a while: the markers since, all at once, from where the filter has you. Where they
-- fit clearly better a little way off (the filter gone astray, yet sure of itself - as one may, its slopes
-- taken where it was wrong), you're taken from them
local function refix(now)
  local list, seen = fixList(now)
  local n = 0
  -- (a place a good way off found a moment ago: found again from the markers read since only)
  local j = K.jump
  if j and now - j[3] > 3 then j, K.jump = nil, nil end
  if j then
    local new = {}
    seen = 0
    for _, r in ipairs(list) do
      if r.at > j[3] then
        new[#new + 1] = r
        if not r.cl then seen = seen + 1 end
      end
    end
    list = new
  end
  for _, r in ipairs(list) do n = n + (r.cl and 1 or 2) end
  if seen < 2 or n < 9 then return end
  local s = K.f.s
  -- (going: a marker read a moment ago is seen from here as one of a flight master as much further on)
  if now - (K.moveAt or -10) < WINDOW then
    for i, r in ipairs(list) do
      local dt, t = now - r.at, r.t
      list[i] = { t = { x = t.x + s[4] * dt, y = t.y + s[5] * dt, z = t.z }, at = r.at, d = r.d, cl = r.cl, u = r.u, v = r.v, x = r.x, kind = r.kind }
    end
  end
  local here = { s[1], s[2], s[3], s[6], s[8] }
  local was = normal(here, list, K.prior)
  local q, cost, cov, left, kept = fitWell(here, list, K.prior, n)
  -- (one of them left out: how the others fit you as you're thought to be)
  if kept and #kept < #list then was, n = normal(here, kept, K.prior), left end
  if not q or was - cost < 25 or sqrt(cost / n) > FIT or not (cov[1] > 0 and cov[2] > 0) then return end
  if sqrt(max(cov[1], cov[2])) > FIRM then return end
  -- (a good way off where you're thought to be: believed once it's found there twice, from other markers each time)
  if sqrt((q[1] - s[1]) ^ 2 + (q[2] - s[2]) ^ 2) > JUMP_SURE + 2 * doubtOf(K.f) then
    local dt = j and now - j[3] or 0
    if not j or sqrt((q[1] - j[1] - s[4] * dt) ^ 2 + (q[2] - j[2] - s[5] * dt) ^ 2) > JUMP_SURE then
      K.jump = { q[1], q[2], now }
      return
    end
  end
  K.jump = nil
  S.log(fmt("Q,%.3f,%d,%.1f,%.1f,%.1f,%.1f,%.1f,%.3f,%.3f", now - K.t0, #list, min(was, 99999), cost, q[1], q[2], q[3], q[4], q[5]))
  K.f = filterFrom(q, cov, now, s[4], s[5], 1)
end
-- found, yet something says you're elsewhere: the markers far off time and again, a loading screen, another place's
-- name (K.suspect: till when to look) - through a portal, up or down a lift, a long fall, the filter would hang on
-- where it had you, bending all else to it. The markers since the camera stood still, all at once: do they fit you
-- about where you're thought to be? If not at all, tried from all over the dungeon (a few starts a frame), and where
-- they fit you well, in one place alone, you're there
local lose     -- (below)
local function check(now)
  local list, seen = fixList(now, true)
  local n, first, back, was = 0, nil, nil, stamp(now)
  for i, r in ipairs(list) do
    n = n + (r.cl and 1 or 2)
    if not r.cl and not first then first = r end
    if r.kind == "bottom" and not back then back = r end
    list[i] = asWent(r)
  end
  first = first or back
  if #list < 4 or n < 7 or not first then return end
  K.nextLook = now + 0.15
  local s = K.f.s
  local here0 = { s[1], s[2], s[3], s[6], s[8] }
  local near = doubtOf(K.f) + 6
  local _, cost, _, left = fitWell(here0, list, { z = s[3], zs = 12, x = s[1], y = s[2], xs = near }, n)
  cost = cost or math.huge
  -- (the game's name for the place says you're in another part of the dungeon than you're thought to be: looked for
  -- there, and believed if they fit you there too)
  local parts, here, named = partsNow(now, true), areaOf(here0[1], here0[2], here0[3]), namedOff(here0, now)
  -- (they fit you here, but where that is isn't sure yet: does another place fit them better, time and again?)
  local rival = false
  if not named then
    -- (they do: nothing more to look for)
    if cost <= 2.5 * (left or n) then
      K.astray = nil
      if n >= 10 then K.suspect = nil end
      if near < UNSURE + 6 then K.rival = nil return end
      if n < 9 or now < (K.nextRival or 0) or #K.areas < 2 then return end
      rival, K.nextRival = true, now + 1
    elseif cost <= 4 * (left or n) + 6 then
      return
    end
    if cost > 8 * (left or n) + 20 then K.astray = (K.astray or 0) + 1 end
    if not rival then K.suspect, K.swift = max(K.suspect or 0, now + 2), max(K.swift or 0, now + 2) end
  end
  local so = {}
  here0.area = here
  for _, p in ipairs(startsFrom(named and {} or { here0 }, named and parts or partsNow(now))) do tryFrom(p, list, n, first, so) end
  local best, second = so.best, so.second
  if rival then
    if not best then return end
    -- (how much worse they fit here than wherever they fit best - more than a place that's right would, as they're
    -- read - from one stand of the camera to the next: here it isn't)
    local ag, over = K.against, (cost - best.cost) / max(1, best.cost / best.n) - 4
    if not ag then ag = { 0, 0, was.turn } end
    if ag[3] ~= was.turn then ag[1], ag[2], ag[3] = max(0, ag[1] + ag[2]), -2, was.turn end
    ag[2] = max(ag[2], over)
    K.against = ag
    if ag[1] + ag[2] > 12 then return lose(GetTime(), "rival") end
    local q = best.q
    local off = sqrt((q[1] - here0[1]) ^ 2 + (q[2] - here0[2]) ^ 2)
    if off < 30 or cost < best.cost + 5 or best.cost > 2 * best.n or sqrt(max(best.cov[1], best.cov[2])) > 80
      or second and second.cost < best.cost + 5 or seen == 0 and another(best, list, n) then
      if off < 30 then K.rival, K.only = nil, true end
      return
    end
    -- (the same one again, the camera turned since: that much more for it)
    local r = K.rival
    local sum = min(cost - best.cost, 25)
    if r and (r[1] - q[1]) ^ 2 + (r[2] - q[2]) ^ 2 < 80 * 80 and GetTime() - r[4] < 20 then
      sum = r[5] == was.turn and max(sum, r[3]) or sum + r[3]
    end
    now = GetTime()
    K.rival = { q[1], q[2], sum, now, was.turn }
    if sum < 14 or (K.turnAt or 0) ~= was.turn and now - was.at > 1 then return end
    K.rival = nil
  end
  local sure = rival or best and best.cost <= 3 * best.n + 6 and (named or cost >= best.cost * 3 + 25)
    and sqrt(max(best.cov[1], best.cov[2])) <= FIRM * farther(best.q) and not (second and second.cost < best.cost * 2 + 12)
    and not (seen == 0 and another(best, list, n))
  now = GetTime()
  K.nextLook = now + 0.15
  if (K.turnAt or 0) ~= was.turn and now - was.at > 1 then return end
  if not sure then
    -- (nowhere they'd fit you surely - and not here, time and again: lost)
    if (K.astray or 0) >= 3 then lose(now, "lost") end
    return
  end
  local q = best.q
  S.log(fmt("J,%.3f,%d,%.1f,%.1f,%.1f,%.1f,%.1f", now - K.t0, #list, cost, best.cost, q[1], q[2], q[3]))
  K.f = carried(q, best.cov, was, now)
  K.good, K.doubts, K.fixedAt, K.suspect, K.jump, K.odd, K.astray, K.only, K.against = #list, 0, now, nil, nil, nil, nil, K.areas[1].ground ~= nil, nil
  K.recent = {}
end
function S.suspect(for_)
  if L.mode == "sight" and K.found then
    local now = GetTime()
    K.suspect, K.swift = max(K.suspect or 0, now + (for_ or 3)), max(K.swift or 0, now + (for_ or 3))
    if K.rest then K.rest.wake = true end
  end
end

local function spots(r, now)
  local prior = K.prior
  local parts, all, most = partsNow(now), 0, 0
  for _, a in ipairs(parts) do
    local w, h = a[3] - a[1], a[4] - a[2]
    all, most = all + (a.room or w * h), max(most, w, h)
  end
  local g = max(50, min(150, most / 6), sqrt(all / HYPS.most))
  if parts[1].ground then g = max(40, sqrt(all / HYPS.most)) end
  local list = {}
  -- (from a marker behind the camera: its way from straight behind, the camera's tilt not known)
  local behind = r.cl
  local function add(x, y, sd, z, zs)
    local psi, phi = aim(x, y, z, r)
    local f = newFilter(x, y, z, psi, phi, { sd * sd, sd * sd, zs * zs, 4, 4, behind and 0.01 or 0.0025, 0.25, behind and 0.1 or 0.0025 }, now)
    f.lastT = r.t
    list[#list + 1] = f
  end
  for _, h in ipairs(K.hint and { K.hint } or K.doors or {}) do
    local sd = hintDoubt(h, now) + 5
    if #K.areas > 1 and h.z then
      add(h[1], h[2], sd, h.z, min(prior.zs, max(15, sd)))
    elseif #K.areas > 1 then
      -- (the height not known: as each part there has it)
      for _, a in ipairs(K.areas) do
        local z = h[1] > a[1] - 30 and h[1] < a[3] + 30 and h[2] > a[2] - 30 and h[2] < a[4] + 30 and groundAt(a, h[1], h[2])
        if z then add(h[1], h[2], sd, z, a.ground and 1.5 * STAND or a[6]) end
      end
    else
      add(h[1], h[2], sd, prior.z, prior.zs)
    end
  end
  for _, a in ipairs(parts) do
    if a[3] - a[1] <= g and a[4] - a[2] <= g then
      add((a[1] + a[3]) / 2, (a[2] + a[4]) / 2, g * 0.6, a[5], a[6])
    else
      -- (the ground known: on it, where there's any)
      for x = a[1] + min(g, a[3] - a[1]) / 2, a[3], g do
        for y = a[2] + min(g, a[4] - a[2]) / 2, a[4], g do
          local z = groundAt(a, x, y)
          if z then add(x, y, g * 0.6, z, a.ground and 1.5 * STAND or a[6]) end
        end
      end
    end
  end
  K.hyps, K.hypsAt = list, now
  S.log(fmt("H,%.3f,%d,%.0f", now - K.t0, #list, g))
end

-- the filters: those that fit badly (on the whole, once judged), or have wandered off the dungeon, let go
-- of; those gone the same way as a better one too. You, once the best fits well, is sure, and every other
-- left fits clearly worse - each of them judged on enough markers itself (or not narrowing down at all)
local function fitOf(f) return (f.n or 0) > 0 and f.score / f.n or 0 end
local function sift(now)
  local keep = {}
  local list = K.hyps
  table.sort(list, function(a, b)
    local ja, jb = (a.n or 0) >= 3, (b.n or 0) >= 3
    if ja ~= jb then return ja end
    return fitOf(a) < fitOf(b)
  end)
  for _, f in ipairs(list) do
    local s = f.s
    local out = not within(s[1], s[2], 150)
    if not out and not ((f.n or 0) >= 3 and fitOf(f) > HYPS.bad) then
      local dup = false
      local df = doubtOf(f)
      for _, g in ipairs(keep) do
        local d2 = (s[1] - g.s[1]) ^ 2 + (s[2] - g.s[2]) ^ 2
        local dg = doubtOf(g)
        if max(df, dg) < 40 and d2 < (5 + 1.5 * max(df, dg)) ^ 2 and abs(wrap(s[6] - g.s[6])) < 0.1 then dup = true break end
      end
      if not dup then keep[#keep + 1] = f end
    end
  end
  K.hyps = keep
  local best = keep[1]
  K.best = best
  if not best then
    S.log(fmt("h,%.3f,0", now - K.t0))
    K.hyps = nil
    return
  end
  if (best.n or 0) < 3 or now - (K.hypsAt or now) < HYPS.settled then return end
  local sure, fit = doubtOf(best), fitOf(best)
  K.only = K.areas[1].ground ~= nil
  if best.good < 6 or sure >= FIRM * farther(best.s) or fit >= HYPS.well or K.judges then return end
  if not K.turning and not K.moving and now - (K.turnAt or -10) < 0.6 then return end
  -- (the ground of the dungeon known, no marker seen on the screen since: places higher and lower on it fit as well -
  -- left to the fit of them all at once, which looks for those)
  if (K.seenAt or -10) < (K.hypsAt or now) then
    local a = areaOf(best.s[1], best.s[2], best.s[3])
    if a.ground and not a.flat then return end
  end
  local near = K.near
  if near and now - near[4] < 8 then
    local s = best.s
    local room = 3 * near[3] + 10 + RUN * (now - near[4])
    if (s[1] - near[1]) ^ 2 + (s[2] - near[2]) ^ 2 > room * room then return end
  end
  for k = 2, #keep do
    local g = keep[k]
    local judged = (g.n or 0) >= 3
    -- (another one still narrowing down, a while yet: not taken)
    if not judged and now - (K.hypsAt or now) < 4 then return end
    if judged and fitOf(g) < fit + HYPS.ahead then return end
  end
  -- (so for a while, by a few more markers; a good while, where it's nowhere near where you were last, or came in)
  local hold, hints = 0.4, K.hint and { K.hint } or K.doors
  if hints then
    hold = 1.5
    for _, h in ipairs(hints) do
      local sd = 3 * hintDoubt(h, now)
      if (best.s[1] - h[1]) ^ 2 + (best.s[2] - h[2]) ^ 2 < sd * sd then hold = 0 end
    end
  end
  local lead = K.lead
  if not lead or lead[1] ~= best or now - lead[4] > 1 then
    lead = { best, now, best.good }
    K.lead = lead
  end
  lead[4] = now
  if hold > 0 and (now - lead[2] < hold or best.good - lead[3] < 4) then return end
  K.f, K.found, K.good, K.doubts, K.fixedAt, K.hyps, K.best, K.work = best, true, best.good, 0, now, nil, nil, nil
  heedName(best.s, now)
  if #K.areas > 1 then K.suspect, K.swift = now + 3, max(K.swift or 0, now + 3) end
  K.hint, K.doors, K.lead, K.rival = nil, nil, nil, nil
  local s = best.s
  S.log(fmt("M,%.3f,%d,%.2f,%.2f,%.1f,%.1f,%.1f,%.3f,%.3f", now - K.t0, #keep, fit, keep[2] and fitOf(keep[2]) or -1, sure,
    s[1], s[2], s[6], s[8]))
end

---------------------------------------------------------------------------------------------------
-- the screen, the marker
---------------------------------------------------------------------------------------------------
-- WorldFrame's middle and size (screen units: 768 high), the camera's focal length in them; the screen's
-- size (where markers are pinned). Looked at again every second
local function screen(now)
  if now - scr.at < 1 and scr.F then return scr end
  scr.at = now
  local wf, up = WorldFrame, UIParent
  local es = plain(call(wf.GetEffectiveScale, wf)) or 1
  local cx, cy = call(wf.GetCenter, wf)
  local w, h = plain(call(wf.GetWidth, wf)), plain(call(wf.GetHeight, wf))
  cx, cy = plain(cx), plain(cy)
  scr.F = nil
  if not (cx and cy and w and h and h > 0) then return end
  local get = C_CVar and C_CVar.GetCVar or GetCVar
  local fov = tonumber(plain(call(get, "cameraFov")) or "")
  if not fov or fov < 10 or fov > 170 then fov = plain(call(GetCameraFOVDefaults)) or 90 end
  local ues = plain(call(up.GetEffectiveScale, up)) or es
  scr.cx, scr.cy, scr.w, scr.h, scr.fov, scr.es, scr.ues = cx * es, cy * es, w * es, h * es, fov, es, ues
  scr.W, scr.H = (plain(call(up.GetWidth, up)) or w) * ues, (plain(call(up.GetHeight, up)) or h) * ues
  local learnt = db() and db().navK
  K.k = type(learnt) == "table" and tonumber(learnt[fov]) or 1
  scr.F0 = scr.h / 2 / tan(fov * FOV_PART / 2 * pi / 180)
  scr.F = scr.F0 * K.k
  scr.U, scr.V = scr.w / 2 / scr.F, scr.h / 2 / scr.F   -- (the screen's edges, as tangents)
  return scr
end

-- where the game's marker is (screen units), pinned to the edge or not; nil and why not
local function marker()
  local Nv = C_Navigation
  local nf = call(Nv.GetFrame)
  if not nf then return nil, "f" end
  local valid = call(Nv.HasValidScreenPosition)
  if isSecret(valid) then return nil, "s" end
  if not valid then return nil, "i" end
  local cl = call(Nv.WasClampedToScreen)
  if isSecret(cl) then return nil, "s" end
  local x, y = call(nf.GetCenter, nf)
  if isSecret(x) or isSecret(y) then return nil, "s" end
  if type(x) ~= "number" or type(y) ~= "number" then return nil, "c" end
  -- (in UIParent's units, as the game's own guide takes it, where its own scale can't be had)
  local es = call(nf.GetEffectiveScale, nf)
  if isSecret(es) or type(es) ~= "number" then es = scr.ues or 1 end
  return x * es, y * es, cl and true or false
end

---------------------------------------------------------------------------------------------------
-- the log: GussoMapDB.navLog, a ring of lines
---------------------------------------------------------------------------------------------------
function S.log(line, always)
  local d = db()
  if not d or not (always or d.navLogOn or K.test) then return end
  local lg = d.navLog
  if type(lg) ~= "table" then
    lg = { i = 0 }
    d.navLog = lg
  end
  lg.i = (lg.i or 0) % LOG_MAX + 1
  lg[lg.i] = line
end

---------------------------------------------------------------------------------------------------
-- the flight masters guided to
---------------------------------------------------------------------------------------------------
-- all on the continent (both, when it isn't known) far enough from the dungeon's floors (each part of it) and near
-- enough to its middle, nearest first; and the nearest one each of twelve ways round, in an order that swings
-- from side to side (each one's marker far from the last one's)
local function candidates(cont)
  local bad = db() and db().taxiBad or {}
  local m = K.mid
  local list = {}
  for id, p in pairs(ns.TaxiSpots or {}) do
    if cont == nil or p[4] == cont then
      local dx, dy = p[1] - m[1], p[2] - m[2]
      local d = sqrt(dx * dx + dy * dy)
      if d < FAR and (bad[id] or 0) < 3 and not within(p[1], p[2], NEAR) then
        local t = { id = id, x = p[1], y = p[2], z = p[3], c = p[4], dist = d, way = atan2(dy, dx), seen = 0 }
        -- (the way to it from the middle of a part far from the rest)
        if K.mid2 then t.way2 = atan2(p[2] - K.mid2[2], p[1] - K.mid2[1]) end
        list[#list + 1] = t
      end
    end
  end
  table.sort(list, function(a, b) return a.dist < b.dist end)
  local taken, around = {}, {}
  for _, t in ipairs(list) do
    local w = math.floor((t.way + pi) / (2 * pi) * 12) % 12 + (t.c or 0) * 12
    if not taken[w] then
      taken[w] = true
      around[#around + 1] = t
    end
  end
  table.sort(around, function(a, b) return a.way < b.way end)
  local order, half = {}, math.ceil(#around / 2)
  for k = 1, half do
    order[#order + 1] = around[k]
    if around[half + k] then order[#order + 1] = around[half + k] end
  end
  return list, order
end

-- a continent's flight masters guided to from here: as the dungeon's entrance says (K.cont); else as found
-- (K.status[c]: "ok", a marker seen for one; "none", several without - both may be guided to, inside
-- Forever's own dungeons). Not known yet: the other continent's next (K.guess)
local function contUsable(c)
  if K.cont then return c == K.cont end
  return c == nil or K.status[c] ~= "none"
end
local function usable(t, now)
  if t.bad or t == K.cur or not contUsable(t.c) then return false end
  return K.cont ~= nil or not K.guess or (K.status[0] and K.status[1]) ~= nil or t.c == K.guess
end

-- the next one: where you're known, one the camera should see (the one seen longest ago), every third
-- time one it shouldn't (its marker pinned to the edge: how the camera looks, round about); where you
-- aren't, the ones the way the camera looked last, else round about
local function pick(now)
  -- (a guess good enough to choose by: where you're found, or the best of the filters finding you once
  -- it's narrowed down; none if no marker's been seen for a while - it may have gone wrong)
  local guess = K.found and K.f or (K.best and doubtOf(K.best) < 40 and K.best) or nil
  if guess and (lostWay(guess) or now - (K.seenAt or 0) > 3 or K.found and (K.astray or 0) > 0) then guess = nil end
  local s, sc = guess and guess.s, scr
  if guess and sc.F then
    K.turnN = (K.turnN or 0) + 1
    -- (turning: one coming into sight, that stays in it longest)
    local om = K.turning and s[7] or 0
    local wantSeen = K.turnN % 3 ~= 0 or abs(om) > 0.3
    local best, bestScore
    -- (seen well inside the screen: both ways; pinned to the top or bottom, or behind: one way; to a side or
    -- a corner: none - not guided to)
    local best, bestScore, spare, spareScore
    for _, t in ipairs(K.cands) do
      if usable(t, now) then
        local px, py, how = expect(s[1], s[2], s[3], s[6], s[8], K.zoom or 10, t)
        local inView = how == "seen" and abs(px) < (sc.W / 2 - INSET) * 0.92 and abs(py) < (sc.H / 2 - INSET) * 0.92
        if how ~= "side" and how ~= "corner" then
          local score = t.seen + (inView and 0 or t.dist / 20000)
          if inView and abs(om) > 0.3 then score = (om > 0 and px or -px) end
          if inView == wantSeen then
            if not bestScore or score < bestScore then best, bestScore = t, score end
          elseif not spareScore or score < spareScore then
            spare, spareScore = t, score
          end
        end
      end
    end
    if best or spare then return best or spare end
  elseif K.rough and now - K.rough[2] < 2 and sc.F then
    -- (the camera's way, roughly: the flight masters within its view, not read a moment ago)
    local half = atan(sc.U * cos(0.35)) - 0.08
    -- (a dungeon with a part far from the rest: every fourth time as from there)
    K.farN = (K.farN or 0) + 1
    local far = K.mid2 ~= nil and K.rough[3] ~= nil and K.farN % 4 == 0
    local best
    for _, t in ipairs(K.cands) do
      if usable(t, now) and now - t.seen > 0.8 and abs(wrap(far and t.way2 - K.rough[3] or t.way - K.rough[1])) < half then
        if not best or t.seen < best.seen or (t.seen == best.seen and t.dist < best.dist) then best = t end
      end
    end
    if best then return best end
  end
  -- (nothing seen a while: every flight master in turn - the one tried longest ago, the way furthest round
  -- from the last one's; else one each way round, in turn)
  if now - (K.seenAt or K.t0 or 0) > 1.5 then
    local best, last = nil, K.cur and K.cur.way or 0
    for _, t in ipairs(K.cands) do
      if usable(t, now) and (not best or (t.tried or 0) < (best.tried or 0) or ((t.tried or 0) == (best.tried or 0)
        and abs(wrap(t.way - last)) > abs(wrap(best.way - last)))) then
        best = t
      end
    end
    if best then return best end
  end
  local n = #K.around
  for _ = 1, n do
    K.aroundAt = (K.aroundAt or 0) % n + 1
    local t = K.around[K.aroundAt]
    if usable(t, now) then return t end
  end
end

local function turnTo(t, now)
  K.prev, K.cur = K.cur, t
  K.curAt, K.arrived, K.jumped, K.samples, K.counted, K.gone, K.trail, K.pend = now, false, false, 0, false, false, nil, false
  if not t then return end
  t.tried = now
  -- (which continents the game guides to from here not known yet: the next one from the other - one that
  -- shows no marker costs a moment at most)
  if not K.cont and t.c then K.guess = 1 - t.c end
  if not pcall(C_SuperTrack.SetSuperTrackedMapPin, TAXI, t.id) then K.holdUntil = now + 1 end
  S.log(fmt("T,%.3f,%d", now - K.t0, t.id))
end

local function nextOne(now)
  turnTo(pick(now), now)
end

-- one the game won't guide to (no marker), twice: dropped, remembered. While no marker at all has been
-- seen, nothing's remembered (the game may show none here): six in turn without one, said so
local function missed(t, now)
  -- (its continent not known to be guided to from here: the continent's to blame, not the flight master -
  -- two without a marker, and none seen for any of its, it's left)
  local blame = not K.cont and t.c ~= nil and K.status[t.c] ~= "ok"
  if blame then
    K.contMiss[t.c] = (K.contMiss[t.c] or 0) + 1
    if K.contMiss[t.c] >= 2 and not K.status[t.c] then
      K.status[t.c] = "none"
      S.log(fmt("K,%.3f,%d,0", now - K.t0, t.c))
    end
  end
  t.seen = now   -- (the others first, now)
  if not K.anySeen then
    K.silent = (K.silent or 0) + 1
    if K.silent >= 6 and L.state ~= "nomarker" then
      L.state = "nomarker"
      S.log(fmt("N,%.3f", now - K.t0))
    end
    -- (followed, the map closed: tried again now and then, not every second)
    if K.silent >= 6 then K.holdUntil = now + ((L.follow and not L.watching) and 10 or 1) end
    return nextOne(now)
  end
  -- (it's to blame once another one's marker is seen: none seen a while - the screen hidden, a cinematic - none of
  -- them is)
  if not blame then K.blamed[#K.blamed + 1] = t end
  nextOne(now)
end

-- a marker seen: those without one just before it, one or two, missed (the second time: left alone, and remembered)
local function answered()
  local list = K.blamed
  if #list == 0 then return end
  K.blamed = {}
  if #list > 2 then return end
  for _, t in ipairs(list) do
    t.miss = (t.miss or 0) + 1
    if t.miss >= 2 and not t.bad then
      t.bad = true
      L.h.mark(t.id, false)
    end
  end
  local left = 0
  for _, c in ipairs(K.cands) do if not c.bad and contUsable(c.c) then left = left + 1 end end
  if left < 3 then L.state = "none" end
end

---------------------------------------------------------------------------------------------------
-- reading the markers
---------------------------------------------------------------------------------------------------
-- the bottom edge's scale for markers behind the camera (screen units a radian off straight behind): learnt
-- from markers where you're known (well) to be, the camera still; sure, and remembered (by the screen's
-- width), once five agree
local function learnBack(r)
  if K.backLearnt or K.test or r.kind ~= "bottom" or K.turning or doubtOf(K.f) > 3 or r.at - (K.fixedAt or 0) < 5 then return end
  local P = K.f.P
  if P[I(6, 6)] > 1e-5 or P[I(8, 8)] > 1e-5 then return end
  local s, t = K.f.s, r.t
  local X, _, Z = camx(s[1], s[2], s[3], s[6], s[8], r.d, t.x, t.y, t.z)
  if Z > -1 then return end
  local a = atan2(X, Z)
  local b = ((a >= 0) and pi or -pi) - a
  if abs(b) < 0.25 or abs(b) > 1.45 then return end
  local c = r.x / b
  -- (near what it's thought to be: as measured, within 1%; as guessed, 4% - further, it's where you're
  -- thought to be that's wrong)
  if abs(c / K.back0 - 1) > (K.backSure and 0.01 or 0.04) then return end
  local list = K.backs
  list[#list + 1] = c
  if #list > 9 then table.remove(list, 1) end
  if #list < 5 then return end
  local sorted = {}
  for i, v in ipairs(list) do sorted[i] = v end
  table.sort(sorted)
  local mid = sorted[math.ceil(#sorted / 2)]
  for _, v in ipairs(sorted) do if abs(v - mid) > 0.005 * mid then return end end
  K.back, K.backSure, K.backLearnt = mid, true, true
  local d = db()
  if d then
    d.navBack = type(d.navBack) == "table" and d.navBack or {}
    d.navBack[fmt("%.0f", scr.W)] = mid
  end
  S.log(fmt("B,%.3f,%.2f", GetTime() - K.t0, mid))
end

-- how much may have changed since: you (how sharply you change speed; your height, standing or not), the
-- camera (turned by you, or after you as you run; its tilt)
local qQuiet, qRun, qTurn = { ACCEL, 0.05, 1e-4, 1e-7, 1e-8 }, { ACCEL, DRIFT, 4, 1e-3, 1e-6 }, { ACCEL, DRIFT, 60, 0.01, 0.2 }
local function noise()
  if not K.calm then return qTurn end
  if K.moving then return qRun end
  return qQuiet
end

-- the camera standing still while a button (or a key) that turns it is held: the marker read stands where it
-- stood. A marker of the next flight master, the last one's having stood still: not put in till it's seen
-- to stand too (the camera hasn't turned between them, as the game's guide did): false meanwhile
local function calmly(x, y, cl, now)
  local tr = K.trail
  -- (one held in a corner, or by a side, stands there however the camera turns: it doesn't tell)
  if cl and (x < EDGE or x > scr.W - EDGE) then
    K.trail, K.calm, K.pend = nil, not K.turning and not K.moving, false
    return true
  end
  if not tr then
    K.trail = { x = x, y = y, at = now, px = x, py = y, pat = now }
    if not K.turning and not K.moving and now - (K.moveAt or -10) > 0.5 then K.calm = true return true end
    K.pend = K.calm
    return not K.pend
  end
  if abs(x - tr.px) + abs(y - tr.py) > CALM + CALM_GO * (now - tr.pat) or abs(x - tr.x) + abs(y - tr.y) > CALM + CALM_GO * (now - tr.at) then
    -- (moving: the camera turned)
    tr.x, tr.y, tr.at = x, y, now
    K.calm, K.pend = false, false
  elseif now - tr.at >= CALM_FOR then
    K.calm, K.pend = true, false
  end
  tr.px, tr.py, tr.pat = x, y, now
  return not K.pend
end

-- a marker of flight master t, read: kept (for a first fix), into the filter
-- you lost: found again from scratch - near where you were thought to be, first
function lose(now, why)
  local s = K.f.s
  K.found, K.doubts, K.hyps, K.best, K.astray, K.suspect, K.work, K.highSince, K.against = false, 0, nil, nil, nil, nil, nil, nil, nil
  -- (its markers not believed: it's where you are, too, that's in doubt)
  K.doors = nil
  K.hint = { s[1], s[2], z = why ~= "lost" and K.f.P[I(3, 3)] < 400 and s[3] or nil, at = now, went = K.went,
    sd = min(max(doubtOf(K.f), why == "lost" and 60 or 15), 200) }
  if why == "name" or why == "rival" then K.hint = nil end
  L.state, K.findingAt, K.offSince = "finding", now, nil
  S.log(fmt("X,%.3f,%s", now - K.t0, why))
end

local function use(t, x, y, cl, now)
  local sc = scr
  t.seen = now
  local r = { t = t, at = now, d = K.zoom or 10, cl = cl, u = (x - sc.cx) / sc.F, v = (y - sc.cy) / sc.F, x = x - sc.cx, kind = "seen",
    oa = K.oa, os = K.os }
  if cl then
    local ex, top, bottom = x < EDGE or x > sc.W - EDGE, y > sc.H - EDGE, y < EDGE
    r.kind = ex and ((top or bottom) and "corner" or "side") or top and "top" or bottom and "bottom" or "side"
    -- (near a corner it goes round: off the edge itself)
    if bottom and (y > INSET + 1 or abs(r.x) > BACK_END * (K.back or 580)) or top and y < sc.H - INSET - 1 then r.kind = "corner" end
  end
  local useful = r.kind ~= "side" and r.kind ~= "corner"
  K.recent[#K.recent + 1] = r
  if #K.recent > 200 then table.remove(K.recent, 1) end
  K.samples = K.samples + 1
  if K.test and not cl then K.test.seen(t, x, y, now) end
  if not cl then
    K.seenAt = now
    -- (which way the camera looks, roughly, from the dungeon's middle: what to guide to next)
    local m = K.mid
    local off = atan(r.u * cos(0.35))
    K.rough = { wrap(atan2(t.y - m[2], t.x - m[1]) + off), now, t.way2 and wrap(t.way2 + off) or nil }
  end
  local scale = K.calm and PER or PER * TURNING
  if not K.found then
    if not useful then return end
    if not K.hyps then
      if not cl or r.kind == "bottom" then spots(r, now) end
      return
    end
    -- (many of them: each flight master's marker once, while the camera stands still - the next frame it says the same)
    if #K.hyps > 40 and K.calm and K.samples > 1 and K.hypsT == t then return end
    K.hypsT = t
    local q, fresh = noise(), false
    for _, f in ipairs(K.hyps) do
      forward(f, now, q)
      local m = not (lostWay(f) and anchor(f, r)) and look(f, r, scale)
      if m then
        if f.lastT ~= t then
          f.lastT, fresh = t, true
          if m <= GATE then f.good = f.good + 1 end
        end
        -- (counted once it's narrowed down: a filter still finding its way isn't judged by it)
        -- (its fit lately: what it got wrong as it found its way fades)
        if doubtOf(f) < HYPS.judge then
          local a = exp(-(now - (f.scoreAt or now)) / HYPS.recent)
          f.score, f.n, f.scoreAt = f.score * a + min(m, GATE) / PER, (f.n or 0) * a + 1 / PER, now
        end
      end
    end
    if fresh or now >= (K.nextSift or 0) then
      K.nextSift = now + 0.3
      sift(now)
    end
    return
  end
  forward(K.f, now, noise())
  if lostWay(K.f) then
    -- (the camera's way lost as it turned: taken again from this marker, where you are kept)
    if useful and anchor(K.f, r) then
      K.counted, K.wayAt = true, nil
      S.log(fmt("W,%.3f,%d,%s", now - K.t0, t.id, r.kind))
    elseif useful and now >= (K.nextWay or 0) and reway(now) then
      K.counted, K.wayAt = true, nil
    else
      if now >= (K.nextWay or 0) then K.nextWay = now + 0.1 end
      -- (none that tells it, a long while: found again, from where you were)
      K.wayAt = K.wayAt or now
      if now - K.wayAt > 4 then
        K.wayAt = nil
        lose(now, "way")
      end
    end
    return
  end
  K.wayAt = nil
  learnBack(r)
  local m = look(K.f, r, scale, true)
  if not m then return end
  -- (far off, the camera thought still: it turned as the game's guide did, between this one and the last)
  if m > SHIFT and not K.counted and K.calm then
    local P = K.f.P
    P[I(6, 6)], P[I(8, 8)], P[I(7, 7)] = P[I(6, 6)] + 4e-4, P[I(8, 8)] + 4e-4, P[I(7, 7)] + 0.1
    -- (time and again: it may be you who aren't where you're thought to be - the markers read fast, to be found
    -- from all at once)
    K.odd = K.odd and now - K.oddAt < 2 and K.odd + 1 or 1
    K.oddAt = now
    if K.odd >= 3 then K.swift, K.suspect = max(K.swift or 0, now + 1.5), max(K.suspect or 0, now + 3) end
  end
  local spell = max(K.turnAt or 0, K.moveAt or 0)
  if t.spell ~= spell then t.spell, t.looks = spell, 0 end
  t.looks = t.looks + 1
  m = look(K.f, r, scale, t.looks > TWICE)
  if m <= GATE then
    if not K.counted then
      K.counted, K.good, K.doubts = true, K.good + 1, 0
    end
  elseif not K.counted then
    K.counted = true
    K.doubts = K.doubts + 1
    -- (a second one not believed: the way the camera looks lost, before where you are is - taken again from the next)
    if K.doubts == 2 or K.doubts == 4 then K.f.P[I(6, 6)] = K.f.P[I(6, 6)] + 0.1 end
    if K.doubts >= LOST then lose(now, "lost") end
  end
end

-- does marker (x, y) fit flight master t, where you're known to be? (to a side: along it only)
local function fits(t, x, y)
  local s, sc = K.f.s, scr
  local px, py, how = expect(s[1], s[2], s[3], s[6], s[8], K.zoom or 10, t)
  local ox, oy = x - sc.cx, y - sc.cy
  local sd = doubtOf(K.f) / max(t.dist, 100) * sc.F + sqrt(K.f.P[I(6, 6)]) * sc.F
  local tol = (how == "seen" and 25 or 45) + 3 * sd
  if not py then return abs(px - ox) < tol end
  return (px - ox) ^ 2 + (py - oy) ^ 2 < tol * tol
end

-- how long the game's marker takes to turn: the longest of its last few turns, the camera still meanwhile
-- (nothing else moves it then). The first few each waited for: read sooner, a marker slower than thought
-- would be taken for the next one's, and the next one's for the one after. Remembered: the next time, not
-- learnt again
local function learnLag(waited, now)
  if K.turning or now - (K.turnAt or -10) < 0.1 then return end
  local lags = K.lags
  lags[#lags + 1] = floor(waited * 1000 + 0.5) / 1000
  if #lags > 5 then table.remove(lags, 1) end
  K.lag = max(unpack(lags))
  local d = db()
  if d then d.navLags = { unpack(lags) } end
end

-- anything moving you or the camera: a key that moves or turns you, a mouse button, the camera turned by the
-- mouse, your speed
local function stirring()
  local keys = L.h.keys
  if keys.f == 1 or keys.b == 1 or keys.l == 1 or keys.r == 1 or keys.tl == 1 or keys.tr == 1 or keys.auto == 1 then return true end
  if plain(call(IsMouselooking)) == true or plain(call(IsMouseButtonDown, "LeftButton")) == true
    or plain(call(IsMouseButtonDown, "RightButton")) == true then return true end
  local spd = plain(call(GetUnitSpeed, "player"))
  return type(spd) == "number" and spd > 0.05
end

-- what the game guided you to, put aside: anything at all
local function something(s)
  return type(s) == "table" and (s.kind ~= nil or s.waypoint == true or (type(s.quest) == "number" and s.quest > 0)) or false
end

local function pinNow()
  local kind, id = call(C_SuperTrack.GetSuperTrackedMapPin)
  return plain(kind), plain(id)
end

-- Blizzard's map open, or the Dungeon Journal's window: the game's guide is theirs (the journal finds you on its
-- own map by it too)
local function elsewhere()
  for _, name in ipairs({ "WorldMapFrame", "ForeverDungeonJournalFrame" }) do
    local f = rawget(_G, name)
    if type(f) == "table" and type(f.IsShown) == "function" and plain(call(f.IsShown, f)) == true then return true end
  end
  return false
end

-- stopped for a while: for something the game guides you to now (yours, another addon's), or (map) for a map that
-- wants its guide - what was put aside given back then
local function pause(now, map)
  if K.found and L.state == "found" and not K.test then L.note(L.key, K.f.s[1], K.f.s[2], K.f.s[3]) end
  K.aside = K.saved
  if map then
    local kind, id = pinNow()
    if kind == TAXI and K.cur and id == K.cur.id then L.h.giveBack(K.saved, { [id] = true }) end
  end
  K.yielded, L.state, K.sig, K.sigAt, K.rest, K.work = true, "paused", nil, now, nil, nil
  L.h.guide(true)
  S.log(fmt("P,%.3f,%s", now - K.t0, map and "map" or "yours"))
end

-- on again: what the game guides you to now put aside (till you're out of the dungeon, or the map's closed: yours
-- again then); from where you were, if you've hardly gone since
local function resume(now)
  local cur = K.cur and K.cur.id
  local kind, id = pinNow()
  local ours = kind == TAXI and id == cur
  local was, s = K.aside, ours and K.aside or L.h.remember(cur and { [cur] = true } or {})
  if type(s) ~= "table" then s = {} end
  K.saved = s
  if type(s.quest) == "number" and s.quest > 0 then call(C_SuperTrack.SetSuperTrackedQuestID, 0) end
  if s.waypoint then call(C_SuperTrack.SetSuperTrackedUserWaypoint, false) end
  L.h.guide(false)
  K.yielded, K.foreignAt, K.rest, K.aside, K.swift = false, nil, nil, nil, now + 1
  local p, _, sd = L.lastPlace(L.key, now, true)
  K.good, K.doubts, K.hyps, K.best, K.recent, K.work = 0, 0, nil, nil, {}, nil
  if K.found and sd and sd < 12 then
    local P = K.f.P
    P[I(1, 1)], P[I(2, 2)], P[I(3, 3)], P[I(6, 6)] = P[I(1, 1)] + sd * sd, P[I(2, 2)] + sd * sd, P[I(3, 3)] + 9, P[I(6, 6)] + 1
    K.f.at = now
  else
    K.found = false
    K.hint = p and { p.x, p.y, z = p.z, at = now, went = K.went, sd = sd or 60 } or nil
  end
  L.state, K.findingAt = "finding", now
  S.log(fmt("U,%.3f", now - K.t0))
  nextOne(now)
  -- (something new of yours, put aside: said once)
  if L.follow and not ours and something(s) and not S.told
    and not (was and was.quest == s.quest and was.waypoint == s.waypoint and was.kind == s.kind and was.id == s.id) then
    S.told = true
    if ns.say then ns.say("you're followed inside: the game's arrow waits till you're out of the dungeon (Settings: Follow you inside all the time)") end
  end
end

-- the height not known well (the markers all off the screen's top, or behind the camera, say little of it): about the
-- ground's, where that's known
local hz, hx, hy = { 3, 1 }, { 1, 1 }, { 2, 1 }
local function onGround(f)
  if K.fallAt then return end
  local s, P = f.s, f.P
  local vz, vp = P[I(3, 3)], P[I(1, 1)] + P[I(2, 2)]
  if vz < 64 and vp < 450 then return end
  local a = areaOf(s[1], s[2], s[3])
  if not a.ground then
    -- (its box alone known: not out of it)
    local x, y = max(a[1], min(a[3], s[1])), max(a[2], min(a[4], s[2]))
    if f == K.f and #K.areas > 1 and vp >= 450 and (x ~= s[1] or y ~= s[2]) then
      update(f, x - s[1], hx, 200)
      update(f, y - s[2], hy, 200)
    end
    return
  end
  local z = groundAt(a, s[1], s[2])
  if z then
    if vz >= 64 then update(f, z - s[3], hz, STAND * STAND) end
  elseif f == K.f and vp >= 450 then
    -- (no ground there, and your place not known well: towards the nearest there is)
    local g = a.ground
    local r0, c0 = floor((g[1] - s[1]) / g[3]), floor((g[2] - s[2]) / g[3])
    for k = 2, 12 do
      local best, bx, by
      for i = -k, k do
        for j = -k, k, (abs(i) == k) and 1 or 2 * k do
          if cellOf(g, r0 + i, c0 + j) then
            local x, y = g[1] - (r0 + i + 0.5) * g[3], g[2] - (c0 + j + 0.5) * g[3]
            local d = (x - s[1]) ^ 2 + (y - s[2]) ^ 2
            if not best or d < best then best, bx, by = d, x, y end
          end
        end
      end
      if best then
        local v = max(100, best / 4)
        update(f, bx - s[1], hx, v)
        update(f, by - s[2], hy, v)
        break
      end
    end
  end
end

-- how it stands: found (sure enough), lost, looking a while
local function standing(now)
  -- (gone on so far, the way not known, that where you are is anyone's guess: found again)
  if K.found then
    if doubtOf(K.f) > 3 * SURE * farther(K.f.s) then lose(now, "far") end
  end
  -- (in another part of the dungeon, by the game's name for the place: looked at again, all at once, a moment - then
  -- found from scratch, there)
  if K.found and #K.areas > 1 and now >= (K.nameAt or 0) then
    K.nameAt = now + 0.4
    if namedOff(K.f.s, now) then
      K.suspect, K.swift, K.offSince = max(K.suspect or 0, now + 1), max(K.swift or 0, now + 1), K.offSince or now
      if now - K.offSince > 1.2 then lose(now, "name") end
    else
      K.offSince = nil
    end
  end
  if L.state == "found" and K.found and #K.areas > 1 and now >= (K.partAt or 0) then
    K.partAt = now + 0.5
    local s = K.f.s
    local a = areaOf(s[1], s[2], s[3])
    K.lastPart = a
    -- (far above or below the ground there, sure of it, a while: elsewhere, bent to it - unless found so again: a
    -- roof, a bridge)
    local z = a.ground and not K.highOk and not K.fallAt and K.f.P[I(3, 3)] < 400 and groundAt(a, s[1], s[2])
    if z and abs(z - s[3]) > 45 then
      K.highSince = K.highSince or now
      if K.high and (K.high[1] - s[1]) ^ 2 + (K.high[2] - s[2]) ^ 2 < 3600 and abs(K.high[3] - s[3]) < 30 then
        K.highOk = true
      elseif now - K.highSince > 1.4 then
        K.high = { s[1], s[2], s[3] }
        lose(now, "lost")
      end
    else
      K.highSince = nil
    end
  end
  if K.found and L.state ~= "found" and K.good >= 4 and doubtOf(K.f) < SURE * farther(K.f.s) then
    L.state, L.foundAt = "found", now
  elseif L.state == "found" and not (K.found and doubtOf(K.f) < 1.5 * SURE * farther(K.f.s)) then
    L.state, K.findingAt = "finding", now
  elseif L.state == "finding" and now - (K.findingAt or now) > 6 then
    -- (a while, and not found: how to help - the camera turned round slowly, stopping now and then)
    L.state = "looking"
  elseif L.state == "looking" and now - (K.findingAt or now) > 12 and #K.lags > 0 and not K.relearnt then
    -- (long, and not found: how long the marker takes to turn learnt again - thought too short, every
    -- marker would be taken for the next one's)
    K.lags, K.lag, K.relearnt = {}, nil, true
    local d = db()
    if d then d.navLags = nil end
    S.log(fmt("L,%.3f", now - K.t0))
  end
end

-- the searches: a first fix while you're not found; found, the filter put right, and made sure of where something says
-- you're elsewhere
local function searches(now)
  if K.work then return end
  local still = now - (K.turnAt or -10)
  if now >= (K.nextFix or 0) and (not K.found or still > 0.3) then
    K.nextFix = now + (K.found and 0.5 or 0.25)
    if K.found then refix(now) else begin(fix, now) end
  end
  if K.found and now > (K.suspect or 0) then K.suspect = nil end
  if K.found and not K.work and still >= 0.2 and now >= (K.nextLook or 0)
    and (K.suspect or #K.areas > 1 and doubtOf(K.f) > UNSURE and now >= (K.nextRival or 0)) then begin(check, now) end
end

local function dropping(now, gone)
  -- (falling, longer than a jump: down, how fast isn't known - at most as the game has it; once landed, looked at
  -- whether you're where you're thought to be)
  if plain(call(IsFalling)) == true then
    K.fallAt = K.fallAt or now
    local t = now - K.fallAt
    if t > 0.9 then
      K.deep, K.swift = true, max(K.swift or 0, now + 1)
      if K.found and gone < 0.5 then
        local v = min(60, 19.3 * t)
        K.f.s[3], K.f.P[I(3, 3)] = K.f.s[3] - 0.5 * v * gone, min(K.f.P[I(3, 3)] + 2 * v * v * gone, 40000)
      end
    end
  elseif K.fallAt then
    if K.deep then S.suspect(4) end
    K.fallAt, K.deep = nil, nil
  end
end

local function step(now)
  if K.test then K.test.truth(now) end
  if L.mode ~= "sight" or not L.running then return end
  if now < (K.holdUntil or 0) then return end
  if K.yielded then
    -- (followed: on again once what the game guides you to has stood a moment, and no other map wants its guide)
    if not L.follow or now < (K.retryAt or 0) then return end
    K.retryAt = now + 0.1
    local kind, id = pinNow()
    local sig = fmt("%s:%s:%s:%s", tostring(kind), tostring(id), tostring(plain(call(C_SuperTrack.GetSuperTrackedQuestID))),
      tostring(plain(call(C_SuperTrack.IsSuperTrackingUserWaypoint))))
    if sig ~= K.sig or (not L.watching and elsewhere()) then K.sig, K.sigAt = sig, now end
    if now - K.sigAt >= QUIET.grace then resume(now) end
    return
  end
  if L.follow and not L.watching and now >= (K.elseAt or 0) then
    K.elseAt = now + 0.1
    if elsewhere() then return pause(now, true) end
  end
  goOn()
  -- (followed, the map closed, found and nothing moving: none read till something stirs - a key, a mouse button, you
  -- - or the marker moves without)
  if K.rest then
    local r = K.rest
    local wake = L.watching or r.wake or stirring()
    if not wake and now >= r.next then
      r.next = now + QUIET.look
      local x, y = marker()
      local kind, id = pinNow()
      wake = not (kind == TAXI and K.cur and id == K.cur.id) or not x or abs(x - r.x) + abs(y - r.y) > 1.5
    end
    if not wake then return end
    K.rest, K.f.at, K.trail, K.last, K.last2, K.odoAt = nil, now, nil, nil, nil, now
    K.calm, K.pend = not L.watching and not stirring(), false
  end
  local t = K.cur
  if not t then return nextOne(now) end
  local waited = now - K.curAt
  -- (guided elsewhere - by you, or another addon, even to another flight master: yours now; we stop, and
  -- leave it be. Nothing read meanwhile: the marker isn't ours)
  local g = L.h.guided(t, K.mine)
  if g ~= "ours" then
    if g == "nothing" then
      if waited > WAIT_ZERO then return missed(t, now) end
      return
    end
    K.foreignAt = K.foreignAt or now
    if now - K.foreignAt > 0.15 then pause(now) end
    return
  end
  K.foreignAt = nil
  local sc = screen(now)
  if not sc then return end
  -- what you do: the camera turned by you (a mouse button, the turning keys), moving
  local keys = L.h.keys
  local spd = plain(call(GetUnitSpeed, "player"))
  -- (the game not saying how fast you go: going while a key moves you, at a run)
  K.spdKnown = type(spd) == "number"
  local ml = plain(call(IsMouselooking)) == true
  local lb = plain(call(IsMouseButtonDown, "LeftButton")) == true
  local rb = plain(call(IsMouseButtonDown, "RightButton")) == true
  local ahead, side = L.h.way(ml, lb, rb)
  K.ahead, K.side = ahead, side
  if not K.spdKnown then spd = (ahead ~= 0 or side ~= 0) and RUN or 0 end
  K.turning = ml or lb or rb or keys.tl == 1 or keys.tr == 1
  K.moving = spd > 0.05
  if not K.calm and not K.pend then K.turnAt = now end
  if K.moving then K.moveAt = now end
  -- how far you've gone, and which way, as the camera looks (ahead, to its left): for the markers read as you go
  local gone = now - (K.odoAt or now)
  K.odoAt, K.vel = now, nil
  if gone > 0.5 then
    K.went, K.strayAt = K.went + RUN * gone, now
  elseif K.moving then
    K.went = K.went + spd * gone
    if (ahead ~= 0 or side ~= 0) and (ml or now - (K.leftAt or 0) > 2) then
      local n = sqrt(ahead * ahead + side * side)
      K.vel = { spd * ahead / n, spd * side / n }
      K.oa, K.os = K.oa + K.vel[1] * gone, K.os + K.vel[2] * gone
    else
      K.strayAt = now
    end
  end
  dropping(now, gone)
  local zoom = plain(call(GetCameraZoom))
  if type(zoom) == "number" then K.zoom = zoom end
  local x, y, cl = marker()
  if K.logFrames then
    local st = plain(call(C_Navigation.GetTargetState))
    local _, pin = call(C_SuperTrack.GetSuperTrackedMapPin)
    pin = plain(pin)
    if pin ~= t.id then st = tostring(st) .. "|" .. tostring(pin) end
    -- (the keys: F B ahead, back; L R sideways; < > the turning ones (sideways too, the right mouse button
    -- held); A running on its own)
    S.log(fmt("R,%.3f,%d,%s,%s,%s%s%s%s%s%s%s%s%s%s%s%s%s%s%s,%.1f,%.1f", now - K.t0, t.id, x and fmt("%.1f", x) or "-",
      x and fmt("%.1f", y) or (y or "?"), cl and "c" or "", tostring(st or ""), ml and "m" or "", lb and "l" or "", rb and "r" or "",
      (keys.tl == 1 or keys.tr == 1) and "k" or "", K.moving and "s" or "", K.spdKnown and "" or "?", keys.f == 1 and "F" or "",
      keys.b == 1 and "B" or "", keys.l == 1 and "L" or "", keys.r == 1 and "R" or "", keys.tl == 1 and "<" or "", keys.tr == 1 and ">" or "",
      keys.auto == 1 and "A" or "", K.zoom or -1, spd))
  end
  if lb then K.leftAt = now end
  if now >= (K.nextSpeed or 0) and not K.pend then
    K.nextSpeed = now + 0.1
    -- (which way you go, where it's the way the camera looks: the keys held, the camera not turned
    -- away from you by the left mouse button a moment ago)
    local off = K.moving and (ahead ~= 0 or side ~= 0) and (ml or now - (K.leftAt or 0) > 2) and atan2(side, ahead) or nil
    local list = K.found and { K.f } or K.hyps or {}
    local q = noise()
    if now >= (K.nextGround or 0) and K.areas[1].ground then
      K.nextGround = now + 0.5
      for _, f in ipairs(list) do onGround(f) end
    end
    for _, f in ipairs(list) do
      local dt = now - f.at
      forward(f, now, q)
      if off and not lostWay(f) then
        heading(f, spd, off)
        -- (the ground's slopes, walls slid along: not quite that way, nor that fast - a few yards in a while)
        f.P[I(1, 1)], f.P[I(2, 2)] = f.P[I(1, 1)] + SLIDE * spd * spd * dt, f.P[I(2, 2)] + SLIDE * spd * spd * dt
      elseif K.spdKnown then
        speed(f, spd)
      end
      if not (off and not lostWay(f)) then
        -- (going, the way not known: you may be anywhere that far off)
        if K.moving and (lostWay(f) or not off) then
          f.P[I(1, 1)], f.P[I(2, 2)] = f.P[I(1, 1)] + 4 * spd * spd * dt, f.P[I(2, 2)] + 4 * spd * spd * dt
        end
      end
      -- (nothing turns the camera: it doesn't turn - but after you as you go, a little)
      if K.calm then
        hom[2] = 1
        update(f, -f.s[7], hom, K.moving and 0.3 or 0.003)
      end
    end
  end
  if not x then
    -- (gone a moment, as it turns: the next one seen is the new one's)
    K.last, K.last2, K.gone = nil, nil, true
    -- (the marker known to turn at once: a moment's enough to tell)
    if waited > ((#K.lags >= 3 and (K.lag or 1) < 0.05) and WAIT_QUICK or WAIT) then return missed(t, now) end
    return
  end
  if not K.anySeen then
    K.anySeen = true
    if L.state == "nomarker" then L.state = "finding" end
  end
  local last, last2 = K.last, K.last2
  K.last, K.last2 = { x = x, y = y, cl = cl, at = now }, last
  if not K.arrived then
    if waited < SETTLE then return end
    -- (moved otherwise than it was moving - the camera turning moves it too: jumped, turned to the next)
    local jumped = false
    if last then
      local ex, ey = x - last.x, y - last.y
      if last2 and now - last2.at < 0.1 then ex, ey = ex - (last.x - last2.x), ey - (last.y - last2.y) end
      jumped = abs(ex) + abs(ey) > JUMP
    elseif K.gone then
      jumped = true
    end
    local arrived = false
    if K.found then
      local this = fits(t, x, y)
      local that = K.prev and K.prev ~= t and fits(K.prev, x, y)
      -- (how long the game's marker takes to turn well known: turned by then, whatever it fits)
      local lagMax = #K.lags >= 3 and min(LAG_MAX, 3 * (K.lag or 0.03) + (that and 0.08 or 0.03)) or LAG_MAX
      if this and (not that or jumped or waited >= (K.lag or 0.03) + 0.02) then
        arrived = true
        if jumped and that == false and last then learnLag(waited, now) end
      elseif that and waited < lagMax then
        return
      elseif waited >= lagMax then
        arrived = true
      end
    else
      -- (a marker known slow to turn doesn't turn much sooner: moved so - the camera turning - it hasn't yet)
      if jumped and #K.lags >= 3 and waited < 0.6 * (K.lag or 0) then jumped = false end
      if jumped and not K.jumped then
        -- (the game turns it at once, whole: read from this frame on)
        K.jumped = true
        if last then learnLag(waited, now) end
      end
      arrived = K.jumped or waited >= (#K.lags >= 3 and (K.lag or 0.03) + 0.05 or LAG_MAX)
    end
    if not arrived then return end
    K.arrived, K.arrivedAt = true, now
    answered()
    S.log(fmt("A,%.3f,%d,%.3f", now - K.t0, t.id, waited))
    -- (its marker: its continent guided to from here)
    if not K.cont and t.c and K.status[t.c] ~= "ok" then
      K.status[t.c] = "ok"
      S.log(fmt("K,%.3f,%d,1", now - K.t0, t.c))
    end
  end
  if not calmly(x, y, cl, now) then return end
  use(t, x, y, cl, now)
  searches(now)
  standing(now)
  -- (followed: where you're found noted now and then - kept over a /reload, the map opening shows it at once)
  if L.follow and L.state == "found" and now >= (K.noteAt or 0) then
    K.noteAt = now + QUIET.note
    local s = K.f.s
    L.note(L.key, s[1], s[2], s[3])
  end
  if K.found and now >= (K.nextLog or 0) then
    K.nextLog = now + 0.1
    local s = K.f.s
    S.log(fmt("E,%.3f,%.1f,%.1f,%.1f,%.2f,%.2f,%.4f,%.3f,%.4f,%.1f", now - K.t0, s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8],
      doubtOf(K.f)))
  end
  -- (the first place made sure of, you and the camera standing still a while: a door, most likely - Locate.door)
  if K.found and not K.door and L.state == "found" and not K.test and not K.jump and doubtOf(K.f) < 5
    and now - max(K.turnAt or -10, K.moveAt or -10) >= (L.watching and 1.5 or QUIET.settle - 0.05) then
    K.door = true
    local s = K.f.s
    L.door(L.key, now, s[1], s[2], s[3], K.went + RUN * max(0, K.t0 - (L.cameIn or 0) - 1.5))
  end
  -- enough of this one: the next. While the camera turns, this one's kept, while it's well in sight (how
  -- far the camera turns is then seen as it goes, not guessed over the moment the marker takes to turn)
  -- (one to a side or in a corner, which says nothing: the next at once. The marker slow to turn - not
  -- as measured - longer each, and one well in sight kept while you turn the camera: how far it turns seen)
  local last = K.recent[#K.recent]
  local useless = last and (last.kind == "side" or last.kind == "corner")
  local slow = (K.lag or 0.03) > SLOW
  -- (followed, the map closed, found well: a few a second only; stopped a moment ago, less sure, one or two not
  -- believed: as fast as ever a while)
  local quiet = L.follow and not L.watching and L.state == "found" and not slow
  if quiet then
    local stood = now - max(K.turnAt or -10, K.moveAt or -10)
    if stood > 0 and stood < QUIET.settle or doubtOf(K.f) > QUIET.doubt or K.doubts > 0 or K.jump or K.f.P[I(3, 3)] > 900
      or K.f.P[I(6, 6)] > 0.01 then K.swift = max(K.swift or 0, now + 0.3) end
    if stood >= QUIET.settle and now >= (K.swift or 0) and K.calm and not useless and K.arrived then
      K.rest = { x = x, y = y, next = now + QUIET.look }
      return
    end
    if now < (K.swift or 0) then quiet = false end
  end
  if quiet and (K.burst or 0) <= 0 then
    local held = now - (K.burstAt or 0)
    if held >= QUIET.most or (held >= QUIET.hold and K.calm) then
      K.burst = QUIET.burst - 1
      nextOne(now)
    elseif useless and now - K.arrivedAt >= QUIET.off then
      nextOne(now)
    end
  elseif useless or (K.samples >= 2 and now - K.arrivedAt >= (slow and 0.12 or DWELL)) then
    local keep = slow and K.turning and not cl and abs(x - sc.cx) < sc.w * 0.3 and abs(y - sc.cy) < sc.h * 0.3 and now - K.arrivedAt < 3
    if not keep then
      K.burst, K.burstAt = quiet and K.burst - 1 or 0, now
      nextOne(now)
    end
  end
end

driver:SetScript("OnUpdate", function()
  local now = GetTime()
  local ok, err = pcall(step, now)
  if not ok then
    K.holdUntil = now + 1
    S.log("!," .. tostring(err), true)
    if ns.debug then geterrorhandler()(err) end
  end
end)

---------------------------------------------------------------------------------------------------
-- outside
---------------------------------------------------------------------------------------------------
function S.available()
  local Nv = C_Navigation
  return Nv ~= nil and Nv.GetFrame ~= nil and Nv.HasValidScreenPosition ~= nil and Nv.WasClampedToScreen ~= nil
    and C_SuperTrack ~= nil and C_SuperTrack.SetSuperTrackedMapPin ~= nil and ns.TaxiSpots ~= nil and WorldFrame ~= nil
end

-- key: the dungeon (its mapID); frames: its floors' boxes; continent of its entrance (0, 1, nil: not
-- known); zmid, zspan: its height, when it's known, and how far from it you may be. hint: { x, y } where
-- you may be
function S.start(key, frames, continent, zmid, zspan, hint)
  if not S.available() or type(frames) ~= "table" then return false end
  local bx = { math.huge, math.huge, -math.huge, -math.huge }
  local n = 0
  for _, f in ipairs(frames) do
    if f then
      bx[1], bx[2], bx[3], bx[4] = min(bx[1], f[1]), min(bx[2], f[2]), max(bx[3], f[3]), max(bx[4], f[4])
      n = n + 1
    end
  end
  if n == 0 then return false end
  local now = GetTime()
  -- (its parts, where they lie far apart: the main one's middle; the middle of one far from that, if there's one)
  local parts, one = type(frames.find) == "table" and #frames.find > 0 and frames.find or nil, bx
  K.mid2 = nil
  if parts then
    one = parts[1]
    for _, a in ipairs(parts) do
      local dx, dy = (a[1] + a[3] - one[1] - one[3]) / 2, (a[2] + a[4] - one[2] - one[4]) / 2
      if dx * dx + dy * dy > 3000 * 3000 then K.mid2 = { (a[1] + a[3]) / 2, (a[2] + a[4]) / 2 } end
    end
  end
  K.areas = parts or { { bx[1], bx[2], bx[3], bx[4] } }
  K.box, K.mid = bx, { (one[1] + one[3]) / 2, (one[2] + one[4]) / 2 }
  K.cont = continent
  K.cands, K.around = candidates(continent)
  if #K.around < 3 then return false end
  K.guess, K.status, K.contMiss = nil, {}, {}
  local hz, nz = 0, 0
  for k = 1, min(8, #K.cands) do hz, nz = hz + K.cands[k].z, nz + 1 end
  -- (your height: the dungeon's, where it's known; where you were found in it before; else the flight
  -- masters' round about, give or take a lot)
  local known = not zmid and db() and type(db().navZ) == "table" and tonumber(db().navZ[tostring(key)]) or nil
  K.prior = { z = zmid or known or hz / nz, zs = zmid and zspan or known and 60 or HEIGHT }
  if not parts then K.areas[1][5], K.areas[1][6] = K.prior.z, K.prior.zs end
  for _, a in ipairs(K.areas) do
    if a.ground and not a.room then
      local _, none = a.ground[7]:gsub(" ", "")
      a.room = (#a.ground[7] - none) * a.ground[3] ^ 2
      local low, high = 255, 0
      for c in a.ground[7]:gmatch("[^ ]") do low, high = min(low, c:byte()), max(high, c:byte()) end
      a.flat = (high - low) * a.ground[6] < 40
    end
  end
  K.mine = {}
  for _, t in ipairs(K.cands) do K.mine[t.id] = true end
  K.saved = L.h.remember(K.mine)
  local saved = K.saved
  if type(saved.quest) == "number" and saved.quest > 0 then call(C_SuperTrack.SetSuperTrackedQuestID, 0) end
  if saved.waypoint then call(C_SuperTrack.SetSuperTrackedUserWaypoint, false) end
  L.h.guide(false)
  K.rest, K.retryAt, K.noteAt, K.elseAt, K.aside, K.swift, K.jump, K.odd, K.wayAt, K.calm = nil, 0, 0, 0, nil, 0, nil, nil, nil, true
  K.suspect, K.work, K.nextLook, K.fallAt, K.deep, K.astray, K.nextGround = nil, nil, 0, nil, nil, nil, 0
  if K.lastKey ~= key then K.lastKey, K.lastPart, K.nameIn, K.high, K.highOk = key, nil, {}, nil, nil end
  K.only, K.rival, K.nextRival, K.against, K.nearAt = nil, nil, 0, nil, nil
  K.tie, K.nameAt, K.offSince, K.partAt, K.nextProbe = nil, 0, nil, 0, 0
  K.oa, K.os, K.went, K.odoAt, K.strayAt, K.vel, K.lead, K.door, K.nextWay, K.blamed = 0, 0, 0, nil, nil, nil, nil, nil, 0, {}
  K.found, K.good, K.doubts, K.yielded, K.holdUntil, K.hyps, K.best, K.nextSift = false, 0, 0, false, 0, nil, nil, 0
  K.anySeen, K.silent, K.findingAt, K.foreignAt, K.seenAt = false, 0, now, nil, nil
  K.cur, K.prev, K.last, K.rough, K.recent, K.turnN, K.aroundAt = nil, nil, nil, nil, {}, 0, 0
  K.turnAt, K.moveAt, K.nextFix, K.nextSpeed, K.nextLog, K.shown, K.judges = nil, nil, 0, 0, 0, nil, nil
  K.hint = hint
  local k = L.kept
  if not K.hint and k and k.key == key and now - k.at < KEEP then K.hint = { k.x, k.y, z = k.z, at = k.at } end
  L.kept = nil
  -- (where you were found last in here, and how far you've gone since: one start to find you from - only
  -- one: a boss's pull, a portal, aren't in how far you've gone)
  local last, _, sd = L.lastPlace(key, now, true)
  if not hint and last and sd and not (K.hint and K.hint.at and RUN * (now - K.hint.at) < sd) then
    K.hint = { last.x, last.y, z = last.z, at = now, went = 0, sd = sd }
  end
  -- (come in a moment ago: by one of the doors)
  K.doors = nil
  local doors, ago = nil, nil
  if not K.hint then doors, ago = L.doors(key, now) end
  if doors then
    K.doors = {}
    for i, q in ipairs(doors) do K.doors[i] = { q[1], q[2], z = q[3], at = now, went = 0, sd = 15 + RUN * ago } end
  end
  K.t0 = now
  K.logFrames = (db() and db().navLogOn or K.test) and true or false
  scr.at = -10
  local sc = screen(now)
  -- (the bottom edge's scale for markers behind the camera: as learnt for this screen's width, else as
  -- measured on a 21:9 one - the half width, 3 in, to a quarter turn)
  local d = db()
  local wide = sc and fmt("%.0f", sc.W)
  local learnt = d and wide and type(d.navBack) == "table" and tonumber(d.navBack[wide]) or nil
  local known = learnt or wide and BACKS[wide]
  K.back, K.backSure, K.backLearnt, K.backs = known or (sc and (sc.W / 2 - 3) / (pi / 2) or 580), known ~= nil, learnt ~= nil, {}
  K.back0, K.near, K.relearnt = K.back, nil, nil
  if #K.lags == 0 and d and type(d.navLags) == "table" then
    for _, v in ipairs(d.navLags) do
      if type(v) == "number" and v >= 0 and v < LAG_MAX and #K.lags < 5 then K.lags[#K.lags + 1] = v end
    end
    if #K.lags > 0 then K.lag = max(unpack(K.lags)) end
  end
  local nf = call(C_Navigation.GetFrame)
  local nes = nf and plain(call(nf.GetEffectiveScale, nf))
  local pw, ph = call(GetPhysicalScreenSize)
  S.log(fmt("S,%s,%s,%s,%s,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.2f,%s,%.0f,%.0f,%.0f,%.0f,%.1f,%.1f,%s,%s,%s,%s,%s,%s,%.4f", date and date("%Y-%m-%d %H:%M:%S") or "",
    tostring(key), tostring(continent), sc and fmt("%.0f", sc.fov) or "-", sc and sc.cx or 0, sc and sc.cy or 0, sc and sc.w or 0,
    sc and sc.h or 0, sc and sc.W or 0, sc and sc.H or 0, sc and sc.F or 0, fmt("%.2f%s", K.back, K.backSure and "" or "?"), bx[1], bx[2], bx[3], bx[4],
    K.prior.z, K.prior.zs, tostring(ns.VERSION), tostring(sc and sc.es), tostring(sc and sc.ues), tostring(nes), tostring(plain(pw)),
    tostring(plain(ph)), K.k or 1))
  L.running, L.key, L.mode, L.state = true, key, "sight", "finding"
  nextOne(now)
  driver:Show()
  return true
end

function S.stop()
  if L.mode ~= "sight" then return end
  driver:Hide()
  local s = K.f.s
  -- (the height you were found at, sure enough, remembered for the dungeon)
  local d = db()
  if d and K.found and not K.test and doubtOf(K.f) < 6 and K.f.P[I(3, 3)] < 100 and (K.good or 0) >= 10 then
    d.navZ = type(d.navZ) == "table" and d.navZ or {}
    d.navZ[tostring(L.key)] = floor(s[3] * 10 + 0.5) / 10
  end
  -- (where you were found: kept for the next opening - and, made sure of, for as long as you're in here)
  if K.found and not K.test then
    L.kept = { key = L.key, x = s[1], y = s[2], z = s[3], at = GetTime() }
    if L.state == "found" then L.note(L.key, s[1], s[2], s[3]) end
  end
  -- (ours let go of, yours given back - unless something else has been guided to meanwhile: left as it is)
  local kind, id = pinNow()
  local aside, mine = K.yielded and K.aside or K.saved, K.mine
  local give = not K.yielded or (kind == TAXI and K.cur and id == K.cur.id)
  L.running, L.key, L.state, L.mode = false, nil, "off", nil
  if give then
    if kind == TAXI and mine[id] then call(C_SuperTrack.ClearSuperTrackedMapPin) end
    L.h.giveBack(aside, mine)
  end
  L.h.guide(true)
  K.found, K.yielded, K.saved, K.aside, K.cur, K.shown, K.rest, K.jump, K.work = false, false, nil, nil, nil, nil, nil, nil, nil
  S.log(fmt("Q,%.3f", GetTime() - (K.t0 or 0)))
end

-- the map opened, followed: stopped for something else, on again at once
function S.claim()
  if L.mode == "sight" and L.running and K.yielded then resume(GetTime()) end
end

-- which way you face: the way you go (turned back by the keys you hold: backwards, sideways); standing,
-- the way the camera looks
local function facing(s)
  local vx, vy = s[4], s[5]
  if sqrt(vx * vx + vy * vy) < 1.5 then return s[6] end
  local way = atan2(vy, vx)
  local ahead, side = K.ahead or 0, K.side or 0
  if ahead ~= 0 or side ~= 0 then way = way - atan2(side, ahead) end
  return way
end

-- where you are now: the filter's place carried on by your speed (half a second at most), eased into from
-- what was given out last (a big jump at once), and the way you face
function S.get(now)
  if not (L.running and K.found) or L.state ~= "found" then return end
  local s = K.f.s
  local dt = min(max(now - K.f.at, 0), 0.5)
  local x, y = s[1] + s[4] * dt, s[2] + s[5] * dt
  local face = facing(s)
  local shown = K.shown
  if shown and now > shown.at then
    local dx, dy = x - shown.x, y - shown.y
    if dx * dx + dy * dy < SNAP * SNAP then
      local k = 1 - exp(-(now - shown.at) / EASE)
      x, y = shown.x + dx * k, shown.y + dy * k
    end
    if face and shown.facing then
      local by = wrap(face - shown.facing)
      face = shown.facing + by * (1 - exp(-(now - shown.at) / EASE_TURN))
    end
  elseif shown then
    x, y, face = shown.x, shown.y, shown.facing
  end
  K.shown = { x = x, y = y, facing = face, at = now }
  return x, y, s[3], face
end

function S.doubt()
  if not K.found then return end
  return doubtOf(K.f)
end

-- how it goes (for /gmap where)
function S.info()
  local s, sc = K.f.s, scr
  local seen = 0
  for _, r in ipairs(K.recent) do if not r.cl and GetTime() - r.at < 3 then seen = seen + 1 end end
  local text = fmt("by sight: %s, %d believed, %d doubted in a row; markers seen (3 s): %d; flight masters: %d (%s); " ..
    "marker turns in %.2f s; camera: fov %s, zoom %.1f; markers behind it: %s", L.state, K.good or 0, K.doubts or 0, seen,
    #K.cands, K.cont and ("continent " .. K.cont) or ((K.status or {})[0] == "none" and "continent 1")
      or ((K.status or {})[1] == "none" and "continent 0") or "both continents", K.lag or 0.15, sc.fov and fmt("%.0f", sc.fov) or "?",
    K.zoom or -1, fmt("%.1f a radian%s", K.back or 0, K.backLearnt and "" or K.backSure and " (as measured)" or " (not yet learnt)"))
  return { found = K.found, good = K.good or 0, doubts = K.doubts or 0, lag = K.lag or 0, flights = "", text = text,
    x = K.found and s[1] or nil, y = K.found and s[2] or nil, z = K.found and s[3] or nil, yaw = K.found and s[6] or nil,
    pitch = K.found and s[8] or nil }
end

---------------------------------------------------------------------------------------------------
-- the camera's angle of view, learnt outdoors (/gmap navtest): where you are is known there, so from the
-- markers seen while the camera stood still (each still spell: which way it looked, its tilt), how much
-- wider or narrower it is than the setting says (k: the focal length's factor)
---------------------------------------------------------------------------------------------------
-- spells: { { x, y (you), list = { { t, u0, v0 (as the setting's focal length has them), d } } } }
local function calibrate(spells, z0, zs)
  local W = #spells
  local n = 2 + 2 * W
  local q = { 1, z0 }
  for w, sp in ipairs(spells) do
    local r = sp.list[1]
    q[1 + 2 * w], q[2 + 2 * w] = aim(sp.x, sp.y, z0, { t = r.t, u = r.u0, v = r.v0 })
  end
  local A, b = {}, {}
  local J = {}
  local function normal(qq)
    for i = 1, n * n do A[i] = 0 end
    for i = 1, n do b[i] = 0 end
    local cost, m = 0, 0
    local k, wgt = qq[1], 1 / (SIG * SIG)
    for w, sp in ipairs(spells) do
      local ip = 1 + 2 * w
      for _, r in ipairs(sp.list) do
        local t = r.t
        local u, v, Z, ux, uy, uz, upsi, uphi, vx, vy, vz, vpsi, vphi = proj(sp.x, sp.y, qq[2], qq[ip], qq[ip + 1], r.d, t.x, t.y, t.z)
        if not u then return math.huge end
        for row = 1, 2 do
          local e = row == 1 and r.u0 - k * u or r.v0 - k * v
          for i = 1, n do J[i] = 0 end
          J[1] = row == 1 and u or v
          J[2] = k * (row == 1 and uz or vz)
          J[ip] = k * (row == 1 and upsi or vpsi)
          J[ip + 1] = k * (row == 1 and uphi or vphi)
          cost, m = cost + e * e * wgt, m + 1
          for i = 1, n do
            if J[i] ~= 0 then
              b[i] = b[i] + J[i] * e * wgt
              for j = 1, n do if J[j] ~= 0 then A[(i - 1) * n + j] = A[(i - 1) * n + j] + J[i] * J[j] * wgt end end
            end
          end
        end
      end
    end
    local wz = 1 / (zs * zs)
    cost = cost + (z0 - qq[2]) ^ 2 * wz
    A[n + 2], b[2] = A[n + 2] + wz, b[2] + (z0 - qq[2]) * wz
    return cost, m
  end
  local function solveN(M, v)
    local R = {}
    for i = 1, n do
      R[i] = {}
      for j = 1, n do R[i][j] = M[(i - 1) * n + j] end
      R[i][n + 1] = v[i]
    end
    for c = 1, n do
      local p, best = c, abs(R[c][c])
      for r = c + 1, n do if abs(R[r][c]) > best then p, best = r, abs(R[r][c]) end end
      if best < 1e-15 then return end
      R[c], R[p] = R[p], R[c]
      for r = c + 1, n do
        local f = R[r][c] / R[c][c]
        if f ~= 0 then for j = c, n + 1 do R[r][j] = R[r][j] - f * R[c][j] end end
      end
    end
    local x = {}
    for i = n, 1, -1 do
      local v2 = R[i][n + 1]
      for j = i + 1, n do v2 = v2 - R[i][j] * x[j] end
      x[i] = v2 / R[i][i]
    end
    return x
  end
  local cost, m = normal(q)
  if cost == math.huge then return end
  local lambda = 1e-3
  for _ = 1, 60 do
    local M = {}
    for i = 1, n * n do M[i] = A[i] end
    for i = 1, n do M[(i - 1) * n + i] = A[(i - 1) * n + i] * (1 + lambda) + 1e-12 end
    local dq = solveN(M, b)
    if not dq then return end
    local q2 = {}
    for i = 1, n do q2[i] = q[i] + dq[i] end
    local c2 = normal(q2)
    if c2 < cost then
      q, cost, lambda = q2, c2, max(lambda / 10, 1e-9)
      if abs(dq[1]) < 1e-6 then break end
    else
      normal(q)
      lambda = lambda * 10
      if lambda > 1e9 then break end
    end
  end
  cost, m = normal(q)
  local e1 = {}
  for i = 1, n do e1[i] = i == 1 and 1 or 0 end
  local x = solveN(A, e1)
  if not x or x[1] <= 0 then return end
  return q[1], sqrt(x[1]), sqrt(cost / max(m, 1)), q[2]
end

---------------------------------------------------------------------------------------------------
-- /gmap navtest: the same outdoors, where where you are is known - for the log (and said as it goes);
-- the camera's angle of view learnt from it
---------------------------------------------------------------------------------------------------
local TEST_FOR = 90
function S.test()
  local say = ns.say
  if K.test then
    local was = K.test
    K.test = nil
    if L.mode == "sight" and L.key == "navtest" then S.stop() end
    say(fmt("navtest stopped (%d s). /reload saves its log", GetTime() - was.at))
    return
  end
  if L.running then return say("navtest: the dungeon map is finding you; close it first") end
  local y0, x0, z0, inst = UnitPosition("player")
  local x, y = plain(y0), plain(x0)
  inst = plain(inst)
  if type(x) ~= "number" or type(y) ~= "number" or (inst ~= 0 and inst ~= 1) then
    return say("navtest: outdoors in the Eastern Kingdoms or Kalimdor only (where the game says where you are)")
  end
  local test = { at = GetTime(), next = 0, spells = {}, z = plain(z0) ~= 0 and plain(z0) or nil }
  -- a marker seen (the camera still, you too): into the still spell going on; a spell over (the camera
  -- turned, you moved) kept if it saw two flight masters at least, and the angle of view learnt again
  function test.seen(t, x, y, now)
    local ty, tx = UnitPosition("player")
    ty, tx = plain(ty), plain(tx)
    local sp = test.spell
    -- (the camera turned, or you moved, since it began - even with no marker seen meanwhile: over)
    if sp and ((K.turnAt or 0) >= sp.at or (K.moveAt or 0) >= sp.at or not ty) then
      if sp.n >= 2 then
        test.spells[#test.spells + 1] = sp
        if #test.spells > 16 then table.remove(test.spells, 1) end
        test.learn()
      end
      test.spell, sp = nil, nil
    end
    if K.turning or K.moving or not ty then return end
    if not sp then
      sp = { x = ty, y = tx, list = {}, by = {}, n = 0, at = now }
      test.spell = sp
    end
    local r = sp.by[t]
    if not r then
      r = { t = t }
      sp.by[t], sp.n = r, sp.n + 1
      sp.list[#sp.list + 1] = r
    end
    r.u0, r.v0, r.d = (x - scr.cx) / scr.F0, (y - scr.cy) / scr.F0, K.zoom or 10
  end
  function test.learn()
    if #test.spells < 3 then return end
    local hz, nz = 0, 0
    for k = 1, min(6, #K.cands) do hz, nz = hz + K.cands[k].z, nz + 1 end
    local z0, zs = test.z or hz / nz, test.z and 3 or HEIGHT
    local k, sd, fit, z = calibrate(test.spells, z0, zs)
    if not k then return end
    -- (one spell that doesn't fit - a marker taken for another's: the fit without it, it let go of)
    if fit > 3 and #test.spells > 3 then
      local bestW, bestFit
      for w = 1, #test.spells do
        local rest = {}
        for v, sp in ipairs(test.spells) do if v ~= w then rest[#rest + 1] = sp end end
        local _, _, f2 = calibrate(rest, z0, zs)
        if f2 and (not bestFit or f2 < bestFit) then bestW, bestFit = w, f2 end
      end
      if bestW and bestFit < 3 then
        S.log(fmt("k,%.3f,drop,%d,%.2f", GetTime() - K.t0, bestW, bestFit))
        table.remove(test.spells, bestW)
        k, sd, fit, z = calibrate(test.spells, z0, zs)
        if not k then return end
      end
    end
    S.log(fmt("k,%.3f,%d,%.5f,%.5f,%.2f,%.1f", GetTime() - K.t0, #test.spells, k, sd, fit, z))
    test.k = { k, sd, fit }
    if sd < 0.003 and fit < 3 and k > 0.7 and k < 1.4 then
      local d = db()
      if d then
        d.navK = type(d.navK) == "table" and d.navK or {}
        d.navK[scr.fov] = k
      end
      -- (changed: where you were found from the old one isn't right - found again, from what's seen now)
      if abs(k - (K.k or 1)) > 0.001 then
        K.found, K.hyps, K.best, K.recent = false, nil, nil, {}
        if L.state == "found" then L.state = "finding" end
      end
      scr.at = -10
    end
  end
  function test.truth(now)
    if now < (test.nextG or 0) then return end
    test.nextG = now + 0.1
    local ty, tx, tz = UnitPosition("player")
    local face = plain(call(GetPlayerFacing))
    local dist = plain(call(C_Navigation.GetDistance))
    S.log(fmt("G,%.3f,%s,%s,%s,%s,%s", now - K.t0, tostring(plain(ty)), tostring(plain(tx)), tostring(plain(tz)), tostring(face),
      tostring(dist)))
    if now >= test.next then
      test.next = now + 5
      local s = K.f.s
      local gx, gy = plain(ty), plain(tx)
      local kk = test.k and fmt("; angle of view x%.4f (+-%.4f, fit %.1f, %d still spells)", test.k[1], test.k[2], test.k[3], #test.spells) or
        fmt("; %d still spells", #test.spells)
      if K.found and gx then
        say(fmt("navtest: %s, %.1f yards off (doubt %.1f), camera %.0f deg%s", L.state, sqrt((s[1] - gx) ^ 2 + (s[2] - gy) ^ 2),
          S.doubt() or -1, (face and wrap(s[6] - face) or 0) * 180 / pi, kk))
      else
        say("navtest: " .. L.state .. "..." .. kk)
      end
    end
    if now - test.at > TEST_FOR then S.test() end
  end
  K.test = test
  local frames = { { x - 250, y - 250, x + 250, y + 250 } }
  if not S.start("navtest", frames, inst, plain(z0) ~= 0 and plain(z0) or nil, 100) then
    K.test = nil
    return say("navtest: no flight masters to guide to round here")
  end
  say("navtest: running " .. TEST_FOR .. " s. Stand still and turn the camera round with the right mouse button in small " ..
    "steps, holding it still a second or two after each - twice round, tilting it a little up and down too. Then /reload (saves its log)")
end
