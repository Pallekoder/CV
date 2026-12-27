-- mini Roblox client: virtual clock, scheduler, signals, services
local roblox = require("@lune/roblox"); local luau = require("@lune/luau"); local fs = require("@lune/fs"); local task_ = require("@lune/task")
local ROOT = "/home/user/CV/boat-incremental/src/"
local H = { now = 100, errors = {}, sounds = {}, acts = {}, emits = 0 }
local Instance = roblox.Instance
local function signal()
  local s = { fns = {} }
  function s.Connect(self, f) table.insert(self.fns, f); return { Disconnect = function() end } end
  function s.fire(self, ...) for _, f in self.fns do local ok, e = xpcall(f, function(m) return tostring(m) .. "\n" .. debug.traceback() end, ...); if not ok then table.insert(H.errors, e); if #H.errors < 6 then print("ERR", e) end end end end
  return s
end
H.signal = signal
local sig = setmetatable({}, { __mode = "k" })
local function sigOf(i, n) sig[i] = sig[i] or {}; sig[i][n] = sig[i][n] or signal(); return sig[i][n] end
for _, p in { { "GuiButton", "Activated" }, { "Instance", "DescendantAdded" } } do
  roblox.implementProperty(p[1], p[2], function(i) return sigOf(i, p[2]) end, function() end)
end
H.sigOf = sigOf
roblox.implementMethod("ParticleEmitter", "Emit", function(_, n) H.emits += n end)
roblox.implementMethod("Sound", "Play", function(s) table.insert(H.sounds, { s.SoundId, s.PlaybackSpeed, s.Volume }) end)
roblox.implementMethod("Instance", "WaitForChild", function(i, n) return i:FindFirstChild(n) or error("no child " .. n) end)
for _, n in { "AssemblyLinearVelocity", "AssemblyAngularVelocity" } do roblox.implementProperty("BasePart", n, function() return roblox.Vector3.new() end, function() end) end
for _, n in { "FillBlock", "FillBall", "FillCylinder", "FillWedge", "FillRegion", "Clear" } do pcall(function() roblox.implementMethod("Terrain", n, function() end) end) end
-- scheduler
local queue = {}
local T = {}
local function resume(co, ...) local ok, e = coroutine.resume(co, ...); if not ok then table.insert(H.errors, tostring(e)); print("ERR", e, debug.traceback(co)) end end
function T.wait(t) local co = coroutine.running(); table.insert(queue, { at = H.now + math.max(t or 0, 0.001), co = co }); coroutine.yield(); return t end
function T.spawn(f, ...) local co = coroutine.create(f); resume(co, ...); return co end
function T.defer(f, ...) return T.spawn(f, ...) end
function T.delay(t, f, ...) local a = { ... }; return T.spawn(function() T.wait(t); f(table.unpack(a)) end) end
local dm = Instance.new("DataModel")
local ws = dm:GetService("Workspace")
local terrain = Instance.new("Terrain"); terrain.Parent = ws
pcall(function() roblox.implementProperty("Workspace", "Terrain", function() return terrain end) end)
local cam = Instance.new("Camera"); cam.Parent = ws
roblox.implementProperty("Workspace", "CurrentCamera", function() return cam end)
H.cam, H.ws, H.terrain, H.lighting, H.sound = cam, ws, terrain, Instance.new("Folder"), Instance.new("Folder")
H.lighting = dm:GetService("Lighting")
H.sound = dm:GetService("SoundService")
local run = { PreSimulation = signal(), Heartbeat = signal(), RenderStepped = signal() }
H.run = run
H.input = signal()
local tagSig, tagged = {}, {}
local cs = {
  GetTagged = function(_, t) return table.clone(tagged[t] or {}) end,
  GetInstanceAddedSignal = function(_, t) tagSig["+" .. t] = tagSig["+" .. t] or signal(); return tagSig["+" .. t] end,
  GetInstanceRemovedSignal = function(_, t) tagSig["-" .. t] = tagSig["-" .. t] or signal(); return tagSig["-" .. t] end,
}
function H.tag(i, t) tagged[t] = tagged[t] or {}; table.insert(tagged[t], i); if tagSig["+" .. t] then tagSig["+" .. t]:fire(i) end end
function H.untag(i, t) table.remove(tagged[t], table.find(tagged[t], i)); if tagSig["-" .. t] then tagSig["-" .. t]:fire(i) end end
local tweens = {}
local ts = { Create = function(_, i, info, goal) return { Play = function() table.insert(tweens, { i = i, at = H.now + info.Time, goal = goal }) end } end }
local gui = Instance.new("Folder"); gui.Name = "PlayerGui"
H.gui = gui
local char = Instance.new("Model"); char.Name = "Me"
local hrp = Instance.new("Part"); hrp.Name = "HumanoidRootPart"; hrp.Size = roblox.Vector3.new(2, 2, 1); hrp.CFrame = roblox.CFrame.new(0, 3, 0); hrp.Parent = char
local hum = Instance.new("Humanoid"); hum.Parent = char
hum.Health = 100
hrp.Position = hrp.CFrame.Position; char.Parent = ws
H.hrp, H.hum = hrp, hum
local player = { Character = char, WaitForChild = function(_, n) return gui end, GetNetworkPing = function() return 0 end }
local net = {}
local shared = { kind = "folder", dir = "shared/" }
local client = { kind = "folder", dir = "client/" }
for _, f in { shared, client } do f.WaitForChild = function(self, n) return { module = self.dir .. n } end end
local services = {
  Players = { LocalPlayer = player }, RunService = run, CollectionService = cs, TweenService = ts, Lighting = H.lighting, SoundService = H.sound,
  UserInputService = { InputBegan = H.input },
  ReplicatedStorage = { WaitForChild = function(_, n)
    if n == "Shared" then return shared end
    return { WaitForChild = function() return { FireServer = function(_, ...) table.insert(H.acts, { ... }) end } end }
  end },
}
local cache = {}
local env = {}
for k, v in roblox do env[k] = v end
env.Enum, env.Instance = roblox.Enum, Instance; env.TweenInfo = { new = function(t) return { Time = t or 1 } end }
env.game = { GetService = function(_, n) return services[n] or error("service " .. n) end }
env.workspace, env.task = ws, T
env.os = { clock = function() return H.now end, time = os.time }
env.warn = function(...) print("WARN", ...); table.insert(H.errors, "warn") end
env.script = { Parent = client }
function H.require(m)
  local p = if type(m) == "table" then m.module else "shared/" .. string.gsub(m, "^%./", "")
  if cache[p] then return cache[p] end
  local e = table.clone(env); e.require = H.require
  if string.find(p, "^server/") then e.script = { Parent = { WaitForChild = function(_, n) return { module = "server/" .. n } end } } end
  local fn = luau.load(luau.compile(fs.readFile(ROOT .. p .. ".luau")), { debugName = p, environment = e })
  cache[p] = fn(); return cache[p]
end
function H.step(dt)
  H.now += dt; H.hrp.Position = H.hrp.CFrame.Position
  run.PreSimulation:fire(dt)
  H.hrp.Position = H.hrp.CFrame.Position; if H.physics then H.physics(dt) end
  for i = #queue, 1, -1 do local q = queue[i]; if q.at <= H.now then table.remove(queue, i); resume(q.co) end end
  for i = #tweens, 1, -1 do local t = tweens[i]; if t.at <= H.now then table.remove(tweens, i); for k, v in t.goal do t.i[k] = v end end end
  run.Heartbeat:fire(dt)
end
H.roblox = roblox
return H
