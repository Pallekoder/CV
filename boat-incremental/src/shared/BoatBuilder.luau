--!strict
-- Builds the player's boat from plain parts: 8 tiers x 3 marks, leaky rowboat to crazy yacht.
-- Boat space: origin on the waterline amidships, bow towards -Z, starboard +X.
-- The root is the only anchored part; everything is welded to it, so moving the boat is one CFrame write.
local Config = require("./Config")

local BoatBuilder = {}
BoatBuilder.STAGES = 24

local V = Vector3.new
local rgb = Color3.fromRGB
local UP = V(0, 1, 0)

local NAVY, DEEP, WHITE = rgb(28, 48, 112), rgb(17, 28, 68), rgb(246, 248, 252)
local GOLD, TEAK, GLASS = rgb(246, 190, 66), rgb(205, 150, 92), rgb(24, 40, 66)
local CREAM, AQUA, GREY = rgb(255, 236, 205), rgb(70, 215, 245), rgb(150, 158, 175)
local CORAL, CYAN, PINK, LIME = rgb(255, 100, 96), rgb(60, 240, 255), rgb(255, 80, 210), rgb(130, 255, 120)
local WOOD, WOOD2 = rgb(158, 104, 60), rgb(124, 78, 44)
local PORT = rgb(120, 185, 225)
local WARM = rgb(255, 226, 150)

local PLASTIC, NEON = Enum.Material.SmoothPlastic, Enum.Material.Neon
local PLANKS, METAL = Enum.Material.WoodPlanks, Enum.Material.Metal

--            1   2   3   4   5     6   7   8   9   10  11  12  13  14  15  16  17  18  19  20  21  22  23  24
local LENGTH = { 10, 11, 12, 14, 15.5, 17, 20, 22, 24, 28, 31, 34, 39, 43, 47, 52, 57, 62, 67, 72, 77, 82, 86, 90 }
local HALF = { 2.3, 2.4, 2.5, 3.1, 3.3, 3.5, 4, 4.2, 4.5, 5.2, 5.6, 6, 6.6, 7, 7.4, 8, 8.5, 9, 9.8, 10.3, 10.8, 11.6, 12, 12.4 }

-- ================================================================ part helpers
type Opt = { mat: Enum.Material?, solid: boolean?, clear: number?, name: string?, spin: number?, shiny: number?, shape: Enum.PartType? }
type Outline = { { number } } -- { z, half width }, stern to bow
local model: Model
local root: Part

local function finish(p: BasePart, size: Vector3, cf: CFrame, color: Color3, o: Opt?)
	local opt: Opt = o or {}
	p.Name = opt.name or (if opt.solid then "Deck" else "Detail")
	p.Size = V(math.max(size.X, 0.05), math.max(size.Y, 0.05), math.max(size.Z, 0.05))
	p.CFrame = cf
	p.Color = color
	p.Material = opt.mat or PLASTIC
	p.Transparency = opt.clear or 0
	p.Reflectance = opt.shiny or 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = false
	p.Massless = true
	p.CanCollide = opt.solid == true
	p.CanTouch = false
	p.CanQuery = opt.solid == true
	p.CastShadow = size.X * size.Y * size.Z > 12 and (opt.clear or 0) < 0.3
	local weld = Instance.new("Weld")
	weld.Name = if opt.spin then "SpinWeld" else "Weld"
	weld.Part0 = root
	weld.Part1 = p
	weld.C0 = cf -- the root sits at the origin while building
	if opt.spin then
		weld:SetAttribute("Spin", opt.spin) -- radians per second around the part's own Y; BoatView turns C0
	end
	weld.Parent = p
	p.Parent = model
end

local function cbox(size: Vector3, cf: CFrame, color: Color3, o: Opt?)
	local p = Instance.new("Part")
	if o and o.shape then
		p.Shape = o.shape
	end
	finish(p, size, cf, color, o)
end
local function box(sx: number, sy: number, sz: number, x: number, y: number, z: number, color: Color3, o: Opt?)
	cbox(V(sx, sy, sz), CFrame.new(x, y, z), color, o)
end
-- the same box on both sides
local function pair(sx: number, sy: number, sz: number, x: number, y: number, z: number, color: Color3, o: Opt?)
	box(sx, sy, sz, x, y, z, color, o)
	box(sx, sy, sz, -x, y, z, color, o)
end
local function wedge(size: Vector3, cf: CFrame, color: Color3, o: Opt?)
	finish(Instance.new("WedgePart"), size, cf, color, o)
end
local function ball(d: number, x: number, y: number, z: number, color: Color3, o: Opt?)
	local opt = table.clone(o or {} :: Opt)
	opt.shape = Enum.PartType.Ball
	cbox(V(d, d, d), CFrame.new(x, y, z), color, opt)
end
-- frame whose X axis runs from a to b
local function along(a: Vector3, b: Vector3): CFrame
	local x = (b - a).Unit
	local ref = if math.abs(x.Y) > 0.98 then V(0, 0, 1) else UP
	local z = x:Cross(ref).Unit
	return CFrame.fromMatrix((a + b) / 2, x, z:Cross(x), z)
end
local function rod(a: Vector3, b: Vector3, d: number, color: Color3, o: Opt?)
	local opt = table.clone(o or {} :: Opt)
	opt.shape = Enum.PartType.Cylinder
	cbox(V((b - a).Magnitude, d, d), along(a, b), color, opt)
end
-- square beam from a to b: h tall, w wide
local function beam(a: Vector3, b: Vector3, h: number, w: number, color: Color3, o: Opt?)
	cbox(V((b - a).Magnitude, h, w), along(a, b), color, o)
end
-- flat disc
local function disc(d: number, h: number, x: number, y: number, z: number, color: Color3, o: Opt?)
	rod(V(x, y - h / 2, z), V(x, y + h / 2, z), d, color, o)
end

local function tri(a: Vector3, b: Vector3, c: Vector3, t: number, color: Color3, o: Opt?)
	local ab, ac, bc = b - a, c - a, c - b
	local d1, d2, d3 = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
	if d1 > d2 and d1 > d3 then
		c, a = a, c
	elseif d2 > d3 and d2 > d1 then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b
	local cross = ac:Cross(ab)
	if cross.Magnitude < 0.02 then
		return
	end
	local right = cross.Unit
	local up = bc:Cross(right).Unit
	local back = bc.Unit
	local h = math.abs(ab:Dot(up))
	local l1, l2 = math.abs(ab:Dot(back)), math.abs(ac:Dot(back))
	if l1 > 0.06 then
		wedge(V(t, h, l1), CFrame.fromMatrix((a + b) / 2, right, up, back), color, o)
	end
	if l2 > 0.06 then
		wedge(V(t, h, l2), CFrame.fromMatrix((a + c) / 2, -right, up, -back), color, o)
	end
