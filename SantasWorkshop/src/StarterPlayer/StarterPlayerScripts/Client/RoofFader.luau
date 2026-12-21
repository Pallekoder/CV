--!strict
-- RoofFader (ui, client): fades the owner's roof so the line stays visible from inside the hall.
--
-- Roof pieces are the instances in plot.Built whose name starts with "Roof" (Layout roofBuild:
-- Roof<dept>_<z>) or "Gable" (GableBack / GableFront, model RoofGable). Every BasePart under them
-- gets LocalTransparencyModifier 0.85 (client only) while faded, eased over ~0.3 s.
--
-- Faded when EITHER
--   * the camera is inside the hall box (plot-local |x| < 50, |z| < 75, y below the ridge), or
--   * the character is inside the hall (|x| < 50, |z| < 75, y < wall height 22) and the camera is
--     above the walls looking down at it (a zoomed-out camera sits over the roof, so a camera-only
--     test would hide the player and the line under a solid roof).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Layout = require(Config:WaitForChild("Layout"))
local HUD = require(script.Parent:WaitForChild("HUD"))

local LP = Players.LocalPlayer

local RoofFader = {}

local FADED = 0.85
local EASE = 10 -- per second (about 0.3 s to settle)
local RIDGE_Y = 48 -- wall 22 + gable about 24, plus margin

local halfX = (Layout.Footprint.X / 2)
local halfZ = (Layout.Footprint.Z / 2)
local wallY = Layout.WallHeight

local parts: { BasePart } = {}
local current = 0
local applied = -1
local dirty = true
local builtConns: { RBXScriptConnection } = {}

local function isRoofName(name: string): boolean
	return string.sub(name, 1, 4) == "Roof" or string.sub(name, 1, 5) == "Gable"
end

local function rescan(plot: Model?)
	-- restore old parts before forgetting them
	for _, p in parts do
		if p.Parent then
			p.LocalTransparencyModifier = 0
		end
	end
	table.clear(parts)
	applied = -1
	if not plot then
		return
	end
	local built = plot:FindFirstChild("Built")
	if not built then
		return
	end
	for _, child in built:GetChildren() do
		if isRoofName(child.Name) then
			if child:IsA("BasePart") then
				table.insert(parts, child)
			end
			for _, d in child:GetDescendants() do
				if d:IsA("BasePart") and d.Name ~= "Root" then
					table.insert(parts, d)
				end
			end
		end
	end
end

local function watchBuilt(plot: Model?)
	for _, c in builtConns do
		c:Disconnect()
	end
	table.clear(builtConns)
	dirty = true
	if not plot then
		return
	end
	task.spawn(function()
		local built = plot:WaitForChild("Built", 30)
		if not built or HUD.plot() ~= plot then
			return
		end
		local function mark()
			dirty = true
		end
		-- roof models arrive (and rise) a part at a time, so rescan on any descendant change
		table.insert(builtConns, built.DescendantAdded:Connect(mark))
		table.insert(builtConns, built.DescendantRemoving:Connect(mark))
		dirty = true
	end)
end

local function insideBox(plotCF: CFrame, worldPos: Vector3, maxY: number): boolean
	local l = plotCF:PointToObjectSpace(worldPos)
	return math.abs(l.X) < halfX and math.abs(l.Z) < halfZ and l.Y < maxY and l.Y > -6
end

local rescanTimer = 0

local function step(dt: number)
	local plot = HUD.plot()
	if dirty then
		rescanTimer -= dt
		if rescanTimer <= 0 then
			dirty = false
			rescanTimer = 0.25 -- batch bursts of DescendantAdded during a build
			rescan(plot)
		end
	end
	if not plot or #parts == 0 then
		current = 0
		return
	end
	local origin = plot.PrimaryPart
	local plotCF = if origin then origin.CFrame else plot:GetPivot()
	local cam = workspace.CurrentCamera
	local want = 0
	if cam then
		local camPos = cam.CFrame.Position
		if insideBox(plotCF, camPos, RIDGE_Y) then
			want = FADED
		else
			local char = LP.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") and insideBox(plotCF, root.Position, wallY) then
				local camLocal = plotCF:PointToObjectSpace(camPos)
				if camLocal.Y >= wallY then
					want = FADED
				end
			end
		end
	end
	if current ~= want then
		local k = 1 - math.exp(-dt * EASE)
		current += (want - current) * k
		if math.abs(want - current) < 0.01 then
			current = want
		end
	end
	if math.abs(current - applied) > 0.004 then
		applied = current
		for _, p in parts do
			p.LocalTransparencyModifier = current
		end
	end
end

function RoofFader.Start()
	HUD.onPlot(function(plot: Model?)
		rescan(nil)
		watchBuilt(plot)
	end)
	RunService.RenderStepped:Connect(step)
end

return RoofFader
