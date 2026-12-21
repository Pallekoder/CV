--!strict
-- Toasts (ui, client): short messages stacked at the top right (Net.Toast(text, kind) and local calls).
--   kind: "info" (pine) | "good" (green, check) | "warn" (gold, "!") | "bad"/"error" (red, "!") | "money" (coin)
-- Newest on top, at most 4 at once, a repeat of the same text bumps an "x2" badge instead of stacking.
-- Placement: right edge, below the Roblox top bar. On desktop the Roblox player list also lives at
-- the top right, so the column starts lower there (PLAYERLIST_GAP).
--
-- API: Toasts.show(text, kind?)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("UITheme"))

local C = UITheme.Color
local LP = Players.LocalPlayer

local Toasts = {}

local WIDTH = 330 -- design px
local MIN_H = 54
local TEXT_SIZE = 20
local TEXT_W = WIDTH - 74 -- minus icon column and padding
local GAP = 8
local MAX_LIVE = 4
local LIFETIME = 3.4
local PLAYERLIST_GAP = 190 -- real px kept free for the desktop player list

type Kind = string -- "info" | "good" | "warn" | "bad" | "money"

type Toast = {
	text: string,
	count: number,
	holder: Frame,
	card: Frame,
	badge: TextLabel,
	expires: number,
	dying: boolean,
}

local column: Frame? = nil
local live: { Toast } = {}
local orderCounter = 0
local queued: { { text: string, kind: string? } } = {}

local function normaliseKind(kind: string?): Kind
	local k = string.lower(kind or "info")
	if k == "good" or k == "success" or k == "hire" or k == "buy" then
		return "good"
	elseif k == "warn" or k == "warning" then
		return "warn"
	elseif k == "bad" or k == "error" or k == "fail" then
		return "bad"
	elseif k == "money" or k == "coin" then
		return "money"
	end
	return "info"
end

local ACCENT: { [Kind]: Color3 } = {
	info = C.Pine,
	good = C.Green,
	warn = C.Gold,
	bad = C.Red,
	money = C.Gold,
}

local function textHeight(text: string): number
	local ok, size = pcall(function()
		return TextService:GetTextSize(text, TEXT_SIZE, Enum.Font.FredokaOne, Vector2.new(TEXT_W, 1000))
	end)
	if ok and typeof(size) == "Vector2" then
		return size.Y
	end
	return TEXT_SIZE + 4
end

local function icon(kind: Kind, parent: Instance)
	local col = ACCENT[kind]
	local circle = UITheme.frame("Icon", UDim2.fromOffset(36, 36), col, parent)
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.Position = UDim2.new(0, 28, 0.5, 0)
	circle.ZIndex = 4
	UITheme.corner(circle, UITheme.Pill)
	UITheme.stroke(circle, UITheme.darker(col, 0.4), 2)
	local g: GuiObject
	if kind == "good" then
		g = UITheme.check(22, C.White, circle)
	elseif kind == "warn" or kind == "bad" then
		g = UITheme.label({
			name = "Bang",
			text = "!",
			textSize = 26,
			color = C.White,
			stroke = UITheme.darker(col, 0.5),
			parent = circle,
		})
	elseif kind == "money" then
		circle.BackgroundTransparency = 1
		local s = circle:FindFirstChildOfClass("UIStroke")
		if s then
			s.Enabled = false
		end
		g = UITheme.coin(34, circle)
	else
		g = UITheme.diamond(18, C.GoldLight, circle)
	end
	g.AnchorPoint = Vector2.new(0.5, 0.5)
	g.Position = UDim2.fromScale(0.5, 0.5)
	for _, d in circle:GetDescendants() do
		if d:IsA("GuiObject") then
			d.ZIndex = 5
		end
	end
end

