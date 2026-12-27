# Boat Incremental: notes for Claude

## Goal
The owner wants an essentially 1:1 copy of the Roblox "train incremental" game shown in YouTube video `6fePzi2h78Q`
(OTTER EXTENDED), except that you take a boat through water and upgrade it into a crazy yacht. Platform: Roblox.
In the owner's words: "Game passes are a must!!" and "There is sooooo many in the game so check screenshots we need all the same".
They also asked for lots of agents to be used on the work. They send clearer screenshots as they get them.

## State when this moved from the cloud to the PC
- Everything is built: 8 regions, 47 rooms, 1,010 passages, 8 voyages (rebirths), 24 boats, bosses, HUD, menus, full shop.
- All four test tools pass. A bot finishes in about 3h15 to 4h30; 2 of 12 games had one wait of 8-9 minutes
  before the captain boss (seeds 2 and 5 of `tools/balance.luau`).
- **It has never run in real Roblox Studio.** Only in `tools/emulator.luau`, our own imitation.

## Next steps
1. Run it in Studio, read the Output window, fix errors.
2. Check by eye and ear: water, fog, lighting, particles, sounds (`rbxasset://` names came from memory), speed
   (about 8,900 parts, 237 lights), phone controls, small text in phone portrait.
3. Correct the shop, prices, trees and boss numbers from new screenshots.
4. The owner creates passes and products and fills in the ids in `src/shared/ShopData.luau`.

## Known gaps
- Boss board: the "Health" number is set once in `src/client/BoardKinds.luau`, while the odds next to it update live.
- After a server crash a save can stay locked for up to 10 minutes.
- Most prices, boss stats, pass effects and some tree contents are our own guesses. `REF` comments in `Config.luau` mark real ones.
  `docs/REFERENCE_SPEC.md` says how sure each fact is.

## How it works
- `src/shared/Core.luau` holds all rules, shared by server and client; the server decides. Read `docs/ARCHITECTURE.md` first.
- `src/shared/Config.luau` is the data, `Balance.luau` is written by `tools/balance.luau fit`.
- Every guardian is beaten twice: the first win allows a New Voyage, the second opens the next region.
- Never change an item's `key` or reuse a product id: saves refer to them.

## Commands (run inside `boat-incremental/`)
    rokit install                                  # installs rojo, lune, selene from rokit.toml
    rojo build -o build/BoatIncremental.rbxlx      # build/ is git-ignored
    rojo serve                                     # live sync into Studio through the Rojo plugin
    lune run tools/check_config.luau
    lune run tools/rules.luau
    lune run tools/smoke.luau
    lune run tools/shop.luau
    lune run tools/balance.luau run 12
The tests are independent, so run them in parallel. selene crashes on Config, Core and Balance; skip those.

## Rules
- The rest of this repository is a different project. Leave it alone.
- Do not commit frames from the video or the owner's screenshots.
- Work on branch `claude/pensive-franklin-3vxlq7`; no pull request unless the owner asks.
- The owner is not a programmer: explain in short, plain steps.
