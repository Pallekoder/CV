"""swt3d: the shared Blender kit for Santa's Workshop Tycoon art sets.

Every set script (art3d/sets/<set>.py) declares models with @model and ends
with run_set(). Running a set exports, into SantasWorkshop/export/:
  <Set>.fbx                 every model's objects, each model at the origin
  <Set>.json                manifest: per model, its objects (Roblox-space
                            centre/size, colour, material, tint, segment),
                            anchors, extra numbers and meta
  renders/<Set>/<Model>.png beauty render, 3/4 view
  renders/<Set>/_sheet.png  contact sheet of the whole set
  renders/<Set>/<Model>_views.png  front/side/top/3-4 (with --views)

Conventions (CONTRACT.md has the full list):
  * 1 Blender unit = 1 stud. Z is up. A model's FRONT faces Blender +Y,
    its right is +X. The origin is the model pivot: ground centre for props.
  * Roblox space = (bx, bz, -by): FRONT becomes -Z (LookVector), up is +Y.
  * Each object has one colour and one Roblox material, and becomes one
    MeshPart. Objects of the same colour/material in one model should be one
    object; split only when code needs it (tint, segment, animation).
  * No textures. Flat palette colours. Chamfer edges, don't leave raw boxes.

Run (cloud):  python art3d/sets/toys.py [--only A,B] [--views] [--no-render]
Run (PC):     blender -b --factory-startup -P art3d/sets/toys.py -- [args]
"""

from __future__ import annotations

import json
import math
import os
import sys
from dataclasses import dataclass, field

import bpy  # noqa: I001  (bpy must come before bmesh/mathutils)
import bmesh
from mathutils import Euler, Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))  # SantasWorkshop/
EXPORT = os.path.join(ROOT, "export")

# ---------------------------------------------------------------- palette
# RGB 0-255. Use these names; add new colours here (Lead approves).
PAL = {
    # reds / greens of Christmas
    "TRED": (204, 40, 48),  # toy / candy red
    "DRED": (140, 24, 32),  # deep red, shadows, velvet
    "TGREEN": (38, 140, 72),  # elf / toy green
    "HOLLY": (24, 96, 56),  # dark pine green
    "MINT": (120, 210, 170),
    # gold / warm
    "GOLD": (240, 186, 60),
    "BRASS": (196, 150, 70),
    "WARM": (255, 214, 120),  # warm light (Neon)
    "CREAM": (250, 236, 210),
    "SKIN": (246, 200, 170),
    "SKIN2": (214, 160, 120),
    "BLUSH": (240, 150, 150),
    # cool
    "SNOW": (236, 244, 255),
    "ICE": (170, 220, 255),
    "SKY": (90, 150, 220),
    "TBLUE": (52, 110, 200),  # toy blue
    "NAVY": (34, 48, 96),
    "PURPLE": (128, 80, 180),
    "PINK": (240, 120, 170),
    "ORANGE": (240, 130, 40),
    "YELLOW": (250, 210, 60),
    # woods
    "WOOD": (160, 104, 60),  # light pine planks
    "WOODD": (110, 68, 40),  # dark wood, beams
    "WOODL": (206, 160, 112),  # bleached wood, tables
    "STRAW": (228, 196, 110),
    # metals / neutrals
    "IRON": (60, 62, 74),
    "STEEL": (150, 156, 168),
    "SILVER": (200, 206, 214),
    "WHITE": (248, 248, 250),
    "BLACK": (28, 28, 34),
    "BROWN": (122, 80, 52),  # teddy / reindeer fur
    "BROWNL": (176, 128, 84),
    "TAN": (214, 180, 140),
    "GLASS": (200, 235, 255),
    "PADGREEN": (40, 200, 90),
    "PADDARK": (26, 90, 52),
}

MATERIALS = {
    "SmoothPlastic", "Plastic", "Neon", "Glass", "Wood", "WoodPlanks", "Metal",
    "Foil", "DiamondPlate", "CorrodedMetal", "Fabric", "Snow", "Ice", "Glacier",
    "Brick", "Cobblestone", "Concrete", "Slate", "Granite", "Marble", "Pebble",
    "Sand", "Grass", "Leather", "Plaster", "Rubber", "Carpet", "Cardboard",
    "CeramicTiles", "ClayRoofTiles", "RoofShingles",
}

