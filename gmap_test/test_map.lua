-- Gusso Map in the mock client: lua5.1 gmap_test/test_map.lua <GussoMap dir>
package.path = "gmap_test/?.lua;" .. package.path
local M = require("mock")
local DIR = arg[1] or "GussoMap"
local pass, fail = 0, 0
local function check(cond, what)
  if cond then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end
end
local function near(a, b, eps) return a and b and math.abs(a - b) <= (eps or 1e-6) end

local ns = M.load({ DIR .. "/Data.lua", DIR .. "/GussoMap.lua" }, "GussoMap")
check(type(GussoMap_Toggle) == "function", "the binding's function is global")
check(SlashCmdList.GUSSOMAP ~= nil, "/gmap is there")

-- login
M.fire("ADDON_LOADED", "GussoMap")
check(type(GussoMapDB) == "table" and GussoMapDB.bindM == true, "settings made, M on by default")
M.fire("PLAYER_LOGIN")
check(M.overrides.M == "GUSSOMAP_TOGGLE", "M opens Gusso Map")

-- open: on you, at your zone's size
GussoMap_Toggle()
local f = GussoMapFrame
check(f and f:IsShown(), "the map opens")
local view = f.points and nil
-- find the view (the scroll frame) and the canvas
for _, fr in ipairs(M.frames) do
  if fr.kind == "ScrollFrame" then view = fr end
