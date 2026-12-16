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
`icon_structure_<TypeId>` (also `Keep`), `icon_action_<Defend|Advance|Retreat|SelectAll>` replace the
text in slots and buttons; `bg_<frame name in lower case>` (`bg_trainbar`, `bg_tooltip`, ...),
`bg_panel` or `bg_card` replace a frame's 9-slice art (give them a `slice` rect, or they stretch).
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