BUDGET = {  # max triangles per whole model, by category
    "toy": 1600, "gift": 800, "prop": 3500, "machine": 8000,
    "character": 4000, "building": 12000, "nature": 3000, "fx": 600,
}
MAX_TRIS_PER_OBJECT = 10000

# -------------------------------------------------------------- registry
REG: dict[str, "Model"] = {}
_FUNCS: dict[str, tuple] = {}


def model(name: str, category: str):
    """Decorator: @model("ToyTrain", "toy") def ToyTrain(m): ..."""
    def deco(fn):
        _FUNCS[name] = (fn, category)
        return fn
    return deco


# --------------------------------------------------------------- helpers
def rx(d): return Euler((math.radians(d), 0, 0)).to_matrix().to_4x4()
def ry(d): return Euler((0, math.radians(d), 0)).to_matrix().to_4x4()
def rz(d): return Euler((0, 0, math.radians(d))).to_matrix().to_4x4()


def _rot(rot):
    """rot: None | (dx,dy,dz) degrees XYZ euler | 4x4 Matrix."""
    if rot is None:
        return Matrix.Identity(4)
    if isinstance(rot, Matrix):
        return rot.to_4x4()
    return Euler(tuple(math.radians(a) for a in rot)).to_matrix().to_4x4()


def _axis_matrix(axis):
    """Matrix that turns a Z-aligned primitive to the given axis."""
    if axis in ("Z", "z", None):
        return Matrix.Identity(4)
    if axis in ("X", "x"):
        return ry(90)
    if axis in ("Y", "y"):
        return rx(-90)
    # free vector
    v = Vector(axis).normalized()
    q = Vector((0, 0, 1)).rotation_difference(v)
    return q.to_matrix().to_4x4()


def to_roblox(v):
    """Blender (x,y,z) -> Roblox (x, z, -y). Front +Y becomes -Z."""
    return [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]


def size_to_roblox(s):
    return [round(abs(s[0]), 4), round(abs(s[2]), 4), round(abs(s[1]), 4)]


