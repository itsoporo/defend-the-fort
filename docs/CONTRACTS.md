# Contracts — what every module can rely on

Original game: all names, shapes, colours, icons and effects are our own. Reference images are
mood and layout guides only; never reproduce a character, icon, logo or screen from them.

## World (replicated automatically, read on the client)

Ground is Y = 0. Lane runs along X (-230..230), width along Z (-60..60). Team 1 keep at
X = -200, team 2 at X = +200. All constants: `ReplicatedStorage.Shared.Config.Game`.

| Folder | Children | Attributes |
|---|---|---|
| `Workspace.Units` | one invisible anchored `Part` (`Config.Game.UnitSize`, 0.8 x 1.85 x 0.8, feet on Y = 0) per unit, named by id. The server moves its CFrame at 15 Hz; it faces its look vector. | `EntityId` number, `Kind`="Unit", `Team` 1/2 (3 = Wildkin, see below), `TypeId` (key of `Config.Units.Defs`), `HP`, `MaxHP`, `State`, `AttackTick` (increments once per swing/shot), `Carry` ("Gold"/"Mana"/nil) |
| `Workspace.Structures` | one `Part` per structure (greybox children inside) | `EntityId`, `Kind`="Structure", `Team`, `TypeId`="Keep", `HP`, `MaxHP`, `GarrisonCount` |
| `Workspace.Resources` | one `Part` per crystal node | `EntityId`, `Kind`="Resource", `Team`=0, `TypeId`="Gold"/"Mana", `Amount`, `Rich` |

Built structures: `TypeId` = `Tower` / `Wall` / `Outpost` with attributes `Built` (bool) and `Progress` 0..1; the Keep has neither.
Towers shoot, Walls stop enemy ground units, Outposts are miner drop-off points. A miner building has `State` = `Gather`.

`State` values: `Idle`, `Move`, `Attack`, `Gather`, `Return` (carrying a load home), `Garrisoned`
(hide the rig), `Dead` (part is destroyed 1.5 s later — play the death animation).

`ReplicatedStorage.MatchState` (Folder): attribute `Winner` (teamId) when the match ends, `StartTime`
(`Workspace:GetServerTimeNow()` at match start, for clocks).
`MatchState.Team1` / `Team2` (Folders): `Faction`, `Gold`, `Mana`, `Pop`, `PopCap`, `Stance`
("Defend"/"Advance"/"Retreat"), `KeepId`, `QueueCount`, `QueueType` (TypeId or ""), `QueueProgress` 0..1,
`Queue` (every queued TypeId in order, comma-separated; "" when empty),
`KeepTier` 1..3 (`Config.Game.KeepTiers`), `KeepUpgradeProgress` 0..1 (0 = no upgrade under way). The keep part also carries `Tier`.
`PowerReady_<id>` per overseer power cast at least once (`Config.Powers`): `Workspace:GetServerTimeNow()` when it is ready
again (absent = ready). A rallied unit's part carries `Buff` = "Rally" until the buff ends.

**Wildkin** (neutral, `Config.Game.Wildkin`): units with `Team` = 3 and `Config.Units` faction "Wildkin". Not a
playing team: no MatchState folder, no keep, cannot win or lose. Hostile to everyone, camped on the rich gold veins;
killing one pays its def's `bounty` to the killer's team (`Bounty` event). Colour them with `Looks.TeamColor[3]` (amber).

The local player's team: `Players.LocalPlayer:GetAttribute("Team")` (1, 2, or 0 = spectator; may
be nil for a moment after join — wait for it). Each player has a normal Roblox character (a translucent
"ghost" of their avatar, WalkSpeed 30, default Roblox camera and movement). Never script the camera.

## Commands (client -> server)

`require(ReplicatedStorage.Shared.Net).Command:FireServer(cmd)`. Server validates everything.

