--!strict
--[[ BuildService (systems) - makes bought things appear on the plot (Layout.Builds).

	BuildService.build(player, padId, animate) -> {Instance}   idempotent; animate = rise 0.6 s + sparkle + Pop
	BuildService.buildAll(player)                              on load: owned pads in Catalog order, no animation
	BuildService.getModel(player, name) -> Model?              built instance by entry name ("Sorter", "Bay_Red",
	                                                           "Sleigh_Red", "TurnGate", "Dropper", "Tube1", ...)
	BuildService.getBuilt(player, padId) -> {Instance}
	BuildService.isBuilt(player, padId) -> boolean
	BuildService.hasUnlock(player, unlock) -> boolean          e.g. "ChuteBlue" (from Catalog.Upgrades[*][i].unlock)
	BuildService.onUpgraded(player, machineId, level)          UpgradeService calls this (unlock builds, reveals)
	BuildService.Built : Signal(player, padId, instances)      fired for every pad build, even with no instances
Built instances: plot.Built/<name>, attributes PadId and BuildName. Entries with `untilOwned` are skipped
or removed once that pad is owned; `hidden` part groups stay invisible until their pad/unlock.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Signal = require(ReplicatedStorage.Shared.Signal)
local Util = require(ReplicatedStorage.Shared.Util)
local AssetLib = require(ReplicatedStorage.Shared.AssetLib)
local Layout = require(ReplicatedStorage.Shared.Config.Layout)
local DataService = require(ServerScriptService.Server.DataService)
local PlotService = require(ServerScriptService.Server.PlotService)
local Builders = ServerStorage.Builders
local Fx = require(Builders.Fx)
local Tube = require(Builders.Tube)

local Sounds: any = Util.optionalRequire(ReplicatedStorage.Shared, "Sounds")

type BuildEntry = Layout.BuildEntry

type Record = {
	byPad: { [string]: { Instance } },
	byName: { [string]: Instance },
	hidden: { { model: Model, entry: BuildEntry } },
	untilOwned: { { inst: Instance, pad: string } },
	unlocks: { [string]: boolean },
}

local BuildService = {}
BuildService.Built = Signal.new()

local records: { [Player]: Record } = {}

local function record(player: Player): Record
	local r = records[player]
	if not r then
		r = { byPad = {}, byName = {}, hidden = {}, untilOwned = {}, unlocks = {} }
		records[player] = r
	end
	return r :: Record
end

local function playSound(name: string, at: Vector3)
	if Sounds and type(Sounds.play) == "function" then
		pcall(Sounds.play, name, at)
	end
end

---------------------------------------------------------------- unlocks

-- Which unlock an upgrade entry grants: explicit `unlock`, else inferred from the name.
local function unlockOf(entry: any): string?
	if type(entry) ~= "table" then
		return nil
	end
	if type(entry.unlock) == "string" then
		return entry.unlock
	end
	local name = if type(entry.name) == "string" then string.lower(entry.name) else ""
	if string.find(name, "blue chute", 1, true) then
		return "ChuteBlue"
	elseif string.find(name, "gold chute", 1, true) then
		return "ChuteGold"
	end
	return nil
end
BuildService.unlockOf = unlockOf

local function levelOf(state: DataService.State, machineId: string): number
	local lv = state.levels[machineId]
	if lv == nil then
		return if machineId == "Dropper" then 1 else 0
	end
	return lv
end

function BuildService.hasUnlock(player: Player, unlock: string): boolean
	local state = DataService.get(player)
	if not state then
		return false
	end
	local ups = Util.catalog().Upgrades or {}
	for machineId, list in ups do
		if type(list) == "table" then
			for i = 1, math.min(levelOf(state, machineId), #list) do
				if unlockOf(list[i]) == unlock then
					return true
				end
			end
		end
	end
	return false
end

---------------------------------------------------------------- placing

local function groupSatisfied(player: Player, state: DataService.State?, g: Layout.Hidden): boolean
	if g.untilPad and not (state and state.owned[g.untilPad]) then
		return false
	end
	if g.untilUnlock and not BuildService.hasUnlock(player, g.untilUnlock) then
		return false
	end
	return true
end

local function applyHidden(player: Player, model: Model, entry: BuildEntry, animate: boolean)
	local state = DataService.get(player)
	for _, g in (entry.hidden or {}) :: { Layout.Hidden } do
		local show = groupSatisfied(player, state, g)
		local key = "Shown_" .. table.concat(g.parts, "_")
		local was = model:GetAttribute(key)
		if was ~= show then
			AssetLib.setPartsVisible(model, g.parts, show)
			model:SetAttribute(key, show)
			if show and animate and was == false then
				for _, partName in g.parts do
					for _, p in AssetLib.parts(model, partName) do
						Fx.fadeIn(p, 0.5)
					end
				end
				Fx.sparkle(model:GetPivot().Position + Vector3.new(0, 6, 0), 4, 12)
			end
		end
	end
end

local function refreshHidden(player: Player, animate: boolean)
	local r = record(player)
	for _, h in r.hidden do
		if h.model.Parent then
			applyHidden(player, h.model, h.entry, animate)
		end
	end
end

local function alignModel(r: Record, model: Model, entry: BuildEntry, plotCF: CFrame)
	local al = entry.align
	if not al then
		return
	end
	local from: Vector3
	if al.anchor then
		local lp = AssetLib.anchorLocal(model, al.anchor)
		if not lp then
			return -- art has no such anchor yet: keep the Layout cf
		end
		from = AssetLib.anchor(model, al.anchor).Position
	else
		from = model:GetPivot().Position
	end
	local target: Vector3
	if al.to then
		target = plotCF:PointToWorldSpace(al.to)
	elseif al.toModel then
		local other = r.byName[al.toModel]
		if not other then
			return
		end
		if al.toAnchor then
			if not AssetLib.anchorLocal(other, al.toAnchor) then
				return
			end
			target = AssetLib.anchor(other, al.toAnchor).Position
		else
			target = (other :: any):GetPivot().Position
		end
	else
		return
	end
	if al.offset then
		target += plotCF:VectorToWorldSpace(al.offset)
	end
	local delta = plotCF:VectorToObjectSpace(target - from)
	if al.axes ~= "XYZ" then
		delta = Vector3.new(delta.X, 0, delta.Z)
	end
	model:PivotTo(model:GetPivot() + plotCF:VectorToWorldSpace(delta))
end

local function makeEntry(player: Player, plot: Model, padId: string, entry: BuildEntry, animate: boolean, index: number): Instance?
	local r = record(player)
	local plotCF = PlotService.plotCF(plot)
	local builtFolder = plot:FindFirstChild("Built") :: Instance
	local name = entry.name or entry.model or entry.tube or padId
	if r.byName[name] then
		return nil -- already there
	end
	local inst: Instance
	if entry.tube then
		local m = Tube.build(entry.tube, plotCF, name)
		m:SetAttribute("PadId", padId)
		m:SetAttribute("BuildName", name)
		m.Parent = builtFolder
		if animate then
			Fx.fadeIn(m, 0.6)
		end
		inst = m
	else
		assert(entry.set and entry.model, "BuildEntry needs set/model or tube: " .. name)
		local m = AssetLib.spawn(entry.set, entry.model)
		m.Name = name
		m:SetAttribute("PadId", padId)
		m:SetAttribute("BuildName", name)
		m:PivotTo(plotCF * (entry.cf or CFrame.new()))
		alignModel(r, m, entry, plotCF)
		if entry.upgrade then
			m:SetAttribute("UpgradeMachine", entry.upgrade)
		end
		if entry.hidden then
			table.insert(r.hidden, { model = m, entry = entry })
			applyHidden(player, m, entry, false)
		end
		local final = m:GetPivot()
		m.Parent = builtFolder
		if animate then
			Fx.rise(m, final, 0.6)
			if index <= 6 or index % 8 == 0 then
				Fx.sparkle(final.Position + Vector3.new(0, 0.3, 0), 6, 20)
			end
		end
		inst = m
	end
	r.byName[name] = inst
	if entry.untilOwned then
		table.insert(r.untilOwned, { inst = inst, pad = entry.untilOwned })
	end
	return inst
end

-- Remove instances that only live until `padId` is owned (end chutes, sell bins).
local function removeSuperseded(player: Player, padId: string, animate: boolean)
	local r = record(player)
	for i = #r.untilOwned, 1, -1 do
		local u = r.untilOwned[i]
		if u.pad == padId then
			table.remove(r.untilOwned, i)
			for n, inst in r.byName do
				if inst == u.inst then
					r.byName[n] = nil
				end
			end
			if animate and u.inst:IsA("Model") then
				Fx.sparkle(u.inst:GetPivot().Position, 5, 15)
			end
			u.inst:Destroy()
		end
	end
end

local function buildList(player: Player, plot: Model, padId: string, list: { BuildEntry }, animate: boolean): { Instance }
	local state = DataService.get(player)
	local made = {}
	for i, entry in list do
		if entry.untilOwned and state and state.owned[entry.untilOwned] then
			continue
		end
		local ok, inst = pcall(makeEntry, player, plot, padId, entry, animate, i)
		if not ok then
			warn("[BuildService] failed", padId, entry.name, inst)
		elseif inst then
			table.insert(made, inst)
		end
	end
	return made
end

function BuildService.build(player: Player, padId: string, animate: boolean): { Instance }
	local plot = PlotService.getPlot(player)
	if not plot then
		return {}
	end
	local r = record(player)
	local existing = r.byPad[padId]
	if existing then
		local alive = true
		for _, inst in existing do
			if not inst.Parent then
				alive = false
				break
			end
		end
		if alive then
			return existing
		end
		r.byPad[padId] = nil -- destroyed behind our back: build again
	end
	local list = Layout.Builds[padId]
	if not list then
		warn("[BuildService] no Layout.Builds for pad", padId)
		list = {}
	end
	local made = buildList(player, plot, padId, list :: { BuildEntry }, animate)
	r.byPad[padId] = made
	removeSuperseded(player, padId, animate)
	refreshHidden(player, animate)
	if animate then
		local pos = Layout.Pads[padId]
		playSound("Pop", if pos then PlotService.toWorld(plot, pos) else PlotService.plotCF(plot).Position)
	end
	BuildService.Built:Fire(player, padId, made)
	return made
end

local function buildUnlock(player: Player, unlock: string, animate: boolean)
	local r = record(player)
	if r.unlocks[unlock] then
		return
	end
	r.unlocks[unlock] = true
	local plot = PlotService.getPlot(player)
	local list = Layout.UnlockBuilds[unlock]
	if plot and list then
		buildList(player, plot, "unlock:" .. unlock, list, animate)
	end
end

function BuildService.onUpgraded(player: Player, machineId: string, level: number)
	local list = (Util.catalog().Upgrades or {})[machineId]
	local entry = type(list) == "table" and list[level]
	local unlock = unlockOf(entry)
	if unlock then
		buildUnlock(player, unlock, true)
	end
	refreshHidden(player, true)
end

-- Pads in Catalog order (`order` field, then list order), then owned pads the Catalog does not list.
local function padOrder(state: DataService.State): { string }
	local out, seen = {}, {}
	local pads = Util.catalog().Pads or {}
	local list = {}
	for i, p in pads do
		if type(p) == "table" and type(p.id) == "string" then
			table.insert(list, { id = p.id, order = if type(p.order) == "number" then p.order else i, i = i })
		end
	end
	table.sort(list, function(a, b)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.i < b.i
	end)
	for _, p in list do
		if state.owned[p.id] and not seen[p.id] then
			seen[p.id] = true
			table.insert(out, p.id)
		end
	end
	local extra = {}
	for id in state.owned do
		if not seen[id] then
			table.insert(extra, id)
		end
	end
	table.sort(extra)
	for _, id in extra do
		table.insert(out, id)
	end
	return out
end

function BuildService.buildAll(player: Player)
	local state = DataService.get(player)
	if not state then
		return
	end
	for _, padId in padOrder(state) do
		BuildService.build(player, padId, false)
	end
	local ups = Util.catalog().Upgrades or {}
	for machineId, list in ups do
		if type(list) == "table" then
			for i = 1, math.min(levelOf(state, machineId), #list) do
				local u = unlockOf(list[i])
				if u then
					buildUnlock(player, u, false)
				end
			end
		end
	end
	refreshHidden(player, false)
end

function BuildService.getModel(player: Player, name: string): Model?
	local r = records[player]
	local inst = r and r.byName[name]
	if inst and inst:IsA("Model") and inst.Parent then
		return inst
	end
	return nil
end

function BuildService.getBuilt(player: Player, padId: string): { Instance }
	local r = records[player]
	return (r and r.byPad[padId]) or {}
end

function BuildService.isBuilt(player: Player, padId: string): boolean
	local r = records[player]
	return r ~= nil and r.byPad[padId] ~= nil
end

function BuildService.Start()
	PlotService.Released:Connect(function(player: Player)
		records[player] = nil
	end)
	PlotService.Cleared:Connect(function(player: Player)
		records[player] = nil
	end)
end

return BuildService