end
local function quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, t: number, color: Color3, o: Opt?)
	-- split along the shorter diagonal: fewer slivers
	if (a - c).Magnitude <= (b - d).Magnitude then
		tri(a, b, c, t, color, o)
		tri(a, c, d, t, color, o)
	else
		tri(a, b, d, t, color, o)
		tri(b, c, d, t, color, o)
	end
end
-- rectangle spanned from corner p by edges to a and b
local function panel(p: Vector3, a: Vector3, b: Vector3, t: number, color: Color3, o: Opt?)
	local x, y = (a - p), (b - p)
	local xu = x.Unit
	local zu = xu:Cross(y).Unit
	cbox(V(x.Magnitude, y.Magnitude, t), CFrame.fromMatrix(p + (x + y) / 2, xu, zu:Cross(xu), zu), color, o)
end
local function mirror(v: Vector3): Vector3
	return V(-v.X, v.Y, v.Z)
end

-- flat plate with a tapered plan
local function slab(line: Outline, top: number, thick: number, color: Color3, o: Opt?)
	local y = top - thick / 2
	for i = 1, #line - 1 do
		local z1, w1, z2, w2 = line[i][1], line[i][2], line[i + 1][1], line[i + 1][2]
		local len, zc = z1 - z2, (z1 + z2) / 2
		local lo, d = math.min(w1, w2), math.abs(w1 - w2)
		if len > 0.05 then
			if lo > 0.05 then
				box(lo * 2, thick, len, 0, y, zc, color, o)
			end
			if d > 0.06 then
				local back = V(0, 0, if w1 > w2 then 1 else -1)
				for _, side in { 1, -1 } do
					local out = V(side, 0, 0)
					wedge(V(thick, d, len), CFrame.fromMatrix(V(side * (lo + d / 2), y, zc), out:Cross(back), out, back), color, o)
				end
			end
		end
	end
end

-- ================================================================ hull
type HullSpec = {
	L: number, B: number, S: number, rise: number, rake: number, flare: number, bow: number, n: number,
	deck: number, color: Color3, deckColor: Color3, deckMat: Enum.Material?, cap: Color3?, stripe: Color3?, glow: Color3?,
	plainFloor: boolean?, stern: number?,
}
type Hull = { L: number, B: number, zb: number, stern: number, deck: number, line: Outline, S: number, edge: (number, number) -> Vector3 }

local KEEL = -1.3
-- Lofted hull: flared sides, raked stem, bow bulwark that rises. Stern is square.
local function hull(s: HullSpec): Hull
	local stern = s.stern or s.L / 2
	local bowLen = s.L * s.bow
	local zb = -s.L / 2 + bowLen
	local function top(t: number): Vector3
		return V(s.B * (1 - t ^ 2.3), s.S + s.rise * t ^ 1.6, zb - t * bowLen)
	end
	local function low(t: number): Vector3
		return V((s.B - s.flare) * (1 - t ^ 1.75), KEEL, zb - t * (bowLen - s.rake))
	end
	-- a point on the side at height y; t = 0 is the start of the bow, t < 0 is not used
	local function edge(t: number, y: number): Vector3
		local a, b = low(t), top(t)
		return a:Lerp(b, (y - a.Y) / (b.Y - a.Y))
	end
	local wood = if s.deckMat == PLANKS and s.color ~= NAVY then PLANKS else PLASTIC
	local skin: Opt = { mat = wood, name = "Hull" }
	-- straight run aft
	local a, b = top(0), low(0)
	local function aft(v: Vector3): Vector3
		return V(v.X, v.Y, stern)
	end
	panel(aft(b), b, aft(a), 0.3, s.color, skin)
	panel(mirror(aft(b)), mirror(b), mirror(aft(a)), 0.3, s.color, skin)
	if s.plainFloor then
		box(s.B * 2 - s.flare * 0.6, s.S - KEEL, 0.3, 0, (s.S + KEEL) / 2, stern, s.color, skin)
	else
		quad(aft(a), mirror(aft(a)), mirror(aft(b)), aft(b), 0.3, s.color, skin)
	end
	-- bow
	for i = 0, s.n - 1 do
		local t1, t2 = i / s.n, (i + 1) / s.n
		quad(top(t1), top(t2), low(t2), low(t1), 0.3, s.color, skin)
		quad(mirror(top(t1)), mirror(top(t2)), mirror(low(t2)), mirror(low(t1)), 0.3, s.color, skin)
	end
	local function trim(y: number?, color: Color3, h: number, w: number, o: Opt?, out: number)
		local prev = aft(if y then edge(0, y) else a)
		for i = 0, s.n do
			local t = i / s.n
			local p = if y then edge(t, y) else top(t)
			local shift = V(if t < 1 then out else 0, 0, if t == 1 then -out else 0)
			local q = p + shift
			local from = prev + (if i == 0 then V(out, 0, 0) else V(0, 0, 0))
			beam(from, q, h, w, color, o)
			beam(mirror(from), mirror(q), h, w, color, o)
			prev = q
		end
	end
	if s.cap then
		trim(nil, s.cap, 0.3, 0.55, { mat = if s.cap == GOLD then METAL else PLASTIC }, 0)
	end
	if s.stripe then
		trim(s.S * 0.62, s.stripe, math.clamp(s.S * 0.09, 0.2, 0.5), 0.3 + s.L * 0.008, nil, 0.1)
	end
	if s.glow then
		trim(0.4, s.glow, 0.5, 0.8, { mat = NEON, name = "Glow" }, 0.2)
	end
	-- deck, inset inside the skin
	local thick = if s.plainFloor then 0.3 else 0.6
	local line: Outline = { { stern - 0.1, edge(0, s.deck - thick).X - 0.05 } }
	for i = 0, s.n do
		local p = edge(i / s.n, s.deck - thick)
		table.insert(line, { p.Z + 0.5 * i / s.n, math.max(0, p.X - 0.05 - (if i > 0 then s.L * 0.003 else 0)) })
	end
	slab(line, s.deck, thick, s.deckColor, { mat = s.deckMat, solid = true })
	return { L = s.L, B = s.B, zb = zb, stern = stern, deck = s.deck, line = line, S = s.S, edge = edge }
