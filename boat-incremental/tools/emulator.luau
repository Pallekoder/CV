-- A small Roblox in Lune: loads a built place file and runs its real server and client scripts on a virtual clock.
-- Every world (each server, each client) has its own instance tree; the server's tree is replicated with parts streaming in
-- and out, remotes copy their payload, DataStores keep JSON. Class and property names, value types and defaults come from Lune's
-- reflection database, so a typo fails here as it would in Studio. What is simplified: see tools/README.md.
local roblox = require("@lune/roblox")
local luau = require("@lune/luau")
local serde = require("@lune/serde")
local fs = require("@lune/fs")
local db = roblox.getReflectionDatabase()

local Emu = {
	errors = {} :: { any }, -- { world, text, trace, t, n }
	warnings = {} :: { any },
	issues = {} :: { any }, -- suspicious but legal things: sparse arrays in remotes, NaN positions, endless WaitForChild
	verbose = false,
	studio = false,
	noDatastores = false,
	epoch = 1767000000, -- os.time() at virtual second 0
	datastoreFails = nil :: ((op: string, store: string, key: string) -> boolean)?,
	datastoreDelay = 0.1,
	netDelay = 0.05,
	viewport = { 1280, 720 },
	touch = false,
	purchases = "accept", -- what players answer to a purchase prompt: accept, decline or ignore
	policy = nil :: any, -- overrides for PolicyService:GetPolicyInfoForPlayerAsync
	shopFails = false, -- MarketplaceService and PolicyService web calls error
	streamRadius = nil :: number?, -- overrides Workspace.StreamingTargetRadius
	deferSignals = false,
	friends = {} :: { [string]: boolean }, -- "1:2" = true makes users 1 and 2 friends
	clientLoad = 1, -- seconds between joining and the first client script
	dt = 1 / 30,
}
local now = 0
function Emu.now(): number
	return now
end

local Vector3, Vector2, CFrame, UDim2, Color3 = roblox.Vector3, roblox.Vector2, roblox.CFrame, roblox.UDim2, roblox.Color3
local V0, CF0 = Vector3.zero, CFrame.new()
local nop = function() end
local function yes(): boolean
	return true
end
local function no(): boolean
	return false
end

local function note(list: { any }, world: any, text: any, trace: string?)
	text = tostring(text)
	for _, e in list do
		if e.text == text and e.world == world then
			e.n += 1
			return
		end
	end
	table.insert(list, { world = world, text = text, trace = trace or "", t = now, n = 1 })
	if Emu.verbose then
		print(string.format("  %7.2f %s: %s", now, tostring(world), text))
	end
end

-- ================================================================ enums: cached so items work as table keys
local enumCache: { [string]: any } = {}
local function enumOf(name: string): any
	local e = enumCache[name]
	if not e then
		local source = (roblox.Enum :: any)[name] -- errors on an unknown enum
		local items = {}
		e = setmetatable({}, {
			__index = function(_, k)
				if k == "GetEnumItems" then
					return function()
						local out = {}
						for i, item in source:GetEnumItems() do
							out[i] = e[item.Name]
						end
						return out
					end
				elseif k == "FromName" or k == "FromValue" then
					return function(_, x)
						local item = source[k](source, x)
						return item and e[item.Name]
					end
				end
				items[k] = items[k] or source[k] -- errors on an unknown item
				return items[k]
			end,
			__tostring = function()
				return name
			end,
		})
		enumCache[name] = e
	end
	return e
end
local Enums: any = setmetatable({}, {
	__index = function(_, k)
		return enumOf(k)
	end,
})
local function enumName(v: any): string
	return string.match(tostring(v.EnumType), "[%w_]+$") :: string
end
local function intern(v: any): any
	return if typeof(v) == "EnumItem" then enumOf(enumName(v))[v.Name] else v
end