local function remove(t: Toast)
	if t.dying then
		return
	end
	t.dying = true
	local i = table.find(live, t)
	if i then
		table.remove(live, i)
	end
	UITheme.tween(t.card, 0.25, { Position = UDim2.fromOffset(WIDTH + 40, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	task.delay(0.22, function()
		UITheme.tween(t.holder, 0.18, { Size = UDim2.fromOffset(WIDTH, 0) })
	end)
	task.delay(0.45, function()
		t.holder:Destroy()
	end)
end

local function make(text: string, kindIn: string?)
	local col = column
	if not col then
		table.insert(queued, { text = text, kind = kindIn })
		return
	end
	-- same text still on screen: bump its counter instead
	for _, t in live do
		if t.text == text and not t.dying then
			t.count += 1
			t.badge.Text = "x" .. tostring(t.count)
			t.badge.Visible = true
			t.expires = os.clock() + LIFETIME
			UITheme.pop(t.card, 0.06)
			return
		end
	end
	while #live >= MAX_LIVE do
		remove(live[1])
	end

	local kind = normaliseKind(kindIn)
	local accent = ACCENT[kind]
	local h = math.max(MIN_H, textHeight(text) + 22)

	orderCounter += 1
	local holder = UITheme.frame("Toast", UDim2.fromOffset(WIDTH, h), nil, col)
	holder.LayoutOrder = -orderCounter

	local card = UITheme.frame("Card", UDim2.fromOffset(WIDTH, h), nil, holder)
	card.Position = UDim2.fromOffset(WIDTH + 40, 0)

	local shadow = UITheme.frame("Shadow", UDim2.fromScale(1, 1), C.Shadow, card)
	shadow.Position = UDim2.fromOffset(0, 4)
	shadow.BackgroundTransparency = 0.6
	UITheme.corner(shadow, UDim.new(0, 14))

	local body = UITheme.frame("Body", UDim2.fromScale(1, 1), C.Cream, card)
	body.ZIndex = 2
	UITheme.corner(body, UDim.new(0, 14))
	UITheme.stroke(body, accent, 3)

	local strip = UITheme.frame("Accent", UDim2.new(0, 56, 1, 0), accent, body)
	strip.ZIndex = 3
	strip.BackgroundTransparency = 0.82
	UITheme.corner(strip, UDim.new(0, 14))

	icon(kind, body)

	UITheme.label({
		name = "Text",
		text = text,
		textSize = TEXT_SIZE,
		color = C.Ink,
		wrap = true,
		xAlign = Enum.TextXAlignment.Left,
		size = UDim2.new(0, TEXT_W, 1, 0),
		position = UDim2.fromOffset(58, 0),
		zIndex = 4,
		parent = body,
	})

	local badge = UITheme.label({
		name = "Count",
		text = "x2",
		textSize = 16,
		color = C.White,
		size = UDim2.fromOffset(34, 22),
		anchor = Vector2.new(0.5, 0.5),
		position = UDim2.new(1, -4, 0, 2),
		zIndex = 6,
		parent = body,
	})
	badge.BackgroundTransparency = 0
	badge.BackgroundColor3 = C.Red
	badge.Visible = false
	UITheme.corner(badge, UITheme.Pill)

	local t: Toast = {
		text = text,
		count = 1,
		holder = holder,
		card = card,
		badge = badge,
		expires = os.clock() + (if kind == "warn" or kind == "bad" then LIFETIME + 0.8 else LIFETIME),
		dying = false,
	}
	table.insert(live, t)
	UITheme.tween(card, 0.32, { Position = UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	UITheme.sound(if kind == "bad" or kind == "warn" then "Error" else "Toast", 0.7)
end

function Toasts.show(text: string, kind: string?)
	if type(text) ~= "string" or text == "" then
		return
	end
	make(text, kind)
end

local function topOffset(): number
	if UITheme.isTouch() then
		-- phones: start under the HUD's money bar + objective line (8 + 60 + 12 + 40 + 8 design px)
		return math.floor(128 * UITheme.scale())
	end
	local ok, on = pcall(function()
		return StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.PlayerList)
	end)
	if ok and on then
		return PLAYERLIST_GAP
	end
	return 8
end

function Toasts.Start()
	local g = UITheme.screen("SWT_Toasts", UITheme.Order.Toast)
	local col = UITheme.frame("Column", UDim2.fromOffset(WIDTH, (MIN_H + GAP) * MAX_LIVE), nil, g)
	col.AnchorPoint = Vector2.new(1, 0)
	col.Position = UDim2.new(1, -14, 0, topOffset())
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Vertical
	list.HorizontalAlignment = Enum.HorizontalAlignment.Right
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, GAP)
	list.Parent = col
	UITheme.autoScale(col, { fit = Vector2.new(WIDTH, MIN_H), margin = Vector2.new(28, 0) })
	UITheme.onScale(function()
		col.Position = UDim2.new(1, -14, 0, topOffset())
	end)
	column = col

	for _, q in queued do
		make(q.text, q.kind)
	end
	table.clear(queued)

	-- expiry loop
	task.spawn(function()
		while true do
			task.wait(0.2)
			local now = os.clock()
			for _, t in table.clone(live) do
				if now >= t.expires then
					remove(t)
				end
			end
		end
	end)

	task.spawn(function()
		local Net = require(Shared:WaitForChild("Net"))
		Net.Toast.OnClientEvent:Connect(function(text: any, kind: any)
			if type(text) == "string" then
				Toasts.show(text, if type(kind) == "string" then kind else nil)
			end
		end)
		-- PadService confirms a purchase with Fx "PadBought" (padId, pos) but sends no toast
		local names: { [string]: string } = {}
		task.spawn(function()
			local requireAny: (Instance) -> any = require :: any
			local ok, cat = pcall(requireAny, Shared:WaitForChild("Config"):WaitForChild("Catalog"))
			if ok and type(cat) == "table" and type(cat.Pads) == "table" then
				for _, p in cat.Pads do
					if type(p) == "table" and type(p.id) == "string" and type(p.name) == "string" then
						names[p.id] = p.name
					end
				end
			end
		end)
		Net.Fx.OnClientEvent:Connect(function(cue: any, padId: any)
			if cue == "PadBought" and type(padId) == "string" then
				local name = names[padId] or padId
				if string.sub(name, 1, 5) == "Hire " then
					Toasts.show("Hired: " .. string.sub(name, 6) .. "!", "good")
				else
					Toasts.show("Bought: " .. name, "good")
				end
			end
		end)
	end)

	-- keep LP referenced for clarity (toasts are always for the local player)
	local _ = LP
end

return Toasts
