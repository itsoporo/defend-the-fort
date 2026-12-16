# Defend the Fort — UI Style Guide (Luau / Procedural ScreenGui)

Target: Pure Luau `ScreenGui` construction using **zero image assets** (`Frame`, `UICorner`, `UIStroke`, `UIGradient`, `UIPadding`, `UIListLayout`, `UIGridLayout`, `UIAspectRatioConstraint`, `UISizeConstraint`, `TextLabel`, `TextButton`, `ViewportFrame`).
Visual tone: Dark forged bronze & slate-obsidian panels over a readable medieval battlefield, with crisp metallic borders and warm parchment typography.

---

## Parchment theme (current direction — overrides the palette below)

Menus (Armory, Character, Skill Tree) are full-screen aged parchment pages; in-match HUD stays at screen edges using the same ink, crimson, and paper materials. Built purely with `Frame`, `UICorner`, `UIStroke`, `UIGradient`, `TextLabel`, and `TextButton` (zero image assets).

### Hex Palette

| Token | Hex | Transparency | Usage |
|---|---|---|---|
| `ParchmentLight` | `#E2DACB` | `0.00` | Center paper highlight gradient stop |
| `ParchmentMid` | `#CFC4B0` | `0.00` | Base page fill & unselected card fill |
| `ParchmentShadow` | `#A89C86` | `0.00` | Paper edge vignette, creases & card shadows |
| `InkText` | `#1E1B18` | `0.00` | Titles, stat numbers, primary button text |
| `InkMuted` | `#5A5247` | `0.00` | Stat labels, descriptions, diamond bullets, inner strokes |
| `HeaderBlack` | `#1C1A19` | `0.00` | Top tab bar (`#242120` → `#141211`), HUD backing frame |
| `CrimsonAccent` | `#8B2323` | `0.00` | Active tab, selected card, crimson title (`#9E2B2B` → `#731B1B`) |
| `CrimsonHover` | `#A83232` | `0.00` | Hovered active tab or crimson CTA |
| `CrimsonPressed` | `#661717` | `0.00` | Pressed crimson tab/button |
| `GoldProgress` | `#D9B65B` | `0.00` | Level/upgrade/train bar (`#E6C875` → `#BA943B` on `#7A7368` track) |
| `DisabledGrey` | `#8E887E` | `0.15` | Locked/unaffordable fill (`#6E685F` text & stroke) |

### Aged Paper & Torn Edges (No Textures)

- **Paper gradient & vignette**: Base `Frame` (`#CFC4B0`) with vertical `UIGradient` (`Rotation = 90`: `0.00 #A89C86`, `0.14 #CFC4B0`, `0.50 #E2DACB`, `0.86 #CFC4B0`, `1.00 #A89C86`) plus an overlay `Frame` (`#5A5247`, `BackgroundTransparency = 0.88`, `UIGradient` `Rotation = 135` fading `0.45 → 0.95 → 0.45`) to darken corners.
- **Noise & crease substitutes**: Add `4`–`6` thin `Frame` streaks (`1`–`2` × `60`–`180` px, `#8C806C`, `BackgroundTransparency = 0.86`, `Rotation = -2` to `3`) and `8`–`12` small `Frame` flecks (`2×2` to `6×3` px, `#7A6E5C`, `BackgroundTransparency = 0.84`) near edges, framed by an inset `UIStroke` (`1` px, `#8C806C`, `Transparency = 0.55`).
- **Torn edge strip**: Along the header-to-page seam (or card edges), overlap `12`–`20` small `Frame` teeth (`18`–`34` × `4`–`8` px, `Rotation = -4` to `+4`, alternating `#CFC4B0`, `#DFD6C5`, `#B5A892`) over the `#1C1A19` edge, backed by a `1` px `#1C1A19` shadow strip (`Transparency = 0.72`, offset `+2` px Y).

### Component Recipes

