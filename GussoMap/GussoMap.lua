-- Gusso Map - the world map, seamless, in a window of its own (WoW: Forever)
--
-- Every zone's map on one canvas: you zoom from the whole world into a zone and on into the next
-- without the map ever switching. M opens it (Blizzard's map and its quest log stay on L). It never
-- touches Blizzard's map, so it can't cause "Interface action failed" there, and it opens at once:
-- art is loaded only for what's in view, a few textures a frame, and fades in when it's there.
--
-- Mouse: the wheel zooms at the cursor, drag pans (and throws), click zooms into the zone or city
-- under the cursor, right-click zooms out a level, Ctrl+click puts a pin down or takes the one under
-- the cursor away, click on a pin makes it the game's waypoint (when the game allows one).
-- It opens on you; opened again within a minute of closing it, it keeps the view you left.
--
-- The art is Blizzard's own, from the client: the world's and the continents' maps, each zone's
-- explored-area pieces (all of them, explored or not: Data.lua lists them) and the cities' maps.
-- A zone's own map fills the land between its pieces (its border mountains, coasts) through the
-- mask of how far its map paints (Media\Territory: made by OpenMap from Blizzard's art).
--
-- This file is the map itself; the files after it put things on it (ns: Geo, View, Art, Marks ...):
-- Detail.lua (the game's minimap up close, caves), Questie.lua (quests, HandyNotes), Places.lua
-- (dungeons, flight masters, boats, townsfolk), Dungeon.lua (a dungeon's own map), Quests.lua (your
-- quests beside the map), Social.lua (guild and friends), Search.lua, Settings.lua.

local ADDON_NAME, ns = ...
local VERSION = "2.21.0"

local WORLD = 947
local MEDIA = "Interface\\AddOns\\GussoMap\\Media\\"
-- zoom 1: the whole world fits. Zoomed all the way out (0.9) it's the world's own map; a step in, the
-- continents' (they're nearly as tall as the world, so their own size is barely past 1)
local WORLD_ZOOM = 0.9
local CONT_FADE = { 0.92, 1.0 }   -- zoom where the continents' own maps come in
local DETAIL_FADE = { 2.0, 2.9 }  -- ... and the zones' detail (the Barrens, tall, fit at about 3)
local DETAIL_EARLY = 0.9          -- the zones' files start loading at this share of DETAIL_FADE's start
local CITY_FADE = { 0.16, 0.34 }  -- a city's share of the view's width where its own map comes in
local LOAD_PER_FRAME = 40         -- textures given their file each frame (more is a hitch)
local RELEASE_AFTER = 4           -- seconds out of view before an area lets go of its files
local REOPEN = 60                 -- opened again within this long after closing: the view you left
local ZOOM_STEP = 1.35            -- per notch of the wheel
local MIN_W, MIN_H = 520, 380     -- the window's smallest size
local TOP, SIDE, BOTTOM = 21, 2, 2 -- the map's inset in the window: title bar, border
local BG = { 0.075, 0.09, 0.105 } -- past the world's edge
local PIN_SIZE, PIN_HIT = 28, 13
local GOSSIP_SIZE, GOSSIP_REACH = 24, 15  -- a guard's directions: the flag's size; you're there within (yards)
local HINT_OPENS = 6              -- the mouse hint shows the first few times the map opens

local isSecret = issecretvalue or function() return false end
local function plain(v)
  if isSecret(v) then return nil end
  return v
end
local function results(ok, ...)
  if ok then return ... end
end
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  return results(pcall(fn, ...))
end
local function clamp(v, a, b)
  if v < a then return a elseif v > b then return b end
  return v
end
-- 0 at a, 1 at b, smooth in between
local function smooth(x, a, b)
  if b <= a then return x >= b and 1 or 0 end
  local t = clamp((x - a) / (b - a), 0, 1)
  return t * t * (3 - 2 * t)
end
local function say(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffGusso Map:|r " .. msg)
end
local function sound(name)
  local id = SOUNDKIT and SOUNDKIT[name]
  if id then call(PlaySound, id) end
end

local DB
local UI = {}   -- the window's frames, made the first time it opens
-- the view: s (screen px per world unit), cx, cy (its centre, world units), w, h (its size)
local V = { s = 1, cx = 501, cy = 334, w = 1000, h = 660, ver = 0 }
local Geo, View, Art, Over, Pins, Hover, Win, Bind, Map, Marks = {}, {}, {}, {}, {}, {}, {}, {}, {}, {}

-- what the other files use
ns.VERSION, ns.WORLD, ns.MEDIA, ns.DETAIL_FADE = VERSION, WORLD, MEDIA, DETAIL_FADE
ns.Geo, ns.View, ns.Art, ns.Over, ns.Pins, ns.Hover, ns.Win, ns.Map, ns.Marks = Geo, View, Art, Over, Pins, Hover, Win, Map, Marks
ns.V, ns.UI = V, UI
ns.plain, ns.call, ns.clamp, ns.smooth, ns.say, ns.sound, ns.isSecret = plain, call, clamp, smooth, say, sound, isSecret
function ns.db() return DB end
-- settings and their defaults (each file adds its own)
ns.DEFAULTS = { bindM = true, pvpGameMap = true, unexplored = "dim", brightness = 1, moveFade = false }
-- each file's part in what happens: build (the window made), show, hide, tick (now, dt), view (it moved),
-- login, setting (key, value), explored (a zone's map changed)
ns.hooks = { build = {}, show = {}, hide = {}, tick = {}, view = {}, login = {}, setting = {}, explored = {} }
local function run(name, ...)
  for _, fn in ipairs(ns.hooks[name]) do
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
  end
end
ns.run = run

---------------------------------------------------------------------------------------------------
-- where things are: world units are the pixels of Azeroth's map (947); every map is placed on it
-- by C_Map.GetMapRectOnMap
---------------------------------------------------------------------------------------------------
Geo.W, Geo.H = 1002, 668
Geo.rects, Geo.names, Geo.zones, Geo.continents = {}, {}, {}, {}
Geo.CITY_ZONE = ns.CITY_ZONES or {}
local TYPE_CONT, TYPE_ZONE = 2, 3

function Geo.init()
  if Enum and Enum.UIMapType then
    TYPE_CONT = Enum.UIMapType.Continent or TYPE_CONT
    TYPE_ZONE = Enum.UIMapType.Zone or TYPE_ZONE
  end
  local layers = call(C_Map.GetMapArtLayers, WORLD)
  local l = layers and layers[1]
  local w, h = l and plain(l.layerWidth), l and plain(l.layerHeight)
  if w and h and w > 0 and h > 0 then Geo.W, Geo.H = w, h end
end

-- a map's rectangle on the world (left, top, right, bottom), cached; nothing when it isn't on it
function Geo.rect(mapID)
  if not mapID then return end
  local r = Geo.rects[mapID]
  if r == nil then
    if mapID == WORLD then
      r = { 0, 0, Geo.W, Geo.H }
    else
      local l, rr, t, b = call(C_Map.GetMapRectOnMap, mapID, WORLD)
      l, rr, t, b = plain(l), plain(rr), plain(t), plain(b)
      if l and rr and t and b and rr > l and b > t then
        r = { l * Geo.W, t * Geo.H, rr * Geo.W, b * Geo.H }
      else
        r = false
      end
    end
    Geo.rects[mapID] = r
  end
  if r then return r[1], r[2], r[3], r[4] end
end

function Geo.toWorld(mapID, x, y)
  local L, T, R, B = Geo.rect(mapID)
  if not L then return end
  return L + x * (R - L), T + y * (B - T)
end

function Geo.fromWorld(mapID, wx, wy)
  local L, T, R, B = Geo.rect(mapID)
  if not L then return end
  return (wx - L) / (R - L), (wy - T) / (B - T)
end

function Geo.info(mapID)
  local info = mapID and call(C_Map.GetMapInfo, mapID)
  if type(info) == "table" then return info end
end

function Geo.name(mapID)
  local n = Geo.names[mapID]
  if n == nil then
    local info = Geo.info(mapID)
    n = info and plain(info.name) or false
    Geo.names[mapID] = n
  end
  return n or nil
end

-- the zone a map belongs to (itself when it's a zone, a continent or the world): micro maps and
-- the like climb to their zone
function Geo.zoneOf(mapID)
  local m = mapID
  for _ = 1, 8 do
    if not m then return end
    local info = Geo.info(m)
    local t = info and plain(info.mapType)
    if t and t <= TYPE_ZONE then return m end
    m = info and plain(info.parentMapID)
  end
end

-- the first map up from this one that's on the world (an instance's: its zone, when it has one)
function Geo.outer(mapID)
  local m = mapID
  for _ = 1, 8 do
    if not m then return end
    if m ~= WORLD and Geo.rect(m) then return m end
    local info = Geo.info(m)
    m = info and plain(info.parentMapID)
  end
end

-- the continents, and their zones and cities, as the game lists them
function Geo.enumerate()
  if Geo.done then return end
  Geo.done = true
  for _, c in ipairs(call(C_Map.GetMapChildrenInfo, WORLD, TYPE_CONT) or {}) do
    local id = plain(c.mapID)
    if id and Geo.rect(id) then
      Geo.continents[#Geo.continents + 1] = id
      for _, z in ipairs(call(C_Map.GetMapChildrenInfo, id, TYPE_ZONE) or {}) do
        local zid = plain(z.mapID)
        if zid and not Geo.zones[zid] and Geo.rect(zid) then
          local city = Geo.CITY_ZONE[zid] ~= nil or plain(call(C_Map.IsCityMap, zid)) == true
          Geo.zones[zid] = { id = zid, cont = id, city = city }
        end
      end
    end
  end
end

-- the maps under a world point, from the world down: { 947, continent, zone[, city] }. A city's map
-- covers a wide rectangle round it (the continent gives it for all of it), so it counts only in the
-- middle of that; nearer its edge the point is its zone's
function Geo.chain(wx, wy)
  local chain = { WORLD }
  local u, v = wx / Geo.W, wy / Geo.H
  if not (u >= 0 and u <= 1 and v >= 0 and v <= 1) then return chain end
  local info = call(C_Map.GetMapInfoAtPosition, WORLD, u, v)
  local cont = info and plain(info.mapID)
  if not cont or cont == WORLD or not Geo.rect(cont) then return chain end
  chain[2] = cont
  local x, y = Geo.fromWorld(cont, wx, wy)
  info = call(C_Map.GetMapInfoAtPosition, cont, x, y)
  local id = info and plain(info.mapID)
  local t = info and plain(info.mapType)
  if not id or id == cont or (t and t ~= TYPE_ZONE) or not Geo.rect(id) then return chain end
  local zone = Geo.CITY_ZONE[id]
  if zone and Geo.rect(zone) then
    chain[3] = zone
    local cx, cy = Geo.fromWorld(id, wx, wy)
    if cx > 0.25 and cx < 0.75 and cy > 0.25 and cy < 0.75 then chain[4] = id end
  else
    chain[3] = id
  end
  return chain
end

function Geo.levels(mapID)
  local lo, hi = call(C_Map.GetMapLevels, mapID)
  lo, hi = plain(lo), plain(hi)
  if type(lo) == "number" and type(hi) == "number" and hi > 0 then return lo, hi end
  local t = ns.LEVELS and ns.LEVELS[mapID]
  if t then return t[1], t[2] end
end

local function vecXY(pos)
  if type(pos) ~= "table" and type(pos) ~= "userdata" then return end
  if isSecret(pos) then return end
  local x, y
  if pos.GetXY then x, y = call(pos.GetXY, pos) else x, y = pos.x, pos.y end
  return plain(x), plain(y)
end

-- a unit's place on the world: wx, wy, its map, x, y on that map (nothing in an instance, unknown)
function Geo.unit(unit)
  local best = plain(call(C_Map.GetBestMapForUnit, unit))
  if not best or not Geo.rect(best) then return end
  local x, y = vecXY(call(C_Map.GetPlayerMapPosition, best, unit))
  if type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then return end
  local wx, wy = Geo.toWorld(best, x, y)
  if wx then return wx, wy, best, x, y end
end

-- the name of the explored area at a zone's point (a village, a camp ...), when you've been there
function Geo.areaName(zone, x, y)
  if not (C_MapExplorationInfo and C_MapExplorationInfo.GetExploredAreaIDsAtPosition and CreateVector2D) then return end
  local ids = call(C_MapExplorationInfo.GetExploredAreaIDsAtPosition, zone, CreateVector2D(x, y))
  local id = type(ids) == "table" and plain(ids[1])
  if not id then return end
  local name = plain(call(C_Map.GetAreaInfo, id))
  if type(name) == "string" and name ~= "" then return name end
end

-- World positions in yards on a game continent (0 Eastern Kingdoms, 1 Kalimdor), as the game's tables
-- give dungeons, flight masters, the minimap's tiles: placed by the continent map's corners in yards
-- (C_Map.GetWorldPosFromMapPos). Which way the yards' X and Y run along the map's x and y is settled
-- once, on Stormwind's flight master (as OpenMap does)
Geo.CONT_MAP = { [0] = 1415, [1] = 1414 }
Geo.corners = {}
function Geo.cornersOf(cont)
  local c = Geo.corners[cont]
  if c ~= nil then return c end
  c = false
  local m = Geo.CONT_MAP[cont]
  if m and CreateVector2D and C_Map.GetWorldPosFromMapPos then
    local _, p0 = call(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(0, 0))
    local _, p1 = call(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(1, 1))
    local x0, y0 = vecXY(p0)
    local x1, y1 = vecXY(p1)
    if x0 and y0 and x1 and y1 and x1 ~= x0 and y1 ~= y0 then c = { x0, y0, x1, y1, m } end
  end
  Geo.corners[cont] = c
  return c
end
local function project(c, yx, yy, swap)
  local mx, my
  if swap then
    mx, my = (yx - c[1]) / (c[3] - c[1]), (yy - c[2]) / (c[4] - c[2])
  else
    mx, my = (yy - c[2]) / (c[4] - c[2]), (yx - c[1]) / (c[3] - c[1])
  end
  return Geo.toWorld(c[5], mx, my)
end
function Geo.fromYards(cont, yx, yy)
  local c = Geo.cornersOf(cont)
  if not c or not yx or not yy then return end
  if Geo.swap == nil then
    Geo.swap = false
    local e = Geo.cornersOf(0)
    if e then
      for _, try in ipairs({ false, true }) do
        local u, v = project(e, -8840.6, 489.7, try)
        for _, zone in ipairs({ 1429, 1453 }) do
          local L, T, R, B = Geo.rect(zone)
          if u and L and u >= L and u <= R and v >= T and v <= B then Geo.swap = try end
        end
      end
    end
  end
  return project(c, yx, yy, Geo.swap)
end
-- ... and back: a world point's yards on that continent
function Geo.toYards(cont, wx, wy)
  local c = Geo.cornersOf(cont)
  if not c then return end
  local mx, my = Geo.fromWorld(c[5], wx, wy)
  if not mx then return end
  if Geo.swap then
    return c[1] + mx * (c[3] - c[1]), c[2] + my * (c[4] - c[2])
  end
  return c[1] + my * (c[3] - c[1]), c[2] + mx * (c[4] - c[2])
end

-- a zone (or city, continent) by its name as the game gives it, any case
function Geo.byName(name)
  if type(name) ~= "string" or name == "" then return end
  if not Geo.nameIndex then
    Geo.enumerate()
    local idx = {}
    for _, c in ipairs(Geo.continents) do
      local n = Geo.name(c)
      if n then idx[n:lower()] = c end
    end
    for id in pairs(Geo.zones) do
      local n = Geo.name(id)
      if n then idx[n:lower()] = id end
    end
    Geo.nameIndex = idx
  end
  return Geo.nameIndex[name:lower()]
end

---------------------------------------------------------------------------------------------------
-- the view: a scroll frame over the canvas (the world, in world units): zoom is the canvas's scale,
-- panning its scroll (cheap: nothing is laid out again)
---------------------------------------------------------------------------------------------------
function View.fitWorld() return math.min(V.w / Geo.W, V.h / Geo.H) end
function View.zoom() return V.s / View.fitWorld() end
function View.limits()
  return View.fitWorld() * WORLD_ZOOM, math.max(V.w, V.h) / 10
end
function View.fitScale(L, T, R, B)
  local lo, hi = View.limits()
  return clamp(math.min(V.w / (R - L), V.h / (B - T)) * 0.92, lo, hi)
end
function View.toView(wx, wy) return (wx - V.cx) * V.s + V.w / 2, (wy - V.cy) * V.s + V.h / 2 end
function View.toWorld(px, py) return V.cx + (px - V.w / 2) / V.s, V.cy + (py - V.h / 2) / V.s end
function View.worldRect(margin)
  local hx, hy = V.w / (2 * V.s) * (1 + margin), V.h / (2 * V.s) * (1 + margin)
  return V.cx - hx, V.cy - hy, V.cx + hx, V.cy + hy
end

function View.clamp()
  local lo, hi = View.limits()
  V.s = clamp(V.s, lo, hi)
  if V.w / V.s >= Geo.W then V.cx = Geo.W / 2 else V.cx = clamp(V.cx, 0, Geo.W) end
  if V.h / V.s >= Geo.H then V.cy = Geo.H / 2 else V.cy = clamp(V.cy, 0, Geo.H) end
end

function View.apply()
  View.clamp()
  if V.applied ~= V.s then
    UI.canvas:SetScale(V.s)
    V.applied = V.s
  end
  UI.view:SetHorizontalScroll(V.cx - V.w / (2 * V.s))
  UI.view:SetVerticalScroll(V.cy - V.h / (2 * V.s))
  V.ver = V.ver + 1
  V.moved = true
  Over.layout()
  Marks.layout()
  run("view")
end

-- the cursor on the view (px from its top left), or nothing
function View.cursor()
  local view = UI.view
  local x, y = GetCursorPosition()
  local es = view:GetEffectiveScale()
  local l, t = view:GetLeft(), view:GetTop()
  if not (x and y and l and t and es and es > 0) then return end
  return x / es - l, t - y / es
end

function View.set(cx, cy, s)
  V.anim, V.wheel, V.vel = nil, nil, nil
  V.cx, V.cy, V.s = cx, cy, s
  View.apply()
end

-- glide to a view: eased, the zoom in equal ratios
function View.glide(cx, cy, s, dur)
  local lo, hi = View.limits()
  V.wheel, V.vel = nil, nil
  V.anim = { t = 0, dur = dur or 0.45, s0 = V.s, s1 = clamp(s, lo, hi), x0 = V.cx, y0 = V.cy, x1 = cx, y1 = cy }
end

function View.fitMap(mapID)
  local L, T, R, B = Geo.rect(mapID)
  if L then View.glide((L + R) / 2, (T + B) / 2, View.fitScale(L, T, R, B)) end
end

-- the map in focus at a world point: the deepest one under it you've zoomed in to (about to fit)
function View.focusAt(wx, wy)
  local chain = Geo.chain(wx, wy)
  local idx = 1
  for i = 2, #chain do
    local L, T, R, B = Geo.rect(chain[i])
    if L and V.s >= View.fitScale(L, T, R, B) * 0.97 then idx = i end
  end
  return chain[idx], idx, chain
end

function View.step(dt)
  local changed = false
  local a = V.anim
  if a then
    a.t = a.t + dt
    local p = math.min(1, a.t / a.dur)
    local e = 1 - (1 - p) ^ 3
    V.s = math.exp(math.log(a.s0) + (math.log(a.s1) - math.log(a.s0)) * e)
    V.cx = a.x0 + (a.x1 - a.x0) * e
    V.cy = a.y0 + (a.y1 - a.y0) * e
    if p >= 1 then V.anim = nil end
    changed = true
  end
  local w = V.wheel
  if w then
    local ls = math.log(V.s)
    ls = ls + (math.log(w.s) - ls) * (1 - math.exp(-dt * 16))
    V.s = math.exp(ls)
    if math.abs(math.log(V.s / w.s)) < 0.003 then
      V.s = w.s
      V.wheel = nil
    end
    -- the point that was under the cursor stays there
    V.cx = w.wx - (w.px - V.w / 2) / V.s
    V.cy = w.wy - (w.py - V.h / 2) / V.s
    changed = true
  end
  local d = V.drag
  if d then
    local px, py = View.cursor()
    if px then
      if V.wheel then
        -- zooming while dragging: carry on from here
        d.px, d.py, d.cx, d.cy = px, py, V.cx, V.cy
      else
        if not d.moved and (math.abs(px - d.px) > 4 or math.abs(py - d.py) > 4) then d.moved = true end
        if d.moved then
          V.cx = d.cx - (px - d.px) / V.s
          V.cy = d.cy - (py - d.py) / V.s
          local hist = d.hist
          hist[#hist + 1] = { GetTime(), V.cx, V.cy }
          if #hist > 10 then table.remove(hist, 1) end
          changed = true
        end
      end
    end
  end
  local vel = V.vel
  if vel then
    V.cx, V.cy = V.cx + vel[1] * dt, V.cy + vel[2] * dt
    local decay = math.exp(-dt * 4.5)
    vel[1], vel[2] = vel[1] * decay, vel[2] * decay
    if math.sqrt(vel[1] * vel[1] + vel[2] * vel[2]) * V.s < 12 then V.vel = nil end
    changed = true
  end
  if changed then View.apply() end
end

-- the drag let go: a throw, when it was moving
function View.release(d)
  local hist = d.hist
  local n = #hist
  if n < 2 then return end
  local last = hist[n]
  if GetTime() - last[1] > 0.06 then return end
  local i = 1
  while i < n - 1 and last[1] - hist[i][1] > 0.1 do i = i + 1 end
  local first = hist[i]
  local dt = last[1] - first[1]
  if dt < 0.01 then return end
  local vx, vy = (last[2] - first[2]) / dt, (last[3] - first[3]) / dt
  if math.sqrt(vx * vx + vy * vy) * V.s > 150 then V.vel = { vx, vy } end
end

---------------------------------------------------------------------------------------------------
-- the art: the world's map under everything, the continents' maps over it (their edges faded), then
-- each zone's pieces and the cities' maps. A zone's or city's files are set when it comes into view
-- (a few a frame, nearest first) and let go a while after it leaves
---------------------------------------------------------------------------------------------------
Art.areas, Art.queue, Art.conts = {}, {}, {}
Art.contAlpha, Art.detail = 0, 0

local function pow2(n)
  local p = 16
  while p < n do p = p * 2 end
  return p
end

local function layerOf(mapID)
  local layers = call(C_Map.GetMapArtLayers, mapID)
  local l = layers and layers[1]
  if type(l) ~= "table" then return end
  local aw, ah = plain(l.layerWidth), plain(l.layerHeight)
  local tw, th = plain(l.tileWidth) or 256, plain(l.tileHeight) or 256
  if aw and ah and aw > 0 and ah > 0 and tw > 0 and th > 0 then return aw, ah, tw, th end
end

-- a map's own art in tiles: { file, x, y, w, h, u, v } (world units from the map's top left; the
-- part of the file used)
local function baseSpecs(mapID)
  local aw, ah, tw, th = layerOf(mapID)
  local files = call(C_Map.GetMapArtLayerTextures, mapID, 1)
  local L, T, R, B = Geo.rect(mapID)
  if not aw or type(files) ~= "table" or not L then return end
  local sx, sy = (R - L) / aw, (B - T) / ah
  local cols, rows = math.ceil(aw / tw), math.ceil(ah / th)
  local out = {}
  for j = 1, rows do
    local ph = (j < rows) and th or (ah - (rows - 1) * th)
    for k = 1, cols do
      local pw = (k < cols) and tw or (aw - (cols - 1) * tw)
      local f = plain(files[(j - 1) * cols + k])
      if f and f ~= 0 and pw > 0 and ph > 0 then
        out[#out + 1] = { f, (k - 1) * tw * sx, (j - 1) * th * sy, pw * sx, ph * sy, pw / tw, ph / th }
      end
    end
  end
  return out
end

-- a zone's explored-area pieces, in tiles as baseSpecs: every piece its art has (Data.lua), and any
-- the game reports explored that the list doesn't have. Those you haven't explored are drawn as they
-- are, dimmed or left out (`mode`: "show", "dim", "hide"); explored ones over them. Also whether
-- you've explored any of it
local function pieceSpecs(mapID, mode)
  local aw, ah, tw, th = layerOf(mapID)
  local L, T, R, B = Geo.rect(mapID)
  if not aw or not L then return end
  local sx, sy = (R - L) / aw, (B - T) / ah
  local pieces = {}
  local art = plain(call(C_Map.GetMapArtID, mapID))
  local list = art and ns.REVEAL and ns.REVEAL[art]
  if list then
    for key, files in pairs(list) do
      local w, h, x, y = key:match("^(%d+):(%d+):(%d+):(%d+)$")
      if w then
        local ids = {}
        for id in files:gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
        pieces[key] = { tonumber(w), tonumber(h), tonumber(x), tonumber(y), ids }
      end
    end
  end
  local explored = C_MapExplorationInfo and call(C_MapExplorationInfo.GetExploredMapTextures, mapID)
  if type(explored) == "table" then
    for _, e in ipairs(explored) do
      if type(e) == "table" and not plain(e.isShownByMouseOver) then
        local w, h, x, y = plain(e.textureWidth), plain(e.textureHeight), plain(e.offsetX), plain(e.offsetY)
        local ids = plain(e.fileDataIDs)
        if w and h and x and y and type(ids) == "table" then
          local key = w .. ":" .. h .. ":" .. x .. ":" .. y
          local p = pieces[key]
          if not p then
            p = { w, h, x, y, ids }
            pieces[key] = p
          end
          if plain(e.isDrawOnTopLayer) then p.top = true end
          p.explored = true
        end
      end
    end
  end
  local out, any = {}, false
  for _, p in pairs(pieces) do
    if p.explored then any = true end
  end
  for _, p in pairs(pieces) do
    local w, h, x, y, ids = p[1], p[2], p[3], p[4], p[5]
    local hidden = mode == "hide" and not p.explored
    local sub = (p.explored and 2 or 0) + (p.top and 1 or 0)
    local cols, rows = math.ceil(w / tw), math.ceil(h / th)
    for j = 1, rows do
      local ph = (j < rows) and th or (h - (rows - 1) * th)
      local fh = (j < rows) and th or pow2(ph)
      for k = 1, cols do
        local pw = (k < cols) and tw or (w - (cols - 1) * tw)
        local fw = (k < cols) and tw or pow2(pw)
        local f = plain(ids[(j - 1) * cols + k])
        if f and f ~= 0 and pw > 0 and ph > 0 and not hidden then
          local spec = { f, (x + (k - 1) * tw) * sx, (y + (j - 1) * th) * sy, pw * sx, ph * sy, pw / fw, ph / fh }
          spec.sub = sub
          spec.dim = mode == "dim" and not p.explored
          out[#out + 1] = spec
        end
      end
    end
  end
  return out, any
end
Art.pieceSpecs, Art.baseSpecs = pieceSpecs, baseSpecs
local DIM = { 0.45, 0.45, 0.5 }   -- (what you haven't explored, dimmed)

local function fadeFrame(f, a)
  if f.gmAlpha == a then return end
  f.gmAlpha = a
  f:SetAlpha(a)
  f:SetShown(a > 0.003)
end

local function tile(parent, layer, s, mask)
  local t = parent:CreateTexture(nil, layer)
  t:SetTexture(s[1], nil, nil, "TRILINEAR")
  t:SetTexCoord(0, s[6], 0, s[7])
  t:SetPoint("TOPLEFT", parent, "TOPLEFT", s[2], -s[3])
  t:SetSize(s[4], s[5])
  if mask then t:AddMaskTexture(mask) end
  return t
end

function Art.build()
  if Art.built then return end
  Art.built = true
  Geo.enumerate()
  local canvas = UI.canvas
  local lvl = canvas:GetFrameLevel()
  local function layer(n)
    local f = CreateFrame("Frame", nil, canvas)
    f:SetAllPoints(canvas)
    f:SetFrameLevel(lvl + n)
    return f
  end
  -- (a zone with no pieces draws its whole map: under the others, so it never covers their land)
  Art.worldLayer, Art.contLayer, Art.baseLayer, Art.zoneLayer = layer(1), layer(2), layer(3), layer(4)
  Art.cityLayer, Art.hlLayer = layer(5), layer(7)
  for _, s in ipairs(baseSpecs(WORLD) or {}) do tile(Art.worldLayer, "BACKGROUND", s) end
  for _, c in ipairs(Geo.continents) do
    local L, T, R, B = Geo.rect(c)
    local f = CreateFrame("Frame", nil, Art.contLayer)
    f:SetPoint("TOPLEFT", canvas, "TOPLEFT", L, -T)
    f:SetSize(R - L, B - T)
    local mask = f:CreateMaskTexture()
    mask:SetTexture(MEDIA .. "FeatherWide", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(f)
    for _, s in ipairs(baseSpecs(c) or {}) do tile(f, "BACKGROUND", s, mask) end
    f.gmAlpha = 1
    Art.conts[#Art.conts + 1] = f
  end
  for id, z in pairs(Geo.zones) do
    local L, T, R, B = Geo.rect(id)
    Art.areas[#Art.areas + 1] = { id = id, city = z.city, L = L, T = T, R = R, B = B, tex = {}, state = 0,
      fade = 0, alpha = 0, lastWant = 0, nextTex = 1 }
  end
  local hl = Art.hlLayer:CreateTexture(nil, "OVERLAY")
  hl:SetBlendMode("ADD")
  hl:Hide()
  Art.hl = hl
end

-- what an area draws: a city its own map; a zone its pieces, over its own map through its territory
-- (Media\Territory, where there's one: its border land, coasts); a zone with no pieces its own map
local function areaSpecs(a)
  local mode = DB and DB.unexplored or "dim"
  if a.city then return baseSpecs(a.id) or {}, false end
  local specs, any = pieceSpecs(a.id, mode)
  if not specs or #specs == 0 then return baseSpecs(a.id) or {}, true end
  if ns.TERRITORY and ns.TERRITORY[a.id] then
    for _, b in ipairs(baseSpecs(a.id) or {}) do
      b.base = true
      b.dim = mode == "dim" and not any
      specs[#specs + 1] = b
    end
  end
  return specs, false
end

local function areaFrame(parent, a, maskFile)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(a.R - a.L, a.B - a.T)
  f:Hide()
  local mask = f:CreateMaskTexture()
  mask:SetTexture(maskFile, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(f)
  return f, mask
end

-- an area's frames, made the first time it's wanted; what they draw, again after the map changes
-- (exploring, the unexplored setting)
function Art.prepare(a)
  if not a.specs then
    local whole
    a.specs, whole = areaSpecs(a)
    a.whole = whole
  end
  if a.frame then return end
  local parent = a.city and Art.cityLayer or a.whole and Art.baseLayer or Art.zoneLayer
  a.frame, a.mask = areaFrame(parent, a, MEDIA .. (a.city and "FeatherRound" or "FeatherZone"))
  if not a.city and ns.TERRITORY and ns.TERRITORY[a.id] then
    a.bframe, a.bmask = areaFrame(Art.baseLayer, a, MEDIA .. "Territory\\" .. a.id)
  end
  a.frames = { a.frame, a.bframe }
end

-- states: 0 no files, 1 setting its files, 2 waiting for them to load, 3 drawn
function Art.want(a, now)
  a.lastWant = now
  if a.state ~= 0 then return end
  Art.prepare(a)
  for _, f in ipairs(a.frames) do
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UI.canvas, "TOPLEFT", a.L, -a.T)
    f.gmAlpha = nil
    f:SetAlpha(0)
    f:Show()   -- (shown while its files load, at alpha 0: as Blizzard's map does)
  end
  a.state, a.nextTex, a.fade, a.loose = 1, 1, 0, false
  Art.queue[#Art.queue + 1] = a
  Art.sortQueue = true
end

-- what areas draw made again (exploring, the setting): each drawn one sets its files anew
function Art.redo(onlyID)
  for _, a in ipairs(Art.areas) do
    if not onlyID or a.id == onlyID then
      a.specs = nil
      if a.state ~= 0 then Art.release(a) end
    end
  end
  Art.later = true
end

function Art.release(a)
  for _, t in ipairs(a.tex) do
    t:Hide()
    t:SetTexture(nil)
    t:ClearAllPoints()
  end
  for _, f in ipairs(a.frames) do
    f:Hide()
    f:ClearAllPoints()
  end
  a.state, a.fade, a.nextTex, a.loose = 0, 0, 1, false
  for i = #Art.queue, 1, -1 do
    if Art.queue[i] == a then table.remove(Art.queue, i) end
  end
end

function Art.update(now)
  if not Art.built then return end
  local z = View.zoom()
  Art.contAlpha = smooth(z, CONT_FADE[1], CONT_FADE[2])
  Art.detail = smooth(z, DETAIL_FADE[1], DETAIL_FADE[2])
  local early = z >= DETAIL_FADE[1] * DETAIL_EARLY
  local l, t, r, b = View.worldRect(0.15)
  for _, a in ipairs(Art.areas) do
    local seen = a.R > l and a.L < r and a.B > t and a.T < b
    local want
    if a.city then
      local share = (a.R - a.L) * V.s / V.w
      a.alpha = smooth(share, CITY_FADE[1], CITY_FADE[2])
      want = seen and share >= CITY_FADE[1] * 0.7
    else
      a.alpha = Art.detail
      want = seen and early
    end
    if want then
      Art.want(a, now)
    elseif a.state ~= 0 and now - a.lastWant > RELEASE_AFTER then
      Art.release(a)
    end
  end
  Art.sortQueue = true
  Art.applyAlpha()
end

-- a drawn area faded out (zoomed out past it) also lets go of its place on the canvas: the game lays
-- out again everything hanging from a frame that moves, hidden or not, on every frame of a zoom
function Art.applyAlpha()
  for _, f in ipairs(Art.conts) do fadeFrame(f, Art.contAlpha) end
  for _, a in ipairs(Art.areas) do
    if a.state == 3 then
      local al = a.alpha * a.fade
      local on = al > 0.003
      for _, f in ipairs(a.frames) do
        if on and a.loose then f:SetPoint("TOPLEFT", UI.canvas, "TOPLEFT", a.L, -a.T) end
        fadeFrame(f, al)
        if not on and not a.loose then f:ClearAllPoints() end
      end
      a.loose = not on
    end
  end
end

local function nearer(a, b)
  local ax, ay = (a.L + a.R) / 2 - V.cx, (a.T + a.B) / 2 - V.cy
  local bx, by = (b.L + b.R) / 2 - V.cx, (b.T + b.B) / 2 - V.cy
  return ax * ax + ay * ay < bx * bx + by * by
end

-- each frame: some files set (nearest areas first), loaded areas faded in
function Art.pump(now)
  local q = Art.queue
  if #q > 0 then
    if Art.sortQueue then
      table.sort(q, nearer)
      Art.sortQueue = false
    end
    local budget = LOAD_PER_FRAME
    local i = 1
    while i <= #q and budget > 0 do
      local a = q[i]
      local specs = a.specs
      while a.nextTex <= #specs and budget > 0 do
        local s = specs[a.nextTex]
        local parent = s.base and a.bframe or a.frame
        local t = a.tex[a.nextTex]
        if t and t.gmParent ~= parent then
          t:Hide()
          t = nil
        end
        if not t then
          t = parent:CreateTexture(nil, "ARTWORK", nil, s.sub or 0)
          t:AddMaskTexture(s.base and a.bmask or a.mask)
          t.gmParent = parent
          a.tex[a.nextTex] = t
        end
        t:SetDrawLayer("ARTWORK", s.sub or 0)
        t:SetTexture(s[1], nil, nil, "TRILINEAR")
        t:SetTexCoord(0, s[6], 0, s[7])
        if s.dim then t:SetVertexColor(DIM[1], DIM[2], DIM[3]) else t:SetVertexColor(1, 1, 1) end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", parent, "TOPLEFT", s[2], -s[3])
        t:SetSize(s[4], s[5])
        t:Show()
        a.nextTex = a.nextTex + 1
        budget = budget - 1
      end
      if a.nextTex > #specs then
        a.state, a.since = 2, now
        table.remove(q, i)
      else
        i = i + 1
      end
    end
  end
  local dirty = false
  for _, a in ipairs(Art.areas) do
    if a.state == 2 then
      local done = now - a.since > 1.5
      if not done then
        done = true
        for k = 1, #a.specs do
          local t = a.tex[k]
          if t and t.IsObjectLoaded and not t:IsObjectLoaded() then
            done = false
            break
          end
        end
      end
      if done then
        a.state, a.shownAt = 3, now
        a.frame.gmAlpha = nil
        if a.bframe then a.bframe.gmAlpha = nil end
        -- (textures of what it drew before, now more than it draws)
        for k = #a.specs + 1, #a.tex do
          a.tex[k]:Hide()
          a.tex[k]:SetTexture(nil)
        end
        dirty = true
      end
    end
    if a.state == 3 and a.fade < 1 then
      a.fade = math.min(1, (now - a.shownAt) / 0.3)
      dirty = true
    end
  end
  if dirty then Art.applyAlpha() end
end

-- the zone under the cursor lit on its continent's map (as Blizzard's does), fading out as the
-- zones' own detail comes in
function Art.highlight(cont, x, y, alpha)
  local hl = Art.hl
  if not hl then return end
  if not cont or alpha <= 0.01 then
    hl:Hide()
    Art.hlKey = nil
    return
  end
  local fid, atlas, tpx, tpy, tx, ty, scx, scy = call(C_Map.GetMapHighlightInfoAtPosition, cont, x, y)
  fid, atlas = plain(fid), plain(atlas)
  tpx, tpy, tx, ty, scx, scy = plain(tpx), plain(tpy), plain(tx), plain(ty), plain(scx), plain(scy)
  local hasArt = (type(fid) == "number" and fid > 0) or (atlas and atlas ~= "" and atlas ~= 0)
  if not hasArt or type(tx) ~= "number" or type(ty) ~= "number" or tx <= 0 or ty <= 0 or not scx or not scy then
    hl:Hide()
    Art.hlKey = nil
    return
  end
  local key = tostring(fid) .. tostring(atlas) .. scx .. ":" .. scy
  if key ~= Art.hlKey then
    Art.hlKey = key
    local L, T, R, B = Geo.rect(cont)
    if type(fid) == "number" and fid > 0 then
      hl:SetTexture(fid, nil, nil, "TRILINEAR")
      hl:SetTexCoord(0, tpx or 1, 0, tpy or 1)
    else
      hl:SetAtlas(atlas)
    end
    hl:ClearAllPoints()
    hl:SetPoint("TOPLEFT", UI.canvas, "TOPLEFT", L + scx * (R - L), -(T + scy * (B - T)))
    hl:SetSize(tx * (R - L), ty * (B - T))
  end
  hl:SetAlpha(alpha)
  hl:Show()
end

---------------------------------------------------------------------------------------------------
-- icons on the map, for the other files (quests, dungeons, flight masters ...): sets of items at world
-- points, each set its own layer over the map. Only the items in view get a texture (from the set's
-- own pool); a set finds its items in view through a grid. An item: { wx, wy, tex | atlas, size,
-- r, g, b, a, coords, desat, blend, layer (its draw sublevel in the set: -8 to 7, 2 if none; its under's one
-- lower), prio (the higher answers the mouse first), under = { the same, drawn under it } }. A set: level (1-30: draw order,
-- and which answers the mouse first), minZoom / maxZoom, on, tip(set, items, tooltip), click(set,
-- item, button) (true: handled), hit (px), leave(set)
---------------------------------------------------------------------------------------------------
Marks.sets, Marks.ordered = {}, {}
local CELL = 16                       -- (world units a side, the grid's)

function Marks.new(key, set)
  set = set or {}
  set.key = key
  set.items = set.items or {}
  set.level = set.level or 10
  set.minZoom = set.minZoom or 0
  set.pool, set.active = {}, {}
  if set.on == nil then set.on = true end
  Marks.sets[key] = set
  Marks.ordered[#Marks.ordered + 1] = set
  table.sort(Marks.ordered, function(a, b) return a.level > b.level end)
  if UI.over then Marks.attach(set) end
  return set
end

function Marks.attach(set)
  if set.frame then return end
  local f = CreateFrame("Frame", nil, UI.over)
  f:SetAllPoints(UI.over)
  f:SetFrameLevel(UI.over:GetFrameLevel() + set.level)
  set.frame = f
end

-- an atlas the client has (Forever lacks some of retail's): else the item's file
local atlasOK = {}
function Marks.hasAtlas(name)
  local ok = atlasOK[name]
  if ok == nil then
    ok = not (C_Texture and C_Texture.GetAtlasInfo) or call(C_Texture.GetAtlasInfo, name) ~= nil
    atlasOK[name] = ok
  end
  return ok
end

local function look(t, it)
  if it.atlas and (not it.tex or Marks.hasAtlas(it.atlas)) then
    t:SetAtlas(it.atlas)
  else
    t:SetTexture(it.tex)
    local c = it.coords
    if c then t:SetTexCoord(c[1], c[2], c[3], c[4]) else t:SetTexCoord(0, 1, 0, 1) end
  end
  local sz = it.size or 16
  t:SetSize(it.w or sz, it.h or sz)
  t:SetVertexColor(it.r or 1, it.g or 1, it.b or 1, it.a or 1)
  if t.SetDesaturated then t:SetDesaturated(it.desat and true or false) end
  if t.SetBlendMode then t:SetBlendMode(it.blend or "BLEND") end   -- ("ADD": a glow, as Blizzard's)
end

local function release(set, it)
  local t = it.gmT
  if not t then return end
  t[1]:Hide()
  if t[2] then t[2]:Hide() end
  if t[3] then t[3]:Hide() end
  it.gmT = nil
  set.pool[#set.pool + 1] = t
end

-- a set's items changed (a new list, or the same changed): drawn again
function Marks.setItems(set, items)
  for _, it in ipairs(set.active) do release(set, it) end
  set.active = {}
  if items then set.items = items end
  set.grid = nil
  Marks.layoutSet(set)
end

function Marks.show(set, on)
  set.on = on and true or false
  Marks.layoutSet(set)
end

local function grid(set)
  local g = {}
  for _, it in ipairs(set.items) do
    if it.wx and it.wy then
      local k = math.floor(it.wx / CELL) * 4096 + math.floor(it.wy / CELL)
      local list = g[k]
      if not list then
        list = {}
        g[k] = list
      end
      list[#list + 1] = it
    end
  end
  set.grid = g
end

local pass = 0
function Marks.layoutSet(set)
  if not set.frame then return end
  pass = pass + 1
  local now = {}
  local z = View.zoom()
  if set.on and not Map.away and z >= set.minZoom and (not set.maxZoom or z <= set.maxZoom) and UI.frame and UI.frame:IsShown() then
    local m = 40 / V.s
    local l, t, r, b = View.worldRect(0)
    l, t, r, b = l - m, t - m, r + m, b + m
    local cx0, cx1, cy0, cy1 = math.floor(l / CELL), math.floor(r / CELL), math.floor(t / CELL), math.floor(b / CELL)
    -- (a set with fewer items than the cells in view: its items, not the grid)
    local direct = #set.items < (cx1 - cx0 + 1) * (cy1 - cy0 + 1)
    if not direct and not set.grid then grid(set) end
    local g = set.grid
    if direct then cx0, cx1, cy0, cy1 = 0, 0, 0, 0 end
    for cx = cx0, cx1 do
      for cy = cy0, cy1 do
        local list = direct and set.items or g[cx * 4096 + cy]
        if list then
          for _, it in ipairs(list) do
            if not it.hidden and it.wx and it.wx >= l and it.wx <= r and it.wy >= t and it.wy <= b then
              local tx = it.gmT
              if not tx then
                tx = table.remove(set.pool) or { set.frame:CreateTexture(nil, "OVERLAY", nil, 2) }
                look(tx[1], it)
                local layer = it.layer or 2
                tx[1]:SetDrawLayer("OVERLAY", layer)
                if it.under then
                  tx[2] = tx[2] or set.frame:CreateTexture(nil, "OVERLAY", nil, 1)
                  look(tx[2], it.under)
                  tx[2]:SetDrawLayer("OVERLAY", it.under.layer or math.max(-8, layer - 1))
                  tx[2]:Show()
                elseif tx[2] then
                  tx[2]:Hide()
                end
                -- (a few words under it: a dungeon's levels, how many are in a zone)
                if it.label then
                  tx[3] = tx[3] or set.frame:CreateFontString(nil, "OVERLAY", Marks.FONT)
                  tx[3]:SetText(it.label)
                  tx[3]:SetTextColor(it.lr or 1, it.lg or 1, it.lb or 1)
                  tx[3]:Show()
                elseif tx[3] then
                  tx[3]:Hide()
                end
                tx[1]:Show()
                it.gmT = tx
              end
              local px, py = View.toView(it.wx, it.wy)
              it.px, it.py = px + (it.dx or 0), py + (it.dy or 0)
              Over.place(tx[1], it.px, it.py)
              if it.under then Over.place(tx[2], it.px + (it.under.dx or 0), it.py + (it.under.dy or 0)) end
              if it.label then
                local fs = tx[3]
                fs:ClearAllPoints()
                fs:SetPoint(it.labelAt or "TOP", UI.over, "TOPLEFT", it.px + (it.lx or 0), -(it.py + (it.ly or (it.h or it.size or 16) * 0.5 - 1)))
              end
              it.gmPass = pass
              now[#now + 1] = it
            end
          end
        end
      end
    end
  end
  for _, it in ipairs(set.active) do
    if it.gmPass ~= pass then release(set, it) end
  end
  set.active = now
end

function Marks.layout()
  for _, set in ipairs(Marks.ordered) do Marks.layoutSet(set) end
end

-- the items under a view point: of the topmost set that has any there (a set with hit 0 is only to
-- look at: a ring round something); in a set, the one drawn on top first (its prio), else the nearest
function Marks.at(px, py)
  for _, set in ipairs(Marks.ordered) do
    local found
    for _, it in ipairs(set.hit ~= 0 and set.active or {}) do
      local r = it.hit or set.hit or (it.size or 16) * 0.5
      local dx, dy = it.px - px, it.py - py
      if dx * dx + dy * dy <= r * r then
        found = found or {}
        found[#found + 1] = it
      end
    end
    if found then
      if #found > 1 then
        table.sort(found, function(a, b)
          local pa, pb = a.prio or 0, b.prio or 0
          if pa ~= pb then return pa > pb end
          return (a.px - px) ^ 2 + (a.py - py) ^ 2 < (b.px - px) ^ 2 + (b.py - py) ^ 2
        end)
      end
      return set, found
    end
  end
end

---------------------------------------------------------------------------------------------------
-- markers over the map (not scaled with it): you, your group, pins, the game's waypoint, a guard's
-- directions, and an arrow at the edge toward you, a group member or the directions out of view
---------------------------------------------------------------------------------------------------
Over.dots, Over.edges, Over.pinTex = {}, {}, {}

local function inside(px, py, m)
  return px >= -m and py >= -m and px <= V.w + m and py <= V.h + m
end

function Over.place(t, px, py)
  t:ClearAllPoints()
  t:SetPoint("CENTER", UI.over, "TOPLEFT", px, -py)
end

function Over.build()
  local o = UI.over
  local lvl = o:GetFrameLevel()
  local function layer(n)
    local f = CreateFrame("Frame", nil, o)
    f:SetAllPoints(o)
    f:SetFrameLevel(lvl + n)
    return f
  end
  Over.dotLayer, Over.pinLayer, Over.meLayer = layer(40), layer(42), layer(44)
  local me = Over.meLayer:CreateTexture(nil, "OVERLAY", nil, 2)
  me:SetTexture(MEDIA .. "Player")
  me:SetSize(30, 30)
  me:Hide()
  Over.me = me
  local ping = Over.meLayer:CreateTexture(nil, "OVERLAY", nil, 1)
  ping:SetTexture("Interface\\minimap\\UI-Minimap-Ping-Expand")
  ping:Hide()
  Over.ping = ping
  local wp = Over.pinLayer:CreateTexture(nil, "OVERLAY", nil, 3)
  wp:SetSize(PIN_SIZE + 2, PIN_SIZE + 2)
  wp:Hide()
  Over.wp = wp
  local gp = Over.pinLayer:CreateTexture(nil, "OVERLAY", nil, 4)
  gp:SetSize(GOSSIP_SIZE, GOSSIP_SIZE)
  gp:Hide()
  Over.gp = gp
end

function Over.edge(key, px, py, r, g, b)
  local e = Over.edges[key]
  if not px then
    if e then
      e:Hide()
      e.on = nil
    end
    return
  end
  if not e then
    e = Over.meLayer:CreateTexture(nil, "OVERLAY", nil, 4)
    e:SetTexture(MEDIA .. "Edge")
    e:SetSize(20, 20)
    Over.edges[key] = e
  end
  local cx, cy = V.w / 2, V.h / 2
  local dx, dy = px - cx, py - cy
  local k = math.min((cx - 16) / math.max(math.abs(dx), 0.001), (cy - 16) / math.max(math.abs(dy), 0.001))
  local ex, ey = cx + dx * k, cy + dy * k
  e:SetVertexColor(r, g, b)
  e:SetRotation(math.atan2(-dx, -dy))
  Over.place(e, ex, ey)
  e:Show()
  e.on, e.ex, e.ey = true, ex, ey
end

function Over.player()
  local wx, wy = Geo.unit("player")
  Over.meWorld = wx and { wx, wy } or nil
  if not wx then
    Over.me:Hide()
    Over.edge("player")
    return
  end
  local px, py = View.toView(wx, wy)
  if inside(px, py, -6) then
    Over.place(Over.me, px, py)
    local f = plain(call(GetPlayerFacing))
    if type(f) == "number" then Over.me:SetRotation(f) end
    Over.me:Show()
    Over.edge("player")
  else
    Over.me:Hide()
    Over.edge("player", px, py, 1, 0.82, 0.15)
  end
end

-- a ping on you, or on a world point (a place found)
function Over.startPing(wx, wy)
  Over.pingAt = GetTime()
  Over.pingPoint = wx and { wx, wy } or nil
end

---------------------------------------------------------------------------------------------------
-- your corpse, while you're dead (a ghost running back to it): where the game has it, with Blizzard's
-- own mark for it, at every zoom; out of the view, an arrow at its edge to it. Pointed at: how far
---------------------------------------------------------------------------------------------------
local Corpse = {}
ns.Corpse = Corpse

-- where it is on the map of the world: asked on the map you're on, then on the maps round it (in
-- another zone: the continent's)
function Corpse.find()
  if not (C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then return end
  local m = plain(call(C_Map.GetBestMapForUnit, "player"))
  for _ = 1, 4 do
    if type(m) ~= "number" or m <= 0 then return end
    local x, y = vecXY(call(C_DeathInfo.GetCorpseMapPosition, m))
    if x and y and Geo.rect(m) then
      local wx, wy = Geo.toWorld(m, x, y)
      if wx then return wx, wy end
    end
    local info = Geo.info(m)
    m = info and plain(info.parentMapID)
  end
end

-- yards from you to it (the two on one continent)
function Corpse.yards()
  local c = Corpse.at
  local px, py = Geo.unit("player")
  if not (c and px) then return end
  local cont
  local chain, mine = Geo.chain(c[1], c[2]), Geo.chain(px, py)
  for k, m in pairs(Geo.CONT_MAP) do
    if chain[2] == m and mine[2] == m then cont = k end
  end
  if not cont then return end
  local ax, ay = Geo.toYards(cont, c[1], c[2])
  local bx, by = Geo.toYards(cont, px, py)
  if ax and bx then return math.floor(math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) + 0.5) end
end

local function corpseTip(set, items, tip)
  tip:AddLine(type(CORPSE_RED) == "string" and CORPSE_RED or "|cffff2020Your corpse|r")
  local yd = Corpse.yards()
  if yd then tip:AddLine(yd .. " yd", 1, 1, 1) end
end

Corpse.set = Marks.new("corpse", { level = 29, minZoom = 0, hit = 12, tip = corpseTip })

function Corpse.update()
  local wx, wy = Corpse.find()
  local was = Corpse.at
  Corpse.at = wx and { wx, wy } or nil
  if wx and was and math.abs(was[1] - wx) < 0.01 and math.abs(was[2] - wy) < 0.01 then return end
  if not wx and not was then return end
  Marks.setItems(Corpse.set, wx and { { wx = wx, wy = wy, tex = "Interface\\Minimap\\POIIcons", size = 24,
    coords = { 0.56640625, 0.6328125, 0.001953125, 0.03515625 } } } or {})
end

-- the arrow at the view's edge, while it's out of the view
function Corpse.edge()
  local c = Corpse.at
  if not c then
    Over.edge("corpse")
    return
  end
  local px, py = View.toView(c[1], c[2])
  if inside(px, py, -6) then
    Over.edge("corpse")
  else
    Over.edge("corpse", px, py, 1, 0.35, 0.3)
  end
end

local nextCorpse = 0
table.insert(ns.hooks.tick, function(now)
  if Corpse.dirty or now >= nextCorpse then
    Corpse.dirty = false
    nextCorpse = now + 1
    Corpse.update()
  end
end)
table.insert(ns.hooks.show, function() Corpse.update() end)
do
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "ZONE_CHANGED_NEW_AREA" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  ev:SetScript("OnEvent", function() Corpse.dirty = true end)
end

function Over.tickPing(now)
  local t0, me = Over.pingAt, Over.pingPoint or Over.meWorld
  if not t0 or not me then
    Over.ping:Hide()
    return
  end
  local t = now - t0
  if t > 1.9 then
    Over.pingAt = nil
    Over.ping:Hide()
    return
  end
  local p = (t % 0.95) / 0.95
  local size = 14 + 86 * p
  local px, py = View.toView(me[1], me[2])
  Over.ping:SetSize(size, size)
  Over.place(Over.ping, px, py)
  Over.ping:SetAlpha((1 - p) * 0.9)
  Over.ping:Show()
end

local function classColor(unit)
  local _, class = UnitClass(unit)
  class = plain(class)
  local c = class and C_ClassColor and call(C_ClassColor.GetClassColor, class)
  if not c and class and RAID_CLASS_COLORS then c = RAID_CLASS_COLORS[class] end
  if c then return c.r, c.g, c.b end
  return 0.7, 0.7, 0.7
end

function Over.updateUnits()
  local units = {}
  if IsInRaid() then
    for i = 1, 40 do units[#units + 1] = "raid" .. i end
  elseif IsInGroup() then
    for i = 1, 4 do units[#units + 1] = "party" .. i end
  end
  local small = IsInRaid()
  local seen = {}
  for _, u in ipairs(units) do
    if plain(call(UnitExists, u)) and not plain(call(UnitIsUnit, u, "player")) then
      local wx, wy = Geo.unit(u)
      if wx then
        local d = Over.dots[u]
        if not d then
          local rim = Over.dotLayer:CreateTexture(nil, "OVERLAY", nil, 1)
          rim:SetTexture(MEDIA .. "DotRim")
          local dot = Over.dotLayer:CreateTexture(nil, "OVERLAY", nil, 2)
          dot:SetTexture(MEDIA .. "Dot")
          d = { rim = rim, dot = dot }
          Over.dots[u] = d
        end
        local size = small and 11 or 14
        d.rim:SetSize(size, size)
        d.dot:SetSize(size, size)
        d.r, d.g, d.b = classColor(u)
        d.dot:SetVertexColor(d.r, d.g, d.b)
        d.wx, d.wy, d.on, d.raid = wx, wy, true, small
        d.name = plain(call(UnitName, u))
        seen[u] = true
      end
    end
  end
  for u, d in pairs(Over.dots) do
    if not seen[u] then d.on = false end
  end
  Over.layoutUnits()
end

function Over.layoutUnits()
  for u, d in pairs(Over.dots) do
    local shown = false
    if d.on then
      local px, py = View.toView(d.wx, d.wy)
      d.px, d.py = px, py
      if inside(px, py, 0) then
        Over.place(d.rim, px, py)
        Over.place(d.dot, px, py)
        shown = true
        Over.edge(u)
      elseif d.raid then
        Over.edge(u)   -- (a raid's arrows round the edge would only clutter it)
      else
        Over.edge(u, px, py, d.r, d.g, d.b)
      end
    else
      Over.edge(u)
    end
    d.rim:SetShown(shown)
    d.dot:SetShown(shown)
    d.shown = shown
  end
end

-- the waypoint on a place already ringed gold (the quest navigated to, Quests.lua): no pin over the ring
function Over.ringed(wp)
  local f = Over.ringedBy
  return f ~= nil and f(wp.wx, wp.wy) == true
end

function Over.updateWaypoint()
  Over.wpPoint = nil
  local point = C_Map and C_Map.GetUserWaypoint and call(C_Map.GetUserWaypoint)
  if type(point) == "table" then
    local m = plain(point.uiMapID)
    local x, y = vecXY(point.position)
    local wx, wy
    if m and x and y then wx, wy = Geo.toWorld(m, x, y) end
    if wx then
      local tracked = C_SuperTrack and plain(call(C_SuperTrack.IsSuperTrackingUserWaypoint)) == true
      Over.wpPoint = { wx = wx, wy = wy, m = m, x = x, y = y, tracked = tracked }
    end
  end
  Over.layoutPins()
end

function Over.layoutPins()
  local wp = Over.wpPoint
  local wpOnPin = false
  for i, p in ipairs(DB.pins) do
    local t = Over.pinTex[i]
    if not t then
      t = Over.pinLayer:CreateTexture(nil, "OVERLAY", nil, 2)
      Over.pinTex[i] = t
    end
    local wx, wy = Pins.world(p)
    local shown = false
    if wx then
      local px, py = View.toView(wx, wy)
      if inside(px, py, PIN_SIZE) then
        local onIt = Pins.isWaypoint(p)
        if onIt then wpOnPin = true end
        local atlas = (onIt and wp.tracked) and "Waypoint-MapPin-Tracked" or "Waypoint-MapPin-Untracked"
        if t.gmAtlas ~= atlas then
          t:SetAtlas(atlas)
          t.gmAtlas = atlas
        end
        t:SetSize(PIN_SIZE, PIN_SIZE)
        Over.place(t, px, py)
        shown = true
      end
    end
    t:SetShown(shown)
  end
  for i = #DB.pins + 1, #Over.pinTex do Over.pinTex[i]:Hide() end
  local w = Over.wp
  if wp and not wpOnPin and not Over.ringed(wp) then
    local px, py = View.toView(wp.wx, wp.wy)
    if inside(px, py, PIN_SIZE) then
      local atlas = wp.tracked and "Waypoint-MapPin-Tracked" or "Waypoint-MapPin-Untracked"
      if w.gmAtlas ~= atlas then
        w:SetAtlas(atlas)
        w.gmAtlas = atlas
      end
      w:SetSize(PIN_SIZE + 2, PIN_SIZE + 2)
      Over.place(w, px, py)
      w:Show()
      return
    end
  end
  w:Hide()
end

function Over.layout()
  if not Over.me or not DB then return end
  Over.layoutUnits()
  Over.layoutPins()
  Over.layoutGossip()
  if Over.meWorld then Over.player() end
end

---------------------------------------------------------------------------------------------------
-- a guard's directions: asked in a town, the game's flag on the place shows here too (an arrow at the
-- edge when it's out of view), and goes when you get there, when the game takes it away or on a
-- click. Checked every second while there's one, the map open or not
---------------------------------------------------------------------------------------------------
-- the game's flag for the map you're on or one above it: map, x, y, name, icon, id; nothing when none
function Over.findGossip()
  local api = C_GossipInfo
  if not (api and api.GetPoiForUiMapID and api.GetPoiInfo) then return end
  local m = plain(call(C_Map.GetBestMapForUnit, "player"))
  for _ = 1, 3 do
    if not m then return end
    local id = plain(call(api.GetPoiForUiMapID, m))
    if id then
      local info = call(api.GetPoiInfo, m, id)
      if type(info) ~= "table" then return end
      local x, y = vecXY(info.position)
      if not (x and y) then return end
      return m, x, y, plain(info.name), plain(info.textureIndex), id
    end
    local info = Geo.info(m)
    m = info and plain(info.parentMapID)
  end
end

-- yards from you to a map's point; nothing when the map can't tell
function Over.yardsTo(m, x, y)
  local px, py = vecXY(call(C_Map.GetPlayerMapPosition, m, "player"))
  local w, h = call(C_Map.GetMapWorldSize, m)
  w, h = plain(w), plain(h)
  if not (px and py and type(w) == "number" and type(h) == "number" and w > 0 and h > 0) then return end
  return math.sqrt(((px - x) * w) ^ 2 + ((py - y) * h) ^ 2)
end

function Over.updateGossip()
  local m, x, y, name, icon, id = Over.findGossip()
  local g
  if m then
    local key = m .. ":" .. tostring(id) .. ":" .. math.floor(x * 2000 + 0.5) .. ":" .. math.floor(y * 2000 + 0.5)
    local yards = Over.yardsTo(m, x, y)
    if yards and yards <= GOSSIP_REACH then Over.gossipDone = key end
    if key ~= Over.gossipDone then
      local wx, wy = Geo.toWorld(m, x, y)
      if wx then g = { wx = wx, wy = wy, m = m, x = x, y = y, name = name, icon = icon, key = key } end
    end
  end
  local was = Over.gossip
  Over.gossip = g
  if g and not Over.gossipTicker and C_Timer and C_Timer.NewTicker then
    Over.gossipTicker = C_Timer.NewTicker(1, Over.updateGossip)
  elseif not g and Over.gossipTicker then
    Over.gossipTicker:Cancel()
    Over.gossipTicker = nil
  end
  if (was and was.key) ~= (g and g.key) and Over.gp then
    Over.layoutGossip()
    if UI.frame and UI.frame:IsShown() and g then sound("UI_MAP_WAYPOINT_CONTROL_CLICK") end
  end
end

-- a guard asked anew: the flag shows again, even on a place you'd been sent to before
function Over.gossipAsked()
  Over.gossipDone = nil
  Over.updateGossip()
end

-- the flag clicked away
function Over.dismissGossip()
  local g = Over.gossip
  if not g then return end
  Over.gossipDone = g.key
  Over.updateGossip()
end

function Over.layoutGossip()
  local t, g = Over.gp, Over.gossip
  if not t then return end
  if not g then
    t:Hide()
    Over.edge("gossip")
    return
  end
  if t.gmIcon ~= (g.icon or false) then
    t.gmIcon = g.icon or false
    local x1, x2, y1, y2
    if g.icon and C_Minimap and C_Minimap.GetPOITextureCoords then
      x1, x2, y1, y2 = call(C_Minimap.GetPOITextureCoords, g.icon)
    end
    if type(x1) == "number" and type(x2) == "number" and type(y1) == "number" and type(y2) == "number" then
      t:SetTexture("Interface\\Minimap\\POIIcons")
      t:SetTexCoord(x1, x2, y1, y2)
    else
      t:SetAtlas("Waypoint-MapPin-Untracked")
    end
  end
  t:SetSize(GOSSIP_SIZE, GOSSIP_SIZE)
  local px, py = View.toView(g.wx, g.wy)
  if inside(px, py, 0) then
    Over.place(t, px, py)
    t:Show()
    Over.edge("gossip")
  else
    t:Hide()
    Over.edge("gossip", px, py, 1, 0.35, 0.25)
  end
end

function Over.tick(now)
  Over.player()
  Corpse.edge()
  Over.tickPing(now)
  if Over.rosterDirty or now >= (Over.nextUnits or 0) then
    Over.rosterDirty = false
    Over.nextUnits = now + 0.1
    Over.updateUnits()
  end
  if Over.waypointDirty or now >= (Over.nextWaypoint or 0) then
    Over.waypointDirty = false
    Over.nextWaypoint = now + 1
    Over.updateWaypoint()
  end
end

---------------------------------------------------------------------------------------------------
-- pins: Ctrl+click puts one down, Ctrl+click on one takes it away. Kept for the account, each on the
-- map it was put on (DB.pins: { m = uiMapID, x, y })
---------------------------------------------------------------------------------------------------
Pins.cache = setmetatable({}, { __mode = "k" })

function Pins.world(p)
  local c = Pins.cache[p]
  if not c then
    local wx, wy = Geo.toWorld(p.m, p.x, p.y)
    c = { wx, wy }
    Pins.cache[p] = c
  end
  return c[1], c[2]
end

-- the pin under a view point, nearest first
function Pins.at(px, py)
  local best, bestD
  for i, p in ipairs(DB.pins) do
    local wx, wy = Pins.world(p)
    if wx then
      local x, y = View.toView(wx, wy)
      local d = (x - px) ^ 2 + (y - py) ^ 2
      if d <= PIN_HIT * PIN_HIT and (not bestD or d < bestD) then best, bestD = i, d end
    end
  end
  return best
end

function Pins.isWaypoint(p)
  local wp = Over.wpPoint
  if not wp then return false end
  local wx, wy = Pins.world(p)
  return wx and math.abs(wx - wp.wx) < 0.05 and math.abs(wy - wp.wy) < 0.05 or false
end

function Pins.toggleAt(px, py)
  local i = Pins.at(px, py)
  if i then
    local p = table.remove(DB.pins, i)
    if Pins.isWaypoint(p) then Pins.clearWaypoint() end
    sound("UI_MAP_WAYPOINT_REMOVE")
  else
    local wx, wy = View.toWorld(px, py)
    if wx < 0 or wy < 0 or wx > Geo.W or wy > Geo.H then return end
    local chain = Geo.chain(wx, wy)
    local m = chain[#chain]
    local x, y = Geo.fromWorld(m, wx, wy)
    DB.pins[#DB.pins + 1] = { m = m, x = math.floor(x * 10000 + 0.5) / 10000, y = math.floor(y * 10000 + 0.5) / 10000 }
    sound("UI_MAP_WAYPOINT_CONTROL_CLICK")
  end
  Over.layoutPins()
end

-- whether the game lets you set a waypoint (Forever may not)
function Pins.canNavigate()
  if not (C_Map and C_Map.SetUserWaypoint and C_SuperTrack and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
  local rule = Enum and Enum.GameRule and Enum.GameRule.WorldMapTrackingPinDisabled
  if rule and C_GameRules and C_GameRules.IsGameRuleActive and plain(call(C_GameRules.IsGameRuleActive, rule)) then return false end
  return true
end

function Pins.clearWaypoint()
  call(C_Map.ClearUserWaypoint)
  if C_SuperTrack then call(C_SuperTrack.SetSuperTrackedUserWaypoint, false) end
  Over.waypointDirty = true
end

-- a pin clicked: the game's waypoint (and its arrow) on it, or off it again
function Pins.navigate(i)
  local p = DB.pins[i]
  if not p or not Pins.canNavigate() then return end
  if Pins.isWaypoint(p) then
    Pins.clearWaypoint()
    sound("UI_MAP_WAYPOINT_SUPER_TRACK_OFF")
    return
  end
  if not Pins.setWaypoint(p.m, p.x, p.y) then say("can't set a waypoint here") end
end

-- the game's waypoint, and its arrow on the screen, at a map's point (a pin, a quest's place): on that
-- map, or the first one up that takes a waypoint. True when it's set
function Pins.setWaypoint(m, x, y)
  if not Pins.canNavigate() then return false end
  local wx, wy = Geo.toWorld(m, x, y)
  local target
  for _ = 1, 4 do
    if not m or not x then break end
    if plain(call(C_Map.CanSetUserWaypointOnMap, m)) then
      target = m
      break
    end
    local info = Geo.info(m)
    m = info and plain(info.parentMapID)
    x, y = nil, nil
    if m and wx then x, y = Geo.fromWorld(m, wx, wy) end
  end
  if not target then return false end
  local point = call(UiMapPoint.CreateFromCoordinates, target, x, y)
  if not point then return false end
  call(C_Map.SetUserWaypoint, point)
  call(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
  sound("UI_MAP_WAYPOINT_SUPER_TRACK_ON")
  Over.waypointDirty = true
  return true
end

---------------------------------------------------------------------------------------------------
-- under the cursor: the zone's name and levels at the top, its coordinates at the bottom, the zone
-- lit on the continent's map; a tooltip over a pin, a group member or the waypoint
---------------------------------------------------------------------------------------------------
local DIFF = {
  { 1, 0.1, 0.1 },   -- far above you
  { 1, 0.5, 0.25 },  -- above you
  { 1, 0.82, 0 },    -- your level
  { 0.25, 0.75, 0.25 }, -- below you
  { 0.55, 0.55, 0.55 }, -- far below you
}
local function levelColor(lo, hi)
  local me = plain(UnitLevel("player")) or 1
  local c
  if me < lo - 2 then c = DIFF[1]
  elseif me < lo then c = DIFF[2]
  elseif me <= hi then c = DIFF[3]
  elseif me <= hi + 6 then c = DIFF[4]
  else c = DIFF[5] end
  return c[1], c[2], c[3]
end
ns.levelColor = levelColor

local function fmt(x, y) return ("%.1f, %.1f"):format(x * 100, y * 100) end

function Hover.clear()
  if Hover.on then
    Hover.on = false
    UI.label:Hide()
    UI.cursorText:SetText("")
    Art.highlight(nil)
    Hover.tip(nil)
  end
  Hover.px = nil
end

-- the tooltip's owner for the files' icons whose own tooltip code wants a frame where the icon is
-- (HandyNotes' plugins): one, moved there
function Hover.proxy(px, py)
  local f = UI.proxy
  if not f then
    f = CreateFrame("Frame", nil, UI.over)
    f:SetSize(14, 14)
    UI.proxy = f
  end
  f:ClearAllPoints()
  f:SetPoint("CENTER", UI.over, "TOPLEFT", px, -py)
  f:Show()
  return f
end

local function ownTip()
  local o = GameTooltip:GetOwner()
  return o ~= nil and (o == UI.view or o == UI.proxy)
end

function Hover.tip(kind, data, items)
  local tip = GameTooltip
  if not kind then
    if Hover.tipKind then
      if Hover.tipKind == "mark" and data == nil and Hover.tipSet and Hover.tipSet.leave then
        pcall(Hover.tipSet.leave, Hover.tipSet, Hover.tipItems)
      end
      if ownTip() then tip:Hide() end
    end
    Hover.tipKind, Hover.tipKey, Hover.tipSet, Hover.tipItems = nil, nil, nil, nil
    return
  end
  local key
  if kind == "mark" then
    -- (a set whose items are made anew each time names them: the same name, the same tooltip)
    key = "mark" .. tostring(data) .. tostring(items.key or items[1]) .. #items
  else
    key = kind .. tostring(kind == "pin" and DB.pins[data] or data) .. tostring(Over.wpPoint)
  end
  if Hover.tipKey == key and Hover.tipKind and tip:IsShown() and ownTip() then return end
  if Hover.tipKind == "mark" and Hover.tipSet and Hover.tipSet.leave then pcall(Hover.tipSet.leave, Hover.tipSet, Hover.tipItems) end
  Hover.tipKind, Hover.tipKey, Hover.tipSet, Hover.tipItems = kind, key, nil, nil
  if kind == "mark" then
    -- (a set's own tooltip: it takes the tooltip itself when it says so)
    Hover.tipSet, Hover.tipItems = data, items
    if not data.ownTip then
      if not pcall(tip.SetOwner, tip, UI.view, "ANCHOR_CURSOR_RIGHT", 14, 6) then tip:SetOwner(UI.view, "ANCHOR_CURSOR") end
    end
    local ok, err = pcall(data.tip, data, items, tip)
    if not ok then geterrorhandler()(err) end
    if not data.ownTip then tip:Show() end
    return
  end
  if not pcall(tip.SetOwner, tip, UI.view, "ANCHOR_CURSOR_RIGHT", 14, 6) then tip:SetOwner(UI.view, "ANCHOR_CURSOR") end
  if kind == "pin" then
    local p = DB.pins[data]
    local wx, wy = Pins.world(p)
    local chain = wx and Geo.chain(wx, wy)
    local zone = chain and chain[#chain]
    tip:AddLine("Pin", 1, 0.82, 0)
    if zone and zone ~= WORLD then
      local x, y = Geo.fromWorld(zone, wx, wy)
      tip:AddLine((Geo.name(zone) or "") .. "  " .. fmt(x, y), 1, 1, 1)
    end
    if Pins.canNavigate() then
      tip:AddLine(Pins.isWaypoint(p) and "Click: clear the waypoint" or "Click: navigate here (arrow on screen)", 0.6, 0.8, 1)
    end
    tip:AddLine("Ctrl+click: remove the pin", 0.6, 0.8, 1)
  elseif kind == "units" then
    for _, d in ipairs(data) do tip:AddLine(d.name or "?", d.r, d.g, d.b) end
  elseif kind == "waypoint" then
    tip:AddLine("Waypoint", 1, 0.82, 0)
    tip:AddLine("Click: clear", 0.6, 0.8, 1)
  elseif kind == "gossip" then
    tip:AddLine(data.name or "Directions", 1, 0.82, 0)
    tip:AddLine("Where the guard sent you. Gone once you're there", 1, 1, 1)
    tip:AddLine("Click: take the flag away", 0.6, 0.8, 1)
  elseif kind == "me" then
    tip:AddLine("You are here", 1, 0.82, 0)
    tip:AddLine("Click: center the map on you", 0.6, 0.8, 1)
  end
  tip:Show()
end

-- what's under a view point, for a click or the tooltip: "pin", i / "waypoint" / "me" / "units", list
function Hover.markerAt(px, py)
  local i = Pins.at(px, py)
  if i then return "pin", i end
  local wp = Over.wpPoint
  if wp and Over.wp:IsShown() then
    local x, y = View.toView(wp.wx, wp.wy)
    if (x - px) ^ 2 + (y - py) ^ 2 <= PIN_HIT * PIN_HIT then return "waypoint" end
  end
  local g = Over.gossip
  if g and Over.gp:IsShown() then
    local x, y = View.toView(g.wx, g.wy)
    if (x - px) ^ 2 + (y - py) ^ 2 <= PIN_HIT * PIN_HIT then return "gossip", g end
  end
  local e = Over.edges.player
  if e and e.on and (e.ex - px) ^ 2 + (e.ey - py) ^ 2 <= 14 * 14 then return "me" end
  local list
  for _, d in pairs(Over.dots) do
    if d.shown and (d.px - px) ^ 2 + (d.py - py) ^ 2 <= 9 * 9 then
      list = list or {}
      list[#list + 1] = d
    end
  end
  if list then return "units", list end
  local set, items = Marks.at(px, py)
  if set then return "mark", set, items end
  -- (last, what's under the icons: the areas of the quests, Areas.lua)
  for _, fn in ipairs(Hover.under) do
    local ok, s, its = pcall(fn, px, py)
    if not ok then geterrorhandler()(s) end
    if ok and s and its then return "mark", s, its end
  end
end
Hover.under = {}   -- fn(px, py): set, items (as a mark's), or nothing

-- the files' frames over the map (the quest list, the search's results): the map under them isn't hovered
Hover.blockers = {}
local function blocked()
  for _, b in ipairs(Hover.blockers) do
    if b:IsShown() and b:IsMouseOver() then return true end
  end
  return false
end

function Hover.update(now)
  if Map.away or not UI.view:IsMouseOver() or blocked() then
    Hover.clear()
    return
  end
  local px, py = View.cursor()
  if not px then return end
  local same = Hover.px and math.abs(px - Hover.px) < 0.5 and math.abs(py - Hover.py) < 0.5 and Hover.ver == V.ver
  if (same and now < (Hover.next or 0) + 0.25) or now < (Hover.next or 0) then return end
  Hover.px, Hover.py, Hover.ver, Hover.next, Hover.on = px, py, V.ver, now + 0.03, true
  local kind, data, items = Hover.markerAt(px, py)
  if kind == "mark" and not data.tip then kind = nil end
  Hover.tip(kind, data, items)
  local wx, wy = View.toWorld(px, py)
  local chain = Geo.chain(wx, wy)
  local deep = chain[#chain]
  -- the name and levels
  local label = UI.label
  if #chain >= 3 then
    label.name:SetText(Geo.name(deep) or "")
    local lo, hi = Geo.levels(chain[3])
    if lo and not chain[4] then
      label.levels:SetText(lo == hi and ("(" .. lo .. ")") or ("(" .. lo .. "-" .. hi .. ")"))
      label.levels:SetTextColor(levelColor(lo, hi))
      label.levels:Show()
    else
      label.levels:Hide()
    end
    label:Show()
  elseif #chain == 2 and View.zoom() < DETAIL_FADE[1] then
    label.name:SetText(Geo.name(chain[2]) or "")
    label.levels:Hide()
    label:Show()
  else
    label:Hide()
  end
  -- the coordinates on the deepest map, and the place there when you've been to it
  if #chain >= 3 then
    local x, y = Geo.fromWorld(deep, wx, wy)
    local zx, zy = Geo.fromWorld(chain[3], wx, wy)
    local area = Geo.areaName(chain[3], zx, zy)
    UI.cursorText:SetText((area and (area .. "   ") or "") .. "|cffffd100" .. fmt(x, y) .. "|r")
  else
    UI.cursorText:SetText("")
  end
  -- the zone lit on the continent's map
  if chain[2] and chain[3] then
    local x, y = Geo.fromWorld(chain[2], wx, wy)
    Art.highlight(chain[2], x, y, 0.45 * (1 - Art.detail))
  else
    Art.highlight(nil)
  end
end

---------------------------------------------------------------------------------------------------
-- the window: Forever's own panel border, the map filling it; moved by its title bar, sized from
-- its bottom right corner, the button by the close button fills the screen with it
---------------------------------------------------------------------------------------------------
local function fontObject(name, fallback)
  if _G[name] then return name end
  return fallback
end
ns.font = fontObject
Marks.FONT = fontObject("GameFontHighlightSmallOutline", "GameFontHighlightSmall")

function Win.defaultSize()
  local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
  local w = math.floor(math.min(1180, sw * 0.7))
  local h = math.floor(math.min(sh * 0.86, (w - 2 * SIDE) * Geo.H / Geo.W + TOP + BOTTOM))
  return w, h
end

function Win.place()
  local f = UI.frame
  f:ClearAllPoints()
  if DB.max then
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 26, -26)
    f:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -26, 26)
  else
    local w = DB.win
    if type(w) == "table" and w.l and w.t and w.w and w.h then
      f:SetSize(math.max(MIN_W, w.w), math.max(MIN_H, w.h))
      f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", w.l, w.t)
    else
      local dw, dh = Win.defaultSize()
      f:SetSize(dw, dh)
      f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
  end
  if UI.grip then UI.grip:SetShown(not DB.max) end
  if UI.maxButton then Win.maxArt() end
end

function Win.save()
  local f = UI.frame
  f:SetUserPlaced(false)
  if DB.max then return end
  local l, t, w, h = f:GetLeft(), f:GetTop(), f:GetWidth(), f:GetHeight()
  if l and t and w and h then DB.win = { l = l, t = t, w = w, h = h } end
end

function Win.maxArt()
  local b = UI.maxButton
  local base = DB.max and "RedButton-Condense" or "RedButton-Expand"
  b:SetNormalAtlas(base)
  b:SetPushedAtlas(base .. "-Pressed")
  b:SetHighlightAtlas("RedButton-Highlight", "ADD")
end

local function helpTip(owner)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine("Gusso Map " .. VERSION, 1, 0.82, 0)
  GameTooltip:AddLine("Mouse wheel: zoom in / out", 1, 1, 1)
  GameTooltip:AddLine("Drag: move the map", 1, 1, 1)
  GameTooltip:AddLine("Click: zoom into the zone (city)", 1, 1, 1)
  GameTooltip:AddLine("Right-click: zoom out a level", 1, 1, 1)
  GameTooltip:AddLine("Ctrl+click: place / remove a pin", 1, 1, 1)
  GameTooltip:AddLine("Click a dungeon: its map and bosses", 1, 1, 1)
  GameTooltip:AddLine("Click a flight master, then another: route and time", 1, 1, 1)
  GameTooltip:AddLine("Click a boat / zeppelin: jump to the other end", 1, 1, 1)
  GameTooltip:AddLine("M opens this map, L Blizzard's map with your quest log. Settings: the gear button or /gmap settings", 0.6, 0.8, 1, true)
  GameTooltip:Show()
end

function Win.build()
  if UI.frame then return end
  local f = CreateFrame("Frame", "GussoMapFrame", UIParent)
  UI.frame = f
  f:Hide()
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:SetResizable(true)
  f:EnableMouse(true)
  if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H) elseif f.SetMinResize then f:SetMinResize(MIN_W, MIN_H) end
  Win.place()

  local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  bg:SetColorTexture(BG[1], BG[2], BG[3], 1)
  bg:SetPoint("TOPLEFT", SIDE, -TOP)
  bg:SetPoint("BOTTOMRIGHT", -SIDE, BOTTOM)
  local tbg = f:CreateTexture(nil, "BACKGROUND", nil, -7)
  tbg:SetColorTexture(0.045, 0.045, 0.05, 1)
  tbg:SetPoint("TOPLEFT", 2, -2)
  tbg:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -2, -TOP)

  -- the map
  local view = CreateFrame("ScrollFrame", nil, f)
  view:SetPoint("TOPLEFT", SIDE, -TOP)
  view:SetPoint("BOTTOMRIGHT", -SIDE, BOTTOM)
  view:SetFrameLevel(f:GetFrameLevel() + 1)
  local canvas = CreateFrame("Frame", nil, view)
  canvas:SetSize(Geo.W, Geo.H)
  view:SetScrollChild(canvas)
  view:EnableMouse(true)
  view:EnableMouseWheel(true)
  UI.view, UI.canvas = view, canvas

  -- markers over it
  local over = CreateFrame("Frame", nil, f)
  over:SetAllPoints(view)
  over:SetFrameLevel(view:GetFrameLevel() + 20)
  over:SetClipsChildren(true)
  UI.over = over
  local vig = over:CreateTexture(nil, "BACKGROUND")   -- (a soft shade round the map's edge, under the markers)
  vig:SetTexture(MEDIA .. "Vignette")
  vig:SetAllPoints(over)
  local dark = over:CreateTexture(nil, "BACKGROUND", nil, -1)   -- (the map's brightness: a shade over its art)
  dark:SetColorTexture(0, 0, 0, 1)
  dark:SetAllPoints(over)
  UI.dark = dark
  Map.applyBrightness()
  Over.build()
  for _, set in ipairs(Marks.ordered) do Marks.attach(set) end

  -- the name under the cursor, the coordinates
  local info = CreateFrame("Frame", nil, f)
  info:SetAllPoints(view)
  info:SetFrameLevel(over:GetFrameLevel() + 20)
  UI.info = info
  local label = CreateFrame("Frame", nil, info)
  label:SetSize(900, 90)
  label:SetScale(0.6)
  label:SetPoint("TOP", info, "TOP", 0, -10)
  label.name = label:CreateFontString(nil, "OVERLAY", fontObject("WorldMapTextFont", "GameFontNormalHuge"))
  label.name:SetPoint("TOP", label, "TOP", 0, 0)
  label.name:SetTextColor(1, 0.93, 0.76)
  label.levels = label:CreateFontString(nil, "OVERLAY", fontObject("SubZoneTextFont", "GameFontNormalLarge"))
  label.levels:SetPoint("TOP", label.name, "BOTTOM", 0, -4)
  label:Hide()
  UI.label = label
  local band = info:CreateTexture(nil, "BORDER")
  band:SetPoint("BOTTOMLEFT", info, "BOTTOMLEFT", 0, 0)
  band:SetPoint("BOTTOMRIGHT", info, "BOTTOMRIGHT", 0, 0)
  band:SetHeight(28)
  band:SetColorTexture(1, 1, 1, 1)
  if not (CreateColor and pcall(band.SetGradient, band, "VERTICAL", CreateColor(0, 0, 0, 0.72), CreateColor(0, 0, 0, 0))) then
    band:SetColorTexture(0, 0, 0, 0.45)
  end
  UI.meText = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  UI.meText:SetPoint("BOTTOMLEFT", info, "BOTTOMLEFT", 10, 7)
  UI.cursorText = info:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  UI.cursorText:SetPoint("BOTTOMRIGHT", info, "BOTTOMRIGHT", -26, 7)
  UI.hint = info:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  UI.hint:SetPoint("BOTTOM", info, "BOTTOM", 0, 7)
  UI.hint:SetText("wheel: zoom   click: zoom in   right-click: zoom out   Ctrl+click: pin")

  -- the border, Forever's own
  local border = CreateFrame("Frame", nil, f)
  border:SetAllPoints(f)
  border:SetFrameLevel(info:GetFrameLevel() + 10)
  border.layoutType = "PortraitFrameTemplate"
  if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
    pcall(NineSliceUtil.ApplyLayoutByName, border, "PortraitFrameTemplate")
  end
  local top = border:GetFrameLevel() + 2

  -- the portrait (a map), with the help on it
  local pc = CreateFrame("Frame", nil, f)
  pc:SetPoint("TOPLEFT", f, "TOPLEFT", -6, 8)
  pc:SetSize(60, 60)
  pc:SetFrameLevel(top)
  pc:EnableMouse(true)
  local portrait = pc:CreateTexture(nil, "OVERLAY")
  portrait:SetSize(62, 62)
  portrait:SetPoint("TOPLEFT", f, "TOPLEFT", -5, 7)
  portrait:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
  local pmask = pc:CreateMaskTexture()
  pmask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  pmask:SetPoint("TOPLEFT", portrait, "TOPLEFT", 2, 0)
  pmask:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", -2, 4)
  portrait:AddMaskTexture(pmask)
  pc:SetScript("OnEnter", helpTip)
  pc:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- the title bar: drag to move
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 58, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -62, 0)
  bar:SetHeight(TOP)
  bar:SetFrameLevel(top - 1)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function()
    if not DB.max then f:StartMoving() end
  end)
  bar:SetScript("OnDragStop", function()
    f:StopMovingOrSizing()
    Win.save()
  end)
  local title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOP", f, "TOP", 0, -5)
  title:SetText("Gusso Map")
  UI.title = title

  -- close, and full screen
  local ok, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButtonNoScripts")
  if not ok or not close then
    close = CreateFrame("Button", nil, f)
    close:SetNormalAtlas("RedButton-Exit")
    close:SetPushedAtlas("RedButton-exit-pressed")
    close:SetHighlightAtlas("RedButton-Highlight", "ADD")
  end
  close:SetSize(28, 28)
  close:ClearAllPoints()
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 3)
  close:SetFrameLevel(top + 1)
  close:SetScript("OnClick", function() f:Hide() end)
  local mm = CreateFrame("Button", nil, f)
  mm:SetSize(28, 28)
  mm:SetPoint("RIGHT", close, "LEFT", 1, 0)
  mm:SetFrameLevel(top + 1)
  mm:SetScript("OnClick", function()
    DB.max = not DB.max
    sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
    Win.place()
  end)
  UI.maxButton = mm
  Win.maxArt()

  -- resize grip
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
  grip:SetFrameLevel(top + 1)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function()
    if not DB.max then f:StartSizing("BOTTOMRIGHT") end
  end)
  grip:SetScript("OnMouseUp", function()
    f:StopMovingOrSizing()
    Win.save()
  end)
  grip:SetShown(not DB.max)
  UI.grip = grip

  -- the mouse on the map
  view:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" then return end
    local px, py = View.cursor()
    if not px then return end
    V.anim, V.vel = nil, nil
    V.drag = { px = px, py = py, cx = V.cx, cy = V.cy, moved = false, hist = {} }
  end)
  view:SetScript("OnMouseUp", function(_, button)
    if button == "LeftButton" then
      local d = V.drag
      V.drag = nil
      if d and d.moved then
        View.release(d)
        return
      end
      local px, py = View.cursor()
      if px then Map.click(px, py) end
    elseif button == "RightButton" then
      Map.zoomOut()
    end
  end)
  view:SetScript("OnMouseWheel", function(_, delta)
    local px, py = View.cursor()
    if not px then return end
    local lo, hi = View.limits()
    local base = V.wheel and V.wheel.s or V.s
    local s = clamp(base * ZOOM_STEP ^ delta, lo, hi)
    local wx, wy = View.toWorld(px, py)
    V.anim, V.vel = nil, nil
    V.wheel = { s = s, wx = wx, wy = wy, px = px, py = py }
  end)
  view:SetScript("OnSizeChanged", function(_, w, h)
    if type(w) == "number" and type(h) == "number" and w > 1 and h > 1 then
      V.w, V.h = w, h
      if f:IsShown() then
        View.apply()
        Art.update(GetTime())
      end
    end
  end)

  UI.bar = bar
  f:SetScript("OnShow", Map.onShow)
  f:SetScript("OnHide", Map.onHide)
  f:SetScript("OnUpdate", function(_, dt) Map.tick(dt) end)
  tinsert(UISpecialFrames, "GussoMapFrame")
  run("build")
end

---------------------------------------------------------------------------------------------------
-- opening, closing, clicks
---------------------------------------------------------------------------------------------------
function Map.toggle()
  if UI.frame and UI.frame:IsShown() then
    UI.frame:Hide()
  else
    Map.open()
  end
end

function Map.open()
  if not DB then return end
  Win.build()
  UI.frame:Show()
end

-- on you, at your zone's size (a city's, in a city); in an instance on its zone
function Map.centerOnPlayer(glide)
  local wx, wy, best = Geo.unit("player")
  local m = best and Geo.zoneOf(best) or best
  if not wx then
    m = Geo.outer(plain(call(C_Map.GetBestMapForUnit, "player")))
    if m then
      local L, T, R, B = Geo.rect(m)
      wx, wy = (L + R) / 2, (T + B) / 2
    end
  end
  if not wx then
    View.set(Geo.W / 2, Geo.H / 2, View.fitWorld() * WORLD_ZOOM)
    return
  end
  local L, T, R, B = Geo.rect(m)
  if not L then L, T, R, B = Geo.rect(best) end
  local s = L and View.fitScale(L, T, R, B) or View.fitWorld()
  if glide then
    View.glide(wx, wy, math.max(V.s, s))
  else
    View.set(wx, wy, s)
  end
  Over.startPing()
end

function Map.onShow()
  local view = UI.view
  local w, h = view:GetWidth(), view:GetHeight()
  if type(w) == "number" and type(h) == "number" and w > 1 and h > 1 then V.w, V.h = w, h end
  Art.build()
  local last = Map.last
  if last and GetTime() - last.t <= REOPEN then
    View.set(last.cx, last.cy, last.s)
  else
    Map.centerOnPlayer()
  end
  DB.opens = (DB.opens or 0) + 1
  UI.hint:SetShown(DB.opens <= HINT_OPENS)
  Over.rosterDirty, Over.waypointDirty = true, true
  Art.update(GetTime())
  Map.updateTitle()
  Map.updateMe()
  UI.frame:SetAlpha(1)
  Map.faded = 1
  run("show")
  Marks.layout()
  sound("IG_QUEST_LOG_OPEN")
end

function Map.onHide()
  Map.last = { cx = V.cx, cy = V.cy, s = V.s, t = GetTime() }
  V.drag, V.anim, V.wheel, V.vel = nil, nil, nil, nil
  Hover.clear()
  run("hide")
  sound("IG_QUEST_LOG_CLOSE")
end

function Map.applyBrightness()
  if UI.dark then
    local b = clamp(tonumber(DB and DB.brightness) or 1, 0.4, 1)
    UI.dark:SetAlpha(1 - b)
    UI.dark:SetShown(b < 0.995)
  end
end

-- see-through while you move (the setting), whole again when you stop or point at it
function Map.fade(dt)
  local want = 1
  if DB.moveFade and not UI.frame:IsMouseOver() then
    local speed = plain(call(GetUnitSpeed, "player"))
    if type(speed) == "number" and speed > 0 then want = 0.45 end
  end
  local a = Map.faded or 1
  if a ~= want then
    local step = dt * 3
    a = want < a and math.max(want, a - step) or math.min(want, a + step)
    Map.faded = a
    UI.frame:SetAlpha(a)
  end
end

function Map.click(px, py)
  if IsControlKeyDown() then
    Pins.toggleAt(px, py)
    return
  end
  local kind, data, items = Hover.markerAt(px, py)
  if kind == "mark" then
    if data.click then
      local ok, done = pcall(data.click, data, items[1], "LeftButton", items)
      if not ok then geterrorhandler()(done) end
      if ok and done then return end
    end
  elseif kind == "pin" then
    Pins.navigate(data)
    return
  elseif kind == "waypoint" then
    Pins.clearWaypoint()
    sound("UI_MAP_WAYPOINT_REMOVE")
    return
  elseif kind == "gossip" then
    Over.dismissGossip()
    sound("UI_MAP_WAYPOINT_REMOVE")
    return
  elseif kind == "me" then
    Map.centerOnPlayer(true)
    return
  end
  local wx, wy = View.toWorld(px, py)
  local _, idx, chain = View.focusAt(wx, wy)
  local nextMap = chain[idx + 1]
  if nextMap then View.fitMap(nextMap) end
end

-- "Find me": the map open, on you (your zone's size), and a ping where you are
function Map.findMe()
  if not DB then return end
  if not (UI.frame and UI.frame:IsShown()) then Map.open() end
  Map.centerOnPlayer(true)
end

-- the whole world, its own map
function Map.world()
  View.glide(Geo.W / 2, Geo.H / 2, View.fitWorld() * WORLD_ZOOM)
end

-- right-click: back to the whole of the map in focus when zoomed in past it, else up a level
function Map.zoomOut()
  local focus, idx, chain = View.focusAt(V.cx, V.cy)
  local L, T, R, B = Geo.rect(focus)
  if idx > 1 and L and V.s > View.fitScale(L, T, R, B) * 1.3 then
    View.fitMap(focus)
  elseif idx > 2 then
    View.fitMap(chain[idx - 1])
  else
    Map.world()
  end
end

function Map.updateTitle()
  local focus = View.focusAt(V.cx, V.cy)
  local name = (focus and focus ~= WORLD and Geo.name(focus)) or Geo.name(WORLD) or "Azeroth"
  UI.title:SetText(name)
end

function Map.updateMe()
  local wx, wy, best, x, y = Geo.unit("player")
  if wx then
    UI.meText:SetText("|cffffd100You|r  " .. fmt(x, y))
  else
    UI.meText:SetText("")
  end
end

function Map.tick(dt)
  local now = GetTime()
  View.step(dt)
  if V.moved then
    V.moved = false
    Map.titleDirty = true
    if now >= (Art.nextUpdate or 0) then
      Art.update(now)
      Art.nextUpdate, Art.later = now + 0.05, false
    else
      Art.later = true
    end
  elseif Art.later or now >= (Art.nextUpdate or 0) + 0.5 then
    Art.update(now)
    Art.nextUpdate, Art.later = now + 0.05, false
  end
  Art.pump(now)
  Over.tick(now)
  Hover.update(now)
  Map.fade(dt)
  run("tick", now, dt)
  if now >= (Map.nextSlow or 0) then
    Map.nextSlow = now + 0.2
    Map.updateMe()
    if Map.titleDirty then
      Map.titleDirty = false
      Map.updateTitle()
    end
  end
end

---------------------------------------------------------------------------------------------------
-- M: whatever key opens the world map opens this one instead (override bindings, set out of combat;
-- Blizzard's map stays on L, the quest log). The key itself is GUSSOMAP_TOGGLE (Bindings.xml)
---------------------------------------------------------------------------------------------------
BINDING_HEADER_GUSSOMAP = "Gusso Map"
BINDING_NAME_GUSSOMAP_TOGGLE = "Open / close Gusso Map"

function Bind.keys()
  local out = {}
  for _, k in ipairs({ call(GetBindingKey, "TOGGLEWORLDMAP") }) do
    k = plain(k)
    if type(k) == "string" and k ~= "" then out[#out + 1] = k end
  end
  return out
end

function Bind.apply()
  if not DB then return end
  if InCombatLockdown() then
    Bind.pending = true
    return
  end
  Bind.pending = false
  Bind.owner = Bind.owner or CreateFrame("Frame")
  Bind.busy = true
  ClearOverrideBindings(Bind.owner)
  local keys = Bind.keys()
  Bind.applied = table.concat(keys, " ")
  if DB.bindM and not (DB.pvpGameMap and Bind.pvp()) then
    for _, k in ipairs(keys) do SetOverrideBinding(Bind.owner, false, k, "GUSSOMAP_TOGGLE") end
  end
  Bind.busy = false
end

-- in a battleground or an arena: there the world map's keys are the game's own map's - it shows the
-- battleground, you, your team and the flags; ours can't, the game telling addons nothing of where you are
function Bind.pvp()
  local inside, kind = IsInInstance()
  kind = plain(inside) and plain(kind)
  return kind == "pvp" or kind == "arena"
end

-- your key bindings changed: the world map's keys again, if they're others now
function Bind.check()
  if Bind.busy or not Bind.applied then return end
  local now = table.concat(Bind.keys(), " ")
  if now ~= "" and now ~= Bind.applied then Bind.apply() end
end

function GussoMap_Toggle()
  Map.toggle()
end

---------------------------------------------------------------------------------------------------
-- settings, events, /gmap
---------------------------------------------------------------------------------------------------
local function loadDB()
  if type(GussoMapDB) ~= "table" then GussoMapDB = {} end
  DB = GussoMapDB
  for k, v in pairs(ns.DEFAULTS) do
    if DB[k] == nil then DB[k] = v end
  end
  if type(DB.pins) ~= "table" then DB.pins = {} end
  for i = #DB.pins, 1, -1 do
    local p = DB.pins[i]
    if type(p) ~= "table" or type(p.m) ~= "number" or type(p.x) ~= "number" or type(p.y) ~= "number" then
      table.remove(DB.pins, i)
    end
  end
end

-- for the settings panel (Settings.lua), and other addons
GussoMapAPI = {
  version = VERSION,
  Toggle = function() Map.toggle() end,
  Get = function(key) return DB and DB[key] end,
  Set = function(key, value)
    if not DB then return end
    DB[key] = value
    if key == "bindM" or key == "pvpGameMap" then Bind.apply() end
    if key == "brightness" then Map.applyBrightness() end
    if key == "unexplored" then Art.redo() end
    run("setting", key, value)
  end,
}

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("UPDATE_BINDINGS")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("USER_WAYPOINT_UPDATED")
ev:RegisterEvent("SUPER_TRACKING_CHANGED")
ev:RegisterEvent("MAP_EXPLORATION_UPDATED")
ev:RegisterEvent("DYNAMIC_GOSSIP_POI_UPDATED")
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == ADDON_NAME then loadDB() end
  elseif event == "PLAYER_LOGIN" then
    if not DB then loadDB() end
    Geo.init()
    Bind.apply()
    run("login")
    Over.updateGossip()
  elseif event == "DYNAMIC_GOSSIP_POI_UPDATED" then
    Over.gossipAsked()
  elseif event == "MAP_EXPLORATION_UPDATED" then
    -- (a new place explored: its zone's map drawn again, a moment later; a burst of these is one)
    if not Map.exploreSoon then
      Map.exploreSoon = true
      C_Timer.After(1, function()
        Map.exploreSoon = false
        local zone = Geo.zoneOf(plain(call(C_Map.GetBestMapForUnit, "player")))
        if Art.built then Art.redo(zone) end
        run("explored", zone)
      end)
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if Bind.pending then Bind.apply() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- (into a battleground or out of one: whose map M opens)
    if DB and Bind.owner and (Bind.pvp() and true or false) ~= (Bind.inPvp or false) then Bind.apply() end
    Bind.inPvp = Bind.pvp() and true or false
  elseif event == "UPDATE_BINDINGS" then
    Bind.check()
  elseif event == "GROUP_ROSTER_UPDATE" then
    Over.rosterDirty = true
  elseif not (event == "SUPER_TRACKING_CHANGED" and ns.Locate and ns.Locate.guiding()) then
    Over.waypointDirty = true
  end
end)

SLASH_GUSSOMAP1 = "/gmap"
SLASH_GUSSOMAP2 = "/gussomap"
SlashCmdList.GUSSOMAP = function(msg)
  if not DB then return end
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if msg == "" then
    Map.toggle()
  elseif msg == "m" then
    GussoMapAPI.Set("bindM", not DB.bindM)
    say(DB.bindM and "M opens Gusso Map" or "M opens Blizzard's map (Gusso Map: /gmap)")
  elseif msg == "settings" or msg == "options" or msg == "config" then
    if ns.Settings then ns.Settings.toggle() end
  elseif msg == "me" then
    Map.findMe()
  elseif msg == "reset" then
    DB.win, DB.max = nil, false
    if UI.frame then Win.place() end
    say("the window is back in the middle of the screen, at its first size")
  elseif msg == "where" then
    if ns.Dungeon and ns.Dungeon.report then ns.Dungeon.report() end
  elseif msg == "navtest" then
    if ns.Sight then ns.Sight.test() end
  elseif msg == "navlog" then
    DB.navLogOn = not DB.navLogOn or nil
    DB.navLogOff = nil
    if not DB.navLogOn then DB.navLog = nil end
    say(DB.navLogOn and "finding you by sight: its log kept (the last few minutes, saved as you /reload)" or "finding you by sight: no log kept")
  elseif msg == "pins" then
    say(#DB.pins .. " pins. Remove them all: /gmap clearpins")
  elseif msg == "clearpins" then
    local n = #DB.pins
    for i = n, 1, -1 do DB.pins[i] = nil end
    if UI.frame then Over.layoutPins() end
    say(n .. " pins removed")
  else
    say("/gmap - the map | /gmap me - the map on you | /gmap settings | /gmap m - M opens this map or Blizzard's (now: " ..
      (DB.bindM and "this one" or "Blizzard's") .. ") | /gmap reset - the window back in the middle | /gmap pins | /gmap clearpins" ..
      " | /gmap where - how finding you in a dungeon goes")
  end
end
