"""Set "Outdoor" (artist-buildings): the snowy North Pole around the plots,
plus decor lights and hay used inside the hall.

Origins are the ground centre unless a docstring says otherwise. Front = +Y.
"""
import sys
import os
import math
import random

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
from swt3d import model, run_set, PAL, rx, ry, rz  # noqa: E402,F401
import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

TAU = 2 * math.pi


# ================================================================ helpers
def loft(o, rings, closed_ring=True, cap_start=True, cap_end=True):
    """Skin equal-length vertex rings (lists of xyz). Rings that collapse to a
    point (apex) are merged into a fan by remove_doubles."""
    tmp = bmesh.new()
    vr = [[tmp.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    for k in range(len(vr) - 1):
        a, b = vr[k], vr[k + 1]
        for i in range(n if closed_ring else n - 1):
            j = (i + 1) % n
            tmp.faces.new((a[i], a[j], b[j], b[i]))
    if closed_ring and cap_start:
        tmp.faces.new(vr[0])
    if closed_ring and cap_end:
        tmp.faces.new(list(reversed(vr[-1])))
    bmesh.ops.remove_doubles(tmp, verts=tmp.verts, dist=1e-5)
    # drop faces made degenerate by collapsed rings
    bad = [f for f in tmp.faces if f.calc_area() < 1e-9]
    if bad:
        bmesh.ops.delete(tmp, geom=bad, context="FACES_ONLY")
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    o._merge(tmp, Matrix.Identity(4), "cyl:Z", 1.0)
    return o


def smooth01(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def prism_xz(o, poly, y0, y1, bevel=0.0, z_off=0.0, x_off=0.0):
    """Polygon [(x,z),...] in the XZ plane, extruded y0..y1 (faces +Y)."""
    tmp = bmesh.new()
    lo = [tmp.verts.new((x + x_off, y0, z + z_off)) for x, z in poly]
    hi = [tmp.verts.new((x + x_off, y1, z + z_off)) for x, z in poly]
    n = len(poly)
    tmp.faces.new(lo)
    tmp.faces.new(list(reversed(hi)))
    for i in range(n):
        j = (i + 1) % n
        tmp.faces.new((lo[j], lo[i], hi[i], hi[j]))
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    if bevel:
        bmesh.ops.bevel(tmp, geom=list(tmp.edges), offset=bevel, segments=1, profile=0.5,
                        affect="EDGES", clamp_overlap=True)
    o._merge(tmp, Matrix.Identity(4), "box", 1.0)
    return o


def star_poly(R, r, n=5, cx=0.0, cz=0.0, rot=90.0):
    pts = []
    for k in range(2 * n):
        a = math.radians(rot) + TAU * k / (2 * n)
        rr = R if k % 2 == 0 else r
        pts.append((cx + rr * math.cos(a), cz + rr * math.sin(a)))
    return pts


def frames_along(pts):
    """Parallel-transport frames along a polyline: list of (p, t, n1, n2)."""
    P = [Vector(p) for p in pts]
    out = []
    t0 = (P[1] - P[0]).normalized()
    up = Vector((0, 0, 1)) if abs(t0.z) < 0.9 else Vector((1, 0, 0))
    n1 = t0.cross(up).normalized()
    for i, p in enumerate(P):
        if i == 0:
            t = t0
        elif i == len(P) - 1:
            t = (P[-1] - P[-2]).normalized()
        else:
            t = (P[i + 1] - P[i - 1]).normalized()
        n1 = (n1 - t * n1.dot(t)).normalized()
        n2 = t.cross(n1).normalized()
        out.append((p, t, n1, n2))
    return out


def striped_tube(oa, ob, pts, r, seg=8, turns_per_stud=0.8, phase=0.0, cap=True):
    """Candy-cane tube: helical stripes, faces split between oa (white) and ob (red)."""
    fr = frames_along(pts)
    rings = []
    s = 0.0
    prev = None
    for (p, t, n1, n2) in fr:
        if prev is not None:
            s += (p - prev).length
        prev = p
        rings.append(([p + (n1 * math.cos(TAU * j / seg) + n2 * math.sin(TAU * j / seg)) * r
                       for j in range(seg)], s))
    va, fa, vb, fb = [], [], [], []
    for k in range(len(rings) - 1):
        (ra, sa), (rb, sb) = rings[k], rings[k + 1]
        for j in range(seg):
            jj = (j + 1) % seg
            v = (j + 0.5) / seg + (sa + sb) / 2 * turns_per_stud + phase
            red = (v % 1.0) < 0.42
            verts, faces = (vb, fb) if red else (va, fa)
            base = len(verts)
            verts.extend([tuple(ra[j]), tuple(ra[jj]), tuple(rb[jj]), tuple(rb[j])])
            faces.append([base, base + 1, base + 2, base + 3])
    if cap:
        for (ring, _) in (rings[0], rings[-1]):
            base = len(va)
            va.extend([tuple(v) for v in ring])
            fa.append(list(range(base, base + seg)))
    if va:
        oa.mesh(va, fa)
    if vb:
        ob.mesh(vb, fb)


def snow_mound(o, cx, cy, rx_, ry_, h, seed=1, rings=6, seg=18, lumps=0.18, z0=-0.2,
               skew=(0.0, 0.0), crest=0.0):
    """Lumpy snow mound as a polar heightfield (one clean surface + flat bottom).
    skew moves the peak; crest sharpens one side into a wind cornice."""
    rng = random.Random(seed)
    terms = [(k, rng.uniform(0.3, 1.0) / k, rng.uniform(0, TAU)) for k in (2, 3, 5)]
    edge = [1 + 0.12 * sum(a * math.cos(k * TAU * j / seg + ph) for (k, a, ph) in terms)
            for j in range(seg)]
    rs = []
    for i in range(rings + 1):
        u = i / rings  # 0 = rim, 1 = top
        ring = []
        for j in range(seg):
            a = TAU * j / seg
            rr = (1 - u) ** 0.9 * edge[j]
            x = cx + rr * rx_ * math.cos(a) + skew[0] * u
            y = cy + rr * ry_ * math.sin(a) + skew[1] * u
            lump = 1 + lumps * math.sin(3 * a + 2.0 * u + seed) * math.sin(math.pi * u)
            hz = h * (1 - (1 - u) ** 2) * lump
            if crest and math.cos(a) > 0:
                hz *= 1 + crest * math.cos(a) * math.sin(math.pi * u)
            ring.append((x, y, z0 + hz if i > 0 else z0))
        rs.append(ring)
    loft(o, rs, cap_start=True, cap_end=False)


def tier(o, z0, H, R, n=14, rot=0.0, droop=0.45, under=0.5, seed=0):
    """A stylised pine tier: star-edged skirt with drooping tips and an
    underside going back to the trunk; apex at z0+H."""
    rng = random.Random(seed)
    jit = [rng.uniform(0.92, 1.08) for _ in range(n)]
    rings = []
    hs = [(-1, 0.0), (0, 0.0), (1, 0.16), (2, 0.42), (3, 0.72), (4, 1.0)]
    for (kind, h) in hs:
        ring = []
        for i in range(n):
            a = math.radians(rot) + TAU * i / n
            tip = i % 2 == 0
            if kind == -1:  # underside, tucked in toward the trunk
                rr = R * under
                z = z0 + H * 0.12
            else:
                prof = (1 - h) ** 0.85
                rr = R * prof * (1.0 if tip else 0.78) * jit[i]
                z = z0 + H * h
                if h == 0.0:
                    z -= droop * (1.0 if tip else 0.25)
                elif h < 0.2:
                    z -= droop * 0.3 * (1.0 if tip else 0.0)
            if h == 1.0:
                rr = 0.0
            ring.append((rr * math.cos(a), rr * math.sin(a), z))
        rings.append(ring)
    loft(o, rings, cap_start=True, cap_end=False)


def tier_snow(o, z0, H, R, n=14, rot=0.0, h_edge=0.45, seed=0, cover=1.0):
    """Snow cap following the tier shape from h_edge up, with drips at the tips."""
    rng = random.Random(seed + 99)
    drip = [(rng.uniform(0.1, 0.22) if i % 2 == 0 else rng.uniform(-0.04, 0.02)) for i in range(n)]
    rings = []
    hs = [0.0, 0.08, 0.4, 0.75, 1.0]
    for k, t in enumerate(hs):
        ring = []
        for i in range(n):
            a = math.radians(rot) + TAU * i / n
            tip = i % 2 == 0
            he = h_edge - drip[i] * cover
            h = he + (1.0 - he) * t
            prof = (1 - h) ** 0.85
            rr = R * prof * (1.0 if tip else 0.78) * 1.06 + 0.14
            z = z0 + H * h + 0.12
            if k == 0:
                rr -= 0.12
                z -= 0.18
            if t == 1.0:
                rr = 0.0
                z += 0.35
            ring.append((rr * math.cos(a), rr * math.sin(a), z))
        rings.append(ring)
    loft(o, rings, cap_start=True, cap_end=False)


def pine(m, tiers, trunk_h, trunk_r, seed=1):
    rng = random.Random(seed)
    bark = m.obj("Trunk", "WOODD", "Wood")
    green = m.obj("Needles", "HOLLY", "SmoothPlastic")
    snow = m.obj("Snow", "SNOW", "Snow")
    bark.lathe([(trunk_r * 1.6, -0.2), (trunk_r * 1.2, 0.3), (trunk_r, 0.9), (trunk_r * 0.8, trunk_h)],
               seg=8)
    for k, (z0, H, R) in enumerate(tiers):
        rot = rng.uniform(0, 360)
        tier(green, z0, H, R, rot=rot, seed=seed * 10 + k, droop=0.35 + 0.05 * R)
        tier_snow(snow, z0, H, R, rot=rot, seed=seed * 10 + k,
                  h_edge=0.38 if k < len(tiers) - 1 else 0.3)
    snow_mound(snow, 0, 0, tiers[0][2] * 0.55, tiers[0][2] * 0.5, 0.55, seed=seed, rings=3,
               seg=14, z0=-0.15)


# ================================================================ nature
@model("PineTree", "nature")
def PineTree(m):
    pine(m, [(1.7, 5.6, 4.1), (4.9, 5.0, 3.2), (7.9, 5.7, 2.3)], 3.0, 0.55, seed=3)


@model("PineTreeTall", "nature")
def PineTreeTall(m):
    pine(m, [(2.2, 8.4, 4.6), (7.6, 7.6, 3.6), (12.6, 8.2, 2.6)], 3.6, 0.65, seed=8)


@model("SnowDrift1", "nature")
def SnowDrift1(m):
    snow = m.obj("Snow", "SNOW", "Snow")
    rock = m.obj("Rock", "STEEL", "Slate")
    snow_mound(snow, 0, 0, 3.0, 2.2, 1.4, seed=2)
    snow_mound(snow, 1.6, -0.9, 1.4, 1.1, 0.9, seed=5, rings=4, seg=14)
    rock.ico((-1.7, 1.1, 0.25), 0.75, subdiv=1, scale=(1.2, 0.9, 0.8), rot=(10, 0, 30))
    rock.ico((-0.8, 1.7, 0.05), 0.42, subdiv=1, scale=(1.1, 1.0, 0.7))
    snow.ico((-1.75, 1.05, 0.72), 0.55, subdiv=2, scale=(1.2, 0.9, 0.35))


@model("SnowDrift2", "nature")
def SnowDrift2(m):
    """A long wind-swept drift with a cornice, a buried fence picket."""
    snow = m.obj("Snow", "SNOW", "Snow")
    wood = m.obj("Wood", "WOODD", "Wood")
    snow_mound(snow, 0, 0, 5.2, 2.1, 2.2, seed=7, rings=7, seg=22, skew=(0.0, 0.5), crest=0.0)
    snow_mound(snow, -3.2, 0.6, 2.0, 1.3, 1.2, seed=9, rings=4, seg=14)
    snow_mound(snow, 3.6, -0.4, 1.8, 1.2, 1.0, seed=4, rings=4, seg=14)
    # an old picket and twigs poking out
    wood.box((2.3, 0.9, 1.6), (0.5, 0.2, 2.6), bevel=0.06, rot=(0, 12, 0))
    wood.cyl((2.0 + 0.3, 0.9, 2.95), 0.26, 0.2, seg=4, axis="Y", rot=(0, 57, 0))
    for (x, y, a, L) in ((-1.5, -0.6, 25, 1.4), (-1.3, -0.7, -20, 1.0), (0.8, 1.2, 35, 0.9)):
        wood.beam((x, y, 1.2), (x + math.sin(math.radians(a)) * L, y, 1.2 + math.cos(math.radians(a)) * L),
                  0.1, 0.1, bevel=0.0)
    snow.ico((2.25, 0.92, 2.95), 0.36, subdiv=1, scale=(1.3, 0.8, 0.5))


@model("SnowDrift3", "nature")
def SnowDrift3(m):
    """A cluster of soft mounds around a little snowy shrub with berries."""
    snow = m.obj("Snow", "SNOW", "Snow")
    shrub = m.obj("Shrub", "HOLLY")
    berry = m.obj("Berries", "TRED", collide=False)
    snow_mound(snow, 0.6, 0.0, 3.4, 2.8, 1.5, seed=13, rings=6, seg=20)
    snow_mound(snow, -2.4, 1.6, 1.8, 1.6, 1.1, seed=17, rings=4, seg=14)
    snow_mound(snow, -1.6, -2.2, 1.6, 1.2, 0.8, seed=19, rings=4, seg=14)
    rng = random.Random(4)
    for k in range(6):
        a = TAU * k / 6
        shrub.ico((-1.0 + 0.7 * math.cos(a), 0.4 + 0.6 * math.sin(a), 1.4 + rng.uniform(0, 0.4)),
                  0.6, subdiv=1, rot=(rng.uniform(0, 40), 0, rng.uniform(0, 90)))
    shrub.ico((-1.0, 0.4, 2.0), 0.7, subdiv=1)
    snow.ico((-1.0, 0.4, 2.45), 0.75, subdiv=2, scale=(1.3, 1.2, 0.4))
    for k in range(7):
        a = TAU * k / 7 + 0.3
        berry.ico((-1.0 + 1.05 * math.cos(a), 0.4 + 0.95 * math.sin(a), 1.6 + 0.3 * math.sin(3 * a)),
                  0.16, subdiv=1)


# ================================================================ props
@model("CandyFence", "prop")
def CandyFence(m):
    """10-stud fence module, tiles along X. The end canes hook outward, so two
    neighbouring modules make a candy-cane heart at every seam."""
    white = m.obj("Candy", "WHITE")
    red = m.obj("Stripes", "TRED")
    snow = m.obj("Snow", "SNOW", "Snow")
    rope = m.obj("Garland", "TGREEN", "Grass", collide=False)
    bows = m.obj("Bows", "DRED", "Fabric", collide=False)
    r = 0.17
    R = 0.42
    for sx in (-1, 1):
        x = sx * (5.0 - 2 * R)  # hook tips land on the seam: neighbours make a heart
        pts = [(x, 0, -0.2), (x, 0, 1.4), (x, 0, 2.45)]
        for k in range(1, 9):
            a = math.pi * k / 8
            pts.append((x + sx * (R - R * math.cos(a)), 0, 2.45 + R * math.sin(a)))
        pts.append((x + sx * 2 * R, 0, 2.05))
        striped_tube(white, red, pts, r, seg=8, turns_per_stud=0.9, phase=0.25 * sx)
        snow.ico((x, 0, 0.0), 0.55, subdiv=2, scale=(1.1, 1.0, 0.5))
    # centre post: striped stick with a peppermint candy on top
    striped_tube(white, red, [(0, 0, -0.2), (0, 0, 1.0), (0, 0, 2.1)], r * 1.05, seg=8,
                 turns_per_stud=0.9)
    white.cyl((0, 0, 2.55), 0.62, 0.3, seg=16, axis="Y", bevel=0.08)
    for k in range(6):  # peppermint swirl wedges
        a0 = TAU * k / 6 + 0.25
        a1 = a0 + TAU / 12
        poly = [(0.0, 0.0)] + [(0.56 * math.cos(a0 + (a1 - a0) * t / 3), 0.56 * math.sin(a0 + (a1 - a0) * t / 3))
                               for t in range(4)]
        for yy in (0.16, -0.16):
            prism_xz(red, poly, yy - 0.02 if yy > 0 else yy - 0.02, yy + 0.02 if yy > 0 else yy + 0.02,
                     z_off=2.55)
    snow.ico((0, 0, 2.95), 0.36, subdiv=2, scale=(1.3, 0.7, 0.45))
    snow.ico((0, 0, 0.0), 0.5, subdiv=2, scale=(1.1, 1.0, 0.5))
    # top rail: a striped candy stick running the full module (stripes repeat per 10)
    striped_tube(white, red, [(-5.0, 0, 1.95), (0.0, 0, 1.95), (5.0, 0, 1.95)], 0.12, seg=8,
                 turns_per_stud=1.0, cap=False)
    # garland swags between the posts with little bows
    for (a, b) in ((-(5.0 - 2 * R), 0.0), (0.0, 5.0 - 2 * R)):
        pts = [(a + (b - a) * t / 8, 0.05, 1.35 - 0.45 * math.sin(math.pi * t / 8)) for t in range(9)]
        rope.sweep(pts, 0.16, seg=6)
        mx = (a + b) / 2
        bows.ico((mx, 0.2, 0.95), 0.14, subdiv=1)
        for side in (-1, 1):
            bows.ico((mx + side * 0.2, 0.18, 1.0), 0.17, subdiv=1, scale=(1.3, 0.6, 0.8))
    m.anchor("Left", (-5, 0, 0))
    m.anchor("Right", (5, 0, 0))


@model("LampPost", "prop")
def LampPost(m):
    iron = m.obj("Iron", "IRON", "Metal")
    glass = m.obj("Glass", "GLASS", "Glass", collide=False)
    bulb = m.obj("Bulb", "WARM", "Neon", collide=False)
    ribbon = m.obj("Ribbon", "TRED", "SmoothPlastic")
    snow = m.obj("Snow", "SNOW", "Snow")
    holly = m.obj("Holly", "HOLLY", collide=False)
    # stepped octagonal base and fluted pole
    iron.lathe([(0.95, 0.0), (0.95, 0.35), (0.75, 0.45), (0.75, 0.8), (0.5, 0.95), (0.32, 1.25),
                (0.24, 1.6)], seg=8)
    iron.cyl((0, 0, 4.4), 0.2, 5.8, seg=8)
    iron.cyl((0, 0, 3.0), 0.3, 0.25, seg=8, bevel=0.05)
    iron.lathe([(0.2, 7.0), (0.34, 7.3), (0.5, 7.55), (0.55, 7.65)], seg=8)
    # ladder bar
    iron.box((0, 0, 6.6), (1.6, 0.14, 0.14), bevel=0.03)
    for sx in (-1, 1):
        iron.ico((sx * 0.82, 0, 6.6), 0.13, subdiv=1)
    # lantern head: base plate, 4 corner posts, cap, finial
    iron.cyl((0, 0, 7.72), 0.62, 0.15, seg=4, rot=(0, 0, 45), bevel=0.03)
    for (x, y) in ((0.36, 0.36), (-0.36, 0.36), (0.36, -0.36), (-0.36, -0.36)):
        iron.box((x, y, 8.55), (0.1, 0.1, 1.6), bevel=0.02)
    iron.cyl((0, 0, 9.4), 0.64, 0.16, seg=4, rot=(0, 0, 45))
    iron.cyl((0, 0, 9.7), 0.68, 0.5, seg=4, r2=0.12, rot=(0, 0, 45))
    iron.ico((0, 0, 10.05), 0.14, subdiv=1)
    glass.box((0, 0, 8.55), (0.66, 0.66, 1.55), bevel=0.0)
    bulb.lathe([(0.0, 7.85), (0.18, 7.95), (0.26, 8.3), (0.22, 8.7), (0.0, 8.95)], seg=8)
    snow.ico((0, 0, 9.82), 0.62, subdiv=2, scale=(1.1, 1.1, 0.42))
    # red ribbon spiralling up the pole + a holly bow under the lantern
    pts = []
    for i in range(41):
        t = i / 40
        a = TAU * 2.5 * t
        pts.append((0.24 * math.cos(a), 0.24 * math.sin(a), 1.7 + 5.0 * t))
    ribbon.sweep(pts, 0.07, seg=5)
    for k in range(5):
        a = TAU * k / 5
        holly.ico((0.32 * math.cos(a), 0.32 * math.sin(a), 6.95), 0.22, subdiv=1, scale=(1.4, 0.6, 0.7),
                  rot=(0, 0, math.degrees(a) + 90))
    ribbon.ico((0, 0.34, 6.85), 0.12, subdiv=1)
    for side in (-1, 1):
        ribbon.ico((side * 0.18, 0.34, 6.9), 0.15, subdiv=1, scale=(1.3, 0.5, 0.8))
        ribbon.beam((side * 0.05, 0.34, 6.8), (side * 0.2, 0.34, 6.3), 0.12, 0.05, bevel=0.0,
                    up=(0, 1, 0))
    m.anchor("Light", (0, 0, 8.4))


@model("PlotSign", "prop")
def PlotSign(m):
    wood = m.obj("Posts", "WOODD", "Wood")
    board = m.obj("Board", "CREAM", "Wood")
    roof = m.obj("Roof", "TRED", "SmoothPlastic")
    snow = m.obj("Snow", "SNOW", "Snow")
    holly = m.obj("Holly", "HOLLY", collide=False)
    berry = m.obj("Berries", "DRED", collide=False)
    bird = m.obj("Robin", "TRED")
    beak = m.obj("Beak", "ORANGE")
    W = 7.0
    # log posts with a notch ring, snow at the feet
    for sx in (-1, 1):
        x = sx * (W / 2 + 0.1)
        wood.lathe([(0.42, -0.3), (0.4, 0.4), (0.36, 6.3), (0.3, 6.5)], center=(x, 0, 0), seg=8)
        wood.cyl((x, 0, 1.2), 0.44, 0.18, seg=8)
        snow.ico((x, 0.0, 0.05), 0.85, subdiv=2, scale=(1.0, 0.9, 0.45))
    # the board with a frame
    bz0, bz1 = 2.4, 5.6
    board.box((0, 0, (bz0 + bz1) / 2), (W - 0.2, 0.3, bz1 - bz0), bevel=0.1)
    wood.box((0, 0.08, bz1 + 0.12), (W + 0.4, 0.42, 0.32), bevel=0.08)
    wood.box((0, 0.08, bz0 - 0.12), (W + 0.4, 0.42, 0.32), bevel=0.08)
    # a little gabled roof on top
    for sx in (-1, 1):
        roof.beam((sx * (W / 2 + 0.9), 0, 6.05), (0, 0, 7.0), 1.6, 0.2, bevel=0.05,
                  up=(sx * 0.95, 0, 3.6))
    wood.box((0, 0, 6.15), (W + 0.3, 0.5, 0.25), bevel=0.06)
    rings = []
    for i in range(13):
        t = i / 12
        x = -W / 2 - 0.9 + (W + 1.8) * t
        z = 7.0 - abs(x) / (W / 2 + 0.9) * 0.95 + 0.12
        s = 0.5 + 0.5 * math.sqrt(smooth01(min(t, 1 - t) * 6))
        rings.append([(x, 0.95 * math.cos(a) * s * (1.05 if a < math.pi else 0.9), z + 0.3 * math.sin(a) * s)
                      for a in [TAU * j / 8 for j in range(8)]])
    loft(snow, rings)
    # holly in the top-left corner of the board
    for k, a in enumerate((150, 200, 105)):
        r_ = math.radians(a)
        holly.ico((-W / 2 + 0.55 + 0.4 * math.cos(r_), 0.25, bz1 - 0.3 + 0.35 * math.sin(r_)), 0.3, subdiv=1,
                  scale=(1.6, 0.4, 0.7), rot=(0, -a, 0))
    for (dx, dz) in ((0.0, 0.0), (0.2, -0.12), (-0.05, -0.25)):
        berry.ico((-W / 2 + 0.6 + dx, 0.38, bz1 - 0.35 + dz), 0.12, subdiv=1)
    # a robin perched on the roof ridge
    bx, bz = 1.4, 7.25
    bird.ico((bx, 0, bz), 0.32, subdiv=2, scale=(1.3, 0.9, 1.0))
    bird.ico((bx + 0.35, 0, bz + 0.28), 0.22, subdiv=2)
    bird.cyl((bx - 0.45, 0, bz + 0.05), 0.16, 0.5, seg=4, axis=(-1, 0, 0.4), r2=0.04)
    beak.cyl((bx + 0.6, 0, bz + 0.28), 0.06, 0.18, seg=4, axis=(1, 0, 0), r2=0.0)
    snow.ico((bx + 0.12, 0.18, bz - 0.05), 0.2, subdiv=1, scale=(1.2, 0.6, 1.0))  # white breast
    m.anchor("Face", (0, 0.16, (bz0 + bz1) / 2))
    m.anchor("Stars", (0, 0.3, bz1 + 0.12))
    m.extra["FaceSize"] = [W - 0.6, bz1 - bz0 - 0.4]


@model("Snowman", "prop")
def Snowman(m):
    snow = m.obj("Snow", "SNOW", "Snow")
    coal = m.obj("Coal", "BLACK")
    carrot = m.obj("Carrot", "ORANGE")
    hat = m.obj("Hat", "BLACK", "Fabric")
    band = m.obj("Band", "TGREEN", "Fabric")
    scarf = m.obj("Scarf", "TRED", "Fabric")
    sticks = m.obj("Sticks", "WOODD", "Wood")
    snow.sphere((0, 0, 1.45), 1.75, seg=14, rings=9, scale=(1, 1, 0.9))
    snow.sphere((0, 0, 3.75), 1.3, seg=14, rings=9)
    snow.sphere((0, 0, 5.55), 0.95, seg=14, rings=9)
    snow_mound(snow, 0, 0, 2.6, 2.4, 0.5, seed=3, rings=3, seg=16, z0=-0.1)
    # face
    for sx in (-1, 1):
        coal.ico((sx * 0.33, 0.82, 5.8), 0.13, subdiv=1)
    for k in range(5):
        a = math.radians(-150 + 30 * k)
        coal.ico((0.45 * math.cos(a) * 1.1, 0.86, 5.5 + 0.38 * math.sin(a)), 0.07, subdiv=1)
    carrot.cyl((0, 1.25, 5.58), 0.14, 0.9, seg=6, axis=(0, 1, -0.1), r2=0.02)
    for z in (3.4, 3.95, 4.45):
        coal.ico((0, 1.2 + (z - 3.4) * -0.05 if z < 4 else 1.05, z), 0.14, subdiv=1)
    for z in (1.6, 2.3):
        coal.ico((0, 1.68 if z < 2 else 1.4, z), 0.16, subdiv=1)
    # top hat with a band and a holly sprig
    hat.cyl((0, 0, 6.38), 1.05, 0.12, seg=14, bevel=0.03)
    hat.cyl((0, 0, 6.95), 0.66, 1.1, seg=14, bevel=0.06)
    band.cyl((0, 0, 6.6), 0.69, 0.25, seg=14)
    band.ico((0.45, 0.48, 6.62), 0.16, subdiv=1, scale=(1.5, 0.6, 0.8), rot=(0, 0, -40))
    scarf.ico((0.62, 0.52, 6.72), 0.08, subdiv=1)
    # scarf: a ring with two hanging tails
    scarf.torus((0, 0, 4.85), 0.95, 0.26, seg=16, seg_minor=6)
    scarf.beam((0.55, 0.75, 4.75), (0.85, 1.05, 3.6), 0.48, 0.16, bevel=0.05, up=(0.3, 1, 0))
    scarf.beam((0.75, 0.6, 4.7), (1.2, 0.68, 3.8), 0.42, 0.16, bevel=0.05, up=(0.5, 1, 0))
    # stick arms with twig fingers
    for sx in (-1, 1):
        a = (sx * 1.1, 0, 4.0)
        b = (sx * 2.6, 0.2, 5.0 if sx > 0 else 4.4)
        sticks.beam(a, b, 0.14, 0.14, bevel=0.03)
        bb = Vector(b)
        for (dx, dz) in ((0.45, 0.35), (0.5, -0.05), (0.3, 0.5)):
            sticks.beam(tuple(bb - Vector((sx * 0.1, 0, 0))), (b[0] + sx * dx, b[1], b[2] + dz), 0.09, 0.09,
                        bevel=0.0)


def gift(box, rib, c, size, rot=0.0):
    x, y, z = c
    w, d, h = size
    box.box((x, y, z + h / 2), (w, d, h), bevel=0.08, rot=(0, 0, rot))
    rib.box((x, y, z + h / 2), (w + 0.04, 0.22, h + 0.04), bevel=0.0, rot=(0, 0, rot))
    rib.box((x, y, z + h / 2), (0.22, d + 0.04, h + 0.04), bevel=0.0, rot=(0, 0, rot))
    for side in (-1, 1):
        a = math.radians(rot + 45 * side)
        rib.ico((x + 0.22 * math.cos(a), y + 0.22 * math.sin(a), z + h + 0.12), 0.2, subdiv=1,
                scale=(1.4, 0.6, 0.7), rot=(0, 0, rot + 45 * side))


@model("ChristmasTree", "prop")
def ChristmasTree(m):
    """The big indoor tree (10 x 18 x 10): tub, five tiers, gold tinsel, baubles,
    warm lights, a Neon star and gifts at the base."""
    rng = random.Random(21)
    tub = m.obj("Tub", "TRED", "Wood")
    gold = m.obj("Gold", "GOLD", "Foil")
    green = m.obj("Needles", "HOLLY", "SmoothPlastic")
    trunk = m.obj("Trunk", "WOODD", "Wood")
    red = m.obj("BaubleRed", "TRED", "Foil")
    blue = m.obj("BaubleBlue", "TBLUE", "Foil")
    lights = m.obj("Lights", "WARM", "Neon", collide=False)
    star = m.obj("Star", "YELLOW", "Neon", collide=False)
    gbox = m.obj("Gifts", "TGREEN")
    gbox2 = m.obj("Gifts2", "CREAM")
    rib = m.obj("Ribbons", "TRED", "Fabric")
    # wooden tub with gold hoops
    tub.lathe([(1.9, 0.0), (2.05, 0.2), (2.3, 2.0), (2.15, 2.2), (1.7, 2.2)], seg=12)
    for z in (0.45, 1.75):
        gold.lathe([(1.98 + z * 0.15, z - 0.1), (2.06 + z * 0.15, z), (1.98 + z * 0.15, z + 0.1)],
                   seg=12, cap_bottom=False, cap_top=False)
    trunk.cyl((0, 0, 2.6), 0.45, 1.2, seg=8)
    tiers = [(2.9, 5.0, 4.9), (5.4, 4.6, 4.1), (7.8, 4.2, 3.3), (10.0, 3.9, 2.5), (12.1, 3.9, 1.65)]
    for k, (z0, H, R) in enumerate(tiers):
        tier(green, z0, H, R, n=14, rot=rng.uniform(0, 360), droop=0.35, under=0.45, seed=k + 3)
    # tinsel spiral following the cone
    pts = []
    for i in range(41):
        t = i / 40
        z = 3.4 + t * 11.0
        R = 4.75 * (1 - (z - 2.9) / 13.5) + 0.25
        a = TAU * 2.6 * t
        pts.append((R * math.cos(a), R * math.sin(a), z - 0.25 * math.sin(a * 3)))
    gold.sweep(pts, 0.11, seg=5)

    def cone_r(z):
        return max(0.4, 4.9 * (1 - (z - 2.9) / 13.6))

    # baubles + lights scattered over the surface (golden-angle spiral, so it looks hand-hung)
    n_b = 21
    for i in range(n_b):
        t = (i + 0.5) / n_b
        z = 3.2 + t * 10.5
        a = i * 2.39996
        rr = cone_r(z) * 0.94
        o = (red, gold, blue)[i % 3]
        o.ico((rr * math.cos(a), rr * math.sin(a), z - 0.25), 0.36 - 0.14 * t, subdiv=2 if t < 0.45 else 1)
    for i in range(28):
        t = (i + 0.3) / 28
        z = 3.0 + t * 11.2
        a = i * 2.39996 + 1.2
        rr = cone_r(z) * 0.98
        lights.ico((rr * math.cos(a), rr * math.sin(a), z - 0.1), 0.13, subdiv=1, scale=(1, 1, 1.3))
    # the star (Neon) on a gold cap
    gold.cyl((0, 0, 16.1), 0.28, 0.5, seg=6, r2=0.18)
    prism_xz(star, star_poly(1.3, 0.55), -0.22, 0.22, bevel=0.06, z_off=17.3)
    # gifts at the base
    gift(gbox, rib, (2.9, 2.2, 0), (1.8, 1.6, 1.4), rot=20)
    gift(gbox2, gold, (-2.8, 2.6, 0), (1.5, 1.5, 1.9), rot=-15)
    gift(gbox, gold, (-3.4, -1.4, 0), (1.4, 1.2, 1.1), rot=35)
    gift(gbox2, rib, (1.3, 3.5, 0), (1.2, 1.1, 0.9), rot=-30)
    m.anchor("Star", (0, 0, 17.3))


@model("Lantern", "prop")
def Lantern(m):
    """Hanging lantern. Origin = bottom centre; anchor Hook = the hanging point."""
    iron = m.obj("Iron", "IRON", "Metal")
    glow = m.obj("Glass", "WARM", "Neon", collide=False)
    bow = m.obj("Bow", "TRED", "Fabric")
    iron.cyl((0, 0, 0.08), 0.62, 0.16, seg=8, bevel=0.03)
    iron.cyl((0, 0, 0.25), 0.5, 0.18, seg=8)
    for k in range(4):
        a = math.radians(45 + 90 * k)
        iron.box((0.48 * math.cos(a), 0.48 * math.sin(a), 1.05), (0.1, 0.1, 1.45), bevel=0.02,
                 rot=(0, 0, 45 + 90 * k))
    glow.cyl((0, 0, 1.05), 0.44, 1.35, seg=8)
    iron.cyl((0, 0, 1.82), 0.66, 0.12, seg=8)
    iron.cyl((0, 0, 2.12), 0.66, 0.5, seg=8, r2=0.18)
    iron.cyl((0, 0, 2.45), 0.12, 0.2, seg=6)
    iron.torus((0, 0, 2.72), 0.22, 0.06, seg=10, seg_minor=4, axis="Y")
    bow.ico((0, 0.3, 2.35), 0.1, subdiv=1)
    for side in (-1, 1):
        bow.ico((side * 0.17, 0.3, 2.38), 0.13, subdiv=1, scale=(1.3, 0.5, 0.8))
        bow.beam((side * 0.05, 0.3, 2.3), (side * 0.18, 0.3, 1.95), 0.1, 0.04, bevel=0.0, up=(0, 1, 0))
    m.anchor("Light", (0, 0, 1.05))
    m.anchor("Hook", (0, 0, 2.94))


BULB_COLS = [("BulbsRed", "TRED"), ("BulbsGold", "WARM"), ("BulbsGreen", "TGREEN"), ("BulbsBlue", "TBLUE")]


@model("FairyLights", "prop")
def FairyLights(m):
    """A 10-stud sagging string. Origin = midpoint between the two hang points
    (anchors Left/Right at x=-5/+5, Z=0); it hangs down about 1.5 studs."""
    wire = m.obj("Wire", "HOLLY", "SmoothPlastic", collide=False)
    bulbs = {name: m.obj(name, col, "Neon", collide=False) for name, col in BULB_COLS}
    sag = 1.1
    pts = [(-5 + 10 * i / 20, 0, -sag * math.sin(math.pi * i / 20)) for i in range(21)]
    wire.sweep(pts, 0.06, seg=5)
    n = 10
    for i in range(n):
        t = (i + 0.5) / n
        x = -5 + 10 * t
        z = -sag * math.sin(math.pi * t)
        wire.cyl((x, 0, z - 0.14), 0.09, 0.2, seg=6)
        name = BULB_COLS[i % 4][0]
        bulbs[name].lathe([(0.0, -0.62), (0.12, -0.56), (0.17, -0.42), (0.14, -0.28), (0.09, -0.22)],
                          center=(x, 0, z), seg=6)
    for sx in (-1, 1):
        wire.ico((sx * 5, 0, 0), 0.12, subdiv=1)
    m.anchor("Left", (-5, 0, 0))
    m.anchor("Right", (5, 0, 0))


@model("StarLamp", "prop")
def StarLamp(m):
    """Standing lamp with a big Neon star (indoor decor, about 2.4 x 8)."""
    wood = m.obj("Base", "WOODD", "Wood")
    brass = m.obj("Brass", "BRASS", "Metal")
    star = m.obj("Star", "YELLOW", "Neon", collide=False)
    ribbon = m.obj("Ribbon", "TRED", "Fabric")
    wood.lathe([(1.1, 0.0), (1.15, 0.25), (0.95, 0.4), (0.6, 0.5), (0.4, 0.75)], seg=12)
    brass.cyl((0, 0, 0.5), 1.0, 0.1, seg=12)
    brass.cyl((0, 0, 3.6), 0.12, 6.2, seg=8)
    for z in (1.0, 3.4, 5.8):
        brass.cyl((0, 0, z), 0.2, 0.22, seg=8, bevel=0.04)
    # star in a brass halo ring
    zc = 7.6
    brass.torus((0, 0, zc), 1.35, 0.07, seg=24, seg_minor=4, axis="Y")
    prism_xz(star, star_poly(1.15, 0.5), -0.2, 0.2, bevel=0.07, z_off=zc)
    for k in range(5):  # little rays between the points
        a = math.radians(90 + 36 + 72 * k)
        brass.beam((0.62 * math.cos(a), 0, zc + 0.62 * math.sin(a)), (1.28 * math.cos(a), 0, zc + 1.28 * math.sin(a)),
                   0.06, 0.06, bevel=0.0)
    ribbon.ico((0, 0.12, 6.4), 0.12, subdiv=1)
    for side in (-1, 1):
        ribbon.ico((side * 0.2, 0.12, 6.45), 0.16, subdiv=1, scale=(1.3, 0.5, 0.8))
        ribbon.beam((side * 0.05, 0.12, 6.35), (side * 0.22, 0.12, 5.9), 0.12, 0.04, bevel=0.0,
                    up=(0, 1, 0))
    m.anchor("Light", (0, 0, zc))


@model("HayBale", "prop")
def HayBale(m):
    rng = random.Random(6)
    hay = m.obj("Hay", "STRAW", "Fabric")
    twine = m.obj("Twine", "BROWN", "Fabric")
    tufts = m.obj("Tufts", "WOODL", "SmoothPlastic", collide=False)
    hay.box((0, 0, 1.2), (4.0, 2.9, 2.4), bevel=0.4, segments=2)
    for x in (-1.0, 1.0):
        twine.box((x, 0, 1.2), (0.16, 2.98, 2.48), bevel=0.06)
    # flakes: shallow grooves across the bale (slightly darker slices)
    for x in (-1.6, -0.5, 0.4, 1.5):
        tufts.box((x, 0, 2.38), (0.08, 2.4, 0.08), bevel=0.0)
    # straw tufts poking out
    for k in range(26):
        side = rng.choice([(1, 0), (-1, 0), (0, 1), (0, -1), (0, 0)])
        if side == (0, 0):
            x, y, z = rng.uniform(-1.8, 1.8), rng.uniform(-1.2, 1.2), 2.4
            d = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0.5)).normalized()
        else:
            x = side[0] * 2.0 if side[0] else rng.uniform(-1.8, 1.8)
            y = side[1] * 1.45 if side[1] else rng.uniform(-1.2, 1.2)
            z = rng.uniform(0.4, 2.1)
            d = Vector((side[0] + rng.uniform(-0.5, 0.5), side[1] + rng.uniform(-0.5, 0.5),
                        rng.uniform(-0.4, 0.6))).normalized()
        L = rng.uniform(0.35, 0.7)
        o = tufts if k % 3 else hay
        o.beam((x - d.x * 0.1, y - d.y * 0.1, z - d.z * 0.1), (x + d.x * L, y + d.y * L, z + d.z * L),
               0.07, 0.06, bevel=0.0)


run_set("Outdoor")
