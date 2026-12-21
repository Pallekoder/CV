--!strict
-- StationLogic (gameplay): pure rules for the hand jobs, elves and the ending.
-- No Roblox globals here, so qa/tests/stationlogic.test.luau runs it in plain Luau.

local StationLogic = {}

export type Color = string -- "Red" | "Green" | "Blue" | "Gold"
export type Job = string -- "Turn" | "Wrap" | "Sort" | "Load"
export type RGB = { number }

StationLogic.Colors = { "Red", "Green", "Blue", "Gold" } :: { Color }
StationLogic.Jobs = { "Turn", "Wrap", "Sort", "Load" } :: { Job }

-- Hire pad -> job, job -> Catalog.Rates.elf key, job -> upgrade machine that speeds its elf.
StationLogic.HireJob = {
	HireTurner = "Turn",
	HireWrapper = "Wrap",
	HireSorter = "Sort",
	HireLoader = "Load",
} :: { [string]: Job }
StationLogic.ElfRateKey = { Turn = "turner", Wrap = "wrapper", Sort = "sorter", Load = "loader" } :: { [Job]: string }
StationLogic.JobMachine = { Turn = "Dropper", Wrap = "WrapBelt", Sort = "Sorter", Load = "Loader" } :: { [Job]: string }

-- Bay pad -> colour. Bay 1 (Red) comes with the Sleigh Loading room pad.
StationLogic.BayPad = { Red = "LoadRoom", Green = "BayGreen", Blue = "BayBlue", Gold = "BayGold" } :: { [Color]: string }

-- swt3d.PAL values (RGB 0-255), so code tints match the art palette.
StationLogic.Pal = {
	TRED = { 204, 40, 48 },
	DRED = { 140, 24, 32 },
	TGREEN = { 38, 140, 72 },
	HOLLY = { 24, 96, 56 },
	MINT = { 120, 210, 170 },
	GOLD = { 240, 186, 60 },
	CREAM = { 250, 236, 210 },
	ICE = { 170, 220, 255 },
	SKY = { 90, 150, 220 },
	TBLUE = { 52, 110, 200 },
	NAVY = { 34, 48, 96 },
	PURPLE = { 128, 80, 180 },
	PINK = { 240, 120, 170 },
	ORANGE = { 240, 130, 40 },
	SILVER = { 200, 206, 214 },
	WHITE = { 248, 248, 250 },
	YELLOW = { 250, 210, 60 },
} :: { [string]: RGB }

-- Tag colour -> palette name. The tag card is tinted with this.
StationLogic.TagPal = { Red = "TRED", Green = "TGREEN", Blue = "TBLUE", Gold = "GOLD" } :: { [Color]: string }

-- Festive papers and ribbons (palette names).
StationLogic.Papers = { "TRED", "TGREEN", "TBLUE", "GOLD", "PURPLE", "PINK", "SILVER", "MINT", "NAVY", "ICE", "CREAM" }
StationLogic.Ribbons = { "GOLD", "WHITE", "TRED", "SILVER", "TGREEN", "YELLOW" }
StationLogic.GiftModels = { "GiftBox", "GiftBoxTall", "GiftBoxWide" }

-- Elf tunic colour per job (palette names). The Elf art has a red (TRED) hat and shoes, so no
-- tunic is TRED: the turner wears ORANGE (artist-characters request).
StationLogic.TunicPal = { Turn = "ORANGE", Wrap = "TGREEN", Sort = "TBLUE", Load = "PURPLE" } :: { [Job]: string }

---------------------------------------------------------------- turning
-- Toys face 0 (correct), 90, 180 or 270 degrees. One tap turns 90 degrees
-- toward 0: 90 -> 0 (turn -90), 270 -> 0 (turn +90), 180 -> 90 (turn -90).
-- Returns the new facing and the signed change in degrees (0 = nothing to do).
function StationLogic.turnStep(facing: number): (number, number)
	local f = math.floor((facing % 360) / 90 + 0.5) % 4 * 90
	if f == 0 then
		return 0, 0
	elseif f == 90 then
		return 0, -90
	elseif f == 270 then
		return 0, 90
	end
	return 90, -90
end

-- Taps needed to bring a toy to facing 0.
function StationLogic.tapsToFix(facing: number): number
	local n = 0
	local f = facing
	while n < 4 do
		local nf, d = StationLogic.turnStep(f)
		if d == 0 then
			return n
		end
		f = nf
		n += 1
	end
	return n
end

---------------------------------------------------------------- wrapping
-- A hand wrap is WrapStart, then WrapStep 1 (Fold), 2 (Tape), 3 (Ribbon), in order.
-- The finished wrap may not complete sooner than minSeconds after the start:
-- an early step 3 is accepted but its finish is deferred to start + minSeconds.
export type WrapSession = { itemId: string, started: number, step: number }

