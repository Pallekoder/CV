--!strict
-- HUD (ui, client): money counter (top centre, coin glyph, animated count-up), the objective line
-- under it, and floating "+$" payout numbers at world positions (Net.Payout).
--
-- It is also the small shared client context for the ui modules, so every module sees the same
-- snapshot even if the server sent it before they connected:
--   HUD.state() -> State?            latest Net.State snapshot (nil until the first arrives)
--   HUD.onState(fn) -> disconnect     fn(state) now (if any) and on every new snapshot
--   HUD.money() -> number             player attribute "Money" (falls back to state.money)
--   HUD.onMoney(fn) -> disconnect     fn(money) now and on change
--   HUD.plot() -> Model?              the local player's plot (OwnerUserId == UserId)
--   HUD.onPlot(fn) -> disconnect      fn(plot?) now and when it changes
--   HUD.setObjective(text, sub?)      used by Guide
--   HUD.setVisible(on)                Ending can hide the HUD for the title card

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("UITheme"))
local Format = require(Shared:WaitForChild("Format"))

local C = UITheme.Color
local LP = Players.LocalPlayer

local HUD = {}

export type State = { [string]: any }

---------------------------------------------------------------------------
-- Tiny listener lists (synchronous, each handler pcall'd so one bug can't break the rest)
---------------------------------------------------------------------------

type Listeners<T> = { (T) -> () }

local function subscribe<T>(list: Listeners<T>, fn: (T) -> ()): () -> ()
	table.insert(list, fn)
	return function()
		local i = table.find(list, fn)
		if i then
			table.remove(list, i)
		end
	end
end

local function emit<T>(list: Listeners<T>, value: T, label: string)
	for _, fn in table.clone(list) do
		local ok, err = pcall(fn :: any, value)
		if not ok then
			warn("[HUD] " .. label .. " listener failed: " .. tostring(err))
		end
	end
end

---------------------------------------------------------------------------
-- Context: state, money, plot
---------------------------------------------------------------------------

local currentState: State? = nil
local stateListeners: Listeners<State> = {}
local moneyListeners: Listeners<number> = {}
local currentPlot: Model? = nil
local plotListeners: Listeners<Model?> = {}

function HUD.state(): State?
	return currentState
end

function HUD.onState(fn: (State) -> ()): () -> ()
	local off = subscribe(stateListeners, fn)
	local s = currentState
	if s then
		task.spawn(fn, s)
	end
	return off
end

function HUD.money(): number
	local m = LP:GetAttribute("Money")
	if type(m) == "number" then
		return m
	end
	local s = currentState
	if s and type(s.money) == "number" then
		return s.money
	end
	return 0
end

function HUD.onMoney(fn: (number) -> ()): () -> ()
	local off = subscribe(moneyListeners, fn)
	task.spawn(fn, HUD.money())
	return off
end

function HUD.plot(): Model?
	return currentPlot
end

function HUD.onPlot(fn: (Model?) -> ()): () -> ()
	local off = subscribe(plotListeners, fn)
	task.spawn(fn, currentPlot)
	return off
end

local function findMyPlot(): Model?
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, p in plots:GetChildren() do
		if p:IsA("Model") and p:GetAttribute("OwnerUserId") == LP.UserId then
			return p
		end
	end
	return nil
end

local function refreshPlot()
	local p = findMyPlot()
	if p ~= currentPlot then
		currentPlot = p
		emit(plotListeners, p, "plot")
	end
end

local contextStarted = false
local function startContext()
	if contextStarted then
		return
	end
	contextStarted = true

	-- State snapshots (Net yields until the server made the remotes)
	task.spawn(function()
		local Net = require(Shared:WaitForChild("Net"))
		Net.State.OnClientEvent:Connect(function(snapshot: any)
			if type(snapshot) ~= "table" then
				return
			end
			local prev = currentState
			-- ignore stale snapshots (rising serial)
			if prev and type(prev.serial) == "number" and type(snapshot.serial) == "number" then
				if snapshot.serial < prev.serial then
					return
				end
			end
			currentState = snapshot
			emit(stateListeners, snapshot, "state")
			if LP:GetAttribute("Money") == nil and type(snapshot.money) == "number" then
				emit(moneyListeners, snapshot.money, "money")
			end
		end)
	end)

	LP:GetAttributeChangedSignal("Money"):Connect(function()
		emit(moneyListeners, HUD.money(), "money")
	end)

	-- Plot ownership: watch every plot's OwnerUserId
	task.spawn(function()
		local plots = workspace:WaitForChild("Plots")
		local function watch(p: Instance)
			p:GetAttributeChangedSignal("OwnerUserId"):Connect(refreshPlot)
		end
		for _, p in plots:GetChildren() do
			watch(p)
		end
		plots.ChildAdded:Connect(function(p)
			watch(p)
			refreshPlot()
		end)
		plots.ChildRemoved:Connect(refreshPlot)
		refreshPlot()
	end)
