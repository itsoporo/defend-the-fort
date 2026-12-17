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

**Statue** (`TypeId`="Statue", one per team, `Config.Game.Statue`, position `Game.Teams[n].statue`, in front of the keep): the
WIN CONDITION. The match ends (`Winner`, `MatchEnd`) when a Statue falls; the keep is only the production base: losing it stops
training (`Train` fails "your keep has fallen") but does not end the match. Same attributes as other structures (`HP`, `MaxHP`,
`Team`, `TypeId`, `EntityId`); no `Built`/`Progress`. Prefabs `Assets.Models.Structures.Statue1/2` (tools/studio/bake_statues.luau).

**Castle yard** (`Config.Upgrades`, `Config.Game.Yard`): four mini buildings beside each keep, `TypeId` = `Forge` / `Fletcher` /
`Armory` / `MasonYard` (prefabs `Assets.Models.Structures.<TypeId><team>`, tools/studio/bake_castle_yard.luau; position
`Game.Teams[n].yard[TypeId]`, 17.5 studs to either side of the keep, facing the enemy). Structures like the rest (selectable,
`EntityId` / `Team` / `TypeId`) but invulnerable and never targeted (`Invulnerable` = true, HP 1, no bar). Attributes:
`Upgrades` ("MeleeDamage" or "ArcherDamage,ArcherRange", ... the upgrade ids sold there), `Level` 0..3 (highest tier
researched there: banners, glow and trim appear), `Researching` (upgrade id under way, "" when idle).
Structures that show archers (Keep, Tower, Outpost) carry `Archers` (number: keep = tier arrows + garrisoned archers, Tower = 1 +
garrisoned archers, Outpost = garrisoned archers); Posts show one lookout (client rule). Walls carry `WallTier` (0 Timber, 1 Reinforced, 2 Stone).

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
`StatueId`, `StatueHP`, `StatueMaxHP` per team (the win-condition Statue; HP 0 once it has fallen).
`MatchState` also carries the **Heart** (map centre, `Config.Game.Heart`): `HeartOwner` (0 nobody / 1 / 2), `HeartClaimant`
(the team currently ahead, 0 = none) and `HeartProgress` 0..1 (how far the claimant is toward holding it; 1 = held). The holder
earns x`goldMult` passive gold + `manaPerSec` mana and its units within `radius` of the centre deal x`damageMult`.
A garrisoned unit's part has `Healing` = true while it regains HP (`Config.Game.GarrisonHeal`: Keep 4 %, Outpost / Tower 2 % of max HP per second).
`Upgrade_<id>` (tier researched, 0..3, set for every id in `Config.Upgrades.Defs` at start) and `UpgradeProgress_<id>` (0..1
while that upgrade is being researched, else 0) per castle upgrade: see **Castle upgrades** below.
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
| `Stance` | `stance` = `Defend` / `Advance` / `Retreat` | The WHOLE army (every non-miner, whatever it is doing, also units garrisoned in towers/outposts and units trained later; miners keep mining except on Retreat): rally home / attack-move to the enemy Statue / garrison the keep (the rest wait at the rally point) |
| `Formation` | `unitIds`, optional `position`, optional `formation` (one of `Shared/Formations.Types`: `Line` (default) / `Column` / `Wedge` / `Box` / `Circle` / `Staggered`; anything else = Line), `perRow` (1-30; only Line and Staggered read it), `gap` (studs, 1-8) | Put the units on the slots `Formations.world(...)` returns (slot 1 = front: shields and blades first, archers and casters last), facing the enemy, holding ground. The client hold-F preview uses the same module, so the discs it shows are where the units go. |
| `Disperse` | `unitIds` (2+) | Spread the units out from their centre, keeping their arrangement; repeatable |
| `Train` | `unitType` | Queue a unit (max 5 queued). Fails silently if unaffordable, or if the def's `tier` (default 1) is above `KeepTier` (reason "needs the <tier name> (keep tier N)"). |
| `Build` | `structureType` + `position` + optional `yaw` (radians) + `unitIds` (miners); or `structureType = "Wall"` + `fromId` + `toId` + `unitIds`; or `structureId` + `unitIds` | Place a structure from `Config.Game.Structures` and send the miners to build it; wall two of your own Posts/Towers together (`link` defs: at most `maxLength` apart, costs `goldPerStud` x length); or send miners to an unfinished one. Defs with `from` (Tower) cannot be placed, only upgraded into. Without `yaw` the front (-Z) faces the enemy. Fails if unaffordable, overlapping or within `Game.BuildExclusion` of the enemy keep. With `queue = true` a miner already building appends the site to its job list and walks to it after the current one (Shift-placement does this; a dragged row queues every piece after the first). |
| `Upgrade` | `structureId` | A finished structure whose def has `upgradeTo` (Post -> Tower) becomes that type. It builds itself; the entity id changes (see the `Upgraded` event). Your own **Keep**: buys the next `Config.Game.KeepTiers` entry (`gold` + `mana`), which takes `buildTime` s while the keep keeps fighting and training; then `popCap`, max HP and built-in arrows rise and the keep grows corner towers. Same id. Refused while one is under way or at tier 3. |
| `Cast` | `power` (key of `Config.Powers.Defs`: `Strike` / `Rally` / `Mend`), `position: Vector3` (clamped to the map) | Overseer power: pays the def's `mana` and starts its `cooldown` (reasons "not ready", "not enough mana"). Strike: after `delay` s, `damage` to every enemy unit and structure (structures x`structureMult`, Wildkin included) within `radius`. Rally: own units within `radius` get x`damageMult` damage and x`speedMult` speed for `duration` s. Mend: own units within `radius` regain `heal` HP over `duration` s. |
| `CancelTrain` | `index` (1 = the unit in training) | Removes that entry from the training queue and refunds its full gold, mana and population. |
| `BuyUpgrade` | `upgradeId` (key of `Config.Upgrades.Defs`) | Research the next tier at the yard building that sells it: pays the tier's `gold` + `mana` now, lands after `time` s. Refused (reason) when the id is unknown, "fully upgraded", the building is busy (one research per building: "the Forge is busy"), the keep tier is too low ("needs the Bastion (keep tier 2)"), "not enough resources", or "your keep has fallen". |
| `CancelUpgrade` | `upgradeId` | Stops the research under way on that upgrade and refunds its whole price. |
| `CancelBuild` | `structureId` | Abandons your own unfinished structure: refunds `floor(price x (1 - Progress))` gold (walls: price = `ceil(length x goldPerStud)`) and removes it (a `Death` event follows). Refused for a Tower rising from a Post. |
| `Possess` | `unitId` | Take direct control of one unit (own or enemy, never a structure / Statue). One possession per team; the unit stops taking orders (`Possession` module). Reasons: "already possessed", ... |
| `Unpossess` | - | Give it back (it resumes normal order behaviour). Also automatic when the unit dies. |
| `PossessMove` | `dir: Vector3` (world, XZ, length <= 1), `aim: Vector3` (ground point under the mouse, not map-clamped), `attack: bool`, `block: bool` | Held-input state of the possessed unit; send on change plus a ~0.25 s heartbeat (input older than `Abilities.Stale` s counts as released). Shares the 30 cmd/s budget. |
| `PossessAbility` | `slot` = `Q` / `E` / `R` | Fire that slot of the unit's kit (`Config/Abilities`); reasons "not ready", "no such ability". |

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
| `Upgrade` | `team`, `id` (upgrade id), `tier` (the tier being researched / just finished), `building` (yard TypeId), `done` (false when research starts, true when the tier lands), `position` (the building). For smoke / sound / banners. |
| `Heart` | `owner` (new holder, 0 = nobody holds it now), `previous`, `position` (map centre), `radius`. Fired when the Heart changes hands or is lost. |
| `Power` | `team` (caster), `power` (id), `position`, `radius`, `phase` = "Telegraph" (Strike only, with `delay` s until the hit: draw the warning) or "Impact"; Rally / Mend impacts add `targets` (unit ids) and `duration` |
| `Ability` | `unit` (id), `team`, `typeId`, `name` (ability name), `kind` (Abilities slot kind: bash / warcry / spin / dash / brace / slam / volley / pierce / nova / meteor / mend / ward / drainAll / wither), `position`, `radius`, optional `aim`, `phase` ("Telegraph"/"Impact" for delayed ones), `delay`, `dir`. VFX only. |

