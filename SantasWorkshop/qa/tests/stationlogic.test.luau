-- Plain-Luau tests for Shared/StationLogic.luau (gameplay). Run: bash tools/test.sh
local L = require("../../src/ReplicatedStorage/Shared/StationLogic")

local fails = 0
local function check(cond: boolean, msg: string)
	if not cond then
		fails += 1
		print("FAIL: " .. msg)
	end
end
local function eq(a: any, b: any, msg: string)
	check(a == b, msg .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")")
end

-- turning --------------------------------------------------------------
do
	local f, d = L.turnStep(90)
	eq(f, 0, "90 -> 0")
	eq(d, -90, "90 turns -90")
	f, d = L.turnStep(270)
	eq(f, 0, "270 -> 0")
	eq(d, 90, "270 turns +90")
	f, d = L.turnStep(180)
	eq(f, 90, "180 -> 90")
	eq(d, -90, "180 turns -90")
	f, d = L.turnStep(0)
	eq(f, 0, "0 stays")
	eq(d, 0, "0 needs no turn")
	f, d = L.turnStep(-90)
	eq(f, 0, "-90 (=270) -> 0")
	eq(d, 90, "-90 turns +90")
	f = L.turnStep(450)
	eq(f, 0, "450 (=90) -> 0")
	f = L.turnStep(85)
	eq(f, 0, "85 snaps like 90")
	eq(L.tapsToFix(0), 0, "taps 0")
	eq(L.tapsToFix(90), 1, "taps 90")
	eq(L.tapsToFix(270), 1, "taps 270")
	eq(L.tapsToFix(180), 2, "taps 180")
end

-- wrapping -------------------------------------------------------------
do
	local s = L.wrapStart("i1", 100)
	local ok, fin, why = L.wrapStep(s, "i1", 2, 100.1, 1.2)
	check(not ok and why == "order", "step 2 before 1 is rejected")
	ok = L.wrapStep(s, "i2", 1, 100.1, 1.2)
	check(not ok, "other item rejected")
	ok, fin = L.wrapStep(s, "i1", 1, 100.3, 1.2)
	check(ok and fin == nil, "step 1 ok")
	ok = L.wrapStep(s, "i1", 1, 100.4, 1.2)
	check(not ok, "repeating step 1 rejected")
	ok = L.wrapStep(s, "i1", 2, 100.5, 1.2)
	check(ok, "step 2 ok")
	ok, fin = L.wrapStep(s, "i1", 3, 100.6, 1.2)
	check(ok, "step 3 ok")
	eq(fin, 101.2, "early finish deferred to start + min")
	ok = L.wrapStep(s, "i1", 4, 100.7, 1.2)
	check(not ok, "no step 4")

	local s2 = L.wrapStart("i3", 0)
	L.wrapStep(s2, "i3", 1, 0.5, 1.2)
	L.wrapStep(s2, "i3", 2, 1.0, 1.2)
	ok, fin = L.wrapStep(s2, "i3", 3, 2.0, 1.2)
	check(ok and fin == 2.0, "slow finish is immediate")

	local s3 = L.wrapStart("i4", 0)
	ok, fin, why = L.wrapStep(s3, "i4", 1, 50, 1.2)
	check(not ok and why == "timeout", "stale session times out")
	ok, fin, why = L.wrapStep(nil, "i4", 1, 0, 1.2)
	check(not ok and why == "nosession", "no session")
	ok = L.wrapStep(L.wrapStart("x", 0), "x", ("1" :: any), 0.1, 1)
	check(not ok, "non-number step rejected")
end

-- wrap looks -----------------------------------------------------------
do
	local seed = 7
	local function rand(): number
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed / 2147483648
	end
	local tags = {}
	for _ = 1, 400 do
		local w = L.pickWrap({ "Red", "Green" }, rand)
		tags[w.tag] = (tags[w.tag] or 0) + 1
		check(w.tag == "Red" or w.tag == "Green", "tag only from owned chutes")
		check(L.TagPal[w.tag] ~= w.paper, "paper never matches tag")
		check(w.ribbon ~= w.paper, "ribbon never matches paper")
		check(L.Pal[w.paper] ~= nil and (L.Pal[w.ribbon] ~= nil), "colours are in the palette")
		check(w.model == "GiftBox" or w.model == "GiftBoxTall" or w.model == "GiftBoxWide", "gift model")
	end
	check((tags.Red or 0) > 120 and (tags.Green or 0) > 120, "both tags appear")
	local w = L.pickWrap({ "Red", "Green", "Blue", "Gold" }, function()
		return 0.9999
	end)
	eq(w.tag, "Gold", "r near 1 picks the last colour")
	w = L.pickWrap({}, function()
		return 0
	end)
	eq(w.tag, "Red", "empty list falls back to Red/Green")
end