- **Top tab bar**: Full-width `Frame`, `Height = 48` px (`40` px phone), `#1C1A19` (`UIGradient` `Rotation = 90`, `#242120` → `#141211`), centered `UIListLayout` (`Padding = 16` px), `#D6CFC2` inactive text (`17` px desktop / `13` px phone), flanked by `28×18` px `UICorner (0, 3)` shoulder-key pills (`#383330`, `1` px `#5A5247` stroke).
- **Active tab**: `TextButton` (`150×52` px desktop / `116×44` px phone, overlapping `4` px below bar), `#8B2323` (`UIGradient` `#9E2B2B` → `#731B1B`), `UIStroke (1 px, #C29B52, Transparency = 0.35)`, `#FAF6EE` serif caps, plus an `8×8` px `45°` diamond `Frame` (`#8B2323`, bottom `1` px `#FAF6EE` border) centered `4` px below the bottom edge.
- **Section header + dashed divider**: `Frame` (`Height = 22` px) with `7×7` px `45°` diamond `Frame` (`#5A5247`), `8` px gap, `#1E1B18` serif caps (`15` px / `12` px phone), `8` px gap, and a `1` px row of `6×1` px `#8C806C` (`Transparency = 0.35`) `Frame` dashes (`UIListLayout`, `Padding = 4` px).
- **Stat row**: `Frame` (`Height = 26` px, `BackgroundTransparency = 1`), optional `14×14` px `#5A5247` geometric glyph on left, `#4A433A` uppercase label (`14` px) left-aligned, `#1E1B18` value (`15` px) right-aligned (`12` / `13` px phone).
- **Square ability / unit button**: `64×64` px (`52×52` px phone) `TextButton` (`UIAspectRatioConstraint = 1`), `UICorner (0, 2)`, fill `#B5AA96` (`UIGradient` `#C2B7A3` → `#9E927E`), outer `UIStroke (2 px, #5A5247)` + `3` px inset `Frame` (`UIStroke 1 px, #EFE9DC, Transparency = 0.50`). Active/queued state uses `#8B2323` fill and `#C29B52` outer stroke.
- **Primary button**: `180×36` px (`144×34` px phone) `TextButton`, `UICorner (0, 4)`, `#DFD7C8` (`UIGradient` `#EAE3D5` → `#C7BCA8`), `UIStroke (1.5 px, #5A5247)`, centered `#1E1B18` serif caps (`15` px / `13` px phone), `4×4` px `45°` `#5A5247` diamond pips `6` px from left/right edges. Hover `#EAE3D5` + `#8B2323` stroke; Pressed `#C2B7A3`; Disabled `#8E887E`.
- **Progress bar**: `Height = 7` px (`12` px with overlaid text), track `#7A7368` (`Transparency = 0.25`, `UICorner (0, 1)`, `UIStroke 1 px, #5A5247, Transparency = 0.40`), fill `#D9B65B` (`UIGradient` `Rotation = 0`, `#E6C875` → `#BA943B`), optional right-aligned `#4A433A` rank label (`13` px) above.
- **Selected card**: `132×74` px (`104×62` px phone) `TextButton`, `UICorner (0, 2)`. Unselected: `#CFC4B0` (`#D8CEBC` → `#BDB19B`), `UIStroke (1.5 px, #8C806C)`. Selected: `#8B2323` (`#9E2B2B` → `#661717`), `UIStroke (2 px, #C29B52)`, `3` px inset `#EFE9DC` stroke (`Transparency = 0.65`), `#FAF6EE` label.

### Typography (Built-in Roblox Fonts)

Because Roblox `TextLabel` lacks native letter-spacing, fake spaced serif caps on short titles by inserting thin spaces (`\u{200A}` or single space) between uppercase characters in `Enum.Font.Antique` (e.g., `"A R M O R Y"`).

| Role | `Enum.Font` | Desktop | Phone | Style |
|---|---|---|---|---|
| **Hero / Unit Title** | `Antique` | `28` px | `20` px | Spaced `UPPERCASE`, `#1E1B18` (or `#8B2323`) |
| **Tab / Section Header** | `Antique` | `16`–`18` px | `13`–`15` px | `UPPERCASE`, `#FAF6EE` (tabs) / `#1E1B18` (sections) |
| **Stat Row & Primary CTA** | `Antique` | `14`–`15` px | `12`–`13` px | `UPPERCASE`, `#4A433A` label / `#1E1B18` value |
| **Body / Lore Copy** | `SourceSansSemibold` | `13`–`14` px | `11`–`12` px | `#5A5247`, `LineHeight = 1.15` |
| **HUD Timers & Costs** | `RobotoMono` | `13`–`15` px | `11`–`13` px | `#1E1B18` on parchment, `#FAF6EE` on `#1C1A19` |

