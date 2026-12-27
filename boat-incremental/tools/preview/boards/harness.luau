local fs, net, process, task_, luau, roblox = require("@lune/fs"), require("@lune/net"), require("@lune/process"), require("@lune/task"), require("@lune/luau"), require("@lune/roblox")
local serde = require("@lune/serde")
local SRC = "/home/user/CV/boat-incremental/src/"
local Instance, Enum = roblox.Instance, roblox.Enum
local errors, acts, clock = {}, {}, 1000
local function warn_(...) local t = {} for _, v in { ... } do table.insert(t, tostring(v)) end table.insert(errors, table.concat(t, " ")) print("WARN", table.concat(t, " ")) end
local function signal() local fns = {} return { Connect = function(_, f) table.insert(fns, f) return { Disconnect = function() end } end, fire = function(_, ...) for _, f in fns do f(...) end end } end
local sigs = {}
local function sigProp(class, name)
	roblox.implementProperty(class, name, function(i) sigs[name] = sigs[name] or {}; local k = i:GetAttribute("__id"); if not k then k = tostring(math.random()); i:SetAttribute("__id", k) end; sigs[name][k] = sigs[name][k] or signal(); return sigs[name][k] end, function() end)
end
sigProp("GuiButton", "Activated"); sigProp("Instance", "DescendantAdded")
roblox.implementMethod("ParticleEmitter", "Emit", function() end)
roblox.implementMethod("Model", "GetPivot", function(m) return m:FindFirstChildWhichIsA("BasePart").CFrame end)
-- scheduler: virtual clock, delays, tweens that finish instantly unless `hold`
local timers, hold = {}, nil
local function delay_(t, f, ...) local a = { ... } table.insert(timers, { at = clock + t, f = function() f(table.unpack(a)) end }) end
local function advance(dt, beat)
	clock += dt
	for i = #timers, 1, -1 do local t = timers[i] if t.at <= clock then table.remove(timers, i) t.f() end end
	if beat then beat(dt) end
end
local Tween = { Create = function(_, i, info, goal) return { Play = function() for k, v in goal do if hold and typeof(v) == "UDim2" then i[k] = i[k]:Lerp(v, hold) else i[k] = v end end end, Cancel = function() end } end }
local CS = { tags = {}, add = {}, rem = {} }
local function sg(t, k) t[k] = t[k] or signal() return t[k] end
CS.GetInstanceAddedSignal = function(_, t) return sg(CS.add, t) end
CS.GetInstanceRemovedSignal = function(_, t) return sg(CS.rem, t) end
CS.GetTagged = function(_, t) return CS.tags[t] or {} end
local heart, render = signal(), signal()
local playerGui = Instance.new("Folder"); playerGui.Name = "PlayerGui"
local player = { UserId = 7, WaitForChild = function() return playerGui end }

local eye = roblox.CFrame.new(0, 5, 0)
roblox.implementMethod("Workspace", "GetServerTimeNow", function() return 1.8e9 + clock end)
local cam = { CFrame = eye }
roblox.implementProperty("Workspace", "CurrentCamera", function() return cam end, function() end)
local wsProxy = Instance.new("Workspace")
local services = { CollectionService = CS, RunService = { Heartbeat = heart, RenderStepped = render }, TweenService = Tween, Players = { LocalPlayer = player } }
local modules, cache = {}, {}
local function node(path, name) return { __path = path, Name = name } end
local shared, client = {}, {}
for _, n in { "Config", "Balance", "Core", "Layout", "Format" } do shared[n] = node(SRC .. "shared/" .. n .. ".luau", n) end
for _, n in { "Ui", "BoardKit", "BoardKinds", "Boards", "Tiles" } do client[n] = node(SRC .. "client/" .. n .. ".luau", n) end
local sharedF = { WaitForChild = function(_, n) return shared[n] end }
services.ReplicatedStorage = { WaitForChild = function() return sharedF end }
local menusCalled = {}
client.Menus = { __mod = { voyage = function() table.insert(menusCalled, "voyage") end, confirm = function(t, b, f) table.insert(menusCalled, t .. "|" .. b) f() end } }
local clientF = { WaitForChild = function(_, n) return client[n] end, FindFirstChild = function(_, n) return client[n] end }
local instProxy = { new = Instance.new }
local req
req = function(m)
	if type(m) == "string" then m = shared[string.match(m, "%w+$")] end
	if m.__mod then return m.__mod end
	if cache[m.__path] then return cache[m.__path] end
	local env = { game = { GetService = function(_, n) return assert(services[n], n) end }, script = { Parent = clientF }, require = req, workspace = wsProxy, warn = warn_, Instance = instProxy,
		task = { spawn = function(f, ...) f(...) end, delay = delay_ }, os = setmetatable({ clock = function() return clock end }, { __index = os }), typeof = typeof }
	for _, k in { "Color3", "Vector3", "Vector2", "UDim", "UDim2", "CFrame", "ColorSequence", "NumberSequence", "NumberSequenceKeypoint", "NumberRange", "Enum" } do env[k] = roblox[k] end
	env.TweenInfo = { new = function() return {} end }
	local fn = luau.load(luau.compile(fs.readFile(m.__path)), { debugName = m.Name, environment = env, injectGlobals = true })
	cache[m.__path] = fn()
	return cache[m.__path]
end
-- folder/workspace parenting: workspace is a table in the stub
local rawNew = Instance.new
instProxy.new = function(c) return rawNew(c) end
local Config, Core = req(shared.Config), req(shared.Core)
local subs = {}
local Ctx = { player = player, state = Core.newState(), lite = { cur = {}, rates = {} }, rt = Core.newRuntime(), room = "office" }
Ctx.on = function(k, f) subs[k] = subs[k] or {} table.insert(subs[k], f) end
Ctx.fire = function(k, d) for _, f in subs[k] or {} do f(d) end end
Ctx.act = function(...) table.insert(acts, { ... }) end
Ctx.root = function() return { Position = roblox.Vector3.new(0, 5, 0) } end
Ctx.where = function() return { room = Ctx.room } end
return {
	roblox = roblox, Ctx = Ctx, Config = Config, Core = Core, req = req, client = client, errors = errors, acts = acts, menusCalled = menusCalled, CS = CS, playerGui = playerGui, ws = wsProxy, 
	step = function(dt) advance(dt, function(d) heart:fire(d) render:fire(d) end) end,
	hold = function(v) hold = v end, heart = heart,
	tag = function(tag, inst) CS.tags[tag] = CS.tags[tag] or {} table.insert(CS.tags[tag], inst) if CS.add[tag] then CS.add[tag]:fire(inst) end end,
	untag = function(tag, inst) table.remove(CS.tags[tag], table.find(CS.tags[tag], inst)) CS.rem[tag]:fire(inst) end,
	click = function(b) b.Activated:fire() end,
	json = function(v) return serde.encode("json", v) end,
	write = fs.writeFile,
}
