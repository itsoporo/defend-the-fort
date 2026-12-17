--!strict
-- The one keymap. Every controller reads its keys from here so two actions can never share a key by
-- accident. `contexts` say when a binding is live; two bindings may share a key only if their contexts
-- never overlap (checked at load, see `Keys.check`). KeyCode names are strings so shared code stays pure.
--
--   world    : nothing special armed (the default RTS state)
--   panel    : a HUD panel (Unit Z / Building X / Spell C) is open: slot keys are 1-6
--   formation: F is held (formation preview)
--   waypoint : Ctrl held, drawing a Ctrl+right-click path (Enter or releasing Ctrl sends it)
--   possess  : controlling one unit directly
--   build / power / attack: an armed mode that Q / right click cancels
-- Escape is never bound: Roblox owns it for its menu. Q is the cancel / close key (formation and possess use Q
-- for their own things, so Cancel is not live there).

local Keys = {}

export type Binding = { key: string, contexts: { string }, label: string }

Keys.Bindings = {
	-- selection
	SelectGroup = { key = "One..Five", contexts = { "world" }, label = "Control groups 1-5 (Ctrl+digit saves)" },
	SelectAll = { key = "A", ctrl = true, contexts = { "world", "attack", "panel" }, label = "Select all fighters" },
	-- orders
	AttackMove = { key = "G", contexts = { "world", "attack", "panel" }, label = "Attack-move" },
	Stop = { key = "R", contexts = { "world", "attack", "panel" }, label = "Stop" },
	Hold = { key = "H", contexts = { "world", "attack", "panel" }, label = "Hold" },
	Disperse = { key = "B", contexts = { "world", "attack", "panel" }, label = "Disperse" },
	Formation = { key = "F", contexts = { "world", "attack", "panel" }, label = "Formation helper (hold F, click to send)" },
	FormationNext = { key = "E", contexts = { "formation" }, label = "Next formation" },
	FormationPrev = { key = "Q", contexts = { "formation" }, label = "Previous formation" },
	WaypointCommit = { key = "Return", contexts = { "waypoint" }, label = "Send the waypoint path (releasing Ctrl also sends it)" },
	FightersOnly = { key = "V", contexts = { "world", "panel" }, label = "Fighters only: box / double click / Ctrl+A skip miners" },
	Defend = { key = "J", contexts = { "world", "panel" }, label = "Defend stance" },
	Center = { key = "M", contexts = { "world", "panel" }, label = "Center stance (march to the Heart)" },
	Advance = { key = "K", contexts = { "world", "panel" }, label = "Advance stance (assault the enemy base)" },
	Retreat = { key = "L", contexts = { "world", "panel" }, label = "Retreat stance (everyone)" },
	FallBack = { key = "N", contexts = { "world", "panel" }, label = "Fall back: fighters garrison the keep" },
	MinersHome = { key = "I", contexts = { "world", "panel" }, label = "Miners garrison the keep" },
	-- panels
	PanelUnit = { key = "Z", contexts = { "world", "panel" }, label = "Unit panel" },
	PanelBuilding = { key = "X", contexts = { "world", "panel", "build" }, label = "Building panel" },
	PanelSpell = { key = "C", contexts = { "world", "panel", "power" }, label = "Spell panel" },
	PanelSlots = { key = "One..Six", contexts = { "panel" }, label = "Panel slots" },
	PanelUpgrades = { key = "Shift+One..Six", contexts = { "panel" }, label = "Castle upgrades (second row of the panel)" },
	KeepUpgrade = { key = "U", contexts = { "world", "panel" }, label = "Upgrade keep" },
	-- possession (Q releases; abilities use E / R / T / mouse buttons, so they only exist in this context)
	Possess = { key = "P", contexts = { "world", "possess" }, label = "Possess / release a unit" },
	PossessRelease = { key = "Q", contexts = { "possess" }, label = "Release the unit" },
	PossessAbility1 = { key = "E", contexts = { "possess" }, label = "Ability 1" },
	PossessAbility2 = { key = "R", contexts = { "possess" }, label = "Ability 2" },
	PossessAbility3 = { key = "T", contexts = { "possess" }, label = "Ability 3" },
	PossessBlock = { key = "F", contexts = { "possess" }, label = "Block / shield (hold)" },
	PossessAttack = { key = "Space", contexts = { "possess" }, label = "Attack (also left click)" },
	PossessMove = { key = "W..D", contexts = { "possess" }, label = "Move, relative to the camera (right-drag turns it)" },
	-- modes
	Cancel = { key = "Q", contexts = { "world", "panel", "waypoint", "build", "power", "attack" }, label = "Cancel / close (right click also cancels)" },
	CancelLast = { key = "Backspace", contexts = { "world", "panel" }, label = "Cancel the last queued unit or unfinished build" },
	Help = { key = "F1", contexts = { "world", "panel" }, label = "Controls" },
} :: { [string]: Binding & { ctrl: boolean? } }

-- Returns a list of "Key: A vs B" strings for bindings that share a key and a context.
function Keys.check(): { string }
	local problems = {}
	local seen: { [string]: string } = {}
	for name, b in Keys.Bindings do
		if not string.find(b.key, "%.%.") then
			for _, ctx in b.contexts do
				local id = ctx .. "|" .. b.key .. (if (b :: any).ctrl then "+ctrl" else "")
				if seen[id] and seen[id] ~= name then
					table.insert(problems, `{b.key} in {ctx}: {seen[id]} vs {name}`)
				end
				seen[id] = name
			end
		end
	end
	return problems
end

assert(#Keys.check() == 0, "Keys: " .. table.concat(Keys.check(), "; "))

return Keys
