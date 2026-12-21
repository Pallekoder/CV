"""Set Decor (artist-props): cosmetic interior props bought from decor pads.

Front = Blender +Y (the side that faces into the room), right = +X, up = +Z.
Origin = floor centre. Units = studs. See CONTRACT.md, "Set Decor".
"""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
from swt3d import model, run_set, PAL, rx, ry, rz  # noqa: E402,F401

import math  # noqa: E402
from mathutils import Euler, Vector  # noqa: E402


# ------------------------------------------------------------------ helpers
# (toys.py runs its set on import, so the few helpers we share are repeated here)
def prism_xz(o, center, poly, depth, bevel=0.0):
    """Extrude a polygon drawn in the X/Z plane (x right, z up) along Y."""
    return o.prism(center, poly, depth, axis=(0, -1, 0), bevel=bevel)


def prism_yz(o, center, poly, width, bevel=0.0):
    """Extrude a polygon drawn in the Y/Z plane (y front, z up) along X."""
    return o.prism(center, poly, width, axis="X", rot=rx(90), bevel=bevel)


def rrect2d(w, h, c):
    x, y = w / 2, h / 2
    return [(-x + c, -y), (x - c, -y), (x, -y + c), (x, y - c),
            (x - c, y), (-x + c, y), (-x, y - c), (-x, -y + c)]


def cbox(o, center, size, c=0.05, axis="X", rot=None):
    """Chamfered 8-sided prism along `axis` (28 tris; long edges chamfered)."""
    sx, sy, sz = size
    if rot is not None:
        if axis == "X":
            return o.prism(center, rrect2d(sy, sz, c), sx, axis="X", rot=_m(rot) @ rx(90))
        if axis == "Y":
            return o.prism(center, rrect2d(sx, sz, c), sy, axis=(0, -1, 0), rot=rot)
        return o.prism(center, rrect2d(sx, sy, c), sz, rot=rot)
    if axis == "X":
        return prism_yz(o, center, rrect2d(sy, sz, c), sx)
    if axis == "Y":
        return prism_xz(o, center, rrect2d(sx, sz, c), sy)
    return o.prism(center, rrect2d(sx, sy, c), sz)


def _m(rot):
    return Euler(tuple(math.radians(a) for a in rot)).to_matrix().to_4x4()


def star2d(R, r, n=5, phase=90.0):
    pts = []
    for i in range(n * 2):
        a = math.radians(phase + i * 180.0 / n)
        rad = R if i % 2 == 0 else r
        pts.append((rad * math.cos(a), rad * math.sin(a)))
    return pts


def rect_prof(w, h):
    return [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]


def sweep_profile(o, pts, profile, side=(1, 0, 0), sides=None, closed=False, cap=True,
                  scale_fn=None, notch=0.0):
    """Sweep a 2D cross-section (u along `side`, v along tangent x side) along a polyline,
    with mitred corners. notch > 0 cuts a V into the far end (ribbon tails)."""
    P = [Vector(p) for p in pts]
    n = len(P)
    verts, faces, rings = [], [], []
    for i, p in enumerate(P):
        if closed:
            t = P[(i + 1) % n] - P[i - 1]
        elif i == 0:
            t = P[1] - P[0]
        elif i == n - 1:
            t = P[-1] - P[-2]
        else:
            t = P[i + 1] - P[i - 1]
        t.normalize()
        s = Vector(sides[i]) if sides else Vector(side)
        s = (s - t * s.dot(t)).normalized()
        nn = t.cross(s).normalized()
        bend, k = None, 1.0
        if closed or 0 < i < n - 1:
            a = (P[i] - P[i - 1]).normalized()
            b = (P[(i + 1) % n] - P[i]).normalized()
            d = b - a
            d = d - t * d.dot(t)
            if d.length > 1e-5:
                bend = d.normalized()
                k = 1.0 / max(0.45, a.dot(t))
        tt = i / (n if closed else max(1, n - 1))
        su, sv = scale_fn(tt) if scale_fn else (1.0, 1.0)
        ring = []
        for (u, v) in profile:
            off = s * (u * su) + nn * (v * sv)
            if bend is not None:
                c = off.dot(bend)
                off = off + bend * (c * (k - 1.0))
            if notch and i == n - 1 and abs(u) < 1e-6:
                off = off - t * notch
            ring.append(len(verts))
            verts.append(p + off)
        rings.append(ring)
    m = len(profile)
    for i in range(n if closed else n - 1):
        a, b = rings[i], rings[(i + 1) % n]
        for j in range(m):
            faces.append((a[j], a[(j + 1) % m], b[(j + 1) % m], b[j]))
    if cap and not closed:
        faces.append(tuple(reversed(rings[0])))
        faces.append(tuple(rings[-1]))
    o.mesh([tuple(v) for v in verts], faces)
    return o


def wrap_patch(o, surf, u0, u1, v0, v1, nu, nv, thick, lift=0.0):
    """A curved slab that hugs a surface; surf(u, v) -> (point, unit normal)."""
    verts, faces, grid = [], [], []
    for i in range(nu + 1):
        row = []
        for j in range(nv + 1):
            p, nrm = surf(u0 + (u1 - u0) * i / nu, v0 + (v1 - v0) * j / nv)
            p, nrm = Vector(p), Vector(nrm)
            row.append((len(verts), len(verts) + 1))
            verts.append(p + nrm * lift)
            verts.append(p + nrm * (lift + thick))
        grid.append(row)
    for i in range(nu):
        for j in range(nv):
            a, b, c, d = grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]
            faces.append((a[1], b[1], c[1], d[1]))
            faces.append((d[0], c[0], b[0], a[0]))
    ring = ([grid[i][0] for i in range(nu + 1)] + [grid[nu][j] for j in range(1, nv + 1)] +
            [grid[i][nv] for i in range(nu - 1, -1, -1)] + [grid[0][j] for j in range(nv - 1, 0, -1)])
    for k in range(len(ring)):
        a, b = ring[k], ring[(k + 1) % len(ring)]
        faces.append((a[0], b[0], b[1], a[1]))
    o.mesh([tuple(v) for v in verts], faces)
    return o


def scallops(x0, x1, z_top, depth, n, pts_per=3):  # noqa: D103
    """Polygon (x, z) of a board whose bottom edge is a row of n round scallops."""
    poly = [(x0, z_top), (x1, z_top)]
    w = (x1 - x0) / n
    bottom = []
    for i in range(n):
        for j in range(pts_per + 1):
            if i > 0 and j == 0:
                continue
            a = math.pi * j / pts_per
            x = x0 + w * i + w * j / pts_per
            bottom.append((x, z_top - depth * 0.55 - depth * 0.45 * math.sin(a)))
    poly += list(reversed(bottom))
    return poly


def spool(o_ribbon, o_wood, c, r, length, axis="Y", flange=0.08, seg=12, lip=0.1):
    """A ribbon spool: wound ribbon between two wooden flanges."""
    ax = {"X": Vector((1, 0, 0)), "Y": Vector((0, 1, 0)), "Z": Vector((0, 0, 1))}[axis]
    c = Vector(c)
    o_ribbon.cyl(tuple(c), r, length, seg=seg, axis=axis)
    for s in (-1, 1):
        o_wood.cyl(tuple(c + ax * s * (length / 2 + flange / 2)), r + lip, flange, seg=seg, axis=axis)


