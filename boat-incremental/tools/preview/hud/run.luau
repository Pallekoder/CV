local process = require("@lune/process")
local H = require("./h")
local size, only = process.args[1] or "desk", process.args[2]
if size == "phone" then H.VW, H.VH, H.strokeScaled, H.uis.KeyboardEnabled, H.uis.TouchEnabled = 844, 390, false, false, true
elseif size == "port" then H.VW, H.VH, H.strokeScaled, H.uis.KeyboardEnabled, H.uis.TouchEnabled = 390, 844, false, false, true
elseif size == "tab" then H.VW, H.VH, H.uis.TouchEnabled, H.noThumb = 1024, 768, true, true end
local Ctx = H.load("client/Ctx")
local Hud, Menus = H.load("client/Hud"), H.load("client/Menus")
local Core, Config, Layout = H.load("shared/Core"), H.load("shared/Config"), H.load("shared/Layout")
Hud.start(Ctx); Menus.start(Ctx)
local seed = 7
local function rnd() seed = seed * 16807 % 2147483647; return seed / 2147483647 end

-- a server double: real Core, same payloads as Main
local s, rt = Core.newState(), Core.newRuntime(rnd)
local pos = { room = nil, x = 0, z = 0, y = 0, piece = 0 }
local function copy(t) if type(t) ~= "table" then return t end local o = {}; for k, v in t do o[k] = copy(v) end return o end
local counts = {}
local function push(full, noev)
	if full then Ctx.state = copy(s); Ctx.rt.dirty = true; Ctx.fire("state", Ctx.state) end
	local lite = copy({ cur = s.cur, piece = s.piece, maxPiece = s.maxPiece, gauge = s.gauge, den = s.den, potions = s.potions, session = s.session,
		rates = { cash = Core.rate(s, rt, "cash"), bubbles = Core.rate(s, rt, "bubbles"), sugar = Core.rate(s, rt, "sugar"), magma = Core.rate(s, rt, "magma") }, friends = 0,
		fight = rt.fight and { room = rt.fight.room } or nil })
	Ctx.lite = lite
	for _, k in { "cur", "piece", "maxPiece", "gauge", "den", "potions", "session" } do Ctx.state[k] = lite[k] end
	Ctx.fire("lite", lite)
	local ev = rt.events; rt.events = {}
	for _, e in ev do counts[e.kind] = (counts[e.kind] or 0) + 1; if not noev then Ctx.fire("ev:" .. e.kind, e.data) end end
end
local function stand(piece) H.pos.z = Layout.z(piece); H.pos.x = 0; pos = Layout.locate(0, 1, H.pos.z) end
H.server = function(name, a, b)
	if name == "set" then s.set[a] = b elseif name == "equip" then Core.toggleEquip(s, rt, a) elseif name == "equipBest" then Core.equipBest(s, rt)
	elseif name == "mile" then Core.claimMile(s, rt, a) elseif name == "gift" then Core.claimGift(s, rt, a) elseif name == "ware" then assert(Core.buyWare(s, rt, a, b, 1.8e9), "ware refused")
	elseif name == "voyage" then assert(Core.doVoyage(s, rt)); stand(s.piece) elseif name == "teleport" then assert(Core.roomOpen(s, a)); stand(Config.RoomById[a].piece) end
end
local function sim(sec, noev) for i = 1, sec * 5 do Core.tick(s, rt, 0.2, pos); push(i % 3 == 0, noev); H.step(0.2) end end
local function shot(n) if not only or string.find(n, only, 1, true) then H.shot(size .. "_" .. n) end end
local function guis() local n = 0; for _ in H.playerGui:GetDescendants() do n += 1 end return n end
local function click(root, name) for _, d in root:GetDescendants() do if d.Name == name and d:IsA("GuiButton") then H.sig(d, "Activated").fire(); return true end end error("no button " .. name) end
local function menuGui() return H.playerGui:FindFirstChild("BoatMenus") end

push(true); H.step(0.5); sim(3); shot("00_fresh")
for _, m in { "Shop", "Inventory", "Map", "Cargo", "Profile", "Settings", "Milestones", "Gifts" } do Menus.open(m); H.step(0.5); Menus.close(); H.step(0.3) end
Menus.voyage(); H.step(0.6); shot("01_voyage_locked"); Menus.close(); H.step(0.3)

