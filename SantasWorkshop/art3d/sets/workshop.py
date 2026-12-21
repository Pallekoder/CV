"""Set "Workshop" (artist-buildings): modular hall pieces on a 10-stud grid.

Conventions (CONTRACT.md, Set `Workshop`):
  * Walls: 10 W x 22 H, slab 1.2 thick (Y -0.6..0.6). Origin = ground centre.
    The OUTSIDE face is Blender +Y (Roblox -Z). Trim (stone base, snow,
    skirting) stays within Y -1.0..+1.0 so the 2x2 WallCorner covers it.
  * Modules tile every 10 studs along X: every full-width strip runs exactly
    from x=-5 to x=5 and its lumps repeat with a 10-stud period, so two
    neighbours meet with the same cross-section.
  * Floors: 10 x 0.6 x 10, top at Z=0.
  * RoofSection: origin = centre of the section's base at the wall top
    (code puts it at Y=22). Ridge along Y, 10 deep, 15 in a row.
"""
import sys
import os
import math
import random

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
from swt3d import model, run_set, PAL, rx, ry, rz  # noqa: E402,F401
import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

HW = 5.0       # half module width
WH = 22.0      # wall height
T2 = 0.6       # half wall thickness: slab is Y -0.6..0.6
TAU = 2 * math.pi

# wall rhythm (Z)
STONE_TOP = 2.6
SOLE = (2.6, 3.3)
TOP_PLATE = (21.2, 22.0)
MID_RAIL = (11.2, 11.8)
TIMB_OUT = (T2, T2 + 0.34)     # outside timbers stand proud of the plaster
TIMB_IN = (-T2 - 0.2, -T2)


# ================================================================ helpers
def _bm_merge(o, tmp, vol=0.0, hint="box"):
    o._merge(tmp, Matrix.Identity(4), hint, vol)


def prism_pts(o, poly, axis_a, axis_b, axis_c, origin, c0, c1, bevel=0.0):
    """Extrude a 2D polygon [(a,b),...] between c0..c1 in a free frame."""
    O, A, B, C = (Vector(v) for v in (origin, axis_a, axis_b, axis_c))
    tmp = bmesh.new()
    lo = [tmp.verts.new(O + A * a + B * b + C * c0) for a, b in poly]
    hi = [tmp.verts.new(O + A * a + B * b + C * c1) for a, b in poly]
    n = len(poly)
    tmp.faces.new(lo)
    tmp.faces.new(list(reversed(hi)))
    for i in range(n):
        j = (i + 1) % n
        tmp.faces.new((lo[j], lo[i], hi[i], hi[j]))
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    if bevel:
        bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel, segments=1,
                        profile=0.5, affect="EDGES", clamp_overlap=True)
    xs = [p[0] for p in poly]
    ys = [p[1] for p in poly]
    _bm_merge(o, tmp, (max(xs) - min(xs)) * (max(ys) - min(ys)) * abs(c1 - c0))
    return o


def prism_xz(o, poly, y0, y1, bevel=0.0):
    """Polygon in the wall plane [(x,z),...] extruded from y0 to y1."""
    return prism_pts(o, poly, (1, 0, 0), (0, 0, 1), (0, 1, 0), (0, 0, 0), y0, y1, bevel)


