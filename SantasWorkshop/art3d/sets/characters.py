"""Set "Characters" (artist-characters): Elf, Reindeer, Sleigh, SleighShaft, Sack1..Sack5.

Elf and Reindeer are segmented rigs. Every object carries seg=<segment>; joint
pivots are anchors placed exactly at the rotation centre (shoulder ball, hip
ball, neck base, tail root). Each limb starts with a ball centred on its
pivot, so rotating a segment about its joint never opens a gap.
m.meta["rig"] lists the joints (Motor6D) for code.

Run:  $BPY art3d/sets/characters.py [--only Elf] [--views] [--no-render]
"""

import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
import swt3d  # noqa: E402
from swt3d import model, run_set, PAL, rx, ry, rz  # noqa: E402,F401
from mathutils import Matrix, Vector  # noqa: E402

TAU = 2 * math.pi

# Renders only: tinted parts are WHITE in the export (code recolours them), but
# a white tunic makes a ghostly preview, so the beauty renders show a typical
# in-game tint. The manifest and FBX keep WHITE.
PREVIEW_TINT = {"Tunic": "TGREEN", "Nose": None}


# ------------------------------------------------------------------ helpers
def V(*a):
    return Vector(a[0] if len(a) == 1 else a)


def frame_rot(n, up=(0, 0, 1)):
    """4x4 rotation whose local Z = n and local Y points as close to `up` as possible."""
    z = V(n).normalized()
    u = V(up)
    x = u.cross(z)
    if x.length < 1e-6:
        x = V(1, 0, 0)
    x.normalize()
    y = z.cross(x).normalized()
    return Matrix((x, y, z)).transposed().to_4x4()


def loft(o, rings, cap0=True, cap1=True, closed=False, apex0=None, apex1=None):
    """Skin a list of equal-length rings [[(x,y,z),...], ...] into one mesh."""
    n = len(rings[0])
    verts, faces = [], []
    for r in rings:
        verts.extend(tuple(p) for p in r)
    last = len(rings) if closed else len(rings) - 1
    for k in range(last):
        k2 = (k + 1) % len(rings)
        for i in range(n):
            faces.append((k * n + i, k * n + (i + 1) % n, k2 * n + (i + 1) % n, k2 * n + i))
    if not closed:
        if apex0 is not None:
            verts.append(tuple(apex0))
            c = len(verts) - 1
            for i in range(n):
                faces.append(((i + 1) % n, i, c))
        elif cap0:
            faces.append(tuple(reversed(range(n))))
        if apex1 is not None:
            verts.append(tuple(apex1))
            c = len(verts) - 1
            b = (len(rings) - 1) * n
            for i in range(n):
                faces.append((b + i, b + (i + 1) % n, c))
        elif cap1:
            faces.append(tuple(range((len(rings) - 1) * n, len(rings) * n)))
    o.mesh(verts, faces)
    return o


def tube(o, pts, radii, seg=10, cap0=True, cap1=True, ref=(0, 0, 1), zig=None, twist=0.0):
    """Sweep along a polyline with parallel-transport frames (no flips).

    radii: one number, or a list per point of r or (r_side, r_up).
    The side axis N starts as tangent x ref; 'up' axis B = T x N.
    zig: alternate verts of the end ring are pushed this far along the tangent.
    """
    P = [V(p) for p in pts]
    n = len(P)
    T = []
    for i in range(n):
        if i == 0:
            t = P[1] - P[0]
        elif i == n - 1:
            t = P[-1] - P[-2]
        else:
            t = (P[i + 1] - P[i]).normalized() + (P[i] - P[i - 1]).normalized()
        T.append(t.normalized())
    r0 = V(ref)
    N = T[0].cross(r0)
    if N.length < 1e-5:
        N = T[0].cross(V(1, 0, 0))
    N.normalize()
    rings = []
    for i in range(n):
        if i > 0:
            q = T[i - 1].rotation_difference(T[i])
            N = q @ N
            N = (N - T[i] * N.dot(T[i])).normalized()
        B = T[i].cross(N).normalized()
        r = radii[i] if isinstance(radii, (list, tuple)) else radii
        rs, ru = (r, r) if not isinstance(r, (list, tuple)) else r
        ring = []
        for j in range(seg):
            a = TAU * j / seg + twist
            v = P[i] + N * (math.cos(a) * rs) + B * (math.sin(a) * ru)
            if zig and i == n - 1 and j % 2 == 0:
                v = v + T[i] * zig
            ring.append(v)
        rings.append(ring)
    loft(o, rings, cap0=cap0, cap1=cap1)
    return o


def lathe_rings(profile, seg, center=(0, 0, 0), phase=0.0, zfn=None, rfn=None, sx=1.0, sy=1.0):
    """Rings for a lathe [(r, z), ...] with optional per-angle z/r modulation."""
    cx, cy, cz = center
    rings = []
    for k, (r, z) in enumerate(profile):
        ring = []
        for i in range(seg):
            a = TAU * i / seg + phase
            rr = r * (rfn(k, i, a) if rfn else 1.0)
            zz = z + (zfn(k, i, a) if zfn else 0.0)
            ring.append((cx + rr * math.cos(a) * sx, cy + rr * math.sin(a) * sy, cz + zz))
        rings.append(ring)
    return rings


class Ellipsoid:
    """Head surface helper: points/normals by azimuth (0 = front +Y, + toward +X) and elevation."""

    def __init__(self, c, r):
        self.c = V(c)
        self.r = V(r)

    def dirv(self, th, ph):
        t, p = math.radians(th), math.radians(ph)
        return V(math.sin(t) * math.cos(p), math.cos(t) * math.cos(p), math.sin(p))

    def point(self, th, ph, off=0.0):
        d = self.dirv(th, ph)
        a, b, c = self.r
        s = 1.0 / math.sqrt((d.x / a) ** 2 + (d.y / b) ** 2 + (d.z / c) ** 2)
        p = d * s
        return self.c + p + self.normal_at(p) * off

    def normal(self, th, ph):
        d = self.dirv(th, ph)
        a, b, c = self.r
        s = 1.0 / math.sqrt((d.x / a) ** 2 + (d.y / b) ** 2 + (d.z / c) ** 2)
        return self.normal_at(d * s)

    def normal_at(self, p):
        a, b, c = self.r
        return V(p.x / a ** 2, p.y / b ** 2, p.z / c ** 2).normalized()


def lerp(a, b, t):
    return a + (b - a) * t


# ====================================================================== ELF
E_HIP = (0.30, 0.0, 1.20)
E_SH = (0.60, 0.0, 2.22)
E_NECK = (0.0, 0.0, 2.58)
E_HEAD = Ellipsoid((0, 0.04, 3.30), (0.78, 0.70, 0.68))