end

-- ================================================================ superstructure
type HouseSpec = {
	aft: number, fore: number, w: number, y: number, h: number, rake: number,
	over: number?, -- roof beyond the back wall
	visor: number?, side: number?, fins: number?, small: boolean?, lit: Color3?,
}
-- One storey: white skirt, dark wraparound glass with a raked front, white roof that is the next deck. Returns roof top y.
local function house(h: HouseSpec): number
	local rt = math.clamp(h.h * 0.13, 0.4, 0.8)
	local c = h.w * 0.55 -- depth of the front corners
	local nose = 0.55
	local skirtTop = h.y + h.h * 0.3
	local roofY = h.y + h.h
	local under = roofY - rt
	local w, r, side = h.w, h.rake, h.side or 0.5
	slab({ { h.aft, w - 0.12 }, { h.fore + r + c, w - 0.12 }, { h.fore + r, w * nose } }, under, under - h.y, GLASS, { solid = true, shiny = 0.12 })
	slab({ { h.aft + 0.05, w }, { h.fore + c, w }, { h.fore, w * nose + 0.1 } }, skirtTop, skirtTop - h.y, WHITE, { solid = true })
	-- windscreen
	local a, b = V(w - 0.15, skirtTop, h.fore + c), V(w - 0.15, under, h.fore + r + c)
	local d, e = V(w * nose, skirtTop, h.fore + 0.12), V(w * nose, under, h.fore + r)
	panel(mirror(d), d, mirror(e), 0.25, GLASS, { shiny = 0.2 })
	if not h.small then
		quad(a, d, e, b, 0.25, GLASS, { shiny = 0.2 })
		quad(mirror(a), mirror(d), mirror(e), mirror(b), 0.25, GLASS, { shiny = 0.2 })
	end
	-- roof
	local over, visor = h.over or 0, h.visor or 0.6
	slab({ { h.aft + over, w + side }, { h.fore + r + c - visor, w + side }, { h.fore + r - visor, w * nose + side * 0.6 } }, roofY, rt, WHITE, { solid = true })
	-- raked white fins across the glass
	local n = h.fins or 0
	for i = 1, n do
		local z = h.aft - (h.aft - h.fore - r - c) * (i - 0.7) / n
		for _, s in { 1, -1 } do
			beam(V(s * w, skirtTop - 0.1, z - h.h * 0.32), V(s * w, under + 0.1, z + 0.1), 0.9, 0.24, WHITE)
		end
	end
	if h.lit then -- warm strip under the roof edge
		pair(0.12, 0.18, h.aft + over - (h.fore + r + c), w + side + 0.02, under + 0.12, (h.aft + over + h.fore + r + c) / 2, h.lit, { mat = NEON, name = "Lamp" })
	end
	return roofY
end

-- glass balustrade with a gold rail: both sides and, if asked, across the back
local function balustrade(z0: number, z1: number, w: number, y: number, back: boolean?)
	pair(0.12, 1.5, z0 - z1, w, y + 0.75, (z0 + z1) / 2, rgb(190, 225, 245), { clear = 0.55 })
	pair(0.25, 0.2, z0 - z1, w, y + 1.6, (z0 + z1) / 2, GOLD, { mat = METAL })
	if back then
		box(w * 2, 1.5, 0.12, 0, y + 0.75, z0, rgb(190, 225, 245), { clear = 0.55 })
		box(w * 2 + 0.25, 0.2, 0.25, 0, y + 1.6, z0, GOLD, { mat = METAL })
	end
end

-- ================================================================ fittings
local function console(y: number, z: number, w: number)
	box(w, 2.6, 1, 0, y + 1.3, z - 2.1, WHITE)
	cbox(V(w * 0.9, 0.15, 1.1), CFrame.new(0, y + 2.75, z - 1.95) * CFrame.Angles(math.rad(25), 0, 0), DEEP)
	cbox(V(0.18, 1.5, 1.5), CFrame.new(0, y + 2.5, z - 1.4) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(20)), GOLD, { shape = Enum.PartType.Cylinder, mat = METAL })
end
local function outboard(x: number, y: number, z: number, k: number, color: Color3)
	box(1.1 * k, 1.5 * k, 1.5 * k, x, y + 0.9 * k, z + 0.7 * k, color)
	box(1.16 * k, 0.25 * k, 1.56 * k, x, y + 0.75 * k, z + 0.7 * k, GOLD)
	box(0.5 * k, 2.2 * k, 0.7 * k, x, y - 0.8 * k, z + 0.6 * k, GREY)
end
local function pennant(y: number, z: number, h: number, k: number)
	rod(V(0, y, z), V(0, y + h, z), 0.18, GOLD, { mat = METAL })
	wedge(V(0.1, 1.5 * k, 2.6 * k), CFrame.fromMatrix(V(0, y + h - 0.75 * k, z + 1.3 * k), V(1, 0, 0), V(0, -1, 0), V(0, 0, -1)), NAVY)
end
local function lounger(x: number, y: number, z: number, color: Color3)
	box(1.7, 0.5, 3.4, x, y + 0.45, z, WHITE)
	cbox(V(1.7, 0.35, 1.8), CFrame.new(x, y + 1.1, z + 1.7) * CFrame.Angles(math.rad(-40), 0, 0), color)
end
local function sofa(w: number, y: number, z: number)
	box(w, 0.9, 1.8, 0, y + 0.45, z, CREAM)
	box(w, 1.2, 0.5, 0, y + 1.3, z + 0.85, NAVY)
end
local function parasol(x: number, y: number, z: number, color: Color3)
	rod(V(x, y, z), V(x, y + 4.6, z), 0.2, WHITE)
	disc(5, 0.35, x, y + 4.6, z, color)
	disc(2.6, 0.35, x, y + 4.95, z, WHITE)
