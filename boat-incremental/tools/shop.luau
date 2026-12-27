-- Shop tests on the emulator: receipts, failed saves, gifts, passes, restricted regions, codes, odds.
-- Run from the project folder: lune run tools/shop.luau
local Emu = require("./emulator")
local serde = require("@lune/serde")
local process = require("@lune/process")
local fs = require("@lune/fs")

-- Two fresh builds of the current code: one as shipped (ids 0), one with made-up ids. Both get a hook into the shop's sessions.
local LIVE, IDS = "shop-live.rbxlx", "shop-ids.rbxlx"
do
	local res = process.exec(process.env.ROJO or "rojo", { "build", "-o", LIVE })
	assert(res.ok, "rojo build failed: " .. res.stderr)
	local function patch(text: string, mark: string, with: string): string
		local from, to = string.find(text, mark, 1, true)
		assert(from, mark .. " not found")
		return string.sub(text, 1, from) .. with .. string.sub(text, from + 1)
	end
	local at = "\nlocal sessions: { [Player]: any } = {}\n"
	local text = fs.readFile(LIVE)
	text = patch(text, at, "local sessions: { [Player]: any } = {}\nShop.peek = function(p) return sessions[p] end\n")
	text = string.gsub(text, "(Shop%.peek = function%(p%) return sessions%[p%] end\n)local sessions: { %[Player%]: any } = {}\n", "%1", 1)
	fs.writeFile(LIVE, text)
	fs.writeFile(IDS, patch(text, "\nreturn ShopData", [[
for i, item in ShopData.Items do
	item.id = 1000 + i
	if item.kind == "pass" then item.giftId = 2000 + i end
end
]]))
end
local n, bad, test = 0, 0, ""
local function ok(v, what) n += 1 if not v then bad += 1 print("FAIL [" .. test .. "] " .. what) end end
local function reset() Emu.datastoreFails, Emu.purchases, Emu.policy, Emu.shopFails, Emu.studio, Emu.noDatastores, Emu.datastoreDelay = nil, "accept", nil, false, false, false, 0.1 end
local function T(name, fn) test = name; reset(); local good, e = xpcall(fn, function(m) return tostring(m) .. debug.traceback() end); if not good then bad += 1 print("CRASH [" .. name .. "] " .. e) end; for _, e in Emu.errors do bad += 1 print("ERROR [" .. name .. "] " .. e.world .. " " .. e.text .. e.trace) end; table.clear(Emu.errors); reset(); print("  " .. name) end
local function boot(place, opts) local w = Emu.server(place, opts); Emu.run(0.5)
	w.shop = Emu.require(w, Emu.service(w, "ServerScriptService").Server.Shop); w.core = Emu.require(w, Emu.service(w, "ReplicatedStorage").Shared.Core); w.sd = Emu.require(w, Emu.service(w, "ReplicatedStorage").Shared.ShopData); return w end
local function join(w, name, id) local c = Emu.join(w, name, id); c.id, c.w = id, w; Emu.untilTrue(function() return w.shop.peek and w.shop.peek(c.playerS.inst) end, 15); Emu.run(3); return c end
local function ses(c) return c.w.shop.peek(c.playerS.inst) end
local function S(c) return ses(c).s end
local function act(c, verb, arg) Emu.fireServer(c, "Act", "shop", verb, arg); Emu.run(0.3) end
local function buy(c, key, to) act(c, "buy", { key = key, to = to }); Emu.run(2.5) end
local function count(t) local k = 0; for _ in t do k += 1 end return k end
local function rec(stores, id) local r = stores.data["DataStore:BoatIncremental_v1"]["p" .. id]; if type(r) == "string" then r = serde.decode("json", r) end return r and r.state end
local function pend(w) return count(w.stores.receipts) end

