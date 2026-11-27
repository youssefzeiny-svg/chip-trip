# Poker server (Godot 4) — engine + authoritative multiplayer server

> **Out of date.** This README describes the first, pre-3D version. The current
> run commands, flags and status are in `CLAUDE.md` in this folder.

No-limit Texas Hold'em, play-money, multiple tables with different blinds.
Needs **Godot 4.2 or newer** (standard build, no .NET needed).

## Project layout

```
project.godot
main.tscn                      entry scene (just a Node with main.gd)
scripts/
  main.gd                      starts server OR client depending on command-line flags
  engine/
    hand_evaluator.gd          cards, hand scoring (pure logic)
    poker_table.gd             one table: seats, blinds, betting, side pots, showdown (pure logic)
  server/
    game_server.gd             owns all tables, validates requests, turn timers, sends state
  net/
    net.gd                     every RPC in one place (same node path on server and clients)
  client/
    debug_client.gd            text-only test client (stand-in for the future 3D client)
tests/engine_test.gd           headless self-test of the engine
tools/                         Python mirror of the engine + its tests (reference only)
```

## Step 1 - run the self-test first

```
godot --headless --path . --script res://tests/engine_test.gd
```
Expect PASS lines and `ALL TESTS PASSED`. Any `FAIL` or script error here means
the engine needs fixing before anything else is worth trying.

## Step 2 - run a server and two clients

Open three terminals in the project folder.

```
# terminal 1: dedicated server (no window)
godot --headless --path . -- --server --port=7777

# terminals 2 and 3: clients
godot --path . -- --name=Alice
godot --path . -- --name=Bob
```
(Use the full path to the Godot executable if `godot` is not on your PATH.)

Or inside the editor: **Debug > Customize Run Instances**, enable multiple
instances, and give each a launch argument (`--server`, `--name=Alice`,
`--name=Bob`), then press Play.

In each client window, type:
```
lobby
join 1 0 500        (Alice: table 1, seat 0, buy in 500)
join 1 1 500        (Bob:   table 1, seat 1, buy in 500)
```
A hand starts 2 seconds after two players are seated. When it is your turn:
```
fold | check | call | allin | raise 60     (raise TO 60 total this street)
```

## How the code works

### Engine (`poker_table.gd`) — the rules, no networking
* A card is an int 0..51 (`rank = c % 13 + 2`, `suit = c / 13`).
* Flow: `sit()` players -> `start_hand()` -> repeatedly `act(seat, action, amount)`
  -> when `phase == WAITING` the hand is over and `result` holds who won what.
* `act()` never trusts the caller: it returns `{"ok": false, "error": ...}` for
  anything illegal (out of turn, check facing a bet, short raise, too many chips).
* Rules implemented: dealer button, heads-up blinds (button = small blind and
  acts first preflop), min-raise tracking, all-ins, **incomplete all-in raises
  that do not re-open betting**, side pots, split pots with the odd chip going
  left of the button, uncontested pots, run-out when everyone is all-in,
  leaving mid-hand (auto-fold, cashed out after the hand).
* Everything an AI or UI needs: `public_state()` (no hole cards) and
  `legal_actions(seat)` (what buttons to enable, min/max raise).

### Server (`game_server.gd`) — authority
* One `Room` per table, created from `TABLE_CONFIGS` (edit that list to add
  tables or change blinds / buy-ins / seat counts).
* Clients send *requests* (join, action, leave...). The server decides the
  sender from the network connection (`get_remote_sender_id()`), so a client
  cannot act for someone else.
* The deck and other players' hole cards exist only on the server. Each
  player receives a personal snapshot: public state + their own `hole` +
  their own `legal` actions.
* 25-second turn timer (auto-check or auto-fold; 2 timeouts in a row sits the
  player out until they send `sitin`). 5 seconds between hands.
* Each new connection gets 10,000 play-money bankroll. It is held in memory
  only: restarting the server resets everything.

### Networking (`net.gd`)
All RPCs sit in one script on the node `/root/Main/Net`. Godot matches RPCs by
node path + function name, so this node must exist with the same path on the
server and every client. Client -> server calls are `any_peer`; server ->
client calls are `authority`.

## Building the 3D client on top of this

Replace `debug_client.gd` with a scene that listens to the same signals:

| Signal on Net            | Use it to...                                   |
|--------------------------|------------------------------------------------|
| `lobby_received`         | fill the table-list screen                     |
| `joined` / `left`        | switch between lobby and table scene           |
| `table_state_received`   | move chips, deal cards, highlight whose turn   |
| `hand_result_received`   | flip cards at showdown, animate the pot        |
| `error_received`         | show a toast                                   |

and sends requests with e.g. `net.rpc_action.rpc_id(1, "raise", 120)`.
The state dictionary has everything needed to draw the table: `seats` (names,
stacks, bets, folded, all_in), `board`, `pot`, `button`, `to_act`, `hole`
(your cards), `legal` (button states + raise slider min/max), `seconds_left`.
The 3D side only *displays* state and *sends requests*; it never decides rules.

## Not done yet (do before real public hosting)
* Accounts and saved chips (needs a database or at least a file).
* Rate limiting / flood protection on RPCs, name sanitising beyond trimming.
* A better shuffle source if real stakes ever mattered (currently Godot's RNG,
  fine for play money).
* Spectators, chat, reconnect-to-seat after a dropped connection.
* Encrypted transport (DTLS) if you host on the open internet.
* Hosting: run the headless server on a VPS and open its UDP port (7777).
  ENet uses UDP; web exports need WebSocket instead of ENet.

## Honest status
The engine algorithms were first written and fuzz-tested in Python
(`tools/test_ref.py`: 16,000+ random hands, chip conservation, side pots,
heads-up order, incomplete raises). The GDScript is a line-by-line port, but it
was written without a Godot install to run it, so run `tests/engine_test.gd`
first and send me any error text; fixes are usually one-liners.
