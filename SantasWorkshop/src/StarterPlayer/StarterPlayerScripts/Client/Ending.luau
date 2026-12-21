--!strict
-- Ending (gameplay, client): the owner's view of the finale, driven by Net.Ending phases
-- from EndingService:
--   "start"(camCF)              camera glides to the workshop doorway and looks out
--   "team"(color, sleigh, i, n) the camera follows that sleigh; the last one shrinks into
--                               the sky (the field of view narrows as it climbs away)
--   "title"({seconds, gifts, stars})  "Merry Christmas! The workshop is complete." card
--   "reset"()                   after a New Christmas: close everything, camera back
-- The card offers "Start a New Christmas" (with a confirm step) and "Keep Exploring".
-- On a completed plot (plot attribute Complete) a small "New Christmas" button stays
-- on screen so the choice is never lost (also after a rejoin).
-- The HUD is hidden (HUD.setVisible) from "start" until the card closes or "reset".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local Format = require(Shared:WaitForChild("Format"))
local HUD = require(script.Parent:WaitForChild("HUD"))

local Ending = {}

local player = Players.LocalPlayer
local C = UITheme.Color

---------------------------------------------------------------- camera
type Saved = { kind: Enum.CameraType, subject: Instance?, fov: number }
local saved: Saved? = nil
local camConn: RBXScriptConnection? = nil
local target: Model? = nil
local look = Vector3.zero

local function restoreCamera()
	if camConn then
		camConn:Disconnect()
		camConn = nil
	end
	local cam = workspace.CurrentCamera
	local s = saved
	if cam and s then
		cam.CameraType = s.kind
		cam.CameraSubject = s.subject
		cam.FieldOfView = s.fov
	end
	saved = nil
	target = nil
end

local function startCamera(camCF: CFrame)
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	if not saved then
		saved = { kind = cam.CameraType, subject = cam.CameraSubject, fov = cam.FieldOfView }
	end
	cam.CameraType = Enum.CameraType.Scriptable
	local from = cam.CFrame
	local t = 0
	local defaultLook = camCF.Position + camCF.LookVector * 90
	look = from.Position + from.LookVector * 60
	if camConn then
		camConn:Disconnect()
	end
	camConn = RunService.RenderStepped:Connect(function(dt: number)
		t += dt
		local u = math.min(1, t / 1.8)
		u = u * u * (3 - 2 * u)
		local pos = from.Position:Lerp(camCF.Position, u)
		local goal = defaultLook
		local tm = target
		if tm and tm.Parent then
			goal = tm:GetPivot().Position + Vector3.new(0, 2, 0)
		end
		look = look:Lerp(goal, math.min(1, dt * 2.2))
		cam.CFrame = CFrame.lookAt(pos, look)
		-- zoom in gently as the sleigh climbs away, so it shrinks slowly into the sky
		local dist = (look - pos).Magnitude
		cam.FieldOfView = math.clamp(70 - (dist - 50) * 0.07, 34, 70)
	end)
end

---------------------------------------------------------------- title card
local gui: ScreenGui? = nil
local snowConn: RBXScriptConnection? = nil
local reopenBtn: UITheme.Button? = nil
local lastInfo: { seconds: number, gifts: number, stars: number }? = nil

local function closeCard()
	if snowConn then
		snowConn:Disconnect()
		snowConn = nil
	end
	if gui then
		gui:Destroy()
		gui = nil
	end
end

local function snow(parent: Frame)
	local flakes: { { f: Frame, speed: number, drift: number, phase: number } } = {}
	for i = 1, 36 do
		local size = math.random(5, 11)
		local f = UITheme.frame("Flake" .. i, UDim2.fromOffset(size, size), C.White, parent)
		f.BackgroundTransparency = math.random() * 0.4
		f.Position = UDim2.fromScale(math.random(), math.random())
		f.ZIndex = 2
		UITheme.corner(f, UITheme.Pill)
		table.insert(flakes, { f = f, speed = 0.03 + math.random() * 0.05, drift = 0.01 + math.random() * 0.02, phase = math.random() * 6 })
	end
	local t = 0
	snowConn = RunService.RenderStepped:Connect(function(dt: number)
		t += dt
		for _, k in flakes do
			local p = k.f.Position
			local y = p.Y.Scale + k.speed * dt
			local x = p.X.Scale + math.sin(t + k.phase) * k.drift * dt
			if y > 1.05 then
				y = -0.05
				x = math.random()
			end
			k.f.Position = UDim2.fromScale(x, y)
		end
	end)
