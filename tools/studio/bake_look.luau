--!nocheck
-- The "battleground" look: a dulled, desaturated world of dust, ash and scorched earth. Terrain palette, Lighting, Atmosphere
-- (heavy haze) and its post effects. The lane itself (a packed-dirt road, cobbled keep plazas) is tools/studio/build_terrain.luau. Run in Edit mode via execute_luau, then save the
-- place (idempotent; only touches the properties listed here, the Sky / DepthOfField and the terrain shape are left alone):
--     loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1/tools/studio/bake_look.luau"))()
-- Colours: no bright greens anywhere (grass is olive-ash), rocks are dark, the warm sun is weak and the fill is a flat grey so
-- shadows do not read blue. ColorCorrection pulls the whole frame a little further towards grey but stays gentle enough for the
-- blue / crimson team colours on units to read. Palette values are mirrored at the end of tools/studio/build_terrain.luau.
local Lighting = game:GetService("Lighting")
local terrain = workspace.Terrain
local M = Enum.Material

-- ---- terrain palette
for m, c in {
	[M.Grass] = Color3.fromRGB(96, 96, 68), [M.LeafyGrass] = Color3.fromRGB(88, 88, 64), [M.Ground] = Color3.fromRGB(118, 102, 82),
	[M.Mud] = Color3.fromRGB(70, 60, 52), [M.Rock] = Color3.fromRGB(66, 64, 62), [M.Slate] = Color3.fromRGB(52, 53, 58),
	[M.Cobblestone] = Color3.fromRGB(108, 102, 94), [M.Snow] = Color3.fromRGB(184, 186, 190),
} do
	terrain:SetMaterialColor(m, c)
end

-- ---- lighting
local function effect(class: string, name: string): Instance
	local e = Lighting:FindFirstChildOfClass(class) or Instance.new(class)
	e.Name = e.Name ~= class and e.Name or name
	e.Parent = Lighting
	return e
end
Lighting.Brightness = 2.4
Lighting.ClockTime = 15.6
Lighting.Ambient = Color3.fromRGB(88, 86, 84)
Lighting.OutdoorAmbient = Color3.fromRGB(126, 122, 118) -- flat grey fill: shadows read dusty, not blue
Lighting.ColorShift_Top = Color3.fromRGB(232, 208, 176)
Lighting.ColorShift_Bottom = Color3.fromRGB(88, 82, 72)
Lighting.ShadowSoftness = 0.5
Lighting.EnvironmentDiffuseScale = 0.7
Lighting.EnvironmentSpecularScale = 0.15
Lighting.GlobalShadows = true

local a = effect("Atmosphere", "Atmosphere")
a.Density, a.Offset, a.Glare, a.Haze = 0.4, 0.08, 0.1, 2.4
a.Color, a.Decay = Color3.fromRGB(150, 144, 136), Color3.fromRGB(104, 92, 80)

local cc = effect("ColorCorrectionEffect", "ColorCorrection")
cc.Saturation, cc.Contrast, cc.Brightness, cc.TintColor = -0.28, 0.1, 0.02, Color3.fromRGB(240, 232, 222)

local bl = effect("BloomEffect", "Bloom")
bl.Intensity, bl.Size, bl.Threshold = 0.32, 24, 0.98

local sr = effect("SunRaysEffect", "SunRays")
sr.Intensity, sr.Spread = 0.04, 0.6

game:GetService("ChangeHistoryService"):SetWaypoint("Battleground look")
return `look baked: effects: {#Lighting:GetChildren()} lighting children`
