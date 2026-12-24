-- Gusso Map: its settings, in a panel of its own over the map (the gear in the title bar, /gmap
-- settings). Each one a switch, a choice or a number, kept in GussoMapDB with the rest; a change goes
-- through GussoMapAPI.Set, so the map follows at once (other addons can set them the same way).

local _, ns = ...
local UI, Hover, sound, call, plain, clamp = ns.UI, ns.Hover, ns.sound, ns.call, ns.plain, ns.clamp

local S = { rows = {} }
ns.Settings = S

local W = 380          -- the panel's width
local ROW = 22         -- a switch's height
local PAD = 12

-- { "title", text } | { "check", key, label, tip, needs } | { "pair", check, check } |
-- { "choice", key, label, tip, { { value, word }, ... } } | { "number", key, label, tip, min, max, step, format } |
-- { "note", text }; needs: the addon it takes
local LIST = {
  { "title", "Map" },
  { "check", "bindM", "M opens Gusso Map",
    "Off: M opens Blizzard's map, and /gmap opens this one. L is always Blizzard's map with the quest log." },
  { "check", "pvpGameMap", "M opens Blizzard's map in battlegrounds",
    "In a battleground or an arena M opens Blizzard's map: it shows the battleground, you, your team and the flags. The game tells addons nothing of where you are there, so Gusso Map can't show you (/gmap still opens it)." },
  { "choice", "unexplored", "Unexplored areas", "Places you haven't been to yet: show them like the rest, dim them, or hide them.",
    { { "show", "Show" }, { "dim", "Dim" }, { "hide", "Hide" } } },
  { "number", "brightness", "Brightness", "A darker map, if it dazzles you at night.", 0.4, 1, 0.05,
    function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end },
  { "check", "moveFade", "See-through while you move", "The map fades while you run, until you point at it." },
  { "check", "closeUp", "Terrain and caves up close", "Zoomed far in: the terrain from the minimap, and the cave maps." },
  { "title", "On the map" },
  { "choice", "questAreas", "Quest areas",
    "Where your quests' objectives are (what to kill, loot or use), shaded as on Blizzard's map; point at one for its quest and what's left to do there, click it for the quest's page and the arrow to it, Shift+click it to track the quest (or stop tracking it). All: every quest of yours, the one you point at (in the list, its icon or its area) lit up over them. Just one: only that one, else the quest whose page is open, or the one you navigate to.",
    { { "all", "All" }, { "one", "Just one" }, { "off", "Off" } } },
  { "check", "minimapAreas", "Quest areas on the minimap too",
    "The same areas on the minimap, of the zones round you (not while the minimap turns with you). Point at one: its quest and what's left to do there; click it: the quest's page beside the map, and the arrow to it." },
  { "check", "gamePOI", "Your quests where Questie shows nothing",
    "The game's own marker for a quest of yours, as on Blizzard's map (a ? where to hand it in, else where what's left to do is), wherever Questie shows nothing for it in that zone: a quest it doesn't know, objectives it can't place, or its objective icons turned off in its settings. Point at one for the quest, click it for its page; the quest's page and Navigate go there too." },
  { "check", "questie", "Quests from every zone",
    "Questie's icons in every zone: quests to pick up, objectives, where to turn in. The tooltips are Questie's. Shift+click: a quest of yours tracked (or not any more); one you can't pick up yet, hidden. The quest you navigate to sits on a gold ring, as on Blizzard's map.",
    "Questie" },
  { "check", "questiePaths", "NPC patrol paths",
    "Where an NPC walks (one with a quest for you, one to hand it in to, one you're sent after): Questie's paths, as it draws them on the minimap and Blizzard's map, in its colours; lit while you point at the NPC's icon. Questie's own settings say which ones show and how wide.",
    "Questie" },
  { "check", "handynotes", "HandyNotes icons", "The icons of HandyNotes' plugins (rares, treasures ...), with their own tooltips.",
    "HandyNotes" },
  { "pair", { "check", "gathermate", "GatherMate2 nodes",
      "Herbs, ore, fishing spots ... where GatherMate2 has them: the kinds it shows on Blizzard's map, as you've set it up there (by default your own professions'). Point at one for what it is.",
      "GatherMate2" },
    { "check", "books", "Library books",
      "Where the library books lie, from Questie's database: bright the ones still to find, dim the ones you have or have taken to the librarian. Point at one for the book and your librarian, click it for the arrow to it.",
      "Questie" } },
  { "check", "gatherRouteMini", "Gathering routes on the minimap",
    "The gathering route of the zone you're in (the pick by Find me in the title bar: what to gather there, of what GatherMate2 has) on the minimap too, round you as you go; turned as the minimap turns.",
    "GatherMate2" },
  { "check", "questList", "Quest list beside the map",
    "Your quests by zone. Point at one to light up its icons on the map, click it to go to them. The book in the title bar switches it too." },
  { "check", "questAutoNav", "Navigate to the quests you pick up",
    "A quest you pick up is navigated to at once, as with Navigate on its page: the game's arrow to where to go, and to where you hand it in once it's done." },
  { "check", "questAutoTrack", "Track the quests you pick up",
    "A quest you pick up is tracked at once, in the game's tracker and Questie's (no more than the game tracks at a time)." },
  { "check", "questOpenTaken", "Open on a quest you've just picked up",
    "The map opened within 20 seconds of picking up a quest opens on it: its page beside the map, and the map on where to go and where to hand it in (a grey ? there, while the page is open)." },
  { "check", "dungeons", "Dungeons and raids",
    "Their entrances, with levels coloured for yours. Click one: its map, bosses, loot and quests." },
  { "check", "dungeonInside", "Dungeon map inside a dungeon",
    "Opened in a dungeon or raid, the map shows its own map on the floor you're on, the bosses killed this run and their loot." },
  { "check", "dungeonLocate", "Where you are inside",
    "Your arrow on the dungeon's map, and the map on the floor you're on; in Forever's own dungeons on a map of the game's own minimap tiles, the rooms above you left out. The game tells addons nothing of where you are inside, so its navigation is turned to flight masters in turn, a moment each, and you're found by where their markers stand on the screen: what it guided you to is put aside and its arrow on the screen hidden meanwhile. All the time you're inside, or (the setting below off) only while the map is open: then both are back as it closes." },
  { "check", "dungeonFollow", "Follow you inside all the time",
    "Where you are is kept track of from the moment you come into a dungeon or raid till you leave it, the map closed too: it opens on you at once, on the floor you're on. The game's navigation is turned to flight masters a few times a second as you go, and left alone while you stand. Whatever you have the game guide you to in there waits till you're out, its arrow too. While Blizzard's map is open, the navigation is yours." },
  { "check", "flight", "Flight masters, routes and times",
    "The ones you know green, the rest grey. Click one, then another: the route and the flight time (measured on your own flights)." },
  { "pair", { "check", "boats", "Boats", "Boats and airships. Click one: the map at the other end." },
    { "check", "zeppelins", "Zeppelins", "Click one: the map at the other end." } },
  { "check", "routes", "Boat and zeppelin routes", "Where they sail and fly, as a line on the map." },
  { "title", "Guild and friends" },
  { "pair", { "check", "guild", "Guild", "Guild members online: a badge on the zone they're in, or a dot where they are if they share their location." },
    { "check", "friends", "Friends", "Friends online: a badge on the zone they're in, or a dot where they are if they share their location." } },
  { "check", "share", "Share my location",
    "Your guild and friends with Gusso Map or OpenMap see you as a dot on their map. Sent every 10 s while you move, never from a dungeon, raid or battleground." },
  { "title", "Townsfolk" },
  { "pair", { "check", "tfVendor", "Vendors", nil, "Questie" }, { "check", "tfRepair", "Repairs", nil, "Questie" } },
  { "pair", { "check", "tfInnkeeper", "Innkeepers", nil, "Questie" }, { "check", "tfBanker", "Bankers", nil, "Questie" } },
  { "pair", { "check", "tfMailbox", "Mailboxes", nil, "Questie" }, { "check", "tfAuctioneer", "Auctioneers", nil, "Questie" } },
  { "pair", { "check", "tfStable", "Stable masters", nil, "Questie" }, { "check", "tfSpirit", "Spirit healers", nil, "Questie" } },
  { "pair", { "check", "tfClassTrainer", "Class trainers", nil, "Questie" }, { "check", "tfProfTrainer", "Profession trainers", nil, "Questie" } },
  { "check", "tfRare", "Rare mobs", nil, "Questie" },
  { "note", "From Questie's database; they show once you zoom into a zone." },
}
S.LIST = LIST

