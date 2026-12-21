--!strict
--[[ LineService (systems) - the item simulation: toys and gifts moving on belts and through tubes.

Items: { id, plot, owner, kind = "toy"|"gift", toy, damaged, flagged, magic, facing (0/90/180/270),
         wrapped, paper, ribbon, tag ("Red"/"Green"/"Blue"/"Gold"), model, track, s, held, stopId }
	item.model: Model whose PrimaryPart "Root" (anchored) carries attribute ItemId (also on the Model).
	World CFrame = path:cframeAt(s) * yaw(item.yaw or item.facing); facing 0 = toy faces travel.
	Set item.facing / item.yaw directly; the next tick applies it. Items never collide (CanCollide off)
	but stay queryable for taps.

API
	LineService.spawnItem(player, props?) -> Item?      props override defaults (track/s default Layout.Feeder).
	                                                    nil if the plot has Layout.MaxItems items or the spot is
	                                                    blocked (props.force = true skips the blocked check)
	LineService.setModel(item, model)                   swap the item's model (old one destroyed)
	LineService.setDamagedLook(item, on)                darker paint + smoke wisp (spawn does this for damaged toys)
	LineService.addStop(player, trackId, stopId, s, onArrive(item))   same stopId again replaces it
	LineService.release(item)                           a held item goes on (and will not stop there again)
	LineService.addSensor(player, trackId, id, s, fn(item))           fires once per item passing s
	LineService.setEnd(player, trackId, fn?)            called once when an item reaches the end; nil = default
	LineService.transfer(item, trackId, s?) -> boolean  to another track (s default 0); false = entry blocked,
	                                                    the item waits where it is and is retried every tick
	LineService.sell(item, stage) -> number             Value.payout -> EconomyService.add (+Payout) -> removed
	LineService.remove(item)                            remove without paying
	LineService.detach(item)                            off the line but alive (still counts toward MaxItems);
	                                                    caller positions item.model itself (bay piles)
	LineService.getItem(id) -> Item?
	LineService.itemsAtStop(player, stopId) -> {Item}   items held at that stop
	LineService.queueOf(player, trackId) -> {Item}      items on a track, front (highest s) first (do not mutate)
	LineService.setSpeed(player, trackId, speed?)       manual override; nil returns to Catalog/upgrade speed
	LineService.getPath(player, trackId) -> Path?        WORLD-space path of a track on the player's plot
	LineService.count(player) -> number
	LineService.Spawned : Signal(item)   LineService.Sold : Signal(item, stage, amount)   LineService.Removed : Signal(item)
Default ends (until overridden with setEnd):
	Belt1 -> Tube1 if Belt2 owned, else sell "belt1End"    Tube1 -> Belt2
	Belt2 -> Tube2 if SortRoom owned, else sell "belt2End"  Tube2 -> (stays; the Sort stop holds it)
	Sort<Color> -> sell "sortBin"
Feeder: once the Dropper pad is built, toys appear at Layout.Feeder per Catalog.Upgrades.Dropper (interval,
addToy) with random facing 90/270/180 (45/45/10 %) and Catalog.Rates.damageChance (none damaged for the first
Rates.damageGrace drops of a fresh plot: state.counters.toysDropped); the first toy drops at once and the
dropper waits while its spawn spot is blocked or the plot is full.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local TweenService = game:GetService("TweenService")

local Signal = require(ReplicatedStorage.Shared.Signal)
local Path = require(ReplicatedStorage.Shared.Path)
local Util = require(ReplicatedStorage.Shared.Util)
local AssetLib = require(ReplicatedStorage.Shared.AssetLib)
local Layout = require(ReplicatedStorage.Shared.Config.Layout)
local DataService = require(ServerScriptService.Server.DataService)
local PlotService = require(ServerScriptService.Server.PlotService)
local EconomyService = require(ServerScriptService.Server.EconomyService)
local BuildService = require(ServerScriptService.Server.BuildService)
local UpgradeService = require(ServerScriptService.Server.UpgradeService)

local Value: any = Util.optionalRequire(ReplicatedStorage.Shared, "Value")

export type Item = {
	id: number,
	plot: Model,
	owner: Player,
	kind: string,
	toy: string,
	damaged: boolean,
	flagged: boolean,
	magic: boolean,
	facing: number,
	yaw: number?,
	wrapped: boolean,
	paper: string?,
	ribbon: string?,
	tag: string?,
	model: Model?,
	track: string?,
	s: number,
	held: boolean,
	stopId: string?,
	[string]: any,
}

type Stop = { id: string, s: number, fn: (Item) -> () }
type Sensor = { id: string, s: number, fn: (Item) -> () }

type TrackRT = {
	id: string,
	path: Path.Path,
	length: number,
	speed: number,
	manualSpeed: number?,
	items: { Item }, -- front (highest s) first
	stops: { Stop }, -- ascending s
	sensors: { Sensor }, -- ascending s
	onEnd: ((Item) -> ())?,
}

type Line = {
	player: Player,
	plot: Model,
	plotCF: CFrame,
	tracks: { [string]: TrackRT },
	items: { [Item]: boolean },
	count: number,
	pending: { Item }, -- items waiting for a blocked transfer
	feeder: { active: boolean, nextAt: number },
	itemsFolder: Instance,
}

local LineService = {}
LineService.Spawned = Signal.new()
LineService.Sold = Signal.new()
LineService.Removed = Signal.new()

local lines: { [Player]: Line } = {}
local byId: { [number]: Item } = {}
local lineOf: { [Item]: Line } = {}
local nextId = 0
local rng = Random.new()

local TICK = 1 / Layout.TickRate
local EPS = 1e-4
local GAP: number = (function()
	local g = (Util.catalog().Rates or {}).itemGap
	return if type(g) == "number" and g > 0 then g else Layout.ItemGap
end)()

-- Constant yaw rotations: no allocation for the usual facings.
local ROT: { [number]: CFrame } = {
	[0] = CFrame.new(),
	[90] = CFrame.Angles(0, math.rad(90), 0),
	[180] = CFrame.Angles(0, math.rad(180), 0),
	[270] = CFrame.Angles(0, math.rad(270), 0),
}

-- Design defaults, used only when the Catalog lacks the field.
local DEFAULT_INTERVALS = { 3.0, 2.6, 2.6, 2.3, 2.3, 2.0, 2.0, 1.8, 1.8, 1.6, 1.6 }
local FACINGS = { 90, 270, 180 }
local FACING_WEIGHTS = { 45, 45, 10 }

---------------------------------------------------------------- helpers

local function rates(): any
	local r = Util.catalog().Rates
	return if type(r) == "table" then r else {}
end

local function owned(player: Player, padId: string): boolean
	local s = DataService.get(player)
	return s ~= nil and s.owned[padId] == true
end

local function gapBetween(a: Item, b: Item): number
	local need = (a.halfLen :: number) + (b.halfLen :: number) + 0.15
	return if need > GAP then need else GAP
end

local function insertOrdered(list: { Item }, item: Item)
	for i, other in list do
		if other.s < item.s then
			table.insert(list, i, item)
			return
		end
	end
	table.insert(list, item)
end

local function removeFrom(list: { Item }, item: Item)
	local i = table.find(list, item)
	if i then
		table.remove(list, i)
	end
end

local function firstStopAfter(tr: TrackRT, s: number): number
	for i, st in tr.stops do
		if st.s > s + EPS then
			return i
		end
	end
	return #tr.stops + 1
end

local function firstSensorAfter(tr: TrackRT, s: number): number
	for i, se in tr.sensors do
		if se.s > s + EPS then
			return i
		end
	end
	return #tr.sensors + 1
end

local function blockedAt(tr: TrackRT, s: number, item: Item?): boolean
	local half = if item then item.halfLen :: number else 1.2
	for _, other in tr.items do
		if other ~= item then
			local need = (other.halfLen :: number) + half + 0.15
			if need < GAP then
				need = GAP
			end
			if math.abs(other.s - s) < need then
				return true
			end
		end
	end
	return false
end

local function updateHalfLen(item: Item)
	local hx, hz = item.halfX :: number, item.halfZ :: number
	local f = (item.yaw or item.facing) % 180
	item.halfLen = if math.abs(f - 90) < 45 then hx else hz
	item._lenFacing = item.yaw or item.facing
end

local function speedFor(line: Line, trackId: string): number
	local tr = line.tracks[trackId]
	if tr and tr.manualSpeed then
		return tr.manualSpeed
	end
	local key = Layout.TrackSpeedKey[trackId]
	-- economy's Value.beltSpeed is the source of truth (Catalog rates + WrapBelt upgrades)
	if key and Value and type(Value.beltSpeed) == "function" then
		local ok, v = pcall(Value.beltSpeed, key, DataService.get(line.player))
		if ok and Util.isFinite(v) and v > 0 then
			return v
		end
	end
	local layoutTrack = Layout.Tracks[trackId]
	local speed = layoutTrack and layoutTrack.speed or 6
	local bs = rates().beltSpeed
	if key and type(bs) == "table" then
		local v = bs[key] or (if key == "Sort" then bs.Tube else nil)
		if type(v) == "number" then
			speed = v
		end
	end
	-- upgrades with beltSpeed: WrapBelt drives Belt2, Dropper drives Belt1
	local machine = if trackId == "Belt2" then "WrapBelt" elseif trackId == "Belt1" then "Dropper" else nil
	if machine then
		local ups = (Util.catalog().Upgrades or {})[machine]
		if type(ups) == "table" then
			for i = 1, math.min(UpgradeService.level(line.player, machine), #ups) do
				local u = ups[i]
				if type(u) == "table" and type(u.beltSpeed) == "number" then
					speed = u.beltSpeed
				end
			end
		end
	end
	return speed
end

local function refreshSpeeds(line: Line)
	for id, tr in line.tracks do
		tr.speed = speedFor(line, id)
	end
end

---------------------------------------------------------------- default routing

local function defaultEnd(line: Line, trackId: string): ((Item) -> ())?
	local player = line.player
	if trackId == "Belt1" then
		return function(item)
			if owned(player, "Belt2") then
				LineService.transfer(item, "Tube1", 0)
			else
				LineService.sell(item, "belt1End")
			end
		end
	elseif trackId == "Tube1" then
		return function(item)
			LineService.transfer(item, "Belt2", 0)
		end
	elseif trackId == "Belt2" then
		return function(item)
			if owned(player, "SortRoom") then
				LineService.transfer(item, "Tube2", 0)
			else
				LineService.sell(item, "belt2End")
			end
		end
	elseif string.sub(trackId, 1, 4) == "Sort" then
		return function(item)
			LineService.sell(item, "sortBin")
		end
	end
	return nil
end

---------------------------------------------------------------- items

local function placeNow(line: Line, item: Item)
	local tr = item.track and line.tracks[item.track]
	local root = item.model and item.model.PrimaryPart
	if tr and root then
		root.CFrame = tr.path:cframeAt(item.s) * (ROT[item.facing] or CFrame.Angles(0, math.rad(item.facing), 0))
	end
end

function LineService.setModel(item: Item, model: Model)
	local old = item.model
	if old and old ~= model then
		old:Destroy()
	end
	item.model = model
	local root = model.PrimaryPart or model:FindFirstChild("Root") :: BasePart?
	assert(root and root:IsA("BasePart"), "LineService.setModel: model needs a Root PrimaryPart")
	model.PrimaryPart = root
	root.Anchored = true
	root:SetAttribute("ItemId", item.id)
	model:SetAttribute("ItemId", item.id)
	model:SetAttribute("Kind", item.kind)
	model.Name = "Item_" .. item.id
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanTouch = false
			d.CastShadow = d.Transparency < 0.5
		end
	end
	-- footprint for queueing (model space, at identity)
	local info = AssetLib.info(tostring(model:GetAttribute("AssetSet") or ""), tostring(model:GetAttribute("AssetModel") or ""))
	local size: Vector3 = if info and info.size then info.size else model:GetExtentsSize()
	item.halfX = size.X / 2
	item.halfZ = size.Z / 2
	updateHalfLen(item)
	item._lastS = -1
	local line = lineOf[item]
	if line then
		model.Parent = line.itemsFolder
		placeNow(line, item)
	end
end

local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

function LineService.setDamagedLook(item: Item, on: boolean)
	local model = item.model
	if not model then
		return
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Root" and string.sub(d.Name, 1, 4) ~= "Seg_" then
			local base = d:GetAttribute("BaseColor")
			if base == nil then
				base = d.Color
				d:SetAttribute("BaseColor", base)
			end
			if on then
				d.Color = (base :: Color3):Lerp(Color3.fromRGB(40, 30, 25), 0.45)
			else
				d.Color = base :: Color3
			end
		end
	end
	local root = model.PrimaryPart
	if not root then
		return
	end
	local smoke = root:FindFirstChild("DamageSmoke")
	if on and not smoke then
		local top = root:FindFirstChild("Top")
		local att: Attachment
		if top and top:IsA("Attachment") then
			att = top
		else
			local a = Instance.new("Attachment")
			a.Name = "Top"
			a.Position = Vector3.new(0, 2.2, 0)
			a.Parent = root
			att = a
		end
		local pe = Instance.new("ParticleEmitter")
		pe.Name = "DamageSmoke"
		pe.Texture = SMOKE
		pe.Color = ColorSequence.new(Color3.fromRGB(90, 90, 90))
		pe.Transparency = NumberSequence.new(0.5, 1)
		pe.Size = NumberSequence.new(0.4, 1.4)
		pe.Lifetime = NumberRange.new(0.8, 1.4)
		pe.Speed = NumberRange.new(1, 2)
		pe.Rate = 4
		pe.LightInfluence = 1
		pe.Parent = att
		local tag = Instance.new("ObjectValue")
		tag.Name = "DamageSmoke"
		tag.Value = pe
		tag.Parent = root
	elseif not on and smoke then
		local pe = (smoke :: ObjectValue).Value
		if pe then
			pe:Destroy()
		end
		smoke:Destroy()
	end
	model:SetAttribute("Damaged", on)
end

local function toyEntry(toyId: string): any
	for _, t in Util.catalog().Toys or {} do
		if type(t) == "table" and t.id == toyId then
			return t
		end
	end
	return nil
end

function LineService.spawnItem(player: Player, props: { [string]: any }?): Item?
	local line = lines[player]
	if not line then
		return nil
	end
	local p: { [string]: any } = props or {}
	if line.count >= Layout.MaxItems then
		return nil
	end
	local trackId: string = p.track or Layout.Feeder.track
	local tr = line.tracks[trackId]
	if not tr then
		warn("[LineService] spawnItem: unknown track", trackId)
		return nil
	end
	nextId += 1
	local item: Item = {
		id = nextId,
		plot = line.plot,
		owner = player,
		kind = "toy",
		toy = "ToyTrain",
		damaged = false,
		flagged = false,
		magic = false,
		facing = 0,
		wrapped = false,
		track = trackId,
		s = 0,
		held = false,
	}
	for k, v in p do
		if k ~= "model" and k ~= "force" and k ~= "id" and k ~= "plot" and k ~= "owner" then
			item[k] = v
		end
	end
	item.track = trackId
	item.s = math.clamp(tonumber(p.s) or Layout.Feeder.s, 0, tr.length)
	item.halfX, item.halfZ = 0.9, 1.2
	updateHalfLen(item)
	if not p.force and blockedAt(tr, item.s, item) then
		nextId -= 1
		return nil
	end
	byId[item.id] = item
	lineOf[item] = line
	line.items[item] = true
	line.count += 1
	local model: Model = p.model
	if not model then
		if item.kind == "gift" then
			model = AssetLib.spawn("Toys", "GiftBox")
		else
			local e = toyEntry(item.toy)
			model = AssetLib.spawn("Toys", (e and e.model) or item.toy)
		end
	end
	LineService.setModel(item, model)
	if item.damaged then
		LineService.setDamagedLook(item, true)
	end
	item.nextStop = firstStopAfter(tr, item.s - 2 * EPS)
	item.nextSensor = firstSensorAfter(tr, item.s)
	insertOrdered(tr.items, item)
	placeNow(line, item)
	LineService.Spawned:Fire(item)
	return item
end

local function unlink(item: Item): Line?
	local line = lineOf[item]
	if not line then
		return nil
	end
	local tr = item.track and line.tracks[item.track]
	if tr then
		removeFrom(tr.items, item)
	end
	removeFrom(line.pending, item)
	item.pendingTrack = nil
	return line
end

function LineService.remove(item: Item)
	local line = unlink(item)
	if not line then
		return
	end
	line.items[item] = nil
	line.count -= 1
	lineOf[item] = nil
	byId[item.id] = nil
	item.track = nil
	item.removed = true
	if item.model then
		item.model:Destroy()
	end
	LineService.Removed:Fire(item)
end

function LineService.detach(item: Item)
	if not lineOf[item] then
		return
	end
	unlink(item)
	item.track = nil
	item.held = false
	item.stopId = nil
end

-- Fallback payout until economy's Shared/Value.luau exists.
local function fallbackPayout(item: Item, stage: string): number
	local mult = Util.catalog().Mult or {}
	local e = toyEntry(item.toy)
	local v = (e and tonumber(e.value)) or 5
	if item.damaged then
		v *= if item.flagged then (mult.damagedFlagged or 0.5) else (mult.damagedUnchecked or 0.25)
	end
	if item.magic then
		v *= mult.magic or 1.5
	end
	if item.wrapped then
		v *= mult.wrap or 2
	end
	if stage == "sortBin" or stage == "loaded" then
		v *= mult.sort or 1.5
	end
	if stage == "loaded" then
		v *= mult.load or 1.5
	end
	return v
end

function LineService.sell(item: Item, stage: string): number
	local line = lineOf[item]
	if not line then
		return 0
	end
	local player = line.player
	local state = DataService.get(player)
	local amount = 0
	if Value and type(Value.payout) == "function" and state then
		local ok, v = pcall(Value.payout, item, stage, state)
		if ok and Util.isFinite(v) then
			amount = v
		else
			warn("[LineService] Value.payout failed:", v)
			amount = fallbackPayout(item, stage)
		end
	else
		amount = fallbackPayout(item, stage)
	end
	amount = math.max(0, math.floor(amount + 0.5))
	local model = item.model
	local pos = if model then model:GetPivot().Position else PlotService.plotCF(line.plot).Position
	EconomyService.add(player, amount, pos + Vector3.new(0, 2.5, 0))
	LineService.Sold:Fire(item, stage, amount)
	-- drop into the bin, then remove
	if model and model.PrimaryPart then
		item.model = nil -- keep the model for the short sink effect
		LineService.remove(item)
		local root = model.PrimaryPart :: BasePart
		TweenService:Create(root, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			CFrame = root.CFrame - Vector3.new(0, 2.5, 0),
		}):Play()
		task.delay(0.3, function()
			model:Destroy()
		end)
	else
		LineService.remove(item)
	end
	return amount
end

function LineService.transfer(item: Item, trackId: string, s: number?): boolean
	local line = lineOf[item]
	if not line then
		return false
	end
	local dest = line.tracks[trackId]
	if not dest then
		warn("[LineService] transfer: unknown track", trackId)
		return false
	end
	local ds = math.clamp(s or 0, 0, dest.length)
	if blockedAt(dest, ds, item) then
		if not table.find(line.pending, item) then
			table.insert(line.pending, item)
		end
		item.pendingTrack = trackId
		item.pendingS = ds
		return false
	end
	unlink(item)
	item.track = trackId
	item.s = ds
	item.held = false
	item.stopId = nil
	item.atEnd = false
	item.nextStop = firstStopAfter(dest, ds - 2 * EPS)
	item.nextSensor = firstSensorAfter(dest, ds)
	insertOrdered(dest.items, item)
	item._lastS = -1
	return true
end

function LineService.release(item: Item)
	if not item.held then
		return
	end
	item.held = false
	item.stopId = nil
	item.nextStop = (item.nextStop or 1) + 1
end

function LineService.getItem(id: number): Item?
	return byId[id]
end

function LineService.itemsAtStop(player: Player, stopId: string): { Item }
	local out = {}
	local line = lines[player]
	if not line then
		return out
	end
	for _, tr in line.tracks do
		for _, item in tr.items do
			if item.held and item.stopId == stopId then
				table.insert(out, item)
			end
		end
	end
	return out
end

function LineService.queueOf(player: Player, trackId: string): { Item }
	local line = lines[player]
	local tr = line and line.tracks[trackId]
	return if tr then tr.items else {}
end

---------------------------------------------------------------- stops / sensors / ends / speed

function LineService.addStop(player: Player, trackId: string, stopId: string, s: number, onArrive: (Item) -> ())
	local line = lines[player]
	local tr = line and line.tracks[trackId]
	if not tr then
		warn("[LineService] addStop: no line/track", player.Name, trackId)
		return
	end
	for i, st in tr.stops do
		if st.id == stopId then
			table.remove(tr.stops, i)
			break
		end
	end
	table.insert(tr.stops, { id = stopId, s = math.clamp(s, 0, tr.length), fn = onArrive })
	table.sort(tr.stops, function(a, b)
		return a.s < b.s
	end)
	for _, item in tr.items do
		if item.held and item.stopId then
			for i, st in tr.stops do
				if st.id == item.stopId then
					item.nextStop = i
				end
			end
		else
			item.nextStop = firstStopAfter(tr, item.s - 2 * EPS)
		end
	end
end

function LineService.addSensor(player: Player, trackId: string, id: string, s: number, fn: (Item) -> ())
	local line = lines[player]
	local tr = line and line.tracks[trackId]
	if not tr then
		warn("[LineService] addSensor: no line/track", player.Name, trackId)
		return
	end
	for i, se in tr.sensors do
		if se.id == id then
			table.remove(tr.sensors, i)
			break
		end
	end
	table.insert(tr.sensors, { id = id, s = math.clamp(s, 0, tr.length), fn = fn })
	table.sort(tr.sensors, function(a, b)
		return a.s < b.s
	end)
	for _, item in tr.items do
		item.nextSensor = firstSensorAfter(tr, item.s)
	end
end

function LineService.setEnd(player: Player, trackId: string, fn: ((Item) -> ())?)
	local line = lines[player]
	local tr = line and line.tracks[trackId]
	if not line or not tr then
		warn("[LineService] setEnd: no line/track", player.Name, trackId)
		return
	end
	tr.onEnd = fn or defaultEnd(line, trackId)
	-- items already parked at the end get the new handler
	for _, item in tr.items do
		if item.atEnd and not item.pendingTrack then
			item.atEnd = false
		end
	end
end

function LineService.setSpeed(player: Player, trackId: string, speed: number?)
	local line = lines[player]
	local tr = line and line.tracks[trackId]
	if not line or not tr then
		return
	end
	tr.manualSpeed = if speed and Util.isFinite(speed) and speed >= 0 then speed else nil
	tr.speed = speedFor(line, trackId)
end

function LineService.getPath(player: Player, trackId: string): Path.Path?
	local line = lines[player]
	local tr = line and line.tracks[trackId]
	return tr and tr.path
end

function LineService.count(player: Player): number
	local line = lines[player]
	return if line then line.count else 0
end

---------------------------------------------------------------- feeder (Dropper)

local function dropperLevel(player: Player): number
	return UpgradeService.level(player, "Dropper")
end

local function dropperInterval(player: Player): number
	local lv = dropperLevel(player)
	if Value and type(Value.dropperInterval) == "function" then
		local ok, v = pcall(Value.dropperInterval, lv)
		if ok and Util.isFinite(v) and v > 0.2 then
			return v
		end
	end
	local ups = (Util.catalog().Upgrades or {}).Dropper
	local interval: number? = nil
	if type(ups) == "table" then
		for i = 1, math.min(lv, #ups) do
			local u = ups[i]
			if type(u) == "table" and type(u.interval) == "number" then
				interval = u.interval
			end
		end
	end
	return interval or DEFAULT_INTERVALS[math.clamp(lv, 1, #DEFAULT_INTERVALS)]
end

-- Unlocked toys (Catalog order) and their weights.
local function unlockedToys(player: Player): ({ any }, { number })
	local toys = Util.catalog().Toys or {}
	local lv = dropperLevel(player)
	local ups = (Util.catalog().Upgrades or {}).Dropper
	local unlocked: { [string]: boolean } = {}
	local anyAdd = false
	if type(ups) == "table" then
		for i, u in ups do
			if type(u) == "table" and type(u.addToy) == "string" then
				anyAdd = true
				if i <= lv then
					unlocked[u.addToy] = true
				end
			end
		end
	end
	local list, weights = {}, {}
	for i, t in toys do
		if type(t) ~= "table" then
			continue
		end
		local ok = if anyAdd then (i == 1 or unlocked[t.id] == true) else (i <= 1 + (lv - 1) // 2)
		if ok then
			table.insert(list, t)
			table.insert(weights, if type(t.weight) == "number" then t.weight else i)
		end
	end
	if #list == 0 then
		table.insert(list, { id = "ToyTrain", model = "ToyTrain", value = 5 })
		table.insert(weights, 1)
	end
	return list, weights
end

local function feed(line: Line, now: number)
	local f = line.feeder
	if not f.active or now < f.nextAt then
		return
	end
	local tr = line.tracks[Layout.Feeder.track]
	if not tr or line.count >= Layout.MaxItems or blockedAt(tr, Layout.Feeder.s, nil) then
		return -- paused: try again next tick
	end
	local player = line.player
	local toyId: string
	local facing: number
	local okToy, picked = false, nil
	if Value and type(Value.pickToy) == "function" then
		okToy, picked = pcall(Value.pickToy, dropperLevel(player), rng:NextNumber())
	end
	if okToy and type(picked) == "string" then
		toyId = picked
	else
		local toys, weights = unlockedToys(player)
		toyId = toys[Util.weightedPick(weights, rng)].id
	end
	local okF, pf = false, nil
	if Value and type(Value.pickFacing) == "function" then
		okF, pf = pcall(Value.pickFacing, rng:NextNumber())
	end
	facing = if okF and (pf == 90 or pf == 180 or pf == 270 or pf == 0) then pf else FACINGS[Util.weightedPick(FACING_WEIGHTS, rng)]
	local chance = rates().damageChance
	local damaged = rng:NextNumber() < (if type(chance) == "number" then chance else 0.25)
	-- damageGrace: the first N toys a fresh plot ever drops are clean (counted in state.counters.toysDropped,
	-- updated only while inside the grace window so later drops cost no state pushes)
	local grace = rates().damageGrace
	local state = DataService.get(player)
	local dropped = if state then (state.counters.toysDropped or 0) else 0
	local inGrace = type(grace) == "number" and dropped < grace
	if inGrace then
		damaged = false
	end
	local item = LineService.spawnItem(player, {
		kind = "toy",
		toy = toyId,
		facing = facing,
		damaged = damaged,
		track = Layout.Feeder.track,
		s = Layout.Feeder.s,
	})
	if item then
		item.lift = 2.2 -- falls out of the spout
		f.nextAt = now + dropperInterval(player)
		if inGrace and state then
			DataService.update(player, function(st)
				st.counters.toysDropped = (st.counters.toysDropped or 0) + 1
			end)
		end
	end
end

function LineService.startFeeder(player: Player)
	local line = lines[player]
	if line and not line.feeder.active then
		line.feeder.active = true
		line.feeder.nextAt = 0 -- the first toy drops at once
	end
end

function LineService.stopFeeder(player: Player)
	local line = lines[player]
	if line then
		line.feeder.active = false
	end
end

---------------------------------------------------------------- simulation

-- Reused every tick (no per-frame table allocation).
local bulkParts: { BasePart } = {}
local bulkCFs: { CFrame } = {}
local evFns: { (Item) -> () } = {}
local evItems: { Item } = {}
local evCount = 0

local function queueEvent(fn: (Item) -> (), item: Item)
	evCount += 1
	evFns[evCount] = fn
	evItems[evCount] = item
end

local function stepTrack(tr: TrackRT, dt: number)
	local items = tr.items
	local stops, sensors = tr.stops, tr.sensors
	local len = tr.length
	local move = tr.speed * dt
	local prev: Item? = nil
	for i = 1, #items do
		local item = items[i]
		if not item.held and not item.atEnd then
			local limit = len
			if prev then
				local l2 = prev.s - gapBetween(prev, item)
				if l2 < limit then
					limit = l2
				end
			end
			local ns = item.nextStop :: number
			local stop = stops[ns]
			if stop and stop.s < limit then
				limit = stop.s
			end
			local newS = item.s + move
			if newS > limit then
				newS = limit
			end
			if newS > item.s then
				item.s = newS
			end
			local nse = item.nextSensor :: number
			while sensors[nse] and sensors[nse].s <= item.s + EPS do
				queueEvent(sensors[nse].fn, item)
				nse += 1
			end
			item.nextSensor = nse
			if stop and item.s >= stop.s - EPS then
				item.s = stop.s
				item.held = true
				item.stopId = stop.id
				queueEvent(stop.fn, item)
			elseif item.s >= len - EPS then
				item.s = len
				item.atEnd = true
				if tr.onEnd then
					queueEvent(tr.onEnd, item)
				end
			end
		end
		prev = item
	end
end

local function collectMoves(line: Line, dt: number)
	for _, tr in line.tracks do
		local path = tr.path
		for _, item in tr.items do
			local model = item.model
			local root = model and model.PrimaryPart
			if root then
				local yawDeg = item.yaw or item.facing
				local lift = item.lift :: number?
				if yawDeg ~= item._lenFacing then
					updateHalfLen(item)
				end
				if item.s ~= item._lastS or yawDeg ~= item._lastYaw or lift then
					item._lastS = item.s
					item._lastYaw = yawDeg
					local cf = path:cframeAt(item.s) * (ROT[yawDeg] or CFrame.Angles(0, math.rad(yawDeg), 0))
					if lift then
						cf += Vector3.new(0, lift, 0)
						local nl = lift - dt * 14
						item.lift = if nl > 0 then nl else nil
					end
					local n = #bulkParts + 1
					bulkParts[n] = root
					bulkCFs[n] = cf
				end
			end
		end
	end
end

local function step(dt: number)
	local now = os.clock()
	for _, line in lines do
		-- blocked transfers first
		local pending = line.pending
		local k = 1
		while k <= #pending do
			local item = pending[k]
			local target = item.pendingTrack
			if not target then
				table.remove(pending, k)
				continue
			end
			if LineService.transfer(item, target, item.pendingS) then
				continue -- transfer removed it from pending (unlink)
			end
			k += 1
		end
		for _, tr in line.tracks do
			stepTrack(tr, dt)
		end
		feed(line, now)
		collectMoves(line, dt)
	end
	if #bulkParts > 0 then
		workspace:BulkMoveTo(bulkParts, bulkCFs, Enum.BulkMoveMode.FireCFrameChanged)
		table.clear(bulkParts)
		table.clear(bulkCFs)
	end
	-- run handlers after movement so they may freely transfer / sell / release
	local n = evCount
	evCount = 0
	for i = 1, n do
		local fn, item = evFns[i], evItems[i]
		evFns[i] = nil :: any
		evItems[i] = nil :: any
		if lineOf[item] then
			task.spawn(fn, item)
		end
	end
end

---------------------------------------------------------------- per-player start / stop

function LineService.startPlayer(player: Player)
	if lines[player] then
		return
	end
	local plot = PlotService.getPlot(player)
	if not plot then
		return
	end
	local plotCF = PlotService.plotCF(plot)
	local line: Line = {
		player = player,
		plot = plot,
		plotCF = plotCF,
		tracks = {},
		items = {},
		count = 0,
		pending = {},
		feeder = { active = false, nextAt = 0 },
		itemsFolder = plot:FindFirstChild("Items") or plot,
	}
	for id, t in Layout.Tracks do
		local path = Path.new(Path.toWorld(t.points, plotCF))
		line.tracks[id] = {
			id = id,
			path = path,
			length = path:length(),
			speed = t.speed,
			items = {},
			stops = {},
			sensors = {},
			onEnd = nil,
		}
	end
	lines[player] = line
	for id, tr in line.tracks do
		tr.onEnd = defaultEnd(line, id)
	end
	refreshSpeeds(line)
end

function LineService.stopPlayer(player: Player)
	local line = lines[player]
	if not line then
		return
	end
	for item in table.clone(line.items) do
		LineService.remove(item)
	end
	lines[player] = nil
end

function LineService.Start()
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= TICK then
			local d = math.min(acc, 0.1)
			acc = 0
			step(d)
		end
	end)
	BuildService.Built:Connect(function(player: Player, padId: string)
		if padId == "Dropper" then
			LineService.startFeeder(player)
		end
	end)
	UpgradeService.Upgraded:Connect(function(player: Player)
		local line = lines[player]
		if line then
			refreshSpeeds(line)
		end
	end)
	PlotService.Released:Connect(function(player: Player)
		LineService.stopPlayer(player)
	end)
	PlotService.Cleared:Connect(function(player: Player)
		LineService.stopPlayer(player) -- item models are gone; startPlayer begins a fresh line
	end)
end

return LineService
