--!strict
--[[ Path (systems)
Polyline paths measured in studs. The maths works on plain numbers, so this module
also loads in the plain Luau CLI (qa/tests/path.test.luau); only cframeAt/positionAt/
Path.new/Path.arc/Path.toWorld touch Roblox types.

	local p = Path.new({Vector3, ...})            -- or Path.fromXYZ({{x,y,z}, ...}) (pure)
	p:length() -> number
	p:cframeAt(s) -> CFrame                       -- position + tangent (LookVector), up hint +Y; s clamped
	p:positionAt(s) -> Vector3
	p:sample(s) -> x, y, z, tx, ty, tz            -- pure, no allocation (hot loops use this)
	p:frameAt(s) -> x, y, z, r00..r22             -- pure: what cframeAt passes to CFrame.new
	p:closestS(x, y, z) -> s                      -- pure, nearest distance along the path
	p:pointCount() / p:point(i) -> x, y, z

	Path.arc(center: Vector3, radius, a0, a1, y, n) -> {Vector3}
		angle a measured in the XZ plane: point = center + (r cos a, 0, r sin a); Y is absolute.
		Example: Path.arc(Vector3.new(0,0,45), 18, math.pi, 0, 3, 32) runs (-18,3,45) -> (0,3,63) -> (18,3,45).
	Path.arcXYZ(cx, cz, radius, a0, a1, y, n) -> {{x,y,z}}   (pure)
	Path.smoothXYZ(pts, sub) -> {{x,y,z}}                       Catmull-Rom through every control point (pure)
	Path.smooth(points: {Vector3}, sub) -> {Vector3}
	Path.toWorld(points: {Vector3}, cf: CFrame) -> {Vector3}
]]

export type Path = {
	xs: { number },
	ys: { number },
	zs: { number },
	cum: { number }, -- cum[i] = distance from point 1 to point i
	total: number,
	length: (self: Path) -> number,
	sample: (self: Path, s: number) -> (number, number, number, number, number, number),
	positionAt: (self: Path, s: number) -> Vector3,
	cframeAt: (self: Path, s: number) -> CFrame,
	frameAt: (self: Path, s: number) -> (number, number, number, number, number, number, number, number, number, number, number, number),
	closestS: (self: Path, x: number, y: number, z: number) -> number,
	pointCount: (self: Path) -> number,
	point: (self: Path, i: number) -> (number, number, number),
}

type XYZ = { number }

local Path = {}
Path.__index = Path

