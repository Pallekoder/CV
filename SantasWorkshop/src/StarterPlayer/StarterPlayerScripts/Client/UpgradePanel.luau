--!strict
-- UpgradePanel (ui, client): tap an upgradable machine (its ClickDetector "Upgrade", on a model with
-- attribute UpgradeMachine) and this panel opens: machine name, level, the next upgrade's name,
-- description and price, a Buy button (Net.BuyUpgrade), the max-level state, and the list of all
-- upgrades with checkmarks. It also floats a small badge over each of the owner's upgradable
-- machines: a bobbing green "UPGRADE!" while one is affordable.
--
-- Layout (design px, autoScaled): 600 x 320, bottom centre, clear of the money bar and of both
-- bottom corners. Left column: the scrolling list. Right column: level, next-upgrade card and the
-- Buy button (276 x 62), so the button sits right of centre: away from the thumbstick side and
-- left of the jump button. Buttons are 62 px, so >= 44 px on the smallest phone (scale 0.72).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local UITheme = require(Shared:WaitForChild("UITheme"))
local Format = require(Shared:WaitForChild("Format"))
local HUD = require(script.Parent:WaitForChild("HUD"))
local Guide = require(script.Parent:WaitForChild("Guide"))

local C = UITheme.Color
local LP = Players.LocalPlayer

local UpgradePanel = {}

local W, H = 600, 320
local LIST_X, LIST_W = 22, 260 -- left column: all upgrades
local INFO_X, INFO_W = 302, 276 -- right column: level, next upgrade, Buy
local ROW_H, ROW_GAP = 40, 6
local CLOSE_DIST = 45 -- studs: walking away closes the panel

local Catalog: any = nil
local Net: any = nil

type Upgrade = { name: string, desc: string, price: number }

type Badge = {
	machineId: string,
	holder: Instance,
	bb: BillboardGui,
	pill: Frame,
	stroke: UIStroke,
	text: TextLabel,
	arrow: Frame,
	baseY: number,
	ready: boolean,
}

-- panel widgets
local panel: Frame? = nil
local titleText: TextLabel? = nil
local levelText: TextLabel? = nil
local levelPill: Frame? = nil
local cardHeader: TextLabel? = nil
local cardName: TextLabel? = nil
local cardDesc: TextLabel? = nil
local buyButton: UITheme.Button? = nil
local listHeader: TextLabel? = nil
local list: ScrollingFrame? = nil

local openMachine: string? = nil
local openHolder: Instance? = nil
local pending: { machine: string, level: number, at: number }? = nil
local lastLevel: { [string]: number } = {}

local badges: { [Instance]: Badge } = {}
local badgeFolder: Folder? = nil
local listKey = ""
local plotConns: { RBXScriptConnection } = {}

---------------------------------------------------------------------------
-- data
---------------------------------------------------------------------------

local function upgradesFor(machineId: string): { Upgrade }
	local ups = Catalog and Catalog.Upgrades and Catalog.Upgrades[machineId]
	if type(ups) == "table" then
		return ups :: any
	end
	return {}
end

local function levelOf(machineId: string): number
	local s = HUD.state()
	if not s then
		return if machineId == "Dropper" then 1 else 0
	end
	return Guide.level(s, machineId)
end

local function machineName(machineId: string): string
	return Guide.MachineName[machineId] or machineId
end

local function machineOf(inst: Instance): string?
	local cur: Instance? = inst
	while cur and cur ~= workspace do
		local a = cur:GetAttribute("UpgradeMachine")
		if type(a) == "string" then
			return a
		end
		cur = cur.Parent
	end
	return nil
end

local function holderPosition(holder: Instance): Vector3?
	if holder:IsA("BasePart") then
		return holder.Position
	elseif holder:IsA("Model") then
		return holder:GetPivot().Position
	end
	return nil
end

---------------------------------------------------------------------------
-- panel
---------------------------------------------------------------------------