end

local function statChip(parent: Instance, title: string, value: string, order: number)
	local chip = UITheme.frame("Stat" .. order, UDim2.fromOffset(170, 74), C.CreamDark, parent)
	chip.LayoutOrder = order
	chip.ZIndex = 4
	UITheme.corner(chip, UITheme.RadiusSmall)
	UITheme.stroke(chip, C.Gold, 2)
	UITheme.label({
		name = "Title",
		text = title,
		font = UITheme.FontBody,
		textSize = 16,
		color = C.InkSoft,
		size = UDim2.new(1, 0, 0, 24),
		position = UDim2.fromOffset(0, 6),
		zIndex = 5,
		parent = chip,
	})
	UITheme.label({
		name = "Value",
		text = value,
		textSize = 28,
		color = C.Ink,
		size = UDim2.new(1, 0, 0, 36),
		position = UDim2.fromOffset(0, 30),
		zIndex = 5,
		parent = chip,
	})
end

local function showCard(info: { seconds: number, gifts: number, stars: number }?, confirmFirst: boolean?)
	closeCard()
	HUD.setVisible(false)
	local g = UITheme.screen("SWT_Ending", UITheme.Order.Ending)
	g.IgnoreGuiInset = true
	gui = g

	local dim = UITheme.frame("Dim", UDim2.fromScale(1, 1), Color3.fromRGB(10, 14, 34), g)
	dim.BackgroundTransparency = 1
	UITheme.tween(dim, 0.8, { BackgroundTransparency = 0.35 })
	snow(dim)

	local p = UITheme.panel("Card", UDim2.fromOffset(620, 400), "cream")
	p.Instance.AnchorPoint = Vector2.new(0.5, 0.5)
	p.Instance.Position = UDim2.fromScale(0.5, 0.5)
	p.Instance.ZIndex = 3
	p.Instance.Parent = g
	UITheme.autoScale(p.Instance, { fit = Vector2.new(660, 440) })
	UITheme.pop(p.Body, 0.15)

	local main = UITheme.frame("Main", UDim2.fromScale(1, 1), nil, p.Body)
	main.ZIndex = 3
	UITheme.label({
		name = "Merry",
		text = "Merry Christmas!",
		textSize = 58,
		color = C.Red,
		stroke = C.White,
		strokeThickness = 3,
		size = UDim2.new(1, -40, 0, 70),
		position = UDim2.fromOffset(20, 26),
		zIndex = 4,
		parent = main,
	})
	UITheme.label({
		name = "Sub",
		text = "The workshop is complete.",
		textSize = 28,
		color = C.Pine,
		size = UDim2.new(1, -40, 0, 36),
		position = UDim2.fromOffset(20, 98),
		zIndex = 4,
		parent = main,
	})
	local row = UITheme.frame("Stats", UDim2.new(1, -40, 0, 80), nil, main)
	row.Position = UDim2.fromOffset(20, 150)
	row.ZIndex = 4
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Padding = UDim.new(0, 14)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row
	local i = info or lastInfo
	if i then
		statChip(row, "Your time", Format.time(i.seconds), 1)
		statChip(row, "Gifts made", Format.comma(i.gifts), 2)
		statChip(row, "Gold stars", tostring(i.stars), 3)
	end

	local confirm = UITheme.frame("Confirm", UDim2.fromScale(1, 1), nil, p.Body)
	confirm.ZIndex = 3
	confirm.Visible = false
	UITheme.label({
		name = "Ask",
		text = "Pack up the workshop and start a new Christmas?",
		textSize = 30,
		color = C.Ink,
		wrap = true,
		size = UDim2.new(1, -60, 0, 90),
		position = UDim2.fromOffset(30, 60),
		zIndex = 4,
		parent = confirm,
	})
	UITheme.label({
		name = "Note",
		text = "You start again from one toy dropper, and a gold star goes on your plot sign.",
		textSize = 20,
		font = UITheme.FontBody,
		color = C.InkSoft,
		wrap = true,
		size = UDim2.new(1, -80, 0, 60),
		position = UDim2.fromOffset(40, 160),
		zIndex = 4,
		parent = confirm,
	})

	local buttons = UITheme.frame("Buttons", UDim2.new(1, -40, 0, 72), nil, p.Body)
	buttons.AnchorPoint = Vector2.new(0.5, 1)
	buttons.Position = UDim2.new(0.5, 0, 1, -26)
	buttons.ZIndex = 4
	local bl = Instance.new("UIListLayout")
	bl.FillDirection = Enum.FillDirection.Horizontal
	bl.HorizontalAlignment = Enum.HorizontalAlignment.Center
	bl.Padding = UDim.new(0, 18)
	bl.SortOrder = Enum.SortOrder.LayoutOrder
	bl.Parent = buttons

	local newBtn: UITheme.Button
	local stayBtn: UITheme.Button
	local confirming = false
	local function setConfirm(on: boolean)
		confirming = on
		main.Visible = not on
		confirm.Visible = on
		newBtn:SetText(if on then "Yes, new Christmas!" else "Start a New Christmas")
		stayBtn:SetText(if on then "Not yet" else "Keep Exploring")
	end
	newBtn = UITheme.button({
		name = "New",
		text = "Start a New Christmas",
		size = UDim2.fromOffset(280, 66),
		textSize = 24,
		color = C.Green,
		onClick = function()
			if not confirming then
				setConfirm(true)
				return
			end
			newBtn:SetEnabled(false)
			stayBtn:SetEnabled(false)
			newBtn:SetText("Packing up...")
			Net.NewChristmas:FireServer()
		end,
		parent = buttons,
	})
	newBtn.Instance.LayoutOrder = 1
	stayBtn = UITheme.button({
		name = "Stay",
		text = "Keep Exploring",
		size = UDim2.fromOffset(220, 66),
		textSize = 24,
		color = C.Red,
		onClick = function()
			if confirming and info == nil and not lastInfo then
				closeCard()
				HUD.setVisible(true)
				return
			end
			if confirming then
				setConfirm(false)
				return
			end
			closeCard()
			restoreCamera()
			HUD.setVisible(true)
		end,
		parent = buttons,
	})
	stayBtn.Instance.LayoutOrder = 2
	if confirmFirst then
		setConfirm(true)
	end
	UITheme.sound("Fanfare")
