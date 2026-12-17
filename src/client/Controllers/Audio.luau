--!strict
-- Sound. Everything is authored in ReplicatedStorage.Assets.Audio (new Audio API: AudioPlayer ->
-- Wire -> AudioEmitter / AudioDeviceOutput); this controller only clones and plays.
--   Flat.<Name>   AudioPlayer wired to the speakers (music, ambience, UI)
--   World.<Name>  invisible Part with an AudioEmitter and a "Player" AudioPlayer, cloned to the spot
-- A name that is not in the folder is skipped, so sounds can be added without touching code paths.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Units = require(Shared.Config.Units)

local MAX_DISTANCE = 170 -- beyond this the fight is out of earshot
local MAX_VOICES = 10

local Audio = {}

local flat: Instance?, world: Instance?
local host: Instance
local voices = 0

local function play2d(name: string)
	local p = flat and flat:FindFirstChild(name)
	if p and p:IsA("AudioPlayer") then
		p.TimePosition = 0
		p:Play()
	end
end

local function play3d(name: string, position: Vector3, pitch: number?)
	local template = world and world:FindFirstChild(name)
	local camera = Workspace.CurrentCamera
	if not template or not template:IsA("BasePart") or voices >= MAX_VOICES then
		return
	end
	if camera and (camera.CFrame.Position - position).Magnitude > MAX_DISTANCE then
		return
	end
	local part = template:Clone()
	part.Position = position
	part.Parent = host
	local player = part:FindFirstChild("Player") :: AudioPlayer
	player.PlaybackSpeed = pitch or (0.92 + math.random() * 0.16)
	voices += 1
	player:Play()
	task.delay(3, function()
		voices -= 1
		part:Destroy()
	end)
end

local function watchUnit(part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	part:GetAttributeChangedSignal("AttackTick"):Connect(function()
		local def: any = Units.Defs[part:GetAttribute("TypeId") :: string]
		if def and (def.bolt or def.heal) then -- Shrine casters
			play3d(if def.bolt then "Cast" else "Heal", part.Position)
		elseif def and not def.ranged then -- arrows are heard on the Projectile event
			play3d(if def.role == "Spear" then "ShieldClang" else "SwordHit", part.Position)
		end
	end)
	-- miners swing while they gather or build
	local swinging = false
	local function swing()
		if swinging then
			return
		end
		swinging = true
		while part.Parent and part:GetAttribute("State") == "Gather" do
			play3d("Pickaxe", part.Position)
			task.wait(1.1)
		end
		swinging = false
	end
	part:GetAttributeChangedSignal("State"):Connect(swing)
	task.spawn(swing)
end

function Audio.start()
	local source = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Audio", 10)
	if not source then
		warn("[Audio] Assets.Audio is missing; the game is silent")
		return
	end
	host = source:Clone() -- players only sound while they live outside storage
	host.Parent = SoundService
	flat, world = host:FindFirstChild("Flat"), host:FindFirstChild("World")

	play2d("Music")
	play2d("Ambience")

	Net.Event.OnClientEvent:Connect(function(name: string, data: any)
		if name == "Projectile" then
			task.delay(data.time, play3d, "ArrowImpact", data.toPos)
		elseif name == "Death" and data.kind == "Structure" then
			play3d("StructureFall", data.position, 1)
		elseif name == "Built" or name == "Upgraded" then
			play3d("Hammer", data.position, 0.8)
		elseif name == "Power" then -- overseer powers: World.StrikeTelegraph / StrikeImpact / RallyImpact / MendImpact
			if data.phase ~= "Storm" and data.phase ~= "End" then -- Strike's Bolt reuses StrikeImpact
				play3d(`{data.power}{if data.phase == "Bolt" then "Impact" else data.phase}`, data.position, 1)
			end
		end
	end)

	local units = Workspace:WaitForChild("Units")
	for _, u in units:GetChildren() do
		watchUnit(u)
	end
	units.ChildAdded:Connect(watchUnit)

	local function hook(d: Instance)
		if d:IsA("GuiButton") then
			d.Activated:Connect(function()
				play2d("UiClick")
			end)
		end
	end
	local gui = Players.LocalPlayer:WaitForChild("PlayerGui")
	for _, d in gui:GetDescendants() do
		hook(d)
	end
	gui.DescendantAdded:Connect(hook)
end

return Audio
