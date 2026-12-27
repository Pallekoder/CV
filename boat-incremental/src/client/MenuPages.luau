--!strict
-- The menu pages. Each: icon, title, colour, size and build(body, api) -> update(kind), called on "open", "state" and "lite".
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local Art = require(script.Parent:WaitForChild("MenuArt")) :: any
local ShopKit = require(script.Parent:WaitForChild("ShopKit")) :: any
local Config, Core, Format = Kit.Config, Kit.Core, Kit.Format
Art.CREW.abyss = {}
for i, c in ShopKit.Data.Crew do
	Art.CREW.abyss[i] = c.icon
end

type Api = { Ctx: any, close: () -> (), w: number, h: number }
local Pages: { [string]: any } = {}
local WHITE = Color3.new(1, 1, 1)
local DIM = Color3.fromRGB(58, 64, 92)
local RIGHT = { TextXAlignment = Enum.TextXAlignment.Right }
local put, text, box = Kit.put, Kit.text, Kit.box

local function shade(c: Color3, f: number): Color3
	return c:Lerp(Kit.INK, f)
end
-- Flat clickable card, no bounce text of its own.
local function card(parent: Instance, color: Color3, x: number, y: number, w: number, h: number, onClick: () -> ()): any
	local b = Ui.button("", color, onClick, { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), Parent = parent })
	b.UICorner.CornerRadius = UDim.new(0, 14)
	b.Label:Destroy()
	return b
end
-- Column or row of tabs. paint(selected) recolours them.
local function tabs(parent: Instance, list: { { id: string, label: string, color: Color3, x: number, y: number, w: number, h: number } }, pick: (string) -> ()): ((string) -> (), { [string]: any })
	local all: { [string]: any } = {}
	for _, t in list do
		local b = card(parent, t.color, t.x, t.y, t.w, t.h, function()
			pick(t.id)
		end)
		text(b, t.label, 20, 8, 3, t.w - 16, t.h - 6)
		all[t.id] = b
	end
	return function(id: string)
		for _, t in list do
			put(all[t.id], "BackgroundColor3", if t.id == id then t.color else shade(t.color, 0.55))
			put(all[t.id].UIStroke, "Color", if t.id == id then Kit.CREAM else Kit.INK)
		end
	end, all
end