def gingerbread2d(h):
    """Outline (x, z) of a gingerbread man, height h, centred."""
    k = h / 1.0
    pts = [(0.0, 0.5), (0.1, 0.48), (0.14, 0.4), (0.1, 0.32), (0.3, 0.26), (0.32, 0.18), (0.12, 0.16),
           (0.16, -0.12), (0.24, -0.46), (0.14, -0.5), (0.0, -0.22)]
    full = pts + [(-x, z) for (x, z) in reversed(pts[1:-1])]
    return [(x * k, z * k) for (x, z) in full]


# ================================================================ WORKBENCH
@model("Workbench", "prop")
def Workbench(m):
    top = m.obj("Top", "WOODL", "Wood")
    dark = m.obj("Frame", "WOODD", "Wood")
    plank = m.obj("Shelf", "WOOD", "Wood")
    iron = m.obj("Iron", "IRON", "Metal")
    steel = m.obj("Steel", "STEEL", "Metal")
    red = m.obj("Red", "TRED")
    blue = m.obj("Blue", "TBLUE")
    green = m.obj("Green", "TGREEN")
    fur = m.obj("Teddy", "BROWNL", shade="smooth")
    black = m.obj("Black", "BLACK")
    lamp = m.obj("Bulb", "WARM", "Neon")
    ZT = 2.6                                     # bench top height

    # --- frame: chunky legs, aprons, low stretchers, a plank shelf
    for sx in (-1, 1):
        for sy in (-1, 1):
            cbox(dark, (3.42 * sx, 1.42 * sy, (ZT - 0.26) / 2), (0.44, 0.44, ZT - 0.26), 0.07, axis="Z")
    for sy in (-1, 1):
        cbox(dark, (0, 1.42 * sy, ZT - 0.45), (6.5, 0.18, 0.36), 0.04, axis="X")
        cbox(dark, (0, 1.42 * sy, 0.42), (6.5, 0.2, 0.22), 0.04, axis="X")
    for sx in (-1, 1):
        cbox(dark, (3.42 * sx, 0, ZT - 0.45), (0.18, 2.5, 0.36), 0.04, axis="Y")
        cbox(dark, (3.42 * sx, 0, 0.5), (0.24, 2.5, 0.24), 0.04, axis="Y")
    for y in (-0.88, 0.0, 0.88):
        cbox(plank, (0, y, 0.68), (6.6, 0.82, 0.12), 0.03, axis="X")

    # --- top: four planks with dark breadboard ends and a back tool rail
    for y in (-1.38, -0.46, 0.46, 1.38):
        cbox(top, (0, y, ZT - 0.13), (7.36, 0.88, 0.26), 0.05, axis="X")
    for sx in (-1, 1):
        cbox(dark, (3.84 * sx, 0, ZT - 0.13), (0.32, 3.84, 0.3), 0.06, axis="Y")
    cbox(dark, (0, -1.86, ZT + 0.2), (7.2, 0.14, 0.42), 0.04, axis="X")
    for i, x in enumerate((-2.2, -1.9, -1.6, -1.3)):                     # screwdrivers in the rail
        (red if i % 2 == 0 else blue).cyl((x, -1.76, ZT + 0.58), 0.07, 0.3, seg=8, r2=0.05)
        steel.cyl((x, -1.76, ZT + 0.3), 0.025, 0.36, seg=6)
    for x in (-0.6, -0.2):                                                 # chisels
        dark.cyl((x, -1.76, ZT + 0.56), 0.06, 0.26, seg=8)
        steel.box((x, -1.76, ZT + 0.32), (0.1, 0.03, 0.3), bevel=0.0)

    # --- vise on the front-left corner
    vx, vy = -2.7, 1.98
    cbox(iron, (vx, vy - 0.2, ZT - 0.12), (0.7, 0.5, 0.44), 0.06, axis="X")
    cbox(iron, (vx, vy + 0.18, ZT - 0.08), (0.7, 0.2, 0.5), 0.05, axis="X")
    steel.cyl((vx, vy + 0.1, ZT - 0.2), 0.05, 0.6, seg=8, axis="Y")
    steel.cyl((vx, vy + 0.36, ZT - 0.2), 0.035, 0.8, seg=6, axis="X")
    for sx in (-1, 1):
        steel.sphere((vx + 0.42 * sx, vy + 0.36, ZT - 0.2), 0.07, seg=6, rings=4)

    # --- desk lamp clamped at the back right, glowing
    lx, ly = 2.9, -1.45
    iron.cyl((lx, ly, ZT + 0.05), 0.28, 0.1, seg=12)
    iron.beam((lx, ly, ZT + 0.08), (lx - 0.2, ly + 0.3, ZT + 0.85), 0.07, 0.07, bevel=0.0)
    iron.beam((lx - 0.2, ly + 0.3, ZT + 0.85), (lx - 0.55, ly + 0.75, ZT + 0.95), 0.07, 0.07, bevel=0.0)
    green.lathe([(0.1, 0.1), (0.18, 0.0), (0.36, -0.28), (0.37, -0.32)],
                center=(lx - 0.62, ly + 0.85, ZT + 0.98), seg=12, rot=(30, 0, 25), cap_bottom=False)
    lamp.sphere((lx - 0.66, ly + 0.94, ZT + 0.78), 0.14, seg=8, rings=6)

    # --- half-made toy train: body and boiler, wheels not on yet
    tx, ty = -1.3, -0.1
    red.box((tx, ty - 0.5, ZT + 0.45), (0.95, 0.75, 0.9), bevel=0.07)
    red.cyl((tx, ty + 0.35, ZT + 0.34), 0.33, 1.05, seg=12, axis="Y")
    black.cyl((tx, ty + 0.62, ZT + 0.8), 0.12, 0.36, seg=8, r2=0.17)
    blue.box((tx, ty - 0.5, ZT + 0.97), (1.1, 0.9, 0.12), bevel=0.04)
    for (wx, wy) in ((-0.35, 1.05), (0.2, 1.2), (-0.1, 1.5)):
        red.cyl((tx + wx, ty + wy, ZT + 0.06), 0.26, 0.12, seg=12, bevel=0.03)
        black.cyl((tx + wx, ty + wy, ZT + 0.13), 0.07, 0.04, seg=6)
    # paint pot and brush
    blue.cyl((tx + 1.1, ty + 0.75, ZT + 0.22), 0.25, 0.44, seg=12)
    steel.cyl((tx + 1.1, ty + 0.75, ZT + 0.45), 0.26, 0.05, seg=12, cap=False)
    dark.beam((tx + 1.1, ty + 0.75, ZT + 0.15), (tx + 1.35, ty + 0.9, ZT + 0.85), 0.07, 0.07, bevel=0.0)
    black.box((tx + 1.38, ty + 0.92, ZT + 0.92), (0.1, 0.1, 0.16), bevel=0.0)

    # --- teddy in progress: head and a loose arm, a spool of thread
    bx, by = 1.3, 0.2
    fur.sphere((bx, by, ZT + 0.46), 1.0, seg=12, rings=8, scale=(0.52, 0.48, 0.46))
    for sx in (-1, 1):
        fur.sphere((bx + 0.38 * sx, by - 0.04, ZT + 0.84), 1.0, seg=8, rings=5, scale=(0.16, 0.09, 0.15))
        black.sphere((bx + 0.17 * sx, by + 0.42, ZT + 0.58), 0.065, seg=6, rings=4)
    black.sphere((bx, by + 0.54, ZT + 0.42), 0.08, seg=6, rings=4)
    fur.sphere((bx + 0.85, by + 0.75, ZT + 0.16), 1.0, seg=8, rings=5, scale=(0.17, 0.4, 0.16), rot=(0, 0, 40))
    red.cyl((bx - 0.75, by + 0.95, ZT + 0.16), 0.14, 0.3, seg=10)
    plank.cyl((bx - 0.75, by + 0.95, ZT + 0.03), 0.2, 0.06, seg=10)
    plank.cyl((bx - 0.75, by + 0.95, ZT + 0.3), 0.2, 0.06, seg=10)

    # --- wooden horse-head blank and a coping saw
    head = [(0.0, 0.0), (0.55, 0.0), (0.62, 0.35), (0.95, 0.62), (0.98, 0.82), (0.7, 0.98), (0.6, 1.12),
            (0.5, 0.98), (0.3, 0.92), (0.12, 0.6)]
    prism_xz(top, (0.0, -1.2, ZT), [(x - 0.5, z) for (x, z) in head], 0.1)
    steel.sweep([(2.0, 0.95, ZT + 0.03), (2.0, 1.25, ZT + 0.03), (2.6, 1.25, ZT + 0.03),
                 (2.6, 0.95, ZT + 0.03)], 0.03, seg=4)
    red.cyl((2.3, 0.95, ZT + 0.05), 0.07, 0.4, seg=8, axis="X")

    # --- hammer lying at the front
    dark.cyl((0.3, 1.45, ZT + 0.07), 0.06, 1.0, seg=8, axis="X")
    cbox(iron, (-0.22, 1.45, ZT + 0.09), (0.18, 0.42, 0.18), 0.04, axis="X")

    # --- under the bench: a toolbox and paint tins
    red.box((-1.6, 0.0, 1.02), (1.3, 0.7, 0.56), bevel=0.06)
    steel.sweep([(-2.0, 0.0, 1.3), (-2.0, 0.0, 1.48), (-1.2, 0.0, 1.48), (-1.2, 0.0, 1.3)], 0.04, seg=4)
    for (x, col) in ((0.6, green), (1.2, blue)):
        col.cyl((x, 0.3, 1.0), 0.26, 0.5, seg=12)
        steel.cyl((x, 0.3, 1.26), 0.27, 0.04, seg=12)
    # a crate of spare wheels
    for sx in (-1, 1):
        cbox(plank, (2.4 + 0.55 * sx, 0.2, 1.08), (0.1, 1.0, 0.68), 0.02, axis="Y")
    for z in (0.86, 1.3):
        for sy in (-1, 1):
            cbox(plank, (2.4, 0.2 + 0.47 * sy, z), (1.2, 0.08, 0.2), 0.02, axis="X")
    for (wx, wy, col) in ((-0.2, 0.0, red), (0.2, 0.25, black), (0.05, 0.35, red)):
        col.cyl((2.4 + wx, 0.2 + wy - 0.1, 1.36), 0.24, 0.12, seg=10, rot=(70, 0, 0))

    m.anchor("Stand", (0, 2.9, 0))