### In-Match Edge HUD Readability

Confine parchment panels to screen edges (`Top ≤ 7%` H, `Bottom` dock `≤ 18%` H; bottom-center open on phone) with `BackgroundTransparency = 0.02`–`0.05`—never translucent—so bright 3D terrain and spell flashes cannot wash out text. Wrap every `#CFC4B0` parchment HUD card in a `2` px `#1C1A19` outer `UIStroke` (and a `#1C1A19` `0.08`-transparency tray strip behind bottom slots) to separate paper from snow or grass, keep resource readouts in `#FAF6EE` on `#1C1A19` top pills, and reserve `#8B2323` crimson exclusively for the active stance, selected card, and `Possess` button.

### Original Unit Visual Rule

All original R6 units use flat, matte near-black bodies (`#111114`, zero surface texture) so silhouettes pop cleanly over both light terrain and parchment portraits; faction identity and unit role read solely through `2`–`3` large, cleanly blocked pieces of gear (helmet/crest, shield, cape/pauldron, or oversized weapon) rendered in crisp faction colours, with an optional single bright glowing eye slit (`#F2F6FF` or faction tint) tucked inside the helmet shadow.

---

## 1. Colour Palette (Hex)

| Token | Hex | Transparency | Usage |
|---|---|---|---|
| `BgOverlay` | `#0B0908` | `0.35` | Full-screen modal backdrop dim |
| `HudTrayBg` | `#120E0B` | `0.10` | Bottom HUD dock & top resource strip base |
| `PanelFillTop` | `#241C16` | `0.06` | Panel `UIGradient` top stop (`Rotation = 90`) |
| `PanelFillBottom` | `#140F0B` | `0.06` | Panel `UIGradient` bottom stop |
| `SlotWellBg` | `#0F0B09` | `0.00` | Recessed item/unit slot & bar track background |
| `HeaderBandBg` | `#2B2118` | `0.00` | Panel title strip / active dark card |
| `BorderBronze` | `#8C6B42` | `0.00` | Primary panel & focused button `UIStroke` |
| `BorderDark` | `#3D2F22` | `0.00` | Secondary/inactive `UIStroke` & inset frame |
| `BorderHighlight` | `#D4AF63` | `0.00` | Active tab, selected unit, hover `UIStroke` |
| `AccentGold` | `#D8B25C` | `0.00` | Gold resource, active underlines, header rules |
| `AccentBronze` | `#A67C46` | `0.00` | Secondary trim, dividers, diamond pips |
| `TextPrimary` | `#F2E8D5` | `0.00` | Titles, unit names, primary values |
| `TextSecondary` | `#B8A890` | `0.00` | Descriptions, stat labels, inactive tabs |
| `TextMuted` | `#736656` | `0.00` | Disabled labels, empty slot markers |
| `HpRed` | `#C9382E` | `0.00` | Health bar fill (gradient `#DF4E42` → `#9E231B`) |
| `ManaBlue` | `#2F75C9` | `0.00` | Mana bar fill (gradient `#4C96EB` → `#1E5296`) |
| `ProgressGold` | `#D8A842` | `0.00` | Upgrade / train / XP bar fill |
| `CooldownTint` | `#090706` | `0.35` | Cooldown / queue wipe overlay on buttons |
| `DisabledFill` | `#1B1714` | `0.15` | Unaffordable / locked button background |
| `FactionOathbound` | `#3273D6` | `0.00` | Oathbound badges & indicators |
| `FactionGravemark` | `#B02828` | `0.00` | Gravemark badges & indicators |
| `FactionWildkin` | `#789444` | `0.00` | Neutral Wildkin minimap/warning markers |
| `RarityCommon` | `#5C574F` | `0.00` | Tier 1 / basic slot border |
| `RarityUncommon` | `#4E8A44` | `0.00` | Tier 2 / passive slot border |
| `RarityRare` | `#3B74B8` | `0.00` | Tier 3 / mana unit slot border |
| `RarityEpic` | `#8A45B5` | `0.00` | Siege / elite slot border |
| `RarityGold` | `#D4A942` | `0.00` | Keep / Overseer power slot border |

