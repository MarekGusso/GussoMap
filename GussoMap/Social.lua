-- Gusso Map: your guild and friends on the map. Everyone online gets a badge on the zone the guild
-- roster or friends list says they're in; those who share where they are (with Gusso Map or OpenMap:
-- the same messages, OpenMap's "OpenMapLoc", MIT) a dot in their class colour where they stand.
-- Sharing your own place (a setting, on until you turn it off) sends it to your guild and to your
-- friends who use one of them: every 10 seconds while you move, each minute while you stand, never
-- from a dungeon, raid or battleground. It runs whether the map is open or not (a light timer).

local _, ns = ...
local Geo, V, UI, Marks = ns.Geo, ns.V, ns.UI, ns.Marks
local plain, call = ns.plain, ns.call
local MEDIA = ns.MEDIA

for k, v in pairs({ guild = true, friends = true, share = true }) do ns.DEFAULTS[k] = v end

local S = { roster = {}, friends = {}, known = {}, live = {}, last = { at = -math.huge } }
ns.Social = S
local PREFIX = "OpenMapLoc"
local TICK = 2                        -- seconds between looks at where you are
local SEND_EVERY, STILL_EVERY = 10, 60
local GONE_AFTER = 150                -- seconds without word: their dot goes
local MOVED = 0.002
local SEND_GAP = 0.5
local LIST_MAX = 25

local function realm()
  if not S.realm then
    local r = plain(call(GetNormalizedRealmName))
    if type(r) ~= "string" or r == "" then r = (plain(call(GetRealmName)) or ""):gsub("[%s%-]", "") end
    if r == "" then return "" end
    S.realm = r
  end
  return S.realm
end

local function full(name, rlm)
  name = plain(name)
  if type(name) ~= "string" or name == "" then return end
  if name:find("-", 1, true) then return name end
  rlm = plain(rlm)
  if type(rlm) == "string" and rlm ~= "" then return name .. "-" .. rlm:gsub("[%s%-]", "") end
  return name .. "-" .. realm()
end

local function shown(f) return f:match("^[^%-]+") or f end

-- the names a unit goes by in the guild roster and the chat (without the realm): its name, "name"; and
-- in Forever, where every character has a surname too and the two are unique in the whole region (the
-- roster and the chat say "Gusso Firstborn-Realm", UnitName gives "Gusso", "Firstborn"), "full"
local function namesOf(unit, into)
  local name, second = call(UnitName, unit)
  name, second = plain(name), plain(second)
  into = into or {}
  if type(name) ~= "string" or name == "" then return into end
  into[name] = "name"
  if type(second) == "string" and second ~= "" then
    local c = type(Constants) == "table" and Constants.CharacterNameSeparatorConsts
    local sep = type(c) == "table" and c.CHARACTERNAME_SURNAME_SEPARATOR
    into[name .. " " .. second] = "full"
    if type(sep) == "string" then into[name .. sep .. second] = "full" end
  end
  return into
end

