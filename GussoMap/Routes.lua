-- Gusso Map: gathering routes. The pick in the title bar, by "Find me": for the zone in view (else the one
-- you're in), what GatherMate2 has there, kind by kind (Mining: Rich Thorium Vein 197, Heavy Thorium Vein
-- 136 ...); a click picks one, or puts it back. Through all those picked a loop, the shortest found: the
-- nearest node each time, then mended where it doubles back (a little each frame); on the map with their
-- icons, and on the minimap round you as you go (a setting; it turns as the minimap does). Kept for each
-- zone (GussoMapDB.gatherRoutes). GatherMate2's nodes read again as the map opens: the loop made anew
-- where they've changed

local _, ns = ...
local Geo, View, V, UI, Marks = ns.Geo, ns.View, ns.V, ns.UI, ns.Marks
local plain, call = ns.plain, ns.call
local P = ns.Places

ns.DEFAULTS.gatherRouteMini = true

local R = { loops = {}, mini = { lines = {}, n = 0 } }
ns.Routes = R

local LEVEL = 8              -- the loops' lines over the map: over the boats' ways, under the flights'
local BUDGET = 6             -- ms a frame mending a loop
local EVERY = 0.05           -- s: the minimap's loop moved with you
local MINI_PX = 2.5          -- its lines' width there
local COLOR = { Mining = { 1, 0.6, 0.15 }, ["Herb Gathering"] = { 0.35, 1, 0.35 }, Fishing = { 0.4, 0.8, 1 } }
local OTHER = { 1, 0.82, 0 }
local BOX = "|TInterface\\Buttons\\UI-CheckBox-Up:16:16:0:0|t"
local TICK = "|TInterface\\Buttons\\UI-CheckBox-Check:16:16:0:0|t"

local function gm() return ns.GatherIcons and ns.GatherIcons.addon() end

local function dist(a, b)
  local x, y = a[1] - b[1], a[2] - b[2]
  return math.sqrt(x * x + y * y)
end

