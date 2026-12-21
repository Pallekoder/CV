--!strict
-- SortGame (gameplay, client): when a wrapped gift waits in the sorter hopper and
-- the player is at the sorter, show the gift's tag big and one large chute button
-- per owned chute. Tapping sends Net.Action("Sort", itemId, color). A wrong colour
-- gets a soft bonk from the server (Net.Fx "SortState" ok=false) and a shake here.
-- The in-world buttons on the Sorter model also work (Interact).
--
-- Reads (set by the server): item Root attributes Stop="Sort" and Tag; the Sorter
-- model's attribute Chutes ("Red,Green,Blue"); the plot attribute Worker_Sort.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local UITheme = require(Shared:WaitForChild("UITheme"))

local SortGame = {}

local player = Players.LocalPlayer
local NEAR = 22 -- studs from the sorter to show the panel
local FOCUS_TIME = 6 -- after tapping the gift, show the panel even while an elf sorts

local gui: ScreenGui? = nil
local panel: UITheme.Panel? = nil
local tagCard: Frame? = nil
local tagText: TextLabel? = nil
local hint: TextLabel? = nil
local buttonRow: Frame? = nil
local buttons: { [string]: UITheme.Button } = {}
local highlight: Highlight? = nil

local current: { id: string, tag: string, model: Model }? = nil
local chutesKey = ""
local focusUntil = 0

local function myPlot(): Instance?
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, p in plots:GetChildren() do
		if p:GetAttribute("OwnerUserId") == player.UserId then
			return p
		end
	end
	return nil
end

local function findSorter(plot: Instance): Model?
	local built = plot:FindFirstChild("Built")
	if not built then
		return nil
	end
	local s = built:FindFirstChild("Sorter", true)
	if s and s:IsA("Model") then
		return s
	end
	return nil
end

local function chutesOf(sorter: Model?): { string }
	local attr = sorter and sorter:GetAttribute("Chutes")
	local out = {}
	if type(attr) == "string" and attr ~= "" then
		for c in string.gmatch(attr, "[^,]+") do
			table.insert(out, c)
		end
	end
	if #out == 0 then
		out = { "Red", "Green" }
	end
	return out
end

local function waitingGift(plot: Instance): (string?, string?, Model?)
	local items = plot:FindFirstChild("Items")
	if not items then
		return nil, nil, nil
	end
	for _, m in items:GetChildren() do
		local root = m:FindFirstChild("Root")
		if root and m:IsA("Model") and root:GetAttribute("Stop") == "Sort" then
			local id = root:GetAttribute("ItemId")
			local tag = root:GetAttribute("Tag")
			if id ~= nil and type(tag) == "string" then
				return tostring(id), tag, m
			end
		end
	end
	return nil, nil, nil
end

local function build()
	if gui then
		return
	end
	local g = UITheme.screen("SWT_SortGame", UITheme.Order.Game)
	g.Enabled = false
	gui = g

	local p = UITheme.panel("Sort", UDim2.fromOffset(560, 190), "pine")
	p.Instance.AnchorPoint = Vector2.new(0.5, 1)
	p.Instance.Position = UDim2.new(0.5, 0, 1, -150)
	p.Instance.Parent = g
	UITheme.autoScale(p.Instance, { fit = Vector2.new(590, 230) })
	UITheme.titleRibbon(p.Body, "Sort it!", 200)
	panel = p

	local card = UITheme.frame("Tag", UDim2.fromOffset(130, 120), UITheme.Color.Red, p.Body)
	card.Position = UDim2.fromOffset(18, 40)
	card.ZIndex = 4
	UITheme.corner(card, UDim.new(0, 14))
	UITheme.stroke(card, UITheme.Color.Cream, 4)
	-- the tag's string hole, like the card on the box
	local hole = UITheme.frame("Hole", UDim2.fromOffset(16, 16), UITheme.Color.Pine, card)
	hole.AnchorPoint = Vector2.new(0.5, 0)
	hole.Position = UDim2.new(0.5, 0, 0, 8)
	hole.ZIndex = 5
	UITheme.corner(hole, UITheme.Pill)
	tagText = UITheme.label({
		name = "Name",
		text = "RED",
		textSize = 30,
		color = UITheme.Color.White,
		stroke = UITheme.Color.Shadow,
		strokeThickness = 2,
		size = UDim2.new(1, 0, 0, 40),
		position = UDim2.fromOffset(0, 50),
		zIndex = 5,
		parent = card,
	})
	tagCard = card

	hint = UITheme.label({
		name = "Hint",
		text = "Send it down the matching chute",
		textSize = 18,
		font = UITheme.FontBody,
		color = UITheme.Color.Snow,
		size = UDim2.new(1, -180, 0, 24),
		position = UDim2.fromOffset(164, 40),
		xAlign = Enum.TextXAlignment.Left,
		zIndex = 4,
		parent = p.Body,
	})

	local row = UITheme.frame("Chutes", UDim2.new(1, -182, 0, 84), nil, p.Body)
	row.Position = UDim2.fromOffset(164, 76)
	row.ZIndex = 4
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row
	buttonRow = row
