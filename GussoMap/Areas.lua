-- Gusso Map: the areas of your quests' objectives (where to kill, loot, use ...), shaded as Blizzard's
-- map shades them. The game draws a quest's area on a map into a QuestPOIFrame's rectangle (Blizzard's
-- QuestBlobPin; OpenMap draws its own the same way, MIT): here one for each zone in view, on the map's
-- canvas over its art and under its icons, with your quests that have something left to do there (the
-- setting: all of them, or only the ones lit, or none); and the quests lit up over them: those you point
-- at (in the quest list, an icon or an area on the map), else the one whose page is open, else the one
-- you navigate to. The mouse over an area: its quest, and what's left to do there, in any zone (the game
-- told which map to work its quest POIs out for: below). And the same on the minimap, the zones round
-- you. A client without the frame type: no areas.

local _, ns = ...
local Geo, View, UI, Hover, call, plain = ns.Geo, ns.View, ns.UI, ns.Hover, ns.call, ns.plain

ns.DEFAULTS.questAreas = "all"   -- "all" | "one" (the lit ones only) | "off"
ns.DEFAULTS.minimapAreas = true

local A = { frames = {}, bright = {}, cache = {}, shown = 0, litShown = 0, version = 0, poiGen = 0, ok = {}, stuck = {},
  owners = {}, lists = {} }
ns.Areas = A

local FROM = ns.DETAIL_FADE[1]                 -- (from the zones' own detail on, as the quest icons)
local LOOK = { fill = 72, border = 150 }       -- every quest's area (Blizzard's one: 128, 192)
local LIT = { fill = 150, border = 235 }       -- the ones lit
local MINI = { fill = 64, border = 140 }       -- on the minimap
local LEVEL, LIT_LEVEL = 8, 9                  -- over the art's layers (1-7), under the icons (UI.over)
local SAME = 2                                 -- world units: one quest's place on two maps this close is one

local function text(v)
  v = plain(v)
  return type(v) == "string" and v ~= "" and v or nil
end
local function num(v)
  v = plain(v)
  return type(v) == "number" and v or nil
end