def surface_patch(o, H, outline, front=0.012, back=-0.04):
    """A thin decal-like solid on an ellipsoid: outline = [(theta, phi), ...] (one loop)."""
    n = len(outline)
    fr = [tuple(H.point(t, p, front)) for (t, p) in outline]
    bk = [tuple(H.point(t, p, back)) for (t, p) in outline]
    verts = fr + bk
    faces = [tuple(range(n)), tuple(reversed(range(n, 2 * n)))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, n + i, n + j, j))
    o.mesh(verts, faces)


def _elf_torso(m):
    tunic = m.obj("Tunic", "WHITE", seg="Torso", tint="Tunic")
    seg = 20
    prof = [(0.80, 0.90), (0.76, 1.06), (0.68, 1.28), (0.64, 1.50), (0.63, 1.72),
            (0.60, 1.95), (0.53, 2.17), (0.42, 2.36), (0.27, 2.52), (0.16, 2.60)]

    def hem(k, i, a):  # pointed hem: every other vertex of the bottom ring hangs lower
        if k == 0:
            return -0.22 if i % 2 == 0 else 0.0
        if k == 1:
            return -0.04 if i % 2 == 0 else 0.0
        return 0.0

    rings = lathe_rings(prof, seg, phase=math.pi / 2, zfn=hem)
    loft(tunic, rings, cap0=True, cap1=True)

    # belt + gold buckle + buttons
    belt = m.obj("Belt", "BLACK", seg="Torso")
    belt.cyl((0, 0, 1.50), 0.675, 0.22, seg=20)
    gold = m.obj("Gold", "GOLD", "Metal", seg="Torso")
    gold.torus((0, 0.69, 1.50), 0.2, 0.05, seg=4, seg_minor=4, axis="Y", rot=ry(45))
    gold.box((0.0, 0.70, 1.50), (0.05, 0.05, 0.2), bevel=0.0)  # prong
    for z in (1.84, 2.08):
        r = 0.615 if z < 2.0 else 0.565
        gold.sphere((0, r, z), 0.07, seg=8, rings=4, scale=(1, 0.6, 1))

    # pointed collar lying on the shoulders
    collar = m.obj("Collar", "WHITE", seg="Torso")
    n = 16
    rings = []
    for (r_pt, r_vl, z_pt, z_vl) in ((0.24, 0.24, 2.66, 2.66), (0.72, 0.50, 2.40, 2.51),
                                     (0.72, 0.50, 2.34, 2.45), (0.22, 0.22, 2.56, 2.56)):
        ring = []
        for i in range(n):
            a = TAU * i / n + math.pi / 2 + math.pi / n
            pt = i % 2 == 0
            r = r_pt if pt else r_vl
            z = z_pt if pt else z_vl
            ring.append((r * math.cos(a), r * math.sin(a), z))
        rings.append(ring)
    loft(collar, rings, closed=True)


def _elf_head(m):
    H = E_HEAD
    face = m.obj("Face", "SKIN", seg="Head", shade="smooth")
    face.sphere(tuple(H.c), 1.0, seg=16, rings=12, scale=tuple(H.r))
    # neck (its base is a ball on the Neck pivot, hidden under the collar)
    face.cyl((0, 0, 2.72), 0.2, 0.28, seg=10, cap=False)
    face.sphere(E_NECK, 0.2, seg=8, rings=4)
    # button nose
    face.sphere(tuple(H.point(0, -8, 0.03)), 0.105, seg=8, rings=5)
    # pointy ears, flat face forward, tips out/up/back
    cheeks = m.obj("Cheeks", "BLUSH", seg="Head")
    for s in (-1, 1):
        base = H.point(88 * s, 2, -0.06)
        d = V(0.86 * s, -0.22, 0.46).normalized()
        prof = [(0.19, 0.0), (0.17, 0.15), (0.11, 0.38), (0.0, 0.68)]
        face.lathe(prof, center=tuple(base), seg=8, axis=tuple(d), scale=(1, 0.42, 1))
        inner = base + V(0, 0.05, 0) + d * 0.1
        cheeks.lathe([(0.1, 0.0), (0.07, 0.2), (0.0, 0.42)], center=tuple(inner),
                     seg=8, axis=tuple(d), scale=(1, 0.3, 1))
        # rosy cheeks
        c = H.point(42 * s, -14, -0.035)
        cheeks.sphere(tuple(c), 0.15, seg=8, rings=5, scale=(1.0, 0.72, 0.3),
                      rot=frame_rot(H.normal(42 * s, -14)))

    # eyes: tall glossy ovals with a white glint, brows above
    eyes = m.obj("Eyes", "BLACK", seg="Head")
    trim = m.obj("HatTrim", "WHITE", seg="Head")
    hair = m.obj("Hair", "BROWNL", seg="Head")
    for s in (-1, 1):
        th, ph = 22 * s, -1
        p = H.point(th, ph, -0.03)
        eyes.sphere(tuple(p), 1.0, seg=10, rings=6, scale=(0.12, 0.17, 0.08),
                    rot=frame_rot(H.normal(th, ph)))
        g = H.point(th + 4 * s, ph + 6, 0.035)
        trim.sphere(tuple(g), 0.05, seg=6, rings=4)
        # brow: short arc hugging the face
        bp = [H.point(th + d * s, 16 + 2.5 * (1 - abs(d) / 9), 0.015) for d in (-9, 0, 9)]
        tube(hair, bp, [0.03, 0.042, 0.03], seg=5)
    # open "D" smile with a tongue
    top = [(lerp(-16, 16, k / 6), -24.5 - 2.5 * math.sin(math.pi * k / 6)) for k in range(7)]
    bot = [(lerp(16, -16, k / 6), -25.5 - 10.0 * math.sin(math.pi * k / 6)) for k in range(1, 6)]
    surface_patch(eyes, H, top + bot)
    tongue = [(lerp(7, -7, k / 4), -32.6 - 2.8 * math.sin(math.pi * k / 4)) for k in range(5)]
    tongue += [(-4.5, -31.2), (0, -30.6), (4.5, -31.2)]
    surface_patch(cheeks, H, tongue, front=0.02, back=-0.01)

    # hair tufts under the hat band (sides and back)
    for th in (-118, -152, 152, 118, 74, -74):
        base = H.point(th, 13, -0.05)
        nrm = H.normal(th, 13)
        mid = base + nrm * 0.12 + V(0, 0, -0.12)
        tip = base + nrm * 0.12 + V(0, 0, -0.30)
        tube(hair, [base, mid, tip], [0.13, 0.10, 0.02], seg=6, ref=(1, 0, 0))

    # floppy hat: band tilted back, tall cone bending and flopping to the elf's right
    hat = m.obj("Hat", "TRED", "Fabric", seg="Head", shade="smooth")
    band_c = V(0, -0.02, 3.72)
    trim.torus(tuple(band_c), 0.66, 0.13, seg=18, seg_minor=6, rot=rx(9))
    spine = [band_c + V(0, 0, -0.02), V(0.0, -0.06, 4.02), V(0.06, -0.12, 4.32), V(0.2, -0.18, 4.58),
             V(0.42, -0.24, 4.72), V(0.64, -0.28, 4.66), V(0.78, -0.3, 4.46), V(0.83, -0.31, 4.25)]
    radii = [0.68, 0.60, 0.47, 0.34, 0.23, 0.15, 0.1, 0.065]
    tube(hat, spine, radii, seg=14, ref=(0, 1, 0))
    trim.ico((0.84, -0.31, 4.1), 0.19, subdiv=1)


