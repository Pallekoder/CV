# Santa's Workshop Tycoon: Economy

Owner: economy. Every number in the game comes from the DATA section of `qa/sim/model.py`.
`python3 qa/sim/model.py --export` writes `src/ReplicatedStorage/Shared/Config/Catalog.luau`;
`--check` fails if the file on disk differs; `--tables` prints the tables below. `Shared/Value.luau`
does the payout maths and is pinned to the Python mirror by the same golden numbers
(`qa/tests/value.test.luau` and `selftest()` in the sim).

Lead decisions built in (rev 2): the tag rule (section 3), value effects on every non-chute upgrade, and
90-gift sleighs so loading is a real job from Sleigh Loading until the Loading Elf.

## 1. Result (FACT: sim output, `python3 qa/sim/model.py --seeds 40`)

Seed 1, greedy player with decor (cheapest non-decor item first; decor when it costs < 40% of that item):

| Time | Event | Price | Income $/min |
|---|---|---|---|
| 0:11 | first payout (+$5), 8.2 s after the dropper is built | | |
| 0:19 | first paid purchase: Dropper Lv2 | $15 | 20 |
| 5:28 | Magic Maker | $200 | 186 |
| 9:13 | **Wrapping Belt** (dept 2) | $550 | 392 |
| 9:58 | Hire Toy Turner | $250 | 408 |
| 21:54 | **Sorting Room** (dept 3) | $3,800 | 2,117 |
| 22:56 | Hire Wrapping Elf | $2,100 | 2,272 |
| 38:02 | **Sleigh Loading** (dept 4, Red bay): you load by hand | $13,000 | 5,128 |
| 39:20 | Hire Sorting Elf | $6,000 | 4,760 |
| 42:26 | Green Bay | $12,000 | 6,045 |
| 50:25 | Blue Bay | $18,000 | 9,262 |
| 50:10 / 51:26 | Red / Green sleighs full (you loaded them) | | |
| 52:23 | Hire Loading Elf (the last hand job ends) | $20,000 | 10,083 |
| 55:14 | Blue sleigh full (the elf loaded it) | | |
| 67:33 | Gold Bay (last purchase) | $26,000 | 10,500 |
| 69:57 | **Ending**: the Gold sleigh fills in 2.4 min, all four full | | |

Spread over 40 seeds (min / median / max, minutes): Belt2 8.9 / 9.2 / 9.5, SortRoom 21.0 / 21.7 / 22.1,
LoadRoom 36.5 / 37.3 / 38.1, HireLoader 50.7 / 51.8 / 52.8, ending 66.7 / 68.5 / 70.0, finale (last purchase
to ending) 2.4 / 2.4 / 2.4, longest wait between purchases 3.0 / 3.3 / 3.7, longest time with nothing
affordable 3.0 max, longest stretch without a hand action from Sleigh Loading to the Loading Elf 0.7 max.
First paid purchase 19-20 s for every seed.

Variants (seed 1): no decor ever 49.8 min (decor is never required); slow hands (every hand job x1.5)
72.5 min; only the upgrades some pad requires 150.6 min; old random tags (before the rule) 78.3 min.

Where the money goes (seed 1, $314k spent, $367k earned): gameplay pads $102k, upgrades $125k, decor $88k
(28 pads: $0.6k in dept 1, $3.8k in dept 2, $20k in dept 3, $63k in dept 4).

## 2. How the sim models play

- **Items** flow dropper, Turn Gate, belt 1, tube 1, Wrap stop, belt 2, tube 2, Sorter, chute, bay pile,
  sleigh, with transit = track length / belt speed. Queues have physical caps (2.8-stud gap): 3 toys between
  spout and gate (the dropper then stalls), about 38 between gate and wrap table, about 22 between table and
  sorter, 40 items per plot on tracks, `pileMax` gifts per bay pile (extra gifts sell in the bin).
- **The player is one worker.** Hand times: turn 0.8 s per toy (10% need two taps), wrap 2.0 s, sort 0.8 s,
  load 1.0 s per tap. With two hand jobs the player batches: stays while there is work, walks to the other
  station when its backlog reaches a batch (3 toys at the gate, 6 elsewhere) or after 4 s idle. Walks cost
  3.0 s (turn to wrap), 2.0 s (wrap to sort), 2.5 s (sort to load), 1.5 s between bays. Buying costs a 4 s
  walk to the pad (2.5 s for a machine upgrade) and the line keeps running, and stalling, meanwhile.
- **Elves** walk in for 6 s and then work at `Rates.elf` x the room's `work` upgrades.
- **Opening**: 1.4 s to the Belt pad, 0.6 s rise, 0.6 s to the Dropper pad, 0.6 s rise, 1 s to the turn
  spot, 1 s to read "Tap the train" before the first turn. The first 3 toys are never damaged (`damageGrace`).

