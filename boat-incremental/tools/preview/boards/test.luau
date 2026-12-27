local H = require("./harness")
local dump = require("./dump")
local R, Ctx, Config, Core = H.roblox, H.Ctx, H.Config, H.Core
local Kinds, Tiles, Boards
-- realistic state: play region by region by granting money and using the real buy functions
local function make(voyage, piece, money, levels)
	local s, rt = Core.newState(), Core.newRuntime()
	local n = 0
	rt.rand = function() n = (n * 16807 + 12345) % 2147483647 return n / 2147483647 end
	s.voyage, s.piece, s.maxPiece = voyage, piece, piece
	for i = 1, voyage - 1 do s.passed[tostring(i)] = true end
	for _, c in Config.CurrencyOrder do s.cur[c] = 1e60 end
	for _, h in { "shiny", "autoCash", "keepT1", "autoGems", "keepFrost" } do Core.buyPoster(s, rt, h) end
	for id, u in Config.Upgrades do if Core.roomOpen(s, Core.upgradeRoom[id]) then Core.buyUpgrade(s, rt, id, math.floor(u.max * levels[(#id + string.byte(id, #id)) % #levels + 1])) end end
	for i, z in Config.ZoneOrder do
		Core.buyUpgrade(s, rt, `zone:{z}:crates`, 4); Core.buyUpgrade(s, rt, `zone:{z}:speed`, 10); Core.buyUpgrade(s, rt, `zone:{z}:luck`, i % 9)
		for _, r in Config.Rooms do if r.zone == z and Core.roomOpen(s, r.id) then for _ = 1, 12 do Core.salvage(s, rt, z, 15, 1) end end end
	end
	for _, p in Config.PoolOrder do for _ = 1, 300 do Core.rollRank(s, rt, p) end end
	for _, nd in Config.Trees.t1.nodes do if nd.row <= 3 + nd.col then Core.buyNode(s, rt, nd.id) end end
	for i = 1, 5 do s.stats["fish" .. i] = math.floor(4000 / Config.Fish[i].odds) end
	s.cur = {} for k, v in money do s.cur[k] = v end
	rt.dirty, rt.events = true, {}
	return s, rt
end
local levels = { 0, 0.3, 1, 0.55, 0.12 }
local early = { cash = 5e4, fuel = 90, stars = 4 }
local late = { cash = 4e40, fuel = 3e6, gems = 4e5, bubbles = 9e4, fish = 3.4e8, pearls = 812, magma = 2.2e7, sugar = 5e13, echoes = 9e6, stars = 31 }
local parts = {}
local function board(kind, room, arg, w, h, tag)
	local p = R.Instance.new("Part")
	p.Size, p.CFrame = R.Vector3.new(w, h, 1), R.CFrame.new(10, 6, 10)
	p:SetAttribute("Kind", kind) p:SetAttribute("Room", room) if arg then p:SetAttribute("Arg", arg) end
	p.Name = `{kind}:{room}:{arg or ""}:{w}x{h}`
	H.tag(tag or "Board", p) table.insert(parts, p)
	return p
end
local folder = R.Instance.new("Folder")
Kinds = H.req(H.client.BoardKinds) Boards = H.req(H.client.Boards)
Ctx.state, Ctx.rt = make(0, 60, early, levels)
Boards.start(Ctx)
local out = {}
local function snap(name)
	for _ = 1, 60 do H.step(0.21) end
	for _, p in parts do
		local b = Boards.list[p]
		if not (b and b.gui) then print("NOT BUILT", p.Name) continue end
		table.insert(out, { name = `{name} {p.Name}`, w = b.info.W, h = b.info.H, tree = dump(b.gui) })
	end
	for _, p in parts do H.untag(p:GetAttribute("Kind") == "machine" and "RankMachine" or "Board", p) end
	parts = {}
end
Kinds.leaders = nil
board("leader", "home", "rolls", 12, 12) board("upgrades", "office", nil, 24, 14) board("zoneTable", "sGrotto", "grotto", 24, 14) board("zoneBuffs", "sGrotto", "grotto", 16, 12)
board("zoneUpgrades", "sGrotto", "grotto", 24, 14) board("upgrades", "fuel", nil, 16, 12) board("voyage", "boss1", nil, 22, 14) board("boss", "boss1", nil, 22, 14) board("sign", "office", "Harbour Office", 18, 4)
board("machine", "ranks1", nil, 15, 9, "RankMachine")
snap("early")
Ctx.fire("leaders", { cash = {}, passages = {}, rolls = {}, time = {} })
local L = { cash = {}, passages = {}, rolls = {}, time = {} }
for i = 1, 8 do for k, m in { cash = 1e30, passages = 1010, rolls = 5e4, time = 9e5 } do table.insert(L[k], { id = i, v = m / i ^ 1.5, name = if i == 2 then "A<b>&Co" else "SailorNumber" .. i }) end end
Ctx.fire("leaders", L)
Ctx.state, Ctx.rt = make(7, 1000, late, levels)
Ctx.state.key, Ctx.state.den, Ctx.state.denLevel, Ctx.state.gauge, Ctx.state.rites = true, 0, 3, Core.forgeCap(Ctx.state, Ctx.rt) * 0.63, 2
Ctx.state.kills = { golem = 2, puffer = 3, kraken = 1 }
for _, a in { "cash", "passages", "rolls", "time" } do board("leader", "home", a, 12, 12) end
for _, r in { "gems", "den", "fishing", "pearls", "forge", "factory", "echo", "ranks1" } do board("upgrades", r, nil, 24, 14) end
board("upgrades", "pearls", nil, 16, 12) board("zoneTable", "sGhost", "ghost", 24, 14) board("zoneTable", "sGrotto", "grotto", 24, 14) board("zoneBuffs", "sTemple", "temple", 16, 12) board("zoneUpgrades", "sTemple", "temple", 24, 14)
board("ranks", "ranks1", "harbor", 24, 14) board("ranks", "ranks4", "phantom", 24, 14)
for _, p in { "autoCash", "shiny", "keepFrost", "autoFuel" } do board("poster", "hall1", p, 16, 13) end
board("poster", "hall2", "autoSalvage", 7, 10)
board("merchant", "merchant1", "m1", 24, 14) board("merchant", "sweetshop", "m3", 24, 14)
for i = 1, 8 do board("boss", "boss" .. i, nil, 22, 14) board("voyage", "boss" .. i, nil, 22, 14) end
board("boss", "den", nil, 22, 14)
board("fish", "fishing", nil, 18, 12) board("pearls", "pearls", nil, 16, 12) board("rite", "echo", nil, 16, 12) board("forge", "forge", nil, 18, 12) board("works", "factory", nil, 18, 12) board("sign", "home", "Home Dock", 24, 7)
board("machine", "ranks1", nil, 15, 9, "RankMachine") local mach = board("machine", "ranks4", nil, 8, 8, "RankMachine")
-- press every visible button of every board, twice as rich and as is
for _ = 1, 60 do H.step(0.21) end
local presses = 0
local function pressAll()
	for _, p in parts do for _, d in Boards.list[p].gui:GetDescendants() do if d:IsA("TextButton") and d.Visible then H.click(d) presses += 1 end end end
end
pressAll()
local seen = {} for _, a in H.acts do seen[a[1]] = (seen[a[1]] or 0) + 1 end
print("pressed", presses, "acts", H.json(seen), "menus", H.json(H.menusCalled))
for _, id in { "moreCash", "gemGrow", "zone:temple:luck" } do Ctx.fire("ev:upgrade", id) end
H.hold(0.55) Ctx.fire("ev:rank", { id = "phantom11", new = true, pool = "phantom" }) H.hold(nil) Ctx.fire("ev:rank", { id = "harbor8", new = true, pool = "harbor" })
-- phantom machine mid-spin capture
local b = Boards.list[mach] table.insert(out, { name = "midspin", w = b.info.W, h = b.info.H, tree = dump(b.gui) })
snap("late")
H.write("boards.json", H.json(out))
-- what a win gives, in every state of the two-win rule
local WG = {}
for _, c in { { 0, false, false }, { 0, true, false }, { 1, false, false }, { 1, false, true } } do
	local s, rt = make(c[1], 105, early, levels) s.key = c[2] s.passed["1"] = c[3] or nil
	Ctx.state, Ctx.rt = s, rt
	board("boss", "boss1", nil, 22, 14) board("voyage", "boss1", nil, 22, 14)
	for _ = 1, 10 do H.step(1.1) end
	for _, p in parts do for _, d in Boards.list[p].gui:GetDescendants() do if d:IsA("TextLabel") and (d.Text:find("Win:") or d.Text:find("oyage") or d.Text:find("KEY") or d.Text:find("SAIL")) then print(c[1], c[2], c[3], d.Text) end end end
	for _, p in parts do H.untag("Board", p) end parts = {}
end
print("folder left", #H.playerGui:FindFirstChild("Boards"):GetChildren())
-- voyage done, passed variants for text checks
print("errors", #H.errors)