end

local function rebuildButtons(colors: { string })
	local key = table.concat(colors, ",")
	if key == chutesKey then
		return
	end
	chutesKey = key
	for _, b in buttons do
		b:Destroy()
	end
	table.clear(buttons)
	local row = buttonRow
	if not row then
		return
	end
	for i, c in colors do
		local color = c
		local b = UITheme.button({
			name = "Chute" .. color,
			text = string.upper(color),
			size = UDim2.fromOffset(84, 76),
			textSize = 22,
			color = UITheme.TagColor[color] or UITheme.Color.Grey,
			sound = "UIClick",
			onClick = function()
				SortGame.send(color)
			end,
			parent = row,
		})
		b.Instance.LayoutOrder = i
		buttons[color] = b
	end
end

function SortGame.currentItem(): string?
	return if current then (current :: any).id else nil
end

function SortGame.focus(_itemId: string?)
	focusUntil = os.clock() + FOCUS_TIME
end

function SortGame.send(color: string)
	local c = current
	if not c then
		return
	end
	Net.Action:FireServer("Sort", c.id, color)
end

local function setHighlight(model: Model?, color: Color3?)
	if not model then
		if highlight then
			highlight.Adornee = nil
			highlight.Enabled = false
		end
		return
	end
	local h = highlight
	if not h then
		local nh = Instance.new("Highlight")
		nh.Name = "SWT_SortHighlight"
		nh.FillTransparency = 1
		nh.OutlineTransparency = 0
		nh.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		nh.Parent = player:WaitForChild("PlayerGui")
		highlight = nh
		h = nh
	end
	local hh = h :: Highlight
	hh.Adornee = model
	hh.OutlineColor = color or UITheme.Color.Gold
	hh.Enabled = true
end

local function update()
	local plot = myPlot()
	local id, tag, model = nil, nil, nil
	local sorter: Model? = nil
	if plot then
		sorter = findSorter(plot)
		id, tag, model = waitingGift(plot)
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local near = false
	if sorter and hrp and hrp:IsA("BasePart") then
		near = (sorter:GetPivot().Position - hrp.Position).Magnitude <= NEAR
	end
	local elf = plot ~= nil and (plot :: Instance):GetAttribute("Worker_Sort") == true
	local show = id ~= nil and near and (not elf or os.clock() < focusUntil)
	if not show or not id or not tag or not model then
		current = nil
		setHighlight(nil)
		if gui then
			gui.Enabled = false
		end
		return
	end
	build()
	rebuildButtons(chutesOf(sorter))
	local col = UITheme.TagColor[tag] or UITheme.Color.Grey
	local isNew = current == nil or (current :: any).id ~= id
	current = { id = id, tag = tag, model = model }
	if tagCard then
		tagCard.BackgroundColor3 = col
	end
	if tagText then
		tagText.Text = string.upper(tag)
	end
	setHighlight(model, col)
	local g = gui :: ScreenGui
	if not g.Enabled then
		g.Enabled = true
		if panel then
			UITheme.pop(panel.Body, 0.1)
		end
	elseif isNew and tagCard then
		UITheme.pop(tagCard, 0.2)
		if hint then
			hint.Text = "Send it down the matching chute"
		end
	end
end

local function onSortState(itemId: any, ok: any, color: any)
	local c = current
	-- ids are compared as strings on both sides (the server sends tostring(item.id))
	if not c or tostring(c.id) ~= tostring(itemId) then
		return
	end
	if ok == false then
		local b = if type(color) == "string" then buttons[color] else nil
		if b then
			UITheme.shake(b.Face)
		end
		if hint then
			hint.Text = "Bonk! Check the tag colour"
		end
	end
end

function SortGame.Start()
	Net.Fx.OnClientEvent:Connect(function(cue: any, ...: any)
		if cue == "SortState" then
			local a, b, c = ...
			onSortState(a, b, c)
		end
	end)
	task.spawn(function()
		while true do
			local ok, err = pcall(update :: any)
			if not ok then
				warn("[SortGame]", err)
			end
			task.wait(0.15)
		end
	end)
end

return SortGame
