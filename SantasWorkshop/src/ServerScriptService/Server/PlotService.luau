--!strict
--[[ PlotService (systems) - six plots in a row along X, one per player.

	PlotService.assign(player) -> Model?      claim a free plot (Main calls this on join)
	PlotService.getPlot(player) -> Model?
	PlotService.getOwner(plot) -> Player?
	PlotService.plotCF(plot) -> CFrame         Origin.CFrame (LookVector -> doors)
	PlotService.toWorld(plot, local: Vector3) -> Vector3
	PlotService.toWorldCF(plot, local: CFrame) -> CFrame
	PlotService.toLocal(plot, world: Vector3) -> Vector3
	PlotService.plots() -> {Model}             all plots, index order
	PlotService.reset(player)                  destroy everything in Built/Pads/Items/Elves
	PlotService.release(player)                reset + free the plot (on leave)
	PlotService.restart(player)                tear down and rebuild from the current state (New Christmas):
	                                           fires Released, then Main's pipeline runs again and fires Ready
	PlotService.isReady(player) -> boolean
	PlotService.teleportHome(player)           put the character at Layout.Spawn
	PlotService.Assigned : Signal(player, plot)
	PlotService.Ready    : Signal(player, plot)   state loaded and plot built (fired by Main)
	PlotService.Released : Signal(player, plot)   plot torn down (leave or restart): drop per-player state
	PlotService.Cleared  : Signal(player, plot)   reset() emptied the plot folders: drop instance caches
	                                              (systems services listen, so callers of reset need not)
workspace.Plots.Plot_<i>: Model, PrimaryPart "Origin" (anchored, invisible, floor centre), attribute
OwnerUserId (0 = free), folders Built, Pads, Items, Elves.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Signal)
local Layout = require(ReplicatedStorage.Shared.Config.Layout)

local PlotService = {}
PlotService.Assigned = Signal.new()
PlotService.Ready = Signal.new()
PlotService.Released = Signal.new()
PlotService.Cleared = Signal.new()

local FOLDERS = { "Built", "Pads", "Items", "Elves" }

local plotList: { Model } = {}
local byPlayer: { [Player]: Model } = {}
local ownerOf: { [Model]: Player } = {}
local ready: { [Player]: boolean } = {}
local restartHandler: ((Player) -> ())? = nil

local function makePlots()
	local root = workspace:FindFirstChild("Plots")
	if not root then
		local f = Instance.new("Folder")
		f.Name = "Plots"
		f.Parent = workspace
		root = f
	end
	local n = Layout.PlotCount
	for i = 1, n do
		local name = "Plot_" .. i
		local plot = (root :: Instance):FindFirstChild(name)
		if not (plot and plot:IsA("Model")) then
			local m = Instance.new("Model")
			m.Name = name
			local origin = Instance.new("Part")
			origin.Name = "Origin"
			origin.Size = Vector3.new(1, 1, 1)
			origin.Transparency = 1
			origin.Anchored = true
			origin.CanCollide = false
			origin.CanQuery = false
			origin.CanTouch = false
			local x = (i - (n + 1) / 2) * Layout.PlotSpacing
			origin.CFrame = CFrame.new(x, 0, 0)
			origin.Parent = m
			m.PrimaryPart = origin
			m.Parent = root
			plot = m
		end
		local pm = plot :: Model
		for _, f in FOLDERS do
			if not pm:FindFirstChild(f) then
				local folder = Instance.new("Folder")
				folder.Name = f
				folder.Parent = pm
			end
		end
		pm:SetAttribute("OwnerUserId", 0)
		pm:SetAttribute("PlotIndex", i)
		plotList[i] = pm
	end
end

function PlotService.plots(): { Model }
	return plotList
end

function PlotService.getPlot(player: Player): Model?
	return byPlayer[player]
end

function PlotService.getOwner(plot: Model): Player?
	return ownerOf[plot]
end

function PlotService.plotCF(plot: Model): CFrame
	local o = plot.PrimaryPart or plot:FindFirstChild("Origin")
	if o and o:IsA("BasePart") then
		return o.CFrame
	end
	return plot:GetPivot()
end

function PlotService.toWorld(plot: Model, p: Vector3): Vector3
	return PlotService.plotCF(plot):PointToWorldSpace(p)
end

function PlotService.toWorldCF(plot: Model, cf: CFrame): CFrame
	return PlotService.plotCF(plot) * cf
end

function PlotService.toLocal(plot: Model, p: Vector3): Vector3
	return PlotService.plotCF(plot):PointToObjectSpace(p)
end

function PlotService.isReady(player: Player): boolean
	return ready[player] == true
end

function PlotService.teleportHome(player: Player)
	local plot = byPlayer[player]
	local char = player.Character
	if not plot or not char then
		return
	end
	local cf = PlotService.plotCF(plot) * Layout.Spawn
	char:PivotTo(cf + Vector3.new(0, 3.5, 0))
end

function PlotService.assign(player: Player): Model?
	local existing = byPlayer[player]
	if existing then
		return existing
	end
	for _, plot in plotList do
		if not ownerOf[plot] then
			ownerOf[plot] = player
			byPlayer[player] = plot
			plot:SetAttribute("OwnerUserId", player.UserId)
			plot:SetAttribute("OwnerName", player.DisplayName)
			player:SetAttribute("PlotIndex", plot:GetAttribute("PlotIndex"))
			PlotService.Assigned:Fire(player, plot)
			if player.Character then
				PlotService.teleportHome(player)
			end
			return plot
		end
	end
	warn("[PlotService] no free plot for", player.Name)
	return nil
end

function PlotService.reset(player: Player)
	local plot = byPlayer[player]
	if not plot then
		return
	end
	for _, f in FOLDERS do
		local folder = plot:FindFirstChild(f)
		if folder then
			folder:ClearAllChildren()
		end
	end
	PlotService.Cleared:Fire(player, plot)
end

-- Mark the plot ready (Main, after buildAll) and tell everyone.
function PlotService.markReady(player: Player)
	local plot = byPlayer[player]
	if not plot then
		return
	end
	ready[player] = true
	PlotService.Ready:Fire(player, plot)
end

local function teardown(player: Player)
	local plot = byPlayer[player]
	if not plot then
		return
	end
	ready[player] = nil
	PlotService.Released:Fire(player, plot)
end

function PlotService.release(player: Player)
	local plot = byPlayer[player]
	if not plot then
		return
	end
	teardown(player)
	PlotService.reset(player)
	ownerOf[plot] = nil
	byPlayer[player] = nil
	ready[player] = nil
	plot:SetAttribute("OwnerUserId", 0)
	plot:SetAttribute("OwnerName", nil)
end

-- Main registers the join pipeline so restart can rebuild without circular requires.
function PlotService.setRestartHandler(fn: (Player) -> ())
	restartHandler = fn
end

function PlotService.restart(player: Player)
	if not byPlayer[player] then
		return
	end
	teardown(player)
	PlotService.reset(player)
	if restartHandler then
		task.spawn(restartHandler, player)
	end
end

function PlotService.Start()
	makePlots()
	local function hookCharacter(player: Player)
		player.CharacterAdded:Connect(function(char)
			-- wait for the root so PivotTo moves the whole rig
			char:WaitForChild("HumanoidRootPart", 5)
			task.wait()
			PlotService.teleportHome(player)
		end)
	end
	Players.PlayerAdded:Connect(hookCharacter)
	for _, p in Players:GetPlayers() do
		hookCharacter(p)
	end
end

return PlotService
