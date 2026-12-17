# Next slices (council plan, 2026-12-17: Fable; Opus and Gemini to amend below)

Away runs: take the first unchecked slice. Rule for every UI slice: commit code + bake script first, run the bake second, `save_place` straight after.
A bake that cannot run (Studio not in Edit) is logged as `bake pending: <name>` in AWAY_LOG and done first next run.
Controllers must not hang the client when their baked screen is missing: `WaitForChild(name, 5)` then skip.

Order = Fable's plan amended by Opus (both on 2026-12-17). Studio = needs a bake/playtest; code = code-only (alternate them on low RAM).
Council: after every Studio slice run Fable alone (cheap); full Fable+Opus+Gemini every 4th slice. Update `docs/WELCOME_BACK.md` (what exists, screenshots, needs-owner list) at the END OF EVERY RUN, not only at the end.

- [x] M2a Menu restyle (done: FredokaOne, gold START pulse, difficulty pips, locked tiles, Fog toggle now really drives Controllers/Fog via MatchState.Fog). Compact phone layout is coded but NOT yet screenshotted at 844x390.
- [~] H1 (code, mostly done: Sim.finishListeners + Match.onFinish + DevSim `win`, Controllers/Preview registry + ServerStorage `Preview` attr; verify `win` works: yes. onFinish listener untested; register real screens as they land) Preview harness + `Match.onFinish` hook: DevSim `win`/`lose` (sets Winner, fires onFinish once); ServerStorage attribute `Preview=<Screen>` opens a meta screen with fixture data. Which team is "the player": the starter, team 1 (init.server assign).
- [~] M2b+B1 (Studio) (DONE: orbiting camera over the real map + left scrim, HUD hidden behind the menu. LEFT: posed R6 heroes + banners/dust, Campaign hero card, Settings/Collection tiles, the Gemini list below, phone 844x390 screenshot) Menu living backdrop (+ Gemini round-2 list in docs/SCORECARD.md: hover 1.03 / press 0.96 UIScale tweens + sfx, Fog as a full-width switch row with a sliding pill, compact phone proportions (restore a 1-line blurb, Start text 30, Fog 560x48), Start vertical gradient bevel + sword icon, title shadow, left-to-right scrim 0.15/0.55/0.85): client-only diorama (slow camera orbit of the baked Keep at golden hour, posed R6 heroes of both factions with idle animations via `Rig.play`, banners, dust, 35% left scrim), Campaign as hero card, Settings + Collection tiles (music/sfx sliders exist in Save.Template), phone screenshot check at 844x390.
- [~] A1 (menu done: hover lift + press squash via UI/Fx.wire and a baked Pop UIScale, existing UiClick on every button, locked Start shakes; still to do: Config/Sounds with hover/ui_buy/ui_error ids once Approved, HUD buttons already have Pop)  `Config/Sounds` + `UI/Fx`: every menu/HUD button gets press squash (0.92, 120 ms spring), hover lift, sparkle, click sound; locked = lower click + padlock wiggle. Only Approved ids play.
- [~] R1 (Studio, DONE v1: baked StarterGui.Reward + Controllers/Reward + server Reward event after a campaign win + Preview=Reward fixture; screenshot ok. TODO: unlock/star sounds once generated, council score, phone screenshot) Reward screen: card flip, light rays, unlock tween, badge glow, stinger, Continue. Preview=Reward.
- [x] S1 (code, DONE: server/Stats.luau, MatchEnd.stats = times + per-team gold/pop/army/structures every 5 s; verified via DevSim win. MVP + eco income not tracked: add a per-unit damage tally later if the graph page wants it)
- [ ] S2 (Studio) Results graph page, 4 lines readable at 844x390 from the Preview fixture.
- [x] C1 (code, DONE + verified in play: Config/Campaign with 8 stages, Campaign.recordWin, server begin() validates slot/stage, win via DevSim writes stage 2 + unit + skill point; "allowed units" for a stage waits for L1a) `Config/Campaign` (8 stages: 6 unit unlocks + 2 Wildkin mercenary unlocks, since each faction has 8 units and StartUnits is 2); `stageId` drives AI difficulty, gold, allowed units; a win writes progress + unlock to the slot through onFinish.
- [~] C2 (Studio, DONE v1 inside the menu: Campaign mode shows 3 save slots (new/select) + new-game difficulty cycle + 8 stage buttons with locks, START STAGE validated server-side, verified: stage 1 starts. TODO: slot delete, self-drawing map art, villain banner, phone screenshot, council) Campaign map + 3 save slot cards (big icon, stage, units), self-drawing dotted path to the next stage, locked stage shakes + buzz, villain banner over the last fort.
- [ ] L1a (code) Loadout + faction in Match.Config (Gravemark playable); `Sim.execute` rejects units outside the loadout. `loadout`/`stageId` are validated today but nothing reads them: wire or remove.
- [ ] V0 (Studio) VFX: asymmetric hits (directional sparks, anticipation, impact, settle) built from VfxDump (read-only reference). Capture side by side.
- [ ] E1 (code) Elementals: 4 spirits + 2 merges (fire+water -> Steam, earth+fire -> Lava) when spirits touch; keep the merge logic in its own module with a small Sim hook (Sim.luau is 2.4k lines); pop accounting.
- [ ] L1b (Studio) Loadout screen: 6 slots by tap, recommended preset, elemental cards, phone size.
- [ ] K1 (code+Studio) Campaign skill tree (`Config/SkillTree`, Profiles, Sim stat modifiers, bake): spend/respec.
- [ ] Z1 (code) Monetisation prep: `Config/Store` with placeholder ids, a flagged "double reward" rewarded-ad button, `docs/MONETISATION.md` listing what needs the owner. Create NOTHING in the store.
- [ ] P1 (code) Arenas as data: `Config/Maps` + `MapBuilder.build(map)` (3 variants of the baked terrain: lane length, nodes, start gold, lighting); P2 custom arena picker panel (Studio).
- [ ] V1 (code+Studio) Villain/boss stage: phases, telegraph rings, `boss_roar`; phase change at 50% HP.
- [ ] A2 (code) Combat + build sounds (rest of the manifest).
- [ ] T1 (late, code) 2v2 cheap version: `owner[teamId]` = two commanders sharing one economy (player + ally AI). A real second keep per side would need a Sim rewrite (Sim.enemyTeam is 1|2, facing by team id): do NOT attempt.
- [ ] Q1 (late) Ranked placeholder honestly labelled (Season 0), no fake ladder; remove LOCKED tags as modes land.
- [ ] F1 Next stage / play again via TeleportService + TeleportData: code only, cannot be tested in Studio: log "needs owner: live teleport test". In Studio the loop ends at Reward -> Campaign map.
- [ ] W1 Hardening: a `Tour` preview cycling every screen, zero console errors on a fresh boot, final WELCOME_BACK.

## Blender assets (owner request, 2026-12-17)
Make props/buildings/unit gear in Blender (scripts in tools/blender, import via the Open Cloud route in the rbx-import-asset skill), BUT keep the game's look:
plain blocky R6 proportions, boxes/cylinders/wedges only, <= 300 tris per prop, flat 3-4 colour palettes from the faction palette, no bevels/sculpt detail/tiny greebles,
no photoreal or cartoon-realistic meshes (the last batch was "too detailed" and did not fit). Compare every asset next to a real R6 unit in a screenshot before keeping it.
Run Blender only when free RAM > 3 GB (see the runbook resource guard); otherwise queue it (slice BL1: 6 props - banner, crate, barrel, torch, fence, tent - then faction statues).
- [ ] BL1 (Studio+Blender) six style-matched props, side-by-side screenshot with an R6 unit, listed in docs/ASSET_SOURCES.md.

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
