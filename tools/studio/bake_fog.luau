-- Fog of war, minimap side (idempotent; bake_hud.luau makes the same two pieces on a full re-bake):
--   StarterGui.Hud.Templates.MinimapFog     the square Controllers/Fog clones into the map (position, size, alpha set at runtime)
--   StarterGui.Hud.MainFrame.Minimap.Map.Fog  the container for them: ZIndex 2, above the lane art, below the live dots (ZIndex 2, cloned later)
-- and resizes the baked minimap panel to the bigger width (Hud.luau sets the live size every layout).
-- The world half of the fog is plain Parts the controller makes at runtime: nothing to bake.
-- Run in Edit mode: loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1/tools/studio/bake_fog.luau"))()
local StarterGui = game:GetService("StarterGui")
local hud = StarterGui:FindFirstChild("Hud")
assert(hud, "StarterGui.Hud is not baked: run tools/studio/bake_hud.luau first")
local map = hud.MainFrame.Minimap.Map
local templates = hud.Templates

local MAP_W = 440
local MAP_H = math.min(math.round((MAP_W - 24) * 44 / 140) + 24, 220) -- Game.Map halfWidth / halfLength

local tpl = templates:FindFirstChild("MinimapFog") or Instance.new("Frame")
tpl.Name = "MinimapFog"
tpl.BorderSizePixel = 0
tpl.BackgroundColor3 = Color3.fromRGB(86, 90, 100)
tpl.BackgroundTransparency = 0.5
tpl.Parent = templates

local fog = map:FindFirstChild("Fog") or Instance.new("Frame")
fog.Name = "Fog"
fog.BackgroundTransparency = 1
fog.Size = UDim2.fromScale(1, 1)
fog.ZIndex = 2
fog.Parent = map

hud.MainFrame.Minimap.Size = UDim2.fromOffset(MAP_W, MAP_H)
print("[bake_fog] MinimapFog template + Map.Fog ready, minimap " .. MAP_W .. " x " .. MAP_H)
