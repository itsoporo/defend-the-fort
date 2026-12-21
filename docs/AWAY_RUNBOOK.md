# Away runbook (scheduled runs while the owner is travelling)

A run fires every 5 hours with no memory. Read, in order: this file, `docs/MASTER_PLAN.md` (what to build and the rules
that came from the owner), `docs/SCORECARD.md` (council rounds, if it exists), `docs/AWAY_LOG.md` (earlier runs).
A run is one *slice* of the plan: finish something playable and saved rather than starting five things. Several slices
may run in parallel with subagents when their files do not overlap (never two agents on `Hud.luau` / `bake_hud.luau`).
End by appending 3-5 lines to `docs/AWAY_LOG.md` and replying with the same.

## Hard rules
- Original game only: no names, art, UI or music copied from any game (Stick War is a structure/feel reference only).
- Never touch other Studio places (For Honor, TankHead, untitled, Blender sessions). Never edit/delete the owner's
  originals: ServerStorage.UserOriginals, RBX_ANIMSAVES, VfxDump (read only reference), Testing, ReplicatedStorage.Modules.
- No Robux spending. No creating or publishing game passes/products, no changing the game's visibility, no Open Cloud
  writes that touch the store: prepare, log in AWAY_LOG "needs owner", move on.
- ElevenLabs sound generation is allowed and wanted (the owner said go ham): one call per sound, NEVER retry a failed
  generation call, log each in `docs/SFX_MANIFEST.md`, call `account_get_usage` first and stop at about 70 % of the plan.
  Other credit-spending tools (Higgsfield, etc.) stay off unless MASTER_PLAN says otherwise.
- Gemini and other council members get only screenshots/code, never the owner's name, email or account details.
- Never stop a playtest you did not start. In Play mode, do code-only work this run. Keep one Hold the Fort window only and
  at most 2-3 agents at once (the PC has little free RAM, see the studio-tooling memory note).
- Animations are the owner's (`Rig.play`). Never bind Escape. Mobile first, kid-friendly, UI as baked instances.
- Commit only with a clean analyzer, message "Checkpoint: ...". Push after a good commit if the last push is over
  30 minutes old (`git reflog show origin/main -1 --date=relative`). Never force-push. After a finished slice tag it
  (`git tag stage-<name>-v<n>`) and push tags. `save_place` after every Studio change ("publish" = a saved place version).
- Treat the owner's name, email and project as private.

## ElevenLabs facts (checked 17 Dec): account is the FREE tier
- 10,000 credits per month, ~1,900 used at that time (19 %, not 5 %). A 0.6 s sound costs 6 credits (about 10 credits per second
  of requested duration; use `estimate_only` to check), so the ~8,000 left is roughly 1,000 short sounds. The list to work
  through is `docs/SFX_MANIFEST.md`. Keep
  every sound 0.3-1.5 s, set `duration_seconds`, one call per sound, never retry, stop at 7,000 used (`account_get_usage`).
- Free-tier outputs come with a NON-COMMERCIAL licence + attribution requirement. The game will be monetised, so treat
  everything generated now as PROTOTYPE audio: log prompt + settings in `docs/SFX_MANIFEST.md` so it can be regenerated
  mechanically after the owner upgrades (log it under "needs owner: ElevenLabs plan / commercial licence"). Free
  generation can answer "busy": that is not an error to retry; wait for the next run.
- Prefer free/licensed alternatives where they fit (Roblox toolbox `search_asset` audio from ProSoundEffects / APMOfficial).

## Sound upload (works: owner gave an Open Cloud key, Assets read+write)
- Key lives in `~/.claude/roblox_cloud_key.txt` (outside the repo; never print, commit or send it anywhere but
  apis.roblox.com). If it expires (HTTP 401/403), log "needs owner: new Assets key" and continue; the owner replaces it.
- Generate with ElevenLabs into `assets/audio/<name>.wav|mp3`, then `python tools/audio/upload.py assets/audio`. Ids land
  in `assets/audio/manifest.json` (state Reviewing until Roblox moderation passes; re-run later, play only Approved).
  Wire ids through one Lua module (e.g. `src/shared/Config/Sounds.luau`), never hard-code in controllers.

## Go easy on the PC (owner request: do not cook it)
- Before starting agents or heavy work check free RAM: `(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB`
  (GB). Under 3 GB free: no agents, no Blender, code-only work. Under 1.5 GB: just commit/save and stop.
- At most ONE delegated agent at a time (two only if free RAM > 6 GB and they touch different files). Council members
  run one after another, not together. No Blender runs while Studio plus an agent is active; render/export one thing at
  a time, low sample counts. No busy-wait loops (use waits of 20-60 s), no repeated full-project searches, no file watchers.
