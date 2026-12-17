# Away log (newest last)

- Set up. Nothing run yet.

- 2026-12-17: schedule is now every 5 h; runbook v2 + docs/MASTER_PLAN.md written. No slice run yet.

- 2026-12-17 (slice 1, P0.1 camera, CODE ONLY): free RAM was 1.5-1.7 GB, so per the runbook no agents, no council, no
  playtest. Built the scripted orbit camera (`Input/Camera.luau`: WASD pan, arrows/right-drag rotate, wheel zoom, touch drag /
  pinch / twist, minimap + control-group focus, `Camera.hold` for Possession) and replaced the ghost by an invisible anchored
  parked avatar (`Overseer.luau`); removed the player ring and ghost fade; CONTRACTS + Keys updated. Analyzer clean, merged
  into main and pushed (3a42df5); rojo already synced it into Blox Wars. NOT playtested, NOT council-scored, no tag, place NOT saved
  (so an untested camera is not in a saved place version). Next run: playtest at phone + desktop size (check touch pan/pinch,
  Possession in/out returns to the same view, minimap click, formation wheel not zooming), council, then tag stage-camera-v1.
  Needs owner: nothing.


- 2026-12-17 (main session, P0.1 verify + P0.2): playtested the new camera (WASD pan, arrow rotate, minimap focus, wheel zoom all OK,
  only a harmless startup "Player:Move ... no character" warning). Not yet checked: possession in/out, touch, council.
  P0.2 done: ProfileStore vendored (`src/server/Vendor`), `Config/Save.luau` (versioned template, 3 slots keyed "1".."3", migrate hook),
  `server/Data/Profiles.luau` + RemoteFunction `Net.Data` (GetSlots/NewSlot/DeleteSlot/SelectSlot/Settings, validated, rate limited);
  round-tripped in play. Studio has no DataStore API access, so ProfileStore ran on its mock store (not persisted): the owner must
  enable Game Settings > Security > Enable Studio Access to API Services to test real persistence. Next: P0.3 menu architecture
  (match config object, menu scene), then P1.1 main menu UI. Needs owner: nothing new.

- 2026-12-17 (main session, P0.3): Config/Match.luau (validated match config), server/Match.luau (start once, AI difficulty + start gold from config), docs/MATCH_FLOW.md (one server = one match, teleport for play again). Verified in play (match boots, AI plays). Next: P0.4 sound generation + Sounds module, then P1.1 menu UI.

## Main session 2026-12-17 (later)
- Council planning round: Fable + Opus slice order merged into docs/NEXT_SLICES.md; Gemini scored menu v2 (6/4/6/5/5/6), see docs/SCORECARD.md.
- Done: menu v2 (FredokaOne, gold START pulse, pips, SOON tiles, hover/press via Fx.wire), fog toggle wired (MatchState.Fog), Match.onFinish + DevSim win, Controllers/Preview registry, all src `--!strict`, SFX manifest (40 rows) + 7 sounds uploaded (3 approved + baked), docs/WELCOME_BACK.md.
- Next: M2b+B1 (3D backdrop + Gemini list), then R1/S1/C1 per NEXT_SLICES.
