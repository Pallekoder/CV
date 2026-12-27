--!strict
-- Window frame, open/close rules and dialogs. The pages themselves are in MenuPages.
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local Pages = require(script.Parent:WaitForChild("MenuPages")) :: any
local Shop = require(script.Parent:WaitForChild("Shop")) :: any
local Config, Core = Kit.Config, Kit.Core

local Menus = {}
local ctx: any = nil
local root: any = nil
local W, H, S = 1280, 720, 1 -- design-unit screen size, and pixels per unit
local BACK = Enum.EasingStyle.Back

type Window = { name: string, shade: any, frame: any, scale: any, update: ((string) -> ())?, modal: boolean, fit: () -> () }
local current: Window? = nil -- the open menu
local dialog: Window? = nil -- a confirmation above it

local function focus(w: Window?)
	if not w then
		GuiService.SelectedObject = nil
		return
	end
	if string.find(UserInputService:GetLastInputType().Name, "Gamepad", 1, true) then
		GuiService.SelectedObject = w.frame:FindFirstChild("First", true) or w.frame:FindFirstChild("Close", true)
	end
end

local function drop(w: Window)
	w.shade.Active = false
	Ui.tween(w.shade, 0.14, { BackgroundTransparency = 1 })
	Ui.tween(w.scale, 0.14, { Scale = 0.05 })
	task.delay(0.15, function()
		w.shade:Destroy()
	end)
end

function Menus.close()
	if dialog then
		drop(dialog)
		dialog = nil
	elseif current then
		drop(current)
		current = nil
	end
	focus(dialog or current)
end

-- Builds the shell: shade, rounded window, wavy coloured header with a porthole icon, close button. Returns the body.
local function shell(name: string, icon: string, title: string, color: Color3, w: number, h: number, modal: boolean): (Window, any)
	local shade = Ui.make("TextButton", { Name = name, Size = UDim2.fromScale(1, 1), BackgroundColor3 = Kit.INK, BackgroundTransparency = 1, AutoButtonColor = false, Selectable = false, ZIndex = if modal then 5 else 1, Parent = root })
	local frame = Kit.box(shade, Ui.NAVY, 0, 0, w, h, 24, 5, "TextButton") -- a button, so clicks never fall through to the shade
	frame.AutoButtonColor, frame.Selectable = false, false
	frame.AnchorPoint, frame.Position = Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, 6)
	frame.UIStroke.Color = Kit.CREAM
	local scale = Ui.make("UIScale", { Scale = 0.6, Parent = frame })
	local head = Kit.box(frame, color, 0, 0, w, 64, 24)
	head.ClipsDescendants = true
	local wave = Ui.make("Frame", { Position = UDim2.fromOffset(0, 40), Size = UDim2.fromOffset(w, 24), BackgroundTransparency = 1, ClipsDescendants = true, Parent = head })
	Kit.box(wave, Ui.NAVY, 0, 14, w, 12)
	for i = 0, math.ceil(w / 44) do
		Kit.box(wave, Ui.NAVY, i * 44 - 22, 4, 40, 40, 20)
	end
	local ring = Kit.box(frame, Ui.GOLD, 16, -16, 68, 68, 34, 4)
	local glass = Kit.box(ring, Color3.fromRGB(120, 205, 255), 9, 9, 50, 50, 25, 3)
	Kit.text(glass, icon, 36, 6, 6, 38, 38)
	Kit.text(frame, title, 34, 96, 3, w - 170, 38, Kit.LEFT)
	local x = Ui.button("X", Ui.RED, Menus.close, { Name = "Close", Position = UDim2.fromOffset(w - 54, -10), Size = UDim2.fromOffset(52, 48), Parent = frame })
	x.UICorner.CornerRadius = UDim.new(0, 16)
	local body = Ui.make("Frame", { Name = "Body", Position = UDim2.fromOffset(18, 70), Size = UDim2.fromOffset(w - 36, h - 86), BackgroundTransparency = 1, Parent = frame })
	local function fit()
		return math.min(1, (H - 34) / h, (W - 30) / w)
	end
	local function centre() -- slide right on phones so the window clears Roblox's own top-left buttons
		local f = fit()
		local left, top = (W - w * f) / 2, (H - h * f) / 2
		local push = if top < 56 / S and left < 176 / S then math.min(176 / S - left, left - 12) else 0
		frame.Position = UDim2.new(0.5, math.max(0, push), 0.5, 6)
	end
	centre()
	local win: Window = {
		name = name, shade = shade, frame = frame, scale = scale, modal = modal, update = nil,
		fit = function()
			scale.Scale = fit()
			centre()
		end,
	}
	Ui.tween(shade, 0.18, { BackgroundTransparency = 0.45 })
	Ui.tween(scale, 0.28, { Scale = fit() }, BACK)
	shade.Activated:Connect(Menus.close) -- tap outside to close
	return win, body
end

function Menus.open(name: string)
	if not root or (current and current.name == name and not dialog) then
		return
	elseif name == "Voyage" then
		Menus.voyage()
		return
	end
	local page = Pages[name]
	if not page or ctx.lite.fight then
		return
	end
	while dialog or current do
		Menus.close()
	end
	local win, body = shell(name, page.icon, page.title, page.color, page.w, page.h, false)
	current = win
	win.update = page.build(body, { Ctx = ctx, close = Menus.close, frame = win.frame, w = page.w - 36, h = page.h - 86 })
	if win.update then
		win.update("open")
	end
	focus(win)
end

function Menus.isOpen(): boolean
	return current ~= nil or dialog ~= nil