# ================================================================ TOYSHELVES
@model("ToyShelves", "prop")
def ToyShelves(m):
    wood = m.obj("Wood", "WOOD", "Wood")
    trim = m.obj("Trim", "WOODD", "Wood")
    back = m.obj("Back", "TGREEN")
    red = m.obj("Red", "TRED")
    blue = m.obj("Blue", "TBLUE")
    yellow = m.obj("Yellow", "YELLOW")
    white = m.obj("White", "WHITE")
    black = m.obj("Black", "BLACK")
    gold = m.obj("Gold", "GOLD")
    fur = m.obj("Fur", "BROWNL", shade="smooth")
    skin = m.obj("Skin", "SKIN", shade="smooth")
    W, H, D = 8.0, 9.0, 2.5
    shelves = (0.55, 2.55, 4.55, 6.55)

    # --- carcass
    for sx in (-1, 1):
        cbox(wood, (sx * (W / 2 - 0.18), 0, H / 2 - 0.2), (0.36, D - 0.1, H - 0.4), 0.06, axis="Z")
    cbox(trim, (0, 0.05, 0.22), (W - 0.1, D, 0.44), 0.06, axis="X")                 # plinth
    cbox(trim, (0, 0.1, H - 0.25), (W + 0.3, D + 0.25, 0.3), 0.08, axis="X")        # cornice
    cbox(trim, (0, 0.05, H - 0.48), (W, D + 0.05, 0.2), 0.05, axis="X")
    back.box((0, -D / 2 + 0.1, H / 2), (W - 0.5, 0.12, H - 0.6), bevel=0.0)
    for z in shelves[1:]:
        cbox(wood, (0, 0.05, z - 0.08), (W - 0.6, D - 0.2, 0.16), 0.04, axis="X")
        cbox(trim, (0, D / 2 - 0.04, z - 0.1), (W - 0.62, 0.12, 0.26), 0.04, axis="X")  # shelf lip
    # scalloped red valance under the cornice, with gold studs
    prism_xz(red, (0, D / 2 + 0.06, 0), scallops(-W / 2 + 0.36, W / 2 - 0.36, H - 0.58, 0.5, 8, 2), 0.08)
    for i in range(0, 8, 2):
        x = -W / 2 + 0.36 + (W - 0.72) * (i + 1.0) / 8
        gold.cyl((x, D / 2 + 0.11, H - 0.6), 0.08, 0.04, seg=6, axis="Y")
    # a gold star on top
    prism_xz(gold, (0, 0.2, H + 0.3), star2d(0.42, 0.19), 0.14)
    gold.box((0, 0.2, H - 0.06), (0.14, 0.1, 0.2), bevel=0.0)

    # --- shelf 1 (floor): a drum, stacked ABC blocks, a striped ball
    z1 = shelves[0]
    red.cyl((-2.6, 0.1, z1 + 0.5), 0.62, 0.9, seg=12)
    for zz in (z1 + 0.08, z1 + 0.92):
        gold.cyl((-2.6, 0.1, zz), 0.66, 0.12, seg=12, cap=False)
    white.cyl((-2.6, 0.1, z1 + 0.96), 0.6, 0.04, seg=12)
    for sx in (-1, 1):
        trim.cyl((-2.6 + 0.2 * sx, 0.4, z1 + 1.2), 0.04, 0.6, seg=6, rot=(0, 35 * sx, 0))
    for (x, y, z, col, rot) in ((-0.9, 0.2, 0, blue, 8), (-0.25, 0.15, 0, yellow, -6), (-0.6, 0.2, 0.6, red, 20)):
        col.box((x, y, z1 + z + 0.3), (0.6, 0.6, 0.6), bevel=0.06, rot=(0, 0, rot))
        white.prism((x, y + 0.31, z1 + z + 0.3), star2d(0.2, 0.09), 0.04, axis=(0, -1, 0))
    blue.sphere((1.0, 0.2, z1 + 0.5), 0.5, seg=10, rings=7)
    white.cyl((1.0, 0.2, z1 + 0.5), 0.505, 0.2, seg=10, cap=False, rot=(70, 0, 0))
    # stacking rings toy
    trim.cyl((2.6, 0.2, z1 + 0.12), 0.45, 0.24, seg=12)
    trim.cyl((2.6, 0.2, z1 + 0.7), 0.05, 1.0, seg=6)
    for i, (col, r) in enumerate(((red, 0.4), (yellow, 0.33), (blue, 0.26))):
        col.torus((2.6, 0.2, z1 + 0.33 + 0.18 * i), r, 0.09, seg=10, seg_minor=4)
    red.ico((2.6, 0.2, z1 + 0.95), 0.14, subdiv=0)

    # --- shelf 2: three nutcracker soldiers and a teddy
    z2 = shelves[1]
    for x in (-2.8, -2.0, -1.2):
        cbox(black, (x, 0.2, z2 + 0.25), (0.42, 0.3, 0.5), 0.05, axis="Z")    # legs/boots
        cbox(red, (x, 0.2, z2 + 0.78), (0.5, 0.36, 0.56), 0.07, axis="Z")     # coat
        gold.box((x, 0.39, z2 + 0.78), (0.08, 0.04, 0.4), bevel=0.0)          # buttons strip
        white.box((x, 0.2, z2 + 1.09), (0.52, 0.38, 0.06), bevel=0.0)         # belt
        skin.cyl((x, 0.2, z2 + 1.3), 0.2, 0.34, seg=10)
        black.cyl((x, 0.2, z2 + 1.72), 0.22, 0.5, seg=8)                      # tall hat
        gold.cyl((x, 0.2, z2 + 1.5), 0.23, 0.06, seg=8, cap=False)
    fur.sphere((1.4, 0.2, z2 + 0.45), 1.0, seg=8, rings=6, scale=(0.48, 0.42, 0.5))
    fur.sphere((1.4, 0.25, z2 + 1.15), 0.38, seg=8, rings=6)
    for sx in (-1, 1):
        fur.sphere((1.4 + 0.3 * sx, 0.22, z2 + 1.45), 0.13, seg=6, rings=4)
        fur.sphere((1.4 + 0.3 * sx, 0.55, z2 + 0.15), 1.0, seg=6, rings=4, scale=(0.16, 0.3, 0.15))
        black.ico((1.4 + 0.13 * sx, 0.58, z2 + 1.22), 0.05, subdiv=0)
    cbox(red, (1.4, 0.5, z2 + 0.85), (0.4, 0.1, 0.14), 0.03, axis="X")
    # a pile of books
    for i, col in enumerate((blue, red, yellow)):
        cbox(col, (2.8, 0.1, z2 + 0.12 + 0.24 * i), (1.0 - 0.08 * i, 0.8, 0.22), 0.03, axis="X",
             rot=(0, 0, 6 * i - 6))
        if i == 1:
            white.box((2.8 + 0.02, 0.1 + 0.05, z2 + 0.12 + 0.24 * i), (0.9 - 0.08 * i, 0.8, 0.16), bevel=0.0,
                      rot=(0, 0, 6 * i - 6))

    # --- shelf 3: two little trains and spinning tops
    z3 = shelves[2]
    for (x, col) in ((-2.2, blue), (0.2, red)):
        cbox(col, (x - 0.35, 0.1, z3 + 0.55), (0.6, 0.9, 0.7), 0.07, axis="Y")
        col.cyl((x + 0.35, 0.1, z3 + 0.45), 0.32, 0.9, seg=10, axis="X")
        black.cyl((x + 0.62, 0.1, z3 + 0.9), 0.1, 0.3, seg=6, r2=0.15)
        gold.cyl((x + 0.35, 0.1, z3 + 0.45), 0.34, 0.08, seg=10, axis="X", cap=False)
        for wx in (-0.4, 0.45):
            for sy in (-1, 1):
                black.cyl((x + wx, 0.1 + 0.45 * sy, z3 + 0.2), 0.2, 0.08, seg=6, axis="Y")
    for (x, col, col2) in ((2.5, yellow, red),):
        col.lathe([(0.0, 0.0), (0.42, 0.45), (0.52, 0.62), (0.0, 0.8)], center=(x, 0.1, z3), seg=10)
        col2.cyl((x, 0.1, z3 + 0.6), 0.53, 0.1, seg=10, cap=False)
        trim.cyl((x, 0.1, z3 + 0.95), 0.05, 0.36, seg=6)

    # --- shelf 4: a little rocking horse, a robot and a gift
    z4 = shelves[3]
    for sx in (-1, 1):
        red.sweep([(-2.4 + 0.3 * sx, y, z4 + 0.12 + 0.18 * (y / 0.9) ** 2) for y in (-0.9, -0.45, 0, 0.45, 0.9)],
                  0.07, seg=4)
        white.beam((-2.4 + 0.15 * sx, 0.3, z4 + 0.2), (-2.4 + 0.12 * sx, 0.15, z4 + 0.8), 0.1, 0.1, bevel=0.0)
        white.beam((-2.4 + 0.15 * sx, -0.4, z4 + 0.2), (-2.4 + 0.12 * sx, -0.25, z4 + 0.8), 0.1, 0.1, bevel=0.0)
    white.sphere((-2.4, -0.05, z4 + 0.9), 1.0, seg=10, rings=6, scale=(0.24, 0.5, 0.24))
    white.sphere((-2.4, 0.45, z4 + 1.25), 1.0, seg=8, rings=5, scale=(0.16, 0.3, 0.18), rot=(-40, 0, 0))
    black.box((-2.4, 0.2, z4 + 1.25), (0.08, 0.3, 0.3), bevel=0.0, rot=(-40, 0, 0))
    red.box((-2.4, -0.1, z4 + 1.12), (0.34, 0.4, 0.06), bevel=0.0)
    # robot
    cbox(blue, (0.0, 0.1, z4 + 0.75), (0.7, 0.5, 0.7), 0.07, axis="X")
    cbox(white, (0.0, 0.1, z4 + 1.4), (0.5, 0.42, 0.44), 0.07, axis="X")
    cbox(black, (0.0, 0.1, z4 + 0.2), (0.6, 0.4, 0.4), 0.05, axis="X")
    for sx in (-1, 1):
        yellow.cyl((0.12 * sx, 0.33, z4 + 1.45), 0.07, 0.04, seg=8, axis="Y")
    red.sphere((0.0, 0.1, z4 + 1.8), 0.08, seg=6, rings=4)
    black.cyl((0.0, 0.1, z4 + 1.7), 0.02, 0.2, seg=4)
    gold.cyl((0.0, 0.36, z4 + 0.8), 0.14, 0.04, seg=10, axis="Y")
    # a small wrapped gift with a bow
    red.box((2.4, 0.1, z4 + 0.45), (1.0, 0.9, 0.9), bevel=0.04)
    gold.box((2.4, 0.1, z4 + 0.46), (1.02, 0.18, 0.92), bevel=0.0)
    gold.box((2.4, 0.1, z4 + 0.46), (0.18, 0.92, 0.92), bevel=0.0)
    for sx in (-1, 1):
        gold.torus((2.4 + 0.16 * sx, 0.1, z4 + 1.0), 0.14, 0.05, seg=6, seg_minor=3, axis="Y",
                   rot=(0, -25 * sx, 0))

    m.anchor("Front", (0, D / 2, H / 2))