-- you (your own messages come back to you from the guild; you're on its roster): by your name and
-- surname whatever the realm, by your name alone on your realm
local function isMe(f)
  if type(f) ~= "string" then return false end
  local how = namesOf("player")[shown(f)]
  if how == "full" then return true end
  return how == "name" and (f:match("%-(.+)$") or realm()):gsub("[%s%-']", ""):lower() == realm():gsub("[%s%-']", ""):lower()
end

local function classColor(class)
  local c = type(class) == "string" and ((C_ClassColor and call(C_ClassColor.GetClassColor, class)) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
  if c then return c.r, c.g, c.b end
  return 0.85, 0.85, 0.85
end

local classByName
local function classFile(name)
  if type(name) ~= "string" then return end
  if not classByName then
    classByName = {}
    for file, n in pairs(LOCALIZED_CLASS_NAMES_MALE or {}) do classByName[n] = file end
    for file, n in pairs(LOCALIZED_CLASS_NAMES_FEMALE or {}) do classByName[n] = file end
  end
  return classByName[name]
end

---------------------------------------------------------------------------------------------------
-- sending: one message every SEND_GAP, the newest for each place it goes
---------------------------------------------------------------------------------------------------
local outbox, order = {}, {}
local sender = CreateFrame("Frame")
sender:Hide()
local wait = 0
sender:SetScript("OnUpdate", function(self, dt)
  wait = wait - dt
  if wait > 0 then return end
  local key = table.remove(order, 1)
  if not key then
    self:Hide()
    return
  end
  local m = outbox[key]
  outbox[key] = nil
  wait = SEND_GAP
  local db = ns.db()
  if m.text:sub(1, 2) == "L1" and not (db and db.share) then return end
  if m.bn then
    if BNSendGameData then pcall(BNSendGameData, m.bn, PREFIX, m.text) end
  elseif C_ChatInfo and C_ChatInfo.SendAddonMessage then
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, m.text, m.channel, m.target)
  end
end)

local function send(key, text, channel, target, bn)
  if not outbox[key] then order[#order + 1] = key end
  outbox[key] = { text = text, channel = channel, target = target, bn = bn }
  sender:Show()
end

local function toFriend(f, text)
  local how = S.friends[f]
  if not how then return end
  if how.bn then send(f, text, nil, nil, how.bn) else send(f, text, "WHISPER", how.whisper) end
end

-- to your guild, and each friend online who uses it (not one who has it from the guild already)
local function broadcast(text)
  local guild = plain(call(IsInGuild))
  if guild then send("GUILD", text, "GUILD") end
  for f in pairs(S.known) do
    if S.friends[f] and not (guild and S.roster[f] and S.roster[f].guild) then toFriend(f, text) end
  end
end

-- where you are: a zone's map and x, y on it; nothing in an instance
local function here()
  if plain(call(IsInInstance)) then return end
  local best = plain(call(C_Map.GetBestMapForUnit, "player"))
  if type(best) ~= "number" or not Geo.rect(best) then return end
  local _, _, _, x, y = Geo.unit("player")
  if not x or (x <= 0 and y <= 0) then return end
  return best, x, y
end

function S.tick()
  local db = ns.db()
  if not db then return end
  local last = S.last
  local m, x, y
  if db.share then m, x, y = here() end
  if not m then
    if S.sharing then
      S.sharing = false
      last.at, last.text = -math.huge, nil
      broadcast("L0")
    end
    return
  end
  local moved = m ~= last.map or math.abs(x - last.x) > MOVED or math.abs(y - last.y) > MOVED
  if GetTime() - last.at < (moved and SEND_EVERY or STILL_EVERY) then return end
  local _, class = UnitClass("player")
  class = plain(class)
  last.map, last.x, last.y, last.at = m, x, y, GetTime()
  last.text = ("L1\t%d\t%.4f\t%.4f\t%s\t%d"):format(m, x, y, type(class) == "string" and class or "", tonumber(plain(UnitLevel("player"))) or 0)
  S.sharing = true
  broadcast(last.text)
end

---------------------------------------------------------------------------------------------------
-- who's online: the guild roster, the friends list, Battle.net friends in this game and faction
---------------------------------------------------------------------------------------------------
local function scanGuild()
  if not (plain(call(IsInGuild)) and GetGuildRosterInfo) then return end
  for i = 1, tonumber(plain(call(GetNumGuildMembers))) or 0 do
    local name, _, _, level, _, area, _, _, online, _, class = GetGuildRosterInfo(i)
    local f = plain(online) and full(name)
    if f and not isMe(f) then
      S.roster[f] = { name = shown(f), class = plain(class), level = tonumber(plain(level)), area = plain(area), guild = true }
    end
  end
end

local function friend(f, level, area, className, how)
  if not f or isMe(f) then return end
  local r = S.roster[f] or { name = shown(f), level = tonumber(plain(level)), area = plain(area), class = classFile(plain(className)) }
  r.friend = true
  S.roster[f] = r
  if how.bn or not S.friends[f] then S.friends[f] = how end
end

local function scanFriends()
  if not (C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex) then return end
  for i = 1, tonumber(plain(call(C_FriendList.GetNumFriends))) or 0 do
    local fi = call(C_FriendList.GetFriendInfoByIndex, i)
    if type(fi) == "table" and plain(fi.connected) then
      friend(full(fi.name), fi.level, fi.area, fi.className, { whisper = plain(fi.name) })
    end
  end
end

local function sameFaction(g)
  local mine = plain(call(UnitFactionGroup, "player"))
  return type(mine) == "string" and mine ~= "" and plain(g.factionName) == mine
end

local function scanBattleNet()
  if not (BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo) then return end
  for i = 1, tonumber(plain(call(BNGetNumFriends))) or 0 do
    local a = call(C_BattleNet.GetFriendAccountInfo, i)
    local g = type(a) == "table" and a.gameAccountInfo
    if type(g) == "table" and plain(g.isOnline) and g.clientProgram == (BNET_CLIENT_WOW or "WoW")
      and (not WOW_PROJECT_ID or g.wowProjectID == WOW_PROJECT_ID) and sameFaction(g) then
      friend(full(g.characterName, g.realmName), g.characterLevel, g.areaName, g.className, { bn = g.gameAccountID })
    end
  end
end

function S.scan()
  local before = {}
  for f in pairs(S.friends) do before[f] = true end
  S.roster, S.friends = {}, {}
  for _, fn in ipairs({ scanGuild, scanFriends, scanBattleNet }) do
    local ok, err = pcall(fn)
    if not ok then geterrorhandler()(err) end
  end
  -- a friend just online: hello, to learn whether they share their place too (they learn you do)
  for f in pairs(S.friends) do
    if not before[f] then toFriend(f, "H1") end
  end
  S.dirty = true
end

local scanning = false
local function queueScan()
  if scanning then return end
  scanning = true
  C_Timer.After((UI.frame and UI.frame:IsShown()) and 1 or 20, function()
    scanning = false
    S.scan()
  end)
end

local function askRosters()
  if plain(call(IsInGuild)) then
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) elseif GuildRoster then pcall(GuildRoster) end
  end
  if C_FriendList and C_FriendList.ShowFriends then pcall(C_FriendList.ShowFriends) end
end

---------------------------------------------------------------------------------------------------
-- hearing
---------------------------------------------------------------------------------------------------
local function heard(f, text, guild)
  local kind, m, x, y, class, level = strsplit("\t", text, 6)
  if S.friends[f] then S.known[f] = true end
  if kind == "H1" or kind == "H2" then
    local db = ns.db()
    if kind == "H1" and S.friends[f] then toFriend(f, (S.sharing and db and db.share and S.last.text) or "H2") end
    return
  end
  if not guild and not S.friends[f] then return end   -- (a whisper only from a friend)
  if kind == "L0" then
    if S.live[f] then
      S.live[f] = nil
      S.dirty = true
    end
  elseif kind == "L1" then
    m, x, y = tonumber(m), tonumber(x), tonumber(y)
    if not (m and x and y) or x < 0 or x > 1 or y < 0 or y > 1 or not Geo.rect(m) then return end
    S.live[f] = { map = m, x = x, y = y, class = class and class:match("^%u+$"), level = tonumber(level),
      guild = guild or (S.roster[f] and S.roster[f].guild) or false, at = GetTime() }
    S.dirty = true
  end
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
  if event == "CHAT_MSG_ADDON" then
    local prefix, text, channel, from = a1, a2, a3, a4
    if prefix ~= PREFIX or ns.isSecret(text) or ns.isSecret(from) or type(text) ~= "string" then return end
    if channel ~= "GUILD" and channel ~= "WHISPER" then return end
    local f = full(from)
    if not f or isMe(f) then return end
    heard(f, text, channel == "GUILD")
  elseif event == "BN_CHAT_MSG_ADDON" then
    local prefix, text, id = a1, a2, a4
    if prefix ~= PREFIX or ns.isSecret(text) or type(text) ~= "string" or type(id) ~= "number" then return end
    local g = C_BattleNet and C_BattleNet.GetGameAccountInfoByID and call(C_BattleNet.GetGameAccountInfoByID, id)
    local f = type(g) == "table" and full(g.characterName, g.realmName)
    if not f or isMe(f) or not sameFaction(g) then return end
    S.friends[f] = S.friends[f] or { bn = id }
    heard(f, text, false)
  elseif event == "PLAYER_LOGIN" then
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    C_Timer.NewTicker(TICK, function()
      local ok, err = pcall(S.tick)
      if not ok then geterrorhandler()(err) end
    end)
    C_Timer.After(6, function()
      askRosters()
      queueScan()
    end)
  else
    queueScan()
  end
end)
for _, e in ipairs({ "CHAT_MSG_ADDON", "BN_CHAT_MSG_ADDON", "PLAYER_LOGIN", "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE",
  "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE" }) do
  pcall(ev.RegisterEvent, ev, e)
