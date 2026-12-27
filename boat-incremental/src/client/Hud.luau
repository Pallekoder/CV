--!strict
-- The always-on screen: region bar, menu buttons, currencies, toggles, potions, crew reel and the "what's next" hint.
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local Popups = require(script.Parent:WaitForChild("HudPopups")) :: any
local Menus = require(script.Parent:WaitForChild("Menus")) :: any
local Names = require(script.Parent:WaitForChild("HudNames")) :: any
local Reel = require(script.Parent:WaitForChild("HudReel")) :: any
local Config, Core, Format = Kit.Config, Kit.Core, Kit.Format

local Hud = {}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end
-- Menu buttons are little two-tone signal flags: icon, name, colours, angle of the split, keyboard and gamepad shortcuts.
local BUTTONS = {
	{ "Shop", "🛒", rgb(255, 196, 60), rgb(240, 140, 40), 45, nil, Enum.KeyCode.DPadUp },
	{ "Inventory", "🎖️", rgb(90, 170, 255), rgb(50, 110, 230), 90, Enum.KeyCode.Q, Enum.KeyCode.DPadRight },
	{ "Map", "🗺️", rgb(110, 225, 130), rgb(50, 170, 110), 0, Enum.KeyCode.T, Enum.KeyCode.DPadLeft },
	{ "Cargo", "📦", rgb(255, 150, 90), rgb(225, 90, 70), 135, nil, Enum.KeyCode.DPadDown },
	{ "Profile", "🧑‍✈️", rgb(200, 140, 255), rgb(140, 90, 230), 45, nil, nil },
	{ "Settings", "⚙️", rgb(170, 182, 205), rgb(115, 126, 155), 90, nil, nil },
	{ "Milestones", "🏅", rgb(95, 230, 215), rgb(35, 165, 180), 0, nil, nil },
	{ "Gifts", "🎁", rgb(255, 130, 180), rgb(230, 70, 130), 135, nil, nil },
}

