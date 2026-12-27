--!strict
-- The shop window: one long page with featured bundle, VIP, Abyss Pack, passes, potions, cash and codes.
local Players = game:GetService("Players")
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local ShopKit = require(script.Parent:WaitForChild("ShopKit")) :: any
local Data = ShopKit.Data
local Core, Config, Format = Kit.Core, Kit.Config, Kit.Format
local put, text, box = Kit.put, Kit.text, Kit.box

local WHITE = Color3.new(1, 1, 1)
local LEFT = Enum.TextXAlignment.Left
local Page = { icon = "🛒", title = "Shop", color = Color3.fromRGB(232, 58, 72), w = 820, h = 610 }

-- Bright card: colour, soft vertical shade, light edge along the top.
local function card(parent: Instance, color: Color3, x: number, y: number, w: number, h: number): any
	local f = box(parent, color, x, y, w, h, 16, 3)
	Ui.make("UIGradient", { Rotation = 78, Color = ColorSequence.new(WHITE, Color3.fromRGB(176, 176, 202)), Parent = f })
	box(f, WHITE, 12, 4, w - 24, 4, 2).BackgroundTransparency = 0.55
	return f
end
-- Second picture that peeks out from behind the first.
local EXTRA: { [string]: string } = {
	cash2 = "🪙", luck2 = "🎲", autoCaptain = "🧑‍✈️", crew2 = "🌙", winch2 = "📦", res2 = "🐟", engine = "💨", goldBoat = "✨",
	bundleTide = "💵", bundleDeep = "🧪", bundleWatch = "👑", cashS = "🪙", cashM = "🪙", cashL = "💵",
}
-- Round picture with an optional corner badge.
local function art(parent: Instance, icon: string, color: Color3, x: number, y: number, d: number, badge: string?, extra: string?)
	local ring = box(parent, WHITE, x, y, d, d, d / 2, 3)
	local glass = box(ring, color:Lerp(Kit.INK, 0.35), 5, 5, d - 10, d - 10, d / 2)
	Ui.make("UIGradient", { Rotation = 90, Color = ColorSequence.new(WHITE, Color3.fromRGB(120, 120, 150)), Parent = glass })
	if extra then
		text(ring, extra, math.floor(d * 0.44), -d * 0.06, -d * 0.04, d * 0.46, d * 0.46).Rotation = -14
	end
	text(ring, icon, math.floor(d * 0.62), d * 0.19, d * 0.19, d * 0.66, d * 0.66)
	if badge then
		local w = 22 + #badge * 11
		local tag = box(ring, Ui.RED, d - w + 10, d - 26, w, 30, 10, 3)
		tag.Rotation = -6
		text(tag, badge, 22, 4, 3, w - 8, 24)
	end
end
local function badgeOf(item: any): string?
	if item.key == "autoCaptain" then
		return "AUTO"
	elseif item.flat then
		return "+" .. item.flat.slots
	end
	local best = item.winch or item.sail or 1
	for _, v in item.stats or {} do
		best = math.max(best, v)
	end
	return Kit.mult(best)
end

