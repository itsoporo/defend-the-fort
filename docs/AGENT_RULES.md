# Working rules for agents on this repo

Project: Rojo project `defend-the-fort` (original medieval lane-RTS; factions Oathbound blue/gold = team 1,
Gravemark crimson = team 2, neutral Wildkin = team 3). Read docs/V2_BACKLOG.md, docs/V3_BACKLOG.md,
docs/CONTRACTS.md, tools/studio/README.md before you start. Plain blocky R6 units, all UI = instances baked into
StarterGui (never Instance.new for UI at runtime), original names/art only.

## Hard rules
- Do NOT edit/delete the owner's originals: ServerStorage.UserOriginals (their rigs), ServerStorage.RBX_ANIMSAVES /
  VfxDump / Testing, ReplicatedStorage.Modules (their Utils: Damage, Unit states, Selection, Hitbox, Formations,
  AnimTagger). You may READ them to follow their conventions. Never touch other Studio places (For Honor, TankHead, Place1).
- Animation: Roblox Animator / AnimationTrack only (Render/Rig.lua `Rig.play`). Never write your own animation player.
  Published clip ids live in `PUBLISHED` in src/client/Render/Rig.luau.
- Never bind Escape. Keys live in src/shared/Config/Keys.luau and `Keys.check()` must keep passing.
- No API keys, no outside services, nothing about the owner's identity leaves this machine.
- Do not commit or push; the lead commits. Do not launch Studio or other heavy programs (the machine has ~1 GB free
  RAM). If the Hold the Fort window is gone, stop and report.
- Other agents work in parallel in the same checkout. Edit only the files your brief owns (small surgical edits in
  shared files like Sim.luau / Game.luau are fine: re-read the region right before editing, never rewrite a whole shared
  file, never revert someone else's change). Run `git status` / `git diff <file>` if something looks off.

## Studio
- Place "Hold the Fort" (placeId 104125089112091). Studio ids change: call list_roblox_studios and pick "Hold the Fort"
  (now 543800f7-c89f-4d02-8f0e-7c6909b04bf8). Rojo is connected, src edits sync live in Edit mode (give it ~5 s; the
  server half of a running playtest does not hot-reload, restart play).
- `require(Game)` inside execute_luau is cached per session: bake scripts that need fresh config must run the
  clone trick (clone the Config module, require the clone, setfenv require override).
- execute_luau takes `datamodel_type` (Edit/Client/Server); omit the `timeout` argument.
- Playtest mutex: before start_stop_play create
  C:\Users\Itsou\AppData\Local\Temp\claude\c09f5e5907445486\43ecd2e5-9ca8-4963-84c6-0a068279b00d\scratchpad\studio.lock
  with "<yourname> <unix seconds>" only if absent or older than 10 min; delete it and stop play when done. Keep
  playtests short; edit-mode work does not need the lock but never edit while someone is in Play mode unless it is
  src (Rojo).
- Place-only content (StarterGui, ReplicatedStorage.Assets, Terrain, Lighting, Workspace.Map) is not in git: bake via
  a script in tools/studio/ and save_place at the end of your work. Test hook: ServerStorage.DevSim BindableFunction
  (actions gold/mana/spawn/command/camps/hurt/dump).
- Local bake server if you need HTTP: `python -m http.server 80 --bind 127.0.0.1` from the repo root (already running).

## Quality
- Type check must stay clean for the files you touch (new files `--!strict`):
  `rojo sourcemap default.project.json -o sourcemap.json; ./tools/bin/luau-lsp.exe analyze --sourcemap=sourcemap.json --definitions=tools/globalTypes.d.luau src`
- Update docs/CONTRACTS.md for any command/attribute/key/event you add. Tick the items you finish in docs/V3_BACKLOG.md
  (append " (done)" to the item).
- Verify in a real playtest where you can; screenshots do not render BillboardGuis, verify those via inspect/execute_luau.
- Final report: what you built, names of new commands/attributes/files, verified vs not verified, risks. Keep it short.
