--!strict
-- Shared client context: latest state from the server, a tiny event bus, and helpers.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Core = require(Shared:WaitForChild("Core")) :: any
local Layout = require(Shared:WaitForChild("Layout")) :: any

local Net = ReplicatedStorage:WaitForChild("Net")
local Act = Net:WaitForChild("Act") :: RemoteEvent

local Ctx = {}
Ctx.player = Players.LocalPlayer
Ctx.state = Core.newState() :: any -- full state, replaced on "state"
Ctx.lite = { cur = {}, rates = {}, piece = 0 } :: any -- fast-changing slice, replaced on "lite" (about 5 per second)
Ctx.rt = Core.newRuntime() :: any -- lets read-only Core helpers run here
Ctx.ready = false
Ctx.sailing = false -- set by BoatView while riding

local subs: { [string]: { (any) -> () } } = {}
-- kinds: "state", "lite", "room" (room id or nil), and "ev:<kind>" for every Core event
function Ctx.on(kind: string, fn: (any) -> ())
	subs[kind] = subs[kind] or {}
	table.insert(subs[kind], fn)
end
function Ctx.fire(kind: string, data: any?)
	for _, fn in subs[kind] or {} do
		task.spawn(fn, data)
	end
end

function Ctx.act(name: string, a: any?, b: any?)
	Act:FireServer(name, a, b)
end

function Ctx.root(): BasePart?
	local char = Ctx.player.Character
	return char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Same shape as Layout.locate, for the local character.
function Ctx.where(): any
	local root = Ctx.root()
	if not root then
		return { room = nil, x = 0, z = 0, y = 0, piece = 0 }
	end
	local p = root.Position
	return Layout.locate(p.X, p.Y - 3, p.Z)
end

function Ctx.cur(name: string): number
	return Ctx.lite.cur[name] or 0
end

function Ctx.stats(): { [string]: number }
	return Core.stats(Ctx.state, Ctx.rt)
end

return Ctx
