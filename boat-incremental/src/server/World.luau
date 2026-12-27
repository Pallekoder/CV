--!strict
-- Builds all shared static scenery once at server start. Anything that differs per player is drawn by the client
-- on the tagged parts made here (see docs/ARCHITECTURE.md). The boardwalk itself is the client's.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Layout = require(Shared:WaitForChild("Layout")) :: any
local Kit = require(script.Parent:WaitForChild("WorldKit")) :: any

local World = {}
local M = Enum.Material
local V, C = Vector3.new, CFrame.new
local part, cyl, ball, rgb, shade, yaw = Kit.part, Kit.cyl, Kit.ball, Kit.rgb, Kit.shade, Kit.yaw
local NC = { nc = true }
local WHITE, BLACK, IRON, WOOD = Kit.WHITE, Kit.BLACK, Kit.IRON, Kit.WOOD
local HX, HZ = Config.ROOM_X / 2, Config.ROOM_Z / 2
local WALL_H = 24
local DOOR_W, DOOR_H = 18, 14
local BACK, SIDE = -33, 33 -- board planes: back wall x, side wall z (negative = right-hand wall)
local CANAL_TO = Layout.CANAL_TO
local END = Config.TOTAL

-- wall, floor, cliff materials per region
local MATS = {
	{ M.Slate, M.WoodPlanks, M.Slate }, { M.Sandstone, M.Sandstone, M.Sandstone }, { M.Concrete, M.Sand, M.Limestone }, { M.Ice, M.Snow, M.Glacier },
	{ M.WoodPlanks, M.WoodPlanks, M.Rock }, { M.Basalt, M.Slate, M.Basalt }, { M.SmoothPlastic, M.SmoothPlastic, M.SmoothPlastic }, { M.Cobblestone, M.Slate, M.Slate },
}
local BED = { M.Slate, M.Sandstone, M.Sand, M.Glacier, M.Ground, M.Basalt, M.Salt, M.Mud }

type Room = {
	id: string, r: any, reg: any, o: CFrame, rng: any, accent: Color3, wood: Color3, wall: Color3, floor: Color3,
}

