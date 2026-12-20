-- Gusso Map: quests on the map, from Questie: every zone's (what you can pick up, your objectives,
-- where to hand in), as Questie draws them on Blizzard's map: its list of icons (HereBeDragons') is
-- read here and each drawn on this map too, its tooltip Questie's own; and the ways its NPCs walk
-- (Questie's patrol paths). And other addons' icons:
-- HandyNotes' plugins (rares, treasures ...), each zone's in view, their tooltips their own;
-- GatherMate2's nodes (herbs, ore ...), the kinds it shows on Blizzard's map; and the library books,
-- where Questie's database has them.

local _, ns = ...
local Geo, View, V, UI, Marks = ns.Geo, ns.View, ns.V, ns.UI, ns.Marks
local call, plain, clamp = ns.call, ns.plain, ns.clamp

ns.DEFAULTS.questie = true
ns.DEFAULTS.handynotes = true
ns.DEFAULTS.gathermate = true
ns.DEFAULTS.books = true

local FROM = ns.DETAIL_FADE[1]   -- (the zoom they show from: the zones' own detail)

---------------------------------------------------------------------------------------------------
-- Questie
---------------------------------------------------------------------------------------------------
local Q = {}
ns.QuestieIcons = Q

local function module(name)
  local loader = _G.QuestieLoader
  if not loader then return end
  local ok, m = pcall(loader.ImportModule, loader, name)
  if ok and type(m) == "table" then return m end
end

-- Questie's icons on the world map, every one it has placed (in Blizzard's map's view or not), as an
-- iterator: since Questie 12.21 its HereBeDragons keeps its table of them to itself and goes round them
-- for others (EnumerateRegisteredWorldMapIcons); before, that table (worldmapPins). Nothing: neither
function Q.pins()
  local pins = module("HBDPins")
  if not pins then return end
  if type(pins.EnumerateRegisteredWorldMapIcons) == "function" then
    local ok, fn, state, first = pcall(pins.EnumerateRegisteredWorldMapIcons)
    if ok and type(fn) == "function" then return fn, state, first end
  end
  if type(pins.worldmapPins) == "table" then return pairs(pins.worldmapPins) end
end

-- whether this map shows Questie's icons at all: its setting on, and a way to them (Quests.lua: a
-- quest's place Questie shows, no marker of the game's there too)
function Q.reaches()
  local db = ns.db()
  return (db and db.questie and Q.pins() ~= nil) and true or false
end

-- an icon's quest (its id), and the quest's name
local function questOf(d)
  if type(d) ~= "table" then return end
  local id = type(d.QuestData) == "table" and d.QuestData.Id or (d.Type ~= "manual" and d.Id)
  return type(id) == "number" and id or nil
end

local function titleOf(d, id)
  local q = type(d.QuestData) == "table" and d.QuestData
  local name = q and (q.name or q.Name)
  if type(name) ~= "string" and id then
    local db = module("QuestieDB")
    local ok, n = pcall(function() return db and db.QueryQuestSingle(id, "name") end)
    name = ok and n or nil
  end
  return type(name) == "string" and name ~= "" and name or nil
end

local function tip(set, items)
  -- Questie's own: it lists the icons it's given and those on Blizzard's map by the hovered one (that
  -- map isn't open: all of them given)
  local icons = {}
  for _, it in ipairs(items) do icons[#icons + 1] = it.icon end
  local first = items[1].icon
  if ns.Areas then ns.Areas.hover(questOf(first and first.data)) end   -- (its quest's area lit)
  local mit = module("MapIconTooltip")
  if mit and mit.ShowOnTooltip and pcall(mit.ShowOnTooltip, first, GameTooltip, UI.view, icons)
    and GameTooltip:IsShown() and (not GameTooltip.NumLines or GameTooltip:NumLines() > 0) then
    -- (a quest in your log: a click opens its page, Shift+click tracks it)
    local id = questOf(first and first.data)
    if id and ns.QuestList and ns.QuestList.byId(id) then
      GameTooltip:AddLine("Click: quest details   Shift+click: track", 0.6, 0.8, 1)
      GameTooltip:Show()
    end
    return
  end
  -- (without Questie's tooltip: the quests' names, and who gives them)
  GameTooltip:SetOwner(UI.view, "ANCHOR_CURSOR")
  local seen = {}
  for _, it in ipairs(items) do
    local d = it.icon and it.icon.data
    if type(d) == "table" then
      local title = titleOf(d, questOf(d))
      local line = title or (type(d.Name) == "string" and d.Name) or "?"
      if not seen[line] then
        seen[line] = true
        GameTooltip:AddLine(line, 1, 0.82, 0)
        if title and type(d.Name) == "string" and d.Name ~= title then GameTooltip:AddLine(d.Name, 1, 1, 1) end
      end
    end
  end
  GameTooltip:Show()
end

-- a click on a quest in your log: its page in the quest list; Shift+click, as there: tracked, or not
-- any more (or its link, into the chat line being typed). Shift+click on any other: Questie's own (a
-- quest you can't pick up, hidden). Else the map zooms in as anywhere
local function click(set, it, button)
  local id = questOf(it.icon and it.icon.data)
  local list = ns.QuestList
  if IsShiftKeyDown() then
    if id and list and list.shiftClick then
      pcall(list.read)   -- (as the log has it now)
      local q = list.byId(id)
      if q then
        list.shiftClick(q)
        return true
      end
    end
    if it.icon then
      local fn = it.icon:GetScript("OnClick")
      if fn then pcall(fn, it.icon, button or "LeftButton") end
      return true
    end
  end
  if id and list and list.openByID(id) then return true end
end

-- the pointer off the icon: what Questie does as it leaves one of its own (its OnLeave), done here too.
-- Its tooltip marks itself a map icon's, until then: and while it's marked, Questie leaves the game's
-- own quest lines in a creature's tooltip, adding its own to them (each quest twice); and Shift would
-- bring the icon's tooltip back in place of the creature's. Unless another of Questie's icons has had the
-- tooltip since (the minimap's): that one's own, left alone
local function leave(set, items)
  if ns.Areas then ns.Areas.hover(nil) end
  local tip = GameTooltip
  local owner = tip:IsShown() and tip:GetOwner() or nil
  if owner and owner ~= UI.view and (owner == tip._owner or owner == tip._showOwner) then return end
  local shown = tip._owner   -- (the icon Questie last showed its tooltip for: it keeps what it lit)
  if owner == UI.view then
    local fn = type(shown) == "table" and shown.GetScript and shown:GetScript("OnLeave")
    if fn and pcall(fn, shown) and not tip.ShownAsMapIcon then return end
  elseif type(shown) == "table" and shown.data then
    -- (another frame has the tooltip now: the icons it lit put back, the tooltip left as it is)
    local frames = module("QuestieFrame")
    if frames and frames.ResetHoverHighlights then pcall(frames.ResetHoverHighlights, shown) end
  end
  tip.ShownAsMapIcon, tip._Rebuild = false, nil
end

Q.set = Marks.new("questie", { level = 20, minZoom = FROM, hit = 9, ownTip = true, tip = tip, click = click, leave = leave })

-- the icons as items; a quick sum of what's there tells whether anything changed
local last
function Q.rebuild(force)
  local db = ns.db()
  local each, state, first
  if db and db.questie then each, state, first = Q.pins() end
  if not each then
    if last ~= 0 then
      last = 0
      Marks.setItems(Q.set, {})
    end
    return
  end
  local items, sum = {}, 0
  for icon in each, state, first do
    if type(icon) == "table" and not icon.hidden and not icon.miniMapIcon and not icon._needsUnload and icon.texture then
      local m, x, y = icon.UiMapID, icon.x, icon.y
      if type(m) == "number" and type(x) == "number" and type(y) == "number" then
        local wx, wy = Geo.toWorld(m, x / 100, y / 100)
        local file = wx and icon.texture:GetTexture()
        if file then
          local r, g, b, a = icon.texture:GetVertexColor()
          if (a or 1) > 0.05 then
            local w = icon:GetWidth()
            local size = clamp((type(w) == "number" and w > 0) and w * 1.45 or 18, 14, 28)
            local it = { wx = wx, wy = wy, tex = file, size = size, r = r, g = g, b = b, a = a, icon = icon }
            local glow = icon.glowTexture
            if glow and glow:IsShown() and glow:GetTexture() then
              local gr, gg, gb = glow:GetVertexColor()
              it.under = { tex = glow:GetTexture(), size = size * 1.25, r = gr, g = gg, b = gb, a = 0.9 }
            end
            -- (Questie's own order of its icons, its frame levels: where they lie on one another, the
            -- one to hand a quest in to over all, as on Blizzard's map)
            local lvl = icon.GetFrameLevel and icon:GetFrameLevel()
            local d = icon.data
            it.prio = (type(lvl) == "number" and lvl or 0) + ((type(d) == "table" and d.Type == "complete") and 1000 or 0)
            items[#items + 1] = it
            sum = sum + wx * 3.1 + wy * 7.7 + (a or 1) + (it.under and 1 or 0) + it.prio * 0.013
          end
        end
      end
    end
  end
  sum = sum + #items * 1000
  if force or sum ~= last then
    last = sum
    Q.layers(items)
    Marks.setItems(Q.set, items)
  end
end

-- drawn in that order: each icon's draw sublevel by its place in it (0 to 7, the one to hand in to on
-- top), their glows under all of them (-8 to -1)
function Q.layers(items)
  local seen, order = {}, {}
  for _, it in ipairs(items) do
    if not seen[it.prio] then
      seen[it.prio] = true
      order[#order + 1] = it.prio
    end
  end
  table.sort(order)
  local rank, top = {}, #order - 1
  for i, p in ipairs(order) do
    local r = i - 1
    if top > 7 then r = math.floor(r * 7 / top + 0.5) end
    rank[p] = r
  end
  for _, it in ipairs(items) do
    it.layer = rank[it.prio]
    if it.under then it.under.layer = it.layer - 8 end
  end
end

---------------------------------------------------------------------------------------------------
-- HandyNotes' plugins
---------------------------------------------------------------------------------------------------
local H = { cache = {} }
ns.HandyIcons = H

function H.addon()
  local ace = LibStub and LibStub("AceAddon-3.0", true)
  local hn = ace and ace:GetAddon("HandyNotes", true)
  if hn and type(hn.plugins) == "table" and hn.db and type(hn.db.profile) == "table" then return hn end
end

-- one zone's nodes, every plugin's that's on: { pluginName, map, coord, wx, wy, icon look }
local function zoneNodes(hn, zone)
  local out = {}
  local db = hn.db.profile
  local scale0, alpha0 = tonumber(db.icon_scale) or 1, tonumber(db.icon_alpha) or 1
  for name, handler in pairs(hn.plugins) do
    if db.enabledPlugins and db.enabledPlugins[name] and type(handler) == "table" and handler.GetNodes2 then
      pcall(function()
        local iter, state, value = handler:GetNodes2(zone, false)
        if not iter then return end
        for coord, m2, icon, scale, alpha in iter, state, value do
          if type(coord) == "number" then
            local m = m2 or zone
            local x, y = math.floor(coord / 10000) / 10000, (coord % 10000) / 10000
            local wx, wy = Geo.toWorld(m, x, y)
            if wx and icon then
              local it = { wx = wx, wy = wy, plugin = name, map = m, coord = coord }
              it.size = clamp(14 * scale0 * (tonumber(scale) or 1), 8, 30)
              it.a = math.max(0, math.min(1, alpha0 * (tonumber(alpha) or 1)))
              if type(icon) == "table" then
                it.tex = icon.icon
                if icon.tCoordLeft then it.coords = { icon.tCoordLeft, icon.tCoordRight, icon.tCoordTop, icon.tCoordBottom } end
                if icon.r then it.r, it.g, it.b = icon.r, icon.g, icon.b end
              else
                it.tex = icon
              end
              if it.tex then out[#out + 1] = it end
            end
          end
        end
      end)
    end
  end
  return out
end

local function hnTip(set, items)
  local it = items[1]
  local hn = H.addon()
  local handler = hn and hn.plugins[it.plugin]
  if not (handler and handler.OnEnter) then return end
  H.proxy = ns.Hover.proxy(it.px, it.py)
  pcall(handler.OnEnter, H.proxy, it.map, it.coord)
end
local function hnLeave(set, items)
  local it = items and items[1]
  local hn = H.addon()
  local handler = it and hn and hn.plugins[it.plugin]
  if handler and handler.OnLeave and H.proxy then pcall(handler.OnLeave, H.proxy, it.map, it.coord) end
end

H.set = Marks.new("handynotes", { level = 18, minZoom = FROM, hit = 8, ownTip = true, tip = hnTip, leave = hnLeave })

-- the zones in view (and a bit round them) read, each once; again after a plugin changes its notes
local zonesNow = {}
function H.rebuild(force)
  local db = ns.db()
  local hn = db and db.handynotes and H.addon()
  if not hn or View.zoom() < FROM * 0.9 then
    if next(zonesNow) or force then
      zonesNow = {}
      Marks.setItems(H.set, {})
    end
    return
  end
  local l, t, r, b = View.worldRect(0.3)
  local want, changed = {}, force
  for id, z in pairs(Geo.zones) do
    local L, T, R, B = Geo.rect(id)
    if L and R > l and L < r and B > t and T < b and not z.city then
      want[id] = true
      if not zonesNow[id] then changed = true end
      if not H.cache[id] then H.cache[id] = zoneNodes(hn, id) end
    end
  end
  for id in pairs(zonesNow) do
    if not want[id] then changed = true end
  end
  if not changed then return end
  zonesNow = want
  local items = {}
  for id in pairs(want) do
    for _, it in ipairs(H.cache[id]) do items[#items + 1] = it end
  end
  Marks.setItems(H.set, items)
end

local hooked = false
local function hookHandy()
  if hooked then return end
  local hn = H.addon()
  if not hn then return end
  hooked = true
  local function changed()
    H.cache = {}
    H.dirty = true
  end
  for _, fn in ipairs({ "UpdateWorldMapPlugin", "UpdateWorldMap" }) do
    if type(hn[fn]) == "function" then hooksecurefunc(hn, fn, changed) end
  end
end

---------------------------------------------------------------------------------------------------
-- GatherMate2's nodes: herbs, ore, fishing spots ... the kinds it shows on Blizzard's map, as its own
-- settings have it (by default your professions'), its icons at its size and alpha; each zone's in view.
-- Zoomed out, a kind's nodes near one another show as one icon (its tooltip counts them); zoomed in,
-- each on its own
---------------------------------------------------------------------------------------------------
local G = { cache = {} }
ns.GatherIcons = G

do
  function G.addon()
    local ace = LibStub and LibStub("AceAddon-3.0", true)
    local ok, gm = false, nil
    if ace and ace.GetAddon then ok, gm = pcall(ace.GetAddon, ace, "GatherMate2", true) end
    if ok and type(gm) == "table" and type(gm.GetNodesForZone) == "function" and type(gm.DecodeLoc) == "function"
      and type(gm.db_types) == "table" and type(gm.db) == "table" and type(gm.db.profile) == "table" then return gm end
  end

  -- the kinds it shows on Blizzard's map: none with that off; else the ones it has visible (asked anew:
  -- your professions, your tracking)
  local function kinds(gm)
    local out = {}
    if not gm.db.profile.showWorldMap then return out end
    local ok, disp = false, nil
    if type(gm.GetModule) == "function" then ok, disp = pcall(gm.GetModule, gm, "Display", true) end
    if ok and type(disp) == "table" and type(disp.UpdateVisibility) == "function" then pcall(disp.UpdateVisibility, disp) end
    if type(gm.Visible) ~= "table" then return out end
    for _, kind in ipairs(gm.db_types) do
      if gm.Visible[kind] then out[#out + 1] = kind end
    end
    return out
  end

  -- one zone's nodes of those kinds: { wx, wy, its icon, name, kind }
  local function zoneNodes(gm, zone, list)
    local out = {}
    local p = gm.db.profile
    local size = clamp(12 * (tonumber(p.scale) or 1), 6, 30)
    local alpha = clamp(tonumber(p.alpha) or 1, 0.1, 1)
    local from = type(gm.phasing) == "table" and gm.phasing[zone] or zone
    local swap = type(gm.nodeIDReplacementMap) == "table" and gm.nodeIDReplacementMap or {}
    for _, kind in ipairs(list) do
      local textures = type(gm.nodeTextures) == "table" and gm.nodeTextures[kind]
      if type(textures) == "table" then
        pcall(function()
          for coord, nodeID in gm:GetNodesForZone(from, kind) do
            local id = swap[nodeID] or nodeID
            local x, y = gm:DecodeLoc(coord)
            local wx, wy = Geo.toWorld(zone, x, y)
            local tex = textures[id]
            if wx and tex then
              local name = type(gm.GetNameForNode) == "function" and gm:GetNameForNode(kind, id) or nil
              out[#out + 1] = { wx = wx, wy = wy, tex = tex, size = size, a = alpha, kind = kind, name = name }
            end
          end
        end)
      end
    end
    return out
  end

  local CLUSTER = 32   -- px on the screen: a kind's nodes this near the first of them show as one icon

  -- the nodes as icons: a kind's nodes within r (world units) of the first one found there as one, where
  -- they are on average, with the icon of the most of them; names: how many of each
  local function grouped(nodes, r)
    local out, grid, none = {}, {}, {}
    local r2 = r * r
    for _, nd in ipairs(nodes) do
      local cx, cy = math.floor(nd.wx / r), math.floor(nd.wy / r)
      local into
      for dx = -1, 1 do
        for dy = -1, 1 do
          for _, g in ipairs(not into and grid[(cx + dx) * 4194304 + cy + dy] or none) do
            if g.kind == nd.kind and (g.lx - nd.wx) ^ 2 + (g.ly - nd.wy) ^ 2 <= r2 then
              into = g
              break
            end
          end
        end
      end
      if not into then
        into = { lx = nd.wx, ly = nd.wy, sx = 0, sy = 0, n = 0, kind = nd.kind, names = {}, texOf = {}, size = nd.size, a = nd.a }
        local key = cx * 4194304 + cy
        grid[key] = grid[key] or {}
        table.insert(grid[key], into)
        out[#out + 1] = into
      end
      into.n = into.n + 1
      into.sx, into.sy = into.sx + nd.wx, into.sy + nd.wy
      local name = nd.name or nd.kind
      into.names[name] = (into.names[name] or 0) + 1
      into.texOf[name] = nd.tex
    end
    for _, g in ipairs(out) do
      g.wx, g.wy = g.sx / g.n, g.sy / g.n
      local best, most = nil, 0
      for name, k in pairs(g.names) do
        if k > most or (k == most and name < best) then best, most = name, k end
      end
      g.tex = g.texOf[best]
      if g.n > 1 then g.size = g.size * 1.2 end
    end
    return out
  end

  -- the names there, how many of each, in GatherMate2's colour for each kind (as its own tooltip has them)
  local function gatherTip(set, items, tip)
    local gm = G.addon()
    local colors = gm and gm.db.profile.trackColors
    local seen, order, many = {}, {}, false
    for _, it in ipairs(items) do
      many = many or (it.n or 1) > 1
      for name, n in pairs(it.names or {}) do
        local key = it.kind .. "|" .. name
        if not seen[key] then
          seen[key] = { kind = it.kind, name = name, n = 0 }
          order[#order + 1] = seen[key]
        end
        seen[key].n = seen[key].n + n
      end
    end
    table.sort(order, function(a, b)
      if a.n ~= b.n then return a.n > b.n end
      return a.name < b.name
    end)
    for i, e in ipairs(order) do
      if i > 8 then break end
      local c = type(colors) == "table" and colors[e.kind]
      if type(c) ~= "table" then c = {} end
      tip:AddLine(e.name .. (e.n > 1 and (" (" .. e.n .. ")") or ""), tonumber(c.Red) or 1, tonumber(c.Green) or 0.82, tonumber(c.Blue) or 0)
    end
    if many then tip:AddLine("Zoom in to see each one", 0.6, 0.8, 1) end
  end

  G.set = Marks.new("gathermate", { level = 15, minZoom = FROM, hit = 7, tip = gatherTip })

  -- the zones in view (and a bit round them), each read once; again after its nodes or settings change.
  -- Grouped anew as the zoom passes each step (the near enough doubles at each)
  local zonesNow, sig, near = {}, nil, nil
  function G.rebuild(force)
    local db = ns.db()
    local gm = db and db.gathermate and G.addon()
    local list = gm and kinds(gm)
    if not gm or #list == 0 or View.zoom() < FROM * 0.9 then
      if next(zonesNow) or force then
        zonesNow = {}
        Marks.setItems(G.set, {})
      end
      return
    end
    local p = gm.db.profile
    local now = table.concat(list, ",") .. "|" .. tostring(p.scale) .. "|" .. tostring(p.alpha)
    if now ~= sig then
      sig, G.cache, force = now, {}, true
    end
    local l, t, r, b = View.worldRect(0.3)
    local want, changed = {}, force
    for id, z in pairs(Geo.zones) do
      local L, T, R, B = Geo.rect(id)
      if L and R > l and L < r and B > t and T < b and not z.city then
        want[id] = true
        if not zonesNow[id] then changed = true end
        if not G.cache[id] then G.cache[id] = zoneNodes(gm, id, list) end
      end
    end
    for id in pairs(zonesNow) do
      if not want[id] then changed = true end
    end
    local step = 2 ^ math.floor(math.log(CLUSTER / V.s) / math.log(2))
    if step ~= near then changed = true end
    if not changed then return end
    zonesNow, near = want, step
    local nodes = {}
    for id in pairs(want) do
      for _, nd in ipairs(G.cache[id]) do nodes[#nodes + 1] = nd end
    end
    Marks.setItems(G.set, grouped(nodes, step))
  end

  -- read again once a node's found or taken off, an import's done, or its settings, your professions or
  -- your tracking change (all of which redraw its own maps)
  local hooked = false
  function G.hook()
    if hooked then return end
    local gm = G.addon()
    if not gm then return end
    hooked = true
    local function changed()
      G.cache = {}
      G.dirty = true
    end
    for _, fn in ipairs({ "AddNode", "InjectNode2", "DeleteNode2", "RemoveNode", "RemoveNodeByID", "DeleteNodeFromZone",
      "ClearDB", "CleanupDB", "OnProfileChanged" }) do
      if type(gm[fn]) == "function" then hooksecurefunc(gm, fn, changed) end
    end
    local ok, disp = false, nil
    if type(gm.GetModule) == "function" then ok, disp = pcall(gm.GetModule, gm, "Display", true) end
    if ok and type(disp) == "table" and type(disp.UpdateMaps) == "function" then hooksecurefunc(disp, "UpdateMaps", changed) end
  end
end

---------------------------------------------------------------------------------------------------
-- The library books: where each lies (its object, from Questie's database); bright the ones still to
-- find, dim the ones you have (bags, bank, the quest to take it in) or have taken to the librarian
---------------------------------------------------------------------------------------------------
local B = {}
ns.Books = B

do
  -- each book's quest (the book starts it: take it to a librarian); the game's own, Season of
  -- Discovery's library books, in Forever too
  B.QUESTS = {
    79091, 79092, 79093, 79094, 79095, 79096, 79097, 78124, 78127, 78142, 78143, 78145, 78146, 78147, 78148, 78149,
    79535, 79947, 79948, 79949, 79950, 79951, 79952, 79953,
    81947, 81949, 81951, 81952, 81953, 81954, 81955, 81956,
    84395, 84396, 84397, 84398, 84399, 84400, 84401, 84402,
  }
  local ICON = "Interface\\Icons\\INV_Misc_Book_09"
  local TRIM = { 0.08, 0.92, 0.08, 0.92 }
  local EDGE = "Interface\\Buttons\\WHITE8X8"

  -- Questie's database: LibQuestieDB, else Questie's own queries
  local function get(kind, id, key)
    local db = type(LibQuestieDB) == "table" and LibQuestieDB[kind]
    if type(db) == "table" and type(db.Get) == "function" then
      local ok, v = pcall(db.Get, id, key)
      if ok then return v end
    end
    local QDB = module("QuestieDB")
    local fn = QDB and QDB["Query" .. (kind == "Npc" and "NPC" or kind) .. "Single"]
    if type(fn) == "function" then
      local ok, v = pcall(fn, id, key)
      if ok then return v end
    end
  end

  local mapOf = {}
  local function mapFor(area)
    local m = mapOf[area]
    if m ~= nil then return m end
    local ZoneDB = module("ZoneDB")
    if not ZoneDB then return end
    m = plain(call(ZoneDB.GetUiMapIdByAreaId, ZoneDB, area))
    if type(m) ~= "number" or not Geo.rect(m) then m = false end
    mapOf[area] = m
    return m
  end

  -- the books: { quest, item, name, level, places = { { m, x, y, wx, wy } }, ends = { librarians } }
  function B.read()
    if B.list then return B.list end
    if not (type(LibQuestieDB) == "table" or module("QuestieDB")) or not module("ZoneDB") then return end
    local list = {}
    for _, q in ipairs(B.QUESTS) do
      local starts = get("Quest", q, "startedBy")
      local objs = type(starts) == "table" and type(starts[2]) == "table" and starts[2] or {}
      local places = {}
      for _, o in ipairs(objs) do
        local spawns = get("Object", o, "spawns")
        for area, coords in pairs(type(spawns) == "table" and spawns or {}) do
          local m = mapFor(area)
          for _, c in ipairs(m and type(coords) == "table" and coords or {}) do
            if type(c) == "table" and type(c[1]) == "number" and type(c[2]) == "number" and c[1] >= 0 then
              local x, y = c[1] / 100, c[2] / 100
              local twin = false
              for _, p in ipairs(places) do
                if p.m == m and math.abs(p.x - x) < 0.006 and math.abs(p.y - y) < 0.006 then twin = true end
              end
              local wx, wy = Geo.toWorld(m, x, y)
              if wx and not twin then places[#places + 1] = { m = m, x = x, y = y, wx = wx, wy = wy } end
            end
          end
        end
      end
      if #places > 0 then
        local obj = get("Quest", q, "objectives")
        local wanted = type(obj) == "table" and obj[3]
        local item = type(wanted) == "table" and type(wanted[1]) == "table" and tonumber(wanted[1][1]) or nil
        local ends = get("Quest", q, "finishedBy")
        local name = get("Quest", q, "name")
        list[#list + 1] = { quest = q, item = item, name = type(name) == "string" and name or ("Book " .. q),
          level = tonumber(get("Quest", q, "questLevel")), places = places,
          ends = type(ends) == "table" and type(ends[1]) == "table" and ends[1] or nil }
      end
    end
    if #list > 0 then B.list = list end
    return list
  end

  -- where a book stands for you: "done" (taken in), "log" (its quest in your log), "bags", "bank", "need"
  function B.state(b)
    local C = C_QuestLog
    if C and plain(call(C.IsQuestFlaggedCompleted, b.quest)) then return "done" end
    if C and plain(call(C.GetLogIndexForQuestID, b.quest)) then return "log" end
    local count = b.item and C_Item and C_Item.GetItemCount
    if count then
      if (tonumber(plain(call(count, b.item, false))) or 0) > 0 then return "bags" end
      if (tonumber(plain(call(count, b.item, true))) or 0) > 0 then return "bank" end
    end
    return "need"
  end

  local SAY = {
    need = { "Still to find", 0.25, 1, 0.25 },
    bags = { "In your bags: take it to the librarian", 1, 0.82, 0 },
    bank = { "In your bank: take it to the librarian", 1, 0.82, 0 },
    log = { "Picked up: take it to the librarian", 1, 0.82, 0 },
    done = { "Taken to the librarian already", 0.6, 0.6, 0.6 },
  }

  -- the librarian for your side: "Owen Thadd, Undercity"
  local function librarian(b)
    local mine = plain(call(UnitFactionGroup, "player")) == "Horde" and "H" or "A"
    for _, id in ipairs(b.ends or {}) do
      local side = get("Npc", id, "friendlyToFaction")
      if type(side) ~= "string" or side == "" or side:find(mine, 1, true) then
        local name = get("Npc", id, "name")
        if type(name) == "string" then
          local where
          local spawns = get("Npc", id, "spawns")
          for area in pairs(type(spawns) == "table" and spawns or {}) do
            local m = mapFor(area)
            where = where or (m and Geo.name(m))
          end
          return name .. (where and (", " .. where) or "")
        end
      end
    end
  end

  local function bookTip(set, items, tip)
    local seen = {}
    local n = 0
    for _, it in ipairs(items) do
      local b = it.book
      if not seen[b] and n < 3 then
        seen[b], n = true, n + 1
        if n > 1 then tip:AddLine(" ") end
        tip:AddLine(b.name, 1, 0.82, 0)
        tip:AddLine("Library book" .. (b.level and (", level " .. b.level) or ""), 0.75, 0.75, 0.75)
        local zone = Geo.name(it.place.m)
        if zone then tip:AddLine(("%s  %.1f, %.1f"):format(zone, it.place.x * 100, it.place.y * 100), 1, 1, 1) end
        local s = SAY[it.state] or SAY.need
        tip:AddLine(s[1], s[2], s[3], s[4])
        if it.state ~= "done" then
          local who = librarian(b)
          if who then tip:AddLine("Librarian: " .. who, 1, 1, 1) end
        end
      end
    end
    tip:AddLine(ns.Pins.isWaypoint(items[1].place) and "Click: the arrow off again" or "Click: the arrow to it", 0.6, 0.8, 1)
  end

  local function bookClick(set, it, button)
    if button and button ~= "LeftButton" then return false end
    local Pins, p = ns.Pins, it.place
    if not Pins.canNavigate() then return false end
    if Pins.isWaypoint(p) then
      Pins.clearWaypoint()
      ns.sound("UI_MAP_WAYPOINT_SUPER_TRACK_OFF")
    elseif not Pins.setWaypoint(p.m, p.x, p.y) then
      ns.say("can't set a waypoint here")
    end
    return true
  end

  B.set = Marks.new("books", { level = 24, minZoom = 1.6, hit = 9, tip = bookTip, click = bookClick })

  -- drawn again when one changes (picked up, taken in): asked every little while the map's open
  local last
  function B.rebuild(force)
    local db = ns.db()
    local list = db and db.books and B.read()
    if not list or #list == 0 then
      if last ~= "" then
        last = ""
        Marks.setItems(B.set, {})
      end
      return
    end
    local states, items = {}, {}
    for i, b in ipairs(list) do
      local st = B.state(b)
      states[i] = st
      local need = st == "need"
      for _, p in ipairs(b.places) do
        items[#items + 1] = { wx = p.wx, wy = p.wy, tex = ICON, coords = TRIM, size = need and 16 or 13,
          a = need and 1 or 0.55, desat = not need, book = b, place = p, state = st,
          under = { tex = EDGE, size = need and 19 or 15, r = 0, g = 0, b = 0, a = need and 0.8 or 0.4 } }
      end
    end
    local now = table.concat(states, ",")
    if force or now ~= last then
      last = now
      Marks.setItems(B.set, items)
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Questie's patrol paths: the way an NPC walks (one with a quest for you, one to hand it in to, one
-- you're sent after), the lines Questie draws on Blizzard's map and the minimap. The same ones here,
-- as Questie has them: the ones it shows (its setting, the NPC's icon on the map), in its colours, lit
-- as it lights them (the NPC's icon pointed at); from the zones' detail in, as its icons
---------------------------------------------------------------------------------------------------
ns.DEFAULTS.questiePaths = true
local PW = { geo = setmetatable({}, { __mode = "k" }), shown = {}, dirty = true }
ns.QuestiePaths = PW

-- a path's points on this map, in a row (x1, y1, x2, y2 ...), and the box round them; false: not on it
local function pathGeometry(path)
  local g = PW.geo[path]
  if g ~= nil then return g end
  g = false
  local m, pts = path.uiMapId, path.points
  if type(m) == "number" and type(pts) == "table" and #pts >= 2 then
    local out, l, t, r, b = {}
    for _, p in ipairs(pts) do
      local wx, wy
      if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" then wx, wy = Geo.toWorld(m, p.x / 100, p.y / 100) end
      if wx then
        out[#out + 1], out[#out + 2] = wx, wy
        l, r = math.min(l or wx, wx), math.max(r or wx, wx)
        t, b = math.min(t or wy, wy), math.max(b or wy, wy)
      end
    end
    if #out >= 4 then g = { pts = out, l = l, t = t, r = r, b = b } end
  end
  PW.geo[path] = g
  return g
end

-- the paths Questie shows on its world map, each NPC's route once (its lit copy, else the most visible
-- one, as Questie draws them), with Questie's colours
function PW.collect()
  PW.dirty = false
  local QW = module("QuestieWaypoints")
  local db = ns.db()
  local list = {}
  if db and db.questie and db.questiePaths and QW and type(QW.paths) == "table" and type(QW.WorldMapAlpha) == "function" then
    local routes = {}
    for path in pairs(QW.paths) do
      if type(path) == "table" then
        local ok, alpha = pcall(QW.WorldMapAlpha, path)
        if ok and type(alpha) == "number" and alpha > 0 then
          local okL, lit = pcall(QW.IsHighlighted, path)
          local rank = alpha + ((okL and lit == true) and 2 or 0)
          local key = path.route or path
          local best = routes[key]
          if not best or rank > best.rank then routes[key] = { path = path, alpha = alpha, rank = rank } end
        end
      end
    end
    for _, s in pairs(routes) do
      local g = pathGeometry(s.path)
      if g then
        local okC, c = pcall(QW.Color, s.path)
        if not (okC and type(c) == "table") then c = { 1, 0.72, 0, 0.5 } end
        s.g, s.r, s.gr, s.b = g, c[1] or 1, c[2] or 0.72, c[3] or 0
        s.a = clamp((c[4] or 0.5) * s.alpha, 0, 1)
        list[#list + 1] = s
      end
    end
  end
  PW.shown = list
  PW.drawn = nil
end

-- drawn: the ones in view (and round it), zoomed in as far as Questie's icons show; again only as
-- that changes. As wide as Questie's setting, a dark edge round them
function PW.draw()
  local Lines = ns.Places and ns.Places.Lines
  if not Lines then return end
  PW.lines = PW.lines or Lines.new(8)
  local inView, keys = {}, {}
  if View.zoom() >= FROM and UI.frame and UI.frame:IsShown() then
    local l, t, r, b = View.worldRect(0.5)
    for i, s in ipairs(PW.shown) do
      local g = s.g
      if g.r >= l and g.l <= r and g.b >= t and g.t <= b then
        inView[#inView + 1] = s
        keys[#keys + 1] = i
      end
    end
  end
  local sig = table.concat(keys, ",")
  if sig == PW.drawn then return end
  PW.drawn = sig
  Lines.clear(PW.lines)
  local width = 3
  local qs = _G.Questie
  local profile = type(qs) == "table" and type(qs.db) == "table" and type(qs.db.profile) == "table" and qs.db.profile
  if profile and type(profile.waypointWidth) == "number" and profile.waypointWidth > 0 then width = profile.waypointWidth end
  local core = clamp(width * 0.7, 1.2, 8)
  for _, s in ipairs(inView) do
    local p = s.g.pts
    for k = 3, #p, 2 do
      Lines.add(PW.lines, p[k - 2], p[k - 1], p[k], p[k + 1], core + 2, 0, 0, 0, s.a * 0.6, 0)
      Lines.add(PW.lines, p[k - 2], p[k - 1], p[k], p[k + 1], core, s.r, s.gr, s.b, math.min(1, s.a * 1.5), 1)
    end
  end
end

-- Questie says when its paths change (an icon shown or hidden, its NPC pointed at, a setting): its map's
-- own redraw, followed here
local pathsHooked
function PW.hook()
  if pathsHooked then return end
  local wm = module("WaypointMap")
  if wm and type(wm.Invalidate) == "function" then
    hooksecurefunc(wm, "Invalidate", function() PW.dirty = true end)
    pathsHooked = true
  end
end

---------------------------------------------------------------------------------------------------
local nextQ, nextH, nextB, nextP = 0, 0, 0, 0
table.insert(ns.hooks.show, function()
  hookHandy()
  G.hook()
  PW.hook()
  Q.rebuild(true)
  H.rebuild(true)
  G.rebuild(true)
  B.rebuild(true)
  PW.collect()
  PW.draw()
end)
table.insert(ns.hooks.view, function()
  H.moved = true
  G.moved = true
  PW.moved = true
end)
table.insert(ns.hooks.tick, function(now)
  if now >= nextQ then
    nextQ = now + 1.5
    Q.rebuild()
  end
  -- (Questie's word, else a look every few seconds; the view moved: drawn again only where that changes)
  if (PW.dirty and now >= nextP) or (not pathsHooked and now >= nextP + 2.5) then
    nextP = now + 0.15
    PW.collect()
    PW.draw()
  elseif PW.moved then
    PW.moved = false
    PW.draw()
  end
  if (H.moved or H.dirty) and now >= nextH then
    nextH = now + 0.4
    local force = H.dirty
    H.moved, H.dirty = false, false
    H.rebuild(force)
  end
  if (G.moved or G.dirty) and now >= (G.next or 0) then
    G.next = now + 0.4
    local force = G.dirty
    G.moved, G.dirty = false, false
    G.rebuild(force)
  end
  if now >= nextB then
    nextB = now + 2
    B.rebuild()
  end
end)
table.insert(ns.hooks.setting, function(key)
  if key == "questie" then Q.rebuild(true) end
  if key == "handynotes" then H.rebuild(true) end
  if key == "gathermate" then G.rebuild(true) end
  if key == "books" then B.rebuild(true) end
  if key == "questie" or key == "questiePaths" then
    PW.collect()
    PW.draw()
  end
end)
