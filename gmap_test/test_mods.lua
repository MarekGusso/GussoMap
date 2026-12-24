-- Gusso Map 2's files (all of them, as the toc loads them) in the mock client, with a fake Questie,
-- HandyNotes, quest log, guild and flight master: lua5.1 gmap_test/test_mods.lua <GussoMap dir>
package.path = "gmap_test/?.lua;" .. package.path
local M = require("mock")
local DIR = arg[1] or "GussoMap"
local pass, fail = 0, 0
local function check(cond, what)
  if cond then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end
end
local function near(a, b, eps) return a and b and math.abs(a - b) <= (eps or 1e-6) end

---------------------------------------------------------------------------------------------------
-- the fakes
---------------------------------------------------------------------------------------------------
-- Questie: two quest icons in Durotar (one objective, one turn-in of quest 2), its NPCs, quests, zones
local function icon(name, qid, kind, x, y)
  local f = CreateFrame("Button", name, UIParent)
  f:SetSize(16, 16)
  f.texture = f:CreateTexture()
  f.texture:SetTexture("Interface\\Questie\\icon_" .. kind)
  f.glowTexture = f:CreateTexture()
  f.glowTexture.shown = false
  f.UiMapID, f.x, f.y = 1411, x, y
  f.data = { Id = qid, Type = kind, Name = "Icon " .. qid }
  f.clicks, f.leaves = 0, 0
  f:SetScript("OnClick", function(self) self.clicks = self.clicks + 1 end)
  -- (as Questie's: the tooltip hidden, the icons it lit put back, its mark taken off)
  f:SetScript("OnLeave", function(self)
    self.leaves = self.leaves + 1
    GameTooltip:Hide()
    GameTooltip._Rebuild = nil
    GameTooltip.ShownAsMapIcon = false
  end)
  return f
end
local qIcon1 = icon("QuestieFrame1", 1, "monster", 52, 42)
qIcon1.data.QuestData = { Id = 1 }
local qIcon2 = icon("QuestieFrame2", 2, "complete", 48, 38)
local qMini = icon("QuestieFrame3", 1, "monster", 52, 42)
qMini.miniMapIcon = true
local tipCalls = 0
local quietTip = false
local NPC = {
  [100] = { name = "Innkeeper Grosk", subName = "Innkeeper", npcFlags = 128, friendlyToFaction = "H", spawns = { [14] = { { 51.5, 41.6 } } }, minLevel = 30, maxLevel = 30, rank = 0 },
  [101] = { name = "Rare Boar", npcFlags = 0, friendlyToFaction = "", spawns = { [14] = { { 60, 60 } } }, minLevel = 9, maxLevel = 9, rank = 4 },
  [102] = { name = "Some Alliance Innkeeper", npcFlags = 128, friendlyToFaction = "A", spawns = { [14] = { { 40, 40 } } }, rank = 0 },
}
local QUESTS = {
  [1] = { name = "Quest One", zoneOrSort = 14, questLevel = 5, sourceItemId = 6001, requiredSourceItems = { 6000, 6002 } },
  [2] = { name = "Quest Two", zoneOrSort = 14, questLevel = 6 },
  [10] = { name = "Into the Chasm", zoneOrSort = 2437, questLevel = 15 },
  [11] = { name = "Alliance Only", zoneOrSort = 2437, questLevel = 15, requiredRaces = 1 + 4 + 8 + 64 },
}
local modules = {
  HBDPins = { worldmapPins = { [qIcon1] = { x = 1, y = 2 }, [qIcon2] = { x = 3, y = 4 }, [qMini] = { x = 1, y = 2 } } },
  -- (as Questie's: it lists the icons given, and those on Blizzard's map by the hovered one: that map
  -- is closed, none; the hovered one itself only so)
  MapIconTooltip = { ShowOnTooltip = function(icon, tip, owner, others)
    tipCalls = tipCalls + 1
    tip._owner, tip._showOwner = icon, owner
    tip:SetOwner(owner or icon)
    if not quietTip then
      for _, o in ipairs(others or {}) do tip:AddLine("Questie: " .. o.data.Name) end
    end
    -- (its mark: a map icon's tooltip, until the icon's OnLeave; and how to show it again on Shift)
    tip._Rebuild = function() end
    tip.ShownAsMapIcon = true
    tip:Show()
  end },
  QuestieFrame = { ResetHoverHighlights = function(icon) icon.unlit = (icon.unlit or 0) + 1 end },
  QuestieMap = { questIdFrames = { [1] = { QuestieFrame1 = "QuestieFrame1", QuestieFrame3 = "QuestieFrame3" }, [2] = { QuestieFrame2 = "QuestieFrame2" } } },
  QuestieDB = {
    NPCPointers = { [100] = true, [101] = true, [102] = true },
    QuestPointers = { [1] = true, [2] = true, [10] = true, [11] = true },
    npcFlags = { INNKEEPER = 128, VENDOR = 1, REPAIR = 4096, BANKER = 256, AUCTIONEER = 2048, STABLEMASTER = 8192, TRAINER = 16 },
    QueryNPCSingle = function(id, key) return NPC[id] and NPC[id][key] end,
    QueryQuestSingle = function(id, key) return QUESTS[id] and QUESTS[id][key] end,
    QueryObjectSingle = function() end,
  },
  ZoneDB = {
    instanceIdToAreaId = { [389] = 2437 },
    GetUiMapIdByAreaId = function(self, area) return (area == 14 and 1411) or (area == 1637 and 1454) or nil end,
    GetDungeons = function() return { [2437] = { "Ragefire Chasm" } } end,
  },
}
QuestieLoader = { ImportModule = function(self, name) return modules[name] or error("no module " .. name) end }

-- HandyNotes: one plugin, one treasure in Durotar
local hnEnter, hnLeave = 0, 0
local handler = {
  GetNodes2 = function(self, uiMapID)
    local done = false
    return function()
      if done or uiMapID ~= 1411 then return end
      done = true
      return 55004500, 1411, "Interface\\Icons\\INV_Box_01", 1, 1
    end, nil, nil
  end,
  OnEnter = function(frame, uiMapID, coord) hnEnter = hnEnter + 1; GameTooltip:SetOwner(frame); GameTooltip:AddLine("Treasure"); GameTooltip:Show() end,
  OnLeave = function() hnLeave = hnLeave + 1; GameTooltip:Hide() end,
}
local HN = { plugins = { Treasures = handler }, db = { profile = { enabledPlugins = { Treasures = true }, icon_scale = 1, icon_alpha = 1 } } }
function HN:UpdateWorldMapPlugin() end

-- GatherMate2: two copper veins side by side and a peacebloom in Durotar; mining shown, herbs not
do
local function gmLoc(x, y) return math.floor(x * 10000 + 0.5) * 1000000 + math.floor(y * 10000 + 0.5) * 100 end
local GM = {
  db_types = { "Herb Gathering", "Mining", "Fishing", "Treasure" },
  db = { profile = { showWorldMap = true, scale = 1, alpha = 0.9,
    trackColors = { ["Herb Gathering"] = { Red = 0, Green = 1, Blue = 0, Alpha = 1 }, Mining = { Red = 1, Green = 0, Blue = 0, Alpha = 1 } } } },
  nodeTextures = { ["Herb Gathering"] = { [401] = "Interface\\AddOns\\GatherMate2\\Artwork\\Herb\\peacebloom" },
    Mining = { [201] = "Interface\\AddOns\\GatherMate2\\Artwork\\Mining\\copper", [202] = "Interface\\AddOns\\GatherMate2\\Artwork\\Mining\\tin" } },
  nodeIDReplacementMap = { [299] = 202 },
  phasing = {},
  nodes = { ["Herb Gathering"] = { [1411] = { [gmLoc(0.20, 0.85)] = 401 } },
    Mining = { [1411] = { [gmLoc(0.30, 0.70)] = 201, [gmLoc(0.31, 0.71)] = 201 } } },
  names = { ["Herb Gathering"] = { [401] = "Peacebloom" }, Mining = { [201] = "Copper Vein", [202] = "Tin Vein" } },
  shown = { ["Herb Gathering"] = false, Mining = true },
  Visible = {},
}
function GM:GetNodesForZone(zone, kind) return pairs(self.nodes[kind] and self.nodes[kind][zone] or {}) end
function GM:DecodeLoc(id) return math.floor(id / 1000000) / 10000, math.floor(id % 1000000 / 100) / 10000 end
function GM:GetNameForNode(kind, id) return self.names[kind] and self.names[kind][id] end
function GM:AddNode(zone, x, y, kind, id)
  self.nodes[kind][zone] = self.nodes[kind][zone] or {}
  self.nodes[kind][zone][gmLoc(x, y)] = id
end
local GMDisplay = { updates = 0 }
function GMDisplay:UpdateVisibility() for k, v in pairs(GM.shown) do GM.Visible[k] = v end end
function GMDisplay:UpdateMaps() self.updates = self.updates + 1 end
function GM:GetModule(name) return name == "Display" and GMDisplay or nil end
LibStub = function(name, silent)
  if name == "AceAddon-3.0" then
    return { GetAddon = function(_, n) return (n == "HandyNotes" and HN) or (n == "GatherMate2" and GM) or nil end }
  end
end
M.GM, M.GMDisplay = GM, GMDisplay
end
-- your bags and bank: the books in them
M.bags, M.bank = {}, {}
C_Item = { GetItemCount = function(id, bank) return (M.bags[id] or 0) + (bank and M.bank[id] or 0) end }
-- (what items do when used: the wand casts, the disguise is put on; the sword too, but it's only brought)
C_Item.GetItemSpell = function(id) if id == 6000 then return "Tame Beast", 1515 end end
C_Item.IsEquippableItem = function(id) return id == 6001 or id == 6002 end
C_Item.GetItemIconByID = function(id) return "icon" .. id end

-- the quest log: Durotar, two quests (the second done)
M.log = { { title = "Durotar", isHeader = true }, { title = "Quest One", level = 5, questID = 1 }, { title = "Quest Two", level = 6, questID = 2 } }
M.complete = { [2] = true }
M.watched, M.selected, M.abandoned, M.pushed = {}, nil, nil, nil
C_QuestLog = {
  GetNumQuestLogEntries = function() return #M.log, 2 end,
  GetInfo = function(i) return M.log[i] end,
  IsComplete = function(id) return M.complete[id] or false end,
  IsFailed = function() return false end,
  GetQuestObjectives = function(id)
    if id == 1 then return { { text = "Boars slain: 3/8", finished = false, type = "monster", numFulfilled = 3, numRequired = 8 },
      { text = "Done thing", finished = true, type = "monster" },
      { text = "Silk Cloth: 3/10", finished = false, type = "item", numFulfilled = 3, numRequired = 10 },
      { text = "Bound Thing: 0/1", finished = false, type = "item", numFulfilled = 0, numRequired = 1 } } end
    return {}
  end,
  GetLogIndexForQuestID = function(id)
    for i, e in ipairs(M.log) do if e.questID == id then return i end end
  end,
  IsQuestFlaggedCompleted = function(id) return M.doneQuests and M.doneQuests[id] or false end,
  GetQuestWatchType = function(id) return M.watched[id] end,
  AddQuestWatch = function(id) M.watched[id] = 0 end,
  RemoveQuestWatch = function(id) M.watched[id] = nil end,
  GetSelectedQuest = function() return M.selected end,
  SetSelectedQuest = function(id) M.selected = id end,
  SetAbandonQuest = function() M.toAbandon = M.selected end,
  GetAbandonQuestItems = function() return { 5000 } end,
  AbandonQuest = function() M.abandoned = M.toAbandon end,
  IsPushableQuest = function() return true end,
  -- the quests on a map, where the game puts them: Durotar's (the third in Orgrimmar, which lists it
  -- too, at the same place; and one of its own)
  GetQuestsOnMap = function(m) return M.onMap[m] or {} end,
}
M.onMap = {
  [1411] = { { questID = 1, x = 0.52, y = 0.42 }, { questID = 2, x = 0.48, y = 0.38 },
    { questID = 3, x = (0.342 - 0.33) / 0.04, y = (0.4555 - 0.45) / 0.13 } },
  [1454] = { { questID = 3, x = 0.5, y = 0.5 }, { questID = 4, x = 0.2, y = 0.2 } },
}
-- the game's frame for a quest's area on a map (Blizzard's QuestBlobPin): what it's told to draw
local realCreateFrame = CreateFrame
function CreateFrame(kind, name, parent, template)
  local f = realCreateFrame(kind, name, parent, template)
  if kind == "QuestPOIFrame" and not M.noPOI then
    f.blobs, f.draws = {}, 0
    function f:SetMapID(m) self.map = m end
    function f:DrawNone() self.blobs, self.nones = {}, (self.nones or 0) + 1 end
    function f:DrawBlob(id, on)
      assert(type(id) == "number", "DrawBlob: a quest's ID")
      self.blobs[id] = on and true or nil
      self.draws = self.draws + 1
      if on then self.drawnFor = M.poiComputed end
    end
    function f:SetFillTexture(t) self.fill = t end
    function f:SetBorderTexture(t) self.border = t end
    function f:SetFillAlpha(a) self.fillA = a end
    function f:SetBorderAlpha(a) self.borderA = a end
    function f:SetBorderScalar(s) self.scalar = s end
    -- (the quest of the area drawn under a point on its map, the topmost: here the lowest ID; and how
    -- many objectives it names for it)
    function f:UpdateMouseOverTooltip(x, y)
      self.tests = (self.tests or 0) + 1
      if self.broken or M.poiDead then return nil end   -- (a frame drawn wrong: it answers nothing)
      -- (only on the map the game's quest POIs are worked out for, drawn since they were)
      if M.poiComputed ~= self.map or self.drawnFor ~= self.map then return nil end
      local best
      for id in pairs(self.blobs) do
        local r = M.blobRects[self.map] and M.blobRects[self.map][id]
        if r and x >= r[1] and x <= r[3] and y >= r[2] and y <= r[4] and (not best or id < best) then best = id end
      end
      self.named = best and M.poiIndex[best]
      if best then return best, M.poiIndex[best] and #M.poiIndex[best] or 0 end
    end
    function f:GetTooltipIndex(i) return self.named and self.named[i] end
  end
  return f
end
M.blobRects = {
  [1411] = { [1] = { 0.40, 0.30, 0.65, 0.55 }, [3] = { 0.25, 0.0, 0.35, 0.10 }, [5] = { 0.50, 0.38, 0.70, 0.60 } },
  [1454] = { [4] = { 0.1, 0.1, 0.3, 0.3 } },
}
M.poiIndex = {}
-- the game's quest POIs: worked out for one map at a time, the one Blizzard's quest log tells it (where
-- you are; its map's, open), as QuestMapUpdateAllQuests works them out after; the quest under a point
-- found only on a frame of that map (above). (Told, it may say they changed at once; or Blizzard's quest
-- log, told so, tell it back at once)
M.poiMap, M.poiComputed, M.poiSets = 1411, 1411, 0
C_QuestLog.GetMapForQuestPOIs = function() return M.poiMap end
C_QuestLog.SetMapForQuestPOIs = function(m)
  assert(type(m) == "number", "SetMapForQuestPOIs: a map's ID")
  M.poiSets = M.poiSets + 1
  M.poiMap = m
  if M.poiEcho then M.fire("QUEST_POI_UPDATE") end
  if M.poiRevert then M.poiMap, M.poiComputed = M.poiRevert, M.poiRevert end
end
function QuestMapUpdateAllQuests()
  if M.poiLag then C_Timer.After(0.01, function() M.poiComputed = M.poiMap end) else M.poiComputed = M.poiMap end
  return 0
end
function QuestPOIUpdateIcons() M.poiIcons = (M.poiIcons or 0) + 1 end
-- the quest log's objectives, as the game's older functions give them (by the log's index)
M.boards = { [1] = { { "Boars slain: 3/8", false }, { "Done thing", true } }, [5] = { { "Thick Yeti Fur: 1/10", false } } }
local function boards(i) local e = M.log[i] return e and e.questID and M.boards[e.questID] end
function GetNumQuestLeaderBoards(i) local b = boards(i) return b and #b or 0 end
function GetQuestLogLeaderBoard(k, i) local b = boards(i) b = b and b[k] if b then return b[1], "monster", b[2] end end
function GetQuestPOILeaderBoard(k, i) local b = boards(i) b = b and b[k] if b then return b[1] .. " (here)", "monster", b[2] end end
C_QuestLog.GetTitleForQuestID = function(id)
  for _, e in ipairs(M.log) do if e.questID == id then return e.title end end
end
function GetQuestLogQuestText(i)
  if M.log[i] and M.log[i].questID == 1 then return "Kill the boars of Durotar, and bring silk.", "Slay 8 boars and bring 10 Silk Cloth." end
end
function GetQuestLogRewardXP() return 450 end
function GetQuestLogRewardMoney() return 1250 end
function GetNumQuestLogRewards(id) return id == 1 and 1 or 0 end
function GetQuestLogRewardInfo(i, id) return "Boar Hide Belt", 133000, 1, 2, true, 7000 end
function GetNumQuestLogChoices(id) return id == 1 and 2 or 0 end
function GetQuestLogChoiceInfo(i, id) return i == 1 and "Sword" or "Shield", 133001, 1, 2, true, 7000 + i end
function GetCoinTextureString(m) return m .. " copper" end
function QuestLogPushQuest(i) M.pushed = i end
function GetQuestLink(id) return "|Hquest:" .. id .. "|h[Quest " .. id .. "]|h" end
M.linked, M.chatOpen, M.opened = {}, false, {}
function ChatEdit_InsertLink(l)
  if not M.chatOpen then return false end
  M.linked[#M.linked + 1] = l
  return true
end
function ChatFrame_OpenChat(text) M.opened[#M.opened + 1] = text end
M.errorsShown = {}
UIErrorsFrame = { AddMessage = function(_, text) M.errorsShown[#M.errorsShown + 1] = text end }
function GetQuestUiMapID() return nil end
-- items: Silk Cloth (not bound), a bound quest item, an item an abandon takes
local ITEMS = { [4306] = { "Silk Cloth", 1, 0 }, [4307] = { "Bound Thing", 1, 4 }, [5000] = { "Quest Satchel", 1, 4 },
  [6000] = { "Wand of Taming", 1, 4 }, [6001] = { "Disguise", 1, 4 }, [6002] = { "Old Sword", 1, 1 } }
function GetItemInfo(id)
  local it = ITEMS[id]
  if not it then return end
  return it[1], "|Hitem:" .. id .. "|h[" .. it[1] .. "]|h", it[2], 1, 1, "", "", 20, "", 0, 0, 0, 0, it[3]
end
function GetItemInfoInstant(name) for id, it in pairs(ITEMS) do if it[1] == name then return id end end end
ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" }, [2] = { hex = "|cff1eff00" } }
LibQuestieDB = {
  Quest = { Get = function(id, key)
    if key == "objectives" and id == 1 then return { nil, nil, { { 4306 }, { 4307 } } } end
    if key == "finishedBy" and id == 2 then return { { 300 } } end
    return QUESTS[id] and QUESTS[id][key]
  end },
  Npc = { Get = function(id, key)
    if id == 300 then return ({ name = "Gornek", zoneID = 1637 })[key] end
    return NPC[id] and NPC[id][key]
  end },
  Object = { Get = function() end },
}
-- the library books: Ka-Boom! in Durotar (two spawns a hair apart: one), the Lessons of Ta'zo in
-- Orgrimmar; and their librarians
do
  local BQ = {
    [84399] = { name = "Ka-Boom!", questLevel = 60, startedBy = { { 7825 }, { 463214 } }, finishedBy = { { 5497, 7825 } },
      objectives = { nil, nil, { { 228136 } } } },
    [79094] = { name = "The Lessons of Ta'zo", questLevel = 20, startedBy = { { 211022 }, { 405149 } }, finishedBy = { { 211022, 211033 } },
      objectives = { nil, nil, { { 207972 } } } },
  }
  local BO = {
    [463214] = { name = "Book", spawns = { [14] = { { 40, 62 }, { 40.2, 62.1 } } } },
    [405149] = { name = "Mural of Ta'zo", spawns = { [1637] = { { 38.7, 78.4 } } } },
  }
  local BN = {
    [7825] = { name = "Oran Snakewrithe", friendlyToFaction = "H", spawns = { [1637] = { { 50, 50 } } } },
    [5497] = { name = "Jennea Cannon", friendlyToFaction = "A", spawns = { [1519] = { { 49, 85 } } } },
    [211022] = { name = "Owen Thadd", friendlyToFaction = "H", spawns = { [1637] = { { 40, 40 } } } },
    [211033] = { name = "Garion Wendell", friendlyToFaction = "A", spawns = { [1519] = { { 48, 86 } } } },
  }
  local q, n, o = LibQuestieDB.Quest.Get, LibQuestieDB.Npc.Get, LibQuestieDB.Object.Get
  LibQuestieDB.Quest.Get = function(id, key) if BQ[id] then return BQ[id][key] end return q(id, key) end
  LibQuestieDB.Npc.Get = function(id, key) if BN[id] then return BN[id][key] end return n(id, key) end
  LibQuestieDB.Object.Get = function(id, key) if BO[id] then return BO[id][key] end return o(id, key) end
end

-- the guild, a friend, addon messages
M.sent = {}
function IsInGuild() return true end
function IsInInstance() return M.instance or false, M.instanceKind end
function GetInstanceInfo() return "Instance", M.instanceKind or "none", 1, "Normal", 5, 0, false, M.instanceID end
function GetNumGuildMembers() return 2 end
function GetGuildRosterInfo(i)
  if i == 1 then return "Gusso-Firstborn", "", 0, 54, "Paladin", "Durotar", "", "", true, 0, "PALADIN" end
  if i == 2 then return "Grunt-Firstborn", "", 0, 40, "Warrior", "The Barrens", "", "", true, 0, "WARRIOR" end
end
C_GuildInfo = { GuildRoster = function() end }
C_FriendList = { GetNumFriends = function() return 0 end, ShowFriends = function() end }
C_ChatInfo = { RegisterAddonMessagePrefix = function(p) M.prefix = p end,
  SendAddonMessage = function(prefix, text, channel, target) M.sent[#M.sent + 1] = { prefix, text, channel, target } end }

-- a flight master: you're at Orgrimmar, Crossroads learned too
M.taxi = { { "Orgrimmar, Durotar", "CURRENT" }, { "Crossroads, The Barrens", "REACHABLE" }, { "Light's Hope Chapel, Eastern Plaguelands", "DISTANT" } }
function NumTaxiNodes() return #M.taxi end
function TaxiNodeName(i) return M.taxi[i][1] end
function TaxiNodeGetType(i) return M.taxi[i][2] end
function GetNumRoutes() return 1 end
M.onTaxi = false
function UnitOnTaxi() return M.onTaxi end
function TakeTaxiNode(i) M.took = i end

---------------------------------------------------------------------------------------------------
-- load as the toc does
---------------------------------------------------------------------------------------------------
local files = {}
for line in io.lines(DIR .. "/GussoMap.toc") do
  line = line:gsub("\r", "")
  if line ~= "" and not line:match("^##") then files[#files + 1] = DIR .. "/" .. line:gsub("\\", "/") end
end
check(#files == 24, "the toc lists 24 files (" .. #files .. ")")
local ns = M.load(files, "GussoMap")
check(ns.MapPlaces and ns.MapFlights and ns.MapDungeonMaps and ns.MapMinimap and ns.SEED, "OpenMap's data and the seed load")
-- (someone who has played with it: the flight masters this character learned)
-- (and places a journal's map learnt, in a version that tried)
GussoMapDB = { flightsKnown = { ["Gusso-Firstborn"] = { ["Orgrimmar, Durotar"] = true, ["Bloodvenom Post, Felwood"] = true } },
  dungeonPoints = { [2999] = { { { k = "in", x = 1, y = 2, u = 0.6, v = 0.2 } } } } }
M.fire("ADDON_LOADED", "GussoMap")
M.fire("PLAYER_LOGIN")
local DB = GussoMapDB
check(DB.dungeonPoints == nil, "places a journal's map learnt before: let go of")
check(DB.questie == true and DB.dungeons == true and DB.flight == true and DB.share == true and DB.routes == false and DB.tfVendor == false,
  "the defaults")
check(DB.flightTimes and DB.flightTimes["Bloodvenom Post, Felwood|Orgrimmar, Durotar"] == 258, "the measured flight times to start with")
local known = DB.flightsKnown and DB.flightsKnown["Gusso-Firstborn"]
check(known and known["Bloodvenom Post, Felwood"], "this character's learned flight masters, as they were")
check(M.prefix == "OpenMapLoc", "OpenMap's message prefix registered")

GussoMap_Toggle()
local f = GussoMapFrame
check(f:IsShown(), "the map opens")
M.tick(0.02, 120)
check(#M.errors == 0, "no errors after opening (" .. #M.errors .. ")")
local view
for _, fr in ipairs(M.frames) do
  if fr.kind == "ScrollFrame" and fr.child and fr.child.w == 1002 then view = fr end
end
local Marks = ns.Marks
local function setAt(key) return Marks.sets[key] end
local function active(key) return #setAt(key).active end

---------------------------------------------------------------------------------------------------
-- Questie, HandyNotes
---------------------------------------------------------------------------------------------------
check(#setAt("questie").items == 2, "Questie's two world map icons (not its minimap one): " .. #setAt("questie").items)
check(active("questie") == 2, "both drawn in Durotar's view")
local q1
for _, it in ipairs(setAt("questie").items) do if it.icon == qIcon1 then q1 = it end end
M.at(view, q1.px, q1.py)
M.tick(0.05, 3)
check(tipCalls > 0 and GameTooltip.shown and GameTooltip.lines[1] == "Questie: Icon 1", "Questie's own tooltip over its icon (it alone there)")
local q2
for _, it in ipairs(setAt("questie").items) do if it.icon == qIcon2 then q2 = it end end
M.at(view, q2.px, q2.py)
M.tick(0.05, 3)
check(GameTooltip.shown and GameTooltip.lines[1] == "Questie: Icon 2", "and over the other one")
-- Questie's tooltip with nothing in it: the quest's name, and who gives it
quietTip = true
M.at(view, 5, 5)
M.tick(0.05, 3)
M.at(view, q1.px, q1.py)
M.tick(0.05, 3)
check(GameTooltip.shown and GameTooltip.lines[1] == "Quest One" and GameTooltip.lines[2] == "Icon 1",
  "Questie's tooltip empty: the quest's name, who gives it (" .. tostring(GameTooltip.lines[1]) .. ")")
quietTip = false
do
local function shiftClickAtCursor()
  M.shift = true
  view.scripts.OnMouseDown(view, "LeftButton")
  view.scripts.OnMouseUp(view, "LeftButton")
  M.shift = false
end
shiftClickAtCursor()
check(M.watched[1] ~= nil and qIcon1.clicks == 0, "Shift+click on a quest's icon (in your log): tracked")
shiftClickAtCursor()
check(M.watched[1] == nil and qIcon1.clicks == 0, "Shift+click again: not tracked any more")
M.chatOpen = true
shiftClickAtCursor()
M.chatOpen = false
check(M.watched[1] == nil and M.linked[#M.linked] and M.linked[#M.linked]:find("quest:1", 1, true), "the chat line open: its link in it instead")
qIcon1.data.QuestData = nil
qIcon1.data.Id, qIcon1.data.Type = 99, "available"
shiftClickAtCursor()
check(qIcon1.clicks == 1 and M.watched[99] == nil, "Shift+click on a quest you can't pick up yet: Questie's own click (hide it)")
qIcon1.data.QuestData = { Id = 1 }
qIcon1.data.Id, qIcon1.data.Type = 1, "monster"
end
check(#setAt("handynotes").items == 1 and active("handynotes") == 1, "HandyNotes' treasure on the map")
local hn = setAt("handynotes").items[1]
M.at(view, hn.px, hn.py)
M.tick(0.05, 3)
check(hnEnter == 1 and GameTooltip.lines[1] == "Treasure", "the plugin's own tooltip, on a frame where its icon is")
M.at(view, 5, 5)
M.tick(0.05, 3)
check(hnLeave == 1, "and its leave")

-- GatherMate2: the kinds it shows on Blizzard's map (mining here, herbs not), its icons and alpha; zoomed
-- out, a kind's nodes near one another as one icon, zoomed in each on its own
do
  local GM, GMDisplay = M.GM, M.GMDisplay
  local gs = setAt("gathermate")
  check(#gs.items == 1 and gs.items[1].n == 2 and active("gathermate") == 1,
    "the two copper veins near each other: one icon, the herb GatherMate2 hides not (" .. #gs.items .. ")")
  local vein = gs.items[1]
  check(vein.tex:find("copper", 1, true) and vein.size > 12 and near(vein.a, 0.9), "its own icon and alpha, a little bigger for the two")
  M.at(view, vein.px, vein.py)
  M.tick(0.05, 3)
  check(GameTooltip.shown and GameTooltip.lines[1] == "Copper Vein (2)" and (GameTooltip.lines[2] or ""):find("Zoom in", 1, true),
    "pointed at: what's there, counted, and that zooming in shows each (" .. tostring(GameTooltip.lines[1]) .. ")")
  M.at(view, 5, 5)
  M.tick(0.05, 3)
  -- (zoomed in on them: each on its own, where it is; out again: one)
  local V = ns.V
  local was = { V.cx, V.cy, V.s }
  ns.View.set(vein.wx, vein.wy, V.s * 8)
  M.tick(0.5, 2)
  local single = #gs.items == 2
  for _, it in ipairs(gs.items) do single = single and it.n == 1 and it.size == 12 end
  check(single, "zoomed in: each vein on its own, at its own size (" .. #gs.items .. ")")
  ns.View.set(was[1], was[2], was[3])
  M.tick(0.5, 2)
  check(#gs.items == 1 and gs.items[1].n == 2, "zoomed out again: one icon")
  -- (herbs shown too now: its own maps redrawn, and so this one)
  GM.shown["Herb Gathering"] = true
  GMDisplay:UpdateMaps()
  M.tick(0.5, 2)
  check(#gs.items == 2, "herbs shown in GatherMate2 too: the peacebloom as well")
  -- (a node found)
  GM:AddNode(1411, 0.45, 0.30, "Mining", 299)
  M.tick(0.5, 2)
  local tin
  for _, it in ipairs(gs.items) do if it.names["Tin Vein"] then tin = it end end
  check(#gs.items == 3 and tin and tin.tex:find("tin", 1, true), "a node it finds: on the map too, its id as GatherMate2 replaces it")
  -- (its world map off: none)
  GM.db.profile.showWorldMap = false
  GMDisplay:UpdateMaps()
  M.tick(0.5, 2)
  check(#gs.items == 0, "GatherMate2's world map icons off: none here either")
  GM.db.profile.showWorldMap = true
  GMDisplay:UpdateMaps()
  M.tick(0.5, 2)
  check(#gs.items == 3, "and back")
  GussoMapAPI.Set("gathermate", false)
  check(#gs.items == 0, "the setting off: gone")
  GussoMapAPI.Set("gathermate", true)
  M.tick(0.5, 2)
  check(#gs.items == 3, "on again: back")
end

-- the library books, from Questie's database: still to find bright; the arrow to one by a click
do
  local bs = setAt("books")
  check(#bs.items == 2 and active("books") == 2, "the two books on the map, two spawns a hair apart as one (" .. #bs.items .. ")")
  local kaboom, tazo
  for _, it in ipairs(bs.items) do
    if it.book.quest == 84399 then kaboom = it elseif it.book.quest == 79094 then tazo = it end
  end
  check(kaboom and tazo and kaboom.place.m == 1411 and near(kaboom.place.x, 0.40) and tazo.place.m == 1454,
    "each where its object is: Durotar, Orgrimmar")
  check(kaboom.state == "need" and not kaboom.desat and kaboom.a == 1, "one still to find: bright")
  M.at(view, kaboom.px, kaboom.py)
  M.tick(0.05, 3)
  local tl = table.concat(GameTooltip.lines, "\n")
  check(GameTooltip.lines[1] == "Ka-Boom!" and tl:find("Library book, level 60", 1, true) and tl:find("Durotar  40.0, 62.0", 1, true)
    and tl:find("Still to find", 1, true) and tl:find("Librarian: Oran Snakewrithe, Orgrimmar", 1, true)
    and tl:find("Click: the arrow to it", 1, true), "pointed at: the book, where, and your side's librarian\n" .. tl)
  M.waypoint, M.tracked = nil, false
  view.scripts.OnMouseDown(view, "LeftButton")
  view.scripts.OnMouseUp(view, "LeftButton")
  check(M.waypoint and M.waypoint.uiMapID == 1411 and near(M.waypoint.position.x, 0.40) and near(M.waypoint.position.y, 0.62) and M.tracked,
    "clicked: the game's waypoint on it, with the arrow")
  M.tick(0.1, 2)
  view.scripts.OnMouseDown(view, "LeftButton")
  view.scripts.OnMouseUp(view, "LeftButton")
  check(M.waypoint == nil, "clicked again: the arrow off")
  M.at(view, 5, 5)
  M.tick(0.05, 3)
  -- (one in your bags, one taken in: dim)
  M.bags[207972] = 1
  M.doneQuests = { [84399] = true }
  M.tick(1.1, 3)
  for _, it in ipairs(bs.items) do
    if it.book.quest == 84399 then kaboom = it elseif it.book.quest == 79094 then tazo = it end
  end
  check(kaboom.state == "done" and kaboom.desat and kaboom.a < 1 and tazo.state == "bags" and tazo.desat, "one taken in, one in your bags: both dim")
  M.at(view, kaboom.px, kaboom.py)
  M.tick(0.05, 3)
  tl = table.concat(GameTooltip.lines, "\n")
  check(tl:find("Taken to the librarian already", 1, true) and not tl:find("Librarian:", 1, true), "its tooltip says it's done")
  M.at(view, 5, 5)
  M.tick(0.05, 3)
  M.bags[207972], M.bank[207972] = nil, 1
  M.tick(2.1, 2)
  for _, it in ipairs(bs.items) do if it.book.quest == 79094 then tazo = it end end
  check(tazo.state == "bank", "in the bank: so")
  M.bank[207972], M.doneQuests = nil, nil
  M.tick(2.1, 2)
  GussoMapAPI.Set("books", false)
  check(#bs.items == 0, "the setting off: gone")
  GussoMapAPI.Set("books", true)
  check(#bs.items == 2, "on again: back")
end
GussoMapAPI.Set("questie", false)
check(#setAt("questie").items == 0, "Questie off: its icons gone")
GussoMapAPI.Set("questie", true)
M.tick(0.5, 4)
check(#setAt("questie").items == 2, "and back")
-- Questie 12.21 on: its HereBeDragons keeps its table of icons to itself, and goes round them for others
do
  local old = modules.HBDPins
  local regs = {}
  for ic, r in pairs(old.worldmapPins) do regs[ic] = r end
  modules.HBDPins = { EnumerateRegisteredWorldMapIcons = function() return pairs(regs) end }
  ns.QuestieIcons.rebuild(true)
  check(#setAt("questie").items == 2, "Questie 12.21: its two world map icons all the same: " .. #setAt("questie").items)
  check(ns.QuestieIcons.reaches(), "its icons reached")
  regs[qIcon2] = nil
  ns.QuestieIcons.rebuild()
  check(#setAt("questie").items == 1, "one taken off: gone here too")
  modules.HBDPins = {}
  ns.QuestieIcons.rebuild()
  check(#setAt("questie").items == 0 and not ns.QuestieIcons.reaches(), "neither way to them: none, no error")
  modules.HBDPins = old
  ns.QuestieIcons.rebuild(true)
  check(#setAt("questie").items == 2, "the older Questie's table: both again")
end

---------------------------------------------------------------------------------------------------
-- dungeons
---------------------------------------------------------------------------------------------------
local dsets = setAt("dungeons")
check(#dsets.items > 15, "dungeon entrances placed: " .. #dsets.items)
local rfc, dm
for _, it in ipairs(dsets.items) do
  if it.list[1][2] == "Ragefire Chasm" then rfc = it end
  if it.list[1][2] == "Dire Maul - East" then dm = it end
end
check(rfc and rfc.label == "13-18" and rfc.atlas == "dungeon", "Ragefire Chasm: its levels under it")
check(rfc and rfc.under.g < 0.6 and rfc.under.r < 0.6, "in grey-green: far below a 54")
check(dm and #dm.list == 3, "Dire Maul: one entrance, three wings")
-- the new raids' entrances, which OpenMap's tables don't have: the Barrow Deeps from Mount Hyjal and from
-- Winterspring, Hyjal Summit from Mount Hyjal - raids, level 60
do
  local found = {}
  for _, it in ipairs(dsets.items) do
    local i = it.list[1]
    for _, z in ipairs({ { 3052, 1452, 0.498, 0.472 }, { 3052, 2482, 0.689, 0.625 }, { 2981, 2482, 0.898, 0.327 } }) do
      local wx, wy = ns.Geo.toWorld(z[2], z[3], z[4])
      if i[1] == z[1] and near(it.wx, wx) and near(it.wy, wy) then found[#found + 1] = it end
    end
  end
  check(#found == 3, "the Barrow Deeps from Winterspring and Mount Hyjal, Hyjal Summit: their entrances (" .. #found .. ")")
  local ok = true
  for _, it in ipairs(found) do
    if not (it.atlas == "raid" and it.label == "60" and #it.list == 1) then ok = false end
  end
  check(ok, "... raids, level 60, one instance each")
  local n = 0
  for _, e in ipairs(ns.MapPlaces.instances) do
    for _, i in ipairs(e[4]) do if i[1] == 3052 then n = n + 1 end end
  end
  check(n == 2, "the Barrow Deeps: two entrances in the places' list, so the search and the quests have both (" .. n .. ")")
  local names = {}
  for _, r in ipairs(ns.Search.find("barrow")) do names[#names + 1] = r.name end
  table.sort(names)
  check(table.concat(names, "|") == "The Barrow Deeps (Mount Hyjal)|The Barrow Deeps (Winterspring)",
    "the search: both ways into the Barrow Deeps, by their zones (" .. table.concat(names, "|") .. ")")
  local hs = ns.Search.find("hyjal summit")
  check(#hs == 1 and hs[1].name == "Hyjal Summit" and hs[1].kind == "raid", "Hyjal Summit: one way in, its name alone")
end
local D = ns.Dungeon
dsets.click(dsets, rfc)
check(D.frame and D.frame:IsShown() and ns.Map.away, "a click: the dungeon's map, over the world")
local tiles = 0
for _, t in ipairs(D.tiles) do if t.file and t.shown then tiles = tiles + 1 end end
check(tiles == 12, "its floor's 12 tiles (" .. tiles .. ")")
check(active("questie") == 0, "the world's icons hidden under it")
local rowsText = {}
for _, r in ipairs(D.rows) do if r.shown then rowsText[#rowsText + 1] = r.text.text end end
local joined = table.concat(rowsText, "\n")
check(D.title.text == "Ragefire Chasm" and D.tabs.bosses.text.text == "Bosses" and D.inside == nil, "its card: name, bosses (from outside: no kills)")
check(joined:find("Taragaman", 1, true) and joined:find("DungeonJournal", 1, true), "Ragefire's bosses listed (drops: DungeonJournal)")
D.tabs.quests.scripts.OnClick(D.tabs.quests)
M.tick(0.02, 5)
rowsText = {}
for _, r in ipairs(D.rows) do if r.shown then rowsText[#rowsText + 1] = r.text.text end end
joined = table.concat(rowsText, "\n")
check(joined:find("Into the Chasm", 1, true), "Questie's quests in it")
check(not joined:find("Alliance Only", 1, true), "not the other faction's")
D.frame.scripts.OnMouseUp(D.frame, "RightButton")
check(not D.frame:IsShown() and not ns.Map.away and active("questie") == 2, "right-click: back to the world, its icons again")
dsets.click(dsets, dm)
local menuRows = 0
for _, fr in ipairs(M.frames) do
  if fr.kind == "Button" and fr.fn and fr.text and fr.text.text and fr.text.text:find("Dire Maul") and fr.shown then
    menuRows = menuRows + 1
    if fr.text.text:find("North") then fr.scripts.OnClick(fr) end
  end
end
check(menuRows == 3, "three wings, a menu (" .. menuRows .. ")")
check(D.frame:IsShown() and D.floors and D.floors[D.floorIdx].name == "Gordok Commons", "North: on its own floor (" .. tostring(D.floors and D.floors[D.floorIdx].name) .. ")")
D.turn(1)
check(D.floorIdx ~= nil and #M.errors == 0, "the floors turn")
f:Hide()
check(not D.frame:IsShown() and not ns.Map.away, "closing the map closes the dungeon")
GussoMap_Toggle()
M.tick(0.02, 10)

---------------------------------------------------------------------------------------------------
-- flight masters
---------------------------------------------------------------------------------------------------
local fsets = setAt("flights")
local org, xr, ratchet
for _, it in ipairs(fsets.items) do
  local n = ns.MapFlights.nodes[it.node]
  if n[1] == "Orgrimmar, Durotar" then org = it end
  if n[1] == "Crossroads, The Barrens" then xr = it end
  if n[1] == "Ratchet, The Barrens" then ratchet = it end
end
local horde = true
for _, it in ipairs(fsets.items) do
  if bit.band(ns.MapFlights.nodes[it.node][5], 2) == 0 then horde = false end
end
check(org and xr and horde, "the Horde's flight masters only")
check(org and not org.desat and org.size == 20, "a learned one in colour")
fsets.click(fsets, org)
check(ns.Places.Flights.sel == org.node and #setAt("flightSel").items == 1, "first click: picked")
fsets.click(fsets, xr)
local P = ns.Places
check(P.Flights.to == xr.node, "second: the route")
local lines = 0
for _, l in ipairs(M.lines) do if l.shown then lines = lines + 1 end end
check(lines > 4, "drawn along the flight path (" .. lines .. " lines)")
local cap = P.Flights.cap
check(cap and cap.shown and cap.text:find("Orgrimmar > Crossroads", 1, true), "its caption: " .. tostring(cap and cap.text))
local measured = DB.flightTimes["Orgrimmar, Durotar|Crossroads, The Barrens"]
check(measured and cap.text:find(("%d:%02d"):format(math.floor(measured / 60), measured % 60), 1, true) and not cap.text:find("about", 1, true),
  "your own measured time: " .. tostring(measured))
local thick0 = M.lines[1].thick
view.scripts.OnMouseWheel(view, -1)
M.tick(0.02, 40)
check(M.lines[1].thick > thick0, "the lines stay as thick on the screen, zoomed out")
fsets.click(fsets, xr)
check(P.Flights.to == nil and P.Flights.sel == xr.node, "a click on another: picked anew")
fsets.click(fsets, xr)
check(P.Flights.sel == nil, "again: none")
-- a flight master's map learns; a flight is timed
M.fire("TAXIMAP_OPENED")
check(known["Crossroads, The Barrens"] and not known["Light's Hope Chapel, Eastern Plaguelands"], "learned ones from the flight master's map (not ones only flown over)")
TakeTaxiNode(2)
M.onTaxi = true
M.tick(0.5, 4)
M.tick(10, 9)
M.onTaxi = false
M.tick(0.5, 3)
local t = DB.flightTimes["Orgrimmar, Durotar|Crossroads, The Barrens"]
check(t and t >= 90 and t <= 95, "your flight timed: " .. tostring(t))

---------------------------------------------------------------------------------------------------
-- boats and zeppelins
---------------------------------------------------------------------------------------------------
local zsets = setAt("zeppelins")
check(#zsets.items >= 4 and #setAt("boats").items >= 10, "docks: " .. #zsets.items .. " zeppelins, " .. #setAt("boats").items .. " boats")
local zep
for _, it in ipairs(zsets.items) do if it.to then zep = it end end
zsets.click(zsets, zep)
M.tick(0.02, 40)
local cx = view.hs + (view:GetWidth()) / (2 * view.child.scale)
check(near(cx, zep.to[1], 0.5), "a click on a zeppelin: the other end")
GussoMapAPI.Set("routes", true)
local sail = 0
for _, l in ipairs(M.lines) do if l.shown then sail = sail + 1 end end
check(sail > 20, "their routes drawn (" .. sail .. " lines)")
GussoMapAPI.Set("routes", false)

---------------------------------------------------------------------------------------------------
-- townsfolk
---------------------------------------------------------------------------------------------------
GussoMapAPI.Set("tfInnkeeper", true)
GussoMapAPI.Set("tfRare", true)
M.tick(0.02, 5)
check(#setAt("tfInnkeeper").items == 1, "innkeepers: yours only (" .. #setAt("tfInnkeeper").items .. ")")
check(#setAt("tfRare").items == 1, "rare mobs (" .. #setAt("tfRare").items .. ")")
check(#setAt("tfVendor").items == 0 and not setAt("tfVendor").on, "kinds left off: nothing")

---------------------------------------------------------------------------------------------------
-- the quest list
---------------------------------------------------------------------------------------------------
check(ns.UI.panel and ns.UI.panel:IsShown(), "the quest list beside the map")
C_SuperTrack.SetSuperTrackedQuestID = function(id) M.stQuest = id end
C_SuperTrack.GetSuperTrackedQuestID = function() return M.stQuest end
function GameTooltip:SetItemByID(id) self.lines[#self.lines + 1] = "item:" .. id end
function GameTooltip:SetQuestLogItem(kind, i, q) self.lines[#self.lines + 1] = kind .. ":" .. i .. ":" .. q end
local QL = ns.QuestList
QL.dirty = true
M.tick(0.6, 2)
local function shownRows(pool)
  local out, joined = {}, {}
  for _, r in ipairs(pool) do
    if r.shown then
      out[#out + 1] = r
      joined[#joined + 1] = r.text.text
    end
  end
  return out, table.concat(joined, "\n")
end
local rows, all = shownRows(QL.rows)
local qrow, silk
for _, r in ipairs(rows) do
  if r.quest and r.quest.id == 1 and r.text.text:find("Quest One", 1, true) then qrow = r end
  if r.item and r.text.text:find("Silk Cloth", 1, true) then silk = r end
end
check(all:find("Durotar", 1, true) and all:find("[5] Quest One", 1, true) and all:find("ReadyCheck-Ready", 1, true), "by zone, levels, done ones checked")
check(all:find("Boars slain: 3/8", 1, true) and not all:find("Done thing", 1, true), "what's left to do")
check(qrow and qrow.text.text:find("UI-GoldIcon", 1, true), "a quest with an item from the auction house: a coin by it")
check(silk and silk.text.text:find("UI-GoldIcon", 1, true) and silk.item.id == 4306, "the objective too, its item known")
local bound
for _, r in ipairs(rows) do if r.text.text:find("Bound Thing", 1, true) then bound = r end end
check(bound and not bound.text.text:find("UI-GoldIcon", 1, true), "a bound item: no coin")
silk.scripts.OnEnter(silk)
check(GameTooltip.lines[1] == "item:4306" and GameTooltip.lines[2]:find("Quest One", 1, true), "the item's tooltip, for which quest")
silk.scripts.OnLeave(silk)
qrow.scripts.OnEnter(qrow)
check(#setAt("questRing").items == 1, "the mouse over a quest rings its icon (" .. #setAt("questRing").items .. ")")
qrow.scripts.OnLeave(qrow)
check(#setAt("questRing").items == 0, "and lets go")
-- the tabs: finished by where they're handed in, what the auction house sells
QL.tabs.done.scripts.OnClick(QL.tabs.done)
rows, all = shownRows(QL.rows)
check(all:find("Orgrimmar", 1, true) and all:find("Quest Two", 1, true) and not all:find("Quest One", 1, true),
  "Done: by the zone it's handed in (Gornek's, Orgrimmar)")
local doneRow
for _, r in ipairs(rows) do if r.turn then doneRow = r end end
doneRow.scripts.OnEnter(doneRow)
check(GameTooltip.lines[2] and GameTooltip.lines[2]:find("Gornek", 1, true), "who takes it, in its tooltip")
doneRow.scripts.OnLeave(doneRow)
check(QL.tabs.done.text.text:find("1", 1, true) and QL.tabs.ah.text.text:find("1", 1, true), "the tabs count them")
QL.tabs.ah.scripts.OnClick(QL.tabs.ah)
rows, all = shownRows(QL.rows)
check(all:find("Silk Cloth", 1, true) and all:find("3/10", 1, true) and all:find("Quest One", 1, true) and not all:find("Bound Thing", 1, true),
  "Auction: Silk Cloth 3/10 for Quest One")
M.shift, M.chatOpen = true, true
rows[1].scripts.OnClick(rows[1], "LeftButton")
M.shift, M.chatOpen = false, false
check(M.linked[#M.linked] and M.linked[#M.linked]:find("Silk Cloth", 1, true), "Shift+click: the item's link in chat")
M.shift = true
rows[1].scripts.OnClick(rows[1], "LeftButton")
M.shift = false
check(M.opened[#M.opened] and M.opened[#M.opened]:find("Silk Cloth", 1, true), "no chat line open: one opened with the link")
QL.tabs.all.scripts.OnClick(QL.tabs.all)
-- the search box: a quest by its name, what it wants, its zone, who takes it; an item by its name
local box = QL.search
box:SetFocus()
box:SetText("silk")
rows, all = shownRows(QL.rows)
check(all:find("Quest One", 1, true) and not all:find("Quest Two", 1, true) and QL.tabs.all.text.text:find("1", 1, true),
  "'silk': the quest that wants Silk Cloth")
box:SetText("Quest Two")
rows, all = shownRows(QL.rows)
check(all:find("Quest Two", 1, true) and not all:find("Quest One", 1, true), "by its name")
box:SetText("gornek")
rows, all = shownRows(QL.rows)
check(all:find("Nothing found", 1, true) and QL.tabs.done.text.text:find("1", 1, true), "'gornek': none here, the Done tab counts one")
QL.tabs.done.scripts.OnClick(QL.tabs.done)
rows, all = shownRows(QL.rows)
check(all:find("Quest Two", 1, true), "there: the one Gornek takes")
QL.tabs.all.scripts.OnClick(QL.tabs.all)
box:SetText("durotar")
rows, all = shownRows(QL.rows)
check(all:find("Quest One", 1, true) and all:find("Quest Two", 1, true), "a zone's name: all its quests")
QL.tabs.ah.scripts.OnClick(QL.tabs.ah)
box:SetText("boar")
rows, all = shownRows(QL.rows)
check(all:find("Nothing found", 1, true) and not all:find("Silk Cloth", 1, true), "Auction: the search there too")
box.scripts.OnEscapePressed(box)
rows, all = shownRows(QL.rows)
check(box:GetText() == "" and QL.filter == "" and all:find("Silk Cloth", 1, true) and not box:HasFocus(), "Esc: all again")
QL.tabs.all.scripts.OnClick(QL.tabs.all)
-- a click: the quest's page, the map on it
qrow.scripts.OnClick(qrow, "LeftButton")
M.tick(0.02, 40)
check(QL.detail == 1 and QL.dpage.shown and not QL.listPage.shown, "a click: the quest's page")
local drows, dtext = shownRows(QL.drows)
check(dtext:find("Quest One", 1, true) and dtext:find("Slay 8 boars", 1, true) and dtext:find("Kill the boars of Durotar", 1, true),
  "its text: what to do, its story")
check(dtext:find("Objectives", 1, true) and dtext:find("Silk Cloth: 3/10", 1, true) and dtext:find("on the AH", 1, true), "its objectives, the AH one marked")
check(dtext:find("Experience: 450", 1, true) and dtext:find("1250 copper", 1, true) and dtext:find("Boar Hide Belt", 1, true)
  and dtext:find("Choose one", 1, true) and dtext:find("Shield", 1, true), "its rewards: XP, money, items, the choice")
-- (a client with none of the game's money writers: gold, silver, copper with their coins all the same)
local realCoin = GetCoinTextureString
GetCoinTextureString = nil
QL.fill()
local _, dtext2 = shownRows(QL.drows)
check(dtext2:find("Money: 12|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t 50|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t", 1, true)
  and not dtext2:find("Money: 1250", 1, true), "money in silver and copper, never a bare number")
GetCoinTextureString = realCoin
QL.fill()
local belt
for _, r in ipairs(drows) do if r.reward and r.reward.name == "Boar Hide Belt" then belt = r end end
belt.scripts.OnEnter(belt)
check(GameTooltip.lines[1] == "reward:1:1", "a reward's tooltip: the game's own")
belt.scripts.OnLeave(belt)
local s = view.child.scale
local qx = (0.33 + 0.04 * 0.52) * 1002
local seen = view.hs + (view:GetWidth() - 264) / (2 * s)
check(near(seen, qx, 0.5), ("and the map on its icon, in the middle of what the list leaves (%.2f vs %.2f)"):format(seen, qx))
-- track, navigate, share, abandon
local B = QL.buttons
B.watch.scripts.OnClick(B.watch)
check(M.watched[1] ~= nil and B.watch.text.text == "Untrack", "Track: tracked")
B.nav.scripts.OnClick(B.nav)
check(M.waypoint and M.waypoint.uiMapID == 1411 and near(M.waypoint.position.x, 0.52, 1e-6) and M.tracked, "Navigate: the game's waypoint on its objective, with the arrow")
check(B.nav.text.text == "No arrow", "the button says how to stop it")
M.tick(0.6, 6)
check(QL.nav and QL.nav.id == 1, "still navigating after a while")
M.complete[1] = true
QL.dirty = true
M.tick(0.6, 2)
check(QL.nav and QL.nav.complete, "done: navigation goes on, to where it's handed in")
M.complete[1] = nil
QL.dirty = true
M.tick(0.6, 2)
B.nav.scripts.OnClick(B.nav)
check(QL.nav == nil and M.waypoint == nil, "No arrow: the waypoint gone")
check(not B.share.enabled, "Share: not in a group, can't")
B.drop.scripts.OnClick(B.drop)
local yes, warned
for _, fr in ipairs(M.frames) do
  if fr.kind == "Button" and fr.text and fr.shown and fr.text.text then
    if fr.text.text == "Yes, abandon" then yes = fr end
    if fr.text.text:find("Quest Satchel", 1, true) then warned = true end
  end
end
check(yes and warned and M.abandoned == nil, "Abandon: asks first, says which items go with it")
yes.scripts.OnClick(yes)
check(M.abandoned == 1 and not QL.dpage.shown, "yes: abandoned (the game's own), back to the list")
M.abandoned = nil
-- right-click: the same as a menu
M.group.party2 = { name = "Pal", map = 1411, x = 0.1, y = 0.1 }
qrow.scripts.OnClick(qrow, "RightButton")
local entries = {}
for _, fr in ipairs(M.frames) do
  if fr.kind == "Button" and fr.fn ~= nil and fr.shown and fr.text then entries[fr.text.text] = fr end
end
check(entries["Quest details"] and entries["Untrack"] and entries["Navigate (arrow)"] and entries["Share with your group"]
  and entries["Link in chat"] and entries["Abandon quest ..."], "right-click: details, track, navigate, share, link, abandon")
entries["Share with your group"].scripts.OnClick(entries["Share with your group"])
check(M.pushed == 2, "shared with the group (the game's own)")
M.group.party2 = nil
do
local function menuLink()
  qrow.scripts.OnClick(qrow, "RightButton")
  for _, fr in ipairs(M.frames) do
    if fr.kind == "Button" and fr.shown and fr.text and fr.text.text == "Link in chat" then fr.scripts.OnClick(fr) end
  end
end
M.chatOpen = true
menuLink()
M.chatOpen = false
check(M.linked[#M.linked]:find("quest:1", 1, true), "its link in chat")
menuLink()
check(M.opened[#M.opened] and M.opened[#M.opened]:find("quest:1", 1, true), "no chat line open: one opened with its link")
-- Shift+click on a quest in the list: tracked (Blizzard's quest log's way), again: not any more; the
-- game tracking its most already: not, and said why
M.shift = true
local was = M.watched[1] ~= nil
qrow.scripts.OnClick(qrow, "LeftButton")
check((M.watched[1] ~= nil) == not was, "Shift+click on a quest in the list: tracked, or not any more (was " .. tostring(was) .. ")")
qrow.scripts.OnClick(qrow, "LeftButton")
check((M.watched[1] ~= nil) == was, "again: as it was")
M.watched[1] = nil
Constants = { QuestWatchConsts = { MAX_QUEST_WATCHES = 25 } }
C_QuestLog.GetNumQuestWatches = function() return 25 end
qrow.scripts.OnClick(qrow, "LeftButton")
check(M.watched[1] == nil and M.errorsShown[#M.errorsShown] and M.errorsShown[#M.errorsShown]:find("25", 1, true),
  "25 tracked already: not tracked, and why said")
C_QuestLog.GetNumQuestWatches, Constants = nil, nil
M.watched[1] = was and 0 or nil
M.shift = false
end
-- a click on its icon on the map: its page
QL.closeDetail()
M.tick(0.6, 2)
for _, it in ipairs(setAt("questie").items) do if it.icon == qIcon1 then q1 = it end end
M.at(view, q1.px, q1.py)
M.tick(0.05, 2)
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
check(QL.detail == 1 and QL.dpage.shown, "a click on its icon on the map: its page")
QL.closeDetail()
M.tick(0.6, 2)

---------------------------------------------------------------------------------------------------
-- the quest navigated to: its icons on Blizzard's gold ring and glow (under Questie's), while it's
-- navigated to; the game's own navigation too (Blizzard's map, its tracker)
---------------------------------------------------------------------------------------------------
do
local ring = setAt("questNav")
for _, it in ipairs(setAt("questie").items) do
  if it.icon == qIcon1 then q1 = it end
  if it.icon == qIcon2 then q2 = it end
end
M.tick(0.6, 2)
check(ring and #ring.items == 0, "nothing navigated to: no gold ring")
QL.navigate(QL.byId(1))
M.tick(0.6, 2)
local it = ring.items[1]
check(#ring.items == 1 and it.atlas == "UI-QuestPoi-QuestNumber-SuperTracked" and it.under and it.under.atlas == "UI-QuestPoi-OuterGlow"
  and it.under.blend == "ADD", "navigating to a quest: its icon on Blizzard's gold ring, with its glow (added, as Blizzard's)")
check(it and near(it.wx, q1.wx) and near(it.wy, q1.wy) and it.size > q1.size and it.under.size > it.size, "round its icon, wider than it")
check(ring.level < setAt("questie").level and ring.hit == 0, "under Questie's icon, not in the mouse's way")
check(ns.Over.wpPoint and near(ns.Over.wpPoint.wx, q1.wx) and not ns.Over.wp.shown, "the waypoint there: no pin over the ring")
ns.View.glide(q1.wx, q1.wy, ns.View.fitWorld() * 4)
M.tick(0.02, 40)
check(#ring.active == 1 and ring.items[1].gmT and ring.items[1].gmT[1].atlas == "UI-QuestPoi-QuestNumber-SuperTracked"
  and ring.items[1].gmT[2].blend == "ADD", "drawn (Blizzard's atlas, the glow added)")
M.tick(0.6, 6)
check(#ring.items == 1, "still there a while later")
ns.View.glide(q1.wx, q1.wy, ns.View.fitWorld() * 1.2)
M.tick(0.02, 40)
local ni = setAt("questNavIcon")
check(#ni.active == 1 and ni.active[1].tex == "Interface\\Questie\\icon_monster" and #ring.active == 1 and active("questie") == 0,
  "zoomed out past Questie's icons: the quest navigated to all the same, its icon on the ring")
ns.View.glide(q1.wx, q1.wy, ns.View.fitWorld() * 4)
M.tick(0.02, 40)
check(#ni.active == 0 and active("questie") > 0, "zoomed in: Questie's own icon")
qIcon1.hidden = true
M.tick(0.6, 2)
check(#ring.items == 0, "its icon hidden by Questie: no ring either")
qIcon1.hidden = nil
M.tick(0.6, 2)
check(#ring.items == 1, "shown again: ringed again")
-- (the game's arrow on another quest since, from its tracker: that one's ring)
M.stQuest = 2
M.tick(0.6, 2)
check(#ring.items == 1 and near(ring.items[1].wx, q2.wx), "the game's arrow on another quest since: that one ringed")
M.stQuest = nil
M.tick(0.6, 2)
check(#ring.items == 1 and near(ring.items[1].wx, q1.wx), "and back on ours")
-- (a waypoint of your own elsewhere, not on the ring: its pin as before)
local wpBefore = M.waypoint
ns.Pins.setWaypoint(1411, 0.60, 0.70)
M.fire("USER_WAYPOINT_UPDATED")
M.tick(0.6, 2)
check(ns.Over.wpPoint and ns.Over.wp.shown, "a waypoint off the ring: its pin")
QL.navigate(QL.byId(1))
M.tick(0.6, 2)
check(not ns.Over.wp.shown, "navigating to the quest again: no pin over its ring")
GussoMapAPI.Set("questie", false)
M.tick(0.6, 2)
check(#ring.items == 0 and ns.Over.wp.shown, "Questie's icons off (no ring there): the pin back")
GussoMapAPI.Set("questie", true)
M.tick(0.6, 2)
check(#ring.items == 1 and not ns.Over.wp.shown, "on: ring, no pin")
QL.stopNav()
M.tick(0.1, 2)
check(#ring.items == 0, "navigation off: the ring gone")
M.stQuest = 2
M.fire("SUPER_TRACKING_CHANGED")
M.tick(0.1, 2)
check(#ring.items == 1 and near(ring.items[1].wx, q2.wx), "the game navigating to a quest (done: where it's handed in): ringed too")
GussoMapAPI.Set("questie", false)
M.tick(0.1, 2)
check(#ring.items == 0, "Questie's icons off: no ring")
GussoMapAPI.Set("questie", true)
M.stQuest = nil
M.fire("SUPER_TRACKING_CHANGED")
M.tick(0.1, 2)
check(#ring.items == 0, "the game's navigation off: gone")
end

---------------------------------------------------------------------------------------------------
-- the items a quest has you use: in the list under it, and on its page; a click uses it (the game's
-- own button for it, out of combat only), Shift+click links it, right-click the quest's options
---------------------------------------------------------------------------------------------------
do
local function useRows(pool)
  local out = {}
  for _, r in ipairs(pool) do
    if r.shown and r.useItem then out[r.useItem.id] = r end
  end
  return out
end
QL.dirty = true
M.tick(0.6, 2)
check(next(useRows(QL.rows)) == nil, "none in your bags: nothing to use")
M.bags[6000], M.bags[6001], M.bags[6002] = 1, 2, 1
M.fire("BAG_UPDATE_DELAYED")
M.tick(0.6, 2)
local ur = useRows(QL.rows)
local wand, disguise = ur[6000], ur[6001]
check(wand and wand.text.text == "Wand of Taming" and wand.icon.shown and wand.icon.file == "icon6000" and wand.quest and wand.quest.id == 1,
  "in your bags: under its quest, its icon and name")
check(disguise and disguise.text.text == "Disguise x2", "the one the quest gives you, to put on: too, how many")
check(not ur[4306] and not ur[4307], "the objectives' items, which do nothing when used: not")
check(not ur[6002], "one to bring along that could be put on (a sword to hand in): not")
local ub = wand.use
check(ub and ub.shown and ub.attrs.type1 == "item" and ub.attrs.item == "item:6000" and ub.attrs.useOnKeyDown == false,
  "Blizzard's own button over the row, for its item")
check(ub.parent == wand and ub.level > wand.level, "over its row")
ub.scripts.OnClick(ub, "LeftButton", false)
check(M.used[#M.used] == "item:6000", "a click: the item used")
local n = #M.used
ub.scripts.OnClick(ub, "LeftButton", true)
check(#M.used == n, "once a click (not on its down too)")
M.combat = true
ub.scripts.OnClick(ub, "LeftButton", false)
check(#M.used == n and M.errorsShown[#M.errorsShown]:find("combat", 1, true), "in combat: not used, and said why")
ub.scripts.OnEnter(ub)
check(GameTooltip.owner == wand and GameTooltip.lines[1] == "item:6000" and GameTooltip.lines[2]:find("Quest One", 1, true)
  and table.concat(GameTooltip.lines, " "):find("In combat", 1, true), "its tooltip: the item's, its quest, in combat what to do")
ub.scripts.OnLeave(ub)
M.combat = false
check(not GameTooltip.shown, "the tooltip goes")
M.shift, M.chatOpen = true, true
ub.scripts.OnClick(ub, "LeftButton", false)
check(#M.used == n and M.linked[#M.linked]:find("item:6000", 1, true), "Shift+click: its link, not used")
M.shift, M.chatOpen = false, false
local menuFor
local realMenu = QL.menu
QL.menu = function(q) menuFor = q end
ub.scripts.OnClick(ub, "RightButton", false)
QL.menu = realMenu
check(#M.used == n and menuFor and menuFor.id == 1, "right-click: the quest's options, not used")
-- (the list scrolled, or drawn anew: each row's own)
QL.fillList()
ur = useRows(QL.rows)
check(ur[6000] and ur[6000].use.attrs.item == "item:6000" and ur[6001].use.attrs.item == "item:6001", "drawn anew: still each its own")
local plain = 0
for _, r in ipairs(QL.rows) do
  if r.shown and not r.useItem and r.use and r.use.shown then plain = plain + 1 end
end
check(plain == 0, "no other row with a use button left on it")
-- its page
QL.open(QL.byId(1))
M.tick(0.6, 2)
local _, dt = shownRows(QL.drows)
local du = useRows(QL.drows)
check(dt:find("Items to use", 1, true) and du[6000] and du[6000].use.shown and du[6000].use.attrs.item == "item:6000", "on its page too")
du[6000].use.scripts.OnClick(du[6000].use, "LeftButton", false)
check(M.used[#M.used] == "item:6000", "and used from there")
-- all used up: gone
M.bags[6000], M.bags[6001], M.bags[6002] = 0, 0, 0
M.fire("BAG_UPDATE_DELAYED")
M.tick(0.6, 2)
check(next(useRows(QL.drows)) == nil and not du[6000].use:IsVisible(), "used up: gone from the page")
QL.closeDetail()
M.tick(0.6, 2)
check(next(useRows(QL.rows)) == nil and not wand.use:IsVisible(), "and from the list")
-- (a client without Blizzard's button: the row as before, a click opens the quest)
end

---------------------------------------------------------------------------------------------------
-- Questie's patrol paths: the ones Questie shows, each NPC's route once, in its colours; lit while
-- its NPC is pointed at; zoomed in only; a setting
---------------------------------------------------------------------------------------------------
do
local function wpath(route, pts, alpha, hostile)
  local pp = {}
  for i = 1, #pts, 2 do pp[#pp + 1] = { x = pts[i], y = pts[i + 1] } end
  return { uiMapId = 1411, points = pp, route = route, hostile = hostile, alphaW = alpha }
end
local pA1 = wpath("m_100:14:1", { 50, 40, 52, 41, 54, 43 }, 1)
local pA2 = wpath("m_100:14:1", { 50, 40, 52, 41, 54, 43 }, 0.5)       -- (the same NPC, for another quest)
local pB = wpath("m_101:14:1", { 45, 35, 46, 36 }, 1, true)              -- (one you fight)
local pHidden = wpath("m_102:14:1", { 60, 60, 61, 61 }, nil)             -- (its icon hidden)
local pAway = { uiMapId = 99999, points = { { x = 1, y = 1 }, { x = 2, y = 2 } }, route = "m_103:1:1", alphaW = 1 }
local invalidated = 0
modules.WaypointMap = { Invalidate = function() invalidated = invalidated + 1 end }
modules.QuestieWaypoints = {
  paths = { [pA1] = true, [pA2] = true, [pB] = true, [pHidden] = true, [pAway] = true },
  WorldMapAlpha = function(p) return p.alphaW end,
  IsHighlighted = function(p) return p.lit or false end,
  Color = function(p)
    if p.lit then return { 0.93, 0.46, 0.13, 0.8 } end
    return p.hostile and { 1, 0.2, 0, 0.7 } or { 1, 0.72, 0, 0.5 }
  end,
}
Questie = { db = { profile = { waypointWidth = 3 } } }
GussoMap_Toggle()
GussoMap_Toggle()   -- (Questie there as the map opens)
ns.View.glide(q1.wx, q1.wy, ns.View.fitWorld() * 4)
M.tick(0.2, 30)
local PW = ns.QuestiePaths
local function drawn()
  local out = {}
  for i = 1, PW.lines and PW.lines.n or 0 do out[#out + 1] = PW.lines.lines[i] end
  return out
end
local L = drawn()
check(#L == 6, "the two routes shown, each once: 3 segments, each edged (" .. #L .. " lines)")
local cores, gold, red = 0, 0, 0
for _, l in ipairs(L) do
  if l.color[1] == 0 and l.color[2] == 0 then
    check(l.gmPx > 3, "an edge, wider")
  else
    cores = cores + 1
    if near(l.color[2], 0.72) then gold = gold + 1 end
    if near(l.color[2], 0.2) then red = red + 1 end
    check(l.color[4] <= 1 and l.color[4] > 0.5, "in Questie's colour, clearly seen (" .. l.color[4] .. ")")
  end
end
check(cores == 3 and gold == 2 and red == 1, "Questie's colours: gold, red for one you fight")
local a = L[1]
local ax, ay = ns.Geo.toWorld(1411, 0.50, 0.40)
local found = false
for _, l in ipairs(L) do if l.from and near(l.from[1], ax) and near(-l.from[2], ay) then found = true end end
check(found, "where Questie has it")
-- its NPC pointed at: lit as Questie lights it (its lit copy drawn)
pA2.lit = true
modules.WaypointMap.Invalidate()
M.tick(0.2, 2)
check(invalidated > 0, "Questie's own redraw still done")
local lit = 0
for _, l in ipairs(drawn()) do if l.color[1] == 0.93 then lit = lit + 1 end end
check(lit == 2, "its NPC pointed at: its path lit, as Questie lights it (" .. lit .. ")")
pA2.lit = nil
modules.WaypointMap.Invalidate()
M.tick(0.2, 2)
lit = 0
for _, l in ipairs(drawn()) do if l.color[1] == 0.93 then lit = lit + 1 end end
check(lit == 0 and #drawn() == 6, "and back")
-- an icon hidden since: its path too
pB.alphaW = nil
modules.WaypointMap.Invalidate()
M.tick(0.2, 2)
check(#drawn() == 4, "an NPC's icon hidden by Questie: its path too")
pB.alphaW = 1
modules.WaypointMap.Invalidate()
M.tick(0.2, 2)
check(#drawn() == 6, "shown again")
-- zoomed out: none (as Questie's icons)
ns.View.glide(q1.wx, q1.wy, ns.View.fitWorld() * 1.2)
M.tick(0.05, 40)
check(#drawn() == 0, "zoomed out: none")
ns.View.glide(q1.wx, q1.wy, ns.View.fitWorld() * 4)
M.tick(0.05, 40)
check(#drawn() == 6, "zoomed in again: there")
-- far away: not drawn
ns.View.glide(q1.wx + 300, q1.wy, ns.View.fitWorld() * 4)
M.tick(0.05, 40)
check(#drawn() == 0, "elsewhere: not drawn")
ns.View.glide(q1.wx, q1.wy, ns.View.fitWorld() * 4)
M.tick(0.05, 40)
GussoMapAPI.Set("questiePaths", false)
M.tick(0.2, 2)
check(#drawn() == 0, "the setting off: none")
GussoMapAPI.Set("questiePaths", true)
M.tick(0.2, 2)
check(#drawn() == 6, "on: there")
-- Questie's width setting
Questie.db.profile.waypointWidth = 6
PW.drawn = nil
PW.draw()
local wide = false
for _, l in ipairs(drawn()) do if l.color[1] ~= 0 and l.gmPx >= 4 then wide = true end end
check(wide, "as wide as Questie's setting")
check(#M.errors == 0, "no errors (" .. #M.errors .. ")")
end

---------------------------------------------------------------------------------------------------
-- Questie's icons on one another (one NPC: a quest to hand in to him, another to pick up from him):
-- drawn in Questie's order, the one to hand in to on top (as on Blizzard's map); and the one on top
-- answers the mouse first
---------------------------------------------------------------------------------------------------
do
local avail = icon("QuestieFrame4", 5, "available", 48, 38)   -- (where quest 2 is handed in)
avail.glowTexture.shown = true
avail.glowTexture:SetTexture("Interface\\Questie\\glow")
qIcon1:SetFrameLevel(2016)
avail:SetFrameLevel(2021)
qIcon2:SetFrameLevel(2024)
modules.HBDPins.worldmapPins[avail] = { x = 5, y = 6 }
local QI = ns.QuestieIcons
QI.rebuild(true)
local set = setAt("questie")
local function find()
  local qa, qc, qo
  for _, it in ipairs(set.items) do
    if it.icon == avail then qa = it elseif it.icon == qIcon2 then qc = it elseif it.icon == qIcon1 then qo = it end
  end
  return qa, qc, qo
end
ns.View.glide(q2.wx, q2.wy, ns.View.fitWorld() * 4)
M.tick(0.05, 40)
local qa, qc, qo = find()
check(qa and qc and qo and qc.layer > qa.layer and qa.layer > qo.layer, "Questie's order: to hand in, over to pick up, over an objective")
check(qc.gmT and qa.gmT and qc.gmT[1].sub > qa.gmT[1].sub and qa.gmT[1].sub > qo.gmT[1].sub, "drawn so: the ? over the !")
check(qa.gmT[2] and qa.gmT[2].sub < qo.gmT[1].sub, "a glow under every icon")
local s2, found = ns.Marks.at(qc.px, qc.py)
check(s2 == set and found[1] == qc and found[2] == qa, "the mouse over both: the one on top first (the ?)")
-- (Questie's levels all the same: the one to hand in to on top all the same)
qIcon1:SetFrameLevel(2016)
avail:SetFrameLevel(2016)
qIcon2:SetFrameLevel(2016)
QI.rebuild()
M.tick(0.05, 2)
qa, qc, qo = find()
check(qc.layer > qa.layer and qc.gmT and qc.gmT[1].sub > qa.gmT[1].sub, "no order from Questie: the ? on top still")
-- (the next look the same: nothing drawn anew)
local before = qc.gmT
QI.rebuild()
check(find() and select(2, find()).gmT == before, "nothing changed: left as drawn")
modules.HBDPins.worldmapPins[avail] = nil
QI.rebuild()
check(#set.items == 2, "gone again: Questie's two")
end

---------------------------------------------------------------------------------------------------
-- where Questie shows nothing for a quest of yours (a quest it doesn't know, its objectives' icons off
-- in its settings, an objective it can't place, hidden): the game's own place for it, as Blizzard's
-- map shows it: a marker there, the quest's page and its navigation on it, ringed as Blizzard's
---------------------------------------------------------------------------------------------------
do
local savedLog, savedOnMap, savedUi, savedObj = M.log, M.onMap[1411], GetQuestUiMapID, C_QuestLog.GetQuestObjectives
M.log = { { title = "Durotar", isHeader = true }, { title = "Quest One", level = 5, questID = 1 }, { title = "Quest Two", level = 6, questID = 2 },
  { title = "Eastern Plaguelands", isHeader = true }, { title = "The Lost Tablets", level = 58, questID = 7 },
  { title = "Done Elsewhere", level = 10, questID = 8 }, { title = "Into the Chasm", level = 15, questID = 9 },
  { title = "Deep Down", level = 20, questID = 13 } }
M.complete[8] = true
M.onMap[1411] = { { questID = 1, x = 0.52, y = 0.42 }, { questID = 2, x = 0.48, y = 0.38 }, { questID = 7, x = 0.30, y = 0.60 },
  { questID = 8, x = 0.70, y = 0.70 } }
M.maps[2002] = { name = "Unknown Depths", type = 4, parent = 1411 }
local UI_MAP = { [1] = 1411, [2] = 1411, [7] = 1411, [8] = 1411, [9] = 2000, [13] = 2002 }
GetQuestUiMapID = function(id, ignoreWaypoints) return UI_MAP[id] or 0 end
C_QuestLog.GetNextWaypoint = function(id) if id == 13 then return 1411, 0.40, 0.50 end end
C_QuestLog.GetNextWaypointText = function(id) if id == 13 then return "Take the path down" end end
C_QuestLog.GetQuestObjectives = function(id)
  if id == 7 then return { { text = "Third Mosh'aru Tablet: 0/1", finished = false, type = "item", numFulfilled = 0, numRequired = 1 } } end
  return savedObj(id)
end
M.fire("QUEST_LOG_UPDATE")
M.fire("QUEST_POI_UPDATE")
ns.View.glide(q1.wx, q1.wy, ns.View.fitWorld() * 4)
M.tick(0.05, 40)
local set = setAt("questPOI")
local function byQuest()
  local out = {}
  for _, it in ipairs(set.items) do out[it.quest.id] = it end
  return out
end
local P = byQuest()
local w7x, w7y = ns.Geo.toWorld(1411, 0.30, 0.60)
check(P[7] and near(P[7].wx, w7x) and near(P[7].wy, w7y) and P[7].atlas == "Quest-In-Progress-Icon-yellow" and P[7].under
  and P[7].under.atlas == "UI-QuestPoi-QuestNumber", "a quest Questie shows nothing for: the game's marker where Blizzard's map has it")
check(P[8] and P[8].atlas == "UI-QuestIcon-TurnIn-Normal", "done, Questie with no one to hand it in to: the game's ? where it's handed in")
local rfc
for _, e in ipairs(ns.MapPlaces.instances) do
  for _, inst in ipairs(e[4]) do if inst[2] == "Ragefire Chasm" then rfc = e end end
end
local ex, ey = ns.Places.entrancePoint(rfc)
check(P[9] and near(P[9].wx, ex) and near(P[9].wy, ey) and P[9].place.via == "dungeon", "in a dungeon: at its entrance")
local w13x, w13y = ns.Geo.toWorld(1411, 0.40, 0.50)
check(P[13] and near(P[13].wx, w13x) and P[13].atlas == "poi-traveldirections-arrow" and P[13].place.via == "waypoint",
  "a dungeon without a known entrance: the game's way there, its arrow")
check(not P[1] and not P[2], "Questie shows them there: no marker of the game's too")
check(set.level > setAt("questie").level and set.minZoom == setAt("questie").minZoom, "over Questie's icons, from the zoom they show at")
check(#set.active >= 3, "drawn (" .. #set.active .. ")")
-- (Questie's icon hidden, as in a place you haven't been to: the game's marker in its place)
qIcon1.hidden = true
M.fire("QUEST_POI_UPDATE")
M.tick(0.4, 2)
P = byQuest()
local w1x, w1y = ns.Geo.toWorld(1411, 0.52, 0.42)
check(P[1] and near(P[1].wx, w1x) and near(P[1].wy, w1y), "Questie's icon hidden: the game's marker there")
qIcon1.hidden = nil
M.fire("QUEST_POI_UPDATE")
M.tick(0.4, 2)
check(not byQuest()[1], "shown again: Questie's only")
-- (Questie has its icons, but this map can't reach them, as with Questie 12.21 before: the game's
-- markers in their place, not nothing at all; so too with Questie's icons off here)
local pinsWere = modules.HBDPins
modules.HBDPins = {}
ns.QuestieIcons.rebuild()
M.fire("QUEST_POI_UPDATE")
M.tick(0.4, 2)
P = byQuest()
check(P[1] and near(P[1].wx, w1x) and near(P[1].wy, w1y), "Questie's icons out of reach: the game's marker there")
modules.HBDPins = pinsWere
ns.QuestieIcons.rebuild()
M.fire("QUEST_POI_UPDATE")
M.tick(0.4, 2)
check(not byQuest()[1], "reached again: Questie's only")
GussoMapAPI.Set("questie", false)
M.fire("QUEST_POI_UPDATE")
M.tick(0.4, 2)
check(byQuest()[1], "Questie's icons off here: the game's marker")
GussoMapAPI.Set("questie", true)
M.fire("QUEST_POI_UPDATE")
M.tick(0.4, 2)
check(not byQuest()[1], "on again: Questie's only")
-- the mouse over it: the quest and what's left to do, its area lit; a click: its page
local it7 = byQuest()[7]
ns.View.glide(it7.wx, it7.wy, ns.View.fitWorld() * 4)
M.tick(0.05, 40)
it7 = byQuest()[7]
local s2, found = ns.Marks.at(it7.px, it7.py)
check(s2 == set and found[1] == it7, "the mouse over it: it")
GameTooltip:SetOwner(view)
set.tip(set, found, GameTooltip)
local lines = table.concat(GameTooltip.lines, " | ")
check(lines:find("The Lost Tablets", 1, true) and lines:find("Third Mosh'aru Tablet: 0/1", 1, true) and lines:find("Click: quest details", 1, true),
  "its tooltip: the quest, what's left to do, what a click does: " .. lines)
check(ns.Areas.hovered and ns.Areas.hovered[7], "its area lit")
set.leave(set, found)
check(ns.Areas.hovered == nil, "and not any more")
GameTooltip:SetOwner(view)
set.tip(set, { byQuest()[9] }, GameTooltip)
check(table.concat(GameTooltip.lines, " | "):find("In Ragefire Chasm: its entrance", 1, true), "a dungeon's: says so")
GameTooltip:SetOwner(view)
set.tip(set, { byQuest()[13] }, GameTooltip)
check(table.concat(GameTooltip.lines, " | "):find("Take the path down", 1, true), "the way there: the game's words for it")
check(set.click(set, it7) and QL.detail == 7 and QL.dpage.shown, "a click: its page")
-- its page: the map on the game's place, zoomed in as far as its area shows
ns.View.glide(q1.wx + 150, q1.wy + 100, ns.View.fitWorld() * 1.2)
M.tick(0.05, 40)
QL.open(QL.byId(7))
M.tick(0.02, 40)
local s = view.child.scale
local seen = view.hs + (view:GetWidth() - 264) / (2 * s)
check(near(seen, w7x, 0.5) and ns.View.zoom() >= ns.DETAIL_FADE[1], ("its page: the map on the game's place (%.2f vs %.2f), zoomed in"):format(seen, w7x))
-- navigate: the game's own arrow to it (its way there), the marker on Blizzard's gold ring
local wp = M.waypoint
QL.buttons.nav.scripts.OnClick(QL.buttons.nav)
check(M.stQuest == 7 and QL.nav and QL.nav.game and M.waypoint == wp, "Navigate: the game's own navigation to it, no waypoint of ours")
M.tick(0.4, 3)
local ring = setAt("questNav")
it7 = byQuest()[7]
check(#ring.items == 1 and near(ring.items[1].wx, w7x) and ring.items[1].size == 28,
  "navigated: Blizzard's gold ring under it, as big as its button")
check(it7.atlas == "Quest-In-Progress-Icon-Brown" and it7.under == nil, "its own button off, the icon Blizzard's for the one navigated to")
ns.View.glide(it7.wx, it7.wy, ns.View.fitWorld() * 1.2)
M.tick(0.05, 40)
local ni = setAt("questNavIcon")
check(#ni.active == 1 and ni.active[1].atlas == "Quest-In-Progress-Icon-Brown" and #ring.active == 1 and #set.active == 0,
  "zoomed out: the quest navigated to all the same, on its ring (as Blizzard's continent map)")
ns.View.glide(it7.wx, it7.wy, ns.View.fitWorld() * 4)
M.tick(0.05, 40)
check(#ni.active == 0 and #set.active > 0 and #ring.active == 1, "zoomed in: the marker itself")
QL.buttons.nav.scripts.OnClick(QL.buttons.nav)
M.tick(0.4, 3)
check(QL.nav == nil and (M.stQuest or 0) == 0 and #ring.items == 0 and byQuest()[7].under ~= nil, "No arrow: the game's navigation off, as it was")
QL.closeDetail()
M.tick(0.6, 2)
-- (the list pointed at: its marker ringed, as Questie's icons are)
QL.light(QL.byId(8))
local lit = setAt("questRing")
check(#lit.items == 1 and near(lit.items[1].wx, byQuest()[8].wx), "pointed at in the list: its marker ringed")
QL.light(nil)
-- no place at all on a map of the world: the game's map for it; else the quest log's zone
UI_MAP[14] = 1413
QL.go({ id = 14, title = "Somewhere", complete = false, header = "Durotar" })
M.tick(0.02, 40)
local bl, bt, br, bb = ns.Geo.rect(1413)
local cx = view.hs + view:GetWidth() / (2 * view.child.scale)
check(cx > bl and cx < br, "no place known but its map: the map on that map (The Barrens)")
-- the setting
GussoMapAPI.Set("gamePOI", false)
check(#set.items == 0, "the setting off: none")
GussoMapAPI.Set("gamePOI", true)
check(#set.items >= 4, "on: there")
-- back as it was
M.log, M.onMap[1411], GetQuestUiMapID, C_QuestLog.GetQuestObjectives = savedLog, savedOnMap, savedUi, savedObj
C_QuestLog.GetNextWaypoint, C_QuestLog.GetNextWaypointText = nil, nil
M.complete[8], M.maps[2002] = nil, nil
M.fire("QUEST_LOG_UPDATE")
M.fire("QUEST_POI_UPDATE")
M.tick(0.6, 3)
check(#set.items == 0, "none of the game's markers left")
check(#M.errors == 0, "no errors (" .. #M.errors .. ")")
end

---------------------------------------------------------------------------------------------------
-- your corpse while you're dead: where the game has it, with Blizzard's mark for it, at every zoom;
-- out of the view an arrow at the edge to it; pointed at, what it is
---------------------------------------------------------------------------------------------------
do
local cset = setAt("corpse")
M.tick(0.1, 2)
check(cset and #cset.items == 0, "alive: no corpse")
M.corpse = { m = 1411, x = 0.45, y = 0.55 }
C_DeathInfo = { GetCorpseMapPosition = function(m)
  local c = M.corpse
  if c and c.m == m then return CreateVector2D(c.x, c.y) end
end }
M.fire("PLAYER_DEAD")
M.tick(0.1, 2)
local cwx, cwy = ns.Geo.toWorld(1411, 0.45, 0.55)
check(#cset.items == 1 and near(cset.items[1].wx, cwx) and near(cset.items[1].wy, cwy) and cset.items[1].tex == "Interface\\Minimap\\POIIcons"
  and cset.items[1].coords and cset.items[1].coords[1] == 0.56640625, "dead: your corpse where the game has it, with Blizzard's mark")
check(cset.minZoom == 0 and cset.level >= 28, "at every zoom, over the rest")
-- (in another zone of the continent: found on the continent's map)
M.corpse = { m = 1414, x = 0.40, y = 0.80 }
M.fire("PLAYER_ALIVE")
M.tick(0.1, 2)
local kx, ky = ns.Geo.toWorld(1414, 0.40, 0.80)
check(#cset.items == 1 and near(cset.items[1].wx, kx) and near(cset.items[1].wy, ky), "in another zone: found on the continent's map")
-- out of the view: an arrow at the edge to it; in view: the mark, no arrow
ns.View.glide(q1.wx, q1.wy, ns.View.fitWorld() * 8)
M.tick(0.05, 40)
local px, py = ns.View.toView(kx, ky)
local edge = ns.Over.edges.corpse
check(edge and edge.on and #cset.active == 0, ("out of the view (%.0f, %.0f): an arrow at its edge"):format(px, py))
ns.View.glide(kx, ky, ns.View.fitWorld() * 8)
M.tick(0.05, 40)
check(not edge.on and #cset.active == 1, "in view: its mark, no arrow")
ns.View.glide(kx, ky, ns.View.fitWorld() * 1.0)
M.tick(0.05, 40)
check(#cset.active == 1, "zoomed all the way out: still there")
local it = cset.active[1]
local s2, found = ns.Marks.at(it.px, it.py)
check(s2 == cset, "the mouse over it: it")
GameTooltip:SetOwner(view)
cset.tip(cset, found, GameTooltip)
check(GameTooltip.lines[1]:find("corpse", 1, true), "pointed at: your corpse (" .. tostring(GameTooltip.lines[1]) .. ")")
-- alive again: gone
M.corpse = nil
M.fire("PLAYER_UNGHOST")
M.tick(0.1, 2)
check(#cset.items == 0 and not edge.on, "alive again: gone, the arrow too")
C_DeathInfo = nil
check(#M.errors == 0, "no errors (" .. #M.errors .. ")")
end

---------------------------------------------------------------------------------------------------
-- search
---------------------------------------------------------------------------------------------------
local F = ns.Search
F.box:SetFocus()
F.box:SetText("barr")
check(F.results:IsShown() and F.found[1] and F.found[1].name == "The Barrens", "search: The Barrens first")
F.box:SetText("rage")
check(F.found[1] and F.found[1].name == "Ragefire Chasm", "a dungeon")
F.box:SetText("orgr")
check(F.found[1] and F.found[1].name == "Orgrimmar", "the city before its flight master")
F.box.scripts.OnEnterPressed(F.box)
M.tick(0.02, 40)
check(not F.results:IsShown() and F.box:GetText() == "" and not F.box:HasFocus(), "Enter: there, the box cleared")
F.box:SetFocus()
F.box:SetText("zzzz")
check(#F.found == 0 and F.results:IsShown() and F.empty.shown, "nothing found: says so")
F.box.scripts.OnEscapePressed(F.box)
check(not F.results:IsShown(), "Esc: away")

---------------------------------------------------------------------------------------------------
-- guild and friends
---------------------------------------------------------------------------------------------------
M.fire("GUILD_ROSTER_UPDATE")
M.tick(1.1, 2)
M.fire("CHAT_MSG_ADDON", "OpenMapLoc", "L1\t1411\t0.6000\t0.6000\tMAGE\t50", "GUILD", "Mage-Firstborn")
M.tick(1.1, 2)
local dots = setAt("social").items
check(#dots == 1 and dots[1].name == "Mage" and near(dots[1].r, 0.25), "a guild mate's dot in their class colour")
local badges = setAt("socialZones").items
check(#badges == 1 and Geo == nil and ns.Geo.name(badges[1].map) == "The Barrens", "a badge on the zone of one who doesn't share")
M.fire("CHAT_MSG_ADDON", "OpenMapLoc", "L0", "GUILD", "Mage-Firstborn")
M.tick(1.1, 2)
check(#setAt("social").items == 0, "stopped sharing: the dot goes")
M.fire("CHAT_MSG_ADDON", "OpenMapLoc", "L1\t1411\t0.6\t0.6\tMAGE\t50", "WHISPER", "Stranger-Firstborn")
M.tick(1.1, 2)
check(#setAt("social").items == 0, "a whisper from someone not a friend: nothing")
M.fire("CHAT_MSG_ADDON", "OpenMapLoc", "L1\t1411\t0.5\t0.4\tPALADIN\t54", "GUILD", "Gusso-Firstborn")
M.tick(1.1, 2)
check(#setAt("social").items == 0, "your own place back from the guild: no dot of you")
-- Forever: a name and a surname (UnitName gives them apart; the roster and the chat together, with
-- the realm): you, back from the guild and on its roster, aren't a guild mate
local realUnitName, realRoster = UnitName, GetGuildRosterInfo
RegionalUniqueNamesEnabled = function() return true end
Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }
function UnitName(u)
  if u == "player" then return "Gusso", "Firstborn" end
  if M.group[u] then return M.group[u].name, M.group[u].surname end
end
function GetGuildRosterInfo(i)
  if i == 1 then return "Gusso Firstborn-CAMWOWEU5Realm1PvE", "", 0, 54, "Paladin", "Durotar", "", "", true, 0, "PALADIN" end
  if i == 2 then return "Kroko Hroch-CAMWOWEU5Realm1PvE", "", 0, 40, "Warrior", "The Barrens", "", "", true, 0, "WARRIOR" end
end
local S = ns.Social
M.fire("GUILD_ROSTER_UPDATE")
M.tick(1.1, 2)
check(S.roster["Kroko Hroch-CAMWOWEU5Realm1PvE"] and not S.roster["Gusso Firstborn-CAMWOWEU5Realm1PvE"], "Forever: you're not on the roster's map, your guild mate is")
M.fire("CHAT_MSG_ADDON", "OpenMapLoc", "L1\t1411\t0.5000\t0.4000\tPALADIN\t54", "GUILD", "Gusso Firstborn-CAMWOWEU5Realm1PvE")
M.fire("CHAT_MSG_ADDON", "OpenMapLoc", "L1\t1411\t0.6000\t0.6000\tWARRIOR\t40", "GUILD", "Kroko Hroch-CAMWOWEU5Realm1PvE")
M.tick(1.1, 2)
dots = setAt("social").items
check(#dots == 1 and dots[1].name == "Kroko Hroch", "Forever: no dot of you chasing you, your guild mate's there (" .. #dots .. ")")
M.group.party1 = { name = "Kroko", surname = "Hroch", map = 1411, x = 0.6, y = 0.6 }
S.dirty = true
M.tick(1.1, 2)
check(#setAt("social").items == 0, "in your group: only the group's dot of them")
M.group.party1 = nil
M.fire("CHAT_MSG_ADDON", "OpenMapLoc", "L0", "GUILD", "Kroko Hroch-CAMWOWEU5Realm1PvE")
UnitName, GetGuildRosterInfo, RegionalUniqueNamesEnabled, Constants = realUnitName, realRoster, nil, nil
M.fire("GUILD_ROSTER_UPDATE")
M.tick(1.1, 2)
check(#setAt("social").items == 0 and S.roster["Grunt-Firstborn"], "back as it was")
-- your own place: sent to the guild once you share it, never from an instance
GussoMapAPI.Set("share", true)
M.tick(2.1, 2)
local sentL1
for _, m in ipairs(M.sent) do if m[2]:sub(1, 2) == "L1" and m[3] == "GUILD" then sentL1 = m[2] end end
check(sentL1 and sentL1:find("^L1\t1411\t"), "your place to the guild: " .. tostring(sentL1))
M.instance = true
M.tick(2.1, 2)
check(M.sent[#M.sent][2] == "L0", "in an instance: stopped, they're told")
M.instance = false
GussoMapAPI.Set("share", false)
local before = #M.sent
M.tick(2.1, 15)
local leaked = false
for i = before + 1, #M.sent do if M.sent[i][2]:sub(1, 2) == "L1" then leaked = true end end
check(not leaked, "sharing off: nothing sent")

---------------------------------------------------------------------------------------------------
-- inside a dungeon: its map as the map opens, this run's kills, what drops, the journal's quests
---------------------------------------------------------------------------------------------------
f:Hide()
M.now = M.now + 61
ForeverDungeonJournal_NS = { DB = { ["Ragefire Chasm"] = {
    bosses = {
      { name = "Oggleflint", aliases = { "Oggleflint" }, loot = { { 14149, "Subterranean Cape", "Back, Cloth", 3 } } },
      { name = "Taragaman the Hungerer", loot = { { 14145, "Cursed Felblade", "One-Hand, Sword", 3 } } },
      { name = "Jergosh the Invoker", loot = {} },
      { name = "Bazzalan" } },
    quests = { { id = 10, name = "Into the Chasm", level = 15, faction = "Horde", objective = "Kill things.", pickup = "Rahauro, Thunder Bluff", turnin = "Rahauro" },
      { id = 11, name = "Alliance Only", level = 15, faction = "Alliance" },
      { id = 12, name = "Chasm Errand", level = 16, requires = 13, faction = "Both", objective = "Fetch a thing.", pickup = "Grunt Ogg, Orgrimmar",
        turnin = "Grunt Ogg", rewards = "Choose: Boots or Gloves", rewardItems = { { 9001, "Errand Boots", 2 } } },
      { id = 13, name = "Old Chasm Job", level = 14, faction = "Horde" } } } },
  RUNLOG_ENCOUNTERS = { [1443] = { 0, "Oggleflint" } },
  OpenBossPage = function(key) M.djOpened = key end }
ForeverDungeonJournal_Toggle = function() end
GussoMapDB.dungeonTab = "bosses"
M.instance, M.instanceKind, M.instanceID = true, "party", 389
M.best, M.pos = 2000, nil
M.fire("PLAYER_ENTERING_WORLD")
GussoMap_Toggle()
M.tick(0.02, 5)
check(D.frame:IsShown() and D.inst[1] == 389 and D.inside == 389, "the map opened in Ragefire Chasm: its map")
check(D.djButton.shown and D.journalKey == "Ragefire Chasm", "the journal has it: its book")
local function cardText()
  local t = {}
  for _, r in ipairs(D.rows) do if r.shown then t[#t + 1] = r.text.text end end
  return table.concat(t, "\n")
end
check(cardText():find("1.  Oggleflint", 1, true) and cardText():find("ChatFrameExpandArrow", 1, true), "its bosses, the next one marked")
M.fire("ENCOUNTER_END", 1443, "Oggleflint", 1, 5, 1)
check(cardText():find("ReadyCheck-Ready", 1, true) and GussoMapDB.run and GussoMapDB.run.killed["oggleflint"], "Oggleflint killed: checked")
local tar
for _, r in ipairs(D.rows) do if r.shown and r.boss and r.boss.name == "Taragaman the Hungerer" then tar = r end end
check(tar and tar.text.text:find("ChatFrameExpandArrow", 1, true), "the next one now: Taragaman")
tar.scripts.OnClick(tar, "LeftButton")
check(cardText():find("Cursed Felblade", 1, true) and not cardText():find("Subterranean Cape", 1, true), "a click: what it drops")
local blade
for _, r in ipairs(D.rows) do if r.shown and r.itemID == 14145 then blade = r end end
blade.scripts.OnEnter(blade)
check(GameTooltip.lines[1] == "item:14145", "the item's own tooltip")
blade.scripts.OnLeave(blade)
-- the quests: yours, the ones you can take, the done ones; each opens over the card
table.insert(M.log, { title = "Into the Chasm", level = 15, questID = 10 })
M.doneQuests = { [13] = true }
D.tabs.quests.scripts.OnClick(D.tabs.quests)
local qt = cardText()
check(qt:find("Into the Chasm", 1, true) and not qt:find("Alliance Only", 1, true), "the journal's quests, your faction's")
local iV, iM, iH = qt:find("In your log", 1, true), qt:find("Available", 1, true), qt:find("Done", 1, true)
local iChasm, iErrand, iOld = qt:find("Into the Chasm", 1, true), qt:find("Chasm Errand", 1, true), qt:find("Old Chasm Job", 1, true)
check(iV and iM and iH and iV < iChasm and iChasm < iM and iM < iErrand and iErrand < iH and iH < iOld,
  "grouped: in your log, you can take, done")
local function qrowOf(name)
  for _, r in ipairs(D.rows) do if r.shown and r.quest and r.quest.name == name then return r end end
end
local QL = ns.QuestList
local chasm = qrowOf("Into the Chasm")
chasm.scripts.OnClick(chasm, "LeftButton")
check(QL.over and QL.detail == 10 and ns.UI.panel.shown and ns.UI.panel.level > D.frame.level and D.frame.shown,
  "yours: its page over the dungeon's card")
check(QL.buttons.watch.shown and QL.buttons.drop.shown and QL.buttons.share.text.text == "Share", "with all it can do")
check(not D.card.shown, "the card under it put away (nothing shows through)")
QL.buttons.watch.scripts.OnClick(QL.buttons.watch)
check(M.watched[10] ~= nil, "tracked from inside the dungeon")
local backBtn
for _, fr in ipairs(M.frames) do if fr.kind == "Button" and fr.text and fr.text.text == "< Back" and fr.parent == QL.dpage then backBtn = fr end end
backBtn.scripts.OnClick(backBtn)
check(not QL.over and QL.detail == nil and D.frame.shown and D.card.shown and ns.UI.panel.level < D.frame.level, "Back: back to the dungeon's card")
local errand = qrowOf("Chasm Errand")
LibQuestieDB.Quest.Get = (function(old) return function(id, key)
  if id == 12 and key == "startedBy" then return { { 400 } } end
  return old(id, key)
end end)(LibQuestieDB.Quest.Get)
LibQuestieDB.Npc.Get = (function(old) return function(id, key)
  if id == 400 then return ({ name = "Grunt Ogg", spawns = { [14] = { { 40, 40 } } } })[key] end
  return old(id, key)
end end)(LibQuestieDB.Npc.Get)
errand.scripts.OnClick(errand, "LeftButton")
local itxt = {}
for _, r in ipairs(QL.drows) do if r.shown then itxt[#itxt + 1] = r.text.text end end
itxt = table.concat(itxt, "\n")
check(QL.info and QL.info.id == 12 and itxt:find("Not picked up yet", 1, true) and itxt:find("Pick up: Grunt Ogg, Orgrimmar", 1, true)
  and itxt:find("Errand Boots", 1, true), "one you haven't got: where it's taken, its rewards")
check(not QL.buttons.watch.shown and not QL.buttons.drop.shown and QL.buttons.nav.enabled and QL.buttons.share.text.text == "On the map",
  "and the way to its giver")
M.waypoint = nil
QL.buttons.nav.scripts.OnClick(QL.buttons.nav)
check(M.waypoint and M.waypoint.uiMapID == 1411 and near(M.waypoint.position.x, 0.4, 1e-6), "Navigate: the arrow to Grunt Ogg")
QL.buttons.share.scripts.OnClick(QL.buttons.share)
check(not D.frame.shown and not QL.over and QL.info == nil, "Na mape: the dungeon's map put away")
M.waypoint, M.tracked = nil, false
table.remove(M.log)
M.doneQuests = nil
D.djButton.scripts.OnClick(D.djButton)
check(M.djOpened == "Ragefire Chasm", "the book: the journal at the dungeon")
GussoMapDB.dungeonTab = "bosses"
f:Hide()
M.instance, M.instanceKind, M.instanceID = false, nil, nil
M.fire("PLAYER_ENTERING_WORLD")
M.now = M.now + 120
M.instance, M.instanceKind, M.instanceID = true, "party", 389
M.fire("PLAYER_ENTERING_WORLD")
check(GussoMapDB.run.killed["oggleflint"], "back in a moment later (a death, a run back): the kills kept")
M.instance, M.instanceKind, M.instanceID = false, nil, nil
M.fire("PLAYER_ENTERING_WORLD")
M.now = M.now + 3600
M.instance, M.instanceKind, M.instanceID = true, "party", 389
M.fire("PLAYER_ENTERING_WORLD")
check(not GussoMapDB.run.killed["oggleflint"], "in again an hour later: a new run")
GussoMapAPI.Set("dungeonInside", false)
GussoMap_Toggle()
M.tick(0.02, 3)
check(not D.frame:IsShown(), "the setting off: the world map in a dungeon too")
f:Hide()
GussoMapAPI.Set("dungeonInside", true)
M.instance, M.instanceKind, M.instanceID = false, nil, nil
M.fire("PLAYER_ENTERING_WORLD")

-- a dungeon the game has no map of (Forever's own): the journal's pictures of its floors, its bosses
-- where it has them, the way in, the ways between the floors; ours where the game has one. (Its map of
-- the game's minimap tiles left out here: below)
local bmTiles = ns.DungeonTiles[2974]
ns.DungeonTiles[2974] = nil
local DJNS = ForeverDungeonJournal_NS
DJNS.DB["Blackmaw Hold"] = { bosses = { { name = "Grove Warden", loot = {} }, { name = "Grotto Horror" } }, quests = {} }
DJNS.L = function(key, ...)
  local s = ({ MAP_SWIM_HERE = "Swim underwater here for level %d", MAP_FLOOR = "Level %d" })[key]
  return s and s:format(...) or key
end
local BM = "Interface\\AddOns\\ForeverDungeonJournal\\Media\\BlackmawHold"
DJNS.DUNGEON_MAPS = {
  ["Blackmaw Hold"] = {
    floors = { { texture = BM .. "GroveMap", texBottom = 683 / 1024, label = "Blackmaw Grove" },
      { texture = BM .. "FesteringGrottoMap", texBottom = 683 / 1024, label = "Festering Grotto" } },
    entrance = { floor = 1, x = 0.183, y = 0.740, angle = 90 },
    transitions = { { floor = 1, to = 2, x = 0.5, y = 0.5 }, { floor = 2, to = 1, x = 0.3, y = 0.2, tipKey = "MAP_SWIM_HERE" },
      { floor = 1, to = 7, x = 0.9, y = 0.9 } },
    turnins = { { npc = "Grove Keeper", x = 0.2, y = 0.3 } },
    bosses = { { name = "Grotto Horror", floor = 2, x = 0.25, y = 0.75 }, { name = "Quest Beast", x = 0.6, y = 0.6, npcID = 1, quest = 5 } } },
  ["Ragefire Chasm"] = { floors = { { uiMapID = 213, tiles = "Interface\\WorldMap\\Ragefire\\Ragefire1_" } },
    entrance = { floor = 1, x = 0.61051, y = 0.07557, angle = 200 },
    bosses = { { name = "Oggleflint", x = 0.885213, y = 0.585738 }, { name = "Taragaman the Hungerer", x = 0.435482, y = 0.515846 } } },
}
-- (the game's file for a path: Ragefire's first tile, ours)
function GetFileIDFromPath(path)
  if path == "Interface\\WorldMap\\Ragefire\\Ragefire1_1" then return ns.MapDungeonMaps[389][1].tiles[1] end
end
M.subzone = "Festering Grotto"
function GetSubZoneText() return M.subzone end
M.instance, M.instanceKind, M.instanceID = true, "party", 2974
M.fire("PLAYER_ENTERING_WORLD")
GussoMap_Toggle()
M.tick(0.02, 5)
check(D.frame:IsShown() and D.inst[1] == 2974 and D.floors and D.floors.dj and #D.floors == 2, "Blackmaw Hold: the journal's map of it")
check(D.floorIdx == 2 and D.hereIdx == 2 and D.floorText.text:find("Festering Grotto", 1, true) and D.floorText.text:find("you're here", 1, true),
  "on the floor you're on, by its name (" .. tostring(D.floorText.text) .. ")")
check(D.pic.shown and D.pic.file == BM .. "FesteringGrottoMap" and near(D.pic.tc[2], 1) and near(D.pic.tc[4], 683 / 1024),
  "its picture: the art's part of the texture")
local tilesOn = 0
for _, t in ipairs(D.tiles) do if t.shown then tilesOn = tilesOn + 1 end end
check(tilesOn == 0 and not D.none.shown and D.credit.shown and D.credit.text:find("DungeonJournal", 1, true), "no tiles; the credit")
local horror
for _, p in ipairs(D.pins) do if p.shown and p.boss and p.boss.name == "Grotto Horror" then horror = p end end
local hp = horror and horror.points[#horror.points]
check(hp and near(hp[4], 0.25 * D.art.w) and near(hp[5], -0.75 * D.art.h), "its boss where the journal has it")
local function spotsOn()
  local out = {}
  for _, b in ipairs(D.spots) do if b.shown then out[#out + 1] = b end end
  return out
end
local up = spotsOn()
check(#up == 1 and not up[1].label.shown and up[1].spot.to == 1, "floor 2: the way back up, no label")
up[1].scripts.OnEnter(up[1])
check(GameTooltip.lines[1] == "Swim underwater here for level 1" and GameTooltip.lines[2] == "To: Blackmaw Grove",
  "its tooltip: the journal's words, where it goes")
up[1].scripts.OnLeave(up[1])
up[1].scripts.OnClick(up[1], "LeftButton")
check(D.floorIdx == 1 and D.pic.file == BM .. "GroveMap" and D.floorText.text:find("Blackmaw Grove", 1, true)
  and not D.floorText.text:find("you're here", 1, true), "a click: up on floor 1")
local kinds, door, down = {}, nil, nil
for _, b in ipairs(spotsOn()) do
  kinds[b.spot.kind] = (kinds[b.spot.kind] or 0) + 1
  if b.spot.kind == "in" then door = b end
  if b.spot.kind == "to" then down = b end
end
check(kinds["in"] == 1 and kinds.to == 1 and kinds.npc == 1 and kinds.mob == 1, "floor 1: the way in, the way down, the quest giver, the quest's target (not a floor it hasn't)")
check(door and door.label.shown and door.label.text == "Entrance" and door.label.points[1][1] == "BOTTOM", "the way in: Entrance, above it (its arrow points up)")
check(down and down.label.text == "> Festering Grotto", "the way down: where to")
local beast
for _, p in ipairs(D.pins) do if p.shown and p.boss and p.boss.name == "Quest Beast" then beast = p end end
check(not beast and not horror.shown, "a quest's target isn't a boss; floor 2's boss not on floor 1")
down.scripts.OnClick(down, "LeftButton")
check(D.floorIdx == 2, "and down again")
-- the floor you've come to, as you go
M.subzone = "Blackmaw Grove"
M.fire("ZONE_CHANGED_INDOORS")
check(D.floorIdx == 1 and D.hereIdx == 1 and D.floorText.text:find("you're here", 1, true), "up a floor: the map with you")
-- ours where the game has a map, even where the journal has one too
f:Hide()
M.instance, M.instanceKind, M.instanceID = false, nil, nil
M.fire("PLAYER_ENTERING_WORLD")
GussoMap_Toggle()
M.tick(0.02, 5)
dsets.click(dsets, rfc)
tiles = 0
for _, t in ipairs(D.tiles) do if t.file and t.shown then tiles = tiles + 1 end end
check(D.frame:IsShown() and D.floors and not D.floors.dj and tiles == 12 and not D.pic.shown and not D.credit.shown,
  "Ragefire: the game's own map still")
local rpins, rdoor = {}, nil
for _, p in ipairs(D.pins) do if p.shown and p.boss then rpins[p.boss.name] = p.points[#p.points] end end
for _, b in ipairs(spotsOn()) do if b.spot.kind == "in" then rdoor = b.points[#b.points] end end
local og = rpins["Oggleflint"]
check(og and near(og[4], 0.885213 * D.art.w) and near(og[5], -0.585738 * D.art.h) and rpins["Taragaman the Hungerer"]
  and not rpins["Bazzalan"] and rdoor and near(rdoor[4], 0.61051 * D.art.w) and near(rdoor[5], -0.07557 * D.art.h),
  "on it the journal's bosses (where ours has none) and way in: its floor the same picture")
D.close()
-- no journal: no map of it, and where to get one
local bmInst
for _, e in ipairs(ns.MapPlaces.instances) do
  for _, inst in ipairs(e[4]) do if inst[1] == 2974 then bmInst = inst end end
end
ForeverDungeonJournal_NS = nil
D.open(bmInst)
check(D.frame:IsShown() and D.floors == nil and D.none.shown and D.none.text:find("DungeonJournal", 1, true) and not D.credit.shown,
  "without the journal: no map, and where to get one")
check(#spotsOn() == 0 and #M.errors == 0, "no marks left over, no errors")
D.close()
ns.DungeonTiles[2974] = bmTiles
M.subzone = nil
f:Hide()
M.best, M.pos = 1411, { 0.5, 0.4 }
ForeverDungeonJournal_NS = nil
M.now = M.now + 61
GussoMap_Toggle()
M.tick(0.02, 5)
check(not D.frame:IsShown(), "outside: the world")

---------------------------------------------------------------------------------------------------
-- where you are inside (Locate.lua): the game's navigation to flight masters, a moment each, read; you
-- found from their distances, the arrow where you are on the floor you're on, the map after you as you go
---------------------------------------------------------------------------------------------------
-- (while the map is open only, as before 2.20.0: followed all the time - the setting - further on)
check(GussoMapDB.dungeonFollow == true, "followed all the time inside: on at first")
GussoMapAPI.Set("dungeonFollow", false)
do
  local Loc = ns.Locate
  local frames = ns.DungeonFrames and ns.DungeonFrames[329]
  check(frames and frames[1] and frames[2] and #ns.DungeonFrames[33] == 7 and ns.TaxiSpots[11] and ns.TaxiSpots[11][4] == 0,
    "the dungeons' frames and the flight masters' spots load")
  local u, v = D.toPicture(frames[1], frames[1][3], frames[1][4])
  local u2, v2 = D.toPicture(frames[1], frames[1][1], frames[1][2])
  check(near(u, 0) and near(v, 0) and near(u2, 1) and near(v2, 1), "a floor's picture: north up, west left")
  M.taxi = ns.TaxiSpots
  M.facing = nil                                  -- (the game says nothing of it inside)
  M.stQuest, M.tracked = 10, false                -- (a quest of yours the game guides you to)
  M.subzone = nil
  M.instance, M.instanceKind, M.instanceID = true, "party", 329
  M.best, M.pos = nil, nil
  M.inside = { 3500, -3300, 130 }                 -- (Crusader's Square: the first floor's)
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD")
  M.now = M.now + 61
  local switches = M.navSwitches
  GussoMap_Toggle()
  M.tick(0.02, 3)
  check(D.frame:IsShown() and D.inst[1] == 329 and Loc.running and Loc.state == "finding", "the map opened in Stratholme: finding you")
  check(D.where.shown and D.where.text.text:find("Finding where you are", 1, true), "it says so")
  check(M.stQuest == nil and M.nav.kind == 2 and M.navAlpha[1] == 0 and M.navAlpha[2] == 0,
    "the game guides to a flight master now, its arrow on the screen hidden, your quest put aside")
  local t0 = M.now
  for _ = 1, 100 do
    M.tick(0.02)
    if Loc.state == "found" then break end
  end
  local took = M.now - t0
  check(Loc.state == "found" and took < 1, ("found, in %.2f s"):format(took))
  M.tick(0.02, 50)
  local x, y = Loc.get(M.now)
  check(x and math.abs(x - 3500) < 1.5 and math.abs(y + 3300) < 1.5, ("where you are, to a yard or so (%.1f, %.1f)"):format(x or 0, y or 0))
  local pu, pv = D.toPicture(frames[1], 3500, -3300)
  local pt = D.you.points[1]
  check(D.floorIdx == 1 and D.you.shown and pt and near(pt[4], pu * D.art.w, 2) and near(pt[5], -pv * D.art.h, 2),
    "your mark on the floor's picture, where you are")
  check(D.you.dot.shown and not D.you.arrow.shown, "standing: a dot (which way you face isn't known)")
  check(D.hereIdx == 1 and D.floorText.text:find("you're here", 1, true) and not D.where.shown, "the floor you're on")
  check(M.navSwitches - switches > 5, "the flight masters in turn (" .. (M.navSwitches - switches) .. " turns)")
  -- running north: followed, the arrow pointing north
  M.speed = 7
  for _ = 1, 100 do
    M.inside[1] = M.inside[1] + 7 * 0.02
    M.tick(0.02)
  end
  x, y = Loc.get(M.now)
  check(x and math.abs(x - M.inside[1]) < 3 and math.abs(y - M.inside[2]) < 3,
    ("running: followed (%.1f yards off)"):format(x and math.sqrt((x - M.inside[1]) ^ 2 + (y - M.inside[2]) ^ 2) or -1))
  local rot = D.you.arrow.rotation
  check(D.you.arrow.shown and rot and math.abs(((rot + math.pi) % (2 * math.pi)) - math.pi) < 0.3, "the arrow points the way you run (north)")
  M.speed = 0
  M.tick(0.02, 20)
  -- the other side of the city (the second floor's), suddenly: found again there, the map on that floor
  M.inside = { 3700, -3800, 135 }
  for _ = 1, 250 do
    M.tick(0.02)
    if D.floorIdx == 2 and Loc.state == "found" then break end
  end
  local again = M.now
  M.tick(0.02, 50)
  x, y = Loc.get(M.now)
  check(Loc.state == "found" and D.floorIdx == 2 and D.hereIdx == 2 and x and math.abs(x - 3700) < 3 and math.abs(y + 3800) < 3,
    "moved on: found again, the map on the floor you're on")
  -- a floor turned to by hand stays (you elsewhere: said, a click back)
  D.prev.scripts.OnClick(D.prev)
  M.tick(0.02, 20)
  check(D.floorIdx == 1 and not D.you.shown and D.where.shown and D.where.text.text:find("You: The Gauntlet", 1, true),
    "a floor turned to stays; where you are said")
  D.where.scripts.OnClick(D.where)
  M.tick(0.02, 5)
  check(D.floorIdx == 2 and D.you.shown, "a click: back to you")
  -- a flight master with no way to it: another in its place, remembered
  local cur = M.nav.id
  M.noRoute[cur] = true
  for _ = 1, 150 do M.tick(0.02) end
  check(GussoMapDB.taxiBad and GussoMapDB.taxiBad[cur] and GussoMapDB.taxiBad[cur] >= 1 and Loc.state == "found",
    "a flight master the game says 0 for: dropped, remembered; you still found")
  M.noRoute[cur] = nil
  -- closed: your quest guided to again, the arrow on the screen back; the place kept
  f:Hide()
  check(not Loc.running and M.stQuest == 10 and M.nav.kind == nil and M.navAlpha[1] == 0.6 and M.navAlpha[2] == 1,
    "the map closed: your quest guided to again, the game's arrow back")
  M.now = M.now + 10
  GussoMap_Toggle()
  local t1 = M.now
  for _ = 1, 50 do
    M.tick(0.02)
    if Loc.state == "found" then break end
  end
  check(Loc.running and Loc.state == "found" and M.now - t1 < 0.5 + 2 * M.navLag,
    ("open again a moment later: found from where you were, in %.2f s"):format(M.now - t1))
  M.tick(0.02, 60)
  x, y = Loc.get(M.now)
  check(x and math.abs(x - 3700) < 3 and D.you.shown, "and where you are")
  -- you have the game guide you to something else meanwhile: finding you stops, that's left be
  C_SuperTrack.SetSuperTrackedQuestID(55)
  M.nav = {}
  M.tick(0.02, 30)
  check(Loc.state == "paused" and D.where.text.text:find("guides you elsewhere", 1, true) and M.navAlpha[2] == 1,
    "the game guided elsewhere by you: finding you stops, its arrow shown")
  local turns = M.navSwitches
  M.tick(0.02, 30)
  check(M.navSwitches == turns, "and it isn't turned back")
  f:Hide()
  check(M.stQuest == 55 and not Loc.running, "closed: yours left as it is")
  -- the setting off: none of it
  GussoMapAPI.Set("dungeonLocate", false)
  M.now = M.now + 200
  GussoMap_Toggle()
  M.tick(0.02, 20)
  check(D.frame:IsShown() and not Loc.running and not D.you.shown and M.stQuest == 55, "the setting off: the game's navigation left alone")
  GussoMapAPI.Set("dungeonLocate", true)
  M.tick(0.02, 3)
  check(Loc.running, "on again: finding you")
  f:Hide()
  check(#M.errors == 0, "no errors")
  M.inside, M.speed, M.stQuest = nil, 0, nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD")
end

-- the game giving no distance at all in a dungeon (Forever 1.60.1, build 71309 on), nor its marker on the
-- screen: given up on, said so, the game's guide given back, the flight masters' marks let go of, not tried
-- again
do
  local Loc = ns.Locate
  local getFrame = C_Navigation.GetFrame
  C_Navigation.GetFrame = nil
  M.taxi = ns.TaxiSpots
  M.navBlocked = true
  GussoMapDB.taxiBad = { [11] = 1, [12] = 2 }     -- (marks left by it before)
  M.stQuest, M.tracked = 10, false
  M.instance, M.instanceKind, M.instanceID = true, "party", 329
  M.best, M.pos = nil, nil
  M.inside = { 3500, -3300, 130 }
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD")
  M.now = M.now + 61
  GussoMap_Toggle()
  M.tick(0.02, 3)
  check(Loc.running and Loc.state == "finding", "no distances: it tries first")
  for _ = 1, 600 do
    M.tick(0.02)
    if Loc.state == "blocked" then break end
  end
  check(Loc.state == "blocked" and not Loc.running and Loc.blocked, "nothing from three in turn: given up on")
  M.tick(0.02, 3)
  check(D.where.shown and D.where.text.text:find("no longer tells addons where you are", 1, true) and not D.you.shown,
    "it says why")
  check(M.stQuest == 10 and M.nav.kind == nil, "your quest guided to again")
  check(GussoMapDB.taxiBad == nil, "the flight masters' marks let go of")
  f:Hide()
  local turns = M.navSwitches
  M.now = M.now + 30
  GussoMap_Toggle()
  M.tick(0.02, 30)
  check(not Loc.running and M.navSwitches == turns and M.stQuest == 10 and D.where.text.text:find("no longer tells", 1, true),
    "opened again: not tried again, the game's guide left alone")
  f:Hide()
  check(#M.errors == 0, "no errors")
  Loc.blocked, Loc.state = nil, "off"
  C_Navigation.GetFrame = getFrame
  M.navBlocked, M.inside, M.stQuest = nil, nil, nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD")
end

-- by sight (Sight.lua): no distance from the game inside, but its marker on the screen - flight masters
-- guided to in turn, where each one's marker stands read. The camera turned now and then (still between):
-- found, shown on the map; followed as you run, the camera behind you; the game's guide given back as the
-- map closes; what it read kept in a log. Outdoors (/gmap navtest), where you're known, the camera's angle
-- of view learnt
do
  local Loc, Sight = ns.Locate, ns.Sight
  M.taxi = ns.TaxiSpots
  M.navBlocked, M.navLag = true, 0.015   -- (the marker turned the next frame, as in the game)
  M.stQuest, M.tracked = 10, false
  M.instance, M.instanceKind, M.instanceID = true, "party", 329
  M.best, M.pos, M.facing, M.speed = nil, nil, nil, 0
  M.inside = { 3500, -3300, 130 }
  M.cam = { yaw = 2.6, pitch = -0.22, zoom = 12 }
  GussoMapDB.navLog, GussoMapDB.navK, GussoMapDB.navClamp, GussoMapDB.taxiBad = nil, nil, nil, nil
  SlashCmdList.GUSSOMAP("navlog")
  check(GussoMapDB.navLogOn, "/gmap navlog: its log kept")
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD")
  M.now = M.now + 61
  GussoMap_Toggle()
  -- (the camera turned 1.4 s by the right mouse button, then still 1.6 s, and again)
  local t0 = M.now
  local function steps(dt)
    local t = (M.now - t0) % 3
    M.mouselook = t < 1.4
    M.buttons = { RightButton = M.mouselook }
    if M.mouselook then M.cam.yaw = M.cam.yaw + 0.8 * dt end
  end
  local foundAt
  for _ = 1, 1500 do
    steps(0.02)
    M.tick(0.02)
    if Loc.state == "found" then foundAt = M.now break end
  end
  check(Loc.mode == "sight" and Loc.blocked and Loc.running, "no distance from the game: by sight")
  check(foundAt and foundAt - t0 < 20, ("found by sight, in %.1f s"):format(foundAt and foundAt - t0 or -1))
  M.mouselook, M.buttons = false, nil
  M.tick(0.02, 100)
  local x, y = Loc.get(M.now)
  check(x and math.abs(x - 3500) < 4 and math.abs(y + 3300) < 4, ("where you are, to a few yards (%.1f, %.1f)"):format(x or 0, y or 0))
  check(D.you.shown and D.floorIdx == 1 and not D.where.shown, "your mark on the map, on the floor you're on")
  check(M.stQuest == nil and M.nav.kind == 2 and M.navAlpha[1] == 0, "the game guides to flight masters meanwhile, its arrow hidden")
  local said = {}
  local add = DEFAULT_CHAT_FRAME.AddMessage
  DEFAULT_CHAT_FRAME.AddMessage = function(_, m) said[#said + 1] = m end
  SlashCmdList.GUSSOMAP("where")
  DEFAULT_CHAT_FRAME.AddMessage = add
  check(table.concat(said, "\n"):find("finding you by sight: found", 1, true), "/gmap where: by sight")
  local lg = GussoMapDB.navLog
  local kinds = {}
  for i = 1, lg.i do kinds[lg[i]:sub(1, 1)] = true end
  check(lg[1]:find("^S,") and kinds.T and kinds.R and kinds.A and kinds.E, "what it read and found, in its log")
  -- running north-east, the camera behind you (turned by the keys first)
  TurnRightStart()
  for _ = 1, 40 do
    M.cam.yaw = M.cam.yaw - 1.5 * 0.02
    M.tick(0.02)
  end
  TurnRightStop()
  local heading = M.cam.yaw
  MoveForwardStart()
  M.speed = 7
  for _ = 1, 250 do
    M.inside[1], M.inside[2] = M.inside[1] + 7 * 0.02 * math.cos(heading), M.inside[2] + 7 * 0.02 * math.sin(heading)
    M.tick(0.02)
  end
  x, y = Loc.get(M.now)
  local off = x and math.sqrt((x - M.inside[1]) ^ 2 + (y - M.inside[2]) ^ 2) or -1
  check(Loc.state == "found" and off >= 0 and off < 6, ("running: followed (%.1f yards off)"):format(off))
  local rot = D.you.arrow.rotation
  check(D.you.arrow.shown and rot and math.abs((rot - heading + math.pi) % (2 * math.pi) - math.pi) < 0.3, "the arrow the way you run")
  MoveForwardStop()
  M.speed = 0
  M.tick(0.02, 20)
  -- closed: the game's guide given back
  f:Hide()
  M.tick(0.02, 3)
  check(not Loc.running and Loc.mode == nil and M.stQuest == 10 and M.nav.kind == nil and M.navAlpha[1] == 0.6,
    "closed: your quest guided to again, the game's arrow back")
  local lags = GussoMapDB.navLags
  check(type(lags) == "table" and #lags >= 3 and math.max(unpack(lags)) < 0.03,
    "how long the marker takes to turn: learnt (a frame), remembered")
  local z = GussoMapDB.navZ and GussoMapDB.navZ["329"]
  check(z and math.abs(z - 130) < 3, ("the dungeon's height you were found at, remembered (%.1f)"):format(z or -1))
  -- where you were found: kept for as long as you're in here, with how far you've gone since
  local last = GussoMapDB.navLast
  check(type(last) == "table" and last.key == 329 and math.abs(last.x - M.inside[1]) < 4 and math.abs(last.y - M.inside[2]) < 4
    and last.moved == 0, "where you were found: kept, for the next opening")
  -- opened again a moment later: where you were found shown at once, faded, with how far you may be from it;
  -- you're found from there
  M.subzone = "Festival Lane"
  M.tick(0.1, 50)
  GussoMap_Toggle()
  M.tick(0.02)
  check(D.you.shown and D.you.faded and D.you.alpha == 0.45 and D.floorIdx == 1 and D.where.shown
    and D.where.text.text:find("the faded mark: where you were found 5 s ago)", 1, true),
    "opened again: where you were found shown at once, faded, till you're found\n" .. tostring(D.where.text.text))
  foundAt = nil
  t0 = M.now
  for _ = 1, 1000 do
    steps(0.02)
    M.tick(0.02)
    if Loc.state == "found" then foundAt = M.now break end
  end
  check(Loc.mode == "sight" and foundAt and foundAt - t0 < 12, ("opened again: by sight at once, found again in %.1f s"):format(
    foundAt and foundAt - t0 or -1))
  M.tick(0.02)
  check(D.you.shown and not D.you.faded and D.you.alpha == 1 and not D.where.shown, "found: your mark as ever")
  said = {}
  DEFAULT_CHAT_FRAME.AddMessage = function(_, m) said[#said + 1] = m end
  SlashCmdList.GUSSOMAP("where")
  DEFAULT_CHAT_FRAME.AddMessage = add
  check(table.concat(said, "\n"):find("found last in here", 1, true), "/gmap where: where you were found last, how far you've gone since")
  M.mouselook, M.buttons = false, nil
  f:Hide()
  M.tick(0.02, 3)
  -- closed, you run 2 s: how far you've gone added up - the next opening's ring that wide, said so
  M.speed = 7
  M.tick(0.1, 20)
  M.speed = 0
  M.inside[1] = M.inside[1] + 14
  local gone = GussoMapDB.navLast and GussoMapDB.navLast.moved
  check(type(gone) == "number" and math.abs(gone - 14) < 1.5, ("closed: how far you've gone, added up (%.1f yards)"):format(gone or -1))
  GussoMap_Toggle()
  M.tick(0.02)
  check(D.you.faded and D.you.halo.shown and D.where.text.text:find("14 yards gone since)", 1, true),
    "... the next opening: its ring as wide, said so\n" .. tostring(D.where.text.text))
  f:Hide()
  M.tick(0.02, 3)
  -- in another place now (its name another, as through a portal, by a boss's pull): not shown - you may be anywhere
  M.subzone = "King's Square"
  GussoMap_Toggle()
  M.tick(0.02)
  check(not D.you.shown and not tostring(D.where.text.text):find("faded", 1, true), "in another place now: where you were not shown")
  f:Hide()
  M.tick(0.02, 3)
  M.subzone = nil
  -- a /reload: kept; a loading screen (out of the dungeon, or into another): forgotten
  M.fire("PLAYER_ENTERING_WORLD", false, true)
  check(type(GussoMapDB.navLast) == "table", "a /reload: where you were found kept")
  M.fire("PLAYER_ENTERING_WORLD")
  check(GussoMapDB.navLast == nil, "a loading screen: forgotten")
  -- no log kept, when it's not wanted (as at first)
  SlashCmdList.GUSSOMAP("navlog")
  check(not GussoMapDB.navLogOn and GussoMapDB.navLog == nil, "/gmap navlog again: no log kept")
  GussoMap_Toggle()
  M.tick(0.02, 30)
  f:Hide()
  M.tick(0.02, 3)
  check(GussoMapDB.navLog == nil, "none written, by sight")
  Loc.blocked, Loc.state = nil, "off"
  M.navBlocked, M.inside, M.stQuest = nil, nil, nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  -- outdoors: /gmap navtest learns the camera's angle of view (here 2% narrower than the setting says)
  local crossroads = ns.TaxiSpots[25]
  M.inside = { crossroads[1] + 60, crossroads[2] - 40, crossroads[3] + 1 }
  M.routeCont, M.camK, M.cam = 1, 1.02, { yaw = 0.4, pitch = -0.2, zoom = 12 }
  local up = UnitPosition
  UnitPosition = function() return M.inside[1], M.inside[2], 0, 1 end
  said = {}
  DEFAULT_CHAT_FRAME.AddMessage = function(_, m) said[#said + 1] = m end
  SlashCmdList.GUSSOMAP("navtest")
  t0 = M.now
  for _ = 1, 4700 do
    steps(0.02)
    M.tick(0.02)
    if not Loc.running then break end
  end
  DEFAULT_CHAT_FRAME.AddMessage = add
  local k = GussoMapDB.navK and GussoMapDB.navK[90]
  check(k and math.abs(k - 1.02) < 0.003, ("navtest: the angle of view learnt (x%.4f)"):format(k or -1))
  local text = table.concat(said, "\n")
  check(text:find("navtest: running", 1, true) and text:find("yards off", 1, true) and text:find("navtest stopped", 1, true),
    "navtest: says what to do, how it goes, that it's over")
  check(not Loc.running and Loc.mode == nil and M.nav.kind == nil, "navtest over: the game's guide let go of")
  UnitPosition = up
  M.mouselook, M.buttons, M.routeCont, M.camK, M.inside = false, nil, nil, 1, nil
  check(#M.errors == 0, "no errors")
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD")
end

-- a raid of Forever's own (The Barrow Deeps): inside, its map drawn for Gusso Map; its bosses and their loot from
-- the journal's raid page, what its trash drops apart (no number, not one to kill)
do
  ForeverDungeonJournal_NS = { DB = { ["Barrow Deeps"] = { raidPage = true, quests = {}, bosses = {
    { name = "Chillhowl", loot = { { 279001, "Frostbitten Band", "Finger", 4 } } }, { name = "Amethrax", loot = {} },
    { name = "Trash Drops", trash = true, loot = { { 279511, "Rootsilk Cuffs", "Wrist, Cloth", 4 } } } } } } }
  M.instance, M.instanceKind, M.instanceID = true, "raid", 3052
  M.best, M.pos = nil, nil
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD")
  M.now = M.now + 61
  GussoMap_Toggle()
  local lines = {}
  for _, r in ipairs(D.rows) do if r.shown then lines[#lines + 1] = r.text.text end end
  local joined = table.concat(lines, "\n")
  check(D.frame:IsShown() and D.inst[1] == 3052 and D.floors and D.floors.own == ns.RaidMaps[3052] and #D.floors == 2
    and D.pic.shown and D.pic.file == ns.MEDIA .. "Raids\\BarrowDeeps" and near(D.pic.tc[4], 1365 / 2048) and not D.credit.shown,
    "The Barrow Deeps: inside, its own map drawn for us")
  -- (its places' names on it, its title)
  local named = {}
  for _, t in ipairs(D.names) do if t.shown then named[t.text] = t end end
  check(named["Shimmering Cavern"] and named["Lair of the Seer"] and named["The Barrow Deeps"] and not named["Vault of Chains"]
    and named["The Barrow Deeps"].font2[2] > named["Shimmering Cavern"].font2[2], "its places' names on it, its title")
  check(joined:find("1.  Chillhowl", 1, true) and joined:find("2.  Amethrax", 1, true) and joined:find("Trash drops", 1, true)
    and not joined:find("3.", 1, true), "its bosses from the journal's raid page, numbered; its trash's drops apart")
  local trash
  for _, r in ipairs(D.rows) do if r.shown and r.boss and r.boss.trash then trash = r end end
  trash.scripts.OnClick(trash, "LeftButton")
  lines = {}
  for _, r in ipairs(D.rows) do if r.shown then lines[#lines + 1] = r.text.text end end
  check(table.concat(lines, "\n"):find("Rootsilk Cuffs", 1, true), "a click: what the trash drops")
  -- a boss marked where you stand (Alt-click, found), its skull there; Gusso Map's own places too
  local Loc = ns.Locate
  local get, doubt = Loc.get, Loc.doubt
  local fr = D.frames[1]
  local function rowOf(name)
    for _, r in ipairs(D.rows) do if r.shown and r.boss and r.boss.name == name then return r end end
  end
  local function pinOf(name)
    for _, p in ipairs(D.pins) do if p.shown and p.boss and p.boss.name == name then return p.points[#p.points] end end
  end
  -- the five open from the start where a guide's map has them (Gusso Map's own places), the four behind the prison
  -- door on the floor below; its three ways in, named, and the way down
  local real = D.BOSS_PLACES[3052]
  local pa0, pc0 = pinOf("Amethrax"), pinOf("Chillhowl")
  local ua0, va0 = D.toPicture(fr, real["Amethrax"][1], real["Amethrax"][2])
  local uc0, vc0 = D.toPicture(fr, real["Chillhowl"][1], real["Chillhowl"][2])
  local five = 0
  for _, name in ipairs({ "Chillhowl", "Amethrax", "Elder Tangleclaw", "Khalith the Dreadspinner", "Well of Sorrow" }) do
    local p = real[name]
    local at = p and D.onFloors(p[1], p[2])
    if at and at[1] == 1 and at[2] > 0.05 and at[2] < 0.95 and at[3] > 0.05 and at[3] < 0.95 then five = five + 1 end
  end
  for _, name in ipairs({ "Del'lynar Songwood", "Ravus and Darlissa", "Sonya Darkhallow", "Umbrinoth" }) do
    local p = real[name]
    local at = p and D.onFloors(p[1], p[2], p[3], p.floor)
    if at and at[1] == 2 and at[2] > 0.05 and at[2] < 0.95 and at[3] > 0.05 and at[3] < 0.95 then five = five + 1 end
  end
  check(five == 9
    and pa0 and near(pa0[4], ua0 * D.art.w, 1) and near(pa0[5], -va0 * D.art.h, 1) and pc0 and near(pc0[4], uc0 * D.art.w, 1)
    and near(pc0[5], -vc0 * D.art.h, 1), "its five open bosses on its map, where a guide's map has them; the prison's four on the floor below")
  local ways, drawn = {}, {}
  for _, s in ipairs(D.spotList) do if s.kind == "in" and s.floor == 1 then ways[#ways + 1] = s.label end end
  for _, b in ipairs(D.spots) do if b.shown and b.label.text ~= "" then drawn[#drawn + 1] = b.label.text end end
  check(table.concat(ways, ",") == "Winterspring,Mount Hyjal,Blackmaw Hold" and #drawn == 4 and drawn[4] == "> Vor'danaar Prison",
    "its three ways in on its map, named; the way down to the prison")
  for _, b in ipairs(D.spots) do if b.shown and b.label.text == "> Vor'danaar Prison" then b.scripts.OnClick(b, "LeftButton") break end end
  named = {}
  for _, t in ipairs(D.names) do if t.shown then named[t.text] = true end end
  check(D.floorIdx == 2 and D.pic.file == ns.MEDIA .. "Raids\\BarrowPrison" and named["Vault of Chains"] and not named["Shimmering Cavern"],
    "a click on it: the prison's floor, its own names")
  D.turn(-1)
  -- (which floor a place is on: by where it is, and how high)
  local at = D.floors.own.at
  check(at(838, 265, 597) == 1 and at(776, -44, 640) == 1 and at(776, -44, 552) == 2 and at(1036, -447, 541) == 2 and at(1230, 285, 528) == 1
    and at(778, 60, 550) == 2 and at(778, 60, 606, 2) == 2 and at(778, 60, 602, 1) == 1 and at(408, -28, 640) == 1 and at(776, -44) == 1,
    "the floor a place is on, in the Barrow Deeps")
  Loc.get, Loc.doubt = function() return 700.04, 212.3, 620 end, function() return 30 end
  M.alt = true
  rowOf("Chillhowl").scripts.OnClick(rowOf("Chillhowl"), "LeftButton")
  local unsure = not (GussoMapDB.bossMarks and GussoMapDB.bossMarks["3052"])
  Loc.doubt = function() return 3 end
  rowOf("Chillhowl").scripts.OnClick(rowOf("Chillhowl"), "LeftButton")
  M.alt = false
  local mk = GussoMapDB.bossMarks and GussoMapDB.bossMarks["3052"] and GussoMapDB.bossMarks["3052"]["Chillhowl"]
  local u, v = D.toPicture(fr, 700, 212.3)
  local pc = pinOf("Chillhowl")
  check(unsure and mk and mk[1] == 700 and mk[2] == 212.3 and mk[3] == 620 and pc and near(pc[4], u * D.art.w, 1) and near(pc[5], -v * D.art.h, 1),
    "Alt-click a boss, where you are found: marked there, its skull on the map (not while unsure)")
  D.BOSS_PLACES[3052] = { ["Amethrax"] = { 500, 300, 640 }, ["Chillhowl"] = { 200, 120, 640 } }
  f:Hide()
  M.now = M.now + 1
  GussoMap_Toggle()
  local pa, pc2 = pinOf("Amethrax"), pinOf("Chillhowl")
  local ua, va = D.toPicture(D.frames[1], 500, 300)
  check(pa and near(pa[4], ua * D.art.w, 1) and near(pa[5], -va * D.art.h, 1) and pc2 and near(pc2[4], u * D.art.w, 1),
    "Gusso Map's own places of bosses on it too, yours first")
  M.alt, M.shift = true, true
  rowOf("Chillhowl").scripts.OnClick(rowOf("Chillhowl"), "LeftButton")
  M.alt, M.shift = false, false
  local uc = D.toPicture(D.frames[1], 200, 120)
  local pc3 = pinOf("Chillhowl")
  check(not GussoMapDB.bossMarks["3052"]["Chillhowl"] and pc3 and near(pc3[4], uc * D.art.w, 1), "Alt-Shift-click: your mark taken away")
  Loc.get, Loc.doubt = get, doubt
  D.BOSS_PLACES[3052], GussoMapDB.bossMarks = real, nil
  f:Hide()
  check(#M.errors == 0, "no errors")
  ForeverDungeonJournal_NS = nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  M.best, M.pos = 1411, { 0.5, 0.4 }
  M.fire("PLAYER_ENTERING_WORLD")
end

-- the old ones' bosses the journal has no place for, where the classic servers have them: a raid's (Zul'Gurub's
-- eight), on the floor named (Panzor: Shadowforge City, its place drawn on both), one at some places (at each),
-- a group of the journal's (under it, unnumbered, killed with all of its), the game's entry for a whole raid not
-- a boss; the old raids' ways in; Hyjal Summit's thirteen
do
  local function open(id, kind, name, bosses)
    ForeverDungeonJournal_NS = bosses and { DB = { [name] = { quests = {}, bosses = bosses } } } or nil
    M.instance, M.instanceKind, M.instanceID = true, kind, id
    M.best, M.pos = nil, nil
    f:Hide()
    M.fire("PLAYER_ENTERING_WORLD")
    M.now = M.now + 61
    GussoMap_Toggle()
  end
  local function shown()
    local lines = {}
    for _, r in ipairs(D.rows) do if r.shown then lines[#lines + 1] = r.text.text end end
    return table.concat(lines, "\n")
  end
  local function bossOf(name)
    for _, b in ipairs(D.bosses) do if b.name == name then return b end end
  end
  local function pinsOf(name)
    local n = 0
    for _, p in ipairs(D.pins) do if p.shown and p.boss and p.boss.name == name then n = n + 1 end end
    return n
  end
  local function waysIn()
    local n = 0
    for _, s in ipairs(D.spotList) do if s.kind == "in" and s.label == "Entrance" then n = n + 1 end end
    return n
  end
  open(309, "raid")
  local placed = 0
  for _, b in ipairs(D.bosses) do if b.at then placed = placed + 1 end end
  check(#D.bosses == 10 and placed == 10 and bossOf("Edge of Madness").at and waysIn() == 1,
    "Zul'Gurub: all ten on its map (the eight the journal hasn't where the servers have them); its way in")
  open(409, "raid")
  local mc = shown()
  check(mc:find("10.  Ragnaros", 1, true) and not mc:find("11.", 1, true) and not mc:find("The Molten Core", 1, true)
    and waysIn() == 1, "Molten Core: its ten, not the game's entry for the whole raid; its way in")
  local ways = 0
  for _, id in ipairs({ 249, 469, 509, 531 }) do
    open(id, "raid")
    ways = ways + waysIn()
  end
  check(ways == 4 and bossOf("Twin Emperors") and bossOf("Twin Emperors").at, "the other old raids' ways in; the Twin Emperors")
  open(230, "party", "Blackrock Depths", { { name = "Theldren" }, { name = "Panzor the Invincible" } })
  local pz, th = bossOf("Panzor the Invincible"), bossOf("Theldren")
  check(pz.at and pz.at[1] == 2 and D.floors[2].name == "Shadowforge City" and th.at and th.at[1] == 1,
    "a boss on the floor named, where the game's maps draw its place on two")
  open(209, "party", "Zul'Farrak", { { name = "Dustwraith" } })
  check(#bossOf("Dustwraith").ats == 4 and pinsOf("Dustwraith") == 4, "one at some places: its skull at each")
  open(109, "party", "Sunken Temple", { { name = "Atal'alarion" },
    { name = "Altar Bosses", children = { 5713, 5715 }, loot = { { 10781, "Hakkari Breastplate", "Chest, Mail", 3 } } },
    { name = "Gasher", childOf = "Altar Bosses", trackerHidden = true }, { name = "Hukku", childOf = "Altar Bosses", trackerHidden = true } })
  local st, group = shown(), bossOf("Altar Bosses")
  check(st:find("1.  Atal'alarion", 1, true) and st:find("2.  Altar Bosses", 1, true) and st:find("      Gasher", 1, true)
    and st:find("      Hukku", 1, true) and not st:find("3.", 1, true) and group.kids and #group.kids == 2
    and pinsOf("Altar Bosses") == 6 and pinsOf("Gasher") == 0, "a group: its own under it, unnumbered; its six places on the map")
  D.kill("Gasher")
  local one = D.isKilled(group)
  D.kill("Hukku")
  check(not one and D.isKilled(group), "the group killed with all of its")
  open(2981, "raid")
  local hy, on = 0, {}
  for name, p in pairs(D.BOSS_PLACES[2981]) do
    local at = D.onFloors(p[1], p[2], p[3], p.floor)
    if at and at[2] > 0.03 and at[2] < 0.97 and at[3] > 0.03 and at[3] < 0.97 then
      hy = hy + 1
      on[at[1]] = (on[at[1]] or 0) + 1
    end
  end
  check(hy == 13 and on[1] == 8 and on[2] == 2 and on[3] == 2 and on[4] == 1 and waysIn() == 1,
    "Hyjal Summit: its thirteen bosses' places on its four floors; its way in")
  -- the journal's bosses ours haven't (one new to it), on its floor of the same name: its own reckoning of that
  -- picture, turned round; the ones we have, where ours are
  ForeverDungeonJournal_NS = { DB = { ["Hyjal Summit"] = { quests = {}, bosses = { { name = "Bandalar" }, { name = "Newcomer" }, { name = "Lost One" } } } },
    DUNGEON_MAPS = { ["Hyjal Summit"] = { floors = { { texture = "a", label = "Hyjal Summit" }, { texture = "b", label = "The Undergrove" }, { texture = "c", label = "Somewhere" } },
      bosses = { { name = "Bandalar", floor = 1, x = 0.9, y = 0.9 }, { name = "Newcomer", floor = 2, x = 0.4, y = 0.5 }, { name = "Lost One", floor = 3, x = 0.5, y = 0.5 } } } },
    DungeonPosOnMap = function(key, x, y) if key == "Hyjal Summit|2" then return (5000 - y) / 1700, (-4500 - x) / 1130 end end }
  f:Hide()
  M.now = M.now + 1
  GussoMap_Toggle()
  local nb, bd = bossOf("Newcomer"), bossOf("Bandalar")
  local nu, nv = D.toPicture(D.frames[2], -4500 - 0.5 * 1130, 5000 - 0.4 * 1700)
  check(#D.floors == 4 and nb.at and nb.at[1] == 2 and near(nb.at[2], nu, 1e-3) and near(nb.at[3], nv, 1e-3) and bd.at[1] == 1 and bd.at[2] < 0.5
    and not bossOf("Lost One").at, "a boss only the journal has: on our floor of its floor's name, where it lies in the world")
  f:Hide()
  check(#M.errors == 0, "no errors")
  ForeverDungeonJournal_NS = nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  M.best, M.pos = 1411, { 0.5, 0.4 }
  M.fire("PLAYER_ENTERING_WORLD")
end

-- Blackrock Spire's two halves, one instance: the journal's word on which you're in (else the floor's);
-- Upper's bosses on its top floor (the seventh: the box of the other six), the first one Lower's floor's
do
  local wingSaid, sideSaid
  local function dj()
    return { DB = {
        ["Lower Blackrock Spire"] = { quests = {}, bosses = { { name = "Highlord Omokk" }, { name = "Overlord Wyrmthalak" } } },
        ["Upper Blackrock Spire"] = { quests = {}, bosses = { { name = "Pyroguard Emberseer" },
          { name = "Goraluk Anvilcrack", loot = { { 13498, "Handcrafted Mastersmith Leggings", "Legs, Plate", 3 } } },
          { name = "General Drakkisath" } } } },
      DUNGEON_MAPS = { ["Upper Blackrock Spire"] = { floors = { { texture = "Interface\\AddOns\\X\\UBRS.blp", texBottom = 0.667 } },
        entrance = { floor = 1, x = 0.5, y = 0.9 },
        bosses = { { name = "Pyroguard Emberseer", x = 0.1, y = 0.1 }, { name = "Goraluk Anvilcrack", x = 0.43, y = 0.44 },
          { name = "General Drakkisath", x = 0.46, y = 0.73 } } } },
      -- (its picture of Upper: a plain one of the world's box round the Spire)
      DungeonPosOnMap = function(key, x, y)
        if key ~= "Upper Blackrock Spire|1" then return end
        return (y + 900) / 1000, (x + 300) / 700
      end,
      InstanceWing = function(id) return id == 229 and wingSaid or nil end,
      RunLogSpireSide = function() return sideSaid end }
  end
  local function open(wing, side, sub)
    wingSaid, sideSaid = wing, side
    ForeverDungeonJournal_NS = dj()
    M.instance, M.instanceKind, M.instanceID = true, "party", 229
    M.best, M.pos, M.subzone = nil, nil, sub
    f:Hide()
    M.fire("PLAYER_ENTERING_WORLD")
    M.now = M.now + 61
    GussoMap_Toggle()
  end
  local function bossOf(name)
    for _, b in ipairs(D.bosses) do if b.name == name then return b end end
  end
  open("Upper Blackrock Spire")
  local gor, em, dr = bossOf("Goraluk Anvilcrack"), bossOf("Pyroguard Emberseer"), bossOf("General Drakkisath")
  check(D.inst and D.inst[2] == "Upper Blackrock Spire" and gor and not bossOf("Highlord Omokk"),
    "Upper Blackrock Spire: the journal says you're in it - its bosses, not Lower's")
  check(D.floorIdx == 7 and D.floors[7].name == "Upper Blackrock Spire" and D.frames[7] and D.frames[7][1] == D.frames[6][1],
    "its own floor first, named; drawn in the box of the other six")
  check(gor.at and gor.at[1] == 7 and dr.at and dr.at[1] == 7 and em.at and em.at[1] == 6,
    "its bosses on its top floor (the journal's places), Emberseer on Lower's floor the game's map has him")
  local gx = 304.398 - gor.at[3] * (304.398 + 286.828)
  check(math.abs(gx - (0.44 * 700 - 300)) < 1, "where the journal has them in the world")
  open("Upper Blackrock Spire", nil, "Hall of Blackhand")
  check(D.floorIdx == 7 and D.hereIdx == 7 and D.floorAt(100, -400) == 7,
    "in Upper where the place is named as a floor of Lower's: its own top all the same (found too)")
  open(nil, "Upper Blackrock Spire")
  check(D.inst[2] == "Upper Blackrock Spire", "its run log's side of the Spire, where it hasn't the wing")
  local gii = GetInstanceInfo
  GetInstanceInfo = function() return "Blackrock Spire", M.instanceKind or "none", 1, "Normal", 5, 0, false, M.instanceID end
  GetMinimapZoneText = function() return "Blackrock Spire" end
  open("Lower Blackrock Spire", nil, "")
  check(D.inst[2] == "Lower Blackrock Spire" and D.hereIdx == nil, "the minimap naming only the instance: no floor of it")
  GetInstanceInfo, GetMinimapZoneText = gii, nil
  open("Lower Blackrock Spire")
  check(D.inst[2] == "Lower Blackrock Spire" and bossOf("Highlord Omokk") and not bossOf("Goraluk Anvilcrack"),
    "Lower: the journal says so")
  open(nil, nil)
  check(D.inst[2] == "Lower Blackrock Spire", "nothing said, no floor known: as before (Lower)")
  f:Hide()
  check(#M.errors == 0, "no errors")
  ForeverDungeonJournal_NS = nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  M.best, M.pos = 1411, { 0.5, 0.4 }
  M.fire("PLAYER_ENTERING_WORLD")
end

-- which way the keys move you (finding you by sight follows it): the turning keys sideways while the right
-- mouse button turns the camera; running on its own ahead, till the key ahead or back is pressed
do
  local way, keys = ns.Locate.h.way, ns.Locate.h.keys
  TurnLeftStart()
  local a1, s1 = way(false, false, false)
  local a2, s2 = way(true, false, true)
  TurnLeftStop()
  check(a1 == 0 and s1 == 0 and a2 == 0 and s2 == 1, "the turning key: turns you; the right mouse button held, sideways")
  ToggleAutoRun()
  local a3 = way(false, false, false)
  MoveBackwardStart()
  MoveBackwardStop()
  local a4 = way(false, false, false)
  local a5 = way(false, true, true)
  check(a3 == 1 and keys.auto == 0 and a4 == 0 and a5 == 1, "running on its own: ahead, till you go back yourself; both mouse buttons: ahead")
end

-- by sight, where the game shows no marker either: said so, no flight master marked bad for it; another
-- addon guiding to a flight master meanwhile: left to it
do
  local Loc = ns.Locate
  M.taxi = ns.TaxiSpots
  M.navBlocked, M.navLag, M.noMarker = true, 0.1, true
  M.stQuest, M.tracked = nil, false
  M.instance, M.instanceKind, M.instanceID = true, "party", 329
  M.best, M.pos, M.facing, M.speed = nil, nil, nil, 0
  M.inside = { 3500, -3300, 130 }
  M.cam = { yaw = 2.6, pitch = -0.22, zoom = 12 }
  -- (the camera's angle of view as the setting says again: navtest's learnt one, 2% narrower, forgotten; the
  -- marker slower to turn here - 0.1 s - how long it takes learnt afresh)
  GussoMapDB.taxiBad, Loc.kept, GussoMapDB.navK, GussoMapDB.navLags = nil, nil, nil, nil
  ns.Sight._t.K.lags = {}
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD")
  M.now = M.now + 61
  GussoMap_Toggle()
  for _ = 1, 600 do
    M.tick(0.02)
    if Loc.state == "nomarker" then break end
  end
  M.tick(0.02, 3)
  check(Loc.mode == "sight" and Loc.state == "nomarker" and D.where.shown and D.where.text.text:find("no navigation marker", 1, true),
    "no marker at all: said so")
  check(GussoMapDB.taxiBad == nil, "no flight master marked bad for it")
  M.noMarker = nil
  for _ = 1, 1500 do
    M.buttons = { RightButton = (M.now % 3) < 1.4 }
    M.mouselook = M.buttons.RightButton
    if M.mouselook then M.cam.yaw = M.cam.yaw + 0.8 * 0.02 end
    M.tick(0.02)
    if Loc.state == "found" then break end
  end
  M.buttons, M.mouselook = nil, false
  check(Loc.state == "found", "markers again: found")
  -- (another addon turns the game's guide to a flight master of ours)
  local other
  for id, p in pairs(ns.TaxiSpots) do if p[4] == 0 and id ~= M.nav.id and math.abs(p[1] - 3500) < 9000 then other = id break end end
  C_SuperTrack.SetSuperTrackedMapPin(2, other)
  local switches = M.navSwitches
  M.tick(0.02, 60)
  check(Loc.state == "paused" and M.nav.id == other and M.navSwitches == switches and M.navAlpha[1] == 0.6,
    "another addon's flight master guided to: left to it, the game's arrow shown")
  f:Hide()
  M.tick(0.02, 3)
  check(M.nav.id == other, "closed: its guide left as it is")
  check(#M.errors == 0, "no errors")
  Loc.blocked, Loc.state = nil, "off"
  C_SuperTrack.ClearSuperTrackedMapPin()
  M.navBlocked, M.inside, M.stQuest = nil, nil, nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD")
end

-- followed all the time inside (the setting, on at first - 2.20.0): finding you starts a moment after you come
-- into a dungeon, the map closed, and goes on as it opens and closes: the map opens on you, on your floor, at once.
-- Standing, the map closed, the game's guide isn't turned at all. What the game guides you to (as you come in, or
-- later) is put aside till you're out; Blizzard's map open has its guide to itself. By sight at once, the build of
-- the game known to give no distance
do
  local Loc = ns.Locate
  local K = ns.Sight._t.K
  M.tick(0.1, 15)
  GussoMapAPI.Set("dungeonFollow", true)
  GetBuildInfo = function() return "1.60.1", "71309", "Dec 1 2026", 16001 end
  M.taxi = ns.TaxiSpots
  M.navBlocked, M.navLag, M.noMarker = true, 0.015, nil
  M.stQuest, M.tracked = 10, false                -- (a quest of yours the game guides you to, as you come in)
  M.instance, M.instanceKind, M.instanceID = true, "party", 329
  M.best, M.pos, M.facing, M.speed = nil, nil, nil, 0
  M.inside = { 3500, -3300, 130 }
  M.cam = { yaw = 2.6, pitch = -0.22, zoom = 12 }
  GussoMapDB.taxiBad, GussoMapDB.navBlocked, GussoMapDB.navLags, Loc.kept, Loc.blocked = nil, nil, nil, nil, nil
  K.lags = {}
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD", false, false)
  M.tick(0.02, 3)
  check(not Loc.running, "into a dungeon: not at once (the loading screen)")
  M.tick(0.1, 10)
  check(Loc.running and Loc.follow and not f:IsShown(), "a moment later: followed, the map closed")
  for _ = 1, 400 do
    M.tick(0.02)
    if Loc.mode == "sight" then break end
  end
  check(Loc.mode == "sight" and GussoMapDB.navBlocked == "71309", "no distance from the game: by sight, and remembered for its build")
  check(M.stQuest == nil and M.nav.kind == 2 and M.navAlpha[1] == 0 and M.navAlpha[2] == 0,
    "the map closed: yours put aside, the game's arrow hidden")
  -- the camera turned now and then, still between: found, the map closed
  local t0 = M.now
  local function steps(dt)
    local t = (M.now - t0) % 3
    M.mouselook = t < 1.4
    M.buttons = { RightButton = M.mouselook }
    if M.mouselook then M.cam.yaw = M.cam.yaw + 0.8 * dt end
  end
  local function find(secs)
    for _ = 1, secs * 50 do
      steps(0.02)
      M.tick(0.02)
      if Loc.state == "found" then break end
    end
    M.mouselook, M.buttons = false, nil
    return Loc.state == "found"
  end
  check(find(20), ("found with the map closed, in %.1f s"):format(M.now - t0))
  M.tick(0.02, 150)
  GussoMapDB.navDoors = nil
  local function offBy()
    local x, y = Loc.get(M.now)
    return x and math.sqrt((x - M.inside[1]) ^ 2 + (y - M.inside[2]) ^ 2) or 999
  end
  -- standing, the map closed: the game's guide left alone
  local turns = M.navSwitches
  M.tick(0.02, 100)
  check(Loc.state == "found" and M.navSwitches == turns and offBy() < 3,
    ("standing, the map closed: the game's guide not turned, still found (%.1f yards off)"):format(offBy()))
  -- the map opened: you on it at once, on your floor, not faded
  GussoMap_Toggle()
  M.tick(0.02)
  check(D.frame:IsShown() and D.you.shown and not D.you.faded and D.you.alpha == 1 and D.floorIdx == 1 and not D.where.shown,
    "the map opened: you on it at once")
  turns = M.navSwitches
  M.tick(0.02, 50)
  check(M.navSwitches - turns > 8, ("the map open: the markers read all the time (%d turns a second)"):format(M.navSwitches - turns))
  -- closed: followed on, yours still put aside
  f:Hide()
  M.tick(0.02, 3)
  check(Loc.running and Loc.state == "found" and M.stQuest == nil and M.navAlpha[1] == 0, "closed: followed on, yours still put aside")
  -- running, the map closed: followed, the guide turned a few times a second
  local function run(secs)
    local heading = M.cam.yaw
    MoveForwardStart()
    M.speed = 7
    for _ = 1, secs * 50 do
      M.inside[1], M.inside[2] = M.inside[1] + 7 * 0.02 * math.cos(heading), M.inside[2] + 7 * 0.02 * math.sin(heading)
      M.tick(0.02)
    end
    MoveForwardStop()
    M.speed = 0
  end
  turns = M.navSwitches
  run(4)
  local rate = (M.navSwitches - turns) / 4
  check(rate >= 2 and rate <= 9, ("running, the map closed: the game's guide turned %.1f times a second"):format(rate))
  check(Loc.state == "found" and offBy() < 6, ("... and you're followed (%.1f yards off)"):format(offBy()))
  M.tick(0.02, 60)
  check(offBy() < 3, ("stopped: %.1f yards off"):format(offBy()))
  local last = GussoMapDB.navLast
  check(type(last) == "table" and math.abs(last.x - M.inside[1]) < 6 and math.abs(last.y - M.inside[2]) < 6,
    "where you're found: noted as you go")
  -- no marker at all a while (the screen hidden): no flight master marked bad for it, found again after
  M.noMarker = true
  run(0.5)
  M.tick(0.02, 400)
  M.noMarker = nil
  check(GussoMapDB.taxiBad == nil, "no marker a while: no flight master marked bad for it")
  check(find(20) and offBy() < 12, ("markers again: found (%.1f yards off)"):format(offBy()))
  M.tick(0.02, 60)
  -- you have the game guide you to a quest: put aside too, once it's stood a moment - said once
  local said = #M.chat
  C_SuperTrack.SetSuperTrackedQuestID(55)
  M.nav = {}
  M.tick(0.02, 30)
  check(Loc.running and Loc.state == "paused" and M.navAlpha[2] == 1 and M.stQuest == 55, "yours: following stops at first, the game's arrow shown")
  M.tick(0.02, 60)
  check(Loc.state ~= "paused" and M.stQuest == nil and M.nav.kind == 2 and M.navAlpha[1] == 0, "a moment later: put aside, followed on")
  local function told()
    local n = 0
    for i = said + 1, #M.chat do if M.chat[i]:find("waits till you're out", 1, true) then n = n + 1 end end
    return n
  end
  check(told() == 1, "... and said so")
  M.tick(0.02, 50)
  check(Loc.state == "found" and offBy() < 6, "still where you are")
  C_SuperTrack.SetSuperTrackedQuestID(56)
  M.nav = {}
  M.tick(0.02, 120)
  check(Loc.state ~= "paused" and M.stQuest == nil and told() == 1, "another one: put aside, not said again")
  -- Blizzard's own map open: its guide left to it, yours back meanwhile; closed: followed on
  local blizz, open = rawget(_G, "WorldMapFrame"), true
  WorldMapFrame = { IsShown = function() return open end }
  M.tick(0.02, 12)
  check(Loc.state == "paused" and M.stQuest == 56 and M.nav.kind == nil and M.navAlpha[2] == 1, "Blizzard's map open: its guide left to it, yours back")
  M.tick(0.02, 150)
  check(Loc.state == "paused" and M.stQuest == 56, "... as long as it's open")
  open = false
  M.tick(0.02, 70)
  check(Loc.running and Loc.state ~= "paused" and M.stQuest == nil and M.nav.kind == 2, "closed: followed on")
  WorldMapFrame = blizz
  M.tick(0.02, 40)
  check(Loc.state == "found" and offBy() < 6, "still where you are")
  -- out of the game (or a /reload): yours given back; in again by a /reload: by sight at once, from where you were
  M.fire("PLAYER_LOGOUT")
  check(not Loc.running and M.stQuest == 56 and M.nav.kind == nil, "out of the game: yours given back")
  Loc.blocked, D.following = nil, nil
  D.follow()
  check(Loc.running and Loc.mode == "sight" and M.stQuest == nil, "after a /reload: by sight at once (no distance in this build, remembered)")
  check(find(5) and offBy() < 12, ("... found (%.1f yards off)"):format(offBy()))
  -- the setting off inside: stopped, yours given back; on again: followed
  GussoMapAPI.Set("dungeonFollow", false)
  check(not Loc.running and not Loc.follow and M.stQuest == 56 and M.nav.kind == nil and M.navAlpha[1] == 0.6,
    "the setting off: stopped, yours given back, the game's arrow back")
  GussoMapAPI.Set("dungeonFollow", true)
  check(Loc.running and Loc.follow and M.stQuest == nil, "on again: followed")
  M.tick(0.02, 20)
  -- out of the dungeon: stopped, yours given back, where you were found in it forgotten
  M.instance, M.instanceKind, M.instanceID, M.inside = false, nil, nil, nil
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD", false, false)
  M.tick(0.1, 15)
  check(not Loc.running and not Loc.follow and M.stQuest == 56 and M.nav.kind == nil and M.navAlpha[1] == 0.6
    and GussoMapDB.navLast == nil, "out of the dungeon: stopped, yours given back")
  check(#M.errors == 0, "no errors")

  -- a dungeon's doors: found at once from the one you came in by; one not known learnt
  M.stQuest = nil
  M.instance, M.instanceKind, M.instanceID = true, "party", 329
  M.best, M.pos, M.facing = nil, nil, nil
  M.inside = { 3393, -3390, 143 }
  M.cam = { yaw = 1.6, pitch = -0.55, zoom = 15 }      -- (looking down: every flight master ahead off the screen's top)
  M.fire("PLAYER_ENTERING_WORLD", false, false)
  t0 = M.now
  for _ = 1, 200 do
    M.tick(0.02)
    if Loc.state == "found" then break end
  end
  check(Loc.state == "found" and M.now - t0 < 5 and offBy() < 6, ("in by a door: found standing there, in %.1f s (%.1f yards off)"):format(M.now - t0, offBy()))
  M.tick(0.02, 60)
  check(GussoMapDB.navDoors == nil, "... a door known already")
  Loc.stop()
  D.following = nil
  M.inside = { 3700, -3150, 130 }
  M.cam = { yaw = -1.5, pitch = -0.2, zoom = 15 }
  GussoMapDB.navLast = nil
  Loc.kept, Loc.cameIn = nil, M.now
  D.follow()
  check(find(12) and offBy() < 12, "in by one that isn't known: found")
  M.tick(0.02, 100)
  local own = GussoMapDB.navDoors and GussoMapDB.navDoors["329"]
  check(own and #own == 1 and math.abs(own[1][1] - 3700) < 10 and math.abs(own[1][2] + 3150) < 10, "... and learnt")
  GussoMapDB.navDoors = nil
  -- the floor you're on, the map closed: by your height, where they lie one over another (Blackrock Depths)
  local trk = D.trk
  local get, st = Loc.get, Loc.state
  local at = { 700, -100, -100 }
  Loc.get = function() return at[1], at[2], at[3], 0 end
  M.instanceID = 230
  D.following, trk.key, trk.idx, trk.inst = 230, nil, nil, nil
  M.tick(0.1, 5)
  local low = trk.idx
  at[3] = -40
  M.tick(0.1, 5)
  check(low == 1 and trk.idx == 2, ("the floor kept track of by your height: %s, then %s"):format(tostring(low), tostring(trk.idx)))
  Loc.get, Loc.state = get, st
  M.instance, M.instanceKind, M.instanceID, M.inside = false, nil, nil, nil
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD", false, false)
  M.tick(0.1, 15)
  check(not Loc.running and trk.key == nil, "out: no floor kept")
  check(#M.errors == 0, "no errors")
  GussoMapAPI.Set("dungeonFollow", false)
  GetBuildInfo = nil
  Loc.blocked, Loc.state, Loc.kept, Loc.cameIn = nil, "off", nil, nil
  GussoMapDB.navBlocked = nil
  M.navBlocked, M.stQuest = nil, nil
end

-- a raid whose parts lie far from one another (Hyjal Summit), by sight, followed with the map closed: through a portal,
-- by the game's name for the place, found there soon; a name the maps have for another part, a place high over the
-- ground: found all the same, and stays so. The searches a bit a frame
do
  local Loc = ns.Locate
  local K = ns.Sight._t.K
  M.tick(0.1, 15)
  GussoMapAPI.Set("dungeonFollow", true)
  GetBuildInfo = function() return "1.60.1", "71309", "Dec 1 2026", 16001 end
  M.taxi = ns.TaxiSpots
  M.navBlocked, M.navLag, M.noMarker, M.routeCont = true, 0.015, nil, 1
  M.instance, M.instanceKind, M.instanceID = true, "raid", 2981
  M.best, M.pos, M.facing, M.speed = nil, nil, nil, 0
  M.inside, M.subzone = { -5047, 5124, 1163 }, "The Rootspire"
  M.cam = { yaw = -1.6, pitch = -0.22, zoom = 12 }
  GussoMapDB.taxiBad, GussoMapDB.navBlocked, GussoMapDB.navLags, GussoMapDB.navLast, Loc.kept, Loc.blocked = nil, "71309", nil, nil, nil, nil
  K.lags = {}
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD", false, false)
  -- (the camera turned now and then, still between; since when you're found there, on end; over how many frames a
  -- search went at most)
  local spread, most = 0, 0
  local function settle(secs)
    local t0, since = M.now, nil
    for _ = 1, secs * 50 do
      local t = (M.now - t0) % 3
      M.mouselook = t < 1.0
      M.buttons = { RightButton = M.mouselook }
      if M.mouselook then M.cam.yaw = M.cam.yaw + 0.8 * 0.02 end
      M.tick(0.02)
      spread = K.work and spread + 1 or 0
      most = math.max(most, spread)
      local x, y = Loc.get(M.now)
      local there = Loc.state == "found" and x and (x - M.inside[1]) ^ 2 + (y - M.inside[2]) ^ 2 < 15 * 15
      since = there and (since or M.now) or nil
    end
    M.mouselook, M.buttons = false, nil
    return since and since - t0 or 999
  end
  local t = settle(12)
  check(Loc.mode == "sight" and #K.areas == 4 and t < 8 and D.trk.idx == 1, ("Hyjal Summit by sight: come in, found (%.1f s)"):format(t))
  M.inside, M.subzone = { -5046, 4530, 1127 }, "Verdant Labyrinth"
  M.fire("ZONE_CHANGED")
  t = settle(20)
  check(t < 15 and D.trk.idx == 1, ("elsewhere on the same floor all at once: found there (%.1f s)"):format(t))
  M.inside, M.subzone = { -4792, 14270, 917 }, "Dreambound Pinnacle"
  M.fire("ZONE_CHANGED")
  t = settle(20)
  check(t < 14 and D.trk.idx == 4, ("through the portal to the last fight: found there (%.1f s), its floor: %s"):format(t, tostring(D.trk.idx)))
  M.inside, M.subzone = { -5057, 4181, 1130 }, "Burial Chamber"
  M.fire("ZONE_CHANGED")
  t = settle(30)
  local learnt = 0
  for _ in pairs(K.nameIn["Burial Chamber"] or {}) do learnt = learnt + 1 end
  check(t < 22 and D.trk.idx == 1 and learnt == 1, ("another part's name: found where you are all the same (%.1f s), and stays so; floor %s, learnt %d")
    :format(t, tostring(D.trk.idx), learnt))
  M.inside, M.subzone = { -5057, 4181, 1200 }, nil
  M.fire("ZONE_CHANGED")
  t = settle(30)
  check(t < 24 and K.highOk, ("high over the ground: looked for once more, then believed (%.1f s): %s"):format(t, tostring(K.highOk)))
  check(most > 1 and most < 200, ("the searches a bit a frame (over %d frames at most)"):format(most))
  check(#M.errors == 0, "no errors")
  M.instance, M.instanceKind, M.instanceID, M.inside, M.subzone, M.routeCont = false, nil, nil, nil, nil, nil
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD", false, false)
  M.tick(0.1, 15)
  GussoMapAPI.Set("dungeonFollow", false)
  GetBuildInfo = nil
  Loc.blocked, Loc.state, Loc.kept, Loc.cameIn = nil, "off", nil, nil
  GussoMapDB.navBlocked, GussoMapDB.navLast, GussoMapDB.taxiBad, GussoMapDB.navDoors = nil, nil, nil, nil
  M.navBlocked, M.stQuest = nil, nil
end

-- the dungeon's map zoomed by the wheel (round the cursor), moved by a drag, never off it; Shift+wheel
-- turns its floors; right-click: back
do
  M.buttons = M.buttons or {}
  IsMouseButtonDown = IsMouseButtonDown or function(b) return M.buttons[b] and true or false end
  f:Hide()
  M.now = M.now + 61
  GussoMap_Toggle()
  M.tick(0.02, 3)
  local strat
  for _, e in ipairs(ns.MapPlaces.instances) do
    for _, inst in ipairs(e[4]) do if inst[1] == 329 then strat = inst end end
  end
  D.open(strat)
  local area, art = D.area, D.art
  local w0 = art:GetWidth()
  -- (the cursor over a point of the picture: a third across, two thirds down)
  local function cursorAt(u, v)
    local es = art:GetEffectiveScale()
    M.cursor = { (art:GetLeft() + u * art:GetWidth()) * es, (art:GetTop() - v * art:GetHeight()) * es }
  end
  local function under()
    local es = art:GetEffectiveScale()
    return (M.cursor[1] / es - art:GetLeft()) / art:GetWidth(), (art:GetTop() - M.cursor[2] / es) / art:GetHeight()
  end
  cursorAt(1 / 3, 2 / 3)
  area.scripts.OnMouseWheel(area, 1)
  area.scripts.OnMouseWheel(area, 1)
  local u, v = under()
  check(D.zoom > 1.5 and art:GetWidth() > w0 * 1.5 and near(u, 1 / 3, 0.01) and near(v, 2 / 3, 0.01),
    "the wheel zooms in, round the point under the cursor")
  local px = D.panX
  M.buttons.LeftButton = true
  area.scripts.OnMouseDown(area, "LeftButton")
  M.cursor = { M.cursor[1] + 60, M.cursor[2] }
  M.tick(0.02, 2)
  M.buttons.LeftButton = nil
  area.scripts.OnMouseUp(area, "LeftButton")
  check(D.panX > px + 30, "a drag moves it")
  M.cursor = { M.cursor[1] + 5000, M.cursor[2] }
  M.buttons.LeftButton = true
  area.scripts.OnMouseDown(area, "LeftButton")
  M.cursor = { M.cursor[1] + 5000, M.cursor[2] }
  M.tick(0.02, 2)
  M.buttons.LeftButton = nil
  area.scripts.OnMouseUp(area, "LeftButton")
  check(art:GetLeft() <= area:GetLeft() + 0.5, "never off the area")
  for _ = 1, 10 do area.scripts.OnMouseWheel(area, -1) end
  check(D.zoom == 1 and near(art:GetWidth(), w0, 0.5), "out again: the whole of it")
  local fl = D.floorIdx
  M.shift = true
  area.scripts.OnMouseWheel(area, -1)
  M.shift = false
  check(D.floorIdx ~= fl and D.zoom == 1, "Shift+wheel: the next floor")
  area.scripts.OnMouseUp(area, "RightButton")
  check(not D.frame:IsShown(), "right-click: back to the world")
  f:Hide()
  check(#M.errors == 0, "no errors")
end

-- a dungeon of Forever's own: a map of the game's minimap tiles where they lie in it (DungeonTiles.lua),
-- after the journal's pictures; inside: on it, you found on it, the map zoomed in round you, the rooms
-- over your head left out; the journal's picture a turn away
do
  local Loc = ns.Locate
  local TM = ns.DungeonTiles[2999]
  check(TM and TM.a and #TM.a >= 1 and #TM.w > 8 * 50 and #TM.t >= 3, "Ruins of Lordaeron's map: its tiles")
  ForeverDungeonJournal_NS = { DB = { ["Ruins of Lordaeron"] = { bosses = { { name = "Witherfang" }, { name = "The Baron" } }, quests = {} } },
    DUNGEON_MAPS = { ["Ruins of Lordaeron"] = {
      floors = { { texture = "Interface\\AddOns\\ForeverDungeonJournal\\Media\\RuinsOfLordaeronMap", texBottom = 683 / 1024 } },
      entrance = { floor = 1, x = 0.61236, y = 0.21436, angle = 180 },
      bosses = { { name = "Witherfang", x = 0.704829, y = 0.368982 }, { name = "The Baron", x = 0.615743, y = 0.650449 } } } } }
  ForeverDungeonJournal_Toggle = function() end
  M.taxi, M.facing, M.speed = ns.TaxiSpots, nil, 0
  M.instance, M.instanceKind, M.instanceID = true, "party", 2999
  M.best, M.pos = nil, nil
  -- (you: in the lowest room near the map's middle, on its floor)
  local a = TM.a[1]
  local cx, cy = (a[1] + a[3]) / 2, (a[2] + a[4]) / 2
  local low
  for i = 1, #TM.w, 8 do
    if math.abs(TM.w[i + 1] - cx) < 250 and math.abs(TM.w[i + 2] - cy) < 250 and (not low or TM.w[i + 6] < low[7]) then
      low = { unpack(TM.w, i, i + 7) }
    end
  end
  M.inside = { low[2], low[3], low[7] + 2 }
  -- (the journal's own reckoning of where its picture lies in the world: stretched a little, bent a little)
  ForeverDungeonJournal_NS.DungeonPosOnMap = function(key, x, y, z)
    if key ~= "Ruins of Lordaeron|1" then return end
    return 0.1 + 0.8 * (a[4] - y) / (a[4] - a[2]), 0.05 + 0.9 * (a[3] - x) / (a[3] - a[1]) + 0.003 * math.sin(x / 40)
  end
  -- (where a point of its picture is on the map of tiles, by that reckoning turned round)
  local function onTiles(U, V)
    local x = a[3] - (V - 0.05) / 0.9 * (a[3] - a[1])
    for _ = 1, 30 do
      local f0 = 0.05 + 0.9 * (a[3] - x) / (a[3] - a[1]) + 0.003 * math.sin(x / 40) - V
      local d = -0.9 / (a[3] - a[1]) + 0.003 / 40 * math.cos(x / 40)
      x = x - f0 / d
    end
    return (U - 0.1) / 0.8, (a[3] - x) / (a[3] - a[1])
  end
  M.stQuest, M.nav = 10, {}
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD")
  M.now = M.now + 61
  GussoMap_Toggle()
  local fl = D.floors and D.floors[D.floorIdx]
  check(D.frame:IsShown() and D.inst[1] == 2999 and D.mapDJ and D.floors.tiled == 2 and D.floorIdx == 2 and fl.part == a
    and D.floorText.text:find("Map", 1, true), "Ruins of Lordaeron: inside, its map of tiles (after the journal's picture)")
  local shown, turned, terrain = 0, 0, 0
  for i = 1, D.tiledN do
    local t = D.tt[i]
    if t.shown then shown = shown + 1 end
    if t.z0 and t.rotation ~= 0 then turned = turned + 1 end
    if not t.z0 then terrain = terrain + 1 end
  end
  check(shown > 50 and terrain >= 1 and turned >= 1 and not D.pic.shown and not D.none.shown,
    ("its tiles drawn: the terrain's and the rooms', some turned (%d, %d, %d)"):format(shown, terrain, turned))
  local t0 = M.now
  for _ = 1, 200 do
    M.tick(0.02)
    if Loc.state == "found" and D.you.shown then break end
  end
  check(Loc.running and Loc.state == "found" and D.you.shown and M.now - t0 < 1.5, ("found on it, in %.2f s"):format(M.now - t0))
  -- the journal's bosses and way in on the map of tiles too, where they are in the world
  local pinAt, ok = {}, true
  for _, p in ipairs(D.pins) do
    if p.shown and p.boss then pinAt[p.boss.name] = p.points[#p.points] end
  end
  for _, b in ipairs({ { "Witherfang", 0.704829, 0.368982 }, { "The Baron", 0.615743, 0.650449 } }) do
    local u, v = onTiles(b[2], b[3])
    local pt = pinAt[b[1]]
    if not (pt and near(pt[4], u * D.art.w, 1) and near(pt[5], -v * D.art.h, 1)) then ok = false end
  end
  local door
  for _, b in ipairs(D.spots) do if b.shown and b.spot.kind == "in" then door = b end end
  local du, dv = onTiles(0.61236, 0.21436)
  local dp = door and door.points[#door.points]
  check(ok and dp and near(dp[4], du * D.art.w, 1) and near(dp[5], -dv * D.art.h, 1) and door.label.text == "Entrance",
    "the journal's bosses and way in on the map of tiles, where they are in the world")
  M.tick(0.02, 60)
  local u, v = D.toPicture(D.frames[2], M.inside[1], M.inside[2])
  local pt = D.you.points[1]
  local yd = D.art.w / (a[4] - a[2])
  check(D.zoom > 2 and pt and near(pt[4], u * D.art.w, 3 * yd) and near(pt[5], -v * D.art.h, 3 * yd),
    ("you where you are (%.0f, %.0f for %.0f, %.0f), the map zoomed in round you (%.1f)"):format(pt and pt[4] or -1, pt and pt[5] or -1,
      u * D.art.w, -v * D.art.h, D.zoom))
  local over, ok = 0, true
  for i = 1, D.tiledN do
    local t = D.tt[i]
    if t.z0 then
      local want = t.z0 <= D.levelZ + 6
      if want ~= (t.shown == true) then ok = false end
      if not want then over = over + 1 end
    end
  end
  check(D.levelZ and ok and over > 0, ("the rooms over your head left out (%d, by the height %s)"):format(over, tostring(D.levelZ)))
  -- the journal's picture a turn away: you're not on it, it says where you are; a click: back
  D.turn(-1)
  M.tick(0.02, 3)
  check(D.floorIdx == 1 and D.pic.shown and not D.you.shown and D.where.shown and D.where.text.text:find("You: Map", 1, true),
    "the journal's picture: you're not on it, it says where you are")
  D.where.scripts.OnClick(D.where)
  M.tick(0.02, 3)
  check(D.floorIdx == 2 and D.you.shown, "a click: back on the map, you on it")
  local said = #M.chat
  SlashCmdList.GUSSOMAP("where")
  local told = table.concat({ select(said + 1, unpack(M.chat)) }, "\n")
  check(told:find("Ruins of Lordaeron (2999): the game's minimap tiles", 1, true) and told:find("finding you: found", 1, true)
    and told:find("rooms by the height", 1, true), "/gmap where: how it goes")
  f:Hide()
  check(not Loc.running and M.stQuest == 10 and M.nav.kind == nil, "closed: the quest guided to again")
  -- without the journal: the map of tiles alone
  ForeverDungeonJournal_NS = nil
  M.now = M.now + 200
  GussoMap_Toggle()
  check(D.frame:IsShown() and D.floors and not D.floors.dj and D.floors.tiled == 1 and D.floorIdx == 1 and not D.none.shown,
    "without the journal: the map of tiles alone")
  f:Hide()
  check(#M.errors == 0, "no errors")
  ForeverDungeonJournal_Toggle = nil
  M.inside, M.stQuest = nil, nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD")
end

-- Hyjal Summit, its parts far from one another in the world (the last fight's 9000 yards off): found in each of them,
-- the map on its floor; the flight masters each judged by the parts, not by all the world between them. Its entrance
-- is on Mount Hyjal's map, with no continent - the flight masters of both continents tried, the one the game guides to
-- from there kept
do
  local Loc = ns.Locate
  local cont = "none"
  for _, e in ipairs(ns.MapPlaces.instances) do
    for _, i in ipairs(e[4]) do if i[1] == 2981 then cont = e[1] end end
  end
  check(ns.RaidMaps[2981] and not ns.DungeonTiles[2981] and cont == nil, "Hyjal Summit: a map of its own; its entrance on a zone's map, its continent not said")
  M.taxi, M.facing, M.speed = ns.TaxiSpots, nil, 0
  M.routeCont = 1
  M.instance, M.instanceKind, M.instanceID = true, "raid", 2981
  M.best, M.pos = nil, nil
  local function findAt(x, y, z, floor, what)
    M.inside = { x, y, z }
    local t0 = M.now
    M.tick(0.02, 60)
    for _ = 1, 900 do
      M.tick(0.02)
      local a, b = Loc.get(M.now)
      if Loc.state == "found" and D.you.shown and a and math.abs(a - x) < 8 and math.abs(b - y) < 8 then break end
    end
    local a, b, c = Loc.get(M.now)
    local u, v = D.toPicture(D.frames[floor], x, y)
    local at = D.you.points and D.you.points[#D.you.points]
    check(Loc.state == "found" and D.you.shown and a and math.abs(a - x) < 8 and math.abs(b - y) < 8 and D.floorIdx == floor
      and at and near(at[4], u * D.art.w, 8 / (D.frames[floor][4] - D.frames[floor][2]) * D.art.w + 1),
      ("%s: found (%.1f s; %.1f, %.1f, %.1f yd off), the map on its floor: %s"):format(what, M.now - t0, a and a - x or -99, b and b - y or -99,
        c and c - z or -999, tostring(D.floorText.text)))
  end
  M.stQuest, M.nav = 10, {}
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD")
  M.now = M.now + 300
  GussoMap_Toggle()
  check(D.frame:IsShown() and D.inst and D.inst[1] == 2981 and D.inst[2] == "Hyjal Summit" and D.inst[3] == true
    and D.floors and D.floors.own and #D.floors == 4 and D.floorIdx == 1 and D.levels.text:find("raid", 1, true),
    "inside Hyjal Summit: its own map of four floors, a raid")
  findAt(-5046, 4530, 1127, 1, "in the Verdant Labyrinth")
  findAt(-4908, 4409, 372, 2, "in the Undergrove")
  findAt(-5049, 5020, 1044, 3, "in the Emerald Antechamber")
  findAt(-4792, 14270, 918, 4, "on the Dreambound Pinnacle")
  findAt(-5618, 5138, 1336, 1, "on the Southern Peaks")
  local db = ns.db()
  local kal, all = 0, 0
  for _ = 1, 300 do
    M.tick(0.02)
    local p = M.nav.kind == 2 and ns.TaxiSpots[M.nav.id]
    if p then
      all = all + 1
      if p[4] == 1 then kal = kal + 1 end
    end
  end
  check(all > 0 and kal / all > 0.75, ("the flight masters turned to now: Kalimdor's mostly (%d of %d)"):format(kal, all))
  -- (which floor a place is on: by where it is, and how high)
  local at = D.floors.own.at
  check(at(-5050, 4870, 1194) == 1 and at(-5050, 4870, 1080) == 3 and at(-5049, 5029, 1042) == 3 and at(-5049, 5029, 1190) == 1 and at(-4783, 4545, 1068) == 1
    and at(-4783, 4545, 300) == 2 and at(-4703, 4662, 1067) == 1 and at(-5190, 5060, 1118) == 1 and at(-4792, 14273, 917) == 4 and at(-5046, 4530) == 1
    and at(-5046, 4530, nil, 2) == 2, "the floor a place is on, at Hyjal Summit")
  f:Hide()
  check(not Loc.running and M.stQuest == 10, "closed: the quest guided to again")
  check(#M.errors == 0, "no errors")
  if db then db.taxiBad = nil end
  -- (not found, the game's name for the place: its floor, where only that one has it)
  local loc = db.dungeonLocate
  GussoMapAPI.Set("dungeonLocate", false)
  M.tick(0.1, 40)
  M.subzone = "Burial Chamber"
  GussoMap_Toggle()
  local byName = D.floorIdx
  f:Hide()
  M.subzone = "The Undergrove"
  GussoMap_Toggle()
  M.tick(0.02, 3)
  check(byName == 2 and D.floorIdx == 1 and not D.you.shown, "not found there: the floor by the game's name for the place, one only it has")
  f:Hide()
  M.subzone = nil
  GussoMapAPI.Set("dungeonLocate", loc)
  M.routeCont, M.inside, M.stQuest = nil, nil, nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD")
  -- looked at from elsewhere: its floors a turn away
  GussoMap_Toggle()
  D.open({ 2981, "Hyjal Summit", true })
  M.tick(0.02, 5)
  local first = D.floorIdx
  D.turn(1)
  M.tick(0.02, 3)
  check(not D.inside and first == 1 and D.floorIdx == 2 and D.floorText.text:find("The Undergrove", 1, true) and D.pic.shown
    and D.pic.file == ns.MEDIA .. "Raids\\HyjalUndergrove" and (D.tiledN or 0) == 0, "Hyjal Summit from elsewhere: its next floor")
  f:Hide()
  check(#M.errors == 0, "no errors")
end

-- a raid of Forever's own the places' list hasn't (the Scarlet Enclave): its map of tiles knows it; its continent not
-- known - the flight masters of both continents tried, the one the game guides to from there kept
do
  local Loc = ns.Locate
  local TM = ns.DungeonTiles[2856]
  local cont = "none"
  for _, e in ipairs(ns.MapPlaces.instances) do
    for _, i in ipairs(e[4]) do if i[1] == 2856 then cont = e[1] end end
  end
  check(TM and TM.n == "Scarlet Enclave" and TM.raid and cont == "none", "the Scarlet Enclave: in the maps of tiles, not in the places' list")
  M.taxi, M.facing, M.speed = ns.TaxiSpots, nil, 0
  M.routeCont = 0
  M.instance, M.instanceKind, M.instanceID = true, "raid", 2856
  M.best, M.pos = nil, nil
  local a = TM.a[1]
  local low
  for i = 1, #TM.w, 8 do
    if not low or math.abs(TM.w[i + 1] - (a[1] + a[3]) / 2) + math.abs(TM.w[i + 2] - (a[2] + a[4]) / 2) <
      math.abs(low[2] - (a[1] + a[3]) / 2) + math.abs(low[3] - (a[2] + a[4]) / 2) then
      low = { unpack(TM.w, i, i + 7) }
    end
  end
  M.inside = { low[2], low[3], low[7] + 2 }
  M.stQuest, M.nav = 10, {}
  f:Hide()
  M.fire("PLAYER_ENTERING_WORLD")
  M.now = M.now + 300
  GussoMap_Toggle()
  check(D.frame:IsShown() and D.inst and D.inst[1] == 2856 and D.inst[2] == "Scarlet Enclave" and D.inst[3] == true
    and D.floors and D.floors.tiled and D.floors[D.floorIdx].part == a and D.levels.text:find("raid", 1, true),
    "inside the Scarlet Enclave: its map of tiles, a raid")
  local t0 = M.now
  for _ = 1, 600 do
    M.tick(0.02)
    if Loc.state == "found" and D.you.shown then break end
  end
  check(Loc.running and Loc.state == "found" and D.you.shown and M.now - t0 < 8,
    ("found there though half the flight masters tried aren't guided to (%.1f s)"):format(M.now - t0))
  M.tick(0.02, 100)
  local x, y = Loc.get(M.now)
  check(x and math.abs(x - M.inside[1]) < 5 and math.abs(y - M.inside[2]) < 5, ("where you are (%.1f, %.1f off)"):format(
    x and x - M.inside[1] or -1, y and y - M.inside[2] or -1))
  -- as the game's minimap: outdoors its terrain only (where it shows something: a tile in part by its
  -- rectangles), indoors its rooms over the terrain dimmed; not known: both
  local function looks()
    local rooms, outdoorRooms, ground, dim, cutOk = 0, 0, 0, 0, true
    for i = 1, D.tiledN do
      local t = D.tt[i]
      if t.z0 then
        if t.shown then
          rooms = rooms + 1
          if t.out then outdoorRooms = outdoorRooms + 1 end
        end
      else
        ground = ground + 1
        if t.alpha and t.alpha < 0.5 then dim = dim + 1 end
        if t.snap ~= false or t.snapBias ~= 0 then cutOk = false end   -- (pieces not snapped to whole pixels)
        local tc = t.tc
        if not (tc and #tc == 4 and tc[1] >= 0 and tc[2] <= 1 and tc[1] < tc[2] and tc[3] >= 0 and tc[4] <= 1 and tc[3] < tc[4]
          and near(t.w / (tc[2] - tc[1]), t.h / (tc[4] - tc[3]) * (D.art.w / D.art.h) * (a[3] - a[1]) / (a[4] - a[2]), 0.5)) then
          cutOk = false
        end
      end
    end
    return rooms, outdoorRooms, ground, dim, cutOk
  end
  local fa, want, cutTiles = D.floors[D.floorIdx].part, 0, 0
  for i = 1, #TM.t, 3 do
    local tx, ty = TM.t[i + 1], TM.t[i + 2]
    if tx > fa[1] and tx - 1600 / 3 < fa[3] and ty > fa[2] and ty - 1600 / 3 < fa[4] then
      local q = TM.c and TM.c[(i + 2) / 3]
      want = want + (q and #q / 4 or 1)
      if q then cutTiles = cutTiles + 1 end
    end
  end
  local r0, _, g0, d0, cut0 = looks()
  check(r0 > 0 and g0 == want and cutTiles > 0 and d0 == 0 and cut0,
    ("not known whether indoors: the rooms (%d), the terrain as it is: %d pieces of its tiles (%d in part), not snapped to pixels"):format(r0, g0, cutTiles))
  M.indoors = false
  M.tick(0.02, 30)
  local r1, o1, g1, d1 = looks()
  check(g1 == want and r1 == o1 and d1 == 0, ("outdoors: the terrain only (%d rooms shown, of outdoor groups)"):format(r1))
  M.indoors = true
  M.tick(0.02, 30)
  local r2, _, g2, d2 = looks()
  check(r2 > 0 and d2 == g2 and g2 == want, ("indoors: the rooms (%d) over the terrain dimmed"):format(r2))
  M.indoors = false
  M.tick(0.02, 30)
  check(select(1, looks()) == r1 and #M.errors == 0, "outdoors again: the terrain only")
  M.indoors = nil
  M.tick(0.02, 30)
  local db = ns.db()
  local kal, all = 0, 0
  for _ = 1, 300 do
    M.tick(0.02)
    local p = M.nav.kind == 2 and ns.TaxiSpots[M.nav.id]
    if p then
      all = all + 1
      if p[4] == 0 then kal = kal + 1 end
    end
  end
  check(all > 0 and kal / all > 0.75, ("the flight masters turned to now: the Eastern Kingdoms' mostly (%d of %d)"):format(kal, all))
  f:Hide()
  check(not Loc.running and M.stQuest == 10, "closed: the quest guided to again")
  check(#M.errors == 0, "no errors")
  if db then db.taxiBad = nil end
  M.routeCont, M.inside, M.stQuest = nil, nil, nil
  M.instance, M.instanceKind, M.instanceID = false, nil, nil
  M.best, M.pos, M.facing = 1411, { 0.5, 0.4 }, 0.5
  M.fire("PLAYER_ENTERING_WORLD")
  -- looked at from elsewhere: a map whose terrain is its map (Blackmaw Hold) as outdoors, another (Ruins of
  -- Lordaeron) as indoors; its other parts a turn away, named by which way they are
  M.indoors = true
  GussoMap_Toggle()
  D.open({ 2974, "Blackmaw Hold", false })
  M.tick(0.02, 5)
  local r3, o3, g3, d3 = looks()
  check(not D.inside and D.floorIdx == 1 and #D.floors == 1 and ns.DungeonTiles[2974].o and g3 > 0 and r3 == o3 and d3 == 0,
    ("Blackmaw Hold from elsewhere: its terrain (%d pieces, %d rooms)"):format(g3, r3))
  D.open({ 2856, "Scarlet Enclave", true })
  D.turn(1)
  M.tick(0.02, 3)
  check(D.floorIdx == 2 and D.floorText.text:find("Map, ", 1, true) and #M.errors == 0, "its next part: \"" .. tostring(D.floorText.text) .. "\"")
  D.open({ 2999, "Ruins of Lordaeron", false })
  M.tick(0.02, 5)
  local r4, _, g4, d4 = looks()
  check(not ns.DungeonTiles[2999].o and r4 > 0 and g4 > 0 and d4 == g4, ("Ruins of Lordaeron from elsewhere: its rooms (%d) over its terrain dimmed"):format(r4))
  f:Hide()
  M.indoors = nil
  check(#M.errors == 0, "no errors")
end

---------------------------------------------------------------------------------------------------
-- its own settings: the gear in the title bar, /gmap settings
---------------------------------------------------------------------------------------------------
C_AddOns = { IsAddOnLoaded = function(name) return name == "Questie" end }
local Set = ns.Settings
check(Set.button and Set.button.shown and Set.panel and not Set.panel.shown, "the gear in the title bar")
Set.button.scripts.OnClick(Set.button)
check(Set.panel.shown and Set.panel.level > ns.UI.panel.level, "a click: the settings, over the quest list")
local function rowOf(key)
  for _, r in ipairs(Set.rows) do if r.key == key then return r end end
end
local routes = rowOf("routes")
check(routes and routes.tick.shown == (GussoMapDB.routes and true or false), "each switch as it's set")
local before = GussoMapDB.routes
routes.scripts.OnClick(routes)
check(GussoMapDB.routes == not before and routes.tick.shown == not before, "a click: the switch, and the map with it")
routes.scripts.OnClick(routes)
local unexp = rowOf("unexplored")
unexp.buttons[3].scripts.OnClick(unexp.buttons[3])
check(GussoMapDB.unexplored == "hide", "a choice: unexplored areas hidden")
unexp.buttons[2].scripts.OnClick(unexp.buttons[2])
local bright = rowOf("brightness")
GussoMapDB.brightness = 1
bright.down.scripts.OnClick(bright.down)
check(near(GussoMapDB.brightness, 0.95, 1e-9) and bright.text.text:find("95%", 1, true), "a number: a step down, shown")
bright.up.scripts.OnClick(bright.up)
bright.up.scripts.OnClick(bright.up)
check(near(GussoMapDB.brightness, 1, 1e-9), "and no further than its top")
local hn = rowOf("handynotes")
local hnWas = GussoMapDB.handynotes
hn.scripts.OnClick(hn)
check(GussoMapDB.handynotes == hnWas and hn.alpha < 1, "an addon that isn't there: its switch greyed out, off limits")
GussoMapAPI.Set("routes", not GussoMapDB.routes)
check(routes.tick.shown == (GussoMapDB.routes and true or false), "set from elsewhere: the panel follows")
GussoMapAPI.Set("routes", not GussoMapDB.routes)
Set.close.scripts.OnClick(Set.close)
check(not Set.panel.shown, "x: closed")
SlashCmdList.GUSSOMAP("settings")
check(Set.panel.shown, "/gmap settings: open")
f:Hide()
check(not Set.panel.shown, "closing the map closes them too")
SlashCmdList.GUSSOMAP("settings")
check(f:IsShown() and Set.panel.shown, "/gmap settings with the map closed: the map, and them")
Set.hide()
C_AddOns = nil

-- "Find me": the arrow by the gear, and /gmap me (the map closed: opened); the map on you, a ping
do
  local View = ns.View
  local fm = Set.findButton
  check(fm and fm.shown and fm.points and fm.points[1] and fm.points[1][2] == Set.button, "Find me: by the gear in the title bar")
  local pwx, pwy = ns.Geo.unit("player")
  local function onYou()
    return math.abs(ns.V.cx - pwx) < 0.5 and math.abs(ns.V.cy - pwy) < 0.5
  end
  View.set(ns.Geo.W * 0.8, ns.Geo.H * 0.2, View.fitWorld() * 3)
  M.tick(0.02, 3)
  check(not onYou(), "(the map elsewhere)")
  ns.Over.pingAt = nil
  fm.scripts.OnClick(fm)
  M.tick(0.05, 4)
  local pinged = ns.Over.pingAt ~= nil
  M.tick(0.05, 36)
  check(onYou() and pinged, "a click: the map on you, and a ping where you are")
  View.set(ns.Geo.W * 0.8, ns.Geo.H * 0.2, View.fitWorld() * 3)
  M.tick(0.02, 3)
  f:Hide()
  SlashCmdList.GUSSOMAP("me")
  M.tick(0.05, 40)
  check(f:IsShown() and onYou(), "/gmap me with the map closed: the map, on you")
end

-- Forever's names: the flight masters known kept by name and surname; the list kept under the first
-- name before goes to the first of its characters, not to all of them
local FLs = ns.Places.Flights
local realUN = UnitName
GussoMapDB.flightsKnown = { ["Gusso"] = { ["Orgrimmar, Durotar"] = true } }
function UnitName(u) if u == "player" then return "Gusso", "Firstborn" end return realUN(u) end
FLs.mine = nil
check(FLs.learned()["Orgrimmar, Durotar"] and GussoMapDB.flightsKnown["Gusso Firstborn"] and not GussoMapDB.flightsKnown["Gusso"],
  "Forever: kept by name and surname, the old list taken over")
function UnitName(u) if u == "player" then return "Gusso", "Grimm" end return realUN(u) end
FLs.mine = nil
check(next(FLs.learned()) == nil and GussoMapDB.flightsKnown["Gusso Grimm"] and GussoMapDB.flightsKnown["Gusso Firstborn"],
  "another character of that first name: a list of its own")
UnitName = realUN
FLs.mine = nil

---------------------------------------------------------------------------------------------------
-- your quests' areas: the game's own (a QuestPOIFrame for each zone in view), the lit one over them;
-- and Questie's tooltip let go as Questie does, off its icon (else a creature's quest lines twice)
---------------------------------------------------------------------------------------------------
local Areas, Geo, View = ns.Areas, ns.Geo, ns.View
if not f:IsShown() then GussoMap_Toggle() end
QL.closeDetail()
QL.nav, M.stQuest = nil, nil
M.cursor = { 2, 2 }   -- (the mouse off the map: nothing pointed at there)
check(GussoMapDB.questAreas == "all", "quest areas: all of them, to start with")
local function shownOf(list)
  local out = {}
  for _, fr in ipairs(list) do if fr.shown then out[#out + 1] = fr end end
  return out
end
local function onMap(list, m)
  for _, fr in ipairs(shownOf(list)) do if fr.map == m then return fr end end
end
local dl, dt, dr, dbt = Geo.rect(1411)
View.set((dl + dr) / 2, (dt + dbt) / 2, View.fitScale(dl, dt, dr, dbt))
M.tick(0.02, 3)
local dur, org = onMap(Areas.frames, 1411), onMap(Areas.frames, 1454)
check(#shownOf(Areas.frames) == 2 and dur and org, "a frame for each map in view with quests on it: Durotar, Orgrimmar")
check(dur and dur.blobs[1] and dur.blobs[3] and not dur.blobs[2], "Durotar's: what's left to do there (the done one not)")
check(org and org.blobs[4] and not org.blobs[3], "Orgrimmar's: its own quest, not the one Durotar has at the same place")
check(dur and dur.fill == "Interface\\WorldMap\\UI-QuestBlob-Inside" and dur.border == "Interface\\WorldMap\\UI-QuestBlob-Outside"
  and dur.mouse == false, "Blizzard's look; the mouse goes through")
local pt = dur and dur.points[1]
check(pt and pt[1] == "TOPLEFT" and pt[2] == ns.UI.canvas and near(pt[4], dl) and near(pt[5], -dt) and near(dur.w, dr - dl)
  and near(dur.h, dbt - dt), "on Durotar's place on the canvas")
check(dur and dur.level == ns.UI.canvas.level + 8 and dur.level < ns.UI.over.level, "over the map's art, under the icons")
check(#shownOf(Areas.bright) == 0, "none lit: none pointed at, none followed")
local draws = dur.draws
View.set((dl + dr) / 2 + 3, (dt + dbt) / 2, View.fitScale(dl, dt, dr, dbt))
check(dur.draws > draws and dur.blobs[1], "the map moved: drawn again at once")
local nones = dur.nones
M.tick(0.02, 4)
check(dur.nones == nones + 1, "and once more as it comes to rest (" .. (dur.nones - nones) .. ")")
draws = dur.draws
local savedPts = {}
for i = 1, f:GetNumPoints() do savedPts[i] = { f:GetPoint(i) } end
f:ClearAllPoints()
f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 37, -41)
M.tick(0.02, 2)
check(dur.draws > draws and dur.blobs[1], "the window moved: drawn again")
draws = dur.draws
M.tick(0.02, 3)
check(dur.draws == draws, "and not while nothing moves")
f:ClearAllPoints()
for _, p in ipairs(savedPts) do f:SetPoint(unpack(p)) end
M.tick(0.02, 2)
-- pointed at in the list
QL.dirty = true
M.tick(0.6, 2)
local qr
for _, r in ipairs(shownRows(QL.rows)) do if r.quest and r.quest.id == 1 then qr = r end end
qr.scripts.OnEnter(qr)
M.tick(0.02, 2)
local lit = onMap(Areas.bright, 1411)
check(#shownOf(Areas.bright) == 1 and lit and lit.blobs[1] and not lit.blobs[3] and lit.level == dur.level + 1 and lit.fillA > dur.fillA,
  "a quest pointed at in the list: its area lit, over the rest")
qr.scripts.OnLeave(qr)
M.tick(0.02, 2)
check(#shownOf(Areas.bright) == 0, "the mouse off it: not lit")
-- followed: the game's, or its page open
M.stQuest = 3
M.tick(0.02, 2)
lit = onMap(Areas.bright, 1411)
check(lit and lit.blobs[3] and not lit.blobs[1], "the quest the game follows: lit")
M.stQuest = nil
QL.openByID(1)
M.tick(0.02, 40)
lit = onMap(Areas.bright, 1411)
check(lit and lit.blobs[1], "its page open: lit")
QL.closeDetail()
M.tick(0.02, 2)
check(#shownOf(Areas.bright) == 0, "the page closed: not")
View.set((dl + dr) / 2, (dt + dbt) / 2, View.fitScale(dl, dt, dr, dbt))
M.tick(0.02, 3)
-- its icon on the map pointed at: lit; off it, Questie's own leaving
local qi
for _, it in ipairs(setAt("questie").items) do if it.icon == qIcon1 then qi = it end end
local leaves = qIcon1.leaves
M.at(view, qi.px, qi.py)
M.tick(0.05, 3)
lit = onMap(Areas.bright, 1411)
check(GameTooltip.shown and GameTooltip.ShownAsMapIcon and lit and lit.blobs[1], "its icon pointed at: Questie's tooltip, the quest's area lit")
M.at(view, 5, 5)
M.tick(0.05, 3)
check(qIcon1.leaves == leaves + 1 and not GameTooltip.ShownAsMapIcon and GameTooltip._Rebuild == nil and not GameTooltip.shown,
  "off it: Questie's own leaving (its mark off: a creature's quest lines once, not twice)")
check(#shownOf(Areas.bright) == 0, "and its area no longer lit")
M.at(view, qi.px, qi.py)
M.tick(0.05, 3)
M.cursor = { 2, 2 }
M.tick(0.05, 3)
check(qIcon1.leaves == leaves + 2 and not GameTooltip.ShownAsMapIcon, "off the map from the icon: the same")
-- (another of Questie's icons has had the tooltip since, the minimap's: its own, left to it)
M.at(view, qi.px, qi.py)
M.tick(0.05, 3)
modules.MapIconTooltip.ShowOnTooltip(qMini, GameTooltip, nil, { qMini })
M.cursor = { 2, 2 }
M.tick(0.05, 3)
check(GameTooltip.shown and GameTooltip.ShownAsMapIcon and GameTooltip:GetOwner() == qMini and GameTooltip._owner == qMini
  and qIcon1.leaves == leaves + 2, "another of Questie's icons with the tooltip since: left to it")
GameTooltip:Hide()
GameTooltip.ShownAsMapIcon = false
-- (another frame's tooltip since, not Questie's: left on screen, the icons put back, the mark off)
M.at(view, qi.px, qi.py)
M.tick(0.05, 3)
local other = CreateFrame("Frame", nil, UIParent)
GameTooltip:SetOwner(other)
GameTooltip:AddLine("Attack")
GameTooltip:Show()
M.cursor = { 2, 2 }
M.tick(0.05, 3)
check(GameTooltip.shown and GameTooltip:GetOwner() == other and not GameTooltip.ShownAsMapIcon and GameTooltip._Rebuild == nil
  and (qIcon1.unlit or 0) == 1, "another frame's tooltip since: left as it is, Questie's mark off it")
GameTooltip:Hide()
-- the setting
local areasRow = rowOf("questAreas")
check(areasRow and #areasRow.buttons == 3, "in the settings: All, Just one, Off")
areasRow.buttons[2].scripts.OnClick(areasRow.buttons[2])
M.tick(0.02, 2)
check(GussoMapDB.questAreas == "one" and #shownOf(Areas.frames) == 0 and #shownOf(Areas.bright) == 0, "Just one: none but the lit one")
M.stQuest = 1
M.tick(0.02, 2)
lit = onMap(Areas.bright, 1411)
check(#shownOf(Areas.bright) == 1 and lit and lit.blobs[1], "the one followed")
areasRow.buttons[3].scripts.OnClick(areasRow.buttons[3])
M.tick(0.02, 2)
check(GussoMapDB.questAreas == "off" and #shownOf(Areas.bright) == 0 and #shownOf(Areas.frames) == 0, "Off: none")
M.stQuest = nil
areasRow.buttons[1].scripts.OnClick(areasRow.buttons[1])
M.tick(0.02, 2)
check(#shownOf(Areas.frames) == 2, "All again")
-- the quest log changes: drawn anew
M.complete[3] = true
M.fire("QUEST_LOG_UPDATE")
M.tick(0.02, 2)
dur = onMap(Areas.frames, 1411)
check(dur and dur.blobs[1] and not dur.blobs[3], "a quest done: its area gone")
org = onMap(Areas.frames, 1454)
check(org and org.blobs[4], "(Orgrimmar's own still there)")
M.complete[3] = nil
M.fire("QUEST_LOG_UPDATE")
M.tick(0.02, 2)
-- zoomed out to the continent: none (as the quests' icons)
View.set(Geo.W / 2, Geo.H / 2, View.fitWorld())
M.tick(0.02, 3)
check(#shownOf(Areas.frames) == 0, "the whole world in view: no areas")
View.set((dl + dr) / 2, (dt + dbt) / 2, View.fitScale(dl, dt, dr, dbt))
M.tick(0.02, 3)
check(#shownOf(Areas.frames) == 2, "back in: there again")
f:Hide()
check(#shownOf(Areas.frames) == 0, "the map closed: gone with it")
GussoMap_Toggle()
M.tick(0.02, 5)
check(#shownOf(Areas.frames) >= 1, "opened again: back")

-- the mouse over an area: its quest, and what's left to do there (two there: both)
table.insert(M.log, { title = "Quest Five", level = 7, questID = 5 })
table.insert(M.onMap[1411], { questID = 5, x = 0.6, y = 0.5 })
M.fire("QUEST_LOG_UPDATE")
View.set((dl + dr) / 2, (dt + dbt) / 2, View.fitScale(dl, dt, dr, dbt))
M.tick(0.02, 3)
local function viewAt(m, x, y) return View.toView(Geo.toWorld(m, x, y)) end
M.at(view, viewAt(1411, 0.42, 0.33))
M.tick(0.05, 3)
check(GameTooltip.shown and GameTooltip.lines[1] == "[5] Quest One" and GameTooltip.lines[2] == "- Boars slain: 3/8"
  and GameTooltip.lines[3] and GameTooltip.lines[3]:find("Click", 1, true)
  and GameTooltip.lines[4] and GameTooltip.lines[4]:find("Shift+click", 1, true) and #GameTooltip.lines == 4,
  "the mouse over an area: its quest, what's left to do there (" .. tostring(GameTooltip.lines[1]) .. ")")
lit = onMap(Areas.bright, 1411)
check(lit and lit.blobs[1] and not lit.blobs[5], "its area lit")
-- (its edge: the game answers inside it, and draws its edge round it: a few px round the mouse asked too)
local ex, ey = viewAt(1411, 0.40, 0.33)
M.at(view, ex - 3, ey)
M.tick(0.05, 3)
check(GameTooltip.shown and GameTooltip.lines[1] == "[5] Quest One", "at an area's edge: its quest all the same")
M.at(view, ex - 30, ey)
M.tick(0.05, 3)
check(not (GameTooltip.shown and GameTooltip.lines[1] == "[5] Quest One"), "farther off it: not")
M.at(view, viewAt(1411, 0.42, 0.33))
M.tick(0.05, 3)
dur = onMap(Areas.frames, 1411)
check(dur and dur.blobs[1] and dur.blobs[3] and dur.blobs[5], "(all of them drawn as before)")
M.at(view, viewAt(1411, 0.62, 0.52))
M.tick(0.05, 3)
check(GameTooltip.lines[1] == "[5] Quest One" and GameTooltip.lines[3] == " " and GameTooltip.lines[4] == "[7] Quest Five"
  and GameTooltip.lines[5] == "- Thick Yeti Fur: 1/10", "two areas there: both quests")
lit = onMap(Areas.bright, 1411)
dur = onMap(Areas.frames, 1411)
check(lit and lit.blobs[1] and lit.blobs[5] and dur.blobs[1] and dur.blobs[3] and dur.blobs[5], "both lit; and all drawn still, as before")
-- (as Blizzard's: the objectives the game names for the area, when it names as many as the quest has)
M.poiIndex[1] = { 1, 2 }
M.fire("QUEST_LOG_UPDATE")
M.tick(0.3, 2)
check(GameTooltip.lines[2] == "- Boars slain: 3/8 (here)", "the area's own objectives, when the game names them (" .. tostring(GameTooltip.lines[2]) .. ")")
M.poiIndex[1] = nil
M.at(view, 5, 5)
M.tick(0.05, 3)
check(not GameTooltip.shown and #shownOf(Areas.bright) == 0, "off the areas: no tooltip, none lit")
M.at(view, viewAt(1411, 0.42, 0.33))
M.tick(0.05, 3)
QL.closeDetail()
QL.nav, M.waypoint = nil, nil
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
M.tick(0.02, 30)
check(QL.detail == 1 and QL.dpage.shown and QL.nav and QL.nav.id == 1 and M.waypoint,
  "a click on an area: its quest's page beside the map, and the arrow to it")
QL.stopNav()
QL.closeDetail()
do
  -- Shift+click on an area: its quest tracked, or not any more; no page, no arrow
  local was = M.watched[1] ~= nil
  M.at(view, viewAt(1411, 0.45, 0.50))
  M.tick(0.05, 3)
  check(GameTooltip.shown and GameTooltip.lines[1] == "[5] Quest One", "(over Quest One's area)")
  M.shift = true
  view.scripts.OnMouseDown(view, "LeftButton")
  view.scripts.OnMouseUp(view, "LeftButton")
  M.tick(0.02, 5)
  check((M.watched[1] ~= nil) == not was and not QL.detail and not QL.nav, "Shift+click on an area: its quest tracked, or not any more (no page, no arrow)")
  view.scripts.OnMouseDown(view, "LeftButton")
  view.scripts.OnMouseUp(view, "LeftButton")
  M.shift = false
  M.tick(0.02, 5)
  check((M.watched[1] ~= nil) == was, "again: as it was")
end
M.cursor = { 2, 2 }
M.tick(0.02, 3)
View.set((dl + dr) / 2, (dt + dbt) / 2, View.fitScale(dl, dt, dr, dbt))
M.tick(0.02, 3)
-- Just one: only the area drawn answers
M.cursor = { 2, 2 }
M.tick(0.05, 3)
GussoMapAPI.Set("questAreas", "one")
M.stQuest = 5
M.tick(0.05, 2)
M.at(view, viewAt(1411, 0.42, 0.33))
M.tick(0.05, 3)
check(not (GameTooltip.shown and GameTooltip.lines[1] == "[5] Quest One"), "Just one: an area not drawn doesn't answer")
M.at(view, viewAt(1411, 0.66, 0.58))
M.tick(0.05, 3)
check(GameTooltip.shown and GameTooltip.lines[1] == "[7] Quest Five", "the one drawn does")
GussoMapAPI.Set("questAreas", "all")
M.stQuest = nil
M.cursor = { 2, 2 }
M.tick(0.05, 3)
table.remove(M.log)
table.remove(M.onMap[1411])
M.fire("QUEST_LOG_UPDATE")
QL.dirty = true
M.tick(0.6, 2)

---------------------------------------------------------------------------------------------------
-- the minimap: the same areas, of the zones round you, in strips across its circle (as wide as the
-- circle there, a hair wider at the corners), moved with you, drawn again only as they change
---------------------------------------------------------------------------------------------------
local MMn = Areas.mini
M.best, M.pos, M.instance = 1411, { 0.5, 0.4 }, false
M.viewRadius, M.cvars = 200, { rotateMinimap = "0" }
function GetCVar(n) return M.cvars[n] end
C_Minimap = { GetViewRadius = function() return M.viewRadius end }
C_Map.GetMapWorldSize = function(id)   -- (yards: 100000 across the world's map)
  local r = M.maps[id] and M.maps[id].rect
  if r then return (r[2] - r[1]) * 100000, (r[4] - r[3]) * 100000 end
end
-- (the game's own: nothing, or the lines it's given to say)
function GameTooltip:SetMinimapMouseover()
  M.mmTips = (M.mmTips or 0) + 1
  for _, l in ipairs(M.mmGameLines or {}) do self:AddLine(l) end
end
M.buttons = {}
function IsMouseButtonDown(b) return M.buttons[b] and true or false end
function GetMouseFoci() return { M.mouseFocus } end
Minimap = CreateFrame("Minimap", "Minimap", UIParent)
Minimap:SetSize(198, 198)
Minimap:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -20)
-- (as Blizzard's: its mouse-up calls its OnClick by name, which pings: PingLocation, by name)
M.pinged = 0
function Minimap:PingLocation() M.pinged = M.pinged + 1 end
function Minimap:OnClick() self:PingLocation(0, 0) end
Minimap:SetScript("OnMouseUp", function(self, button) self:OnClick(button) end)
M.tick(0.02, 2)
check(MMn.box and MMn.box.shown and MMn.count >= 20 and MMn.count <= 24, "strips across it: " .. MMn.count)
local inside = true
for i = 1, MMn.count do
  local rc = MMn.strips[i].rect
  for _, c in ipairs({ { rc[1], rc[2] }, { rc[1] + rc[3], rc[2] + rc[4] } }) do
    if math.sqrt(c[1] ^ 2 + c[2] ^ 2) > 99 + 3.01 then inside = false end
  end
end
check(inside, "none past the circle by more than a hair")
check(MMn.strips[1].kind == "ScrollFrame" and MMn.strips[1].child, "each a scroll frame: what's in it cut to it")
local mf = MMn.frames[1][1]
check(mf and mf.map == 1411 and mf.blobs[1] and mf.blobs[3] and not mf.blobs[2] and mf.fillA == 64 and mf.parent == MMn.strips[1].child,
  "Durotar's areas in each (the done one not)")
local ml, mt, mr, mb = Geo.rect(1411)
local gx, gy = Geo.toWorld(1411, 0.5, 0.4)
local unit = 99 / 200 * ((0.37 - 0.33) * 100000) / (mr - ml)
local rc = MMn.strips[1].rect
local mp = mf.points[1]
check(mp and mp[2] == MMn.strips[1].child and near(mp[4], (ml - gx) * unit - rc[1], 1e-6) and near(mp[5], -((mt - gy) * unit - rc[2]), 1e-6)
  and near(mf.w, (mr - ml) * unit, 1e-6), "on Durotar's place round you, at the minimap's scale")
check(MMn.used == 1, "Durotar's only: the rest far off")
local mdraws = mf.draws
M.pos = { 0.51, 0.41 }
M.tick(0.02, 3)
gx, gy = Geo.toWorld(1411, 0.51, 0.41)
mp = mf.points[1]
check(near(mp[4], (ml - gx) * unit - rc[1], 1e-6) and mf.draws == mdraws, "you move: they move with you, not drawn again")
M.viewRadius = 100
M.tick(0.02, 1)
check(mf.draws > mdraws and near(mf.w, (mr - ml) * unit * 2, 1e-6), "zoomed in: drawn again, twice the size")
local nn = mf.nones
M.tick(0.02, 1)
check(mf.nones == nn + 1, "and once more the next frame, laid out by then")
M.tick(0.02, 3)
check(mf.nones == nn + 1, "then not again")
M.complete[3] = true
M.fire("QUEST_LOG_UPDATE")
M.tick(0.02, 2)
check(mf.blobs[1] and not mf.blobs[3], "a quest done: gone from it")
M.complete[3] = nil
M.fire("QUEST_LOG_UPDATE")
M.tick(0.02, 2)
GussoMapAPI.Set("questAreas", "one")
M.stQuest = 3
M.tick(0.02, 2)
check(mf.blobs[3] and not mf.blobs[1], "Just one: the one followed")
M.stQuest = nil
M.tick(0.02, 2)
check(not mf.shown and MMn.used == 0, "none followed: none")
GussoMapAPI.Set("questAreas", "all")
M.tick(0.02, 2)
check(mf.shown and mf.blobs[1], "All again")
M.cvars.rotateMinimap = "1"
M.tick(0.02, 2)
check(not MMn.box.shown and not mf.shown, "a minimap that turns: none (an area can't turn)")
M.cvars.rotateMinimap = "0"
M.tick(0.02, 2)
check(MMn.box.shown and mf.shown and mf.blobs[1], "back")
M.instance = true
M.tick(0.02, 2)
check(not MMn.box.shown, "in a dungeon: none")
M.instance = false
GussoMapAPI.Set("minimapAreas", false)
M.tick(0.02, 2)
check(not MMn.box.shown, "the setting off: none")
GussoMapAPI.Set("minimapAreas", true)
M.tick(0.02, 2)
check(MMn.box.shown and mf.shown, "on again")
function GetMinimapShape() return "SQUARE" end
M.tick(0.02, 2)
check(MMn.count == 1 and near(MMn.strips[1].rect[3], 198, 1e-6) and MMn.frames[1][1].shown, "a square minimap: one strip, the whole of it")
GetMinimapShape = nil
M.tick(0.02, 2)
check(MMn.count >= 20, "round again")
-- a click on an area on it: the quest's page beside the map (the map opened for it), and the arrow to it;
-- anywhere else the minimap's own, a ping
f:Hide()
QL.closeDetail()
QL.nav, M.waypoint = nil, nil
local function clickMinimap(dx, dy, button)
  local cx, cy = Minimap:GetCenter()
  M.cursor = { cx + dx, cy + dy }
  Minimap.scripts.OnMouseUp(Minimap, button or "LeftButton")
end
clickMinimap(0, 0)
M.tick(0.02, 40)
check(M.pinged == 0 and f:IsShown() and QL.detail == 1 and QL.dpage.shown, "a click on an area on the minimap: its quest's page, the map opened for it (no ping)")
check(QL.nav and QL.nav.id == 1 and M.waypoint and M.waypoint.uiMapID == 1411, "and the arrow to it")
clickMinimap(0, 0, "RightButton")
check(M.pinged == 1, "a right-click there: the minimap's own")
M.pos = { 0.8, 0.8 }
M.tick(0.02, 2)
QL.closeDetail()
clickMinimap(0, 0)
check(M.pinged == 2 and QL.detail == nil, "a click where there's no area: the minimap's own")
-- (where its mouse-up calls its click otherwise, not by name, as Forever's does: the ping it makes taken
-- for the area's click, no ping; and the button seen coming up over it, the same click)
M.pos = { 0.51, 0.41 }
M.tick(0.2, 2)
local blizzClick = function() Minimap:PingLocation(0, 0) end
Minimap:SetScript("OnMouseUp", function(self, button) blizzClick(self, button) end)
f:Hide()
QL.nav = nil
local cx0, cy0 = Minimap:GetCenter()
M.cursor = { cx0, cy0 }
M.buttons.LeftButton = true
M.tick(0.02, 1)
M.buttons.LeftButton = false
Minimap.scripts.OnMouseUp(Minimap, "LeftButton")
M.tick(0.02, 40)
check(M.pinged == 2 and f:IsShown() and QL.detail == 1 and QL.nav and QL.nav.id == 1,
  "(its click called otherwise: the quest's page and arrow all the same, no ping: " .. M.pinged .. ")")
M.tick(0.2, 1)
M.pos = { 0.8, 0.8 }
M.tick(0.02, 2)
M.buttons.LeftButton = true
M.tick(0.02, 1)
M.buttons.LeftButton = false
Minimap.scripts.OnMouseUp(Minimap, "LeftButton")
M.tick(0.02, 2)
check(M.pinged == 3, "(and where there's no area: its ping)")
M.pos = { 0.51, 0.41 }
M.tick(0.2, 2)
check(GussoMapDB.areasLog == nil, "no log kept of what was found")
QL.stopNav()
QL.closeDetail()
-- the mouse over an area on it: in the minimap's own tooltip, the quests there and what's left to do
f:Hide()
M.tick(0.02, 2)
M.cursor = { cx0, cy0 }
GameTooltip:SetOwner(UIParent)
GameTooltip:SetMinimapMouseover()
check(GameTooltip.shown and GameTooltip.lines[1] == "[5] Quest One" and GameTooltip.lines[2] == "- Boars slain: 3/8"
  and GameTooltip.lines[3] and GameTooltip.lines[3]:find("Click", 1, true), "the mouse over an area on it: in its tooltip, the quest and what's left to do")
GameTooltip:Hide()
-- (its edge: the same, a few px round the mouse asked too)
M.pos = { 0.6505, 0.41 }   -- (you just past quest 1's area, east of it)
M.tick(0.02, 2)
M.cursor = { cx0, cy0 }
GameTooltip:SetOwner(UIParent)
GameTooltip:SetMinimapMouseover()
check(GameTooltip.shown and GameTooltip.lines[1] == "[5] Quest One", "on the minimap, at an area's edge: its quest all the same")
M.cursor = { cx0 + 30, cy0 }
GameTooltip:SetOwner(UIParent)
GameTooltip:SetMinimapMouseover()
check(GameTooltip.lines[1] ~= "[5] Quest One", "farther off it: not")
GameTooltip:Hide()
M.pos = { 0.51, 0.41 }
M.tick(0.02, 2)
M.cursor = { cx0, cy0 }
-- (a strip's frame answering nothing, as one drawn wrong would: the middle strip's asked too)
local mid
for i = 1, MMn.count do
  local rc = MMn.strips[i].rect
  if not mid and rc[1] <= 0 and rc[1] + rc[3] >= 0 and rc[2] <= 0 and rc[2] + rc[4] >= 0 then mid = i end
end
for i = 1, MMn.count do if i ~= mid then MMn.frames[i][1].broken = true end end
M.cursor = { cx0 - 20, cy0 - 60 }
GameTooltip:SetOwner(UIParent)
GameTooltip:SetMinimapMouseover()
check(GameTooltip.lines[1] == "[5] Quest One", "its strip's frame answering nothing: the middle one's asked too")
for i = 1, MMn.count do MMn.frames[i][1].broken = nil end
GameTooltip:Hide()
-- (a frame drawn while you were elsewhere: drawn again where you are, before it's asked)
M.pos = { 0.515, 0.415 }
M.tick(0.02, 3)
local midFrame = MMn.frames[mid][1]
local before = midFrame.nones
M.cursor = { cx0, cy0 }
GameTooltip:SetOwner(UIParent)
GameTooltip:SetMinimapMouseover()
check(GameTooltip.lines[1] == "[5] Quest One" and midFrame.nones > before, "a frame drawn from elsewhere: drawn again before it's asked")
GameTooltip:Hide()
-- (the minimap's own tooltip naming the quest there itself: not twice, only the click's hint added)
do
  for i = 1, 30 do _G["GameTooltipTextLeft" .. i] = { GetText = function() return GameTooltip.lines and GameTooltip.lines[i] end } end
  function GameTooltip:GetName() return "GameTooltip" end
  M.mmGameLines = { "|cffffd100Quest One|r", "- Boars slain: 3/8" }
  M.cursor = { cx0, cy0 }
  GameTooltip:SetOwner(UIParent)
  GameTooltip:SetMinimapMouseover()
  local tl = table.concat(GameTooltip.lines, "\n")
  check(GameTooltip.shown and #GameTooltip.lines == 3 and GameTooltip.lines[3]:find("Click", 1, true) and not tl:find("[5] Quest One", 1, true),
    "the game's own tooltip names the quest: not twice, just the hint\n" .. tl)
  -- (its title and objectives one text, in its first line, an icon before it: as the game writes it)
  M.mmGameLines = { "|A:Quest-In-Progress-Icon-yellow:14:14|a |cffffd100Quest One|r\n- Boars slain: 3/8" }
  GameTooltip:SetOwner(UIParent)
  GameTooltip:SetMinimapMouseover()
  tl = table.concat(GameTooltip.lines, "\n")
  check(GameTooltip.shown and #GameTooltip.lines == 2 and GameTooltip.lines[2]:find("Click", 1, true) and not tl:find("[5] Quest One", 1, true),
    "the game's own tooltip, title and objectives in one line: not twice, just the hint\n" .. tl)
  -- (as the game writes it there: its own line breaks, |n)
  M.mmGameLines = { "|cffffd100Quest One|r|n- Boars slain: 3/8" }
  GameTooltip:SetOwner(UIParent)
  GameTooltip:SetMinimapMouseover()
  tl = table.concat(GameTooltip.lines, "\n")
  check(#GameTooltip.lines == 2 and GameTooltip.lines[2]:find("Click", 1, true), "the game's |n line breaks: not twice\n" .. tl)
  -- (its words kept from addons, secret: the game's own names the quests there, only the hint)
  local realLeft1 = _G.GameTooltipTextLeft1
  _G.GameTooltipTextLeft1 = { GetText = function() return setmetatable({}, { __secret = true }) end }
  M.mmGameLines = { "(secret)" }
  GameTooltip:SetOwner(UIParent)
  GameTooltip:SetMinimapMouseover()
  tl = table.concat(GameTooltip.lines, "\n")
  check(#GameTooltip.lines == 2 and GameTooltip.lines[2]:find("Click", 1, true), "its words secret: the game's own names them, only the hint\n" .. tl)
  _G.GameTooltipTextLeft1 = realLeft1
  M.mmGameLines = { "Somebody Else" }
  GameTooltip:SetOwner(UIParent)
  GameTooltip:SetMinimapMouseover()
  check(GameTooltip.lines[1] == "Somebody Else" and GameTooltip.lines[3] == "[5] Quest One", "something else in it: the quest added under it")
  M.mmGameLines = nil
  GameTooltip.GetName = nil
  for i = 1, 30 do _G["GameTooltipTextLeft" .. i] = nil end
  GameTooltip:Hide()
end
-- (the mouse resting over the minimap where nothing's found: nothing noted)
GussoMapDB.areasLog = nil
M.pos = { 0.8, 0.8 }
M.tick(0.02, 3)
M.cursor = { cx0 + 1, cy0 }
M.tick(0.1, 9)
check(GussoMapDB.areasLog == nil, "a rest where nothing's found: no log kept of it")
GussoMapDB.areasLog = nil
M.pos = { 0.51, 0.41 }
M.tick(0.02, 3)
M.cursor = { cx0, cy0 }
-- (where the minimap shows no tooltip of its own: ours)
M.tick(0.1, 4)
check(GameTooltip.shown and GameTooltip:GetOwner() == Minimap and GameTooltip.lines[1] == "[5] Quest One", "(where it shows none of its own: ours)")
M.pos = { 0.8, 0.8 }
M.tick(0.1, 3)
check(not GameTooltip.shown, "off the areas: gone")
M.pos = { 0.51, 0.41 }
M.cursor = { 2, 2 }
M.tick(0.1, 3)
if not f:IsShown() then GussoMap_Toggle() end
M.tick(0.02, 10)
check(#M.errors == 0, "no errors with the minimap (" .. #M.errors .. ")")

---------------------------------------------------------------------------------------------------
-- an area in any zone: the game finds the quest under a point only on the map its quest POIs are worked
-- out for (where you are, or Blizzard's map's), so it's told the map of the frame asked, the frame drawn
-- again, and told Blizzard's map's again after. You in Durotar; quests in the Barrens, in Elwynn (the
-- other continent) and in Orgrimmar
---------------------------------------------------------------------------------------------------
do
table.insert(M.log, { title = "Barrens Quest", level = 12, questID = 6 })
table.insert(M.log, { title = "Elwynn Quest", level = 8, questID = 7 })
table.insert(M.log, { title = "Orgrimmar Quest", level = 9, questID = 4 })
table.insert(M.log, { title = "Durotar Errand", level = 6, questID = 3 })
M.onMap[1413] = { { questID = 6, x = 0.75, y = 0.5 } }   -- (off the middle: a guild mate's badge there)
M.onMap[1429] = { { questID = 7, x = 0.5, y = 0.5 } }
M.blobRects[1413] = { [6] = { 0.4, 0.38, 1.0, 0.62 } }
M.blobRects[1429] = { [7] = { 0.3, 0.3, 0.7, 0.7 } }
M.boards[6] = { { "Plainstriders: 2/7", false } }
M.boards[7] = { { "Kobold Candles: 1/8", false } }
M.boards[4] = { { "Letters: 0/1", false } }
M.boards[3] = { { "Crates: 1/4", false } }
M.fire("QUEST_LOG_UPDATE")
QL.dirty = true
M.tick(0.6, 2)
M.best, M.pos = 1411, { 0.51, 0.41 }
M.poiMap, M.poiComputed = 1411, 1411
local function fitTo(m)
  local l, t, r, b = Geo.rect(m)
  View.set((l + r) / 2, (t + b) / 2, View.fitScale(l, t, r, b))
  M.tick(0.02, 3)
end
local function hover(m, x, y)
  M.at(view, viewAt(m, x, y))
  M.tick(0.05, 3)
  return GameTooltip.shown and GameTooltip.lines[1]
end
local function away()
  M.cursor = { 2, 2 }
  M.tick(0.1, 8)
end
-- another zone, the same continent
fitTo(1413)
check(onMap(Areas.frames, 1413) ~= nil, "the Barrens in view: its areas")
local sets, icons = M.poiSets, M.poiIcons or 0
check(hover(1413, 0.75, 0.45) == "[12] Barrens Quest" and GameTooltip.lines[2] == "- Plainstriders: 2/7",
  "you in Durotar, an area in the Barrens: its quest (" .. tostring(GameTooltip.lines[1]) .. ")")
check(M.poiMap == 1413 and M.poiComputed == 1413 and M.poiSets == sets + 1 and (M.poiIcons or 0) == icons,
  "the game told to work its quest POIs out for the Barrens, once (as Blizzard's map does: its icons not touched)")
M.tick(0.1, 12)
check(M.poiSets == sets + 1 and GameTooltip.shown and GameTooltip.lines[1] == "[12] Barrens Quest", "resting there: not told again")
-- (Blizzard's quest log tells it where you are again, as your quests change: told the Barrens' again)
M.poiMap, M.poiComputed = 1411, 1411
M.fire("QUEST_LOG_UPDATE")
M.tick(0.1, 4)
check(GameTooltip.shown and GameTooltip.lines[1] == "[12] Barrens Quest" and M.poiMap == 1413,
  "told back by Blizzard's quest log: the Barrens' again, the quest still there")
away()
check(M.poiMap == 1411 and M.poiComputed == 1411 and M.poiIcons == icons + 1, "the mouse gone a while: where you are again (its icons too)")
local restored = M.poiSets
M.tick(0.1, 10)
check(M.poiSets == restored, "and left so")
-- where you are: as it is, not told
fitTo(1411)
check(hover(1411, 0.42, 0.33) == "[5] Quest One" and M.poiSets == restored, "an area where you are: asked as it is")
away()
-- the other continent; a click there, its page and the arrow to it
fitTo(1429)
check(hover(1429, 0.5, 0.5) == "[8] Elwynn Quest" and M.poiMap == 1429, "the other continent: its quest (" .. tostring(GameTooltip.lines[1]) .. ")")
QL.closeDetail()
QL.nav, M.waypoint = nil, nil
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
M.tick(0.02, 30)
check(QL.detail == 7 and QL.dpage.shown and QL.nav and QL.nav.id == 7, "a click on it: its page, and the arrow to it")
QL.stopNav()
QL.closeDetail()
-- Blizzard's map open (on the Barrens): its map's again after
away()
fitTo(1429)
WorldMapFrame = { shown = true, IsShown = function(self) return self.shown end, GetMapID = function() return 1413 end }
check(hover(1429, 0.55, 0.5) == "[8] Elwynn Quest" and M.poiMap == 1429, "(Blizzard's map open)")
away()
check(M.poiMap == 1413, "Blizzard's map open: its map's again after")
WorldMapFrame = nil
-- the map closed: where you are again at once
check(hover(1429, 0.5, 0.5) == "[8] Elwynn Quest" and M.poiMap == 1429, "(over Elwynn's area again)")
f:Hide()
check(M.poiMap == 1411, "the map closed: where you are again, at once")
M.cursor = { 2, 2 }
GussoMap_Toggle()
M.tick(0.02, 5)
-- a city and its zone: Orgrimmar's own area, and Durotar's in Orgrimmar
fitTo(1411)
check(hover(1454, 0.2, 0.2) == "[9] Orgrimmar Quest" and M.poiMap == 1454, "Orgrimmar's area: its quest (" .. tostring(GameTooltip.lines[1]) .. ")")
check(hover(1411, 0.3, 0.05) == "[6] Durotar Errand" and M.poiMap == 1411, "Durotar's area in Orgrimmar: its quest (" .. tostring(GameTooltip.lines[1]) .. ")")
away()
-- the game's word that its quest POIs changed, as it was told to: not taken for your quests changing
fitTo(1413)
M.poiEcho = true
local ver = Areas.version
check(hover(1413, 0.75, 0.45) == "[12] Barrens Quest" and Areas.version == ver, "the game's word as it's told: no more than that")
M.poiEcho = false
away()
-- Just one: the one followed, in another zone
GussoMapAPI.Set("questAreas", "one")
M.stQuest = 6
M.tick(0.05, 3)
check(onMap(Areas.bright, 1413) ~= nil and hover(1413, 0.75, 0.45) == "[12] Barrens Quest", "Just one: the one followed, in another zone")
GussoMapAPI.Set("questAreas", "all")
M.stQuest = nil
away()
-- (the game told back at once, Blizzard's quest log told they changed: the quest whose place is nearest)
M.poiRevert = 1411
check(hover(1413, 0.755, 0.5) == "[12] Barrens Quest", "the game told back at once: the quest with a place nearest (" .. tostring(GameTooltip.lines[1]) .. ")")
sets = M.poiSets
M.tick(0.1, 10)
check(M.poiSets <= sets + 1, "and not told again and again (" .. (M.poiSets - sets) .. ")")
check(hover(1413, 0.45, 0.6) ~= "[12] Barrens Quest", "far from its places: not")
M.poiRevert = nil
away()
-- (a game that never answers: asked at its quests' own places, none: the quest with a place nearest. As
-- it's told, not yet: it might not have worked them out yet, asked again next time)
Areas.ok = {}
M.poiDead = true
fitTo(1429)
local function rest(m, x, y)
  hover(m, x, y)
  M.tick(0.1, 4)
  return GameTooltip.shown and GameTooltip.lines[1]
end
check(hover(1429, 0.505, 0.5) ~= "[8] Elwynn Quest" and Areas.ok[1429] == nil, "(just told: not known yet, nothing guessed)")
M.tick(0.1, 4)
check(GameTooltip.shown and GameTooltip.lines[1] == "[8] Elwynn Quest" and Areas.ok[1429] == false,
  "the game never answering: the quest with a place nearest")
check(rest(1429, 0.66, 0.66) ~= "[8] Elwynn Quest", "far from its places: not")
M.poiDead = nil
check(rest(1429, 0.62, 0.62) == "[8] Elwynn Quest" and Areas.ok[1429] == true, "answering again: its own answer")
away()
-- (a game that works them out a moment after it's told: asked again next time, found then)
M.poiLag = true
fitTo(1413)
hover(1413, 0.75, 0.45)
M.tick(0.1, 4)
check(GameTooltip.shown and GameTooltip.lines[1] == "[12] Barrens Quest" and M.poiComputed == 1413, "a game a moment late: found the next time")
M.poiLag = nil
away()
-- (resting over a city and its zone, both drawn, nothing under the mouse: the game not told back and
-- forth; sweeping over it, told at most so often; an area there found all the same)
local ol, ot, orr, ob = Geo.rect(1454)
View.set((ol + orr) / 2, (ot + ob) / 2, View.fitScale(ol, ot, orr, ob))
M.tick(0.02, 3)
check(onMap(Areas.frames, 1454) and onMap(Areas.frames, 1411), "(Orgrimmar and Durotar drawn)")
hover(1454, 0.6, 0.95)
local s0 = M.poiSets
M.tick(0.1, 15)
check(M.poiSets - s0 <= 1 and not GameTooltip.shown, "resting over a city, nothing there: not told back and forth (" .. (M.poiSets - s0) .. ")")
s0 = M.poiSets
for k = 1, 30 do
  M.at(view, viewAt(1454, 0.03 * k, 0.95))
  M.tick(0.034, 1)
end
check(M.poiSets - s0 <= 13, "sweeping over it: told at most so often (" .. (M.poiSets - s0) .. ")")
check(rest(1454, 0.2, 0.2) == "[9] Orgrimmar Quest", "and an area there found all the same")
away()
-- the minimap: you in Durotar by the Barrens; an area of the Barrens' on it
M.pos = { 0.01, 0.923 }
M.tick(0.3, 3)
local barr
for j, sl in ipairs(MMn.slots) do if sl.map == 1413 then barr = j end end
check(barr and MMn.used >= 2, "on the minimap, the Barrens' areas by you too")
M.poiMap, M.poiComputed = 1411, 1411
M.cursor = { cx0 - 60, cy0 }
GameTooltip:SetOwner(UIParent)
GameTooltip:SetMinimapMouseover()
check(GameTooltip.shown and GameTooltip.lines[1] == "[12] Barrens Quest" and M.poiMap == 1413,
  "an area of the Barrens' on the minimap: its quest (" .. tostring(GameTooltip.lines[1]) .. ")")
GameTooltip:Hide()
away()
check(M.poiMap == 1411, "then where you are again")
check(GussoMapDB.areasDiag == nil, "no record of it kept")
-- a quest listed on two zones' maps at one place, where they reach over each other: drawn on the one
-- whose land it's on whichever is in view (not the first in the zones' order: then drawn on the one
-- or the other as the map moves, and asked of the wrong one); found at every zoom, in and out, wheeled
-- there with the mouse on it. You in Elwynn: neither's map the game's quest POIs are for
local realInfoAt = C_Map.GetMapInfoAtPosition
C_Map.GetMapInfoAtPosition = function(id, x, y)
  if id == 1414 and M.landOf then
    local r = M.maps[1414].rect
    local m = M.landOf(r[1] + x * (r[2] - r[1]), r[3] + y * (r[4] - r[3]))
    if m then return C_Map.GetMapInfo(m) end
  end
  return realInfoAt(id, x, y)
end
M.landOf = function(u, v) if u >= 0.32 and u <= 0.3305 and v >= 0.5 and v <= 0.6 then return 1413 end end
table.insert(M.log, { title = "Border Quest", level = 13, questID = 8 })
M.boards[8] = { { "Kodo Bones: 3/10", false } }
table.insert(M.onMap[1411], { questID = 8, x = 0.0, y = (0.55 - 0.45) / 0.13 })
M.onMap[1413][#M.onMap[1413] + 1] = { questID = 8, x = 1.0, y = (0.55 - 0.45) / 0.3 }
M.blobRects[1413][8] = { 0.96, 0.30, 1.0, 0.37 }
M.blobRects[1411][8] = { 0.0, 0.74, 0.03, 0.80 }
M.fire("QUEST_LOG_UPDATE")
M.best = 1429
M.poiMap, M.poiComputed = 1429, 1429
local bwx, bwy = Geo.toWorld(1413, 0.985, 0.335)
local function zoomAt(z)
  View.set(bwx, bwy, View.fitWorld() * z)
  M.tick(0.02, 3)
end
zoomAt(4)
check(onMap(Areas.frames, 1411) and onMap(Areas.frames, 1413), "(Durotar and the Barrens in view)")
check(onMap(Areas.frames, 1413).blobs[8] and not onMap(Areas.frames, 1411).blobs[8],
  "a quest on two maps at one place: drawn on the one whose land it's on, not the first in order")
local fails = {}
for _, z in ipairs({ 2.2, 3, 4, 6, 9, 14, 20, 30, 45, 60 }) do
  away()
  zoomAt(z)
  M.at(view, View.toView(bwx, bwy))
  M.tick(0.05, 3)
  if not (GameTooltip.shown and GameTooltip.lines[1] == "[13] Border Quest") then fails[#fails + 1] = z end
end
check(#fails == 0, "its area found at every zoom, in and out (not at: " .. table.concat(fails, ", ") .. ")")
-- (the mouse on it, the wheel turned in and out: found after every step, as the map comes to rest)
away()
zoomAt(5)
M.at(view, View.toView(bwx, bwy))
M.tick(0.05, 3)
fails = {}
for k, d in ipairs({ 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1, -1, -1, -1, -1, 1, 1 }) do
  view.scripts.OnMouseWheel(view, d)
  M.tick(0.03, 25)
  if not (GameTooltip.shown and GameTooltip.lines[1] == "[13] Border Quest") then fails[#fails + 1] = ("%d:%.1f"):format(k, View.zoom()) end
end
check(#fails == 0, "the wheel turned in and out over it: found after every step (not at: " .. table.concat(fails, ", ") .. ")")
-- (and the same, Blizzard's quest log telling the game where you are between the steps)
fails = {}
for k, d in ipairs({ 1, 1, -1, -1, -1, 1 }) do
  M.poiMap, M.poiComputed = 1429, 1429
  M.fire("QUEST_LOG_UPDATE")
  view.scripts.OnMouseWheel(view, d)
  M.tick(0.03, 25)
  if not (GameTooltip.shown and GameTooltip.lines[1] == "[13] Border Quest") then fails[#fails + 1] = ("%d:%.1f"):format(k, View.zoom()) end
end
check(#fails == 0, "told where you are between the steps: found all the same (not at: " .. table.concat(fails, ", ") .. ")")
away()
-- an area reaching over its zone's edge, into land the game says is the next zone's (Durotar's, there):
-- the frame of the zone whose quest has a place near asked too
M.landOf = function(u, v) if u >= 0.325 and u <= 0.33 and v >= 0.56 and v <= 0.64 then return 1411 end end
M.fire("QUEST_LOG_UPDATE")
local qEdge = icon("QuestieFrame9", 6, "monster", 97.5, 46)
qEdge.UiMapID = 1413
modules.QuestieMap.questIdFrames[6] = { QuestieFrame9 = "QuestieFrame9" }
M.poiMap, M.poiComputed = 1429, 1429
local cwx, cwy = Geo.toWorld(1413, 0.98, 0.47)
View.set(cwx, cwy, View.fitWorld() * 14)
M.tick(0.02, 3)
local cvx, cvy = View.toView(cwx, cwy)
M.at(view, cvx, cvy)
M.tick(0.05, 3)
check(GameTooltip.shown and GameTooltip.lines[1] == "[12] Barrens Quest" and M.poiMap == 1413,
  "an area over its zone's edge, on the next zone's land: found (" .. tostring(GameTooltip.lines[1]) .. ")")
local s1 = M.poiSets
M.at(view, cvx + 3, cvy)
M.tick(0.05, 3)
check(GameTooltip.lines[1] == "[12] Barrens Quest" and M.poiSets == s1, "moved on it, the game's quest POIs the Barrens' already: not told again")
-- (resting by a quest's place where the game finds nothing: nothing noted)
GussoMapDB.areasMapLog = nil
M.poiDead = true
M.at(view, cvx - 6, cvy)
M.tick(0.1, 10)
check(GussoMapDB.areasMapLog == nil, "a rest by a quest's place, nothing found: no log kept of it")
M.poiDead = nil
away()
modules.QuestieMap.questIdFrames[6] = nil
M.landOf = nil
C_Map.GetMapInfoAtPosition = realInfoAt
table.remove(M.log)
table.remove(M.onMap[1411])
M.blobRects[1411][8] = nil
M.best = 1411
M.poiMap, M.poiComputed = 1411, 1411

end

-- (back as they were)
for _ = 1, 4 do table.remove(M.log) end
M.onMap[1413], M.onMap[1429], M.blobRects[1413], M.blobRects[1429] = nil, nil, nil, nil
M.pos = { 0.51, 0.41 }
M.fire("QUEST_LOG_UPDATE")
QL.dirty = true
M.tick(0.6, 2)
check(#M.errors == 0, "no errors in any zone (" .. #M.errors .. ")")

---------------------------------------------------------------------------------------------------
-- a quest just picked up: tracked at once; the map opened soon after opens on it (its page, where to go
-- and where to hand it in: a grey ? there while the page is open)
---------------------------------------------------------------------------------------------------
;(function()
  local QL = ns.QuestList
  local wasOpen = ns.UI.frame:IsShown()
  local savedLog = M.log
  QUESTS[20] = { name = "Fresh Start", zoneOrSort = 14, questLevel = 7, finishedBy = { { 100 } } }
  M.log = { { title = "Durotar", isHeader = true }, { title = "Quest One", level = 5, questID = 1 },
    { title = "Fresh Start", level = 7, questID = 20 } }
  M.best, M.pos, M.instance = 1411, { 0.5, 0.5 }, false
  M.fire("QUEST_ACCEPTED", 20)
  check(M.watched[20] ~= nil, "a quest picked up: tracked at once")
  check(QL.nav and QL.nav.id == 20 and QL.nav.game and M.stQuest == 20,
    "and navigated to, as with Navigate (nothing of it placed yet: the game's own arrow to it)")
  M.log[#M.log + 1] = { title = "Second Wind", level = 7, questID = 21 }
  M.fire("QUEST_ACCEPTED", 4, 21)
  check(M.watched[21] ~= nil and QL.nav.id == 21 and M.stQuest == 21,
    "the event with its place in the log first (older clients): tracked and navigated to all the same")
  M.fire("QUEST_ACCEPTED", 22)
  check(M.watched[22] == nil and QL.nav.id == 21, "not in the log yet as the game says so: not yet")
  M.log[#M.log + 1] = { title = "Late Arrival", level = 7, questID = 22 }
  M.fire("QUEST_LOG_UPDATE")
  check(M.watched[22] ~= nil and QL.nav.id == 22 and M.stQuest == 22, "there with the log's next change: tracked, navigated to")
  GussoMapAPI.Set("questAutoNav", false)
  M.fire("QUEST_ACCEPTED", 20)
  check(QL.nav.id == 22 and M.stQuest == 22, "navigating to them off: the navigation as it was")
  GussoMapAPI.Set("questAutoNav", true)
  ns.Locate.running = true
  M.fire("QUEST_ACCEPTED", 20)
  ns.Locate.running = false
  check(QL.nav.id == 22, "while you're being found in a dungeon (the game's arrow in use): not navigated to")
  Constants = { QuestWatchConsts = { MAX_QUEST_WATCHES = 25 } }
  C_QuestLog.GetNumQuestWatches = function() return 25 end
  M.log[#M.log + 1] = { title = "One Too Many", level = 7, questID = 23 }
  local chat = #M.chat
  M.fire("QUEST_ACCEPTED", 23)
  local said = M.chat[chat + 1] or ""
  check(M.watched[23] == nil and said:find("One Too Many", 1, true) and said:find("25", 1, true),
    "the game tracking all it can: not tracked, said so: " .. said)
  C_QuestLog.GetNumQuestWatches, Constants = nil, nil
  GussoMapAPI.Set("questAutoTrack", false)
  M.fire("QUEST_ACCEPTED", 23)
  check(M.watched[23] == nil, "the setting off: not tracked")
  GussoMapAPI.Set("questAutoTrack", true)

  -- the map opened 5 s after: on it
  if ns.UI.frame:IsShown() then GussoMap_Toggle() end
  QL.closeDetail()
  M.fire("QUEST_ACCEPTED", 20)
  M.now = M.now + 5
  GussoMap_Toggle()
  M.tick(0.05, 3)
  check(QL.detail == 20 and QL.dpage.shown and ns.UI.panel:IsShown(), "opened 5 s after picking it up: its page")
  M.tick(0.05, 40)
  local tm = setAt("questTurnIn")
  local gx, gy = ns.Geo.toWorld(1411, 0.515, 0.416)
  local it = tm.items[1]
  check(#tm.items == 1 and near(it.wx, gx) and near(it.wy, gy) and it.tex == "Interface\\GossipFrame\\IncompleteQuestIcon",
    "where it's handed in (its taker, Questie's): a grey ? there")
  check(#tm.active == 1, "the map on it, nothing else known of the quest: in view")
  local line
  for _, rw in ipairs(QL.drows) do
    if rw.shown and type(rw.text.text) == "string" and rw.text.text:find("Turn in to: Innkeeper Grosk", 1, true) then line = rw end
  end
  check(line and line.place and near(line.place.wx, gx), "its page: who takes it, and where")
  ns.View.glide(gx + 300, gy + 300, ns.View.fitWorld() * 6)
  M.tick(0.05, 40)
  check(#tm.active == 0, "the map elsewhere: out of view")
  line.scripts.OnClick(line, "LeftButton")
  M.tick(0.05, 40)
  check(#tm.active == 1, "a click on that line: the map there")
  GameTooltip:SetOwner(view)
  tm.tip(tm, { it }, GameTooltip)
  local lines = table.concat(GameTooltip.lines, " | ")
  check(lines:find("Fresh Start", 1, true) and lines:find("Turn in here: Innkeeper Grosk", 1, true), "its tooltip: the quest, who takes it: " .. lines)
  QL.closeDetail()
  M.tick(0.6, 2)
  check(#tm.items == 0, "the page closed: gone")
  GussoMap_Toggle()
  GussoMap_Toggle()
  M.tick(0.05, 3)
  check(QL.detail == nil, "opened again: as ever (once only)")
  -- too late, the setting off, dropped since: as ever
  GussoMap_Toggle()
  M.fire("QUEST_ACCEPTED", 20)
  M.now = M.now + 25
  GussoMap_Toggle()
  M.tick(0.05, 3)
  check(QL.detail == nil, "opened 25 s after: as ever")
  GussoMap_Toggle()
  GussoMapAPI.Set("questOpenTaken", false)
  M.fire("QUEST_ACCEPTED", 20)
  GussoMap_Toggle()
  M.tick(0.05, 3)
  check(QL.detail == nil, "the setting off: as ever")
  GussoMapAPI.Set("questOpenTaken", true)
  GussoMap_Toggle()
  M.fire("QUEST_ACCEPTED", 22)
  table.remove(M.log)
  table.remove(M.log)
  M.fire("QUEST_LOG_UPDATE")
  GussoMap_Toggle()
  M.tick(0.05, 3)
  check(QL.detail == nil and #M.errors == 0, "dropped since: nothing, no error")
  -- done: no grey ? (Questie's ?, or the game's, there)
  M.complete[20] = true
  QL.open(QL.byId(20) or { id = 20 })
  M.tick(0.6, 2)
  check(QL.detail == 20 and #tm.items == 0, "done: no grey ?")
  M.complete[20] = nil
  QL.closeDetail()
  QL.stopNav()
  M.log, QUESTS[20] = savedLog, nil
  for id = 20, 23 do M.watched[id] = nil end
  M.fire("QUEST_LOG_UPDATE")
  if ns.UI.frame:IsShown() ~= wasOpen then GussoMap_Toggle() end
  ns.View.fitMap(1411)
  M.tick(0.6, 2)
  check(#M.errors == 0, "no errors (" .. #M.errors .. ")")
end)()

---------------------------------------------------------------------------------------------------
-- gathering routes: the pick of what GatherMate2 has in the zone, a loop through all those picked (the
-- nearest each time, mended where it doubles back), on the map and on the minimap round you
---------------------------------------------------------------------------------------------------
;(function()
  local Rt, GM = ns.Routes, M.GM
  M.best, M.pos, M.instance = 1411, { 0.5, 0.5 }, false
  M.cvars.rotateMinimap = "0"
  -- (twelve iron veins round you, 150 yards off, in no order)
  GM.names.Mining[203] = "Iron Deposit"
  GM.nodeTextures.Mining[203] = "Interface\\AddOns\\GatherMate2\\Artwork\\Mining\\iron"
  local W, H = ns.Geo.W * 0.04, ns.Geo.H * 0.13
  local rw = 1.5
  for _, k in ipairs({ 0, 7, 3, 10, 5, 1, 8, 11, 2, 6, 9, 4 }) do
    local a = k * math.pi / 6
    GM:AddNode(1411, 0.5 + rw * math.cos(a) / W, 0.5 + rw * math.sin(a) / H, "Mining", 203)
  end
  ns.View.fitMap(1411)
  M.tick(0.05, 40)
  local got
  local realMenu = ns.Places.menu
  ns.Places.menu = function(_, _, e) got = e end
  Rt.menu()
  local iron
  for _, e in ipairs(got or {}) do
    if e.text:find("Iron Deposit", 1, true) then iron = e end
  end
  check(got and got[1].text:find("Durotar", 1, true) and iron and iron.text:find("12", 1, true) and iron.fn,
    "the pick: the zone's kinds and nodes from GatherMate2, how many of each")
  iron.fn()
  local loop = Rt.loops[1411]
  local db = GussoMapDB
  check(db.gatherRoutes and db.gatherRoutes[1411] and db.gatherRoutes[1411]["Mining:203"] and loop and #loop.order == 12,
    "picked: kept for the zone, a loop through the twelve")
  local again
  for _, e in ipairs(got) do
    if e.text:find("Iron Deposit", 1, true) then again = e end
  end
  check(again and again.text:find("Check", 1, true), "the menu again, the pick ticked")
  for _ = 1, 40 do M.tick(0.02, 1) end
  local len = 0
  for k = 1, 12 do
    local a, b = loop.pts[loop.order[k]], loop.pts[loop.order[k % 12 + 1]]
    len = len + math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2)
  end
  local best = 12 * 2 * rw * math.sin(math.pi / 12)
  check(loop.done and math.abs(len - best) < 0.01 * best, ("mended: the round itself (%.3f, best %.3f)"):format(len, best))
  local seen = {}
  for _, i in ipairs(loop.order) do seen[i] = true end
  local all = 0
  for _ in pairs(seen) do all = all + 1 end
  check(all == 12 and Rt.lines.n == 24 and #Rt.set.items == 12, "each vein once; on the map: its legs and their icons")
  -- (on the minimap: the legs round you, cut to its circle - 200 yards across from the middle)
  local radius = M.viewRadius
  M.viewRadius = 200
  M.now = M.now + 1
  M.tick(0.06, 2)
  local MMr = Rt.mini
  local inside, n = true, MMr.n
  for i = 1, n do
    local l = MMr.lines[i]
    for _, p in ipairs({ l.from, l.to }) do
      if math.sqrt(p[1] ^ 2 + p[2] ^ 2) > 99 - 2 + 0.01 then inside = false end
    end
  end
  check(n >= 12 and inside and MMr.lines[1].shown, "on the minimap: its legs round you, none past its circle (" .. n .. ")")
  local x0, y0 = MMr.lines[1].from[1], MMr.lines[1].from[2]
  M.cvars.rotateMinimap, M.facing = "1", math.pi / 2
  M.now = M.now + 1
  M.tick(0.06, 2)
  local x1, y1 = MMr.lines[1].from[1], MMr.lines[1].from[2]
  check(math.abs(math.sqrt(x0 * x0 + y0 * y0) - math.sqrt(x1 * x1 + y1 * y1)) < 0.5 and math.abs(x0 - x1) + math.abs(y0 - y1) > 1,
    "the minimap turning: the loop turns with it")
  M.cvars.rotateMinimap = "0"
  GussoMapAPI.Set("gatherRouteMini", false)
  M.now = M.now + 1
  M.tick(0.06, 2)
  check(MMr.n == 0, "the setting off: none on the minimap")
  GussoMapAPI.Set("gatherRouteMini", true)
  -- (a vein found since: the loop made anew as the map opens)
  GM:AddNode(1411, 0.5, 0.5 + 2 * rw / H, "Mining", 203)
  Rt.refresh()
  check(#Rt.loops[1411].order == 13, "GatherMate2 has one more: the loop through it too")
  for _, e in ipairs(got) do
    if e.text:find("Iron Deposit", 1, true) then iron = e end
  end
  Rt.menu()
  for _, e in ipairs(got) do
    if e.text:find("Iron Deposit", 1, true) then iron = e end
  end
  iron.fn()
  M.now = M.now + 1
  M.tick(0.06, 2)
  check(not Rt.loops[1411] and Rt.lines.n == 0 and #Rt.set.items == 0 and MMr.n == 0 and not db.gatherRoutes[1411],
    "picked again: put back - the loop gone from the map and the minimap")
  ns.Places.menu = realMenu
  M.viewRadius = radius
  check(#M.errors == 0, "no errors (" .. #M.errors .. ")")
end)()

---------------------------------------------------------------------------------------------------
-- up close: the minimap's tiles; and nothing broke
---------------------------------------------------------------------------------------------------
for _ = 1, 14 do view.scripts.OnMouseWheel(view, 1) M.tick(0.02, 5) end
M.tick(0.02, 30)
check(ns.View.zoom() > 20, ("zoomed far in: %.1f"):format(ns.View.zoom()))
check(#M.errors == 0, "no errors at all (" .. #M.errors .. ")")
print(("%d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