function Page.build(body: any, api: any): (string) -> ()
	local Ctx = api.Ctx
	local faces: { () -> () } = {}
	local function add(fn: () -> ())
		table.insert(faces, fn)
	end
	local overlay: any = nil
	local pick: (any) -> ()
	local refresh: () -> ()

	-- ------------------------------------------------------------ header: Robux / stars switch and star balance
	local pill = Ui.button("", Kit.DEEP, function()
		ShopKit.stars = not ShopKit.stars
		refresh()
	end, { Name = "First", Position = UDim2.fromOffset(Page.w - 366, 3), Size = UDim2.fromOffset(300, 38), Parent = api.frame })
	pill.Label:Destroy()
	pill.UIGradient:Destroy()
	pill.UICorner.CornerRadius = UDim.new(0, 19)
	local robuxText = text(pill, "R$ Robux", 21, 12, 6, 92, 26)
	local rail = box(pill, Ui.GREEN, 112, 7, 54, 24, 12, 2)
	local knob = box(rail, WHITE, 2, 2, 20, 20, 10, 2)
	local starText = text(pill, "", 21, 176, 6, 112, 26)
	add(function()
		local on = ShopKit.stars
		put(rail, "BackgroundColor3", if on then Kit.PURPLE else Ui.GREEN)
		put(knob, "Position", UDim2.fromOffset(if on then 32 else 2, 2))
		put(robuxText, "TextTransparency", if on then 0.5 else 0)
		put(starText, "Text", `{ShopKit.STAR} {Format.num(math.floor(Ctx.cur("stars")))}`)
	end)

	-- ------------------------------------------------------------ stacked sections
	local W = api.w - 22
	local scroll = Kit.scroll(body, 0, 0, api.w, api.h, 0)
	local sections: { { f: any, h: number } } = {}
	local function section(title: string?, h: number): any
		local top = if title then 34 else 0
		local f = Ui.make("Frame", { Name = title or "Featured", Size = UDim2.fromOffset(W, h + top), BackgroundTransparency = 1, Parent = scroll })
		if title then
			local half = 46 + #title * 6
			text(f, title, 23, W / 2 - 150, 1, 300, 28)
			for _, x in { 8, W / 2 + half } do
				box(f, Color3.fromRGB(92, 112, 178), x, 14, W / 2 - half - 8, 3, 1)
			end
		end
		table.insert(sections, { f = f, h = h + top })
		return if title then Ui.make("Frame", { Position = UDim2.fromOffset(0, top), Size = UDim2.fromOffset(W, h), BackgroundTransparency = 1, Parent = f }) else f
	end
	local function stack()
		local y = 6
		for _, s in sections do
			if s.f.Visible then
				put(s.f, "Position", UDim2.fromOffset(6, y))
				y += s.h + 12
			end
		end
		put(scroll, "CanvasSize", UDim2.fromOffset(0, y + 6))
	end
	-- price button with its gift button to the right
	local function offer(parent: Instance, item: any, x: number, y: number, w: number, h: number, prefix: string?)
		local _, face = ShopKit.priceButton(Ctx, parent, item, x, y, w - h - 8, h, prefix)
		add(face)
		add(ShopKit.giftButton(parent, item, x + w - h, y, h, pick))
	end

	pick = function(item: any)
		if overlay then
			overlay:Destroy()
		end
		local dim = Ui.make("TextButton", { Name = "GiftPicker", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Kit.INK, BackgroundTransparency = 0.25, AutoButtonColor = false, ZIndex = 5, Parent = body })
		overlay = dim
		local function shut()
			if overlay == dim then
				overlay = nil
			end
			dim:Destroy()
		end
		dim.Activated:Connect(shut)
		local f = box(dim, Ui.PANEL, api.w / 2 - 230, 18, 460, api.h - 40, 20, 4, "TextButton")
		f.AutoButtonColor, f.UIStroke.Color = false, Kit.CREAM
		text(f, `🎁 Gift {item.name}`, 28, 16, 12, 370, 34, Kit.LEFT)
		Ui.button("X", Ui.RED, shut, { Name = "GiftClose", Position = UDim2.fromOffset(406, 10), Size = UDim2.fromOffset(42, 40), Parent = f })
		text(f, `Pick a captain on this server. If they leave before it arrives, {item.name} becomes yours{if item.kind == "pass" then ", or potions of the same worth if you own it already" else ""}.`, 17, 16, 50, 428, 42, { TextColor3 = Kit.SOFT, TextXAlignment = LEFT })
		local list = {}
		for _, p in Players:GetPlayers() do
			if p ~= Ctx.player then
				table.insert(list, p)
			end
		end
		local rows = Kit.scroll(f, 12, 100, 436, api.h - 152, #list * 54 + 6)
		if #list == 0 then
			text(f, "No other captains here right now", 23, 30, 200, 400, 40)
		end
		for i, p in list do
			local b = Ui.button("", Kit.DEEP, function()
				ShopKit.buy(Ctx, item, p.UserId)
				shut()
			end, { Name = "GiftTo", Position = UDim2.fromOffset(4, (i - 1) * 54 + 4), Size = UDim2.fromOffset(414, 46), Parent = rows })
			b.Label:Destroy()
			text(b, "🧑‍✈️", 28, 10, 7, 32, 32)
			text(b, p.DisplayName, 22, 52, 9, 240, 28, { RichText = false, TextXAlignment = LEFT })
			local price = ShopKit.price(item, true)
			text(b, if ShopKit.stars then `{item.stars} {ShopKit.STAR}` else `R$ {price}`, 22, 296, 9, 106, 28, { TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Color3.fromRGB(150, 255, 140) })
		end
	end

	-- ------------------------------------------------------------ featured bundle (rebuilt when it rotates)
	local featured = section(nil, 184)
	local shown: any = nil
	local bundleFaces: { () -> () } = {}
	local function drawBundle()
		local item, left = Data.bundleAt(ShopKit.now(Ctx))
		if item ~= shown then
			shown = item
			featured:ClearAllChildren()
			bundleFaces = {}
			local c = card(featured, Ui.rgb(item.colour), 0, 0, W, 184)
			art(c, item.icon, Color3.fromRGB(255, 190, 40), 24, 26, 132, nil, EXTRA[item.key])
			text(c, `{item.name} Bundle`, 34, 176, 10, 350, 40, { TextXAlignment = LEFT, TextColor3 = Color3.fromRGB(255, 236, 140) })
			local step = math.min(26, 100 / #item.gives)
			local lines = {}
			for i, part in item.gives do
				lines[i] = text(c, "", 19, 178, 48 + (i - 1) * step, 350, step - 1, Kit.LEFT)
			end
			local clock = text(c, "", 18, 178, 152, 350, 22, { TextXAlignment = LEFT, TextColor3 = Kit.CREAM })
			local tag = box(c, Ui.RED, W - 218, -4, 196, 38, 10, 3)
			local tagText = text(tag, "", 24, 8, 5, 180, 28)
			local old = text(c, "", 24, W - 218, 48, 196, 30, { TextColor3 = Color3.fromRGB(255, 190, 200) })
			local _, face = ShopKit.priceButton(Ctx, c, item, W - 218, 110, 140, 50)
			local giftFace = ShopKit.giftButton(c, item, W - 72, 110, 50, pick)
			bundleFaces = { face, giftFace, function()
				for i, part in item.gives do
					local icon, what = ShopKit.partText(Ctx, part.key)
					put(lines[i], "Text", `{icon}  {what}`)
				end
				local save = ShopKit.saving(item)
				put(tag, "Visible", save > 0)
				put(tagText, "Text", `SAVE {save}%`)
				put(old, "Text", if save > 0 then `<s>R$ {ShopKit.worth(item)}</s>` else "")
				local _, stay = Data.bundleAt(ShopKit.now(Ctx))
				put(clock, "Text", `Next bundle in {ShopKit.long(stay)}`)
			end }
		end
		local _ = left
		for _, fn in bundleFaces do
			fn()
		end
	end
	add(drawBundle)

	-- ------------------------------------------------------------ VIP: three ways to get it
	local vip = card(section("VIP", 184), Ui.rgb(Data.byKey.vip.colour), 0, 0, W, 184)
	text(vip, "👑", 104, 26, 6, 130, 112)
	local plate = box(vip, Color3.fromRGB(120, 70, 10), 40, 118, 102, 46, 14, 3)
	text(plate, "VIP", 38, 6, 4, 90, 38, { TextColor3 = Color3.fromRGB(255, 226, 110) })
	local v = Data.byKey.vip
	for i, line in { `💵  {Kit.mult(v.stats.cash)} Cash`, `🍀  +{math.floor((v.stats.luck - 1) * 100 + 0.5)}% Luck`, `👟  +{v.flat.walk} walk speed`, "🏷️  Gold [VIP] by your name" } do
		text(vip, line, 20, 178, 12 + (i - 1) * 32, 226, 28, Kit.LEFT)
	end
	local vipLeft = text(vip, "", 19, 178, 148, 226, 26, { TextXAlignment = LEFT, TextColor3 = Color3.fromRGB(80, 44, 4) })
	vipLeft:FindFirstChildOfClass("UIStroke"):Destroy()
	for i, key in { "vip7", "vip30", "vip" } do
		local item = Data.byKey[key]
		offer(vip, item, W - 344, 14 + (i - 1) * 54, 324, 46, if item.days then `{item.days} days` else "Forever")
	end
	add(function()
		local s = Ctx.state
		local left = s.vipUntil - ShopKit.now(Ctx)
		put(vipLeft, "Text", if Core.hasPass(s, "vip") then "Yours forever" elseif left > 0 then `Active for {ShopKit.long(left)}` else "")
	end)

	-- ------------------------------------------------------------ Abyss Pack: true odds of every title
	local packBody = section(Data.PACK_NAME, 300)
	local packFrame = packBody.Parent
	local pack = card(packBody, Color3.fromRGB(78, 34, 168), 0, 0, W, 300)
	pack.UIGradient.Rotation = 35
	pack.UIGradient.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, WHITE), ColorSequenceKeypoint.new(0.55, Color3.fromRGB(70, 60, 110)), ColorSequenceKeypoint.new(1, Color3.fromRGB(40, 36, 60)) })
	pack.UIStroke.Color = Color3.fromRGB(150, 96, 255)
	text(pack, "5 exclusive crew", 19, 16, 14, 180, 26, { TextXAlignment = LEFT, TextColor3 = Color3.fromRGB(214, 180, 255) })
	text(pack, `🌀 {Data.PACK_NAME}`, 36, 200, 8, W - 400, 42)
	text(pack, "RAREST", 20, W - 160, 14, 146, 26, { TextColor3 = Ui.GOLD })
	local cw = (W - 24) / 5
	for i, c in Data.Crew do
		local color = Ui.TIERS[c.tier]
		local cell = Ui.make("Frame", { Position = UDim2.fromOffset(12 + (i - 1) * cw, 52), Size = UDim2.fromOffset(cw - 6, 156), BackgroundColor3 = Kit.INK, BackgroundTransparency = 0.45, Parent = pack }, { Ui.corner(12) })
		if i == #Data.Crew then
			Ui.stroke(3, WHITE).Parent = cell
		end
		text(cell, c.icon, 34, cw / 2 - 23, 5, 40, 38)
		text(cell, `[{c.name}]`, 18, 4, 44, cw - 14, 38, { TextColor3 = color:Lerp(WHITE, 0.25) })
		text(cell, (string.gsub(Kit.statLine(c.stats), " (%D)", "\u{A0}%1")), 16, 4, 83, cw - 14, 36, { TextColor3 = Kit.CREAM })
		text(cell, `{Kit.short(c.pct)}%`, 28, 4, 121, cw - 14, 32)
	end
	local dups = {}
	for i, c in Data.Crew do
		dups[i] = tostring(c.dup)
	end
	text(pack, `One of these in every pack. A copy you already have pays {table.concat(dups, " / ")} {ShopKit.STAR}`, 17, 14, 212, W - 28, 22, { TextColor3 = Color3.fromRGB(214, 200, 255) })
	for i, item in Data.groups.pack do
		offer(pack, item, 14 + (i - 1) * ((W - 28) / 3), 240, (W - 28) / 3 - 10, 46, `x{item.packs}`)
	end

	-- ------------------------------------------------------------ passes: wide, six halves, wide
	local passes = section("Passes", 146 + 3 * 154 + 142)
	local half = (W - 12) / 2
	for i, item in Data.groups.pass do
		local wide = i == 1 or i == #Data.groups.pass
		local y = if i == 1 then 0 else 146 + math.floor((i - 2) / 2) * 154
		local x, w, h = if wide or i % 2 == 0 then 0 else half + 12, if wide then W else half, if wide then 134 else 142
		local c = card(passes, Ui.rgb(item.colour), x, y, w, h)
		local d = if wide then 102 else 88
		art(c, item.icon, Ui.rgb(item.colour), if wide then 26 else 14, if wide then 15 else 16, d, badgeOf(item), EXTRA[item.key])
		local tx = if wide then 156 else 118
		text(c, item.name, if wide then 34 else 24, tx, if wide then 14 else 10, if wide then 370 else w - tx - 12, if wide then 40 else 30, Kit.LEFT)
		text(c, item.desc, if wide then 21 else 17, tx, if wide then 58 else 40, if wide then 350 else w - tx - 14, if wide then 56 else 42, { TextXAlignment = LEFT, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = Kit.CREAM })
		local bw = if wide then 220 else w - tx - 14
		offer(c, item, w - bw - 14, h - 56, bw, 44)
		local tag = box(c, ShopKit.OWNED, if wide then w - 128 else 14, if wide then -6 else h - 36, if wide then 112 else 88, if wide then 32 else 28, 10, 3)
		text(tag, "✅ Owned", if wide then 19 else 16, 4, if wide then 4 else 2, (if wide then 112 else 88) - 8, 24)
		add(function()
			put(tag, "Visible", Core.hasPass(Ctx.state, item.key))
		end)
	end

	-- ------------------------------------------------------------ potions
	local potions = section("Potions", 236)
	local pw = (W - 36) / 4
	for i, item in Data.groups.potion do
		local c = card(potions, Ui.rgb(item.colour), (i - 1) * (pw + 12), 0, pw, 236)
		art(c, item.icon, Ui.rgb(item.colour), pw / 2 - 42, 14, 84, `x{item.count}`)
		text(c, item.name, 22, 6, 106, pw - 12, 28)
		text(c, item.desc, 18, 6, 134, pw - 12, 22, { TextColor3 = Kit.CREAM })
		text(c, `{Config.POTION_TIME // 60} min each`, 16, 8, 156, pw - 16, 20, { TextColor3 = Kit.CREAM })
		local have = text(c, "", 17, 4, 10, 54, 40)
		add(function()
			local n = Ctx.state.bag[item.potion] or 0
			put(have, "Text", if n > 0 then `{n} in bag` else "")
		end)
		offer(c, item, 10, 182, pw - 20, 44)
	end

	-- ------------------------------------------------------------ cash, three growing cards
	local cash = section("Cash", 232)
	local kw = (W - 24) / 3
	for i, item in Data.groups.cash do
		local h = 192 + i * 13
		local c = card(cash, Ui.rgb(item.colour), (i - 1) * (kw + 12), 232 - h, kw, h)
		for k = 1, i do -- the bigger the pack, the more coins around it
			local side = if k % 2 == 0 then 1 else -1
			text(c, EXTRA[item.key], 24 + i * 5, kw / 2 - 20 + side * (46 + k * 9), 22 + k * 12, 40, 40).Rotation = side * 12
		end
		text(c, item.icon, 48 + i * 7, kw / 2 - 40, 10, 80, h - 142)
		text(c, item.name, 23, 8, h - 132, kw - 16, 28)
		local amount = text(c, "", 26, 8, h - 105, kw - 16, 30, { TextColor3 = Color3.fromRGB(255, 250, 170) })
		text(c, item.desc, 17, 8, h - 76, kw - 16, 20, { TextColor3 = Kit.CREAM })
		add(function()
			put(amount, "Text", `+{Kit.money("cash", Core.packCash(Ctx.state, Ctx.rt, item.seconds))}`)
		end)
		offer(c, item, 12, h - 54, kw - 24, 44)
	end
	-- the small star-only cash bag, shown while the switch is on stars
	local bagWare = Config.WareById.cashBag
	local bagCost = Core.starPrice(bagWare)
	local bagBody = section("Quick bag", 62)
	local bag = card(bagBody, Color3.fromRGB(96, 62, 160), 0, 0, W, 62)
	text(bag, bagWare.icon, 38, 14, 10, 44, 42)
	text(bag, `{bagWare.name}: {bagWare.desc}`, 23, 70, 16, W - 270, 32, Kit.LEFT)
	local bagBuy = Ui.button(`{bagCost} {ShopKit.STAR}`, Kit.PURPLE, function()
		if Ctx.cur("stars") >= bagCost then
			Ctx.act("ware", "stars", bagWare.id)
		end
	end, { Name = "Buy_cashBag", Position = UDim2.fromOffset(W - 170, 9), Size = UDim2.fromOffset(154, 44), Parent = bag })
	add(function()
		put(bagBuy, "BackgroundColor3", if Ctx.cur("stars") >= bagCost then Kit.PURPLE else Color3.fromRGB(94, 66, 140))
	end)

	-- ------------------------------------------------------------ codes
	local codes = card(section("Codes", 116), Color3.fromRGB(46, 142, 232), 0, 0, W, 116)
	art(codes, "🎟️", Color3.fromRGB(255, 150, 60), 18, 14, 88)
	text(codes, "Got a code?", 28, 126, 10, 300, 34, Kit.LEFT)
	local entry = box(codes, Kit.DEEP, 126, 52, W - 316, 48, 12, 3)
	local field = Ui.make("TextBox", {
		Name = "Code", Position = UDim2.fromOffset(14, 4), Size = UDim2.new(1, -28, 1, -8), BackgroundTransparency = 1, PlaceholderText = "Type it here",
		PlaceholderColor3 = Color3.fromRGB(130, 142, 182), TextSize = 24, ClearTextOnFocus = false, TextXAlignment = LEFT, ClipsDescendants = true, Parent = entry,
	})
	local function send()
		if string.match(field.Text, "%S") then
			Ctx.act("shop", "code", string.sub(field.Text, 1, 60))
			field.Text = ""
		end
	end
	field.FocusLost:Connect(function(enter: boolean)
		if enter then
			send()
		end
	end)
	Ui.button("Redeem", Ui.GREEN, send, { Name = "Redeem", Position = UDim2.fromOffset(W - 174, 52), Size = UDim2.fromOffset(156, 48), Parent = codes })

	refresh = function()
		put(packFrame, "Visible", ShopKit.packs(Ctx)) -- hidden where paid random items are not allowed, and until that is known
		put(bagBody.Parent, "Visible", ShopKit.stars)
		stack()
		for _, fn in faces do
			fn()
		end
	end
	return function()
		refresh()
	end
end

return Page
