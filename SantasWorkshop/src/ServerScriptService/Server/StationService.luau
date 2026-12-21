--!strict
--[[ StationService (gameplay) - the hand jobs (Turn, Wrap, Sort, Load), the passive belt
stations (Damage Checker, Repairer, Magic Maker), bay piles and sleighs, and elf workers.

Client -> server (Net.Action), every call validated: the player's own plot, distance <= 24
studs from Layout.WorkSpots[job] (Load: from that bay's stand), the item held at that stop,
minimum timings (Catalog.Rates.turnHand / sortHand / loadHand gaps, a whole wrap >=
Rates.wrapMinSeconds x WrapBelt `work`) and token-bucket rate limits:
	"Turn"(itemId)              one tap = 90 deg toward correct facing; at 0 the toy rolls on
	"WrapStart"(itemId)         begin a hand wrap at the wrap table
	"WrapStep"(itemId, step)    1 Fold, 2 Tape, 3 Ribbon, in order
	"Sort"(itemId?, color)      send the gift waiting in the sorter down a chute (wrong = bonk)
	"Load"(color)               toss gifts (Loader perTap) from that bay's pile into its sleigh
Server -> clients: Net.Fx cues for Client/Effects.luau (to all), plus to the acting player
	"WrapState"(itemId, step, ok, reason) and "SortState"(itemId, ok, color).

Attributes it sets for the clients
	item Root: Stop ("Turn" | "Wrap" | "Sort" while waiting for a hand there), Flagged,
	           Magic, Tag (LineService.setDamagedLook does the damaged paint/smoke + Damaged)
	plot: Worker_<job> = true once an elf has that job (reads plot Complete: idle elves cheer)
	Sorter model: Chutes = "Red,Green[,Blue][,Gold]"
	Repairer: Rig = "Repairer", Anim = "strike" + AnimAt;  reindeer: Rig = "Reindeer"
	elves: Anim = "work:<job>" | "tap" | "walk", Rate = 1 / job period

API
	StationService.setWorker(player, job, elf)    an elf takes over a job (ElfService calls it)
	StationService.chutes(player) -> {string}      sorter colours the player owns
	StationService.capacity() -> number            gifts per sleigh
	StationService.isComplete(player) -> boolean   all four bays built and every sleigh full
	StationService.teamModels(player, color) -> {Model}   sleigh, sack, shaft, reindeer (ending)
	StationService.resetPlayer(player)             drop per-player state (new Christmas / leave)
	StationService.SleighFull : Signal(player, color)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Net = require(Shared:WaitForChild("Net"))
local Util = require(Shared:WaitForChild("Util"))
local Signal = require(Shared:WaitForChild("Signal"))
local AssetLib = require(Shared:WaitForChild("AssetLib"))
local Sounds = require(Shared:WaitForChild("Sounds"))
local Rig = require(Shared:WaitForChild("Rig"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local Logic = require(Shared:WaitForChild("StationLogic"))
local Layout = require(Config:WaitForChild("Layout"))
-- economy's generated modules; guarded so the line still runs (with draft defaults) without them
local Catalog: any = Util.optionalRequire(Config, "Catalog") or {}
local Value: any = Util.optionalRequire(Shared, "Value")

local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local EconomyService = require(script.Parent.EconomyService)
local BuildService = require(script.Parent.BuildService)
local PadService = require(script.Parent.PadService)
local LineService = require(script.Parent.LineService)
local UpgradeService = require(script.Parent.UpgradeService)

type Item = LineService.Item
type Pile = { item: Item, model: Model }
type Worker = { elf: Model, job: string }
type PState = {
	player: Player,
	alive: boolean,
	wrap: Logic.WrapSession?,
	wrapItem: Item?,
	wrapLook: Logic.WrapLook?,
	last: { [string]: number },
	buckets: { [string]: Logic.Bucket },
	workers: { [string]: Worker },
	busy: { [number]: string },
	piles: { [string]: { Pile } },
	sacks: { [string]: Model },
	signs: { [string]: { pct: TextLabel, bar: Frame } },
	stage: { [string]: number },
	full: { [string]: boolean },
	pendingTurn: boolean,
	refreshQueued: boolean,
}
type Spin = { item: Item, player: Player, yaw: number, target: number, byHand: boolean }

local StationService = {}
StationService.SleighFull = Signal.new()

local MAX_DIST = 24
-- Turn reach (critic P2-8): the stand sits 22.8 studs from the spawn, so Turn accepts 30 studs
-- from the stand, or MAX_DIST from the held toy itself.
local TURN_REACH = 30
local GATE_HOLD = 0.8 -- seconds the TurnGate arm stays up after a toy is released
local TURN_DEG_PER_S = 720 -- visual turn speed
local HIT_DELAY = 0.3 -- repairer: strike start -> hammer lands (Rig strike timing)
local LOAD_ARC_TIME = 0.5

local DEFAULT_RATES = {
	turnHand = 0.25,
	wrapMinSeconds = 1.2,
	sortHand = 0.25,
	loadHand = 0.3,
	elf = { turner = 1.0, wrapper = 1.6, sorter = 0.9, loader = 0.8 } :: { [string]: number },
	elfWalkSpeed = 10,
	sleighCapacity = 30,
	pileMax = 12,
	beltSpeed = { Belt1 = 10, Belt2 = 8, Tube = 14 } :: { [string]: number },
}

local states: { [Player]: PState } = {}
local spins: { [number]: Spin } = {}
local sheets: { [number]: Model } = {}
local rng = Random.new()
local warnedValue = false

---------------------------------------------------------------- config access
local function rate(key: string): any
	local r = Catalog.Rates
	local v = if type(r) == "table" then r[key] else nil
	if v == nil then
		v = (DEFAULT_RATES :: any)[key]
	end
	return v
end

local function num(key: string): number
	local v = rate(key)
	return if type(v) == "number" then v else 0
end

local function upgradesOf(machine: string): { any }?
	local u = Catalog.Upgrades
	return if type(u) == "table" then u[machine] else nil
end

local function levelOf(player: Player, machine: string): number
	return UpgradeService.level(player, machine)
end

-- Economy's pure helpers (Value) read Catalog.Upgrades fields generically from the saved State;
-- StationLogic's generic readers are the fallback if Value is missing or errors.
local function valueCall(name: string, ...: any): any
	local f = if Value then Value[name] else nil
	if type(f) ~= "function" then
		return nil
	end
	local ok, r = pcall(f :: any, ...)
	return if ok then r else nil
end

local function jobFactor(player: Player, job: string): number
	local r = valueCall("workMult", job, DataService.get(player))
	if type(r) == "number" and r > 0 then
		return r
	end
	local machineId = Logic.JobMachine[job]
	return if machineId == "Dropper" then 1 else Logic.workFactor(upgradesOf(machineId), levelOf(player, machineId))
end

local function elfPeriod(player: Player, job: string): number
	local r = valueCall("elfSeconds", job, DataService.get(player))
	if type(r) == "number" and r > 0 then
		return math.max(0.2, r)
	end
	local e = rate("elf")
	local key = Logic.ElfRateKey[job]
	local base = if type(e) == "table" and type(e[key]) == "number" then e[key] else DEFAULT_RATES.elf[key]
	return math.max(0.2, base * jobFactor(player, job))
end

local function wrapMin(player: Player): number
	local r = valueCall("wrapMinSeconds", DataService.get(player))
	if type(r) == "number" and r >= 0 then
		return r
	end
	return num("wrapMinSeconds") * jobFactor(player, "Wrap")
end

local function perTap(player: Player): number
	local r = valueCall("perTap", DataService.get(player))
	if type(r) == "number" and r >= 1 then
		return math.floor(r)
	end
	return Logic.perTap(upgradesOf("Loader"), levelOf(player, "Loader"))
end

function StationService.capacity(): number
	local c = num("sleighCapacity")
	return if c > 0 then c else 30
end

local function pileMax(): number
	return math.clamp(math.floor(num("pileMax")), 1, Logic.PileSlots)
end

function StationService.chutes(player: Player): { string }
	local r = valueCall("chutes", DataService.get(player))
	if type(r) == "table" and #r > 0 then
		return r
	end
	local start = rate("startChutes")
	return Logic.chutesOwned(upgradesOf("Sorter"), levelOf(player, "Sorter"), if type(start) == "table" then start else nil)
end

-- Tag colours a gift may get at wrap time: owned chutes whose bay is not built or not full.
local function tagColors(player: Player): { string }
	local chutes = StationService.chutes(player)
	local st = DataService.get(player)
	if not st then
		return chutes
	end
	return Logic.tagColors(chutes, st.owned, st.sleighFill, StationService.capacity())
end

local function pal(name: string): Color3
	local c = Logic.Pal[name] or Logic.Pal.WHITE
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function payout(item: Item, stage: string, player: Player): number
	local st = DataService.get(player)
	if Value and type(Value.payout) == "function" and st then
		local ok, amount = pcall(Value.payout, item, stage, st)
		if ok and type(amount) == "number" then
			return amount
		end
	end
	if not warnedValue then
		warnedValue = true
		warn("[StationService] Value.payout unavailable; bay payouts are 0")
	end
	return 0
end

---------------------------------------------------------------- per-player state
local function stateOf(player: Player): PState
	local ps = states[player]
	if not ps then
		ps = {
			player = player,
			alive = true,
			wrap = nil,
			wrapItem = nil,
			wrapLook = nil,
			last = {},
			buckets = {},
			workers = {},
			busy = {},
			piles = {},
			sacks = {},
			signs = {},
			stage = {},
			full = {},
			pendingTurn = false,
			refreshQueued = false,
		}
		states[player] = ps
	end
	return ps :: PState
end

local function bucketOk(ps: PState, key: string, perSecond: number, burst: number): boolean
	local now = os.clock()
	local b = ps.buckets[key]
	if not b then
		b = Logic.bucket(perSecond, burst, now)
		ps.buckets[key] = b
	end
	return Logic.take(b, now)
end

local function queueRefresh(player: Player)
	local ps = states[player]
	if not ps or ps.refreshQueued then
		return
	end
	ps.refreshQueued = true
	task.delay(0.2, function()
		ps.refreshQueued = false
		if player.Parent then
			PadService.refresh(player)
		end
	end)
end

local function bumpCounters(player: Player, add: { [string]: number })
	DataService.update(player, function(s)
		for k, n in add do
			s.counters[k] = (s.counters[k] or 0) + n
		end
	end)
	queueRefresh(player)
end

---------------------------------------------------------------- world helpers
local function plotCF(player: Player): CFrame?
	local plot = PlotService.getPlot(player)
	return if plot then PlotService.plotCF(plot) else nil
end

local function spotPos(player: Player, job: string): Vector3?
	local cf = plotCF(player)
	local spot = Layout.WorkSpots[job]
	if not cf or not spot then
		return nil
	end
	return (cf * spot).Position
end

local function nearPos(player: Player, pos: Vector3?): boolean
	return pos ~= nil and Util.withinDistance(player, pos :: Vector3, MAX_DIST)
end

local function rootOf(item: Item): BasePart?
	local m = item.model
	return if m then m.PrimaryPart else nil
end

local function itemPos(item: Item): Vector3
	local m = item.model
	return if m then m:GetPivot().Position else Vector3.zero
end

local function setAttr(item: Item, name: string, value: any)
	local r = rootOf(item)
	if r then
		r:SetAttribute(name, value)
	end
end

local function alive(item: Item): boolean
	local m = item.model
	return m ~= nil and m.Parent ~= nil
end

local function fxAll(cue: string, ...: any)
	Net.Fx:FireAllClients(cue, ...)
end

local function fxTo(player: Player, cue: string, ...: any)
	Net.Fx:FireClient(player, cue, ...)
end

local function sound(name: string, at: Instance?)
	if at then
		Sounds.play(name, at)
	end
end

local function toId(v: any): number?
	if type(v) == "number" then
		return v
	elseif type(v) == "string" then
		return tonumber(v)
	end
	return nil
end

local function heldAt(player: Player, id: number, stopId: string): Item?
	for _, it in LineService.itemsAtStop(player, stopId) do
		if it.id == id then
			return it
		end
	end
	return nil
end

local function frontAt(player: Player, stopId: string, ps: PState): Item?
	for _, it in LineService.itemsAtStop(player, stopId) do
		if not ps.busy[it.id] and not it.sorting and alive(it) then
			return it
		end
	end
	return nil
end

-- Re-place a held item with a visual yaw (LineService may not re-render held items).
local function placeWithYaw(player: Player, item: Item, yawDeg: number)
	local m = item.model
	local track = item.track
	if not m or not track then
		return
	end
	local path = LineService.getPath(player, track)
	if path then
		m:PivotTo(path:cframeAt(item.s) * CFrame.Angles(0, math.rad(yawDeg), 0))
	end
end

---------------------------------------------------------------- 1. Turn
-- TurnGate arm (critic P2-2): the server only sets attributes on the TurnGate model;
-- Client/Animate swings the `Arm` segment about the `Hinge` anchor toward GateOpenDeg
-- (artist meta.arm.openDeg, -88 = up) while GateOpen is true. Lamp: red while a toy waits.
local gateTokens: { [Player]: number } = {}

local function gateModel(player: Player): Model?
	return BuildService.getModel(player, "TurnGate")
end

local function setupGate(player: Player)
	local g = gateModel(player)
	if not g then
		return
	end
	local info = AssetLib.info("Machines", "TurnGate")
	local arm = info and info.meta and info.meta.arm
	local deg = if arm and type(arm.openDeg) == "number" then arm.openDeg else -88
	g:SetAttribute("GateOpenDeg", deg)
	g:SetAttribute("GateOpen", false)
	AssetLib.tint(g, "Lamp", pal("TGREEN"))
end

-- A toy is waiting at the gate: arm down, lamp red.
local function gateHold(player: Player)
	local g = gateModel(player)
	if not g then
		return
	end
	gateTokens[player] = (gateTokens[player] or 0) + 1
	g:SetAttribute("GateOpen", false)
	AssetLib.tint(g, "Lamp", pal("TRED"))
end

-- A toy rolls on: arm lifts, lamp green, arm drops again after GATE_HOLD.
local function gateRelease(player: Player)
	local g = gateModel(player)
	if not g then
		return
	end
	local token = (gateTokens[player] or 0) + 1
	gateTokens[player] = token
	g:SetAttribute("GateOpen", true)
	AssetLib.tint(g, "Lamp", pal("TGREEN"))
	task.delay(GATE_HOLD, function()
		if gateTokens[player] == token and g.Parent then
			g:SetAttribute("GateOpen", false)
		end
	end)
end

local function turnDone(player: Player, item: Item, byHand: boolean)
	setAttr(item, "Stop", nil)
	LineService.release(item)
	gateRelease(player)
	if byHand then
		bumpCounters(player, { toysTurned = 1 })
	end
end

-- One 90-degree turn toward facing 0. The logical facing changes at once; the visual
-- catches up in stepSpins and the toy rolls on once it shows facing 0.
local function turnOnce(player: Player, item: Item, byHand: boolean): boolean
	local newFacing, delta = Logic.turnStep(item.facing)
	if delta == 0 then
		return false
	end
	local sp = spins[item.id]
	if not sp then
		local y = if type(item.yaw) == "number" then item.yaw else item.facing
		sp = { item = item, player = player, yaw = y, target = y, byHand = byHand }
		spins[item.id] = sp
	end
	local s = sp :: Spin
	s.target += delta
	s.byHand = byHand
	item.facing = newFacing
	return true
end

local function stepSpins(dt: number)
	for id, sp in spins do
		local item = sp.item
		if not alive(item) then
			spins[id] = nil
			continue
		end
		local d = sp.target - sp.yaw
		local step = TURN_DEG_PER_S * dt
		if math.abs(d) <= step then
			sp.yaw = sp.target
		else
			sp.yaw += if d > 0 then step else -step
		end
		item.yaw = sp.yaw
		placeWithYaw(sp.player, item, sp.yaw)
		if sp.yaw == sp.target then
			spins[id] = nil
			item.yaw = nil
			sound("Click", rootOf(item))
			fxAll("Turn", item.model, item.facing)
			if item.facing % 360 == 0 then
				turnDone(sp.player, item, sp.byHand)
			end
		end
	end
end

local function onTurnArrive(player: Player, item: Item)
	if item.facing % 360 == 0 and not spins[item.id] then
		LineService.release(item)
		gateRelease(player)
		return
	end
	setAttr(item, "Stop", "Turn")
	gateHold(player)
end

-- Turn reach: within TURN_REACH of the stand, or MAX_DIST of the waiting toy.
local function nearTurn(player: Player, item: Item): boolean
	local stand = spotPos(player, "Turn")
	if stand and Util.withinDistance(player, stand, TURN_REACH) then
		return true
	end
	return Util.withinDistance(player, itemPos(item), MAX_DIST)
end

local function actTurn(player: Player, ps: PState, idArg: any)
	local id = toId(idArg)
	if not id then
		return
	end
	local item = heldAt(player, id, "Turn")
	if not item then
		return
	end
	if not nearTurn(player, item) then
		Net.toast(player, "Walk closer to the Turn Gate!", "warn")
		return
	end
	if not bucketOk(ps, "Turn", 8, 4) then
		return
	end
	local now = os.clock()
	local gap = num("turnHand")
	local last = ps.last.Turn or 0
	local wait = last + gap - now
	if wait > 0 then
		-- an early tap is deferred to the minimum gap, not dropped (fast double taps on 180 toys)
		if ps.pendingTurn then
			return
		end
		ps.pendingTurn = true
		ps.last.Turn = last + gap
		task.delay(wait, function()
			ps.pendingTurn = false
			if ps.alive and heldAt(player, id, "Turn") then
				turnOnce(player, item, true)
			end
		end)
		return
	end
	ps.last.Turn = now
	turnOnce(player, item, true)
end

---------------------------------------------------------------- 2. Belt-1 stations
local function machine(player: Player, name: string): Model?
	return BuildService.getModel(player, name)
end

local function onChecker(player: Player, item: Item)
	local checker = machine(player, "Checker")
	if checker then
		fxAll("Scan", checker)
		sound("Scan", checker.PrimaryPart)
	end
	if item.kind ~= "toy" or not item.damaged or item.flagged or item.repaired then
		return
	end
	item.flagged = true
	setAttr(item, "Flagged", true)
	fxAll("Flag", item.model)
	sound("Alarm", rootOf(item))
	if checker then
		local c = checker :: Model
		AssetLib.tint(c, "Lamp", pal("TRED"))
		task.delay(0.5, function()
			if c.Parent then
				AssetLib.tint(c, "Lamp", pal("TGREEN"))
			end
		end)
	end
end

local function onRepairer(player: Player, item: Item)
	if item.kind ~= "toy" or not item.damaged or not item.flagged or item.repaired then
		return
	end
	local rep = machine(player, "Repairer")
	if rep then
		Rig.playOnce(rep, "strike")
	end
	task.delay(HIT_DELAY, function()
		if not alive(item) then
			return
		end
		-- Value.payout reads `repaired`; damaged/flagged off so nothing shows any more
		item.repaired = true
		item.damaged = false
		item.flagged = false
		LineService.setDamagedLook(item, false) -- paint back to normal, smoke off
		setAttr(item, "Flagged", false)
		fxAll("Repair", itemPos(item) + Vector3.new(0, 1.5, 0))
		sound("Hammer", rootOf(item))
	end)
end

local function onMagic(player: Player, item: Item)
	if item.magic then
		return
	end
	item.magic = true
	setAttr(item, "Magic", true)
	local mm = machine(player, "Magic")
	local pos = if mm then AssetLib.anchor(mm, "Burst").Position + Vector3.new(0, 1.5, 0) else itemPos(item)
	fxAll("Magic", pos)
	sound("Magic", rootOf(item))
end

---------------------------------------------------------------- 3. Wrap
local function pickLook(player: Player): Logic.WrapLook
	return Logic.pickWrap(tagColors(player), function()
		return rng:NextNumber()
	end)
end

local function clearSheet(id: number)
	local sh = sheets[id]
	if sh then
		sh:Destroy()
		sheets[id] = nil
	end
end

-- Visible wrap steps: 1 the paper sheet appears under the toy, 2 tape, 3 the bow (gift swap follows).
local function wrapVisual(item: Item, step: number, look: Logic.WrapLook)
	local root = rootOf(item)
	if step == 1 then
		clearSheet(item.id)
		if AssetLib.has("Toys", "WrapSheet") and item.model then
			local sh = AssetLib.spawn("Toys", "WrapSheet")
			AssetLib.tint(sh, "Paper", pal(look.paper))
			sh:PivotTo((item.model :: Model):GetPivot() * CFrame.new(0, 0.06, 0))
			for _, d in sh:GetDescendants() do
				if d:IsA("BasePart") then
					d.CanCollide = false
					d.CanQuery = false
				end
			end
			sh.Parent = item.model
			sheets[item.id] = sh
		end
		sound("Rustle", root)
	elseif step == 2 then
		sound("Tape", root)
	else
		sound("Bow", root)
	end
	fxAll("WrapStep", item.model, step)
end

local function finishWrap(player: Player, ps: PState, item: Item, look: Logic.WrapLook, byHand: boolean)
	ps.busy[item.id] = nil
	if not alive(item) then
		clearSheet(item.id)
		return
	end
	clearSheet(item.id)
	local gift = AssetLib.spawn("Toys", look.model)
	AssetLib.tint(gift, "Paper", pal(look.paper))
	AssetLib.tint(gift, "Ribbon", pal(look.ribbon))
	AssetLib.tint(gift, "Tag", pal(Logic.TagPal[look.tag] or "WHITE"))
	LineService.setModel(item, gift)
	item.kind = "gift"
	item.wrapped = true
	item.paper = look.paper
	item.ribbon = look.ribbon
	item.tag = look.tag
	local r = gift.PrimaryPart
	if r then
		r:SetAttribute("ItemId", item.id)
		r:SetAttribute("Tag", look.tag)
		r:SetAttribute("Stop", nil)
	end
	fxAll("Wrapped", itemPos(item))
	LineService.release(item)
	local add: { [string]: number } = { giftsMade = 1 }
	if byHand then
		add.wrapsByHand = 1
	end
	bumpCounters(player, add)
end

local function cancelHandWrap(ps: PState)
	local it = ps.wrapItem
	if it then
		if ps.busy[it.id] == "hand" then
			ps.busy[it.id] = nil
		end
		clearSheet(it.id)
	end
	ps.wrap = nil
	ps.wrapItem = nil
	ps.wrapLook = nil
end

local function onWrapArrive(_player: Player, item: Item)
	if item.wrapped or item.kind == "gift" then
		LineService.release(item)
		return
	end
	setAttr(item, "Stop", "Wrap")
end

local function actWrapStart(player: Player, ps: PState, idArg: any)
	local id = toId(idArg)
	if not id then
		return
	end
	local item = heldAt(player, id, "Wrap")
	if not item then
		fxTo(player, "WrapState", idArg, 0, false, "gone")
		return
	end
	if not nearPos(player, spotPos(player, "Wrap")) then
		fxTo(player, "WrapState", idArg, 0, false, "far")
		return
	end
	if not bucketOk(ps, "WrapStart", 3, 2) then
		return
	end
	local who = ps.busy[id]
	if who == "elf" or (who == "hand" and ps.wrapItem ~= item) then
		fxTo(player, "WrapState", idArg, 0, false, "busy")
		return
	end
	cancelHandWrap(ps)
	ps.wrap = Logic.wrapStart(tostring(id), os.clock())
	ps.wrapItem = item
	ps.wrapLook = pickLook(player)
	ps.busy[id] = "hand"
	fxTo(player, "WrapState", idArg, 0, true)
end

local function actWrapStep(player: Player, ps: PState, idArg: any, stepArg: any)
	local id = toId(idArg)
	local item = ps.wrapItem
	local look = ps.wrapLook
	if not id or not item or item.id ~= id or not look then
		fxTo(player, "WrapState", idArg, stepArg, false, "nosession")
		return
	end
	if not bucketOk(ps, "WrapStep", 8, 4) then
		return
	end
	if not alive(item) then
		cancelHandWrap(ps)
		fxTo(player, "WrapState", idArg, stepArg, false, "gone")
		return
	end
	local now = os.clock()
	local ok, finishAt, why = Logic.wrapStep(ps.wrap, tostring(id), stepArg, now, wrapMin(player))
	if not ok then
		fxTo(player, "WrapState", idArg, stepArg, false, why)
		if why == "timeout" then
			cancelHandWrap(ps)
		end
		return
	end
	local step = stepArg :: number
	wrapVisual(item, step, look)
	fxTo(player, "WrapState", idArg, step, true)
	if step == 3 then
		local session = ps.wrap
		local wait = math.max(0, (finishAt or now) - now)
		task.delay(wait, function()
			if ps.wrap ~= session or not ps.alive then
				return
			end
			ps.wrap = nil
			ps.wrapItem = nil
			ps.wrapLook = nil
			finishWrap(player, ps, item, look, true)
		end)
	end
end

---------------------------------------------------------------- 4. Sort
local function doSort(player: Player, item: Item, byHand: boolean)
	local color = item.tag or "Red"
	item.sorting = true
	setAttr(item, "Stop", nil)
	LineService.transfer(item, "Sort" .. color)
	fxAll("Sorted", itemPos(item), color)
	sound("Clunk", rootOf(item))
	if byHand then
		fxTo(player, "SortState", tostring(item.id), true, color)
		bumpCounters(player, { sortsByHand = 1 })
	end
end

local function onSortArrive(player: Player, item: Item)
	if not item.tag then
		local cs = StationService.chutes(player)
		item.tag = cs[rng:NextInteger(1, #cs)]
	end
	item.sorting = nil
	setAttr(item, "Tag", item.tag)
	setAttr(item, "Stop", "Sort")
end

local function actSort(player: Player, ps: PState, idArg: any, colorArg: any)
	if type(colorArg) ~= "string" or not table.find(StationService.chutes(player), colorArg) then
		return
	end
	local id = toId(idArg)
	local item = if id then heldAt(player, id, "Sort") else frontAt(player, "Sort", ps)
	if not item or item.sorting or ps.busy[item.id] then
		return
	end
	if not nearPos(player, spotPos(player, "Sort")) then
		Net.toast(player, "Walk closer to the sorter!", "warn")
		return
	end
	if not bucketOk(ps, "Sort", 6, 3) then
		return
	end
	local now = os.clock()
	if now - (ps.last.Sort or 0) < num("sortHand") then
		return
	end
	ps.last.Sort = now
	if colorArg ~= item.tag then
		fxAll("Bonk", itemPos(item))
		sound("Bonk", rootOf(item))
		fxTo(player, "SortState", tostring(item.id), false, colorArg)
		return
	end
	doSort(player, item, true)
end

---------------------------------------------------------------- 5. Bays, piles and sleighs
local function bayModel(player: Player, color: string): Model?
	return BuildService.getModel(player, "Bay_" .. color)
end

local function sleighModel(player: Player, color: string): Model?
	return BuildService.getModel(player, "Sleigh_" .. color)
end

local function fillOf(player: Player, color: string): number
	local st = DataService.get(player)
	return if st then (st.sleighFill[color] or 0) else 0
end

local function bayOwned(player: Player, color: string): boolean
	local st = DataService.get(player)
	return st ~= nil and st.owned[Logic.BayPad[color]] == true
end

local function makeSign(ps: PState, color: string, bay: Model)
	local root = bay.PrimaryPart
	if not root or ps.signs[color] then
		return
	end
	local at = root:FindFirstChild("Sign")
	local bb = Instance.new("BillboardGui")
	bb.Name = "FillSign"
	bb.Size = UDim2.fromScale(5, 2.4)
	bb.StudsOffsetWorldSpace = if at then Vector3.zero else Vector3.new(0, 4, 0)
	bb.Adornee = if at and at:IsA("Attachment") then at else root
	bb.MaxDistance = 140
	bb.LightInfluence = 0
	bb.AlwaysOnTop = false
	local board = UITheme.frame("Board", UDim2.fromScale(1, 1), UITheme.Color.Cream, bb)
	UITheme.corner(board, UDim.new(0.18, 0))
	UITheme.stroke(board, UITheme.TagColor[color] or UITheme.Color.Red, 3)
	UITheme.label({
		name = "Name",
		text = string.upper(color) .. " SLEIGH",
		size = UDim2.fromScale(1, 0.34),
		position = UDim2.fromScale(0, 0.04),
		color = UITheme.Color.Ink,
		textSize = 14,
		parent = board,
	}).TextScaled = true
	local pct = UITheme.label({
		name = "Pct",
		text = "0%",
		size = UDim2.fromScale(1, 0.34),
		position = UDim2.fromScale(0, 0.36),
		color = UITheme.TagColor[color] or UITheme.Color.Red,
		stroke = UITheme.Color.Ink,
		strokeThickness = 1,
		textSize = 20,
		parent = board,
	})
	pct.TextScaled = true
	local track = UITheme.frame("Track", UDim2.fromScale(0.84, 0.16), UITheme.Color.CreamDark, board)
	track.Position = UDim2.fromScale(0.08, 0.76)
	UITheme.corner(track, UITheme.Pill)
	local bar = UITheme.frame("Bar", UDim2.fromScale(0, 1), UITheme.TagColor[color] or UITheme.Color.Red, track)
	UITheme.corner(bar, UITheme.Pill)
	bb.Parent = root
	ps.signs[color] = { pct = pct, bar = bar }
end

local function setSack(ps: PState, color: string, sleigh: Model, stage: number)
	if ps.stage[color] == stage and ps.sacks[color] and ps.sacks[color].Parent then
		return
	end
	ps.stage[color] = stage
	local old = ps.sacks[color]
	if old then
		old:Destroy()
	end
	local sack = AssetLib.spawn("Characters", "Sack" .. stage)
	sack.Name = "Sack"
	sack:PivotTo(AssetLib.anchor(sleigh, "Sack"))
	sack.Parent = sleigh
	ps.sacks[color] = sack
end

local function glowSleigh(sleigh: Model)
	local root = sleigh.PrimaryPart
	if not root or root:FindFirstChild("FullGlow") then
		return
	end
	local l = Instance.new("PointLight")
	l.Name = "FullGlow"
	l.Color = pal("GOLD")
	l.Range = 16
	l.Brightness = 2.5
	l.Shadows = false
	l.Parent = root
	local a = Instance.new("Attachment")
	a.Name = "FullSparkle"
	a.Position = Vector3.new(0, 4, 0)
	a.Parent = root
	local p = Instance.new("ParticleEmitter")
	p.Name = "FullSparkle"
	p.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	p.Color = ColorSequence.new(pal("GOLD"), pal("WHITE"))
	p.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	p.Lifetime = NumberRange.new(0.8, 1.4)
	p.Speed = NumberRange.new(1, 3)
	p.SpreadAngle = Vector2.new(180, 180)
	p.Rate = 6
	p.LightEmission = 1
	p.Parent = a
end

local function updateBay(player: Player, ps: PState, color: string)
	local cap = StationService.capacity()
	local fill = fillOf(player, color)
	local sleigh = sleighModel(player, color)
	if sleigh then
		setSack(ps, color, sleigh, Logic.sackStage(fill, cap))
		if Logic.isFull(fill, cap) then
			glowSleigh(sleigh)
		end
	end
	local sign = ps.signs[color]
	if sign then
		local p = Logic.fillPercent(fill, cap)
		sign.pct.Text = if p >= 100 then "FULL!" else (p .. "%")
		sign.bar.Size = UDim2.fromScale(p / 100, 1)
	end
end

local function setupBay(player: Player, color: string)
	local ps = stateOf(player)
	ps.piles[color] = ps.piles[color] or {}
	for i = 1, 4 do
		local deer = BuildService.getModel(player, "Reindeer_" .. color .. "_" .. i)
		if deer then
			deer:SetAttribute("Rig", "Reindeer")
			Rig.setAnim(deer, "idle")
		end
	end
	local bay = bayModel(player, color)
	if bay then
		makeSign(ps, color, bay)
	end
	ps.stage[color] = nil
	ps.full[color] = Logic.isFull(fillOf(player, color), StationService.capacity())
	updateBay(player, ps, color)
end

local function pileCF(bay: Model, slot: number): CFrame
	local x, y, z = Logic.pileSlot(slot)
	return AssetLib.anchor(bay, "Pile") * CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(rng:NextNumber(-25, 25)), 0)
end

local function addToPile(player: Player, ps: PState, color: string, item: Item)
	local bay = bayModel(player, color)
	local model = item.model
	if not bay or not model then
		LineService.sell(item, "sortBin")
		return
	end
	-- the pile keeps a copy of the model and the item's data (for Value.payout); the item
	-- itself leaves the line, because detached items still count toward Layout.MaxItems
	local copy = model:Clone()
	LineService.remove(item)
	model = copy
	local pile = ps.piles[color]
	local folder = bay:FindFirstChild("Pile")
	if not folder then
		local f = Instance.new("Folder")
		f.Name = "Pile"
		f.Parent = bay
		folder = f
	end
	table.insert(pile, { item = item, model = model })
	local r = model.PrimaryPart
	if r then
		r:SetAttribute("Stop", nil)
		r:SetAttribute("Bay", color)
	end
	model:PivotTo(pileCF(bay, #pile))
	model.Parent = folder
	fxAll("Sparkle", model:GetPivot().Position)
end

local function sellPile(player: Player, ps: PState, color: string)
	local pile = ps.piles[color]
	if not pile then
		return
	end
	local bay = bayModel(player, color)
	local pos = if bay then bay:GetPivot().Position + Vector3.new(0, 3, 0) else nil
	local total = 0
	for _, e in pile do
		total += payout(e.item, "sortBin", player)
		e.model:Destroy()
	end
	table.clear(pile)
	if total > 0 then
		EconomyService.add(player, total, pos)
	end
end

local function onSleighFull(player: Player, ps: PState, color: string)
	if ps.full[color] then
		return
	end
	ps.full[color] = true
	local sleigh = sleighModel(player, color)
	if sleigh then
		glowSleigh(sleigh)
		local root = sleigh.PrimaryPart
		local bell = root and root:FindFirstChild("Bell")
		sound("Bells", bell or root)
		fxAll("SleighFull", sleigh)
	end
	sellPile(player, ps, color)
	Net.toast(player, color .. " sleigh is full!", "good")
	StationService.SleighFull:Fire(player, color)
end

local function onBayEnd(player: Player, color: string, item: Item)
	local ps = states[player]
	local cap = StationService.capacity()
	if
		ps
		and bayOwned(player, color)
		and not Logic.isFull(fillOf(player, color), cap)
		and #(ps.piles[color] or {}) < pileMax()
	then
		addToPile(player, ps :: PState, color, item)
	else
		LineService.sell(item, "sortBin")
	end
end

-- A gift arcs from the pile into the sleigh's sack, then disappears into it.
local function arcInto(model: Model, target: Vector3, delay: number, color: string)
	task.delay(delay, function()
		if not model.Parent then
			return
		end
		local from = model:GetPivot()
		local p0 = from.Position
		local t = 0
		while t < LOAD_ARC_TIME do
			t += RunService.Heartbeat:Wait()
			if not model.Parent then
				return
			end
			local u = math.min(1, t / LOAD_ARC_TIME)
			local pos = p0:Lerp(target, u) + Vector3.new(0, 6 * 4 * u * (1 - u), 0)
			model:PivotTo(CFrame.new(pos) * from.Rotation * CFrame.Angles(u * 3, u * 2, 0))
		end
		fxAll("Loaded", target, color)
		model:Destroy()
	end)
end

local function doLoad(player: Player, ps: PState, color: string, byHand: boolean): number
	if not bayOwned(player, color) then
		return 0
	end
	local pile = ps.piles[color]
	if not pile or #pile == 0 then
		return 0
	end
	local cap = StationService.capacity()
	local fill = fillOf(player, color)
	if fill >= cap then
		return 0
	end
	local sleigh = sleighModel(player, color)
	local target = if sleigh then AssetLib.anchor(sleigh, "Sack").Position + Vector3.new(0, 2, 0) else Vector3.zero
	local n = math.min(perTap(player), #pile, cap - fill)
	local amount = 0
	for i = 1, n do
		local e = table.remove(pile) :: Pile
		amount += payout(e.item, "loaded", player)
		e.model.Parent = workspace -- leave the pile so it no longer counts as a tap target
		arcInto(e.model, target, (i - 1) * 0.12, color)
	end
	sound("Whoosh", if sleigh then sleigh.PrimaryPart else nil)
	DataService.update(player, function(s)
		s.sleighFill[color] = math.min(cap, (s.sleighFill[color] or 0) + n)
		if byHand then
			s.counters.loadsByHand = (s.counters.loadsByHand or 0) + n
		end
	end)
	queueRefresh(player)
	if amount > 0 then
		EconomyService.add(player, amount, target)
	end
	task.delay(LOAD_ARC_TIME, function()
		if ps.alive then
			updateBay(player, ps, color)
		end
	end)
	if fill + n >= cap then
		task.delay(LOAD_ARC_TIME + 0.1, function()
			if ps.alive then
				onSleighFull(player, ps, color)
			end
		end)
	end
	return n
end

local function actLoad(player: Player, ps: PState, colorArg: any)
	if type(colorArg) ~= "string" or not Logic.BayPad[colorArg] then
		return
	end
	local cf = plotCF(player)
	local bay = Layout.Bays[colorArg]
	if not cf or not bay then
		return
	end
	if not nearPos(player, (cf * bay.stand).Position) then
		Net.toast(player, "Walk closer to the " .. colorArg .. " bay!", "warn")
		return
	end
	if not bucketOk(ps, "Load", 5, 3) then
		return
	end
	local now = os.clock()
	if now - (ps.last.Load or 0) < num("loadHand") then
		return
	end
	ps.last.Load = now
	if Logic.isFull(fillOf(player, colorArg), StationService.capacity()) then
		Net.toast(player, "That sleigh is full!", "info")
		return
	end
	doLoad(player, ps, colorArg, true)
end

---------------------------------------------------------------- 6. Elf workers
local ELF_JOB: { [string]: (Player, PState, Worker) -> boolean } = {}

local function stillWorking(ps: PState, w: Worker): boolean
	return ps.alive and ps.workers[w.job] == w and w.elf.Parent ~= nil
end

ELF_JOB.Turn = function(player, ps, w)
	local item: Item? = nil
	for _, it in LineService.itemsAtStop(player, "Turn") do
		if it.facing % 360 ~= 0 and alive(it) then
			item = it
			break
		end
	end
	if not item then
		return false
	end
	local it = item :: Item
	local period = elfPeriod(player, "Turn")
	Rig.setAnim(w.elf, "work:turn", 1 / period)
	local taps = math.max(1, Logic.tapsToFix(it.facing))
	for _ = 1, taps do
		task.wait(period * 0.8 / taps)
		if not stillWorking(ps, w) then
			return true
		end
		if heldAt(player, it.id, "Turn") then
			turnOnce(player, it, false)
		end
	end
	task.wait(period * 0.2)
	return true
end

ELF_JOB.Wrap = function(player, ps, w)
	local item = frontAt(player, "Wrap", ps)
	if not item or item.wrapped then
		return false
	end
	local it = item :: Item
	ps.busy[it.id] = "elf"
	setAttr(it, "Stop", nil)
	local look = pickLook(player)
	local period = elfPeriod(player, "Wrap")
	Rig.setAnim(w.elf, "work:wrap", 1 / period)
	local marks = { 0.25, 0.3, 0.3 }
	for step = 1, 3 do
		task.wait(period * marks[step])
		if not stillWorking(ps, w) or not alive(it) then
			ps.busy[it.id] = nil
			clearSheet(it.id)
			if alive(it) then
				setAttr(it, "Stop", "Wrap")
			end
			return true
		end
		wrapVisual(it, step, look)
	end
	task.wait(period * 0.15)
	finishWrap(player, ps, it, look, false)
	return true
end

ELF_JOB.Sort = function(player, ps, w)
	local item = frontAt(player, "Sort", ps)
	if not item then
		return false
	end
	local it = item :: Item
	ps.busy[it.id] = "elf"
	local period = elfPeriod(player, "Sort")
	Rig.setAnim(w.elf, "work:sort", 1 / period)
	task.wait(period * 0.6)
	ps.busy[it.id] = nil
	if stillWorking(ps, w) and alive(it) and heldAt(player, it.id, "Sort") and not it.sorting then
		doSort(player, it, false)
	end
	task.wait(period * 0.4)
	return true
end

ELF_JOB.Load = function(player, ps, w)
	local cap = StationService.capacity()
	local best: string? = nil
	local bestN = 0
	for _, c in Logic.Colors do
		local pile = ps.piles[c]
		if pile and #pile > bestN and bayOwned(player, c) and not Logic.isFull(fillOf(player, c), cap) then
			best, bestN = c, #pile
		end
	end
	if not best then
		return false
	end
	local color = best :: string
	local cf = plotCF(player)
	local bay = Layout.Bays[color]
	if cf and bay then
		local stand = cf * bay.stand
		if (w.elf:GetPivot().Position - stand.Position).Magnitude > 2 then
			Rig.setAnim(w.elf, "walk")
			local walk = num("elfWalkSpeed")
			Rig.walkPath(w.elf, { stand.Position }, if walk > 0 then walk else 10, stand, function()
				return not stillWorking(ps, w)
			end)
			if not stillWorking(ps, w) then
				return true
			end
		end
	end
	local period = elfPeriod(player, "Load")
	Rig.setAnim(w.elf, "work:load", 1 / period)
	task.wait(period * 0.55)
	if stillWorking(ps, w) then
		doLoad(player, ps, color, false)
	end
	task.wait(period * 0.45)
	return true
end

local function workerLoop(player: Player, ps: PState, w: Worker)
	while stillWorking(ps, w) do
		local job = ELF_JOB[w.job]
		local ok, did = pcall(job, player, ps, w)
		if not ok then
			warn("[StationService] elf", w.job, did)
			task.wait(1)
		elseif not did and stillWorking(ps, w) then
			-- nothing to do: tap a foot (or cheer, once the workshop is complete)
			local plot = PlotService.getPlot(player)
			local done = plot ~= nil and plot:GetAttribute("Complete") == true
			Rig.setAnim(w.elf, if done then "cheer" else "tap")
			task.wait(0.25)
		end
	end
end

function StationService.setWorker(player: Player, job: string, elf: Model)
	if not ELF_JOB[job] then
		warn("[StationService] unknown job", job)
		return
	end
	local ps = stateOf(player)
	local w: Worker = { elf = elf, job = job }
	ps.workers[job] = w
	local plot = PlotService.getPlot(player)
	if plot then
		plot:SetAttribute("Worker_" .. job, true)
	end
	Rig.setAnim(elf, "tap")
	task.spawn(workerLoop, player, ps, w)
end

---------------------------------------------------------------- registration
local function updateChutes(player: Player)
	local sorter = machine(player, "Sorter")
	if sorter then
		sorter:SetAttribute("Chutes", table.concat(StationService.chutes(player), ","))
	end
end

local BAY_OF_PAD: { [string]: string } = {}
for color, pad in Logic.BayPad do
	BAY_OF_PAD[pad] = color
end

local function beltSpeed(key: string, fallbackTrack: string): number
	local b = rate("beltSpeed")
	local v = if type(b) == "table" then b[key] else nil
	if type(v) == "number" then
		return v
	end
	local tr = Layout.Tracks[fallbackTrack]
	return if tr then tr.speed else 8
end

local function onBuilt(player: Player, padId: string, _instances: { Instance })
	stateOf(player)
	if padId == "Belt1" then
		setupGate(player)
		local st = Layout.Stops.Turn
		LineService.addStop(player, st.track, "Turn", st.s, function(item)
			onTurnArrive(player, item)
		end)
	elseif padId == "Checker" then
		local se = Layout.Sensors.Checker
		LineService.addSensor(player, se.track, "Checker", se.s, function(item)
			onChecker(player, item)
		end)
		local c = machine(player, "Checker")
		if c then
			AssetLib.tint(c, "Lamp", pal("TGREEN"))
		end
	elseif padId == "Repairer" then
		local se = Layout.Sensors.Repairer
		-- fire early by the belt travel during the swing, so the hammer lands on the toy
		local lead = beltSpeed("Belt1", "Belt1") * HIT_DELAY
		LineService.addSensor(player, se.track, "Repairer", math.max(0, se.s - lead), function(item)
			onRepairer(player, item)
		end)
		local rep = machine(player, "Repairer")
		if rep then
			rep:SetAttribute("Rig", "Repairer")
			Rig.setAnim(rep, "idle")
		end
	elseif padId == "Magic" then
		local se = Layout.Sensors.Magic
		LineService.addSensor(player, se.track, "Magic", se.s, function(item)
			onMagic(player, item)
		end)
	elseif padId == "Belt2" then
		local st = Layout.Stops.Wrap
		LineService.addStop(player, st.track, "Wrap", st.s, function(item)
			onWrapArrive(player, item)
		end)
	elseif padId == "SortRoom" then
		local st = Layout.Stops.Sort
		-- the gift waits at the END of Tube2, wherever systems puts the sorter hold (critic P1-2):
		-- use the live track length, not a constant
		local sortS = st.s
		local path = LineService.getPath(player, st.track)
		if path then
			sortS = path:length()
		end
		LineService.addStop(player, st.track, "Sort", sortS, function(item)
			onSortArrive(player, item)
		end)
		for _, color in Logic.Colors do
			local c = color
			LineService.setEnd(player, "Sort" .. c, function(item)
				onBayEnd(player, c, item)
			end)
		end
		updateChutes(player)
	elseif BAY_OF_PAD[padId] then
		setupBay(player, BAY_OF_PAD[padId])
	end
end

---------------------------------------------------------------- queries for the ending
function StationService.isComplete(player: Player): boolean
	local st = DataService.get(player)
	if not st then
		return false
	end
	return Logic.isComplete(st.owned, st.sleighFill, StationService.capacity())
end

function StationService.teamModels(player: Player, color: string): { Model }
	local out: { Model } = {}
	local function add(m: Model?)
		if m then
			table.insert(out, m)
		end
	end
	add(sleighModel(player, color))
	add(BuildService.getModel(player, "Shaft_" .. color))
	for i = 1, 4 do
		add(BuildService.getModel(player, "Reindeer_" .. color .. "_" .. i))
	end
	return out
end

function StationService.resetPlayer(player: Player)
	local ps = states[player]
	if ps then
		ps.alive = false
		for _, pile in ps.piles do
			for _, e in pile do
				if e.model.Parent then
					e.model:Destroy()
				end
			end
		end
		for _, s in ps.sacks do
			s:Destroy()
		end
	end
	states[player] = nil
	gateTokens[player] = nil
	for id, sp in spins do
		if sp.player == player then
			spins[id] = nil
		end
	end
	local plot = PlotService.getPlot(player)
	if plot then
		for _, job in Logic.Jobs do
			plot:SetAttribute("Worker_" .. job, nil)
		end
	end
end

---------------------------------------------------------------- remote
local ACTIONS: { [string]: (Player, PState, ...any) -> () } = {
	Turn = function(player, ps, id)
		actTurn(player, ps, id)
	end,
	WrapStart = function(player, ps, id)
		actWrapStart(player, ps, id)
	end,
	WrapStep = function(player, ps, id, step)
		actWrapStep(player, ps, id, step)
	end,
	Sort = function(player, ps, id, color)
		actSort(player, ps, id, color)
	end,
	Load = function(player, ps, color)
		actLoad(player, ps, color)
	end,
}

local function onAction(player: Player, name: any, ...: any)
	if type(name) ~= "string" then
		return
	end
	local fn = ACTIONS[name]
	local ps = states[player]
	if not fn or not ps or not ps.alive or not PlotService.getPlot(player) then
		return
	end
	local a, b = ...
	local ok, err = pcall(fn :: any, player, ps :: PState, a, b)
	if not ok then
		warn("[StationService] action", name, err)
	end
end

function StationService.Start()
	BuildService.Built:Connect(function(player: Player, padId: string, instances: { Instance })
		local ok, err = pcall(onBuilt :: any, player, padId, instances)
		if not ok then
			warn("[StationService] Built", padId, err)
		end
	end)
	UpgradeService.Upgraded:Connect(function(player: Player, machineId: string)
		if machineId == "Sorter" then
			updateChutes(player)
		end
	end)
	PlotService.Released:Connect(function(player: Player)
		StationService.resetPlayer(player)
	end)
	-- critic P2-4: reset() alone (no Released) destroys Built/Items; drop workers, piles,
	-- sacks and bay records with it. The next Built (buildAll) sets everything up again.
	PlotService.Cleared:Connect(function(player: Player)
		StationService.resetPlayer(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		StationService.resetPlayer(player)
	end)
	Net.Action.OnServerEvent:Connect(onAction)
	RunService.Heartbeat:Connect(stepSpins)
end

return StationService
