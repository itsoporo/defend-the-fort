# Match flow (P0.3)

- `Config/Match.luau` is the single description of a match (mode, map, AI difficulty, stage, fog, start gold, loadout).
  Clients may send one; the server always passes it through `Match.validate` (clamps and whitelists everything).
- `server/Match.start(config)` builds the map and starts the Sim exactly once per server (Sim has no reset). The AI
  difficulty (`Easy/Medium/Hard/Insane` -> OpponentAI `Easy/Normal/Hard/Brutal`) and start gold come from the config.
- Today `init.server` starts a default match at boot (no menu yet). With the menu (P1.1) the server instead idles until
  the first player's StartMatch request, then calls `Match.start`.
- One server = one match. Play again / back to menu / next campaign stage => `TeleportService` to a fresh server of the
  same place with the config in `TeleportData` (ReserveServer for private/ranked). In Studio there is no teleport: the
  menu starts the match in place and "play again" means stop and run the test again.
- The menu itself is client-only UI (3D backdrop + baked screens) shown while no match has started; the player's save
  (`Net.Data`) is available in both states.