end

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------

local gui: ScreenGui? = nil
local moneyText: TextLabel? = nil
local coin: Frame? = nil
local objectiveFrame: Frame? = nil
local objectiveText: TextLabel? = nil
local objectiveSub: TextLabel? = nil
local pendingObjective: { text: string, sub: string? }? = nil

local MONEY_W, MONEY_H = 250, 60

local function buildMoneyBar(parent: Instance)
	local bar = UITheme.frame("MoneyBar", UDim2.fromOffset(MONEY_W, MONEY_H), nil, parent)
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.new(0.5, 0, 0, 0)

	local shadow = UITheme.frame("Shadow", UDim2.fromScale(1, 1), C.Shadow, bar)
	shadow.Position = UDim2.fromOffset(0, 5)
	shadow.BackgroundTransparency = 0.55
	UITheme.corner(shadow, UITheme.Pill)

	local body = UITheme.frame("Body", UDim2.fromScale(1, 1), C.Pine, bar)
	body.ZIndex = 2
	UITheme.corner(body, UITheme.Pill)
	UITheme.stroke(body, C.Gold, 3)
	local sheen = UITheme.frame("Sheen", UDim2.new(1, -40, 0.38, 0), C.White, body)
	sheen.AnchorPoint = Vector2.new(0.5, 0)
	sheen.Position = UDim2.new(0.5, 0, 0, 4)
	sheen.BackgroundTransparency = 0.88
	UITheme.corner(sheen, UITheme.Pill)

	-- the coin hangs over the left end of the bar
	local c = UITheme.coin(56, bar)
	c.AnchorPoint = Vector2.new(0.5, 0.5)
	c.Position = UDim2.new(0, 10, 0.5, 0)
	c.ZIndex = 4
	coin = c

	moneyText = UITheme.label({
		name = "Money",
		text = "$0",
		textSize = 36,
		color = C.White,
		stroke = C.PineDark,
		strokeThickness = 2.5,
		size = UDim2.new(1, -56, 1, 0),
		position = UDim2.fromOffset(46, 0),
		zIndex = 3,
		parent = body,
	})
end

local function buildObjective(parent: Instance)
	local f = UITheme.frame("Objective", UDim2.fromOffset(0, 40), C.Cream, parent)
	f.AnchorPoint = Vector2.new(0.5, 0)
	f.Position = UDim2.new(0.5, 0, 0, MONEY_H + 12)
	f.AutomaticSize = Enum.AutomaticSize.X
	f.ZIndex = 2
	f.Visible = false
	UITheme.corner(f, UITheme.Pill)
	UITheme.stroke(f, C.Red, 2.5)
	UITheme.padding(f, 0, 18, 0, 14)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0, 10)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = f

	local bulletHolder = UITheme.frame("Bullet", UDim2.fromOffset(16, 16), nil, f)
	bulletHolder.LayoutOrder = 1
	local bullet = UITheme.diamond(16, C.Red, bulletHolder)
	bullet.AnchorPoint = Vector2.new(0.5, 0.5)
	bullet.Position = UDim2.fromScale(0.5, 0.5)

	local t = UITheme.label({
		name = "Text",
		text = "",
		textSize = 21,
		color = C.Ink,
		size = UDim2.fromOffset(0, 40),
		autoSize = Enum.AutomaticSize.X,
		parent = f,
	})
	t.LayoutOrder = 2
	t.TextTruncate = Enum.TextTruncate.AtEnd
	local cap = Instance.new("UISizeConstraint")
	cap.MaxSize = Vector2.new(620, 40)
	cap.Parent = t
	objectiveText = t

	local sub = UITheme.label({
		name = "Sub",
		text = "",
		textSize = 18,
		color = C.InkSoft,
		size = UDim2.fromOffset(0, 40),
		autoSize = Enum.AutomaticSize.X,
		parent = f,
	})
	sub.LayoutOrder = 3
	sub.Visible = false
	objectiveSub = sub
	objectiveFrame = f
end

function HUD.setObjective(text: string?, sub: string?)
	local f, t, s = objectiveFrame, objectiveText, objectiveSub
	if not (f and t and s) then
		pendingObjective = if text then { text = text, sub = sub } else nil
		return
	end
	local newText = text or ""
	local changed = t.Text ~= newText
	t.Text = newText
	s.Text = sub or ""
	s.Visible = sub ~= nil and sub ~= ""
	f.Visible = newText ~= ""
	if changed and newText ~= "" then
		UITheme.pop(f, 0.08)
		UITheme.sound("Objective", 0.6)
	end
end

function HUD.setVisible(on: boolean)
	local g = gui
	if g then
		g.Enabled = on
	end
end

---------------------------------------------------------------------------
-- Money count-up
---------------------------------------------------------------------------

