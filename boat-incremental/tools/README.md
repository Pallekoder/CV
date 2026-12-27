# Tools

Run these from the project folder. They need [Lune](https://lune-org.github.io/docs) 0.11 or newer; `smoke` also needs [Rojo](https://rojo.space) 7.

| Command | What it does |
|---|---|
| `lune run tools/rules.luau` | Tests `Core.luau` alone: purchases, gates, voyages, bosses, odds, saves. About 2 seconds. |
| `lune run tools/smoke.luau` | Builds the place and plays it in the emulator. About 40 seconds. |
| `lune run tools/smoke.luau place.rbxlx` | The same with a place you built yourself. |
| `lune run tools/smoke.luau place.rbxlx "session lock"` | Only the tests whose name contains the text. Most tests need `join` first, so prefer a full run. |
| `lune run tools/check_config.luau` | Checks the config tables. |
| `lune run tools/balance.luau` | Simulates pacing and writes `Balance.luau`. |

If `rojo` is not on your PATH, set `ROJO` to its full path. `rules` and `smoke` print each problem on a `FAIL` line and exit with 1 if there are any.

## What smoke plays

It joins, buys passages by walking off the end, visits all 47 rooms, presses the visible menu and board buttons, sails, beats every guardian twice, takes all 8 voyages and reaches passage 1010. Then it covers dying, two players, junk remotes, three idle minutes, rejoining, the session lock, server shutdown, failing DataStores, Studio without DataStores and a phone screen.

To finish in seconds it gives itself money and income, and refills hearts during fights. It tests that things work, not pacing or difficulty.

## The emulator

`emulator.luau` runs the real server and client scripts from the place file on a virtual clock. Every server and client has its own copy of the world, and remotes copy their arguments as Roblox does.

```lua
local Emu = require("./emulator")
local server = Emu.server("place.rbxlx")
local ann = Emu.join(server, "Ann", 1)
Emu.run(5) -- seconds
Emu.walk(ann, 0, -40, 10)
for _, e in Emu.errors do print(e.world, e.text, e.trace) end
```

`Emu.errors`, `Emu.warnings` and `Emu.issues` collect what went wrong. Useful switches: `Emu.datastoreFails`, `Emu.datastoreDelay`, `Emu.noDatastores`, `Emu.studio`, `Emu.touch`, `Emu.viewport`, `Emu.deferSignals`.

For the shop: `Emu.purchases` is `"accept"`, `"decline"` or `"ignore"`, `Emu.shopFails` makes the web calls error, and `Emu.policy` overrides policy fields. Owned passes and unfinished receipts live in the store table, so they survive a server change.

## What it cannot tell you

- Nothing is drawn. Looks, fonts, text fitting, sounds and frame rate need Studio.
- Physics is a walking body with floors, walls and falling. There are no forces, joints or real character animation.
- UI geometry knows positions, anchors and `UIScale`, but not list or grid layouts.
- Purchases are pretend. Test real prompts in Studio and on a published place.

## Other tools
- `lune run tools/shop.luau`: Robux shop tests on fresh builds of the current code (about 30 s).
- `lune run tools/balance.luau run 12`: a bot plays 12 full games and prints how long each step takes. `fit` rewrites `Balance.luau`.
- `lune run tools/check_config.luau`: checks the data tables.