## 3. Payout and tags

`Value.payout(item, stage, state)` = round(toy value x condition x magic x stage multipliers), at least $1.

- Condition: fine or repaired 1; damaged and flagged by the Checker `damagedFlagged` 0.5; damaged
  unchecked `damagedUnchecked` 0.25. The Repairer fixes flagged toys (`repaired = true` or `damaged = false`).
- Magic Maker x1.5. `belt2End`: x`wrap` 2 x WrapBelt `mult` upgrades (if wrapped). `sortBin`: also
  x`sort` 1.5 x Sorter `mult` upgrades (`Value.sortMult`). `loaded`: also x`load` 1.5 x Loader `mult`
  upgrades. Upgrades count as owned at sale time.
- Examples: Toy Train $5; damaged unchecked $1; flagged $3. Magic Jack-in-the-Box: wrapped $114 (all wrap
  upgrades $236), sorted $424 with Shiny Tags, loaded $914 with every upgrade.
- New toys mix by weight: the i-th unlocked toy has weight i.
- **Tag rule (adopted):** at wrap time a gift's tag colour is drawn uniformly from the owned chutes whose
  bay is not built yet (that tube sells in the bin) or whose sleigh is not full; if none, from every owned
  chute. `Value.tagColors(state, sleighFill)` / `Value.pickTag(state, sleighFill, r)` implement it.

## 4. Tables

### Toys

| Toy | Value | Unlocks at |
|---|---|---|
| Toy Train (`ToyTrain`) | $5 | Dropper Lv1 |
| Teddy Bear (`TeddyBear`) | $8 | Dropper Lv3 |
| Rocking Horse (`RockingHorse`) | $12 | Dropper Lv5 |
| Toy Robot (`ToyRobot`) | $18 | Dropper Lv7 |
| Toy Plane (`ToyPlane`) | $26 | Dropper Lv9 |
| Jack-in-the-Box (`JackInTheBox`) | $38 | Dropper Lv11 |

### Gameplay pads

| Order | Pad id | Name | Price | Dept | Kind | Requires |
|---|---|---|---|---|---|---|
| 1 | `Belt1` | Conveyor Belt | $0 | 1 | belt | - |
| 2 | `Dropper` | Toy Dropper | $0 | 1 | machine | Belt1 |
| 3 | `Checker` | Damage Checker | $40 | 1 | attachment | Dropper, Dropper Lv2 |
| 4 | `Repairer` | Repairer | $100 | 1 | attachment | Checker, Dropper Lv3 |
| 5 | `Magic` | Magic Maker | $200 | 1 | attachment | Repairer, Dropper Lv4 |
| 6 | `Belt2` | Wrapping Belt | $550 | 2 | belt | Checker, Repairer, Magic |
| 7 | `HireTurner` | Hire Toy Turner | $250 | 1 | hire | Belt2, wrapsByHand 5 |
| 8 | `SortRoom` | Sorting Room | $3,800 | 3 | room | HireTurner |
| 9 | `HireWrapper` | Hire Wrapping Elf | $2,100 | 2 | hire | SortRoom, sortsByHand 5 |
| 10 | `LoadRoom` | Sleigh Loading | $13,000 | 4 | room | HireWrapper |
| 11 | `HireSorter` | Hire Sorting Elf | $6,000 | 3 | hire | LoadRoom, loadsByHand 5 |
| 12 | `BayGreen` | Green Bay | $12,000 | 4 | bay | LoadRoom |
| 13 | `BayBlue` | Blue Bay | $18,000 | 4 | bay | BayGreen, Sorter Lv1 |
| 14 | `HireLoader` | Hire Loading Elf | $20,000 | 4 | hire | HireSorter, BayGreen, loadsByHand 20 |
| 15 | `BayGold` | Gold Bay | $26,000 | 4 | bay | BayBlue, Sorter Lv2 |

### Decor pads (cosmetic, never required)