end
-- swept arch carrying a radar bar and satellite domes
local function arch(w: number, y: number, z: number, h: number, domes: number)
	for _, s in { 1, -1 } do
		beam(V(s * w, y - 0.1, z - h * 0.55), V(s * w * 0.86, y + h, z + h * 0.35), 1.5, 0.4, WHITE)
	end
	box(w * 1.72 + 0.6, 0.45, 2, 0, y + h, z + h * 0.35, WHITE)
	local top, tz = y + h + 0.22, z + h * 0.35
	box(0.3, 1.2, 0.3, 0, top + 0.6, tz, GREY)
	box(math.min(5, w * 0.9), 0.35, 0.5, 0, top + 1.3, tz, NAVY, { spin = 2 })
	for i = 1, domes do
		local s = if i % 2 == 1 then 1 else -1
		ball(1.7, s * w * 0.62, top + 0.7, tz, WHITE)
	end
end
local function mast(y: number, z: number, h: number, k: number)
	beam(V(0, y - 0.2, z - h * 0.12), V(0, y + h, z + h * 0.2), 1.6 * k, 0.6 * k, WHITE)
	box(6 * k, 0.35, 0.9 * k, 0, y + h * 0.55, z + h * 0.08, WHITE)
	box(4.4 * k, 0.4, 0.5, 0, y + h * 0.55 + 0.8, z + h * 0.08 - 0.9 * k, NAVY, { spin = 2.4 })
	ball(2 * k, 2.3 * k, y + h * 0.55 + 1.1 * k, z + h * 0.08, WHITE)
	ball(2 * k, -2.3 * k, y + h * 0.55 + 1.1 * k, z + h * 0.08, WHITE)
	ball(0.6, 0, y + h + 0.3, z + h * 0.2, CORAL, { mat = NEON, name = "Beacon" })
end
local function tub(x: number, y: number, z: number, d: number)
	disc(d, 1.1, x, y + 0.55, z, WHITE)
	disc(d - 0.9, 0.2, x, y + 1.12, z, AQUA, { mat = NEON, name = "Pool" })
end
local function pool(w: number, len: number, y: number, z: number)
	box(w + 1.6, 0.7, len + 1.6, 0, y + 0.35, z, WHITE, { solid = true })
	box(w, 0.2, len, 0, y + 0.68, z, AQUA, { mat = NEON, name = "Pool" })
	for _, s in { 0.35, -0.35 } do
		rod(V(s + w * 0.3, y + 0.4, z + len / 2 + 0.4), V(s + w * 0.3, y + 2, z + len / 2 + 0.4), 0.16, GOLD, { mat = METAL })
	end
end
local function helipad(x: number, y: number, z: number, d: number)
	disc(d, 0.4, x, y + 0.2, z, NAVY, { solid = true })
	disc(d - 1, 0.42, x, y + 0.22, z, GOLD)
	disc(d - 1.8, 0.44, x, y + 0.24, z, NAVY)
	local k = d / 12
	for _, s in { 1, -1 } do
		box(0.9 * k, 0.1, 5 * k, x + s * 1.6 * k, y + 0.48, z, WHITE)
	end
	box(2.6 * k, 0.1, 0.9 * k, x, y + 0.48, z, WHITE)
end
local function helicopter(x: number, y: number, z: number, k: number, color: Color3)
	local cy = y + 2.3 * k
	ball(3.6 * k, x, cy, z - 0.9 * k, GLASS, { shiny = 0.25 })
	rod(V(x, cy + 0.1 * k, z - 1 * k), V(x, cy + 0.1 * k, z + 2.2 * k), 3.4 * k, color)
	beam(V(x, cy + 0.5 * k, z + 2 * k), V(x, cy + 1 * k, z + 7 * k), 0.9 * k, 0.8 * k, color)
	box(0.3 * k, 2.4 * k, 1.3 * k, x, cy + 1.7 * k, z + 6.8 * k, GOLD)
	for _, s in { 1, -1 } do
		rod(V(x + s * 1.4 * k, y + 0.2 * k, z - 2.6 * k), V(x + s * 1.4 * k, y + 0.2 * k, z + 2.6 * k), 0.3 * k, GREY)
		beam(V(x + s * 0.9 * k, cy - 1 * k, z), V(x + s * 1.4 * k, y + 0.3 * k, z), 0.25 * k, 0.6 * k, GREY)
	end
	rod(V(x, cy + 1.6 * k, z), V(x, cy + 2.4 * k, z), 0.6 * k, GREY)
	box(11 * k, 0.15, 0.6 * k, x, cy + 2.45 * k, z, DEEP, { spin = 5, name = "Rotor" })
	box(0.6 * k, 0.15, 11 * k, x, cy + 2.46 * k, z, DEEP, { spin = 5, name = "Rotor" })
end
local function slide(points: { Vector3 }, w: number, color: Color3, wall: Color3)
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local cf = along(a, b)
		local len = (b - a).Magnitude + w * 0.22
		cbox(V(len, 0.3, w), cf, color, { mat = NEON, name = "Slide" })
		cbox(V(len, 1, 0.3), cf * CFrame.new(0, 0.45, w / 2), wall)
		cbox(V(len, 1, 0.3), cf * CFrame.new(0, 0.45, -w / 2), wall)
	end
end
local function jet(x: number, y: number, z: number, d: number, len: number)
	rod(V(x, y, z - len / 2), V(x, y, z + len / 2), d, WHITE)
	rod(V(x, y, z - len / 2 - 0.5), V(x, y, z - len / 2 + 0.7), d * 1.12, GOLD, { mat = METAL })
	rod(V(x, y, z - len / 2 - 0.6), V(x, y, z - len / 2), d * 0.8, DEEP)
	rod(V(x, y, z + len / 2), V(x, y, z + len / 2 + 0.3), d * 0.8, CYAN, { mat = NEON, name = "Jet" })
	rod(V(x, y, z + len / 2 + 0.2), V(x, y, z + len / 2 + d * 0.9), d * 0.5, CYAN, { mat = NEON, clear = 0.35, name = "Jet" })
end
local function submarine(x: number, y: number, z: number, k: number)
	local yel = rgb(255, 206, 40)
	rod(V(x, y, z - 2.6 * k), V(x, y, z + 2.4 * k), 3 * k, yel)
	ball(3 * k, x, y, z - 2.6 * k, AQUA, { shiny = 0.2 })
	ball(3 * k, x, y, z + 2.4 * k, yel)
	rod(V(x, y + 1.2 * k, z), V(x, y + 2.4 * k, z), 1.7 * k, yel)
	rod(V(x, y + 2.2 * k, z + 0.3 * k), V(x, y + 3.6 * k, z + 0.3 * k), 0.3 * k, GREY)
	box(0.7 * k, 0.35 * k, 0.35 * k, x, y + 3.6 * k, z, GREY)
	box(4.2 * k, 0.25 * k, 1 * k, x, y, z + 3 * k, GOLD)
