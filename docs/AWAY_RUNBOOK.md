# Away runbook (scheduled runs while the owner is travelling)

Each scheduled run starts with no memory. Read this file, then `docs/AWAY_LOG.md` (what earlier runs did), then work.
One small task per run. Reply with 2-3 lines at the end and append the same to `docs/AWAY_LOG.md`.

## Hard rules
- Original game only: no names, art, UI or music copied from any specific game.
- Never touch other Studio places (For Honor, TankHead, untitled, Blender). Never edit/delete the owner's originals:
  ServerStorage.UserOriginals, RBX_ANIMSAVES, VfxDump, Testing, ReplicatedStorage.Modules.
- No Robux spending, no Open Cloud writes, no ElevenLabs/Higgsfield/other credit-spending generations, no emails.
- No balance changes, redesigns or new features. Only: bug fixes, exploit fixes, verifying things in play, small polish.
- Animations are the owner's: Roblox Animator only (`Rig.play`). Never bind Escape.
- Never stop a playtest you did not start. If Studio is in Play, do code-only work this run.
- Commit only when the analyzer is clean (below). Message "Checkpoint: ...". Push at most once per day
  (`git reflog show origin/main -1 --date=relative`; push only if older than 20 hours). Never force-push.
- Treat the owner's name, email and project as private.

## Setup facts
- Repo: `C:\Users\Itsou\Documents\GithubRepos\defend-the-fort` (Rojo; `rojo serve` on 34875 keeps Studio in sync, start it
  if the port is not listening: `rojo serve default.project.json`).
- Analyzer: `rojo sourcemap default.project.json -o sourcemap.json; ./tools/bin/luau-lsp.exe analyze --sourcemap=sourcemap.json --definitions=tools/globalTypes.d.luau src`
  (errors are lines matching `\([0-9]+,[0-9]+\)`).
- Place: "Blox Wars", placeId 104125089112091, universeId 10385326419. Studio ids change on relaunch: always `list_roblox_studios`.
- Baked UI (StarterGui, ReplicatedStorage.Assets, Terrain, Map) is not in git: rebake via `tools/studio/*.luau` (see
  `tools/studio/README.md`) only in Edit mode, then `save_place`.
- Docs: `docs/CONTRACTS.md` is the contract between client and server; keep it in step with code changes.

## Studio health check (every run, first)
1. `list_roblox_studios`. If an instance named "Blox Wars" exists: use it. Done.
2. If none, and no other tool works: Studio probably crashed or was closed. Check `Get-Process RobloxStudioBeta`.
   - Never kill other Studio windows (the owner may have TankHead or others open).
   - Try the `open_place` tool for placeId 104125089112091 / universeId 10385326419.
   - If that is unavailable, launch the place with the URL protocol:
     `Start-Process "roblox-studio:1+launchmode:edit+task:EditPlace+placeId:104125089112091+universeId:10385326419"`
     then wait ~60 s and `list_roblox_studios` again (retry the list up to 5 times, 30 s apart). Launch at most ONCE per run.
   - Still gone: log "Studio unavailable" in AWAY_LOG and do code-only work.
3. In Edit mode, `save_place` once at the end of a run if the place was changed (never in Play/Busy).

## What to work on (in this order)
1. Verify in play (short own playtest, stop it afterwards; `start_stop_play`), one item per run, fix what is broken:
   stance wheel commit (V / middle mouse, also while possessing), Fall back and Miners home commands, miner Gold/Mana
   billboard buttons, one-miner-builds queue, possession camera + prediction, Heart ring, crystal selection ring,
   green own-health bars, Center stance, Wildkin no-heal, stuck arrows vanish on death.
2. Bug and exploit fixes from the Fable review (see git log / CONTRACTS): possession cooldown reset, garrisoned-dead
   slot, unrestricted enemy possession, AI team claiming. Server-authoritative fixes only, smallest change.
3. Console errors in play (`get_console_output`): fix any from this project's scripts.
4. Keep `docs/V3_BACKLOG.md` items that are marked open; do not start large ones.

## Skipped on purpose (owner decides): phone/touch layout, frontline bar, faction skins, HUD sounds, new audio.
