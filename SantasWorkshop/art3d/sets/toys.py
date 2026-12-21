"""Set Toys (artist-props): the six belt toys, three gift boxes and the wrap sheet.

Front = Blender +Y (travel direction on the belt), right = +X, up = +Z.
Origin = bottom centre. Units = studs. See CONTRACT.md, "Set Toys".
"""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
from swt3d import model, run_set, PAL, rx, ry, rz  # noqa: E402,F401

import math  # noqa: E402
from mathutils import Vector  # noqa: E402


# Look-dev only: SWT_PREVIEW=1 paints tinted parts in sample colours so a render
# shows what code will do at runtime. Never export with it set.
PREVIEW = os.environ.get("SWT_PREVIEW") == "1"


def tintcol(sample):
    return sample if PREVIEW else "WHITE"


# ------------------------------------------------------------------ helpers
def prism_xz(o, center, poly, depth, bevel=0.0):
    """Extrude a polygon drawn in the X/Z plane (x right, z up) along Y."""
    return o.prism(center, poly, depth, axis=(0, -1, 0), bevel=bevel)


def prism_yz(o, center, poly, width, bevel=0.0):
    """Extrude a polygon drawn in the Y/Z plane (y front, z up) along X."""
    return o.prism(center, poly, width, axis="X", rot=rx(90), bevel=bevel)


def star2d(R, r, n=5, phase=90.0):
    pts = []
    for i in range(n * 2):
        a = math.radians(phase + i * 180.0 / n)
        rad = R if i % 2 == 0 else r
        pts.append((rad * math.cos(a), rad * math.sin(a)))
    return pts


def rrect2d(w, h, c):
    """Chamfered rectangle (8 points, CCW) centred on 0."""
    x, y = w / 2, h / 2
    return [(-x + c, -y), (x - c, -y), (x, -y + c), (x, y - c),
            (x - c, y), (-x + c, y), (-x, y - c), (-x, -y + c)]


def sweep_profile(o, pts, profile, side=(1, 0, 0), sides=None, closed=False, cap=True,
                  scale_fn=None, notch=0.0):
    """Sweep a 2D cross-section along a polyline.

    profile: [(u, v)] with u along the `side` vector and v along tangent x side.
    scale_fn(t) -> (su, sv) scales the section along the path (t in 0..1).
    Corners are mitred so flat ribbons keep their thickness round bends.
    """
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
                off = off - t * notch                   # fishtail (V) cut on the end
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


def rect_prof(w, h, c=0.0):
    """Cross-section for sweep_profile: w along side, h along normal."""
    if c <= 0:
        return [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]
    return rrect2d(w, h, c)


def wheel(o, c, r, w, side, chamfer=0.04, seg=12):
    """Wheel along X with a rounded outer edge only (the inner edge is hidden)."""
    h = w / 2
    prof = [(r, -h * side), (r, (h - chamfer) * side), (r - chamfer, h * side)]
    return o.lathe(prof, center=c, seg=seg, axis="X")


def rivet(o, c, r, axis, depth=0.05):
    o.cyl(c, r, depth, seg=6, axis=axis, r2=r * 0.55)


def ellipsoid_cap(o, center, radii, theta, lift=0.025, seg=12, rings=3, tilt=0.0):
    """A patch that hugs an ellipsoid (radii X, Y, Z) round its +Y pole.
    theta = angular radius in degrees; tilt rotates it down about X (degrees)."""
    prof = []
    for i in range(rings + 1):
        t = math.radians(theta) * (1 - i / rings)
        prof.append((math.sin(t), math.cos(t)))
    a, b, c = radii
    return o.lathe(prof, center=center, seg=seg, axis="Y", rot=(-tilt, 0, 0),
                   scale=(a + lift, c + lift, b + lift))


def on_ellipsoid(center, radii, u, w, lift=0.0):
    """Point on the +Y side of an ellipsoid at x-offset u and z-offset w."""
    a, b, c = radii
    q = max(0.0, 1 - (u / a) ** 2 - (w / c) ** 2)
    return (center[0] + u, center[1] + b * math.sqrt(q) + lift, center[2] + w)


def wrap_patch(o, surf, u0, u1, v0, v1, nu, nv, thick, lift=0.0):
    """A curved slab that hugs a surface. surf(u, v) -> (point, unit normal).
    The slab runs from lift to lift+thick along the normal (blankets, saddles)."""
    verts, faces = [], []
    grid = []
    for i in range(nu + 1):
        row = []
        for j in range(nv + 1):
            u = u0 + (u1 - u0) * i / nu
            v = v0 + (v1 - v0) * j / nv
            p, n = surf(u, v)
            p, n = Vector(p), Vector(n)
            row.append((len(verts), len(verts) + 1))
            verts.append(p + n * lift)
            verts.append(p + n * (lift + thick))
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


def ellipsoid_surf(center, radii):
    """surf(y, phi) for wrap_patch: phi = angle round the Y axis from the top (radians)."""
    cx, cy, cz = center
    a, b, c = radii

    def f(y, phi):
        k = math.sqrt(max(1e-6, 1 - ((y - cy) / b) ** 2))
        p = (cx + a * k * math.sin(phi), y, cz + c * k * math.cos(phi))
        n = Vector((math.sin(phi) / a, (y - cy) / (b * b) * 0.0, math.cos(phi) / c)).normalized()
        return p, n
    return f


