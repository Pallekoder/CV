--!strict
-- Plain-Luau tests for Shared/Format (run: bash tools/test.sh). Owner: ui.
local Format = require("../../src/ReplicatedStorage/Shared/Format")

local failures = 0
local count = 0

local function eq(got: any, want: any, label: string)
	count += 1
	if got ~= want then
		failures += 1
		print(string.format("FAIL %s: got %q, want %q", label, tostring(got), tostring(want)))
	end
end

-- short / money (rounds down)
eq(Format.money(0), "$0", "money 0")
eq(Format.money(5), "$5", "money 5")
eq(Format.money(7.9), "$7", "money floors fractions")
eq(Format.money(999), "$999", "money 999")
eq(Format.money(999.99), "$999", "money 999.99 stays under 1K")
eq(Format.money(1000), "$1K", "money 1000")
eq(Format.money(1200), "$1.2K", "money 1200 (float-safe)")
eq(Format.money(1250), "$1.25K", "money 1250")
eq(Format.money(1259), "$1.25K", "money 1259 floors")
eq(Format.money(12500), "$12.5K", "money 12500")
eq(Format.money(12549), "$12.5K", "money 12549")
eq(Format.money(125000), "$125K", "money 125000")
eq(Format.money(999999), "$999K", "money 999999 floors, no 1000K")
eq(Format.money(1000000), "$1M", "money 1M")
eq(Format.money(3400000), "$3.4M", "money 3.4M")
eq(Format.money(1234567890), "$1.23B", "money 1.23B")
eq(Format.money(2e12), "$2T", "money 2T")
eq(Format.money(-1500), "-$1.5K", "money negative")
eq(Format.money(0 / 0), "$0", "money NaN")
eq(Format.money(math.huge), "$MAX", "money inf")
eq(Format.money(1e30), "$1.00e30", "money absurd")

-- price (rounds up, 0 is FREE)
eq(Format.price(0), "FREE", "price 0")
eq(Format.price(-3), "FREE", "price negative")
eq(Format.price(25), "$25", "price 25")
eq(Format.price(24.2), "$25", "price ceil fraction")
eq(Format.price(1201), "$1.21K", "price 1201 ceil")
eq(Format.price(1200), "$1.2K", "price 1200 exact")
eq(Format.price(999.5), "$1K", "price 999.5 rolls to 1K")
eq(Format.price(999001), "$1M", "price 999001 rolls to 1M")
eq(Format.price(3400000), "$3.4M", "price 3.4M")

-- the tycoon guarantee: if displayed money >= displayed price numerically, you can afford it
do
	local ok = true
	for _, p in { 1001, 1999, 12345, 99999, 123456, 999999, 1000001, 45678901 } do
		local have = p - 1
		local h, c = Format.money(have), Format.price(p)
		if h == c then
			ok = false
			print("FAIL ambiguity: have " .. have .. " shows " .. h .. ", price " .. p .. " shows " .. c)
		end
	end
	eq(ok, true, "money(p-1) never equals price(p)")
end

-- payout
eq(Format.payout(5), "+$5", "payout 5")
eq(Format.payout(7.5), "+$7.5", "payout 7.5 keeps a decimal")
eq(Format.payout(7.96), "+$8", "payout 7.96 rounds")
eq(Format.payout(150.4), "+$150", "payout 150.4")
eq(Format.payout(1250), "+$1.25K", "payout 1250")
eq(Format.payout(-4), "-$4", "payout negative")

-- comma
eq(Format.comma(0), "0", "comma 0")
eq(Format.comma(999), "999", "comma 999")
eq(Format.comma(1000), "1,000", "comma 1000")
eq(Format.comma(1234567), "1,234,567", "comma 1234567")
eq(Format.comma(123456), "123,456", "comma 123456")
eq(Format.comma(-98765), "-98,765", "comma negative")

-- time
eq(Format.time(0), "0s", "time 0")
eq(Format.time(45.9), "45s", "time 45.9")
eq(Format.time(185), "3m 05s", "time 185")
eq(Format.time(4320), "1h 12m", "time 4320")
eq(Format.time(-5), "0s", "time negative")

-- percent / level / plural
eq(Format.percent(0.57), "57%", "percent 0.57")
eq(Format.percent(0.999), "99%", "percent 0.999 not 100")
eq(Format.percent(1), "100%", "percent 1")
eq(Format.percent(2), "100%", "percent clamp")
eq(Format.level(3), "Lv 3", "level")
eq(Format.level(3, 11), "Lv 3/11", "level max")
eq(Format.plural(1, "gift"), "1 gift", "plural 1")
eq(Format.plural(4, "gift"), "4 gifts", "plural 4")
eq(Format.plural(2, "elf", "elves"), "2 elves", "plural irregular")

print(string.format("format.test: %d checks, %d failures", count, failures))
if failures > 0 then
	error("format tests failed")
end
