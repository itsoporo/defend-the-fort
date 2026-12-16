# Defend the Fort — Art & Modeling Reference

Target: Blender modelers building R6 miniature units, fort bays, and the lane map.
All designs below are **original** to *Defend the Fort*; reference sheets guide proportion, silhouette clarity, and detail density only.

---

## 1. Unit Proportions, Detail Budget & 12 px Readability

### R6 Miniature Proportions
Roblox R6 rigs are `5.0` studs tall (`Head = 1.0`, `Torso = 2.0`, `Legs = 2.0`, `Arm width = 1.0`). To preserve chunky miniature readability at overseer zoom:
- **Head-to-total-height ratio**: `~1 : 3.8` to `1 : 4.2` visually once headgear is attached (base R6 head is `1:5`; add `0.3`–`0.6` studs of helmet crest/hood/horns so the head + hat reads as `~25%` of total silhouette height).
- **Torso-to-limb width**: Keep R6 torso (`2.0 × 2.0 × 1.0` studs) broad; chestplates/tabards may pad torso width by `+0.15`–`+0.25` studs per side, while arms/legs remain clean faceted prisms (`6`–`8` radial segments for rounded tubes or beveled `4`-sided R6 blocks).
- **Rig pivot rule**: Keep mesh origins centered on R6 limb/torso/head attachment sockets (`Head`, `Torso`, `Left Arm`, `Right Arm`, `Left Leg`, `Right Leg`). Never weld weapons across two limbs.

### Detail Budget & Geometry Style
- **Triangle budget**: `150`–`450` tris per accessory or weapon; `< 1,500` tris total per unit (excluding base R6 parts).
- **Surface rule**: Faceted low-poly (`Flat` shading or `Auto Smooth` at `35°–45°` with crisp bevels). **Zero** micro-detail under `0.08` studs (no chainmail links, rivets, belt buckles, finger ridges, or thin leather straps).
- **Colour blocking (60 / 30 / 10 rule)**:
  - `60%` base material (steel `#9AA3AD`, dark iron `#26282E`, bone `#CFC6B4`, leather `#5E4632`).
  - `30%` faction cloth/armor accent (Oathbound royal blue `#2B5EA8`; Gravemark crimson `#9E1F24` or obsidian `#1C1B1F`).
  - `10%` high-contrast focal trim (Oathbound gold `#D9AD42`; Gravemark sickly green `#78C83C`).
  - Use flat solid colour palettes / vertex colours — no noisy photoreal textures.

### What Reads at ~12 px Tall (Phone Overseer Zoom)
At `12` px vertical height, `1` px equals `~0.42` studs. Anything thinner than `0.35` studs disappears or aliases:
1. **Headgear silhouette** must break the round/cubic head outline by `≥ 0.30` studs (horns, wide hood peak, plume, flat miner brim, boxy cage).
2. **Weapons** must be exaggerated: blades/spearheads `≥ 0.35` studs wide, bow limbs `≥ 0.25` studs thick and `≥ 3.2` studs tall, shields covering `≥ 60%` of torso height (`1.6–2.4` studs tall).
3. **Grayscale contrast**: Keep a `≥ 35%` luminance gap between the unit's upper silhouette (helmet/shoulders/weapon) and lower body/ground so units pass the grayscale test from `UNITS.md`.

---

## 2. Base "Bays" Visual Grammar (`GAME_DESIGN.md`)

Applying the doorway-row composition principles from reference image 4 (`7f8f3008-edf2-4d56-aab6-1590abbec858.png`) with original architecture:

- **Shared Wall Frame**: Set all bays side-by-side in a unified weathered stone fort wall (`#545961` / `#383A40`) with dark recesses (`#0D0C10`) inside every doorway so emerging units pop immediately.
- **Four Axes of Differentiation**:
  1. **Doorway Arch Shape**:
     - *Mine Office*: Timber-braced flat-lintel mine shaft (`2.5` studs wide).
     - *Barracks*: Heavy chamfered square-arch stone gate with iron-banded doors.
     - *Range*: Tall, narrow pointed lancet arch flanked by arrow-slit slits.
     - *Shrine*: Stepped/tiered mystical arch with carved side runestones.
     - *Colossus Pit*: Oversized brutalist lintel gate (`1.5×` wider & taller than infantry bays) sunken slightly with heavy chains.
     - *Aerie*: Elevated upper-wall open gable/roost arch with stone perch ledges.
     - *Keep*: Centerpiece double-pillared citadel gate taller than all bays, topped by the faction statue/banner.
  2. **Above-Doorway Emblem (`1.5–2×` doorway width)**: Bold, chunky sculptural relief centered on the pediment so it reads from high camera angles:
     - *Mine Office*: Crossed chunky pickaxe & glowing crystal cluster.
     - *Barracks*: Upright broadsword behind a heater shield (Oathbound) / jagged twin axes & spiked buckler (Gravemark).
     - *Range*: Drawn longbow & feathered arrow crest.
     - *Shrine*: Radiant sun-halo sigil (Oathbound) / cracked blood-moon & ritual horns (Gravemark).
     - *Colossus Pit*: Clenched armored gauntlet & boulder (Oathbound) / horned skull & chained mace (Gravemark).
     - *Aerie*: Spread angular wings crest.
     - *Keep*: Faction crown/obelisk + large fluttering cloth banner.
  3. **Colour Accent**: Keep `75%` of each bay neutral stone; apply unit-role colour to trim/banners (`#D9AD42` amber for Mine Office, faction primary on Barracks, `#4C96EB` / `#78C83C` crystal glow on Shrine).
  4. **Interior Glow & Tier Progression (`Tier 1 → 2 → 3`)**:
     - *Tier 1*: Plain stone surround, unlit doorway, small cloth pennant.
     - *Tier 2*: Flanking stone columns/buttresses added, warm torch/crystal point light inside doorway, metal-trimmed emblem.
     - *Tier 3*: Gilded/cursed-runed crown trim on arch, double banners, bright emissive doorway rim (`#FFE135` ore glow in Mine Office, `#5CA8FF` holy light or `#78C83C` blight glow in Shrine).

