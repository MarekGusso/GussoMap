-- Gusso Map: a dungeon's own map, over the world map: a click on its entrance, or the map opened
-- inside a dungeon or raid (on the floor you're on, as you go from one floor to the next). Blizzard's
-- map of each floor (OpenMapData\DungeonMaps.lua), the bosses where they are (DungeonBosses.lua), and
-- a card beside it:
--   Bossovia: in order, the ones killed in this run checked, the next one lit; a click turns to its
--     floor and opens what it drops
--   Questy: the dungeon's quests: the ones in your log (how far along), the ones you can take, the
--     ones done; a click opens a quest's page over the card (as in the quest list: tracking, the
--     arrow, sharing, abandoning; for one you haven't got, where it's taken and the way there)
-- Bosses, drops and quests come from DungeonJournal (Exehn's, /dj) where it's installed (it knows
-- Forever's own dungeons and bosses); else bosses from the game's tables and quests from Questie.
-- Forever's own dungeons (Blackmaw Hold, the Drowned City, ...) have no map in the game: theirs is the
-- journal's (its pictures, read from its own folder, never copied here; its bosses where it has them,
-- the way in, the ways between the floors), only with the journal installed. Its raids (Hyjal Summit, The
-- Barrow Deeps): maps of their own, drawn for Gusso Map (RaidMaps.lua), their places named on them.
-- Inside, where you are on it (Locate.lua: the game tells addons nothing of it there, so it's measured
-- by the game's navigation to flight masters while the map is open): your arrow on the floor you're on,
-- the map following you from floor to floor (turned by hand, it stays a while). The floor you're on is
-- marked also by the game's names for the place you're in (DungeonFrames.lua). Forever's own dungeons:
-- a map of the game's own minimap tiles where they lie in the dungeon (DungeonTiles.lua), you on it, the
-- rooms above you left out; the journal's pictures of the floors beside it. The journal's way in and
-- bosses also on our floors that aren't its pictures (D.borrow): the game's maps that are (the same
-- picture), else where they lie in the world (by the journal's own reckoning of its pictures, turned
-- round). The wheel zooms (Shift+wheel or the arrows: the floors), a drag moves it; right-click or
-- "< Back" goes back to the world.

local _, ns = ...
local Geo, UI, Map, Marks, Hover = ns.Geo, ns.UI, ns.Map, ns.Marks, ns.Hover
local plain, call, clamp, sound = ns.plain, ns.call, ns.clamp, ns.sound

ns.DEFAULTS.dungeonInside = true
ns.DEFAULTS.dungeonLocate = true
ns.DEFAULTS.dungeonFollow = true
ns.DEFAULTS.dungeonTab = "bosses"

local D = { rows = {}, pins = {}, spots = {}, expanded = {} }
ns.Dungeon = D

local CARD_W = 250
local PIC_W, PIC_H = 1002, 668        -- a floor's picture: 4 x 3 tiles of 256, this much of them
local RUN_GAP = 30 * 60               -- out of the dungeon this long: the next time in is a new run
local FOLLOW_AFTER = 20               -- seconds a floor turned to by hand stays, before the map follows you again
local ZOOM_STEP, ZOOM_MAX = 1.35, 6   -- the wheel's step, and how far in
local PAN_AFTER = 6                   -- seconds the map stays where you dragged it, before it follows you again
-- the floor a wing opens on (a wing is an instance of its own in the group finder)
local WING_FLOORS = {
  ["Dire Maul - East"] = "Warpwood Quarter", ["Dire Maul - West"] = "Capital Gardens", ["Dire Maul - North"] = "Gordok Commons",
  ["Scarlet Monastery - Graveyard"] = "Graveyard", ["Scarlet Monastery - Library"] = "Library",
  ["Scarlet Monastery - Armory"] = "Armory", ["Scarlet Monastery - Cathedral"] = "Cathedral",
}
-- a floor of the game's maps its tables haven't (DungeonFrames.lua: false), where we know it: drawn in the
-- box of the world another floor of the dungeon is - Blackrock Spire's seventh, Upper's top (its picture
-- has the rooms where the servers have the bosses at the top: Goraluk, Rend, the Beast, Drakkisath), as
-- its other six. { [instance] = { [floor] = { the floor whose box, its name } } }
local SAME_BOX = { [229] = { [7] = { 6, "Upper Blackrock Spire" } } }
for id, set in pairs(SAME_BOX) do
  local frames, maps = ns.DungeonFrames and ns.DungeonFrames[id], ns.MapDungeonMaps and ns.MapDungeonMaps[id]
  for i, s in pairs(frames and set or {}) do
    local from = frames[s[1]]
    if frames[i] == false and type(from) == "table" then frames[i] = { from[1], from[2], from[3], from[4], names = {} } end
    if maps and type(maps[i]) == "table" and not maps[i].name then maps[i].name = s[2] end
  end
end

local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local RACE_BIT = { Human = 1, Orc = 2, Dwarf = 4, NightElf = 8, Scourge = 16, Tauren = 32, Gnome = 64, Troll = 128 }

-- "The Stockade", "Dire Maul - East" / "Dire Maul: East": one spelling
local function plainName(s)
  s = type(s) == "string" and s:lower() or ""
  s = s:gsub("^the ", ""):gsub("%s*[%-:]%s*", ": ")
  return s
end

local function questColor(level)
  if level and level > 0 and GetQuestDifficultyColor then
    local c = call(GetQuestDifficultyColor, level)
    if type(c) == "table" and c.r then return c.r, c.g, c.b end
  end
  return 1, 0.82, 0
end

local function qualityHex(q)
  local c = type(ITEM_QUALITY_COLORS) == "table" and q and ITEM_QUALITY_COLORS[q]
  return type(c) == "table" and type(c.hex) == "string" and c.hex or "|cffffffff"
end

---------------------------------------------------------------------------------------------------
-- DungeonJournal's pages (its names, matched to ours loosely, as OpenMap does)
---------------------------------------------------------------------------------------------------
local DJ = {}
D.DJ = DJ
local DJ_ALIAS = { ["stormwind stockade"] = { "stockade" }, ["stratholme"] = { "stratholme: living", "stratholme: undead" } }
-- (its maps of another to borrow from as well: Blackrock Spire's two halves have one way in, on Upper's map)
local DJ_MAP_ALIAS = { ["lower blackrock spire"] = { "upper blackrock spire" } }

function DJ.get()
  local dj = rawget(_G, "ForeverDungeonJournal_NS")
  if type(dj) == "table" and type(dj.DB) == "table" then return dj end
end

-- the names an instance goes by (ours, and the journal's for it)
local function wanted(inst)
  local want = plainName(inst[2])
  local names = { [want] = true }
  for _, a in ipairs(DJ_ALIAS[want] or {}) do names[a] = true end
  return want, names
end

-- is the journal's dungeon (its name, or one it's searched by) this one
local function isNamed(dj, key, want, names)
  if type(key) ~= "string" then return false end
  if names[plainName(key)] then return true end
  local aliases = type(dj.DUNGEON_SEARCH_ALIASES) == "table" and dj.DUNGEON_SEARCH_ALIASES[key]
  for _, a in ipairs(type(aliases) == "table" and aliases or {}) do
    if plainName(a) == want then return true end
  end
  return false
end

-- the journal's pages for an instance: { { key, page }, ... }
function DJ.pages(inst)
  local dj = DJ.get()
  if not dj then return {} end
  local want, names = wanted(inst)
  local out = {}
  for key, page in pairs(dj.DB) do
    if type(page) == "table" and not page.previewOnly and isNamed(dj, key, want, names) then
      out[#out + 1] = { key = key, page = page }
    end
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

-- the journal's word on which of an instance's wings you're in, where they share one instance (Blackrock
-- Spire's two halves: by the door you came in by, the rooms you've been in, who's been killed): its name
-- for the wing; nil: it has none
function DJ.wingHere(id)
  local dj = DJ.get()
  if not dj then return end
  for _, name in ipairs({ "InstanceWing", "RunLogSpireSide" }) do
    local fn = dj[name]
    if type(fn) == "function" then
      local ok, w = pcall(fn, id)
      if ok and type(w) == "string" and w ~= "" then return w end
    end
  end
end

-- its map of a dungeon (one, else none): { floors = { { texture, texRight, texBottom, label } }, bosses =
-- { { name, floor, x, y } }, entrance, transitions, turnins }; x, y on the picture, 0..1
function DJ.map(inst)
  local dj = DJ.get()
  local maps = dj and type(dj.DUNGEON_MAPS) == "table" and dj.DUNGEON_MAPS
  if not maps then return end
  local want, names = wanted(inst)
  local found, n, at = nil, 0, nil
  for key, m in pairs(maps) do
    if type(m) == "table" and isNamed(dj, key, want, names) then found, n, at = m, n + 1, key end
  end
  if n == 1 then return found, at end
end

-- all its maps of a dungeon (a dungeon of several wings may have one a wing, as Stratholme): { { m, key } }
function DJ.maps(inst)
  local dj = DJ.get()
  local maps = dj and type(dj.DUNGEON_MAPS) == "table" and dj.DUNGEON_MAPS
  local out = {}
  if not maps then return out end
  local want, names = wanted(inst)
  for _, a in ipairs(DJ_MAP_ALIAS[want] or {}) do names[a] = true end
  for key, m in pairs(maps) do
    if type(m) == "table" and isNamed(dj, key, want, names) then out[#out + 1] = { m, key } end
  end
  table.sort(out, function(a, b) return a[2] < b[2] end)
  return out
end

-- where the journal puts a point of the world on its picture of a floor (key: the floor's uiMapID, else
-- "its name|floor"; u, v: 0..1 across, down) - its own reckoning, where it has one; nil where not
function DJ.onMap(key, x, y, z)
  local dj = DJ.get()
  local fn = dj and dj.DungeonPosOnMap
  if type(fn) ~= "function" then return end
  local ok, u, v = pcall(fn, key, x, y, z)
  if ok and type(u) == "number" and type(v) == "number" and u == u and v == v then return u, v end
end

-- (three equations, three unknowns: A row by row; nil where they've no one answer)
local function solve3(A, b)
  local M = {}
  for i = 1, 3 do M[i] = { A[i * 3 - 2], A[i * 3 - 1], A[i * 3], b[i] } end
  for c = 1, 3 do
    local piv = c
    for r = c + 1, 3 do if math.abs(M[r][c]) > math.abs(M[piv][c]) then piv = r end end
    if math.abs(M[piv][c]) < 1e-12 then return end
    M[c], M[piv] = M[piv], M[c]
    for r = 1, 3 do
      if r ~= c then
        local f = M[r][c] / M[c][c]
        for k = c, 4 do M[r][k] = M[r][k] - f * M[c][k] end
      end
    end
  end
  return { M[1][4] / M[1][1], M[2][4] / M[2][2], M[3][4] / M[3][3] }
end

-- the other way: the point of the world at u, v of its picture - its reckoning fitted (affine) over the
-- box of the world given, turned round, then put right by a few of Newton's steps on it (it bends near
-- some places). nil: it has none for this picture, or none that close
function DJ.toWorld(key, u, v, box, z)
  local pts = {}
  for i = 0, 2 do
    for j = 0, 2 do
      local x = box[1] + (box[3] - box[1]) * (0.15 + 0.35 * i)
      local y = box[2] + (box[4] - box[2]) * (0.15 + 0.35 * j)
      local pu, pv = DJ.onMap(key, x, y, z)
      if pu then pts[#pts + 1] = { x, y, pu, pv } end
    end
  end
  if #pts < 3 then return end
  local function fit(col)
    local A, b = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }, { 0, 0, 0 }
    for _, p in ipairs(pts) do
      local r = { 1, p[1], p[2] }
      for a = 1, 3 do
        b[a] = b[a] + r[a] * p[col]
        for c = 1, 3 do A[(a - 1) * 3 + c] = A[(a - 1) * 3 + c] + r[a] * r[c] end
      end
    end
    return solve3(A, b)
  end
  local cu, cv = fit(3), fit(4)
  if not (cu and cv) then return end
  local det = cu[2] * cv[3] - cu[3] * cv[2]
  if math.abs(det) < 1e-12 then return end
  local du, dv = u - cu[1], v - cv[1]
  local x, y = (du * cv[3] - dv * cu[3]) / det, (cu[2] * dv - cv[2] * du) / det
  for _ = 1, 5 do
    local pu, pv = DJ.onMap(key, x, y, z)
    if not pu then return end
    local eu, ev = u - pu, v - pv
    if math.abs(eu) + math.abs(ev) < 1e-6 then break end
    local ux, vx = DJ.onMap(key, x + 1, y, z)
    local uy, vy = DJ.onMap(key, x, y + 1, z)
    if not (ux and uy) then break end
    local a, b, c, d = ux - pu, uy - pu, vx - pv, vy - pv
    local dt = a * d - b * c
    if math.abs(dt) < 1e-12 then break end
    x, y = x + (eu * d - ev * b) / dt, y + (a * ev - c * eu) / dt
  end
  local pu, pv = DJ.onMap(key, x, y, z)
  if not pu or math.abs(pu - u) + math.abs(pv - v) > 0.004 then return end
  return x, y
end

-- its text for one of its keys, in the game's language (nil when it hasn't any)
function DJ.text(key, ...)
  local dj = DJ.get()
  if not (type(key) == "string" and dj and type(dj.L) == "function") then return end
  local ok, s = pcall(dj.L, key, ...)
  if ok and type(s) == "string" and s ~= "" and s ~= key then return s end
end

-- where its map has the bosses: { [name] = { floor, x, y } }
function DJ.where(m)
  local out = {}
  for _, b in ipairs(type(m.bosses) == "table" and m.bosses or {}) do
    if type(b) == "table" and type(b.name) == "string" and tonumber(b.x) and tonumber(b.y) and not b.quest then
      out[b.name] = { tonumber(b.floor) or 1, tonumber(b.x), tonumber(b.y) }
    end
  end
  return out
end

-- which side of its mark a label goes: the journal's (labelPos), else the way its arrow points (angle:
-- 0 right, 90 up)
local function sideOf(e)
  if e.labelPos == "top" or e.labelPos == "bottom" then return e.labelPos end
  local a = (tonumber(e.angle) or 0) % 360
  if a < 45 or a >= 315 then return "right" elseif a < 135 then return "top" elseif a < 225 then return "left" end
  return "bottom"
end

-- its map's other marks: the way in, the ways to the other floors (a click: that floor), who gives
-- quests inside, the quests' targets: { floor, x, y, kind, label, side, tip, tip2, to, color }
function DJ.spots(m, floors)
  local out = {}
  local function add(t, s)
    if type(t) == "table" and tonumber(t.x) and tonumber(t.y) then
      s.floor, s.x, s.y = tonumber(t.floor) or 1, tonumber(t.x), tonumber(t.y)
      out[#out + 1] = s
    end
  end
  local e = m.entrance
  if type(e) == "table" then add(e, { kind = "in", label = "Entrance", side = sideOf(e), tip = "The way in" }) end
  for _, tr in ipairs(type(m.transitions) == "table" and m.transitions or {}) do
    local to = type(tr) == "table" and tonumber(tr.to)
    local dest = to and floors[to]
    if dest or (type(tr) == "table" and tr.note) then
      local where = dest and (dest.name or ("Floor " .. to))
      local own = DJ.text(tr.tipKey, to) or (tr.note and DJ.text(tr.labelKey))
      local tip = own or (where and ("To: " .. where))
      if tip then
        add(tr, { kind = "to", to = dest and to or nil, side = "top", color = type(tr.color) == "table" and tr.color or nil,
          label = not (tr.note or tr.tipKey) and (DJ.text(tr.labelKey, to) or ("> " .. where)) or nil,
          tip = tip, tip2 = own and where and ("To: " .. where) or nil })
      end
    end
  end
  for _, t in ipairs(type(m.turnins) == "table" and m.turnins or {}) do
    if type(t) == "table" and type(t.npc) == "string" then add(t, { kind = "npc", tip = t.npc, tip2 = "Quests here" }) end
  end
  for _, b in ipairs(type(m.bosses) == "table" and m.bosses or {}) do
    if type(b) == "table" and type(b.name) == "string" and b.quest then add(b, { kind = "mob", tip = b.name, tip2 = "Quest target" }) end
  end
  return out
end

-- a dungeon's floors: the game's map of it (OpenMapData\DungeonMaps.lua: 12 tiles each); else the
-- journal's, a picture each, { name, pic, r, b } (the list's .dj: the journal's map), and after them a
-- map of the game's minimap tiles for each part of the dungeon, { name, part, tm } (DungeonTiles.lua;
-- the list's .tiled: the first of them, .frames: where each floor lies). (nil: none)
-- Before all of them: the ones drawn for Gusso Map (RaidMaps.lua: Forever's raids), { name, pic, r, b, names,
-- title, subs, aka } (the list's .own: the raid's entry there, .frames: where each floor lies)
local djFloors, tiledOnly, drawn = {}, {}, {}
local PIC_B = 1365 / 2048             -- how far down its texture a floor drawn for us goes
function D.floorsFor(inst)
  local rm = ns.RaidMaps and ns.RaidMaps[inst[1]]
  if rm then
    local floors = drawn[rm]
    if not floors then
      floors = { own = rm, frames = { find = rm.find } }
      for i, f in ipairs(rm.floors) do
        floors[i] = { name = f[1], pic = ns.MEDIA .. "Raids\\" .. f[2], r = 1, b = PIC_B, names = f.names, title = f.title, subs = f.subs, aka = f.aka }
        floors.frames[i] = { f[3], f[4], f[5], f[6] }
      end
      drawn[rm] = floors
    end
    return floors
  end
  local own = ns.MapDungeonMaps and ns.MapDungeonMaps[inst[1]]
  if own and #own > 0 then return own end
  local m = DJ.map(inst)
  local ok = m and type(m.floors) == "table" and #m.floors > 0
  for _, fl in ipairs(ok and m.floors or {}) do
    if type(fl) ~= "table" or type(fl.texture) ~= "string" then ok = false end   -- (its pictures only)
  end
  local tm = ns.DungeonTiles and ns.DungeonTiles[inst[1]]
  if not (ok or tm) then return end
  local cache, key = ok and djFloors or tiledOnly, ok and m or inst[1]
  if cache[key] then return cache[key] end
  local floors = {}
  if ok then
    floors.dj = m
    for i, fl in ipairs(m.floors) do
      floors[i] = { name = type(fl.label) == "string" and fl.label or nil, pic = fl.texture,
        r = tonumber(fl.texRight) or 1, b = tonumber(fl.texBottom) or 1 }
    end
  end
  if tm then
    floors.tiled, floors.frames = #floors + 1, {}
    for i = 1, #floors do floors.frames[i] = false end
    for _, a in ipairs(tm.a) do
      floors[#floors + 1] = { name = a[7] and ("Map, " .. a[7]) or "Map", part = a, tm = tm }
      floors.frames[#floors] = { a[1], a[2], a[3], a[4] }
    end
  end
  cache[key] = floors
  return floors
end

-- its own window at the dungeon's page
function DJ.open(key)
  local dj = DJ.get()
  if not (dj and type(dj.OpenBossPage) == "function") then return false end
  local frame, toggle = rawget(_G, "ForeverDungeonJournalFrame"), rawget(_G, "ForeverDungeonJournal_Toggle")
  if not (frame and frame:IsShown()) and type(toggle) == "function" then pcall(toggle) end
  return (pcall(dj.OpenBossPage, key))
end

---------------------------------------------------------------------------------------------------
-- Questie's quests in each dungeon (when the journal hasn't it): its quests by zone (zoneOrSort, a
-- dungeon's area), read once, a few hundred a frame
---------------------------------------------------------------------------------------------------
local QI = {}

function QI.build(done)
  if QI.byArea or QI.building then return end
  local QDB = ns.Places and ns.Places.questie()
  if not (QDB and QDB.QuestPointers and QDB.QueryQuestSingle) then return end
  QI.building = true
  local ids = {}
  for id in pairs(QDB.QuestPointers) do ids[#ids + 1] = id end
  local byArea, i = {}, 0
  local function step()
    local ok, err = pcall(function()
      for _ = 1, 500 do
        i = i + 1
        local id = ids[i]
        if not id then return end
        local z = QDB.QueryQuestSingle(id, "zoneOrSort")
        if type(z) == "number" and z > 0 then
          local list = byArea[z]
          if not list then
            list = {}
            byArea[z] = list
          end
          list[#list + 1] = id
        end
      end
    end)
    if not ok then
      QI.building = false
      geterrorhandler()(err)
      return
    end
    if ids[i] then
      C_Timer.After(0, step)
    else
      QI.byArea, QI.building = byArea, false
      done()
    end
  end
  step()
end

local function hasBit(mask, b) return math.floor(mask / b) % 2 == 1 end

local function questState(id)
  local done = plain(call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, id)) == true
  local inLog = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and call(C_QuestLog.GetLogIndexForQuestID, id) ~= nil or false
  return done, inLog
end

-- an instance's quests for you: { id, name, level, done, inLog }, by level
function QI.forInstance(inst)
  local QDB, ZoneDB = ns.Places.questie()
  if not (QDB and ZoneDB and QI.byArea) then return end
  local areas = {}
  local area = ZoneDB.instanceIdToAreaId and ZoneDB.instanceIdToAreaId[inst[1]]
  if area then
    areas[#areas + 1] = area
    local d = ZoneDB.GetDungeons and call(ZoneDB.GetDungeons, ZoneDB)
    local entry = type(d) == "table" and d[area]
    for _, alt in ipairs(type(entry) == "table" and type(entry[2]) == "table" and entry[2] or {}) do areas[#areas + 1] = alt end
  end
  local _, race = UnitRace("player")
  local myBit = RACE_BIT[plain(race) or ""]
  local out = {}
  for _, a in ipairs(areas) do
    for _, id in ipairs(QI.byArea[a] or {}) do
      local races = QDB.QueryQuestSingle(id, "requiredRaces")
      if not (myBit and type(races) == "number" and races > 0 and not hasBit(races, myBit)) then
        local name = QDB.QueryQuestSingle(id, "name")
        if type(name) == "string" then
          local done, inLog = questState(id)
          out[#out + 1] = { id = id, name = name, level = tonumber(QDB.QueryQuestSingle(id, "questLevel")) or 0, done = done, inLog = inLog }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.level ~= b.level then return a.level < b.level end
    return a.name < b.name
  end)
  return out
end

-- the journal's quests for your faction
local function journalQuests(pages)
  local faction = plain(call(UnitFactionGroup, "player"))
  local out, seen = {}, {}
  for _, pg in ipairs(pages) do
    for _, q in ipairs(type(pg.page.quests) == "table" and pg.page.quests or {}) do
      if type(q) == "table" and type(q.name) == "string" and (not q.faction or q.faction == "Both" or q.faction == faction)
        and not seen[q.id or q.name] then
        seen[q.id or q.name] = true
        local done, inLog = false, false
        if type(q.id) == "number" then done, inLog = questState(q.id) end
        out[#out + 1] = { id = q.id, name = q.name, level = tonumber(q.level) or 0, done = done, inLog = inLog, j = q }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.level ~= b.level then return a.level < b.level end
    return a.name < b.name
  end)
  return out
end

---------------------------------------------------------------------------------------------------
-- where you are: the dungeon, its floor; the bosses killed this run (the game's encounter events)
---------------------------------------------------------------------------------------------------
function D.instanceID()
  local inside, kind = IsInInstance()
  if not plain(inside) then return end
  kind = plain(kind)
  if kind ~= "party" and kind ~= "raid" then return end
  local id = plain(select(8, GetInstanceInfo()))
  return type(id) == "number" and id or nil
end

local function same(a, b) return type(a) == "string" and type(b) == "string" and a:lower() == b:lower() end

-- the game's names for the places on each floor (DungeonFrames.lua, and the floor's own): name -> { floor
-- = true }, a name every floor has left out (it says nothing of which)
local nameIndex = {}
local function namesOf(key, floors)
  local idx = nameIndex[key]
  if idx then return idx end
  idx = {}
  local frames = ns.DungeonFrames and ns.DungeonFrames[key]
  local function add(name, i)
    if type(name) ~= "string" or name == "" then return end
    name = plainName(name)
    idx[name] = idx[name] or {}
    idx[name][i] = true
  end
  for i, fl in ipairs(floors or {}) do
    -- (a floor drawn for us: the names only it has - its own may be a place's on another floor too)
    if fl.subs then
      for _, n in ipairs(fl.subs) do add(n, i) end
    elseif not floors.own then
      add(fl.name, i)
    end
    local fr = frames and frames[i]
    for _, n in ipairs(fr and fr.names or {}) do add(n, i) end
  end
  for name, set in pairs(idx) do
    local n = 0
    for _ in pairs(set) do n = n + 1 end
    if n >= #(floors or {}) and n > 1 then idx[name] = nil end
  end
  nameIndex[key] = idx
  return idx
end

-- the floors the game's name for where you are points to (the place, the minimap's): { floor = true }. Not
-- the instance's own name (the minimap's where a place has none: Blackrock Spire's one floor of six has a
-- room named so)
local function namedFloors(key, floors)
  local idx, out = namesOf(key, floors), {}
  local inst = plain((call(GetInstanceInfo)))
  local said = { plain(call(GetSubZoneText)), plain(call(GetMinimapZoneText)) }
  for k = 1, 2 do
    local n = said[k]
    local set = type(n) == "string" and n ~= "" and not same(n, inst) and idx[plainName(n)]
    for i in pairs(set or {}) do out[i] = true end
  end
  return out
end

-- a wing's own floors, where the dungeon's maps have floors a wing's (Upper Blackrock Spire's: its top):
-- { [floor] = true }, and how many; nil: none
local function ownFloors(floors, wing)
  local own, n = nil, 0
  for i, fl in ipairs(wing and floors or {}) do
    if fl.wing == wing then
      own, n = own or {}, n + 1
      own[i] = true
    end
  end
  return own, n
end

-- the floor you're on: by the name of the map you're on, or of the place (and the places on each floor,
-- DungeonFrames.lua), or its place among the game's floors. wing: the wing you're in - in one with floors
-- of its own, one of those (its only one, where nothing says which)
-- (followed all the time, that's known already: D.trk)
local trk = { at = 0, seen = -10 }
D.trk = trk
function D.hereFloor(floors, key, wing)
  if not floors then return end
  local own, nOwn = ownFloors(floors, wing)
  if trk.key == key and trk.floors == floors and trk.idx and GetTime() - trk.seen < 3 and (not own or own[trk.idx]) then return trk.idx end
  if floors.tiled then return floors.tiled end
  local i = D.namedFloor(floors, key)
  if not own or (i and own[i]) then return i end
  if nOwn == 1 then
    for j in pairs(own) do return j end
  end
end

function D.namedFloor(floors, key)
  local best = plain(call(C_Map.GetBestMapForUnit, "player"))
  local names, members, order = {}, nil, nil
  if best then
    local group = C_Map.GetMapGroupID and plain(call(C_Map.GetMapGroupID, best))
    members = group and call(C_Map.GetMapGroupMembersInfo, group)
    for i, m in ipairs(type(members) == "table" and members or {}) do
      if type(m) == "table" and plain(m.mapID) == best then
        names[#names + 1] = plain(m.name)
        order = i
      end
    end
    local info = Geo.info(best)
    if info then names[#names + 1] = plain(info.name) end
  end
  names[#names + 1] = plain(call(GetSubZoneText))
  names[#names + 1] = plain(call(GetMinimapZoneText))
  for _, n in ipairs(names) do
    for i, fl in ipairs(floors) do
      if not floors.own and same(fl.name, n) then return i end
    end
  end
  if key and not floors.dj then
    local only
    for i in pairs(namedFloors(key, floors)) do
      if only then only = false break end
      only = i
    end
    if only then return only end
  end
  -- (the journal's floors aren't the game's: by name only)
  if order and not floors.dj and not floors.own and type(members) == "table" and #members == #floors then return order end
end

-- the dungeon you're in: its entry (the wing, where it has wings), the floor you're on, its ID
local tiledOnlyInst = {}
function D.here()
  local id = D.instanceID()
  if not id then return end
  local list = {}
  for _, e in ipairs(ns.MapPlaces and ns.MapPlaces.instances or {}) do
    for _, inst in ipairs(e[4]) do
      if inst[1] == id then list[#list + 1] = inst end
    end
  end
  -- (one of Forever's own the places' list hasn't yet - a raid out after it: its map of tiles has it)
  local tm = #list == 0 and ns.DungeonTiles and ns.DungeonTiles[id]
  if tm and type(tm.n) == "string" then
    tiledOnlyInst[id] = tiledOnlyInst[id] or { id, tm.n, tm.raid == true }
    list[1] = tiledOnlyInst[id]
  end
  if #list == 0 then return end
  local inst = list[1]
  local floors = D.floorsFor(inst)
  local idx = D.hereFloor(floors, inst[1])
  local fl = idx and floors[idx]
  -- (one of the wings sharing the instance: the journal's word on which, else the floor's - Upper
  -- Blackrock Spire's first rooms are on floors of Lower's)
  local told, picked = #list > 1 and DJ.wingHere(id), false
  for _, c in ipairs(told and list or {}) do
    if plainName(c[2]) == plainName(told) then inst, picked = c, true end
  end
  if fl and #list > 1 and not picked then
    for _, c in ipairs(list) do
      if fl.wing == c[2] or WING_FLOORS[c[2]] == fl.name then inst = c end
    end
  end
  if #list > 1 then idx = D.hereFloor(floors, id, inst[2]) end
  return inst, idx, id
end

-- this run's kills (kept over a reload, a death and a run back; a new run once you've been out a while)
function D.track()
  local db = ns.db()
  if not db then return end
  local id = D.instanceID()
  local r = db.run
  if id then
    if type(r) ~= "table" or r.id ~= id or (r.left and time() - r.left > RUN_GAP) then
      db.run = { id = id, killed = {} }
    else
      r.left = nil
    end
  elseif type(r) == "table" and not r.left then
    r.left = time()
  end
end

function D.kill(name, encounterID)
  local db = ns.db()
  local id = D.instanceID()
  if not (db and id) then return end
  D.track()
  local killed = db.run.killed
  if type(name) == "string" then killed[plainName(name)] = true end
  local dj = DJ.get()
  local e = dj and type(dj.RUNLOG_ENCOUNTERS) == "table" and encounterID and dj.RUNLOG_ENCOUNTERS[encounterID]
  if type(e) == "table" and type(e[2]) == "string" then killed[plainName(e[2])] = true end
  if D.frame and D.frame:IsShown() then
    D.layout()
    D.card_()
  end
end

-- killed in this run (only in the dungeon you're in)
function D.isKilled(boss)
  local db = ns.db()
  local r = db and db.run
  if not (D.inside and type(r) == "table" and r.id == D.inside and type(r.killed) == "table") then return false end
  if r.killed[plainName(boss.name)] then return true end
  for _, a in ipairs(type(boss.aliases) == "table" and boss.aliases or {}) do
    if r.killed[plainName(a)] then return true end
  end
  if type(boss.kids) ~= "table" or #boss.kids == 0 then return false end
  for _, k in ipairs(boss.kids) do
    if not r.killed[plainName(k)] then return false end
  end
  return true
end

---------------------------------------------------------------------------------------------------
-- the view
---------------------------------------------------------------------------------------------------
local function arrow(parent, dir)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(26, 26)
  b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Up")
  b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Down")
  b:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. dir .. "Page-Disabled")
  b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  return b
end

local function textButton(parent, label, font)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(20)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(b)
  hl:SetColorTexture(1, 0.82, 0.3, 0.12)
  b.text = b:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
  b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.text:SetText(label)
  b:SetWidth((b.text:GetStringWidth() or 40) + 14)
  return b
end

function D.build()
  if D.frame then return end
  local f = CreateFrame("Frame", nil, UI.frame)
  f:SetAllPoints(UI.view)
  f:SetFrameLevel(UI.over:GetFrameLevel() + 62)   -- (over the map and every marker on it)
  f:EnableMouse(true)
  f:EnableMouseWheel(true)
  f:Hide()
  D.frame = f
  local bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  bg:SetAllPoints(f)
  bg:SetColorTexture(0.05, 0.047, 0.043, 0.985)
  f:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" then D.close() end
  end)
  f:SetScript("OnMouseWheel", function(_, delta) D.turn(-delta) end)

  -- the map's area, and the floor's picture in it
  local area = CreateFrame("Frame", nil, f)
  area:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -40)
  area:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -CARD_W - 20, 10)
  D.area = area
  local art = CreateFrame("Frame", nil, area)
  art:SetSize(PIC_W, PIC_H)
  D.art = art
  local shade = art:CreateTexture(nil, "BACKGROUND")
  shade:SetPoint("TOPLEFT", art, "TOPLEFT", -3, 3)
  shade:SetPoint("BOTTOMRIGHT", art, "BOTTOMRIGHT", 3, -3)
  shade:SetColorTexture(0, 0, 0, 0.55)
  D.tiles = {}
  for i = 1, 12 do D.tiles[i] = art:CreateTexture(nil, "ARTWORK") end
  D.pic = art:CreateTexture(nil, "ARTWORK")   -- (the journal's picture of a floor)
  D.pic:SetAllPoints(art)
  D.pic:Hide()
  D.tt = {}   -- (a map of the game's minimap tiles: its tiles)
  D.none = area:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  D.none:SetPoint("CENTER", area, "CENTER", 0, 0)
  D.none:SetWidth(360)
  area:SetScript("OnSizeChanged", function() if f:IsShown() then D.layout() end end)
  -- the wheel zooms (round the cursor; with Shift it turns the floors), a drag moves it, right-click: back
  area:SetClipsChildren(true)
  area:EnableMouse(true)
  area:EnableMouseWheel(true)
  area:SetScript("OnMouseWheel", function(_, delta)
    if IsShiftKeyDown() then return D.turn(-delta) end
    D.zoomAt(delta)
  end)
  area:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" then return end
    local x, y = GetCursorPosition()
    D.drag = { x = x, y = y, px = D.panX or 0, py = D.panY or 0 }
  end)
  area:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" then return D.close() end
    D.drag = nil
  end)
  D.credit = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  D.credit:SetPoint("BOTTOMRIGHT", area, "TOPRIGHT", 0, 12)
  D.credit:SetText("Map: DungeonJournal")
  D.credit:Hide()

  -- back, the floors
  local back = textButton(f, "< Back")
  back:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -9)
  back:SetScript("OnClick", function() D.close() end)
  local prev, nxt = arrow(f, "Prev"), arrow(f, "Next")
  prev:SetPoint("LEFT", back, "RIGHT", 14, 0)
  local floor = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  floor:SetPoint("LEFT", prev, "RIGHT", 6, 0)
  nxt:SetPoint("LEFT", floor, "RIGHT", 6, 0)
  prev:SetScript("OnClick", function() D.turn(-1) end)
  nxt:SetScript("OnClick", function() D.turn(1) end)
  D.prev, D.next, D.floorText = prev, nxt, floor
  -- how finding you goes, or the floor you're on when another's shown (a click: to it)
  local where = CreateFrame("Button", nil, f)
  where:SetHeight(18)
  where:SetPoint("LEFT", nxt, "RIGHT", 16, 0)
  where.text = where:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  where.text:SetPoint("LEFT", where, "LEFT", 0, 0)
  where:SetScript("OnClick", function()
    if D.youIdx then
      D.manualAt = nil
      D.show(D.youIdx)
      sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
    end
  end)
  D.where = where
  -- you on the floor: the arrow, a dot while which way you face isn't known yet, a ping as you're found
  local you = CreateFrame("Frame", nil, art)
  you:SetSize(1, 1)
  you:SetFrameLevel(art:GetFrameLevel() + 20)
  you:Hide()
  you.arrow = you:CreateTexture(nil, "OVERLAY", nil, 3)
  you.arrow:SetTexture(ns.MEDIA .. "Player")
  you.arrow:SetSize(30, 30)
  you.arrow:SetPoint("CENTER", you, "CENTER", 0, 0)
  you.dot = you:CreateTexture(nil, "OVERLAY", nil, 2)
  you.dot:SetTexture(ns.MEDIA .. "Dot")
  you.dot:SetVertexColor(1, 0.82, 0.15)
  you.dot:SetSize(14, 14)
  you.dot:SetPoint("CENTER", you, "CENTER", 0, 0)
  you.ping = you:CreateTexture(nil, "OVERLAY", nil, 1)
  you.ping:SetTexture("Interface\\minimap\\UI-Minimap-Ping-Expand")
  you.ping:SetPoint("CENTER", you, "CENTER", 0, 0)
  you.ping:Hide()
  -- (how sure where you are, found by sight: a faint ring that far round you)
  you.halo = you:CreateTexture(nil, "OVERLAY", nil, 0)
  you.halo:SetTexture(ns.MEDIA .. "FeatherRound")
  you.halo:SetVertexColor(1, 0.82, 0.15)
  you.halo:SetAlpha(0.2)
  you.halo:SetPoint("CENTER", you, "CENTER", 0, 0)
  you.halo:Hide()
  D.you = you
  f:SetScript("OnHide", function()
    D.stopLocate()
    you:Hide()
  end)

  -- the card: the dungeon, then its bosses or its quests
  local card = CreateFrame("Frame", nil, f)
  card:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -10)
  card:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
  card:SetWidth(CARD_W)
  local cbg = card:CreateTexture(nil, "BACKGROUND")
  cbg:SetAllPoints(card)
  cbg:SetColorTexture(0.1, 0.088, 0.075, 0.96)
  local rim = card:CreateTexture(nil, "BORDER")
  rim:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
  rim:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, 0)
  rim:SetHeight(2)
  rim:SetColorTexture(1, 0.82, 0, 0.55)
  local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
  title:SetWidth(CARD_W - 20)
  title:SetJustifyH("LEFT")
  local levels = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  levels:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
  levels:SetJustifyH("LEFT")
  local dj = CreateFrame("Button", nil, card)
  dj:SetSize(20, 20)
  dj:SetPoint("TOPRIGHT", card, "TOPRIGHT", -7, -8)
  local djIcon = dj:CreateTexture(nil, "ARTWORK")
  djIcon:SetAllPoints(dj)
  djIcon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
  djIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  dj:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  dj:SetScript("OnClick", function() if D.journalKey then DJ.open(D.journalKey) end end)
  dj:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Open this dungeon in DungeonJournal", 1, 1, 1)
    GameTooltip:Show()
  end)
  dj:SetScript("OnLeave", function() GameTooltip:Hide() end)
  D.title, D.levels, D.djButton = title, levels, dj
  D.tabs = {}
  for i, t in ipairs({ { "bosses", "Bosses" }, { "quests", "Quests" } }) do
    local b = CreateFrame("Button", nil, card)
    b:SetSize((CARD_W - 20) / 2, 22)
    b:SetPoint("TOPLEFT", levels, "BOTTOMLEFT", (i - 1) * (CARD_W - 20) / 2, -6)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 0.82, 0.3, 0.1)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 1)
    b.line = b:CreateTexture(nil, "BORDER")
    b.line:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 6, 1)
    b.line:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -6, 1)
    b.line:SetHeight(2)
    b.line:SetColorTexture(1, 0.82, 0, 0.8)
    b.label = t[2]
    b:SetScript("OnClick", function()
      ns.db().dungeonTab = t[1]
      D.scroll:SetVerticalScroll(0)
      D.card_()
      sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
    end)
    D.tabs[t[1]] = b
  end
  local scroll = CreateFrame("ScrollFrame", nil, card)
  scroll:SetPoint("TOPLEFT", D.tabs.bosses, "BOTTOMLEFT", 0, -6)
  scroll:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 8)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(CARD_W - 18, 10)
  scroll:SetScrollChild(content)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local most = math.max(0, (D.contentH or 0) - (self:GetHeight() or 0))
    self:SetVerticalScroll(clamp(self:GetVerticalScroll() - delta * 40, 0, most))
  end)
  D.card, D.scroll, D.content = card, scroll, content
  table.insert(Hover.blockers, f)