# ----------------------------------------------------------------- object
class Obj:
    """One MeshPart-to-be: a bmesh that primitives are merged into."""

    def __init__(self, model: "Model", part: str, color, material, seg, tint,
                 collide, transparency, shade):
        self.model = model
        self.part = part
        self.name = f"{model.name}__{part}"
        if isinstance(color, str):
            if color not in PAL:
                raise ValueError(f"{self.name}: unknown palette colour {color}")
            color = PAL[color]
        self.color = tuple(int(c) for c in color)
        if material not in MATERIALS:
            raise ValueError(f"{self.name}: unknown material {material}")
        self.material = material
        self.seg = seg
        self.tint = tint
        self.collide = collide
        self.transparency = transparency
        self.shade = shade  # "flat" | "smooth" | "auto"
        self.bm = bmesh.new()
        self.hint = None  # placeholder shape hint from the largest primitive
        self._hint_vol = -1.0

    # ---- internals
    def _merge(self, tmp: bmesh.types.BMesh, mat: Matrix, hint, vol):
        bmesh.ops.transform(tmp, matrix=mat, verts=tmp.verts)
        me = bpy.data.meshes.new("_tmp")
        tmp.to_mesh(me)
        tmp.free()
        self.bm.from_mesh(me)
        bpy.data.meshes.remove(me)
        if vol > self._hint_vol:
            self._hint_vol, self.hint = vol, hint

    @staticmethod
    def _place(center, rot, extra=None):
        m = Matrix.Translation(Vector(center)) @ _rot(rot)
        if extra is not None:
            m = m @ extra
        return m

    # ---- primitives (all sizes in studs, centre-based)
    def box(self, center, size, bevel=0.08, rot=None, segments=1):
        tmp = bmesh.new()
        bmesh.ops.create_cube(tmp, size=1.0)
        bmesh.ops.scale(tmp, vec=Vector(size), verts=tmp.verts)
        if bevel and bevel > 0:
            b = min(bevel, min(size) * 0.45)
            bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=b, segments=segments,
                            profile=0.5, affect="EDGES", clamp_overlap=True)
        self._merge(tmp, self._place(center, rot), "box", size[0] * size[1] * size[2])
        return self

    def cyl(self, center, r, depth, seg=16, axis="Z", rot=None, r2=None, bevel=0.0, cap=True):
        """Cylinder (or cone/frustum with r2) along axis, centred."""
        tmp = bmesh.new()
        bmesh.ops.create_cone(tmp, cap_ends=cap, cap_tris=False, segments=seg,
                              radius1=r, radius2=r if r2 is None else r2, depth=depth)
        if bevel and cap:
            rim = [e for e in tmp.edges if len(e.link_faces) == 2 and
                   any(len(f.verts) > 4 for f in e.link_faces)]
            if rim:
                bmesh.ops.bevel(tmp, geom=rim, offset=min(bevel, depth * 0.4, r * 0.4),
                                segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        ax = axis if isinstance(axis, str) else "V"
        self._merge(tmp, self._place(center, rot, _axis_matrix(axis)), f"cyl:{ax}",
                    math.pi * max(r, r2 or 0) ** 2 * depth)
        return self

    def cone(self, center, r, depth, seg=16, axis="Z", rot=None, r_top=0.0):
        return self.cyl(center, r, depth, seg=seg, axis=axis, rot=rot, r2=r_top)

    def sphere(self, center, r, seg=12, rings=8, scale=(1, 1, 1), rot=None):
        tmp = bmesh.new()
        bmesh.ops.create_uvsphere(tmp, u_segments=seg, v_segments=rings, radius=r)
        bmesh.ops.scale(tmp, vec=Vector(scale), verts=tmp.verts)
        self._merge(tmp, self._place(center, rot), "ball",
                    4.19 * r ** 3 * scale[0] * scale[1] * scale[2])
        return self

    def ico(self, center, r, subdiv=1, scale=(1, 1, 1), rot=None):
        tmp = bmesh.new()
        bmesh.ops.create_icosphere(tmp, subdivisions=subdiv, radius=r)
        bmesh.ops.scale(tmp, vec=Vector(scale), verts=tmp.verts)
        self._merge(tmp, self._place(center, rot), "ball",
                    4.19 * r ** 3 * scale[0] * scale[1] * scale[2])
        return self

    def torus(self, center, R, r, seg=24, seg_minor=8, axis="Z", rot=None, arc=360.0):
        """Torus (or partial arc in degrees) lying in the plane normal to axis."""
        tmp = bmesh.new()
        n = seg if arc >= 360 else seg + 1
        rings = []
        for i in range(n):
            a = math.radians(arc) * i / seg
            ca, sa = math.cos(a), math.sin(a)
            ring = []
            for j in range(seg_minor):
                b = 2 * math.pi * j / seg_minor
                rr = R + r * math.cos(b)
                ring.append(tmp.verts.new((rr * ca, rr * sa, r * math.sin(b))))
            rings.append(ring)
        for i in range(len(rings) - (0 if arc >= 360 else 1)):
            a, b = rings[i], rings[(i + 1) % len(rings)]
            for j in range(seg_minor):
                tmp.faces.new((a[j], a[(j + 1) % seg_minor], b[(j + 1) % seg_minor], b[j]))
        if arc < 360:
            tmp.faces.new(list(reversed(rings[0])))
            tmp.faces.new(rings[-1])
        self._merge(tmp, self._place(center, rot, _axis_matrix(axis)), "box",
                    2 * math.pi * R * math.pi * r * r * arc / 360)
        return self

    def lathe(self, profile, center=(0, 0, 0), seg=16, axis="Z", rot=None, scale=(1, 1, 1),
              cap_bottom=True, cap_top=True):
        """Revolve [(radius, z), ...] (bottom to top) around Z."""
        tmp = bmesh.new()
        rings = []
        for (rad, z) in profile:
            ring = []
            for i in range(seg):
                a = 2 * math.pi * i / seg
                ring.append(tmp.verts.new((rad * math.cos(a), rad * math.sin(a), z)))
            rings.append(ring)
        for k in range(len(rings) - 1):
            a, b = rings[k], rings[k + 1]
            for i in range(seg):
                tmp.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i]))
        if cap_bottom and profile[0][0] > 1e-4:
            tmp.faces.new(list(reversed(rings[0])))
        if cap_top and profile[-1][0] > 1e-4:
            tmp.faces.new(rings[-1])
        bmesh.ops.remove_doubles(tmp, verts=tmp.verts, dist=1e-5)
        bmesh.ops.scale(tmp, vec=Vector(scale), verts=tmp.verts)
        rmax = max(p[0] for p in profile)
        h = profile[-1][1] - profile[0][1]
        self._merge(tmp, self._place(center, rot, _axis_matrix(axis)), "cyl:Z",
                    math.pi * rmax * rmax * abs(h))
        return self

    def sweep(self, points, r, seg=8, closed=False, cap=True, scale_fn=None):
        """Sweep a circle of radius r along a polyline [(x,y,z), ...]."""
        pts = [Vector(p) for p in points]
        tmp = bmesh.new()
        rings = []
        for i, p in enumerate(pts):
            if closed:
                t = (pts[(i + 1) % len(pts)] - pts[i - 1]).normalized()
            elif i == 0:
                t = (pts[1] - pts[0]).normalized()
            elif i == len(pts) - 1:
                t = (pts[-1] - pts[-2]).normalized()
            else:
                t = (pts[i + 1] - pts[i - 1]).normalized()
            up = Vector((0, 0, 1)) if abs(t.z) < 0.95 else Vector((1, 0, 0))
            n1 = t.cross(up).normalized()
            n2 = t.cross(n1).normalized()
            rr = r * (scale_fn(i / max(1, len(pts) - 1)) if scale_fn else 1.0)
            ring = []
            for j in range(seg):
                a = 2 * math.pi * j / seg
                ring.append(tmp.verts.new(p + (n1 * math.cos(a) + n2 * math.sin(a)) * rr))
            rings.append(ring)
        last = len(rings) if closed else len(rings) - 1
        for k in range(last):
            a, b = rings[k], rings[(k + 1) % len(rings)]
            for j in range(seg):
                tmp.faces.new((a[j], a[(j + 1) % seg], b[(j + 1) % seg], b[j]))
        if cap and not closed:
            tmp.faces.new(list(reversed(rings[0])))
            tmp.faces.new(rings[-1])
        length = sum((pts[i + 1] - pts[i]).length for i in range(len(pts) - 1))
        self._merge(tmp, Matrix.Identity(4), "box", math.pi * r * r * length)
        return self

    def beam(self, a, b, w, h, bevel=0.05, up=(0, 0, 1)):
        """Rectangular beam from point a to point b (w across, h along `up`)."""
        a, b = Vector(a), Vector(b)
        d = b - a
        L = d.length
        x = d.normalized()
        upv = Vector(up)
        if abs(x.dot(upv)) > 0.99:
            upv = Vector((1, 0, 0))
        y = upv.cross(x).normalized()
        z = x.cross(y).normalized()
        basis = Matrix((x, y, z)).transposed().to_4x4()
        tmp = bmesh.new()
        bmesh.ops.create_cube(tmp, size=1.0)
        bmesh.ops.scale(tmp, vec=Vector((L, w, h)), verts=tmp.verts)
        if bevel:
            bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=min(bevel, w * 0.4, h * 0.4),
                            segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
        mat = Matrix.Translation((a + b) / 2) @ basis
        self._merge(tmp, mat, "box", L * w * h)
        return self

    def prism(self, center, poly2d, depth, axis="Z", rot=None, bevel=0.0):
        """Extrude a 2D polygon [(x,y),...] (CCW) by depth along axis, centred."""
        tmp = bmesh.new()
        bot = [tmp.verts.new((x, y, -depth / 2)) for (x, y) in poly2d]
        top = [tmp.verts.new((x, y, depth / 2)) for (x, y) in poly2d]
        tmp.faces.new(list(reversed(bot)))
        tmp.faces.new(top)
        n = len(poly2d)
        for i in range(n):
            tmp.faces.new((bot[i], bot[(i + 1) % n], top[(i + 1) % n], top[i]))
        if bevel:
            bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel, segments=1,
                            profile=0.5, affect="EDGES", clamp_overlap=True)
        xs = [p[0] for p in poly2d]
        ys = [p[1] for p in poly2d]
        self._merge(tmp, self._place(center, rot, _axis_matrix(axis)), "box",
                    (max(xs) - min(xs)) * (max(ys) - min(ys)) * depth)
        return self

    def wedge(self, center, size, rot=None, bevel=0.0):
        """Ramp: full height at -Y end, zero at +Y end (rotate as needed)."""
        sx, sy, sz = size
        poly = [(-sy / 2, -sz / 2), (sy / 2, -sz / 2), (-sy / 2, sz / 2)]
        # prism in the YZ plane extruded along X
        tmp_obj = Obj.__new__(Obj)
        m = Matrix.Translation(Vector(center)) @ _rot(rot) @ ry(90) @ rz(90)
        tmp = bmesh.new()
        bot = [tmp.verts.new((x, y, -sx / 2)) for (x, y) in poly]
        top = [tmp.verts.new((x, y, sx / 2)) for (x, y) in poly]
        tmp.faces.new(list(reversed(bot)))
        tmp.faces.new(top)
        for i in range(3):
            tmp.faces.new((bot[i], bot[(i + 1) % 3], top[(i + 1) % 3], top[i]))
        if bevel:
            bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel, segments=1,
                            profile=0.5, affect="EDGES", clamp_overlap=True)
        self._merge(tmp, m, "box", sx * sy * sz / 2)
        return self

    def mesh(self, verts, faces, center=(0, 0, 0), rot=None):
        """Raw geometry for anything the primitives can't make."""
        tmp = bmesh.new()
        vs = [tmp.verts.new(v) for v in verts]
        for f in faces:
            tmp.faces.new([vs[i] for i in f])
        self._merge(tmp, self._place(center, rot), "box", 0)
        return self

    def transform(self, mat: Matrix):
        """Apply a matrix to everything in this object so far."""
        bmesh.ops.transform(self.bm, matrix=mat, verts=self.bm.verts)
        return self

    def mirror_x(self):
        """Mirror everything so far across X=0 and keep both halves."""
        copy = self.bm.copy()
        bmesh.ops.scale(copy, vec=(-1, 1, 1), verts=copy.verts)
        bmesh.ops.reverse_faces(copy, faces=copy.faces)
        me = bpy.data.meshes.new("_tmp")
        copy.to_mesh(me)
        copy.free()
        self.bm.from_mesh(me)
        bpy.data.meshes.remove(me)
        return self


