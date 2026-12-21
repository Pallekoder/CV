--!strict
-- Effects (gameplay, client): particle and flash feedback for the line.
--
-- 1. Net.Fx cues from StationService/EndingService (world events, sent to all clients):
--      "Turn"(model, facing)        "Flag"(model)            "Scan"(checkerModel)
--      "Repair"(pos)                "Magic"(pos)             "WrapStep"(model, step)
--      "Wrapped"(pos)               "Sorted"(pos, color)     "Bonk"(pos)
--      "Loaded"(pos, color)         "SleighFull"(sleigh)     "Sparkle"(pos)
--    Unknown cues are ignored (ui handles its own, e.g. "PadBought").
-- 2. Item state shown on the item models (Root attributes set by the server):
--      Flagged = true  -> a little red flag on a pole (the damaged smoke and dark paint
--                         are LineService.setDamagedLook, server-side)
--      Magic   = true  -> a faint golden sparkle
-- Floating "+$" text is ui's (Net.Payout).
-- Textures are built-in rbxasset:// particles, so nothing needs uploading.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local Logic = require(Shared:WaitForChild("StationLogic"))

local Effects = {}

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local function pal(name: string): Color3
	local c = Logic.Pal[name] or Logic.Pal.WHITE
	return Color3.fromRGB(c[1], c[2], c[3])
end

local GOLD = pal("GOLD")
local WARM = Color3.fromRGB(255, 214, 120)
local WHITE = pal("WHITE")
local TAG_COLOR: { [string]: Color3 } = {
	Red = pal("TRED"),
	Green = pal("TGREEN"),
	Blue = pal("TBLUE"),
	Gold = pal("GOLD"),
}

---------------------------------------------------------------- helpers
local function camDistance(pos: Vector3): number
	local cam = workspace.CurrentCamera
	if not cam then
		return 0
	end
	return (cam.CFrame.Position - pos).Magnitude
end

-- A temporary anchored attachment holder at a world position.
local function holderAt(pos: Vector3, life: number): Attachment
	local a = Instance.new("Attachment")
	a.Name = "FxAt"
	a.Position = pos
	a.Parent = workspace.Terrain
	Debris:AddItem(a, life)
	return a
end

type EmitOpts = {
	texture: string?,
	color: ColorSequence?,
	size: NumberSequence?,
	transparency: NumberSequence?,
	lifetime: NumberRange?,
	speed: NumberRange?,
	spread: number?,
	accel: Vector3?,
	drag: number?,
	light: number?,
	rotSpeed: NumberRange?,
}

local function emitter(parent: Instance, o: EmitOpts): ParticleEmitter
	local p = Instance.new("ParticleEmitter")
	p.Texture = o.texture or SPARKLE
	p.Color = o.color or ColorSequence.new(WHITE)
	p.Size = o.size or NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	p.Transparency = o.transparency
		or NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
	p.Lifetime = o.lifetime or NumberRange.new(0.5, 0.9)
	p.Speed = o.speed or NumberRange.new(4, 9)
	p.SpreadAngle = Vector2.new(o.spread or 180, o.spread or 180)
	p.Acceleration = o.accel or Vector3.new(0, -6, 0)
	p.Drag = o.drag or 2
	p.LightEmission = o.light or 1
	p.RotSpeed = o.rotSpeed or NumberRange.new(-180, 180)
	p.Rotation = NumberRange.new(0, 360)
	p.Rate = 0
	p.Parent = parent
	return p
end

local function burst(pos: Vector3, count: number, o: EmitOpts)
	if camDistance(pos) > 220 then
		return
	end
	local a = holderAt(pos, 3)
	local p = emitter(a, o)
	p:Emit(count)
end

local function flashLight(pos: Vector3, color: Color3, brightness: number, range: number, life: number)
	if camDistance(pos) > 180 then
		return
	end
	local a = holderAt(pos, life + 0.1)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = a
	TweenService:Create(l, TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 })
		:Play()
end

local function modelPos(m: Instance?): Vector3?
	if m and m:IsA("Model") then
		return m:GetPivot().Position
	elseif m and m:IsA("BasePart") then
		return m.Position
	end
	return nil
end

-- A short coloured Highlight pulse on a model.
function Effects.flash(model: Instance?, color: Color3, seconds: number?)
	if not model or not model:IsA("Model") then
		return
	end
	local h = Instance.new("Highlight")
	h.Name = "FxFlash"
	h.FillColor = color
	h.OutlineColor = color
	h.FillTransparency = 0.35
	h.OutlineTransparency = 0
	h.DepthMode = Enum.HighlightDepthMode.Occluded
	h.Adornee = model
	h.Parent = model
	local t = seconds or 0.5
	TweenService:Create(h, TweenInfo.new(t), { FillTransparency = 1, OutlineTransparency = 1 }):Play()
	Debris:AddItem(h, t + 0.05)
