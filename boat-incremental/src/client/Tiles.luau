--!strict
-- Per-player looks for shared scenery: shipyard chart tiles, ghosted machines, towers and wrecks, and the sugar belt.
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Core = require(Shared:WaitForChild("Core")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("BoardKit")) :: any

local Tiles = {}

local NEAR = 130
local PPS = 28 -- label pixels per stud
local LOOK = { -- rim = the tile itself, plate = the label's background
	owned = { rim = Color3.fromRGB(40, 215, 190), plate = Color3.fromRGB(18, 84, 88), text = Color3.new(1, 1, 1), neon = false },
	ready = { rim = Color3.fromRGB(255, 232, 160), plate = Color3.fromRGB(120, 88, 24), text = Color3.fromRGB(255, 214, 84), neon = true },
	short = { rim = Color3.fromRGB(255, 146, 48), plate = Color3.fromRGB(112, 58, 28), text = Color3.fromRGB(255, 206, 160), neon = false },
	locked = { rim = Color3.fromRGB(44, 48, 72), plate = Color3.fromRGB(26, 29, 48), text = Color3.fromRGB(128, 136, 170), neon = false },
}

local function near(p: Vector3, eye: Vector3): boolean
	return (p - eye).Magnitude < NEAR
end

-- Sparkles and an expanding ring. Everything is client-made and removed after a second.
local function burst(folder: Instance, at: Vector3, color: Color3, size: number)
	local ring = Ui.make("Part", {
		Name = "Burst", Shape = Enum.PartType.Cylinder, Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false,
		Material = Enum.Material.Neon, Color = color, Transparency = 0.25, Size = Vector3.new(0.3, 2, 2),
		CFrame = CFrame.new(at + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, math.pi / 2), Parent = folder,
	})
	local sparks = Ui.make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/sparkles_main.dds", Color = ColorSequence.new(color, Color3.new(1, 1, 1)), LightEmission = 0.8,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.5, 1), Speed = NumberRange.new(12, 26), SpreadAngle = Vector2.new(180, 180), Acceleration = Vector3.new(0, -24, 0),
		Rate = 0, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-180, 180), Parent = ring,
	})
	sparks:Emit(36)
	Ui.tween(ring, 0.55, { Size = Vector3.new(0.3, size, size), Transparency = 1 })
	task.delay(1.2, function()
		ring:Destroy()
	end)
end