local displayed = 0
local target = 0
local lastShown = ""
local flashColor: Color3? = nil
local flashT = 0

local function onMoney(m: number)
	if m > target + 0.001 then
		flashColor = C.GoldLight
		flashT = 0.35
		local c = coin
		if c then
			UITheme.pop(c, 0.22)
		end
	elseif m < target - 0.001 then
		flashColor = C.CantAfford
		flashT = 0.35
		-- spending snaps faster so the price feels paid at once
		displayed = math.max(m, displayed - (displayed - m) * 0.6)
	end
	target = m
end

local function stepMoney(dt: number)
	local mt = moneyText
	if not mt then
		return
	end
	if displayed ~= target then
		local k = 1 - math.exp(-dt * 9)
		displayed += (target - displayed) * k
		if math.abs(target - displayed) < 0.5 then
			displayed = target
		end
	end
	local s = Format.money(displayed)
	if s ~= lastShown then
		lastShown = s
		mt.Text = s
	end
	if flashT > 0 then
		flashT -= dt
		local fc = flashColor or C.White
		mt.TextColor3 = C.White:Lerp(fc, math.clamp(flashT / 0.35, 0, 1))
	elseif mt.TextColor3 ~= C.White then
		mt.TextColor3 = C.White
	end
end

---------------------------------------------------------------------------
-- Floating payouts
---------------------------------------------------------------------------

local MAX_POPUPS = 14
local activePopups = 0
local payoutFolder: Folder? = nil

local function popPayout(pos: Vector3, amount: number)
	if activePopups >= MAX_POPUPS then
		return
	end
	local folder = payoutFolder
	if not folder then
		return
	end
	activePopups += 1

	local att = Instance.new("Attachment")
	att.Name = "SWT_PayoutAt"
	att.WorldPosition = pos
	att.Parent = workspace.Terrain

	local big = math.clamp(math.log10(math.max(amount, 1)), 0, 5)
	local bb = Instance.new("BillboardGui")
	bb.Name = "Payout"
	bb.Adornee = att
	bb.Size = UDim2.fromOffset(220, 70)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 160
	bb.ResetOnSpawn = false
	bb.StudsOffsetWorldSpace = Vector3.new(0, 1.5, 0)
	bb.Parent = folder

	local label = UITheme.label({
		name = "Amount",
		text = Format.payout(amount),
		textSize = math.floor(28 + big * 4),
		color = if amount >= 0 then C.GoldLight else C.CantAfford,
		stroke = C.Ink,
		strokeThickness = 3,
		parent = bb,
	})
	local stroke = label:FindFirstChildOfClass("UIStroke")
	local sc = Instance.new("UIScale")
	sc.Scale = 0.3
	sc.Parent = label

	UITheme.tween(sc, 0.18, { Scale = 1.12 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	task.delay(0.18, function()
		UITheme.tween(sc, 0.15, { Scale = 1 })
	end)
	UITheme.tween(bb, 1.2, { StudsOffsetWorldSpace = Vector3.new(0, 5.5, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	task.delay(0.7, function()
		UITheme.tween(label, 0.45, { TextTransparency = 1 })
		if stroke then
			UITheme.tween(stroke, 0.45, { Transparency = 1 })
		end
	end)
	task.delay(1.25, function()
		activePopups -= 1
		bb:Destroy()
		att:Destroy()
	end)
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------

function HUD.Start()
	startContext()

	local g = UITheme.screen("SWT_HUD", UITheme.Order.HUD)
	gui = g

	local top = UITheme.frame("Top", UDim2.fromOffset(MONEY_W, MONEY_H + 12 + 40), nil, g)
	top.AnchorPoint = Vector2.new(0.5, 0)
	top.Position = UDim2.new(0.5, 0, 0, 8)
	UITheme.autoScale(top)
	buildMoneyBar(top)
	buildObjective(top)

	local pending = pendingObjective
	if pending then
		pendingObjective = nil
		HUD.setObjective(pending.text, pending.sub)
	end

	local pg = LP:WaitForChild("PlayerGui")
	local folder = Instance.new("Folder")
	folder.Name = "SWT_Payouts"
	folder.Parent = pg
	payoutFolder = folder

	displayed = HUD.money()
	target = displayed
	HUD.onMoney(onMoney)
	RunService.RenderStepped:Connect(stepMoney)

	task.spawn(function()
		local Net = require(Shared:WaitForChild("Net"))
		Net.Payout.OnClientEvent:Connect(function(worldPos: any, amount: any)
			if type(amount) ~= "number" or amount ~= amount then
				return
			end
			UITheme.sound("Ching")
			if typeof(worldPos) == "Vector3" then
				popPayout(worldPos, amount)
			end
		end)
		-- (the purchase chime is played by PadService at the pad; Toasts shows "Bought: X")
	end)
end

-- Context starts at require time so modules that require HUD get state even before HUD.Start.
startContext()

return HUD
