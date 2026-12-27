local process = require("@lune/process")
local H = require("./h")
local size = process.args[1] or "desk"
if size == "phone" then H.VW, H.VH, H.strokeScaled, H.uis.KeyboardEnabled, H.uis.TouchEnabled = 844, 390, false, false, true
elseif size == "port" then H.VW, H.VH, H.strokeScaled, H.uis.KeyboardEnabled, H.uis.TouchEnabled = 390, 844, false, false, true end
local live = process.args[2] == "live"
H.studio = not live
local Ctx = H.load("client/Ctx")
local Hud, Menus = H.load("client/Hud"), H.load("client/Menus")
local Core, Data, SK = H.load("shared/Core"), H.load("shared/ShopData"), H.load("client/ShopKit")
Hud.start(Ctx); Menus.start(Ctx)
local s, rt = Core.newState(), Core.newRuntime()
local now, packs, fight = 1.8e9, true, nil
local function copy(t) if type(t) ~= "table" then return t end local o = {}; for k, v in t do o[k] = copy(v) end return o end
local function push()
	Ctx.ready = true
	Ctx.state = copy(s); Ctx.rt.dirty = true; Ctx.fire("state", Ctx.state)
	local l = copy({ cur = s.cur, piece = s.piece, maxPiece = s.maxPiece, gauge = 0, den = 0, potions = s.potions, session = s.session, rates = { cash = Core.rate(s, rt, "cash") }, friends = 0, packs = packs, now = now, fight = fight })
	Ctx.lite = l; Ctx.fire("lite", l)
	local ev = rt.events; rt.events = {}
	for _, e in ev do Ctx.fire("ev:" .. e.kind, e.data) end
end
local function sim(t) for _ = 1, t * 5 do push(); H.step(0.2) end end
H.server = function(name, a, b)
	if name == "shop" then
		if a == "stars" then assert(Core.starBuy(s, rt, b.key, now), "star " .. b.key)
		elseif a == "buy" then Core.grant(s, rt, b.key, now, "pass")
		elseif a == "use" then Core.usePotion(s, rt, b.kind, b.n)
		elseif a == "seen" then s.offer[b] = true end
	elseif name == "ware" then assert(Core.buyWare(s, rt, a, b, now)) end
end
local function gui(n) return H.playerGui:FindFirstChild(n) end
local function find(root, name) for _, d in root:GetDescendants() do if d.Name == name then return d end end end
local function click(root, name) local d = assert(find(root, name), "no " .. name); H.sig(d, "Activated").fire(); H.step(0.2) end
local function scroll() for _, d in gui("BoatMenus"):GetDescendants() do if d:IsA("ScrollingFrame") then return d end end end
local function shot(n) H.shot(size .. (live and "L" or "") .. "_" .. n) end
s.cur = { cash = 4.2e9, stars = 646, fuel = 5000 }; s.piece, s.maxPiece = 90, 90; s.lv.moreCash = 30; s.bag = { cash = 5, luck = 2 }; s.set.autoRoll = false
rt.dirty = true
sim(1)
local function pages(tag)
	Menus.open("Shop"); H.step(0.6); push(); H.step(0.2)
	local sc = scroll()
	local step = if size == "desk" then 500 else 500
	local px = 1
	H.layout(); px = H.abs(sc).s
	local canvas = sc.CanvasSize.Y.Offset
	local y, k = 0, 0
	while true do
		sc.CanvasPosition = H.roblox.Vector2.new(0, y * px); k += 1; shot(tag .. k)
		if y + 524 >= canvas then break end
		y = math.min(y + step, canvas - 524)
	end
