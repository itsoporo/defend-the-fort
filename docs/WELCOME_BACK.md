# Welcome back (updated at the end of every run)

Last update: 2026-12-17, main session.

## What exists now
- Main menu (boots first): Skirmish with Easy/Medium/Hard/Insane and a working fog toggle. Other modes show SOON. Studio `bake_menu.luau`.
- Saves: ProfileStore, 3 slots, Data remote (Studio uses a mock store until API access is enabled).
- Campaign backend: 8 stages (Config/Campaign), win writes progress + a unit unlock + skill point; Reward screen (preview it: set ServerStorage attribute Preview=Reward, then Play, then clear the attribute).
- Stats sampler (MatchEnd.stats) for the graph page.
- Match config + deferred start (Net.Match), Match.onFinish hook, DevSim `win`.
- Orbit camera replacing the ghost (WASD/arrows/wheel; touch drag/pinch).
- Audio pipeline: ElevenLabs -> assets/audio -> upload.py -> bake.py; 7 sounds uploaded, 3 approved and baked. 40 planned in docs/SFX_MANIFEST.md.
- All of `src` is `--!strict`.
- Council plan and order: docs/NEXT_SLICES.md. Scores: docs/SCORECARD.md.

## Needs you (owner)
- ElevenLabs is the Free tier (non-commercial licence): sounds are PROTOTYPES, regenerate after upgrading.
- Enable Studio Access to API Services to test real saving.
- The Assets API key in ~/.claude/roblox_cloud_key.txt may expire; away runs will log "needs owner: new Assets key".
- Live teleport (play again / next stage) cannot be tested in Studio.
- Store items (game passes, products, ads), ranked servers, visibility: nothing was created; confirm first.

## Campaign map (in progress)
- Code done: `Controllers/CampaignMap.luau`, `tools/studio/bake_campaign_map.luau`, Menu's Campaign button opens the map (grid picker removed), HUD-behind-menu guard. **Not yet baked into the place**: run `loadstring(HttpService:GetAsync("http://127.0.0.1/tools/studio/bake_campaign_map.luau"))()` in Edit, then `Preview=CampaignMap` to screenshot. Until baked, the Campaign button logs a warning and does nothing.

## Name
The game is now **Hold the Fort** (menu title, audio descriptions). The Roblox place/Studio window is still named "Blox Wars" and runbooks keep matching that name. Renaming the experience on Roblox is an owner action (store-facing), so I left it.