-- ================================================================ map
Pages.Map = { icon = "🗺️", title = "Map", color = Color3.fromRGB(50, 170, 110), w = 920, h = 570 }
function Pages.Map.build(body: any, api: Api)
	local Ctx = api.Ctx
	local listW = api.w - 246
	local tileW, tileH = 148, 84
	local y = 4
	local starts, tiles, heads = {}, {}, {}
	local scroll = Kit.scroll(body, 0, 0, listW, api.h, 0)
	for i, region in Config.Regions do
		starts[i] = y
		local head = box(scroll, Ui.rgb(region.rock), 4, y, 4 * (tileW + 8) - 8, 34, 12, 3)
		text(head, region.name, 24, 12, 3, 240, 28, Kit.LEFT)
		heads[i] = text(head, "", 18, 256, 5, 350, 24, RIGHT)
		y += 42
		local n = 0
		for _, r in Config.Rooms do
			if r.region == i then
				local b = card(scroll, DIM, 4 + n % 4 * (tileW + 8), y + math.floor(n / 4) * (tileH + 8), tileW, tileH, function()
					if Core.roomOpen(Ctx.state, r.id) then
						Ctx.act("teleport", r.id)
						api.close()
					end
				end)
				local pic = text(b, "", 40, 6, 12, 46, 48)
				local name = text(b, r.name, 19, 52, 8, 92, 44)
				local at = text(b, "", 16, 52, 54, 92, 22, { TextColor3 = Kit.CREAM })
				table.insert(tiles, { r = r, b = b, pic = pic, name = name, at = at, color = if r.kind == "boss" then Color3.fromRGB(205, 58, 66) else Ui.rgb(region.rock):Lerp(Ui.rgb(region.accent), 0.3) })
				n += 1
			end
		end
		y += math.ceil(n / 4) * (tileH + 8) + 10
	end
	scroll.CanvasSize = UDim2.fromOffset(0, y)

	local side = box(body, Ui.PANEL, listW + 14, 2, 230, api.h - 4, 18, 3)
	text(side, "Your Route", 28, 10, 8, 210, 34)
	local total = text(side, "", 34, 10, 42, 210, 42, { TextColor3 = Ui.GOLD })
	-- the whole route as a tall column of eight region blocks
	local colH = api.h - 176
	local column = box(side, Kit.DEEP, 34, 96, 30, colH, 15, 3)
	local fills = {}
	for i, region in Config.Regions do
		local y0, y1 = (region.from - 1) / Config.TOTAL, region.to / Config.TOTAL
		local f = box(column, Ui.rgb(region.accent), 0, 0, 30, 10, 10)
		fills[i] = f
		text(side, region.name, 17, 76, 96 + colH * (1 - (y0 + y1) / 2) - 13, 144, 26, Kit.LEFT)
	end
	local pin = text(side, "⛵", 28, 2, 0, 34, 34)
	local back = Ui.button("Return to frontier", Ui.GREEN, function()
		local best = "home"
		for _, r in Config.Rooms do
			if Core.roomOpen(Ctx.state, r.id) then
				best = r.id
			end
		end
		Ctx.act("teleport", best)
		api.close()
	end, { Name = "First", Position = UDim2.fromOffset(12, api.h - 68), Size = UDim2.fromOffset(206, 52), Parent = side })
	local _ = back

	return function(kind: string)
		local s = Ctx.state
		if kind == "open" then
			task.spawn(function() -- start at the region you stand in; CanvasPosition is in screen pixels, so follow the opening zoom
				local i = Core.regionOf(math.max(1, Ctx.where().piece))
				local t = 0
				while t < 0.35 and scroll.Parent do
					scroll.CanvasPosition = Vector2.new(0, (starts[i] - 4) * scroll.AbsoluteSize.X / listW)
					t += task.wait()
				end
			end)
		end
		put(total, "Text", `{s.piece}/{Config.TOTAL}`)
		for i, region in Config.Regions do
			local f = math.clamp((s.piece - region.from + 1) / (region.to - region.from + 1), 0, 1)
			local y0, h = colH * (1 - (region.from - 1) / Config.TOTAL), colH * (region.to - region.from + 1) / Config.TOTAL
			put(fills[i], "Size", UDim2.fromOffset(30, h * f))
			put(fills[i], "Position", UDim2.fromOffset(0, y0 - h * f))
			put(fills[i], "Visible", f > 0)
			local note = ""
			if i > 1 and not s.passed[tostring(i - 1)] and s.piece < region.from then
				note = `🔒 {if s.voyage < i - 1 then `Voyage {i - 1}, then ` else ""}{Config.RoomById["boss" .. (i - 1)].name}`
			elseif s.passed[tostring(i)] then
				note = "✅ Gate open"
			end
			put(heads[i], "Text", note)
		end
		put(pin, "Position", UDim2.fromOffset(0, 96 + colH * (1 - s.piece / Config.TOTAL) - 17))
		for _, t in tiles do
			local open = Core.roomOpen(s, t.r.id)
			put(t.b, "BackgroundColor3", if open then t.color else DIM)
			put(t.pic, "Text", if open then Art.room(t.r) else "🔒")
			put(t.name, "TextColor3", if open then WHITE else Kit.SOFT)
			put(t.at, "Text", if open then "Tap to go" else `Passage {t.r.piece}`)
		end
	end
end

