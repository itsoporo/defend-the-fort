# V3 backlog (owner feedback after the V2 integration build)

Authoritative list. Each item has an owner workstream (UI, GAME, WORLD, VFX). Read V2_BACKLOG.md too.
Reference material: the owner's screenshots show a segmented health bar (dark frame, red segments, floating damage
numbers), a lower-right command grid, ground selection rings and a gold counter. Mechanics inspired by the genre,
all names and art stay original. (The two YouTube links the owner gave cannot be watched by the agents: pacing and
UI intent are captured as decisions below.)

## Rules that changed
- Never bind Escape (Roblox owns it for its menu). Q = cancel / close the top popup in the world and panel contexts.
  (Q is still formation columns while F is held and an ability key while possessing: those contexts win.)
- A click anywhere outside a popup (panel, info card, billboard menu) closes it. A click on the world also issues
  the normal order/selection, it just closes popups first.
- Tooltips follow the mouse (offset below-right of the cursor, clamped on screen). No fixed tip bar at the top.

## UI (client UI/Input/Selection; owner: UI)
1. Responsiveness audit: every key/click acts on the same frame (no waiting for a replicate round trip to show
   selection/hover/order feedback; optimistic client feedback, server stays authoritative). Fix anything that drops
   input (GUI sinking world clicks, rate limits, context gating). (done)
2. Unit billboard: Defend / Garrison / Attack (and Recall, Control) buttons go on TOP of the unit, not below.
   Add a "Control" button that possesses the unit (P still works): the owner could not find possession. (done)
3. Move order feedback: a line/arrow drops from above into the destination circle (tween, fades). Attack orders get
   a red variant. (done)
4. Ctrl + clicks draws a waypoint path: units walk it in order (queued Move orders, shown as a polyline with
   numbered nodes, Ctrl release or Enter commits, Q cancels). Server side: Move accepts `path` (list of Vector3). (done)
5. Combat-only select: an on-screen toggle (HUD, next to the control groups) "Fighters only" that makes drag-select,
   double-click select and Ctrl+A ignore miners/builders. State persists for the match. Also shown with a clear
   on/off look. (done)
6. Hover underplates (replace the highlight-only hover): units get a thin flat CYLINDER (disc) under their feet,
   obstacles/structures get a flat SQUARE plate under them (sized to their footprint). Hover = soft white, selected =
   team colour, enemy = red. Keep the Highlight. (done)
7. Crystal selection: clicking a crystal selects it and shows the amount left on the lower-right info panel
   (big number + bar). The crystal gets a billboard button "Send miner" that assigns the nearest idle miner (or the
   nearest miner) to it. Info panel also for yard buildings. (done)
8. Build site billboard: a button on top "Assign builder" sends one nearest free miner to build it right now. (done)
9. Radial cooldown icons are CIRCLES (round mask), not squares: the wipe is clipped to the circle. A slot whose item is
   queued/queue is full is greyed out (frame + icon desaturated) with the queue count badge. (done)
10. Stylised health bars: segmented bar in a dark bevelled frame, red segments that drain, small tick marks, team
    colour pip, thin white flash on hit, shows only when damaged/selected/hovered. Damage numbers keep working, get
    a pop + drift tween and crit colour. Applies to units, structures, keeps, statues. (done)
11. Castle yard UI: clicking a yard building opens an upgrade list (what units / passives / abilities it improves,
    cost, tier, research progress) and a research loading bar floats above the building (billboard). (done)
12. UI feel: popups ease in/out, buttons have hover/press tweens; follow whatever the owner's Modules/Utils do
    (Selection, Formations) before inventing new patterns. (done)
13. Minimap about 1.8x bigger (245 -> 440 design px wide; compact 34% of the width, 300..440) and FOG OF WAR in the world and the minimap
    (`Controllers/Fog`, `Game.Fog` / `Game.Vision`, CONTRACTS "Fog of war"). Client only: the server / AI still see everything. (done; bake `tools/studio/bake_fog.luau` pending while the place is in Play)
    Still open: server-side vision (AI and commands honouring fog), fogging VFX / audio / Death events and the Yard / Barracks billboards, Heart stones only seen in vision, soft fog edges.

## GAME (Sim, Config, AI; owner: GAME)
1. Pacing: slower overall. Training times about 2x, mining slower (mineTime up, carry same), passive gold lower,
   build times longer, keep upgrades longer, unit speeds already -13% (Units.SPEED_SCALE). The match should take
   several minutes before the first real clash. Tune in config only; no logic rewrites. (done)
