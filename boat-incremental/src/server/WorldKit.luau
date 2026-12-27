--!strict
-- Building blocks for World: a part factory, seeded randomness, and the region props.
local Kit = {}

export type Opt = { t: number?, nc: boolean?, shape: string?, name: string?, shadow: boolean?, refl: number? }
export type Rng = { f: (number, number) -> number, i: (number, number) -> number, chance: (number) -> boolean }

local M = Enum.Material
local V, C = Vector3.new, CFrame.new
Kit.UP = CFrame.Angles(0, 0, math.pi / 2) -- stands a cylinder upright
Kit.count = 0

local into: Instance? = nil
function Kit.into(parent: Instance)
	into = parent
end

-- Own generator so the scenery is identical on every server and in headless tests.
function Kit.rng(seed: number): Rng
	local s = (seed * 7919 + 12345) % 2147483647
	local function nxt(): number
		s = (s * 48271) % 2147483647
		return s / 2147483647
	end
	for _ = 1, 4 do
		nxt()
	end
	return {
		f = function(a: number, b: number): number
			return a + (b - a) * nxt()
		end,
		i = function(a: number, b: number): number
			return math.min(b, a + math.floor(nxt() * (b - a + 1)))
		end,
		chance = function(p: number): boolean
			return nxt() < p
		end,
	}
end

function Kit.rgb(t: { number }, k: number?): Color3
	local m = k or 1
	return Color3.fromRGB(math.clamp(t[1] * m, 0, 255), math.clamp(t[2] * m, 0, 255), math.clamp(t[3] * m, 0, 255))
end
function Kit.shade(c: Color3, k: number): Color3
	return Color3.new(math.min(1, c.R * k), math.min(1, c.G * k), math.min(1, c.B * k))
end

function Kit.part(size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?, o: Opt?): BasePart
	local opt: Opt = o or {}
	local p: BasePart
	if opt.shape == "wedge" then
		p = Instance.new("WedgePart")
	else
		local q = Instance.new("Part")
		if opt.shape == "cyl" then
			q.Shape = Enum.PartType.Cylinder
		elseif opt.shape == "ball" then
			q.Shape = Enum.PartType.Ball
		end
		p = q
	end
	p.Name = opt.name or "P"
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat or M.SmoothPlastic
	p.CanTouch = false
	if opt.nc then
		p.CanCollide = false
		p.CanQuery = false
	end
	if opt.t then
		p.Transparency = opt.t
	end
	if opt.refl then
		p.Reflectance = opt.refl
	end
	local big = size.X * size.Y * size.Z > 220 and mat ~= M.Neon and not opt.t
	p.CastShadow = if opt.shadow ~= nil then opt.shadow else big
	p.Parent = into
	Kit.count += 1
	return p
end
local part = Kit.part

-- Upright cylinder whose base sits at cf.
function Kit.cyl(h: number, d: number, cf: CFrame, color: Color3, mat: Enum.Material?, o: Opt?): BasePart
	local opt: Opt = table.clone(o or {} :: Opt)
	opt.shape = "cyl"
	return part(V(h, d, d), cf * C(0, h / 2, 0) * Kit.UP, color, mat, opt)
end
function Kit.ball(d: number, cf: CFrame, color: Color3, mat: Enum.Material?, o: Opt?): BasePart
	local opt: Opt = table.clone(o or {} :: Opt)
	opt.shape = "ball"
	return part(V(d, d, d), cf, color, mat, opt)
end
local cyl, ball = Kit.cyl, Kit.ball

