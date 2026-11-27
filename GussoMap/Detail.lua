-- Gusso Map: up close. Zoomed far in, the game's own minimap tiles over the painted map (the terrain
-- as your minimap shows it, through each continent's land so the sea stays painted), and a cave's own
-- map (Blizzard's micro maps of caves and dungeon approaches) once it fills a good part of the view.
-- The tiles and caves: OpenMapData\Minimap.lua, Caves.lua (OpenMap's tables, MIT).

local _, ns = ...
local Geo, View, V, UI = ns.Geo, ns.View, ns.V, ns.UI
local smooth, call = ns.smooth, ns.call

ns.DEFAULTS.closeUp = true

local TILE = 1600 / 3            -- yards a minimap tile
local FROM, DEEP = 20, 90        -- zoom where the minimap comes in, and where it's at its strongest
local MIX, MIX_DEEP = 0.45, 0.85 -- ... its strength there (the painted map leads)
local MOST = 64                  -- tiles drawn at most
local CAVE = { 0.25, 0.5 }       -- a cave's share of the view where its map comes in

local D = { tiles = {}, pool = {}, masks = {}, caves = {}, cave = nil }
ns.Detail = D

local function layer()
  if D.frame then return D.frame end
  local f = CreateFrame("Frame", nil, UI.canvas)
  f:SetAllPoints(UI.canvas)
  f:SetFrameLevel(UI.canvas:GetFrameLevel() + 6)
  D.frame = f
  local c = CreateFrame("Frame", nil, UI.canvas)   -- (the caves over the minimap)
  c:SetAllPoints(UI.canvas)
  c:SetFrameLevel(UI.canvas:GetFrameLevel() + 6)
  D.caveFrame = c
  return f
end

-- the continent's land, for its tiles: the minimap's own sea left out
local function landMask(cont)
  local m = D.masks[cont]
  if m ~= nil then return m end
  local mapID = Geo.CONT_MAP[cont]
  local L, T, R, B = Geo.rect(mapID)
  m = false
  if L then
    m = D.frame:CreateMaskTexture()
    m:SetTexture(ns.MEDIA .. "MiniLand\\" .. mapID, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    m:SetPoint("TOPLEFT", UI.canvas, "TOPLEFT", L, -T)
    m:SetSize(R - L, B - T)
  end
  D.masks[cont] = m
  return m
end

local function drop(key)
  local t = D.tiles[key]
  t:Hide()
  t:SetTexture(nil)
  t:ClearAllPoints()
  D.tiles[key] = nil
  D.pool[#D.pool + 1] = t
end

local wanted = {}
function D.minimap(z)
  for k in pairs(wanted) do wanted[k] = nil end
  local db = ns.db()
  local mix = 0
  if db and db.closeUp and ns.MapMinimap then
    mix = smooth(z, FROM, FROM * 1.25) * (MIX + (MIX_DEEP - MIX) * smooth(z, FROM, DEEP))
  end
  if mix > 0.01 then
    local l, t, r, b = View.worldRect(0.1)
    for cont, list in pairs(ns.MapMinimap) do
      local xa, ya = Geo.toYards(cont, l, t)
      local xb, yb = Geo.toYards(cont, r, b)
      if xa and xb then
        local tx0, tx1 = math.floor(32 - math.max(ya, yb) / TILE), math.floor(32 - math.min(ya, yb) / TILE)
        local ty0, ty1 = math.floor(32 - math.max(xa, xb) / TILE), math.floor(32 - math.min(xa, xb) / TILE)
        tx0, ty0, tx1, ty1 = math.max(tx0, 0), math.max(ty0, 0), math.min(tx1, 63), math.min(ty1, 63)
        if (tx1 - tx0 + 1) * (ty1 - ty0 + 1) <= MOST then
          for tx = tx0, tx1 do
            for ty = ty0, ty1 do
              local fid = list[tx * 64 + ty]
              if fid then
                local key = cont * 4096 + tx * 64 + ty
                local tex = D.tiles[key]
                if not tex then
                  local u0, v0 = Geo.fromYards(cont, (32 - ty) * TILE, (32 - tx) * TILE)
                  local u1, v1 = Geo.fromYards(cont, (31 - ty) * TILE, (31 - tx) * TILE)
                  if u0 and u1 then
                    tex = table.remove(D.pool) or D.frame:CreateTexture(nil, "ARTWORK")
                    local mask = landMask(cont)
                    if tex.gmMask ~= mask then
                      if tex.gmMask then tex:RemoveMaskTexture(tex.gmMask) end
                      if mask then tex:AddMaskTexture(mask) end
                      tex.gmMask = mask
                    end
                    tex:SetTexture(fid, nil, nil, "LINEAR")
                    if tex.SetDesaturation then tex:SetDesaturation(0.3) end
                    tex:SetVertexColor(1, 0.96, 0.86)
                    tex:SetPoint("TOPLEFT", UI.canvas, "TOPLEFT", math.min(u0, u1), -math.min(v0, v1))
                    tex:SetSize(math.abs(u1 - u0), math.abs(v1 - v0))
                    tex:Show()
                    D.tiles[key] = tex
                  end
                end
                if tex then
                  wanted[key] = true
                  if tex.gmA ~= mix then
                    tex.gmA = mix
                    tex:SetAlpha(mix)
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  for key in pairs(D.tiles) do
    if not wanted[key] then drop(key) end
  end
end

-- the cave nearest the view's middle that fills enough of it, its map over the rest
local function caveRect(id, c)
  local r = D.caves[id]
  if r ~= nil then return r end
  local u0, v0 = Geo.fromYards(c[2], c[5], c[6])
  local u1, v1 = Geo.fromYards(c[2], c[3], c[4])
  r = (u0 and u1) and { math.min(u0, u1), math.min(v0, v1), math.max(u0, u1), math.max(v0, v1) } or false
  D.caves[id] = r
  return r
end

function D.caves_(z)
  local best, bestShare
  if ns.MapCaves and z >= FROM * 0.5 then
    local l, t, r, b = View.worldRect(0)
    for id, c in pairs(ns.MapCaves) do
      local rc = caveRect(id, c)
      if rc and rc[3] > l and rc[1] < r and rc[4] > t and rc[2] < b and V.cx >= rc[1] and V.cx <= rc[3] and V.cy >= rc[2] and V.cy <= rc[4] then
        local share = math.max((rc[3] - rc[1]) * V.s / V.w, (rc[4] - rc[2]) * V.s / V.h)
        if share >= CAVE[1] and (not bestShare or share > bestShare) then best, bestShare = id, share end
      end
    end
  end
  local obj = D.caveObj
  if not obj then
    obj = { tex = {} }
    obj.mask = D.caveFrame:CreateMaskTexture()
    obj.mask:SetTexture(ns.MEDIA .. "FeatherWide", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    D.caveObj = obj
  end
  if D.cave ~= best then
    for _, t in ipairs(obj.tex) do t:Hide() end
    D.cave = best
    if best then
      local c, rc = ns.MapCaves[best], D.caves[best]
      local w, h = rc[3] - rc[1], rc[4] - rc[2]
      obj.mask:ClearAllPoints()
      obj.mask:SetPoint("TOPLEFT", UI.canvas, "TOPLEFT", rc[1], -rc[2])
      obj.mask:SetSize(w, h)
      -- its art: 4 x 3 tiles of 256, the picture 1002 x 668 of them
      for i, fid in ipairs(c[11] or {}) do
        local t = obj.tex[i]
        if not t then
          t = D.caveFrame:CreateTexture(nil, "ARTWORK")
          t:AddMaskTexture(obj.mask)
          obj.tex[i] = t
        end
        local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
        local pw = col < 3 and 256 or 1002 - 768
        local ph = row < 2 and 256 or 668 - 512
        t:SetTexture(fid, nil, nil, "TRILINEAR")
        t:SetTexCoord(0, pw / 256, 0, ph / 256)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", UI.canvas, "TOPLEFT", rc[1] + col * 256 / 1002 * w, -(rc[2] + row * 256 / 668 * h))
        t:SetSize(pw / 1002 * w, ph / 668 * h)
        t:Show()
      end
    end
  end
  if best then
    local a = smooth(bestShare, CAVE[1], CAVE[2]) * 0.92
    for _, t in ipairs(obj.tex) do t:SetAlpha(a) end
  end
end

function D.update()
  if not UI.canvas or not ns.Art.built then return end
  layer()
  local z = View.zoom()
  D.minimap(z)
  D.caves_(z)
end

-- (on the map's moves, a few times a second at most: it lays out tiles)
local nextAt = 0
table.insert(ns.hooks.view, function()
  D.dirty = true
end)
table.insert(ns.hooks.tick, function(now)
  if D.dirty and now >= nextAt then
    D.dirty = false
    nextAt = now + 0.1
    D.update()
  end
end)
table.insert(ns.hooks.show, function() D.dirty = true end)
table.insert(ns.hooks.setting, function(key)
  if key == "closeUp" then D.dirty = true end
end)