-- chutes ---------------------------------------------------------------
do
	-- shaped like Catalog.Upgrades.Sorter: chutes by field, then a value/capacity upgrade
	local ups = { { name = "Blue Chute", chute = "Blue" }, { name = "Gold Chute", chute = "Gold" }, { name = "Twin Hopper", mult = 1.25 } }
	eq(#L.chutesOwned(ups, 0), 2, "base chutes")
	eq(L.chutesOwned(ups, 1)[3], "Blue", "Blue chute at level 1")
	eq(#L.chutesOwned(ups, 3), 4, "four chutes at level 3")
	eq(#L.chutesOwned(nil, 5), 2, "nil upgrades")
	eq(L.chutesOwned({ { chute = "Gold" } }, 1)[3], "Gold", "explicit chute field")
	eq(L.chutesOwned({ { name = "Fancy", unlock = "ChuteBlue" } }, 1)[3], "Blue", "unlock field")
	eq(#L.chutesOwned({ { name = "Blue Skies" }, { name = "Gold Rush", mult = 2 } }, 2), 2, "names are not parsed")
	eq(#L.chutesOwned(ups, 99), 4, "level beyond list")
	eq(#L.chutesOwned(ups, 1, { "Red" }), 2, "custom starting chutes")
	eq(#L.chutesOwned({ { chute = "Red" } }, 1), 2, "duplicate chute ignored")
	eq(L.workFactor(ups, 3), 1, "a value upgrade does not change job time")
	eq(L.workFactor({ { name = "Twin Hopper" } }, 1), 1, "no number, no speed-up (names not parsed)")
	eq(L.workFactor({ { name = "Twin Hopper", work = 0.7 } }, 1), 0.7, "work field speeds up")
	eq(L.workFactor({ { elfFactor = 0.5 }, { elfFactor = 0.5 } }, 2), 0.25, "explicit factors multiply")
	local wrapUps = { { name = "Faster Belt", work = 0.85 }, { name = "Gold Ribbon", mult = 1.25 }, { name = "Bigger Paper Rolls", work = 0.7 } }
	check(math.abs(L.workFactor(wrapUps, 3) - 0.595) < 1e-9, "economy work fields multiply")
	eq(L.workFactor(wrapUps, 1), 0.85, "level counts only bought upgrades")
	local loader = { { name = "Toss Two", perTap = 2 }, { name = "Jingle Bells", mult = 1.25 } }
	eq(L.perTap(loader, 0), 1, "one gift per tap at first")
	eq(L.perTap(loader, 2), 2, "Toss Two loads two")
	eq(L.perTap({ { name = "Toss Two", mult = 1.5 } }, 1), 1, "a value-only Toss Two keeps one per tap")
end

-- tag colours ----------------------------------------------------------
do
	local chutes = { "Red", "Green", "Blue" }
	local function has(list, c)
		for _, x in list do
			if x == c then
				return true
			end
		end
		return false
	end
	-- nothing built: every owned chute is allowed (gifts sell at the bin until a bay exists)
	eq(#L.tagColors(chutes, {}, {}, 30), 3, "no bays built: all chutes")
	-- Red bay built and full: Red excluded; Blue chute without a bay stays allowed
	local owned = { LoadRoom = true, BayGreen = true }
	local t = L.tagColors(chutes, owned, { Red = 30, Green = 4 }, 30)
	check(not has(t, "Red"), "full Red sleigh excluded")
	check(has(t, "Green") and has(t, "Blue"), "not-full and not-built bays allowed")
	eq(#t, 2, "two colours left")
	-- a full sleigh whose bay is not owned (stale fill) does not exclude the colour
	check(has(L.tagColors(chutes, { BayGreen = true }, { Red = 30 }, 30), "Red"), "unbuilt bay never excluded")
	-- everything full: fall back to all chutes
	eq(#L.tagColors({ "Red", "Green" }, owned, { Red = 30, Green = 31 }, 30), 2, "all full: fallback to all")
	-- nil maps are fine
	eq(#L.tagColors(chutes, nil, nil, 30), 3, "nil owned/fills")
	-- custom pad map
	eq(#L.tagColors({ "Red", "Green" }, { P = true }, { Red = 30 }, 30, { Red = "P" }), 1, "custom bay pads")
	-- tags drawn by pickWrap from the filtered list never hit a full bay
	for _ = 1, 200 do
		local look = L.pickWrap(t, math.random)
		check(look.tag ~= "Red", "pickWrap never tags a full bay")
	end
end

-- sleighs --------------------------------------------------------------
do
	eq(L.sackStage(0, 30), 1, "empty -> stage 1")
	eq(L.sackStage(1, 30), 1, "1 -> 1")
	eq(L.sackStage(6, 30), 1, "6 -> 1")
	eq(L.sackStage(7, 30), 2, "7 -> 2")
	eq(L.sackStage(15, 30), 3, "15 -> 3")
	eq(L.sackStage(29, 30), 5, "29 -> 5")
	eq(L.sackStage(30, 30), 5, "full -> 5")
	eq(L.sackStage(99, 30), 5, "overfull clamps")
	eq(L.sackStage(3, 0), 5, "zero capacity")
	eq(L.fillPercent(0, 30), 0, "0%")
	eq(L.fillPercent(10, 30), 33, "33%")
	eq(L.fillPercent(30, 30), 100, "100%")
	eq(L.fillPercent(29, 30), 96, "96%")
	check(L.isFull(30, 30) and not L.isFull(29, 30) and not L.isFull(nil, 30), "isFull")
	local owned = { LoadRoom = true, BayGreen = true, BayBlue = true, BayGold = true }
	local fills = { Red = 30, Green = 30, Blue = 30, Gold = 30 }
	check(L.isComplete(owned, fills, 30), "complete")
	fills.Gold = 29
	check(not L.isComplete(owned, fills, 30), "one sleigh short")
	fills.Gold = 30
	owned.BayGold = nil
	check(not L.isComplete(owned, fills, 30), "bay missing")
end

-- piles ----------------------------------------------------------------
do
	local seen = {}
	for i = 1, L.PileSlots do
		local x, y, z = L.pileSlot(i)
		local key = string.format("%.1f,%.1f,%.1f", x, y, z)
		check(seen[key] == nil, "pile slot " .. i .. " is unique")
		seen[key] = true
		check(math.abs(x) <= 3 and math.abs(z) <= 2 and y >= 0 and y <= 6.1, "pile slot " .. i .. " on the platform")
	end
	local _, y1 = L.pileSlot(1)
	local _, y7 = L.pileSlot(7)
	check(y7 > y1, "second layer sits higher")
	check(L.PileSlots >= L.PileMax, "enough slots for a full pile")
end

-- rate limit -----------------------------------------------------------
do
	local b = L.bucket(5, 3, 0)
	check(L.take(b, 0) and L.take(b, 0) and L.take(b, 0), "burst of 3")
	check(not L.take(b, 0), "4th in the same instant refused")
	check(L.take(b, 0.25), "refills at 5/s")
	check(not L.take(b, 0.26), "not yet again")
	local n = 0
	for i = 1, 100 do
		if L.take(b, 10 + i * 0.01) then
			n += 1
		end
	end
	check(n <= 3 + 6, "rate is capped over one second (got " .. n .. ")")
end

-- takeoff ------------------------------------------------------------
do
	local total, runway = 360, 60
	eq(L.flightS(0, total, runway), 0, "starts in place")
	local tr = L.Takeoff.trot
	check(math.abs(L.flightS(runway / tr, total, runway) - runway) < 1e-6, "trots the runway")
	check(math.abs(L.flightS(runway / tr + L.Takeoff.climb, total, runway) - total) < 1e-6, "reaches the end on time")
	local last, maxStep, lastStep = 0, 0, nil :: number?
	local dt = 0.05
	local smooth = true
	for i = 1, 600 do
		local s = L.flightS(i * dt, total, runway)
		local step = s - last
		check(step > 0, "always moves on")
		if lastStep and step < (lastStep :: number) - 1e-9 then
			smooth = false
		end
		if lastStep and step - (lastStep :: number) > 0.05 then
			smooth = false -- a speed jump
		end
		lastStep = step
		maxStep = math.max(maxStep, step)
		last = s
	end
	check(smooth, "speed never drops and never jumps")
	check(L.flightS(100, total, runway) > total, "keeps going past the end")
	-- a short path is just trotted (no deceleration)
	check(math.abs(L.flightS(2, 20, 10) - 2 * tr) < 1e-6, "short path at trot speed")
	local d0 = L.flightDuration(total, runway, 0)
	local d26 = L.flightDuration(total, runway, 26)
	check(d26 > d0 and d0 > 0 and d26 < 30, "trailing members finish later")
end

-- mapping tables -------------------------------------------------------
do
	for _, j in L.Jobs do
		check(L.ElfRateKey[j] ~= nil, "rate key for " .. j)
		check(L.TunicPal[j] ~= nil and L.Pal[L.TunicPal[j]] ~= nil, "tunic colour for " .. j)
		check(L.TunicPal[j] ~= "TRED", "tunic contrasts with the red hat for " .. j)
	end
	for pad, job in L.HireJob do
		check(L.ElfRateKey[job] ~= nil, pad .. " maps to a job")
	end
	for _, c in L.Colors do
		check(L.BayPad[c] ~= nil and L.Pal[L.TagPal[c]] ~= nil, "colour " .. c)
	end
end

if fails > 0 then
	error(fails .. " stationlogic checks failed")
end
print("stationlogic: all checks passed")
