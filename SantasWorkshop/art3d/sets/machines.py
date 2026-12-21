"""Set Machines (artist-machines): the production line of Santa's Workshop Tycoon.

Run:  $BPY art3d/sets/machines.py [--only A,B] [--views] [--no-render]

Front = Blender +Y, right = +X, up = +Z. Roblox model space = (bx, bz, -by). Units = studs.
The belt top is Z = 3.0 everywhere; rubber 4.0 wide, 5.2 with the side frames.

Belt attachments (TurnGate, DamageChecker, Repairer, MagicMaker): the origin is the belt
centreline on the GROUND at the station and +Y (Roblox LookVector) is the direction of travel,
so `Path:cframeAt(s)` moved down 3 studs places them. Side machinery stands on the right of
travel (+X), which is the OUTSIDE of Belt1Arc; screens and dials face the player inside (-X).
"""
import sys, os, math
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lib"))
from swt3d import model, run_set, PAL, rx, ry, rz  # noqa: E402,F401
from mathutils import Vector, Matrix  # noqa: E402

TAU = 2 * math.pi
UP = Vector((0, 0, 1))
BELT_TOP = 3.0
PLACEMENT = ("origin = belt centreline at ground level; +Y Blender (LookVector) = travel; "
             "belt top Z=3 (Roblox Y=3); side machinery on +X (outside of Belt1Arc)")


# ------------------------------------------------------------------ helpers
def axis_mat(axis):
    """Matrix turning a Z-aligned shape to `axis` ("X", "Y", "Z" or a vector)."""
    if axis in ("Z", None):
        return Matrix.Identity(4)
    if axis == "X":
        return ry(90)
    if axis == "Y":
        return rx(-90)
    v = Vector(axis).normalized()
    return Vector((0, 0, 1)).rotation_difference(v).to_matrix().to_4x4()


def _tangent(P, i):
    if i == 0:
        d = P[1] - P[0]
    elif i == len(P) - 1:
        d = P[-1] - P[-2]
    else:
        d = P[i + 1] - P[i - 1]
    return d.normalized()


def _faces_between(M, N, cap):
    faces = []
    for i in range(N - 1):
        for j in range(M):
            a, b = i * M + j, i * M + (j + 1) % M
            faces.append((a, b, b + M, a + M))
    if cap:
        faces.append(tuple(reversed(range(M))))
        faces.append(tuple(range((N - 1) * M, N * M)))
    return faces


def sweep_profile(o, pts, prof, normals=None, cap=True, uscale=None):
    """Sweep a closed section [(u, dz)] along a 3D path. u runs along the horizontal
    right-normal of the path (or the given normals), dz is added to the point's Z."""
    P = [Vector(p) for p in pts]
    N = len(P)
    pf = prof if callable(prof) else (lambda t: prof)
    M = len(pf(0.0))
    verts = []
    for i, p in enumerate(P):
        if normals is not None:
            n = Vector(normals[i])
        else:
            t = _tangent(P, i)
            h = Vector((t.x, t.y, 0)).normalized()
            n = Vector((h.y, -h.x, 0))
        s = uscale(i / (N - 1)) if uscale else 1.0
        for (u, dz) in pf(i / (N - 1)):
            q = p + n * (u * s)
            verts.append((q.x, q.y, q.z + dz))
    o.mesh(verts, _faces_between(M, N, cap))
    return o


def sweep_planar(o, pts, prof, side=(0, 1, 0), cap=True):
    """Sweep a closed section [(u, v)] along a path lying in a plane: u runs along the
    in-plane normal (side x tangent), v along `side` (the plane normal)."""
    P = [Vector(p) for p in pts]
    sv = Vector(side).normalized()
    verts = []
    for i, p in enumerate(P):
        n = sv.cross(_tangent(P, i)).normalized()
        for (u, v) in prof:
            verts.append(tuple(p + n * u + sv * v))
    o.mesh(verts, _faces_between(len(prof), len(P), cap))
    return o


def rmf(P):
    """Rotation-minimising frames (T, N1, N2) along a polyline."""
    T = [_tangent(P, i) for i in range(len(P))]
    n1 = T[0].cross(UP)
    if n1.length < 1e-3:
        n1 = T[0].cross(Vector((0, 1, 0)))
    n1.normalize()
    out = []
    for i in range(len(P)):
        if i > 0:
            n1 = T[i - 1].rotation_difference(T[i]) @ n1
            n1 = (n1 - T[i] * n1.dot(T[i])).normalized()
        out.append((T[i], n1, T[i].cross(n1)))
    return out


def candy_tube(oa, ob, pts, r, band=0.7, tilt=40.0, seg=6, bend=8.0, caps=True, phase=0):
    """A round tube along `pts`, striped like a candy cane: bands of length `band`
    alternate between objects oa and ob, each cut on a tilted ring."""
    P = [Vector(p) for p in pts]
    L = [0.0]
    for i in range(len(P) - 1):
        L.append(L[-1] + (P[i + 1] - P[i]).length)
    total = L[-1]
    S = [k * band for k in range(int(total / band) + 1)] + [total]
    for i in range(1, len(P) - 1):
        a = P[i] - P[i - 1]
        b = P[i + 1] - P[i]
        if a.length > 1e-6 and b.length > 1e-6 and math.degrees(a.angle(b)) > bend:
            S.append(L[i])
    S.sort()
    S2 = [S[0]]
    for s in S[1:]:
        if s - S2[-1] > 0.04:
            S2.append(s)
    S2[-1] = total
    Q, j = [], 0
    for s in S2:
        while j < len(P) - 2 and L[j + 1] < s:
            j += 1
        sl = L[j + 1] - L[j]
        f = 0.0 if sl < 1e-9 else (s - L[j]) / sl
        Q.append(P[j].lerp(P[j + 1], max(0.0, min(1.0, f))))
    F = rmf(Q)
    k = math.tan(math.radians(tilt)) * r
    rings = []
    for i, (q, (t, n1, n2)) in enumerate(zip(Q, F)):
        kk = 0.0 if (i == 0 or i == len(Q) - 1) else k
        rings.append([q + (n1 * math.cos(a) + n2 * math.sin(a)) * r + t * (kk * math.sin(a))
                      for a in (TAU * jj / seg for jj in range(seg))])
    acc = {0: ([], []), 1: ([], [])}
    for i in range(len(Q) - 1):
        which = (int(((S2[i] + S2[i + 1]) / 2) / band) + phase) % 2
        verts, faces = acc[which]
        b0 = len(verts)
        verts += [tuple(v) for v in rings[i]] + [tuple(v) for v in rings[i + 1]]
        for jj in range(seg):
            faces.append((b0 + jj, b0 + (jj + 1) % seg, b0 + seg + (jj + 1) % seg, b0 + seg + jj))
        if caps and i == 0:
            faces.append(tuple(b0 + jj for jj in reversed(range(seg))))
        if caps and i == len(Q) - 2:
            faces.append(tuple(b0 + seg + jj for jj in range(seg)))
    for which, o in ((0, oa), (1, ob)):
        verts, faces = acc[which]
        if verts:
            o.mesh(verts, faces)


def helix_bands(objs, center, r0, r1, z0, z1, n=8, turns=0.5, rows=8, sub=2, a0=0.0):
    """Side wall of a cylinder/cone (radius r0 at z0 -> r1 at z1) cut into n helical
    bands that alternate between the objects in `objs` (open surface, no caps)."""
    cx, cy = center[0], center[1]
    acc = [([], []) for _ in objs]
    for k in range(n):
        verts, faces = acc[k % len(objs)]
        b0 = len(verts)
        for rw in range(rows + 1):
            f = rw / rows
            z = z0 + (z1 - z0) * f
            rad = r0 + (r1 - r0) * f
            for s in range(sub + 1):
                a = a0 + TAU * k / n + TAU / n * s / sub + TAU * turns * f
                verts.append((cx + rad * math.cos(a), cy + rad * math.sin(a), z))
        for rw in range(rows):
            for s in range(sub):
                i = b0 + rw * (sub + 1) + s
                faces.append((i, i + 1, i + sub + 2, i + sub + 1))
    for (verts, faces), o in zip(acc, objs):
        o.mesh(verts, faces)


def gear(o, center, R, teeth, depth, axis="Z", tooth=0.3, rim=0.3, hub=0.45, spokes=5,
         spoke_w=0.32, spin=0.0):
    """Cartoon gear: toothed rim, spokes and a hub, lying in the plane normal to axis."""
    A = axis_mat(axis) @ rz(spin)
    M = Matrix.Translation(Vector(center)) @ A
    Rr = R - tooth
    Ri = Rr - rim
    prof = []
    for t in range(teeth):
        a0, w = TAU * t / teeth, TAU / teeth
        for fa, rr in ((0.0, Rr), (0.12, R), (0.40, R), (0.52, Rr)):
            prof.append((a0 + w * fa, rr))
    n = len(prof)
    verts = []
    for z in (depth / 2, -depth / 2):
        verts += [(rr * math.cos(a), rr * math.sin(a), z) for a, rr in prof]
        verts += [(Ri * math.cos(a), Ri * math.sin(a), z) for a, rr in prof]
    faces = []
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, n + j, n + i))
        faces.append((2 * n + i, 3 * n + i, 3 * n + j, 2 * n + j))
        faces.append((i, 2 * n + i, 2 * n + j, j))
        faces.append((n + i, n + j, 3 * n + j, 3 * n + i))
    o.mesh(verts, faces, rot=M)
    for s in range(spokes):
        a = TAU * s / spokes + math.pi / spokes
        mid = (hub + Ri) / 2
        c = M @ Vector((mid * math.cos(a), mid * math.sin(a), 0))
        o.box(tuple(c), (Ri - hub + 0.12, spoke_w, depth * 0.8), bevel=0.05,
              rot=A @ rz(math.degrees(a)))
    o.cyl(tuple(M @ Vector((0, 0, 0))), hub, depth * 1.35, seg=12, rot=A, bevel=0.05)
    return o


def puffy_star(o, center, R, r, depth, puff, points=5, rot=None):
    """Chunky 3D star in the local X/Z plane (faces +/-Y), puffed out front and back."""
    ring = []
    for i in range(points * 2):
        a = math.pi / 2 + math.pi * i / points
        rr = R if i % 2 == 0 else r
        ring.append((rr * math.cos(a), rr * math.sin(a)))
    n = len(ring)
    verts = [(x, depth / 2, z) for x, z in ring] + [(x, -depth / 2, z) for x, z in ring]
    verts += [(0, depth / 2 + puff, 0), (0, -depth / 2 - puff, 0)]
    cf, cb = 2 * n, 2 * n + 1
    faces = []
    for i in range(n):
        j = (i + 1) % n
        faces.append((cf, j, i))
        faces.append((cb, n + i, n + j))
        faces.append((i, j, n + j, n + i))
    o.mesh(verts, faces, center=center, rot=rot)
    return o


def xz_slab(o, poly, y0, y1):
    """Extrude a polygon drawn in X/Z (x right, z up) from y0 to y1."""
    n = len(poly)
    verts = [(x, y0, z) for x, z in poly] + [(x, y1, z) for x, z in poly]
    faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, n + j, n + i))
    o.mesh(verts, faces)
    return o


