--!strict
--[[ Net (systems)
Creates (server) or waits for (client) the RemoteEvents in ReplicatedStorage.Net.

server -> client
	Net.State        (snapshot: State)                 full player state, rising serial
	Net.Toast        (text: string, kind: string?)     kind: "info" | "good" | "warn"
	Net.Payout       (worldPos: Vector3, amount: number)
	Net.Fx           (cue: string, ...args)            gameplay/ui cues, e.g. "PadBought", padId, pos
	Net.Ending       (phase: string, ...args)
client -> server (always validated server-side: owner, distance, rate limit)
	Net.Action       (name: string, ...args)           gameplay jobs (StationService)
	Net.BuyUpgrade   (machineId: string)               UpgradeService
	Net.NewChristmas ()                                EndingService

Gameplay adds new cues inside Fx or Action, not new remotes (see CONTRACT.md).
Requiring this module on the client yields until the server has created the remotes.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NAMES = { "State", "Toast", "Payout", "Fx", "Ending", "Action", "BuyUpgrade", "NewChristmas" }

local folder: Instance
if RunService:IsServer() then
	local existing = ReplicatedStorage:FindFirstChild("Net")
	if existing then
		folder = existing
	else
		local f = Instance.new("Folder")
		f.Name = "Net"
		f.Parent = ReplicatedStorage
		folder = f
	end
	for _, name in NAMES do
		if not folder:FindFirstChild(name) then
			local r = Instance.new("RemoteEvent")
			r.Name = name
			r.Parent = folder
		end
	end
else
	folder = ReplicatedStorage:WaitForChild("Net")
end

local function get(name: string): RemoteEvent
	local r = if RunService:IsServer() then folder:FindFirstChild(name) else folder:WaitForChild(name)
	assert(r and r:IsA("RemoteEvent"), "Net: no remote " .. name)
	return r
end

local Net = {
	NAMES = NAMES,
	get = get,
	State = get("State"),
	Toast = get("Toast"),
	Payout = get("Payout"),
	Fx = get("Fx"),
	Ending = get("Ending"),
	Action = get("Action"),
	BuyUpgrade = get("BuyUpgrade"),
	NewChristmas = get("NewChristmas"),
}

-- Convenience for server code: Net.toast(player, "Not enough money", "warn")
function Net.toast(player: Player, text: string, kind: string?)
	Net.Toast:FireClient(player, text, kind or "info")
end

return Net