| `cmd.type` | Fields | Effect |
|---|---|---|
| `Move` | `unitIds`, `position: Vector3` | Walk there, ignore enemies |
| `AttackMove` | `unitIds`, `position` | Walk there, fight anything on the way |
| `Attack` | `unitIds`, `targetId` | Chase and attack an enemy unit or structure |
| `Gather` | `unitIds`, `resourceId` | Miners only: mine, carry home, repeat |
| `Garrison` | `unitIds`, `structureId` | Enter own keep: heal inside, archers add arrows |
| `Ungarrison` | `structureId` | Everyone out |
| `Stop` / `Hold` | `unitIds` | Clear orders / hold ground (attack in range, never chase) |
| `Stance` | `stance` = `Defend` / `Advance` / `Retreat` | Whole army: rally home / attack-move to enemy keep / garrison |
| `Formation` | `unitIds`, optional `position`, `perRow` (1-30), `gap` (studs, 1-8) | Line the units up in ranks (shields and blades in front, archers and casters behind) facing the enemy, holding ground |
| `Disperse` | `unitIds` (2+) | Spread the units out from their centre, keeping their arrangement; repeatable |
| `Train` | `unitType` | Queue a unit (max 5 queued). Fails silently if unaffordable, or if the def's `tier` (default 1) is above `KeepTier` (reason "needs the <tier name> (keep tier N)"). |
| `Build` | `structureType` + `position` + optional `yaw` (radians) + `unitIds` (miners); or `structureType = "Wall"` + `fromId` + `toId` + `unitIds`; or `structureId` + `unitIds` | Place a structure from `Config.Game.Structures` and send the miners to build it; wall two of your own Posts/Towers together (`link` defs: at most `maxLength` apart, costs `goldPerStud` x length); or send miners to an unfinished one. Defs with `from` (Tower) cannot be placed, only upgraded into. Without `yaw` the front (-Z) faces the enemy. Fails if unaffordable, overlapping or within `Game.BuildExclusion` of the enemy keep. With `queue = true` a miner already building appends the site to its job list and walks to it after the current one (Shift-placement does this; a dragged row queues every piece after the first). |
| `Upgrade` | `structureId` | A finished structure whose def has `upgradeTo` (Post -> Tower) becomes that type. It builds itself; the entity id changes (see the `Upgraded` event). Your own **Keep**: buys the next `Config.Game.KeepTiers` entry (`gold` + `mana`), which takes `buildTime` s while the keep keeps fighting and training; then `popCap`, max HP and built-in arrows rise and the keep grows corner towers. Same id. Refused while one is under way or at tier 3. |
| `Cast` | `power` (key of `Config.Powers.Defs`: `Strike` / `Rally` / `Mend`), `position: Vector3` (clamped to the map) | Overseer power: pays the def's `mana` and starts its `cooldown` (reasons "not ready", "not enough mana"). Strike: after `delay` s, `damage` to every enemy unit and structure (structures x`structureMult`, Wildkin included) within `radius`. Rally: own units within `radius` get x`damageMult` damage and x`speedMult` speed for `duration` s. Mend: own units within `radius` regain `heal` HP over `duration` s. |
| `CancelTrain` | `index` (1 = the unit in training) | Removes that entry from the training queue and refunds its full gold, mana and population. |
| `CancelBuild` | `structureId` | Abandons your own unfinished structure: refunds `floor(price x (1 - Progress))` gold (walls: price = `ceil(length x goldPerStud)`) and removes it (a `Death` event follows). Refused for a Tower rising from a Post. |

## Events (server -> all clients)

`Net.Event.OnClientEvent:Connect(function(name, data) ... end)`

| `name` | `data` |
|---|---|
| `Projectile` | `from`, `to` (entity ids), `fromPos`, `toPos` (ground positions), `kind` = "Arrow" or a mage's `bolt` ("Bolt" Lumen, "Hex" Hexer: one orb that bursts at `toPos`, radius = the def's `splash`), `time` (s of flight), `count` |
| `Heal` | `from` (healer id, or the previous ally in a chain heal), `to` (healed unit id), `amount` (HP actually restored, may be 0), `team`, `drain` (Leech only: id of the enemy drained, on the first jump) |
| `Death` | `id`, `kind`, `typeId`, `team`, `position` |
| `MatchEnd` | `winner` |
| `Built` | `id`, `typeId`, `team`, `position` |
| `Deposit` | `id` (miner), `team`, `amount`, `resType` ("Gold"/"Mana"), `position` |
| `Upgraded` | `from` (old id), `to` (new id), `typeId`, `team`, `position` |
| `KeepUpgrade` | `team`, `tier` (the tier being bought), `done` (false when it starts, true when it completes), `position` |
| `Bounty` | `team` (paid), `amount` (gold), `position` (where the Wildkin fell) |
| `Power` | `team` (caster), `power` (id), `position`, `radius`, `phase` = "Telegraph" (Strike only, with `delay` s until the hit: draw the warning) or "Impact"; Rally / Mend impacts add `targets` (unit ids) and `duration` |

Melee hits have no event: watch `AttackTick` on the attacker (it also ticks once per mage bolt and per healer cast).

**Shrine casters** (`role` Mage / Healer in `Config.Units`, `tier` 2). Neither has `ranged` (that means arrows:
towers and keep volleys take archers only). Mage: `bolt`, `splash`, plus `blind` (Lumen: the struck wait that long
before their next blow) or `curse` + `curseTime` (Hexer: the struck take x`curse` damage). Healer: `heal`, `chain` +
`chainRange` (Mender) or `drain` (Leech: heals only while draining `damage` from an enemy in range). Healers never
attack or garrison towers; they follow AttackMove orders a few studs behind the nearest own fighter.

