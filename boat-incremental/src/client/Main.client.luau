--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Ctx = require(script.Parent:WaitForChild("Ctx")) :: any
local Sync = ReplicatedStorage:WaitForChild("Net"):WaitForChild("Sync") :: RemoteEvent

-- Order matters only for readability; modules talk through Ctx.
for _, name in { "Sounds", "Atmosphere", "Route", "BoatView", "Boards", "Tiles", "Pickups", "FightView", "Hud", "Menus", "Guide" } do
	local ok, err = pcall(function()
		(require(script.Parent:WaitForChild(name)) :: any).start(Ctx)
	end)
	if not ok then
		warn(`[Boat] client module {name} failed: {err}`)
	end
end

Sync.OnClientEvent:Connect(function(kind: string, data: any)
	if kind == "full" then
		Ctx.state = data
		Ctx.rt.dirty = true
		Ctx.ready = true
		Ctx.fire("state", data)
	elseif kind == "lite" then
		Ctx.lite = data
		-- keep the fast fields of the full copy fresh so Core helpers agree with the HUD
		for _, k in { "cur", "piece", "maxPiece", "gauge", "den", "potions", "session" } do
			if data[k] ~= nil then
				Ctx.state[k] = data[k]
			end
		end
		Ctx.rt.friends = data.friends or 0
		Ctx.fire("lite", data)
	elseif kind == "ev" then
		for _, e in data do
			Ctx.fire("ev:" .. e.kind, e.data)
		end
	else
		Ctx.fire(kind, data) -- "leaders", "say"
	end
end)

local lastRoom: string? = nil
local since = 0
RunService.Heartbeat:Connect(function(dt)
	since += dt
	if since < 0.15 then
		return
	end
	since = 0
	local room = Ctx.where().room
	if room ~= lastRoom then
		lastRoom = room
		Ctx.fire("room", room)
	end
end)

Ctx.act("ready")