end

local function pinFor(n)
  local p = D.pins[n]
  if p then return p end
  p = CreateFrame("Button", nil, D.art)
  p:SetSize(24, 24)
  p.glow = p:CreateTexture(nil, "BACKGROUND")
  p.glow:SetTexture(ns.MEDIA .. "Glow")
  p.glow:SetSize(40, 40)
  p.glow:SetPoint("CENTER", p, "CENTER", 0, 0)
  p.icon = p:CreateTexture(nil, "ARTWORK")
  p.icon:SetAllPoints(p)
  if Marks.hasAtlas("DungeonSkull") then p.icon:SetAtlas("DungeonSkull") else p.icon:SetTexture(SKULL) end
  p.check = p:CreateTexture(nil, "OVERLAY")
  p.check:SetTexture(CHECK)
  p.check:SetSize(16, 16)
  p.check:SetPoint("CENTER", p, "BOTTOMRIGHT", -3, 3)
  p.num = p:CreateFontString(nil, "OVERLAY", Marks.FONT)
  p.num:SetPoint("TOPLEFT", p, "BOTTOMRIGHT", -8, 6)
  p:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.boss.name, 1, 0.82, 0)
    if D.isKilled(self.boss) then GameTooltip:AddLine("Killed this run", 0.3, 1, 0.3) end
    if self.boss.loot then GameTooltip:AddLine("Click: loot", 0.6, 0.8, 1) end
    GameTooltip:Show()
    D.lightRow(self.boss)
  end)
  p:SetScript("OnLeave", function()
    GameTooltip:Hide()
    D.lightRow(nil)
  end)
  p:SetScript("OnClick", function(self) D.showLoot(self.boss) end)
  D.pins[n] = p
  return p
