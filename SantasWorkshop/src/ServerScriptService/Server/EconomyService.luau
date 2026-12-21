--!strict
--[[ EconomyService (systems) - money in and out. Everything goes through DataService.update.

	EconomyService.add(player, amount, worldPos?)      +money and +totalEarned; fires Net.Payout(worldPos, amount)
	                                                   to the owner when worldPos is given
	EconomyService.trySpend(player, amount) -> boolean
	EconomyService.money(player) -> number
	EconomyService.canAfford(player, amount) -> boolean
	EconomyService.Earned : Signal(player, amount, worldPos?)
	EconomyService.Spent  : Signal(player, amount)
Amounts are rounded to whole dollars; non-finite or negative amounts are ignored.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Signal = require(ReplicatedStorage.Shared.Signal)
local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(ReplicatedStorage.Shared.Util)
local DataService = require(ServerScriptService.Server.DataService)

local EconomyService = {}
EconomyService.Earned = Signal.new()
EconomyService.Spent = Signal.new()

function EconomyService.money(player: Player): number
	local s = DataService.get(player)
	return if s then s.money else 0
end

function EconomyService.canAfford(player: Player, amount: number): boolean
	return EconomyService.money(player) >= amount
end

function EconomyService.add(player: Player, amount: number, worldPos: Vector3?)
	if not Util.isFinite(amount) or amount <= 0 then
		return
	end
	amount = math.floor(amount + 0.5)
	if amount <= 0 or not DataService.get(player) then
		return
	end
	DataService.update(player, function(s)
		s.money += amount
		s.totalEarned += amount
	end)
	if worldPos then
		Net.Payout:FireClient(player, worldPos, amount)
	end
	EconomyService.Earned:Fire(player, amount, worldPos)
end

function EconomyService.trySpend(player: Player, amount: number): boolean
	if not Util.isFinite(amount) or amount < 0 then
		return false
	end
	amount = math.floor(amount + 0.5)
	local s = DataService.get(player)
	if not s or s.money < amount then
		return false
	end
	if amount > 0 then
		DataService.update(player, function(st)
			st.money -= amount
		end)
		EconomyService.Spent:Fire(player, amount)
	end
	return true
end

function EconomyService.Start() end

return EconomyService
