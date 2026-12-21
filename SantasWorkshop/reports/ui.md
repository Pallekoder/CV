# ui report (M1)

## Status
Done for M1. Every ui file is written, type-checks (lint 0) and has a guarded fallback for missing data. Nothing has been seen on screen: there was no Studio.

## Files
- `src/ReplicatedStorage/Shared/UITheme.luau`: fonts (FredokaOne, Builder Sans Bold), colours matched to swt3d.PAL, `autoScale`, `screen`, `panel` (cream with a candy-cane stroke, or pine with gold), `titleRibbon`, `button` and `iconButton` (press bounce, disabled state shakes), glyphs drawn from Frames (`coin`, `check`, `cross`, `chevron`, `diamond`), and `pop`, `shake`, `tween`, `sound` (volume 0.3; "" ids are skipped).
- `src/ReplicatedStorage/Shared/Format.luau` + `qa/tests/format.test.luau`: money rounds down and prices round up, so "you have $1.2K, it costs $1.2K" can never be shown when you can't afford it. Also comma, time, percent, level, plural.
- `Client/Boot.client.luau`: starts 12 modules, each in its own thread with xpcall plus a traceback warn.
- `Client/HUD.luau`: money bar (top centre, coin, count-up, gold flash on gain and red on spend), the objective line, and "+$" billboards from Net.Payout (max 14 at once, with Ching). It also holds the shared client context: `HUD.state/onState/money/onMoney/plot/onPlot/setObjective/setVisible`.
- `Client/Guide.luau`: `Guide.decide(state, money)` is pure; it drives the objective text, and a pulsing Beam arc plus a chevron billboard point to the target (a pad, a machine, or a job's work spot).
- `Client/PadLabels.luau`: on the owner's pads it recolours and re-formats the server PadGui locally, and adds a floating name and price billboard sized in studs. Affordable pads bob.
- `Client/UpgradePanel.luau`: tapping a ClickDetector "Upgrade" opens a 600x320 panel. The left column lists every upgrade with checkmarks; the right column has the level, the next upgrade card and a Buy button (Net.BuyUpgrade). It handles max level and a pending buy, and closes when you walk more than 45 studs away. While an upgrade is affordable, a green "UPGRADE!" badge bobs over the machine or its sign.
- `Client/Toasts.luau`: shows Net.Toast and a local "Bought: X" / "Hired: X!" on Fx PadBought. It keeps at most 4, merges repeats into "x2", and slides them in. API `Toasts.show(text, kind)`.
- `Client/RoofFader.luau`: sets LocalTransparencyModifier 0.85 on `Roof*` and `Gable*` instances in plot.Built, eased.
- TRACKER: 3 requests and 1 integration-log line.

## Screens
The money pill and objective line sit at the top centre, toasts at the right edge, the upgrade panel at the bottom centre, and the world billboards are the payouts, pad labels, guide arrow and upgrade badges. The bottom corners are kept clear.

## Checked
- FACT: `bash tools/lint.sh` reports 0 errors on the ui files, and 0 on the whole of src when it last ran (after the Catalog landed).
- FACT: `bash tools/test.sh` passes; format.test has 57 checks, all passing.
- FACT: a scratch harness (not committed) ran `Guide.decide` over 31 progression states with the real Catalog.luau. Every line reads correctly, for example: conveyor pad → "Tap the train to turn it!" → "Tap the Toy Dropper to upgrade it!" → "Wrap 3 more gifts to unlock: Hire Toy Turner" → "Tap the Sorter's sign to upgrade it!" → "Fill every sleigh… 2/4 full".
- CALC: the global scale is clamp(min(w/1280, h_usable/720), 0.72, 1.3), so 62 px design buttons are at least 44.6 px. On an 844x390 phone the panel is 432x230 and the Buy button 44.6 px, sitting at x 423-622 (clear of the thumbstick half and of the jump button). On the smallest phone (667x375 with the 58 px top bar) the panel shrinks to 0.68 and the Buy button is 42 px.
- OPINION: the cream panel with a candy-cane edge and pine/gold pills reads as cosy and premium, and the drawn glyphs avoid any image ids.

## NOT done / NOT tested
- Nothing was rendered or played. These rely on Roblox behaviour I know but did not test here:
  - UIGradient on a UIStroke for the candy edge;
  - client-side ClickDetector.MouseClick;
  - Beam control point 2 = A1 - Axis1*CurveSize1, so CurveSize1 = -h arcs upward;
  - BillboardGui adorned to a Terrain Attachment;
  - TextService:GetTextSize with Enum.Font.FredokaOne.
- Sounds are silent until M2 (ids are ""). Gamepad close or back for the panel is not done; the panel has a close button and closes when you walk away.
- Things to check in the M2 playtest:
  - the badge height over the Dropper;
  - the arrow over pads;
  - the money bar over the new top bar;
  - toast overlap with the panel on the smallest phones.

## Requests (in TRACKER)
- gameplay: add the Sounds keys `UIClick`, `Toast` and `Objective`. If Ending wants the HUD hidden, call `HUD.setVisible(false)`.
- Lead: fix the contract wording about the jump button (below).

## Where I think the contract or brief is wrong
1. "Thumb zone at the bottom-left (jump)": on Roblox mobile, bottom-left is the thumbstick and jump is bottom-RIGHT. ui keeps both corners clear.
2. A RoofFader keyed only on "camera inside, y < 22" fails in the common case. Zoomed out, the camera sits above the roof looking at a player inside, so the roof stays solid and hides the player and the line. I also fade when the character is inside and the camera is above wall height. Layout also names the gable ends `GableBack`/`GableFront`, so I match `Gable*` as well as `Roof*`.
3. Toasts at the top right collide with Roblox's PlayerList on desktop. They start 190 px down when the list is enabled. On touch they start below the objective line.
4. When a RemoteEvent fires before anyone listens, Roblox queues the events and delivers them only to the first handler. Several modules each connecting to Net.State could miss the join snapshot, so ui has a single listener in HUD that replays to late subscribers. I suggest gameplay uses `HUD.onState` rather than its own Net.State listener.
5. The price on the flat pad disc is hard to read on phones at shallow angles. I kept it, recoloured, and added a floating stud-sized label above each pad.
6. The 0.3 volume now lives in both Sounds.luau and UITheme.Volume; Sounds should be the single source.
