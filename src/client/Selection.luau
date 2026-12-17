--!strict
-- Shared client selection state: the input controller writes it, HUD and renderer read it.
-- Control groups 1-5 and the fighters-only filter live here too (Ctrl+digit saves, digit recalls: see Controllers/Input).

local changed = Instance.new("BindableEvent")
local groupsChanged = Instance.new("BindableEvent")
local fightersChanged = Instance.new("BindableEvent")

local Selection = {
	ids = {} :: { number }, -- selected entity ids (own units, or one structure/resource)
	Changed = changed.Event,
	groups = {} :: { [number]: { number } }, -- control group number -> unit ids (may hold dead units; prune on recall)
	GroupsChanged = groupsChanged.Event, -- fires the group number whose members changed
	fightersOnly = true, -- HUD toggle, on by default: box / double-click skip miners and builders (kept for the whole match)
	FightersChanged = fightersChanged.Event, -- fires the new state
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

function Selection.setFightersOnly(on: boolean)
	if Selection.fightersOnly ~= on then
		Selection.fightersOnly = on
		fightersChanged:Fire(on)
	end
end

-- Remembers `ids` (empty = forget the group).
function Selection.saveGroup(n: number, ids: { number })
	Selection.groups[n] = if #ids > 0 then table.clone(ids) else nil
	groupsChanged:Fire(n)
end

return Selection