---

## 2. Panel & Chrome Recipes

### Standard Panel (`Frame`)
- **Fill**: `#241C16` (`BackgroundTransparency = 0.06`).
- **Gradient**: `UIGradient` with `Rotation = 90`, `ColorSequence` `#241C16` (0) → `#140F0B` (1).
- **Outer Border**: `UIStroke` (`Thickness = 2`, `Color = #8C6B42`, `ApplyStrokeMode = Border`).
- **Inner Bevel (optional for modals)**: Nested `Frame` (`Size = UDim2.fromScale(1, 1)`, `BackgroundTransparency = 1`) with `UIStroke` (`Thickness = 1`, `Color = #3D2F22`, `Transparency = 0.35`) and `UIPadding` `3` px inside the outer panel.
- **Corner Radius**: `UICorner` `CornerRadius = UDim.new(0, 4)` (sharp architectural corners; never > `6` px).
- **Inner Padding**: `UIPadding` `12` px all sides (`6` px on compact HUD sub-panels).

### Panel Header Treatment
- Top bar height `32`–`38` px (`HeaderBandBg` `#2B2118`, or transparent over top of panel).
- Title `TextLabel` centered or left-aligned (`#F2E8D5`, uppercase).
- Flanking decorative rule (for centered modal headers): two `1` px high `Frame` lines (`#A67C46` with `UIGradient` fading `Transparency` from `1` at outer edges to `0` at center) separated by a `6×6` px `Frame` (`Rotation = 45`, `#D8B25C`) directly below the title.

### Divider Treatment
- Horizontal divider: `Frame` `Size = UDim2.new(1, 0, 0, 1)`, `BackgroundColor3 = #8C6B42`, `BackgroundTransparency = 0.55`, `BorderSizePixel = 0`. Use `4`–`8` px spacing above/below.

---

## 3. Component Recipes

### Action / Train Button (`TextButton`)
Base: `UICorner (0, 3)`, `UIStroke (Thickness = 1.5)`, `UIGradient (Rotation = 90)`.

| State | Fill Gradient (`Top` → `Bottom`) | `UIStroke` | Text Colour | Extra |
|---|---|---|---|---|
| **Normal** | `#3A2B1E` → `#221811` | `1.5` px `#8C6B42` | `#F2E8D5` | Primary CTA uses `#9E7640` → `#5E4221` with `#D4AF63` stroke |
| **Hover** | `#4D3927` → `#2E2016` | `2.0` px `#D4AF63` | `#FFF9EC` | Brighten stroke & top gradient stop |
| **Pressed** | `#1C140E` → `#291D14` | `1.5` px `#A67C46` | `#D8B25C` | Invert gradient (darker top) for inset feel |
| **Disabled** | `#1B1714` → `#14110F` | `1.0` px `#3D2F22` | `#736656` | `BackgroundTransparency = 0.15`; cost label turns `#C9382E` if unaffordable |
| **On Cooldown** | `#221811` → `#140F0B` | `1.5` px `#4D3D2D` | `#B8A890` | Child wipe `Frame` (`#090706`, `Transparency = 0.35`, `AnchorPoint = (0, 1)`, `Position = (0, 1)`) shrinks `Size.Y.Scale` `1→0`; centered bold timer `TextLabel` (`14`–`16` px) |

### Unit / Item Slot (`Frame` / `TextButton`)
- Square via `UIAspectRatioConstraint` (`AspectRatio = 1`).
- Fill `#0F0B09`, `UICorner (0, 3)`, `UIStroke` `2` px (`Rarity*` or `#8C6B42` when active, `#3D2F22` when empty).
- **Top-right badge**: `18×16` px pill (`#140F0B`, `1` px `#8C6B42` stroke) showing queue count (`x2`) or tier (`T2`).
- **Bottom-right hotkey badge**: `16×16` px square (`#0B0908` at `0.15` transparency, `1` px `#5C462D` stroke), `#F2E8D5` `11` px bold digit (`1`–`9`).
- **Bottom-left cost chip**: compact `#0B0908` (`0.2` transparency) pill with gold (`#D8B25C`) / mana (`#4C96EB`) numbers.
- **Cancel `×` corner** (only when queued): `16×16` px top-right `#9E231B` button with `×` in `#F2E8D5`.

