--!strict
-- Guide (ui, client): decides the current objective from the State snapshot + Catalog, shows it
-- on the HUD objective line, and draws a pulsing 3D guide (a Beam arc from the player's feet plus
-- a bobbing chevron) to the next affordable pad, the machine to upgrade, or the current job's spot.
--
-- Guide.decide(state, money) is pure (no Roblox API) so it can be tested in plain Luau; its
-- dependencies (Format, Catalog) are injected with Guide.setDeps in tests and loaded in Start.
--
-- Priority (first match wins):
--   1. completed                          -> "Merry Christmas! ..."                (no arrow)
--   2. a FREE pad is visible              -> "Step on the green pad ..."           (pad)
--   3. first time at the newest job       -> "Tap the train to turn it!" etc.      (job spot)
--   4. an affordable gameplay pad         -> "Step on the green pad: <name>!"      (pad)
--   5. the next pad waits for an upgrade you can afford -> "Tap the <machine> to upgrade it!" (machine)
--   6. the next pad waits for hand work   -> "Wrap 3 more gifts to unlock: <name>" (job spot)
--   7. saving up                          -> "Earn $40 more for the <name>!"       (job spot, else pad)
--   8. everything owned                   -> "Fill every sleigh to finish!"        (job spot or none)
-- Decor pads never drive the objective (they are optional).

local Guide = {}

export type Target = { kind: string, id: string } -- kind: "pad" | "job" | "machine"
export type Objective = { text: string, sub: string?, target: Target? }

type PadDef = {
	id: string,
	name: string,
	price: number,
	kind: string,
	order: number,
	requires: { owned: { string }?, levels: { [string]: number }?, counters: { [string]: number }? }?,
}

-- Injected dependencies (pure modules)
local Format: any = nil
local Catalog: any = nil

function Guide.setDeps(format: any, catalog: any)
	Format = format
	Catalog = catalog
end

---------------------------------------------------------------------------
-- Pure decision logic
---------------------------------------------------------------------------

local JOBS = { "Turn", "Wrap", "Sort", "Load" }
local JOB_PAD = { Turn = "Dropper", Wrap = "Belt2", Sort = "SortRoom", Load = "LoadRoom" } -- pad that opens the job
local JOB_COUNTER = { Turn = "toysTurned", Wrap = "wrapsByHand", Sort = "sortsByHand", Load = "loadsByHand" }
local DEFAULT_HIRE = { Turn = "HireTurner", Wrap = "HireWrapper", Sort = "HireSorter", Load = "HireLoader" }
local COUNTER_JOB = {
	toysTurned = "Turn",
	wrapsByHand = "Wrap",
	sortsByHand = "Sort",
	loadsByHand = "Load",
	giftsMade = nil :: string?,
}
local COUNTER_WORDS: { [string]: { verb: string, noun: string } } = {
	toysTurned = { verb = "Turn", noun = "toy" },
	wrapsByHand = { verb = "Wrap", noun = "gift" },
	sortsByHand = { verb = "Sort", noun = "gift" },
	loadsByHand = { verb = "Load", noun = "gift" },
	giftsMade = { verb = "Make", noun = "gift" },
}
local FIRST_TIME = {
	Turn = "Tap the train to turn it!",
	Wrap = "Wrap the toy: tap it at the wrap table!",
	Sort = "Tap the chute button that matches the tag!",
	Load = "Tap the gift pile to load the sleigh!",
}
local KEEP_WORKING = {
	Turn = "keep turning toys",
	Wrap = "keep wrapping",
	Sort = "keep sorting",
	Load = "keep loading",
}
-- Same titles as the server's upgrade signs (UpgradeService TITLES).
Guide.MachineName = {
	Dropper = "Toy Dropper",
	WrapBelt = "Wrapping Belt",
	Sorter = "Sorter",
	Loader = "Loading Bays",
} :: { [string]: string }
-- Sorter and Loader are upgraded from a small sign beside them (Layout.UpgradeMachines click = "sign").
local TAP_TO_UPGRADE: { [string]: string } = {
	Dropper = "Tap the Toy Dropper to upgrade it!",
	WrapBelt = "Tap the Wrapping Belt to upgrade it!",
	Sorter = "Tap the Sorter's sign to upgrade it!",
	Loader = "Tap the Loading Bays sign to upgrade!",
}

local function T(kind: string, id: string): Target
	return { kind = kind, id = id }
end

