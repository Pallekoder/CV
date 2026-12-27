--!strict
-- Owns every player's state. Clients only send intent; positions are read from the server's copy of the character.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Config = require(Shared:WaitForChild("Config")) :: any
local Core = require(Shared:WaitForChild("Core")) :: any
local Layout = require(Shared:WaitForChild("Layout")) :: any
local Data = require(script.Parent:WaitForChild("Data")) :: any
local Shop = require(script.Parent:WaitForChild("Shop")) :: any

local net = Instance.new("Folder")
net.Name = "Net"
local Act = Instance.new("RemoteEvent")
Act.Name = "Act"
Act.Parent = net
local Sync = Instance.new("RemoteEvent")
Sync.Name = "Sync"
Sync.Parent = net
net.Parent = ReplicatedStorage

local World = require(script.Parent:WaitForChild("World")) :: any
World.build(workspace)
Players.CharacterAutoLoads = false

type Session = { s: any, rt: any, save: boolean, pos: any, ready: boolean, full: boolean, sinceFull: number, budget: number, moved: number, [string]: any }
local sessions: { [Player]: Session } = {}
local early: { [Player]: boolean } = {} -- clients that said `ready` while their save was still loading
local leaders: any = {}
local names: { [number]: string } = {}

local TICK = 0.1
local LITE = 0.2

-- ---------------------------------------------------------------- characters
local function place(player: Player, roomId: string)
	local char = player.Character
	if char then
		local x, y, z = Layout.dock(roomId)
		char:PivotTo(CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x, y, z - 10)))
	end
end

-- The last room you opened: where you respawn, rejoin and start a voyage from.
local function frontier(s: any): string
	local id = "home"
	for _, r in Config.Rooms do
		if Core.roomOpen(s, r.id) then
			id = r.id
		end
	end
	return id
end

local function onCharacter(player: Player, char: Model)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	local ses = sessions[player]
	if not hum or not ses then
		return
	end
	hum.WalkSpeed = Core.stats(ses.s, ses.rt).walk
	hum.Died:Connect(function()
		task.wait(3)
		if player.Parent then
			player:LoadCharacterAsync()
		end
	end)
	task.wait(0.1)
	place(player, frontier(ses.s))
end

local function refreshPublic(player: Player, ses: Session)
	player:SetAttribute("Stage", Core.boatStage(ses.s.maxPiece))
	player:SetAttribute("Piece", ses.s.piece)
	player:SetAttribute("Voyage", ses.s.voyage)
	local rank = ses.s.equip[1] and Config.RankById[ses.s.equip[1]]
	player:SetAttribute("Title", rank and rank.name or "")
	player:SetAttribute("TitleTier", rank and rank.tier or 0)
	player:SetAttribute("VIP", Core.isVip(ses.s))
	player:SetAttribute("GoldBoat", Core.hasPass(ses.s, "goldBoat"))
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = Core.stats(ses.s, ses.rt).walk
	end
end

Shop.start({ sessions = sessions, Sync = Sync, refresh = refreshPublic })

local function say(text: string, color: { number })
	Sync:FireAllClients("say", { text = text, color = color })
end

-- ---------------------------------------------------------------- requests
local function str(v: any): string
	return if type(v) == "string" and #v <= 40 then v else ""
end

local handlers: { [string]: (Player, Session, any, any) -> () } = {
	ready = function(_, ses)
		ses.ready, ses.full = true, true
	end,
	buy = function(_, ses, id, n)
		Core.buyUpgrade(ses.s, ses.rt, str(id), if n == "max" then 100 else 1)
	end,
	node = function(_, ses, id)
		Core.buyNode(ses.s, ses.rt, str(id))
	end,
	poster = function(_, ses, id)
		Core.buyPoster(ses.s, ses.rt, str(id))
	end,
	equip = function(_, ses, id)
		Core.toggleEquip(ses.s, ses.rt, str(id))
	end,
	equipBest = function(_, ses)
		Core.equipBest(ses.s, ses.rt)
	end,
	set = function(_, ses, key, v)
		key = str(key)
		if type(ses.s.set[key]) == "boolean" and type(v) == "boolean" then
			ses.s.set[key] = v
		end
	end,
	roll = function(_, ses)
		Core.manualRoll(ses.s, ses.rt, ses.pos.room)
	end,
	fight = function(_, ses, roomId)
		if ses.pos.room == str(roomId) then
			Core.startFight(ses.s, ses.rt, str(roomId))
		end
	end,
	tap = function(_, ses)
		Core.tap(ses.rt)
	end,
	voyage = function(player, ses)
		if Core.doVoyage(ses.s, ses.rt) then
			place(player, frontier(ses.s))
			say(`{player.DisplayName} set sail on Voyage {ses.s.voyage}!`, { 255, 210, 90 })
			task.spawn(Data.publish, player.UserId, ses.s)
		end
	end,
	rite = function(_, ses)
		Core.doRite(ses.s, ses.rt)
	end,
	pearls = function(_, ses)
		Core.tradePearls(ses.s, ses.rt)
	end,
	ware = function(_, ses, stock, id)
		local stockId = str(stock)
		if stockId ~= "stars" then
			local room = ses.pos.room and Config.RoomById[ses.pos.room]
			if not room or room.stock ~= stockId then
				return
			end
		end
		Core.buyWare(ses.s, ses.rt, stockId, str(id), os.time())
	end,
	gift = function(_, ses, i)
		if type(i) == "number" then
			Core.claimGift(ses.s, ses.rt, i)
		end
	end,
	mile = function(_, ses, id)
		Core.claimMile(ses.s, ses.rt, str(id))
	end,
	shop = function(player, ses, verb, arg)
		task.spawn(Shop.act, player, ses, verb, arg) -- purchases wait for web calls
	end,
	teleport = function(player, ses, roomId)
		roomId = str(roomId)
		if Core.roomOpen(ses.s, roomId) and not ses.rt.fight then
			place(player, roomId)
		end
	end,
}

