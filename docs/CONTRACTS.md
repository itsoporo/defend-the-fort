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

**Castle yard** (`Config.Upgrades`, `Config.Game.Yard`): four mini buildings INSIDE each keep's courtyard, `TypeId` = `Forge` / `Fletcher` /
`Armory` / `MasonYard` (prefabs `Assets.Models.Structures.<TypeId><team>`, tools/studio/bake_castle_yard.luau; position
`Game.Teams[n].yard[TypeId]` = `Game.Yard.offsets` in the keep frame: x = +-9.6, z = -4.5 / +1.5, facing the enemy). The keep prefab is a 30 x 26 footprint (tools/studio/bake_keep_courtyard.luau; `Game.Keep.radius` 14, its root box has CanQuery off so clicks reach the yard buildings; gate point `keep + fwd*11`, rally `fwd*44`, Statue `fwd*21`). Structures like the rest (selectable,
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
("Defend"/"Center"/"Advance"/"Retreat"), `KeepId`, `QueueCount`, `QueueType` (TypeId or ""), `QueueProgress` 0..1,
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
be nil for a moment after join — wait for it). There is no ghost: each player has an invisible, anchored Roblox
character parked behind their keep (a host for GUIs and controls; `Server/Overseer.luau`). The camera is scripted on the client (`Client/Input/Camera`):
an orbit camera around a ground focus point (zoom 20-140, fixed pitch). Desktop: W A S D pan, Left / Right arrows or right-drag rotate, wheel
zoom. Touch: one-finger drag pans, pinch zooms, two-finger twist rotates. `Camera.focusOn(p)` / the `FocusRequest` attribute on the camera
(minimap click, double-tapped control group) move it; `Camera.hold(true/false)` hands the lens to Possession and back; the `Focus` attribute is
what the minimap reads. Map clamp only: no fog-of-war on the camera (fog is a separate option).

## Commands (client -> server)

`require(ReplicatedStorage.Shared.Net).Command:FireServer(cmd)`. Server validates everything.