local function hirePad(job: string): string
	local hires = Catalog and Catalog.Hires
	if type(hires) == "table" and type(hires[job]) == "string" then
		return hires[job]
	end
	return DEFAULT_HIRE[job]
end

-- owned may be a set {id=true} or a list {"id"}; both are accepted.
local function ownedSet(state: { [string]: any }): { [string]: boolean }
	local out: { [string]: boolean } = {}
	local o = state.owned
	if type(o) == "table" then
		for k, v in o do
			if type(k) == "string" and v then
				out[k] = true
			elseif type(v) == "string" then
				out[v] = true
			end
		end
	end
	return out
end

function Guide.level(state: { [string]: any }, machineId: string): number
	local lv = type(state.levels) == "table" and state.levels[machineId]
	if type(lv) == "number" then
		return lv
	end
	if machineId == "Dropper" then
		return if ownedSet(state)["Dropper"] then 1 else 0
	end
	return 0
end

local function counter(state: { [string]: any }, name: string): number
	local c = type(state.counters) == "table" and state.counters[name]
	return if type(c) == "number" then c else 0
end

-- The most advanced job the player still does by hand (nil when every job has an elf).
function Guide.currentJob(owned: { [string]: boolean }): string?
	local job: string? = nil
	for _, j in JOBS do
		if owned[JOB_PAD[j]] and not owned[hirePad(j)] then
			job = j
		end
	end
	return job
end

type Reason = { kind: string, id: string, need: number, have: number }

-- Unmet requirements of a pad. ownedOnly = true -> only the owned-pad reasons.
local function unmet(pad: PadDef, state: { [string]: any }, owned: { [string]: boolean }): ({ Reason }, boolean)
	local reasons: { Reason } = {}
	local ownedOk = true
	local r = pad.requires
	if r then
		if r.owned then
			for _, id in r.owned do
				if not owned[id] then
					ownedOk = false
				end
			end
		end
		if r.levels then
			for m, n in r.levels do
				local have = Guide.level(state, m)
				if have < n then
					table.insert(reasons, { kind = "level", id = m, need = n, have = have })
				end
			end
		end
		if r.counters then
			for c, n in r.counters do
				local have = counter(state, c)
				if have < n then
					table.insert(reasons, { kind = "counter", id = c, need = n, have = have })
				end
			end
		end
	end
	-- deterministic order: levels before counters, then by id
	table.sort(reasons, function(a: Reason, b: Reason): boolean
		if a.kind ~= b.kind then
			return a.kind == "level"
		end
		return a.id < b.id
	end)
	return reasons, ownedOk
end

local function gameplayPads(): { PadDef }
	local list: { PadDef } = {}
	local pads = Catalog and Catalog.Pads
	if type(pads) ~= "table" then
		return list
	end
	for _, p in pads do
		if type(p) == "table" and p.kind ~= "decor" and type(p.id) == "string" then
			table.insert(list, p :: any)
		end
	end
	table.sort(list, function(a: PadDef, b: PadDef): boolean
		return (a.order or 0) < (b.order or 0)
	end)
	return list
end

local function nextUpgrade(state: { [string]: any }, machineId: string): ({ [string]: any }?, number)
	local ups = Catalog and Catalog.Upgrades and Catalog.Upgrades[machineId]
	local lv = Guide.level(state, machineId)
	if type(ups) == "table" then
		local u = ups[lv + 1]
		if type(u) == "table" then
			return u, lv
		end
	end
	return nil, lv
end

local function the(name: string): string
	-- "the Damage Checker", but "Hire Toy Turner" and "Sleigh Loading" read better bare
	if string.sub(name, 1, 5) == "Hire " or string.sub(name, -7) == "Loading" then
		return name
	end
	return "the " .. name
end