# ================================================================ PAPERRACK
@model("PaperRack", "prop")
def PaperRack(m):
    frame = m.obj("Frame", "WOOD", "Wood")
    dark = m.obj("Trim", "WOODD", "Wood")
    core = m.obj("Cores", "TAN", "Cardboard")
    steel = m.obj("Cutter", "STEEL", "Metal")
    cols = {c: m.obj(c.capitalize(), c) for c in ("TRED", "TGREEN", "TBLUE", "GOLD", "PURPLE", "PINK", "WHITE")}
    W, H, D = 6.0, 7.0, 2.5

    # --- frame: side panels, centre divider, plinth, header with a painted bow
    for x in (-W / 2 + 0.17, W / 2 - 0.17):
        cbox(frame, (x, 0, H / 2 - 0.3), (0.34, D - 0.2, H - 0.6), 0.06, axis="Z")
    cbox(frame, (0, -0.2, 3.9), (0.24, 1.8, 3.8), 0.04, axis="Z")
    cbox(dark, (0, 0, 0.2), (W + 0.14, D + 0.06, 0.4), 0.07, axis="X")
    cbox(dark, (0, 0, H - 0.55), (W + 0.2, D + 0.1, 0.24), 0.06, axis="X")
    cbox(dark, (0, -0.2, H - 0.2), (W - 0.8, 0.2, 0.7), 0.06, axis="X")            # header board
    cbox(cols["TRED"], (0, -0.08, H - 0.2), (W - 1.2, 0.06, 0.48), 0.05, axis="X")
    g = cols["GOLD"]
    for sx in (-1, 1):                                                              # painted bow
        prism_xz(g, (0.0, -0.03, H - 0.2), [(0.0, 0.0), (0.42 * sx, 0.18), (0.5 * sx, 0.05),
                                            (0.44 * sx, -0.12), (0.0, 0.0)][:4], 0.04)
        prism_xz(g, (0.0, -0.03, H - 0.2), [(0.0, -0.02), (0.18 * sx, -0.22), (0.28 * sx, -0.18),
                                            (0.08 * sx, -0.02)], 0.04)
    g.cyl((0, -0.01, H - 0.2), 0.08, 0.05, seg=8, axis="Y")
    cbox(dark, (0, -D / 2 + 0.08, 3.9), (W - 0.5, 0.12, 0.3), 0.03, axis="X")       # back rail

    # --- three tiers of horizontal rolls on dowels, two bays per tier
    tiers = (5.8, 4.45, 3.1)
    rolls = (("TRED", "WHITE"), ("TGREEN", "GOLD"), ("TBLUE", "WHITE"), ("GOLD", "TRED"),
             ("PURPLE", "GOLD"), ("PINK", "WHITE"))
    k = 0
    for ti, z in enumerate(tiers):
        dark.cyl((0, 0.05, z), 0.06, W - 0.4, seg=6, axis="X")                       # dowel
        steel.cyl((0, 0.62, z - 0.42), 0.04, W - 0.5, seg=6, axis="X")               # cutting bar
        for bx in (-1.42, 1.42):
            main, stripe = rolls[k]
            k += 1
            L, r = 2.4, 0.36
            cols[main].cyl((bx, 0.05, z), r, L, seg=12, axis="X")
            core.cyl((bx, 0.05, z), 0.13, L + 0.06, seg=8, axis="X")
            for i in range(4):
                xx = bx - L / 2 + L * (i + 0.5) / 4
                cols[stripe].cyl((xx, 0.05, z), r + 0.012, 0.12, seg=12, axis="X", cap=False)
            if k % 2 == 1:                                     # a loose end of paper hanging down
                sweep_profile(cols[main], [(bx, 0.05 + r * 0.7, z - r * 0.7), (bx, 0.05 + r + 0.02, z - 0.45),
                                           (bx, 0.05 + r + 0.05, z - 0.8), (bx, 0.05 + r + 0.16, z - 0.98)],
                              rect_prof(L - 0.1, 0.035), side=(1, 0, 0))

    # --- bin at the bottom with rolls standing at angles
    for sx in (-1, 1):
        cbox(dark, (sx * (W / 2 - 0.45), 0.1, 1.0), (0.1, 1.9, 1.2), 0.03, axis="Y")
    for sy in (-1, 1):
        cbox(dark, (0, 0.1 + sy * 0.92, 1.0), (W - 0.9, 0.1, 1.2), 0.03, axis="X")
    for z in (0.75, 1.35):
        cbox(frame, (0, 1.06, z), (W - 0.8, 0.08, 0.24), 0.03, axis="X")
    stand = (("TGREEN", -2.0, 12, -8, 2.6), ("PINK", -1.3, -6, 10, 2.9), ("GOLD", -0.6, 8, 6, 2.5),
             ("TBLUE", 0.2, -10, -4, 2.8), ("TRED", 0.95, 6, 12, 2.7), ("PURPLE", 1.75, -8, -10, 2.5))
    for (c, x, ax_, ay_, h) in stand:
        rot = (ax_, ay_, 0)
        Rm = Euler(tuple(math.radians(a) for a in rot)).to_matrix()
        base = Vector((x, 0.1, 0.4))
        mid = base + Rm @ Vector((0, 0, h / 2))
        top = base + Rm @ Vector((0, 0, h))
        cols[c].cyl(tuple(mid), 0.28, h, seg=10, rot=rot)
        core.cyl(tuple(top), 0.11, 0.06, seg=8, rot=rot)

    m.anchor("Front", (0, D / 2, H / 2))


