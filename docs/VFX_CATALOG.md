# VFX catalog (the owner's pack in `ServerStorage.VfxDump`)

`ServerStorage.VfxDump` is not replicated and never ships: the game plays only the curated copies in
`ReplicatedStorage.Assets.Vfx` (baked by `tools/studio/bake_vfx.luau`, played by `src/client/Vfx/Fx.luau`, see the last
section). `_Duplicates` is exact duplicates of the sets below and was ignored.

**Scale warning.** Almost everything in the pack is authored for a 5-stud Roblox dummy (Size 4-30, Speed 20-100).
Our units are ~1.8 studs, so every curated effect is scaled by ~0.2-0.36 at bake time.
**Colour/permissions.** Textures are plain `rbxassetid://` ids; they load in this place today. If the game is published
under another account, any pack texture that is not public would show blank: re-upload the ones used (the table at the
end lists exactly which).

How it was reviewed: every set was enumerated by script (emitter counts, textures, colour families, flipbook layouts,
sizes). The decal sprite sheets, the Auras, the Explosions and HitFX samples and a sample of the Kit were looked at in
Studio screenshots; the rest (AnimeVfx moves, SkillMeshes, the 1200 texture parts) is catalogued from data and names,
not eyeballed one by one. "Cost" = ParticleEmitter count (one `:Emit` batch per emitter).

## `ParticleSamples` (Model, 941 instances, 281 emitters)

Path: `ServerStorage.VfxDump.ParticleSamples.<child>`.

### Loose Parts with one Decal (33): the pack's sprite sheets
Each is a 5x5 black Part carrying a Decal; the Decal's texture is a sprite sheet or a single sprite, white on alpha
(tint with the emitter `Color`). **These are the reusable textures** (use them in a ParticleEmitter `Texture` with the
layout shown; `Vfx/Manifest.luau` + `Flipbook.luau` can take one by adding its id to `Vfx/Assets.luau`, or use `Fx`).

| Part name | Texture id | Looks like | Use here |
|---|---|---|---|
| fire flipbook 2 | 11534281007 | 4x4 flame puffs growing then fading | torch/brazier, burning structure, enraged |
| fire flipbook 3 | 12996605668 | 4x4 flames with swirls | explosion fire, Emberfall |
| fire flipbook | 11509655546 | 8x8, orange, tiny early frames | fire burst (ours is `fire_burst`) |
| smoke flipbook | 11446801985 | 8x8 very faint puffs | too faint alone, add to dust |
| smoke flipbook 2 | 10034873151 | 8x8 soft blocky puffs | dust, building placement (use 8x8 OneShot) |
| smoke/fog | 5872447086 | one wispy smoke sprite | placement dust, soft smoke |
| lighting flipbook | 11515478646 | 4x4 lightning strokes | lightning strike / Stormcall |
| lightning explosion flipbook | 12390096354 | 8x8 electric burst | Stormcall impact |
| stravant's lightning | 10713705343 | 4x4 glyph-like bolts | spell glyphs, Rally |
| light ray / light rays / tiny light ray | 1053548563 / 1084975295 / 7886908733 | beams and a starburst of rays | spell casts, heal, banners |
| flare | 14684195806 | horizontal lens flare | spell casts, crit flash |
| star thing / spinny thing / spinny / vortex | 1084970835 / 917189380 / 1084969997 / 6700005265 | 4-point star, spiral, swirl | damage-number pop (star is used), portals |
| glow / glow 2 / burst / burst 2 | 4509687978 / 6673021984 / 6490035152 / 9573351641 | round glow, starburst | damage-number pop (burst is used), muzzle, heal |
| circle thing / offcenter circle / light ring | 10847253852 / 9918912100 / 8271495905 | rings, discs | shockwave on the ground, power rings |
| lightning ring, ring 2, ring 3 | 7150933366 / 7150932717 / 6900421398 | electric rings | Stormcall radius, shield |
| pentagon / octagon | 8099267640 / 8095997435 | magic circles | Overseer power telegraph |
| cresent / cresent 2 | 8096189152 / 8084911316 | crescent slashes | sword swing arcs |
| thing (x2) | 8133845150 / 346519018 | spiky splat, spiky drip | blood-less impact splat |

### `Auras` (5 Models on a dummy, 6 / 6 / 3 / 6 / 4 emitters, Rate 1.5-20, Grid4x4 flipbooks for fire/water)
Fire-Aura-01 (orange, ff5015) - **enraged** (curated: `AuraRage`); Water-Aura-01 (blue); RNG-Aura-01 (violet floor sigils),
RNG-Aura-02 (gold star + circle), RNG-Aura-03 (green light pillars) - **healing** (curated: `AuraHeal`). Emitters sit
on the dummy's head/torso/limbs, so they were merged onto one attachment set and scaled x0.36 for our units. Gold
(RNG-02) would suit a Rally/buff banner, violet (RNG-01) a curse.

