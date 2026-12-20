# Santa's Workshop Tycoon: Game Design

Owner: Lead. Numbers marked (draft) belong to economy-designer, whose sim exports `Catalog.luau`.

> Start with one toy dropper. Build a workshop full of elves. Watch your reindeer pull a fleet of sleighs into the sky.

## 1. The core loop

- Classic Roblox tycoon. Every new thing comes from a round green pad that shows its name and price. Walk over it with enough money and the thing appears on your plot. It rises out of the snow with a short sparkle and a "pop" sound.
- Upgrades happen on the machine itself: tap the machine and an upgrade panel opens. Upgrades are never level-up pads. Pads only bring new things: machines, attachments, rooms, decor, elves, bays.
- One difference from a classic tycoon: when a new department opens, you do its job by hand. Once you know the job, a green **Hire** pad appears, an elf walks in and takes over your old job, and you move down the line.
- **Progression rule:** each new department has one hand job. The previous job is handed to an elf. What is already automated keeps earning. Upgrades improve speed, value or capacity, but they never make you relearn an old job or max a machine to open the next room.
- **Pacing target:** first toy drops at once, first payout within 10 s, wrapping room around 10 min, sorting around 22 min, loading around 38 min, ending around 70 to 80 min (see `qa/sim`).

## 2. The plot (compact, one hall)

One plot per player, six per server, in a row along X spaced 130 studs apart. **Plot-local frame follows Roblox:** the plot's LookVector (-Z) points to the FRONT, where the big doors are and the sleighs take off. +X is the plot's right when facing the doors. The footprint is 100 × 150 studs (X -50..50, Z -75..75). Y = 0 is the floor top. `Layout.luau` holds the exact numbers; everything below is in plot-local studs.

```
   z -75  ════════════ BIG DOORS (front, -Z) ═══════════   -> takeoff field
          │ reindeer teams  z -50..-64                   │
          │ sleighs z -40: [Red -33] [Green -11] [Blue 11] [Gold 33]│ DEPT 4 Loading (z -75..-25)
          │ gift piles z -30   ^      ^      ^      ^     │
   z -25  │──────── chutes fan out from the sorter ───────│
          │            SORTER (0, -10)  <── tube 2 ──┐    │ DEPT 3 Sorting (z -25..5)
   z 5    │───────────────────────────────────────────────│
          │  (-22,20) <=== wrapping belt (heads -X) ===(22,20) <─┐ │ DEPT 2 Wrapping (z 5..35)
          │           player at wrap table (0, 14)            tube 1
   z 35   │───────────────────────────────────────────────│
          │ DROPPER(-18,45)                    end (18,45)  │ DEPT 1 Toy Prep (z 35..75)
          │      \\  half-circle belt, centre (0,45), r 18  //   │
          │         \\_____ bulges back to (0,63) ____//       │
   z 75   └════════════════ back wall ═════════════════════┘
```

- **Dept 1, Toy Preparation** (z 35..75). Half-circle belt, centre (0, 45), radius 18, belt top at Y = 3. It runs from (-18, 45) through (0, 63) to (18, 45). The dropper sits over the start. Along the belt, by fraction of length t: Turn Gate (stop) at t≈0.12, Damage Checker t≈0.35, Repairer t≈0.55, Magic Maker t≈0.75, End Chute t=1, which drops into a sell bin. The player works from inside the half-circle (around (0, 48)).
- **Tube 1** is clear glass. It runs from the belt-1 end (18, 45), arcs up and over, and drops onto the wrapping belt start (22, 20).
- **Dept 2, Wrapping** (z 5..35). A straight belt from (22, 20) to (-22, 20), heading -X, top at Y = 3. The wrap table is at (0, 16) and the player stands at (0, 13). The end chute at (-22, 20) is in use until sorting exists.
- **Tube 2** runs from (-22, 20) to the sorter hopper (0, -10).
- **Dept 3, Sorting** (z -25..5). The sorter is at (0, -10). Its four chute outlets (Red, Green, Blue, Gold) fan toward -Z. Clear tubes run to the bay piles. A chute without a bay ends in a sell bin.
- **Dept 4, Sleigh Loading** (z -75..-25). Bays at x = -33, -11, 11, 33. Each has a gift pile platform at z -30, a sleigh at z -40 facing -Z, and a reindeer team of 2 pairs at z -50..-64. The big doors span the front wall at z -75 (opening x -40..40).
- **Elf door:** in the left wall (x -50, z 10). Hired elves walk out of it.
- **Spawn:** (0, 30), facing +Z toward the first two pads at (−8, 32) and (8, 32). The free belt pad is at (0, 36).
- **Walls and roof** use 10-stud modules. Walls are 22 tall. The roof is a gable with its ridge along Z, in 10-deep sections, plus gable ends front and back. Room depths are 40/30/30/50, all multiples of 10. There are no inner walls: one open hall, so the whole line is visible. Each department's walls, windows, roof and floor come from that department's own decor pads. Clients fade the roof when the camera is inside the hall.
- **Outside:** a snowy North Pole with pine trees, candy-cane fences between plots, lamp posts, gentle snowfall, warm evening light and a starry sky. The takeoff field lies in front (-Z) of the doors.