def _elf_arm(m, s):
    side = "L" if s < 0 else "R"
    seg = "Arm" + side
    sh = V(E_SH[0] * s, E_SH[1], E_SH[2])
    sleeve = m.obj("Sleeve" + side, "WHITE", seg=seg, tint="Tunic", shade="smooth")
    sleeve.sphere(tuple(sh), 0.225, seg=10, rings=7)
    ang = math.radians(9)
    L = 0.72
    wrist = sh + V(math.sin(ang) * s * L, 0, -math.cos(ang) * L)
    pts = [sh + (wrist - sh) * t for t in (0.0, 0.5, 1.0)]
    tube(sleeve, pts, [0.215, 0.205, 0.26], seg=10, cap0=False, cap1=True,
         zig=-0.08, ref=(0, 1, 0))
    hand = m.obj("Hand" + side, "SKIN", seg=seg, shade="smooth")
    hc = wrist + V(0.02 * s, 0.02, -0.12)
    hand.sphere(tuple(hc), 1.0, seg=10, rings=6, scale=(0.15, 0.17, 0.19))
    hand.sphere(tuple(hc + V(-0.07 * s, 0.12, 0.05)), 1.0, seg=6, rings=4, scale=(0.065, 0.085, 0.065))
    m.anchor("Hand" + side, tuple(hc))
    return sh


def _elf_leg(m, s):
    side = "L" if s < 0 else "R"
    seg = "Leg" + side
    hip = V(E_HIP[0] * s, E_HIP[1], E_HIP[2])
    sock = m.obj("Stocking" + side, "WHITE", seg=seg)
    stripes = m.obj("Stripes" + side, "WHITE", seg=seg, tint="Tunic")
    shoe = m.obj("Shoe" + side, "TRED", seg=seg)
    sock.sphere(tuple(hip), 0.215, seg=8, rings=4)
    # striped stocking: stacked frustums, the top band hidden under the tunic
    zs = [0.30, 0.44, 0.58, 0.72, 0.86, hip.z]
    for b in range(len(zs) - 1):
        za, zb = zs[b], zs[b + 1]
        ra = lerp(0.165, 0.21, (za - 0.3) / (hip.z - 0.3))
        rb = lerp(0.165, 0.21, (zb - 0.3) / (hip.z - 0.3))
        tgt = stripes if b % 2 == 1 else sock
        tgt.cyl((hip.x, 0, (za + zb) / 2), ra, zb - za, seg=10, r2=rb, cap=False)
    # curly-toed slipper: elliptical sweep heel -> pointed toe -> curl
    x = hip.x + 0.02 * s
    path = [(-0.30, 0.19), (-0.12, 0.20), (0.10, 0.19), (0.32, 0.16), (0.52, 0.17),
            (0.68, 0.25), (0.78, 0.40), (0.76, 0.56), (0.66, 0.63), (0.58, 0.57)]
    pts = [(x, y, z) for (y, z) in path]
    radii = [(0.19, 0.17), (0.23, 0.2), (0.235, 0.19), (0.19, 0.15), (0.14, 0.11), (0.1, 0.085),
             (0.075, 0.07), (0.06, 0.06), (0.05, 0.05), (0.035, 0.035)]
    tube(shoe, pts, radii, seg=10, ref=(0, 0, 1))
    # shoe cuff around the ankle and a pompom on the curl
    shoe.cyl((hip.x, 0.0, 0.36), 0.2, 0.12, seg=10, r2=0.22)
    sock.ico((x, 0.55, 0.5), 0.085, subdiv=1)
    return hip


@model("Elf", "character")
def Elf(m):
    _elf_torso(m)
    _elf_head(m)
    for s in (-1, 1):
        _elf_arm(m, s)
        _elf_leg(m, s)
    m.anchor("Neck", E_NECK)
    m.anchor("ShoulderL", (-E_SH[0], E_SH[1], E_SH[2]))
    m.anchor("ShoulderR", E_SH)
    m.anchor("HipL", (-E_HIP[0], E_HIP[1], E_HIP[2]))
    m.anchor("HipR", E_HIP)
    m.anchor("Above", (0, 0.0, 5.0))  # above the hat: name tags, emote bubbles
    m.meta["rig"] = {"root": "Torso", "joints": [
        {"name": "Neck", "part0": "Torso", "part1": "Head", "at": "Neck"},
        {"name": "ShoulderL", "part0": "Torso", "part1": "ArmL", "at": "ShoulderL"},
        {"name": "ShoulderR", "part0": "Torso", "part1": "ArmR", "at": "ShoulderR"},
        {"name": "HipL", "part0": "Torso", "part1": "LegL", "at": "HipL"},
        {"name": "HipR", "part0": "Torso", "part1": "LegR", "at": "HipR"},
    ]}


# ================================================================= REINDEER
# Body barrel: (y, z_centre, r_side, r_up), rump (-Y) to chest (+Y).
R_BODY = [(-2.36, 3.08, 0.30, 0.34), (-2.24, 3.04, 0.66, 0.72), (-1.98, 2.98, 0.90, 0.94),
          (-1.55, 2.94, 1.00, 1.02), (-0.90, 2.88, 1.02, 1.02), (-0.20, 2.86, 0.98, 0.99),
          (0.50, 2.88, 0.97, 1.02), (1.10, 2.94, 0.96, 1.05), (1.55, 3.02, 0.86, 0.98),
          (1.86, 3.10, 0.62, 0.76), (2.00, 3.14, 0.26, 0.34)]
R_NECK = (0.0, 1.50, 3.50)
R_HIPS = {"FL": (-0.56, 1.08, 2.46), "FR": (0.56, 1.08, 2.46),
          "BL": (-0.54, -1.42, 2.56), "BR": (0.54, -1.42, 2.56)}
R_TAIL = (0.0, -2.26, 3.42)
R_HEAD = Ellipsoid((0, 2.36, 5.04), (0.68, 0.63, 0.62))


def _body_at(y):
    """Interpolated (zc, rx, rz) of the reindeer barrel at y."""
    B = R_BODY
    if y <= B[0][0]:
        return B[0][1:]
    for a, b in zip(B, B[1:]):
        if a[0] <= y <= b[0]:
            t = (y - a[0]) / (b[0] - a[0])
            return tuple(lerp(a[i], b[i], t) for i in (1, 2, 3))
    return B[-1][1:]


