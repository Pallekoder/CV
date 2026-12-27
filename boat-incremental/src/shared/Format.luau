--!strict
local S = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No" }
local ONES = { "", "U", "D", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No" }
local TENS = { "Dc", "Vg", "Tg", "Qg", "Qq", "Sg", "St", "Og", "Ng" }
local Format = {}

function Format.num(n: number): string
	if n ~= n then
		return "0"
	elseif n < 0 then
		return "-" .. Format.num(-n)
	elseif n < 1000 then
		return if n < 10 and n % 1 > 0.005 then string.format("%.2f", n) elseif n < 100 and n % 1 > 0.05 then string.format("%.1f", n) else tostring(math.floor(n + 0.5))
	end
	local e = math.floor(math.log10(n) / 3 + 1e-9)
	local v = n / 10 ^ (e * 3)
	if v >= 999.5 then
		v /= 1000
		e += 1
	end
	local suf = S[e + 1]
	if not suf then
		local k = e - 1
		local tens = math.floor(k / 10)
		suf = if TENS[tens] then ONES[k % 10 + 1] .. TENS[tens] else "e" .. (e * 3)
	end
	-- three significant digits, always, so ticking counters keep a steady width
	return (if v >= 100 then string.format("%.0f", v) elseif v >= 10 then string.format("%.1f", v) else string.format("%.2f", v)) .. suf
end

function Format.mult(n: number): string
	return "x" .. (if n < 1000 then (string.gsub(string.format("%.2f", n), "%.?0+$", "")) else Format.num(n))
end

function Format.time(t: number): string
	t = math.max(0, math.floor(t))
	if t >= 3600 then
		return string.format("%d:%02d:%02d", t // 3600, t % 3600 // 60, t % 60)
	end
	return string.format("%d:%02d", t // 60, t % 60)
end

return Format