## 3. Department by department

### 3.1 Toy Preparation (hand job: **turn the toy**)
- Two free pads at the start:
  1. **Conveyor Belt** (free): the half-circle rises out of the snow.
  2. **Toy Dropper** (free, appears once the belt is built): installs the dropper at the belt start. The first toy drops at once.
- Toys land on the belt **sideways**: rotated 90° (45%), 270° (45%) or 180° (10%). They roll to the Turn Gate and wait. Toys behind them queue, and the dropper pauses while the queue backs up to the spout.
- **Tap a toy** to turn it 90° toward the correct way. A "click" plays as it locks in. A 180° toy needs two taps. A correct toy rolls on through the attachments, into the end chute, and pays out with a floating "+5".
- **The dropper has 10 upgrades of its own**, bought on the machine. They alternate between speed and a new toy (draft):

| Lv | Upgrade | Interval | Toys |
|---|---|---|---|
| 1 | base | 3.0 s | Toy Train ($5) |
| 2 | Faster | 2.6 s | |
| 3 | New toy | | + Teddy Bear ($8) |
| 4 | Faster | 2.3 s | |
| 5 | New toy | | + Rocking Horse ($12) |
| 6 | Faster | 2.0 s | |
| 7 | New toy | | + Toy Robot ($18) |
| 8 | Faster | 1.8 s | |
| 9 | New toy | | + Toy Plane ($26) |
| 10 | Faster | 1.6 s | |
| 11 | New toy | | + Jack-in-the-Box ($38) |

  Unlocked toys are mixed at random, with newer toys weighted higher.
- **Damage:** 25% of toys come out damaged: a cracked look, darker paint and a wisp of smoke.
- **Attachment pads** appear as the dropper levels up. Each one is a machine on the belt:
  - **Damage Checker** (pad at dropper Lv2): a scanner arch. Damaged toys flash red and get a red flag. Unchecked damaged toys sell for 25%; flagged ones sell as "seconds" for 50%.
  - **Repairer** (pad once the Checker is built and the dropper is at Lv3): a mechanical arm hammers flagged toys back to 100%.
  - **Magic Maker** (pad once the Repairer is built and the dropper is at Lv4): a star arch. Each toy gets a visible burst of Christmas magic and ×1.5 value.
- **Decor pads** for this room: Floor, Workbench, Toy Shelves, Walls, Windows, Lanterns, Roof. They are cosmetic only and appear a few at a time after dropper Lv2.
- **Next conveyor:** once the Checker, Repairer and Magic Maker are all built, the **Wrapping Belt** pad appears. Buying it raises the wrapping belt and the clear transfer tube. From then on, finished toys visibly travel through the tube instead of the end chute.

### 3.2 Wrapping (hand job: **wrap the gift**)
- Toys arrive by tube and stop at the wrap table. Tap the toy to start a quick 3-step action, about 2 s, not a minigame:
  1. **Fold**: drag or tap, and the paper closes around the toy.
  2. **Tape**: tap the seal.
  3. **Ribbon**: tap, and the bow pops on.
- The toy becomes a box in random paper, with a ribbon and a coloured tag. It rolls on and earns ×2. Until the sorting room exists, it sells at the belt-2 end chute.
- After **5 wrapped gifts**, the **Hire Toy Turner** pad appears. An elf walks from the elf door to the Turn Gate and starts turning toys.
- **Wrapping belt upgrades** are bought on the belt: Faster Belt, Gold Ribbon (×1.25), Bigger Paper Rolls (wrapping 30% faster, by hand or by elf), Glitter Paper (×1.25).
- **Decor pads:** Floor, Paper Racks, Ribbon Wall, Walls, Windows, Fairy Lights, Roof.
- The **Sorting Room** pad appears once the Toy Turner is hired.