Melee hits have no event: watch `AttackTick` on the attacker (it also ticks once per mage bolt and per healer cast).

**Passives**: every `Config.Units` def has `passive = { id, name, text, ...effect }` (shown in the unit tooltip and in
`Descriptions.Passives[id]`). Effects live in Sim: carry +10 % (Delver, Thrall), +20 % damage to wounded (Bladesworn),
+10 % range while holding (Longbow, Bonebow), -20 % damage while standing still (Bulwark), reflect melee (Dreadguard 15 %, Thornslinger 10 %),
-20 % ranged damage taken (Old Tusk), +10 % speed (Reaver, Gnasher), longer blind / curse (Lumen / Hexer), self-heal from drain (Leech),
heal pulse every 5 s to allies within 10 studs (Mender, fires `Heal` events).

**Shrine casters** (`role` Mage / Healer in `Config.Units`, `tier` 2). Neither has `ranged` (that means arrows:
towers and keep volleys take archers only). Mage: `bolt`, `splash`, plus `blind` (Lumen: the struck wait that long
before their next blow) or `curse` + `curseTime` (Hexer: the struck take x`curse` damage). Healer: `heal`, `chain` +
`chainRange` (Mender) or `drain` (Leech: heals only while draining `damage` from an enemy in range). Healers never
attack or garrison towers; they follow AttackMove orders a few studs behind the nearest own fighter.

