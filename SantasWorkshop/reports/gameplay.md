# gameplay report (M1 + critic fix round)
## Status
Every M1 gameplay item and every critic item addressed to gameplay is done. `tools/lint.sh` reports 0 errors across all of src, and `tools/test.sh` passes all 6 test files. Nothing has run in Roblox yet, and I did not commit anything.
## Files (gameplay-owned)
- Server: StationService, ElfService, EndingService. Client: Interact, WrapGame, SortGame, Ending, Effects, Animate. Client modules read State only through `HUD.onState`.
- Shared: Rig (pure poses plus Motor6D helpers), Sounds (every id ""), and **StationLogic (new)**: pure rules for turning, wrapping, chutes, tagColors, work factors, sacks, pile slots, rate buckets and takeoff timing. Tests: qa/tests/stationlogic.test.luau, qa/tests/rig.test.luau.
## Fix round (qa/reviews/code-integration.md)
- **P2-1 wrong-chute feedback:** the server now sends SortState ids as `tostring(item.id)`. SortGame and WrapGame compare with `tostring` on both sides.
- **P2-2 TurnGate arm:**
  - StationService sets the gate's `GateOpenDeg` (from the artist's `meta.arm.openDeg`, -88) and its `GateOpen` attribute: false while a toy waits (lamp red), true on release (lamp green), back to false 0.8 s later.
  - Animate eases the `Arm` segment about the `Hinge` anchor (Z axis) toward that angle.
- **P2-4:** StationService and ElfService now also reset on `PlotService.Cleared`.
- **P2-6:** elf name tags now use the Elf manifest's `Above` anchor.
- **P2-7 completed rejoin:** after Ready, EndingService restores the end state:
  - sleighs, shafts and reindeer are hidden (attribute `Hidden`; Animate skips them) and their lights, emitters and billboards are off
  - the big doors are swung open instantly
  - the line keeps running and gifts sell at the bay bins
- **Big doors (artist-buildings):** each BigDoorLeaf now swings 90 degrees outward about its outer hinge (`HingeL`/`HingeR`, whichever is farther from the plot centre line). The swing direction is picked so the leaf ends on the -Z (takeoff field) side. Old art without hinge anchors falls back to sliding. The doors open over 3 s in the ending and instantly on a completed rejoin.
- **P2-8 Turn reach:** I took this in StationService and claimed it in TRACKER, so systems doesn't also change Layout. A Turn is accepted within 30 studs of the stand, or within 24 of the waiting toy.
- **Tunic:** the turner elf is now ORANGE. A test checks that no tunic is TRED (the hat and shoes are red).
- **P1-2 sorter hold:** the Sort stop is registered at the live Tube2 length (`LineService.getPath(...):length()`), so moving the hold to the manifest anchors needs no gameplay change. No gameplay code uses the old SORT_HOLD constant.
## Earlier M1 work (unchanged)
- **Turn, Checker, Repairer and Magic stations.**
  - Repairer fires 0.3 s early, and its strike uses the artist's Z-axis angles (Shoulder +9.5°, Elbow -3.25°).
- **Wrap.** Three steps; the server checks step order and the minimum time (`Value.wrapMinSeconds`).
- **Tag colours.** Drawn from `Value.chutes` minus any chute whose bay is built and whose sleigh is full.
- **Sort and bays.** Gifts are sorted, piled and loaded. Each tap loads perTap gifts into sacks with 5 fill stages; a full sleigh glows.
- **Elves.** Hired elves come out through the ElfDoor and walk to their spot. Elves never count toward the by-hand counters.
- **Ending.** The ending sequence plays and the title card shows. New Christmas uses PlotService.restart, and gold stars hang over the plot sign through the `Stars` attribute.
## FACT
- Lint: 0 errors across all of src. Tests: 6/6 PASS. stationlogic and rig tests now also cover tagColors, generic upgrade reading, Repairer strike angles and tunic contrast.
- The part and anchor names used are present in export/*.json: TurnGate `Arm`/`Hinge`/`meta.arm`, BigDoorLeaf `HingeL`/`HingeR`, Elf `Above`, and the rest listed in TRACKER.
## CALC
- **Turn reach.** Spawn to stand is 22.8 studs. From the Checker pad (8, 32) to the stand is 26.3 studs, which is now inside the 30-stud reach. Spawn to the toy is 27.4 studs.
- **Doors.** Each 40-stud leaf at 90° sticks out 40 studs toward -Z at x = ±40, so the 80-stud opening and the takeoff paths stay clear.
## NOT tested (needs Studio)
- Rotation directions:
  - Elf and Reindeer limb axes
  - the ElfDoor swing direction
  - the TurnGate arm (the client anchors it locally and moves it relative to Root)
  - which way the doors swing in the real meshes
- Camera framing (with the critic's P1-1 DoorFrame placeholder issue still open on the systems side), touch input, BillboardGui sizes, and the ★ glyph.
- Every sound id is "", and Effects/Animate have had no performance test.
- The ElfDoor waits 0.7 s for the build rise before swinging; that number is a guess.
## Requests (TRACKER)
- FYI to systems (`Stars` attribute and billboard), economy (which Value helpers are read, and the tag rule), and artist-machines (keep Repairer `meta.anim`, TurnGate `meta.arm` and the part/anchor names).
## Contract points I think are wrong
1. The rule "≤24 studs from WorkSpots[job]" does not fit Load, which has 4 bays. I check against `Layout.Bays[c].stand`. Turn also needs a wider reach (see P2-8 above).
2. Detached items still count toward MaxItems (40), while four full piles hold 48 gifts. I clone pile gifts instead; the contract should say so.
3. playTime is only updated by `DataService.save`, so the ending has to call save (which yields). A live `DataService.playTime` getter would be cleaner.
4. Nobody owns the plot-sign star. I took it; the contract should name an owner.