StationLogic.WrapStepNames = { "Fold", "Tape", "Ribbon" }
StationLogic.WrapTimeout = 12 -- seconds; an abandoned session can be replaced

function StationLogic.wrapStart(itemId: string, now: number): WrapSession
	return { itemId = itemId, started = now, step = 0 }
end

-- Validates a step. Returns ok, finishAt (only for the last step), reason.
function StationLogic.wrapStep(
	session: WrapSession?,
	itemId: string,
	step: number,
	now: number,
	minSeconds: number
): (boolean, number?, string?)
	if session == nil then
		return false, nil, "nosession"
	end
	if session.itemId ~= itemId then
		return false, nil, "item"
	end
	if now - session.started > StationLogic.WrapTimeout then
		return false, nil, "timeout"
	end
	if typeof(step) ~= "number" or step ~= session.step + 1 or step < 1 or step > 3 then
		return false, nil, "order"
	end
	session.step = step
	if step == 3 then
		return true, math.max(now, session.started + math.max(0, minSeconds)), nil
	end
	return true, nil, nil
end

-- Pick wrap looks. rand() returns [0,1). The paper never matches the tag colour
-- (so the tag reads), and the ribbon never matches the paper.
export type WrapLook = { model: string, paper: string, ribbon: string, tag: Color }

