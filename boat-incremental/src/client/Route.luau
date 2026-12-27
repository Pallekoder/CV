--!strict
-- The boardwalk you have bought, drawn from a pool that follows the player, plus the ghost of the next passage,
-- the barrier at the end, doors and region gates (opened locally), and the rescue from the water.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Core = require(Shared:WaitForChild("Core")) :: any
local Layout = require(Shared:WaitForChild("Layout")) :: any
local Format = require(Shared:WaitForChild("Format")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any

local Route = {}

local POOL = 70 -- pieces drawn at once; divisible by 2, 5 and 10 so slot n always has the same extras
local BEHIND = 30
local PLANKS = 4
local BUOY_X = 45 -- outer edge of the boat lane, before sway
local DROP = 0.38 -- seconds one plank falls
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local function part(parent: Instance, name: string, size: Vector3, color: Color3, props: { [string]: any }?): any
	local p = Instance.new("Part") :: any
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	p.Size = size
	p.Color = color
	for k, v in props or {} do
		p[k] = v
	end
	p.Parent = parent
	return p
end

-- Point and heading on the centre line of the route.
local function frame(piece: number): CFrame
	local x, z = Layout.sway(piece), Layout.z(piece)
	local dx, dz = Layout.dir(piece)
	return CFrame.lookAt(Vector3.new(x, Layout.FLOOR, z), Vector3.new(x + dx, Layout.FLOOR, z + dz))
end
Route.frame = frame

local function bounce(p: number): number -- 0 -> 1 with two small rebounds
	if p >= 1 then
		return 1
	elseif p < 0.6 then
		return (p / 0.6) ^ 2
	elseif p < 0.86 then
		return 1 - 0.1 * (1 - ((p - 0.73) / 0.13) ^ 2)
	end
	return 1 - 0.03 * (1 - ((p - 0.93) / 0.07) ^ 2)
end

local function noise(n: number): number -- stable 0..1 per integer, so a plank keeps its look when it is redrawn
	local v = math.sin(n * 127.1) * 43758.5453
	return v - math.floor(v)
end

type Slot = {
	n: number?, folder: Folder, floor: any, wall: any, planks: { any }, beams: { any }, pile: any,
	post: any, cap: any, ropes: { any }, lamp: { any }?, light: any, buoy: { any }?, buoyRope: { any },
	rest: { [any]: CFrame },
}

function Route.start(Ctx: any)
	local gui = Ctx.player:WaitForChild("PlayerGui")
	local root = Instance.new("Folder")
	root.Name = "Route"
	root.Parent = workspace

	-- ------------------------------------------------------------ pool
	local slots: { Slot } = {}
	for i = 0, POOL - 1 do
		local f = Instance.new("Folder")
		f.Name = "Piece"
		local slot: Slot = {
			n = nil, folder = f, planks = {}, beams = {}, ropes = {}, buoyRope = {}, rest = {}, light = nil,
			-- The only things you can stand on or bump into. Never animated, so buying can't drop anybody.
			floor = part(f, "Floor", Vector3.new(Layout.WALK_W, 2, 10), BLACK, { Transparency = 1, CanCollide = true, CanQuery = true }),
			wall = part(f, "RailWall", Vector3.new(0.4, 4, 9), BLACK, { Transparency = 1, CanCollide = true }),
			pile = part(f, "Pile", Vector3.new(1.3, 9, 1.3), WHITE, { Material = Enum.Material.Wood }),
			post = part(f, "Post", Vector3.new(0.9, 4.2, 0.9), WHITE, { Material = Enum.Material.Wood }),
			cap = part(f, "Cap", Vector3.new(1.3, 0.5, 1.3), WHITE),
		}
		for k = 1, PLANKS do
			slot.planks[k] = part(f, "Plank", Vector3.new(Layout.WALK_W, 0.6, 1.86), WHITE, { Material = Enum.Material.WoodPlanks, CastShadow = k == 1 })
		end
		for k = 1, 2 do
			slot.beams[k] = part(f, "Beam", Vector3.new(0.8, 1, 8.2), WHITE, { Material = Enum.Material.Wood })
			slot.ropes[k] = part(f, "Rope", Vector3.new(0.35, 0.35, 4), Color3.fromRGB(240, 222, 180), { Material = Enum.Material.Fabric })
		end
		if i % 10 == 0 then -- the world has its own lamps along the open stretches
			slot.lamp = {
				part(f, "LampPole", Vector3.new(0.6, 7, 0.6), WHITE, { Material = Enum.Material.Wood }),
				part(f, "LampArm", Vector3.new(2.4, 0.4, 0.4), WHITE, { Material = Enum.Material.Wood }),
				part(f, "LampRoof", Vector3.new(1.7, 0.4, 1.7), WHITE),
				part(f, "LampGlow", Vector3.new(1.15, 1.4, 1.15), WHITE, { Material = Enum.Material.Neon }),
			}
			slot.light = Ui.make("PointLight", { Range = 26, Brightness = 1.1, Shadows = false, Parent = (slot.lamp :: any)[4] })
		end
		if i % 2 == 0 then
			slot.buoy = {
				part(f, "BuoyBase", Vector3.new(1.1, 3.2, 3.2), WHITE, { Shape = Enum.PartType.Cylinder }),
				part(f, "BuoyBand", Vector3.new(0.5, 3.35, 3.35), WHITE, { Shape = Enum.PartType.Cylinder }),
				part(f, "BuoyTop", Vector3.new(1.8, 1.6, 1.6), WHITE, { Shape = Enum.PartType.Cylinder }),
				part(f, "BuoyLight", Vector3.new(0.9, 0.9, 0.9), WHITE, { Shape = Enum.PartType.Ball, Material = Enum.Material.Neon }),
			}
			for k = 1, 3 do -- cork floats on the line to the next buoy
				slot.buoyRope[k] = part(f, "Float", Vector3.new(1.1, 1.1, 1.1), WHITE, { Shape = Enum.PartType.Ball })
			end
			slot.buoyRope[4] = part(f, "Line", Vector3.new(0.25, 0.25, 16), Color3.fromRGB(240, 222, 180))
		end
		slots[i] = slot
	end

	local function put(slot: Slot, p: any, cf: CFrame)
		slot.rest[p] = cf
		p.CFrame = cf
	end
	local upright = CFrame.Angles(0, 0, math.pi / 2) -- cylinders run along X; stand them up

	local function place(slot: Slot, n: number)
		slot.n = n
		local region = Config.Regions[Core.regionOf(n)]
		local wood, accent = Ui.rgb(region.wood), Ui.rgb(region.accent)
		local dark = wood:Lerp(BLACK, 0.35)
		local a, b = frame(n - 1), frame(n)
		local mid = CFrame.lookAt((a.Position + b.Position) / 2, b.Position)
		local len = (b.Position - a.Position).Magnitude
		slot.floor.Size = Vector3.new(Layout.WALK_W + 1.2, 2, len + 2.6) -- a little over size, so bends leave no gap
		put(slot, slot.floor, mid * CFrame.new(0, -1, 0))
		slot.wall.Size = Vector3.new(0.4, 4, len + 0.6)
		put(slot, slot.wall, mid * CFrame.new(Layout.WALK_W / 2, 2, 0))
		for k, p in slot.planks do
			local at = n - 1 + (k - 0.5) / PLANKS
			local r = noise(n * PLANKS + k)
			p.Size = Vector3.new(Layout.WALK_W + (noise(n * 31 + k) - 0.3) * 0.7, 0.6, len / PLANKS - 0.14)
			p.Color = if r > 0.5 then wood:Lerp(WHITE, (r - 0.5) * 0.3) else wood:Lerp(BLACK, (0.5 - r) * 0.3)
			p.Transparency = 0
			put(slot, p, frame(at) * CFrame.new(0, -0.3, 0))
		end
		for k, p in slot.beams do
			p.Color = dark
			p.Size = Vector3.new(0.8, 1, len + 0.3)
			put(slot, p, mid * CFrame.new(if k == 1 then -5.2 else 5.2, -1.1, 0))
		end
		slot.pile.Color = dark
		put(slot, slot.pile, b * CFrame.new(5.2, -5.6, 0))
		slot.post.Color = dark:Lerp(wood, 0.4)
		put(slot, slot.post, b * CFrame.new(5.6, 1.7, 0))
		slot.cap.Color = accent
		put(slot, slot.cap, b * CFrame.new(5.6, 4, 0))
		local from, to = (a * CFrame.new(5.6, 3.3, 0)).Position, (b * CFrame.new(5.6, 3.3, 0)).Position
		local sag = (from + to) / 2 - Vector3.new(0, 0.9, 0)
		for k, p in slot.ropes do
			local p0, p1 = if k == 1 then from else sag, if k == 1 then sag else to
			p.Size = Vector3.new(0.35, 0.35, (p1 - p0).Magnitude + 0.15)
			put(slot, p, CFrame.lookAt((p0 + p1) / 2, p1))
		end
		if slot.lamp then
			local l = slot.lamp
			l[1].Color, l[2].Color, l[3].Color, l[4].Color = dark, dark, accent:Lerp(BLACK, 0.35), accent:Lerp(WHITE, 0.35)
			put(slot, l[1], b * CFrame.new(5.6, 7, 0))
			put(slot, l[2], b * CFrame.new(4.7, 10.3, 0))
			put(slot, l[3], b * CFrame.new(3.7, 9.9, 0))
			put(slot, l[4], b * CFrame.new(3.7, 9, 0))
			slot.light.Color = accent:Lerp(WHITE, 0.5)
		end
		if slot.buoy then
			local w = Layout.WATER
			local at = CFrame.new(Layout.sway(n) + BUOY_X, w, Layout.z(n))
			local red = n % 4 == 0
			local bs = slot.buoy
			bs[1].Color = if red then Color3.fromRGB(235, 70, 60) else Color3.fromRGB(245, 245, 240)
			bs[2].Color = if red then Color3.fromRGB(245, 245, 240) else Color3.fromRGB(50, 90, 200)
			bs[3].Color = bs[1].Color
			bs[4].Color = accent
			put(slot, bs[1], at * CFrame.new(0, 0.2, 0) * upright)
			put(slot, bs[2], at * CFrame.new(0, 0.3, 0) * upright)
			put(slot, bs[3], at * CFrame.new(0, 1.6, 0) * upright)
			put(slot, bs[4], at * CFrame.new(0, 2.8, 0))
			local prev = Vector3.new(Layout.sway(n - 2) + BUOY_X, w, Layout.z(n - 2))
			for k = 1, 3 do
				slot.buoyRope[k].Color = if k == 2 then Color3.fromRGB(255, 190, 60) else Color3.fromRGB(245, 245, 240)
				put(slot, slot.buoyRope[k], CFrame.new(prev:Lerp(at.Position, k / 4)))
			end
			slot.buoyRope[4].Size = Vector3.new(0.25, 0.25, (at.Position - prev).Magnitude)
			put(slot, slot.buoyRope[4], CFrame.lookAt((prev + at.Position) / 2, at.Position))
		end
		slot.folder.Parent = root
	end

	-- ------------------------------------------------------------ splash
	local splashPart = part(root, "Splash", Vector3.new(9, 0.2, 7), WHITE, { Transparency = 1 })
	local drops = Ui.make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/smoke_main.dds", Enabled = false, Rate = 0,
		Lifetime = NumberRange.new(0.35, 0.8), Speed = NumberRange.new(9, 20), SpreadAngle = Vector2.new(35, 35),
		Acceleration = Vector3.new(0, -45, 0), LightEmission = 0.4,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 0.2) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) }),
		Color = ColorSequence.new(Color3.fromRGB(225, 245, 255)), Parent = splashPart,
	})
	local rings = {}
	for i = 1, 4 do
		rings[i] = { p = part(root, "Ripple", Vector3.new(0.12, 4, 4), Color3.fromRGB(225, 245, 255), { Shape = Enum.PartType.Cylinder, Transparency = 1 }), t = 9 }
	end
	local ringNext = 1
	local function splash(at: Vector3, amount: number)
		splashPart.CFrame = CFrame.new(at.X, Layout.WATER + 0.2, at.Z)
		drops:Emit(amount)
		local r = rings[ringNext]
		ringNext = ringNext % #rings + 1
		r.t = 0
		r.p.CFrame = CFrame.new(at.X, Layout.WATER + 0.12, at.Z) * upright
	end
	Route.splash = splash

	-- ------------------------------------------------------------ what is drawn
	local built = 0
	local known = false -- false until the server has told us how far the route goes
	local lastCentre, lastBuilt = -1e9, -1
	local anims: { [number]: number } = {} -- piece -> seconds since bought

	local function refresh(centre: number)
		if centre == lastCentre and built == lastBuilt then
			return
		end
		lastCentre, lastBuilt = centre, built
		-- slide the window so all 70 pieces are used when the player stands near either end
		local lo = math.max(1, math.min(centre - BEHIND, built - POOL + 1))
		for i = 0, POOL - 1 do
			local slot = slots[i]
			local n = lo + (i - lo) % POOL
			if n > built then
				if slot.n then
					slot.n = nil
					slot.folder.Parent = nil
				end
			elseif slot.n ~= n then
				place(slot, n)
			end
		end
	end

	local function settle(n: number)
		anims[n] = nil
		local slot = slots[n % POOL]
		if slot.n == n then
			for p, cf in slot.rest do
				p.CFrame = cf
			end
			for _, p in slot.planks do
				p.Transparency = 0
			end
		end
	end

	-- ------------------------------------------------------------ end of the route: ghost, sign, barrier
	local tip = Instance.new("Folder")
	tip.Name = "NextPassage"
	tip.Parent = root
	local ghosts = {}
	for k = 1, PLANKS do
		ghosts[k] = part(tip, "Ghost", Vector3.new(Layout.WALK_W - 0.4, 0.4, 1.7), Ui.GREEN, { Material = Enum.Material.Neon, Transparency = 0.6 })
	end
	local barrier = part(tip, "Barrier", Vector3.new(18, 16, 1), BLACK, { Transparency = 1, CanCollide = true })
	local boom = {}
	for k = 1, 6 do
		boom[k] = part(tip, "Boom", Vector3.new(2, 0.9, 0.7), if k % 2 == 0 then WHITE else Ui.RED)
	end
	local board = part(tip, "PriceBoard", Vector3.new(11, 5.6, 0.5), Ui.NAVY)
	local trim = part(tip, "PriceTrim", Vector3.new(11.8, 6.4, 0.4), Ui.GOLD)
	local legs = {}
	for k = 1, 2 do
		legs[k] = part(tip, "Leg", Vector3.new(0.8, 9, 0.8), WHITE, { Material = Enum.Material.Wood })
	end
	local signGui = Ui.make("SurfaceGui", {
		Name = "PassageSign", Adornee = board, Face = Enum.NormalId.Back, SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 40, LightInfluence = 0, MaxDistance = 260, ResetOnSpawn = false, Parent = gui,
	})
	local title = Ui.label("", { Size = UDim2.fromScale(0.92, 0.24), Position = UDim2.fromScale(0.04, 0.06), Parent = signGui })
	local price = Ui.label("", { Size = UDim2.fromScale(0.92, 0.4), Position = UDim2.fromScale(0.04, 0.3), Parent = signGui })
	local hint = Ui.label("", { Size = UDim2.fromScale(0.92, 0.2), Position = UDim2.fromScale(0.04, 0.74), Parent = signGui })
	local tipAt = -1

	local function moveTip()
		if tipAt == built then
			return
		end
		tipAt = built
		local at = frame(built)
		barrier.CFrame = at * CFrame.new(0, 6, -1.9) -- far enough out to walk straight through the door of a room at the tip
		for k, p in boom do
			p.CFrame = at * CFrame.new((k - 3.5) * 2, 2.6, -1.4)
		end
		for k, p in ghosts do
			p.CFrame = frame(built + (k - 0.5) / PLANKS) * CFrame.new(0, -0.2, 0)
		end
		local s = at * CFrame.new(0, 7.6, -1.6)
		board.CFrame = s
		trim.CFrame = s * CFrame.new(0, 0, -0.2)
		legs[1].CFrame, legs[2].CFrame = s * CFrame.new(-6.2, -3.2, -0.1), s * CFrame.new(6.2, -3.2, -0.1)
		local wood = Ui.rgb(Config.Regions[Core.regionOf(math.max(1, built))].wood):Lerp(BLACK, 0.3)
		legs[1].Color, legs[2].Color = wood, wood
	end

	local function setText(l: any, text: string, color: Color3?)
		if l.Text ~= text then
			l.Text = text
		end
		if color and l.TextColor3 ~= color then
			l.TextColor3 = color
		end
	end

	local function updateSign()
		if not known then
			return
		end
		local n = built + 1
		local why, info = Core.passageBlock(Ctx.state, Ctx.rt)
		local color = Ui.RED
		if why == "end" then
			setText(title, "THE EDGE OF THE SEA")
			setText(price, "Route complete", Ui.GOLD)
			setText(hint, `All {Config.TOTAL} passages are yours`)
			color = Ui.GOLD
		elseif why == "voyage" then
			-- a region's first passage needs the voyage before it; the last stretch needs voyage 8 itself
			local starts = Config.Regions[info].from == n
			setText(title, if starts then `🔒 {Config.Regions[info].name}` else "🔒 The last water")
			setText(price, `Voyage {if starts then info - 1 else info}`, Ui.GOLD)
			setText(hint, "Beat the guardian, then set sail")
		elseif why == "rate" then
			setText(title, `Passage {n}`)
			setText(price, `{Config.Currencies.cash.icon} {Format.num(info)}/s`, Ui.GOLD)
			setText(hint, `Earn more: you make {Format.num(Core.rate(Ctx.state, Ctx.rt, "cash"))}/s`)
		elseif why == "boss" then
			local room = Config.RoomById[info]
			setText(title, `🔒 {if Config.Regions[Core.regionOf(n)].from == n then Config.Regions[Core.regionOf(n)].name else "The last water"}`)
			setText(price, `⚔️ {room.name}`, Ui.GOLD)
			setText(hint, `Win again at passage {room.piece} to pass`)
		else
			local cur, cost = Core.passage(n)
			setText(title, `Passage {n}`)
			setText(price, `{Config.Currencies[cur].icon} {Format.num(cost)}`, if why then Color3.fromRGB(255, 150, 140) else Color3.fromRGB(150, 255, 140))
			setText(hint, if why then `You have {Format.num(Ctx.cur(cur))}` else "Walk here to open it")
			color = if why then Ui.RED else Ui.GREEN
		end
		for _, p in ghosts do
			p.Color = color
			p.Transparency = if why ~= "end" then 0.6 else 1
		end
		for k, p in boom do
			if k % 2 == 1 then
				p.Color = color
			end
		end
	end

	local function setBuilt(n: number, celebrate: boolean)
		if n == built and known then
			return
		end
		local from = built
		built = n
		if n < from then
			anims = {}
			lastBuilt = -1
		end
		refresh(if lastCentre < -1e8 then math.max(1, n) else lastCentre)
		moveTip()
		if celebrate and known then
			-- with fast auto-buy only the newest few drop in; the rest simply appear
			for i = math.max(from + 1, n - 3), n do
				if slots[i % POOL].n == i then
					anims[i] = 0
				end
			end
		end
		known = true
		updateSign()
	end

	-- ------------------------------------------------------------ doors and gates
	type Block = { open: boolean?, look: { any }, gui: any, isOpen: () -> boolean }
	local blocks: { [Instance]: Block } = {}

	local function faceTowards(p: any, dir: Vector3): Enum.NormalId
		local best, id = -2, Enum.NormalId.Front
		for _, f in { Enum.NormalId.Front, Enum.NormalId.Back, Enum.NormalId.Left, Enum.NormalId.Right } do
			local d = p.CFrame:VectorToWorldSpace(Vector3.fromNormalId(f)):Dot(dir)
			if d > best then
				best, id = d, f
			end
		end
		return id
	end

	local function applyBlock(b: Block)
		local open = b.isOpen()
		if open == b.open then
			return
		end
		local first = b.open == nil
		b.open = open
		for _, l in b.look do
			l.part.CanCollide = not open and l.collide
			l.part.CanQuery = not open
			if open and not first then
				Ui.tween(l.part, 0.7, { Transparency = 1 })
			else
				l.part.Transparency = if open then 1 else l.clear
			end
			for _, g in l.guis do
				g.Enabled = not open
			end
		end
		if b.gui then
			b.gui.Enabled = not open
		end
	end

	local function addBlock(inst: any, dir: Vector3, name: string, line: string, isOpen: () -> boolean)
		if blocks[inst] then
			return
		end
		local parts = if inst:IsA("BasePart") then { inst } else {}
		for _, d in inst:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(parts, d)
			end
		end
		local look, biggest, area = {}, nil :: any, 0
		for _, p in parts do
			local guis = {}
			for _, g in p:GetChildren() do
				if g:IsA("SurfaceGui") or g:IsA("BillboardGui") then
					table.insert(guis, g)
				end
			end
			table.insert(look, { part = p, collide = p.CanCollide, clear = p.Transparency, guis = guis })
			local s = p.Size
			local a = s.Y * math.max(s.X, s.Z)
			if a > area then
				biggest, area = p, a
			end
		end
		local sign = nil
		if biggest then
			sign = Ui.make("SurfaceGui", {
				Name = "DoorSign", Adornee = biggest, Face = faceTowards(biggest, dir), SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
				PixelsPerStud = if math.max(biggest.Size.X, biggest.Size.Z) > 40 then 11 else 24, LightInfluence = 0, MaxDistance = 320, ResetOnSpawn = false, Parent = gui,
			})
			Ui.make("Frame", {
				BackgroundColor3 = Ui.NAVY, BackgroundTransparency = 0.15, AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.45), Size = UDim2.new(0.86, 0, 0, 150), Parent = sign,
			}, {
				Ui.corner(18), Ui.stroke(5, Ui.GOLD),
				Ui.make("UISizeConstraint", { MaxSize = Vector2.new(620, 150) }),
				Ui.label(`🔒 {name}`, { Size = UDim2.fromScale(0.92, 0.5), Position = UDim2.fromScale(0.04, 0.06) }),
				Ui.label(line, { Size = UDim2.fromScale(0.92, 0.32), Position = UDim2.fromScale(0.04, 0.58), TextColor3 = Ui.GOLD }),
			})
		end
		local b: Block = { open = nil, look = look, gui = sign, isOpen = isOpen }
		blocks[inst] = b
		applyBlock(b)
	end

	local function watch(tag: string, add: (any) -> ())
		CollectionService:GetInstanceAddedSignal(tag):Connect(add)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(function(inst)
			local b = blocks[inst]
			if b then
				blocks[inst] = nil
				if b.gui then
					b.gui:Destroy()
				end
			end
		end)
		for _, inst in CollectionService:GetTagged(tag) do
			add(inst)
		end
	end
	watch("RoomDoor", function(inst)
		local room = Config.RoomById[inst:GetAttribute("Room") or ""]
		if room then
			addBlock(inst, Vector3.xAxis, room.name, `Opens at passage {room.piece}`, function()
				return known and built >= room.piece
			end)
		end
	end)
	watch("RegionGate", function(inst)
		local i = inst:GetAttribute("Region")
		local region = Config.Regions[i]
		if region then
			local boss = Config.RoomById["boss" .. (i - 1)]
			addBlock(inst, Vector3.zAxis, region.name, if boss then `Finish Voyage {i - 1}, then beat {boss.name} again` else "", function()
				return i <= 1 or Ctx.state.passed[tostring(i - 1)] == true
			end)
		end
	end)
	local function applyBlocks()
		for _, b in blocks do
			applyBlock(b)
		end
	end

	-- ------------------------------------------------------------ footing before the first update, and the rescue
	local pad = part(root, "ArrivalPad", Vector3.new(Layout.WALK_W + 4, 2, 90), BLACK, { Transparency = 1, CanCollide = true })
	local rescued = -1

	local function centreOf(at: Vector3): number
		return math.clamp(math.floor(Layout.pieceAt(at.Z) + 0.5), 0, Config.TOTAL)
	end

	-- Runs before physics each step, so a teleported character always lands on planks.
	local function footing()
		local hrp = Ctx.root()
		if not hrp then
			return
		end
		local pos = hrp.CFrame.Position
		if not known then
			pad.CFrame = CFrame.new(Layout.sway(Layout.pieceAt(pos.Z)), Layout.FLOOR - 1, pos.Z)
			return
		elseif pad.Parent then
			pad.Parent = nil
		end
		refresh(centreOf(pos))
		if pos.Y < Layout.WATER + 1.2 and not Ctx.sailing and os.clock() - rescued > 0.4 then
			local hum = hrp.Parent and hrp.Parent:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health <= 0 then
				return
			end
			rescued = os.clock()
			splash(pos, 24)
			local piece = math.clamp(Layout.pieceAt(pos.Z), -4, math.max(-0.5, built - 0.3))
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			hrp.CFrame = frame(piece) * CFrame.new(0, 4, 0)
			refresh(centreOf(hrp.CFrame.Position))
		end
	end

	-- ------------------------------------------------------------ per frame
	local clock, tick = 0, 0
	RunService.PreSimulation:Connect(footing)
	RunService.Heartbeat:Connect(function(dt)
		clock += dt
		for n, t in anims do
			local slot = slots[n % POOL]
			if slot.n ~= n then
				anims[n] = nil
				continue
			end
			local now = t + dt
			anims[n] = now
			for k, p in slot.planks do
				local f = math.clamp((now - (k - 1) * 0.07) / DROP, 0, 1)
				p.Transparency = if f <= 0 then 1 else 0
				p.CFrame = slot.rest[p] * CFrame.new(0, (1 - bounce(f)) * 9, 0) * CFrame.Angles(0, 0, (1 - f) * (if k % 2 == 0 then 0.35 else -0.35))
			end
			local up = math.clamp((now - 0.2) / 0.35, 0, 1)
			local rise = CFrame.new(0, -5 * (1 - up) ^ 2, 0)
			for _, p in { slot.post, slot.cap, slot.ropes[1], slot.ropes[2] } do
				p.CFrame = rise * slot.rest[p]
			end
			if t < 0.25 and now >= 0.25 then
				splash((frame(n - 0.5) * CFrame.new(6, 0, 0)).Position, 14)
			end
			if now > DROP + PLANKS * 0.07 + 0.2 then
				settle(n)
			end
		end
		for _, r in rings do
			if r.t < 0.8 then
				r.t += dt
				local f = math.min(1, r.t / 0.8)
				r.p.Size = Vector3.new(0.12, 5 + 14 * f, 5 + 14 * f)
				r.p.Transparency = 0.45 + 0.55 * f
			end
		end
		-- buoys near the player ride the swell, every other frame
		tick += 1
		if tick % 2 == 0 then
			for i = 0, POOL - 1, 2 do
				local slot = slots[i]
				local n = slot.n
				if n and slot.buoy and math.abs(n - lastCentre) < 18 then
					local swell = CFrame.new(0, math.sin(clock * 1.7 + n) * 0.28, 0)
					for _, p in slot.buoy do
						p.CFrame = swell * slot.rest[p]
					end
				end
			end
		end
	end)

	-- ------------------------------------------------------------ data
	local function sync(s: any)
		setBuilt(s.piece or 0, true)
		updateSign()
		applyBlocks()
	end
	Ctx.on("lite", sync)
	Ctx.on("state", sync)
	Ctx.on("ev:passage", function(n)
		if n > built then
			Ctx.state.piece = math.max(Ctx.state.piece, n) -- so the sign shows the next price at once
			setBuilt(n, true)
			applyBlocks()
		end
	end)
	Ctx.on("ev:gateOpen", function(region)
		Ctx.state.passed[tostring(region)] = true
		updateSign()
		applyBlocks()
	end)
	Ctx.on("ev:voyage", function(n)
		Ctx.state.voyage = n
		Ctx.state.piece = Config.Regions[n].from - 1
		setBuilt(Ctx.state.piece, false)
		applyBlocks()
	end)
	refresh(0)
	moveTip()
end

return Route