2. Miner combat: miners have an Attack clip (Miner/Attack = rbxassetid://114341665831155 in Rig PUBLISHED). A miner
   fights back ONLY when (a) its resource ran dry and no other node is near, or (b) it is being hit by a melee unit,
   or an enemy swordsman is within ~3 studs. Otherwise it keeps mining. Small damage (Delver 6, Thrall 6). Resume
   mining after the fight. (done)
3. Barracks: new buildable structure (built by miners, Z/X/C Building panel). Trains the infantry roster
   (Bladesworn/Reaver, Bulwark/Dreadguard) as a second production queue closer to the front, with its own rally. Cost
   300 gold, hp 900, tier 1. AI builds one when it has surplus gold. (done) Queue billboard over the building + HUD second queue row: UI/BarracksBoard. (done)
4. Walls: a placed wall of length N is built from segments stretched evenly to fill the span exactly (no gaps, no
   overlaps): segment length = N / ceil(N / segmentSize). Client placement ghost shows the same split. (done)
5. Flying units: Angel (Oathbound) and Demon (Gravemark) hover above the ground, ignore walls/stakes for movement, can
   be hit only by ranged units and towers/keep arrows (melee cannot reach). Tier 2 (Bastion), 2 pop, mana cost.
   Angel supports (smite + heals a little), Demon attacks (fire bolt). (done)
6. Giant: a huge unit (scale 2.2, hp 1400) that can only be trained after the "Giant's Rite" upgrade (Armory, needs
   Citadel) and costs gold + mana + 5 pop; slow, splash melee, big structure damage. Both factions. (done)
7. Control (possession) stays; also expose on the billboard button. Ability readouts must show on the possession bar. (GAME side done: the bar reads Config/Abilities so the new units' kits show; the billboard Control button is UI 2)
8. Align with the owner's conventions: read ReplicatedStorage.Modules (Utils.Damage, Unit states Guard/Follow/GoTo,
   Selection, Hitbox, Formations, AnimTagger). Where our code duplicates one of these, follow their approach (naming,
   attribute tags, state names) unless it would break the server-authoritative sim. (done)
9. Pickaxe: the pickaxe prop's Motor6D is named "Pickaxe" (place-only edit on the miner rig/prefab, done by WORLD).

## WORLD (place art, Blender, Studio bake; owner: WORLD)
1. Castle: the yard buildings (Forge, Fletcher, Armory, Mason's Yard) stand INSIDE the castle courtyard, not beside
   the keep. Enlarge the keep's courtyard in the Blender keep (or scale the keep prefab) so four 5x5 buildings fit
   without blocking spawn/gate/rally; update Game.Yard offsets and the keep tiers scaling. (done)
2. Battleground look: dull the whole map. Desaturated, muted earth tones (dust, ash, scorched grass), darker rocks, heavier
   fog/atmosphere, less saturated Lighting/ColorCorrection, no bright picnic greens. Trees/props recoloured to match. (done)
3. Shrubs: no Blender grass tufts on Roblox terrain. Replace with rectangle Parts (blocks of various sizes, slightly
   rotated) using Material.Grass (muted colour) as bushes/hedges; terrain stays plain muted ground. (done)
4. The owner's loose test rigs are already moved to ServerStorage.UserOriginals; keep Workspace clean (only Map,
   Alive, Debris, HitboxParts, Terrain, ...). (done)
5. Pickaxe Motor6D rename (see GAME 9) and make sure the rig animations still bind. (done)

## VFX (client Vfx; owner: VFX)
1. Arrows stick: an arrow that hits a unit/structure stays embedded (parented to the target part, welded in its hit
   orientation) for 4-6 s, then fades. Pooled, capped (e.g. 8 per target, 200 total). (done)
2. Impact effects: blood splatter (units, team-tinted for undead as dark ichor), smoke puffs and dust on heavy hits and
   deaths, stone chips on structures. Reuse Assets.Vfx and the VFX pack flipbooks; caps and pooling as before. (done)
3. Keep damage numbers and HP bars working at all distances (see UI 10 for the bar style; VFX owns the
   particle/world side only).
4. Structures shake on every hit (~0.2 s damped wobble scaled by damage share), not only when destroyed. (done)

## Yard billboards (UI; replaces the bottom-right YardPanel)
- The Forge / Fletcher / Armory / Mason's Yard have no side panel any more: `UI/YardPanel.luau`, `Hud.MainFrame.YardPanel` and its
  bake are gone. Selecting your own yard building shows nothing bottom-right; its billboard does everything (UI/EntityMenus).
- `YardBillboard` (tools/studio/bake_hud.luau `yardBillboard`): no plate fill. A floating emblem with its own silhouette and accent
  (Forge: anvil + flame, round, orange. Fletcher: bow + arrow, diamond, green. Armory: helm on a shield, blue-steel. Mason's Yard:
  trowel on bricks, sand), name under it with a drop shadow, tier pips, a triangle pointing down at the building (team colour), and
  the research bar (+N queued). Centred on the building. Enemy buildings show just that (clicking the emblem selects them).
- Own + selected: the upgrade list opens above the emblem: level badge (radial wipe while active), next effect, price, padlock; the
  active upgrade has a progress bar, queued ones are greyed with a QUEUED tag; clicking buys / queues / cancels (UI/Research).
- Distance: `Stage.Zoom` = clamp(62 / camera distance, 0.55, 1.1) (min 0.85 while open); the whole thing is nudged inside the
  screen (8 px sides, 84 px under the top bar, 110 px above the bottom) with `BillboardGui.StudsOffset`. Hover sets `HudHover`.
- To bake: re-run `tools/studio/bake_hud.luau` in Edit mode (it rebuilds StarterGui.Hud; the old YardPanel is dropped), then save.
- Not verified in a playtest: billboards do not render in screenshots; zoom pivot (UIScale on a zero-size Stage) and the
  StudsOffset screen clamp need an eyeball pass once baked.
