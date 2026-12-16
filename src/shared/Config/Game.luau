-- Match + map constants. Lane runs along X; ground is Y = 0; team 1 is on -X, team 2 on +X.

local Game = {}

Game.Start = { gold = 400, mana = 0, popCap = 20, miners = 2, passiveGold = 1 } -- passiveGold per second
Game.MaxQueue = 5
Game.ProjectileSpeed = 60

Game.Keep = {
	hp = 3000,
	radius = 9, -- footprint used for range checks
	range = 45,
	cooldown = 1.2,
	baseArrows = 2, -- built-in garrison archers
	garrisonDamageMult = 3, -- anti-rush: x archer damage
	capacity = 10,
	healPerSec = 5,
}

Game.Map = {
	halfLength = 230,
	halfWidth = 60,
}

Game.Teams = {
	[1] = { faction = "Oathbound", keep = Vector3.new(-200, 0, 0), spawn = Vector3.new(-186, 0, 0), rally = Vector3.new(-168, 0, 0) },
	[2] = { faction = "Gravemark", keep = Vector3.new(200, 0, 0), spawn = Vector3.new(186, 0, 0), rally = Vector3.new(168, 0, 0) },
}

-- Crystal nodes. rich = 2.5x per trip (the Heart, mid-map).
Game.Resources = {
	{ type = "Gold", pos = Vector3.new(-170, 0, 34), amount = 3000 },
	{ type = "Gold", pos = Vector3.new(-170, 0, -34), amount = 3000 },
	{ type = "Mana", pos = Vector3.new(-150, 0, -48), amount = 1500 },
	{ type = "Gold", pos = Vector3.new(170, 0, 34), amount = 3000 },
	{ type = "Gold", pos = Vector3.new(170, 0, -34), amount = 3000 },
	{ type = "Mana", pos = Vector3.new(150, 0, 48), amount = 1500 },
	{ type = "Gold", pos = Vector3.new(0, 0, 26), amount = 8000, rich = true },
	{ type = "Gold", pos = Vector3.new(0, 0, -26), amount = 8000, rich = true },
	{ type = "Mana", pos = Vector3.new(0, 0, 0), amount = 5000, rich = true },
}
Game.ResourceRadius = 3
Game.RichMult = 2.5

return Game
