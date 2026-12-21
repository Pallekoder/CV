--!strict
--[[ UpgradeService (systems) - machine upgrades (Catalog.Upgrades), bought on the machine itself.

	UpgradeService.level(player, machineId) -> number      Dropper starts at 1 (= base), others at 0
	UpgradeService.maxLevel(machineId) -> number
	UpgradeService.nextUpgrade(player, machineId) -> any?  the next Catalog entry, nil when maxed
	UpgradeService.current(player, machineId) -> any?      the last bought entry
	UpgradeService.buy(player, machineId) -> (boolean, string?)
	UpgradeService.machineModel(player, machineId) -> Model?
	UpgradeService.Upgraded : Signal(player, machineId, level)
Remote Net.BuyUpgrade(machineId) is validated: string id known to the Catalog, rate limit 0.3 s, machine
built (its pad owned), player within 40 studs of the machine, not maxed, money.
Upgradable machine models (Layout.UpgradeMachines) carry attribute UpgradeMachine. A ClickDetector named
"Upgrade" goes on the model itself (click = "model": Dropper, Belt2) or on a small UpgradeSign next to it
(click = "sign": Sorter, Loader, whose own parts are job buttons). Signs show "Lv n" in their SurfaceGui.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Signal = require(ReplicatedStorage.Shared.Signal)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local Layout = require(ReplicatedStorage.Shared.Config.Layout)
local DataService = require(ServerScriptService.Server.DataService)
local PlotService = require(ServerScriptService.Server.PlotService)
local EconomyService = require(ServerScriptService.Server.EconomyService)
local BuildService = require(ServerScriptService.Server.BuildService)
local PadService = require(ServerScriptService.Server.PadService)
local Builders = ServerStorage.Builders
local UpgradeSign = require(Builders.UpgradeSign)
local Fx = require(Builders.Fx)

local Sounds: any = Util.optionalRequire(ReplicatedStorage.Shared, "Sounds")

local MAX_DISTANCE = 40
local RATE = 0.3

local UpgradeService = {}
UpgradeService.Upgraded = Signal.new()

local TITLES = { Dropper = "Toy Dropper", WrapBelt = "Wrapping Belt", Sorter = "Sorter", Loader = "Loading Bays" }

local function list(machineId: string): { any }?
	local ups = Util.catalog().Upgrades
	local l = type(ups) == "table" and ups[machineId]
	return if type(l) == "table" then l else nil
end

function UpgradeService.level(player: Player, machineId: string): number
	local state = DataService.get(player)
	local lv = state and state.levels[machineId]
	if lv == nil then
		return if machineId == "Dropper" then 1 else 0
	end
	return lv
end

function UpgradeService.maxLevel(machineId: string): number
	local l = list(machineId)
	return if l then #l else 0
end

function UpgradeService.current(player: Player, machineId: string): any
	local l = list(machineId)
	local lv = UpgradeService.level(player, machineId)
	return l and l[lv]
end

function UpgradeService.nextUpgrade(player: Player, machineId: string): any
	local l = list(machineId)
	if not l then
		return nil
	end
	return l[UpgradeService.level(player, machineId) + 1]
end

function UpgradeService.machineModel(player: Player, machineId: string): Model?
	local info = Layout.UpgradeMachines[machineId]
	if not info then
		return nil
	end
	return BuildService.getModel(player, info.model)
end

local signs: { [Player]: { [string]: Model } } = {}

local function updateSign(player: Player, machineId: string)
	local s = signs[player] and signs[player][machineId]
	if not s then
		return
	end
	local board = s:FindFirstChild("Board")
	local gui = board and board:FindFirstChild("SignGui")
	local lvl = gui and gui:FindFirstChild("Level")
	if lvl and lvl:IsA("TextLabel") then
		local maxed = UpgradeService.nextUpgrade(player, machineId) == nil
		lvl.Text = (TITLES[machineId] or machineId)
			.. "  Lv "
			.. UpgradeService.level(player, machineId)
			.. (if maxed then " (max)" else "")
	end
end

-- Attach the ClickDetector / sign once the machine is built.
local function attach(player: Player, machineId: string)
	local info = Layout.UpgradeMachines[machineId]
	local model = UpgradeService.machineModel(player, machineId)
	local plot = PlotService.getPlot(player)
	if not info or not model or not plot then
		return
	end
	model:SetAttribute("UpgradeMachine", machineId)
	model:SetAttribute("UpgradeLevel", UpgradeService.level(player, machineId))
	if info.click == "sign" then
		signs[player] = signs[player] or {}
		local old = signs[player][machineId]
		if not old or not old.Parent then
			local cf = PlotService.plotCF(plot) * (info.sign or CFrame.new())
			local sign = UpgradeSign.build(cf, machineId, TITLES[machineId] or machineId)
			sign.Parent = plot:FindFirstChild("Built")
			signs[player][machineId] = sign
		end
		updateSign(player, machineId)
	elseif not model:FindFirstChild("Upgrade") then
		local cd = Instance.new("ClickDetector")
		cd.Name = "Upgrade"
		cd.MaxActivationDistance = MAX_DISTANCE
		cd.Parent = model
	end
end

local function isOwnedMachine(player: Player, machineId: string): boolean
	local info = Layout.UpgradeMachines[machineId]
	local state = DataService.get(player)
	return info ~= nil and state ~= nil and state.owned[info.pad] == true
end

function UpgradeService.buy(player: Player, machineId: string): (boolean, string?)
	if not list(machineId) then
		return false, "unknown machine"
	end
	if not isOwnedMachine(player, machineId) then
		return false, "machine not built"
	end
	local up = UpgradeService.nextUpgrade(player, machineId)
	if not up then
		return false, "maxed"
	end
	local price = tonumber(up.price) or 0
	if not EconomyService.trySpend(player, price) then
		return false, "money"
	end
	local newLevel = UpgradeService.level(player, machineId) + 1
	DataService.update(player, function(s)
		s.levels[machineId] = newLevel
	end)
	local model = UpgradeService.machineModel(player, machineId)
	if model then
		model:SetAttribute("UpgradeLevel", newLevel)
		local pos = model:GetPivot().Position
		Fx.sparkle(pos + Vector3.new(0, 4, 0), 8, 30)
		if Sounds and type(Sounds.play) == "function" then
			pcall(Sounds.play, "Chime", pos)
		end
	end
	updateSign(player, machineId)
	BuildService.onUpgraded(player, machineId, newLevel)
	UpgradeService.Upgraded:Fire(player, machineId, newLevel)
	Net.toast(player, tostring(up.name or "Upgrade") .. " bought!", "good")
	Net.Fx:FireClient(player, "Upgraded", machineId, newLevel)
	PadService.refresh(player)
	return true, nil
end

local function onRemote(player: Player, machineId: any)
	if type(machineId) ~= "string" or #machineId > 40 then
		return
	end
	if not Util.rateLimit(player, "BuyUpgrade", RATE) then
		return
	end
	if not PlotService.isReady(player) or not list(machineId) then
		return
	end
	local model = UpgradeService.machineModel(player, machineId)
	if not model then
		return
	end
	if not Util.withinDistance(player, model:GetPivot().Position, MAX_DISTANCE + 10) then
		Net.toast(player, "Walk closer to the machine to upgrade it", "warn")
		return
	end
	local ok, why = UpgradeService.buy(player, machineId)
	if not ok then
		if why == "money" then
			local up = UpgradeService.nextUpgrade(player, machineId)
			Net.toast(player, "Not enough money for " .. tostring(up and up.name or "that upgrade"), "warn")
		elseif why == "maxed" then
			Net.toast(player, "Fully upgraded!", "info")
		end
	end
end

function UpgradeService.Start()
	Net.BuyUpgrade.OnServerEvent:Connect(onRemote)
	BuildService.Built:Connect(function(player: Player, padId: string)
		for machineId, info in Layout.UpgradeMachines do
			if info.pad == padId then
				attach(player, machineId)
			end
		end
	end)
	PlotService.Released:Connect(function(player: Player)
		signs[player] = nil
	end)
	PlotService.Cleared:Connect(function(player: Player)
		signs[player] = nil
	end)
end

return UpgradeService
