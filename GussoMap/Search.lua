-- Gusso Map: search, in the title bar. Zones, cities, continents, dungeons and raids, flight masters:
-- type part of a name, Enter (or a click on a result) takes the map there and pings the place.
-- Up / Down (or Tab) pick among the results, Esc clears it.

local _, ns = ...
local Geo, View, V, UI, Over, Hover = ns.Geo, ns.View, ns.V, ns.UI, ns.Over, ns.Hover
local plain, call, clamp, sound = ns.plain, ns.call, ns.clamp, ns.sound

local F = { rows = {}, found = {}, sel = 1 }
ns.Search = F
local ROWS = 8
local KIND = {
  zone = { "zone", 0 }, city = { "city", 1 }, cont = { "continent", 2 }, dungeon = { "dungeon", 3 },
  raid = { "raid", 3 }, flight = { "flight master", 4 },
}

-- what can be found: { name, low, kind, map | wx, wy }
function F.index()
  if F.list then return F.list end
  local list, seen = {}, {}
  local function add(e)
    local key = e.kind .. "|" .. e.name
    if seen[key] or e.name == "" then return end
    seen[key] = true
    e.low = e.name:lower()
    list[#list + 1] = e
  end
  Geo.enumerate()
  for _, id in ipairs(Geo.continents) do
    local n = Geo.name(id)
    if n then add({ name = n, kind = "cont", map = id }) end
  end
  for id, z in pairs(Geo.zones) do
    local n = Geo.name(id)
    if n then add({ name = n, kind = z.city and "city" or "zone", map = id }) end
  end
  local places = ns.MapPlaces
  local ways = {}   -- (an instance entered from more than one zone: each way in by its zone's name)
  for _, e in ipairs(places and places.instances or {}) do
    for _, inst in ipairs(e[4]) do ways[inst[2]] = (ways[inst[2]] or 0) + 1 end
  end
  for _, e in ipairs(places and places.instances or {}) do
    local wx, wy = ns.Places.entrancePoint(e)
    if wx then
      for _, inst in ipairs(e[4]) do
        local zone = ways[inst[2]] > 1 and e.map and Geo.name(e.map)
        add({ name = inst[2] .. (zone and (" (" .. zone .. ")") or ""), kind = inst[3] and "raid" or "dungeon", wx = wx, wy = wy, inst = inst })
      end
    end
  end
  local FL = ns.Places.Flights
  for id, n in pairs(ns.MapFlights and ns.MapFlights.nodes or {}) do
    if FL.usable(id) then
      local wx, wy = Geo.fromYards(n[2], n[3], n[4])
      if wx then add({ name = n[1], kind = "flight", wx = wx, wy = wy }) end
    end
  end
  F.list = list
  return list
end

local WORD = "[%s%-%(',:]"
function F.find(text)
  local q = (text or ""):lower():match("^%s*(.-)%s*$")
  local out = {}
  if q == "" then return out end
  for _, e in ipairs(F.index()) do
    local pos = e.low:find(q, 1, true)
    if pos then
      local where = pos == 1 and 0 or (e.low:sub(pos - 1, pos - 1):find(WORD) and 1 or 2)
      e.score = where * 10 + KIND[e.kind][2]
      out[#out + 1] = e
    end
  end
  table.sort(out, function(a, b)
    if a.score ~= b.score then return a.score < b.score end
    if #a.name ~= #b.name then return #a.name < #b.name end
    return a.name < b.name
  end)
  return out
end

function F.go(e)
  if not e then return end
  if e.map then
    View.fitMap(e.map)
    local L, T, R, B = Geo.rect(e.map)
    if L and e.kind ~= "cont" then Over.startPing((L + R) / 2, (T + B) / 2) end
  else
    View.glide(e.wx, e.wy, math.max(V.s, View.fitWorld() * (e.kind == "flight" and 7 or 6)))
    Over.startPing(e.wx, e.wy)
  end
  sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
  F.box:SetText("")
  F.box:ClearFocus()
  F.results:Hide()
end

function F.showResults()
  local found = F.found
  local res = F.results
  local n = math.min(#found, ROWS)
  if n == 0 then
    res:SetShown(F.box:GetText() ~= "" and F.box:HasFocus())
    F.empty:SetShown(res:IsShown())
    for _, r in ipairs(F.rows) do r:Hide() end
    res:SetHeight(24)
    return
  end
  F.empty:Hide()
  F.sel = clamp(F.sel, 1, n)
  for i = 1, n do
    local r = F.rows[i]
    if not r then
      r = CreateFrame("Button", nil, res)
      r:SetHeight(18)
      r:SetPoint("TOPLEFT", res, "TOPLEFT", 3, -3 - (i - 1) * 18)
      r:SetPoint("TOPRIGHT", res, "TOPRIGHT", -3, -3 - (i - 1) * 18)
      r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
      r.sel = r:CreateTexture(nil, "BACKGROUND")
      r.sel:SetAllPoints(r)
      r.sel:SetColorTexture(1, 0.82, 0.3, 0.16)
      r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
      r.name:SetPoint("RIGHT", r, "RIGHT", -90, 0)
      r.name:SetJustifyH("LEFT")
      r.kind = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      r.kind:SetPoint("RIGHT", r, "RIGHT", -6, 0)
      r:SetScript("OnClick", function(self) F.go(self.entry) end)
      F.rows[i] = r
    end
    local e = found[i]
    r.entry = e
    r.name:SetText(e.name)
    local c = e.inst and { ns.Places.instanceColor(e.inst) } or nil
    if c then r.name:SetTextColor(c[1], c[2], c[3]) else r.name:SetTextColor(1, 1, 1) end
    r.kind:SetText(KIND[e.kind][1])
    r.sel:SetShown(i == F.sel)
    r:Show()
  end
  for i = n + 1, #F.rows do F.rows[i]:Hide() end
  res:SetHeight(6 + n * 18)
  res:Show()
end

function F.build()
  if F.box then return end
  local bar = UI.bar
  local box = CreateFrame("EditBox", nil, bar)
  box:SetSize(176, 17)
  box:SetPoint("LEFT", bar, "LEFT", 4, -1)
  box:SetAutoFocus(false)
  box:SetMaxLetters(40)
  box:SetFontObject("GameFontHighlightSmall")
  box:SetTextInsets(18, 6, 0, 0)
  local bg = box:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(box)
  bg:SetColorTexture(0, 0, 0, 0.5)
  local line = box:CreateTexture(nil, "BORDER")
  line:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
  line:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
  line:SetHeight(1)
  line:SetColorTexture(1, 0.82, 0, 0.25)
  local icon = box:CreateTexture(nil, "ARTWORK")
  icon:SetSize(12, 12)
  icon:SetPoint("LEFT", box, "LEFT", 4, 0)
  icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
  icon:SetVertexColor(0.75, 0.75, 0.75)
  local hint = box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  hint:SetPoint("LEFT", box, "LEFT", 18, 0)
  hint:SetText("Search zones, dungeons, flight masters ...")
  F.box, F.hint, F.line = box, hint, line

  local res = CreateFrame("Frame", nil, UI.frame)
  res:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -3)
  res:SetWidth(290)
  res:SetHeight(24)
  res:SetFrameLevel(UI.over:GetFrameLevel() + 70)
  res:EnableMouse(true)
  local rbg = res:CreateTexture(nil, "BACKGROUND")
  rbg:SetAllPoints(res)
  rbg:SetColorTexture(0.04, 0.04, 0.05, 0.95)
  local rim = res:CreateTexture(nil, "BORDER")
  rim:SetPoint("TOPLEFT", res, "TOPLEFT", 0, 0)
  rim:SetPoint("TOPRIGHT", res, "TOPRIGHT", 0, 0)
  rim:SetHeight(1)
  rim:SetColorTexture(1, 0.82, 0, 0.5)
  F.empty = res:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  F.empty:SetPoint("LEFT", res, "LEFT", 9, 0)
  F.empty:SetText("Nothing found")
  res:Hide()
  F.results = res
  table.insert(Hover.blockers, res)

  box:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    hint:SetShown(text == "" and not self:HasFocus())
    F.found, F.sel = F.find(text), 1
    F.showResults()
  end)
  box:SetScript("OnEditFocusGained", function()
    hint:Hide()
    line:SetColorTexture(1, 0.82, 0, 0.8)
    F.index()
  end)
  box:SetScript("OnEditFocusLost", function(self)
    hint:SetShown((self:GetText() or "") == "")
    line:SetColorTexture(1, 0.82, 0, 0.25)
    -- (later: a click on a result lands first)
    C_Timer.After(0.25, function()
      if not self:HasFocus() then res:Hide() end
    end)
  end)
  box:SetScript("OnEnterPressed", function()
    local e = F.found[F.sel]
    if e then
      F.go(e)
    else
      box:ClearFocus()
    end
  end)
  box:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
    res:Hide()
  end)
  local function move(step)
    local n = math.min(#F.found, ROWS)
    if n == 0 then return end
    F.sel = (F.sel - 1 + step) % n + 1
    F.showResults()
  end
  box:SetScript("OnTabPressed", function() move(IsShiftKeyDown() and -1 or 1) end)
  box:SetScript("OnArrowPressed", function(_, key)
    if key == "UP" then move(-1) elseif key == "DOWN" then move(1) end
  end)
end

table.insert(ns.hooks.build, F.build)
table.insert(ns.hooks.hide, function()
  if F.box then
    F.box:SetText("")
    F.box:ClearFocus()
    F.results:Hide()
  end
end)