def round_top(w, h, seg=12, y0=0.0):
    """Outline (x, z) of a door shape: w wide, h tall, semicircular top."""
    r = w / 2
    pts = [(-r, y0), (r, y0)]
    zc = h - r
    for i in range(seg + 1):
        a = math.pi * i / seg
        pts.append((r * math.cos(a), zc + r * math.sin(a)))
    return pts


def bulb(o, c, r=0.15, up=(0, 0, 1)):
    rot = Vector((0, 0, 1)).rotation_difference(Vector(up)).to_matrix().to_4x4()
    o.sphere(c, r, seg=6, rings=4, scale=(1, 1, 1.35), rot=rot)


def rivet(o, c, r=0.07):
    o.sphere(c, r, seg=6, rings=3)


def snow_blob(o, c, r, scale=(1.5, 1.0, 0.35), rot=None):
    o.sphere(c, r, seg=10, rings=5, scale=scale, rot=rot)


def ring_lathe(o, rin, rout, y0, y1, seg=24, lip=0.04, center=(0, 0, 0), axis="Y"):
    """A chamfered ring (tube collar) around `axis`, from y0 to y1 along it."""
    prof = [(rin, y0), (rout - lip, y0), (rout, y0 + lip), (rout, y1 - lip),
            (rout - lip, y1), (rin, y1)]
    o.lathe(prof + [prof[0]], center=center, seg=seg, axis=axis, cap_bottom=False, cap_top=False)


def u_trough(half_in, half_out, wall, floor):
    """U-channel section [(u, dz)]: inner floor at dz=0, walls `wall` high."""
    c = 0.14
    return [(-half_in, wall), (-half_in, c), (-half_in + c, 0.0), (half_in - c, 0.0),
            (half_in, c), (half_in, wall), (half_out, wall), (half_out, -floor + c),
            (half_out - c, -floor), (-half_out + c, -floor), (-half_out, -floor + c),
            (-half_out, wall)]


# ------------------------------------------------------------------ conveyor
def conveyor(m, at, L, n_legs, cl_n=48, roller_step=2.0, ext=0.45):
    """Shared conveyor build. at(s) -> (P, T, N): centreline point on the ground,
    travel tangent and right normal, for s in [0, L]."""
    belt = m.obj("Belt", "BLACK", "Rubber")
    frame = m.obj("Frame", "STEEL", "Metal")
    trim = m.obj("Trim", "TRED")
    rail = m.obj("Rail", "WHITE")
    dark = m.obj("Dark", "IRON", "Metal")
    brass = m.obj("Brass", "BRASS", "Metal")
    cl = [at(L * i / cl_n) for i in range(cl_n + 1)]
    pts = [p for p, t, n in cl]
    nrm = [n for p, t, n in cl]
    P0, T0, N0 = cl[0]
    P1, T1, N1 = cl[-1]
    ext_pts = [P0 - T0 * ext] + pts + [P1 + T1 * ext]
    ext_nrm = [N0] + nrm + [N1]

    # rubber belt: the moving surface, wrapped round a drum at each end
    sweep_profile(belt, pts, [(-2.0, 2.74), (2.0, 2.74), (2.0, 3.0), (-2.0, 3.0)], normals=nrm)
    for P, T, N in (cl[0], cl[-1]):
        belt.cyl(tuple(P + UP * 2.72), 0.28, 4.0, seg=12, axis=tuple(N))

    # side channels (top) and stringers (bottom); roller ends show between them
    chan = [(2.02, 2.62), (2.55, 2.62), (2.6, 2.67), (2.6, 3.27), (2.55, 3.32), (2.02, 3.32)]
    for sg in (1, -1):
        sweep_profile(frame, ext_pts, [(u * sg, z) for u, z in chan], normals=ext_nrm)
        sweep_profile(frame, pts, [(2.12 * sg, 1.72), (2.5 * sg, 1.72), (2.5 * sg, 1.98),
                                   (2.12 * sg, 1.98)], normals=nrm)
    nr = max(2, int(round(L / roller_step)))
    for k in range(nr):
        P, T, N = at((k + 0.5) * L / nr)
        dark.cyl(tuple(P + UP * 2.45), 0.21, 5.0, seg=8, axis=tuple(N))

    # legs with feet and a cross tie
    for k in range(n_legs):
        P, T, N = at(L * k / (n_legs - 1))
        ang = math.degrees(math.atan2(T.y, T.x))
        for sg in (1, -1):
            c = P + N * (2.31 * sg)
            frame.box(tuple(c + UP * 1.4), (0.36, 0.36, 2.44), bevel=0.06, rot=rz(ang))
            dark.box(tuple(c + UP * 0.1), (0.78, 0.78, 0.2), bevel=0.07, rot=rz(ang))
            for e in (-1, 1):
                rivet(brass, tuple(c + T * (0.27 * e) + N * (0.27 * e) + UP * 0.22), 0.06)
            brass.box(tuple(c + UP * 1.85), (0.44, 0.44, 0.12), bevel=0.04, rot=rz(ang))
        frame.beam(tuple(P - N * 2.31 + UP * 0.8), tuple(P + N * 2.31 + UP * 0.8), 0.24, 0.24)

    # end caps: round plates over the drum axles, brass hub caps
    for P, T, N in (cl[0], cl[-1]):
        for sg in (1, -1):
            frame.cyl(tuple(P + N * (2.65 * sg) + UP * 2.72), 0.52, 0.1, seg=16, axis=tuple(N))
            brass.cyl(tuple(P + N * (2.73 * sg) + UP * 2.72), 0.22, 0.08, seg=10, axis=tuple(N))

    # candy-cane guard rails on the channels, hooked over at both ends
    rho = 0.42
    for sg in (1, -1):
        main = [p + n * (2.31 * sg) + UP * 3.49 for p, n in zip(ext_pts, ext_nrm)]
        Ps, Pe = main[0], main[-1]
        hs = [Ps - T0 * (rho * math.sin(math.pi * (1 - i / 8)))
              + UP * (rho * math.cos(math.pi * (1 - i / 8)) - rho) for i in range(9)]
        he = [Pe + T1 * (rho * math.sin(math.pi * i / 8))
              + UP * (rho * math.cos(math.pi * i / 8) - rho) for i in range(9)]
        candy_tube(trim, rail, hs[:-1] + main + he[1:], 0.17, band=0.75, tilt=40, seg=6)


# ====================================================================== Pad
@model("Pad", "prop")
def Pad(m):
    base = m.obj("Base", "PADDARK")
    base.lathe([(3.0, 0), (3.0, 0.2), (2.92, 0.3), (2.78, 0.34), (2.72, 0.4), (0, 0.4)], seg=32)
    ring = m.obj("Ring", "PADGREEN", "Neon", collide=False)
    ring.torus((0, 0, 0.42), 2.55, 0.12, seg=32, seg_minor=6)
    top = m.obj("Top", "PADGREEN")
    top.cyl((0, 0, 0.45), 2.32, 0.1, seg=32)
    studs = m.obj("Studs", "GOLD", "Metal")
    for i in range(8):
        a = TAU * i / 8 + TAU / 16
        studs.cyl((2.86 * math.cos(a), 2.86 * math.sin(a), 0.32), 0.1, 0.1, seg=8, bevel=0.03,
                  rot=Matrix.Rotation(math.atan2(math.sin(a), math.cos(a)), 4, "Z") @ ry(32))
    m.anchor("Label", (0, 0, 0.5))


# ================================================================= Belts
@model("Belt1Arc", "machine")
def Belt1Arc(m):
    R = 18.0

    def at(s):
        th = math.pi + s / R
        c, si = math.cos(th), math.sin(th)
        return Vector((R * c, R * si, 0)), Vector((-si, c, 0)), Vector((c, si, 0))

    conveyor(m, at, math.pi * R, n_legs=8, cl_n=48)
    m.anchor("Start", (-R, 0, BELT_TOP))
    m.anchor("End", (R, 0, BELT_TOP))
    m.extra["Radius"] = R
    m.meta["path"] = "arc centre (0,0,3) Roblox model space; Start (-18,3,0) -> back (0,3,18) -> End (18,3,0)"


@model("Belt2Straight", "machine")
def Belt2Straight(m):
    def at(s):
        return Vector((22.0 - s, 0, 0)), Vector((-1, 0, 0)), Vector((0, 1, 0))

    conveyor(m, at, 44.0, n_legs=7, cl_n=4)
    m.anchor("Start", (22, 0, BELT_TOP))
    m.anchor("End", (-22, 0, BELT_TOP))
    m.extra["Length"] = 44.0


