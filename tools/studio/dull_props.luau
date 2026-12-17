--!nocheck
-- Battleground look for the textured world-art props (trees, boulders, fences, carts, Heart stones...): their colour
-- comes from a texture, so they are dulled by tinting. MeshPart.Color multiplies the texture (SurfaceAppearance.Color for the
-- boulders), which darkens and shifts the greens towards olive / ash; the global ColorCorrection (bake_look.luau) does the
-- rest. Absolute values, so re-running is harmless. Run in Edit mode (execute_luau), then save the place:
--     loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1/tools/studio/dull_props.luau"))()
-- Touches the prefabs (ReplicatedStorage.Assets.Models.Props, so dress_map.luau re-runs inherit it) and every placed copy in
-- Workspace.Map.Props / Workspace.Map.Heart. The crystal nodes, the keeps, statues and units are left alone.
local rgb = Color3.fromRGB
local TINT = {
	Oak = rgb(150, 136, 104), Pine = rgb(138, 130, 106), -- greens -> dry olive
	Boulders = rgb(132, 130, 128), Rocks = rgb(150, 148, 146),
	Fence = rgb(190, 182, 168), Cart = rgb(190, 182, 168), Crates = rgb(190, 182, 168), Waymarker = rgb(176, 172, 166),
	Banner = rgb(170, 160, 150),
	HeartDais = rgb(160, 156, 152), HeartStone = rgb(160, 156, 152), HeartStoneBroken = rgb(160, 156, 152),
}
local n = 0
local function dull(p: Instance)
	local c = TINT[p.Name]
	if c and p:IsA("MeshPart") then
		p.Color = c
		local sa = p:FindFirstChildOfClass("SurfaceAppearance")
		if sa then
			sa.Color = c
		end
		n += 1
	end
end
for _, root in { game.ReplicatedStorage.Assets.Models.Props, workspace.Map.Props, workspace.Map.Heart } do
	for _, d in root:GetDescendants() do
		dull(d)
	end
end
game:GetService("ChangeHistoryService"):SetWaypoint("Dull props")
return "dulled " .. n .. " MeshParts"
