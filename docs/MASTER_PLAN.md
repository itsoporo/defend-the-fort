# Master plan (owner's brief, 17 Dec 2026)

The gameplay loop is built. This plan turns it into a full, mobile-ready, kid-friendly game: menu, modes, campaign,
loadouts, saves, progression, sound, VFX, monetisation. It is the authoritative list; `docs/AWAY_RUNBOOK.md` says how
scheduled runs work through it. Update the status column as work lands. Original names, art, UI and music only:
Stick War 1 / Empire / 3 are used for *structure and feel* (how a campaign teaches, how a loadout screen works, how a
skill tree reads), never for copied art, names, maps or text.

**Creative liberty (owner, 17 Dec):** the owner gave permission to add to this plan. Keep the main intent (a kid-friendly,
mobile-ready, satisfying lane-RTS with a campaign) and add whatever makes it better: new units, mechanics, juice,
modes, cosmetics, quality-of-life. Log additions here so the owner can see them.

## Standing rules (from everything the owner has said)
- **Mobile first.** Every screen must work with thumbs: tap targets >= 48 px at 1x, nothing that needs hover, a
  keyboard or a right/middle mouse button (keys and the stance wheel are shortcuts, never the only way), respects the
  safe area, text readable on a phone, one-hand reachable commands. Check every UI at phone and desktop size (Device
  Simulator skill) before calling it done. Fewer binds, fewer buttons, fewer moving parts.
- **Digestible for kids.** One idea per screen, big icons over text, short words, obvious feedback, nothing punishing.
  The campaign teaches one new thing per stage.
- **Responsive.** Every click, hover, place, buy and hit answers on the same frame (tween + sound + particle).
- **UI** is baked instances (tools/studio/bake_*.luau), never runtime `Instance.new`. Slate+gold style (`UI_STYLE.md`).
  The owner has a very good eye for UI and dislikes the current one: expect to redo it, more than once.
- **Units** stay plain blocky R6 at the supplied rig size; animations are the owner's (`Rig.play`).
- **Art direction:** the owner finds the generated meshes "too detailed / cartoony". New art must read as the same
  family as the R6 characters: simple, flat/low-poly, a limited palette, chunky silhouettes, little texture noise.
- **VFX:** the hit effect is too symmetrical. Use the owner's VFX packs (VfxDump etc.; read only, never edit) as the
  base: directional sparks, uneven flicker, anticipation + impact + settle.
- Never bind Escape. Q cancels. Never touch other places or the owner's originals (see runbook).
- Standing feedback: decide and keep going, parallel agents, playtest with screenshots, then council.

## The council (after every feature)
Fable (`Agent` model "fable"), Opus (`delegate_task` claude-opus-5-5) and Gemini (`delegate_task`
providerInstanceId `antigravity`, model `gemini-4-hydrogen`) each get the same brief: screenshots (phone + desktop),
what the feature is for, and the rubric below. Each returns a 1-10 score per criterion plus the three most valuable
fixes. Send them only the project's code/screenshots, never the owner's name, email or account details.
Rubric: **Look** (fits the game's style, polish) · **Feel** (responsive, juicy, sound) · **Clarity** (a 9-year-old
gets it in 10 s) · **Mobile** (thumb-friendly, readable) · **Gameplay** (fun, fair, teaches) · **Consistency**.
Rules: take the *lowest* score per criterion. Keep iterating on a feature until every criterion is >= 8 from all three,
then move on; when everything is >= 8, push the weakest areas to 9. Record every round in `docs/SCORECARD.md`
(date, feature, three score sets, what was fixed). A second model (Fable, read only) also proposes "what should we
tackle next" after each big feature; fold the good ideas into this plan.

## Order of work (each phase ends playable, saved, committed, pushed, place version noted)
**Phase 0 – Foundations**
- P0.1 Remove the ghost Overseer; omniscient, rotatable orbit camera (touch: drag pan, two-finger rotate + pinch;
  desktop: Q/E or right-drag rotate, wheel zoom). Decide fog-of-war separately (keep it as a mode option).
- P0.2 Saving: ProfileStore (the maintained successor of ProfileService, same author and API style) vendored in
  `src/server/Vendor`, profile template, 3 save slots, session locking, autosave, Studio-safe mock. Data schema is
  versioned (`profile.version`) with migrations.
- P0.3 Menu architecture: one place; a menu "scene" (3D backdrop + UI) that hands off to a match without a teleport.
  Match config object (`mode`, `map`, `teams`, `loadout`, `difficulty`, `stageId`) is the only input to the Sim.
- P0.4 Audio pipeline (blocker): `open_cloud_invoke` needs no key; it needs the scopes `asset:read` + `asset:write` granted and
  the folder `...\defend-the-fort\assets` approved as an upload directory in Studio (Start Page -> Background agents ->
  Permissions). Test file: `assets/audio_test/test_beep.wav` (POST /assets/v1/assets, assetType Audio, userId 143096970).
  Old failure was "x-api-key too long". Find a working route
  (read the rbx-open-cloud-usage skill; try uploading through Studio itself); if none, generate the sounds, write a
  manifest, and ask the owner to bulk-import the folder with Studio's Asset Manager, then wire ids from the manifest.

