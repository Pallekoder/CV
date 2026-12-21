--!strict
--[[ Builders/Fx (systems) - small server-side visual helpers (replicate to everyone).

	Fx.sparkle(worldPos, size?, count?)          one-shot sparkle burst (built-in rbxasset texture)
	Fx.rise(model, finalPivot, seconds?, depth?) model rises from below the floor to finalPivot
	Fx.fadeIn(root, seconds?)                    BaseParts fade from invisible to their transparency
	Fx.popScale(model, seconds?)                 model scales from 0.2 to 1 (pads)
]]

local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"

local Fx = {}

function Fx.sparkle(worldPos: Vector3, size: number?, count: number?)
	local holder = Instance.new("Part")
	holder.Name = "Sparkle"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	local s = math.max(size or 6, 1)
	holder.Size = Vector3.new(s, 0.2, s)
	holder.CFrame = CFrame.new(worldPos)
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = SPARKLE
	pe.Color = ColorSequence.new(Color3.fromRGB(255, 244, 196), Color3.fromRGB(255, 214, 120))
	pe.LightEmission = 1
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new(0.1, 1)
	pe.Lifetime = NumberRange.new(0.6, 1.1)
	pe.Speed = NumberRange.new(4, 9)
	pe.SpreadAngle = Vector2.new(35, 35)
	pe.Acceleration = Vector3.new(0, -6, 0)
	pe.Shape = Enum.ParticleEmitterShape.Box
	pe.EmissionDirection = Enum.NormalId.Top
	pe.Rate = 0
	pe.Parent = holder
	holder.Parent = workspace
	pe:Emit(count or 30)
	Debris:AddItem(holder, 2)
end

function Fx.rise(model: Model, finalPivot: CFrame, seconds: number?, depth: number?)
	local dur = seconds or 0.6
	local _, size = model:GetBoundingBox()
	local d = depth or (size.Y + 0.5)
	local start = finalPivot - Vector3.new(0, d, 0)
	model:PivotTo(start)
	local v = Instance.new("CFrameValue")
	v.Value = start
	local conn = v.Changed:Connect(function(cf)
		if model.Parent then
			model:PivotTo(cf)
		end
	end)
	local tw = TweenService:Create(v, TweenInfo.new(dur, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Value = finalPivot })
	tw.Completed:Once(function()
		conn:Disconnect()
		if model.Parent then
			model:PivotTo(finalPivot)
		end
		v:Destroy()
	end)
	tw:Play()
end

function Fx.fadeIn(root: Instance, seconds: number?)
	local dur = seconds or 0.6
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 1 then
			local target = d.Transparency
			d.Transparency = 1
			TweenService:Create(d, TweenInfo.new(dur), { Transparency = target }):Play()
		end
	end
end

function Fx.popScale(model: Model, seconds: number?)
	local dur = seconds or 0.35
	local ok = pcall(function()
		model:ScaleTo(0.2)
	end)
	if not ok then
		return
	end
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.Heartbeat:Connect(function()
		local a = math.clamp((os.clock() - t0) / dur, 0, 1)
		-- back-out easing
		local c1, c3 = 1.70158, 2.70158
		local e = 1 + c3 * (a - 1) ^ 3 + c1 * (a - 1) ^ 2
		if model.Parent then
			pcall(function()
				model:ScaleTo(math.max(0.05, 0.2 + 0.8 * e))
			end)
		end
		if a >= 1 or not model.Parent then
			conn:Disconnect()
			if model.Parent then
				pcall(function()
					model:ScaleTo(1)
				end)
			end
		end
	end)
end

return Fx
