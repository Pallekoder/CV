--!strict
-- Interact (gameplay, client): every hand job starts with a tap (mobile first) or a
-- click. Rays only test the things you can work (items, the Sorter, bays and
-- sleighs on YOUR plot), so walls, roof and machines never block a tap, and a tap
-- that just misses a waiting toy still picks the nearest one (within 2.5 studs).
--
--   toy at the Turn gate   -> Net.Action("Turn", itemId)
--   toy at the wrap table  -> WrapGame.open(itemId)       (3 quick taps)
--   gift in the sorter     -> SortGame.focus(itemId)      (big chute buttons)
--   Sorter Button/Chute<C> -> Net.Action("Sort", itemId, C)
--   bay pile / sleigh <C>  -> Net.Action("Load", C)
-- Desktop: hover outline. E / F / gamepad X: work the nearest station in reach.
-- Items waiting at a stop with no elf on the job get a soft pulsing outline.
--
-- Server-set attributes it reads: item Root `ItemId`, `Stop`; plot `OwnerUserId`,
-- `Worker_<job>`; bay/sleigh models are named Bay_<C> / Sleigh_<C> (Layout.Builds).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WrapGame = require(script.Parent:WaitForChild("WrapGame"))
local SortGame = require(script.Parent:WaitForChild("SortGame"))
local Effects = require(script.Parent:WaitForChild("Effects"))

local Interact = {}

local player = Players.LocalPlayer
local RAY_LEN = 250
local PICK_RADIUS = 2.5 -- studs from the ray to a waiting item that still counts as a hit
local KEY_REACH = 16 -- studs for the E-key shortcut

type Target = { kind: string, id: string?, color: string?, model: Instance }

local plot: Instance? = nil
local includeList: { Instance } = {}
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include
params.IgnoreWater = true

local hoverHL: Highlight? = nil
local pulseHL: { [string]: Highlight } = {}

---------------------------------------------------------------- plot scan
local function findPlot(): Instance?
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

local function refreshTargets()
	plot = findPlot()
	local list: { Instance } = {}
	local p = plot
	if p then
		local items = p:FindFirstChild("Items")
		if items then
			table.insert(list, items)
		end
		local built = p:FindFirstChild("Built")
		if built then
			for _, m in built:GetChildren() do
				local n = m.Name
				if n == "Sorter" or string.match(n, "^Bay_%a+$") or string.match(n, "^Sleigh_%a+$") then
					table.insert(list, m)
				end
			end
		end
	end
	includeList = list
	params.FilterDescendantsInstances = list
end

---------------------------------------------------------------- resolving hits
local function itemTarget(model: Model): Target?
	local root = model:FindFirstChild("Root")
	if not root then
		return nil
	end
	local stop = root:GetAttribute("Stop")
	local id = root:GetAttribute("ItemId")
	if type(stop) ~= "string" or id == nil then
		return nil
	end
	return { kind = stop, id = tostring(id), model = model :: Instance }
end

local function resolve(inst: Instance): Target?
	local p = plot
	if not p then
		return nil
	end
	local items = p:FindFirstChild("Items")
	local node: Instance? = inst
	while node and node ~= p do
		local n = node.Name
		-- an item model (direct child of Items)
		if items and node.Parent == items and node:IsA("Model") then
			return itemTarget(node)
		end
		local btn = string.match(n, "^Button(%a+)$") or string.match(n, "^Chute(%a+)$")
		if btn and node:IsA("BasePart") then
			return { kind = "SortButton", color = btn, model = node :: Instance }
		end
		local bay = string.match(n, "^Bay_(%a+)$") or string.match(n, "^Sleigh_(%a+)$")
		if bay and node:IsA("Model") then
			return { kind = "Load", color = bay, model = node :: Instance }
		end
		if n == "Sorter" then
			return nil -- the body of the sorter: nothing to do
		end
		node = node.Parent
	end
	return nil
end

-- Waiting items on my plot (at a stop).
local function waitingItems(): { Target }
	local out = {}
	local p = plot
	local items = p and p:FindFirstChild("Items")
	if not items then
		return out
	end
	for _, m in items:GetChildren() do
		if m:IsA("Model") then
			local t = itemTarget(m)
			if t then
				table.insert(out, t)
			end
		end
	end
	return out
end

local function nearestToRay(ray: Ray): Target?
	local best: Target? = nil
	local bestD = PICK_RADIUS
	for _, t in waitingItems() do
		local m = t.model :: Model
		local pos = m:GetPivot().Position + Vector3.new(0, 1, 0)
		local rel = pos - ray.Origin
		local along = rel:Dot(ray.Direction.Unit)
		if along > 0 then
			local d = (rel - ray.Direction.Unit * along).Magnitude
			if d < bestD then
				best, bestD = t, d
			end
		end
	end
	return best
end

