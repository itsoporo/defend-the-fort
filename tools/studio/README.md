# Studio authoring tools

Scripts here are run by hand in Roblox Studio. They are not synced by Rojo and never ship.

## bake_hud.luau

Builds the in-match HUD as real instances at `StarterGui.Hud`. StarterGui is not managed by Rojo,
so the result is saved with the place.

To run it:

1. If `assets/ui/manifest.json` changed, run `python tools/studio/manifest_to_luau.py` from the repo
   root: it rewrites the image table inside `bake_hud.luau`.
2. Open the place in Studio, in Edit mode (not playing), with Rojo synced: the bake reads
   `ReplicatedStorage.Shared.Config` for the slots' names and prices and the minimap's lane.
3. Open the command bar (View > Command Bar).
4. Paste the whole contents of `bake_hud.luau` and press Enter.

It deletes any existing `StarterGui.Hud`, rebuilds it, and prints the instance count. Nothing else
in the place is touched. One Ctrl+Z undoes it. Save or publish the place afterwards.

The HUD is laid out in 1080p design pixels and one UIScale (`MainFrame.Scale`) sizes all of it; the
bake sets that scale for the Studio viewport, so Edit mode shows the desktop layout as play does.

Optional art lights up on the next bake once its key is in the manifest: `icon_unit_<TypeId>`,
`icon_structure_<TypeId>` (also `Keep` and the keep tier names), `icon_action_<Defend|Advance|Retreat|
SelectAll|Stop|Hold|Formation|Garrison|Ungarrison>` replace the text in slots and sit above the caption
on buttons; the textures `bg_<frame name in lower case>` (`bg_trainbar`, `bg_tooltip`, ...), `bg_panel`,
`bg_card` and `bg_slot` are cropped into a frame inside its rim (the 9-slice art stays as the rim).
Re-bake when the roster or build order grows: the slots are baked, not cloned.

Hand edits made to `StarterGui.Hud` in Studio are lost on the next bake, so put lasting changes in
the script. `src/client/Controllers/Hud.luau` finds everything by name: if you rename an instance
in one file, rename it in the other.

## bake_powers.luau

Builds the overseer power bar, its tooltip and the aiming hint at `StarterGui.Powers`, the same way
(Edit mode, paste into the command bar, save the place afterwards). It reads
`ReplicatedStorage.Shared.Config.Powers`, so Rojo must be synced first. Art ids are copied from
`assets/ui/manifest.json` into its `IMG` table: add `bg_powers`, `bg_tooltip` and
`icon_power_<id>` there when they exist, then re-bake. `src/client/Controllers/Powers.luau` finds
everything by name.

## build_terrain.luau and dress_map.luau

Both read `ReplicatedStorage.Shared.Config.Game` (Rojo-synced), so after changing the map constants
(`Game.Map`, `Game.Teams`, `Game.Resources`) re-run them in this order, in Edit mode:

1. `build_terrain.luau` clears and rewrites `Workspace.Terrain`: flat lane at Y = 0, one dirt road
   keep to keep, mountains on the flanks.
2. `dress_map.luau` rebuilds `Workspace.Map.Heart` (rune dais and standing stones) and
   `Workspace.Map.Props.Lane` (fences, carts, crates, banners, waymarkers, rocks) from the
   MeshParts in `ReplicatedStorage.Assets.Models.Props`. Props never collide or take clicks.
3. `bake_shrubs.luau` rebuilds `Workspace.Map.Props.Shrubs`: bushes and hedges as plain rectangle Parts
   (Material.Grass, muted colour, slightly rotated), no grass meshes anywhere. Deterministic, kept off the road,
   crystals, dens, the Heart and the keeps.
4. `bake_look.luau` sets the battleground palette (muted dust / ash / scorched grass terrain colours, dull Lighting,
   heavy Atmosphere haze, ColorCorrection). `build_terrain.luau` ends with the same terrain palette.

