--!strict
--[[ Builders/Pad (systems) - Part-built purchase pad, used only when the Machines/Pad art (real or
manifest) does not exist yet. Same structure as AssetLib: Root, Base, Ring, Top, anchor Label.

	Pad.build() -> Model     origin = ground centre, diameter 6, 0.5 tall
]]

local Pad = {}

local DARK = Color3.fromRGB(38, 58, 44)
local GREEN = Color3.fromRGB(64, 214, 96)

local function cyl(name: string, d: number, h: number, y: number, color: Color3, mat: Enum.Material, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(h, d, d)
	p.CFrame = CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.pi / 2)
	p.Color = color
	p.Material = mat
	p.Anchored = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

function Pad.build(): Model
	local m = Instance.new("Model")
	m.Name = "Pad"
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
	local base = cyl("Base", 6, 0.35, 0.175, DARK, Enum.Material.SmoothPlastic, m)
	local ring = cyl("Ring", 5.6, 0.42, 0.21, GREEN, Enum.Material.Neon, m)
	ring.CanCollide = false
	local top = cyl("Top", 4.8, 0.5, 0.25, GREEN, Enum.Material.SmoothPlastic, m)
	for _, p in { base, ring, top } do
		local w = Instance.new("WeldConstraint")
		w.Part0 = root
		w.Part1 = p
		w.Parent = p
	end
	local a = Instance.new("Attachment")
	a.Name = "Label"
	a.Position = Vector3.new(0, 0.5, 0)
	a.Parent = root
	m.PrimaryPart = root
	m:SetAttribute("Placeholder", true)
	return m
end

return Pad