### `Big` (5 Parts, 5 / 7 / 4 / 5 / 4 emitters)
Explosion-01 (fire flipbook, 4x4), Tornado-01 (wind spiral + impacts, r100 - heavy), Ball-01 (6.8-stud fire/ash sphere),
Lighting-01 (blue lightning impacts), Big-Crack-01 (red ground crack). Power-sized: Emberfall / Stormcall / a Strike
that lands. Not used yet (the existing `Vfx.playPower` flipbooks cover those).

### `Heads` (6 Parts), `Beams` (3), `vfx pack` (4)
Heads: Glowing-Eyes, Angry, Surprised x2, Confused, Flaming-Eyes (emoticon billboards, 1-2 emitters): possession
star / taunts if wanted. Beams: Waterfall-01, Wind-01, Lava-01 (continuous beams, r10-200: costly). vfx pack:
Explosion (20 emitters), Part (3, black/white line slashes, r100), Projectile (Smoke Grid8x8 r100 life 2 + Grid4x4),
f (18 emitters).

### `Anime` (Model, 36 effect Parts, 71 emitters) - the best small one-shots
Charge-01(3), Blood-01/02/Blood-Punch-01, Smoke-01(1) x2, Slashes-01(3), Slash-01, Slash-Impact-01(3), Shiny-01(2),
Lighting-01/02/03, ForceField-01 / -Break-01(4), Shield-01 / Shield-Break-01(3), Water-01/02, Fire-01/02/03,
Fire-Slash-01, Wind-01/02, Crack-01, Shoot-01, Punch-01/02/03 (1 emitter each: best candidates for unit hits),
Portal-01 / Portal-Enter-01(5), Stars-01, Splash-01, Realistic-Explosion-01(2), Flamethrower-01. Not looked at one by one;
Punch-0N, Slash-Impact-01, Shield-Break-01 and Realistic-Explosion-01 are the ones to try next for hits, blocks and
destruction.

### `Particle Storage` (35 empty Parts): nothing in them.

## `VFX PACK` (Model, 5934 instances, 262 emitters)
Path: `ServerStorage.VfxDump["VFX PACK"].<Kit|Textures|More Textures>`.

