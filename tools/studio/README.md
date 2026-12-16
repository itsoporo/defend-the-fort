# Studio authoring tools

Scripts here are run by hand in Roblox Studio. They are not synced by Rojo and never ship.

## bake_hud.luau

Builds the in-match HUD as real instances at `StarterGui.Hud`. StarterGui is not managed by Rojo,
so the result is saved with the place.

To run it:

1. Open the place in Studio, in Edit mode (not playing).
2. Open the command bar (View > Command Bar).
3. Paste the whole contents of `bake_hud.luau` and press Enter.

It deletes any existing `StarterGui.Hud`, rebuilds it, and prints the instance count. Nothing else
in the place is touched. One Ctrl+Z undoes it. Save or publish the place afterwards.

Hand edits made to `StarterGui.Hud` in Studio are lost on the next bake, so put lasting changes in
the script. `src/client/Controllers/Hud.luau` finds everything by name: if you rename an instance
in one file, rename it in the other.