# ------------------------------------------------------------------ model
@dataclass
class Model:
    name: str
    category: str
    set: str
    objs: dict = field(default_factory=dict)
    anchors: dict = field(default_factory=dict)
    extra: dict = field(default_factory=dict)
    meta: dict = field(default_factory=dict)

    def obj(self, part, color, material="SmoothPlastic", seg=None, tint=None,
            collide=True, transparency=0.0, shade="auto") -> Obj:
        """Get or create an object (one MeshPart). Same name = same object."""
        if part in self.objs:
            return self.objs[part]
        if "__" in part or not part.replace("_", "").isalnum():
            raise ValueError(f"bad part name {part!r}")
        o = Obj(self, part, color, material, seg, tint, collide, transparency, shade)
        self.objs[part] = o
        return o

    def anchor(self, name, pos):
        """A named point (Blender coords) that becomes an Attachment in Roblox."""
        self.anchors[name] = tuple(float(c) for c in pos)


def _build_blender_objects(m: Model, coll):
    made = []
    for part, o in m.objs.items():
        if not o.bm.verts:
            continue
        bmesh.ops.remove_doubles(o.bm, verts=o.bm.verts, dist=1e-4)
        bmesh.ops.recalc_face_normals(o.bm, faces=o.bm.faces)
        bmesh.ops.triangulate(o.bm, faces=o.bm.faces)
        me = bpy.data.meshes.new(o.name)
        o.bm.to_mesh(me)
        if o.shade == "flat":
            for p in me.polygons:
                p.use_smooth = False
        else:
            for p in me.polygons:
                p.use_smooth = True
            angle = math.radians(35 if o.shade == "auto" else 80)
            me.set_sharp_from_angle(angle=angle)
        mat = bpy.data.materials.get(o.name) or bpy.data.materials.new(o.name)
        mat.use_nodes = True
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        lin = [_srgb_to_lin(c / 255.0) for c in o.color]
        bsdf.inputs["Base Color"].default_value = (*lin, 1.0)
        rough = {"Neon": 0.5, "Glass": 0.05, "Metal": 0.35, "Foil": 0.2, "Ice": 0.15,
                 "SmoothPlastic": 0.55}.get(o.material, 0.8)
        bsdf.inputs["Roughness"].default_value = rough
        if o.material in ("Metal", "Foil", "DiamondPlate"):
            bsdf.inputs["Metallic"].default_value = 0.7
        if o.material == "Neon":
            bsdf.inputs["Emission Color"].default_value = (*lin, 1.0)
            bsdf.inputs["Emission Strength"].default_value = 3.0
        if o.material == "Glass" or o.transparency > 0:
            a = 1.0 - (o.transparency or 0.6)
            bsdf.inputs["Alpha"].default_value = a
        me.materials.append(mat)
        ob = bpy.data.objects.new(o.name, me)
        ob["roblox_material"] = o.material
        coll.objects.link(ob)
        made.append((o, ob))
    return made