local function pick(screenPos: Vector2, viewport: boolean): Target?
	local cam = workspace.CurrentCamera
	if not cam or not plot then
		return nil
	end
	local ray = if viewport
		then cam:ViewportPointToRay(screenPos.X, screenPos.Y)
		else cam:ScreenPointToRay(screenPos.X, screenPos.Y)
	local hit = workspace:Raycast(ray.Origin, ray.Direction * RAY_LEN, params)
	if hit then
		local t = resolve(hit.Instance)
		if t then
			return t
		end
	end
	return nearestToRay(Ray.new(ray.Origin, ray.Direction * RAY_LEN))
end

---------------------------------------------------------------- acting
local function act(t: Target)
	if t.kind == "Turn" and t.id then
		Net.Action:FireServer("Turn", t.id)
		Effects.flash(t.model, UITheme.Color.White, 0.18)
	elseif t.kind == "Wrap" and t.id then
		WrapGame.open(t.id, t.model :: Model)
	elseif t.kind == "Sort" and t.id then
		SortGame.focus(t.id)
	elseif t.kind == "SortButton" and t.color then
		Net.Action:FireServer("Sort", SortGame.currentItem(), t.color)
	elseif t.kind == "Load" and t.color then
		Net.Action:FireServer("Load", t.color)
		Effects.flash(t.model, UITheme.Color.Gold, 0.2)
	end
end

local function tapAt(pos: Vector2, viewport: boolean)
	local t = pick(pos, viewport)
	if t then
		act(t)
	end
end

-- E / F / gamepad X: work the nearest thing in reach.
local function keyAct()
	if WrapGame.isOpen() then
		return
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		return
	end
	local best: Target? = nil
	local bestD = KEY_REACH
	for _, t in waitingItems() do
		local d = ((t.model :: Model):GetPivot().Position - hrp.Position).Magnitude
		if d < bestD then
			best, bestD = t, d
		end
	end
	local p = plot
	local built = p and p:FindFirstChild("Built")
	if built then
		for _, m in built:GetChildren() do
			local c = string.match(m.Name, "^Bay_(%a+)$")
			if c and m:IsA("Model") then
				local d = (m:GetPivot().Position - hrp.Position).Magnitude
				if d < bestD then
					best, bestD = { kind = "Load", color = c, model = m :: Instance }, d
				end
			end
		end
	end
	if best then
		act(best :: Target)
	end
end

---------------------------------------------------------------- highlights
local function newHighlight(name: string, color: Color3): Highlight
	local h = Instance.new("Highlight")
	h.Name = name
	h.FillTransparency = 1
	h.OutlineColor = color
	h.OutlineTransparency = 0
	h.DepthMode = Enum.HighlightDepthMode.Occluded
	h.Enabled = false
	h.Parent = player:WaitForChild("PlayerGui")
	return h
end

local lastHover = 0
local function updateHover()
	if UITheme.isTouch() then
		return
	end
	local now = os.clock()
	if now - lastHover < 0.08 then
		return
	end
	lastHover = now
	local h = hoverHL or newHighlight("SWT_Hover", UITheme.Color.White)
	hoverHL = h
	local t = pick(UserInputService:GetMouseLocation(), true)
	local target: Instance? = if t then t.model else nil
	h.Adornee = target
	h.Enabled = target ~= nil
end

local function updatePulse()
	local p = plot
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local seen: { [string]: boolean } = {}
	if p and hrp and hrp:IsA("BasePart") then
		local wave = 0.5 + 0.5 * math.sin(os.clock() * 5)
		for _, t in waitingItems() do
			local job = t.kind
			if (job == "Turn" or job == "Wrap") and not seen[job] and p:GetAttribute("Worker_" .. job) ~= true then
				local m = t.model :: Model
				if (m:GetPivot().Position - hrp.Position).Magnitude < 45 then
					seen[job] = true
					local h = pulseHL[job] or newHighlight("SWT_Pulse_" .. job, UITheme.Color.Gold)
					pulseHL[job] = h
					h.Adornee = m
					h.OutlineTransparency = 0.15 + 0.6 * wave
					h.Enabled = true
				end
			end
		end
	end
	for job, h in pulseHL do
		if not seen[job] then
			h.Enabled = false
			h.Adornee = nil
		end
	end
end

function Interact.Start()
	refreshTargets()
	task.spawn(function()
		while true do
			task.wait(1)
			refreshTargets()
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 then
			tapAt(Vector2.new(input.Position.X, input.Position.Y), false)
		elseif
			input.KeyCode == Enum.KeyCode.E
			or input.KeyCode == Enum.KeyCode.F
			or input.KeyCode == Enum.KeyCode.ButtonX
		then
			keyAct()
		end
	end)

	UserInputService.TouchTap:Connect(function(positions: { Vector2 }, processed: boolean)
		if processed or #positions == 0 then
			return
		end
		local p = positions[1]
		tapAt(Vector2.new(p.X, p.Y), false)
	end)

	RunService.RenderStepped:Connect(function()
		if #includeList == 0 then
			return
		end
		updateHover()
		updatePulse()
	end)
end

return Interact