- One Studio playtest at a time, stopped as soon as the check is done. Never leave Play running between steps.
- The match no longer starts on its own: a playtest boots to the Menu. Start it by clicking `LocalPlayer.PlayerGui.Menu.Main.Setup.Start`
  with `user_mouse_input` (`moveTo` instance_path, then `mouseButtonClick`), or run `game.ServerStorage:SetAttribute("SkipMenu", true)`
  in Edit before Play to auto-start (remove it afterwards: place content). Bake the menu with `tools/studio/bake_menu.luau`.
- Prefer small incremental analyzer runs; stop background processes you started (keep only `rojo serve`).

## Worktrees (scheduled runs may start in a separate checkout on a branch)
- Main checkout: `C:\Users\Itsou\Documents\GithubRepos\defend-the-fort` (branch `main`). `rojo serve` and Studio read THIS folder.
  A run that starts in another worktree (`git rev-parse --show-toplevel` differs) does its edits there.
- Never leave work stranded: when a slice passes the analyzer, merge it into `main` in the main checkout
  (`git -C <main> merge --no-edit <branch>`; resolve conflicts, never discard commits on main) and push main. Studio
  playtests and baking only see merged code, so merge BEFORE a playtest that needs the new code (or run the playtest
  after merging). Baked tools (`tools/studio/*.luau`) are served from the main checkout by `python -m http.server 80`
  (start it from the main checkout if port 80 is not listening).
- If the merge is risky or conflicts you cannot resolve, leave the branch, write the branch name under "needs owner".

## Setup facts
- Repo: `C:\Users\Itsou\Documents\GithubRepos\defend-the-fort` (Rojo; `rojo serve default.project.json` on 34875 keeps
  Studio in sync; start it if the port is not listening).
- Analyzer: `rojo sourcemap default.project.json -o sourcemap.json; ./tools/bin/luau-lsp.exe analyze --sourcemap=sourcemap.json --definitions=tools/globalTypes.d.luau src`
  (errors are lines matching `\([0-9]+,[0-9]+\)`).
- Place: "Hold the Fort", placeId 104125089112091, universeId 10385326419. Studio ids change on relaunch: always `list_roblox_studios`.
- Baked UI (StarterGui, ReplicatedStorage.Assets, Terrain, Map) is not in git: rebake via `tools/studio/*.luau`
  (`tools/studio/README.md`) in Edit mode, then `save_place`. Edit-mode `require` is cached: use the fresh-require
  loader (see the studio-tooling memory / earlier bakes: loadstring each module's Source, check a marker string first).
- Docs: keep `docs/CONTRACTS.md` in step with every client/server change.
- Council: Fable = `Agent` with model "fable"; Opus = `delegate_task` target `{"driverKind":"claudeAgent","model":"claude-opus-5-5","options":{"effort":"high"}}`;
  Gemini = `delegate_task` target `{"providerInstanceId":"antigravity","model":"gemini-4-hydrogen"}`. Roles: implementation /
  research / review / design / test / general. Call `orchestrator_capabilities` once per run before the first delegate.

## Studio health check (every run, first)
1. `list_roblox_studios`. If an instance named "Hold the Fort" exists, use it.
2. If none: Studio probably crashed or was closed. `Get-Process RobloxStudioBeta`. Never kill other Studio windows.
   Try the `open_place` tool for placeId 104125089112091 / universeId 10385326419; if unavailable launch with
   `Start-Process "roblox-studio:1+launchmode:edit+task:EditPlace+placeId:104125089112091+universeId:10385326419"`,
   wait ~60 s, re-list up to 5 times 30 s apart. Launch at most ONCE per run. Still gone: log "Studio unavailable",
   do code-only work (analyzer-clean) and skip anything needing Studio.
3. Make sure `rojo serve` is running (port 34875) so code reaches Studio.

## How to pick the slice
1. Resume anything half done (AWAY_LOG says what).
2. Otherwise take the first unchecked slice in `docs/NEXT_SLICES.md` (the council's order; it also has the run-start risk rules). Tick it when done. Failing that, the first not-started item in MASTER_PLAN's order whose blockers are clear; do the whole feature:
   data/server, baked UI (phone + desktop), sounds, VFX, docs, playtest with screenshots.
3. When the feature works: run the council (rubric in MASTER_PLAN), write the round in `docs/SCORECARD.md`, fix the
   lowest scores, re-run until every criterion is >= 8 from all three. Then update the status table and move on.
4. If everything is >= 8, push the weakest areas to 9, add units/abilities/stages, polish sound and VFX.
5. Ask Fable (read only) "what should we tackle next" after each big feature; add good ideas to MASTER_PLAN.
6. If blocked on the owner (store, ranked server model, audio import), write it under "needs owner" in AWAY_LOG and
   continue with the next item.
