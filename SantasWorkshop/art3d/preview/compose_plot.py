"""Compose a full plot from the exported sets and render preview shots.

Lead-owned. Reads export/<Set>.fbx + export/<Set>.json and places models
using plot-local Roblox coordinates (x, y, z, yaw) that mirror Layout.luau,
then renders:
  export/renders/_plot/plot_outside.png   exterior, roof on
  export/renders/_plot/plot_cutaway.png   roof and near walls off, from above
  export/renders/_plot/plot_line.png      close-up of the production line
Run: $BPY art3d/preview/compose_plot.py [--fast]
"""

import json
import math
import os
import sys

import bpy  # noqa: I001
from mathutils import Euler, Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
EXPORT = os.path.join(ROOT, "export")
OUT = os.path.join(EXPORT, "renders", "_plot")
FAST = "--fast" in sys.argv

LIB = {}   # model name -> [objects] (hidden library copies)
MAN = {}   # model name -> manifest entry


def r2b(p):
    """Roblox plot-local (x, y, z) -> Blender (x, -z, y)."""
    return Vector((p[0], -p[2], p[1]))


def load_sets():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lib = bpy.data.collections.new("_lib")
    bpy.context.scene.collection.children.link(lib)
    for fn in sorted(os.listdir(EXPORT)):
        if not fn.endswith(".json"):
            continue
        man = json.load(open(os.path.join(EXPORT, fn)))
        fbx = os.path.join(EXPORT, man.get("fbx", ""))
        if not os.path.exists(fbx):
            print("no fbx for", fn)
            continue
        before = set(bpy.data.objects)
        bpy.ops.import_scene.fbx(filepath=fbx, axis_forward="-Z", axis_up="Y")
        new = [o for o in bpy.data.objects if o not in before]
        for o in new:
            for c in list(o.users_collection):
                c.objects.unlink(o)
            lib.objects.link(o)
            o.hide_render = True
            o.hide_viewport = True
            name = o.name.split("__")[0]
            LIB.setdefault(name, []).append(o)
        for k, v in man["models"].items():
            MAN[k] = v
    print("library:", len(LIB), "models")


SCENE = None


def _srgb(c):
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def anchor_world(name, pos, yaw, anchor):
    """World (Roblox plot-local) position of a model anchor when placed at pos/yaw."""
    a = MAN[name]["anchors"][anchor]
    th = math.radians(yaw)
    x = a[0] * math.cos(th) + a[2] * math.sin(th)
    z = -a[0] * math.sin(th) + a[2] * math.cos(th)
    return (pos[0] + x, pos[1] + a[1], pos[2] + z)


def place(name, pos, yaw=0.0, anchor=None, anchor_to=None, hide_parts=(), scale=1.0, tints=None):
    """Place model `name` at plot-local Roblox pos with yaw (deg about up).
    If anchor is given, the model is moved so that anchor lands on anchor_to."""
    if name not in LIB:
        return None
    rot = Matrix.Rotation(math.radians(yaw), 4, "Z")
    loc = r2b(pos)
    if anchor and anchor_to is not None and anchor in MAN[name].get("anchors", {}):
        a = MAN[name]["anchors"][anchor]
        a_b = Vector((a[0], -a[2], a[1])) * scale
        loc = r2b(anchor_to) - (rot.to_3x3() @ a_b)
    mat = Matrix.Translation(loc) @ rot @ Matrix.Scale(scale, 4)
    made = []
    tint_of = {o["part"]: o.get("tint") for o in MAN[name]["objects"]}
    for src in LIB[name]:
        part = src.name.split("__", 1)[1].split(".")[0]
        if part in hide_parts:
            continue
        o = src.copy()
        t = tint_of.get(part)
        if tints and t in tints:
            tmat = src.active_material.copy()
            bsdf = tmat.node_tree.nodes.get("Principled BSDF")
            if bsdf:
                bsdf.inputs["Base Color"].default_value = (*[_srgb(c) for c in tints[t]], 1)
            o.data = src.data.copy()
            o.data.materials.clear()
            o.data.materials.append(tmat)
        o.hide_render = False
        o.hide_viewport = False
        o.matrix_world = mat @ src.matrix_world
        SCENE.objects.link(o)
        made.append(o)
    return made


def arc_point(t, cx=0.0, cz=45.0, r=18.0):
    th = math.pi * (1 - t)
    x, z = cx + r * math.cos(th), cz + r * math.sin(th)
    # tangent direction of travel (increasing t): d/dt
    dx, dz = r * math.sin(th) * math.pi, -r * math.cos(th) * math.pi
    yaw = math.degrees(math.atan2(-dx, -dz))  # yaw so that -Z (front) points along travel
    return (x, z, yaw)


