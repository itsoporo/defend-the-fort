--!strict
-- Castle yard dressing (Forge, Fletcher, Armory, Mason's Yard): while a building researches (server attribute
-- `Researching` = the upgrade id) it puffs smoke and throws sparks from its roof; a finished tier pops a burst.
-- The tier banners / glow themselves are server-side (parts with attribute MinLevel, see Sim showLevel).
-- Effects are the curated Assets.Vfx set through Vfx/Fx (Dust, HitArrow sparks, Boom): culled and budgeted there.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"))
local Upgrades = require(ReplicatedStorage.Shared:WaitForChild("Config"):WaitForChild("Upgrades"))
local Fx = require(script.Parent.Parent.Vfx.Fx)
local Looks = require(script.Parent.Parent.Render.UnitLooks)

local PUFF_EVERY = 0.5 -- s between smoke puffs of one working building
local UP = Vector3.yAxis
local rng = Random.new()

local function roof(part: BasePart): Vector3
	return part.Position + UP * (part.Size.Y / 2 - 0.6) -- about the chimney / ridge of the prefab
end

local function onUpgrade(d: any)
	if not d.done then
		Fx.play("Dust", d.position + UP * 1.5, { scale = 1 })
		return
	end
	local color = Looks.TeamColor[d.team] or Color3.new(1, 1, 1)
	local at = d.position + UP * 3
	Fx.play("Boom", at, { scale = 0.6, color = color })
	Fx.play("HitArrow", at + UP * 2, { scale = 2.5, count = 2, color = color })
end

local Yard = {}

function Yard.start()
	Net.Event.OnClientEvent:Connect(function(name: string, data: any)
		if name == "Upgrade" then
			onUpgrade(data)
		end
	end)
	local structures = Workspace:WaitForChild("Structures")
	local beat = 0
	while true do
		task.wait(PUFF_EVERY)
		beat += 1
		for _, part in structures:GetChildren() do
			local id = if part:IsA("BasePart") then part:GetAttribute("Researching") else nil
			if type(id) == "string" and id ~= "" and Upgrades.Buildings[part:GetAttribute("TypeId") :: string] then
				local p = part :: BasePart
				local jitter = Vector3.new(rng:NextNumber(-0.8, 0.8), 0, rng:NextNumber(-0.8, 0.8))
				Fx.play("Dust", roof(p) + jitter, { scale = 1, count = 1.5 })
				if beat % 2 == 0 then
					Fx.play("HitArrow", roof(p) - UP * 1.2 + jitter, { scale = 2.5, count = 1.5 })
				end
			end
		end
	end
end

return Yard
