-- Gusso Map: places, from the game's tables (OpenMapData: OpenMap's, MIT) and Questie's database.
--   dungeon and raid entrances: their levels in your colours; a click opens the dungeon's own map
--   flight masters of your faction: learned ones green, the rest grey; a click on one, then another:
--     the route along the real flight paths and how long it takes (your own flights' times when
--     you've flown them, else the path's length at 30 yards a second)
--   boats and zeppelins: a click takes the map to the other end; their routes (a setting)
--   townsfolk and rare mobs from Questie's NPCs: each kind a setting, all off at first

local _, ns = ...
local Geo, View, V, UI, Marks, Map, Over, Hover = ns.Geo, ns.View, ns.V, ns.UI, ns.Marks, ns.Map, ns.Over, ns.Hover
local plain, call, clamp, sound = ns.plain, ns.call, ns.clamp, ns.sound
local MEDIA = ns.MEDIA

local P = {}
ns.Places = P

for k, v in pairs({ dungeons = true, flight = true, boats = true, zeppelins = true, routes = false }) do
  ns.DEFAULTS[k] = v
end

local function levelText(lo, hi)
  hi = hi or lo
  return lo == hi and tostring(lo) or (lo .. "-" .. hi)
end
P.levelText = levelText

-- 1 boss, 2-4 bossovia, 5 bossov
local function plural(n, one, few, many)
  if n == 1 then return one elseif n >= 2 and n <= 4 then return few end
  return many
end
P.plural = plural

local function clock(secs)
  return ("%d:%02d"):format(math.floor(secs / 60), math.floor(secs % 60))
end

---------------------------------------------------------------------------------------------------
-- lines on the map (a flight's route, a ship's way): in world units on the canvas, as thick on the
-- screen at every zoom
---------------------------------------------------------------------------------------------------
local Lines = { sets = {} }
P.Lines = Lines

function Lines.new(level)
  local set = { level = level, lines = {}, n = 0 }
  Lines.sets[#Lines.sets + 1] = set
  return set
end

function Lines.add(set, x1, y1, x2, y2, px, r, g, b, a, sub)
  if not UI.canvas then return end
  local f = set.frame
  if not f then
    f = CreateFrame("Frame", nil, UI.canvas)
    f:SetAllPoints(UI.canvas)
    f:SetFrameLevel(UI.canvas:GetFrameLevel() + set.level)
    set.frame = f
  end
  if not f.CreateLine then return end
  set.n = set.n + 1
  local l = set.lines[set.n]
  if not l then
    l = f:CreateLine(nil, "ARTWORK")
    set.lines[set.n] = l
  end
  l:SetDrawLayer("ARTWORK", sub or 0)
  l:SetColorTexture(r, g, b, a or 1)
  l:SetStartPoint("TOPLEFT", UI.canvas, x1, -y1)
  l:SetEndPoint("TOPLEFT", UI.canvas, x2, -y2)
  l.gmPx = px
  l:SetThickness(px / V.s)
  l:Show()
  return l
end

function Lines.clear(set)
  for i = 1, set.n do set.lines[i]:Hide() end
  set.n = 0
end

local lineScale
table.insert(ns.hooks.view, function()
  if lineScale == V.s then return end
  lineScale = V.s
  for _, set in ipairs(Lines.sets) do
    for i = 1, set.n do
      local l = set.lines[i]
      l:SetThickness(l.gmPx / V.s)
    end
  end
end)

---------------------------------------------------------------------------------------------------
-- a small menu at a point of the map (a dungeon's wings ...): it goes when the mouse leaves it
---------------------------------------------------------------------------------------------------
local menu
function P.menu(px, py, entries)
  local f = menu
  if not f then
    f = CreateFrame("Frame", nil, UI.frame)
    f:SetFrameLevel(UI.over:GetFrameLevel() + 66)
    f:EnableMouse(true)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    bg:SetColorTexture(0.04, 0.04, 0.05, 0.94)
    local rim = f:CreateTexture(nil, "BORDER")
    rim:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    rim:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    rim:SetHeight(1)
    rim:SetColorTexture(1, 0.82, 0, 0.6)
    f.rows = {}
    f:SetScript("OnUpdate", function(self, dt)
      if self:IsMouseOver() then
        self.away = 0
      else
        self.away = (self.away or 0) + dt
        if self.away > 0.7 then self:Hide() end
      end
    end)
    f:Hide()
    menu = f
    table.insert(Hover.blockers, f)
  end
  local width = 120
  for i, e in ipairs(entries) do
    local row = f.rows[i]
    if not row then
      row = CreateFrame("Button", nil, f)
      row:SetHeight(18)
      row:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -4 - (i - 1) * 18)
      row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4 - (i - 1) * 18)
      row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
      row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.text:SetPoint("LEFT", row, "LEFT", 6, 0)
      row:SetScript("OnClick", function(self)
        f:Hide()
        if self.fn then self.fn() end
      end)
      f.rows[i] = row
    end
    row.text:SetText(e.text)
    row.text:SetTextColor(e.r or 1, e.g or 1, e.b or 1)
    -- (a disabled entry: a title, or what can't be done now, greyed by its colour)
    row.fn = not e.disabled and e.fn or nil
    row:SetEnabled(not e.disabled)
    row:Show()
    width = math.max(width, (row.text:GetStringWidth() or 100) + 24)
  end
  for i = #entries + 1, #f.rows do f.rows[i]:Hide() end
  local h = 8 + #entries * 18
  f:SetSize(width, h)
  local x = clamp(px + 10, 4, math.max(4, V.w - width - 4))
  local y = clamp(py - 6, 4, math.max(4, V.h - h - 4))
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UI.over, "TOPLEFT", x, -y)
  f.away = 0
  f:Show()
  sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