function Guide.decide(state: { [string]: any }?, money: number): Objective
	assert(Format, "Guide: deps not set")
	if not state then
		return { text = "Loading your workshop..." }
	end
	if state.completed then
		return { text = "Merry Christmas! The workshop is complete." }
	end
	local owned = ownedSet(state)
	local pads = gameplayPads()
	local job = Guide.currentJob(owned)
	local jobTarget: Target? = if job then T("job", job) else nil

	-- available = not owned, requirements met (the pad is on the floor)
	local available: { PadDef } = {}
	for _, p in pads do
		if not owned[p.id] then
			local reasons, ownedOk = unmet(p, state, owned)
			if ownedOk and #reasons == 0 then
				table.insert(available, p)
			end
		end
	end

	-- 2. free pads (the opening: conveyor, then dropper)
	for _, p in available do
		if (p.price or 0) <= 0 then
			if p.id == "Belt1" then
				return { text = "Step on the green pad to build your conveyor!", target = T("pad", p.id) }
			end
			return { text = "Step on the free pad: " .. p.name .. "!", target = T("pad", p.id) }
		end
	end

	-- 3. first time at the newest job
	if job and counter(state, JOB_COUNTER[job]) == 0 then
		return { text = FIRST_TIME[job], target = jobTarget }
	end

	-- 4. affordable gameplay pad
	for _, p in available do
		if money >= p.price then
			return { text = "Step on the green pad: " .. p.name .. "!", target = T("pad", p.id) }
		end
	end

	-- blocked pads: unowned, every required pad owned, but a level or a counter is short (in order)
	type Blocked = { pad: PadDef, reasons: { Reason } }
	local blockedList: { Blocked } = {}
	for _, p in pads do
		if not owned[p.id] then
			local reasons, ownedOk = unmet(p, state, owned)
			if ownedOk and #reasons > 0 then
				table.insert(blockedList, { pad = p, reasons = reasons })
			end
		end
	end

	-- 5. an upgrade that unblocks a pad and that you can afford
	local savingFor: { text: string, need: number, target: Target }? = nil
	for bi, b in blockedList do
		for _, r in b.reasons do
			if r.kind == "level" then
				local up = nextUpgrade(state, r.id)
				local mName = Guide.MachineName[r.id] or r.id
				if up then
					local price = tonumber(up.price) or 0
					if money >= price then
						return {
							text = TAP_TO_UPGRADE[r.id] or ("Tap the " .. mName .. " to upgrade it!"),
							sub = if type(up.name) == "string" then "Next: " .. up.name else nil,
							target = T("machine", r.id),
						}
					end
					-- only the FIRST blocked pad's upgrade is worth saving for
					local need = price - money
					if bi == 1 and (not savingFor or need < savingFor.need) then
						savingFor = {
							text = "Earn " .. Format.price(need) .. " more to upgrade the " .. mName .. "!",
							need = need,
							target = T("machine", r.id),
						}
					end
				end
			end
		end
	end

	-- 6. hand work that unlocks a pad (the job itself earns the money, so it beats "earn more")
	for _, b in blockedList do
		local onlyCounters = true
		for _, r in b.reasons do
			if r.kind ~= "counter" then
				onlyCounters = false
			end
		end
		if onlyCounters then
			local r = b.reasons[1]
			local words = COUNTER_WORDS[r.id] or { verb = "Do", noun = "job" }
			local left = r.need - r.have
			local noun = if left == 1 then words.noun else words.noun .. "s"
			local cj = COUNTER_JOB[r.id]
			return {
				text = string.format("%s %d more %s to unlock: %s", words.verb, left, noun, b.pad.name),
				sub = string.format("%d/%d", r.have, r.need),
				target = if cj then T("job", cj) else jobTarget,
			}
		end
	end

	-- 7. saving up: the cheaper of the next available pad and the blocking upgrade
	for _, p in available do
		local need = p.price - money
		if not savingFor or need < savingFor.need then
			savingFor = {
				text = "Earn " .. Format.price(need) .. " more for " .. the(p.name) .. "!",
				need = need,
				target = T("pad", p.id),
			}
		end
		break -- only the first available (by order) competes
	end
	if savingFor then
		local sub = if job then KEEP_WORKING[job] else nil
		return { text = savingFor.text, sub = sub, target = jobTarget or savingFor.target }
	end

	-- 8. everything bought: fill the sleighs
	local cap = Catalog and Catalog.Rates and tonumber(Catalog.Rates.sleighCapacity) or 30
	local full, total = 0, 0
	if type(state.sleighFill) == "table" then
		for _, n in state.sleighFill do
			total += 1
			if type(n) == "number" and n >= cap then
				full += 1
			end
		end
	end
	return {
		text = "Fill every sleigh to finish the workshop!",
		sub = if total > 0 then string.format("%d/%d full", full, total) else nil,
		target = jobTarget,
	}
end

---------------------------------------------------------------------------
-- Roblox side: objective line + 3D guide
---------------------------------------------------------------------------

local NEAR = 9 -- studs: hide the guide once you are this close to the target
local ARROW_HEIGHT = 6

