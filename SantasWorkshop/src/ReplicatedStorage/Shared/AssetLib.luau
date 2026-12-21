--!strict
--[[ AssetLib (systems)
Spawns art models with ONE structure whether the real meshes exist or not.

	AssetLib.spawn(set, model) -> Model
		Clones ReplicatedStorage.Assets[set][model] if present (written by rebuildFromImport in M2),
		otherwise builds a placeholder from Config/ArtManifest (one Part per object, shaped by `hint`).
		No manifest entry -> a magenta box labelled "<set>/<model> MISSING" and a warning.
	Structure (both ways):
		Model.PrimaryPart = "Root"  anchored, invisible, CanCollide/CanQuery/CanTouch off, at the model origin
		Root has one Attachment per manifest anchor (Attachment.Name = anchor name)
		Every visible part is named by its manifest `part`, unanchored, welded to Root (or to its
		  segment part for rigs) so moving Root (CFrame/PivotTo/BulkMoveTo) moves the whole model
		Attributes on parts: Tint (string) and Seg (string) when set in the manifest
		Model attributes: AssetSet, AssetModel, Placeholder (bool)
		Rigs (meta.rig): an invisible part "Seg_<segment>" per segment, all at the origin; parts of a
		  segment are welded to it; Motor6D "RootJoint" (Root -> Seg_<root>) and one Motor6D per joint,
		  named after the joint, parented to Seg_<part1>, Part0 = Seg_<part0>, Part1 = Seg_<part1>,
		  C0 = C1 = CFrame.new(anchor `at`). Animate with motor.Transform (rotation about the anchor).
	AssetLib.tint(model, tintName, color)      recolour every part whose Tint attribute == tintName
	AssetLib.anchor(model, name) -> CFrame      world CFrame of an anchor (Root CFrame if missing)
	AssetLib.anchorLocal(model, name) -> Vector3?   model-space anchor position
	AssetLib.parts(model, partName) -> {BasePart}   parts with that manifest part name
	AssetLib.setPartsVisible(model, partNames, visible)
	AssetLib.info(set, model) -> manifest entry?    (any)
	AssetLib.has(set, model) -> boolean             manifest entry or real asset exists
	AssetLib.isReal(set, model) -> boolean          real asset exists
	AssetLib.rebuildFromImport(imported, setName) -> report string   (M2, PC: see below)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetFit = require(script.Parent.AssetFit)
local Util = require(script.Parent.Util)

local AssetLib = {}

local manifestCache: { [string]: { [string]: any } }? = nil

local function manifest(): { [string]: { [string]: any } }
	if manifestCache then
		return manifestCache
	end
	local config = Shared:FindFirstChild("Config")
	local m = Util.optionalRequire(config, "ArtManifest")
	if type(m) ~= "table" then
		warn("[AssetLib] ArtManifest missing; every model will be a magenta placeholder")
		m = {}
	end
	manifestCache = m
	return m
end

function AssetLib.info(set: string, model: string): any
	local s = manifest()[set]
	return s and s[model]
end

local function realAsset(set: string, model: string): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local s = assets and assets:FindFirstChild(set)
	local m = s and s:FindFirstChild(model)
	if m and m:IsA("Model") then
		return m
	end
	return nil
end

function AssetLib.isReal(set: string, model: string): boolean
	return realAsset(set, model) ~= nil
end

function AssetLib.has(set: string, model: string): boolean
	return realAsset(set, model) ~= nil or AssetLib.info(set, model) ~= nil
end

---------------------------------------------------------------- placeholder building

local function newRoot(): Part
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(0.2, 0.2, 0.2)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.CFrame = CFrame.new()
	return root
end

local function shapedPart(hint: string, size: Vector3, center: Vector3): BasePart
	local p = Instance.new("Part")
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local cf = CFrame.new(center)
	if hint == "ball" then
		p.Shape = Enum.PartType.Ball
		local d = math.max(size.X, size.Y, size.Z)
		p.Size = Vector3.new(d, d, d)
	elseif hint == "cyl:Y" then
		-- Roblox cylinders run along X: turn X onto Y
		p.Shape = Enum.PartType.Cylinder
		local d = math.max(size.X, size.Z)
		p.Size = Vector3.new(size.Y, d, d)
		cf = cf * CFrame.Angles(0, 0, math.pi / 2)
	elseif hint == "cyl:Z" then
		p.Shape = Enum.PartType.Cylinder
		local d = math.max(size.X, size.Y)
		p.Size = Vector3.new(size.Z, d, d)
		cf = cf * CFrame.Angles(0, math.pi / 2, 0)
	elseif hint == "cyl:X" then
		p.Shape = Enum.PartType.Cylinder
		local d = math.max(size.Y, size.Z)
		p.Size = Vector3.new(size.X, d, d)
	else
		p.Size = Vector3.new(math.max(size.X, 0.05), math.max(size.Y, 0.05), math.max(size.Z, 0.05))
	end
	p.CFrame = cf
	return p
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

local function missingModel(set: string, model: string): Model
	warn(string.format("[AssetLib] no manifest entry for %s/%s: magenta placeholder", set, model))
	local m = Instance.new("Model")
	m.Name = model
	local root = newRoot()
	root.Parent = m
	m.PrimaryPart = root
	local box = Instance.new("Part")
	box.Name = "Missing"
	box.Size = Vector3.new(3, 3, 3)
	box.CFrame = CFrame.new(0, 1.5, 0)
	box.Color = Color3.fromRGB(255, 0, 255)
	box.Material = Enum.Material.Neon
	box.Anchored = false
	box.Parent = m
	weld(root, box)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(200, 40)
	bb.StudsOffset = Vector3.new(0, 3, 0)
	bb.AlwaysOnTop = false
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.TextScaled = true
	t.TextColor3 = Color3.new(1, 0, 1)
	t.Text = set .. "/" .. model .. " MISSING"
	t.Parent = bb
	bb.Parent = box
	m:SetAttribute("AssetSet", set)
	m:SetAttribute("AssetModel", model)
	m:SetAttribute("Placeholder", true)
	m:SetAttribute("Missing", true)
	return m
end

-- Adds Root attachments, rig segment parts and Motor6Ds to a model whose visible parts already
-- sit at their model-space positions relative to Root at the origin. `partList` = {part, obj}.
local function finishStructure(m: Model, root: BasePart, info: any, partList: { { part: BasePart, obj: any } })
	for name, pos in (info.anchors or {}) :: { [string]: Vector3 } do
		local a = Instance.new("Attachment")
		a.Name = name
		a.Position = pos
		a.Parent = root
	end
	local rig = info.meta and info.meta.rig
	local segParts: { [string]: BasePart } = {}
	if rig and rig.root then
		local function segPart(seg: string): BasePart
			local sp = segParts[seg]
			if not sp then
				local p = Instance.new("Part")
				p.Name = "Seg_" .. seg
				p.Size = Vector3.new(0.2, 0.2, 0.2)
				p.Transparency = 1
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				p.Massless = true
				p.Anchored = false
				p.CFrame = root.CFrame
				p.Parent = m
				segParts[seg] = p
				sp = p
			end
			return sp :: BasePart
		end
		local rootSeg = segPart(rig.root)
		local rj = Instance.new("Motor6D")
		rj.Name = "RootJoint"
		rj.Part0 = root
		rj.Part1 = rootSeg
		rj.Parent = rootSeg
		for _, j in (rig.joints or {}) :: { any } do
			local p0 = segPart(j.part0)
			local p1 = segPart(j.part1)
			local at = (info.anchors and info.anchors[j.at]) or Vector3.zero
			local mj = Instance.new("Motor6D")
			mj.Name = j.name
			mj.Part0 = p0
			mj.Part1 = p1
			mj.C0 = CFrame.new(at)
			mj.C1 = CFrame.new(at)
			mj.Parent = p1
		end
	end
	for _, pe in partList do
		local seg = pe.obj and pe.obj.seg
		local target = if seg and segParts[seg] then segParts[seg] else root
		weld(target, pe.part)
	end
	m.PrimaryPart = root
end

local function buildPlaceholder(set: string, model: string, info: any): Model
	local m = Instance.new("Model")
	m.Name = model
	local root = newRoot()
	root.Parent = m
	local list = {}
	for _, o in (info.objects or {}) :: { any } do
		local p = shapedPart(o.hint or "box", o.size, o.center)
		p.Name = o.part
		p.Color = o.color
		p.Material = o.material
		p.Transparency = o.transparency or 0
		p.CanCollide = o.collide ~= false
		p.Anchored = false
		p.CastShadow = o.material ~= Enum.Material.Neon and o.material ~= Enum.Material.Glass
		if o.tint then
			p:SetAttribute("Tint", o.tint)
		end
		if o.seg then
			p:SetAttribute("Seg", o.seg)
		end
		p.Parent = m
		table.insert(list, { part = p :: BasePart, obj = o })
	end
	finishStructure(m, root, info, list)
	m:SetAttribute("AssetSet", set)
	m:SetAttribute("AssetModel", model)
	m:SetAttribute("Placeholder", true)
	return m
end

function AssetLib.spawn(set: string, model: string): Model
	local real = realAsset(set, model)
	if real then
		local c = real:Clone()
		local root = c:FindFirstChild("Root")
		if root and root:IsA("BasePart") then
			c.PrimaryPart = root
			root.Anchored = true
		end
		c:SetAttribute("Placeholder", false)
		return c
	end
	local info = AssetLib.info(set, model)
	if not info then
		return missingModel(set, model)
	end
	return buildPlaceholder(set, model, info)
end

---------------------------------------------------------------- queries

function AssetLib.tint(model: Instance, tintName: string, color: Color3)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("Tint") == tintName then
			d.Color = color
		end
	end
end

local function rootOf(model: Instance): BasePart?
	if model:IsA("Model") and model.PrimaryPart then
		return model.PrimaryPart
	end
	local r = model:FindFirstChild("Root")
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

function AssetLib.anchorLocal(model: Instance, name: string): Vector3?
	local root = rootOf(model)
	local a = root and root:FindFirstChild(name)
	if a and a:IsA("Attachment") then
		return a.Position
	end
	return nil
end

function AssetLib.anchor(model: Instance, name: string): CFrame
	local root = rootOf(model)
	if not root then
		return CFrame.new()
	end
	local a = root:FindFirstChild(name)
	if a and a:IsA("Attachment") then
		return a.WorldCFrame
	end
	return root.CFrame
end

function AssetLib.parts(model: Instance, partName: string): { BasePart }
	local out = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name == partName then
			table.insert(out, d)
		end
	end
	return out
end

function AssetLib.setPartsVisible(model: Instance, partNames: { string }, visible: boolean)
	for _, name in partNames do
		for _, p in AssetLib.parts(model, name) do
			Util.setPartVisible(p, visible)
		end
	end
end

---------------------------------------------------------------- M2 import
--[[ rebuildFromImport(imported, setName) -> report
Run on the PC after importing <Set>.fbx into Studio (e.g. from the command bar or Studio MCP):
	require(game.ReplicatedStorage.Shared.AssetLib).rebuildFromImport(workspace.Toys, "Toys")
Matches MeshParts named "<Model>__<Part>" to the manifest objects, fits ONE uniform scale and one
of the 24 axis rotations from the imported part centres to the manifest centres (least squares,
AssetFit), reports the residual, then writes ReplicatedStorage.Assets[set][model] with the AssetLib
structure (Root, anchors, part names, attributes, rig). Imported parts are cloned, never moved.
]]
function AssetLib.rebuildFromImport(imported: Instance, setName: string): string
	local setInfo = manifest()[setName]
	if not setInfo then
		return "no manifest for set " .. setName
	end
	-- collect meshes by model
	local byModel: { [string]: { [string]: BasePart } } = {}
	for _, d in imported:GetDescendants() do
		if d:IsA("BasePart") then
			local mName, pName = string.match(d.Name, "^(.-)__(.+)$")
			if mName and pName then
				byModel[mName] = byModel[mName] or {}
				byModel[mName][pName] = d
			end
		end
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	if not assets then
		local f = Instance.new("Folder")
		f.Name = "Assets"
		f.Parent = ReplicatedStorage
		assets = f
	end
	local setFolder = (assets :: Instance):FindFirstChild(setName)
	if not setFolder then
		local f = Instance.new("Folder")
		f.Name = setName
		f.Parent = assets
		setFolder = f
	end
	local lines = {}
	for modelName, info in setInfo do
		local meshes = byModel[modelName]
		if not meshes then
			table.insert(lines, string.format("%-18s MISSING in import", modelName))
			continue
		end
		-- pair imported centres with manifest centres
		local src, dst, srcSizes, dstSizes, objs = {}, {}, {}, {}, {}
		for _, o in info.objects do
			local mp = meshes[o.part]
			if mp then
				local c = mp.Position
				-- the imported part's extents along the import's world axes
				local cf, sz = mp.CFrame, mp.Size
				local rv, uv, bv = cf.RightVector, cf.UpVector, -cf.LookVector
				table.insert(src, { c.X, c.Y, c.Z })
				table.insert(dst, { o.center.X, o.center.Y, o.center.Z })
				table.insert(srcSizes, {
					math.abs(rv.X) * sz.X + math.abs(uv.X) * sz.Y + math.abs(bv.X) * sz.Z,
					math.abs(rv.Y) * sz.X + math.abs(uv.Y) * sz.Y + math.abs(bv.Y) * sz.Z,
					math.abs(rv.Z) * sz.X + math.abs(uv.Z) * sz.Y + math.abs(bv.Z) * sz.Z,
				})
				table.insert(dstSizes, { o.size.X, o.size.Y, o.size.Z })
				table.insert(objs, { obj = o, part = mp })
			end
		end
		if #objs == 0 then
			table.insert(lines, string.format("%-18s no matching parts", modelName))
			continue
		end
		local fit = AssetFit.fit(src, dst, srcSizes, dstSizes)
		local m = Instance.new("Model")
		m.Name = modelName
		local root = newRoot()
		root.Parent = m
		local rot = fit.rot -- 3x3 rows, maps imported axes -> model axes
		local rotCF = CFrame.new(0, 0, 0, rot[1][1], rot[1][2], rot[1][3], rot[2][1], rot[2][2], rot[2][3], rot[3][1], rot[3][2], rot[3][3])
		local list = {}
		for _, e in objs do
			local o = e.obj
			local p = e.part:Clone()
			p.Name = o.part
			-- scale the mesh by the fitted factor, rotate by the fitted axis rotation, put it at the
			-- manifest centre (exact) so placement never drifts
			p.Size = p.Size * fit.scale
			p.CFrame = CFrame.new(o.center) * rotCF * (e.part.CFrame - e.part.Position)
			p.Anchored = false
			p.Material = o.material
			p.Color = o.color
			p.Transparency = o.transparency or 0
			p.CanCollide = o.collide ~= false
			if o.tint then
				p:SetAttribute("Tint", o.tint)
			end
			if o.seg then
				p:SetAttribute("Seg", o.seg)
			end
			p.Parent = m
			table.insert(list, { part = p, obj = o })
		end
		finishStructure(m, root, info, list)
		m:SetAttribute("AssetSet", setName)
		m:SetAttribute("AssetModel", modelName)
		m:SetAttribute("FitScale", fit.scale)
		m:SetAttribute("FitResidual", fit.residual)
		local old = (setFolder :: Instance):FindFirstChild(modelName)
		if old then
			old:Destroy()
		end
		m.Parent = setFolder
		table.insert(
			lines,
			string.format(
				"%-18s parts %d/%d  scale %.4f  rot %s  residual %.4f%s",
				modelName,
				#objs,
				#info.objects,
				fit.scale,
				fit.name,
				fit.residual,
				if fit.residual > 0.1 then "  CHECK" else ""
			)
		)
	end
	table.sort(lines)
	local report = "rebuildFromImport " .. setName .. "\n" .. table.concat(lines, "\n")
	print(report)
	return report
end

return AssetLib