def loft(o, rings, closed_ring=True, cap=True):
    """Skin a list of equal-length vertex rings (lists of xyz)."""
    tmp = bmesh.new()
    vr = [[tmp.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    for k in range(len(vr) - 1):
        a, b = vr[k], vr[k + 1]
        for i in range(n if closed_ring else n - 1):
            j = (i + 1) % n
            tmp.faces.new((a[i], a[j], b[j], b[i]))
    if cap and closed_ring:
        tmp.faces.new(vr[0])
        tmp.faces.new(list(reversed(vr[-1])))
    bmesh.ops.remove_doubles(tmp, verts=tmp.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    _bm_merge(o, tmp, 1.0)
    return o


def smooth01(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def pwave(x, period, terms):
    """Periodic lump function: sum of a*cos(2pi*k*x/period + ph)."""
    return sum(a * math.cos(TAU * k * x / period + ph) for (k, a, ph) in terms)


def snow_bar(o, x0, x1, y0, z0, depth, h, n=16, lump=0.12, period=None, seed=1,
             taper=0.0, droop=0.18, back=0.75, axis="X"):
    """A soft rounded snow roll sitting on a ledge.

    Runs along X from x0 to x1, its back against the plane y=y0, base at z0,
    reaching `depth` out (+Y) and `h` high. With `period` the lumps repeat
    exactly (tiling pieces); `taper` rounds the ends off over that distance.
    axis="Y" builds it along Y instead (back plane x=y0, out toward +X).
    """
    rng = random.Random(seed)
    terms = [(k, rng.uniform(0.4, 1.0) / k, rng.uniform(0, TAU)) for k in (1, 2, 3)]
    terms2 = [(k, rng.uniform(0.4, 1.0) / k, rng.uniform(0, TAU)) for k in (1, 2)]
    L = x1 - x0
    per = period if period else L * 2.3
    prof = [(0.0, -0.05), (0.0, back), (0.12, 0.93), (0.35, 1.0), (0.6, 0.93),
            (0.82, 0.72), (0.97, 0.42), (1.04, 0.1), (1.0, -droop), (0.86, -droop * 0.8),
            (0.55, -0.05)]
    rings = []
    for i in range(n + 1):
        t = i / n
        x = x0 + L * t
        f = pwave(x - x0, per, terms) / 1.6
        g = pwave(x - x0, per, terms2) / 1.3
        s = 1.0
        if taper > 0:
            e = min(x - x0, x1 - x) / taper
            s = 0.35 + 0.65 * math.sqrt(smooth01(e))
        hh = h * (1 + lump * f) * s
        dd = depth * (1 + 0.6 * lump * g) * (0.55 + 0.45 * s)
        ring = []
        for (py, pz) in prof:
            yy = y0 + py * dd
            zz = z0 + pz * hh if pz >= 0 else z0 + pz * h
            ring.append((x, yy, zz) if axis == "X" else (yy, x, zz))
        rings.append(ring)
    return loft(o, rings)


def icicle(o, x, y, z, length, r=0.22, seg=6):
    o.lathe([(0.0, -length), (r * 0.3, -length * 0.62), (r * 0.7, -length * 0.25), (r, 0.0)],
            center=(x, y, z), seg=seg)
    return o


def stone_rows(objs, x0, x1, y_face, z_rows, depth=(0.26, 0.42), seed=3, bevel=0.14,
               min_len=1.3, max_len=2.6):
    """Running-bond stone blocks on a wall face (stones stand proud of y_face).
    objs: list of Obj (alternate tones). Joints land exactly on x0/x1."""
    rng = random.Random(seed)
    for r, (za, zb) in enumerate(z_rows):
        x = x0
        span = x1 - x0
        lens = []
        tot = 0.0
        first = rng.uniform(0.5, 1.0) * (max_len if r % 2 else min_len)
        while True:
            ln = first if not lens else rng.uniform(min_len, max_len)
            if span - tot - ln < min_len * 0.6:  # last stone takes the rest
                lens.append(span - tot)
                break
            lens.append(ln)
            tot += ln
        for ln in lens:
            o = objs[rng.randrange(len(objs))]
            d = rng.uniform(*depth)
            zz0 = za + rng.uniform(0, 0.05)
            zz1 = zb - rng.uniform(0, 0.05)
            o.box((x + ln / 2, y_face + d / 2 - 0.05, (zz0 + zz1) / 2), (ln, d + 0.1, zz1 - zz0),
                  bevel=bevel)
            x += ln


def holly_sprig(leaf, berry, c, scale=1.0, axis_out=(0, 1, 0), rot_deg=0.0, n_leaves=3):
    """A little holly sprig on a wall: pointed leaves + 3 red berries.
    Built in the XZ plane facing +Y (axis_out only (0,1,0) supported)."""
    cx, cy, cz = c
    for k in range(n_leaves):
        a = math.radians(rot_deg + 90 + (k - (n_leaves - 1) / 2) * 62)
        L = 1.1 * scale
        w = 0.42 * scale
        dx, dz = math.cos(a), math.sin(a)
        px, pz = -dz, dx
        pts = []
        # spiky leaf outline (holly points)
        for i, (t, s) in enumerate([(0.0, 0.0), (0.18, 0.7), (0.32, 0.45), (0.5, 1.0), (0.66, 0.5),
                                    (0.82, 0.8), (1.0, 0.0)]):
            pts.append((t * L, s * w * 0.5))
        for (t, s) in [(0.82, -0.8), (0.66, -0.5), (0.5, -1.0), (0.32, -0.45), (0.18, -0.7)]:
            pts.append((t * L, s * w * 0.5))
        poly = [(cx + dx * u + px * v, cz + dz * u + pz * v) for (u, v) in pts]
        prism_xz(leaf, poly, cy, cy + 0.12 * scale)
    for k, (ox, oz) in enumerate([(-0.17, -0.1), (0.17, -0.1), (0.0, 0.16)]):
        berry.ico((cx + ox * scale, cy + 0.18 * scale, cz + oz * scale), 0.19 * scale, subdiv=1)


def wreath(green, bow, berry, c, R, r, y_face, n=14, seed=5, bow_scale=1.0, berries=True):
    """Leafy wreath in the XZ plane, its back on y_face, facing +Y."""
    rng = random.Random(seed)
    cx, cz = c
    for i in range(n):
        a = TAU * i / n + rng.uniform(-0.1, 0.1)
        for (dr, s) in ((-0.35, 0.95), (0.4, 0.85)):
            rr = R + dr * r
            green.ico((cx + rr * math.cos(a), y_face + r * 0.55, cz + rr * math.sin(a)), r * s * 0.78,
                      subdiv=1, scale=(1.15, 0.7, 1.0),
                      rot=(0, math.degrees(a) + rng.uniform(-30, 30), 0))
    green.torus((cx, y_face + r * 0.4, cz), R, r * 0.62, seg=16, seg_minor=6, axis="Y")
    if berries:
        for i in range(5):
            a = TAU * (i + 0.5) / 5 + 0.5
            for k in range(2):
                b = a + k * 0.16
                rr = R + (0.25 - k * 0.5) * r
                berry.ico((cx + rr * math.cos(b), y_face + r * 1.05, cz + rr * math.sin(b)), r * 0.24,
                          subdiv=1)
    # bow at the bottom
    s = bow_scale * r
    bz = cz - R
    bow.ico((cx, y_face + r * 1.1, bz), s * 0.42, subdiv=1)
    for side in (-1, 1):
        bow.ico((cx + side * s * 0.95, y_face + r * 1.0, bz + s * 0.18), s * 0.62, subdiv=1,
                scale=(1.25, 0.55, 0.8), rot=(0, -side * 18, 0))
        bow.beam((cx + side * s * 0.15, y_face + r * 1.0, bz - s * 0.2),
                 (cx + side * s * 0.75, y_face + r * 1.0, bz - s * 1.6), s * 0.5, s * 0.16,
                 bevel=0.03, up=(0, 1, 0))


# ================================================================ walls
def wall_interior(m, gaps=()):
    """Warm interior: plank wainscot, skirting, chair rail, warm plaster panel,
    edge posts with knee braces, top beam and a peg rail.
    gaps: list of (x0, x1, z0, z1) openings to keep clear."""
    planks = m.obj("Planks", "WOOD", "WoodPlanks")
    tim = m.obj("Timber", "WOODD", "Wood")
    inner = m.obj("Inner", "TAN", "Plaster")

    def spans(x0, x1, zlo, zhi):
        """Split [x0,x1] around the gaps overlapping the z band [zlo, zhi]."""
        segs = [(x0, x1)]
        for (g0, g1, gz0, gz1) in gaps:
            if gz0 >= zhi or gz1 <= zlo:
                continue
            out = []
            for (a, b) in segs:
                if g1 <= a or g0 >= b:
                    out.append((a, b))
                    continue
                if g0 > a:
                    out.append((a, g0))
                if g1 < b:
                    out.append((g1, b))
            segs = out
        return [(a, b) for (a, b) in segs if b - a > 0.15]

    def hbox(o, zc, hz, y, dy, bevel):
        for (s0, s1) in spans(-HW, HW, zc - hz / 2, zc + hz / 2):
            o.box(((s0 + s1) / 2, y, zc), (s1 - s0, dy, hz), bevel=bevel)

    # wainscot boards (1.0 wide, slightly uneven), stop at gaps
    rng = random.Random(len(gaps) * 7 + 3)
    for i in range(10):
        a, b = -HW + i, -HW + i + 1
        for (s0, s1) in spans(a, b, 0.5, 6.0):
            top = 5.95 - rng.uniform(0.0, 0.12)
            planks.box(((s0 + s1) / 2, -T2 - 0.1, (0.6 + top) / 2), (s1 - s0, 0.2, top - 0.6),
                       bevel=0.07)
    hbox(tim, 0.45, 0.9, -T2 - 0.18, 0.36, 0.08)          # skirting
    hbox(tim, 6.12, 0.44, -T2 - 0.2, 0.4, 0.08)           # chair rail
    hbox(tim, 6.38, 0.12, -T2 - 0.3, 0.6, 0.04)           # its little shelf lip
    # warm plaster above the wainscot (sits just proud of the shell)
    zp0, zp1 = 6.3, 20.5
    xs = sorted({-HW + 0.4, HW - 0.4} | {g for (g0, g1, _, _) in gaps for g in (g0, g1)
                                          if -HW + 0.4 < g < HW - 0.4})
    for (s0, s1) in zip(xs[:-1], xs[1:]):
        lo = [(zp0, zp1)]
        for (g0, g1, gz0, gz1) in gaps:
            if g0 < s1 - 1e-6 and g1 > s0 + 1e-6:  # this column crosses the opening
                nl = []
                for (q0, q1) in lo:
                    if gz0 > q0:
                        nl.append((q0, min(q1, gz0)))
                    if gz1 < q1:
                        nl.append((max(q0, gz1), q1))
                lo = nl
        for (q0, q1) in lo:
            if q1 - q0 > 0.2:
                inner.box(((s0 + s1) / 2, -T2 - 0.03, (q0 + q1) / 2), (s1 - s0, 0.08, q1 - q0),
                          bevel=0.0)
    # posts at the module edges (half posts: neighbours make one post) + knee braces
    for sx in (-1, 1):
        tim.box((sx * (HW - 0.25), -T2 - 0.17, 13.5), (0.5, 0.34, 14.6), bevel=0.06)
        tim.beam((sx * (HW - 0.4), -T2 - 0.15, 17.0), (sx * (HW - 2.6), -T2 - 0.15, 20.6), 0.5,
                 0.3, bevel=0.05, up=(0, 1, 0))
    tim.box((0, -T2 - 0.22, 21.25), (2 * HW, 0.44, 1.5), bevel=0.1)
    # peg rail with pegs (skips openings)
    hbox(tim, 14.4, 0.5, -T2 - 0.12, 0.24, 0.06)
    for x in (-3.0, -1.0, 1.0, 3.0):
        if any(g0 - 0.3 < x < g1 + 0.3 and gz0 < 14.4 < gz1 for (g0, g1, gz0, gz1) in gaps):
            continue
        tim.cyl((x, -T2 - 0.45, 14.45), 0.12, 0.5, seg=8, axis="Y")
        tim.cyl((x, -T2 - 0.72, 14.5), 0.19, 0.12, seg=8, axis="Y")


def wall_exterior_base(m, door_gap=None, seed=7):
    """Stone base course + snow ledge + sole plate + top plate + edge posts.
    door_gap: (x0, x1) cut through the base (elf door)."""
    st = m.obj("Stone", "STEEL", "Slate")
    st2 = m.obj("Stone2", "SILVER", "Slate")
    snow = m.obj("Snow", "SNOW", "Snow")
    tim = m.obj("Timber", "WOODD", "Wood")
    rows = [(0.0, 1.35), (1.35, STONE_TOP)]
    segs = [(-HW, HW)] if door_gap is None else [(-HW, door_gap[0]), (door_gap[1], HW)]
    for k, (a, b) in enumerate(segs):
        stone_rows([st, st2], a, b, T2, rows, seed=seed + k)
        if door_gap is None:
            snow_bar(snow, a, b, T2 - 0.05, STONE_TOP - 0.08, 0.85, 0.95, n=24, period=10.0,
                     seed=seed, lump=0.28, droop=0.3)
        else:
            snow_bar(snow, a, b, T2 - 0.05, STONE_TOP - 0.08, 0.85, 0.95, n=8, seed=seed + k,
                     lump=0.28, droop=0.3, taper=0.0)
        tim.box(((a + b) / 2, sum(TIMB_OUT) / 2, sum(SOLE) / 2),
                (b - a, TIMB_OUT[1] - TIMB_OUT[0], SOLE[1] - SOLE[0]), bevel=0.06)
    # top plate (under the eaves), edge half-posts
    tim.box((0, sum(TIMB_OUT) / 2, sum(TOP_PLATE) / 2),
            (2 * HW, TIMB_OUT[1] - TIMB_OUT[0], TOP_PLATE[1] - TOP_PLATE[0]), bevel=0.06)
    for sx in (-1, 1):
        tim.box((sx * (HW - 0.3), sum(TIMB_OUT) / 2, (SOLE[1] + TOP_PLATE[0]) / 2),
                (0.6, TIMB_OUT[1] - TIMB_OUT[0], TOP_PLATE[0] - SOLE[1]), bevel=0.06)
    return st, st2, snow, tim


def tbeam(tim, a, b, w=0.5):
    """Outside timber in the wall plane from (x,z) a to (x,z) b."""
    y = sum(TIMB_OUT) / 2
    tim.beam((a[0], y, a[1]), (b[0], y, b[1]), w * 1.2, TIMB_OUT[1] - TIMB_OUT[0], bevel=0.06,
             up=(0, 1, 0))


def rail_with_snow(tim, snow, x0, x1, z0, z1, seed, period=None, proud=0.18):
    """A horizontal rail standing a little prouder, carrying a line of snow."""
    y0 = TIMB_OUT[0]
    y1 = TIMB_OUT[1] + proud
    tim.box(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (x1 - x0, y1 - y0, z1 - z0), bevel=0.06)
    snow_bar(snow, x0, x1, T2 + 0.2, z1 - 0.04, (y1 - T2) - 0.1, 0.42, n=16 if period else 8,
             period=period, seed=seed, lump=0.25, droop=0.1, back=0.7,
             taper=0.0 if period else 0.5)


def upper_diamond(tim, cx=0.0, z0=MID_RAIL[1], z1=TOP_PLATE[0], half=3.9):
    zc = (z0 + z1) / 2
    top, bot = (cx, z1 - 0.15), (cx, z0 + 0.15)
    l, r = (cx - half, zc), (cx + half, zc)
    for p, q in ((bot, l), (l, top), (top, r), (r, bot)):
        tbeam(tim, p, q, 0.46)


@model("WallPlain", "building")
def WallPlain(m):
    wall = m.obj("Wall", "CREAM", "Plaster")
    wall.box((0, 0, WH / 2), (2 * HW, 2 * T2, WH), bevel=0.04)
    st, st2, snow, tim = wall_exterior_base(m, seed=11)
    # centre post, mid rail with snow, braces
    tim.box((0, sum(TIMB_OUT) / 2, (SOLE[1] + TOP_PLATE[0]) / 2),
            (0.56, TIMB_OUT[1] - TIMB_OUT[0], TOP_PLATE[0] - SOLE[1]), bevel=0.05)
    rail_with_snow(tim, snow, -HW, HW, MID_RAIL[0], MID_RAIL[1], seed=4, period=10.0)
    # lower zone: an "A" of braces from the outer feet to the centre post
    tbeam(tim, (-HW + 0.3, SOLE[1]), (-0.2, MID_RAIL[0] - 0.1), 0.5)
    tbeam(tim, (HW - 0.3, SOLE[1]), (0.2, MID_RAIL[0] - 0.1), 0.5)
    # short counter braces (the "man" figure of a timber frame)
    tbeam(tim, (-HW + 0.4, 8.4), (-3.0, MID_RAIL[0]), 0.4)
    tbeam(tim, (HW - 0.4, 8.4), (3.0, MID_RAIL[0]), 0.4)
    upper_diamond(tim)
    wall_interior(m)


WIN = dict(x=2.6, z0=8.6, z1=16.6)  # window opening half-width and z range


@model("WallWindow", "building")
def WallWindow(m):
    wx, z0, z1 = WIN["x"], WIN["z0"], WIN["z1"]
    wall = m.obj("Wall", "CREAM", "Plaster")
    wall.box((-(HW + wx) / 2, 0, WH / 2), (HW - wx, 2 * T2, WH), bevel=0.04)
    wall.box(((HW + wx) / 2, 0, WH / 2), (HW - wx, 2 * T2, WH), bevel=0.04)
    wall.box((0, 0, z0 / 2), (2 * wx + 0.1, 2 * T2, z0), bevel=0.04)
    wall.box((0, 0, (z1 + WH) / 2), (2 * wx + 0.1, 2 * T2, WH - z1), bevel=0.04)
    st, st2, snow, tim = wall_exterior_base(m, seed=21)
    # posts flanking the window, sill rail and header rail
    for sx in (-1, 1):
        tim.box((sx * (wx + 0.32), sum(TIMB_OUT) / 2, (SOLE[1] + TOP_PLATE[0]) / 2),
                (0.64, TIMB_OUT[1] - TIMB_OUT[0], TOP_PLATE[0] - SOLE[1]), bevel=0.05)
    tim.box((0, sum(TIMB_OUT) / 2, z0 - 0.3), (2 * HW - 0.2, TIMB_OUT[1] - TIMB_OUT[0], 0.6),
            bevel=0.05)
    tim.box((0, sum(TIMB_OUT) / 2, z1 + 0.3), (2 * HW - 0.2, TIMB_OUT[1] - TIMB_OUT[0], 0.6),
            bevel=0.05)
    # side bays: crossed braces below, a single brace beside the window, crosses above
    for sx in (-1, 1):
        xa, xb = sx * (HW - 0.4), sx * (wx + 0.64)
        tbeam(tim, (xa, SOLE[1]), (xb, z0 - 0.6), 0.42)
        tbeam(tim, (xb, SOLE[1]), (xa, z0 - 0.6), 0.42)
        tbeam(tim, (xa, z0), (xb, z1), 0.42)
        tbeam(tim, (xa, z1 + 0.6), (xb, TOP_PLATE[0]), 0.42)
        tbeam(tim, (xb, z1 + 0.6), (xa, TOP_PLATE[0]), 0.42)
    # under the window: a short king post and two little braces
    tbeam(tim, (0, SOLE[1]), (0, z0 - 0.6), 0.46)
    tbeam(tim, (-wx, SOLE[1] + 0.3), (-0.2, z0 - 0.8), 0.36)
    tbeam(tim, (wx, SOLE[1] + 0.3), (0.2, z0 - 0.8), 0.36)
    # rough frame boards lining the opening (visible before Windows is bought)
    planks = m.obj("Planks", "WOOD", "WoodPlanks")
    planks.box((0, 0, z0 + 0.1), (2 * wx + 0.2, 2 * T2 + 0.06, 0.2), bevel=0.04)
    planks.box((0, 0, z1 - 0.1), (2 * wx + 0.2, 2 * T2 + 0.06, 0.2), bevel=0.04)
    for sx in (-1, 1):
        planks.box((sx * (wx - 0.1), 0, (z0 + z1) / 2), (0.2, 2 * T2 + 0.06, z1 - z0), bevel=0.04)
    wall_interior(m, gaps=[(-wx - 0.05, wx + 0.05, z0, z1)])
    # interior window trim stays (it is part of the room), sill shelf
    tim.box((0, -T2 - 0.3, z0 - 0.15), (2 * wx + 1.2, 0.6, 0.3), bevel=0.06)

    # ---- the window itself (hidden by code until Windows is bought)
    fr = m.obj("Frame", "WOODD", "Wood")
    yo = T2 + 0.05
    # outer casing on the outside face
    fr.box((0, yo + 0.12, z1 + 0.05), (2 * wx + 0.4, 0.34, 0.5), bevel=0.06)
    for sx in (-1, 1):
        fr.box((sx * (wx - 0.18), 0.25, (z0 + z1) / 2), (0.36, 1.0, z1 - z0), bevel=0.05)
    fr.box((0, 0.25, z0 + 0.25), (2 * wx, 1.0, 0.36), bevel=0.05)
    fr.box((0, 0.25, z1 - 0.25), (2 * wx, 1.0, 0.36), bevel=0.05)
    # muntins: a cross + a half-round top light bar
    fr.box((0, 0.15, (z0 + z1) / 2), (0.26, 0.3, z1 - z0), bevel=0.04)
    fr.box((0, 0.15, z0 + (z1 - z0) * 0.6), (2 * wx, 0.3, 0.26), bevel=0.04)
    # a little gabled hood over the window
    hz = z1 + 0.3
    for sx in (-1, 1):
        fr.beam((sx * (wx + 0.9), T2 + 0.55, hz + 0.25), (0, T2 + 0.55, hz + 1.55), 0.42, 0.9,
                bevel=0.06, up=(0, 1, 0))
    # sill board under the window
    fr.box((0, T2 + 0.35, z0 - 0.05), (2 * wx + 1.0, 0.9, 0.32), bevel=0.07)
    for sx in (-1, 1):
        fr.beam((sx * (wx - 0.3), T2 + 0.3, z0 - 0.2), (sx * (wx - 0.3), T2 + 0.05, z0 - 1.0), 0.3,
                0.3, bevel=0.04)
    gl = m.obj("Glass", "WARM", "Glass", collide=False)
    gl.box((0, 0.0, (z0 + z1) / 2), (2 * wx - 0.3, 0.12, z1 - z0 - 0.3), bevel=0.0)
    sill = m.obj("Sill", "SNOW", "Snow")
    snow_bar(sill, -wx - 0.45, wx + 0.45, T2 - 0.05, z0 + 0.1, 0.85, 0.42, n=12, seed=31,
             taper=0.6, lump=0.2)
    # snow on the hood: two short rolls along the slopes
    for sx in (-1, 1):
        rings = []
        for i in range(7):
            t = i / 6
            x = sx * (wx + 0.95) * (1 - t)
            z = hz + 0.7 + 1.3 * t + 0.02
            s = 0.45 + 0.55 * math.sqrt(smooth01(min(t, 1 - t) * 4 + 0.2))
            rr = []
            for (py, pz) in [(0, -0.1), (0, 0.18), (0.35, 0.34), (0.7, 0.3), (0.95, 0.05), (0.9, -0.15)]:
                rr.append((x, T2 + 0.1 + py * 0.95, z + pz * s * 1.1))
            rings.append(rr)
        loft(sill, rings)
    wr = m.obj("Wreath", "HOLLY", collide=False)
    bow = m.obj("Bow", "TRED", collide=False)
    wreath(wr, bow, bow, (0, z0 + (z1 - z0) * 0.6), 1.05, 0.42, T2 + 0.1, n=11, seed=8)
    # painted shutters with a red heart, held open beside the window
    sh = m.obj("Shutters", "TGREEN", "Wood")
    ys = TIMB_OUT[1] + 0.02
    for sx in (-1, 1):
        xa, xb = sx * (wx + 0.72), sx * (HW - 0.62)
        xm = (xa + xb) / 2
        wsh = abs(xb - xa)
        for k in (-1, 1):
            sh.box((xm + k * wsh / 4, ys + 0.12, (z0 + z1) / 2), (wsh / 2 - 0.05, 0.24, z1 - z0 + 0.2),
                   bevel=0.07)
        for zz in (z0 + 1.0, z1 - 1.0):
            fr.box((xm, ys + 0.3, zz), (wsh - 0.1, 0.14, 0.42), bevel=0.04)
        fr.beam((xm - 0.35, ys + 0.3, z0 + 1.2), (xm + 0.35, ys + 0.3, z1 - 1.2), 0.32, 0.12,
                bevel=0.03, up=(0, 1, 0))
        heart = []
        for i in range(20):
            t = TAU * i / 20
            hx = 16 * math.sin(t) ** 3
            hz = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
            heart.append((xm + hx * 0.026, (z0 + z1) / 2 + 0.2 + hz * 0.026))
        prism_xz(bow, heart, ys + 0.2, ys + 0.34)
    m.meta["windowParts"] = ["Frame", "Glass", "Sill", "Wreath", "Bow", "Shutters"]


ELF = dict(w=2.5, spring=5.5)  # half width, arch springline


@model("WallElfDoor", "building")
def WallElfDoor(m):
    r = ELF["w"]
    zs = ELF["spring"]
    ztop = zs + r
    wall = m.obj("Wall", "CREAM", "Plaster")
    wall.box((-(HW + r) / 2, 0, WH / 2), (HW - r, 2 * T2, WH), bevel=0.04)
    wall.box(((HW + r) / 2, 0, WH / 2), (HW - r, 2 * T2, WH), bevel=0.04)
    wall.box((0, 0, (ztop + WH) / 2), (2 * r + 0.1, 2 * T2, WH - ztop), bevel=0.04)
    for sx in (-1, 1):  # spandrels between the arch and its square
        # corner-bottom, corner-top, then the arc from the crown down to the springline
        angs = [90 - sx * 90 * i / 8 for i in range(8)]
        arc = [(r * math.cos(math.radians(a)), zs + r * math.sin(math.radians(a))) for a in angs]
        prism_xz(wall, [(sx * r, zs), (sx * r, ztop)] + arc, -T2, T2)
    st, st2, snow, tim = wall_exterior_base(m, door_gap=(-r - 0.85, r + 0.85), seed=41)
    # stone jambs (quoins) and an arch of voussoirs with a keystone
    for sx in (-1, 1):
        z = 0.0
        k = 0
        while z < zs - 0.1:
            hh = min(1.1, zs - z)
            ww = 0.95 if k % 2 == 0 else 0.7
            o = st if k % 2 == 0 else st2
            o.box((sx * (r + ww / 2), T2 + 0.15, z + hh / 2), (ww, 0.42, hh - 0.06), bevel=0.12)
            z += hh
            k += 1
    nv = 9
    for i in range(nv):
        a0 = math.radians(180 * i / nv + 1.2)
        a1 = math.radians(180 * (i + 1) / nv - 1.2)
        r0, r1 = r, r + (1.05 if i == nv // 2 else 0.85)
        poly = [(r0 * math.cos(a0), zs + r0 * math.sin(a0)), (r1 * math.cos(a0), zs + r1 * math.sin(a0)),
                (r1 * math.cos(a1), zs + r1 * math.sin(a1)), (r0 * math.cos(a1), zs + r0 * math.sin(a1))]
        o = st2 if i == nv // 2 else (st if i % 2 == 0 else st2)
        prism_xz(o, poly, T2 - 0.1, T2 + (0.5 if i == nv // 2 else 0.36), bevel=0.1)
    # reveal lining boards following the arch
    planks = m.obj("Planks", "WOOD", "WoodPlanks")
    out = [(-r, 0.0), (-r, zs)] + [(r * math.cos(math.radians(180 - 180 * i / 12)),
                                    zs + r * math.sin(math.radians(180 - 180 * i / 12)))
                                   for i in range(1, 12)] + [(r, zs), (r, 0.0)]
    for (p, q) in zip(out[:-1], out[1:]):
        dx, dz = q[0] - p[0], q[1] - p[1]
        L = math.hypot(dx, dz)
        nx, nz = dz / L, -dx / L  # normal pointing into the opening
        a = (p[0] + nx * 0.08, 0, p[1] + nz * 0.08)
        b = (q[0] + nx * 0.08, 0, q[1] + nz * 0.08)
        planks.beam(a, b, 2 * T2 + 0.04, 0.16, bevel=0.03, up=(nx, 0, nz))
    # timber: posts beside the door, lintel rail, mid rail, upper diamond
    for sx in (-1, 1):
        tim.box((sx * (r + 1.35), sum(TIMB_OUT) / 2, (zs + MID_RAIL[0]) / 2 + 1.0),
                (0.5, TIMB_OUT[1] - TIMB_OUT[0], MID_RAIL[0] - zs - 1.8), bevel=0.05)
        tbeam(tim, (sx * (HW - 0.4), SOLE[1]), (sx * (r + 1.2), ztop + 1.0), 0.42)
    rail_with_snow(tim, snow, -HW, HW, MID_RAIL[0], MID_RAIL[1], seed=4, period=10.0)
    tim.box((0, sum(TIMB_OUT) / 2, ztop + 1.45), (2 * r + 3.2, TIMB_OUT[1] - TIMB_OUT[0], 0.5),
            bevel=0.05)
    tim.box((0, sum(TIMB_OUT) / 2, (ztop + 1.7 + MID_RAIL[0]) / 2),
            (0.5, TIMB_OUT[1] - TIMB_OUT[0], MID_RAIL[0] - ztop - 1.7), bevel=0.05)
    upper_diamond(tim)
    # threshold
    tim.box((0, 0, 0.08), (2 * r, 2 * T2 + 0.3, 0.16), bevel=0.05)
    wall_interior(m, gaps=[(-r - 0.05, r + 0.05, 0.0, ztop)])
    # inside: warm plaster spandrels and a plank casing around the arch
    inner = m.obj("Inner", "TAN", "Plaster")
    for sx in (-1, 1):
        angs = [90 - sx * 90 * i / 8 for i in range(8)]
        arc = [(r * math.cos(math.radians(a)), zs + r * math.sin(math.radians(a))) for a in angs]
        prism_xz(inner, [(sx * r, zs), (sx * r, ztop)] + arc, -T2 - 0.07, -T2 + 0.01)
    nb = 9
    for i in range(nb):
        a0 = math.radians(180 * i / nb + 0.8)
        a1 = math.radians(180 * (i + 1) / nb - 0.8)
        r0, r1 = r + 0.02, r + 0.6
        poly = [(r0 * math.cos(a0), zs + r0 * math.sin(a0)), (r1 * math.cos(a0), zs + r1 * math.sin(a0)),
                (r1 * math.cos(a1), zs + r1 * math.sin(a1)), (r0 * math.cos(a1), zs + r0 * math.sin(a1))]
        prism_xz(planks, poly, -T2 - 0.22, -T2, bevel=0.05)
    for sx in (-1, 1):
        planks.box((sx * (r + 0.31), -T2 - 0.11, zs / 2 + 0.45), (0.58, 0.22, zs - 0.9), bevel=0.05)
    # holly sprig on the keystone
    holly = m.obj("Holly", "HOLLY", collide=False)
    berry = m.obj("Berries", "TRED", collide=False)
    holly_sprig(holly, berry, (0, T2 + 0.5, ztop + 0.55), scale=0.8)
    m.anchor("Door", (0, 0, 0))
    m.extra["DoorWidth"] = 2 * r
    m.extra["DoorHeight"] = ztop


@model("WallCorner", "building")
def WallCorner(m):
    st = m.obj("Stone", "STEEL", "Slate")
    st2 = m.obj("Stone2", "SILVER", "Slate")
    tim = m.obj("Timber", "WOODD", "Wood")
    snow = m.obj("Snow", "SNOW", "Snow")
    # stone plinth: two courses of quoins, alternating direction
    st.box((0, 0, 0.7), (2.3, 2.3, 1.4), bevel=0.16)
    st2.box((0, 0, 1.95), (2.2, 2.2, 1.1), bevel=0.16)
    snow.ico((0, 0, 2.55), 1.15, subdiv=2, scale=(1.0, 1.0, 0.32))
    # the post: chamfered square, carved band, bracket cap
    tim.box((0, 0, 12.4), (1.8, 1.8, 19.8), bevel=0.22)
    for z in (6.0, 14.5):
        tim.box((0, 0, z), (2.0, 2.0, 0.4), bevel=0.12)
    tim.box((0, 0, 21.6), (2.05, 2.05, 0.8), bevel=0.14)
    tim.box((0, 0, 22.55), (1.6, 1.6, 0.9), bevel=0.14)
    # a pyramid cap
    tim.cyl((0, 0, 23.05), 1.14, 0.3, seg=4, r2=0.7, rot=(0, 0, 45))
    # little star nail-heads on the band
    iron = m.obj("Iron", "IRON", "Metal")
    for z in (6.0, 14.5):
        for (x, y) in ((0, 1.02), (1.02, 0), (0, -1.02), (-1.02, 0)):
            iron.cyl((x, y, z), 0.12, 0.08, seg=6, axis=(x, y, 0))


# ================================================================ floors
def floor_base(m, color, mat):
    base = m.obj("Base", color, mat)
    base.box((0, 0, -0.42), (10.0, 10.0, 0.36), bevel=0.0)
    return base


@model("FloorPlanks", "building")
def FloorPlanks(m):
    rng = random.Random(12)
    floor_base(m, "WOODD", "Wood")
    a = m.obj("Planks", "WOOD", "WoodPlanks")
    b = m.obj("Planks2", "BROWNL", "WoodPlanks")
    nails = m.obj("Nails", "IRON", "Metal", collide=False)
    pitch = 10.0 / 8
    for i in range(8):
        x = -HW + pitch * (i + 0.5)
        # 1-3 boards along Y with butt joints at varied spots
        cuts = sorted(rng.sample([-2.5, -1.0, 0.5, 2.0, 3.0], rng.choice([0, 1, 1, 2])))
        ys = [-HW] + cuts + [HW]
        for k in range(len(ys) - 1):
            y0, y1 = ys[k], ys[k + 1]
            o = a if (i + k) % 3 else b
            h = 0.3 + rng.uniform(-0.03, 0.03)
            o.box((x, (y0 + y1) / 2, -h / 2), (pitch - 0.06, y1 - y0, h), bevel=0.07)
            for yy in (y0 + 0.3, y1 - 0.3):
                for dx in (-0.3, 0.3):
                    nails.cyl((x + dx, yy, -0.01), 0.07, 0.07, seg=6)


@model("FloorTiles", "building")
def FloorTiles(m):
    floor_base(m, "WOODD", "Concrete")
    red = m.obj("TileRed", "TRED", "CeramicTiles")
    cream = m.obj("TileCream", "CREAM", "CeramicTiles")
    grout = m.obj("Grout", "TAN", "Concrete")
    grout.box((0, 0, -0.2), (10.0, 10.0, 0.12), bevel=0.0)
    n = 4
    s = 10.0 / n
    for i in range(n):
        for j in range(n):
            o = red if (i + j) % 2 == 0 else cream
            o.box((-HW + s * (i + 0.5), -HW + s * (j + 0.5), -0.12), (s - 0.14, s - 0.14, 0.24),
                  bevel=0.08)
    # tiny gold diamond inserts at the tile corners (the grout crossings)
    gold = m.obj("Inlay", "GOLD", "Metal", collide=False)
    for i in range(1, n):
        for j in range(1, n):
            gold.cyl((-HW + s * i, -HW + s * j, -0.02), 0.22, 0.05, seg=4)


@model("FloorStone", "building")
def FloorStone(m):
    rng = random.Random(5)
    floor_base(m, "IRON", "Concrete")
    a = m.obj("Stone", "STEEL", "Slate")
    b = m.obj("Stone2", "SILVER", "Slate")
    rows = [(-HW, -2.4), (-2.4, 0.3), (0.3, 2.6), (2.6, HW)]
    for r, (y0, y1) in enumerate(rows):
        x = -HW
        while x < HW - 0.01:
            ln = rng.uniform(1.6, 3.4)
            if HW - (x + ln) < 1.2:
                ln = HW - x
            o = a if rng.random() < 0.55 else b
            h = rng.uniform(0.26, 0.34)
            o.box((x + ln / 2, (y0 + y1) / 2, -h / 2), (ln - 0.1, (y1 - y0) - 0.1, h), bevel=0.13)
            x += ln


@model("FloorStraw", "building")
def FloorStraw(m):
    rng = random.Random(9)
    floor_base(m, "WOODD", "Wood")
    bed = m.obj("Straw", "STRAW", "Sand")
    bed.box((0, 0, -0.16), (10.0, 10.0, 0.16), bevel=0.0)
    stalk = m.obj("Stalks", "STRAW", "Wood", collide=False)
    dark = m.obj("Stalks2", "WOODL", "Wood", collide=False)
    # soft clumps (low mounds) inside the tile
    for k in range(7):
        x, y = rng.uniform(-3.8, 3.8), rng.uniform(-3.8, 3.8)
        bed.ico((x, y, -0.08), rng.uniform(0.9, 1.5), subdiv=1,
                scale=(1.0, rng.uniform(0.6, 1.0), 0.14), rot=(0, 0, rng.uniform(0, 180)))
    # loose stalks lying around
    for k in range(70):
        a = rng.uniform(0, TAU)
        L = rng.uniform(0.7, 1.5)
        mx = 4.9 - abs(math.cos(a)) * L / 2
        my = 4.9 - abs(math.sin(a)) * L / 2
        x, y = rng.uniform(-mx, mx), rng.uniform(-my, my)
        o = stalk if rng.random() < 0.65 else dark
        z = rng.uniform(0.02, 0.1)
        p = (x - math.cos(a) * L / 2, y - math.sin(a) * L / 2, z)
        q = (x + math.cos(a) * L / 2, y + math.sin(a) * L / 2, z + rng.uniform(-0.04, 0.06))
        o.beam(p, q, 0.09, 0.07, bevel=0.0)


# ================================================================ roof
S = 0.42            # roof pitch (rise per run)
EAVE = 52.0         # half width at the fascia face
DECK = 1.0          # vertical thickness of the roof boards
SH = 0.22           # shingle thickness
_SLOPE_N = math.hypot(1, S)


def z_under(x):
    return (50.0 - abs(x)) * S


def z_deck(x):
    return z_under(x) + DECK


def z_deck_smooth(x):
    # ridge rounded over a couple of studs so the snow crest is soft
    return 50.0 * S - S * (math.sqrt(x * x + 4.0) - 2.0) + DECK


SNOW_T = 1.75


# the snow hangs over the shingles in rounded lobes of uneven width (sum = 10,
# so the pattern repeats exactly per section); cusps sit between lobes
LOBES = [(3.1, 2.6), (2.0, 1.4), (2.8, 2.2), (2.1, 1.6)]  # (width along Y, reach down-slope)
SNOW_BASE = 46.2


def _lobe(y):
    t = (y + HW) % 10.0
    for (w, a) in LOBES:
        if t <= w + 1e-9:
            return a, t / w
        t -= w
    return LOBES[-1][1], 1.0


def snow_edge(y):
    """Lower edge of the snow blanket (|x|) at depth y."""
    a, u = _lobe(y)
    return SNOW_BASE + a * max(0.0, 1 - (1 - 2 * u) ** 2) ** 0.55


def snow_ys():
    ys = []
    y = -HW
    for (w, a) in LOBES:
        for u in (0.0, 0.1, 0.25, 0.4, 0.5, 0.6, 0.75, 0.9):
            ys.append(y + w * u)
        y += w
    ys.append(HW)
    return ys


def snow_thick(x, y):
    a, u = _lobe(y)
    bump = max(0.0, 1 - (1 - 2 * u) ** 2) * a / 2.6
    k = smooth01((abs(x) - 42.0) / 4.0)  # lobes swell only near the edge
    return SNOW_T * (1 + 0.16 * bump * k + 0.05 * math.sin(abs(x) * 0.42 + 1.0))


def roof_snow_ring(y, sx_list=(-1, 1), shrink=1.0, lift=0.0):
    """Closed cross-section of the snow blanket at depth y (list of (x,z))."""
    pts = []
    nose = 6
    xe = snow_edge(y)
    # right side: ridge -> edge (top), nose down; then left mirrored; bottom closes
    right = []
    xs = [0.0, 1.5, 3.5, 7.0, 12.0, 18.0, 25.0, 32.0, 38.0, 42.0,
          xe - 2.9, xe - 1.6, xe - 0.6, xe]
    for x in xs:
        t = snow_thick(x, y) * shrink
        right.append((x, z_deck_smooth(x) + SH + t + lift))
    tx, tz = 1 / _SLOPE_N, -S / _SLOPE_N
    nx, nz = S / _SLOPE_N, 1 / _SLOPE_N
    t = snow_thick(xe, y) * shrink
    pe = (xe, z_deck(xe) + SH)
    c = (pe[0] + nx * t * 0.5, pe[1] + nz * t * 0.5)
    a, b = t * 0.62, t * 0.5
    for k in range(1, nose + 1):
        th = math.pi / 2 - math.pi * k / nose
        right.append((c[0] + tx * a * math.cos(th) + nx * b * math.sin(th),
                      c[1] + tz * a * math.cos(th) + nz * b * math.sin(th) + lift))
    left = [(-x, z) for (x, z) in reversed(right[1:])]
    top = left + right
    # bottom (hidden in the shingles): edge right -> ridge -> edge left
    bottom = [(xe * 0.6, z_deck(xe * 0.6) + SH - 0.12), (0.0, z_deck(0) + SH - 0.15),
              (-xe * 0.6, z_deck(xe * 0.6) + SH - 0.12)]
    pts = top + bottom
    return pts


def shingle_row(o, side, b_top, rows_len, tab, pitch, phase, c_off, y0=-HW, y1=HW):
    """One fish-scale shingle strip lying on the deck along Y.
    side: +1 right slope, -1 left. b_top: distance along the slope from the
    ridge to the strip's top edge."""
    tx, tz = side / _SLOPE_N, -S / _SLOPE_N
    nx, nz = side * S / _SLOPE_N, 1 / _SLOPE_N
    # point on deck surface at slope distance b from the ridge line (x=0)
    origin = (0.0, 0.0, z_deck(0.0))
    poly = [(y0, 0.0), (y1, 0.0)]
    # scalloped bottom from y1 back to y0
    bot = []
    nt = int(round((y1 - y0) / pitch))
    for k in range(nt, -1, -1):
        pass
    ys = []
    steps = 4
    total = int(round((y1 - y0) / pitch * steps))
    for i in range(total, -1, -1):
        y = y0 + (y1 - y0) * i / total
        u = ((y - y0 - phase) / pitch) % 1.0
        d = rows_len + tab * math.sqrt(max(0.0, 1 - (2 * u - 1) ** 2))
        ys.append((y, d))
    poly += [(y, d) for (y, d) in ys]
    # build: a -> Y, b -> down-slope distance (offset by b_top), c -> normal
    O = (origin[0] + tx * b_top, 0.0, origin[2] + tz * b_top)
    prism_pts(o, poly, (0, 1, 0), (tx, 0, tz), (nx, 0, nz), O, c_off, c_off + SH)


@model("RoofSection", "building")
def RoofSection(m):
    roof = m.obj("Roof", "TRED", "SmoothPlastic")
    deck = m.obj("Deck", "WOOD", "WoodPlanks")
    trim = m.obj("Trim", "WOODD", "Wood")
    snow = m.obj("Snow", "SNOW", "Snow")
    ice = m.obj("Icicles", "ICE", "Ice", collide=False)
    L = math.hypot(EAVE - 0.3, (EAVE - 0.3) * S)
    for sx in (-1, 1):
        # roof boards: one slab per slope, full 10 deep (no bevel: tiles flush)
        a = (0.0, 0.0, z_under(0) + DECK / 2)
        b = (sx * (EAVE - 0.3), 0.0, z_under(EAVE - 0.3) + DECK / 2)
        deck.beam(a, b, 2 * HW, DECK / _SLOPE_N * 1.0, bevel=0.0, up=(sx * S, 0, 1))
        # fish-scale shingles from just under the snow line down to the eave
        b_eave = (EAVE - 0.3) * _SLOPE_N
        rows = 8
        step = 1.05
        for k in range(rows):
            bt = b_eave - 0.55 - step * (rows - k)
            shingle_row(roof, sx, bt, 0.6, 0.55, 1.25, 0.625 * (k % 2), 0.02 + 0.03 * k)
        # fascia board + bead + rafter tails, ridge beam
        fz0 = z_under(EAVE) - 0.55
        fz1 = z_deck(EAVE) + 0.35
        trim.box((sx * (EAVE - 0.2), 0, (fz0 + fz1) / 2), (0.42, 2 * HW, fz1 - fz0), bevel=0.0)
        trim.box((sx * (EAVE - 0.05), 0, fz0 + 0.12), (0.4, 2 * HW, 0.24), bevel=0.0)
        for y in (-2.5, 2.5):
            p = (sx * (EAVE - 0.45), y, z_under(EAVE - 0.45) - 0.4)
            q = (sx * 1.0, y, z_under(1.0) - 0.4)
            trim.beam(p, q, 0.6, 0.8, bevel=0.06, up=(sx * S, 0, 1))
    trim.box((0, 0, z_under(0) - 0.45), (1.2, 2 * HW, 1.0), bevel=0.0)
    # snow blanket: lofted along Y, lumps periodic over 10 studs
    rings = [[(x, y, z) for (x, z) in roof_snow_ring(y)] for y in snow_ys()]
    loft(snow, rings)
    # icicles under the fascia (pattern repeats every section, so keep it irregular)
    rng = random.Random(77)
    for sx in (-1, 1):
        ys = [-4.3, -3.1, -2.4, -1.0, 0.2, 1.1, 2.6, 3.3, 4.4]
        for y in ys:
            Lc = rng.choice([0.7, 1.0, 1.4, 1.9, 2.4])
            icicle(ice, sx * (EAVE - 0.1), y + rng.uniform(-0.15, 0.15), z_under(EAVE) - 0.5, Lc,
                   r=0.2 + 0.03 * Lc)
    m.extra["Pitch"] = S
    m.extra["Depth"] = 10
    m.extra["Count"] = 15


@model("RoofGable", "building")
def RoofGable(m):
    wall = m.obj("Wall", "CREAM", "Plaster")
    tim = m.obj("Timber", "WOODD", "Wood")
    snow = m.obj("Snow", "SNOW", "Snow")
    xw = 50.6
    # plaster triangle (under the roof underside)
    prism_xz(wall, [(-xw, 0.0), (xw, 0.0), (0.0, z_under(0) + 0.3)], -T2, T2)
    # outside timbers: sole beam, posts on the 10-grid, collar, braces
    y = sum(TIMB_OUT) / 2
    dy = TIMB_OUT[1] - TIMB_OUT[0]
    tim.box((0, y, 0.35), (2 * xw, dy, 0.7), bevel=0.06)
    for x in (-40, -30, -20, -10, 10, 20, 30, 40):
        top = z_under(x) - 0.2
        tim.box((x, y, (0.7 + top) / 2), (0.6, dy, top - 0.7), bevel=0.05)
    tim.box((0, y, 10.2), (0.8, dy, 20.0), bevel=0.05)  # king post (round window sits on it)
    zc = 9.0
    tim.box((0, y, zc), (2 * (50 - zc / S) - 1.0, dy, 0.6), bevel=0.05)  # collar beam
    for sx in (-1, 1):
        for (xa, xb) in ((10, 20), (30, 40)):
            ta = z_under(xa) if z_under(xa) < zc else zc
            tbeam(tim, (sx * xa, 0.7), (sx * xb, zc - 0.3), 0.45)
            tbeam(tim, (sx * xb, 0.7), (sx * xa, min(zc, z_under(xa)) - 0.3), 0.45)
        tbeam(tim, (sx * 10, zc + 0.3), (sx * 20, z_under(20) - 0.3), 0.45)
        tbeam(tim, (sx * 20, zc + 0.3), (sx * 10, z_under(10) - 0.3), 0.45)
    # bargeboards along both slopes, standing proud of the roof profile
    for sx in (-1, 1):
        a = (0.0, 0.55, z_under(0) + 0.6)
        b = (sx * (EAVE + 0.2), 0.55, z_under(EAVE + 0.2) + 0.6)
        tim.beam(a, b, 2.6, 0.9, bevel=0.08, up=(0, 1, 0))
        # gingerbread drops under the bargeboard
        for k in range(1, 26):
            x = sx * k * 2.0
            if abs(x) > EAVE - 0.5:
                break
            zt = z_under(x) - 0.6
            tim.cone((x, 0.75, zt - 0.35), 0.28, 0.7, seg=6)
            tim.ico((x, 0.75, zt - 0.8), 0.2, subdiv=1)
    # snow on the bargeboards (continues the roof blanket over the gable end)
    rings = []
    for j, (yy, sh) in enumerate([(-0.3, 1.0), (0.4, 1.0), (0.85, 0.82), (1.05, 0.45)]):
        ring = []
        for (x, z) in roof_snow_ring(HW):
            # pull the ring toward the bargeboard top as it rounds off
            zb = z_deck_smooth(x) + SH
            ring.append((x * (1 - 0.01 * (1 - sh)), yy, zb + (z - zb) * sh))
        rings.append(ring)
    loft(snow, rings)
    # round window (warm glow) with frame, cross muntins and a wreath around it
    zc_w = 13.6
    rw = 3.0
    glow = m.obj("Glow", "WARM", "Neon")
    glow.cyl((0, T2 + 0.05, zc_w), rw, 0.12, seg=24, axis="Y")
    glow.cyl((0, -T2 - 0.05, zc_w), rw, 0.12, seg=24, axis="Y")
    tim.torus((0, T2 + 0.2, zc_w), rw + 0.25, 0.4, seg=24, seg_minor=6, axis="Y")
    tim.torus((0, -T2 - 0.2, zc_w), rw + 0.25, 0.35, seg=24, seg_minor=6, axis="Y")
    tim.box((0, T2 + 0.15, zc_w), (0.36, 0.3, 2 * rw), bevel=0.05)
    tim.box((0, T2 + 0.15, zc_w), (2 * rw, 0.3, 0.36), bevel=0.05)
    wr = m.obj("Wreath", "HOLLY", collide=False)
    bow = m.obj("Bow", "TRED", collide=False)
    wreath(wr, bow, bow, (0, zc_w), rw + 1.15, 0.85, T2 + 0.3, n=22, seed=3, bow_scale=1.6)
    # gold star finial on the apex
    star = m.obj("Star", "GOLD", "Foil")
    pts = []
    for k in range(10):
        a = math.pi / 2 + TAU * k / 10
        rr = 2.3 if k % 2 == 0 else 0.98
        pts.append((rr * math.cos(a), 25.3 + rr * math.sin(a)))
    prism_xz(star, pts, 0.15, 1.05, bevel=0.1)
    tim.cyl((0, 0.6, 23.0), 0.3, 1.4, seg=8)
    # inside face: the hall sees a timber truss, not a blank triangle
    yi = -T2 - 0.17
    tim.box((0, yi, 0.4), (2 * xw, 0.34, 0.8), bevel=0.06)
    for sx in (-1, 1):
        tim.beam((sx * xw, yi, 0.3), (0, yi, z_under(0) - 0.3), 1.0, 0.34, bevel=0.08,
                 up=(0, 1, 0))
        for x in (20.0, 38.0):
            tim.box((sx * x, yi, (0.8 + z_under(x)) / 2), (0.7, 0.34, z_under(x) - 0.8), bevel=0.06)
        tim.beam((sx * 20.6, yi, 6.0), (sx * 26.0, yi, z_under(26.0) - 0.3), 0.5, 0.3, bevel=0.05,
                 up=(0, 1, 0))
        tim.beam((sx * 19.4, yi, 6.0), (sx * 14.0, yi, 8.7), 0.5, 0.3, bevel=0.05, up=(0, 1, 0))
    tim.box((0, yi, 9.0), (2 * (50 - 9.0 / S) - 0.6, 0.34, 0.7), bevel=0.06)
    tim.box((0, yi, 4.9), (0.8, 0.34, 8.2), bevel=0.06)
    tim.box((0, yi, (zc_w + 3.6 + z_under(0)) / 2), (0.8, 0.34, z_under(0) - zc_w - 3.6), bevel=0.06)
    m.anchor("Window", (0, T2 + 0.2, zc_w))


# ================================================================ doors
@model("BigDoorLeaf", "building")
def BigDoorLeaf(m):
    W, H, D = 40.0, 20.0, 1.5
    leaf = m.obj("Leaf", "TRED", "WoodPlanks")
    fr = m.obj("Frame", "WHITE", "SmoothPlastic")  # painted white battens: red barn doors
    iron = m.obj("Iron", "IRON", "Metal")
    # vertical planks
    n = 16
    pw = W / n
    rng = random.Random(4)
    for i in range(n):
        x = -W / 2 + pw * (i + 0.5)
        leaf.box((x, 0, H / 2), (pw - 0.08, 0.9, H - 0.1 + rng.uniform(-0.04, 0.0)), bevel=0.1)
    # frame battens on the outside face: border, mid rail, X braces
    yf = 0.45 + 0.2
    fr.box((0, yf, H - 0.6), (W, 0.4, 1.2), bevel=0.1)
    fr.box((0, yf, 0.6), (W, 0.4, 1.2), bevel=0.1)
    fr.box((0, yf, 9.5), (W, 0.4, 1.1), bevel=0.1)
    for sx in (-1, 1):
        fr.box((sx * (W / 2 - 0.6), yf, H / 2), (1.2, 0.4, H), bevel=0.1)
    fr.box((0, yf, 5.05), (1.0, 0.4, 7.8), bevel=0.1)
    for sx in (-1, 1):
        fr.beam((sx * 19.0, yf, 1.2), (sx * 0.6, yf, 8.9), 1.0, 0.4, bevel=0.08, up=(0, 1, 0))
        fr.beam((sx * 19.0, yf, 8.9), (sx * 0.6, yf, 1.2), 1.0, 0.4, bevel=0.08, up=(0, 1, 0))
    # inside face battens (the doors are seen from inside too)
    for z in (0.6, 9.5, H - 0.6):
        fr.box((0, -0.65, z), (W, 0.4, 1.1), bevel=0.1)
    for sx in (-1, 1):
        fr.beam((sx * 19.0, -0.65, 10.1), (sx * 0.6, -0.65, H - 1.2), 1.0, 0.4, bevel=0.08,
                up=(0, 1, 0))
    # iron straps with rivets, and a big ring pull at the meeting stile
    for z in (3.0, 16.8):
        iron.box((0, yf + 0.25, z), (W - 1.0, 0.14, 0.7), bevel=0.04)
        for x in range(-18, 19, 3):
            iron.ico((x, yf + 0.36, z), 0.16, subdiv=1)
        for sx in (-1, 1):  # spear ends
            iron.cyl((sx * (W / 2 - 0.5), yf + 0.25, z), 0.55, 0.14, seg=4, axis="Y")
    for sx in (-1, 1):
        iron.cyl((sx * 17.5, yf + 0.3, 11.2), 0.42, 0.2, seg=10, axis="Y")
        iron.torus((sx * 17.5, yf + 0.45, 10.5), 0.75, 0.13, seg=14, seg_minor=5, axis="Y")
    # big wreath (upper panel)  -> part Wreath/Bow so code can show it on one leaf only
    wr = m.obj("Wreath", "HOLLY", collide=False)
    bow = m.obj("Bow", "TRED", "Fabric", collide=False)
    berry = m.obj("Berries", "DRED", collide=False)
    wreath(wr, bow, berry, (0, 14.6), 2.6, 1.0, yf + 0.25, n=18, seed=12, bow_scale=1.3)
    # snowflake sign (lower panel crossing): round wooden plaque + white snowflake
    sign = m.obj("Sign", "WOODL", "Wood")
    sign.cyl((0, yf + 0.35, 5.05), 2.1, 0.3, seg=20, axis="Y", bevel=0.08)
    fr.torus((0, yf + 0.5, 5.05), 2.1, 0.16, seg=20, seg_minor=5, axis="Y")
    flake = m.obj("Snowflake", "WHITE")
    for k in range(6):
        a = TAU * k / 6 + math.pi / 2
        ca, sa = math.cos(a), math.sin(a)
        p = (0, yf + 0.55, 5.05)
        q = (1.6 * ca, yf + 0.55, 5.05 + 1.6 * sa)
        flake.beam(p, q, 0.24, 0.12, bevel=0.03, up=(0, 1, 0))
        for side in (-1, 1):
            b0 = (0.95 * ca, yf + 0.55, 5.05 + 0.95 * sa)
            ab = a + side * 0.75
            b1 = (b0[0] + 0.5 * math.cos(ab), yf + 0.55, b0[2] + 0.5 * math.sin(ab))
            flake.beam(b0, b1, 0.18, 0.12, bevel=0.03, up=(0, 1, 0))
    flake.cyl((0, yf + 0.58, 5.05), 0.3, 0.14, seg=6, axis="Y")
    # hinge points on the outer face, bottom corners: a leaf can swing outward about either
    m.anchor("HingeL", (-W / 2, 0.75, 0))
    m.anchor("HingeR", (W / 2, 0.75, 0))
    m.meta["optionalParts"] = {"wreathLeaf": ["Wreath", "Bow", "Berries"],
                               "signLeaf": ["Sign", "Snowflake"]}


@model("DoorFrame", "building")
def DoorFrame(m):
    fr = m.obj("Frame", "WOODD", "Wood")
    st = m.obj("Stone", "STEEL", "Slate")
    st2 = m.obj("Stone2", "SILVER", "Slate")
    snow = m.obj("Snow", "SNOW", "Snow")
    sign = m.obj("Sign", "HOLLY", "SmoothPlastic")
    gold = m.obj("Trim", "GOLD", "Metal")
    gar = m.obj("Garland", "TGREEN", "Grass", collide=False)
    lights = m.obj("Lights", "WARM", "Neon", collide=False)
    bows = m.obj("Bows", "TRED", "Fabric", collide=False)
    for sx in (-1, 1):
        x = sx * 41.0
        # stone plinth (inner faces flush with the 80-wide opening: the leaves close clean)
        st.box((sx * 41.5, 0, 0.8), (3.0, 3.4, 1.6), bevel=0.16)
        st2.box((sx * 41.35, 0, 2.3), (2.7, 3.1, 1.4), bevel=0.16)
        # post with chamfers, bands and a capital
        fr.box((x, 0, 11.5), (2.0, 2.6, 17.6), bevel=0.25)
        for z in (6.0, 13.0):
            fr.box((sx * 41.15, 0, z), (2.3, 2.9, 0.45), bevel=0.12)
        fr.box((sx * 41.25, 0, 19.6), (2.5, 3.0, 0.8), bevel=0.14)
        # outer knee brace (outside the opening, so the leaves can slide)
        fr.beam((x + sx * 0.8, 1.0, 15.0), (x + sx * 3.2, 1.0, 20.2), 0.8, 0.8, bevel=0.08,
                up=(0, 1, 0))
        snow.ico((x, 0.1, 22.7), 1.5, subdiv=2, scale=(1.0, 1.15, 0.32))
    # header beam
    fr.box((0, 0, 21.2), (85.0, 2.4, 2.4), bevel=0.2)
    fr.box((0, 0.2, 20.2), (82.0, 2.0, 0.3), bevel=0.08)
    snow_bar(snow, -42.4, 42.4, -1.2, 22.38, 2.7, 0.55, n=40, seed=17, lump=0.22, taper=1.2,
             droop=0.25, back=0.5)
    # sign board with a gold border, mounted on the header, snow on top
    sw, sz0, sz1 = 15.0, 20.6, 24.0
    sign.box((0, 1.4, (sz0 + sz1) / 2), (2 * sw, 0.4, sz1 - sz0), bevel=0.12)
    gold.box((0, 1.65, sz1 - 0.12), (2 * sw + 0.4, 0.2, 0.3), bevel=0.05)
    gold.box((0, 1.65, sz0 + 0.12), (2 * sw + 0.4, 0.2, 0.3), bevel=0.05)
    for sx in (-1, 1):
        gold.box((sx * (sw + 0.05), 1.65, (sz0 + sz1) / 2), (0.3, 0.2, sz1 - sz0 + 0.1), bevel=0.05)
        gold.cyl((sx * (sw + 0.05), 1.72, sz1 - 0.1), 0.35, 0.18, seg=10, axis="Y")
        gold.cyl((sx * (sw + 0.05), 1.72, sz0 + 0.1), 0.35, 0.18, seg=10, axis="Y")
        # rounded sign ears
        sign.cyl((sx * (sw + 0.9), 1.4, (sz0 + sz1) / 2), 1.6, 0.36, seg=14, axis="Y")
        gold.torus((sx * (sw + 0.9), 1.62, (sz0 + sz1) / 2), 1.6, 0.13, seg=14, seg_minor=4,
                   axis="Y")
        # holly sprigs on the ears
        holly_sprig(gar, bows, (sx * (sw + 0.9), 1.65, (sz0 + sz1) / 2), scale=1.1,
                    rot_deg=-sx * 20)
    snow_bar(snow, -sw - 0.2, sw + 0.2, 1.15, sz1 - 0.02, 0.75, 0.45, n=18, seed=23, lump=0.25,
             taper=1.0, droop=0.3)
    # garland swags along the header front with warm bulbs and red bows
    swags = 4
    for sx in (-1, 1):
        x0s, x1s = sx * 41.0, sx * (sw + 2.8)
        for k in range(swags):
            a = x0s + (x1s - x0s) * k / swags
            b = x0s + (x1s - x0s) * (k + 1) / swags
            pts = []
            for i in range(9):
                t = i / 8
                pts.append((a + (b - a) * t, 1.45, 21.75 - 0.85 * math.sin(math.pi * t)))
            gar.sweep(pts, 0.36, seg=6)
            for i in (1, 3, 5, 7):
                t = i / 8
                lights.ico((a + (b - a) * t, 1.85, 21.75 - 0.85 * math.sin(math.pi * t) - 0.25), 0.22,
                           subdiv=1)
            bows.ico((a, 1.85, 21.85), 0.32, subdiv=1)
            for side in (-1, 1):
                bows.ico((a + side * 0.4, 1.8, 21.95), 0.32, subdiv=1, scale=(1.3, 0.6, 0.8))
    m.anchor("SignFace", (0, 1.62, (sz0 + sz1) / 2))
    m.extra["OpeningWidth"] = 80
    m.extra["OpeningHeight"] = 20


run_set("Workshop")
