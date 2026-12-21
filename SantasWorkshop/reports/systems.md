# systems report (M1)

## Status
Core systems done for M1: every owned module implemented, `lint.sh` 0 errors, `test.sh` all PASS, `build.sh` builds `SantasWorkshop.rbxlx`. Nothing has run inside Roblox yet (no Studio in M1).

## Files
- Server: Main.server, DataService, PlotService, WorldService, EconomyService, BuildService, PadService, LineService, UpgradeService
- Shared: Net, Path, AssetLib, AssetFit (new pure module for the import fit), Signal, Util, Config/Layout
- Builders: Fx (sparkle/rise/fade/pop), Tube (glass tubes + Part rings), Pad (pad fallback), UpgradeSign, Nature (outdoor fallbacks)
- Tests: qa/tests/path.test.luau, qa/tests/assetfit.test.luau

## API summary (full docs in each module header)
- DataService: get, update(fn) (serial++, Money attribute, coalesced Net.State push), waitFor, load, save, reset(keep), Loaded. DataStore SWT_Save_v1 / u_<id>, autosave 60 s, leave, BindToClose, 3 retries, refuses to overwrite a higher stored serial, saving OFF when the store or a load fails (never wipes a save).
- PlotService: assign, getPlot, getOwner, plotCF, toWorld/toWorldCF/toLocal, reset, release, restart, teleportHome, signals Assigned / Ready / Released / **Cleared** (fired by reset, so caches drop even when gameplay calls reset directly).
- BuildService: build, buildAll (Catalog order), getModel(name), getBuilt, isBuilt, hasUnlock, Built. Layout entries support `align` (anchor-to-point or anchor-to-other-model), `untilOwned`, `hidden` groups (windows, Blue/Gold chutes), `upgrade`, `tube`.
- PadService: refresh, visiblePads, requirementsMet, tryBuy, Bought; Net.Fx "PadBought"/"PadDenied".
- UpgradeService: level, maxLevel, current, nextUpgrade, buy, machineModel, Upgraded; BuyUpgrade remote validated (type, rate 0.3 s, ready, machine built, <= 50 studs, money).
- LineService: contract API plus remove, detach, queueOf, getPath (world), count, setDamagedLook, startFeeder, Spawned/Sold/Removed. Default routing belt1 -> tube1 -> belt2 -> tube2 -> Sort stop; Sort<Color> end sells until gameplay overrides.
- Layout: all contract tables plus Feeder, DropperSpout, TrackSpeedKey, UnlockBuilds, UpgradeMachines, Doors, Takeoff, TakeoffRamp, PlotSign, helpers belt1Point/belt1CF/trackPath/at/yaw.

## FACT (checked by running something)
- lint 0 errors; tests: Path (lengths, sampling, clamping, arc start/mid/end, frame orthonormal + right-handed + look = tangent, Catmull-Rom passes control points); AssetFit recovers all 24 rotations, scale and translation exactly, the Blender Z-up -> Y-up case, noisy input, and a 1-part model via sizes.
- Script check: all 43 Catalog pads have a Layout position and vice versa; no two pads overlap; none within 5 studs of a work spot.
- LineService uses economy's Value.payout / dropperInterval / pickToy / pickFacing / beltSpeed (fallbacks only if Value is missing). damageGrace honoured: no damage while state.counters.toysDropped < Rates.damageGrace (counter only written inside the grace window).
## CALC
- Belt1 length 56.5 studs; Turn stop at s 6.8, so 3 toys queue before the spout is blocked and the dropper pauses. At Catalog Belt1 = 10 studs/s: first toy reaches the gate in ~0.7 s and the chute ~5 s after release, so first payout ~7-8 s with a 1-2 s turn (target 10 s).
- Hot loop: no table allocation per tick (reused BulkMoveTo arrays, constant yaw CFrames, one CFrame per moving item).
## OPINION
- Placeholder art reads fine for layout checks but every machine is "boxes" until M2 import.

## NOT done / NOT tested
- Nothing tested in Roblox: BulkMoveTo with welded assemblies, Touched on pads, SurfaceGui Top-face text direction (plates are yawed so the text top points away from the reader; flip in PadService.labelYaw if upside down), DataStore (needs a published place), ScaleTo pop.
- rebuildFromImport is written and its maths tested, but never run on a real FBX import.
- Machine positions depend on art anchors via `align`; until Machines art exists, Layout cf values are used as-is.
- TubeFunnel is not used (rings + glass only). No belt hum / per-item sounds (gameplay's Effects can use Spawned/Sold).
- `counters.giftsMade` is not incremented by systems (gameplay/ending own it).

## Requests
- artist-machines: placement conventions + Sorter Hold/Out anchor positions (TRACKER).
- economy: both requests done (pad ids, upgrade fields).

## Contract disagreements (with reasons)
1. "Items keep a 2.8-stud gap": ToyTrain is 2.82 deep, so queued trains facing forward would overlap. I use max(2.8, halfA + halfB + 0.15) along the track.
2. "ClickDetector Upgrade on the machine model": on the Sorter (job buttons) and bays (tap the pile) that would open the panel on every job tap. Those two get a small UpgradeSign carrying the ClickDetector; the Dropper and Belt2 keep it on the model.
3. "Snowfall over each plot": particles pass through roofs, so it would snow indoors once the roof is bought. Snow falls only in the gaps between plots, the front field and behind.
4. "SurfaceGui on Top": placeholder cylinders are rotated parts, so Face=Top lands on the side. The gui stays parented to Top (contract path) but adorns an invisible flat LabelPlate.
5. PlotService.reset alone left stale caches in other services (EndingService calls it directly); added PlotService.Cleared rather than asking every caller to know the order.