end

---------------------------------------------------------------------------------------------------
-- dungeon and raid entrances
---------------------------------------------------------------------------------------------------
local Dg = {}

-- entrances OpenMap's tables don't have (WoW Forever's new raids), on their zones' maps where Leatrix Maps'
-- icons have them; a raid entered from two zones has both. Put in OpenMap's list (unless it has that raid on
-- that map already), so the rest of Gusso Map has them too: the search, the quests' way to a dungeon
local MORE_ENTRANCES = {
  { nil, 0.898, 0.327, { { 2981, "Hyjal Summit", true, 60, 60 } }, map = 2482 },       -- Mount Hyjal
  { nil, 0.689, 0.625, { { 3052, "The Barrow Deeps", true, 60, 60 } }, map = 2482 },   -- Mount Hyjal
  { nil, 0.498, 0.472, { { 3052, "The Barrow Deeps", true, 60, 60 } }, map = 1452 },   -- Winterspring
}
P.MORE_ENTRANCES = MORE_ENTRANCES
do
  local places = ns.MapPlaces
  if places and type(places.instances) == "table" then
    for _, add in ipairs(MORE_ENTRANCES) do
      local have = false
      for _, e in ipairs(places.instances) do
        for _, inst in ipairs(type(e[4]) == "table" and e[4] or {}) do
          if inst[1] == add[4][1][1] and e.map == add.map then have = true end
        end
      end
      if not have then places.instances[#places.instances + 1] = add end
    end
  end
end

-- an entrance's levels: its dungeons' (a raid's only where it's all raids), and whether it's raids
local function entranceLevels(list)
  local raid = true
  for _, inst in ipairs(list) do
    if not inst[3] then raid = false end
  end
  local lo, hi
  for _, inst in ipairs(list) do
    if inst[4] and (raid or not inst[3]) then
      lo = math.min(lo or inst[4], inst[4])
      hi = math.max(hi or 0, inst[5] or inst[4])
    end
  end
  return lo, hi, raid
end

function P.entrancePoint(e)
  if e.map then return Geo.toWorld(e.map, e[2], e[3]) end
  if e[1] then return Geo.fromYards(e[1], e[2], e[3]) end
end

function P.instanceColor(inst)
  if inst[4] then return ns.levelColor(inst[4], inst[5] or inst[4]) end
  return 1, 0.82, 0
end

local function dungeonTip(set, items, tip)
  for n, it in ipairs(items) do
    if n > 1 then tip:AddLine(" ") end
    for _, inst in ipairs(it.list) do
      tip:AddLine(inst[2] .. (inst[3] and "  |cffff8040(raid)|r" or ""), 1, 0.82, 0)
      if inst[4] then tip:AddLine("Level " .. levelText(inst[4], inst[5]), P.instanceColor(inst)) end
      local bosses = ns.MapPlaces.bosses and ns.MapPlaces.bosses[inst[1]]
      if bosses and #bosses > 0 then
        tip:AddLine(#bosses .. " " .. plural(#bosses, "boss", "bosses", "bosses"), 0.75, 0.75, 0.75)
      end
    end
  end
  tip:AddLine(#items[1].list > 1 and "Click: choose a wing, then its map" or "Click: the dungeon's map and bosses", 0.6, 0.8, 1)
end

local function dungeonClick(set, it)
  local list = it.list
  if not ns.Dungeon then return end
  if #list == 1 then
    ns.Dungeon.open(list[1])
    return true
  end
  local entries = {}
  for _, inst in ipairs(list) do
    local r, g, b = P.instanceColor(inst)
    entries[#entries + 1] = {
      text = inst[2] .. (inst[4] and ("  (" .. levelText(inst[4], inst[5]) .. ")") or "") .. (inst[3] and "  raid" or ""),
      r = r, g = g, b = b,
      fn = function() ns.Dungeon.open(inst) end,
    }
  end
  local px, py = it.px, it.py
  if not px then px, py = View.toView(it.wx, it.wy) end
  P.menu(px, py, entries)
  return true
end

Dg.set = Marks.new("dungeons", { level = 22, minZoom = 0.95, hit = 13, tip = dungeonTip, click = dungeonClick })

function Dg.build()
  local items = {}
  local places = ns.MapPlaces
  for _, e in ipairs(places and places.instances or {}) do
    local wx, wy = P.entrancePoint(e)
    if wx then
      local lo, hi, raid = entranceLevels(e[4])
      local r, g, b = 1, 0.82, 0
      if lo then r, g, b = ns.levelColor(lo, hi) end
      items[#items + 1] = {
        wx = wx, wy = wy, atlas = raid and "raid" or "dungeon", size = 24, list = e[4],
        under = { tex = MEDIA .. "Glow", size = 44, r = r, g = g, b = b, a = 0.6 },
        label = lo and levelText(lo, hi), lr = r, lg = g, lb = b,
      }
    end
  end
  Dg.level = plain(UnitLevel("player"))
  Marks.setItems(Dg.set, items)
end

---------------------------------------------------------------------------------------------------
-- flight masters
---------------------------------------------------------------------------------------------------
local SPEED = 30                       -- yards a second (a flight, roughly)
local LEARNED = { CURRENT = true, REACHABLE = true, UNREACHABLE = true }
local FL = { at = {}, edges = nil, sel = nil, taxi = {}, watch = 0 }
P.Flights = FL

local function nodes() return ns.MapFlights and ns.MapFlights.nodes or {} end

-- the nodes' short names: "Orgrimmar" of "Orgrimmar, Durotar"
local function short(name) return name:match("^[^,]+") or name end

local function myFaction()
  local f = plain(call(UnitFactionGroup, "player"))
  return f == "Horde" and 2 or f == "Alliance" and 1 or 3
end

function FL.usable(id)
  local n = nodes()[id]
  if not (n and n[5] and bit.band(n[5], myFaction()) ~= 0) then return false end
  if n[6] then
    local _, cls = UnitClass("player")
    return plain(cls) == n[6]
  end
  return true
end

-- the flight masters this character has learned, by name: what flight masters' maps showed. Kept
-- by character: in Forever by its name and surname (unique in the whole region; one's characters
-- often share a first name), elsewhere by its name and realm
function FL.learned()
  local db = ns.db()
  if not db then return {} end
  if FL.mine then return FL.mine end
  local name, surname = call(UnitName, "player")
  name, surname = plain(name), plain(surname)
  if type(name) ~= "string" or name == "" then return {} end
  db.flightsKnown = db.flightsKnown or {}
  local known = db.flightsKnown
  local old = { name }   -- (how it was kept before: the name alone, or with the realm)
  local key
  for _, fn in ipairs({ GetRealmName, GetNormalizedRealmName }) do
    local realm = plain(call(fn))
    if type(realm) == "string" and realm ~= "" then
      old[#old + 1] = name .. "-" .. realm
      key = key or (name .. "-" .. realm)
      if known[name .. "-" .. realm] then key = name .. "-" .. realm end
    end
  end
  key = key or name
  if type(surname) == "string" and surname ~= "" then
    key = name .. " " .. surname
    -- (kept under the first name before: the first of its characters to come along takes it)
    if not known[key] then
      for _, k in ipairs(old) do
        if known[k] then
          known[key], known[k] = known[k], nil
          break
        end
      end
    end
  end
  local t = known[key]
  if not t then
    t = {}
    known[key] = t
  end
  FL.mine = t
  return t
end

function FL.known(id)
  local n = nodes()[id]
  return n and FL.learned()[n[1]] and true or false
end

local function edges()
  if not FL.edges then
    FL.edges = {}
    for _, path in ipairs(ns.MapFlights and ns.MapFlights.paths or {}) do
      local list = FL.edges[path[1]]
      if not list then
        list = {}
        FL.edges[path[1]] = list
      end
      list[#list + 1] = path
    end
  end
  return FL.edges
end

-- the shortest route by the paths' lengths; knownOnly: through learned flight masters only
function FL.route(from, to, knownOnly)
  local dist, prev, via, done = { [from] = 0 }, {}, {}, {}
  local E = edges()
  while true do
    local best, bd
    for id, d in pairs(dist) do
      if not done[id] and (not bd or d < bd) then best, bd = id, d end
    end
    if not best then return end
    if best == to then break end
    done[best] = true
    for _, path in ipairs(E[best] or {}) do
      local nxt = path[2]
      if FL.usable(nxt) and (not knownOnly or nxt == to or FL.known(nxt)) then
        local nd = bd + path[3]
        if not dist[nxt] or nd < dist[nxt] then dist[nxt], prev[nxt], via[nxt] = nd, best, path end
      end
    end
  end
  local legs, id = {}, to
  while id ~= from do
    table.insert(legs, 1, via[id])
    id = prev[id]
  end
  return legs
end

-- a leg's time: measured on your flights, else from its length
function FL.legTime(path)
  local N = nodes()
  local a, b = N[path[1]], N[path[2]]
  local db = ns.db()
  local t = db and db.flightTimes and a and b and db.flightTimes[a[1] .. "|" .. b[1]]
  return t or path[3] / SPEED, t ~= nil
end

function FL.total(legs)
  local total, measured = 0, true
  for _, path in ipairs(legs) do
    local t, m = FL.legTime(path)
    total = total + t
    measured = measured and m
  end
  return total, measured
end

local function flightTip(set, items, tip)
  local it = items[1]
  local n = nodes()[it.node]
  tip:AddLine(n[1], 1, 0.82, 0)
  tip:AddLine(FL.known(it.node) and "Known" or "Not known yet", 0.75, 0.75, 0.75)
  local sel = FL.sel
  if sel and sel ~= it.node then
    local legs = FL.route(sel, it.node, true) or FL.route(sel, it.node, false)
    if legs then
      local total, measured = FL.total(legs)
      tip:AddLine("From " .. short(nodes()[sel][1]) .. ": " .. (measured and "" or "about ") .. clock(total), 1, 1, 1)
    end
    tip:AddLine("Click: show the route", 0.6, 0.8, 1)
  elseif sel == it.node then
    tip:AddLine("Click another flight master: the route. Click here: cancel", 0.6, 0.8, 1, true)
  else
    tip:AddLine("Click, then click another: the route and flight time", 0.6, 0.8, 1, true)
  end
end

FL.set = Marks.new("flights", { level = 21, minZoom = 1.6, hit = 11, tip = flightTip })
FL.selSet = Marks.new("flightSel", { level = 23, minZoom = 1.6, hit = 0 })
FL.lines = Lines.new(9)

function FL.build()
  local items = {}
  local known = FL.learned()
  for id, n in pairs(nodes()) do
    if FL.usable(id) then
      local wx, wy = Geo.fromYards(n[2], n[3], n[4])
      if wx then
        FL.at[id] = { wx, wy }
        local k = known[n[1]] and true or false
        items[#items + 1] = {
          wx = wx, wy = wy, node = id, atlas = "Taxi_Frame_Green", tex = "Interface\\TaxiFrame\\UI-Taxi-Icon-Green",
          size = k and 20 or 16, desat = not k, a = k and 1 or 0.9,
          under = { atlas = "Taxi_Frame_Green", tex = "Interface\\TaxiFrame\\UI-Taxi-Icon-Green", size = k and 25 or 20,
            r = 0, g = 0, b = 0, a = k and 0.75 or 0.6 },
        }
      end
    end
  end
  Marks.setItems(FL.set, items)
end

-- the route's caption beside where it ends
local function caption()
  if not FL.cap then
    local f = CreateFrame("Frame", nil, UI.over)
    f:SetAllPoints(UI.over)
    f:SetFrameLevel(UI.over:GetFrameLevel() + 46)
    local fs = f:CreateFontString(nil, "OVERLAY", ns.font("GameFontNormalOutline", "GameFontNormal"))
    fs:SetJustifyH("LEFT")
    FL.cap = fs
  end
  return FL.cap
end

function FL.placeCaption()
  local fs = FL.cap
  if not fs or not FL.to then return end
  local p = FL.at[FL.to]
  if not p then return end
  local px, py = View.toView(p[1], p[2])
  fs:ClearAllPoints()
  fs:SetPoint("LEFT", UI.over, "TOPLEFT", px + 16, -py)
end

function FL.clear()
  Lines.clear(FL.lines)
  if FL.cap then FL.cap:Hide() end
  FL.sel, FL.to = nil, nil
  Marks.setItems(FL.selSet, {})
end

function FL.select(id)
  FL.clear()
  FL.sel = id
  local p = FL.at[id]
  Marks.setItems(FL.selSet, { { wx = p[1], wy = p[2], tex = MEDIA .. "Ring", size = 34, r = 1, g = 0.85, b = 0.3 } })
end

function FL.show(from, to)
  FL.clear()
  local N = nodes()
  local legs = FL.route(from, to, true)
  local knownOnly = legs ~= nil and FL.known(from) and FL.known(to)
  legs = legs or FL.route(from, to, false)
  if not legs then
    ns.say("no flight from " .. N[from][1] .. " to " .. N[to][1])
    return
  end
  local cont = N[from][2]
  local alpha = knownOnly and 0.95 or 0.55
  for _, path in ipairs(legs) do
    local p = path[5]
    local px, py = Geo.fromYards(cont, p[1], p[2])
    for k = 3, #p, 2 do
      local x, y = Geo.fromYards(cont, p[k], p[k + 1])
      if px and x then
        Lines.add(FL.lines, px, py, x, y, 4.5, 0.18, 0.11, 0.03, alpha * 0.75, 0)
        Lines.add(FL.lines, px, py, x, y, 2.2, 0.98, 0.8, 0.36, alpha, 1)
      end
      px, py = x, y
    end
  end
  local total, measured = FL.total(legs)
  local stops = #legs - 1
  local fs = caption()
  fs:SetText(("%s > %s  |cffffffff%s%s|r%s%s"):format(short(N[from][1]), short(N[to][1]), measured and "" or "about ", clock(total),
    stops > 0 and ("  |cffaaaaaa(" .. stops .. " " .. plural(stops, "stop", "stops", "stops") .. ")|r") or "",
    knownOnly and "" or "\n|cffff8060through flight paths you don't know|r"))
  fs:Show()
  FL.to = to
  FL.placeCaption()
  local a, b = FL.at[from], FL.at[to]
  Marks.setItems(FL.selSet, {
    { wx = a[1], wy = a[2], tex = MEDIA .. "Ring", size = 30, r = 1, g = 0.85, b = 0.3, a = 0.8 },
    { wx = b[1], wy = b[2], tex = MEDIA .. "Ring", size = 34, r = 1, g = 0.85, b = 0.3 },
  })
  sound("UI_MAP_WAYPOINT_CONTROL_CLICK")
end

FL.set.click = function(set, it)
  local id = it.node
  if FL.sel == id then
    FL.clear()
  elseif FL.sel then
    FL.show(FL.sel, id)
  else
    FL.select(id)
  end
  sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
  return true
end

-- a flight master's map: the ones you've learned, and where you are (for timing the flight)
function FL.onTaxiMap()
  local t = FL.learned()
  local n = tonumber(plain(call(NumTaxiNodes))) or 0
  local here
  for i = 1, n do
    local name, kind = plain(call(TaxiNodeName, i)), plain(call(TaxiNodeGetType, i))
    if type(name) == "string" and LEARNED[kind] then t[name] = true end
    if kind == "CURRENT" then here = name end
  end
  FL.taxi.here = here
  if UI.frame then FL.build() end
end

-- your own flights timed: a direct one's time is that leg's from now on
local function watch(token)
  if token ~= FL.watch then return end
  local taxi = FL.taxi
  if plain(call(UnitOnTaxi, "player")) then
    taxi.flying = taxi.flying or GetTime()
  elseif taxi.flying then
    local secs = GetTime() - taxi.flying
    local db = ns.db()
    if db and taxi.from and taxi.to and taxi.direct and secs > 5 then
      db.flightTimes = db.flightTimes or {}
      db.flightTimes[taxi.from .. "|" .. taxi.to] = math.floor(secs + 0.5)
    end
    FL.taxi = {}
    return
  elseif GetTime() - (taxi.asked or 0) > 10 then
    FL.taxi = {}
    return
  end
  C_Timer.After(0.5, function() watch(token) end)
end

function FL.onTakeTaxi(index)
  FL.watch = FL.watch + 1
  local taxi = FL.taxi
  local hops = GetNumRoutes and plain(call(GetNumRoutes, index))
  taxi.from, taxi.to, taxi.flying, taxi.asked = taxi.here, plain(call(TaxiNodeName, index)), nil, GetTime()
  taxi.direct = hops == 1
  local token = FL.watch
  C_Timer.After(0.5, function() watch(token) end)
end

---------------------------------------------------------------------------------------------------
-- boats and zeppelins
---------------------------------------------------------------------------------------------------
local TR = {}
local DOCK = {
  boat = { atlas = "Ships_CargoShip-Map", tex = "Interface\\Icons\\INV_Misc_Spyglass_02", name = "Boat", setting = "boats" },
  airship = { atlas = "Ships_CargoShip-Map", tex = "Interface\\Icons\\INV_Misc_Spyglass_02", name = "Airship", setting = "boats" },
  zeppelin = { atlas = "vehicle-air-horde", tex = "Interface\\Vehicles\\SeatIndicator\\Vehicle-HordeZeppelin", name = "Zeppelin", setting = "zeppelins" },
}
local AWAY = { [2991] = 2521 }   -- (Zephras Isle: its own continent, not on this map)

local function dockTip(set, items, tip)
  local it = items[1]
  tip:AddLine(DOCK[it.kind].name, 1, 0.82, 0)
  if it.route then tip:AddLine(it.route, 1, 1, 1) end
  if it.to then
    local chain = Geo.chain(it.to[1], it.to[2])
    local name = Geo.name(chain[#chain])
    if name and #chain >= 3 then tip:AddLine("To: " .. name, 1, 1, 1) end
    tip:AddLine("Click: jump to the other end", 0.6, 0.8, 1)
  elseif it.away then
    tip:AddLine("To: " .. (Geo.name(it.away) or "Zephras Isle") .. " (off this map)", 0.8, 0.8, 0.8)
  end
end

local function dockClick(set, it)
  if not it.to then return end
  local wx, wy = it.to[1], it.to[2]
  View.glide(wx, wy, math.max(V.s, View.fitWorld() * 6))
  Over.startPing(wx, wy)
  sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
  return true
end

TR.boats = Marks.new("boats", { level = 19, minZoom = 1.6, hit = 12, tip = dockTip, click = dockClick })
TR.zeppelins = Marks.new("zeppelins", { level = 19, minZoom = 1.6, hit = 12, tip = dockTip, click = dockClick })
TR.lines = Lines.new(7)

function TR.build()
  local places = ns.MapPlaces
  local faction = plain(call(UnitFactionGroup, "player"))
  local out = { boats = {}, zeppelins = {} }
  for _, d in ipairs(places and places.transports or {}) do
    local look = DOCK[d[1]]
    local wx, wy = Geo.fromYards(d[3], d[4], d[5])
    if look and wx and (not d.faction or d.faction == faction) then
      local it = { wx = wx, wy = wy, kind = d[1], route = d[2], atlas = look.atlas, tex = look.tex, size = 26,
        under = { tex = MEDIA .. "Glow", size = 34, r = 0, g = 0, b = 0, a = 0.45 } }
      if d[6] then
        local tx, ty = Geo.fromYards(d[6], d[7], d[8])
        if tx then it.to = { tx, ty } end
        it.away = AWAY[d[6]]
      end
      local list = out[look.setting]
      list[#list + 1] = it
    end
  end
  Marks.setItems(TR.boats, out.boats)
  Marks.setItems(TR.zeppelins, out.zeppelins)
end

-- the ways they go: dock to dock, as the game's tables have them
local SAIL_COLOR = { boat = { 0.55, 0.82, 1 }, airship = { 0.55, 0.82, 1 }, zeppelin = { 1, 0.62, 0.3 } }
function TR.routes()
  Lines.clear(TR.lines)
  local db = ns.db()
  if not (db and db.routes) then return end
  for _, s in ipairs(ns.MapPlaces and ns.MapPlaces.sailings or {}) do
    local look, c = DOCK[s[1]], SAIL_COLOR[s[1]]
    if look and c and db[look.setting] then
      for _, piece in ipairs(s[3]) do
        local cont, pts = piece[1], piece[2]
        local px, py = Geo.fromYards(cont, pts[1], pts[2])
        for k = 3, #pts, 2 do
          local x, y = Geo.fromYards(cont, pts[k], pts[k + 1])
          if px and x then
            Lines.add(TR.lines, px, py, x, y, 3.5, 0.05, 0.05, 0.08, 0.35, 0)
            Lines.add(TR.lines, px, py, x, y, 1.6, c[1], c[2], c[3], 0.85, 1)
          end
          px, py = x, y
        end
      end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- townsfolk and rare mobs, from Questie's NPCs (as OpenMap's Townsfolk.lua reads them): each kind
-- built the first time it's turned on, a few hundred NPCs a frame
---------------------------------------------------------------------------------------------------
local TF = { built = {}, tries = 0 }
P.Townsfolk = TF
local KINDS = {
  { key = "tfVendor", name = "Vendors", flag = "VENDOR", zoom = 8, tex = "Interface\\GossipFrame\\VendorGossipIcon", size = 14 },
  { key = "tfRepair", name = "Repairs", flag = "REPAIR", zoom = 6, tex = "Interface\\Minimap\\Tracking\\Repair", size = 16 },
  { key = "tfInnkeeper", name = "Innkeepers", flag = "INNKEEPER", zoom = 4, tex = "Interface\\Minimap\\Tracking\\Innkeeper", size = 16 },
  { key = "tfBanker", name = "Bankers", flag = "BANKER", zoom = 6, tex = "Interface\\Minimap\\Tracking\\Banker", size = 16 },
  { key = "tfMailbox", name = "Mailboxes", mailbox = true, zoom = 6, tex = "Interface\\Minimap\\Tracking\\Mailbox", size = 16 },
  { key = "tfAuctioneer", name = "Auctioneers", flag = "AUCTIONEER", zoom = 6, tex = "Interface\\Minimap\\Tracking\\Auctioneer", size = 16 },
  { key = "tfStable", name = "Stable masters", flag = "STABLEMASTER", zoom = 6, tex = "Interface\\Minimap\\Tracking\\StableMaster", size = 16 },
  { key = "tfClassTrainer", name = "Class trainers", flag = "TRAINER", class = true, zoom = 6, tex = "Interface\\Minimap\\Tracking\\Class", size = 16 },
  { key = "tfProfTrainer", name = "Profession trainers", flag = "TRAINER", profession = true, zoom = 8, tex = "Interface\\Minimap\\Tracking\\Profession", size = 14 },
  { key = "tfSpirit", name = "Spirit healers", ids = { [6491] = true }, zoom = 3, hostile = true, atlas = "poi-soulspiritghost", tex = "Interface\\Minimap\\ObjectIcons", size = 18 },
  { key = "tfRare", name = "Rare mobs", rare = true, zoom = 3, hostile = true, atlas = "VignetteKillElite", tex = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", size = 18 },
}
P.TOWNSFOLK = KINDS
local RANK = { [2] = "Rare Elite", [4] = "Rare" }
local CLASS_EN = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
  SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }
local WANDER = 6                       -- (more spawns than this in a zone: an NPC that walks about, one icon)

for _, k in ipairs(KINDS) do ns.DEFAULTS[k.key] = false end

local function tfTip(set, items, tip)
  for i, it in ipairs(items) do
    if i > 4 then break end
    local n = it.npc
    tip:AddLine(n.name, 1, 0.82, 0)
    if n.sub then tip:AddLine(n.sub, 1, 1, 1) end
    local lv = n.min and levelText(n.min, n.max)
    if lv or n.rank then tip:AddLine(((lv and ("Level " .. lv)) or "") .. (n.rank and ("  " .. n.rank) or ""), 0.8, 0.8, 0.8) end
  end
end

for _, k in ipairs(KINDS) do
  k.set = Marks.new(k.key, { level = k.rare and 17 or 14, minZoom = k.zoom, hit = 9, tip = tfTip, on = false })
end

local function questie()
  local loader = _G.QuestieLoader
  if not loader then return end
  local ok, db = pcall(loader.ImportModule, loader, "QuestieDB")
  local ok2, zones = pcall(loader.ImportModule, loader, "ZoneDB")
  if ok and ok2 and type(db) == "table" and db.NPCPointers and db.QueryNPCSingle and type(zones) == "table" then return db, zones end
end
P.questie = questie

-- one walker's spawns as one: the spawn nearest the middle of them
local function middle(coords)
  local sx, sy, n = 0, 0, 0
  for _, c in ipairs(coords) do
    if c[1] and c[1] >= 0 then sx, sy, n = sx + c[1], sy + c[2], n + 1 end
  end
  if n == 0 then return coords end
  sx, sy = sx / n, sy / n
  local best, bestD
  for _, c in ipairs(coords) do
    if c[1] and c[1] >= 0 then
      local d = (c[1] - sx) ^ 2 + (c[2] - sy) ^ 2
      if not bestD or d < bestD then best, bestD = c, d end
    end
  end
  return { best }
end

local function build(kinds, done)
  local QDB, ZoneDB = questie()
  if not QDB then return done(false) end
  local flags = QDB.npcFlags or {}
  local faction = plain(call(UnitFactionGroup, "player")) == "Horde" and "H" or "A"
  local _, myClass = UnitClass("player")
  myClass = plain(myClass)
  local classNames = {}
  local function addNames(t)
    for token, n in pairs(t or {}) do
      if type(n) == "string" and n ~= "" then classNames[#classNames + 1] = { n:lower(), token } end
    end
  end
  addNames(CLASS_EN)
  addNames(LOCALIZED_CLASS_NAMES_MALE)
  addNames(LOCALIZED_CLASS_NAMES_FEMALE)
  table.sort(classNames, function(a, b) return #a[1] > #b[1] end)
  local items = {}
  for _, k in ipairs(kinds) do items[k] = {} end
  local mapOf = {}
  local function place(k, spawns, npc, walker)
    for areaID, coords in pairs(spawns) do
      if walker and #coords > WANDER then coords = middle(coords) end
      local m = mapOf[areaID]
      if m == nil then
        m = ZoneDB.GetUiMapIdByAreaId and call(ZoneDB.GetUiMapIdByAreaId, ZoneDB, areaID) or false
        if m and not Geo.rect(m) then m = false end
        mapOf[areaID] = m
      end
      if m then
        for _, c in ipairs(coords) do
          if type(c[1]) == "number" and c[1] >= 0 then
            local wx, wy = Geo.toWorld(m, c[1] / 100, c[2] / 100)
            if wx then
              local list = items[k]
              list[#list + 1] = { wx = wx, wy = wy, atlas = k.atlas, tex = k.tex, size = k.size, npc = npc }
            end
          end
        end
      end
    end
  end
  -- the mailboxes: objects, Questie's list of them (your faction's where it sorts them)
  local npcs = false
  for _, k in ipairs(kinds) do
    if k.mailbox then
      pcall(function()
        local folk = select(2, pcall(_G.QuestieLoader.ImportModule, _G.QuestieLoader, "Townsfolk"))
        if type(folk) ~= "table" or not folk.GetMailboxes or not QDB.QueryObjectSingle then return end
        local list
        if folk.GetFactionSpecificMailboxes then
          local ok, alliance, horde = pcall(folk.GetFactionSpecificMailboxes)
          if ok then list = faction == "H" and horde or alliance end
        end
        list = (type(list) == "table" and #list > 0) and list or folk.GetMailboxes() or {}
        local npc = { name = MINIMAP_TRACKING_MAILBOX or "Mailbox" }
        for _, id in ipairs(list) do
          local spawns = QDB.QueryObjectSingle(id, "spawns")
          if spawns then place(k, spawns, npc) end
        end
      end)
    else
      npcs = true
    end
  end
  local function finish()
    for _, k in ipairs(kinds) do Marks.setItems(k.set, items[k]) end
    done(true)
  end
  if not npcs then return finish() end
  local ids = {}
  for id in pairs(QDB.NPCPointers) do ids[#ids + 1] = id end
  local i = 0
  local function chunk()
    for _ = 1, 400 do
      i = i + 1
      local id = ids[i]
      if not id then return true end
      local f = QDB.QueryNPCSingle(id, "npcFlags") or 0
      local rank = QDB.QueryNPCSingle(id, "rank") or 0
      local want
      for _, k in ipairs(kinds) do
        local hit
        if k.mailbox then
          hit = false
        elseif k.ids then
          hit = k.ids[id] or false
        elseif k.rare then
          hit = RANK[rank] ~= nil
        elseif flags[k.flag] and bit.band(f, flags[k.flag]) ~= 0 then
          hit = true
          if k.class or k.profession then
            local sub = (QDB.QueryNPCSingle(id, "subName") or ""):lower()
            local cls
            for _, c in ipairs(classNames) do
              if sub:find(c[1], 1, true) then
                cls = c[2]
                break
              end
            end
            if k.class then hit = cls ~= nil and cls == myClass else hit = cls == nil end
          end
        end
        if hit then
          want = want or {}
          want[#want + 1] = k
        end
      end
      if want then
        local friendly = QDB.QueryNPCSingle(id, "friendlyToFaction") or ""
        local spawns = QDB.QueryNPCSingle(id, "spawns")
        if spawns then
          local npc = { name = QDB.QueryNPCSingle(id, "name") or "?", sub = QDB.QueryNPCSingle(id, "subName"),
            min = QDB.QueryNPCSingle(id, "minLevel"), max = QDB.QueryNPCSingle(id, "maxLevel"), rank = RANK[rank] }
          for _, k in ipairs(want) do
            if k.hostile or friendly:find(faction, 1, true) then place(k, spawns, npc, not (k.ids or k.rare)) end
          end
        end
      end
    end
  end
  local function step()
    local ok, finished = pcall(chunk)
    if not ok then
      geterrorhandler()(finished)
      return done(false)
    end
    if finished then return finish() end
    C_Timer.After(0, step)
  end
  step()
end

function TF.refresh()
  local db = ns.db()
  if not db then return end
  local todo = {}
  for _, k in ipairs(KINDS) do
    local on = db[k.key] and true or false
    if on and not TF.built[k.key] then todo[#todo + 1] = k end
    Marks.show(k.set, on)
  end
  if #todo == 0 or TF.building then return end
  if not _G.QuestieLoader then
    if not TF.told then
      TF.told = true
      ns.say("vendors, trainers and rare mobs come from Questie's database: enable Questie")
    end
    return
  end
  TF.building = true
  for _, k in ipairs(todo) do TF.built[k.key] = true end
  build(todo, function(ok)
    TF.building = false
    if not ok then
      -- (Questie's database loads after login: again a little later)
      for _, k in ipairs(todo) do TF.built[k.key] = nil end
      TF.tries = TF.tries + 1
      if TF.tries <= 12 then C_Timer.After(5, TF.refresh) end
      return
    end
    TF.tries = 0
    TF.refresh()
  end)
end

---------------------------------------------------------------------------------------------------
-- settings, building, events
---------------------------------------------------------------------------------------------------
function P.apply()
  local db = ns.db()
  if not db then return end
  Marks.show(Dg.set, db.dungeons)
  Marks.show(FL.set, db.flight)
  Marks.show(FL.selSet, db.flight)
  if not db.flight then FL.clear() end
  Marks.show(TR.boats, db.boats)
  Marks.show(TR.zeppelins, db.zeppelins)
  TR.routes()
end

local built = false
table.insert(ns.hooks.build, function()
  Dg.build()
  FL.build()
  TR.build()
  built = true
  P.apply()
  TF.refresh()
end)

table.insert(ns.hooks.show, function()
  if built and plain(UnitLevel("player")) ~= Dg.level then Dg.build() end
end)

table.insert(ns.hooks.hide, function()
  if menu then menu:Hide() end
  if FL.sel and not FL.to then FL.clear() end
end)

table.insert(ns.hooks.view, function()
  if FL.to then FL.placeCaption() end
end)

local TF_KEYS = {}
for _, k in ipairs(KINDS) do TF_KEYS[k.key] = true end
table.insert(ns.hooks.setting, function(key)
  if not built then return end
  if TF_KEYS[key] then
    TF.refresh()
  elseif key == "dungeons" or key == "flight" or key == "boats" or key == "zeppelins" or key == "routes" then
    P.apply()
  end
end)

table.insert(ns.hooks.login, function()
  local db = ns.db()
  -- (once: the flight times measured on real flights, Seed.lua)
  db.flightTimes = db.flightTimes or {}
  if not db.flightTimesSeeded then
    db.flightTimesSeeded = true
    for k, v in pairs(ns.SEED and ns.SEED.flightTimes or {}) do
      if db.flightTimes[k] == nil then db.flightTimes[k] = v end
    end
  end
  FL.learned()
  if TakeTaxiNode then hooksecurefunc("TakeTaxiNode", FL.onTakeTaxi) end
end)

local ev = CreateFrame("Frame")
ev:RegisterEvent("TAXIMAP_OPENED")
ev:RegisterEvent("PLAYER_LEVEL_UP")
ev:SetScript("OnEvent", function(_, event)
  if event == "TAXIMAP_OPENED" then
    FL.onTaxiMap()
  elseif event == "PLAYER_LEVEL_UP" and built then
    C_Timer.After(0.5, Dg.build)
  end
end)