local function build(xs: { number }, ys: { number }, zs: { number }): Path
	assert(#xs >= 2, "Path needs at least 2 points")
	local cum = table.create(#xs, 0)
	local total = 0
	for i = 2, #xs do
		local dx, dy, dz = xs[i] - xs[i - 1], ys[i] - ys[i - 1], zs[i] - zs[i - 1]
		total += math.sqrt(dx * dx + dy * dy + dz * dz)
		cum[i] = total
	end
	local self = { xs = xs, ys = ys, zs = zs, cum = cum, total = total }
	return (setmetatable(self, Path) :: any) :: Path
end

-- Pure constructor: list of {x, y, z}.
function Path.fromXYZ(pts: { XYZ }): Path
	local xs, ys, zs = {}, {}, {}
	for i, p in pts do
		xs[i], ys[i], zs[i] = p[1], p[2], p[3]
	end
	return build(xs, ys, zs)
end

function Path.new(points: { Vector3 }): Path
	local xs, ys, zs = {}, {}, {}
	for i, p in points do
		xs[i], ys[i], zs[i] = p.X, p.Y, p.Z
	end
	return build(xs, ys, zs)
end

function Path.length(self: Path): number
	return self.total
end

function Path.pointCount(self: Path): number
	return #self.xs
end

function Path.point(self: Path, i: number): (number, number, number)
	return self.xs[i], self.ys[i], self.zs[i]
end

-- Segment index i such that cum[i] <= s <= cum[i+1] (binary search).
local function segmentAt(cum: { number }, s: number): number
	local lo, hi = 1, #cum - 1
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if cum[mid] <= s then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return lo
end
Path._segmentAt = segmentAt

function Path.sample(self: Path, s: number): (number, number, number, number, number, number)
	local cum = self.cum
	if s < 0 then
		s = 0
	elseif s > self.total then
		s = self.total
	end
	local i = segmentAt(cum, s)
	-- skip zero-length segments for the tangent
	local j = i
	while j < #cum - 1 and cum[j + 1] - cum[j] < 1e-6 do
		j += 1
	end
	local xs, ys, zs = self.xs, self.ys, self.zs
	local seg = cum[j + 1] - cum[j]
	local tx, ty, tz = xs[j + 1] - xs[j], ys[j + 1] - ys[j], zs[j + 1] - zs[j]
	local f = 0
	if seg > 1e-9 then
		tx, ty, tz = tx / seg, ty / seg, tz / seg
		f = (s - cum[j]) / seg
		if f < 0 then
			f = 0
		end
	end
	local x = xs[j] + (xs[j + 1] - xs[j]) * f
	local y = ys[j] + (ys[j + 1] - ys[j]) * f
	local z = zs[j] + (zs[j + 1] - zs[j]) * f
	return x, y, z, tx, ty, tz
end

function Path.positionAt(self: Path, s: number): Vector3
	local x, y, z = self:sample(s)
	return Vector3.new(x, y, z)
end

-- Pure frame at s: x, y, z then the 3x3 rotation row-major (columns right | up | back, back = -look).
-- Right = look x worldUp; up = right x look. Falls back to +X right for vertical segments.
function Path.frameAt(self: Path, s: number): (number, number, number, number, number, number, number, number, number, number, number, number)
	local x, y, z, lx, ly, lz = self:sample(s)
	local rx, rz = -lz, lx -- (lx,ly,lz) x (0,1,0) = (-lz, 0, lx)
	local rl = math.sqrt(rx * rx + rz * rz)
	if rl < 1e-4 then
		rx, rz, rl = 1, 0, 1
	end
	rx, rz = rx / rl, rz / rl
	local ux = -rz * ly
	local uy = rz * lx - rx * lz
	local uz = rx * ly
	return x, y, z, rx, ux, -lx, 0, uy, -ly, rz, uz, -lz
end

-- One allocation per call (hot loops).
function Path.cframeAt(self: Path, s: number): CFrame
	return CFrame.new(self:frameAt(s))
end

function Path.closestS(self: Path, px: number, py: number, pz: number): number
	local xs, ys, zs, cum = self.xs, self.ys, self.zs, self.cum
	local best, bestS = math.huge, 0
	for i = 1, #xs - 1 do
		local ax, ay, az = xs[i], ys[i], zs[i]
		local dx, dy, dz = xs[i + 1] - ax, ys[i + 1] - ay, zs[i + 1] - az
		local len2 = dx * dx + dy * dy + dz * dz
		local f = 0
		if len2 > 1e-12 then
			f = ((px - ax) * dx + (py - ay) * dy + (pz - az) * dz) / len2
			f = math.clamp(f, 0, 1)
		end
		local qx, qy, qz = ax + dx * f - px, ay + dy * f - py, az + dz * f - pz
		local d2 = qx * qx + qy * qy + qz * qz
		if d2 < best then
			best = d2
			bestS = cum[i] + f * (cum[i + 1] - cum[i])
		end
	end
	return bestS
end

function Path.arcXYZ(cx: number, cz: number, radius: number, a0: number, a1: number, y: number, n: number): { XYZ }
	n = math.max(1, math.floor(n))
	local out = table.create(n + 1)
	for i = 0, n do
		local a = a0 + (a1 - a0) * (i / n)
		out[i + 1] = { cx + radius * math.cos(a), y, cz + radius * math.sin(a) }
	end
	return out
end

function Path.arc(center: Vector3, radius: number, a0: number, a1: number, y: number, n: number): { Vector3 }
	local out = {}
	for i, p in Path.arcXYZ(center.X, center.Z, radius, a0, a1, y, n) do
		out[i] = Vector3.new(p[1], p[2], p[3])
	end
	return out
end

-- Centripetal-free (uniform) Catmull-Rom through all control points; `sub` samples per span.
function Path.smoothXYZ(pts: { XYZ }, sub: number): { XYZ }
	local n = #pts
	if n < 3 or sub <= 1 then
		return table.clone(pts)
	end
	local out = {}
	for i = 1, n - 1 do
		local p0 = pts[math.max(i - 1, 1)]
		local p1 = pts[i]
		local p2 = pts[i + 1]
		local p3 = pts[math.min(i + 2, n)]
		for k = 0, sub - 1 do
			local t = k / sub
			local t2, t3 = t * t, t * t * t
			local q = {}
			for c = 1, 3 do
				q[c] = 0.5
					* (
						(2 * p1[c])
						+ (-p0[c] + p2[c]) * t
						+ (2 * p0[c] - 5 * p1[c] + 4 * p2[c] - p3[c]) * t2
						+ (-p0[c] + 3 * p1[c] - 3 * p2[c] + p3[c]) * t3
					)
			end
			table.insert(out, q)
		end
	end
	table.insert(out, { pts[n][1], pts[n][2], pts[n][3] })
	return out
end

function Path.smooth(points: { Vector3 }, sub: number): { Vector3 }
	local pts = {}
	for i, p in points do
		pts[i] = { p.X, p.Y, p.Z }
	end
	local out = {}
	for i, q in Path.smoothXYZ(pts, sub) do
		out[i] = Vector3.new(q[1], q[2], q[3])
	end
	return out
end

function Path.toWorld(points: { Vector3 }, cf: CFrame): { Vector3 }
	local out = table.create(#points)
	for i, p in points do
		out[i] = cf:PointToWorldSpace(p)
	end
	return out
end

return Path
