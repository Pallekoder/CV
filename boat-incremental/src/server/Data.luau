--!strict
-- Saving, with a session lock so two servers never write the same player.
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local Core = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Core")) :: any

local Data = {}
local LOCK_TIME = 10 * 60
local store: DataStore? = nil
do
	local ok, res = pcall(function()
		return DataStoreService:GetDataStore("BoatIncremental_v1")
	end)
	if ok then
		store = res
	else
		warn("[Boat] DataStores are off; progress will not be saved. Publish the place and enable Studio API access.", res)
	end
end
local JOB = if game.JobId ~= "" then game.JobId else "studio"

local owner: { [number]: any } = {} -- the state each player is playing with here; late autosaves of an older one are dropped
local closing: { [number]: number } = {} -- final saves still on their way

local function retry(fn: () -> any): (boolean, any)
	local ok, res
	for i = 1, 4 do
		ok, res = pcall(fn)
		if ok then
			return true, res
		end
		task.wait(i * 1.5)
	end
	return false, res
end

-- Returns state, canSave. canSave is false when the save could not be read: we then never overwrite it.
function Data.load(userId: number): (any?, boolean)
	if not store then
		return Core.newState(), false
	end
	local key = "p" .. userId
	while closing[userId] do -- rejoined before the last save landed
		task.wait(0.2)
	end
	for attempt = 1, 6 do
		local locked = false
		local out = nil
		local ok, err = retry(function()
			locked = false
			return (store :: DataStore):UpdateAsync(key, function(old: any)
				local rec = old or { state = nil }
				if rec.lock and rec.lock.job ~= JOB and os.time() - rec.lock.at < LOCK_TIME then
					locked = true
					return nil
				end
				rec.lock = { job = JOB, at = os.time() }
				out = rec.state
				return rec
			end)
		end)
		if ok and not locked then
			local state = Core.migrate(out or Core.newState())
			owner[userId] = state
			return state, true
		end
		if not ok then
			warn("[Boat] load failed for", userId, err)
			return if RunService:IsStudio() then Core.newState() else nil, false
		end
		task.wait(5) -- the old server is still saving
	end
	return nil, false
end

function Data.save(userId: number, state: any, release: boolean): boolean
	if not store then
		return false
	end
	if release then
		closing[userId] = (closing[userId] or 0) + 1
		if owner[userId] == state then
			owner[userId] = nil
		end
	end
	local wrote = false
	local ok, err = retry(function()
		wrote = false
		return (store :: DataStore):UpdateAsync("p" .. userId, function(old: any)
			wrote = false
			if not release and owner[userId] ~= state then
				return nil -- left meanwhile; the final save has the last word
			end
			local rec = old or {}
			if rec.lock and rec.lock.job ~= JOB then
				return nil -- another server owns this player now
			end
			rec.state = state
			rec.lock = if release then nil else { job = JOB, at = os.time() }
			wrote = true
			return rec
		end)
	end)
	if release then
		closing[userId] = if closing[userId] > 1 then closing[userId] - 1 else nil
	end
	if not ok then
		warn("[Boat] save failed for", userId, err)
	end
	return ok and wrote -- purchases are only confirmed once they are really stored
end

-- ---------------------------------------------------------------- leaderboards
local boards = { cash = "Most Cash", passages = "Furthest Passage", rolls = "Most Crew Rolled", time = "Time at Sea" }
Data.Boards = boards
local ordered: { [string]: OrderedDataStore } = {}
if store then
	for id in boards do
		pcall(function()
			ordered[id] = DataStoreService:GetOrderedDataStore("BoatLead_v1_" .. id)
		end)
	end
end

-- Huge cash totals don't fit an integer, so boards store log10 * 1e6.
function Data.publish(userId: number, s: any)
	local v = {
		cash = math.floor(math.log10(1 + (s.stats.cash or 0)) * 1e6),
		passages = s.voyage * 10000 + s.maxPiece,
		rolls = s.stats.rankRolls or 0,
		time = math.floor(s.stats.time),
	}
	for id, n in v do
		if ordered[id] then
			pcall(function()
				ordered[id]:SetAsync(tostring(userId), n)
			end)
		end
	end
end

function Data.leaders(): { [string]: { { id: number, v: number } } }
	local out = {}
	for id, ds in ordered do
		local ok, page = pcall(function()
			return ds:GetSortedAsync(false, 10):GetCurrentPage()
		end)
		out[id] = {}
		if ok then
			for _, e in page do
				table.insert(out[id], { id = tonumber(e.key) or 0, v = if id == "cash" then 10 ^ (e.value / 1e6) - 1 elseif id == "passages" then e.value % 10000 else e.value })
			end
		end
	end
	return out
end

return Data