end
-- step at the stern, just above the water
local function platform(w: number, z: number, len: number, y: number)
	box(w * 2, 0.5, len, 0, y - 0.25, z + len / 2 - 0.1, TEAK, { mat = PLANKS, solid = true })
	box(w * 2 + 0.1, 0.25, 0.3, 0, y - 0.2, z + len - 0.05, GOLD, { mat = METAL })
end
-- dark window band let into the hull side
local function hullWindows(h: Hull, y: number, tall: number, z0: number, z1: number, split: number)
	local x = h.edge(0, y).X + 0.1
	local step = (z0 - z1) / split
	for i = 1, split do
		pair(0.2, tall, step - 0.8, x, y, z0 - step * (i - 0.5), PORT, { shiny = 0.15 })
	end
end
local function sunpad(z: number, y: number, w: number, len: number)
	box(w, 0.6, len, 0, y + 0.3, z, CREAM)
	box(w, 0.75, 0.9, 0, y + 0.55, z + len / 2 - 0.4, NAVY)
end

-- ================================================================ the eight tiers. Each returns the helm's standing point.
local tiers: { (number, number, number) -> Vector3 } = {}

-- Leaky rowboat -> patched and painted -> with a sail
tiers[1] = function(mk, L, B)
	hull({
		L = L, B = B, S = 1.7, rise = 0.9, rake = 1.2, flare = 0.6, bow = 0.55, n = 2, deck = 0.5,
		color = if mk == 1 then WOOD2 else WOOD, deckColor = WOOD, deckMat = PLANKS, cap = if mk >= 2 then NAVY else nil, plainFloor = true,
	})
	box(B * 1.75, 0.25, 1, 0, 1.35, L * 0.1, TEAK, { mat = PLANKS })
	if mk == 1 then -- leaks, a crooked patch and a bailing bucket
		cbox(V(1.9, 0.06, 2.6), CFrame.new(0.3, 0.55, L * 0.29) * CFrame.Angles(0, 0.4, 0), AQUA, { clear = 0.35 })
		cbox(V(0.15, 1.1, 1.9), CFrame.new(B - 0.02, 0.9, L * 0.26) * CFrame.Angles(math.rad(17), 0, math.rad(-11)), TEAK, { mat = PLANKS })
		cbox(V(0.15, 0.9, 1.5), CFrame.new(-B + 0.1, 0.8, L * 0.1) * CFrame.Angles(math.rad(-14), 0, math.rad(11)), TEAK, { mat = PLANKS })
		disc(1, 1, -1, 1, L * 0.36, GREY, { mat = METAL })
	else
		box(B * 1.6, 0.25, 1, 0, 1.35, L * 0.36, TEAK, { mat = PLANKS })
	end
	for _, s in { 1, -1 } do
		local a, b = V(s * 0.9, 2.3, 0), V(s * (B + 2.6), 0.35, L * 0.12)
		rod(a, b, 0.2, TEAK)
		cbox(V(1.6, 0.12, 0.65), along(a, b) * CFrame.new((b - a).Magnitude / 2 + 0.6, 0, 0), if mk == 1 then WOOD2 else NAVY)
	end
	if mk == 2 then -- lantern
		rod(V(0, 1.6, -L * 0.36), V(0, 4, -L * 0.36), 0.18, WOOD2)
		box(0.7, 0.8, 0.7, 0, 4.2, -L * 0.36, WARM, { mat = NEON, name = "Lamp" })
	elseif mk == 3 then
		local z = -L * 0.16
		rod(V(0, 0.5, z), V(0, 10.5, z), 0.3, WOOD2)
		rod(V(0, 2.9, z), V(0, 2.9, z + 5.2), 0.22, WOOD2)
		wedge(V(0.12, 6.9, 5), CFrame.fromMatrix(V(0, 6.5, z + 2.6), V(-1, 0, 0), UP, V(0, 0, -1)), WHITE)
		wedge(V(0.18, 2.3, 1.67), CFrame.fromMatrix(V(0, 8.8, z + 0.94), V(-1, 0, 0), UP, V(0, 0, -1)), NAVY)
		wedge(V(0.12, 5.4, 2.6), CFrame.new(0, 5.4, z - 1.5), GOLD)
	end
	return V(0, 0.5, L * 0.24)
end

-- Inflatable motor dinghy -> steering console -> patrol rig
tiers[2] = function(mk, L, B)
	local d = 1.7 + mk * 0.1
	local r = d / 2
	local b, y = B - r, 0.75
	local pts = { V(b, y, L / 2 - 0.8), V(b, y, -L * 0.14), V(b * 0.62, y + 0.3, -L * 0.36), V(0, y + 0.6, -L / 2 + r) }
	for i = 1, 3 do
		rod(pts[i], pts[i + 1], d, NAVY)
		rod(mirror(pts[i]), mirror(pts[i + 1]), d, NAVY)
	end
	for i = 2, 3 do
		ball(d, pts[i].X, pts[i].Y, pts[i].Z, NAVY)
		ball(d, -pts[i].X, pts[i].Y, pts[i].Z, NAVY)
	end
	ball(d, 0, pts[4].Y, pts[4].Z, WHITE)
	for _, s in { 1, -1 } do -- tail caps and white bands
		rod(V(s * b, y, L / 2 - 0.9), V(s * b, y, L / 2), d * 0.75, WHITE)
		rod(V(s * b, y, L * 0.2), V(s * b, y, L * 0.2 + 0.7), d * 1.06, if mk == 1 then WHITE else GOLD)
		rod(V(s * b, y, -L * 0.06), V(s * b, y, -L * 0.06 + 0.7), d * 1.06, if mk == 1 then WHITE else GOLD)
	end
	box(b * 2, 0.4, L * 0.6, 0, 0.45, L * 0.13, rgb(206, 212, 224), { solid = true })
	box(b * 1.35, 0.4, L * 0.2, 0, 0.45, -L * 0.26, rgb(206, 212, 224), { solid = true })
	box(b * 2, 1.6, 0.5, 0, 1, L / 2 - 1.4, WHITE)
	outboard(0, 1.1, L / 2 - 1.3, 0.9 + mk * 0.15, if mk == 1 then CORAL else WHITE)
	if mk == 1 then
		box(b * 2, 0.35, 1.2, 0, 1.4, L * 0.05, TEAK, { mat = PLANKS })
	else
		console(0.65, L * 0.12, 2)
		panel(V(-1.1, 3.2, L * 0.12 - 2.5), V(1.1, 3.2, L * 0.12 - 2.5), V(-1.1, 4.5, L * 0.12 - 2), 0.12, AQUA, { clear = 0.45 })
		box(2.4, 1, 1.2, 0, 1.15, L * 0.27, CREAM)
	end
	if mk == 3 then -- light bar, bow cushion, flag
		for _, s in { 1, -1 } do
			beam(V(s * (b - 0.5), 0.8, L * 0.33), V(s * (b - 0.9), 6.6, L * 0.27), 0.45, 0.45, WHITE)
			box(0.7, 0.5, 0.35, s * 0.9, 7, L * 0.25, WARM, { mat = NEON, name = "Lamp" })
		end
		box(b * 2 - 1.2, 0.4, 0.9, 0, 6.6, L * 0.27, WHITE)
		sunpad(-L * 0.24, 0.65, 2.7, 3)
		pennant(6.7, L * 0.29, 3, 0.8)
	end
	return V(0, 0.65, L * 0.12)
