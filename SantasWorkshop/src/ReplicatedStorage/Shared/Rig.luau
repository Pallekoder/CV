--!strict
-- Rig (gameplay): procedural animation for the segmented rigs (Elf, Reindeer,
-- Repairer arm). No animation uploads: poses are maths on time, applied to
-- Motor6D.Transform by Client/Animate.luau every frame.
--
-- Rig.pose(kind, anim, t, seed) is PURE (plain numbers, no Roblox types) so the
-- cycles are unit-tested in qa/tests/rig.test.luau. Rig.apply / Rig.motors /
-- Rig.segParts / Rig.hinge use Roblox types and run only in game.
--
-- Axis convention (model space, per CONTRACT): +X right, +Y up, front = -Z.
-- Limbs are modelled hanging straight, so a positive rotation about X swings a
-- hanging limb FORWARD (toward -Z) and raises a forward-pointing arm.
-- A pose maps a joint name (or segment name) to {rx, ry, rz, px?, py?, pz?}.
-- The key "Root" is the joint from the model Root to the root segment (body bob).

local Rig = {}

export type Euler = { number }
export type Pose = { [string]: Euler }

local TAU = math.pi * 2
local sin, abs, max = math.sin, math.abs, math.max

local function clamp01(x: number): number
	return if x < 0 then 0 elseif x > 1 then 1 else x
end

local function smooth(x: number): number
	x = clamp01(x)
	return x * x * (3 - 2 * x)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

---------------------------------------------------------------- Elf
-- Rates in Hz. A "work" cycle lasts one elf action; Animate passes the job period
-- through the `Rate` attribute so the motion matches the work speed.
local ELF = {}

function ELF.idle(t: number, s: number): Pose
	local b = sin(TAU * 0.35 * t + s)
	return {
		Root = { 0, 0, 0, 0, 0.04 * b, 0 },
		Neck = { 0.04 * b, 0.25 * sin(TAU * 0.11 * t + s * 2), 0.05 * sin(TAU * 0.07 * t + s) },
		ShoulderL = { 0.05 * b, 0, -0.08 - 0.03 * b },
		ShoulderR = { 0.05 * b, 0, 0.08 + 0.03 * b },
		HipL = { 0, 0, -0.03 },
		HipR = { 0, 0, 0.03 },
	}
end

function ELF.walk(t: number, s: number): Pose
	local w = TAU * 2.2 * t + s
	local k = sin(w)
	return {
		Root = { 0, 0.08 * k, 0, 0, 0.14 * abs(sin(w)), 0 },
		Neck = { 0.06 * sin(2 * w), -0.06 * k, 0 },
		ShoulderL = { -0.55 * k, 0, -0.12 },
		ShoulderR = { 0.55 * k, 0, 0.12 },
		HipL = { 0.6 * k, 0, 0 },
		HipR = { -0.6 * k, 0, 0 },
	}
end

-- Waiting for work: hands on hips, tapping the right foot.
function ELF.tap(t: number, s: number): Pose
	local tap = max(0, sin(TAU * 2.4 * t))
	return {
		Root = { 0, 0, 0.03 * sin(TAU * 0.3 * t + s), 0, 0, 0 },
		Neck = { -0.05, 0.3 * sin(TAU * 0.15 * t + s), 0.12 * sin(TAU * 0.25 * t) },
		ShoulderL = { 0.35, 0, -0.75 },
		ShoulderR = { 0.35, 0, 0.75 },
		HipL = { 0, 0, -0.04 },
		HipR = { 0.22 * tap, 0, 0.08 },
	}
end

-- Turning toys: both hands forward, twisting together like a steering wheel.
function ELF.turn(t: number, s: number, rate: number): Pose
	local w = TAU * rate * t
	local k = sin(w)
	return {
		Root = { 0, 0.05 * k, 0, 0, -0.03 * abs(k), 0 },
		Neck = { 0.3, 0.08 * k, 0 },
		ShoulderL = { 1.15 + 0.12 * k, 0, -0.2 + 0.28 * k },
		ShoulderR = { 1.15 - 0.12 * k, 0, 0.2 + 0.28 * k },
		HipL = { 0, 0, -0.04 },
		HipR = { 0, 0, 0.04 },
	}
end

-- Wrapping: hands forward, folding inward and patting the seal.
function ELF.wrap(t: number, s: number, rate: number): Pose
	local p = (t * rate) % 1
	local fold = smooth(p / 0.4) * (1 - smooth((p - 0.8) / 0.2))
	local pat = if p > 0.45 and p < 0.75 then abs(sin((p - 0.45) / 0.3 * TAU * 2)) else 0
	return {
		Root = { 0.05 * fold, 0, 0, 0, -0.05 * pat, 0 },
		Neck = { 0.35, 0, 0 },
		ShoulderL = { 1.05 - 0.15 * pat, 0, -0.45 + 0.42 * fold },
		ShoulderR = { 1.05 - 0.15 * pat, 0, 0.45 - 0.42 * fold },
		HipL = { 0, 0, -0.04 },
		HipR = { 0, 0, 0.04 },
	}