local function row(parent: Instance, i: number, up: Upgrade, state: string, money: number)
	-- state: "owned" | "next" | "locked"
	local r = UITheme.frame("Row" .. i, UDim2.new(1, -10, 0, ROW_H), nil, parent)
	r.LayoutOrder = i
	if state == "next" then
		r.BackgroundTransparency = 0.35
		r.BackgroundColor3 = C.GoldLight
		UITheme.corner(r, UDim.new(0, 10))
		UITheme.stroke(r, C.Gold, 2)
	end

	local circleColor = if state == "owned" then C.Green elseif state == "next" then C.Gold else C.Grey
	local circle = UITheme.frame("Status", UDim2.fromOffset(28, 28), circleColor, r)
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.Position = UDim2.new(0, 20, 0.5, 0)
	UITheme.corner(circle, UITheme.Pill)
	UITheme.stroke(circle, UITheme.darker(circleColor, 0.35), 2)
	if state == "owned" then
		local chk = UITheme.check(18, C.White, circle)
		chk.AnchorPoint = Vector2.new(0.5, 0.5)
		chk.Position = UDim2.fromScale(0.5, 0.5)
	else
		UITheme.label({
			name = "Num",
			text = tostring(i),
			textSize = 16,
			color = C.White,
			stroke = UITheme.darker(circleColor, 0.45),
			strokeThickness = 1.5,
			parent = circle,
		})
	end

	local n = UITheme.label({
		name = "Name",
		text = up.name,
		textSize = 17,
		color = if state == "locked" then C.InkSoft else C.Ink,
		xAlign = Enum.TextXAlignment.Left,
		size = UDim2.new(1, -42 - 80, 1, 0),
		position = UDim2.fromOffset(42, 0),
		parent = r,
	})
	n.TextTruncate = Enum.TextTruncate.AtEnd

	local priceText: string
	local priceColor: Color3
	if state == "owned" then
		priceText = "Owned"
		priceColor = C.GreenDark
	elseif state == "next" then
		priceText = Format.price(up.price)
		priceColor = if money >= up.price then C.GreenDark else C.RedDark
	else
		priceText = Format.price(up.price)
		priceColor = C.GreyDark
	end
	UITheme.label({
		name = "Price",
		text = priceText,
		textSize = 16,
		color = priceColor,
		xAlign = Enum.TextXAlignment.Right,
		size = UDim2.new(0, 74, 1, 0),
		position = UDim2.new(1, -6, 0, 0),
		anchor = Vector2.new(1, 0),
		parent = r,
	})
end

