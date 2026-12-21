--!strict
--[[ Main (systems) - requires and starts the services in contract order, then runs the join/leave
pipeline. Every service must be started (signals connected) before any player is processed.

Join:  PlotService.assign -> DataService.load (yields) -> LineService.startPlayer -> BuildService.buildAll
       (fires Built per owned pad, no animation) -> PadService.refresh -> PlotService.markReady (Ready)
Leave: PlotService.release (fires Released, clears the plot) -> DataService.finish (final save)
Restart (New Christmas): PlotService.restart(player) tears down and calls the same pipeline again.
]]

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Server = ServerScriptService:WaitForChild("Server")
local Net = require(ReplicatedStorage.Shared.Net)

local ORDER = {
	"DataService",
	"PlotService",
	"WorldService",
	"EconomyService",
	"BuildService",
	"PadService",
	"LineService",
	"UpgradeService",
	"StationService",
	"ElfService",
	"EndingService",
}

local services: { [string]: any } = {}
for _, name in ORDER do
	local m = Server:FindFirstChild(name)
	if m and m:IsA("ModuleScript") then
		local ok, svc = pcall(require, m)
		if ok then
			services[name] = svc
		else
			warn("[Main] failed to require", name, svc)
		end
	else
		warn("[Main] missing service", name)
	end
end
for _, name in ORDER do
	local svc = services[name]
	if svc and type(svc.Start) == "function" then
		local ok, err = pcall(svc.Start)
		if not ok then
			warn("[Main] Start failed:", name, err)
		end
	end
end

local DataService = services.DataService
local PlotService = services.PlotService
local LineService = services.LineService
local BuildService = services.BuildService
local PadService = services.PadService

local function step(name: string, fn: () -> ())
	local ok, err: any = pcall(fn :: any)
	if not ok then
		warn("[Main] " .. name .. " failed:", err)
	end
end

-- Build the player's plot from their loaded state. Also used by PlotService.restart.
local function pipeline(player: Player)
	if not player.Parent then
		return
	end
	step("LineService.startPlayer", function()
		LineService.startPlayer(player)
	end)
	step("BuildService.buildAll", function()
		BuildService.buildAll(player)
	end)
	step("PadService.refresh", function()
		PadService.refresh(player)
	end)
	PlotService.markReady(player)
end

local function onJoin(player: Player)
	local plot = PlotService.assign(player)
	if not plot then
		Net.toast(player, "This server is full of workshops! Try another server.", "warn")
		return
	end
	DataService.load(player)
	if not player.Parent then
		return -- left while loading; onLeave cleans up
	end
	pipeline(player)
end

local function onLeave(player: Player)
	step("PlotService.release", function()
		PlotService.release(player)
	end)
	DataService.finish(player)
end

PlotService.setRestartHandler(pipeline)
Players.PlayerAdded:Connect(onJoin)
Players.PlayerRemoving:Connect(onLeave)
for _, p in Players:GetPlayers() do
	task.spawn(onJoin, p)
end
