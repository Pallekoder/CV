--!strict
--[[ PadService (systems) - the round green purchase pads.

	PadService.refresh(player)              re-evaluate visible pads (call after counters/levels change)
	PadService.visiblePads(player) -> {string}
	PadService.requirementsMet(player, padId) -> boolean
	PadService.padInfo(padId) -> any?       the Catalog.Pads entry
	PadService.tryBuy(player, padId) -> (boolean, string?)
	PadService.Bought : Signal(player, padId)
A pad is shown when it is not owned and its Catalog `requires` are met ({owned = {...}, levels = {...},
counters = {...}}, all >=). Walking onto it (owner's character only) buys it: EconomyService.trySpend ->
owned -> BuildService.build(animate) -> refresh. Fires Net.Fx(player, "PadBought", padId, worldPos) or
Net.Fx(player, "PadDenied", padId, price).
Pad models: plot.Pads/<padId>, attributes PadId, PadName, Price, Kind, Dept. SurfaceGui "PadGui" is parented
to the Top part (TextLabels "Title" and "Price") and adorns an invisible flat "LabelPlate" so it reads the
right way up on placeholder and real meshes alike.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Signal = require(ReplicatedStorage.Shared.Signal)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local AssetLib = require(ReplicatedStorage.Shared.AssetLib)
local Layout = require(ReplicatedStorage.Shared.Config.Layout)
local DataService = require(ServerScriptService.Server.DataService)
local PlotService = require(ServerScriptService.Server.PlotService)
local EconomyService = require(ServerScriptService.Server.EconomyService)
local BuildService = require(ServerScriptService.Server.BuildService)
local Builders = ServerStorage.Builders
local Fx = require(Builders.Fx)
local PadBuilder = require(Builders.Pad)

local Sounds: any = Util.optionalRequire(ReplicatedStorage.Shared, "Sounds")

local PadService = {}
PadService.Bought = Signal.new()

local TOUCH_DEBOUNCE = 0.4
local DENY_TOAST_EVERY = 2.5

local padsById: { [string]: any } = {}
local spareSlotOf: { [string]: Vector3 } = {}
local shown: { [Player]: { [string]: Model } } = {}
local busy: { [Player]: boolean } = {}

local function playSound(name: string, at: Vector3)
	if Sounds and type(Sounds.play) == "function" then
		pcall(Sounds.play, name, at)
	end
end

local function indexCatalog()
	table.clear(padsById)
	local spare = 0
	for _, p in Util.catalog().Pads or {} do
		if type(p) == "table" and type(p.id) == "string" then
			padsById[p.id] = p
			if not Layout.Pads[p.id] and not spareSlotOf[p.id] then
				spare += 1
				local slot = Layout.SparePadSlots[((spare - 1) % #Layout.SparePadSlots) + 1]
				spareSlotOf[p.id] = slot
				warn("[PadService] pad " .. p.id .. " has no Layout.Pads position; using a spare slot")
			end
		end
	end
end

function PadService.padInfo(padId: string): any
	return padsById[padId]
end

local function listOrMap(t: any): { string }
	local out = {}
	if type(t) ~= "table" then
		return out
	end
	for k, v in t do
		if type(k) == "number" and type(v) == "string" then
			table.insert(out, v)
		elseif type(k) == "string" and v == true then
			table.insert(out, k)
		end
	end
	return out
end

local function levelOf(state: DataService.State, machineId: string): number
	local lv = state.levels[machineId]
	if lv == nil then
		return if machineId == "Dropper" then 1 else 0
	end
	return lv
end

function PadService.requirementsMet(player: Player, padId: string): boolean
	local state = DataService.get(player)
	local pad = padsById[padId]
	if not state or not pad then
		return false
	end
	local req = pad.requires
	if type(req) ~= "table" then
		return true
	end
	for _, id in listOrMap(req.owned) do
		if not state.owned[id] then
			return false
		end
	end
	if type(req.levels) == "table" then
		for machineId, n in req.levels do
			if type(n) == "number" and levelOf(state, machineId) < n then
				return false
			end
		end
	end
	if type(req.counters) == "table" then
		for key, n in req.counters do
			if type(n) == "number" and (state.counters[key] or 0) < n then
				return false
			end
		end
	end
	return true
end

function PadService.visiblePads(player: Player): { string }
	local out = {}
	local state = DataService.get(player)
	if not state then
		return out
	end
	for id in padsById do
		if not state.owned[id] and PadService.requirementsMet(player, id) then
			table.insert(out, id)
		end
	end
	table.sort(out)
	return out
end

local function formatPrice(price: number): string
	if price <= 0 then
		return "FREE"
	end
	local s = tostring(math.floor(price))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return "$" .. out
end

local function padLocalPos(padId: string): Vector3
	return Layout.Pads[padId] or spareSlotOf[padId] or Vector3.zero
end

-- Text reads upright for a player coming from the hall's centre line (side pads) or from the spawn side.
local function labelYaw(p: Vector3): CFrame
	local reader = if math.abs(p.X) <= 12 then Vector3.new(0, 0, 30) else Vector3.new(0, 0, p.Z)
	local away = Vector3.new(p.X - reader.X, 0, p.Z - reader.Z)
	if away.Magnitude < 0.5 then
		away = Vector3.new(0, 0, 1)
	end
	return CFrame.lookAt(Vector3.zero, away.Unit)
end

local function makeLabel(model: Model, top: BasePart, pad: any, localPos: Vector3, plotCF: CFrame)
	local labelAt = AssetLib.anchor(model, "Label").Position
	local plate = Instance.new("Part")
	plate.Name = "LabelPlate"
	plate.Size = Vector3.new(4.4, 0.05, 4.4)
	plate.Transparency = 1
	plate.CanCollide = false
	plate.CanQuery = false
	plate.CanTouch = false
	plate.Anchored = false
	plate.CFrame = CFrame.new(labelAt + Vector3.new(0, 0.03, 0)) * (plotCF.Rotation * labelYaw(localPos))
	plate.Parent = model
	local w = Instance.new("WeldConstraint")
	w.Part0 = model.PrimaryPart :: BasePart
	w.Part1 = plate
	w.Parent = plate

	local gui = Instance.new("SurfaceGui")
	gui.Name = "PadGui"
	gui.Face = Enum.NormalId.Top
	gui.Adornee = plate
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromScale(0.08, 0.18)
	title.Size = UDim2.fromScale(0.84, 0.36)
	title.Font = Enum.Font.FredokaOne
	title.TextScaled = true
	title.TextColor3 = Color3.new(1, 1, 1)
	title.TextStrokeTransparency = 0.4
	title.Text = tostring(pad.name or pad.id)
	title.Parent = gui
	local price = Instance.new("TextLabel")
	price.Name = "Price"
	price.BackgroundTransparency = 1
	price.Position = UDim2.fromScale(0.15, 0.55)
	price.Size = UDim2.fromScale(0.7, 0.3)
	price.Font = Enum.Font.FredokaOne
	price.TextScaled = true
	price.TextColor3 = Color3.fromRGB(255, 240, 150)
	price.TextStrokeTransparency = 0.3
	price.Text = formatPrice(tonumber(pad.price) or 0)
	price.Parent = gui
	gui.Parent = top
end

local function spawnPad(player: Player, plot: Model, padId: string): Model?
	local pad = padsById[padId]
	if not pad then
		return nil
	end
	local model = if AssetLib.has("Machines", "Pad") then AssetLib.spawn("Machines", "Pad") else PadBuilder.build()
	model.Name = padId
	local plotCF = PlotService.plotCF(plot)
	local localPos = padLocalPos(padId)
	model:PivotTo(plotCF * CFrame.new(localPos))
	local price = tonumber(pad.price) or 0
	model:SetAttribute("PadId", padId)
	model:SetAttribute("PadName", tostring(pad.name or padId))
	model:SetAttribute("Price", price)
	model:SetAttribute("Kind", tostring(pad.kind or ""))
	model:SetAttribute("Dept", tonumber(pad.dept) or 0)
	model:SetAttribute("OwnerUserId", player.UserId)

	local top = model:FindFirstChild("Top")
	if not (top and top:IsA("BasePart")) then
		-- unexpected art: label the biggest part
		local best: BasePart? = nil
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d.Name ~= "Root" and (not best or d.Size.Magnitude > best.Size.Magnitude) then
				best = d
			end
		end
		top = best
	end
	if top and top:IsA("BasePart") then
		makeLabel(model, top :: BasePart, pad, localPos, plotCF)
	end

	local lastTouch = 0
	local function onTouch(hit: BasePart)
		local char = hit.Parent
		if not char then
			return
		end
		local who = Players:GetPlayerFromCharacter(char)
		if who ~= player then
			return
		end
		local now = os.clock()
		if now - lastTouch < TOUCH_DEBOUNCE then
			return
		end
		lastTouch = now
		PadService.tryBuy(player, padId)
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Root" and d.Name ~= "LabelPlate" then
			d.CanTouch = true
			d.Touched:Connect(onTouch)
		end
	end
	model.Parent = plot:FindFirstChild("Pads")
	return model
end

local function removePad(player: Player, padId: string, animate: boolean)
	local t = shown[player]
	local model = t and t[padId]
	if not model then
		return
	end
	(t :: any)[padId] = nil
	if animate and model.Parent then
		Fx.sparkle(model:GetPivot().Position + Vector3.new(0, 0.5, 0), 6, 25)
	end
	model:Destroy()
end

local denyAt: { [Player]: { [string]: number } } = {}

function PadService.tryBuy(player: Player, padId: string): (boolean, string?)
	if busy[player] then
		return false, "busy"
	end
	local state = DataService.get(player)
	local pad = padsById[padId]
	if not state or not pad or not PlotService.isReady(player) then
		return false, "not ready"
	end
	if state.owned[padId] then
		return false, "owned"
	end
	if not PadService.requirementsMet(player, padId) then
		return false, "locked"
	end
	local price = tonumber(pad.price) or 0
	busy[player] = true
	local ok = EconomyService.trySpend(player, price)
	if not ok then
		busy[player] = nil
		local t = denyAt[player] or {}
		denyAt[player] = t
		if os.clock() - (t[padId] or 0) > DENY_TOAST_EVERY then
			t[padId] = os.clock()
			Net.toast(player, "You need " .. formatPrice(price) .. " for " .. tostring(pad.name or padId), "warn")
			Net.Fx:FireClient(player, "PadDenied", padId, price)
		end
		return false, "money"
	end
	DataService.update(player, function(s)
		s.owned[padId] = true
	end)
	local plot = PlotService.getPlot(player)
	local worldPos = if plot then PlotService.toWorld(plot, padLocalPos(padId)) else Vector3.zero
	removePad(player, padId, true)
	playSound("Chime", worldPos)
	Net.Fx:FireClient(player, "PadBought", padId, worldPos)
	local okBuild, err = pcall(BuildService.build, player, padId, true)
	if not okBuild then
		warn("[PadService] build failed for", padId, err)
	end
	busy[player] = nil
	PadService.Bought:Fire(player, padId)
	PadService.refresh(player)
	return true, nil
end

function PadService.refresh(player: Player)
	local plot = PlotService.getPlot(player)
	local state = DataService.get(player)
	if not plot or not state then
		return
	end
	local t = shown[player]
	if not t then
		t = {}
		shown[player] = t
	end
	local want: { [string]: boolean } = {}
	for _, id in PadService.visiblePads(player) do
		want[id] = true
	end
	for id in table.clone(t :: any) :: { [string]: Model } do
		if not want[id] then
			removePad(player, id, false)
		end
	end
	for id in want do
		local existing = (t :: any)[id]
		if not existing or not existing.Parent then
			local m = spawnPad(player, plot, id)
			if m then
				(t :: any)[id] = m
				if PlotService.isReady(player) then
					Fx.popScale(m, 0.35)
					playSound("Pop", m:GetPivot().Position)
				end
			end
		end
	end
end

function PadService.Start()
	indexCatalog()
	PlotService.Released:Connect(function(player: Player)
		shown[player] = nil
		busy[player] = nil
		denyAt[player] = nil
	end)
	PlotService.Cleared:Connect(function(player: Player)
		shown[player] = nil
	end)
end

return PadService
