--!strict
--[[ AssetFit (systems) - pure maths for AssetLib.rebuildFromImport. No Roblox API, so it runs
in the plain Luau CLI (qa/tests/assetfit.test.luau).

Finds the uniform scale s, one of the 24 axis rotations R and translation t that best map
imported part centres onto manifest centres:   dst_i ~= s * R * src_i + t   (least squares).
Optional sizes (axis-aligned extents) join the fit as  dstSize_i ~= s * |R| * srcSize_i, which
breaks ties when the centres alone cannot fix the rotation (1 part, or all parts in a line).

	AssetFit.rotations() -> { {name = "+x +z -y", m = {{..},{..},{..}}} }   24 proper rotations
	AssetFit.apply(m, v) -> {x,y,z}
	AssetFit.fit(src, dst, srcSizes?, dstSizes?) -> {scale, rot, name, residual, t}
		src/dst: lists of {x,y,z}; residual = RMS error in dst units (studs)
]]

export type Vec = { number }
export type Mat = { { number } }
export type Rotation = { name: string, m: Mat }
export type Fit = { scale: number, rot: Mat, name: string, residual: number, t: Vec }

local AssetFit = {}

local AXES = { "x", "y", "z" }

local function det3(m: Mat): number
	return m[1][1] * (m[2][2] * m[3][3] - m[2][3] * m[3][2])
		- m[1][2] * (m[2][1] * m[3][3] - m[2][3] * m[3][1])
		+ m[1][3] * (m[2][1] * m[3][2] - m[2][2] * m[3][1])
end

local cached: { Rotation }? = nil

function AssetFit.rotations(): { Rotation }
	if cached then
		return cached
	end
	local out: { Rotation } = {}
	local perms = { { 1, 2, 3 }, { 1, 3, 2 }, { 2, 1, 3 }, { 2, 3, 1 }, { 3, 1, 2 }, { 3, 2, 1 } }
	for _, p in perms do
		for signs = 0, 7 do
			local m: Mat = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }
			local names = {}
			for r = 1, 3 do
				local sgn = if bit32.band(signs, bit32.lshift(1, r - 1)) ~= 0 then -1 else 1
				m[r][p[r]] = sgn
				names[r] = (if sgn > 0 then "+" else "-") .. AXES[p[r]]
			end
			if det3(m) > 0 then
				table.insert(out, { name = table.concat(names, " "), m = m })
			end
		end
	end
	-- identity first so ties resolve to "no rotation"
	table.sort(out, function(a, b)
		local ai = if a.name == "+x +y +z" then 0 else 1
		local bi = if b.name == "+x +y +z" then 0 else 1
		if ai ~= bi then
			return ai < bi
		end
		return a.name < b.name
	end)
	cached = out
	return out
end

function AssetFit.apply(m: Mat, v: Vec): Vec
	return {
		m[1][1] * v[1] + m[1][2] * v[2] + m[1][3] * v[3],
		m[2][1] * v[1] + m[2][2] * v[2] + m[2][3] * v[3],
		m[3][1] * v[1] + m[3][2] * v[2] + m[3][3] * v[3],
	}
end

local function absApply(m: Mat, v: Vec): Vec
	return {
		math.abs(m[1][1]) * v[1] + math.abs(m[1][2]) * v[2] + math.abs(m[1][3]) * v[3],
		math.abs(m[2][1]) * v[1] + math.abs(m[2][2]) * v[2] + math.abs(m[2][3]) * v[3],
		math.abs(m[3][1]) * v[1] + math.abs(m[3][2]) * v[2] + math.abs(m[3][3]) * v[3],
	}
end

local function mean(list: { Vec }): Vec
	local x, y, z = 0, 0, 0
	for _, v in list do
		x += v[1]
		y += v[2]
		z += v[3]
	end
	local n = math.max(#list, 1)
	return { x / n, y / n, z / n }
end

local function dot(a: Vec, b: Vec): number
	return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end

function AssetFit.fit(src: { Vec }, dst: { Vec }, srcSizes: { Vec }?, dstSizes: { Vec }?): Fit
	assert(#src == #dst and #src > 0, "AssetFit.fit: src/dst must be non-empty and equal length")
	local n = #src
	local ms, md = mean(src), mean(dst)
	local a, b = table.create(n), table.create(n)
	for i = 1, n do
		a[i] = { src[i][1] - ms[1], src[i][2] - ms[2], src[i][3] - ms[3] }
		b[i] = { dst[i][1] - md[1], dst[i][2] - md[2], dst[i][3] - md[3] }
	end
	local useSizes = srcSizes ~= nil and dstSizes ~= nil and #srcSizes == n and #dstSizes == n

	local best: Fit? = nil
	for _, r in AssetFit.rotations() do
		local num, den = 0, 0
		local ra = table.create(n)
		for i = 1, n do
			ra[i] = AssetFit.apply(r.m, a[i])
			num += dot(b[i], ra[i])
			den += dot(a[i], a[i])
		end
		local rs: { Vec } = {}
		if useSizes then
			for i = 1, n do
				rs[i] = absApply(r.m, (srcSizes :: { Vec })[i])
				num += dot((dstSizes :: { Vec })[i], rs[i])
				den += dot(rs[i], rs[i])
			end
		end
		local s = if den > 1e-12 then num / den else 1
		if s <= 0 then
			continue
		end
		local err, count = 0, 0
		for i = 1, n do
			for c = 1, 3 do
				local d = s * ra[i][c] - b[i][c]
				err += d * d
			end
			count += 1
		end
		if useSizes then
			for i = 1, n do
				for c = 1, 3 do
					local d = s * rs[i][c] - (dstSizes :: { Vec })[i][c]
					err += d * d
				end
				count += 1
			end
		end
		local residual = math.sqrt(err / math.max(count, 1))
		if not best or residual < best.residual - 1e-9 then
			local rms = AssetFit.apply(r.m, ms)
			best = {
				scale = s,
				rot = r.m,
				name = r.name,
				residual = residual,
				t = { md[1] - s * rms[1], md[2] - s * rms[2], md[3] - s * rms[3] },
			}
		end
	end
	assert(best, "AssetFit.fit: no rotation gave a positive scale")
	return best
end

return AssetFit