def _body_pt(y, ang, off=0.0):
    """Surface point of the barrel at y, angle ang (deg; 0 = +X side, 90 = top)."""
    zc, rx_, rz_ = _body_at(y)
    a = math.radians(ang)
    return V((rx_ + off) * math.cos(a), y, zc + (rz_ + off) * math.sin(a))


def _band(o, y0, y1, off, ang0=0.0, ang1=360.0, seg=16, thick=0.08, ny=2):
    """A strap/pad hugging the barrel between y0..y1 and angles ang0..ang1."""
    full = ang1 - ang0 >= 360
    n = seg if full else seg + 1
    rings = []
    ys = [lerp(y0, y1, k / ny) for k in range(ny + 1)]
    for (o_, yy) in [(off + thick, y) for y in ys] + [(off, y) for y in reversed(ys)]:
        ring = []
        for i in range(n):
            a = lerp(ang0, ang1, i / seg)
            ring.append(_body_pt(yy, a, o_))
        rings.append(ring)
    if full:
        loft(o, rings, closed=True)
    else:
        # open strip: skin rings as a closed loop in y/thickness and close the ends
        verts, faces = [], []
        m_ = len(rings)
        for r in rings:
            verts.extend(tuple(p) for p in r)
        for k in range(m_):
            k2 = (k + 1) % m_
            for i in range(n - 1):
                faces.append((k * n + i, k * n + i + 1, k2 * n + i + 1, k2 * n + i))
        faces.append(tuple(k * n for k in range(m_)))
        faces.append(tuple(k * n + n - 1 for k in reversed(range(m_))))
        o.mesh(verts, faces)


def _reindeer_body(m):
    fur = m.obj("Fur", "BROWN", seg="Body", shade="smooth")
    rings = []
    seg = 16
    for (y, zc, a, b) in R_BODY:
        rings.append([(a * math.cos(TAU * i / seg), y, zc + b * math.sin(TAU * i / seg)) for i in range(seg)])
    loft(fur, rings)
    # creamy belly
    belly = m.obj("Belly", "CREAM", seg="Body", shade="smooth")
    belly.sphere((0, -0.25, 2.06), 1.0, seg=12, rings=6, scale=(0.7, 1.55, 0.3))

    # harness: girth band, saddle pad, shoulder straps, bell collar
    har = m.obj("Harness", "TRED", "Leather", seg="Body")
    _band(har, 0.45, 0.85, 0.02, seg=14, thick=0.07, ny=1)
    _band(har, 0.05, 1.25, 0.08, ang0=38, ang1=142, seg=8, thick=0.1, ny=2)
    gold = m.obj("Bells", "GOLD", "Metal", seg="Body")
    nd = (V(0, 2.12, 4.70) - V(R_NECK)).normalized()
    cc = V(R_NECK) + nd * 0.42
    har.torus(tuple(cc), 0.56, 0.13, seg=12, seg_minor=5, axis=tuple(nd))
    e1 = V(1, 0, 0)
    e2 = nd.cross(e1).normalized()  # forward-down around the collar
    for s in (-1, 1):  # straps from the collar down the shoulder to the girth
        a = math.radians(90 - 62 * s)
        top = cc + (e1 * math.cos(a) + e2 * math.sin(a)) * 0.6
        side = 0 if s > 0 else 180
        tube(har, [top, _body_pt(1.12, side, 0.04), _body_pt(0.7, side, 0.05)], 0.075, seg=6)
    for t in (90, 52, 128, 18, 162):
        a = math.radians(t)
        p = cc + (e1 * math.cos(a) + e2 * math.sin(a)) * 0.6 + V(0, 0, -0.15)
        r = 0.18 if t == 90 else 0.13
        if t == 90:
            p = p + V(0, 0.06, -0.08)
        gold.sphere(tuple(p), r, seg=8, rings=5 if t == 90 else 4)
    for s in (-1, 1):
        gold.box(tuple(_body_pt(0.65, 0 if s > 0 else 180, 0.1)), (0.1, 0.28, 0.24), bevel=0.0)
        ang = 38 if s > 0 else 142  # gold piping along the saddle pad edges
        tube(gold, [_body_pt(y, ang, 0.13) for y in (0.05, 0.45, 0.85, 1.25)], 0.045, seg=5)
    hf = cc + e2 * 0.6 + V(0, 0.2, -0.5)
    hb = _body_pt(0.0, 90, 0.26) + V(0, -0.05, 0.0)
    gold.torus(tuple(hf), 0.13, 0.04, seg=8, seg_minor=3, axis="Y")
    gold.torus(tuple(hb), 0.13, 0.04, seg=8, seg_minor=3, axis="Y")
    m.anchor("HitchFront", tuple(hf))
    m.anchor("HitchBack", tuple(hb))


