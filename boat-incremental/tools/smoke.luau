-- Plays the whole game in the emulator: join, walk the route, every room, every button, every boss, eight voyages, leave, rejoin,
-- two players, session lock, broken DataStores, hostile remotes. Run from the project folder:
--   lune run tools/smoke.luau                 builds the place with rojo first (set ROJO to its path if it is not on PATH)
--   lune run tools/smoke.luau place.rbxlx     uses a built place; add a word to run only the tests whose name contains it
local process = require("@lune/process")
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Emu = require("./emulator")
local C = require("../src/shared/Config")
local Rules = require("../src/shared/Core")
local Layout = require("../src/shared/Layout")

local args = table.clone(process.args)
local place = if args[1] and string.find(args[1], "%.rbxl") then table.remove(args, 1) :: string else nil
local only = args[1]
local temporary = not place
if not place then
	place = "smoke-place.rbxlx" -- removed again at the end
	local res = process.exec(process.env.ROJO or "rojo", { "build", "-o", place :: string })
	assert(res.ok, "rojo build failed: " .. res.stderr)
end

-- ================================================================ reporting
local failures: { string } = {}
local current, checks = "", 0
local seenE, seenW, seenI = 0, 0, 0
local function check(ok: any, text: string)
	checks += 1
	if not ok then
		local line = `[{current}] {text}`
		if not table.find(failures, line) then
			table.insert(failures, line)
		end
	end
end
-- Lines of a trace that are game code, newest first.
local function where(trace: string): string
	local out = {}
	for line in string.gmatch(trace, "[^\n]+") do
		if string.find(line, "server") and not string.find(line, "tools/") and #out < 4 then
			table.insert(out, "\n        " .. string.gsub(line, "^%s+", ""))
		end
	end
	return table.concat(out)
end
local allowed: { string } = {} -- warnings a test expects
local function collect()
	for i = seenE + 1, #Emu.errors do
		local e = Emu.errors[i]
		table.insert(failures, `[{current}] ERROR in {e.world} at {math.floor(e.t)} s: {e.text}{where(e.trace)}`)
	end
	for i = seenW + 1, #Emu.warnings do
		local e = Emu.warnings[i]
		local ok = false
		for _, a in allowed do
			ok = ok or string.find(e.text, a) ~= nil
		end
		if not ok then
			table.insert(failures, `[{current}] WARNING in {e.world}: {e.text}`)
		end
	end
	for i = seenI + 1, #Emu.issues do
		local e = Emu.issues[i]
		table.insert(failures, `[{current}] ISSUE in {e.world}: {e.text}{where(e.trace)}`)
	end
	seenE, seenW, seenI = #Emu.errors, #Emu.warnings, #Emu.issues