def _srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _bbox(ob):
    vs = [ob.matrix_world @ v.co for v in ob.data.vertices]
    mn = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    mx = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    return mn, mx


def _manifest_entry(m: Model, made):
    objs = []
    gmn = Vector((1e9, 1e9, 1e9))
    gmx = Vector((-1e9, -1e9, -1e9))
    total = 0
    for o, ob in made:
        mn, mx = _bbox(ob)
        gmn = Vector(map(min, gmn, mn))
        gmx = Vector(map(max, gmx, mx))
        tris = len(ob.data.polygons)
        total += tris
        c = (mn + mx) / 2
        s = mx - mn
        hint = o.hint or "box"
        if hint.startswith("cyl:"):  # axis to Roblox axes
            hint = {"cyl:X": "cyl:X", "cyl:Y": "cyl:Z", "cyl:Z": "cyl:Y"}.get(hint, "box")
        objs.append({
            "name": o.name, "part": o.part, "seg": o.seg, "tint": o.tint,
            "color": list(o.color), "material": o.material,
            "transparency": o.transparency or (0.55 if o.material == "Glass" else 0),
            "collide": o.collide, "center": to_roblox(c), "size": size_to_roblox(s),
            "tris": tris, "hint": hint,
        })
    gc = (gmn + gmx) / 2
    gs = gmx - gmn
    return {
        "category": m.category,
        "size": size_to_roblox(gs),
        "center": to_roblox(gc),
        "tris": total,
        "objects": objs,
        "anchors": {k: to_roblox(v) for k, v in m.anchors.items()},
        "extra": m.extra,
        "meta": m.meta,
    }


