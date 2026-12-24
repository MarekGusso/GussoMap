-- A mock WoW client for Gusso Map (lua5.1): frames with real anchoring (enough for GetLeft/GetTop and
-- IsMouseOver), scroll frames, textures, masks, events, OnUpdate; a small fake world for C_Map.
local M = {}
M.now = 100
M.cursor = { 960, 540 }          -- screen px (UIParent scale 1)
M.ctrl = false
M.combat = false
M.chat, M.sounds, M.errors = {}, {}, {}
M.frames, M.textures = {}, {}
M.overrides = {}
M.loadDelay = 0.05               -- a texture's file loads this long after it's set
M.secret = os.getenv("SECRET") == "1"

function GetTime() return M.now end
function time() return math.floor(M.now) end
function GetCursorPosition() return M.cursor[1], M.cursor[2] end
function InCombatLockdown() return M.combat end
function IsControlKeyDown() return M.ctrl end
function UnitClass(u) return "Paladin", "PALADIN" end
function UnitLevel() return 54 end
function UnitFactionGroup() return "Horde", "Horde" end
function UnitRace() return "Undead", "Scourge" end
function GetRealmName() return "Firstborn" end
function GetNormalizedRealmName() return "Firstborn" end
M.shift = false
function IsShiftKeyDown() return M.shift end
function IsAltKeyDown() return M.alt end
function IsInInstance() return M.instance or false, M.instanceKind end
function IsIndoors() return M.indoors end   -- (nil: as a client that doesn't say)
function UnitInParty() return false end
function UnitInRaid() return nil end
function GetUnitSpeed() return M.speed or 0 end
M.group = {}
function UnitExists(u) return u == "player" or M.group[u] ~= nil end
function UnitIsUnit(a, b) return a == b end
function UnitName(u) return u == "player" and "Gusso" or (M.group[u] and M.group[u].name) end
function IsInRaid() return false end
function IsInGroup() return next(M.group) ~= nil end
function GetPlayerFacing() return M.facing end
M.facing = 0.5
function PlaySound(id) M.sounds[#M.sounds + 1] = id end
SOUNDKIT = { IG_QUEST_LOG_OPEN = 1, IG_QUEST_LOG_CLOSE = 2, IG_MAINMENU_OPTION_CHECKBOX_ON = 3, IG_MAINMENU_OPTION_CHECKBOX_OFF = 4,
  UI_MAP_WAYPOINT_CONTROL_CLICK = 5, UI_MAP_WAYPOINT_REMOVE = 6, UI_MAP_WAYPOINT_SUPER_TRACK_ON = 7, UI_MAP_WAYPOINT_SUPER_TRACK_OFF = 8 }
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) M.chat[#M.chat + 1] = m end }
UISpecialFrames = {}
tinsert = table.insert
SlashCmdList = {}
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a } end
function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(self) return self.x, self.y end } end
RAID_CLASS_COLORS = { PALADIN = { r = 0.96, g = 0.55, b = 0.73 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
C_ClassColor = { GetClassColor = function(c) return RAID_CLASS_COLORS[c] end }
Enum = { UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4, Micro = 5, Orphan = 6 },
  GameRule = { WorldMapTrackingPinDisabled = 77 }, SuperTrackingMapPinType = { AreaPOI = 0, TaxiNode = 2 },
  SuperTrackingType = { Quest = 0, UserWaypoint = 1, MapPin = 6 }, NavigationState = { Invalid = 0, Occluded = 1, InRange = 2, Disabled = 3 } }
M.pinRule = false
C_GameRules = { IsGameRuleActive = function(r) return r == 77 and M.pinRule end }
UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { uiMapID = m, position = CreateVector2D(x, y) } end }
M.waypoint, M.tracked = nil, false
C_SuperTrack = {
  SetSuperTrackedUserWaypoint = function(v) M.tracked = v end,
  IsSuperTrackingUserWaypoint = function() return M.tracked end,
}
-- the game's navigation inside a dungeon: M.inside = { x, y, z } (you, in its world's yards), M.taxi the
-- flight masters' spots ({ x, y, z } by node); the distance to the map pin guided to, the last one's for
-- M.navLag seconds after it's turned; M.noRoute[node]: 0 for that one; M.refuse[node]: not guided to.
-- M.navSwitches counts the turns
M.nav, M.navLag, M.noRoute, M.refuse, M.navSwitches, M.navAlpha = {}, tonumber(os.getenv("NAVLAG") or "") or 0.05, {}, {}, 0, {}
M.navNoise = tonumber(os.getenv("NAVNOISE") or "") or 0   -- (yards either way, at random: NAVNOISE=1)
M.navRound = os.getenv("NAVROUND") == "1"                -- (whole yards, as the screen shows them)
local function pinDistance(id)
  local p = M.inside and M.taxi and id and M.taxi[id]
  if not p or M.noRoute[id] then return 0 end
  if M.routeCont and p[4] ~= M.routeCont then return 0 end   -- (only one continent's guided to from here)
  local dx, dy, dz = M.inside[1] - p[1], M.inside[2] - p[2], M.inside[3] - p[3]
  local d = math.sqrt(dx * dx + dy * dy + dz * dz) + (math.random() * 2 - 1) * M.navNoise
  if M.navRound then d = math.floor(d + 0.5) end
  return d
end
C_Navigation = {
  GetDistance = function()
    if M.navBlocked then return end   -- (Forever 1.60.1, build 71309 on: nothing where your position is kept from addons)
    local n = M.nav
    if not n.kind then return 0 end
    if M.secretNav then return setmetatable({}, { __secret = true }) end
    if n.prev and M.now - n.since < M.navLag then return pinDistance(n.prev) end
    return pinDistance(n.id)
  end,
}
C_SuperTrack.SetSuperTrackedMapPin = function(kind, id)
  M.navSwitches = M.navSwitches + 1
  if M.refuse[id] then
    M.nav = {}
    return
  end
  M.nav = { kind = kind, id = id, since = M.now, prev = M.nav.kind == kind and M.nav.id or nil }
  M.stQuest, M.tracked = nil, false
end
C_SuperTrack.GetSuperTrackedMapPin = function() return M.nav.kind, M.nav.id end
C_SuperTrack.ClearSuperTrackedMapPin = function() M.nav = {} end
C_SuperTrack.GetHighestPrioritySuperTrackingType = function()
  if M.nav.kind then return 6 end
  if M.stQuest and M.stQuest > 0 then return 0 end
  if M.tracked then return 1 end
end
SuperTrackedFrame = { SetTargetAlphaForState = function(_, state, a) M.navAlpha[state] = a end }
-- the navigation's marker on the screen (what Sight.lua reads, Forever 1.60.1 on): M.cam = { yaw, pitch (up), zoom }
-- the camera's, turning round 2 yards above you (M.inside); the screen UIParent's (1920 x 1080, scale 1), its angle
-- of view top to bottom 0.6 x cameraFov (M.fov) x M.camK; a marker off it pinned to its edge (8 in) as measured in
-- the game: above or below the screen along the line from its middle (nearly), to a side straight across; behind the camera
-- to the bottom edge, as far from its middle as the way to it is from straight behind ((W/2 - 3) / (pi/2) a radian);
-- turned to the map pin guided to M.navLag after it's turned (the game: the next frame)
M.cam, M.camK, M.fov = { yaw = 0, pitch = -0.25, zoom = 12 }, 1, 90
WorldFrame = { GetCenter = function() return 960, 540 end, GetWidth = function() return 1920 end,
  GetHeight = function() return 1080 end, GetEffectiveScale = function() return 1 end }
function GetCameraZoom() return M.cam.zoom end
-- (the keys that move you and turn you: hooked by Locate.lua)
for _, name in ipairs({ "MoveForwardStart", "MoveForwardStop", "MoveBackwardStart", "MoveBackwardStop", "StrafeLeftStart",
  "StrafeLeftStop", "StrafeRightStart", "StrafeRightStop", "TurnLeftStart", "TurnLeftStop", "TurnRightStart", "TurnRightStop",
  "ToggleAutoRun", "StartAutoRun", "StopAutoRun" }) do
  _G[name] = function() end
end
C_CVar = C_CVar or {}
C_CVar.GetCVar = C_CVar.GetCVar or function(k) if k == "cameraFov" then return tostring(M.fov) end end
function IsMouselooking() return M.mouselook == true end
function IsMouseButtonDown(b) return (M.buttons and M.buttons[b]) or false end
local function markerOf(id)
  local p = M.inside and M.taxi and id and M.taxi[id]
  if not p or M.noRoute[id] or (M.routeCont and p[4] ~= M.routeCont) then return end
  local c, me = M.cam, M.inside
  local cp, sp, cy, sy = math.cos(c.pitch), math.sin(c.pitch), math.cos(c.yaw), math.sin(c.yaw)
  local fx, fy, fz = cp * cy, cp * sy, sp
  local Dx, Dy, Dz = p[1] - (me[1] - c.zoom * fx), p[2] - (me[2] - c.zoom * fy), p[3] - (me[3] + 2 - c.zoom * fz)
  local X, Y, Z = Dx * sy - Dy * cy, -Dx * sp * cy - Dy * sp * sy + Dz * cp, Dx * fx + Dy * fy + Dz * fz
  local F = 540 / math.tan(math.rad(M.fov * 0.3)) * M.camK
  local function pin(v, lo, hi) return math.min(math.max(v, lo), hi) end
  local hw, hh = 960 - 8, 540 - 8
  if Z <= 0 then
    local a = math.atan2(X, Z)
    return pin(960 + (960 - 3) / (math.pi / 2) * ((a >= 0 and math.pi or -math.pi) - a), 8, 1912), 8, true
  end
  local dx, dy = F * X / Z, F * Y / Z
  if math.abs(dx) <= hw and math.abs(dy) <= hh then return 960 + dx, 540 + dy, false end
  if math.abs(dy) / hh >= math.abs(dx) / hw then
    -- (about along that line: a little further out, the further off the screen)
    local k = hh / math.abs(dy)
    return 960 + pin(dx * k * (1 + 8 / hh * (1 - k)), -hw, hw), 540 + dy * k, true
  end
  return dx > 0 and 1912 or 8, pin(540 + dy, 8, 1072), true
end
local function markerNow()
  local n = M.nav
  if not n.kind or M.noMarker then return end
  if n.prev and M.now - n.since < M.navLag then return markerOf(n.prev) end
  return markerOf(n.id)
end
local navFrame = { GetCenter = function() local x, y = markerNow() return x, y end, GetEffectiveScale = function() return 1 end }
C_Navigation.GetFrame = function() return navFrame end
C_Navigation.HasValidScreenPosition = function() return markerNow() ~= nil end
C_Navigation.WasClampedToScreen = function() local _, _, cl = markerNow() return cl == true end
C_Navigation.GetTargetState = function() return 1 end
M.bindings = { TOGGLEWORLDMAP = { "M" } }
function GetBindingKey(cmd) local k = M.bindings[cmd] if k then return unpack(k) end end
function SetOverrideBinding(owner, prio, key, cmd)
  if M.combat then error("SetOverrideBinding in combat") end
  M.overrides[key] = cmd
end
function ClearOverrideBindings(owner)
  if M.combat then error("ClearOverrideBindings in combat") end
  M.overrides = {}
end
NineSliceUtil = { ApplyLayoutByName = function(f, name) f.nineSlice = name end }
WorldMapTextFont, SubZoneTextFont, GameFontNormal = {}, {}, {}

-------------------------------------------------------------------------------------------------
-- the fake world: normalized rects on Azeroth (947): { minX, maxX, minY, maxY }
-------------------------------------------------------------------------------------------------
M.maps = {
  [947] = { name = "Azeroth", type = 1, parent = 946, rect = { 0, 1, 0, 1 }, art = 9470 },
  [1414] = { name = "Kalimdor", type = 2, parent = 947, rect = { 0.05, 0.40, 0.10, 0.95 }, art = 14140 },
  [1415] = { name = "Eastern Kingdoms", type = 2, parent = 947, rect = { 0.55, 0.95, 0.05, 0.90 }, art = 14150 },
  [1411] = { name = "Durotar", type = 3, parent = 1414, rect = { 0.33, 0.37, 0.45, 0.58 }, art = 1194 },
  [1413] = { name = "The Barrens", type = 3, parent = 1414, rect = { 0.25, 0.33, 0.45, 0.75 }, art = 1202 },
  [1454] = { name = "Orgrimmar", type = 3, parent = 1414, rect = { 0.335, 0.349, 0.445, 0.466 }, art = 19999, city = true },
  [1452] = { name = "Winterspring", type = 3, parent = 1414, rect = { 0.28, 0.34, 0.12, 0.20 }, art = 1452 },
  [2482] = { name = "Mount Hyjal", type = 3, parent = 1414, rect = { 0.21, 0.27, 0.13, 0.21 }, art = 2482 },
  [1429] = { name = "Elwynn Forest", type = 3, parent = 1415, rect = { 0.70, 0.74, 0.70, 0.76 }, art = 1228 },
  [1453] = { name = "Stormwind City", type = 3, parent = 1415, rect = { 0.703, 0.713, 0.69, 0.705 }, art = 19998, city = true },
  [2000] = { name = "Ragefire Chasm", type = 4, parent = 1454 },
  [2001] = { name = "Razor Hill Barracks", type = 5, parent = 1411, rect = { 0.352, 0.356, 0.50, 0.505 }, art = 20010 },
}
M.best = 1411
M.pos = { 0.5, 0.4 }
local function inRect(r, u, v) return u >= r[1] and u <= r[2] and v >= r[3] and v <= r[4] end
local function children(id, t)
  local out = {}
  for mid, m in pairs(M.maps) do
    if m.parent == id and (not t or m.type == t) then out[#out + 1] = { mapID = mid, name = m.name, mapType = m.type, parentMapID = id } end
  end
  table.sort(out, function(a, b) return a.mapID < b.mapID end)
  return out
end
local function S(v) if M.secret then return setmetatable({}, { __secret = true }) end return v end
function issecretvalue(v) return type(v) == "table" and getmetatable(v) and getmetatable(v).__secret or false end
C_Map = {
  GetMapArtLayers = function(id)
    if not M.maps[id] or not M.maps[id].art then return {} end
    return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256, minScale = 1, maxScale = 1 } }
  end,
  GetMapArtLayerTextures = function(id, layer)
    local m = M.maps[id]
    local out = {}
    for i = 1, 12 do out[i] = m.art * 100 + i end
    return out
  end,
  GetMapArtID = function(id) return M.maps[id] and M.maps[id].art end,
  GetMapRectOnMap = function(id, top)
    assert(top == 947)
    local r = M.maps[id] and M.maps[id].rect
    if r then return r[1], r[2], r[3], r[4] end
  end,
  GetMapChildrenInfo = function(id, t) return children(id, t) end,
  GetMapInfo = function(id)
    local m = M.maps[id]
    if m then return { mapID = id, name = m.name, mapType = m.type, parentMapID = m.parent } end
  end,
  GetMapInfoAtPosition = function(id, x, y)
    local r = M.maps[id].rect
    local u, v = r[1] + x * (r[2] - r[1]), r[3] + y * (r[4] - r[3])
    local found
    for _, c in ipairs(children(id)) do
      local m = M.maps[c.mapID]
      if m.rect and inRect(m.rect, u, v) and (m.type == 2 or m.type == 3) then
        if not found or m.city then found = c.mapID end
      end
    end
    if found then return C_Map.GetMapInfo(found) end
    return C_Map.GetMapInfo(id)
  end,
  GetMapHighlightInfoAtPosition = function(cont, x, y)
    local info = C_Map.GetMapInfoAtPosition(cont, x, y)
    if not info or info.mapID == cont then return 0, nil, 0, 0, 0, 0, 0, 0 end
    local r, c = M.maps[info.mapID].rect, M.maps[cont].rect
    local w, h = c[2] - c[1], c[4] - c[3]
    return 500000 + info.mapID, nil, 0.9, 0.8, (r[2] - r[1]) / w, (r[4] - r[3]) / h, (r[1] - c[1]) / w, (r[3] - c[3]) / h
  end,
  GetBestMapForUnit = function(unit)
    if unit == "player" then return S(M.best) end
    return M.group[unit] and M.group[unit].map
  end,
  GetPlayerMapPosition = function(id, unit)
    if unit == "player" then
      if not M.pos or id ~= M.best then return nil end
      return CreateVector2D(S(M.pos[1]), S(M.pos[2]))
    end
    local g = M.group[unit]
    if g and g.map == id then return CreateVector2D(g.x, g.y) end
  end,
  GetMapLevels = function() end,
  IsCityMap = function(id) return M.maps[id] and M.maps[id].city or false end,
  CanSetUserWaypointOnMap = function(id) return M.maps[id] and M.maps[id].type == 3 end,
  SetUserWaypoint = function(p) M.waypoint = p end,
  GetUserWaypoint = function() return M.waypoint end,
  ClearUserWaypoint = function() M.waypoint = nil end,
  GetAreaInfo = function(id) return id == 362 and "Razor Hill" or nil end,
  -- the continents' corners in yards (x0, y0 at the map's top left; x1, y1 bottom right): Stormwind's
  -- flight master lands in Elwynn unswapped
  GetWorldPosFromMapPos = function(id, pos)
    local c = M.corners[id]
    if not c then return end
    return 0, CreateVector2D(c[1] + pos.x * (c[3] - c[1]), c[2] + pos.y * (c[4] - c[2]))
  end,
}
M.corners = { [1415] = { 4000, 4000, -12050, -4000 }, [1414] = { 10000, 4500, -9000, -6500 } }
C_MapExplorationInfo = {
  GetExploredMapTextures = function(id)
    if id ~= 1411 then return {} end
    return {
      { textureWidth = 128, textureHeight = 110, offsetX = 464, offsetY = 33, fileDataIDs = { 271427 }, isShownByMouseOver = false, isDrawOnTopLayer = false },
      { textureWidth = 300, textureHeight = 100, offsetX = 10, offsetY = 20, fileDataIDs = { 777001, 777002 }, isShownByMouseOver = false, isDrawOnTopLayer = true },
      { textureWidth = 64, textureHeight = 64, offsetX = 1, offsetY = 2, fileDataIDs = { 777003 }, isShownByMouseOver = true, isDrawOnTopLayer = false },
    }
  end,
  GetExploredAreaIDsAtPosition = function(id, pos) if id == 1411 then return { 362 } end end,
}

