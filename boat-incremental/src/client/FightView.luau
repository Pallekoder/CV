--!strict
-- Guardian fights: the animated guardian, exact telegraphs for every hazard, tapping, and the fight screen.
-- Hits are decided by Core on the server; shapes drawn here use the same numbers.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Core = require(Shared:WaitForChild("Core")) :: any
local Layout = require(Shared:WaitForChild("Layout")) :: any
local Format = require(Shared:WaitForChild("Format")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any

local FightView = {}
local BOSS_X = -24 -- room-local; the back of the ring, so the whole floor stays free
local TAP_GAP = 1 / 8
local WAVE_H = 2.2 -- Core: a wave misses you above this height
local WAVE_SEGS = 48
local LIFT = 0.25 -- telegraphs lie on top of the ring's painted floor
local rgb, V, CF = Color3.fromRGB, Vector3.new, CFrame.new
local WHITE, BLACK, DANGER = Color3.new(1, 1, 1), Color3.new(0, 0, 0), rgb(255, 50, 50)
local PLASTIC, NEON = Enum.Material.SmoothPlastic, Enum.Material.Neon
local WOOD, METAL, ROCK, ICE, GLASS, SAND = Enum.Material.WoodPlanks, Enum.Material.Metal, Enum.Material.Slate, Enum.Material.Ice, Enum.Material.Glass, Enum.Material.Sandstone

local function part(parent: Instance?, size: Vector3, color: Color3, props: { [string]: any }?, class: string?): any
	local p = Ui.make(class or "Part", {
		Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false, Size = size, Color = color,
		Material = PLASTIC, TopSurface = Enum.SurfaceType.Smooth, BottomSurface = Enum.SurfaceType.Smooth,
	})
	for k, v in props or {} do
		p[k] = v
	end
	p.Parent = parent
	return p
end

-- ================================================================ rigs
-- A rig is a tree of joints; parts hang on joints. Guardians face -Z in their own space, feet at y = 0.
local Rig = {}
Rig.__index = Rig

local function newRig(folder: Instance): any
	return setmetatable({ folder = folder, order = {}, rest = {}, parent = {}, pose = {}, world = {}, parts = {}, t = 0 }, Rig)
end
function Rig.joint(self: any, name: string, parent: string?, x: number, y: number, z: number)
	table.insert(self.order, name)
	self.rest[name], self.parent[name], self.pose[name] = CF(x, y, z), parent or "", CFrame.identity
end
-- shape: "b" block, "s" ball or egg, "c" upright cylinder (size = width, height, width), "w" wedge (slope faces -Z)
function Rig.add(self: any, joint: string, shape: string, size: Vector3, at: Vector3, color: Color3, mat: Enum.Material?, rx: number?, ry: number?, rz: number?): any
	local cf = CF(at) * CFrame.Angles(math.rad(rx or 0), math.rad(ry or 0), math.rad(rz or 0))
	local p
	if shape == "c" then
		p = part(self.folder, V(size.Y, size.X, size.Z), color, { Shape = Enum.PartType.Cylinder })
		cf *= CFrame.Angles(0, 0, math.pi / 2)
	elseif shape == "s" and size.X == size.Y and size.Y == size.Z then
		p = part(self.folder, size, color, { Shape = Enum.PartType.Ball })
	elseif shape == "s" then
		p = part(self.folder, size, color)
		Ui.make("SpecialMesh", { MeshType = Enum.MeshType.Sphere, Parent = p })
	else
		p = part(self.folder, size, color, nil, if shape == "w" then "WedgePart" else nil)
	end
	p.Material = mat or PLASTIC
	table.insert(self.parts, { p = p, joint = joint, cf = cf, color = color, eye = false })
	return self.parts[#self.parts]
end
function Rig.eye(self: any, joint: string, d: number, x: number, y: number, z: number, color: Color3)
	for _, side in { -1, 1 } do
		self:add(joint, "s", V(d, d, d), V(x * side, y, z), color, NEON).eye = true
	end
end
function Rig.solve(self: any, root: CFrame)
	local world = self.world
	world[""] = root
	for _, j in self.order do
		world[j] = world[self.parent[j]] * self.rest[j] * self.pose[j]
	end
	for _, q in self.parts do
		q.p.CFrame = world[q.joint] * q.cf
	end
end
function Rig.paint(self: any, rage: boolean)
	for _, q in self.parts do
		local c = q.color :: Color3
		q.p.Color = if not rage then c elseif q.eye then rgb(255, 40, 30) else Color3.new(math.min(1, c.R * 0.6 + 0.42), c.G * 0.5, c.B * 0.45)
	end
end
-- lay a row of joints along a curve; f(u) gives a point for u in 0..1
local function along(rig: any, prefix: string, count: number, f: (number) -> Vector3)
	local prev = f(0)
	for i = 1, count do
		local next_ = f(i / count)
		local up = if math.abs((next_ - prev).Unit.Y) > 0.96 then Vector3.zAxis else Vector3.yAxis
		rig.pose[prefix .. i] = CFrame.lookAt((prev + next_) / 2, next_, up)
		prev = next_
	end
end
local function ang(x: number, y: number?, z: number?): CFrame
	return CFrame.Angles(x, y or 0, z or 0)
end

-- a = { t, w = wind-up 0..1, s = follow-through 1..0, kind, side = -1|1 }
type Act = { t: number, w: number, s: number, kind: string, side: number }
type Boss = { build: (any, Color3) -> (), pose: (any, Act) -> (), wave: Color3 }
local BOSSES: { [string]: Boss } = {}

-- ---------------------------------------------------------------- Wreck Golem: a wreck that got up again
BOSSES.golem = {
	wave = rgb(120, 220, 210),
	build = function(r, c)
		local plank, dark, rust, weed = rgb(150, 105, 70), rgb(92, 64, 48), rgb(190, 92, 50), rgb(70, 160, 90)
		r:joint("hip", nil, 0, 5, 0)
		r:joint("chest", "hip", 0, 2, 0)
		r:joint("head", "chest", 0, 8.2, -1.2)
		r:add("hip", "b", V(6.5, 3, 4.6), V(0, 0, 0), dark, WOOD)
		r:add("hip", "b", V(7, 0.7, 5), V(0, 0.6, 0), rust, METAL)
		-- hull chest: tilted strakes around a dark keel
		r:add("chest", "b", V(8, 7, 5.4), V(0, 4, 0), c:Lerp(dark, 0.3), WOOD)
		for i = 0, 3 do
			local w = 9.4 + i * 0.7
			r:add("chest", "b", V(w, 1.5, 6.4), V(0, 1.6 + i * 1.7, -0.1), if i % 2 == 0 then plank else c, WOOD, 0, 0, if i % 2 == 0 then 2 else -3)
		end
		r:add("chest", "b", V(1.3, 8, 1.2), V(0, 4, -3.4), dark, WOOD, -8)
		r:add("chest", "c", V(3.4, 1, 3.4), V(0, 4.3, -3.6), rust, METAL, 90)
		r:add("chest", "c", V(2.5, 1.1, 2.5), V(0, 4.3, -3.65), rgb(110, 255, 230), NEON, 90)
		r:add("chest", "b", V(0.35, 2.6, 0.3), V(0, 4.3, -4.2), rust, METAL)
		r:add("chest", "b", V(2.6, 0.35, 0.3), V(0, 4.3, -4.2), rust, METAL)
		-- broken mast and torn sail over the shoulder
		r:add("chest", "c", V(1, 11, 1), V(3, 9.5, 2.2), dark, WOOD, 14, 0, -16)
		r:add("chest", "c", V(0.6, 7, 0.6), V(4, 12, 2.6), plank, WOOD, 14, 0, 74)
		r:add("chest", "b", V(5.4, 4.4, 0.25), V(3.3, 9.8, 2.9), rgb(225, 215, 190), Enum.Material.Fabric, 14, 0, -16)
		r:add("chest", "b", V(2, 2.2, 0.27), V(5, 6.9, 3), rgb(205, 195, 170), Enum.Material.Fabric, 14, 0, 20)
		-- head: an upturned dinghy
		r:add("head", "b", V(4.8, 2.6, 4.4), V(0, 1.6, 0), c, WOOD)
		r:add("head", "w", V(4.8, 2.6, 1.8), V(0, 1.6, -3), c:Lerp(WHITE, 0.1), WOOD)
		r:add("head", "b", V(5.4, 0.7, 5.2), V(0, 3.1, -0.2), plank, WOOD)
		r:add("head", "b", V(4, 1.1, 3.6), V(0, -0.2, -0.9), dark, WOOD, 6)
		for i = -1, 1 do
			r:add("head", "b", V(0.6, 0.8, 0.4), V(i * 1.2, 0.5, -2.7), rgb(235, 230, 210), PLASTIC)
		end
		for _, x in { -1.35, 1.35 } do
			r:add("head", "c", V(1.5, 0.6, 1.5), V(x, 1.75, -3), rust, METAL, 90)
		end
		r:eye("head", 1.05, 1.35, 1.75, -3.2, rgb(255, 220, 90))
		for i = -2, 2 do
			r:add("head", "b", V(0.5, 2.2 + i % 2, 0.3), V(i * 1.1, 2.4, 2.5), weed, PLASTIC, -10)
		end
		for _, s in { -1, 1 } do
			local n = if s < 0 then "L" else "R"
			r:joint("arm" .. n, "chest", 6.2 * s, 6.6, 0)
			r:joint("fore" .. n, "arm" .. n, 0.6 * s, -4.2, 0)
			r:add("arm" .. n, "s", V(4.2, 4.2, 4.2), V(0, 0.2, 0), c, WOOD)
			r:add("arm" .. n, "b", V(2.4, 4.6, 2.4), V(0.3 * s, -2.2, 0), dark, WOOD, 0, 0, 4 * s)
			r:add("arm" .. n, "b", V(4.6, 0.7, 4.4), V(0, 1.5, 0), rust, METAL, 0, 0, -10 * s)
			r:add("fore" .. n, "b", V(3.2, 4.6, 3.2), V(0, -1.8, -0.3), plank, WOOD)
			r:add("fore" .. n, "b", V(3.6, 0.7, 3.6), V(0, -0.6, -0.3), rust, METAL)
			r:add("fore" .. n, "b", V(4.4, 3.6, 4.4), V(0, -5.2, -0.4), c:Lerp(dark, 0.2), ROCK)
			for k = -1, 1 do
				r:add("fore" .. n, "b", V(1.2, 1.6, 1), V(k * 1.4, -5.8, -2.8), dark, WOOD)
			end
			r:joint("leg" .. n, "hip", 2.5 * s, -1, 0)
			r:add("leg" .. n, "b", V(3, 4.2, 3.2), V(0, -1.6, 0), dark, WOOD)
			r:add("leg" .. n, "b", V(3.8, 1.6, 4.8), V(0.2 * s, -3.2, -0.5), c, ROCK)
			r:add("chest", "s", V(1.4, 1.4, 1.4), V(3.4 * s, 7.6, -2.6), weed, PLASTIC)
		end
	end,
	pose = function(r, a)
		local sway = math.sin(a.t * 1.6)
		r.pose.chest = ang(0.12 * a.w - 0.42 * a.s + sway * 0.03, sway * 0.05)
		r.pose.head = ang(0.12 * a.w + 0.15 * a.s, math.sin(a.t * 0.9) * 0.25 * (1 - a.w))
		for _, n in { "L", "R" } do
			local s = if n == "L" then -1 else 1
			local use = if a.kind ~= "line" or s == a.side then 1 else 0.2
			-- arms rise overhead, then crash down in front
			r.pose["arm" .. n] = ang((a.w * 2.7 + a.s * 0.75) * use + sway * 0.08 * s, 0, 0.14 * s + 0.1 * math.sin(a.t * 1.6 + s))
			r.pose["fore" .. n] = ang(0.35 + 0.5 * a.w * use)
			r.pose["leg" .. n] = CF(0, math.max(0, sway * s) * 0.15, 0)
		end
	end,
}

-- ---------------------------------------------------------------- Dune Serpent: a hooded snake out of the sand
BOSSES.serpent = {
	wave = rgb(255, 210, 110),
	build = function(r, c)
		local belly, stripe, sand = c:Lerp(WHITE, 0.55), rgb(150, 70, 40), rgb(222, 160, 96)
		for i = 1, 11 do
			r:joint("s" .. i, nil, 0, 0, 0)
			local w = 4.6 - math.abs(i - 4) * 0.2
			r:add("s" .. i, "s", V(w, w, 3.6), V(0, 0, 0), if i % 3 == 0 then stripe else c, SAND)
			r:add("s" .. i, "s", V(w * 0.8, 1.6, 3), V(0, -w * 0.36, 0), belly, SAND)
		end
		for i = 1, 2 do -- coils half buried on each side
			local s = i * 2 - 3
			r:add("", "c", V(9, 2.4, 9), V(6.5 * s, 0.3, 2.5), sand, SAND)
			for k = 0, 7 do
				local a = math.pi * k / 7
				r:add("", "s", V(2.6, 3.3, 3.3), V(6.5 * s + math.cos(a) * 3.3, 0.2 + math.sin(a) * 3.4, 2.5), if k % 3 == 1 then stripe else c, SAND, 0, 0, math.deg(a) + 90)
			end
		end
		r:add("", "c", V(9, 1.2, 9), V(0, 0.2, 1), sand, SAND)
		r:joint("head", nil, 0, 0, 0)
		r:joint("jaw", "head", 0, -0.7, -0.4)
		-- hood: layered fans behind the head
		for _, s in { -1, 1 } do
			r:add("head", "s", V(5.2, 8.4, 1), V(2.6 * s, -1.6, 1.6), c, SAND, 0, 0, 14 * s)
			r:add("head", "s", V(3.2, 6, 0.9), V(2.5 * s, -1.6, 1.2), belly, SAND, 0, 0, 14 * s)
			r:add("head", "s", V(1.5, 1.5, 0.8), V(2.8 * s, -0.6, 0.85), stripe, NEON)
			r:add("head", "w", V(0.8, 1.4, 2.6), V(1.5 * s, 2.3, 0.4), rgb(255, 225, 140), PLASTIC, 0, 0, -14 * s)
			r:add("jaw", "w", V(0.45, 1.8, 0.6), V(1.1 * s, 0.7, -3.2), WHITE, PLASTIC, 180)
		end
		r:add("head", "s", V(4.4, 3.4, 5.4), V(0, 0.6, -0.8), c, SAND)
		r:add("head", "b", V(3.2, 1.4, 3), V(0, 0.4, -3), c:Lerp(WHITE, 0.12), SAND)
		r:add("head", "b", V(1.2, 0.5, 4), V(0, 2.1, -1.2), stripe, SAND, 8)
		r:add("head", "s", V(1.4, 1.4, 1.4), V(0, 2.3, -1.6), rgb(255, 90, 60), NEON)
		r:add("jaw", "b", V(3, 0.8, 4.2), V(0, -0.5, -1.8), belly, SAND)
		r:add("jaw", "b", V(0.5, 0.2, 3), V(0, 0, -4), rgb(255, 60, 90), NEON)
		r:eye("head", 1.1, 1.75, 1, -2.4, rgb(120, 255, 90))
	end,
	pose = function(r, a)
		local lunge = a.s * 7
		local sway = math.sin(a.t * 1.3) * (1 - a.w)
		local top = V(sway * 2.2, 13 + a.w * 2.5 - a.s * 6 + math.sin(a.t * 2) * 0.3, 1 + a.w * 2.5 - lunge)
		local function f(u: number): Vector3
			local wave = math.sin(u * math.pi * 1.6 + a.t * 1.3)
			return V(top.X * u + wave * 1.5 * (1 - u) * u * 2, top.Y * u, 3 * (1 - u) + top.Z * u * u + math.sin(u * math.pi) * 2.6)
		end
		along(r, "s", 11, f)
		r.pose.head = CF(top) * ang(-0.15 + 0.3 * a.w - 0.1 * a.s, sway * 0.3)
		r.pose.jaw = ang(-0.15 - 0.75 * math.max(a.w * 0.8, a.s))
	end,
}

-- ---------------------------------------------------------------- Prickle the Puffer: round, cross and full of spikes
BOSSES.puffer = {
	wave = rgb(255, 170, 90),
	build = function(r, c)
		local belly, fin = rgb(255, 236, 205), rgb(255, 170, 60)
		r:joint("body", nil, 0, 8, 0)
		r:add("body", "s", V(12, 12, 12), V(0, 0, 0), c)
		r:add("body", "s", V(11.2, 11, 11.2), V(0, -0.85, -0.5), belly)
		for i = 1, 26 do -- spikes spread evenly over the ball
			local y = 1 - (i - 0.5) / 26 * 2
			local a = i * 2.39996
			local h = math.sqrt(1 - y * y)
			local d = V(math.cos(a) * h, y, math.sin(a) * h)
			if not (d.Z < -0.45 and math.abs(d.Y) < 0.6) then
				local at = CFrame.lookAt(d * 6.4, d * 9)
				r:joint("k" .. i, "body", 0, 0, 0)
				r.rest["k" .. i] = at
				r:add("k" .. i, "b", V(0.9, 0.9, 1.7), V(0, 0, -0.1), c:Lerp(BLACK, 0.18), PLASTIC, 0, 0, 45)
				r:add("k" .. i, "b", V(0.5, 0.5, 1.5), V(0, 0, -1.5), belly, PLASTIC, 0, 0, 45)
			end
		end
		for _, s in { -1, 1 } do
			local n = if s < 0 then "L" else "R"
			r:add("body", "s", V(3.4, 3.8, 2), V(2.5 * s, 2, -4.7), WHITE)
			r:add("body", "b", V(3.5, 0.9, 1), V(2.6 * s, 4.1, -5), c:Lerp(BLACK, 0.4), PLASTIC, -14, 0, 20 * s)
			r:joint("fin" .. n, "body", 5.8 * s, -0.4, 0)
			r:add("fin" .. n, "s", V(4.6, 3.4, 0.8), V(2 * s, 0, 0), fin)
			r:add("fin" .. n, "s", V(3, 2, 0.95), V(1.7 * s, 0, 0), rgb(255, 215, 120))
			r:add("body", "s", V(1.9, 1.2, 0.7), V(4 * s, -0.6, -4.5), rgb(255, 130, 150))
		end
		r:eye("body", 1.6, 2.2, 1.9, -5.35, rgb(40, 30, 60))
		r:joint("mouth", "body", 0, -1.7, -5.7)
		r:add("mouth", "s", V(3, 1.9, 1), V(0, 0, 0), rgb(200, 60, 80))
		r:add("mouth", "b", V(1.5, 0.8, 0.5), V(0, 0.55, -0.4), WHITE)
		r:joint("tail", "body", 0, 0.5, 5.8)
		r:add("tail", "s", V(1, 5, 3.6), V(0, 0, 1.6), fin)
		r:add("body", "s", V(0.9, 3.4, 4.4), V(0, 6.4, 1), fin, PLASTIC, -14)
	end,
	pose = function(r, a)
		local hop = math.abs(math.sin(a.t * 1.8)) * 0.9
		local squash = a.w * -1.6 + a.s * -3
		r.pose.body = CF(0, hop * (1 - a.w) + squash + a.w * a.w * 3.4, 0) * ang(0.12 * a.w - 0.35 * a.s, math.sin(a.t * 0.8) * 0.2 * (1 - a.w), math.sin(a.t * 2.2) * 0.06)
		for _, n in { "L", "R" } do
			r.pose["fin" .. n] = ang(0, math.sin(a.t * 7) * 0.5, (if n == "L" then 1 else -1) * (0.2 - a.w * 0.8))
		end
		r.pose.tail = ang(0, math.sin(a.t * 5) * 0.5)
		r.pose.mouth = CF(0, -0.3 * a.w, 0)
		for name in r.pose do -- spikes push out as it puffs up
			if string.byte(name) == 107 then
				r.pose[name] = CF(0, 0, -1.1 * math.max(a.w, a.s) - 0.15 * math.sin(a.t * 3))
			end
		end
	end,
}

-- ---------------------------------------------------------------- Titan Crab: a walking reef with two huge claws
BOSSES.crab = {
	wave = rgb(255, 150, 120),
	build = function(r, c)
		local light, dark, cream = c:Lerp(rgb(255, 170, 90), 0.45), c:Lerp(BLACK, 0.35), rgb(255, 225, 190)
		r:joint("body", nil, 0, 6, 0)
		r:add("body", "s", V(16, 7, 10), V(0, 0.6, 0), c)
		r:add("body", "s", V(14.6, 4.6, 9.6), V(0, -1.3, -0.4), cream)
		r:add("body", "s", V(12, 3.4, 7), V(0, 3, 0.6), light)
		for i = -3, 3 do
			r:add("body", "w", V(1.2, 1.8, 1.6), V(i * 2.2, 2.7 - math.abs(i) * 0.5, -3.5), cream, PLASTIC, -10, 180)
		end
		-- a small reef grows on its back
		r:add("body", "c", V(1, 4, 1), V(-3, 5.6, 1.5), rgb(255, 120, 170), PLASTIC, 0, 0, 14)
		r:add("body", "c", V(0.8, 2.6, 0.8), V(-4, 6.2, 1.5), rgb(255, 120, 170), PLASTIC, 0, 0, 50)
		r:add("body", "s", V(2.6, 2.6, 2.6), V(2.8, 5.2, 1.4), rgb(80, 210, 200), ROCK)
		r:add("body", "s", V(1.7, 1.7, 1.7), V(4.6, 4.6, 0.6), rgb(255, 200, 80), ROCK)
		r:add("body", "c", V(0.9, 3, 0.9), V(0.4, 5.6, 2.4), rgb(140, 110, 255), PLASTIC, 0, 0, -10)
		r:add("body", "b", V(4.4, 1.1, 0.8), V(0, -0.7, -5), dark, PLASTIC)
		for k = -1, 1 do
			r:add("body", "b", V(0.7, 1, 0.5), V(k * 1.3, -0.9, -5.3), WHITE)
		end
		for _, s in { -1, 1 } do
			local n = if s < 0 then "L" else "R"
			r:joint("eye" .. n, "body", 2 * s, 3, -3)
			r:add("eye" .. n, "c", V(0.8, 3.2, 0.8), V(0, 1.4, 0), light)
			r:add("eye" .. n, "s", V(2.2, 2.2, 2.2), V(0, 3.4, 0), WHITE)
			r:add("eye" .. n, "s", V(1.1, 1.1, 1.1), V(-0.1 * s, 3.4, -0.75), rgb(30, 20, 40)).eye = true
			r:add("eye" .. n, "b", V(2.4, 0.6, 1.8), V(0, 4.3, -0.3), dark, PLASTIC, -12, 0, 20 * s)
			r:joint("arm" .. n, "body", 7 * s, 0.6, -2)
			r:joint("claw" .. n, "arm" .. n, 3.6 * s, 1.6, -4)
			r:joint("pinch" .. n, "claw" .. n, 0, 1.2, -1.6)
			r:add("arm" .. n, "s", V(3.2, 3.2, 3.2), V(1 * s, 0, -0.4), c)
			r:add("arm" .. n, "b", V(2, 2, 5), V(2.6 * s, 0.9, -2.4), light, PLASTIC, 20, -30 * s)
			r:add("claw" .. n, "s", V(5, 5.4, 6), V(0, 0, 0), c)
			r:add("claw" .. n, "b", V(2.4, 1.8, 4.4), V(0, -1.2, -4), light, PLASTIC, -6)
			r:add("claw" .. n, "w", V(2.4, 1.8, 2.4), V(0, -0.9, -7.1), light, PLASTIC, -6)
			r:add("pinch" .. n, "b", V(2.4, 1.9, 4), V(0, 0.4, -1.9), c)
			r:add("pinch" .. n, "w", V(2.4, 1.9, 2.8), V(0, 0.4, -5.2), c)
			for k = 0, 2 do
				r:add("claw" .. n, "b", V(0.9, 0.7, 0.8), V(0, -0.1, -3 - k * 1.3), cream)
			end
			for k = 1, 3 do
				local j = "leg" .. n .. k
				r:joint(j, "body", (5.6 - k * 0.3) * s, -1, -1 + k * 2)
				r:add(j, "b", V(6, 1.4, 1.4), V(2.4 * s, 0.6, 0), light, PLASTIC, 0, 0, 24 * s)
				r:add(j, "b", V(1.3, 6, 1.3), V(5.4 * s, -1.7, 0), c, PLASTIC, 0, 0, 12 * s)
			end
		end
	end,
	pose = function(r, a)
		local sway = math.sin(a.t * 1.8)
		r.pose.body = CF(sway * 0.7 * (1 - a.w), math.abs(sway) * 0.4 + a.w * 1 - a.s * 1.6, 0) * ang(0.14 * a.w - 0.14 * a.s, 0, sway * 0.03)
		for _, n in { "L", "R" } do
			local s = if n == "L" then -1 else 1
			local use = if a.kind == "wave" or s == a.side then 1 else 0.15
			r.pose["arm" .. n] = ang((a.w * 1.15 - a.s * 0.45) * use + math.sin(a.t * 1.8 + s) * 0.08, (0.1 + 0.25 * a.w * use) * s)
			r.pose["pinch" .. n] = ang(0.25 + 0.5 * a.w * use + math.max(0, math.sin(a.t * 3 + s * 2)) * 0.25 * (1 - a.w) - 0.2 * a.s)
			r.pose["eye" .. n] = ang(math.sin(a.t * 1.4 + s) * 0.12, 0, -0.12 * s)
			for k = 1, 3 do
				r.pose["leg" .. n .. k] = CF(0, 0, 0) * ang(0, 0, math.max(0, math.sin(a.t * 3.6 + k * 2 + s)) * 0.14 * s)
			end
		end
	end,
}

-- ---------------------------------------------------------------- Frost Leviathan: a long-necked sea dragon in ice armour
BOSSES.leviathan = {
	wave = rgb(180, 235, 255),
	build = function(r, c)
		local deep, ice, white = rgb(50, 95, 175), c, rgb(235, 248, 255)
		r:add("", "c", V(15, 1, 15), V(0, 0.3, 2), white, ICE)
		r:add("", "s", V(11, 9, 10), V(0, 2, 5), deep)
		for i = 1, 10 do
			r:joint("n" .. i, nil, 0, 0, 0)
			local w = 5.2 - i * 0.24
			r:add("n" .. i, "s", V(w, w, 3.4), V(0, 0, 0), deep:Lerp(ice, i / 16))
			r:add("n" .. i, "s", V(w * 0.76, 1.6, 2.8), V(0, -w * 0.36, 0), white)
			r:add("n" .. i, "w", V(0.8, 2.4 - i * 0.08, 2), V(0, w * 0.5 + 0.7, 0), ice, ICE)
		end
		for i = 1, 3 do -- humps behind
			local x = if i == 2 then -8 else 8
			r:add("", "s", V(5, 6, 5), V(x - (if i == 3 then 5 else 0), 0.5, 5 + i), deep)
			r:add("", "w", V(0.9, 2.6, 2.4), V(x - (if i == 3 then 5 else 0), 4, 5 + i), ice, ICE)
		end
		r:joint("head", nil, 0, 0, 0)
		r:joint("jaw", "head", 0, -0.9, -0.6)
		r:add("head", "s", V(5, 4, 5.6), V(0, 0.6, 0), deep:Lerp(ice, 0.45))
		r:add("head", "b", V(3.6, 1.7, 4), V(0, 0.5, -3.6), deep:Lerp(ice, 0.55))
		r:add("head", "w", V(3.6, 1.7, 1.6), V(0, 0.5, -6.3), deep:Lerp(ice, 0.55))
		r:add("head", "b", V(1.1, 0.7, 5), V(0, 1.9, -2.4), white, ICE, 8)
		r:add("jaw", "b", V(3.2, 0.9, 5.4), V(0, -0.4, -2.8), white)
		for _, s in { -1, 1 } do
			for k = 0, 2 do
				r:add("head", "w", V(0.5, 1, 0.6), V(1.5 * s, -0.7, -3 - k * 1.4), WHITE, PLASTIC, 180)
			end
			-- crown of icicle horns
			r:add("head", "b", V(0.9, 0.9, 4.6), V(1.6 * s, 3, 2.6), ice, ICE, -32, 14 * s)
			r:add("head", "b", V(0.6, 0.6, 3), V(2.4 * s, 5, 5.1), white, ICE, -46, 14 * s)
			r:add("head", "b", V(0.7, 0.7, 3), V(2.8 * s, 1.4, 2.6), ice, ICE, -8, 34 * s)
			r:add("head", "s", V(0.5, 3.4, 3.2), V(2.6 * s, 0, 1.6), rgb(120, 230, 255), GLASS, 0, 24 * s)
			r:add("head", "s", V(0.7, 0.7, 0.7), V(1 * s, 1.5, -6), white)
		end
		r:eye("head", 1.1, 2, 1.5, -1.8, rgb(120, 255, 255))
		r:joint("breath", "jaw", 0, 0.6, -3)
		r:add("breath", "s", V(2.2, 1.4, 2.2), V(0, 0, 0), rgb(170, 245, 255), NEON)
	end,
	pose = function(r, a)
		local sway = math.sin(a.t * 1.1) * (1 - a.w * 0.8)
		local top = V(sway * 3, 13.5 + 2.4 * a.w - 6 * a.s + math.sin(a.t * 1.7) * 0.4, -3 + a.w * 3.5 - a.s * 7)
		along(r, "n", 10, function(u: number): Vector3
			return V(top.X * u * u + math.sin(u * 5 + a.t) * 0.7 * (1 - u), 1 + (top.Y - 1) * math.sin(u * math.pi / 2), 5 - 2.6 * math.sin(u * math.pi) * -1 - (5 - top.Z) * u ^ 2)
		end)
		r.pose.head = CF(top) * ang(-0.05 + 0.25 * a.w - 0.35 * a.s, sway * 0.25, sway * 0.08)
		local mouth = math.max(a.w, a.s)
		r.pose.jaw = ang(-0.12 - 0.6 * mouth)
		r.pose.breath = CF(0, 0, 1.6 - 1.6 * mouth)
	end,
}

-- ---------------------------------------------------------------- Lantern Guardian: paper lanterns worn as armour
BOSSES.guardian = {
	wave = rgb(255, 180, 210),
	build = function(r, c)
		local red, gold, ink, glow = rgb(190, 45, 50), rgb(255, 200, 80), rgb(48, 32, 52), rgb(255, 225, 160)
		r:joint("body", nil, 0, 4.5, 0)
		r:joint("head", "body", 0, 9.6, 0)
		-- skirt, belly lantern, chest lantern
		for i = 0, 2 do
			r:add("body", "c", V(9 - i * 1.3, 1.4, 9 - i * 1.3), V(0, -2.6 + i * 1.25, 0), if i % 2 == 0 then red else ink)
			r:add("body", "c", V(9.3 - i * 1.3, 0.3, 9.3 - i * 1.3), V(0, -3.2 + i * 1.25, 0), gold, METAL)
		end
		r:add("body", "s", V(8.6, 6.4, 8.6), V(0, 3.4, 0), glow, NEON)
		for i = -2, 2 do
			local w = 8.9 * math.sqrt(1 - (i * 1.15 / 3.5) ^ 2)
			r:add("body", "c", V(w, 0.4, w), V(0, 3.4 + i * 1.15, 0), c)
		end
		r:add("body", "c", V(5.4, 0.9, 5.4), V(0, 6.6, 0), ink)
		r:add("body", "b", V(6.6, 2.6, 4.4), V(0, 7.8, 0), red)
		r:add("body", "b", V(6.9, 0.5, 4.7), V(0, 7.2, 0), gold, METAL)
		r:add("body", "c", V(2.2, 0.5, 2.2), V(0, 3.4, -4.4), gold, METAL, 90)
		r:add("body", "b", V(0.4, 3.2, 0.3), V(0, 3.4, -4.7), red, PLASTIC, 0, 0, 45)
		-- mask, helmet, horns
		r:add("head", "b", V(3.8, 3.6, 3.4), V(0, 1.4, 0), ink)
		r:add("head", "b", V(3.4, 3, 0.7), V(0, 1.2, -1.8), WHITE)
		r:add("head", "b", V(2.2, 0.5, 0.4), V(0, 0.3, -2.2), red)
		r:add("head", "c", V(6.8, 0.6, 6.8), V(0, 3.2, 0), red)
		r:add("head", "c", V(5, 1, 5), V(0, 3.9, 0), red)
		r:add("head", "c", V(3, 1.1, 3), V(0, 4.8, 0), gold, METAL)
		r:eye("head", 0.8, 0.85, 1.6, -2.15, rgb(255, 90, 60))
		for _, s in { -1, 1 } do
			local n = if s < 0 then "L" else "R"
			r:add("head", "b", V(0.4, 1.1, 0.3), V(0.85 * s, 2.35, -2.2), ink, PLASTIC, 0, 0, -62 * s)
			r:add("head", "b", V(0.7, 3.4, 0.6), V(2.6 * s, 4.9, -1.4), gold, METAL, 0, 0, -34 * s)
			r:add("head", "b", V(0.5, 2.2, 0.5), V(3.7 * s, 7, -1.4), gold, METAL, 0, 0, -6 * s)
			r:joint("arm" .. n, "body", 4.4 * s, 8.2, 0)
			r:joint("hand" .. n, "arm" .. n, 1.6 * s, -4.4, -0.6)
			for k = 0, 2 do -- layered shoulder plates
				r:add("arm" .. n, "b", V(3.8, 0.8, 4.6 - k * 0.3), V((0.9 + k * 0.55) * s, 0.5 - k * 0.95, 0), if k == 1 then gold else red, PLASTIC, 0, 0, -22 * s)
			end
			r:add("arm" .. n, "b", V(1.9, 4.6, 2), V(1.4 * s, -2.6, -0.2), ink)
			r:add("hand" .. n, "b", V(2.3, 2, 2.3), V(0, -0.4, -0.3), gold, METAL)
			-- a folding fan in one hand, a lantern staff in the other
			if s < 0 then
				for k = -3, 3 do
					r:add("handL", "b", V(1.5, 7, 0.2), V(math.sin(k * 0.24) * 5, math.cos(k * 0.24) * 5 - 1, -1.4), if k % 2 == 0 then c else WHITE, PLASTIC, 0, 0, -k * 13.8)
				end
			else
				r:add("handR", "c", V(0.6, 17, 0.6), V(0, 2, -1.4), ink, WOOD)
				r:add("handR", "b", V(0.5, 0.5, 4), V(0, 10.2, -3), ink, WOOD)
				r:add("handR", "s", V(3, 3.4, 3), V(0, 7.6, -4.6), rgb(255, 170, 90), NEON)
				r:add("handR", "c", V(2, 0.5, 2), V(0, 9.4, -4.6), red)
				r:add("handR", "c", V(2, 0.5, 2), V(0, 5.8, -4.6), red)
			end
		end
		for i = 1, 5 do -- spirit lanterns that circle it
			r:joint("o" .. i, nil, 0, 0, 0)
			r:add("o" .. i, "s", V(1.8, 2.2, 1.8), V(0, 0, 0), if i % 2 == 0 then c else glow, NEON)
			r:add("o" .. i, "c", V(1.2, 0.4, 1.2), V(0, 1.2, 0), red)
			r:add("o" .. i, "b", V(0.2, 1.3, 0.2), V(0, -1.6, 0), gold)
		end
	end,
	pose = function(r, a)
		local float = math.sin(a.t * 1.5) * 0.5
		r.pose.body = CF(0, float + 0.8, 0) * ang(0.12 * a.w - 0.3 * a.s, math.sin(a.t * 0.7) * 0.1)
		r.pose.head = ang(0.06 * math.sin(a.t), math.sin(a.t * 0.9) * 0.2 * (1 - a.w))
		local left = if a.kind == "line" or a.kind == "wave" then 1 else 0.2
		local right = if a.kind ~= "line" then 1 else 0.2
		r.pose.armL = ang(0.35 + (a.w * 1.7 - a.s * 0.3) * left, 0, -0.25 - 0.5 * a.w * left)
		r.pose.armR = ang(0.35 + (a.w * 1.5 - a.s * 0.5) * right, 0, 0.2)
		r.pose.handL = ang(-0.3, 0, a.s * 1.4 * left)
		r.pose.handR = ang(-0.35 - 0.9 * a.s * right)
		for i = 1, 5 do
			local q = a.t * (0.6 + 1.4 * a.w) + i / 5 * math.pi * 2
			local d = 9 - 2.5 * a.w + 3 * a.s
			r.pose["o" .. i] = CF(math.cos(q) * d, 9 + math.sin(a.t * 2 + i * 2) * 1.2, math.sin(q) * d * 0.6 + 1)
		end
	end,
}

-- ---------------------------------------------------------------- Magma Wyrm: black rock, lava seams, wings
BOSSES.wyrm = {
	wave = rgb(255, 140, 40),
	build = function(r, c)
		local rock, rock2, lava, bone = rgb(52, 38, 42), rgb(84, 54, 50), c, rgb(255, 225, 170)
		r:add("", "c", V(15, 0.8, 14), V(0, 0.2, 1.5), lava, NEON)
		for i = 0, 7 do
			local q = i / 8 * math.pi * 2
			r:add("", "b", V(4, 2.4, 3), V(math.cos(q) * 7.6, 0.6, 1.5 + math.sin(q) * 7), if i % 2 == 0 then rock else rock2, ROCK, 12, -math.deg(q), 14)
		end
		for i = 1, 10 do
			r:joint("s" .. i, nil, 0, 0, 0)
			local w = 6 - i * 0.28
			r:add("s" .. i, "b", V(w, w * 0.9, 1.7), V(0, 0, 0), if i % 2 == 0 then rock else rock2, ROCK, 0, 0, 45 * (i % 2))
			r:add("s" .. i, "s", V(w * 0.86, w * 0.86, 2.6), V(0, 0, 0), lava, NEON)
			r:add("s" .. i, "w", V(0.9, 2.4, 1.8), V(0, w * 0.55 + 0.6, 0), rock2, ROCK)
		end
		r:joint("head", nil, 0, 0, 0)
		r:joint("jaw", "head", 0, -0.8, 0)
		r:add("head", "b", V(5, 3.2, 4.6), V(0, 0.9, 0), rock, ROCK)
		r:add("head", "b", V(3.8, 1.9, 4.4), V(0, 0.5, -4), rock2, ROCK)
		r:add("head", "w", V(3.8, 1.9, 1.8), V(0, 0.5, -7.1), rock2, ROCK)
		r:add("head", "b", V(4.2, 0.4, 6), V(0, -0.5, -3), lava, NEON)
		r:add("jaw", "b", V(3.6, 1, 6), V(0, -0.8, -3.6), rock, ROCK)
		r:add("jaw", "b", V(2.6, 0.4, 5), V(0, -0.2, -3.4), rgb(255, 210, 80), NEON)
		for _, s in { -1, 1 } do
			local n = if s < 0 then "L" else "R"
			r:add("head", "b", V(1.8, 0.9, 2.2), V(1.7 * s, 2.7, -1.6), rock2, ROCK, -10, 0, -22 * s)
			-- three-piece horns that sweep back and up
			r:add("head", "b", V(1.3, 1.3, 3), V(2 * s, 2.8, 2.6), bone, PLASTIC, -20, 16 * s)
			r:add("head", "b", V(1, 1, 3), V(2.8 * s, 4.2, 4.7), bone, PLASTIC, -50, 16 * s)
			r:add("head", "b", V(0.7, 0.7, 2.6), V(3.3 * s, 6.2, 5.6), bone:Lerp(lava, 0.4), PLASTIC, -80, 10 * s)
			r:add("head", "b", V(0.8, 0.8, 2.4), V(3 * s, 0.4, 2.2), bone, PLASTIC, 0, 40 * s)
			for k = 0, 3 do
				r:add("head", "w", V(0.5, 1.1, 0.6), V(1.6 * s, -0.7, -3 - k * 1.3), bone, PLASTIC, 180)
			end
			r:joint("wing" .. n, nil, 3.4 * s, 8, 3.4)
			r:joint("tip" .. n, "wing" .. n, 8 * s, 3.4, 0.6)
			r:add("wing" .. n, "b", V(9, 1.1, 1.1), V(4 * s, 1.7, 0.3), rock2, ROCK, 0, 0, 23 * s)
			r:add("tip" .. n, "b", V(8, 0.9, 0.9), V(3.6 * s, -1.4, 0.4), rock2, ROCK, 0, 0, -22 * s)
			for k = 0, 2 do -- glowing membrane
				r:add("wing" .. n, "b", V(2.8, 7.4 - k * 0.3, 0.3), V((1.6 + k * 2.6) * s, -2.4 + k * 1.2, 0.5), lava:Lerp(rock, 0.25 + k * 0.1), PLASTIC, 0, 0, 6 * s)
				r:add("tip" .. n, "b", V(2.5, 6.4 - k * 1.7, 0.3), V((1.2 + k * 2.3) * s, -4 + k * 0.1, 0.5), lava:Lerp(rock, 0.35 + k * 0.12), PLASTIC, 0, 0, 12 * s)
			end
		end
		r:eye("head", 1, 1.75, 1.9, -2.4, rgb(255, 240, 110))
	end,
	pose = function(r, a)
		local sway = math.sin(a.t * 1.2) * (1 - a.w * 0.7)
		local top = V(sway * 2.4, 14 + 2.6 * a.w - 6 * a.s + math.sin(a.t * 1.9) * 0.4, -2 + a.w * 3 - a.s * 7)
		along(r, "s", 10, function(u: number): Vector3
			return V(top.X * u * u + math.sin(u * 6 + a.t * 1.2) * 1.1 * u * (1 - u) * 3, top.Y * math.sin(u * math.pi / 2), 2 + math.sin(u * math.pi) * 3.4 + (top.Z - 2) * u ^ 2)
		end)
		r.pose.head = CF(top) * ang(-0.1 + 0.25 * a.w - 0.3 * a.s, sway * 0.22, sway * 0.06)
		r.pose.jaw = ang(-0.12 - 0.65 * math.max(a.w * 0.8, a.s))
		local flap = math.sin(a.t * 2.4) * 0.16
		for _, n in { "L", "R" } do
			local s = if n == "L" then -1 else 1
			r.pose["wing" .. n] = ang(0, -0.3 * s + 0.5 * a.s * s, (flap + 0.35 * a.w - 0.3 * a.s) * s)
			r.pose["tip" .. n] = ang(0, -0.12 * s, (flap * 1.4 + 0.3 * a.w) * s)
		end
	end,
}

-- ---------------------------------------------------------------- Gumdrop Kraken: jelly head, candy-striped arms
BOSSES.kraken = {
	wave = rgb(255, 160, 220),
	build = function(r, c)
		local white, mint, dark = rgb(255, 245, 250), rgb(130, 240, 220), c:Lerp(rgb(120, 20, 110), 0.5)
		r:add("", "c", V(16, 0.8, 15), V(0, 0.2, 2), rgb(255, 200, 235))
		r:joint("head", nil, 0, 5, 2)
		r:add("head", "c", V(10.4, 5, 10.4), V(0, 0, 0), c)
		r:add("head", "s", V(10.4, 11, 10.4), V(0, 2.8, 0), c)
		r:add("head", "s", V(10.8, 3.6, 10.8), V(0, -2.2, 0), dark)
		for i = 1, 26 do -- sugar crystals
			local y = 0.15 + (i % 9) / 11
			local q = i * 2.4
			local h = math.sqrt(1 - y * y)
			r:add("head", "b", V(0.6, 0.6, 0.6), V(math.cos(q) * 5.15 * h, 2.8 + y * 5.4, math.sin(q) * 5.15 * h), white, NEON, i * 40, i * 70)
		end
		-- a wrapped sweet for a crown
		r:add("head", "s", V(3.4, 3.4, 3.4), V(0, 9.4, 0), mint)
		r:add("head", "c", V(3.6, 0.7, 3.6), V(0, 9.4, 0), white)
		for _, s in { -1, 1 } do
			r:add("head", "w", V(0.5, 3, 2.2), V(2.6 * s, 9.6, 0), mint, PLASTIC, 0, 90 * s)
			r:add("head", "s", V(3, 3.6, 1.6), V(2.1 * s, 2.6, -4.5), white)
			r:add("head", "b", V(3.2, 0.8, 0.8), V(2.1 * s, 4.7, -4.5), dark, PLASTIC, -20, 0, 18 * s)
			r:add("head", "s", V(1.8, 1, 0.6), V(3.4 * s, 0.4, -4.1), rgb(255, 90, 140))
		end
		r:eye("head", 1.5, 1.9, 2.4, -5, rgb(80, 20, 90))
		r:joint("mouth", "head", 0, 0, -4.9)
		r:add("mouth", "s", V(3, 1.8, 0.9), V(0, 0, 0), rgb(120, 20, 70))
		r:add("mouth", "b", V(0.7, 0.8, 0.4), V(-0.6, 0.5, -0.4), white)
		r:add("mouth", "b", V(0.7, 0.8, 0.4), V(0.6, 0.5, -0.4), white)
		for k = 1, 6 do
			for i = 1, 8 do
				local j = "t" .. k .. "_" .. i
				local w = 2.7 - i * 0.22
				r:joint(j, nil, 0, 0, 0)
				r:add(j, "s", V(w, w, 2.9), V(0, 0, 0), if i % 2 == 0 then white elseif k % 2 == 0 then mint else c)
			end
		end
	end,
	pose = function(r, a)
		r.pose.head = CF(0, math.sin(a.t * 2) * 0.35 + 0.8 * a.w - 1.2 * a.s, -a.s) * ang(0.1 * a.w - 0.22 * a.s, math.sin(a.t * 0.8) * 0.12, math.sin(a.t * 1.4) * 0.05)
		r.pose.mouth = CF(0, -0.4 * a.w, 0)
		for k = 1, 6 do
			local s = if k % 2 == 0 then 1 else -1
			local rank = math.ceil(k / 2) -- 1 front, 3 back
			local use = if rank == 1 and (a.kind ~= "line" or s == a.side) then 1 elseif rank == 1 then 0.2 else 0.35
			local base = V((3.4 + rank * 0.7) * s, 1, -2.4 + rank * 2.2)
			local reach = V((4 + rank * 2.4) * s, 0, -7 + rank * 3.4)
			local lift = 5.5 + rank * 2.4 + math.sin(a.t * 1.5 + k) * 1.2 + a.w * 7 * use - a.s * 6 * use
			along(r, "t" .. k .. "_", 8, function(u: number): Vector3
				local curl = math.sin(u * 4 + a.t * 2 + k) * u
				return base + reach * (u * (1 + a.s * 0.7 * use - a.w * 0.5 * use)) + V(curl * 1.1 * s, math.max(-0.4, lift * math.sin(u * math.pi * (0.62 + 0.25 * a.s * use))), curl * 0.8)
			end)
		end
	end,
}

-- ---------------------------------------------------------------- The Drowned Captain: a giant ghost in a ruined coat
BOSSES.captain = {
	wave = rgb(130, 255, 190),
	build = function(r, c)
		local coat, coat2, gold, pale = rgb(34, 48, 78), rgb(54, 72, 108), rgb(230, 185, 80), c:Lerp(WHITE, 0.45)
		r:joint("body", nil, 0, 6.4, 0)
		r:joint("head", "body", 0, 7.4, -0.6)
		-- the ghost trails off into mist under the coat
		for i = 1, 4 do
			r:joint("m" .. i, "body", 0, -1.6 - i * 1.2, 0)
			r:add("m" .. i, "s", V(6.4 - i * 1.1, 2.4, 5 - i * 0.8), V(0, 0, 0), c, NEON).p.Transparency = 0.25 + i * 0.12
		end
		r:add("body", "b", V(7.2, 7, 4.4), V(0, 3, 0), coat)
		r:add("body", "b", V(2.6, 6.8, 0.5), V(0, 2.9, -2.2), pale)
		for i = 0, 3 do
			r:add("body", "b", V(2.2, 0.35, 0.4), V(0, 0.9 + i * 1.4, -2.5), rgb(40, 90, 80))
		end
		r:add("body", "b", V(7.6, 0.9, 4.8), V(0, 0, 0), rgb(110, 60, 40))
		r:add("body", "b", V(1.7, 1.5, 0.5), V(0, 0, -2.6), gold, METAL)
		for i = -2, 2 do -- torn coat tails
			r:add("body", "b", V(1.7, 5 + (i % 2) * 1.6, 0.4), V(i * 1.6, -2.6 - (i % 2) * 0.6, 2.1), if i % 2 == 0 then coat else coat2, Enum.Material.Fabric, -10, 0, i * 3)
			r:add("body", "s", V(0.6, 0.6, 0.6), V(if i % 2 == 0 then -1.9 else 1.9, 3 + i * 1.3, -2.4), gold, METAL)
		end
		-- head: hollow glowing face, beard of kelp, wide hat
		r:add("head", "s", V(4.4, 4.8, 4.2), V(0, 1.6, 0), pale)
		r:add("head", "b", V(3.4, 1, 1), V(0, 2.7, -1.9), pale, PLASTIC, -10)
		for _, x in { -0.95, 0.95 } do
			r:add("head", "s", V(1.6, 1.5, 1), V(x, 1.9, -1.75), rgb(16, 40, 36))
		end
		r:eye("head", 0.75, 0.95, 1.9, -2.15, rgb(200, 255, 120))
		r:add("head", "s", V(1, 1.3, 1.1), V(0, 1, -2.1), pale)
		for i = -2, 2 do
			r:add("head", "s", V(1.2, 3.6 - math.abs(i) * 0.5, 1), V(i * 0.85, -1 + math.abs(i) * 0.4, -1.5), rgb(40, 130, 100), PLASTIC, 0, 0, i * 6)
		end
		r:add("head", "c", V(7.6, 0.6, 6.4), V(0, 3.7, 0), coat)
		r:add("head", "s", V(4.6, 3.6, 4.4), V(0, 4.6, 0.2), coat2)
		for _, q in { { 0, -2.9, 0 }, { 2.7, 1.5, -58 }, { -2.7, 1.5, 58 } } do -- the three turned-up brims
			r:add("head", "b", V(6, 2, 0.5), V(q[1], 4.7, q[2]), coat, PLASTIC, if q[1] == 0 then 14 else 0, q[3])
			r:add("head", "b", V(6.1, 0.35, 0.6), V(q[1], 5.7, q[2] + (if q[1] == 0 then 0.2 else 0)), gold, METAL, if q[1] == 0 then 14 else 0, q[3])
		end
		r:add("head", "c", V(1.7, 0.4, 1.7), V(0, 4.9, -3.3), pale, NEON, 76)
		r:add("head", "s", V(0.6, 0.6, 0.6), V(-0.1, 4.9, -3.5), coat)
		for _, s in { -1, 1 } do
			local n = if s < 0 then "L" else "R"
			r:joint("arm" .. n, "body", 4.2 * s, 5.4, 0)
			r:joint("hand" .. n, "arm" .. n, 1.2 * s, -4.8, -0.4)
			r:add("arm" .. n, "s", V(3.4, 2.4, 3.8), V(0.4 * s, 0.5, 0), gold, METAL)
			r:add("arm" .. n, "b", V(2.3, 5, 2.4), V(0.7 * s, -2.2, 0), coat, PLASTIC, 0, 0, 10 * s)
			r:add("hand" .. n, "b", V(3, 1.4, 3), V(0, 0.4, 0), coat2)
			r:add("hand" .. n, "b", V(3.1, 0.35, 3.1), V(0, 1, 0), gold, METAL)
		end
		-- cutlass in the right hand
		r:add("handR", "s", V(1.9, 1.9, 1.9), V(0, -0.9, 0), pale)
		r:add("handR", "c", V(2.8, 0.4, 2.8), V(0, -0.9, -1.4), gold, METAL, 90)
		r:add("handR", "b", V(0.4, 1.6, 6), V(0, -0.9, -4.4), rgb(200, 235, 230), METAL)
		r:add("handR", "b", V(0.4, 1.8, 4), V(0, -0.3, -9), rgb(200, 235, 230), METAL, 14)
		r:add("handR", "b", V(0.45, 0.35, 9), V(0, -1.6, -6), c, NEON, 5)
		-- hook and a soul lantern on the left
		r:add("handL", "c", V(1.8, 1.2, 1.8), V(0, -0.8, 0), rgb(120, 130, 140), METAL)
		r:add("handL", "b", V(0.6, 2.4, 0.6), V(0, -2.2, 0), rgb(200, 210, 215), METAL)
		r:add("handL", "b", V(0.6, 0.6, 2), V(0, -3.4, -0.8), rgb(200, 210, 215), METAL)
		r:add("handL", "b", V(0.6, 1.5, 0.6), V(0, -2.8, -1.7), rgb(200, 210, 215), METAL, 12)
		r:joint("lamp", "handL", 0, -4, -0.8)
		r:add("lamp", "c", V(2, 0.4, 2), V(0, -0.2, 0), gold, METAL)
		r:add("lamp", "s", V(1.8, 2.2, 1.8), V(0, -1.4, 0), c, NEON)
		r:add("lamp", "c", V(2, 0.4, 2), V(0, -2.6, 0), gold, METAL)
	end,
	pose = function(r, a)
		local float = math.sin(a.t * 1.3) * 0.7
		r.pose.body = CF(0, float + 1 + a.w * 1.4 - a.s * 1.4, -a.s * 2) * ang(0.14 * a.w - 0.3 * a.s, math.sin(a.t * 0.8) * 0.14 * (1 - a.w), math.sin(a.t) * 0.03)
		r.pose.head = ang(0.05 * math.sin(a.t * 1.7), math.sin(a.t * 0.7) * 0.22 * (1 - a.w))
		local sword = if a.kind == "line" or a.kind == "slam" then 1 else 0.25
		local lamp = if a.kind == "wave" or a.kind == "flood" then 1 else 0.15
		r.pose.armR = ang(0.5 + (a.w * 2 - a.s * 0.4) * sword, 0, 0.2)
		r.pose.handR = ang(0.55 - 1 * a.s * sword + 0.35 * a.w * sword, 0.15)
		r.pose.armL = ang(0.7 + a.w * 1.5 * lamp, 0, -0.2 - 0.2 * a.w)
		r.pose.handL = ang(-0.4 * lamp * a.w)
		r.pose.lamp = ang(-0.5 - 0.8 * a.w * lamp, 0, math.sin(a.t * 2.3) * 0.25)
		for i = 1, 4 do
			r.pose["m" .. i] = CF(math.sin(a.t * 2.2 + i) * 0.35 * i, 0, 0.35 * i)
		end
	end,
}

-- Build one guardian on its own (also used by the preview tool).
function FightView.build(bossId: string, folder: Instance): any
	local rig = newRig(folder)
	BOSSES[bossId].build(rig, Ui.rgb(Config.Bosses[bossId].color))
	return rig
end
function FightView.pose(rig: any, bossId: string, act: Act, root: CFrame)
	BOSSES[bossId].pose(rig, act)
	rig:solve(root)
end

-- ================================================================ hazards
-- Drawn shapes, in room coordinates. Each hazard owns a folder; `draw` returns false when it is over.
local TEXT = { slam = "LOOK OUT!", line = "SIDESTEP!", wave = "JUMP!", flood = "GET IN THE BUBBLE!" }
FightView.TEXT = TEXT

local function makeHazard(h: any, folder: Instance, centre: Vector3, tint: Color3): any
	local f = Ui.make("Folder", { Name = "Hazard_" .. h.kind, Parent = folder })
	local up = CFrame.Angles(0, 0, math.pi / 2)
	local at = CF(centre + V(h.x, if h.kind == "wave" then 0 else LIFT, h.z))
	local v: any = { h = h, folder = f, hit = false }
	if h.kind == "slam" then
		local zone = part(f, V(0.16, h.r * 2, h.r * 2), DANGER, { Name = "Zone", Shape = Enum.PartType.Cylinder, Material = NEON, Transparency = 0.72 })
		zone.CFrame = at * CF(0, 0.16, 0) * up
		local fill = part(f, V(0.18, 1, 1), DANGER, { Name = "Fill", Shape = Enum.PartType.Cylinder, Material = NEON, Transparency = 0.35 })
		fill.CFrame = at * CF(0, 0.2, 0) * up
		for i = 1, 24 do
			local a = i / 24 * math.pi * 2
			local rim = part(f, V(0.35, 0.4, h.r * math.pi / 12 * 0.6), WHITE, { Name = "Rim", Material = NEON })
			rim.CFrame = at * CF(math.cos(a) * (h.r - 0.18), 0.25, math.sin(a) * (h.r - 0.18)) * CFrame.Angles(0, -a, 0)
		end
		v.draw = function(age: number): boolean
			local k = math.clamp(age / h.warn, 0, 1)
			fill.Size = V(0.18, h.r * 2 * k, h.r * 2 * k)
			local after = (age - h.warn) / 0.3
			if after > 0 then
				fill.Color, fill.Transparency, zone.Transparency = WHITE, math.min(1, 0.1 + after), math.min(1, 0.4 + after)
			end
			return after < 1
		end
	elseif h.kind == "line" then
		-- the lane is endless in Core; here it reaches the room walls
		local c, s = math.cos(h.a), math.sin(h.a)
		local ac, as = math.max(1e-6, math.abs(c)), math.max(1e-6, math.abs(s))
		local toX, toZ = Config.ROOM_X / 2 / ac, Config.ROOM_Z / 2 / as
		local reach = if toX < toZ then toX + h.w * as / ac else toZ + h.w * ac / as -- both edges of the lane reach the wall
		local lane = CFrame.lookAt(at.Position, at.Position + V(c, 0, s))
		local zone = part(f, V(h.w * 2, 0.16, reach * 2), DANGER, { Name = "Zone", Material = NEON, Transparency = 0.72 })
		zone.CFrame = lane * CF(0, 0.16, 0)
		local fill = part(f, V(0.2, 0.18, reach * 2), DANGER, { Name = "Fill", Material = NEON, Transparency = 0.35 })
		fill.CFrame = lane * CF(0, 0.2, 0)
		for _, side in { -1, 1 } do
			local rim = part(f, V(0.35, 0.4, reach * 2), WHITE, { Name = "Rim", Material = NEON })
			rim.CFrame = lane * CF((h.w - 0.18) * side, 0.25, 0)
		end
		local beam = part(f, V(h.w * 2 - 1, 0.4, reach * 2), tint, { Name = "Beam", Material = NEON, Transparency = 1 })
		v.draw = function(age: number): boolean
			fill.Size = V(math.max(0.2, h.w * 2 * math.clamp(age / h.warn, 0, 1)), 0.18, reach * 2)
			local after = (age - h.warn) / 0.35
			if after > 0 then
				local tall = 7 * math.sin(math.min(1, after) * math.pi)
				beam.Size = V(h.w * 2 - 1, 0.4 + tall, reach * 2)
				beam.CFrame = lane * CF(0, 0.2 + tall / 2, 0)
				beam.Transparency, zone.Transparency, fill.Transparency = 0.25 + 0.75 * math.min(1, after), 1, 1
			end
			return after < 1
		end
	elseif h.kind == "flood" then
		local cc = CF(centre + V(0, LIFT, 0))
		local water = part(f, V(Config.ROOM_X, 0.2, Config.ROOM_Z), DANGER, { Name = "Zone", Material = NEON, Transparency = 0.75 })
		water.CFrame = cc * CF(0, 0.12, 0)
		local safe = part(f, V(0.2, h.r * 2, h.r * 2), rgb(90, 255, 230), { Name = "Safe", Shape = Enum.PartType.Cylinder, Material = NEON, Transparency = 0.25 })
		safe.CFrame = at * CF(0, 0.24, 0) * up
		local bubble = part(f, V(h.r * 2, h.r * 2, h.r * 2), rgb(170, 250, 255), { Name = "Bubble", Shape = Enum.PartType.Ball, Material = GLASS, Transparency = 0.62 })
		bubble.CFrame = at
		local shine = part(f, V(1.6, 1.6, 1.6), WHITE, { Name = "Shine", Shape = Enum.PartType.Ball, Material = NEON, Transparency = 0.2 })
		shine.CFrame = at * CF(h.r * 0.45, h.r * 0.7, h.r * 0.3)
		local pole = part(f, V(26, 2.2, 2.2), rgb(120, 255, 235), { Name = "Beacon", Shape = Enum.PartType.Cylinder, Material = NEON, Transparency = 0.55 })
		pole.CFrame = at * CF(0, h.r + 13, 0) * up
		v.draw = function(age: number): boolean
			local k = math.clamp(age / h.warn, 0, 1)
			local after = (age - h.warn) / 0.7
			if after <= 0 then
				water.Transparency = 0.8 - 0.3 * k + 0.08 * math.sin(age * 14)
			else
				local tall = 6 * math.sin(math.min(1, after) * math.pi)
				water.Color, water.Transparency = tint:Lerp(rgb(30, 90, 170), 0.5), 0.35
				water.Size = V(Config.ROOM_X, 0.2 + tall, Config.ROOM_Z)
				water.CFrame = cc * CF(0, 0.12 + tall / 2, 0)
				pole.Transparency = 1
			end
			return after < 1
		end
	else
		local ring = {}
		for i = 1, WAVE_SEGS do
			ring[i] = part(f, V(2, WAVE_H, 1), tint, { Name = "Wave", Material = NEON, Transparency = 1 })
		end
		local core = part(f, V(0.3, 1, 1), tint, { Name = "Core", Shape = Enum.PartType.Cylinder, Material = NEON, Transparency = 0.3 })
		core.CFrame = at * CF(0, 0.45, 0) * up
		v.draw = function(age: number): boolean
			local r = (age - h.warn) * Core.WAVE_SPEED
			if r <= 0 then
				local k = math.clamp(age / h.warn, 0, 1)
				core.Size = V(0.3, 1 + 7 * k, 1 + 7 * k)
				core.Transparency = 0.5 - 0.4 * math.abs(math.sin(age * 12))
				return true
			end
			core.Transparency = 1
			local chord = 2 * (r + 1) * math.tan(math.pi / WAVE_SEGS)
			for i, p in ring do
				local a = i / WAVE_SEGS * math.pi * 2
				local x, z = math.cos(a) * r, math.sin(a) * r
				local inside = math.abs(x) < Config.ROOM_X / 2 and math.abs(z) < Config.ROOM_Z / 2
				p.Transparency = if inside then 0.25 else 1
				if inside then
					p.Size = V(2, WAVE_H, chord)
					p.CFrame = at * CF(x, WAVE_H / 2, z) * CFrame.Angles(0, -a, 0)
				end
			end
			return r <= 41
		end
	end
	return v
end
FightView.makeHazard = makeHazard

-- ================================================================ the fight
function FightView.start(Ctx: any)
	local gui = Ctx.player:WaitForChild("PlayerGui")
	local folder = Ui.make("Folder", { Name = "Guardians", Parent = workspace })
	local Sounds = require(script.Parent:WaitForChild("Sounds")) :: any

	-- ------------------------------------------------------------ screen
	local screen = Ui.make("ScreenGui", { Name = "Fight", ResetOnSpawn = false, DisplayOrder = 6, IgnoreGuiInset = true, Parent = gui })
	local hud = Ui.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = screen })
	local top = Ui.make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 44), Size = UDim2.new(0.52, 0, 0, 96), BackgroundTransparency = 1, Parent = hud },
		{ Ui.make("UISizeConstraint", { MaxSize = Vector2.new(620, 96), MinSize = Vector2.new(330, 96) }) })
	local nameL = Ui.label("", { Size = UDim2.new(1, -96, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, Parent = top })
	local timeL = Ui.label("", { Size = UDim2.fromOffset(90, 28), Position = UDim2.new(1, -90, 0, 0), TextXAlignment = Enum.TextXAlignment.Right, Parent = top })
	local bar = Ui.make("Frame", { Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = rgb(45, 22, 34), ClipsDescendants = true, Parent = top }, { Ui.corner(10) })
	local ghost = Ui.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(255, 235, 160), Parent = bar }, { Ui.corner(10) })
	local fill = Ui.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.RED, Parent = bar }, {
		Ui.corner(10), Ui.make("UIGradient", { Rotation = 90, Color = ColorSequence.new(WHITE, rgb(190, 150, 160)) }),
	})
	Ui.stroke(3).Parent = bar
	local hpL = Ui.label("", { Size = UDim2.new(1, -10, 1, -6), Position = UDim2.fromOffset(5, 3), ZIndex = 3, Parent = bar })
	local pips = {}
	for i = 1, 2 do -- marks where the next phase begins
		pips[i] = Ui.make("Frame", { AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.new(0, 4, 1, 0), BackgroundColor3 = WHITE, ZIndex = 2, Visible = false, Parent = bar })
	end
	local heartsL = Ui.label("", { Position = UDim2.fromOffset(0, 64), Size = UDim2.new(0.6, 0, 0, 30), TextXAlignment = Enum.TextXAlignment.Left, Parent = top })
	local phaseL = Ui.label("", { Position = UDim2.new(0.6, 0, 0, 66), Size = UDim2.new(0.4, 0, 0, 24), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Ui.GOLD, Parent = top })
	local call = Ui.label("", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.1, 142), Size = UDim2.new(0.8, 0, 0, 54), Visible = false, Parent = hud })
	local callScale = Ui.make("UIScale", { Parent = call })
	local flash = Ui.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(255, 30, 30), BackgroundTransparency = 1, Parent = screen })
	local lastTap = 0
	local fightRoom: string? = nil
	local rig: any = nil
	local rigBoss, rigRoom = "", ""
	local rigFolder: any = nil
	local recoil = 0

	local function tap()
		local now = os.clock()
		if fightRoom and now - lastTap >= TAP_GAP then
			lastTap = now
			recoil = 1
			Ctx.act("tap")
			Sounds.play("slash", 0.9 + math.random() * 0.3)
		end
	end
	-- a wide clear strip left of the phone jump button
	local attack = Ui.button("⚔️ HIT", Ui.RED, tap, { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -132, 1, -28), Size = UDim2.fromOffset(132, 74), Parent = hud })
	UserInputService.InputBegan:Connect(function(input, taken)
		if taken or not fightRoom then
			return
		end
		local t, k = input.UserInputType, input.KeyCode
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch or k == Enum.KeyCode.ButtonR2 or k == Enum.KeyCode.ButtonX or k == Enum.KeyCode.F then
			tap()
		end
	end)

	-- result card
	local card = Ui.make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.42), Size = UDim2.new(0.8, 0, 0, 230), BackgroundColor3 = Ui.NAVY, BackgroundTransparency = 0.08, Visible = false, Parent = screen },
		{ Ui.corner(20), Ui.make("UISizeConstraint", { MaxSize = Vector2.new(560, 230) }) })
	local edge = Ui.stroke(5, Ui.GOLD)
	edge.Parent = card
	local cardScale = Ui.make("UIScale", { Parent = card })
	local cTitle = Ui.label("", { Position = UDim2.fromScale(0.05, 0.07), Size = UDim2.fromScale(0.9, 0.3), Parent = card })
	local cLine = Ui.label("", { Position = UDim2.fromScale(0.06, 0.4), Size = UDim2.fromScale(0.88, 0.2), Parent = card })
	local cMore = Ui.label("", { Position = UDim2.fromScale(0.06, 0.64), Size = UDim2.fromScale(0.88, 0.22), TextColor3 = Ui.GOLD, Parent = card })
	local cardId = 0

	local function shout(text: string, color: Color3, time: number?)
		call.Text, call.TextColor3, call.Visible = text, color, true
		callScale.Scale = 1.5
		Ui.tween(callScale, 0.2, { Scale = 1 }, Enum.EasingStyle.Back)
		local mine = os.clock()
		call:SetAttribute("At", mine)
		task.delay(time or 1, function()
			if call:GetAttribute("At") == mine then
				call.Visible = false
			end
		end)
	end

	-- ------------------------------------------------------------ guardian on stage
	local centre = Vector3.zero
	local stage = "gone" -- gone, idle, rise, fight, fall
	local stageT, clock = 0, 0
	local act = { kind = "", age = 9, warn = 1, side = 1 }
	local rage = false

	local function clearRig()
		if rigFolder then
			rigFolder:Destroy()
		end
		rig, rigFolder, rigBoss, rigRoom, stage = nil, nil, "", "", "gone"
	end
	local function setRig(roomId: string, bossId: string, as: string)
		if rigRoom ~= roomId or rigBoss ~= bossId then
			clearRig()
			rigFolder = Ui.make("Folder", { Name = bossId, Parent = folder })
			rig = FightView.build(bossId, rigFolder)
			rigRoom, rigBoss = roomId, bossId
			local cx, cz = Layout.roomCenter(roomId)
			centre = V(cx, Layout.FLOOR, cz)
			rage = false
		end
		stage, stageT = as, 0
	end
	-- a guardian waits asleep in its hall, unless that would cover a board on the back wall
	local function mayIdle(roomId: string): boolean
		local cx, cz = Layout.roomCenter(roomId)
		for _, b in CollectionService:GetTagged("Board") do
			if b:GetAttribute("Room") == roomId and b.CFrame.X < cx - 20 and math.abs(b.CFrame.Z - cz) < 16 then
				return false
			end
		end
		return true
	end

	local embers = part(folder, V(14, 1, 10), WHITE, { Transparency = 1, Name = "Rage" })
	local fire = Ui.make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/fire_main.dds", Enabled = false, Rate = 40, Lifetime = NumberRange.new(0.8, 1.6), Speed = NumberRange.new(6, 12),
		LightEmission = 0.9, Color = ColorSequence.new(rgb(255, 120, 40), rgb(255, 30, 20)), Size = NumberSequence.new(2.4, 0.2), Transparency = NumberSequence.new(0.2, 1), Parent = embers,
	})
	local dustPart = part(folder, V(4, 1, 4), WHITE, { Transparency = 1, Name = "Impact" })
	local dust = Ui.make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds", Enabled = false, Rate = 0, Lifetime = NumberRange.new(0.4, 0.9), Speed = NumberRange.new(12, 26),
		SpreadAngle = Vector2.new(60, 60), Acceleration = V(0, -30, 0), Size = NumberSequence.new(2.6, 0.5), Transparency = NumberSequence.new(0.2, 1), Parent = dustPart,
	})
	local function impact(at: Vector3, color: Color3, count: number)
		dustPart.CFrame = CF(at + V(0, 0.6, 0))
		dust.Color = ColorSequence.new(color)
		dust:Emit(count)
	end

	local shakeT = 0
	local function shake(time: number)
		shakeT = math.max(shakeT, time)
	end

	-- ------------------------------------------------------------ hazards
	local live: { any } = {}
	local function clearHazards()
		for _, v in live do
			v.folder:Destroy()
		end
		live = {}
	end
	-- What you see runs ahead by the connection delay, so a dodge that looks right also is right on the server.
	local function lead(): number
		local ok, ping = pcall(function()
			return Ctx.player:GetNetworkPing()
		end)
		return if ok and type(ping) == "number" then math.clamp(ping, 0, 0.3) else 0
	end

	-- ------------------------------------------------------------ start, update, end
	local shownHp, wantHp = 1, 1
	local starsBefore = 0
	local gone = 0
	local missedStart = false

	local function begin(roomId: string, bossId: string, joined: boolean?)
		fightRoom = roomId
		missedStart = joined == true
		clearHazards()
		cardId += 1
		card.Visible = false
		setRig(roomId, bossId, "rise")
		if rage then
			rage = false
			rig:paint(false)
		end
		fire.Enabled = false
		act.kind, act.age = "", 9
		local boss = Config.Bosses[bossId]
		nameL.Text = boss.name
		shownHp, wantHp, gone = 1, 1, 0
		starsBefore = Ctx.cur("stars")
		fill.Size, ghost.Size = UDim2.fromScale(1, 1), UDim2.fromScale(1, 1)
		hpL.Text, timeL.Text, heartsL.Text = "", "", ""
		for i, p in pips do
			p.Visible = i < #boss.phases
			p.Position = UDim2.fromScale(i / #boss.phases, 0)
		end
		hud.Visible = true
		shout("TAP TO STRIKE!", Ui.GOLD, 1.8)
		shake(0.6)
	end

	local function finish()
		fightRoom = nil
		hud.Visible, call.Visible = false, false
		fire.Enabled = false
		clearHazards()
	end

	local function enrage()
		rage = true
		rig:paint(true)
		fire.Enabled = true
		phaseL.Text = "ENRAGED!"
		shout("ENRAGED!", rgb(255, 90, 50), 1.2)
		Sounds.play("boom", 0.7)
		shake(0.7)
	end

	Ctx.on("ev:fightStart", function(e)
		begin(e.room, e.boss)
	end)
	Ctx.on("lite", function(l)
		local f = l.fight
		if not f then
			-- the fight can also vanish without an end event, for example on a New Voyage
			if fightRoom then
				gone += 1
				if gone >= 4 then
					finish()
					stage, stageT = "fall", 0
				end
			end
			return
		end
		gone = 0
		if fightRoom ~= f.room then
			begin(f.room, f.boss, true)
		end
		wantHp = math.clamp(f.hp / f.max, 0, 1)
		hpL.Text = Format.num(math.max(0, f.hp)) .. " / " .. Format.num(f.max)
		timeL.Text = "⏱ " .. Format.time(f.left)
		timeL.TextColor3 = if f.left < 15 then rgb(255, 110, 90) else WHITE
		heartsL.Text = string.rep("❤️", math.max(0, f.hearts)) .. string.rep("🖤", math.max(0, f.maxHearts - f.hearts))
		local phases = #Config.Bosses[f.boss].phases
		if phases > 1 and f.phase == phases and not rage and rig then
			enrage()
		elseif not rage then
			phaseL.Text = if phases > 1 then `Phase {f.phase}/{phases}` else ""
		end
	end)
	Ctx.on("ev:hazard", function(h)
		if not fightRoom then
			return
		end
		local v = makeHazard(h, folder, centre, BOSSES[rigBoss].wave)
		v.age = (h.age or 0) + lead()
		v.draw(v.age)
		table.insert(live, v)
		act.kind, act.age, act.warn, act.side = h.kind, v.age, h.warn, -act.side
		shout(TEXT[h.kind], if h.kind == "flood" then rgb(120, 255, 235) elseif h.kind == "wave" then rgb(255, 225, 110) else rgb(255, 120, 100), h.warn)
	end)
	Ctx.on("ev:hurt", function(hearts)
		flash.BackgroundTransparency = 0.45
		Ui.tween(flash, 0.45, { BackgroundTransparency = 1 })
		shake(0.45)
		if Ctx.lite.fight then
			heartsL.Text = string.rep("❤️", math.max(0, hearts)) .. string.rep("🖤", math.max(0, Ctx.lite.fight.maxHearts - hearts))
		end
	end)
	Ctx.on("ev:fightEnd", function(e)
		local boss = Config.Bosses[e.boss]
		local room = fightRoom
		finish()
		if rig and rigBoss == e.boss then
			stage, stageT = if e.won then "fall" else "leave", 0
		end
		cardId += 1
		local mine = cardId
		local color = if e.won then Ui.GOLD else rgb(255, 110, 100)
		edge.Color, cTitle.TextColor3 = color, color
		cMore.Text = ""
		if e.won then
			cTitle.Text = "GUARDIAN BEATEN!"
			local region = room and Config.RoomById[room].region or 0
			local kind = room and Config.RoomById[room].kind
			if kind == "den" then
				cLine.Text = `{boss.name} coughs up a cloud of bubbles`
			elseif e.key and region == Ctx.state.voyage + 1 then
				cLine.Text = "You have the voyage key! Set sail at the board"
			elseif region <= Ctx.state.voyage and Config.Regions[region + 1] then
				cLine.Text = `The way to {Config.Regions[region + 1].name} is open`
			else
				cLine.Text = `{boss.name} sinks back into the deep`
			end
		else
			cTitle.Text = if e.why == "time" then "OUT OF TIME" elseif e.why == "left" then "YOU LEFT THE RING" else "KNOCKED OUT"
			cLine.Text = `{boss.name} is still standing`
			cMore.Text = if e.why == "time" then "Raise your cash per second and keep tapping" elseif e.why == "left" then "Stay inside the room until it falls" else "Leave the red zones, jump the waves"
		end
		task.delay(if e.won then 1.1 else 0.3, function()
			if cardId ~= mine then
				return
			end
			card.Visible = true
			cardScale.Scale = 0.3
			Ui.tween(cardScale, 0.45, { Scale = 1 }, Enum.EasingStyle.Back)
			if e.won and not missedStart then
				local n = Ctx.cur("stars") - starsBefore
				if n > 0 then
					cMore.Text = `{Config.Currencies.stars.icon} +{Format.num(n)} {Config.Currencies.stars.name}`
				end
			end
			task.wait(3.6)
			if cardId == mine then
				Ui.tween(cardScale, 0.2, { Scale = 0 })
				task.wait(0.2)
				if cardId == mine then
					card.Visible = false
				end
			end
		end)
	end)

	-- ------------------------------------------------------------ per frame
	local look = 0
	RunService.Heartbeat:Connect(function(dt)
		clock += dt
		look += dt
		if look > 0.5 and not fightRoom and (stage == "gone" or stage == "idle") then
			look = 0
			local near, best = nil :: any, 130
			local root = Ctx.root()
			if root and Ctx.ready then
				local z = root.CFrame.Position.Z
				for _, r in Config.Rooms do
					local d = math.abs(Layout.z(r.piece) - z)
					if r.boss and d < best and Core.roomOpen(Ctx.state, r.id) then
						near, best = r, d
					end
				end
			end
			if near and mayIdle(near.id) then
				if rigRoom ~= near.id then
					setRig(near.id, near.boss, "idle")
				end
			elseif rig then
				clearRig()
			end
		end
		if shakeT > 0 then
			shakeT = math.max(0, shakeT - dt)
			local char = Ctx.player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum then
				local k = math.min(0.6, shakeT)
				hum.CameraOffset = if shakeT > 0 then V(math.sin(clock * 71) * k, math.sin(clock * 83) * k, 0) else Vector3.zero
			end
		end
		for i = #live, 1, -1 do
			local v = live[i]
			v.age += dt
			if not v.hit and v.age >= v.h.warn then
				v.hit = true
				Sounds.play("boom", if v.h.kind == "slam" then 1 else 1.3)
				impact(centre + V(v.h.x, 0, v.h.z), BOSSES[rigBoss].wave, if v.h.kind == "slam" then 26 else 10)
				if v.h.kind == "slam" then
					shake(0.2)
				end
			end
			if not v.draw(v.age) then
				v.folder:Destroy()
				table.remove(live, i)
			end
		end
		if fightRoom then
			shownHp += (wantHp - shownHp) * math.min(1, dt * 14)
			fill.Size = UDim2.fromScale(shownHp, 1)
			local g = ghost.Size.X.Scale
			ghost.Size = UDim2.fromScale(math.max(shownHp, g - dt * 0.18), 1)
		end
		if not rig then
			return
		end
		stageT += dt
		act.age += dt
		recoil = math.max(0, recoil - dt * 7)
		local w, s = 0, 0
		if act.age < act.warn then
			local k = act.age / act.warn
			w = k * k * (3 - 2 * k)
		elseif act.age < act.warn + 0.6 then
			local k = (act.age - act.warn) / 0.6
			w = math.max(0, 1 - k * 8)
			s = math.sin(math.min(1, k * 5 / 2) * math.pi / 2) * (1 - math.max(0, k - 0.35) / 0.65)
		end
		local y, tilt, time = 0, 0, clock
		if stage == "rise" then
			local k = math.min(1, stageT / 0.9)
			y = -22 * (1 - k) ^ 3
			if k >= 1 then
				stage = "fight"
			end
		elseif stage == "idle" then
			y, tilt, time = -1.5, 0.1, clock * 0.45 -- dozing
		elseif stage == "fall" then
			y, tilt, time = -stageT * stageT * 9, math.min(0.5, stageT * 0.4), clock * 3
			if stageT > 1.7 then
				clearRig()
				return
			end
		elseif stage == "leave" then
			y = -math.max(0, stageT - 1.2) ^ 2 * 22
			if stageT > 2.4 then
				clearRig()
				return
			end
		end
		local jitter = if rage then math.sin(clock * 47) * 0.1 else 0
		local base = CFrame.lookAt(centre + V(BOSS_X + jitter - recoil * 0.5, y, 0), centre + V(0, y, 0)) * CFrame.Angles(-tilt, 0, 0)
		FightView.pose(rig, rigBoss, { t = if rage then time * 1.5 else time, w = w, s = s, kind = act.kind, side = act.side }, base)
		embers.CFrame = CF(centre + V(BOSS_X, 1, 0))
	end)
	FightView.debug = { live = function() return live end, attack = attack, card = card, hud = hud, rig = function() return rig, stage, rage end }
end

return FightView