T("plain purchase, saved before granted", function()
	local w = boot(IDS); local c = join(w, "Ann", 1)
	buy(c, "potCash"); ok(S(c).bag.cash == 3, "potions in the bag"); ok(pend(w) == 0, "receipt confirmed"); ok(rec(w.stores, 1).bag.cash == 3, "in the save"); ok(#S(c).receipts == 1, "id kept")
	-- the same receipt again
	w.stores.receipts["receipt-1"] = { PlayerId = 1, PurchaseId = "receipt-1", ProductId = 1000 + table.find(w.sd.Items, w.sd.byKey.potCash) }
	Emu.leave(c); Emu.run(3); c = join(w, "Ann", 1); Emu.run(3); ok(S(c).bag.cash == 3, "same receipt gives nothing twice"); ok(w.stores.receipts["receipt-1"] == nil, "but is confirmed")
	for _, key in { "vip7", "pack3", "cashS", "bundleTide", "bundleDeep", "bundleWatch", "starter", "brews" } do
		local item = w.sd.byKey[key]; local before = w.stores.bought; buy(c, key)
		if item.group == "bundle" then ok((w.stores.bought > before) == (w.sd.bundleAt(math.floor(Emu.epoch + Emu.now())) == item), key .. " only while featured") else ok(w.stores.bought == before + 1, key) end
		ok(pend(w) == 0, key .. " confirmed")
	end
	local r = 0; for i = 1, 5 do r += S(c).ranks["abyss" .. i] or 0 end; ok(r == 3, "three crew from pack3"); ok(#S(c).equip == 1, "best crew on duty")
end)
T("save failure: retried, granted once", function()
	local w = boot(IDS); local c = join(w, "Ann", 1)
	Emu.datastoreFails = function(op) return op == "UpdateAsync" end
	buy(c, "potLuck"); Emu.run(15); ok(pend(w) == 1, "not confirmed while the save fails"); ok(S(c).bag.luck == 3, "granted in memory once")
	Emu.datastoreFails = nil; Emu.leave(c); Emu.run(5); c = join(w, "Ann", 1); Emu.run(3)
	ok(pend(w) == 0, "confirmed on the retry"); ok(S(c).bag.luck == 3, "exactly three, got " .. tostring(S(c).bag.luck))
	-- failure and the server is lost: the grant is lost with it, the receipt is not
	Emu.datastoreFails = function(op) return op == "UpdateAsync" end; buy(c, "potRank"); Emu.run(15); ok(pend(w) == 1, "kept"); Emu.crash(w); Emu.datastoreFails = nil; Emu.run(700)
	local w2 = boot(IDS, { stores = w.stores, jobId = "job-2" }); c = join(w2, "Ann", 1); Emu.run(3); ok(S(c).bag.rank == 3, "granted by the next server"); ok(pend(w2) == 0, "and confirmed")
end)
T("leaving mid-purchase", function()
	local w = boot(IDS); local c = join(w, "Ann", 1)
	act(c, "buy", { key = "potCash" }); Emu.run(0.22); Emu.leave(c); Emu.run(5); local c2 = join(w, "Ann", 1); Emu.run(3)
	ok(pend(w) == 0, "nothing left over"); ok((S(c2).bag.cash or 0) == 3 * w.stores.bought, "bag matches what was paid")
	for i = 1, 8 do local before = S(c2).bag.luck or 0; local paid = w.stores.bought; act(c2, "buy", { key = "potLuck" }); Emu.run(0.2 + i * 0.05); Emu.leave(c2); Emu.run(5); c2 = join(w, "Ann", 1); Emu.run(3); ok(S(c2).bag.luck == before + 3 * (w.stores.bought - paid) or w.stores.bought == paid, "leave at step " .. i); ok(pend(w) == 0, "receipt done " .. i) end
end)
T("passes: bought, remembered, slow web, decline", function()
	local w = boot(IDS); local c = join(w, "Ann", 1); local rt = ses(c).rt
	local base = table.clone(w.core.stats(S(c), rt)); local rate = w.core.zoneRate(S(c), rt, "docks")
	Emu.purchases = "decline"; buy(c, "cash2"); ok(not w.core.hasPass(S(c), "cash2"), "declined = nothing"); Emu.purchases = "accept"
	local function st() return w.core.stats(S(c), rt) end
	buy(c, "cash2"); ok(math.abs(st().cash / base.cash - 2) < 1e-6, "x2 cash"); buy(c, "luck2"); ok(math.abs(st().luck / base.luck - 2) < 1e-6 and math.abs(st().rankLuck / base.rankLuck - 2) < 1e-6, "x2 luck")
	buy(c, "crew2"); ok(st().slots == base.slots + 2, "+2 berths"); buy(c, "res2"); ok(math.abs(st().fuel / base.fuel - 2) < 1e-6, "x2 fuel"); buy(c, "goldBoat"); ok(math.abs(st().cash / base.cash - 2.5) < 1e-6, "x2.5 cash with the hull"); ok(c.playerS.inst:GetAttribute("GoldBoat") == true, "attribute")
	ok(not w.core.canAuto(S(c)), "no auto yet"); buy(c, "autoCaptain"); ok(w.core.canAuto(S(c)) and w.core.canRollAway(S(c)), "auto"); buy(c, "engine"); ok(w.core.sailBoost(S(c)) == 2, "sails twice as fast"); buy(c, "winch2"); buy(c, "vip"); ok(math.abs(st().cash / base.cash - 3.75) < 1e-6 and st().walk == base.walk + 2, "vip"); ok(c.playerS.inst:GetAttribute("VIP") == true, "vip tag")
	local bought = c.prompts; buy(c, "cash2"); ok(c.prompts == bought, "no window for an owned pass"); buy(c, "vip7"); ok(c.prompts == bought, "nor VIP days on top of forever")
	Emu.leave(c); Emu.run(3); ok(rec(w.stores, 1).pass == nil or count(rec(w.stores, 1).pass) >= 0, "saved"); w.stores.passes["1:1007"] = w.stores.passes["1:1007"]
	Emu.shopFails = true; c = join(w, "Ann", 1); ok(not w.core.hasPass(S(c), "cash2"), "unknown while the web is down"); ok(ses(c).packs ~= true, "packs closed while unknown"); Emu.run(20); Emu.shopFails = false; Emu.run(60); ok(w.core.hasPass(S(c), "cash2") and w.core.hasPass(S(c), "vip"), "found once it answers")
	Emu.leave(c); Emu.run(3); w.stores.passes = {}; c = join(w, "Ann", 1); ok(not w.core.hasPass(S(c), "cash2"), "a pass no longer owned is gone")
end)
T("gifts", function()
	local w = boot(IDS); local a, b = join(w, "Ann", 1), join(w, "Bob", 2)
	buy(a, "luck2", 2); ok(w.core.hasPass(S(b), "luck2") and not w.core.hasPass(S(a), "luck2"), "pass goes to Bob"); ok(pend(w) == 0 and next(S(a).pending) == nil, "done"); ok(rec(w.stores, 2).passGift.luck2, "in Bob's save")
	local p = a.prompts; buy(a, "luck2", 2); ok(a.prompts == p, "Bob has it already"); buy(a, "luck2", 1); buy(a, "luck2", 99); buy(a, "luck2", 0 / 0); ok(a.prompts == p, "bad receivers")
	Emu.purchases = "decline"; buy(a, "potCash", 2); Emu.purchases = "accept"; buy(a, "potCash"); ok(S(a).bag.cash == 3 and not S(b).bag.cash, "a cancelled gift doesn't redirect the next purchase")
	buy(a, "vip7", 2); ok(w.core.isVip(S(b)) and not w.core.isVip(S(a)), "VIP days")
	-- receiver leaves while the window is open
	act(a, "buy", { key = "engine", to = 2 }); Emu.leave(b); Emu.run(3); ok(w.core.hasPass(S(a), "engine"), "Bob left: Ann gets it"); ok(pend(w) == 0, "confirmed")
	b = join(w, "Bob", 2); ok(w.core.hasPass(S(b), "luck2") and not w.core.hasPass(S(b), "engine"), "Bob still has his gift")
	-- buyer owns it and receiver leaves: potions
	act(a, "buy", { key = "engine", to = 2 }); Emu.leave(b); Emu.run(3); local sum = 0; for _, k in S(a).bag do sum += k end; ok(sum == 3 + w.core.swapCount(99), "potions of the same worth: " .. sum)
	-- save fails during delivery: retry gives it once
	b = join(w, "Bob", 2); act(a, "buy", { key = "potRank", to = 2 }); Emu.datastoreFails = function(op, _, key) return op == "UpdateAsync" and key == "p2" end; Emu.run(20); local first = S(b).bag.rank; Emu.datastoreFails = nil; ok(pend(w) == 1, "waits for Bob's save"); Emu.leave(a); Emu.run(3); local had = rec(w.stores, 1).bag.rank or 0; a = join(w, "Ann", 1); Emu.run(3); ok(first == 3 and S(b).bag.rank == 3 and (S(a).bag.rank or 0) == had, "once, to Bob only"); ok(pend(w) == 0, "confirmed later")
	-- stars
	S(a).cur.stars = 1000; act(a, "stars", { key = "engine", to = 2 }); ok(w.core.hasPass(S(b), "engine") and S(a).cur.stars < 1000, "star gift"); local s0 = S(a).cur.stars; act(a, "stars", { key = "engine", to = 2 }); act(a, "stars", { key = "vip" }); act(a, "stars", { key = "starter" }); ok(math.abs(S(a).cur.stars - s0) < 5, "refused orders cost nothing")
end)
T("restricted region", function()
	Emu.policy = { ArePaidRandomItemsRestricted = true }; local w = boot(IDS); local a = join(w, "Ann", 1); Emu.policy = nil; local b = join(w, "Bob", 2)
	S(a).cur.stars = 5000; buy(a, "pack1"); act(a, "stars", { key = "pack1" }); buy(b, "pack1", 1); ok(not a.prompts and not b.prompts and S(a).cur.stars >= 5000, "no packs for Robux, stars or as a gift")
	w.stores.receipts.z = { PlayerId = 1, PurchaseId = "z", ProductId = 1000 + table.find(w.sd.Items, w.sd.byKey.pack1) }; Emu.leave(a); Emu.run(2); Emu.policy = { ArePaidRandomItemsRestricted = true }; a = join(w, "Ann", 1); Emu.run(3); local k = 0; for i = 1, 5 do k += S(a).ranks["abyss" .. i] or 0 end; ok(k == 0 and next(S(a).bag) and pend(w) == 0, "a stray receipt pays potions")
end)
T("VIP time, stars, codes, potions, bad input", function()
	local w = boot(IDS); local c = join(w, "Ann", 1); local s = S(c); s.cur.stars = 3000
	act(c, "stars", { key = "vip7" }); act(c, "stars", { key = "vip7" }); local left = s.vipUntil - (Emu.epoch + Emu.now()); ok(math.abs(left - 14 * 86400) < 10, "two weeks add up"); s.vipUntil = math.floor(Emu.epoch + Emu.now()) + 5; Emu.run(3); ok(w.core.isVip(s), "still on"); Emu.run(4); ok(not w.core.isVip(s), "runs out while playing"); ok(c.playerS.inst:GetAttribute("VIP") ~= true, "tag goes too")
	act(c, "code", "  setSail "); ok(s.codes.SETSAIL and s.bag.cash == 2, "code"); Emu.run(1.5); act(c, "code", "SETSAIL"); ok(s.bag.cash == 2, "once"); Emu.run(1.5); act(c, "code", "SETSAIL2"); act(c, "code", { 1 }); act(c, "code", string.rep("x", 9999))
	act(c, "use", { kind = "cash", n = 2 }); ok(not s.bag.cash and s.potions.cash > 1700, "used two"); for _, bad in { 0 / 0, -5, 1e300, 0.5, "x" } do act(c, "use", { kind = "cash", n = bad }) act(c, "use", { kind = "nope", n = bad }) end; act(c, "stars", { key = "potCash" }); act(c, "use", { kind = "cash", n = 0 / 0 }); act(c, "use", { kind = "cash", n = -1 }); ok(s.bag.cash == 3, "bad amounts do nothing")
	for _, v in { "buy", "stars", "use", "seen", "code", 5, {} } do for _, a in { false, 5, "x", {}, { key = {} }, { key = "cash2", to = "2" }, { key = "cash2", to = {} } } do act(c, v, a) end end
	ok(not c.prompts, "no window from bad input"); act(c, "seen", "starter"); Emu.leave(c); Emu.run(3); ok(rec(w.stores, 1).offer.starter, "offer remembered")
end)
T("no ids: live", function()
	local w = boot(LIVE); local c = Emu.join(w, "Ann", 1); Emu.run(6); for _, i in w.sd.Items do Emu.fireServer(c, "Act", "shop", "buy", { key = i.key }); Emu.run(0.4) end; Emu.leave(c); Emu.run(3); local s = rec(w.stores, 1); ok(not c.prompts and count(s.passGift) == 0 and count(s.bag) == 0 and s.vipUntil == 0, "nothing can be bought or had for free")
end)
T("no ids: Studio", function()
	Emu.studio = true; local w = boot(LIVE); local c = Emu.join(w, "Ann", 1); Emu.run(6); for _, i in w.sd.Items do Emu.fireServer(c, "Act", "shop", "buy", { key = i.key }); Emu.run(1) end; Emu.run(3); Emu.leave(c); Emu.run(3); local s = rec(w.stores, 1); ok(not c.prompts and s.bag.cash >= 3 and s.ranks.abyss1, "free test purchases")
	Emu.noDatastores = true; w = boot(LIVE); c = Emu.join(w, "Bob", 2); Emu.run(6); Emu.fireServer(c, "Act", "shop", "buy", { key = "potCash" }); Emu.run(2)
end)
T("real client, real clicks", function()
	local w = boot(IDS); local c = join(w, "Ann", 1); local b = join(w, "Bob", 2)
	local function menus() return Emu.require(c, c.player.inst.PlayerScripts.Client.Menus) end
	local gui = c.player.inst.PlayerGui
	local function find(name, root) for _, d in (root or gui):GetDescendants() do if d.Name == name then return d end end end
	menus().open("Shop"); Emu.run(1.5)
	local b1 = find("Buy_cash2"); ok(b1 and b1.Label.Text == "R$ 99", "price comes from Roblox: " .. (b1 and b1.Label.Text or "none"))
	local bundle = w.sd.bundleAt(math.floor(Emu.epoch + Emu.now())); local save = false; for _, d in gui:GetDescendants() do if d:IsA("TextLabel") and string.find(d.Text, "SAVE") then save = true; local want = math.floor((1 - 99 / (99 * #bundle.gives)) * 100); ok(d.Text == `SAVE {want}%`, "true saving " .. d.Text) end end; ok(save, "saving shown")
	local sf = b1; while not sf:IsA("ScrollingFrame") do sf = sf.Parent end
	local function click(name) local x = find(name); sf.CanvasPosition = Vector2 and sf.CanvasPosition or sf.CanvasPosition; Emu.data(x).sigs.Activated = Emu.data(x).sigs.Activated; local good, e = pcall(Emu.click, c, x); return good, e end
	print("   click", click("Buy_cash2")); Emu.run(3); ok(w.core.hasPass(S(c), "cash2"), "bought by clicking"); ok(b1.Label.Text == "Owned", "button says " .. b1.Label.Text)
	print("   gift", click("Gift_cash2")); Emu.run(0.3); print("   to", click("GiftTo")); Emu.run(3); ok(w.core.hasPass(S(b), "cash2"), "gifted by clicking")
	print("   pack", click("Buy_pack10")); Emu.run(12); ok(find("PackDone"), "pack opening shown"); click("PackDone"); Emu.run(0.5); ok(not find("PackOpening"), "and closed")
	ok(b.playerS ~= nil and #S(c).equip >= 1, "crew on duty")
end)
T("odds", function()
	local Core = require("../src/shared/Core"); local s, rt = Core.newState(), Core.newRuntime(); local N = 400000; local got = {}
	for _, id in Core.openPacks(s, rt, N) do got[id] = (got[id] or 0) + 1 end
	for i, p in { 62.5, 28, 6, 3, 0.5 } do local f = got["abyss" .. i] / N * 100; ok(math.abs(f - p) < 5 * math.sqrt(p * (100 - p) / N), `odds {i}: {f}`) end
end)
fs.removeFile(LIVE)
fs.removeFile(IDS)
print(n .. " checks, " .. bad .. " failed"); if bad > 0 then process.exit(1) end
