# V2 backlog (owner requests, 2026-12-16) and the decisions made for them

Owner = the person you work for. Everything is original (names, art, UI). Plain R6 units. UI is instances in
StarterGui (no runtime Instance.new for UI; baked by tools/studio/bake_*.luau). All new files `--!strict`.
Animations are made by the owner: hook up clips from `ReplicatedStorage.Assets.Animations.<Set>.<Name>`
(KeyframeSequence/Animation) through Roblox's Animator (see Render/Rig.luau `Rig.play`); never write an own
animation player. The owner's VFX pack lives in `ServerStorage.VfxDump` (not replicated): copy only the
effects you use into `ReplicatedStorage.Assets.Vfx.<Name>`, never the whole pack.

## Decisions (already made; do not re-ask)

Keymap (one source: `src/shared/Config/Keys.luau`, everything reads it; no two actions share a key in the same context):
- Digits 1-5: control groups / select menu (Ctrl+digit saves, digit recalls, double-tap centres the camera).
- Z = open Unit panel (train / unit upgrades), X = Building panel (build, castle buildings, wall tier), C = Spell panel (overseer powers).
  Inside an open panel the slot hotkeys are 1-6 (so powers are no longer Q/E/T). Panels close on the same key, Esc, or right click.
- Q/E are free for: hold F -> formation type/size; while possessing -> unit abilities. Esc / right click always cancel the current mode
  (build, power aim, attack-move, possession). Esc also opens the Roblox menu: don't make it the only cancel.
- G attack-move, R stop, H hold, F formation, B disperse, J/K/L stances, U keep upgrade, P possess (hold/toggle), Ctrl+A select all fighters.

Gameplay:
- Win condition: destroy the enemy **Statue** (heroic Spartan-style statue in a heroic pose, marble + team colour), not the keep.
  The keep is still the production base and can be destroyed for a big setback but does not end the match.
- Centre: more gold and mana nodes around the Heart. Holding the Heart (more own than enemy units near it, a few seconds)
  gives a team status bonus (e.g. +gold income, +mana regen, +10% damage near it) shown in the HUD.
- Castle courtyard has mini buildings (Forge, Armory, Mason's yard, Shrine...) that sell upgrades: unit damage/HP tiers, wall tiers (more HP), etc.
- Garrisoned units (keep, outposts, posts, towers) heal over time. Posts/towers/keep show archer characters (R6 rigs) standing on them
  per garrisoned/defending archer; their arrows come from those models.
- Retreat / Advance / Defend stances and Hold affect ALL army units, not just the selection.
- Passives: each unit type gets a passive (shown in tooltips) plus its active abilities (used while possessed).
- [x] Possession (P) (done, see CONTRACTS.md "Possession"): control one unit directly; camera tweens down behind it; WASD + mouse; abilities: attack, shield/block, arrow shot,
  etc. per unit type. Possessed units (yours or an enemy's) show a star billboard. Posessing is allowed on enemy units too.
- Everything moves slower (units already x0.68 of the original; keep going if something feels fast), minimap smaller.

Feedback / feel:
- Destroyed obstacles (stakes, posts, walls, towers, outposts) shake then crumble with VFX and debris, not just vanish.
- Hits: hit effects (VFX pack "HitFX"), damage numbers (DamageText.luau; make sure they actually show in play), tweened and interesting.
- Hover and selection use Roblox `Highlight` instances (pooled), not the choppy custom outline. Status VFX: auras for enraged/healing/buffed.
- Building placement: the ghost sways like it is held by the top with a fingertip; on place: dust/smoke puff and a squash-and-stretch settle.
- UI must not feel flat: layered frames, glow/shine sweeps, tweens on hover/press/open, count-up numbers, radial cooldowns (not bars).
- Formation: holding F shows filled circles under the units at the formation slots around the mouse world position; scroll wheel or Q/E cycles
  formation types (line, column, wedge, box, circle, staggered); release F commits. Double click selects similar units nearby (same type, same area).
- Per-unit billboard when one unit is selected: Send / Recall / Garrison buttons floating by it. Clicking the keep shows an info panel
  (blue accent for your team): tier, HP, garrison, production queue, upgrades.
- The Overseer panel must not float in the middle of the screen: it lives with the other bottom panels (Spell panel).