BAY = [(204, 40, 48), (38, 140, 72), (52, 110, 200), (240, 186, 60)]
GIFT_TINTS = [
    {"Paper": (204, 40, 48), "Ribbon": (240, 186, 60), "Tag": (38, 140, 72)},
    {"Paper": (38, 140, 72), "Ribbon": (248, 248, 250), "Tag": (204, 40, 48)},
    {"Paper": (52, 110, 200), "Ribbon": (240, 186, 60), "Tag": (240, 186, 60)},
    {"Paper": (128, 80, 180), "Ribbon": (248, 248, 250), "Tag": (52, 110, 200)},
]


def build_plot():
    global SCENE
    SCENE = bpy.data.collections.new("_plot")
    bpy.context.scene.collection.children.link(SCENE)
    # floors (10x10 tiles): dept rooms by z range
    rooms = [("FloorPlanks", 35, 75), ("FloorTiles", 5, 35), ("FloorStone", -25, 5), ("FloorStraw", -75, -25)]
    for model, z0, z1 in rooms:
        for x in range(-45, 50, 10):
            for z in range(z0 + 5, z1, 10):
                place(model, (x, 0, z))
    # walls: left (x=-50, outside -X: yaw 90), right (x=50, yaw -90), back (z=75, yaw 180)
    for i, z in enumerate(range(-70, 75, 10)):
        lw = "WallElfDoor" if z == 10 else ("WallWindow" if i % 3 == 1 else "WallPlain")
        place(lw, (-50, 0, z), 90)
        place("WallWindow" if i % 3 == 1 else "WallPlain", (50, 0, z), -90)
    for i, x in enumerate(range(-45, 50, 10)):
        place("WallWindow" if i % 3 == 1 else "WallPlain", (x, 0, 75), 180)
    for x in (-45, 45):
        place("WallPlain", (x, 0, -75), 0)
    for (x, z) in ((-50, -75), (50, -75), (-50, 75), (50, 75)):
        place("WallCorner", (x, 0, z))
    place("ElfDoor", (-50.2, 0, 10), 90)
    place("DoorFrame", (0, 0, -75))
    place("BigDoorLeaf", (-20, 0, -75.6), 0, hide_parts=("Wreath", "Bow", "Berries"))
    place("BigDoorLeaf", (20, 0, -75.6), 0, hide_parts=("Sign", "Snowflake"))
    # roof
    for z in range(-70, 75, 10):
        place("RoofSection", (0, 22, z))
    place("RoofGable", (0, 22, -75))
    place("RoofGable", (0, 22, 75), 180)

    # --- Dept 1: toy prep line
    place("Belt1Arc", (0, 0, 45))
    place("ToyDropper", (-18, 0, 45), -90)
    for name, t in (("TurnGate", 0.12), ("DamageChecker", 0.35), ("Repairer", 0.55), ("MagicMaker", 0.75)):
        x, z, yaw = arc_point(t)
        place(name, (x, 0, z), yaw)
    place("EndChute", (18, 0, 43), 0, anchor="In", anchor_to=(18, 3.0, 45))
    if "EndChute" in MAN and "SellBin" in MAN:
        out = anchor_world("EndChute", (18, 0, 45 - MAN["EndChute"]["anchors"]["In"][2]), 0, "Out")
        place("SellBin", (out[0], 0, out[2]), 0, anchor="In", anchor_to=(out[0], MAN["SellBin"]["anchors"]["In"][1], out[2]))
    place("Workbench", (-36, 0, 66), 180)
    place("ToyShelves", (-20, 0, 73), 180)
    place("ToyShelves", (20, 0, 73), 180)
    place("Workbench", (36, 0, 66), 180)
    # toys on belt 1
    toys = ["ToyTrain", "TeddyBear", "RockingHorse", "ToyRobot", "ToyPlane", "JackInTheBox"]
    for i, t in enumerate((0.05, 0.12, 0.22, 0.30, 0.42, 0.5, 0.62, 0.7, 0.82, 0.92)):
        x, z, yaw = arc_point(t)
        place(toys[i % len(toys)], (x, 3.0, z), yaw + (90 if t <= 0.12 else 0), tints=GIFT_TINTS[i % 4])

    # --- Dept 2: wrapping
    place("Belt2Straight", (0, 0, 20))
    place("WrapTable", (0, 0, 16), 0, anchor="Gift", anchor_to=(0, 3, 20))
    place("PaperRack", (-36, 0, 32), 180)
    place("RibbonWall", (36, 0, 34), 180)
    for i, x in enumerate((18, 12, 6, -6, -12, -18)):
        place(["ToyRobot", "ToyTrain", "TeddyBear"][i % 3] if x > 0 else ["GiftBox", "GiftBoxTall", "GiftBoxWide"][i % 3],
              (x, 3.0, 20), 90, tints=GIFT_TINTS[i % 4])

    # --- Dept 3: sorting
    place("Sorter", (0, 0, -10))
    place("TagBoard", (-30, 0, -2), 180)

    # --- Dept 4: loading
    for i, x in enumerate((-33, -11, 11, 33)):
        place("LoadingBay", (x, 0, -30), 0, tints={"Bay": BAY[i]})
        place("Sleigh", (x, 0, -40))
        sp = anchor_world("Sleigh", (x, 0, -40), 0, "Sack")
        place("Sack%d" % (5 - i), (sp[0], sp[1], sp[2]))
        hitch = anchor_world("Sleigh", (x, 0, -40), 0, "Hitch")
        back = MAN["SleighShaft"]["anchors"]["Back"]
        shaft_pos = (hitch[0] - back[0], hitch[1] - back[1], hitch[2] - back[2])
        place("SleighShaft", shaft_pos)
        off = MAN["SleighShaft"]["extra"].get("PairOffsetX", 1.7)
        for pr in ("Pair1", "Pair2"):
            pc = anchor_world("SleighShaft", shaft_pos, 0, pr)
            for dx in (-off, off):
                place("Reindeer", (pc[0] + dx, 0, pc[2]), 0, tints={"Nose": (200, 30, 40)} if (i == 0 and pr == "Pair1") else None)
        pile = anchor_world("LoadingBay", (x, 0, -30), 0, "Pile")
        for j in range(3):
            place(["GiftBox", "GiftBoxWide", "GiftBoxTall"][j], (pile[0] - 2.2 + j * 2.2, pile[1], pile[2]), 15 * j,
                  tints={"Paper": BAY[i], "Ribbon": (250, 240, 220), "Tag": BAY[i]})
    place("HayBale", (-46, 0, -45), 90)
    place("HarnessRack", (46, 0, -45), -90)
    place("ChristmasTree", (-38, 0, -12))

    # elves at work
    place("Elf", (-12.5, 0, 50), -120, tints={"Tunic": (38, 140, 72)})
    place("Elf", (0, 0, 12.6), 180, tints={"Tunic": (52, 110, 200)})
    place("Elf", (0, 0, -3), 180, tints={"Tunic": (240, 130, 40)})

    # --- outdoor
    for (x, z) in ((-62, -60), (-66, -20), (-60, 30), (-64, 70), (62, -55), (66, -10), (60, 40), (64, 74)):
        place("PineTreeTall" if (x + z) % 3 else "PineTree", (x, 0, z))
    for x in range(-55, 60, 10):
        place("CandyFence", (x, 0, -95))
    place("PlotSign", (-30, 0, -88))
    place("LampPost", (-45, 0, -85))
    place("LampPost", (45, 0, -85))
    place("Snowman", (30, 0, -90))
    for i, (x, z) in enumerate(((-58, 0), (58, 20), (0, -100), (-30, 90))):
        place("SnowDrift%d" % (i % 3 + 1), (x, 0, z))
    # pads (a few, as if waiting)
    place("Pad", (-8, 0, 30))
    place("Pad", (8, 0, 30))