Act.OnServerEvent:Connect(function(player: Player, name: any, a: any, b: any)
	local ses = sessions[player]
	if not ses and name == "ready" and player.Parent then
		early[player] = true
	end
	local fn = type(name) == "string" and handlers[name]
	if not ses or not fn or ses.budget <= 0 then
		return
	end
	ses.budget -= 1
	fn(player, ses, a, b)
	if name ~= "tap" then
		ses.full = true
	end
end)

-- ---------------------------------------------------------------- joining and leaving
local function join(player: Player)
	local state, canSave = Data.load(player.UserId)
	if not player.Parent then
		if canSave then
			Data.save(player.UserId, state, true)
		end
		return
	end
	if not state then
		player:Kick("Your save could not be opened. It may still be in use on another server. Please rejoin in a minute; nothing was lost.")
		return
	end
	names[player.UserId] = player.DisplayName
	local rng = Random.new()
	local rt = Core.newRuntime(function()
		return rng:NextNumber()
	end)
	local ses: Session = { s = state, rt = rt, save = canSave, pos = Layout.locate(0, 0, 0), ready = early[player] == true, full = true, sinceFull = 0, budget = 40, moved = 0 }
	sessions[player] = ses
	early[player] = nil
	Shop.join(player, ses)
	refreshPublic(player, ses)
	player.CharacterAdded:Connect(function(char)
		onCharacter(player, char)
	end)
	player:LoadCharacterAsync()
	Sync:FireClient(player, "leaders", leaders)
end

local function countFriends(player: Player): number
	local n = 0
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local ok, yes = pcall(function()
				return player:IsFriendsWithAsync(other.UserId)
			end)
			if ok and yes then
				n += 1
			end
		end
	end
	return n
end

local function recountFriends()
	for player, ses in sessions do
		task.spawn(function()
			ses.rt.friends = countFriends(player)
			ses.rt.dirty = true
		end)
	end
end

Players.PlayerAdded:Connect(function(player)
	join(player)
	recountFriends()
end)
for _, p in Players:GetPlayers() do
	task.spawn(join, p)
end
Players.PlayerRemoving:Connect(function(player)
	local ses = sessions[player]
	sessions[player] = nil
	early[player] = nil
	if ses and ses.save then
		Data.save(player.UserId, ses.s, true)
		Data.publish(player.UserId, ses.s)
	end
	recountFriends()
end)
game:BindToClose(function()
	local left = 0
	for player, ses in sessions do
		if ses.save then
			left += 1
			task.spawn(function()
				Data.save(player.UserId, ses.s, true)
				left -= 1
			end)
		end
	end
	local t = os.clock()
	while left > 0 and os.clock() - t < 25 do
		task.wait(0.1)
	end
end)

-- ---------------------------------------------------------------- the loop
local GLOBAL_FINDS = { rank = true, pack = true, find = true, shiny = false, voyage = false, finale = true }
local function announce(player: Player, e: any)
	if not GLOBAL_FINDS[e.kind] then
		return
	end
	if e.kind == "rank" then
		local r = Config.RankById[e.data.id]
		if r.odds >= 5000 then
			say(`{player.DisplayName} recruited [{r.name}]!`, { 255, 170, 60 })
		end
	elseif e.kind == "find" and e.data.item == 10 then
		say(`{player.DisplayName} found {Config.Zones[e.data.zone].items[10].name}!`, { 150, 230, 255 })
	elseif e.kind == "pack" then
		for id in e.data.fresh do
			local r = Config.RankById[id]
			if r.tier >= 11 then
				say(`{player.DisplayName} pulled [{r.name}] from the abyss!`, { 190, 130, 255 })
			end
		end
	elseif e.kind == "finale" then
		say(`{player.DisplayName} beat The Drowned Captain and reached the edge of the sea!`, { 120, 255, 180 })
	end
