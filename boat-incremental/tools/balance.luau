-- Plays the real Core like a sensible free player, and fits the cash price curve to a pacing plan.
-- Run from the project folder:
--   lune run tools/balance.luau run [seeds] [dt] [v]   timeline table (default: 3 seeds, dt 0.2; v = details)
--   lune run tools/balance.luau fit [seeds] [dt] [v] [last region]   rewrites src/shared/Balance.luau, then reports
local fs = require("@lune/fs")
local process = require("@lune/process")
local Config = require("../src/shared/Config") :: any
local Core = require("../src/shared/Core") :: any
local Balance = require("../src/shared/Balance") :: any

local MODE = process.args[1] or "run"
local SEEDS = tonumber(process.args[2]) or 3
local DT = tonumber(process.args[3]) or 0.2
local VERBOSE = process.args[4] == "v"
local LAST = tonumber(process.args[5]) or 8 -- stop fitting after this region

-- Pacing plan: minutes at which each of the 8 voyages should happen.
local PLAN = { 14, 30, 51, 85, 121, 159, 190, 240 }
local FIRST = { [11] = 0.42, [22] = 1.5, [42] = 3.4, [62] = 5.8, [81] = 8.7, [102] = 12.2 } -- region 1 rooms, minutes
local MAP_TIME = 2 -- seconds to open the map and pick a room
local DOOR = 40 -- studs from the boardwalk to the middle of a room
local MISS = 0.06 -- chance the player fails to react to a boss attack
local LIMIT = 9 * 3600

local PRODUCE = { fuel = true, gems = true, bubbles = true, fish = true, magma = true, sugar = true, echoes = true }
local SPEEDS = { gemGrow = "gems", gemPlots = "gems", fuelCount = "fuel", echoCount = "echoes", fishSpeed = "fish", fishLuck = "fish", magmaCap = "magma" }
local WEIGHT = { cash = 1, cashSpeed = 1, luck = 0.35, crates = 0.35, salvageSpeed = 0.35, rankLuck = 0.3, rankSpeed = 0.3, damage = 0.12, shiny = 0.2, hearts = 0.4, walk = 0.25, range = 0.15 }
local FIELD = { fuel = "fuel", gems = "gems", echo = "echoes" }

-- ================================================================ simulation
local Sim = {}
Sim.__index = Sim