* **Kit** (261 Parts, 15 MeshParts, 3 Models, **262 emitters**): one-emitter "ParticlePart"s, 99 of them 4x4 flipbooks,
  7 8x8, 2 2x2. Colour families of the first emitter: 72 white (meant to be tinted), 19 blue, 8 orange, 6 red, 2 grey.
  Named groups: `Slash` (blue/orange/grey slashes, Grid4x4), `Flash` (orange/blue), `Smoke` (white/blue, r2), `Area`
  (ground discs, 3-10 emitters each, Grid4x4, life 0.6-1: **ring/shockwave on the ground**) plus ~250 unnamed
  `Part`s (rate 0.8-1.2, life 1, Grid4x4): each a different tintable shape flipbook. Sized close to unit scale
  (the pack's own Part is ~1.77 studs), so they need little or no scaling. Best bank for spell casts (light rays, flares) and shockwaves
  (the "Area" ones). **Not curated yet**: pick by index (`Kit:GetChildren()[n]`, e.g. 13/14/134-137 for Areas).
* **Textures** and **More Textures** (639 Parts each + 1 Model; the two are the same set twice): one white-on-alpha
  Decal per Part, 1.77 x 1.77 studs: ~110 `Slash` variants, Fog (Small fog 933102662, Fog cluster 2122546039,
  Big fog 528256032, Dense fog 1946917526), Glow 1525327413, Burst light 243728166, Even Shine 243728206, Spark
  243098098, Star sparkle 298984512, Small / Big 4 Pointed star 6707322206 / 244221535, Sharp Ring 2866648598,
  Big gradient circle 196969716, Wind swirl B 5726444189, Nebula 755925534, Bubble 6201773939, Leaf 6602413638,
  Comet 6479250779, Fireworks 6110499276, Lightingbolt 6479313834, Slash 4231233461 / 9344416903 / 917189380.
  These are single sprites: use them as ParticleEmitter textures (`Slash` for blade arcs, Fog for dust/smoke, Glow
  for flashes, Spark for debris glints).

## `AnimeVfx` (Folder, 99 children, 1504 instances, **754 emitters**)
Path: `ServerStorage.VfxDump.AnimeVfx.<n>`. Other game's ultimate attacks: huge and expensive, by emitter count
(first colour families in brackets). Not a fit for 1.8-stud units except as one-off **power/boss** effects:
Hollow purple (4, pink/purple), Black Hole x10 (10 each, black + one colour: blue, green, red, yellow, cyan, white),
the 156-emitter Model #8 (black/blue/green/purple/red) and 101-emitter #16, Yuta Moveset (51), Toji Moveset (29),
Itadori VFX (27), Flame vfx (13, orange/red), the beautiful fire (5, orange/yellow), Lava Particle (1), Waterfall (7,
blue), LightBeam (11, red), endless void (10), Stella ball (8, blue), Fireball / Sand Blast / Novice Blast (1-2),
plus about 30 one-emitter toys (Hearts, Sparkles, Bubbles, Slime, Acid, Water, Steam, Smoke, Sparks, ChaChing,
Tickets, Robux, Blood x3). Ideas: Overseer power set pieces (Emberfall <- Flame vfx / the beautiful fire; Stormcall <-
LightBeam is red, so use `lightning strike vfx` (0 emitters, mesh-based) or `Big/Lighting-01`).

## `HitFX` (Folder, 9 Parts, 37 emitters)
`ServerStorage.VfxDump.HitFX.<name>`: the unit-hit set. Each Part has Attachments (the effect "faces" +Z) with emitters
that carry `EmitCount` / `EmitDelay` attributes (play = `Emit(EmitCount)` after `EmitDelay`).

| Part | Emitters | Looks like | Game use |
|---|---|---|---|
| `HitFX` | 4 (Punch: Wind1, SlashSmoke 4x4, SmokeDark, flash `4`) | white wind streaks + smoke puff + 0.18 s flash | **light unit hit** (curated `HitLight`) |
| `Hit wind` | 8 (HeavyPunch: 2 half rings, crescent, flash; plus Punch) | rings + crescent + wind | **heavy hit** (curated `HitHeavy`) |
| `blackflashimpact` | 1 (size 17.9, life 0.12) | black-and-white screen flash | **crit / huge hit** (curated `HitCrit`) |
| `CraterDust` | 1 (Glow texture, size 4, life 2, 25) | round dust burst | dust: building placement, crumble (curated `Dust`) |
| `RootPart` | 5 (Waves, Smoke, Dust x2) fast radial | ground burst, big speed | shockwave on landing, charge |
| `RootFX` | 1 (flash, 7.5) | single flash | finisher flash |
| `Wind vfx` | 3 (AirCresents x2, Wind1) | air crescents, size 9-10 | whirlwind, spell cast |
| `elec` | 7 + PointLight (blue Lightning1-6, Detail) | arcing electricity, life 0.05 | Stormcall on a unit, shock |
| `ChargeFF` | 7 (size 13-45) | charge-up: crescents, light, smoke | spell charge (big) |

## `Explosions` (Folder, 8 children, 108 emitters)
`ServerStorage.VfxDump.Explosions.<name>`.

| Child | Emitters | Looks like | Game use |
|---|---|---|---|
| `Boom 1` (Model > Part > Attachment) | 6: sparks, smoke (dark, life 2.9), orange, glow, shockwave ring, glare; emitters have no EmitCount (Rate 2.5-100, ~Enabled-style) | classic fiery puff, ~5 stud radius | **small structure destruction** (curated `Boom`, EmitCounts set at bake) |
| `Boom 3` | same | same as Boom 1 | duplicate |
| `Boom 5`, `Boom 7` | same, sizes x3.1 (glow 31) | the same effect, 3x bigger | keep / statue: use `Boom` with `scale = 3` instead |
| `explosion (invis me)` | 6: whitespark, orangespark (tex 7216979807), fire, grey+black smoke, wind (names say "emit 50") | spark / smoke bank | sparks used for arrows (`HitArrow`), the rest for debris glints |
| `Explosion effect` | 1 (Grid8x8, size 25, life 1.5) | flipbook fireball (tex 15194500627) | big fireball |
| `explosion-effect1` | 1 (tex 971284039, size 10, light 0.85) | single orange glow | glint |
| `FinalExplosion` | **76 emitters**, sizes 30-260, one-frame textures | giant nuke | do NOT use in play (cost) |

## `SkillMeshes` (Folder, 186 children, 280 instances, 0 emitters)
`ServerStorage.VfxDump.SkillMeshes.<name>`: mesh-based effects (MeshParts with Decals, animated by tweening Size /
Transparency, none of the pooled-emitter kind). Groups by name (count): Shockwave (17+), Shock (15), Wave (11+), Circle
(7), Spiral (7), Sphere (6), Cylinder (6), Spike (3) / GroundSpikes / InvertedSpike, Explosion (4+), Tornado, Whirl(2),
Wind meshes (8), FancySlash(+Dark/Light) / FancyBall / FancySphere, Red/Blue Explosion, DecalShockwave,
GravityBallShockwave, CircleShockwave, InwardShockwave, Meshes/Beam, Meshes/EyeRing, `Thunder`, `FireBall`...,
plus ~27 unnamed `MeshPart`s. Use: **power impacts** (a Shockwave mesh scaled up while fading for Stormcall /
Emberfall landing), **ground spikes** for Stakes thorns, **slash arcs** for the swing. They need a small tween
player (Size + Transparency), which `Flipbook.ring` already approximates with a neon cylinder.

## Which set for which job (what is wired in)

| Game moment | Set / effect | Where |
|---|---|---|
| Unit hit (every HP drop) | HitFX: `HitLight`; share >= 18% MaxHP `HitHeavy`; >= 40% adds `HitCrit`; tinted with the attacker's team colour | `Vfx/Hits.luau` via `DamageText` |
| Arrow / bolt landing | `HitArrow` (Explosions sparks) + the existing `impact_spark` | `Controllers/Vfx.luau` -> `Hits.arrow` |
| Structure destroyed | shake 0.4 s, sink + tilt, debris chunks, `Dust` + `Boom` scaled to size | `Vfx/Destruction.luau` |
| Structure placed | `Dust` puff at the base + squash-and-stretch settle | `Vfx/Placement.luau` |
| Rally buff | `AuraRage` (Fire-Aura-01) | `UnitRenderer` -> `Fx.attach` |
| Healing (HP gained) | `AuraHeal` (RNG-Aura-03) | `UnitRenderer` -> `Fx.attach` |
| Arrow landing on a unit / structure | the arrow Part stays embedded 4-6 s then fades (max 8 per target, 200 total), follows the hit part | `Vfx/Stuck.luau` via `Controllers/Vfx` (`UnitRenderer.rigParts`) |
| Unit hit / death | `BloodDrops` (+ `BloodSplat`, `Smoke` on heavy hits and deaths); Gravemark bleeds ichor (dark red-black); scaled by root size | `Vfx/Hits.luau` (`Hits.hit`, `Hits.death`) |
| Structure hit | `Chips` in the structure's own colour; heavy hits add `Dust` + `Smoke`; the building wobbles ~0.2 s | `Vfx/Hits.luau`, `Vfx/Shake.luau` |
| Damage number pop | decals `burst` 6490035152, `star thing` 1084970835 as ImageLabels | `Controllers/DamageText.luau` |
| Spell casts (not wired) | Kit white flipbooks, `light ray(s)`, `flare`, `light ring` decals | catalogue only |
| Power impacts (not wired) | `Big/*`, SkillMeshes shockwaves, `Area` Kit parts | catalogue only |

## Curated set: `ReplicatedStorage.Assets.Vfx` (place-only, 12 templates, 36 emitters)

| Name | Source | Scale | Emitters | Notes |
|---|---|---|---|---|
| HitLight | HitFX.HitFX | 0.22 | 4 | white emitters tintable |
| HitHeavy | HitFX["Hit wind"] | 0.22 | 8 | rings + crescent |
| HitCrit | HitFX.blackflashimpact | 0.2 | 1 | 0.12 s flash |
| HitArrow | Explosions["explosion (invis me)"] sparks only | size 0.25, speed 0.07 | 2 | 4 sparks each |
| Dust | HitFX.CraterDust | 0.25 | 1 | 6 puffs, `count`/`scale` options |
| Boom | Explosions["Boom 1"] | 0.28, life x0.6 | 6 | scale up at runtime for big structures |
| BloodDrops | ParticleSamples.Anime["Blood-02"] | 1.6, speed 0.4, life x0.45 | 1 | Tint, gravity droplets; recoloured blood/ichor |
| BloodSplat | ParticleSamples.Anime["Blood-Punch-01"] | 0.45 | 2 | Tint, 4x4 splat flipbooks |
| Smoke | ParticleSamples.Anime["Smoke-01"] | 0.4, life x1.4 | 1 | Tint (grey puff, 3 per play) |
| Chips | ParticleSamples.Anime["Blood-02"] sprite recoloured stone | 1.6, spread 80 | 1 | Tint, stone colour of the hit structure |
| AuraRage | ParticleSamples.Auras["Fire-Aura-01"] | 0.36, Rate x0.5 | 6 | attached, LockedToPart |
| AuraHeal | ParticleSamples.Auras["RNG-Aura-03"] | 0.18, Rate x0.5 | 4 | attached |

Textures used by these (the ones to re-upload if the pack is not public): see `inspect` of the templates; all
come from the sets above (Punch wind 13172482223, SlashSmoke 12350056117, SmokeDark 10180479311, flash
11037301979, HeavyPunch rings 10316078099 / 13550153056, blackflash 13843291069, Glow 1525327413, Boom 1084987899 /
7451822955 / 7130084926 / 8120666025 / 8952335649, sparks 7216979807, Fire-Aura 16676455805, RNG-Aura-03
17087507236 / 17087733793, burst 6490035152, star 1084970835).