end

-- Speedboat: long bow, wraparound screen -> twin engines -> race wing
tiers[3] = function(mk, L, B)
	local deck = 2
	local h = hull({
		L = L, B = B, S = 2.4, rise = 0.7, rake = 4.5, flare = 1.2, bow = 0.62, n = 3, deck = deck,
		color = NAVY, deckColor = WHITE, cap = GOLD, stripe = if mk >= 2 then WHITE else nil,
	})
	-- racing stripes down the foredeck, cockpit floor
	pair(0.7, 0.08, L * 0.3, 0.75, deck + 0.04, -L * 0.22, if mk == 3 then GOLD else NAVY)
	box(B * 1.6, 0.1, L * 0.36, 0, deck + 0.05, L * 0.27, TEAK, { mat = PLANKS })
	-- screen
	local z, w = L * 0.03, B * 0.82
	local a, b = V(w, deck, z + 2.6), V(w * 0.94, deck + 1.9, z + 4)
	local c, e = V(w * 0.55, deck, z - 0.6), V(w * 0.5, deck + 1.9, z + 1.7)
	panel(mirror(c), c, mirror(e), 0.16, AQUA, { clear = 0.35, shiny = 0.2 })
	quad(a, c, e, b, 0.16, AQUA, { clear = 0.35, shiny = 0.2 })
	quad(mirror(a), mirror(c), mirror(e), mirror(b), 0.16, AQUA, { clear = 0.35, shiny = 0.2 })
	beam(mirror(e), e, 0.2, 0.25, GOLD, { mat = METAL })
	local hz = L * 0.27
	console(deck - 0.9, hz, 2.2)
	sofa(B * 1.5, deck, L * 0.38)
	if mk == 1 then
		outboard(0, 1.5, L / 2 - 0.2, 1.25, WHITE)
	else
		outboard(1.4, 1.6, L / 2 - 0.2, 1.25, WHITE)
		outboard(-1.4, 1.6, L / 2 - 0.2, 1.25, WHITE)
		sunpad(-L * 0.17, deck, B * 0.9, L * 0.15)
	end
	if mk == 3 then
		for _, s in { 1, -1 } do
			wedge(V(0.35, 4.2, 3.6), CFrame.new(s * (B - 0.5), deck + 2.1, L * 0.38), NAVY)
		end
		outboard(0, 1.6, L / 2 - 0.2, 1.25, WHITE)
		box(B * 2 + 0.6, 0.35, 2.2, 0, deck + 4.3, L * 0.43, WHITE)
		box(B * 2 + 0.7, 0.4, 0.4, 0, deck + 4.35, L * 0.43 + 1, GOLD)
		pair(0.2, 0.3, 4, h.edge(0, 1.2).X + 0.1, 1.05, L * 0.2, CYAN, { mat = NEON })
	end
	return V(0, deck, hz)
end

-- Cabin cruiser: one cosy cabin -> radar and rods -> flybridge
tiers[4] = function(mk, L, B)
	local deck = 2.9
	local h = hull({
		L = L, B = B, S = 3.6, rise = 1.4, rake = 3.6, flare = 1.1, bow = 0.5, n = 3, deck = deck,
		color = NAVY, deckColor = TEAK, deckMat = PLANKS, cap = WHITE, stripe = GOLD,
	})
	platform(B * 0.85, L / 2, 2.2, 0.9)
	local aft, fore = L * 0.18, -L * 0.24
	local roof = house({ aft = aft, fore = fore, w = B * 0.76, y = deck, h = 5.4, rake = 2.6, over = if mk == 1 then 1.2 else L * 0.16, fins = 2 })
	-- lit portholes
	for i = 0, mk do
		local p = h.edge(0, 1.1)
		for _, s in { 1, -1 } do
			rod(V(s * (p.X - 0.1), 1.1, L * 0.36 - i * 3.6), V(s * (p.X + 0.2), 1.1, L * 0.36 - i * 3.6), 1, WARM, { mat = NEON, name = "Lamp" })
		end
	end
	sofa(B * 1.4, deck, L * 0.42)
	pennant(h.S, L / 2 - 0.4, 4, 0.9)
	if mk >= 2 then
		for _, s in { 1, -1 } do
			rod(V(s * (B * 0.76), deck, aft + L * 0.14), V(s * (B * 0.76), roof - 0.4, aft + L * 0.14), 0.3, WHITE)
			rod(V(s * (B - 0.3), h.S, L * 0.4), V(s * (B + 1.2), h.S + 6, L * 0.52), 0.16, GOLD, { mat = METAL })
		end
		sunpad(-L * 0.29, deck, B * 0.75, 3)
	end
	if mk == 3 then
		balustrade(aft + L * 0.14, fore + 6, B * 0.76, roof, true)
		console(roof, L * 0.04, 3)
		sofa(B, roof, L * 0.2)
		arch(B * 0.72, roof, L * 0.16, 5.4, 2)
		return V(0, roof, L * 0.04)
	end
	arch(B * 0.7, roof, L * 0.04, 2.4, mk)
	console(deck, aft + 4, 2.4)
	return V(0, deck, aft + 4)
