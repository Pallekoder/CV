--!strict
-- What each kind of wall board shows. Every entry builds its labels once and returns a refresh function.
-- Board object: { gui, W, H, room (Config.Room or nil), arg, accent, Ctx, flash = {[upgrade id] = Frame} }
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Core = require(Shared:WaitForChild("Core")) :: any
local Format = require(Shared:WaitForChild("Format")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("BoardKit")) :: any

local put, text, box = Kit.put, Kit.text, Kit.box
local TOP = Kit.HEADER + 6 -- first free pixel below the title strip
local MINE = Color3.fromRGB(44, 118, 96) -- row highlight: equipped rank, your own score

local Module = {}
local Kinds = {} :: { [string]: (any) -> () -> () }
Module.kinds = Kinds
Module.leaders = nil :: any -- latest "leaders" payload, set by Boards

-- Menus is required late and guarded, so a broken menu never takes the boards down with it.
local function menus(fn: string, ...: any): boolean
	local module = script.Parent:FindFirstChild("Menus")
	if not module then
		return false
	end
	local ok, m = pcall(function()
		return (require :: any)(module)
	end)
	if ok and type(m) == "table" and m[fn] then
		task.spawn(m[fn], ...)
		return true
	end
	return false
end

-- Server clock, so the stock shown is the stock sold even if the device clock is wrong.
local function now(): number
	local ok, t = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	return math.floor(if ok and type(t) == "number" then t else os.time())
end

local function odds(n: number): string
	return "1 in " .. Kit.neat(Format.num(n))
end