### Tab Strip (`Frame` + `TextButton`s)
- Horizontal `UIListLayout` (`FillDirection = Horizontal`, `Padding = 4`–`8` px).
- **Inactive tab**: `BackgroundTransparency = 1` (or `#18120E` at `0.25`), no bottom bar, text `#B8A890`.
- **Hover tab**: text `#F2E8D5`, `1` px `#8C6B42` bottom bar at `0.5` transparency.
- **Active tab**: fill `#2B2118` (or faction/crimson accent `#7A201C` for major menu tabs), text `#FFF9EC`, bottom `2` px `Frame` in `#D8B25C`, plus optional `6×6` px `45°` rotated `#D8B25C` diamond centered on the bottom edge.

### Progress / Stat Bar (`Frame`)
- Track: `Height = 6`–`10` px (`14` px if overlaid with text), `#0F0B09` fill, `UICorner (0, 2)`, `UIStroke (1 px, #3D2F22)`.
- Fill bar: `Size = UDim2.fromScale(pct, 1)`, `UICorner (0, 2)`, horizontal `UIGradient` (`Rotation = 0`):
  - **HP**: `#9E231B` (0) → `#DF4E42` (1).
  - **Mana**: `#1E5296` (0) → `#4C96EB` (1).
  - **Upgrade / Train**: `#9C7228` (0) → `#E8C168` (1).
- Numeric readout (`120 / 350`) sits either right-aligned above the track (`11` px `#B8A890`) or centered over a `14` px bar with `TextStrokeTransparency = 0.2`.

---

## 4. Typography (Built-in Roblox `Enum.Font`)

| Role | `Enum.Font` | Desktop Size | Phone Size | Case & Treatment |
|---|---|---|---|---|
| **Screen / Modal Title** | `Enum.Font.Antique` | `24`–`28` px | `18`–`20` px | `UPPERCASE`, `#F2E8D5`, `TextStrokeTransparency = 0.3` (`#0B0908`) |
| **Panel Header / Tab** | `Enum.Font.Antique` | `16`–`18` px | `13`–`15` px | `UPPERCASE`, `#F2E8D5` |
| **Body / Tooltip Copy** | `Enum.Font.SourceSansSemibold` (or `GothamMedium`) | `14`–`15` px | `12`–`13` px | Sentence case, `#B8A890`, `LineHeight = 1.15` |
| **Button Label** | `Enum.Font.SourceSansBold` (or `GothamBold`) | `14`–`16` px | `12`–`14` px | `UPPERCASE`, `#F2E8D5` |
| **HUD Numbers / Timers / Hotkeys** | `Enum.Font.RobotoMono` | `12`–`16` px | `11`–`14` px | Tabular digits (`125`, `0:42`), `TextStrokeTransparency = 0.25` |

---

## 5. HUD Layout (Desktop vs. Phone Landscape)

### Desktop / PC (`16:9`, 1920×1080 reference)
All percentages are screen `Scale` (`UDim2.fromScale`):

| Region | Anchor & Position | Size (`W × H`) | Contents |
|---|---|---|---|
| **Top-Left Match Pill** | `(0, 0)` at `(0.01, 0.015)` | `0.18 × 0.055` | Match clock (`04:12`), Fort HP bar, Mode/Menu button |
| **Top-Right Resources** | `(1, 0)` at `(0.99, 0.015)` | `0.28 × 0.06` | 3 dark pills (`Gold`, `Mana`, `Pop 14/30`) + 2–3 compact status/bounty chips directly below (`Y = 0.085`) |
| **Bottom Dock Container** | `(0.5, 1)` at `(0.5, 1.0)` | `1.00 × 0.19` | `#120E0B` tray (`0.08` alpha), `2` px top `#8C6B42` border |
| ↳ **Unit Train Grid (Left)** | `(0, 0.5)` inside dock at `(0.008, 0.5)` | `0.34 × 0.90` | `5 cols × 2 rows` square unit train slots (9 units + 1 Bay Upgrade shortcut), hotkeys `1`–`9`, cost & queue wipe |
| ↳ **Minimap + Stance Strip (Center)** | `(0.5, 0.5)` inside dock at `(0.50, 0.5)` | `0.30 × 0.90` | **Top 60%**: wide horizontal lane minimap (`#181512` terrain, `#0A090B` at `0.55` alpha fog-of-war, `4×4` px unit dots, white camera box). **Bottom 40%**: Miner Recall toggle, 3 Stance buttons (`Hold` / `Advance` / `Fall Back`), Miner & Army counts |
| ↳ **Portrait + Command Grid (Right)** | `(1, 0.5)` inside dock at `(0.992, 0.5)` | `0.34 × 0.90` | **Left 34%** (`~11.5%` screen W): Selected unit/Keep square portrait (`ViewportFrame` + HP/Mana bars + `Possess [F]` chip). **Right 64%** (`~22%` screen W): `4 cols × 2 rows` buttons (Attack-Move, Stop, Garrison, Bay Upgrade, + 3 Overseer Powers) |

