--!strict
-- The open popups of the HUD (the Z / X / C panel, the controls card, ...). One place answers "is there
-- something to close?": Q closes the newest one (Input), and a click outside every open popup closes it
-- (Hud). A popup lists the frames that count as inside it, so a click on its own button never closes it.

export type Popup = {
	isOpen: () -> boolean,
	close: () -> (),
	inside: () -> { GuiObject }, -- the frames of the popup and of the controls that toggle it
}

local popups: { Popup } = {}
local order: { Popup } = {} -- most recently opened last

local Popups = {}

function Popups.register(popup: Popup)
	table.insert(popups, popup)
end

-- Call when a popup opens: it becomes the one Q closes first.
function Popups.opened(popup: Popup)
	local i = table.find(order, popup)
	if i then
		table.remove(order, i)
	end
	table.insert(order, popup)
end

-- Closes the newest open popup; false when none is open.
function Popups.closeTop(): boolean
	for i = #order, 1, -1 do
		local popup = order[i]
		if popup.isOpen() then
			popup.close()
			return true
		end
		table.remove(order, i)
	end
	return false
end

local function covers(frame: GuiObject, pos: Vector2): boolean
	if not frame.Visible then
		return false
	end
	local at, size = frame.AbsolutePosition, frame.AbsoluteSize
	return pos.X >= at.X and pos.X <= at.X + size.X and pos.Y >= at.Y and pos.Y <= at.Y + size.Y
end

-- Closes every open popup the point (GUI space, as InputObject.Position) is outside of; returns how many closed.
function Popups.clickAt(pos: Vector2): number
	local closed = 0
	for _, popup in popups do
		if popup.isOpen() then
			local over = false
			for _, frame in popup.inside() do
				if covers(frame, pos) then
					over = true
					break
				end
			end
			if not over then
				popup.close()
				closed += 1
			end
		end
	end
	return closed
end

return Popups