end

---------------------------------------------------------------- the small "New Christmas" button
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

local function updateReopen()
	local plot = myPlot()
	local show = plot ~= nil and plot:GetAttribute("Complete") == true and gui == nil and saved == nil
	if show and not reopenBtn then
		local g = UITheme.screen("SWT_EndingButton", UITheme.Order.HUD)
		local b = UITheme.button({
			name = "NewChristmas",
			text = "New Christmas",
			size = UDim2.fromOffset(200, 62),
			anchor = Vector2.new(1, 0.5),
			position = UDim2.new(1, -16, 0.42, 0),
			textSize = 22,
			color = C.Gold,
			textColor = C.Ink,
			onClick = function()
				showCard(nil, true)
			end,
			parent = g,
		})
		UITheme.autoScale(b.Instance)
		reopenBtn = b
	elseif not show and reopenBtn then
		reopenBtn:Destroy()
		reopenBtn = nil
	end
end

---------------------------------------------------------------- phases
local function onPhase(phase: any, a: any, b: any)
	if phase == "start" and typeof(a) == "CFrame" then
		closeCard()
		HUD.setVisible(false)
		startCamera(a)
		UITheme.sound("Music")
	elseif phase == "team" then
		if typeof(b) == "Instance" and b:IsA("Model") then
			target = b
		end
	elseif phase == "title" then
		local info = {
			seconds = if type(a) == "table" and type(a.seconds) == "number" then a.seconds else 0,
			gifts = if type(a) == "table" and type(a.gifts) == "number" then a.gifts else 0,
			stars = if type(a) == "table" and type(a.stars) == "number" then a.stars else 0,
		}
		lastInfo = info
		task.delay(0.4, showCard, info)
	elseif phase == "reset" then
		closeCard()
		restoreCamera()
		HUD.setVisible(true)
		lastInfo = nil
	end
end

function Ending.Start()
	Net.Ending.OnClientEvent:Connect(onPhase)
	task.spawn(function()
		while true do
			local ok, err = pcall(updateReopen :: any)
			if not ok then
				warn("[Ending]", err)
			end
			task.wait(1)
		end
	end)
end

return Ending
