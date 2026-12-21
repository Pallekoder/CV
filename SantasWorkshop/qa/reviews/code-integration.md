# Code integration review (critic, pre-M2)

Scope: every file under `src/` (server services, Builders, Shared, Config incl. generated Art manifests,
client modules) read against `CONTRACT.md`, `design/GAME_DESIGN.md` and `reports/*.md`. One player's
journey was traced function by function: join, free pads, first toy, turn, stations, sale, upgrades,
Belt2 and wrap, hires, sorting, loading, ending, New Christmas, leave and rejoin. Nothing was run;
Roblox behaviour is marked PLAUSIBLE where only Studio can confirm it.

FACT = traced in code, the outcome follows from the source. PLAUSIBLE = depends on engine behaviour
or on how the place file is set up; needs Studio.

## Verdict

No P0 found. The loop hands off cleanly at every step I traced (list at the end). The risks for the
first playtest are elsewhere: the placeholder geometry blocks or hides the spaces where the game
happens (sorter, sleigh sacks, the ending doorway, the Belt1 interior), the sorter hold sits
in the wrong place, and the place file setup is not in the repo (streaming, template baseplate).

| Severity | Count |
|---|---|
| P0 (breaks the loop / errors on start) | 0 |
| P1 (visible bug) | 4 |
| P2 (polish / latent) | 8 |

---

## P1

### P1-1 Placeholder bounding boxes swallow the play spaces (FACT, placeholder mode only)
Owner: systems (AssetLib placeholder builder); artist-machines for the manifest hints.
Where: `src/ReplicatedStorage/Shared/AssetLib.luau:93-120, 231` (one solid shaped part per manifest
object, sized to the object's bounding box) against these generated manifests:

| Model | Placeholder part(s) | What happens in the M2 placeholder playtest |
|---|---|---|
| `Workshop.DoorFrame` (`Layout.luau:496`, `Doors.frame` `Layout.luau:270`) | `Frame` box 89.1 x 19.7 x 3 at y 12.55 | The whole doorway is a solid wall. The ending camera (`EndingService.luau:276`, at z -64 looking toward z -160) stares into it at 11 studs; the doors slide behind a wall and the takeoff is invisible. Players also cannot walk out. |
| `Characters.Sleigh` | `Body` 6.3 x 3.52 x 9.8, `Trim` 6.48 x 4.55 x 10.66 (top y 5.76) | The sack anchor is at y 1.46. Sack1-3 tops reach 2.94 / 3.92 / 5.36 and sit fully inside the box; Sack4 shows 0.6 studs. "Sacks visibly fill up" cannot be judged. The fill sign still works. |
| `Machines.Sorter` | `Trim`/`Red`/`White` cylinders, dia 6.2-6.4, y 0.35-9.1 | The waiting gift (Layout hold (0, 7.5, -10)) is fully inside them. SortGame's tag card still shows the colour, so sorting is playable, but nothing is visible in the world. |
| `Machines.Belt1Arc` (`Layout.luau:363`) | `Frame`, `Dark`, `Brass`, `Trim`, `Rail`, `Belt`: boxes about 41 x 3.6 x 21 | A 3.65-stud solid slab covers the whole half-circle interior (world z 44-66, x +-20.8). The Turn elf's stand (-11.6, 0, 49.6) (`Layout.luau:250`) is under it, so the hired elf is buried to the chest. Toys ride 0.64 studs into the Trim/Rail boxes. The player can still turn from outside (z < 44 is within 24 studs). |

Fix (one rule in AssetLib, no art change): when a placeholder part's box contains any anchor of its
model other than the pivot (Sack, Hold, Toy, In/Out), or when the model is in a short list
(`Belt1Arc`, `DoorFrame`, `Sleigh`, `Sorter`), build that part with `Transparency = 0.75`,
`CanCollide = false` and `CanQuery = false`. For `DoorFrame` specifically, build three boxes (two
jambs plus the lintel, using `Stone` width and the `Sign`/`Snow` height) instead of one. Alternative:
add `hint = "frame"`/`"shell"` in `manifest_to_luau.py` and handle it in `shapedPart`.

### P1-2 The gift waits at the sorter pitched about 80 degrees and 3.5 studs above the art's Hold (FACT)
Owner: systems (Layout, Path); gameplay to confirm.
Where: `src/ReplicatedStorage/Shared/Config/Layout.luau:142-153` (`SORT_HOLD = V(0, 7.5, -10)`; the
last Tube2 control segment is (0, 11, -9.5) to (0, 7.5, -10), almost vertical) and
`src/ReplicatedStorage/Shared/Path.luau:140-151` (`frameAt` builds the frame from the full 3D tangent).
What happens: LineService places a held item with `frameAt(s = length)`. At that point the tangent
is about (0, -0.99, -0.14), so the gift's up vector points along -Z: the gift stands on its side,
nose down, with its tag facing sideways. Its position also misses the art: the Sorter is built
at (0, 0, -10) (`Layout.luau:439-443`) and its manifest `Hold` anchor is (0, 3.95, 0), on top of
the `Spinner` (y 3.9). The gift floats 3.55 studs above the spinner inside the drum. With the
real mesh this is a gift hanging in mid-air, tipped over, inside the sorter.
Fix: (a) set `SORT_HOLD` from the art: `V(0, 3.95, -10)`, and make the last two Tube2 control
points enter through `In` (0, 9, -10) then descend to the hold with a short level run, for example
`V(0, 9, -10.8), V(0, 5.2, -10.4), SORT_HOLD`. (b) In LineService, when an item is held at a stop,
place it with a level frame: yaw from the tangent's XZ only, up = +Y (one branch in the place step,
which also protects the Wrap and Turn stops if a belt is ever tilted).

