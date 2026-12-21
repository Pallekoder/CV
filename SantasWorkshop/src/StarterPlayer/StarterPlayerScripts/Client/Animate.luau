--!strict
-- Animate (gameplay, client): plays the procedural rig animations locally, every
-- frame, so they are smooth whatever the server tick does.
--
-- Rigs: any Model under workspace.Plots whose attribute `Rig` (or AssetLib's `AssetModel`)
-- is "Elf" | "Reindeer" | "Repairer". The server only sets attributes:
--   Anim   = "idle" | "walk" | "tap" | "cheer" | "trot" | "fly" | "strike" | "work:<job>"
--   AnimAt = workspace:GetServerTimeNow() when Anim was set (one-shots like "strike")
--   Rate   = cycles per second for work anims (1 / elf period)
-- Poses come from Shared/Rig.luau and go to Motor6D.Transform.
--
-- Spinners: ToyDropper Gear (about X at GearAxis), MagicMaker Star (about Y at
-- StarCenter) and Sorter Spinner (about Y at SpinAxis) turn all the time. If the
-- segment has a Motor6D it is driven through Transform; otherwise (AssetLib welds
-- non-rig parts to Root) the part's weld is disabled and the part anchored LOCALLY
-- on this client only, then swung about the anchor relative to Root every frame.
--
-- Gates: the TurnGate `Arm` segment swings about its `Hinge` anchor (Z) the same way, but
-- eases toward an angle instead of spinning: GateOpenDeg (artist meta, -88 = up) while the
-- model attribute GateOpen is true, else 0 (down). StationService sets both attributes.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rig = require(Shared:WaitForChild("Rig"))

local Animate = {}

local CULL = 180 -- studs from the camera beyond which rigs hold their pose
local BLEND = 0.22 -- seconds to cross-fade between anims

type RigState = {
	model: Model,
	kind: string,
	motors: { [string]: Motor6D },
	seed: number,
	anim: string,
	from: Rig.Pose?,
	last: Rig.Pose?,
	switchedAt: number,
	near: boolean,
	retries: number,
}

type Spinner = {
	model: Model,
	root: BasePart,
	anchor: CFrame,
	axis: Vector3,
	speed: number,
	motor: Motor6D?,
	parts: { BasePart },
	rel: { CFrame },
	angle: number,
	near: boolean,
	gate: boolean,
}

local rigs: { [Model]: RigState } = {}
local spinners: { [Model]: Spinner } = {}

local RIG_KINDS = { Elf = true, Reindeer = true, Repairer = true }
local SPIN: { [string]: { seg: string, anchor: string, axis: Vector3, speed: number, gate: boolean? } } = {
	ToyDropper = { seg = "Gear", anchor = "GearAxis", axis = Vector3.xAxis, speed = 1.6 },
	MagicMaker = { seg = "Star", anchor = "StarCenter", axis = Vector3.yAxis, speed = 1.2 },
	Sorter = { seg = "Spinner", anchor = "SpinAxis", axis = Vector3.yAxis, speed = 0.7 },
	-- speed for a gate = easing rate (1/s) toward the target angle
	TurnGate = { seg = "Arm", anchor = "Hinge", axis = Vector3.zAxis, speed = 9, gate = true },
}

local function assetName(m: Model): string
	local a = m:GetAttribute("AssetModel")
	return if type(a) == "string" then a else m.Name
end

local function rigKind(m: Model): string?
	local k = m:GetAttribute("Rig")
	if type(k) == "string" and RIG_KINDS[k] then
		return k
	end
	local a = assetName(m)
	if RIG_KINDS[a] then
		return a
	end
	return nil
end

local function animOf(m: Model): string
	local a = m:GetAttribute("Anim")
	return if type(a) == "string" then a else "idle"
end

local function addRig(m: Model)
	if rigs[m] then
		return
	end
	local kind = rigKind(m)
	if not kind then
		return
	end
	local st: RigState = {
		model = m,
		kind = kind,
		motors = Rig.motors(m),
		seed = Rig.seedFrom(m:GetFullName()),
		anim = animOf(m),
		from = nil,
		last = nil,
		switchedAt = os.clock(),
		near = true,
		retries = 0,
	}
	rigs[m] = st
	m:GetAttributeChangedSignal("Anim"):Connect(function()
		local s = rigs[m]
		if s then
			s.from = s.last
			s.anim = animOf(m)
			s.switchedAt = os.clock()
		end
	end)
end

local function anchorCF(root: BasePart, name: string): CFrame?
	local a = root:FindFirstChild(name)
	if a and a:IsA("Attachment") then
		return a.CFrame
	end
	return nil
end

local function addSpinner(m: Model)
	if spinners[m] then
		return
	end
	local spec = SPIN[assetName(m)]
	if not spec then
		return
	end
	local root = m.PrimaryPart or m:FindFirstChild("Root")
	if not root or not root:IsA("BasePart") then
		return
	end
	local parts = Rig.segParts(m, spec.seg)
	if #parts == 0 then
		return
	end
	local acf = anchorCF(root, spec.anchor)
	if not acf then
		-- no anchor: spin about the segment's own centre
		acf = root.CFrame:ToObjectSpace(parts[1].CFrame)
	end
	local anchor = acf :: CFrame
	local motor = Rig.motors(m)[spec.seg]
	local pivotWorld = root.CFrame * anchor
	local rel = {}
	for i, p in parts do
		rel[i] = pivotWorld:ToObjectSpace(p.CFrame)
		if not motor then
			-- local only: free the part from its weld so moving it does not drag the machine
			for _, w in p:GetChildren() do
				if w:IsA("WeldConstraint") then
					w.Enabled = false
				elseif w:IsA("Weld") then
					w.Enabled = false
				end
			end
			p.Anchored = true
		end
	end
	spinners[m] = {
		model = m,
		root = root,
		anchor = anchor,
		axis = spec.axis,
		speed = spec.speed,
		motor = motor,
		parts = parts,
		rel = rel,
		angle = 0,
		near = true,
		gate = spec.gate == true,
	}
end

local function consider(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	if rigKind(inst) then
		-- motors may be created right after the model is parented
		task.defer(addRig, inst)
	elseif SPIN[assetName(inst)] then
		task.delay(0.8, addSpinner, inst) -- let the rise-out-of-the-snow finish
	end
end

local function cleanup()
	for m, _ in rigs do
		if not m:IsDescendantOf(workspace) then
			rigs[m] = nil
		end
	end
	for m, _ in spinners do
		if not m:IsDescendantOf(workspace) then
			spinners[m] = nil
		end
	end
end

local function updateCulling()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local cp = cam.CFrame.Position
	for m, s in rigs do
		-- hidden rigs (flown teams, EndingService sets Hidden) are not animated
		s.near = m:GetAttribute("Hidden") ~= true and (m:GetPivot().Position - cp).Magnitude < CULL
		if next(s.motors) == nil and s.retries < 10 then
			s.retries += 1
			s.motors = Rig.motors(m)
		end
	end
	for m, s in spinners do
		s.near = (m:GetPivot().Position - cp).Magnitude < CULL
	end
end

local function stepRig(s: RigState, now: number, serverNow: number)
	local m = s.model
	local anim = s.anim
	local t = now
	if anim == "strike" then
		local at = m:GetAttribute("AnimAt")
		local since = if type(at) == "number" then serverNow - at else math.huge
		if since >= Rig.StrikeTime then
			anim = "idle"
		else
			t = math.max(since, 0)
		end
	end
	local rate = m:GetAttribute("Rate")
	local pose = Rig.pose(s.kind, anim, t, s.seed, if type(rate) == "number" and rate > 0 then rate else 1)
	local k = (now - s.switchedAt) / BLEND
	if s.from and k < 1 then
		pose = Rig.blend(s.from :: Rig.Pose, pose, k * k * (3 - 2 * k))
	end
	s.last = pose
	Rig.apply(s.motors, pose)
end

local function gateTarget(m: Model): number
	if m:GetAttribute("GateOpen") ~= true then
		return 0
	end
	local deg = m:GetAttribute("GateOpenDeg")
	return math.rad(if type(deg) == "number" then deg else -88)
end

local function stepSpinner(s: Spinner, dt: number)
	if s.gate then
		local target = gateTarget(s.model)
		s.angle += (target - s.angle) * (1 - math.exp(-s.speed * dt))
		if math.abs(target - s.angle) < 1e-3 then
			s.angle = target
		end
	else
		s.angle = (s.angle + s.speed * dt) % (math.pi * 2)
	end
	local motor = s.motor
	if motor then
		motor.Transform = CFrame.fromAxisAngle(s.axis, s.angle)
		return
	end
	if not s.root.Parent then
		return
	end
	local pivot = s.root.CFrame * s.anchor * CFrame.fromAxisAngle(s.axis, s.angle)
	for i, p in s.parts do
		p.CFrame = pivot * s.rel[i]
	end
end

function Animate.Start()
	task.spawn(function()
		local plots = workspace:WaitForChild("Plots", 60)
		if not plots then
			warn("[Animate] no workspace.Plots")
			return
		end
		for _, d in plots:GetDescendants() do
			consider(d)
		end
		plots.DescendantAdded:Connect(consider)
	end)

	local acc = 0
	RunService.Stepped:Connect(function(_t: number, dt: number)
		acc += dt
		if acc > 0.5 then
			acc = 0
			cleanup()
			updateCulling()
		end
		local now = os.clock()
		local serverNow = workspace:GetServerTimeNow()
		for _, s in rigs do
			if s.near and s.model.Parent then
				stepRig(s, now, serverNow)
			end
		end
		for _, s in spinners do
			if s.near then
				stepSpinner(s, dt)
			end
		end
	end)
end

return Animate