-- ================================================================ scheduler
local heap: { any } = {}
local seq = 0
local ready: { () -> () } = {}
local threadWorld: { [thread]: any } = setmetatable({}, { __mode = "k" }) :: any
local cancelled: { [thread]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function less(a: any, b: any): boolean
	return if a.t == b.t then a.s < b.s else a.t < b.t
end
local function push(t: number, run: () -> ())
	seq += 1
	local i = #heap + 1
	heap[i] = { t = t, s = seq, run = run }
	while i > 1 do
		local p = i // 2
		if not less(heap[i], heap[p]) then
			break
		end
		heap[i], heap[p] = heap[p], heap[i]
		i = p
	end
end
local function pop(): any
	local top, n = heap[1], #heap
	heap[1] = heap[n]
	heap[n] = nil
	n -= 1
	local i = 1
	while true do
		local l, m = i * 2, i
		if l <= n and less(heap[l], heap[m]) then
			m = l
		end
		if l + 1 <= n and less(heap[l + 1], heap[m]) then
			m = l + 1
		end
		if m == i then
			return top
		end
		heap[i], heap[m] = heap[m], heap[i]
		i = m
	end
end

local function resume(co: thread, ...: any)
	local w = threadWorld[co]
	if cancelled[co] or (w and w.dead) or coroutine.status(co) ~= "suspended" then
		return
	end
	local ok, err = coroutine.resume(co, ...)
	if not ok then
		note(Emu.errors, w and w.name or "harness", err, debug.traceback(co))
	end
end
local function threadIn(w: any, fn: any): thread
	local co = if type(fn) == "thread" then fn else coroutine.create(fn)
	threadWorld[co] = threadWorld[co] or w
	return co
end
local function spawnIn(w: any, fn: any, ...: any): thread
	local co = threadIn(w, fn)
	resume(co, ...)
	return co
end
local function deferIn(w: any, fn: any, ...: any): thread
	local co = threadIn(w, fn)
	local args = table.pack(...)
	table.insert(ready, function()
		resume(co, table.unpack(args, 1, args.n))
	end)
	return co
end
local function drain()
	local guard = 0
	while #ready > 0 do
		local list = ready
		ready = {}
		for _, run in list do
			run()
		end
		guard += 1
		if guard > 200 then
			note(Emu.errors, "harness", "task.defer never settles")
			return
		end
	end
end
local function waitFor(t: number?): number
	local co, from = coroutine.running(), now
	push(now + math.max(0, t or 0), function()
		resume(co, now - from)
	end)
	return coroutine.yield()
end

-- ================================================================ typed objects and signals
local TYPES: { [any]: string } = {}
local function rbxTypeof(v: any): string
	if type(v) == "table" then
		local mt = getmetatable(v)
		return mt and TYPES[mt] or "table"
	end
	return typeof(v)
end
local function rbxType(v: any): string
	local t = type(v)
	if t == "table" then
		local mt = getmetatable(v)
		return if mt and TYPES[mt] then "userdata" else "table"
	elseif t == "userdata" and typeof(v) == "Vector3" then
		return "vector"
	end
	return t
end

local ConnMT = { __index = {} :: any }
TYPES[ConnMT] = "RBXScriptConnection"
function ConnMT.__index.Disconnect(self: any)
	self.Connected = false
	local i = table.find(self._sig._list, self)
	if i then
		self._sig._list = table.clone(self._sig._list)
		table.remove(self._sig._list, i)
	end
end
local Sig: any = {}
local SigMT = {
	__index = function(_, k)
		return Sig[k] or error(`{k} is not a valid member of RBXScriptSignal`, 2)
	end,
}
TYPES[SigMT] = "RBXScriptSignal"
local function newSignal(w: any, name: string): any
	return setmetatable({ _list = {}, _w = w, _name = name, _queue = false }, SigMT)
end
function Sig.Connect(self: any, fn: any): any
	if type(fn) ~= "function" then
		error(`Attempt to connect failed: Passed value is not a function ({self._name})`, 2)
	end
	local c = setmetatable({ Connected = true, _sig = self, _fn = fn }, ConnMT)
	self._list = table.clone(self._list)
	table.insert(self._list, c)
	if self._queue then -- remotes hold events until somebody listens
		local held = self._queue
		self._queue = false
		for _, args in held do
			deferIn(self._w, fn, table.unpack(args, 1, args.n))
		end
	end
	return c
end
Sig.ConnectParallel = Sig.Connect
function Sig.Once(self: any, fn: any): any
	local c: any
	c = Sig.Connect(self, function(...)
		c:Disconnect()
		fn(...)
	end)
	return c
end
function Sig.Wait(self: any): ...any
	local co = coroutine.running()
	Sig.Once(self, function(...)
		resume(co, ...)
	end)
	return coroutine.yield()
end
local function fire(sig: any, ...: any)
	if not sig then
		return
	elseif sig._queue and #sig._list == 0 then
		table.insert(sig._queue, table.pack(...))
		return
	end
	for _, c in sig._list do
		if c.Connected then
			(if Emu.deferSignals then deferIn else spawnIn)(sig._w, c._fn, ...)
		end
	end
end

-- ================================================================ class information
local EVENTS: { [string]: string } = {
	Instance = "AncestryChanged ChildAdded ChildRemoved DescendantAdded DescendantRemoving Destroying AttributeChanged Changed",
	DataModel = "Loaded", AnimationTrack = "DidLoop Ended KeyframeReached Stopped", Animator = "AnimationPlayed",
	ClickDetector = "MouseClick MouseHoverEnter MouseHoverLeave RightMouseClick",
	CollectionService = "TagAdded TagRemoved", GuiService = "MenuClosed MenuOpened", LogService = "MessageOut",
	GuiObject = "DragBegin DragStopped InputBegan InputChanged InputEnded MouseEnter MouseLeave MouseMoved MouseWheelBackward MouseWheelForward SelectionGained SelectionLost TouchLongPress TouchPan TouchPinch TouchRotate TouchSwipe TouchTap",
	GuiButton = "Activated MouseButton1Click MouseButton1Down MouseButton1Up MouseButton2Click MouseButton2Down MouseButton2Up SecondaryActivated",
	TextBox = "FocusLost Focused ReturnPressedFromOnScreenKeyboard",
	Humanoid = "AnimationPlayed Climbing Died FallingDown FreeFalling GettingUp HealthChanged Jumping MoveToFinished PlatformStanding Ragdoll Running Seated StateChanged StateEnabledChanged Strafing Swimming Touched",
	Lighting = "LightingChanged", BasePart = "TouchEnded Touched", Camera = "InterpolationFinished",
	MarketplaceService = "PromptGamePassPurchaseFinished PromptProductPurchaseFinished PromptPurchaseFinished PromptPremiumPurchaseFinished",
	Mouse = "Button1Down Button1Up Button2Down Button2Up Idle KeyDown KeyUp Move WheelBackward WheelForward",
	Player = "CharacterAdded CharacterAppearanceLoaded CharacterRemoving Chatted Idled OnTeleport",
	Players = "PlayerAdded PlayerRemoving PlayerMembershipChanged",
	ProximityPrompt = "PromptButtonHoldBegan PromptButtonHoldEnded PromptHidden PromptShown TriggerEnded Triggered",
	ProximityPromptService = "PromptButtonHoldBegan PromptButtonHoldEnded PromptHidden PromptShown PromptTriggerEnded PromptTriggered",
	RunService = "Heartbeat PostSimulation PreAnimation PreRender PreSimulation RenderStepped Stepped",
	Sound = "DidLoop Ended Loaded Paused Played Resumed Stopped", Team = "PlayerAdded PlayerRemoved",
	TextChannel = "MessageReceived", TextChatService = "BubbleDisplayed MessageReceived SendingMessage",
	Tool = "Activated Deactivated Equipped Unequipped", TweenBase = "Completed", UIPageLayout = "PageEnter PageLeave Stopped",
	UserInputService = "GamepadConnected GamepadDisconnected InputBegan InputChanged InputEnded JumpRequest LastInputTypeChanged PointerAction TextBoxFocusReleased TextBoxFocused TouchEnded TouchLongPress TouchMoved TouchPan TouchPinch TouchRotate TouchStarted TouchSwipe TouchTap TouchTapInWorld WindowFocusReleased WindowFocused",
	RemoteEvent = "OnServerEvent OnClientEvent", UnreliableRemoteEvent = "OnServerEvent OnClientEvent", BindableEvent = "Event",
}
local FALLBACK: { [string]: any } = {
	Bool = false, Float32 = 0, Float64 = 0, Int32 = 0, Int64 = 0, String = "", ContentId = "", Vector3 = V0, Vector2 = Vector2.new(),
	CFrame = CF0, UDim2 = UDim2.new(), UDim = roblox.UDim.new(), Color3 = Color3.new(), BrickColor = roblox.BrickColor.new("Medium stone grey"),
}
-- Defaults the reflection database leaves out.
local MISSING: { [string]: { [string]: any } } = {
	BaseScript = { Enabled = true }, WeldConstraint = { Enabled = true }, Lighting = { ClockTime = 14 }, UICorner = { CornerRadius = roblox.UDim.new(0, 8) },
	SurfaceGui = { Face = enumOf("NormalId").Front }, FaceInstance = { Face = enumOf("NormalId").Front }, UIGridStyleLayout = { FillDirection = enumOf("FillDirection").Vertical },
	BasePart = { Material = enumOf("Material").Plastic }, Part = { Shape = enumOf("PartType").Block }, Player = { CameraMaxZoomDistance = 128, CameraMinZoomDistance = 0.5 },
	Sound = { SoundId = "" },
}
type Fns = { [string]: any }
local methods: { [string]: Fns } = {}
local getters: { [string]: Fns } = {}
local setters: { [string]: Fns } = {}
local function class(name: string, m: Fns?, g: Fns?, s: Fns?)
	for i, store in { methods, getters, setters } do
		store[name] = store[name] or {}
		for k, fn in (if i == 1 then m elseif i == 2 then g else s) or {} do
			store[name][k] = fn
		end
	end
end

local infos: { [string]: any } = {}
local function infoOf(name: string): any
	if infos[name] then
		return infos[name]
	end
	local c = db:GetClass(name)
	if not c then
		return nil
	end
	local parent = if c.Superclass then infoOf(c.Superclass) else nil
	local info: any = { name = name, isa = {}, mem = {}, defaults = {}, service = false, creatable = true }
	if parent then
		info.isa, info.mem = table.clone(parent.isa), table.clone(parent.mem)
	end
	info.isa[name] = true
	for _, tag in c.Tags do
		if tag == "Service" then
			info.service = true
		elseif tag == "NotCreatable" then
			info.creatable = false
		end
	end
	for k, p in c.Properties do
		local s = tostring(p.Scriptability)
		if s ~= "None" then
			local t = tostring(p.Datatype)
			info.mem[k] = { kind = "p", type = t, enum = string.match(t, "^Enum%.(.+)"), write = s == "ReadWrite" or s == "Write" }
		end
	end
	for k, v in c.DefaultProperties do
		info.defaults[k] = intern(v)
	end
	local up = name :: string?
	while up do
		for k, v in MISSING[up] or {} do
			if info.defaults[k] == nil then
				info.defaults[k] = v
			end
		end
		up = db:GetClass(up).Superclass
	end
	for word in string.gmatch(EVENTS[name] or "", "%S+") do
		if not info.mem[word] then
			info.mem[word] = { kind = "e" }
		end
	end
	for k, fn in getters[name] or {} do
		local old = info.mem[k] or {}
		info.mem[k] = { kind = "g", get = fn, set = old.set, type = old.type, enum = old.enum, write = old.write }
	end
	for k, fn in setters[name] or {} do
		local old = info.mem[k] or {}
		info.mem[k] = { kind = old.kind or "p", get = old.get, set = fn, type = old.type, enum = old.enum, write = true }
	end
	for k, fn in methods[name] or {} do
		info.mem[k] = { kind = "m", fn = fn }
	end
	infos[name] = info
	return info
end

-- ================================================================ instances
local D = newproxy()
local InstMT: any = {}
TYPES[InstMT] = "Instance"
local function data(inst: any): any
	return rawget(inst, D)
end
local function isInst(v: any): boolean
	return type(v) == "table" and getmetatable(v) == InstMT
end
local function fullName(d: any): string
	local out = d.name
	local p = d.parent
	while p and p.parent do
		out = p.name .. "." .. out
		p = p.parent
	end
	return out
end
local function make(w: any, className: string, name: string?): any
	local inst = {}
	local d = { inst = inst, info = infoOf(className), class = className, name = name or className, props = {}, attrs = {}, tags = {}, children = {}, sigs = {}, w = w, live = false }
	rawset(inst, D, d)
	setmetatable(inst, InstMT)
	return d
end
local function signalOf(d: any, key: string): any
	local s = d.sigs[key]
	if not s then
		s = newSignal(d.w, key)
		d.sigs[key] = s
		if key == "Touched" or key == "TouchEnded" then
			d.w.touch[d] = d.w.touch[d] or {}
		elseif key == "OnClientEvent" or key == "OnServerEvent" then
			s._queue = {}
		end
	end
	return s
end

local function finite(n: number): boolean
	return n == n and math.abs(n) < math.huge
end
local WANT = {
	Bool = "boolean", Vector3 = "Vector3", Vector2 = "Vector2", CFrame = "CFrame", OptionalCFrame = "CFrame", UDim2 = "UDim2", UDim = "UDim", Color3 = "Color3", Color3uint8 = "Color3",
	BrickColor = "BrickColor", Font = "Font", NumberRange = "NumberRange", NumberSequence = "NumberSequence", ColorSequence = "ColorSequence", Rect = "Rect",
	PhysicalProperties = "PhysicalProperties", Ray = "Ray", Faces = "Faces", Axes = "Axes",
}
local NUMERIC = { Float32 = true, Float64 = true, Int32 = true, Int64 = true }
local function coerce(d: any, k: string, m: any, v: any): any
	local t = m.type
	local got = rbxTypeof(v)
	local where = `{d.class}.{k}`
	if m.enum then
		if got == "string" or got == "number" then
			local e = enumOf(m.enum)
			local item = if got == "string" then e:FromName(v) else e:FromValue(v)
			return item or error(`Invalid value "{v}" for enum {m.enum} ({where})`, 3)
		elseif got ~= "EnumItem" or enumName(v) ~= m.enum then
			error(`{where}: EnumItem of {m.enum} expected, got {got} {tostring(v)}`, 3)
		end
		return v
	elseif t == "Ref" then
		if v ~= nil and not isInst(v) then
			error(`{where}: Instance expected, got {got}`, 3)
		end
		return v
	elseif NUMERIC[t] then
		if got == "string" and tonumber(v) then
			v = tonumber(v)
		elseif got ~= "number" then
			error(`{where}: number expected, got {got}`, 3)
		end
		if not finite(v) then
			note(Emu.issues, d.w.name, `{where} of {fullName(d)} set to {v}`, debug.traceback())
			return v
		end
		return if t == "Int32" or t == "Int64" then (math.modf(v)) else v
	elseif t == "String" or t == "ContentId" then
		if got == "number" then
			return tostring(v)
		elseif got ~= "string" then
			error(`{where}: string expected, got {got}`, 3)
		elseif t == "ContentId" and string.find(v, "^rbxassetid") then
			note(Emu.issues, d.w.name, `{where} uses an uploaded asset {v}`)
		end
		return v
	elseif v == nil and (t == "PhysicalProperties" or t == "OptionalCFrame") then
		return v
	elseif WANT[t] and got ~= WANT[t] then
		error(`{where}: {WANT[t]} expected, got {got}`, 3)
	elseif got == "CFrame" and not finite(v.X + v.Y + v.Z + v.LookVector.X) or got == "Vector3" and not finite(v.X + v.Y + v.Z) then
		note(Emu.issues, d.w.name, `{where} of {fullName(d)} is not finite`, debug.traceback())
	end
	return v
end

local function getProp(d: any, k: string): any
	local v = d.props[k]
	if v ~= nil then
		return v
	end
	v = d.info.defaults[k]
	if v ~= nil then
		return v
	end
	local m = d.info.mem[k]
	if m and m.enum then
		return enumOf(m.enum):FromValue(0) or enumOf(m.enum):GetEnumItems()[1]
	end
	return m and FALLBACK[m.type]
end

local ALIAS = { CFrame = { "Position", "Orientation", "Rotation" }, Color = { "BrickColor" } } -- one change, several signals
local function changed(d: any, k: string)
	local s = d.sigs
	if next(s) then
		fire(s["p:" .. k])
		for _, other in ALIAS[k] or {} do
			fire(s["p:" .. other])
		end
		if s.Changed then
			fire(s.Changed, if d.info.isa.ValueBase then getProp(d, "Value") else k)
		end
	end
end
local function queueOp(d: any, op: any)
	table.insert(d.w.out, op)
end
local setProp: (d: any, k: string, v: any, quiet: boolean?) -> ()
-- The client owns its character's physics: what it does to those parts reaches the server.
local function ownerSync(d: any, k: string, v: any)
	if d.ownChar and k == "CFrame" and d.server.parent then
		d.ownAt = seq
		d.w.server.from = d.w
		setProp(d.server, k, v)
		d.w.server.from = nil
	end
end
-- Store a checked value, tell listeners, replicate.
function setProp(d: any, k: string, v: any, quiet: boolean?)
	local old = getProp(d, k)
	if old == v and d.props[k] ~= nil then
		return
	end
	d.props[k] = v
	if (k == "CFrame" or k == "Size") and d.live and d.info.isa.BasePart then
		d.w.gridDirty[d] = true
	end
	if old ~= v then
		changed(d, k)
	end
	if quiet then
		return
	elseif d.repl then
		queueOp(d, { "set", d, k, v, d.w.from })
	elseif d.server then
		ownerSync(d, k, v)
	end
end

InstMT.__index = function(inst, k)
	local d = rawget(inst, D)
	local m = d.info.mem[k]
	if m then
		if m.kind == "p" then
			return getProp(d, k)
		elseif m.kind == "m" then
			return m.fn
		elseif m.kind == "g" then
			return m.get(d)
		elseif k == "OnClientEvent" and not d.w.client or k == "OnServerEvent" and d.w.client then
			error(`{k} can only be used on the {if d.w.client then "server" else "client"}`, 2)
		end
		return signalOf(d, k)
	end
	for _, c in d.children do
		if c.name == k then
			return c.inst
		end
	end
	error(`{tostring(k)} is not a valid member of {d.class} "{fullName(d)}" (or tools/emulator.luau lacks it)`, 2)
end
InstMT.__newindex = function(inst, k, v)
	local d = rawget(inst, D)
	local m = d.info.mem[k]
	if not m then
		error(`{tostring(k)} is not a valid member of {d.class} "{fullName(d)}"`, 2)
	elseif m.kind == "m" or m.kind == "e" then
		error(`{k} of {d.class} cannot be assigned`, 2)
	elseif not m.write then
		error(`Unable to assign property {k} of {d.class}. Property is read only`, 2)
	end
	if m.type then
		v = coerce(d, k, m, v)
	end
	if m.set then
		m.set(d, v)
	else
		setProp(d, k, v)
	end
end
InstMT.__tostring = function(inst)
	return rawget(inst, D).name
end
InstMT.__len = function()
	error("attempt to get length of an Instance value", 2)
end
InstMT.__iter = function()
	error("attempt to iterate over an Instance value", 2)
end

local function eachDown(d: any, fn: (any) -> ())
	fn(d)
	for _, c in table.clone(d.children) do
		eachDown(c, fn)
	end
end
local function setTagged(d: any, tag: string, on: boolean)
	local w = d.w
	local set = w.tagged[tag]
	if not set then
		set = { list = {}, at = {} }
		w.tagged[tag] = set
	end
	if on == (set.at[d] == true) then
		return
	elseif on then
		table.insert(set.list, d)
		set.at[d] = true
	else
		set.at[d] = nil
		table.remove(set.list, table.find(set.list, d) :: number)
	end
	fire(w.tagSigs[(if on then "+" else "-") .. tag], d.inst)
end
local function setParent(d: any, parent: any)
	if parent == d.parent then
		return
	elseif d.locked then
		error(`The Parent property of {d.name} is locked, current parent: {d.parent and d.parent.name or "NULL"}, new parent {parent and parent.name or "NULL"}`, 3)
	end
	local up = parent
	while up do
		if up == d then
			error(`Attempt to set parent of {fullName(d)} to {fullName(parent)} would result in circular reference`, 3)
		end
		up = up.parent
	end
	if parent and parent.w ~= d.w then
		error("emulator bug: an instance crossed worlds", 3)
	end
	local old = d.parent
	local wasRepl = d.repl == true
	local a = old
	while a do
		local s = a.sigs.DescendantRemoving
		if s then
			eachDown(d, function(x)
				fire(s, x.inst)
			end)
		end
		a = a.parent
	end
	if old then
		table.remove(old.children, table.find(old.children, d) :: number)
	end
	d.parent = parent
	if parent then
		table.insert(parent.children, d)
	end
	local live = parent ~= nil and parent.live
	local repl = parent ~= nil and parent.repl == true
	if live ~= d.live or repl ~= wasRepl then
		local tagged = {}
		eachDown(d, function(x)
			x.live, x.repl = live, repl
			if x.info.isa.BasePart then
				x.w.gridDirty[x] = true
			end
			if next(x.tags) then
				table.insert(tagged, x)
			end
		end)
		for _, x in tagged do -- after the whole branch is in place, as listeners look around
			for tag in table.clone(x.tags) do
				setTagged(x, tag, live)
			end
		end
	end
	if old then
		fire(old.sigs.ChildRemoved, d.inst)
	end
	if parent then
		fire(parent.sigs.ChildAdded, d.inst)
		local waiting = parent.waiters and parent.waiters[d.name]
		if waiting then
			parent.waiters[d.name] = nil
			for _, co in waiting do
				resume(co, d.inst)
			end
		end
		a = parent
		while a do
			local s = a.sigs.DescendantAdded
			if s then
				eachDown(d, function(x)
					fire(s, x.inst)
				end)
			end
			a = a.parent
		end
	end
	eachDown(d, function(x)
		fire(x.sigs.AncestryChanged, d.inst, parent and parent.inst)
	end)
	changed(d, "Parent")
	if repl and not wasRepl then
		queueOp(d, { "add", d })
	elseif repl then
		queueOp(d, { "parent", d, parent })
	elseif wasRepl then
		queueOp(d, { "gone", d })
	end
end
local function destroy(d: any)
	if d.locked then
		return
	end
	fire(d.sigs.Destroying)
	setParent(d, nil)
	d.locked = true
	for _, c in table.clone(d.children) do
		destroy(c)
	end
	for _, s in d.sigs do
		for _, c in s._list do
			c.Connected = false
		end
		s._list = {}
	end
	d.w.touch[d] = nil
end
local function copyOf(d: any, w: any, map: { [any]: any }): any
	local c = make(w, d.class, d.name)
	c.props, c.attrs, c.tags = table.clone(d.props), table.clone(d.attrs), table.clone(d.tags)
	c.health, c.scale = d.health, d.scale
	map[d] = c
	return c
end
-- Point Instance-valued properties at the copies; `keep` leaves outside references alone.
local function fixRefs(c: any, map: { [any]: any }, keep: boolean)
	for k, v in c.props do
		if isInst(v) then
			local to = map[data(v)]
			if to then
				c.props[k] = to.inst
			elseif not keep then
				c.props[k] = nil
			end
		end
	end
end
local function clone(d: any): any
	local map = {}
	local function go(x: any): any
		local c = copyOf(x, d.w, map)
		for _, kid in x.children do
			if getProp(kid, "Archivable") ~= false then
				local k = go(kid)
				k.parent = c
				table.insert(c.children, k)
			end
		end
		return c
	end
	local out = go(d)
	for _, c in map do
		fixRefs(c, map, true)
	end
	return out
end

-- ================================================================ Instance API
local function find(d: any, test: (any) -> boolean, deep: boolean?): any
	for _, c in d.children do
		if test(c) then
			return c.inst
		end
	end
	if deep then
		for _, c in d.children do
			local got = find(c, test, true)
			if got then
				return got
			end
		end
	end
	return nil
end
local function ancestor(self: any, test: (any) -> boolean): any
	local p = data(self).parent
	while p and not test(p) do
		p = p.parent
	end
	return p and p.inst
end
local ATTR = { string = true, boolean = true, number = true, Vector3 = true, Vector2 = true, CFrame = true, Color3 = true, UDim = true, UDim2 = true, BrickColor = true, NumberRange = true, NumberSequence = true, ColorSequence = true, Rect = true, Font = true, EnumItem = true, ["nil"] = true }
local function setAttr(d: any, k: any, v: any)
	if type(k) ~= "string" or #k > 100 or string.find(k, "[^%w_%-%./]") then
		error(`Invalid attribute name {tostring(k)}`, 3)
	elseif not ATTR[rbxTypeof(v)] then
		error(`{rbxTypeof(v)} is not a supported attribute type ({k})`, 3)
	elseif d.attrs[k] == v then
		return
	end
	d.attrs[k] = v
	fire(d.sigs["a:" .. k])
	fire(d.sigs.AttributeChanged, k)
	if d.repl then
		queueOp(d, { "attr", d, k, v })
	end
end
local function setTag(d: any, tag: any, on: boolean)
	if type(tag) ~= "string" then
		error("tag must be a string", 3)
	elseif (d.tags[tag] == true) == on then
		return
	end
	d.tags[tag] = if on then true else nil
	if d.live then
		setTagged(d, tag, on)
	end
	if d.repl then
		queueOp(d, { "tag", d, tag, on })
	end
end
local function setName(d: any, v: string)
	if d.name == v then
		return
	end
	d.name = v
	changed(d, "Name")
	local waiting = d.parent and d.parent.waiters and d.parent.waiters[v]
	if waiting then
		d.parent.waiters[v] = nil
		for _, co in waiting do
			resume(co, d.inst)
		end
	end
	if d.repl then
		queueOp(d, { "name", d, v })
	end
end
class("Instance", {
	IsA = function(self, c)
		return data(self).info.isa[c] == true
	end,
	GetFullName = function(self)
		return fullName(data(self))
	end,
	GetChildren = function(self)
		local out = {}
		for i, c in data(self).children do
			out[i] = c.inst
		end
		return out
	end,
	GetDescendants = function(self)
		local out = {}
		for _, c in data(self).children do
			eachDown(c, function(x)
				table.insert(out, x.inst)
			end)
		end
		return out
	end,
	FindFirstChild = function(self, name, deep)
		if type(name) ~= "string" then
			error(`FindFirstChild: string expected, got {rbxTypeof(name)}`, 2)
		end
		return find(data(self), function(c)
			return c.name == name
		end, deep)
	end,
	FindFirstDescendant = function(self, name)
		return find(data(self), function(c)
			return c.name == name
		end, true)
	end,
	FindFirstChildOfClass = function(self, name)
		return find(data(self), function(c)
			return c.class == name
		end)
	end,
	FindFirstChildWhichIsA = function(self, name, deep)
		return find(data(self), function(c)
			return c.info.isa[name] == true
		end, deep)
	end,
	FindFirstAncestor = function(self, name)
		return ancestor(self, function(p)
			return p.name == name
		end)
	end,
	FindFirstAncestorOfClass = function(self, name)
		return ancestor(self, function(p)
			return p.class == name
		end)
	end,
	FindFirstAncestorWhichIsA = function(self, name)
		return ancestor(self, function(p)
			return p.info.isa[name] == true
		end)
	end,
	WaitForChild = function(self, name, timeout)
		local d = data(self)
		local got = find(d, function(c)
			return c.name == name
		end)
		if got then
			return got
		end
		local co = coroutine.running()
		d.waiters = d.waiters or {}
		d.waiters[name] = d.waiters[name] or {}
		table.insert(d.waiters[name], co)
		push(now + (timeout or 5), function()
			local list = d.waiters[name]
			local i = list and table.find(list, co)
			if i and timeout then
				table.remove(list, i)
				resume(co, nil)
			elseif i and not d.w.dead then
				note(Emu.issues, d.w.name, `Infinite yield possible on '{fullName(d)}:WaitForChild("{name}")'`)
			end
		end)
		return coroutine.yield()
	end,
	IsDescendantOf = function(self, other)
		return ancestor(self, function(p)
			return p.inst == other
		end) ~= nil
	end,
	IsAncestorOf = function(self, other)
		return ancestor(other, function(p)
			return p.inst == self
		end) ~= nil
	end,
	Destroy = function(self)
		destroy(data(self))
	end,
	ClearAllChildren = function(self)
		for _, c in table.clone(data(self).children) do
			destroy(c)
		end
	end,
	Clone = function(self)
		return if getProp(data(self), "Archivable") == false then nil else clone(data(self)).inst
	end,
	GetAttribute = function(self, k)
		return data(self).attrs[k]
	end,
	SetAttribute = function(self, k, v)
		setAttr(data(self), k, v)
	end,
	GetAttributes = function(self)
		return table.clone(data(self).attrs)
	end,
	GetAttributeChangedSignal = function(self, k)
		return signalOf(data(self), "a:" .. k)
	end,
	GetPropertyChangedSignal = function(self, k)
		local d = data(self)
		local m = d.info.mem[k]
		if not m or m.kind == "m" or m.kind == "e" then
			error(`{tostring(k)} is not a valid property name of {d.class}.`, 2)
		end
		return signalOf(d, "p:" .. k)
	end,
	AddTag = function(self, tag)
		setTag(data(self), tag, true)
	end,
	RemoveTag = function(self, tag)
		setTag(data(self), tag, false)
	end,
	HasTag = function(self, tag)
		return data(self).tags[tag] == true
	end,
	GetTags = function(self)
		local out = {}
		for tag in data(self).tags do
			table.insert(out, tag)
		end
		return out
	end,
}, {
	Name = function(d)
		return d.name
	end,
	ClassName = function(d)
		return d.class
	end,
	Parent = function(d)
		return d.parent and d.parent.inst
	end,
}, {
	Name = setName,
	Parent = function(d, v)
		setParent(d, v and data(v))
	end,
})

-- ================================================================ parts, models, camera
local function cfOf(d: any): any
	return getProp(d, "CFrame")
end
local function sizeOf(d: any): any
	return getProp(d, "Size")
end
local function degrees(d: any): any
	local x, y, z = cfOf(d):ToOrientation()
	return Vector3.new(math.deg(x), math.deg(y), math.deg(z))
end
local function massOf(d: any): number
	local s = sizeOf(d)
	return s.X * s.Y * s.Z * 0.7
end
-- A character's limbs follow its root, as its joints would make them.
local function setCF(d: any, cf: any)
	local old = cfOf(d)
	setProp(d, "CFrame", cf)
	if d.isRoot and d.parent then
		local delta = cf * old:Inverse()
		for _, c in d.parent.children do
			if c ~= d and c.info.isa.BasePart then
				setProp(c, "CFrame", delta * cfOf(c))
			end
		end
	end
end
local function turn(d: any, v: any)
	setCF(d, CFrame.new(cfOf(d).Position) * CFrame.fromOrientation(math.rad(v.X), math.rad(v.Y), math.rad(v.Z)))
end
local function partsIn(d: any): { any }
	local out = {}
	eachDown(d, function(x)
		if x.info.isa.BasePart then
			table.insert(out, x)
		end
	end)
	return out
end
local function bounds(parts: { any }): (any, any)
	local x0, y0, z0, x1, y1, z1 = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, p in parts do
		local s = sizeOf(p)
		local hx, hy, hz = s.X / 2, s.Y / 2, s.Z / 2
		local x, y, z, a, b, c, e, f, g, i, j, k = cfOf(p):GetComponents()
		local ex = math.abs(a) * hx + math.abs(b) * hy + math.abs(c) * hz
		local ey = math.abs(e) * hx + math.abs(f) * hy + math.abs(g) * hz
		local ez = math.abs(i) * hx + math.abs(j) * hy + math.abs(k) * hz
		x0, y0, z0 = math.min(x0, x - ex), math.min(y0, y - ey), math.min(z0, z - ez)
		x1, y1, z1 = math.max(x1, x + ex), math.max(y1, y + ey), math.max(z1, z + ez)
	end
	return Vector3.new(x0, y0, z0), Vector3.new(x1, y1, z1)
end
local function pivotOf(d: any): any
	if d.info.isa.BasePart then
		return cfOf(d) * getProp(d, "PivotOffset")
	end
	local pp = d.info.isa.Model and getProp(d, "PrimaryPart")
	if pp then
		return pivotOf(data(pp))
	elseif d.props.WorldPivot then
		return d.props.WorldPivot
	end
	local parts = partsIn(d)
	if #parts == 0 then
		return CF0
	end
	local lo, hi = bounds(parts)
	return CFrame.new((lo + hi) / 2)
end
class("PVInstance", {
	GetPivot = function(self)
		return pivotOf(data(self))
	end,
	PivotTo = function(self, cf)
		local d = data(self)
		if rbxTypeof(cf) ~= "CFrame" then
			error(`PivotTo: CFrame expected, got {rbxTypeof(cf)}`, 2)
		elseif d.info.isa.BasePart then
			setCF(d, cf * getProp(d, "PivotOffset"):Inverse())
			return
		end
		local delta = cf * pivotOf(d):Inverse()
		for _, p in partsIn(d) do
			setProp(p, "CFrame", delta * cfOf(p))
		end
		if not getProp(d, "PrimaryPart") then
			d.props.WorldPivot = cf
		end
	end,
})
class("BasePart", {
	GetMass = function(self)
		return massOf(data(self))
	end,
	ApplyImpulse = nop, ApplyAngularImpulse = nop,
	SetNetworkOwner = function(self)
		if self.Anchored then
			error("Network Ownership API cannot be called on Anchored parts or parts welded to Anchored parts.", 2)
		elseif data(self).w.client then
			error("Network Ownership API can only be called from the Server", 2)
		end
	end,
	GetTouchingParts = function()
		return {}
	end,
	GetConnectedParts = function(self)
		return { self }
	end,
}, {
	Position = function(d)
		return cfOf(d).Position
	end,
	Orientation = degrees,
	Rotation = degrees,
	BrickColor = function(d)
		return roblox.BrickColor.new(getProp(d, "Color"))
	end,
	Mass = massOf,
	AssemblyMass = massOf,
	AssemblyRootPart = function(d)
		return d.inst
	end,
	ExtentsSize = sizeOf,
	ExtentsCFrame = cfOf,
}, {
	CFrame = setCF,
	Position = function(d, v)
		setCF(d, cfOf(d).Rotation + v)
	end,
	Orientation = turn,
	Rotation = turn,
	BrickColor = function(d, v)
		setProp(d, "Color", v.Color)
	end,
	Size = function(d, v)
		setProp(d, "Size", Vector3.new(math.clamp(v.X, 0.001, 2048), math.clamp(v.Y, 0.001, 2048), math.clamp(v.Z, 0.001, 2048)))
	end,
})
class("Model", {
	GetExtentsSize = function(self)
		local parts = partsIn(data(self))
		if #parts == 0 then
			return V0
		end
		local lo, hi = bounds(parts)
		return hi - lo
	end,
	GetBoundingBox = function(self)
		local parts = partsIn(data(self))
		if #parts == 0 then
			return CF0, V0
		end
		local lo, hi = bounds(parts)
		return CFrame.new((lo + hi) / 2), hi - lo
	end,
	MoveTo = function(self, v)
		self:PivotTo(self:GetPivot().Rotation + v)
	end,
	TranslateBy = function(self, v)
		self:PivotTo(self:GetPivot() + v)
	end,
	SetPrimaryPartCFrame = function(self, cf)
		self:PivotTo(cf)
	end,
	GetPrimaryPartCFrame = function(self)
		return self:GetPivot()
	end,
	GetScale = function(self)
		return data(self).scale or 1
	end,
	ScaleTo = function(self, s)
		local d = data(self)
		local k = s / (d.scale or 1)
		local pivot = pivotOf(d)
		for _, p in partsIn(d) do
			local rel = pivot:ToObjectSpace(cfOf(p))
			setProp(p, "Size", sizeOf(p) * k)
			setProp(p, "CFrame", pivot * (rel.Rotation + rel.Position * k))
		end
		d.scale = s
	end,
}, { WorldPivot = pivotOf }, {
	WorldPivot = function(d, v)
		d.props.WorldPivot = v
	end,
})
class("Attachment", nil, {
	WorldCFrame = function(d)
		local cf = cfOf(d)
		return if d.parent and d.parent.info.isa.BasePart then cfOf(d.parent) * cf else cf
	end,
	WorldPosition = function(d)
		return d.inst.WorldCFrame.Position
	end,
	Position = function(d)
		return cfOf(d).Position
	end,
}, {
	Position = function(d, v)
		setProp(d, "CFrame", cfOf(d).Rotation + v)
	end,
	WorldPosition = function(d, v)
		setProp(d, "CFrame", CFrame.new(if d.parent then cfOf(d.parent):PointToObjectSpace(v) else v))
	end,
	WorldCFrame = function(d, v)
		setProp(d, "CFrame", if d.parent then cfOf(d.parent):ToObjectSpace(v) else v)
	end,
})
class("Terrain", { FillBlock = nop, FillBall = nop, FillCylinder = nop, FillRegion = nop, FillWedge = nop, Clear = nop, SetMaterialColor = nop, WriteVoxels = nop, ReplaceMaterial = nop })
local function focal(d: any): number
	return Emu.viewport[2] / 2 / math.tan(math.rad(getProp(d, "FieldOfView")) / 2)
end
local function project(self: any, p: any): (any, boolean)
	local d = data(self)
	local rel = cfOf(d):PointToObjectSpace(p)
	local w, h, f, depth = Emu.viewport[1], Emu.viewport[2], focal(d), -rel.Z
	local x, y = w / 2 + rel.X * f / math.max(depth, 1e-3), h / 2 - rel.Y * f / math.max(depth, 1e-3)
	return Vector3.new(x, y, depth), depth > 0 and x >= 0 and x <= w and y >= 0 and y <= h
end
local function viewRay(self: any, x: number, y: number): any
	local d = data(self)
	return roblox.Ray.new(cfOf(d).Position, cfOf(d):VectorToWorldSpace(Vector3.new(x - Emu.viewport[1] / 2, Emu.viewport[2] / 2 - y, -focal(d)).Unit))
end
class("Camera", {
	WorldToViewportPoint = project, WorldToScreenPoint = project, ViewportPointToRay = viewRay, ScreenPointToRay = viewRay,
	GetPartsObscuringTarget = function()
		return {}
	end,
}, {
	ViewportSize = function()
		return Vector2.new(Emu.viewport[1], Emu.viewport[2])
	end,
})

-- ================================================================ spatial queries on a grid
local CELL = 32
local function gridUpdate(w: any)
	for d in w.gridDirty do
		for _, cell in w.gridAt[d] or {} do
			cell[d] = nil
		end
		w.gridAt[d] = nil
		if d.live then
			local lo, hi = bounds({ d })
			if finite(lo.X + hi.X + lo.Z + hi.Z) then
				local list = {}
				local x0, x1, z0, z1 = lo.X // CELL, hi.X // CELL, lo.Z // CELL, hi.Z // CELL
				if (x1 - x0 + 1) * (z1 - z0 + 1) > 400 then
					w.gridBig[d] = true
					list[1] = w.gridBig
				else
					for x = x0, x1 do
						for z = z0, z1 do
							local key = x * 1e5 + z
							local cell = w.grid[key]
							if not cell then
								cell = {}
								w.grid[key] = cell
							end
							cell[d] = true
							table.insert(list, cell)
						end
					end
				end
				w.gridAt[d] = list
			end
		end
	end
	table.clear(w.gridDirty)
end
local function near(w: any, x0: number, x1: number, z0: number, z1: number): { [any]: boolean }
	gridUpdate(w)
	local out = table.clone(w.gridBig)
	for x = x0 // CELL, x1 // CELL do
		for z = z0 // CELL, z1 // CELL do
			for d in w.grid[x * 1e5 + z] or {} do
				out[d] = true
			end
		end
	end
	return out
end
local function filterFn(params: any): (any) -> boolean
	if not params then
		return yes
	end
	local roots, include = {}, params.FilterType == Enums.RaycastFilterType.Include
	for _, i in params.FilterDescendantsInstances do
		roots[data(i)] = true
	end
	return function(d)
		if params.RespectCanCollide and not getProp(d, "CanCollide") then
			return false
		end
		local p = d
		while p do
			if roots[p] then
				return include
			end
			p = p.parent
		end
		return not include
	end
end
local AXES = { "X", "Y", "Z" }
local function raycast(w: any, from: any, dir: any, ok: (any) -> boolean): any
	local to = from + dir
	local best, hit, normal = 1, nil, nil
	for d in near(w, math.min(from.X, to.X), math.max(from.X, to.X), math.min(from.Z, to.Z), math.max(from.Z, to.Z)) do
		if getProp(d, "CanQuery") ~= false and ok(d) then
			local cf, s = cfOf(d), sizeOf(d)
			local o, v = cf:PointToObjectSpace(from), cf:VectorToObjectSpace(dir)
			local t0, t1, axis, sign = -math.huge, math.huge, "Y", 1
			for _, a in AXES do
				local oo, vv, hh = o[a], v[a], s[a] / 2
				if math.abs(vv) < 1e-9 then
					if math.abs(oo) > hh then
						t0 = math.huge
					end
				else
					local a0, a1 = (-hh - oo) / vv, (hh - oo) / vv
					if math.min(a0, a1) > t0 then
						t0, axis, sign = math.min(a0, a1), a, if vv > 0 then -1 else 1
					end
					t1 = math.min(t1, math.max(a0, a1))
				end
			end
			if t0 >= 0 and t0 <= t1 and t0 < best then -- as in Roblox, a ray starting inside a part misses it
				best, hit = t0, d
				normal = cf:VectorToWorldSpace(Vector3.new(if axis == "X" then sign else 0, if axis == "Y" then sign else 0, if axis == "Z" then sign else 0))
			end
		end
	end
	return hit and { Instance = hit.inst, Position = from + dir * best, Normal = normal, Distance = dir.Magnitude * best, Material = getProp(hit, "Material") }
end
local function overlap(w: any, at: any, r: number, ok: (any) -> boolean): { any }
	local out = {}
	for d in near(w, at.X - r, at.X + r, at.Z - r, at.Z + r) do
		if ok(d) then
			local rel, s = cfOf(d):PointToObjectSpace(at), sizeOf(d)
			local x, y, z = math.max(0, math.abs(rel.X) - s.X / 2), math.max(0, math.abs(rel.Y) - s.Y / 2), math.max(0, math.abs(rel.Z) - s.Z / 2)
			if x * x + y * y + z * z <= r * r then
				table.insert(out, d.inst)
			end
		end
	end
	return out
end
class("WorldRoot", {
	Raycast = function(self, from, dir, params)
		return raycast(data(self).w, from, dir, filterFn(params))
	end,
	Blockcast = function(self, cf, _, dir, params)
		return raycast(data(self).w, cf.Position, dir, filterFn(params))
	end,
	Spherecast = function(self, from, _, dir, params)
		return raycast(data(self).w, from, dir, filterFn(params))
	end,
	GetPartBoundsInBox = function(self, cf, size, params)
		return overlap(data(self).w, cf.Position, size.Magnitude / 2, filterFn(params))
	end,
	GetPartBoundsInRadius = function(self, p, r, params)
		return overlap(data(self).w, p, r, filterFn(params))
	end,
	GetPartsInPart = function(self, part, params)
		return overlap(data(self).w, part.Position, part.Size.Magnitude / 2, filterFn(params))
	end,
	BulkMoveTo = function(_, parts, cfs)
		for i, p in parts do
			p.CFrame = cfs[i]
		end
	end,
})
class("Workspace", {
	GetServerTimeNow = function()
		return Emu.epoch + now
	end,
}, {
	DistributedGameTime = function()
		return now
	end,
	Terrain = function(d)
		return find(d, function(c)
			return c.class == "Terrain"
		end)
	end,
})

-- ================================================================ interface geometry: UIScale but no layouts, good enough for scripts that read it
local function ownScale(d: any): number
	for _, c in d.children do
		if c.class == "UIScale" then
			return getProp(c, "Scale")
		end
	end
	return 1
end
local function scaleAbove(d: any): number
	local k, p = 1, d.parent
	while p and p.info.isa.GuiBase2d do
		k *= ownScale(p)
		p = p.parent
	end
	return k
end
local function absSize(d: any): any
	if d.info.isa.GuiObject then
		local p = if d.parent and d.parent.info.isa.GuiBase2d then absSize(d.parent) else Vector2.new()
		local s = sizeOf(d)
		local up, own = scaleAbove(d), ownScale(d)
		return Vector2.new((p.X * s.X.Scale + s.X.Offset * up) * own, (p.Y * s.Y.Scale + s.Y.Offset * up) * own)
	elseif d.class == "ScreenGui" then
		return Vector2.new(Emu.viewport[1], Emu.viewport[2] - (if getProp(d, "IgnoreGuiInset") then 0 else 58))
	elseif d.class == "SurfaceGui" then
		local on = getProp(d, "Adornee") or (d.parent and d.parent.info.isa.BasePart and d.parent.inst)
		if on and getProp(d, "SizingMode") == Enums.SurfaceGuiSizingMode.PixelsPerStud then
			local s, face, k = on.Size, getProp(d, "Face").Name, getProp(d, "PixelsPerStud")
			return Vector2.new((if face == "Left" or face == "Right" then s.Z else s.X) * k, (if face == "Top" or face == "Bottom" then s.Z else s.Y) * k)
		end
		return getProp(d, "CanvasSize")
	elseif d.class == "BillboardGui" then
		local s = sizeOf(d)
		return Vector2.new(s.X.Scale * 20 + s.X.Offset, s.Y.Scale * 20 + s.Y.Offset)
	end
	return Vector2.new(Emu.viewport[1], Emu.viewport[2])
end
local function absPos(d: any): any
	if not d.info.isa.GuiObject then
		return Vector2.new(0, 0)
	end
	local up = d.parent and d.parent.info.isa.GuiBase2d
	local p, o = if up then absSize(d.parent) else Vector2.new(), if up then absPos(d.parent) else Vector2.new()
	local at, a, s = getProp(d, "Position"), getProp(d, "AnchorPoint"), absSize(d)
	local k = scaleAbove(d)
	return Vector2.new(o.X + p.X * at.X.Scale + at.X.Offset * k - s.X * a.X, o.Y + p.Y * at.Y.Scale + at.Y.Offset * k - s.Y * a.Y)
end
class("GuiBase2d", nil, { AbsoluteSize = absSize, AbsolutePosition = absPos, AbsoluteRotation = function()
	return 0
end })
class("GuiObject", {
	TweenPosition = function(self, to)
		self.Position = to
	end,
	TweenSize = function(self, to)
		self.Size = to
	end,
}, { Transparency = function(d)
	return getProp(d, "BackgroundTransparency")
end }, { Transparency = function(d, v)
	setProp(d, "BackgroundTransparency", v)
end })
for _, c in { "TextLabel", "TextButton", "TextBox" } do
	class(c, nil, {
		TextBounds = function(d)
			local n = getProp(d, "TextSize")
			return Vector2.new(#getProp(d, "Text") * n * 0.5, n)
		end,
		TextFits = yes,
		ContentText = function(d)
			return getProp(d, "Text")
		end,
	})
end
class("TextBox", {
	CaptureFocus = function(self)
		fire(data(self).sigs.Focused)
	end,
	ReleaseFocus = function(self, enter)
		fire(data(self).sigs.FocusLost, enter == true, nil)
	end,
	IsFocused = no,
})
class("ScrollingFrame", nil, { AbsoluteCanvasSize = absSize, AbsoluteWindowSize = absSize })
class("UIGridStyleLayout", { ApplyLayout = nop }, {
	AbsoluteContentSize = function(d)
		local w, h, vertical = 0, 0, getProp(d, "FillDirection").Name == "Vertical"
		for _, c in d.parent and d.parent.children or {} do
			if c.info.isa.GuiObject and getProp(c, "Visible") then
				local s = absSize(c)
				if vertical then
					w, h = math.max(w, s.X), h + s.Y
				else
					w, h = w + s.X, math.max(h, s.Y)
				end
			end
		end
		return Vector2.new(w, h)
	end,
})
class("BasePlayerGui", { GetGuiObjectsAtPosition = function()
	return {}
end })

-- ================================================================ remotes
-- What arrives on the other side. Errors on what Roblox drops or refuses, so nobody relies on it.
local function encode(v: any, path: string, seen: { [any]: boolean }, map: (any) -> any): (any, number)
	local t = rbxTypeof(v)
	if t == "nil" or t == "boolean" then
		return v, 1
	elseif t == "number" then
		return v, 9
	elseif t == "string" then
		return v, #v + 2
	elseif t == "Instance" then
		local to = map(data(v))
		if not to then
			error(`{path}: {fullName(data(v))} does not exist on the other side`, 0)
		end
		return to.inst, 8
	elseif t == "table" then
		if seen[v] then
			error(`{path}: tables cannot be cyclic`, 0)
		elseif getmetatable(v) then
			error(`{path}: metatables are lost in transit`, 0)
		end
		seen[v] = true
		local out, size, n, strings = {}, 2, 0, false
		for k in v do
			if type(k) == "number" then
				n += 1
			elseif type(k) == "string" then
				strings = true
			else
				error(`{path} has a {rbxTypeof(k)} key`, 0)
			end
		end
		if n > 0 and strings then
			error(`{path} mixes number and string keys; one kind is lost in transit`, 0)
		end
		for i = 1, n do
			if v[i] == nil then
				error(`{path} is an array with holes; Roblox does not keep such keys in transit`, 0)
			end
		end
		for k, x in v do
			local s
			out[k], s = encode(x, `{path}.{tostring(k)}`, seen, map)
			size += s + (if type(k) == "string" then #k + 2 else 0)
		end
		seen[v] = nil
		return out, size
	elseif t == "function" or t == "thread" or t == "RBXScriptSignal" or t == "RBXScriptConnection" then
		error(`{path}: a {t} cannot be sent through a remote`, 0)
	end
	return v, 16
end
-- After a complaint, deliver roughly what Roblox would: an array up to its first gap, string keys otherwise.
local function salvage(t: any, depth: number): any
	if type(t) ~= "table" then
		return if type(t) == "function" or type(t) == "thread" then nil else t
	elseif depth > 8 then
		return nil
	end
	local c = {}
	if t[1] ~= nil then
		for k, x in ipairs(t) do
			c[k] = salvage(x, depth + 1)
		end
	else
		for k, x in t do
			c[tostring(k)] = salvage(x, depth + 1)
		end
	end
	return c
end
local function send(d: any, to: any, map: (any) -> any, ...: any): any
	local args = table.pack(...)
	local out, size: number = { n = args.n } :: any, 0
	for i = 1, args.n do
		local ok, v, s = pcall(encode, args[i], `argument {i}`, {}, map)
		if ok then
			out[i] = v
			size += s
		else
			note(Emu.issues, d.w.name, `{d.name}({tostring(args[1])}): {v}`, debug.traceback())
			out[i] = if isInst(args[i]) then nil else salvage(args[i], 0)
		end
	end
	local key = `{d.name}.{tostring(args[1])}`
	local stat = to.net[key] or { n = 0, bytes = 0, max = 0 }
	to.net[key] = stat
	stat.n += 1
	stat.bytes += size
	stat.max = math.max(stat.max, size)
	return out
end
local remote: Fns = {
	FireServer = function(self, ...)
		local d = data(self)
		local w = d.w
		if not w.client then
			error("FireServer can only be called from the client", 2)
		elseif not d.server then
			error(`{fullName(d)} exists only on this client`, 2)
		end
		local args = send(d, w.sent, function(x)
			return x.server
		end, ...)
		push(now + Emu.netDelay, function()
			if not w.server.dead and w.playerS.parent then
				fire(signalOf(d.server, "OnServerEvent"), w.playerS.inst, table.unpack(args, 1, args.n))
			end
		end)
	end,
	FireClient = function(self, player, ...)
		local d = data(self)
		if d.w.client then
			error("FireClient can only be called from the server", 2)
		elseif not isInst(player) or data(player).class ~= "Player" then
			error("FireClient: player argument must be a Player object", 2)
		end
		for _, c in d.w.clients do
			if c.playerS.inst == player then
				queueOp(d, { "remote", d, send(d, c, function(x)
					return c.map[x]
				end, ...), c })
			end
		end
	end,
	FireAllClients = function(self, ...)
		for _, c in data(self).w.clients do
			self:FireClient(c.playerS.inst, ...)
		end
	end,
}
class("RemoteEvent", remote)
class("UnreliableRemoteEvent", remote)
class("BindableEvent", { Fire = function(self, ...)
	fire(data(self).sigs.Event, ...)
end })
class("BindableFunction", { Invoke = function(self, ...)
	return data(self).onInvoke(...)
end }, nil, { OnInvoke = function(d, fn)
	d.onInvoke = fn
end })
class("RemoteFunction", {
	InvokeServer = function(self, ...)
		local d = data(self)
		waitFor(Emu.netDelay)
		while not d.server.onServer do
			waitFor(0.1)
		end
		local out = table.pack(d.server.onServer(d.w.playerS.inst, ...))
		waitFor(Emu.netDelay)
		return table.unpack(out, 1, out.n)
	end,
}, nil, {
	OnServerInvoke = function(d, fn)
		d.onServer = fn
	end,
})

-- ================================================================ replication and streaming
local REPLICATED = { "Workspace", "ReplicatedStorage", "ReplicatedFirst", "Lighting", "Players", "StarterGui", "StarterPack", "StarterPlayer", "Teams", "SoundService", "TextChatService" }
local BUCKET = 64
-- Which slice of the canal a part streams with; nil for everything that is always there.
local function streamKey(d: any): number?
	if not d.info.isa.BasePart or d.class == "Terrain" then
		return nil
	end
	local p = d.parent
	while p do
		if p.info.isa.BasePart or p.isChar then
			return nil
		elseif p.class == "Workspace" then
			return cfOf(d).Z // BUCKET
		end
		p = p.parent
	end
	return nil
end
local function mirror(c: any, top: any)
	local made = {}
	local function go(x: any)
		local up = c.map[x.parent]
		if not up or not x.repl then
			return
		end
		local key = streamKey(x)
		if key then
			local set = c.server.buckets[key]
			if not set then
				set = {}
				c.server.buckets[key] = set
			end
			set[x] = true
			if c.streams and (key < c.lo or key > c.hi) then
				return
			end
		end
		if not c.map[x] then
			local m = copyOf(x, c, c.map)
			m.server, m.isChar, m.isRoot = x, x.isChar, x.isRoot
			m.ownChar = up.ownChar or x.isChar == c.playerS
			table.insert(made, { m, up })
		end
		for _, kid in x.children do
			go(kid)
		end
	end
	go(top)
	local tops = {}
	for _, pair in made do
		local m, up = pair[1], pair[2]
		fixRefs(m, c.map, false)
		if up.live then
			table.insert(tops, pair)
		else -- attach inside the copy first, so that it arrives whole
			m.parent = up
			table.insert(up.children, m)
		end
	end
	for _, pair in tops do
		setParent(pair[1], pair[2])
	end
end
local function unmirror(c: any, d: any, forGood: boolean)
	local m = c.map[d]
	if m then
		eachDown(d, function(x)
			c.map[x] = nil
		end)
		if forGood then
			destroy(m)
		elseif not m.locked then
			setParent(m, nil)
		end
	end
end
local function applyOp(c: any, op: any)
	local kind, d = op[1], op[2]
	local m = c.map[d]
	if kind == "add" then
		if d.repl then
			mirror(c, d)
		end
	elseif kind == "gone" then
		unmirror(c, d, d.locked == true)
	elseif kind == "remote" then
		if op[4] == c and m then
			fire(signalOf(m, "OnClientEvent"), table.unpack(op[3], 1, op[3].n))
		end
	elseif not m or m.locked then
		return
	elseif kind == "set" then
		local k, v = op[3], op[4]
		if op[5] == c then
			return -- this client sent it
		elseif isInst(v) then
			local to = c.map[data(v)]
			v = to and to.inst
		end
		local old = m.props[k]
		if v == nil then
			m.props[k] = nil
			changed(m, k)
		else
			setProp(m, k, v, true)
		end
		if d.class == "Player" and k == "Character" and v and old ~= v then
			fire(m.sigs.CharacterAdded, v)
		end
	elseif kind == "attr" then
		setAttr(m, op[3], op[4])
	elseif kind == "tag" then
		setTag(m, op[3], op[4])
	elseif kind == "name" then
		setName(m, op[3])
	elseif kind == "parent" then
		local up = c.map[op[3]]
		if up then
			setParent(m, up)
		else
			unmirror(c, d, false)
		end
	end
end
local function flush(w: any)
	local out = w.out
	w.out = {}
	for _, op in out do
		if op[1] == "gone" then
			for _, set in w.buckets do
				eachDown(op[2], function(x)
					set[x] = nil
				end)
			end
		end
		for _, c in table.clone(w.clients) do
			if not c.dead then
				applyOp(c, op)
			end
		end
	end
end
local function stream(c: any)
	local char = c.streams and getProp(c.playerS, "Character")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local z = root.Position.Z
	local lo, hi, lo0, hi0 = (z - c.radius) // BUCKET, (z + c.radius) // BUCKET, c.lo, c.hi
	if lo == lo0 and hi == hi0 then
		return
	end
	c.lo, c.hi = lo, hi
	for key = lo0, hi0 do
		if key < lo or key > hi then
			for d in c.server.buckets[key] or {} do
				unmirror(c, d, false)
			end
		end
	end
	for key = lo, hi do
		if key < lo0 or key > hi0 then
			for d in table.clone(c.server.buckets[key] or {}) do
				mirror(c, d)
			end
		end
	end
end

-- ================================================================ services
local function service(w: any, name: any): any
	local d = w.services[name]
	if not d then
		local info = type(name) == "string" and infoOf(name)
		if not info or not info.service then
			error(`'{tostring(name)}' is not a valid Service name`, 3)
		end
		d = make(w, name)
		w.services[name] = d
		setParent(d, w.root)
		if not w.client and table.find(REPLICATED, name) then
			d.repl = true
		end
	end
	return d
end
local function getService(self: any, name: string): any
	return service(data(self).w, name).inst
end
class("ServiceProvider", { GetService = getService, FindService = getService })
class("DataModel", {
	GetService = getService, FindService = getService, IsLoaded = yes,
	BindToClose = function(self, fn)
		table.insert(data(self).w.closers, fn)
	end,
}, {
	Workspace = function(d)
		return service(d.w, "Workspace").inst
	end,
	JobId = function(d)
		return d.w.jobId
	end,
	PlaceId = function()
		return 1
	end,
})
class("RunService", {
	IsServer = function(self)
		return not data(self).w.client
	end,
	IsClient = function(self)
		return data(self).w.client
	end,
	IsStudio = function()
		return Emu.studio
	end,
	IsRunning = yes, IsEdit = no, IsRunMode = no,
	BindToRenderStep = function(self, name, priority, fn)
		local w = data(self).w
		if not w.client then
			error("RunService:BindToRenderStep can only be called from the client", 2)
		end
		table.insert(w.renderSteps, { name = name, p = priority, fn = fn })
		table.sort(w.renderSteps, function(a, b)
			return a.p < b.p
		end)
	end,
	UnbindFromRenderStep = function(self, name)
		local w = data(self).w
		for i = #w.renderSteps, 1, -1 do
			if w.renderSteps[i].name == name then
				table.remove(w.renderSteps, i)
			end
		end
	end,
}, {
	RenderStepped = function(d)
		if not d.w.client then
			error("RenderStepped event can only be used from local scripts", 3)
		end
		return signalOf(d, "RenderStepped")
	end,
})
local function tagSig(sign: string): any
	return function(self, tag)
		local w = data(self).w
		w.tagSigs[sign .. tag] = w.tagSigs[sign .. tag] or newSignal(w, sign .. tag)
		return w.tagSigs[sign .. tag]
	end
end
class("CollectionService", {
	GetTagged = function(self, tag)
		local set = data(self).w.tagged[tag]
		local out = {}
		for i, d in set and set.list or {} do
			out[i] = d.inst
		end
		return out
	end,
	AddTag = function(_, i, tag)
		setTag(data(i), tag, true)
	end,
	RemoveTag = function(_, i, tag)
		setTag(data(i), tag, false)
	end,
	HasTag = function(_, i, tag)
		return data(i).tags[tag] == true
	end,
	GetTags = function(_, i)
		return i:GetTags()
	end,
	GetInstanceAddedSignal = tagSig("+"),
	GetInstanceRemovedSignal = tagSig("-"),
})
class("Debris", { AddItem = function(_, item, t)
	push(now + (t or 10), function()
		destroy(data(item))
	end)
end })
class("HttpService", {
	JSONEncode = function(_, v)
		return serde.encode("json", v)
	end,
	JSONDecode = function(_, s)
		return serde.decode("json", s)
	end,
	GenerateGUID = function(_, wrap)
		seq += 1
		local g = string.format("00000000-0000-4000-8000-%012d", seq)
		return if wrap == false then g else "{" .. g .. "}"
	end,
})
class("ContentProvider", { PreloadAsync = function()
	waitFor(0.1)
end })
class("Sound", {
	Play = function(self)
		local d = data(self)
		local id = getProp(d, "SoundId")
		setProp(d, "Playing", true)
		fire(d.sigs.Played, id)
		d.w.sounds[id] = (d.w.sounds[id] or 0) + 1
		if not getProp(d, "Looped") then
			push(now + 1, function()
				if not d.locked and getProp(d, "Playing") then
					setProp(d, "Playing", false)
					fire(d.sigs.Ended, id)
				end
			end)
		end
	end,
	Stop = function(self)
		setProp(data(self), "Playing", false)
		fire(data(self).sigs.Stopped)
	end,
	Pause = function(self)
		setProp(data(self), "Playing", false)
	end,
	Resume = function(self)
		setProp(data(self), "Playing", true)
	end,
}, {
	IsLoaded = yes,
	IsPlaying = function(d)
		return getProp(d, "Playing")
	end,
	TimeLength = function()
		return 1
	end,
})
class("SoundService", { PlayLocalSound = function(_, s)
	s:Play()
end })
class("ParticleEmitter", { Emit = nop, Clear = nop })
class("Trail", { Clear = nop })
class("Lighting", {
	GetMinutesAfterMidnight = function(self)
		return self.ClockTime * 60
	end,
	SetMinutesAfterMidnight = function(self, m)
		self.ClockTime = m / 60 % 24
	end,
})
class("StarterGui", { SetCore = nop, SetCoreGuiEnabled = nop, GetCoreGuiEnabled = yes })
class("GuiService", {
	GetGuiInset = function()
		return Vector2.new(0, 58), Vector2.new(0, 0)
	end,
	IsTenFootInterface = no,
	Select = nop,
}, {
	TopbarInset = function()
		return roblox.Rect.new(170, 0, Emu.viewport[1], 58)
	end,
	MenuIsOpen = no,
})
class("UserInputService", {
	IsKeyDown = function(self, key)
		return data(self).w.keys[key] == true
	end,
	GetKeysPressed = function(self)
		local out = {}
		for key in data(self).w.keys do
			table.insert(out, { KeyCode = key })
		end
		return out
	end,
	GetMouseLocation = function()
		return Vector2.new(Emu.viewport[1] / 2, Emu.viewport[2] / 2)
	end,
	GetMouseDelta = function()
		return Vector2.new()
	end,
	IsMouseButtonPressed = no, IsGamepadButtonDown = no, GetGamepadConnected = no,
	GetConnectedGamepads = function()
		return {}
	end,
	GetGamepadState = function()
		return {}
	end,
	GetFocusedTextBox = nop,
	GetLastInputType = function()
		return if Emu.touch then Enums.UserInputType.Touch else Enums.UserInputType.MouseMovement
	end,
	GetStringForKeyCode = function(_, k)
		return k.Name
	end,
}, {
	TouchEnabled = function()
		return Emu.touch
	end,
	MouseEnabled = function()
		return not Emu.touch
	end,
	KeyboardEnabled = function()
		return not Emu.touch
	end,
	GamepadEnabled = no,
	PreferredInput = function()
		return if Emu.touch then Enums.PreferredInput.Touch else Enums.PreferredInput.KeyboardAndMouse
	end,
})
class("ContextActionService", {
	BindAction = function(self, name, fn, _, ...)
		data(self).w.actions[name] = { fn = fn, keys = { ... } }
	end,
	BindActionAtPriority = function(self, name, fn, _, _, ...)
		data(self).w.actions[name] = { fn = fn, keys = { ... } }
	end,
	UnbindAction = function(self, name)
		data(self).w.actions[name] = nil
	end,
	SetTitle = nop, SetImage = nop, SetPosition = nop, SetDescription = nop, GetButton = nop,
})
class("TextService", {
	GetTextSize = function(_, text, size, font, frame)
		if rbxTypeof(font) ~= "EnumItem" or rbxTypeof(frame) ~= "Vector2" then
			error("GetTextSize(text, size, font, frameSize)", 2)
		end
		local w = #text * size * 0.5
		return Vector2.new(math.min(frame.X, w), size * math.max(1, math.ceil(w / math.max(1, frame.X))))
	end,
})
class("PhysicsService", { RegisterCollisionGroup = nop, CollisionGroupSetCollidable = nop, IsCollisionGroupRegistered = yes })
class("HapticService", { SetMotor = nop, IsVibrationSupported = no, IsMotorSupported = no })
class("Humanoid", {
	Move = nop,
	MoveTo = function(self, p)
		data(self).w.goal = p
	end,
	ChangeState = function(self, state)
		local d = data(self)
		if state == Enums.HumanoidStateType.Jumping then
			d.w.jump = true
		elseif state == Enums.HumanoidStateType.Dead then
			self.Health = 0
		end
		d.state = state
	end,
	GetState = function(self)
		return data(self).state or Enums.HumanoidStateType.Running
	end,
	SetStateEnabled = nop, GetStateEnabled = yes, EquipTool = nop, UnequipTools = nop,
	TakeDamage = function(self, n)
		self.Health -= n
	end,
}, {
	RootPart = function(d)
		return d.parent and d.parent.inst:FindFirstChild("HumanoidRootPart")
	end,
	MoveDirection = function(d)
		return d.w.moving or V0
	end,
	FloorMaterial = function(d)
		return if d.w.grounded == false then Enums.Material.Air else Enums.Material.WoodPlanks
	end,
	Health = function(d)
		return d.health or 100
	end,
}, {
	Health = function(d, v)
		local old = d.health or 100
		d.health = math.clamp(v, 0, getProp(d, "MaxHealth"))
		if d.health == old then
			return
		end
		fire(d.sigs.HealthChanged, d.health)
		changed(d, "Health")
		if d.health == 0 then
			fire(d.sigs.Died)
			if d.server and d.ownChar then
				d.server.inst.Health = 0
			end
		end
	end,
	Jump = function(d, v)
		d.w.jump = v or d.w.jump
	end,
})
local function noAnimation(self: any): any
	return make(data(self).w, "AnimationTrack").inst
end
class("Humanoid", { LoadAnimation = noAnimation })
class("Animator", { LoadAnimation = noAnimation, GetPlayingAnimationTracks = function()
	return {}
end })
class("AnimationTrack", { Play = nop, Stop = nop, AdjustSpeed = nop, AdjustWeight = nop })

-- ---------------------------------------------------------------- players
class("Players", {
	GetPlayers = function(self)
		local out = {}
		for _, c in data(self).children do
			if c.class == "Player" then
				table.insert(out, c.inst)
			end
		end
		return out
	end,
	GetPlayerByUserId = function(self, id)
		return find(data(self), function(c)
			return c.class == "Player" and getProp(c, "UserId") == id
		end)
	end,
	GetPlayerFromCharacter = function(self, char)
		return char and find(data(self), function(c)
			return c.class == "Player" and getProp(c, "Character") == char
		end)
	end,
	GetNameFromUserIdAsync = function(_, id)
		waitFor(0.1)
		if type(id) ~= "number" or id < 1 then
			error("Players:GetNameFromUserIdAsync() failed: unknown user", 2)
		end
		return "User" .. id
	end,
	GetUserThumbnailAsync = function()
		waitFor(0.1)
		return "rbxasset://textures/ui/GuiImagePlaceholder.png", true
	end,
}, { LocalPlayer = function(d)
	return d.w.player and d.w.player.inst
end })
local function buildCharacter(w: any, p: any): any
	local m = make(w, "Model", p.name)
	m.isChar = p
	local root
	for _, spec in { { "HumanoidRootPart", 2, 2, 0, 0 }, { "Torso", 2, 2, 0, 0 }, { "Head", 2, 1, 0, 1.5 }, { "Left Arm", 1, 2, -1.5, 0 }, { "Right Arm", 1, 2, 1.5, 0 }, { "Left Leg", 1, 2, -0.5, -2 }, { "Right Leg", 1, 2, 0.5, -2 } } :: { any } do
		local d = make(w, "Part", spec[1])
		d.props.Size, d.props.CFrame = Vector3.new(spec[2], spec[3], 1), CFrame.new(spec[4], spec[5], 0)
		d.props.CanCollide = spec[1] == "Torso" or spec[1] == "Head"
		setParent(d, m)
		root = root or d
	end
	root.isRoot, root.props.Transparency = true, 1
	setParent(make(w, "Attachment", "RootAttachment"), root)
	local hum = make(w, "Humanoid")
	setParent(make(w, "Animator"), hum)
	setParent(hum, m)
	m.props.PrimaryPart = root.inst
	return m
end
local function loadCharacter(self: any)
	local p = data(self)
	if p.w.client then
		error("LoadCharacter can only be called by the backend server", 2)
	elseif not p.parent then
		error("Player must be in game to load a character", 2)
	end
	local old = getProp(p, "Character")
	if old then
		fire(p.sigs.CharacterRemoving, old)
		destroy(data(old))
	end
	local m = buildCharacter(p.w, p)
	local ws = service(p.w, "Workspace")
	local spawn = find(ws, function(c)
		return c.class == "SpawnLocation"
	end, true)
	m.inst:PivotTo(if spawn then spawn.CFrame + Vector3.new(0, 4, 0) else CFrame.new(0, 5, 0))
	setParent(m, ws)
	setProp(p, "Character", m.inst)
	fire(p.sigs.CharacterAdded, m.inst)
	waitFor(0)
end
local kick: (w: any, d: any, why: string?) -> ()
-- ================================================================ purchases. Passes and unfinished receipts live in w.stores, so they outlast a server.
local function shopCall(what: string)
	waitFor(0.1)
	if Emu.shopFails then
		error(`{what} failed: HTTP 500 (emulated)`, 3)
	end
end
local function assetId(id: any, what: string)
	if type(id) ~= "number" or id ~= id or id % 1 ~= 0 or id < 0 then
		error(`{what}: Unable to cast value to int64`, 3)
	end
end
-- Offer one receipt to the game; it is kept until ProcessReceipt answers PurchaseGranted.
local function offer(w: any, r: any)
	local market = service(w, "MarketplaceService")
	if not market.receipt then
		return
	end
	spawnIn(w, function()
		local ok, res = pcall(market.receipt, table.clone(r))
		if not ok then
			note(Emu.errors, w.name, `ProcessReceipt: {res}`, "")
		elseif typeof(res) ~= "EnumItem" and rbxTypeof(res) ~= "EnumItem" then
			note(Emu.errors, w.name, `ProcessReceipt returned {tostring(res)} instead of a ProductPurchaseDecision`, "")
		elseif res == Enums.ProductPurchaseDecision.PurchaseGranted then
			w.stores.receipts[r.PurchaseId] = nil
		end
	end)
end
local function prompt(self: any, player: any, id: number, isPass: boolean)
	local what = if isPass then "PromptGamePassPurchase" else "PromptProductPurchase"
	assetId(id, what)
	local pd = data(player)
	local from = data(self).w
	local w = if from.client then from.server else from
	local c
	for _, x in w.clients do
		if x.player == pd or x.playerS == pd then
			c = x
		end
	end
	if not c then
		error(`MarketplaceService:{what}() player should be of type Player, and in the game`, 3)
	end
	c.prompts = (c.prompts or 0) + 1
	if Emu.purchases == "ignore" then
		return
	end
	push(now + 0.5, function()
		if c.dead then
			return
		end
		local yes, user = Emu.purchases == "accept", getProp(c.playerS, "UserId")
		if yes and isPass then
			w.stores.passes[`{user}:{id}`] = true
		elseif yes then
			w.stores.bought += 1
			local r = { PlayerId = user, PlaceIdWherePurchased = 1, PurchaseId = `receipt-{w.stores.bought}`, ProductId = id, CurrencySpent = 10, CurrencyType = Enums.CurrencyType.Robux }
			w.stores.receipts[r.PurchaseId] = r
			offer(w, r)
		end
		for _, side in { w, c } do
			local sigs = service(side, "MarketplaceService").sigs
			if isPass then
				fire(sigs.PromptGamePassPurchaseFinished, (if side == w then c.playerS else c.player).inst, id, yes)
			else
				fire(sigs.PromptProductPurchaseFinished, user, id, yes)
			end
		end
	end)
end
local function productInfo(_: any, id: number): any
	assetId(id, "GetProductInfoAsync")
	shopCall("GetProductInfoAsync")
	return { Name = `Item {id}`, Description = "", PriceInRobux = 99, IsForSale = true, ProductId = id, AssetId = id, IconImageAssetId = 0 }
end
class("MarketplaceService", {
	UserOwnsGamePassAsync = function(self, user, id)
		assetId(user, "UserOwnsGamePassAsync")
		assetId(id, "UserOwnsGamePassAsync")
		shopCall("UserOwnsGamePassAsync")
		local w = data(self).w
		return (w.server or w).stores.passes[`{user}:{id}`] == true
	end,
	PromptGamePassPurchase = function(self, player, id)
		prompt(self, player, id, true)
	end,
	PromptProductPurchase = function(self, player, id)
		prompt(self, player, id, false)
	end,
	GetProductInfoAsync = productInfo, GetProductInfo = productInfo,
}, { ProcessReceipt = function()
	error("ProcessReceipt is a callback member of MarketplaceService; you can only set the callback value, get is not available", 3)
end }, { ProcessReceipt = function(d, fn)
	if d.w.client then
		error("ProcessReceipt can only be set on the server", 3)
	elseif d.receipt then
		note(Emu.issues, d.w.name, "ProcessReceipt is set twice; only the last one counts", debug.traceback())
	end
	d.receipt = fn
end })
class("PolicyService", { GetPolicyInfoForPlayerAsync = function(_, player)
	data(player)
	shopCall("GetPolicyInfoForPlayerAsync")
	local out = {
		ArePaidRandomItemsRestricted = false, IsPaidItemTradingAllowed = true, IsSubjectToChinaPolicies = false, AreAdsAllowed = true,
		IsEligibleToPurchaseSubscription = true, AllowedExternalLinkReferences = {},
	}
	for k, v in Emu.policy or {} do
		out[k] = v
	end
	return out
end })
local function isFriend(self: any, id: number): boolean
	waitFor(0.1)
	return Emu.friends[`{self.UserId}:{id}`] == true or Emu.friends[`{id}:{self.UserId}`] == true
end
class("Player", {
	LoadCharacter = loadCharacter, LoadCharacterAsync = loadCharacter, IsFriendsWithAsync = isFriend, IsFriendsWith = isFriend,
	Kick = function(self, why)
		kick(data(self).w, data(self), why)
	end,
	GetMouse = function(self)
		local d = data(self)
		d.mouse = d.mouse or make(d.w, "PlayerMouse")
		return d.mouse.inst
	end,
	GetNetworkPing = function()
		return Emu.netDelay
	end,
	DistanceFromCharacter = function(self, p)
		local c = self.Character
		return if c then (c:GetPivot().Position - p).Magnitude else 0
	end,
	RequestStreamAroundAsync = function()
		waitFor(0.2)
	end,
})

-- ================================================================ tweens
local EASE: { [string]: (number) -> number } = {
	Linear = function(t)
		return t
	end,
	Sine = function(t)
		return 1 - math.cos(t * math.pi / 2)
	end,
	Quad = function(t)
		return t * t
	end,
	Cubic = function(t)
		return t ^ 3
	end,
	Quart = function(t)
		return t ^ 4
	end,
	Quint = function(t)
		return t ^ 5
	end,
	Exponential = function(t)
		return if t == 0 then 0 else 2 ^ (10 * (t - 1))
	end,
	Circular = function(t)
		return 1 - math.sqrt(1 - t * t)
	end,
	Back = function(t)
		return t * t * (2.70158 * t - 1.70158)
	end,
	Elastic = function(t)
		return if t == 0 or t == 1 then t else -(2 ^ (10 * t - 10)) * math.sin((t * 10 - 10.75) * 2 * math.pi / 3)
	end,
	Bounce = function(t)
		t = 1 - t
		return 1 - (if t < 1 / 2.75 then 7.5625 * t * t elseif t < 2 / 2.75 then 7.5625 * (t - 1.5 / 2.75) ^ 2 + 0.75 elseif t < 2.5 / 2.75 then 7.5625 * (t - 2.25 / 2.75) ^ 2 + 0.9375 else 7.5625 * (t - 2.625 / 2.75) ^ 2 + 0.984375)
	end,
}
local function ease(t: number, style: any, dir: any): number
	local f = EASE[style.Name]
	if dir.Name == "In" then
		return f(t)
	elseif dir.Name == "Out" then
		return 1 - f(1 - t)
	end
	return if t < 0.5 then f(t * 2) / 2 else 1 - f(2 - t * 2) / 2
end
local TweenInfoMT = { __index = function(_, k)
	error(`{k} is not a valid member of TweenInfo`, 2)
end }
TYPES[TweenInfoMT] = "TweenInfo"
local TweenInfo = {
	new = function(t: number?, style: any, dir: any, n: number?, rev: boolean?, delay: number?)
		style, dir = style or Enums.EasingStyle.Quad, dir or Enums.EasingDirection.Out
		if typeof(style) ~= "EnumItem" or not EASE[style.Name] or typeof(dir) ~= "EnumItem" then
			error("TweenInfo.new: bad easing style or direction", 2)
		end
		return setmetatable({ Time = t or 1, EasingStyle = style, EasingDirection = dir, RepeatCount = n or 0, Reverses = rev or false, DelayTime = delay or 0 }, TweenInfoMT)
	end,
}
local TWEENABLE = { number = true, boolean = true, CFrame = true, Rect = true, Color3 = true, UDim = true, UDim2 = true, Vector2 = true, Vector3 = true }
local function mix(a: any, b: any, t: number): any
	local k = typeof(a)
	if k == "number" then
		return a + (b - a) * t
	elseif k == "boolean" or k == "Rect" then
		return if t >= 0.5 then b else a
	elseif k == "UDim" then
		return roblox.UDim.new(a.Scale + (b.Scale - a.Scale) * t, a.Offset + (b.Offset - a.Offset) * t)
	end
	return a:Lerp(b, t)
end
local function endTween(d: any, state: string)
	d.w.tweens[d] = nil
	d.state = state
	fire(d.sigs.Completed, Enums.PlaybackState[state])
end
local function stepTweens(w: any)
	for d in table.clone(w.tweens) do
		local i, target = d.tween.info, d.tween.target
		local t = (now - d.started - i.DelayTime) / math.max(1e-6, i.Time)
		if target.locked then
			endTween(d, "Cancelled")
		elseif t >= 0 then
			local total = if i.RepeatCount < 0 then math.huge else (i.RepeatCount + 1) * (if i.Reverses then 2 else 1)
			local done = t >= total
			local leg = if done then total - 1 else math.floor(t)
			local f = if done then 1 else t - leg
			if i.Reverses and leg % 2 == 1 then
				f = 1 - f
			end
			local a = ease(f, i.EasingStyle, i.EasingDirection)
			local owner = w.tweenOwner[target]
			for k, goal in d.tween.goals do
				if owner[k] == d then -- a newer tween on the same property wins
					target.inst[k] = if a == 1 then goal else mix(d.from[k], goal, a)
				end
			end
			if done then
				endTween(d, "Completed")
			end
		end
	end
end
class("TweenService", {
	Create = function(self, target, info, goals)
		if not isInst(target) or rbxTypeof(info) ~= "TweenInfo" or type(goals) ~= "table" then
			error("TweenService:Create(instance, TweenInfo, goals)", 2)
		end
		local t = data(target)
		for k, v in goals do
			local m = t.info.mem[k]
			if not m or not m.type then
				error(`TweenService:Create no property named '{k}' for object '{t.name}'`, 2)
			elseif not TWEENABLE[typeof(v)] then
				error(`TweenService:Create property named '{k}' cannot be tweened (a {m.type}, given a {rbxTypeof(v)})`, 2)
			end
			coerce(t, k, m, v)
		end
		local d = make(data(self).w, "Tween")
		d.tween = { info = info, target = t, goals = table.clone(goals) }
		return d.inst
	end,
	GetValue = function(_, t, style, dir)
		return ease(math.clamp(t, 0, 1), style, dir)
	end,
})
class("TweenBase", {
	Play = function(self)
		local d = data(self)
		local target, w = d.tween.target, d.w
		d.started, d.from, d.state = now, {}, "Playing"
		w.tweenOwner[target] = w.tweenOwner[target] or {}
		for k in d.tween.goals do
			d.from[k] = target.inst[k]
			w.tweenOwner[target][k] = d
		end
		w.tweens[d] = true
	end,
	Cancel = function(self)
		if data(self).w.tweens[data(self)] then
			endTween(data(self), "Cancelled")
		end
	end,
	Pause = function(self)
		data(self).w.tweens[data(self)] = nil
	end,
}, { PlaybackState = function(d)
	return Enums.PlaybackState[d.state or "Begin"]
end })

-- ================================================================ data stores
local function storeCheck(v: any, path: string)
	local t = rbxTypeof(v)
	if t == "table" then
		local n, strings = 0, false
		for k, x in v do
			if type(k) == "number" then
				n += 1
			elseif type(k) == "string" then
				strings = true
			else
				error(`104: Cannot store {path}: {rbxTypeof(k)} key`, 0)
			end
			storeCheck(x, `{path}.{tostring(k)}`)
		end
		if getmetatable(v) or n > 0 and strings or n ~= #v then
			error(`104: Cannot store {path}: metatable, mixed keys or an array with holes`, 0)
		end
	elseif t == "number" and not finite(v) or t ~= "number" and t ~= "string" and t ~= "boolean" then
		error(`104: Cannot store {path}: {t} {tostring(v)}`, 0)
	end
end
local function storeOp(d: any, op: string, key: any): { [string]: any }
	if type(key) ~= "string" or #key == 0 or #key > 50 then
		error(`{op}: key must be a string of 1 to 50 characters`, 3)
	end
	waitFor(Emu.datastoreDelay)
	d.stores.calls[op] = (d.stores.calls[op] or 0) + 1
	if Emu.datastoreFails and Emu.datastoreFails(op, d.storeName, key) then
		error(`502: API Services rejected request with error. HTTP 500 (injected, {op} {d.storeName}/{key})`, 3)
	end
	d.stores.data[d.storeName] = d.stores.data[d.storeName] or {}
	return d.stores.data[d.storeName]
end
local function storeSet(d: any, s: any, key: string, v: any)
	if d.info.isa.OrderedDataStore then
		if type(v) ~= "number" or v % 1 ~= 0 or math.abs(v) > 2 ^ 63 then
			error(`104: OrderedDataStore values must be integers, got {tostring(v)}`, 3)
		end
	else
		storeCheck(v, key)
	end
	local text = serde.encode("json", v)
	if #text > 4194304 then
		error("105: Serialized value exceeds 4MB", 3)
	end
	s[key] = text
	d.stores.largest = math.max(d.stores.largest, #text)
end
local function stored(s: any, key: string): any
	return if s[key] then serde.decode("json", s[key]) else nil
end
class("GlobalDataStore", {
	GetAsync = function(self, key)
		return stored(storeOp(data(self), "GetAsync", key), key)
	end,
	SetAsync = function(self, key, v)
		storeSet(data(self), storeOp(data(self), "SetAsync", key), key, v)
	end,
	RemoveAsync = function(self, key)
		storeOp(data(self), "RemoveAsync", key)[key] = nil
	end,
	IncrementAsync = function(self, key, n)
		local s = storeOp(data(self), "IncrementAsync", key)
		local v = (stored(s, key) or 0) + (n or 1)
		storeSet(data(self), s, key, v)
		return v
	end,
	UpdateAsync = function(self, key, fn)
		local s = storeOp(data(self), "UpdateAsync", key)
		local v = fn(stored(s, key))
		if v == nil then
			return nil
		end
		storeSet(data(self), s, key, v)
		return stored(s, key)
	end,
})
class("OrderedDataStore", {
	GetSortedAsync = function(self, up, size)
		local s = storeOp(data(self), "GetSortedAsync", "page")
		local list = {}
		for k in s do
			table.insert(list, { key = k, value = stored(s, k) })
		end
		table.sort(list, function(a, b)
			if a.value == b.value then
				return a.key < b.key
			end
			return (a.value < b.value) == up
		end)
		local p = make(data(self).w, "DataStorePages")
		p.page = table.move(list, 1, math.min(#list, size), 1, {})
		return p.inst
	end,
})
class("Pages", { GetCurrentPage = function(self)
	return data(self).page
end, AdvanceToNextPageAsync = nop }, { IsFinished = yes })
local function getStore(kind: string): any
	return function(self, name)
		local w = data(self).w
		if w.client then
			error("DataStoreService can't be accessed from client", 2)
		elseif Emu.noDatastores then
			error("502: Studio access to APIs is not allowed", 2)
		end
		local d = make(w, kind, name)
		d.storeName, d.stores = kind .. ":" .. name, w.stores
		return d.inst
	end
end
class("DataStoreService", { GetDataStore = getStore("DataStore"), GetOrderedDataStore = getStore("OrderedDataStore"), GetRequestBudgetForRequestType = function()
	return 100
end })

-- ================================================================ script environment
local RandomMT = { __index = {} :: any }
TYPES[RandomMT] = "Random"
function RandomMT.__index.NextNumber(self: any, a: number?, b: number?): number
	self._s = (self._s * 48271) % 2147483647
	local r = (self._s - 1) / 2147483647
	return if a then a + ((b :: number) - a) * r else r
end
function RandomMT.__index.NextInteger(self: any, a: number, b: number): number
	return a + math.floor(self:NextNumber() * (b - a + 1))
end
function RandomMT.__index.NextUnitVector(self: any): any
	local z, a = self:NextNumber(-1, 1), self:NextNumber(0, math.pi * 2)
	local r = math.sqrt(1 - z * z)
	return Vector3.new(r * math.cos(a), r * math.sin(a), z)
end
function RandomMT.__index.Shuffle(self: any, t: { any })
	for i = #t, 2, -1 do
		local j = self:NextInteger(1, i)
		t[i], t[j] = t[j], t[i]
	end
end
local seeds = 1000
local function paramsClass(kind: string, fields: { [string]: any }): any
	local function bad(_, k)
		error(`{k} is not a valid member of {kind}`, 2)
	end
	local mt = { __index = bad, __newindex = bad }
	TYPES[mt] = kind
	return {
		new = function()
			local p: any = table.clone(fields)
			p.AddToFilter = function(self, x)
				self.FilterDescendantsInstances = table.clone(self.FilterDescendantsInstances)
				for _, i in if isInst(x) then { x } else x do
					table.insert(self.FilterDescendantsInstances, i)
				end
			end
			return setmetatable(p, mt)
		end,
	}
end
local FILTER = { FilterDescendantsInstances = {}, FilterType = Enums.RaycastFilterType.Exclude, IgnoreWater = false, CollisionGroup = "Default", RespectCanCollide = false }
local RaycastParams = paramsClass("RaycastParams", FILTER)
FILTER = table.clone(FILTER) :: any;
(FILTER :: any).IgnoreWater, (FILTER :: any).MaxParts = nil, 0
local OverlapParams = paramsClass("OverlapParams", FILTER)

local requireModule: (w: any, from: any, target: any) -> any
local function baseEnv(w: any): any
	local env: any = {
		assert = assert, error = error, getmetatable = getmetatable, ipairs = ipairs, next = next, newproxy = newproxy, pairs = pairs, pcall = pcall, xpcall = xpcall,
		rawequal = rawequal, rawget = rawget, rawset = rawset, rawlen = rawlen, select = select, setmetatable = setmetatable, tonumber = tonumber, tostring = tostring, unpack = table.unpack,
		bit32 = bit32, buffer = buffer, coroutine = coroutine, math = math, string = string, table = table, utf8 = utf8, vector = vector, _VERSION = "Luau", _G = w.G, shared = w.G,
		typeof = rbxTypeof, type = rbxType, Enum = Enums, TweenInfo = TweenInfo, RaycastParams = RaycastParams, OverlapParams = OverlapParams,
		game = w.root.inst, workspace = service(w, "Workspace").inst,
		debug = { traceback = debug.traceback, info = debug.info, profilebegin = nop, profileend = nop },
		os = {
			clock = function()
				return now
			end,
			time = function(t)
				return if t then os.time(t) else math.floor(Emu.epoch + now)
			end,
			date = function(f, t)
				return os.date(f, t or math.floor(Emu.epoch + now))
			end,
		},
		time = Emu.now,
		tick = function()
			return Emu.epoch + now
		end,
		task = {
			spawn = function(fn, ...)
				return spawnIn(w, fn, ...)
			end,
			defer = function(fn, ...)
				return deferIn(w, fn, ...)
			end,
			delay = function(t, fn, ...)
				local co = threadIn(w, fn)
				local args = table.pack(...)
				push(now + (t or 0), function()
					resume(co, table.unpack(args, 1, args.n))
				end)
				return co
			end,
			wait = waitFor,
			cancel = function(co)
				cancelled[co] = true
				if coroutine.status(co) == "suspended" then
					coroutine.close(co)
				end
			end,
			synchronize = nop, desynchronize = nop,
		},
		Random = { new = function(seed)
			seeds += 7919
			return setmetatable({ _s = math.floor(math.abs(seed or seeds)) % 2147483646 + 1 }, RandomMT)
		end },
		Instance = { new = function(name, parent)
			local info = type(name) == "string" and infoOf(name)
			if not info or not info.creatable or info.service then
				error(`Unable to create an Instance of type "{tostring(name)}"`, 2)
			end
			local d = make(w, name)
			w.made += 1
			if parent then
				setParent(d, data(parent))
			end
			return d.inst
		end },
		print = function(...)
			if Emu.verbose then
				print(`[{w.name}]`, ...)
			end
		end,
		warn = function(...)
			local out = {}
			for i = 1, select("#", ...) do
				out[i] = tostring((select(i, ...)))
			end
			note(Emu.warnings, w.name, table.concat(out, " "))
		end,
	}
	for _, k in { "Vector3", "Vector2", "CFrame", "UDim2", "UDim", "Color3", "BrickColor", "Font", "NumberRange", "NumberSequence", "NumberSequenceKeypoint", "ColorSequence", "ColorSequenceKeypoint", "Rect", "PhysicalProperties", "Ray", "Region3", "Faces", "Axes" } do
		env[k] = (roblox :: any)[k]
	end
	return env
end
local function load(w: any, d: any): () -> ...any
	local env = table.clone(w.env)
	env.script = d.inst
	env.require = function(target)
		return requireModule(w, d, target)
	end
	setmetatable(env, { __index = function(_, k)
		error(`{fullName(d)} reads unknown global '{tostring(k)}'`, 2)
	end } :: any)
	local ok, fn = pcall(luau.load, getProp(d, "Source"), { debugName = `{w.name}/{fullName(d)}`, environment = env, injectGlobals = false, codegenEnabled = true })
	if not ok then
		error(`{fullName(d)} does not compile: {fn}`, 0)
	end
	return fn
end
function requireModule(w: any, from: any, target: any): any
	if type(target) == "string" then
		local at = from.parent
		for word in string.gmatch(target, "[^/]+") do
			if word == ".." then
				at = at and at.parent
			elseif word ~= "." then
				local got = at and find(at, function(c)
					return c.name == word
				end)
				at = data(got or error(`require("{target}") from {fullName(from)}: no {word}`, 3))
			end
		end
		target = at.inst
	end
	if not isInst(target) or data(target).class ~= "ModuleScript" then
		error(`Attempted to call require with invalid argument(s) ({rbxTypeof(target)})`, 3)
	end
	local d = data(target)
	local m = w.modules[d]
	if m then
		if m.state == "loading" and m.co == coroutine.running() then
			error(`Requested module was required recursively: {fullName(d)}`, 3)
		end
		while m.state == "loading" do
			waitFor(0)
		end
	else
		m = { state = "loading", co = coroutine.running() }
		w.modules[d] = m
		local got: any
		local ok = xpcall(function()
			got = table.pack(load(w, d)())
		end, function(e)
			note(Emu.errors, w.name, e, debug.traceback())
		end)
		if ok and (got.n ~= 1 or got[1] == nil) then
			ok = false
			note(Emu.errors, w.name, `Module code did not return exactly one value: {fullName(d)}`)
		end
		m.state, m.value = if ok then "ok" else "bad", got and got[1]
	end
	if m.state == "bad" then
		error(`Requested module experienced an error while loading ({fullName(d)})`, 3)
	end
	return m.value
end
local function runScripts(w: any, root: any, className: string)
	eachDown(root, function(d)
		if d.class == className and getProp(d, "Enabled") ~= false then
			deferIn(w, function()
				load(w, d)()
			end)
		end
	end)
end

-- ================================================================ worlds
local worlds: { any } = {}
Emu.worlds = worlds
local function newWorld(name: string, client: boolean): any
	local w: any = {
		name = name, client = client, dead = false, services = {}, tagged = {}, tagSigs = {}, touch = {}, tweens = {}, tweenOwner = setmetatable({}, { __mode = "k" }), modules = {}, closers = {},
		renderSteps = {}, keys = {}, actions = {}, net = {}, sent = { net = {} }, sounds = {}, G = {}, out = {}, clients = {}, buckets = {}, grid = {}, gridAt = {}, gridBig = {}, gridDirty = {}, made = 0,
	}
	w.root = make(w, "DataModel", "game")
	w.root.live = true
	table.insert(worlds, w)
	return w
end
function Emu.stores(): any
	return { data = {}, calls = {}, largest = 0, passes = {}, receipts = {}, bought = 0 }
end

-- Start a server from a place file. opts: name, stores, jobId, stubs = { ["Service.Path.Name"] = source } for missing modules.
function Emu.server(placeFile: string, options: any?): any
	local opts = options or {}
	local w = newWorld(opts.name or "server", false)
	w.jobId, w.stores, w.stubbed = opts.jobId or "job-1", opts.stores or Emu.stores(), {}
	for _, s in { "Workspace", "Players", "Lighting", "ReplicatedStorage", "ReplicatedFirst", "ServerScriptService", "ServerStorage", "StarterGui", "StarterPack", "StarterPlayer", "SoundService", "TextChatService", "RunService" } do
		service(w, s)
	end
	setParent(make(w, "Terrain"), service(w, "Workspace"))
	local function take(from: any, to: any)
		for k, m in to.info.mem do
			if m.kind == "p" then
				local ok, v = pcall(function()
					return from[k]
				end)
				if ok and v ~= nil and (WANT[m.type] or NUMERIC[m.type] or m.enum or m.type == "String") then
					to.props[k] = intern(v)
				end
			end
		end
		for k, v in from:GetAttributes() do
			to.attrs[k] = v
		end
		for _, tag in from:GetTags() do
			to.tags[tag] = true
		end
		for _, c in from:GetChildren() do
			local d = make(w, c.ClassName, c.Name)
			take(c, d)
			setParent(d, to)
		end
	end
	for _, s in roblox.deserializePlace(fs.readFile(placeFile)):GetChildren() do
		take(s, service(w, s.ClassName))
	end
	for path, source in opts.stubs or {} do
		local at = w.root
		local words = string.split(path, ".")
		for i, word in words do
			local got = find(at, function(c)
				return c.name == word
			end)
			if got then
				at = data(got)
			else
				assert(i == #words, "no such place for a stub: " .. path)
				local d = make(w, "ModuleScript", word)
				d.props.Source = source
				setParent(d, at)
				table.insert(w.stubbed, path)
			end
		end
	end
	w.env = baseEnv(w)
	w.out = {}
	runScripts(w, service(w, "ServerScriptService"), "Script")
	runScripts(w, service(w, "Workspace"), "Script")
	return w
end

local PLAYER_MODULE = [[
local controls = {}
function controls:GetMoveVector() return Vector3.new() end
function controls:Enable() end
function controls:Disable() end
return { GetControls = function() return controls end, GetCameras = function() return {} end }
]]
-- A player joins: the server sees it, a client world is built and its scripts run.
function Emu.join(w: any, name: string, userId: number): any
	local p = make(w, "Player", name)
	p.props.UserId, p.props.DisplayName = userId, name
	local c = newWorld(`{w.name}/{name}`, true)
	c.server, c.playerS, c.map, c.jobId, c.vy = w, p, {}, w.jobId, 0
	local ws = service(w, "Workspace")
	c.streams = getProp(ws, "StreamingEnabled") == true
	c.radius = Emu.streamRadius or getProp(ws, "StreamingTargetRadius")
	c.lo, c.hi = -c.radius // BUCKET, c.radius // BUCKET
	setParent(p, service(w, "Players"))
	flush(w) -- whatever is in flight belongs to the snapshot below
	table.insert(w.clients, c)
	for _, s in REPLICATED do
		local from, to = service(w, s), service(c, s)
		to.props, to.attrs, to.server = table.clone(from.props), table.clone(from.attrs), from
		c.map[from] = to
	end
	for _, s in REPLICATED do
		for _, kid in table.clone(service(w, s).children) do
			mirror(c, kid)
		end
	end
	for _, s in REPLICATED do
		fixRefs(service(c, s), c.map, false)
	end
	c.player = c.map[p]
	local cam = make(c, "Camera")
	setParent(cam, service(c, "Workspace"))
	service(c, "Workspace").props.CurrentCamera = cam.inst
	c.gui = make(c, "PlayerGui")
	setParent(c.gui, c.player)
	setParent(make(c, "Backpack"), c.player)
	for _, kid in service(c, "StarterGui").children do
		setParent(clone(kid), c.gui)
	end
	local scripts = make(c, "PlayerScripts")
	setParent(scripts, c.player)
	local pm = make(c, "ModuleScript", "PlayerModule")
	pm.props.Source = PLAYER_MODULE
	setParent(pm, scripts)
	c.env = baseEnv(c)
	local starter = find(service(c, "StarterPlayer"), function(x)
		return x.class == "StarterPlayerScripts"
	end)
	for _, kid in starter and data(starter).children or {} do
		setParent(clone(kid), scripts)
	end
	push(now + Emu.clientLoad, function()
		if not c.dead then
			runScripts(c, scripts, "LocalScript")
		end
	end)
	fire(service(w, "Players").sigs.PlayerAdded, p.inst)
	push(now + 1, function() -- purchases not granted last time are offered again
		for _, r in table.clone(w.stores.receipts) do
			if r.PlayerId == userId and not c.dead then
				offer(w, r)
			end
		end
	end)
	return c
end
function Emu.leave(c: any)
	local w, p = c.server, c.playerS
	if c.gone then
		return
	end
	c.gone = true
	fire(service(w, "Players").sigs.PlayerRemoving, p.inst)
	c.dead = true
	table.remove(w.clients, table.find(w.clients, c) :: number)
	local char = getProp(p, "Character")
	if char then
		destroy(data(char))
	end
	setParent(p, nil)
end
function kick(w: any, d: any, why: string?)
	for _, c in table.clone(if w.client then { w } else w.clients) do
		if c.playerS == d or c.player == d then
			c.kicked = why or "kicked"
			Emu.leave(c)
		end
	end
end

-- ================================================================ the walking character
local function solid(d: any): boolean
	if getProp(d, "CanCollide") == false or d.class == "Terrain" then
		return false
	end
	local p = d.parent
	while p do
		if p.isChar then
			return false
		end
		p = p.parent
	end
	return true
end
function Emu.groundAt(c: any, x: number, y: number, z: number): (number?, any)
	local hit = raycast(c, Vector3.new(x, y, z), Vector3.new(0, -300, 0), solid)
	return hit and hit.Position.Y, hit and hit.Instance
end
-- The solid part a body with its root at x, y, z would be stuck in, if any.
function Emu.stuckIn(c: any, x: number, y: number, z: number): any
	for d in near(c, x - 1, x + 1, z - 1, z + 1) do
		if solid(d) then
			local s = sizeOf(d)
			for _, up in { 0, 1.5 } do
				local rel = cfOf(d):PointToObjectSpace(Vector3.new(x, y + up, z))
				if math.abs(rel.X) < s.X / 2 + 0.9 and math.abs(rel.Y) < s.Y / 2 and math.abs(rel.Z) < s.Z / 2 + 0.9 then
					return d.inst
				end
			end
		end
	end
	return nil
end
function Emu.root(c: any): any
	local char = getProp(c.player, "Character")
	return char and char:FindFirstChild("HumanoidRootPart")
end
local function touches(c: any, w: any, root: any)
	for d, inside in table.clone(w.touch) do
		local r, s = cfOf(d):PointToObjectSpace(root.Position), sizeOf(d)
		local on = d.live and math.abs(r.X) < s.X / 2 + 1 and math.abs(r.Y) < s.Y / 2 + 3.1 and math.abs(r.Z) < s.Z / 2 + 1
		if on ~= (inside[c] == true) then
			inside[c] = on or nil
			fire(d.sigs[if on then "Touched" else "TouchEnded"], if w == c then root else data(root).server.inst)
		end
	end
end
local function stepBody(c: any, dt: number)
	local root = Emu.root(c)
	local hum = root and root.Parent:FindFirstChildOfClass("Humanoid")
	c.moving, c.hit = V0, nil
	if not hum or root.Anchored or hum.Health <= 0 or hum.PlatformStand or hum.Sit then
		c.vy = 0
		return
	end
	local p = root.Position
	local x, y, z = p.X, p.Y, p.Z
	if c.goal then
		local dx, dz = c.goal.X - x, c.goal.Z - z
		local len = math.sqrt(dx * dx + dz * dz)
		if len < 0.3 then
			c.goal = nil
		else
			local step = math.min(len, hum.WalkSpeed * dt)
			c.moving = Vector3.new(dx / len, 0, dz / len)
			local nx, nz = x + dx / len * step, z + dz / len * step
			local wall = Emu.stuckIn(c, nx, y, nz)
			if wall and not Emu.stuckIn(c, x, y, z) then
				c.hit = wall
			else
				x, z = nx, nz
			end
		end
	end
	if c.jump and c.grounded then
		c.vy = 50
	end
	c.jump = false
	local floor = Emu.groundAt(c, x, y - 1, z) -- feet are 3 below the root; steps up to 2 studs are climbed
	c.vy = math.max(-150, c.vy - 196.2 * dt)
	y += c.vy * dt
	c.grounded = floor ~= nil and y <= floor + 3
	if c.grounded then
		y, c.vy = (floor :: number) + 3, 0
	end
	if math.abs(y - p.Y) > 1e-4 or x ~= p.X or z ~= p.Z then
		root.CFrame = root.CFrame.Rotation + Vector3.new(x, y, z)
	end
	if y < getProp(service(c.server, "Workspace"), "FallenPartsDestroyHeight") then
		c.fell = (c.fell or 0) + 1
		hum.Health = 0
		return
	end
	touches(c, c, root)
	touches(c, c.server, root)
end

-- ================================================================ the clock
local function eachWorld(fn: (any) -> ())
	for _, w in table.clone(worlds) do
		if not w.dead then
			fn(w)
		end
	end
	drain()
end
function Emu.step(dt: number?)
	local d = dt or Emu.dt
	now += d
	local function phase(...: string)
		local names = { ... }
		eachWorld(function(w)
			local rs = w.services.RunService and w.services.RunService.sigs
			for _, name in rs and names or {} do
				if name == "Stepped" then
					fire(rs.Stepped, now, d)
				else
					fire(rs[name], d)
				end
			end
		end)
	end
	eachWorld(function(w)
		if w.client then
			stepBody(w, d)
			for _, s in table.clone(w.renderSteps) do
				spawnIn(w, s.fn, d)
			end
		end
	end)
	phase("PreRender", "RenderStepped")
	phase("Stepped", "PreSimulation")
	local newest = seq -- a wait started in this frame ends in the next one at the earliest
	while heap[1] and heap[1].t <= now + 1e-9 and heap[1].s <= newest do
		pop().run()
	end
	drain()
	eachWorld(stepTweens)
	phase("Heartbeat", "PostSimulation")
	eachWorld(function(w)
		if not w.client then
			flush(w)
			for _, c in w.clients do
				stream(c)
			end
		end
	end)
	for i = #worlds, 1, -1 do
		if worlds[i].dead then
			table.remove(worlds, i)
		end
	end
end
function Emu.run(seconds: number)
	local stop = now + seconds
	while now < stop - 1e-9 do
		Emu.step()
	end
end
-- Step until fn() is truthy; returns its value, or a falsy one after `limit` seconds.
function Emu.untilTrue(fn: () -> any, limit: number): any
	local stop = now + limit
	while true do
		local v = fn()
		if v or now >= stop then
			return v
		end
		Emu.step()
	end
end
-- Shut a server down the way Roblox does: everybody leaves, BindToClose gets up to 30 seconds.
function Emu.close(w: any)
	local left = 0
	for _, fn in w.closers do
		left += 1
		spawnIn(w, function()
			fn()
			left -= 1
		end)
	end
	for _, c in table.clone(w.clients) do
		Emu.leave(c)
	end
	Emu.untilTrue(function()
		return left == 0
	end, 30)
	w.dead = true
end
-- The server vanishes without a word.
function Emu.crash(w: any)
	w.dead = true
	for _, c in w.clients do
		c.dead = true
	end
end

-- ================================================================ what a person can do
-- Walk in a straight line at walking speed. Returns true on arrival, else false and what was in the way.
function Emu.walk(c: any, x: number, z: number, limit: number?): (boolean, any)
	c.goal = Vector3.new(x, 0, z)
	local blocked, wall = 0, nil
	Emu.untilTrue(function()
		blocked = if c.hit then blocked + 1 else 0
		wall = c.hit
		return c.goal == nil or blocked > 10 or c.dead
	end, limit or 60)
	local ok = c.goal == nil
	c.goal, c.moving, c.hit = nil, V0, nil
	return ok, wall
end
local function inputObject(c: any, kind: string, key: string?): any
	local d = make(c, "InputObject")
	d.props.UserInputType = Enums.UserInputType[kind]
	d.props.KeyCode = Enums.KeyCode[key or "None"]
	d.props.UserInputState = Enums.UserInputState.Begin
	d.props.Position = Vector3.new(Emu.viewport[1] / 2, Emu.viewport[2] / 2, 0)
	return d
end
-- Press (and, unless hold is true, release) a key.
function Emu.key(c: any, key: string, hold: boolean?)
	local uis = service(c, "UserInputService").sigs
	local code = Enums.KeyCode[key]
	local input = inputObject(c, "Keyboard", key)
	local function send_(state: string)
		input.props.UserInputState = Enums.UserInputState[state]
		fire(if state == "Begin" then uis.InputBegan else uis.InputEnded, input.inst, false)
		for name, a in table.clone(c.actions) do
			if table.find(a.keys, code) then
				spawnIn(c, a.fn, name, Enums.UserInputState[state], input.inst)
			end
		end
	end
	c.keys[code] = true
	send_("Begin")
	if not hold then
		c.keys[code] = nil
		send_("End")
	end
end
function Emu.release(c: any, key: string)
	c.keys[Enums.KeyCode[key]] = nil
	fire(service(c, "UserInputService").sigs.InputEnded, inputObject(c, "Keyboard", key).inst, false)
end
function Emu.jump(c: any)
	c.jump = true
	fire(service(c, "UserInputService").sigs.JumpRequest)
end
-- A GuiObject counts as visible when it and everything above it are shown and its surface is in the world.
function Emu.visible(gui: any): boolean
	local d = data(gui)
	while d do
		if d.info.isa.GuiObject and not getProp(d, "Visible") then
			return false
		elseif d.info.isa.LayerCollector then
			local on = d.class ~= "ScreenGui" and getProp(d, "Adornee")
			return getProp(d, "Enabled") and d.live and (d.class == "ScreenGui" or (if on then data(on).live else d.parent.info.isa.BasePart == true))
		end
		d = d.parent
	end
	return false
end
function Emu.click(c: any, button: any)
	local d = data(button)
	local input = inputObject(c, if Emu.touch then "Touch" else "MouseButton1")
	fire(d.sigs.InputBegan, input.inst)
	fire(d.sigs.MouseButton1Down, 0, 0)
	input.props.UserInputState = Enums.UserInputState.End
	fire(d.sigs.InputEnded, input.inst)
	fire(d.sigs.MouseButton1Up, 0, 0)
	if not d.locked then
		fire(d.sigs.Activated, input.inst, 1)
		fire(d.sigs.MouseButton1Click)
	end
end
function Emu.trigger(c: any, prompt: any)
	local d = data(prompt)
	fire(d.sigs.Triggered, c.player.inst)
	if d.server then
		fire(d.server.sigs.Triggered, c.playerS.inst)
	end
end
-- Send a remote exactly as an exploiter could.
function Emu.fireServer(c: any, name: string, ...: any)
	service(c, "ReplicatedStorage").inst:FindFirstChild(name, true):FireServer(...)
end
function Emu.service(w: any, name: string): any
	return service(w, name).inst
end
-- Run fn as a script of that world would, so that it may yield.
function Emu.spawn(w: any, fn: () -> ())
	spawnIn(w, fn)
end
-- The value a world's scripts get from require(module); runs it if nobody has yet.
function Emu.require(w: any, module: any): any
	return requireModule(w, w.root, module)
end
Emu.data = data

return Emu
