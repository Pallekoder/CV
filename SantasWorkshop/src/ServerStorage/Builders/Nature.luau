--!strict
--[[ Builders/Nature (systems) - Part-built outdoor fallbacks, used by WorldService only while the
Outdoor art set is missing (the manifest placeholder is used once it exists, the real meshes in M2).
Each returns an anchored Model pivoted at its ground centre (front = -Z).

	Nature.pine(cf, tall?)  Nature.fence(cf)  Nature.lamp(cf)  Nature.sign(cf)  Nature.snowman(cf)
]]

local Nature = {}

local WHITE = Color3.fromRGB(248, 250, 255)
local PINE = Color3.fromRGB(34, 92, 64)
local TRUNK = Color3.fromRGB(104, 70, 46)
local RED = Color3.fromRGB(205, 42, 52)
local IRON = Color3.fromRGB(44, 46, 52)
local WARM = Color3.fromRGB(255, 214, 140)
local CREAM = Color3.fromRGB(246, 232, 200)

local function part(m: Model, name: string, shape: Enum.PartType?, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = m
	return p
end

local function finish(m: Model, cf: CFrame): Model
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(0.2, 0.2, 0.2)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.CFrame = CFrame.new()
	root.Parent = m
	m.PrimaryPart = root
	m:PivotTo(cf)
	m:SetAttribute("Placeholder", true)
	return m
end

local UP = CFrame.Angles(0, 0, math.pi / 2) -- cylinder X axis -> Y

function Nature.pine(cf: CFrame, tall: boolean?): Model
	local m = Instance.new("Model")
	m.Name = if tall then "PineTreeTall" else "PineTree"
	local k = if tall then 1.5 else 1
	part(m, "Trunk", Enum.PartType.Cylinder, Vector3.new(2.5 * k, 1.4 * k, 1.4 * k), CFrame.new(0, 1.25 * k, 0) * UP, TRUNK, Enum.Material.Wood)
	for i = 0, 2 do
		local r = (6 - i * 1.6) * k
		local y = (2.5 + i * 3.2) * k
		part(m, "Tier", Enum.PartType.Cylinder, Vector3.new(3.4 * k, r, r), CFrame.new(0, y + 1.7 * k, 0) * UP, PINE, Enum.Material.SmoothPlastic)
		part(m, "Snow", Enum.PartType.Cylinder, Vector3.new(0.5 * k, r * 0.8, r * 0.8), CFrame.new(0, y + 3.5 * k, 0) * UP, WHITE, Enum.Material.Snow)
	end
	part(m, "Top", Enum.PartType.Ball, Vector3.new(1.4, 1.4, 1.4) * k, CFrame.new(0, 13.6 * k, 0), WHITE, Enum.Material.Snow)
	return finish(m, cf)
end

function Nature.fence(cf: CFrame): Model
	local m = Instance.new("Model")
	m.Name = "CandyFence"
	for _, x in { -5, 0, 5 } do
		part(m, "Post", Enum.PartType.Cylinder, Vector3.new(3, 0.5, 0.5), CFrame.new(x, 1.5, 0) * UP, WHITE, Enum.Material.SmoothPlastic)
		part(m, "Stripe", Enum.PartType.Cylinder, Vector3.new(0.5, 0.55, 0.55), CFrame.new(x, 1.0, 0) * UP, RED, Enum.Material.SmoothPlastic)
		part(m, "Stripe", Enum.PartType.Cylinder, Vector3.new(0.5, 0.55, 0.55), CFrame.new(x, 2.2, 0) * UP, RED, Enum.Material.SmoothPlastic)
	end
	part(m, "Rail", nil, Vector3.new(10, 0.35, 0.35), CFrame.new(0, 2.6, 0), RED, Enum.Material.SmoothPlastic)
	part(m, "Rail", nil, Vector3.new(10, 0.35, 0.35), CFrame.new(0, 1.4, 0), WHITE, Enum.Material.SmoothPlastic)
	return finish(m, cf)
end

function Nature.lamp(cf: CFrame): Model
	local m = Instance.new("Model")
	m.Name = "LampPost"
	part(m, "Base", Enum.PartType.Cylinder, Vector3.new(0.6, 1.6, 1.6), CFrame.new(0, 0.3, 0) * UP, IRON, Enum.Material.Metal)
	part(m, "Pole", Enum.PartType.Cylinder, Vector3.new(9, 0.45, 0.45), CFrame.new(0, 4.8, 0) * UP, IRON, Enum.Material.Metal)
	local bulb = part(m, "Bulb", Enum.PartType.Ball, Vector3.new(1.3, 1.3, 1.3), CFrame.new(0, 9.6, 0), WARM, Enum.Material.Neon)
	part(m, "Cap", Enum.PartType.Cylinder, Vector3.new(0.3, 1.8, 1.8), CFrame.new(0, 10.4, 0) * UP, IRON, Enum.Material.Metal)
	local light = Instance.new("PointLight")
	light.Color = WARM
	light.Range = 18
	light.Brightness = 1.4
	light.Shadows = false
	light.Parent = bulb
	return finish(m, cf)
end

function Nature.sign(cf: CFrame): Model
	local m = Instance.new("Model")
	m.Name = "PlotSign"
	part(m, "PostL", nil, Vector3.new(0.6, 7, 0.6), CFrame.new(-3.4, 3.5, 0), TRUNK, Enum.Material.Wood)
	part(m, "PostR", nil, Vector3.new(0.6, 7, 0.6), CFrame.new(3.4, 3.5, 0), TRUNK, Enum.Material.Wood)
	part(m, "Board", nil, Vector3.new(8, 3.4, 0.4), CFrame.new(0, 4.8, -0.1), CREAM, Enum.Material.SmoothPlastic)
	part(m, "Snow", nil, Vector3.new(8.4, 0.4, 0.8), CFrame.new(0, 6.7, 0), WHITE, Enum.Material.Snow)
	local root = finish(m, CFrame.new())
	local a = Instance.new("Attachment")
	a.Name = "Face"
	a.Position = Vector3.new(0, 4.8, -0.32)
	a.Parent = root.PrimaryPart
	root:PivotTo(cf)
	return root
end

function Nature.snowman(cf: CFrame): Model
	local m = Instance.new("Model")
	m.Name = "Snowman"
	part(m, "Body", Enum.PartType.Ball, Vector3.new(4, 4, 4), CFrame.new(0, 2, 0), WHITE, Enum.Material.Snow)
	part(m, "Body", Enum.PartType.Ball, Vector3.new(3, 3, 3), CFrame.new(0, 5, 0), WHITE, Enum.Material.Snow)
	part(m, "Head", Enum.PartType.Ball, Vector3.new(2.2, 2.2, 2.2), CFrame.new(0, 7.3, 0), WHITE, Enum.Material.Snow)
	part(m, "Nose", nil, Vector3.new(0.3, 0.3, 1), CFrame.new(0, 7.3, -1.3), Color3.fromRGB(240, 130, 40), Enum.Material.SmoothPlastic)
	part(m, "Scarf", Enum.PartType.Cylinder, Vector3.new(0.5, 2.6, 2.6), CFrame.new(0, 6.3, 0) * UP, RED, Enum.Material.Fabric)
	return finish(m, cf)
end

return Nature
