# artist-characters report (M1)

## Status
DONE. Set `Characters` is exported: Elf, Reindeer, Sleigh, SleighShaft, Sack1..Sack5, with FBX, JSON, `_sheet.png`, and `_views.png` for Elf, Reindeer and Sleigh. `manifest_to_luau.py` has been run. Files: `art3d/sets/characters.py`, `export/Characters.{fbx,json}`, `export/renders/Characters/*`, the generated `Config/Art/Characters.luau`, and this report.

## Models (FACT: from the run log and the manifest; Roblox X x Y x Z studs)
| Model | tris | objects | size |
|---|---|---|---|
| Elf | 3956 / 4000 | 20 | 2.61 x 4.94 x 1.66 |
| Reindeer | 3946 / 4000 | 18 | 2.36 x 6.58 x 6.21 |
| Sleigh | 3936 / 4000 | 6 | 6.48 x 5.76 x 11.26 |
| SleighShaft | 1056 / 3500 | 3 | 3.36 x 0.44 x 16.12 |
| Sack1..5 | 1166 / 1166 / 1558 / 1754 / 2146 | 2/2/5/6/7 | 4.9 x {1.48, 2.46, 3.90, 4.90, 6.00} x 5.0 |

## Rigs (anchors in Roblox model space)
- **Elf segments**: Torso (root): Tunic (tint Tunic), Belt, Gold (buckle and buttons), Collar. Head: Face, Cheeks, Eyes (eyes and mouth), HatTrim (trim, bobble and glints), Hair, Hat. ArmL/R: Sleeve (tint Tunic), Hand. LegL/R: Stocking, Stripes (tint Tunic), Shoe.
- **Elf anchors**: Neck (0, 2.58, 0); ShoulderL/R (∓0.6, 2.22, 0); HipL/R (∓0.3, 1.2, 0); HandL/R (∓0.73, 1.39, -0.02); Above (0, 5, 0).
- **Reindeer segments**: Body (root): Fur, Belly, Harness (Leather), Bells (GOLD Metal: bells, rings, piping). Head: Head (with the neck), Muzzle, Nose (tint Nose), Eyes, Antlers. Each leg (LegFL/FR/BL/BR): LegXX and HoofXX. Tail: Tail.
- **Reindeer anchors**: Neck (0, 3.5, -1.5); HipFL/FR (∓0.56, 2.46, -1.08); HipBL/BR (∓0.54, 2.56, 1.42); TailBase (0, 3.42, 2.26); HitchFront (0, 3.1, -2.43), a ring under the bell collar; HitchBack (0, 4.12, 0.05), a ring on the back behind the saddle; Above (0, 7, -2.3).
- Every limb starts with a ball centred on its joint anchor. The bell collar covers the neck joint.
- FACT: in a scratch rig test, each segment was rotated ±35-40° about its anchor (Elf walk and wave, Reindeer trot and turn, head and tail). Renders show no gaps at any joint.
- CALC: a positive Roblox X rotation swings a hanging limb forward, which matches `Rig.luau`.

## Props
- **Sleigh** parts: Body (TRED), Trim (GOLD Metal: piping, scrolls, star, bell, lanterns), Runners (BRASS Metal), Seat (HOLLY Fabric), Floor (WoodPlanks), Lamps (Neon). Anchors: Hitch (0, 1, -5); Seat (0, 2.25, -1.95); Sack (0, 1.46, 2.2), on the cargo bed floor; Bell (0, 3.05, -4.78).
- **SleighShaft** parts: Poles (Wood), Bars (TRED; one harness bar 2.95 behind each pair), Fittings (GOLD). Anchors: Back (0, 1, 8); Pair1 (0, 0, -3.6) and Pair2 (0, 0, 4), both at ground level. extra: PairOffsetX = 1.7, Length = 16.
- **Sacks** parts: Sack (DRED velvet, so it stands out from the red sleigh), Tie (gold cord and ribbons), gifts on stages 3-5. The Top anchor sits at the real top; extra.Stage is set. The bow faces Roblox +Z, toward the player loading from behind the sleigh.
- FACT: a scratch composite fits with no overlaps: Sleigh with Sack5 on its Sack anchor, the shaft aligned Back→Hitch, 4 reindeer at Pair ±1.7, and an elf on the Seat.

## Not done / not tested
- Nothing has run in Studio: import and Motor6D behaviour are untested.
- The extreme Rig.luau poses (sort arm at 2.5 rad, takeoff hips at 0.95 rad) were not rendered.
- Renders preview the Tunic as TGREEN through a render-only hook in my file. The FBX and manifest keep it WHITE.

## Requests
- [ ] Lead (`tools/manifest_to_luau.py`): `Art/Characters.luau` has 16 TypeErrors (Machines has 17), because the strict array mixes `tint = nil` and `tint = "x"`. Fix, checked on a scratch copy with 0 errors: emit `export type ArtObject = {..., seg: string?, tint: string?, ...}` and write each object as `({...} :: ArtObject)`.
- [ ] systems (Layout bayBuild): reindeer are placed at side ±3. Use `extra.PairOffsetX` (1.7) instead; at ±3 the pair stands loose and away from the harness bar rings at ±1.62.
- [ ] Lead (`swt3d.py`): `sweep()` swaps its up vector at |t.z| > 0.95, which twists the rings. My parallel-transport `tube()` and a preview-tint render option could move into the kit.

## Contract issues
- "About 12 or fewer objects" can't hold for rigs: each segment × colour is its own MeshPart (Elf 20, Reindeer 18).
- Sleigh is category `character` only through the set default. As a `prop` it would break the 3500 budget at 3936 tris. Please state its category explicitly.
- "SleighShaft 1 H" doesn't fit a pole sitting at hitch height: its box is 0.44 tall with the top at 1.2.
- HitchFront and HitchBack had no defined meaning; I defined them above. Traces should run from HitchBack to the bar-end rings.
- OPINION: with TunicPal Turn = TRED, the turner elf is all red (hat and shoes too). ORANGE or TBLUE would read better. The sleeves and stocking stripes share tint Tunic.
- Optional extras I added: the Reindeer Nose tint (for a Rudolph lead) and an Above anchor for name tags.

## Would improve
Elf shoes read as blobs from 40 studs. Reindeer legs are straight tubes with no knee/hock or fetlock fluff. The sleigh sides are flat in plan view. Sacks 1 and 2 look alike from above.