| `cmd.type` | Fields | Effect |
|---|---|---|
| `Move` | `unitIds`, `position: Vector3`, optional `path: { Vector3 }` (1-16 points, the waypoint path from Ctrl + right click) | Walk there, ignore enemies. With `path` the units walk the points in order (`position` = the last one; each point gets the unit's formation offset); a bad point refuses the whole command. |
| `AttackMove` | `unitIds`, `position` | Walk there, fight anything on the way |
| `Attack` | `unitIds`, `targetId` | Chase and attack an enemy unit or structure |
| `Gather` | `unitIds`, `resourceId` or `resType` ("Gold"/"Mana": each miner takes the nearest node of that kind) | Miners only: mine, carry home, repeat |
| `Garrison` | `unitIds`, `structureId` | Enter own keep: heal inside, archers add arrows |
| `Ungarrison` | `structureId` | Everyone out |
| `Stop` / `Hold` | `unitIds` | Clear orders / hold ground (attack in range, never chase) |
| `FallBack` | `who` = `Army` / `Miners` | One-shot: every non-miner (or every miner) not already sheltered garrisons the keep; the other group and later-trained units are unaffected |
| `Stance` | `stance` = `Defend` / `Center` / `Advance` / `Retreat` | The WHOLE army (every non-miner, whatever it is doing, also units garrisoned in towers/outposts and units trained later; miners keep mining except on Retreat): rally home (a plain Move: every unit drops its fight at once, like Retreat) / attack-move to the Heart (spread over a 6x6 grid) / attack-move to the enemy Statue / garrison the keep (the rest wait at the rally point) |
| `Formation` | `unitIds`, optional `position`, optional `formation` (one of `Shared/Formations.Types`: `Line` (default) / `Column` / `Wedge` / `Box` / `Circle` / `Staggered`; anything else = Line), `perRow` (1-30; only Line and Staggered read it), `gap` (studs, 1-8) | Put the units on the slots `Formations.world(...)` returns (slot 1 = front: shields and blades first, archers and casters last), facing the enemy, holding ground. The client hold-F preview uses the same module, so the discs it shows are where the units go. |
| `Disperse` | `unitIds` (2+) | Spread the units out from their centre, keeping their arrangement; repeatable |
| `Train` | `unitType` | Queue a unit (max 5 queued). Fails silently if unaffordable, or if the def's `tier` (default 1) is above `KeepTier` (reason "needs the <tier name> (keep tier N)"). |
| `Build` | `structureType` + `position` + optional `yaw` (radians) + `unitIds` (miners); or `structureType = "Wall"` + `fromId` + `toId` + `unitIds`; or `structureId` + `unitIds` | Place a structure from `Config.Game.Structures` and send the miners to build it; wall two of your own Posts/Towers together (`link` defs: at most `maxLength` apart, costs `goldPerStud` x length); or send miners to an unfinished one. Defs with `from` (Tower) cannot be placed, only upgraded into. Without `yaw` the front (-Z) faces the enemy. Fails if unaffordable, overlapping or within `Game.BuildExclusion` of the enemy keep. With `queue = true` a miner already building appends the site to its job list and walks to it after the current one (Shift-placement does this; a dragged row queues every piece after the first). |
| `Upgrade` | `structureId` | A finished structure whose def has `upgradeTo` (Post -> Tower) becomes that type. It builds itself; the entity id changes (see the `Upgraded` event). Your own **Keep**: buys the next `Config.Game.KeepTiers` entry (`gold` + `mana`), which takes `buildTime` s while the keep keeps fighting and training; then `popCap`, max HP and built-in arrows rise and the keep grows corner towers. Same id. Refused while one is under way or at tier 3. |
| `Cast` | `power` (key of `Config.Powers.Defs`: `Strike` / `Rally` / `Mend`), `position: Vector3` (clamped to the map) | Overseer power: pays the def's `mana` and starts its `cooldown` (reasons "not ready", "not enough mana"). Strike: a storm at the point; after `delay` s it lasts `duration` s, every `interval` s one bolt of `damage` hits the nearest enemy unit within `radius` (its reach) of the storm, preferring one it did not just hit (structures x`structureMult` only when no unit is in reach; Wildkin included, garrisoned ignored), and it drifts at `followSpeed` studs/s toward the centroid of enemy units within `followRange`. Rally: own units within `radius` get x`damageMult` damage and x`speedMult` speed for `duration` s. Mend: own units within `radius` regain `heal` HP over `duration` s. |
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
| `MatchEnd` | `winner`, `stats` = `{ times = {seconds}, teams = { [1|2] = { gold, pop, army, structures : {number} } } }` sampled every 5 s (server/Stats.luau) |
| `Built` | `id`, `typeId`, `team`, `position` |
| `Deposit` | `id` (miner), `team`, `amount`, `resType` ("Gold"/"Mana"), `position` |
| `Upgraded` | `from` (old id), `to` (new id), `typeId`, `team`, `position` |
| `KeepUpgrade` | `team`, `tier` (the tier being bought), `done` (false when it starts, true when it completes), `position` |
| `Bounty` | `team` (paid), `amount` (gold), `position` (where the Wildkin fell) |
| `Upgrade` | `team`, `id` (upgrade id), `tier` (the tier being researched / just finished), `building` (yard TypeId), `done` (false when research starts, true when the tier lands), `position` (the building). For smoke / sound / banners. |
| `Alert` | Sent only to the players of `team` (FireClient): `team` (the side being hit), `kind` = "Miners" / "Army" / "Structure" / "Statue", `position` (the entity hit). Fired when an enemy (Wildkin included) damages one of the team's units or structures, at most once per 8 s per team and kind (10 s for the Statue). The HUD toasts it and pings the minimap. |
| `Heart` | `owner` (new holder, 0 = nobody holds it now), `previous`, `position` (map centre), `radius`. Fired when the Heart changes hands or is lost. |
| `Power` | `team` (caster), `power` (id), `position`, `radius`, `phase`. Strike: "Telegraph" once (`delay`, `duration`, `id` per cast; `radius` = reach), "Storm" every 0.25 s (`position` = the storm's ground point, `id`), "Bolt" per strike (`position` = the victim, `id`), "End" (`id`). Rally / Mend: "Impact", adding `targets` (unit ids) and `duration` |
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
Client: `Controllers/Possession.luau` (camera tween 0.8 s to a third-person follow cam and back, input, bar, star). Keys (`Config/Keys`, context `possess`): P enters (picks the selected unit, else the unit under the pointer), Q releases, W A S D (camera-relative), mouse = aim (ground raycast), LMB / Space attack, E / R / T abilities (slots Q / E / R in `Abilities`), F hold = block, RMB drag turns the camera, a short right click, Q or the X button releases (Escape is never bound). While possessing, the RTS keys stay dead (Input ignores them, the HUD skips the F1-F4 stances); Z / X / C panels, Backspace and / still answer. Disables the RTS camera / PlayerModule controls while active; `InputContext.set("possess", on)`.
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
`require(script.Parent.Parent.InputContext)` — which keys are live: `get()` returns `"world"|"panel"|"waypoint"|"formation"|"possess"|"build"|"power"|"attack"` (priority possess > formation > waypoint > power > build > attack > panel > world), `changed` (fires the new name). `build` / `power` follow BuildMode / PowerMode by themselves; Input sets `attack` and `formation`; the HUD calls `InputContext.set("panel", open)` while a Z / X / C panel is open (digits are then panel slots and Q / a click outside / a short right click only closes it: Input skips clearing the selection and ordering), `Input/Waypoints` sets `waypoint` while a Ctrl path is being drawn, the possession code calls `InputContext.set("possess", on)` (Input then ignores keys and mouse). Which key belongs to which context is `Shared/Config/Keys`; Input reads it.
Hold F (Input/FormationPreview): LocalPlayer attributes `FormationName` (string, the type) and `FormationPerRow` (number) are set while F is held and cleared on release; wheel or Q / E cycle `Formations.Types`, Shift+wheel = units per rank, Ctrl+wheel = spacing; release commits `Orders.formation(team, pos, perRow, gap, kind)`; right click / Q cancels.
`Input/Orders` per-unit API for the billboard over one selected unit (each returns false when it cannot act, and logs to OrderLog so the path line shows): `Orders.send(unitId)` (AttackMove alone to the enemy statue; not for miners), `Orders.recall(unitId)` (Move to the own rally point), `Orders.garrison(unitId)` (Garrison in the nearest own finished keep / outpost / tower with room; towers take ranged units only).

## V3 additions (GAME workstream)

**Pacing.** Everything is slower, config only: unit `trainTime` x2, miners `mineTime` 5 / 4.5 s (carry still 50), `Game.Start.passiveGold` 0.5 /s,
structure `buildTime` x2 (Barracks 45 s), keep tiers 75 s / 110 s, yard research x1.5 (`Upgrades` `TIME_SCALE`).

**Miner combat** (`Game.MinerFight`, Sim `minerFight`, miner defs now `damage` 6, `range` 2.2, `cooldown` 1.2). A miner with a Gather / Build order or no
order fights ONLY when (a) it has no order (its node ran dry and no other exists) and an enemy unit is within `aggro` 8 studs, (b) a melee unit hit it in the last
`memory` 3 s, or (c) an enemy Sword-role unit is within `sense` 3 studs. A foe farther than `chase` 7 studs is dropped. The order is kept, so mining resumes by
itself. While it fights its `State` is `Attack` and `AttackTick` ticks: the client plays the published clip `Miner/Attack` (Render/Rig `PUBLISHED`,
rbxassetid://114341665831155). Move / Garrison orders (retreats) never fight.

**Barracks** (`Game.Structures.Barracks`, 300 gold, 900 HP, 45 s, `unique` = one per team, in `Game.BuildOrder` as the 5th slot). When finished it opens the team's
second production queue: units whose def has `bay = "Barracks"` (Bladesworn/Reaver, Bulwark/Dreadguard) are trained there instead of at the keep, spawn
`spawnAhead` 6 studs in front of it and walk to its own rally point (`rallyAhead` 12). Structure part attributes: `Rally` (Vector3, where its units gather).
`MatchState.TeamN` attributes: `BarracksId` (0 = none), `BarracksQueueCount`, `BarracksQueueType`, `BarracksQueueProgress` 0..1, `BarracksQueue` (comma list),
mirroring `QueueCount` / `QueueType` / `QueueProgress` / `Queue` of the keep queue. Commands: `Train` takes an optional `at` = "Keep" / "Barracks" (default:
infantry go to the Barracks once one is finished and its queue has room, else the keep); `CancelTrain` takes `barracks = true` for the Barracks queue;
new `SetRally` { position } moves the Barracks' rally point. Reasons: "you have no Barracks", "the Barracks trains infantry only", `you already have a Barracks`.
Destroying the Barracks refunds its whole queue. The Barracks prefab `Assets.Models.Structures.Barracks` (tools/studio/bake_barracks.luau) has parts named
`Banner`, which Sim tints with `Game.TeamColors[team]` when a site is placed.

**Walls.** A wall of length N is `n = ceil(N / Wall.size.X)` pieces (`Wall.size.X` = 6), each `N / n` studs: the prefab's `Segment` is stretched along X to fill the
span exactly, no gaps and no overlaps. The client ghost (Input/Build) shows the same split (`Spot.segment`).

**Flyers** (`flying = true`, `hover` studs; Angel / Demon, role `Flyer`, keep tier 2, 2 pop, gold + mana). The unit's root part floats `hover` studs above
the ground (Y of its centre = size/2 + hover; `Entity.pos` stays on the ground), the client draws the R6 body with wings and a bob. They ignore walls and stakes when
moving, never get separated from ground units, and take damage only from ranged attackers (`ranged`, `bolt` mages, `heal` drain casters, keep / tower arrows, Powers):
a melee unit never targets them (`Attack` orders from melee units on a flyer are ignored) and its blows do nothing. `Projectile` events to or from a flyer carry
`fromPos` / `toPos` with the hover height already added to Y. Angel: smite bolt (`bolt` "Bolt", `splash`) plus passive Benediction (heals allies within 9 studs, 3 HP every 4 s).
Demon: fire bolt (`bolt` "Hex" orb for now: VFX may add a "Fire" kind) and passive Dark Wings (+10% speed). Counters: `Archer` x1.5 vs `Flyer`; `Flyer` x1.5 vs Miner / Healer, x1.25 vs Mage.

**Giants** (`Colossus` Oathbound / `Gravelord` Gravemark, role `Giant`, scale 2.2, HP 1400, 5 pop, gold + mana, keep tier 3). `requires = "GiantsRite"`: `Train` refuses
("needs Giant's Rite") until that Armory upgrade (`Config.Upgrades` kind `unlock`, 800 gold + 300 mana, needs the Citadel) is researched: `MatchState.TeamN.Upgrade_GiantsRite` = 1.
`cleave` 4: each blow also hits everything within 4 studs of the target for 60 %; `structureMult` 3. Possession kit: role `Giant` (Quake / Stampede).

**Possession kits for the new units** (`Config/Abilities`): Angel Q Holy Nova (nova), E Benediction (ward), R Heavenfall (meteor); Demon (role `Flyer`) Q Hellburst (nova),
E Swoop (dash toward the cursor), R Hellfire (meteor); both left-click a bolt. Giants: the `Giant` role kit.

**Owner's conventions (V3 GAME 8).** The owner's `ReplicatedStorage.Modules.Utils` (Unit.States Guard / Follow / GoTo, Hitbox.box, Damage.default) are Humanoid- and
Model-based and run on the client / per-model; they cannot run inside the server-authoritative sim, so the sim follows their *names*: command `Guard` = `Hold`,
`GoTo` = `Move` (aliases), and a new command `Follow` { `unitIds`, `targetId` } (the fighters trail one of their own units within 3 studs and fight what comes near; order type `Follow`,
cleared when the leader dies; healers follow it too). The damage numbers (`DamageText`) and health bar already reuse the owner's templates (`Assets.Templates`). Hitbox.box ~ the sim's
`edgeDist` / `cleave` radius checks; no per-unit hitbox Parts are made.

**For the HUD (UI agent).** Rosters are data: `Units.Roster[faction]` now has 8 entries (…, `Angel`/`Demon`, `Colossus`/`Gravelord`, hotkeys 7 and 8); the panel slots are baked, so
`tools/studio/bake_hud.luau` must be re-run for the extra Unit slots and the Barracks slot (`Game.BuildOrder`). A unit def with `requires` is locked until
`MatchState.TeamN` attribute `Upgrade_<requires>` >= 1 (and `tier` <= `KeepTier`). New icon keys in `assets/ui/manifest.json`: `icon_unit_Angel|Demon|Colossus|Gravelord`, `icon_structure_Barracks`
(run `tools/studio/manifest_to_luau.py` before baking). The Barracks queue row reads the `Barracks*` attributes above; its rally can be set with `SetRally`.

## Fog of war (client only)

`Config.Game.Fog` (`enabled`, `cell` 4 studs, `rate` 8 Hz, `alphaUnexplored` 0.55, `alphaExplored` 0.3, `color`, `height`) and `Config.Game.Vision` (sight radius in studs:
`unit` 28, `ranged` 32 (archers, bolt mages), `flyer` 38, `structure` 30, `site` 10 for unfinished, `byType[TypeId]`: Keep 50, Statue 40, Tower 38, ...).
`Game.Fog.enabled = false` turns it all off. Spectators (Team 0) and the post-match view (`MatchState.Winner` set) always see everything.
**The server and the AI do NOT use it: they see the whole map; only what the local client draws and lets you pick is fogged.**
`Controllers/Fog.luau` keeps a grid over `Game.Map`; own units (and any unit the team possesses) and own structures reveal discs of it. A square is visible (clear),
explored (light gray, seen before) or unexplored (dense gray). It is drawn as merged rectangles twice: flat translucent Parts in `Workspace.FogOfWar`
(CanQuery / CanCollide / CanTouch off, so clicks and raycasts pass through) and pooled clones of the baked `Hud.Templates.MinimapFog` inside the baked
`Hud.MainFrame.Minimap.Map.Fog` (tools/studio/bake_fog.luau or bake_hud.luau).
Contract for other client code: the controller sets the CLIENT-SIDE attribute `Fog` on enemy and Wildkin unit and structure parts (never on own, never replicated):
nil = seen right now, 1 = in an explored square out of sight, 2 = in a square never explored. Units with a `Fog` are not drawn (UnitRenderer: rig, bar, plate, aura),
not pickable (Input `visible()` / `pick`), no minimap dot (Hud), no damage numbers. Structures are hidden (parts' `LocalTransparencyModifier`, archers, not pickable,
no minimap marker) only at 2; at 1 they stay as last seen but show no bar and no damage numbers. Known leaks (not fogged yet): VFX / sounds / Death events,
the Yard / Barracks world billboards and the info panel's live numbers of a last-seen structure.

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


## Unit leash and structure defence (server, `Config.Game.Leash`)

- A non-miner unit with no order of its own (idle, finished a Move, reached its Defend slot or AttackMove point) that aggros an enemy remembers where the fight began (`u.post`) and chases up to `chaseMax` studs from it (archers and mages `rangedMult` of that), then drops the chase for `truce` seconds against that enemy and walks back, fighting only what is within reach on the way, and stands down at the post. Attack, AttackMove, Advance, Follow keep pursuing without a leash. Hold never chases. Any order, Stop or Hold clears the post.
- When an enemy unit damages a structure (`damage` records `lastAttacker` / `lastHitAt`), idle own units within `defendRadius` of it go after that attacker even beyond their aggro, with a leash of `defendRadius` from their post. The attacker is let go once it recedes from the structure for `fleeTime` without hitting, or when receding beyond `fleeGiveUp`; it is chased again if it hits again. Miners are never drafted. Checked only on each unit's 0.3 s scan tick (per-structure state refreshes at most every 0.3 s).


## UI workstream additions (client only)

- **Keys**: Escape is never bound. `Cancel` = Q (contexts world, panel, waypoint, build, power, attack). In `world` Q closes the newest open popup (`UI/Popups`: the Z / X / C panel, the controls card) and, with none open, clears the selection. Clicking anywhere outside an open popup closes it too (Hud calls `Popups.clickAt` on every left press / touch). Stances `Retreat` / `Defend` / `Center` / `Advance` = F1 / F2 / F3 / F4 (contexts world, panel; the HUD ignores them while possessing), `Help` = Slash (`/`, toggles the controls card), `StanceWheel` = V held (contexts world, panel; the middle mouse button does the same): the six army commands (the four stances, Fall back, Miners home) around the pointer, released on one to send it (`UI/StanceWheel`). Fall back, Miners home, Fighters only, Disperse and the keep / post Upgrade have no key: their buttons only (baked without a `Bind`; `Hud` destroys a stale tab whose binding is gone). `Keys.text(bind)` is how a binding reads on a tab (`nil` when it no longer exists).
- **Waypoint path**: hold Ctrl and right click the ground to add numbered nodes (max 16, polyline from the group); releasing Ctrl sends ONE `Move` with `path`; Q cancels. `InputContext "waypoint"` is live while drawing. Client: `Input/Waypoints`; template `Assets.Templates.WaypointNode`.
- **Fighters only**: `Selection.fightersOnly` / `Selection.setFightersOnly(on)` / `Selection.FightersChanged`; box select and double-click select skip miners while it is on (Ctrl+A always picks fighters only). ON by default; the HUD toggle `Groups.FightersToggle` (no key) turns it off. Lasts for the match.
- **Order feedback**: every sent order plays `Input/MoveFx` (arrow drops into a ring; red for attack): template `Assets.Templates.OrderMarker`.
- **Hover / selection plates**: `Render/Underplates`: the unit disc becomes bigger and brighter (soft white own, red enemy) when hovered and team colour when selected; structures and obstacles get a pooled square `BoxHandleAdornment` plate sized to the footprint.
- **HP bars**: `Overlays.bar / setBar(bar, frac, maxHp, teamColor, fillColor?)` use `Assets.Templates.HpBar` (segments of ~100 HP, trailing chip, white flash on loss, team-colour pip). Blue segments while a structure is built. The owner's `HealthBar` / `HealthTick` templates are no longer used by the bars but are kept.
- **Billboards** (baked in `Hud.Templates`, driven by `UI/BillboardKit`; while the pointer is over one the player attribute `HudHover` is true): `UnitBillboard` (buttons ATTACK / DEFEND / GARRISON / CONTROL on top: `Orders.send / recall / garrison / control`), `CrystalBillboard` ("Send miner": `Orders.sendMiner` = Gather with the nearest idle, else any, miner), `SiteBillboard` ("Assign builder": `Orders.assignBuilder` = Build with the nearest free miner), Castle yard buildings (both teams) float a `YardBillboard` (Hud.Templates, `UI/EntityMenus`, identity only, never clickable, hidden while the part has `Fog`): its own emblem, name, tier pips (`Level`), a thin research bar on your own while researching and a team-coloured triangle at the building. Selecting one also shows `Hud.MainFrame.YardPanel` (UI/YardPanel) in the lower-right slot above the minimap: the building's name over one row of 2-4 upgrade buttons `Up1..Up4` (picture or monogram, short name, tier pips, next tier's price, radial wipe + seconds + bar while researching, `QueueTag` when waiting, padlock when the keep is too low; a click buys / queues / cancels through `UI/Research`; the description is the hover tooltip `Research.tip`). An enemy yard building shows the same row read-only. Damage numbers: the pop flash behind a number is a plain Frame (never an image), the gui does not clip.
- **`BarracksBillboard`** (Hud.Templates, `UI/BarracksBoard`, baked by `bake_hud.luau`; one clone per finished Barracks part of either team, found by `TypeId = "Barracks"` and `Built ~= false`): header (icon `icon_structure_Barracks`, BARRACKS, count badge), up to `Game.MaxQueue` slots `Slot1..5` (icon `icon_unit_<TypeId>`, `Grey` while waiting, `Cooldown` radial + `Seconds` on slot 1, `Cancel` x; a click on the slot or the x sends `CancelTrain { index, barracks = true }`), `Foot` with `RallyButton` ("SET RALLY") and a rally hint (from the part's `Rally` Vector3 attribute). Own Barracks: compact (slots only) while `BarracksQueueCount > 0`, full card when selected, hovered (`Highlights.hovering()`, 0.4 s grace) or the pointer is on the card. Enemy Barracks: header + `BarracksQueueCount` only, and only while selected / hovered. "Set rally" sets `Orders.rallyArmed`; the next left click / tap on the ground (Input) sends `SetRally { position }` (`Orders.placeRally`), right click, Q (`Popups.closeTop`) or another selection cancels. The HUD has a second strip `Hud.MainFrame.BarracksQueueBar` (same slots as `QueueBar`, click = cancel from the Barracks queue) stacked above `QueueBar` while the Barracks queue is not empty.
- **Panels** (lower right, over the minimap): `ResourcePanel` (a selected crystal: `Amount` and a bar against what it started with), `InfoPanel` (other structures), `SelectionPanel` (units).
- **Training queue** is optimistic on the client: Train / CancelTrain show in the queue bar at once and are dropped once the server's `Queue` attribute differs (or after 1 s). Queued / full-queue slots show a `Grey` disc; radial wipes and icons are circles.
- Tooltips follow the mouse (pinned to the pressed control on touch).