**Phase 1 – Menu and modes** (all UI baked; phone-first)
- P1.1 Main menu: Play, Campaign, Skirmish/Custom, Ranked, Collection/Cosmetics, Settings. Quick, animated, sound.
- P1.2 Modes: 1v1 vs AI (4 difficulties), 2v2 (you + ally AI or friend vs 2), Ranked (later, see P5), Custom arena.
- P1.3 Arena picker: several maps (at least 4: current "Heart" lane, narrow bridge, open fields, canyon), preview
  card, size/gold/fog options. New maps are new `Config/Maps` entries + baked terrain (`tools/studio`).
- P1.4 Loadout screen before every match (Stick War 3 style *idea*): pick units, spells/abilities, buildings and
  passives within a budget/slot count; a "recommended" button; saved presets. Campaign limits it to unlocked content.

**Phase 2 – Campaign**
- P2.1 Campaign map screen with stages, 3 save slots, difficulty Easy / Medium / Hard / Insane (AI skill, income,
  enemy HP, start gold; kid-safe Easy).
- P2.2 Stage design: stage 1 miners only; each stage introduces one system (gold, units, towers, mana, possession,
  stance wheel, Heart, giants...). Short objective text, hints that fade, never a wall of text. Each stage is a data
  module with a `version` field; tag git + note the place version after each stage lands ("always keep versions").
- P2.3 Reward screen after each win: a new unit unlocks with a glowing badge, a new sound, tweens, particles,
  achievement cards; "Continue" goes to the next stage. Satisfying is the brief: council must score it >= 9.
- P2.4 Campaign-only skill tree that permanently upgrades units (Stick War 1 / Empire upgrade boards as the idea):
  per-unit branches, points earned per stage, respec free. Stored in the profile.
- P2.5 End-of-fight stats page: line graphs over time (economy/gold income, population, army value, kills), winner
  banner, MVP unit. The server samples every 5 s.
- P2.6 Villain and final boss fight: a named end-of-campaign villain with phases, telegraphed attacks, arena hazards.

**Phase 3 – Content**
- P3.1 More units and abilities for both factions (campaign unlocks), each with a one-line job, counters, icon,
  sound set and VFX.
- P3.2 Elementals (Stick War Empire idea, original): fire/water/earth/air spirits that can be merged into bigger
  hybrids (e.g. steam, mud, lava, storm) with a simple "combine" interaction that kids understand.
- P3.3 Collection/cosmetics (skins, banners, kill effects, trails) as the non-pay-to-win layer.

**Phase 4 – Look, feel, sound** (runs continuously alongside the others)
- P4.1 Re-art the models that clash (structures, props, statues, crystals) in the R6 family (Blender pipeline in
  `tools/blender`, flat low-poly, limited palette). Use free assets from the internet where the licence allows;
  keep a `docs/ASSET_SOURCES.md` with source + licence per asset; categorise them.
- P4.2 VFX overhaul: asymmetric directional hits, impact flashes, dust, ability charge-ups, UI sparkle, from the
  owner's packs.
- P4.3 Sound with ElevenLabs (the owner has used ~5 % of the credits and says go ham): hits per weapon, deaths,
  footsteps, UI click/hover/open/close/error/purchase, place/build/complete, coins, zaps/spells, stingers (unit
  unlocked, victory, defeat, boss), ambience, plus music loops. Never retry a failed generation call; one call per
  sound; log each to `docs/SFX_MANIFEST.md`. Check `account_get_usage` every batch and stop at ~70 % of the plan.
- P4.4 Small Blender animations only for non-character things (props, banners, doors) and only when idle time allows.
- P4.5 UI redo with the council until >= 8 everywhere; layout for phone and desktop.

**Phase 5 – Business and online**
- P5.1 Monetisation (never pay-to-win, kid-safe): rewarded video ads for a revive / double reward through Roblox's
  rewarded-ads API (verify the current API and policies with `get_best_practices` / docs first); game passes for
  cosmetics, extra save-slot themes, supporter pack; developer products for cosmetics only. Creating passes and
  products needs the owner's confirmation (it touches their store): prepare everything, ask before publishing.
- P5.2 Ranked: queue, MMR in an OrderedDataStore, seasons, placement matches, fair AI backfill; needs the owner to
  confirm the matchmaking/server approach (reserved servers). 2v2 online comes with it.
- P5.3 Publish: save the place each step; `publish` means save a new place version. Never change the game's
  visibility or price without asking.

## Status
| Item | State | Council (L/F/C/M/G/Co lowest) |
|---|---|---|
| P0.1 camera | merged; desktop pan/rotate/zoom/minimap verified in play; possession round trip, touch, council pending | |
| P0.2 saving | server done, verified in play (ProfileStore, 3 slots, remote `Data`); UI comes with P1.1/P2.1; Studio uses a mock store until API access is enabled | |
| P0.3 menu architecture | match config + deferred start in code (Config/Match, server/Match, docs/MATCH_FLOW.md), verified boots in play; menu UI is P1.1 | |
| P0.4 audio pipeline | route works (key upload, test asset made); sounds not generated yet | |
| P1.1 main menu | v1 baked (StarterGui.Menu, Controllers/Menu): Skirmish + difficulty + fog start a match via Net.Match; other modes show SOON; placeholder flat backdrop. Needs council + 3D backdrop + sfx | |
| P1.2-P1.4 modes, arenas, loadout | not started | |
| P2.x campaign | not started | |
| P3.x content | not started | |
| P4.x look/feel/sound | ongoing (UI pass 1 done, scored by Fable only) | |
| P5.x business/online | not started | |