local function loaded(name)
  local fn = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
  return plain(call(fn, name)) and true or false
end

local function get(key)
  local db = ns.db()
  return db and db[key]
end

local function set(key, value)
  call(GussoMapAPI and GussoMapAPI.Set, key, value)
  S.sync()
end

local function tip(owner, label, text, needs)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine(label, 1, 0.82, 0)
  if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
  if needs and not loaded(needs) then GameTooltip:AddLine("Needs " .. needs, 1, 0.35, 0.3) end
  GameTooltip:Show()
end

local function hideTip() GameTooltip:Hide() end

---------------------------------------------------------------------------------------------------
-- the rows
---------------------------------------------------------------------------------------------------
-- a switch: its box, ticked when on; the whole line clicks
local function check(parent, item, x, y, w)
  local key, label, text, needs = item[2], item[3], item[4], item[5]
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, ROW)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  b.box = b:CreateTexture(nil, "ARTWORK")
  b.box:SetSize(20, 20)
  b.box:SetPoint("LEFT", b, "LEFT", 0, 0)
  b.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
  b.tick = b:CreateTexture(nil, "OVERLAY")
  b.tick:SetAllPoints(b.box)
  b.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
  b.label = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  b.label:SetPoint("LEFT", b.box, "RIGHT", 3, 0)
  b.label:SetPoint("RIGHT", b, "RIGHT", -2, 0)
  b.label:SetJustifyH("LEFT")
  b.label:SetText(label)
  b.key = key
  b:SetScript("OnClick", function(self)
    if not self.usable then return end
    local on = not get(key)
    set(key, on)
    sound(on and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
    if GameTooltip:GetOwner() == self then tip(self, label, text, needs) end
  end)
  b:SetScript("OnEnter", function(self) tip(self, label, text, needs) end)
  b:SetScript("OnLeave", hideTip)
  b.sync = function()
    b.usable = not needs or loaded(needs)
    b.tick:SetShown(get(key) and true or false)
    b:SetAlpha(b.usable and 1 or 0.45)
  end
  S.rows[#S.rows + 1] = b
  return b
end

-- one of a few: the chosen one lit
local function choice(parent, item, y)
  local key, label, text, opts = item[2], item[3], item[4], item[5]
  local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD + 2, -y)
  fs:SetText(label)
  local bw = math.floor((W - 2 * PAD) / #opts)
  local buttons = {}
  for i, o in ipairs(opts) do
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(bw - 4, 20)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD + (i - 1) * bw, -(y + 16))
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.text = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.text:SetText(o[2])
    b:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    b.value = o[1]
    b:SetScript("OnClick", function()
      set(key, o[1])
      sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
    end)
    b:SetScript("OnEnter", function(self) tip(self, label, text) end)
    b:SetScript("OnLeave", hideTip)
    buttons[i] = b
  end
  local row = { key = key, buttons = buttons }
  row.sync = function()
    local v = get(key)
    for _, b in ipairs(buttons) do
      local on = v == b.value
      b.bg:SetColorTexture(on and 0.32 or 0.12, on and 0.25 or 0.12, on and 0.08 or 0.13, 0.95)
      b.text:SetTextColor(on and 1 or 0.75, on and 0.82 or 0.75, on and 0 or 0.75)
    end
  end
  S.rows[#S.rows + 1] = row
  return y + 42
end

-- a number: its value, a step down or up
local function number(parent, item, y)
  local key, label, text, lo, hi, step, fmt = item[2], item[3], item[4], item[5], item[6], item[7], item[8]
  local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD + 2, -(y + 4))
  local function stepper(sign, x)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(22, 20)
    b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", x, -y)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.bg:SetColorTexture(0.12, 0.12, 0.13, 0.95)
    b.text = b:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 1)
    b.text:SetText(sign > 0 and "+" or "-")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    b:SetScript("OnClick", function()
      local v = tonumber(get(key)) or hi
      v = clamp(math.floor((v + sign * step) / step + 0.5) * step, lo, hi)
      set(key, v)
      sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
    end)
    b:SetScript("OnEnter", function(self) tip(self, label, text) end)
    b:SetScript("OnLeave", hideTip)
    return b
  end
  local up = stepper(1, -PAD)
  local down = stepper(-1, -PAD - 26)
  local row = { key = key, up = up, down = down, text = fs }
  row.sync = function()
    local v = clamp(tonumber(get(key)) or hi, lo, hi)
    fs:SetText(label .. ":  |cffffffff" .. fmt(v) .. "|r")
    up:SetAlpha(v < hi and 1 or 0.4)
    down:SetAlpha(v > lo and 1 or 0.4)
  end
  S.rows[#S.rows + 1] = row
  return y + 28
end

---------------------------------------------------------------------------------------------------
-- the panel
---------------------------------------------------------------------------------------------------
function S.build()
  if S.panel then return end
  local p = CreateFrame("Frame", nil, UI.frame)
  S.panel = p
  p:Hide()
  p:SetWidth(W)
  p:SetPoint("TOP", UI.info, "TOP", 0, -8)
  p:SetPoint("BOTTOM", UI.info, "BOTTOM", 0, 34)
  p:SetFrameLevel(UI.over:GetFrameLevel() + 84)
  p:EnableMouse(true)
  p:EnableMouseWheel(true)
  local bg = p:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(p)
  bg:SetColorTexture(0.055, 0.055, 0.065, 0.97)
  for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
    local line = p:CreateTexture(nil, "BORDER")
    line:SetPoint(side[1], p, side[1], 0, 0)
    line:SetPoint(side[2], p, side[2], 0, 0)
    line:SetHeight(1)
    line:SetColorTexture(1, 0.82, 0, 0.45)
  end
  local title = p:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  title:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -10)
  title:SetText("Gusso Map settings")
  local close = CreateFrame("Button", nil, p)
  close:SetSize(20, 20)
  close:SetPoint("TOPRIGHT", p, "TOPRIGHT", -6, -6)
  close.text = close:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  close.text:SetPoint("CENTER", close, "CENTER", 0, 1)
  close.text:SetText("x")
  close:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
  close:SetScript("OnClick", function() S.hide() end)
  S.close = close

  -- the rows, scrolling under the title
  local scroll = CreateFrame("ScrollFrame", nil, p)
  scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -32)
  scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 6)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetWidth(W)
  scroll:SetScrollChild(content)
  S.scroll, S.content = scroll, content
  local y = 4
  for _, item in ipairs(LIST) do
    local kind = item[1]
    if kind == "title" then
      local fs = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
      fs:SetPoint("TOPLEFT", content, "TOPLEFT", PAD, -(y + 6))
      fs:SetText(item[2])
      local line = content:CreateTexture(nil, "BORDER")
      line:SetPoint("TOPLEFT", content, "TOPLEFT", PAD, -(y + 22))
      line:SetPoint("TOPRIGHT", content, "TOPRIGHT", -PAD, -(y + 22))
      line:SetHeight(1)
      line:SetColorTexture(1, 0.82, 0, 0.25)
      y = y + 28
    elseif kind == "check" then
      check(content, item, PAD, y, W - 2 * PAD)
      y = y + ROW + 2
    elseif kind == "pair" then
      local half = math.floor((W - 2 * PAD) / 2)
      check(content, item[2], PAD, y, half - 4)
      check(content, item[3], PAD + half, y, half - 4)
      y = y + ROW + 2
    elseif kind == "choice" then
      y = choice(content, item, y + 2)
    elseif kind == "number" then
      y = number(content, item, y + 2)
    elseif kind == "note" then
      local fs = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
      fs:SetPoint("TOPLEFT", content, "TOPLEFT", PAD + 2, -(y + 4))
      fs:SetWidth(W - 2 * PAD)
      fs:SetJustifyH("LEFT")
      fs:SetText(item[2])
      y = y + 22
    end
  end
  S.contentH = y + 8
  content:SetHeight(S.contentH)
  -- (how far down it's scrolled: a thin bar on the right, when there's more than fits)
  local thumb = p:CreateTexture(nil, "OVERLAY")
  thumb:SetWidth(3)
  thumb:SetColorTexture(1, 0.82, 0, 0.5)
  S.thumb = thumb
  function S.placeThumb()
    local h = scroll:GetHeight() or 0
    local most = math.max(0, S.contentH - h)
    thumb:SetShown(most > 0 and h > 0)
    if most <= 0 or h <= 0 then return end
    local th = math.max(16, h * h / S.contentH)
    thumb:SetHeight(th)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -3, -(h - th) * scroll:GetVerticalScroll() / most)
  end
  p:SetScript("OnMouseWheel", function(_, delta)
    local most = math.max(0, S.contentH - (scroll:GetHeight() or 0))
    scroll:SetVerticalScroll(clamp(scroll:GetVerticalScroll() - delta * 40, 0, most))
    S.placeThumb()
  end)
  scroll:SetScript("OnSizeChanged", function() S.placeThumb() end)
  p:SetScript("OnShow", function() S.sync() S.placeThumb() end)
  table.insert(Hover.blockers, p)

  -- the gear in the title bar, by the quest list's book
  local QL = ns.QuestList
  local g = CreateFrame("Button", nil, UI.bar)
  g:SetSize(19, 19)
  if QL and QL.button then
    g:SetPoint("RIGHT", QL.button, "LEFT", -5, 0)
  else
    g:SetPoint("RIGHT", UI.bar, "RIGHT", -4, 0)
  end
  local icon = g:CreateTexture(nil, "ARTWORK")
  icon:SetAllPoints(g)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  g:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  g:SetScript("OnClick", function() S.toggle() end)
  g:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Settings", 1, 0.82, 0)
    GameTooltip:AddLine("What the map shows, and how", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  g:SetScript("OnLeave", hideTip)
  S.button = g

  -- and by it, the one that finds you: your own arrow, as on the map
  local fm = CreateFrame("Button", nil, UI.bar)
  fm:SetSize(19, 19)
  fm:SetPoint("RIGHT", g, "LEFT", -5, 0)
  local arrow = fm:CreateTexture(nil, "ARTWORK")
  arrow:SetAllPoints(fm)
  arrow:SetTexture("Interface\\AddOns\\GussoMap\\Media\\Player")
  fm:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  fm:SetScript("OnClick", function() call(ns.Map.findMe) end)
  fm:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Find me", 1, 0.82, 0)
    GameTooltip:AddLine("The map on you, at your zone's size, and a ping where you are (also /gmap me)", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  fm:SetScript("OnLeave", hideTip)
  S.findButton = fm
end

function S.sync()
  if not S.panel then return end
  for _, row in ipairs(S.rows) do row.sync() end
end

function S.show()
  if not (UI.frame and UI.frame:IsShown()) then call(ns.Map.open) end
  S.build()
  if not S.panel then return end
  S.panel:Show()
  S.sync()
  sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
end

function S.hide()
  if S.panel and S.panel:IsShown() then
    S.panel:Hide()
    GameTooltip:Hide()
    sound("IG_MAINMENU_OPTION_CHECKBOX_OFF")
  end
end

function S.toggle()
  if S.panel and S.panel:IsShown() then S.hide() else S.show() end
end

table.insert(ns.hooks.build, S.build)
table.insert(ns.hooks.hide, function() if S.panel then S.panel:Hide() end end)
-- (set elsewhere, from another addon's window too: the panel follows)
table.insert(ns.hooks.setting, function()
  if S.panel and S.panel:IsShown() then S.sync() end
end)