end

-- Sport yacht: low, long and fast -> flybridge -> hot tub and glow
tiers[5] = function(mk, L, B)
	local deck = 3.8
	local h = hull({
		L = L, B = B, S = 4.5, rise = 1.3, rake = 7.5, flare = 1.7, bow = 0.58, n = 4, deck = deck,
		color = NAVY, deckColor = TEAK, deckMat = PLANKS, cap = GOLD, stripe = WHITE, glow = if mk == 3 then CYAN else nil,
	})
	platform(B * 0.9, L / 2, 3.2, 1)
	hullWindows(h, 1.7, 0.9, L * 0.36, h.zb + 0.5, 2)
	local aft, fore = L * 0.2, -L * 0.24
	local roof = house({ aft = aft, fore = fore, w = B * 0.78, y = deck, h = 5.6, rake = 6, over = L * 0.13, fins = 2, visor = 0.2, lit = if mk >= 2 then WARM else nil })
	sunpad(-L * 0.295, deck, B * 0.72, 4.4)
	sofa(B * 1.4, deck, L * 0.43)
	-- swept side wings from the roof to the stern quarter
	for _, s in { 1, -1 } do
		quad(V(s * B * 0.84, roof - 0.3, L * 0.31), V(s * B * 0.84, roof - 0.3, L * 0.18), V(s * (B - 0.3), h.S, L * 0.3), V(s * (B - 0.3), h.S, L * 0.42), 0.35, WHITE)
	end
	if mk == 1 then
		arch(B * 0.68, roof, L * 0.12, 2.8, 2)
		console(roof, L * 0.05, 3)
		return V(0, roof, L * 0.05)
	end
	-- raised helm behind its own little screen
	balustrade(L * 0.32, -L * 0.02, B * 0.8, roof, true)
	panel(V(-B * 0.6, roof, -L * 0.05), V(B * 0.6, roof, -L * 0.05), V(-B * 0.6, roof + 1.9, -L * 0.02), 0.16, AQUA, { clear = 0.4 })
	console(roof, L * 0.06, 3.4)
	arch(B * 0.74, roof, L * 0.15, 6, 2)
	sofa(B, roof, L * 0.17)
	if mk == 3 then
		tub(0, roof, L * 0.27, 4.4)
		lounger(3, deck, L * 0.35, NAVY)
		lounger(-3, deck, L * 0.35, NAVY)
		pennant(h.S, L / 2 - 0.4, 5, 1.1)
	end
	return V(0, roof, L * 0.06)
end

-- Superyacht: two decks -> tender and sun terrace -> third deck
tiers[6] = function(mk, L, B)
	local deck = 5
	local h = hull({
		L = L, B = B, S = 5.8, rise = 1.8, rake = 7, flare = 1.9, bow = 0.5, n = 4, deck = deck,
		color = NAVY, deckColor = TEAK, deckMat = PLANKS, cap = GOLD, stripe = WHITE,
	})
	platform(B * 0.9, L / 2, 3.6, 1.2)
	hullWindows(h, 2.2, 1.1, L * 0.42, h.zb, 4)
	local r1 = house({ aft = L * 0.24, fore = -L * 0.24, w = B * 0.8, y = deck, h = 6, rake = 3.5, over = L * 0.13, fins = 3, lit = WARM })
	local r2 = house({ aft = L * 0.14, fore = -L * 0.16, w = B * 0.66, y = r1, h = 5.6, rake = 4.5, over = L * 0.1, fins = 2, lit = WARM })
	pair(0.5, r1 - deck, 0.9, B * 0.78, (deck + r1) / 2 - 0.3, L * 0.35, WHITE)
	balustrade(L * 0.36, L * 0.02, B * 0.83, r1, true)
	sofa(B * 1.3, deck, L * 0.44)
	sunpad(-L * 0.3, deck, B * 0.52, 5.4)
	tub(0, r1, L * 0.3, 4.6)
	if mk >= 2 then -- tender on its chocks, striped parasols
		rod(V(B * 0.41, deck + 0.75, -L * 0.33), V(B * 0.41, deck + 0.75, -L * 0.25), 1.5, CORAL)
		ball(1.5, B * 0.41, deck + 0.75, -L * 0.33, WHITE)
		parasol(B * 0.5, deck, L * 0.32, NAVY)
		parasol(-B * 0.5, deck, L * 0.32, NAVY)
		lounger(4, r1, L * 0.22, CORAL)
		lounger(-4, r1, L * 0.22, CORAL)
	end
	if mk == 3 then
		local r3 = house({ aft = L * 0.08, fore = -L * 0.08, w = B * 0.5, y = r2, h = 5, rake = 3, over = L * 0.05, small = true, fins = 1 })
		balustrade(L * 0.23, L * 0.06, B * 0.68, r2, true)
		mast(r3, L * 0.07, 7, 1)
		console(r3, 0, 3.4)
		pennant(h.S, L / 2 - 0.5, 6, 1.3)
		return V(0, r3, 0)
	end
	console(r2, 0, 3.4)
	mast(r2, L * 0.13, 6.5, 0.9)
	return V(0, r2, 0)
end

-- the shared body of the two giants
local function giant(L: number, B: number, deck: number, glow: Color3?): (Hull, number, number, number)
	local h = hull({
		L = L, B = B, S = deck + 0.8, rise = 2.2, rake = 9, flare = 2.3, bow = 0.44, n = 4, deck = deck,
		color = NAVY, deckColor = TEAK, deckMat = PLANKS, cap = GOLD, stripe = WHITE, glow = glow,
	})
	hullWindows(h, 2.5, 1.3, h.stern - 5, h.zb, 3)
	local r1 = house({ aft = L * 0.17, fore = -L * 0.2, w = B * 0.8, y = deck, h = 6.2, rake = 3.5, over = L * 0.09, fins = 3, lit = glow or WARM })
	local r2 = house({ aft = L * 0.11, fore = -L * 0.15, w = B * 0.68, y = r1, h = 5.8, rake = 4, over = L * 0.08, fins = 2, lit = glow or WARM })
	local r3 = house({ aft = L * 0.06, fore = -L * 0.09, w = B * 0.52, y = r2, h = 5.4, rake = 3.5, over = L * 0.06, fins = 1, small = true, lit = glow or WARM })
	pair(0.6, r1 - deck, 1.1, B * 0.78, (deck + r1) / 2 - 0.3, L * 0.24, WHITE)
	balustrade(L * 0.255, L * 0.06, B * 0.83, r1, true)
	return h, r1, r2, r3
