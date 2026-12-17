# Units

All units are R6 rigs with accessories and a weapon. Numbers are starting points for
playtesting, not final balance. Cost is Gold / Mana. Pop = population.

## Roles (shared by both playable factions)

| Role | Job | Counters | Countered by |
|---|---|---|---|
| Miner | Gathers, builds structures | — | Everything |
| Sword | Cheap fast melee | Archers, miners | Spear, giants |
| Archer | Ranged DPS | Flyers, mages | Sword, shields |
| Spear | Shielded tank, anti-cavalry line | Sword, arrows (frontal) | Mages, flanks |
| Mage | Area damage / control | Clumps, spear lines | Archers, flyers |
| Healer | Heals, cleanses | — | Burst, flyers |
| Giant | Siege melee | Walls, towers | Massed archers, ballista |
| Hurler | Siege ranged | Structures, clumps | Flyers, fast melee |
| Flyer | Ignores walls, harasses backline | Miners, healers, hurlers | Archers, arrow towers |

## The Oathbound (Honor)

| Unit | Bay | Cost | Pop | HP | Dmg | Twist |
|---|---|---|---|---|---|---|
| **Delver** | Mine Office | 150 / 0 | 1 | 100 | 5 | Builds 20% faster |
| **Bladesworn** | Barracks | 125 / 0 | 1 | 120 | 15 | Sprint burst on command |
| **Longbow** | Range | 300 / 0 | 1 | 80 | 12 | Longest range in game |
| **Bulwark** | Barracks | 450 / 50 | 2 | 350 | 20 | Shield wall: frontal arrows blocked while holding |
| **Lumen** | Shrine | 400 / 400 | 3 | 110 | 35 area | Blinding flash stuns briefly |
| **Mender** | Shrine | 300 / 300 | 2 | 90 | — | Chain heal, cures poison |
| **Warden Colossus** | Colossus Pit | 1500 / 0 | 6 | 2200 | 90 | Stomp knocks back |
| **Trebuchant** | Colossus Pit | 1200 / 300 | 5 | 1400 | 70 area | Throws boulders; slow turn rate |
| **Seraph** | Aerie | 600 / 400 | 3 | 220 | 30 | Dive attack; brief shield after diving |

## The Gravemark (Ruin)

| Unit | Bay | Cost | Pop | HP | Dmg | Twist |
|---|---|---|---|---|---|---|
| **Thrall** | Mine Office | 125 / 0 | 1 | 80 | 5 | Cheaper, weaker; mines slightly faster |
| **Reaver** | Barracks | 100 / 0 | 1 | 90 | 14 | Two spawn per purchase at tier 3 |
| **Bonebow** | Range | 275 / 0 | 1 | 70 | 11 | Arrows apply poison stack |
| **Dreadguard** | Barracks | 450 / 50 | 2 | 320 | 24 | Reflects 15% melee damage |
| **Hexer** | Shrine | 400 / 400 | 3 | 100 | 30 area | Curse: targets take +20% damage |
| **Leech** | Shrine | 300 / 300 | 2 | 90 | 8 | Heals allies by draining enemies |
| **Gravelord** | Colossus Pit | 1500 / 0 | 6 | 2000 | 100 | Gains HP per kill |
| **Corpse Flinger** | Colossus Pit | 1200 / 300 | 5 | 1300 | 65 area | Impact leaves poison pool |
| **Harrow** | Aerie | 550 / 400 | 3 | 180 | 34 | Faster, frailer; screech slows |

## The Wildkin (neutral, AI only)

Two **Dens** guard the Heart's rich gold veins (the centre's Wellspring stays open), one Old Tusk,
two Gnashers and a Thornslinger each (`Config.Game.Wildkin`). They hold their den, attack the
nearest non-Wildkin unit or structure in reach (or whoever hits them), walk home and heal fully if
dragged more than 26 studs out, and a cleared den comes back 90 s later, once nobody stands at it
(building there keeps it down). Every kill pays its bounty in gold to the killer's side.
Look: moss torsos, bark arms, bone or amber heads, bone gear; amber team ring.

| Unit | Role | HP | Dmg | Bounty |
|---|---|---|---|---|
| **Gnasher** | Fast melee biter | 85 | 7 / 0.8 s | 25 |
| **Thornslinger** | Short-range thrower (16) | 65 | 7 / 1.4 s | 30 |
| **Old Tusk** | Den boss, 1.5x size, 3x damage to structures | 600 | 20 / 1.6 s | 120 |

## Fort garrison

**Garrison Archer** — spawned by the Keep, bound to the fort wall, 3× Longbow/Bonebow damage,
same range, cannot be possessed or moved. Count scales with Keep tier (2 / 4 / 6):
**Keep** -> **Bastion** (500 gold + 100 mana, 40 s; pop 30, 4200 HP, two corner towers) ->
**Citadel** (1000 + 300, 60 s; pop 40, 5500 HP, four towers). Bulwark, Dreadguard and the Shrine
casters need the Bastion (`tier = 2` in `Config.Units`).

## Visual checklist per unit

Head piece + weapon + one faction-color cloth item. Must be identifiable at overseer zoom
(roughly 12 px tall on a phone) in grayscale.

## V3 roster additions (what the game ships)

Rosters are `Config.Units.Roster` (8 units per faction). Numbers in `Config.Units`; the older Colossus Pit / Aerie lines above are superseded by these.

| Unit | Faction | Role | Cost | Pop | HP | Dmg | Notes |
|---|---|---|---|---|---|---|---|
| **Angel** | Oathbound | Flyer | 400 / 150 | 2 | 160 | 12 smite (2.5 splash, range 22) | Hovers 5 studs, ignores walls, only ranged units / arrows hit it. Passive Benediction heals allies (3 HP / 4 s within 9). Keep tier 2. |
| **Demon** | Gravemark | Flyer | 375 / 150 | 2 | 150 | 16 fire bolt (3 splash, range 22) | Same flight rules. Passive Dark Wings (+10% speed). Keep tier 2. |
| **Colossus** | Oathbound | Giant | 900 / 250 | 5 | 1400 | 45 splash 4 studs, x3 vs structures | Scale 2.2, slow. Needs the *Giant's Rite* (Armory, Citadel). |
| **Gravelord** | Gravemark | Giant | 850 / 250 | 5 | 1350 | 48 splash 4 studs, x3 vs structures | Same unlock. Passive Grave Spikes (reflects 10% melee). |

Miners now carry a small blade (6 damage) and fight back only when cornered (see CONTRACTS "V3 additions"). The **Barracks** (Building panel,
300 gold, one per team) trains the infantry (Bladesworn / Reaver, Bulwark / Dreadguard) as a second queue closer to the front.