function Tiles.start(Ctx: any)
	local playerGui = Ctx.player:WaitForChild("PlayerGui")
	local labels = Instance.new("Folder")
	labels.Name = "TileLabels"
	labels.Parent = playerGui
	local folder = Instance.new("Folder")
	folder.Name = "ClientTiles"
	folder.Parent = workspace

	local function watch(tag: string, add: (any) -> (), remove: (any) -> ())
		CollectionService:GetInstanceAddedSignal(tag):Connect(add)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(remove)
		for _, inst in CollectionService:GetTagged(tag) do
			add(inst)
		end
	end

	-- ------------------------------------------------------------ chart tiles
	type Tile = { part: BasePart, node: any, look: string, pad: BasePart?, gui: any, plate: any, edge: any, name: any, effect: any, price: any }
	local tiles: { [BasePart]: Tile } = {}
	Tiles.tiles = tiles

	-- The label sits on its own invisible slab just above the tile. The slab's Front face points up with its top edge towards the
	-- back of the room (-X), so the text reads upright from the door whichever way the tile itself was turned.
	local function label(t: Tile)
		local part = t.part
		local r = part.CFrame
		local s = part.Size
		local across = math.abs(r.RightVector.Z) * s.X + math.abs(r.UpVector.Z) * s.Y + math.abs(r.LookVector.Z) * s.Z
		local deep = math.abs(r.RightVector.X) * s.X + math.abs(r.UpVector.X) * s.Y + math.abs(r.LookVector.X) * s.Z
		local high = math.abs(r.RightVector.Y) * s.X + math.abs(r.UpVector.Y) * s.Y + math.abs(r.LookVector.Y) * s.Z
		local look, up = Vector3.new(0, 1, 0), Vector3.new(-1, 0, 0)
		local top = r.Position + Vector3.new(0, high / 2 + 0.06, 0)
		local pad = Ui.make("Part", {
			Name = "TileLabel", Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false, Transparency = 1,
			Size = Vector3.new(across, deep, 0.05), CFrame = CFrame.fromMatrix(top, look:Cross(up), up, -look), Parent = folder,
		})
		local W, H = across * PPS, deep * PPS
		local gui = Ui.make("SurfaceGui", {
			Name = t.node.id, Adornee = pad, Face = Enum.NormalId.Front, SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud, PixelsPerStud = PPS,
			MaxDistance = NEAR, LightInfluence = 0, ResetOnSpawn = false, ClipsDescendants = true, Active = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		})
		local m = 14
		t.plate = Kit.box(gui, m, m, W - 2 * m, H - 2 * m, LOOK.locked.plate, 18, 4, LOOK.locked.rim)
		t.edge = t.plate:FindFirstChildOfClass("UIStroke")
		local w, h = W - 2 * m, H - 2 * m
		t.name = Kit.text(t.plate, t.node.name, 10, h * 0.06, w - 20, h * 0.29, { max = 46 })
		t.effect = Kit.text(t.plate, if t.node.flat then `+{t.node.flat}` else Kit.effect("pow", t.node.mult), 10, h * 0.35, w - 20, h * 0.32, { max = 60 })
		t.price = Kit.text(t.plate, "", 10, h * 0.68, w - 20, h * 0.26, { max = 40 })
		t.pad, t.gui = pad, gui
		gui.Parent = labels
	end

	local function paint(t: Tile)
		local n = t.node
		local state = Core.nodeState(Ctx.state, n.id)
		local price = Core.nodePrice(n)
		local look = if state == "owned" then "owned" elseif state == "locked" then "locked" elseif (Ctx.state.cur[n.cur] or 0) >= price then "ready" else "short"
		if t.look ~= look then
			t.look = look
			local l = (LOOK :: any)[look]
			t.part.Color = l.rim
			t.part.Material = if l.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
			t.plate.BackgroundColor3 = l.plate
			t.edge.Color = if look == "ready" then Color3.new(1, 1, 1) else l.rim
			t.name.TextColor3 = if look == "ready" then Color3.new(1, 1, 1) else l.text
			t.effect.TextColor3 = l.text
			t.price.TextColor3 = l.text
		end
		-- a row waiting for a voyage says so; a row waiting for the tile below shows its price
		Kit.put(t.price, "Text", if look == "owned" then "OWNED" elseif n.voyage > Ctx.state.voyage then `🔒 Voyage {n.voyage}` elseif n.piece and Ctx.state.maxPiece < n.piece then `🔒 Reach passage {n.piece}` else (if look == "locked" then "🔒 " else "") .. Kit.neat(Kit.money(n.cur, price)))
	end

	watch("TreeTile", function(part)
		local node = Config.NodeById[part:GetAttribute("Node") or ""]
		if part:IsA("BasePart") and node and not tiles[part] then
			tiles[part] = { part = part, node = node, look = "", pad = nil, gui = nil, plate = nil, edge = nil, name = nil, effect = nil, price = nil }
		end
	end, function(part)
		local t = tiles[part]
		if t then
			tiles[part] = nil
			if t.pad then
				t.pad:Destroy()
				t.gui:Destroy()
			end
		end
	end)
	Ctx.on("ev:node", function(id: string)
		for _, t in tiles do
			if t.node.id == id then
				burst(folder, t.part.CFrame.Position + Vector3.new(0, 0.5, 0), LOOK.owned.rim, 24)
				if t.plate then
					t.plate.BackgroundColor3 = Color3.new(1, 1, 1)
					Ui.tween(t.plate, 0.5, { BackgroundColor3 = LOOK.owned.plate })
				end
			end
		end
	end)

	-- ------------------------------------------------------------ ghosts: machines, towers, wrecks
	type Saved = { t: number, color: Color3, material: Enum.Material, collide: boolean }
	type Ghost = { root: Instance, upgrade: string, index: number, state: string, parts: { [Instance]: Saved }, fx: { [Instance]: boolean }, link: RBXScriptConnection? }
	local ghosts: { [Instance]: Ghost } = {}
	Tiles.ghosts = ghosts

	local function haunt(g: Ghost, inst: any)
		if inst:IsA("BasePart") then
			local saved = g.parts[inst]
			if not saved then
				saved = { t = inst.Transparency, color = inst.Color, material = inst.Material, collide = inst.CanCollide }
				g.parts[inst] = saved
			end
			if g.state == "real" then
				inst.Transparency, inst.Color, inst.Material, inst.CanCollide = saved.t, saved.color, saved.material, saved.collide
			elseif g.state ~= "" then
				local see = if g.state == "next" then 0.55 else 0.86 -- the one you can buy next stands out
				inst.Transparency = math.max(saved.t, see)
				inst.Color = saved.color:Lerp(Color3.fromRGB(190, 230, 255), 0.75)
				inst.Material = Enum.Material.SmoothPlastic
				inst.CanCollide = false
			end
		elseif inst:IsA("Light") or inst:IsA("ParticleEmitter") or inst:IsA("Fire") or inst:IsA("Smoke") or inst:IsA("Beam") or inst:IsA("BillboardGui") or inst:IsA("SurfaceGui") then
			if g.fx[inst] == nil then
				g.fx[inst] = inst.Enabled
			end
			inst.Enabled = g.state == "real" and g.fx[inst]
		end
	end
	local bought: { [string]: number } = {} -- upgrade id -> when it was last bought, so only real purchases sparkle
	local function centre(root: any): Vector3
		return if root:IsA("Model") then root:GetPivot().Position else root.CFrame.Position
	end
	local function haunting(g: Ghost)
		local level = Ctx.state.lv[g.upgrade] or 0
		local state = if g.index <= level then "real" elseif g.index == level + 1 then "next" else "ghost"
		if state == g.state then
			return
		end
		if state == "real" and g.state ~= "" and os.clock() - (bought[g.upgrade] or -10) < 3 then
			local ok, p = pcall(centre, g.root)
			if ok then
				burst(folder, p, Kit.color(Config.Upgrades[g.upgrade].cur), 26)
			end
		end
		g.state = state
		haunt(g, g.root)
		for _, d in g.root:GetDescendants() do
			haunt(g, d)
		end
	end
	local GHOST: { [string]: string } = { Machine = "machines", Tower = "towers", Wreck = "wrecks" }
	for tag, upgrade in GHOST do
		watch(tag, function(root)
			if ghosts[root] then
				return
			end
			local g: Ghost = { root = root, upgrade = upgrade, index = root:GetAttribute("Index") or 1, state = "", parts = {}, fx = {}, link = nil }
			ghosts[root] = g
			-- streaming can deliver a model's parts after the model
			g.link = root.DescendantAdded:Connect(function(d: Instance)
				haunt(g, d)
			end)
			haunting(g)
		end, function(root)
			local g = ghosts[root]
			if g then
				ghosts[root] = nil
				if g.link then
					g.link:Disconnect()
				end
			end
		end)
	end
	Ctx.on("ev:upgrade", function(id: string)
		bought[id] = os.clock()
	end)
	local function hauntAll()
		for _, g in ghosts do
			haunting(g)
		end
	end
	Ctx.on("state", hauntAll)

	-- ------------------------------------------------------------ the sugar belt
	local CANDY = { Color3.fromRGB(255, 90, 150), Color3.fromRGB(255, 214, 80), Color3.fromRGB(110, 225, 255), Color3.fromRGB(160, 240, 120), Color3.fromRGB(200, 130, 255), Color3.fromRGB(255, 255, 255) }
	local belts: { [BasePart]: { sweets: { BasePart }, t: number } } = {}
	Tiles.belts = belts
	local function clear(belt: any)
		for _, c in belt.sweets do
			c:Destroy()
		end
		belt.sweets = {}
	end
	watch("Conveyor", function(part)
		if part:IsA("BasePart") and not belts[part] then
			belts[part] = { sweets = {}, t = 0 }
		end
	end, function(part)
		if belts[part] then
			clear(belts[part])
			belts[part] = nil
		end
	end)
	-- Belt axis: the longest horizontal side, running from machine 1 towards the last machine.
	local function flow(part: BasePart): (Vector3, number, number)
		local cf, s = part.CFrame, part.Size
		local axis, length = cf.RightVector, s.X
		if s.Z > s.X then
			axis, length = cf.LookVector, s.Z
		end
		local first, last, fi, li = nil, nil, math.huge, -math.huge
		for _, g in ghosts do
			if g.upgrade == "machines" then
				local ok, p = pcall(centre, g.root)
				if ok and g.index < fi then
					first, fi = p, g.index
				end
				if ok and g.index > li then
					last, li = p, g.index
				end
			end
		end
		if first and last and (last - first):Dot(axis) < 0 then
			axis = -axis
		end
		return axis, length, s.Y / 2
	end

	RunService.RenderStepped:Connect(function(dt: number)
		if next(belts) == nil then
			return
		end
		local camera = workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else Vector3.new()
		for part, belt in belts do
			local on = Core.roomOpen(Ctx.state, "factory") and Core.rate(Ctx.state, Ctx.rt, "sugar") > 0 and near(part.CFrame.Position, eye)
			if not on then
				if #belt.sweets > 0 then
					clear(belt)
				end
				continue
			end
			local axis, length, lift = flow(part)
			local want = math.clamp(math.floor(length / 5), 3, 14)
			while #belt.sweets < want do
				local i = #belt.sweets + 1
				local ball = i % 2 == 0
				table.insert(belt.sweets, Ui.make("Part", {
					Name = "Sweet", Shape = if ball then Enum.PartType.Ball else Enum.PartType.Block, Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false,
					Material = Enum.Material.SmoothPlastic, Color = CANDY[(i - 1) % #CANDY + 1], Size = if ball then Vector3.new(1.7, 1.7, 1.7) else Vector3.new(1.5, 1.2, 1.5), Parent = folder,
				}))
			end
			local quick = (Ctx.state.lv.sugarBelt or 0) / Config.Upgrades.sugarBelt.max
			belt.t = (belt.t + dt * (6 + 14 * quick) / length) % 1
			for i, c in belt.sweets do
				local f = (belt.t + (i - 1) / want) % 1
				local p = part.CFrame.Position + axis * (f - 0.5) * (length - 1.6) + Vector3.new(0, lift + c.Size.Y / 2, 0)
				c.CFrame = CFrame.lookAlong(p, axis) * CFrame.Angles(0, i * 1.3, 0)
			end
		end
	end)

	-- ------------------------------------------------------------ slow loop: tiles near the player
	local acc, pulse = 0, 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		pulse += dt
		if acc < 0.1 then
			return
		end
		acc = 0
		local root = Ctx.root()
		local camera = workspace.CurrentCamera
		local eye = if root then root.Position elseif camera then camera.CFrame.Position else Vector3.new()
		local wave = 0.5 + 0.5 * math.sin(pulse * 4)
		local built = 0
		for part, t in tiles do
			local close = near(part.CFrame.Position, eye)
			if close and not t.gui and built < 6 then
				built += 1
				label(t)
			end
			if t.gui then
				Kit.put(t.gui, "Enabled", close)
				if close then
					paint(t)
					if t.look == "ready" then
						t.part.Color = LOOK.ready.rim:Lerp(Color3.fromRGB(255, 190, 60), wave)
						t.edge.Thickness = 4 + 3 * wave
					end
				end
			end
		end
	end)
end

return Tiles
