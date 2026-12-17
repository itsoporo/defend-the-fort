# SFX manifest

Eleven sound effects model `eleven_text_to_sound_v3`, one call per row (`duration_seconds` as listed, `generations_count` 1, never retry). ~6 credits per 0.6 s. Free-tier output: PROTOTYPE, non-commercial licence; the prompts are kept here so everything can be regenerated after the owner upgrades. Flow: generate -> `curl` the media url into `assets/audio/<name>.mp3` -> `python tools/audio/upload.py assets/audio` -> `tools/studio/bake_audio.luau` (to write) turns manifest.json into `ReplicatedStorage.Assets.Audio` players -> hook the event in the client (Controllers/Audio.luau for world sounds, UI/Fx for UI).

| name | group | prompt | s | status |
|---|---|---|---|---|
| ui_click | UI | Short crisp UI button click, wooden and slightly metallic, medieval strategy game menu, dry | 0.6 | done: assets/audio/ui_click.mp3 (74809249631440) |
| ui_hover | UI | Very soft light tick, tiny wooden tap, subtle UI hover, dry | 0.3 | todo |
| ui_back | UI | Soft low wooden thud, UI cancel or back, short, dry | 0.4 | todo |
| ui_error | UI | Dull short buzz-thunk, denied action, game UI, not harsh | 0.5 | todo |
| ui_open | UI | Quick airy parchment whoosh, panel slides open, short | 0.5 | todo |
| ui_close | UI | Quick soft parchment swish, panel closes, short | 0.4 | todo |
| ui_buy | UI | Bright coin clink plus soft metallic tick, purchase confirmed | 0.6 | todo |
| ui_toggle | UI | Small crisp switch click, toggle on, wooden lever | 0.3 | todo |
| place_down | Build | Heavy wooden thump of a structure placed on dirt, short, with dust | 0.8 | todo |
| build_complete | Build | Short triumphant hammer strike then bright chime, building finished | 1.0 | todo |
| build_cancel | Build | Wood planks clattering down quickly, cancelled construction | 0.8 | todo |
| coin_deposit | Economy | Handful of gold coins dropped into a chest, cheerful | 0.8 | todo |
| mana_deposit | Economy | Glassy crystal shimmer chime, magical energy absorbed | 0.8 | todo |
| not_enough | Economy | Two soft low descending notes, cannot afford, gentle | 0.6 | todo |
| train_start | Units | Short anvil tap and leather creak, unit queued for training | 0.6 | todo |
| unit_ready | Units | Short bright horn note with sword and shield clink, unit trained | 1.2 | todo |
| sword_hit | Combat | Sharp sword slash hitting armour, punchy, short | 0.5 | todo |
| spear_hit | Combat | Dull spear thrust into shield, punchy, short | 0.5 | todo |
| arrow_fire | Combat | Bow string twang and arrow whoosh, short | 0.5 | todo |
| arrow_hit_flesh | Combat | Arrow thudding into a body, short, dull | 0.4 | todo |
| arrow_hit_wood | Combat | Arrow thunking into a wooden wall, short | 0.4 | todo |
| shield_block | Combat | Heavy clang of a sword against a metal shield, short | 0.5 | todo |
| giant_stomp | Combat | Deep earth-shaking giant footstep boom, short, rumble tail | 1.0 | todo |
| unit_die_a | Combat | Short soft grunt and body falling on grass, cartoon-safe, not gory | 0.7 | todo |
| unit_die_b | Combat | Quick fabric and armour clatter, soldier falls, not gory | 0.7 | todo |
| structure_hit | Combat | Heavy wooden crack, siege hit on a palisade | 0.6 | todo |
| structure_collapse | Combat | Big stone and timber building collapse, dust rumble | 1.8 | todo |
| tower_shoot | Combat | Sharp crossbow thwack from a tower, short | 0.4 | todo |
| spell_cast | Magic | Rising magical whoosh and sparkle, spell cast, short | 0.9 | todo |
| heal | Magic | Warm gentle chime sparkle, healing, soft | 0.9 | todo |
| zap | Magic | Crisp electric zap crackle, short | 0.5 | todo |
| fire_burst | Magic | Fiery whoomph burst, short | 0.8 | todo |
| rally_horn | Magic | Short bold war horn call, rally | 1.4 | todo |
| victory | Meta | Triumphant short brass fanfare, victory stinger | 2.5 | todo |
| defeat | Meta | Low sombre short horn, defeat stinger | 2.5 | todo |
| unlock | Meta | Magical rising whoosh then a glowing chime, new unit unlocked | 1.8 | todo |
| badge_pop | Meta | Bright sparkle pop with a tiny bell, achievement badge appears | 0.8 | todo |
| star_fill | Meta | Single glittering bell note rising, star earned | 0.6 | todo |
| boss_roar | Meta | Deep monstrous roar with echo, boss intro, not too scary for kids | 2.0 | todo |
| possess_in | Meta | Whoosh and soft heartbeat thump, taking control of a unit | 0.8 | todo |
| possess_out | Meta | Reverse whoosh releasing control, short | 0.6 | todo |