def check(m: Model, entry) -> list[str]:
    problems = []
    budget = BUDGET.get(m.category)
    if budget and entry["tris"] > budget:
        problems.append(f"{m.name}: {entry['tris']} tris > budget {budget} ({m.category})")
    for o in entry["objects"]:
        if o["tris"] > MAX_TRIS_PER_OBJECT:
            problems.append(f"{o['name']}: {o['tris']} tris > {MAX_TRIS_PER_OBJECT}")
        if min(o["size"]) < 0.05 and o["material"] != "Neon":
            problems.append(f"{o['name']}: very thin ({o['size']}), Roblox min part size 0.05")
    if not entry["objects"]:
        problems.append(f"{m.name}: no geometry")
    return problems


# ---------------------------------------------------------------- render
def _setup_render_scene(res=640):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 20
    try:
        sc.cycles.use_denoising = True
    except Exception:
        pass
    sc.render.resolution_x = res
    sc.render.resolution_y = res
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.view_settings.exposure = 0.0
    world = bpy.data.worlds.get("SWTWorld") or bpy.data.worlds.new("SWTWorld")
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.62, 0.72, 0.86, 1)
    bg.inputs["Strength"].default_value = 0.9
    sc.world = world
    return sc


def render_models(set_name, made_by_model, views=False):
    outdir = os.path.join(EXPORT, "renders", set_name)
    os.makedirs(outdir, exist_ok=True)
    sc = _setup_render_scene()
    # light + ground live in their own collection
    rcoll = bpy.data.collections.get("_render") or bpy.data.collections.new("_render")
    if rcoll.name not in sc.collection.children:
        sc.collection.children.link(rcoll)
    sun_data = bpy.data.lights.new("_sun", "SUN")
    sun_data.energy = 3.2
    sun_data.angle = math.radians(8)
    sun = bpy.data.objects.new("_sun", sun_data)
    sun.rotation_euler = Euler((math.radians(50), math.radians(10), math.radians(150)))
    rcoll.objects.link(sun)
    gme = bpy.data.meshes.new("_ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=5000)
    bm.to_mesh(gme)
    bm.free()
    gmat = bpy.data.materials.new("_ground")
    gmat.use_nodes = True
    gmat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.86, 0.9, 0.96, 1)
    gmat.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.95
    gme.materials.append(gmat)
    ground = bpy.data.objects.new("_ground", gme)
    rcoll.objects.link(ground)
    cam_data = bpy.data.cameras.new("_cam")
    cam_data.lens = 50
    cam = bpy.data.objects.new("_cam", cam_data)
    rcoll.objects.link(cam)
    sc.camera = cam

    paths = []
    names = list(made_by_model.keys())
    for name in names:
        # hide everything but this model
        for n2, made in made_by_model.items():
            for _, ob in made:
                ob.hide_render = n2 != name
        made = made_by_model[name]
        if not made:
            continue
        mn = Vector((1e9,) * 3)
        mx = Vector((-1e9,) * 3)
        for _, ob in made:
            a, b = _bbox(ob)
            mn = Vector(map(min, mn, a))
            mx = Vector(map(max, mx, b))
        ground.location = (0, 0, min(0.0, mn.z) - 0.01)
        center = (mn + mx) / 2
        radius = max((mx - mn).length / 2, 0.5)
        shots = [("", Vector((0.85, 1.0, 0.62)))]
        if views:
            shots += [("_front", Vector((0, 1, 0.08))), ("_side", Vector((1, 0, 0.08))),
                      ("_top", Vector((0.001, 0.02, 1))), ("_back", Vector((-0.7, -1, 0.5)))]
        for suffix, d in shots:
            d = d.normalized()
            dist = radius / math.tan(math.radians(18)) * 1.08
            cam.location = center + d * dist
            look = (center - cam.location).normalized()
            cam.rotation_euler = look.to_track_quat("-Z", "Y").to_euler()
            cam_data.clip_end = dist * 4 + 100
            p = os.path.join(outdir, f"{name}{suffix}.png")
            sc.render.filepath = p
            bpy.ops.render.render(write_still=True)
            if suffix == "":
                paths.append((name, p))
            elif views:
                pass
        if views:
            _compose([os.path.join(outdir, f"{name}{s}.png") for s in ("", "_front", "_side", "_top", "_back")],
                     os.path.join(outdir, f"{name}_views.png"), cols=5, labels=["3/4", "front", "side", "top", "back"])
            for s in ("_front", "_side", "_top", "_back"):
                try:
                    os.remove(os.path.join(outdir, f"{name}{s}.png"))
                except OSError:
                    pass
    for _, made in made_by_model.items():
        for _, ob in made:
            ob.hide_render = False
    if paths:
        _compose([p for _, p in paths], os.path.join(outdir, "_sheet.png"),
                 cols=min(4, len(paths)), labels=[n for n, _ in paths])
    return paths