# =============================================================== RIBBONWALL
@model("RibbonWall", "prop")
def RibbonWall(m):
    board = m.obj("Board", "CREAM")
    frame = m.obj("Frame", "WOODD", "Wood")
    spoolw = m.obj("Spools", "WOODL", "Wood")
    steel = m.obj("Steel", "STEEL", "Metal")
    names = ("TRED", "TGREEN", "GOLD", "TBLUE", "PURPLE", "PINK")
    cols = {c: m.obj("R" + c.capitalize(), c, shade="smooth") for c in names}
    W, H = 8.0, 8.0

    # --- board with a timber frame and a scalloped header
    board.box((0, -0.36, H / 2), (W - 0.4, 0.2, H - 0.6), bevel=0.0)
    for sx in (-1, 1):
        cbox(frame, (sx * (W / 2 - 0.2), -0.3, H / 2 - 0.15), (0.4, 0.4, H - 0.3), 0.06, axis="Z")
    cbox(frame, (0, -0.3, 0.3), (W, 0.4, 0.4), 0.06, axis="X")
    cbox(frame, (0, -0.3, H - 0.25), (W + 0.2, 0.44, 0.5), 0.08, axis="X")
    prism_xz(cols["TRED"], (0, -0.06, 0), scallops(-W / 2 + 0.4, W / 2 - 0.4, H - 0.5, 0.45, 9, 2), 0.08)
    for i in range(9):
        x = -W / 2 + 0.4 + (W - 0.8) * (i + 0.5) / 9
        cols["GOLD"].cyl((x, -0.01, H - 0.78), 0.07, 0.04, seg=6, axis="Y")
    # --- three dowels across the board, each holding four wide spools that show
    #     their colour to the room, every spool with a notched tail hanging down
    rows = (6.0, 4.15, 2.3)
    xs = (-2.7, -0.9, 0.9, 2.7)
    k = 0
    for z in rows:
        frame.cyl((0, 0.14, z), 0.07, W - 0.7, seg=6, axis="X")
        for bx in (-3.55, 0.0, 3.55):
            cbox(frame, (bx, -0.08, z), (0.22, 0.46, 0.3), 0.04, axis="Y")
        for x in xs:
            c = cols[names[k % 6]]
            r = (0.36, 0.3, 0.33)[k % 3]
            L = (1.0, 1.15, 0.9)[k % 3]
            k += 1
            spool(c, spoolw, (x, 0.14, z), r, L, axis="X", flange=0.08, seg=12, lip=0.07)
            drop = 0.75 + 0.3 * (k % 3)
            curl = 0.05 * (1 if k % 2 else -1)
            wdt = L * 0.42
            sweep_profile(c, [(x, 0.14 + r * 0.5, z - r * 0.85), (x, 0.14 + r + 0.01, z - r - 0.15),
                              (x, 0.14 + r + 0.03, z - r - drop * 0.6),
                              (x, 0.14 + r + 0.06 + curl, z - r - drop)],
                          [(-wdt, -0.015), (0, -0.015), (wdt, -0.015), (wdt, 0.015), (0, 0.015),
                           (-wdt, 0.015)], side=(1, 0, 0), notch=0.16)
    # --- ledge at the bottom with scissors and ribbon bundles
    cbox(frame, (0, 0.05, 0.9), (W - 0.6, 0.8, 0.12), 0.03, axis="X")
    for sx in (-1, 1):
        frame.box((sx * 2.8, -0.1, 0.72), (0.1, 0.4, 0.3), bevel=0.0)
    for (rot, c) in ((25, "TRED"), (-25, "TRED")):
        R = Euler((0, 0, math.radians(rot))).to_matrix()
        tip = Vector((1.6, 0.05, 0.99)) + R @ Vector((0.0, -0.45, 0))
        steel.beam((1.6, 0.05, 0.99), tuple(tip), 0.1, 0.06, bevel=0.0)
        loopc = Vector((1.6, 0.05, 0.99)) + R @ Vector((0.0, 0.25, 0))
        cols[c].torus(tuple(loopc), 0.12, 0.04, seg=8, seg_minor=4)
    for (x, c) in ((-2.4, "TGREEN"), (-1.6, "GOLD"), (-0.8, "TBLUE"), (0.3, "PINK")):
        cols[c].cyl((x, 0.05, 1.1), 0.28, 0.2, seg=12)

    m.anchor("Front", (0, 0.5, H / 2))


