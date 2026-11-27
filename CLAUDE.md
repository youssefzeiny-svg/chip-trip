# Online 3D multiplayer poker — project brief

This file is read automatically at the start of every Claude Code session.
It carries over the design decisions, conventions and roadmap from the chat
sessions where this project was built. Keep it updated as things change.

## What this is

An online 3D multiplayer No-Limit Texas Hold'em game in Godot 4.7, inspired by
Prominence Poker. Play money, casual tables with different blinds, four themed
venues.

**End goal: a website.** Anyone with the link can open it in a browser, log
in, and play with anyone else, any day. So: one always-on hosted server, the
client exported for the web, and nothing in the client that only works on a
desktop. Decide things with that in mind.

**In scope:** Hold'em casual play only. Multiple tables with different blinds.
**Out of scope:** AI opponents, tournaments, story mode, real money.

Owner: Salma. Mac (Apple M1), Godot 4.7, Forward+ renderer.
Project folder: `~/Desktop/chip trip/poker_godot`

## Conventions (follow these)

- GDScript, **tab indentation** (Godot rejects spaces).
- Avoid `:=` when the right-hand side is a Variant (dictionary lookup, array
  index, untyped object). Write the type: `var x: Vector3 = ...`. This has
  bitten us repeatedly.
- `preload()` scripts into a const instead of relying on `class_name`.
- Never name a variable `from` or `to` (reserved).
- Use `posmod()` for negative modulo.
- Cards are ints 0..51. `rank = c % 13 + 2`, `suit = c / 13`
  (0=clubs, 1=diamonds, 2=hearts, 3=spades).
- The server is authoritative. The client never decides anything about the game;
  it displays state and sends requests. Hole cards for other players must never
  be sent to a client before showdown.

## Architecture

```
scripts/
  engine/      pure game logic, no nodes, no networking
    poker_table.gd      one table: betting rounds, side pots, showdown
    hand_evaluator.gd   5-card scoring, best 5 of 7
  shared/
    progression.gd      XP, level and daily-reward numbers (one place to tune)
    game_options.gd     table sizes, stake levels, map count (server + menus)
    wardrobe.gd         bodies, hair, the clothes shop (items, prices, levels,
                        rarity, colours). Add an item here and it just works.
  server/
    game_server.gd      owns every table, turn timers, validates everything
    account_store.gd    saved player records (one JSON file), passwords, tokens
  net/
    net.gd              every RPC, on node /root/Main/Net (same path both sides)
    transport.gd        how the two sides connect: WebSockets (browsers need it)
  client/
    debug_client.gd     text-only client for testing
    session_store.gd    "remember me" token saved on the player's computer
  client3d/
    table_view.gd       the 3D table; displays state, emits requests
    camera_rig.gd       orbit camera (drag, scroll, V presets, R reset)
    table_ui.gd         2D HUD: actions, timer, wallet, rebuy prompt
    overlay.gd          2D nameplates/bet/pot pills projected from 3D positions
    card_2d.gd          HUD cards, suits drawn as shapes (no font dependency)
    card_view.gd        3D card on the felt
    chip_stack.gd       3D chip columns
    venues.gd           the four venues: looks only, built from primitives,
                        each filling an ambient.gd with its background life
    ambient.gd          background life with goals: guests arrive, take a
                        seat, leave; waiters take orders, fetch drinks from
                        the bar / kitchen, serve them; strollers; passers-by;
                        grid path-finding (AStarGrid2D); cars, boats, lights
    pose_layer.gd       hand-made arm poses on top of real animations
                        (tray, cigarette, dealing, piano, arms on the table)
    body.gdshader       skin + painted-on clothes in one material
    felt.gdshader       table felt: weave, betting line, edge shading
    chip.gdshader       casino chip edge spots and face inserts
    card_back_2d.gd     card back artwork (faces reuse card_2d.gd)
    demo_driver.gd      offline: runs the real engine with bot opponents
    online_driver.gd    online: login -> lobby -> table, against the real server
    menu_screen.gd      every 2D screen before the table: login, welcome,
                        lobby, table size, map, stakes and buy-in
    wardrobe_panel.gd   character creator + clothes shop screen
    avatar.gd           one player's 3D body, hair, clothes; sit / stand poses
    avatar_preview.gd   small 3D window that shows an avatar in the menus
    cloth.gdshader      paints tops, bottoms and shoes onto the body
assets/characters/      Quaternius "Universal Base Characters" (free Standard
                        version, CC0): male + female body, hair, textures
assets/animations/      Quaternius "Universal Animation Library" (Standard,
                        CC0): 43 animations on the same skeleton
assets/textures/        Poly Haven 1K PBR textures (CC0): marble, walnut,
                        planks, leather, fabric, carpet, asphalt, concrete,
                        brick, cobblestone, plaster
assets/hdri/            Poly Haven 2K HDR skies (CC0), one per venue
assets/LICENSES.txt     where every third-party file came from
  main.gd               entry point, parses flags after `--`
```