end

function Effects.sparkle(pos: Vector3, color: Color3?, count: number?)
	burst(pos, count or 18, {
		color = ColorSequence.new(color or GOLD, WHITE),
		size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) }),
		speed = NumberRange.new(3, 7),
		accel = Vector3.new(0, 2, 0),
	})
end

function Effects.magic(pos: Vector3)
	burst(pos, 45, {
		color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, WHITE),
			ColorSequenceKeypoint.new(0.4, GOLD),
			ColorSequenceKeypoint.new(1, pal("PINK")),
		}),
		size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0) }),
		speed = NumberRange.new(6, 13),
		lifetime = NumberRange.new(0.6, 1.1),
		accel = Vector3.new(0, 4, 0),
	})
	flashLight(pos, WARM, 4, 14, 0.6)
end

function Effects.confetti(pos: Vector3)
	burst(pos, 36, {
		color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, pal("TRED")),
			ColorSequenceKeypoint.new(0.33, pal("TGREEN")),
			ColorSequenceKeypoint.new(0.66, GOLD),
			ColorSequenceKeypoint.new(1, pal("TBLUE")),
		}),
		size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45), NumberSequenceKeypoint.new(1, 0.2) }),
		speed = NumberRange.new(8, 14),
		spread = 50,
		accel = Vector3.new(0, -22, 0),
		lifetime = NumberRange.new(0.8, 1.3),
		light = 0.3,
	})
end

function Effects.puff(pos: Vector3, color: Color3?)
	burst(pos, 10, {
		texture = SMOKE,
		color = ColorSequence.new(color or Color3.fromRGB(220, 220, 228)),
		size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 2) }),
		transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) }),
		speed = NumberRange.new(2, 4),
		accel = Vector3.new(0, 1, 0),
		light = 0,
		lifetime = NumberRange.new(0.5, 0.8),
	})
end

---------------------------------------------------------------- item state
type Deco = { flag: { BasePart }?, aura: ParticleEmitter?, conns: { RBXScriptConnection } }
local decos: { [BasePart]: Deco } = {}

local function topAttachment(root: BasePart): Attachment
	local a = root:FindFirstChild("Top")
	if a and a:IsA("Attachment") then
		return a
	end
	local fallback = root:FindFirstChild("FxTop")
	if fallback and fallback:IsA("Attachment") then
		return fallback
	end
	local n = Instance.new("Attachment")
	n.Name = "FxTop"
	local model = root.Parent
	local h = 2
	if model and model:IsA("Model") then
		h = model:GetExtentsSize().Y
	end
	n.Position = Vector3.new(0, h, 0)
	n.Parent = root
	return n
end

local function makeFlag(root: BasePart): { BasePart }
	local top = topAttachment(root)
	local base = root.CFrame * CFrame.new(top.Position + Vector3.new(0.55, -0.2, 0.35))
	local pole = Instance.new("Part")
	pole.Name = "FxFlagPole"
	pole.Shape = Enum.PartType.Cylinder
	pole.Size = Vector3.new(1.3, 0.09, 0.09)
	pole.Material = Enum.Material.Metal
	pole.Color = pal("SILVER")
	pole.CFrame = base * CFrame.new(0, 0.65, 0) * CFrame.Angles(0, 0, math.pi / 2)
	local cloth = Instance.new("WedgePart")
	cloth.Name = "FxFlag"
	cloth.Size = Vector3.new(0.06, 0.5, 0.75)
	cloth.Material = Enum.Material.Fabric
	cloth.Color = pal("TRED")
	cloth.CFrame = base * CFrame.new(0, 1.05, 0.38) * CFrame.Angles(math.pi, 0, 0)
	local parts: { BasePart } = { pole :: BasePart, cloth :: BasePart }
	for _, p in parts do
		p.Anchored = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.CastShadow = false
		local w = Instance.new("WeldConstraint")
		w.Part0 = root
		w.Part1 = p
		w.Parent = p
		p.Parent = root
	end
	return parts
end

local function refreshDeco(root: BasePart)
	local d = decos[root]
	if not d then
		return
	end
	local flagged = root:GetAttribute("Flagged") == true
	local magic = root:GetAttribute("Magic") == true

	if flagged and not d.flag then
		d.flag = makeFlag(root)
	elseif not flagged and d.flag then
		for _, p in d.flag do
			p:Destroy()
		end
		d.flag = nil
	end

	if magic and not d.aura then
		local a = emitter(topAttachment(root), {
			color = ColorSequence.new(GOLD, WHITE),
			size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) }),
			speed = NumberRange.new(0.5, 1.5),
			lifetime = NumberRange.new(0.6, 1.0),
			accel = Vector3.new(0, 1.5, 0),
		})
		a.Rate = 3
		d.aura = a
	elseif not magic and d.aura then
		d.aura:Destroy()
		d.aura = nil
	end
