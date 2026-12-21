# artist-props report (M1)

## Status
DONE. Both sets are exported: `export/{Toys,Decor}.{fbx,json}`, renders `export/renders/{Toys,Decor}/` (`_sheet.png`, `*_views.png`), plus `export/renders/Toys/_sheet_tinted.png` (gifts in sample tints, see below). `tools/manifest_to_luau.py` has been run: `Art/Toys.luau` and `Art/Decor.luau` lint with 0 errors.
Files touched: `art3d/sets/toys.py`, `art3d/sets/decor.py`, `export/Toys.*`, `export/Decor.*`, `export/renders/Toys|Decor/*`, generated `Config/Art/*` and `ArtManifest.luau`, and this report.

## Models (FACT, from the last full runs; size is W x H x D in Roblox studs)
| Model | Tris / budget | Size | Objs | Anchors / notes |
|---|---|---|---|---|
| ToyTrain | 1584/1600 | 1.6x2.3x2.8 | 6 | Top. Boiler bands, flared chimney, dome, smokebox door, headlamp (Neon), cab windows, stars, cow-catcher, buffers, coupling, rods, handrails |
| TeddyBear | 1586/1600 | 1.6x2.5x1.8 | 5 | Top. Snout, nose, smile, eye glints, ears with cream insides, paw and toe pads, bow tie, stitched belly patch |
| RockingHorse | 1596/1600 | 1.4x2.4x2.4 | 7 | Top. Scroll rockers, slats, saddle, blanket with gold hem, stirrups, reins, noseband, brass handle, mane, tail, dapples |
| ToyRobot | 1588/1600 | 1.5x2.6x1.2 | 9 | Top. Lamp eyes (Neon), teeth grille, ear bolts, antenna bulb (Neon), dial chest, buttons, ribbed limbs, pincers, wind-up key |
| ToyPlane | 1590/1600 | 2.0x1.5x2.3 | 10 | Top. Biplane with aerofoil wings, star roundels, propeller, struts, gear, and a teddy pilot with goggles and scarf |
| JackInTheBox | 1578/1600 | 1.8x2.7x2.1 | 11 | Top. Star panels, gold posts, open lid, crank, spring, pleated ruff, jester with a red nose and a belled 3-point hat |
| GiftBox | 768/800 | 2.3x2.0x2.3 | 4 | Top, Tag, Lid. Paper (tint Paper), Ribbon and Bow (tint Ribbon), Tag (tint Tag), all WHITE |
| GiftBoxTall | 768/800 | 1.9x2.6x1.9 | 4 | same |
| GiftBoxWide | 768/800 | 2.7x1.7x2.1 | 4 | same |
| WrapSheet | 320/600 | 2.8x0.1x2.8 | 1 | Paper (tint Paper). Origin at the centre; the corners curl |
| Workbench | 3130/3500 | 8.0x3.7x4.3 | 11 | Stand. Vise, lamp (Neon), tool rail, half-made train and teddy, horse-head blank, toolbox, crate |
| ToyShelves | 3468/3500 | 8.3x9.7x2.8 | 11 | Front. Drum, blocks, ring stack, nutcrackers, teddy, trains, top, robot, gift, scalloped valance, star |
| PaperRack | 2064/3500 | 6.2x7.2x2.6 | 11 | Front. 6 striped rolls on dowels (3 with loose ends), cutter bars, bin of standing rolls, bow header |
| RibbonWall | 3188/3500 | 8.2x8.0x1.1 | 10 | Front. 12 spools on 3 dowels with notched tails, scalloped header, ledge with scissors |
| TagBoard | 2940/3500 | 8.0x6.1x0.9 | 9 | Front. Cork (Sand material), 4 colour columns of tags on brass hooks with strings, pencil pot, string spool |
| HarnessRack | 2668/3500 | 6.0x6.9x1.9 | 9 | Front. Padded collar with brass hames and bell, strap of 7 sleigh bells, bridle with pompom, draped blanket, tack trunk |
| CookieTable | 3158/3500 | 5.0x3.5x3.0 | 12 | Stand. Gingham cloth with lace hem, turned legs, cookies, gingerbread man, milk, cookie jar, cocoa, candle (Neon), note |

- FACT: both sets report `checks ok` (budgets, the 0.05 min size). Gift parts are WHITE in the JSON with the contract tints. Tag anchors sit on the FRONT face (Roblox -Z). Every toy faces front (+Y Blender).
- FACT: all files are LF. I rendered every model with `--views` and reviewed it at least once.
- OPINION: the train, plane, robot, Jack and the gifts pass "would a 10-year-old screenshot this". The teddy and the decor are solid. The rocking horse is the weakest: its face is fine in profile but plain at 3/4.

## Contract issues (with reasons)
1. Toy envelope 1.8 W x 1.6-2.4 H x 2.4 D: a sitting bear (1.8 D), a tin robot (1.2 D) and a box (2.1 D) can't be 2.4 deep without looking wrong, so I kept them natural. Robot (2.6 H) and Jack (2.7 H) are taller than 2.4, but within +15%. The real constraint is the belt gap. ToyTrain is 2.8 long, so if "2.8-stud gap" means centre-to-centre spacing, two trains touch. Suggest 3.0 spacing, or I shorten the train.
2. "Damaged = darker paint": toys have 5-11 untinted multi-colour parts. Code should darken every part's Color (for example x0.6), not look for a tint flag. Smoke goes at `Top`.
3. Performance (systems): toys average about 8 MeshParts each. With 40 items x 6 plots that is about 1900 moving parts at 30 Hz. Weld the non-root parts to `Root` (unanchored, massless, CanCollide false) and BulkMoveTo only the roots, or ask me for merged 3-4 part versions.
4. Tag about 0.8x0.6 on the front: on GiftBoxTall (body 1.66 wide, ribbon 0.3) the tag can't fit beside the ribbon, so it hangs over it by about 0.1. It looks natural, but noting it.
5. Wall decor (RibbonWall, TagBoard) has its back at Roblox +Z 0.5 from the origin. Place the origin 0.5 off the wall's inner face. I added `Lid` on gifts (lid top centre, for stacking in piles and sacks) and `Stand`/`Front` on decor. These are extras, and nothing requires them.

## Requests to Lead (swt3d.py, not edited by me)
- Render tinted parts in sample colours: review renders show the gifts as plain white. I used `SWT_PREVIEW=1` (look-dev only; never export with it) plus a composed `_sheet_tinted.png`.
- Auto-smooth is 35°, so seg-10 cylinders (36° steps) shade faceted. Suggest 40°.
- Consider adopting my generic helpers from `toys.py` into the kit: `prism_xz`/`prism_yz`, `cbox` (a chamfered box at 28 tris, not 44), `sweep_profile` (any cross-section, mitred corners, V-notch ends), `wrap_patch` (a slab that hugs a surface), `ellipsoid_cap`, `pleated_ring`.
- Coplanar faces between objects z-fight or go black (I fixed two cases). A kit-side warning would help every artist.

## Not done / would improve
- The toys sit at budget with no headroom. With a 2000 budget I'd round the teddy and horse heads and the bow loops (9-10 sided).
- RockingHorse face; HarnessRack blanket (a flat drape with no folds); the PaperRack header bow is small.
- Not tested in Roblox (M2): FBX import scale and axes, MeshPart min size, how Sand and Cardboard look in game.