local function folder(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	Kit.into(f)
	return f
end

local function tag(p: BasePart, name: string, attrs: { [string]: any }): BasePart
	p.Name = name
	for k, v in attrs do
		p:SetAttribute(k, v)
	end
	p:AddTag(name)
	return p
end

-- ================================================================ boards
-- pos = centre, look = the way its Front face points
local function boardAt(pos: Vector3, look: Vector3, w: number, h: number, kind: string, room: string, arg: string?, rim: Color3): BasePart
	local cf = CFrame.lookAt(pos, pos + look)
	local p = part(V(w, h, 0.4), cf, Color3.fromRGB(38, 47, 88), nil, { shadow = false })
	tag(p, "Board", { Kind = kind, Room = room, Arg = arg or "" })
	part(V(w + 1.4, h + 1.4, 0.5), cf * C(0, 0, 0.45), rim, M.Wood, { nc = true, shadow = false })
	return p
end

local function board(m: Room, kind: string, arg: string?, pos: Vector3, look: Vector3, w: number, h: number): BasePart
	return boardAt(m.o.Position + pos, look, w, h, kind, m.id, arg, m.wood)
end
local IN_BACK, IN_LEFT, IN_RIGHT = V(1, 0, 0), V(0, 0, -1), V(0, 0, 1)
-- Boards flat against a wall; `at` slides along it. Left and right are as seen walking in.
local function onBack(m: Room, kind: string, arg: string?, at: number, w: number, h: number)
	board(m, kind, arg, V(BACK, 2.4 + h / 2, at), IN_BACK, w, h)
	part(V(1.2, 0.8, w + 3), m.o * C(BACK, 3.6 + h, at), m.accent, M.Neon, NC)
end
local function onLeft(m: Room, kind: string, arg: string?, at: number, w: number, h: number)
	board(m, kind, arg, V(at, 2.4 + h / 2, SIDE), IN_LEFT, w, h)
	part(V(w + 3, 0.8, 1.2), m.o * C(at, 3.6 + h, SIDE), m.accent, M.Neon, NC)
end
local function onRight(m: Room, kind: string, arg: string?, at: number, w: number, h: number)
	board(m, kind, arg, V(at, 2.4 + h / 2, -SIDE), IN_RIGHT, w, h)
	part(V(w + 3, 0.8, 1.2), m.o * C(at, 3.6 + h, -SIDE), m.accent, M.Neon, NC)
end

-- ================================================================ room shell
local function rug(m: Room, x: number, z: number, w: number, d: number, color: Color3)
	part(V(w, 0.12, d), m.o * C(x, 0.06, z), shade(color, 0.7), M.Fabric)
	part(V(w - 1.6, 0.12, d - 1.6), m.o * C(x, 0.12, z), color, M.Fabric)
end

local function disc(m: Room, x: number, z: number, d: number, top: number, color: Color3, mat: Enum.Material?)
	cyl(top, d, m.o * C(x, 0, z), color, mat)
end

-- pit = { x0, x1, z0, z1 } leaves a rectangular hole in the floor
local function shell(m: Room, pit: { number }?)
	local mats = MATS[m.r.region]
	local o, rng = m.o, m.rng
	if pit then
		local x0, x1, z0, z1 = pit[1], pit[2], pit[3], pit[4]
		part(V(x0 + HX, 3, 2 * HZ), o * C((x0 - HX) / 2, -1.5, 0), m.floor, mats[2])
		part(V(HX - x1, 3, 2 * HZ), o * C((x1 + HX) / 2, -1.5, 0), m.floor, mats[2])
		part(V(x1 - x0, 3, z0 + HZ), o * C((x0 + x1) / 2, -1.5, (z0 - HZ) / 2), m.floor, mats[2])
		part(V(x1 - x0, 3, HZ - z1), o * C((x0 + x1) / 2, -1.5, (z1 + HZ) / 2), m.floor, mats[2])
		part(V(x1 - x0, 1, z1 - z0), o * C((x0 + x1) / 2, -2, (z0 + z1) / 2), shade(m.floor, 0.5), mats[2])
	else
		part(V(2 * HX, 3, 2 * HZ), o * C(0, -1.5, 0), m.floor, mats[2])
	end
	-- walls with a glowing line
	part(V(2, WALL_H, 2 * HZ), o * C(-HX + 0, WALL_H / 2, 0) * C(-0.4, 0, 0), m.wall, mats[1])
	part(V(0.4, 0.5, 2 * HZ - 4), o * C(-HX + 0.8, 20.5, 0), m.accent, M.Neon, NC)
	for _, s in { -1, 1 } do
		part(V(2 * HX, WALL_H, 2), o * C(0, WALL_H / 2, s * (HZ - 1)), m.wall, mats[1])
		part(V(2 * HX - 4, 0.5, 0.4), o * C(0, 20.5, s * (HZ - 2.1)), m.accent, M.Neon, NC)
		-- facade either side of the door
		local w = HZ - DOOR_W / 2
		local cz = s * (DOOR_W / 2 + w / 2)
		part(V(2, WALL_H, w), o * C(HX - 1.6, WALL_H / 2, cz), m.wall, mats[1])
		part(V(0.6, 3, w), o * C(HX - 0.6, 1.5, cz), shade(m.wall, 0.55), mats[1], NC)
		part(V(0.5, 7, 9), o * C(HX - 0.7, 10, cz), m.wood, M.Wood, NC)
		part(V(0.6, 5.4, 7.4), o * C(HX - 0.6, 10, cz), shade(m.accent, 1.1), M.Neon, { nc = true, t = 0.15 })
		part(V(0.7, 5.4, 0.7), o * C(HX - 0.5, 10, cz), m.wood, M.Wood, NC)
		part(V(2.4, WALL_H + 1, 2.4), o * C(HX - 1.3, WALL_H / 2, s * (HZ - 1.4)), m.wood, M.Wood)
		part(V(2.2, DOOR_H + 1.5, 1.6), o * C(HX - 1.2, DOOR_H / 2 + 0.5, s * (DOOR_W / 2 + 0.8)), m.wood, M.Wood)
		local lamp = ball(2, o * C(HX - 0.4, 13, s * (DOOR_W / 2 + 4)), Color3.fromRGB(255, 225, 150), M.Neon, NC)
		Kit.light(lamp, Color3.fromRGB(255, 215, 150), 22, 1)
		-- rock shoulders so the room sits inside the cliff
		for i = 0, 1 do
			local h = rng.f(7, 14)
			part(V(rng.f(16, 24), h, rng.f(9, 13)), o * C(-14 + i * 32 - rng.f(0, 6), WALL_H + h / 2 - 2, s * (HZ - 3)) * yaw(rng.f(-0.12, 0.12)), rgb(m.reg.rock, rng.f(0.85, 1.12)), mats[3])
		end
	end
	part(V(2, WALL_H - DOOR_H, DOOR_W), o * C(HX - 1.6, (WALL_H + DOOR_H) / 2, 0), m.wall, mats[1])
	part(V(3, 2, 2 * HZ + 1), o * C(HX - 1.6, WALL_H + 0.6, 0), m.wood, M.Wood)
	-- towering rock behind
	for i = -1, 1 do
		local h = rng.f(36, 54)
		part(V(16, h, 27), o * C(-HX - 9.5 - rng.f(0, 3), h / 2 - 4, i * 24) * yaw(rng.f(-0.06, 0.06)), rgb(m.reg.rock, rng.f(0.75, 1)), mats[3])
	end
	-- ceiling beams and hanging lamps
	for i = -1, 1 do
		part(V(1.8, 1.8, 2 * HZ - 2), o * C(i * 20, WALL_H - 0.4, 0), m.wood, M.Wood)
	end
	for _, s in { -1, 1 } do
		part(V(3, 0.6, 3), o * C(0, WALL_H - 1.6, s * 17), m.wood, M.Wood, NC)
		local g = ball(2.4, o * C(0, WALL_H - 2.8, s * 17), Color3.fromRGB(255, 232, 170), M.Neon, NC)
		Kit.light(g, Color3.fromRGB(255, 225, 180), 42, 1.1)
	end
	-- header sign over the door and the door itself, both facing the canal
	boardAt(o.Position + V(HX - 0.25, 19, 0), V(1, 0, 0), 24, 6.4, "sign", m.id, m.r.name, m.accent)
	local door = part(V(DOOR_W, DOOR_H, 1.2), CFrame.lookAt(o.Position + V(HX - 1.6, DOOR_H / 2, 0), o.Position + V(HX + 10, DOOR_H / 2, 0)), shade(m.wood, 0.72), M.WoodPlanks)
	tag(door, "RoomDoor", { Room = m.id })
	part(V(3.4, 0.14, DOOR_W), o * C(HX - 1.7, 0.02, 0), m.accent, nil)
end

-- region props in the chosen corners: 1 back-left, 2 back-right, 3 front-left, 4 front-right
local function corners(m: Room, list: { number }, s: number)
	for _, i in list do
		local x = if i <= 2 then -28 else 25
		local z = if i % 2 == 1 then 28.5 else -28.5
		Kit.prop(m.r.region, m.o * C(x + m.rng.f(-1, 1), 0, z), s, m.rng)
	end
end

-- Flat glowing border whose inner edge is `half` from the centre, with blocks on the corners.
local function border(m: Room, half: number, color: Color3)
	Kit.frame(m.o, 2 * half + 2, 2 * half + 2, 1, 0.35, color, M.Neon)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part(V(2.4, 2.4, 2.4), m.o * C(sx * (half + 0.5), 1.2, sz * (half + 0.5)), shade(color, 1.15), M.Neon)
		end
	end
end

local function crane(m: Room)
	local yel, o = Color3.fromRGB(255, 190, 50), m.o * C(-28, 0, 26)
	part(V(6, 1.2, 6), o * C(0, 0.6, 0), IRON, M.DiamondPlate)
	part(V(2.4, 19, 2.4), o * C(0, 10, 0), yel, M.Metal)
	for i = 0, 3 do
		part(V(2.5, 0.8, 2.5), o * C(0, 3.5 + i * 4.4, 0), BLACK, nil, NC)
	end
	part(V(4, 3.6, 4), o * C(0, 14, 0), yel, M.Metal)
	part(V(4.2, 1.8, 3), o * C(0, 14.4, 0), Color3.fromRGB(150, 220, 255), M.Glass, NC)
	-- jib swings out over the pit
	local a = o * C(0, 18.6, 0) * yaw(math.rad(42))
	part(V(24, 1.5, 1.5), a * C(9, 0, 0), yel, M.Metal, NC)
	part(V(5, 2.6, 3), a * C(-4, -0.4, 0), IRON, M.Metal, NC)
	part(V(0.3, 8, 0.3), a * C(19, -4, 0), BLACK, nil, NC)
	part(V(3.6, 3.2, 3.6), a * C(19, -9.4, 0), WOOD, M.WoodPlanks, NC)
	part(V(3.8, 0.7, 3.8), a * C(19, -9.4, 0), m.accent, M.Neon, NC)
end

-- ================================================================ interiors by kind
local build: { [string]: (Room) -> () } = {}

function build.salvage(m: Room)
	shell(m)
	local dirt = rgb(m.reg.rock, 0.62):Lerp(Color3.fromRGB(128, 82, 48), 0.55)
	part(V(44, 0.16, 44), m.o * C(0, 0.08, 0), dirt, M.Ground)
	border(m, 22, m.accent)
	local rng = m.rng
	for _ = 1, 7 do -- half-buried mounds
		local a, d = rng.f(0, 6.28), rng.f(6, 19)
		cyl(rng.f(0.35, 0.7), rng.f(4, 8), m.o * C(math.cos(a) * d, 0.1, math.sin(a) * d), shade(dirt, rng.f(0.8, 1.25)), M.Ground, NC)
	end
	for i = 1, 6 do -- wreckage poking out
		local a, d = i * 1.05 + rng.f(0, 0.6), rng.f(9, 19)
		local cf = m.o * C(math.cos(a) * d, 0.4, math.sin(a) * d) * CFrame.Angles(rng.f(-0.5, 0.5), rng.f(0, 6), rng.f(-0.6, 0.6))
		if i % 3 == 0 then
			ball(rng.f(1.6, 2.6), cf, m.accent, M.Neon, NC)
		elseif i % 3 == 1 then
			part(V(2.4, 2.4, 2.4), cf, WOOD, M.WoodPlanks, NC)
		else
			part(V(0.8, 5, 1.2), cf, IRON, M.CorrodedMetal, NC)
		end
	end
	onLeft(m, "zoneTable", m.r.zone, 0, 24, 14)
	onRight(m, "zoneBuffs", m.r.zone, 0, 24, 14)
	onBack(m, "zoneUpgrades", m.r.zone, 0, 24, 13)
	crane(m)
	Kit.crate(m.o * C(-28, 0, -28), 5, m.wood)
	Kit.crate(m.o * C(-28.5, 5, -28.5) * yaw(0.3), 3.6, shade(m.wood, 0.85))
	Kit.crate(m.o * C(-22.5, 0, -28.5) * yaw(-0.2), 3.8, shade(m.wood, 1.1))
	Kit.crate(m.o * C(26, 0, 28.5) * yaw(0.2), 4.4, m.wood)
	corners(m, { 4 }, 0.75)
end

function build.board(m: Room) -- harbour office
	shell(m)
	onBack(m, "upgrades", nil, 0, 24, 14)
	local gold = Color3.fromRGB(255, 214, 70)
	Kit.frame(m.o * C(-14, 0, 0), 20, 26, 1, 0.3, WHITE, M.Neon)
	part(V(18, 0.2, 24), m.o * C(-14, 0.1, 0), gold, nil)
	rug(m, 14, 0, 30, 10, rgb({ 200, 50, 60 }))
	for _, s in { -1, 1 } do -- clerks' desks
		local d = m.o * C(-8, 0, s * 24)
		part(V(16, 0.8, 6), d * C(0, 3.6, 0), m.wood, M.Wood)
		part(V(15, 3.2, 1), d * C(0, 1.6, 2), shade(m.wood, 0.7), M.Wood)
		part(V(1, 3.2, 5), d * C(-7, 1.6, 0), shade(m.wood, 0.7), M.Wood)
		part(V(1, 3.2, 5), d * C(7, 1.6, 0), shade(m.wood, 0.7), M.Wood)
		part(V(3.4, 2.4, 0.4), d * C(-3, 5.4, 0) * yaw(0.2), BLACK, nil, NC)
		part(V(2.4, 0.3, 3), d * C(3, 4.15, 0), WHITE, nil, NC)
		cyl(1.2, 1, d * C(5.5, 4, 1), m.accent, M.Neon, NC)
		-- filing shelves
		part(V(18, 13, 2), m.o * C(-6, 6.5, s * 32.6), shade(m.wood, 0.55), M.Wood)
		for i = 0, 8 do
			part(V(4.6, 3, 0.6), m.o * C(-11.6 + (i % 3) * 5.6, 3 + math.floor(i / 3) * 4, s * 31.4), rgb(({ { 90, 190, 255 }, { 255, 190, 80 }, { 120, 220, 130 } })[(i * 5 + 1) % 3 + 1]), nil, NC)
		end
	end
	-- big ship's wheel on the left, clock on the right
	for i = 0, 3 do
		part(V(9, 0.8, 0.8), m.o * C(16, 11, 32.8) * CFrame.Angles(0, 0, i * math.pi / 4), m.wood, M.Wood, NC)
	end
	part(V(1, 6.4, 6.4), m.o * C(16, 11, 33.2) * yaw(math.pi / 2), shade(m.wood, 0.75), M.Wood, { nc = true, shape = "cyl" })
	part(V(1.6, 2, 2), m.o * C(16, 11, 32.8) * yaw(math.pi / 2), gold, M.Metal, { nc = true, shape = "cyl" })
	part(V(1, 8, 8), m.o * C(16, 11, -33.2) * yaw(math.pi / 2), WHITE, nil, { nc = true, shape = "cyl" })
	part(V(0.6, 3.4, 0.6), m.o * C(16, 12.4, -32.6), BLACK, nil, NC)
	part(V(2.4, 0.6, 0.6), m.o * C(17, 11, -32.6), BLACK, nil, NC)
	corners(m, { 1, 2, 3, 4 }, 0.75)
end

function build.field(m: Room)
	shell(m)
	if m.id == "fuel" then
		local cyan = Color3.fromRGB(70, 235, 255)
		part(V(52, 0.14, 52), m.o * C(0, 0.07, 0), Color3.fromRGB(74, 80, 98), M.DiamondPlate)
		border(m, 25, cyan)
		for i = -2, 2 do
			part(V(3, 0.05, 40), m.o * C(i * 9, 0.16, 0) * yaw(0.5), Color3.fromRGB(92, 100, 120), nil, NC)
		end
		onBack(m, "upgrades", nil, 0, 24, 14)
		local cols = { { 235, 80, 60 }, { 60, 150, 240 }, { 255, 190, 50 }, { 90, 200, 110 } }
		for i = 0, 9 do -- barrel heap, back left
			local lvl = if i < 6 then 0 elseif i < 9 then 1 else 2
			local j = if i < 6 then i else i - 6
			local x = -31 + (j % 2) * 3.4 + lvl * 0.6
			local z = if lvl == 2 then 28 else 31.5 - math.floor(j / 2) * 3.5 - lvl * 1.6
			Kit.barrel(m.o * C(x, lvl * 4, z), 1, rgb(cols[i % 4 + 1]))
		end
		-- storage tank and pump, back right
		cyl(13, 7.5, m.o * C(-29.5, 0, -29.5), WHITE, M.Metal)
		cyl(1.2, 8, m.o * C(-29.5, 9, -29.5), cyan, M.Neon, NC)
		cyl(1.2, 8, m.o * C(-29.5, 3, -29.5), rgb({ 235, 80, 60 }), nil, NC)
		for _, s in { -1, 1 } do
			local p = m.o * C(8 * s, 0, -30.5)
			part(V(4, 7.5, 3), p * C(0, 3.75, 0), rgb({ 235, 80, 60 }), M.Metal)
			part(V(3, 2.2, 0.4), p * C(0, 5.6, 1.6), Color3.fromRGB(190, 250, 255), M.Neon, NC)
			part(V(4.6, 1, 3.6), p * C(0, 7.8, 0), WHITE, nil, NC)
		end
		part(V(44, 2, 2), m.o * C(-4, 16, 33) , IRON, M.Metal, { nc = true, shape = "cyl" })
		part(V(44, 1.2, 1.2), m.o * C(-4, 13.4, 33), cyan, M.Neon, { nc = true, shape = "cyl" })
		corners(m, { 3, 4 }, 0.7)
	elseif m.id == "gems" then
		local green = Color3.fromRGB(110, 170, 80)
		part(V(50, 0.14, 48), m.o * C(0, 0.07, -5.5), green, M.Grass)
		for slot = 1, 16 do -- same grid as stepField in Core
			local x, z = -18 + (slot - 1) % 4 * 12, -22 + math.floor((slot - 1) / 4) * 11
			disc(m, x, z, 8.6, 0.35, Color3.fromRGB(240, 205, 140), M.Limestone)
			disc(m, x, z, 7, 0.5, Color3.fromRGB(96, 62, 44), M.Ground)
		end
		onBack(m, "upgrades", nil, -2, 24, 14)
		-- fountain bed at the left with a giant crystal cluster
		local f = m.o * C(0, 0, 27)
		part(V(34, 1.6, 8), f * C(0, 0.8, 0), Color3.fromRGB(240, 205, 140), M.Limestone)
		part(V(32, 0.4, 6), f * C(0, 1.7, 0), shade(green, 0.8), M.Grass, NC)
		for i = 0, 6 do
			local c = rgb(({ { 90, 220, 255 }, { 190, 120, 255 }, { 255, 120, 200 } })[i % 3 + 1])
			local h = m.rng.f(4, 10)
			part(V(2.2, h, 2.2), f * C(-13.5 + i * 4.5, 1 + h * 0.4, m.rng.f(-1, 1)) * CFrame.Angles(m.rng.f(-0.25, 0.25), 0.78, m.rng.f(-0.3, 0.3)), c, M.Neon, { nc = true, t = 0.1 })
		end
		-- vine trellis on the right
		for i = 0, 5 do
			part(V(0.7, 13, 0.7), m.o * C(-20 + i * 8, 6.5, -33), m.wood, M.Wood, NC)
			ball(m.rng.f(3.5, 5), m.o * C(-20 + i * 8, m.rng.f(5, 13), -32.6), shade(green, m.rng.f(0.8, 1.2)), M.Grass, NC)
		end
		part(V(42, 0.7, 0.7), m.o * C(0, 8, -33), m.wood, M.Wood, NC)
		part(V(42, 0.7, 0.7), m.o * C(0, 13, -33), m.wood, M.Wood, NC)
		corners(m, { 1, 3 }, 0.8)
	else -- echo graveyard
		part(V(50, 0.14, 50), m.o * C(0, 0.07, 0), Color3.fromRGB(58, 62, 78), M.Ground)
		border(m, 25, m.accent)
		disc(m, 0, 0, 20, 0.22, shade(m.accent, 0.35), M.Slate)
		disc(m, 0, 0, 17, 0.28, Color3.fromRGB(50, 52, 70), M.Slate)
		-- iron fence outside the ring, open at the door and at each board
		local function fence(x: number, z: number, len: number, turn: boolean)
			local cf = m.o * C(x, 0, z) * yaw(if turn then math.pi / 2 else 0)
			part(V(len, 0.4, 0.4), cf * C(0, 1.2, 0), BLACK, M.Metal, NC)
			part(V(len, 0.4, 0.4), cf * C(0, 3.4, 0), BLACK, M.Metal, NC)
			local n = math.floor(len / 3.5)
			for i = 0, n do
				part(V(0.4, 4.6, 0.4), cf * C(-len / 2 + i * len / n, 2.3, 0), BLACK, M.Metal, NC)
			end
		end
		for _, s in { -1, 1 } do
			fence(17, 27.2 * s, 15, false)
			fence(-19, 27.2 * s, 12, false)
			fence(27.2, 18 * s, 14, true)
		end
		onBack(m, "upgrades", nil, 0, 24, 14)
		onLeft(m, "rite", nil, 0, 20, 12)
		-- 25 broken hulls: a double row on the right, the rest round the back and left corners
		local spots = {}
		for i = 0, 14 do
			table.insert(spots, { -28 + (i % 8) * 7.4 + (if i >= 8 then 3.7 else 0), if i < 8 then -32 else -29 })
		end
		for i = 0, 4 do
			table.insert(spots, { -31.5 + (i % 3) * 5.6 + (if i >= 3 then 2.8 else 0), if i < 3 then 32 else 29 })
		end
		for i = 0, 4 do
			table.insert(spots, { 15.5 + (i % 3) * 5.6 + (if i >= 3 then 2.8 else 0), if i < 3 then 32 else 29 })
		end
		for i, p in spots do
			local h = m.rng.f(4.5, 6.5)
			local cf = m.o * C(p[1], h / 2 - 0.4, p[2]) * CFrame.Angles(0, if p[2] > 0 then math.pi else 0, m.rng.f(-0.18, 0.18))
			local w = part(V(2.6, h, 2.4), cf, rgb({ 120, 104, 110 }, m.rng.f(0.8, 1.15)), M.WoodPlanks, { shape = "wedge", nc = true })
			tag(w, "Wreck", { Index = i })
		end
		for _, z in { -17, 17 } do
			Kit.ghostLamp(m.o * C(-30, 0, z), 1, m.rng)
		end
	end
end

-- A gem cluster on a pale rock, about 6 tall
local function crystals(cf: CFrame, s: number, color: Color3, rng: any)
	for i = -1, 1 do
		local h = (if i == 0 then 6.5 else 4) * s * rng.f(0.85, 1.15)
		part(V(1.7 * s, h, 1.7 * s), cf * C(i * 1.5 * s, h * 0.42, (i % 2) * 0.5) * CFrame.Angles(rng.f(-0.15, 0.15), 0.78, -i * 0.38), shade(color, 1 + i * 0.14), if i == 0 then M.Neon else M.Glass, NC)
	end
	part(V(5.4 * s, 1.3 * s, 3 * s), cf * C(0, 0.4 * s, 0) * yaw(rng.f(-0.4, 0.4)), Color3.fromRGB(206, 200, 214), M.Slate, NC)
end

function build.tree(m: Room) -- shipyard loft: ribbed like the inside of an upturned hull
	shell(m)
	local tree = Config.Trees[m.r.tree]
	local depth, o, rng = Layout.tileDepth(m.r.tree), m.o, m.rng
	local glow, warm = Color3.fromRGB(255, 216, 110), Color3.fromRGB(214, 170, 116)
	local timber = shade(m.wood, 0.72):Lerp(WOOD, 0.4)
	local function rowX(row: number): number
		return (Layout.tile(m.r.tree, 2, row))
	end
	-- warm paving, then a second, paler floor from row 6 on; all level
	local split = if tree.rows >= 6 then (rowX(5) + rowX(6)) / 2 else -32
	part(V(31 - split, 0.12, 66), o * C((31 + split) / 2, 0.06, 0), warm, M.Pavement)
	if split > -32 then
		part(V(split + 33, 0.12, 66), o * C((split - 33) / 2, 0.06, 0), rgb(m.reg.floor):Lerp(WHITE, 0.45), M.Marble)
		part(V(0.9, 0.2, 66), o * C(split, 0.1, 0), timber, M.Wood)
	end
	for _, n in tree.nodes do
		local x, z = Layout.tile(m.r.tree, n.col, n.row)
		local t = part(V(depth, 0.5, Layout.TILE[2]), o * C(x, 0.25, z), Color3.fromRGB(70, 78, 110), nil)
		tag(t, "TreeTile", { Node = n.id })
		if n.row > 1 then
			local px = rowX(n.row - 1)
			part(V(px - x - depth + 0.2, 0.3, 3), o * C((x + px) / 2, 0.15, z), m.accent, M.Neon)
			-- a rope rail before a row that needs a passage; it never collides, the tile itself stays locked
			if n.col == 2 and n.piece then
				local rx = (x + px) / 2
				for i = -2, 2 do
					cyl(3, 0.7, o * C(rx, 0, i * 12), timber, M.Wood, NC)
				end
				part(V(48, 0.45, 0.45), o * C(rx, 2.6, 0) * yaw(math.pi / 2), glow, M.Fabric, { nc = true, shape = "cyl" })
				local sign = board(m, "sign", `REACH PASSAGE {n.piece}`, V(rx, 5, 0), IN_BACK, 16, 2.6)
				sign.CanCollide = false
			end
		end
	end
	for _, s in { -1, 1 } do
		for i = 0, 4 do -- ribs with a knee curving into the roof
			local x = -30 + i * 15
			part(V(1.8, 18, 2), o * C(x, 9, s * 32.6) , timber, M.Wood, NC)
			part(V(1.6, 11, 1.6), o * C(x, 20, s * 29.6) * CFrame.Angles(-s * 0.68, 0, 0), timber, M.Wood, NC)
		end
		part(V(64, 1.2, 1.4), o * C(-1, 5, s * 33), timber, M.Wood, NC)
		for i = 0, 3 do -- tall round-topped windows between the ribs
			local w = o * C(-22.5 + i * 15, 0, s * 33.7)
			part(V(5, 7.5, 0.5), w * C(0, 10.6, 0), glow, M.Neon, NC)
			part(V(0.5, 5, 5), w * C(0, 14.3, 0) * yaw(math.pi / 2), glow, M.Neon, { nc = true, shape = "cyl" })
			part(V(0.5, 10, 0.8), w * C(0, 11.8, 0), timber, M.Wood, NC)
			part(V(5.2, 0.5, 0.8), w * C(0, 12, 0), timber, M.Wood, NC)
		end
		for i = 0, 2 do
			local c = rgb(({ { 60, 220, 190 }, { 170, 90, 255 }, { 255, 90, 210 } })[(i + (if s > 0 then 1 else 0)) % 3 + 1])
			crystals(o * C(-26 + i * 24, 0, s * 29.5), rng.f(0.8, 1.15), c, rng)
		end
		-- ship's lanterns on lines from the beams
		for i = 0, 3 do
			local y = 15 + (i % 2) * 2.4
			local l = o * C(if i < 2 then -20 else 20, y, s * (if i % 2 == 0 then 25.5 else 9))
			part(V(0.25, 23 - y, 0.25), l * C(0, (23 - y) / 2, 0), BLACK, nil, NC)
			cyl(1.1, 2.9, l * C(0, 0.9, 0), IRON, M.Metal, NC)
			part(V(1.9, 2.2, 1.9), l, glow, M.Neon, NC)
		end
		-- a hull on the slips
		local b = o * C(-14, 0, s * 29)
		part(V(9, 2.2, 2.6), b * C(-1, 2, 0), Color3.fromRGB(40, 70, 140), nil)
		part(V(2.6, 2.2, 4), b * C(5.5, 2, 0) * yaw(-math.pi / 2) * CFrame.Angles(0, 0, math.pi), Color3.fromRGB(40, 70, 140), nil, { nc = true, shape = "wedge" })
		part(V(12, 0.5, 2.9), b * C(0.5, 3.2, 0), glow, nil, NC)
		part(V(4, 1.6, 2), b * C(-1.6, 4.2, 0), WHITE, nil, NC)
		part(V(10, 0.9, 3), b * C(0, 0.45, 0), timber, M.Wood)
	end
	-- sea chart under the name board
	board(m, "sign", m.r.name, V(BACK, 15, 0), IN_BACK, 24, 6.4)
	part(V(0.5, 7.4, 22), o * C(-33.4, 6.4, 0), Color3.fromRGB(240, 220, 170), M.Fabric, NC)
	for i = -2, 2 do
		part(V(0.6, 1.4 + (i * i) % 3, 3), o * C(-33.3, 6 + (i % 2) * 1.6, i * 4) * CFrame.Angles(i * 0.5, 0, 0), Color3.fromRGB(110, 170, 120), nil, NC)
	end
end

function build.ranks(m: Room)
	shell(m)
	rug(m, 6, 0, 46, 14, m.accent:Lerp(rgb({ 200, 40, 70 }), 0.6))
	local red, gold = rgb({ 226, 58, 74 }), rgb({ 255, 200, 60 })
	local o = m.o * C(-24, 0, 0)
	part(V(13, 1, 26), o * C(0, 0.5, 0), shade(m.wood, 0.7), M.Wood)
	part(V(8, 15, 20), o * C(-1, 8.5, 0), red, nil)
	part(V(8.6, 1, 21), o * C(-1, 1.5, 0), gold, M.Metal, NC)
	part(V(8.6, 1, 21), o * C(-1, 15.8, 0), gold, M.Metal, NC)
	for _, s in { -1, 1 } do
		cyl(15, 2.2, o * C(3, 1, s * 10), gold, M.Metal, NC)
		ball(3, o * C(3, 17, s * 10), m.accent, M.Neon, NC)
	end
	part(V(0.8, 10.4, 16.4), o * C(3, 9.6, 0), gold, M.Metal, NC)
	local pos = o.Position + V(3.7, 9.6, 0)
	local screen = part(V(15, 9, 0.6), CFrame.lookAt(pos, pos + V(1, 0, 0)), Color3.fromRGB(26, 30, 60), nil, { shadow = false })
	tag(screen, "RankMachine", { Room = m.id })
	part(V(3, 1, 12), o * C(4, 3.6, 0), shade(red, 0.7), nil, NC)
	for i = -1, 1 do
		cyl(0.7, 2, o * C(4.4, 4, i * 4), rgb(({ { 90, 220, 110 }, { 255, 220, 80 }, { 90, 190, 255 } })[i + 2]), M.Neon, NC)
	end
	-- lever
	part(V(1.4, 1.4, 3), o * C(0, 8, 11), IRON, M.Metal, NC)
	part(V(0.9, 7, 0.9), o * C(0.6, 11, 12.2) * CFrame.Angles(0, 0, -0.2), IRON, M.Metal, NC)
	ball(2.4, o * C(1.3, 14.8, 12.2), red, nil, NC)
	-- captain's hat on top
	cyl(1, 9, o * C(-1, 16.3, 0), BLACK, nil, NC)
	cyl(2.4, 8, o * C(-1, 17.3, 0), WHITE, nil, NC)
	cyl(1.2, 10, o * C(-1, 19.4, 0), WHITE, nil, NC)
	part(V(0.6, 2, 2), o * C(3.2, 18.5, 0), gold, M.Neon, NC)
	onLeft(m, "ranks", m.r.pool, 2, 24, 14)
	if m.r.board then
		onRight(m, "upgrades", nil, 2, 24, 14)
	else -- crew bunks and lockers
		for i = 0, 3 do
			local b = m.o * C(-16 + i * 10, 0, -31.5)
			part(V(8, 11, 3.4), b * C(0, 5.5, 0), shade(rgb(m.reg.accent), 0.65), M.Metal)
			part(V(3.5, 9.6, 0.3), b * C(-1.9, 5.5, 1.8), shade(rgb(m.reg.accent), 0.85), M.Metal, NC)
			part(V(3.5, 9.6, 0.3), b * C(1.9, 5.5, 1.8), shade(rgb(m.reg.accent), 0.85), M.Metal, NC)
			part(V(2, 0.4, 0.4), b * C(-1.9, 8.6, 2), WHITE, nil, NC)
			part(V(2, 0.4, 0.4), b * C(1.9, 8.6, 2), WHITE, nil, NC)
		end
	end
	for _, s in { -1, 1 } do -- waiting benches
		part(V(12, 0.8, 3), m.o * C(20, 2, s * 14), m.wood, M.Wood)
		part(V(10, 1.6, 1.6), m.o * C(20, 0.8, s * 14), IRON, M.Metal)
	end
	corners(m, { 1, 2, 3, 4 }, 0.75)
end

local function shopkeeper(cf: CFrame, coat: Color3) -- a round seal in a waistcoat, facing +X
	cyl(3.4, 3.8, cf, Color3.fromRGB(110, 124, 150))
	cyl(1.6, 4, cf * C(0, 0.8, 0), coat, nil, NC)
	ball(3.6, cf * C(0, 4.4, 0), Color3.fromRGB(122, 138, 166), nil, NC)
	ball(1.7, cf * C(1.5, 3.9, 0), Color3.fromRGB(226, 226, 232), nil, NC)
	ball(0.7, cf * C(2.3, 4.3, 0), BLACK, nil, NC)
	for _, s in { -1, 1 } do
		ball(0.65, cf * C(1.45, 5, s * 0.85), BLACK, nil, NC)
	end
	cyl(0.4, 4.2, cf * C(0, 5.8, 0), BLACK, nil, NC)
	cyl(1.5, 2.8, cf * C(0, 6.1, 0), coat, nil, NC)
end

function build.merchant(m: Room)
	shell(m)
	local cols = { m1 = { 235, 70, 70 }, m2 = { 70, 160, 110 }, m3 = { 255, 90, 170 } }
	local col = rgb(cols[m.r.stock])
	rug(m, 12, 0, 34, 16, col)
	rug(m, -4, 24, 18, 12, m.accent)
	rug(m, -4, -24, 18, 12, m.accent)
	board(m, "merchant", m.r.stock, V(-25, 10, 0), IN_BACK, 24, 12)
	-- stall around the board
	part(V(12, 0.8, 34), m.o * C(-20, 0.4, 0), shade(m.wood, 0.7), M.WoodPlanks)
	part(V(3, 3.2, 26), m.o * C(-16, 1.7, 0), m.wood, M.WoodPlanks)
	part(V(4, 0.6, 27), m.o * C(-16, 3.6, 0), shade(m.wood, 1.25), M.Wood)
	for _, s in { -1, 1 } do
		cyl(18.5, 1.3, m.o * C(-14.5, 0, s * 16.5), WHITE)
		cyl(20, 1.3, m.o * C(-25.5, 0, s * 16.5), WHITE)
	end
	for i = 0, 8 do -- striped awning, sloping to the front with a scalloped edge
		local c = if i % 2 == 0 then col else WHITE
		local z = -16.8 + i * 4.2
		part(V(14.5, 0.6, 4.2), m.o * C(-19.6, 18.9, z) * CFrame.Angles(0, 0, -0.16), c, M.Fabric, NC)
		cyl(0.6, 4.2, m.o * C(-12.8, 17.6, z) * CFrame.Angles(0, 0, math.pi / 2), c, M.Fabric, NC)
	end
	shopkeeper(m.o * C(-19, 0.8, 14.5), col)
	for i = 0, 5 do -- goods on the counter
		local c = rgb(({ { 255, 210, 70 }, { 90, 200, 255 }, { 190, 110, 250 } })[i % 3 + 1])
		local cf = m.o * C(-16, 3.9, -11 + i * 4.4)
		if i % 2 == 0 then
			ball(1.3, cf * C(0, 0.65, 0), c, M.Neon, NC)
		else
			cyl(1, 1.2, cf, c, M.Glass, NC)
			cyl(0.7, 0.6, cf * C(0, 1, 0), WHITE, nil, NC)
		end
	end
	for _, s in { -1, 1 } do -- side displays: open crates of wares
		for i = 0, 2 do
			local cf = m.o * C(-10 + i * 7, 0, s * 31)
			Kit.crate(cf, 3.6, m.wood)
			for j = 0, 2 do
				ball(1.7, cf * C(-1.1 + j * 1.1, 4, (j % 2) * 0.8 - 0.4), rgb(({ { 255, 120, 90 }, { 130, 230, 120 }, { 255, 220, 90 } })[(i + j) % 3 + 1]), nil, NC)
			end
		end
		part(V(22, 0.8, 2.4), m.o * C(-3, 10, s * 33), m.wood, M.Wood, NC)
		for i = 0, 4 do
			cyl(m.rng.f(1.6, 3), 1.8, m.o * C(-11 + i * 4, 10.4, s * 32.8), rgb(({ { 120, 220, 255 }, { 255, 160, 210 }, { 170, 255, 170 } })[i % 3 + 1]), M.Glass, NC)
		end
	end
	corners(m, { 1, 2, 3, 4 }, 0.75)
end

function build.hall(m: Room)
	shell(m)
	rug(m, 2, 0, 58, 16, rgb({ 176, 40, 62 }))
	local list = Config.Halls[m.r.hall]
	-- left wall from the door inwards, then the back, then the right wall: reads as one walk round
	local nBack = #list - 6
	for i, p in list do
		if i <= 3 then
			onLeft(m, "poster", p.id, 40 - i * 20, 16, 13)
		elseif i <= 3 + nBack then
			onBack(m, "poster", p.id, (nBack + 1) * 10 - (i - 3) * 20, 16, 13)
		else
			onRight(m, "poster", p.id, (i - 3 - nBack) * 20 - 40, 16, 13)
		end
	end
	local gold = rgb({ 255, 200, 60 })
	for _, s in { -1, 1 } do -- rope posts along the carpet and planters
		for i = 0, 3 do
			local x = -18 + i * 13
			cyl(3.4, 0.7, m.o * C(x, 0, s * 10), gold, M.Metal, NC)
			ball(1.2, m.o * C(x, 3.7, s * 10), gold, M.Metal, NC)
			if i < 3 then
				part(V(13, 0.45, 0.45), m.o * C(x + 6.5, 3, s * 10), rgb({ 200, 40, 60 }), M.Fabric, { nc = true, shape = "cyl" })
			end
		end
		cyl(2, 5, m.o * C(-27, 0, s * 27), shade(m.wood, 0.8), M.Wood)
		Kit.prop(m.r.region, m.o * C(-27, 2, s * 27), 0.55, m.rng)
	end
	-- brass compass rose set in the floor
	disc(m, 2, 0, 13, 0.24, gold, M.Metal)
	disc(m, 2, 0, 11.6, 0.28, Color3.fromRGB(34, 48, 92), nil)
	for i = 0, 3 do
		part(V(10.5, 0.1, if i % 2 == 0 then 1.3 else 0.6), m.o * C(2, 0.3, 0) * yaw(i * math.pi / 4), if i % 2 == 0 then WHITE else gold, nil, NC)
	end
end

local function arena(m: Room, col: Color3)
	local dark = shade(m.floor, 0.62)
	disc(m, 0, 0, 62, 0.12, col, M.Neon)
	disc(m, 0, 0, 60, 0.18, dark, M.Slate)
	disc(m, 0, 0, 41, 0.21, shade(col, 0.75), nil)
	disc(m, 0, 0, 39.6, 0.24, shade(dark, 1.25), M.Slate)
	disc(m, 0, 0, 12, 0.27, shade(col, 0.75), nil)
	disc(m, 0, 0, 10.6, 0.3, dark, M.Slate)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			Kit.torch(m.o * C(sx * 28, 0, sz * 30.5), col)
			part(V(5, 1.4, 5), m.o * C(sx * 28, 0.7, sz * 30.5), shade(m.wall, 0.6), M.Slate)
		end
	end
	-- emblem and banners on the back wall
	Kit.anchor(m.o * C(-32.4, 11, 0), 1.15, col, M.Neon)
	for _, s in { -1, 1 } do
		part(V(0.4, 14, 6), m.o * C(-32.6, 13, s * 15), shade(col, 0.7), M.Fabric, NC)
		part(V(0.5, 10, 1.4), m.o * C(-32.4, 14, s * 15), WHITE, M.Fabric, NC)
		part(V(0.6, 0.8, 7.4), m.o * C(-32.4, 20, s * 15), rgb({ 255, 200, 60 }), M.Metal, NC)
	end
end

function build.boss(m: Room)
	shell(m)
	local boss = Config.Bosses[m.r.boss]
	arena(m, rgb(boss.color))
	-- 22 wide, so the ends stay outside the arena circle's posts
	onLeft(m, "boss", m.r.boss, 0, 22, 14)
	onRight(m, "voyage", nil, 0, 22, 14)
end

function build.den(m: Room)
	shell(m)
	arena(m, rgb(Config.Bosses[m.r.boss].color))
	onLeft(m, "boss", m.r.boss, 0, 22, 14)
	onRight(m, "upgrades", nil, 0, 22, 14)
	for i = 1, 14 do -- bubbles stuck to the walls
		local s = if i % 2 == 0 then 1 else -1
		ball(m.rng.f(1.5, 4), m.o * C(-33, m.rng.f(3, 20), s * m.rng.f(20, 31)), Color3.fromRGB(150, 235, 255), M.Glass, { nc = true, t = 0.35 })
	end
end

function build.fishing(m: Room)
	shell(m, { -26, 24, -24, 24 })
	local ice = Color3.fromRGB(196, 236, 255)
	part(V(50, 0.7, 48), m.o * C(-1, -0.75, 0), ice, M.Ice, { refl = 0.08 })
	-- fishing hole round the end of the pier
	disc(m, 0, 0, 0.5, 0.1, ice, nil)
	cyl(0.1, 29, m.o * C(-4, -0.4, 0), WHITE, M.Snow)
	cyl(0.1, 26.5, m.o * C(-4, -0.33, 0), Color3.fromRGB(30, 92, 160), M.Glass, { refl = 0.15 })
	for i = 1, 9 do
		local a = i * 0.7 + 0.4
		local cf = m.o * C(-4 + math.cos(a) * 14, -0.4, math.sin(a) * 14)
		if math.cos(a) < 0.55 then
			part(V(m.rng.f(2, 4), m.rng.f(1, 2.4), m.rng.f(2, 4)), cf * CFrame.Angles(m.rng.f(-0.3, 0.3), a, m.rng.f(-0.3, 0.3)), WHITE, M.Glacier, NC)
		end
	end
	-- pier: walkway from the door side, end pad 16 x 16 on the room centre
	local plank = Color3.fromRGB(206, 142, 84)
	part(V(18, 1.4, 9), m.o * C(17, -0.5, 0), plank, M.WoodPlanks)
	part(V(16, 1.4, 16), m.o * C(0, -0.45, 0), shade(plank, 1.1), M.WoodPlanks)
	Kit.frame(m.o * C(0, 0.25, 0), 16, 16, 0.8, 0.2, Color3.fromRGB(90, 235, 255), M.Neon)
	for _, s in { -1, 1 } do
		for _, x in { -7.4, 7.4, 16, 24 } do
			local z = if x < 10 then 7.4 else 4.2
			cyl(3.6, 1.1, m.o * C(x, -1, s * z), shade(plank, 0.6), M.Wood, NC)
			cyl(0.4, 1.4, m.o * C(x, 2.5, s * z), WHITE, M.Snow, NC)
		end
		-- rods leaning over the water
		part(V(0.35, 11, 0.35), m.o * C(-9.5, 4, s * 5) * CFrame.Angles(0, 0, 0.9), WOOD, M.Wood, NC)
		part(V(0.1, 7.4, 0.1), m.o * C(-13.8, 3.6, s * 5), WHITE, nil, NC)
		ball(1, m.o * C(-13.8, 0.1, s * 5), rgb({ 240, 60, 60 }), nil, NC)
	end
	onLeft(m, "fish", nil, 2, 24, 14)
	onRight(m, "upgrades", nil, 2, 24, 14)
	-- hut against the back wall
	local h = m.o * C(-30, 0, 0)
	part(V(7, 9, 16), h * C(0, 4.5, 0), Color3.fromRGB(176, 84, 66), M.WoodPlanks)
	part(V(0.4, 6.4, 4), h * C(3.6, 3.2, -3), shade(plank, 0.6), M.Wood, NC)
	part(V(0.4, 3, 4), h * C(3.6, 5.4, 4), Color3.fromRGB(255, 224, 140), M.Neon, NC)
	for _, s in { -1, 1 } do
		part(V(9, 1, 11), h * C(0.4, 11.4, s * 4.2) * CFrame.Angles(s * 0.6, 0, 0), WHITE, M.Snow, NC)
	end
	part(V(6.8, 4.4, 8), h * C(0, 10.4, 0), Color3.fromRGB(176, 84, 66), M.WoodPlanks, NC)
	part(V(2, 6, 2), h * C(-1, 14, 5), IRON, M.Brick, NC)
	corners(m, { 1, 2, 3, 4 }, 0.8)
end

function build.pearls(m: Room)
	shell(m, { -18, 18, -20, 20 })
	part(V(36, 0.4, 40), m.o * C(0, -0.7, 0), Color3.fromRGB(70, 180, 190), M.Glass, { nc = true, t = 0.35 })
	Kit.frame(m.o * C(0, 0, 0), 38.4, 42.4, 1.2, 0.4, Color3.fromRGB(190, 184, 176), M.Slate)
	local red = Color3.fromRGB(214, 58, 48)
	-- bridge: flat centre, two gentle ramps, runs from the door to the back
	part(V(14, 0.8, 11), m.o * C(0, 2.2, 0), red, M.WoodPlanks)
	for _, s in { -1, 1 } do
		part(V(16.2, 0.8, 11), m.o * C(s * 14.4, 1.15, 0) * CFrame.Angles(0, 0, -s * 0.155), red, M.WoodPlanks)
		for _, z in { -5.2, 5.2 } do
			for _, x in { 5, 13, 21 } do
				cyl(3.6, 0.8, m.o * C(s * x, if x == 5 then 2.4 elseif x == 13 then 1.4 else 0, z), shade(red, 0.75), M.Wood, NC)
			end
			part(V(17, 0.6, 0.6), m.o * C(s * 13.6, 4.2, z) * CFrame.Angles(0, 0, -s * 0.13), shade(red, 0.75), M.Wood, NC)
		end
	end
	for _, z in { -5.2, 5.2 } do
		part(V(11, 0.6, 0.6), m.o * C(0, 5.4, z), shade(red, 0.75), M.Wood, NC)
	end
	local rng = m.rng
	for i = 1, 7 do -- lily pads, koi, pearls in shells
		local s = if i % 2 == 0 then 1 else -1
		local x, z = rng.f(-15, 15), s * rng.f(8.5, 17)
		cyl(0.15, rng.f(2.4, 4), m.o * C(x, -0.5, z), Color3.fromRGB(90, 175, 90), nil, NC)
		if i % 2 == 1 then
			ball(1.1, m.o * C(x, 0.1, z), Color3.fromRGB(255, 170, 205), nil, NC)
		end
		part(V(2.6, 0.5, 1), m.o * C(rng.f(-14, 14), -0.85, -s * rng.f(8, 17)) * yaw(rng.f(0, 6)), if i % 3 == 0 then WHITE else Color3.fromRGB(255, 130, 60), nil, NC)
	end
	onBack(m, "upgrades", nil, 0, 24, 14)
	onLeft(m, "pearls", nil, 0, 22, 13)
	-- blossom tree on a mound, shrine arch and lanterns on the right
	local mound = m.o * C(0, 0, -27.5)
	cyl(1, 12, mound, Color3.fromRGB(120, 170, 90), M.Grass)
	Kit.blossom(mound * C(0, 1, 0), 1.35, rng)
	Kit.redArch(m.o * C(0, 0, -22.4), 18, 13)
	Kit.lantern(m.o * C(24, 0, 25), 1, rng)
	Kit.lantern(m.o * C(24, 0, -25), 1, rng)
	Kit.lantern(m.o * C(-26, 0, 27), 1, rng)
	Kit.lantern(m.o * C(-26, 0, -27), 1, rng)
end

function build.forge(m: Room)
	shell(m)
	local hot = Color3.fromRGB(255, 130, 35)
	-- collect ring, radius 10
	disc(m, 0, 0, 21.6, 0.2, hot, M.Neon)
	disc(m, 0, 0, 20, 0.26, Color3.fromRGB(60, 48, 52), M.DiamondPlate)
	disc(m, 0, 0, 9, 0.3, hot, M.Neon)
	disc(m, 0, 0, 7.6, 0.34, Color3.fromRGB(60, 48, 52), M.DiamondPlate)
	-- lava channel from the boiler to the ring
	part(V(14, 0.2, 4), m.o * C(-17, 0.1, 0), hot, M.Neon)
	-- boiler at the back
	local b = m.o * C(-28, 0, 0)
	part(V(9, 2, 18), b * C(0, 1, 0), BLACK, M.Basalt)
	part(V(18, 11, 11), b * C(0, 7.4, 0) * yaw(math.pi / 2), Color3.fromRGB(150, 70, 50), M.CorrodedMetal, { shape = "cyl" })
	for _, z in { -7, 0, 7 } do
		part(V(1, 11.7, 11.7), b * C(0, 7.4, z) * yaw(math.pi / 2), Color3.fromRGB(230, 170, 70), M.Metal, { nc = true, shape = "cyl" })
	end
	part(V(1, 5, 6), b * C(5.2, 4.8, 0), BLACK, M.Metal, NC)
	local fire = part(V(1.1, 3.6, 4.6), b * C(5.3, 4.6, 0), hot, M.Neon, NC)
	Kit.light(fire, hot, 34, 2)
	for _, s in { -1, 1 } do
		cyl(14, 3, b * C(-1, 11, s * 5), IRON, M.Metal, NC)
		cyl(1, 4, b * C(-1, 24, s * 5), hot, M.Neon, NC)
	end
	-- eight towers in two rows beside the ring
	for i = 1, 8 do
		local s = if i % 2 == 1 then 1 else -1
		local x = -10 + math.floor((i - 1) / 2) * 12
		local t = cyl(11, 5.4, m.o * C(x, 0, s * 27), Color3.fromRGB(120, 78, 70), M.Metal)
		tag(t, "Tower", { Index = i })
		local room = t.Parent :: Instance
		Kit.into(t)
		cyl(1.4, 6.4, m.o * C(x, 10.4, s * 27), IRON, M.Metal, NC)
		cyl(0.6, 5, m.o * C(x, 11.7, s * 27), hot, M.Neon, NC)
		cyl(1.2, 5.8, m.o * C(x, 5, s * 27), hot, M.Neon, NC)
		cyl(1, 6, m.o * C(x, 1.6, s * 27), IRON, M.Metal, NC)
		Kit.into(room)
		-- fixed sockets, so an unbought tower still has a visible place
		cyl(0.5, 7.4, m.o * C(x, 0, s * 27), shade(hot, 0.8), M.Neon)
		cyl(0.7, 6.8, m.o * C(x, 0, s * 27), BLACK, M.Basalt)
		part(V(0.8, 0.15, 10), m.o * C(x, 0.08, s * 18.5), hot, M.Neon)
	end
	onBack(m, "forge", nil, 21.5, 20, 13)
	onBack(m, "upgrades", nil, -21.5, 20, 13)
end

function build.factory(m: Room)
	shell(m)
	local pink, white = Color3.fromRGB(255, 96, 176), WHITE
	for i = 0, 5 do -- checkered floor strips
		part(V(5, 0.06, 66), m.o * C(-29 + i * 11, 0.03, 0), Color3.fromRGB(255, 214, 234), nil)
	end
	-- belt runs along the canal axis
	local belt = part(V(7, 0.6, 58), m.o * C(-10, 3, 0), Color3.fromRGB(64, 66, 90), M.DiamondPlate)
	tag(belt, "Conveyor", {})
	part(V(6, 2.7, 57), m.o * C(-10, 1.35, 0), shade(pink, 0.75), nil)
	for _, s in { -1, 1 } do
		part(V(0.8, 1.2, 58), m.o * C(-10 + s * 3.9, 3.1, 0), white, nil)
		part(V(8.6, 3.4, 3.4), m.o * C(-10, 2.2, s * 29) * yaw(0), Color3.fromRGB(255, 220, 90), nil, { shape = "cyl" })
	end
	for i = 1, 6 do
		local z = 24 - (i - 1) * 9.6
		local c = rgb(({ { 255, 96, 176 }, { 120, 210, 255 }, { 255, 214, 90 } })[(i - 1) % 3 + 1])
		local x = m.o * C(-18.2, 0, z)
		local p = part(V(8, 11, 7.4), x * C(0, 5.7, 0), c, nil)
		tag(p, "Machine", { Index = i })
		local room = p.Parent :: Instance
		Kit.into(p)
		part(V(8.6, 1, 8), x * C(0, 11, 0), WHITE, nil, NC)
		part(V(0.5, 4, 4), x * C(4.1, 7.4, 0), Color3.fromRGB(150, 235, 255), M.Neon, { nc = true, shape = "cyl" })
		part(V(0.4, 5.2, 5.2), x * C(4, 7.4, 0), WHITE, nil, { nc = true, shape = "cyl" })
		part(V(7, 2.6, 3), x * C(7, 9.6, 0), shade(c, 0.8), nil, NC)
		part(V(2.4, 3.6, 2.4), x * C(8.2, 6.8, 0), WHITE, nil, NC)
		cyl(3, 3, x * C(-1, 11.4, 0), shade(c, 0.8), nil, NC)
		Kit.into(room)
		part(V(9, 0.4, 8.6), x * C(0, 0.2, 0), Color3.fromRGB(255, 240, 250), M.Neon)
	end
	-- syrup tanks and pipe behind the line
	for i = -2, 2 do
		local c = if i % 2 == 0 then pink else Color3.fromRGB(120, 230, 210)
		cyl(12, 6.4, m.o * C(-29.6, 0, i * 12), white, M.Metal)
		cyl(5, 6.7, m.o * C(-29.6, 3, i * 12), c, M.Neon, NC)
		ball(6.4, m.o * C(-29.6, 12, i * 12), white, M.Metal, NC)
		cyl(4, 1.6, m.o * C(-29.6, 14, i * 12), IRON, M.Metal, NC)
	end
	part(V(60, 1.8, 1.8), m.o * C(-29.6, 18, 0) * yaw(math.pi / 2), pink, nil, { nc = true, shape = "cyl" })
	onLeft(m, "works", nil, 8, 22, 13)
	onRight(m, "upgrades", nil, 8, 24, 14)
	corners(m, { 3, 4 }, 0.7)
end

-- ================================================================ home dock
local function home(parent: Instance)
	folder("Home", parent)
	local reg = Config.Regions[1]
	local wood, rng = rgb(reg.wood), Kit.rng(5)
	local accent = rgb(reg.accent)
	-- deck: passages 0 to -5 at full width, then a sunk lip so the client's first plank never z-fights with it
	part(V(64, 3, 40), C(-20, -1.5, 20), shade(wood, 0.95), M.WoodPlanks)
	part(V(12, 2.9, 4), C(0, -1.52, -2), shade(wood, 0.95), M.WoodPlanks)
	for i = 0, 7 do
		part(V(64, 0.05, 0.4), C(-20, 0.02, 2.5 + i * 5), shade(wood, 0.7), M.Wood, NC)
	end
	for i = 0, 5 do -- piles
		cyl(14, 2.2, C(12, -12, i * 8), shade(wood, 0.55), M.Wood)
	end
	-- red carpet to the first passage
	part(V(10, 0.12, 36), C(0, 0.08, 18), rgb({ 255, 205, 80 }), M.Fabric)
	part(V(8.4, 0.16, 36), C(0, 0.1, 18), rgb({ 208, 40, 58 }), M.Fabric)
	local sp = Instance.new("SpawnLocation")
	sp.Name = "Spawn"
	sp.Anchored = true
	sp.Size = V(8, 0.4, 8)
	sp.CFrame = C(0, 0.2, 14)
	sp.Color = rgb({ 255, 214, 90 })
	sp.Material = M.Neon
	sp.Neutral = true
	sp.Duration = 0
	sp.TopSurface = Enum.SurfaceType.Smooth
	sp.Parent = parent:FindFirstChild("Home")
	-- railings
	for i = 0, 5 do
		part(V(1, 4, 1), C(11.4, 2, 0.6 + i * 7.8), shade(wood, 0.7), M.Wood)
	end
	part(V(0.7, 0.7, 40), C(11.4, 3.6, 20), WHITE)
	part(V(0.5, 0.5, 40), C(11.4, 1.8, 20), WHITE)
	-- leader boards: two facing the arriving player, two on the left wall
	local rim = rgb({ 255, 200, 60 })
	part(V(44, 20, 2), C(-30.5, 8, -1.2), rgb(reg.rock, 0.7), M.Slate)
	part(V(2, 20, 42), C(-52, 8, 19), rgb(reg.rock, 0.7), M.Slate)
	part(V(44, 1.6, 3), C(-30.5, 18.4, -1), wood, M.Wood)
	part(V(3, 1.6, 42), C(-52, 18.4, 19), wood, M.Wood)
	for i, arg in { "cash", "passages" } do
		boardAt(V(1.5 - i * 20.5, 8.6, 0.8), V(0, 0, 1), 18, 13, "leader", "home", arg, rim)
	end
	for i, arg in { "rolls", "time" } do
		boardAt(V(-50, 8.6, 11.5 + (i - 1) * 19.5), V(1, 0, 0), 17, 13, "leader", "home", arg, rim)
	end
	-- welcome arch over the first passage
	for _, s in { -1, 1 } do
		cyl(18, 1.8, C(s * 7.6, -2, 0.6), shade(wood, 0.75), M.Wood)
		local l = ball(2.2, C(s * 7.6, 17, 0.6), Color3.fromRGB(255, 225, 150), M.Neon, NC)
		Kit.light(l, Color3.fromRGB(255, 220, 160), 26, 1.1)
	end
	boardAt(V(0, 15.5, 1.9), V(0, 0, 1), 16, 4.6, "sign", "home", Config.RoomById.home.name, rim)
	-- boat shed behind the spawn, with crates, barrels and glowcaps
	part(V(24, 14, 1.4), C(-22, 7, 40.4), rgb({ 70, 130, 200 }), M.WoodPlanks)
	part(V(12, 10, 0.6), C(-22, 5, 39.5), shade(wood, 0.6), M.WoodPlanks, NC)
	part(V(28, 1.4, 9), C(-22, 14.8, 38) * CFrame.Angles(0.25, 0, 0), rgb({ 235, 84, 70 }), nil, NC)
	part(V(10, 2, 0.6), C(-22, 11.6, 39.5), WHITE, nil, NC)
	Kit.crate(C(-38, 0, 35), 5, wood)
	Kit.crate(C(-37.6, 5, 35.4) * yaw(0.4), 3.4, shade(wood, 0.85))
	Kit.crate(C(-43.4, 0, 34) * yaw(-0.2), 4, shade(wood, 1.1))
	Kit.barrel(C(-7.6, 0, 36), 1, rgb({ 60, 150, 240 }))
	Kit.barrel(C(-11.2, 0, 36.6), 1, rgb({ 235, 80, 60 }))
	for _, p in { { -47, 4.5 }, { -46, 38 }, { 8.6, 37 } } do
		Kit.mushroom(C(p[1], 0, p[2]), 0.7, rng)
	end
	-- lifebuoy stand and flag
	part(V(0.8, 5.4, 5.4), C(10.9, 6.6, 26), rgb({ 240, 70, 70 }), nil, { nc = true, shape = "cyl" })
	part(V(0.9, 3, 3), C(10.9, 6.6, 26), WHITE, nil, { nc = true, shape = "cyl" })
	part(V(0.8, 9, 0.8), C(11.4, 4.5, 26), WHITE, nil, NC)
	cyl(26, 1, C(10, 0, 38), WHITE, nil)
	part(V(0.3, 5, 9), C(10, 23, 33), accent, M.Fabric, NC)
	part(V(0.4, 1.6, 9), C(10, 23, 33), WHITE, M.Fabric, NC)
	-- cliffs closing the back of the harbour
	for i = 0, 4 do
		local h = rng.f(28, 46)
		part(V(20, h + 12, 16), C(-62 + i * 18, h / 2 - 6, 51 + rng.f(0, 4)) * yaw(rng.f(-0.15, 0.15)), rgb(reg.rock, rng.f(0.8, 1.1)), M.Slate)
	end
	for i = 0, 2 do
		local h = rng.f(30, 48)
		part(V(16, h + 12, 20), C(-63, h / 2 - 6, 6 + i * 18) * yaw(rng.f(-0.1, 0.1)), rgb(reg.rock, rng.f(0.8, 1.1)), M.Slate)
	end
	for i = 0, 4 do
		Kit.mushroom(C(-56 + i * 16, 27, 48), rng.f(1, 1.7), rng)
	end
end

-- ================================================================ canal sides
local function regionAt(piece: number): number
	for i, r in Config.Regions do
		if piece <= r.to then
			return i
		end
	end
	return #Config.Regions
end

-- Stretches of canal without a room on the left, as { fromPiece, toPiece }.
local function openStretches(): { { number } }
	local out, last = {}, 0.8 -- start behind the home leader wall
	for _, r in Config.Rooms do
		if r.kind ~= "home" then
			table.insert(out, { last, r.piece - HZ / Config.PIECE })
			last = r.piece + HZ / Config.PIECE
		end
	end
	table.insert(out, { last, END + 1 })
	return out
end

-- Frame on the boardwalk centre line at a piece, X to the right, -Z down the canal.
local function along(piece: number): CFrame
	local x, z = Layout.sway(piece), Layout.z(piece)
	local dx, dz = Layout.dir(piece)
	return CFrame.lookAt(V(x, 0, z), V(x + dx, 0, z + dz))
end

local function cliffs(parent: Instance)
	folder("Cliffs", parent)
	local rng = Kit.rng(11)
	for _, st in openStretches() do
		local a, b = st[1], st[2]
		local n = math.max(1, math.floor((b - a) * Config.PIECE / 19 + 0.5))
		local len = (b - a) * Config.PIECE / n
		for i = 1, n do
			local piece = a + (i - 0.5) * (b - a) / n
			local g = regionAt(piece)
			local reg, mat = Config.Regions[g], MATS[g][3]
			local cf = along(piece)
			local low = if piece > END - 9 then 0.35 else 1
			local h = rng.f(13, 19) * low
			local back = rng.f(0, 1.6)
			for k = -4, 4 do -- on bends, sit far enough back that the block never cuts the boardwalk
				local q = piece + k / 4 * (len / 2 + 1.5) / Config.PIECE
				back = math.max(back, -6 - cf:PointToObjectSpace((along(q) * C(-6, 0, 0)).Position).X)
			end
			part(V(16, h + 14, len + 3), cf * C(-14.8 - back, h / 2 - 7, 0), rgb(reg.rock, rng.f(0.8, 1.08)), mat)
			local h2 = rng.f(9, 24) * low
			part(V(15, h2, len + 1.5), cf * C(-17.6 - rng.f(0, 3), h + h2 / 2 - 1, 0) * yaw(rng.f(-0.14, 0.14)), rgb(reg.rock, rng.f(0.92, 1.22)), mat)
			if i % 2 == 0 then -- mossy or glowing ledge on the step
				part(V(4, 0.9, len * 0.7), cf * C(-8.6 - back, h + 0.3, 0), rgb(reg.floor, 1), M.Grass, NC)
			end
			if rng.chance(0.24) then
				Kit.prop(g, cf * C(-15 - rng.f(0, 4), h + h2 - 1.6, rng.f(-3, 3)), rng.f(0.9, 1.6), rng)
			elseif rng.chance(0.18) then
				Kit.prop(g, cf * C(-8.7 - back, h - 0.2, rng.f(-2, 2)), rng.f(0.3, 0.5), rng)
			end
		end
	end
end

local function arch(cf: CFrame, g: number, reg: any)
	local wood, accent = rgb(reg.wood), rgb(reg.accent)
	if g == 5 then
		Kit.redArch(cf * C(0, -1, 0), 14.4, 15)
	elseif g == 7 then -- striped candy hoop
		for i = 0, 8 do
			local a = i / 8 * math.pi
			part(V(1.7, 5, 1.7), cf * C(math.cos(a) * 8.2, 6.5 + math.sin(a) * 10.5, 0) * CFrame.Angles(0, 0, a), if i % 2 == 0 then WHITE else rgb({ 240, 50, 90 }), nil, NC)
		end
		for _, s in { -1, 1 } do
			part(V(1.7, 9, 1.7), cf * C(s * 8.2, -0.4, 0), WHITE)
		end
	else -- ribs: leaning posts, chamfered shoulders, top beam with a glowing line
		local mat = if g == 4 then M.Glacier elseif g == 6 then M.Basalt elseif g == 2 or g == 3 then M.Wood else M.Wood
		for _, s in { -1, 1 } do
			part(V(1.7, 15, 1.7), cf * C(s * 7.5, 5, 0), wood, mat)
			part(V(1.6, 5.4, 1.6), cf * C(s * 5.9, 13.7, 0) * CFrame.Angles(0, 0, s * 0.72), wood, mat, NC)
		end
		part(V(10.4, 1.7, 1.7), cf * C(0, 15.4, 0), wood, mat, NC)
		part(V(8, 0.4, 1.9), cf * C(0, 14.4, 0), accent, M.Neon, NC)
	end
end

local function archesAndLamps(parent: Instance)
	folder("Walkway", parent)
	local n = 0
	for _, st in openStretches() do
		local a, b = st[1], st[2]
		local count = math.max(1, math.floor((b - a) / 7))
		for i = 1, count do
			local p = a + (i - 0.5) * (b - a) / count
			local g = regionAt(p)
			local reg = Config.Regions[g]
			if p < 1 or math.abs(p - reg.from) < 2.5 or math.abs(p - reg.to) < 2.5 or p > END - 2 then
				continue
			end
			arch(along(p), g, reg)
			-- lamp on the water side, half way to the next arch
			local q = p + (b - a) / count / 2
			if q < b - 0.5 and math.abs(q - reg.to) > 2.5 then
				n += 1
				local cf = along(q) * C(7.4, 0, 0)
				part(V(0.9, 15, 0.9), cf * C(0, 1.5, 0), BLACK, M.Metal, NC)
				part(V(2.6, 0.5, 2.6), cf * C(0, 10.9, 0), BLACK, M.Metal, NC)
				local l = part(V(1.8, 2, 1.8), cf * C(0, 9.7, 0), rgb(reg.accent):Lerp(Color3.fromRGB(255, 235, 180), 0.55), M.Neon, NC)
				Kit.light(l, rgb(reg.accent):Lerp(WHITE, 0.4), 28, 1.2)
			end
		end
	end
end

local function gates(parent: Instance)
	folder("Gates", parent)
	for i = 2, #Config.Regions do
		local reg, prev = Config.Regions[i], Config.Regions[i - 1]
		local z = Layout.z(reg.from - 0.5)
		local rock, accent = rgb(reg.rock), rgb(reg.accent)
		local x0, x1 = -8, CANAL_TO + 4
		local mid, w = (x0 + x1) / 2, x1 - x0
		-- clear of a 45-stud mast
		local g = part(V(w, 53, 2), C(mid, 48 - 26.5, z), accent, M.ForceField, { t = 0.25, shadow = false })
		tag(g, "RegionGate", { Region = i })
		for _, x in { x0 - 5, x1 + 5 } do
			part(V(12, 66, 9), C(x, 24, z), rock, MATS[i][3])
			part(V(14, 4, 11), C(x, 58, z), shade(rock, 0.7), MATS[i][3])
			part(V(3, 40, 9.6), C(x, 26, z), accent, M.Neon, NC)
			ball(8, C(x, 64, z), accent, M.Neon, NC)
			Kit.prop(i, C(x + (if x < 0 then -12 else 12), -2, z), 1.8, Kit.rng(i * 31))
		end
		part(V(w + 16, 6, 7), C(mid, 52, z), shade(rock, 0.85), MATS[i][3])
		part(V(w - 4, 1.2, 7.6), C(mid, 50.4, z), accent, M.Neon, NC)
		part(V(w - 4, 1, 7.6), C(mid, 54, z), rgb(prev.accent), M.Neon, NC)
		for k = 0, 6 do -- crown stones
			part(V(8, 6 + 4 * math.cos((k - 3) * 0.45), 6), C(mid + (k - 3) * 15, 57, z), shade(rock, 0.95 + (k % 2) * 0.12), MATS[i][3])
		end
		Kit.anchor(C(mid, 62, z + 4) * yaw(-math.pi / 2), 1.3, accent, M.Neon)
	end
end

local function bank(parent: Instance)
	folder("Bank", parent)
	local rng = Kit.rng(23)
	-- islands beyond the canal with open sea between them
	local z = 40.0
	while z > Layout.z(END) + 30 do
		local len = rng.f(38, 74)
		local g = regionAt(Layout.pieceAt(z - len / 2))
		local reg, mat = Config.Regions[g], MATS[g][3]
		local cz = z - len / 2
		local x = CANAL_TO + 22 + rng.f(0, 10)
		part(V(38, 12, len), C(x + 2, -4.2, cz) * yaw(rng.f(-0.1, 0.1)), rgb(reg.floor, 0.85), MATS[g][2])
		local k = math.floor(len / 21)
		for i = 0, k do -- stepped rock spine
			local h = rng.f(9, 34)
			local cf = C(x + 11 + rng.f(-4, 6), h / 2, cz - len / 2 + (i + 0.5) * len / (k + 1)) * yaw(rng.f(-0.35, 0.35))
			part(V(rng.f(14, 21), h, len / (k + 1) + 4), cf, rgb(reg.rock, rng.f(0.85, 1.15)), mat)
			if rng.chance(0.14) then
				Kit.prop(g, cf * C(0, h / 2 - 0.3, 0), rng.f(1.3, 2.3), rng)
			end
		end
		k = math.min(k, 2)
		for i = 0, k - 1 do -- props along the shore, facing the canal
			Kit.prop(g, C(x - 9 + rng.f(-3, 3), 1.6, cz - len / 2 + (i + rng.f(0.2, 0.8)) * len / k), rng.f(1.2, 2.1), rng)
		end
		z -= len + rng.f(66, 120)
		-- something small in the shallows in the gap
		if rng.chance(0.75) and z < 0 then
			Kit.prop(regionAt(Layout.pieceAt(z + 30)), C(rng.f(100, 112), -4, z + 30), rng.f(0.9, 1.4), rng)
		end
	end
	-- far silhouettes
	z = -20.0
	while z > Layout.z(END) do
		local reg = Config.Regions[regionAt(Layout.pieceAt(z))]
		local h, x = rng.f(40, 95), rng.f(230, 330)
		part(V(rng.f(40, 80), h, rng.f(40, 80)), C(x, h / 2 - 12, z) * yaw(rng.f(0, 3)), rgb(reg.rock, 0.8):Lerp(rgb(reg.sky), 0.35), M.SmoothPlastic, { shadow = false })
		part(V(rng.f(22, 40), h * 0.6, rng.f(22, 40)), C(x + rng.f(-20, 20), h * 0.72, z + rng.f(-15, 15)) * yaw(rng.f(0, 3)), rgb(reg.rock, 0.9):Lerp(rgb(reg.sky), 0.35), M.SmoothPlastic, { shadow = false })
		z -= rng.f(110, 230)
	end
end

-- ================================================================ edge of the sea (passage 1010)
local function finale(parent: Instance)
	folder("Finale", parent)
	local z0 = Layout.z(END)
	local reg = Config.Regions[#Config.Regions]
	local stone, glow, gold = Color3.fromRGB(196, 196, 214), rgb(reg.accent), Color3.fromRGB(255, 206, 84)
	-- sunk lip under the client's last plank, then the platform itself
	part(V(12, 2.9, 8), C(0, -1.52, z0), shade(stone, 0.8), M.Marble)
	part(V(26, 3, 46), C(-1, -1.5, z0 - 27), stone, M.Marble)
	part(V(22, 0.12, 42), C(-1, 0.06, z0 - 27), Color3.fromRGB(52, 58, 96), M.Marble)
	cyl(0.2, 18, C(-1, 0, z0 - 30), gold, M.Metal)
	cyl(0.26, 16.4, C(-1, 0, z0 - 30), Color3.fromRGB(40, 46, 84), M.Marble)
	for i = 0, 3 do -- compass star
		part(V(15, 0.1, if i % 2 == 0 then 1.8 else 0.8), C(-1, 0.3, z0 - 30) * yaw(i * math.pi / 4), if i % 2 == 0 then WHITE else gold, M.Neon, NC)
	end
	for i = 0, 5 do
		cyl(13, 3, C(if i % 2 == 0 then 10 else -12, -15, z0 - 8 - math.floor(i / 2) * 19), shade(stone, 0.6), M.Slate)
	end
	-- balustrade on the water sides
	for i = 0, 7 do
		cyl(3.6, 1, C(11.2, 0, z0 - 5.5 - i * 6.2), WHITE, M.Marble)
	end
	part(V(1.2, 0.8, 45), C(11.2, 3.9, z0 - 27), WHITE, M.Marble)
	for i = 0, 3 do
		cyl(3.6, 1, C(-13 + i * 8, 0, z0 - 49), WHITE, M.Marble)
	end
	part(V(25, 0.8, 1.2), C(-1, 3.9, z0 - 49), WHITE, M.Marble)
	for _, s in { -1, 1 } do
		Kit.torch(C(-1 + s * 10.6, 0, z0 - 47), glow)
	end
	-- headland on the left bank
	local rng = Kit.rng(77)
	local rock = rgb(reg.rock, 1.25)
	for i = 0, 3 do
		part(V(34, rng.f(18, 24), 24), C(-32 + rng.f(-2, 1), -7.5, z0 - 6 - i * 16) * yaw(rng.f(-0.1, 0.1)), shade(rock, rng.f(0.85, 1.15)), M.Slate)
	end
	-- lighthouse
	local base = C(-33, 2, z0 - 32)
	cyl(4, 25, base, shade(stone, 0.75), M.Slate)
	for i = 0, 6 do
		cyl(9, 18 - i * 1.3, base * C(0, 4 + i * 9, 0), if i % 2 == 0 then WHITE else Color3.fromRGB(226, 58, 66))
	end
	part(V(1, 8, 5), base * C(9, 7.5, 0), shade(WOOD, 0.8), M.Wood, NC)
	for i = 1, 5, 2 do
		part(V(1, 4, 2.4), base * C(8.8 - i * 0.65, 8.5 + i * 9, 0), Color3.fromRGB(255, 226, 140), M.Neon, NC)
	end
	local top = base * C(0, 67, 0)
	cyl(1.6, 17, top, BLACK, M.Metal)
	for i = 0, 7 do
		cyl(3, 0.6, top * yaw(i * math.pi / 4) * C(7.6, 1.6, 0), WHITE, M.Metal, NC)
	end
	cyl(8, 9, top * C(0, 1.6, 0), Color3.fromRGB(255, 240, 180), M.Neon, { nc = true, t = 0.35 })
	local lamp = ball(6, top * C(0, 5.6, 0), Color3.fromRGB(255, 236, 160), M.Neon, NC)
	Kit.light(lamp, Color3.fromRGB(255, 236, 170), 60, 4)
	cyl(1.4, 13, top * C(0, 9.6, 0), Color3.fromRGB(226, 58, 66), nil, NC)
	cyl(2.6, 8, top * C(0, 11, 0), Color3.fromRGB(226, 58, 66), nil, NC)
	ball(3, top * C(0, 14.6, 0), gold, M.Metal, NC)
	for _, a in { 0.45, 0.45 + math.pi } do -- beams of light
		part(V(150, 5, 5), top * C(0, 5.6, 0) * yaw(a) * C(80, 0, 0), Color3.fromRGB(255, 244, 190), M.Neon, { nc = true, t = 0.82, shape = "cyl" })
	end
	-- a pair of ringed buoys marking the last of the route, out on the open sea
	for _, x in { 58.0, 92.0 } do
		cyl(6, 8, C(x, -5, z0 - 60), Color3.fromRGB(226, 58, 66), nil, NC)
		cyl(9, 2, C(x, 1, z0 - 60), WHITE, nil, NC)
		ball(4, C(x, 11, z0 - 60), glow, M.Neon, NC)
	end
end

-- ================================================================ sky and sea
local function sea()
	local terrain = workspace.Terrain
	terrain.WaterTransparency = 0.35
	terrain.WaterReflectance = 0.15
	terrain.WaterWaveSize = 0.12
	terrain.WaterWaveSpeed = 8
	terrain.WaterColor = rgb(Config.Regions[1].water)
	local x0, x1, step = -8, 504, 256
	local z = 256
	while z > Layout.z(END) - 640 do
		local cz = z - step / 2
		local cx, w = (x0 + x1) / 2, x1 - x0
		terrain:FillBlock(C(cx, Layout.WATER - 8, cz), V(w, 16, step), M.Water)
		terrain:FillBlock(C(cx, Layout.WATER - 20, cz), V(w, 8, step), BED[regionAt(Layout.pieceAt(cz))])
		z -= step
	end
end

local function sky()
	Lighting.ClockTime = 14
	Lighting.GeographicLatitude = 30
	Lighting.Brightness = 2.4
	Lighting.GlobalShadows = true
	Lighting.Ambient = Color3.fromRGB(120, 116, 150)
	Lighting.OutdoorAmbient = Color3.fromRGB(140, 140, 165)
	Lighting.EnvironmentDiffuseScale = 0.5
	Lighting.EnvironmentSpecularScale = 0.4
end

function World.build(parent: Instance): Folder
	local world = Instance.new("Folder")
	world.Name = "World"
	sky()
	sea()
	home(world)
	for i, r in Config.Rooms do
		if r.kind == "home" then
			continue
		end
		folder("Room_" .. r.id, world)
		local reg = Config.Regions[r.region]
		local x, z = Layout.roomCenter(r.id)
		local rng = Kit.rng(100 + i)
		local m: Room = {
			id = r.id, r = r, reg = reg, o = C(x, Layout.FLOOR, z), rng = rng, accent = rgb(reg.accent), wood = rgb(reg.wood),
			wall = rgb(reg.rock, rng.f(0.86, 1.04) * (if r.region == 6 or r.region == 8 then 1.45 else 1)), floor = rgb(reg.floor, rng.f(0.72, 0.84)),
		}
		build[r.kind](m)
	end
	cliffs(world)
	archesAndLamps(world)
	gates(world)
	bank(world)
	finale(world)
	world.Parent = parent
	return world
end

return World