`table_view.gd` is deliberately ignorant of where state comes from. A "driver"
feeds it. That is why the offline demo and the online client share one scene.

**State dictionary** (server to client, per player): public table state plus
`you`, `hole`, `legal`, `bankroll`, `seconds_left`, `turn_seconds`,
`next_hand_seconds`, `min_buy_in`, `max_buy_in`.

**Accounts.** A connection can do nothing until it logs in (`rpc_login`,
`rpc_register` or `rpc_login_token`). The server answers `rpc_auth_ok(profile,
token, is_new)` and then the lobby. `profile` is the player's own record with no
secrets: `name`, `chips`, `xp`, `level`, `xp_into`, `xp_needed`, `hands_played`,
`hands_won`, `unlocked`, `equipped`, `daily_available`, `daily_amount`, `streak`.
A fresh `rpc_profile` follows every hand, table leave and daily claim.

- Records live in one JSON file, default `user://accounts.json`
  (`~/Library/Application Support/Godot/app_userdata/Poker Server/`), or
  wherever `--data=` points. Saved within a second of any change, written to a
  temp file and swapped in.
- Passwords are never stored: salt + 5,000-round SHA-256. "Remember me" tokens
  are random, valid 30 days, and only their hash is stored.
- Chips: `chips` is the wallet, `on_table` is what sits on a table. If the
  server dies, `on_table` goes back to the wallet on the next start.
- A player who disconnects mid-hand is folded and cashed out when the hand
  ends (found by seat, not by connection). One connection per account: a new
  login replaces the old one.
- `unlocked` / `equipped` are saved but empty; the wardrobe (roadmap 3) fills them.

## How to run

```bash
GODOT=~/Downloads/Godot.app/Contents/MacOS/Godot   # Godot lives in Downloads, not /Applications
P="/Users/youssefelzeiny/Desktop/chip trip/poker_godot"

# the online game, exactly what the Godot editor's Play button (F5) does:
# starts a background server if none is running (it quits after 60 s with
# nobody connected), each window gets its own saved login (player1, player2..)
"$GODOT" --path "$P"

# offline 3D demo against bots (no server)
"$GODOT" --path "$P" -- --demo

# engine self-test
"$GODOT" --headless --path "$P" --script res://tests/engine_test.gd

# dedicated server
"$GODOT" --headless --path "$P" -- --server --port=7777

# 3D client against the server: login, lobby, then the table.
# --profile keeps a separate saved login, so two windows can be two players.
"$GODOT" --path "$P" -- --online --profile=alice
"$GODOT" --path "$P" -- --online --profile=bob

# text client (for debugging rules); logs in, or registers if the name is new
"$GODOT" --path "$P" -- --text --name=Alice --password=secret1

# account self-test (own throw-away save file)
"$GODOT" --headless --path "$P" --script res://tests/account_test.gd

# a headless test player against a running server (see the top of the file)
"$GODOT" --headless --path "$P" --script res://tests/online_bot.gd -- \
    --name=Ann --password=secret1 --port=7777 --mode=play --hands=3
```

Online flags: `--address=` `--port=` `--name=` (pre-fills the login box)
`--profile=`. Server: `--data=path`. Test player: `--mode=play|quitmid|check|sitout`
`--seats=6|9` `--venue=-1..3`.

There is also a Python mirror of the engine in `tools/poker_ref.py` with fuzz
tests in `tools/test_ref.py`, used to cross-check the GDScript rules.

## Status

**Working and verified on her Mac:** engine, server, text client, 3D table with
orbit camera, 2D HUD, turn timer, finite chips, rebuy flow.