end

-- Mega yacht: pool -> helipad -> helicopter
tiers[7] = function(mk, L, B)
	local deck = 6
	local _, r1, r2, r3 = giant(L, B, deck)
	platform(B * 0.9, L / 2, 4, 1.3)
	pool(B * 0.9, L * 0.11, deck, L * 0.37)
	lounger(B * 0.72, deck, L * 0.35, CORAL)
	lounger(-B * 0.72, deck, L * 0.35, CORAL)
	parasol(B * 0.74, deck, L * 0.42, CORAL)
	parasol(-B * 0.74, deck, L * 0.42, CORAL)
	tub(0, r1, L * 0.2, 5)
	mast(r3, L * 0.06, 7, 1.1)
	console(r3, -L * 0.01, 3.6)
	if mk == 1 then
		sunpad(-L * 0.29, deck, B * 0.9, 6)
	else
		helipad(0, deck, -L * 0.29, 12)
		balustrade(L * 0.185, L * 0.03, B * 0.7, r2, true)
	end
	if mk == 3 then
		helicopter(0, deck + 0.5, -L * 0.29, 0.95, CORAL)
		pennant(deck + 0.8, L / 2 - 0.5, 7, 1.5)
		-- jet skis on the swim platform
		for _, s in { 1, -1 } do
			wedge(V(1.4, 1.3, 3.4), CFrame.new(s * B * 0.55, 1.95, L / 2 + 2), if s == 1 then CORAL else AQUA)
		end
	end
	return V(0, r3, -L * 0.01)
end

-- Crazy yacht: slides, neon -> jets and submarine bay -> second slide, light show
tiers[8] = function(mk, L, B)
	local deck = 6.4
	local _, r1, r2, r3 = giant(L, B, deck, CYAN)
	local back = L / 2
	pool(B * 0.85, L * 0.1, deck, L * 0.36)
	helipad(0, deck, -L * 0.29, 13)
	helicopter(0, deck + 0.5, -L * 0.29, 0.95, PINK)
	mast(r3, L * 0.07, 8, 1.2)
	console(r3, -L * 0.01, 3.6)
	-- big slide: off the top deck, out over the side and down into the sea behind
	local s1 = { V(3.4, r3 + 0.4, L * 0.09), V(9.2, r3 - 2, L * 0.17), V(11, r2 - 3.2, L * 0.28), V(8.6, r1 - 2, L * 0.36), V(6.6, deck + 2.8, L * 0.44), V(6.2, 2.4, L * 0.54) }
	slide(s1, 2.6, PINK, WHITE)
	rod(V(10.8, deck, L * 0.27), V(10.8, r2 - 3.4, L * 0.27), 0.5, GOLD, { mat = METAL })
	if mk == 1 then
		platform(B * 0.9, back, 3.4, 1.3)
	else
		-- submarine bay: glowing door in the stern, two piers, the sub between them
		pair(B * 0.42, 0.5, 6, B * 0.66, 1.1, back + 2.9, TEAK, { mat = PLANKS, solid = true })
		box(9, 4.4, 0.3, 0, 2, back + 0.08, DEEP)
		box(10, 0.4, 0.5, 0, 4.3, back + 0.15, LIME, { mat = NEON, name = "Glow" })
		pair(0.4, 4.4, 0.5, 4.8, 2.1, back + 0.15, LIME, { mat = NEON, name = "Glow" })
		submarine(0, 0.9, back + 1.6, 0.85)
		for _, s in { 1, -1 } do -- twin turbines standing on the terrace
			jet(s * B * 0.5, r1 + 3, L * 0.245, 3.8, 8.5)
			box(0.7, 1.6, 3.4, s * B * 0.5, r1 + 0.6, L * 0.225, GOLD, { mat = METAL })
		end
	end
	if mk == 3 then
		local s2: { Vector3 } = {}
		for i, p in s1 do
			s2[i] = mirror(p)
		end
		slide(s2, 2.6, CYAN, WHITE)
		rod(V(-10.8, deck, L * 0.27), V(-10.8, r2 - 3.4, L * 0.27), 0.5, GOLD, { mat = METAL })
		-- light show
		ball(2.6, 0, r2 + 1.8, L * 0.13, rgb(225, 235, 255), { shiny = 0.4 })
		local colors = { PINK, CYAN, LIME, GOLD }
		for i, x in { -8, -3, 3, 8 } do
			local y0 = r1 + 0.3
			rod(V(x * 0.9, y0, -L * 0.13), V(x * 1.4, 38, -L * 0.13 - 7), 0.9, colors[i], { mat = NEON, clear = 0.72, name = "Show" })
		end
	end
	return V(0, r3, -L * 0.01)
end

-- ================================================================ public
local helms: { [number]: Vector3 } = {}
local function clampStage(stage: number): number
	return math.clamp(math.floor(tonumber(stage) or 1), 1, BoatBuilder.STAGES)
end

function BoatBuilder.build(stage: number): Model
	stage = clampStage(stage)
	model = Instance.new("Model")
	model.Name = "Boat"
	root = Instance.new("Part")
	root.Name = "Root"
	root.Size = V(1, 1, 1)
	root.CFrame = CFrame.new()
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.CastShadow = false
	root.Parent = model
	model.PrimaryPart = root
	local tier, mk = math.ceil(stage / 3), (stage - 1) % 3 + 1
	helms[stage] = tiers[tier](mk, LENGTH[stage], HALF[stage])
	model:SetAttribute("Stage", stage)
	return model
end

function BoatBuilder.name(stage: number): string
	stage = clampStage(stage)
	return `{Config.Regions[math.ceil(stage / 3)].boat} Mk {({ "I", "II", "III" })[(stage - 1) % 3 + 1]}`
end

-- helm: where the captain's HumanoidRootPart goes, relative to the root, facing the bow
function BoatBuilder.info(stage: number): { length: number, beam: number, helm: CFrame }
	stage = clampStage(stage)
	if not helms[stage] then
		BoatBuilder.build(stage):Destroy()
	end
	return { length = LENGTH[stage], beam = HALF[stage] * 2, helm = CFrame.new(helms[stage] + V(0, 3, 0)) }
end

return BoatBuilder
