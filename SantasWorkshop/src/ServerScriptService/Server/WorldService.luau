--!strict
--[[ WorldService (systems) - builds the map once at start (workspace.World): snow ground, a raised
snowy foundation per plot, candy-cane fences between plots, pine trees, lamp posts, plot signs, the
takeoff field with its short ramp, lighting (warm evening), atmosphere, sky and snowfall.
Outdoor props come from AssetLib set "Outdoor" when it exists, else Builders/Nature fallbacks.
Snow falls only OUTSIDE the halls (gaps between plots, the front field, behind), because particles
pass through roofs.

	WorldService.Start()
	WorldService.plotSign(plot) -> Model?     the plot's sign; its text follows the owner (PlotService)
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local AssetLib = require(ReplicatedStorage.Shared.AssetLib)
local Layout = require(ReplicatedStorage.Shared.Config.Layout)
local PlotService = require(ServerScriptService.Server.PlotService)
local Nature = require(ServerStorage.Builders.Nature)

local WorldService = {}

local SNOW = Color3.fromRGB(236, 242, 250)
local SNOW_PLOT = Color3.fromRGB(226, 234, 246)
local STONE = Color3.fromRGB(120, 124, 136)
local FLAKE = "rbxasset://textures/particles/smoke_main.dds"

local world: Folder
local signs: { [Model]: Model } = {}
local rng = Random.new(1225)

local function anchoredPart(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = world
	return p
end

local function anchorAll(m: Model)
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
end

-- Outdoor prop: art if it exists (real or manifest), else a Part-built fallback.
local function prop(model: string, cf: CFrame, fallback: (CFrame) -> Model): Model
	local m: Model
	if AssetLib.has("Outdoor", model) then
		m = AssetLib.spawn("Outdoor", model)
		m:PivotTo(cf)
	else
		m = fallback(cf)
	end
	anchorAll(m)
	m.Parent = world
	return m
end

local function pine(cf: CFrame, tall: boolean): Model
	return prop(if tall then "PineTreeTall" else "PineTree", cf, function(c)
		return Nature.pine(c, tall)
	end)
end

local function snowfall(name: string, center: Vector3, size: Vector3, rate: number)
	local p = anchoredPart({
		Name = name,
		Size = Vector3.new(size.X, 1, size.Z),
		CFrame = CFrame.new(center.X, 70, center.Z),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	})
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "Snowfall"
	pe.Texture = FLAKE
	pe.Color = ColorSequence.new(Color3.new(1, 1, 1))
	pe.LightEmission = 0.35
	pe.LightInfluence = 0.6
	pe.Size = NumberSequence.new(0.35)
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.08, 0.15),
		NumberSequenceKeypoint.new(0.9, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	pe.Lifetime = NumberRange.new(11, 14)
	pe.Speed = NumberRange.new(5, 7)
	pe.SpreadAngle = Vector2.new(12, 12)
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-40, 40)
	pe.Acceleration = Vector3.new(0.6, 0, 0.3)
	pe.Shape = Enum.ParticleEmitterShape.Box
	pe.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	pe.EmissionDirection = Enum.NormalId.Bottom
	pe.Rate = rate
	pe.Parent = p
end

local function buildLighting()
	Lighting.ClockTime = 17.6
	Lighting.Brightness = 2
	Lighting.GlobalShadows = true
	Lighting.Ambient = Color3.fromRGB(70, 64, 84)
	Lighting.OutdoorAmbient = Color3.fromRGB(128, 120, 150)
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.5
	Lighting.ColorShift_Top = Color3.fromRGB(255, 214, 170)
	for _, c in Lighting:GetChildren() do
		if c:IsA("Sky") or c:IsA("Atmosphere") or c:IsA("PostEffect") then
			c:Destroy()
		end
	end
	local atmo = Instance.new("Atmosphere")
	atmo.Density = 0.32
	atmo.Offset = 0.12
	atmo.Color = Color3.fromRGB(214, 200, 220)
	atmo.Decay = Color3.fromRGB(118, 104, 150)
	atmo.Glare = 0.3
	atmo.Haze = 1.4
	atmo.Parent = Lighting
	local sky = Instance.new("Sky")
	sky.StarCount = 3000
	sky.CelestialBodiesShown = true
	sky.SunAngularSize = 14
	sky.MoonAngularSize = 9
	sky.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "Warm"
	cc.TintColor = Color3.fromRGB(255, 241, 226)
	cc.Saturation = 0.12
	cc.Contrast = 0.06
	cc.Brightness = 0.02
	cc.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.55
	bloom.Size = 22
	bloom.Threshold = 1.4
	bloom.Parent = Lighting
	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.04
	rays.Spread = 0.6
	rays.Parent = Lighting
end

local GROUND = -0.6 -- top of the snow outside the plot foundations

local function buildPlot(plot: Model, index: number)
	local cf = PlotService.plotCF(plot)
	local function ground(x: number, z: number, deg: number?): CFrame
		return cf * Layout.at(x, z, deg or 0, GROUND)
	end
	local fp = Layout.Footprint
	-- foundation: top at Y = -0.1 so floor tiles (top at 0) never z-fight with it
	anchoredPart({
		Name = "Foundation_" .. index,
		Size = Vector3.new(fp.X + 4, 1.6, fp.Z + 4),
		CFrame = cf * CFrame.new(0, -0.9, 0),
		Material = Enum.Material.Snow,
		Color = SNOW_PLOT,
	})
	anchoredPart({
		Name = "Curb_" .. index,
		Size = Vector3.new(fp.X + 6, 1.2, fp.Z + 6),
		CFrame = cf * CFrame.new(0, -1.15, 0),
		Material = Enum.Material.Slate,
		Color = STONE,
	})
	-- takeoff ramp in front of the doors (rises toward -Z)
	local ramp = Instance.new("WedgePart")
	ramp.Name = "TakeoffRamp_" .. index
	ramp.Anchored = true
	ramp.Size = Layout.TakeoffRamp.size
	ramp.CFrame = cf * Layout.TakeoffRamp.cf * CFrame.new(0, Layout.TakeoffRamp.size.Y / 2 - 0.6, 0) * CFrame.Angles(0, math.pi, 0)
	ramp.Material = Enum.Material.Snow
	ramp.Color = SNOW
	ramp.Parent = world
	-- lamp posts by the front path, a sign, a snowman
	for _, x in { -30, 30 } do
		local lamp = prop("LampPost", ground(x, -84), Nature.lamp)
		local bulb = lamp:FindFirstChild("Bulb", true)
		if bulb and bulb:IsA("BasePart") and not bulb:FindFirstChildOfClass("PointLight") then
			local l = Instance.new("PointLight")
			l.Color = Color3.fromRGB(255, 214, 140)
			l.Range = 18
			l.Brightness = 1.4
			l.Parent = bulb
		end
	end
	local sign = prop("PlotSign", cf * Layout.PlotSign + Vector3.new(0, GROUND, 0), Nature.sign)
	sign.Name = "PlotSign_" .. index
	signs[plot] = sign
	prop("Snowman", ground(40, -90, 20), Nature.snowman)
	-- trees behind the hall
	for k = 1, 7 do
		local x = -48 + (k - 1) * 16 + rng:NextNumber(-3, 3)
		local z = 92 + rng:NextNumber(0, 14)
		pine(ground(x, z, rng:NextNumber(0, 360)), k % 2 == 0)
	end
	-- trees along the takeoff field edges
	for k = 1, 4 do
		local z = -110 - k * 22
		pine(ground(-56 + rng:NextNumber(-2, 2), z), k % 2 == 1)
		pine(ground(56 + rng:NextNumber(-2, 2), z), k % 2 == 0)
	end
	if AssetLib.has("Outdoor", "SnowDrift1") then
		for k = 1, 3 do
			local m = AssetLib.spawn("Outdoor", "SnowDrift" .. k)
			m:PivotTo(ground(-40 + k * 20, -95 - k * 7, k * 57))
			anchorAll(m)
			m.Parent = world
		end
	end
end

local function setSignText(plot: Model, text: string)
	local sign = signs[plot]
	if not sign then
		return
	end
	local board = sign:FindFirstChild("Board", true)
	if not (board and board:IsA("BasePart")) then
		return
	end
	local gui = board:FindFirstChild("OwnerGui") :: SurfaceGui?
	if not gui then
		local g = Instance.new("SurfaceGui")
		g.Name = "OwnerGui"
		g.Face = Enum.NormalId.Front
		g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		g.PixelsPerStud = 40
		g.LightInfluence = 0.3
		local t = Instance.new("TextLabel")
		t.Name = "Owner"
		t.BackgroundTransparency = 1
		t.Size = UDim2.fromScale(0.9, 0.8)
		t.Position = UDim2.fromScale(0.05, 0.1)
		t.Font = Enum.Font.FredokaOne
		t.TextScaled = true
		t.TextColor3 = Color3.fromRGB(150, 30, 36)
		t.Parent = g
		g.Parent = board
		gui = g
	end
	local label = (gui :: SurfaceGui):FindFirstChild("Owner")
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

function WorldService.plotSign(plot: Model): Model?
	return signs[plot]
end

function WorldService.Start()
	world = Instance.new("Folder")
	world.Name = "World"
	world.Parent = workspace
	buildLighting()

	local plots = PlotService.plots()
	local n = #plots
	local spacing = Layout.PlotSpacing
	local rowW = n * spacing + 260
	-- the big snow base, top at -0.6 (plot foundations stand a little proud of it)
	anchoredPart({
		Name = "SnowGround",
		Size = Vector3.new(rowW, 4, 760),
		CFrame = CFrame.new(0, -2.6, -120),
		Material = Enum.Material.Snow,
		Color = SNOW,
	})
	for i, plot in plots do
		buildPlot(plot, i)
		setSignText(plot, "Free plot")
	end
	-- candy fences on every boundary between / beside plots, running along Z
	for b = 0, n do
		local x = (b - n / 2) * spacing
		for z = -85, 85, 10 do
			prop("CandyFence", CFrame.new(x, GROUND, z) * CFrame.Angles(0, math.pi / 2, 0), Nature.fence)
		end
		-- trees in the gaps between halls
		for k = 1, 4 do
			local z = -60 + k * 30 + rng:NextNumber(-5, 5)
			pine(CFrame.new(x + rng:NextNumber(-8, 8), GROUND, z), k % 2 == 0)
		end
	end
	-- snowfall outside the halls
	for b = 0, n do
		local x = (b - n / 2) * spacing
		snowfall("SnowGap_" .. b, Vector3.new(x, 0, 0), Vector3.new(spacing - Layout.Footprint.X - 6, 1, 190), 18)
	end
	snowfall("SnowFront", Vector3.new(0, 0, -170), Vector3.new(rowW, 1, 180), 160)
	snowfall("SnowBack", Vector3.new(0, 0, 112), Vector3.new(rowW, 1, 60), 50)

	PlotService.Assigned:Connect(function(player: Player, plot: Model)
		setSignText(plot, player.DisplayName .. "'s Workshop")
	end)
	PlotService.Released:Connect(function(player: Player, plot: Model)
		task.defer(function()
			if PlotService.getOwner(plot) == nil then
				setSignText(plot, "Free plot")
			end
		end)
	end)
end

return WorldService