local function deep(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deep(x)
	end
	return out
end

local function roller(box: any): () -> number
	return function()
		box.a = (box.a * 48271) % 2147483647
		return (box.a - 1) / 2147483646
	end
end

local function newSim(seed: number): any
	local self = setmetatable({ box = { a = (seed * 7919 + 12345) % 2147483647 }, s = Core.newState(), seed = seed }, Sim) :: any
	self.rand = roller(self.box)
	self.rt = Core.newRuntime(self.rand)
	self.pos = { room = nil, x = 0, z = 0, y = 0, piece = 0 }
	self.b = {
		last = 0, wait = 0, waitAt = 0, waits = {}, arrive = {}, voyages = {}, passed = {}, seen = {}, visit = {}, lastPiece = 0, lastMax = 0,
		boards = {}, retry = 0, pearl = 0, front = -99, fights = {}, lost = 0, topCash = 0, stood = {},
	}
	self.s.set.autoRoll = true
	return self
end

function Sim:clone(): any
	local c = setmetatable({ seed = self.seed, box = deep(self.box), s = deep(self.s), pos = deep(self.pos), b = deep(self.b) }, Sim) :: any
	c.rand = roller(c.box)
	c.rt = deep(self.rt)
	c.rt.rand = c.rand
	return c
end

function Sim:time(): number
	return self.s.stats.time
end

function Sim:bought()
	local t, b = self:time(), self.b
	local gap = t - b.last
	if gap > b.wait then
		b.wait, b.waitAt = gap, b.last
	end
	if gap > 150 then
		table.insert(b.waits, { b.last, gap, self.s.voyage, self.s.piece })
	end
	b.last = t
end

function Sim:first(key: string)
	if not self.b.seen[key] then
		self.b.seen[key] = self:time()
	end
end

function Sim:tick(dt: number)
	local s, rt, b = self.s, self.rt, self.b
	Core.tick(s, rt, dt, self.pos)
	if s.set.autoPassage and s.voyage >= 1 then -- the server ticks at 0.1 s; keep the same passages per second
		for _ = 1, math.floor(30 * dt - 3 + 0.5) do
			if not Core.buyPassage(s, rt) then
				break
			end
		end
	end
	for _, e in rt.events do
		if e.kind == "upgrade" or e.kind == "passage" then
			self:bought()
		elseif e.kind == "fightEnd" then
			b.result = e.data
		elseif e.kind == "gateOpen" then
			b.passed[e.data] = self:time()
		elseif e.kind == "salvage" or e.kind == "finale" then
			self:first(e.kind)
		end
	end
	if #rt.events > 0 then
		rt.events = {}
	end
	b.topCash = math.max(b.topCash, s.cur.cash)
	if s.piece ~= b.lastPiece then
		self:bought()
		for p = b.lastMax + 1, s.maxPiece do
			b.arrive[p] = self:time()
		end
		b.lastMax, b.lastPiece = s.maxPiece, s.piece
	end
end

function Sim:run(seconds: number)
	local left = seconds
	while left > 1e-6 do
		local d = math.min(DT, left)
		self:tick(d)
		left -= d
	end
end

function Sim:walk(studs: number)
	self:run(studs / Core.stats(self.s, self.rt).walk)
end

-- Map, then through the door to the middle of the room.
function Sim:go(roomId: string)
	local pos = self.pos
	if pos.room == roomId then
		return
	end
	local piece = Config.RoomById[roomId].piece
	local near = not pos.room and math.abs(pos.piece - piece) < 8
	pos.room, pos.x, pos.z, pos.y = nil, 0, 0, 0
	if near then
		self:walk(math.abs(pos.piece - piece) * Config.PIECE)
	else
		self:run(MAP_TIME)
	end
	pos.piece = piece
	self:walk(DOOR)
	pos.room = roomId
end

-- ================================================================ judgement
-- The guardian that matters now: the one for the key, or the same one again after its voyage.
function Sim:guardian(): any
	local s = self.s
	local region = if s.voyage > 0 and not s.passed[tostring(s.voyage)] then s.voyage else s.voyage + 1
	return if s.key then nil else Config.RoomById["boss" .. region]
end

function Sim:needs(cur: string): boolean
	local s = self.s
	local room = self:guardian()
	local need = room and Config.BossNeed[room.boss]
	return (need and need.cur == cur) or Core.passage(math.min(Config.TOTAL, s.piece + 1)) == cur or (cur == "fish" and Core.roomOpen(s, "pearls"))
		or (cur == "sugar" and Core.roomOpen(s, "factory")) or (cur == "echoes" and Core.roomOpen(s, "echo"))
end

local function level(n: number): number
	return math.min(Config.CARGO_MAX, (math.sqrt(8 * n + 1) - 1) / 2)
end

function Sim:zoneLeft(zoneId: string): number
	local counts = self.s.cargo[zoneId] or {}
	local now, full = 1, 1
	for i, item in Config.Zones[zoneId].items do
		now += item.cash * level(counts[tostring(i)] or 0)
		full += item.cash * Config.CARGO_MAX
	end
	return math.log(full / now)
end

-- Everything the open rooms still sell, with a guess at how much each is worth.
function Sim:pending(): any
	local s = self.s
	local list = {}
	for _, r in Config.Rooms do
		if s.piece < r.piece then
			break
		end
		for _, id in r.board or {} do
			local u = Config.Upgrades[id]
			local l = s.lv[id] or 0
			if l < u.max then
				local gain
				if u.kind == "flat" then
					local base = Config.StatBase[u.stat] + u.amt * l
					gain = math.log((base + u.amt) / base)
				else
					gain = math.log(Core.upgradeEffect(u.kind, u.amt, l + 1) / Core.upgradeEffect(u.kind, u.amt, l))
				end
				table.insert(list, { room = r.id, kind = "up", id = id, cur = u.cur, price = Core.upgradePrice(u, l), stat = u.stat, gain = gain })
			end
		end
		if r.zone and self:zoneLeft(r.zone) > 0.02 then
			for _, d in Config.ZoneUpgrades do
				local l = s.zlv[r.zone] and s.zlv[r.zone][d.key] or 0
				if l < d.max then
					local base = if d.kind == "flat" then 1 + l else 1 + d.amt * l
					table.insert(list, { room = r.id, kind = "up", id = `zone:{r.zone}:{d.key}`, cur = Config.Zones[r.zone].cur, price = Core.zonePrice(r.zone, d.key, l), stat = "crates", gain = 1.5 * math.log((base + d.amt) / base) })
				end
			end
		end
		if r.tree then
			for _, n in Config.Trees[r.tree].nodes do
				if Core.nodeState(s, n.id) == "open" then
					table.insert(list, { room = r.id, kind = "node", id = n.id, cur = n.cur, price = Core.nodePrice(n), stat = n.stat, gain = if n.flat then 0.2 else math.log(n.mult), bonus = 0.05 })
				end
			end
		end
		if r.hall then
			for _, p in Config.Halls[r.hall] do
				if not s.hall[p.id] then
					table.insert(list, { room = r.id, kind = "poster", id = p.id, cur = p.cur, price = Core.posterPrice(p), stat = "", gain = 0, bonus = if p.group == "PERMANENT" then 1.2 else 0.8 })
				end
			end
		end
	end
	local useful = {}
	for _, c in list do
		if not PRODUCE[c.stat] and not SPEEDS[c.stat] then
			useful[c.cur] = true
		end
	end
	for _, c in list do
		c.makes = if PRODUCE[c.stat] then c.stat else SPEEDS[c.stat]
		local w = if c.makes then (if useful[c.makes] or self:needs(c.makes) then 0.6 else 0.02) else (WEIGHT[c.stat] or 0)
		c.worth = c.gain * w + (c.bonus or 0)
	end
	return list
end

-- log gain that some seconds of salvage would bring
function Sim:zoneGain(zoneId: string, seconds: number): number
	local s = self.s
	local z = Config.Zones[zoneId]
	local crates, every, luck = Core.zoneRate(s, self.rt, zoneId)
	local share = if s.hall.autoSalvage2 then 0.6 elseif s.hall.autoSalvage then 0.25 else 0
	local n = crates / every * seconds * (1 - share)
	local counts = s.cargo[zoneId] or {}
	local now, after, side, pass = 1, 1, 0, 1
	for i = 10, 1, -1 do
		local p = pass * (if i == 1 then 1 else math.min(1, luck / z.items[i].odds))
		pass -= p
		local have = counts[tostring(i)] or 0
		local a, b = level(have), level(have + n * p)
		now += z.items[i].cash * a
		after += z.items[i].cash * b
		side += z.items[i].sideAmt * (b - a)
	end
	return math.log(after / now) + side * 0.5
end

function Sim:rankGain(poolId: string, seconds: number): number
	local s, rt = self.s, self.rt
	local st = Core.stats(s, rt)
	local price, every = Core.rankPrice(poolId), Core.rankTime(s, rt)
	if price > Core.rate(s, rt, "cash") * every * 0.6 then
		return 0
	end
	local floor = math.huge
	for i = 1, st.slots do
		local r = Config.RankById[s.equip[i] or ""]
		floor = math.min(floor, if r then r.stats.cash else 1)
	end
	local gain, pass = 0, 1
	for i = 12, 1, -1 do
		local r = Config.Pools[poolId].ranks[i]
		local p = pass * (if i == 1 then 1 else math.min(1, st.rankLuck / r.odds))
		pass -= p
		if r.stats.cash > floor and not s.ranks[r.id] then
			gain = math.max(gain, (1 - (1 - p) ^ (seconds / every)) * math.log(r.stats.cash / floor))
		end
	end
	return gain
end

-- currency per second standing at its station, per second elsewhere, and the station
function Sim:income(cur: string): (number, number, string?)
	local s, rt = self.s, self.rt
	local st = Core.stats(s, rt)
	if cur == "fish" then
		if not Core.roomOpen(s, "fishing") then
			return 0, 0, nil
		end
		local v, pass = 0, 1
		for i = #Config.Fish, 1, -1 do
			local p = pass * (if i == 1 then 1 else math.min(1, st.fishLuck / Config.Fish[i].odds))
			pass -= p
			v += p * Config.Fish[i].value
		end
		local r = v * st.fish / Core.fishTime(s, rt)
		return r, if s.hall.autoFish then r / 4 else 0, "fishing"
	end
	for id, c in FIELD do
		if c == cur then
			if not Core.roomOpen(s, id) then
				return 0, 0, nil
			end
			local f = Config.Fields[id]
			local cap = math.min(24, st[f.stat])
			local per = if f.grid then math.min(3, cap / (f.every / st.gemGrow + 4)) else math.min(1 / f.every, 0.8 + cap * 0.12)
			local r = per * Core.fieldValue(s, rt, id, false) * (1 + (f.goldMult - 1) / f.goldOdds)
			local away = if s.hall[f.auto] then (if f.grid then cap * st.gemGrow / f.every else math.max(1, cap / 5) / f.every) * st[cur] else 0
			return r + away, away, id
		end
	end
	local r = Core.rate(s, rt, cur)
	return r, r, nil
end

-- When nothing has been affordable for a while, longer goals start to look fine.
function Sim:patience(): number
	return 1 + math.max(0, self:time() - self.b.last - 30) / 20
end

-- Is this worth paying for right now?
function Sim:good(c: any): boolean
	if c.worth < 0.004 then
		return false
	end
	local s, rt = self.s, self.rt
	local patience = self:patience()
	local inc = self:income(c.cur)
	local secs = if inc > 0 then c.price / inc elseif Core.get(s, c.cur) > 0 then 0 else math.huge
	local room = self:guardian()
	local need = room and Config.BossNeed[room.boss]
	if need and need.cur == c.cur and s.piece >= room.piece - 6 and Core.get(s, c.cur) - c.price < need.amount and secs > 10 then
		if c.makes ~= c.cur or secs / (math.exp(c.gain) - 1) > 0.5 * need.amount / math.max(1e-9, inc) then
			return false -- saving for the guardian
		end
	end
	if c.kind == "poster" then
		return secs < 400 * patience
	elseif c.makes == c.cur then
		return secs / (math.exp(c.gain) - 1) < 420 * patience
	elseif c.cur == "cash" then
		return secs / (math.exp(c.worth) - 1) < (if Core.passageBlock(s, rt) == "rate" then 1500 else 420) * patience
	end
	return secs / c.worth < 1500 * patience
end

-- ================================================================ actions
function Sim:shop(roomId: string)
	self:go(roomId)
	self.b.visit[roomId] = self:time()
	local s, rt = self.s, self.rt
	local clicks, n = {}, 0
	for _ = 1, 400 do
		local best, score = nil, 0
		for _, c in self:pending() do
			if c.room == roomId and c.price <= Core.get(s, c.cur) and self:good(c) and c.worth / c.price > score then
				best, score = c, c.worth / c.price
			end
		end
		if not best then
			break
		end
		local ok = if best.kind == "up" then Core.buyUpgrade(s, rt, best.id, 1) > 0 elseif best.kind == "node" then Core.buyNode(s, rt, best.id) else Core.buyPoster(s, rt, best.id)
		assert(ok, "bot could not buy " .. best.id)
		self:bought()
		self:first("upgrade")
		self:first(best.kind .. ":" .. best.id)
		if not clicks[best.id] then
			clicks[best.id] = true
			n += 1
		end
	end
	self:run(0.6 + 0.4 * n)
end

function Sim:collect(roomId: string, seconds: number, goal: () -> boolean)
	self:go(roomId)
	local s, rt, pos = self.s, self.rt, self.pos
	local t = 0
	while t < seconds do
		local best, dist = nil, math.huge
		for _, p in rt.fields[roomId] or {} do
			local d = math.sqrt((p.x - pos.x) ^ 2 + (p.z - pos.z) ^ 2)
			local eta = if p.g >= 1 then d else d + (1 - p.g) * 200
			if eta < dist then
				best, dist = p, eta
			end
		end
		if best then
			local dx, dz = best.x - pos.x, best.z - pos.z
			local d = math.sqrt(dx * dx + dz * dz)
			local step = math.min(d, Core.stats(s, rt).walk * 0.85 * DT)
			if d > 0.01 then
				pos.x += dx / d * step
				pos.z += dz / d * step
			end
		end
		self:tick(DT)
		t += DT
		if t % 2 < DT and goal() then
			break
		end
	end
	pos.x, pos.z = 0, 0
end

function Sim:stay(roomId: string, seconds: number, goal: (() -> boolean)?)
	self:go(roomId)
	local t = 0
	while t < seconds do
		self:run(2)
		t += 2
		if goal and goal() then
			break
		end
	end
end

function Sim:fight(roomId: string): boolean
	local s, rt, b, pos = self.s, self.rt, self.b, self.pos
	self:go(roomId)
	pos.x, pos.z = 12, 0
	self:run(1)
	if not Core.startFight(s, rt, roomId) then
		return false
	end
	b.result = nil
	local t0 = self:time()
	local judged, tapAt, air = {}, 0, 0
	while rt.fight do
		local dt = 0.1
		tapAt += dt
		if tapAt > 0.35 then
			tapAt = 0
			Core.tap(rt)
		end
		local bx, bz = 0, 0
		air = math.max(0, air - dt)
		for _, h in rt.fight.hazards do
			if judged[h.id] == nil then
				judged[h.id] = self.rand() >= MISS
			end
			if judged[h.id] and h.age > 0.25 then
				local dx, dz = pos.x - h.x, pos.z - h.z
				local d = math.sqrt(dx * dx + dz * dz)
				if h.kind == "wave" then
					local r = (h.age - h.warn) * Core.WAVE_SPEED
					if air <= 0 and r > d - 6 and r < d + 1 then
						air = 0.7
					end
				elseif h.kind == "flood" then
					if d > h.r * 0.5 then
						bx, bz = bx - dx / d * 2, bz - dz / d * 2
					end
				elseif h.kind == "slam" and d < h.r + 1.5 then
					if d < 0.1 then
						dx, dz = -pos.x, -pos.z + 0.1
						d = math.sqrt(dx * dx + dz * dz)
					end
					bx, bz = bx + dx / d, bz + dz / d
				elseif h.kind == "line" then
					local off = dx * math.sin(h.a) - dz * math.cos(h.a)
					if math.abs(off) < h.w + 1.5 then
						local side = if off >= 0 then 1 else -1
						bx, bz = bx + math.sin(h.a) * side, bz - math.cos(h.a) * side
					end
				end
			end
		end
		local d = math.sqrt(bx * bx + bz * bz)
		if d > 0.01 then
			local step = Core.stats(s, rt).walk * dt
			pos.x = math.clamp(pos.x + bx / d * step, -30, 30)
			pos.z = math.clamp(pos.z + bz / d * step, -32, 32)
		end
		pos.y = if air > 0 and air < 0.62 then 4 else 0
		self:tick(dt)
	end
	pos.x, pos.z, pos.y = 0, 0, 0
	local won = b.result and b.result.won
	table.insert(b.fights, `{roomId} {if won then "won" else "LOST"} {math.floor(self:time() - t0 + 0.5)}s`)
	if won then
		self:bought()
	else
		b.lost += 1
		b.retry = self:time() + 45
	end
	return won
end

function Sim:canWin(roomId: string): boolean
	local s, rt = self.s, self.rt
	if self:time() < self.b.retry or Core.fightBlock(s, rt, roomId) then
		return false
	end
	local boss = Config.Bosses[Config.RoomById[roomId].boss]
	return Core.dps(s, rt, boss) * math.min(boss.time, 60) > Core.bossHp(roomId, s, rt)
end

-- One line on what the player makes, for tuning Config.
function Sim:economy(): string
	local s, rt = self.s, self.rt
	local st = Core.stats(s, rt)
	local crates, every = Core.zoneRate(s, rt, "grotto")
	local out = string.format("cash %.0e/s luck %.1f hauls %.0f/s rankLuck %.1f |", Core.rate(s, rt, "cash"), st.luck, crates / every, st.rankLuck)
	for _, cur in { "fuel", "gems", "bubbles", "fish", "magma", "sugar", "echoes" } do
		local r = self:income(cur)
		if r > 0 then
			out ..= string.format(" %s %.1e/s (%.0e)", cur, r, Core.get(s, cur))
		end
	end
	return out
end

-- How full this region's boards are, noted as the player sails on.
function Sim:snapshot(region: number)
	local s = self.s
	local out = {}
	for _, r in Config.Rooms do
		if r.region == region and s.piece >= r.piece then
			for _, id in r.board or {} do
				table.insert(out, `{id} {s.lv[id] or 0}/{Config.Upgrades[id].max}`)
			end
			if r.zone then
				local l = s.zlv[r.zone] or {}
				table.insert(out, `{r.zone} {l.crates or 0},{l.speed or 0},{l.luck or 0} full {math.floor(100 * math.exp(-self:zoneLeft(r.zone)) + 0.5)}%`)
			end
			for name, group in { [r.tree or ""] = r.tree and Config.Trees[r.tree].nodes, [r.hall or ""] = r.hall and Config.Halls[r.hall] } do
				if group then
					local n = 0
					for _, x in group do
						n += if s.tree[x.id] or s.hall[x.id] then 1 else 0
					end
					table.insert(out, `{name} {n}/{#group}`)
				end
			end
		end
	end
	table.insert(out, `slots {Core.stats(s, self.rt).slots}, stars {s.cur.stars}, rites {s.rites}, crew {table.concat(s.equip, " ")}`)
	self.b.boards[region] = table.concat(out, ", ")
end

function Sim:frontier()
	local began = self:time()
	local s, rt, pos = self.s, self.rt, self.pos
	local last = "home"
	for _, r in Config.Rooms do
		if s.piece >= r.piece then
			last = r.id
		end
	end
	local from = Config.RoomById[last].piece
	if pos.room == last then
		pos.room, pos.piece = nil, from
		self:walk(DOOR)
	elseif pos.room or pos.piece < from - 1 then
		pos.room = nil
		self:run(MAP_TIME)
		pos.piece = from
	end
	self:walk(math.max(0, s.piece - pos.piece) * Config.PIECE)
	pos.piece = s.piece
	local start = self:time()
	while self:time() - start < 45 do
		if Core.buyPassage(s, rt) then
			self:walk(Config.PIECE)
			pos.piece = s.piece
			self:first("passage")
		else
			local why, d = Core.passageBlock(s, rt)
			local wait = if s.piece < 11 then 60 else 4
			if why ~= "cost" or (d.price - Core.get(s, "cash")) / Core.rate(s, rt, "cash") > wait then
				break
			end
			self:run(DT)
		end
	end
	self.b.front = self:time()
	if self:time() == began then
		self:run(1)
	end
end

-- Berths first, then potions with what is left. True when a trip was made.
function Sim:useStars(): boolean
	local s, rt = self.s, self.rt
	local stars = s.cur.stars
	local now = 1.7e9 + self.seed * 98765 + self:time()
	for _, r in Config.Rooms do
		if r.stock and s.piece >= r.piece and stars >= 25 then
			for _, e in (Core.merchantStock(s, r.stock, now)) do
				local w = Config.WareById[e.id]
				if w.slot and not s.slots[w.slot] and e.left > 0 and stars >= w.price.amount then
					self:go(r.id)
					self:run(2)
					if Core.buyWare(s, rt, r.stock, e.id, now) then
						self:first("slot" .. w.slot)
						self:bought()
					end
					return true
				end
			end
		end
	end
	local spare = stars - (if not s.slots.a then 25 elseif not s.slots.b and s.voyage >= 4 then 60 elseif not s.slots.c and s.voyage >= 6 then 120 else 0)
	if spare >= 10 and s.voyage >= 3 and not s.potions["local"] then
		Core.buyWare(s, rt, "stars", "pLocal", now)
	elseif spare >= 25 and not s.potions.cash then
		Core.buyWare(s, rt, "stars", "pCash", now)
	elseif spare >= 25 and not s.potions.luck then
		Core.buyWare(s, rt, "stars", "pLuck", now)
	end
	return false
end

-- One decision and the time it takes.
function Sim:step()
	local s, rt, b, pos = self.s, self.rt, self.b, self.pos
	local now = self:time()
	for i in Config.Gifts do
		Core.claimGift(s, rt, i)
	end
	for _, m in Config.Miles do
		if not s.miles[m.id] then
			Core.claimMile(s, rt, m.id)
		end
	end
	if self:useStars() then
		return
	end
	local list = self:pending()

	-- set sail, after picking up the "keep" posters that are nearly within reach
	if s.key then
		s.set.autoPassage = false
		local wait = false
		for _, c in list do
			if c.kind == "poster" and Config.PosterById[c.id].group == "PERMANENT" then
				local inc = self:income(c.cur)
				wait = wait or (inc > 0 and (c.price - Core.get(s, c.cur)) / inc < 120)
			end
		end
		if not Core.voyageBlock(s) and not (wait and now - b.keyAt < 240) then
			self:snapshot(s.voyage + 1)
			self:go("boss" .. s.voyage + 1)
			self:run(3)
			assert(Core.doVoyage(s, rt), "voyage refused")
			b.voyages[s.voyage] = self:time()
			b.lastPiece = s.piece
			self:bought()
			b.visit = {}
			pos.room, pos.piece, pos.x, pos.z = nil, s.piece, 0, 0
			s.set.autoPassage = true
			return
		end
	end

	local guardian = self:guardian()
	if guardian and s.piece >= guardian.piece and not s.passed["8"] and self:canWin(guardian.id) then
		if self:fight(guardian.id) then
			b.keyAt = self:time()
		end
		return
	end
	if Core.roomOpen(s, "den") and (s.voyage < 5 or s.denLevel < 3) and self:canWin("den") then
		self:fight("den")
		return
	end

	-- passages: walked on the first voyage, automatic afterwards unless saving for something better
	local cur, price = Core.passage(math.min(Config.TOTAL, s.piece + 1))
	local inc = math.max(1e-9, (self:income(cur)))
	local saving = nil
	for _, c in list do
		if c.cur == cur and c.price > price and (c.makes == cur or cur == "cash") and c.price / inc < 75
			and c.price / inc / (math.exp(c.gain) - 1) < 150 and self:good(c) and (not saving or c.price < saving.price) then
			saving = c
		end
	end
	if saving and Core.get(s, cur) > saving.price * 1.5 then
		saving = nil
	end
	if s.voyage == 0 then
		if s.piece < 11 then
			return self:frontier()
		end
		local cash, n, p = Core.get(s, "cash"), 0, s.piece
		local nextRoom = false
		while p < Config.Regions[1].to and n < 25 and cash >= Core.cashAt(p + 1) do
			cash -= Core.cashAt(p + 1)
			p += 1
			n += 1
			for _, r in Config.Rooms do
				nextRoom = nextRoom or r.piece == p
			end
		end
		if not s.key and not saving and not Core.passageBlock(s, rt) and (nextRoom or n >= 5 or now - b.front > 25) then
			return self:frontier()
		end
	else
		s.set.autoPassage = not s.key and not saving
	end

	-- shopping trip: the room with the most value ready to buy
	local rooms = {}
	for _, c in list do
		if c.price <= Core.get(s, c.cur) and self:good(c) then
			rooms[c.room] = (rooms[c.room] or 0) + c.worth
		end
	end
	local best, score = nil, 0.03
	for _, r in Config.Rooms do
		local v = rooms[r.id]
		if v and (now - (b.visit[r.id] or -99) > 25 or v > 0.4 or pos.room == r.id) and v > score then
			best, score = r.id, v
		end
	end
	if best then
		return self:shop(best)
	end

	if Core.roomOpen(s, "echo") and s.rites < Config.Rite.max and Core.get(s, "echoes") >= Core.ritePrice(s) then
		self:go("echo")
		self:run(2)
		if Core.doRite(s, rt) then
			self:first("rite" .. s.rites)
			self:bought()
		end
		return
	end

	-- pearls: trade once the haul covers the next thing the shrine sells
	local need = guardian and Config.BossNeed[guardian.boss]
	if Core.roomOpen(s, "pearls") and now - b.pearl > 60 and not (need and need.cur == "fish" and s.piece >= guardian.piece - 6) then
		local want = math.huge
		for _, c in list do
			if c.cur == "pearls" then
				want = math.min(want, c.price - Core.get(s, "pearls"))
			end
		end
		if want < math.huge and Core.pearlPreview(s, rt) >= math.max(1, want) then
			self:go("pearls")
			self:run(1.5)
			Core.tradePearls(s, rt)
			b.pearl = now
			return
		end
	end

	-- where to stand next: log gain per second, judged by eye (noise)
	local options = {}
	local function option(room: string, value: number, how: string)
		if value > 0 then
			table.insert(options, { room = room, v = value * (0.7 + 0.6 * self.rand()) * (if pos.room == room then 1.15 else 1), how = how })
		end
	end
	for _, r in Config.Rooms do
		if s.piece < r.piece then
			break
		end
		if r.zone then
			option(r.id, self:zoneGain(r.zone, 60) / 60, "stay")
		elseif r.pool and not (s.hall.autoRoll and Core.awayPool(s) == r.pool) then
			option(r.id, self:rankGain(r.pool, 60) / 60, "stay")
		end
	end
	local goals = table.clone(list)
	if need and s.piece >= guardian.piece - 10 then
		table.insert(goals, { cur = need.cur, price = need.amount, worth = 5 })
	end
	if cur ~= "cash" and s.piece < Config.TOTAL then
		table.insert(goals, { cur = cur, price = price, worth = 0.5 })
	end
	if Core.roomOpen(s, "echo") and s.rites < Config.Rite.max then
		table.insert(goals, { cur = "echoes", price = Core.ritePrice(s), worth = 1.6 })
	end
	local byStation = {}
	for _, c in goals do
		local from, want = c.cur, c.price - Core.get(s, c.cur)
		if from == "pearls" then
			from, want = "fish", math.max(0, want) ^ 2 * Config.PEARL_COST - Core.get(s, "fish")
		end
		local at, away, station = self:income(from)
		if want <= 0 then
			continue -- already affordable, just not wanted yet
		elseif station and at > 0 then
			local secs = math.max(0, want) / at
			if secs < 900 * self:patience() then
				byStation[station] = math.max(byStation[station] or 0, c.worth / math.max(20, secs) * (1 - away / at))
			end
		elseif from == "magma" and not s.hall.autoMagma and (s.gauge >= want or s.gauge >= Core.forgeCap(s, rt) * 0.9) then
			byStation.forge = math.max(byStation.forge or 0, 0.05 + c.worth / 20)
		end
	end
	for _, room in { "fuel", "gems", "fishing", "echo", "forge" } do
		option(room, byStation[room] or 0, if FIELD[room] then "collect" else "stay")
	end
	table.sort(options, function(a, c)
		return if a.v == c.v then a.room < c.room else a.v > c.v
	end)
	local pick = options[1]
	if not pick then
		return self:run(5)
	end
	b.stood[pick.room] = (b.stood[pick.room] or 0) + 1
	local function ready(): boolean
		if s.voyage == 0 and not saving and not s.key and Core.get(s, "cash") > Core.cashAt(s.piece + 1) * 4 and not Core.passageBlock(s, rt) then
			return true
		end
		if guardian and s.piece >= guardian.piece and self:canWin(guardian.id) then
			return true
		end
		if s.key and not Core.voyageBlock(s) then
			return true
		end
		for _, c in list do
			if c.price <= Core.get(s, c.cur) and c.worth > 0.08 and self:good(c) then
				return true
			end
		end
		return false
	end
	local dwell = 25 + 20 * self.rand()
	if pick.how == "collect" then
		self:collect(pick.room, dwell, ready)
	elseif pick.room == "forge" then
		self:stay("forge", 2)
	else
		self:stay(pick.room, dwell, ready)
	end
end

-- Runs until the frontier reaches `piece`, the clock passes `untilTime`, or the game is finished.
function Sim:play(piece: number, untilTime: number)
	local clock = os.clock()
	while self.s.maxPiece < piece and self:time() < untilTime and not self.s.done do
		self:step()
		assert(os.clock() - clock < 240, "bot stuck")
	end
end

-- ================================================================ report
local function clock(t: number?): string
	if not t then
		return "-"
	end
	return string.format("%d:%02d:%02d", t // 3600, t % 3600 // 60, math.floor(t % 60))
end

local function report(sims: { any })
	local function row(label: string, fn: (any) -> string)
		local out = string.format("%-34s", label)
		for _, sim in sims do
			out ..= string.format("%12s", fn(sim))
		end
		print(out)
	end
	row("seed", function(x) return tostring(x.seed) end)
	for _, k in { "passage", "upgrade", "salvage" } do
		row("first " .. k, function(x) return clock(x.b.seen[k]) end)
	end
	for _, r in Config.Rooms do
		if r.piece > 0 then
			row(`  {r.piece} {r.name}`, function(x) return clock(x.b.arrive[r.piece]) end)
		end
		if string.match(r.id, "^boss") then
			row(`VOYAGE {r.region}`, function(x) return clock(x.b.voyages[r.region]) end)
			row(`  guardian beaten again`, function(x) return clock(x.b.passed[r.region]) end)
		end
	end
	row("FINALE", function(x) return clock(x.b.seen.finale) end)
	row("longest wait", function(x) return clock(x.b.wait) end)
	row("  starting at", function(x) return clock(x.b.waitAt) end)
	row("fights lost", function(x) return tostring(x.b.lost) end)
	row("most cash held", function(x) return string.format("%.1e", x.b.topCash) end)
	if VERBOSE then
		for _, sim in sims do
			print("---- seed", sim.seed)
			for i = 1, 8 do
				print(`region {i}: {sim.b.boards[i] or "not left"}`)
			end
			for _, w in sim.b.waits do
				print(string.format("wait %s from %s, voyage %d piece %d", clock(w[2]), clock(w[1]), w[3], w[4]))
			end
			print("fights: " .. table.concat(sim.b.fights, ", "))
			local got = {}
			for k, t in sim.b.seen do
				if string.find(k, "poster") or string.find(k, "slot") or string.find(k, "rite") then
					table.insert(got, { k, t })
				end
			end
			table.sort(got, function(a, c) return a[2] < c[2] end)
			local o = {}
			for _, x in got do
				table.insert(o, x[1] .. " " .. clock(x[2]))
			end
			print("got: " .. table.concat(o, ", "))
			o = {}
			for k, n in sim.b.stood do
				table.insert(o, `{k} {n}`)
			end
			table.sort(o)
			print("stints: " .. table.concat(o, ", "))
			local never = {}
			for id in Config.Upgrades do
				if not sim.b.seen["up:" .. id] then
					table.insert(never, id)
				end
			end
			for id in Config.NodeById do
				if not sim.b.seen["node:" .. id] then
					table.insert(never, id)
				end
			end
			for id in Config.PosterById do
				if not sim.b.seen["poster:" .. id] then
					table.insert(never, id)
				end
			end
			table.sort(never)
			print("never bought: " .. table.concat(never, " "))
		end
	end
end

local function full(seeds: number): { any }
	local sims = {}
	for i = 1, seeds do
		local t = os.clock()
		local sim = newSim(i)
		sim:play(math.huge, LIMIT)
		if VERBOSE then
			print(string.format("seed %d took %.1f s", i, os.clock() - t))
		end
		table.insert(sims, sim)
	end
	return sims
end

-- ================================================================ fit
local function round(x: number): number
	local e = 10 ^ (math.floor(math.log10(x) + 1e-9) - 2)
	return math.floor(x / e + 0.5) * e
end

local function save()
	local lines = {}
	for _, a in Balance do
		local e = math.floor(math.log10(a[2]) + 1e-9)
		local text = if e < 4 then string.format("%.4g", a[2]) else string.format("%.2fe%d", a[2] / 10 ^ e, e)
		table.insert(lines, `\t\{ {a[1]}, {text} },`)
	end
	fs.writeFile("src/shared/Balance.luau", "--!strict\n-- Cash price of one passage at each anchor. Written by tools/balance.luau; safe to edit by hand.\nreturn {\n" .. table.concat(lines, "\n") .. "\n}\n")
end

local function fit()
	table.clear(Balance)
	Balance[1] = { 1, 1 }
	for _, r in Config.Rooms do
		if r.piece > 0 then
			table.insert(Balance, { r.piece, 1 })
		end
	end
	table.insert(Balance, { Config.TOTAL, 1 })
	local function set(i: number, logp: number)
		Balance[i][2] = round(10 ^ logp)
		local a, b = Balance[i - 1], Balance[i]
		local slope = math.clamp((math.log10(b[2]) - math.log10(a[2])) / (b[1] - a[1]), 0.03, 0.12)
		for j = i + 1, #Balance do -- a guess for what lies ahead, until it is fitted
			Balance[j][2] = 10 ^ (math.log10(b[2]) + slope * (Balance[j][1] - b[1]))
		end
	end
	set(2, math.log10(3.8))
	local sims = {}
	for i = 1, SEEDS do
		sims[i] = newSim(i)
	end
	for i = 2, #Balance do
		local piece = Balance[i][1]
		if Core.regionOf(piece) > LAST then
			process.exit(0)
		end
		local region = Core.regionOf(piece)
		local base = math.log10(Balance[i - 1][2])
		local least = base + 0.012 * (piece - Balance[i - 1][1])
		local target = nil
		if i == #Balance then
			set(i, base + 1)
			break
		elseif i > 2 and piece > Config.LocalPassage[1].from then
			-- a local currency sets the pace here; keep cash in step with income so guardian and voyage stay honest
			local low = math.huge
			for _, x in sims do
				local y = x:clone()
				y:play(piece, LIMIT)
				low = math.min(low, Core.rate(y.s, y.rt, "cash"))
			end
			set(i, math.max(least, math.log10(low * 5)))
		elseif i > 2 then
			if FIRST[piece] then
				target = FIRST[piece] * 60
			elseif region == 7 then
				target = 150
			else
				local start, index, count = 0, 0, 0
				for _, x in sims do
					start += x.b.passed[region - 1] / #sims
				end
				for _, r in Config.Rooms do
					if r.region == region then
						count += 1
						index = if r.piece <= piece then count else index
					end
				end
				target = math.max(600, PLAN[region] * 60 - start) * (0.1 + 0.8 * (index - 1) / (count - 1))
			end
			local lo, hi = least, base + 14
			for _ = 1, 9 do
				local mid = (lo + hi) / 2
				set(i, mid)
				local quick, late = 0, false -- half the players in time, and nobody stuck at a wall
				for _, x in sims do
					local y = x:clone()
					local due = target + (x.b.passed[region - 1] or 0)
					y:play(piece, due + 180)
					if not y.b.arrive[piece] or Balance[i][2] > 25 * Core.rate(y.s, y.rt, "cash") then
						late = true
					elseif y.b.arrive[piece] <= due then
						quick += 1
					end
				end
				if quick * 2 > #sims and not late then
					lo = mid
				else
					hi = mid
				end
			end
			set(i, lo)
		end
		for _, x in sims do
			x:play(piece, LIMIT)
			if Core.regionOf(Balance[i + 1][1]) > region then -- on to the next region before pricing it
				while not x.s.passed[tostring(region)] and x:time() < LIMIT do
					x:step()
				end
			end
		end
		local t = ""
		for _, x in sims do
			t ..= clock(x.b.arrive[piece]) .. "  "
		end
		print(string.format("%5d  %.2e   %starget +%s   %s", piece, Balance[i][2], t, clock(target), sims[1]:economy()))
		if piece == Config.RoomById["boss" .. region].piece and VERBOSE then
			for _, x in sims do
				print("      " .. (x.b.boards[region] or ""))
			end
		end
	end
	save()
end

if MODE == "fit" then
	fit()
end
report(full(SEEDS))