end

function Menus.toggle(name: string)
	if current and current.name == name then
		while dialog or current do
			Menus.close()
		end
	else
		Menus.open(name)
	end
end

local function openDialog(win: Window)
	if dialog then
		drop(dialog)
	end
	dialog = win
	focus(win)
end

function Menus.confirm(title: string, body: string, onYes: () -> ())
	if not root then
		return
	end
	local win, area = shell("Confirm", "❓", title, Ui.BLUE, 520, 290, true)
	Kit.text(area, body, 25, 0, 0, 484, 120, { TextColor3 = Kit.CREAM })
	Ui.button("Not yet", Ui.GREY, Menus.close, { Position = UDim2.fromOffset(12, 134), Size = UDim2.fromOffset(216, 60), Parent = area })
	Ui.button("Yes!", Ui.GREEN, function()
		if dialog == win then -- a second tap while closing does nothing
			Menus.close()
			onYes()
		end
	end, { Name = "First", Position = UDim2.fromOffset(256, 134), Size = UDim2.fromOffset(216, 60), Parent = area })
	openDialog(win)
end

-- New Voyage: what stays, what goes, what it costs and what it gives.
function Menus.voyage()
	if not root or ctx.lite.fight then
		return
	end
	local n = ctx.state.voyage + 1
	local v = Config.Voyages[n]
	if not v then
		Menus.confirm("Every voyage sailed", `All {#Config.Voyages} voyages are behind you. Sail on to passage {Config.TOTAL}!`, function() end)
		return
	end
	local region, next = Config.Regions[n], Config.Regions[n + 1]
	local boss = Config.RoomById["boss" .. n]
	local win, area = shell("Voyage", "⛵", `New Voyage {n}`, Color3.fromRGB(230, 150, 40), 820, 560, true)
	local plan = Core.voyagePreview(ctx.state)
	local gift = Kit.box(area, Color3.fromRGB(96, 62, 20), 0, 2, 784, 62, 16, 3)
	gift.UIStroke.Color = Ui.GOLD
	local all = table.clone(v.other)
	all.cash = v.cash
	Kit.text(gift, "You get forever", 22, 14, 8, 170, 46, { TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Kit.CREAM })
	Kit.text(gift, Kit.statLine(all), 36, 190, 8, 580, 46, { TextColor3 = Ui.GOLD })
	Kit.text(area, `You return to the start of {region.name}. Beat {boss.name} again to {if next then "open " .. next.name else "reach the edge of the sea"}.`, 20, 6, 70, 772, 46, { TextColor3 = Kit.SOFT })
	for i, side in { { "You keep", plan.keep, Color3.fromRGB(30, 92, 66), "✅" }, { "You start over", plan.lose, Color3.fromRGB(104, 38, 52), "🌊" } } do
		local box = Kit.box(area, side[3] :: Color3, (i - 1) * 398, 122, 386, 270, 16, 3)
		Kit.text(box, side[1] :: string, 25, 0, 6, 386, 30)
		local list = side[2] :: { string }
		local units = 0
		for _, line in list do
			units += if #line > 40 then 1.7 else 1 -- long lines wrap
		end
		local step = math.min(27, 226 / units)
		local y = 40
		for _, line in list do
			local tall = step * (if #line > 40 then 1.7 else 1)
			Kit.text(box, `{side[4]} {line}`, 19, 14, y, 358, tall - 1, Kit.LEFT)
			y += tall
		end
	end
	local why = Kit.text(area, "", 23, 0, 402, 460, 66)
	local go: any
	go = Ui.button("", Ui.GREEN, function()
		if dialog == win and not Core.voyageBlock(ctx.state) then
			ctx.act("voyage")
			while dialog or current do
				Menus.close()
			end
		end
	end, { Name = "First", Position = UDim2.fromOffset(480, 406), Size = UDim2.fromOffset(300, 62), Parent = area })
	win.update = function()
		if ctx.state.voyage ~= n - 1 then
			return
		end
		local block, price = Core.voyageBlock(ctx.state), Core.voyagePrice(ctx.state)
		Kit.put(go, "BackgroundColor3", if block then Ui.GREY else Ui.GREEN)
		Kit.put(go.Label, "Text", `Set sail  {Kit.money("cash", price)}`)
		Kit.put(why, "Text", if block == "key" then `🔑 Beat {boss.name} first to win the voyage key`
			elseif block == "cash" then `You have {Kit.money("cash", ctx.cur("cash"))} of {Kit.money("cash", price)}`
			else "Everything is ready, Captain!")
	end;
	(win.update :: any)("open")
	openDialog(win)
end

function Menus.start(Ctx: any)
	ctx = Ctx
	local gui = Kit.screen("BoatMenus", 20)
	root = Kit.root(gui, function(w, h, s)
		W, H, S = w, h, s
		for _, win in { current or false, dialog or false } do
			if win then
				(win :: any).fit()
			end
		end
	end)
	Shop.start(Ctx, Menus)
	local last = 0
	local function update(kind: string)
		for _, win in { current or false, dialog or false } do
			if win and (win :: any).update then
				(win :: any).update(kind)
			end
		end
	end
	Ctx.on("state", function()
		update("state")
	end)
	Ctx.on("lite", function(data)
		if data.fight and (current or dialog) then
			while dialog or current do
				Menus.close()
			end
		elseif os.clock() - last > 0.45 then
			last = os.clock()
			update("lite")
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) and (current or dialog) then
			Menus.close()
		end
	end)
end

return Menus
