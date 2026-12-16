# Architecture (Rojo)

## Places

One universe, two places:

| Place | Job |
|---|---|
| **Lobby** | Menu, loadout, matchmaking queue, campaign select |
| **Match** | One reserved server per match (campaign and AI also run here, solo) |

Lobby → Match via `TeleportService` reserved servers, with match config in teleport data
validated again server-side on arrival.

## Source layout

```
src/
├─ shared/                  ReplicatedStorage.Shared
│  ├─ Config/               Units.luau, Structures.luau, Bays.luau, Powers.luau, Factions.luau  (pure data)
│  ├─ Sim/                  deterministic rules used by server (and client for prediction/UI)
│  │  ├─ Combat.luau        damage, armor, counters
│  │  ├─ Economy.luau       costs, income, refunds
│  │  └─ Placement.luau     grid snapping, wall/tower connect rules
│  ├─ Net/                  remote definitions + payload validation
│  └─ Types.luau
├─ server/                  ServerScriptService.Server
│  ├─ Match/                MatchService (state machine: Loadout → Playing → Ended)
│  ├─ Units/                UnitService (spawn, orders, AI steering, targeting)
│  ├─ Build/                BuildService, BayService (upgrades)
│  ├─ Neutral/              WildkinService
│  ├─ Powers/               PowerService
│  ├─ AI/                   OpponentAI (build orders per difficulty)
│  ├─ Campaign/             mission scripts
│  ├─ Data/                 ProfileService wrapper (unlocks, rating, campaign progress)
│  └─ Matchmaking/          lobby only: queues, rating, teleports
└─ client/                  StarterPlayerScripts.Client
   ├─ Camera/               OverseerCamera, PossessCamera
   ├─ Input/                selection, orders, build ghost, power targeting
   ├─ Render/               unit visuals, animation, VFX, fog of war
   └─ UI/                   menu, HUD, bay upgrade panel, loadout
```

`default.project.json` needs a second project file (`lobby.project.json`) once the lobby exists.
Until then everything runs in the single place.

## Key decisions

**Server owns the simulation.** Clients send orders (`MoveUnits`, `Train`, `Build`, `Upgrade`,
`CastPower`, `Possess`), never results. Every order is validated: ownership, cost, cooldown,
range, placement legality. Use Roblox Server Authority for the possessed unit so manual control
feels responsive without trusting the client.

**Units are not Humanoids.** A match can hold 150+ units. Each unit is a row in a server table
(position, hp, target, state). The server steers them on the lane and replicates compact state
at ~10 Hz. Clients own the R6 visual models and interpolate + animate locally. Only the
possessed unit is a real character.

**Data-driven content.** Adding a unit or structure means adding a table entry in `Config/`
and a model, not new code.

**Input.** Input Action System (`InputContext` / `InputAction`) with separate contexts for
Overseer, Possess, Build and Power-targeting. `UserInputService.PreferredInput` for prompts.

**Camera.** Overseer uses a high angled camera; evaluate the orthographic camera mode for it.

**Audio.** New Audio API (`AudioPlayer`, `AudioEmitter`, `AudioListener`), not `Sound`.

**Persistence.** DataStore keys built from `UserId`. Saved: unlocks, campaign progress, loadout,
rating, cosmetics. Ranked leaderboard via `OrderedDataStore`.

**Matchmaking.** `MemoryStoreService` sorted-map queue per mode, widening rating window over
time. 2v2 premades through the Party API. Elo, K = 32, placement matches first.
Match result is written by the match server only.

**Loading.** Start the match clock on `Player.Presence`, not `PlayerAdded`.

## Assets

Units and props built headless in Blender (`blender --background --python`), exported FBX/glTF,
imported to Studio. Scripts live in `tools/blender/`; outputs are not committed until imported.

## Testing

Unit tests for `shared/Sim` (combat math, costs, placement rules) — pure functions, no Studio
state needed. Everything else is playtested.