-- ================================================================ crew
Pages.Inventory = { icon = "🎖️", title = "Inventory", color = Color3.fromRGB(50, 110, 230), w = 960, h = 580 }
local lastPool = "harbor"
function Pages.Inventory.build(body: any, api: Api)
	local Ctx = api.Ctx
	local grid = Ui.make("Frame", { Position = UDim2.fromOffset(0, 48), Size = UDim2.fromOffset(api.w, 374), BackgroundTransparency = 1, Parent = body })
	local cells: { any } = {}
	local update: () -> ()
	local paint: (string) -> ()
	local cw, ch = (api.w - 24) / 4, 118
	local bagFace: (() -> ())? = nil
	-- potion bag: choose how many, then use them
	local function drawBag()
		local faces = {}
		for i, item in ShopKit.Data.groups.potion do
			local kind = item.potion
			local color = Ui.rgb(item.colour)
			local f = box(grid, shade(color, 0.45), (i - 1) * (cw + 8), 2, cw, 366, 16, 3)
			f.Name, f.UIStroke.Color = "Potion_" .. kind, color
			local disc = box(f, color, cw / 2 - 54, 14, 108, 108, 54, 4)
			text(disc, item.icon, 70, 17, 17, 74, 74)
			local have = text(f, "", 26, cw - 72, 12, 62, 34, RIGHT)
			text(f, item.name, 25, 8, 128, cw - 16, 32)
			text(f, item.desc, 19, 8, 158, cw - 16, 22, { TextColor3 = Kit.CREAM })
			text(f, `{Config.POTION_TIME // 60} min each`, 16, 8, 179, cw - 16, 19, { TextColor3 = Kit.CREAM })
			local active = text(f, "", 18, 8, 198, cw - 16, 22, { TextColor3 = Color3.fromRGB(160, 255, 170) })
			local amount = 1
			local face: () -> ()
			local function most(): number
				return math.min(Ctx.state.bag[kind] or 0, Core.potionRoom(Ctx.state, kind))
			end
			local function step(d: number)
				amount = math.clamp(amount + d, 1, math.max(1, most()))
				face()
			end
			Ui.button("-", Ui.BLUE, function()
				step(-1)
			end, { Name = "Less", Position = UDim2.fromOffset(12, 222), Size = UDim2.fromOffset(48, 48), Parent = f })
			local count = text(f, "", 32, 64, 224, cw - 184, 44)
			Ui.button("+", Ui.BLUE, function()
				step(1)
			end, { Name = "More", Position = UDim2.fromOffset(cw - 116, 222), Size = UDim2.fromOffset(48, 48), Parent = f })
			Ui.button("Max", Ui.BLUE, function()
				step(999)
			end, { Name = "Most", Position = UDim2.fromOffset(cw - 62, 222), Size = UDim2.fromOffset(52, 48), Parent = f })
			local use = Ui.button("", Ui.GREEN, function()
				if most() >= amount then
					Ctx.act("shop", "use", { kind = kind, n = amount })
					amount = 1
				end
			end, { Name = "Use_" .. kind, Position = UDim2.fromOffset(12, 284), Size = UDim2.fromOffset(cw - 24, 62), Parent = f })
			use.Label.Position, use.Label.Size = UDim2.fromOffset(8, 15), UDim2.new(1, -16, 0, 32)
			face = function()
				local n, room = Ctx.state.bag[kind] or 0, Core.potionRoom(Ctx.state, kind)
				amount = math.clamp(amount, 1, math.max(1, most()))
				put(have, "Text", `x{n}`)
				put(count, "Text", tostring(amount))
				local t = Ctx.state.potions[kind]
				put(active, "Text", if t then `Active {Format.time(t)}` else "")
				put(use, "BackgroundColor3", if most() > 0 then Ui.GREEN else Ui.GREY)
				put(use.Label, "Text", if n == 0 then "None in the bag" elseif room < 1 then "Time is full" else `Use {amount}`)
			end
			table.insert(faces, face)
		end
		bagFace = function()
			for _, fn in faces do
				fn()
			end
		end
		update()
	end
	local function show(id: string)
		lastPool = id
		bagFace = nil
		paint(id)
		grid:ClearAllChildren()
		cells = {}
		if id == "bag" then
			drawBag()
			return
		end
		local ranks: { any } = {}
		if id == "abyss" then
			for i, c in ShopKit.Data.Crew do
				ranks[i] = Config.RankById[c.id]
			end
		else
			ranks = Config.Pools[id].ranks
		end
		for i, r in ranks do
			local color = Ui.TIERS[r.tier]
			local b = card(grid, shade(color, 0.6), (i - 1) % 4 * (cw + 8), math.floor((i - 1) / 4) * (ch + 8) + 2, cw, ch, function()
				if Ctx.state.ranks[r.id] then
					Ctx.act("equip", r.id)
				end
			end)
			b.UIStroke.Color = color
			local disc = box(b, color, 8, 10, 56, 56, 28, 3)
			local pic = text(disc, "", 36, 8, 8, 40, 40)
			local name = text(b, "", 22, 70, 6, cw - 78, 32, { TextColor3 = color:Lerp(WHITE, 0.35), TextXAlignment = Enum.TextXAlignment.Left })
			text(b, if id == "abyss" then `{Kit.short(ShopKit.Data.Crew[i].pct)}%` else Kit.odds(r.odds), 18, 70, 38, 92, 24, Kit.LEFT)
			local n = text(b, "", 18, cw - 66, 38, 56, 24, RIGHT)
			text(b, Kit.statLine(r.stats), 18, 8, 68, cw - 16, 22, { TextColor3 = Kit.CREAM })
			local tag = text(b, "", 18, 8, 91, cw - 16, 22)
			table.insert(cells, { r = r, b = b, pic = pic, name = name, n = n, tag = tag, color = color, disc = disc })
		end
		update()
	end
	local list = {}
	for i, id in Config.PoolOrder do
		table.insert(list, { id = id, label = Config.Pools[id].name, color = ({ Ui.BLUE, Color3.fromRGB(240, 120, 130), Color3.fromRGB(230, 90, 150), Color3.fromRGB(50, 180, 120) })[i], x = (i - 1) * (api.w / 6), y = 2, w = api.w / 6 - 8, h = 38 })
	end
	table.insert(list, { id = "abyss", label = "Abyss Crew", color = Color3.fromRGB(140, 80, 240), x = 4 * (api.w / 6), y = 2, w = api.w / 6 - 8, h = 38 })
	table.insert(list, { id = "bag", label = "🧪 Potions", color = Color3.fromRGB(225, 120, 40), x = 5 * (api.w / 6), y = 2, w = api.w / 6 - 8, h = 38 })
	paint = tabs(body, list, show)
	local foot = box(body, Ui.PANEL, 0, 430, api.w, 60, 16, 3)
	local slotsText = text(foot, "", 23, 10, 6, 88, 48)
	local chips = {}
	for i = 1, 6 do -- one, three from merchants, two from a pass
		local c = box(foot, Kit.DEEP, 104 + (i - 1) * 104, 9, 99, 42, 12, 2)
		chips[i] = { f = c, l = text(c, "", 17, 4, 4, 91, 34) }
	end
	Ui.button("Equip Best", Ui.GREEN, function()
		Ctx.act("equipBest")
	end, { Name = "First", Position = UDim2.fromOffset(api.w - 184, 6), Size = UDim2.fromOffset(174, 48), Parent = foot })
	update = function()
		local s = Ctx.state
		local slots = Ctx.stats().slots
		if bagFace then
			bagFace()
		end
		for _, c in cells do
			local have = s.ranks[c.r.id] or 0
			local on = table.find(s.equip, c.r.id) ~= nil
			put(c.pic, "Text", if have > 0 then Art.crew(c.r.id) else "❔")
			put(c.name, "Text", if have > 0 then c.r.name else "???")
			put(c.n, "Text", if have > 0 then "x" .. Format.num(have) else "")
			put(c.b, "BackgroundColor3", shade(c.color, if on then 0.4 elseif have > 0 then 0.62 else 0.85))
			put(c.disc, "BackgroundColor3", if have > 0 then c.color else DIM)
			put(c.tag, "Text", if on then "✅ On duty" elseif have == 0 then (if lastPool == "abyss" then `Only in the {ShopKit.Data.PACK_NAME}` else "Not recruited yet") elseif #s.equip < slots then "Tap to equip" else "Slots full")
			put(c.tag, "TextColor3", if on then Color3.fromRGB(150, 255, 140) else Kit.SOFT)
		end
		put(slotsText, "Text", `On duty {#s.equip}/{slots}`)
		for i, c in chips do
			local r = s.equip[i] and Config.RankById[s.equip[i]]
			put(c.l, "Text", if r then `{Art.crew(r.id)} {r.name}` elseif i <= slots then "Empty" else "🔒 Berth")
			put(c.f.UIStroke, "Color", if r then Ui.TIERS[r.tier] else Kit.INK)
		end
	end
	show(lastPool)
	return update
end

-- ================================================================ cargo
Pages.Cargo = { icon = "📦", title = "Cargo Log", color = Color3.fromRGB(225, 100, 70), w = 980, h = 580 }
local lastZone: string? = nil
function Pages.Cargo.build(body: any, api: Api)
	local Ctx = api.Ctx
	local side = Kit.scroll(body, 0, 0, 196, api.h, #Config.ZoneOrder * 46 + 6)
	local area = Ui.make("Frame", { Position = UDim2.fromOffset(206, 0), Size = UDim2.fromOffset(api.w - 206, api.h), BackgroundTransparency = 1, Parent = body })
	local roomOf: { [string]: any } = {}
	for _, r in Config.Rooms do
		if r.zone then
			roomOf[r.zone] = r
		end
	end
	local cells: { any } = {}
	local foot: any
	local zone = ""
	local update: () -> ()
	local paint: (string) -> ()
	local cw, ch = math.floor((api.w - 206 - 36) / 5), 216
	local function show(id: string)
		zone, lastZone = id, id
		paint(id)
		area:ClearAllChildren()
		cells = {}
		for i, item in Config.Zones[id].items do
			local color = Ui.TIERS[i]
			local b = box(area, shade(color, 0.65), (i - 1) % 5 * (cw + 8) + 2, math.floor((i - 1) / 5) * (ch + 8) + 2, cw, ch, 16, 3)
			b.UIStroke.Color = color
			local disc = box(b, shade(color, 0.25), cw / 2 - 34, 10, 68, 68, 34, 3)
			local pic = text(disc, "", 44, 10, 10, 48, 48)
			local spark = text(b, "✨", 30, cw - 40, 6, 34, 34)
			local name = text(b, "", 20, 6, 82, cw - 12, 26, { TextColor3 = color:Lerp(WHITE, 0.35) })
			text(b, Kit.odds(item.odds), 17, 6, 107, cw - 12, 21)
			local _, set = Kit.bar(b, color, 10, 133, cw - 20, 20)
			local cash = text(b, "", 18, 4, 158, cw - 8, 24, { TextColor3 = Color3.fromRGB(160, 255, 150) })
			local extra = text(b, "", 18, 4, 183, cw - 8, 24, { TextColor3 = Kit.CREAM })
			table.insert(cells, { i = i, item = item, pic = pic, spark = spark, name = name, set = set, cash = cash, extra = extra, b = b, color = color, disc = disc })
		end
		foot = text(area, "", 23, 0, 452, api.w - 206, 38, { TextColor3 = Ui.GOLD })
		update()
	end
	local list = {}
	local latest = Config.ZoneOrder[1]
	for i, id in Config.ZoneOrder do
		local r = roomOf[id]
		if Core.roomOpen(Ctx.state, r.id) then
			latest = id
		end
		table.insert(list, { id = id, label = Config.Zones[id].name, color = Ui.rgb(Config.Regions[r.region].rock):Lerp(Ui.rgb(Config.Regions[r.region].accent), 0.35), x = 4, y = (i - 1) * 46 + 4, w = 176, h = 38 })
	end
	paint = tabs(side, list, show)
	update = function()
		local s = Ctx.state
		local counts = s.cargo[zone] or {}
		local shinies = 0
		for _, c in cells do
			local n = counts[tostring(c.i)] or 0
			local shiny = s.shiny[c.item.id] == true
			shinies += if shiny then 1 else 0
			local level = Core.cargoLevel(n)
			local known = n > 0 or shiny
			put(c.pic, "Text", if known then Art.CARGO[zone][c.i] else "❔")
			put(c.name, "Text", if known then c.item.name else "???")
			put(c.spark, "Visible", shiny)
			put(c.b, "BackgroundColor3", shade(c.color, if known then 0.65 else 0.87))
			put(c.disc, "BackgroundColor3", if known then shade(c.color, 0.25) else DIM)
			if level >= Config.CARGO_MAX then
				c.set(1, `MAX  ({Format.num(n)})`)
			else
				local from, to = level * (level + 1) / 2, Core.cargoNext(level)
				c.set((n - from) / (to - from), if known then `Lv {level}  {Format.num(n)}/{to}` else "")
			end
			local l = math.max(1, level) -- before the first copy, show what level 1 gives
			put(c.cash, "Text", `+{Kit.short(c.item.cash * l)}x {Kit.statIcon("cash")}`)
			put(c.extra, "Text", if c.item.side then `+{Kit.short(c.item.sideAmt * l)}x {Kit.statIcon(c.item.side)}` else "")
			put(c.cash, "TextTransparency", if level > 0 then 0 else 0.5)
			put(c.extra, "TextTransparency", if level > 0 then 0 else 0.5)
		end
		put(foot, "Text", `Zone total  {Kit.statLine(Core.zoneBuffs(s, zone))}      ✨ {shinies}/{#cells}`)
	end
	show(lastZone or latest)
	return update
end

-- ================================================================ profile
Pages.Profile = { icon = "🧑‍✈️", title = "Captain's Profile", color = Color3.fromRGB(140, 90, 230), w = 940, h = 570 }
local STATS = {
	"cash", "cashSpeed", "luck", "crates", "salvageSpeed", "shiny", "rankLuck", "rankSpeed", "damage", "fuel", "gems", "gemGrow", "bubbles",
	"fish", "fishSpeed", "fishLuck", "pearls", "magma", "sugar", "echoes", "hearts", "slots", "walk", "range",
}
local PLAIN = { hearts = true, slots = true, walk = true, range = true } -- counts, not multipliers
function Pages.Profile.build(body: any, api: Api)
	local Ctx = api.Ctx
	local Boat: any = nil
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local module = shared and shared:FindFirstChild("BoatBuilder")
	if module then
		local ok, m = pcall(require, module)
		Boat = if ok then m else nil
	end
	local me = box(body, Ui.PANEL, 0, 2, 272, api.h - 4, 18, 3)
	local ring = box(me, Ui.GOLD, 78, 14, 116, 116, 58, 4)
	local glass = box(ring, Color3.fromRGB(120, 205, 255), 10, 10, 96, 96, 48, 3)
	text(glass, "🧑‍✈️", 66, 14, 14, 68, 68)
	Kit.headshot(glass, 48)
	text(me, Ctx.player.DisplayName, 28, 10, 136, 252, 34, { RichText = false })
	local rank = text(me, "", 21, 10, 170, 252, 26)
	local boatBox = box(me, Kit.DEEP, 12, 208, 248, 116, 14, 2)
	text(boatBox, "Your boat", 17, 8, 6, 232, 20, { TextColor3 = Kit.SOFT })
	local boat = text(boatBox, "", 26, 8, 28, 232, 42, { TextColor3 = Ui.GOLD })
	local _, stage = Kit.bar(boatBox, Ui.TEAL, 14, 80, 220, 24)
	local voyage = text(me, "", 24, 10, 336, 252, 32)
	local rites = text(me, "", 20, 10, 372, 252, 28, { TextColor3 = Kit.SOFT })

	local scrollH = api.h - 4
	text(body, "Your boosts", 25, 288, 0, 320, 32)
	local boosts = Kit.scroll(body, 288, 36, 330, scrollH - 34, 0)
	local rows = {}
	for _, stat in STATS do
		local f = box(boosts, Ui.PANEL, 3, 0, 310, 34, 10, 2)
		text(f, Kit.statIcon(stat), 22, 8, 4, 28, 26)
		text(f, Kit.statName(stat), 20, 44, 4, 146, 26, Kit.LEFT)
		rows[stat] = { f = f, v = text(f, "", 21, 190, 4, 110, 26, { TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Ui.GOLD }) }
	end
	text(body, "Logbook", 25, 632, 0, 270, 32)
	local totals = {}
	for i, t in { { "⏱️", "Time" }, { "💵", "Cash earned" }, { "🛟", "Best passage" }, { "🎲", "Crew rolled" }, { "📦", "Crates" }, { "✨", "Shinies" }, { "🎣", "Catches" }, { "💀", "Guardians" }, { "🐡", "Puffer wins" } } do
		local f = box(body, Ui.PANEL, 632, 38 + (i - 1) * 48, 270, 40, 12, 2)
		text(f, t[1], 24, 8, 5, 30, 30)
		text(f, t[2], 20, 46, 6, 112, 28, Kit.LEFT)
		totals[i] = text(f, "", 21, 158, 6, 102, 28, RIGHT)
	end
	return function()
		local s = Ctx.state
		local st = Ctx.stats()
		local r = s.equip[1] and Config.RankById[s.equip[1]]
		put(rank, "Text", if r then `{Art.crew(r.id)} {r.name}` else "No crew rank yet")
		put(rank, "TextColor3", if r then Ui.TIERS[r.tier] else Kit.SOFT)
		local n = Core.boatStage(s.maxPiece)
		put(boat, "Text", if Boat and Boat.name then Boat.name(n) else Config.Regions[Core.regionOf(math.max(1, s.maxPiece))].boat)
		stage(n / 24, `Upgrade {n}/24`)
		put(voyage, "Text", `⛵ Voyage {s.voyage}/{#Config.Voyages}`)
		put(rites, "Text", if s.rites > 0 then `🕯️ Echo Rites {s.rites}/{Config.Rite.max}` else "")
		local y = 3
		for _, stat in STATS do
			local row = rows[stat]
			-- hide boosts for things not met yet
			local seen = st[stat] ~= Config.StatBase[stat] or stat == "cash" or stat == "luck" or PLAIN[stat] == true
			put(row.f, "Visible", seen)
			if seen then
				put(row.f, "Position", UDim2.fromOffset(3, y))
				put(row.v, "Text", if PLAIN[stat] then Format.num(st[stat]) else Kit.mult(st[stat]))
				y += 40
			end
		end
		put(boosts, "CanvasSize", UDim2.fromOffset(0, y + 4))
		local t = s.stats
		for i, v in { Format.time(t.time or 0), Format.num(t.cash or 0), `{s.maxPiece}/{Config.TOTAL}`, Format.num(t.rankRolls or 0), Format.num(t.crates or 0), Format.num(t.shinies or 0), Format.num(t.catches or 0), Format.num(t.bossWins or 0), Format.num(t.denWins or 0) } do
			put(totals[i], "Text", v)
		end
	end
end

-- ================================================================ settings
Pages.Settings = { icon = "⚙️", title = "Settings", color = Color3.fromRGB(115, 126, 155), w = 620, h = 500 }
function Pages.Settings.build(body: any, api: Api)
	local Ctx = api.Ctx
	local rows = {}
	for i, r in {
		{ "sound", "🔊", "Sound effects", "Splashes, coins and cannon fire" }, { "music", "🎵", "Music", "Background tunes" },
		{ "otherBoats", "🚤", "Other boats", "Show other captains' boats" },
		{ "autoPassage", "⛵", "Auto passage", "After your first voyage, or with Auto Captain" }, { "autoRoll", "🎲", "Auto roll", `Unlocks at the {Config.RoomById.ranks1.name}` },
	} do
		local key: any = r[1]
		local can = if key == "autoPassage" then Kit.canAuto elseif key == "autoRoll" then Kit.canRoll else nil
		local f = box(body, Ui.PANEL, 2, (i - 1) * 80 + 4, api.w - 4, 70, 16, 3)
		text(f, r[2], 38, 12, 12, 46, 46)
		text(f, r[3], 26, 72, 6, 320, 32, Kit.LEFT)
		text(f, r[4], 18, 72, 38, 320, 24, { TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Kit.SOFT })
		local b, knob, label
		local function face()
			local ok = not can or can(Ctx.state)
			local on = ok and Kit.setting(Ctx, key)
			put(b, "BackgroundColor3", if on then Ui.GREEN elseif ok then Ui.RED else Ui.GREY)
			put(label, "Text", if not ok then "🔒" elseif on then "ON" else "OFF")
			put(label, "Position", UDim2.fromOffset(if on then 12 else 54, 6))
			put(knob, "Position", UDim2.fromOffset(if on then 78 else 4, 4))
		end
		b = card(f, Ui.GREY, api.w - 146, 12, 124, 46, function()
			if not can or can(Ctx.state) then
				Kit.flip(Ctx, key)
				face()
			end
		end)
		b.UICorner.CornerRadius = UDim.new(0, 23)
		if i == 1 then
			b.Name = "First"
		end
		knob = box(b, Kit.CREAM, 4, 4, 38, 38, 19, 3)
		label = text(b, "", 24, 12, 6, 58, 34)
		table.insert(rows, face)
	end
	return function()
		for _, face in rows do
			face()
		end
	end
end

-- ================================================================ shop
Pages.Shop = require(script.Parent:WaitForChild("ShopPage")) :: any
for name, page in require(script.Parent:WaitForChild("ShopOffer")) :: any do
	Pages[name] = page
end

-- ================================================================ milestones
Pages.Milestones = { icon = "🏅", title = "Milestones", color = Color3.fromRGB(35, 165, 180), w = 880, h = 570 }
function Pages.Milestones.build(body: any, api: Api)
	local Ctx = api.Ctx
	local count = text(body, "", 24, 0, 2, 420, 40, Kit.LEFT)
	local allBtn = Ui.button("Claim all", Ui.GREEN, function()
		local n = 0
		for _, m in Config.Miles do
			if Kit.mileReady(Ctx, m) and n < 20 then -- stay well inside the server's request budget
				n += 1
				Ctx.act("mile", m.id)
			end
		end
	end, { Name = "First", Position = UDim2.fromOffset(api.w - 182, 0), Size = UDim2.fromOffset(180, 44), Parent = body })
	local scroll = Kit.scroll(body, 0, 52, api.w, api.h - 52, 0)
	local cells: { any } = {}
	local cw = (api.w - 32) / 2
	for _, m in Config.Miles do
		local f = box(scroll, Ui.PANEL, 0, 0, cw, 76, 16, 3)
		text(f, m.name, 22, 14, 5, cw - 150, 30, Kit.LEFT)
		local _, set = Kit.bar(f, Ui.TEAL, 14, 42, cw - 150, 22)
		local b = Ui.button("", Ui.GREY, function()
			if Kit.mileReady(Ctx, m) then
				Ctx.act("mile", m.id)
			end
		end, { Position = UDim2.fromOffset(cw - 122, 14), Size = UDim2.fromOffset(110, 48), Parent = f })
		b.Label.Position, b.Label.Size = UDim2.fromOffset(4, 12), UDim2.new(1, -8, 0, 24) -- one line high, so it shrinks instead of wrapping
		table.insert(cells, { m = m, f = f, set = set, b = b, order = #cells })
	end
	local rank: { [string]: number } = {}
	local function sort() -- ready first, then unfinished, claimed last
		for _, c in cells do
			rank[c.m.id] = if Ctx.state.miles[c.m.id] then 2 elseif Kit.mileReady(Ctx, c.m) then 0 else 1
		end
		table.sort(cells, function(a, b)
			local ra, rb = rank[a.m.id], rank[b.m.id]
			return if ra == rb then a.order < b.order else ra < rb
		end)
		for i, c in cells do
			c.f.Position = UDim2.fromOffset((i - 1) % 2 * (cw + 10) + 4, math.floor((i - 1) / 2) * 86 + 4)
		end
		scroll.CanvasSize = UDim2.fromOffset(0, math.ceil(#cells / 2) * 86 + 6)
	end
	return function(kind: string)
		if kind == "lite" then
			return
		elseif kind == "open" then
			sort() -- only on opening, so cards never jump under a finger
		end
		local done, ready = 0, 0
		for _, c in cells do
			local got = Ctx.state.miles[c.m.id] == true
			local ok = Kit.mileReady(Ctx, c.m)
			done += if got then 1 else 0
			ready += if ok then 1 else 0
			local v = Core.mileValue(Ctx.state, c.m.stat)
			c.set(v / c.m.goal, `{Format.num(math.min(v, c.m.goal))}/{Format.num(c.m.goal)}`)
			put(c.b, "BackgroundColor3", if ok then Ui.GREEN elseif got then shade(Ui.TEAL, 0.55) else Ui.GREY)
			put(c.b.Label, "Text", if got then "✅ Done" else `{if ok then "Claim " else ""}{c.m.stars} {Config.Currencies.stars.icon}`)
			put(c.f, "BackgroundColor3", if ok then Color3.fromRGB(40, 104, 92) else Ui.PANEL)
			put(c.f.UIStroke, "Color", if ok then Ui.GOLD else Kit.INK)
		end
		put(count, "Text", `{done}/{#cells} claimed`)
		put(allBtn, "BackgroundColor3", if ready > 0 then Ui.GREEN else Ui.GREY)
	end
end

-- ================================================================ gifts
Pages.Gifts = { icon = "🎁", title = "Playtime Gifts", color = Color3.fromRGB(230, 70, 130), w = 760, h = 560 }
function Pages.Gifts.build(body: any, api: Api)
	local Ctx = api.Ctx
	text(body, "Keep sailing to unwrap them all. New gifts every time you join!", 21, 0, 2, api.w, 30, { TextColor3 = Kit.SOFT })
	local cells = {}
	local cw, ch = (api.w - 24) / 3, 208
	for i, g in Config.Gifts do
		local icon, what = Kit.giftText(g)
		local b = card(body, Ui.PANEL, (i - 1) % 3 * (cw + 12), math.floor((i - 1) / 3) * (ch + 12) + 40, cw, ch, function()
			if not Ctx.state.gifts[tostring(i)] and Ctx.state.session >= g.at then
				Ctx.act("gift", i)
			end
		end)
		if i == 1 then
			b.Name = "First"
		end
		-- the parcel: ribbon cross behind the picture
		local ribbon = Ui.make("Frame", { Position = UDim2.fromOffset(cw / 2 - 9, 0), Size = UDim2.new(0, 18, 1, 0), BackgroundColor3 = WHITE, BackgroundTransparency = 0.75, Parent = b })
		local ribbon2 = Ui.make("Frame", { Position = UDim2.fromOffset(0, 56), Size = UDim2.new(1, 0, 0, 18), BackgroundColor3 = WHITE, BackgroundTransparency = 0.75, Parent = b })
		local disc = box(b, Kit.CREAM, cw / 2 - 44, 21, 88, 88, 44, 4)
		local pic = text(disc, icon, 56, 14, 14, 60, 60)
		text(b, what, 24, 8, 114, cw - 16, 32)
		local _, set = Kit.bar(b, Ui.GOLD, 18, 156, cw - 36, 34)
		table.insert(cells, { g = g, b = b, set = set, pic = pic, icon = icon, ribbons = { ribbon, ribbon2 } })
	end
	return function()
		for i, c in cells do
			local got = Ctx.state.gifts[tostring(i)] == true
			local left = c.g.at - Ctx.state.session
			local ready = not got and left <= 0
			put(c.b, "BackgroundColor3", if got then DIM elseif ready then Color3.fromRGB(240, 80, 140) else Color3.fromRGB(120, 62, 130))
			put(c.b.UIStroke, "Color", if ready then Ui.GOLD else Kit.INK)
			put(c.pic, "Text", if got then "✅" else c.icon)
			for _, r in c.ribbons do
				put(r, "Visible", not got)
			end
			c.set(if got then 0 else Ctx.state.session / c.g.at, if got then "Opened" elseif ready then "OPEN ME!" else Format.time(math.ceil(left)))
		end
	end
end

return Pages
