# Boat Incremental (working title)

A Roblox incremental game: buy your way along a 1,010-passage sea route while your leaky rowboat grows into a crazy yacht.

## Open it
1. Download `BoatIncremental.rbxlx` and open it in Roblox Studio (File > Open from File).
2. Press Play. Everything works right away except saving.
3. For saving: publish it once (File > Publish to Roblox), then turn on
   Game Settings > Security > **Enable Studio Access to API Services**.

## What to check first in Studio
- **Output window** (View > Output): copy any red text and send it over.
- **Speed**: the world has about 8,900 parts. Try the phone emulator (Test > Device).
- **Boat**: walk to it at the dock and press the prompt to sail. W/S to drive, "Hop off" to leave.
- **Water, lighting and sounds**: these were never seen or heard outside Studio.
- **A boss fight**: dodge red shapes, jump over rings, get in the bubble.

## Sell passes
1. In the Creator Hub, open your game > Monetization, and create the passes and developer products listed in
   `src/shared/ShopData.luau` (name, description and suggested price are there).
2. Paste each number into its `id`. Passes can also have a `giftId`: a developer product used to gift that pass.
3. Until an id is filled in, the item says "Soon" in the live game. In Studio, buying is a free test.

The Abyss Pack is a paid random item: its odds are shown, and it is hidden where Roblox does not allow such items.

## Working on it
Needs [Rojo](https://rojo.space) and [Lune](https://lune-org.github.io/docs).

    rojo build -o build/BoatIncremental.rbxlx
    lune run tools/smoke.luau

- `docs/REFERENCE_SPEC.md`: what we know about the reference game and how sure we are
- `docs/ARCHITECTURE.md`: how the code fits together
- `tools/README.md`: tests

Most prices, boss health and attack patterns, and what the 8 passes do, are our own: the reference video was too blurry to read them.
Values taken from the reference carry a `REF` comment in `src/shared/Config.luau`.