# ================================================================= TAGBOARD
@model("TagBoard", "prop")
def TagBoard(m):
    cork = m.obj("Cork", "TAN", "Sand")
    frame = m.obj("Frame", "WOODD", "Wood")
    brass = m.obj("Hooks", "BRASS", "Metal")
    string = m.obj("String", "WHITE")
    plaque = m.obj("Plaque", "CREAM")
    tags = {c: m.obj("Tag" + n, c) for (c, n) in (("TRED", "Red"), ("TGREEN", "Green"), ("TBLUE", "Blue"),
                                                  ("GOLD", "Gold"))}
    W, H = 8.0, 6.0

    cork.box((0, -0.32, H / 2 + 0.1), (W - 0.5, 0.2, H - 0.7), bevel=0.0)
    for sx in (-1, 1):
        cbox(frame, (sx * (W / 2 - 0.2), -0.28, H / 2), (0.4, 0.44, H), 0.07, axis="Z")
    cbox(frame, (0, -0.28, 0.3), (W - 0.4, 0.44, 0.4), 0.07, axis="X")
    cbox(frame, (0, -0.28, H - 0.22), (W - 0.4, 0.44, 0.44), 0.07, axis="X")
    # header plaque with four colour dots (the sorting colours)
    cbox(plaque, (0, -0.02, H - 0.22), (3.4, 0.12, 0.62), 0.08, axis="X")
    for i, c in enumerate(("TRED", "TGREEN", "TBLUE", "GOLD")):
        tags[c].cyl((-1.2 + 0.8 * i, 0.06, H - 0.22), 0.2, 0.06, seg=10, axis="Y")

    tag2d = [(-0.2, -0.24), (0.2, -0.24), (0.2, 0.16), (0.08, 0.28), (-0.08, 0.28), (-0.2, 0.16)]
    for ci, c in enumerate(("TRED", "TGREEN", "TBLUE", "GOLD")):
        x0 = -2.85 + 1.9 * ci
        # column header card
        cbox(tags[c], (x0, -0.17, H - 1.05), (1.3, 0.08, 0.5), 0.08, axis="X")
        plaque.box((x0, -0.12, H - 1.05), (0.9, 0.04, 0.12), bevel=0.0)
        for ri, z in enumerate((3.9, 2.55)):
            for hx in (-0.42, 0.42):
                hk = Vector((x0 + hx, -0.18, z))
                brass.cyl(tuple(hk), 0.05, 0.24, seg=6, axis="Y")
                brass.sphere(tuple(hk + Vector((0, 0.13, 0.02))), 0.06, seg=6, rings=4)
                for j, (dx, dz, tilt) in enumerate(((-0.12, -0.55, 12), (0.1, -0.78, -9))):
                    if ri == 1 and j == 1 and hx > 0:
                        continue
                    ca, sa = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
                    pts = [(x * ca - zz * sa, x * sa + zz * ca) for (x, zz) in tag2d]
                    tc = hk + Vector((dx, 0.05 + 0.02 * j, dz))
                    prism_xz(tags[c], tuple(tc), [(x * 1.3, zz * 1.3) for (x, zz) in pts], 0.06)
                    top = tc + Vector((-0.28 * 1.3 * sa, 0.0, 0.28 * 1.3 * ca * 0.85))
                    string.sweep([tuple(hk + Vector((0, 0.08, 0))), tuple(top + Vector((0, 0.02, 0)))],
                                 0.018, seg=3)
                    plaque.cyl(tuple(top + Vector((0, 0.03, -0.06))), 0.035, 0.03, seg=6, axis="Y")
    # ledge with a spool of string, a pencil pot and a stack of blank tags
    cbox(frame, (0, 0.05, 0.75), (W - 0.8, 0.7, 0.12), 0.03, axis="X")
    frame.cyl((-2.6, 0.05, 1.0), 0.22, 0.38, seg=10)
    string.cyl((-2.6, 0.05, 1.0), 0.26, 0.26, seg=10)
    tags["TRED"].cyl((2.6, 0.05, 1.08), 0.24, 0.55, seg=10)
    for (dx, c) in ((-0.08, "GOLD"), (0.06, "TBLUE"), (0.0, "TGREEN")):
        tags[c].cyl((2.6 + dx, 0.05 + dx, 1.45), 0.035, 0.6, seg=6, rot=(dx * 120, dx * 150, 0))
    for i in range(4):
        plaque.box((0.6 + 0.03 * i, 0.05, 0.85 + 0.05 * i), (0.7, 0.5, 0.04), bevel=0.0, rot=(0, 0, 4 * i))

    m.anchor("Front", (0, 0.5, H / 2))