---------------------------------------------------------------------------------------------------
-- what GatherMate2 has in a zone, and what's picked there
---------------------------------------------------------------------------------------------------
-- its kinds' nodes there: { { kind, id, key, name, tex, n } } (each kind's in its order, the most first),
-- and where they are: { [key] = { { wx, wy }, ... } }; key: kind:id (its id as GatherMate2 replaces it)
function R.nodes(zone)
  local g = gm()
  local list, at = {}, {}
  if not (g and zone) then return list, at end
  local from = type(g.phasing) == "table" and g.phasing[zone] or zone
  local swap = type(g.nodeIDReplacementMap) == "table" and g.nodeIDReplacementMap or {}
  for _, kind in ipairs(g.db_types) do
    local seen = {}
    pcall(function()
      for coord, nodeID in g:GetNodesForZone(from, kind) do
        local id = swap[nodeID] or nodeID
        local x, y = g:DecodeLoc(coord)
        local wx, wy = Geo.toWorld(zone, x, y)
        if wx then
          local key = kind .. ":" .. tostring(id)
          if not at[key] then
            at[key] = {}
            local name = type(g.GetNameForNode) == "function" and g:GetNameForNode(kind, id) or nil
            local texs = type(g.nodeTextures) == "table" and g.nodeTextures[kind]
            seen[#seen + 1] = { kind = kind, id = id, key = key, name = type(name) == "string" and name or (kind .. " " .. tostring(id)),
              tex = type(texs) == "table" and texs[id] or nil }
          end
          local pts = at[key]
          pts[#pts + 1] = { wx, wy }
        end
      end
    end)
    for _, e in ipairs(seen) do e.n = #at[e.key] end
    table.sort(seen, function(a, b)
      if a.n ~= b.n then return a.n > b.n end
      return a.name < b.name
    end)
    for _, e in ipairs(seen) do list[#list + 1] = e end
  end
  return list, at
end

local function picked(zone)
  local db = ns.db()
  local all = db and type(db.gatherRoutes) == "table" and db.gatherRoutes
  local z = all and all[zone]
  return type(z) == "table" and z or nil
end

-- the zone they're picked for: the one in view, else the one you're in
function R.zone()
  Geo.enumerate()
  local focus = View.focusAt(V.cx, V.cy)
  local z = focus and Geo.zoneOf(focus)
  if z and Geo.zones[z] then return z end
  local _, _, best = Geo.unit("player")
  z = best and Geo.zoneOf(best)
  if z and Geo.zones[z] then return z end
end

---------------------------------------------------------------------------------------------------
-- the loop: the nearest node each time from the first; then, where two of its legs (a b ... c d) are
-- longer than a c ... b d, the way between them turned round (2-opt), round and round till a whole round
-- shortens nothing - a few milliseconds of it a frame
---------------------------------------------------------------------------------------------------
local function nearest(pts)
  local n, order, used = #pts, {}, {}
  local cur = n > 0 and 1 or nil
  while cur do
    order[#order + 1], used[cur] = cur, true
    local best, bd
    for j = 1, n do
      if not used[j] then
        local d = dist(pts[cur], pts[j])
        if not bd or d < bd then best, bd = j, d end
      end
    end
    cur = best
  end
  return order
end

local clock = rawget(_G, "debugprofilestop")
local function mend(loop, budget)
  local pts, o = loop.pts, loop.order
  local n = #o
  local t0, rounds = clock and clock(), 0
  while not loop.done do
    local i = loop.i
    if i > n - 2 then
      if not loop.better then
        loop.done = true
        break
      end
      loop.i, loop.better, i = 1, false, 1
    end
    local a = pts[o[i]]
    local b = pts[o[i + 1]]
    local ab = dist(a, b)
    for k = i + 2, (i == 1) and (n - 1) or n do
      local c, e = pts[o[k]], pts[o[k % n + 1]]
      if dist(a, c) + dist(b, e) < ab + dist(c, e) - 1e-9 then
        local x, y = i + 1, k
        while x < y do
          o[x], o[y] = o[y], o[x]
          x, y = x + 1, y - 1
        end
        b = pts[o[i + 1]]
        ab = dist(a, b)
        loop.better = true
      end
    end
    loop.i = i + 1
    rounds = rounds + 1
    if (t0 and clock() - t0 >= budget) or (not t0 and rounds >= 25) then break end
  end
end
R.mend = mend

-- a loop's length, in yards
function R.length(loop)
  local o, pts, len = loop.order, loop.pts, 0
  for k = 1, #o do len = len + dist(pts[o[k]], pts[o[k % #o + 1]]) end
  local L, _, Rr = Geo.rect(loop.zone)
  local yards = plain(call(C_Map.GetMapWorldSize, loop.zone))
  if L and type(yards) == "number" and Rr > L then return len * yards / (Rr - L) end
end

-- a zone's loop made anew where what's picked there, or where they are, has changed: true where it did
function R.make(zone)
  local pick = picked(zone)
  if not pick then
    local had = R.loops[zone] ~= nil
    R.loops[zone] = nil
    return had
  end
  local list, at = R.nodes(zone)
  local pts, items, kinds, sig = {}, {}, {}, {}
  for _, e in ipairs(list) do
    if pick[e.key] then
      kinds[#kinds + 1] = e.kind
      sig[#sig + 1] = e.key .. "=" .. e.n
      for _, p in ipairs(at[e.key]) do
        pts[#pts + 1] = p
        items[#items + 1] = { wx = p[1], wy = p[2], tex = e.tex, size = 14, names = { [e.name] = 1 } }
      end
    end
  end
  table.sort(sig)
  local s = table.concat(sig, ",")
  local old = R.loops[zone]
  if old and old.sig == s then return false end
  local one = kinds[1]
  for _, k in ipairs(kinds) do
    if k ~= one then one = nil end
  end
  local loop = { zone = zone, sig = s, pts = pts, items = items, color = one and COLOR[one] or OTHER, i = 1 }
  loop.order = nearest(pts)
  loop.done = #pts < 4
  R.loops[zone] = loop
  return true
end

---------------------------------------------------------------------------------------------------
-- on the map: each loop's legs, and the nodes on it (from the zones' own detail in)
---------------------------------------------------------------------------------------------------
local function tip(set, items, t)
  local count, order = {}, {}
  for _, it in ipairs(items) do
    for name in pairs(it.names or {}) do
      if not count[name] then
        count[name] = 0
        order[#order + 1] = name
      end
      count[name] = count[name] + 1
    end
  end
  table.sort(order)
  for _, name in ipairs(order) do t:AddLine(name .. (count[name] > 1 and (" (" .. count[name] .. ")") or ""), 1, 0.82, 0) end
  t:AddLine("On your gathering route", 0.6, 0.8, 1)
end

R.set = Marks.new("gatherRoute", { level = 16, minZoom = ns.DETAIL_FADE[1], hit = 7, tip = tip })
R.lines = P.Lines.new(LEVEL)

function R.draw()
  P.Lines.clear(R.lines)
  local items = {}
  for _, loop in pairs(R.loops) do
    local pts, o, c = loop.pts, loop.order, loop.color
    local n = #o
    for k = 1, n > 1 and n or 0 do
      local a, b = pts[o[k]], pts[o[k % n + 1]]
      P.Lines.add(R.lines, a[1], a[2], b[1], b[2], 4, 0.05, 0.04, 0.02, 0.5, 0)
      P.Lines.add(R.lines, a[1], a[2], b[1], b[2], 2, c[1], c[2], c[3], 0.95, 1)
    end
    for _, it in ipairs(loop.items) do items[#items + 1] = it end
  end
  Marks.setItems(R.set, items)
end

-- GatherMate2's nodes read again (as the map opens, as you log in): the loops anew where they've changed
function R.refresh()
  local db = ns.db()
  local all = db and type(db.gatherRoutes) == "table" and db.gatherRoutes or {}
  local changed = false
  for zone in pairs(R.loops) do
    if not all[zone] then
      R.loops[zone] = nil
      changed = true
    end
  end
  for zone in pairs(all) do
    if R.make(zone) then changed = true end
  end
  if changed or not R.drawn then
    R.drawn = UI.canvas ~= nil
    R.draw()
  end
end

function R.toggle(zone, key)
  local db = ns.db()
  if not (db and zone and key) then return end
  db.gatherRoutes = type(db.gatherRoutes) == "table" and db.gatherRoutes or {}
  local z = db.gatherRoutes[zone] or {}
  z[key] = (not z[key]) or nil
  db.gatherRoutes[zone] = next(z) and z or nil
  R.make(zone)
  R.draw()
end

function R.clear(zone)
  local db = ns.db()
  if db and type(db.gatherRoutes) == "table" then db.gatherRoutes[zone] = nil end
  R.loops[zone] = nil
  R.draw()
end

---------------------------------------------------------------------------------------------------
-- the pick: a small menu at the map's top right
---------------------------------------------------------------------------------------------------
function R.menu()
  local zone = R.zone()
  local grey = { 0.6, 0.6, 0.6 }
  local entries = {}
  local function add(text, fn, c)
    c = c or (fn and { 1, 1, 1 }) or grey
    entries[#entries + 1] = { text = text, fn = fn, disabled = not fn, r = c[1], g = c[2], b = c[3] }
  end
  if not zone then
    add("Zoom in on a zone, or go to one")
  elseif not gm() then
    add("GatherMate2 isn't loaded")
  else
    add("Gathering routes in " .. (Geo.name(zone) or "this zone"), nil, { 1, 0.82, 0 })
    local list = R.nodes(zone)
    if #list == 0 then add("GatherMate2 has nothing here yet") end
    local pick = picked(zone) or {}
    local kind
    for _, e in ipairs(list) do
      if e.kind ~= kind then
        kind = e.kind
        add(kind, nil, { 0.6, 0.8, 1 })
      end
      add((pick[e.key] and TICK or BOX) .. " " .. e.name .. "  |cff999999" .. e.n .. "|r", function()
        R.toggle(zone, e.key)
        R.menu()
      end)
    end
    local loop = R.loops[zone]
    local len = loop and #loop.order > 1 and R.length(loop)
    if len then add(("Round: %d nodes, %.1f km"):format(#loop.order, len / 1000)) end
    if next(pick) then add("Clear this zone's route", function() R.clear(zone) end, { 1, 0.5, 0.4 }) end
  end
  P.menu(V.w - 10, 4, entries)
end

table.insert(ns.hooks.build, function()
  local S = ns.Settings
  local b = CreateFrame("Button", nil, UI.bar)
  b:SetSize(19, 19)
  if S and S.findButton then
    b:SetPoint("RIGHT", S.findButton, "LEFT", -5, 0)
  else
    b:SetPoint("RIGHT", UI.bar, "RIGHT", -4, 0)
  end
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetAllPoints(b)
  icon:SetTexture("Interface\\Icons\\Trade_Mining")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b:SetScript("OnClick", function() R.menu() end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Gathering routes", 1, 0.82, 0)
    GameTooltip:AddLine("For the zone in view (else yours): pick what to gather of what GatherMate2 has there, and a loop goes through all of it - on the map, and on the minimap as you go", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  R.button = b
  R.draw()
end)
table.insert(ns.hooks.show, R.refresh)
table.insert(ns.hooks.login, R.refresh)

---------------------------------------------------------------------------------------------------
-- on the minimap: the loop of the zone you're in, round you, cut to the minimap's circle (its square,
-- where it's square); turned as it turns
---------------------------------------------------------------------------------------------------
local MM = R.mini

-- a leg cut to the circle of radius r round the middle: its ends inside it; nil: none of it inside
local function inCircle(x1, y1, x2, y2, r)
  local r2 = r * r
  if x1 * x1 + y1 * y1 <= r2 and x2 * x2 + y2 * y2 <= r2 then return x1, y1, x2, y2 end
  local dx, dy = x2 - x1, y2 - y1
  local a = dx * dx + dy * dy
  if a < 1e-9 then return end
  local b = 2 * (x1 * dx + y1 * dy)
  local disc = b * b - 4 * a * (x1 * x1 + y1 * y1 - r2)
  if disc <= 0 then return end
  local s = math.sqrt(disc)
  local t1, t2 = math.max((-b - s) / (2 * a), 0), math.min((-b + s) / (2 * a), 1)
  if t1 >= t2 then return end
  return x1 + t1 * dx, y1 + t1 * dy, x1 + t2 * dx, y1 + t2 * dy
end

-- ... to the box of half-sides hw, hh (Liang-Barsky)
local function inBox(x1, y1, x2, y2, hw, hh)
  local t0, t1 = 0, 1
  local dx, dy = x2 - x1, y2 - y1
  local function edge(p, q)
    if p == 0 then return q >= 0 end
    local t = q / p
    if p < 0 then
      if t > t1 then return false end
      if t > t0 then t0 = t end
    else
      if t < t0 then return false end
      if t < t1 then t1 = t end
    end
    return true
  end
  if not (edge(-dx, x1 + hw) and edge(dx, hw - x1) and edge(-dy, y1 + hh) and edge(dy, hh - y1)) then return end
  if t0 >= t1 then return end
  return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

-- the zone you're in, if it has a loop: your place on the world, and the minimap's px for a world unit
local function whereAmI()
  if plain(call(IsInInstance)) then return end
  Geo.enumerate()
  local best = plain(call(C_Map.GetBestMapForUnit, "player"))
  local zone = best and Geo.zoneOf(best)
  if not (zone and R.loops[zone]) then return end
  local pos = call(C_Map.GetPlayerMapPosition, zone, "player")
  local x, y
  if type(pos) == "table" and pos.GetXY then x, y = call(pos.GetXY, pos) end
  x, y = plain(x), plain(y)
  local L, _, Rr = Geo.rect(zone)
  local yards = plain(call(C_Map.GetMapWorldSize, zone))
  local radius = plain(call(C_Minimap and C_Minimap.GetViewRadius))
  if not (type(x) == "number" and type(y) == "number" and L and Rr > L and type(yards) == "number" and yards > 0
    and type(radius) == "number" and radius > 0) then return end
  local gx, gy = Geo.toWorld(zone, x, y)
  return zone, gx, gy, Minimap:GetWidth() / 2 / radius * yards / (Rr - L)
end

function MM.hide()
  for i = 1, MM.n do MM.lines[i]:Hide() end
  MM.n = 0
end

function MM.update(now)
  if now < (MM.next or 0) then return end
  MM.next = now + EVERY
  local db = ns.db()
  local mm = rawget(_G, "Minimap")
  if not (next(R.loops) and db and db.gatherRouteMini and mm and mm:IsVisible()) then return MM.hide() end
  local zone, gx, gy, unit = whereAmI()
  local loop = zone and R.loops[zone]
  if not (loop and #loop.order > 1) then return MM.hide() end
  if not MM.f then
    MM.f = CreateFrame("Frame", nil, mm)
    MM.f:SetAllPoints(mm)
    MM.f:SetFrameLevel(mm:GetFrameLevel() + 3)
  end
  local w, h = mm:GetWidth(), mm:GetHeight()
  local square = plain(call(GetMinimapShape)) == "SQUARE"
  local r = math.min(w, h) / 2 - 2
  local turn = plain(call(GetCVar, "rotateMinimap")) == "1" and plain(call(GetPlayerFacing)) or nil
  local cs, sn = 1, 0
  if type(turn) == "number" then cs, sn = math.cos(turn), math.sin(turn) end
  local reach = math.max(w, h) / unit
  local pts, o, c = loop.pts, loop.order, loop.color
  local n, used = #o, 0
  for k = 1, n do
    local a, b = pts[o[k]], pts[o[k % n + 1]]
    if not ((a[1] < gx - reach and b[1] < gx - reach) or (a[1] > gx + reach and b[1] > gx + reach)
      or (a[2] < gy - reach and b[2] < gy - reach) or (a[2] > gy + reach and b[2] > gy + reach)) then
      local x1, y1 = (a[1] - gx) * unit, (a[2] - gy) * unit
      local x2, y2 = (b[1] - gx) * unit, (b[2] - gy) * unit
      x1, y1 = x1 * cs - y1 * sn, x1 * sn + y1 * cs
      x2, y2 = x2 * cs - y2 * sn, x2 * sn + y2 * cs
      local p1, q1, p2, q2
      if square then
        p1, q1, p2, q2 = inBox(x1, y1, x2, y2, w / 2 - 2, h / 2 - 2)
      else
        p1, q1, p2, q2 = inCircle(x1, y1, x2, y2, r)
      end
      if p1 then
        used = used + 1
        local l = MM.lines[used]
        if not l then
          l = MM.f:CreateLine(nil, "OVERLAY")
          l:SetThickness(MINI_PX)
          MM.lines[used] = l
        end
        l:SetColorTexture(c[1], c[2], c[3], 0.9)
        l:SetStartPoint("CENTER", mm, p1, -q1)
        l:SetEndPoint("CENTER", mm, p2, -q2)
        l:Show()
      end
    end
  end
  for i = used + 1, MM.n do MM.lines[i]:Hide() end
  MM.n = used
end

-- each frame: a little more mending of a loop not done (drawn again once it is), and the minimap's
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function()
  for _, loop in pairs(R.loops) do
    if not loop.done then
      mend(loop, BUDGET)
      if loop.done then R.draw() end
      break
    end
  end
  MM.update(GetTime())
end)