end

local function step(player: Player, ses: Session, dt: number)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local p = root.Position
		ses.pos = Layout.locate(p.X, p.Y - 3, p.Z)
	end
	local vip = ses.s.vipOn
	Core.refreshVip(ses.s, ses.rt, os.time())
	if ses.s.vipOn ~= vip then
		ses.full = true -- started or ran out: the client, the name tag and the walk speed follow
	end
	Core.tick(ses.s, ses.rt, dt, ses.pos)
	-- walking off the built end of the route buys the next passage (REF)
	if root and not ses.pos.room and ses.pos.piece >= ses.s.piece - 0.6 and ses.pos.piece <= ses.s.piece + 3 then
		Core.buyPassage(ses.s, ses.rt)
	end
	-- stepping on a chart tile buys it (REF)
	local room = ses.pos.room and Config.RoomById[ses.pos.room]
	if room and room.tree and ses.pos.y < 8 then
		local tree = Config.Trees[room.tree]
		local depth = Layout.tileDepth(room.tree) / 2
		for _, n in tree.nodes do
			local x, z = Layout.tile(room.tree, n.col, n.row)
			if math.abs(ses.pos.x - x) < depth and math.abs(ses.pos.z - z) < Layout.TILE[2] / 2 and Core.nodeState(ses.s, n.id) == "open" then
				Core.buyNode(ses.s, ses.rt, n.id)
			end
		end
	end
end

local function lite(ses: Session): any
	local s, rt = ses.s, ses.rt
	local f = rt.fight
	return {
		cur = s.cur, piece = s.piece, maxPiece = s.maxPiece, gauge = s.gauge, den = s.den, potions = s.potions, session = s.session,
		rates = { cash = Core.rate(s, rt, "cash"), bubbles = Core.rate(s, rt, "bubbles"), sugar = Core.rate(s, rt, "sugar"), magma = Core.rate(s, rt, "magma") },
		field = ses.pos.room and rt.fields[ses.pos.room] or nil,
		fight = f and { room = f.room, boss = f.boss, hp = f.hp, max = f.max, hearts = f.hearts, maxHearts = f.maxHearts, left = f.left, phase = f.phase } or nil,
		friends = rt.friends, rolls = s.stats.rankRolls, crates = s.stats.crates,
		packs = ses.packs == true, now = os.time(), -- shop: packs allowed for this player, and the clock VIP and bundles run on
	}
end
-- What the client gets as "full": all but the purchase book-keeping.
local function public(s: any): any
	local out = table.clone(s)
	out.receipts, out.pending = nil, nil
	return out
end

local acc, liteAcc = 0, 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	liteAcc += dt
	if acc >= TICK then
		local d = math.min(acc, 1)
		acc = 0
		for player, ses in sessions do
			ses.budget = math.min(40, ses.budget + d * 25)
			local wasDirty = ses.rt.dirty
			local ok, err = pcall(step, player, ses, d)
			if not ok then
				warn("[Boat] tick failed for", player.Name, err)
			end
			if wasDirty or #ses.rt.events > 0 then
				ses.full = true
			end
			if #ses.rt.events > 0 then
				for _, e in ses.rt.events do
					announce(player, e)
				end
				if ses.ready then
					Sync:FireClient(player, "ev", ses.rt.events)
				end
				ses.rt.events = {}
			end
			ses.sinceFull += d
			if ses.ready and ses.full and ses.sinceFull >= 0.5 then
				ses.sinceFull, ses.full = 0, false
				Sync:FireClient(player, "full", public(ses.s))
				refreshPublic(player, ses)
			end
		end
	end
	if liteAcc >= LITE then
		liteAcc = 0
		for player, ses in sessions do
			if ses.ready then
				Sync:FireClient(player, "lite", lite(ses))
			end
		end
	end
end)

-- autosave, staggered; leaderboards every two minutes
task.spawn(function()
	while true do
		task.wait(120)
		for player, ses in table.clone(sessions) do -- players come and go during the waits
			if ses.save and sessions[player] == ses then
				task.spawn(Data.save, player.UserId, ses.s, false)
				task.spawn(Data.publish, player.UserId, ses.s)
				task.wait(1)
			end
		end
		local ok, res = pcall(Data.leaders)
		if ok then
			for _, list in res do
				for _, e in list do
					if not names[e.id] then
						local got, name = pcall(function()
							return Players:GetNameFromUserIdAsync(e.id)
						end)
						names[e.id] = if got then name else "Sailor"
					end
					e.name = names[e.id]
				end
			end
			leaders = res
			Sync:FireAllClients("leaders", leaders)
		end
	end
end)