end

-- Sorting: the right arm reaches up and pulls a lever down; left hand on hip.
function ELF.sort(t: number, s: number, rate: number): Pose
	local p = (t * rate) % 1
	local reach = smooth(p / 0.35)
	local pull = smooth((p - 0.45) / 0.2)
	local back = smooth((p - 0.75) / 0.25)
	local arm = lerp(lerp(0.4, 2.5, reach), 1.0, pull)
	arm = lerp(arm, 0.4, back)
	return {
		Root = { 0, 0, 0, 0, -0.08 * pull * (1 - back), 0 },
		Neck = { -0.1 + 0.25 * pull, 0, 0 },
		ShoulderL = { 0.35, 0, -0.75 },
		ShoulderR = { arm, 0, 0.15 },
		HipL = { 0.1 * pull * (1 - back), 0, -0.04 },
		HipR = { -0.1 * pull * (1 - back), 0, 0.04 },
	}
end

-- Loading: crouch to the pile, then toss the gift up and over into the sleigh.
function ELF.load(t: number, s: number, rate: number): Pose
	local p = (t * rate) % 1
	local down = smooth(p / 0.45)
	local toss = smooth((p - 0.5) / 0.25)
	local settle = smooth((p - 0.8) / 0.2)
	local arms = lerp(lerp(0.2, -0.3, down), 2.7, toss)
	arms = lerp(arms, 0.2, settle)
	local crouch = down * (1 - toss)
	return {
		Root = { 0.25 * crouch, 0, 0, 0, -0.35 * crouch + 0.12 * toss * (1 - settle), 0 },
		Neck = { 0.25 * crouch - 0.3 * toss * (1 - settle), 0, 0 },
		ShoulderL = { arms, 0, -0.15 },
		ShoulderR = { arms, 0, 0.15 },
		HipL = { -0.45 * crouch, 0, -0.05 },
		HipR = { -0.45 * crouch, 0, 0.05 },
	}
end

-- Cheering (the ending): both arms up and waving, little hops.
function ELF.cheer(t: number, s: number): Pose
	local w = TAU * 1.6 * t + s
	return {
		Root = { 0, 0, 0, 0, 0.35 * abs(sin(w)), 0 },
		Neck = { -0.25, 0, 0.1 * sin(w) },
		ShoulderL = { 2.7, 0, -0.35 - 0.25 * sin(w * 2) },
		ShoulderR = { 2.7, 0, 0.35 + 0.25 * sin(w * 2) },
		HipL = { 0.15 * sin(w), 0, -0.05 },
		HipR = { -0.15 * sin(w), 0, 0.05 },
	}
end

---------------------------------------------------------------- Reindeer
local DEER = {}

function DEER.idle(t: number, s: number): Pose
	local graze = smooth((sin(TAU * 0.05 * t + s) - 0.6) / 0.4) -- now and then the head dips
	local flick = max(0, sin(TAU * 0.7 * t + s * 3)) ^ 6
	return {
		Root = { 0, 0, 0, 0, 0.03 * sin(TAU * 0.3 * t + s), 0 },
		Neck = { 0.55 * graze + 0.04 * sin(TAU * 0.4 * t), 0.15 * sin(TAU * 0.08 * t + s), 0 },
		TailBase = { 0, 0.5 * flick, 0 },
		HipFL = { 0, 0, 0 },
		HipFR = { 0.05 * max(0, sin(TAU * 0.09 * t + s)), 0, 0 },
		HipBL = { 0, 0, 0 },
		HipBR = { 0, 0, 0 },
	}
end

-- Trot: diagonal pairs move together (FL with BR, FR with BL).
function DEER.trot(t: number, s: number): Pose
	local w = TAU * 2.0 * t + s
	local k = sin(w)
	return {
		Root = { 0.03 * sin(2 * w), 0, 0, 0, 0.22 * abs(sin(w)), 0 },
		Neck = { 0.08 * sin(2 * w), 0, 0 },
		TailBase = { 0.2, 0.25 * sin(w * 1.5), 0 },
		HipFL = { 0.55 * k, 0, 0 },
		HipBR = { 0.55 * k, 0, 0 },
		HipFR = { -0.55 * k, 0, 0 },
		HipBL = { -0.55 * k, 0, 0 },
	}
end

