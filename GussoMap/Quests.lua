-- Gusso Map: your quests beside the map (the book in the title bar shows and hides the list).
--   Quests: by zone as your quest log has them, in your level's colours, what's left to do under each;
--     a tracked quest lit, the one you're navigating to with an arrow, an item the auction house
--     sells with a coin; an item a quest has you use, with its icon: a click uses it (out of combat)
--   Done: the finished ones by where they're handed in (the zone you're in first)
--   Auction: what your quests still need that can be bought (not bound: cloth, pages ...)
-- The box over the list finds a quest by its name, what it wants (an item, a mob: its objectives), its
-- zone or who takes it; an item by its name.
-- A click on a quest: its text, objectives and rewards, and the map on its icons (Questie's: where
-- to hand it in once it's done, else its objectives). There it can be tracked, navigated to (the
-- game's waypoint and arrow at the nearest of its places), shared with the group or abandoned;
-- right-click gives the same as a menu, Shift+click its link in chat. A dungeon's quests open over its
-- card the same way; one you haven't got shows where it's taken and handed in, its rewards, and the
-- way to its giver (Questie's and DungeonJournal's data). Where Questie shows nothing for a quest of
-- yours (a quest it doesn't know, its objectives' icons off in its settings, an objective it can't
-- place), the game's own place for it, as Blizzard's map has it: a marker there, and the page and the
-- navigation go there. The quest navigated to sits on the map on Blizzard's gold ring. Blizzard's quest
-- log and map are never opened or changed (only the game's quest functions; an item used through
-- Blizzard's own button for it), so nothing here can make the game report "Interface action failed".
-- Which item an objective wants comes from Questie's database.

local _, ns = ...
local Geo, View, V, UI, Marks, Hover, Pins, Over = ns.Geo, ns.View, ns.V, ns.UI, ns.Marks, ns.Hover, ns.Pins, ns.Over
local plain, call, clamp, sound, say = ns.plain, ns.call, ns.clamp, ns.sound, ns.say
local MEDIA = ns.MEDIA

ns.DEFAULTS.questList = true
ns.DEFAULTS.questTab = "all"

local Q = { rows = {}, drows = {}, itemCache = {}, turnCache = {}, log = {}, ah = {}, done = {}, filter = "" }
ns.QuestList = Q
local W = 252                            -- the list's width
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t "
local COIN = " |TInterface\\MoneyFrame\\UI-GoldIcon:11:11|t"

-- money as the game writes it (gold, silver, copper, each with its coin): its own way, whichever this
-- client has; else written here the same way
local function moneyText(copper)
  local s = call(GetMoneyString, copper, true)
  if type(s) ~= "string" or s == "" then s = call(C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString, copper) end
  if type(s) ~= "string" or s == "" then s = call(GetCoinTextureString, copper) end
  if type(s) == "string" and s ~= "" then return s end
  local g, sv, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t" end
  if sv > 0 then out[#out + 1] = sv .. "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t" end
  if c > 0 or #out == 0 then out[#out + 1] = c .. "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t" end
  return table.concat(out, " ")
end
local ARROW = "|TInterface\\ChatFrame\\ChatFrameExpandArrow:12:12|t"
local AH = { 0.45, 0.8, 1 }              -- (what the auction house sells: light blue, with a coin)

local function text(v)
  v = plain(v)
  if type(v) == "string" and v ~= "" then return v end
end
local function num(v)
  v = plain(v)
  if type(v) == "number" then return v end
end

local function questieModule(name)
  local loader = _G.QuestieLoader
  if not loader then return end
  local ok, m = pcall(loader.ImportModule, loader, name)
  if ok and type(m) == "table" then return m end
end

-- Questie's database: LibQuestieDB, else QuestieDB's queries
local function questGet(id, key)
  local db = type(LibQuestieDB) == "table" and LibQuestieDB.Quest
  if type(db) == "table" and db.Get then return call(db.Get, id, key) end
  local QDB = questieModule("QuestieDB")
  if QDB and QDB.QueryQuestSingle then return call(QDB.QueryQuestSingle, id, key) end
end
local function entityGet(kind, id, key)
  local db = type(LibQuestieDB) == "table" and LibQuestieDB[kind]
  if type(db) == "table" and db.Get then return call(db.Get, id, key) end
  local QDB = questieModule("QuestieDB")
  local fn = QDB and (kind == "Npc" and QDB.QueryNPCSingle or QDB.QueryObjectSingle)
  if fn then return call(fn, id, key) end
end

local function difficulty(level)
  if level and level > 0 and GetQuestDifficultyColor then
    local c = call(GetQuestDifficultyColor, level)
    if type(c) == "table" and c.r then return c.r, c.g, c.b end
  end
  return 1, 0.82, 0
end

local function qualityHex(quality)
  local c = type(ITEM_QUALITY_COLORS) == "table" and quality and ITEM_QUALITY_COLORS[quality]
  return type(c) == "table" and type(c.hex) == "string" and c.hex or "|cffffffff"
end

---------------------------------------------------------------------------------------------------
-- the auction house: an open item objective whose item isn't bound (others can sell it)
---------------------------------------------------------------------------------------------------
-- an item's name, quality and bind type (0 none, 1 pickup, 2 equip, 3 use, 4 quest); nothing until
-- the game has it (then it's asked for)
local function itemInfo(id)
  local r = { call(C_Item and C_Item.GetItemInfo or GetItemInfo, id) }
  if not text(r[1]) then
    call(C_Item and C_Item.RequestLoadItemDataByID, id)
    return
  end
  return r[1], num(r[3]), num(r[14]), r[2]
end
Q.itemInfo = itemInfo

-- the items a quest's objectives want (Questie's objectives: { ..., items = { { id, ... } } })
local function questieItems(id)
  local c = Q.itemCache[id]
  if c then return c end
  local obj = questGet(id, "objectives")
  local ids = {}
  if type(obj) == "table" then
    for _, it in ipairs(type(obj[3]) == "table" and obj[3] or {}) do
      if type(it) == "table" and num(it[1]) then ids[#ids + 1] = it[1] end
    end
    Q.itemCache[id] = ids
  end
  return ids
end

-- "Silk Cloth: 3/10" -> "Silk Cloth"
local function objectiveItem(s)
  local name = s:match("^(.-):%s*%d+%s*/%s*%d+%s*$") or s:match("^%d+%s*/%s*%d+%s+(.-)%s*$") or s
  return (name:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function findItem(ids, name, onlyOne)
  local lower = name:lower()
  for _, id in ipairs(ids) do
    local n = itemInfo(id)
    if n and n:lower() == lower then return id end
  end
  if onlyOne and #ids == 1 then return ids[1] end
  local id = call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, name)
  if num(id) then return id end
end

local SELLABLE = { [0] = true, [2] = true, [3] = true }
local function markAH(q)
  local out, count = {}, 0
  for _, o in ipairs(q.objectives) do
    if o.type == "item" then count = count + 1 end
  end
  if count == 0 then return out end
  local ids = questieItems(q.id)
  for _, o in ipairs(q.objectives) do
    if o.type == "item" and not o.done then
      local id = findItem(ids, objectiveItem(o.text), count == 1)
      local name, quality, bind
      if id then name, quality, bind = itemInfo(id) end
      if name and bind and SELLABLE[bind] then
        o.ah = { id = id, name = name, quality = quality, have = o.have, need = o.need, quest = q }
        out[#out + 1] = o.ah
      end
    end
  end
  return out
end

-- who takes a finished quest and on which map (its NPC's, from Questie; else the game's place for it)
function Q.turnIn(id)
  local t = Q.turnCache[id]
  if t then return t end
  local fin = questGet(id, "finishedBy")
  local npc, zone
  if type(fin) == "table" then
    for i, kind in ipairs({ "Npc", "Object" }) do
      local eid = type(fin[i]) == "table" and fin[i][1]
      if not npc and num(eid) then npc, zone = text(entityGet(kind, eid, "name")), num(entityGet(kind, eid, "zoneID")) end
    end
  end
  local map
  if zone and zone > 0 then
    local ZoneDB = questieModule("ZoneDB")
    if ZoneDB and ZoneDB.GetUiMapIdByAreaId then map = num(call(ZoneDB.GetUiMapIdByAreaId, ZoneDB, zone)) end
  end
  if not map then
    local m = num(call(GetQuestUiMapID, id, true))
    if m and m > 0 then map = m end
  end
  t = { npc = npc, map = map }
  if npc or map then Q.turnCache[id] = t end
  return t
end

---------------------------------------------------------------------------------------------------
-- the items a quest has you use: the game's own for it (its "special item"), then from Questie's
-- database what the quest gives you, what it has you bring, what its objectives want; of those, the
-- ones in your bags that do something when used (or the one it gives you, when put on: a disguise)
---------------------------------------------------------------------------------------------------
Q.useCache = {}

-- Questie's: { { id, wear } } (wear: put on counts as a use; not for one you bring, a sword to hand in)
local function questieUseItems(id)
  local c = Q.useCache[id]
  if c then return c end
  c = {}
  local src = num(questGet(id, "sourceItemId"))
  if src and src > 0 then c[#c + 1] = { src, true } end
  local req = questGet(id, "requiredSourceItems")
  if type(req) == "table" then
    for _, it in pairs(req) do
      if num(it) then c[#c + 1] = { it, false } end
    end
  end
  for _, it in ipairs(questieItems(id)) do c[#c + 1] = { it, false } end
  if text(questGet(id, "name")) then Q.useCache[id] = c end   -- (kept once Questie's database answers)
  return c
end

local function itemCount(id)
  return num(call(C_Item and C_Item.GetItemCount or GetItemCount, id)) or 0
end

-- what it does when used (its spell): nothing, it does nothing
local function usable(id, wear)
  if text(call(C_Item and C_Item.GetItemSpell or GetItemSpell, id)) then return true end
  return wear and plain(call(C_Item and C_Item.IsEquippableItem or IsEquippableItem, id)) and true or false
end

-- { { id, name, icon, count, quest } }
function Q.useItems(q)
  local out, seen = {}, {}
  local function add(id, check, wear)
    if seen[id] or itemCount(id) <= 0 or (check and not usable(id, wear)) then return end
    seen[id] = true
    local name = itemInfo(id)
    local icon = call(C_Item and C_Item.GetItemIconByID or GetItemIcon, id)
    out[#out + 1] = { id = id, name = name or ("item " .. id), icon = plain(icon) or "Interface\\Icons\\INV_Misc_QuestionMark",
      count = itemCount(id), quest = q }
  end
  if GetQuestLogSpecialItemInfo then
    local idx = num(call(C_QuestLog.GetLogIndexForQuestID, q.id)) or q.index
    local link, _, _, whenDone = call(GetQuestLogSpecialItemInfo, idx)
    link = text(link)
    local id = link and tonumber(link:match("item:(%d+)"))
    if id and (not q.complete or plain(whenDone)) then add(id, false) end
  end
  if q.complete or q.failed then return out end
  for _, c in ipairs(questieUseItems(q.id)) do add(c[1], true, c[2]) end
  return out
end

---------------------------------------------------------------------------------------------------
-- your quest log: { header, quests = { { id, title, level, complete, failed, watched, objectives,
-- ah } } }; and the finished ones, and what the auction house sells for the rest
---------------------------------------------------------------------------------------------------
function Q.read()
  local out, cur, ah, done = {}, nil, {}, {}
  local C = C_QuestLog
  local n = C and C.GetNumQuestLogEntries and call(C.GetNumQuestLogEntries)
  if not n and GetNumQuestLogEntries then n = call(GetNumQuestLogEntries) end
  n = tonumber(plain(n)) or 0
  for i = 1, n do
    local title, level, isHeader, id, complete, hidden
    if C and C.GetInfo then
      local info = call(C.GetInfo, i)
      if type(info) == "table" then
        title, level, isHeader, id, hidden = text(info.title), num(info.level), plain(info.isHeader), num(info.questID), plain(info.isHidden)
      end
    elseif GetQuestLogTitle then
      local t, l, _, h, _, c, _, qid = GetQuestLogTitle(i)
      title, level, isHeader, id, complete = text(t), num(l), plain(h), num(qid), plain(c)
    end
    if title and not hidden then
      if isHeader then
        cur = { header = title, quests = {} }
        out[#out + 1] = cur
      elseif id then
        if not cur then
          cur = { header = "", quests = {} }
          out[#out + 1] = cur
        end
        local q = { id = id, title = title, level = level or 0, index = i, header = cur.header, objectives = {}, ah = {} }
        if C and C.IsComplete then q.complete = plain(call(C.IsComplete, id)) == true
        else q.complete = complete == 1 or complete == true end
        if C and C.IsFailed then q.failed = plain(call(C.IsFailed, id)) == true
        else q.failed = complete == -1 end
        q.watched = C and C.GetQuestWatchType and plain(call(C.GetQuestWatchType, id)) ~= nil or false
        local objs = C and C.GetQuestObjectives and call(C.GetQuestObjectives, id)
        if type(objs) == "table" then
          for _, o in ipairs(objs) do
            local t = text(o.text)
            if t then
              q.objectives[#q.objectives + 1] = { text = t, done = plain(o.finished) == true, type = plain(o.type),
                have = num(o.numFulfilled), need = num(o.numRequired) }
            end
          end
        elseif GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
          for k = 1, tonumber(plain(call(GetNumQuestLeaderBoards, i))) or 0 do
            local t, kind, finished = GetQuestLogLeaderBoard(k, i)
            t = text(t)
            if t then q.objectives[#q.objectives + 1] = { text = t, done = plain(finished) and true or false, type = plain(kind) } end
          end
        end
        if q.complete then
          done[#done + 1] = q
        elseif not q.failed then
          q.ah = markAH(q)
          for _, it in ipairs(q.ah) do ah[#ah + 1] = it end
        end
        q.use = Q.useItems(q)
        cur.quests[#cur.quests + 1] = q
      end
    end
  end
  Q.log, Q.ah, Q.done = out, ah, done
  Q.readAt, Q.stale = GetTime(), false
  return out
end

function Q.byId(id)
  for _, g in ipairs(Q.log) do
    for _, q in ipairs(g.quests) do
      if q.id == id then return q end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- on the map: a quest's icons (Questie's), ringed, framed, navigated to
---------------------------------------------------------------------------------------------------
-- { wx, wy, kind ("available", "complete", objectives' ...), m, x, y, size (as drawn here, Questie.lua),
-- hidden (not drawn here: Questie's own hidden one, or all of them, this map not showing Questie's:
-- its setting off, or no way to them, Questie.lua) }
function Q.icons(id)
  local QM = questieModule("QuestieMap")
  local names = QM and type(QM.questIdFrames) == "table" and QM.questIdFrames[id]
  local QI = ns.QuestieIcons
  local reach = not (QI and QI.reaches) or QI.reaches()
  local out = {}
  for _, name in pairs(type(names) == "table" and names or {}) do
    local icon = type(name) == "string" and _G[name]
    if type(icon) == "table" and not icon.miniMapIcon and type(icon.UiMapID) == "number" and type(icon.x) == "number" and type(icon.y) == "number" then
      local x, y = icon.x / 100, icon.y / 100
      local wx, wy = Geo.toWorld(icon.UiMapID, x, y)
      if wx then
        local w = icon.GetWidth and icon:GetWidth()
        local tex = type(icon.texture) == "table" and icon.texture.GetTexture and icon.texture:GetTexture()
        local unseen = icon.hidden or icon._needsUnload or not reach
        out[#out + 1] = { wx = wx, wy = wy, kind = type(icon.data) == "table" and icon.data.Type or nil, m = icon.UiMapID, x = x, y = y,
          size = clamp((type(w) == "number" and w > 0) and w * 1.45 or 18, 14, 28), hidden = unseen and true or nil,
          tex = tex }
      end
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------
-- the game's own place for a quest of yours, as Blizzard's map shows it (its quest POI): where to hand
-- it in once it's done, else where what's left to do is. Where Questie has none for a quest (one it
-- doesn't know, Forever's own; an objective it can't place; its objectives' icons turned off in its
-- settings, or hidden in places you haven't been to), this one is shown, framed, ringed, navigated to
---------------------------------------------------------------------------------------------------
Q.poiCache = {}
local DISC, ICON = 28, 18   -- px: the game's marker, as Blizzard's map draws a quest (its round button)

-- a map's quests as the game places them there: [questID] = { x, y }
local function poisOn(m)
  local c = Q.poiCache[m]
  if c then return c end
  c = {}
  for _, e in ipairs(call(C_QuestLog and C_QuestLog.GetQuestsOnMap, m) or {}) do
    local id = type(e) == "table" and num(e.questID)
    if id and not plain(e.isMapIndicatorQuest) then
      local x, y = num(e.x), num(e.y)
      if x and y then c[id] = { x, y } end
    end
  end
  Q.poiCache[m] = c
  return c
end

-- a dungeon's entrance, on the map of the world, by its map's name (its floor's: its dungeon's), as
-- OpenMap's entrances have it (Places.lua)
local function entranceOf(m)
  local P, places = ns.Places, ns.MapPlaces
  if not (P and P.entrancePoint and places and type(places.instances) == "table") then return end
  for _ = 1, 3 do
    local info = call(C_Map.GetMapInfo, m)
    local name = type(info) == "table" and text(info.name)
    if not name then return end
    name = name:lower()
    for _, e in ipairs(places.instances) do
      for _, inst in ipairs(e[4] or {}) do
        if type(inst[2]) == "string" and inst[2]:lower() == name then return P.entrancePoint(e) end
      end
    end
    m = num(info.parentMapID)
    if not m or Geo.rect(m) then return end
  end
end

-- { wx, wy, m, x, y, game = true, via ("dungeon": its entrance; "waypoint": the game's way there), size }
-- the map the game has a quest on: where it's done (not the next step on the way), else what it says
local function questMap(id)
  local m = num(call(GetQuestUiMapID, id, true))
  if not m or m <= 0 then m = num(call(GetQuestUiMapID, id)) end
  if m and m > 0 then return m end
end

function Q.gamePlace(q)
  local id = q.id
  local m = questMap(id)
  if not m then return end
  local wx, wy, pm, x, y, via
  local onWorld = Geo.rect(m) ~= nil
  local p = onWorld and poisOn(m)[id]
  if p then
    wx, wy = Geo.toWorld(m, p[1], p[2])
    pm, x, y = m, p[1], p[2]
  end
  if not wx and not onWorld then
    wx, wy = entranceOf(m)
    if wx then via = "dungeon" end
  end
  if not wx then
    local wm, wpx, wpy = call(C_QuestLog and C_QuestLog.GetNextWaypoint, id)
    wm, wpx, wpy = num(wm), num(wpx), num(wpy)
    if wm and wpx and wpy and Geo.rect(wm) then
      wx, wy = Geo.toWorld(wm, wpx, wpy)
      pm, x, y, via = wm, wpx, wpy, "waypoint"
    end
  end
  if not wx then return end
  if not pm then
    local chain = Geo.chain(wx, wy)
    pm = chain[#chain]
    if pm then x, y = Geo.fromWorld(pm, wx, wy) end
  end
  return { wx = wx, wy = wy, m = pm, x = x, y = y, game = true, via = via, size = DISC, kind = q.complete and "complete" or "game" }
end

-- the zone a place is in (its rectangle on the world)
local function zoneRect(wx, wy)
  local chain = Geo.chain(wx, wy)
  return Geo.rect(chain[3] or chain[#chain])
end

-- Questie shows the quest there already: one of its icons, shown, in the zone of the game's place
local function covered(pick, g)
  local l, t, r, b = zoneRect(g.wx, g.wy)
  if not l then return false end
  for _, p in ipairs(pick) do
    if not p.hidden and p.wx >= l and p.wx <= r and p.wy >= t and p.wy <= b then return true end
  end
  return false
end

-- the places that matter now: Questie's icons (where to hand it in once it's done, else its
-- objectives), and the game's own place where Questie shows nothing in its zone; and the game's
local function wanted(q)
  local all = Q.icons(q.id)
  local pick = {}
  for _, p in ipairs(all) do
    if q.complete then
      if p.kind == "complete" then pick[#pick + 1] = p end
    elseif p.kind ~= "complete" and p.kind ~= "available" then
      pick[#pick + 1] = p
    end
  end
  local g = Q.gamePlace(q)
  if g and not covered(pick, g) then pick[#pick + 1] = g end
  if #pick == 0 then pick = all end
  return pick, g
end
Q.wanted = wanted

Q.ring = Marks.new("questRing", { level = 25, hit = 0 })

function Q.light(q)
  if ns.Areas then ns.Areas.hover(q and q.id) end   -- (and its area, Areas.lua)
  if not q then
    Marks.setItems(Q.ring, {})
    return
  end
  local items = {}
  for _, p in ipairs(wanted(q)) do
    items[#items + 1] = { wx = p.wx, wy = p.wy, tex = MEDIA .. "Ring", size = 30, r = 1, g = 0.85, b = 0.25,
      under = { tex = MEDIA .. "Glow", size = 46, r = 1, g = 0.75, b = 0.2, a = 0.5 } }
  end
  Marks.setItems(Q.ring, items)
end

-- the map to these points, framed in what the list leaves of it
local function frame(points)
  local L, T, R, B
  for _, p in ipairs(points) do
    L, R = math.min(L or p.wx, p.wx), math.max(R or p.wx, p.wx)
    T, B = math.min(T or p.wy, p.wy), math.max(B or p.wy, p.wy)
  end
  if not L then return false end
  local cover = (UI.panel and UI.panel:IsShown()) and (W + 12) or 0
  local lo, hi = View.limits()
  local w, h = math.max(R - L, 1), math.max(B - T, 1)
  local s = clamp(math.min((V.w - cover - 60) / w, (V.h - 80) / h), lo, math.min(hi, View.fitWorld() * 14))
  View.glide((L + R) / 2 + cover / 2 / s, (T + B) / 2, s)
  return true
end

-- the map on a quest: on the zone the game has it in, as Blizzard's map opens on it (Questie's places
-- there, and the game's own); a quest not done yet, where it's handed in with them when it's in their
-- zone (else alone, nothing else known); no place known, the game's map for it, else the quest log's
-- zone for it
function Q.go(q, zone)
  local points, g = {}, nil
  if q then points, g = wanted(q) end
  if g then
    local l, t, r, b = zoneRect(g.wx, g.wy)
    if l then
      local near = {}
      for _, p in ipairs(points) do
        if p.wx >= l and p.wx <= r and p.wy >= t and p.wy <= b then near[#near + 1] = p end
      end
      if #near > 0 then points = near end
    end
  end
  local turn = q and not q.complete and Q.turnPlace and Q.turnPlace(q)
  if turn then
    if #points == 0 then
      points = { turn }
    else
      for _, p in ipairs(points) do
        local l, t, r, b = zoneRect(p.wx, p.wy)
        if l and turn.wx >= l and turn.wx <= r and turn.wy >= t and turn.wy <= b then
          points[#points + 1] = turn
          break
        end
      end
    end
  end
  if frame(points) then
    if #points == 1 then Over.startPing(points[1].wx, points[1].wy) end
    return
  end
  local m = q and questMap(q.id)
  if m and Geo.rect(m) then
    View.fitMap(m)
    return
  end
  local id = Geo.byName(zone or (q and q.header))
  if id then View.fitMap(id) end
end

-- the quest navigated to (from its page here, or by the game: Blizzard's map, its tracker): its icons
-- on Blizzard's own gold ring and glow, the way Blizzard's map shows the quest it navigates to, for
-- as long as it's followed (under Questie's icons, from the zoom they show at)
ns.DEFAULTS.gamePOI = true
local POI_DISC, POI_DONE, POI_GOING, POI_GOING_LIT, POI_WAY =
  "UI-QuestPoi-QuestNumber", "UI-QuestIcon-TurnIn-Normal", "Quest-In-Progress-Icon-yellow", "Quest-In-Progress-Icon-Brown",
  "poi-traveldirections-arrow"

-- an atlas's own shape in a box this big (not stretched square)
local function atlasBox(name, size)
  local info = call(C_Texture and C_Texture.GetAtlasInfo, name)
  local w = type(info) == "table" and num(info.width)
  local h = type(info) == "table" and num(info.height)
  if w and h and w > 0 and h > 0 then
    local k = size / math.max(w, h)
    return w * k, h * k
  end
  return size, size
end

-- a quest's icon on the game's marker: a ? to hand it in, the arrow of the way there, else in progress
-- (Blizzard's darker one on the gold ring of the one navigated to)
local function poiIcon(q, g, lit)
  return (q.complete and POI_DONE) or (g.via == "waypoint" and POI_WAY) or (lit and POI_GOING_LIT) or POI_GOING
end
local function poiFallback(q)
  return q.complete and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\IncompleteQuestIcon"
end

local NAV_RING, NAV_GLOW = "UI-QuestPoi-QuestNumber-SuperTracked", "UI-QuestPoi-OuterGlow"
Q.navRing = Marks.new("questNav", { level = 19, minZoom = 0, hit = 0 })
-- (zoomed out, under the zoom Questie's icons and the game's markers show from: the icons of the quest
-- navigated to on the ring all the same, as Blizzard's continent map shows the quest it navigates to)
Q.navIcon = Marks.new("questNavIcon", { level = 21, minZoom = 0, maxZoom = ns.DETAIL_FADE[1] - 1e-6, hit = 0 })

-- the quest navigated to: the one the game's arrow points at (a quest it navigates to: from Blizzard's
-- map, its tracker, or here where Questie has no place for it), else ours (the arrow on our waypoint)
function Q.navID()
  local st = num(call(C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID))
  if st and st > 0 then return st end
  local nav = Q.nav
  if nav and type(nav.id) == "number" then return nav.id end
end

local navKey
function Q.ringNav(force)
  local id = Q.navID()
  local db = ns.db()
  local items, icons, parts = {}, {}, {}
  if id and db and num(call(C_QuestLog.GetLogIndexForQuestID, id)) then
    local q = { id = id, complete = plain(call(C_QuestLog.IsComplete, id)) == true }
    local ring, glow = Marks.hasAtlas(NAV_RING), Marks.hasAtlas(NAV_GLOW)
    for _, p in ipairs(wanted(q)) do
      -- (Questie's icons while they're shown; the game's marker, while it is: its own round button
      -- this one, gold)
      if not p.hidden and ((p.game and db.gamePOI) or (not p.game and db.questie)) then
        local s = p.game and p.size or (p.size * 1.5 + 2)
        local it = { wx = p.wx, wy = p.wy, size = s }
        if ring then it.atlas = NAV_RING else it.tex, it.r, it.g, it.b = MEDIA .. "Ring", 1, 0.85, 0.25 end
        if glow then
          it.under = { atlas = NAV_GLOW, size = s * 1.56, blend = "ADD" }
        else
          it.under = { tex = MEDIA .. "Glow", size = s * 1.5, r = 1, g = 0.75, b = 0.2, a = 0.55 }
        end
        items[#items + 1] = it
        local ic = { wx = p.wx, wy = p.wy }
        if p.game then
          ic.atlas, ic.tex, ic.size = poiIcon(q, p, true), poiFallback(q), ICON
          ic.w, ic.h = atlasBox(ic.atlas, ICON)
        else
          ic.tex, ic.size = p.tex, p.size
        end
        if ic.tex or ic.atlas then icons[#icons + 1] = ic end
        parts[#parts + 1] = ("%.1f:%.1f:%.0f:%s"):format(p.wx, p.wy, s, tostring(ic.atlas or ic.tex))
      end
    end
  end
  local key = table.concat(parts, " ")
  if force or key ~= navKey then
    navKey = key
    Marks.setItems(Q.navRing, items)
    Marks.setItems(Q.navIcon, icons)
    if Over.wp then Over.layoutPins() end   -- (the waypoint's pin: not over a ring)
  end
end

-- a place on the ring: the waypoint there needs no pin of its own
Over.ringedBy = function(wx, wy)
  for _, it in ipairs(Q.navRing.items) do
    if math.abs(it.wx - wx) < 0.05 and math.abs(it.wy - wy) < 0.05 then return true end
  end
  return false
end

---------------------------------------------------------------------------------------------------
-- the game's places on the map: Blizzard's own marker for a quest of yours (its round button; on it
-- a ? to hand the quest in, else the quest in progress, or the arrow of the game's way there) where
-- Questie shows nothing for it in that zone. The one navigated to as Blizzard's map shows it: on the
-- gold ring (its own button off). Point at one: the quest and what's left to do (its area lit); click:
-- its page; Shift+click: tracked, or not any more
---------------------------------------------------------------------------------------------------
local function poiTip(set, items, tip)
  local ids = {}
  for n, it in ipairs(items) do
    local q, g = it.quest, it.place
    ids[#ids + 1] = q.id
    if n > 1 then tip:AddLine(" ") end
    local r, gg, b = difficulty(q.level)
    tip:AddLine((q.level > 0 and ("[" .. q.level .. "] ") or "") .. q.title, r, gg, b)
    if g.via == "dungeon" then
      local info = call(C_Map.GetMapInfo, questMap(q.id))
      local name = type(info) == "table" and text(info.name)
      tip:AddLine("In " .. (name or "a dungeon") .. ": its entrance", 0.75, 0.75, 0.75)
    elseif g.via == "waypoint" then
      tip:AddLine(text(call(C_QuestLog and C_QuestLog.GetNextWaypointText, q.id)) or "On the way there", 0.75, 0.75, 0.75, true)
    end
    if q.complete then
      local t = Q.turnIn(q.id)
      tip:AddLine("Complete - turn in" .. (t.npc and (" to: " .. t.npc) or ""), 0.3, 1, 0.3, true)
    else
      for _, o in ipairs(q.objectives) do
        if not o.done then tip:AddLine("- " .. o.text, 1, 1, 1, true) end
      end
    end
  end
  if ns.Areas then ns.Areas.hover(ids) end   -- (its area lit, as over Questie's icon)
  tip:AddLine("Click: quest details   Shift+click: track", 0.6, 0.8, 1)
end

local function poiClick(set, it)
  local q = it.quest
  if IsShiftKeyDown() then
    Q.shiftClick(q)
    return true
  end
  return Q.openByID(q.id)
end

local function poiLeave()
  if ns.Areas then ns.Areas.hover(nil) end
end

Q.poi = Marks.new("questPOI", { level = 21, minZoom = ns.DETAIL_FADE[1], hit = 11, tip = poiTip, click = poiClick, leave = poiLeave })

local poiKey
function Q.poiRebuild(force)
  local db = ns.db()
  local items, parts = {}, {}
  if db and db.gamePOI then
    if Q.stale or not Q.readAt or GetTime() - Q.readAt > 2 then Q.read() end
    Q.poiCache = {}
    local nav = Q.navID()
    local disc = Marks.hasAtlas(POI_DISC)
    for _, group in ipairs(Q.log) do
      for _, q in ipairs(group.quests) do
        local pts, g = wanted(q)
        local shown = false
        for _, p in ipairs(g and not q.failed and pts or {}) do
          if p == g then shown = true end
        end
        if shown then
          local lit = q.id == nav
          local icon = poiIcon(q, g, lit)
          local w, h = atlasBox(icon, ICON)
          local it = { wx = g.wx, wy = g.wy, atlas = icon, w = w, h = h, size = ICON, quest = q, place = g, tex = poiFallback(q) }
          if not lit then
            -- (its round button: the gold one of the ring, Q.ringNav, while it's navigated to)
            it.under = disc and { atlas = POI_DISC, size = DISC }
              or { tex = MEDIA .. "Dot", size = DISC * 0.8, r = 0.13, g = 0.1, b = 0.05, a = 0.85 }
          end
          items[#items + 1] = it
          parts[#parts + 1] = ("%d:%.1f:%.1f:%s"):format(q.id, g.wx, g.wy, icon)
        end
      end
    end
  end
  local key = table.concat(parts, " ")
  if force or key ~= poiKey then
    poiKey = key
    Marks.setItems(Q.poi, items)
  end
end

---------------------------------------------------------------------------------------------------
-- where the quest whose page is open is handed in, while it isn't done yet (Questie shows that only
-- once it's done, the game not at all): a grey ?, on the game's round button, at any zoom. Point at it:
-- the quest, who takes it, what's left to do; click: its page
---------------------------------------------------------------------------------------------------
local TURN_ICON = "Interface\\GossipFrame\\IncompleteQuestIcon"

local function turnTip(set, items, tip)
  local it = items[1]
  local q, p = it.quest, it.place
  local r, g, b = difficulty(q.level)
  tip:AddLine((q.level > 0 and ("[" .. q.level .. "] ") or "") .. q.title, r, g, b)
  tip:AddLine("Turn in here" .. (p.name and (": " .. p.name) or ""), 0.6, 0.8, 1, true)
  for _, o in ipairs(q.objectives) do
    if not o.done then tip:AddLine("- " .. o.text, 1, 1, 1, true) end
  end
  tip:AddLine("Click: quest details", 0.6, 0.8, 1)
end

Q.turnMark = Marks.new("questTurnIn", { level = 22, minZoom = 0, hit = 11, tip = turnTip,
  click = function(set, it) return Q.openByID(it.quest.id) end })

local turnFor
function Q.turnRebuild(force)
  local shown = Q.detail and not Q.info and UI.panel and UI.panel:IsShown() and Q.dpage and Q.dpage:IsShown()
  local q = shown and Q.byId(Q.detail) or nil
  local id = q and not q.complete and not q.failed and q.id or nil
  if not force and id == turnFor then return end
  turnFor = id
  local p = id and Q.turnPlace(q)
  local items = {}
  if p then
    items[1] = { wx = p.wx, wy = p.wy, tex = TURN_ICON, size = ICON, quest = q, place = p,
      under = Marks.hasAtlas(POI_DISC) and { atlas = POI_DISC, size = DISC }
        or { tex = MEDIA .. "Dot", size = DISC * 0.8, r = 0.13, g = 0.1, b = 0.05, a = 0.85 } }
  end
  Marks.setItems(Q.turnMark, items)
end

---------------------------------------------------------------------------------------------------
-- what can be done with a quest
---------------------------------------------------------------------------------------------------
-- whether the game tracks a quest (nothing: it can't say)
local function watchedNow(id)
  local C = C_QuestLog
  if not (C and C.GetQuestWatchType) then return nil end
  return plain(call(C.GetQuestWatchType, id)) ~= nil
end

-- tracked, or not any more, as Blizzard's quest log does it (QuestMapQuestOptions_TrackQuest): no more
-- than the game tracks at once (its limit said, as there)
function Q.toggleWatch(q)
  local C = C_QuestLog
  local watched = watchedNow(q.id)
  if watched == nil then watched = q.watched end
  if watched then
    call(C.RemoveQuestWatch, q.id)
  else
    local consts = Constants and Constants.QuestWatchConsts
    local max = consts and num(consts.MAX_QUEST_WATCHES)
    local n = num(call(C.GetNumQuestWatches))
    if max and n and n >= max then
      local text = type(OBJECTIVES_WATCH_TOO_MANY) == "string" and OBJECTIVES_WATCH_TOO_MANY
        or ("You can only track %d quests at once"):format(max)
      if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.1, 0.1, 1) end
      return
    end
    call(C.AddQuestWatch, q.id)
  end
  local now = watchedNow(q.id)
  if now == nil then now = not watched end
  q.watched = now
  sound(q.watched and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
  Q.dirty = true
end

---------------------------------------------------------------------------------------------------
-- a quest you've just picked up: tracked and navigated to at once (the settings), and the map opened soon
-- after opens on it (the setting): its page beside the map, where to go and where to hand it in
---------------------------------------------------------------------------------------------------
ns.DEFAULTS.questAutoTrack = true
ns.DEFAULTS.questAutoNav = true
ns.DEFAULTS.questOpenTaken = true
Q.TAKEN_FOR = 20   -- s: the map opened this soon after you pick up a quest opens on it

-- the quest picked up, from the event's words: its ID alone, or (older clients) its place in the log
-- and then its ID
local function takenID(a1, a2)
  a1, a2 = num(a1), num(a2)
  local function inLog(id) return id ~= nil and num(call(C_QuestLog.GetLogIndexForQuestID, id)) ~= nil end
  if inLog(a2) then return a2 end
  if inLog(a1) then return a1 end
  return a2 or a1
end

-- tracked, as the game would (no more than it tracks at once: said so then); false: not in the log
-- yet (tried again as the log changes)
function Q.trackTaken(id)
  local db = ns.db()
  local C = C_QuestLog
  if not (db and db.questAutoTrack and C and C.AddQuestWatch) then return true end
  if not num(call(C.GetLogIndexForQuestID, id)) then return false end
  if watchedNow(id) ~= false then return true end   -- (tracked already, or the game can't say)
  local consts = Constants and Constants.QuestWatchConsts
  local max = consts and num(consts.MAX_QUEST_WATCHES)
  local n = num(call(C.GetNumQuestWatches))
  if max and n and n >= max then
    local title = text(call(C.GetTitleForQuestID, id)) or "The quest"
    say(("%s isn't tracked - the game tracks %d quests at most"):format(title, max))
    return true
  end
  call(C.AddQuestWatch, id)
  Q.dirty = true
  return true
end

-- navigated to, as with Navigate on its page: the game's arrow to where to go, then (followed) to where
-- you hand it in; false: not in the log yet. Not while you're being found in a dungeon (the game's arrow
-- in use for that): followed there all the time, once you're out of it (Q.navOut)
function Q.navTaken(id)
  local db = ns.db()
  local L = ns.Locate
  if not (db and db.questAutoNav) then return true end
  if L and (L.running or L.follow) then
    if L.follow then Q.navLater = id end
    return true
  end
  if not num(call(C_QuestLog.GetLogIndexForQuestID, id)) then return false end
  Q.read()
  local q = Q.byId(id)
  if not q then return false end
  if not Q.isNav(q) then Q.navigate(q, true) end
  return true
end

-- out of the dungeon you were followed in: the last quest picked up in there navigated to now
function Q.navOut()
  local id = Q.navLater
  Q.navLater = nil
  if id then Q.navTaken(id) end
end

function Q.taken(a1, a2)
  local id = takenID(a1, a2)
  if not id then return end
  local now = GetTime()
  Q.justTaken = { id = id, at = now }
  local tracked, navigated = Q.trackTaken(id), Q.navTaken(id)
  Q.pending = not (tracked and navigated) and { id = id, at = now, tracked = tracked, navigated = navigated } or nil
end

-- (one picked up not in the log yet when the game said so: as it gets there, a while at most)
function Q.takenLater()
  local p = Q.pending
  if not p then return end
  p.tracked = p.tracked or Q.trackTaken(p.id)
  p.navigated = p.navigated or Q.navTaken(p.id)
  if (p.tracked and p.navigated) or GetTime() - p.at > 10 then Q.pending = nil end
end

-- the map opened: on the quest just picked up (once), when it's still in your log. In a dungeon, its
-- map open: the page over its card, as a click on the quest there
function Q.showTaken(id)
  Q.read()
  local q = Q.byId(id)
  if not q then return false end
  local D = ns.Dungeon
  if D and D.questPage and D.frame and D.frame:IsShown() then
    D.questPage(q)
  else
    Q.open(q)
  end
  return true
end

function Q.isNav(q) return Q.nav ~= nil and Q.nav.id == q.id end

-- the game's waypoint and arrow at the nearest of its places that matter now; the nearest the game's
-- own place (or none known): the game's own navigation to the quest, its arrow and its way there (a
-- dungeon's entrance, a boat ...), as Blizzard's map navigates
function Q.navigate(q, quiet)
  local best, bd
  local px, py = Geo.unit("player")
  for _, p in ipairs(wanted(q)) do
    local d = px and ((p.wx - px) ^ 2 + (p.wy - py) ^ 2) or 0
    if not bd or d < bd then best, bd = p, d end
  end
  if best and not best.game and Pins.setWaypoint(best.m, best.x, best.y) then
    Q.nav = { id = q.id, complete = q.complete, wx = best.wx, wy = best.wy, at = GetTime() }
  elseif C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
    call(C_SuperTrack.SetSuperTrackedQuestID, q.id)
    Q.nav = { id = q.id, complete = q.complete, game = true, at = GetTime() }
    if not quiet and not best then say("no place known for this quest - the game's own arrow, if it has one") end
  else
    if not quiet then say("can't navigate to this quest") end
    return
  end
  Q.dirty, Q.ringDirty, Q.poiDirty = true, true, true
end

local function ourWaypoint(nav)
  local wp = Over.wpPoint
  return wp ~= nil and nav.wx ~= nil and math.abs(wp.wx - nav.wx) < 0.05 and math.abs(wp.wy - nav.wy) < 0.05
end

function Q.stopNav()
  local nav = Q.nav
  Q.nav = nil
  if not nav then return end
  if nav.game then
    call(C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID, 0)
  elseif ourWaypoint(nav) then
    Pins.clearWaypoint()
  end
  sound("UI_MAP_WAYPOINT_SUPER_TRACK_OFF")
  Q.dirty, Q.ringDirty, Q.poiDirty = true, true, true
end

-- (on each reading: done now, the arrow on to where it's handed in; gone from the log, the arrow
-- goes; the waypoint taken off, by the game on arrival or by hand, the navigation's off too)
local function followNav()
  local nav = Q.nav
  if not nav or (ns.Locate and ns.Locate.guiding()) then return end   -- (the game guided to flight masters meanwhile)
  local q = Q.byId(nav.id)
  if not q then
    Q.stopNav()
  elseif q.complete ~= nav.complete then
    Q.navigate(q, true)
  elseif GetTime() - (nav.at or 0) < 2 then
    return
  elseif nav.game then
    local st = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and num(call(C_SuperTrack.GetSuperTrackedQuestID))
    if st and st ~= nav.id then Q.nav = nil end
  elseif UI.frame then
    Over.updateWaypoint()
    if not ourWaypoint(nav) then Q.nav = nil end
  end
end

function Q.canShare(q)
  return plain(call(IsInGroup)) and plain(call(C_QuestLog.IsPushableQuest, q.id)) and true or false
end

function Q.share(q)
  local idx = num(call(C_QuestLog.GetLogIndexForQuestID, q.id)) or q.index
  if idx then call(QuestLogPushQuest, idx) end
  sound("IG_QUEST_LOG_OPEN")
end

-- a link into the chat line being typed (or another box taking links, as the macro's): true, one was open
local function insertLink(link)
  if not link then return false end
  local fn = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
  return call(fn, link) and true or false
end

-- a link in chat: into the line being typed, else a new one opened with it
local function linkInChat(link)
  if not link or insertLink(link) then return end
  call((ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat, link)
end
Q.linkInChat = linkInChat

function Q.link(q)
  linkInChat(call(GetQuestLink, q.id))
end

-- Shift+click on a quest (in the list; its area or its icon on the map), as on Blizzard's quest log:
-- its link into the chat line being typed, if one is open; else tracked, or not any more
function Q.shiftClick(q)
  if not insertLink(call(GetQuestLink, q.id)) then Q.toggleWatch(q) end
end

-- the game's own abandon: the quest picked, then given up (the one picked before picked again)
function Q.abandon(q)
  local C = C_QuestLog
  local old = num(call(C.GetSelectedQuest))
  call(C.SetSelectedQuest, q.id)
  call(C.SetAbandonQuest)
  call(C.AbandonQuest)
  if old and old ~= q.id then call(C.SetSelectedQuest, old) end
  sound("IG_QUEST_LOG_ABANDON_QUEST")
  if Q.isNav(q) then Q.stopNav() end
  if Q.detail == q.id then Q.back() end
  Q.dirty = true
end

local function cursor()
  local px, py = View.cursor()
  return px or V.w - W, py or 60
end

function Q.askAbandon(q)
  local C = C_QuestLog
  local old = num(call(C.GetSelectedQuest))
  call(C.SetSelectedQuest, q.id)
  call(C.SetAbandonQuest)
  local items = call(C.GetAbandonQuestItems)
  if old and old ~= q.id then call(C.SetSelectedQuest, old) end
  local names = {}
  for _, id in ipairs(type(items) == "table" and items or {}) do
    local name = itemInfo(id)
    if name then names[#names + 1] = name end
  end
  local entries = { { text = "Abandon " .. q.title .. "?", r = 1, g = 0.82, b = 0, disabled = true } }
  if #names > 0 then entries[#entries + 1] = { text = "This also destroys: " .. table.concat(names, ", "), r = 0.8, g = 0.8, b = 0.8, disabled = true } end
  entries[#entries + 1] = { text = "Yes, abandon", r = 1, g = 0.35, b = 0.3, fn = function() Q.abandon(q) end }
  entries[#entries + 1] = { text = "No" }
  local px, py = cursor()
  ns.Places.menu(px, py, entries)
end

function Q.menu(q)
  Q.read()
  q = Q.byId(q.id) or q                  -- (as the log has it now: a row can be a moment old)
  local share = Q.canShare(q)
  local px, py = cursor()
  ns.Places.menu(px, py, {
    { text = q.title, r = 1, g = 0.82, b = 0, disabled = true },
    { text = "Quest details", fn = function() Q.open(q) end },
    { text = q.watched and "Untrack" or "Track", fn = function() Q.toggleWatch(q) end },
    { text = Q.isNav(q) and "Clear the waypoint" or "Navigate (arrow)", fn = function()
      if Q.isNav(q) then Q.stopNav() else Q.navigate(q) end
    end },
    { text = share and "Share with your group" or "Share (not in a group, or not shareable)", disabled = not share,
      r = share and 1 or 0.5, g = share and 1 or 0.5, b = share and 1 or 0.5, fn = function() Q.share(q) end },
    { text = "Link in chat", fn = function() Q.link(q) end },
    { text = "Abandon quest ...", r = 1, g = 0.4, b = 0.35, fn = function() Q.askAbandon(q) end },
  })
end

---------------------------------------------------------------------------------------------------
-- the list: tabs, rows
---------------------------------------------------------------------------------------------------
local rewardEnter
local function rowEnter(self)
  if self.reward then return rewardEnter(self) end
  local q = self.quest or (self.item and self.item.quest)
  if q then Q.light(q) end
  if self.useItem then
    local it = self.useItem
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, it.id) then GameTooltip:AddLine(it.name, 1, 1, 1) end
    GameTooltip:AddLine("For: " .. it.quest.title, 1, 0.82, 0, true)
    if not self.use then
      GameTooltip:AddLine("Use it from your bags", 0.6, 0.6, 0.6)
    else
      if InCombatLockdown() then GameTooltip:AddLine("In combat: use it from your bags", 1, 0.3, 0.25, true) end
      GameTooltip:AddLine("Click: use it   Shift+click: link   Right-click: the quest's options", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
  elseif self.item then
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, self.item.id) then GameTooltip:AddLine(self.item.name, 1, 1, 1) end
    GameTooltip:AddLine("For: " .. self.item.quest.title, 1, 0.82, 0, true)
    GameTooltip:AddLine("On the auction house", AH[1], AH[2], AH[3])
    GameTooltip:AddLine("Click: the quest   Shift+click: link the item", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  elseif self.turn then
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(self.quest.title, 1, 1, 1, true)
    local t = self.turn
    GameTooltip:AddLine("Turn in" .. (t.npc and (" to: " .. t.npc) or "") .. (t.zone and (" (" .. t.zone .. ")") or ""), 0.3, 1, 0.3, true)
    if self.quest.header ~= "" and self.quest.header ~= t.zone then GameTooltip:AddLine("Picked up in: " .. self.quest.header, 0.7, 0.7, 0.7) end
    GameTooltip:AddLine("Click: details and map   Shift+click: track   Right-click: options", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  elseif self.tip then
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(self.tip, 0.6, 0.8, 1, true)
    GameTooltip:Show()
  end
end

local function rowLeave(self)
  if self.quest or self.item then Q.light(nil) end
  GameTooltip:Hide()
end

local function rowClick(self, button)
  local q = self.quest or (self.item and self.item.quest)
  if button == "RightButton" then
    if q then Q.menu(q) end
    return
  end
  if IsShiftKeyDown() then
    if self.item then
      local _, _, _, link = itemInfo(self.item.id)
      linkInChat(link)
    elseif q then
      Q.shiftClick(q)
    end
    return
  end
  if self.place then
    Q.showPlace(self.place)
  elseif q then
    Q.open(q)
  elseif self.zone then
    Q.go(nil, self.zone)
    sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
  end
end

-- an item a quest has you use: a click on its row uses it. The button is Blizzard's own for this
-- (InsecureActionButtonTemplate: the game uses the item, out of combat only), so nothing on the map
-- is ever protected: it opens and closes in combat as before, and no click can make the game report
-- "Interface action failed". In combat a click says so; Shift+click links the item, right-click
-- gives the quest's options
local USE = { 0.55, 1, 0.45 }               -- (what you can use: green, with its icon)
local function useClick(rw, button)
  local it = rw.useItem
  if not it then return end
  if button == "RightButton" then
    Q.menu(it.quest)
  elseif IsShiftKeyDown() then
    local _, _, _, link = itemInfo(it.id)
    linkInChat(link)
  elseif InCombatLockdown() then
    if UIErrorsFrame then UIErrorsFrame:AddMessage("Can't use it from the map in combat: use it from your bags", 1, 0.1, 0.1, 1) end
  else
    Q.dirty = true   -- (how many are left)
  end
end

local function useRow(rw, it)
  rw.useItem = it
  local b = rw.use
  if b == false then return rw end   -- (a client without that button: the row opens the quest)
  if not b then
    local ok, nb = pcall(CreateFrame, "Button", nil, rw, "InsecureActionButtonTemplate")
    if not ok or type(nb) ~= "table" then
      rw.use = false
      return rw
    end
    b = nb
    b:SetAllPoints(rw)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetAttribute("useOnKeyDown", false)   -- (on the click's up: its down never comes here)
    b:SetAttribute("type1", "item")         -- (a plain left click; with Shift, or the right button: ours)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b)
    hl:SetColorTexture(1, 0.82, 0.3, 0.12)
    b:SetScript("OnEnter", function() rowEnter(rw) end)
    b:SetScript("OnLeave", function() rowLeave(rw) end)
    b:HookScript("OnClick", function(_, button) useClick(rw, button) end)
    rw.use = b
  end
  b:SetFrameLevel(rw:GetFrameLevel() + 2)
  b:SetAttribute("item", "item:" .. it.id)
  b:Show()
  return rw
end

local function useText(it)
  return it.name .. ((it.count and it.count > 1) and (" x" .. it.count) or "")
end

local function newRow(parent, pool, i)
  local r = CreateFrame("Button", nil, parent)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints(r)
  r.bg:SetColorTexture(1, 0.82, 0.3, 0.09)
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints(r)
  r.hl:SetColorTexture(1, 0.82, 0.3, 0.12)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(16, 16)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetJustifyH("LEFT")
  r:SetScript("OnEnter", rowEnter)
  r:SetScript("OnLeave", rowLeave)
  r:SetScript("OnClick", rowClick)
  pool[i] = r
  return r
end

-- a list of rows in a scroll frame, laid out top down: add(text, font, r, g, b, indent, gap, icon)
local function stacker(pool, content, width)
  local n, y = 0, 0
  local function add(txt, font, r, g, b, indent, gap, icon)
    n = n + 1
    local rw = pool[n] or newRow(content, pool, n)
    y = y + (gap or 0)
    indent = indent or 0
    rw.quest, rw.zone, rw.tip, rw.item, rw.turn, rw.reward, rw.useItem, rw.place = nil, nil, nil, nil, nil, nil, nil, nil
    if rw.use then rw.use:Hide() end
    rw.bg:Hide()
    rw:EnableMouse(true)
    rw.text:SetFontObject(font)
    rw.text:ClearAllPoints()
    local x = 4 + indent
    if icon then
      rw.icon:SetTexture(icon)
      rw.icon:ClearAllPoints()
      rw.icon:SetPoint("TOPLEFT", rw, "TOPLEFT", x, -1)
      rw.icon:Show()
      x = x + 20
    else
      rw.icon:Hide()
    end
    rw.text:SetPoint("TOPLEFT", rw, "TOPLEFT", x, -2)
    rw.text:SetWidth(width - x - 8)
    rw.text:SetText(txt)
    rw.text:SetTextColor(r or 1, g or 1, b or 1)
    local h = math.max(icon and 18 or 12, (rw.text:GetStringHeight() or 12) + 4)
    rw:ClearAllPoints()
    rw:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
    rw:SetSize(width, h)
    rw:Show()
    y = y + h
    return rw
  end
  local function finish()
    for i = n + 1, #pool do pool[i]:Hide() end
    return y
  end
  return add, finish
end

local function questLine(q)
  local s = (Q.isNav(q) and (ARROW .. " ") or "") .. (q.complete and CHECK or "") ..
    (q.level > 0 and ("[" .. q.level .. "] ") or "") .. q.title
  if q.failed then s = s .. "  |cffff4040(neuspech)|r" end
  if #q.ah > 0 then s = s .. COIN end
  return s
end

-- the search: the words typed in the box, in a quest's name, objectives (items, mobs), zone, its taker
local function found(s)
  return Q.filter == "" or (type(s) == "string" and s:lower():find(Q.filter, 1, true) ~= nil)
end

local function questFound(q)
  if Q.filter == "" or found(q.title) then return true end
  for _, o in ipairs(q.objectives) do
    if found(o.text) then return true end
  end
  return false
end

-- a zone's quests the search finds (its name found: all of them)
local function groupFound(group)
  if Q.filter == "" or found(group.header) then return group.quests end
  local list = {}
  for _, q in ipairs(group.quests) do
    if questFound(q) then list[#list + 1] = q end
  end
  return list
end

local function nothingFound(add)
  add("Nothing found for: " .. Q.filter, "GameFontDisableSmall", 0.6, 0.6, 0.6)
end

local function fillAll(add)
  local count = 0
  for _, group in ipairs(Q.log) do
    local quests = groupFound(group)
    if #quests > 0 then
      local hr = add(group.header, "GameFontNormal", 1, 0.82, 0, 0, count > 0 and 8 or 0)
      if Geo.byName(group.header) then
        hr.zone = group.header
        hr.tip = "Click: the zone on the map"
      end
      for _, q in ipairs(quests) do
        count = count + 1
        local r, g, b = difficulty(q.level)
        local qr = add(questLine(q), "GameFontHighlightSmall", r, g, b, 6, 3)
        qr.quest = q
        if q.watched then qr.bg:Show() end
        if not q.complete then
          for _, o in ipairs(q.objectives) do
            if not o.done then
              if o.ah then
                add("- " .. o.text .. COIN, "GameFontHighlightSmall", AH[1], AH[2], AH[3], 16, 0).item = o.ah
              else
                add("- " .. o.text, "GameFontHighlightSmall", 0.78, 0.78, 0.78, 16, 0).quest = q
              end
            end
          end
        end
        for _, it in ipairs(q.use or {}) do
          useRow(add(useText(it), "GameFontHighlightSmall", USE[1], USE[2], USE[3], 14, 1, it.icon), it).quest = q
        end
      end
    end
  end
  if count == 0 then
    if Q.filter ~= "" then nothingFound(add) else add("No quests", "GameFontDisableSmall", 0.6, 0.6, 0.6) end
  end
end

-- the finished ones by the zone they're handed in (the quest log's zone when that isn't known), the
-- zone you're in first
local function fillDone(add)
  local groups, byName = {}, {}
  local here = Geo.name(Geo.zoneOf(plain(call(C_Map.GetBestMapForUnit, "player"))) or 0)
  for _, q in ipairs(Q.done) do
    local t = Q.turnIn(q.id)
    local zone = t.map and Geo.name(Geo.zoneOf(t.map) or t.map) or (q.header ~= "" and q.header) or "?"
    if questFound(q) or found(t.npc) or found(zone) then
      local g = byName[zone]
      if not g then
        g = { name = zone, here = zone == here, quests = {} }
        byName[zone] = g
        groups[#groups + 1] = g
      end
      g.quests[#g.quests + 1] = { q = q, turn = { npc = t.npc, zone = zone } }
    end
  end
  table.sort(groups, function(a, b)
    if a.here ~= b.here then return a.here end
    return a.name < b.name
  end)
  for gi, g in ipairs(groups) do
    local hr = add(g.name .. (g.here and "  |cff33ff33(you're here)|r" or "") .. "  |cff999999" .. #g.quests .. "|r", "GameFontNormal",
      1, 0.82, 0, 0, gi > 1 and 8 or 0)
    if Geo.byName(g.name) then
      hr.zone = g.name
      hr.tip = "Click: the zone on the map"
    end
    for _, e in ipairs(g.quests) do
      local rw = add(CHECK .. e.q.title, "GameFontHighlightSmall", 1, 1, 1, 6, 3)
      rw.quest, rw.turn = e.q, e.turn
      if e.q.watched then rw.bg:Show() end
    end
  end
  if #groups == 0 then
    if Q.filter ~= "" then nothingFound(add) else add("No completed quests", "GameFontDisableSmall", 0.6, 0.6, 0.6) end
  end
end

local function ahFound(it) return found(it.name) or found(it.quest.title) end

local function fillAH(add)
  local n = 0
  for _, it in ipairs(Q.ah) do
    if ahFound(it) then
      n = n + 1
      local rw = add(qualityHex(it.quality) .. it.name .. "|r" .. ((it.have and it.need) and ("  |cffffffff" .. it.have .. "/" .. it.need .. "|r") or ""),
        "GameFontHighlightSmall", 1, 1, 1, 0, n > 1 and 4 or 0, call(C_Item and C_Item.GetItemIconByID or GetItemIcon, it.id))
      rw.item = it
      add("for: " .. it.quest.title, "GameFontDisableSmall", 0.6, 0.6, 0.6, 20, 0).item = it
    end
  end
  if n == 0 then
    if Q.filter ~= "" and #Q.ah > 0 then
      nothingFound(add)
    else
      add("Nothing to buy: no quest needs an item from the auction house right now", "GameFontDisableSmall", 0.6, 0.6, 0.6)
    end
  end
end

local TABS = { { "all", "Quests" }, { "done", "Done" }, { "ah", "Auction" } }

function Q.fillList()
  local db = ns.db()
  local tab = db.questTab or "all"
  local add, finish = stacker(Q.rows, Q.content, W - 10)
  if tab == "done" then fillDone(add) elseif tab == "ah" then fillAH(add) else fillAll(add) end
  local y = finish()
  Q.contentH = y + 8
  Q.content:SetHeight(math.max(10, y + 8))
  local most = math.max(0, Q.contentH - (Q.scroll:GetHeight() or 0))
  if Q.scroll:GetVerticalScroll() > most then Q.scroll:SetVerticalScroll(most) end
  -- (the tabs count what the search finds in each)
  local counts = { all = 0, done = 0, ah = 0 }
  for _, g in ipairs(Q.log) do counts.all = counts.all + #groupFound(g) end
  for _, q in ipairs(Q.done) do
    local t = Q.filter ~= "" and Q.turnIn(q.id) or {}
    if questFound(q) or found(t.npc) then counts.done = counts.done + 1 end
  end
  for _, it in ipairs(Q.ah) do
    if ahFound(it) then counts.ah = counts.ah + 1 end
  end
  for _, t in ipairs(TABS) do
    local b = Q.tabs[t[1]]
    local on = t[1] == tab
    local c = counts[t[1]]
    b.text:SetText(t[2] .. (c > 0 and ("  " .. c) or ""))
    b.text:SetTextColor(on and 1 or 0.65, on and 0.82 or 0.65, on and 0 or 0.65)
    if t[1] == "ah" and not on and c > 0 then b.text:SetTextColor(AH[1], AH[2], AH[3]) end
    b.line:SetShown(on)
  end
end

---------------------------------------------------------------------------------------------------
-- a quest's page: its text, objectives, rewards; track, navigate, share, abandon
---------------------------------------------------------------------------------------------------
function rewardEnter(self)
  local r = self.reward
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  if not (r.kind and pcall(GameTooltip.SetQuestLogItem, GameTooltip, r.kind, r.i, r.quest)) then
    if not (r.item and pcall(GameTooltip.SetItemByID, GameTooltip, r.item)) then GameTooltip:AddLine(r.name, 1, 1, 1) end
  end
  GameTooltip:Show()
end

function Q.fillDetail()
  local q = Q.byId(Q.detail)
  if not q then return Q.closeDetail() end
  local add, finish = stacker(Q.drows, Q.dcontent, W - 10)
  local r, g, b = difficulty(q.level)
  add(q.title, "GameFontNormalLarge", r, g, b)
  add((q.level > 0 and ("Level " .. q.level .. "   ") or "") .. (q.header or ""), "GameFontDisableSmall", 0.7, 0.7, 0.7, 0, 1)
  -- (who takes it, and where: a click, there on the map)
  local function turnLine(words, r2, g2, b2)
    local t = Q.turnIn(q.id)
    local zone = t.map and Geo.name(Geo.zoneOf(t.map) or t.map)
    local rw = add(words .. (t.npc and (" to: " .. t.npc) or "") .. (zone and (" (" .. zone .. ")") or ""),
      "GameFontHighlightSmall", r2, g2, b2, 0, 6)
    rw.place = Q.turnPlace(q)
    if rw.place then rw.tip = "Click: where it's handed in, on the map" end
    return t
  end
  if q.complete then
    turnLine(CHECK .. "Complete - turn in", 0.3, 1, 0.3)
  elseif q.failed then
    add("Failed", "GameFontHighlightSmall", 1, 0.25, 0.25, 0, 6)
  else
    local t = Q.turnIn(q.id)
    if t.npc or t.map then turnLine("Turn in", 0.6, 0.8, 1) end
  end
  -- what to do
  local idx = num(call(C_QuestLog.GetLogIndexForQuestID, q.id)) or q.index
  local desc, objText = call(GetQuestLogQuestText, idx)
  desc, objText = text(desc), text(objText)
  if objText then add(objText, "GameFontHighlightSmall", 1, 1, 1, 0, 8) end
  if #q.objectives > 0 then
    add("Objectives", "GameFontNormal", 1, 0.82, 0, 0, 10)
    for _, o in ipairs(q.objectives) do
      if o.done then
        add(CHECK .. o.text, "GameFontHighlightSmall", 0.45, 0.85, 0.45, 4, 1)
      elseif o.ah then
        add("- " .. o.text .. COIN .. "  on the AH", "GameFontHighlightSmall", AH[1], AH[2], AH[3], 4, 1).item = o.ah
      else
        add("- " .. o.text, "GameFontHighlightSmall", 1, 1, 1, 4, 1)
      end
    end
  end
  if q.use and #q.use > 0 then
    add("Items to use", "GameFontNormal", 1, 0.82, 0, 0, 10)
    for _, it in ipairs(q.use) do
      useRow(add(useText(it), "GameFontHighlightSmall", USE[1], USE[2], USE[3], 4, 2, it.icon), it).quest = q
    end
  end
  if desc then
    add("Description", "GameFontNormal", 1, 0.82, 0, 0, 10)
    add(desc, "GameFontHighlightSmall", 0.85, 0.85, 0.85, 0, 2)
  end
  -- rewards
  local xp = num(call(GetQuestLogRewardXP, q.id))
  local money = num(call(GetQuestLogRewardMoney, q.id))
  local items, choices = {}, {}
  for i = 1, num(call(GetNumQuestLogRewards, q.id)) or 0 do
    local name, tex, count, quality, _, itemID = call(GetQuestLogRewardInfo, i, q.id)
    if text(name) then items[#items + 1] = { kind = "reward", i = i, name = name, tex = tex, count = num(count), quality = num(quality), item = num(itemID), quest = q.id } end
  end
  for i = 1, num(call(GetNumQuestLogChoices, q.id, true)) or 0 do
    local name, tex, count, quality, _, itemID = call(GetQuestLogChoiceInfo, i, q.id)
    if text(name) then choices[#choices + 1] = { kind = "choice", i = i, name = name, tex = tex, count = num(count), quality = num(quality), item = num(itemID), quest = q.id } end
  end
  if (xp and xp > 0) or (money and money > 0) or #items > 0 or #choices > 0 then
    add("Rewards", "GameFontNormal", 1, 0.82, 0, 0, 10)
    if xp and xp > 0 then add("Experience: " .. xp, "GameFontHighlightSmall", 1, 1, 1, 4, 1) end
    if money and money > 0 then
      add("Money: " .. moneyText(money), "GameFontHighlightSmall", 1, 1, 1, 4, 1)
    end
    local function itemRows(list)
      for _, it in ipairs(list) do
        local rw = add(qualityHex(it.quality) .. it.name .. "|r" .. ((it.count and it.count > 1) and (" x" .. it.count) or ""),
          "GameFontHighlightSmall", 1, 1, 1, 4, 2, it.tex)
        rw.reward = it
      end
    end
    itemRows(items)
    if #choices > 0 then
      add("Choose one:", "GameFontHighlightSmall", 0.8, 0.8, 0.8, 4, 4)
      itemRows(choices)
    end
  end
  local y = finish()
  Q.dcontentH = y + 8
  Q.dcontent:SetHeight(math.max(10, y + 8))
  -- the buttons
  local B = Q.buttons
  B.watch:Show()
  B.drop:Show()
  B.watch.text:SetText(q.watched and "Untrack" or "Track")
  B.nav.text:SetText(Q.isNav(q) and "No arrow" or "Navigate")
  local share = Q.canShare(q)
  B.share.text:SetText("Share")
  B.share:SetEnabled(share)
  B.share.text:SetTextColor(share and 1 or 0.45, share and 1 or 0.45, share and 1 or 0.45)
end

---------------------------------------------------------------------------------------------------
-- a quest you haven't got: its giver and taker (Questie), the journal's words for it (DungeonJournal)
---------------------------------------------------------------------------------------------------
-- an NPC's or object's nearest place: { name, m, x, y, wx, wy }
local function placeOf(kind, eid)
  local name = text(entityGet(kind, eid, "name"))
  local spawns = entityGet(kind, eid, "spawns")
  local ZoneDB = questieModule("ZoneDB")
  local px, py = Geo.unit("player")
  local best, bd
  for area, coords in pairs(type(spawns) == "table" and spawns or {}) do
    local m = ZoneDB and ZoneDB.GetUiMapIdByAreaId and num(call(ZoneDB.GetUiMapIdByAreaId, ZoneDB, area))
    if m then
      for _, c in ipairs(type(coords) == "table" and coords or {}) do
        if type(c) == "table" and num(c[1]) and c[1] >= 0 then
          local x, y = c[1] / 100, c[2] / 100
          local wx, wy = Geo.toWorld(m, x, y)
          if wx then
            local d = px and ((wx - px) ^ 2 + (wy - py) ^ 2) or 0
            if not bd or d < bd then best, bd = { name = name, m = m, x = x, y = y, wx = wx, wy = wy }, d end
          end
        end
      end
    end
  end
  return best or (name and { name = name }) or nil
end

-- who gives a quest (startedBy) and who takes it (finishedBy): the first NPC, else object, with a place
local function giver(id, key)
  local by = questGet(id, key)
  if type(by) ~= "table" then return end
  for i, kind in ipairs({ "Npc", "Object" }) do
    local list = by[i]
    local eid = type(list) == "table" and num(list[1])
    if eid then return placeOf(kind, eid) end
  end
end

-- where a quest of yours is handed in: its taker's place (Questie's; the nearest, more than one),
-- on a map of the world; nothing: not known
function Q.turnPlace(q)
  local p = q and q.id and giver(q.id, "finishedBy")
  if p and p.wx then return p end
end

-- the map at a place, zoomed in and pinged; the page over a dungeon's card: the world's map instead,
-- the page beside it
function Q.showPlace(p)
  local D = ns.Dungeon
  if Q.over and D and D.frame and D.frame:IsShown() then
    local q = Q.byId(Q.detail)
    D.close()
    if q then Q.open(q) end
  end
  View.glide(p.wx, p.wy, math.max(V.s, View.fitWorld() * 8))
  Over.startPing(p.wx, p.wy)
  sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
end

-- { id, name, level, requires, done, j (the journal's), from, to }
function Q.questInfo(id, j)
  local info = { id = id, j = j }
  info.name = (j and j.name) or text(questGet(id, "name")) or ("Quest " .. tostring(id))
  info.level = tonumber(j and j.level) or num(questGet(id, "questLevel")) or 0
  info.requires = tonumber(j and j.requires) or num(questGet(id, "requiredLevel"))
  info.done = id and plain(call(C_QuestLog.IsQuestFlaggedCompleted, id)) == true or false
  if id then
    info.from = giver(id, "startedBy")
    info.to = giver(id, "finishedBy")
    local objs = questGet(id, "objectivesText")
    if type(objs) == "table" then info.objText = table.concat(objs, " ") end
  end
  return info
end

local function placeText(p)
  local zone = p.m and Geo.name(Geo.zoneOf(p.m) or p.m)
  return (p.name or "?") .. (zone and (" (" .. zone .. ")") or "")
end

function Q.fillInfo()
  local info = Q.info
  local j = info.j or {}
  local add, finish = stacker(Q.drows, Q.dcontent, W - 10)
  local r, g, b = difficulty(info.level)
  add(info.name, "GameFontNormalLarge", r, g, b)
  local me = num(UnitLevel("player")) or 0
  local lv = (info.level > 0 and ("Level " .. info.level) or "")
  if info.requires then lv = lv .. "   requires " .. info.requires end
  add(lv, "GameFontDisableSmall", 0.7, 0.7, 0.7, 0, 1)
  if info.done then
    add(CHECK .. "You've done this quest", "GameFontHighlightSmall", 0.3, 1, 0.3, 0, 6)
  elseif info.requires and info.requires > me then
    add("You can pick it up at level " .. info.requires, "GameFontHighlightSmall", 1, 0.35, 0.3, 0, 6)
  else
    add("Not picked up yet - you can take it", "GameFontHighlightSmall", 0.4, 0.8, 1, 0, 6)
  end
  local objective = text(j.objective) or info.objText
  if objective then add(objective, "GameFontHighlightSmall", 1, 1, 1, 0, 8) end
  add("Where", "GameFontNormal", 1, 0.82, 0, 0, 10)
  local pick = text(j.pickup) or (info.from and placeText(info.from))
  add("Pick up: " .. (pick or "unknown"), "GameFontHighlightSmall", 0.6, 0.8, 1, 4, 2)
  local turn = text(j.turnin) or (info.to and placeText(info.to))
  add("Turn in: " .. (turn or "unknown"), "GameFontHighlightSmall", 0.3, 1, 0.3, 4, 2)
  if text(j.note) then add(j.note, "GameFontHighlightSmall", 0.75, 0.75, 0.75, 4, 4) end
  if text(j.rewards) or type(j.rewardItems) == "table" then
    add("Rewards", "GameFontNormal", 1, 0.82, 0, 0, 10)
    if text(j.rewards) then add(j.rewards, "GameFontHighlightSmall", 1, 1, 1, 4, 1) end
    for _, it in ipairs(type(j.rewardItems) == "table" and j.rewardItems or {}) do
      if type(it) == "table" and num(it[1]) then
        local icon = call(C_Item and C_Item.GetItemIconByID or GetItemIcon, it[1])
        local rw = add(qualityHex(num(it[3])) .. tostring(it[2]) .. "|r", "GameFontHighlightSmall", 1, 1, 1, 4, 2,
          icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        rw.reward = { item = it[1], name = it[2] }
      end
    end
  end
  local y = finish()
  Q.dcontentH = y + 8
  Q.dcontent:SetHeight(math.max(10, y + 8))
  -- the buttons: the way to its giver (or to who takes it, done), on the map
  local B = Q.buttons
  B.watch:Hide()
  B.drop:Hide()
  local where = (not info.done and info.from and info.from.m) and info.from or (info.to and info.to.m and info.to) or nil
  B.nav.text:SetText("Navigate")
  B.nav:SetEnabled(where ~= nil)
  B.nav.text:SetTextColor(where and 1 or 0.45, where and 1 or 0.45, where and 1 or 0.45)
  B.share.text:SetText("On the map")
  B.share:SetEnabled(where ~= nil)
  B.share.text:SetTextColor(where and 1 or 0.45, where and 1 or 0.45, where and 1 or 0.45)
  info.where = where
end

-- the game's waypoint and arrow at its giver
function Q.navInfo(info)
  local p = info.where
  if not p then return end
  if not Pins.setWaypoint(p.m, p.x, p.y) then say("can't set a waypoint here") end
end

-- the world map at its giver (the dungeon's map put away)
function Q.showInfo(info)
  local p = info.where
  if not p then return end
  Q.back()
  if ns.Dungeon then ns.Dungeon.close() end
  View.glide(p.wx, p.wy, math.max(V.s, View.fitWorld() * 8))
  Over.startPing(p.wx, p.wy)
end

-- the list raised over the dungeon's card (a dungeon's quest opened there); back: what goes back to it
function Q.raise(back)
  if not Q.over then Q.over = { shown = UI.panel:IsShown() } end
  Q.over.back = back
  UI.panel:SetFrameLevel(UI.over:GetFrameLevel() + 80)
  Q.bg:SetColorTexture(0.06, 0.055, 0.05, 1)   -- (whole: the card under it doesn't show through)
  UI.panel:Show()
end

function Q.lower()
  local o = Q.over
  Q.over = nil
  if not (o and UI.panel) then return end
  UI.panel:SetFrameLevel(UI.over:GetFrameLevel() + 60)
  Q.bg:SetColorTexture(0.035, 0.035, 0.045, 0.86)
  if not o.shown then UI.panel:Hide() end
end

-- "Spat": the list, or what the page was opened over
function Q.back()
  local o = Q.over
  Q.closeDetail()
  if o then
    Q.lower()
    if o.back then pcall(o.back) end
  else
    Q.fill()
  end
end

local function showPage()
  Q.listPage:Hide()
  Q.dpage:Show()
  Q.dscroll:SetVerticalScroll(0)
  Q.fill()
  sound("IG_QUEST_LOG_OPEN")
end

-- a quest in your log: its page (back: opened over the dungeon's card, back to it)
function Q.open(q, back)
  if not UI.panel then return end
  if back then
    Q.raise(back)
  elseif not UI.panel:IsShown() then
    ns.db().questList = true
    UI.panel:Show()
  end
  Q.read()
  Q.info, Q.detail = nil, q.id
  showPage()
  if not back then Q.go(q) end
end

-- a quest you haven't got (a dungeon's): what's known of it, over the dungeon's card
function Q.openInfo(info, back)
  if not UI.panel then return end
  Q.raise(back)
  Q.info, Q.detail = info, nil
  showPage()
end

-- a quest in your log by its ID (a click on its icon on the map): its page; false when it isn't there
function Q.openByID(id)
  if not UI.panel then return false end
  Q.read()
  local q = Q.byId(id)
  if not q then return false end
  Q.open(q)
  return true
end

function Q.closeDetail()
  Q.detail, Q.info = nil, nil
  if Q.dpage then
    Q.dpage:Hide()
    Q.listPage:Show()
  end
  Q.dirty = true
end

function Q.fill()
  Q.dirty = false
  Q.read()
  followNav()
  if Q.info then Q.fillInfo() elseif Q.detail then Q.fillDetail() else Q.fillList() end
end

---------------------------------------------------------------------------------------------------
-- the panel
---------------------------------------------------------------------------------------------------
local function button(parent, w, label)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, 20)
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(b)
  bg:SetColorTexture(0.13, 0.11, 0.085, 0.95)
  local line = b:CreateTexture(nil, "BORDER")
  line:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
  line:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
  line:SetHeight(1)
  line:SetColorTexture(1, 0.82, 0, 0.45)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(b)
  hl:SetColorTexture(1, 0.82, 0.3, 0.16)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.text:SetText(label or "")
  return b
end

local function scrollArea(parent, top, bottom)
  local scroll = CreateFrame("ScrollFrame", nil, parent)
  scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -top)
  scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -4, bottom)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(W - 10, 10)
  scroll:SetScrollChild(content)
  return scroll, content
end

function Q.build()
  if UI.panel then return end
  local p = CreateFrame("Frame", nil, UI.frame)
  p:SetPoint("TOPRIGHT", UI.view, "TOPRIGHT", -6, -6)
  p:SetPoint("BOTTOMRIGHT", UI.view, "BOTTOMRIGHT", -6, 32)
  p:SetWidth(W)
  p:SetFrameLevel(UI.over:GetFrameLevel() + 60)   -- (over every marker on the map)
  p:EnableMouse(true)
  p:EnableMouseWheel(true)
  UI.panel = p
  local bg = p:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(p)
  bg:SetColorTexture(0.035, 0.035, 0.045, 0.86)
  Q.bg = bg
  local rim = p:CreateTexture(nil, "BORDER")
  rim:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
  rim:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
  rim:SetHeight(1)
  rim:SetColorTexture(1, 0.82, 0, 0.5)

  -- the list: three tabs over it
  local list = CreateFrame("Frame", nil, p)
  list:SetAllPoints(p)
  Q.listPage = list
  Q.tabs = {}
  local tw = math.floor((W - 8) / #TABS)
  for i, t in ipairs(TABS) do
    local b = CreateFrame("Button", nil, list)
    b:SetSize(tw, 22)
    b:SetPoint("TOPLEFT", list, "TOPLEFT", 4 + (i - 1) * tw, -2)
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
    b:SetScript("OnClick", function()
      ns.db().questTab = t[1]
      Q.scroll:SetVerticalScroll(0)
      Q.fillList()
      sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
    end)
    Q.tabs[t[1]] = b
  end
  Q.scroll, Q.content = scrollArea(list, 50, 6)

  -- the search box, under the tabs
  local box = CreateFrame("EditBox", nil, list)
  box:SetHeight(18)
  box:SetPoint("TOPLEFT", list, "TOPLEFT", 6, -27)
  box:SetPoint("TOPRIGHT", list, "TOPRIGHT", -6, -27)
  box:SetAutoFocus(false)
  box:SetMaxLetters(40)
  box:SetFontObject("GameFontHighlightSmall")
  box:SetTextInsets(18, 20, 0, 0)
  local sbg = box:CreateTexture(nil, "BACKGROUND")
  sbg:SetAllPoints(box)
  sbg:SetColorTexture(0, 0, 0, 0.5)
  local sline = box:CreateTexture(nil, "BORDER")
  sline:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
  sline:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
  sline:SetHeight(1)
  sline:SetColorTexture(1, 0.82, 0, 0.25)
  local sicon = box:CreateTexture(nil, "ARTWORK")
  sicon:SetSize(12, 12)
  sicon:SetPoint("LEFT", box, "LEFT", 4, 0)
  sicon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
  sicon:SetVertexColor(0.75, 0.75, 0.75)
  local hint = box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  hint:SetPoint("LEFT", box, "LEFT", 18, 0)
  hint:SetText("Search quests, items, zones ...")
  local clear = CreateFrame("Button", nil, box)
  clear:SetSize(16, 16)
  clear:SetPoint("RIGHT", box, "RIGHT", -2, 0)
  clear.text = clear:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  clear.text:SetPoint("CENTER", clear, "CENTER", 0, 1)
  clear.text:SetText("x")
  clear:SetScript("OnClick", function()
    box:SetText("")
    box:ClearFocus()
  end)
  clear:Hide()
  box:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    Q.filter = t:lower():match("^%s*(.-)%s*$")
    hint:SetShown(t == "" and not self:HasFocus())
    clear:SetShown(t ~= "")
    Q.scroll:SetVerticalScroll(0)
    Q.fillList()
  end)
  box:SetScript("OnEditFocusGained", function()
    hint:Hide()
    sline:SetColorTexture(1, 0.82, 0, 0.8)
  end)
  box:SetScript("OnEditFocusLost", function(self)
    hint:SetShown((self:GetText() or "") == "")
    sline:SetColorTexture(1, 0.82, 0, 0.25)
  end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
  end)
  Q.search = box

  -- a quest's page
  local d = CreateFrame("Frame", nil, p)
  d:SetAllPoints(p)
  d:Hide()
  Q.dpage = d
  local back = button(d, 62, "< Back")
  back:SetPoint("TOPLEFT", d, "TOPLEFT", 4, -4)
  back:SetScript("OnClick", function()
    Q.back()
    sound("IG_QUEST_LOG_CLOSE")
  end)
  Q.dscroll, Q.dcontent = scrollArea(d, 30, 32)
  local bw = math.floor((W - 8 - 9) / 4)
  local function act(i, label, fn, infoFn)
    local b = button(d, bw, label)
    b:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 4 + (i - 1) * (bw + 3), 6)
    b:SetScript("OnClick", function()
      local info = Q.info
      if info then
        if infoFn then infoFn(info) end
      else
        local q = Q.byId(Q.detail)
        if q then fn(q) end
      end
      if Q.info or Q.detail then Q.fill() end
    end)
    return b
  end
  Q.buttons = {
    watch = act(1, "Track", Q.toggleWatch),
    nav = act(2, "Navigate", function(q) if Q.isNav(q) then Q.stopNav() else Q.navigate(q) end end, Q.navInfo),
    share = act(3, "Share", Q.share, Q.showInfo),
    drop = act(4, "Abandon", Q.askAbandon),
  }
  Q.buttons.drop.text:SetTextColor(1, 0.45, 0.4)

  p:SetScript("OnMouseWheel", function(_, delta)
    local s, h = Q.scroll, Q.contentH
    if Q.detail or Q.info then s, h = Q.dscroll, Q.dcontentH end
    local most = math.max(0, (h or 0) - (s:GetHeight() or 0))
    s:SetVerticalScroll(clamp(s:GetVerticalScroll() - delta * 36, 0, most))
  end)
  p:SetScript("OnShow", function() Q.fill() end)
  table.insert(Hover.blockers, p)

  -- the title bar's button
  local b = CreateFrame("Button", nil, UI.bar)
  b:SetSize(19, 19)
  b:SetPoint("RIGHT", UI.bar, "RIGHT", -4, 0)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetAllPoints(b)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Book_08")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b:SetScript("OnClick", function()
    local db = ns.db()
    db.questList = not db.questList
    p:SetShown(db.questList)
    sound(db.questList and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Quests", 1, 0.82, 0)
    GameTooltip:AddLine("Your quests beside the map: all of them, the completed ones by where they're turned in, quest items on the auction house", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  Q.button = b
  p:SetShown(ns.db().questList and true or false)
end

table.insert(ns.hooks.build, Q.build)

local nextFill, nextRing, nextFollow, nextPoi, soonestPoi = 0, 0, 0, 0, 0
table.insert(ns.hooks.tick, function(now)
  -- (the quest just picked up, the map opened: once every other opening's done, a dungeon's map too)
  if Q.takenShow then
    local id = Q.takenShow
    Q.takenShow = nil
    Q.showTaken(id)
  end
  local open = UI.panel and UI.panel:IsShown()
  if Q.dirty and open and now >= nextFill then
    nextFill = now + 0.5
    Q.fill()
  end
  -- (the list put away: the navigation still followed, for its ring)
  if Q.nav and not open and now >= nextFollow then
    nextFollow = now + 1.5
    Q.read()
    followNav()
  end
  if Q.ringDirty or now >= nextRing then
    nextRing = now + 0.5
    Q.ringDirty = false
    Q.ringNav()
    Q.turnRebuild()
  end
  -- (the game's places: as your quests or the game's places for them change, else every few seconds)
  if (Q.poiDirty and now >= soonestPoi) or now >= nextPoi then
    nextPoi, soonestPoi = now + 2, now + 0.3
    Q.poiDirty = false
    Q.poiRebuild()
  end
end)
table.insert(ns.hooks.show, function()
  if UI.panel and UI.panel:IsShown() then Q.dirty = true end
  Q.stale = true
  Q.poiRebuild(true)
  Q.ringNav(true)
  Q.turnRebuild(true)
  local t, db = Q.justTaken, ns.db()
  Q.justTaken = nil
  if t and db and db.questOpenTaken and GetTime() - t.at <= Q.TAKEN_FOR then Q.takenShow = t.id end
end)
table.insert(ns.hooks.hide, function()
  Marks.setItems(Q.ring, {})
  if Q.search then
    Q.search:SetText("")
    Q.search:ClearFocus()
  end
end)
table.insert(ns.hooks.setting, function(key, value)
  if key == "questList" and UI.panel then UI.panel:SetShown(value and true or false) end
  if key == "questie" or key == "gamePOI" then
    Q.ringDirty = true
    Q.poiRebuild(true)
  end
end)

local ev = CreateFrame("Frame")
for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "UNIT_QUEST_LOG_CHANGED",
  "QUEST_WATCH_LIST_CHANGED", "SUPER_TRACKING_CHANGED", "USER_WAYPOINT_UPDATED", "GET_ITEM_INFO_RECEIVED",
  "BAG_UPDATE_DELAYED", "QUEST_POI_UPDATE" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, a1, a2)
  -- (the game guided to flight masters in turn, finding you in a dungeon: none of it ours)
  if event == "SUPER_TRACKING_CHANGED" and ns.Locate and ns.Locate.guiding() then return end
  if event == "QUEST_ACCEPTED" then Q.taken(a1, a2) end
  if event == "QUEST_LOG_UPDATE" then Q.takenLater() end
  -- (items come in bursts as the game loads them, and your bags change often: only while the list is open)
  local open = UI.panel and UI.panel:IsShown()
  if (event == "GET_ITEM_INFO_RECEIVED" or event == "BAG_UPDATE_DELAYED") and not open then return end
  if event == "SUPER_TRACKING_CHANGED" or event == "USER_WAYPOINT_UPDATED" or event == "QUEST_LOG_UPDATE" then Q.ringDirty = true end
  if event ~= "GET_ITEM_INFO_RECEIVED" and event ~= "BAG_UPDATE_DELAYED" then
    Q.stale, Q.poiDirty = true, true   -- (your quests, or the game's places for them)
  end
  Q.dirty = true
end)
