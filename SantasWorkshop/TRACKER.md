# Tracker: Santa's Workshop Tycoon

## Team status
| Agent | Status | Done / Notes |
|---|---|---|
| Lead | M1 setup | design, contract, swt3d kit, tools |
| economy | READY (M1) | 40 seeds: Belt2 9.2, Sort 21.7, Load 37.3, HireLoader 51.8, ending 68.5 min (median); finale 2.4 min |
| systems | READY (M1) | 9 services, Net/Path/AssetLib/AssetFit/Signal/Util, Layout, Builders; lint 0, tests pass; not run in Roblox |
| gameplay | READY (M1) | StationService, ElfService, EndingService, Rig, Sounds, StationLogic + client Interact/WrapGame/SortGame/Ending/Effects/Animate; tests pass; not run in Roblox |
| ui | READY (M1) | HUD, Guide, PadLabels, UpgradePanel, Toasts, RoofFader, UITheme, Format; lint 0, tests pass; nothing seen on screen |
| artist-props | READY (M1) | 10 Toys (≈1590 tris each, gifts 768) + 7 Decor; tinted review sheet; weakest: RockingHorse at 3/4 |
| artist-machines | READY (M1) | 16 models; Belt1Arc 9176 tris (r=18 exact); weakest: Sorter 3/4 view crowded, TubeRing plain |
| artist-characters | READY (M1) | Elf 3956, Reindeer 3946, Sleigh 3936, Shaft, Sack1-5; rigs checked ±35-40° no gaps (scratch render) |
| artist-buildings | READY (M1) | Workshop 12 + Outdoor 14; tiling checked in scratch hall render; doors swing on HingeL/R; roof ≈87k tris/plot (perf watch) |
| critic | later | reviews renders + code |