### Phone Landscape Adaptation (`19.5:9` / `16:9` small viewport)
- Enable `ScreenGui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.FullscreenExtension`; keep `4%` horizontal safe margin (`X = 0.04` to `0.96`) on notched edges.
- Enforce `UISizeConstraint.MinSize = Vector2.new(44, 44)` on **every** interactive button (`48×48` px preferred for powers/stances).
- **Clear the bottom-center** so the player sees the lane and can tap-drag units without hitting HUD chrome:
  1. **Top-Left (`0.04, 0.02`, `0.24 × 0.13`)**: **Minimap** moves from bottom-center to top-left (tap to jump camera).
  2. **Top-Center (`0.50, 0.02`, `0.28 × 0.07`)**: Compact **Resources** (`Gold`, `Mana`, `Pop`) + Match timer.
  3. **Top-Right (`0.96, 0.02`, `0.18 × 0.07`)**: **Fort HP** mini-bar + **Menu/Settings** button (`44×44` px).
  4. **Bottom-Left Thumb Cluster (`0.04, 0.97`, `0.38 × 0.25`)**: `4 cols × 2 rows` (or horizontally scrollable single row of `48×48` px) **Unit Train buttons**; hotkeys hidden on touch devices (`UserInputService.TouchEnabled`).
  5. **Bottom-Right Thumb Cluster (`0.96, 0.97`, `0.34 × 0.28`)**: **2×3 Command & Power pad** (`Hold`, `Advance`, `Fall Back`, plus `3` Overseer Powers at `48×48` px each) + prominent **`Possess`** toggle (`52×44` px) when a unit is selected.
  6. **Selected Unit Pill (`0.50, 0.97`, `0.22 × 0.11`)**: Compact low-profile card showing only unit name + HP bar (leaves `>75%` of center vertical height unobstructed).

---

## 6. Five Readability Rules Over a Bright 3D Battlefield

1. **DO keep panel transparency ≤ `0.12` (`BackgroundTransparency = 0.06–0.12`); DON'T use glassy `0.4+` fills.** Bright snow, gold crystals, and spell flashes wash out translucent panels; near-opaque `#140F0B` guarantees consistent contrast.
2. **DO pair every `UIStroke` with a dark inner fill or text outline (`TextStrokeTransparency ≤ 0.3`); DON'T place bare gold or white text directly on the 3D viewport.** Even top-screen resource readouts must sit inside a `#120E0B` pill with a `1.5` px `#8C6B42` border.
3. **DO encode state in BOTH colour and geometry (fill + border thickness + label/icon); DON'T rely on colour shifts alone.** Cooldowns need a dark shrinking wipe + numeric seconds; active tabs need a `2` px bottom bar + diamond pip; unaffordable buttons need dimmed fill + red cost text.
4. **DO separate text colour contrast from faction hue (`#F2E8D5` ivory on `#140F0B` dark brown); DON'T render body text in saturated faction blue (`#3273D6`) or red (`#B02828`).** Reserve faction hues for small badges, bars, and `UIStroke` accents.
5. **DO clamp HUD height to ≤ `20%` on desktop and keep bottom-center open on mobile; DON'T float tall modal windows over the lane during live combat.** Pause/bay-upgrade drawers should anchor to one side (`≤34%` width) or dim the background (`#0B0908` at `0.35`) when opened.
