--!strict
-- Hover and selection outlines with pooled Roblox Highlight instances.
--   Highlights.hover(adornee, kind)   one hover mark at a time; the old one fades out while the new one fades in
--   Highlights.select(adornee, color, on)   a pooled selection outline per adornee (structures, a lone unit)
--   Highlights.group(color)   a Model that outlines everything parented into it with ONE Highlight (the renderer
--                             moves selected unit rigs in there, so a 60-unit selection costs one Highlight, not 60)
-- Roblox draws at most 31 enabled Highlights at once; this module never has more than ~10.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

export type Kind = "own" | "enemy"

local FADE = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local HOVER = {
	own = { fill = Color3.fromRGB(236, 240, 255), outline = Color3.fromRGB(255, 255, 255), fillT = 0.8, outlineT = 0.15 },
	enemy = { fill = Color3.fromRGB(255, 70, 60), outline = Color3.fromRGB(255, 90, 80), fillT = 0.8, outlineT = 0.1 },
}
local SELECT_FILL_T, SELECT_OUTLINE_T = 0.9, 0

type Mark = { hl: Highlight, tween: Tween?, adornee: Instance?, target: number } -- target: 0 = shown, 1 = fading out

local Highlights = {}

local folder: Folder? = nil
local free: { Mark } = {}
local hovered: Mark? = nil
local selected: { [Instance]: Mark } = {}

local function host(): Folder
	if not folder then
		local f = Instance.new("Folder")
		f.Name = "Highlights"
		f.Parent = Workspace
		folder = f
	end
	return folder :: Folder
end

local function newMark(): Mark
	local hl = Instance.new("Highlight")
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillTransparency, hl.OutlineTransparency = 1, 1
	hl.Parent = host()
	return { hl = hl, tween = nil, adornee = nil, target = 1 }
end

local function fadeTo(mark: Mark, fillT: number, outlineT: number)
	if mark.tween then
		mark.tween:Cancel()
	end
	local tween = TweenService:Create(mark.hl, FADE, { FillTransparency = fillT, OutlineTransparency = outlineT })
	mark.tween = tween
	tween:Play()
	return tween
end

local function show(mark: Mark, adornee: Instance, fill: Color3, outline: Color3, fillT: number, outlineT: number)
	mark.adornee = adornee
	mark.target = 0
	mark.hl.Adornee = adornee
	mark.hl.FillColor, mark.hl.OutlineColor = fill, outline
	fadeTo(mark, fillT, outlineT)
end

local function hide(mark: Mark)
	mark.target = 1
	local tween = fadeTo(mark, 1, 1)
	tween.Completed:Once(function(state: Enum.PlaybackState)
		if state == Enum.PlaybackState.Completed and mark.target == 1 then
			mark.hl.Adornee = nil
			mark.adornee = nil
			table.insert(free, mark)
		end
	end)
end

-- Fades the hover mark onto `adornee` (nil = off). Calling it every frame with the same adornee is free.
function Highlights.hover(adornee: Instance?, kind: Kind?)
	if hovered and hovered.adornee == adornee and hovered.target == 0 then
		return
	end
	if hovered then
		hide(hovered)
		hovered = nil
	end
	if adornee and kind then
		local look = HOVER[kind]
		local mark = table.remove(free) or newMark()
		show(mark, adornee, look.fill, look.outline, look.fillT, look.outlineT)
		hovered = mark
	end
end

-- What the hover mark is on right now (nil when off or fading out).
function Highlights.hovering(): Instance?
	return if hovered and hovered.target == 0 then hovered.adornee else nil
end

-- Team-coloured selection outline on one adornee; select(x, _, false) fades it out.
function Highlights.select(adornee: Instance, color: Color3, on: boolean)
	local mark = selected[adornee]
	if on and not mark then
		mark = table.remove(free) or newMark()
		selected[adornee] = mark
		show(mark, adornee, color, color, SELECT_FILL_T, SELECT_OUTLINE_T)
	elseif on and mark then
		mark.hl.FillColor, mark.hl.OutlineColor = color, color
	elseif not on and mark then
		selected[adornee] = nil
		hide(mark)
	end
end

-- A model whose children are all outlined by one Highlight. Parent models into it to select them.
function Highlights.group(color: Color3): Model
	local group = Instance.new("Model") -- a Folder adornee renders nothing
	group.Name = "Selected"
	group.Parent = Workspace
	local hl = Instance.new("Highlight")
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor, hl.OutlineColor = color, color
	hl.FillTransparency, hl.OutlineTransparency = SELECT_FILL_T, SELECT_OUTLINE_T
	hl.Adornee = group
	hl.Parent = group
	return group
end

return Highlights