end
pages("a")
if live then Menus.close(); H.step(1); print("errors", #H.errors); return end
click(gui("BoatMenus"), "Gift_cash2"); shot("b_gift"); click(gui("BoatMenus"), "GiftTo"); local last = H.acts[#H.acts]; assert(last[1] == "shop" and last[3].to == 2 and last[3].key == "cash2")
-- stars mode, with some things owned
s.pass = { cash2 = true }; s.passGift = { goldBoat = true }; s.vipUntil = now + 86400 * 6.4; Core.refreshVip(s, rt, now); rt.dirty = true; push()
click(gui("BoatMenus"), "First"); assert(SK.stars); H.step(0.3); Menus.close(); H.step(0.3); pages("c")
click(gui("BoatMenus"), "Buy_engine"); push(); assert(s.passStars.engine and s.cur.stars == 246)
click(gui("BoatMenus"), "Buy_potLuck"); push(); assert(s.bag.luck == 5)
click(gui("BoatMenus"), "Buy_cashBag"); push()
click(gui("BoatMenus"), "First"); Menus.close(); H.step(0.4)
-- inventory
Menus.open("Inventory"); H.step(0.6); push(); H.step(0.2); shot("d_inv")
Core.openPacks(s, rt, 6); rt.events = {}; s.slots = { a = true }; s.pass.crew2 = true; rt.dirty = true; Core.equipBest(s, rt); push()
local function tab(name) for _, d in gui("BoatMenus"):GetDescendants() do if d:IsA("TextLabel") and d.Text == name then H.sig(d.Parent, "Activated").fire(); H.step(0.2); return end end error(name) end
tab("Abyss Crew"); push(); shot("d_abyss"); tab("🧪 Potions"); push(); shot("d_bag")
click(find(gui("BoatMenus"), "Potion_cash"), "More"); shot("d_bag2"); local n0 = s.bag.cash; click(gui("BoatMenus"), "Use_cash"); push(); print(n0, s.bag.cash, s.potions.cash); assert(n0 - s.bag.cash == 2 and s.potions.cash == 1800); shot("d_bag3"); Menus.close(); H.step(0.4)
-- packs
local seq = { .7, .1, .92, .2, .97, .3, .999, .05, .65, .1 }; local i = 0
s.ranks = {}; s.equip = {}; rt.rand = function() i += 1; return seq[(i - 1) % 10 + 1] end
Core.openPacks(s, rt, 10); push(); H.step(1.3); shot("e_reels"); H.step(3); shot("e_reels2"); H.step(6); shot("e_best"); click(gui("BoatShop"), "PackDone"); H.step(0.5); assert(not find(gui("BoatShop"), "PackOpening"))
Core.openPacks(s, rt, 1); push(); H.step(2.2); shot("e_one"); fight = { room = "boss1" }; push(); H.step(0.4); assert(not find(gui("BoatShop"), "PackOpening"), "open in a fight"); fight = nil
-- offers
s.session = 100; sim(3); assert(not Menus.isOpen()); s.piece, s.maxPiece = 150, 150; fight = { room = "boss1" }; sim(4); assert(not Menus.isOpen(), "offer in fight"); fight = nil; sim(3); assert(Menus.isOpen() and s.offer.starter); H.step(0.5); shot("f_starter")
click(gui("BoatMenus"), "No"); H.step(0.5); assert(not Menus.isOpen()); s.session = 2500; sim(3); assert(not Menus.isOpen(), "too soon"); H.step(600); sim(3); assert(Menus.isOpen()); H.step(0.5); click(gui("BoatMenus"), "Never"); assert(s.offer.brews); shot("f_brews"); assert(find(gui("BoatMenus"), "Close")); click(gui("BoatMenus"), "Close"); H.step(700); sim(5); assert(not Menus.isOpen(), "again")
-- messages, region
Ctx.fire("shop", { text = "Ravi <i> gave you Double Cash! Say thanks!", good = true }); Ctx.fire("shop", { text = "That code does not work.", good = false }); Ctx.fire("ev:swapped", 7); H.step(0.5); packs = false; Menus.open("Shop"); push(); H.step(0.6); scroll().CanvasPosition = H.roblox.Vector2.new(0, 300); shot("g_nopacks"); Menus.close()
print(size, "errors", #H.errors); if #H.errors > 0 then process.exit(1) end
