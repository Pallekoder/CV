# economy report (M1, rev 2: Lead decisions applied)

## Status
DONE. All four decisions are built in; all pacing targets met over 40 seeds; Catalog re-exported
(`--check` passes); tests green; my files lint 0 errors.

## Files touched
qa/sim/model.py, Shared/Config/Catalog.luau (generated), Shared/Value.luau, qa/tests/value.test.luau,
design/ECONOMY.md, this file. draft_sim.py untouched.

## What changed (fields others read)
- Tag rule: a gift's tag is drawn from owned chutes whose bay is not built or whose sleigh is not full
  (fallback: all chutes). Use `Value.tagColors(state, sleighFill)` / `Value.pickTag(state, sleighFill, r)`.
- Upgrades without effect now carry value:
  - WrapBelt 1 "Bow Machine" $450: work 0.85, mult 1.15 (replaces Faster Belt; no `beltSpeed` left).
  - WrapBelt 3 "Bigger Paper Rolls" $2.4k: work 0.7, mult 1.15.
  - Sorter 3 "Shiny Tags" $22k: mult 1.2 on sorted (replaces Twin Hopper; new `Value.sortMult`, included in
    `payout` from `sortBin` on).
  - Loader 1 "Toss Two" $8k: perTap 2, mult 1.15. Loader 2 "Jingle Bells" $14k: mult 1.25.
- `Rates.sleighCapacity` 30 -> 90. Retuned prices (full list in ECONOMY.md section 4):
  - pads: LoadRoom 13k, HireSorter 6k, BayGreen 12k, BayBlue 18k, HireLoader 20k, BayGold 26k;
  - Dropper Lv10 16k, Lv11 24k; Sorter chutes 5k / 11k;
  - D4 decor 5k-10k (D4_Tree requires BayBlue).
- Unchanged: `damageGrace` 3; `unlock` ChuteBlue/ChuteGold; decor ids as in Layout.

## What works
- FACT `python3 qa/sim/model.py --seeds 40`: ALL TARGETS MET.
  - Seed 1: first payout 8.2 s after the dropper is built (11.4 s after spawn), first paid purchase 19.4 s,
    Wrapping 9.2 min, Sorting 21.9, Loading 38.0, Loading Elf 52.4, Gold Bay 67.6, ending 70.0.
  - 40 seeds (min/median/max): Belt2 8.9/9.2/9.5, SortRoom 21.0/21.7/22.1, LoadRoom 36.5/37.3/38.1,
    HireLoader 50.7/51.8/52.8, ending 66.7/68.5/70.0.
  - Finale (last purchase to ending) 2.4 min in every seed. Longest stretch without a hand job between
    Sleigh Loading and the Loading Elf: 0.7 min max. Longest wait between purchases 3.7 max; nothing
    affordable 3.0 max.
- FACT variants (seed 1): no decor 49.8 min; slow hands x1.5 72.5; required upgrades only 150.6; old random
  tags 78.3.
- FACT every upgrade matters. Switching each effect off at the same price (20 seeds) delays the ending by:
  Bow Machine +9.7 min, Gold Ribbon +15.4, Bigger Paper Rolls +8.3, Glitter +11.5, Shiny Tags +1.9,
  Toss Two +1.9, Jingle Bells +2.2. None is needed to open a room.
- FACT `bash tools/test.sh`: all PASS (value.test 605 checks, including tag-rule and golden payout vectors).
  `tools/lint.sh` on Value.luau, Catalog.luau and value.test.luau: 0 errors.

## NOT done / NOT tested
- No playtest (M2). Buyer policy, hand and walk times are assumptions.
- `tools/lint.sh src` fails with errors in Config/Art/Characters.luau and Config/Art/Machines.luau
  (`tint` property type). Those are not my files; they changed while I worked.

## Where I think the design is still weak (numbers from the sim)
1. Between the Blue sleigh filling (55:14) and the Gold Bay (67:33), every tag is Gold. With no Gold bay yet,
   those gifts sell in the bin, so income dips from $9.6k to $4.7-7.2k/min (seed 1). The line is fully
   automated, and the player buys Shiny Tags, Lv11 and decor (waits 3.3 min max). If that feels flat, a
   cheaper BayGold would shorten it but also shortens the game (the ending sits at the low end, 66.7-70).
2. Dept 4 decor is $63k of the $88k decor bill. Without decor the game ends at 49.8 min.
3. First payout < 10 s holds from the dropper going live, not from spawn (11.4 s). It needs Belt1 at 10
   studs/s.