### P1-3 Place-file setup is not in the repo: streaming and the template baseplate (PLAUSIBLE)
Owner: Lead.
Where: `default.project.json` (`"Workspace": { "$properties": {} }`); `PlotService.luau:226-231`
(`teleportHome` on CharacterAdded, no `RequestStreamAroundAsync`); `WorldService.luau:277`
(SnowGround top at y -0.6).
What happens: if the project is synced into a new Studio Baseplate place, as M2 will do,
(1) `StreamingEnabled` is on by template default. Plots sit up to 325 studs from the origin
spawn, so teleportHome can drop the character before its floor streams in. Instance arguments in
Net.Fx and Net.Ending can arrive as nil (the client handlers guard, so effects silently skip),
and Animate's spinner capture can run on a partly streamed Sorter or Dropper. (2) The template
`Baseplate` (top y 0) covers SnowGround (top -0.6) and z-fights with the plot foundations, and the
template `SpawnLocation` stays at the origin.
Fix: add `"StreamingEnabled": false` to Workspace `$properties` in `default.project.json` (the map is
small). Have WorldService destroy `workspace:FindFirstChild("Baseplate")` and any `SpawnLocation` at
Start, or write "start from an empty place" in the HANDOFF M2 steps.

### P1-4 Sort tubes and bay drops do not meet the machines (FACT numbers, PLAUSIBLE look)
Owner: systems (Layout).
Where: `Layout.luau:155-165` (`sortCtrl` starts at `SORT_HOLD`, then (out, 5, -14)); `Layout.luau:237-238`
(`drop = V(x, 7, -30)`); Sorter manifest `OutRed/OutGreen/OutBlue/OutGold` = (+-4.96, 2.6, -3.22) and
(+-2.12, 2.6, -5.53) (collar mouths, with `meta.chutes.outDir`); LoadingBay manifest `Drop` = (0, 4, 1.6).
What happens: the four sort tubes start inside the drum's top half, not at the chute collars (world
y 2.6, z -13.2 / -15.5). The glass pokes out through the drum wall above the collars. They end 3
studs above and 1.6 behind each bay's hopper (`Drop` is world (x, 4, -28.4)), so gifts leave a
tube in mid-air and jump to the pile. The SellBin aligns to `drop`, so its mouth also floats 3
studs above the bay line.
Fix: build the sort control points from the art: first point = Sorter cf * `Out<C>`, second =
that point + `outDir` * 2.5, and last point = bay cf * `Drop`. Layout can read
`Config/Art/Machines` at require; it already does this kind of alignment for the Dropper spout.

---

## P2

### P2-1 Wrong-chute feedback never reaches the SortGame panel (FACT)
Owner: gameplay.
Where: `src/ServerScriptService/Server/StationService.luau:731` and `:770` send
`fxTo(player, "SortState", item.id, ...)` with a number; `src/StarterPlayer/StarterPlayerScripts/Client/SortGame.luau:287`
does `if not c or c.id ~= itemId then return end`, and `c.id` is a string (Interact uses
`tostring(id)`).
What happens: the panel's button shake and its "Bonk! Check the tag colour" hint never show. The
world "Bonk" cue still fires to all clients.
Fix: send `tostring(item.id)` in both calls (WrapState already echoes the string `idArg`), or
compare `tostring(itemId)` on the client.