# ============================================================== HARNESSRACK
@model("HarnessRack", "prop")
def HarnessRack(m):
    wood = m.obj("Frame", "WOODD", "Wood")
    light = m.obj("Rails", "WOOD", "Wood")
    leather = m.obj("Leather", "BROWN", "Leather")
    velvet = m.obj("Collar", "DRED", "Fabric", shade="smooth")
    gold = m.obj("Brass", "GOLD", "Metal", shade="smooth")
    dark = m.obj("Dark", "BLACK")
    blanket = m.obj("Blanket", "TRED", "Fabric")
    trim = m.obj("Trim", "GOLD")
    cream = m.obj("Padding", "CREAM", "Fabric", shade="smooth")
    W, H = 6.0, 7.0

    # --- frame: two posts on wide feet, brass finials, top beam, rails and pegs
    for sx in (-1, 1):
        x = sx * (W / 2 - 0.35)
        cbox(wood, (x, 0, 3.3), (0.42, 0.42, 6.4), 0.07, axis="Z")
        cbox(wood, (x, 0, 0.16), (0.56, 1.9, 0.32), 0.08, axis="Y")
        gold.sphere((x, 0, 6.68), 0.24, seg=10, rings=6)
        gold.cyl((x, 0, 6.5), 0.26, 0.08, seg=10)
    cbox(wood, (0, 0, 6.1), (W - 0.4, 0.4, 0.42), 0.07, axis="X")
    light.cyl((0, 0, 2.75), 0.14, W - 0.7, seg=10, axis="X")
    cbox(light, (0, 0, 0.7), (W - 0.7, 0.3, 0.2), 0.05, axis="X")
    pegs = (-1.65, 0.05, 1.65)
    for px in pegs:
        wood.cyl((px, 0.45, 6.0), 0.08, 0.6, seg=8, axis="Y")
        wood.sphere((px, 0.78, 6.0), 0.13, seg=8, rings=5)

    # --- left peg: a padded horse collar with brass hames and a bell
    cx, cy = pegs[0], 0.42
    path = []
    for i in range(14):
        a = 2 * math.pi * i / 14
        rx_ = 0.62 + 0.12 * math.cos(a) * 0.0
        rz_ = 0.95
        x = rx_ * math.sin(a) * (0.85 + 0.25 * (1 - math.cos(a)) / 2)
        z = 5.02 + rz_ * math.cos(a)
        path.append((cx + x, cy, z))
    sweep_profile(velvet, path, [(0.2 * math.cos(2 * math.pi * j / 8), 0.17 * math.sin(2 * math.pi * j / 8))
                                 for j in range(8)], side=(0, 1, 0), closed=True)
    inner = [(cx + 0.78 * (p[0] - cx), cy + 0.02, 5.02 + 0.78 * (p[2] - 5.02)) for p in path]
    sweep_profile(cream, inner, [(0.09 * math.cos(2 * math.pi * j / 6), 0.09 * math.sin(2 * math.pi * j / 6))
                                 for j in range(6)], side=(0, 1, 0), closed=True)
    for sx in (-1, 1):
        hames = [(cx + sx * 0.5, cy + 0.16, 4.3), (cx + sx * 0.68, cy + 0.18, 4.9),
                 (cx + sx * 0.66, cy + 0.18, 5.5), (cx + sx * 0.45, cy + 0.16, 6.05)]
        gold.sweep(hames, 0.055, seg=6)
        gold.sphere((cx + sx * 0.45, cy + 0.16, 6.12), 0.1, seg=8, rings=5)
    gold.sphere((cx, cy + 0.1, 3.9), 0.22, seg=10, rings=7)
    dark.box((cx, cy + 0.1, 3.82), (0.3, 0.46, 0.04), bevel=0.0)

    # --- a strap of sleigh bells draped between the middle and right pegs
    a, b = Vector((pegs[1], 0.55, 5.92)), Vector((pegs[2], 0.55, 5.92))
    strap = []
    for i in range(9):
        t = i / 8
        p = a.lerp(b, t)
        p.z -= 1.25 * (1 - (2 * t - 1) ** 2)
        strap.append(tuple(p))
    sweep_profile(leather, strap, rect_prof(0.06, 0.28), side=(0, 1, 0))
    for i in range(1, 8):
        p = Vector(strap[i])
        gold.sphere(tuple(p + Vector((0, 0.12, -0.2))), 0.19, seg=8, rings=6)
        dark.box(tuple(p + Vector((0, 0.24, -0.27))), (0.24, 0.06, 0.05), bevel=0.0)
    # a bridle hanging from a peg on the right post: a loop of strap, buckles, a red pompom
    bx, bz = W / 2 - 0.35, 4.55
    wood.cyl((bx, 0.42, bz), 0.07, 0.44, seg=8, axis="Y")
    loop = []
    for i in range(10):
        a_ = 2 * math.pi * i / 10
        loop.append((bx + 0.34 * math.sin(a_), 0.6, bz - 0.68 + 0.7 * math.cos(a_)))
    sweep_profile(leather, loop, rect_prof(0.05, 0.2), side=(0, 1, 0), closed=True)
    for (dx, z) in ((0.31, bz - 0.4), (-0.31, bz - 0.95)):
        trim.box((bx + dx, 0.64, z), (0.18, 0.06, 0.2), bevel=0.0)
    blanket.ico((bx, 0.62, bz - 1.5), 0.2, subdiv=1)
    for dz in (0.0, 0.18):
        leather.beam((bx - 0.04, 0.6, bz - 1.36 + dz * 0), (bx + 0.03 * (1 if dz else -1), 0.6, bz - 1.62),
                     0.04, 0.04, bevel=0.0)

    # --- a red blanket with gold stripes folded over the middle rail
    R, zb = 0.16, 2.75

    arc = math.pi / 2 * R

    def front_len(x):
        return 1.45 - 0.3 * (x + 1.6) / 3.0          # hangs a little lower on the left

    def surf(x, v):
        L = (front_len(x) if v > 0 else 0.95) + arc
        s_ = v * L
        if abs(s_) <= arc:
            th = s_ / R
            return (x, R * math.sin(th), zb + R * math.cos(th)), Vector((0, math.sin(th), math.cos(th)))
        d = abs(s_) - arc
        sg = 1 if s_ > 0 else -1
        return (x, sg * R + sg * 0.04 * d, zb - d), Vector((0, sg, 0))
    wrap_patch(blanket, surf, -1.6, 1.4, -1.0, 1.0, 3, 10, 0.05, 0.0)
    for k in (0.22, 0.36):                            # gold stripes follow the slanted hem
        a_ = Vector((-1.6, R + 0.04 * (front_len(-1.6) - k) + 0.035, zb - front_len(-1.6) + k))
        b_ = Vector((1.4, R + 0.04 * (front_len(1.4) - k) + 0.035, zb - front_len(1.4) + k))
        trim.beam(tuple(a_), tuple(b_), 0.03, 0.09, bevel=0.0, up=(0, 1, 0))

    # --- tack trunk under the blanket
    cbox(blanket, (0, 0.1, 0.62), (2.2, 1.2, 0.84), 0.06, axis="X")
    cbox(wood, (0, 0.1, 1.1), (2.3, 1.3, 0.14), 0.05, axis="X")
    for x in (-0.8, 0.8):
        trim.box((x, 0.1, 0.62), (0.12, 1.24, 0.86), bevel=0.0)
    trim.box((0, 0.76, 0.9), (0.24, 0.04, 0.24), bevel=0.0)

    m.anchor("Front", (0, 1.0, H / 2))


