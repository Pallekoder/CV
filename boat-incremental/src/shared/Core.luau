--!strict
-- The whole game's rules, with no Roblox API. The server owns one (State, Runtime) pair per player;
-- the client may call the read-only helpers with a copy of the state. tools/ runs all of it headless.

local Config = require("./Config")
local Balance = require("./Balance")
local ShopData = require("./ShopData")

local Core = {}

export type State = { [string]: any }
export type Runtime = { [string]: any }
-- Where the player stands. x/z are studs from the room's centre; y is height above the floor.
export type Pos = { room: string?, x: number, z: number, y: number, piece: number }

local NOWHERE: Pos = { room = nil, x = 0, z = 0, y = 0, piece = 0 }
local CAP = 1e250

-- ================================================================ state
function Core.newState(): State
	return {
		v = 1, cur = { cash = 0, stars = 0 }, piece = 0, maxPiece = 0, voyage = 0,
		lv = {}, zlv = {}, tree = {}, cargo = {}, shiny = {}, ranks = {}, equip = {}, hall = {},
		kills = {}, key = false, passed = {}, slots = {}, rites = 0, den = 0, denLevel = 0, potions = {},
		merchant = {}, miles = {}, stats = { time = 0, cash = 0 }, gifts = {}, session = 0,
		set = { autoRoll = false, autoPassage = false, sound = true, music = true, otherBoats = true }, gauge = 0, traded = 0, done = false,
		-- shop: pass = owned on Roblox (asked at every join), passStars = bought with stars, passGift = received as a gift
		pass = {}, passStars = {}, passGift = {}, vipUntil = 0, vipOn = false, bag = {}, codes = {}, offer = {},
		receipts = {}, pending = {}, -- purchases already delivered; gifts on their way: product id -> who it is for
	}
end

-- Fill keys missing from an older save.
function Core.migrate(s: State): State
	local fresh = Core.newState()
	for k, v in fresh do
		if s[k] == nil then
			s[k] = v
		end
	end
	for k, v in fresh.set do
		if s.set[k] == nil then
			s.set[k] = v
		end
	end
	s.session, s.gifts = 0, {}
	s.pass, s.vipOn = {}, false -- never trusted from the save
	return s
end

function Core.newRuntime(rand: (() -> number)?): Runtime
	return {
		rand = rand or math.random, -- returns [0,1)
		dirty = true, stats = nil, events = {}, t = {}, fields = {}, nextId = 1, fight = nil, friends = 0, statsAt = 0,
	}
end

local function emit(rt: Runtime, kind: string, data: any?)
	if #rt.events < 60 then
		table.insert(rt.events, { kind = kind, data = data })
	end
end
Core.emit = emit

local function get(s: State, cur: string): number
	return s.cur[cur] or 0
end
Core.get = get

local function give(s: State, cur: string, n: number)
	if n ~= n or n <= 0 then
		return
	end
	s.cur[cur] = math.min(CAP, get(s, cur) + n)
	if cur == "cash" then
		s.stats.cash = math.min(CAP, (s.stats.cash or 0) + n)
	end
end
Core.give = give

local function pay(s: State, cur: string, n: number): boolean
	if n ~= n or n < 0 or not (get(s, cur) >= n) then -- written so that a NaN balance fails too
		return false
	end
	s.cur[cur] = get(s, cur) - n
	return true
end

local function bump(s: State, stat: string, n: number)
	s.stats[stat] = (s.stats[stat] or 0) + n
end

-- ================================================================ passes and VIP
-- Pack crew are ordinary ranks that no crew office rolls.
for _, c in ShopData.Crew do
	Config.RankById[c.id] = { id = c.id, name = c.name, odds = 100 / c.pct, stats = c.stats, tier = c.tier }
end

function Core.hasPass(s: State, key: string): boolean
	return s.pass[key] == true or s.passStars[key] == true or s.passGift[key] == true
end
function Core.isVip(s: State): boolean
	return s.vipOn == true or Core.hasPass(s, "vip")
end
-- Timed VIP runs on the real clock, which only the server's `now` decides.
function Core.refreshVip(s: State, rt: Runtime, now: number)
	local on = now < s.vipUntil
	if on ~= s.vipOn then
		s.vipOn = on
		rt.dirty = true
	end
end
function Core.canAuto(s: State): boolean
	return s.voyage >= 1 or Core.hasPass(s, "autoCaptain")
end
function Core.canRollAway(s: State): boolean
	return s.hall.autoRoll == true or Core.hasPass(s, "autoCaptain")
end
-- How much faster the boat sails.
function Core.sailBoost(s: State): number
	return if Core.hasPass(s, "engine") then ShopData.byKey.engine.sail :: number else 1
end