-- ---------------------------------------------------------------- upgrade columns (rooms and salvage zones)
type Column = {
	id: string, name: string, stat: string, kind: string, amt: number, max: number, cur: string,
	level: () -> number, price: (number) -> number,
}
local function columns(b: any, title: string, list: { Column }): () -> ()
	local Ctx = b.Ctx
	local curs, seen = {}, {}
	for _, c in list do
		if not seen[c.cur] then
			seen[c.cur] = true
			table.insert(curs, c.cur)
		end
	end
	local shell = Kit.shell(b, title, curs)
	local gap = 14
	local fit = math.max(1, math.min(#list, math.floor((b.W - 40 + gap) / (165 + gap))))
	local rows = math.max(1, math.ceil(#list / fit))
	local per = math.max(1, math.ceil(#list / rows))
	local w = math.floor((b.W - 40 - gap * (per - 1)) / per)
	local h = math.floor((b.H - TOP - 24 - gap * (rows - 1)) / rows)
	local cards = {}
	for i, c in list do
		local row = (i - 1) // per
		local inRow = math.min(per, #list - row * per)
		local x = math.floor((b.W - inRow * w - (inRow - 1) * gap) / 2) + ((i - 1) % per) * (w + gap)
		local card = box(b.gui, x, TOP + row * (h + gap), w, h, Kit.ROW, 18, 3)
		local color = Kit.color(c.cur)
		local top = box(card, 0, 0, w, h * 0.17, color:Lerp(Ui.NAVY, 0.35), 18)
		text(top, c.name, 8, h * 0.02, w - 16, h * 0.13, { max = 36 })
		local level = text(card, "", 12, h * 0.185, w - 24, h * 0.1, { color = Kit.DIM, max = 28 })
		local bar = Kit.bar(card, 16, h * 0.295, w - 32, math.max(8, math.floor(h * 0.035)), color)
		local fx = text(card, "", 10, h * 0.345, w - 20, h * 0.16, { max = 46 })
		text(card, Kit.stat(c.stat), 12, h * 0.5, w - 24, h * 0.08, { color = Kit.DIM, max = 24 })
		local price = text(card, "", 10, h * 0.585, w - 20, h * 0.12, { max = 38 })
		local function count(): number -- levels affordable right now, at most the 100 one request buys
			local l, left, n = c.level(), Ctx.state.cur[c.cur] or 0, 0
			while l + n < c.max and n < 100 do
				local p = c.price(l + n)
				if p > left then
					break
				end
				left -= p
				n += 1
			end
			return n
		end
		local function buy(n: any)
			if count() > 0 then
				Ctx.act("buy", c.id, n)
			else
				price.TextColor3 = Ui.RED
				Ui.tween(price, 0.6, { TextColor3 = Kit.SHORT })
			end
		end
		local one, all
		if rows == 1 and w < 270 then -- narrow and tall: stack the buttons so both stay big
			one = Kit.button(card, "BUY", 14, h * 0.72, w - 28, h * 0.12, Ui.GREY, function() buy(1) end)
			all = Kit.button(card, "MAX", 14, h * 0.86, w - 28, h * 0.12, Ui.GREY, function() buy("max") end)
		else
			one = Kit.button(card, "BUY", 12, h * 0.76, w * 0.48 - 12, h * 0.2, Ui.GREY, function() buy(1) end)
			all = Kit.button(card, "MAX", w * 0.48 + 8, h * 0.76, w * 0.52 - 20, h * 0.2, Ui.GREY, function() buy("max") end)
		end
		local done = text(card, "MAXED", 10, h * 0.66, w - 20, h * 0.24, { color = Ui.GOLD, max = 54 })
		done.Visible = false
		b.flash[c.id] = card
		cards[i] = function()
			local l = c.level()
			local maxed = l >= c.max
			put(level, "Text", `Level {l}/{c.max}`)
			bar(l / c.max, if maxed then Ui.GOLD else color)
			local cur = Kit.effect(c.kind, Core.upgradeEffect(c.kind, c.amt, l))
			put(fx, "Text", if maxed then cur else cur .. " → " .. Kit.effect(c.kind, Core.upgradeEffect(c.kind, c.amt, l + 1)))
			put(done, "Visible", maxed)
			put(price, "Visible", not maxed)
			put(one, "Visible", not maxed)
			put(all, "Visible", not maxed)
			if not maxed then
				local n = count()
				put(price, "Text", Kit.money(c.cur, c.price(l)))
				put(price, "TextColor3", if n > 0 then Kit.WHITE else Kit.SHORT)
				Kit.setButton(one, "BUY", n > 0)
				Kit.setButton(all, if n > 1 then `MAX +{n}` else "MAX", n > 0, Ui.GOLD)
			end
		end
	end
	return function()
		shell()
		for _, f in cards do
			f()
		end
	end
end

function Kinds.upgrades(b: any): () -> ()
	local list = {}
	for _, id in (b.room and b.room.board) or {} do
		local u = Config.Upgrades[id]
		table.insert(list, {
			id = id, name = u.name, stat = u.stat, kind = u.kind, amt = u.amt, max = u.max, cur = u.cur,
			level = function() return b.Ctx.state.lv[id] or 0 end,
			price = function(l) return Core.upgradePrice(u, l) end,
		})
	end
	return columns(b, if b.room then b.room.name else "Upgrades", list)
end

local function zoneOf(b: any): any
	return Config.Zones[b.arg or ""] or Config.Zones[(b.room and b.room.zone) or ""] or Config.Zones.grotto
end

local ZONE_STAT: { [string]: string } = { crates = "crates", speed = "salvageSpeed", luck = "luck" }
function Kinds.zoneUpgrades(b: any): () -> ()
	local z = zoneOf(b)
	local list = {}
	for _, d in Config.ZoneUpgrades do
		table.insert(list, {
			id = `zone:{z.id}:{d.key}`, name = d.name, stat = ZONE_STAT[d.key] or d.unit, kind = d.kind, amt = d.amt, max = d.max, cur = z.cur,
			level = function()
				local l = b.Ctx.state.zlv[z.id]
				return l and l[d.key] or 0
			end,
			price = function(l) return Core.zonePrice(z.id, d.key, l) end,
		})
	end
	return columns(b, z.name .. " Upgrades", list)
end

-- ---------------------------------------------------------------- cargo table
function Kinds.zoneTable(b: any): () -> ()
	local z = zoneOf(b)
	local W = b.W
	Kit.shell(b, z.name, nil, W * 0.4)
	local total = text(b.gui, "", W * 0.58, 26, W * 0.42 - 38, 42, { align = "right", color = Kit.DIM, max = 30 })
	local x0, w = 20, W - 40
	local h = (b.H - TOP - 44) / #z.items
	local cName, cOdds, cCount, cBoost = w * 0.33, w * 0.16, w * 0.24, w * 0.27
	for _, c in { { "Cargo", 20, cName, "left" }, { "Odds", cName, cOdds, "center" }, { "Level", cName + cOdds, cCount, "center" }, { "Boost", cName + cOdds + cCount, cBoost, "right" } } :: { { any } } do
		text(b.gui, c[1], x0 + c[2], TOP - 3, c[3] - (if c[4] == "center" then 0 else 14), 24, { align = c[4], color = Kit.DIM, max = 22 })
	end
	local rows = {}
	for i, item in z.items do
		local y = TOP + 22 + (i - 1) * h
		local tier = Ui.TIERS[math.min(#Ui.TIERS, i)]
		local r = box(b.gui, x0, y + 2, w, h - 4, Kit.ROW, 10)
		box(r, 0, 0, 10, h - 4, tier, 5)
		local th = h - 12
		local name = text(r, item.name, 20, 4, cName - 22, th, { align = "left", color = tier, max = 28 })
		text(r, odds(item.odds), cName, 4, cOdds - 8, th, { max = 24 })
		local lx = cName + cOdds
		local bar = Kit.bar(r, lx + 4, 5, cCount - 8, h - 14, tier:Lerp(Ui.NAVY, 0.45))
		local count = text(r, "", lx + 12, 6, cCount - 24, h - 16, { max = 22, z = 3 })
		local boost = text(r, "", lx + cCount, 4, cBoost - 12, th, { align = "right", max = 24 })
		rows[i] = function(counts: any, shiny: any): number
			local n = counts[tostring(i)] or 0
			local l = Core.cargoLevel(n)
			put(r, "BackgroundTransparency", if n > 0 then 0 else 0.6)
			put(name, "TextTransparency", if n > 0 then 0 else 0.4)
			put(name, "Text", if shiny[item.id] then "✨ " .. item.name else item.name)
			if l >= Config.CARGO_MAX then
				bar(1)
				put(count, "Text", `MAX · {Format.num(n)}`)
			else
				local from, to = l * (l + 1) / 2, Core.cargoNext(l)
				bar((n - from) / (to - from))
				put(count, "Text", `Lv {l} · {n}/{to}`)
			end
			-- undiscovered items preview what one level would give
			local k = math.max(1, l)
			local t = `+{Format.num(item.cash * k)} {Kit.icon("cash")}`
			if item.side then
				t ..= `  +{Format.num(item.sideAmt * k)} {Kit.icon(item.side)}`
			end
			put(boost, "Text", t)
			put(boost, "TextTransparency", if l > 0 then 0 else 0.5)
			return n
		end
	end
	return function()
		local s = b.Ctx.state
		local counts, sum = s.cargo[z.id] or {}, 0
		for _, f in rows do
			sum += f(counts, s.shiny)
		end
		put(total, "Text", Format.num(sum) .. " rolled")
	end
end

function Kinds.zoneBuffs(b: any): () -> ()
	local z = zoneOf(b)
	Kit.shell(b, z.name .. " Buffs")
	local stats, seen = { "cash" }, { cash = true }
	for _, item in z.items do
		if item.side and not seen[item.side] then
			seen[item.side] = true
			table.insert(stats, item.side)
		end
	end
	local W = b.W
	local h = (b.H - TOP - 200) / #stats
	local rows = {}
	for i, stat in stats do
		local r = box(b.gui, 22, TOP + (i - 1) * h, W - 44, h - 10, Kit.ROW, 16)
		text(r, `{Kit.icon(stat)} {Kit.stat(stat)}`, 18, 10, W * 0.5 - 30, h - 30, { align = "left", color = Kit.color(stat):Lerp(Kit.WHITE, 0.4), max = 44 })
		rows[stat] = text(r, "", W * 0.5, 10, W * 0.5 - 62, h - 30, { align = "right", max = 54 })
	end
	local foot = box(b.gui, 22, b.H - 186, W - 44, 164, Ui.NAVY, 18, 3, b.accent)
	local rate = text(foot, "", 14, 10, W - 72, 66, { color = Ui.GOLD, max = 52 })
	local luck = text(foot, "", 14, 80, W - 72, 34, { max = 30 })
	local found = text(foot, "", 14, 118, W - 72, 32, { color = Kit.DIM, max = 28 })
	return function()
		local s = b.Ctx.state
		local buffs = Core.zoneBuffs(s, z.id)
		for stat, l in rows do
			put(l, "Text", Kit.mult(buffs[stat] or 1))
		end
		local crates, every, lk = Core.zoneRate(s, b.Ctx.rt, z.id)
		local secs = string.gsub(string.format("%.2f", every), "%.?0+$", "")
		put(rate, "Text", `{Format.num(crates)} {if crates == 1 then "crate" else "crates"} every {secs}s`)
		put(luck, "Text", `🍀 Cargo luck here {Kit.mult(lk)}`)
		local counts = s.cargo[z.id] or {}
		local n, sh = 0, 0
		for i, item in z.items do
			if (counts[tostring(i)] or 0) > 0 then
				n += 1
			end
			if s.shiny[item.id] then
				sh += 1
			end
		end
		put(found, "Text", `Found {n}/{#z.items}` .. (if s.hall.shiny or sh > 0 then `   ✨ Shiny {sh}/{#z.items}` else ""))
	end
end

-- ---------------------------------------------------------------- crew ranks
local function poolOf(b: any): any
	return Config.Pools[b.arg or ""] or Config.Pools[(b.room and b.room.pool) or ""] or Config.Pools.harbor
end

local function rankEffects(r: any): string
	local parts = { `{Kit.icon("cash")} {Kit.mult(r.stats.cash)}` }
	for stat, v in r.stats do
		if stat ~= "cash" and stat ~= "luck" then
			table.insert(parts, `{Kit.icon(stat)} {Kit.mult(v)}`)
		end
	end
	if r.stats.luck then
		table.insert(parts, `{Kit.icon("luck")} {Kit.mult(r.stats.luck)}`)
	end
	return table.concat(parts, "  ")
end

function Kinds.ranks(b: any): () -> ()
	local pool = poolOf(b)
	local W = b.W
	Kit.shell(b, pool.name, nil, W * 0.38)
	local got = text(b.gui, "", W * 0.6, 26, W * 0.4 - 38, 42, { align = "right", color = Kit.DIM, max = 30 })
	local h = (b.H - TOP - 20) / #pool.ranks
	local w = W - 40
	local rows = {}
	for i, r in pool.ranks do
		local color = Ui.TIERS[r.tier]
		local f = box(b.gui, 20, TOP + (i - 1) * h + 2, w, h - 4, Kit.ROW, 10)
		box(f, 0, 0, 10, h - 4, color, 5)
		local th = h - 11
		local name = text(f, "", 20, 3, w * 0.3, th, { align = "left", color = color, max = 28 })
		text(f, odds(r.odds), w * 0.33, 3, w * 0.16, th, { max = 24 })
		local fx = text(f, "", w * 0.5, 3, w * 0.38, th, { max = 24 })
		local own = text(f, "", w * 0.89, 3, w * 0.11 - 10, th, { align = "right", max = 24 })
		rows[i] = function(s: any): boolean
			local n = s.ranks[r.id] or 0
			put(name, "Text", if n > 0 then r.name else "???")
			put(name, "TextTransparency", if n > 0 then 0 else 0.3)
			put(fx, "Text", if n > 0 then rankEffects(r) else "")
			put(own, "Text", if n > 0 then "x" .. Format.num(n) else "")
			put(f, "BackgroundColor3", if table.find(s.equip, r.id) then MINE else Kit.ROW)
			put(f, "BackgroundTransparency", if n > 0 then 0 else 0.6)
			return n > 0
		end
	end
	return function()
		local n = 0
		for _, f in rows do
			if f(b.Ctx.state) then
				n += 1
			end
		end
		put(got, "Text", `{n}/{#pool.ranks} recruited`)
	end
end

-- Screen of the recruiting machine: price, roll button and a reel that lands on what the server rolled.
local REEL = 16
function Kinds.machine(b: any): () -> ()
	local Ctx = b.Ctx
	local pool = poolOf(b)
	local W, H = b.W, b.H
	local shell = Kit.shell(b, "Recruit Crew", { "cash" })
	local top, ih = TOP + 4, math.floor((H - TOP - 204) / 3)
	local window = box(b.gui, 28, top, W - 56, ih * 3, Kit.DARK, 16, 5, Ui.GOLD)
	window.ClipsDescendants = true
	local strip = Ui.make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(W - 56, ih * REEL), Parent = window })
	local cells = {}
	for i = 1, REEL do
		cells[i] = text(strip, "", 20, (i - 1) * ih + ih * 0.14, W - 96, ih * 0.72, { max = 64 })
	end
	local mark = box(window, 6, ih + 2, W - 68, ih - 4, Kit.WHITE, 12, 4, Ui.GOLD)
	mark.BackgroundTransparency = 0.88
	local result = text(b.gui, "Who will join your crew?", 24, H - 190, W - 48, 48, { color = Kit.DIM, max = 38 })
	local function seen(r: any): string
		return if (Ctx.state.ranks[r.id] or 0) > 0 then r.name else "???"
	end
	local function fill(i: number, r: any, name: string)
		cells[i].Text = name
		cells[i].TextColor3 = Ui.TIERS[r.tier]
	end
	for i = 1, REEL do
		local r = pool.ranks[(i - 1) % #pool.ranks + 1]
		fill(i, r, seen(r))
	end
	local last = -100
	local function cooled(): boolean
		return os.clock() - last >= Core.rankTime(Ctx.state, Ctx.rt)
	end
	local roll = Kit.button(b.gui, "", 28, H - 134, W - 56, 108, Ui.GREEN, function()
		if Ctx.state.set.autoRoll then
			Ctx.act("set", "autoRoll", false)
		elseif (Ctx.state.cur.cash or 0) >= Core.rankPrice(pool.id) and cooled() then
			last = os.clock()
			Ctx.act("roll")
		end
	end, 60)
	local spin = 0
	b.onRank = function(e: any)
		if e.pool ~= pool.id then
			return
		end
		spin += 1
		local me = spin
		local won = Config.RankById[e.id]
		-- always settled before the next automatic roll arrives
		local time = math.clamp(Core.rankTime(Ctx.state, Ctx.rt) * 0.65, 0.3, 1.9)
		for i = 1, REEL do
			local r = pool.ranks[math.random(1, math.min(#pool.ranks, 9))]
			fill(i, r, seen(r))
		end
		fill(REEL - 2, won, won.name)
		strip.Position = UDim2.fromOffset(0, 0)
		result.Text, result.TextColor3 = "Rolling...", Kit.DIM
		local move = Ui.tween(strip, time, { Position = UDim2.fromOffset(0, -(REEL - 4) * ih) }, Enum.EasingStyle.Quart)
		task.delay(time, function()
			if me ~= spin or not b.gui.Parent then
				return
			end
			move:Cancel()
			strip.Position = UDim2.fromOffset(0, -(REEL - 4) * ih)
			result.Text = (if e.new then "NEW! " else "") .. `{won.name}  ·  {odds(won.odds)}`
			result.TextColor3 = Ui.TIERS[won.tier]
			mark.BackgroundColor3 = Ui.TIERS[won.tier]
			mark.BackgroundTransparency = 0.3
			Ui.tween(mark, 0.6, { BackgroundTransparency = 0.88 })
		end)
	end
	return function()
		shell()
		if Ctx.state.set.autoRoll then
			Kit.setButton(roll, "AUTO ROLLING · tap to stop", true, Ui.TEAL)
		else
			local price = Core.rankPrice(pool.id)
			Kit.setButton(roll, `ROLL  {Kit.money("cash", price)}`, (Ctx.state.cur.cash or 0) >= price and cooled())
		end
	end
end

-- ---------------------------------------------------------------- crew hall poster
local POSTER_ICON: { [string]: string } = { autoCash = "🏢", autoRoll = "🎲", shiny = "✨", autoSalvage = "🏗️", autoSalvage2 = "🌙", keepGrotto = "📦", keepT1 = "🗺️", keepT2 = "🗺️", keepT3 = "🗺️", keepForge = "🔥" }
function Kinds.poster(b: any): () -> ()
	local Ctx = b.Ctx
	local p = Config.PosterById[b.arg or ""]
	if not p then
		warn("[Boat] unknown poster", b.arg)
		return function() end
	end
	local W, H = b.W, b.H
	local tint = if p.group == "AUTOMATION" then Ui.BLUE else Color3.fromRGB(170, 95, 235)
	local paper = tint:Lerp(Ui.NAVY, 0.6)
	local bg = box(b.gui, 0, 0, W, H, paper, 26)
	local edge = box(b.gui, 6, 6, W - 12, H - 12, tint, 22, 10, Color3.fromRGB(176, 116, 62))
	edge.BackgroundTransparency = 1
	local head = box(b.gui, 24, 24, W - 48, H * 0.11, tint, 14)
	text(head, p.group, 10, 6, W - 68, H * 0.11 - 12, { max = 44 })
	-- wide posters put the icon beside the words, tall ones above them
	local wide = W > H * 1.4
	local side = if wide then math.min(W * 0.34, H * 0.5) else math.min(W - 80, H * 0.26)
	local plate = box(b.gui, if wide then 30 else W / 2 - side / 2, H * 0.19, side, side, Ui.NAVY, 28, 5, tint)
	text(plate, POSTER_ICON[p.id] or Kit.icon(p.cur), side * 0.12, side * 0.12, side * 0.76, side * 0.76, { max = 100 })
	local tx = if wide then side + 50 else 28
	local ty = if wide then H * 0.2 else H * 0.47
	local tw = W - tx - 28
	text(b.gui, p.name, tx, ty, tw, H * 0.11, { max = 56, color = Ui.GOLD })
	text(b.gui, p.desc, tx, ty + H * 0.12, tw, if wide then H * 0.36 else H * 0.17, { max = 36, wrap = true })
	local by, bh = H * 0.78, H * 0.17
	local buy = Kit.button(b.gui, "", 30, by, W - 60, bh, Ui.GREEN, function()
		if not Ctx.state.hall[p.id] and (Ctx.state.cur[p.cur] or 0) >= Core.posterPrice(p) then
			Ctx.act("poster", p.id)
		end
	end, 60)
	local sw = math.min(W * 0.72, 480)
	local stamp = box(b.gui, W / 2 - sw / 2, by, sw, bh, Color3.fromRGB(24, 90, 66), 16, 8, Ui.GREEN)
	stamp.Rotation = -6
	text(stamp, "OWNED", 10, 8, sw - 20, bh - 16, { color = Ui.GREEN, max = 80 })
	stamp.Visible = false
	return function()
		local own = Ctx.state.hall[p.id] == true
		put(stamp, "Visible", own)
		put(buy, "Visible", not own)
		put(bg, "BackgroundColor3", if own then Color3.fromRGB(30, 62, 74) else paper)
		if not own then
			local price = Core.posterPrice(p)
			Kit.setButton(buy, Kit.neat(Kit.money(p.cur, price)), (Ctx.state.cur[p.cur] or 0) >= price)
		end
	end
end

-- ---------------------------------------------------------------- merchant
function Kinds.merchant(b: any): () -> ()
	local Ctx = b.Ctx
	local stock: string = if Config.Stocks[b.arg or ""] then b.arg elseif b.room and b.room.stock then b.room.stock else "m1"
	local shell = Kit.shell(b, if b.room then b.room.name else "Merchant", { "cash", "stars" })
	local W, H = b.W, b.H
	local timer = text(b.gui, "", 24, H - 56, W - 48, 36, { color = Ui.GOLD, max = 30 })
	local n = #(Core.merchantStock(Ctx.state, stock, now()))
	local h = (H - TOP - 64) / n
	local w, rh = W - 40, h - 10
	local rows = {}
	for i = 1, n do
		local r = box(b.gui, 20, TOP + (i - 1) * h, w, rh, Kit.ROW, 16, 3)
		local plate = box(r, 10, 8, rh - 16, rh - 16, Ui.NAVY, 14)
		local icon = text(plate, "", 8, 8, rh - 32, rh - 32, { max = 80 })
		local name = text(r, "", rh + 8, rh * 0.1, w * 0.72 - rh - 104, rh * 0.42, { align = "left", max = 38 })
		local desc = text(r, "", rh + 8, rh * 0.54, w * 0.72 - rh - 16, rh * 0.32, { align = "left", color = Kit.DIM, max = 27 })
		local left = text(r, "", w * 0.72 - 92, rh * 0.14, 84, rh * 0.36, { align = "right", color = Ui.TEAL, max = 30 })
		local ware: any = nil
		local buy = Kit.button(r, "", w * 0.73, rh * 0.16, w * 0.27 - 12, rh * 0.68, Ui.GREEN, function()
			if ware and (Ctx.state.cur[ware.price.cur] or 0) >= Core.warePrice(Ctx.state, Ctx.rt, ware) then
				Ctx.act("ware", stock, ware.id)
			end
		end)
		rows[i] = function(e: any)
			local item = Config.WareById[e.id]
			local s = Ctx.state
			local owned = item.slot ~= nil and s.slots[item.slot] == true
			ware = if e.left > 0 and not owned then item else nil
			put(icon, "Text", item.icon)
			put(name, "Text", item.name)
			put(desc, "Text", item.desc)
			put(left, "Text", if owned or e.left <= 0 then "" else `{e.left} left`)
			put(r, "BackgroundTransparency", if ware then 0 else 0.5)
			if owned then
				Kit.setButton(buy, "OWNED", false)
			elseif e.left <= 0 then
				Kit.setButton(buy, "SOLD OUT", false)
			else
				local price = Core.warePrice(s, Ctx.rt, item)
				Kit.setButton(buy, Kit.money(item.price.cur, price), (s.cur[item.price.cur] or 0) >= price)
			end
		end
	end
	return function()
		shell()
		local list, left = Core.merchantStock(Ctx.state, stock, now())
		for i, f in rows do
			if list[i] then
				f(list[i])
			end
		end
		put(timer, "Text", "New stock in " .. Format.time(left))
	end
end

-- ---------------------------------------------------------------- guardians and voyages
-- What beating this guardian gives right now, besides stars. Mirrors endFight in Core.
local function winGives(s: any, room: any): string
	local region = room.region
	if region == s.voyage + 1 then
		return if s.key then "you already hold the Voyage Key" else "🔑 key to a New Voyage"
	elseif region <= s.voyage and not s.passed[tostring(region)] then
		local nextRegion = Config.Regions[region + 1]
		return if nextRegion then `🌊 opens {nextRegion.name}` else "🌅 opens the edge of the sea"
	end
	return "stars only"
end

function Kinds.boss(b: any): () -> ()
	local Ctx = b.Ctx
	local room = b.room
	local boss = room and Config.Bosses[room.boss or ""]
	if not boss then
		warn("[Boat] boss board outside a boss room")
		return function() end
	end
	local W, H = b.W, b.H
	b.accent = Ui.rgb(boss.color)
	Kit.shell(b, boss.name, nil, W * 0.24)
	local wins = text(b.gui, "", W * 0.74, 26, W * 0.26 - 38, 42, { align = "right", color = Kit.DIM, max = 28 })
	local w = W - 48
	local u = (H - TOP - 24) / 100 -- one percent of the space below the title
	text(b.gui, "❤️ Health", 26, TOP + u, w * 0.5, 11 * u, { align = "left", max = 34 })
	text(b.gui, Format.num(Core.bossHp(room.id, Ctx.state, Ctx.rt)), W * 0.5, TOP + u, W * 0.5 - 26, 11 * u, { align = "right", max = 38, color = b.accent:Lerp(Kit.WHITE, 0.35) })
	local dmgName = text(b.gui, "", 26, TOP + 13 * u, w * 0.62, 11 * u, { align = "left", max = 34 })
	local dmg = text(b.gui, "", W * 0.64, TOP + 13 * u, W * 0.36 - 26, 11 * u, { align = "right", max = 38 })
	local bar = Kit.bar(b.gui, 26, TOP + 26 * u, w - 4, math.floor(6 * u), Ui.GREEN)
	local verdict = text(b.gui, "", 26, TOP + 33 * u, w, 9 * u, { max = 28 })
	local need = Config.BossNeed[boss.id]
	local req = box(b.gui, 24, TOP + 44 * u, w, 13 * u, Kit.ROW, 12)
	local reqText = text(req, "", 14, 1.5 * u, w - 28, 10 * u, { max = 32 })
	local rew = box(b.gui, 24, TOP + 59 * u, w, 13 * u, Color3.fromRGB(92, 72, 40), 12, 3, Ui.GOLD)
	local rewText = text(rew, "", 14, 1.5 * u, w - 28, 10 * u, { max = 32, color = Ui.GOLD })
	local fight = Kit.button(b.gui, "FIGHT!", 24, TOP + 76 * u, w, 23 * u, Ui.RED, function()
		if not Ctx.lite.fight and not Core.fightBlock(Ctx.state, Ctx.rt, room.id) then
			Ctx.act("fight", room.id)
		end
	end, 78)
	return function()
		local s, rt = Ctx.state, Ctx.rt
		local hp = Core.bossHp(room.id, Ctx.state, Ctx.rt)
		local dps = Core.dps(s, rt, boss)
		local ratio = dps * boss.time / hp
		local kills = s.kills[boss.id] or 0
		put(wins, "Text", `Beaten {kills}x`)
		put(dmgName, "Text", `⚔️ Your damage in {Format.time(boss.time)}`)
		put(dmg, "Text", Format.num(dps * boss.time))
		local c = if ratio >= 1.3 then Ui.GREEN elseif ratio >= 0.75 then Ui.GOLD else Ui.RED
		bar(ratio, c)
		put(verdict, "TextColor3", c)
		put(verdict, "Text", if ratio >= 1 then `Down in about {Format.time(math.ceil(hp / dps))}. Dodge and stay alive!`
			elseif ratio >= 0.75 then "Close! Tap fast to hit harder" else `Too strong: you need {Kit.mult(1 / math.max(ratio, 1e-9))} your damage`)

		local parts = { `{Core.stats(s, rt).hearts} hearts` }
		if need then
			local have = s.cur[need.cur] or 0
			table.insert(parts, 1, `{if have >= need.amount then "✅" else "❌"} Bring {Format.num(math.min(have, need.amount))} / {Kit.neat(Kit.money(need.cur, need.amount))}`)
		end
		if boss.stat then
			table.insert(parts, `{Kit.icon(boss.stat)} adds damage`)
		end
		put(reqText, "Text", table.concat(parts, "   "))

		local stars = if kills == 0 then boss.stars else math.ceil(boss.stars / 4)
		if boss.id == "puffer" then
			-- the win raises the den level first, then pays that rate for DEN_BUBBLES seconds
			local rate = Config.BUBBLE_RATE * (s.denLevel + 1) * Core.stats(s, rt).bubbles
			put(rewText, "Text", `Win: ⭐ {stars}   {Kit.money("bubbles", rate * Config.DEN_BUBBLES)}   then {Format.num(rate)}/s`)
		else
			put(rewText, "Text", `Win: ⭐ {stars}   {winGives(s, room)}`)
		end

		local why, extra = Core.fightBlock(s, rt, room.id)
		if Ctx.lite.fight then
			Kit.setButton(fight, "FIGHTING...", false)
		elseif why == "cooldown" then
			Kit.setButton(fight, "Back in " .. Format.time(extra), false)
		elseif why == "need" then
			Kit.setButton(fight, `Bring {Kit.neat(Kit.money(extra.cur, extra.amount))}`, false)
		elseif why then
			Kit.setButton(fight, "LOCKED", false)
		else
			Kit.setButton(fight, "FIGHT!", true, Ui.RED)
		end
	end
end

function Kinds.voyage(b: any): () -> ()
	local Ctx = b.Ctx
	local W, H = b.W, b.H
	local n = if b.room then b.room.region else 1 -- voyage n starts from region n's guardian
	local v = Config.Voyages[n]
	local here, nextRegion = Config.Regions[n], Config.Regions[n + 1]
	Kit.shell(b, `New Voyage {n}`)
	local u = (H - TOP - 24) / 100
	local w = W - 48
	text(b.gui, `⛵ Sail {here.name} again, far stronger`, 24, TOP + u, w, 13 * u, { max = 42 })
	local list = {} :: { { any } }
	if v then
		for stat, x in v.other do
			table.insert(list, { stat, x })
		end
		table.sort(list, function(p, q)
			return p[1] < q[1]
		end)
		table.insert(list, 1, { "cash", v.cash })
	end
	local cw = (w - 14 * (#list - 1)) / math.max(1, #list)
	for i, e in list do
		local c = box(b.gui, 24 + (i - 1) * (cw + 14), TOP + 17 * u, cw, 35 * u, Kit.ROW, 16, 4, Kit.color(e[1]))
		text(c, Kit.mult(e[2]), 10, 3 * u, cw - 20, 18 * u, { max = 70, color = Ui.GOLD })
		text(c, `{Kit.icon(e[1])} {Kit.stat(e[1])}`, 10, 22 * u, cw - 20, 10 * u, { max = 32 })
	end
	local status = text(b.gui, "", 24, TOP + 55 * u, w, 17 * u, { max = 32, wrap = true })
	local go = Kit.button(b.gui, "", 24, TOP + 76 * u, w, 23 * u, Ui.GREEN, function()
		if Ctx.state.voyage + 1 == n then
			menus("voyage")
		end
	end, 60)
	local opens = if nextRegion then nextRegion.name else "the edge of the sea"
	return function()
		local s = Ctx.state
		if s.voyage >= n then
			put(status, "Text", if s.passed[tostring(n)] then `Voyage done, and {opens} is open. These bonuses are yours forever.` else `Voyage done! Beat the guardian once more to open {opens}.`)
			Kit.setButton(go, "COMPLETED", false)
			return
		elseif s.voyage + 1 < n then
			put(status, "Text", "Finish the earlier voyages first.")
			Kit.setButton(go, "LOCKED", false)
			return
		end
		local why = Core.voyageBlock(s)
		put(status, "Text", if why == "key" then "🔑 Beat the guardian here to win the Voyage Key."
			elseif why == "cash" then `You have {Kit.money("cash", s.cur.cash or 0)}. Keep earning! Tap to see what you keep.`
			else `Then beat the guardian once more to open {opens}. Tap to see what you keep.`)
		-- grey but still clickable while short, so the keep and lose lists can be read early
		Kit.setButton(go, if why == "key" then "KEY NEEDED" else `SET SAIL  {Kit.money("cash", Core.voyagePrice(s))}`, why == nil)
	end
end

-- ---------------------------------------------------------------- leaderboards
local LEADER: { [string]: { string } } = { cash = { "Richest Sailors", "💵" }, passages = { "Furthest Route", "🧭" }, rolls = { "Most Crew Rolls", "🎲" }, time = { "Most Time at Sea", "⏳" } }
function Kinds.leader(b: any): () -> ()
	local id: string = if LEADER[b.arg or ""] then b.arg else "cash"
	local info = LEADER[id]
	Kit.shell(b, `{info[2]} {info[1]}`)
	local W = b.W
	local w = W - 40
	local h = (b.H - TOP - 20) / 10
	local rows = {}
	for i = 1, 10 do
		local r = box(b.gui, 20, TOP + (i - 1) * h + 2, w, h - 5, Kit.ROW, 10)
		local color = if i == 1 then Ui.GOLD elseif i == 2 then Color3.fromRGB(215, 225, 240) elseif i == 3 then Color3.fromRGB(230, 150, 90) else Kit.DIM
		text(r, tostring(i), 6, 4, w * 0.11, h - 13, { color = color, max = 32 })
		rows[i] = {
			row = r, name = text(r, "", w * 0.14, 4, w * 0.5, h - 13, { align = "left", max = 30 }),
			score = text(r, "", w * 0.65, 4, w * 0.35 - 12, h - 13, { align = "right", color = color:Lerp(Kit.WHITE, 0.4), max = 30 }),
		}
	end
	local empty = text(b.gui, "The first scores appear here soon", 40, b.H * 0.45, W - 80, 60, { color = Kit.DIM, max = 32 })
	return function()
		local list = (Module.leaders and Module.leaders[id]) or {}
		put(empty, "Visible", #list == 0)
		for i, r in rows do
			local e = list[i]
			put(r.row, "Visible", #list > 0)
			put(r.row, "BackgroundColor3", if e and e.id == Players.LocalPlayer.UserId then MINE else Kit.ROW)
			put(r.name, "Text", if e then Kit.escape(tostring(e.name or "Sailor")) else "")
			put(r.score, "Text", if not e then "" elseif id == "time" then string.format("%.1fh", e.v / 3600) elseif id == "passages" then tostring(math.floor(e.v)) else Format.num(e.v))
		end
	end
end

-- ---------------------------------------------------------------- fishing and pearls
function Kinds.fish(b: any): () -> ()
	local Ctx = b.Ctx
	local shell = Kit.shell(b, "Catches", { "fish" })
	local W = b.W
	local w = W - 40
	local h = (b.H - TOP - 66) / #Config.Fish
	local rows = {}
	for i, f in Config.Fish do
		local color = Ui.TIERS[i + 1]
		local r = box(b.gui, 20, TOP + (i - 1) * h + 2, w, h - 5, Kit.ROW, 10)
		box(r, 0, 0, 10, h - 5, color, 5)
		local name = text(r, "", 22, 4, w * 0.34, h - 13, { align = "left", color = color, max = 32 })
		text(r, odds(f.odds), w * 0.38, 4, w * 0.2, h - 13, { max = 27 })
		local value = text(r, "", w * 0.6, 4, w * 0.21, h - 13, { max = 27 })
		local caught = text(r, "", w * 0.82, 4, w * 0.18 - 12, h - 13, { align = "right", max = 27 })
		rows[i] = function(s: any, st: any)
			local got = s.stats["fish" .. i] or 0
			put(name, "Text", if got > 0 then f.name else "???")
			put(r, "BackgroundTransparency", if got > 0 then 0 else 0.6)
			put(value, "Text", "+" .. Kit.money("fish", f.value * st.fish))
			put(caught, "Text", if got > 0 then "x" .. Format.num(got) else "")
		end
	end
	local foot = text(b.gui, "", 24, b.H - 56, W - 48, 36, { color = Ui.GOLD, max = 30 })
	return function()
		shell()
		local s = Ctx.state
		local st = Core.stats(s, Ctx.rt)
		for _, f in rows do
			f(s, st)
		end
		put(foot, "Text", string.format("🎣 One catch every %.1fs   ", Core.fishTime(s, Ctx.rt)) .. `{Kit.icon("luck")} Fish luck {Kit.mult(st.fishLuck)}`)
	end
end

function Kinds.pearls(b: any): () -> ()
	local Ctx = b.Ctx
	local shell = Kit.shell(b, "Koi Trade", { "fish", "pearls" })
	local W, H = b.W, b.H
	local u = (H - TOP - 24) / 100
	local pw = (W - 48 - 90) / 2
	local a = box(b.gui, 24, TOP + 4 * u, pw, 44 * u, Kit.ROW, 18, 4, Kit.color("fish"))
	text(a, Kit.icon("fish"), 10, 3 * u, pw - 20, 20 * u, { max = 90 })
	local fish = text(a, "", 10, 25 * u, pw - 20, 15 * u, { max = 54 })
	text(b.gui, "→", 24 + pw + 8, TOP + 14 * u, 74, 24 * u, { max = 90, color = Ui.GOLD })
	local c = box(b.gui, W - 24 - pw, TOP + 4 * u, pw, 44 * u, Kit.ROW, 18, 4, Kit.color("pearls"))
	text(c, Kit.icon("pearls"), 10, 3 * u, pw - 20, 20 * u, { max = 90 })
	local pearls = text(c, "", 10, 25 * u, pw - 20, 15 * u, { max = 54, color = Ui.GOLD })
	local note = text(b.gui, "", 24, TOP + 53 * u, W - 48, 17 * u, { max = 30, color = Kit.DIM, wrap = true })
	local go = Kit.button(b.gui, "", 24, TOP + 75 * u, W - 48, 24 * u, Ui.GREEN, function()
		if Core.pearlPreview(Ctx.state, Ctx.rt) >= 1 then
			Ctx.act("pearls")
		end
	end, 60)
	return function()
		shell()
		local s = Ctx.state
		local n = Core.pearlPreview(s, Ctx.rt)
		put(fish, "Text", Format.num(s.cur.fish or 0))
		put(pearls, "Text", "+" .. Format.num(n))
		-- fish needed for one more pearl, from the same square-root rule
		local more = Config.PEARL_COST * ((n + 1) / Core.stats(s, Ctx.rt).pearls) ^ 2
		put(note, "Text", `Trades all your fish. Next pearl at {Kit.money("fish", more)}.`)
		Kit.setButton(go, if n >= 1 then `TRADE FOR {Kit.money("pearls", n)}` else "MORE FISH NEEDED", n >= 1)
	end
end

function Kinds.rite(b: any): () -> ()
	local Ctx = b.Ctx
	local shell = Kit.shell(b, "Echo Rites", { "echoes" })
	local W, H = b.W, b.H
	local u = (H - TOP - 24) / 100
	local w = W - 48
	local done = text(b.gui, "", 24, TOP + u, w, 12 * u, { max = 36 })
	local bar = Kit.bar(b.gui, 24, TOP + 15 * u, w, math.floor(5 * u), Kit.color("echoes"))
	local cells = {}
	local cw = (w - 16) / 2
	for i, stat in { "cash", "echoes" } do
		local c = box(b.gui, 24 + (i - 1) * (cw + 16), TOP + 24 * u, cw, 29 * u, Kit.ROW, 16, 4, Kit.color(stat))
		cells[stat] = text(c, "", 10, 2 * u, cw - 20, 15 * u, { max = 46, color = Ui.GOLD })
		text(c, `{Kit.icon(stat)} {Kit.stat(stat)}`, 10, 18 * u, cw - 20, 9 * u, { max = 30 })
	end
	text(b.gui, "Resets only echoes, this room's board and raised wrecks.", 24, TOP + 56 * u, w, 15 * u, { max = 28, color = Kit.DIM, wrap = true })
	local go = Kit.button(b.gui, "", 24, TOP + 75 * u, w, 24 * u, Ui.GREEN, function()
		local s = Ctx.state
		if s.rites < Config.Rite.max and (s.cur.echoes or 0) >= Core.ritePrice(s) then
			local body = `Your echoes, the {Config.RoomById.echo.name} board and raised wrecks start over. You gain {Kit.mult(Config.Rite.cash)} Cash and {Kit.mult(Config.Rite.echoes)} Echoes forever.`
			menus("confirm", `Echo Rite {s.rites + 1}`, body, function()
				Ctx.act("rite")
			end)
		end
	end, 56)
	return function()
		shell()
		local s = Ctx.state
		local maxed = s.rites >= Config.Rite.max
		put(done, "Text", `Rites performed {s.rites}/{Config.Rite.max}`)
		bar(s.rites / Config.Rite.max)
		for stat, l in cells do
			local k = Config.Rite[stat]
			put(l, "Text", Kit.mult(k ^ s.rites) .. (if maxed then "" else " → " .. Kit.mult(k ^ (s.rites + 1))))
		end
		if maxed then
			Kit.setButton(go, "ALL RITES DONE", false)
		else
			local price = Core.ritePrice(s)
			Kit.setButton(go, `PERFORM  {Kit.money("echoes", price)}`, (s.cur.echoes or 0) >= price)
		end
	end
end

-- ---------------------------------------------------------------- forge gauge and sugar meter
function Kinds.forge(b: any): () -> ()
	local Ctx = b.Ctx
	local shell = Kit.shell(b, "Magma Gauge", { "magma" })
	local W, H = b.W, b.H
	local u = (H - TOP - 24) / 100
	local amount = text(b.gui, "", 24, TOP + 2 * u, W - 48, 22 * u, { max = 76 })
	local bar, back = Kit.bar(b.gui, 30, TOP + 28 * u, W - 60, math.floor(24 * u), Kit.color("magma"))
	Ui.stroke(5, Color3.fromRGB(255, 200, 90)).Parent = back
	local pct = text(back, "", 10, 4 * u, W - 80, 16 * u, { max = 54, z = 3 })
	local rate = text(b.gui, "", 24, TOP + 58 * u, W - 48, 15 * u, { max = 42, color = Ui.GOLD })
	local note = text(b.gui, "", 24, TOP + 79 * u, W - 48, 15 * u, { max = 32, color = Kit.DIM })
	return function()
		shell()
		local s = Ctx.state
		local cap, r = Core.forgeCap(s, Ctx.rt), Core.rate(s, Ctx.rt, "magma")
		local f = math.clamp((s.gauge or 0) / cap, 0, 1)
		put(amount, "Text", `{Format.num(s.gauge or 0)} / {Format.num(cap)}`)
		bar(f)
		put(pct, "Text", if f >= 1 then "FULL!" else `{math.floor(f * 100)}%`)
		put(rate, "Text", `{Kit.icon("magma")} {Format.num(r)}/s` .. (if f < 1 and r > 0 then `   full in {Format.time((cap - s.gauge) / r)}` else ""))
		put(note, "Text", if s.hall.autoMagma then "Auto Collect empties it for you" else "Stand in the glowing ring to collect")
	end
end

function Kinds.works(b: any): () -> ()
	local Ctx = b.Ctx
	local shell = Kit.shell(b, "Sugar Works", { "sugar" })
	local W, H = b.W, b.H
	local u = (H - TOP - 24) / 100
	local rate = text(b.gui, "", 24, TOP + 6 * u, W - 48, 34 * u, { max = 100, color = Kit.color("sugar"):Lerp(Kit.WHITE, 0.35) })
	text(b.gui, `{Kit.icon("sugar")} Sugar per second`, 24, TOP + 42 * u, W - 48, 13 * u, { max = 38 })
	local max = Config.Upgrades.machines.max
	local gap = 12
	local w = (W - 60 - gap * (max - 1)) / max
	local cells = {}
	for i = 1, max do
		local c = box(b.gui, 30 + (i - 1) * (w + gap), TOP + 62 * u, w, 18 * u, Kit.DARK, 12, 3)
		text(c, "⚙️", 4, 2 * u, w - 8, 14 * u, { max = 50 })
		cells[i] = c
	end
	local note = text(b.gui, "", 24, TOP + 84 * u, W - 48, 13 * u, { max = 32, color = Kit.DIM })
	return function()
		shell()
		local s = Ctx.state
		local l = s.lv.machines or 0
		put(rate, "Text", Format.num(Core.rate(s, Ctx.rt, "sugar")))
		for i, c in cells do
			put(c, "BackgroundColor3", if i <= l then Kit.color("sugar") else Kit.DARK)
			put(c, "BackgroundTransparency", if i <= l then 0 else 0.4)
		end
		put(note, "Text", if l >= max then "Every machine is running" else `{l}/{max} machines · the next one makes {Kit.mult(Config.Upgrades.machines.amt)} Sugar`)
	end
end

function Kinds.sign(b: any): () -> ()
	local W, H = b.W, b.H
	box(b.gui, 0, 0, W, H, Ui.NAVY, 26)
	local edge = box(b.gui, 6, 6, W - 12, H - 12, Ui.NAVY, 22, 9, b.accent)
	edge.BackgroundTransparency = 1
	text(b.gui, Kit.escape(b.arg or (b.room and b.room.name) or ""), 30, H * 0.16, W - 60, H * 0.68, { max = 100, color = b.accent:Lerp(Kit.WHITE, 0.5) })
	return function() end
end

return Module