# ============================================================ ToyDropper
@model("ToyDropper", "machine")
def ToyDropper(m):
    shell = m.obj("Shell", "TRED")
    stripes = m.obj("Stripes", "WHITE")
    gear_o = m.obj("Gear", "GOLD", "Metal", seg="Gear")
    lamp = m.obj("Lamp", "WHITE", "Neon", tint="Lamp")
    brass = m.obj("Brass", "BRASS", "Metal")
    dark = m.obj("Dark", "IRON", "Metal")
    sign = m.obj("Sign", "CREAM")
    globe = m.obj("Globe", "GLASS", "Glass")
    snow = m.obj("Snow", "SNOW", "Snow")
    bulbs = m.obj("Bulbs", "WARM", "Neon", collide=False)
    blue = m.obj("BitsBlue", "TBLUE")
    yellow = m.obj("BitsYellow", "YELLOW")
    green = m.obj("BitsGreen", "TGREEN")

    # gantry: two candy-cane side frames straddle the belt start
    LX, LY, ZB = 3.4, 3.0, 5.62
    for x in (-LX, LX):
        sx = 1 if x > 0 else -1
        for y in (-LY, LY):
            helix_bands([shell, stripes], (x, y), 0.34, 0.34, 0.4, ZB, n=8,
                        turns=1.0 * sx, rows=14, sub=1)
            dark.lathe([(0.62, 0), (0.62, 0.12), (0.5, 0.28), (0.4, 0.42), (0, 0.42)],
                       center=(x, y, 0), seg=10)
            # brass knee braces in the side frame
            brass.beam((x, y * 0.98, ZB - 1.3), (x, y * 0.45, ZB - 0.05), 0.14, 0.14, bevel=0.03)
        shell.box((x, 0, ZB + 0.2), (0.56, 6.7, 0.46), bevel=0.12, segments=2)
        brass.cyl((x, 0, 1.5), 0.09, 6.0, seg=6, axis="Y")
        for y in (-2.4, 2.4):
            rivet(brass, (x + 0.29 * sx, y, ZB + 0.2), 0.07)
    brass.cyl((0, LY, 1.5), 0.09, 6.8, seg=6, axis="X")
    for y in (-1.9, 1.9):
        dark.box((0, y, ZB + 0.22), (6.4, 0.42, 0.32), bevel=0.07)

    # the drum: a peppermint-swirled body with brass bands
    z0, z1, R = 6.05, 8.3, 3.2
    helix_bands([shell, stripes], (0, 0), R, R, z0, z1, n=16, turns=0.13, rows=4, sub=2)
    shell.lathe([(R, z0), (3.05, 5.95), (2.6, 5.88), (0.0, 5.86)], seg=24)
    shell.lathe([(R, z1), (3.15, 8.46), (2.9, 8.62), (2.2, 8.72), (0.0, 8.74)], seg=24)
    for z in (z0, z1):
        brass.torus((0, 0, z), R + 0.04, 0.12, seg=24, seg_minor=5)

    # spout: a brass bell with a red flap over the belt start
    brass.lathe([(0.7, 6.0), (0.78, 5.9), (1.05, 5.78), (1.3, 5.7), (1.3, 5.64),
                 (1.16, 5.64), (0.9, 5.74), (0.6, 5.82)], seg=16)
    shell.box((0, 1.05, 5.7), (1.6, 0.42, 0.08), bevel=0.02, rot=(-20, 0, 0))

    # glass globe full of toy parts (the hopper), brass collar and filler funnel
    gz, gr, gh = 10.2, 1.98, 1.66   # globe centre, radius, half height (squashed)
    gt = gz + gh
    brass.lathe([(2.05, 8.66), (2.05, 8.82), (1.85, 8.95), (1.6, 9.0), (0.0, 9.0)], seg=24)
    globe.sphere((0, 0, gz), gr, seg=20, rings=12, scale=(1, 1, gh / gr))
    brass.lathe([(0.75, gt - 0.1), (0.9, gt + 0.03), (1.15, gt + 0.36),
                 (1.05, gt + 0.4), (0.75, gt + 0.12), (0.0, gt + 0.1)], seg=16)
    brass.torus((0, 0, gt + 0.38), 1.1, 0.07, seg=16, seg_minor=4)
    snow.torus((0, 0, gt + 0.43), 1.07, 0.11, seg=8, seg_minor=5, arc=140, rot=rz(30))
    bits = ((blue, "ball", 0.0, 0.0, 9.35, 0.45), (yellow, "ball", 0.95, 0.4, 9.35, 0.4),
            (green, "cube", -0.9, 0.35, 9.4, 0.62), (shell, "ball", 0.2, -0.95, 9.35, 0.42),
            (blue, "cube", -0.4, -0.9, 9.45, 0.58), (yellow, "star", 0.55, 0.95, 9.4, 0.42),
            (green, "ball", 0.35, 0.15, 10.05, 0.4), (shell, "cube", -0.5, 0.25, 10.1, 0.55),
            (yellow, "cube", 0.3, -0.5, 10.15, 0.5), (blue, "star", -0.15, 0.85, 10.05, 0.4),
            (stripes, "ball", -1.05, -0.35, 9.95, 0.36), (green, "star", 0.95, -0.35, 9.95, 0.38),
            (blue, "ball", -0.1, -0.2, 10.62, 0.36), (yellow, "ball", 0.6, 0.55, 10.55, 0.34))
    for i, (o, kind, x, y, z, r) in enumerate(bits):
        if kind == "ball":
            o.sphere((x, y, z), r, seg=8, rings=5)
        elif kind == "cube":
            o.box((x, y, z), (r, r, r), bevel=r * 0.18, rot=(17 * i, 29 * i, 11 * i))
        else:
            puffy_star(o, (x, y, z), r, r * 0.45, r * 0.4, r * 0.25, rot=rz(40 * i) @ rx(20 * i))

    # big gear on the right side (rotates about X)
    gc = (3.72, 0.0, 7.15)
    gear(gear_o, gc, 1.95, 14, 0.3, axis="X", tooth=0.3, rim=0.3, hub=0.46, spokes=5)
    brass.cyl((3.55, 0, gc[2]), 0.24, 0.9, seg=8, axis="X")
    brass.cyl((3.98, 0, gc[2]), 0.32, 0.12, seg=10, axis="X", bevel=0.04)
    m.anchor("GearAxis", gc)

    # upgrade sign on the front of the drum
    dark.box((0, 3.36, 7.18), (3.35, 0.16, 2.15), bevel=0.06)
    sign.box((0, 3.46, 7.18), (3.05, 0.08, 1.85), bevel=0.02)
    for x in (-1.3, 1.3):
        brass.box((x, 3.05, 7.18), (0.18, 0.5, 1.6), bevel=0.04)
    for i in range(8):
        x = -1.5 + 3.0 * i / 7
        bulb(bulbs, (x, 3.46, 8.33), 0.1, up=(0, 0.3, 1))
    m.anchor("UpgradeSign", (0, 3.51, 7.18))

    # warning lamp on the lid, in a brass cage
    lp = Vector((0, 2.62, 8.62))
    brass.cyl(tuple(lp + UP * 0.08), 0.36, 0.2, seg=10, bevel=0.05)
    lamp.sphere(tuple(lp + UP * 0.42), 0.32, seg=10, rings=6)
    brass.torus(tuple(lp + UP * 0.44), 0.34, 0.045, seg=10, seg_minor=4)
    brass.cyl(tuple(lp + UP * 0.78), 0.13, 0.08, seg=8)
    for a in (0, 90):
        brass.torus(tuple(lp + UP * 0.42), 0.34, 0.035, seg=10, seg_minor=4, arc=180,
                    rot=rz(a) @ rx(90))

    # control box with buttons and a lever on the front-left leg
    cb = Vector((-LX, LY + 0.32, 3.4))
    dark.box(tuple(cb), (0.9, 0.3, 1.1), bevel=0.08)
    shell.box(tuple(cb + Vector((0, 0.16, 0))), (0.76, 0.04, 0.96), bevel=0.02)
    for (bx_, bz_, o) in ((-0.2, 0.22, green), (0.2, 0.22, yellow), (-0.2, -0.18, blue)):
        o.cyl(tuple(cb + Vector((bx_, 0.2, bz_))), 0.12, 0.1, seg=8, axis="Y", bevel=0.03)
    brass.beam(tuple(cb + Vector((0.22, 0.2, -0.25))), tuple(cb + Vector((0.32, 0.45, 0.25))),
               0.06, 0.06, bevel=0.0)
    shell.sphere(tuple(cb + Vector((0.32, 0.47, 0.28))), 0.1, seg=6, rings=4)

    # chimney pipe out of the back-left with a little whistle
    d = Vector((math.cos(math.radians(225)), math.sin(math.radians(225)), 0))
    pipe = [d * 2.9 + UP * 7.4, d * 3.5 + UP * 7.4, d * 3.72 + UP * 7.5, d * 3.8 + UP * 7.75,
            d * 3.8 + UP * 10.0]
    brass.sweep([tuple(p) for p in pipe], 0.2, seg=8)
    cp = d * 3.8
    brass.lathe([(0.2, 10.0), (0.34, 10.2), (0.38, 10.36), (0.0, 10.36)],
                center=(cp.x, cp.y, 0), seg=10)
    snow_blob(snow, (cp.x, cp.y, 10.4), 0.34, scale=(1.1, 1.1, 0.42))

    # bulbs round the lid and snow drifts
    for i in range(10):
        a = TAU * (i + 0.5) / 10
        if math.sin(a) > 0.9:
            continue
        bulb(bulbs, (2.75 * math.cos(a), 2.75 * math.sin(a), 8.68), 0.14)
    for a in (200, 300):
        r = math.radians(a)
        snow_blob(snow, (2.55 * math.cos(r), 2.55 * math.sin(r), 8.66), 0.48,
                  scale=(1.5, 0.9, 0.32), rot=rz(a + 90))

    m.anchor("Spout", (0, 0, 3.2))
    m.meta["gear"] = {"axis": "X", "part": "Gear"}
    m.meta["placement"] = "origin = Belt1Arc Start on the ground; belt runs out of the back (-Y)"


# ============================================================== TurnGate
@model("TurnGate", "machine")
def TurnGate(m):
    post = m.obj("Post", "HOLLY")
    trim = m.obj("Trim", "BRASS", "Metal")
    base = m.obj("Base", "IRON", "Metal")
    arm = m.obj("Arm", "TRED", seg="Arm")
    armw = m.obj("ArmWhite", "WHITE", seg="Arm")
    lamp = m.obj("Lamp", "WHITE", "Neon", tint="Lamp")
    snow = m.obj("Snow", "SNOW", "Snow")

    px, py, hz = 3.3, 1.45, 4.05
    base.cyl((px, py, 0.11), 0.72, 0.22, seg=16, bevel=0.07)
    for i in range(4):
        a = TAU * i / 4 + TAU / 8
        rivet(trim, (px + 0.52 * math.cos(a), py + 0.52 * math.sin(a), 0.24), 0.07)
    post.lathe([(0.46, 0.22), (0.46, 0.36), (0.34, 0.5), (0.27, 0.68), (0.23, 3.5),
                (0.3, 3.62), (0.3, 3.7), (0.0, 3.7)], center=(px, py, 0), seg=12)
    trim.torus((px, py, 0.7), 0.27, 0.06, seg=12, seg_minor=4)
    trim.torus((px, py, 3.42), 0.25, 0.06, seg=12, seg_minor=4)
    # hinge housing with a brass pin along the belt
    post.cyl((px, py, hz), 0.42, 0.56, seg=14, axis="Y", bevel=0.06)
    post.box((px, py, 3.85), (0.6, 0.56, 0.4), bevel=0.08)
    trim.cyl((px, py, hz), 0.2, 0.74, seg=10, axis="Y", bevel=0.04)
    # lamp on top
    post.cyl((px, py, 4.55), 0.3, 0.2, seg=12, bevel=0.05)
    lamp.sphere((px, py, 4.86), 0.3, seg=10, rings=6, scale=(1, 1, 1.1))
    trim.cyl((px, py, 5.2), 0.34, 0.1, seg=12, bevel=0.03)
    trim.cone((px, py, 5.3), 0.2, 0.14, seg=10, r_top=0.08)
    snow_blob(snow, (px, py, 5.27), 0.32, scale=(1.15, 1.15, 0.38))
    # the barrier arm: a red beam with proud white bands, counterweight and a stop disc
    x0, x1 = px - 0.25, -0.85
    arm.box(((x0 + x1) / 2, py, hz), (x0 - x1, 0.2, 0.28), bevel=0.06)
    x = x0 - 0.5
    while x > x1 + 0.3:
        armw.box((x, py, hz), (0.4, 0.24, 0.32), bevel=0.05)
        x -= 0.9
    arm.cyl((px + 0.62, py, hz), 0.34, 0.34, seg=14, axis="Y", bevel=0.06)
    armw.cyl((px + 0.62, py, hz), 0.36, 0.1, seg=14, axis="Y")
    tx = -1.3
    arm.cyl((tx, py, hz), 0.52, 0.14, seg=18, axis="Y", bevel=0.04)
    for side in (-1, 1):
        armw.torus((tx, py + side * 0.075, hz), 0.43, 0.035, seg=18, seg_minor=4, axis="Y")
        armw.box((tx, py + side * 0.075, hz), (0.56, 0.03, 0.15), bevel=0.0)
    m.anchor("Hinge", (px, py, hz))
    m.anchor("Toy", (0, 0, BELT_TOP))
    m.meta["arm"] = {"axis": "Z", "openDeg": -88,
                     "note": "Arm hinges about Roblox Z at Hinge; CFrame.Angles(0,0,rad(-88)) swings it up"}
    m.meta["placement"] = PLACEMENT