## Server API (for AI and other server modules)

`Sim` = `require(ServerScriptService.Server.Sim)`. Passed in to `OpponentAI.start(Sim, teamId, difficulty)`.

- `Sim.execute(teamId, cmd) -> ok, reason` — same commands as above. The only way to act.
- `Sim.entities[id]` — `{ id, kind, team, typeId, pos: Vector3 (Y=0), hp, maxHp, radius }`;
  units add `def` (Config entry), `state`, `order`, `garrisonedIn`, `carry`; resources add `resType`, `amount`, `rich`;
  structures add `garrison` (array). **Read only.**
- `Sim.teams[teamId]` — `{ gold, mana, pop, popCap, queue, stance, keepId, tier, upgrade = { t, total }?, def = Config.Game.Teams[teamId] }`. Read only. Only teams 1 and 2.
- `Sim.camps` — Wildkin camps `{ def, pos, members = { unit }, respawnAt? }` (members may be dead: check `Sim.entities[m.id] == m`). Read only.
- `Sim.unitsOf(teamId)`, `Sim.resources()`, `Sim.enemyTeam(teamId)`, `Sim.nearestResource(pos, "Gold"|"Mana")`, `Sim.running`.

## Client structure

`src/client/Controllers/<Name>.luau` — ModuleScript returning `{ start = function() end }`.
`init.client.luau` starts each one in its own protected thread. Helpers go in your own folder.
`require(script.Parent.Parent.Selection)` from a controller — shared selection: `ids`, `set(ids)`,
`clear()`, `has(id)`, `Changed` (fires with ids).
`require(script.Parent.Parent.BuildMode)` — shared placement state: `current` (structure type or nil), `set(typeOrNil)`, `Changed`.
`require(script.Parent.Parent.PowerMode)` — shared power aiming: `current` (power id or nil), `pointer` (screen point), `set(idOrNil)`, `cast(groundOrNil)`, `Changed`. Controllers/Powers owns the bar and ring; Input casts / cancels.

## File ownership (parallel work — stay inside your files)

| Owner | Files |
|---|---|
| Core (lead) | `src/shared/**`, `src/server/Sim.luau`, `MapBuilder.luau`, `init.*.luau`, `src/client/Selection.luau`, `docs/CONTRACTS.md` |
| Input | `src/client/Controllers/Input.luau`, `src/client/Input/**` |
| Render + animation | `src/client/Controllers/UnitRenderer.luau`, `src/client/Render/**` |
| HUD | `src/client/Controllers/Hud.luau`, `src/client/UI/**` |
| VFX | `src/client/Controllers/Vfx.luau`, `src/client/Vfx/**`, `tools/vfx/**`, `assets/vfx/**` |
| Enemy AI | `src/server/AI/**` |
| Blender map | `tools/blender/map/**`, `assets/map/**` |
| Blender unit gear | `tools/blender/units/**`, `assets/units/**` |

Need a change in someone else's file or in the contract? Don't edit it: say so in your final report.

## Rules for subagents

- Do not use any Roblox Studio tool that changes state (no play/stop, no execute, no edits):
  Studio is shared and Rojo syncs your files into it. The lead does the playtests.
- No git commands. The lead commits.
- Check your Luau before finishing (from the repo root, must print no errors for your files):
  `rojo sourcemap default.project.json -o sourcemap.json; ./tools/bin/luau-lsp.exe analyze --sourcemap=sourcemap.json --definitions=tools/globalTypes.d.luau src`
- Current Roblox APIs: Input Action System or `UserInputService` (fine for prototype), `UserInputService.PreferredInput`
  for touch vs mouse, new Audio API (`AudioPlayer`) rather than `Sound`. No deprecated APIs (`wait`, `spawn`, `BodyVelocity`...).
- No asset ids exist yet. Anything visual must work with built-in primitives; hook real assets behind a
  config table that falls back when the id is 0.
- Keep it small. Performance target: 150 units on a phone.


## Defence line (structures)

- **Stakes** (Spike Barricade): cheap, blocks enemies, deals `thorns` damage per second to enemies touching it.
- **Post**: anchor for walls; upgrades to **Tower**. Towers have `GarrisonCount`; only ranged units (archers) may garrison (`Garrison` command, `capacity` 4). A tower fires one arrow of its own plus one per archer inside (`garrisonMult`).
- **Wall**: a segment between two posts. Its part is centred between them with X along the wall and `Size.X` = its length. Falls when either post falls.
- Structure parts are prefabs from `ReplicatedStorage.Assets.Models.Structures.<TypeId>`: a root BasePart (the footprint box, carries all attributes) with the visible parts inside it. Unfinished ones are drawn semi-transparent by the server. Always resolve a hit part to its ancestor that is a direct child of `Workspace.Structures`.