end

---------------------------------------------------------------------------------------------------
-- on the map
---------------------------------------------------------------------------------------------------
local function tag(guild) return guild and "Guild" or "Friend" end

local function dotTip(set, items, tip)
  for i, it in ipairs(items) do
    if i > 1 then tip:AddLine(" ") end
    local p = it.p
    tip:AddLine(it.name, classColor(p.class))
    if p.level and p.level > 0 then tip:AddLine("Level " .. p.level, 1, 1, 1) end
    tip:AddLine(("%s  %.1f, %.1f"):format(Geo.name(p.map) or "?", p.x * 100, p.y * 100), 1, 1, 1)
    tip:AddLine(tag(p.guild), 0.6, 0.8, 1)
    local ago = GetTime() - p.at
    if ago >= 20 then tip:AddLine(("%d s ago"):format(ago), 0.6, 0.6, 0.6) end
  end
end

local function zoneTip(set, items, tip)
  local it = items[1]
  tip:AddLine(Geo.name(it.map) or "?", 1, 0.82, 0)
  for i, r in ipairs(it.people) do
    if i > LIST_MAX then
      tip:AddLine(("... and %d more"):format(#it.people - LIST_MAX), 0.6, 0.6, 0.6)
      break
    end
    local cr, cg, cb = classColor(r.class)
    local text = (r.level and r.level > 0) and ("%s  %d"):format(r.name, r.level) or r.name
    if tip.AddDoubleLine then tip:AddDoubleLine(text, tag(r.guild), cr, cg, cb, 0.6, 0.8, 1) else tip:AddLine(text, cr, cg, cb) end
  end
end

S.dots = Marks.new("social", { level = 26, hit = 8, tip = dotTip })
S.zones = Marks.new("socialZones", { level = 16, hit = 11, tip = zoneTip })

-- who's in your group (they have the group's dot already): their names as the roster gives them
local function groupNames()
  local out = {}
  if not plain(call(IsInGroup)) then return out end
  local raid = plain(call(IsInRaid))
  for i = 1, raid and 40 or 4 do namesOf((raid and "raid" or "party") .. i, out) end
  return out
end

function S.redraw()
  S.dirty = false
  local db = ns.db()
  if not db then return end
  local dots, byZone = {}, {}
  local now = GetTime()
  local placed = {}
  local group = groupNames()
  local function inGroup(f) return group[shown(f)] ~= nil end
  for f, p in pairs(S.live) do
    if now - p.at > GONE_AFTER then
      S.live[f] = nil
    else
      local r = S.roster[f]
      local isGuild = p.guild or (r and r.guild)
      local isFriend = S.friends[f] or (r and r.friend)
      if ((isGuild and db.guild) or (isFriend and db.friends)) and not inGroup(f) then
        local wx, wy = Geo.toWorld(p.map, p.x, p.y)
        if wx then
          local cr, cg, cb = classColor(p.class or (r and r.class))
          dots[#dots + 1] = { wx = wx, wy = wy, tex = MEDIA .. "Dot", size = 12, r = cr, g = cg, b = cb, name = shown(f), p = p,
            under = { tex = MEDIA .. "DotRim", size = 12 } }
          placed[f] = true
        end
      end
    end
  end
  for f, r in pairs(S.roster) do
    if not placed[f] and ((r.guild and db.guild) or (r.friend and db.friends)) and not inGroup(f) then
      local id = Geo.byName(r.area)
      if id and Geo.rect(id) then
        local list = byZone[id]
        if not list then
          list = {}
          byZone[id] = list
        end
        list[#list + 1] = r
      end
    end
  end
  local badges = {}
  for id, people in pairs(byZone) do
    local L, T, R, B = Geo.rect(id)
    table.sort(people, function(a, b) return a.name < b.name end)
    badges[#badges + 1] = { wx = (L + R) / 2, wy = (T + B) / 2, atlas = "socialqueuing-icon-group",
      tex = "Interface\\FriendsFrame\\UI-Toast-FriendOnlineIcon", size = 20, map = id, people = people,
      under = { tex = MEDIA .. "Glow", size = 30, r = 0, g = 0, b = 0, a = 0.55 },
      label = #people > 1 and tostring(#people) or nil, labelAt = "LEFT", lx = 9, ly = 0, lr = 1, lg = 0.95, lb = 0.7 }
  end
  Marks.setItems(S.dots, dots)
  Marks.setItems(S.zones, badges)
end

-- (while the map is open: what came drawn at most each second, and every 10 s anyway, the stale gone)
local nextDraw, lastDraw, nextAsk = 0, 0, 0
table.insert(ns.hooks.tick, function(now)
  if now >= nextAsk then
    nextAsk = now + 30
    askRosters()
  end
  if (S.dirty and now >= nextDraw) or now >= lastDraw + 10 then
    nextDraw, lastDraw = now + 1, now
    S.redraw()
  end
end)
table.insert(ns.hooks.show, function()
  S.dirty = true
  nextAsk = 0
end)
table.insert(ns.hooks.setting, function(key)
  if key == "guild" or key == "friends" then
    S.dirty = true
  elseif key == "share" then
    pcall(S.tick)
  end
end)
