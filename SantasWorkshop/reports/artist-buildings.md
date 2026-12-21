# artist-buildings report (M1)

## Status
DONE: sets `Workshop` (12 models) and `Outdoor` (14 models) exported (FBX + JSON + `_sheet.png`), `manifest_to_luau.py` run. All within budget, `checks ok` (FACT).
Files: `art3d/sets/workshop.py`, `art3d/sets/outdoor.py`, `export/Workshop.*`, `export/Outdoor.*`, `export/renders/{Workshop,Outdoor}/`.
Context renders (lit, assembled): `export/renders/Workshop/_context_plot.png`, `_context_inside.png`, `_context_eave.png`, `_context_back.png`; `export/renders/Outdoor/_context_lineup.png`. The swt3d sheet washes snow/cream out on its white ground, so judge the roof/gable from these. Views (final geometry): WallPlain, WallWindow, WallElfDoor, RoofGable, BigDoorLeaf, DoorFrame, PineTree, PineTreeTall `_views.png`.

## Models (tris, Roblox size X x Y x Z)  [FACT, from the export run]
Workshop (building, budget 12000): WallPlain 3088 10x22x2.9 | WallWindow 5940 10x22x3.0 | WallElfDoor 5138 10x22x2.9 | WallCorner 560 2.3x23.2x2.3 | FloorPlanks 1872, FloorTiles 836, FloorStone 672, FloorStraw 1004 (all 10x0.6x10, top at 0; straw tufts reach +0.16) | RoofSection 5816 104.3x27.8x10 | RoofGable 5968 105.3x29.1x3.4 | BigDoorLeaf 4778 40x20x3.3 | DoorFrame 5204 89x24.5x3.8.
Outdoor: PineTree 886 8x14x8 | PineTreeTall 886 9x21.5x9 | SnowDrift1/2/3 444/638/818 | CandyFence 1416 10.3x3.4x1.1 | LampPost 1302 1.9x10.2x1.9 | PlotSign 1122 8.8x8.1x1.9 | Snowman 1774 | ChristmasTree 3424 (prop 3500) 9.9x18.6x9.2 | Lantern 532 | FairyLights 906 | StarLamp 820 2.8x9x2.3 | HayBale 556.
Largest objects: RoofGable__Timber 3908, RoofSection__Snow 2768 tris (limit 10k). Per plot the roof is 15 x 5816 = 87k tris (CALC): the biggest single cost.

## Parts, anchors, extras
- Walls: `Wall` (CREAM shell, exactly 10x22x1.2), `Timber` (WOODD), `Stone`/`Stone2`, `Snow`, `Planks` (interior wainscot + rough window/door lining), `Inner` (TAN warm interior plaster).
- WallWindow: hide-until-bought parts are listed in `meta.windowParts` = Frame, Glass (WARM Glass, collide=false), Sill, Wreath, Bow, Shutters.
- WallElfDoor: round doorway exactly 5 W x 8 H (springline 5.5), anchor `Door` (0,0,0), `extra.DoorWidth/DoorHeight`.
- RoofSection: origin = base centre AT the wall top (code puts it at Y=22). Parts `Roof` (shingles), `Snow`, `Trim`, plus `Deck` (roof boards) and `Icicles`. `extra.Pitch=0.42`.
- RoofGable: origin base centre, outside = +Y; place at Y=22 on the wall line, back one rotated 180. Parts Wall, Timber, Snow, Glow (Neon round window), Wreath, Bow, Star; anchor `Window`.
- BigDoorLeaf: origin bottom centre; anchors `HingeL`/`HingeR`; `meta.optionalParts` {wreathLeaf: Wreath,Bow,Berries; signLeaf: Sign,Snowflake}.
- DoorFrame: opening exactly 80 x 20 clear (checked: 0 vertices intrude) (FACT); `Sign` (HOLLY green: write text in CREAM/GOLD), `Lights` (WARM Neon), anchor `SignFace`.
- Outdoor: LampPost `Bulb`+`Light`; PlotSign `Board` (CREAM)+`Face`+`Stars` (where gold stars go)+`extra.FaceSize`; ChristmasTree `Star` (Neon)+anchor `Star`; Lantern `Glass` (Neon)+`Light`+`Hook` (origin = bottom centre); FairyLights origin = midpoint of the hang points, anchors `Left`/`Right` at x=-5/+5, Z=0, hangs ~1.6 down; CandyFence anchors `Left`/`Right`; StarLamp `Star`+`Light`.