def pleated_ring(o, center, r_in, r_out, n, amp, thick):
    """A ruffled collar: a star disc whose points bend alternately up and down."""
    cx, cy, cz = center
    verts = [(cx, cy, cz + thick / 2), (cx, cy, cz - thick / 2)]
    for i in range(2 * n):
        a = 2 * math.pi * i / (2 * n)
        r = r_out if i % 2 == 0 else r_in
        dz = (amp if (i // 2) % 2 == 0 else -amp) if i % 2 == 0 else 0.0
        x, y = cx + r * math.cos(a), cy + r * math.sin(a)
        verts.append((x, y, cz + dz + thick / 2))
        verts.append((x, y, cz + dz - thick / 2))
    faces = []
    m2 = 2 * n
    for i in range(m2):
        a_t, a_b = 2 + 2 * i, 3 + 2 * i
        b_t, b_b = 2 + 2 * ((i + 1) % m2), 3 + 2 * ((i + 1) % m2)
        faces.append((0, a_t, b_t))
        faces.append((1, b_b, a_b))
        faces.append((a_t, a_b, b_b, b_t))
    o.mesh(verts, faces)
    return o


def scale_model(m, k):
    """Uniformly scale everything built so far about the origin."""
    from mathutils import Matrix
    for ob in m.objs.values():
        ob.transform(Matrix.Scale(k, 4))


def top_anchor(m, name="Top"):
    """Anchor at the top centre of everything built so far."""
    zs, xs, ys = [], [], []
    for ob in m.objs.values():
        for v in ob.bm.verts:
            xs.append(v.co.x)
            ys.append(v.co.y)
            zs.append(v.co.z)
    m.anchor(name, ((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, max(zs)))


def cbox(o, center, size, c=0.05, axis="X"):
    """Cheap chamfered box: an 8-sided prism along `axis` (28 tris instead of 44).
    Only the four long edges are chamfered, so use it for bars, beams and slabs."""
    sx, sy, sz = size
    if axis == "X":
        return prism_yz(o, center, rrect2d(sy, sz, c), sx)
    if axis == "Y":
        return prism_xz(o, center, rrect2d(sx, sz, c), sy)
    return o.prism(center, rrect2d(sx, sy, c), sz)


# ===================================================================== TOYS
@model("ToyTrain", "toy")
def ToyTrain(m):
    body = m.obj("Body", "TRED")
    dark = m.obj("Dark", "BLACK")
    trim = m.obj("Trim", "GOLD")
    blue = m.obj("Blue", "TBLUE")
    steel = m.obj("Rods", "STEEL", "Metal")
    lamp = m.obj("Lamp", "WARM", "Neon")

    # --- wheels: two big red drivers + a small leading pair, gold hubs
    for sx in (-1, 1):
        x = 0.6 * sx
        for y in (-0.6, 0.2):
            wheel(body, (x, y, 0.34), 0.34, 0.18, sx)
            trim.cyl((x + 0.1 * sx, y, 0.34), 0.1, 0.05, seg=6, axis="X")
        body.cyl((x * 0.95, 0.84, 0.2), 0.2, 0.14, seg=8, axis="X")
        # connecting rod between the drivers (on the crank pins)
        steel.beam((x + 0.15 * sx, 0.28, 0.26), (x + 0.15 * sx, -0.68, 0.26), 0.05, 0.08, bevel=0.0)
        # handrail along the boiler
        steel.sweep([(0.47 * sx, 0.72, 1.40), (0.47 * sx, -0.25, 1.40)], 0.028, seg=4)

    # --- chassis and footplate
    cbox(dark, (0, 0.0, 0.52), (0.84, 2.0, 0.3), 0.04, axis="Y")
    cbox(dark, (0, -0.02, 0.74), (1.46, 2.2, 0.12), 0.035, axis="Y")
    # buffer beams (blue) with gold buffers
    for y, sy in ((1.06, 1), (-1.16, -1)):
        cbox(blue, (0, y, 0.6), (1.46, 0.14, 0.3), 0.05, axis="X")
        for sx in (-1, 1):
            trim.cyl((0.5 * sx, y + 0.12 * sy, 0.6), 0.1, 0.1, seg=6, axis="Y", r2=0.06)
    # rear coupling hook
    steel.box((0, -1.29, 0.6), (0.08, 0.16, 0.08), bevel=0.0)
    steel.box((0, -1.36, 0.64), (0.2, 0.05, 0.14), bevel=0.0)

    # --- cow-catcher: a V of slats under the front beam
    for xi in (-0.5, -0.25, 0.0, 0.25, 0.5):
        yb = 1.38 - 0.28 * abs(xi) / 0.5
        blue.beam((xi * 0.9, 1.08, 0.48), (xi, yb, 0.06), 0.09, 0.06, bevel=0.0)
    blue.beam((-0.58, 1.08, 0.08), (0.0, 1.4, 0.08), 0.08, 0.1, bevel=0.0)
    blue.beam((0.58, 1.08, 0.08), (0.0, 1.4, 0.08), 0.08, 0.1, bevel=0.0)

    # --- boiler, bands, smokebox and its door
    body.cyl((0, 0.27, 1.24), 0.44, 1.06, seg=14, axis="Y", cap=False)
    for y in (0.02, 0.5):
        trim.cyl((0, y, 1.24), 0.46, 0.07, seg=12, axis="Y", cap=False)
    dark.lathe([(0.46, 0.77), (0.46, 0.95), (0.42, 0.99)], center=(0, 0, 1.24), seg=12,
               axis="Y", cap_bottom=False)
    trim.cyl((0, 0.995, 1.24), 0.38, 0.04, seg=12, axis="Y")
    dark.cyl((0, 1.02, 1.24), 0.33, 0.04, seg=12, axis="Y")
    trim.cyl((0, 1.05, 1.24), 0.06, 0.05, seg=6, axis="Y")

    # chimney with a flared top and a gold lip
    dark.lathe([(0.15, 1.5), (0.14, 1.86), (0.2, 2.06), (0.27, 2.27)],
               center=(0, 0.72, 0), seg=12, cap_bottom=False)
    trim.cyl((0, 0.72, 2.26), 0.29, 0.07, seg=12, cap=False)
    # steam dome and a whistle
    trim.lathe([(0.17, 1.55), (0.17, 1.76), (0.11, 1.86), (0.0, 1.9)],
               center=(0, 0.22, 0), seg=12, cap_bottom=False)
    trim.cyl((0, -0.16, 1.76), 0.05, 0.24, seg=6, r2=0.07)
    # headlamp on the smokebox
    cbox(trim, (0, 0.92, 1.78), (0.22, 0.2, 0.2), 0.04, axis="X")
    lamp.cyl((0, 1.025, 1.78), 0.075, 0.04, seg=6, axis="Y")

    # --- cab
    body.box((0, -0.67, 1.37), (1.24, 0.84, 1.14), bevel=0.06)
    # roof: an arched blue lid with overhang
    hw, th, rise, n = 0.76, 0.1, 0.13, 7
    xs = [(-hw + 2 * hw * i / (n - 1)) for i in range(n)]
    lower = [(x, 1.95 + rise * (1 - (x / hw) ** 2)) for x in xs]
    upper = [(x, z + th) for (x, z) in reversed(lower)]
    prism_xz(blue, (0, -0.67, 0), lower + upper, 1.08)
    # side windows: gold frame, dark pane, glazing bar; a gold star under each
    for sx in (-1, 1):
        trim.box((0.625 * sx, -0.67, 1.56), (0.04, 0.5, 0.46), bevel=0.0)
        dark.box((0.645 * sx, -0.67, 1.56), (0.03, 0.38, 0.34), bevel=0.0)
        prism_yz(trim, (0.64 * sx, -0.67, 1.08), star2d(0.17, 0.075), 0.05)
        # round spectacle windows either side of the boiler
        trim.cyl((0.44 * sx, -0.24, 1.74), 0.12, 0.04, seg=8, axis="Y")
        dark.cyl((0.44 * sx, -0.22, 1.74), 0.085, 0.04, seg=8, axis="Y")
    # back window
    trim.box((0, -1.1, 1.56), (0.6, 0.04, 0.4), bevel=0.0)
    dark.box((0, -1.12, 1.56), (0.48, 0.03, 0.3), bevel=0.0)

    top_anchor(m)

@model("TeddyBear", "toy")
def TeddyBear(m):
    fur = m.obj("Fur", "BROWNL", shade="smooth")
    pad = m.obj("Pads", "CREAM", shade="smooth")
    dark = m.obj("Face", "BLACK", shade="smooth")
    shine = m.obj("Shine", "WHITE", shade="smooth")
    bow = m.obj("BowTie", "TRED")

    # body: a sitting pear
    bc, br = (0, -0.1, 0.68), (0.56, 0.5, 0.63)
    fur.sphere(bc, 1.0, seg=12, rings=8, scale=br)
    # stitched belly patch that hugs the tummy
    ellipsoid_cap(pad, bc, br, 34, lift=0.02, tilt=8)
    for k in range(8):
        ph = 2 * math.pi * (k + 0.5) / 8
        t = math.radians(28)
        a0, a1 = ph - 0.13, ph + 0.13
        pts = []
        for ph2 in (a0, a1):
            x = (br[0] + 0.05) * math.sin(t) * math.cos(ph2)
            zz = (br[2] + 0.05) * math.sin(t) * math.sin(ph2)
            yy = (br[1] + 0.05) * math.cos(t)
            # same tilt as the patch (rotate about X by -8 deg)
            ct, st = math.cos(math.radians(-8)), math.sin(math.radians(-8))
            pts.append((bc[0] + x, bc[1] + yy * ct - zz * st, bc[2] + yy * st + zz * ct))
        fur.sweep(pts, 0.022, seg=3)
    # tail
    fur.sphere((0, -0.6, 0.3), 0.13, seg=6, rings=4)

    # legs stretched forward, feet splayed, soles facing front
    for sx in (-1, 1):
        lc, lr = Vector((0.3 * sx, 0.36, 0.26)), (0.25, 0.42, 0.24)
        ang = -14 * sx
        fur.sphere(tuple(lc), 1.0, seg=8, rings=6, scale=lr, rot=(0, 0, ang))
        R = rz(ang).to_3x3()
        fwd = R @ Vector((0, 1, 0))
        side = R @ Vector((1, 0, 0))
        tip = lc + fwd * (lr[1] - 0.02)
        pad.cyl(tuple(tip + Vector((0, 0, -0.03))), 0.16, 0.05, seg=10, axis=tuple(fwd))
        for (u, w, r) in ((-0.11, 0.12, 0.05), (0.0, 0.155, 0.055), (0.11, 0.12, 0.05)):
            q = max(0.0, 1 - (u / lr[0]) ** 2 - (w / lr[2]) ** 2)
            p = lc + side * u + fwd * (lr[1] * math.sqrt(q) - 0.0) + Vector((0, 0, w))
            pad.cyl(tuple(p), r, 0.05, seg=5, axis=tuple(fwd))

        # arms hanging down and a little forward, paw pads facing in/forward
        ac = Vector((0.5 * sx, 0.02, 0.88))
        rot = (22, -18 * sx, 0)
        fur.sphere(tuple(ac), 1.0, seg=8, rings=5, scale=(0.17, 0.17, 0.34), rot=rot)
        from mathutils import Euler
        Ra = Euler(tuple(math.radians(v) for v in rot)).to_matrix()
        down = Ra @ Vector((0, 0, -1))
        paw = ac + down * 0.3
        pdir = (Vector((0, 0.8, 0)) + down).normalized()
        pad.cyl(tuple(paw + pdir * 0.03), 0.1, 0.04, seg=8, axis=tuple(pdir))

    # head: big and round
    hc, hr = (0, 0.04, 1.66), (0.53, 0.47, 0.46)
    fur.sphere(hc, 1.0, seg=12, rings=8, scale=hr)
    # ears with cream insides
    for sx in (-1, 1):
        ec = (0.37 * sx, -0.02, 2.0)
        fur.sphere(ec, 1.0, seg=8, rings=5, scale=(0.18, 0.09, 0.17))
        pad.cyl((0.37 * sx, 0.05, 1.99), 0.11, 0.04, seg=8, axis="Y")
    # muzzle, nose, smile
    sc_, sr = (0, 0.46, 1.54), (0.24, 0.19, 0.17)
    pad.sphere(sc_, 1.0, seg=10, rings=6, scale=sr)
    dark.sphere(on_ellipsoid(sc_, sr, 0, 0.07, -0.02), 1.0, seg=8, rings=4,
                scale=(0.09, 0.06, 0.06))
    smile = []
    for u in (-0.1, -0.05, 0.0):
        smile.append(on_ellipsoid(sc_, sr, u, -0.07 + 0.25 * u * u * 10 * 0.5, 0.005))
    mouth = smile + [on_ellipsoid(sc_, sr, -u, w - sc_[2], 0.0) for (u, _, w) in
                     reversed([(p[0], p[1], p[2]) for p in smile[:-1]])]
    dark.sweep(mouth, 0.016, seg=4)
    # eyes with a white glint
    for sx in (-1, 1):
        e = on_ellipsoid(hc, hr, 0.17 * sx, 0.12, -0.03)
        dark.sphere(e, 1.0, seg=6, rings=5, scale=(0.065, 0.05, 0.08))
        shine.ico((e[0] - 0.02 * sx, e[1] + 0.035, e[2] + 0.03), 0.03, subdiv=0)

    # bow tie at the neck
    bt = [(-0.27, -0.12), (-0.05, -0.04), (0.05, -0.04), (0.27, -0.12),
          (0.3, 0.0), (0.27, 0.12), (0.05, 0.04), (-0.05, 0.04), (-0.27, 0.12), (-0.3, 0.0)]
    prism_xz(bow, (0, 0.3, 1.24), bt, 0.1)
    cbox(bow, (0, 0.34, 1.24), (0.12, 0.1, 0.13), 0.03, axis="Y")
    scale_model(m, 1.15)
    top_anchor(m)

@model("RockingHorse", "toy")
def RockingHorse(m):
    horse = m.obj("Horse", "WHITE", shade="smooth")
    spots = m.obj("Spots", "SILVER", shade="smooth")
    hair = m.obj("Mane", "BROWN")
    dark = m.obj("Dark", "BLACK", shade="smooth")
    red = m.obj("Red", "TRED")
    blanket = m.obj("Blanket", "TGREEN")
    gold = m.obj("Gold", "GOLD", shade="smooth")

    # --- rockers: a long shallow arc that curls up into a scroll at each end
    R0, zb, RX = 3.4, 0.11, 0.6

    def rocker_z(y):
        return zb + R0 - math.sqrt(R0 * R0 - y * y)
    for sx in (-1, 1):
        x = RX * sx
        main = [(x, y, rocker_z(y)) for y in (-0.95, -0.48, 0.0, 0.48, 0.95)]

        def curl(sign):
            pts = []
            y, z = 0.95 * sign, rocker_z(0.95)
            head = math.atan2(0.95 / math.sqrt(R0 * R0 - 0.9025), 1.0)
            for step in (0.12, 0.1, 0.09, 0.08):
                head += math.radians(42)
                y += sign * step * math.cos(head)
                z += step * math.sin(head)
                pts.append((x, y, z))
            return pts
        path = list(reversed(curl(-1))) + main + curl(1)

        def taper(t):
            e = min(t, 1 - t)
            return (1.0, 0.55 + 0.45 * min(1.0, e / 0.3))
        sweep_profile(red, path, rect_prof(0.16, 0.2), side=(1, 0, 0), scale_fn=taper)
    # cross slats the hooves stand on
    slat_top = {}
    for y in (0.7, -0.8):
        zt = rocker_z(y) + 0.1
        cbox(red, (0, y, zt + 0.05), (2 * RX + 0.2, 0.26, 0.1), 0.035, axis="X")
        slat_top[y] = zt + 0.1

    # --- body, arched neck, head with a flared muzzle
    bc, br = (0, -0.06, 1.22), (0.35, 0.62, 0.33)
    horse.sphere(bc, 1.0, seg=10, rings=8, scale=br)
    horse.sphere((0, 0.46, 1.62), 1.0, seg=8, rings=5, scale=(0.22, 0.22, 0.4), rot=(-32, 0, 0))
    horse.sphere((0, 0.84, 1.94), 1.0, seg=8, rings=6, scale=(0.19, 0.44, 0.2), rot=(-30, 0, 0))
    horse.sphere((0, 0.7, 2.02), 1.0, seg=6, rings=4, scale=(0.21, 0.2, 0.2))       # brow/cheeks
    spots.sphere((0, 1.17, 1.75), 1.0, seg=8, rings=5, scale=(0.155, 0.15, 0.16), rot=(-30, 0, 0))
    # red noseband round the muzzle, gold rings for the bit
    red.torus((0, 1.07, 1.82), 0.17, 0.03, seg=8, seg_minor=3, axis=(0, 0.5, 0.87))
    for sx in (-1, 1):
        dark.ico((0.06 * sx, 1.3, 1.76), 0.035, subdiv=0)                            # nostrils
        dark.sphere((0.17 * sx, 0.78, 2.06), 1.0, seg=6, rings=4, scale=(0.03, 0.045, 0.05))
        horse.cone((0.1 * sx, 0.62, 2.26), 0.085, 0.28, seg=6, rot=(14, 12 * sx, 0))   # ears
        gold.ico((0.15 * sx, 1.12, 1.7), 0.04, subdiv=0)
        red.sweep([(0.15 * sx, 1.12, 1.7), (0.25 * sx, 0.76, 1.46), (0.16 * sx, 0.3, 1.52)],
                  0.03, seg=3)                                                       # reins
    # brass handle through the head
    gold.cyl((0, 0.72, 2.06), 0.04, 0.62, seg=6, axis="X")
    for sx in (-1, 1):
        gold.ico((0.32 * sx, 0.72, 2.06), 0.07, subdiv=0)

    # mane: a chunky scalloped crest down the neck, plus a forelock
    mane = [(0.62, 2.1), (0.46, 1.8), (0.28, 1.52), (0.14, 1.46), (0.2, 1.58), (0.14, 1.68),
            (0.24, 1.76), (0.22, 1.88), (0.34, 1.96), (0.34, 2.06), (0.48, 2.13), (0.56, 2.25)]
    prism_yz(hair, (0, 0, 0), mane, 0.16)
    prism_yz(hair, (0, 0, 0), [(0.6, 2.14), (0.8, 2.18), (0.94, 2.06), (0.86, 2.02), (0.7, 2.28)], 0.13)
    # tail: a bushy tapering sweep
    hair.sweep([(0, -0.62, 1.34), (0, -0.82, 1.3), (0, -0.96, 1.1), (0, -1.0, 0.86)], 0.11, seg=6,
               scale_fn=lambda t: 0.9 + 0.6 * math.sin(t * math.pi) - 0.5 * t)

    # legs splayed onto the slats, black hooves
    for sx in (-1, 1):
        for (yt, yb) in ((0.3, 0.7), (-0.42, -0.8)):
            zt = slat_top[yb]
            top = Vector((0.17 * sx, yt, 1.06))
            bot = Vector((0.3 * sx, yb, zt + 0.1))
            d = bot - top
            horse.cyl(tuple((top + bot) / 2), 0.09, d.length, seg=8, axis=tuple(-d.normalized()),
                      r2=0.13)
            dark.cyl((0.3 * sx, yb, zt + 0.055), 0.11, 0.11, seg=6)

    # dapples on the flanks
    for sx in (-1, 1):
        for (yy, zz, r) in ((-0.32, 1.27, 0.1), (0.1, 1.14, 0.075)):
            k = 1 - ((yy - bc[1]) / br[1]) ** 2 - ((zz - bc[2]) / br[2]) ** 2
            xx = br[0] * math.sqrt(max(0.0, k))
            spots.cyl((sx * (xx + 0.005), yy, zz), r, 0.04, seg=6, axis="X")

    # saddle blanket, saddle, cantle, pommel, stirrups
    surf = ellipsoid_surf(bc, br)
    wrap_patch(blanket, surf, -0.36, 0.2, math.radians(-84), math.radians(84), 2, 6, 0.025, 0.0)
    wrap_patch(red, surf, -0.26, 0.12, math.radians(-52), math.radians(52), 1, 4, 0.045, 0.02)
    cbox(red, (0, -0.27, 1.57), (0.3, 0.08, 0.13), 0.03, axis="X")
    red.ico((0, 0.13, 1.58), 0.07, subdiv=0)
    for sx in (-1, 1):
        red.beam((sx * 0.33, -0.06, 1.28), (sx * 0.36, -0.06, 0.98), 0.07, 0.03, bevel=0.0)
        cbox(gold, (sx * 0.37, -0.06, 0.93), (0.05, 0.16, 0.1), 0.02, axis="X")
    hem = [surf(y, math.radians(84))[0] for y in (-0.36, -0.08, 0.2)]
    for sx in (-1, 1):
        gold.sweep([(sx * p[0], p[1], p[2] - 0.01) for p in hem], 0.028, seg=3)

    top_anchor(m)


@model("ToyRobot", "toy")
def ToyRobot(m):
    body = m.obj("Body", "TBLUE")
    tin = m.obj("Tin", "SILVER", "Metal")
    joint = m.obj("Joints", "IRON", "Metal", shade="smooth")
    gold = m.obj("Gold", "GOLD")
    red = m.obj("Red", "TRED", shade="smooth")
    face = m.obj("Dial", "CREAM")
    dark = m.obj("Dark", "BLACK")
    glow = m.obj("Eyes", "WARM", "Neon")
    bulb = m.obj("Bulb", "TRED", "Neon")

    # feet with rounded toes pointing front, ribbed legs
    for sx in (-1, 1):
        x = 0.27 * sx
        cbox(body, (x, 0.02, 0.12), (0.42, 0.56, 0.24), 0.07, axis="X")
        body.cyl((x, 0.3, 0.12), 0.21, 0.24, seg=12, axis="Z")                    # round toe cap
        joint.cyl((x, 0.0, 0.42), 0.12, 0.4, seg=12, cap=False)
        for z in (0.33, 0.47):
            tin.cyl((x, 0.0, z), 0.15, 0.07, seg=12, cap=False)
    cbox(joint, (0, 0.0, 0.64), (0.86, 0.5, 0.2), 0.06, axis="X")                 # hips

    # torso: a chunky tin box with a dial chest
    body.box((0, 0.0, 1.15), (1.04, 0.72, 0.86), bevel=0.09)
    cbox(tin, (0, 0.37, 1.16), (0.76, 0.05, 0.64), 0.06, axis="Y")               # chest plate
    gold.cyl((0, 0.4, 1.26), 0.21, 0.05, seg=12, axis="Y")                         # dial bezel
    face.cyl((0, 0.43, 1.26), 0.17, 0.06, seg=12, axis="Y")
    red.beam((0, 0.45, 1.26), (0.09, 0.45, 1.36), 0.035, 0.02, bevel=0.0)          # needle
    for a in (150, 90, 30):                                                         # dial ticks
        ca, sa = math.cos(math.radians(a)), math.sin(math.radians(a))
        dark.box((0.13 * ca, 0.45, 1.26 + 0.13 * sa), (0.03, 0.02, 0.06), bevel=0.0,
                 rot=(0, a - 90, 0))
    for i, (bx, col) in enumerate(((-0.2, red), (0.0, gold), (0.2, red))):           # buttons
        col.cyl((bx, 0.41, 0.97), 0.065, 0.07, seg=8, axis="Y", r2=0.05)
    for xx in (-0.27, 0.27):                                                         # side grilles
        for zz in (1.1, 1.18, 1.26):
            dark.box((xx, 0.4, zz), (0.12, 0.02, 0.035), bevel=0.0)

    # shoulders, ribbed arms, pincer hands
    for sx in (-1, 1):
        x = 0.6 * sx
        joint.sphere((x, 0.0, 1.42), 0.13, seg=8, rings=4)
        tin.cyl((x + 0.04 * sx, 0.04, 1.1), 0.1, 0.5, seg=8, cap=False, rot=(8, 0, 0))
        for z in (1.2, 1.02):
            body.cyl((x + 0.04 * sx, 0.04 + (1.1 - z) * 0.14, z), 0.125, 0.07, seg=8, cap=False)
        joint.cyl((x + 0.05 * sx, 0.08, 0.83), 0.09, 0.1, seg=8)
        gold.torus((x + 0.05 * sx, 0.1, 0.68), 0.12, 0.04, seg=6, seg_minor=4, axis="X",
                   arc=250, rot=(205, 0, 0))

    # neck and head
    joint.cyl((0, 0, 1.64), 0.15, 0.14, seg=10, cap=False)
    tin.box((0, 0.0, 1.95), (0.76, 0.62, 0.56), bevel=0.09)
    for sx in (-1, 1):
        gold.cyl((0.18 * sx, 0.31, 2.0), 0.13, 0.05, seg=10, axis="Y")             # eye rims
        glow.cyl((0.18 * sx, 0.335, 2.0), 0.095, 0.04, seg=10, axis="Y")
        joint.cyl((0.4 * sx, 0, 1.95), 0.12, 0.08, seg=6, axis="X")                 # ear bolts
        red.cyl((0.46 * sx, 0, 1.95), 0.09, 0.06, seg=8, axis="X")
    dark.box((0, 0.31, 1.78), (0.38, 0.04, 0.12), bevel=0.0)                        # mouth slot
    for xx in (-0.12, -0.04, 0.04, 0.12):
        tin.box((xx, 0.325, 1.78), (0.035, 0.03, 0.12), bevel=0.0)                  # teeth
    # antenna with a glowing bulb
    joint.cyl((0, 0, 2.3), 0.025, 0.24, seg=6)
    gold.cyl((0, 0, 2.27), 0.07, 0.04, seg=8)
    bulb.sphere((0, 0, 2.47), 0.09, seg=8, rings=6)
    # wind-up key on the back: a flat butterfly handle on a short shaft
    gold.cyl((0, -0.44, 1.2), 0.045, 0.2, seg=6, axis="Y")
    key = []
    for i in range(12):
        a = 2 * math.pi * (i + 0.5) / 12
        r = 0.05 + 0.15 * abs(math.sin(a)) ** 1.3
        key.append((-0.62 + 0.75 * r * math.cos(a), 1.2 + r * math.sin(a)))
    prism_yz(gold, (0, 0, 0), key, 0.06)

    top_anchor(m)


@model("ToyPlane", "toy")
def ToyPlane(m):
    body = m.obj("Body", "TRED")
    wings = m.obj("Wings", "YELLOW")
    dark = m.obj("Dark", "BLACK")
    wood = m.obj("Struts", "WOODD")
    white = m.obj("White", "WHITE")
    blue = m.obj("Blue", "TBLUE")
    gold = m.obj("Gold", "GOLD", "Metal")
    fur = m.obj("Pilot", "BROWNL", shade="smooth")
    cream = m.obj("Muzzle", "CREAM", shade="smooth")
    glass = m.obj("Screen", "GLASS", "Glass", collide=False)
    ZF = 0.75

    # fuselage: a fat tapered lathe, engine cowling and a dark engine face
    body.lathe([(0.1, -1.22), (0.2, -0.86), (0.32, -0.3), (0.36, 0.22), (0.37, 0.6), (0.33, 0.76)],
               center=(0, 0, ZF), seg=12, axis="Y")
    gold.cyl((0, 0.66, ZF), 0.39, 0.14, seg=12, axis="Y", cap=False)
    dark.cyl((0, 0.78, ZF), 0.3, 0.05, seg=12, axis="Y")
    # spinner and a two-blade propeller with yellow tips, set at a jaunty angle
    body.cone((0, 0.93, ZF), 0.13, 0.26, seg=10, axis="Y")
    blade = [(-0.05, 0.06), (0.05, 0.06), (0.1, 0.3), (0.08, 0.5), (0.0, 0.56), (-0.08, 0.5),
             (-0.1, 0.3)]
    tip = [(-0.095, 0.4), (0.095, 0.4), (0.08, 0.5), (0.0, 0.56), (-0.08, 0.5)]
    for k, ang in enumerate((25, 205)):
        ca, sa = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        rot2 = lambda pts: [(x * ca - z * sa, x * sa + z * ca) for (x, z) in pts]  # noqa: E731
        prism_xz(wood, (0, 0.86, ZF), rot2(blade), 0.05)
        prism_xz(wings, (0, 0.865, ZF), rot2([(x * 1.06, z + 0.005) for (x, z) in tip]), 0.06)

    # wings: aerofoil sections swept along X with rounded tips
    foil = [(0.28, 0.0), (0.2, 0.055), (-0.14, 0.045), (-0.28, 0.0), (-0.14, -0.035), (0.2, -0.04)]

    def wing(y, z, half):
        xs = (-half, -half + 0.12, 0.0, half - 0.12, half)
        sweep_profile(wings, [(x, y, z) for x in xs], foil, side=(0, 1, 0),
                      scale_fn=lambda t: (0.55, 0.7) if t in (0.0, 1.0) else (1.0, 1.0))
    wing(0.24, 0.5, 0.95)
    wing(0.32, 1.36, 1.0)
    # tailplane and a round-topped fin
    sweep_profile(wings, [(x, -0.98, ZF + 0.04) for x in (-0.46, -0.36, 0.0, 0.36, 0.46)],
                  [(u * 0.6, v * 0.8) for (u, v) in foil], side=(0, 1, 0),
                  scale_fn=lambda t: (0.6, 0.7) if t in (0.0, 1.0) else (1.0, 1.0))
    fin = [(-0.8, ZF + 0.08), (-1.2, ZF + 0.02), (-1.24, ZF + 0.42), (-1.16, ZF + 0.6),
           (-1.04, ZF + 0.62), (-0.94, ZF + 0.44)]
    prism_yz(body, (0, 0, 0), fin, 0.07)
    for sx in (-1, 1):
        prism_yz(white, (0.045 * sx, -1.08, ZF + 0.38), star2d(0.11, 0.05), 0.03)

    # roundels on the top wing: a blue disc with a white star
    for sx in (-1, 1):
        blue.cyl((0.68 * sx, 0.32, 1.40), 0.2, 0.06, seg=12)
        white.prism((0.68 * sx, 0.32, 1.435), star2d(0.15, 0.065), 0.03)

    # struts: interplane pairs and cabane struts
    for sx in (-1, 1):
        for yy in (0.16, 0.44):
            wood.beam((0.72 * sx, yy, 0.52), (0.72 * sx, yy + 0.06, 1.34), 0.06, 0.06, bevel=0.0)
        wood.beam((0.14 * sx, 0.5, ZF + 0.3), (0.3 * sx, 0.44, 1.34), 0.05, 0.05, bevel=0.0)
        wood.beam((0.14 * sx, 0.2, ZF + 0.3), (0.3 * sx, 0.2, 1.34), 0.05, 0.05, bevel=0.0)
    # landing gear: V struts, axle and fat wheels with white hubs
    for sx in (-1, 1):
        wheel(dark, (0.42 * sx, 0.42, 0.21), 0.21, 0.13, sx, seg=12)
        white.cyl((0.5 * sx, 0.42, 0.21), 0.09, 0.04, seg=8, axis="X")
        wood.beam((0.12 * sx, 0.6, ZF - 0.3), (0.34 * sx, 0.42, 0.21), 0.06, 0.06, bevel=0.0)
        wood.beam((0.12 * sx, 0.22, ZF - 0.3), (0.34 * sx, 0.42, 0.21), 0.06, 0.06, bevel=0.0)
    wood.cyl((0, 0.42, 0.21), 0.035, 0.72, seg=6, axis="X")
    # tail skid with a tiny wheel
    wood.beam((0, -1.02, ZF - 0.12), (0, -1.08, 0.12), 0.05, 0.05, bevel=0.0)
    dark.cyl((0, -1.08, 0.08), 0.08, 0.06, seg=8, axis="X")

    # cockpit with a little windscreen and a teddy pilot in goggles and a scarf
    dark.cyl((0, -0.3, ZF + 0.32), 0.21, 0.06, seg=12)
    glass.box((0, -0.06, ZF + 0.43), (0.3, 0.03, 0.16), bevel=0.0, rot=(-25, 0, 0))
    hc = (0, -0.3, ZF + 0.55)
    fur.sphere(hc, 0.2, seg=10, rings=7)
    for sx in (-1, 1):
        fur.ico((0.15 * sx, -0.32, ZF + 0.71), 0.075, subdiv=1)
        gold.cyl((0.075 * sx, -0.13, ZF + 0.61), 0.06, 0.05, seg=8, axis=(0, 0.95, 0.3))
        glass.cyl((0.075 * sx, -0.115, ZF + 0.615), 0.045, 0.03, seg=8, axis=(0, 0.95, 0.3))
    cbox(dark, (0, -0.31, ZF + 0.64), (0.41, 0.34, 0.05), 0.02, axis="X")          # goggle strap
    cream.sphere((0, -0.13, ZF + 0.5), 1.0, seg=8, rings=5, scale=(0.1, 0.07, 0.075))
    dark.ico((0, -0.07, ZF + 0.53), 0.035, subdiv=0)
    sweep_profile(white, [(0, -0.4, ZF + 0.4), (0.05, -0.58, ZF + 0.43), (-0.03, -0.74, ZF + 0.38),
                          (0.04, -0.9, ZF + 0.42)], rect_prof(0.13, 0.035), side=(0, 0, 1))

    top_anchor(m)


@model("JackInTheBox", "toy")
def JackInTheBox(m):
    box = m.obj("Box", "TRED")
    blue = m.obj("Panels", "TBLUE")
    green = m.obj("Sides", "TGREEN")
    gold = m.obj("Gold", "GOLD")
    spring = m.obj("Spring", "STEEL", "Metal", shade="smooth")
    ruff = m.obj("Ruff", "WHITE")
    skin = m.obj("Face", "SKIN", shade="smooth")
    dark = m.obj("Dark", "BLACK", shade="smooth")
    blush = m.obj("Cheeks", "BLUSH", shade="smooth")
    hat_r = m.obj("HatRed", "TRED", shade="smooth")
    hat_g = m.obj("HatGreen", "TGREEN", shade="smooth")
    B, H = 1.3, 1.3                      # box width and height

    # --- the box: red body, gold corner posts, inset panels with gold stars
    cbox(box, (0, 0, 0.06), (B + 0.12, B + 0.12, 0.12), 0.04, axis="X")
    box.box((0, 0, 0.12 + (H - 0.12) / 2), (B, B, H - 0.12), bevel=0.05)
    for sx in (-1, 1):
        for sy in (-1, 1):
            cbox(gold, (sx * B / 2, sy * B / 2, 0.7), (0.13, 0.13, 1.18), 0.035, axis="Z")
    for sy in (-1, 1):
        cbox(blue, (0, sy * (B / 2 + 0.01), 0.7), (0.96, 0.04, 0.9), 0.05, axis="Y")
        prism_xz(gold, (0, sy * (B / 2 + 0.035), 0.7), star2d(0.34, 0.15), 0.04)
    for sx in (-1, 1):
        cbox(green, (sx * (B / 2 + 0.01), 0, 0.7), (0.04, 0.96, 0.9), 0.05, axis="X")
    prism_yz(gold, (-(B / 2 + 0.035), 0, 0.7), star2d(0.34, 0.15), 0.04)
    cbox(dark, (0, 0, H + 0.005), (B - 0.16, B - 0.16, 0.03), 0.02, axis="X")    # open top

    # lid hinged at the back edge, flung open past upright (inside face shows blue)
    hinge = Vector((0, -B / 2, H))
    ang = 116

    def lidpt(p):
        c, s_ = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        return tuple(hinge + Vector((p[0], p[1] * c - p[2] * s_, p[1] * s_ + p[2] * c)))
    box.box(lidpt((0, B / 2 + 0.03, 0.06)), (B + 0.08, B + 0.06, 0.12), bevel=0.04, rot=(ang, 0, 0))
    blue.box(lidpt((0, B / 2 + 0.03, -0.015)), (B - 0.3, B - 0.3, 0.04), bevel=0.0, rot=(ang, 0, 0))
    cbox(gold, lidpt((0, B + 0.07, 0.04)), (0.26, 0.06, 0.1), 0.02, axis="X")       # latch

    # crank on the right side
    gold.cyl((B / 2 + 0.05, 0, 0.78), 0.13, 0.06, seg=8, axis="X")
    gold.cyl((B / 2 + 0.12, 0, 0.78), 0.045, 0.16, seg=6, axis="X")
    gold.beam((B / 2 + 0.2, 0, 0.84), (B / 2 + 0.2, 0.06, 0.44), 0.07, 0.07, bevel=0.0)
    box.cyl((B / 2 + 0.3, 0.06, 0.44), 0.075, 0.2, seg=8, axis="X", bevel=0.02)

    # --- spring, ruff collar, jester head
    pts = []
    turns, n = 3.0, 19
    for i in range(n):
        a = 2 * math.pi * turns * i / (n - 1)
        pts.append((0.17 * math.cos(a), 0.17 * math.sin(a), H + 0.02 + 0.42 * i / (n - 1)))
    spring.sweep(pts, 0.04, seg=4)
    pleated_ring(ruff, (0, 0.02, H + 0.5), 0.33, 0.5, 10, 0.07, 0.08)
    hc, hr = (0, 0.04, H + 0.82), (0.33, 0.31, 0.31)
    skin.sphere(hc, 1.0, seg=12, rings=8, scale=hr)
    # face: eyes, round red nose, rosy cheeks, a wide grin
    for sx in (-1, 1):
        dark.sphere(on_ellipsoid(hc, hr, 0.11 * sx, 0.06, -0.025), 1.0, seg=6, rings=4,
                    scale=(0.04, 0.035, 0.06))
        blush.cyl(on_ellipsoid(hc, hr, 0.19 * sx, -0.05, -0.012), 0.065, 0.03, seg=8,
                  axis=(0.55 * sx, 0.83, -0.1))
    hat_r.sphere(on_ellipsoid(hc, hr, 0, -0.02, 0.03), 0.08, seg=8, rings=4)
    grin = [on_ellipsoid(hc, hr, u, -0.11 - 0.5 * (0.15 ** 2 - u * u) * 4, 0.005)
            for u in (-0.15, -0.08, 0.0, 0.08, 0.15)]
    dark.sweep(grin, 0.022, seg=4)

    # jester hat: green cap, gold band, three floppy points with bells
    cap = [(0.35 * math.sin(math.radians(t)), 0.35 * math.cos(math.radians(t))) for t in (64, 40, 18, 0)]
    hat_g.lathe(cap, center=hc, seg=12, rot=(-14, 0, 0))
    gold.cyl((0, hc[1] - 0.035, hc[2] + 0.15), 0.325, 0.07, seg=12, cap=False, rot=(-14, 0, 0))
    tips = []
    for (obj, path) in (
            (hat_r, [(-0.16, 0.0, H + 1.08), (-0.4, 0.02, H + 1.22), (-0.6, 0.04, H + 1.16),
                     (-0.68, 0.06, H + 0.98)]),
            (hat_r, [(0.16, 0.0, H + 1.08), (0.4, 0.02, H + 1.22), (0.6, 0.04, H + 1.16),
                     (0.68, 0.06, H + 0.98)]),
            (hat_g, [(0, -0.08, H + 1.08), (0, -0.18, H + 1.26), (0, -0.34, H + 1.32),
                     (0, -0.48, H + 1.22)])):
        obj.sweep(path, 0.13, seg=6, scale_fn=lambda t: 1.0 - 0.78 * t)
        tips.append(path[-1])
    for t in tips:
        gold.sphere((t[0] * 1.03, t[1] - 0.01, t[2] - 0.06), 0.075, seg=6, rings=4)

    top_anchor(m)


# ==================================================================== GIFTS
def gift(m, W, H, D):
    """A wrapped present: lid with overhang, crossing ribbon bands, a four-loop bow
    with notched tails, and a tag on a string on the FRONT face. W/H/D = overall
    size including the bow. Paper/Ribbon/Bow/Tag are WHITE: code tints them."""
    paper = m.obj("Paper", tintcol("TRED"), tint="Paper")
    ribbon = m.obj("Ribbon", tintcol("GOLD"), tint="Ribbon")
    bow = m.obj("Bow", tintcol("GOLD"), tint="Ribbon", shade="smooth")
    tag = m.obj("Tag", tintcol("TGREEN"), tint="Tag")
    k = min(W, D) / 2.2                      # bow scale
    o = 0.07                                 # lid overhang
    Hl = min(0.34, 0.2 * H + 0.04)           # lid height
    Hx = H - 0.56 * k                        # box height (bow sits above)
    Wb, Db = W - 2 * o, D - 2 * o
    paper.box((0, 0, (Hx - 0.03) / 2), (Wb, Db, Hx - 0.03), bevel=0.04)
    paper.box((0, 0, Hx - Hl / 2), (W, D, Hl), bevel=0.04)

    # ribbon bands: hug the body, step out under the lid skirt, cross on top
    rw, e = 0.3 * k, 0.02
    zl = Hx - Hl
    for axis, half_b, half_l, th in (("X", Wb / 2, W / 2, 0.04), ("Y", Db / 2, D / 2, 0.055)):
        pr = [(half_b + th / 2, 0.03), (half_b + th / 2, zl - th / 2), (half_l + th / 2, zl - th / 2),
              (half_l + th / 2, Hx + th / 2), (-half_l - th / 2, Hx + th / 2),
              (-half_l - th / 2, zl - th / 2), (-half_b - th / 2, zl - th / 2), (-half_b - th / 2, 0.03)]
        if axis == "X":
            pts, side = [(a, 0, z) for (a, z) in pr], (0, 1, 0)
        else:
            pts, side = [(0, a, z) for (a, z) in pr], (1, 0, 0)
        sweep_profile(ribbon, pts, rect_prof(rw, th), side=side)
    _ = e

    # the bow: knot, two big loops along X, two smaller ones front/back, two tails
    zt = Hx + 0.055
    kc = Vector((0, 0, zt + 0.08 * k))
    bow.box(tuple(kc), (0.36 * k, 0.32 * k, 0.24 * k), bevel=0.07 * k)
    prof = rect_prof(0.34 * k, 0.05)

    def loop(direction, elev, L, Wl, n=9):
        d = Vector(direction).normalized()
        ax = (d * math.cos(math.radians(elev)) + Vector((0, 0, math.sin(math.radians(elev))))).normalized()
        perp = Vector((0, 0, 1)) - ax * ax.dot(Vector((0, 0, 1)))
        perp.normalize()
        side = ax.cross(perp).normalized()
        pts = []
        for i in range(n):
            t = 2 * math.pi * i / n
            r = (1 - math.cos(t)) / 2
            pts.append(tuple(kc + ax * (L * r) + perp * (Wl * math.sin(t) * (0.35 + 0.65 * r))))
        sweep_profile(bow, pts, prof, side=tuple(side), closed=True,
                      scale_fn=lambda tt: (0.5 + 0.5 * (1 - math.cos(2 * math.pi * tt)) / 2, 1.0))
    loop((1, 0.12, 0), 26, 0.7 * k, 0.32 * k, n=10)
    loop((-1, -0.12, 0), 26, 0.7 * k, 0.32 * k, n=10)
    loop((0.15, 1, 0), 48, 0.5 * k, 0.26 * k, n=9)
    loop((-0.15, -1, 0), 48, 0.5 * k, 0.26 * k, n=9)
    for sx in (-1, 1):
        dirv = Vector((0.75 * sx, 0.66 * sx, 0)).normalized()
        if sx < 0:
            dirv = Vector((-0.6, 0.8, 0)).normalized()
        else:
            dirv = Vector((0.75, -0.66, 0)).normalized()
        sidev = Vector((-dirv.y, dirv.x, 0))
        pts = [kc + Vector((0, 0, -0.05 * k)), kc + dirv * 0.32 * k + Vector((0, 0, -0.1 * k)),
               kc + dirv * 0.62 * k + Vector((0, 0, -0.1 * k)), kc + dirv * 0.82 * k + Vector((0, 0, -0.04 * k))]
        sweep_profile(bow, [tuple(p) for p in pts],
                      [(-0.11 * k, -0.02), (0, -0.02), (0.11 * k, -0.02), (0.11 * k, 0.02), (0, 0.02),
                       (-0.11 * k, 0.02)], side=tuple(sidev), notch=0.09 * k)

    # tag on a string, tied to the ribbon at the lid's front edge, card on the front face
    tw, thh = 0.8 * max(0.9, k), 0.6 * max(0.9, k)
    yf = Db / 2 + 0.035
    tcx = min(Wb / 2 - tw / 2 - 0.08, rw / 2 + 0.12 + tw / 2)
    tcz = zl - 0.16 - thh / 2
    tilt = -10.0
    shape = [(-tw / 2 + 0.16, -thh / 2), (tw / 2, -thh / 2), (tw / 2, thh / 2), (-tw / 2 + 0.16, thh / 2),
             (-tw / 2, thh / 2 - 0.16), (-tw / 2, -thh / 2 + 0.16)]
    ca, sa = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
    shape = [(x * ca - z * sa, x * sa + z * ca) for (x, z) in shape]
    prism_xz(tag, (tcx, yf, tcz), shape, 0.06, bevel=0.012)
    hx, hz = -tw / 2 + 0.11, 0.0
    hole = (tcx + hx * ca - hz * sa, yf + 0.035, tcz + hx * sa + hz * ca)
    ribbon.sweep([(rw / 2 - 0.02, Db / 2 + 0.06, zl - 0.03), (rw / 2 + 0.06, Db / 2 + 0.07, zl - 0.16),
                  hole], 0.028, seg=4)
    ribbon.torus(hole, 0.05, 0.018, seg=6, seg_minor=3, axis="Y")
    m.anchor("Tag", (tcx, yf + 0.03, tcz))
    m.anchor("Lid", (0, 0, Hx))              # lid top centre (for stacking in piles/sacks)
    top_anchor(m)


@model("GiftBox", "gift")
def GiftBox(m):
    gift(m, 2.2, 2.0, 2.2)


@model("GiftBoxTall", "gift")
def GiftBoxTall(m):
    gift(m, 1.8, 2.6, 1.8)


@model("GiftBoxWide", "gift")
def GiftBoxWide(m):
    gift(m, 2.6, 1.6, 2.0)


@model("WrapSheet", "fx")
def WrapSheet(m):
    """A 2.8 x 2.8 sheet of wrapping paper, corners curling up. Origin = centre."""
    paper = m.obj("Paper", tintcol("TRED"), tint="Paper", shade="smooth")
    S, n = 2.8, 8

    def z(x, y):
        u, v = abs(x) / (S / 2), abs(y) / (S / 2)
        curl = 0.075 * (u * v) ** 2.2                         # corners lift
        wave = 0.008 * math.sin(3.1 * x + 1.3) * math.cos(2.3 * y)
        return curl + wave

    def surf(x, y):
        h = 0.02
        dzdx = (z(x + h, y) - z(x - h, y)) / (2 * h)
        dzdy = (z(x, y + h) - z(x, y - h)) / (2 * h)
        return (x, y, z(x, y) - 0.035), Vector((-dzdx, -dzdy, 1)).normalized()
    wrap_patch(paper, surf, -S / 2, S / 2, -S / 2, S / 2, n, n, 0.03, -0.015)


run_set("Toys")