-- Flying: front legs tucked forward, back legs stretched, a slow paddle.
function DEER.fly(t: number, s: number): Pose
	local w = TAU * 0.9 * t + s
	local k = sin(w)
	return {
		Root = { 0, 0, 0.04 * sin(w * 0.5), 0, 0.35 * sin(w), 0 },
		Neck = { -0.25, 0, 0 },
		TailBase = { 0.4, 0.15 * k, 0 },
		HipFL = { 0.95 + 0.2 * k, 0, 0 },
		HipFR = { 0.95 - 0.2 * k, 0, 0 },
		HipBL = { -0.85 + 0.15 * k, 0, 0 },
		HipBR = { -0.85 - 0.15 * k, 0, 0 },
	}
end

---------------------------------------------------------------- Repairer
-- Keys are segment names (Arm1 at the Shoulder anchor, Arm2 at the Elbow). Per the artist's
-- meta.anim (export/Machines.json): the arm sits on the model's +X side over the belt and the
-- joints rotate about Roblox Z (the belt travel axis); +Z rotation lowers the hammer.
-- StrikeShoulder/StrikeElbow (meta strikeDeg 9.5 / -3.25) put the hammer face 0.75 studs lower,
-- on the toy. `strike` is a one-shot: wind up (lift), slam, hold, recover; t is the time since
-- the strike began (Animate falls back to idle after Rig.StrikeTime).
local ARM = {}
Rig.StrikeTime = 0.6
Rig.StrikeShoulder = math.rad(9.5)
Rig.StrikeElbow = math.rad(-3.25)
local WIND_SHOULDER = math.rad(-16)
local WIND_ELBOW = math.rad(10)

function ARM.idle(t: number, s: number): Pose
	local k = sin(TAU * 0.4 * t + s)
	return { Arm1 = { 0, 0, 0.012 * k }, Arm2 = { 0, 0, -0.008 * k } }
end

function ARM.strike(t: number, _s: number): Pose
	local p = clamp01(t / Rig.StrikeTime)
	local raise = smooth(p / 0.45)
	local slam = smooth((p - 0.45) / 0.12)
	local recover = smooth((p - 0.66) / 0.34)
	local a1 = lerp(lerp(0, WIND_SHOULDER, raise), Rig.StrikeShoulder, slam)
	local a2 = lerp(lerp(0, WIND_ELBOW, raise), Rig.StrikeElbow, slam)
	return { Arm1 = { 0, 0, lerp(a1, 0, recover) }, Arm2 = { 0, 0, lerp(a2, 0, recover) } }
end

---------------------------------------------------------------- public pure API
local KINDS: { [string]: { [string]: any } } = { Elf = ELF, Reindeer = DEER, Repairer = ARM }

-- anim may be "idle", "walk", "tap", "cheer", "trot", "fly", "strike" or "work:<job>"
-- (job = turn | wrap | sort | load). rate (Hz) paces work cycles; seed desyncs rigs.
function Rig.pose(kind: string, anim: string, t: number, seed: number?, rate: number?): Pose
	local lib = KINDS[kind] or ELF
	local s = seed or 0
	local name = anim
	local job = string.match(anim, "^work:(%a+)$")
	if job then
		name = job
	end
	local fn = lib[name] or lib.idle
	return fn(t, s, rate or 1)
end

-- Blend two poses (w = 0 gives a, 1 gives b). Missing keys blend toward rest.
function Rig.blend(a: Pose, b: Pose, w: number): Pose
	local out: Pose = {}
	local rest = { 0, 0, 0, 0, 0, 0 }
	for k, ea in a do
		local eb = b[k] or rest
		local e = {}
		for i = 1, 6 do
			e[i] = lerp(ea[i] or 0, eb[i] or 0, w)
		end
		out[k] = e
	end
	for k, eb in b do
		if out[k] == nil then
			local e = {}
			for i = 1, 6 do
				e[i] = lerp(0, eb[i] or 0, w)
			end
			out[k] = e
		end
	end
	return out
end