function Hud.start(Ctx: any)
	pcall(function() -- the player list would sit on top of the currency bars
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	end)
	Names.start()
	local gui = Kit.screen("BoatHud", 5)
	local top: any, bottom: any, left: any, row: any, right: any
	local popups: any
	local reel: any
	local placeBars: () -> ()
	local regionShown = 0
	local barsFrom, barsTo = 12, 600
	local compact = false -- phones: no room at the bottom corners
	local crowded = false -- tablets: the bottom row is too narrow for everything side by side
	local reelX = 0
	local reelShown = false
	local function placeLow()
		if reel then
			local above = compact or crowded -- over the centre buttons instead of in the corner
			reel.frame.AnchorPoint = if above then Vector2.new(0.5, 1) else Vector2.new(1, 1)
			reel.frame.Position = if above then UDim2.new(0.5, reelX, 1, -66) else UDim2.new(1, -10, 1, -10)
			popups.lift((if above and reelShown then 148 else 72) + (if Ctx.sailing then 112 else 0))
		end
	end
	local root = Kit.root(gui, function(w, h, s)
		compact = h * s < 500 or w * s < 700
		crowded = not compact and w < 1210
		-- Roblox's own buttons take about 170 px at the top left; on narrow screens go under them instead
		local free = w - 2 * math.max(180 / s, 226)
		local narrow = free < 360
		local barW = math.min(560, if narrow then w - 60 else free)
		local under = 60 / s
		top.Position = UDim2.new(0.5, -barW / 2, 0, if narrow then under + 8 else 16)
		top.Size = UDim2.fromOffset(barW, 100)
		if compact then -- thumbs own the bottom corners, so the small row moves above the menu buttons
			local y = if narrow then under + 130 else under
			row.Position = UDim2.fromOffset(12, y)
			left.Position = UDim2.fromOffset(12, y + 80)
			popups.feed(UDim2.new(0.5, -260, 0, top.Position.Y.Offset + 96), false)
		else
			row.Position = UDim2.new(0, 12, 1, -80)
			left.Position = UDim2.new(0, 12, 0.5, -100)
			if crowded then
				popups.feed(UDim2.new(0.5, -260, 0, top.Position.Y.Offset + 96), false)
			else
				popups.feed(UDim2.new(0, 14, 1, -166), true)
			end
		end
		-- keep the bars above the jump button (or the crew reel)
		local touch = UserInputService.TouchEnabled
		barsFrom = if narrow then under + 130 else 12
		barsTo = h - (if touch then (if math.min(w, h) * s <= 500 then 96 else 216) / s else 92)
		reelX = if touch then math.min(0, w / 2 - 105 / s - Reel.W / 2) else 0 -- stay left of the jump button
		regionShown = 0
		placeBars()
		placeLow()
	end)
	local function group(name: string, z: number): any
		return Ui.make("Frame", { Name = name, BackgroundTransparency = 1, ZIndex = z, Parent = root })
	end

	-- ---------------------------------------------------------------- region bar
	top = group("RegionBar", 2)
	local title = Kit.text(top, "", 25, 0, 24, 100, 28, { Size = UDim2.new(1, 0, 0, 28) })
	local track = Kit.box(top, Kit.DEEP, 0, 0, 100, 18, 9, 3)
	track.Size = UDim2.new(1, 0, 0, 18)
	local fill = Kit.box(track, Ui.GREEN, 0, 0, 0, 18, 9)
	Ui.make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), rgb(170, 180, 200)), Parent = fill })
	local dots = Ui.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 2, Parent = track })
	local me = Kit.box(track, Kit.CREAM, 0, 9, 36, 36, 18, 3)
	me.AnchorPoint, me.ZIndex = Vector2.new(0.5, 0.5), 3
	Kit.box(me, Ui.TEAL, 9, 9, 18, 18, 9) -- shown until the headshot loads
	Kit.headshot(me, 18)
	local dotFor: { { room: any, f: any } } = {}

	local hint = Kit.box(top, Ui.NAVY, 0, 58, 470, 32, 16, 3)
	hint.AnchorPoint, hint.Position = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 58)
	local hintFill = Kit.box(hint, rgb(62, 92, 170), 0, 0, 0, 32, 16)
	local hintText = Kit.text(hint, "", 20, 12, 3, 446, 26)

	local function drawRegion()
		local s = Ctx.state
		local here = math.clamp(math.floor(Ctx.where().piece + 0.5), 0, Config.TOTAL)
		local index = Core.regionOf(math.max(1, here))
		local region = Config.Regions[index]
		local from = region.from - 1
		local span = region.to - from
		if index ~= regionShown then
			regionShown = index
			dots:ClearAllChildren()
			dotFor = {}
			for _, r in Config.Rooms do
				if r.region == index and r.piece > 0 then
					local boss = r.kind == "boss"
					local d = if boss then 26 else 20
					local f = Kit.box(dots, Ui.GREY, 0, 9, d, d, d / 2, 3)
					f.AnchorPoint, f.Position = Vector2.new(0.5, 0.5), UDim2.new((r.piece - from) / span, 0, 0, 9)
					if boss then
						Kit.text(f, "💀", 18, 4, 4, d - 8, d - 8)
					end
					table.insert(dotFor, { room = r, f = f })
				end
			end
			fill.BackgroundColor3 = Ui.rgb(region.accent)
		end
		for _, d in dotFor do
			local open = Core.roomOpen(s, d.room.id)
			Kit.put(d.f, "BackgroundColor3", if d.room.kind == "boss" then (if open then Ui.RED else rgb(130, 45, 55)) elseif open then Color3.new(1, 1, 1) else Ui.GREY)
		end
		Kit.put(fill, "Size", UDim2.new(math.clamp((Ctx.lite.piece - from) / span, 0, 1), 0, 1, 0))
		Kit.put(me, "Position", UDim2.new(math.clamp((here - from) / span, 0, 1), 0, 0, 9))
		local text = `{region.name} - the gate is ahead`
		for _, d in dotFor do
			if d.room.piece > here then
				text = `{region.name} - {if d.room.kind == "boss" then "guardian" else "next room"} in {d.room.piece - here}`
				break
			end
		end
		if index == #Config.Regions and here >= Config.RoomById.boss8.piece then
			text = if here >= Config.TOTAL then `{region.name} - the edge of the sea` else `{region.name} - open sea in {Config.TOTAL - here}`
		end
		Kit.put(title, "Text", text)
	end

	local function drawHint()
		local s = Ctx.state
		local why, info = Core.passageBlock(s, Ctx.rt)
		local text, f, color = "", 0, Ui.NAVY
		if why == nil then
			text, color = if Kit.setting(Ctx, "autoPassage") then "Building the route..." else "Next passage ready! Walk off the end", rgb(40, 130, 70)
		elseif why == "cost" then
			local have = Core.get(s, info.cur)
			local rate = Ctx.lite.rates[info.cur] or 0
			text, f = `Next passage: {Kit.money(info.cur, info.price)}`, have / info.price
			if rate > 0 and (info.price - have) / rate < 36000 then
				text ..= `  in {Format.time(math.ceil((info.price - have) / rate))}`
			end
		elseif why == "rate" then
			local rate = Core.rate(s, Ctx.rt, "cash")
			text, f = `Wrecks ahead! Need {Kit.money("cash", info)}/s, you make {Format.num(rate)}/s`, rate / info
		elseif why == "voyage" then
			local boss = Config.RoomById["boss" .. (s.voyage + 1)]
			text, color = if s.key then "You have the key! Set sail on a New Voyage" else `Beat {boss.name} to win the voyage key`, rgb(150, 95, 20)
		elseif why == "boss" then
			local next = Config.Regions[Config.RoomById[info].region + 1]
			text, color = `Beat {Config.RoomById[info].name} again to open {if next then next.name else "the last gate"}`, rgb(150, 40, 50)
		else
			text = "Every passage is open. The sea is yours!"
		end
		Kit.put(hintText, "Text", text)
		Kit.put(hint, "BackgroundColor3", color)
		Kit.put(hintFill, "Size", UDim2.new(math.clamp(math.floor(f * 100) / 100, 0, 1), 0, 1, 0))
		Kit.put(hintFill, "Visible", f > 0.05)
	end

	-- ---------------------------------------------------------------- left buttons
	left = group("Buttons", 3)
	left.Size = UDim2.fromOffset(226, 148)
	row = group("Row", 3) -- gifts, milestones, then active potions
	row.Size = UDim2.fromOffset(560, 70)
	local badge: { [string]: any } = {}
	local caption: { [string]: any } = {}
	for i, b in BUTTONS do
		local name: any, icon: any, a: any, c: any, angle: any, key: any = b[1], b[2], b[3], b[4], b[5], b[6]
		local btn = Ui.button("", Color3.new(1, 1, 1), function()
			Menus.toggle(name)
		end, { Name = name, Position = if i <= 6 then UDim2.fromOffset((i - 1) % 3 * 78, math.floor((i - 1) / 3) * 78) else UDim2.fromOffset((8 - i) * 78, 0), Size = UDim2.fromOffset(70, 70), Parent = if i <= 6 then left else row })
		btn.UICorner.CornerRadius = UDim.new(0, 16)
		btn.UIGradient.Rotation = angle
		btn.UIGradient.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, a), ColorSequenceKeypoint.new(0.5, a), ColorSequenceKeypoint.new(0.501, c), ColorSequenceKeypoint.new(1, c) })
		local pic = btn.Label
		pic.Position, pic.Size, pic.Text = UDim2.fromOffset(13, 4), UDim2.fromOffset(44, 42), icon
		caption[name] = Kit.text(btn, if name == "Milestones" then "Goals" else name, 17, 1, 47, 68, 20)
		if key and UserInputService.KeyboardEnabled then
			local chip = Kit.box(btn, Kit.CREAM, -5, -5, 22, 22, 7, 2)
			Kit.text(chip, key.Name, 16, 2, 2, 18, 18, { TextColor3 = Kit.INK }):FindFirstChildOfClass("UIStroke"):Destroy()
		end
		local dot = Kit.box(btn, Ui.RED, 48, -8, 28, 28, 14, 3)
		dot.Visible = false
		badge[name] = { f = dot, l = Kit.text(dot, "", 20, 3, 3, 22, 22) }
	end
	local function setBadge(name: string, n: number)
		Kit.put(badge[name].f, "Visible", n > 0)
		Kit.put(badge[name].l, "Text", tostring(n))
	end

	-- ---------------------------------------------------------------- currencies
	right = group("Currencies", 3)
	right.Size = UDim2.fromScale(1, 1)
	local homeRegion: { [string]: number } = {}
	for cur, id in Kit.CURRENCY_ROOM do
		homeRegion[cur] = Config.RoomById[id].region
	end
	local bars: { [string]: any } = {}
	for _, cur in Config.CurrencyOrder do
		local c = Config.Currencies[cur]
		local color = Ui.rgb(c.color)
		local f = Ui.make("Frame", { Name = cur, AnchorPoint = Vector2.new(1, 0), Size = UDim2.fromOffset(196, 34), BackgroundTransparency = 1, Visible = false, Parent = right })
		local tag = Kit.box(f, color:Lerp(Kit.INK, 0.5), 58, -22, 128, 30, 9, 2) -- its lower edge tucks behind the bar
		local bar = Kit.box(f, color:Lerp(Kit.INK, 0.12), 14, 0, 190, 34, 8, 3)
		Ui.make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), rgb(165, 170, 190)), Parent = bar })
		local disc = Kit.box(f, color:Lerp(Color3.new(1, 1, 1), 0.6), 0, -5, 44, 44, 22, 3)
		Kit.text(disc, c.icon, 30, 5, 5, 34, 34)
		bars[cur] = {
			f = f, disc = Ui.make("UIScale", { Parent = disc }), shown = 0, on = false, tag = tag,
			amount = Kit.text(bar, "0", 26, 38, 2, 136, 30, { TextXAlignment = Enum.TextXAlignment.Right }),
			rate = Kit.text(tag, "", 16, 6, 1, 116, 17),
		}
	end
	placeBars = function()
		local region = Core.regionOf(math.max(1, Ctx.where().piece))
		local n, tags = 0, 0
		for cur, b in bars do
			b.on = cur == "cash" or cur == "stars" or Ctx.cur(cur) > 0 or homeRegion[cur] == region
			b.tagged = (Ctx.lite.rates[cur] or 0) > 0
			n += if b.on then 1 else 0
			tags += if b.on and b.tagged then 1 else 0
		end
		local pitch = math.clamp((barsTo - barsFrom - tags * 21) / n, 34, 50)
		local tall = n * pitch + tags * 21
		local y = math.max(barsFrom, math.min(barsTo - tall, (barsFrom + barsTo - tall) / 2))
		for _, cur in Config.CurrencyOrder do
			local b = bars[cur]
			Kit.put(b.f, "Visible", b.on)
			if b.on then
				Kit.put(b.tag, "Visible", b.tagged)
				y += if b.tagged then 21 else 0
				Kit.put(b.f, "Position", UDim2.new(1, 0, 0, math.floor(y)))
				y += pitch
			end
		end
	end
	popups = Popups.start(Ctx, root, function(cur)
		local b = bars[cur]
		return if b and b.on then b.f.Position + UDim2.fromOffset(-204, 17) else nil
	end, function()
		return reel.spin()
	end)
	reel = Reel.start(Ctx, root)
	local function drawMoney(dt: number)
		local blend = 1 - math.exp(-9 * dt)
		for cur, b in bars do
			if b.on then
				local want = Ctx.cur(cur)
				if want > b.shown * 1.02 and b.shown > 0 and b.disc.Scale <= 1 and not Ctx.lite.rates[cur] then
					b.disc.Scale = 1.25
					Ui.tween(b.disc, 0.3, { Scale = 1 })
				end
				local d = want - b.shown
				-- glide up; jump on small steps and on big spends or resets
				b.shown = if math.abs(d) <= want * 0.002 or want < b.shown * 0.2 then want else b.shown + d * blend
				Kit.put(b.amount, "Text", Format.num(math.floor(b.shown)))
				local rate = Ctx.lite.rates[cur] or 0
				Kit.put(b.rate, "Text", if rate > 0 then `+{Format.num(rate)}/s` else "")
			end
		end
	end

	-- ---------------------------------------------------------------- toggles and potions
	bottom = group("Bottom", 3)
	bottom.AnchorPoint, bottom.Position, bottom.Size = Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -10), UDim2.fromOffset(330, 48)
	local function toggle(key: string, name: string, x: number, can: (any) -> boolean, locked: string): () -> ()
		local btn, face
		btn = Ui.button("", Ui.GREY, function()
			if can(Ctx.state) then
				Kit.flip(Ctx, key)
				face()
			else
				popups.note("🔒", locked, Ui.GREY)
			end
		end, { Name = name, Position = UDim2.fromOffset(x, 0), Size = UDim2.fromOffset(158, 48), Parent = bottom })
		btn.Label.Position, btn.Label.Size = UDim2.fromOffset(8, 10), UDim2.new(1, -16, 0, 28)
		face = function()
			local ok = can(Ctx.state)
			local on = ok and Kit.setting(Ctx, key)
			Kit.put(btn, "BackgroundColor3", if on then Ui.GREEN elseif ok then rgb(150, 156, 184) else rgb(92, 96, 116))
			Kit.put(btn.Label, "Text", if ok then `{name}: {if on then "On" else "Off"}` else `🔒 {name}`)
		end
		face()
		return face
	end
	local faceAuto = toggle("autoPassage", "Auto", 0, Kit.canAuto, "Auto passage unlocks after your first voyage, or with the Auto Captain pass")
	local faceRoll = toggle("autoRoll", "Roll", 172, Kit.canRoll, `Auto roll unlocks at the {Config.RoomById.ranks1.name}`)
	local chips: { [string]: any } = {}
	local function drawPotions()
		local n = 0
		for _, kind in { "cash", "luck", "rank", "local" } do
			local time = Ctx.state.potions[kind] or 0
			local c = chips[kind]
			if time > 0 then
				if not c then
					local f = Ui.make("Frame", { Name = kind, Size = UDim2.fromOffset(62, 70), BackgroundTransparency = 1, Parent = row })
					local disc = Kit.box(f, rgb(112, 74, 196), 8, 0, 46, 46, 23, 3)
					Kit.text(disc, Config.Potions[kind].icon, 32, 6, 6, 34, 34)
					c = { f = f, l = Kit.text(f, "", 17, 0, 47, 62, 20) }
					chips[kind] = c
				end
				Kit.put(c.f, "Position", if crowded then UDim2.fromOffset(n * 64, -80) else UDim2.fromOffset(160 + n * 64, 0))
				Kit.put(c.l, "Text", Format.time(time))
				n += 1
			elseif c then
				c.f:Destroy()
				chips[kind] = nil
			end
		end
	end

	-- ---------------------------------------------------------------- shortcuts
	UserInputService.InputBegan:Connect(function(input: InputObject, used: boolean)
		if used or UserInputService:GetFocusedTextBox() or Ctx.lite.fight then
			return
		end
		local pad = input.UserInputType == Enum.UserInputType.Gamepad1
		if pad and GuiService.SelectedObject then
			return -- the d-pad is moving around a menu
		end
		for _, b in BUTTONS do
			if input.KeyCode == b[6] or input.KeyCode == b[7] then
				Menus.toggle(b[1])
			end
		end
	end)

	-- ---------------------------------------------------------------- refresh
	local function slow()
		setBadge("Milestones", Kit.milesReady(Ctx))
		local ready, next = Kit.giftsReady(Ctx)
		setBadge("Gifts", ready)
		Kit.put(caption.Gifts, "Text", if ready == 0 and next then Format.time(next) else "Gifts")
		faceAuto()
		faceRoll()
		drawPotions()
		drawHint()
		popups.step()
		reelShown = reel.step()
		placeLow()
		local fighting = Ctx.lite.fight ~= nil -- leave the screen to the fight
		Kit.put(top, "Visible", not fighting)
		Kit.put(bottom, "Visible", not fighting)
		Kit.put(left, "Visible", not fighting)
		Kit.put(row, "Visible", not fighting)
	end
	Ctx.on("state", function()
		slow()
		placeBars()
	end)
	local a, b, c = 0, 0, 0
	RunService.Heartbeat:Connect(function(dt: number)
		a += dt
		b += dt
		c += dt
		if a >= 0.05 then
			drawMoney(a)
			a = 0
		end
		if b >= 0.12 then
			b = 0
			drawRegion()
		end
		if c >= 0.4 then
			c = 0
			slow()
			placeBars()
		end
	end)
end

return Hud