type Arrow = {
	a0: Attachment,
	a1: Attachment,
	beam: Beam,
	head: BillboardGui,
	headScale: UIScale,
}

local arrow: Arrow? = nil
local currentTarget: Target? = nil
local targetPos: Vector3? = nil
local targetHeight = 0

function Guide.Start()
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local RunService = game:GetService("RunService")
	local Shared = ReplicatedStorage:WaitForChild("Shared")
	local Config = Shared:WaitForChild("Config")
	local UITheme = require(Shared:WaitForChild("UITheme"))
	local Layout = require(Config:WaitForChild("Layout"))
	local HUD = require(script.Parent:WaitForChild("HUD"))
	local requireAny: (Instance) -> any = require :: any
	Guide.setDeps(require(Shared:WaitForChild("Format")), requireAny(Config:WaitForChild("Catalog")))

	local LP = Players.LocalPlayer
	local C = UITheme.Color

	local function plotCF(plot: Model): CFrame
		local o = plot.PrimaryPart
		return if o then o.CFrame else plot:GetPivot()
	end

	-- world position (and label height) of a target on our plot
	local function resolve(t: Target, plot: Model): (Vector3?, number)
		local cf = plotCF(plot)
		if t.kind == "pad" then
			local padsFolder = plot:FindFirstChild("Pads")
			if padsFolder then
				for _, m in padsFolder:GetChildren() do
					if m:GetAttribute("PadId") == t.id or m.Name == t.id then
						if m:IsA("Model") then
							return m:GetPivot().Position, 1
						elseif m:IsA("BasePart") then
							return m.Position, 1
						end
					end
				end
			end
			local lp = (Layout.Pads :: any)[t.id]
			if typeof(lp) == "Vector3" then
				return cf * lp, 1
			end
		elseif t.kind == "job" then
			local ws = (Layout.WorkSpots :: any)[t.id]
			if typeof(ws) == "CFrame" then
				return (cf * ws).Position, 2
			elseif typeof(ws) == "Vector3" then
				return cf * ws, 2
			end
		elseif t.kind == "machine" then
			local built = plot:FindFirstChild("Built")
			if built then
				for _, d in built:GetDescendants() do
					if d:IsA("ClickDetector") and d.Name == "Upgrade" then
						local holder: Instance? = d.Parent
						local tagged: Instance? = holder
						while tagged and tagged ~= built and tagged:GetAttribute("UpgradeMachine") == nil do
							tagged = tagged.Parent
						end
						if tagged and tagged:GetAttribute("UpgradeMachine") == t.id then
							if holder and holder:IsA("BasePart") then
								return holder.Position, holder.Size.Y / 2 + 1
							elseif holder and holder:IsA("Model") then
								local size = holder:GetExtentsSize()
								return holder:GetPivot().Position, size.Y + 1
							end
						end
					end
				end
			end
			local um = (Layout.UpgradeMachines :: any)[t.id]
			if type(um) == "table" and typeof(um.sign) == "CFrame" then
				return (cf * um.sign).Position, 3
			end
		end
		return nil, 0
	end

	-- 3D guide pieces
	local function buildArrow(): Arrow
		local a0 = Instance.new("Attachment")
		a0.Name = "SWT_GuideFrom"
		a0.Parent = workspace.Terrain
		local a1 = Instance.new("Attachment")
		a1.Name = "SWT_GuideTo"
		a1.Parent = workspace.Terrain

		local beam = Instance.new("Beam")
		beam.Name = "SWT_GuideBeam"
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.FaceCamera = true
		beam.Width0 = 0.7
		beam.Width1 = 1.1
		beam.Segments = 32
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Brightness = 2
		beam.Texture = ""
		beam.Color = ColorSequence.new(C.Afford, C.GoldLight)
		beam.Enabled = false
		beam.Parent = workspace.Terrain

		local head = Instance.new("BillboardGui")
		head.Name = "SWT_GuideHead"
		head.Adornee = a1
		head.Size = UDim2.fromOffset(70, 70)
		head.AlwaysOnTop = true
		head.LightInfluence = 0
		head.ResetOnSpawn = false
		head.StudsOffsetWorldSpace = Vector3.new(0, ARROW_HEIGHT, 0)
		head.Enabled = false
		head.Parent = LP:WaitForChild("PlayerGui")
		local holder = UITheme.frame("Holder", UDim2.fromScale(1, 1), nil, head)
		local sc = Instance.new("UIScale")
		sc.Parent = holder
		local back = UITheme.chevron(70, C.PineDark, holder)
		back.Position = UDim2.fromOffset(0, 3)
		local front = UITheme.chevron(62, C.Afford, holder)
		front.Position = UDim2.fromOffset(4, 0)
		for _, d in front:GetDescendants() do
			if d:IsA("GuiObject") then
				d.ZIndex = 2
			end
		end
		return { a0 = a0, a1 = a1, beam = beam, head = head, headScale = sc }
	end

	local function setTarget(t: Target?)
		currentTarget = t
		targetPos = nil
	end

	local function refresh()
		local state = HUD.state()
		local ok, obj = pcall(Guide.decide, state, HUD.money())
		if not ok then
			warn("[Guide] decide failed: " .. tostring(obj))
			return
		end
		local o = obj :: Objective
		HUD.setObjective(o.text, o.sub) -- HUD only animates when the text changes
		local t = o.target
		local cur = currentTarget
		if not t or not cur or t.kind ~= cur.kind or t.id ~= cur.id then
			setTarget(t)
		end
	end

	-- the flowing pulse along the beam: 20 keypoints is Roblox's limit
	local phase = 0
	local pulseAcc = 0
	local function pulse(beam: Beam, dt: number)
		phase = (phase + dt * 0.9) % 1
		pulseAcc += dt
		if pulseAcc < 1 / 30 then
			return
		end
		pulseAcc = 0
		local kps = {}
		for i = 0, 19 do
			local t = i / 19
			local wave = 0.5 - 0.5 * math.sin(2 * math.pi * (3 * t - phase))
			local tr = 0.12 + 0.6 * wave
			if t < 0.1 then
				tr = 1 - (1 - tr) * (t / 0.1) -- fade in from the feet
			end
			table.insert(kps, NumberSequenceKeypoint.new(t, math.clamp(tr, 0, 1)))
		end
		beam.Transparency = NumberSequence.new(kps)
	end

	local clock = 0
	local function step(dt: number)
		clock += dt
		local a = arrow
		if not a then
			return
		end
		local plot = HUD.plot()
		local t = currentTarget
		local char = LP.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local show = false
		if plot and t and root and root:IsA("BasePart") then
			if not targetPos then
				local p, h = resolve(t, plot)
				targetPos = p
				targetHeight = h
			end
			local tp = targetPos
			if tp then
				local drop = 3 -- R6: root centre to feet
				if hum and hum.RigType == Enum.HumanoidRigType.R15 then
					drop = hum.HipHeight + root.Size.Y / 2
				end
				local feetY = root.Position.Y - drop
				local feet = Vector3.new(root.Position.X, feetY + 0.4, root.Position.Z)
				local flat = Vector3.new(tp.X - feet.X, 0, tp.Z - feet.Z)
				if flat.Magnitude > NEAR then
					show = true
					local dest = tp + Vector3.new(0, 0.4, 0)
					local h = math.clamp(flat.Magnitude * 0.3, 2, 14)
					a.a0.CFrame = CFrame.fromMatrix(feet, Vector3.yAxis, Vector3.xAxis)
					a.a1.CFrame = CFrame.fromMatrix(dest, Vector3.yAxis, Vector3.xAxis)
					a.beam.CurveSize0 = h
					a.beam.CurveSize1 = -h -- control point 2 = A1 - Axis1 * CurveSize1 = above the target
					local bob = math.sin(clock * 3) * 0.5
					a.head.StudsOffsetWorldSpace = Vector3.new(0, ARROW_HEIGHT + targetHeight + bob, 0)
					a.headScale.Scale = 1 + 0.08 * math.sin(clock * 6)
					pulse(a.beam, dt)
				end
			end
		end
		if a.beam.Enabled ~= show then
			a.beam.Enabled = show
			a.head.Enabled = show
		end
	end

	arrow = buildArrow()
	HUD.onState(function()
		refresh()
	end)
	HUD.onMoney(function()
		refresh()
	end)
	HUD.onPlot(function()
		targetPos = nil
		refresh()
	end)
	-- pads appear/disappear and machines get built: re-resolve now and then
	task.spawn(function()
		while true do
			task.wait(1)
			targetPos = nil
			refresh()
		end
	end)
	RunService.RenderStepped:Connect(step)
end

return Guide