-- progress: real Core purchases with topped-up purses
local function rich() for _, c in Config.CurrencyOrder do if c ~= "stars" then s.cur[c] = 1e200 end end end
local function advance(to) while s.piece < to do rich(); local why, i = Core.passageBlock(s, rt); if why == "rate" then s.lv.moreCash = 50; for _, n in Config.Trees.t1.nodes do s.tree[n.id] = true end; rt.dirty = true; if Core.passageBlock(s, rt) == "rate" then break end elseif why then error("stuck " .. why .. s.piece) end; Core.buyPassage(s, rt) end end
local function force(to) while s.piece < to do rich(); if not Core.buyPassage(s, rt) then s.piece += 1; s.maxPiece = math.max(s.maxPiece, s.piece); rt.dirty = true end end end
local function win(id) s.cur.fish, s.cur.gems = 1e100, 1e100; rich(); assert(Core.startFight(s, rt, id), "fight"); rt.fight.hp = 0; Core.tick(s, rt, 0.05, { room = id, x = 0, z = 0, y = 0, piece = 0 }) end
for v = 1, 3 do
	force(Config.RoomById["boss" .. v].piece)
	win("boss" .. v); rich(); assert(Core.doVoyage(s, rt)); assert(s.voyage == v)
	force(Config.RoomById["boss" .. v].piece); win("boss" .. v); assert(s.passed[tostring(v)])