## Possession

Server: `Server/Possession.luau` (called from Sim's `stepUnit`, `kill`, `damage`, command handlers). Kits and numbers: `Shared/Config/Abilities` (`Abilities.of(typeId)`: Q/E/R slots by `kind`, `attack` style, `block` = damage-taken multiplier for units with a shield, `BlockSpeed`).
Attributes on the unit root part: `Possessed` (true), `PossessedBy` (team id), `Blocking` (true while shielding), `Cd_Q` / `Cd_E` / `Cd_R` (`Workspace:GetServerTimeNow()` when the slot is ready). `ReplicatedStorage.MatchState.TeamN` attribute `PossessedId` (entity id, 0 = none): the client follows this, not its own guess.
Client: `Controllers/Possession.luau` (camera tween 0.8 s to a third-person follow cam and back, input, bar, star). Keys (`Config/Keys`, context `possess`): P toggle (picks the selected unit, else the unit under the pointer), W A S D (camera-relative), mouse = aim (ground raycast), LMB / Space attack, Q / E / R abilities, F hold = block, RMB drag turns the camera, Esc or a short right click releases. Disables the RTS camera / PlayerModule controls while active; `InputContext.set("possess", on)`.
Star: baked `StarterGui.Possession.Star` BillboardGui, cloned onto every possessed unit for ALL clients: gold if the unit is on the viewer's team, red otherwise. HUD bar: `StarterGui.Possession.Main` (baked by `tools/studio/bake_possession.luau`; uses `UI/Radial` for cooldowns).
Sim exports used: `closest, clampToMap, moveToward, restore, healCast, castBolt, burst, setState, mod`. Possessed units are skipped by `ownUnits` (no auto-orders) and by the AI.

## Castle upgrades

`Config.Upgrades` (strict data; add an upgrade = add a `Defs` entry + its id in `Order`): `Defs[id] = { id, name, building, kind, target?, icon, text,
tiers = { { gold, mana, time, keepTier, value } } }`. `Buildings[TypeId] = { name, text }`, `Upgrades.of(building)` lists a building's ids,
`Upgrades.tierText(def, tier)` is the "+10% damage" line, `Upgrades.WallSkins` the wall materials. `kind` (value = the multiplier):
`meleeDamage` (Sword and Spear units), `archerDamage` (Archer units, Tower and Keep arrows), `archerRange` (Archer units, Tower and Keep reach),
`unitHp` (max HP of army units, not miners: standing units gain the difference at once, new ones spawn with it), `damageTaken` (army units),
`hp` + `target` (max HP of Stakes / Post / Wall / Tower / Outpost: standing and new ones), `wallTier` (walls: HP and material, Timber -> Reinforced -> Stone;
standing walls are re-skinned, new ones are born with it). Ids: MeleeDamage (Forge), ArcherDamage, ArcherRange (Fletcher), UnitHp, Armor (Armory),
StakesHp, PostHp, WallHp, TowerHp, OutpostHp, WallTier (MasonYard). Tier III needs the Bastion (keep tier 2). One research per building at a time.
UI copy: `UI/Descriptions.Buildings[TypeId]`, `Descriptions.castleUpgrade(id, nextTier)` (title, text, gold, mana), `Descriptions.CancelUpgrade`.
The AI buys the cheapest affordable next tier from surplus gold (`OpponentAI`, `T.upgradeReserve`).
Archers on structures (client): `Render/StructureArchers` draws R6 archers (the team's Longbow / Bonebow) from the `Archers` attribute; arrows of a
structure's `Projectile` event start at their hands.

## Server API (for AI and other server modules)

`Sim` = `require(ServerScriptService.Server.Sim)`. Passed in to `OpponentAI.start(Sim, teamId, difficulty)`.

- `Sim.execute(teamId, cmd) -> ok, reason` — same commands as above. The only way to act.
- `Sim.entities[id]` — `{ id, kind, team, typeId, pos: Vector3 (Y=0), hp, maxHp, radius }`;
  units add `def` (Config entry), `state`, `order`, `garrisonedIn`, `carry`; resources add `resType`, `amount`, `rich`;
  structures add `garrison` (array; keep, towers, outposts). The Statue has no `sdef` / `garrison`. **Read only.**
- `Sim.teams[teamId]` — `{ gold, mana, pop, popCap, queue, stance, keepId, statueId, tier, upgrade = { t, total }?, upgrades = { [id] = tier }, research = { [building] = { id, tier, t, total } }, yard = { [building] = entity }, def = Config.Game.Teams[teamId] }` (`def.statue` = the Statue's position). Read only. Only teams 1 and 2.
- `Sim.camps` — Wildkin camps `{ def, pos, members = { unit }, respawnAt? }` (members may be dead: check `Sim.entities[m.id] == m`). Read only.
- `Sim.unitsOf(teamId)`, `Sim.resources()`, `Sim.enemyTeam(teamId)`, `Sim.nearestResource(pos, "Gold"|"Mana")`, `Sim.running`.

## Client structure

`src/client/Controllers/<Name>.luau` — ModuleScript returning `{ start = function() end }`.
`init.client.luau` starts each one in its own protected thread. Helpers go in your own folder.
`require(script.Parent.Parent.Selection)` from a controller — shared selection: `ids`, `set(ids)`,
`clear()`, `has(id)`, `Changed` (fires with ids).
`require(script.Parent.Parent.BuildMode)` — shared placement state: `current` (structure type or nil), `set(typeOrNil)`, `Changed`.
`require(script.Parent.Parent.PowerMode)` — shared power aiming: `current` (power id or nil), `pointer` (screen point), `set(idOrNil)`, `cast(groundOrNil)`, `Changed`. Controllers/Powers owns the bar and ring; Input casts / cancels.
`require(script.Parent.Parent.Selection)` also holds control groups: `groups[n]` (n = 1-5, unit ids), `saveGroup(n, ids)`, `GroupsChanged` (fires n). Input saves on Ctrl+digit and recalls on digit (double tap centres the camera), only while `InputContext.get() == "world"`.
`require(script.Parent.Parent.InputContext)` — which keys are live: `get()` returns `"world"|"panel"|"formation"|"possess"|"build"|"power"|"attack"` (priority possess > formation > power > build > attack > panel > world), `changed` (fires the new name). `build` / `power` follow BuildMode / PowerMode by themselves; Input sets `attack` and `formation`; the HUD calls `InputContext.set("panel", open)` while a Z / X / C panel is open (digits are then panel slots and an Esc / right click only closes it: Input skips clearing the selection and ordering), the possession code calls `InputContext.set("possess", on)` (Input then ignores keys and mouse). Which key belongs to which context is `Shared/Config/Keys`; Input reads it.
Hold F (Input/FormationPreview): LocalPlayer attributes `FormationName` (string, the type) and `FormationPerRow` (number) are set while F is held and cleared on release; wheel or Q / E cycle `Formations.Types`, Shift+wheel = units per rank, Ctrl+wheel = spacing; release commits `Orders.formation(team, pos, perRow, gap, kind)`; right click / Esc cancels.
`Input/Orders` per-unit API for the billboard over one selected unit (each returns false when it cannot act, and logs to OrderLog so the path line shows): `Orders.send(unitId)` (AttackMove alone to the enemy statue; not for miners), `Orders.recall(unitId)` (Move to the own rally point), `Orders.garrison(unitId)` (Garrison in the nearest own finished keep / outpost / tower with room; towers take ranged units only).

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
