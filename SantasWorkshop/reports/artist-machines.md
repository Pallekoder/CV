# artist-machines report (M1)

## Status
DONE: all 16 `Machines` models are exported. The files are `export/Machines.fbx`, `export/Machines.json`, the renders in `export/renders/Machines/` (`_sheet.png`, plus `*_views.png` for ToyDropper, Sorter, Repairer and DamageChecker) and `Art/Machines.luau`, regenerated with `tools/manifest_to_luau.py`. Lint shows 0 errors.
Files touched: `art3d/sets/machines.py`, `export/Machines.*`, `export/renders/Machines/*`, `reports/artist-machines.md` and the generated `src/.../Config/Art/*`.

## Models (FACT, from the last full run; size is W x H x D in Roblox studs)
| Model | Tris | Size | Objs | Anchors |
|---|---|---|---|---|
| Pad | 1306 | 6.0x0.5x6.0 | 4 | Label |
| Belt1Arc | 9176 | 41.5x3.6x21.6 | 6 | Start, End (+ extra.Radius=18) |
| Belt2Straight | 6096 | 46.0x3.6x5.5 | 6 | Start, End |
| ToyDropper | 7748 | 8.1x12.4x7.5 | 13 | Spout, UpgradeSign, GearAxis |
| TurnGate | 2038 | 6.1x5.4x1.4 | 7 | Hinge, Toy |
| DamageChecker | 3332 | 7.8x8.3x2.9 | 11 | Scan, Light |
| Repairer | 4820 | 7.8x8.5x3.9 | 9 | Shoulder, Elbow, Strike (+ meta.rig) |
| MagicMaker | 3150 | 8.3x8.7x2.9 | 6 | StarCenter, Burst |
| EndChute | 2880 | 4.2x4.3x3.8 | 5 | In, Out |
| SellBin | 2626 | 5.7x4.0x5.2 | 8 | In |
| TubeRing | 640 | 3.2x3.2x0.8 | 2 | (origin = ring centre) |
| TubeFunnel | 1792 | 4.1x4.1x3.0 | 3 | Mouth, Neck |
| WrapTable | 3274 | 8.0x4.5x3.6 | 9 | Gift, Stand |
| Sorter | 7430 | 11.6x9.4x9.3 | 16 | In, Hold, SpinAxis, OutRed/Green/Blue/Gold |
| LoadingBay | 2546 | 9.0x4.0x6.2 | 6 | Drop, Pile, Sign, Stand |
| ElfDoor | 1968 | 5.3x8.2x1.8 | 9 | Hinge, Out |

- FACT: every part name, tint, seg, material and anchor listed in the contract exists. The only check warning is Belt1Arc at 9176 > 8000. The Lead allowed up to 10000 for it, and no single object goes over 3300 tris.
- FACT: Belt1Arc's centreline is radius 18 from (-18,0) through the back to (18,0), with the belt top at Z=3 and 48 arc segments. It has a rubber belt, end drums, steel side channels with roller ends showing under them, 8 leg pairs with feet, and candy-cane rails that hook over both ends (checked in a close-up render).
- CALC: ToyDropper gantry legs clear the Belt1Arc channels by 0.15 at the back right. A 2.4-tall toy spawned at Spout (Y 3.2) clears the spout bell (5.64) and the cross beams.
- CALC: Repairer `meta.anim.strikeDeg` = Shoulder +9.5°, Elbow -3.25°, about Roblox Z. That pose moves the hammer face 0.75 studs straight down. It was solved by 2-link IK in the script.
- OPINION: these pass the 10-year-old test: gumball dropper, magnifier checker, candy-mallet arm, star arch, coin tub, peppermint sorter. The weakest are TubeRing (plain, but it is a joint) and the Sorter 3/4 view (four big collars crowd it).

## Conventions code must know (please copy into CONTRACT.md)
- Belt attachments (TurnGate, DamageChecker, Repairer, MagicMaker): the origin is the belt centreline on the GROUND, and +Y Blender (LookVector) is the travel direction. Place them with `cframeAt(s) * CFrame.new(0,-3,0)`. Side machinery stands on +X, the outside of Belt1Arc. The checker screen faces -X, toward the player. The Toy, Scan, Strike and Burst anchors are all (0,3,0).
- ToyDropper: the origin is the Belt1Arc Start on the ground, and the belt leaves out of its back. The Gear spins about X.
- TurnGate: open the arm with `CFrame.Angles(0,0,rad(-88))` at Hinge. MagicMaker: the Star spins about Y. ElfDoor: `+100°` about Y at Hinge opens it into the room. These are all in `meta`.
- EndChute: put In on the belt End. The SellBin origin goes at the chute origin plus `meta.sellBinOffset` (0,0,-3.6). The chute lip (Out, Y 2.62) then overhangs the bin rim (Y 2.3).
- Sorter: the collars fan toward the bays (Red -57°, Green -21°, Blue +21°, Gold +57°). `meta.chutes.outDir` gives each tube's start direction. The collars take the 1.4-radius glass tube.
- TubeRing and TubeFunnel: their axis is the LookVector. The funnel origin is the neck (tube joint) and the Mouth is +3 along the front.
- LoadingBay: part `Accent` (tint="Bay", WHITE) holds the post caps, the fascia and the pennant, so bays can show their colour.

## Contract problems (with reasons)
1. TurnGate at 2x3x1 can't work. The post must stand outside the rail (|x| >= 2.6), the arm must clear the rails (Y > 3.66), and it must reach past the centre to stop a 1.8-wide toy. So it is 6.1x5.4x1.4.
2. ToyDropper H is 12.4, not 11. Toys up to 2.4 tall spawn at Y 3.2 and travel 3 studs under the body, so the body must start above 5.6. The body and globe add the rest.
3. The SellBin is 4 tall but must catch from a chute starting at belt height 3, so a rim at 4 is impossible. The rim is at 2.3, and the coin sign and candy cane make up the 4.
4. LoadingBay H 1.5 only covers the deck and rails (1.85). The fill-% sign must be readable, so it brings H to 4.0.
5. Repairer: a rig root needs a segment, but the contract gives `Base` no seg. All static parts are now seg="Base" with rig root "Base". Attachment sizes include the belt-centre origin offset, so the Repairer is 7.8 wide, not 5.
6. WrapTable: Layout puts the table centre 4 studs from the belt centre, and the rail half-width is 2.6. That leaves 1.4 behind the centre, so the table is 3.4 deep (y -1.3..2.1), not 4.

## Not done / not tested
- Nothing is tested in Studio. That covers Glass see-through on the dropper globe and checker lens, Neon/Glass transparency, MeshPart import, and SurfaceGui fit on `Sign`/`Top`.
- There is no collision tuning: every part collides except Neon bulbs, the beam, the ring and the lens.

**Next:** lighter Sorter collars, belt bulbs/garland along the outer rail, and a proper scanner screen glow. A taller elf-height lever on the Sorter and Neon-lit gauges would also help.

## Requests
- [ ] Lead: add the attachment placement convention, the SellBin offset and the contract size fixes above to CONTRACT.md.
- [ ] systems: use `meta.placement`, `meta.sellBinOffset` and `meta.chutes.outDir` when building Layout/Builds.
- [ ] gameplay: use `meta.anim.strikeDeg` (Repairer), `meta.arm` (TurnGate), `meta.door` (ElfDoor), `meta.star` and `meta.gear`.