# ========================================================= DamageChecker
@model("DamageChecker", "machine")
def DamageChecker(m):
    arch = m.obj("Arch", "HOLLY")
    trim = m.obj("Trim", "GOLD", "Metal")
    dark = m.obj("Dark", "IRON", "Metal")
    beam = m.obj("Beam", "MINT", "Neon", tint="Beam", collide=False, transparency=0.45)
    lamp = m.obj("Lamp", "WHITE", "Neon", tint="Lamp")
    screen = m.obj("Screen", "BLACK")
    lens = m.obj("Lens", "ICE", "Glass", collide=False)
    plaque = m.obj("Plaque", "CREAM")
    handle = m.obj("Handle", "WOODD", "Wood")
    snow = m.obj("Snow", "SNOW", "Snow")
    bulbs = m.obj("Bulbs", "WARM", "Neon", collide=False)

    hx, zs, vz = 3.17, 4.55, 1.55     # half span, springing height, crown rise
    top = [(hx * math.cos(math.pi * (1 - i / 16)), 0, zs + vz * math.sin(math.pi * (1 - i / 16)))
           for i in range(17)]
    path = [(-hx, 0, 0.3)] + top + [(hx, 0, 0.3)]
    sec = [(-0.38, -1.12), (-0.38, 1.12), (-0.3, 1.2), (0.3, 1.2), (0.38, 1.12), (0.38, -1.12),
           (0.3, -1.2), (-0.3, -1.2)]
    sweep_planar(arch, path, sec)
    # gold piping round the outer edge, front and back
    for v in (-1.2, 1.2):
        outer = []
        for p in [Vector(q) for q in path]:
            outer.append(p)
        P = [Vector(q) for q in path]
        pip = []
        for i, p in enumerate(P):
            n = Vector((0, 1, 0)).cross(_tangent(P, i)).normalized()
            pip.append(tuple(p - n * 0.38 + Vector((0, v, 0))))
        trim.sweep(pip, 0.08, seg=6)
    # plinths
    for sx in (-1, 1):
        dark.box((sx * hx, 0, 0.18), (1.2, 2.9, 0.36), bevel=0.08)
        for y in (-1.1, 1.1):
            rivet(trim, (sx * hx + sx * 0.42, y, 0.37), 0.07)
        trim.box((sx * hx, 0, 1.0), (0.86, 2.5, 0.16), bevel=0.04)
    # scan emitter under the crown and the light curtain (fan) down to the belt
    ztop = zs + vz - 0.38
    dark.box((0, 0, ztop - 0.07), (1.0, 0.7, 0.2), bevel=0.06)
    trim.cyl((0, 0, ztop - 0.19), 0.22, 0.06, seg=10)
    f0, f1 = ztop - 0.22, BELT_TOP + 0.04
    poly = [(-0.3, f0), (0.3, f0), (1.95, f1), (-1.95, f1)]
    xz_slab(beam, poly, -0.05, 0.05)
    # monitor on the player side (-X), screen facing -X
    mx = -hx - 0.38
    arch.box((mx - 0.2, 0, 4.05), (0.42, 2.0, 1.5), bevel=0.12, segments=2)
    screen.box((mx - 0.43, 0, 4.1), (0.06, 1.62, 1.1), bevel=0.02)
    trim.box((mx - 0.2, 0, 3.18), (0.3, 0.5, 0.28), bevel=0.04)
    for y in (-0.55, 0.0, 0.55):
        bulb(bulbs, (mx - 0.42, y, 3.18), 0.07, up=(-1, 0, 0))
    # gauge on the outside leg (+X)
    gx = hx + 0.38
    trim.cyl((gx + 0.06, 0, 3.6), 0.5, 0.12, seg=16, axis="X", bevel=0.03)
    screen.cyl((gx + 0.1, 0, 3.6), 0.42, 0.1, seg=16, axis="X")
    lamp.beam((gx + 0.17, 0, 3.6), (gx + 0.17, -0.22, 3.88), 0.06, 0.04, bevel=0.0, up=(1, 0, 0))
    # bulbs along the crown
    P = [Vector(q) for q in path]
    for i in range(2, 17, 2):
        p = P[i]
        n = Vector((0, 1, 0)).cross(_tangent(P, i)).normalized()
        bulb(bulbs, tuple(p - n * 0.45 + Vector((0, 0.85, 0))), 0.13, up=tuple(-n))
        bulb(bulbs, tuple(p - n * 0.45 + Vector((0, -0.85, 0))), 0.13, up=tuple(-n))
    # snow on the crown
    cap = [(-0.36, -1.24), (-0.36, 1.24), (-0.46, 1.14), (-0.56, 0.7), (-0.6, 0.0), (-0.56, -0.7),
           (-0.46, -1.14)]
    sweep_planar(snow, [tuple(q) for q in P[4:14]], cap)
    # beacon lamp and a big magnifying glass on top
    crown = zs + vz + 0.38
    trim.cyl((1.35, 0, crown - 0.05), 0.36, 0.22, seg=12, bevel=0.05)
    lamp.sphere((1.35, 0, crown + 0.3), 0.3, seg=10, rings=6, scale=(1, 1, 1.15))
    trim.cyl((1.35, 0, crown + 0.66), 0.2, 0.08, seg=10)
    m.anchor("Light", (1.35, 0, crown + 0.3))
    mrot = rz(-18) @ rx(-22) @ ry(-24)      # lens faces the front, leaning back
    mg = Matrix.Translation((-0.75, 0.2, crown + 0.95)) @ mrot
    lc = mg @ Vector((0, 0, 0))
    trim.torus(tuple(lc), 0.86, 0.13, seg=22, seg_minor=6, rot=mrot @ rx(-90))
    lens.cyl(tuple(lc), 0.8, 0.1, seg=22, rot=mrot @ rx(-90))
    hb = mg @ Vector((0.62, 0, -0.62))
    he = mg @ Vector((1.5, 0, -1.5))
    handle.sweep([tuple(hb), tuple(he)], 0.15, seg=8)
    trim.cyl(tuple(hb), 0.19, 0.22, seg=8, axis=tuple((he - hb).normalized()))
    handle.sphere(tuple(he), 0.17, seg=8, rings=5)
    # check-mark plaques on the crown, front and back
    for sy in (-1, 1):
        pc = Vector((0, sy * 1.25, zs + vz - 0.05))
        trim.cyl(tuple(pc), 0.56, 0.08, seg=18, axis="Y")
        plaque.cyl(tuple(pc + Vector((0, sy * 0.04, 0))), 0.47, 0.06, seg=18, axis="Y")
        ck = [(-0.28, 0.02), (-0.18, 0.12), (-0.07, 0.0), (0.2, 0.28), (0.3, 0.18), (-0.07, -0.2)]
        yy = sy * 1.33
        arch.mesh([(x, yy, pc.z + z) for x, z in ck] + [(x, yy + sy * 0.05, pc.z + z) for x, z in ck],
                  [tuple(range(6)), tuple(range(11, 5, -1))] +
                  [(i, (i + 1) % 6, 6 + (i + 1) % 6, 6 + i) for i in range(6)])

    m.anchor("Scan", (0, 0, BELT_TOP))
    m.meta["placement"] = PLACEMENT


# ============================================================== Repairer
REP_S = (5.2, 0.0, 6.4)    # shoulder (Blender)
REP_E = (2.05, 0.0, 8.05)  # elbow
REP_H = (0.0, 0.0, 6.02)   # hammer face centre (rest)


def _repairer_strike(drop=0.75):
    """2-link IK in the Roblox X/Y plane: shoulder/elbow angles (deg about Roblox +Z)
    that move the hammer face straight down by `drop`."""
    S = (REP_S[0], REP_S[2])
    E = (REP_E[0], REP_E[2])
    H = (REP_H[0], REP_H[2])

    def rot(p, c, a):
        x, y = p[0] - c[0], p[1] - c[1]
        return (c[0] + x * math.cos(a) - y * math.sin(a), c[1] + x * math.sin(a) + y * math.cos(a))

    tgt = (H[0], H[1] - drop)
    best = None
    for i in range(-120, 121):
        a = math.radians(i * 0.25)
        E2 = rot(E, S, a)
        H1 = rot(H, S, a)
        for j in range(-160, 161):
            b = math.radians(j * 0.25)
            H2 = rot(H1, E2, b)
            err = (H2[0] - tgt[0]) ** 2 + (H2[1] - tgt[1]) ** 2
            if best is None or err < best[0]:
                best = (err, i * 0.25, j * 0.25)
    return {"Shoulder": best[1], "Elbow": best[2], "drop": drop}


