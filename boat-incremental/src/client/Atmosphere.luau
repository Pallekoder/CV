--!strict
-- Light, haze, sky tint, water colour and drifting particles per region, blended across each border.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Layout = require(Shared:WaitForChild("Layout")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any

local Atmosphere = {}
local BLEND = 10 -- passages on each side of a border
local SPARK, SMOKE = "rbxasset://textures/particles/sparkles_main.dds", "rbxasset://textures/particles/smoke_main.dds"
local rgb = Color3.fromRGB

local LOOK = {
	grotto = { clock = 20.5, bright = 1.6, ambient = rgb(128, 104, 176), density = 0.34, haze = 1.6, bloom = 0.7, sat = 0.18, con = 0.06, tint = rgb(246, 238, 255) },
	canyon = { clock = 16.6, bright = 2.6, ambient = rgb(158, 126, 108), density = 0.26, haze = 1.5, bloom = 0.35, sat = 0.14, con = 0.05, tint = rgb(255, 246, 232) },
	shallows = { clock = 12.5, bright = 2.9, ambient = rgb(134, 160, 168), density = 0.22, haze = 0.9, bloom = 0.35, sat = 0.18, con = 0.04, tint = rgb(246, 255, 255) },
	glacier = { clock = 18.7, bright = 2, ambient = rgb(124, 142, 186), density = 0.34, haze = 1.8, bloom = 0.5, sat = 0.06, con = 0.05, tint = rgb(236, 244, 255) },
	lantern = { clock = 17.4, bright = 2.4, ambient = rgb(170, 136, 142), density = 0.28, haze = 1.6, bloom = 0.5, sat = 0.14, con = 0.04, tint = rgb(255, 242, 240) },
	ember = { clock = 19.4, bright = 1.8, ambient = rgb(150, 96, 84), density = 0.38, haze = 2.2, bloom = 0.75, sat = 0.12, con = 0.08, tint = rgb(255, 238, 226) },
	sugar = { clock = 13.5, bright = 2.7, ambient = rgb(182, 142, 168), density = 0.24, haze = 1.4, bloom = 0.4, sat = 0.16, con = 0.02, tint = rgb(255, 246, 252) },
	phantom = { clock = 0.6, bright = 1.3, ambient = rgb(92, 116, 116), density = 0.4, haze = 2.2, bloom = 0.8, sat = 0.04, con = 0.08, tint = rgb(234, 255, 246) },
} :: { [string]: any }
-- texture, two colours, rate, size, speed, life, drift
local DUST = {
	grotto = { SPARK, rgb(255, 150, 230), rgb(150, 200, 255), 16, 0.45, 1, 7, Vector3.new(0, 0.5, 0) },
	canyon = { SMOKE, rgb(255, 214, 150), rgb(240, 180, 120), 9, 0.5, 5, 5, Vector3.new(2, 0, 0) },
	shallows = { SPARK, rgb(220, 255, 255), rgb(255, 255, 255), 12, 0.4, 1, 6, Vector3.new(0, 1.2, 0) },
	glacier = { SMOKE, rgb(255, 255, 255), rgb(225, 240, 255), 34, 0.42, 3, 6, Vector3.new(-0.6, -1.6, 0) },
	lantern = { SMOKE, rgb(255, 170, 200), rgb(255, 205, 220), 16, 0.6, 2, 8, Vector3.new(0.8, -0.9, 0.3) },
	ember = { SPARK, rgb(255, 170, 60), rgb(255, 90, 40), 26, 0.45, 2, 4, Vector3.new(0, 2.6, 0) },
	sugar = { SPARK, rgb(255, 240, 250), rgb(255, 170, 220), 18, 0.5, 1, 6, Vector3.new(0, -0.4, 0) },
	phantom = { SMOKE, rgb(120, 255, 180), rgb(90, 200, 170), 10, 1.4, 1, 7, Vector3.new(0, 0.7, 0) },
} :: { [string]: { any } }

-- Two regions and how much of the second shows, at a place on the route.
function Atmosphere.blend(piece: number): (number, number, number)
	local i = #Config.Regions
	for k, r in Config.Regions do
		if piece < r.to + 0.5 then
			i = k
			break
		end
	end
	local r = Config.Regions[i]
	local toEnd, fromStart = r.to + 0.5 - piece, piece - (r.from - 0.5)
	local function ease(x: number): number
		return x * x * (3 - 2 * x)
	end
	if i < #Config.Regions and toEnd < BLEND then
		return i, i + 1, ease(0.5 - toEnd / BLEND / 2)
	elseif i > 1 and fromStart < BLEND then
		return i - 1, i, ease(0.5 + fromStart / BLEND / 2)
	end
	return i, i, 0
end

function Atmosphere.start(_Ctx: any)
	local function ensure(class: string): any
		return Lighting:FindFirstChildOfClass(class) or Ui.make(class, { Parent = Lighting })
	end
	local air, grade, bloom = ensure("Atmosphere"), ensure("ColorCorrectionEffect"), ensure("BloomEffect")
	air.Offset, air.Glare = 0.1, 0.2
	bloom.Size, bloom.Threshold = 22, 1.3
	local terrain = workspace.Terrain :: any
	terrain.WaterTransparency = 0.35
	terrain.WaterReflectance = 0.12
	terrain.WaterWaveSize = 0.12
	terrain.WaterWaveSpeed = 9

	local cloud = Ui.make("Part", {
		Name = "RegionDust", Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, Transparency = 1,
		Size = Vector3.new(110, 44, 110), Parent = workspace,
	})
	local dust = Ui.make("ParticleEmitter", {
		SpreadAngle = Vector2.new(180, 180), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-40, 40), LightInfluence = 0.2,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.25), NumberSequenceKeypoint.new(0.8, 0.35), NumberSequenceKeypoint.new(1, 1) }),
		Parent = cloud,
	})

	local function mix(a: number, b: number, f: number): number
		return a + (b - a) * f
	end
	local function clockMix(a: number, b: number, f: number): number -- the short way round midnight
		return (a + ((b - a + 12) % 24 - 12) * f) % 24
	end

	local dustRegion, lastKey = 0, ""
	local function apply(piece: number)
		local i, j, f = Atmosphere.blend(piece)
		local key = `{i}:{j}:{math.floor(f * 200)}`
		if key == lastKey then
			return
		end
		lastKey = key
		local ra, rb = Config.Regions[i], Config.Regions[j]
		local a, b = LOOK[ra.id], LOOK[rb.id]
		local sky = Ui.rgb(ra.sky):Lerp(Ui.rgb(rb.sky), f)
		local ambient = a.ambient:Lerp(b.ambient, f)
		Lighting.ClockTime = clockMix(a.clock, b.clock, f)
		Lighting.Brightness = mix(a.bright, b.bright, f)
		Lighting.Ambient = ambient
		Lighting.OutdoorAmbient = ambient
		Lighting.FogColor = sky
		air.Color = sky:Lerp(Color3.new(1, 1, 1), 0.12)
		air.Decay = sky:Lerp(Ui.rgb(ra.accent):Lerp(Ui.rgb(rb.accent), f), 0.3)
		air.Density = mix(a.density, b.density, f)
		air.Haze = mix(a.haze, b.haze, f)
		bloom.Intensity = mix(a.bloom, b.bloom, f)
		grade.Saturation = mix(a.sat, b.sat, f)
		grade.Contrast = mix(a.con, b.con, f)
		grade.TintColor = a.tint:Lerp(b.tint, f)
		terrain.WaterColor = Ui.rgb(ra.water):Lerp(Ui.rgb(rb.water), f)
		local here = if f > 0.5 then j else i
		if here ~= dustRegion then
			dustRegion = here
			local d = DUST[Config.Regions[here].id]
			dust.Texture = d[1]
			dust.Color = ColorSequence.new(d[2], d[3])
			dust.Rate = d[4]
			dust.Size = NumberSequence.new(d[5])
			dust.Speed = NumberRange.new(d[6] * 0.4, d[6])
			dust.Lifetime = NumberRange.new(d[7] * 0.6, d[7])
			dust.Acceleration = d[8]
			dust.LightEmission = if d[1] == SPARK then 0.8 else 0.3
		end
	end

	local since = 1
	RunService.Heartbeat:Connect(function(dt)
		since += dt
		local cam = workspace.CurrentCamera
		if since < 0.1 or not cam then
			return
		end
		since = 0
		local at = cam.CFrame.Position
		cloud.CFrame = CFrame.new(at.X, math.max(at.Y, 14), at.Z)
		apply(math.clamp(Layout.pieceAt(at.Z), 0, Config.TOTAL))
	end)
	apply(0)
end

return Atmosphere
