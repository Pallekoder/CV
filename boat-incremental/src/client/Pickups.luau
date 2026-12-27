--!strict
-- Things you gather: barrels, gem crystals, echoes, dug-up cargo, fish and the forge ring.
-- The server decides what was collected; this only shows it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Core = require(Shared:WaitForChild("Core")) :: any
local Layout = require(Shared:WaitForChild("Layout")) :: any
local Format = require(Shared:WaitForChild("Format")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any

local Pickups = {}
local rgb = Color3.fromRGB
local WHITE, GOLD = rgb(255, 255, 255), rgb(255, 200, 50)
local FORGE_R = 10 -- Core.tick collects within 10 studs of the room centre
local UP = CFrame.Angles(0, 0, math.pi / 2)

type Look = { { any } } -- { shape, size, offset CFrame, colour, gold colour, material }
local B, C, K, W = Enum.PartType.Ball, Enum.PartType.Cylinder, Enum.PartType.Block, Enum.PartType.Wedge
local PLASTIC, NEON, METAL, GLASS = Enum.Material.SmoothPlastic, Enum.Material.Neon, Enum.Material.Metal, Enum.Material.Glass

local BARREL: Look = {
	{ C, Vector3.new(3.4, 2.5, 2.5), CFrame.new(0, 1.7, 0) * UP, rgb(52, 120, 140), rgb(235, 170, 30), PLASTIC },
	{ C, Vector3.new(0.35, 2.75, 2.75), CFrame.new(0, 0.6, 0) * UP, rgb(200, 210, 220), rgb(255, 235, 150), METAL },
	{ C, Vector3.new(0.35, 2.75, 2.75), CFrame.new(0, 2.8, 0) * UP, rgb(200, 210, 220), rgb(255, 235, 150), METAL },
	{ C, Vector3.new(0.2, 2.1, 2.1), CFrame.new(0, 3.42, 0) * UP, rgb(35, 85, 100), rgb(255, 215, 90), PLASTIC },
	{ C, Vector3.new(0.4, 0.7, 0.7), CFrame.new(0.55, 3.6, 0) * UP, rgb(255, 190, 60), WHITE, NEON },
	{ K, Vector3.new(1.1, 1.1, 0.2), CFrame.new(0, 1.7, -1.22) * CFrame.Angles(0, 0, math.pi / 4), rgb(255, 210, 60), WHITE, NEON },
	{ K, Vector3.new(1.1, 1.1, 0.2), CFrame.new(0, 1.7, 1.22) * CFrame.Angles(0, 0, math.pi / 4), rgb(255, 210, 60), WHITE, NEON },
}
-- a spire is a block with two wedges for a point; three of them make a crystal
local function spire(list: Look, at: CFrame, w: number, h: number, a: Color3, g: Color3)
	table.insert(list, { K, Vector3.new(w, h, w), at * CFrame.new(0, h / 2, 0), a, g, GLASS })
	for _, turn in { 0, math.pi } do
		table.insert(list, { W, Vector3.new(w, w * 1.9, w / 2), at * CFrame.new(0, h + w * 0.95, 0) * CFrame.Angles(0, turn, 0) * CFrame.new(0, 0, -w / 4), a:Lerp(WHITE, 0.25), g:Lerp(WHITE, 0.25), GLASS })
	end
end
local CRYSTAL: Look = {}
spire(CRYSTAL, CFrame.Angles(0, 0.5, 0), 1.7, 3.6, rgb(60, 175, 255), rgb(255, 190, 40))
spire(CRYSTAL, CFrame.new(0.9, 0, 0.5) * CFrame.Angles(0.25, 1, -0.45), 1.1, 2, rgb(110, 210, 255), rgb(255, 215, 90))
spire(CRYSTAL, CFrame.new(-0.9, 0, -0.4) * CFrame.Angles(-0.2, 0.2, 0.42), 1, 1.7, rgb(90, 140, 255), rgb(255, 170, 40))
local ECHO: Look = {
	{ B, Vector3.new(2.7, 2.7, 2.7), CFrame.new(0, 3.6, 0), rgb(150, 255, 205), rgb(255, 215, 90), NEON },
	{ C, Vector3.new(1.9, 2.7, 2.7), CFrame.new(0, 2.7, 0) * UP, rgb(150, 255, 205), rgb(255, 215, 90), NEON },
	{ B, Vector3.new(0.95, 0.95, 0.95), CFrame.new(-0.85, 1.7, 0), rgb(150, 255, 205), rgb(255, 215, 90), NEON },
	{ B, Vector3.new(0.95, 0.95, 0.95), CFrame.new(0.85, 1.7, 0), rgb(150, 255, 205), rgb(255, 215, 90), NEON },
	{ B, Vector3.new(0.95, 0.95, 0.95), CFrame.new(0, 1.7, -0.85), rgb(150, 255, 205), rgb(255, 215, 90), NEON },
	{ B, Vector3.new(0.55, 0.55, 0.55), CFrame.new(-0.5, 3.8, -1.15), rgb(20, 40, 40), rgb(70, 40, 10), PLASTIC },
	{ B, Vector3.new(0.55, 0.55, 0.55), CFrame.new(0.5, 3.8, -1.15), rgb(20, 40, 40), rgb(70, 40, 10), PLASTIC },
}
local LOOKS: { [string]: Look } = { fuel = BARREL, gems = CRYSTAL, echo = ECHO }
Pickups.LOOKS = LOOKS

local function part(parent: Instance?, size: Vector3, color: Color3, props: { [string]: any }?): any
	local p = Ui.make("Part", {
		Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false, Size = size, Color = color,
		Material = PLASTIC, TopSurface = Enum.SurfaceType.Smooth, BottomSurface = Enum.SurfaceType.Smooth,
	})
	for k, v in props or {} do
		p[k] = v
	end
	p.Parent = parent
	return p
end

function Pickups.start(Ctx: any)
	local gui = Ctx.player:WaitForChild("PlayerGui")
	local folder = Ui.make("Folder", { Name = "Pickups", Parent = workspace })

	local function world(roomId: string, x: number, y: number, z: number): Vector3
		local cx, cz = Layout.roomCenter(roomId)
		return Vector3.new(cx + x, Layout.FLOOR + y, cz + z)
	end
	local function me(): Vector3?
		local r = Ctx.root()
		return if r then r.CFrame.Position else nil
	end

	-- ------------------------------------------------------------ flying bits: every collect effect uses this one list
	type Bit = { p: any, t: number, life: number, from: Vector3, vel: Vector3, home: boolean, size: number, spin: number }
	local bits: { Bit } = {}
	local spare: { any } = {}
	local function fling(from: Vector3, color: Color3, size: number, vel: Vector3, life: number, home: boolean, neon: boolean?)
		if #bits >= 48 then
			return
		end
		local p = table.remove(spare) or part(folder, Vector3.one, WHITE)
		p.Color, p.Material, p.Transparency = color, if neon then NEON else PLASTIC, 0
		p.Size = Vector3.one * size
		p.CFrame = CFrame.new(from)
		table.insert(bits, { p = p, t = 0, life = life, from = from, vel = vel, home = home, size = size, spin = math.random() * 9 })
	end
	local function burst(at: Vector3, color: Color3, count: number, size: number, speed: number, neon: boolean?)
		for _ = 1, count do
			local a = math.random() * math.pi * 2
			fling(at, color:Lerp(WHITE, math.random() * 0.25), size * (0.6 + math.random() * 0.8), Vector3.new(math.cos(a) * speed, speed * (1 + math.random()), math.sin(a) * speed), 0.55 + math.random() * 0.3, false, neon)
		end
	end

	-- ------------------------------------------------------------ floating "+N"; a flood of pickups adds up instead of stacking
	local tags, tagNext = {}, 1
	for i = 1, 10 do
		local anchor = part(folder, Vector3.one, WHITE, { Transparency = 1 })
		local bb = Ui.make("BillboardGui", { Name = "PickupTag", Adornee = anchor, Size = UDim2.fromOffset(190, 34), AlwaysOnTop = true, MaxDistance = 130, Enabled = false, ResetOnSpawn = false, Parent = gui })
		tags[i] = { p = anchor, gui = bb, label = Ui.label("", { Parent = bb }), t = 9, sum = 0, key = "", at = Vector3.zero }
	end
	local lastTag: any = nil
	local function float(at: Vector3, text: string, color: Color3, key: string?, n: number?)
		if key and n and lastTag and lastTag.key == key and lastTag.t < 0.35 then
			lastTag.sum += n
			lastTag.label.Text = "+" .. Format.num(lastTag.sum) .. " " .. text
			return
		end
		local g = tags[tagNext]
		tagNext = tagNext % #tags + 1
		g.t, g.at, g.key, g.sum = 0, at, key or "", n or 0
		g.label.Text = if n then "+" .. Format.num(n) .. " " .. text else text
		g.label.TextColor3 = color
		g.gui.Enabled = true
		lastTag = g
	end

	-- ------------------------------------------------------------ fields
	type Item = { parts: { any }, look: Look, x: number, z: number, g: number, shown: number, gold: boolean?, t: number, seen: number, room: string }
	local items: { [any]: Item } = {}
	local kept: { [string]: { { any } } } = { fuel = {}, gems = {}, echo = {} }
	local stamp = 0

	local function drop(id: any)
		local it = items[id]
		items[id] = nil
		for _, p in it.parts do
			p.Parent = nil
		end
		table.insert(kept[it.room], it.parts)
	end
	local function paint(it: Item, gold: boolean)
		it.gold = gold
		for i, d in it.look do
			it.parts[i].Color = if gold then d[5] else d[4]
			it.parts[i].Transparency = if it.room == "echo" and i < 6 then 0.35 elseif it.room == "gems" then 0.05 else 0
		end
	end
	local function show(roomId: string, field: { any })
		stamp += 1
		for _, f in field do
			local id = roomId .. tostring(f.id)
			local it = items[id]
			if not it then
				local look = LOOKS[roomId]
				local parts = table.remove(kept[roomId])
				if not parts then
					parts = {}
					for i, d in look do
						parts[i] = part(nil, d[2], d[4], { Shape = d[1], Material = d[6] })
					end
				end
				for _, p in parts do
					p.Parent = folder
				end
				it = { parts = parts, look = look, x = f.x, z = f.z, g = f.g, shown = 0, gold = nil, t = 0, seen = 0, room = roomId }
				items[id] = it
			end
			it.seen, it.g = stamp, f.g
			if it.gold ~= (f.gold == true) then
				paint(it, f.gold == true)
			end
		end
		for id, it in items do
			if it.seen ~= stamp then
				drop(id)
			end
		end
	end
	Ctx.on("lite", function(l)
		local room = Ctx.where().room
		show(if room and LOOKS[room] then room else "fuel", if room and LOOKS[room] and l.field then l.field else {})
	end)

	Ctx.on("ev:pickup", function(e)
		local cur = Config.Currencies[e.cur]
		local color = if e.gold then GOLD else Ui.rgb(cur.color)
		if e.cur == "magma" then
			for i = 1, 14 do
				local a = i / 14 * math.pi * 2
				fling(world("forge", math.cos(a) * FORGE_R, 0.6, math.sin(a) * FORGE_R), color:Lerp(rgb(255, 220, 90), math.random() * 0.6), 1.1, Vector3.new(0, 9 + math.random() * 6, 0), 0.7, true, true)
			end
		else
			local best, bestD = nil :: any, 9
			for id, it in items do
				local d = (it.x - e.x) ^ 2 + (it.z - e.z) ^ 2
				if it.room == e.room and d < bestD then
					best, bestD = id, d
				end
			end
			if best then
				if e.room == "gems" then
					items[best].g, items[best].shown = 0, 0
				else
					drop(best)
				end
			end
			local at = world(e.room, e.x, 2.5, e.z)
			for _ = 1, if e.gold then 9 else 4 do
				fling(at, color:Lerp(WHITE, math.random() * 0.3), if e.gold then 0.9 else 0.7, Vector3.new((math.random() - 0.5) * 16, 12, (math.random() - 0.5) * 16), 0.5, true, e.gold or e.room ~= "fuel")
			end
		end
		float((me() or world(e.room, e.x, 0, e.z)) + Vector3.new(0, 4.5, 0), cur.icon .. (if e.gold then " GOLDEN!" else ""), if e.gold then GOLD else WHITE, e.cur .. tostring(e.gold), e.n)
	end)

	-- ------------------------------------------------------------ salvage: dirt flies, the best crate of the haul pops up
	local crates, crateNext = {}, 1
	for i = 1, 4 do
		crates[i] = {
			t = 9, at = Vector3.zero, spin = 0,
			box = part(nil, Vector3.new(1.9, 1.9, 1.9), WHITE, { Material = Enum.Material.WoodPlanks }),
			band = part(nil, Vector3.new(2.05, 0.4, 2.05), WHITE, { Material = NEON }),
			band2 = part(nil, Vector3.new(0.4, 2.05, 2.05), WHITE, { Material = NEON }),
		}
	end
	local lastDig = 0
	Ctx.on("ev:salvage", function(e)
		local at = me()
		local now = os.clock()
		if not at or now - lastDig < 0.3 then
			return
		end
		lastDig = now
		local best = 1
		for k, n in e.got do -- indexes may arrive as text: sparse tables change shape on the way
			local i = tonumber(k)
			if i and tonumber(n) then
				best = math.max(best, i)
			end
		end
		local region = Config.Regions[Core.regionOf(math.max(1, math.floor(Layout.pieceAt(at.Z))))]
		local ground = Vector3.new(at.X, Layout.FLOOR + 0.4, at.Z)
		burst(ground, Ui.rgb(region.floor):Lerp(rgb(70, 45, 35), 0.45), 6, 0.8, 9)
		local tier = Ui.TIERS[best]
		local c = crates[crateNext]
		crateNext = crateNext % #crates + 1
		local a = math.random() * math.pi * 2
		c.t, c.at, c.spin = 0, ground + Vector3.new(math.cos(a) * 3, 0, math.sin(a) * 3), a
		c.box.Color = rgb(170, 115, 65):Lerp(tier, if best >= 6 then 0.5 else 0.15)
		c.band.Color, c.band2.Color = tier, tier
		for _, p in { c.box, c.band, c.band2 } do
			p.Parent = folder
		end
		if best >= 5 then
			local item = Config.Zones[e.zone].items[best]
			float(c.at + Vector3.new(0, 6, 0), item.name .. (if best >= 9 then "!!" else ""), tier)
			burst(c.at + Vector3.new(0, 2, 0), tier, if best >= 8 then 12 else 5, 0.45, 11, true)
		end
	end)

	-- ------------------------------------------------------------ fishing: float and line while on the pier end, fish leap to you
	local bobber = part(nil, Vector3.new(0.9, 0.9, 0.9), rgb(240, 70, 60), { Shape = B })
	local bobTop = part(nil, Vector3.new(0.55, 0.55, 0.55), WHITE, { Shape = B })
	local line = part(nil, Vector3.new(0.08, 0.08, 1), WHITE, { Material = NEON, Transparency = 0.3 })
	local rod = part(nil, Vector3.new(0.22, 0.22, 6), rgb(150, 95, 50), { Material = Enum.Material.Wood })
	local tackle = { bobber, bobTop, line, rod }
	local fishing, tug = false, 9
	local fishColors = { rgb(150, 190, 210), rgb(190, 220, 235), rgb(230, 235, 245), rgb(120, 240, 255), rgb(255, 200, 80), rgb(140, 255, 190), rgb(120, 110, 255), rgb(255, 170, 240) }
	local leaps = {}
	for i = 1, 4 do
		leaps[i] = {
			t = 9, from = Vector3.zero, scale = 1,
			parts = { part(nil, Vector3.one, WHITE), part(nil, Vector3.one, WHITE, { Shape = W }), part(nil, Vector3.one, rgb(20, 25, 40), { Shape = B }) },
		}
	end
	local leapNext, floatAt = 1, Vector3.zero
	Ctx.on("ev:catch", function(e)
		local at = me()
		if not at then
			return
		end
		tug = 0
		local l = leaps[leapNext]
		leapNext = leapNext % #leaps + 1
		l.t, l.from, l.scale = 0, floatAt, 0.9 + e.fish * 0.2
		l.parts[1].Size, l.parts[2].Size, l.parts[3].Size = Vector3.new(0.7, 1.1, 2.2) * l.scale, Vector3.new(0.3, 1.2, 0.9) * l.scale, Vector3.new(0.35, 0.35, 0.35) * l.scale
		l.parts[1].Color, l.parts[2].Color = fishColors[e.fish], fishColors[e.fish]:Lerp(rgb(20, 40, 90), 0.3)
		for _, p in l.parts do
			p.Parent = folder
		end
		burst(floatAt, rgb(225, 245, 255), 5, 0.4, 7)
		local f = Config.Fish[e.fish]
		if e.fish >= 4 then
			float(at + Vector3.new(0, 6, 0), f.name .. "!", Ui.TIERS[math.min(12, e.fish + 3)])
		else
			float(at + Vector3.new(0, 4.5, 0), Config.Currencies.fish.icon, WHITE, "fish", e.n)
		end
	end)

	-- ------------------------------------------------------------ forge ring: segments light up as the gauge fills
	local ring, RING = {}, 30
	for i = 1, RING do
		ring[i] = part(nil, Vector3.new(0.7, 0.35, 2 * math.pi * FORGE_R / RING - 0.35), rgb(70, 40, 35), { Material = NEON })
	end
	local ringOn = false
	local clock = 0
	local function drawForge(room: string?)
		local on = room == "forge" and Core.roomOpen(Ctx.state, "forge")
		if on ~= ringOn then
			ringOn = on
			for i, p in ring do
				local a = (i - 1) / RING * math.pi * 2
				p.CFrame = CFrame.new(world("forge", math.cos(a) * FORGE_R, 0.2, math.sin(a) * FORGE_R)) * CFrame.Angles(0, -a, 0)
				p.Parent = if on then folder else nil
			end
		end
		if on then
			local full = (Ctx.lite.gauge or 0) / Core.forgeCap(Ctx.state, Ctx.rt)
			for i, p in ring do
				local lit = i / RING <= full
				local glow = 0.5 + 0.5 * math.sin(clock * 5 - i * 0.5)
				p.Color = if lit then rgb(255, 120, 30):Lerp(rgb(255, 220, 90), glow) else rgb(80, 42, 36)
			end
		end
	end

	-- ------------------------------------------------------------ per frame
	RunService.Heartbeat:Connect(function(dt)
		clock += dt
		local at = me()
		for _, it in items do
			it.t += dt
			local pop = math.min(1, it.t / 0.3)
			local y, turn, size = 0, 0, pop * (2 - pop)
			if it.room == "gems" then
				it.shown += (it.g - it.shown) * math.min(1, dt * 5)
				size *= 0.22 + 0.78 * it.shown
				if it.g >= 1 then
					size *= 1 + 0.05 * math.sin(clock * 5)
				end
			elseif it.room == "echo" then
				y, turn = 0.6 + math.sin(clock * 2 + it.x) * 0.6, math.sin(clock + it.z) * 0.6 - math.pi / 2
			elseif it.gold then
				y, turn = 0.4 + math.abs(math.sin(clock * 3)) * 0.8, clock * 2
			end
			local base = CFrame.new(world(it.room, it.x, y, it.z)) * CFrame.Angles(0, turn, 0)
			for i, d in it.look do
				local p, off = it.parts[i], d[3] :: CFrame
				p.Size = d[2] * size
				p.CFrame = base * (off.Rotation + off.Position * size)
			end
		end
		for i = #bits, 1, -1 do
			local b = bits[i]
			b.t += dt
			local f = b.t / b.life
			if f >= 1 then
				b.p.Transparency = 1
				table.insert(spare, b.p)
				bits[i] = bits[#bits]
				bits[#bits] = nil
			else
				local pos = b.from + b.vel * b.t - Vector3.new(0, 24 * b.t * b.t, 0)
				if b.home and at then
					pos = pos:Lerp(at, f * f)
				end
				b.p.Size = Vector3.one * (b.size * (1 - f * 0.7))
				b.p.CFrame = CFrame.new(pos) * CFrame.Angles(b.t * b.spin, b.t * b.spin, 0)
			end
		end
		for _, g in tags do
			if g.t < 1.1 then
				g.t += dt
				g.p.CFrame = CFrame.new(g.at + Vector3.new(0, 2.5 * g.t, 0))
				g.label.TextTransparency = math.clamp((g.t - 0.7) / 0.4, 0, 1)
				if g.t >= 1.1 then
					g.gui.Enabled = false
				end
			end
		end
		for _, c in crates do
			if c.t < 0.75 then
				c.t += dt
				local f = c.t / 0.75
				local gone = f >= 1
				local cf = CFrame.new(c.at + Vector3.new(0, 1 + 5 * math.sin(math.min(1, f) * math.pi), 0)) * CFrame.Angles(f * 3, c.spin + f * 5, 0)
				local size = math.min(1, f * 5) * math.min(1, (1 - f) * 5 + 0.05)
				c.box.Size, c.band.Size, c.band2.Size = Vector3.new(1.9, 1.9, 1.9) * size, Vector3.new(2.05, 0.4, 2.05) * size, Vector3.new(0.4, 2.05, 2.05) * size
				for _, p in { c.box, c.band, c.band2 } do
					p.CFrame = cf
					if gone then
						p.Parent = nil
					end
				end
			end
		end
		local where = Ctx.where()
		local onPier = where.room == "fishing" and math.abs(where.x) < 8 and math.abs(where.z) < 8 and Core.roomOpen(Ctx.state, "fishing")
		if onPier ~= fishing then
			fishing = onPier
			for _, p in tackle do
				p.Parent = if onPier then folder else nil
			end
		end
		tug += dt
		if at then
			if onPier then
				-- cast off the nearest side of the 16x16 pad
				local dir = if math.abs(where.x) > math.abs(where.z) and where.x < 0 then Vector3.new(-1, 0, 0) else Vector3.new(0, 0, if where.z >= 0 then 1 else -1)
				local side = world("fishing", if dir.X ~= 0 then -12.5 else math.clamp(where.x, -8, -1), -0.4, if dir.Z ~= 0 then dir.Z * 10.6 else math.clamp(where.z, -4, 4))
				local dip = if tug < 0.35 then -0.7 * math.sin(tug / 0.35 * math.pi) else math.sin(clock * 2.4) * 0.12
				floatAt = side + Vector3.new(0, 0.3 + dip, 0)
				bobber.CFrame, bobTop.CFrame = CFrame.new(floatAt), CFrame.new(floatAt + Vector3.new(0, 0.5, 0))
				local hand = at + dir * 1.2 + Vector3.new(0, 0.3, 0)
				local tipAt = hand + dir * 4 + Vector3.new(0, if tug < 0.35 then 5 else 4, 0)
				rod.CFrame = CFrame.lookAt((hand + tipAt) / 2, tipAt)
				line.Size = Vector3.new(0.08, 0.08, (floatAt - tipAt).Magnitude)
				line.CFrame = CFrame.lookAt((floatAt + tipAt) / 2, floatAt)
			end
			for _, l in leaps do
				if l.t < 0.7 then
					l.t += dt
					local f = math.min(1, l.t / 0.7)
					local pos = l.from:Lerp(at, f) + Vector3.new(0, 7 * math.sin(f * math.pi), 0)
					local cf = CFrame.lookAt(pos, pos + (at - l.from).Unit + Vector3.new(0, math.cos(f * math.pi) * 1.4, 0)) * CFrame.Angles(0, math.sin(l.t * 30) * 0.3, 0)
					local s = l.scale
					l.parts[1].CFrame = cf
					l.parts[2].CFrame = cf * CFrame.new(0, 0, 1.5 * s)
					l.parts[3].CFrame = cf * CFrame.new(0.3 * s, 0.2 * s, -0.8 * s)
					if f >= 1 then
						for _, p in l.parts do
							p.Parent = nil
						end
					end
				end
			end
		end
		drawForge(where.room)
	end)
end

return Pickups
