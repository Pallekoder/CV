--!strict
--[[ Builders/UpgradeSign (systems) - a small post-and-board sign that opens a machine's upgrade
panel when tapped. Used for machines whose own parts are job buttons (Sorter, loading bays).

	UpgradeSign.build(worldCF, machineId, title) -> Model
		Model "UpgradeSign_<machineId>" with attribute UpgradeMachine; the Board part carries the
		ClickDetector "Upgrade" and a SurfaceGui "SignGui" (TextLabels "Title", "Level").
]]

local UpgradeSign = {}

local WOOD = Color3.fromRGB(122, 78, 46)
local CREAM = Color3.fromRGB(250, 238, 210)
local RED = Color3.fromRGB(196, 40, 48)

local function part(name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

function UpgradeSign.build(cf: CFrame, machineId: string, title: string): Model
	local m = Instance.new("Model")
	m.Name = "UpgradeSign_" .. machineId
	m:SetAttribute("UpgradeMachine", machineId)
	local post = part("Post", Vector3.new(0.5, 4.2, 0.5), cf * CFrame.new(0, 2.1, 0.2), WOOD, Enum.Material.Wood, m)
	local board = part("Board", Vector3.new(3.4, 2, 0.3), cf * CFrame.new(0, 4.6, 0), CREAM, Enum.Material.SmoothPlastic, m)
	part("Trim", Vector3.new(3.7, 0.25, 0.4), cf * CFrame.new(0, 5.65, 0), RED, Enum.Material.SmoothPlastic, m)
	m.PrimaryPart = post
	board:SetAttribute("UpgradeMachine", machineId)

	local cd = Instance.new("ClickDetector")
	cd.Name = "Upgrade"
	cd.MaxActivationDistance = 40
	cd.Parent = board

	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0.2
	local t = Instance.new("TextLabel")
	t.Name = "Title"
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 0.55)
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = RED
	t.Text = "UPGRADE"
	t.Parent = gui
	local l = Instance.new("TextLabel")
	l.Name = "Level"
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromScale(0, 0.55)
	l.Size = UDim2.fromScale(1, 0.4)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = Color3.fromRGB(60, 40, 30)
	l.Text = title
	l.Parent = gui
	gui.Parent = board
	return m
end

return UpgradeSign
