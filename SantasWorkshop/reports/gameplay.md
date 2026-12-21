# gameplay report (M1)
## Status
Everything in my brief is implemented. `tools/lint.sh` reports 0 errors in my files (the whole-src run now fails only in the newly generated Config/Art/Characters.luau and Machines.luau, which are not mine), and `tools/test.sh` passes every test, mine and the others'. Nothing has run inside Roblox yet, because M1 has no Studio. I did not commit anything.
## Files (gameplay-owned)
- Server: StationService, ElfService, EndingService
- Shared: Rig (pure poses plus Motor6D helpers), Sounds (all ids are ""; includes ui's UIClick/Toast/Objective), and **StationLogic, which is new**: pure station rules for turning, wrap validation and looks, chutes, tag colours, work factors, sack stages, pile slots, rate buckets and takeoff timing
- Client: Interact, WrapGame, SortGame, Ending, Effects, Animate. Client modules read State only through `HUD.onState`.
- Tests: qa/tests/stationlogic.test.luau, qa/tests/rig.test.luau
## What works (by design, untested in Roblox)
- **Turn.** The toy is held at the Turn stop. Each tap turns it 90 degrees: the logical facing changes at once and the visible yaw catches up at 720 deg/s. A tap that comes too early is queued (one at most). Checker flags damaged toys and shows a red flag. Repairer's sensor fires 0.3 s early so the hammer lands on the toy, then clears the damaged look with `setDamagedLook(false)`. Magic adds an aura.
- **Wrap.** The client sends WrapStart, then WrapStep 1..3 (Fold, Tape, Ribbon). The server enforces step order and the 12 s timeout, and finishes no sooner than `Value.wrapMinSeconds`. The toy is then replaced by a GiftBox in the chosen paper, ribbon and tag colours.
- **Tag colour (Lead rule).** Tags come from `Value.chutes` minus any chute whose bay is built and whose sleigh is full (`StationLogic.tagColors`). If every chute is excluded, all chutes are allowed.
- **Sort.** The gift is held at the end of Tube2. SortGame shows a tag card and a button per chute. A wrong chute plays a bonk. A right chute sends the gift down the `Sort<C>` tube.
- **Bays.** A gift goes on the pile if its bay is built, the pile is below pileMax and the sleigh isn't full; otherwise it sells at the sort bin. Each Load tap moves `Value.perTap` gifts in an arc into the sack. The sack has 5 stages and a FillSign shows the percent. A full sleigh glows and rings its bells.
- **Elves.** A hired elf comes out of the ElfDoor (which swings on its Hinge anchor), walks the ElfPath to its WorkSpot, and works at `Value.elfSeconds`. Elves never count toward the by-hand counters.
- **Ending.** The doors slide open. Teams leave Red first, 3 s apart: they trot the runway, then climb with sparkle trails. The owner's camera follows, then the title card shows time, gifts made and stars. "Start a New Christmas" clears the save (stars and totals kept), adds a star, then calls PlotService.restart and teleportHome. Gold stars hang over the plot sign via the `Stars` plot attribute.
- **Upgrade reading.** Upgrades are read only through Value helpers (chutes, perTap, workMult, elfSeconds, wrapMinSeconds, payout). If Value is missing, StationLogic reads the same fields directly; it never parses upgrade names, so economy's switch to Bow Machine / Shiny Tags is safe.
## FACT (checked by running something)
- Lint: 0 errors in all gameplay files. The whole-src run was also 0 before Config/Art/{Characters,Machines}.luau appeared; those two now have 33 type errors (artist-owned). All 6 test files PASS.
- stationlogic tests cover:
  - turning to 0 from 90, 180 and 270
  - wrap order, timeout and minimum time
  - 400 random wrap looks: paper is never the tag colour and the ribbon is never the paper colour
  - chutes from `chute` or `unlock` fields; names are not parsed
  - tagColors excludes a built bay whose sleigh is full, keeps unbuilt bays, and falls back to all chutes
  - work fields multiply (0.85 × 0.7 = 0.595)
  - perTap, sack stages, pile slots (unique and on the platform), rate buckets
  - flight path is monotonic with no jump in speed
- rig tests check that every pose is finite, the walk and trot gaits are correct, and the Repairer strike reaches the artist's angles (Shoulder +9.5°, Elbow -3.25° about Z).
- Every part and anchor name my code uses exists in today's export/*.json manifests (checked with a script).
## CALC
- Wrap minimum is 1.2 s by default. With Bow Machine and Bigger Paper Rolls it is 1.2 × 0.85 × 0.7 = 0.71 s. The client spaces steps 0.42 s apart (1.26 s for three), so the server's deferred finish only matters for scripted clients.
- Repairer sensor sits 10 studs/s × 0.3 s = 3 studs before the Strike anchor, and the slam lands 0.31–0.34 s after the strike starts.
- Pile is 12 gifts in 13 slots per bay. Up to 48 pile gifts are clones, not line items, so they don't count toward LineService's MaxItems of 40.
## OPINION
- Wrapping in three taps feels right for "quick, not a minigame". Sorting with buttons plus tapping the chute parts should work on touch.
- Without sounds the game will feel flat. Sounds is the first thing to fill in M2.
## NOT done / NOT tested
- Nothing has run in Roblox. Untested:
  - Motor6D axis conventions for Elf and Reindeer (assumed: +X rotation swings a hanging limb toward -Z)
  - ElfDoor swing direction
  - camera cinematic framing and FOV
  - BillboardGui sizes
  - the ★ glyph in FredokaOne
  - Touch input
- All sound ids are "", so the game is silent.
- No load or perf test of Effects/Animate. Culling is at 180 studs.
- When an ElfDoor is bought live, the door waits 0.7 s for BuildService's rise before it swings. This is a guess at the rise length.
## Requests (TRACKER)
- systems (FYI): plot attribute `Stars` and the StarsGui billboard. Systems may fold this into the sign text instead.
- economy (FYI): which Value helpers gameplay reads, and the tag-colour rule.
- artist-machines (FYI): keep Repairer's meta.anim and joint names, plus the part and anchor names listed in TRACKER.
## Contract points I think are wrong
1. "distance ≤24 from Layout.WorkSpots[job]" does not work for Load, because there are 4 bays. I validate against `Layout.Bays[color].stand`. The contract should say this.
2. `detach` items still count toward LineService MaxItems (40), and four full piles hold 48 gifts. Piles need to be clones (that's what I do), or the contract should say detached items are exempt.
3. `playTime` is only brought up to date by `DataService.save`, so the ending has to call save (which yields) to get an accurate time. A live `DataService.playTime(player)` getter would be cleaner.
4. The New Christmas star on the plot sign has no owner in the contract. I took it, as a billboard over WorldService's sign. The contract should name one owner.
