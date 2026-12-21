--!strict
-- Format: pure number/text formatting for the UI (no Roblox API, unit-tested in plain Luau).
-- Owner: ui. Tests: qa/tests/format.test.luau
--
-- Money is shown with 3 significant digits and a suffix: 5, 999, 1.2K, 12.5K, 125K, 1.25M.
-- Rounding direction matters for a tycoon:
--   money (what you HAVE)  rounds DOWN, so the counter never overstates your cash;
--   price (what it COSTS)  rounds UP,   so "you have 1.2K, it costs 1.2K" can never be a lie.

local Format = {}

export type Mode = "floor" | "ceil" | "round"

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi" }

local function isBad(n: number): boolean
	return n ~= n -- NaN
end

local function roundBy(x: number, mode: Mode): number
	-- the small epsilon absorbs float noise from the divisions (1200 / 10 must be 120, not 119.9999)
	if mode == "floor" then
		return math.floor(x + 1e-7)
	elseif mode == "ceil" then
		return math.ceil(x - 1e-7)
	else
		return math.floor(x + 0.5)
	end
end

local function trimZeros(s: string): string
	if string.find(s, "%.") then
		s = string.gsub(s, "0+$", "")
		s = string.gsub(s, "%.$", "")
	end
	return s
end

-- Short number without currency sign. Negative numbers keep their sign.
-- Values under 1000 are whole numbers, except in "round" mode where small fractions keep one decimal (7.5).
function Format.short(n: number, mode: Mode?): string
	local m: Mode = mode or "floor"
	if isBad(n) then
		return "0"
	end
	if n < 0 then
		-- flip the rounding so that the magnitude is rounded the same way
		local flipped: Mode = if m == "floor" then "ceil" elseif m == "ceil" then "floor" else "round"
		local s = Format.short(-n, flipped)
		return if s == "0" then "0" else "-" .. s
	end
	if n == math.huge then
		return "MAX"
	end
	if n < 1000 then
		if m == "round" and n < 100 and n ~= math.floor(n) then
			local v = math.floor(n * 10 + 0.5) / 10
			if v ~= math.floor(v) then
				return string.format("%.1f", v)
			end
			return tostring(math.floor(v))
		end
		local v = roundBy(n, m)
		if v < 1000 then
			return tostring(v)
		end
		-- 999.6 rounded up becomes 1000: fall through to the suffix branch
		n = v
	end
	local k = math.floor(math.log10(n) / 3 + 1e-9)
	if k < 1 then
		k = 1
	end
	for _ = 1, 3 do
		if k + 1 > #SUFFIX then
			-- absurdly large: scientific with 2 decimals
			return string.format("%.2fe%d", n / 10 ^ math.floor(math.log10(n)), math.floor(math.log10(n)))
		end
		local v = n / 1000 ^ k -- 1 <= v < 1000 (before rounding)
		local decimals = if v < 10 then 2 elseif v < 100 then 1 else 0
		local scale = 10 ^ decimals
		local r = roundBy(v * scale, m) / scale
		if r >= 1000 then
			k += 1 -- 999.9K rounded up -> 1M
		else
			local s = string.format("%." .. decimals .. "f", r)
			return trimZeros(s) .. SUFFIX[k + 1]
		end
	end
	return "MAX"
end

-- What the player HAS: "$0", "$5", "$1.2K". Rounds down.
function Format.money(n: number): string
	local s = Format.short(n, "floor")
	if string.sub(s, 1, 1) == "-" then
		return "-$" .. string.sub(s, 2)
	end
	return "$" .. s
end

-- What something COSTS: "FREE", "$25", "$1.25K". Rounds up.
function Format.price(n: number): string
	if isBad(n) or n <= 0 then
		return "FREE"
	end
	return "$" .. Format.short(n, "ceil")
end

-- Floating payout text: "+$5", "+$7.5", "+$1.2K".
function Format.payout(n: number): string
	if isBad(n) then
		return "+$0"
	end
	if n < 0 then
		return "-$" .. Format.short(-n, "round")
	end
	return "+$" .. Format.short(n, "round")
end

-- Whole number with thousands separators: 1234567 -> "1,234,567".
function Format.comma(n: number): string
	if isBad(n) then
		return "0"
	end
	local neg = n < 0
	local s = tostring(math.floor(math.abs(n) + 1e-7))
	local out = string.reverse((string.gsub(string.reverse(s), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return if neg then "-" .. out else out
end

-- Duration: 45 -> "45s", 185 -> "3m 05s", 4320 -> "1h 12m".
function Format.time(seconds: number): string
	if isBad(seconds) or seconds < 0 then
		seconds = 0
	end
	local s = math.floor(seconds)
	local h = s // 3600
	local m = (s % 3600) // 60
	local sec = s % 60
	if h > 0 then
		return string.format("%dh %02dm", h, m)
	elseif m > 0 then
		return string.format("%dm %02ds", m, sec)
	end
	return string.format("%ds", sec)
end

-- Fraction 0..1 -> "57%". Clamped, rounded down so "100%" means really full.
function Format.percent(f: number): string
	if isBad(f) then
		f = 0
	end
	f = math.clamp(f, 0, 1)
	return tostring(math.floor(f * 100 + 1e-7)) .. "%"
end

-- "Lv 3" or "Lv 3/11"
function Format.level(level: number, maxLevel: number?): string
	if maxLevel then
		return string.format("Lv %d/%d", level, maxLevel)
	end
	return string.format("Lv %d", level)
end

-- Plural helper: plural(1, "gift") -> "1 gift", plural(3, "gift") -> "3 gifts".
function Format.plural(n: number, word: string, pluralWord: string?): string
	if n == 1 then
		return "1 " .. word
	end
	return tostring(n) .. " " .. (pluralWord or (word .. "s"))
end

return Format
