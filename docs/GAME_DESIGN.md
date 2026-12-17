# Defend the Fort — Game Design

Working title. An original medieval lane-RTS for Roblox: side-view-style base and army
control, plus empire building (expansion, mining, walls, towers) on a wider map.
All names, units, art, maps and music are our own. Other games are genre inspiration only.

## Pillars

1. **Small base, deep upgrades.** Your fort is tiny. Its power comes from upgrading the bays inside it.
2. **Overseer or soldier.** You command from above as a giant overseer, or drop into any one unit and fight by hand.
3. **Fight for the middle.** The best resources sit mid-map, guarded by a third faction hostile to everyone.
4. **Build outward.** Walls, gates and towers let you hold ground you take.

## Factions

| | Side | Feel | Colors |
|---|---|---|---|
| **The Oathbound** | Honor | Disciplined, armored, holy magic | Blue / gold / steel |
| **The Gravemark** | Ruin | Swarming, cursed, blood and bone magic | Crimson / black / sickly green |
| **The Wildkin** | Neutral | Beasts and feral tribes guarding the middle. Hostile to both. Not playable. | Moss / bone / amber |

Factions are asymmetric: same roles, different stats and one twist each (see [UNITS.md](UNITS.md)).

## Match flow

1. **Loadout** (before the match): pick faction, and 3 overseer powers if unlocked.
2. **Open**: 2 miners, starting gold, a fort with garrison archers already on the walls.
3. **Economy**: miners gather Gold from nearby veins; Mana comes from Shrine prayer.
4. **Expand**: push to mid-map veins (richer, Wildkin-guarded), build outposts, wall them in.
5. **Win**: destroy the enemy Keep (the fort's core statue/banner).

Target match length: 8–15 minutes.

## The fort and its bays

The fort is a short walled yard with a row of **bays** (doorways in the back wall). Each bay is
one building. Click a bay to open its upgrade panel.

| Bay | Trains | Upgrades (3 tiers each) |
|---|---|---|
| **Mine Office** | Miner | Carry size, mining speed, miner HP |
| **Barracks** | Swordsman, Spearman | Damage, armor, shield wall ability |
| **Range** | Archer | Damage, range, fire arrows |
| **Shrine** | Mage, Healer | Spell power, mana income, new spells |
| **Colossus Pit** | Giant, Hurler | HP, damage, size tier |
| **Aerie** | Flyer | Speed, dive attack |
| **Keep** | — | Fort HP, garrison archer count, population cap, unlocks tier 2/3 of other bays |

Each bay visibly changes model per tier (banner, stonework, glow) so upgrades read at a glance.
The Keep upgrade is the late-game "upgrade the castle" step and gates tier 3.

**Anti-rush:** garrison archers on the fort wall deal 3× normal archer damage, cannot leave
the wall, and only target enemies inside fort range.

## Resources

| Resource | Source | Spent on |
|---|---|---|
| **Gold** | Veins. Home veins are small; mid-map veins give 2.5× per trip. | Units, structures, upgrades |
| **Mana** | Shrine workers (passive), mid-map Wellspring (capture point) | Mages, healers, flyers, overseer powers |
| **Population** | Keep tier | Unit cap |

## Map

One lane, wide enough to build on (not a single line). Left fort — home veins — contested
flank — **the Heart** (center, Wildkin camp + rich veins + Wellspring) — mirrored to the right fort.
Fog of war outside unit/structure vision.

## Structures (built by miners, anywhere on owned/visible ground)

| Structure | Purpose |
|---|---|
| **Wall segment** | Blocks ground units. Snaps end to end. |
| **Gate** | Wall piece allies pass through. Can be locked. |
| **Tower** | Hollow until powered. Slot one **tower power**: Arrow, Fire, Frost (slow), Ward (ally armor aura) |
| **Outpost** | Forward drop-off for miners and a rally point |
| **Auto-turret (Ballista)** | Unmanned, slow, high damage vs giants |

Walls + towers connect: a tower placed on a wall run extends its range along that run.

## Control modes

**Overseer (default).** You are a giant standing behind your fort, camera high over the lane.
Box-select, right-click move/attack, stance buttons (Hold / Advance / Fall back), control groups.

**Possess.** Double-click a unit (or press a key with one selected) to drop into it: third-person,
manual attacks, block. No stat bonus by default; a light bonus will come later as an equippable
passive (see Loadout). One unit at a time. Press again to return to overseer. The rest of the army keeps following its stance.

## Loadout: units, passives, actives

| Slot type | What it is | Paid with |
|---|---|---|
| **Units** | Which units your bays can train this match | Gold + Mana crystals |
| **Passives** | Always-on perks, e.g. *Hands-on* (light bonus to the unit you possess), faster miners | Free once equipped |
| **Actives** | Overseer powers, below | Mana crystals |

Gold and Mana both come from crystal nodes: miners walk out, mine, and carry the load home.

## Overseer powers

Unlocked by finishing the campaign, or freely available in private matches. Pick 3 pre-match.
Cost Mana, long cooldowns, ground-targeted, with a visible warning ring before impact.

| Power | Effect |
|---|---|
| **Stormcall** | A storm follows enemy units and strikes them one at a time |
| **Emberfall** | Fireball, medium area, leaves burning ground |
| **Ring of Arrows** | Arrows rain in a circle for 5 s |
| **Mend** | Heal allies in an area |
| **Bulwark** | Temporary stone wall anywhere in vision |
| **Quake** | Stuns ground units, damages structures |

Ranked: powers allowed only once both players own them (or a ranked rule-set disables them — decide after playtests).

## Modes and menu

```
Main Menu
├─ Campaign      12 missions, teaches units one by one, final missions vs Wildkin warlord
├─ Versus AI     Easy / Normal / Hard / Brutal, any faction
└─ Online
   ├─ Casual     1v1, 2v2
   ├─ Ranked     1v1, 2v2 — Elo rating, seasons, leaderboard
   └─ Private    Invite code, all powers unlocked, custom rules
```

2v2: two forts per side, shared lane, separate economies, shared vision.

## Progression

- **Campaign skill trees.** Every unit has its own skill tree, earned with campaign progress.
  Campaign-only power; online play uses the in-match bay upgrades so matches stay fair.
- **Skins.** Cosmetic only. Per-unit weapon/armor looks picked in an armory screen.

## UI direction

Aged-parchment panels with torn edges, a near-black header bar, one crimson accent for the
active tab or selected item, engraved serif capitals, thin ink dividers with a diamond bullet.
Menus (armory, character, skill tree) are full-screen parchment pages with tabs along the top;
the in-match HUD uses the same materials but stays at the screen edges. Details in
[UI_STYLE.md](UI_STYLE.md).

## Art direction

Blocky **R6** characters, flat colors, chunky readable silhouettes, low-poly props.
Units read by silhouette first (hat/helmet + weapon), faction by color second.
Overseer avatar is the player's own R6 avatar scaled up ~8× wearing a faction cloak.
