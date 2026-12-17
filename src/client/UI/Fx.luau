--!strict
-- Small tween helpers for the HUD's depth and motion. Everything is event-driven (a tween per hover,
-- press, open, change); nothing runs per frame and no instance is created: the UIScale / glow / flash
-- children these touch are baked into the templates (tools/studio/bake_hud.luau).

local TweenService = game:GetService("TweenService")

local Fx = {}

local SQUASH = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SPRING = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out) -- button presses keep their small overshoot
local OPEN = TweenInfo.new(0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out) -- panels land heavy, no bounce
local SLIDE = TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
local STAMP = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local CLOSE = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local FADE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SWEEP = TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
local BEAT = TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local SHAKE = TweenInfo.new(0.05, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, 3, true)
local PULSE = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true)
local BURST = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function play(instance: Instance, info: TweenInfo, goal: { [string]: any }): Tween
	local tween = TweenService:Create(instance, info, goal)
	tween:Play()
	return tween
end
Fx.play = play

local function scaleOf(parent: Instance, name: string): UIScale?
	local s = parent:FindFirstChild(name)
	return if s and s:IsA("UIScale") then s else nil
end

-- Hover: scale up and light the "Hover" glow; press: squash. Needs the child UIScale "Pop"; the
-- "Hover" ImageLabel is optional. Disabled controls only squash.
function Fx.wire(button: GuiButton)
	local pop = scaleOf(button, "Pop")
	if not pop then
		return
	end
	local glow = button:FindFirstChild("Hover")
	local over, down = false, false
	local function settle()
		local live = button:GetAttribute("State") ~= "Disabled"
		play(pop, if down then SQUASH else SPRING, { Scale = if down then 0.94 elseif over and live then 1.05 else 1 })
		if glow and glow:IsA("ImageLabel") then
			play(glow, FADE, { ImageTransparency = if over and live and not down then 0.45 else 1 })
		end
	end
	button.MouseEnter:Connect(function()
		over = true
		settle()
	end)
	button.MouseLeave:Connect(function()
		over, down = false, false
		settle()
	end)
	button.MouseButton1Down:Connect(function()
		down = true
		settle()
	end)
	button.MouseButton1Up:Connect(function()
		down = false
		settle()
	end)
end

-- Wires every baked button under `root` that has a Pop scale.
function Fx.wireAll(root: Instance)
	for _, d in root:GetDescendants() do
		if d:IsA("GuiButton") then
			Fx.wire(d)
		end
	end
end

-- A quick swell and back: "just became affordable / ready".
function Fx.pulse(button: GuiObject, amount: number?)
	local pop = scaleOf(button, "Pop")
	if pop then
		play(pop, PULSE, { Scale = 1 + (amount or 0.12) })
		task.delay(0.46, function()
			play(pop, FADE, { Scale = 1 })
		end)
	end
end

-- White burst over a control (child Frame "Flash"): ready / purchased.
function Fx.flash(target: GuiObject)
	local flash = target:FindFirstChild("Flash")
	if flash and flash:IsA("GuiObject") then
		flash.BackgroundTransparency = 0.35
		play(flash, BURST, { BackgroundTransparency = 1 })
	end
end

-- Shine across a control's picture (child "ShineClip/Shine": a white frame with the control's corner radius and a
-- UIGradient), left to right. The gradient's Offset moves, so the glow follows the rounded corners; nothing is clipped.
function Fx.shine(target: GuiObject)
	local clip = target:FindFirstChild("ShineClip")
	local band = if clip then clip:FindFirstChild("Shine") else nil
	local grad = if band then band:FindFirstChildWhichIsA("UIGradient") else nil
	if grad then
		grad.Offset = Vector2.new(-1.2, 0)
		play(grad, SWEEP, { Offset = Vector2.new(1.2, 0) })
	end
end

-- Wobble for "no": a locked slot clicked.
function Fx.shake(target: GuiObject)
	target.Rotation = 0
	local tween = play(target, SHAKE, { Rotation = 5 })
	tween.Completed:Once(function()
		target.Rotation = 0
	end)
end

-- Looping heartbeat on a UIScale (idle-miner badge). Returns the tween so the caller can stop it.
function Fx.beat(scale: UIScale, amount: number): Tween
	scale.Scale = 1
	return play(scale, BEAT, { Scale = 1 + amount })
end

-- Open a panel (a CanvasGroup with a UIScale "Open"): slide and scale up from `from` (offset in px
-- from where it ends, e.g. toward the key that opened it) with a Quart ease-out, fading in.
function Fx.open(panel: CanvasGroup, from: Vector2, home: UDim2, rest: number)
	local scale = scaleOf(panel, "Open")
	panel.Visible = true
	panel.Position = home + UDim2.fromOffset(from.X, from.Y)
	panel.GroupTransparency = 1
	if scale then
		scale.Scale = rest * 0.9
		play(scale, OPEN, { Scale = rest })
	end
	play(panel, OPEN, { Position = home })
	play(panel, FADE, { GroupTransparency = 0 })
end

-- Close it the other way; `done` runs once it is hidden (not if it was reopened meanwhile).
function Fx.close(panel: CanvasGroup, toward: Vector2, home: UDim2, done: () -> ())
	local scale = scaleOf(panel, "Open")
	if scale then
		play(scale, CLOSE, { Scale = scale.Scale * 0.85 })
	end
	play(panel, CLOSE, { Position = home + UDim2.fromOffset(toward.X, toward.Y) })
	local tween = play(panel, CLOSE, { GroupTransparency = 1 })
	tween.Completed:Once(function(state: Enum.PlaybackState)
		if state == Enum.PlaybackState.Completed then
			done()
		end
	end)
end

-- Slide a control to `to` (chrome put away while possessing, and back).
function Fx.slide(target: GuiObject, to: UDim2)
	play(target, SLIDE, { Position = to })
end

-- A choice just took effect (the army's stance): the control lands from 1.15 to 1 on its UIScale "Pop" or "Scale",
-- with its "Flash" burst when it has one. Controls without either are left alone.
function Fx.stamp(target: GuiObject)
	local scale = scaleOf(target, "Pop") or scaleOf(target, "Scale")
	if scale then
		scale.Scale = 1.15
		play(scale, STAMP, { Scale = 1 })
	end
	Fx.flash(target)
end

-- Fade a CanvasGroup (tooltips, billboard).
function Fx.fade(group: CanvasGroup, to: number)
	play(group, FADE, { GroupTransparency = to })
end

-- Floating "+N" / "-N" over a stat: pops up and fades.
function Fx.delta(label: TextLabel, text: string, color: Color3)
	label.Text, label.TextColor3, label.TextTransparency = text, color, 0
	label.Position = UDim2.new(label.Position.X.Scale, label.Position.X.Offset, 0, 8)
	play(label, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = UDim2.new(label.Position.X.Scale, label.Position.X.Offset, 0, -14), TextTransparency = 1 })
end

return Fx