function Kit.light(p: BasePart, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color, l.Range, l.Brightness, l.Shadows = color, range, brightness, false
	l.Parent = p
end

-- Hollow rectangle lying flat, outer size w (x) by d (z), strip width t.
function Kit.frame(cf: CFrame, w: number, d: number, t: number, h: number, color: Color3, mat: Enum.Material?)
	for _, s in { -1, 1 } do
		part(V(t, h, d), cf * C(s * (w - t) / 2, h / 2, 0), color, mat)
		part(V(w - 2 * t, h, t), cf * C(0, h / 2, s * (d - t) / 2), color, mat)
	end
end

-- ================================================================ props. Base of each at cf, s = scale
local NC: Opt = { nc = true }
local BLACK, WHITE = Color3.fromRGB(35, 36, 48), Color3.fromRGB(245, 245, 250)
local WOOD, IRON = Color3.fromRGB(150, 96, 52), Color3.fromRGB(70, 76, 92)
Kit.WOOD, Kit.IRON, Kit.BLACK, Kit.WHITE = WOOD, IRON, BLACK, WHITE
local function yaw(a: number): CFrame
	return CFrame.Angles(0, a, 0)
end
Kit.yaw = yaw

function Kit.crate(cf: CFrame, s: number, color: Color3)
	part(V(s, s, s), cf * C(0, s / 2, 0), color, M.WoodPlanks)
	part(V(s * 1.06, s * 0.2, s * 1.06), cf * C(0, s * 0.8, 0), Kit.shade(color, 0.65), M.Wood, NC)
end

function Kit.barrel(cf: CFrame, s: number, color: Color3)
	cyl(4 * s, 3 * s, cf, color, M.Metal)
	cyl(0.4 * s, 3.25 * s, cf * C(0, 0.9 * s, 0), Kit.shade(color, 0.55), M.Metal, NC)
	cyl(0.4 * s, 3.25 * s, cf * C(0, 2.7 * s, 0), Kit.shade(color, 0.55), M.Metal, NC)
end

function Kit.mushroom(cf: CFrame, s: number, r: Rng)
	local caps = { { 255, 105, 205 }, { 120, 225, 255 }, { 175, 120, 255 }, { 255, 165, 90 } }
	local c = Kit.rgb(caps[r.i(1, 4)])
	local h = r.f(5, 10) * s
	cyl(h, 1.7 * s, cf, Color3.fromRGB(245, 228, 215))
	local top = cf * C(0, h, 0) * CFrame.Angles(r.f(-0.12, 0.12), 0, r.f(-0.12, 0.12))
	cyl(0.6 * s, 6.4 * s, top * C(0, -0.4 * s, 0), Kit.shade(c, 1.25), M.Neon, NC)
	cyl(1.4 * s, 7.4 * s, top, c, nil, NC)
	cyl(1.2 * s, 5.4 * s, top * C(0, 1.4 * s, 0), c, nil, NC)
	cyl(0.7 * s, 3 * s, top * C(0, 2.6 * s, 0), Kit.shade(c, 1.12), nil, NC)
	for i = 0, 1 do
		cyl(0.35 * s, 1.3 * s, top * yaw(i * 2.6 + h) * C(2.9 * s, 1.3 * s, 0), WHITE, M.Neon, NC)
	end
end

function Kit.cactus(cf: CFrame, s: number, r: Rng)
	local g = Kit.rgb({ 84, 160, 86 }, r.f(0.85, 1.15))
	local h = r.f(8, 13) * s
	cyl(h, 2.4 * s, cf, g)
	ball(2.4 * s, cf * C(0, h, 0), g)
	for _, sd in { -1, 1 } do
		local y = h * r.f(0.35, 0.6)
		part(V(2.6 * s, 1.4 * s, 1.4 * s), cf * C(sd * 1.9 * s, y, 0), g, nil, NC)
		cyl(r.f(2.5, 4) * s, 1.6 * s, cf * C(sd * 3 * s, y - 0.6 * s, 0), g, nil, NC)
	end
	ball(1.3 * s, cf * C(0, h + 1.2 * s, 0), Color3.fromRGB(255, 110, 160), nil, NC)
end

function Kit.coral(cf: CFrame, s: number, r: Rng)
	local cs = { { 255, 110, 130 }, { 255, 170, 80 }, { 190, 110, 240 }, { 255, 215, 90 } }
	local c = Kit.rgb(cs[r.i(1, 4)])
	if r.chance(0.5) then -- branching
		for i = 0, 2 do
			local a = i * 2.09 + r.f(0, 1)
			local h = r.f(4, 8) * s
			local b = cf * yaw(a) * CFrame.Angles(0, 0, r.f(0.15, 0.5))
			cyl(h, 1.4 * s, b, c, nil, NC)
			ball(2 * s, b * C(0, h, 0), Kit.shade(c, 1.2), nil, NC)
		end
	else -- tube sponges
		for i = 0, 2 do
			local h = r.f(3, 8) * s
			local b = cf * yaw(i * 2.09) * C(1.5 * s, 0, 0)
			cyl(h, 2.3 * s, b, c)
			cyl(0.2, 1.5 * s, b * C(0, h, 0), Kit.shade(c, 0.4), nil, NC)
		end
	end
end

function Kit.ice(cf: CFrame, s: number, r: Rng)
	local c = Kit.rgb({ 190, 232, 255 }, r.f(0.9, 1.05))
	local w, h = r.f(5, 8) * s, r.f(7, 14) * s
	part(V(w, h, w * 0.7), cf * yaw(r.f(0, 6)) * C(0, h * 0.35, 0) * CFrame.Angles(r.f(-0.2, 0.2), 0, r.f(-0.25, 0.25)), c, M.Glacier)
	part(V(w * 0.7, h * 0.8, w * 0.6), cf * yaw(r.f(0, 6)) * C(w * 0.6, h * 0.2, 0) * CFrame.Angles(0, 0, r.f(-0.4, 0.1)), Kit.shade(c, 0.88), M.Glacier)
	part(V(w * 0.55, h * 0.6, w * 0.55), cf * yaw(r.f(0, 6)) * C(-w * 0.5, h * 0.2, 0) * CFrame.Angles(r.f(-0.3, 0.3), 0.6, 0.3), Color3.fromRGB(130, 235, 255), M.Glass, { nc = true, t = 0.3 })
end

function Kit.lantern(cf: CFrame, s: number, _r: Rng) -- stone garden lantern
	local g = Color3.fromRGB(165, 160, 158)
	cyl(0.8 * s, 3.4 * s, cf, g, M.Slate)
	cyl(3.2 * s, 1.3 * s, cf * C(0, 0.8 * s, 0), g, M.Slate)
	part(V(2.2 * s, 2 * s, 2.2 * s), cf * C(0, 5 * s, 0), Color3.fromRGB(255, 205, 120), M.Neon, NC)
	part(V(4 * s, 0.7 * s, 4 * s), cf * C(0, 6.3 * s, 0), Color3.fromRGB(178, 48, 44), nil, NC)
	part(V(2.4 * s, 0.7 * s, 2.4 * s), cf * C(0, 6.95 * s, 0), Color3.fromRGB(150, 38, 38), nil, NC)
end

function Kit.blossom(cf: CFrame, s: number, r: Rng)
	local bark = Color3.fromRGB(98, 62, 54)
	local h = r.f(7, 10) * s
	local lean = cf * CFrame.Angles(0, r.f(0, 6), r.f(-0.15, 0.15))
	cyl(h, 1.8 * s, lean, bark, M.Wood)
	for i = 0, 4 do
		local b = lean * C(0, h * 0.95, 0) * yaw(i * 1.257 + 0.4)
		local d = r.f(4.5, 6.5) * s
		ball(d, b * C(3 * s, r.f(-0.5, 1.5) * s, 0), Kit.rgb({ 255, 165, 200 }, r.f(0.88, 1.08)), M.Grass, NC)
	end
	ball(6.5 * s, lean * C(0, h + 2.2 * s, 0), Color3.fromRGB(255, 192, 218), M.Grass, NC)
end

function Kit.redArch(cf: CFrame, w: number, h: number) -- spans cf's X axis
	local red, dark = Color3.fromRGB(214, 58, 48), Color3.fromRGB(56, 40, 48)
	for _, sd in { -1, 1 } do
		cyl(h, 1.6, cf * C(sd * w / 2, 0, 0), red)
		cyl(1.4, 2.2, cf * C(sd * w / 2, 0, 0), dark)
	end
	part(V(w + 3, 1.2, 1.2), cf * C(0, h * 0.8, 0), red, nil, NC)
	part(V(w + 6, 1.3, 1.9), cf * C(0, h, 0), red, nil, NC)
	part(V(w + 7.5, 0.7, 2.5), cf * C(0, h + 0.95, 0), dark, nil, NC)
end

function Kit.lava(cf: CFrame, s: number, r: Rng)
	local c = Kit.rgb({ 70, 46, 48 }, r.f(0.8, 1.2))
	local h = r.f(5, 11) * s
	local a = cf * yaw(r.f(0, 6))
	part(V(5 * s, h, 4.4 * s), a * C(0, h * 0.4, 0) * CFrame.Angles(0.12, 0, 0.14), c, M.Basalt)
	part(V(4 * s, h * 0.65, 4 * s), a * C(3 * s, h * 0.22, 0.8 * s) * CFrame.Angles(0, 0.5, -0.2), Kit.shade(c, 0.8), M.Basalt)
	part(V(5.2 * s, 0.5 * s, 4.6 * s), a * C(0, h * 0.42, 0) * CFrame.Angles(0.35, 0, 0.5), Color3.fromRGB(255, 120, 30), M.Neon, NC)
	part(V(0.5 * s, h * 0.6, 4.6 * s), a * C(0.6 * s, h * 0.5, 0) * CFrame.Angles(0.12, 0, 0.3), Color3.fromRGB(255, 170, 50), M.Neon, NC)
	cyl(0.25, 9 * s, a, Color3.fromRGB(255, 100, 25), M.Neon, NC)
end

function Kit.candy(cf: CFrame, s: number, r: Rng)
	if r.chance(0.55) then -- cane
		local a = cf * yaw(r.f(-0.7, 0.7))
		local c = Kit.rgb(if r.chance(0.5) then { 240, 50, 80 } else { 70, 200, 170 })
		for i = 0, 5 do
			cyl(1.9 * s, 1.6 * s, a * C(0, i * 1.9 * s, 0), if i % 2 == 0 then WHITE else c)
		end
		for i = 1, 4 do -- hook
			local t = i * 0.72
			part(V(1.55 * s, 1.75 * s, 1.55 * s), a * C((1 - math.cos(t)) * 2 * s, (11.2 + math.sin(t) * 2) * s, 0) * CFrame.Angles(0, 0, -t), if i % 2 == 0 then WHITE else c, nil, NC)
		end
	else -- lollipop, facing the canal
		local c = Kit.rgb(({ { 120, 210, 255 }, { 255, 215, 90 }, { 190, 120, 255 } })[r.i(1, 3)])
		local h, d = r.f(7, 10) * s, r.f(6, 8) * s
		cyl(h, 0.8 * s, cf, WHITE)
		for i = 0, 3 do
			part(V((1.3 + i * 0.16) * s, d * (1 - i * 0.25), d * (1 - i * 0.25)), cf * C(0, h + d * 0.4, 0), if i % 2 == 0 then c else WHITE, nil, { nc = true, shape = "cyl" })
		end
	end
end

function Kit.grave(cf: CFrame, s: number, r: Rng)
	local g = Kit.rgb({ 126, 128, 148 }, r.f(0.75, 1.1))
	local a = cf * yaw(math.pi / 2 + r.f(-0.3, 0.3)) * CFrame.Angles(r.f(-0.12, 0.12), 0, r.f(-0.1, 0.1))
	part(V(3.4 * s, 4 * s, 1 * s), a * C(0, 1.8 * s, 0), g, M.Slate)
	part(V(1 * s, 3.4 * s, 3.4 * s), a * C(0, 3.8 * s, 0) * yaw(math.pi / 2), g, M.Slate, { shape = "cyl" })
	part(V(0.4 * s, 2 * s, 1.15 * s), a * C(0, 3.3 * s, 0), Color3.fromRGB(90, 255, 160), M.Neon, NC)
	part(V(1.4 * s, 0.4 * s, 1.15 * s), a * C(0, 3.6 * s, 0), Color3.fromRGB(90, 255, 160), M.Neon, NC)
end

function Kit.ghostLamp(cf: CFrame, s: number, _r: Rng)
	cyl(9 * s, 0.8 * s, cf, BLACK, M.Metal)
	part(V(3 * s, 0.5 * s, 0.5 * s), cf * C(1.2 * s, 8.8 * s, 0), BLACK, M.Metal, NC)
	ball(2 * s, cf * C(2.4 * s, 7.2 * s, 0), Color3.fromRGB(110, 255, 175), M.Neon, NC)
	part(V(2 * s, 0.4 * s, 2 * s), cf * C(2.4 * s, 8.3 * s, 0), BLACK, M.Metal, NC)
end

function Kit.deadTree(cf: CFrame, s: number, r: Rng)
	local c = Color3.fromRGB(62, 50, 66)
	local h = r.f(9, 13) * s
	cyl(h, 1.7 * s, cf, c, M.Wood)
	for i = 0, 3 do
		cyl(r.f(4, 6) * s, 0.8 * s, cf * C(0, h * (0.5 + i * 0.15), 0) * yaw(i * 2.2 + r.f(0, 1)) * CFrame.Angles(0, 0, r.f(0.7, 1.1)), c, M.Wood, NC)
	end
end

local PROPS: { { (CFrame, number, Rng) -> () } } = { -- by region index
	{ Kit.mushroom }, { Kit.cactus }, { Kit.coral }, { Kit.ice }, { Kit.blossom, Kit.lantern },
	{ Kit.lava }, { Kit.candy }, { Kit.grave, Kit.ghostLamp, Kit.deadTree },
}
function Kit.prop(region: number, cf: CFrame, s: number, r: Rng)
	local list = PROPS[region]
	list[r.i(1, #list)](cf, s, r)
end

-- Upright anchor emblem facing +X, about 12 tall.
function Kit.anchor(cf: CFrame, s: number, color: Color3, mat: Enum.Material?)
	part(V(0.8, 11 * s, 1.5 * s), cf, color, mat, NC)
	part(V(0.8, 1.4 * s, 6 * s), cf * C(0, 3.2 * s, 0), color, mat, NC)
	part(V(0.8, 3.6 * s, 3.6 * s), cf * C(0, 6.4 * s, 0), color, mat, { nc = true, shape = "cyl" })
	part(V(0.9, 1.7 * s, 1.7 * s), cf * C(0, 6.4 * s, 0), BLACK, nil, { nc = true, shape = "cyl" })
	for _, sd in { -1, 1 } do
		part(V(0.8, 1.6 * s, 5 * s), cf * C(0, -4.6 * s, sd * 2.2 * s) * CFrame.Angles(-sd * 0.45, 0, 0), color, mat, NC)
		part(V(0.8, 2.6 * s, 1.5 * s), cf * C(0, -2.7 * s, sd * 4.6 * s), color, mat, NC)
	end
end

function Kit.torch(cf: CFrame, color: Color3)
	cyl(9, 1.3, cf, BLACK, M.Metal)
	cyl(1.4, 3.4, cf * C(0, 9, 0), IRON, M.Metal, NC)
	local f = ball(2.8, cf * C(0, 11, 0), color, M.Neon, NC)
	ball(1.7, cf * C(0.3, 12.7, 0), Kit.shade(color, 1.3), M.Neon, NC)
	Kit.light(f, color, 30, 1.4)
end

return Kit