local function refreshPanel()
	local m = openMachine
	local p = panel
	if not m or not p then
		return
	end
	local ups = upgradesFor(m)
	local lv = levelOf(m)
	local money = HUD.money()
	local nextUp: Upgrade? = ups[lv + 1]
	local maxed = nextUp == nil

	if pending and (lv > pending.level or os.clock() - pending.at > 2) then
		pending = nil
	end

	local tt, lt, ch, cn, cd, bb, lh, ls = titleText, levelText, cardHeader, cardName, cardDesc, buyButton, listHeader, list
	if not (tt and lt and ch and cn and cd and bb and lh and ls) then
		return
	end
	tt.Text = machineName(m)
	lt.Text = if maxed then "MAX LEVEL" else string.format("Level %d of %d", lv, #ups)
	lh.Text = string.format("Upgrades  %d/%d", math.min(lv, #ups), #ups)

	if nextUp then
		ch.Text = "NEXT UPGRADE"
		cn.Text = nextUp.name
		cd.Text = nextUp.desc or ""
		bb.Instance.Visible = true
		if pending then
			bb:SetEnabled(false)
			bb:SetText("Buying...")
		elseif money >= nextUp.price then
			bb:SetEnabled(true)
			bb:SetColor(C.Green)
			bb:SetText("Buy  " .. Format.price(nextUp.price))
		else
			bb:SetEnabled(false)
			bb:SetText("Need " .. Format.price(nextUp.price - money) .. " more")
		end
	else
		ch.Text = "ALL DONE"
		cn.Text = "Fully upgraded!"
		cd.Text = "Every upgrade for this machine is bought. It keeps earning while you work down the line."
		bb.Instance.Visible = false
	end

	-- rebuild the list only when what it shows changes (machine, level, next affordable)
	local key = string.format("%s|%d|%s", m, lv, tostring(nextUp ~= nil and money >= nextUp.price))
	if key == listKey then
		return
	end
	listKey = key
	for _, c in ls:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	for i, up in ups do
		local st = if i <= lv then "owned" elseif i == lv + 1 then "next" else "locked"
		row(ls, i, up, st, money)
	end
	-- keep the next upgrade in view
	local nextIndex = math.min(lv + 1, #ups)
	ls.CanvasPosition = Vector2.new(0, math.max(0, (nextIndex - 3) * (ROW_H + ROW_GAP)))
end

local function close()
	local p = panel
	if not p or not openMachine then
		return
	end
	openMachine = nil
	openHolder = nil
	UITheme.tween(p, 0.22, { Position = UDim2.new(0.5, 0, 1, H + 80) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	task.delay(0.23, function()
		if not openMachine then
			p.Visible = false
		end
	end)
end

local function open(machineId: string, holder: Instance)
	local p = panel
	if not p then
		return
	end
	local wasOpen = openMachine ~= nil
	openMachine = machineId
	openHolder = holder
	listKey = ""
	lastLevel[machineId] = levelOf(machineId)
	refreshPanel()
	if not wasOpen then
		p.Visible = true
		p.Position = UDim2.new(0.5, 0, 1, H + 80)
		UITheme.tween(p, 0.35, { Position = UDim2.new(0.5, 0, 1, -16) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		UITheme.sound("Pop", 0.6)
	else
		local lp = levelPill
		if lp then
			UITheme.pop(lp, 0.1)
		end
	end
end

local function buy()
	local m = openMachine
	if not m or pending then
		return
	end
	local ups = upgradesFor(m)
	local lv = levelOf(m)
	local up = ups[lv + 1]
	if not up then
		return
	end
	if HUD.money() < up.price then
		local b = buyButton
		if b then
			UITheme.shake(b.Face)
		end
		return
	end
	pending = { machine = m, level = lv, at = os.clock() }
	refreshPanel()
	if Net then
		Net.BuyUpgrade:FireServer(m)
	end
	task.delay(2.05, refreshPanel) -- clears the pending state if the server said no
end

local function buildPanel()
	local g = UITheme.screen("SWT_Upgrade", UITheme.Order.Panel)
	local pnl = UITheme.panel("UpgradePanel", UDim2.fromOffset(W, H), "cream")
	local holder = pnl.Instance
	holder.AnchorPoint = Vector2.new(0.5, 1)
	holder.Position = UDim2.new(0.5, 0, 1, -16)
	holder.Visible = false
	holder.Active = true -- swallow taps so they don't reach the world behind
	holder.Parent = g
	-- fit = body + outline/shadow + title ribbon / close button overhang above the top edge
	UITheme.autoScale(holder, { fit = Vector2.new(W + 40, H + 36), margin = Vector2.new(24, 24), reserveTop = 72 })
	panel = holder
	local body = pnl.Body
	body.Active = true

	local rib = UITheme.titleRibbon(body, "Upgrade", 300)
	titleText = rib:FindFirstChild("Text") :: TextLabel?

	local closeBtn = UITheme.iconButton("Close", 62, C.Red, UITheme.cross, close)
	closeBtn.Instance.AnchorPoint = Vector2.new(0.5, 0.5)
	closeBtn.Instance.Position = UDim2.new(1, -10, 0, 10)
	closeBtn.Instance.ZIndex = 8
	closeBtn.Instance.Parent = body

	-- right column: level, next upgrade, Buy
	-- shorter than the column so the close button (corner, 62 px) never covers it
	local lp = UITheme.frame("Level", UDim2.fromOffset(INFO_W - 60, 34), C.Pine, body)
	lp.Position = UDim2.fromOffset(INFO_X, 34)
	UITheme.corner(lp, UITheme.Pill)
	UITheme.stroke(lp, C.Gold, 2)
	levelPill = lp
	levelText = UITheme.label({ name = "Text", text = "", textSize = 20, color = C.GoldLight, parent = lp })

	local card = UITheme.frame("Next", UDim2.fromOffset(INFO_W, 150), C.CreamDark, body)
	card.Position = UDim2.fromOffset(INFO_X, 78)
	UITheme.corner(card, UDim.new(0, 12))
	UITheme.stroke(card, C.GoldDark, 2)
	cardHeader = UITheme.label({
		name = "Header",
		text = "NEXT UPGRADE",
		textSize = 15,
		color = C.InkSoft,
		xAlign = Enum.TextXAlignment.Left,
		size = UDim2.fromOffset(INFO_W - 24, 18),
		position = UDim2.fromOffset(12, 8),
		parent = card,
	})
	local nameLabel = UITheme.label({
		name = "Name",
		text = "",
		textSize = 26,
		color = C.Ink,
		xAlign = Enum.TextXAlignment.Left,
		size = UDim2.fromOffset(INFO_W - 24, 32),
		position = UDim2.fromOffset(12, 28),
		parent = card,
	})
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	cardName = nameLabel
	cardDesc = UITheme.label({
		name = "Desc",
		text = "",
		textSize = 18,
		font = UITheme.FontBody,
		color = C.InkSoft,
		wrap = true,
		xAlign = Enum.TextXAlignment.Left,
		yAlign = Enum.TextYAlignment.Top,
		size = UDim2.fromOffset(INFO_W - 24, 80),
		position = UDim2.fromOffset(12, 64),
		parent = card,
	})

	buyButton = UITheme.button({
		name = "Buy",
		text = "Buy",
		size = UDim2.fromOffset(INFO_W, 62),
		position = UDim2.fromOffset(INFO_X, 240),
		color = C.Green,
		textSize = 26,
		sound = "UIClick",
		onClick = buy,
		parent = body,
	})

	-- left column: every upgrade
	listHeader = UITheme.label({
		name = "ListHeader",
		text = "Upgrades",
		textSize = 18,
		color = C.Ink,
		xAlign = Enum.TextXAlignment.Left,
		size = UDim2.fromOffset(LIST_W, 34),
		position = UDim2.fromOffset(LIST_X + 4, 34),
		parent = body,
	})
	local sf = Instance.new("ScrollingFrame")
	sf.Name = "List"
	sf.Size = UDim2.fromOffset(LIST_W, 228)
	sf.Position = UDim2.fromOffset(LIST_X, 74)
	sf.BackgroundColor3 = C.CreamDark
	sf.BackgroundTransparency = 0.4
	sf.BorderSizePixel = 0
	sf.ScrollBarThickness = 6
	sf.ScrollBarImageColor3 = C.InkSoft
	sf.ScrollingDirection = Enum.ScrollingDirection.Y
	sf.CanvasSize = UDim2.new()
	sf.AutomaticCanvasSize = Enum.AutomaticSize.Y
	sf.Parent = body
	UITheme.corner(sf, UDim.new(0, 12))
	UITheme.padding(sf, 6, 4, 6, 4)
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, ROW_GAP)
	layout.Parent = sf
	list = sf
end

---------------------------------------------------------------------------
-- machine badges + ClickDetector hookup
---------------------------------------------------------------------------

-- The badge is a call to action: it only shows while an upgrade is affordable (the server's
-- sign / the panel already show the level, so a permanent "Lv 3" would just be clutter).
local function refreshBadge(b: Badge, money: number)
	local ups = upgradesFor(b.machineId)
	local lv = levelOf(b.machineId)
	local nextUp = ups[lv + 1]
	b.ready = nextUp ~= nil and money >= nextUp.price
	b.bb.Enabled = b.ready
	if not b.ready then
		b.bb.StudsOffsetWorldSpace = Vector3.new(0, b.baseY, 0)
	end
	if #ups == 0 then
		b.text.Text = "UPGRADE"
		b.pill.BackgroundColor3 = C.Pine
		b.stroke.Color = C.Gold
		b.arrow.Visible = false
	elseif not nextUp then
		b.text.Text = "MAX"
		b.pill.BackgroundColor3 = C.Gold
		b.stroke.Color = C.GoldDark
		b.arrow.Visible = false
	elseif money >= nextUp.price then
		b.text.Text = "UPGRADE!"
		b.pill.BackgroundColor3 = C.Green
		b.stroke.Color = C.GreenDark
		b.arrow.Visible = true
	else
		b.text.Text = Format.level(lv)
		b.pill.BackgroundColor3 = C.Pine
		b.stroke.Color = C.Gold
		b.arrow.Visible = false
	end
end

local function makeBadge(machineId: string, holder: Instance): Badge?
	local adornee: BasePart? = nil
	local height = 4
	if holder:IsA("BasePart") then
		adornee = holder
		height = holder.Size.Y / 2 + 1.5
	elseif holder:IsA("Model") then
		adornee = holder.PrimaryPart or holder:FindFirstChildWhichIsA("BasePart", true)
		local ok, size = pcall(function()
			return holder:GetExtentsSize()
		end)
		if ok and adornee then
			-- AssetLib roots sit at the ground centre; the badge floats just over the top
			local pivotY = holder:GetPivot().Position.Y
			height = (pivotY - adornee.Position.Y) + size.Y + 1.5
		end
	end
	if not adornee then
		return nil
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "SWT_UpgradeBadge"
	bb.Adornee = adornee
	bb.Size = UDim2.fromOffset(150, 64)
	bb.LightInfluence = 0
	bb.MaxDistance = 90
	bb.ResetOnSpawn = false
	bb.StudsOffsetWorldSpace = Vector3.new(0, height, 0)
	bb.ClipsDescendants = false
	bb.Parent = badgeFolder

	local inner = UITheme.frame("Inner", UDim2.fromOffset(150, 64), nil, bb)
	inner.AnchorPoint = Vector2.new(0.5, 0.5)
	inner.Position = UDim2.fromScale(0.5, 0.5)
	UITheme.autoScale(inner)
	local pill = UITheme.frame("Pill", UDim2.fromOffset(132, 40), C.Pine, inner)
	pill.AnchorPoint = Vector2.new(0.5, 1)
	pill.Position = UDim2.new(0.5, 0, 1, -4)
	UITheme.corner(pill, UITheme.Pill)
	local stroke = UITheme.stroke(pill, C.Gold, 2.5)
	local text = UITheme.label({
		name = "Text",
		text = "",
		textSize = 20,
		color = C.White,
		stroke = C.PineDark,
		strokeThickness = 1.5,
		parent = pill,
	})
	-- up arrow (a chevron turned over) above the pill when an upgrade is affordable
	local arrow = UITheme.chevron(26, C.Afford, inner)
	arrow.Rotation = 180
	arrow.AnchorPoint = Vector2.new(0.5, 1)
	arrow.Position = UDim2.new(0.5, 0, 1, -42)
	arrow.Visible = false
	local b: Badge = {
		machineId = machineId,
		holder = holder,
		bb = bb,
		pill = pill,
		stroke = stroke,
		text = text,
		arrow = arrow,
		baseY = height,
		ready = false,
	}
	refreshBadge(b, HUD.money())
	return b
end

local function hookDetector(cd: ClickDetector)
	if cd.Name ~= "Upgrade" then
		return
	end
	local holder = cd.Parent
	if not holder then
		return
	end
	local machineId = machineOf(holder)
	if not machineId then
		-- the attribute may replicate a moment after the detector
		task.wait(0.5)
		machineId = machineOf(holder)
		if not machineId then
			return
		end
	end
	local mId: string = machineId :: string
	local conn = cd.MouseClick:Connect(function(who: Player)
		if who == LP then
			open(mId, holder)
		end
	end)
	table.insert(plotConns, conn)
	if not badges[cd] then
		local b = makeBadge(mId, holder)
		if b then
			badges[cd] = b
			table.insert(
				plotConns,
				cd.AncestryChanged:Connect(function()
					if not cd:IsDescendantOf(workspace) then
						local old = badges[cd]
						badges[cd] = nil
						if old then
							old.bb:Destroy()
						end
						if openHolder == holder then
							close()
						end
					end
				end)
			)
		end
	end
end

local function watchPlot(plot: Model?)
	for _, c in plotConns do
		c:Disconnect()
	end
	table.clear(plotConns)
	for cd, b in badges do
		b.bb:Destroy()
		badges[cd] = nil
	end
	close()
	if not plot then
		return
	end
	task.spawn(function()
		local built = plot:WaitForChild("Built", 30)
		if not built or HUD.plot() ~= plot then
			return
		end
		for _, d in built:GetDescendants() do
			if d:IsA("ClickDetector") then
				task.spawn(hookDetector, d)
			end
		end
		table.insert(
			plotConns,
			built.DescendantAdded:Connect(function(d: Instance)
				if d:IsA("ClickDetector") then
					task.spawn(hookDetector, d)
				end
			end)
		)
	end)
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------

function UpgradePanel.open(machineId: string)
	-- for other modules / debugging: open without a source part (no walk-away close)
	open(machineId, workspace)
end

UpgradePanel.close = close

function UpgradePanel.Start()
	local folder = Instance.new("Folder")
	folder.Name = "SWT_UpgradeBadges"
	folder.Parent = LP:WaitForChild("PlayerGui")
	badgeFolder = folder
	buildPanel()
	HUD.onPlot(watchPlot)

	task.spawn(function()
		local requireAny: (Instance) -> any = require :: any
		Catalog = requireAny(Config:WaitForChild("Catalog"))
		refreshPanel()
		local money = HUD.money()
		for _, b in badges do
			refreshBadge(b, money)
		end
	end)
	task.spawn(function()
		Net = require(Shared:WaitForChild("Net"))
	end)

	HUD.onState(function()
		local m = openMachine
		if m then
			local lv = levelOf(m)
			local before = lastLevel[m]
			lastLevel[m] = lv
			if before and lv > before then
				local lp = levelPill
				if lp then
					UITheme.pop(lp, 0.25) -- UpgradeService plays the chime and the toast
				end
			end
		end
		refreshPanel()
		local money = HUD.money()
		for _, b in badges do
			refreshBadge(b, money)
		end
	end)
	HUD.onMoney(function(money: number)
		refreshPanel()
		for _, b in badges do
			refreshBadge(b, money)
		end
	end)

	-- walk-away close + badge bob
	local clock = 0
	RunService.RenderStepped:Connect(function(dt: number)
		clock += dt
		for _, b in badges do
			if b.ready then
				b.bb.StudsOffsetWorldSpace = Vector3.new(0, b.baseY + 0.35 * math.sin(clock * 3), 0)
			end
		end
		local h = openHolder
		if openMachine and h and h ~= workspace then
			local char = LP.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			local pos = holderPosition(h)
			if root and root:IsA("BasePart") and pos and (root.Position - pos).Magnitude > CLOSE_DIST then
				close()
			end
		end
	end)
end

return UpgradePanel
