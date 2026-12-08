# Chip Trip

**A multiplayer 3D poker game that runs in your browser.**
Play it live: **https://chiptrip.org**

https://youtu.be/ej1U3IZibPI?si=ebeTzchGSxoN46cq


By Youssef Elzeny, CS50 final project, 2026.

## What it is
Chip Trip is an online poker game for friends anywhere in the world. You make an account, build a character in the wardrobe, pick one of four venues, and play other people. There is also a story mode against four computer opponents, each harder than the last, with exclusive rewards.

I chose this project because I wanted to learn how online games really work, and to make something I could actually play with my friends, wherever they are.

## Features
- Accounts with saved chips, level, outfits and progress, so you can log in from any laptop
- Four 3D venues, each with its own look, music and background life
- A wardrobe: clothes, hats, rings, chains, a drink and an item that sits on the table
- Story mode against four bots of increasing skill, with first-win rewards
- An emote wheel with motion-captured animations (happy, funny, sad, mean)
- Showdown scenes: players stand, flip their cards, and the winner rakes in the pot
- Real paintings on the walls, and a living background of guests, waiters, cars and boats

## How it works
- Built with the **Godot 4** engine and **GDScript**.
- The same project runs as a **client** (the 3D game) or as a **headless server** (no window at all).
- The **server is the authority.** The browser only sends requests; the server checks them, decides what really happens, and sends back the new state of the table. Each player only ever receives their own private cards.
- Every network call (RPC) lives in one file, `scripts/net/net.gd`, and travels over **WebSockets**, the only kind of connection a browser can make.
- The browser version is compiled to **WebAssembly**, so it runs in a web page with nothing to install.
- Online, a **Caddy** web server handles the secure HTTPS connection and passes the game's traffic to the game server, which runs as a service on a DigitalOcean droplet and restarts itself if it crashes. A firewall allows only SSH, web and secure web.
- Accounts are stored in one JSON file, written safely (a temporary file first, then swapped in). Passwords are never stored: each is salted and scrambled 5,000 times in a loop, and "remember me" uses a random token.
- The story-mode bots use **Monte Carlo simulation**: they deal out the rest of the hand thousands of times to estimate their chance of winning.

## Coding highlights
| Idea | Where | What it does |
|---|---|---|
| `for` loop (counting) | `scripts/server/account_store.gd` | Scrambles each password 5,000 times, so guessing is slow |
| `for` loop over characters | same file, `_same` | Compares every character with no early exit, so timing reveals nothing |
| Nested `for` loops | `scripts/engine/hand_evaluator.gd`, `best_score` | Tries every five-card combination out of seven cards and keeps the best |
| `while` loop with a time budget | `scripts/engine/poker_bot.gd`, `think` | Plays out random hands for a few milliseconds, then carries on the next frame, so the browser never freezes |
| Loop that retries | `poker_bot.gd`, `_deal_opponent` | Deals a guess for the opponent's hand and keeps it only if it fits how they bet |
| Loop over frames and bones | `tools/convert_mixamo.gd` | Fits motion capture onto my characters' skeleton |
| Loop over files | `tools/shrink_imports.py` | Walks every image file and changes how it is imported, to shrink the download |
| Nested loops with `continue` | `scripts/server/game_server.gd`, `_rejoin` | Finds your old seat after a dropped connection or a refresh |
| `while` with a timer | `scripts/main.gd`, `_keep_lock` | Marks a browser tab as "in use" every 3 seconds |
| A class | `scripts/engine/poker_table.gd`, `Seat` | Holds a player's chips, cards, bet and whether they have folded |
| Network calls | `scripts/net/net.gd` | `@rpc` functions the server re-validates every time |

## Art and scenery
- **The logo** was made by me in **Canva**.
- **Real paintings hang on the walls** of the venues, by artists such as Cezanne, Vermeer, Van Gogh, Degas, Seurat, Toulouse-Lautrec and Winslow Homer. They come from The Metropolitan Museum of Art's Open Access collection (public domain), shrunk to 1024 px so the game stays small.
- **The 3D furniture, props, textures and skies** come from free libraries (see Credits). The venues themselves are built in code, so each place has its own layout and mood.