def _compose(files, out, cols=4, labels=None, cell=384):
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        print("(Pillow missing: no sheet)")
        return
    imgs = [Image.open(f).convert("RGB").resize((cell, cell)) for f in files if os.path.exists(f)]
    if not imgs:
        return
    rows = (len(imgs) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell, rows * (cell + 24)), (30, 34, 44))
    d = ImageDraw.Draw(sheet)
    for i, im in enumerate(imgs):
        x, y = (i % cols) * cell, (i // cols) * (cell + 24)
        sheet.paste(im, (x, y + 24))
        if labels and i < len(labels):
            d.text((x + 6, y + 6), labels[i], fill=(240, 240, 240))
    sheet.save(out)


# ---------------------------------------------------------------- export
def _argv():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]


def run_set(set_name: str):
    """Build every @model in this script, check, export FBX+JSON, render."""
    args = _argv()
    only = None
    if "--only" in args:
        only = set(args[args.index("--only") + 1].split(","))
    views = "--views" in args
    do_render = "--no-render" not in args

    bpy.ops.wm.read_factory_settings(use_empty=True)
    coll = bpy.data.collections.new(set_name)
    bpy.context.scene.collection.children.link(coll)

    manifest_path = os.path.join(EXPORT, f"{set_name}.json")
    manifest = {"set": set_name, "version": 1, "units": "studs",
                "axes": "roblox=(bx,bz,-by); model front faces -Z (Blender +Y); origin = model pivot",
                "fbx": f"{set_name}.fbx", "models": {}}
    if only and os.path.exists(manifest_path):  # partial run keeps other models
        with open(manifest_path) as f:
            manifest["models"] = json.load(f).get("models", {})

    made_by_model = {}
    problems = []
    for name, (fn, cat) in _FUNCS.items():
        if only and name not in only:
            continue
        m = Model(name, cat, set_name)
        fn(m)
        REG[name] = m
        made = _build_blender_objects(m, coll)
        entry = _manifest_entry(m, made)
        problems += check(m, entry)
        manifest["models"][name] = entry
        made_by_model[name] = made
        s = entry["size"]
        print(f"{name:22s} {entry['tris']:6d} tris  {len(made):2d} parts  "
              f"{s[0]:.1f} x {s[1]:.1f} x {s[2]:.1f} studs (X,Y,Z roblox)")

    os.makedirs(EXPORT, exist_ok=True)
    if only:
        print("(--only: FBX not written; run the full set before import)")
    else:
        fbx = os.path.join(EXPORT, f"{set_name}.fbx")
        bpy.ops.object.select_all(action="DESELECT")
        for made in made_by_model.values():
            for _, ob in made:
                ob.select_set(True)
        bpy.ops.export_scene.fbx(
            filepath=fbx, use_selection=True, object_types={"MESH"},
            apply_unit_scale=True, apply_scale_options="FBX_SCALE_NONE", global_scale=1.0,
            axis_forward="-Z", axis_up="Y", use_mesh_modifiers=True,
            mesh_smooth_type="FACE", use_tspace=False, add_leaf_bones=False,
            bake_anim=False, path_mode="AUTO")
        print(f"wrote {fbx}")
    with open(manifest_path, "w", newline="\n") as f:
        json.dump(manifest, f, indent=1, sort_keys=True)
    print(f"wrote {manifest_path}")
    if do_render and made_by_model:
        render_models(set_name, made_by_model, views=views)
        print(f"renders in {os.path.join(EXPORT, 'renders', set_name)}")
    if problems:
        print("PROBLEMS:")
        for p in problems:
            print("  -", p)
    else:
        print("checks ok")
    return manifest
