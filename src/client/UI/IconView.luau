--!strict
-- 3D icons: an icon_unit_<Type> / icon_structure_<Type> picture becomes a ViewportFrame showing the real model
-- (unit rigs from Render/Rig, structures from Assets.Models.Structures). The frame is a child of the icon
-- ImageLabel, so it keeps the icon's place and size. Anything else (spells, actions, a missing model) stays a picture.
-- Viewports are content, not layout: they are made here at runtime, the baked UI is untouched.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rig = require(script.Parent.Parent.Render.Rig)
local Animations = require(script.Parent.Parent.Render.Animations)

local IconView = {}

local FOV = 30
local DIR = Vector3.new(0.7, 0.3, -1).Unit -- from the front-right and a little above (units face -Z)

local models: { [string]: Model? } = {} -- built once per key, cloned into every viewport

local function unitModel(typeId: string): Model?
	local rig = Rig.acquire(typeId)
	local parts, cfs = {}, {}
	local n = Rig.place(rig, CFrame.identity, Animations.new(), parts, cfs, 0, false)
	for i = 1, n do
		(parts[i] :: BasePart).CFrame = cfs[i]
	end
	return rig.model
end

local function structureModel(typeId: string): Model?
	local prefab = ReplicatedStorage:FindFirstChild("Assets")
	for _, step in { "Models", "Structures", typeId } do
		prefab = prefab and prefab:FindFirstChild(step)
	end
	if not prefab then
		return nil
	end
	local copy = prefab:Clone()
	local model: Model
	if copy:IsA("Model") then
		model = copy
	else -- a root part with its looks inside
		model = Instance.new("Model")
		copy.Parent = model
	end
	for _, d in model:GetDescendants() do
		if d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	model:PivotTo(CFrame.identity)
	return model
end

local function build(key: string): Model?
	local cached = models[key]
	if cached ~= nil then
		return cached
	end
	local kind, id = string.match(key, "^icon_(%a+)_(.+)$")
	if kind ~= "unit" and kind ~= "structure" then
		return nil
	end
	local ok, model = pcall(if kind == "unit" then unitModel else structureModel, id :: string)
	if ok and model then
		models[key] = model
		return model
	end
	return nil -- not ready (the rig body has not loaded yet) or no such model: try again next time
end

-- Shows `key` in `icon` as a 3D view. False (and any old view removed) when the key has no model: use the picture.
function IconView.set(icon: ImageLabel, key: string?): boolean
	local view = icon:FindFirstChild("View") :: ViewportFrame?
	local model = if key then build(key) else nil
	if not (key and model) then
		if view then
			view:Destroy()
		end
		return false
	end
	if view and view:GetAttribute("Key") == key then
		return true
	end
	if view then
		view:Destroy()
	end
	view = Instance.new("ViewportFrame")
	local vp = view :: ViewportFrame
	vp.Name, vp.BackgroundTransparency, vp.Size, vp.ZIndex = "View", 1, UDim2.fromScale(1, 1), icon.ZIndex
	vp.Ambient, vp.LightColor, vp.LightDirection = Color3.fromRGB(150, 150, 165), Color3.fromRGB(255, 244, 225), Vector3.new(-0.6, -1.4, 0.5)
	vp:SetAttribute("Key", key)
	local clone = model:Clone()
	clone.Parent = vp
	local cf, size = clone:GetBoundingBox()
	local cam = Instance.new("Camera")
	cam.FieldOfView = FOV
	local dist = size.Magnitude * 0.5 * 0.9 / math.sin(math.rad(FOV / 2))
	cam.CFrame = CFrame.lookAt(cf.Position + DIR * dist, cf.Position)
	cam.Parent = vp
	vp.CurrentCamera = cam
	vp.Parent = icon
	return true
end

return IconView