### The living background
Each venue has an **ambient system** (`scripts/client3d/ambient.gd`) that runs everyone and everything that is not part of the game:
- **Walking people.** Guests arrive at an entrance, find a free seat, stay a while, get up and leave, and the venue keeps refilling to its target crowd. Waiters take orders and carry drinks. Strollers wander and chat, and passers-by cross the street.
- **Path-finding.** People walk using a grid path-finder (Godot's `AStarGrid2D`). Tables, counters and walls are blocked cells, so nobody walks through furniture. A `while` loop then straightens each path, keeping only the corners that are needed.
- **Cars.** Every frame, a loop moves each car along its road: it adds `delta * speed` to a distance counter, wraps it back to the start with `fmod`, and places the car with `lerp(start, end, distance / length)`. That is why traffic drives forever without ever being deleted.
- **Boats.** The yachts in the marina bob on the water: each frame a loop sets each boat's height and roll from `sin(time * frequency)`, with a different phase for each so they don't move in step.
- **Speed.** The crowd size follows the graphics quality (35%, 70% or 100%), and walkers are gathered once per frame so each person only checks the people on their feet.

## Project layout
| Folder | What's in it |
|---|---|
| `scripts/engine/` | The poker rules and the bots (pure logic, no graphics or networking) |
| `scripts/server/` | The game server and the accounts logic |
| `scripts/net/` | Every network call, in one file |
| `scripts/client3d/` | The 3D table, characters, menus, emote wheel and background life |
| `tests/` | Headless tests for the rules, the accounts and the bots |
| `tools/` | Scripts for converting animations and shrinking the download |
| `deploy/` | Scripts to set up and update the server |

## Run it locally
```
godot --headless --path . --script res://tests/engine_test.gd     # run the tests
godot --headless --path . -- --server --port=7777                  # start a local server
godot --path .                                                     # start the game
```

## Challenges and how I overcame them
**Getting it online was the hardest part.** Everything worked on my laptop, which meant nobody else could play. I had to learn to rent a server, log in to it securely with an SSH key, buy a domain and point it at the server, and set up HTTPS and a firewall. Nothing worked the first time: my key was rejected, then it needed a passphrase, and the domain took time to spread across the internet. Now it runs by itself, any time, even when my laptop is off.

**Fitting motion capture onto my characters** was the hardest thing to code. My hand-made animations looked like robots, but the motion-captured clips were recorded for a different skeleton, with different bone names and proportions, so they could not just be dropped in. I wrote a script (`tools/convert_mixamo.gd`) that loops over every frame of every clip and over every bone, works out how far each bone has turned away from its resting pose in a shared coordinate space (`animated * rest.inverse()`), and gives that same turn to the matching bone on my character. It only works because both skeletons start in the same T-pose, and the hips needed their own rule, scaled to my character's size. I built it in steps, checking pictures at each one, until sitting, standing up and clapping looked right.

**Bugs I fixed constantly.** Almost every day something worked for me and broke for someone else:
- **Refreshing the page logged people out.** A loop marks each browser tab as "in use", and a refreshed page looked like a second player. I found the leftover lock in the browser's stored data and made each tab remember its own slot.
- **The music was silent on the website.** Browsers default to a sound mode that handles long MP3s badly, so I changed one project setting.
- **A ring I made was buried inside the finger.** There were four causes at once: wrong direction, wrong finger bone, too small, and the hand pose hiding it. I measured the real finger bones.
- **The "Chicken dance" button played a clap.** I had mixed up two animation files by judging them from their numbers. Looking at the actual frames showed the mistake.
- **A player's own emotes were invisible,** because the game hides your body when the camera is right behind your head. I keep it visible while it is acting.
- **The result of an all-in was spoiled** by a popup and the hand names appearing before the last card. I delayed them.
- **The game was 430 MB to download,** because every image was stored at full quality. A script that loops over every image file brought it to about 206 MB.
- **An old browser page hung after I updated the server,** because the two no longer matched. The game now notices and reloads itself.

## What I learned
- **How to develop a game** from nothing to something people can play: the rules, the 3D scenes, the menus, the saved accounts, and testing it like a player.
- **How to code new things I had never done,** and that the hard ones are solved one small piece at a time.
- **How to build a server:** a local one first, then an online one with a domain, HTTPS and a firewall.
- **How to fix bugs constantly,** and that testing like a real user finds what testing as the author misses.

## Use of AI
I used AI to help me convert my code from Python to GDScript. I also used it to create the rendering of the map, the venues, the shading and the updated game and server logic. The engine algorithms were first written and tested in Python
(`tools/test_ref.py`: 16,000+ random hands, chip conservation, side pots,
heads-up order, incomplete raises).

## Credits
The logo was made by me in Canva. The paintings are public-domain works from The Metropolitan Museum of Art's Open Access collection. Other third-party assets are listed in `assets/LICENSES.txt` and in the in-game Credits screen: characters and animations from Quaternius, motion-capture clips from Mixamo, textures and models from Poly Haven, sound effects from Kenney, and music from Pixabay and Kevin MacLeod.
