--!strict
-- PadLabels (ui, client): price colouring and labels on the OWNER's purchase pads.
--
-- PadService (systems) makes pads in plot.Pads: Models named by padId with attributes PadId, PadName,
-- Price, Kind, Dept, and a SurfaceGui "PadGui" on the Top part (TextLabels "Title" and "Price").
-- Client side (local only, other players see the server version):
--   * PadGui: Title = name, Price = Format.price (1.2K, 3.4M), coloured green when affordable and
--     red when not (gold for FREE).
--   * a floating BillboardGui above each pad: the name and a price pill, sized in studs so it
--     shrinks with distance like a real sign. Affordable pads bob gently.
-- Hidden pads (all parts transparent, attribute Shown/Visible = false, or Hidden = true) get no label.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local UITheme = require(Shared:WaitForChild("UITheme"))
local Format = require(Shared:WaitForChild("Format"))
local HUD = require(script.Parent:WaitForChild("HUD"))

local C = UITheme.Color
local LP = Players.LocalPlayer

local PadLabels = {}

local LABEL_Y = 3.6 -- studs above the pad top
local BOB = 0.28
local MAX_DIST = 70

type Entry = {
	model: Instance,
	id: string,
	name: string,
	price: number,
	top: BasePart?,
	billboard: BillboardGui,
	pill: Frame,
	pillStroke: UIStroke,
	priceLabel: TextLabel,
	nameLabel: TextLabel,
	conns: { RBXScriptConnection },
	phase: number,
	affordable: boolean,
	shown: boolean,
}

local entries: { [Instance]: Entry } = {}
local catalogById: { [string]: any } = {}
local folderConns: { RBXScriptConnection } = {}
local container: Folder? = nil

local function loadCatalog()
	task.spawn(function()
		local requireAny: (Instance) -> any = require :: any
		local ok, cat = pcall(requireAny, Config:WaitForChild("Catalog"))
		if ok and type(cat) == "table" and type(cat.Pads) == "table" then
			for _, p in cat.Pads do
				if type(p) == "table" and type(p.id) == "string" then
					catalogById[p.id] = p
				end
			end
			-- fill in names/prices that had no attributes
			for _, e in entries do
				local def = catalogById[e.id]
				if def then
					if e.name == e.id and type(def.name) == "string" then
						e.name = def.name
					end
				end
			end
		end
	end)
end

local function padId(m: Instance): string
	local a = m:GetAttribute("PadId")
	return if type(a) == "string" then a else m.Name
end

local function padName(m: Instance, id: string): string
	local a = m:GetAttribute("PadName")
	if type(a) == "string" and a ~= "" then
		return a
	end
	local def = catalogById[id]
	if def and type(def.name) == "string" then
		return def.name
	end
	return id
end

local function padPrice(m: Instance, id: string): number
	local a = m:GetAttribute("Price")
	if type(a) == "number" then
		return a
	end
	local def = catalogById[id]
	if def and type(def.price) == "number" then
		return def.price
	end
	return 0
end

local function findTop(m: Instance): BasePart?
	local t = m:FindFirstChild("Top", true)
	if t and t:IsA("BasePart") then
		return t
	end
	if m:IsA("Model") and m.PrimaryPart then
		return m.PrimaryPart
	end
	if m:IsA("BasePart") then
		return m
	end
	return m:FindFirstChildWhichIsA("BasePart", true)
end

local function isShown(e: Entry): boolean
	local m = e.model
	if m:GetAttribute("Shown") == false or m:GetAttribute("Visible") == false or m:GetAttribute("Hidden") == true then
		return false
	end
	local top = e.top
	if top and top.Parent and top.Name ~= "Root" then
		return top.Transparency < 0.99
	end
	-- no visible Top: shown if any non-Root part is visible
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Root" and d.Transparency < 0.99 then
			return true
		end
	end
	return false
end

local function priceColors(price: number, affordable: boolean): (Color3, Color3)
	if price <= 0 then
		return C.Gold, C.GoldDark
	elseif affordable then
		return C.Afford, C.GreenDark
	end
	return C.CantAfford, C.RedDark
end

-- recolour the server's SurfaceGui on Top (local change only)
local function paintPadGui(e: Entry)
	local top = e.top
	local gui = top and top:FindFirstChild("PadGui")
	if not gui then
		local any = e.model:FindFirstChild("PadGui", true)
		gui = any
	end
	if not gui then
		return
	end
	local title = gui:FindFirstChild("Title", true)
	if title and title:IsA("TextLabel") and title.Text ~= e.name then
		title.Text = e.name
	end
	local price = gui:FindFirstChild("Price", true)
	if price and price:IsA("TextLabel") then
		local want = Format.price(e.price)
		if price.Text ~= want then
			price.Text = want
		end
		local fill = priceColors(e.price, e.affordable)
		price.TextColor3 = fill
	end
end

local function paint(e: Entry, money: number)
	e.affordable = money >= e.price
	local fill, edge = priceColors(e.price, e.affordable)
	e.pill.BackgroundColor3 = fill
	e.pillStroke.Color = edge
	e.priceLabel.Text = Format.price(e.price)
	local ls = e.priceLabel:FindFirstChildOfClass("UIStroke")
	if ls then
		ls.Color = edge
	end
	e.nameLabel.Text = e.name
	paintPadGui(e)