def _reindeer_head(m):
    H = R_HEAD
    head = m.obj("Head", "BROWN", seg="Head", shade="smooth")
    head.sphere(tuple(H.c), 1.0, seg=14, rings=10, scale=tuple(H.r))
    # neck: ball on the pivot, tube up into the head
    nb = V(R_NECK)
    head.sphere(tuple(nb), 0.5, seg=8, rings=4)
    top = V(0, 2.18, 4.78)
    tube(head, [nb, nb + (top - nb) * 0.5, top], [0.5, 0.45, 0.42], seg=12, cap0=False)
    muz = m.obj("Muzzle", "CREAM", seg="Head", shade="smooth")
    mc = V(0, 2.86, 4.76)
    muz.sphere(tuple(mc), 1.0, seg=12, rings=7, scale=(0.47, 0.47, 0.38))
    # pale throat down the front of the neck
    muz.sphere((0, 2.13, 4.0), 1.0, seg=8, rings=6, scale=(0.36, 0.3, 0.62), rot=rx(-28))
    nose = m.obj("Nose", "BLACK", seg="Head", tint="Nose", shade="smooth")
    nose.sphere(tuple(mc + V(0, 0.44, 0.1)), 1.0, seg=8, rings=6, scale=(0.21, 0.16, 0.17))
    eyes = m.obj("Eyes", "BLACK", seg="Head")
    for s in (-1, 1):
        th, ph = 30 * s, 11
        eyes.sphere(tuple(H.point(th, ph, -0.03)), 1.0, seg=8, rings=6, scale=(0.15, 0.2, 0.08),
                    rot=frame_rot(H.normal(th, ph)))
        muz.sphere(tuple(H.point(th + 5 * s, ph + 7, 0.03)), 0.055, seg=6, rings=4)
        # ears: leaves pointing out and a bit down, cream inside
        base = H.point(82 * s, 24, -0.05)
        d = V(0.92 * s, -0.2, -0.12).normalized()
        head.lathe([(0.17, 0.0), (0.21, 0.2), (0.15, 0.46), (0.0, 0.64)], center=tuple(base), seg=8,
                   axis=tuple(d), scale=(1, 0.45, 1))
        muz.lathe([(0.1, 0.0), (0.12, 0.2), (0.07, 0.38), (0.0, 0.48)],
                  center=tuple(base + V(0, 0.07, 0) + d * 0.08), seg=8, axis=tuple(d), scale=(1, 0.3, 1))
    # smile under the nose
    sm = [mc + V(lerp(-0.17, 0.17, k / 6), 0.4 - 0.08 * abs(k - 3) / 3, -0.12 - 0.06 * math.sin(math.pi * k / 6))
          for k in range(7)]
    tube(eyes, sm, 0.026, seg=5)
    # antlers: chunky main beam + three rounded tines
    ant = m.obj("Antlers", "TAN", seg="Head", shade="smooth")
    for s in (-1, 1):
        b = H.point(30 * s, 56, -0.08)

        def P(x, y, z):
            return b + V(x * s, y, z)
        beam = [P(0, 0, 0), P(0.12, -0.05, 0.36), P(0.42, -0.14, 0.68), P(0.74, -0.32, 0.8),
                P(0.88, -0.48, 0.76)]
        tube(ant, beam, [0.13, 0.115, 0.095, 0.075, 0.05], seg=7, ref=(0, 1, 0))
        tube(ant, [P(0.07, -0.03, 0.2), P(0.14, 0.18, 0.32), P(0.17, 0.3, 0.42)],
             [0.075, 0.06, 0.04], seg=5, ref=(1, 0, 0))
        tube(ant, [P(0.3, -0.1, 0.55), P(0.34, 0.0, 0.8), P(0.36, 0.06, 0.98)],
             [0.08, 0.065, 0.045], seg=5, ref=(1, 0, 0))
        tube(ant, [P(0.6, -0.23, 0.76), P(0.66, -0.2, 0.96), P(0.68, -0.18, 1.08)],
             [0.07, 0.055, 0.04], seg=5, ref=(1, 0, 0))
    # fluffy forelock between the antlers
    for (x, y, z, r) in ((-0.12, 2.48, 5.5, 0.17), (0.12, 2.48, 5.5, 0.17)):
        ant.sphere((x, y, z), r, seg=8, rings=5)


def _reindeer_leg(m, key):
    seg = "Leg" + key
    hip = V(R_HIPS[key])
    front = key[0] == "F"
    leg = m.obj("Leg" + key, "BROWN", seg=seg, shade="smooth")
    hoof = m.obj("Hoof" + key, "WOODD", seg=seg)
    rb = 0.46 if front else 0.56
    leg.sphere(tuple(hip), rb, seg=10, rings=5)
    x, y = hip.x, hip.y
    if front:
        pts = [hip, V(x, y + 0.03, 1.6), V(x, y + 0.07, 1.08), V(x, y + 0.03, 0.62), V(x, y, 0.32)]
        radii = [0.4, 0.31, 0.29, 0.245, 0.25]
    else:
        pts = [hip, V(x, y - 0.08, 1.62), V(x, y - 0.13, 1.1), V(x, y - 0.05, 0.62), V(x, y, 0.32)]
        radii = [0.46, 0.33, 0.28, 0.245, 0.25]
    tube(leg, pts, radii, seg=10, cap0=False)
    # chunky hoof with a cleft
    hoof.lathe([(0.28, 0.0), (0.3, 0.05), (0.29, 0.28), (0.25, 0.36)], center=(x, y + 0.02, 0.0), seg=8)
    hoof.box((x, y + 0.24, 0.16), (0.06, 0.16, 0.3), bevel=0.0)


def _reindeer_tail(m):
    tail = m.obj("Tail", "CREAM", seg="Tail", shade="smooth")
    c = V(R_TAIL)
    tail.sphere(tuple(c), 0.2, seg=8, rings=4)
    d = V(0, -0.6, 0.65).normalized()
    tail.lathe([(0.2, 0.0), (0.3, 0.2), (0.27, 0.42), (0.14, 0.6), (0.0, 0.68)], center=tuple(c),
               seg=8, axis=tuple(d), scale=(1, 0.8, 1))


@model("Reindeer", "character")
def Reindeer(m):
    _reindeer_body(m)
    _reindeer_head(m)
    for k in ("FL", "FR", "BL", "BR"):
        _reindeer_leg(m, k)
    _reindeer_tail(m)
    m.anchor("Neck", R_NECK)
    for k, p in R_HIPS.items():
        m.anchor("Hip" + k, p)
    m.anchor("TailBase", R_TAIL)
    m.anchor("Above", (0, 2.3, 7.0))
    m.meta["rig"] = {"root": "Body", "joints": [
        {"name": "Neck", "part0": "Body", "part1": "Head", "at": "Neck"},
        {"name": "HipFL", "part0": "Body", "part1": "LegFL", "at": "HipFL"},
        {"name": "HipFR", "part0": "Body", "part1": "LegFR", "at": "HipFR"},
        {"name": "HipBL", "part0": "Body", "part1": "LegBL", "at": "HipBL"},
        {"name": "HipBR", "part0": "Body", "part1": "LegBR", "at": "HipBR"},
        {"name": "TailBase", "part0": "Body", "part1": "Tail", "at": "TailBase"},
    ]}


# =================================================================== SLEIGH
# Side panel outline (y, z), seen from +X, front = +Y.
S_FRONT = [(3.2, 1.2), (3.75, 1.35), (4.15, 1.8), (4.4, 2.5), (4.5, 3.2), (4.48, 3.85), (4.3, 4.35),
           (3.95, 4.62), (3.55, 4.62)]
S_TOP = [(3.2, 4.38), (2.8, 3.85), (2.2, 3.38), (1.4, 3.1), (0.6, 3.02), (-0.2, 3.0), (-1.5, 2.96),
         (-2.8, 2.96), (-3.7, 3.06), (-4.3, 3.3), (-4.75, 3.62)]
S_DASH = [(3.2, 1.2), (3.75, 1.35), (4.15, 1.8), (4.4, 2.5), (4.5, 3.2), (4.56, 3.62)]
S_REAR = [(-5.05, 3.92), (-5.22, 3.62), (-5.24, 3.0), (-5.12, 2.2), (-4.96, 1.6), (-4.7, 1.2)]
S_X = 3.0       # side panel centre (thickness 0.3)
S_HITCH = (0.0, 5.0, 1.0)


def _offset_curve(pts, d):
    """Offset an open 2D polyline by d along its left normal."""
    out = []
    n = len(pts)
    for i in range(n):
        a = Vector((pts[max(i - 1, 0)][0], pts[max(i - 1, 0)][1]))
        b = Vector((pts[min(i + 1, n - 1)][0], pts[min(i + 1, n - 1)][1]))
        t = (b - a).normalized()
        nrm = Vector((-t.y, t.x))
        out.append((pts[i][0] + nrm.x * d, pts[i][1] + nrm.y * d))
    return out