---

## 3. Prototype Unit Accessory List (8 Units from `UNITS.md`)

All designs use **Headgear + Weapon (+ Off-hand) + 1 Cloth Item**, original shapes, and `≥ 0.30` stud thickness for 12 px legibility.

### The Oathbound (`#2B5EA8` Blue / `#D9AD42` Gold / `#9AA3AD` Steel / `#E5E0D5` Ivory)

| Unit | Headgear | Weapon (+ Off-hand) | Cloth Item | Main Colours |
|---|---|---|---|---|
| **Delver** | Round domed miner's hard-cap with front lantern plate (`+0.35` stud brim) | Chunky two-headed iron **pickaxe** (right hand) + square ore **pack** (back) | Short blue waist **work apron** | Steel `#9AA3AD`, Blue `#2B5EA8`, Gold lantern `#E8C14A`, Leather pack `#6E4E34` |
| **Bladesworn** | Rounded sallet-pot **helm** with small gold fin crest | Broad chamfered **arming sword** (right) + medium **round heater buckler** (left) | Short blue **shoulder mantle** | Steel `#A6B0BA`, Blue `#2B5EA8`, Gold crest/rim `#D9AD42` |
| **Longbow** | Pointed deep **ranger hood** overhanging brow (`+0.4` stud peak) | Tall curved **longbow** (`~3.4` studs tall, thick `0.25` limbs) + back **quiver** | Long split **cloak** down back | Ivory/tan tunic `#D6CDB8`, Blue cloak `#2B5EA8`, Warm wood `#7A5230`, Gold fletching `#D9AD42` |
| **Bulwark** | Tall crested **tower-helm** with wide cheek guards & T-visor | Long **halberd/spear** (`~4.5` studs, thick leaf tip) + **tower shield** (`2.4` studs tall, gold cross boss) | Blue & gold **tabard** over legs | Steel `#9AA3AD`, Blue `#2B5EA8`, Gold shield rim `#D9AD42` |

### The Gravemark (`#9E1F24` Crimson / `#1C1B1F` Black / `#78C83C` Sickly Green / `#CFC6B4` Bone)

| Unit | Headgear | Weapon (+ Off-hand) | Cloth Item | Main Colours |
|---|---|---|---|---|
| **Thrall** | Tied ragged **cloth head-wrap** with crooked iron collar ring | Notched crude **mattock/pick** (right) + lashed wooden **ore basket** (back) | Tattered dark **loincloth** | Charcoal `#2B2A2E`, Bone `#CFC6B4`, Rusty iron `#5E4B45`, Green ore tint `#78C83C` |
| **Reaver** | Jagged **barbute/horned cap** with two stubby swept-back horns | Broad hooked **cleaver-blade** (right hand, `0.45` stud wide head) | Tattered crimson **waist sash** | Black iron `#1C1B1F`, Crimson `#9E1F24`, Bone horns `#CFC6B4`, Steel edge `#858A91` |
| **Bonebow** | Angular **ribbed bone-mask cowl** with glowing green eye slits | Jagged **recurve bone-bow** (`~3.0` studs, green-tipped arrow nocked) + **bone quiver** | Ragged **shoulder shroud** | Obsidian `#1C1B1F`, Bone `#CFC6B4`, Crimson shroud `#9E1F24`, Green tips `#78C83C` |
| **Dreadguard** | Heavy **box/cage helm** with vertical slit grate & angled shoulder spikes | Spiked **war-pike** (`~4.5` studs) + jagged **spiked kite shield** (`2.4` studs tall, green rune core) | Long torn crimson **war-skirt** | Black plate `#1C1B1F`, Crimson `#9E1F24`, Bone spikes `#CFC6B4`, Green rune `#78C83C` |

---

## 4. Notes on Reference Images 6 & 7

- **Image 6 (`4eff5374-32b6-424d-a676-d010f2a6d163.png`)**: Low-poly enemy units modeling sheet showing 9 dark/ruin unit archetypes in **Front, Left, and 3/4 Upward** orthographic views. Useful techniques to adopt:
  - Asymmetric silhouettes (single spiked pauldron, crooked cage helms, jagged hems) immediately separate Ruin units from symmetric Oathbound armor even in grayscale.
  - Oversized, high-contrast weapon silhouettes (cleavers, scythes, spiked clubs) and glowing accent nodes (green vials, red staff crystals) create instant focal reads.
- **Image 7 (`7528e7fc-d34e-4c3a-ba4f-698d874fd025.png`)**: This exact filename was **not present** in `C:\Users\Itsou\.t3\userdata\attachments\` during inspection. However, an additional modeling sheet present in that folder (`f78f63d5-4689-4fa2-a76f-efb3f4765c55.png`) provides a **Low-Poly Modular Cosmetics & Socket Sheet** demonstrating separated `Head`, `Back`, `Left Hand`, `Right Hand`, and `Body` attachment sockets plus modular crowns, winged helms, horns, hoods, axes, bows, maces, scythes, wings, and war banners — directly matching Roblox R6 modular `Accessory` assembly.
