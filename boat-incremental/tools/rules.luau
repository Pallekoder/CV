-- Headless tests of every rule in src/shared/Core.luau. Run: lune run tools/rules.luau
-- Prints one line per failing check and exits with code 1 if there is any.
local process = require("@lune/process")
local serde = require("@lune/serde")
local C = require("../src/shared/Config")
local Core = require("../src/shared/Core")
local Layout = require("../src/shared/Layout")
local Format = require("../src/shared/Format")

local passed, failures, section = 0, {}, ""
local function check(ok: any, msg: string)
	if ok then
		passed += 1
	else
		table.insert(failures, `[{section}] {msg}`)
	end
end
local function test(name: string, fn: () -> ())
	section = name
	local before, n = passed, #failures
	local ok, err = xpcall(fn, function(e)
		return tostring(e) .. "\n" .. debug.traceback()
	end)
	if not ok then
		table.insert(failures, `[{name}] crashed: {err}`)
	end
	print(string.format("%-40s %6d ok  %s", name, passed - before, if #failures > n then `{#failures - n} FAILED` else ""))
end

-- ---------------------------------------------------------------- helpers
local NAN = 0 / 0
local LAST = #C.Voyages
local BAD_IDS = { "", "nope", "zone:", "zone:grotto", "zone:grotto:nope", "zone:nope:crates", "zone:nope:nope", "zone::", "moreCash ", "__index", "1", "home", "\0" }
local function seeded(seed: number): () -> number
	return function()
		seed = (seed * 48271) % 2147483647
		return (seed - 1) / 2147483646
	end
end
local function copy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = copy(x)
	end
	return out
end
local function same(a: any, b: any, path: string?): (boolean, string?)
	local at = path or "state"
	if type(a) ~= type(b) then
		return false, `{at}: {a} vs {b}`
	elseif type(a) ~= "table" then
		if type(a) == "number" then
			return a == b or math.abs(a - b) <= 1e-9 * math.max(math.abs(a), math.abs(b)), `{at}: {a} vs {b}`
		end
		return a == b, `{at}: {a} vs {b}`
	end
	for k, v in a do
		local ok, why = same(v, b[k], `{at}.{k}`)
		if not ok then
			return false, why
		end
	end
	for k in b do
		if a[k] == nil then
			return false, `{at}.{k} appeared`
		end
	end
	return true
end
-- Things a DataStore or a RemoteEvent would refuse or mangle.
local function unsafe(v: any, path: string): string?
	if type(v) == "number" then
		return if v ~= v then `{path} is NaN` elseif math.abs(v) == math.huge then `{path} is infinite` else nil
	elseif type(v) == "table" then
		local n, strings = 0, false
		for k, x in v do
			if type(k) == "number" then
				n += 1
			elseif type(k) == "string" then
				strings = true
			else
				return `{path} has a {type(k)} key`
			end
			local bad = unsafe(x, `{path}.{k}`)
			if bad then
				return bad
			end
		end
		if n > 0 and strings then
			return `{path} mixes number and string keys`
		elseif n ~= #v then
			return `{path} is an array with holes`
		end
		return nil
	end
	return if type(v) == "string" or type(v) == "boolean" then nil else `{path} is a {type(v)}`
end
local function negative(s: any): string?
	for cur, n in s.cur do
		if n < 0 or n ~= n then
			return `{cur} = {n}`
		end
	end
	return nil
end
local function fresh(seed: number?): (any, any)
	return Core.newState(), Core.newRuntime(seeded(seed or 7))
end
local function rich(s: any, amount: number?)
	for cur in C.Currencies do
		s.cur[cur] = amount or 1e200
	end
end
local function pass(s: any, upTo: number)
	for i = 1, upTo do
		s.passed[tostring(i)] = true
	end
end
local function count(rt: any, kind: string): number
	local n = 0
	for _, e in rt.events do
		n += if e.kind == kind then 1 else 0
	end
	return n
end
-- A complete late-game save: everything owned, seen and levelled.
local function late(seed: number?): (any, any)
	local s, rt = fresh(seed)
	s.piece, s.maxPiece, s.voyage, s.rites, s.denLevel, s.done = C.TOTAL, C.TOTAL, LAST, C.Rite.max, 40, true
	pass(s, 8)
	rich(s)
	for id, u in C.Upgrades do
		s.lv[id] = u.max
	end
	for _, z in C.ZoneOrder do
		s.zlv[z] = { crates = 10, speed = 10, luck = 10 }
		s.cargo[z] = {}
		for i, item in C.Zones[z].items do
			s.cargo[z][tostring(i)] = 123456789
			s.shiny[item.id] = true
		end
	end
	for id in C.NodeById do
		s.tree[id] = true
	end
	for id in C.PosterById do
		s.hall[id] = true
	end
	for id in C.RankById do
		s.ranks[id] = 98765
	end
	for id in C.Bosses do
		s.kills[id] = 321
	end
	for _, m in C.Miles do
		s.miles[m.id] = true
	end
	for i = 1, #C.Fish do
		s.stats["fish" .. i] = 1e9
	end
	for _, k in { "crates", "rankRolls", "catches", "bossWins", "denWins", "shinies" } do
		s.stats[k] = 1e9
	end
	s.stats.time, s.stats.cash = 1e7, 1e220
	s.slots = { a = true, b = true, c = true }
	for k in C.Potions do
		s.potions[k] = 900
	end
	Core.equipBest(s, rt)
	return s, rt
end
local function at(roomId: string?, x: number?, z: number?, y: number?): any
	local piece = if roomId then C.RoomById[roomId].piece else 0
	return { room = roomId, x = x or 0, z = z or 0, y = y or 0, piece = piece }
end
-- Expect fn to refuse and to leave the state exactly as it was.
local function refuses(s: any, what: string, fn: () -> any)
	local before = copy(s)
	local ok, res = pcall(fn)
	check(ok, `{what} crashed: {res}`)
	check(not ok or not res or res == 0, `{what} was accepted ({res})`)
	local eq, why = same(before, s)
	check(eq, `{what} changed {why}`)
end
local function unlock(s: any, roomId: string)
	local r = C.RoomById[roomId]
	s.piece, s.maxPiece, s.voyage = r.piece, r.piece, r.region - 1
	pass(s, r.region - 1)
end
local function roomWith(key: string, value: string): any
	for _, r in C.Rooms do
		if (r :: any)[key] == value then
			return r
		end
	end
	return nil
end

-- ================================================================ prices
test("prices are sane", function()
	local last = 0
	for n = 1, C.TOTAL do
		local cur, p = Core.passage(n)
		check(C.Currencies[cur] ~= nil and p > 0 and p < math.huge, `passage {n} costs {p} {cur}`)
		local c = Core.cashAt(n)
		check(c >= last, `cash curve falls at {n}`)
		last = c
	end
	for id, u in C.Upgrades do
		local prev = 0
		for l = 0, u.max - 1 do
			local p = Core.upgradePrice(u, l)
			check(p > 0 and p < 1e250 and p >= prev, `{id} level {l} costs {p}, before {prev}`)
			prev = p
		end
		check(Core.upgradeRoom[id] ~= nil, `{id} is on no board`)
	end
	for _, z in C.ZoneOrder do
		for _, d in C.ZoneUpgrades do
			for l = 0, d.max - 1 do
				local a, b = Core.zonePrice(z, d.key, l), Core.zonePrice(z, d.key, l + 1)
				check(a > 0 and b >= a and b < 1e250, `{z} {d.key} level {l}: {a} then {b}`)
			end
		end
	end
	for id, n in C.NodeById do
		check(Core.nodePrice(n) > 0, `tile {id} is free`)
	end
	for id, p in C.PosterById do
		check(Core.posterPrice(p) > 0, `poster {id} is free`)
	end
end)

-- ================================================================ purchases
test("upgrades refuse bad buys", function()
	for id, u in C.Upgrades do
		local room = Core.upgradeRoom[id]
		local s, rt = fresh()
		rich(s)
		s.piece = C.RoomById[room].piece - 1
		refuses(s, `{id} with its room locked`, function()
			return Core.buyUpgrade(s, rt, id, 1)
		end)
		unlock(s, room)
		rich(s, 0)
		refuses(s, `{id} with no money`, function()
			return Core.buyUpgrade(s, rt, id, 1)
		end)
		local price = Core.upgradePrice(u, 0)
		s.cur[u.cur] = price * (1 - 1e-9)
		refuses(s, `{id} just short`, function()
			return Core.buyUpgrade(s, rt, id, 1)
		end)
		s.cur[u.cur] = price
		check(Core.buyUpgrade(s, rt, id, 1) == 1 and s.cur[u.cur] == 0 and s.lv[id] == 1, `{id} at the exact price`)
		rich(s)
		for _, n in { 0, -1, -math.huge, NAN } do
			refuses(s, `{id} count {n}`, function()
				return Core.buyUpgrade(s, rt, id, n)
			end)
		end
		check(Core.buyUpgrade(s, rt, id, math.huge) == u.max - 1 and s.lv[id] == u.max, `{id} max buy stops at {u.max}, got {s.lv[id]}`)
		refuses(s, `{id} past max`, function()
			return Core.buyUpgrade(s, rt, id, math.huge)
		end)
	end
	local s, rt = late()
	s.lv, s.zlv, s.cur.cash = {}, {}, NAN
	check(Core.buyUpgrade(s, rt, "moreCash", 1) == 0, "NaN cash buys anything: pay() should refuse a NaN balance")
	s.cur.cash, s.lv = 1e200, {}
	for _, id in BAD_IDS do
		refuses(s, `upgrade "{id}"`, function()
			return Core.buyUpgrade(s, rt, id, math.huge)
		end)
	end
end)

test("zone upgrades refuse bad buys", function()
	for _, r in C.Rooms do
		if r.zone then
			local z = C.Zones[r.zone]
			for _, d in C.ZoneUpgrades do
				local id = `zone:{r.zone}:{d.key}`
				local s, rt = fresh()
				rich(s)
				s.piece = r.piece - 1
				refuses(s, id .. " locked", function()
					return Core.buyUpgrade(s, rt, id, 1)
				end)
				unlock(s, r.id)
				rich(s, 0)
				check(Core.buyUpgrade(s, rt, id, 1) == 0, id .. " with no money")
				s.cur[z.cur] = Core.zonePrice(r.zone, d.key, 0)
				check(Core.buyUpgrade(s, rt, id, 1) == 1 and s.cur[z.cur] == 0, id .. " at the exact price")
				rich(s)
				check(Core.buyUpgrade(s, rt, id, math.huge) == d.max - 1, id .. " max")
				check(Core.buyUpgrade(s, rt, id, 1) == 0, id .. " past max")
			end
		end
	end
end)

test("chart tiles and posters refuse bad buys", function()
	local gated = 0
	for id, n in C.NodeById do
		local room = roomWith("tree", n.tree)
		local s, rt = fresh()
		rich(s)
		s.voyage, s.piece, s.maxPiece = LAST, room.piece - 1, C.TOTAL
		for row = 1, n.row - 1 do
			s.tree[`{n.tree}_{row}_{n.col}`] = true
		end
		refuses(s, `tile {id} with the room closed`, function()
			return Core.buyNode(s, rt, id)
		end)
		s.piece = room.piece
		if n.voyage > 0 then
			s.voyage = n.voyage - 1
			refuses(s, `tile {id} before voyage {n.voyage}`, function()
				return Core.buyNode(s, rt, id)
			end)
			s.voyage = LAST
		end
		if n.piece then
			s.maxPiece = n.piece - 1
			check(Core.nodeState(s, id) == "locked", `tile {id} is not locked before passage {n.piece}`)
			refuses(s, `tile {id} before passage {n.piece}`, function()
				return Core.buyNode(s, rt, id)
			end)
			s.maxPiece = n.piece
			check(Core.nodeState(s, id) == "open", `tile {id} is not open at passage {n.piece}`)
			s.maxPiece = C.TOTAL
			gated += 1
		end
		if n.row > 1 then
			local below = `{n.tree}_{n.row - 1}_{n.col}`
			s.tree[below] = nil
			refuses(s, `tile {id} without the one below`, function()
				return Core.buyNode(s, rt, id)
			end)
			s.tree[below] = true
		end
		local price = Core.nodePrice(n)
		s.cur[n.cur] = price * (1 - 1e-9)
		refuses(s, `tile {id} just short`, function()
			return Core.buyNode(s, rt, id)
		end)
		s.cur[n.cur] = price
		check(Core.buyNode(s, rt, id) and s.cur[n.cur] == 0 and Core.nodeState(s, id) == "owned", `tile {id} at the exact price`)
		rich(s)
		refuses(s, `tile {id} twice`, function()
			return Core.buyNode(s, rt, id)
		end)
		check(n.voyage <= room.region, `tile {id} needs voyage {n.voyage}, too late for region {room.region}`)
	end
	check(gated > 0, "no tile waits for a passage")
	for id, p in C.PosterById do
		local room
		for _, r in C.Rooms do
			if r.hall and table.find(C.Halls[r.hall], p) then
				room = r
			end
		end
		local s, rt = fresh()
		rich(s)
		s.piece = room.piece - 1
		refuses(s, `poster {id} with the hall closed`, function()
			return Core.buyPoster(s, rt, id)
		end)
		s.piece = room.piece
		s.cur[p.cur] = Core.posterPrice(p) * (1 - 1e-9)
		refuses(s, `poster {id} just short`, function()
			return Core.buyPoster(s, rt, id)
		end)
		rich(s)
		check(Core.buyPoster(s, rt, id), `poster {id} should be sold`)
		refuses(s, `poster {id} twice`, function()
			return Core.buyPoster(s, rt, id)
		end)
	end
end)

test("unknown ids change nothing", function()
	local s, rt = late()
	for _, id in BAD_IDS do
		for what, fn in
			{
				tile = function()
					return Core.buyNode(s, rt, id)
				end,
				poster = function()
					return Core.buyPoster(s, rt, id)
				end,
				equip = function()
					return Core.toggleEquip(s, rt, id)
				end,
				milestone = function()
					return Core.claimMile(s, rt, id)
				end,
				ware = function()
					return Core.buyWare(s, rt, "m1", id, 1e9) or Core.buyWare(s, rt, "stars", id, 1e9) or Core.buyWare(s, rt, id, "pCash", 1e9)
				end,
				fight = function()
					return Core.startFight(s, rt, id)
				end,
				roll = function()
					return Core.manualRoll(s, rt, id)
				end,
			} :: { [string]: () -> any }
		do
			refuses(s, `{what} "{id}"`, fn)
		end
	end
end)

-- ================================================================ passages
test("passages cannot skip gates", function()
	local function run(voyage: number, passes: number): (any, any)
		local s, rt = fresh()
		s.voyage = voyage
		pass(s, passes)
		rich(s)
		s.lv.moreCash = 1e240 -- income is no obstacle here
		for _ = 1, C.TOTAL + 20 do
			Core.buyPassage(s, rt)
			if #rt.events > 40 and s.piece < C.TOTAL - 5 then
				rt.events = {}
			end
		end
		return s, rt
	end
	local final = C.RoomById.boss8.piece
	for v = 0, LAST do
		for passes = 0, math.min(v, 8) do -- a second win needs the voyage first
			local s, rt = run(v, passes)
			-- a region needs the voyage before it and the second win over its guardian
			local open = math.min(v, passes) + 1
			local limit = if open < 8 then C.Regions[open].to elseif v >= 8 and passes >= 8 then C.TOTAL else final
			local why = if limit == C.TOTAL then "end" elseif limit == final then (if v < 8 then "voyage" else "boss") elseif v < open then "voyage" else "boss"
			check(s.piece == limit, `voyage {v}, {passes} guardians passed: stops at {s.piece}, expected {limit}`)
			check((Core.passageBlock(s, rt)) == why, `voyage {v}, {passes} passed: blocked by {Core.passageBlock(s, rt)}, expected {why}`)
			check(s.done == (limit == C.TOTAL) and count(rt, "finale") == (if limit == C.TOTAL then 1 else 0), `voyage {v}, {passes} passed: finale at {s.piece}`)
			check(s.maxPiece == s.piece, "maxPiece follows piece")
		end
	end
	for _, r in C.Rooms do
		if r.rateGate then
			local s, rt = fresh()
			unlock(s, r.id)
			s.piece -= 1
			rich(s)
			local why, need = Core.passageBlock(s, rt)
			check(why == "rate" and need > 0, `{r.id} opened without the income ({why})`)
			refuses(s, `{r.id} without the income`, function()
				return Core.buyPassage(s, rt)
			end)
			s.lv.moreCash = (need or 1) * 2 + 1
			rt.dirty = true
			check(Core.buyPassage(s, rt), `{r.id} with the income`)
		end
	end
	local s, rt = fresh()
	local cur, price = Core.passage(1)
	s.cur[cur] = price * (1 - 1e-9)
	refuses(s, "passage 1 just short", function()
		return Core.buyPassage(s, rt)
	end)
	s.cur[cur] = price
	check(Core.buyPassage(s, rt) and s.cur[cur] == 0 and s.piece == 1, "passage 1 at the exact price")
	-- auto passage needs a voyage
	local a, art = fresh()
	rich(a)
	a.set.autoPassage = true
	Core.tick(a, art, 0.1)
	check(a.piece == 0, "auto passage worked before the first voyage")
	a.voyage = 1
	Core.tick(a, art, 0.1)
	check(a.piece == 3, `auto passage bought {a.piece} in one tick`)
end)

-- ================================================================ ranks
test("crew ranks", function()
	for _, r in C.Rooms do
		if r.pool then
			local s, rt = fresh()
			unlock(s, r.id)
			local price = Core.rankPrice(r.pool)
			s.cur.cash, s.stats.time = price * (1 - 1e-9), 10
			refuses(s, `{r.id} roll just short`, function()
				return Core.manualRoll(s, rt, r.id)
			end)
			s.cur.cash = 1e200
			s.stats.time += 10
			check(Core.manualRoll(s, rt, r.id), `{r.id} roll`)
			check(not Core.manualRoll(s, rt, r.id), `{r.id} second roll ignored the cooldown`)
			s.stats.time += Core.rankTime(s, rt)
			check(Core.manualRoll(s, rt, r.id), `{r.id} roll after the cooldown`)
			s.piece = r.piece - 1
			s.stats.time += 10
			check(not Core.manualRoll(s, rt, r.id), `{r.id} rolled while locked`)
		end
	end
	local s, rt = fresh()
	unlock(s, "ranks1")
	check(not Core.manualRoll(s, rt, "home") and not Core.manualRoll(s, rt, nil), "rolled in a room without a machine")
	s.ranks = { harbor1 = 1, harbor5 = 1, harbor9 = 2 }
	Core.equipBest(s, rt)
	check(#s.equip == 1 and s.equip[1] == "harbor9", "equipBest takes the best rank")
	check(not Core.toggleEquip(s, rt, "harbor5"), "equipped past the slot limit")
	check(not Core.toggleEquip(s, rt, "harbor12"), "equipped a rank never rolled")
	check(Core.toggleEquip(s, rt, "harbor9") and #s.equip == 0, "unequip")
	check(Core.toggleEquip(s, rt, "harbor5") and s.equip[1] == "harbor5", "equip")
	local l = late()
	check(#l.equip == 4, `late save equips {#l.equip} of 4`)
	-- auto roll outside the room needs the poster
	local a, art = fresh()
	unlock(a, "ranks1")
	a.set.autoRoll, a.cur.cash = true, 1e200
	for _ = 1, 100 do
		Core.tick(a, art, 0.1, at("home"))
	end
	check((a.stats.rankRolls or 0) == 0, "rolled outside the room without Roll Anywhere")
	a.hall.autoRoll = true
	for _ = 1, 100 do
		Core.tick(a, art, 0.1, at("home"))
	end
	check((a.stats.rankRolls or 0) == 3, `{a.stats.rankRolls} rolls in 10 s with Roll Anywhere`)
	a.cur.cash = 0
	Core.tick(a, art, 5, nil)
	check(not negative(a), "negative after a broke roll")
end)

-- ================================================================ luck statistics
local function expected(list: { any }, luck: number): { number }
	local out, left = table.create(#list, 0), 1
	for i = #list, 2, -1 do
		local p = math.min(1, luck / list[i].odds)
		out[i] = left * p
		left *= 1 - p
	end
	out[1] = left
	return out
end
local function fits(label: string, counts: { [number]: number }, probs: { number }, n: number)
	for i, p in probs do
		local got, want = counts[i] or 0, n * p
		local sigma = math.sqrt(n * p * (1 - p)) + 1
		check(math.abs(got - want) < 5 * sigma, string.format("%s item %d: %d of %d, expected %.1f", label, i, got, n, want))
	end
end
test("odds and luck match the tables", function()
	for _, zone in { "grotto", "reef", "ghost" } do
		for _, luck in { 1, 3, 25 } do
			local s, rt = fresh(luck * 31 + 5)
			local n = 120000
			for _ = 1, n / 60 do
				Core.salvage(s, rt, zone, 60, luck)
			end
			local counts = {}
			for k, v in s.cargo[zone] do
				counts[tonumber(k) :: number] = v
			end
			fits(`{zone} luck {luck}`, counts, expected(C.Zones[zone].items, luck), n)
			check(s.stats.crates == n, "crate count")
		end
	end
	local s, rt = fresh(99)
	s.cur.cash = 1e200
	local counts = {}
	for _ = 1, 60000 do
		local tier = C.RankById[Core.rollRank(s, rt, "harbor") :: string].tier
		counts[tier] = (counts[tier] or 0) + 1
	end
	fits("harbor", counts, expected(C.Pools.harbor.ranks, 1), 60000)
	-- big hauls are scaled, not rolled one by one
	local b, brt = fresh(3)
	Core.salvage(b, brt, "grotto", 6000, 1)
	local total = 0
	for _, v in b.cargo.grotto do
		total += v
	end
	check(total == 6000, `6000 crates gave {total} items`)
end)

test("shiny cargo is gated", function()
	local s, rt = fresh()
	rt.rand = function()
		return 0
	end
	Core.salvage(s, rt, "grotto", 60, 1)
	check(next(s.shiny) == nil, "shiny found without the poster")
	s.hall.shiny = true
	Core.salvage(s, rt, "grotto", 60, 1)
	check(next(s.shiny) ~= nil and s.stats.shinies == 1, "no shiny with the poster and perfect luck")
	Core.salvage(s, rt, "grotto", 60, 1)
	check(s.stats.shinies == 1, "the same shiny counted twice")
	local r, rrt = fresh(12)
	r.hall.shiny = true
	local n = 0
	for _ = 1, 40000 do
		r.shiny = {}
		Core.salvage(r, rrt, "grotto", 1, 1)
		n += if next(r.shiny) then 1 else 0
	end
	local want = 40000 / C.SHINY_ODDS
	check(math.abs(n - want) < 5 * math.sqrt(want), `{n} shinies in 40000 crates, expected {want}`)
end)

-- ================================================================ salvage, fields, fishing, forge
test("standing in the right place", function()
	for _, r in C.Rooms do
		if r.zone then
			local s, rt = fresh()
			unlock(s, r.id)
			for _ = 1, 50 do
				Core.tick(s, rt, 0.1, at(r.id, 23, 0))
				Core.tick(s, rt, 0.1, at("home"))
			end
			check(not s.cargo[r.zone], `{r.id} salvaged from outside the pit`)
			for _ = 1, math.ceil(C.SALVAGE_TIME * 30) + 1 do
				Core.tick(s, rt, 0.1, at(r.id, 21, -21))
			end
			check(s.stats.crates == 3, `{r.id}: {s.stats.crates} crates in 3 rounds`)
			s.piece = r.piece - 1
			for _ = 1, 50 do
				Core.tick(s, rt, 0.1, at(r.id))
			end
			check(s.stats.crates == 3, `{r.id} salvaged while locked`)
		end
	end
	for roomId, f in C.Fields do
		local s, rt = fresh()
		unlock(s, roomId)
		-- 40 s in a far corner: the field fills to its cap and nothing is taken
		for _ = 1, 400 do
			Core.tick(s, rt, 0.1, at(roomId, 33, 35))
		end
		local list = rt.fields[roomId]
		local cap = math.floor(Core.stats(s, rt)[f.stat])
		check(list and #list == cap, `{roomId} holds {list and #list} of {cap}`)
		check((s.cur[f.cur] or 0) == 0, `{roomId} collected from the corner`)
		for i, p in list do
			check(math.abs(p.x) <= 30 and math.abs(p.z) <= 30 and p.g == 1, `{roomId} item {i} at {p.x}, {p.z}`)
		end
		local p = list[1]
		Core.tick(s, rt, 0.001, at(roomId, p.x, p.z, 20))
		check((s.cur[f.cur] or 0) == 0, `{roomId} collected from 20 studs up`)
		Core.tick(s, rt, 0.001, at(roomId, p.x, p.z))
		check((s.cur[f.cur] or 0) >= f.value, `{roomId} item not collected`)
		if f.auto ~= "none" then
			local a, art = fresh()
			unlock(a, roomId)
			a.hall[f.auto] = true
			Core.tick(a, art, 1, at("home"))
			check((a.cur[f.cur] or 0) > 0, `{f.auto} collected nothing`)
		end
	end
	local s, rt = fresh()
	unlock(s, "fishing")
	Core.tick(s, rt, C.FISH_TIME + 0.1, at("fishing", 9, 0))
	check((s.cur.fish or 0) == 0, "caught fish off the pier")
	for _ = 1, C.FISH_TIME * 10 + 1 do
		Core.tick(s, rt, 0.1, at("fishing", 7, 7))
	end
	check(s.stats.catches == 1, `{s.stats.catches} catches in one cast time`)
	s.hall.autoFish = true
	for _ = 1, C.FISH_TIME * 40 + 1 do
		Core.tick(s, rt, 0.1, at("home"))
	end
	check(s.stats.catches == 2, `awakened fishing: {s.stats.catches} catches, expected 2`)
	unlock(s, "forge")
	Core.tick(s, rt, 10, at("home"))
	check(s.gauge > 0 and (s.cur.magma or 0) == 0, "gauge fills, nothing collected from afar")
	Core.tick(s, rt, 1e6, at("home"))
	check(s.gauge == Core.forgeCap(s, rt), "gauge stops at its cap")
	local gauge = s.gauge
	Core.tick(s, rt, 1, at("forge", 3, 3))
	check(s.cur.magma == gauge and s.gauge == 0, "collect ring empties the gauge")
end)

test("pearls", function()
	local s, rt = fresh()
	s.cur.fish = 1e12
	refuses(s, "pearls with the shrine closed", function()
		return Core.tradePearls(s, rt)
	end)
	unlock(s, "pearls")
	s.cur.fish = C.PEARL_COST * 0.99
	refuses(s, "pearls with too few fish", function()
		return Core.tradePearls(s, rt)
	end)
	s.cur.fish = C.PEARL_COST * 16
	check(Core.tradePearls(s, rt) == 4 and s.cur.fish == 0 and s.cur.pearls == 4, "16 loads of fish are 4 pearls")
end)

-- ================================================================ merchant, potions, gifts, milestones
test("merchant windows and stock", function()
	local W = C.MERCHANT_WINDOW
	for stockId, pool in C.Stocks do
		local room = roomWith("stock", stockId)
		check(room ~= nil, `{stockId} belongs to no room`)
		local seen, changed, lastKey = {}, 0, ""
		for w = 1000, 1400 do
			local now = w * W + 5
			local list, left = Core.merchantStock(Core.newState(), stockId, now)
			check(left == W - 5, `restock in {left}`)
			check(#list == math.min(4, #pool), `{stockId} shows {#list} wares`)
			local ids, key = {}, ""
			for _, e in list do
				check(not ids[e.id], `{stockId} lists {e.id} twice`)
				check(table.find(pool, e.id), `{stockId} lists {e.id} from elsewhere`)
				check(e.left >= 1 and e.left <= 3 and (not C.WareById[e.id].slot or e.left == 1), `{e.id} stock {e.left}`)
				ids[e.id], seen[e.id] = true, true
				key ..= e.id .. e.left
			end
			changed += if key ~= lastKey then 1 else 0
			lastKey = key
			if w < 1040 then
				local s, rt = fresh()
				unlock(s, room.id)
				rich(s, 1e100)
				check((same(list, (Core.merchantStock(s, stockId, now + W - 6)))), "stock differs between players or within a window")
				for _, e in list do
					local n = 0
					while n < 10 and Core.buyWare(s, rt, stockId, e.id, now) do
						n += 1
					end
					check(n == e.left, `{e.id}: bought {n} of {e.left}`)
				end
				check(not negative(s), "negative after shopping")
				for _, id in pool do
					if not ids[id] then
						check(not Core.buyWare(s, rt, stockId, id, now), `{id} sold while not in stock`)
					end
				end
				for _, e in (Core.merchantStock(s, stockId, now)) do
					check(e.left == 0, `{e.id} still shows {e.left}`)
				end
				local restocked = 0
				for _, e in (Core.merchantStock(s, stockId, now + W)) do
					restocked += e.left
				end
				check(restocked > 0, "nothing restocked in the next window")
				local b, brt = fresh()
				unlock(b, room.id)
				for _, e in list do
					refuses(b, `{e.id} with no money`, function()
						return Core.buyWare(b, brt, stockId, e.id, now)
					end)
				end
				rich(b)
				b.piece = room.piece - 1
				refuses(b, `{stockId} while closed`, function()
					return Core.buyWare(b, brt, stockId, list[1].id, now)
				end)
			end
		end
		for _, id in pool do
			check(seen[id], `{id} never appears at {stockId}`)
		end
		check(changed > 200, `{stockId} changed only {changed} times in 400 windows`)
	end
	local s, rt = fresh()
	s.cur.stars = 1e6
	for _, w in C.Wares do
		if table.find(C.StarShop, w.id) then
			local before = s.cur.stars
			check(Core.buyWare(s, rt, "stars", w.id, 0) and s.cur.stars < before, `star shop {w.id}`)
			local poor, prt = fresh()
			refuses(poor, `star shop {w.id} with no stars`, function()
				return Core.buyWare(poor, prt, "stars", w.id, 0)
			end)
		else
			check(not Core.buyWare(s, rt, "stars", w.id, 0), `{w.id} is not a star shop ware`)
		end
	end
	local o, ort = late()
	for w = 1, 60 do
		for _, id in { "slotA", "slotB", "slotC" } do
			check(not Core.buyWare(o, ort, "m3", id, w * W), "sold an owned berth")
		end
	end
end)

test("potions expire", function()
	for kind, p in C.Potions do
		local s, rt = fresh()
		local base = copy(Core.stats(s, rt))
		Core.addPotion(s, rt, kind)
		for stat, v in p.stats do
			check(math.abs(Core.stats(s, rt)[stat] - base[stat] * v) < 1e-9, `{kind} does not multiply {stat}`)
		end
		for _ = 1, C.POTION_TIME * 10 - 5 do
			Core.tick(s, rt, 0.1)
		end
		check(s.potions[kind], `{kind} ended early`)
		for _ = 1, 10 do
			Core.tick(s, rt, 0.1)
		end
		check(s.potions[kind] == nil, `{kind} never ends`)
		check((same(base, Core.stats(s, rt))), `{kind} left stats changed`)
		for _ = 1, 100 do
			Core.addPotion(s, rt, kind)
		end
		check(s.potions[kind] <= 4 * 3600, `{kind} stacks to {s.potions[kind]}`)
	end
end)

test("gifts and milestones", function()
	for i, g in C.Gifts do
		local s, rt = fresh()
		s.session = g.at - 0.1
		refuses(s, `gift {i} too early`, function()
			return Core.claimGift(s, rt, i)
		end)
		s.session = g.at
		check(Core.claimGift(s, rt, i), `gift {i}`)
		refuses(s, `gift {i} twice`, function()
			return Core.claimGift(s, rt, i)
		end)
	end
	local s, rt = fresh()
	s.session = 1e9
	for _, i in { 0, -1, #C.Gifts + 1, 1.5, NAN, math.huge } do
		refuses(s, `gift {i}`, function()
			return Core.claimGift(s, rt, i)
		end)
	end
	local ids = {}
	for _, m in C.Miles do
		check(not ids[m.id], `milestone {m.id} exists twice`)
		ids[m.id] = true
		local q, qrt = fresh()
		local function put(v: number)
			if m.stat == "maxPiece" or m.stat == "voyage" then
				q[m.stat] = v
			else
				q.stats[m.stat] = v
			end
		end
		put(m.goal - 1)
		refuses(q, `{m.id} early`, function()
			return Core.claimMile(q, qrt, m.id)
		end)
		put(m.goal)
		check(Core.claimMile(q, qrt, m.id) and q.cur.stars == m.stars, `{m.id} pays {q.cur.stars}`)
		refuses(q, `{m.id} twice`, function()
			return Core.claimMile(q, qrt, m.id)
		end)
		if m.stat == "voyage" then
			check(m.goal <= LAST, `{m.id} is unreachable`)
		end
	end
end)

-- ================================================================ voyages
-- Everything a voyage can touch, with the words the preview may use for it.
local function parts(s: any): { { name: string, has: () -> boolean, words: { string } } }
	local out = {}
	local function part(name: string, words: { string }, has: () -> boolean)
		table.insert(out, { name = name, words = words, has = has })
	end
	local group = { icebound = "Frost to Temple", lantern = "Frost to Temple", cinder = "its cargo", obsidian = "its cargo" }
	for _, z in C.ZoneOrder do
		local short = string.gsub(C.Zones[z].name, " Cargo", "")
		part(C.Zones[z].name, { short, group[z] or short }, function()
			return s.cargo[z] ~= nil and s.zlv[z] ~= nil
		end)
	end
	for i, t in C.TreeOrder do
		part(`Shipyard Chart {C.Roman(i)}`, { `Chart {C.Roman(i)}$`, `Chart {C.Roman(i)}[^IV]` }, function()
			return s.tree[`{t}_1_1`] == true
		end)
	end
	for _, r in C.Rooms do
		if r.board then
			part(`{r.name} upgrades`, { r.name, if r.id == "fishing" then "Fishing" else r.name }, function()
				return s.lv[(r.board :: any)[1]] ~= nil
			end)
		end
	end
	local curWords = { magma = "Magma Forge", gems = "gems" }
	for _, cur in C.CurrencyOrder do
		part(`{C.Currencies[cur].name} balance`, { C.Currencies[cur].name, curWords[cur] or string.lower(C.Currencies[cur].name) }, function()
			return (s.cur[cur] or 0) > 0
		end)
	end
	for name, word in { ranks = "Crew ranks", shiny = "Shiny", kills = "Guardian wins", hall = "posters", potions = "potions", miles = "milestones" } do
		part(word, { word }, function()
			return next(s[name]) ~= nil
		end)
	end
	return out
end
local function listed(list: { string }, words: { string }): boolean
	for _, line in list do
		for _, w in words do
			if string.find(line, w) then
				return true
			end
		end
	end
	return false
end
test("voyage does what its preview says", function()
	local keepIds = {}
	for id in C.PosterById do
		if string.sub(id, 1, 4) == "keep" then
			table.insert(keepIds, id)
		end
	end
	table.sort(keepIds)
	local sets: { { string } } = { {}, keepIds }
	for _, id in keepIds do
		table.insert(sets, { id })
	end
	local first = { cash = 0, stars = 0, fuel = "fuel", gems = "gems", bubbles = "den", fish = "fishing", pearls = "pearls", magma = "forge", sugar = "factory", echoes = "echo" }
	local seen: { [string]: boolean } = {}
	for v = 0, LAST - 1 do
		for n, keeps in sets do
			local s, rt = late()
			s.voyage, s.key, s.passed = v, true, {}
			pass(s, v)
			s.piece = C.RoomById["boss" .. (v + 1)].piece
			s.maxPiece = s.piece
			for id in s.hall do
				if string.sub(id, 1, 4) == "keep" and not table.find(keeps, id) then
					s.hall[id] = nil
				end
			end
			-- take away what this player cannot have reached
			for id in s.lv do
				if C.RoomById[Core.upgradeRoom[id]].piece > s.piece then
					s.lv[id] = nil
				end
			end
			for _, r in C.Rooms do
				if r.piece > s.piece and r.zone then
					s.cargo[r.zone], s.zlv[r.zone] = nil, nil
				elseif r.piece > s.piece and r.tree then
					for _, node in C.Trees[r.tree].nodes do
						s.tree[node.id] = nil
					end
				end
			end
			for cur, room in first do
				if type(room) == "string" and C.RoomById[room].piece > s.piece then
					s.cur[cur] = 0
				end
			end
			local plan = Core.voyagePreview(s)
			local before = {}
			for i, p in parts(s) do
				before[i] = p.has()
			end
			local most = s.maxPiece
			check(Core.doVoyage(s, rt), `voyage {v + 1} refused`)
			for i, p in parts(s) do
				if before[i] then
					local kept = p.has()
					if not listed(if kept then plan.keep else plan.lose, p.words) then
						local line = `{p.name} {if kept then "kept" else "lost"} without the preview saying so`
						if not seen[line] then
							seen[line] = true
							check(false, `{line} (first at voyage {v + 1}, {if n == 1 then "no keep posters" elseif n == 2 then "all keep posters" else keeps[1]})`)
						end
					end
				end
			end
			check(s.piece == C.Regions[v + 1].from - 1, `voyage {v + 1} returns to {s.piece}, expected {C.Regions[v + 1].from - 1}`)
			check(not s.key and s.voyage == v + 1 and s.maxPiece == most, "voyage bookkeeping")
			check(s.cur.cash == 0 and s.cur.stars > 0 and #s.equip > 0, "cash goes, stars and crew stay")
			check(not unsafe(s, "state") and not negative(s), "state after a voyage")
			-- the route goes on from there, and the next region still needs a second win
			rich(s)
			s.lv.moreCash = 1e240
			rt.dirty = true
			for _ = 1, 200 do
				Core.buyPassage(s, rt)
			end
			local stop = if v < 7 then C.Regions[v + 1].to else C.RoomById.boss8.piece
			check(s.piece == stop and Core.passageBlock(s, rt) == "boss", `after voyage {v + 1} the route stops at {s.piece} ({Core.passageBlock(s, rt)}), expected {stop}`)
		end
	end
end)

test("voyage needs key and cash", function()
	for v = 0, LAST - 1 do
		local s, rt = fresh()
		unlock(s, "boss" .. (v + 1))
		s.cur.cash = 1e240
		refuses(s, `voyage {v + 1} without the key`, function()
			return Core.doVoyage(s, rt)
		end)
		s.key = true
		s.cur.cash = Core.voyagePrice(s) * (1 - 1e-9)
		refuses(s, `voyage {v + 1} just short`, function()
			return Core.doVoyage(s, rt)
		end)
		s.cur.cash = Core.voyagePrice(s)
		local rate = Core.rate(s, rt, "cash")
		check(Core.doVoyage(s, rt), `voyage {v + 1}`)
		local gain = Core.rate(s, rt, "cash") / rate
		check(math.abs(gain / C.Voyages[v + 1].cash - 1) < 1e-9, `voyage {v + 1} multiplies cash by {gain}`)
		refuses(s, "second voyage at once", function()
			return Core.doVoyage(s, rt)
		end)
	end
	local s, rt = late()
	s.key = true
	refuses(s, `voyage {LAST + 1}`, function()
		return Core.doVoyage(s, rt)
	end)
	-- a voyage during a rematch must end the fight for the client too
	local f, frt = fresh()
	unlock(f, "boss1")
	f.key, f.cur.cash = true, 1e200
	Core.startFight(f, frt, "boss1")
	frt.events = {}
	local went = Core.doVoyage(f, frt)
	check(not went or (frt.fight == nil and count(frt, "fightEnd") == 1), "doVoyage during a rematch clears rt.fight but sends no fightEnd")
end)

test("two wins open the next region", function()
	for region = 1, 8 do
		local id = "boss" .. region
		local s, rt = fresh()
		unlock(s, id)
		local need = C.BossNeed[C.RoomById[id].boss :: string]
		local function win()
			s.lv.moreCash = 0 -- health follows the damage you start with, so the giant hit comes after the start
			rt.dirty, rt.events = true, {}
			if need then
				s.cur[need.cur] = need.amount
			end
			check(Core.startFight(s, rt, id), `{id} refused`)
			s.lv.moreCash, rt.dirty = 1e200, true
			Core.tick(s, rt, 0.1, at(id))
			check(count(rt, "fightEnd") == 1, `{id} did not fall`)
		end
		win()
		check(s.key and not s.passed[tostring(region)] and count(rt, "gateOpen") == 0, `{id} first win gives only the key`)
		win()
		check(not s.passed[tostring(region)], `{id} beaten again before the voyage opened the gate`)
		s.cur.cash = 1e200
		check(Core.doVoyage(s, rt), `{id} voyage`)
		s.piece = C.RoomById[id].piece
		win()
		check(not s.key and s.passed[tostring(region)] and count(rt, "gateOpen") == 1, `{id} win after the voyage opens the gate`)
		win()
		check(count(rt, "gateOpen") == 0 and not s.key, `{id} opens its gate twice`)
	end
end)

test("echo rites", function()
	local s, rt = late()
	s.rites = 0
	s.cur.echoes = Core.ritePrice(s) - 1
	refuses(s, "rite just short", function()
		return Core.doRite(s, rt)
	end)
	s.cur.echoes = 1e200
	s.piece = C.RoomById.echo.piece - 1
	refuses(s, "rite with the graveyard closed", function()
		return Core.doRite(s, rt)
	end)
	s.piece = C.TOTAL
	local before = copy(s)
	local rate = Core.rate(s, rt, "cash")
	check(Core.doRite(s, rt), "rite")
	for _, id in C.RoomById.echo.board :: any do
		check(s.lv[id] == nil, `{id} survived the rite`)
		before.lv[id] = nil
	end
	before.rites, before.cur.echoes = 1, 0
	local eq, why = same(before, s)
	check(eq, `the rite also changed {why}`)
	local u = C.Upgrades.echoCash
	check(math.abs(Core.rate(s, rt, "cash") * Core.upgradeEffect(u.kind, u.amt, u.max) / rate - C.Rite.cash) < 1e-6, "rite cash bonus")
	for _ = 2, 20 do
		s.cur.echoes = 1e200
		Core.doRite(s, rt)
	end
	check(s.rites == C.Rite.max, `{s.rites} rites`)
end)

-- ================================================================ fights
local WALK, JUMP, GRAVITY = C.StatBase.walk, 50, 196.2
-- A player who walks at the base speed, jumps like a Roblox character, and knows only the telegraphs on screen.
-- Heads for the nearest spot that every shown hazard will miss, or that the next one to land will miss.
local function dodgeTo(hazards: { any }, x: number, z: number): (number, number)
	local solid = {}
	for _, h in hazards do
		if h.kind ~= "wave" then
			table.insert(solid, h)
		end
	end
	table.sort(solid, function(a, b)
		return a.warn - a.age < b.warn - b.age
	end)
	for use = #solid, 1, -1 do
		local best, bx, bz = math.huge, x, z
		for ring = 0, 30 do
			for i = 0, if ring == 0 then 0 else 23 do
				local px, pz = x + math.cos(i / 24 * math.pi * 2) * ring * 1.5, z + math.sin(i / 24 * math.pi * 2) * ring * 1.5
				if px * px + pz * pz < 29 * 29 and ring * 1.5 < best then
					local ok = true
					for k = 1, use do
						local h = table.clone(solid[k])
						h.r = h.r and h.r + (if h.kind == "flood" then -1 else 1)
						h.w = h.w and h.w + 1
						if Core.hazardHits(h, px, pz, 0) or ring * 1.5 > WALK * (h.warn - h.age) + 0.1 and k == 1 then
							ok = false
							break
						end
					end
					if ok then
						best, bx, bz = ring * 1.5, px, pz
					end
				end
			end
			if best < math.huge then
				return bx, bz
			end
		end
	end
	return x, z
end
local function fight(roomId: string, income: number, dodge: boolean, seed: number): (string, any, number)
	local s, rt = fresh(seed)
	unlock(s, roomId)
	local boss = C.Bosses[C.RoomById[roomId].boss :: string]
	local need = C.BossNeed[boss.id]
	if need then
		s.cur[need.cur] = need.amount
	end
	for i = 1, s.voyage do -- take the voyage bonus out so that income is exact
		income /= C.Voyages[i].cash
	end
	s.lv.moreCash = math.max(0, (income - 1) / C.Upgrades.moreCash.amt)
	if not Core.startFight(s, rt, roomId) then
		return "refused", s, 0
	end
	local x, z, y, vy, t = 0, 14, 0, 0, 0
	local dt = 0.1
	while t < 300 do
		t += dt
		if dodge then
			local gx, gz = x, z
			if y == 0 then -- jumps straight up, or a wave travelling the same way stays underneath
				gx, gz = dodgeTo(rt.fight.hazards, x, z)
				if #rt.fight.hazards == 0 and x * x + z * z > 14 * 14 then
					gx, gz = 0, 0 -- back towards the middle, where there is room
				end
			end
			local len = math.sqrt((gx - x) ^ 2 + (gz - z) ^ 2)
			if len > 0 then
				local step = math.min(1, WALK * dt / len)
				x, z = x + (gx - x) * step, z + (gz - z) * step
			end
			local d = math.sqrt(x * x + z * z)
			for _, h in rt.fight.hazards do
				local front = (h.age + dt - h.warn) * Core.WAVE_SPEED
				if h.kind == "wave" and y == 0 and front > d - 4 and front < d + 3 then
					vy = JUMP
				end
			end
			for _ = 1, 10 do
				vy -= GRAVITY * dt / 10
				y = math.max(0, y + vy * dt / 10)
			end
			if y == 0 then
				vy = 0
			end
		end
		rt.events = {}
		Core.tick(s, rt, dt, at(roomId, x, z, y))
		for _, e in rt.events do
			if e.kind == "fightEnd" then
				return if e.data.won then "won" else e.data.why, s, t
			end
		end
	end
	return "never ended", s, t
end
test("every boss can be won and lost", function()
	for _, r in C.Rooms do
		if r.boss then
			local boss = C.Bosses[r.boss]
			-- enough damage to win in half the time, so what is left to fail at is dodging
			local need, probe = C.BossNeed[r.boss], Core.newState()
			probe.cur[if need then need.cur else "cash"] = if need then need.amount else 0
			local plain = Core.dps(probe, Core.newRuntime(), boss)
			local gate = Core.bossHp(r.id) / plain / (boss.time / 2)
			local wins, slowest, ends = 0, 0, {}
			for seed = 1, 20 do
				local res, s, t = fight(r.id, gate, true, seed * 77)
				slowest = math.max(slowest, t)
				ends[res] = (ends[res] or 0) + 1
				if res == "won" then
					wins += 1
					check(s.kills[r.boss] == 1 and s.cur.stars == boss.stars, `{r.id} reward`)
					check(s.key == (r.kind == "boss"), `{r.id} key`)
				end
			end
			print(string.format("  %-6s %2d/20 won by a dodging player with the damage for half the time, longest %3.0f s of %d", r.id, wins, slowest, boss.time))
			check(wins >= 15, -- the bot is no expert; this asks whether dodging works
				 `{r.id} with damage for half the time: a dodging player won {wins} of 20 (hearts {ends.hearts or 0}, time {ends.time or 0})`)
			local idle = fight(r.id, gate / 100, false, 5)
			check(idle == "hearts", `{r.id} standing still at 1% income ended by "{idle}"`)
			local slow = fight(r.id, 1, true, 5)
			check(slow == "time" or slow == "hearts", `{r.id} with no income ended by "{slow}"`)
		end
	end
end)

test("fight rules", function()
	for _, r in C.Rooms do
		if r.boss then
			local s, rt = fresh()
			s.piece = r.piece - 1
			rich(s)
			check(not Core.startFight(s, rt, r.id), `{r.id} started while closed`)
			unlock(s, r.id)
			local need = C.BossNeed[r.boss]
			if need then
				s.cur[need.cur] = need.amount * 0.999
				check((Core.fightBlock(s, rt, r.id)) == "need" and not Core.startFight(s, rt, r.id), `{r.id} started without {need.cur}`)
				s.cur[need.cur] = need.amount
			end
			check(Core.startFight(s, rt, r.id), `{r.id} start`)
			check((Core.fightBlock(s, rt, r.id)) == "busy", "a second fight at once")
			for _ = 1, 19 do
				Core.tick(s, rt, 0.1, at("home"))
			end
			check(rt.fight ~= nil, "lost after under 2 s away")
			for _ = 1, 3 do
				Core.tick(s, rt, 0.1, at("home"))
			end
			check(rt.fight == nil and not s.key and not s.kills[r.boss], `{r.id} leaving did not lose`)
			Core.tap(rt) -- no fight: harmless
			Core.startFight(s, rt, r.id)
			for _ = 1, 100 do
				Core.tap(rt)
			end
			check(rt.fight.taps <= 4, "taps stack without limit")
		end
	end
	local s, rt = fresh()
	unlock(s, "den")
	Core.startFight(s, rt, "den")
	s.lv.moreCash, rt.dirty = 1e30, true
	Core.tick(s, rt, 0.1, at("den"))
	check(s.denLevel == 1 and s.den > 0 and (s.cur.bubbles or 0) > 0, "den win pays bubbles and starts the timer")
	check(not s.key and next(s.passed) ~= nil and not s.passed["3"], "the den gave a key or a gate")
	check((Core.fightBlock(s, rt, "den")) == "cooldown", "den again at once")
	Core.tick(s, rt, C.DEN_COOLDOWN - 1)
	check((Core.fightBlock(s, rt, "den")) == "cooldown", "den timer too short")
	Core.tick(s, rt, 2)
	check(not Core.fightBlock(s, rt, "den") and s.den == 0, "den timer too long")
end)

test("strong players still get a fight", function()
	for _, r in C.Rooms do
		if r.boss then
			local s, rt = fresh()
			unlock(s, r.id)
			s.lv.moreCash, rt.dirty = 1e200, true
			local need = C.BossNeed[r.boss]
			if need then
				s.cur[need.cur] = need.amount
			end
			Core.startFight(s, rt, r.id)
			local t = rt.fight.hp / Core.dps(s, rt, C.Bosses[r.boss])
			check(t >= 15 and t <= C.Bosses[r.boss].time * 0.5, `{r.id} lasts {t} s for a very strong player`)
		end
	end
end)

test("hazards hit exactly inside their shape", function()
	local slam = { kind = "slam", x = 5, z = -3, r = 10 }
	local bubble = { kind = "flood", x = 5, z = -3, r = 10 }
	local line = { kind = "line", x = 0, z = 0, a = 0.7, w = 4.5 }
	for i = 0, 400 do
		local c, s = math.cos(i / 400 * math.pi * 2), math.sin(i / 400 * math.pi * 2)
		check(Core.hazardHits(slam, 5 + c * 9.99, -3 + s * 9.99, 0), "slam misses inside")
		check(not Core.hazardHits(slam, 5 + c * 10.01, -3 + s * 10.01, 0), "slam hits outside")
		check(not Core.hazardHits(bubble, 5 + c * 9.99, -3 + s * 9.99, 0), "flood hits inside the bubble")
		check(Core.hazardHits(bubble, 5 + c * 10.01, -3 + s * 10.01, 0) and Core.hazardHits(bubble, 5 + c * 11, -3 + s * 11, 30), "flood misses outside the bubble")
		local along = (i - 200) / 5
		for _, side in { -1, 1 } do
			local function on(off: number): boolean
				return Core.hazardHits(line, math.cos(0.7) * along + math.sin(0.7) * side * off, math.sin(0.7) * along - math.cos(0.7) * side * off, 0)
			end
			check(on(4.49), "lane misses inside")
			check(not on(4.51), "lane hits outside")
		end
	end
	check(not Core.hazardHits(slam, 5, -3, 14) and not Core.hazardHits(line, 0, 0, 14), "hits from above")
	-- through the real step: each lands once, at `warn`, and only on those it should
	local function run(kind: string, x: number, z: number, y: (number) -> number): (number?, number)
		local s, rt = fresh()
		unlock(s, "boss1")
		Core.startFight(s, rt, "boss1")
		local f = rt.fight
		f.next, f.hp, f.max = 1e9, 1e300, 1e300
		f.hazards = { { id = 1, kind = kind, x = 0, z = 0, warn = 1, age = 0, r = 10, a = 0, w = 4.5 } :: any }
		local first, hits = nil, 0
		for i = 1, 400 do
			f.safe, f.hearts = 0, 3
			Core.tick(s, rt, 0.01, at("boss1", x, z, y(i * 0.01)))
			if f.hearts < 3 then
				hits += 1
				first = first or i * 0.01
			end
		end
		check(#f.hazards == 0, `{kind} never goes away`)
		return first, hits
	end
	local function ground(): number
		return 0
	end
	local function lands(kind: string, x: number, z: number, want: boolean)
		local t, n = run(kind, x, z, ground)
		check(if want then n == 1 and math.abs((t :: number) - 1) < 0.02 else n == 0, `{kind} at {x}, {z}: {n} hits, first at {t}`)
	end
	lands("slam", 9.9, 0, true)
	lands("slam", 10.1, 0, false)
	lands("line", 25, 4.4, true)
	lands("line", 25, 4.6, false)
	lands("flood", 9.9, 0, false)
	lands("flood", 10.1, 0, true)
	for _, d in { 5, 15, 30, 39 } do
		local t = run("wave", d, 0, ground)
		local arrive = 1 + d / Core.WAVE_SPEED
		check(t and math.abs(t - arrive) <= 1 / Core.WAVE_SPEED + 0.02, `wave reaches {d} studs at {t}, drawn there at {arrive}`)
		check(select(2, run("wave", d, 0, function(now)
			local a = now - arrive + 0.25
			return if a > 0 then math.max(0, JUMP * a - GRAVITY / 2 * a * a) else 0
		end)) == 0, `one normal jump cannot clear the wave at {d}`)
	end
	-- 1.5 s of safety after a hit
	local s, rt = fresh()
	unlock(s, "boss1")
	Core.startFight(s, rt, "boss1")
	local f = rt.fight
	f.hp, f.max, f.next = 1e300, 1e300, 1e9
	for i = 1, 5 do
		f.hazards[i] = { id = i, kind = "slam", x = 0, z = 0, warn = 0.2 * i, age = 0, r = 10 }
	end
	for _ = 1, 12 do
		Core.tick(s, rt, 0.1, at("boss1"))
	end
	check(f.hearts == C.HEARTS - 1, `five quick slams took {C.HEARTS - f.hearts} hearts`)
	-- every kind the bosses use is known
	for id, b in C.Bosses do
		for _, phase in b.phases do
			for _, kind in phase do
				check(table.find({ "slam", "line", "wave", "flood" }, kind), `{id} uses unknown hazard {kind}`)
			end
		end
	end
end)

-- ================================================================ saving
test("saves are safe and small", function()
	local s, rt = late()
	for i = 1, 600 do
		Core.tick(s, rt, 0.1, at(C.Rooms[i % #C.Rooms + 1].id))
	end
	for stock in C.Stocks do
		for _, w in C.Wares do
			Core.buyWare(s, rt, stock, w.id, 1.7e9)
		end
	end
	s.session = 1e6
	for i = 1, #C.Gifts do
		Core.claimGift(s, rt, i)
	end
	check(not unsafe(s, "state"), unsafe(s, "state") or "")
	check(not unsafe(Core.newState(), "state"), "new state")
	local text = serde.encode("json", s)
	print(string.format("  late save: %d bytes of JSON", #text))
	check(#text < 200000, `save is {#text} bytes`)
	local back = Core.migrate(serde.decode("json", text))
	local a, b = copy(s), copy(back)
	a.session, a.gifts, b.session, b.gifts = nil, nil, nil, nil
	local eq, why = same(a, b)
	check(eq, `round trip changed {why}`)
	check((same(Core.computeStats(s, rt), Core.computeStats(back, rt))), "stats differ after a round trip")
	-- an empty table may come back from JSON as an array; the save must still work
	local empty = Core.migrate(serde.decode("json", serde.encode("json", Core.newState())))
	local ert = Core.newRuntime(seeded(4))
	unlock(empty, "forge")
	rich(empty)
	Core.buyUpgrade(empty, ert, "moreCash", 5)
	Core.buyUpgrade(empty, ert, "zone:grotto:luck", 5)
	Core.tick(empty, ert, 5, at("sGrotto"))
	check(empty.lv.moreCash == 5 and empty.zlv.grotto.luck == 5, "a decoded fresh save cannot be played")
	check(not unsafe(empty, "state"), unsafe(empty, "state") or "")
end)

test("migration", function()
	local m = Core.migrate({ v = 1, cur = { cash = 5 }, piece = 3, set = { sound = false }, stats = { time = 9, cash = 9 } } :: any)
	for k, v in Core.newState() do
		check(type(m[k]) == type(v), `{k} missing after migration`)
	end
	check(m.set.sound == false and m.set.music == true and m.piece == 3 and m.cur.cash == 5, "migration lost data")
	local s, rt = late()
	s.session, s.gifts = 999, { ["1"] = true }
	Core.migrate(s)
	check(s.session == 0 and next(s.gifts) == nil, "session gifts restart on join")
	-- ids that no longer exist are ignored
	s.lv.gone, s.tree.gone, s.ranks.gone, s.cargo.gone, s.hall.gone, s.potions.gone = 3, true, 1, { ["1"] = 3 }, true, 5
	s.equip = { "gone" }
	rt.dirty = true
	local ok, err = pcall(function()
		Core.tick(s, rt, 1)
		Core.equipBest(s, rt)
		s.key, s.voyage = true, 3
		Core.voyagePreview(s)
		assert(Core.doVoyage(s, rt))
	end)
	check(ok, `removed ids crash: {err}`)
end)

test("huge numbers stay finite", function()
	local s, rt = late()
	for _ = 1, 2000 do
		Core.tick(s, rt, 1, at("sGhost"))
	end
	check(not unsafe(s, "state"), unsafe(s, "state") or "")
	for stat, v in Core.stats(s, rt) do
		check(v == v and v < math.huge and v >= 0, `{stat} = {v}`)
	end
	for _, r in C.Rooms do
		if r.boss then
			local d = Core.dps(s, rt, C.Bosses[r.boss])
			check(d == d and d < math.huge, `{r.id} dps {d}`)
		end
	end
	for e = -3, 260 do
		for _, k in { 1, 9.9999 } do
			local t = Format.num(k * 10 ^ e)
			check(#t <= 9 and not string.find(t, "nan") and not string.find(t, "inf"), `{k}e{e} prints as {t}`)
		end
	end
end)

-- ================================================================ geometry and boat stage
test("layout agrees with itself", function()
	for _, r in C.Rooms do
		local cx, cz = Layout.roomCenter(r.id)
		local p = Layout.locate(cx + 3, 1, cz - 4)
		check(p.room == r.id and math.abs(p.x - 3) < 1e-6 and math.abs(p.z + 4) < 1e-6, `{r.id} centre locates to {p.room}`)
		local d = Layout.locate(Layout.dock(r.id))
		check(d.room == nil and math.abs(d.piece - r.piece) < 1e-6, `{r.id} dock is inside a room`)
		if r.tree then
			local depth = Layout.tileDepth(r.tree)
			for _, n in C.Trees[r.tree].nodes do
				local tx, tz = Layout.tile(r.tree, n.col, n.row)
				check(math.abs(tx) + depth / 2 <= 34 and math.abs(tz) + 6.5 <= 36, `{n.id} leaves the room`)
			end
			check(Layout.tile(r.tree, 1, 1) - Layout.tile(r.tree, 1, 2) >= depth, `{r.id} rows overlap`)
		end
	end
	local last = 0
	for n = 0, C.TOTAL do
		local st = Core.boatStage(n)
		check(st >= last and st - last <= 1 and st >= 1 and st <= 24, `boat stage {st} at {n}`)
		last = st
		check(math.abs(Layout.sway(n + 1) - Layout.sway(n)) < 8, `the route jumps sideways at {n}`)
	end
	check(last == 24, `last stage {last}`)
end)

-- ================================================================ random play
test("random play keeps the rules", function()
	local ids = { "", "nope" }
	for _, t in { C.Upgrades, C.NodeById, C.PosterById, C.WareById, C.RankById } :: { any } do
		for id in t do
			table.insert(ids, id)
		end
	end
	for _, z in C.ZoneOrder do
		table.insert(ids, `zone:{z}:crates`)
	end
	table.sort(ids)
	local furthest, voyages = 0, 0
	for run = 1, 12 do
		local rnd = seeded(run * 1009)
		local s, rt = fresh(run)
		local function pick(t: { any }): any
			return t[math.floor(rnd() * #t) + 1]
		end
		local bad: string? = nil
		for step = 1, 6000 do
			local r = rnd()
			local id = pick(ids)
			if r < 0.35 then
				local room = if rt.fight then C.RoomById[rt.fight.room] else pick(C.Rooms)
				Core.tick(s, rt, rnd() * 2, at(room.id, (rnd() - 0.5) * 70, (rnd() - 0.5) * 70, rnd() * 4))
			elseif r < 0.5 then
				for _ = 1, 10 do
					Core.buyPassage(s, rt)
				end
			elseif r < 0.8 then
				Core.buyUpgrade(s, rt, id, pick({ 1, 100, -1, NAN }))
				Core.buyNode(s, rt, id)
				Core.buyPoster(s, rt, id)
				Core.toggleEquip(s, rt, id)
				Core.buyWare(s, rt, pick({ "m1", "m2", "m3", "stars", "" }), id, step * 40)
			elseif r < 0.9 then
				Core.startFight(s, rt, if rnd() < 0.5 then pick(C.Rooms).id else "boss" .. Core.regionOf(math.max(1, s.piece)))
				Core.tap(rt)
				Core.doRite(s, rt)
				Core.tradePearls(s, rt)
			elseif r < 0.95 then
				Core.doVoyage(s, rt)
				s.set.autoRoll, s.set.autoPassage = rnd() < 0.5, rnd() < 0.5
			else -- a windfall, so random play gets somewhere
				Core.give(s, pick(C.CurrencyOrder), 10 ^ (rnd() * 12 * (s.voyage + 1)))
				if rt.fight then
					rt.fight.hp = 0
				end
			end
			if #rt.events > 50 then
				rt.events = {}
			end
			bad = negative(s) or unsafe(s, "state")
			local region = Core.regionOf(math.max(1, s.piece))
			if s.voyage < region - 1 or (region > 1 and not s.passed[tostring(region - 1)]) then
				bad = bad or `piece {s.piece} at voyage {s.voyage} without passing the gate`
			end
			for uid, l in s.lv do
				bad = bad or (if l > C.Upgrades[uid].max then `{uid} level {l}` else nil)
			end
			bad = bad or (if #s.equip > Core.stats(s, rt).slots then `{#s.equip} equipped` else nil)
			if bad then
				bad = `run {run} step {step}: {bad}`
				break
			end
		end
		check(not bad, tostring(bad))
		furthest, voyages = math.max(furthest, s.maxPiece), math.max(voyages, s.voyage)
	end
	print(`  random play got to passage {furthest} and voyage {voyages}`)
end)

print(`\n{passed} checks passed, {#failures} failed`)
for i, f in failures do
	if i > 60 then
		print(`... and {#failures - 60} more`)
		break
	end
	print("FAIL " .. f)
end
process.exit(if #failures > 0 then 1 else 0)
