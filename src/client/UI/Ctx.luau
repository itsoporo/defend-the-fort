--!strict
-- What Controllers/Hud hands to its helper modules (UI/Groups, UI/Billboard, UI/Info): the baked
-- tree and the shared helpers, so each module stays a few hundred lines. Types only.

local Descriptions = require(script.Parent.Descriptions)

export type Ctx = {
	gui: ScreenGui,
	main: any, -- StarterGui.Hud.MainFrame (the tree is documented in Controllers/Hud)
	templates: any,
	player: Player,
	teamId: number,
	team: Instance, -- MatchState.TeamN of the shown team (a Folder)
	enemy: Instance,
	units: Instance, -- Workspace.Units
	structures: Instance,
	send: ({ [string]: any }) -> (),
	toast: (string, boolean?, string?) -> (), -- text, bad, kind ("bad" / "alert" / "info", UI/ToastStack)
	tip: (GuiObject, () -> Descriptions.Entry) -> (),
	click: (GuiButton, () -> ()) -> (),
	setIcon: (ImageLabel, string?) -> boolean,
	showCost: (any, number, number) -> (),
	findEntity: (number?) -> BasePart?,
	attr: (string) -> number, -- numeric attribute of the shown team's folder
	queue: () -> { string },
	cancelTrain: (number) -> (),
	touch: () -> boolean,
}

return {}