| Pad id | Name | Price | Requires |
|---|---|---|---|
| `D1_Floor` | Plank Floor | $30 | Dropper, Dropper Lv2 |
| `D1_Workbench` | Workbench | $40 | Dropper, Dropper Lv2 |
| `D1_Shelves` | Toy Shelves | $60 | D1_Workbench, Checker |
| `D1_Walls` | Workshop Walls | $75 | D1_Floor, Dropper Lv3 |
| `D1_Lights` | Lanterns | $90 | D1_Walls |
| `D1_Windows` | Frosty Windows | $110 | D1_Walls |
| `D1_Roof` | Snowy Roof | $150 | D1_Walls, Dropper Lv4 |
| `D2_Floor` | Candy Tile Floor | $275 | Belt2 |
| `D2_Racks` | Paper Racks | $330 | Belt2 |
| `D2_Walls` | Wrapping Room Walls | $450 | D2_Floor, HireTurner |
| `D2_Ribbon` | Ribbon Wall | $550 | D2_Walls |
| `D2_Lights` | Fairy Lights | $600 | D2_Walls |
| `D2_Windows` | Frosty Windows | $700 | D2_Walls |
| `D2_Roof` | Snowy Roof | $900 | D2_Walls |
| `D3_Floor` | Stone Floor | $2,100 | SortRoom |
| `D3_TagBoard` | Tag Board | $2,500 | SortRoom |
| `D3_Lights` | Star Lamps | $3,100 | HireWrapper |
| `D3_Walls` | Sorting Room Walls | $3,500 | D3_Floor, HireWrapper |
| `D3_Windows` | Frosty Windows | $4,200 | D3_Walls |
| `D3_Roof` | Snowy Roof | $4,900 | D3_Walls |
| `D4_Hay` | Hay Bales | $5,000 | LoadRoom |
| `D4_Floor` | Straw Floor | $6,000 | LoadRoom |
| `D4_Harness` | Harness Rack | $7,000 | HireSorter |
| `D4_Walls` | Stable Walls | $8,000 | D4_Floor, BayGreen |
| `D4_Windows` | Frosty Windows | $8,500 | D4_Walls |
| `D4_Lights` | Lanterns | $9,000 | D4_Walls, BayBlue |
| `D4_Tree` | Christmas Tree | $10,000 | BayBlue |
| `D4_Roof` | Snowy Roof | $9,500 | D4_Walls, HireLoader |

### Upgrades: Dropper (level 1 = base machine)

| Level | Name | Price | Effect |
|---|---|---|---|
| 1 | Toy Dropper | $0 | interval=3.0, addToy=ToyTrain |
| 2 | Oiled Gears | $15 | interval=2.6 |
| 3 | Teddy Bear Mould | $60 | addToy=TeddyBear |
| 4 | Bigger Cogs | $140 | interval=2.3 |
| 5 | Rocking Horse Mould | $320 | addToy=RockingHorse |
| 6 | Steam Boiler | $700 | interval=2.0 |
| 7 | Toy Robot Mould | $1,500 | addToy=ToyRobot |
| 8 | Twin Pistons | $3,000 | interval=1.8 |
| 9 | Toy Plane Mould | $8,500 | addToy=ToyPlane |
| 10 | Turbo Spout | $16,000 | interval=1.6 |
| 11 | Jack-in-the-Box Mould | $24,000 | addToy=JackInTheBox |

### Upgrades: WrapBelt (starts at level 0)

| Level | Name | Price | Effect |
|---|---|---|---|
| 1 | Bow Machine | $450 | work=0.85, mult=1.15 |
| 2 | Gold Ribbon | $1,100 | mult=1.25 |
| 3 | Bigger Paper Rolls | $2,400 | work=0.7, mult=1.15 |
| 4 | Glitter Paper | $6,500 | mult=1.25 |

### Upgrades: Sorter (starts at level 0)

| Level | Name | Price | Effect |
|---|---|---|---|
| 1 | Blue Chute | $5,000 | chute=Blue, unlock=ChuteBlue |
| 2 | Gold Chute | $11,000 | chute=Gold, unlock=ChuteGold |
| 3 | Shiny Tags | $22,000 | mult=1.2 |

### Upgrades: Loader (starts at level 0)

| Level | Name | Price | Effect |
|---|---|---|---|
| 1 | Toss Two | $8,000 | perTap=2, mult=1.15 |
| 2 | Jingle Bells | $14,000 | mult=1.25 |

### Mult

| Key | Value |
|---|---|
| damagedUnchecked | 0.25 |
| damagedFlagged | 0.5 |
| repaired | 1.0 |
| magic | 1.5 |
| wrap | 2 |
| sort | 1.5 |
| load | 1.5 |

### Rates

| Key | Value |
|---|---|
| turnHand | 0.25 |
| wrapMinSeconds | 1.2 |
| sortHand | 0.25 |
| loadHand | 0.3 |
| elf | { turner = 1, wrapper = 1.6, sorter = 0.9, loader = 0.8 } |
| elfWalkSpeed | 10 |
| beltSpeed | { Belt1 = 10, Belt2 = 8, Tube = 14, Sort = 14 } |
| itemGap | 2.8 |
| damageChance | 0.25 |
| damageGrace | 3 |
| facing | { { angle = 90, chance = 0.45 }, { angle = 270, chance = 0.45 }, { angle = 180, chance = 0.1 } } |
| toyWeightStep | 1 |
| startChutes | { "Red", "Green" } |
| sleighCapacity | 90 |
| pileMax | 12 |


