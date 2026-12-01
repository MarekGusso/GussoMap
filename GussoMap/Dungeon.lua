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
-- the way in, the ways between the floors), only with the journal installed.
-- Inside, where you are on it (Locate.lua: the game tells addons nothing of it there, so it's measured
-- by the game's navigation to flight masters while the map is open): your arrow on the floor you're on,
-- the map following you from floor to floor (turned by hand, it stays a while). The floor you're on is
-- marked also by the game's names for the place you're in (DungeonFrames.lua). A map the journal drew
-- (Forever's own dungeons) learns where it lies from where you've been on it: the way in as you come in,
-- a boss as it falls, where you Shift+click (you stand there). The wheel zooms (Shift+wheel or the arrows:
-- the floors), a drag moves it; right-click or "< Back" goes back to the world.

local _, ns = ...
local Geo, UI, Map, Marks, Hover = ns.Geo, ns.UI, ns.Map, ns.Marks, ns.Hover
local plain, call, clamp, sound = ns.plain, ns.call, ns.clamp, ns.sound

ns.DEFAULTS.dungeonInside = true
ns.DEFAULTS.dungeonLocate = true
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

-- its map of a dungeon (one, else none): { floors = { { texture, texRight, texBottom, label } }, bosses =
-- { { name, floor, x, y } }, entrance, transitions, turnins }; x, y on the picture, 0..1
function DJ.map(inst)
  local dj = DJ.get()
  local maps = dj and type(dj.DUNGEON_MAPS) == "table" and dj.DUNGEON_MAPS
  if not maps then return end
  local want, names = wanted(inst)
  local found, n = nil, 0
  for key, m in pairs(maps) do
    if type(m) == "table" and isNamed(dj, key, want, names) then found, n = m, n + 1 end
  end
  if n == 1 then return found end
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
-- journal's, a picture each, { name, pic, r, b } (the list's .dj: the journal's map). (nil: none)
local djFloors = {}
function D.floorsFor(inst)
  local own = ns.MapDungeonMaps and ns.MapDungeonMaps[inst[1]]
  if own and #own > 0 then return own end
  local m = DJ.map(inst)
  if not (m and type(m.floors) == "table" and #m.floors > 0) then return end
  if djFloors[m] then return djFloors[m] end
  local floors = { dj = m }
  for i, fl in ipairs(m.floors) do
    if type(fl) ~= "table" or type(fl.texture) ~= "string" then return end   -- (its pictures only)
    floors[i] = { name = type(fl.label) == "string" and fl.label or nil, pic = fl.texture,
      r = tonumber(fl.texRight) or 1, b = tonumber(fl.texBottom) or 1 }
  end
  djFloors[m] = floors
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
    add(fl.name, i)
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

-- the floors the game's name for where you are points to (the place, the minimap's): { floor = true }
local function namedFloors(key, floors)
  local idx, out = namesOf(key, floors), {}
  for _, n in ipairs({ plain(call(GetSubZoneText)), plain(call(GetMinimapZoneText)) }) do
    local set = type(n) == "string" and n ~= "" and idx[plainName(n)]
    for i in pairs(set or {}) do out[i] = true end
  end
  return out
end

-- the floor you're on: by the name of the map you're on, or of the place (and the places on each floor,
-- DungeonFrames.lua), or its place among the game's floors
function D.hereFloor(floors, key)
  if not floors then return end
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
      if same(fl.name, n) then return i end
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
  if order and not floors.dj and type(members) == "table" and #members == #floors then return order end
end

-- the dungeon you're in: its entry (the wing, where it has wings), the floor you're on, its ID
function D.here()
  local id = D.instanceID()
  if not id then return end
  local list = {}
  for _, e in ipairs(ns.MapPlaces and ns.MapPlaces.instances or {}) do
    for _, inst in ipairs(e[4]) do
      if inst[1] == id then list[#list + 1] = inst end
    end
  end
  if #list == 0 then return end
  local inst = list[1]
  local floors = D.floorsFor(inst)
  local idx = D.hereFloor(floors, inst[1])
  local fl = idx and floors[idx]
  if fl and #list > 1 then
    for _, c in ipairs(list) do
      if fl.wing == c[2] or WING_FLOORS[c[2]] == fl.name then inst = c end
    end
  end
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
  return false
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
  D.none = area:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  D.none:SetPoint("CENTER", area, "CENTER", 0, 0)
  D.none:SetWidth(360)
  area:SetScript("OnSizeChanged", function() if f:IsShown() then D.layout() end end)
  -- the wheel zooms (round the cursor; with Shift it turns the floors), a drag moves it, Shift+click puts
  -- you where you stand (Locate.lua: a map drawn by the journal learns where it lies), right-click: back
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
    local d = D.drag
    D.drag = nil
    if button == "LeftButton" and d and not d.moved and IsShiftKeyDown() then D.markHere() end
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
  D.you = you
  f:SetScript("OnHide", function()
    if ns.Locate then ns.Locate.stop() end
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
    if not b.header and not D.isKilled(b) then return b end
  end
end

-- the floor's picture, fitted to the area; its bosses on it
function D.layout()
  local floors = D.floors
  local fl = floors and floors[D.floorIdx]
  local aw, ah = D.area:GetWidth() or 0, D.area:GetHeight() or 0
  D.credit:SetShown(fl ~= nil and fl.pic ~= nil)
  if not fl or aw < 50 or ah < 50 then
    D.art:Hide()
    D.none:SetText("The game has no map of this dungeon" .. (DJ.get() and ""
      or "\n\n|cff999999Maps of the new dungeons come with DungeonJournal (/dj)|r"))
    D.none:SetShown(not fl)
    for _, p in ipairs(D.pins) do p:Hide() end
    for _, b in ipairs(D.spots) do b:Hide() end
    return
  end
  D.none:Hide()
  local s = math.min(aw / PIC_W, ah / PIC_H) * (D.zoom or 1)
  local w, h = PIC_W * s, PIC_H * s
  local art = D.art
  art:SetSize(w, h)
  D.place()
  -- the journal's picture of it (the top left of its texture: r across, b down), else the game's tiles
  if fl.pic then
    D.pic:SetTexture(fl.pic, nil, nil, "TRILINEAR")
    D.pic:SetTexCoord(0, fl.r or 1, 0, fl.b or 1)
    D.pic:Show()
  else
    D.pic:Hide()
  end
  for i, t in ipairs(D.tiles) do
    local fid = not fl.pic and fl.tiles and fl.tiles[i]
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
  -- the bosses on this floor: killed ones checked and dim, the next one lit
  local n, nb = 0, nextBoss()
  for _, boss in ipairs(D.bosses) do
    local at = boss.at
    if at and at[1] == D.floorIdx then
      n = n + 1
      local p = pinFor(n)
      p.boss = boss
      boss.pin = p
      local killed = D.isKilled(boss)
      p.num:SetText(boss.num)
      p.check:SetShown(killed)
      if p.icon.SetDesaturated then p.icon:SetDesaturated(killed) end
      p.icon:SetAlpha(killed and 0.6 or 1)
      if boss == nb then p.glow:SetVertexColor(1, 0.82, 0.3, 0.95) else p.glow:SetVertexColor(0, 0, 0, 0.75) end
      p:ClearAllPoints()
      p:SetPoint("CENTER", art, "TOPLEFT", at[2] * w, -at[3] * h)
      p:Show()
    else
      boss.pin = nil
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
-- zoomed and moved: the picture bigger than the area, moved by a drag (never off it), round the cursor
-- as the wheel turns
---------------------------------------------------------------------------------------------------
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
  local z = clamp(z0 * ZOOM_STEP ^ delta, 1, ZOOM_MAX)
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
-- a place (yards: x north, y west) on a floor's picture, 0..1 across and down (a box of the world it
-- shows; or, learnt, fr.aff: u = a x + b y + c, v = d x + e y + f)
function D.toPicture(fr, x, y)
  local m = fr.aff
  if m then return m[1] * x + m[2] * y + m[3], m[4] * x + m[5] * y + m[6] end
  local u = (fr[4] - y) / (fr[4] - fr[2])
  local v = (fr[3] - x) / (fr[3] - fr[1])
  if fr[5] then u, v = fr[5] + u * (fr[7] - fr[5]), fr[6] + v * (fr[8] - fr[6]) end
  return u, v
end

-- the floor you're on: of the floors whose picture has you, the one the game's name for the place says,
-- else the one shown, else the smallest
function D.floorAt(x, y)
  local frames, here = D.frames, {}
  for i, fr in ipairs(frames or {}) do
    if fr and fr.aff then
      local u, v = D.toPicture(fr, x, y)
      if u >= -0.03 and u <= 1.03 and v >= -0.03 and v <= 1.03 then here[#here + 1] = i end
    elseif fr and x >= fr[1] - 5 and x <= fr[3] + 5 and y >= fr[2] - 5 and y <= fr[4] + 5 then
      here[#here + 1] = i
    end
  end
  if #here <= 1 then return here[1] end
  local named = namedFloors(D.inst[1], D.floors)
  local pick
  for _, i in ipairs(here) do
    if named[i] and (not pick or i == D.floorIdx) then pick = i end
  end
  if pick then return pick end
  for _, i in ipairs(here) do
    if i == D.floorIdx then return i end
  end
  local best, area
  for _, i in ipairs(here) do
    local fr = frames[i]
    local a = fr.aff and math.huge or (fr[3] - fr[1]) * (fr[4] - fr[2])
    if not area or a < area then best, area = i, a end
  end
  return best
end

---------------------------------------------------------------------------------------------------
-- a map the journal drew (Forever's own dungeons): where it lies in the dungeon's world isn't known, so
-- it's learnt from where you've been on it: you at the way in as you came in, at a boss as it fell, and
-- where you Shift+click (you stand there). Two places on a floor, and you're shown on it (turned and
-- scaled to them); more, and it fits them better (as drawn: stretched, skewed). Kept for every run after
--   db.dungeonPoints[mapID][floor] = { { x, y (yards), u, v (on the picture), w (how sure), k (how) }, ... }
---------------------------------------------------------------------------------------------------
local POINTS = 24          -- kept a floor (the oldest of a kind let go)

-- solved by Gauss's elimination: A (n x n, row by row) p = b
local function solveN(A, b, n)
  for c = 1, n do
    local piv, best = c, math.abs(A[(c - 1) * n + c])
    for r = c + 1, n do
      local v = math.abs(A[(r - 1) * n + c])
      if v > best then piv, best = r, v end
    end
    if best < 1e-12 then return end
    if piv ~= c then
      for k = 1, n do A[(c - 1) * n + k], A[(piv - 1) * n + k] = A[(piv - 1) * n + k], A[(c - 1) * n + k] end
      b[c], b[piv] = b[piv], b[c]
    end
    for r = c + 1, n do
      local f = A[(r - 1) * n + c] / A[(c - 1) * n + c]
      for k = c, n do A[(r - 1) * n + k] = A[(r - 1) * n + k] - f * A[(c - 1) * n + k] end
      b[r] = b[r] - f * b[c]
    end
  end
  local p = {}
  for r = n, 1, -1 do
    local v = b[r]
    for k = r + 1, n do v = v - A[(r - 1) * n + k] * p[k] end
    p[r] = v / A[(r - 1) * n + r]
  end
  return p
end

-- least squares over rows { coefficients..., the value, its weight }
local function fitRows(rows, n)
  local A, b = {}, {}
  for k = 1, n * n do A[k] = 0 end
  for k = 1, n do b[k] = 0 end
  for _, r in ipairs(rows) do
    local w = r[n + 2]
    for i = 1, n do
      b[i] = b[i] + w * r[i] * r[n + 1]
      for j = 1, n do A[(i - 1) * n + j] = A[(i - 1) * n + j] + w * r[i] * r[j] end
    end
  end
  return solveN(A, b, n)
end

-- a floor's frame from its places: turned and scaled (two or three places; a picture has north where it
-- likes, and its world mirrored: u = a x + b y + c, v = b x - a y + d), else (four or more) as drawn
local function fitFloor(points)
  if #points < 2 then return end
  -- (the world's yards are thousands: taken from the places' middle, so the sums stay sound)
  local ox, oy = 0, 0
  for _, p in ipairs(points) do ox, oy = ox + p.x, oy + p.y end
  ox, oy = ox / #points, oy / #points
  local m
  if #points >= 4 then
    local ru, rv = {}, {}
    for _, p in ipairs(points) do
      ru[#ru + 1] = { p.x - ox, p.y - oy, 1, p.u, p.w or 1 }
      rv[#rv + 1] = { p.x - ox, p.y - oy, 1, p.v, p.w or 1 }
    end
    local a, d = fitRows(ru, 3), fitRows(rv, 3)
    if a and d then m = { a[1], a[2], a[3], d[1], d[2], d[3] } end
  end
  if not m then
    local rows = {}
    for _, p in ipairs(points) do
      local x, y = p.x - ox, p.y - oy
      rows[#rows + 1] = { x, y, 1, 0, p.u, p.w or 1 }
      rows[#rows + 1] = { -y, x, 0, 1, p.v, p.w or 1 }
    end
    local q = fitRows(rows, 4)
    if not q then return end
    m = { q[1], q[2], q[3], q[2], -q[1], q[4] }
  end
  -- (back from the middle: c -= a ox + b oy)
  m[3] = m[3] - m[1] * ox - m[2] * oy
  m[6] = m[6] - m[4] * ox - m[5] * oy
  -- a fit that makes no sense (all the places on one spot, a scale of nothing): none
  local det = m[1] * m[5] - m[2] * m[4]
  if det ~= det or math.abs(det) < 1e-12 then return end
  return { aff = m, learnt = #points }
end

-- the frames a journal's map has learnt (nil: none yet)
function D.learntFrames(key, floors)
  local db = ns.db()
  local all = db and db.dungeonPoints and db.dungeonPoints[key]
  if not all then return end
  local out, any = {}, false
  for i = 1, #(floors or {}) do
    out[i] = all[i] and fitFloor(all[i]) or false
    if out[i] then any = true end
  end
  return any and out or nil
end

-- where the dungeon lies, as far as is known: the middle of the places you've been
local function learntMiddle(key)
  local db = ns.db()
  local all = db and db.dungeonPoints and db.dungeonPoints[key]
  local x, y, n = 0, 0, 0
  for _, list in pairs(all or {}) do
    for _, p in ipairs(list) do x, y, n = x + p.x, y + p.y, n + 1 end
  end
  if n > 0 then return { x / n, y / n } end
end

-- a place you've been on a floor of it: kept, the frames learnt again (a place of the same kind as one
-- kept, very near it on the picture: the two as one)
function D.learn(key, floor, x, y, u, v, w, kind)
  local db = ns.db()
  if not (db and key and floor) then return end
  db.dungeonPoints = db.dungeonPoints or {}
  local all = db.dungeonPoints[key] or {}
  db.dungeonPoints[key] = all
  local list = all[floor] or {}
  all[floor] = list
  for i = #list, 1, -1 do
    local p = list[i]
    if p.k == kind and math.abs(p.u - u) < 0.01 and math.abs(p.v - v) < 0.01 then table.remove(list, i) end
  end
  list[#list + 1] = { x = x, y = y, u = u, v = v, w = w, k = kind }
  while #list > POINTS do table.remove(list, 1) end
  if D.inst and D.inst[1] == key and D.mapDJ then
    D.frames = D.learntFrames(key, D.floors)
    if D.frame and D.frame:IsShown() then D.layout() end
  end
end

-- Shift+click on the map: you stand there (where you've been found)
function D.markHere()
  local L, x, y = ns.Locate, nil, nil
  if L and L.raw then x, y = L.raw() end
  if not (D.inside and D.mapDJ and D.floorIdx) then return end
  if not x then
    ns.say("Not found yet - a moment, then Shift+click where you stand again.")
    return
  end
  local cx, cy = GetCursorPosition()
  local sc = D.art:GetEffectiveScale()
  local l, t, w, h = D.art:GetLeft(), D.art:GetTop(), D.art:GetWidth(), D.art:GetHeight()
  if not (l and t and w and h and w > 0 and h > 0) then return end
  local u, v = (cx / sc - l) / w, (t - cy / sc) / h
  if u < 0 or u > 1 or v < 0 or v > 1 then return end
  D.learn(D.inst[1], D.floorIdx, x, y, u, v, 2, "you")
  sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
end

-- the dungeon's entrance's continent (0, 1)
local function continentOf(inst)
  for _, e in ipairs(ns.MapPlaces and ns.MapPlaces.instances or {}) do
    for _, c in ipairs(e[4]) do
      if c == inst or c[1] == inst[1] then return e[1] end
    end
  end
end

-- finding you started as the map opens inside (the setting), stopped as it closes (D.frame's OnHide)
function D.startLocate()
  if not ns.Locate then return end
  local db = ns.db()
  if not (D.inside and D.floors and db and db.dungeonLocate ~= false) then return ns.Locate.stop() end
  -- (a journal's map: where its dungeon lies, as learnt; else found first, and the map learns it)
  local boxes = not D.mapDJ and D.frames or nil
  ns.Locate.start(D.inst[1], boxes, continentOf(D.inst), { center = D.mapDJ and learntMiddle(D.inst[1]) or nil })
end

local WHERE = {
  learn = "|cffffd100Shift+click where you stand|r |cff999999- this map doesn't know where it lies yet: twice, a bit apart, and you're on it|r",
  learn1 = "|cffffd100Once more:|r |cff999999Shift+click where you stand, a bit further on|r",
  finding = "|cff999999Finding where you are...|r",
  paused = "|cff999999The game guides you elsewhere: where you are isn't measured|r",
  none = "|cff999999No flight master answers: where you are can't be found here|r",
}
local function sayWhere(text)
  local w = D.where
  if w.said == text then return end
  w.said = text
  w.text:SetText(text or "")
  w:SetWidth(math.max(10, (w.text:GetStringWidth() or 0) + 4))
  w:SetShown(text ~= nil)
  w:EnableMouse(text ~= nil and text:find("You: ", 1, true) == 1)
end

-- each frame while the map's open: the arrow where you are, the map on your floor
function D.locate(now)
  local you, L = D.you, ns.Locate
  if not (you and L and L.running and (D.frames or D.mapDJ) and D.inst and L.key == D.inst[1]) then
    if you then you:Hide() end
    if D.where then sayWhere(nil) end
    return
  end
  local x, y, _, face = L.get(now)
  if not x then
    you:Hide()
    sayWhere(WHERE[L.state])
    return
  end
  -- (a journal's map that hasn't learnt where it lies, on the floor shown: Shift+click where you stand)
  if D.mapDJ and not (D.frames and D.frames[D.floorIdx]) then
    you:Hide()
    local db = ns.db()
    local pts = db and db.dungeonPoints and db.dungeonPoints[D.inst[1]]
    local n = pts and pts[D.floorIdx] and #pts[D.floorIdx] or 0
    sayWhere(n == 1 and WHERE.learn1 or WHERE.learn)
    return
  end
  local idx = D.floorAt(x, y)
  D.youIdx = idx
  local byHand = D.manualAt and now - D.manualAt < FOLLOW_AFTER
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
    sayWhere(fl and ("You: " .. (fl.name or ("floor " .. idx)) .. "  |cff999999(click)|r") or nil)
    return
  end
  sayWhere(nil)
  local u, v = D.toPicture(fr, x, y)
  local w, h = D.art:GetWidth() or 0, D.art:GetHeight() or 0
  local px, py = clamp(u, 0, 1) * w, clamp(v, 0, 1) * h
  you:ClearAllPoints()
  you:SetPoint("CENTER", D.art, "TOPLEFT", px, -py)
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
  local since = L.foundAt and now - L.foundAt
  if since and since < 1.2 then
    local p = since / 1.2
    you.ping:SetSize(16 + 90 * p, 16 + 90 * p)
    you.ping:SetAlpha((1 - p) * 0.9)
    you.ping:Show()
  else
    you.ping:Hide()
  end
  you:Show()
end

-- /gmap where: how finding you goes, in the chat (what to send when it doesn't)
function D.report()
  local L, say = ns.Locate, ns.say
  local inst, idx, id = D.here()
  if not id then return say("not in a dungeon or raid") end
  local floors = inst and D.floorsFor(inst)
  local kind = not floors and "no map" or floors.dj and "the journal's map" or "the game's map"
  say(("%s (%d): %s, %d floor(s); the floor by its names: %s"):format(inst and inst[2] or "?", id, kind, floors and #floors or 0,
    tostring(idx)))
  local db = ns.db()
  local pts = db and db.dungeonPoints and db.dungeonPoints[id]
  if floors and floors.dj then
    local n = {}
    for i = 1, #floors do n[#n + 1] = tostring(pts and pts[i] and #pts[i] or 0) end
    say("places learnt, a floor: " .. table.concat(n, ", "))
  end
  if not (L and L.running) then return say("finding you: off (it runs while the dungeon's map is open)") end
  local i = L.info()
  say(("finding you: %s, %d believed, %d doubted in a row, turn %.2f s; flight masters: %s"):format(L.state, i.good,
    i.doubts, i.lag, i.flights))
  if i.x then say(("you: %.1f, %.1f, %.1f (to %.1f yards); on floor %s"):format(i.x, i.y, i.z, L.doubt() or -1, tostring(D.youIdx))) end
end

table.insert(ns.hooks.tick, function(now)
  if D.frame and D.frame:IsShown() then
    dragging(now)
    D.locate(now)
  end
end)

table.insert(ns.hooks.setting, function(key)
  if key ~= "dungeonLocate" or not (D.frame and D.frame:IsShown()) then return end
  local db = ns.db()
  if db.dungeonLocate == false then
    if ns.Locate then ns.Locate.stop() end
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
  local p = self.boss.pin
  if p and p:IsShown() then p.glow:SetVertexColor(1, 0.82, 0.3, 0.9) end
  if self.boss.loot then
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(self.boss.name, 1, 0.82, 0)
    GameTooltip:AddLine(D.expanded[self.boss.name] and "Click: hide the loot" or "Click: loot", 0.6, 0.8, 1)
    GameTooltip:Show()
  end
end

local function bossLeave()
  D.layout()   -- (the lit skull back as it was)
end

-- a boss's drops, opened under it in the card (and its floor turned to)
function D.showLoot(boss)
  if boss.at and boss.at[1] ~= D.floorIdx then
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

-- a quest's page over the card: yours as in the quest list, else what's known of it
local function questClick(self)
  local q, QL = self.quest, ns.QuestList
  if not QL then return end
  -- (the card put away under the page: nothing of it shows through; back, it's there again)
  local back = function()
    D.card:Show()
    if D.frame:IsShown() then D.card_() end
  end
  D.card:Hide()
  GameTooltip:Hide()
  if q.log then
    QL.open(q.log, back)
  else
    QL.openInfo(QL.questInfo(q.id, q.j), back)
  end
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
        local killed = D.isKilled(boss)
        local txt = (killed and "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t " or "") .. boss.num .. ".  " .. boss.name
        if boss == nb then txt = "|TInterface\\ChatFrame\\ChatFrameExpandArrow:12:12|t " .. txt end
        local c = killed and 0.55 or 1
        local rw = add(txt, "GameFontHighlight", boss == nb and 1 or c, boss == nb and 0.82 or c, boss == nb and 0.3 or c, 4)
        rw.boss = boss
        if boss.at or boss.loot then
          rw:EnableMouse(true)
          rw.onEnter, rw.onLeave = bossEnter, bossLeave
          rw.onClick = function(self) D.showLoot(self.boss) end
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
        if type(b) == "table" and type(b.name) == "string" then
          num = num + 1
          list[#list + 1] = { name = b.name, aliases = b.aliases, num = num, at = at(b.name, b.aliases),
            loot = type(b.loot) == "table" and #b.loot > 0 and b.loot or nil }
        end
      end
    end
  else
    for _, name in ipairs(ns.MapPlaces.bosses and ns.MapPlaces.bosses[inst[1]] or {}) do
      num = num + 1
      list[#list + 1] = { name = name, num = num, at = at(name) }
    end
  end
  return list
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
  D.spotList = D.mapDJ and DJ.spots(D.mapDJ, D.floors) or nil
  local asked = opts.floor and D.floors and D.floors[opts.floor] and opts.floor or nil
  D.inside = D.instanceID() == inst[1] and inst[1] or nil
  D.frames = (D.mapDJ and D.learntFrames(inst[1], D.floors)) or (not D.mapDJ and ns.DungeonFrames and ns.DungeonFrames[inst[1]]) or nil
  D.youIdx, D.manualAt, D.zoom, D.panX, D.panY, D.panAt, D.drag = nil, nil, 1, 0, 0, nil, nil
  D.hereIdx = D.inside and (asked or D.hereFloor(D.floors, inst[1])) or nil
  D.bosses = D.collect(inst)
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
  if ns.Locate then ns.Locate.stop() end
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
  if ns.Locate then ns.Locate.stop() end
  if D.frame and D.frame:IsShown() then
    lowerQuest()
    D.frame:Hide()
    Map.away = false
  end
end)

-- a journal's map learning where it lies, by itself: you found a moment in the background (Locate.lua)
-- as you come in, standing at its way in (if you haven't moved yet), and as a boss falls, near it
local enteredAt, movedAt = 0, 0
local function learnHere(place, w, kind, still)
  local db = ns.db()
  if not (ns.Locate and db and db.dungeonLocate ~= false and place) then return end
  local inst = D.here()
  local floors = inst and D.floorsFor(inst)
  if not (floors and floors.dj) then return end
  local key = inst[1]
  ns.Locate.start(key, nil, continentOf(inst), { background = true, time = 8, center = learntMiddle(key),
    found = function(x, y)
      if still and (movedAt > enteredAt or (plain(call(GetUnitSpeed, "player")) or 0) > 0) then return end
      D.learn(key, place.floor or 1, x, y, place.x, place.y, w, kind)
    end })
end

local function journalPlaces()
  local inst = D.here()
  local floors = inst and D.floorsFor(inst)
  return floors and floors.dj
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_END", "BOSS_KILL",
  "PLAYER_STARTED_MOVING" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, a1, a2, _, _, a5)
  if event == "PLAYER_STARTED_MOVING" then
    movedAt = GetTime()
    return
  end
  if event == "ENCOUNTER_END" or event == "BOSS_KILL" then
    if event == "BOSS_KILL" or a5 == 1 then
      D.kill(plain(a2), plain(a1))
      -- (a boss of a journal's map fallen: you're near where it stood)
      local m, name = journalPlaces(), plain(a2)
      for _, b in ipairs(m and type(m.bosses) == "table" and m.bosses or {}) do
        if type(b) == "table" and same(b.name, name) and b.x and b.y then
          learnHere({ floor = b.floor, x = b.x, y = b.y }, 0.7, "boss")
          break
        end
      end
    end
  else
    -- (come into a dungeon with a journal's map, not by a reload: at its way in, a moment after)
    if event == "PLAYER_ENTERING_WORLD" and not a1 and not a2 then
      enteredAt = GetTime()
      local m = journalPlaces()
      if m and type(m.entrance) == "table" and m.entrance.x then
        local e = m.entrance
        C_Timer.After(1, function() learnHere({ floor = e.floor, x = e.x, y = e.y }, 1, "in", true) end)
      end
    end
    D.track()
    -- (in the dungeon, its map open: the floor you've come to)
    if D.frame and D.frame:IsShown() and D.inside and D.inside == D.instanceID()
      and not (ns.Locate and ns.Locate.state == "found") then
      local idx = D.hereFloor(D.floors, D.inst and D.inst[1])
      if idx and idx ~= D.hereIdx then
        D.hereIdx = idx
        D.show(idx)
      end
    end
  end
end)