local function pick<T>(list: { T }, r: number): T
	local i = math.clamp(math.floor(r * #list) + 1, 1, #list)
	return list[i]
end

function StationLogic.pickWrap(tagColors: { Color }, rand: () -> number): WrapLook
	local colors = if #tagColors > 0 then tagColors else { "Red", "Green" }
	local tag = pick(colors, rand())
	local tagPal = StationLogic.TagPal[tag]
	local papers = {}
	for _, p in StationLogic.Papers do
		if p ~= tagPal then
			table.insert(papers, p)
		end
	end
	local paper = pick(papers, rand())
	local ribbons = {}
	for _, r in StationLogic.Ribbons do
		if r ~= paper then
			table.insert(ribbons, r)
		end
	end
	local ribbon = pick(ribbons, rand())
	local model = pick(StationLogic.GiftModels, rand())
	return { model = model, paper = paper, ribbon = ribbon, tag = tag }
end

---------------------------------------------------------------- sorter chutes
-- Chute colours from the first `level` Sorter upgrades, after the starting chutes (default
-- Red, Green). Read generically: an upgrade adds a chute only through its `chute` field
-- (economy's field) or an `unlock` of the form "Chute<Color>"; names are never parsed.
function StationLogic.chutesOwned(sorterUpgrades: { any }?, level: number?, start: { string }?): { Color }
	local out = {} :: { Color }
	local seen = {} :: { [string]: boolean }
	local function add(c: string?)
		if c and c ~= "" and not seen[c] then
			seen[c] = true
			table.insert(out, c)
		end
	end
	local first: { string } = if start then start else { "Red", "Green" }
	for _, c in first do
		add(c)
	end
	local list = sorterUpgrades or {}
	local n = math.min(level or 0, #list)
	for i = 1, n do
		local u = list[i]
		if type(u) == "table" then
			if type(u.chute) == "string" then
				add(u.chute)
			elseif type(u.unlock) == "string" then
				add(string.match(u.unlock, "^Chute(%a+)$"))
			end
		end
	end
	return out
end

-- Tag colours a newly wrapped gift may get: owned chutes whose bay is not built yet, or whose
-- sleigh is not full (Lead rule from economy's sim). `bayPad` maps colour -> pad id. If every
-- chute is excluded (all their sleighs full), all chutes are allowed; those gifts sell at the bin.
function StationLogic.tagColors(
	chutes: { Color },
	owned: { [string]: boolean }?,
	fills: { [string]: number }?,
	capacity: number,
	bayPad: { [string]: string }?
): { Color }
	local pads = bayPad or StationLogic.BayPad
	local out = {} :: { Color }
	for _, c in chutes do
		local pad = pads[c]
		local built = pad ~= nil and owned ~= nil and owned[pad] == true
		if not built or not StationLogic.isFull(fills and fills[c], capacity) then
			table.insert(out, c)
		end
	end
	if #out == 0 then
		return table.clone(chutes)
	end
	return out
end

-- Product of job-time factors from the first `level` upgrades of a machine (1 = no change,
-- < 1 = faster). Read generically: economy's `work` field (by hand and by elf); `elfFactor` /
-- `workFactor` are accepted too. Upgrades without a number (value or capacity effects) do not count.
function StationLogic.workFactor(upgrades: { any }?, level: number?): number
	local f = 1
	local list = upgrades or {}
	local n = math.min(level or 0, #list)
	for i = 1, n do
		local u = list[i]
		if type(u) == "table" then
			local k = u.work or u.elfFactor or u.workFactor
			if type(k) == "number" and k > 0 then
				f *= k
			end
		end
	end
	return f
end

-- Gifts per load action (Loader "Toss Two" has perTap = 2): the largest perTap bought.
function StationLogic.perTap(upgrades: { any }?, level: number?): number
	local p = 1
	local list = upgrades or {}
	local n = math.min(level or 0, #list)
	for i = 1, n do
		local u = list[i]
		if type(u) == "table" and type(u.perTap) == "number" then
			p = math.max(p, math.floor(u.perTap))
		end
	end
	return p
end

---------------------------------------------------------------- sleighs
-- Sack1..Sack5: stage 1 is the near-flat sack (also when empty), 5 is full.
function StationLogic.sackStage(fill: number, capacity: number): number
	if capacity <= 0 then
		return 5
	end
	local r = math.clamp(fill / capacity, 0, 1)
	return math.clamp(math.ceil(r * 5), 1, 5)
end

function StationLogic.fillPercent(fill: number, capacity: number): number
	if capacity <= 0 then
		return 100
	end
	return math.clamp(math.floor(fill / capacity * 100 + 1e-9), 0, 100)
end

function StationLogic.isFull(fill: number?, capacity: number): boolean
	return (fill or 0) >= capacity
end

-- The ending: all four bays owned and every sleigh full.
function StationLogic.isComplete(owned: { [string]: boolean }, fills: { [string]: number }, capacity: number): boolean
	for _, c in StationLogic.Colors do
		if not owned[StationLogic.BayPad[c]] then
			return false
		end
		if not StationLogic.isFull(fills[c], capacity) then
			return false
		end
	end
	return true
end

-- Pile slot i (1-based) on a bay platform: a 3 x 2 layer, then 2 x 2, 2 x 1 and 1 on top
-- (13 slots). Returns plot-axis offsets (x right, y up, z back) from the bay's Pile anchor.
-- Catalog.Rates.pileMax (12) caps the pile; overflow sells in the bin.
StationLogic.PileMax = 12
StationLogic.PileSlots = 13
local PILE_LAYERS = { { 3, 2 }, { 2, 2 }, { 2, 1 }, { 1, 1 } } -- columns x rows per layer
function StationLogic.pileSlot(i: number): (number, number, number)
	local k = math.clamp(i, 1, StationLogic.PileSlots) - 1
	local y = 0
	for _, l in PILE_LAYERS do
		local per = l[1] * l[2]
		if k < per then
			local col = k % l[1]
			local row = math.floor(k / l[1])
			local x = (col - (l[1] - 1) / 2) * 2.4
			local z = (row - (l[2] - 1) / 2) * 2.4
			return x, y, z
		end
		k -= per
		y += 2.0
	end
	return 0, y, 0
end

---------------------------------------------------------------- rate limits
-- Token bucket: `rate` actions per second, up to `burst` at once.
export type Bucket = { tokens: number, last: number, rate: number, burst: number }

function StationLogic.bucket(rate: number, burst: number, now: number): Bucket
	return { tokens = burst, last = now, rate = rate, burst = burst }
end

function StationLogic.take(b: Bucket, now: number): boolean
	b.tokens = math.min(b.burst, b.tokens + (now - b.last) * b.rate)
	b.last = now
	if b.tokens >= 1 then
		b.tokens -= 1
		return true
	end
	return false
end

---------------------------------------------------------------- takeoff
-- Distance travelled along a team's takeoff path (Layout.Takeoff) after t seconds:
-- trot at `trot` studs/s for the first `runway` studs, then speed up evenly so the
-- rest of the path (total - runway) takes `climb` seconds; past the end the final
-- speed holds (callers extrapolate along the last tangent). Speed never jumps.
StationLogic.Takeoff = { trot = 14, climb = 8, gap = 3.0 } -- gap: seconds between teams

function StationLogic.flightS(t: number, total: number, runway: number, trot: number?, climb: number?): number
	local v0 = trot or StationLogic.Takeoff.trot
	local T = climb or StationLogic.Takeoff.climb
	t = math.max(t, 0)
	runway = math.clamp(runway, 0, total)
	local tRun = runway / v0
	if t <= tRun then
		return v0 * t
	end
	local rest = total - runway
	-- never decelerate: if the rest is short, it is simply trotted
	local accel = math.max(0, 2 * (rest - v0 * T) / (T * T))
	local tau = t - tRun
	local tc = if accel > 0 then T else rest / v0
	if tau <= tc then
		return runway + v0 * tau + 0.5 * accel * tau * tau
	end
	local vEnd = v0 + accel * tc
	return total + vEnd * (tau - tc)
end

-- Seconds until a member `lag` studs behind the lead has passed the end of the path.
function StationLogic.flightDuration(total: number, runway: number, lag: number, trot: number?, climb: number?): number
	local t = 0
	while StationLogic.flightS(t, total, runway, trot, climb) - lag < total and t < 120 do
		t += 0.1
	end
	return t
end

return StationLogic
