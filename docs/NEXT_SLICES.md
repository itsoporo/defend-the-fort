# Next slices (council plan, 2026-12-17: Fable; Opus and Gemini to amend below)

Away runs: take the first unchecked slice. Rule for every UI slice: commit code + bake script first, run the bake second, `save_place` straight after.
A bake that cannot run (Studio not in Edit) is logged as `bake pending: <name>` in AWAY_LOG and done first next run.
Controllers must not hang the client when their baked screen is missing: `WaitForChild(name, 5)` then skip.

- [ ] M2 Menu restyle + phone layout (`bake_menu.luau`, `Menu.luau`): screenshots at 844x390 and 1280x720, every target >= 48 px, no empty band.
- [ ] H1 Preview harness (`init.server.luau`, `init.client.luau`): DevSim `win`/`lose`; ServerStorage attribute `Preview=<Screen>` opens a meta screen with fixture data, so no match is needed (one server = one match).
- [ ] A1 UI + meta sounds: 14 manifest rows, `Config/Sounds.luau`, `UI/Fx.luau`; only Approved asset ids play, nil is a no-op.
- [ ] B1 Live 3D menu backdrop (`Menu.luau`): slow camera orbit of the baked Keep, 35% scrim.
- [ ] S1 Stats sampler + match result (`Sim.luau`, `Net.luau`, `CONTRACTS.md`): 5 s series, winner, MVP.
- [ ] S2 Stats graph page (`bake_results.luau`, `Controllers/Results.luau`): 4 lines, phone-readable.
- [ ] R1 Reward screen (`bake_reward.luau`, `Controllers/Reward.luau`): glow, unlock tween, badge, sound, Continue.
- [ ] C1 Campaign data (`Config/Campaign.luau`, 8 stages, one new system each; Match + Profiles): a win writes progress + unlock to the slot.
- [ ] C2 Campaign map + 3 save slots UI (`bake_campaign.luau`, `Controllers/Campaign.luau`).
- [ ] F1 Next stage / play again (`Match.luau`): TeleportService with TeleportData live; in Studio a "run again" card. Log "needs owner: live teleport test".
- [ ] L1 Loadout (`bake_loadout.luau`, `Controllers/Loadout.luau`): Sim.execute rejects units outside the loadout.
- [ ] K1 Campaign skill tree (`Config/SkillTree.luau`, Profiles, Sim stat modifiers, `bake_skilltree.luau`): spend/respec.
- [ ] P1 Arenas as data (`Config/Maps.luau`): 3 variants of the baked terrain (lane length, gold nodes, start gold, lighting); no new terrain bakes.
- [ ] P2 Custom arena picker (menu panel).
- [ ] Q1 Ranked placeholder: rank badge, Season 0, placement vs Insane AI. No "SOON" tags left.
- [ ] T1 2v2 with an AI ally (`MapBuilder.luau`, `OpponentAI.luau`): confirm first that a second keep per side fits Sim teams.
- [ ] V1 Villain/boss stage: phases, telegraph rings, `boss_roar`; phase change at 50% HP.
- [ ] A2 Combat + build sounds (rest of the manifest, `Controllers/Audio.luau`).
- [ ] G1 Council rounds on menu, reward, results (one member at a time), logged in `docs/SCORECARD.md`; iterate to >= 8 then 9.
- [ ] W1 Hardening + welcome-back: a `Tour` preview that cycles every screen, `docs/WELCOME_BACK.md` with screenshots + needs-owner list; fresh boot, zero console errors.

## Risk rules (from the plan review)
1. Start of a run: append `in progress: <slice>` to AWAY_LOG; if a `.away.lock` is under 4.5 h old, exit; run `git branch --no-merged main` and merge or log leftovers.
2. Shared files (`init.client`, `Net`, `Menu`, `Hud`): append one line only; one new controller + one bake file per screen. Analyzer red on main: revert your own commit.
3. Audio: re-run `python tools/audio/upload.py assets/audio` + `python tools/audio/bake.py` at run start (refreshes moderation); at most 14 generations per run; stop at 7,000 credits; all audio is PROTOTYPE (free-tier licence).
4. Never attempt a Sim reset.

## Menu critique to apply in M2
1. Live 3D backdrop behind a left-to-right scrim; centre content vertically (no empty bottom band).
2. No TextStroke on buttons; FredokaOne for labels, Antique only for the title.
3. START = bright gold (255,196,64) with dark text (40,28,8), slow pulse; selected = lighter slate (52,60,84) + full gold rim; difficulties green/yellow/orange/red with 1-4 pips.
4. Unselected controls need a visible fill (44,52,74); Fog as a switch on a secondary row; padlocks instead of four SOON tags; Campaign first as the hero card.
5. Phone (scale < 0.75): one column / row of >= 96 px icon tiles, START pinned bottom-right, safe-area padding.