@model("Repairer", "machine")
def Repairer(m):
    base = m.obj("Base", "TBLUE", seg="Base")
    btrim = m.obj("BaseTrim", "BRASS", "Metal", seg="Base")
    bdark = m.obj("BaseDark", "IRON", "Metal", seg="Base")
    bred = m.obj("BaseRed", "TRED", seg="Base")
    snow = m.obj("Snow", "SNOW", "Snow", seg="Base")
    arm1 = m.obj("Arm1", "STEEL", "Metal", seg="Arm1")
    arm2 = m.obj("Arm2", "STEEL", "Metal", seg="Arm2")
    ham = m.obj("Hammer", "TRED", seg="Arm2")
    hamw = m.obj("HammerBand", "WHITE", seg="Arm2")

    bx = 5.2
    # cabinet on a plinth
    bdark.box((bx, 0, 0.16), (3.9, 3.9, 0.32), bevel=0.08)
    base.box((bx, 0, 1.92), (3.4, 3.4, 3.2), bevel=0.22, segments=2)
    btrim.box((bx, 0, 3.5), (3.55, 3.55, 0.12), bevel=0.04)
    for sx in (-1, 1):
        for sy in (-1, 1):
            rivet(btrim, (bx + sx * 1.5, sy * 1.72, 3.3), 0.07)
            rivet(btrim, (bx + sx * 1.5, sy * 1.72, 0.6), 0.07)
    # front (-X, facing the belt and player): hatch, gauge, drawer
    fx = bx - 1.7
    bdark.box((fx - 0.02, 0, 2.35), (0.08, 2.3, 1.4), bevel=0.03)
    base.box((fx - 0.06, 0, 2.35), (0.08, 2.1, 1.2), bevel=0.04)
    for y in (-0.9, 0.9):
        for z in (1.85, 2.85):
            rivet(btrim, (fx - 0.11, y, z), 0.06)
    btrim.cyl((fx - 0.14, -0.5, 2.35), 0.4, 0.08, seg=14, axis="X", bevel=0.02)
    hamw.cyl((fx - 0.17, -0.5, 2.35), 0.33, 0.06, seg=14, axis="X")
    bred.beam((fx - 0.21, -0.5, 2.35), (fx - 0.21, -0.32, 2.6), 0.05, 0.03, bevel=0.0, up=(1, 0, 0))
    # wrench emblem on the hatch
    bred.box((fx - 0.12, 0.45, 2.35), (0.05, 0.16, 0.8), bevel=0.0, rot=(35, 0, 0))
    bred.torus((fx - 0.12, 0.45 + 0.23, 2.35 + 0.33), 0.15, 0.05, seg=10, seg_minor=4,
               axis="X")
    bdark.box((fx - 0.02, 0, 0.95), (0.1, 2.6, 0.62), bevel=0.03)
    btrim.box((fx - 0.1, 0, 0.98), (0.1, 0.8, 0.12), bevel=0.03)
    # toolbox and oil can on the lid
    bred.box((bx + 0.6, 0.75, 3.85), (1.3, 0.7, 0.6), bevel=0.1)
    btrim.torus((bx + 0.6, 0.75, 4.2), 0.3, 0.05, seg=10, seg_minor=4, axis="Y", arc=180)
    btrim.lathe([(0.32, 3.56), (0.32, 3.95), (0.2, 4.15), (0.08, 4.25), (0.0, 4.25)],
                center=(bx + 1.05, -1.05, 0), seg=10)
    btrim.cone((bx + 0.75, -1.05, 4.0), 0.05, 0.6, seg=6, axis=(-0.8, 0, 0.6), r_top=0.025)
    # brass corner posts, a red band, vents at the back, portholes on the sides
    for sx in (-1, 1):
        for sy in (-1, 1):
            btrim.box((bx + sx * 1.66, sy * 1.66, 1.92), (0.22, 0.22, 3.1), bevel=0.08)
    bred.box((bx, 0, 3.12), (3.46, 3.46, 0.3), bevel=0.06)
    for z in (1.4, 1.9, 2.4):
        bdark.box((bx + 1.71, 0, z), (0.06, 2.0, 0.22), bevel=0.03)
    for sy in (-1, 1):
        pc = (bx + 0.15, sy * 1.71, 1.95)
        btrim.torus(pc, 0.55, 0.1, seg=16, seg_minor=5, axis="Y")
        bdark.cyl((pc[0], sy * 1.69, pc[2]), 0.48, 0.06, seg=16, axis="Y")
        gear(btrim, (pc[0], sy * 1.73, pc[2]), 0.4, 8, 0.06, axis="Y", tooth=0.1, rim=0.08,
             hub=0.1, spokes=4, spoke_w=0.08)
    # turret and shoulder pillar
    base.lathe([(1.25, 3.56), (1.25, 3.9), (1.05, 4.1), (0.7, 4.2), (0.0, 4.2)],
               center=(bx, 0, 0), seg=20)
    btrim.torus((bx, 0, 3.9), 1.24, 0.07, seg=20, seg_minor=4)
    base.box((bx, 0, 5.2), (0.95, 0.95, 2.2), bevel=0.15, segments=2)
    for sy in (-1, 1):
        btrim.box((bx, sy * 0.48, 6.15), (0.8, 0.12, 1.2), bevel=0.04)
        btrim.cyl((bx, sy * 0.58, REP_S[2]), 0.36, 0.1, seg=12, axis="Y")
    btrim.cyl(REP_S, 0.14, 1.45, seg=8, axis="Y")
    # pipes down the back
    btrim.sweep([(bx + 1.75, 0.9, 0.7), (bx + 1.85, 0.9, 1.2), (bx + 1.85, 0.9, 3.0),
                 (bx + 1.4, 0.9, 3.6), (bx + 0.48, 0.45, 4.6)], 0.09, seg=6)
    snow_blob(snow, (bx - 0.6, -0.9, 3.62), 0.6, scale=(1.4, 1.1, 0.28))
    snow_blob(snow, (bx + 0.6, 0.75, 4.18), 0.42, scale=(1.4, 0.75, 0.3))

    # Arm1: shoulder to elbow
    S, E, H = Vector(REP_S), Vector(REP_E), Vector(REP_H)
    arm1.cyl(tuple(S), 0.48, 0.86, seg=14, axis="Y", bevel=0.06)
    arm1.beam(tuple(S), tuple(E), 0.62, 0.5, bevel=0.1, up=(0, 1, 0))
    arm1.cyl(tuple(E), 0.42, 0.62, seg=14, axis="Y", bevel=0.05)
    for p in (S.lerp(E, 0.3), S.lerp(E, 0.7)):
        rivet(arm1, tuple(p + Vector((0, 0.32, 0))), 0.07)
        rivet(arm1, tuple(p + Vector((0, -0.32, 0))), 0.07)
    # Arm2: elbow down to the hammer
    W = Vector((0.0, 0.0, 7.62))
    arm2.cyl(tuple(E), 0.36, 0.96, seg=14, axis="Y", bevel=0.05)
    for sy in (-1, 1):
        arm2.beam(tuple(E + Vector((0, sy * 0.3, 0))), tuple(W + Vector((0.18, sy * 0.3, 0))),
                  0.14, 0.36, bevel=0.04, up=(0, 1, 0))
    arm2.cyl(tuple(W + Vector((0, 0, 0.02))), 0.3, 0.7, seg=12, axis="Y", bevel=0.05)
    arm2.cyl((0, 0, 7.32), 0.22, 0.42, seg=10)
    # the candy mallet
    hc = (0.0, 0.0, H.z + 0.58)
    ham.cyl(hc, 0.62, 1.16, seg=16, bevel=0.1)
    for dz in (-0.36, 0.36):
        hamw.cyl((0, 0, hc[2] + dz), 0.645, 0.18, seg=16)
    ham.cyl((0, 0, H.z + 0.02), 0.5, 0.06, seg=16)
    m.anchor("Shoulder", REP_S)
    m.anchor("Elbow", REP_E)
    m.anchor("Strike", (0, 0, BELT_TOP))
    m.meta["rig"] = {"root": "Base", "joints": [
        {"name": "Shoulder", "part0": "Base", "part1": "Arm1", "at": "Shoulder"},
        {"name": "Elbow", "part0": "Arm1", "part1": "Arm2", "at": "Elbow"}]}
    m.meta["anim"] = {"axis": "Z", "strikeDeg": _repairer_strike(0.75),
                      "note": "rotate joints about Roblox Z (belt travel axis); strikeDeg lowers "
                              "the hammer face straight down by `drop` studs"}
    m.meta["placement"] = PLACEMENT


# ============================================================ MagicMaker
@model("MagicMaker", "machine")
def MagicMaker(m):
    arch = m.obj("Arch", "PURPLE")
    gold = m.obj("Gold", "GOLD", "Metal")
    base = m.obj("Base", "NAVY")
    star = m.obj("Star", "YELLOW", "Neon", seg="Star")
    spark = m.obj("Sparkles", "PINK", "Neon", collide=False)
    swirl = m.obj("Swirl", "MINT")

    hx = 3.15
    zs, vz = 4.1, 2.05
    top = [(hx * math.cos(math.pi * (1 - i / 18)), 0, zs + vz * math.sin(math.pi * (1 - i / 18)))
           for i in range(19)]
    path = [(-hx, 0, 1.5), (-hx, 0, 2.8)] + top + [(hx, 0, 2.8), (hx, 0, 1.5)]
    candy_tube(arch, gold, path, 0.36, band=0.55, tilt=38, seg=8)
    # pedestals
    for sx in (-1, 1):
        x = sx * hx
        base.box((x, 0, 0.17), (1.9, 2.9, 0.34), bevel=0.1)
        base.lathe([(0.82, 0.34), (0.82, 0.55), (0.62, 0.7), (0.52, 0.78), (0.52, 1.25),
                    (0.7, 1.38), (0.7, 1.55), (0.0, 1.55)], center=(x, 0, 0), seg=14)
        gold.torus((x, 0, 0.6), 0.7, 0.06, seg=14, seg_minor=4)
        gold.torus((x, 0, 1.42), 0.72, 0.06, seg=14, seg_minor=4)
        for y in (-1.15, 1.15):
            rivet(gold, (x + sx * 0.6, y, 0.36), 0.08)
        # little curl at the foot, outside
        cur = []
        for i in range(26):
            t = i / 25 * 1.6 * TAU
            rr = 0.7 * (1 - t / (1.75 * TAU))
            cur.append((x + sx * (0.25 + rr * math.cos(t)), 0, 2.2 + rr * math.sin(t)))
        swirl.sweep(cur, 0.08, seg=6)
    # crest scrolls either side of the star
    for sx in (-1, 1):
        sc = []
        for i in range(30):
            t = i / 29 * 1.75 * TAU
            rr = 0.62 * (1 - t / (2.0 * TAU))
            sc.append((sx * (1.35 + rr * math.cos(t + math.pi)), 0,
                       zs + vz + 0.55 + rr * math.sin(t + math.pi) * 0.9))
        sc = [(sx * 0.25, 0, zs + vz + 0.3)] + sc
        gold.sweep(sc, 0.09, seg=6)
    # star finial (static) and the spinning star
    gold.lathe([(0.3, zs + vz + 0.2), (0.22, zs + vz + 0.5), (0.12, zs + vz + 0.62),
                (0.0, zs + vz + 0.66)], seg=10)
    sc_z = zs + vz + 1.55
    puffy_star(star, (0, 0, sc_z), 0.98, 0.42, 0.3, 0.28)
    m.anchor("StarCenter", (0, 0, sc_z))
    # wand nozzle under the crown, sparkle at its tip
    gold.cone((0, 0, zs + vz - 0.48), 0.2, 0.36, seg=10, r_top=0.08, rot=rx(180))
    ct = zs + vz - 0.72
    for o_, s_ in ((spark, 0.26),):
        o_.mesh([(0, 0, ct + s_), (s_ * 0.3, 0, ct), (0, 0, ct - s_), (-s_ * 0.3, 0, ct),
                 (0, 0.08, ct), (0, -0.08, ct)],
                [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4), (1, 0, 5), (2, 1, 5), (3, 2, 5), (0, 3, 5)])
    # twinkles on the arch
    for (x, z, s) in ((-2.5, 5.85, 0.3), (2.6, 5.7, 0.26), (-3.7, 3.2, 0.24), (3.75, 3.6, 0.3),
                      (-1.3, 7.0, 0.22), (1.5, 7.15, 0.25)):
        verts = [(x, 0, z + s), (x + s, 0, z), (x, 0, z - s), (x - s, 0, z),
                 (x + s * 0.22, 0.1, z + s * 0.22), (x, 0.12, z), (x, -0.12, z)]
        verts = [(x, 0, z + s), (x + s * 0.25, 0, z + s * 0.25), (x + s, 0, z),
                 (x + s * 0.25, 0, z - s * 0.25), (x, 0, z - s), (x - s * 0.25, 0, z - s * 0.25),
                 (x - s, 0, z), (x - s * 0.25, 0, z + s * 0.25), (x, 0.1, z), (x, -0.1, z)]
        faces = []
        for i in range(8):
            faces.append((i, (i + 1) % 8, 8))
            faces.append(((i + 1) % 8, i, 9))
        spark.mesh(verts, faces)
    m.anchor("Burst", (0, 0, BELT_TOP))
    m.meta["star"] = {"axis": "Y", "part": "Star", "note": "spins about Roblox Y at StarCenter"}
    m.meta["placement"] = PLACEMENT