end

local function trackItem(model: Instance)
	if not model:IsA("Model") then
		return
	end
	local root = model:FindFirstChild("Root") or model:WaitForChild("Root", 5)
	if not root or not root:IsA("BasePart") or decos[root] then
		return
	end
	local d: Deco = { conns = {} }
	decos[root] = d
	for _, attr in { "Flagged", "Magic" } do
		table.insert(d.conns, root:GetAttributeChangedSignal(attr):Connect(function()
			refreshDeco(root)
		end))
	end
	table.insert(d.conns, root.AncestryChanged:Connect(function()
		if not root:IsDescendantOf(workspace) then
			for _, c in d.conns do
				c:Disconnect()
			end
			decos[root] = nil
		end
	end))
	refreshDeco(root)
end

local function watchPlot(plot: Instance)
	local items = plot:WaitForChild("Items", 30)
	if not items then
		return
	end
	for _, m in items:GetChildren() do
		task.spawn(trackItem, m)
	end
	items.ChildAdded:Connect(function(m)
		task.spawn(trackItem, m)
	end)
end

---------------------------------------------------------------- cues
local handlers: { [string]: (...any) -> () } = {}

handlers.Turn = function(model: any)
	local pos = modelPos(model)
	if pos then
		Effects.sparkle(pos + Vector3.new(0, 1.5, 0), WHITE, 6)
	end
end

handlers.Flag = function(model: any)
	Effects.flash(model, pal("TRED"), 0.7)
end

handlers.Scan = function(checker: any)
	if checker and checker:IsA("Model") then
		for _, d in checker:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("Tint") == "Beam" then
				local base = d.Transparency
				d.Transparency = math.max(0, base - 0.4)
				task.delay(0.15, function()
					if d.Parent then
						d.Transparency = base
					end
				end)
			end
		end
	end
end

handlers.Repair = function(pos: any)
	if typeof(pos) == "Vector3" then
		Effects.sparkle(pos, WARM, 14)
		Effects.puff(pos)
	end
end

handlers.Magic = function(pos: any)
	if typeof(pos) == "Vector3" then
		Effects.magic(pos)
	end
end

handlers.WrapStep = function(model: any, step: any)
	local pos = modelPos(model)
	if pos then
		if step == 3 then
			Effects.sparkle(pos + Vector3.new(0, 2, 0), GOLD, 20)
		else
			Effects.puff(pos + Vector3.new(0, 1, 0), WHITE)
		end
	end
end

handlers.Wrapped = function(pos: any)
	if typeof(pos) == "Vector3" then
		Effects.confetti(pos + Vector3.new(0, 1.5, 0))
	end
end

handlers.Sorted = function(pos: any, color: any)
	if typeof(pos) == "Vector3" then
		Effects.sparkle(pos, TAG_COLOR[color] or GOLD, 16)
	end
end

handlers.Bonk = function(pos: any)
	if typeof(pos) == "Vector3" then
		Effects.puff(pos, Color3.fromRGB(160, 160, 170))
	end
end

handlers.Loaded = function(pos: any, color: any)
	if typeof(pos) == "Vector3" then
		Effects.sparkle(pos, TAG_COLOR[color] or GOLD, 12)
	end
end

handlers.SleighFull = function(sleigh: any)
	local pos = modelPos(sleigh)
	if pos then
		Effects.magic(pos + Vector3.new(0, 4, 0))
		Effects.confetti(pos + Vector3.new(0, 6, 0))
	end
end

handlers.Sparkle = function(pos: any, color: any)
	if typeof(pos) == "Vector3" then
		Effects.sparkle(pos, if typeof(color) == "Color3" then color else nil, 24)
	end
end

function Effects.Start()
	Net.Fx.OnClientEvent:Connect(function(cue: any, ...: any)
		local h = if type(cue) == "string" then handlers[cue] else nil
		if h then
			local ok, err = pcall(h :: any, ...)
			if not ok then
				warn("[Effects]", cue, err)
			end
		end
	end)

	task.spawn(function()
		local plots = workspace:WaitForChild("Plots", 60)
		if not plots then
			return
		end
		for _, p in plots:GetChildren() do
			task.spawn(watchPlot, p)
		end
		plots.ChildAdded:Connect(function(p)
			task.spawn(watchPlot, p)
		end)
	end)
end

return Effects
