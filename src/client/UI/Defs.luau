--!strict
-- Typed views of the shared config tables for strict client code. Holds no data of its own.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Units = require(ReplicatedStorage.Shared.Config.Units)

export type Unit = {
	name: string, faction: string, role: string, hotkey: number?, tier: number?, requires: string?,
	gold: number, mana: number, pop: number, hp: number, damage: number, range: number, speed: number,
	trainTime: number?, carry: number?, heal: number?, splash: number?,
	passive: { id: string, name: string, text: string },
}
export type Structure = {
	name: string, gold: number, hp: number?, buildTime: number,
	goldPerStud: number?, hpPerStud: number?, maxLength: number?, link: boolean?, -- walls
	from: string?, upgradeTo: string?, capacity: number?, garrisonMult: number?, damage: number?, range: number?, thorns: number?,
}
export type KeepTier = { name: string, gold: number?, mana: number?, buildTime: number?, popCap: number, hp: number }

return {
	Units = (Units.Defs :: any) :: { [string]: Unit },
	Roster = (Units.Roster :: any) :: { [string]: { string } },
	Counters = (Units.Counters :: any) :: { [string]: { [string]: number } },
	Structures = (Game.Structures :: any) :: { [string]: Structure },
	BuildOrder = (Game.BuildOrder :: any) :: { string },
	KeepTiers = (Game.KeepTiers :: any) :: { KeepTier },
}