end

-- the journal's other marks (DJ.spots): a green dot for the way in and the ways between floors, the
-- quest marks for who gives quests and what they're after
local SIDES = { right = { "LEFT", "RIGHT", 2, 0 }, left = { "RIGHT", "LEFT", -2, 0 }, top = { "BOTTOM", "TOP", 0, 1 },
  bottom = { "TOP", "BOTTOM", 0, -1 } }
local function spotFor(n)
  local b = D.spots[n]
  if b then return b end
  b = CreateFrame("Button", nil, D.art)
  b.rim = b:CreateTexture(nil, "ARTWORK", nil, 1)
  b.rim:SetTexture(ns.MEDIA .. "DotRim")
  b.rim:SetAllPoints(b)
  b.icon = b:CreateTexture(nil, "ARTWORK", nil, 2)
  b.icon:SetAllPoints(b)
  b.label = b:CreateFontString(nil, "OVERLAY", Marks.FONT)
  b:SetScript("OnEnter", function(self)
    local s = self.spot
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(s.tip or s.label or "", self.r, self.g, self.b, true)
    if s.tip2 then GameTooltip:AddLine(s.tip2, 0.8, 0.8, 0.8, true) end
    if s.to then GameTooltip:AddLine("Click: go to that floor", 0.6, 0.8, 1) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self)
    if self.spot.to then
      GameTooltip:Hide()
      D.manualAt = GetTime()
      D.show(self.spot.to)
      sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
    end
  end)
  D.spots[n] = b
  return b
end

