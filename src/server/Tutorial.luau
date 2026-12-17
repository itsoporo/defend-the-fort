--!strict
-- The Training Grounds objectives (Config/Campaign stage T0): a short chain of goals the player is walked through, checked
-- against the live Sim twice a second. Events to the player's client (Controllers/Tutorial shows them):
--   "Objective" { step, total, title, text }   a new goal
--   "ObjectiveDone" { step }                   the goal was met (tick + cheer)
-- The enemy is passive in this stage (init.server does not start its AI).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Net = require(ReplicatedStorage.Shared.Net)

local Tutorial = {}

type Step = { title: string, text: string, done: (sim: any) -> boolean }

local function any(sim: any, test: (e: any) -> boolean): boolean
	for _, e in sim.entities do
		if e.team == 1 and test(e) then
			return true
		end
	end
	return false
end

Tutorial.Steps = {
	{
		title = "Dig for gold",
		text = "Miners are your income. Click a Miner, then right-click a gold crystal (or use the Gold button above them).",
		done = function(sim)
			return any(sim, function(e)
				return e.typeId == "Delver" and e.state == "Gather"
			end)
		end,
	},
	{
		title = "Raise a Swordsman",
		text = "Press UNIT (Z) and pick the Swordsman. Training costs gold and a place in your population.",
		done = function(sim)
			return any(sim, function(e)
				return e.typeId == "Bladesworn"
			end)
		end,
	},
	{
		title = "Build a defence",
		text = "Press BUILDING (X) and place a Timber Post or Spike Barricade near the front line.",
		done = function(sim)
			return any(sim, function(e)
				return e.kind == "Structure" and table.find(Game.BuildOrder, e.typeId) ~= nil
			end)
		end,
	},
	{
		title = "Send the army",
		text = "Press ADVANCE (F4) and your whole army marches on the enemy.",
		done = function(sim)
			return sim.teams[1] ~= nil and sim.teams[1].stance == "Advance"
		end,
	},
	{
		title = "Break the Statue",
		text = "Destroy the enemy Statue to win the battle. Keep training units while you fight.",
		done = function(sim)
			return sim.winner == 1
		end,
	},
} :: { Step }

function Tutorial.run(sim: any, player: Player)
	task.spawn(function()
		local steps = Tutorial.Steps
		local step = 1
		task.wait(2)
		while step <= #steps and player.Parent do
			local s = steps[step]
			Net.Event:FireClient(player, "Objective", { step = step, total = #steps, title = s.title, text = s.text })
			while player.Parent and not s.done(sim) do
				if not sim.running and sim.winner ~= 1 then
					return -- lost or ended some other way
				end
				task.wait(0.5)
			end
			Net.Event:FireClient(player, "ObjectiveDone", { step = step })
			step += 1
			task.wait(1.4)
		end
	end)
end

return Tutorial
