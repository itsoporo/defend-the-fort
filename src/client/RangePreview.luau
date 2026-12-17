--!strict
-- "What it will grow to": the HUD (UI/Info) says which structure type the selected structure becomes while the pointer is on its
-- Upgrade button; Controllers/PathLines draws that type's range circle and a ghost of it on the spot. Cleared on leave / deselect.

local RangePreview = {
	part = nil :: BasePart?, -- the selected structure being upgraded
	toType = nil :: string?, -- its Game.Structures key afterwards
}

function RangePreview.set(part: BasePart?, toType: string?)
	RangePreview.part, RangePreview.toType = part, toType
end

function RangePreview.clear()
	RangePreview.part, RangePreview.toType = nil, nil
end

return RangePreview