def _yz_prism(o, poly, x0, x1, bevel=0.05):
    """Extrude a (y, z) polygon along X from x0 to x1."""
    n = len(poly)
    verts = [(x0, y, z) for (y, z) in poly] + [(x1, y, z) for (y, z) in poly]
    faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, n + j, n + i))
    import bmesh as _bm
    tmp = _bm.new()
    vs = [tmp.verts.new(v) for v in verts]
    for f in faces:
        tmp.faces.new([vs[i] for i in f])
    if bevel:
        edges = [e for e in tmp.edges if abs(e.verts[0].co.x - e.verts[1].co.x) < 1e-6]
        _bm.ops.bevel(tmp, geom=edges, offset=bevel, segments=1, profile=0.5, affect="EDGES",
                      clamp_overlap=True)
    vv = [tuple(v.co) for v in tmp.verts]
    idx = {v: i for i, v in enumerate(tmp.verts)}
    ff = [tuple(idx[v] for v in f.verts) for f in tmp.faces]
    tmp.free()
    o.mesh(vv, ff)


def _catmull(pts, sub):
    """Catmull-Rom resample of a 2D polyline: `sub` points per segment (ends kept)."""
    P = [Vector(p) for p in pts]
    out = []
    for i in range(len(P) - 1):
        p0, p1, p2 = P[max(i - 1, 0)], P[i], P[i + 1]
        p3 = P[min(i + 2, len(P) - 1)]
        for k in range(sub):
            t = k / sub
            t2, t3 = t * t, t * t * t
            q = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 +
                       (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
            out.append((q.x, q.y))
    out.append(tuple(P[-1]))
    return out


def _spiral(c, r0, r1, a0, turns, n, x, cw=1):
    """Points of a flat spiral in the YZ plane at x, centre c=(y,z), angles in degrees."""
    pts = []
    for k in range(n + 1):
        t = k / n
        a = math.radians(a0) + cw * TAU * turns * t
        r = lerp(r0, r1, t)
        pts.append(V(x, c[0] + r * math.cos(a), c[1] + r * math.sin(a)))
    return pts


@model("Sleigh", "character")
def Sleigh(m):
    body = m.obj("Body", "TRED")
    trim = m.obj("Trim", "GOLD", "Metal", shade="smooth")
    run = m.obj("Runners", "BRASS", "Metal", shade="smooth")
    seat = m.obj("Seat", "HOLLY", "Fabric", shade="smooth")
    floor = m.obj("Floor", "WOOD", "WoodPlanks")
    lamp = m.obj("Lamps", "WARM", "Neon")

    outline = S_FRONT + S_TOP + S_REAR
    for s in (-1, 1):
        _yz_prism(body, outline, s * (S_X - 0.15), s * (S_X + 0.15), bevel=0.06)
    # front dash and rear board: curved boards between the side panels
    fin = _offset_curve(S_DASH, 0.3)
    _yz_prism(body, S_DASH + list(reversed(fin)), -S_X, S_X, bevel=0.0)
    rin = _offset_curve(S_REAR, 0.3)
    _yz_prism(body, S_REAR + list(reversed(rin)), -S_X, S_X, bevel=0.0)
    body.box((0, -0.75, 1.25), (2 * S_X, 8.6, 0.3), bevel=0.05)          # bed
    # high-backed seat board with an arched top
    arch = [(-S_X, 1.4), (S_X, 1.4)] + [(S_X * math.cos(math.pi * k / 10), 3.45 + 0.75 * math.sin(math.pi * k / 10))
                                        for k in range(11)]
    body.prism((0, 0.32, 0), [(x, -z) for (x, z) in arch], 0.3, axis="Y", bevel=0.04)
    # plank floor in the cargo bed and seat area
    floor.box((0, -2.2, 1.43), (2 * S_X - 0.3, 5.3, 0.06), bevel=0.0)
    floor.box((0, 2.0, 1.43), (2 * S_X - 0.3, 2.3, 0.06), bevel=0.0)

    # padded seat + backrest cushions, gold tufting buttons
    seat.box((0, 1.95, 1.85), (2 * S_X - 0.4, 1.9, 0.8), bevel=0.2, segments=2)
    seat.box((0, 0.66, 2.75), (2 * S_X - 0.5, 0.42, 1.9), bevel=0.18, segments=2, rot=(-8, 0, 0))
    for x in (-1.5, 0.0, 1.5):
        trim.sphere((x, 0.9, 2.95), 0.07, seg=6, rings=3)

    # gold piping on the side panel tops, bottoms and the seat arch
    top_edge = S_FRONT[-3:] + S_TOP + [S_REAR[0]]
    for s in (-1, 1):
        x = s * (S_X + 0.12)
        tube(trim, [V(x, y, z + 0.03) for (y, z) in top_edge], 0.095, seg=5)
        tube(trim, [V(x, y, 1.28) for y in (-4.72, -1.0, 2.0, 3.25)], 0.07, seg=5)
        # scroll curls at the dash top and the rear top
        tube(trim, _spiral((4.2, 4.18), 0.44, 0.08, 75, 1.2, 12, x, cw=-1), 0.09, seg=5)
        tube(trim, _spiral((-5.18, 3.56), 0.38, 0.07, 120, 1.15, 11, x, cw=1), 0.08, seg=5)
        # side ornaments: a pair of facing scrolls
        xo = s * (S_X + 0.17)
        tube(trim, _spiral((-2.55, 2.2), 0.72, 0.1, -20, 1.25, 10, xo, cw=1), 0.07, seg=5)
        tube(trim, _spiral((-0.75, 2.2), 0.72, 0.1, 200, 1.25, 10, xo, cw=-1), 0.07, seg=5)
        tube(trim, [V(xo, y, z) for (y, z) in ((-3.5, 1.62), (-1.65, 1.5), (0.2, 1.62))], 0.06, seg=5)
        tube(trim, _spiral((2.6, 2.3), 0.62, 0.1, 210, 1.25, 9, xo, cw=-1), 0.07, seg=5)
    tube(trim, [V(S_X * math.cos(math.pi * k / 10), 0.32, 3.45 + 0.75 * math.sin(math.pi * k / 10) + 0.03)
                for k in range(0, 11, 2)], 0.08, seg=5)
    tube(trim, [V(-S_X, 4.47, 3.66), V(0, 4.5, 3.7), V(S_X, 4.47, 3.66)], 0.09, seg=6)
    # bell on the dash front
    bell = V(0, 4.78, 3.05)
    trim.sphere(tuple(bell), 0.3, seg=10, rings=6)
    trim.cyl(tuple(bell + V(0, -0.12, 0.33)), 0.07, 0.3, seg=6, axis="Y")
    # gold star on the dash front, tilted to its slope
    star = [((0.5 if k % 2 == 0 else 0.21) * math.sin(math.pi * k / 5),
             -(0.5 if k % 2 == 0 else 0.21) * math.cos(math.pi * k / 5)) for k in range(10)]
    trim.prism((0, 4.27, 1.95), star, 0.16, axis="Y", rot=rx(-20))
    # piping across the rear board top
    tube(trim, [V(-S_X, -5.06, 3.95), V(0, -5.08, 3.98), V(S_X, -5.06, 3.95)], 0.09, seg=6)
    # dash lanterns
    for s in (-1, 1):
        lx = s * (S_X + 0.02)
        trim.cyl((lx, 3.7, 4.85), 0.05, 0.5, seg=6)
        trim.cyl((lx, 3.7, 5.12), 0.17, 0.08, seg=8)
        trim.cone((lx, 3.7, 5.65), 0.2, 0.22, seg=8)
        lamp.cyl((lx, 3.7, 5.37), 0.14, 0.42, seg=8)

    # runners: flat brass bars curling up at the front, small curl at the back, with struts
    path = [(-5.05, 0.9), (-5.38, 0.8), (-5.5, 0.5), (-5.32, 0.22), (-4.9, 0.13),
            (0.0, 0.12), (3.3, 0.14), (4.2, 0.28), (4.85, 0.62), (5.3, 1.2), (5.52, 1.9), (5.5, 2.55),
            (5.3, 3.08), (4.98, 3.36), (4.68, 3.32), (4.54, 3.1), (4.62, 2.88), (4.84, 2.84), (4.94, 2.98)]
    path = path[:9] + _catmull(path[8:], 2)[1:]   # smooth the front curl
    for s in (-1, 1):
        x = s * 2.7
        tube(run, [V(x, y, z) for (y, z) in path], [(0.09, 0.14)] * (len(path) - 3) + [(0.08, 0.11), (0.07, 0.09), (0.06, 0.07)],
             seg=6, ref=(0, 0, 1))
        for y in (-3.6, -0.6, 2.4):
            tube(run, [V(x, y, 0.2), V(x, y + 0.12, 0.65), V(x, y, 1.12)], 0.09, seg=6)
    # hitch bracket under the dash
    tube(run, [V(0, 3.1, 1.12), V(0, 4.2, 1.02), V(0, 4.85, 1.0)], 0.1, seg=6)
    run.torus((0, 5.0, 1.0), 0.16, 0.05, seg=8, seg_minor=4, axis="X")

    m.anchor("Sack", (0, -2.2, 1.46))
    m.anchor("Hitch", S_HITCH)
    m.anchor("Seat", (0, 1.95, 2.25))
    m.anchor("Bell", tuple(bell))


# ============================================================== SLEIGH SHAFT
SH_Z = S_HITCH[2]            # shaft height = sleigh hitch height
SH_PAIRS = {"Pair1": 3.6, "Pair2": -4.0}
SH_PAIR_X = 1.7              # reindeer origin offset left/right of the pair centre


@model("SleighShaft", "prop")
def SleighShaft(m):
    wood = m.obj("Poles", "WOODD", "Wood", shade="smooth")
    bars = m.obj("Bars", "TRED")
    gold = m.obj("Fittings", "GOLD", "Metal", shade="smooth")
    px = 0.45
    # double pole: one U-shaped sweep, closed at the front
    u = [(-px, -7.7), (-px, 0.0), (-px, 6.7), (-px * 0.9, 7.2), (-px * 0.55, 7.5), (0.0, 7.62),
         (px * 0.55, 7.5), (px * 0.9, 7.2), (px, 6.7), (px, 0.0), (px, -7.7)]
    tube(wood, [V(x, y, SH_Z) for (x, y) in u], 0.13, seg=8, ref=(0, 0, 1))
    wood.box((0, -7.62, SH_Z), (2 * px + 0.2, 0.22, 0.24), bevel=0.06)     # back yoke
    for y in (-5.2, -1.6, 1.9, 5.3):                                          # crossbars
        wood.cyl((0, y, SH_Z), 0.07, 2 * px, seg=6, axis="X")
    gold.sphere((0, 7.78, SH_Z), 0.17, seg=8, rings=6)                       # finial
    gold.torus((0, -7.95, SH_Z), 0.17, 0.05, seg=8, seg_minor=4, axis="X")   # coupling ring
    for y in (-7.3, 6.4):                                                    # ferrules
        for x in (-px, px):
            gold.cyl((x, y, SH_Z), 0.155, 0.14, seg=8, axis="Y")
    # harness bars (whiffletrees) just behind each pair, with trace rings at the ends
    for name, py in SH_PAIRS.items():
        yb = py - 2.95
        bars.box((0, yb, SH_Z + 0.06), (3.2, 0.22, 0.2), bevel=0.06)
        for s in (-1, 1):
            gold.cyl((s * 1.62, yb, SH_Z + 0.06), 0.13, 0.12, seg=8, axis="X")
            gold.torus((s * 1.62, yb + 0.16, SH_Z + 0.06), 0.11, 0.035, seg=8, seg_minor=3, axis="X")
            gold.cyl((s * px, yb, SH_Z + 0.06), 0.16, 0.26, seg=8, axis="Z")
        m.anchor(name, (0, py, 0))
    m.anchor("Back", (0, -8.0, SH_Z))
    m.extra["PairOffsetX"] = SH_PAIR_X
    m.extra["Length"] = 16


# ==================================================================== SACKS
SACK_H = {1: 1.5, 2: 2.5, 3: 3.5, 4: 4.5, 5: 5.5}


def _gift(m, box_part, box_col, rib_obj, c, size, rot, bow=True):
    """A wrapped gift: box, crossing ribbon bands and a two-loop bow, all rotated by rot (deg)."""
    from mathutils import Euler
    R = Euler(tuple(math.radians(a) for a in rot)).to_matrix().to_4x4()
    c = V(c)
    sx, sy, sz = size
    box = m.obj(box_part, box_col, shade="flat")
    box.box(tuple(c), size, bevel=0.07, rot=R)
    rib_obj.box(tuple(c), (sx + 0.04, 0.18, sz + 0.04), bevel=0.0, rot=R)
    rib_obj.box(tuple(c), (0.18, sy + 0.04, sz + 0.04), bevel=0.0, rot=R)
    if bow:
        for s in (-1, 1):
            off = R @ V(s * 0.15, 0, sz / 2 + 0.1)
            rib_obj.torus(tuple(c + off), 0.14, 0.05, seg=8, seg_minor=4, axis="Y",
                          rot=R @ ry(-s * 35))


def _sack(m, stage):
    hb = {1: 0.75, 2: 1.75, 3: 2.45, 4: 3.1, 5: 3.65}[stage]   # body height
    neck_r = {1: 0.75, 2: 0.95, 3: 1.05, 4: 1.15, 5: 1.3}[stage]
    rim_r = {1: 1.0, 2: 1.15, 3: 1.4, 4: 1.55, 5: 1.75}[stage]
    rmax = {1: 2.45, 2: 2.45, 3: 2.45, 4: 2.42, 5: 2.4}[stage]
    sack = m.obj("Sack", "DRED", "Fabric", shade="smooth")   # deep red velvet
    tie = m.obj("Tie", "GOLD", "Metal", shade="smooth")
    nz = hb + (0.18 if stage > 1 else 0.2)       # neck height
    prof = [(1.6, 0.0), (2.2, 0.1), (rmax * 0.98, 0.32 * hb + 0.1), (rmax, 0.5 * hb + 0.1),
            (rmax * 0.9, 0.72 * hb + 0.1), (rmax * 0.66, 0.9 * hb + 0.08), (neck_r + 0.25, hb),
            (neck_r, nz), (neck_r + 0.1, nz + 0.16), (rim_r, nz + 0.34), (rim_r + 0.1, nz + 0.46),
            (rim_r - 0.12, nz + 0.42), (neck_r - 0.1, nz + 0.2)]
    nk = len(prof)

    def rfn(k, i, a):
        if k >= nk - 5:   # ruffled rim
            return 1.0 + 0.1 * math.sin(8 * a + 0.4)
        lump = 0.045 * math.sin(3 * a + 0.8 * k) + 0.03 * math.sin(5 * a + 1.7 * k)
        fold = 0.11 * max(0.0, (k - 3) / (nk - 8)) * math.sin(8 * a)   # folds gathered by the tie
        return 1.0 + lump + fold

    def zfn(k, i, a):
        if k >= nk - 4:
            return 0.08 * math.cos(8 * a + 0.4)
        if 2 <= k <= 5:
            return 0.06 * math.sin(2 * a + k)
        return 0.0

    seg = 24
    rings = lathe_rings(prof, seg, zfn=zfn, rfn=rfn)
    if stage == 1:   # an almost empty sack slumps: squash and lean the top
        rings = [[(x + 0.25 * max(0.0, z - 0.4), y - 0.1 * max(0.0, z - 0.4), z) for (x, y, z) in r] for r in rings]
    loft(sack, rings, cap0=True, cap1=False)
    fill = nz + (0.05 if stage <= 2 else 0.12)
    lean = 0.25 * max(0.0, fill - 0.4) if stage == 1 else 0.0
    sack.cyl((lean, 0, fill), neck_r - 0.05, 0.12, seg=seg)      # inner fill surface
    # gold cord round the neck: knot, bow loops and two tasselled tails at the front
    cx = 0.25 * max(0.0, nz - 0.4) if stage == 1 else 0.0
    tie.torus((cx, 0, nz + 0.05), neck_r + 0.08, 0.09, seg=18, seg_minor=5)
    kn = V(cx, neck_r + 0.12, nz + 0.05)
    tie.sphere(tuple(kn), 0.14, seg=8, rings=5)
    for s in (-1, 1):
        tie.torus(tuple(kn + V(s * 0.24, 0.02, 0.08)), 0.2, 0.06, seg=10, seg_minor=4, axis="Y",
                  rot=ry(s * 25))
        tail = [kn, kn + V(s * 0.18, 0.12, -0.3), kn + V(s * 0.3, 0.18, -0.65)]
        tube(tie, tail, 0.05, seg=5)
        tie.cone(tuple(kn + V(s * 0.31, 0.19, -0.8)), 0.12, 0.28, seg=6, rot=(180, 0, 0))
    # gift tops poking out of the mouth (stages 3-5)
    rib = m.obj("Ribbon", "WHITE")
    gifts = {
        3: [("GiftGreen", "TGREEN", tie, (-0.4, 0.08, fill + 0.36), (1.05, 1.05, 1.0), (8, -6, 18)),
            ("GiftBlue", "TBLUE", rib, (0.48, -0.18, fill + 0.26), (0.9, 0.9, 0.85), (-10, 9, -12))],
        4: [("GiftGreen", "TGREEN", tie, (-0.48, 0.22, fill + 0.42), (1.15, 1.15, 1.1), (10, -8, 22)),
            ("GiftBlue", "TBLUE", rib, (0.55, 0.18, fill + 0.34), (1.0, 1.0, 0.95), (-12, 10, -14)),
            ("GiftPurple", "PURPLE", tie, (0.02, -0.55, fill + 0.58), (1.0, 1.0, 1.3), (14, 4, 40))],
        5: [("GiftGreen", "TGREEN", tie, (-0.62, 0.3, fill + 0.45), (1.25, 1.25, 1.2), (10, -12, 20)),
            ("GiftBlue", "TBLUE", rib, (0.68, 0.25, fill + 0.35), (1.1, 1.1, 1.0), (-14, 12, -16)),
            ("GiftPurple", "PURPLE", tie, (0.1, -0.62, fill + 0.68), (1.05, 1.05, 1.45), (16, 6, 35)),
            ("GiftWhite", "WHITE", None, (0.0, 0.05, fill + 1.32), (0.9, 0.9, 0.85), (-8, -14, 10)),
            ("GiftBlue", "TBLUE", rib, (0.05, 1.4, fill + 0.05), (0.78, 0.78, 0.72), (-38, 0, 15))],
    }.get(stage, [])
    for (part, col, ribo, c, size, rot) in gifts:
        if ribo is None:   # white box gets green ribbon
            ribo = m.obj("GiftGreen", "TGREEN", shade="flat")
        _gift(m, part, col, ribo, c, size, rot)
    for o in m.objs.values():   # bow and leaning gift face -Y: the player loads from behind
        o.transform(rz(180))
    top = max(v.co.z for o in m.objs.values() for v in o.bm.verts)
    m.anchor("Top", (0, 0, round(top, 3)))
    m.extra["Stage"] = stage


def _make_sack(stage):
    @model("Sack%d" % stage, "prop")
    def _f(m):
        _sack(m, stage)
    return _f


for _st in range(1, 6):
    _make_sack(_st)


# ------------------------------------------------------------ render preview
_orig_render = swt3d.render_models


def _render_with_preview_tints(set_name, made_by_model, views=False):
    import bpy  # noqa: F401
    saved = []
    for made in made_by_model.values():
        for o, ob in made:
            col = PREVIEW_TINT.get(o.tint)
            if o.tint and col:
                bsdf = ob.data.materials[0].node_tree.nodes.get("Principled BSDF")
                saved.append((bsdf, tuple(bsdf.inputs["Base Color"].default_value)))
                lin = [swt3d._srgb_to_lin(c / 255.0) for c in PAL[col]]
                bsdf.inputs["Base Color"].default_value = (*lin, 1.0)
    try:
        return _orig_render(set_name, made_by_model, views=views)
    finally:
        for bsdf, c in saved:
            bsdf.inputs["Base Color"].default_value = c


swt3d.render_models = _render_with_preview_tints

if __name__ == "__main__":
    run_set("Characters")