# ============================================================== EndChute
@model("EndChute", "machine")
def EndChute(m):
    chute = m.obj("Chute", "TRED")
    gold = m.obj("Gold", "GOLD", "Metal")
    dark = m.obj("Dark", "IRON", "Metal")
    white = m.obj("Stripes", "WHITE")
    glow = m.obj("Glow", "WARM", "Neon", collide=False)

    y0, y1 = -1.8, 1.95
    n = 12

    def zf(f):
        return 2.92 - 0.4 * f ** 1.6

    def hin(f):
        return 1.68 - 0.36 * f

    def wall(f):
        return 0.95 - 0.5 * f

    path = [(0, y0 + (y1 - y0) * i / n, zf(i / n)) for i in range(n + 1)]
    sweep_profile(chute, path, lambda f: u_trough(hin(f), hin(f) + 0.2, wall(f), 0.18))
    # white candy stripes wrapped over the outside of the scoop
    for f in (0.17, 0.45, 0.73):
        y, z, h = y0 + (y1 - y0) * f, zf(f), hin(f) + 0.2
        white.box((0, y, z - 0.2), (2 * h + 0.04, 0.32, 0.06), bevel=0.02, rot=(0, 0, 0))
        for sx in (-1, 1):
            white.box((sx * (h + 0.02), y, z + wall(f) / 2 - 0.08), (0.06, 0.32, wall(f) + 0.2),
                      bevel=0.02)
    # rolled gold edges on the wall tops and across the back
    for sx in (-1, 1):
        gold.sweep([(sx * (hin(i / n) + 0.1), p[1], p[2] + wall(i / n) + 0.02)
                    for i, p in enumerate(path)], 0.1, seg=6)
    gold.cyl((0, y1 - 0.02, zf(1.0) - 0.05), 0.1, 2 * hin(1.0) + 0.3, seg=6, axis="X")
    # candy-cane trestle legs
    for y in (-1.25, 1.35):
        z = zf((y - y0) / (y1 - y0)) - 0.2
        for sx in (-1, 1):
            helix_bands([chute, white], (sx * 1.4, y), 0.16, 0.16, 0.2, z, n=6,
                        turns=0.9 * sx, rows=10, sub=1)
            dark.lathe([(0.34, 0), (0.34, 0.1), (0.24, 0.22), (0, 0.22)],
                       center=(sx * 1.4, y, 0), seg=10)
        gold.cyl((0, y, 0.9), 0.07, 2.8, seg=6, axis="X")
    for sx in (-1, 1):
        gold.beam((sx * 1.4, -1.25, 0.95), (sx * 1.4, 1.35, 0.95), 0.12, 0.12, bevel=0.03)
    for i in range(1, n, 2):
        p, f = path[i], i / n
        for sx in (-1, 1):
            bulb(glow, (sx * (hin(f) + 0.1), p[1], p[2] + wall(f) + 0.17), 0.11)
    # coin sign on the player side
    px = -2.0
    dark.box((px, 0.9, 1.85), (0.22, 0.22, 3.7), bevel=0.05)
    dark.box((px, 0.9, 0.08), (0.6, 0.6, 0.16), bevel=0.05)
    gold.cyl((px, 0.9, 3.55), 0.62, 0.16, seg=20, axis="X", bevel=0.05)
    glow.torus((px, 0.9, 3.55), 0.66, 0.05, seg=20, seg_minor=4, axis="X")
    puffy_star(glow, (px - 0.1, 0.9, 3.55), 0.36, 0.16, 0.04, 0.06, rot=rz(90))
    puffy_star(glow, (px + 0.1, 0.9, 3.55), 0.36, 0.16, 0.04, 0.06, rot=rz(90))
    gold.cone((px + 0.08, 0.9, 2.62), 0.22, 0.36, seg=10, r_top=0.06)
    gold.sphere((px + 0.08, 0.9, 2.44), 0.07, seg=6, rings=4)
    dark.cyl((px + 0.08, 0.9, 2.86), 0.03, 0.2, seg=4)
    dark.box((px + 0.05, 0.9, 2.95), (0.2, 0.06, 0.06), bevel=0.0)
    m.anchor("In", (0, -2.2, BELT_TOP))
    m.anchor("Out", (0, y1, 2.62))
    m.meta["sellBinOffset"] = [0, 0, -3.6]
    m.meta["placement"] = ("put In on the belt End, front (+Y Blender) along travel; "
                           "SellBin origin = this origin + sellBinOffset (Roblox model space)")


# =============================================================== SellBin
@model("SellBin", "machine")
def SellBin(m):
    tub = m.obj("Tub", "WOOD", "WoodPlanks")
    gold = m.obj("Gold", "GOLD", "Metal")
    rim = m.obj("Rim", "GOLD", "Neon")
    holly = m.obj("Holly", "HOLLY")
    red = m.obj("Red", "TRED")
    white = m.obj("White", "WHITE")
    post = m.obj("Post", "WOODD", "Wood")
    glow = m.obj("Glow", "WARM", "Neon", collide=False)

    tub.lathe([(2.0, 0.08), (2.3, 1.1), (2.45, 2.12), (2.25, 2.12), (2.1, 1.1), (0.0, 1.1)],
              seg=16)
    tub.shade = "flat"  # flat staves read better
    post.lathe([(2.05, 0.0), (2.08, 0.1), (2.0, 0.12), (0.0, 0.12)], seg=16)
    gold.torus((0, 0, 0.42), 2.12, 0.08, seg=24, seg_minor=5)
    gold.torus((0, 0, 1.7), 2.4, 0.08, seg=24, seg_minor=5)
    rim.torus((0, 0, 2.16), 2.36, 0.13, seg=24, seg_minor=6)
    # heap of coins
    gold.lathe([(2.2, 1.5), (1.95, 1.9), (1.3, 2.22), (0.6, 2.4), (0.0, 2.44)], seg=16)
    coins = ((0.5, 0.3, 2.42, 25, 10), (-0.8, 0.6, 2.3, -20, 40), (1.2, -0.6, 2.18, 30, 80),
             (-0.3, -1.1, 2.24, -35, 120), (0.1, 1.3, 2.2, 15, 200), (-1.4, -0.2, 2.12, 40, 300),
             (1.0, 1.0, 2.16, -25, 160), (2.6, 1.5, 0.05, 0, 0), (2.9, 0.9, 0.05, 0, 50))
    for x, y, z, tilt, spin in coins:
        gold.cyl((x, y, z), 0.3, 0.08, seg=10, rot=rz(spin) @ rx(tilt), bevel=0.02)
    # holly sprig and bow on the front
    for a in (-35, 35, 0):
        holly.sphere((0.42 * math.sin(math.radians(a)), 2.42, 1.32 + 0.25 * math.cos(math.radians(a))),
                     0.38, seg=6, rings=4, scale=(0.5, 0.18, 1.0), rot=ry(a + 90))
    for dx, dz in ((-0.12, 1.3), (0.12, 1.3), (0.0, 1.48)):
        red.sphere((dx, 2.52, dz), 0.12, seg=6, rings=4)
    # candy cane hooked over the rim at the back right
    a = math.radians(-60)
    cx, cy = 2.36 * math.cos(a), 2.36 * math.sin(a)
    out = Vector((math.cos(a), math.sin(a), 0))
    base_p = Vector((cx, cy, 0)) - out * 0.4
    pts = [base_p + UP * (0.9 + 0.2 * i) for i in range(8)]
    top = pts[-1]
    for i in range(1, 10):
        ph = math.pi * i / 9
        pts.append(top + out * (0.4 - 0.4 * math.cos(ph)) + UP * (0.4 * math.sin(ph)))
    pts.append(pts[-1] - UP * 0.25)
    candy_tube(red, white, pts, 0.13, band=0.32, tilt=38, seg=8)
    # coin sign on a post at the back
    post.box((0, -2.15, 1.8), (0.24, 0.24, 2.6), bevel=0.05)
    gold.cyl((0, -2.15, 3.28), 0.72, 0.18, seg=22, axis="Y", bevel=0.05)
    puffy_star(glow, (0, -2.03, 3.28), 0.42, 0.18, 0.04, 0.06)
    puffy_star(glow, (0, -2.27, 3.28), 0.42, 0.18, 0.04, 0.06)
    m.anchor("In", (0, 0, 2.5))


# ============================================================ tube parts
@model("TubeRing", "prop")
def TubeRing(m):
    ring = m.obj("Ring", "BRASS", "Metal")
    bolts = m.obj("Bolts", "GOLD", "Metal")
    prof = [(1.36, -0.4), (1.58, -0.4), (1.62, -0.36), (1.62, -0.22), (1.52, -0.17),
            (1.52, 0.17), (1.62, 0.22), (1.62, 0.36), (1.58, 0.4), (1.36, 0.4)]
    ring.lathe(prof + [prof[0]], seg=24, axis="Y", cap_bottom=False, cap_top=False)
    for i in range(8):
        a = TAU * i / 8
        d = (math.cos(a), 0, math.sin(a))
        bolts.cyl((1.56 * d[0], 0, 1.56 * d[2]), 0.1, 0.12, seg=6, axis=d)
    m.meta["axis"] = "Z (Roblox): the tube runs along the ring's LookVector; origin = ring centre"


@model("TubeFunnel", "prop")
def TubeFunnel(m):
    horn = m.obj("Horn", "BRASS", "Metal")
    lining = m.obj("Lining", "TRED")
    gold = m.obj("Gold", "GOLD", "Metal")
    out = [(1.38, 0.0), (1.64, 0.0), (1.64, 0.5), (1.52, 0.56), (1.56, 1.2), (1.66, 1.8),
           (1.82, 2.35), (1.98, 2.82)]
    inner = [(1.86, 2.9), (1.72, 2.4), (1.56, 1.85), (1.46, 1.25), (1.4, 0.6), (1.38, 0.0)]
    horn.lathe(out + inner, seg=24, axis="Y", cap_bottom=False, cap_top=False)
    lin = [(1.84, 2.86), (1.7, 2.38), (1.54, 1.85), (1.44, 1.25), (1.38, 0.62)]
    lining.lathe(lin + [(r - 0.04, z) for r, z in reversed(lin)] + [lin[0]], seg=24, axis="Y",
                 cap_bottom=False, cap_top=False)
    gold.torus((0, 2.86, 0), 1.94, 0.12, seg=24, seg_minor=6, axis="Y")
    gold.torus((0, 0.56, 0), 1.56, 0.08, seg=24, seg_minor=5, axis="Y")
    for i in range(8):
        a = TAU * i / 8 + TAU / 16
        d = (math.cos(a), 0, math.sin(a))
        gold.cyl((1.66 * d[0], 0.25, 1.66 * d[2]), 0.1, 0.1, seg=6, axis=d)
    m.anchor("Mouth", (0, 3.0, 0))
    m.anchor("Neck", (0, 0, 0))
    m.meta["axis"] = ("origin = neck (tube joint); the mouth faces the model front "
                      "(LookVector); the glass tube continues out of the back")


