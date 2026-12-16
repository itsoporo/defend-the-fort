--!strict
-- Shared client selection state: the input controller writes it, HUD and renderer read it.

local changed = Instance.new("BindableEvent")

local Selection = {
	ids = {} :: { number }, -- selected entity ids (own units, or one structure/resource)
	Changed = changed.Event,
}

function Selection.set(ids: { number })
	Selection.ids = ids
	changed:Fire(ids)
end

function Selection.clear()
	Selection.set({})
end

function Selection.has(id: number): boolean
	return table.find(Selection.ids, id) ~= nil
end

return Selection
