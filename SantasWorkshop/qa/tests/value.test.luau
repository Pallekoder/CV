--!strict
-- Plain-Luau tests for Shared/Value.luau and the generated Shared/Config/Catalog.luau (owner: economy).
-- Run: bash tools/test.sh. The golden payouts below are also asserted by qa/sim/model.py (selftest()),
-- so the Python sim and the game pay the same.

local Value = require("../../src/ReplicatedStorage/Shared/Value")
local Catalog = require("../../src/ReplicatedStorage/Shared/Config/Catalog")

local passed, failed = 0, 0

local function check(name: string, cond: boolean, detail: string?)
	if cond then
		passed += 1
	else
		failed += 1
		print("FAIL " .. name .. (if detail then ": " .. detail else ""))
	end
end

local function eq(name: string, got: any, want: any)
	check(name, got == want, `got {tostring(got)}, want {tostring(want)}`)
end

local function near(name: string, got: number, want: number)
	check(name, math.abs(got - want) < 1e-9, `got {got}, want {want}`)
end

-- Catalog shape -------------------------------------------------------------------------------

local TOYS = { "ToyTrain", "TeddyBear", "RockingHorse", "ToyRobot", "ToyPlane", "JackInTheBox" }
local TOY_VALUES = { 5, 8, 12, 18, 26, 38 }
eq("toy count", #Catalog.Toys, #TOYS)
for i, id in TOYS do
	local toy = Catalog.Toys[i]
	eq("toy order " .. i, toy and toy.id, id)
	eq("toy value " .. id, toy and toy.value, TOY_VALUES[i])
	eq("toy model " .. id, toy and toy.model, id)
end

local GAMEPLAY = {
	"Belt1", "Dropper", "Checker", "Repairer", "Magic", "Belt2", "HireTurner", "SortRoom",
	"HireWrapper", "LoadRoom", "HireSorter", "BayGreen", "BayBlue", "BayGold", "HireLoader",
}
local KINDS = { machine = true, belt = true, attachment = true, decor = true, hire = true, bay = true, room = true }
local byId: { [string]: any } = {}
for _, pad in Catalog.Pads do
	check("unique pad id " .. pad.id, byId[pad.id] == nil)
	byId[pad.id] = pad
	check("pad price >= 0 " .. pad.id, pad.price >= 0)
	check("pad dept " .. pad.id, pad.dept >= 1 and pad.dept <= 4)
	check("pad kind " .. pad.id, KINDS[pad.kind] == true, pad.kind)
	check("pad order " .. pad.id, type(pad.order) == "number")
end
for _, id in GAMEPLAY do
	check("gameplay pad present " .. id, byId[id] ~= nil)
	check("gameplay pad not decor " .. id, byId[id] == nil or byId[id].kind ~= "decor")
end
eq("free belt", byId.Belt1.price, 0)
eq("free dropper", byId.Dropper.price, 0)

local decorPerDept = { 0, 0, 0, 0 }
for _, pad in Catalog.Pads do
	if pad.kind == "decor" then
		decorPerDept[pad.dept] += 1
		check("decor id prefix " .. pad.id, string.sub(pad.id, 1, 3) == `D{pad.dept}_`)
	end
	local req = pad.requires
	local ownedList: { string } = req.owned or {}
	local levelReq: { [string]: number } = req.levels or {}
	for _, other in ownedList do
		check(`{pad.id} requires known pad {other}`, byId[other] ~= nil)
		if pad.kind ~= "decor" and byId[other] then
			check(`gameplay {pad.id} never requires decor {other}`, byId[other].kind ~= "decor")
		end
	end
	for machine, n in levelReq do
		local list = Catalog.Upgrades[machine]
		check(`{pad.id} level machine {machine}`, list ~= nil)
		check(`{pad.id} level reachable`, list ~= nil and n <= #list)
	end
end
eq("D1 decor count", decorPerDept[1], 7)
eq("D2 decor count", decorPerDept[2], 7)
eq("D3 decor count", decorPerDept[3], 6)
eq("D4 decor count", decorPerDept[4], 8)
-- ids Layout.Pads uses (systems placed them first)
for _, id in { "D2_Racks", "D2_Ribbon", "D3_TagBoard", "D4_Hay", "D4_Harness", "D4_Tree" } do
	check("decor id " .. id, byId[id] ~= nil)
end

-- the gating rules from GAME_DESIGN 3.x
eq("Checker needs Dropper Lv2", byId.Checker.requires.levels and byId.Checker.requires.levels.Dropper, 2)
eq("Repairer needs Dropper Lv3", byId.Repairer.requires.levels and byId.Repairer.requires.levels.Dropper, 3)
eq("Magic needs Dropper Lv4", byId.Magic.requires.levels and byId.Magic.requires.levels.Dropper, 4)
eq("HireTurner after 5 wraps", byId.HireTurner.requires.counters and byId.HireTurner.requires.counters.wrapsByHand, 5)
eq("HireWrapper after 5 sorts", byId.HireWrapper.requires.counters and byId.HireWrapper.requires.counters.sortsByHand, 5)
eq("HireSorter after 5 loads", byId.HireSorter.requires.counters and byId.HireSorter.requires.counters.loadsByHand, 5)
eq("HireLoader after 20 loads", byId.HireLoader.requires.counters and byId.HireLoader.requires.counters.loadsByHand, 20)
eq("BayBlue needs Blue Chute", byId.BayBlue.requires.levels and byId.BayBlue.requires.levels.Sorter, 1)
eq("BayGold needs Gold Chute", byId.BayGold.requires.levels and byId.BayGold.requires.levels.Sorter, 2)

-- every pad is reachable with unlimited money, all upgrades and all counters
do
	local owned: { [string]: boolean } = {}
	local levels: { [string]: number } = { Dropper = 0, WrapBelt = 0, Sorter = 0, Loader = 0 }
	local counters = { toysTurned = 1e9, wrapsByHand = 1e9, sortsByHand = 1e9, loadsByHand = 1e9, giftsMade = 1e9 }
	local machinePad: { [string]: string } = { Dropper = "Dropper", WrapBelt = "Belt2", Sorter = "SortRoom", Loader = "LoadRoom" }
	for _ = 1, 50 do
		for _, pad in Value.visiblePads({ owned = owned, levels = levels, counters = counters }) do
			owned[pad.id] = true
		end
		for machine, padId in machinePad do
			if owned[padId] then
				levels[machine] = #Catalog.Upgrades[machine]
			end
		end
	end
	for _, pad in Catalog.Pads do
		check("reachable " .. pad.id, owned[pad.id] == true)
	end
end

-- upgrades
local D = Catalog.Upgrades.Dropper
eq("dropper base + 10 upgrades", #D, 11)
eq("dropper base free", D[1].price, 0)
eq("dropper base toy", D[1].addToy, "ToyTrain")
for i = 2, #D do
	if i % 2 == 0 then
		check("dropper Lv" .. i .. " is speed", D[i].interval ~= nil and D[i].addToy == nil)
	else
		check("dropper Lv" .. i .. " is a new toy", D[i].addToy ~= nil and D[i].interval == nil)
	end
end
eq("WrapBelt upgrades", #Catalog.Upgrades.WrapBelt, 4)
eq("Sorter upgrades", #Catalog.Upgrades.Sorter, 3)
eq("Sorter 1 is Blue Chute", Catalog.Upgrades.Sorter[1].chute, "Blue")
eq("Sorter 2 is Gold Chute", Catalog.Upgrades.Sorter[2].chute, "Gold")
eq("Blue Chute builds ChuteBlue", Catalog.Upgrades.Sorter[1].unlock, "ChuteBlue")
eq("Gold Chute builds ChuteGold", Catalog.Upgrades.Sorter[2].unlock, "ChuteGold")
eq("Loader upgrades", #Catalog.Upgrades.Loader, 2)
eq("Loader 1 is Toss Two", Catalog.Upgrades.Loader[1].perTap, 2)
eq("Toss Two also adds value", Catalog.Upgrades.Loader[1].mult, 1.15)
eq("Sorter 3 is a value upgrade", Catalog.Upgrades.Sorter[3].mult, 1.2)
-- every non-chute upgrade outside the Dropper adds value (speed alone never moved the sim's ending)
for _, machine in { "WrapBelt", "Sorter", "Loader" } do
	for i, up in Catalog.Upgrades[machine] do
		check(`{machine} {i} has value or a chute`, (up.mult ~= nil and up.mult > 1) or up.chute ~= nil)
	end
end
for machine, list in Catalog.Upgrades do
	for i = 2, #list do
		check(`{machine} prices rise at {i}`, list[i].price > list[i - 1].price)
	end
	for i, up in list do
		check(`{machine} {i} has name/desc`, #up.name > 0 and #up.desc > 0)
	end
end

-- rates / mult
eq("Mult.damagedUnchecked", Catalog.Mult.damagedUnchecked, 0.25)
eq("Mult.damagedFlagged", Catalog.Mult.damagedFlagged, 0.5)
eq("Mult.magic", Catalog.Mult.magic, 1.5)
eq("Mult.wrap", Catalog.Mult.wrap, 2)
eq("Mult.sort", Catalog.Mult.sort, 1.5)
eq("Mult.load", Catalog.Mult.load, 1.5)
check("damageChance in (0,1)", Catalog.Rates.damageChance > 0 and Catalog.Rates.damageChance < 1)
check("sleighCapacity > 0", Catalog.Rates.sleighCapacity > 0)
do
	local sum = 0
	for _, f in Catalog.Rates.facing do
		sum += f.chance
	end
	near("facing chances sum to 1", sum, 1)
end

-- Value: payout golden vectors (same numbers in qa/sim/model.py selftest) ----------------------

local S0 = {}
local W2 = { levels = { WrapBelt = 2 } }
local MAX = { levels = { WrapBelt = 4, Sorter = 3, Loader = 2 } }

eq("toyBase train", Value.toyBase("ToyTrain"), 5)
eq("toyBase jack", Value.toyBase("JackInTheBox"), 38)
eq("toyBase unknown", Value.toyBase("Nope"), 0)
eq("toyBase nil", Value.toyBase(nil), 0)

eq("train belt1End", Value.payout({ toy = "ToyTrain" }, "belt1End", S0), 5)
eq("train damaged unchecked", Value.payout({ toy = "ToyTrain", damaged = true }, "belt1End", S0), 1)
eq("train damaged flagged", Value.payout({ toy = "ToyTrain", damaged = true, flagged = true }, "belt1End", S0), 3)
eq("train repaired flag", Value.payout({ toy = "ToyTrain", damaged = true, flagged = true, repaired = true }, "belt1End", S0), 5)
eq("train repaired by clearing damaged", Value.payout({ toy = "ToyTrain", damaged = false, flagged = true }, "belt1End", S0), 5)
eq("train magic", Value.payout({ toy = "ToyTrain", magic = true }, "belt1End", S0), 8)
eq("teddy damaged unchecked magic", Value.payout({ toy = "TeddyBear", damaged = true, magic = true }, "belt1End", S0), 3)

local jack = { toy = "JackInTheBox", magic = true, wrapped = true }
eq("jack wrapped belt2End", Value.payout(jack, "belt2End", S0), 114)
eq("jack wrapped belt2End bow machine + gold ribbon", Value.payout(jack, "belt2End", W2), 164)
eq("jack wrapped belt2End max", Value.payout(jack, "belt2End", MAX), 236)
eq("jack sortBin max (shiny tags)", Value.payout(jack, "sortBin", MAX), 424)
eq("jack loaded no sorter/loader ups", Value.payout(jack, "loaded", { levels = { WrapBelt = 4 } }), 530)
eq("jack loaded max", Value.payout(jack, "loaded", MAX), 914)
eq("unwrapped toy at belt2End has no wrap bonus", Value.payout({ toy = "ToyTrain" }, "belt2End", S0), 5)
eq("unknown toy pays 0", Value.payout({ toy = "Nope", wrapped = true }, "loaded", MAX), 0)
eq("nil state ok", Value.payout({ toy = "ToyRobot", wrapped = true }, "sortBin", nil), 54)
near("raw is unrounded", Value.raw({ toy = "ToyTrain", damaged = true }, "belt1End", S0), 1.25)
near("wrapMult max", Value.wrapMult(MAX), 2 * 1.15 * 1.25 * 1.15 * 1.25)
near("sortMult start", Value.sortMult(S0), 1.5)
near("sortMult max", Value.sortMult(MAX), 1.8)
near("loadMult max", Value.loadMult(MAX), 1.5 * 1.15 * 1.25)

-- Value: machines ------------------------------------------------------------------------------

eq("interval Lv0 clamps to base", Value.dropperInterval(0), 3)
eq("interval Lv1", Value.dropperInterval(1), 3)
eq("interval Lv2", Value.dropperInterval(2), 2.6)
eq("interval Lv3 keeps 2.6", Value.dropperInterval(3), 2.6)
eq("interval Lv11", Value.dropperInterval(11), 1.6)
eq("interval Lv99 clamps", Value.dropperInterval(99), 1.6)
eq("toys Lv1", #Value.unlockedToys(1), 1)
eq("toys Lv3", #Value.unlockedToys(3), 2)
eq("toys Lv11", #Value.unlockedToys(11), 6)
eq("toys Lv11 last", Value.unlockedToys(11)[6], "JackInTheBox")
eq("pickToy Lv1", Value.pickToy(1, 0.99), "ToyTrain")
eq("pickToy Lv3 low", Value.pickToy(3, 0), "ToyTrain")
eq("pickToy Lv3 mid", Value.pickToy(3, 0.34), "TeddyBear")
eq("pickToy Lv11 top", Value.pickToy(11, 0.999), "JackInTheBox")
do -- newer toys are likelier: Teddy (weight 2) about twice as often as Train (weight 1)
	local n = { ToyTrain = 0, TeddyBear = 0 }
	for i = 0, 2999 do
		local id = Value.pickToy(3, i / 3000)
		n[id] += 1
	end
	eq("pickToy weights train", n.ToyTrain, 1000)
	eq("pickToy weights teddy", n.TeddyBear, 2000)
end
eq("facing 0", Value.pickFacing(0), 90)
eq("facing 0.5", Value.pickFacing(0.5), 270)
eq("facing 0.95", Value.pickFacing(0.95), 180)

eq("chutes start", table.concat(Value.chutes(S0), ","), "Red,Green")
eq("chutes Sorter 1", table.concat(Value.chutes({ levels = { Sorter = 1 } }), ","), "Red,Green,Blue")
eq("chutes max", table.concat(Value.chutes(MAX), ","), "Red,Green,Blue,Gold")
eq("chutes does not mutate Catalog", #Catalog.Rates.startChutes, 2)
eq("perTap start", Value.perTap(S0), 1)
eq("perTap Toss Two", Value.perTap({ levels = { Loader = 1 } }), 2)
near("elf turner", Value.elfSeconds("Turn", MAX), 1)
near("elf wrapper base", Value.elfSeconds("Wrap", S0), 1.6)
near("elf wrapper Lv3", Value.elfSeconds("Wrap", { levels = { WrapBelt = 3 } }), 1.6 * 0.85 * 0.7)
near("elf sorter max", Value.elfSeconds("Sort", MAX), 0.9)
near("elf loader", Value.elfSeconds("Load", MAX), 0.8)
near("wrap min seconds Lv1", Value.wrapMinSeconds({ levels = { WrapBelt = 1 } }), 1.2 * 0.85)
eq("belt1 speed", Value.beltSpeed("Belt1", MAX), 10)
eq("belt2 speed base", Value.beltSpeed("Belt2", S0), 8)
eq("belt2 speed: no upgrade sets beltSpeed now", Value.beltSpeed("Belt2", MAX), 8)

-- Value: pads ----------------------------------------------------------------------------------

do
	local visible = Value.visiblePads(S0)
	eq("only Belt1 at start", #visible, 1)
	eq("start pad", visible[1] and visible[1].id, "Belt1")
end
check("Checker shows at Dropper Lv2", Value.requiresMet(byId.Checker, { owned = { Dropper = true }, levels = { Dropper = 2 } }))
check("Checker hidden at Dropper Lv1", not Value.requiresMet(byId.Checker, { owned = { Dropper = true }, levels = { Dropper = 1 } }))
check("HireTurner hidden at 4 wraps", not Value.requiresMet(byId.HireTurner, { owned = { Belt2 = true }, counters = { wrapsByHand = 4 } }))
check("HireTurner shows at 5 wraps", Value.requiresMet(byId.HireTurner, { owned = { Belt2 = true }, counters = { wrapsByHand = 5 } }))
eq("pad lookup", Value.pad("BayGold") and (Value.pad("BayGold") :: any).kind, "bay")
eq("bay pad red", Value.bayPad("Red"), "LoadRoom")
eq("bay pad gold", Value.bayPad("Gold"), "BayGold")
eq("bay pad unknown", Value.bayPad("Pink"), nil)

do
	local up, lvl = Value.nextUpgrade("Dropper", { levels = { Dropper = 1 } })
	eq("next dropper level", lvl, 2)
	eq("next dropper upgrade", up and up.interval, 2.6)
	local up0, lvl0 = Value.nextUpgrade("Dropper", S0)
	eq("next dropper when unset", lvl0, 2)
	check("next dropper when unset is Lv2", up0 ~= nil and up0.interval == 2.6)
	local w, wl = Value.nextUpgrade("WrapBelt", S0)
	eq("next wrap level", wl, 1)
	eq("next wrap name", w and w.name, "Bow Machine")
	local none = Value.nextUpgrade("Loader", MAX)
	eq("loader maxed", none, nil)
end

do
	local cap = Catalog.Rates.sleighCapacity
	local allOwned = { owned = { LoadRoom = true, BayGreen = true, BayBlue = true, BayGold = true } }
	check("ending when all full", Value.allSleighsFull(allOwned, { Red = cap, Green = cap, Blue = cap, Gold = cap }))
	check("no ending with one short", not Value.allSleighsFull(allOwned, { Red = cap, Green = cap, Blue = cap, Gold = cap - 1 }))
	check(
		"no ending without Gold bay",
		not Value.allSleighsFull({ owned = { LoadRoom = true, BayGreen = true, BayBlue = true } }, { Red = cap, Green = cap, Blue = cap, Gold = cap })
	)
end

-- tag rule (adopted): owned chutes whose bay is not built or whose sleigh is not full
do
	local cap = Catalog.Rates.sleighCapacity
	local all4 = { levels = { Sorter = 2 }, owned = { LoadRoom = true } }
	eq("tags at start", table.concat(Value.tagColors(S0, nil), ","), "Red,Green")
	eq("tags: unbuilt bays still get tags", table.concat(Value.tagColors(all4, { Red = 0 }), ","), "Red,Green,Blue,Gold")
	eq("tags skip a full built bay", table.concat(Value.tagColors(all4, { Red = cap }), ","), "Green,Blue,Gold")
	local built = { levels = { Sorter = 3 }, owned = { LoadRoom = true, BayGreen = true, BayBlue = true, BayGold = true } }
	eq("tags: only the last open sleigh", table.concat(Value.tagColors(built, { Red = cap, Green = cap, Blue = cap, Gold = 5 }), ","), "Gold")
	eq("tags: all full falls back to all", #Value.tagColors(built, { Red = cap, Green = cap, Blue = cap, Gold = cap }), 4)
	eq("pickTag low", Value.pickTag(all4, { Red = cap }, 0), "Green")
	eq("pickTag high", Value.pickTag(all4, { Red = cap }, 0.999), "Gold")
end

print(`value.test: {passed} passed, {failed} failed`)
if failed > 0 then
	error(`{failed} value tests failed`)
end