end

local function makeBillboard(top: BasePart?, model: Instance): (BillboardGui, Frame, UIStroke, TextLabel, TextLabel)
	local bb = Instance.new("BillboardGui")
	bb.Name = "SWT_PadLabel"
	bb.Adornee = (top or (if model:IsA("Model") then model.PrimaryPart else nil)) :: any
	bb.Size = UDim2.fromScale(7.5, 3) -- studs
	bb.LightInfluence = 0
	bb.MaxDistance = MAX_DIST
	bb.AlwaysOnTop = false
	bb.ResetOnSpawn = false
	bb.StudsOffsetWorldSpace = Vector3.new(0, LABEL_Y, 0)
	bb.Parent = container

	local name = UITheme.label({
		name = "Name",
		text = "",
		color = C.White,
		stroke = C.Ink,
		strokeThickness = 2,
		size = UDim2.fromScale(1, 0.44),
		parent = bb,
	})
	name.TextScaled = true
	local nameCap = Instance.new("UITextSizeConstraint")
	nameCap.MaxTextSize = 34
	nameCap.Parent = name

	local pill = UITheme.frame("Pill", UDim2.fromScale(0.6, 0.5), C.Afford, bb)
	pill.AnchorPoint = Vector2.new(0.5, 1)
	pill.Position = UDim2.fromScale(0.5, 1)
	UITheme.corner(pill, UITheme.Pill)
	local pillStroke = UITheme.stroke(pill, C.GreenDark, 2)

	local price = UITheme.label({
		name = "Price",
		text = "",
		color = C.White,
		stroke = C.GreenDark,
		strokeThickness = 1.5,
		size = UDim2.fromScale(0.86, 0.8),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		parent = pill,
	})
	price.TextScaled = true
	local priceCap = Instance.new("UITextSizeConstraint")
	priceCap.MaxTextSize = 32
	priceCap.Parent = price
	return bb, pill, pillStroke, price, name
end

local function untrack(m: Instance)
	local e = entries[m]
	if not e then
		return
	end
	entries[m] = nil
	for _, c in e.conns do
		c:Disconnect()
	end
	e.billboard:Destroy()
end

local function track(m: Instance)
	if entries[m] or not (m:IsA("Model") or m:IsA("BasePart")) then
		return
	end
	local id = padId(m)
	local top = findTop(m)
	local bb, pill, pillStroke, priceLabel, nameLabel = makeBillboard(top, m)
	local e: Entry = {
		model = m,
		id = id,
		name = padName(m, id),
		price = padPrice(m, id),
		top = top,
		billboard = bb,
		pill = pill,
		pillStroke = pillStroke,
		priceLabel = priceLabel,
		nameLabel = nameLabel,
		conns = {},
		phase = math.random() * math.pi * 2,
		affordable = false,
		shown = true,
	}
	entries[m] = e
	local function refreshAttrs()
		e.name = padName(m, id)
		e.price = padPrice(m, id)
		if not e.top or not e.top.Parent then
			e.top = findTop(m)
			bb.Adornee = e.top :: any
		end
		paint(e, HUD.money())
	end
	table.insert(e.conns, m.AttributeChanged:Connect(refreshAttrs))
	-- the Top part / PadGui may stream in after the model
	table.insert(e.conns, m.DescendantAdded:Connect(function(d: Instance)
		if d.Name == "Top" or d.Name == "PadGui" or d:IsA("TextLabel") then
			task.defer(refreshAttrs)
		end
	end))
	refreshAttrs()
end

local function watchPlot(plot: Model?)
	for _, c in folderConns do
		c:Disconnect()
	end
	table.clear(folderConns)
	for m in table.clone(entries) do
		untrack(m)
	end
	if not plot then
		return
	end
	task.spawn(function()
		local pads = plot:WaitForChild("Pads", 30)
		if not pads or HUD.plot() ~= plot then
			return
		end
		for _, m in pads:GetChildren() do
			track(m)
		end
		table.insert(folderConns, pads.ChildAdded:Connect(track))
		table.insert(folderConns, pads.ChildRemoved:Connect(untrack))
	end)
end

local clock = 0
local visAcc = 0
local function step(dt: number)
	clock += dt
	visAcc += dt
	local checkVis = visAcc > 0.25
	if checkVis then
		visAcc = 0
	end
	for _, e in entries do
		if checkVis then
			local s = isShown(e)
			if s ~= e.shown then
				e.shown = s
				e.billboard.Enabled = s
			end
			if s then
				paintPadGui(e) -- the server may rewrite its PadGui; keep our local colours on it
			end
		end
		if e.shown then
			local y = LABEL_Y
			if e.affordable then
				y += BOB * math.sin(clock * 2.6 + e.phase)
			end
			e.billboard.StudsOffsetWorldSpace = Vector3.new(0, y, 0)
		end
	end
end

function PadLabels.Start()
	local folder = Instance.new("Folder")
	folder.Name = "SWT_PadLabels"
	folder.Parent = LP:WaitForChild("PlayerGui")
	container = folder

	loadCatalog()
	HUD.onPlot(watchPlot)
	HUD.onMoney(function(money: number)
		for _, e in entries do
			paint(e, money)
		end
	end)
	RunService.RenderStepped:Connect(step)
end

return PadLabels