end
force(415); rich(); counts = {}
for _, id in { "autoCash", "autoFuel", "shiny", "keepGrotto", "keepT1", "autoGems" } do s.hall[id] = true end
for id in Config.Zones do if s.piece > 0 and (id == "grotto" or id == "canyon" or id == "fossil" or id == "reef" or id == "sunken") then for _ = 1, 25 do Core.salvage(s, rt, id, 12, 1.5) end end end
for _, p in { "harbor", "lagoon" } do for i = 1, 160 do rich(); Core.rollRank(s, rt, p) end end
s.slots.a = true; rt.dirty = true; Core.equipBest(s, rt)
for _, id in { "bubbleCash", "fuelValue", "gemCash", "fastCash", "walk" } do Core.buyUpgrade(s, rt, id, 5) end
s.cur = { cash = 4.2e33, stars = 46, fuel = 8.8e6, gems = 123456, bubbles = 5231, fish = 312 }
s.stats.time, s.session = 9345, 400
s.potions = { cash = 512, luck = 95 }; s.denLevel = 1; s.stats.catches = 40
stand(395); rt.events = {}
sim(5); shot("02_mid")
assert(#menuGui().Root:GetChildren() == 1, "menu left behind")
local base0 = guis()
for i, m in { "Shop", "Inventory", "Map", "Cargo", "Profile", "Settings", "Milestones", "Gifts" } do
	Menus.toggle(m); H.step(0.6); push(true); H.step(0.6); shot("1" .. i .. "_" .. m)
	Menus.toggle(m); H.step(0.4)
end
print("leak check", base0, guis())
Menus.confirm("Hold an Echo Rite?", "Your echoes, their board and all raised wrecks start over. You gain x3 Cash and x2.5 Echoes forever.", function() table.insert(H.acts, { "yes" }) end); H.step(0.5); shot("20_confirm")
click(menuGui(), "First"); H.step(0.4); assert(H.acts[#H.acts][1] == "yes")
-- real clicks through to Core
Menus.open("Gifts"); H.step(0.4); click(menuGui(), "First"); sim(1); assert(s.gifts["1"], "gift"); shot("21_ev_gift"); Menus.close(); sim(3)
Menus.open("Milestones"); H.step(0.4); click(menuGui(), "First"); sim(1); print("miles claimed", (function() local n = 0 for _ in s.miles do n += 1 end return n end)()); Menus.close(); sim(4)
Menus.open("Shop"); H.step(0.4); click(menuGui(), "First"); sim(1); Menus.close(); sim(1)
Menus.open("Inventory"); H.step(0.4); s.equip = {}; click(menuGui(), "First"); assert(#s.equip == 2); Menus.close(); sim(1)
Menus.open("Map"); H.step(0.4); click(menuGui(), "First"); H.step(1); assert(H.acts[#H.acts][1] == "teleport", H.acts[#H.acts][1]); print("frontier", H.acts[#H.acts][2])
-- keys: T opens, Escape closes; gamepad focus
local E = H.roblox.Enum
H.input.fire({ KeyCode = E.KeyCode.T, UserInputType = E.UserInputType.Keyboard }, false); H.step(0.3); assert(#menuGui().Root:GetChildren() == 2)
H.input.fire({ KeyCode = E.KeyCode.Escape, UserInputType = E.UserInputType.Keyboard }, true); H.step(0.3); assert(#menuGui().Root:GetChildren() == 1)
H.lastInput = "Gamepad1"
H.input.fire({ KeyCode = E.KeyCode.DPadLeft, UserInputType = E.UserInputType.Gamepad1 }, false); H.step(0.3); assert(H.guis.SelectedObject and H.guis.SelectedObject.Name == "First")
H.input.fire({ KeyCode = E.KeyCode.ButtonB, UserInputType = E.UserInputType.Gamepad1 }, false); H.step(0.3); assert(H.guis.SelectedObject == nil)
H.lastInput = "Keyboard"
local hud = H.playerGui:FindFirstChild("BoatHud")
click(hud, "Auto"); assert(s.set.autoPassage); click(hud, "Roll"); assert(s.set.autoRoll); sim(1); 
-- reel: really rolled in the crew room by Core, card under the pointer = result
click(hud, "Auto"); s.set.autoPassage = false; Menus.close()
local reel = hud:FindFirstChild("Reel", true)
assert(reel.Visible, "reel hidden"); shot("22_reel_idle")
local lastRank; Ctx.on("ev:rank", function(d) lastRank = d end)
H.pos.z = Layout.z(Config.RoomById.ranks1.piece); H.pos.x = Layout.ROOM_CX; pos = Layout.locate(H.pos.x, 1, H.pos.z); assert(pos.room == "ranks1"); rich()
local landed = 0
for _ = 1, 40 do
	sim(1); shot("23_reel")
	if lastRank then
		H.step(1.2)
		local want = Config.RankById[lastRank.id].name
		local w = nil; for _, f in reel:GetChildren() do if f:IsA("Frame") and f.ClipsDescendants then w = f end end
		H.layout()
		local mid = H.abs(w).w / 2
		for _, d in w:GetDescendants() do if d:IsA("TextLabel") and string.sub(d.Text, 1, 1) == "[" then local a = H.abs(d); local x = a.x + H.abs(d.Parent).x + H.abs(d.Parent.Parent).x; if x <= mid and x + a.w >= mid then assert(d.Text == "[" .. want .. "]", d.Text .. " vs " .. want); landed += 1 end end end
		lastRank = nil
	end
end
assert(landed > 5, "landed " .. landed); print("reel landings checked", landed)
click(hud, "Stop"); assert(s.set.autoRoll == false and not reel.Visible); sim(2); assert(not reel.Visible); H.step(6)
stand(395); s.cur = { cash = 4.2e33, stars = 46, fuel = 8.8e6, gems = 123456, bubbles = 5231, fish = 312 }; sim(1)
-- name tags
local tagGui = H.model.Head.NameTag
assert(tagGui.Title.Text == "[Grand Admiral]" and tagGui.PlayerName.Text == "Ravi <i> ⭐5"); H.other.set("Voyage", 6); assert(tagGui.PlayerName.Text == "Ravi <i> ⭐6")
local fr = H.roblox.Instance.new("Frame"); fr.BackgroundTransparency = 1; fr.Position = H.roblox.UDim2.fromOffset(500, 300); fr.Size = H.roblox.UDim2.fromOffset(240, 52)
for _, c in tagGui:GetChildren() do c:Clone().Parent = fr end
H.shot(size .. "_24_tag", fr)
assert(H.model.Humanoid.DisplayDistanceType.Name == "None")
-- every event
local function ev(k, d) Ctx.fire("ev:" .. k, d) end
local where = Config.RoomById.fuel.piece; H.pos.z = Layout.z(where); H.pos.x = Layout.ROOM_CX; push(true)
for _, id in { "fuelValue", "fuelValue", "fuelCount", "zone:grotto:luck" } do ev("upgrade", id); H.step(0.25) end
ev("node", "t1_1_1"); H.step(0.25); ev("find", { zone = "reef", item = 9, first = true }); ev("potion", "luck"); ev("rank", { id = "harbor5", new = true, pool = "harbor" })
ev("pickup", { cur = "fuel", n = 1200, gold = true }); ev("pickup", { cur = "gems", n = 12 }); Ctx.fire("say", { text = "Ann & <b>Bo</b> found Starfish Idol!", color = { 150, 230, 255 } }); Ctx.fire("say", { text = "Ravi set sail on Voyage 3!", color = { 255, 210, 90 } })
ev("shiny", { zone = "sunken", item = 10 }); H.step(0.55); shot("30_ev_toasts"); H.step(3)
ev("poster", "autoFuel"); ev("ware", "slotA"); ev("ware", "pCash"); ev("pearls", 12); ev("catch", { fish = 8, n = 5 }); ev("catch", { fish = 1, n = 5 }); H.step(0.5); shot("31_ev_toasts2"); H.step(6)
ev("pieces", 420); H.step(0.6); shot("32_ev_pieces"); H.step(4); ev("room", "boss4"); H.step(0.6); shot("33_ev_room"); H.step(4)
ev("gateOpen", 4); H.step(1); shot("34_ev_gate"); H.step(6); ev("gateOpen", 8); H.step(6); ev("voyage", 4); H.step(1); shot("35_ev_voyage"); H.step(6); ev("voyage", 8); H.step(6); ev("rite", 2); H.step(4)
ev("mile", "maxPiece4"); H.step(0.6); shot("36_ev_mile"); H.step(4)
ev("rank", { id = "lagoon11", new = true, pool = "lagoon" }); H.step(0.7); shot("37_ev_fog"); H.step(1.3); shot("38_ev_rare"); H.step(4)
for _, e in { "salvage", "fightStart", "hazard", "hurt", "fightEnd", "passage" } do ev(e, {}) end
-- flood: everything many times per second for 10 s
local peak = 0
for i = 1, 300 do
	for k = 1, 4 do ev("passage", i); ev("pieces", i * 10); ev("room", Config.Rooms[(i + k) % 47 + 1].id); ev("upgrade", "fuelValue"); ev("pickup", { cur = "fuel", n = 1 }); ev("rank", { id = "harbor" .. (k + 6), new = k == 1, pool = "harbor" }); ev("potion", ({ "cash", "luck", "rank", "local" })[k]); Ctx.fire("say", { text = "x" .. i, color = { 1, 1, 1 } }); ev("mile", Config.Miles[i % 30 + 1].id) end
	H.step(1 / 30); peak = math.max(peak, guis())
end
shot("39_flood"); H.step(30); print("instances: before", base0, "peak", peak, "after", guis())
-- voyage screen, ready
force(476); s.key = false; s.voyage = 3; win("boss4"); s.cur.cash = 1e60; s.cur.fish = 1e6; push(true, true); H.step(0.3); rt.events = {}
Menus.voyage(); H.step(0.6); shot("40_voyage"); click(menuGui(), "First"); H.step(0.6); assert(s.voyage == 4); push(true); H.step(1); shot("41_after"); H.step(4)
-- hint states
for _, c in { { "rate", function() s.piece = 475; stand(470); s.lv = {}; s.tree = {}; s.voyage = 3; s.equip = {}; end }, { "key", function() s.piece = 490; s.voyage = 3; s.key = true; stand(488) end }, { "nokey", function() s.key = false end }, { "boss", function() s.voyage = 4; s.passed["4"] = nil end } } do
	c[2](); rt.dirty = true; push(true); H.step(0.6); local w = Core.passageBlock(s, rt); print("hint", c[1], w); shot("42_hint_" .. c[1])
end
-- fight hides, menu refuses
Menus.open("Map"); H.step(0.4); rich(); assert(Core.startFight(s, rt, "boss4")); push(true); H.step(0.7); assert(#menuGui().Root:GetChildren() == 1); Menus.open("Map"); assert(#menuGui().Root:GetChildren() == 1); rt.fight = nil; push(true)
-- end of game
s.voyage = 8; for i = 1, 8 do s.passed[tostring(i)] = true end
s.piece, s.maxPiece = 1009, 1009; rt.dirty = true; rich(); assert(Core.buyPassage(s, rt)); assert(s.done); s.cur = { cash = 3.3e140, stars = 512, fuel = 1e30, gems = 3e22, bubbles = 5e18, fish = 7e25, pearls = 1e9, magma = 4e12, sugar = 3e15, echoes = 2e12 }; s.rites = 5; s.potions = { cash = 900, luck = 900, rank = 900, ["local"] = 3600 }
s.lv = { moreCash = 50, fuelCash = 40, towers = 8, machines = 6, sugarCash = 40 }; stand(1000); push(true); H.step(1.5); shot("50_ending")
H.step(1)
for _, d in hud:GetDescendants() do if d.Name == "Ending" then for _, b in d:GetDescendants() do if b:IsA("TextButton") then H.sig(b, "Activated").fire(); break end end break end end
sim(2); shot("51_late"); for i, m in { "Map", "Inventory", "Cargo", "Profile" } do Menus.open(m); H.step(0.6); shot("6" .. i .. "_late_" .. m) end
Menus.voyage(); H.step(0.5); Menus.close(); Menus.close(); H.step(0.5)
print(size, "errors", #H.errors); if #H.errors > 0 then process.exit(1) end