### P2-2 The TurnGate arm is never animated (FACT)
Owner: gameplay (StationService turn), with the client Animate.
Where: TurnGate manifest `Arm`/`ArmWhite` (seg `Arm`, 6.06 long at y 4.05, z -1.45, hinge anchor
`Hinge` (3.3, 4.05, -1.45)). No code references TurnGate or its arm (`grep` over `src`).
What happens: the gate bar crosses the belt just ahead of the held toy and stays down. Released
toys pass through it (items are CanCollide false). There is no "gate lifts, toy goes" beat.
Fix: on `turnDone`/release, fire an Fx cue "GateOpen". The client rotates the Arm seg parts about
`Hinge` by 80 degrees for 0.5 s (or server `Rig.hinge` as ElfService does for the door), and tints
`Lamp` green while the gate is open.

### P2-3 The Belt2 upgrade ClickDetector covers the whole wrap belt (FACT, impact PLAUSIBLE)
Owner: systems (UpgradeService / Layout.UpgradeMachines).
Where: `UpgradeService.luau:126-131` parents ClickDetector "Upgrade" to the `Belt2` model (`WrapBelt`
`click = "model"` in `Layout.UpgradeMachines`).
What happens: Belt2 is the wrap work area. Any tap that misses the gift by a little and lands on
the belt opens the UpgradePanel during a wrap; on mobile this will happen often.
Fix: give WrapBelt `click = "sign"` with a sign beside the belt, as Sorter and Loader have, or
parent the detector to a single small part (the belt's motor housing).

### P2-4 PlotService.Cleared is not handled by StationService (FACT, latent)
Owner: gameplay.
Where: `StationService.luau:1443-1448` resets per-player state only on `Released` and
`PlayerRemoving`.
What happens: today PlotService.reset is only called from restart after Released, so nothing
breaks. If reset is ever called alone (a debug "reset plot" command, a future admin tool), the
workers, piles and bay records keep pointing at destroyed models until the next Built.
Fix: also connect `PlotService.Cleared` to `StationService.resetPlayer`. ElfService
(`ElfService.luau:223`, Released only) should get the same treatment.

### P2-5 LineService.addStop can re-hold an item that was just released at that stop (FACT, latent)
Owner: systems.
Where: `LineService.luau:671-680`: non-held items get `nextStop = firstStopAfter(tr, item.s - 2 * EPS)`.
What happens: an item released at s == stop.s that has not yet moved past `2 * EPS` gets that same
stop as `nextStop` again whenever `addStop` runs on the track (any re-fired Built for Belt1, Belt2
or SortRoom). It is then held a second time: a turned toy re-stops at the gate, or a wrapped gift
re-opens the wrap.
Fix: for non-held items keep `nextStop` unless it is now out of range, or recompute from
`item.s + EPS` when `item.releasedStop` (set in `release`) matches the stop.

### P2-6 Elf name tags look for a "Head" attachment that the Elf rig does not have (FACT)
Owner: gameplay (ElfService).
Where: `ElfService.luau:62` `root:FindFirstChild("Head")`. The Elf manifest anchors are `Above`,
`HandL/R`, `HipL/R`, `Neck`, `ShoulderL/R`.
What happens: it always falls back to the root plus a 5.6-stud offset. That works, but the anchor
the art provides for this is never used, and the dead lookup suggests the code was written against a
different rig.
Fix: use `"Above"`.

### P2-7 Completed plot on rejoin: the sleighs are back in the bays (FACT, design call)
Owner: Lead / gameplay.
Where: `EndingService.luau:384-393` (Ready with `completed` sets the Complete attribute only);
`BuildService.buildAll` rebuilds every `Sleigh_<C>` and the reindeer at the bays.
What happens: after takeoff the teams are hidden, but on rejoin they stand full in the bays and
the elves keep working; gifts overflow to the sell bins. The design says takeoff is the end
state. Acceptable, but worth a decision.
Fix: if `completed`, have EndingService hide `Sleigh_*`/`Reindeer_*`/`Shaft_*` and leave the doors
open after Ready, the same as the end of the sequence.

### P2-8 Turn reach from the spawn is borderline (FACT)
Owner: systems (Layout).
Where: `Layout.luau:100` spawn (0, 30); turn stand (-11.6, 0, 49.6); `nearPos` radius 24 in StationService.
What happens: the spawn point is 22.8 studs from the stand (about 23 including HRP height). A
player who drifts right toward the Checker pad (8, 32) is 26 studs away and gets "Walk closer to the
Turn Gate!" while looking straight at the stopped toy.
Fix: measure reach to the toy (the gate point), not the stand, or raise the radius to 30 for Turn only.

---

## Traced and OK (no action)

- Boot: Main requires and starts all 11 services in order, under pcall. Net creates every remote at
  require, before players are processed, and Main also handles players already present. The 12
  client modules all exist with `Start`; Boot isolates each one in its own thread. No require cycles.
  UITheme is server-safe. WaitForChild calls are bounded or target objects the server creates
  (`Plots`, `Net`).
- Join: assign, then load (sanitize; on Studio failure, defaults with saving off), then startPlayer, buildAll
  (Catalog order, so Belt1 before Dropper; Turn stop registered on Belt1 Built), refresh, markReady.
  Free pads: price 0 passes trySpend, Belt1 rises, the Dropper pad appears, the Dropper's Built
  starts the feeder, and the first toy spawns on the next tick.
- Belt1: the Turn stop, early-tap deferral and 90/180/270 handling in StationLogic all check out.
  Checker, Repairer and Magic sensors have the beltSpeed * 0.3 lead. The EndChute sale goes
  through Value.payout and EconomyService.add, which fires Net.Payout and the HUD popup.
- Upgrades: the client ClickDetector "Upgrade" opens UpgradePanel and sends BuyUpgrade, which is
  validated (type, length, rate, Ready, model, distance 50). UpgradeService then fires Upgraded,
  and LineService picks up the new rates; Sorter upgrades refresh the chutes.
- Wrap: string and number ids are handled. Three steps with a minimum time; the gift swap, tints
  and tag; counters; HireTurner opens after 5 wraps; the elf walks the path and setWorker runs.
- Sort and load: the setEnd routes to bays, piles (overflow sells), perTap fills, sack stages,
  SleighFull. The ending sequence, the NewChristmas rate limit and completed guard, and the
  restart pipeline all check out.
- Security: every Action is type-checked, needs the item held at the right stop, a distance check
  and a token bucket plus a per-job minimum gap. Load refuses when full. I found no client-trusted
  values.
- Rejoin: machines, upgrade levels, hidden window groups, elves (no walk-in), sleigh fills and
  sacks come back through Built. playTime is flushed on save.

---

## Top 10 things only Studio can verify (M2 playtest checklist)

1. **BulkMoveTo on the anchored item Root carries the welded, unanchored placeholder and mesh parts**
   (LineService `collectMoves`). Toys move as one piece at 30 Hz with no parts left behind or
   lagging on the client.
2. **First 60 seconds**: spawn, teleport to the plot (with no SpawnLocation, and with the Baseplate
   template / StreamingEnabled per P1-3). Walking onto the free Belt1 pad buys it through Touched.
   The belt rises, the Dropper pad appears and is bought, and the first toy drops within about 1 s.
   It stops at the gate; tapping it from the spawn point works (22.8 studs); it clicks, rolls to
   the EndChute, the +$ popup appears and the HUD money goes up.
3. **ClickDetector on Models** (Dropper, Belt2) opens UpgradePanel with a mouse and with a touch
   tap, and a tap on a toy or gift does not open the panel as well (P2-3).
4. **Client Animate**: locally disabling welds and anchoring the Gear, Star and Spinner parts
   spins them smoothly with no jitter against replication. Motor6D.Transform animates the
   Repairer, Elf and Reindeer rigs whose Root is anchored.
5. **WrapGame timing** (0.15 s ready plus 0.42 s gaps against the server's minimum step times)
   with Studio's network simulator at 150-250 ms: a fast honest player is never rejected or
   desynced.
6. **Sorter**: the gift's pose and visibility at the hold (P1-2), the tag card colour matching the
   world tag, the Bonk feedback (P2-1), and whether the new chute tubes look right after the
   Sorter upgrades.
7. **Bays and sleighs**: the pile layout, the sack stage swaps (P1-1 placeholder), the fill sign %,
   the arc of the gift when tapping Load, SleighFull selling the pile.
8. **Ending**: the doors slide; the camera looks through the doorway (blocked by the placeholder,
   P1-1); the four teams fly the smoothed takeoff path without snapping; the title card; New
   Christmas rebuilds the plot from zero with the star shown on the sign.
9. **DataStore round trip** (API access on): leave and rejoin mid-game, and after the ending. Check
   that machines, levels, elves (no walk-in), sleigh fills, decor windows and money come back. Check
   that BindToClose saves within 5 s when Studio stops, and that the serial guard does not reject a
   real save.
10. **Performance and output hygiene**: 6 plots with full lines (about 60 items plus tubes) at 30 Hz,
    the client Stepped loop with culling, no repeating `warn` from LineService or StationService in
    10 minutes, and the pad SurfaceGui labels readable from the approach side.