The trees, boulders and ruins in `Workspace.Map.Props.Chunk*` / `Edge` were placed by hand; they are
not moved by either script.

## bake_keep_courtyard.luau

Re-lays-out the keep prefabs `Assets.Models.Structures.Keep1` / `Keep2` (the same Blender meshes, spread and stretched; no
Blender run) into a 30 x 26 footprint with a big courtyard: corner towers, a front wall either side of the gate arch, side
walls (the archers' walkways), the donjon against the back wall. The four castle yard buildings stand inside it
(`Game.Yard.offsets`, x = +-9.6, z = -4.5 / +1.5) and the gate -> donjon lane stays clear for spawn / gate / rally. The root box
has CanQuery off so clicks reach the yard buildings. Idempotent (`OrigSize` / `OrigRootSize` attributes); run in Edit mode, save
the place. The Sim keep radius (`Game.Keep.radius` 14), the Statue distance (21), the gate point (11) and the rally (30) follow it.

## bake_vfx.luau

Builds the curated effect set `ReplicatedStorage.Assets.Vfx.<Name>` (HitLight, HitHeavy, HitCrit, HitArrow, Dust, Boom,
AuraRage, AuraHeal) from the owner's pack in `ServerStorage.VfxDump`, scaled to ~1.8 stud units, emitters at Rate 0 with
`EmitCount` / `Tint` attributes. Run it in Edit mode (command bar or `execute_luau`), then save the place. It replaces
`Assets.Vfx` and never touches `VfxDump`. `docs/VFX_CATALOG.md` says what is in the pack and why each source was picked;
`src/client/Vfx/Fx.luau` plays the result. To add an effect: add a line to `SPECS` and re-run.

## bake_castle_yard.luau

Builds the eight castle yard prefabs `Assets.Models.Structures.<Forge|Fletcher|Armory|MasonYard><1|2>` (Oathbound ochre / blue / gold,
Gravemark basalt / black / crimson) from primitives, ~5 x 5 studs each. Run in Edit mode (execute_luau or the command bar), then save the
place; re-running replaces them. Parts with attribute `MinLevel = n` appear when the building's `Level` reaches n (banners 1-3, window glow,
roof trim, finial: `Sim.showLevel`). `MapBuilder` places them at `Game.Teams[n].yard[<TypeId>]`; without the prefab it falls back to a block.

## bake_possession.luau
Builds `StarterGui.Possession` (the star `BillboardGui` template and the "Possessing" bar with Q/E/R/F slots and radial cooldowns). Run it in Studio in Edit mode (paste into the command bar), then save the place. It deletes and recreates the `Possession` ScreenGui, so it is safe to re-run.

## bake_world_ui.luau

Builds the world-space UI prototypes the client clones, in `ReplicatedStorage.Assets.Templates`:
`OrderMarker` (the arrow-into-circle order effect), `WaypointNode` (numbered Ctrl+right-click path nodes)
and `HpBar` (the segmented health bar; its name line is copied from the owner's `HealthBar`). Edit mode, paste
into the command bar, save the place. Re-running replaces only those three. `bake_hud.luau` also bakes the
crystal / build-site / research / Barracks-queue billboards (`BarracksBillboard`, `BarracksQueueBar`), the yard emblem + upgrade-list billboard (`YardBillboard`), the crystal panel and the Fighters-only
toggle; re-run it after any change to those.

## bake_barracks.luau

Builds the Barracks prefab `Assets.Models.Structures.Barracks` (timber hall on a stone footing, stepped gable roof, door, weapon rack, banner pole) from primitives: an
invisible footprint root Part (`Game.Structures.Barracks.size`) with the visible parts inside it, front = -Z. Parts named `Banner` are tinted with `Game.TeamColors` by
`Sim.createSite`. Run in Edit mode (execute_luau or the command bar), then save the place; re-running replaces it. It reads a clone of `Shared.Config.Game` so it never sees a
stale cached module.