end
check(view ~= nil, "a scroll frame for the map")
local canvas = view.child
check(canvas and canvas.w == 1002 and canvas.h == 668, "the canvas is the world, in world units")
local vw, vh = view:GetWidth(), view:GetHeight()
check(vw > 500 and vh > 300, "the view has a size: " .. tostring(vw) .. "x" .. tostring(vh))
-- the player's world point: Durotar (0.33-0.37, 0.45-0.58) at 0.5, 0.4
local pwx, pwy = (0.33 + 0.04 * 0.5) * 1002, (0.45 + 0.13 * 0.4) * 668
local s = canvas.scale
local cx = view.hs + vw / (2 * s)
local cy = view.vs + vh / (2 * s)
check(near(cx, pwx, 0.01) and near(cy, pwy, 0.01), ("centred on you: %.2f,%.2f vs %.2f,%.2f"):format(cx, cy, pwx, pwy))
local zoneW, zoneH = 0.04 * 1002, 0.13 * 668
local fit = math.min(vw / zoneW, vh / zoneH) * 0.92
check(near(s, fit, 1e-6), ("at Durotar's size: %.3f vs %.3f"):format(s, fit))
check(#UISpecialFrames == 1 and UISpecialFrames[1] == "GussoMapFrame", "ESC closes it")
check(f.strata == "HIGH", "over the action bars")

-- a second: Durotar's pieces are set and fade in
M.tick(0.02, 60)
check(#M.errors == 0, "no errors while running")
local durotarTex, files = 0, {}
for _, t in ipairs(M.textures) do
  if t.file and t.parent and t.parent.parent and t.layer == "ARTWORK" then
    durotarTex = durotarTex + 1
    files[t.file] = true
  end
end
check(files[271427] and files[777001] and files[777002], "Durotar's pieces: from the list and explored ones")
check(not files[777003], "a piece shown only on mouseover isn't drawn")
check(files[271435] and files[271442], "a two-tile piece: both tiles")
-- the textures of the 445x160 piece at 244,0: first tile 256 wide, second 189 wide in a 256 file
local found
for _, t in ipairs(M.textures) do
  if t.file == 271442 then found = t end
end
check(found and near(found.tc[2], 189 / 256) and near(found.tc[4], 160 / 256), "an edge tile uses the part of its file it fills")
check(found and found.masks and #found.masks == 1, "zone art is masked at its frame")
-- the zone's frame is drawn, the world's and continents' art too
local worldTiles, contTiles = 0, 0
for _, t in ipairs(M.textures) do
  if type(t.file) == "number" and t.file >= 947001 and t.file <= 947012 then worldTiles = worldTiles + 1 end
  if type(t.file) == "number" and (t.file >= 1414001 and t.file <= 1415012) then contTiles = contTiles + 1 end
end
check(worldTiles == 12, "the world's map: 12 tiles (" .. worldTiles .. ")")
check(contTiles == 24, "the continents' maps: 12 tiles each (" .. contTiles .. ")")

-- the cursor over the map: Durotar's name and levels, the place's name and coordinates
M.at(view, vw / 2, vh / 2)
M.tick(0.02, 3)
local label, cursorText
for _, fr in ipairs(M.frames) do
  if fr.kind == "Frame" and fr.scale == 0.6 then label = fr end
end
check(label and label:IsShown(), "the hover label shows")
local nameFS, levelsFS
for _, t in ipairs({ label and label }) do end
for k, v in pairs(label or {}) do
  if k == "name" then nameFS = v elseif k == "levels" then levelsFS = v end
end
check(nameFS and nameFS.text == "Durotar", "name under the cursor: " .. tostring(nameFS and nameFS.text))
check(levelsFS and levelsFS.text == "(1-10)" and levelsFS.shown, "levels: " .. tostring(levelsFS and levelsFS.text))
check(levelsFS and levelsFS.tcol and levelsFS.tcol[1] < 0.6, "grey: far below a 54")

-- wheel: zoom out at the cursor, the point under it stays
local function cursorWorld()
  local s2 = canvas.scale
  local px = vw / 2 + 100
  return view.hs + px / s2
end
M.at(view, vw / 2 + 100, vh / 2 - 50)
local before = view.hs + (vw / 2 + 100) / canvas.scale
local wheel = view.scripts.OnMouseWheel
wheel(view, -1)
M.tick(0.02, 40)
local after = view.hs + (vw / 2 + 100) / canvas.scale
check(canvas.scale < s * 0.8, ("zoomed out: %.3f < %.3f"):format(canvas.scale, s))
check(near(before, after, 0.05), ("the point under the cursor stayed: %.3f vs %.3f"):format(before, after))

-- zoom right out: the zones let go of their files a while later
for _ = 1, 12 do wheel(view, -1) M.tick(0.02, 5) end
M.tick(0.02, 30)
local zoomNow = canvas.scale / math.min(vw / 1002, vh / 668)
check(zoomNow < 1.2, ("all the way out: zoom %.2f"):format(zoomNow))
check(near(view.hs + vw / (2 * canvas.scale), 501, 0.5), "the whole world: centred")
M.tick(0.1, 50)
local still = 0
for _, t in ipairs(M.textures) do
  if t.layer == "ARTWORK" and t.file then still = still + 1 end
end
check(still == 0, "zones out of sight let their files go (" .. still .. " left)")

-- click: into the continent, then the zone under the cursor
local kalimdorX = (0.05 + 0.35 / 2) * 1002
local function toView(wx, wy)
  local s2 = canvas.scale
  return (wx - view.hs) * s2, (wy - view.vs) * s2
end
local px, py = toView(kalimdorX, 0.5 * 668)
M.at(view, px, py)
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
M.tick(0.02, 40)
local L, R = 0.05 * 1002, 0.40 * 1002
local kfit = math.min(vw / (R - L), vh / (0.85 * 668)) * 0.92
check(near(canvas.scale, kfit, 0.01), ("click zoomed to Kalimdor: %.3f vs %.3f"):format(canvas.scale, kfit))
px, py = toView(pwx, pwy)
M.at(view, px, py)
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
M.tick(0.02, 40)
check(near(canvas.scale, fit, 0.01), ("then to Durotar: %.3f vs %.3f"):format(canvas.scale, fit))
-- right click: back up to Kalimdor
view.scripts.OnMouseUp(view, "RightButton")
M.tick(0.02, 40)
check(near(canvas.scale, kfit, 0.01), "right-click: up to Kalimdor")
-- and the zone again
px, py = toView(pwx, pwy)
M.at(view, px, py)
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
M.tick(0.02, 40)

-- drag: the map follows the cursor, then a throw
local hs0 = view.hs
M.at(view, 300, 300)
view.scripts.OnMouseDown(view, "LeftButton")
for i = 1, 10 do
  M.at(view, 300 + i * 12, 300)
  M.tick(0.016)
end
local moved = hs0 - view.hs
check(near(moved, 120 / canvas.scale, 0.5 / canvas.scale), ("drag pans: %.3f vs %.3f"):format(moved, 120 / canvas.scale))
view.scripts.OnMouseUp(view, "LeftButton")
local hs1 = view.hs
M.tick(0.016, 30)
check(view.hs < hs1, "a throw carries on after letting go")
check(#M.sounds > 0, "sounds play")

-- pins: Ctrl+click puts one down, Ctrl+click on it takes it away
M.ctrl = true
M.at(view, 400, 250)
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
check(#GussoMapDB.pins == 1, "a pin is put down")
local pin = GussoMapDB.pins[1]
check(pin and (pin.m == 1411 or pin.m == 1413 or pin.m == 1414), "on the map under it: " .. tostring(pin and pin.m))
M.tick(0.02, 2)
-- its texture is placed at the cursor
local pinTex
for _, t in ipairs(M.textures) do
  if t.atlas == "Waypoint-MapPin-Untracked" and t.shown then pinTex = t end
end
check(pinTex ~= nil, "the pin is drawn")
local pt = pinTex and pinTex.points[1]
check(pt and near(pt[4], 400, 0.6) and near(pt[5], -250, 0.6), "where it was put: " .. tostring(pt and pt[4]) .. "," .. tostring(pt and pt[5]))
M.at(view, 405, 253)
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
check(#GussoMapDB.pins == 0, "Ctrl+click on it takes it away")
M.ctrl = false

-- a pin clicked: the game's waypoint on it, and off again
M.ctrl = true
M.at(view, 420, 260)
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
M.ctrl = false
M.tick(0.02, 2)
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
check(M.waypoint and M.tracked, "click on a pin: waypoint and its arrow")
M.fire("USER_WAYPOINT_UPDATED")
M.tick(0.02, 2)
local tracked
for _, t in ipairs(M.textures) do
  if t.atlas == "Waypoint-MapPin-Tracked" and t.shown then tracked = true end
end
check(tracked, "the pin shows it's the waypoint")
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
check(M.waypoint == nil and not M.tracked, "clicked again: waypoint off")
-- when the game doesn't allow waypoints, the click does nothing
M.pinRule = true
view.scripts.OnMouseDown(view, "LeftButton")
view.scripts.OnMouseUp(view, "LeftButton")
check(M.waypoint == nil, "no waypoint where the game rule forbids it")
M.pinRule = false
-- hovering the pin: a tooltip
M.tick(0.05, 3)
check(GameTooltip.shown and GameTooltip.lines[1] == "Pin", "a tooltip over the pin")

-- the group: a party member on the map in its class colour
M.group.party1 = { name = "Friend", map = 1411, x = 0.6, y = 0.6 }
M.fire("GROUP_ROSTER_UPDATE")
M.tick(0.02, 3)
local dots = 0
for _, t in ipairs(M.textures) do
  if t.file == "Interface\\AddOns\\GussoMap\\Media\\Dot" and t.shown then dots = dots + 1 end
end
check(dots == 1, "a party member's dot")

-- you: the arrow, turned your way
local me
for _, t in ipairs(M.textures) do
  if t.file == "Interface\\AddOns\\GussoMap\\Media\\Player" then me = t end
end
check(me and me.shown and near(me.rotation, 0.5), "your arrow, turned the way you face")

-- close and open again within a minute: the same view
local keep = { view.hs, view.vs, canvas.scale }
f:Hide()
check(not f:IsShown(), "closes")
M.tick(0.5, 10)  -- (not shown: no updates)
M.now = M.now + 30
GussoMap_Toggle()
check(near(view.hs, keep[1], 1e-6) and near(view.vs, keep[2], 1e-6) and near(canvas.scale, keep[3], 1e-9), "opened within a minute: the view you left")
f:Hide()
M.now = M.now + 61
M.pos = { 0.2, 0.3 }
GussoMap_Toggle()
local s3 = canvas.scale
local cx3 = view.hs + vw / (2 * s3)
check(near(cx3, (0.33 + 0.04 * 0.2) * 1002, 0.01), "after a minute: on you again")

-- in a city: at the city's size
f:Hide()
M.now = M.now + 61
M.best, M.pos = 1454, { 0.5, 0.5 }
GussoMap_Toggle()
local cityW = 0.014 * 1002
local cityFit = math.min(vw / cityW, vh / (0.021 * 668)) * 0.92
local lo, hi = math.min(vw / 1002, vh / 668) * 0.9, math.max(vw, vh) / 10
check(near(canvas.scale, math.max(lo, math.min(hi, cityFit)), 1e-6), "in Orgrimmar: at its size")
M.tick(0.02, 60)
local cityTiles = 0
for _, t in ipairs(M.textures) do
  if type(t.file) == "number" and t.file >= 1999901 and t.file <= 1999912 and t.shown then cityTiles = cityTiles + 1 end
end
check(cityTiles == 12, "Orgrimmar's own map drawn (" .. cityTiles .. ")")
-- in a micro map (a building): at its zone's size
f:Hide()
M.now = M.now + 61
M.best, M.pos = 2001, { 0.5, 0.5 }
GussoMap_Toggle()
check(near(canvas.scale, fit, 1e-6), "in a building: at its zone's size")
-- in an instance: on its zone, no arrow
f:Hide()
M.now = M.now + 61
M.best, M.pos = 2000, nil
GussoMap_Toggle()
M.tick(0.02, 3)
check(not me.shown, "in an instance: no arrow")
check(#M.errors == 0, "no errors")
M.best, M.pos = 1411, { 0.5, 0.4 }

-- combat: M can't be rebound then; it's done after
M.combat = true
SlashCmdList.GUSSOMAP("m")
check(GussoMapDB.bindM == false and M.overrides.M == "GUSSOMAP_TOGGLE", "in combat: the change waits")
M.combat = false
M.fire("PLAYER_REGEN_ENABLED")
check(M.overrides.M == nil, "after combat: M is Blizzard's map again")
SlashCmdList.GUSSOMAP("m")
check(M.overrides.M == "GUSSOMAP_TOGGLE", "and back")
-- in a battleground (or an arena): M opens Blizzard's map - it shows you there, this one can't; out of it: this one
M.instance, M.instanceKind = true, "pvp"
M.fire("PLAYER_ENTERING_WORLD")
check(M.overrides.M == nil, "in a battleground: M opens Blizzard's map")
GussoMapAPI.Set("pvpGameMap", false)
check(M.overrides.M == "GUSSOMAP_TOGGLE", "... unless you'd have this one there too")
GussoMapAPI.Set("pvpGameMap", true)
check(M.overrides.M == nil, "... and back")
M.instanceKind = "arena"
M.fire("PLAYER_ENTERING_WORLD")
check(M.overrides.M == nil, "in an arena too")
M.instance, M.instanceKind = false, nil
M.fire("PLAYER_ENTERING_WORLD")
check(M.overrides.M == "GUSSOMAP_TOGGLE", "out of it: M opens Gusso Map again")
M.instance, M.instanceKind = true, "party"
M.fire("PLAYER_ENTERING_WORLD")
check(M.overrides.M == "GUSSOMAP_TOGGLE", "in a dungeon: Gusso Map, as ever")
M.instance, M.instanceKind = false, nil
M.fire("PLAYER_ENTERING_WORLD")
-- you bind the world map to another key: that one opens Gusso Map
M.bindings.TOGGLEWORLDMAP = { "N" }
M.fire("UPDATE_BINDINGS")
check(M.overrides.N == "GUSSOMAP_TOGGLE" and M.overrides.M == nil, "a new world map key follows")
M.bindings.TOGGLEWORLDMAP = { "M" }
M.fire("UPDATE_BINDINGS")

-- maximize and back
local mm
for _, fr in ipairs(M.frames) do
  if fr.normalAtlas == "RedButton-Expand" then mm = fr end
end
check(mm ~= nil, "a full-screen button")
mm:Click()
check(GussoMapDB.max == true and f:GetWidth() > 1800, "full screen")
M.tick(0.02, 3)
mm:Click()
check(GussoMapDB.max == false and f:GetWidth() < 1300, "and back")

-- a guard's directions: the game's flag on this map too (or the arrow toward it at the edge), gone
-- when you get there, when the game takes it away or on a click; asked anew, back
do
  local poi
  C_GossipInfo = {
    GetPoiForUiMapID = function(m) return poi and poi.m == m and poi.id or nil end,
    GetPoiInfo = function(m, id)
      if poi and poi.m == m and poi.id == id then
        return { name = poi.name, textureIndex = 7, position = CreateVector2D(poi.x, poi.y), inBattleMap = false }
      end
    end,
  }
  C_Map.GetMapWorldSize = function() return 1000, 700 end
  C_Minimap = C_Minimap or {}
  C_Minimap.GetPOITextureCoords = function() return 0.5, 0.5625, 0, 0.0625 end
  local O = ns.Over
  local best, pos = M.best, M.pos
  M.best, M.pos = 1454, { 0.30, 0.40 }
  local function seen()
    return O.gp:IsShown() or (O.edges.gossip ~= nil and O.edges.gossip.on == true)
  end
  M.fire("DYNAMIC_GOSSIP_POI_UPDATED")
  check(O.gossip == nil and not seen(), "no directions asked: no flag")
  poi = { m = 1454, id = 3, x = 0.60, y = 0.70, name = "Bank of Orgrimmar" }
  M.fire("DYNAMIC_GOSSIP_POI_UPDATED")
  check(O.gossip ~= nil and O.gossip.name == "Bank of Orgrimmar" and seen(), "a guard's directions: the flag (or its arrow)")
  check(O.gp.file == "Interface\\Minimap\\POIIcons", "the game's own icon for it")
  M.pos = { 0.32, 0.41 }
  M.tick(1.1)
  check(O.gossip ~= nil, "still there on the way")
  M.pos = { 0.605, 0.70 }
  M.tick(1.1)
  check(O.gossip == nil and not seen(), "there: gone")
  M.pos = { 0.30, 0.40 }
  M.tick(1.1)
  check(O.gossip == nil, "and stays gone, walking off")
  M.fire("DYNAMIC_GOSSIP_POI_UPDATED")
  check(O.gossip ~= nil and seen(), "asked again: back")
  O.dismissGossip()
  check(O.gossip == nil and not seen(), "clicked away")
  M.fire("DYNAMIC_GOSSIP_POI_UPDATED")
  poi = nil
  M.fire("DYNAMIC_GOSSIP_POI_UPDATED")
  check(O.gossip == nil and not seen() and O.gossipTicker == nil, "the game takes it away: gone, nothing left checking")
  M.best, M.pos = best, pos
end

-- /gmap
SlashCmdList.GUSSOMAP("pins")
check(M.chat[#M.chat]:find(" pins"), "/gmap pins")
SlashCmdList.GUSSOMAP("clearpins")
check(#GussoMapDB.pins == 0, "/gmap clearpins")
SlashCmdList.GUSSOMAP("")
check(not f:IsShown(), "/gmap toggles")
SlashCmdList.GUSSOMAP("help")
check(M.chat[#M.chat]:find("/gmap reset"), "help line")
check(GussoMapAPI and GussoMapAPI.Get("bindM") == true, "API for Gusso Echo")

check(#M.errors == 0, "no errors at all")
print(("%d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