## 5. Reasoning in short

- **Income curve.** From $81/min (a train every 3 s) to about $10k/min at the end: toys x4.6, dropper speed
  x1.9, checker/repairer x1.23, magic x1.5, wrap x2 x2.07, sort x1.5 x1.2, and loaded gifts a further
  x2.16. Each department pad costs 1.4-2.4 minutes of the income at the time (Belt2 $550 at $392/min,
  SortRoom $3.8k at $2.0k, LoadRoom $13k at $5.5k); the machine upgrades in between take the rest.
- **Cheapest-first decides the order**, so prices put the path in the right order: the first three hires
  are cheap (bought 0.8-1.3 min after their room opens); phase 4 is a ladder of $6-26k items (HireSorter 6, Toss Two 8, Green Bay
  12, Jingle Bells 14, Lv10 16, Blue Bay 18, Hire Loading Elf 20, Shiny Tags 22, Lv11 24, Gold Bay 26), so
  the bays come before the sleighs run out and the Loading Elf comes before the last bay.
- **Sleighs hold 90.** With the tag rule a lone last sleigh gets every gift: 90 gifts at 1.6 s each is
  2.4 min, the finale. Earlier sleighs share the flow with the other open colours (Red fills in 12 min,
  Green in 9, Blue in 5), and the player loads from Sleigh Loading until the Loading Elf with no gap over 0.7 min.
  Loaded gifts earn x2.16 more, so each bay now raises income while its sleigh fills.
- **Every upgrade earns.** Switching an effect off (same price, 20 seeds) moves the ending by: Bow Machine
  +9.7 min, Gold Ribbon +15.4, Bigger Paper Rolls +8.3, Glitter Paper +11.5, Shiny Tags +1.9, Toss Two
  +1.9, Jingle Bells +2.2. Pure speed upgrades moved it 0.0-0.2 min, because once elves work the dropper
  is the slowest step; the wrap upgrades keep their `work` speed-up for the hand job's feel.
- **Decor fills the waits.** Each room's decor unlocks a few pads at a time and costs 10-40% of the next
  item, so there is almost always something to buy. Dept 4 decor is gated on LoadRoom, HireSorter,
  BayGreen, BayBlue and HireLoader so some is left for the stretch before the Gold Bay.

## 6. Known weaknesses (numbers from the sim)

- From the Blue sleigh filling (55:14) to the Gold Bay (67:33) every gift is Gold-tagged and sells in the
  Gold tube's bin (the rule includes colours with no bay yet), so income dips from $9.6k/min to $4.7-7.2k
  (seed 1). The whole line is automated then; the player buys Shiny Tags, Lv11 and decor (waits 3.3 min max).
- Dept 4 decor is $63k of the $88k decor bill; a player who skips decor finishes at 50 min.
- **First payout** is 8.2 s after the dropper is built but 11.4 s after spawn (two pad walks, two rise
  animations, 1 s reading). It needs Belt 1 at 10 studs/s; at 8 studs/s it is 9.6 s / 12.8 s.

## 7. Catalog schema notes (for consumers)

- `Upgrades[machine][n]` effect fields: `interval` (Dropper s per drop from this level on), `addToy` (toy id),
  `mult` (value x of the room's stage: WrapBelt wrapped, Sorter sorted, Loader loaded), `work` (job seconds x,
  hand and elf), `chute` (adds a sorter/tag colour), `unlock` (a `Layout.UnlockBuilds` key: `ChuteBlue`,
  `ChuteGold`), `perTap` (gifts per load tap), `beltSpeed` (Belt2 studs/s from this level on; unused now).
  Dropper level 1 = base; the others start at 0.
- `Rates` beyond the contract list: `sortHand`, `loadHand` (min s between taps, like `turnHand`),
  `wrapMinSeconds` (min s for a whole wrap, x WrapBelt `work`), `elfWalkSpeed`, `itemGap`, `facing`,
  `toyWeightStep`, `startChutes`, `pileMax` (overflow sells in the bin at `sortBin`), `damageGrace`
  (the first N toys of a fresh plot are never damaged). The timing keys are anti-autoclick minimums, not
  the human pace the sim assumes.
- Extra exports: `Bays` (colour -> pad, in bay order) and `Hires` (job -> hire pad).
- `Value.luau` helpers: `payout`, `raw`, `toyBase`, `quality`, `wrapMult`, `sortMult`, `loadMult`,
  `dropperInterval`, `unlockedToys`, `pickToy`, `pickFacing`, `chutes`, `tagColors`, `pickTag`, `perTap`,
  `workMult`, `elfSeconds`, `wrapMinSeconds`, `beltSpeed`, `requiresMet`, `visiblePads`, `nextUpgrade`,
  `bayPad`, `allSleighsFull`.