-- A deterministic per-instance seed from a string (e.g. the model's full name).
function Rig.seedFrom(str: string): number
	local h = 0
	for i = 1, #str do
		h = (h * 31 + string.byte(str, i)) % 100003
	end
	return h / 100003 * TAU
end

---------------------------------------------------------------- Roblox helpers
-- Motors of a rig keyed by joint name AND by the segment name of Part1, so poses
-- can address either. The motor whose Part0 is the model's Root is also "Root".
function Rig.motors(model: Model): { [string]: Motor6D }
	local map: { [string]: Motor6D? } = {}
	local root = model.PrimaryPart
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") then
			map[d.Name] = d
			local p1 = d.Part1
			if p1 then
				local seg = p1:GetAttribute("Seg")
				local key = if type(seg) == "string" then seg else (string.gsub(p1.Name, "^Seg_", ""))
				if map[key] == nil then
					map[key] = d
				end
			end
			if root and d.Part0 == root and map.Root == nil then
				map.Root = d
			end
		end
	end
	return map :: any
end

function Rig.apply(motors: { [string]: Motor6D }, pose: Pose)
	for k, e in pose do
		local m = motors[k]
		if m then
			m.Transform = CFrame.new(e[4] or 0, e[5] or 0, e[6] or 0) * CFrame.fromEulerAnglesXYZ(e[1], e[2], e[3])
		end
	end
end

function Rig.reset(motors: { [string]: Motor6D })
	for _, m in motors do
		m.Transform = CFrame.identity
	end
end

-- Parts of a model whose Seg attribute (or name) matches `seg`.
function Rig.segParts(model: Instance, seg: string): { BasePart }
	local out = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and (d:GetAttribute("Seg") == seg or d.Name == seg) and d.Name ~= "Root" then
			table.insert(out, d)
		end
	end
	return out
end

-- Walk an anchored-root model (pivot at its feet) along world floor points at `speed`
-- studs/s, turning smoothly to face travel, then (optionally) turn to face `faceAt`.
-- Yields until done. Returns false if cancelled (`cancel()` true or model removed).
-- The caller sets the `Anim` attribute ("walk" before, something else after).
function Rig.walkPath(model: Model, points: { Vector3 }, speed: number, faceAt: CFrame?, cancel: (() -> boolean)?): boolean
	local RunService = game:GetService("RunService")
	local Path = require(script.Parent:WaitForChild("Path")) :: any
	local start = model:GetPivot()
	local pts = { start.Position }
	for _, p in points do
		if (p - pts[#pts]).Magnitude > 0.05 then
			table.insert(pts, p)
		end
	end
	local rot = start.Rotation
	if #pts >= 2 then
		local path = Path.new(pts)
		local total = path:length()
		local s = 0
		while s < total do
			local dt = RunService.Heartbeat:Wait()
			if (cancel and cancel()) or not model.Parent then
				return false
			end
			s = math.min(total, s + speed * dt)
			local cf: CFrame = path:cframeAt(s)
			local look = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
			if look.Magnitude > 1e-3 then
				local want = CFrame.lookAt(Vector3.zero, look.Unit).Rotation
				rot = rot:Lerp(want, math.min(1, dt * 9))
			end
			model:PivotTo(CFrame.new(cf.Position) * rot)
		end
	end
	if faceAt then
		local pos = model:GetPivot().Position
		local want = faceAt.Rotation
		local t = 0
		while t < 0.3 do
			local dt = RunService.Heartbeat:Wait()
			if (cancel and cancel()) or not model.Parent then
				return false
			end
			t += dt
			rot = rot:Lerp(want, math.min(1, t / 0.3))
			model:PivotTo(CFrame.new(pos) * rot)
		end
		model:PivotTo(CFrame.new(pos) * want)
	end
	return true
end

-- Set the anim attributes the client reads (Animate.luau).
function Rig.setAnim(model: Instance, anim: string, rate: number?)
	if model:GetAttribute("Anim") ~= anim then
		model:SetAttribute("Anim", anim)
		model:SetAttribute("AnimAt", workspace:GetServerTimeNow())
	end
	if rate then
		model:SetAttribute("Rate", rate)
	end
end

-- Restart a one-shot anim (e.g. "strike") even if it is already the current one.
function Rig.playOnce(model: Instance, anim: string)
	model:SetAttribute("AnimAt", workspace:GetServerTimeNow())
	model:SetAttribute("Anim", anim)
end

-- A hinge that swings parts about a pivot (server or client). The parts are freed from
-- their welds and anchored. Returns set(angle): rotate `angle` radians about the
-- pivot's `axis` (default Y), relative to where they were when the hinge was made.
function Rig.hinge(parts: { BasePart }, pivot: CFrame, axis: Vector3?): (number) -> ()
	local ax = axis or Vector3.yAxis
	local rel = {}
	for i, p in parts do
		rel[i] = pivot:ToObjectSpace(p.CFrame)
		-- AssetLib welds parts to Root: free them, or moving one would drag the whole model
		for _, w in p:GetChildren() do
			if w:IsA("WeldConstraint") then
				w.Enabled = false
			elseif w:IsA("Weld") then
				w.Enabled = false
			end
		end
		p.Anchored = true
	end
	return function(angle: number)
		local rot = pivot * CFrame.fromAxisAngle(ax, angle)
		for i, p in parts do
			if p.Parent then
				p.CFrame = rot * rel[i]
			end
		end
	end
end

return Rig