-- ================================================================ prices
local function lerpLog(points: { { number } }, x: number): number
	if x <= points[1][1] then
		return points[1][2]
	end
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		if x <= b[1] or i == #points then
			local f = (x - a[1]) / (b[1] - a[1])
			return math.exp(math.log(a[2]) + (math.log(b[2]) - math.log(a[2])) * f)
		end
	end
	return points[#points][2]
end

-- Cash value of a passage; every cash price in the game is a multiple of this curve.
function Core.cashAt(piece: number): number
	return lerpLog(Balance :: any, piece)
end

function Core.passage(piece: number): (string, number)
	for _, l in Config.LocalPassage do
		if piece >= l.from and piece <= l.to then
			return l.cur, lerpLog(l.points, piece)
		end
	end
	return "cash", Core.cashAt(piece)
end

function Core.regionOf(piece: number): number
	for i, r in Config.Regions do
		if piece <= r.to then
			return i
		end
	end
	return #Config.Regions
end

local roomAtPiece: { [number]: Config.Room } = {}
for _, r in Config.Rooms do
	roomAtPiece[r.piece] = r
end

function Core.roomOpen(s: State, id: string): boolean
	local r = Config.RoomById[id]
	return r ~= nil and s.piece >= r.piece
end

-- nil when the next passage can be bought, else a reason: "voyage", "rate", "boss", "end", "cost"
function Core.passageBlock(s: State, rt: Runtime): (string?, any?)
	local n = s.piece + 1
	if n > Config.TOTAL then
		return "end"
	end
	-- Each guardian is beaten twice: once for the key to a New Voyage, once more to open the next region (REF).
	local region = Core.regionOf(n)
	if region > 1 and n == Config.Regions[region].from then
		if s.voyage < region - 1 then
			return "voyage", region
		elseif not s.passed[tostring(region - 1)] then
			return "boss", "boss" .. (region - 1)
		end
	end
	local room = roomAtPiece[n]
	if room and room.rateGate then
		local need = Core.cashAt(n) * room.rateGate
		if Core.rate(s, rt, "cash") < need then
			return "rate", need
		end
	end
	local final = Config.RoomById.boss8
	if n > final.piece and not s.passed["8"] then
		if s.voyage < 8 then
			return "voyage", 8
		end
		return "boss", final.id
	end
	local cur, price = Core.passage(n)
	if get(s, cur) < price then
		return "cost", { cur = cur, price = price }
	end
	return nil
end

function Core.buyPassage(s: State, rt: Runtime): boolean
	if Core.passageBlock(s, rt) then
		return false
	end
	local n = s.piece + 1
	local cur, price = Core.passage(n)
	pay(s, cur, price)
	s.piece = n
	if n > s.maxPiece then
		s.maxPiece = n
		if n % 10 == 0 then
			emit(rt, "pieces", n) -- REF: "70 PIECES!"
		end
	end
	local room = roomAtPiece[n]
	if room then
		emit(rt, "room", room.id)
		rt.dirty = true
	end
	emit(rt, "passage", n)
	if n == Config.TOTAL and not s.done then
		s.done = true
		emit(rt, "finale")
	end
	return true
end

-- ================================================================ upgrades
function Core.upgradePrice(u: Config.Upgrade, level: number): number
	if u.cur == "cash" then
		return Core.cashAt((u.at :: number) + (u.span :: number) * level / u.max) * (u.k :: number)
	end
	return (u.base :: number) * (u.growth :: number) ^ level
end

function Core.zonePrice(zoneId: string, key: string, level: number): number
	local z = Config.Zones[zoneId]
	local f = if key == "crates" then 1 elseif key == "speed" then 1.4 else 1.8
	if z.cur == "cash" then
		return Core.cashAt(z.at + 6 * level) * z.k * f
	end
	return z.base * f * 1.9 ^ level
end

local upgradeRoom: { [string]: string } = {}
for _, r in Config.Rooms do
	for _, b in r.board or {} do
		upgradeRoom[b] = r.id
	end
end
Core.upgradeRoom = upgradeRoom

-- id is an upgrade id, or "zone:<zoneId>:<key>". count may be math.huge for "max". Returns levels bought.
function Core.buyUpgrade(s: State, rt: Runtime, id: string, count: number): number
	local bought = 0
	local zoneId, key = string.match(id, "^zone:(%w+):(%w+)$")
	if zoneId and key then
		local z = Config.Zones[zoneId]
		local room = nil
		for _, r in Config.Rooms do
			if r.zone == zoneId then
				room = r
			end
		end
		local def = nil
		for _, d in Config.ZoneUpgrades do
			if d.key == key then
				def = d
			end
		end
		if not z or not def or not room or not Core.roomOpen(s, room.id) then
			return 0
		end
		s.zlv[zoneId] = s.zlv[zoneId] or {}
		while bought < count and (s.zlv[zoneId][key] or 0) < def.max do
			if not pay(s, z.cur, Core.zonePrice(zoneId, key, s.zlv[zoneId][key] or 0)) then
				break
			end
			s.zlv[zoneId][key] = (s.zlv[zoneId][key] or 0) + 1
			bought += 1
		end
	else
		local u = Config.Upgrades[id]
		if not u or not Core.roomOpen(s, upgradeRoom[id] or "") then
			return 0
		end
		while bought < count and (s.lv[id] or 0) < u.max do
			if not pay(s, u.cur, Core.upgradePrice(u, s.lv[id] or 0)) then
				break
			end
			s.lv[id] = (s.lv[id] or 0) + 1
			bought += 1
		end
	end
	if bought > 0 then
		rt.dirty = true
		emit(rt, "upgrade", id)
	end
	return bought
end

function Core.upgradeEffect(kind: string, amt: number, level: number): number
	if kind == "lin" then
		return 1 + amt * level
	elseif kind == "pow" then
		return amt ^ level
	end
	return amt * level
end

function Core.nodePrice(n: Config.Node): number
	return if n.cur == "cash" then Core.cashAt(n.at :: number) * (n.k :: number) else n.cost :: number
end

local treeRoom: { [string]: string } = {}
for _, r in Config.Rooms do
	if r.tree then
		treeRoom[r.tree] = r.id
	end
end

-- "owned", "locked", "open"
function Core.nodeState(s: State, id: string): string
	if s.tree[id] then
		return "owned"
	end
	local n = Config.NodeById[id]
	if n.voyage > s.voyage or (n.piece and s.maxPiece < n.piece) or (n.row > 1 and not s.tree[`{n.tree}_{n.row - 1}_{n.col}`]) then
		return "locked"
	end
	return "open"
end

function Core.buyNode(s: State, rt: Runtime, id: string): boolean
	local n = Config.NodeById[id]
	if not n or not Core.roomOpen(s, treeRoom[n.tree]) or Core.nodeState(s, id) ~= "open" then
		return false
	end
	if not pay(s, n.cur, Core.nodePrice(n)) then
		return false
	end
	s.tree[id] = true
	rt.dirty = true
	emit(rt, "node", id)
	return true
end

local hallRoom: { [string]: string } = {}
for _, r in Config.Rooms do
	if r.hall then
		for _, p in Config.Halls[r.hall] do
			hallRoom[p.id] = r.id
		end
	end
end

function Core.posterPrice(p: Config.Poster): number
	return if p.cur == "cash" then Core.cashAt(p.at :: number) * (p.k :: number) else p.cost :: number
end

function Core.buyPoster(s: State, rt: Runtime, id: string): boolean
	local p = Config.PosterById[id]
	if not p or s.hall[id] or not Core.roomOpen(s, hallRoom[id]) or not pay(s, p.cur, Core.posterPrice(p)) then
		return false
	end
	s.hall[id] = true
	rt.dirty = true
	emit(rt, "poster", id)
	return true
end

-- ================================================================ cargo
function Core.cargoLevel(count: number): number
	return math.min(Config.CARGO_MAX, math.floor((math.sqrt(8 * count + 1) - 1) / 2))
end

function Core.cargoNext(level: number): number
	return (level + 1) * (level + 2) / 2
end

-- Buffs panel for one zone: multipliers from its collection.
function Core.zoneBuffs(s: State, zoneId: string): { [string]: number }
	local z = Config.Zones[zoneId]
	local out: { [string]: number } = { cash = 1 }
	local counts = s.cargo[zoneId]
	if not counts then
		return out
	end
	for i, item in z.items do
		local l = Core.cargoLevel(counts[tostring(i)] or 0)
		if l > 0 then
			out.cash += item.cash * l
			if item.side then
				out[item.side] = (out[item.side] or 1) + item.sideAmt * l
			end
		end
	end
	return out
end

-- ================================================================ stats
function Core.computeStats(s: State, rt: Runtime): { [string]: number }
	local add: { [string]: number } = {}
	local mul: { [string]: number } = {}
	local function m(stat: string, v: number)
		mul[stat] = (mul[stat] or 1) * v
	end
	local function a(stat: string, v: number)
		add[stat] = (add[stat] or 0) + v
	end
	for id, level in s.lv do
		local u = Config.Upgrades[id]
		if u and level > 0 then
			local e = Core.upgradeEffect(u.kind, u.amt, level)
			if u.kind == "flat" then
				a(u.stat, e)
			else
				m(u.stat, e)
			end
		end
	end
	for id in s.tree do
		local n = Config.NodeById[id]
		if n then
			if n.flat then
				a(n.stat, n.flat)
			else
				m(n.stat, n.mult)
			end
		end
	end
	for zoneId in s.cargo do
		if Config.Zones[zoneId] then
			for stat, v in Core.zoneBuffs(s, zoneId) do
				m(stat, v)
			end
		end
	end
	local shinies = 0
	for _ in s.shiny do
		shinies += 1
	end
	m("cash", Config.SHINY_CASH ^ shinies)
	local berths = Config.StatBase.slots -- crew beyond the berths you have (a pass still being checked) add nothing
	for _ in s.slots do
		berths += 1
	end
	for _, item in ShopData.Items do
		if item.kind == "pass" and (if item.key == "vip" then Core.isVip(s) else Core.hasPass(s, item.key)) then
			for stat, v in item.stats or {} do
				m(stat, v)
			end
			for stat, v in item.flat or {} do
				a(stat, v)
				berths += if stat == "slots" then v else 0
			end
		end
	end
	for i, id in s.equip do
		local r = Config.RankById[id]
		if r and i <= berths then
			for stat, v in r.stats do
				m(stat, v)
			end
		end
	end
	for i = 1, s.voyage do
		local v = Config.Voyages[i]
		m("cash", v.cash)
		for stat, x in v.other do
			m(stat, x)
		end
	end
	if s.rites > 0 then
		m("cash", Config.Rite.cash ^ s.rites)
		m("echoes", Config.Rite.echoes ^ s.rites)
	end
	for _ in s.slots do
		a("slots", 1)
	end
	for kind, left in s.potions do
		local p = Config.Potions[kind]
		if p and left > 0 then
			for stat, v in p.stats do
				m(stat, v)
			end
		end
	end
	if rt.friends > 0 then
		m("luck", 1 + 0.1 * math.min(5, rt.friends))
	end
	local out = {}
	for stat, base in Config.StatBase do
		out[stat] = (base + (add[stat] or 0)) * (mul[stat] or 1)
	end
	out.hearts = math.floor(out.hearts)
	return out
end

function Core.stats(s: State, rt: Runtime): { [string]: number }
	if rt.dirty or not rt.stats then
		rt.stats = Core.computeStats(s, rt)
		rt.dirty = false
	end
	return rt.stats
end

function Core.rate(s: State, rt: Runtime, cur: string): number
	local st = Core.stats(s, rt)
	if cur == "cash" then
		return st.cash * st.cashSpeed
	elseif cur == "bubbles" then
		return Config.BUBBLE_RATE * s.denLevel * st.bubbles
	elseif cur == "magma" then
		return if (s.lv.towers or 0) > 0 or Core.roomOpen(s, "forge") then Config.FORGE_RATE * st.magma else 0
	elseif cur == "sugar" then
		return if Core.roomOpen(s, "factory") then Config.FACTORY_RATE * st.sugar else 0
	end
	return 0
end

function Core.zoneRate(s: State, rt: Runtime, zoneId: string): (number, number, number)
	local st = Core.stats(s, rt)
	local l = s.zlv[zoneId] or {}
	local crates = math.floor((1 + (l.crates or 0)) * st.crates + 0.5)
	local every = math.max(Config.SALVAGE_MIN, Config.SALVAGE_TIME / (1 + 0.2 * (l.speed or 0)) / st.salvageSpeed)
	if Core.hasPass(s, "winch2") then -- after the limit, so it always doubles
		every /= ShopData.byKey.winch2.winch :: number
	end
	local luck = st.luck * (1 + 0.1 * (l.luck or 0))
	return crates, every, luck
end

function Core.forgeCap(s: State, rt: Runtime): number
	return Config.FORGE_CAP * Core.stats(s, rt).magmaCap * 3 ^ (s.lv.towers or 0)
end

-- ================================================================ rolls
-- Rarest first; each item gets its own chance luck/odds, so luck helps rare finds most.
local function rollTable(rt: Runtime, list: { any }, luck: number): number
	for i = #list, 2, -1 do
		if rt.rand() < math.min(1, luck / list[i].odds) then
			return i
		end
	end
	return 1
end

function Core.salvage(s: State, rt: Runtime, zoneId: string, crates: number, luck: number)
	local z = Config.Zones[zoneId]
	s.cargo[zoneId] = s.cargo[zoneId] or {}
	local counts = s.cargo[zoneId]
	local got: { [number]: number } = {}
	for _ = 1, math.min(crates, 60) do
		local i = rollTable(rt, z.items, luck)
		got[i] = (got[i] or 0) + 1
		if s.hall.shiny and rt.rand() < Core.stats(s, rt).shiny / Config.SHINY_ODDS then
			local id = z.items[i].id
			if not s.shiny[id] then
				s.shiny[id] = true
				bump(s, "shinies", 1)
				rt.dirty = true
				emit(rt, "shiny", { zone = zoneId, item = i })
			end
		end
	end
	local scale = if crates > 60 then crates / 60 else 1
	for i, n in got do
		local k = tostring(i)
		local before = counts[k] or 0
		counts[k] = before + math.floor(n * scale + 0.5)
		if Core.cargoLevel(before) ~= Core.cargoLevel(counts[k]) then
			rt.dirty = true
		end
		if before == 0 and i >= 6 then
			emit(rt, "find", { zone = zoneId, item = i, first = true })
		end
	end
	bump(s, "crates", crates)
	-- text keys: RemoteEvents can cut a numbered table off at its first gap
	local out: { [string]: number } = {}
	for i, n in got do
		out[tostring(i)] = n
	end
	return out
end

function Core.rankPrice(poolId: string): number
	return Core.cashAt(Config.Pools[poolId].at) * 0.5
end

function Core.rankTime(s: State, rt: Runtime): number
	return Config.RANK_TIME / Core.stats(s, rt).rankSpeed
end

local function rankPower(id: string): number
	local r = Config.RankById[id]
	return if r then (r.stats.cash or 1) * (1 + ((r.stats.luck or 1) - 1) * 0.5) else 0
end

function Core.equipBest(s: State, rt: Runtime)
	local list = {}
	for id in s.ranks do
		if Config.RankById[id] then
			table.insert(list, id)
		end
	end
	table.sort(list, function(a, b)
		local pa, pb = rankPower(a), rankPower(b)
		return if pa == pb then a < b else pa > pb
	end)
	local n = Core.stats(s, rt).slots
	s.equip = {}
	for i = 1, math.min(n, #list) do
		s.equip[i] = list[i]
	end
	rt.dirty = true
end

function Core.toggleEquip(s: State, rt: Runtime, id: string): boolean
	local at = table.find(s.equip, id)
	if at then
		table.remove(s.equip, at)
	elseif s.ranks[id] and #s.equip < Core.stats(s, rt).slots then
		table.insert(s.equip, id)
	else
		return false
	end
	rt.dirty = true
	return true
end

function Core.rollRank(s: State, rt: Runtime, poolId: string): string?
	if not pay(s, "cash", Core.rankPrice(poolId)) then
		return nil
	end
	local p = Config.Pools[poolId]
	local r = p.ranks[rollTable(rt, p.ranks, Core.stats(s, rt).rankLuck)]
	local new = not s.ranks[r.id]
	s.ranks[r.id] = (s.ranks[r.id] or 0) + 1
	bump(s, "rankRolls", 1)
	if new then
		Core.equipBest(s, rt)
	end
	emit(rt, "rank", { id = r.id, new = new, pool = poolId })
	return r.id
end

-- ================================================================ pickup fields (fuel, gems, echoes)
Core.FIELD_R = 24
function Core.fieldValue(s: State, rt: Runtime, roomId: string, gold: boolean): number
	local f = Config.Fields[roomId]
	return f.value * Core.stats(s, rt)[f.cur] * (if gold then f.goldMult else 1)
end

local function stepField(s: State, rt: Runtime, roomId: string, dt: number, pos: Pos)
	local f = Config.Fields[roomId]
	local here = pos.room == roomId
	local auto = s.hall[f.auto] == true
	if not Core.roomOpen(s, roomId) or (not here and not auto) then
		return
	end
	local st = Core.stats(s, rt)
	local cap = math.min(24, math.floor(st[f.stat]))
	local every = f.every / (if f.grid then st.gemGrow else 1)
	local list = rt.fields[roomId]
	if not list then
		list = {}
		rt.fields[roomId] = list
	end
	if auto then -- a full field, collected as it appears
		local perSec = if f.grid then cap / every else 1 / every * math.max(1, cap / 5)
		local gold = 1 + (f.goldMult - 1) / f.goldOdds
		give(s, f.cur, perSec * dt * Core.fieldValue(s, rt, roomId, false) * gold)
	end
	if not here then
		return
	end
	if f.grid then
		for slot = 1, cap do
			local p = list[slot]
			if not p then
				local col, row = (slot - 1) % 4, math.floor((slot - 1) / 4)
				list[slot] = { id = slot, x = -18 + col * 12, z = -22 + row * 11, g = rt.rand(), gold = rt.rand() < 1 / f.goldOdds }
			else
				p.g = math.min(1, p.g + dt / every)
			end
		end
	else
		rt.t[roomId] = (rt.t[roomId] or 0) + dt
		while rt.t[roomId] >= every do
			rt.t[roomId] -= every
			if #list < cap then
				local ang, rad = rt.rand() * math.pi * 2, math.sqrt(rt.rand()) * Core.FIELD_R
				table.insert(list, { id = rt.nextId, x = math.cos(ang) * rad, z = math.sin(ang) * rad, g = 1, gold = rt.rand() < 1 / f.goldOdds })
				rt.nextId += 1
			end
		end
	end
	for i = #list, 1, -1 do
		local p = list[i]
		if p and p.g >= 1 and (p.x - pos.x) ^ 2 + (p.z - pos.z) ^ 2 <= st.range ^ 2 and pos.y < 12 then
			local v = Core.fieldValue(s, rt, roomId, p.gold)
			give(s, f.cur, v)
			emit(rt, "pickup", { cur = f.cur, n = v, gold = p.gold, room = roomId, x = p.x, z = p.z })
			if f.grid then
				p.g, p.gold = 0, rt.rand() < 1 / f.goldOdds
			else
				table.remove(list, i)
			end
		end
	end
end

-- ================================================================ fishing and pearls
function Core.fishTime(s: State, rt: Runtime): number
	return math.max(0.3, Config.FISH_TIME / Core.stats(s, rt).fishSpeed)
end

local function catch(s: State, rt: Runtime, quiet: boolean)
	local st = Core.stats(s, rt)
	local i = rollTable(rt, Config.Fish, st.fishLuck)
	local v = Config.Fish[i].value * st.fish
	give(s, "fish", v)
	bump(s, "catches", 1)
	s.stats["fish" .. i] = (s.stats["fish" .. i] or 0) + 1
	if not quiet then
		emit(rt, "catch", { fish = i, n = v })
	end
end

function Core.pearlPreview(s: State, rt: Runtime): number
	-- counts every fish traded so far, so many small trades pay exactly what one big trade does
	local before = s.traded or 0
	return math.floor((math.sqrt((before + get(s, "fish")) / Config.PEARL_COST) - math.sqrt(before / Config.PEARL_COST)) * Core.stats(s, rt).pearls + 1e-6)
end

function Core.tradePearls(s: State, rt: Runtime): number
	local n = Core.pearlPreview(s, rt)
	if n < 1 or not Core.roomOpen(s, "pearls") then
		return 0
	end
	s.traded = (s.traded or 0) + get(s, "fish")
	s.cur.fish = 0
	give(s, "pearls", n)
	emit(rt, "pearls", n)
	return n
end

-- ================================================================ shop: every grant lives here, so it can be tested without Roblox
local POTION_CAP = 4 * 3600
local BAG_ORDER = { "cash", "luck", "rank", "local" }

local function bagAdd(s: State, kind: string, n: number)
	s.bag[kind] = (s.bag[kind] or 0) + n
end

-- Uses up to n potions from the bag; never one that would be cut off by the time limit. Returns how many were used.
function Core.potionRoom(s: State, kind: string): number
	return math.floor((POTION_CAP - (s.potions[kind] or 0)) / Config.POTION_TIME)
end
function Core.usePotion(s: State, rt: Runtime, kind: string, n: number): number
	if not Config.Potions[kind] or n ~= n then
		return 0
	end
	n = math.min(math.floor(n), s.bag[kind] or 0, Core.potionRoom(s, kind))
	if n < 1 then
		return 0
	end
	s.bag[kind] = if s.bag[kind] > n then s.bag[kind] - n else nil
	for _ = 1, n do
		Core.addPotion(s, rt, kind)
	end
	return n
end

-- Something paid for twice (a gift of a pass you own, VIP days on top of VIP forever) becomes potions of the same worth.
function Core.swapCount(robux: number): number
	return math.max(1, math.ceil(robux / ShopData.byKey.potCash.robux * (ShopData.byKey.potCash.count :: number)))
end
function Core.compensate(s: State, rt: Runtime, robux: number)
	local n = Core.swapCount(robux)
	for i, kind in BAG_ORDER do
		local share = math.floor((n + #BAG_ORDER - i) / #BAG_ORDER)
		if share > 0 then
			bagAdd(s, kind, share)
		end
	end
	emit(rt, "swapped", n)
end

local function rollCrew(rt: Runtime): ShopData.Crew
	local at = rt.rand() * 100
	for _, c in ShopData.Crew do
		at -= c.pct
		if at < 0 then
			return c
		end
	end
	return ShopData.Crew[1]
end

-- Returns the crew ids in the order they came out.
function Core.openPacks(s: State, rt: Runtime, n: number): { string }
	local got, fresh, stars = {}, {}, 0
	for _ = 1, n do
		local c = rollCrew(rt)
		table.insert(got, c.id)
		if s.ranks[c.id] then
			stars += c.dup
		else
			fresh[c.id] = true
		end
		s.ranks[c.id] = (s.ranks[c.id] or 0) + 1
	end
	give(s, "stars", stars)
	bump(s, "packs", n)
	if next(fresh) then
		Core.equipBest(s, rt)
	end
	emit(rt, "pack", { got = got, fresh = fresh, stars = stars })
	return got
end

-- Berths can shrink (a pass that turned out not to be owned); extra crew then go off duty.
function Core.fitEquip(s: State, rt: Runtime)
	local n = Core.stats(s, rt).slots
	while #s.equip > n do
		table.remove(s.equip)
		rt.dirty = true
	end
end

-- Hands over an item. For passes, source is "pass" (this session only; Roblox remembers), "passStars" or "passGift".
local function grant(s: State, rt: Runtime, item: ShopData.Item, now: number, source: string?)
	if item.kind == "pass" then
		if Core.hasPass(s, item.key) and source ~= "pass" then
			Core.compensate(s, rt, item.robux)
			return
		end
		s[source or "passGift"][item.key] = true
		rt.dirty = true
		if item.flat and item.flat.slots then
			Core.equipBest(s, rt)
		end
	elseif item.days then
		if Core.hasPass(s, "vip") then
			Core.compensate(s, rt, item.robux)
		else
			s.vipUntil = math.max(now, s.vipUntil) + item.days * 86400
			Core.refreshVip(s, rt, now)
		end
	elseif item.packs then
		Core.openPacks(s, rt, item.packs)
	elseif item.potion then
		bagAdd(s, item.potion, item.count or 1)
	elseif item.seconds then
		give(s, "cash", Core.packCash(s, rt, item.seconds))
	end
	for _, part in item.gives or {} do
		for _ = 1, part.n do
			grant(s, rt, ShopData.byKey[part.key], now, source)
		end
	end
end
function Core.packCash(s: State, rt: Runtime, seconds: number): number
	return math.max(100, Core.rate(s, rt, "cash") * seconds)
end
function Core.grant(s: State, rt: Runtime, key: string, now: number, source: string?): boolean
	local item = ShopData.byKey[key]
	if not item then
		return false
	end
	grant(s, rt, item, now, source)
	emit(rt, "bought", key)
	return true
end

-- True when buying the item would give this player nothing new.
function Core.owns(s: State, key: string): boolean
	local item = ShopData.byKey[key]
	return item ~= nil and (if item.days then Core.hasPass(s, "vip") else item.kind == "pass" and Core.hasPass(s, key))
end

-- Pay with earned stars, for yourself or for another player's state.
function Core.starBuy(s: State, rt: Runtime, key: string, now: number, toS: State?, toRt: Runtime?): boolean
	local item = ShopData.byKey[key]
	local ts, trt = toS or s, toRt or rt
	if not item or not item.stars or Core.owns(ts, key) or not pay(s, "stars", item.stars) then
		return false
	end
	return Core.grant(ts, trt, key, now, "passStars")
end

function Core.redeem(s: State, code: string, reward: { stars: number?, bag: { [string]: number }? }): boolean
	if s.codes[code] then
		return false
	end
	s.codes[code] = true
	give(s, "stars", reward.stars or 0)
	for kind, n in reward.bag or {} do
		bagAdd(s, kind, n)
	end
	return true
end

-- Receipts already delivered, newest last. Kept in the save together with what they granted.
function Core.hasReceipt(s: State, id: string): boolean
	return table.find(s.receipts, id) ~= nil
end
function Core.addReceipt(s: State, id: string)
	table.insert(s.receipts, id)
	while #s.receipts > 100 do
		table.remove(s.receipts, 1)
	end
end

-- ================================================================ potions, merchant, gifts, milestones
function Core.addPotion(s: State, rt: Runtime, kind: string)
	s.potions[kind] = math.min(POTION_CAP, (s.potions[kind] or 0) + Config.POTION_TIME)
	rt.dirty = true
	emit(rt, "potion", kind)
end

function Core.warePrice(s: State, rt: Runtime, w: Config.Ware): number
	local p = w.price
	return if p.seconds then math.max(100, Core.rate(s, rt, p.cur) * p.seconds) else p.amount :: number
end

-- Same stock for everyone in a time window. Returns list of { id, left } and seconds to restock.
function Core.merchantStock(s: State, stockId: string, now: number): ({ { id: string, left: number } }, number)
	local window = math.floor(now / Config.MERCHANT_WINDOW)
	local seed = window * 7919
	for i = 1, #stockId do
		seed += string.byte(stockId, i) * 131 * i
	end
	local function rnd(): number
		seed = (seed * 16807 + 11) % 2147483647
		return seed / 2147483647
	end
	rnd()
	local pool = table.clone(Config.Stocks[stockId])
	local out = {}
	local mine = s.merchant[stockId]
	local boughtMap = if mine and mine.w == window then mine.b else {}
	for _ = 1, math.min(4, #pool) do
		local total = 0
		for _, id in pool do
			total += Config.WareById[id].weight
		end
		local pick = rnd() * total
		for i, id in pool do
			pick -= Config.WareById[id].weight
			if pick <= 0 or i == #pool then
				local stock = if Config.WareById[id].slot then 1 else 1 + math.floor(rnd() * 3)
				table.insert(out, { id = id, left = math.max(0, stock - (boughtMap[id] or 0)) })
				table.remove(pool, i)
				break
			end
		end
	end
	return out, (window + 1) * Config.MERCHANT_WINDOW - now
end

local function applyWare(s: State, rt: Runtime, w: Config.Ware)
	if w.potion then
		Core.addPotion(s, rt, w.potion)
	end
	if w.slot then
		s.slots[w.slot] = true
		rt.dirty = true
		Core.equipBest(s, rt)
	end
	if w.give then
		give(s, w.give.cur, Core.rate(s, rt, w.give.cur) * w.give.seconds)
	end
	emit(rt, "ware", w.id)
end

-- What a ware costs in the star shop. Wares the merchants sell for other currencies have one flat star price.
function Core.starPrice(w: any): number
	return if w.price.cur == "stars" then w.price.amount else 5
end

function Core.buyWare(s: State, rt: Runtime, stockId: string, wareId: string, now: number): boolean
	local w = Config.WareById[wareId]
	if not w or (w.slot and s.slots[w.slot]) then
		return false
	end
	if stockId == "stars" then
		if not table.find(Config.StarShop, wareId) then
			return false
		end
		local cost = Core.starPrice(w)
		if not pay(s, "stars", cost) then
			return false
		end
		applyWare(s, rt, w)
		return true
	end
	if not Config.Stocks[stockId] then
		return false
	end
	for _, r in Config.Rooms do
		if r.stock == stockId and not Core.roomOpen(s, r.id) then
			return false
		end
	end
	for _, e in (Core.merchantStock(s, stockId, now)) do
		if e.id == wareId and e.left > 0 and pay(s, w.price.cur, Core.warePrice(s, rt, w)) then
			local window = math.floor(now / Config.MERCHANT_WINDOW)
			local mine = s.merchant[stockId]
			if not mine or mine.w ~= window then
				mine = { w = window, b = {} }
				s.merchant[stockId] = mine
			end
			mine.b[wareId] = (mine.b[wareId] or 0) + 1
			applyWare(s, rt, w)
			return true
		end
	end
	return false
end

function Core.claimGift(s: State, rt: Runtime, i: number): boolean
	local g = Config.Gifts[i]
	if not g or s.gifts[tostring(i)] or s.session < g.at then
		return false
	end
	s.gifts[tostring(i)] = true
	if g.potion then
		Core.addPotion(s, rt, g.potion)
	end
	if g.stars then
		give(s, "stars", g.stars)
	end
	emit(rt, "gift", i)
	return true
end

function Core.mileValue(s: State, stat: string): number
	if stat == "maxPiece" or stat == "voyage" then
		return s[stat]
	end
	return s.stats[stat] or 0
end

function Core.claimMile(s: State, rt: Runtime, id: string): boolean
	for _, m in Config.Miles do
		if m.id == id then
			if s.miles[id] or Core.mileValue(s, m.stat) < m.goal then
				return false
			end
			s.miles[id] = true
			give(s, "stars", m.stars)
			emit(rt, "mile", id)
			return true
		end
	end
	return false
end

-- ================================================================ voyages and rites
-- nil when ready, else "key", "cash", "max"
function Core.voyageBlock(s: State): string?
	if s.voyage >= #Config.Voyages then
		return "max"
	elseif not s.key then
		return "key"
	elseif get(s, "cash") < Core.voyagePrice(s) then
		return "cash"
	end
	return nil
end

function Core.voyagePrice(s: State): number
	local boss = Config.RoomById["boss" .. (s.voyage + 1)]
	return if boss then Core.cashAt(boss.piece) * Config.VOYAGE_PRICE else math.huge
end

local ZONE_KEEP = {
	grotto = "keepGrotto", canyon = "keepCanyon", fossil = "keepCanyon", reef = "keepReef", sunken = "keepReef",
	frost = "keepFrost", icebound = "keepFrost", lantern = "keepFrost", temple = "keepFrost", cinder = "keepForge", obsidian = "keepForge", candy = "always",
}
local TREE_KEEP = { t1 = "keepT1", t2 = "keepT2", t3 = "keepT3", t4 = "keepForge", t5 = "always" }
local ROOM_KEEP = { gems = "keepGarden", fishing = "keepFish", pearls = "keepFish", forge = "keepForge", den = "keepT2", factory = "always" }
local CUR_KEEP = { gems = "keepGarden", fish = "keepFish", pearls = "keepFish", magma = "keepForge", sugar = "always", stars = "always" }

-- Lists for the confirmation panel, so the player sees exactly what goes.
local KEEP_LIST: { { from: number, flag: string?, text: string } } = { -- flag nil: nothing can keep it
	{ from = 1, flag = "keepGrotto", text = "Grotto Cargo" },
	{ from = 1, flag = "keepT1", text = "Shipyard Chart I" },
	{ from = 2, flag = "keepCanyon", text = "Canyon and Fossil Cargo" },
	{ from = 2, flag = "keepGarden", text = "Gem Garden and gems" },
	{ from = 3, flag = "keepReef", text = "Reef and Sunken Cargo" },
	{ from = 3, flag = "keepT2", text = "Shipyard Chart II and Puffer Den upgrades" },
	{ from = 3, flag = nil, text = "Bubbles" },
	{ from = 4, flag = "keepFrost", text = "Frost to Temple Cargo" },
	{ from = 4, flag = "keepFish", text = "Fishing, Koi Shrine, fish and pearls" },
	{ from = 4, flag = "keepT3", text = "Shipyard Chart III" },
	{ from = 6, flag = "keepForge", text = "Magma Forge, its cargo and Chart IV" },
	{ from = 7, flag = "always", text = "Sugar Works, sugar, Candy Cargo and Shipyard Chart V" },
	{ from = 8, flag = nil, text = "Echo Graveyard, echoes, Ghost Cargo and Shipyard Chart VI" },
}
function Core.voyagePreview(s: State): { keep: { string }, lose: { string } }
	local keep = { "Crew ranks", "Shiny cargo", "Guardian wins", "Crew Hall posters", "Stars, potions and milestones", "Passes, VIP and your potion bag" }
	local lose = { "This region's passages, your cash and fuel", "Harbour Office, Fuel Dock and Crew Office boards" }
	local reached = Core.regionOf(s.maxPiece)
	for _, k in KEEP_LIST do
		if (k.flag == "always" and reached >= k.from) or (k.flag and s.hall[k.flag]) then
			table.insert(keep, k.text)
		elseif reached >= k.from then
			table.insert(lose, k.text)
		end
	end
	return { keep = keep, lose = lose }
end

-- "always": the Sugar Works chain only starts in region 7, and a voyage there would cost half an hour to rebuild (REF: back in 3 min)
local function keeps(s: State, flag: string?): boolean
	return flag == "always" or (flag ~= nil and s.hall[flag] == true)
end

function Core.doVoyage(s: State, rt: Runtime): boolean
	if Core.voyageBlock(s) then
		return false
	end
	s.voyage += 1
	s.key = false
	s.piece = Config.Regions[s.voyage].from - 1 -- back to the start of the region you just finished (REF)
	for cur in s.cur do
		local flag = CUR_KEEP[cur]
		if not keeps(s, flag) then
			s.cur[cur] = 0
		end
	end
	for id in s.lv do
		local flag = ROOM_KEEP[upgradeRoom[id]]
		if not keeps(s, flag) then
			s.lv[id] = nil
		end
	end
	for id in s.zlv do
		if not keeps(s, ZONE_KEEP[id]) then
			s.zlv[id] = nil
		end
	end
	for id in s.cargo do
		if not keeps(s, ZONE_KEEP[id]) then
			s.cargo[id] = nil
		end
	end
	for id in s.tree do
		local flag = TREE_KEEP[string.sub(id, 1, 2)]
		if not keeps(s, flag) then
			s.tree[id] = nil
		end
	end
	if s.cur.pearls == 0 then
		s.traded = 0
	end
	s.gauge = 0
	if rt.fight then
		emit(rt, "fightEnd", { won = false, boss = rt.fight.boss, why = "left", key = false })
	end
	rt.fields, rt.t, rt.fight, rt.dirty = {}, {}, nil, true
	Core.equipBest(s, rt)
	emit(rt, "voyage", s.voyage)
	return true
end

function Core.ritePrice(s: State): number
	return Config.Rite.base * Config.Rite.growth ^ s.rites
end

function Core.doRite(s: State, rt: Runtime): boolean
	if not Core.roomOpen(s, "echo") or s.rites >= Config.Rite.max or get(s, "echoes") < Core.ritePrice(s) then
		return false
	end
	s.rites += 1
	s.cur.echoes = 0
	for _, id in Config.RoomById.echo.board :: { string } do
		s.lv[id] = nil
	end
	rt.fields.echo = {}
	rt.dirty = true
	emit(rt, "rite", s.rites)
	return true
end

-- ================================================================ bosses
-- nil when the fight can start
function Core.fightBlock(s: State, rt: Runtime, roomId: string): (string?, any?)
	local room = Config.RoomById[roomId]
	if not room or not room.boss or not Core.roomOpen(s, roomId) then
		return "locked"
	elseif rt.fight then
		return "busy"
	elseif room.kind == "den" and s.den > 0 then
		return "cooldown", s.den
	end
	local need = Config.BossNeed[room.boss]
	if need and get(s, need.cur) < need.amount then
		return "need", need
	end
	return nil
end

-- Pass the player to get the real fight: guardians never fall in seconds, however strong you are (REF: fights last 10-30 s).
function Core.bossHp(roomId: string, s: State?, rt: Runtime?): number
	local room = Config.RoomById[roomId]
	local boss = Config.Bosses[room.boss :: string]
	local hp = Core.cashAt(room.piece) * boss.hpK
	return if s and rt then math.max(hp, Core.dps(s, rt, boss) * (if boss.id == "captain" then 40 else 18)) else hp
end

function Core.dps(s: State, rt: Runtime, boss: Config.Boss): number
	local st = Core.stats(s, rt)
	local extra = if boss.stat then 1 + math.log10(1 + get(s, boss.stat)) / 6 else 1
	return st.cash * st.cashSpeed * st.damage * extra
end

function Core.startFight(s: State, rt: Runtime, roomId: string): boolean
	if Core.fightBlock(s, rt, roomId) then
		return false
	end
	local boss = Config.Bosses[Config.RoomById[roomId].boss :: string]
	local hp = Core.bossHp(roomId, s, rt)
	local hearts = Core.stats(s, rt).hearts
	rt.fight = { room = roomId, boss = boss.id, hp = hp, max = hp, hearts = hearts, maxHearts = hearts, left = boss.time, t = 0, next = 2.5, hazards = {}, safe = 0, taps = 0, phase = 1, n = 0 }
	emit(rt, "fightStart", { room = roomId, boss = boss.id })
	return true
end

function Core.tap(rt: Runtime)
	if rt.fight then
		rt.fight.taps = math.min(4, rt.fight.taps + 1)
	end
end

-- Hazards, all in room coordinates, all telegraphed for `warn` seconds:
--   flood: the whole arena, safe only inside the bubble at x,z radius r (REF: "get in a bubble")
--   slam: circle x,z,r    line: lane through x,z at angle a, half width w    wave: ring growing from x,z; jump it
Core.WAVE_SPEED = 18
function Core.hazardHits(h: any, x: number, z: number, y: number): boolean
	local dx, dz = x - h.x, z - h.z
	if h.kind == "slam" then
		return dx * dx + dz * dz <= h.r * h.r and y < 14
	elseif h.kind == "line" then
		return math.abs(dx * math.sin(h.a) - dz * math.cos(h.a)) <= h.w and y < 14
	elseif h.kind == "flood" then
		return dx * dx + dz * dz > h.r * h.r
	end
	return false
end

local function endFight(s: State, rt: Runtime, won: boolean, why: string?)
	local f = rt.fight
	rt.fight = nil
	local boss = Config.Bosses[f.boss]
	if won then
		s.kills[boss.id] = (s.kills[boss.id] or 0) + 1
		give(s, "stars", if s.kills[boss.id] == 1 then boss.stars else math.ceil(boss.stars / 4))
		if boss.id == "puffer" then
			s.den = Config.DEN_COOLDOWN
			s.denLevel += 1
			bump(s, "denWins", 1)
			give(s, "bubbles", Core.rate(s, rt, "bubbles") * Config.DEN_BUBBLES)
		else
			bump(s, "bossWins", 1)
			local region = Config.RoomById[f.room].region
			if region == s.voyage + 1 then
				s.key = true
			elseif region <= s.voyage and not s.passed[tostring(region)] then
				s.passed[tostring(region)] = true
				emit(rt, "gateOpen", region)
			end
		end
	end
	emit(rt, "fightEnd", { won = won, boss = boss.id, why = why, key = s.key })
end

local function stepFight(s: State, rt: Runtime, dt: number, pos: Pos)
	local f = rt.fight
	if pos.room ~= f.room then
		f.away = (f.away or 0) + dt
		if f.away > 2 then
			endFight(s, rt, false, "left")
		end
		return
	end
	f.away = 0
	local boss = Config.Bosses[f.boss]
	f.t += dt
	f.left -= dt
	f.safe = math.max(0, f.safe - dt)
	local dps = Core.dps(s, rt, boss)
	f.hp -= dps * dt * (1 + 0.15 * f.taps)
	f.taps = math.max(0, f.taps - dt * 4)
	if f.hp <= 0 then
		return endFight(s, rt, true)
	elseif f.left <= 0 then
		return endFight(s, rt, false, "time")
	end
	local phases = #boss.phases
	f.phase = math.clamp(phases - math.ceil(f.hp / f.max * phases) + 1, 1, phases)
	f.next -= dt
	if f.next <= 0 then
		f.next = boss.gap * (if f.phase == phases and phases > 1 then 0.8 else 1)
		f.n += 1
		local pattern = boss.phases[f.phase]
		local kind = pattern[(f.n - 1) % #pattern + 1]
		local h: any = { id = rt.nextId, kind = kind, x = pos.x, z = pos.z, warn = 1.1, age = 0 }
		rt.nextId += 1
		if kind == "slam" then
			h.r = 9 + f.phase
		elseif kind == "line" then
			h.a = math.atan2(pos.z, pos.x)
			h.x, h.z, h.w = 0, 0, 4.5
		elseif kind == "flood" then
			local ang = rt.rand() * math.pi * 2
			h.x, h.z, h.r, h.warn = math.cos(ang) * 15, math.sin(ang) * 15, 7, 2.2
			f.next += 1.3 -- the next attack waits until the flood has passed
		else
			h.x, h.z, h.warn = 0, 0, 0.8
		end
		table.insert(f.hazards, h)
		emit(rt, "hazard", h)
	end
	local hit = false
	for i = #f.hazards, 1, -1 do
		local h = f.hazards[i]
		local before = h.age
		h.age += dt
		if h.kind == "wave" then
			local r1 = (h.age - h.warn) * Core.WAVE_SPEED
			if r1 > 0 then
				local r0 = math.max(0, before - h.warn) * Core.WAVE_SPEED
				local d = math.sqrt(pos.x ^ 2 + pos.z ^ 2)
				if d >= r0 and d <= r1 and pos.y < 2.2 then
					hit = true
				end
				if r1 > 40 then
					table.remove(f.hazards, i)
				end
			end
		elseif h.age >= h.warn then
			if Core.hazardHits(h, pos.x, pos.z, pos.y) then
				hit = true
			end
			table.remove(f.hazards, i)
		end
	end
	if hit and f.safe <= 0 then
		f.hearts -= 1
		f.safe = 1.5
		emit(rt, "hurt", f.hearts)
		if f.hearts <= 0 then
			endFight(s, rt, false, "hearts")
		end
	end
end

-- ================================================================ automation
local AUTO_BOARD = { autoCash = "office", autoFuelBoard = "fuel", autoFishBoard = "fishing", autoMagmaBoard = "forge" }
local function autoBuy(s: State, rt: Runtime)
	for flag, roomId in AUTO_BOARD do
		if s.hall[flag] and Core.roomOpen(s, roomId) then
			for _, id in Config.RoomById[roomId].board :: { string } do
				local u = Config.Upgrades[id]
				local l = s.lv[id] or 0
				if l < u.max and Core.upgradePrice(u, l) <= get(s, u.cur) * 0.5 then
					Core.buyUpgrade(s, rt, id, 1)
				end
			end
		end
	end
end

-- Which crew pool rolls while you are elsewhere: the best one you have opened.
function Core.awayPool(s: State): string?
	local best = nil
	for _, r in Config.Rooms do
		if r.pool and Core.roomOpen(s, r.id) and get(s, "cash") >= Core.rankPrice(r.pool) then
			best = r.pool
		end
	end
	return best
end

-- ================================================================ tick
function Core.tick(s: State, rt: Runtime, dt: number, pos: Pos?)
	local p: Pos = pos or NOWHERE
	local st = Core.stats(s, rt)
	s.stats.time += dt
	s.session += dt
	if s.den > 0 then
		s.den = math.max(0, s.den - dt)
	end
	for kind, left in s.potions do
		if left <= dt then
			s.potions[kind] = nil
			rt.dirty = true
		else
			s.potions[kind] = left - dt
		end
	end

	give(s, "cash", st.cash * st.cashSpeed * dt)
	give(s, "bubbles", Core.rate(s, rt, "bubbles") * dt)
	give(s, "sugar", Core.rate(s, rt, "sugar") * dt)
	if Core.roomOpen(s, "forge") then
		s.gauge = math.min(Core.forgeCap(s, rt), s.gauge + Core.rate(s, rt, "magma") * dt)
		if s.hall.autoMagma or (p.room == "forge" and p.x ^ 2 + p.z ^ 2 < 100) then
			rt.t.forge = (rt.t.forge or 0) + dt
			if rt.t.forge >= 1 and s.gauge > 0 then
				rt.t.forge = 0
				give(s, "magma", s.gauge)
				if not s.hall.autoMagma then
					emit(rt, "pickup", { cur = "magma", n = s.gauge, room = "forge", x = 0, z = 0 })
				end
				s.gauge = 0
			end
		end
	end

	for roomId in Config.Fields do
		stepField(s, rt, roomId, dt, p)
	end

	local share = if s.hall.autoSalvage2 then 0.6 elseif s.hall.autoSalvage then 0.25 else 0
	local here = p.room and Config.RoomById[p.room]
	for _, r in Config.Rooms do
		local zone = r.zone
		if zone and Core.roomOpen(s, r.id) then
			local inside = here == r and math.abs(p.x) < 22 and math.abs(p.z) < 22
			local speed = if inside then 1 else share
			if speed > 0 then
				local crates, every, luck = Core.zoneRate(s, rt, zone)
				rt.t[r.id] = (rt.t[r.id] or 0) + dt * speed
				local n = 0
				while rt.t[r.id] >= every and n < 8 do
					rt.t[r.id] -= every
					n += 1
				end
				if n > 0 then
					local got = Core.salvage(s, rt, zone, crates * n, luck)
					if inside then
						emit(rt, "salvage", { zone = zone, got = got })
					end
				end
			end
		end
	end

	local poolId = if here and Core.roomOpen(s, here.id) then here.pool else nil
	if s.set.autoRoll then
		if not poolId and Core.canRollAway(s) then
			poolId = Core.awayPool(s)
		end
		if poolId then
			rt.t.rank = (rt.t.rank or 0) + dt
			if rt.t.rank >= Core.rankTime(s, rt) then
				rt.t.rank = 0
				Core.rollRank(s, rt, poolId)
			end
		end
	end

	if Core.roomOpen(s, "fishing") then
		local onPier = p.room == "fishing" and math.abs(p.x) < 8 and math.abs(p.z) < 8
		local speed = if onPier then 1 elseif s.hall.autoFish then 0.25 else 0
		if speed > 0 then
			rt.t.fish = (rt.t.fish or 0) + dt * speed
			local every = Core.fishTime(s, rt)
			local n = 0
			while rt.t.fish >= every and n < 10 do
				rt.t.fish -= every
				n += 1
				catch(s, rt, not onPier)
			end
		end
	end

	rt.t.auto = (rt.t.auto or 0) + dt
	if rt.t.auto >= 0.5 then
		rt.t.auto = 0
		autoBuy(s, rt)
	end
	if s.set.autoPassage and Core.canAuto(s) then
		for _ = 1, 3 do
			if not Core.buyPassage(s, rt) then
				break
			end
		end
	end

	if rt.fight then
		stepFight(s, rt, dt, p)
	end
end

-- ================================================================ manual roll (own cooldown, so it can't outrun auto)
function Core.manualRoll(s: State, rt: Runtime, roomId: string?): boolean
	local room = roomId and Config.RoomById[roomId]
	if not room or not room.pool or not Core.roomOpen(s, room.id) or s.set.autoRoll then
		return false
	end
	if s.stats.time - (rt.t.manual or -100) < Core.rankTime(s, rt) then
		return false
	end
	rt.t.manual = s.stats.time
	return Core.rollRank(s, rt, room.pool) ~= nil
end

-- Stage of the boat, 1..24: three looks per region, from furthest passage reached.
function Core.boatStage(maxPiece: number): number
	local i = Core.regionOf(math.max(1, maxPiece))
	local r = Config.Regions[i]
	return (i - 1) * 3 + 1 + math.min(2, math.floor((math.max(1, maxPiece) - r.from) / (r.to - r.from + 1) * 3))
end

return Core
