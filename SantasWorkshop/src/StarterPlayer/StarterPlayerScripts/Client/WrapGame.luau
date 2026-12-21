--!strict
-- WrapGame (gameplay, client): the quick 3-tap wrap. Not a minigame: about 2 s.
--   Fold -> Tape -> Ribbon, one big button that changes each step.
-- Interact calls WrapGame.open(itemId, model) when the player taps a toy waiting at
-- the wrap table. The client sends Net.Action("WrapStart", id) then
-- ("WrapStep", id, 1..3); the server validates order and the minimum wrap time and
-- answers with Net.Fx("WrapState", id, step, ok, reason) to this player only.
-- Keyboard: E or F presses the current step.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local Logic = require(Shared:WaitForChild("StationLogic"))

local WrapGame = {}

local player = Players.LocalPlayer
local MAX_DIST = 26 -- close the panel past this distance from the toy
local STEP_GAP = 0.42 -- the next step button pops in after this (paces the wrap to ~1.5-2 s)

local gui: ScreenGui? = nil
local panel: UITheme.Panel? = nil
local actionBtn: UITheme.Button? = nil
local dots: { Frame } = {}
local hint: TextLabel? = nil

type Session = { id: string, model: Model?, step: number, readyAt: number, opened: number, closing: boolean }
local session: Session? = nil

local STEP_TEXT = { "Fold!", "Tape!", "Ribbon!" }
local STEP_HINT = { "Fold the paper round the toy", "Seal it with tape", "Pop the bow on top" }
local STEP_COLOR = { UITheme.Color.Red, UITheme.Color.Blue, UITheme.Color.Gold }

local function build()
	if gui then
		return
	end
	local g = UITheme.screen("SWT_WrapGame", UITheme.Order.Game)
	g.Enabled = false
	gui = g

	local p = UITheme.panel("Wrap", UDim2.fromOffset(330, 200), "pine")
	p.Instance.AnchorPoint = Vector2.new(0.5, 1)
	p.Instance.Position = UDim2.new(0.5, 0, 1, -150)
	p.Instance.Parent = g
	UITheme.autoScale(p.Instance, { fit = Vector2.new(360, 240) })
	UITheme.titleRibbon(p.Body, "Wrap it!", 200)
	panel = p

	hint = UITheme.label({
		name = "Hint",
		text = "",
		textSize = 20,
		font = UITheme.FontBody,
		color = UITheme.Color.Snow,
		size = UDim2.new(1, -24, 0, 26),
		position = UDim2.fromOffset(12, 30),
		zIndex = 4,
		parent = p.Body,
	})

	local row = UITheme.frame("Dots", UDim2.new(1, 0, 0, 22), nil, p.Body)
	row.Position = UDim2.fromOffset(0, 60)
	row.ZIndex = 4
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Padding = UDim.new(0, 14)
	layout.Parent = row
	for i = 1, 3 do
		local d = UITheme.frame("Dot" .. i, UDim2.fromOffset(60, 20), UITheme.Color.PineDark, row)
		d.ZIndex = 4
		d.LayoutOrder = i
		UITheme.corner(d, UITheme.Pill)
		UITheme.stroke(d, UITheme.Color.Gold, 2)
		UITheme.label({
			name = "Text",
			text = Logic.WrapStepNames[i],
			textSize = 14,
			color = UITheme.Color.GoldLight,
			zIndex = 5,
			parent = d,
		})
		dots[i] = d
	end

	actionBtn = UITheme.button({
		name = "Step",
		text = STEP_TEXT[1],
		size = UDim2.fromOffset(220, 72),
		position = UDim2.new(0.5, 0, 1, -16),
		anchor = Vector2.new(0.5, 1),
		textSize = 34,
		color = STEP_COLOR[1],
		sound = "Step",
		onClick = function()
			WrapGame.press()
		end,
		parent = p.Body,
	})
	local b = actionBtn :: UITheme.Button
	b.Instance.ZIndex = 4
end

local function paint()
	local s = session
	if not s or not actionBtn or not hint then
		return
	end
	local step = math.min(s.step + 1, 3)
	local btn = actionBtn :: UITheme.Button
	btn:SetText(if s.step >= 3 then "Done!" else STEP_TEXT[step])
	btn:SetColor(STEP_COLOR[step])
	btn:SetEnabled(s.step < 3)
	;(hint :: TextLabel).Text = if s.step >= 3 then "Wrapped!" else STEP_HINT[step]
	for i, d in dots do
		d.BackgroundColor3 = if i <= s.step then UITheme.Color.Gold else UITheme.Color.PineDark
	end
end

function WrapGame.isOpen(): boolean
	return session ~= nil
end

function WrapGame.close()
	session = nil
	if gui then
		gui.Enabled = false
	end
end

local function closeSoon(delay: number)
	local s = session
	if not s then
		return
	end
	s.closing = true
	task.delay(delay, function()
		if session == s then
			WrapGame.close()
		end
	end)
end

function WrapGame.open(itemId: string, model: Model?)
	if session and session.id == itemId and not session.closing then
		return
	end
	build()
	local now = os.clock()
	session = { id = itemId, model = model, step = 0, readyAt = now + 0.15, opened = now, closing = false }
	Net.Action:FireServer("WrapStart", itemId)
	paint()
	local g = gui :: ScreenGui
	g.Enabled = true
	if panel then
		UITheme.pop(panel.Body, 0.12)
	end
end

function WrapGame.press()
	local s = session
	if not s or s.closing or s.step >= 3 then
		return
	end
	local now = os.clock()
	if now < s.readyAt then
		return -- the next step is still popping in
	end
	s.step += 1
	s.readyAt = now + STEP_GAP
	Net.Action:FireServer("WrapStep", s.id, s.step)
	paint()
	if actionBtn then
		UITheme.pop(actionBtn.Face, 0.15)
	end
	if s.step >= 3 then
		closeSoon(0.9)
	end
end

local function onWrapState(itemId: any, step: any, ok: any, reason: any)
	local s = session
	if not s or tostring(s.id) ~= tostring(itemId) then
		return
	end
	if ok == false then
		if actionBtn then
			UITheme.shake(actionBtn.Face)
		end
		if hint then
			hint.Text = if reason == "far" then "Get closer to the table!" else "Try again!"
		end
		closeSoon(0.6)
	elseif step == 3 then
		closeSoon(0.4)
	end
end

local function tooFar(s: Session): boolean
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local m = s.model
	if not hrp or not hrp:IsA("BasePart") then
		return true
	end
	if m and m.Parent then
		return (m:GetPivot().Position - hrp.Position).Magnitude > MAX_DIST
	end
	return false
end

function WrapGame.Start()
	Net.Fx.OnClientEvent:Connect(function(cue: any, ...: any)
		if cue == "WrapState" then
			local a, b, c, d = ...
			onWrapState(a, b, c, d)
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not session then
			return
		end
		if input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.F then
			WrapGame.press()
		end
	end)
	-- watchdog: walked away, toy gone, or abandoned
	task.spawn(function()
		while true do
			task.wait(0.25)
			local s = session
			if s and not s.closing then
				local gone = s.model ~= nil and (s.model :: Model).Parent == nil and s.step < 3
				if gone or tooFar(s) or os.clock() - s.opened > Logic.WrapTimeout then
					WrapGame.close()
				end
			end
		end
	end)
end

return WrapGame
