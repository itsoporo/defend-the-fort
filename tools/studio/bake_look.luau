--!nocheck
-- The stylized "painted MOBA lane" look: terrain palette, stone-paved lane with worn dirt, Lighting and its
-- post effects. Run in Edit mode via execute_luau, then save the place (idempotent; only touches the properties
-- listed here, the Sky / DepthOfField and the terrain shape are left alone):
--     loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1/tools/studio/bake_look.luau"))()
-- Original look: saturated hand-painted greens, a cool violet fill so shadows read blue, a warm low sun, soft
-- shadows, a little bloom for the glow accents (Neon braziers, runes, tall-brush tips), gentle haze depth.
local Lighting = game:GetService("Lighting")
local Game = require(game.ReplicatedStorage.Shared.Config.Game)
local terrain = workspace.Terrain
local M = Enum.Material
local KEEP_X = Game.Teams[2].keep.X

-- ---- terrain palette
for m, c in {
	[M.Grass] = Color3.fromRGB(80, 146, 46), [M.LeafyGrass] = Color3.fromRGB(94, 164, 52), [M.Ground] = Color3.fromRGB(150, 114, 72),
	[M.Mud] = Color3.fromRGB(108, 82, 58), [M.Rock] = Color3.fromRGB(72, 76, 94), [M.Slate] = Color3.fromRGB(60, 66, 86),
	[M.Cobblestone] = Color3.fromRGB(128, 120, 112), [M.Snow] = Color3.fromRGB(236, 240, 248),
} do
	terrain:SetMaterialColor(m, c)
end

-- ---- stone-paved lane: the dirt road becomes cobblestone, then worn dirt patches are scuffed back in
local function roadZ(x: number): number -- same centre line as tools/studio/build_terrain.luau
	return 5 * math.sin(2 * math.pi * x / KEEP_X) + 1 * math.noise(x / 23, 0.3, 2.2)
end
local function hash(x: number, z: number): number
	return (math.sin(x * 12.9898 + z * 78.233) * 43758.5453) % 1
end
local X0 = KEEP_X + 6
local function region(x0, z0, x1, z1)
	return Region3.new(Vector3.new(x0, -8, z0), Vector3.new(x1, 4, z1)):ExpandToGrid(4)
end
terrain:ReplaceMaterial(region(-X0, -16, X0, 16), 4, M.Ground, M.Cobblestone)
local patches = 0
for x = -X0, X0 - 8, 8 do
	local rz = roadZ(x)
	for _, dz in { -7, -3, 1, 5 } do -- 8 x 4 stud cells
		local z = math.floor((rz + dz) / 4) * 4
		-- worn dirt: thickest at the road edges and in the middle of the lane, none inside the keep plazas
		local edge = math.abs(dz + 2) > 4
		if math.abs(math.abs(x) - KEEP_X) > 24 and hash(x, z) < (if edge then 0.34 else 0.14) then
			terrain:ReplaceMaterial(region(x, z, x + 8 - 0.01, z + 4 - 0.01), 4, M.Cobblestone, M.Ground)
			patches += 1
		end
	end
end

-- ---- lighting
local function effect(class: string, name: string): Instance
	local e = Lighting:FindFirstChildOfClass(class) or Instance.new(class)
	e.Name = e.Name ~= class and e.Name or name
	e.Parent = Lighting
	return e
end
Lighting.Brightness = 2.3
Lighting.ClockTime = 15.6
Lighting.Ambient = Color3.fromRGB(56, 64, 88)
Lighting.OutdoorAmbient = Color3.fromRGB(108, 122, 152) -- cool blue fill: shadows read cool against the warm sun
Lighting.ColorShift_Top = Color3.fromRGB(255, 214, 160)
Lighting.ColorShift_Bottom = Color3.fromRGB(120, 140, 90)
Lighting.ShadowSoftness = 0.45
Lighting.EnvironmentDiffuseScale = 0.85
Lighting.EnvironmentSpecularScale = 0.25
Lighting.GlobalShadows = true

local a = effect("Atmosphere", "Atmosphere")
a.Density, a.Offset, a.Glare, a.Haze = 0.26, 0.12, 0.25, 1.0
a.Color, a.Decay = Color3.fromRGB(190, 208, 228), Color3.fromRGB(205, 190, 165)

local cc = effect("ColorCorrectionEffect", "ColorCorrection")
cc.Saturation, cc.Contrast, cc.Brightness, cc.TintColor = 0.1, 0.1, 0, Color3.fromRGB(255, 249, 242)

local bl = effect("BloomEffect", "Bloom")
bl.Intensity, bl.Size, bl.Threshold = 0.5, 28, 0.92

local sr = effect("SunRaysEffect", "SunRays")
sr.Intensity, sr.Spread = 0.1, 0.65

game:GetService("ChangeHistoryService"):SetWaypoint("Stylized look")
return `look baked: {patches} worn-dirt patches, effects: {#Lighting:GetChildren()} lighting children`