# ============================================================= WrapTable
@model("WrapTable", "machine")
def WrapTable(m):
    top = m.obj("Top", "WOODL", "Wood")
    wood = m.obj("Wood", "WOODD", "Wood")
    red = m.obj("Red", "TRED")
    green = m.obj("Green", "TGREEN")
    white = m.obj("White", "WHITE")
    brass = m.obj("Brass", "BRASS", "Metal")
    steel = m.obj("Steel", "STEEL", "Metal")
    gold = m.obj("Gold", "GOLD")
    blue = m.obj("Blue", "TBLUE")

    yb, yf = -1.3, 2.1
    yc, d = (yb + yf) / 2, yf - yb
    top.box((0, yc, 2.76), (8.0, d, 0.28), bevel=0.08, segments=2)
    top.box((0, yc, 0.62), (7.3, d - 0.6, 0.14), bevel=0.04)
    for x in (-3.62, 3.62):
        for y in (yb + 0.3, yf - 0.3):
            wood.lathe([(0.22, 0.0), (0.27, 0.1), (0.2, 0.26), (0.17, 1.0), (0.24, 1.18),
                        (0.16, 1.45), (0.19, 2.0), (0.22, 2.62), (0.0, 2.62)],
                       center=(x, y, 0), seg=10)
    wood.box((0, yf - 0.3, 2.42), (7.0, 0.14, 0.42), bevel=0.04)
    wood.box((0, yb + 0.3, 2.42), (7.0, 0.14, 0.42), bevel=0.04)
    for x in (-3.62, 3.62):
        wood.box((x, yc, 2.42), (0.14, d - 0.8, 0.42), bevel=0.04)
    # bunting along the front edge
    for i in range(11):
        x = -3.3 + 0.66 * i
        o = red if i % 2 == 0 else green
        o.mesh([(x - 0.28, yf + 0.03, 2.58), (x + 0.28, yf + 0.03, 2.58), (x, yf + 0.03, 2.08),
                (x - 0.28, yf + 0.09, 2.58), (x + 0.28, yf + 0.09, 2.58), (x, yf + 0.09, 2.08)],
               [(0, 2, 1), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)])
    white.sweep([(-3.6, yf + 0.06, 2.6)] + [(-3.3 + 0.66 * i + 0.33, yf + 0.06, 2.55)
                                           for i in range(10)] + [(3.6, yf + 0.06, 2.6)],
                0.025, seg=4)
    # paper-roll dispenser at the back left
    for x in (-3.5, -0.7):
        wood.box((x, -0.85, 3.4), (0.16, 0.5, 1.28), bevel=0.05)
        wood.cyl((x, -0.85, 4.0), 0.25, 0.16, seg=10, axis="X")
    red.cyl((-2.1, -0.85, 3.62), 0.5, 2.6, seg=16, axis="X", bevel=0.05)
    for x in (-2.9, -2.1, -1.3):
        white.cyl((x, -0.85, 3.62), 0.515, 0.16, seg=16, axis="X")
    brass.cyl((-2.1, -0.85, 3.62), 0.1, 3.05, seg=8, axis="X")
    for x in (-3.65, -0.55):
        brass.sphere((x, -0.85, 3.62), 0.13, seg=8, rings=5)
    red.box((-2.1, -1.27, 3.2), (2.5, 0.05, 0.85), bevel=0.0, rot=(-12, 0, 0))
    steel.box((-2.1, -1.2, 2.96), (2.7, 0.12, 0.08), bevel=0.02)
    # bucket of standing paper rolls on the left end
    wood.lathe([(0.42, 2.9), (0.52, 3.6), (0.44, 3.6), (0.36, 3.0), (0.0, 3.0)],
               center=(-3.2, 1.25, 0), seg=12)
    for (dx, dy, h, o) in ((-0.12, -0.1, 1.6, green), (0.15, 0.05, 1.35, blue),
                           (-0.05, 0.18, 1.1, gold)):
        o.cyl((-3.2 + dx, 1.25 + dy, 2.9 + h / 2), 0.15, h, seg=8)
    # tape dispenser
    red.box((1.6, 0.9, 3.12), (0.9, 0.5, 0.44), bevel=0.14, segments=2)
    red.box((1.25, 0.9, 3.0), (0.4, 0.5, 0.2), bevel=0.06)
    white.torus((1.75, 0.9, 3.38), 0.27, 0.1, seg=12, seg_minor=5, axis="Y")
    brass.cyl((1.75, 0.9, 3.38), 0.12, 0.5, seg=8, axis="Y")
    steel.box((1.08, 0.9, 3.12), (0.06, 0.46, 0.14), bevel=0.0)
    # scissors lying open on the table
    for s in (-1, 1):
        rot = rz(90 + s * 14)
        steel.prism((-1.2, 1.05, 2.93), [(0.0, -0.06), (0.85, 0.0), (0.0, 0.07)], 0.04, rot=rot)
        hb = Vector((-1.2, 1.05, 2.94)) + Vector((math.cos(math.radians(270 + s * 14)),
                                                  math.sin(math.radians(270 + s * 14)), 0)) * 0.3
        red.torus(tuple(hb), 0.15, 0.045, seg=10, seg_minor=4)
    brass.cyl((-1.2, 1.05, 2.97), 0.05, 0.04, seg=6)
    # ribbon spools on pegs at the right end
    for (x, y, o) in ((2.75, -0.55, gold), (3.35, -0.55, green), (3.05, 0.25, blue)):
        wood.cyl((x, y, 3.25), 0.06, 0.72, seg=6)
        top.cyl((x, y, 2.95), 0.3, 0.06, seg=12)
        top.cyl((x, y, 3.33), 0.3, 0.06, seg=12)
        o.cyl((x, y, 3.14), 0.26, 0.34, seg=12)
    gold.sweep([(2.75, -0.3, 3.14), (2.62, 0.0, 2.95), (2.7, 0.4, 2.93), (2.5, 0.75, 2.94)],
               0.03, seg=4)
    blue.sweep([(3.05, 0.5, 3.14), (3.0, 0.9, 2.95), (3.25, 1.3, 2.93), (3.1, 1.75, 2.94)],
               0.03, seg=4)
    # a finished little gift waiting on the table
    gold.box((0.3, 0.6, 3.15), (0.6, 0.6, 0.5), bevel=0.04)
    red.box((0.3, 0.6, 3.15), (0.62, 0.14, 0.52), bevel=0.02)
    red.box((0.3, 0.6, 3.15), (0.14, 0.62, 0.52), bevel=0.02)
    red.torus((0.2, 0.6, 3.45), 0.1, 0.035, seg=8, seg_minor=4, axis="Y")
    red.torus((0.4, 0.6, 3.45), 0.1, 0.035, seg=8, seg_minor=4, axis="Y")
    m.anchor("Gift", (0, -4.0, BELT_TOP))
    m.anchor("Stand", (0, 3.2, 0))
    m.meta["placement"] = ("origin = table centre on the floor, 4 studs in front of the Belt2 "
                           "centreline; Gift = belt top at the wrap stop")


# ================================================================ Sorter
SORT_ANG = {"Red": -57.0, "Green": -21.0, "Blue": 21.0, "Gold": 57.0}  # deg from +Y
SORT_COL = {"Red": "TRED", "Green": "TGREEN", "Blue": "TBLUE", "Gold": "GOLD"}


@model("Sorter", "machine")
def Sorter(m):
    body = m.obj("Body", "HOLLY")
    trim = m.obj("Trim", "GOLD", "Metal")
    spin = m.obj("Spinner", "WHITE", seg="Spinner")
    spinr = m.obj("SpinnerRed", "TRED", seg="Spinner")
    red = m.obj("Red", "TRED")
    white = m.obj("White", "WHITE")
    bulbs = m.obj("Bulbs", "WARM", "Neon", collide=False)
    snow = m.obj("Snow", "SNOW", "Snow")

    # pedestal
    body.lathe([(3.1, 0), (3.1, 0.25), (2.9, 0.4), (2.6, 0.55), (2.5, 3.0), (2.75, 3.25),
                (2.9, 3.42), (2.9, 3.6), (0, 3.6)], seg=32)
    trim.torus((0, 0, 0.42), 2.88, 0.07, seg=32, seg_minor=4)
    trim.torus((0, 0, 3.5), 2.94, 0.08, seg=32, seg_minor=4)
    for i in range(10):
        a = TAU * i / 10
        if math.sin(a) > 0.35:
            continue  # chutes cover the front
        rivet(trim, (2.56 * math.cos(a), 2.56 * math.sin(a), 1.9), 0.09)
    # peppermint turntable
    hz = 3.95
    spin.cyl((0, 0, 3.77), 2.55, 0.36, seg=32, bevel=0.08)
    for k in range(8):
        a0 = TAU * k / 8
        pts = [(0, 0)] + [(2.38 * math.cos(a0 + TAU / 16 * t / 3), 2.38 * math.sin(a0 + TAU / 16 * t / 3))
                          for t in range(4)]
        verts = [(x, y, hz + 0.0) for x, y in pts] + [(x, y, hz + 0.03) for x, y in pts]
        spinr.mesh(verts, [tuple(range(4, -1, -1)), tuple(range(5, 10))] +
                   [(j, j + 1, j + 6, j + 5) for j in range(4)] + [(4, 0, 5, 9)])
    spinr.prism((0, 2.15, hz + 0.1), [(-0.35, -0.3), (0.35, -0.3), (0.0, 0.35)], 0.16, bevel=0.03)
    spin.torus((0, 0, hz + 0.18), 2.36, 0.09, seg=24, seg_minor=5, arc=200, rot=rz(170))
    spinr.cyl((0, 0, hz + 0.02), 0.35, 0.06, seg=12)
    m.anchor("SpinAxis", (0, 0, hz))
    m.anchor("Hold", (0, 0, hz))
    # candy posts holding the hopper
    for a in (180, 105, -105):
        x, y = 2.7 * math.sin(math.radians(a)), 2.7 * math.cos(math.radians(a))
        helix_bands([red, white], (x, y), 0.2, 0.2, 3.6, 8.5, n=6, turns=1.2, rows=16, sub=1)
        trim.torus((x, y, 3.66), 0.22, 0.06, seg=10, seg_minor=4)
    # funnel hopper
    zn, zm = 6.95, 9.0
    red.lathe([(1.7, zn), (3.1, zm), (2.95, zm + 0.02), (1.58, zn + 0.18)], seg=28,
              cap_bottom=False, cap_top=False)
    red.lathe([(1.7, zn), (1.58, zn + 0.18)], seg=28, cap_bottom=False, cap_top=False)
    _funnel_stripes(white, zn, zm)
    trim.torus((0, 0, zm), 3.06, 0.15, seg=28, seg_minor=6)
    trim.cyl((0, 0, zn - 0.05), 1.78, 0.36, seg=24, bevel=0.05)
    for i in range(14):
        a = TAU * (i + 0.5) / 14
        bulb(bulbs, (3.06 * math.cos(a), 3.06 * math.sin(a), zm + 0.22), 0.15)
    for a in (40, 160, 280):
        snow.torus((0, 0, zm + 0.12), 3.04, 0.17, seg=8, seg_minor=5, arc=55, rot=rz(a))
    m.anchor("In", (0, 0, zm))

    # elf lever and a gauge on the back of the pedestal
    la = math.radians(125)
    lv = Vector((math.sin(la), math.cos(la), 0))
    lb = lv * 2.62 + UP * 1.6
    trim.box(tuple(lb), (0.5, 0.5, 0.7), bevel=0.08, rot=rz(-125))
    trim.beam(tuple(lb + lv * 0.2), tuple(lb + lv * 0.75 + UP * 1.3), 0.12, 0.12, bevel=0.03)
    red.sphere(tuple(lb + lv * 0.8 + UP * 1.42), 0.2, seg=8, rings=5)
    gv = Vector((0, -1, 0))
    trim.cyl(tuple(gv * 2.62 + UP * 2.0), 0.55, 0.14, seg=16, axis="Y", bevel=0.03)
    white.cyl(tuple(gv * 2.68 + UP * 2.0), 0.46, 0.08, seg=16, axis="Y")
    red.beam(tuple(gv * 2.74 + UP * 2.0), tuple(gv * 2.74 + UP * 2.32 + Vector((0.18, 0, 0))),
             0.06, 0.04, bevel=0.0, up=(0, -1, 0))

    # chutes fanning toward the four bays, each ending in a collar the glass tube plugs into
    zc, rc = 2.6, 5.6
    out_dirs = {}
    for name, ang in SORT_ANG.items():
        ch = m.obj("Chute" + name, SORT_COL[name])
        btn = m.obj("Button" + name, SORT_COL[name], "Neon")
        a = math.radians(ang)
        dv = Vector((math.sin(a), math.cos(a), 0))
        S = dv * 2.25 + UP * (hz - 0.08)
        E = dv * (rc - 0.3) + UP * (zc - 1.25)
        path = [tuple(S.lerp(E, t) + UP * (0.25 * math.sin(math.pi * t))) for t in
                (i / 6 for i in range(7))]
        sweep_profile(ch, path, u_trough(1.15, 1.32, 0.62, 0.16))
        cc = dv * rc + UP * zc
        ring_lathe(ch, 1.4, 1.62, -0.32, 0.32, seg=24, center=tuple(cc), axis=tuple(dv))
        ch.cyl(tuple(cc + UP * 1.66), 0.62, 0.26, seg=14, bevel=0.06)
        btn.sphere(tuple(cc + UP * 1.8), 0.52, seg=12, rings=6, scale=(1, 1, 0.55))
        m.anchor("Out" + name, tuple(cc + dv * 0.32))
        out_dirs[name] = [round(dv.x, 4), 0, round(-dv.y, 4)]
    m.meta["chutes"] = {"order": ["Red", "Green", "Blue", "Gold"], "outDir": out_dirs,
                        "note": "Out* = collar mouth centres (tube radius 1.4); outDir = "
                                "collar axis in Roblox model space, aimed at bays x=-33,-11,11,33"}