### 3.3 Sorting (hand job: **send each gift down the matching chute**)
- Wrapped gifts arrive at the sorter with a coloured tag. Tap the chute button (or chute mouth) that matches the tag, and the gift drops into that clear tube. A wrong colour gives a soft "bonk" and the gift stays put, with no penalty.
- The sorter starts with **Red and Green** chutes, and tags only use the chute colours you own. Sorted gifts earn ×1.5. Until a bay exists for a colour, its tube ends in a sell bin.
- After **5 sorted gifts**, **Hire Wrapping Elf** appears.
- **Sorter upgrades** are bought on the sorter: Blue Chute, Gold Chute, and Twin Hopper (sorts 30% faster). The Blue and Gold chutes let you feed more loading bays.
- **Decor pads:** Floor, Tag Board, Walls, Windows, Star Lamps, Roof.
- The **Sleigh Loading** pad appears once the Wrapping Elf is hired.

### 3.4 Sleigh Loading (hand job: **load the sleigh**)
- The **Sleigh Loading** pad builds the stable floor, Bay 1 (Red), the Red sleigh, its reindeer team and the big front doors.
- Sorted gifts drop onto each bay's pile. **Tap the pile** and one gift arcs into the sleigh's sack. The sacks visibly fill: 5 fill stages and a percentage on a small sign. Loaded gifts earn ×1.5.
- Each sleigh holds **30 gifts** (draft). A full sleigh glows, its bells jingle, and its bay stops taking gifts. Its tube then sells to the bin instead.
- After **5 loaded gifts**, **Hire Sorting Elf** appears.
- **Bay pads:** Bay 2 (Green), Bay 3 (Blue, needs Blue Chute), Bay 4 (Gold, needs Gold Chute). Each one brings its pile, sleigh and reindeer team.
- **Hire Loading Elf** is the final hire. It appears once the Sorting Elf is hired, you own 2 bays and you have loaded 20 gifts by hand. After that, you can step back and watch everything run.
- **Decor pads:** Straw Floor, Hay Bales, Harness Rack, Walls, Windows, Lanterns, Roof, Christmas Tree.

## 4. The ending

- **Trigger:** all four bays are built and all four sleighs are full.
- **The sequence**, server-driven so other players can watch, with the client camera following:
  1. The music swells and the big doors slide open onto the snowy field.
  2. The reindeer teams trot out one by one, Red first, and the sleigh bells ring.
  3. Each team runs up a short slope and lifts off in a gentle climbing arc with a sparkle trail.
  4. The camera stays in the workshop doorway and watches the last sleigh shrink into the snowy sky.
  5. Title card: **"Merry Christmas! The workshop is complete."** It shows your total time and gifts made.
- That is game complete. There is no flying the sleigh, no delivery missions and no chore after takeoff. The player may walk around their finished workshop. An optional **"Start a New Christmas"** button resets the plot and adds a gold star to the plot sign. It is not a new chore.

## 5. Elves

- Hired elves walk out of the elf door to their station's work spot and play a working animation at their job: turning toys, folding paper, pulling sorter levers, or tossing gifts.
- Elf work rates (draft): turner 1.0 s, wrapper 1.6 s, sorter 0.9 s, loader 0.8 s. Upgrades of that room speed them up.
- Elves are segmented low-poly characters (head with ears, hat, body, arms, legs) animated in code through Motor6D, so no animation upload is needed.
- An elf stops working only if the line is empty, and taps its foot while it waits.

## 6. Feel and polish

- **Pads:** a green neon ring, a soft glow and a price on a SurfaceGui. The price turns red when you cannot afford it. A pad appears with a pop and plays a bright chime when bought.
- **Payouts:** floating "+$" numbers, a coin "ching" at 0.3 volume, and a money counter that ticks up.
- **Guidance:** a small objective line at the top ("Tap the train to turn it!") and a pulsing arrow to the next affordable pad.
- **Sounds** stay quiet (about 0.3): belt hum, toy click, paper rustle, sorter clunk, sleigh bells, reindeer snorts.
- **Art bar:** no plain boxes or primitives. Every visible machine, toy, character and building piece is a modelled mesh from `art3d`. Part-built builders exist only as fallbacks.

## 7. Saving

DataStore `SWT_Save_v1`, keyed `u_<userId>`. It stores money, owned pads, upgrade levels, hires, counters (wraps, sorts, loads by hand), sleigh fills, completion and stars. The game autosaves every 60 s and on leave. Every snapshot has a rising serial, so stale loads never overwrite fresh state. DataStore is off in Studio unless API access is on, so real saving is tested only in a published game.

## 8. First expansion: the Toy-Making Floor (not in the base build)

A second floor above Dept 1, reached by stairs that appear from a pad. There you build toys from scratch: shape the body, fit the wheels, paint, then send the toy down a clear tube into the dropper's spout, replacing the dropper's ready-made toys. Each step is learned by hand, then handed to an elf. The base game stays unchanged. Code hook: `LineService` accepts items from any feeder track, and the dropper is one feeder, so the floor adds a new feeder.

## 9. Monetization

Last, after the game is fun. None in the base build.
