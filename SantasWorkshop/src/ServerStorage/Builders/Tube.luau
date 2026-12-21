--!strict
--[[ Builders/Tube (systems) - clear glass transfer tubes (Part-built: the art set has only the rings).

	Tube.build(trackId, plotCF, name) -> Model
		Glass cylinders (radius Layout.TubeRadius) along Layout.Tracks[trackId].points lifted by
		Layout.TubeLift (track points are item bottoms), a TubeRing at every control point.
		Rings: the real Machines/TubeRing asset when imported, otherwise a Part-built brass ring
		(a solid placeholder disc would hide the items). Glass never collides.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Layout = require(ReplicatedStorage.Shared.Config.Layout)
local AssetLib = require(ReplicatedStorage.Shared.AssetLib)

local GLASS = Color3.fromRGB(210, 240, 255)
local BRASS = Color3.fromRGB(214, 170, 72)

local Tube = {}

local function cylinder(a: Vector3, b: Vector3, radius: number, parent: Instance): Part?
	local len = (b - a).Magnitude
	if len < 0.05 then
		return nil
	end
	local p = Instance.new("Part")
	p.Name = "Glass"
	p.Shape = Enum.PartType.Cylinder
	p.Material = Enum.Material.Glass
	p.Color = GLASS
	p.Transparency = 0.6
	p.Reflectance = 0.05
	p.CastShadow = false
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Size = Vector3.new(len + 0.12, radius * 2, radius * 2)
	p.CFrame = CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.pi / 2, 0)
	p.Parent = parent
	return p
end

-- Brass ring from 6 short bars around the tube axis (axis = cf.LookVector).
local function partRing(cf: CFrame, radius: number, parent: Instance)
	local ring = Instance.new("Model")
	ring.Name = "TubeRing"
	local n = 6
	local side = 2 * (radius + 0.15) * math.tan(math.pi / n)
	for i = 0, n - 1 do
		local a = (i / n) * math.pi * 2
		local p = Instance.new("Part")
		p.Name = "Ring"
		p.Material = Enum.Material.Metal
		p.Color = BRASS
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Size = Vector3.new(side + 0.05, 0.3, 0.7)
		p.CFrame = cf * CFrame.Angles(0, 0, a) * CFrame.new(0, radius + 0.15, 0)
		p.Parent = ring
	end
	ring.Parent = parent
end

local function ringAt(cf: CFrame, radius: number, parent: Instance)
	if AssetLib.isReal("Machines", "TubeRing") then
		local m = AssetLib.spawn("Machines", "TubeRing")
		-- the ring's thin axis is whichever of its size axes is smallest (manifest), align it to the tube
		local info = AssetLib.info("Machines", "TubeRing")
		local rot = CFrame.new()
		if info and info.size then
			local s: Vector3 = info.size
			if s.Y < s.X and s.Y < s.Z then
				rot = CFrame.Angles(math.pi / 2, 0, 0) -- Y axis -> along LookVector
			elseif s.X < s.Y and s.X < s.Z then
				rot = CFrame.Angles(0, math.pi / 2, 0)
			end
		end
		m:PivotTo(cf * rot)
		m.Parent = parent
	else
		partRing(cf, radius, parent)
	end
end

function Tube.build(trackId: string, plotCF: CFrame, name: string): Model
	local track = Layout.Tracks[trackId]
	assert(track, "Tube.build: no track " .. trackId)
	local lift = Vector3.new(0, Layout.TubeLift, 0)
	local r = Layout.TubeRadius
	local model = Instance.new("Model")
	model.Name = name
	model:SetAttribute("Tube", trackId)
	local pts = track.points
	for i = 1, #pts - 1 do
		cylinder(plotCF:PointToWorldSpace(pts[i] + lift), plotCF:PointToWorldSpace(pts[i + 1] + lift), r, model)
	end
	local ctrl: { Vector3 } = track.ctrl or { pts[1], pts[#pts] }
	for i, c in ctrl do
		local a = ctrl[math.max(i - 1, 1)]
		local b = ctrl[math.min(i + 1, #ctrl)]
		local wc = plotCF:PointToWorldSpace(c + lift)
		local dir = plotCF:VectorToWorldSpace(b - a)
		if dir.Magnitude > 1e-3 then
			ringAt(CFrame.lookAt(wc, wc + dir), r, model)
		end
	end
	local pivot = Instance.new("Part")
	pivot.Name = "Root"
	pivot.Anchored = true
	pivot.Transparency = 1
	pivot.CanCollide = false
	pivot.CanQuery = false
	pivot.CanTouch = false
	pivot.Size = Vector3.new(0.2, 0.2, 0.2)
	pivot.CFrame = plotCF:ToWorldSpace(CFrame.new(pts[1] + lift))
	pivot.Parent = model
	model.PrimaryPart = pivot
	return model
end

return Tube
