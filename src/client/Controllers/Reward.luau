--!strict
-- Victory / unlock screen (baked: StarterGui.Reward, tools/studio/bake_reward.luau). The server sends the Event "Reward"
-- { stage, seconds, stars, unit? } after a campaign win; Preview=Reward shows a fixture. A little show: dim, card pop,
-- light rays turning, the unit's icon landing, name stamping in, the stars lighting one by one, then Continue.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local Units = require(ReplicatedStorage.Shared.Config.Units)
local UnitIcons = require(ReplicatedStorage.Shared.Config.UnitIcons)
local Fx = require(script.Parent.Parent.UI.Fx)
local Preview = require(script.Parent.Preview)

local Reward = {}

local GOLD, DIM_STAR = Color3.fromRGB(255, 200, 70), Color3.fromRGB(70, 76, 96)
local POP = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

export type Data = { stage: string, seconds: number, stars: number, unit: string? }

local function mmss(s: number): string
	return string.format("%d:%02d", s // 60, s % 60)
end

function Reward.start()
	local gui: any = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Reward", 10)
	if not gui then
		warn("[Reward] StarterGui.Reward is not baked (tools/studio/bake_reward.luau)")
		return
	end
	local camera = Workspace.CurrentCamera :: Camera
	local content, card, dim = gui.Content, gui.Content.Card, gui.Dim
	local run = 0 -- a newer show() cancels the older one's remaining steps

	local function fit()
		local view = camera.ViewportSize
		content.Scale.Scale = math.clamp(math.min(view.X / 920, view.Y / 620), 0.4, 1.5)
	end
	fit()
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)

	local function show(d: Data)
		run += 1
		local mine = run
		local function alive(): boolean
			return mine == run and gui.Enabled
		end
		local def: any = if d.unit then Units.Defs[d.unit] else nil
		card.Stage.Text = d.stage
		card.Time.Text = "Time  " .. mmss(d.seconds)
		card.NewTag.Visible = def ~= nil
		card.IconRing.Visible = def ~= nil
		card.UnitName.Text = if def then string.upper(def.name) else ""
		card.Role.Text = if def then `{def.faction} {def.role}` else ""
		card.IconRing.Icon.Image = if d.unit then UnitIcons[d.unit] or "" else ""
		card.Continue.Visible = false
		for i = 1, 3 do
			card.Stars["S" .. i].TextColor3 = DIM_STAR
		end

		gui.Enabled = true
		dim.BackgroundTransparency = 1
		card.Pop.Scale = 0
		card.IconRing.Pop.Scale = 0
		card.UnitName.TextTransparency = 1
		TweenService:Create(dim, TweenInfo.new(0.5), { BackgroundTransparency = 0.35 }):Play()
		TweenService:Create(card.Pop, POP, { Scale = 1 }):Play()
		content.Rays.Rotation = 0
		TweenService:Create(content.Rays, TweenInfo.new(24, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), { Rotation = 360 }):Play()

		task.wait(0.55)
		if not alive() then
			return
		end
		TweenService:Create(card.IconRing.Pop, POP, { Scale = 1 }):Play()
		task.wait(0.35)
		if not alive() then
			return
		end
		TweenService:Create(card.UnitName, TweenInfo.new(0.3), { TextTransparency = 0 }):Play()
		Fx.pulse(card.UnitName, 0.25)
		task.wait(0.35)
		for i = 1, 3 do
			if not alive() then
				return
			end
			local star = card.Stars["S" .. i]
			if i <= d.stars then
				star.TextColor3 = GOLD
				star.Pop.Scale = 1.7
				TweenService:Create(star.Pop, POP, { Scale = 1 }):Play()
			end
			task.wait(0.28)
		end
		card.Continue.Visible = true
		card.Continue.Pop.Scale = 0
		TweenService:Create(card.Continue.Pop, POP, { Scale = 1 }):Play()
	end

	Fx.wireAll(gui)
	card.Continue.Activated:Connect(function()
		run += 1
		gui.Enabled = false
	end)

	Net.Event.OnClientEvent:Connect(function(name: string, data: any)
		if name == "Reward" then
			task.spawn(show, data)
		end
	end)
	Preview.register("Reward", function()
		show({ stage = "STAGE 1  -  The Quiet Border", seconds = 312, stars = 3, unit = "Longbow" })
	end)
end

return Reward