# ============================================================= COOKIETABLE
@model("CookieTable", "prop")
def CookieTable(m):
    cloth = m.obj("Cloth", "TRED", "Fabric")
    white = m.obj("White", "WHITE")
    legs = m.obj("Legs", "WOODD", "Wood", shade="smooth")
    ginger = m.obj("Gingerbread", "BROWNL")
    cookie = m.obj("Cookies", "TAN")
    choc = m.obj("Choc", "BROWN", shade="smooth")
    glass = m.obj("Glass", "GLASS", "Glass", collide=False)
    gold = m.obj("Gold", "GOLD", "Metal")
    blue = m.obj("Blue", "TBLUE")
    cream = m.obj("Jar", "CREAM", shade="smooth")
    red = m.obj("Red", "TRED")
    flame = m.obj("Flame", "WARM", "Neon")
    W, D, ZT = 4.9, 2.9, 2.4

    # --- table: turned legs under a gingham cloth with a lace hem
    prof = [(0.12, 0.0), (0.16, 0.12), (0.1, 0.45), (0.14, 1.0), (0.17, 1.35), (0.12, 1.6), (0.15, ZT - 0.1)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            legs.lathe(prof, center=(sx * (W / 2 - 0.4), sy * (D / 2 - 0.4), 0), seg=8)
    legs.box((0, 0, ZT - 0.2), (W - 0.6, D - 0.6, 0.2), bevel=0.04)
    drop = 0.5
    cloth.box((0, 0, ZT - drop / 2), (W, D, drop), bevel=0.025)
    for sy in (-1, 1):
        prism_xz(white, (0, sy * (D / 2 + 0.005), 0), scallops(-W / 2, W / 2, ZT - drop + 0.04, 0.2, 10, 2), 0.05)
    for sx in (-1, 1):
        prism_yz(white, (sx * (W / 2 + 0.005), 0, 0),
                 [(x, z) for (x, z) in scallops(-D / 2, D / 2, ZT - drop + 0.04, 0.2, 6, 2)], 0.05)
    n_x, n_y = 12, 7
    cw, cd = W / n_x, D / n_y
    for i in range(n_x):
        for j in range(n_y):
            if (i + j) % 2 == 0:
                white.box((-W / 2 + cw * (i + 0.5), -D / 2 + cd * (j + 0.5), ZT + 0.006), (cw, cd, 0.02),
                          bevel=0.0)
    zs = ZT - 0.2                                   # one row of checks down the skirt
    for i in range(n_x):
        for sy, j in ((1, n_y - 1), (-1, 0)):
            if (i + j + 1) % 2 == 0:
                white.box((-W / 2 + cw * (i + 0.5), sy * (D / 2 + 0.006), zs), (cw, 0.02, 0.36), bevel=0.0)
    for j in range(n_y):
        for sx, i in ((1, n_x - 1), (-1, 0)):
            if (i + j + 1) % 2 == 0:
                white.box((sx * (W / 2 + 0.006), -D / 2 + cd * (j + 0.5), zs), (0.02, cd, 0.36), bevel=0.0)
    T = ZT + 0.02

    # --- plate of cookies: a stack of choc-chip cookies and a star cookie
    white.lathe([(0.0, 0.0), (0.42, 0.0), (0.6, 0.08), (0.62, 0.1), (0.0, 0.04)],
                center=(-1.25, 0.25, T), seg=14)
    for i, (dx, dy) in enumerate(((0, 0), (0.05, -0.03), (-0.04, 0.04))):
        cookie.cyl((-1.25 + dx, 0.25 + dy, T + 0.11 + 0.08 * i), 0.27, 0.07, seg=12, bevel=0.02)
    for (dx, dy) in ((0.1, 0.05), (-0.12, 0.1), (0.02, -0.14), (-0.05, -0.02)):
        choc.ico((-1.25 + dx, 0.25 + dy, T + 0.3), 0.045, subdiv=0)
    cookie.prism((-0.85, 0.55, T + 0.1), star2d(0.25, 0.12), 0.07)
    white.prism((-0.85, 0.55, T + 0.14), star2d(0.17, 0.08), 0.02)

    # --- cookie jar with a gingerbread man leaning on it
    cream.lathe([(0.0, 0.0), (0.38, 0.0), (0.46, 0.25), (0.46, 0.62), (0.3, 0.78), (0.3, 0.82)],
                center=(-0.25, -0.65, T), seg=12)
    red.lathe([(0.34, 0.0), (0.36, 0.05), (0.2, 0.14), (0.0, 0.16)], center=(-0.25, -0.65, T + 0.8), seg=12)
    red.sphere((-0.25, -0.65, T + 1.02), 0.08, seg=8, rings=5)
    gb = gingerbread2d(0.85)
    prism_xz(ginger, (-0.25, -0.12, T + 0.42), gb, 0.09)
    for (x, z) in ((-0.08, 0.3), (0.08, 0.3)):
        white.ico((-0.25 + x, -0.07, T + 0.42 + z * 0.85), 0.035, subdiv=0)
    for z in (0.08, -0.06):
        red.ico((-0.25, -0.07, T + 0.42 + z * 0.85), 0.04, subdiv=0)
    white.sweep([(-0.25 - 0.07, -0.07, T + 0.42 + 0.17), (-0.25, -0.07, T + 0.42 + 0.14),
                 (-0.25 + 0.07, -0.07, T + 0.42 + 0.17)], 0.018, seg=3)

    # --- glass of milk, and a milk bottle with a red cap
    glass.cyl((0.45, 0.55, T + 0.3), 0.21, 0.6, seg=12, cap=True)
    white.cyl((0.45, 0.55, T + 0.23), 0.19, 0.44, seg=12)
    white.lathe([(0.0, 0.0), (0.24, 0.0), (0.26, 0.05), (0.26, 0.55), (0.15, 0.8), (0.12, 0.95), (0.0, 0.95)],
                center=(0.85, -0.55, T), seg=12)
    red.cyl((0.85, -0.55, T + 0.98), 0.13, 0.08, seg=10)
    blue.cyl((0.85, -0.55, T + 0.3), 0.27, 0.22, seg=12, cap=False)

    # --- mug of cocoa with marshmallows
    red.cyl((1.55, 0.45, T + 0.2), 0.22, 0.4, seg=12)
    red.torus((1.8, 0.45, T + 0.22), 0.12, 0.04, seg=8, seg_minor=4, axis="Y", arc=200, rot=(0, -100, 0))
    choc.cyl((1.55, 0.45, T + 0.39), 0.19, 0.03, seg=12)
    for (dx, dy) in ((0.06, 0.04), (-0.07, 0.0), (0.0, -0.08)):
        white.box((1.55 + dx, 0.45 + dy, T + 0.43), (0.09, 0.09, 0.08), bevel=0.0, rot=(0, 0, dx * 300))

    # --- a candle in a brass dish, glowing
    gold.cyl((1.8, -0.6, T + 0.03), 0.3, 0.06, seg=12)
    gold.torus((2.12, -0.6, T + 0.05), 0.09, 0.03, seg=6, seg_minor=3, axis="Y")
    white.cyl((1.8, -0.6, T + 0.3), 0.1, 0.5, seg=8)
    flame.sphere((1.8, -0.6, T + 0.66), 1.0, seg=8, rings=5, scale=(0.07, 0.07, 0.13))

    # --- a folded note for Santa with a red heart
    for sgn in (-1, 1):
        white.box((-1.9, -0.55 + sgn * 0.1, T + 0.18), (0.6, 0.03, 0.4), bevel=0.0, rot=(sgn * 28, 0, 0))
    heart = [(0.0, -0.12), (0.12, 0.0), (0.12, 0.07), (0.06, 0.11), (0.0, 0.07), (-0.06, 0.11), (-0.12, 0.07),
             (-0.12, 0.0)]
    prism_xz(red, (-1.9, -0.36, T + 0.2), heart, 0.02)

    m.anchor("Stand", (0, 2.4, 0))


run_set("Decor")
