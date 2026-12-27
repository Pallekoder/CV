--!strict
-- Boats on the canal: mine follows me (or I sail it), other players' boats wait in the outer lanes.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Core = require(Shared:WaitForChild("Core")) :: any
local Layout = require(Shared:WaitForChild("Layout")) :: any
local BoatBuilder = require(Shared:WaitForChild("BoatBuilder")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any

local BoatView = {}

local PIECE = Config.PIECE
local SAIL_SPEED = 3 -- times walking speed
local MAX_OTHERS = 8
local OTHER_RANGE = 600 -- studs along the canal
local OTHER_LANES = { 58, 82 }
local BACK_WALL = 38 -- open water behind piece 0
local DROP_TIME = 1.1

type Boat = {
	model: Model, root: BasePart, stage: number, length: number, beam: number, helm: CFrame,
	pos: number, -- piece, fractional
	x: number, shift: number, speed: number, seed: number, foam: { ParticleEmitter }, trail: Trail?, foamOn: boolean,
	gold: boolean, lane: number, berth: number, goal: number, -- other players' boats: where they are heading
}
type Spinner = { weld: Weld, base: CFrame, rate: number }

local folder: Folder
local templates: { [number]: Model } = {}

-- ================================================================ building
local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Rate = 0
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end

local function addWake(boat: Boat)
	local half, w = boat.length / 2, boat.beam / 2
	local function at(x: number, y: number, z: number): Attachment
		local a = Instance.new("Attachment")
		a.CFrame = CFrame.new(x, y, z)
		a.Parent = boat.root
		return a
	end
	local trail = Instance.new("Trail")
	trail.Attachment0 = at(-w * 0.8, 0.12, half + 0.5)
	trail.Attachment1 = at(w * 0.8, 0.12, half + 0.5)
	trail.Color = ColorSequence.new(Color3.fromRGB(235, 250, 255))
	trail.Transparency = NumberSequence.new(0.45, 1)
	trail.WidthScale = NumberSequence.new(1, 1.7)
	trail.Lifetime = 1.6
	trail.MinLength = 1
	trail.LightInfluence = 0.6
	trail.Enabled = false
	trail.Parent = boat.root
	boat.trail = trail
	local size = 1 + boat.beam * 0.14
	for _, p in { { -w * 0.35, -half * 0.8 }, { w * 0.35, -half * 0.8 }, { 0, half } } do
		table.insert(boat.foam, emitter(at(p[1], 0.3, p[2]), {
			Color = ColorSequence.new(Color3.fromRGB(240, 252, 255)),
			Size = NumberSequence.new(size * 0.5, size * 1.6),
			Transparency = NumberSequence.new(0.35, 1),
			Lifetime = NumberRange.new(0.5, 1),
			Speed = NumberRange.new(2, 6),
			SpreadAngle = Vector2.new(50, 50),
			Acceleration = Vector3.new(0, -7, 0),
			RotSpeed = NumberRange.new(-60, 60),
		}))
	end
end

-- Golden Hull pass: the hull and its caps turn to polished gold; lights and decks stay as they are.
local GOLD_HULL = Color3.fromRGB(255, 190, 48)
local function gild(model: Model)
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") and p.Name == "Hull" then
			p.Color, p.Material, p.Reflectance = GOLD_HULL, Enum.Material.Metal, 0.22
		end
	end
end

local function newBoat(stage: number, solid: boolean, pos: number, x: number, seed: number, gold: boolean): Boat
	if not templates[stage] then
		templates[stage] = BoatBuilder.build(stage)
	end
	local model = templates[stage]:Clone()
	local info = BoatBuilder.info(stage)
	if gold then
		gild(model)
	end
	if not solid then
		for _, p in model:GetDescendants() do
			if p:IsA("BasePart") then
				p.CanCollide, p.CanQuery = false, false
			end
		end
	end
	local boat: Boat = {
		model = model, root = model.PrimaryPart :: BasePart, stage = stage, length = info.length, beam = info.beam, helm = info.helm,
		pos = pos, x = x, shift = 0, speed = 0, seed = seed, foam = {}, trail = nil, foamOn = false,
		gold = gold, lane = x, berth = 0, goal = pos,
	}
	addWake(boat)
	return boat
end

-- ================================================================ motion
-- Layout.sway divides by zero at exactly 5.5 (two rooms 11 apart), and Layout.dir samples half a piece either side.
local function safe(piece: number): number
	return if piece * 2 % 1 == 0 then piece + 0.001 else piece
end

local function canalFrame(piece: number, x: number): CFrame
	piece = safe(piece)
	local dx, dz = Layout.dir(piece)
	local at = Vector3.new(x + Layout.sway(piece), Layout.WATER, Layout.z(piece))
	return CFrame.lookAt(at, at + Vector3.new(dx, 0, dz))
end

-- Small boats rock a lot, yachts barely.
local function pose(boat: Boat, now: number, lift: number): CFrame
	local calm = math.clamp(14 / boat.length, 0.12, 1)
	local t = now + boat.seed
	local bow = math.clamp(boat.speed / 90, -0.4, 1) * 0.09 * calm
	return canalFrame(boat.pos + boat.shift / PIECE, boat.x)
		* CFrame.new(0, math.sin(t * 1.5) * (0.1 + 0.12 * calm) + lift, 0)
		* CFrame.Angles(math.sin(t * 1.1) * 0.03 * calm + bow, 0, math.sin(t * 0.9 + 1) * 0.06 * calm)
end

local function setFoam(boat: Boat)
	local moving = math.abs(boat.speed) > 5
	if moving then
		local rate = math.min(26, math.abs(boat.speed) * 0.35)
		for _, e in boat.foam do
			if math.abs(e.Rate - rate) > 3 then
				e.Rate = rate
			end
		end
	end
	if moving ~= boat.foamOn then
		boat.foamOn = moving
		if boat.trail then
			boat.trail.Enabled = moving
		end
		if not moving then
			for _, e in boat.foam do
				e.Rate = 0
			end
		end
	end
end

-- ================================================================ start
function BoatView.start(Ctx: any)
	folder = Instance.new("Folder")
	folder.Name = "Boats"
	folder.Parent = workspace
	local player: Player = Ctx.player

	local mine: Boat? = nil
	local spinners: { Spinner } = {}
	local shows: { Spinner } = {}
	local glows: { BasePart } = {}
	local decks: { BasePart } = {}
	local dropAt = -100 -- when the current launch celebration began
	local builtAt = -100
	local clock = 0

	-- ------------------------------------------------------------ sailing state
	local throttle, stick = 0, 0
	local holdFwd, holdBack = false, false
	local lastSet: Vector3? = nil
	local boardedAt = 0
	local walk = 24
	local oldZoom = 0.5
	local charConns: { RBXScriptConnection } = {}

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Sail"
	prompt.ObjectText = "My boat"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 11
	prompt.HoldDuration = 0
	prompt.Enabled = false
	local promptPart = Ui.make("Part", {
		Name = "SailPrompt", Size = Vector3.new(1, 1, 1), Transparency = 1, Anchored = true,
		CanCollide = false, CanTouch = false, CanQuery = false, Parent = folder,
	})
	prompt.Parent = promptPart

	local gui = Ui.make("ScreenGui", { Name = "SailGui", ResetOnSpawn = false, Enabled = false, DisplayOrder = 5, Parent = player:WaitForChild("PlayerGui") })

	local function humanoid(): Humanoid?
		local char = player.Character
		return char and char:FindFirstChildOfClass("Humanoid")
	end

	local function setDecks(on: boolean)
		for _, p in decks do
			p.CanCollide = on
		end
	end

	-- toDock: put the character on the boardwalk beside the boat. Otherwise leave it where it is.
	local function stopSailing(toDock: boolean)
		if not Ctx.sailing then
			return
		end
		local root, hum, boat = Ctx.root(), humanoid(), mine
		-- already moved by the server (teleport, voyage): keep that position
		local taken = root ~= nil and lastSet ~= nil and (root.Position - lastSet).Magnitude > 20
		if toDock and root and boat and not taken then
			local piece = safe(math.clamp(boat.pos, 0, math.max(0, (Ctx.lite.piece or 0) - 0.5)))
			local dx, dz = Layout.dir(piece)
			local at = Vector3.new(Layout.WALK_X + Layout.sway(piece), Layout.FLOOR + 3.5, Layout.z(piece))
			root.CFrame = CFrame.lookAt(at, at + Vector3.new(dx, 0, dz))
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
		if hum then
			hum.PlatformStand = false
			if hum.Health > 0 then
				hum:ChangeState(Enum.HumanoidStateType.GettingUp)
			end
		end
		player.CameraMinZoomDistance = oldZoom
		gui.Enabled = false
		holdFwd, holdBack, throttle, stick, lastSet = false, false, 0, 0, nil
		setDecks(true)
		Ctx.sailing = false
		Ctx.fire("sailing", false)
	end

	local function startSailing()
		local root, hum, boat = Ctx.root(), humanoid(), mine
		if Ctx.sailing or not boat or not root or not hum or hum.Health <= 0 or Ctx.lite.fight then
			return
		end
		Ctx.sailing = true
		boardedAt = os.clock()
		throttle, stick, lastSet = 0, 0, nil
		boat.speed = 0
		hum.PlatformStand = true
		setDecks(false) -- the character is held in place, so nothing should push it
		oldZoom = player.CameraMinZoomDistance
		player.CameraMinZoomDistance = math.min(player.CameraMaxZoomDistance, math.clamp(boat.length * 0.5 + 9, 14, 55))
		gui.Enabled = true
		Ctx.fire("sailing", true)
	end
	prompt.Triggered:Connect(startSailing)

	-- ------------------------------------------------------------ controls
	Ui.button("Hop off", Ui.RED, function()
		stopSailing(true)
	end, { Name = "HopOff", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -118), Size = UDim2.fromOffset(150, 46), Parent = gui })
	if UserInputService.TouchEnabled then
		local function pedal(text: string, y: number, set: (boolean) -> ())
			local b = Ui.button(text, Ui.BLUE, function() end, {
				Name = text, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -190, 1, y), Size = UDim2.fromOffset(96, 58), Parent = gui,
			})
			b.InputBegan:Connect(function(input: InputObject)
				if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
					set(true)
				end
			end)
			b.InputEnded:Connect(function(input: InputObject)
				if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
					set(false)
				end
			end)
		end
		pedal("Forward", -92, function(on)
			holdFwd = on
		end)
		pedal("Reverse", -26, function(on)
			holdBack = on
		end)
	end

	UserInputService.InputBegan:Connect(function(input: InputObject)
		if Ctx.sailing and os.clock() - boardedAt > 0.4 and not UserInputService:GetFocusedTextBox()
			and (input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.ButtonX) then
			stopSailing(true)
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			stick = if math.abs(input.Position.Y) > 0.2 then input.Position.Y else 0
		end
	end)

	-- the on-screen thumbstick is only readable through Roblox's own control module
	local controls: any = nil
	if UserInputService.TouchEnabled then
		task.spawn(function()
			pcall(function()
				local module = player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule", 20)
				controls = (require(module :: ModuleScript) :: any):GetControls()
			end)
		end)
	end

	local function readThrottle(): number
		local v = stick
		if holdFwd then
			v = 1
		elseif holdBack then
			v = -1
		elseif not UserInputService:GetFocusedTextBox() then
			local up = UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up)
			local down = UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down)
			if up ~= down then
				v = if up then 1 else -1
			end
		end
		if v == 0 and controls then
			local ok, move = pcall(function()
				return controls:GetMoveVector()
			end)
			if ok and math.abs(move.Z) > 0.2 then
				v = -move.Z
			end
		end
		return math.clamp(v, -1, 1)
	end

	-- ------------------------------------------------------------ limits
	-- Stern stays off the wall behind the home dock, bow stays short of a gate that is still shut.
	local function limits(boat: Boat): (number, number)
		local half = boat.length / 2
		local hi = Ctx.lite.piece or 0
		if Ctx.sailing then -- the captain, not the hull, has to reach the end of the route to buy the next passage
			hi += math.max(0, boat.helm.Position.Z) / PIECE
		end
		local closed = Config.Regions[(Ctx.state.voyage or 0) + 2]
		if closed then
			hi = math.min(hi, closed.from - 1 - (half + 3) / PIECE)
		end
		local lo = math.max(0, (half - BACK_WALL) / PIECE)
		return lo, math.max(lo, hi)
	end

	-- ------------------------------------------------------------ my boat and its launch
	local function celebrate(boat: Boat)
		local at = Instance.new("Attachment")
		at.CFrame = CFrame.new(0, 5, 0)
		at.Parent = boat.root
		local spread = boat.length * 0.7
		for _, c in { Ui.GOLD, Ui.TEAL, Ui.RED, Color3.new(1, 1, 1) } do
			local e = emitter(at, {
				Texture = "rbxasset://textures/particles/sparkles_main.dds", Color = ColorSequence.new(c), LightEmission = 0.6,
				Size = NumberSequence.new(1.6, 0.4), Lifetime = NumberRange.new(1.4, 2.4), Speed = NumberRange.new(spread * 0.6 + 12, spread + 22),
				SpreadAngle = Vector2.new(75, 75), Acceleration = Vector3.new(0, -34, 0), Drag = 1.2, RotSpeed = NumberRange.new(-240, 240),
			})
			task.delay(DROP_TIME * 0.45, e.Emit, e, 28)
		end
		task.delay(5, at.Destroy, at)

		local board = Ui.make("BillboardGui", {
			Size = UDim2.fromOffset(420, 110), StudsOffsetWorldSpace = Vector3.new(0, math.min(30, 9 + boat.length * 0.3), 0),
			AlwaysOnTop = true, MaxDistance = 500, Adornee = boat.root, Parent = boat.root,
		})
		local holder = Ui.make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = board })
		local scale = Ui.make("UIScale", { Scale = 0.2, Parent = holder })
		Ui.label("BOAT UPGRADED!", { Size = UDim2.fromScale(1, 0.4), TextColor3 = Ui.GOLD, Parent = holder })
		Ui.label(BoatBuilder.name(boat.stage), { Size = UDim2.fromScale(1, 0.58), Position = UDim2.fromScale(0, 0.42), Parent = holder })
		Ui.tween(scale, 0.5, { Scale = 1 }, Enum.EasingStyle.Back)
		task.delay(3.4, function()
			Ui.tween(scale, 0.3, { Scale = 0 })
			task.wait(0.35)
			board:Destroy()
		end)

		-- expanding splash ring where the hull lands
		task.delay(DROP_TIME * 0.4, function()
			local cf = canalFrame(boat.pos, boat.x) * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.pi / 2)
			local ring = Ui.make("Part", {
				Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, boat.beam, boat.beam), CFrame = cf, Anchored = true, CanCollide = false,
				CanTouch = false, CanQuery = false, CastShadow = false, Material = Enum.Material.Neon, Color = Color3.fromRGB(225, 248, 255), Transparency = 0.35, Parent = folder,
			})
			local d = boat.length * 1.7
			TweenService:Create(ring, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.1, d, d), Transparency = 1 }):Play()
			task.wait(1)
			ring:Destroy()
		end)
	end

	local function setMine(stage: number, gold: boolean)
		local old = mine
		local pos = if old then old.pos else math.max(0, Ctx.where().piece)
		local boat = newBoat(stage, true, pos, Layout.BOAT_X, 0, gold)
		local lo, hi = limits(boat)
		boat.pos = math.clamp(pos, lo, hi)
		spinners, shows, glows, decks = {}, {}, {}, {}
		for _, d in boat.model:GetDescendants() do
			if d:IsA("Weld") and d.Part1 then
				if d.Name == "SpinWeld" then
					table.insert(spinners, { weld = d, base = d.C0, rate = d:GetAttribute("Spin") :: number })
				elseif d.Part1.Name == "Show" then
					table.insert(shows, { weld = d, base = d.C0, rate = d.Part1.Size.X / 2 })
				end
			elseif d:IsA("BasePart") then
				if d.Name == "Glow" and stage >= 22 then
					table.insert(glows, d)
				end
				if d.CanCollide then
					table.insert(decks, d)
				end
			end
		end
		mine = boat
		builtAt = clock
		if Ctx.sailing then
			setDecks(false)
			boat.speed = if old then old.speed else 0
			player.CameraMinZoomDistance = math.min(player.CameraMaxZoomDistance, math.clamp(boat.length * 0.5 + 9, 14, 55))
		end
		prompt.ObjectText = BoatBuilder.name(stage)
		local rose = old ~= nil and stage > old.stage
		if rose and not Ctx.sailing then
			dropAt = clock
		end
		boat.root.CFrame = pose(boat, clock, if dropAt == clock then 16 else 0)
		boat.model.Name = "MyBoat"
		boat.model.Parent = folder
		if old then
			old.model:Destroy()
		end
		if rose then
			celebrate(boat)
			Ctx.fire("boatStage", stage)
		end
	end

	local function checkStage()
		if not Ctx.ready then
			return
		end
		walk = Ctx.stats().walk or walk
		local stage = Core.boatStage(math.max(Ctx.state.maxPiece or 0, Ctx.lite.maxPiece or 0))
		-- at most one rebuild every two seconds, however fast passages are bought
		local gold = Core.hasPass(Ctx.state, "goldBoat")
		if not mine or ((stage ~= mine.stage or gold ~= mine.gold) and clock - builtAt > 2) then
			setMine(stage, gold)
		end
	end
	Ctx.on("state", checkStage)
	Ctx.on("lite", checkStage)

	-- drop from the crane, then bounce on the water
	local function lift(): number
		local t = (clock - dropAt) / DROP_TIME
		if t < 0 or t >= 1 then
			return 0
		elseif t < 0.4 then
			return 16 * (1 - (t / 0.4) ^ 2)
		end
		local u = (t - 0.4) / 0.6
		return -math.sin(u * math.pi * 3) * 2.2 * (1 - u)
	end

	local slow = 0
	local function animate(dt: number)
		for _, s in spinners do
			s.weld.C0 = s.base * CFrame.Angles(0, (clock * s.rate) % (math.pi * 2), 0)
		end
		slow += dt
		if slow < 0.1 then
			return
		end
		slow = 0
		for i, s in shows do -- beams swing from their base and change colour
			local a = 0.22 * math.sin(clock * 1.3 + i * 1.7)
			s.weld.C0 = s.base * CFrame.new(-s.rate, 0, 0) * CFrame.Angles(0, a, a * 0.7) * CFrame.new(s.rate, 0, 0)
			local part = s.weld.Part1
			if part then
				part.Color = Color3.fromHSV((clock * 0.15 + i * 0.25) % 1, 0.65, 1)
			end
		end
		if #glows > 0 then
			local c = Color3.fromHSV(0.5 + 0.36 * (0.5 + 0.5 * math.sin(clock * 0.8)), 0.7, 1)
			for _, p in glows do
				p.Color = c
			end
		end
	end

	-- ------------------------------------------------------------ other players' boats
	local others: { [Player]: Boat } = {}
	local tags: { [Player]: number } = {} -- distance scratch
	local function drop(p: Player)
		local b = others[p]
		if b then
			b.model:Destroy()
			others[p] = nil
		end
	end
	Players.PlayerRemoving:Connect(drop)

	-- beside the player when their character is streamed in, otherwise at the end of their route
	local function otherPiece(p: Player): number
		local built = p:GetAttribute("Piece") :: number? or 0
		local char = p.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		return if root then math.clamp(Layout.pieceAt(root.Position.Z), 0, built) else built
	end

	local function refreshOthers()
		local list: { Player } = {}
		if Ctx.ready and Ctx.state.set.otherBoats then
			local here = Ctx.where().piece
			for _, p in Players:GetPlayers() do
				if p ~= player and p:GetAttribute("Stage") then
					tags[p] = math.abs(otherPiece(p) - here) * PIECE
					if tags[p] < OTHER_RANGE then
						table.insert(list, p)
					end
				end
			end
			table.sort(list, function(a, b)
				return if tags[a] == tags[b] then a.UserId < b.UserId else tags[a] < tags[b]
			end)
		end
		local keep: { [Player]: boolean } = {}
		for i = 1, math.min(#list, MAX_OTHERS) do
			keep[list[i]] = true
		end
		for p in others do
			if not keep[p] then
				drop(p)
			end
		end
		table.clear(tags)
		-- berths: first free outer lane, else further along. Steady order, so boats don't swap places.
		local order: { Player } = {}
		for p in keep do
			table.insert(order, p)
		end
		table.sort(order, function(a, b)
			return a.UserId < b.UserId
		end)
		local taken: { { number } } = {} -- lane, z centre, half length
		for _, p in order do
			local stage = p:GetAttribute("Stage") :: number
			local piece = otherPiece(p)
			local old = others[p]
			local isNew = old == nil
			local boat: Boat = old
			local gold = p:GetAttribute("GoldBoat") == true
			if not old or old.stage ~= stage or old.gold ~= gold then
				local fresh = newBoat(stage, false, if old then old.pos else piece, if old then old.x else OTHER_LANES[1], p.UserId % 17, gold)
				if old then
					fresh.shift = old.shift
				end
				drop(p)
				boat = fresh
				others[p] = fresh
				local tag = Ui.make("BillboardGui", {
					Size = UDim2.fromScale(16, 3), StudsOffsetWorldSpace = Vector3.new(0, 8 + fresh.length * 0.32, 0), MaxDistance = 220,
					Adornee = fresh.root, Parent = fresh.root,
				})
				Ui.label("", { RichText = false, Text = `{p.DisplayName}'s {BoatBuilder.name(stage)}`, Parent = tag })
			end
			local half = boat.length / 2 + 4
			local lane, shift = OTHER_LANES[1], 0
			for n = 0, MAX_OTHERS * 2 do
				lane = OTHER_LANES[n % 2 + 1]
				shift = (n // 2) * 50 * (if piece * PIECE < 400 then 1 else -1) -- never behind the home dock
				local free = true
				for _, t in taken do
					if t[1] == lane and math.abs(t[2] - (piece * PIECE + shift)) < t[3] + half then
						free = false
						break
					end
				end
				if free then
					break
				end
			end
			table.insert(taken, { lane, piece * PIECE + shift, half })
			boat.lane, boat.berth, boat.goal = lane, shift, piece
			if not boat.model.Parent then
				if isNew then
					boat.x, boat.shift = lane, shift
				end
				boat.root.CFrame = pose(boat, clock, 0)
				boat.model.Parent = folder
			end
		end
	end

	-- ------------------------------------------------------------ every frame, before the camera
	local sinceOthers = 0
	local function step(dt: number)
		clock += dt
		dt = math.min(dt, 0.1)
		sinceOthers += dt
		if sinceOthers >= 0.5 then
			sinceOthers = 0
			refreshOthers()
		end
		local smooth = 1 - math.exp(-dt * 2.4)
		for _, b in others do
			local from = b.pos * PIECE + b.shift
			b.pos = if math.abs(b.goal - b.pos) > 45 then b.goal else b.pos + (b.goal - b.pos) * smooth
			b.shift += (b.berth - b.shift) * smooth * 0.5
			b.x += (b.lane - b.x) * smooth * 0.5
			b.speed += (math.clamp((b.pos * PIECE + b.shift - from) / dt, -120, 120) - b.speed) * smooth
			b.root.CFrame = pose(b, clock, 0)
			setFoam(b)
		end

		local boat = mine
		if not boat then
			return
		end
		local root = Ctx.root()
		local lo, hi = limits(boat)
		local before = boat.pos
		if Ctx.sailing then
			local hum = humanoid()
			if not root or not hum or hum.Health <= 0 or Ctx.lite.fight then
				stopSailing(root ~= nil and hum ~= nil and hum.Health > 0)
			elseif lastSet and (root.Position - lastSet).Magnitude > 20 then
				stopSailing(false)
			end
		end
		if Ctx.sailing and root then
			throttle += (readThrottle() - throttle) * (1 - math.exp(-dt * 3))
			if math.abs(throttle) < 0.01 then
				throttle = 0
			end
			local want = boat.pos + throttle * walk * SAIL_SPEED * Core.sailBoost(Ctx.state) * dt / PIECE
			boat.pos = math.clamp(want, lo, hi)
			if boat.pos ~= want then
				throttle *= 0.8 -- ease off against the end of the route
			end
		else
			local goal = math.clamp(if root then Ctx.where().piece else boat.pos, lo, hi)
			boat.pos = if math.abs(goal - boat.pos) > 32 then goal else boat.pos + (goal - boat.pos) * smooth
		end
		boat.speed += (math.clamp((boat.pos - before) * PIECE / dt, -150, 150) - boat.speed) * math.min(1, dt * 6)
		local cf = pose(boat, clock, lift())
		boat.root.CFrame = cf
		setFoam(boat)
		animate(dt)

		if Ctx.sailing and root then
			root.CFrame = cf * boat.helm
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			lastSet = root.Position
			prompt.Enabled = false
		else
			local hum = humanoid()
			prompt.Enabled = hum ~= nil and hum.Health > 0 and not Ctx.lite.fight
			promptPart.CFrame = CFrame.new(Layout.sway(safe(boat.pos)) + 12, Layout.FLOOR + 1, Layout.z(boat.pos))
		end
	end
	RunService:BindToRenderStep("BoatView", Enum.RenderPriority.Camera.Value - 5, step)

	-- ------------------------------------------------------------ interruptions
	Ctx.on("ev:fightStart", function()
		stopSailing(true)
	end)
	Ctx.on("ev:voyage", function()
		stopSailing(true)
	end)
	local function onCharacter(char: Model)
		stopSailing(false)
		for _, c in charConns do
			c:Disconnect()
		end
		table.clear(charConns)
		local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
		if hum and player.Character == char then
			table.insert(charConns, hum.Died:Connect(function()
				stopSailing(false)
			end))
		end
	end
	player.CharacterAdded:Connect(onCharacter)
	player.CharacterRemoving:Connect(function()
		stopSailing(false)
	end)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
end

return BoatView
