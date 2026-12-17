# Defend the Fort — UI Style (as shipped)

The in-match HUD is **baked instances**: `tools/studio/bake_hud.luau` builds `StarterGui.Hud` (and `bake_possession.luau`
builds `StarterGui.Possession`); the client (`Controllers/Hud`, `UI/*`) only finds children by name and sets properties.
Never `Instance.new` UI at runtime; pooled clones of baked `Hud.Templates` are fine. Code that reads a newly baked child
must `FindFirstChild` + nil-guard it so the game still runs before the place is rebaked.

## Look

- **Dark slate panels with gold 9-slice art** (`assets/ui/manifest.json`, mirrored in bake_hud `IMG`): `card` / `panel`
  frames, `button` / `button_hover` / `button_active` / `button_disabled` for buttons, `bar` + `bar_fill` for bars.
  Panels are near-opaque so bright terrain and spell flashes never wash out text.
- **Type**: titles and captions in serif `Enum.Font.Antique` (short titles letter-spaced with `Theme.spaced`, "V I C T O R Y");
  every number (costs, clock, counts, HP) in bold **RobotoMono**.
- **Palette** (`UI/Theme.luau` `Theme.Color`, mirrored by bake_hud `T`):

| Token | RGB | Use |
|---|---|---|
| `Title` | 255, 226, 160 | warm gold: titles, active labels, selected / active state |
| `Body` | 232, 228, 218 | body text, numbers |
| `Secondary` | 160, 166, 180 | captions, disabled labels |
| `Gold` / `Mana` | 255, 214, 110 / 120, 180, 255 | gold and mana costs and gains |
| `Bad` | 255, 110, 100 | errors, unaffordable costs |
| `Hp` | 214, 72, 62 | health bars |
| `Team[1..3]` | blue / red / amber | team markers, rings, minimap |

- **Colour rule**: gold means *active / selected / yours to act on* (the active stance, the Defend disc while Defend is
  the stance, the open tab). **Red is reserved for enemies and danger** (enemy plates, attack orders, errors, damage).
- Button states go through `Theme.setState(button, "Normal" | "Active" | "Disabled")`: plain buttons swap their 9-slice
  image; slots (`Kind = "Slot"`) keep one image and dim, showing `ActiveFrame` when active. Disabled controls stay
  clickable so their tooltip can say why (in red, first line).
- Icons are pictures (`icon_unit_<TypeId>`, `icon_structure_<TypeId>`, `icon_action_<Name>`); a caption shows until one lands.

## Scale

Everything is laid out in **1080p design pixels** on a 12 px grid. `MainFrame.Scale` (`Theme.scale`) grows or shrinks the
whole HUD as one piece: 1.2 (`Theme.Size`) at 1920x1080, never below 2/3 on touch (a 66 px design button stays a 44 px
target). Hotkey tabs (`Key`) hide on touch.

## Layout (desktop; `Hud.applyLayout` re-places it for the real screen)

- **Top centre**: the top bar (gold, mana, pop, both Statues, clock, idle-miners button), then the **Heart row** under it
  (ring + "Unclaimed" / "You claiming 62%" / "Held by you  +bonus"), then the **stance row**, then hints and toasts.
- **Stance row**: the round **Defend** disc (92 px) in the middle. Wings are **112 x 80 px** and tuck **14 px** behind
  the disc / their neighbour: left of it *Retreat*, *Fall back*, *Miners*; right of it *Center*, *Advance*. Captions stay
  one or two short words so no caption touches its neighbour. *Select all* stands just right of the bottom dock.
  bake_hud (Studio placement) and `applyLayout` (constants `DISC`, `WING_W`, `WING_H`, `TUCK`) must agree.
- **Stance wheel** (`UI/StanceWheel`, baked as `MainFrame.StanceWheel`): hold **V** (`Keys.StanceWheel`) or the middle
  mouse button and the six army commands open around the pointer (clamped on screen), clockwise from the top: Defend,
  Center, Advance, Retreat, Fall back, Miners home. 84 px round discs on a 230 px ring, same slate gradient + gold stroke
  as the Defend disc; the active stance is gold; the centre disc (`Hub.Title`) names the pointed command. Point and let go
  to send it; let go within 40 px of the centre, Q or right click cancels. Fades / scales in and out over 0.15 s Quart Out,
  the pointed disc swells (1.18) in 0.12 s. Never while possessing, placing / casting, spectating or after the match ends;
  while open, Controllers/Input and the HUD ignore input (`StanceWheel.busy()`). The stance row stays as it is.
- **Bottom left**: control groups (with the Fighters-only toggle), the CONTROLS pill with the training queue beside it.
  The controls card is closed at match start; the CONTROLS pill and the help key open it.
- **Bottom centre**: the dock (Z / X / C tabs); the open panel stands on it as wide as the middle of the screen.
- **Bottom right**: the minimap, with the selection / info / crystal / yard panel standing on it (one at a time).
- **Idle miners** button only shows while at least one miner is idle (badge with the count, beating).
- **Possessing a unit** (team `PossessedId` set): the stance row, Select all and groups hide and the side panels slide off
  the right edge, so the possession panel never collides with them; all of it returns on release.
- **Compact** (phones, narrow windows): the minimap goes top right with the side panel under it, the top bar slides left,
  the dock and groups shrink to fit.

## Motion (`UI/Fx.luau`)

All motion is event-driven tweens on baked children (`Pop` / `Open` / `Scale` UIScales, `Hover`, `Flash`, `ShineClip`);
nothing runs per frame.

- **Panels and slides** land heavy: **Quart Out, 0.18-0.24 s** (`Fx.open`, `Fx.slide`, billboard menus, the possession
  panel). Close is Quad In, 0.16 s. No Back-easing bounce on panels.
- **Button presses** keep a small squash (0.94, 0.06 s) and a slight Back overshoot on release / hover (1.05).
- **`Fx.stamp`**: a choice took effect (the army's stance changed): 1.15 -> 1 on the control's `Pop` / `Scale` with a
  `Flash` burst; skipped safely when the control has neither.
- `Fx.pulse` + `Fx.flash` = just became affordable / ready; `Fx.shine` sweeps affordable slots; `Fx.shake` = "no";
  `Fx.beat` = a looping heartbeat (idle-miner badge); `Fx.delta` floats "+N" / "-N" over a resource.

## Readability rules

1. Panels stay near-opaque; never put bare gold or white text straight on the 3D view.
2. Encode state in two ways (art + colour, wipe + seconds, dim + red cost), never colour alone.
3. Body text is `Body` / `Secondary`, never saturated team colours; team hues are for markers, rings and strokes.
4. Keep the middle of the screen clear during combat: the open panel closes on Q, right click or a click outside.
