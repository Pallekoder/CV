--!strict
--[[ DataService (systems) - player state, saving. Server truth.

	DataService.get(player) -> State?                 nil until loaded
	DataService.update(player, fn(state))             the ONLY way to change state; fn mutates in place.
	                                                  Bumps serial, keeps attribute Money current and
	                                                  pushes a Net.State snapshot (coalesced per frame)
	DataService.waitFor(player, timeout?) -> State?   yields until loaded (nil on timeout / left)
	DataService.load(player) -> State                 (Main) DataStore load with retries; fresh if unavailable
	DataService.save(player, final?) -> boolean
	DataService.reset(player, keep?)                  fresh state (keeps stars/totals if keep), e.g. New Christmas
	DataService.defaultState() -> State
	DataService.Loaded : Signal(player, state)
DataStore "SWT_Save_v1", key "u_<userId>". Autosave every 60 s, on leave and on BindToClose.
Stale protection: every save carries the serial; UpdateAsync refuses to overwrite a stored save with a
higher serial. If the DataStore is unavailable (Studio without API access) the game warns and plays
fresh with saving off. If a live load fails after retries, saving is off for that session too, so a
temporary outage can never wipe a real save.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Signal)
local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(ReplicatedStorage.Shared.Util)

export type Counters = {
	toysTurned: number,
	wrapsByHand: number,
	sortsByHand: number,
	loadsByHand: number,
	giftsMade: number,
	[string]: number,
}

export type State = {
	serial: number,
	money: number,
	totalEarned: number,
	playTime: number,
	owned: { [string]: boolean },
	levels: { [string]: number },
	counters: Counters,
	sleighFill: { [string]: number },
	completed: boolean,
	stars: number,
	[string]: any,
}

local STORE_NAME = "SWT_Save_v1"
local AUTOSAVE = 60
local RETRIES = 3

local DataService = {}
DataService.Loaded = Signal.new()

function DataService.defaultState(): State
	return {
		version = 1,
		serial = 0,
		money = 0,
		totalEarned = 0,
		playTime = 0,
		owned = {},
		levels = { Dropper = 1 },
		counters = { toysTurned = 0, wrapsByHand = 0, sortsByHand = 0, loadsByHand = 0, giftsMade = 0 },
		sleighFill = { Red = 0, Green = 0, Blue = 0, Gold = 0 },
		completed = false,
		stars = 0,
	}
end

type Session = {
	state: State,
	canSave: boolean,
	lastSavedSerial: number,
	joinedAt: number, -- os.clock of the last playTime flush
	pushQueued: boolean,
}

local sessions: { [Player]: Session } = {}
local loading: { [Player]: boolean } = {}

local store: DataStore? = nil
local storeChecked = false

local function getStore(): DataStore?
	if storeChecked then
		return store
	end
	storeChecked = true
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[DataService] DataStore unavailable (" .. tostring(result) .. "); playing fresh, saving off")
	end
	return store
end

local function key(player: Player): string
	return "u_" .. player.UserId
end

local function withRetries<T>(what: string, fn: () -> T): (boolean, T?)
	local lastErr: any = nil
	-- In Studio a failure is almost always "API access off": do not stall the join on retries.
	local tries = if RunService:IsStudio() then 1 else RETRIES
	for attempt = 1, tries do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		lastErr = result
		if attempt < tries then
			task.wait(1.5 * attempt)
		end
	end
	warn("[DataService] " .. what .. " failed after retries: " .. tostring(lastErr))
	return false, nil
end

-- Remove anything a DataStore cannot hold and clamp numbers (defensive: save data is untrusted).
local function sanitize(raw: any): State
	local s = DataService.defaultState()
	if type(raw) ~= "table" then
		return s
	end
	local function num(v: any, default: number): number
		return if Util.isFinite(v) then v else default
	end
	s.serial = num(raw.serial, 0)
	s.money = math.max(0, num(raw.money, 0))
	s.totalEarned = math.max(0, num(raw.totalEarned, 0))
	s.playTime = math.max(0, num(raw.playTime, 0))
	s.completed = raw.completed == true
	s.stars = math.max(0, math.floor(num(raw.stars, 0)))
	if type(raw.owned) == "table" then
		for k, v in raw.owned do
			if type(k) == "string" and v == true then
				s.owned[k] = true
			end
		end
	end
	if type(raw.levels) == "table" then
		for k, v in raw.levels do
			if type(k) == "string" and Util.isFinite(v) then
				s.levels[k] = math.max(0, math.floor(v))
			end
		end
	end
	if type(raw.counters) == "table" then
		for k, v in raw.counters do
			if type(k) == "string" and Util.isFinite(v) then
				s.counters[k] = math.max(0, math.floor(v))
			end
		end
	end
	if type(raw.sleighFill) == "table" then
		for k, v in raw.sleighFill do
			if type(k) == "string" and Util.isFinite(v) then
				s.sleighFill[k] = math.max(0, math.floor(v))
			end
		end
	end
	-- keep unknown top-level scalar fields other services may have added (e.g. bestTime)
	for k, v in raw do
		if type(k) == "string" and s[k] == nil and (type(v) == "number" or type(v) == "boolean" or type(v) == "string") then
			s[k] = v
		end
	end
	return s
end

local function pushNow(player: Player, sess: Session)
	sess.pushQueued = false
	if player.Parent then
		Net.State:FireClient(player, sess.state)
	end
end

local function queuePush(player: Player, sess: Session)
	if sess.pushQueued then
		return
	end
	sess.pushQueued = true
	task.defer(pushNow, player, sess)
end

function DataService.get(player: Player): State?
	local sess = sessions[player]
	return sess and sess.state
end

function DataService.update(player: Player, fn: (State) -> ())
	local sess = sessions[player]
	if not sess then
		warn("[DataService] update before load for", player.Name, debug.traceback(nil, 2))
		return
	end
	fn(sess.state)
	sess.state.serial += 1
	player:SetAttribute("Money", sess.state.money)
	queuePush(player, sess)
end

function DataService.waitFor(player: Player, timeout: number?): State?
	local deadline = os.clock() + (timeout or 30)
	while not sessions[player] and player.Parent and os.clock() < deadline do
		task.wait(0.1)
	end
	local sess = sessions[player]
	return sess and sess.state
end

function DataService.load(player: Player): State
	local existing = sessions[player]
	if existing then
		return existing.state
	end
	loading[player] = true
	local ds = getStore()
	local state: State
	local canSave = false
	if ds then
		local ok, raw = withRetries("GetAsync " .. key(player), function()
			return (ds :: DataStore):GetAsync(key(player))
		end)
		if ok then
			state = sanitize(raw)
			canSave = true
		else
			warn("[DataService] could not load", player.Name, "- playing fresh this session, saving OFF")
			state = DataService.defaultState()
		end
	else
		state = DataService.defaultState()
	end
	loading[player] = nil
	if not player.Parent then
		return state -- left while loading: no session, nothing to save
	end
	local sess: Session = {
		state = state,
		canSave = canSave,
		lastSavedSerial = state.serial,
		joinedAt = os.clock(),
		pushQueued = false,
	}
	sessions[player] = sess
	player:SetAttribute("Money", state.money)
	player:SetAttribute("DataLoaded", true)
	pushNow(player, sess)
	DataService.Loaded:Fire(player, state)
	return state
end

local function flushPlayTime(sess: Session)
	local now = os.clock()
	sess.state.playTime += now - sess.joinedAt
	sess.joinedAt = now
end

function DataService.save(player: Player, final: boolean?): boolean
	local sess = sessions[player]
	if not sess then
		return false
	end
	flushPlayTime(sess)
	local ds = getStore()
	if not ds or not sess.canSave then
		return false
	end
	if not final and sess.state.serial == sess.lastSavedSerial then
		return true -- nothing changed
	end
	local snapshot = Util.deepCopy(sess.state)
	local ok = withRetries("UpdateAsync " .. key(player), function()
		return (ds :: DataStore):UpdateAsync(key(player), function(old: any)
			if type(old) == "table" and Util.isFinite(old.serial) and old.serial > snapshot.serial then
				warn("[DataService] stored save is newer (serial " .. old.serial .. " > " .. snapshot.serial .. "), not overwriting")
				return nil
			end
			return snapshot
		end)
	end)
	if ok then
		sess.lastSavedSerial = snapshot.serial
	end
	return ok
end

function DataService.reset(player: Player, keep: boolean?)
	DataService.update(player, function(s)
		local fresh = DataService.defaultState()
		local stars, total, playTime, serial = s.stars, s.totalEarned, s.playTime, s.serial
		table.clear(s)
		for k, v in fresh do
			s[k] = v
		end
		s.serial = serial
		if keep then
			s.stars = stars
			s.totalEarned = total
			s.playTime = playTime
		end
	end)
end

local function onLeave(player: Player)
	if sessions[player] then
		DataService.save(player, true)
	end
	sessions[player] = nil
	loading[player] = nil
	Util.clearRate(player)
end

function DataService.Start()
	Players.PlayerRemoving:Connect(function(player)
		-- Main runs the full leave pipeline; this is the safety net if Main is missing.
		task.delay(5, function()
			if sessions[player] and not player.Parent then
				onLeave(player)
			end
		end)
	end)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE)
			for player in sessions do
				task.spawn(DataService.save, player, false)
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for player in sessions do
			pending += 1
			task.spawn(function()
				DataService.save(player, true)
				pending -= 1
			end)
		end
		local deadline = os.clock() + (if RunService:IsStudio() then 5 else 25)
		while pending > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

-- Main calls this on leave (after PlotService.Released), before the plot is cleared.
function DataService.finish(player: Player)
	onLeave(player)
end

return DataService