def render(shots):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 16 if FAST else 48
    sc.cycles.use_denoising = True
    sc.render.resolution_x = 960 if FAST else 1600
    sc.render.resolution_y = 600 if FAST else 1000
    sc.view_settings.view_transform = "Standard"
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.32, 0.42, 0.62, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.8
    sc.world = world
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.0
    sun.data.color = (1.0, 0.9, 0.78)
    sun.rotation_euler = Euler((math.radians(55), 0, math.radians(200)))
    sc.collection.objects.link(sun)
    # snow ground
    bpy.ops.mesh.primitive_plane_add(size=600, location=(0, 0, -0.62))
    g = bpy.context.object
    m = bpy.data.materials.new("snow")
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.85, 0.9, 0.97, 1)
    g.data.materials.append(m)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    os.makedirs(OUT, exist_ok=True)
    for name, loc, target, lens, hide in shots:
        for o in SCENE.objects:
            o.hide_render = any(o.name.startswith(h) for h in hide)
        cam.location = r2b(loc)
        d = (r2b(target) - cam.location).normalized()
        cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        cam.data.lens = lens
        cam.data.clip_end = 2000
        sc.render.filepath = os.path.join(OUT, name + ".png")
        bpy.ops.render.render(write_still=True)
        print("wrote", sc.render.filepath)


if __name__ == "__main__":
    load_sets()
    build_plot()
    roof = ("RoofSection", "RoofGable")
    near_walls = roof + ("WallPlain", "WallWindow", "WallCorner", "DoorFrame", "BigDoorLeaf", "WallElfDoor", "ElfDoor")
    render([
        ("plot_outside", (-120, 70, -170), (0, 10, 0), 32, ()),
        ("plot_cutaway", (-90, 150, -150), (0, 0, 5), 30, roof),
        ("plot_line", (-30, 34, 0), (0, 3, 40), 30, near_walls),
    ])