-------------------------------------------------------------------------------------------------
-- regions
-------------------------------------------------------------------------------------------------
local Region = {}
Region.__index = Region
local function newRegion(kind, parent)
  local r = setmetatable({ kind = kind, parent = parent, points = {}, w = 0, h = 0, shown = true, alpha = 1, scale = 1,
    scripts = {}, level = parent and (parent.level or 0) + 1 or 0 }, Region)
  return r
end
function Region:GetParent() return self.parent end
function Region:SetSize(w, h) self.w, self.h = w, h; self:sized() end
function Region:SetWidth(w) self.w = w; self:sized() end
function Region:SetHeight(h) self.h = h; self:sized() end
function Region:sized()
  local fn = self.scripts.OnSizeChanged
  if fn then fn(self, self:GetWidth(), self:GetHeight()) end
end
function Region:SetPoint(p, rel, rp, x, y)
  if type(rel) == "number" then rel, rp, x, y = nil, p, rel, rp end
  if type(rel) == "string" then rel = _G[rel] end
  if rel == nil then rel = self.parent end
  if type(rp) == "number" then x, y, rp = rp, x, p end
  rp = rp or p
  self.points[#self.points + 1] = { p, rel, rp, x or 0, y or 0 }
  self:sized()
end
function Region:SetAllPoints(rel)
  rel = rel or self.parent
  self.points = { { "TOPLEFT", rel, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0 } }
  self:sized()
end
function Region:ClearAllPoints() self.points = {} end
function Region:GetNumPoints() return #self.points end
function Region:GetPoint(i) local p = self.points[i or 1] if p then return p[1], p[2], p[3], p[4], p[5] end end
local function anchorXY(rect, point)
  local l, b, w, h = rect[1], rect[2], rect[3], rect[4]
  local x, y = l + w / 2, b + h / 2
  if point:find("LEFT") then x = l elseif point:find("RIGHT") then x = l + w end
  if point:find("TOP") then y = b + h elseif point:find("BOTTOM") then y = b end
  return x, y
end
-- left, bottom, width, height in UIParent units (scales of the regions in between ignored but this one's)
function Region:rect()
  if self == UIParent then return { 0, 0, 1920, 1080 } end
  local pts = self.points
  if #pts == 0 then return nil end
  local xs, ys = {}, {}
  for _, p in ipairs(pts) do
    local rr = p[2] and p[2]:rect()
    if not rr then return nil end
    local ax, ay = anchorXY(rr, p[3])
    local sc = self:GetEffectiveScale()
    ax, ay = ax + p[4] * sc, ay + p[5] * sc
    xs[p[1]], ys[p[1]] = ax, ay
  end
  local w, h = self.w, self.h
  local l, r, t, b
  for point, x in pairs(xs) do
    if point:find("LEFT") then l = x elseif point:find("RIGHT") then r = x end
    local y = ys[point]
    if point:find("TOP") then t = y elseif point:find("BOTTOM") then b = y end
    if point == "CENTER" then l, t = x - w / 2, y + h / 2 end
    if point == "TOP" then l, t = x - w / 2, y end
    if point == "BOTTOM" then l, b = x - w / 2, y end
  end
  if l and r then w = r - l end
  if t and b then h = t - b end
  l = l or (r and r - w)
  b = b or (t and t - h)
  if not l or not b then return nil end
  return { l, b, w, h }
end
function Region:GetWidth() local r = self:rect() return r and r[3] or self.w end
function Region:GetHeight() local r = self:rect() return r and r[4] or self.h end
function Region:GetSize() return self:GetWidth(), self:GetHeight() end
function Region:GetLeft() local r = self:rect() return r and r[1] end
function Region:GetBottom() local r = self:rect() return r and r[2] end
function Region:GetTop() local r = self:rect() return r and r[2] + r[4] end
function Region:GetRight() local r = self:rect() return r and r[1] + r[3] end
function Region:GetRect() local r = self:rect() if r then return r[1], r[2], r[3], r[4] end end
function Region:GetCenter() local r = self:rect() if r then return r[1] + r[3] / 2, r[2] + r[4] / 2 end end
function Region:IsShown() return self.shown end
function Region:IsVisible()
  local f = self
  while f do
    if not f.shown then return false end
    f = f.parent
  end
  return true
end
function Region:Show()
  if self.shown then return end
  self.shown = true
  if self.scripts.OnShow and self:IsVisible() then self.scripts.OnShow(self) end
end
function Region:Hide()
  if not self.shown then return end
  local was = self:IsVisible()
  self.shown = false
  if self.scripts.OnHide and was then self.scripts.OnHide(self) end
end
function Region:SetShown(v) if v then self:Show() else self:Hide() end end
function Region:SetAlpha(a) self.alpha = a end
function Region:GetAlpha() return self.alpha end
function Region:SetScale(s) assert(s > 0, "scale must be > 0") self.scale = s end
function Region:GetScale() return self.scale end
function Region:GetEffectiveScale()
  local s, f = 1, self
  while f do s = s * (f.scale or 1); f = f.parent end
  return s
end
function Region:IsMouseOver()
  local r = self:rect()
  if not r or not self:IsVisible() then return false end
  local es = self:GetEffectiveScale()
  local x, y = M.cursor[1] / es, M.cursor[2] / es
  return x >= r[1] and x <= r[1] + r[3] and y >= r[2] and y <= r[2] + r[4]
end
-- textures
function Region:SetTexture(f, h, v, filter)
  self.file = f
  self.setAt = M.now
  if f ~= nil and type(f) ~= "string" and type(f) ~= "number" then error("bad texture " .. tostring(f)) end
end
function Region:GetTexture() return self.file end
function Region:SetAtlas(a) self.atlas = a end
function Region:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
function Region:SetGradient(o, a, b) self.gradient = { o, a, b } end
function Region:SetTexCoord(...) self.tc = { ... } end
function Region:SetSnapToPixelGrid(v) self.snap = v end
function Region:SetTexelSnappingBias(v) self.snapBias = v end
function Region:SetRotation(r) assert(type(r) == "number") self.rotation = r end
function Region:SetVertexColor(r, g, b) self.vc = { r, g, b } end
function Region:GetVertexColor() local c = self.vc or { 1, 1, 1 } return c[1], c[2], c[3] end
function Region:SetBlendMode(m) self.blend = m end
function Region:AddMaskTexture(m) self.masks = self.masks or {}; table.insert(self.masks, m) end
function Region:RemoveMaskTexture(m) end
function Region:IsObjectLoaded() return self.file ~= nil and M.now - (self.setAt or M.now) >= M.loadDelay end
function Region:SetDrawLayer(layer, sub)
  if sub then assert(sub >= -8 and sub <= 7, "sublevel out of range") end
  self.drawLayer, self.sub = layer, sub
end
-- font strings
function Region:SetText(t)
  local was = self.text
  self.text = t
  if self.kind == "EditBox" and was ~= t and self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, true) end
end
function Region:GetText() return self.text end
function Region:SetTextColor(r, g, b) self.tcol = { r, g, b } end
function Region:SetFontObject() end
function Region:SetFont(path, size, flags)
  if type(path) ~= "string" or type(size) ~= "number" or size <= 0 then error("bad font " .. tostring(path) .. " " .. tostring(size)) end
  self.font2 = { path, size, flags }
  return true
end
function Region:SetShadowColor() end
function Region:SetShadowOffset() end
function Region:SetJustifyH() end
function Region:SetJustifyV() end
function Region:GetStringWidth() return #(self.text or "") * 6 end
function Region:GetStringHeight() return 12 end
function Region:SetEnabled(v) self.enabled = v end
function Region:SetDisabledTexture() end
function Region:SetDesaturated(v) self.desat = v end
function Region:SetDesaturation(v) self.desat = v end
-- edit boxes
function Region:SetAutoFocus() end
function Region:SetMaxLetters() end
function Region:SetTextInsets() end
function Region:HasFocus() return M.focus == self end
function Region:SetFocus()
  M.focus = self
  local fn = self.scripts.OnEditFocusGained
  if fn then fn(self) end
end
function Region:ClearFocus()
  if M.focus ~= self then return end
  M.focus = nil
  local fn = self.scripts.OnEditFocusLost
  if fn then fn(self) end
end
-- frames
function Region:CreateTexture(name, layer, inherits, sub)
  if sub then assert(sub >= -8 and sub <= 7, "sublevel out of range") end
  local t = newRegion("Texture", self); t.layer = layer; M.textures[#M.textures + 1] = t; return t
end
function Region:CreateMaskTexture() local t = newRegion("MaskTexture", self); return t end
-- lines
M.lines = {}
function Region:CreateLine(name, layer)
  local l = newRegion("Line", self)
  function l:SetStartPoint(p, rel, x, y) self.from = { x, y } end
  function l:SetEndPoint(p, rel, x, y) self.to = { x, y } end
  function l:SetThickness(t) assert(t > 0 and t == t, "bad thickness") self.thick = t end
  M.lines[#M.lines + 1] = l
  return l
end
function Region:CreateFontString(name, layer, font) local t = newRegion("FontString", self); t.font = font; return t end
function Region:SetScript(n, fn) self.scripts[n] = fn end
function Region:GetScript(n) return self.scripts[n] end
function Region:HookScript(n, fn)
  local old = self.scripts[n]
  self.scripts[n] = function(...) if old then old(...) end fn(...) end
end
function Region:SetFrameLevel(l) self.level = l end
function Region:GetFrameLevel() return self.level end
function Region:SetFrameStrata(s) self.strata = s end
function Region:SetToplevel() end
function Region:SetClampedToScreen() end
function Region:SetMovable() end
function Region:SetResizable() end
function Region:SetResizeBounds(a, b) self.minW, self.minH = a, b end
function Region:EnableMouse(v) self.mouse = v end
function Region:EnableMouseWheel(v) self.wheel = v end
function Region:SetClipsChildren() end
function Region:RegisterForDrag() end
function Region:RegisterForClicks() end
function Region:StartMoving() self.moving = true end
function Region:StartSizing() self.sizing = true end
function Region:StopMovingOrSizing() self.moving, self.sizing = false, false end
function Region:SetUserPlaced(v) self.userPlaced = v end
function Region:RegisterEvent(e) M.events[e] = M.events[e] or {}; M.events[e][self] = true end
function Region:UnregisterEvent(e) if M.events[e] then M.events[e][self] = nil end end
function Region:SetNormalAtlas(a) self.normalAtlas = a end
function Region:SetPushedAtlas(a) self.pushedAtlas = a end
function Region:SetHighlightAtlas(a) self.hlAtlas = a end
function Region:SetNormalTexture(t) self.normalTex = t end
function Region:SetPushedTexture(t) end
function Region:SetHighlightTexture(t) end
function Region:Click() if self.scripts.OnClick then self.scripts.OnClick(self, "LeftButton") end end
-- scroll frames
function Region:SetScrollChild(c) self.child = c; c.parent = self end
function Region:SetHorizontalScroll(v) assert(v == v, "NaN scroll") self.hs = v end
function Region:SetVerticalScroll(v) assert(v == v, "NaN scroll") self.vs = v end
function Region:GetHorizontalScroll() return self.hs or 0 end
function Region:GetVerticalScroll() return self.vs or 0 end
M.events = {}

UIParent = newRegion("Frame", nil)
UIParent.w, UIParent.h = 1920, 1080
function UIParent:GetWidth() return 1920 end
function UIParent:GetHeight() return 1080 end

-- attributes
function Region:SetAttribute(k, v) self.attrs = self.attrs or {}; self.attrs[k] = v end
function Region:GetAttribute(k) return self.attrs and self.attrs[k] end
-- Blizzard's InsecureActionButtonTemplate (SecureTemplates.xml): out of combat only, the click's
-- action by its modifiers and button as SecureButton_GetModifiedAttribute finds it (prefix..name..suffix,
-- "*"..name..suffix, prefix..name.."*", "*"..name.."*", name); on the key's down unless useOnKeyDown
-- says no (the game's ActionButtonUseKeyDown is on)
M.used = {}
local function insecureAction(f)
  f.scripts.OnClick = function(self, button, down)
    if M.combat then return end
    local onDown = self:GetAttribute("useOnKeyDown")
    if onDown == nil then onDown = true end
    if (down and true or false) ~= onDown then return end
    local prefix = (M.alt and "alt-" or "") .. (M.ctrl and "ctrl-" or "") .. (M.shift and "shift-" or "")
    local suffix = (button == "RightButton" and "2") or (button == "MiddleButton" and "3") or "1"
    local function attr(name)
      local v = self:GetAttribute(prefix .. name .. suffix) or self:GetAttribute("*" .. name .. suffix)
        or self:GetAttribute(prefix .. name .. "*") or self:GetAttribute("*" .. name .. "*") or self:GetAttribute(name)
      if v == "" then v = nil end
      return v
    end
    local t = attr("type")
    if t == "item" then M.used[#M.used + 1] = attr("item") end
  end
end
local TEMPLATES = { UIPanelCloseButtonNoScripts = true, InsecureActionButtonTemplate = insecureAction }
WOW_PROJECT_ID = nil
function CreateFrame(kind, name, parent, template)
  if template and not TEMPLATES[template] then error("unknown template " .. template) end
  local f = newRegion(kind, parent)
  f.name = name
  if name then _G[name] = f end
  if type(TEMPLATES[template]) == "function" then TEMPLATES[template](f) end
  M.frames[#M.frames + 1] = f
  return f
end

GameTooltip = newRegion("GameTooltip", UIParent)
GameTooltip.shown = false
function GameTooltip:SetOwner(o) self.owner = o; self.lines = {} end
function GameTooltip:GetOwner() return self.owner end
function GameTooltip:AddLine(t) self.lines[#self.lines + 1] = t end
function GameTooltip:NumLines() return #(self.lines or {}) end
function GameTooltip:AddDoubleLine(a, b) self.lines[#self.lines + 1] = a .. "|" .. b end
function GameTooltip:Show() self.shown = true end
function GameTooltip:Hide() self.shown = false; self.owner = nil end

-------------------------------------------------------------------------------------------------
-- the harness
-------------------------------------------------------------------------------------------------
function M.fire(event, ...)
  for f in pairs(M.events[event] or {}) do
    local fn = f.scripts.OnEvent
    if fn then fn(f, event, ...) end
  end
end

-- C_Timer
M.timers = {}
C_Timer = {
  After = function(t, fn) M.timers[#M.timers + 1] = { at = M.now + t, fn = fn } end,
  NewTicker = function(t, fn)
    local tk = { every = t, fn = fn }
    tk.at = M.now + t
    M.timers[#M.timers + 1] = tk
    return { Cancel = function() tk.cancelled = true end }
  end,
}
local function runTimers()
  local due = {}
  local keep = {}
  for _, t in ipairs(M.timers) do
    if not t.cancelled then
      if t.at <= M.now then due[#due + 1] = t end
      if t.every or t.at > M.now then keep[#keep + 1] = t end
    end
  end
  M.timers = keep
  for _, t in ipairs(due) do
    if t.every then t.at = M.now + t.every end
    local ok, err = pcall(t.fn)
    if not ok then M.errors[#M.errors + 1] = err; print("ERROR in timer: " .. tostring(err)) end
  end
end
M.runTimers = runTimers
function geterrorhandler() return function(e) M.errors[#M.errors + 1] = e; print("ERROR: " .. tostring(e)) end end
function hooksecurefunc(a, b, c)
  local t, name, fn = _G, a, b
  if type(a) == "table" then t, name, fn = a, b, c end
  local old = t[name]
  t[name] = function(...) local r = { old(...) } fn(...) return unpack(r) end
end
function strsplit(sep, s, n)
  local out, i = {}, 1
  while true do
    if n and #out == n - 1 then out[#out + 1] = s:sub(i) break end
    local j = s:find(sep, i, true)
    if not j then out[#out + 1] = s:sub(i) break end
    out[#out + 1] = s:sub(i, j - 1)
    i = j + #sep
  end
  return unpack(out)
end
bit = bit or { band = function(a, b)
  local r, p = 0, 1
  while a > 0 and b > 0 do
    if a % 2 == 1 and b % 2 == 1 then r = r + p end
    a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
  end
  return r
end }
function GetQuestDifficultyColor(level) return { r = 1, g = level > 56 and 0.1 or 0.82, b = 0 } end

function M.tick(dt, n)
  for _ = 1, n or 1 do
    M.now = M.now + dt
    runTimers()
    for _, f in ipairs(M.frames) do
      local fn = f.scripts.OnUpdate
      if fn and f:IsVisible() then
        local ok, err = pcall(fn, f, dt)
        if not ok then M.errors[#M.errors + 1] = err; print("ERROR in OnUpdate: " .. tostring(err)) end
      end
    end
  end
end

function M.load(files, addon)
  local ns = {}
  for _, path in ipairs(files) do
    local chunk = assert(loadfile(path))
    chunk(addon, ns)
  end
  return ns
end

-- the cursor at a view point (px from the view's top left)
function M.at(view, px, py)
  local es = view:GetEffectiveScale()
  M.cursor = { (view:GetLeft() + px) * es, (view:GetTop() - py) * es }
end

M.newRegion = newRegion
return M