-- (the mouse through it: not a click nor a pointing taken from what's under it, the map or the minimap)
local function through(f)
  pcall(f.EnableMouse, f, false)
  if f.SetMouseClickEnabled then pcall(f.SetMouseClickEnabled, f, false) end
  if f.SetMouseMotionEnabled then pcall(f.SetMouseMotionEnabled, f, false) end
  if f.EnableMouseWheel then pcall(f.EnableMouseWheel, f, false) end
  return f
end

local function make(parent, look)
  local ok, f = pcall(CreateFrame, "QuestPOIFrame", nil, parent)
  if not ok or not f or type(f.DrawBlob) ~= "function" then return end
  -- (Blizzard's look for them: its QuestBlobDataProvider's)
  pcall(f.SetFillTexture, f, "Interface\\WorldMap\\UI-QuestBlob-Inside")
  pcall(f.SetBorderTexture, f, "Interface\\WorldMap\\UI-QuestBlob-Outside")
  pcall(f.SetFillAlpha, f, look.fill)
  pcall(f.SetBorderAlpha, f, look.border)
  pcall(f.SetBorderScalar, f, 1.0)
  f.gussoArea = true
  return through(f)
end

-- a map's quests with something left to do: { id, wx, wy (where the game puts the quest on that map) }
local function questsOn(m)
  local c = A.cache[m]
  if c then return c end
  c = {}
  for _, q in ipairs(call(C_QuestLog and C_QuestLog.GetQuestsOnMap, m) or {}) do
    local id = type(q) == "table" and num(q.questID)
    if id and not plain(q.isMapIndicatorQuest) and not plain(call(C_QuestLog.IsComplete, id)) then
      local x, y = num(q.x), num(q.y)
      local wx, wy
      if x and y then wx, wy = Geo.toWorld(m, x, y) end
      c[#c + 1] = { id = id, wx = wx, wy = wy }
    end
  end
  A.cache[m] = c
  return c
end

-- zones before cities (a city's quests are on its zone's map too, as a rule: drawn there once)
local function zonesFirst(list)
  table.sort(list, function(a, b)
    if (a.city and true or false) ~= (b.city and true or false) then return not a.city end
    return a.id < b.id
  end)
  return list
end

-- the zones and cities with any of this world rectangle (and, given, on this continent)
local function zonesIn(L, T, R, B, cont)
  local out = {}
  for id, z in pairs(Geo.zones) do
    if not cont or z.cont == cont then
      local l, t, r, b = Geo.rect(id)
      if l and r > L and l < R and b > T and t < B then out[#out + 1] = z end
    end
  end
  return zonesFirst(out)
end

-- (a quest's place on more maps than one, as where two zones' maps reach over each other: drawn once, on
-- the map whose land it's on, the zone the game says it's in; else the first. Not the first in the
-- zones' order whichever it is: a quest of Silithus' drawn on Un'Goro's map, when Un'Goro is in view,
-- and on Silithus' as it isn't, its area asked of the one and then the other as the map moves)
local function ownerOf(g)
  local key = math.floor(g.wx * 4) .. "," .. math.floor(g.wy * 4)
  local zone = A.owners[key]
  if zone == nil then
    zone = Geo.chain(g.wx, g.wy)[3] or false   -- (the zone a place is in: kept, till your quests change)
    A.owners[key] = zone
  end
  for _, id in ipairs(g.maps) do
    if id == zone then return id end
  end
  return g.maps[1]
end

-- for each of these maps, the quests drawn on it, all of them and the lit ones: each quest's place once
local function gather(zones, lit)
  local out, slot = {}, {}
  for i, z in ipairs(zones) do
    out[i] = { map = z.id, all = {}, lit = {} }
    slot[z.id] = out[i]
  end
  local places, byId = {}, {}
  for _, z in ipairs(zones) do
    for _, e in ipairs(questsOn(z.id)) do
      local g
      if e.wx then
        for _, p in ipairs(byId[e.id] or {}) do
          if math.abs(p.wx - e.wx) <= SAME and math.abs(p.wy - e.wy) <= SAME then
            g = p
            break
          end
        end
      end
      if g then
        g.maps[#g.maps + 1] = z.id
      else
        g = { id = e.id, wx = e.wx, wy = e.wy, maps = { z.id } }
        places[#places + 1] = g
        if e.wx then
          byId[e.id] = byId[e.id] or {}
          table.insert(byId[e.id], g)
        end
      end
    end
  end
  for _, g in ipairs(places) do
    local m = #g.maps > 1 and ownerOf(g) or g.maps[1]
    local s = slot[m]
    s.all[#s.all + 1] = g.id
    if lit and lit[g.id] then s.lit[#s.lit + 1] = g.id end
  end
  return out
end

-- (the game draws an area for the frame's place on screen as it is now: that place worked out first,
-- or it's drawn for the size the frame had before. Noted: what's drawn in it, and for which of the
-- game's quest POIs, below)
local function draw(f, ids)
  local p = f:GetParent()
  if p then p:GetRect() end
  f:GetRect()
  pcall(f.DrawNone, f)
  for _, id in ipairs(ids) do pcall(f.DrawBlob, f, id, true) end
  f.ids, f.poiGen = ids, A.poiGen
  through(f)   -- (and again: drawn, it mustn't start taking the mouse)
end

local function clear(list, from)
  for i = from, #list do
    local f = list[i]
    if f:IsShown() then
      pcall(f.DrawNone, f)
      f:Hide()
    end
  end
end

function A.mode()
  local db = ns.db()
  local m = db and db.questAreas
  if m == true then return "all" end
  if m == "all" or m == "one" then return m end
  return "off"
end

-- the quests lit up: those pointed at, else the one whose page is open, else the one navigated to (a set),
-- and a name for them, to tell when they change
function A.lit()
  if A.hovered then return A.hovered, A.hoveredKey end
  local id
  local list = ns.QuestList
  if list then
    if type(list.detail) == "number" and list.dpage and list.dpage:IsVisible() then
      id = list.detail
    elseif list.nav and type(list.nav.id) == "number" then
      id = list.nav.id
    end
  end
  if not id then
    local st = num(call(C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID))
    if st and st > 0 then id = st end
  end
  if not id then return nil, nil end
  if not (A.one and A.one[id]) then A.one = { [id] = true } end
  return A.one, id
end

-- the quests pointed at: an ID, a list of them, or nil (none)
function A.hover(ids)
  if type(ids) == "number" then ids = { ids } end
  local key
  if type(ids) == "table" and #ids > 0 then
    local parts = {}
    for i, id in ipairs(ids) do parts[i] = tostring(id) end
    key = "h" .. table.concat(parts, ",")
  end
  if key == A.hoveredKey then return end
  A.hoveredKey = key
  if key then
    A.hovered = {}
    for _, id in ipairs(ids) do A.hovered[id] = true end
  else
    A.hovered = nil
  end
  A.dirty = true
end

function A.forget()
  A.cache, A.owners = {}, {}
  A.version = A.version + 1
  A.dirty = true
  for m, yes in pairs(A.ok) do
    if not yes then A.ok[m] = nil end   -- (a map the game didn't answer on: asked again, its quests changed)
  end
end

---------------------------------------------------------------------------------------------------
-- the game's quest POIs. It finds the quest of an area under a point (UpdateMouseOverTooltip) only on
-- the map it works its quest POIs out for: the one Blizzard's map shows, else where you are (its quest
-- log tells it, as its map changes and as your quests do: C_QuestLog.SetMapForQuestPOIs). An area is
-- drawn on any map, but a frame of another map, asked, finds none: Silithus' areas looked at from Booty
-- Bay. So before such a frame is asked, the game is told to work them out for its map, as Blizzard's
-- map tells it as you look at another one, and the frame is drawn again; once nothing has asked for a
-- while, it's told Blizzard's map's again. Where the game still finds none on a map, not even at its
-- quests' own places there (it can't be told, or doesn't answer), the quest with one of its places
-- nearest the mouse
---------------------------------------------------------------------------------------------------
local HOLD = 0.5    -- s: the game's quest POIs left for the map last asked about this long, then Blizzard's
local RETRY = 2     -- s: a map the game was told back from at once, not told again for this long
local NEAR = 60     -- yards: where the game doesn't answer on a map, a quest this near one of its places
local RATE, BURST = 8, 4   -- the game told another map at most so many times a second (a few at once)
local MISS = 10     -- s: a frame that found nothing about a point, not asked about it again this long
local NEARBY = 400  -- yards: a quest of another zone's this near the mouse, its area may reach over to it

-- the map the game works its quest POIs out for now (nothing: it doesn't say)
local function poiMap()
  return num(call(C_QuestLog and C_QuestLog.GetMapForQuestPOIs))
end

-- the map Blizzard's own would have them for: the one its map shows, open; else where you are
local function gameMap()
  local wm = WorldMapFrame
  if type(wm) == "table" and type(wm.IsShown) == "function" and wm:IsShown() and type(wm.GetMapID) == "function" then
    local m = num(call(wm.GetMapID, wm))
    if m then return m end
  end
  return num(call(C_Map.GetBestMapForUnit, "player"))
end

local function canSet()
  return C_QuestLog and type(C_QuestLog.SetMapForQuestPOIs) == "function"
end

-- the game told to work its quest POIs out for a map, as Blizzard's quest log tells it as its map changes
-- (QuestLogMixin:Refresh); and its POI icons updated too, given (as it does as its map closes: :UpdatePOIs);
-- false: it couldn't be
local function setPoiMap(m, icons)
  if not canSet() then return false end
  A.poiAt = GetTime()   -- (first: the game's word that they changed, at once or soon after, is this)
  if not pcall(C_QuestLog.SetMapForQuestPOIs, m) then return false end
  call(QuestMapUpdateAllQuests)
  if icons then call(QuestPOIUpdateIcons) end
  A.poiSet = m
  A.poiGen = A.poiGen + 1   -- (the frames drawn before: drawn again before they're asked)
  return true
end

-- (told at most so often: the mouse sweeping over a city and its zone, both drawn, nothing under it,
-- isn't to have the game told back and forth every frame)
local function allowed(now)
  local t = math.min(BURST, (A.tokens or BURST) + (now - (A.tokensAt or now)) * RATE)
  A.tokensAt = now
  if t < 1 then
    A.tokens = t
    return false
  end
  A.tokens = t - 1
  return true
end

-- before a frame of a map is asked: the game's quest POIs worked out for that map (true; and "told", told
-- just now), as they are or told to; false: they can't be (a frame of it can't answer), and why: "stuck"
-- (told back at once, or it can't be told), "busy" (told too often just now: again soon)
function A.poiFor(m)
  if not canSet() then return true end   -- (a game that can't be told: asked as it is)
  local now = GetTime()
  A.poiUsed = now
  local cur = poiMap()
  if cur == nil and A.poiSet == m and now - (A.poiAt or -1) < 0.25 then cur = m end   -- (a game that doesn't say)
  if cur ~= nil and cur ~= A.poiSeen then
    A.poiSeen = cur   -- (changed since: Blizzard's quest log told it, its map or your quests changed)
    A.poiGen = A.poiGen + 1
  end
  if cur == m then return true end
  local back = A.stuck[m]
  if back and now - back < RETRY then return false, "stuck" end
  if not allowed(now) then return false, "busy" end
  if not setPoiMap(m) then
    A.stuck[m] = now
    return false, "stuck"
  end
  A.poiOwn = true
  local got = poiMap()
  A.poiSeen = got or m
  if got ~= nil and got ~= m then
    A.stuck[m] = now   -- (told back at once: Blizzard's quest log, told by the game they changed)
    return false, "stuck"
  end
  return true, "told"
end

-- after: the game's quest POIs for Blizzard's map again
function A.poiRestore()
  if not A.poiOwn then return end
  A.poiOwn = nil
  local m = gameMap()
  if m and poiMap() ~= m and setPoiMap(m, true) then
    A.poiSeen = poiMap() or m
  end
end

-- whether the game answers on a map: noted as it's found out
local function okay(m, yes)
  A.ok[m] = yes
end

---------------------------------------------------------------------------------------------------
-- on the map
---------------------------------------------------------------------------------------------------
-- the i-th frame of a list, made the first time (nothing: the client has no such frames)
local function frameOf(list, i, look, level)
  local f = list[i]
  if not f then
    f = make(UI.canvas, look)
    if not f then
      A.failed = true
      return
    end
    f:SetFrameLevel(UI.canvas:GetFrameLevel() + level)
    list[i] = f
  end
  return f
end

local function place(f, m)
  local l, t, r, b = Geo.rect(m)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UI.canvas, "TOPLEFT", l, -t)
  f:SetSize(r - l, b - t)
  pcall(f.SetMapID, f, m)
  f.areaMap = m
  f:Show()
end

function A.refresh()
  A.dirty = false
  local mode = A.mode()
  local lit, key = A.lit()
  A.litKey = key
  local on = mode ~= "off" and UI.frame and UI.frame:IsShown() and not A.failed and View.zoom() >= FROM
  local n, k = 0, 0
  if on then
    for _, g in ipairs(gather(zonesIn(View.worldRect(0.05)), lit, true)) do
      if mode == "all" and #g.all > 0 then
        local f = frameOf(A.frames, n + 1, LOOK, LEVEL)
        if not f then break end
        n = n + 1
        place(f, g.map)
        draw(f, g.all)
      end
      if #g.lit > 0 then
        local h = frameOf(A.bright, k + 1, LIT, LIT_LEVEL)
        if not h then break end
        k = k + 1
        place(h, g.map)
        draw(h, g.lit)
      end
    end
  end
  clear(A.frames, n + 1)
  clear(A.bright, k + 1)
  A.shown, A.litShown = n, k
end

---------------------------------------------------------------------------------------------------
-- the mouse over an area: its quest, and what's left to do there
---------------------------------------------------------------------------------------------------
local function difficulty(level)
  if level and level > 0 and GetQuestDifficultyColor then
    local c = call(GetQuestDifficultyColor, level)
    if type(c) == "table" and c.r then return c.r, c.g, c.b end
  end
  return 1, 0.82, 0
end

-- a quest found under the mouse, as the frame found it: its name and level, and what's left to do. As
-- Blizzard's tooltip for its own areas: the objectives the frame names for the area when it names as
-- many as the quest has, else the quest's own
local function describe(f, q, n)
  local C = C_QuestLog
  local idx = num(call(C.GetLogIndexForQuestID, q))
  if not idx then return end
  local info = call(C.GetInfo, idx)
  local title = text(call(C.GetTitleForQuestID, q)) or (type(info) == "table" and text(info.title)) or ("Quest " .. q)
  local e = { id = q, title = title, level = type(info) == "table" and num(info.level) or nil, lines = {} }
  local count = num(call(GetNumQuestLeaderBoards, idx)) or 0
  local function add(t, done)
    t = text(t)
    if t and not plain(done) then e.lines[#e.lines + 1] = t end
  end
  if count > 0 and n == count then
    for i = 1, count do
      local poi = num(call(f.GetTooltipIndex, f, i))
      if poi then
        local t, _, done = call(GetQuestPOILeaderBoard, poi, idx)
        add(t, done)
      end
    end
  end
  if #e.lines == 0 then
    for i = 1, count do
      local t, _, done = call(GetQuestLogLeaderBoard, i, idx)
      add(t, done)
    end
  end
  if count == 0 then
    for _, o in ipairs(call(C.GetQuestObjectives, q) or {}) do
      if type(o) == "table" then add(o.text, o.finished) end
    end
  end
  return e
end

-- the quests the game finds under a point of a frame's map (x, y: 0-1 on it), topmost first: each taken
-- off for a moment to find the next (all of them put back), each described, into a list; how many
local function under(f, x, y, into, seen)
  if type(f.UpdateMouseOverTooltip) ~= "function" then return 0 end
  local off, taken = {}, {}
  for _ = 1, 8 do
    local ok, q, n = pcall(f.UpdateMouseOverTooltip, f, x, y)
    q = ok and num(q) or nil
    if not q or taken[q] then break end
    taken[q] = true
    off[#off + 1] = q
    if not seen[q] then
      seen[q] = true
      local e = describe(f, q, num(n))
      if e then into[#into + 1] = e end
    end
    pcall(f.DrawBlob, f, q, false)
  end
  for _, q in ipairs(off) do pcall(f.DrawBlob, f, q, true) end
  if #off > 0 then through(f) end
  return #off
end

local function addLines(tip, items)
  for i, e in ipairs(items) do
    if i > 1 then tip:AddLine(" ") end
    local r, g, b = difficulty(e.level)
    tip:AddLine((e.level and e.level > 0 and ("[" .. e.level .. "] ") or "") .. e.title, r, g, b)
    for _, t in ipairs(e.lines) do tip:AddLine("- " .. t, 1, 1, 1, true) end
  end
end

-- the quests a tooltip doesn't name yet: the minimap's own names an area's quest now and then, its
-- title on a line of its own, or first in one with its objectives under it (one text, line breaks in
-- it: a new line, or the game's |n), an icon maybe before it: that one not twice. Its words kept from
-- addons (secret): the game's own tooltip there, over its own areas, names their quests itself
local function unnamed(tip, items)
  local shown = {}
  local name = plain(call(tip.GetName, tip))
  local n = tonumber(plain(call(tip.NumLines, tip))) or 0
  for i = 1, n do
    local fs = type(name) == "string" and _G[name .. "TextLeft" .. i]
    local raw = type(fs) == "table" and call(fs.GetText, fs)
    if ns.isSecret(raw) then return {} end
    local t = text(raw)
    if t then
      t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|n", "\n")
      for part in (t .. "\n"):gmatch("(.-)\r?\n") do
        part = part:gsub("^%s*%[%d+%]%s*", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if part ~= "" then shown[part] = true end
      end
    end
  end
  local out = {}
  for _, e in ipairs(items) do
    if not shown[e.title] then out[#out + 1] = e end
  end
  return out
end

local function keyOf(items)
  local ids = {}
  for i, e in ipairs(items) do ids[i] = e.id end
  return table.concat(ids, ","), ids
end

-- The game answers for an area inside its edge, and draws the edge round it, wider: where it finds none
-- right under the mouse, it's asked a few px round it too, nearest first, so an area answers as soon as
-- the mouse is over its edge as you see it
local RINGS = { 4, 8, 12 }
local DIRS = {}
for k = 0, 7 do DIRS[#DIRS + 1] = { math.cos(k * math.pi / 4), math.sin(k * math.pi / 4) } end
local function around(test, x, y)
  local found = test(x, y)
  if found then return found end
  for _, r in ipairs(RINGS) do
    for _, d in ipairs(DIRS) do
      found = test(x + d[1] * r, y + d[2] * r)
      if found then return found end
    end
  end
end

local REACH = RINGS[#RINGS]

-- what to ask about a world point, of the maps with frames at or near it (their places within reach of
-- it: their areas' edges), in turn, each { m, kind }:
--   "x"  the map the game's quest POIs are for now, right under the point: as they are, nothing told
--   "o"  the zone and the city the point is in: the game told to work them out for each (the one they're
--        for now first, then a city's before its zone's)
--   "p"  another map whose place the point is in, with a quest whose place is near (near(m)): an area
--        reaching over its zone's edge; told
--   "c"  the one they're for now, round the point, when it's none of those: as they are (not told: back
--        and forth as the mouse moves along a zone's edge)
local function plan(maps, wx, wy, near)
  local chain = Geo.chain(wx, wy)
  local zone, city = chain[3], chain[4]
  local cur = poiMap() or A.poiSet
  local own, other, curNear, curOwn = {}, {}, false, false
  for _, m in ipairs(maps) do
    local l, t, r, b = Geo.rect(m)
    local inside = l ~= nil and wx >= l and wx <= r and wy >= t and wy <= b
    local z = Geo.zones[m]
    local isCity = z and z.city and true or false
    local mine
    if zone then
      mine = m == zone or m == city or (isCity and inside and Geo.CITY_ZONE[m] == zone)
    else
      mine = inside   -- (off the zones' land, as the sea by a coast: the maps it's on)
    end
    if m == cur then curNear = true end
    if mine then
      own[#own + 1] = { m = m, kind = "o", rank = (m == cur and 0 or 2) + (isCity and 0 or 1) }
      if m == cur then curOwn = true end
    elseif m ~= cur and inside and near(m) then
      other[#other + 1] = { m = m, kind = "p" }
    end
  end
  table.sort(own, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.m < b.m
  end)
  table.sort(other, function(a, b) return a.m < b.m end)
  local asks = {}
  if curNear then asks[1] = { m = cur, kind = "x" } end
  for _, e in ipairs(own) do asks[#asks + 1] = e end
  for _, e in ipairs(other) do asks[#asks + 1] = e end
  if curNear and not curOwn then asks[#asks + 1] = { m = cur, kind = "c" } end
  return asks
end

-- (a map's frame that found nothing about a point: not asked about it again a while, while what's drawn
-- in it is the same, nor the game told for it; tol: how near a point is the same one, world units. Told
-- just now and nothing: noted lightly, asked once more (it might not have worked them out yet); nothing
-- again: noted)
A.misses = {}
local function same(s, sig, wx, wy, tol)
  return s ~= nil and s.sig == sig and s.v == A.version and s.tol == tol and math.abs(s.x - wx) <= tol
    and math.abs(s.y - wy) <= tol and GetTime() - s.t < MISS
end
local function missed(store, m, sig, wx, wy, tol)
  local s = store[m]
  return same(s, sig, wx, wy, tol) and not s.soft
end
local function miss(store, m, sig, wx, wy, tol, told)
  local again = same(store[m], sig, wx, wy, tol)
  store[m] = { sig = sig, v = A.version, tol = tol, x = wx, y = wy, t = GetTime(), soft = (told and not again) or nil }
end

-- a frame, drawn as the game's quest POIs are now (drawn again first, where they've changed since)
local function fresh(f)
  if f.poiGen ~= A.poiGen and f.ids then draw(f, f.ids) end
end

-- whether the game answers on a frame's map at all: once it has, yes; else it's asked at its quests' own
-- places there (where the game puts each, as a rule inside its area)
local function answers(f)
  local m = f.areaMap
  if A.ok[m] ~= nil then return A.ok[m] end
  local yes = false
  if type(f.UpdateMouseOverTooltip) == "function" then
    local want = {}
    for _, id in ipairs(f.ids or {}) do want[id] = true end
    for _, e in ipairs(questsOn(m)) do
      if want[e.id] and e.wx then
        local x, y = Geo.fromWorld(m, e.wx, e.wy)
        local ok, q = false, nil
        if x then ok, q = pcall(f.UpdateMouseOverTooltip, f, x, y) end
        if ok and num(q) then
          yes = true
          break
        end
      end
    end
  end
  okay(m, yes)
  return yes
end

-- yards for a world unit on a map
local function yardsPer(m)
  local yards = num(call(C_Map.GetMapWorldSize, m))
  local l, _, r = Geo.rect(m)
  if yards and yards > 0 and l and r > l then return yards / (r - l) end
end

-- a quest's places: its objectives' (as Questie shows them), the game's own for it on a map
local function placesOf(id, m)
  local pts = {}
  local list = ns.QuestList
  if list and list.icons then
    for _, p in ipairs(list.icons(id)) do
      if p.kind ~= "complete" and p.kind ~= "available" then pts[#pts + 1] = p end
    end
  end
  for _, e in ipairs(questsOn(m)) do
    if e.id == id and e.wx then pts[#pts + 1] = e end
  end
  return pts
end

-- of a frame's quests, the one with a place nearest a world point, within reach (world units): { f, id },
-- and how near (squared), if nearer than the best so far
local function nearest(f, wx, wy, reach, best, bd)
  for _, id in ipairs(f.ids or {}) do
    for _, p in ipairs(placesOf(id, f.areaMap)) do
      local d = (p.wx - wx) ^ 2 + (p.wy - wy) ^ 2
      if d <= reach * reach and (not bd or d < bd) then best, bd = { f = f, id = id }, d end
    end
  end
  return best, bd
end

-- where the game doesn't answer on the maps of these frames ({ f, stuck }: stuck, its quest POIs couldn't
-- be had for it; else the game asked at its quests' own places there, none found): the quest with one
-- of its places nearest the point, NEAR yards at most (a list as the tooltip has it); nothing: none
local function guess(asked, wx, wy)
  local best, bd
  for _, c in ipairs(asked) do
    local f = c.f
    local m = f.areaMap
    if m and (c.stuck or A.ok[m] == false) then
      local ypu = yardsPer(m)
      if ypu then best, bd = nearest(f, wx, wy, NEAR / ypu, best, bd) end
    end
  end
  local e = best and describe(best.f, best.id, nil)
  if e then return { e } end
end

-- a frame asked about a view point: the quests whose areas the game finds there, into a list (true: any)
local function ask(f, px, py, found, seen)
  local wx, wy = View.toWorld(px, py)
  local x, y = Geo.fromWorld(f.areaMap, wx, wy)
  if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return under(f, x, y, found, seen) > 0 end
end

-- the frames asked in turn, as planned, each with the game's quest POIs for its map (c.frame(m, now): the
-- map's frame, drawn as they are now, given; c.ask(f, exact, m): true, any quest found there, into the
-- list; exact: right under the point only); true at the first that finds any. And the frames that found
-- none, or whose map's couldn't be had (for the guess); and what was asked how: each map, its kind and
-- + found, - none, t told just now, m none before, b busy, s stuck, . not as they are
local function seek(asks, c)
  local asked, how = {}, {}
  for _, e in ipairs(asks) do
    local f = c.frame(e.m)
    local tag = e.m .. e.kind
    if f then
      local sig = table.concat(f.ids or {}, ",")
      local exact = e.kind == "x"
      if not exact and missed(c.store, e.m, sig, c.wx, c.wy, c.tol) then
        asked[#asked + 1] = { f = f }
        how[#how + 1] = tag .. "m"
      elseif (exact or e.kind == "c") and (poiMap() or A.poiSet) ~= e.m then
        how[#how + 1] = tag .. "."
      else
        local yes, why = A.poiFor(e.m)
        local told = why == "told" and "t" or ""
        if yes then
          f = c.frame(e.m, true) or f
          if c.ask(f, exact, e.m) then
            okay(e.m, true)
            how[#how + 1] = tag .. "+" .. told
            return true, asked, how
          end
          if not exact then
            miss(c.store, e.m, sig, c.wx, c.wy, c.tol, why == "told")
            if why == "told" then
              c.stale(e.m)   -- (told just now, maybe not worked out yet: drawn again and asked next time)
            else
              answers(f)
            end
            asked[#asked + 1] = { f = f }
          end
          how[#how + 1] = tag .. "-" .. told
        else
          if why == "stuck" then asked[#asked + 1] = { f = f, stuck = true } end
          how[#how + 1] = tag .. (why == "stuck" and "s" or "b")
        end
      end
    end
  end
  return false, asked, how
end

-- the quests whose areas are under a view point (or round it, a few px), as the game finds them in the
-- frames drawn there, each asked with the game's quest POIs for its map; nothing: none
function A.at(px, py)
  local list, count
  if A.mode() == "all" then list, count = A.frames, A.shown else list, count = A.bright, A.litShown end
  if count == 0 then return end
  local wx, wy = View.toWorld(px, py)
  local ax, ay = View.toWorld(px - REACH, py - REACH)
  local bx, by = View.toWorld(px + REACH, py + REACH)
  local maps, frameOn = {}, {}
  for i = 1, count do
    local f = list[i]
    local m = f.areaMap
    local l, t, r, b
    if m then l, t, r, b = Geo.rect(m) end
    if l and not frameOn[m] and r >= ax and l <= bx and b >= ay and t <= by then
      maps[#maps + 1] = m
      frameOn[m] = f
    end
  end
  if #maps == 0 then return end
  local tol = (bx - ax) / REACH   -- (2 px)
  local found, seen = {}, {}
  local function near(m)
    local ypu = yardsPer(m)
    return ypu ~= nil and nearest(frameOn[m], wx, wy, NEARBY / ypu) ~= nil
  end
  local hit, asked = seek(plan(maps, wx, wy, near), {
    wx = wx, wy = wy, tol = tol, store = A.misses,
    frame = function(m, now)
      local f = frameOn[m]
      if now then fresh(f) end
      return f
    end,
    ask = function(f, exact)
      if exact then return ask(f, px, py, found, seen) end
      return around(function(x, y) return ask(f, x, y, found, seen) end, px, py)
    end,
    stale = function(m) frameOn[m].poiGen = nil end,
  })
  if not hit then found = guess(asked, wx, wy) end
  if not (found and #found > 0) then return end
  found.key = "a" .. keyOf(found) .. ":" .. A.version
  return A.set, found
end

-- (as a set of marks' for the map's tooltip: its tooltip, its leaving; a click, the first quest's page
-- beside the map and the arrow to it, as on the minimap; Shift+click, as on the quest list: tracked, or
-- not any more - or its link, into the chat line being typed)
A.set = {
  key = "questAreas",
  tip = function(set, items, tip)
    addLines(tip, items)
    tip:AddLine("Click: the quest's page, and the arrow to it", 0.6, 0.8, 1)
    tip:AddLine("Shift+click: track it, or stop tracking it", 0.6, 0.8, 1)
    local _, ids = keyOf(items)
    A.hover(ids)
  end,
  leave = function() A.hover(nil) end,
  click = function(set, item)
    if type(item) ~= "table" or item.id == nil then return false end
    local list = ns.QuestList
    if IsShiftKeyDown() and list and list.shiftClick then
      pcall(list.read)   -- (as the log has it now)
      local q = list.byId(item.id)
      if q then
        list.shiftClick(q)
        return true
      end
    end
    return A.openQuest(item.id) or false
  end,
}
table.insert(Hover.under, A.at)

---------------------------------------------------------------------------------------------------
-- on the minimap: the same areas, of the zones round you. A frame can't be cut round, so they're drawn
-- in thin strips across it (scroll frames: what's in one is cut to it, as on the map), each as wide as
-- the minimap's circle there (a hair wider at its outer corners, under the minimap's ring); in each
-- strip a frame of the game's for each zone round you, on that zone's place. The minimap's scale: the
-- yards it shows, as HereBeDragons places icons on it
---------------------------------------------------------------------------------------------------
local MM = { strips = {}, frames = {}, drawn = {}, slots = {}, count = 0, used = 0, misses = {} }
A.mini = MM
local STRIPS = 24
local EDGE = 3        -- px past the circle at a strip's outer corners
local EVERY = 0.25    -- s: the zones round you and their quests looked at again

function MM.on()
  local db = ns.db()
  return db and db.minimapAreas and A.mode() ~= "off" and not A.failed and Minimap ~= nil
end

-- the strips: across a round minimap, each as wide as the circle EDGE in from its outer edge; one, the
-- whole of it, on a square one (as its addon says: GetMinimapShape, as LibDBIcon reads it)
function MM.layout()
  if not MM.box then
    MM.box = through(CreateFrame("Frame", nil, Minimap))
    MM.box:SetAllPoints(Minimap)
    MM.box.gussoArea = true
  end
  local w, h = Minimap:GetWidth(), Minimap:GetHeight()
  local shape = text(call(GetMinimapShape)) or "ROUND"
  local sig = ("%.1fx%.1f%s"):format(w, h, shape)
  if sig == MM.layoutSig then return end
  MM.layoutSig = sig
  local rects = {}
  if shape == "SQUARE" then
    rects[1] = { -w / 2, -h / 2, w, h }
  else
    local r = math.min(w, h) / 2
    local hh = 2 * r / STRIPS
    for i = 1, STRIPS do
      local a, b = -r + (i - 1) * hh, -r + i * hh   -- (down from the middle)
      local far = math.max(math.abs(a), math.abs(b))
      local near = (a < 0 and b > 0) and 0 or math.min(math.abs(a), math.abs(b))
      local e = math.max(near, far - EDGE)
      local hw = math.sqrt(math.max(0, r * r - e * e))
      if hw >= 1 then rects[#rects + 1] = { -hw, a, 2 * hw, hh } end
    end
  end
  for i, rc in ipairs(rects) do
    local st = MM.strips[i]
    if not st then
      st = through(CreateFrame("ScrollFrame", nil, MM.box))
      st.child = through(CreateFrame("Frame", nil, st))
      st:SetScrollChild(st.child)
      st.gussoArea, st.child.gussoArea = true, true
      MM.strips[i] = st
      MM.frames[i], MM.drawn[i] = {}, {}
    end
    st.rect = rc
    st:ClearAllPoints()
    st:SetPoint("TOPLEFT", Minimap, "CENTER", rc[1], -rc[2])
    st:SetSize(rc[3], rc[4])
    st.child:SetSize(rc[3], rc[4])
    st:Show()
    for j in pairs(MM.drawn[i]) do MM.drawn[i][j] = nil end   -- (drawn again in its new place)
  end
  for i = #rects + 1, #MM.strips do MM.strips[i]:Hide() end
  MM.count = #rects
  MM.ax = nil
end

function MM.hide()
  if MM.used == 0 and not (MM.box and MM.box:IsShown()) then return end
  if MM.box then MM.box:Hide() end
  for i = 1, #MM.strips do
    for j, f in pairs(MM.frames[i]) do
      if MM.drawn[i][j] then
        pcall(f.DrawNone, f)
        f:Hide()
        MM.drawn[i][j] = nil
      end
    end
  end
  MM.used, MM.slots, MM.sig, MM.ax = 0, {}, nil, nil
end

-- where you are, and the minimap's scale: your zone, your place on the world, the minimap's px for a
-- world unit, how many world units it shows from its middle to its edge, and yards for a world unit
local function whereAmI()
  if plain(call(GetCVar, "rotateMinimap")) == "1" then return end   -- (it turns: an area can't)
  if plain(call(IsInInstance)) then return end
  Geo.enumerate()
  local best = num(call(C_Map.GetBestMapForUnit, "player"))
  local zone = best and Geo.zoneOf(best)
  local z = zone and Geo.zones[zone]
  if not z then return end
  local pos = call(C_Map.GetPlayerMapPosition, zone, "player")
  local x, y
  if type(pos) == "table" and pos.GetXY then x, y = call(pos.GetXY, pos) end
  x, y = num(x), num(y)
  local L, T, R, B = Geo.rect(zone)
  local yards = num(call(C_Map.GetMapWorldSize, zone))
  local radius = num(call(C_Minimap and C_Minimap.GetViewRadius))
  if not (x and y and L and yards and yards > 0 and radius and radius > 0) then return end
  local gx, gy = Geo.toWorld(zone, x, y)
  local unit = Minimap:GetWidth() / 2 / radius * yards / (R - L)
  return z, gx, gy, unit, radius * (R - L) / yards, yards / (R - L)
end

function MM.update(now)
  if not MM.on() or not Minimap:IsVisible() then return MM.hide() end
  local z, gx, gy, unit, reach, ypu = whereAmI()
  if not z then return MM.hide() end
  MM.layout()
  if not MM.box:IsShown() then MM.box:Show() end
  MM.ypu = ypu
  local mode = A.mode()
  -- (the zones round you and what to draw in each: looked at again now and then, or as something changes)
  local lit, litKey = A.lit()
  local sig = ("%s|%s|%d|%d|%.4f"):format(mode, tostring(litKey), z.id, A.version, unit)
  if sig ~= MM.sig or now >= (MM.next or 0) then
    MM.sig, MM.next = sig, now + EVERY
    local m = reach * 1.2
    local slots = {}
    for _, g in ipairs(gather(zonesIn(gx - m, gy - m, gx + m, gy + m, z.cont), lit)) do
      local ids = mode == "all" and g.all or g.lit
      if #ids > 0 then slots[#slots + 1] = { map = g.map, ids = ids, key = g.map .. ":" .. table.concat(ids, ",") } end
    end
    MM.slots = slots
    MM.ax = nil
  end
  local slots = MM.slots
  -- (each frame on its zone's place round you: again only as you move, or the minimap zooms)
  local moved = not (MM.ax == gx and MM.ay == gy and MM.au == unit)
  MM.ax, MM.ay, MM.au = gx, gy, unit
  for j, sl in ipairs(slots) do
    local l, t, r, b = Geo.rect(sl.map)
    local zx, zy, w, h = (l - gx) * unit, (t - gy) * unit, (r - l) * unit, (b - t) * unit
    -- (drawn again only as what's in it, or its size, changes: it moves with you as it is. And each time
    -- once more the next frame: a frame just made, or just sized, isn't laid out yet in its strip, and an
    -- area drawn then is drawn wrong, and answers wrong, till it's drawn again)
    local want = ("%s|%d|%.1fx%.1f"):format(sl.key, A.poi or 0, w, h)
    for i = 1, MM.count do
      local strip = MM.strips[i]
      local f = MM.frames[i][j]
      if not f then
        f = make(strip.child, MINI)
        if not f then
          A.failed = true
          return MM.hide()
        end
        MM.frames[i][j] = f
        moved = true
      end
      if moved or MM.drawn[i][j] ~= want then
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", strip.child, "TOPLEFT", zx - strip.rect[1], -(zy - strip.rect[2]))
        f:SetSize(w, h)
      end
      local was = MM.drawn[i][j]
      if was ~= want then
        pcall(f.SetMapID, f, sl.map)
        f.areaMap = sl.map
        f:Show()
        draw(f, sl.ids)
        f.fromX, f.fromY, f.fromU = gx, gy, unit
        MM.drawn[i][j] = (was == want .. "~") and want or (want .. "~")
        MM.version = (MM.version or 0) + 1
      end
    end
  end
  for j = #slots + 1, MM.used do
    for i = 1, #MM.strips do
      local f = MM.frames[i][j]
      if f and MM.drawn[i][j] then
        pcall(f.DrawNone, f)
        f:Hide()
        MM.drawn[i][j] = nil
      end
    end
  end
  MM.used = #slots
  if MM.used > 0 then MM.hook() end
end

---------------------------------------------------------------------------------------------------
-- the minimap's areas under the mouse: which quests (the game's own answer, from the frames drawn there,
-- each zone's asked with the game's quest POIs for it, as on the map; where it never answers on a zone,
-- the quest one of whose places is nearest, within NEAR yards); a click there, the first one's page
-- beside the map and the arrow to it; the mouse over one, its quests in the minimap's tooltip
---------------------------------------------------------------------------------------------------
-- the cursor on the minimap: px from its middle (up), when it's over it
local function cursorOn()
  if not (Minimap and Minimap:IsVisible() and Minimap:IsMouseOver()) then return end
  local x, y = GetCursorPosition()
  local s = Minimap:GetEffectiveScale()
  local cx, cy = Minimap:GetCenter()
  if not (x and y and cx and cy and s and s > 0) then return end
  local dx, dy = x / s - cx, y / s - cy
  local r = math.min(Minimap:GetWidth(), Minimap:GetHeight()) / 2
  if (text(call(GetMinimapShape)) or "ROUND") ~= "SQUARE" and dx * dx + dy * dy > r * r then return end
  return dx, dy
end

local function stripAt(dx, dy)
  for i = 1, MM.count do
    local rc = MM.strips[i].rect
    if dx >= rc[1] and dx <= rc[1] + rc[3] and -dy >= rc[2] and -dy <= rc[2] + rc[4] then return i end
  end
end

-- a zone's frame in a strip, as things are now: drawn again first where you've moved since it was drawn
-- (it answers for where it is now), or the game's quest POIs have changed; nothing: none drawn there
local function miniFrame(i, j)
  local f = MM.frames[i] and MM.frames[i][j]
  if not (f and MM.drawn[i] and MM.drawn[i][j]) then return end
  if f.fromX ~= MM.ax or f.fromY ~= MM.ay or f.fromU ~= MM.au or f.poiGen ~= A.poiGen then
    draw(f, MM.slots[j].ids)
    f.fromX, f.fromY, f.fromU = MM.ax, MM.ay, MM.au
  end
  return f
end

-- a zone's frames asked about a point of the minimap (px from its middle, up): the strip's there, else
-- the middle strip's (each zone's frames all in one place, drawn alike); true: any quest found
local function miniAsk(j, dx, dy, found, seen)
  local sl = MM.slots[j]
  local wx, wy = MM.ax + dx / MM.au, MM.ay - dy / MM.au
  local x, y = Geo.fromWorld(sl.map, wx, wy)
  if not (x and x >= 0 and x <= 1 and y >= 0 and y <= 1) then return end
  local here, middle = stripAt(dx, dy), stripAt(0, 0)
  for _, i in ipairs({ here or middle or 1, middle or 1 }) do
    local f = miniFrame(i, j)
    if f then
      local n = under(f, x, y, found, seen)
      if n > 0 then return true end
    end
  end
end

-- the quests at a point of the minimap: a list as the map's tooltip has it (the game's answer, at the
-- point or round it, each zone's frames asked with its quest POIs for it, as on the map; where the game
-- doesn't answer on a zone, the quest with one of its places nearest)
function MM.questsAt(dx, dy)
  if MM.used == 0 or not MM.ax then return end
  local wx, wy = MM.ax + dx / MM.au, MM.ay - dy / MM.au
  local pad = REACH / MM.au
  local maps, slotOf = {}, {}
  for j, sl in ipairs(MM.slots) do
    local l, t, r, b = Geo.rect(sl.map)
    if l and not slotOf[sl.map] and r >= wx - pad and l <= wx + pad and b >= wy - pad and t <= wy + pad then
      maps[#maps + 1] = sl.map
      slotOf[sl.map] = j
    end
  end
  if #maps == 0 then return end
  local middle = stripAt(0, 0) or 1
  local found, seen = {}, {}
  -- (a zone's frame: the middle strip's, as things are now, given; else as it is)
  local function frameOf(m, now)
    local j = slotOf[m]
    if now then return miniFrame(middle, j) or miniFrame(1, j) end
    for _, i in ipairs({ middle, 1 }) do
      local f = MM.frames[i] and MM.frames[i][j]
      if f and MM.drawn[i] and MM.drawn[i][j] then return f end
    end
  end
  local function near(m)
    local f, ypu = frameOf(m), yardsPer(m)
    return f ~= nil and ypu ~= nil and nearest(f, wx, wy, NEARBY / ypu) ~= nil
  end
  local hit, asked = seek(plan(maps, wx, wy, near), {
    wx = wx, wy = wy, tol = 2 / MM.au, store = MM.misses,
    frame = frameOf,
    ask = function(f, exact, m)
      local j = slotOf[m]
      if exact then return miniAsk(j, dx, dy, found, seen) end
      return around(function(x, y) return miniAsk(j, x, y, found, seen) end, dx, dy)
    end,
    stale = function(m)
      local j = slotOf[m]
      for i = 1, MM.count do
        local g = MM.frames[i] and MM.frames[i][j]
        if g then g.poiGen = nil end
      end
      MM.hoverKey = nil
    end,
  })
  if hit then return #found > 0 and found or nil end
  return guess(asked, wx, wy)
end

-- a quest's page beside the map (the map opened for it), and the way to it: the game's arrow
function A.openQuest(id)
  local list, Map = ns.QuestList, ns.Map
  if not (list and list.openByID and Map and Map.open) then return false end
  if not (UI.frame and UI.frame:IsShown()) then Map.open() end
  if not list.openByID(id) then return false end
  local q = list.byId(id)
  if q and not list.isNav(q) then list.navigate(q) end
  return true
end

-- what's under a frame of the mouse (the frame it's over, as the game says)
function MM.focus()
  local f
  if GetMouseFoci then
    local list = call(GetMouseFoci)
    f = type(list) == "table" and list[1] or nil
  elseif GetMouseFocus then
    f = call(GetMouseFocus)
  end
  return f
end
local function ours(f) return f == nil or f == Minimap or (type(f) == "table" and f.gussoArea) end

-- a click on the minimap, by any of the ways it comes: on an area, its quest (true); else nothing here
function MM.click(via)
  local now = GetTime()
  if now - (MM.clickedAt or -1) < 0.15 then return MM.clickedDone end   -- (one click, come more ways than one)
  MM.clickedAt, MM.clickedDone = now, false
  if not MM.on() then return false end
  local dx, dy = cursorOn()
  if not dx then return false end
  local ok, found = pcall(MM.questsAt, dx, dy)
  if ok and found then
    local ok2, done = pcall(A.openQuest, found[1].id)
    MM.clickedDone = ok2 and done and true or false
  end
  return MM.clickedDone
end

-- the quests under the mouse on the minimap, worked out again only as it moves or what's drawn changes
function MM.hovered()
  local dx, dy = cursorOn()
  if not dx or not MM.on() then return end
  -- (and as you move: what's under it moves; to a few yards)
  local key = ("%d,%d,%d,%d,%.0f,%.0f,%.2f"):format(math.floor(dx), math.floor(dy), A.version, MM.version or 0,
    (MM.ax or 0) * 20, (MM.ay or 0) * 20, MM.au or 0)
  if key ~= MM.hoverKey then
    MM.hoverKey = key
    local ok, found = pcall(MM.questsAt, dx, dy)
    MM.hoverFound = ok and found or nil
  end
  return MM.hoverFound
end

local function hint(tip)
  tip:AddLine("Click: the quest's page, and the arrow to it", 0.6, 0.8, 1)
end

-- the minimap's own ways in: its click (OnClick: where its mouse-up calls it by name, taken in there;
-- else after its mouse-up), and the ping it makes (PingLocation, called by name: an area's click takes
-- it, so it doesn't ping); its tooltip, made anew every frame the mouse is over it
-- (SetMinimapMouseover): the quests added to it
function MM.hook()
  if MM.hooked then return end
  MM.hooked = true
  local ping = Minimap.PingLocation
  if type(ping) == "function" then
    Minimap.PingLocation = function(self, ...)
      -- (a left click, the button down till now or its click just taken: an area's, no ping)
      if MM.wasDown or GetTime() - (MM.clickedAt or -1) < 0.15 then
        local ok, done = pcall(MM.click, "ping")
        if ok and done then return end
      end
      return ping(self, ...)
    end
  end
  local own = Minimap.OnClick
  if type(own) == "function" then
    Minimap.OnClick = function(self, button, ...)
      if button == nil or button == "LeftButton" then
        local ok, done = pcall(MM.click, "click")
        if ok and done then return end
      end
      return own(self, button, ...)
    end
  end
  Minimap:HookScript("OnMouseUp", function(_, button)
    if button == "LeftButton" then pcall(MM.click, "mouseup") end
  end)
  if GameTooltip and type(GameTooltip.SetMinimapMouseover) == "function" then
    hooksecurefunc(GameTooltip, "SetMinimapMouseover", function(tip)
      MM.ownTipAt = GetTime()
      local found = MM.hovered()
      if not found then return end
      local rest = unnamed(tip, found)
      if #rest > 0 then
        if tip:NumLines() > 0 then tip:AddLine(" ") end
        addLines(tip, rest)
      end
      hint(tip)
      tip:Show()
    end)
  end
end

-- every frame: a click seen as the button comes up over the minimap (where the minimap's own click
-- didn't come: a frame over it took the mouse); the tooltip shown here where the minimap shows none
function MM.watch(now)
  if not MM.hooked then return end
  local down = IsMouseButtonDown and IsMouseButtonDown("LeftButton") and true or false
  if down and not MM.wasDown then
    MM.pressOn = cursorOn() ~= nil and ours(MM.focus())
  elseif not down and MM.wasDown then
    if MM.pressOn and cursorOn() and ours(MM.focus()) then MM.click("button") end
    MM.pressOn = false
  end
  MM.wasDown = down
  -- (the tooltip: the minimap's own adds the quests while it shows one; where it shows none, ours)
  local found = (now - (MM.ownTipAt or -1) > 0.2) and ours(MM.focus()) and MM.hovered() or nil
  if found then
    local key = MM.hoverKey
    if MM.tipShown ~= key or not GameTooltip:IsShown() or GameTooltip:GetOwner() ~= Minimap then
      GameTooltip:SetOwner(Minimap, "ANCHOR_CURSOR")
      addLines(GameTooltip, found)
      hint(GameTooltip)
      GameTooltip:Show()
      MM.tipShown = key
    end
  elseif MM.tipShown then
    if GameTooltip:GetOwner() == Minimap then GameTooltip:Hide() end
    MM.tipShown = nil
  end
end

---------------------------------------------------------------------------------------------------
-- (drawn again with every move of the map, at once: drawn on the next frame they'd trail behind it; and
-- once more as it comes to rest, the frames laid out by then, as Blizzard's map draws its area after a
-- zoom: at the end of the frame)
table.insert(ns.hooks.view, function()
  A.refresh()
  A.moved = true
end)
table.insert(ns.hooks.show, function() A.dirty = true end)
table.insert(ns.hooks.hide, function()
  A.hover(nil)
  A.moved, A.settle = false, false
  clear(A.frames, 1)
  clear(A.bright, 1)
  A.shown, A.litShown = 0, 0
  A.poiRestore()   -- (the map closed: the game's quest POIs Blizzard's map's again, at once)
end)
table.insert(ns.hooks.tick, function()
  -- (and as the window moves, or the UI's scale changes: the map's place on screen with it)
  local view = UI.view
  local l, t, s = view:GetLeft(), view:GetTop(), view:GetEffectiveScale()
  if l ~= A.atL or t ~= A.atT or s ~= A.atS then
    A.atL, A.atT, A.atS = l, t, s
    A.dirty = true
  end
  if A.moved then
    A.moved, A.settle = false, true
  elseif A.settle then
    A.settle, A.dirty = false, true
  end
  local _, key = A.lit()
  if A.dirty or key ~= A.litKey then A.refresh() end
end)
table.insert(ns.hooks.setting, function(key)
  if key == "questAreas" then A.dirty = true end
  if key == "questAreas" or key == "minimapAreas" then MM.sig = nil end
end)

local ev = CreateFrame("Frame")
for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_POI_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event)
  -- (the game's word that its quest POIs changed, just as it was told to work them out for another map:
  -- that, not your quests)
  if event == "QUEST_POI_UPDATE" and GetTime() - (A.poiAt or -1) < 0.5 then return end
  if event ~= "QUEST_LOG_UPDATE" then A.poi = (A.poi or 0) + 1 end   -- (the areas themselves may change)
  A.forget()
end)

-- (the minimap's, every frame: it moves with you; after login, where the map knows the world. And the
-- game's quest POIs Blizzard's map's again, once nothing has asked for another map's a while)
table.insert(ns.hooks.login, function()
  local db = ns.db()
  if db then
    db.areasLog, db.areasDiag, db.areasMapLog = nil, nil, nil   -- (notes older versions kept: gone)
  end
  local ticker = CreateFrame("Frame")
  ticker:SetScript("OnUpdate", function()
    local now = GetTime()
    local ok, err = pcall(MM.update, now)
    if ok then ok, err = pcall(MM.watch, now) end
    if not ok then
      MM.failed = (MM.failed or 0) + 1
      if MM.failed <= 1 then geterrorhandler()(err) end
      pcall(MM.hide)
    end
    if A.poiOwn and now - (A.poiUsed or 0) > HOLD then
      ok, err = pcall(A.poiRestore)
      if not ok then
        A.poiOwn = nil
        geterrorhandler()(err)
      end
    end
  end)
end)