local function drawSpot(b, s, w, h)
  b.spot = s
  local quest = s.kind == "npc" or s.kind == "mob"
  if quest then
    b:SetSize(18, 18)
    b.rim:Hide()
    b.icon:SetTexture(s.kind == "npc" and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\AvailableQuestIcon")
    b.icon:SetVertexColor(1, 1, 1)
    b.r, b.g, b.b = 1, 0.82, 0
  else
    b:SetSize(14, 14)
    b.rim:Show()
    b.icon:SetTexture(ns.MEDIA .. "Dot")
    local c = s.color
    b.r, b.g, b.b = c and c[1] or 0.35, c and c[2] or 1, c and c[3] or 0.35
    b.icon:SetVertexColor(b.r, b.g, b.b)
  end
  local side = SIDES[s.side or "top"] or SIDES.top
  b.label:ClearAllPoints()
  b.label:SetPoint(side[1], b, side[2], side[3], side[4])
  b.label:SetText(s.label or "")
  b.label:SetTextColor(b.r, b.g, b.b)
  b.label:SetShown(s.label ~= nil)
  b:ClearAllPoints()
  b:SetPoint("CENTER", D.art, "TOPLEFT", s.x * w, -s.y * h)
  b:Show()
end

-- the next boss to go for: the first not killed (in a dungeon you're in)
local function nextBoss()
  if not D.inside then return end
  for _, b in ipairs(D.bosses) do
    if not b.header and not b.trash and not b.sub and not D.isKilled(b) then return b end
  end
end

-- the places' names on a floor drawn for us, and its title, in the paper's empty corner: written by the game (sharp
-- at any size), grown a little as the map's zoomed. The title in the font of the game's own old maps
D.names = {}
local function fontOf(names, else_)
  for _, n in ipairs(names) do
    local f = rawget(_G, n)
    local path = type(f) == "table" and type(f.GetFont) == "function" and call(f.GetFont, f) or nil
    if type(path) == "string" and path ~= "" then return path end
  end
  return else_
end
function D.drawNames(fl, w, h)
  local n, pool = 0, D.names
  local function text(font, size, flags)
    n = n + 1
    local t = pool[n]
    if not t then
      t = D.art:CreateFontString(nil, "OVERLAY", "GameFontNormal")
      pool[n] = t
    end
    t:SetFont(font, size, flags)
    t:ClearAllPoints()
    return t
  end
  local fr = fl and fl.names and D.frames and D.frames[D.floorIdx]
  if fr then
    local size = clamp(12.5 * (w / PIC_W) ^ 0.6, 9, 20)
    D.nameFont = D.nameFont or fontOf({ "GameFontNormal" }, "Fonts\\FRIZQT__.TTF")
    D.titleFont = D.titleFont or fontOf({ "QuestTitleFont", "QuestFont_Huge" }, "Fonts\\MORPHEUS.TTF")
    if fl.title then
      local t = text(D.titleFont, size * 2.3, "")
      t:SetText(fl.title[1])
      t:SetTextColor(0.19, 0.105, 0.04, 0.92)
      t:SetShadowColor(0.92, 0.78, 0.55, 0.3)
      t:SetShadowOffset(1, -1)
      t:SetPoint("CENTER", D.art, "TOPLEFT", fl.title[2] * w, -fl.title[3] * h)
      t:Show()
    end
    for _, a in ipairs(fl.names) do
      local u, v = D.toPicture(fr, a[2], a[3])
      local t = text(D.nameFont, size * (a[4] or 1), "OUTLINE")
      t:SetText(a[1])
      t:SetTextColor(1, 0.91, 0.72, 1)
      t:SetShadowColor(0, 0, 0, 0.8)
      t:SetShadowOffset(1, -1)
      t:SetPoint("CENTER", D.art, "TOPLEFT", u * w, -v * h)
      t:Show()
    end
  end
  for i = n + 1, #pool do pool[i]:Hide() end
end

-- the floor's picture, fitted to the area; its bosses on it
function D.layout()
  local floors = D.floors
  local fl = floors and floors[D.floorIdx]
  local aw, ah = D.area:GetWidth() or 0, D.area:GetHeight() or 0
  D.credit:SetShown(fl ~= nil and fl.pic ~= nil and not floors.own)
  if not fl or aw < 50 or ah < 50 then
    D.art:Hide()
    D.none:SetText("The game has no map of this dungeon" .. (DJ.get() and ""
      or "\n\n|cff999999Maps of the new dungeons come with DungeonJournal (/dj)|r"))
    D.none:SetShown(not fl)
    for _, p in ipairs(D.pins) do p:Hide() end
    for _, b in ipairs(D.spots) do b:Hide() end
    D.drawNames(nil)
    return
  end
  D.none:Hide()
  local s = math.min(aw / PIC_W, ah / PIC_H) * (D.zoom or 1)
  local w, h = PIC_W * s, PIC_H * s
  local art = D.art
  art:SetSize(w, h)
  D.place()
  D.drawTiled(fl.part and fl, w, h)
  -- the journal's picture of it (the top left of its texture: r across, b down), else the game's tiles
  if fl.pic then
    D.pic:SetTexture(fl.pic, nil, nil, "TRILINEAR")
    D.pic:SetTexCoord(0, fl.r or 1, 0, fl.b or 1)
    D.pic:Show()
  else
    D.pic:Hide()
  end
  for i, t in ipairs(D.tiles) do
    local fid = not fl.pic and not fl.part and fl.tiles and fl.tiles[i]
    if fid then
      local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
      local pw = col < 3 and 256 or PIC_W - 768
      local ph = row < 2 and 256 or PIC_H - 512
      t:SetTexture(fid, nil, nil, "TRILINEAR")
      t:SetTexCoord(0, pw / 256, 0, ph / 256)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", art, "TOPLEFT", col * 256 * s, -row * 256 * s)
      t:SetSize(pw * s, ph * s)
      t:Show()
    else
      t:Hide()
    end
  end
  art:Show()
  D.drawNames(fl, w, h)
  -- the bosses on this floor: killed ones checked and dim, the next one lit
  local n, nb = 0, nextBoss()
  for _, boss in ipairs(D.bosses) do
    local here = {}
    for _, a in ipairs(boss.ats or { boss.at }) do
      if a[1] == D.floorIdx then here[#here + 1] = a end
    end
    boss.pin = nil
    for _, at in ipairs(here) do
      n = n + 1
      local p = pinFor(n)
      p.boss = boss
      boss.pin = boss.pin or p
      local killed = D.isKilled(boss)
      p.num:SetText(boss.num)
      p.check:SetShown(killed)
      if p.icon.SetDesaturated then p.icon:SetDesaturated(killed) end
      p.icon:SetAlpha(killed and 0.6 or 1)
      if boss == nb then p.glow:SetVertexColor(1, 0.82, 0.3, 0.95) else p.glow:SetVertexColor(0, 0, 0, 0.75) end
      p:ClearAllPoints()
      p:SetPoint("CENTER", art, "TOPLEFT", at[2] * w, -at[3] * h)
      p:Show()
    end
  end
  for i = n + 1, #D.pins do D.pins[i]:Hide() end
  -- the journal's other marks on this floor
  local k = 0
  for _, sp in ipairs(D.spotList or {}) do
    if sp.floor == D.floorIdx then
      k = k + 1
      drawSpot(spotFor(k), sp, w, h)
    end
  end
  for i = k + 1, #D.spots do D.spots[i]:Hide() end
end

---------------------------------------------------------------------------------------------------
-- a map of the game's minimap tiles (Forever's own dungeons, DungeonTiles.lua): the terrain's (where they
-- show something: a tile in part by its rectangles), then the rooms' (the lowest first, the higher over
-- them), each where it lies in the part shown (fl.part: x0, y0, x1, y1 of the world); off it, not
-- drawn. nil: none (another floor)
---------------------------------------------------------------------------------------------------
local ADT = 1600 / 3   -- (a terrain tile's side, yards)
local CHUNK = ADT / 16 -- (the rectangles' unit)
local DIM = 0.35       -- the terrain under the rooms shown indoors

function D.drawTiled(fl, w, h)
  local n, pool, ground = 0, D.tt, 0
  local tm = fl and fl.tm
  if fl then
    local a = fl.part
    local sx, sy = w / (a[4] - a[2]), h / (a[3] - a[1])
    local function tex()
      n = n + 1
      local t = pool[n]
      if not t then
        t = D.art:CreateTexture(nil, "BORDER")
        -- (not snapped to whole pixels: the pieces meet without hairline gaps between them)
        if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
        if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
        pool[n] = t
      end
      t:ClearAllPoints()
      return t
    end
    -- (a terrain tile's piece: its north-west corner x, y, its size, and its part of the picture)
    local function piece(fid, x, y, across, up, l, r, top, bottom)
      local tx = tex()
      tx:SetDrawLayer("BORDER", 0)
      tx:SetTexture(fid, nil, nil, "TRILINEAR")
      tx:SetRotation(0)
      tx:SetTexCoord(l, r, top, bottom)
      tx:SetPoint("TOPLEFT", D.art, "TOPLEFT", (a[4] - y) * sx, -(a[3] - x) * sy)
      tx:SetSize(across * sx, up * sy)
      tx:SetVertexColor(0.8, 0.8, 0.8)
      tx:SetAlpha(1)
      tx.z0, tx.z1, tx.out = nil, nil, nil
      tx:Show()
    end
    local t, cut = tm.t, tm.c
    for i = 1, #t, 3 do
      local x, y = t[i + 1], t[i + 2]
      if x > a[1] and x - ADT < a[3] and y > a[2] and y - ADT < a[4] then
        ground = ground + 1
        local q = cut and cut[(i + 2) / 3]
        if q then
          for j = 1, #q - 3, 4 do
            local c0, r0, c1, r1 = q[j], q[j + 1], q[j + 2], q[j + 3]
            piece(t[i], x - r0 * CHUNK, y - c0 * CHUNK, (c1 - c0) * CHUNK, (r1 - r0) * CHUNK, c0 / 16, c1 / 16, r0 / 16, r1 / 16)
          end
        else
          piece(t[i], x, y, ADT, ADT, 0, 1, 0, 1)
        end
      end
    end
    local outdoor = {}
    for _, k in ipairs(tm.g or {}) do outdoor[k] = true end
    local r = tm.w
    local count = #r / 8
    for i = 1, #r, 8 do
      local x, y, rw, rh = r[i + 1], r[i + 2], r[i + 3], r[i + 4]
      local half = (rw + rh) / 2
      if x + half > a[1] and x - half < a[3] and y + half > a[2] and y - half < a[4] then
        local tx = tex()
        tx:SetDrawLayer("ARTWORK", math.min(7, -8 + math.floor(16 * (i - 1) / 8 / count)))
        tx:SetTexture(r[i], nil, nil, "TRILINEAR")
        tx:SetTexCoord(0, 1, 0, 1)
        tx:SetPoint("CENTER", D.art, "TOPLEFT", (a[4] - y) * sx, -(a[3] - x) * sy)
        tx:SetSize(rw * sx, rh * sy)
        local turn = math.rad(r[i + 5])
        tx:SetRotation(turn)
        tx:SetVertexColor(1, 1, 1)
        tx.x, tx.y, tx.w, tx.h, tx.c, tx.s, tx.z0, tx.z1 = x, y, rw, rh, math.cos(turn), math.sin(turn), r[i + 6], r[i + 7]
        tx.out = outdoor[(i + 7) / 8]
        tx:Show()
      end
    end
  end
  for i = n + 1, #pool do pool[i]:Hide() end
  D.tiledN, D.tiledGround, D.tiledOut = n, ground > 0, tm and tm.o == true
  D.level(D.levelZ, true)
end

-- what of the map shows, as on the game's minimap: outdoors its terrain, indoors its rooms (by your
-- height, z: those over your head left out, those below you dim; nil: not known, all) over its terrain
-- dimmed. Looked at from elsewhere: a map whose terrain is its map (o) as outdoors, the others as
-- indoors. Not known whether you're indoors, or a part without terrain: its rooms, its terrain as it is.
-- (The rooms of outdoor groups the terrain doesn't show: shown outdoors too.)
function D.level(z, force)
  local inn = D.inside and D.indoors
  if not D.inside then inn = not D.tiledOut end
  if not force and inn == D.levelIn and (z == D.levelZ or (z and D.levelZ and math.abs(z - D.levelZ) < 3)) then return end
  D.levelZ, D.levelIn = z, inn
  local rooms, ground = true, 1
  if D.tiledGround and inn ~= nil then rooms, ground = inn, inn and DIM or 1 end
  for i = 1, D.tiledN or 0 do
    local t = D.tt[i]
    if t.z0 then
      if (not rooms and not t.out) or (z and t.z0 > z + 6) then
        t:Hide()
      else
        t:SetAlpha(z and t.z1 < z - 8 and 0.4 or 1)
        t:Show()
      end
    else
      t:SetAlpha(ground)
    end
  end
end

-- indoors or out, as the game's minimap tells them apart: a few times a second while the map's open in
-- the dungeon (nil: not known)
function D.indoorCheck(now)
  if not D.inside or now - (D.inAt or 0) < 0.25 then return end
  D.inAt = now
  local v = plain(call(IsIndoors))
  if v ~= nil then v = v == true end
  if v ~= D.indoors then
    D.indoors = v
    if D.tiledN then D.level(D.levelZ, true) end
  end
end

-- your height, as the room round you has it: the nearest it can be in the rooms whose tiles you're on
-- (the height found is the least sure)
local function roomHeight(x, y, z)
  local best, bd
  for i = 1, D.tiledN or 0 do
    local t = D.tt[i]
    if t.z0 then
      local dx, dy = x - t.x, y - t.y
      local across, up = dx * t.s - dy * t.c, dx * t.c + dy * t.s
      if math.abs(across) <= t.w / 2 and math.abs(up) <= t.h / 2 then
        local zz = clamp(z, t.z0, t.z1)
        local d = math.abs(zz - z)
        if not bd or d < bd then best, bd = zz, d end
      end
    end
  end
  return best or z
end

---------------------------------------------------------------------------------------------------
-- zoomed and moved: the picture bigger than the area, moved by a drag (never off it), round the cursor
-- as the wheel turns
---------------------------------------------------------------------------------------------------
-- (a map of tiles further, to some 150 yards across)
local function zoomMax()
  local fl = D.floors and D.floors[D.floorIdx]
  local a = fl and fl.part
  return a and math.max(ZOOM_MAX, (a[4] - a[2]) / 150) or ZOOM_MAX
end

function D.place()
  local art, area = D.art, D.area
  local aw, ah = area:GetWidth() or 0, area:GetHeight() or 0
  local w, h = art:GetWidth() or 0, art:GetHeight() or 0
  local mx, my = math.max(0, (w - aw) / 2), math.max(0, (h - ah) / 2)
  D.panX, D.panY = clamp(D.panX or 0, -mx, mx), clamp(D.panY or 0, -my, my)
  art:ClearAllPoints()
  art:SetPoint("CENTER", area, "CENTER", D.panX, D.panY)
end

function D.zoomAt(delta)
  local z0 = D.zoom or 1
  local z = clamp(z0 * ZOOM_STEP ^ delta, 1, zoomMax())
  if z == z0 then return end
  -- (the point under the cursor stays under it)
  local cx, cy = GetCursorPosition()
  local sc = D.area:GetEffectiveScale()
  local ax, ay = D.area:GetCenter()
  if ax and sc and sc > 0 then
    local mx, my = cx / sc - ax, cy / sc - ay
    D.panX = mx - (mx - (D.panX or 0)) * z / z0
    D.panY = my - (my - (D.panY or 0)) * z / z0
  end
  D.zoom, D.panAt = z, GetTime()
  D.layout()
end

-- (each frame: a drag moving it)
local function dragging(now)
  local d = D.drag
  if not d then return end
  if not IsMouseButtonDown("LeftButton") then
    D.drag = nil
    return
  end
  local x, y = GetCursorPosition()
  local sc = D.area:GetEffectiveScale()
  local dx, dy = (x - d.x) / sc, (y - d.y) / sc
  if not d.moved and math.abs(dx) + math.abs(dy) < 4 then return end
  d.moved = true
  D.panX, D.panY, D.panAt = d.px + dx, d.py + dy, now
  D.place()
end

---------------------------------------------------------------------------------------------------
-- you on it (Locate.lua): where on the floor's picture a place of the instance's world is, the floor
-- you're on, the arrow there
---------------------------------------------------------------------------------------------------
-- a place (yards: x north, y west) on a floor's picture, 0..1 across and down
function D.toPicture(fr, x, y)
  local u = (fr[4] - y) / (fr[4] - fr[2])
  local v = (fr[3] - x) / (fr[3] - fr[1])
  if fr[5] then u, v = fr[5] + u * (fr[7] - fr[5]), fr[6] + v * (fr[8] - fr[6]) end
  return u, v
end

-- the heights of the floors that lie one over another, where the game's names for the places on them don't tell
-- them apart (yards, from the heights their creatures stand at; two that share a height both have it)
local FLOOR_Z = {
  [229] = { { -60, -2 }, { -2, 29 }, { 27, 47 }, { 45, 66 }, { 58, 90 }, { 68, 104 }, { 104, 160 } },   -- Blackrock Spire
  [230] = { { -140, -64 }, { -68, 0 } },                                          -- Blackrock Depths
  [289] = { { 119, 170 }, { 99, 121 }, { 82, 101 }, { 40, 85 } },                 -- Scholomance
}

-- the floor you're on: of the floors whose picture has you, the one the game's name for the place says, else the
-- one your height is at, else the last one you were on (last), else the smallest
local function floorOf(inst, floors, frames, last, x, y, z)
  local here = {}
  -- (drawn for us: where each floor is known to a yard - RaidMaps.lua)
  if floors and floors.own then return floors.own.at(x, y, z, last) end
  if floors and floors.tiled and frames then
    -- (a map of tiles: the part round you, else the nearest one)
    local best, bd
    for i = floors.tiled, #floors do
      local b = frames[i]
      local dx = math.max(b[1] - x, 0, x - b[3])
      local dy = math.max(b[2] - y, 0, y - b[4])
      if not bd or dx * dx + dy * dy < bd then best, bd = i, dx * dx + dy * dy end
    end
    return best
  end
  -- (in a wing with floors of its own: those of them)
  local own = ownFloors(floors, inst and inst[2])
  for i, fr in ipairs(frames or {}) do
    if fr and x >= fr[1] - 5 and x <= fr[3] + 5 and y >= fr[2] - 5 and y <= fr[4] + 5 and (not own or own[i]) then
      here[#here + 1] = i
    end
  end
  if #here <= 1 then return here[1] end
  local named, some = namedFloors(inst[1], floors), {}
  for _, i in ipairs(here) do if named[i] then some[#some + 1] = i end end
  if #some == 1 then return some[1] end
  if #some == 0 then some = here end
  local bands = z and FLOOR_Z[inst[1]]
  if bands then
    local at = {}
    for _, i in ipairs(some) do
      local b = bands[i]
      if b and z >= b[1] and z < b[2] then at[#at + 1] = i end
    end
    if #at == 1 then return at[1] end
    if #at > 1 then some = at end
  end
  local best, area
  for _, i in ipairs(some) do
    if i == last then return i end
    local fr = frames[i]
    local a = (fr[3] - fr[1]) * (fr[4] - fr[2])
    if not area or a < area then best, area = i, a end
  end
  return best
end

-- ... on the map shown
function D.floorAt(x, y, z)
  local last = D.floorIdx
  -- (followed: the floor you've been followed on, not one turned to by hand to look at - unless it's kept)
  if trk.key and D.inside == trk.key and trk.floors == D.floors and trk.idx then last = trk.idx end
  return floorOf(D.inst, D.floors, D.frames, last, x, y, z)
end

-- followed, the map closed too: the floor you're on kept track of, a few times a second
function D.trackFloor(now)
  local L = ns.Locate
  if not (L and L.follow and L.running and D.following) then
    trk.key, trk.idx = nil, nil
    return
  end
  if now - trk.at < 0.25 then return end
  trk.at = now
  local x, y, z = L.get(now)
  if not x then return end
  if trk.key ~= D.following or not trk.inst then
    local inst = D.here()
    if not inst or inst[1] ~= D.following then return end
    local floors = D.floorsFor(inst)
    if trk.key ~= D.following or trk.floors ~= floors then trk.idx = nil end
    trk.key, trk.inst, trk.floors = D.following, inst, floors
    trk.frames = floors and floors.frames or ns.DungeonFrames and ns.DungeonFrames[inst[1]] or nil
  end
  if not (trk.floors and trk.frames) then return end
  local idx = floorOf(trk.inst, trk.floors, trk.frames, trk.idx, x, y, z)
  if idx then trk.idx, trk.seen = idx, now end
end

-- the dungeon's entrance's continent (0, 1)
local function continentOf(inst)
  for _, e in ipairs(ns.MapPlaces and ns.MapPlaces.instances or {}) do
    for _, c in ipairs(e[4]) do
      if c == inst or c[1] == inst[1] then return e[1] end
    end
  end
end

-- what finding you in a dungeon needs: its key, its floors' boxes (its map's: the game's floors, the parts of
-- a map of tiles - else its frames; none on the journal's map; .find: where in the world it is, part by part, where
-- that's known better - RaidMaps.lua), its entrance's continent, its height (a map of tiles: its rooms') and how far
-- from it you may be. nil: no finding you there
function D.locateArgs(inst, floors)
  if not inst then return end
  floors = floors or D.floorsFor(inst)
  local frames = floors and floors.frames or not (floors and floors.dj) and ns.DungeonFrames and ns.DungeonFrames[inst[1]] or nil
  if not frames then return end
  local z0, z1
  if floors and floors.own then z0, z1 = floors.own.z[1], floors.own.z[2] end
  if floors and floors.tiled then
    for i = floors.tiled, #floors do
      local a = floors[i].part
      if a[5] then z0, z1 = math.min(z0 or a[5], a[5]), math.max(z1 or a[6], a[6]) end
    end
  end
  return inst[1], frames, continentOf(inst), z0 and (z0 + z1) / 2, z0 and (z1 - z0) / 2 + 40
end

-- finding you started as the map opens inside (the setting) - or, followed all the time (D.follow), going on
-- already; stopped as it closes (D.stopLocate), unless you're followed
function D.startLocate()
  local L = ns.Locate
  if not L then return end
  local db = ns.db()
  if not (D.inside and D.frames and db and db.dungeonLocate ~= false) then return D.stopLocate() end
  L.watching = true
  -- (followed already: found, or finding you, from before the map opened)
  if L.running and L.key == D.inst[1] then return L.claim() end
  local key, _, cont, zm, zs = D.locateArgs(D.inst, D.floors)
  L.start(key, D.frames, cont, zm, zs)
end

-- the map closed (or on another dungeon, or finding you off): stopped - followed, it goes on
function D.stopLocate()
  local L = ns.Locate
  if not L then return end
  L.watching = false
  if L.follow and D.following and L.running and L.key == D.following then return end
  L.stop()
end

-- followed all the time inside (the setting): finding you started as you come into a dungeon or raid (a
-- moment after the loading screen), the map closed too, kept on as it opens and closes, stopped as you leave
function D.follow()
  local L, db = ns.Locate, ns.db()
  if not L then return end
  local inst = db and db.dungeonLocate ~= false and db.dungeonFollow ~= false and D.here() or nil
  local key, frames, cont, zm, zs
  if inst then key, frames, cont, zm, zs = D.locateArgs(inst) end
  L.follow = key ~= nil
  D.keeper:SetShown(L.follow)
  if key then
    D.following = key
    if not (L.running and L.key == key) then L.start(key, frames, cont, zm, zs) end
    return
  end
  trk.key, trk.idx, trk.inst = nil, nil, nil
  if not D.following then return end
  D.following = nil
  -- (the map open on the dungeon you're in, finding you as it does anyway: left to it)
  local mapOn = L.watching and db and db.dungeonLocate ~= false and D.frame and D.frame:IsShown() and D.inside
    and D.inside == D.instanceID() and L.key == D.inside
  if not mapOn then L.stop() end
  -- (out of it: where you were found in it not kept; a quest picked up in there navigated to now)
  if not D.instanceID() then
    if db then db.navLast = nil end
    if ns.QuestList and ns.QuestList.navOut then ns.QuestList.navOut() end
  end
end

local WHERE = {
  finding = "|cff999999Finding where you are...|r",
  paused = "|cff999999The game guides you elsewhere: where you are isn't measured|r",
  none = "|cff999999No flight master answers: where you are can't be found here|r",
  looking = "|cff999999Finding where you are... turn the camera round slowly, stopping now and then|r",
  nomarker = "|cff999999The game shows no navigation marker here: where you are can't be found|r",
  blocked = "|cff999999Forever no longer tells addons where you are in a dungeon (since 1.60.1)|r",
}
-- (the faded mark: where you were found last in here, shown till you're found again; its ring: how far
-- you may be from it, as far as you've gone since)
local FADED = "  |cff999999(the faded mark: where you were found %s ago%s)|r"
local function ago(sec)
  if sec < 90 then return ("%d s"):format(math.max(1, math.floor(sec + 0.5))) end
  return ("%d min"):format(math.floor(sec / 60 + 0.5))
end
local function sayWhere(text)
  local w = D.where
  if w.said == text then return end
  w.said = text
  w.text:SetText(text or "")
  w:SetWidth(math.max(10, (w.text:GetStringWidth() or 0) + 4))
  w:SetShown(text ~= nil)
  w:EnableMouse(text ~= nil and (text:find("You: ", 1, true) == 1 or text:find("Where you were: ", 1, true) == 1))
end

-- each frame while the map's open: the arrow where you are, the map on your floor
function D.locate(now)
  local you, L = D.you, ns.Locate
  if not (you and L and L.running and D.frames and D.inst and L.key == D.inst[1]) then
    if you then you:Hide() end
    if D.where then sayWhere(L and L.blocked and D.inside and D.frames and WHERE.blocked or nil) end
    return
  end
  local x, y, z, face = L.get(now)
  -- (not found yet: where you were found last in here - still on that floor, in that place - at once, faded)
  local faded, fadedSd, gone
  if not x and L.lastPlace then
    local p, since, sd = L.lastPlace(D.inst[1], now)
    if p then
      x, y, z, face, faded, fadedSd = p.x, p.y, p.z, nil, since, sd
      gone = type(p.moved) == "number" and p.moved >= 3 and (", %d yards gone since"):format(math.floor(p.moved + 0.5)) or ""
    end
  end
  if not x then
    you:Hide()
    sayWhere(WHERE[L.state])
    if D.levelZ then D.level(nil) end
    return
  end
  local byHand = D.manualAt and now - D.manualAt < FOLLOW_AFTER
  -- (a floor turned to by hand and kept a while: the one you're on, where nothing says otherwise)
  if D.manualAt and not byHand then
    D.manualAt = nil
    if trk.key and D.inside == trk.key and trk.floors == D.floors then trk.idx = D.floorIdx end
  end
  local idx = D.floorAt(x, y, z)
  D.youIdx = idx
  if idx and trk.key and D.inside == trk.key and trk.floors == D.floors then trk.idx = idx end
  if idx and idx ~= D.floorIdx and not byHand then
    D.hereIdx = idx
    D.show(idx)
  elseif idx and idx ~= D.hereIdx then
    D.hereIdx = idx
    D.show(D.floorIdx)    -- (the floor's name: you're here, or not)
  end
  local fr = idx and idx == D.floorIdx and D.frames[idx]
  if not fr then
    you:Hide()
    local fl = idx and D.floors[idx]
    sayWhere(fl and ((faded and "Where you were: " or "You: ") .. (fl.name or ("floor " .. idx)) .. "  |cff999999(click)|r") or nil)
    return
  end
  sayWhere(faded and ((WHERE[L.state] or "") .. FADED:format(ago(faded), gone)) or nil)
  local tiled = D.floors and D.floors[idx] and D.floors[idx].part
  if tiled and z then D.level(roomHeight(x, y, z)) end
  local u, v = D.toPicture(fr, x, y)
  local w, h = D.art:GetWidth() or 0, D.art:GetHeight() or 0
  -- (found on a map of tiles not zoomed yet: in to some 700 yards across, round you)
  if tiled and not D.zoomedTo and (D.zoom or 1) == 1 and not D.panAt then
    D.zoomedTo = true
    local zz = clamp((tiled[4] - tiled[2]) / 700, 1, zoomMax())
    if zz > 1.1 then
      D.zoom = zz
      D.layout()
      w, h = D.art:GetWidth() or 0, D.art:GetHeight() or 0
      D.panX, D.panY = w / 2 - clamp(u, 0, 1) * w, clamp(v, 0, 1) * h - h / 2
      D.place()
    end
  end
  local px, py = clamp(u, 0, 1) * w, clamp(v, 0, 1) * h
  you:ClearAllPoints()
  you:SetPoint("CENTER", D.art, "TOPLEFT", px, -py)
  local doubt
  if faded then doubt = fadedSd elseif L.mode == "sight" then doubt = L.doubt() end
  if doubt and doubt > 5 then
    local u2, v2 = D.toPicture(fr, x + doubt, y)
    local r = math.min(math.abs(v2 - v) * h, 200)
    you.halo:SetSize(2 * r, 2 * r)
    you.halo:Show()
  else
    you.halo:Hide()
  end
  -- (zoomed in: the map after you, unless it's been dragged a moment ago)
  if (D.zoom or 1) > 1 and not D.drag and not (D.panAt and now - D.panAt < PAN_AFTER) then
    local aw, ah = D.area:GetWidth() or 0, D.area:GetHeight() or 0
    local rx, ry = px - w / 2 + (D.panX or 0), h / 2 - py + (D.panY or 0)
    if math.abs(rx) > aw / 2 - 60 or math.abs(ry) > ah / 2 - 60 then
      D.panX, D.panY = (D.panX or 0) - rx * 0.15, (D.panY or 0) - ry * 0.15
      D.place()
    end
  end
  if face then
    you.arrow:SetRotation(face)
    you.arrow:Show()
    you.dot:Hide()
  else
    you.arrow:Hide()
    you.dot:Show()
  end
  -- (a ping as you're found)
  local since = not faded and L.foundAt and now - L.foundAt
  if since and since < 1.2 then
    local p = since / 1.2
    you.ping:SetSize(16 + 90 * p, 16 + 90 * p)
    you.ping:SetAlpha((1 - p) * 0.9)
    you.ping:Show()
  else
    you.ping:Hide()
  end
  you:SetAlpha(faded and 0.45 or 1)
  you.faded = faded and true or nil
  you:Show()
end

-- /gmap where: how finding you goes, in the chat (what to send when it doesn't)
function D.report()
  local L, say = ns.Locate, ns.say
  local inst, idx, id = D.here()
  if not id then return say("not in a dungeon or raid") end
  local floors = inst and D.floorsFor(inst)
  local kind = not floors and "no map" or floors.own and "Gusso Map's own map" or floors.tiled and ("the game's minimap tiles, " .. (#floors - floors.tiled + 1) .. " part(s)")
    or floors.dj and "the journal's map" or "the game's map"
  say(("%s (%d): %s, %d floor(s); the floor by its names: %s"):format(inst and inst[2] or "?", id, kind, floors and #floors or 0,
    tostring(idx)))
  if floors and floors.dj and not floors.tiled then return say("finding you: not on the journal's map (where it lies, nothing says)") end
  -- (where you were found last in here: how long ago, how far you've gone since, whether you're still there)
  local p, since
  if L and L.lastPlace and inst then p, since = L.lastPlace(inst[1], GetTime(), true) end
  if p then
    say(("found last in here %s ago, at %.1f, %.1f; since: %s%s"):format(ago(since), p.x, p.y,
      type(p.moved) == "number" and ("%d yards gone"):format(math.floor(p.moved + 0.5)) or "how far you've gone not known",
      L.lastPlace(inst[1], GetTime()) and "" or " - on another floor, or in another place, now"))
  end
  if not (L and L.running) then
    return say(L and L.follow and "finding you: not started yet (followed: a moment after you come in)"
      or "finding you: off (it runs while the dungeon's map is open - or all the time inside: the setting Follow you inside all the time)")
  end
  if L.follow then say("followed all the time inside" .. (L.watching and " (the map open)" or " (the map closed)")) end
  local i = L.info()
  if i.text then
    say("finding you " .. i.text)
  else
    say(("finding you: %s, %d believed, %d doubted in a row, turn %.2f s; flight masters: %s"):format(L.state, i.good,
      i.doubts, i.lag, i.flights))
  end
  if i.x then
    say(("you: %.1f, %.1f, %.1f (to %.1f yards); on floor %s%s%s"):format(i.x, i.y, i.z, L.doubt() or -1, tostring(D.youIdx),
      D.levelZ and (", rooms by the height " .. math.floor(D.levelZ + 0.5)) or "",
      D.indoors == nil and "" or D.indoors and "; indoors: the rooms" or "; outdoors: the terrain"))
  end
end

local keeper = CreateFrame("Frame")
keeper:SetScript("OnUpdate", function() D.trackFloor(GetTime()) end)
keeper:Hide()
D.keeper = keeper

table.insert(ns.hooks.tick, function(now)
  if D.frame and D.frame:IsShown() then
    dragging(now)
    D.indoorCheck(now)
    D.locate(now)
  end
end)

-- (places a journal's map had learnt, in a version that tried: let go of)
table.insert(ns.hooks.login, function()
  local db = ns.db()
  if db then db.dungeonPoints = nil end
end)

table.insert(ns.hooks.setting, function(key)
  if key ~= "dungeonLocate" and key ~= "dungeonFollow" then return end
  D.follow()
  if not (D.frame and D.frame:IsShown()) then return end
  local db = ns.db()
  if db.dungeonLocate == false then
    D.stopLocate()
  else
    D.startLocate()
  end
end)

function D.turn(step)
  local floors = D.floors
  if not floors or #floors < 2 then return end
  D.manualAt = GetTime()
  D.show(clamp(D.floorIdx + step, 1, #floors))
end

function D.show(idx)
  D.floorIdx = idx
  local floors = D.floors
  local n = floors and #floors or 0
  local fl = floors and floors[idx]
  local name = fl and (fl.name or ("Floor " .. idx)) or ""
  if D.inside and D.hereIdx == idx then name = name .. "  |cff33ff33(you're here)|r" end
  D.floorText:SetText(n > 1 and (name .. "  |cff999999" .. idx .. "/" .. n .. "|r") or name)
  D.prev:SetShown(n > 1)
  D.next:SetShown(n > 1)
  if n > 1 then
    D.prev:SetEnabled(idx > 1)
    D.next:SetEnabled(idx < n)
  end
  D.layout()
end

-- the card's rows, stacked: add(text, font, r, g, b, gap, indent, icon)
local function row(i)
  local r = D.rows[i]
  if not r then
    r = CreateFrame("Button", nil, D.content)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetJustifyH("LEFT")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints(r)
    r.hl:SetColorTexture(1, 0.82, 0.3, 0.12)
    r.lit = r:CreateTexture(nil, "BACKGROUND")
    r.lit:SetAllPoints(r)
    r.lit:SetColorTexture(1, 0.82, 0.3, 0.18)
    r:SetScript("OnEnter", function(self) if self.onEnter then self.onEnter(self) end end)
    r:SetScript("OnLeave", function(self)
      if self.onLeave then self.onLeave(self) end
      GameTooltip:Hide()
    end)
    r:SetScript("OnClick", function(self, button) if self.onClick then self.onClick(self, button) end end)
    D.rows[i] = r
  end
  r.lit:Hide()
  r.onEnter, r.onLeave, r.onClick, r.boss = nil, nil, nil, nil
  return r
end

function D.lightRow(boss)
  for _, r in ipairs(D.rows) do
    if r:IsShown() then r.lit:SetShown(boss ~= nil and r.boss == boss) end
  end
end

local function itemEnter(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  if not pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID) then GameTooltip:AddLine(self.itemName or "?", 1, 1, 1) end
  GameTooltip:Show()
end

local function itemClick(self)
  if IsShiftKeyDown() and ChatEdit_InsertLink then
    local _, link = call(C_Item and C_Item.GetItemInfo or GetItemInfo, self.itemID)
    if type(link) == "string" then call(ChatEdit_InsertLink, link) end
  end
end

local function bossEnter(self)
  local boss = self.boss
  local p = boss.pin
  if p and p:IsShown() then p.glow:SetVertexColor(1, 0.82, 0.3, 0.9) end
  local inside = D.inside and D.inst and D.inside == D.inst[1] and not boss.trash
  if boss.loot or inside then
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(boss.name, 1, 0.82, 0)
    if boss.loot then GameTooltip:AddLine(D.expanded[boss.name] and "Click: hide the loot" or "Click: loot", 0.6, 0.8, 1) end
    if inside then
      GameTooltip:AddLine("Alt-click: it's here - where you stand (your arrow on the map)", 0.6, 0.8, 1)
      if boss.mine then GameTooltip:AddLine("Alt-Shift-click: your mark taken away", 0.6, 0.8, 1) end
    end
    GameTooltip:Show()
  end
end

local function bossLeave()
  D.layout()   -- (the lit skull back as it was)
end

-- a boss's drops, opened under it in the card (and its floor turned to)
function D.showLoot(boss)
  local here = false
  for _, a in ipairs(boss.ats or { boss.at }) do here = here or a[1] == D.floorIdx end
  if boss.at and not here then
    D.manualAt = GetTime()
    D.show(boss.at[1])
  end
  if boss.loot then
    D.expanded[boss.name] = not D.expanded[boss.name]
    ns.db().dungeonTab = "bosses"
    D.card_()
  end
  sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
end

local function questEnter(self)
  local q = self.quest
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:AddLine(q.name, 1, 0.82, 0, true)
  local j = q.j
  if j then
    if j.objective and j.objective ~= "" then GameTooltip:AddLine(j.objective, 1, 1, 1, true) end
    if j.requires then GameTooltip:AddLine("From level " .. j.requires, 0.8, 0.8, 0.8) end
    if j.pickup and j.pickup ~= "" then GameTooltip:AddLine("Pick up: " .. j.pickup, 0.6, 0.8, 1, true) end
    if j.turnin and j.turnin ~= "" then GameTooltip:AddLine("Turn in: " .. j.turnin, 0.3, 1, 0.3, true) end
    if j.rewards and j.rewards ~= "" then GameTooltip:AddLine("Reward: " .. j.rewards:gsub("\n", ", "), 0.9, 0.9, 0.6, true) end
    if j.note and j.note ~= "" then GameTooltip:AddLine(j.note, 0.75, 0.75, 0.75, true) end
  end
  GameTooltip:AddLine("Click: quest details", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

-- a quest's page over the card: yours (log) as in the quest list, else what's known of it (info)
function D.questPage(log, info)
  local QL = ns.QuestList
  if not (QL and D.card) then return end
  -- (the card put away under the page: nothing of it shows through; back, it's there again)
  local back = function()
    D.card:Show()
    if D.frame:IsShown() then D.card_() end
  end
  D.card:Hide()
  GameTooltip:Hide()
  if log then
    QL.open(log, back)
  else
    QL.openInfo(info, back)
  end
end

local function questClick(self)
  local q, QL = self.quest, ns.QuestList
  if not QL then return end
  D.questPage(q.log, not q.log and QL.questInfo(q.id, q.j) or nil)
end

-- how far along a quest in your log is: done, or the objectives done of all
local function progress(lq)
  if lq.complete then return "  |cff40ff40(complete - turn in)|r" end
  if lq.failed then return "  |cffff4040(failed)|r" end
  local done, all = 0, 0
  for _, o in ipairs(lq.objectives or {}) do
    all = all + 1
    if o.done then done = done + 1 end
  end
  if all > 0 then return ("  |cffaaaaaa%d/%d|r"):format(done, all) end
  return ""
end

function D.card_()
  local inst = D.inst
  local db = ns.db()
  local tab = db.dungeonTab == "quests" and "quests" or "bosses"
  D.title:SetText(inst[2])
  local lv = inst[4] and ("Level " .. ns.Places.levelText(inst[4], inst[5])) or ""
  D.levels:SetText(lv .. (inst[3] and "   |cffff8040raid|r" or ""))
  D.levels:SetTextColor(ns.Places.instanceColor(inst))
  D.djButton:SetShown(D.journalKey ~= nil)
  D.title:SetWidth(CARD_W - 20 - (D.journalKey and 26 or 0))
  for key, b in pairs(D.tabs) do
    local on = key == tab
    b.text:SetText(b.label)
    b.text:SetTextColor(on and 1 or 0.65, on and 0.82 or 0.65, on and 0 or 0.65)
    b.line:SetShown(on)
  end
  local n, y = 0, 0
  local W = CARD_W - 20
  local function add(text, font, r, g, b, gap, indent, icon)
    n = n + 1
    local rw = row(n)
    y = y + (gap or 0)
    local x = indent or 0
    if icon then
      rw.icon:SetTexture(icon)
      rw.icon:ClearAllPoints()
      rw.icon:SetPoint("TOPLEFT", rw, "TOPLEFT", x, -1)
      rw.icon:Show()
      x = x + 20
    else
      rw.icon:Hide()
    end
    rw.text:SetFontObject(font)
    rw.text:ClearAllPoints()
    rw.text:SetPoint("TOPLEFT", rw, "TOPLEFT", x, -2)
    rw.text:SetWidth(W - x - 4)
    rw.text:SetText(text)
    rw.text:SetTextColor(r or 1, g or 1, b or 1)
    local h = math.max(icon and 18 or 12, (rw.text:GetStringHeight() or 12) + 4)
    rw:ClearAllPoints()
    rw:SetPoint("TOPLEFT", D.content, "TOPLEFT", 0, -y)
    rw:SetSize(W, h)
    rw:EnableMouse(false)
    rw:Show()
    y = y + h
    return rw
  end
  if tab == "bosses" then
    local nb = nextBoss()
    if #D.bosses == 0 then add("No bosses known", "GameFontDisableSmall") end
    for _, boss in ipairs(D.bosses) do
      if boss.header then
        add(boss.header, "GameFontNormal", 1, 0.82, 0, n > 0 and 10 or 0)
      else
        local killed = not boss.trash and D.isKilled(boss)
        local txt = boss.trash and ("|cff999999" .. boss.name .. "|r")
          or (killed and "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t " or "")
            .. (boss.num and (boss.num .. ".  ") or "      ") .. boss.name
        if boss == nb then txt = "|TInterface\\ChatFrame\\ChatFrameExpandArrow:12:12|t " .. txt end
        local c = killed and 0.55 or 1
        local rw = add(txt, "GameFontHighlight", boss == nb and 1 or c, boss == nb and 0.82 or c, boss == nb and 0.3 or c, 4)
        rw.boss = boss
        if boss.at or boss.loot or D.inside then
          rw:EnableMouse(true)
          rw.onEnter, rw.onLeave = bossEnter, bossLeave
          rw.onClick = function(self)
            if IsAltKeyDown() then return D.markBoss(self.boss, IsShiftKeyDown()) end
            D.showLoot(self.boss)
          end
        end
        if boss.loot and D.expanded[boss.name] then
          for _, it in ipairs(boss.loot) do
            local id, name, slot, q = it[1], it[2], it[3], it[4]
            if type(id) == "number" then
              local icon = call(C_Item and C_Item.GetItemIconByID or GetItemIcon, id)
              local lr = add(qualityHex(q) .. tostring(name) .. "|r" .. (slot and ("  |cff888888" .. slot .. "|r") or ""),
                "GameFontHighlightSmall", 1, 1, 1, 1, 14, icon or "Interface\\Icons\\INV_Misc_QuestionMark")
              lr:EnableMouse(true)
              lr.itemID, lr.itemName = id, name
              lr.onEnter, lr.onClick = itemEnter, itemClick
            end
          end
        end
      end
    end
    if not D.journalKey then
      add("Loot comes with DungeonJournal (/dj)", "GameFontDisableSmall", nil, nil, nil, 12)
    end
  else
    local quests
    local pages = DJ.pages(inst)
    if #pages > 0 then
      quests = journalQuests(pages)
    else
      quests = QI.forInstance(inst)
      if not quests then
        if not ns.Places.questie() then
          add("Quests come from DungeonJournal or Questie", "GameFontDisableSmall")
        else
          add("Loading ...", "GameFontDisableSmall")
          -- (drawn again when they're read: a moment later, never from inside this drawing)
          QI.build(function()
            C_Timer.After(0, function() if D.frame:IsShown() and D.inst == inst then D.card_() end end)
          end)
        end
      end
    end
    if quests and #quests == 0 then add("None", "GameFontDisableSmall") end
    -- yours (in your log), the ones you can take, the ones done
    local QL = ns.QuestList
    if QL and quests then QL.read() end
    local mine, open, done = {}, {}, {}
    for _, q in ipairs(quests or {}) do
      q.log = QL and q.id and QL.byId(q.id) or nil
      if q.log then mine[#mine + 1] = q elseif q.done then done[#done + 1] = q else open[#open + 1] = q end
    end
    local me = plain(UnitLevel("player")) or 0
    local function group(title, list, kind)
      if #list == 0 then return end
      add(title .. "  |cff999999" .. #list .. "|r", "GameFontNormal", 1, 0.82, 0, n > 0 and 10 or 0)
      for _, q in ipairs(list) do
        local r, g, b = questColor(q.level)
        local txt = (q.level > 0 and ("[" .. q.level .. "] ") or "") .. q.name
        if kind == "mine" then
          txt = txt .. progress(q.log)
        elseif kind == "done" then
          r, g, b = 0.45, 0.45, 0.45
        else
          local req = q.j and tonumber(q.j.requires)
          if req and req > me then txt = txt .. ("  |cffff5050(level %d)|r"):format(req) end
        end
        local rw = add(txt, "GameFontHighlightSmall", r, g, b, 3, 6)
        rw:EnableMouse(true)
        rw.quest = q
        rw.onEnter, rw.onClick = questEnter, questClick
      end
    end
    group("In your log", mine, "mine")
    group("Available", open, "open")
    group("Done", done, "done")
  end
  for i = n + 1, #D.rows do D.rows[i]:Hide() end
  D.contentH = y + 6
  D.content:SetHeight(math.max(10, y + 6))
  local most = math.max(0, D.contentH - (D.scroll:GetHeight() or 0))
  if D.scroll:GetVerticalScroll() > most then D.scroll:SetVerticalScroll(most) end
end

-- the bosses: the journal's when it has the dungeon (its names, Forever's own bosses, their drops),
-- else the game's tables'; each where it is on the map when that's known (on the journal's map: where
-- it has them)
function D.collect(inst)
  local where = D.mapDJ and DJ.where(D.mapDJ) or ns.MapDungeonBosses and ns.MapDungeonBosses[inst[1]] or {}
  local function at(name, aliases)
    local p = where[name]
    for _, a in ipairs(type(aliases) == "table" and aliases or {}) do p = p or where[a] end
    if not p then
      local low = plainName(name)
      for k, v in pairs(where) do
        if plainName(k) == low then p = v end
      end
    end
    if p and not (D.floors and D.floors[p[1]]) then p = nil end
    return p
  end
  local list, num = {}, 0
  local pages = DJ.pages(inst)
  D.journalKey = pages[1] and pages[1].key or nil
  if #pages > 0 then
    for _, pg in ipairs(pages) do
      if #pages > 1 then list[#list + 1] = { header = pg.key } end
      for _, b in ipairs(type(pg.page.bosses) == "table" and pg.page.bosses or {}) do
        if type(b) == "table" and b.trash and type(b.loot) == "table" and #b.loot > 0 then
          -- (a raid's: what its trash drops - no boss, no number, not one to kill)
          list[#list + 1] = { name = "Trash drops", trash = true, loot = b.loot }
        elseif type(b) == "table" and type(b.name) == "string" and not b.trash then
          -- (one of a group - the journal's: under it, no number of its own; the group killed with all of its)
          local of = type(b.childOf) == "string" and b.childOf or nil
          if not of then num = num + 1 end
          list[#list + 1] = { name = b.name, aliases = b.aliases, num = not of and num or nil, sub = of and true or nil,
            at = at(b.name, b.aliases), loot = type(b.loot) == "table" and #b.loot > 0 and b.loot or nil }
          for _, g in ipairs(of and list or {}) do
            if g.name == of and not g.sub then
              g.kids = g.kids or {}
              g.kids[#g.kids + 1] = b.name
            end
          end
        end
      end
    end
  else
    for _, name in ipairs(ns.MapPlaces.bosses and ns.MapPlaces.bosses[inst[1]] or {}) do
      -- (not the game's entry for the whole raid, named as it is)
      if plainName(name) ~= plainName(inst[2]) then
        num = num + 1
        list[#list + 1] = { name = name, num = num, at = at(name) }
      end
    end
  end
  return list
end

-- the journal's floor's first tile (its own pictures: none): what it shows as one of the game's maps
local function firstTile(fd)
  if type(fd.tiles) == "string" and type(GetFileIDFromPath) == "function" then
    local ok, fid = pcall(GetFileIDFromPath, fd.tiles .. "1")
    if ok and tonumber(fid) then return tonumber(fid) end
  end
  local id = tonumber(fd.uiMapID)
  if id and C_Map and C_Map.GetMapArtLayerTextures then
    local files = call(C_Map.GetMapArtLayerTextures, id, 1)
    if type(files) == "table" and tonumber(plain(files[1])) then return tonumber(plain(files[1])) end
  end
end

-- our floors placed in the world (the maps of the game's tiles; the game's maps where DungeonFrames.lua
-- places them; the journal's pictures not): their list, their box, the middle of their heights
function D.placed()
  local floors, frames = D.floors, D.frames
  local box, z0, z1, placed = { math.huge, math.huge, -math.huge, -math.huge }, nil, nil, {}
  for j, fl in ipairs(frames and floors or {}) do
    local b = frames[j]
    if b and not (floors.dj and not fl.part) then
      placed[#placed + 1] = j
      box = { math.min(box[1], b[1]), math.min(box[2], b[2]), math.max(box[3], b[3]), math.max(box[4], b[4]) }
      local a = fl.part
      if a and a[5] then z0, z1 = math.min(z0 or a[5], a[5]), math.max(z1 or a[6], a[6]) end
    end
  end
  return placed, box, z0 and (z0 + z1) / 2
end

-- a point of the world on our floors: { floor, x, y } - the smallest of those it's on (its height, where
-- given, among those at heights), else the nearest, not 60 yards off; nil: none. want: only the floor of
-- that name (where the game's maps draw a place on more floors than the one it's on). Of floors drawn in
-- the same box, the wing's own (Upper Blackrock Spire's: its top)
function D.onFloors(wx, wy, wz, want)
  local frames = D.frames
  -- (floors drawn for us: which one a place is on is known)
  local rm = frames and D.floors and D.floors.own
  if rm then
    local j = nil
    for i, fl in ipairs(want and D.floors or {}) do if fl.name == want then j = i end end
    if not want then j = rm.at(wx, wy, wz) end
    local b = j and frames[j]
    if not b then return end
    local u, v = D.toPicture(b, wx, wy)
    if u < -0.03 or u > 1.03 or v < -0.03 or v > 1.03 then return end
    return { j, clamp(u, 0, 1), clamp(v, 0, 1) }
  end
  local wing = D.inst and D.inst[2]
  local function own(j) return j and wing and D.floors[j].wing == wing end
  local best, bd, area
  for _, j in ipairs((D.placed())) do
    local b, a = frames[j], D.floors[j].part
    local dx, dy = math.max(b[1] - wx, 0, wx - b[3]), math.max(b[2] - wy, 0, wy - b[4])
    local d, ar = dx * dx + dy * dy, (b[3] - b[1]) * (b[4] - b[2])
    if wz and a and a[5] and (wz < a[5] - 20 or wz > a[6] + 20) then d = d + 1e6 end
    if want and D.floors[j].name ~= want then d = math.huge end
    if not bd or d < bd or (d == bd and (ar < area or (ar == area and own(j) and not own(best)))) then
      best, bd, area = j, d, ar
    end
  end
  if bd and bd >= 1e6 then bd = bd - 1e6 end   -- (at a height none is at: as though not given)
  if not best or bd > 60 * 60 then return end
  local u, v = D.toPicture(frames[best], wx, wy)
  return { best, clamp(u, 0, 1), clamp(v, 0, 1) }
end

-- the journal's way in and bosses where our floors aren't its pictures (m: its map of the dungeon, key:
-- its name for it): on the game's own maps, where its floor is one of them (the same picture: matched by
-- the first tile); else where they lie in the world - by its own reckoning of where its pictures are in the
-- world, turned round - on the floor of ours there (the maps of the game's tiles, the game's maps by their
-- place in the world: the smallest of those it's on). Bosses that have a place of ours keep it
function D.borrow(m, key)
  local floors = D.floors
  if not (floors and type(m) == "table" and type(m.floors) == "table") then return end
  local same = {}
  if not floors.dj then
    for i, fd in ipairs(m.floors) do
      local fid = type(fd) == "table" and firstTile(fd)
      for j, fl in ipairs(fid and floors or {}) do
        if type(fl.tiles) == "table" and fl.tiles[1] == fid then same[i] = j end
      end
    end
    -- (its own copies of the game's pictures, as Blackrock Spire's: a floor of its whose bosses are where
    -- ours are on one of our floors, to a hair, is that floor - and only that one)
    local ours, votes = {}, {}
    for _, boss in ipairs(D.bosses or {}) do
      if boss.name and boss.at and floors[boss.at[1]] then ours[plainName(boss.name)] = boss.at end
    end
    for _, b in ipairs(type(m.bosses) == "table" and m.bosses or {}) do
      local i = type(b) == "table" and (tonumber(b.floor) or 1)
      local at = i and not same[i] and type(b.name) == "string" and ours[plainName(b.name)]
      if at and tonumber(b.x) and tonumber(b.y) and math.abs(at[2] - b.x) < 0.003 and math.abs(at[3] - b.y) < 0.003 then
        votes[i] = votes[i] or {}
        votes[i][at[1]] = true
      end
    end
    for i, v in pairs(votes) do
      local j, k = nil, 0
      for f in pairs(v) do j, k = f, k + 1 end
      if k == 1 then same[i] = j end
    end
  end
  -- (floors drawn for us: its floor of the same name - its reckoning of that picture, over that floor's box)
  local ownFor = {}
  for i, fd in ipairs(floors.own and m.floors or {}) do
    local label = type(fd) == "table" and type(fd.label) == "string" and plainName(fd.label)
    for j, fl in ipairs(label and floors or {}) do
      local is = plainName(fl.name) == label
      for _, a in ipairs(fl.aka or {}) do is = is or plainName(a) == label end
      if is then ownFor[i] = j end
    end
  end
  local placed, box, zmid = D.placed()
  -- (a point of its floor i: where on ours - { floor, x, y }; nil: nowhere)
  local function place(i, x, y)
    if same[i] then return { same[i], x, y } end
    if floors.own then
      local j = ownFor[i]
      if not (j and type(key) == "string") then return end
      local wx, wy = DJ.toWorld(key .. "|" .. i, x, y, D.frames[j], nil)
      return wx and D.onFloors(wx, wy, nil, floors[j].name) or nil
    end
    if #placed == 0 then return end
    local fd = m.floors[i]
    local k = type(fd) == "table" and tonumber(fd.uiMapID) or (type(key) == "string" and (key .. "|" .. i))
    if not k then return end
    local wx, wy = DJ.toWorld(k, x, y, box, nil)
    if not wx and zmid then wx, wy = DJ.toWorld(k, x, y, box, zmid) end
    if not wx and type(key) == "string" and #m.floors == 1 then wx, wy = DJ.toWorld(key, x, y, box, nil) end
    if not wx then return end
    return D.onFloors(wx, wy)
  end
  local e = m.entrance
  if type(e) == "table" and tonumber(e.x) and tonumber(e.y) then
    local at = place(tonumber(e.floor) or 1, tonumber(e.x), tonumber(e.y))
    if at then
      D.spotList[#D.spotList + 1] = { kind = "in", label = "Entrance", side = sideOf(e), tip = "The way in", floor = at[1],
        x = at[2], y = at[3] }
    end
  end
  local where = DJ.where(m)
  for _, boss in ipairs(D.bosses) do
    if boss.name and not (boss.at and floors[boss.at[1]] and not floors.dj) and not D.placeOf(boss) then
      local p = where[boss.name]
      for _, a in ipairs(type(boss.aliases) == "table" and boss.aliases or {}) do p = p or where[a] end
      if not p then
        local low = plainName(boss.name)
        for k, v in pairs(where) do if plainName(k) == low then p = v end end
      end
      local at = p and place(p[1], p[2], p[3])
      if at then
        boss.ats = boss.ats or { boss.at }
        boss.ats[#boss.ats + 1] = at
        boss.at = boss.at or at
      end
    end
  end
end

-- bosses' places in the world, where none of the maps of the dungeon has them: Gusso Map's own
-- ([instance mapID] = { [boss] = { x, y, z } }; z nil: not known), and yours, marked standing by them
-- (Alt-click a boss inside, standing by it, found: GussoMapDB.bossMarks) - yours first. On a floor of
-- ours placed in the world, in place of anything else there
local BOSS_PLACES = {
  -- The Barrow Deeps: the five open from the start, where a raid guide's maps of each fight have them
  -- (Skook's, Dec 2026: its map is the game's own minimap tiles of the raid, lined up with the raid to a yard
  -- or two; a boss where the fight starts, to some 10 yards). The four behind the prison door: the room each is
  -- fought in, by the guides (Dec 2026), its middle
  [3052] = {
    ["Chillhowl"] = { 838.4, 265 },
    ["Amethrax"] = { 776.2, -44.1 },
    ["Elder Tangleclaw"] = { 408, -28.3 },
    ["Khalith the Dreadspinner"] = { 1229.9, 285.3 },
    ["Well of Sorrow"] = { 998.1, 583.2 },
    ["Del'lynar Songwood"] = { 982, -100, floor = "Vor'danaar Prison" },       -- the Enfeeblement Chamber
    ["Ravus and Darlissa"] = { 574.5, -113.5, floor = "Vor'danaar Prison" },   -- the Prison of Desire
    ["Sonya Darkhallow"] = { 1043, -446.5, floor = "Vor'danaar Prison" },      -- the Seat of the Raven
    ["Umbrinoth"] = { 1333, -446.5, floor = "Vor'danaar Prison" },             -- the Vault of Chains, past her
  },
  -- Hyjal Summit: where the raids' own minimaps had them, in kills streamed on its first nights (the game's
  -- minimap lined up with the raid by what's on it, to some 20 yards); the last three by the guides (Dec 2026), on
  -- the raid's own floors: the Council on the round platform with the star, Nythus at its broken far end, the Wild
  -- King in the middle of his platform of roots
  [2981] = {
    ["Bandalar"] = { -5050, 4870 },                -- the Rootspire's platform
    ["Old Gloomlurker"] = { -4703, 4662 },         -- the lake by the pit
    ["Gharalis the Abyssal"] = { -4908, 4409, floor = "The Undergrove" },
    ["Kathris the Haunted"] = { -5365, 3702, floor = "The Undergrove" },
    ["Ancient of Decay"] = { -5046, 4530 },        -- the Verdant Labyrinth
    ["Time-Lost Battalion"] = { -5057, 4181 },
    ["Sylvestris Dusksong"] = { -5033, 3871 },
    ["Anara Chillwind"] = { -5316, 5003 },         -- the Southern Peaks
    ["Elder Minderel"] = { -5618, 5138 },
    ["Tracker Stillwind"] = { -5552, 5327 },
    ["Council of Thorns"] = { -5049, 5029, floor = "Emerald Antechamber" },
    ["Nythus the Dreambound"] = { -5049, 5064, floor = "Emerald Antechamber" },
    ["The Wild King"] = { -4792.6, 14273.7, floor = "Dreambound Pinnacle" },
  },
  -- the old ones: where the classic servers' worlds have them (their spawns; a boss called up: where its
  -- summons puts it), each seen on the game's map of it. A boss at one of some places: those ({ {x, y},
  -- ... }); a few at the same few: the middle of those. floor: the one it's on, where the game's maps draw
  -- its place on more. One where another is: a few yards aside
  [309] = { -- Zul'Gurub
    ["High Priestess Jeklik"] = { -12291.9, -1380.1 },
    ["High Priestess Mar'li"] = { -12326.5, -1577.1 },
    ["Edge of Madness"] = { -11901.3, -1906.5 },       -- the brazier that calls one of the four
    ["High Priest Thekal"] = { -11700.8, -1998.9 },
    ["Gahz'ranka"] = { -11685.9, -1781.5 },            -- the pool he's fished up from
    ["High Priestess Arlokk"] = { -11540.7, -1627.7 }, -- her altar, where the gong calls her
    ["Jin'do the Hexxer"] = { -11515.8, -1275.5 },
    ["Hakkar"] = { -11787.4, -1649.3 },
  },
  [531] = { ["Twin Emperors"] = { -8946, 1191 } },    -- Ahn'Qiraj: between the two
  [289] = { -- Scholomance
    ["Jandice Barov"] = { 268.2, 73.6, 95.9, floor = "Chamber of Summoning" },
    ["Rattlegore"] = { 137.1, 171.7, 96, floor = "Chamber of Summoning" },    -- the Great Ossuary
    ["Death Knight Darkreaver"] = { 135.5, 155.2, 92.2, floor = "Chamber of Summoning" },
    ["Kormok"] = { -21.7, 129.4, 83.9 },               -- Ras Frostwhisper's room
  },
  [329] = { -- Stratholme
    ["Jarien and Sothos"] = { 3423.5, -3070.6, 136.5 },   -- the Crimson Throne
    ["Black Guard Swordsmith"] = { 3820.7, -3706.2, 143.5 },
  },
  [230] = { -- Blackrock Depths
    ["Theldren"] = { 644.3, -176, -53.7 },             -- the Ring of Law's gate its bosses come out of
    ["Panzor the Invincible"] = { 1173.8, -187.8, -65.5, floor = "Shadowforge City" },
  },
  [429] = { -- Dire Maul
    ["Isalien"] = { 261.1, -422.2, -120 },             -- Alzzin's
    ["Lord Hel'nurath"] = { -39, 800, -29.5 },         -- Immol'thar's circle, the Dreadsteed called to it
  },
  [90] = { ["Dark Iron Ambassador"] = { -670.9, 686.1, -326.8, floor = "Tinkers' Court" } },   -- Gnomeregan
  [129] = { ["Ragglesnout"] = { 2364.8, 904.5, 28.8 } },            -- Razorfen Downs
  [47] = { ["Blind Hunter"] = { 2200.8, 1978.2, 56.7 } },           -- Razorfen Kraul
  [189] = { -- Scarlet Monastery: the graveyard's three, each at one of the same six (the Forlorn Cloister)
    ["Azshir the Sleepless"] = { 1796.4, 1345 },
    ["Fallen Champion"] = { 1796.4, 1360 },
    ["Ironspine"] = { 1796.4, 1375 },
  },
  [209] = { -- Zul'Farrak
    ["Nekrum Gutchewer"] = { 1882.3, 1176.5, 9 },      -- the pyramid's top, at the end of its fight
    ["Dustwraith"] = { { 1627.5, 1186.9 }, { 1812.8, 943.1 }, { 1912.2, 1215.9 }, { 1922.3, 1013.3 } },
  },
  [109] = { -- Sunken Temple: the six on the ring's balconies, each at one of them
    ["Altar Bosses"] = { { -406.1, 60.3, -67 }, { -406.2, 131.4, -67 }, { -467.2, 26.3, -67 },
      { -467.2, 166.6, -67 }, { -526.2, 129.1, -67 }, { -528.6, 60.4, -67 } },
  },
}
D.BOSS_PLACES = BOSS_PLACES

-- ways in where the journal has none for the dungeon: where the game or a guide's map has them
-- ([instance mapID] = { { name, x, y, side of the label } }; yards), on a floor of ours placed in the world
local WAYS_IN = {
  [3052] = { -- The Barrow Deeps (the same map as its bosses)
    { "Winterspring", 512.2, 697, "left" },
    { "Mount Hyjal", 1206.6, 777.4, "top" },
    { "Blackmaw Hold", 179.2, 164.8, "bottom" },
  },
  [2981] = { { "Entrance", -5047, 5133, "left" } },   -- Hyjal Summit: the west end of the way to the Rootspire
  -- the old raids: the way out the game has at their way in (its area triggers), as their maps draw them
  [249] = { { "Entrance", 29.2, -22.2, "bottom" } },  -- Onyxia's Lair
  [409] = { { "Entrance", 1115.2, -463, "right" } },  -- Molten Core
  [469] = { { "Entrance", -7676.1, -1109.7, "right" } },   -- Blackwing Lair
  [309] = { { "Entrance", -11917, -1221, "top" } },   -- Zul'Gurub
  [509] = { { "Entrance", -8419.6, 1504.3, "right" } },    -- Ruins of Ahn'Qiraj
  [531] = { { "Entrance", -8231.3, 2003.6, "right" } },    -- Ahn'Qiraj Temple
}
D.WAYS_IN = WAYS_IN

function D.waysIn(id)
  for _, s in ipairs(D.spotList or {}) do
    if s.kind == "in" then return end
  end
  for _, w in ipairs(WAYS_IN[id] or {}) do
    local at = D.onFloors(w[2], w[3])
    if at then
      D.spotList[#D.spotList + 1] = { kind = "in", label = w[1], side = w[4],
        tip = w[1] == "Entrance" and "The way in" or ("The way in from " .. w[1]), floor = at[1], x = at[2], y = at[3] }
    end
  end
end

-- the ways between the floors drawn for us (a click: that floor)
function D.links()
  local floors = D.floors
  for _, l in ipairs(floors and floors.own and floors.own.links or {}) do
    local fr, to = D.frames and D.frames[l[1]], floors[l[4]]
    if fr and to then
      local u, v = D.toPicture(fr, l[2], l[3])
      D.spotList[#D.spotList + 1] = { kind = "to", to = l[4], label = "> " .. to.name, side = l[5], tip = "To: " .. to.name, floor = l[1], x = u, y = v }
    end
  end
end

-- a boss's place of ours in the world, if it has one: { x, y, z }, or some
function D.placeOf(boss)
  local ours = D.floors and D.floors.own and D.inst and BOSS_PLACES[D.inst[1]]
  if not ours then return end
  local p = ours[boss.name]
  for _, a in ipairs(type(boss.aliases) == "table" and boss.aliases or {}) do p = p or ours[a] end
  return p
end

function D.places(id)
  local db = ns.db()
  local mine = db and type(db.bossMarks) == "table" and db.bossMarks[tostring(id)]
  mine = type(mine) == "table" and mine or {}
  local ours = BOSS_PLACES[id] or {}
  for _, boss in ipairs(D.bosses or {}) do
    if boss.name and not boss.trash then
      local p, m = mine[boss.name], true
      for _, a in ipairs(type(boss.aliases) == "table" and boss.aliases or {}) do p = p or mine[a] end
      if not p then
        p, m = ours[boss.name], nil
        for _, a in ipairs(type(boss.aliases) == "table" and boss.aliases or {}) do p = p or ours[a] end
      end
      local found, on = {}, {}
      for _, q in ipairs(type(p) == "table" and type(p[1]) == "table" and p or { p }) do
        local at = type(q) == "table" and tonumber(q[1]) and tonumber(q[2])
          and D.onFloors(q[1], q[2], tonumber(q[3]), type(q.floor) == "string" and q.floor or nil)
        if at then
          found[#found + 1], on[at[1]] = at, true
        end
      end
      if #found > 0 then
        local list = {}
        for _, a in ipairs(boss.ats or { boss.at }) do
          if not on[a[1]] then list[#list + 1] = a end
        end
        for _, a in ipairs(found) do list[#list + 1] = a end
        boss.ats, boss.mine = list, m
        if not (boss.at and not on[boss.at[1]]) then boss.at = found[1] end
      end
    end
  end
end

-- a boss marked where you stand (inside its dungeon, found; remove: the mark taken away), its skull then
-- there on the map
function D.markBoss(boss, remove)
  local db = ns.db()
  local inst = D.inst
  if not (db and inst and boss and boss.name and not boss.trash) then return end
  local key = tostring(inst[1])
  local marks = type(db.bossMarks) == "table" and db.bossMarks or {}
  if remove then
    if type(marks[key]) == "table" and marks[key][boss.name] then
      marks[key][boss.name] = nil
      ns.say(boss.name .. ": your mark taken away")
    end
  else
    local Loc = ns.Locate
    local x, y, z = Loc.get(GetTime())
    local d = Loc.doubt and Loc.doubt()
    if D.inside ~= inst[1] then return ns.say("a boss is marked inside its dungeon, standing by it") end
    if not (x and d and d < 15) then
      return ns.say("where you are isn't found yet: turn the camera round slowly, stopping now and then, then Alt-click again")
    end
    local function r(v) return v and math.floor(v * 10 + 0.5) / 10 end
    marks[key] = type(marks[key]) == "table" and marks[key] or {}
    marks[key][boss.name] = { r(x), r(y), r(z), r(d) }
    db.bossMarks = marks
    ns.say(("%s: marked where you stand (%.1f, %.1f), to some %d yards"):format(boss.name, x, y, math.max(1, math.floor(d + 0.5))))
  end
  -- (its place again, everyone's)
  D.bosses = D.collect(inst)
  for _, mk in ipairs(DJ.maps(inst)) do D.borrow(mk[1], mk[2]) end
  D.places(inst[1])
  D.layout()
  D.card_()
end

-- inst: { instance mapID, name, raid, min level, max level } (OpenMapData\Places.lua); opts: floor (the
-- one to show), inside (the instance you're in: kills, the floor you're on)
function D.open(inst, opts)
  if not UI.frame then return end
  opts = opts or {}
  D.build()
  D.inst = inst
  D.floors = D.floorsFor(inst)
  D.mapDJ = D.floors and D.floors.dj or nil
  D.spotList = D.mapDJ and DJ.spots(D.mapDJ, D.floors) or {}
  local asked = opts.floor and D.floors and D.floors[opts.floor] and opts.floor or nil
  D.inside = D.instanceID() == inst[1] and inst[1] or nil
  D.indoors, D.inAt = nil, 0
  D.indoorCheck(GetTime())
  D.frames = D.floors and D.floors.frames or not D.mapDJ and ns.DungeonFrames and ns.DungeonFrames[inst[1]] or nil
  D.youIdx, D.manualAt, D.zoom, D.panX, D.panY, D.panAt, D.drag = nil, nil, 1, 0, 0, nil, nil
  D.levelZ, D.zoomedTo = nil, nil
  D.hereIdx = D.inside and (asked or D.hereFloor(D.floors, inst[1], inst[2])) or nil
  D.bosses = D.collect(inst)
  for _, mk in ipairs(DJ.maps(inst)) do D.borrow(mk[1], mk[2]) end
  D.places(inst[1])
  D.waysIn(inst[1])
  D.links()
  D.expanded = {}
  -- the floor: the one asked for, the one you're on, a wing's own, the way in's (the journal's), else
  -- the first
  local first = asked or D.hereIdx
  if not first and D.floors then
    local want = WING_FLOORS[inst[2]]
    for i, fl in ipairs(D.floors) do
      if fl.wing == inst[2] or (want and fl.name == want) then
        first = i
        break
      end
    end
  end
  local door = D.mapDJ and type(D.mapDJ.entrance) == "table" and tonumber(D.mapDJ.entrance.floor)
  if not first and door and D.floors[door] then first = door end
  Map.away = true
  Hover.clear()
  Marks.layout()
  D.frame:Show()
  UI.title:SetText(inst[2])
  D.show(first or 1)
  D.startLocate()
  D.scroll:SetVerticalScroll(0)
  D.card_()
  sound("IG_QUEST_LOG_OPEN")
end

local function lowerQuest()
  local QL = ns.QuestList
  if QL and QL.over then
    QL.closeDetail()
    QL.lower()
  end
  if D.card then D.card:Show() end
end

function D.close()
  if not (D.frame and D.frame:IsShown()) then return end
  D.stopLocate()
  lowerQuest()
  D.frame:Hide()
  GameTooltip:Hide()
  Map.away = false
  Marks.layout()
  Map.updateTitle()
  sound("IG_QUEST_LOG_CLOSE")
end

-- the map opened in a dungeon: the dungeon's (the setting)
table.insert(ns.hooks.show, function()
  local db = ns.db()
  if not (db and db.dungeonInside) then return end
  local inst, idx = D.here()
  if inst then D.open(inst, { floor = idx }) end
end)

table.insert(ns.hooks.hide, function()
  D.stopLocate()
  if D.frame and D.frame:IsShown() then
    lowerQuest()
    D.frame:Hide()
    Map.away = false
  end
end)

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_END", "BOSS_KILL" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, a1, a2, _, _, a5)
  if event == "ENCOUNTER_END" then
    if a5 == 1 then D.kill(plain(a2), plain(a1)) end
  elseif event == "BOSS_KILL" then
    D.kill(plain(a2), plain(a1))
  else
    D.track()
    -- (into a dungeon, or out of one: followed, or not - a moment after the loading screen)
    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then C_Timer.After(1, D.follow) end
    trk.inst = nil
    -- (in the dungeon, its map open: the floor you've come to)
    if D.frame and D.frame:IsShown() and D.inside and D.inside == D.instanceID()
      and not (ns.Locate and ns.Locate.state == "found") then
      local idx = D.hereFloor(D.floors, D.inst and D.inst[1], D.inst and D.inst[2])
      if idx and idx ~= D.hereIdx then
        D.hereIdx = idx
        D.show(idx)
      end
    end
  end
end)