end
local function test(name: string, fn: () -> ())
	if only and not string.find(name, only) then
		return
	end
	current = name
	allowed = {}
	local before, t, v = #failures, os.clock(), Emu.now()
	local ok, err = xpcall(fn, function(e)
		return tostring(e) .. "\n" .. debug.traceback()
	end)
	if not ok then
		table.insert(failures, `[{name}] the test itself stopped: {err}`)
	end
	Emu.datastoreFails, Emu.noDatastores, Emu.datastoreDelay, Emu.touch, Emu.viewport, Emu.deferSignals = nil, false, 0.1, false, { 1280, 720 }, false
	collect()
	print(string.format("%-34s %6.1f s real %6.0f s played  %s", name, os.clock() - t, Emu.now() - v, if #failures > before then `{#failures - before} PROBLEMS` else "ok"))
end

-- ================================================================ starting servers, with a window on their private state
local CLIENT_MODULES = { "Sounds", "Atmosphere", "Route", "BoatView", "Boards", "Tiles", "Pickups", "FightView", "Hud", "Menus", "Guide" }
local stubs = { ["ServerScriptService.Server.World"] = [[
return { build = function(parent)
	local p = Instance.new("Part")
	p.Anchored, p.Size, p.CFrame, p.Parent = true, Vector3.new(80, 2, 2000), CFrame.new(-34, -1, -960), parent
end }]] }
for _, m in CLIENT_MODULES do
	stubs["StarterPlayer.StarterPlayerScripts.Client." .. m] = "return { start = function() end }"
end
local saidStubs = false
local function boot(opts: any?): any
	local o: any = table.clone(opts or {})
	o.stubs = stubs
	local w = Emu.server(place :: string, o)
	if #w.stubbed > 0 and not saidStubs then
		saidStubs = true
		print("not built yet, stubbed: " .. table.concat(w.stubbed, ", "))
	end
	w.states, w.runtimes, w.boost = {}, {}, {}
	local core = Emu.require(w, Emu.service(w, "ReplicatedStorage").Shared.Core)
	local store = Emu.require(w, Emu.service(w, "ServerScriptService").Server.Data)
	local load, tick, stats = store.load, core.tick, core.computeStats
	store.load = function(id)
		local s, save = load(id)
		w.states[id] = s
		return s, save
	end
	core.tick = function(s, rt, ...)
		w.runtimes[s] = rt
		return tick(s, rt, ...)
	end
	core.computeStats = function(s, rt)
		local out = stats(s, rt)
		out.cash *= w.boost[s] or 1
		return out
	end
	w.core, w.data = core, store
	Emu.run(0.5)
	return w
end
local function stateOf(c: any): any
	return c.server.states[c.id]
end
local function runtimeOf(c: any): any
	return c.server.runtimes[stateOf(c)]
end
local function ctx(c: any): any
	return Emu.require(c, c.player.inst.PlayerScripts.Client.Ctx)
end
local function join(w: any, name: string, id: number): any
	local c = Emu.join(w, name, id)
	c.id = id
	local up = Emu.untilTrue(function()
		return c.dead or (Emu.root(c) and w.states[id] and ctx(c).ready)
	end, 10)
	check(up, `{name}: no character or no state 10 s after joining`)
	Emu.run(0.5)
	return c
end
local function income(c: any, perSecond: number)
	local w, s = c.server, stateOf(c)
	w.boost[s] = 1
	local rt = runtimeOf(c)
	rt.dirty = true
	w.boost[s] = perSecond / w.core.rate(s, rt, "cash")
	rt.dirty = true
end
local function rich(c: any, amount: number)
	local s = stateOf(c)
	for cur in C.Currencies do
		s.cur[cur] = math.max(s.cur[cur] or 0, amount)
	end
end
local function where3(c: any): any
	local r = Emu.root(c)
	local p = r and r.Position
	return if p then Layout.locate(p.X, p.Y - 3, p.Z) else { piece = 0, x = 0, y = 0, z = 0 }
end

-- ================================================================ moving about
-- Follow the boardwalk to a passage, buying what is missing by walking off the end.
local function travel(c: any, piece: number): boolean
	local s = stateOf(c)
	local still, last, falls = 0, where3(c).piece, c.fell or 0
	while true do
		local at = where3(c).piece
		if math.abs(at - piece) < 0.3 then
			c.goal = nil
			return true
		end
		local to = if piece > at then math.min(at + 1.5, piece) else math.max(at - 1.5, piece)
		to = math.min(to, s.piece + 0.4)
		c.goal = { X = Layout.sway(to), Z = Layout.z(to) }
		Emu.step()
		local r = Emu.root(c)
		if r and r.Position.Y < -1 then
			check(false, `fell off the boardwalk near passage {math.floor(at)} (built {s.piece})`)
			Emu.run(3)
			return false
		end
		still += Emu.dt
		if math.abs(where3(c).piece - last) > 0.25 then
			still, last = 0, where3(c).piece
		elseif still > 4 then
			local wall = Emu.stuckIn(c, c.goal and c.goal.X or 0, r and r.Position.Y or 3, (r and r.Position.Z or 0) - 1)
			c.goal = nil
			check(false, `stuck at passage {string.format("%.1f", at)} on the way to {piece}: built {s.piece}, blocked by {c.server.core.passageBlock(s, runtimeOf(c)) or "nothing"}, in the way: {wall and wall:GetFullName() or "nothing"}`)
			return false
		end
		if (c.fell or 0) > falls then
			check(false, `died near passage {math.floor(at)}`)
			return false
		end
	end
end
local function enter(c: any, id: string): boolean
	local r = C.RoomById[id]
	if not travel(c, r.piece) then
		return false
	end
	Emu.run(0.3)
	local x, z = Layout.roomCenter(id)
	local ok, wall = Emu.walk(c, x, z, 8)
	local at = where3(c)
	check(at.room == id, `{id}: cannot get in, {wall and "stopped by " .. wall:GetFullName() or "nothing in the way"}`)
	check(ok or id == "home" or math.sqrt(at.x ^ 2 + at.z ^ 2) < 16, `{id}: the middle is out of reach, stopped {math.floor(math.sqrt(at.x ^ 2 + at.z ^ 2))} studs away by {wall and wall:GetFullName() or "nothing"}`)
	return at.room == id
end
local function leaveRoom(c: any)
	local at = where3(c)
	if at.room then
		local _, z = Layout.roomCenter(at.room)
		Emu.walk(c, Layout.ROOM_CX + 20, z, 6)
		Emu.walk(c, 0, z, 6)
		check(where3(c).room == nil, `{at.room}: cannot walk out again`)
	end
end

-- ================================================================ buttons
local function label(b: any): string
	local out = {}
	for _, i in b:GetDescendants() do
		if i:IsA("TextLabel") and i.Text ~= "" then
			table.insert(out, i.Text)
		end
	end
	if b:IsA("TextButton") and b.Text ~= "" then
		table.insert(out, b.Text)
	end
	return table.concat(out, "/")
end
local function buttons(c: any, keep: (any) -> boolean): { any }
	local out = {}
	for _, i in c.gui.inst:GetDescendants() do
		if i:IsA("GuiButton") and Emu.visible(i) and keep(i) then
			table.insert(out, i)
		end
	end
	return out
end
-- Buttons of the screen interface must not lie on top of each other or stick out of the screen.
local function layoutCheck(c: any, when: string)
	local list = buttons(c, function(i)
		return i:FindFirstAncestorOfClass("ScreenGui") ~= nil
	end)
	for n, a in list do
		local p, s = a.AbsolutePosition, a.AbsoluteSize
		local name = `{when}: {a.Name} "{label(a)}"`
		check(p.X >= -2 and p.Y >= -60 and p.X + s.X <= Emu.viewport[1] + 2 and p.Y + s.Y <= Emu.viewport[2] + 2, `{name} is off the screen at {math.floor(p.X)}, {math.floor(p.Y)}`)
		for k = n + 1, #list do
			local b = list[k]
			if not a:IsDescendantOf(b) and not b:IsDescendantOf(a) then
				local q, t = b.AbsolutePosition, b.AbsoluteSize
				local w, h = math.min(p.X + s.X, q.X + t.X) - math.max(p.X, q.X), math.min(p.Y + s.Y, q.Y + t.Y) - math.max(p.Y, q.Y)
				check(w < 4 or h < 4, `{name} overlaps {b.Name} "{label(b)}" by {math.floor(w)} x {math.floor(h)}`)
			end
		end
	end
	return #list
end
local pressed = 0
local function press(c: any, b: any)
	pressed += 1
	Emu.click(c, b)
	Emu.step()
end
-- Boards of the room the player is in: each must have a face, and every button gets pressed.
local boardsSeen: { [string]: number } = {}
local function useBoards(c: any, id: string)
	local faces = {}
	for _, g in c.gui.inst:GetDescendants() do
		if g:IsA("SurfaceGui") and g.Adornee then
			faces[g.Adornee] = g
		end
	end
	local mine = {}
	for _, part in Emu.service(c, "CollectionService"):GetTagged("Board") do
		if part:GetAttribute("Room") == id then
			local kind = part:GetAttribute("Kind")
			local face = faces[part]
			boardsSeen[kind] = (boardsSeen[kind] or 0) + 1
			if not table.find(c.server.stubbed, "StarterPlayer.StarterPlayerScripts.Client.Boards") then
				check(face ~= nil and face.Enabled, `{id}: board {kind} {part:GetAttribute("Arg") or ""} is blank`)
				local text = false
				for _, i in face and face:GetDescendants() or {} do
					if i:IsA("TextLabel") and #i.Text > 0 then
						text = true
						check(not string.find(i.Text, "nan") and not string.find(i.Text, "inf[^o%a]") and not string.find(i.Text, "%f[%w]nil%f[%W]") and not string.find(i.Text, "table: "), `{id}: board {kind} says "{i.Text}"`)
					end
				end
				check(text or not face, `{id}: board {kind} has no text`)
			end
			if face then
				mine[face] = true
			end
		end
	end
	for _, b in buttons(c, function(i)
		local g = i:FindFirstAncestorOfClass("SurfaceGui")
		return g ~= nil and mine[g] == true
	end) do
		if b.Parent then
			press(c, b)
		end
	end
end
local function closeMenus(c: any)
	Emu.key(c, "Escape")
	Emu.run(0.5)
end

-- ================================================================ fighting
local function fightBoss(c: any, id: string, seconds: number): boolean
	local w, s = c.server, stateOf(c)
	local rt = runtimeOf(c)
	local boss = C.Bosses[C.RoomById[id].boss :: string]
	local need = C.BossNeed[boss.id]
	if need then
		s.cur[need.cur] = math.max(s.cur[need.cur] or 0, need.amount)
	end
	s.den = 0
	income(c, w.core.bossHp(id) / seconds)
	local x, z = Layout.roomCenter(id)
	Emu.walk(c, x + 8, z, 5)
	-- through the board if there is a button, by remote otherwise
	local go = buttons(c, function(b)
		local g = b:FindFirstAncestorOfClass("SurfaceGui")
		return g ~= nil and g.Adornee ~= nil and g.Adornee:GetAttribute("Kind") == "boss" and g.Adornee:GetAttribute("Room") == id and string.find(string.upper(label(b)), "FIGHT") ~= nil
	end)
	if go[1] then
		press(c, go[1])
	else
		check(table.find(w.stubbed, "StarterPlayer.StarterPlayerScripts.Client.Boards") ~= nil, `{id}: no FIGHT button`)
		Emu.fireServer(c, "Act", "fight", id)
	end
	check(Emu.untilTrue(function()
		return rt.fight
	end, 1), `{id}: the fight does not start ({w.core.fightBlock(s, rt, id)})`)
	-- the board tour may already have started this fight while the player was far richer
	rt.fight.hp = math.min(rt.fight.hp, w.core.dps(s, rt, boss) * 30)
	local kills = s.kills[boss.id] or 0
	local n = 0
	Emu.run(1)
	layoutCheck(c, "in a fight")
	Emu.untilTrue(function()
		n += 1
		local f = rt.fight
		if f then
			f.hearts = f.maxHearts -- keep standing: every hazard gets drawn, hits and all
			if n % 20 == 0 then
				Emu.fireServer(c, "Act", "tap")
				Emu.jump(c)
			end
		end
		return not f
	end, boss.time + 5)
	Emu.run(3)
	w.boost[s] = 1
	rt.dirty = true
	return (s.kills[boss.id] or 0) == kills + 1
end

-- ================================================================ the story
local stores = Emu.stores()
local server, ann

test("join", function()
	server = boot({ stores = stores })
	ann = join(server, "Ann", 1)
	local s = stateOf(ann)
	check(s ~= nil and s.piece <= 3 and s.voyage == 0, "fresh state")
	local names = {}
	for _, r in C.Rooms do
		names[r.id] = false
	end
	for _, d in Emu.service(server, "CollectionService"):GetTagged("RoomDoor") do
		names[d:GetAttribute("Room") or "?"] = true
	end
	for id, has in names do
		check(has or id == "home" or #server.stubbed > 0, `{id} has no RoomDoor`)
	end
	local r = Emu.root(ann)
	local y = Emu.groundAt(ann, r.Position.X, r.Position.Y, r.Position.Z)
	check(y and math.abs(y) < 0.6, `spawned over ground at {y}`)
	local all = Emu.service(server, "Workspace"):GetDescendants()
	print(`  server world {#all} instances, client sees {#Emu.service(ann, "Workspace"):GetDescendants()}, interface {#ann.gui.inst:GetDescendants()}`)
end)

test("first passages, unboosted", function()
	local s = stateOf(ann)
	check(travel(ann, 0), "cannot stand at the start of the route")
	Emu.untilTrue(function()
		ann.goal = { X = 0, Z = Layout.z(s.piece + 0.3) }
		return s.piece >= 3
	end, 60)
	ann.goal = nil
	check(s.piece >= 3, `only {s.piece} passages after 60 s of standing at the end`)
	Emu.run(1)
	check(ctx(ann).lite.piece == s.piece, "client knows the piece")
	check(ann.playerS.attrs.Piece == s.piece and ann.player.attrs.Stage == Rules.boatStage(s.maxPiece), "public attributes are fresh")
end)

test("menus", function()
	local s = stateOf(ann)
	s.session = 4000 -- all gifts ready
	Emu.run(1)
	if table.find(server.stubbed, "StarterPlayer.StarterPlayerScripts.Client.Menus") then
		return
	end
	for _, key in { "Q", "T" } do
		Emu.key(ann, key)
		Emu.run(0.5)
		closeMenus(ann)
	end
	-- press everything on screen, then everything that appears, three levels deep
	local done: { [string]: boolean } = {}
	local function sweep(depth: number)
		for _, b in buttons(ann, function(i)
			return i:FindFirstAncestorOfClass("ScreenGui") ~= nil
		end) do
			local id = if b.Parent then b:GetFullName() .. "|" .. string.gsub(label(b), "[%d%.:]+", "#") else ""
			if b.Parent and Emu.visible(b) and not done[id] then
				done[id] = true
				press(ann, b)
				Emu.run(0.25)
				if depth < 3 then
					sweep(depth + 1)
				end
			end
		end
	end
	sweep(1)
	closeMenus(ann)
	check(pressed >= 10, `only {pressed} buttons on screen`)
	for k in s.set do
		s.set[k] = k == "sound" or k == "music" or k == "otherBoats"
	end
end)

test("sailing", function()
	local function prompts(): { any }
		local out = {}
		for _, i in Emu.service(ann, "Workspace"):GetDescendants() do
			if i:IsA("ProximityPrompt") and i.Enabled then
				table.insert(out, i)
			end
		end
		return out
	end
	local list = prompts()
	if #list == 0 then
		check(table.find(server.stubbed, "StarterPlayer.StarterPlayerScripts.Client.BoatView") ~= nil, "no prompt to board the boat")
		return
	end
	local s = stateOf(ann)
	s.piece, s.maxPiece = 60, 60
	Emu.run(2)
	travel(ann, 50)
	Emu.trigger(ann, prompts()[1])
	Emu.run(1)
	check(ctx(ann).sailing == true, "boarding does not set Ctx.sailing")
	layoutCheck(ann, "sailing")
	local from = where3(ann).piece
	Emu.key(ann, "S", true)
	Emu.run(6)
	Emu.release(ann, "S")
	Emu.key(ann, "W", true)
	Emu.run(3)
	Emu.release(ann, "W")
	check(math.abs(where3(ann).piece - from) > 2, `sailing went from {from} to {where3(ann).piece}`)
	check(where3(ann).piece <= s.piece + 3 and where3(ann).piece >= -3, `sailed off the route to {where3(ann).piece}`)
	local off = buttons(ann, function(b)
		return string.find(string.lower(label(b)), "hop off") ~= nil
	end)
	check(off[1] ~= nil, "no Hop off button")
	if off[1] then
		press(ann, off[1])
	else
		Emu.key(ann, "E")
	end
	Emu.run(2)
	check(ctx(ann).sailing == false, "still sailing after hopping off")
	local r = Emu.root(ann)
	check(math.abs(r.Position.X - Layout.sway(where3(ann).piece)) < 8 and r.Position.Y > 2, `hopped off to {r.Position}`)
	travel(ann, 40)
end)

test("the whole route", function()
	local s = stateOf(ann)
	local heard = { gateOpen = 0, finale = 0, voyage = 0 }
	for kind in heard do
		ctx(ann).on("ev:" .. kind, function()
			heard[kind] += 1
		end)
	end
	check(layoutCheck(ann, "walking") >= 5, "hardly any buttons on screen")
	s.piece, s.maxPiece = 5, math.max(5, s.maxPiece)
	ann.server.boost[s] = 1
	Emu.fireServer(ann, "Act", "teleport", "home")
	Emu.run(1)
	local visited, wins = {}, 0
	for region = 1, 8 do
		for lap = 1, 2 do -- first for the key, then for the gate
			local from = C.Regions[region].from
			for _, r in C.Rooms do
				if r.region == region then
					rich(ann, 1e205)
					income(ann, Rules.cashAt(r.piece) * 10)
					if lap == 1 or r.kind == "boss" then
						if not enter(ann, r.id) then
							-- say it once and carry on from the door
							s.piece = math.max(s.piece, r.piece)
							s.maxPiece = math.max(s.maxPiece, s.piece)
							Emu.fireServer(ann, "Act", "teleport", r.id)
							Emu.run(1)
							Emu.walk(ann, Layout.ROOM_CX + 12, Layout.z(r.piece), 5)
						end
						visited[r.id] = true
						Emu.run(1.5)
						if lap == 1 then
							useBoards(ann, r.id)
							if r.tree then -- walk every column to the back
								for col = 1, 3 do
									for row = 1, C.Trees[r.tree].rows do
										local x, z = Layout.tile(r.tree, col, row)
										Emu.walk(ann, Layout.ROOM_CX + x, Layout.z(r.piece) + z, 3)
									end
									local x, z = Layout.tile(r.tree, col, 1)
									Emu.walk(ann, Layout.ROOM_CX + x, Layout.z(r.piece) + z, 5)
								end
								local owned = 0
								for id in s.tree do
									owned += if string.sub(id, 1, #r.tree) == r.tree then 1 else 0
								end
								local want = 0
								for _, n in C.Trees[r.tree].nodes do
									want += if n.voyage <= s.voyage and (not n.piece or n.piece <= s.maxPiece) then 1 else 0
								end
								check(owned == want, `{r.id}: walking over the chart bought {owned} of {want} tiles`)
							elseif r.kind == "field" or r.kind == "salvage" or r.kind == "forge" or r.kind == "fishing" then
								local before = serde.encode("json", s.stats)
								for _, p in { { 12, 12 }, { -12, 12 }, { -12, -12 }, { 12, -12 }, { 0, 0 } } do
									Emu.walk(ann, Layout.ROOM_CX + p[1], Layout.z(r.piece) + p[2], 3)
									Emu.run(0.7)
								end
								if r.kind == "salvage" or r.kind == "fishing" then
									Emu.run(3)
									check(serde.encode("json", s.stats) ~= before and (s.cargo[r.zone or ""] or r.kind == "fishing"), `{r.id}: nothing salvaged`)
								end
							end
							if r.pool then
								local rolls = s.stats.rankRolls or 0
								Emu.fireServer(ann, "Act", "roll")
								Emu.run(4)
								check((s.stats.rankRolls or 0) > rolls, `{r.id}: no roll`)
							end
						end
						if r.boss then
							closeMenus(ann)
							local won = fightBoss(ann, r.id, 25)
							check(won, `{r.id}: not beaten on lap {lap}`)
							wins += if won then 1 else 0
						end
						if r.kind == "boss" and lap == 1 then
							check(s.key, `{r.id}: no key`)
							rich(ann, 1e205)
							Emu.fireServer(ann, "Act", "voyage")
							Emu.run(1.5)
							check(s.voyage == region, `voyage {region} did not start`)
							check(s.piece >= from - 1 and s.piece < from + 40, `voyage {region} put the route at {s.piece}`)
							local near = where3(ann)
							check(near.piece <= s.piece + 2 and Emu.root(ann).Position.Y > 1, `after voyage {region} the player stands at {near.piece}, route built to {s.piece}`)
						else
							leaveRoom(ann)
						end
					end
				end
			end
			if lap == 2 then
				check(s.passed[tostring(region)], `region {region}: gate still shut`)
				rich(ann, 1e205)
				income(ann, 1e200)
				travel(ann, math.min(C.TOTAL, C.Regions[region].to + 2))
			end
			local st = Emu.stuckIn(ann, Emu.root(ann).Position.X, Emu.root(ann).Position.Y, Emu.root(ann).Position.Z)
			check(not st, `standing inside {st and st:GetFullName()}`)
			collect()
		end
	end
	check(s.piece == C.TOTAL and s.done, `ended at passage {s.piece}, done = {s.done}`)
	check(ann.playerS.attrs.Stage == 24, `final boat stage {ann.playerS.attrs.Stage}`)
	Emu.run(1)
	check(heard.finale == 1, `the client heard finale {heard.finale} times`)
	check(heard.voyage == 8, `the client heard {heard.voyage} voyages of 8`)
	check(heard.gateOpen == 8, `the client heard {heard.gateOpen} gates open of 8`)
	for _, b in buttons(ann, function(i)
		return string.find(label(i), "^Keep sailing") ~= nil
	end) do
		press(ann, b) -- the closing screen waits for the player
	end
	Emu.run(1)
	local rooms = 0
	for _ in visited do
		rooms += 1
	end
	local kinds = {}
	for k, n in boardsSeen do
		table.insert(kinds, `{k} {n}`)
	end
	table.sort(kinds)
	print(`  {rooms} rooms, {wins} boss wins, {pressed} buttons pressed; boards: {table.concat(kinds, ", ")}`)
	print(`  client now has {#Emu.service(ann, "Workspace"):GetDescendants()} instances in the world, {#ann.gui.inst:GetDescendants()} in the interface, {ann.made} made in all`)
end)

test("den", function()
	local s = stateOf(ann)
	rich(ann, 1e205)
	Emu.fireServer(ann, "Act", "teleport", "den")
	Emu.run(1.5)
	enter(ann, "den")
	check(fightBoss(ann, "den", 20), "Prickle not beaten")
	check(s.denLevel >= 1 and s.den > 0, "den level and timer")
end)

test("losing a fight and dying", function()
	local s = stateOf(ann)
	s.piece = C.RoomById.boss1.piece
	Emu.fireServer(ann, "Act", "teleport", "boss1")
	Emu.run(1)
	enter(ann, "boss1")
	server.boost[s] = 1e-250
	local rt = runtimeOf(ann)
	rt.dirty = true
	Emu.fireServer(ann, "Act", "fight", "boss1")
	Emu.run(1)
	check(rt.fight ~= nil, "no fight")
	local x, z = Layout.roomCenter("boss1")
	Emu.walk(ann, x, z, 5)
	check(Emu.untilTrue(function()
		return rt.fight == nil
	end, 60) ~= nil, "standing still never loses")
	Emu.run(3)
	server.boost[s] = 1
	rt.dirty = true
	Emu.root(ann).Parent.Humanoid.Health = 0
	Emu.run(5)
	local r = Emu.root(ann)
	check(r and r.Parent.Humanoid.Health > 0, "no new character 5 s after dying")
	Emu.run(1)
	check(r and Emu.root(ann).Position.Y > 1 and where3(ann).piece > 90, `came back at passage {where3(ann).piece}`)
	travel(ann, 95)
end)

test("falling in", function()
	local r = Emu.root(ann)
	r.CFrame = r.CFrame.Rotation + r.Position * 1 -- keep the heading
	r.Position = r.Position + (r.Position * 0) + (r.CFrame.RightVector * 0) -- no-op writes must be harmless
	r.CFrame = r.CFrame + (Emu.root(ann).CFrame.RightVector * 0)
	ann.goal = { X = 40, Z = r.Position.Z }
	Emu.run(4)
	ann.goal = nil
	Emu.run(4)
	check(Emu.root(ann).Position.Y > 1 and math.abs(Emu.root(ann).Position.X) < 20, `after walking into the canal: {Emu.root(ann).Position}`)
end)

test("two players", function()
	Emu.friends["1:2"] = true
	local bob = join(server, "Bob", 2)
	Emu.run(2)
	local a, b = stateOf(ann), stateOf(bob)
	check(a ~= b and b.piece <= 5 and a.piece > 50, "players share a state")
	check(runtimeOf(ann).friends == 1 and runtimeOf(bob).friends == 1, `friend bonus {runtimeOf(ann).friends} and {runtimeOf(bob).friends}`)
	rich(bob, 1e9)
	travel(bob, 25)
	check(b.piece >= 25 and a.piece ~= b.piece, "Bob's passages")
	Emu.fireServer(ann, "Act", "teleport", "sGrotto")
	Emu.run(4)
	check(ctx(ann).state.piece == a.piece and ctx(bob).state.piece == b.piece, "clients mixed up")
	check(Emu.service(ann, "Players"):FindFirstChild("Bob") ~= nil, "Ann does not see Bob")
	-- doors are personal: Bob's fuel dock is shut
	local shut = false
	for _, d in Emu.service(bob, "CollectionService"):GetTagged("RoomDoor") do
		shut = shut or (d:GetAttribute("Room") == "fuel" and d.CanCollide)
	end
	check(shut or #server.stubbed > 0, "the fuel dock is open for Bob")
	Emu.leave(bob)
	Emu.run(2)
	check(runtimeOf(ann).friends == 0, "friend bonus stays after Bob left")
	check(Emu.service(ann, "Players"):FindFirstChild("Bob") == nil and Emu.service(ann, "Workspace"):FindFirstChild("Bob") == nil, "Bob is still there")
end)

test("hostile remotes", function()
	local s, rt = stateOf(ann), runtimeOf(ann)
	local long = string.rep("x", 5000)
	local junk = { 0 / 0, math.huge, -1, 0, 1.5, true, "", "nope", long, {}, { id = "moreCash" }, "__index", "zone:nope:luck", "boss8", "max" } :: { any }
	for _, name in { "ready", "buy", "node", "poster", "equip", "equipBest", "set", "roll", "fight", "tap", "voyage", "rite", "pearls", "ware", "gift", "mile", "teleport", "nope" } do
		Emu.fireServer(ann, "Act", name)
		for _, a in junk do
			Emu.fireServer(ann, "Act", name, a)
			Emu.fireServer(ann, "Act", name, a, a)
			Emu.run(0.1)
		end
	end
	for _, name in junk do
		Emu.fireServer(ann, "Act", name, "moreCash", 1)
	end
	Emu.run(3)
	for cur, n in s.cur do
		check(n == n and n >= 0, `{cur} is {n}`)
	end
	check(type(s.set.sound) == "boolean", "a setting took junk")
	-- far away players cannot use a room's things
	Emu.fireServer(ann, "Act", "teleport", "home")
	Emu.run(1)
	rt.fight = nil
	Emu.fireServer(ann, "Act", "fight", "boss1")
	Emu.run(0.5)
	check(rt.fight == nil, "started a fight from the home dock")
	-- a flood is cut off
	local calls = 0
	local core = server.core
	local buy = core.buyUpgrade
	core.buyUpgrade = function(...)
		calls += 1
		return buy(...)
	end
	for _ = 1, 500 do
		Emu.fireServer(ann, "Act", "buy", "moreCash", 1)
	end
	Emu.run(1)
	core.buyUpgrade = buy
	check(calls <= 80, `{calls} of 500 requests in one second got through`)
	Emu.run(2)
end)

test("three quiet minutes", function()
	local s = stateOf(ann)
	for k in s.set do
		s.set[k] = true
	end
	for id in C.PosterById do
		s.hall[id] = true
	end
	runtimeOf(ann).dirty = true
	Emu.fireServer(ann, "Act", "teleport", "sGrotto")
	Emu.run(1)
	enter(ann, "sGrotto")
	ann.net = {}
	local made, calls = ann.made, stores.calls.UpdateAsync or 0
	local world, gui = #Emu.service(ann, "Workspace"):GetDescendants(), #ann.gui.inst:GetDescendants()
	Emu.run(180)
	local total, lines = 0, {}
	for k, n in ann.net do
		total += n.bytes
		table.insert(lines, string.format("%s %d x %.1f KB", k, n.n, n.bytes / n.n / 1024))
	end
	table.sort(lines)
	print(string.format("  about %.1f KB/s to a late-game client: %s", total / 180 / 1024, table.concat(lines, ", ")))
	check(total / 180 < 50 * 1024, `sends {math.floor(total / 180 / 1024)} KB/s to one client`)
	check((stores.calls.UpdateAsync or 0) > calls, "no autosave in 3 minutes")
	local world2, gui2 = #Emu.service(ann, "Workspace"):GetDescendants(), #ann.gui.inst:GetDescendants()
	print(`  client instances: world {world} -> {world2}, interface {gui} -> {gui2}, {ann.made - made} made`)
	check(world2 < world * 1.3 + 300 and gui2 < gui * 1.3 + 300, "the client keeps piling up instances")
end)

local saved
test("leave and rejoin", function()
	local s = stateOf(ann)
	Emu.leave(ann)
	Emu.run(2)
	saved = serde.decode("json", serde.encode("json", s))
	local rec = stores.data["DataStore:BoatIncremental_v1"] and stores.data["DataStore:BoatIncremental_v1"].p1
	check(rec ~= nil, "nothing saved")
	check(rec and serde.decode("json", rec).lock == nil, "the lock stays after leaving")
	print(`  save is {rec and #rec} bytes, largest record {stores.largest}`)
	ann = join(server, "Ann", 1)
	local t = stateOf(ann)
	for _, k in { "piece", "maxPiece", "voyage", "rites", "denLevel", "key", "done" } do
		check(t[k] == saved[k], `{k} was {saved[k]}, now {t[k]}`)
	end
	for _, k in { "lv", "tree", "hall", "ranks", "shiny", "kills", "miles", "passed", "slots" } do
		for id, v in saved[k] do
			check(t[k][id] == v or (type(v) == "number" and (t[k][id] or 0) >= v), `{k}.{id} was {v}, now {t[k][id]}`)
		end
	end
	Emu.run(1)
	check(ctx(ann).state.voyage == saved.voyage, "client has the old save")
	Emu.leave(ann)
	Emu.run(0.03)
	ann = join(server, "Ann", 1) -- back at once, while the save is still on its way
	check(stateOf(ann).maxPiece == saved.maxPiece, "a quick rejoin lost progress")
end)

test("moving to another server", function()
	local other = boot({ stores = stores, jobId = "job-2", name = "server2" })
	Emu.leave(ann)
	local there = join(other, "Ann", 1)
	check(not there.kicked and stateOf(there) and stateOf(there).maxPiece == saved.maxPiece, `after switching servers: kicked = {there.kicked}`)
	Emu.leave(there)
	Emu.run(2)
	Emu.close(other)
	ann = join(server, "Ann", 1)
end)

test("session lock", function()
	local other = boot({ stores = stores, jobId = "job-3", name = "server3" })
	local twice = Emu.join(other, "Ann", 1) -- still playing on the first server
	twice.id = 1
	Emu.run(45)
	check(twice.kicked ~= nil, "two servers hold the same save")
	stateOf(ann).cur.stars = 4242
	Emu.leave(ann)
	Emu.run(2)
	ann = join(other, "Ann", 1)
	check(stateOf(ann) and stateOf(ann).cur.stars == 4242, "the refused join damaged the save")
	-- that server dies without saving; the lock runs out
	Emu.crash(other)
	local third = boot({ stores = stores, jobId = "job-4", name = "server4" })
	local early = Emu.join(third, "Ann", 1)
	early.id = 1
	Emu.run(45)
	check(early.kicked ~= nil, "a fresh lock was ignored")
	Emu.run(600)
	ann = join(third, "Ann", 1)
	check(not ann.kicked and stateOf(ann) and stateOf(ann).maxPiece == saved.maxPiece, "the save stays locked for ever after a crash")
	Emu.leave(ann)
	Emu.run(2)
	Emu.close(third)
end)

test("server shutdown", function()
	local w = boot({ stores = stores, jobId = "job-5", name = "server5" })
	local cat, dan = join(w, "Cat", 11), join(w, "Dan", 12)
	rich(cat, 1e9)
	rich(dan, 1e9)
	travel(cat, 15)
	local a, b = stateOf(cat).piece, stateOf(dan).piece
	Emu.close(w)
	local data = stores.data["DataStore:BoatIncremental_v1"]
	local ra, rb = data.p11 and serde.decode("json", data.p11), data.p12 and serde.decode("json", data.p12)
	check(ra and ra.state.piece == a and rb and rb.state.piece == b, "shutdown lost progress")
	check(ra and not ra.lock and rb and not rb.lock, "shutdown left locks behind")
end)

test("broken DataStores", function()
	allowed = { "load failed", "save failed" }
	local mine = Emu.stores()
	local w = boot({ stores = mine, jobId = "job-6", name = "server6" })
	local eve = join(w, "Eve", 21)
	stateOf(eve).cur.stars = 77
	Emu.leave(eve)
	Emu.run(2)
	local before = mine.data["DataStore:BoatIncremental_v1"].p21
	-- everything fails: refuse the player rather than hand out an empty boat
	Emu.datastoreFails = function()
		return true
	end
	eve = Emu.join(w, "Eve", 21)
	eve.id = 21
	Emu.run(30)
	check(eve.kicked ~= nil, "let a player in without a save")
	Emu.leave(eve)
	Emu.run(20)
	check(mine.data["DataStore:BoatIncremental_v1"].p21 == before, "a failed load changed the save")
	-- one call in two fails: retries carry it
	local n = 0
	Emu.datastoreFails = function()
		n += 1
		return n % 2 == 1
	end
	eve = Emu.join(w, "Eve", 21)
	eve.id = 21
	Emu.run(12)
	check(not eve.kicked and stateOf(eve) and stateOf(eve).cur.stars == 77, "a flaky load lost the save")
	stateOf(eve).cur.stars = 88
	Emu.leave(eve)
	Emu.run(15)
	Emu.datastoreFails = nil
	check(serde.decode("json", mine.data["DataStore:BoatIncremental_v1"].p21).state.cur.stars == 88, "a flaky save was lost")
	Emu.close(w)
end)

test("leaving while the save loads", function()
	local mine = Emu.stores()
	local w = boot({ stores = mine, jobId = "job-7", name = "server7" })
	Emu.datastoreDelay = 2
	local fay = Emu.join(w, "Fay", 31)
	fay.id = 31
	Emu.run(1)
	Emu.leave(fay)
	Emu.run(10)
	local rec = mine.data["DataStore:BoatIncremental_v1"].p31
	check(rec and not serde.decode("json", rec).lock, "leaving during the load keeps the lock")
	Emu.close(w)
end)

test("a slow save must not lose the client", function()
	local w = boot({ stores = Emu.stores(), jobId = "job-8", name = "server8" })
	Emu.datastoreDelay = 3 -- the client is ready long before its save is
	local gus = Emu.join(w, "Gus", 41)
	gus.id = 41
	Emu.run(12)
	check(ctx(gus).ready, "the client's `ready` arrived before the save had loaded and was dropped: this player never receives any state")
	Emu.close(w)
end)

test("Studio without API access", function()
	allowed = { "DataStores are off" }
	Emu.noDatastores = true
	Emu.studio = true
	local w = boot({ name = "studio", jobId = "" })
	local hal = join(w, "Hal", 51)
	check(not hal.kicked and stateOf(hal), "cannot play in Studio with DataStores off")
	rich(hal, 1e9)
	travel(hal, 12)
	Emu.close(w)
	Emu.studio = false
end)

test("phone, deferred signals", function()
	Emu.touch, Emu.viewport, Emu.deferSignals = true, { 844, 390 }, true
	local w = boot({ name = "phone", jobId = "job-9" })
	local ivy = join(w, "Ivy", 61)
	stateOf(ivy).piece, stateOf(ivy).maxPiece, stateOf(ivy).voyage = 100, 100, 1
	rich(ivy, 1e12)
	Emu.run(1)
	layoutCheck(ivy, "on a phone")
	for _ = 1, 2 do
		for _, b in buttons(ivy, function(i)
			return i:FindFirstAncestorOfClass("ScreenGui") ~= nil
		end) do
			if b.Parent and Emu.visible(b) then
				press(ivy, b)
				Emu.run(0.2)
			end
		end
	end
	Emu.fireServer(ivy, "Act", "teleport", "sGrotto")
	Emu.run(1)
	enter(ivy, "sGrotto")
	useBoards(ivy, "sGrotto")
	Emu.close(w)
end)

print(`\n{checks} checks, {#failures} problems`)
for _, f in failures do
	print("FAIL " .. f)
end
if temporary then
	fs.removeFile(place :: string)
end
process.exit(if #failures > 0 then 1 else 0)