def _funnel_stripes(o, zn, zm, n=7, turns=0.28, rows=6, width=0.45):
    """White swirl stripes laid just outside the red funnel cone."""
    verts, faces = [], []
    for k in range(n):
        b0 = len(verts)
        for rw in range(rows + 1):
            f = rw / rows
            z = zn + 0.05 + (zm - zn - 0.1) * f
            rad = 1.72 + (3.12 - 1.72) * (z - zn) / (zm - zn) + 0.012
            for s in range(3):
                a = TAU * k / n + TAU * turns * f + (TAU / n) * width * s / 2
                verts.append((rad * math.cos(a), rad * math.sin(a), z))
        for rw in range(rows):
            for s in range(2):
                i = b0 + rw * 3 + s
                faces.append((i, i + 1, i + 4, i + 3))
    o.mesh(verts, faces)


# ============================================================ LoadingBay
@model("LoadingBay", "machine")
def LoadingBay(m):
    plank = m.obj("Planks", "WOOD", "WoodPlanks")
    wood = m.obj("Wood", "WOODD", "Wood")
    accent = m.obj("Accent", "WHITE", tint="Bay")
    straw = m.obj("Straw", "STRAW", "Fabric")
    sign = m.obj("Sign", "CREAM")
    brass = m.obj("Brass", "BRASS", "Metal")

    for x in (-3.4, 0.0, 3.4):
        wood.box((x, 0, 0.32), (0.6, 6.0, 0.64), bevel=0.08)
    for i in range(6):
        y = -2.5 + i
        plank.box((0, y, 0.78), (8.0, 0.92, 0.26), bevel=0.06)
        for x in (-3.4, 0.0, 3.4):
            rivet(brass, (x, y, 0.92), 0.05)
    accent.box((0, 3.02, 0.5), (8.0, 0.1, 0.36), bevel=0.03)
    # low rails on three sides
    posts = [(-3.8, -2.8), (0.0, -2.8), (3.8, -2.8), (-3.8, 0.1), (3.8, 0.1), (-3.8, 2.8),
             (3.8, 2.8)]
    for x, y in posts:
        if (x, y) == (3.8, 2.8):
            continue
        wood.box((x, y, 1.25), (0.3, 0.3, 0.7), bevel=0.05)
        accent.sphere((x, y, 1.72), 0.2, seg=8, rings=5)
    for a, b in (((-3.8, -2.8), (3.8, -2.8)), ((-3.8, -2.8), (-3.8, 2.8)),
                 ((3.8, -2.8), (3.8, 2.6))):
        wood.beam((a[0], a[1], 1.48), (b[0], b[1], 1.48), 0.16, 0.16)
    # straw bedding where the gifts pile up
    straw.lathe([(2.3, 0.9), (2.1, 1.0), (1.3, 1.08), (0.0, 1.1)], center=(0, -0.3, 0), seg=14)
    for (x, y, r, k) in ((-1.4, -0.9, 0.7, 0), (1.3, -1.1, 0.6, 1), (-0.9, 0.9, 0.6, 2),
                         (1.1, 0.7, 0.55, 3), (0.1, -1.7, 0.55, 4)):
        snow_blob(straw, (x, y, 1.02), r, scale=(1.4, 1.0, 0.3), rot=rz(40 * k))
    for i in range(18):
        a = TAU * i / 18
        r = 2.0 + 0.35 * ((i * 7) % 3)
        straw.box((r * math.cos(a), -0.3 + r * math.sin(a), 0.98), (0.7, 0.06, 0.06), bevel=0.0,
                  rot=rz(math.degrees(a) + 60 + (i % 3) * 25) @ ry(8 * ((i % 3) - 1)))
    # fill sign on the front-right post
    wood.box((3.8, 2.8, 1.4), (0.3, 0.3, 2.9), bevel=0.05)
    wood.box((3.8, 2.82, 2.5), (2.4, 0.14, 1.5), bevel=0.05)
    sign.box((3.8, 2.9, 2.5), (2.15, 0.06, 1.25), bevel=0.02)
    accent.prism((4.15, 2.8, 3.6), [(-0.35, 0.0), (0.4, 0.15), (-0.35, 0.32)], 0.06,
                 axis=(0, -1, 0))
    wood.cyl((3.8, 2.8, 3.55), 0.05, 0.6, seg=6)
    brass.sphere((3.8, 2.8, 3.88), 0.08, seg=6, rings=4)
    m.anchor("Sign", (3.8, 2.94, 2.5))
    m.anchor("Pile", (0, -0.3, 1.1))
    m.anchor("Drop", (0, -1.6, 4.0))
    m.anchor("Stand", (0, 4.3, 0))
    m.meta["placement"] = "front (+Y Blender, LookVector) faces the sleigh; tube arrives from the back"


# =============================================================== ElfDoor
@model("ElfDoor", "prop")
def ElfDoor(m):
    frame = m.obj("Frame", "WOODD", "Wood")
    door = m.obj("Door", "TGREEN", seg="Door")
    lines = m.obj("DoorLines", "HOLLY", seg="Door")
    dtrim = m.obj("DoorTrim", "BRASS", "Metal", seg="Door")
    glow = m.obj("DoorGlow", "WARM", "Neon", seg="Door")
    wreath = m.obj("Wreath", "HOLLY", seg="Door")
    berry = m.obj("Berries", "TRED", seg="Door")
    stone = m.obj("Stone", "STEEL")
    bulbs = m.obj("Bulbs", "WARM", "Neon", collide=False)

    hw, rr = 2.3, 2.3
    zc = 7.8 - rr
    path = [(-hw, 0, 0.0)] + [(rr * math.cos(math.pi * (1 - i / 14)), 0,
                                zc + rr * math.sin(math.pi * (1 - i / 14))) for i in range(15)] \
        + [(hw, 0, 0.0)]
    sec = [(-0.2, -0.75), (-0.2, 0.75), (-0.14, 0.81), (0.14, 0.81), (0.2, 0.75), (0.2, -0.75),
           (0.14, -0.81), (-0.14, -0.81)]
    sweep_planar(frame, path, sec)
    frame.box((0, 0.0, 7.95), (0.7, 1.75, 0.55), bevel=0.08)
    for sx in (-1, 1):
        stone.box((sx * hw, 0, 0.3), (0.7, 1.8, 0.6), bevel=0.08)
    stone.box((0, 0.1, 0.06), (4.2, 1.5, 0.12), bevel=0.04)
    # door leaf (front face at y=0.02), round top
    outline = round_top(4.12, 7.55, seg=14, y0=0.12)
    xz_slab(door, outline, -0.3, 0.02)
    for x in (-1.25, -0.42, 0.42, 1.25):
        h = zc + math.sqrt(max(0.0, 2.06 ** 2 - x ** 2)) - 0.1
        lines.box((x, 0.03, (0.2 + h) / 2), (0.07, 0.06, h - 0.2), bevel=0.0)
    for z in (1.2, 3.7, 5.7):
        dtrim.box((-1.25, 0.06, z), (1.6, 0.06, 0.2), bevel=0.02)
        rivet(dtrim, (-0.55, 0.09, z), 0.07)
        dtrim.cyl((-2.02, 0.0, z), 0.1, 0.5, seg=8)
    dtrim.sphere((1.55, 0.18, 3.4), 0.16, seg=8, rings=5)
    dtrim.cyl((1.55, 0.06, 3.4), 0.22, 0.06, seg=10, axis="Y")
    # round window with a warm glow
    dtrim.torus((0, 0.05, 6.05), 0.52, 0.09, seg=16, seg_minor=5, axis="Y")
    glow.cyl((0, -0.06, 6.05), 0.46, 0.08, seg=16, axis="Y")
    dtrim.box((0, 0.06, 6.05), (0.06, 0.05, 0.95), bevel=0.0)
    dtrim.box((0, 0.06, 6.05), (0.95, 0.05, 0.06), bevel=0.0)
    # wreath with berries and a bow
    wreath.torus((0, 0.22, 4.35), 0.58, 0.2, seg=14, seg_minor=6, axis="Y")
    for i in range(7):
        a = TAU * i / 7 + 0.3
        berry.sphere((0.6 * math.cos(a), 0.4, 4.35 + 0.6 * math.sin(a)), 0.09, seg=6, rings=4)
    for sx in (-1, 1):
        berry.sphere((sx * 0.22, 0.42, 3.78), 0.18, seg=6, rings=4, scale=(1.2, 0.4, 0.7),
                     rot=ry(sx * 25))
    berry.sphere((0, 0.44, 3.78), 0.09, seg=6, rings=4)
    # bulbs round the arch
    P = [Vector(p) for p in path]
    for i in range(2, 15, 2):
        n = Vector((0, 1, 0)).cross(_tangent(P, i)).normalized()
        bulb(bulbs, tuple(P[i] - n * 0.26 + Vector((0, 0.6, 0))), 0.12, up=tuple(-n))
    m.anchor("Hinge", (-2.06, 0.02, 0))
    m.anchor("Out", (0, 1.8, 0))
    m.meta["door"] = {"axis": "Y", "openDeg": 100,
                      "note": "rotate Door parts about Roblox Y at Hinge; +100 opens into the front"}


run_set("Machines")