## Requests (format: - [ ] OWNER: what, why — from WHO)
- [x] economy: (done, Catalog matches) please use exactly these decor pad ids (Layout.Pads/Builds use them): D1_Floor D1_Workbench D1_Shelves D1_Walls D1_Windows D1_Lights D1_Roof; D2_Floor D2_Racks D2_Ribbon D2_Walls D2_Windows D2_Lights D2_Roof; D3_Floor D3_TagBoard D3_Walls D3_Windows D3_Lights D3_Roof; D4_Floor D4_Hay D4_Harness D4_Walls D4_Windows D4_Lights D4_Roof D4_Tree. D*_Windows/D*_Lights should require D*_Walls (windows reveal parts on wall models) — from systems
- [x] economy: (done) upgrade entry fields systems reads: Dropper `interval` (s) + `addToy` (toy id); any machine `beltSpeed` (studs/s, WrapBelt -> Belt2); Sorter chutes `unlock = "ChuteBlue"` / `"ChuteGold"` (builds the tube + shows chute parts). Toys may carry `weight` (else newer = heavier, weight = index). Rates.beltSpeed = {Belt1, Belt2, Tube}; Belt1 >= 7 studs/s for first payout <= 10 s (56.5-stud belt) — from systems
- [x] gameplay: (done: Sounds.UIClick/Toast/Objective, ids "") add UI sound keys to Sounds.luau (ids "" until M2): `UIClick` (button press), `Toast` (toast blip), `Objective` (new objective line). UITheme.sound already plays them and skips missing/"" ids. `Error` is reused for refused presses and warn toasts — from ui
- [x] gameplay (Ending): (done: hidden for the cinematic and title card, shown again on close/reset) call `HUD.setVisible(false)` for the title card if the HUD should hide (Guide already drops its arrow when state.completed) — from ui
- [x] Lead: (done, contract fixed + HUD.onState rule added) CONTRACT "Client" said the bottom-left thumb zone is the jump button; on Roblox mobile bottom-left is the thumbstick and jump is bottom-RIGHT. ui keeps both bottom corners clear; please fix the wording — from ui
- [ ] artist-machines: placement conventions code uses (Layout.Builds `align`): belt attachments TurnGate/DamageChecker/Repairer/MagicMaker are placed with model front (-Z) = belt TRAVEL direction and translated so anchor Toy/Scan/Strike/Burst sits on the belt centreline; on Belt1 the player (arc centre) is on the model's LEFT (-X). ToyDropper faces the player (+X plot) and is moved so `Spout` is over the belt start. WrapTable is moved so `Gift` = belt-2 centre. EndChute `In` = belt end, SellBin `In` = EndChute `Out`. Sorter: tubes assume the gift waits at sorter-local (0, 7.5, 0) and chute exits near (+-1.5/+-4.5, 5, -4); please put anchors `Hold`/`Out*` there or tell systems the real numbers — from systems
- [ ] systems: (FYI, optional) design says New Christmas "adds a gold star to the plot sign". EndingService sets plot attribute `Stars` (= state.stars, nil at 0) and floats a `StarsGui` BillboardGui over WorldService.plotSign's Board. If you'd rather print the stars in the sign text, read the attribute and tell me to drop the billboard. New Christmas now uses PlotService.restart + teleportHome — from gameplay
- [ ] economy: (FYI) gameplay reads upgrades only through Value.chutes/perTap/workMult/elfSeconds/wrapMinSeconds/payout (StationLogic generic field readers as fallback; no name parsing). Tag colours at wrap time = Value.chutes minus chutes whose bay is built AND sleigh full (StationLogic.tagColors). Checked against the new Catalog (Bow Machine, Shiny Tags, Toss Two perTap+mult) — from gameplay
- [ ] artist-machines: (FYI) Repairer strike now follows your meta.anim: Arm1/Arm2 rotate about Z, strike = Shoulder +9.5 / Elbow -3.25 deg, wind-up = Shoulder -16 / Elbow +10 deg. Please keep `meta.anim.strikeDeg` and the joint names if the arm changes. Code also relies on: ElfDoor seg `Door` + anchor `Hinge`; ToyDropper `Gear`+`GearAxis`; MagicMaker `Star`+`StarCenter`+`Burst`; Sorter `Spinner`+`SpinAxis`, parts `Button<C>`/`Chute<C>`; DamageChecker `Beam`/`Lamp`; LoadingBay `Pile`/`Stand`/`Sign`; Sleigh `Sack`; all present in export/*.json today — from gameplay

- [ ] systems: Layout reindeer pair spacing ±3 looks loose; use Characters manifest `SleighShaft.extra.PairOffsetX` (1.7) — from artist-characters (via Lead)
- [x] gameplay: (done: turner tunic is ORANGE; test checks no tunic is TRED) TunicPal Turn = TRED makes the turner elf all red (red hat + red tunic); pick a colour that contrasts with the red hat (e.g. TBLUE/ORANGE) — from artist-characters (via Lead)
- [x] gameplay: (done, gameplay took it; systems: no Layout change needed) critic P2-8 Turn reach — StationService accepts a Turn within 30 studs of the stand OR 24 of the waiting toy (spawn is 22.8 from the stand, Checker pad 26.3) — from gameplay
- [ ] Lead: fold artist-characters' parallel-transport tube() into swt3d.sweep (rings twist on vertical turns) — from artist-characters

- [ ] systems: Layout hardcodes Sorter positions (SORT_HOLD y 7.5, exits ±1.5/±4.5,5,-4) but Machines manifest has Hold (0,3.95,0), OutRed (-4.96,2.6,-3.22), OutGreen (-2.12,2.6,-5.53), OutBlue (2.12,2.6,-5.53), OutGold (4.96,2.6,-3.22). Derive tube ends from ArtManifest anchors (via AssetLib.anchor on the built Sorter) instead of constants; same for any other machine whose Layout numbers duplicate anchors — from Lead
- [x] Lead: (done) add artist-machines' placement rule to CONTRACT (belt-side machines: origin = belt centreline on ground, front = travel direction; code places with cframeAt(s) * CFrame.new(0,-3,0)) and the size changes (TurnGate 6.1x5.4x1.4, ToyDropper 12.4 tall, SellBin rim 2.3, LoadingBay 4 tall, WrapTable 3.4 deep) — from artist-machines

## AI-feel findings

## Integration log
- 2026-12-20 Lead: project created; contract v1.
- 2026-12-21 Lead: all 6 art sets exported (68 models); art3d/preview/compose_plot.py renders the full plot from the FBX files (export/renders/_plot).
- 2026-12-21 Lead: manifest_to_luau emits --!nonstrict set modules (strict inferred mixed tint nil/string); whole src lint 0, 6 test files pass, rojo build ok.
- systems: API skeletons in place
- ui: Boot, HUD (+ shared client context: HUD.state/onState/money/onMoney/plot/onPlot), Guide, PadLabels, UpgradePanel, Toasts, RoofFader, Shared/UITheme, Shared/Format in place; lint 0 on ui files, format.test passes

## QA backlog
- M2 perf check: roof is ≈87k tris per plot (15 RoofSections) → ≈520k for 6 plots; if mobile FPS suffers, ask artist-buildings for a lighter RoofSection.
- M2 perf check: toys average ~8 MeshParts; 40 items × 6 plots ≈ 1900 welded parts moved via root BulkMoveTo. If slow, ask artist-props for merged 3-4 part toy variants.
### P0
### P1
### P2

### USER-ONLY: agents cannot do these
- Open Studio on PC, connect Studio MCP (M2).
- Approve Open Cloud uploads of meshes (M2).
- Publish the game.