**Added 2026-11-26 (roadmap step 1), tested with a real server and headless
test players but not yet played by hand in the 3D client:** accounts with
login / create account / remember me, welcome-back screen, saved chips, XP and
levels, daily sign-in reward. Verified: chips and XP survive a hard server
kill, a saved token logs back in, a mid-hand disconnect gets its chips back,
and total chips are conserved.

**Current state of the mechanics:**
- Finite chips: wallet (off table) vs stack (on table). Bust = rebuy from wallet.
  Demo gives a 5,000 wallet and a 1,000 buy-in; a new account gets 10,000,
  saved on the server.
- XP: 10 per hand dealt in, +25 for winning a pot. Level L to L+1 costs
  L x 100 XP. Daily reward: 1,000 chips, +250 per consecutive day up to day 7.
  All in `shared/progression.gd`. Nothing is gated by level yet.
- Turn clock: 25s server, 20s demo. Auto check/fold on timeout. Two timeouts in
  a row sits the player out.
- Table HUD (reworked 2026-11-26 at the owner's request, keep it this way):
  solid colour buttons, no outlined boxes. On your turn exactly three buttons,
  Fold / Check-or-Call / Raise, with the raise meter under Raise. Meter at the
  top turns Raise into All-in, which needs a second confirm click. While
  waiting, the three are replaced by one "Check / fold when it's my turn"
  toggle. Bottom left: your two cards and the community cards as 2D cards
  (60 px wide), hand name, stack and wallet. `F` folds, `C` checks/calls,
  `Esc` opens the menu. `F3` shows FPS.
  Quality menu (Low/Medium/High) toggles shadows, glow and fog.

**Added 2026-11-26 (roadmap step 2), tested with headless test players and
screenshots of every screen, not yet clicked through by hand:** the menu flow
login -> welcome -> lobby -> 6-max / 9-max -> map (or Any) -> stakes and
buy-in -> find a game -> table, plus the in-game menu (Menu button or Esc):
back to the game, sit out next hand / sit back in, leave table, quit.

**Matchmaking** (`game_server.on_find_game`). There are no fixed tables any
more. A player asks for size + map + stakes + buy-in; the server seats them at
the fullest matching table with a free seat, or opens a new one, and closes a
table when its last player leaves. "Any map" matches every map; a named map
only matches tables on that map, so two lone players who each insist on a
different map will not meet. The table's map is in the state (`venue`) and the
client switches to it. Stake levels and sizes live in `shared/game_options.gd`.

**Known rough edges from step 2:**
- 9-max is cramped: nine capsule players fit, but from the default Seat view
  your two neighbours block part of the felt. Needs a wider table or camera
  for 9 seats when the real models arrive.
- A sitting-out player keeps the seat for ever; nothing removes idlers yet.
- A player with fewer chips than the smallest buy-in (40) can only wait for
  the next daily reward. The daily reward day changes at midnight UTC.
- No "searching" wait: you are seated at once, alone if need be, and the table
  waits for a second player.

**Not done:** rejoining your seat after a disconnect, general rate limiting (only logins are
limited), password change / reset, real hosting, the web export.

**Networking is WebSockets** (switched from ENet/UDP on 2026-11-26, because a
browser build can only use WebSockets). `--address` takes a host or a full
`ws://` / `wss://` address. In a browser the client always starts online and
derives the server from the page: `https://host/...` -> `wss://host/ws`,
otherwise `ws://hostname:7777`.

**Must be true before hosting on the internet:** players connect with `wss://`
(encrypted). Plain `ws://` sends passwords in the clear, which is only fine on
one computer or a home network. The usual way: a web server in front (Caddy,
nginx, or the host's load balancer) owns the certificate, serves the exported
game, and forwards `/ws` to the game server's port.

**Website: not started.** Still needed, roughly in order:
1. Install Godot's web export templates and make a Web export preset. Never
   tried yet, so expect surprises.
2. The browser cannot use the Forward+ renderer; it uses Compatibility. Glow,
   fog and shadows will look different and the venues need checking there.
3. Pick a host for the server (a small always-on Linux machine running the
   headless Godot server) and a domain, with the accounts file on a disk that
   survives restarts and is backed up.
4. Before strangers arrive: rate limiting on all requests, password reset,
   and the lobby / matchmaking from roadmap step 2.

## Avatars and wardrobe (roadmap step 3, built 2026-11-26)

Tested with screenshots of the table, the character creator and every shop
tab, plus the account self-test (buying, wearing, level locks, saving). Not
yet clicked through by hand.

- **Models:** Quaternius Universal Base Characters, free Standard version
  (CC0), in `assets/characters/`. Two bodies ("Superhero" male and female, in
  underwear), 6 hairstyles + beard, two skin tones. The owner chose this pack.
  The $19.99 Source version adds 4 more bodies and 14 more hairstyles; its
  files would drop into the same folders.
- **No animations** in the pack: `avatar.gd` poses the bones itself ("sit" at
  the table, "stand" in menus). Poses must be set after the node is in the
  scene tree (`_ready` re-applies them).
- **Clothes** are not separate models. `cloth.gdshader` draws a copy of the
  body pushed a few mm outwards and keeps only the parts a garment covers,
  decided in the T-pose rest position (sleeve length, hem, waist, ankle). So
  tees, tanks, long sleeves, pants, jeans, shorts and shoes fit any pose for
  free. Hats, glasses and rings are small shapes attached to the head bone
  and the right ring finger (`ring_02_r`; `ring_01` is inside the palm).
- **Flow:** first login with no character -> character creator (guy/girl,
  skin, hair style + colour, beard) -> welcome. Everyone starts in underwear.
  Lobby -> Wardrobe: tabs Body / Tops / Bottoms / Shoes / Glasses / Hats /
  Rings. Pick an item to try it on in the preview, pick a colour if it has
  colours, Buy (chips) puts it straight on; owned items can be re-coloured
  and re-worn for free; Take off empties the slot.
- **Server:** `rpc_set_look`, `rpc_buy_item`, `rpc_equip`. The account saves
  `look`, `unlocked`, `equipped`. Level locks and prices are checked on the
  server. Every table state includes each seated player's `look` and
  `equipped`, so everyone sees everyone's outfit, and it updates live.
- **Offline demo / players with no character:** the table invents a stable
  look from the player's name (`table_view._demo_look`).

**Known rough edges:** hats hide short hair (only long hair shows under a
hat); the cap and beanie are simple domes; the seated pose has open hands
held over the table rather than resting on it; jeans are a tint plus a weave
pattern, not a real denim texture. Real clothing models would replace
`cloth.gdshader` items one at a time.

## Venues and rendering (roadmap steps 4 and 5, rebuilt 2026-11-27)

The owner found the first pass "dead" (people walking fixed loops) and asked
for full rendering. Rebuilt with real animations, goal-driven people,
textured materials and HDR sky lighting. Checked with screenshots, frame-rate
runs and the existing tests; not yet played through by hand.

**People (ambient.gd).** Each venue describes its floor (blocked areas for
furniture), seats (kind + table group), entrances, the bar pickup point, the
kitchen door (a swing door that opens as waiters pass) and points of
interest. Then:
- Guests come in through an entrance, walk (path-finding) to a free seat,
  sit 40-160 s (relaxed, talking, or arms on the felt at poker tables), get
  up and leave; the venue refills. A returning guest gets a new face and
  clothes but keeps the body type (rebuilding a body costs a visible hitch).
- Waiters: take an order at a table (short chat), collect at the bar or go
  through the kitchen door and come back carrying a tray, walk to the guest,
  put a drink down on the table (it stays until the guest leaves).
- Strollers wander between interest points (watch the roulette, look at the
  view, use the ATM), now and then leave and someone new comes in.
- Passers-by cross lanes end to end (quay, sidewalks, street) and are
  replaced by new people.
- Static staff: dealers, croupier, bartenders, cashier, cook, pianist, pit
  boss, smokers. The roulette wheel spins, slot toppers blink.
- Walkers slow down behind someone walking the same way; nobody steps
  around anyone yet.

**Animation.** avatar.gd plays Quaternius animations (Idle, Idle_Talking,
Walk, Walk_Formal, Interact, Sitting_Idle, Sitting_Talking, Dance) through an
AnimationPlayer; pose_layer.gd (a SkeletonModifier3D) overrides the arms for
jobs the pack has no animation for. Seated: the hips are SIT_BACK (0.31 m)
behind the character's origin and the seat top SIT_SEAT (0.46 m) above it.
Walk speed 1.05 m/s at normal playback.

**Rendering (venues.gd helpers).** `tex_mat()` builds PBR materials from the
Poly Haven sets with world-space projection, cached. `sky_env()` lights each
venue from an HDR photo (sky, ambient, reflections), AgX tonemapping, glow
threshold 1.8 (white cards under the lamp must not bloom). The table: walnut
racetrack, felt shader with betting line and a faint logo, a padded leather
rail mesh following the oval. Cards have printed faces (rendered once from
card_2d.gd into small viewports) and a printed back; chips use chip.gdshader.

**Performance lessons** (M1, 1280x720, vsync off, measured with no other
Godot windows open: background game windows halve the numbers):
- High now runs 82-144 fps depending on venue, Low ~150.
- MSAA was the most expensive setting: replaced by SMAA (High) / FXAA.
- SSAO costs ~4 ms: High only, half size, lowest preset.
- Clothes used to be a second skinned copy of each body; now painted in
  the body's own shader (body.gdshader). Background people cast no shadows;
  eyes/eyebrows hide beyond 9 m.
- The sun's shadows stop at 18 m (Sunset Cove drew 1,000 extra draw calls).
- Crowd logic: walkers only check other walkers, gathered once per frame.
- Window-texture buildings need EMISSION_OP_MULTIPLY, or the whole wall glows.

**Still simple shapes:** furniture, buildings, boats, cars, hats, glasses.
The next visual jump would be real models for those (Kenney / Quaternius
furniture and city packs are CC0), and real cloth models instead of
painted-on clothes.

## Roadmap — the big one

Everything below is wanted. It is a lot; it is months of work, not one session.
Build it in the order given, and get each piece running before starting the next.

### 1. Persistence and accounts — DONE 2026-11-26 (see Status)
Left over from this step: nothing unlocks by level yet (that arrives with the
wardrobe in step 3). Original list:
- Login screen with "remember me".
- "Welcome back" screen on return.
- Server-side player records: chips, level, XP, unlocked items, equipped items.
- Daily sign-in reward that grants chips.
- Level system with XP from playing, gating wardrobe unlocks by level.

### 2. Menu flow — DONE 2026-11-26 (see Status)
Login → welcome back → lobby → game choice (6-max or 9-max) → map selection
(plus an "Any" option) → buy-in amount → search for game → table.
Plus an in-game exit menu with "sit out" as an option.

### 3. Player avatars and wardrobe — DONE 2026-11-26 (see "Avatars" below)
- Replace the capsule stand-ins with casino-goer characters.
- A body for the player, with a customization menu in the lobby.
- Wardrobe: clothes, glasses, rings, shoes, tattoos.
- Rarity tiers; some items unlock only at a given level.

### 4. The four maps — rebuilt 2026-11-27 (see "Venues and rendering")
All four currently exist as crude primitives. They want full environments with
ambient life (people walking, animated NPCs, vehicles).

**Sunset Cove** → Marina Marassi (Egypt, North Coast). A restaurant on a small
ledge, people walking below on the dock, life around.

**Skyline Terrace** → Manhattan skyscraper with New York views. A night bar:
someone playing piano, a bar and bartender, waiters, other tables.

**Neon Alley** → slightly futuristic, lower levels of a Chongqing-style building.
Elongated lights, multi-level highways with moving cars, streetlights, buildings
in the distance. (Working name; keep it renameable and keep the portrayal
respectful.)

**The Vault** → casino floor. Other tables around, pit bosses, dealers, drink
servers in uniform, an ATM, a smoking area.

### 5. Graphics pass — first pass DONE 2026-11-27 (see "Venues and rendering")
Lighting, materials, character models, card and chip models. Currently all
primitives with placeholder lighting chosen blind.

### Note on "2,598,960"
That is the number of distinct 5-card hands from a 52-card deck. The engine
already handles all of them correctly: `hand_evaluator.best_score()` tries every
5-card combination of the 7 available cards and scores each one. No change is
needed there. If what was meant is the *display* of hand odds or a hand-strength
percentage, that is a UI feature, not an engine change.

## Practical advice for whoever picks this up

- The engine is the valuable, tested part. Do not refactor it casually.
- The venues are the opposite: `venues.gd` builds everything from boxes and
  cylinders and is meant to be thrown away as real models arrive. `table_model`
  and `chair_model` hooks on each venue already load a `.glb`/`.tscn` if the
  path exists.
- Keep the felt top at y = 0.8 and the table around 3.4m x 2.1m, or cards,
  chips and seats will stop lining up.
- Ambient life (NPCs, cars, crowds) is a frame-rate risk on an M1. Budget it,
  use `MultiMesh` for crowds, and check FPS with F3 at each quality level.