## Tiling (FACT: checked in scratch renders of 3 walls + window + corner + side wall, 3 roof sections + gable, and a full 100x150 hall)
- Walls: edge half-posts (0.6) merge into one post at every seam; stone course, snow ledge and mid-rail snow are full-width with 10-stud-periodic lumps, so the cross-sections match at x=+-5. No visible seam.
- Roof: deck and fascia unbevelled, full 10 deep; shingle rows 1.25 pitch (8 per section); the snow's lower edge is 4 rounded lobes of uneven widths that sum to 10, and both section ends sit on a lobe cusp. No visible seam. The gable's snow uses the same end profile, so the roof end looks closed.
- Floors: no piece crosses the tile edge; the checker parity holds across tiles.
- CandyFence: the end canes hook outward with their tips on x=+-5, so neighbouring modules make a candy-cane heart at each seam; the top rail stripes repeat per 10.

## Contract issues (please decide)
1. WallWindow `Sill` "snow plus a little wreath" cannot be one part (one colour per MeshPart). The extra parts are listed in `meta.windowParts`, and code must hide ALL of them, otherwise the wreath and shutters float in the empty opening.
2. The skeleton used `Frame` for wall beams, but `Frame` is the hideable window frame on WallWindow. All walls use `Timber` for beams.
3. Wall "1.2 thick": the slab is 1.2, but chunky trim needs depth (outside snow ledge to 0.96 past the face, inside pegs to 0.8). The 2x2 corner covers everything except the snow ledge, which pokes 0.4 past the plinth like piled snow (intended).
4. BigDoorLeaf sliding: two 40-wide leaves need 40 studs of wall each side to slide clear, but the front wall has only 10 (x 40..50). Recommend swinging them outward about `HingeL`/`HingeR` for the ending, or sliding them in front of the wall and out past the corners.
5. Roof 104 x 24 forces a shallow ~23 degree pitch. A storybook roof is ~35 degrees (~36 high). I kept 24 because of camera and RoofFader; OPINION: worth trying 30 high.
6. RoofGable/RoofSection heights exceed 24 by design: icicles and gingerbread drops hang below the eave (-2 to -3.7), and the gable star tops out at +27.6.
7. WallCorner is 23 tall as specified, but its cap pokes ~0.3 into the eave shingles at the 4 hall corners once the roof is on (CALC). Only visible up close; 22.6 would hide it.

## Requests
- systems: hide every part in `meta.windowParts` until D*_Windows is bought; place walls centred on the plot boundary line (x=+-50, z=+-75), outside face out, corners centred on the corners; on the right leaf hide `meta.optionalParts.wreathLeaf`.
- artist-machines: ElfDoor's outer frame should be >= 5.0 W x 8.0 H, origin bottom centre, so it plugs WallElfDoor's opening at anchor `Door`.

## Not done / not tested
- Nothing was seen in Roblox (M1). Material textures (WoodPlanks, Snow, Slate) over modelled planks and stones may look busy; check in M2.
- Collision fidelity for big concave meshes (roof Snow, Deck) is not set: suggest `Box` for floors and walls and `Hull` for the roof.

## What I'd improve next (OPINION)
A chimney roof piece with a smoke anchor; corner-specific stone quoins; 2-3 WallPlain variants (different brace patterns) to break the 10-stud rhythm on long walls; a straw-floor variant with a feed trough.
