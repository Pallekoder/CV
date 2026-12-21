--!strict
-- Unit tests for Shared/AssetFit.luau: recover uniform scale + one of 24 axis rotations.
local AssetFit = require("../../src/ReplicatedStorage/Shared/AssetFit")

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

local rots = AssetFit.rotations()
check("24 rotations", #rots == 24, tostring(#rots))
check("identity first", rots[1].name == "+x +y +z")
local seen = {}
for _, r in rots do
	check("unique " .. r.name, not seen[r.name])
	seen[r.name] = true
end

-- manifest-side centres (model space) of an asymmetric 5-part model
local dst = { { 0, 1, 0 }, { 2, 0.5, -1 }, { -1.5, 3, 0.5 }, { 0.3, 2.2, 2.4 }, { -0.7, 0.2, -2 } }
local dstSizes = { { 1, 2, 1 }, { 0.5, 0.5, 3 }, { 2, 0.4, 0.4 }, { 1, 1, 1 }, { 0.2, 3, 1 } }

local function inverse(m: { { number } }): { { number } }
	-- rotation matrices are orthonormal: inverse = transpose
	return {
		{ m[1][1], m[2][1], m[3][1] },
		{ m[1][2], m[2][2], m[3][2] },
		{ m[1][3], m[2][3], m[3][3] },
	}
end

-- build "imported" data: src = R^-1 (dst - t) / s, sizes = |R^-1| size / s
local function makeImport(r: { { number } }, s: number, t: { number })
	local inv = inverse(r)
	local src, srcSizes = {}, {}
	for i, d in dst do
		local v = AssetFit.apply(inv, { d[1] - t[1], d[2] - t[2], d[3] - t[3] })
		src[i] = { v[1] / s, v[2] / s, v[3] / s }
		local sz = AssetFit.apply(inv, dstSizes[i])
		srcSizes[i] = { math.abs(sz[1]) / s, math.abs(sz[2]) / s, math.abs(sz[3]) / s }
	end
	return src, srcSizes
end

for k, r in rots do
	local s = 0.5 + k * 0.13
	local t = { k * 0.7, -3, 11 - k }
	local src, srcSizes = makeImport(r.m, s, t)
	local fit = AssetFit.fit(src, dst)
	check("rot " .. r.name .. " name", fit.name == r.name, fit.name)
	check("rot " .. r.name .. " scale", near(fit.scale, s, 1e-6), tostring(fit.scale))
	check("rot " .. r.name .. " residual", fit.residual < 1e-6, tostring(fit.residual))
	check("rot " .. r.name .. " t", near(fit.t[1], t[1], 1e-6) and near(fit.t[2], t[2], 1e-6) and near(fit.t[3], t[3], 1e-6))
	local fit2 = AssetFit.fit(src, dst, srcSizes, dstSizes)
	check("rot+sizes " .. r.name, fit2.name == r.name and fit2.residual < 1e-6, fit2.name)
end

-- Blender-FBX classic: Z-up to Y-up (x, y, z) -> (x, z, -y), 100x unit scale
do
	local zUpToYUp = { { 1, 0, 0 }, { 0, 0, 1 }, { 0, -1, 0 } }
	local src = makeImport(zUpToYUp, 100, { 0, 0, 0 })
	local fit = AssetFit.fit(src, dst)
	check("fbx axis name", fit.name == "+x +z -y", fit.name)
	check("fbx scale", near(fit.scale, 100, 1e-6), tostring(fit.scale))
end

-- noise: still the right rotation, small residual reported
do
	local r = rots[7]
	local src = makeImport(r.m, 2, { 1, 2, 3 })
	src[2][1] += 0.01
	local fit = AssetFit.fit(src, dst)
	check("noisy rotation", fit.name == r.name)
	check("noisy residual small but > 0", fit.residual > 0 and fit.residual < 0.05, tostring(fit.residual))
end

-- one part: centres cannot fix rotation; sizes do (a long thin part)
do
	local r = rots[10]
	local inv = inverse(r.m)
	local sz = AssetFit.apply(inv, { 0.5, 4, 1.5 })
	local fit = AssetFit.fit({ { 5, 5, 5 } }, { { 0, 0, 0 } }, { { math.abs(sz[1]), math.abs(sz[2]), math.abs(sz[3]) } }, { { 0.5, 4, 1.5 } })
	check("single part scale", near(fit.scale, 1, 1e-6), tostring(fit.scale))
	check("single part residual", fit.residual < 1e-6)
	-- without sizes: identity, scale 1
	local fit0 = AssetFit.fit({ { 5, 5, 5 } }, { { 0, 0, 0 } })
	check("single part no sizes -> identity", fit0.name == "+x +y +z" and near(fit0.scale, 1))
end

if failures > 0 then
	error(string.format("assetfit.test: %d failure(s)", failures))
end
print("assetfit.test: all passed")
