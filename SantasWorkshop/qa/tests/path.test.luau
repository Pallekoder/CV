--!strict
-- Unit tests for Shared/Path.luau (pure maths only: plain Luau, no Roblox API).
local Path = require("../../src/ReplicatedStorage/Shared/Path")

local failures = 0
local function check(name: string, cond: boolean, detail: string?)
	if not cond then
		failures += 1
		print("  FAIL " .. name .. (if detail then ": " .. detail else ""))
	end
end
local function near(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-6)
end

-- straight line
do
	local p = Path.fromXYZ({ { 0, 0, 0 }, { 10, 0, 0 }, { 10, 0, 5 } })
	check("length", near(p:length(), 15))
	local x, y, z, tx, ty, tz = p:sample(4)
	check("sample on seg 1", near(x, 4) and near(y, 0) and near(z, 0))
	check("tangent seg 1", near(tx, 1) and near(ty, 0) and near(tz, 0))
	x, y, z, tx, ty, tz = p:sample(12)
	check("sample on seg 2", near(x, 10) and near(z, 2), string.format("%g %g %g", x, y, z))
	check("tangent seg 2", near(tx, 0) and near(tz, 1))
	x, y, z = p:sample(-5)
	check("clamp low", near(x, 0) and near(z, 0))
	x, y, z = p:sample(99)
	check("clamp high", near(x, 10) and near(z, 5))
	x, y, z = p:sample(10)
	check("exact joint", near(x, 10) and near(z, 0))
	check("closestS", near(p:closestS(5, 3, -1), 5))
	check("closestS seg 2", near(p:closestS(12, 0, 3), 13))
	check("pointCount", p:pointCount() == 3)
end

-- zero-length segment does not break the tangent
do
	local p = Path.fromXYZ({ { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, -4 } })
	local _, _, _, tx, ty, tz = p:sample(0)
	check("zero seg tangent", near(tx, 0) and near(ty, 0) and near(tz, -1), string.format("%g %g %g", tx, ty, tz))
	check("zero seg length", near(p:length(), 4))
end

-- segment lookup (binary search) on many points
do
	local cum = { 0, 1, 2, 3, 4, 5, 6, 7, 8 }
	check("segAt 0", Path._segmentAt(cum, 0) == 1)
	check("segAt 3.5", Path._segmentAt(cum, 3.5) == 4)
	check("segAt 8", Path._segmentAt(cum, 8) == 8)
	check("segAt 7.99", Path._segmentAt(cum, 7.99) == 8)
end

-- belt 1 arc: centre (0,45) r 18 from angle pi to 0 through the back (+Z)
do
	local pts = Path.arcXYZ(0, 45, 18, math.pi, 0, 3, 36)
	check("arc count", #pts == 37)
	check("arc start", near(pts[1][1], -18) and near(pts[1][3], 45) and near(pts[1][2], 3))
	check("arc mid", near(pts[19][1], 0, 1e-9) and near(pts[19][3], 63))
	check("arc end", near(pts[37][1], 18) and near(pts[37][3], 45, 1e-9))
	local p = Path.fromXYZ(pts)
	local exact = math.pi * 18
	check("arc length ~ pi r", math.abs(p:length() - exact) < 0.05, tostring(p:length()))
	local _, _, _, tx, _, tz = p:sample(0.01)
	check("arc starts heading +Z", tz > 0.99 and math.abs(tx) < 0.1)
	local _, _, _, tx2, _, tz2 = p:sample(p:length() - 0.01)
	check("arc ends heading -Z", tz2 < -0.99 and math.abs(tx2) < 0.1)
	-- fraction t lands on the right angle
	local x, _, z = p:sample(0.5 * p:length())
	check("arc t=0.5 at back", near(x, 0, 0.05) and near(z, 63, 0.05))
end

-- Catmull-Rom smoothing passes through every control point and keeps the ends
do
	local ctrl = { { 0, 0, 0 }, { 5, 2, 0 }, { 10, 0, 5 }, { 12, -1, 12 } }
	local sm = Path.smoothXYZ(ctrl, 4)
	check("smooth count", #sm == 3 * 4 + 1)
	for i, c in ctrl do
		local q = sm[(i - 1) * 4 + 1]
		check("smooth passes ctrl " .. i, near(q[1], c[1]) and near(q[2], c[2]) and near(q[3], c[3]))
	end
	local two = Path.smoothXYZ({ { 0, 0, 0 }, { 1, 0, 0 } }, 4)
	check("smooth 2 points unchanged", #two == 2)
end

-- frameAt: orthonormal, right-handed, LookVector = tangent, up has +Y
do
	local p = Path.fromXYZ({ { 0, 0, 0 }, { 10, 0, 0 }, { 10, 6, -8 }, { 10, 20, -8 } })
	for _, s in { 1, 12, 19.9, 25 } do
		local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = p:frameAt(s)
		local _, _, _, tx, ty, tz = p:sample(s)
		local R = { r00, r10, r20 }
		local U = { r01, r11, r21 }
		local B = { r02, r12, r22 }
		local function dot(a: { number }, b: { number }): number
			return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
		end
		local function cross(a: { number }, b: { number }): { number }
			return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
		end
		local tag = "frame s=" .. s
		check(tag .. " unit", near(dot(R, R), 1, 1e-9) and near(dot(U, U), 1, 1e-9) and near(dot(B, B), 1, 1e-9))
		check(tag .. " orthogonal", near(dot(R, U), 0, 1e-9) and near(dot(R, B), 0, 1e-9) and near(dot(U, B), 0, 1e-9))
		local c = cross(R, U)
		check(tag .. " right-handed", near(c[1], B[1], 1e-9) and near(c[2], B[2], 1e-9) and near(c[3], B[3], 1e-9))
		check(tag .. " look = tangent", near(-B[1], tx, 1e-9) and near(-B[2], ty, 1e-9) and near(-B[3], tz, 1e-9))
		check(tag .. " up not down", U[2] >= 0)
	end
	-- a flat belt heading -Z keeps the identity orientation
	local flat = Path.fromXYZ({ { 0, 3, 0 }, { 0, 3, -10 } })
	local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = flat:frameAt(5)
	check("flat -Z is identity", near(r00, 1) and near(r11, 1) and near(r22, 1) and near(r01, 0) and near(r02, 0) and near(r10, 0) and near(r12, 0) and near(r20, 0) and near(r21, 0))
end

if failures > 0 then
	error(string.format("path.test: %d failure(s)", failures))
end
print("path.test: all passed")
