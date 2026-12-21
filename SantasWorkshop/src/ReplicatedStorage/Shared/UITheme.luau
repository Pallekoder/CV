--!strict
-- UITheme: the look of every screen UI in Santa's Workshop Tycoon. Owner: ui.
-- Gameplay UIs (WrapGame, SortGame, Ending) use these helpers so the whole game reads as one.
--
-- Rules
--  * Fonts: FredokaOne for titles, numbers and buttons; Builder Sans Bold for longer body text.
--  * Panels: cream body with a candy-cane edge, or deep pine green with a gold edge. Rounded corners,
--    UIStroke outlines, a soft drop shadow (a darker offset frame). No image ids anywhere: glyphs are
--    drawn from Frames (coin, check, cross, chevron, diamond).
--  * Sizes are DESIGN pixels on a 1280x720 reference. Every anchored widget gets UITheme.autoScale(),
--    a UIScale that follows the screen (clamped 0.72..1.3) and can shrink further to fit the screen.
--    So a 62 px design button is >= 44.6 px on the smallest phone.
--  * Mobile: keep the bottom corners free (thumbstick bottom-left, jump bottom-right) and stay below
--    the Roblox top bar (ScreenGuis use CoreUISafeInsets).
--  * Sounds-quiet rule: every UI sound plays at UITheme.Volume (0.3) and an empty id ("") is skipped.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local UITheme = {}

---------------------------------------------------------------------------
-- Tokens
---------------------------------------------------------------------------

UITheme.Font = Font.fromEnum(Enum.Font.FredokaOne)
UITheme.FontBody = Font.fromEnum(Enum.Font.BuilderSansBold)

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- In step with art3d swt3d.PAL where the same idea exists (TRED, HOLLY, GOLD, CREAM...).
UITheme.Color = {
	Cream = rgb(252, 242, 222),
	CreamDark = rgb(236, 220, 192),
	Ink = rgb(78, 44, 34), -- cocoa brown text on cream
	InkSoft = rgb(132, 98, 82),
	Red = rgb(214, 44, 54), -- candy red (TRED, a touch brighter for UI)
	RedDark = rgb(140, 24, 32), -- DRED
	Green = rgb(46, 166, 86), -- button green
	GreenDark = rgb(20, 100, 52),
	Pine = rgb(24, 96, 56), -- HOLLY, deep green panels
	PineDark = rgb(12, 52, 32),
	Gold = rgb(246, 192, 62), -- GOLD
	GoldDark = rgb(170, 112, 22),
	GoldLight = rgb(255, 230, 150),
	White = rgb(255, 255, 255),
	Snow = rgb(236, 244, 255),
	Shadow = rgb(24, 12, 10),
	Grey = rgb(160, 150, 142),
	GreyDark = rgb(100, 92, 86),
	Afford = rgb(96, 230, 124), -- pad price you can pay
	CantAfford = rgb(255, 104, 96), -- pad price you cannot pay yet
	Blue = rgb(52, 110, 200), -- TBLUE
}

-- Gift tag colours, identical to swt3d.PAL (TRED, TGREEN, TBLUE, GOLD) so the UI matches the tags.
UITheme.TagColor = {
	Red = rgb(204, 40, 48),
	Green = rgb(38, 140, 72),
	Blue = rgb(52, 110, 200),
	Gold = rgb(240, 186, 60),
} :: { [string]: Color3 }

UITheme.Radius = UDim.new(0, 16)
UITheme.RadiusSmall = UDim.new(0, 10)
UITheme.Pill = UDim.new(0.5, 0)
UITheme.Volume = 0.3
UITheme.MinTouch = 44 -- real pixels; design buttons are >= 62 so 62 * 0.72 >= 44
UITheme.DesignSize = Vector2.new(1280, 720)
UITheme.MinScale = 0.72
UITheme.MaxScale = 1.3

-- Display orders (higher draws on top)
UITheme.Order = {
	World = 1, -- (BillboardGuis are not affected; kept for reference)
	HUD = 5,
	Game = 10, -- gameplay overlays (WrapGame, SortGame)
	Panel = 20, -- upgrade panel
	Toast = 30,
	Ending = 40,
}

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

function UITheme.darker(c: Color3, amount: number?): Color3
	return c:Lerp(Color3.new(0, 0, 0), amount or 0.35)
end

function UITheme.lighter(c: Color3, amount: number?): Color3
	return c:Lerp(Color3.new(1, 1, 1), amount or 0.35)
end

function UITheme.tween(
	inst: Instance,
	t: number,
	props: { [string]: any },
	style: Enum.EasingStyle?,
	dir: Enum.EasingDirection?
): Tween
	local tw = TweenService:Create(
		inst,
		TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out),
		props
	)
	tw:Play()
	return tw
end

function UITheme.corner(parent: Instance, radius: UDim?): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = radius or UITheme.Radius
	c.Parent = parent
	return c
end

-- Border stroke for frames/buttons.
function UITheme.stroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.Parent = parent
	return s
end

-- Outline around the glyphs of a TextLabel/TextButton.
function UITheme.textStroke(label: Instance, color: Color3, thickness: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Color = color
	s.Thickness = thickness or 2
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.Parent = label
	return s
end

function UITheme.padding(parent: Instance, top: number, right: number?, bottom: number?, left: number?): UIPadding
	local p = Instance.new("UIPadding")
	p.PaddingTop = UDim.new(0, top)
	p.PaddingRight = UDim.new(0, right or top)
	p.PaddingBottom = UDim.new(0, bottom or top)
	p.PaddingLeft = UDim.new(0, left or right or top)
	p.Parent = parent
	return p
end

export type LabelProps = {
	name: string?,
	text: string?,
	size: UDim2?,
	position: UDim2?,
	anchor: Vector2?,
	textSize: number?,
	color: Color3?,
	font: Font?,
	xAlign: Enum.TextXAlignment?,
	yAlign: Enum.TextYAlignment?,
	stroke: Color3?,
	strokeThickness: number?,
	wrap: boolean?,
	autoSize: Enum.AutomaticSize?,
	zIndex: number?,
	rich: boolean?,
	parent: Instance?,
}

function UITheme.label(p: LabelProps): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = p.name or "Label"
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.FontFace = p.font or UITheme.Font
	l.Text = p.text or ""
	l.TextSize = p.textSize or 20
	l.TextColor3 = p.color or UITheme.Color.Ink
	l.TextXAlignment = p.xAlign or Enum.TextXAlignment.Center
	l.TextYAlignment = p.yAlign or Enum.TextYAlignment.Center
	l.TextWrapped = p.wrap or false
	l.RichText = p.rich or false
	l.Size = p.size or UDim2.fromScale(1, 1)
	if p.position then
		l.Position = p.position
	end
	if p.anchor then
		l.AnchorPoint = p.anchor
	end
	if p.autoSize then
		l.AutomaticSize = p.autoSize
	end
	if p.zIndex then
		l.ZIndex = p.zIndex
	end
	if p.stroke then
		UITheme.textStroke(l, p.stroke, p.strokeThickness)
	end
	if p.parent then
		l.Parent = p.parent
	end
	return l
end

function UITheme.frame(name: string, size: UDim2, color: Color3?, parent: Instance?): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = size
	f.BorderSizePixel = 0
	if color then
		f.BackgroundColor3 = color
		f.BackgroundTransparency = 0
	else
		f.BackgroundTransparency = 1
	end
	if parent then
		f.Parent = parent
	end
	return f
end

function UITheme.isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

---------------------------------------------------------------------------
-- Screens and scaling
---------------------------------------------------------------------------

local function playerGui(): PlayerGui?
	local lp = Players.LocalPlayer
	if not lp then
		return nil
	end
	return lp:WaitForChild("PlayerGui") :: PlayerGui
end

-- A ScreenGui in the local PlayerGui. Re-uses one with the same name.
function UITheme.screen(name: string, displayOrder: number?): ScreenGui
	local pg = playerGui()
	local existing = pg and pg:FindFirstChild(name)
	if existing and existing:IsA("ScreenGui") then
		return existing
	end
	local g = Instance.new("ScreenGui")
	g.Name = name
	g.ResetOnSpawn = false
	g.IgnoreGuiInset = false
	g.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	g.DisplayOrder = displayOrder or UITheme.Order.HUD
	g.Parent = pg
	return g
end

local usable = UITheme.DesignSize
local scaleNow = 1
local scaleListeners: { () -> () } = {}
local measureStarted = false

local function recompute()
	local s = math.min(usable.X / UITheme.DesignSize.X, usable.Y / UITheme.DesignSize.Y)
	scaleNow = math.clamp(s, UITheme.MinScale, UITheme.MaxScale)
	for _, fn in table.clone(scaleListeners) do
		task.spawn(fn)
	end
end

local function startMeasure()
	if measureStarted or not RunService:IsClient() then
		return
	end
	measureStarted = true
	local g = UITheme.screen("SWT_Measure", 0)
	local probe = UITheme.frame("Probe", UDim2.fromScale(1, 1), nil, g)
	local function update()
		local a = probe.AbsoluteSize
		if a.X > 1 and a.Y > 1 then
			usable = a
			recompute()
		end
	end
	probe:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	update()
end

-- Current global UI scale (design px -> real px).
function UITheme.scale(): number
	startMeasure()
	return scaleNow
end

-- Usable screen size in real pixels (below the top bar, inside safe insets).
function UITheme.screenSize(): Vector2
	startMeasure()
	return usable
end

function UITheme.onScale(fn: () -> ()): () -> ()
	startMeasure()
	table.insert(scaleListeners, fn)
	return function()
		local i = table.find(scaleListeners, fn)
		if i then
			table.remove(scaleListeners, i)
		end
	end
end

export type AutoScaleOpts = {
	fit: Vector2?, -- design size of the widget: shrink further so it fits on screen
	margin: Vector2?, -- real pixels to keep free around it (default 24, 24)
	reserveTop: number?, -- design px reserved above (e.g. the money bar) when fitting
}

-- Adds a UIScale that follows the screen. Put it on an ANCHORED widget (it scales about its AnchorPoint).
function UITheme.autoScale(gui: GuiObject, opts: AutoScaleOpts?): UIScale
	local uiScale = Instance.new("UIScale")
	uiScale.Name = "AutoScale"
	uiScale.Parent = gui
	local o: AutoScaleOpts = opts or {}
	local function apply()
		local s = UITheme.scale()
		local fit = o.fit
		if fit then
			local margin = o.margin or Vector2.new(24, 24)
			local scr = UITheme.screenSize()
			local reserve = (o.reserveTop or 0) * s
			local sx = (scr.X - margin.X) / fit.X
			local sy = (scr.Y - margin.Y - reserve) / fit.Y
			s = math.max(0.3, math.min(s, sx, sy))
		end
		uiScale.Scale = s
	end
	local disconnect = UITheme.onScale(apply)
	gui.Destroying:Connect(disconnect)
	apply()
	return uiScale
end

---------------------------------------------------------------------------
-- Candy cane + glyphs (drawn from Frames, no images)
---------------------------------------------------------------------------

-- Hard-edged red/white stripes. Parent it to a UIStroke for a candy-cane edge or to a Frame for a bar.
-- Roblox allows 20 keypoints, so at most 10 stripes per object.
function UITheme.candyGradient(parent: Instance, stripes: number?, rotation: number?, a: Color3?, b: Color3?): UIGradient
	local n = math.clamp(stripes or 10, 2, 10)
	local c1 = a or UITheme.Color.Red
	local c2 = b or UITheme.Color.White
	local kps = { ColorSequenceKeypoint.new(0, c1) }
	for i = 1, n - 1 do
		local t = i / n
		local prev = if (i - 1) % 2 == 0 then c1 else c2
		local nextC = if i % 2 == 0 then c1 else c2
		table.insert(kps, ColorSequenceKeypoint.new(t - 0.002, prev))
		table.insert(kps, ColorSequenceKeypoint.new(t, nextC))
	end
	table.insert(kps, ColorSequenceKeypoint.new(1, if (n - 1) % 2 == 0 then c1 else c2))
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(kps)
	g.Rotation = rotation or 35
	g.Parent = parent
	return g
end

-- A rounded bar from p0 to p1 (pixel coords inside parent). The building block of every glyph.
function UITheme.bar(parent: Instance, p0: Vector2, p1: Vector2, thickness: number, color: Color3, z: number?): Frame
	local d = p1 - p0
	local len = d.Magnitude + thickness
	local mid = (p0 + p1) / 2
	local f = UITheme.frame("Bar", UDim2.fromOffset(len, thickness), color, parent)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromOffset(mid.X, mid.Y)
	f.Rotation = math.deg(math.atan2(d.Y, d.X))
	if z then
		f.ZIndex = z
	end
	UITheme.corner(f, UITheme.Pill)
	return f
end

-- Gold coin with a "$", size in design px.
function UITheme.coin(size: number, parent: Instance?): Frame
	local C = UITheme.Color
	local coin = UITheme.frame("Coin", UDim2.fromOffset(size, size), C.Gold, parent)
	UITheme.corner(coin, UITheme.Pill)
	UITheme.stroke(coin, C.GoldDark, math.max(2, size * 0.07))
	local inner = UITheme.frame("Rim", UDim2.fromScale(0.72, 0.72), nil, coin)
	inner.AnchorPoint = Vector2.new(0.5, 0.5)
	inner.Position = UDim2.fromScale(0.5, 0.5)
	UITheme.corner(inner, UITheme.Pill)
	UITheme.stroke(inner, C.GoldLight, math.max(1, size * 0.04), 0.2)
	local shine = UITheme.frame("Shine", UDim2.fromScale(0.22, 0.22), C.White, coin)
	shine.Position = UDim2.fromScale(0.2, 0.16)
	shine.BackgroundTransparency = 0.35
	UITheme.corner(shine, UITheme.Pill)
	UITheme.label({
		name = "Sign",
		text = "$",
		textSize = math.floor(size * 0.62),
		color = C.GoldDark,
		size = UDim2.fromScale(1, 1),
		parent = coin,
	})
	return coin
end

-- Checkmark glyph in a size x size box.
function UITheme.check(size: number, color: Color3, parent: Instance?): Frame
	local box = UITheme.frame("Check", UDim2.fromOffset(size, size), nil, parent)
	local t = math.max(3, size * 0.16)
	UITheme.bar(box, Vector2.new(0.16, 0.54) * size, Vector2.new(0.4, 0.78) * size, t, color)
	UITheme.bar(box, Vector2.new(0.4, 0.78) * size, Vector2.new(0.84, 0.24) * size, t, color)
	return box
end

-- X glyph.
function UITheme.cross(size: number, color: Color3, parent: Instance?): Frame
	local box = UITheme.frame("Cross", UDim2.fromOffset(size, size), nil, parent)
	local t = math.max(3, size * 0.16)
	UITheme.bar(box, Vector2.new(0.22, 0.22) * size, Vector2.new(0.78, 0.78) * size, t, color)
	UITheme.bar(box, Vector2.new(0.78, 0.22) * size, Vector2.new(0.22, 0.78) * size, t, color)
	return box
end

-- Downward chevron (the guide arrow head). Use Rotation on the box to point elsewhere.
function UITheme.chevron(size: number, color: Color3, parent: Instance?): Frame
	local box = UITheme.frame("Chevron", UDim2.fromOffset(size, size), nil, parent)
	local t = math.max(4, size * 0.2)
	UITheme.bar(box, Vector2.new(0.18, 0.3) * size, Vector2.new(0.5, 0.68) * size, t, color)
	UITheme.bar(box, Vector2.new(0.82, 0.3) * size, Vector2.new(0.5, 0.68) * size, t, color)
	return box
end

-- Small rotated square, used as a bullet / sparkle.
function UITheme.diamond(size: number, color: Color3, parent: Instance?): Frame
	local d = UITheme.frame("Diamond", UDim2.fromOffset(size * 0.72, size * 0.72), color, parent)
	d.Rotation = 45
	UITheme.corner(d, UDim.new(0, math.max(2, size * 0.12)))
	return d
end

-- Scale bump on an inner element (uses its own UIScale named "Pop"; do not use on autoScaled widgets).
function UITheme.pop(gui: GuiObject, amount: number?)
	local sc = gui:FindFirstChild("Pop")
	local uiScale: UIScale
	if sc and sc:IsA("UIScale") then
		uiScale = sc
	else
		uiScale = Instance.new("UIScale")
		uiScale.Name = "Pop"
		uiScale.Parent = gui
	end
	uiScale.Scale = 1 + (amount or 0.18)
	UITheme.tween(uiScale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
end

-- Quick horizontal shake (for "not enough money" and wrong answers).
function UITheme.shake(gui: GuiObject)
	local base = gui.Position
	task.spawn(function()
		for _, dx in { -8, 7, -5, 4, -2, 0 } do
			gui.Position = base + UDim2.fromOffset(dx, 0)
			task.wait(0.03)
		end
		gui.Position = base
	end)
end

---------------------------------------------------------------------------
-- Panels
---------------------------------------------------------------------------

export type PanelStyle = "cream" | "pine"
export type Panel = {
	Instance: Frame, -- transparent holder: position/size/anchor THIS
	Body: Frame, -- put content here
	Stroke: UIStroke,
}

-- Cream body with a candy-cane edge and dark red outline, or pine green with a gold edge.
-- The decoration draws outside Body by `edge` px (default 5) + 2 px outline; leave that much margin.
function UITheme.panel(name: string, size: UDim2, style: PanelStyle?, edge: number?): Panel
	local C = UITheme.Color
	local st: PanelStyle = style or "cream"
	local e = edge or 5
	local holder = UITheme.frame(name, size)

	local shadow = UITheme.frame("Shadow", UDim2.new(1, (e + 2) * 2, 1, (e + 2) * 2), C.Shadow, holder)
	shadow.AnchorPoint = Vector2.new(0.5, 0.5)
	shadow.Position = UDim2.new(0.5, 0, 0.5, 6)
	shadow.BackgroundTransparency = 0.6
	shadow.ZIndex = 0
	UITheme.corner(shadow, UDim.new(0, UITheme.Radius.Offset + e + 2))

	local outline = UITheme.frame(
		"Outline",
		UDim2.new(1, (e + 2) * 2, 1, (e + 2) * 2),
		if st == "cream" then C.RedDark else C.PineDark,
		holder
	)
	outline.AnchorPoint = Vector2.new(0.5, 0.5)
	outline.Position = UDim2.fromScale(0.5, 0.5)
	outline.ZIndex = 1
	UITheme.corner(outline, UDim.new(0, UITheme.Radius.Offset + e + 2))

	local body = UITheme.frame("Body", UDim2.fromScale(1, 1), if st == "cream" then C.Cream else C.Pine, holder)
	body.ZIndex = 2
	UITheme.corner(body, UITheme.Radius)
	local stroke: UIStroke
	if st == "cream" then
		stroke = UITheme.stroke(body, C.White, e)
		UITheme.candyGradient(stroke, 10, 35)
	else
		stroke = UITheme.stroke(body, C.Gold, e)
	end
	return { Instance = holder, Body = body, Stroke = stroke }
end

-- Title ribbon that sits across the top edge of a panel (pine with gold text border).
function UITheme.titleRibbon(parent: Instance, text: string, width: number?): Frame
	local C = UITheme.Color
	local w = width or 260
	local rib = UITheme.frame("Title", UDim2.fromOffset(w, 44), C.Red, parent)
	rib.AnchorPoint = Vector2.new(0.5, 0.5)
	rib.Position = UDim2.fromScale(0.5, 0)
	rib.ZIndex = 5
	UITheme.corner(rib, UDim.new(0, 12))
	UITheme.stroke(rib, C.RedDark, 3)
	UITheme.label({
		name = "Text",
		text = text,
		textSize = 26,
		color = C.White,
		stroke = C.RedDark,
		strokeThickness = 2,
		zIndex = 6,
		parent = rib,
	})
	return rib
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

export type ButtonProps = {
	name: string?,
	text: string?,
	size: UDim2?,
	position: UDim2?,
	anchor: Vector2?,
	color: Color3?,
	textColor: Color3?,
	textSize: number?,
	sound: string?, -- UI sound name on click (default "UIClick")
	onClick: (() -> ())?,
	parent: Instance?,
}

export type Button = {
	Instance: Frame,
	Face: TextButton,
	Label: TextLabel,
	SetText: (self: Button, text: string) -> (),
	SetColor: (self: Button, color: Color3) -> (),
	SetEnabled: (self: Button, enabled: boolean) -> (),
	IsEnabled: (self: Button) -> boolean,
	Destroy: (self: Button) -> (),
}

-- Chunky candy button: a darker "base" under the face, a glossy top, and a press bounce.
-- Disabled buttons turn grey and shake on press instead of calling onClick.
function UITheme.button(p: ButtonProps): Button
	local C = UITheme.Color
	local color = p.color or C.Green
	local holder = UITheme.frame(p.name or "Button", p.size or UDim2.fromOffset(180, 62))
	if p.position then
		holder.Position = p.position
	end
	if p.anchor then
		holder.AnchorPoint = p.anchor
	end

	local DEPTH = 5
	local base = UITheme.frame("Base", UDim2.new(1, 0, 1, 0), UITheme.darker(color, 0.4), holder)
	base.Position = UDim2.fromOffset(0, DEPTH)
	UITheme.corner(base, UDim.new(0, 14))

	local face = Instance.new("TextButton")
	face.Name = "Face"
	face.Text = ""
	face.AutoButtonColor = false
	face.BorderSizePixel = 0
	face.BackgroundColor3 = color
	face.Size = UDim2.fromScale(1, 1)
	face.ZIndex = 2
	face.Parent = holder
	UITheme.corner(face, UDim.new(0, 14))
	local faceStroke = UITheme.stroke(face, UITheme.darker(color, 0.45), 2.5)

	local gloss = UITheme.frame("Gloss", UDim2.new(1, -10, 0.42, 0), C.White, face)
	gloss.Position = UDim2.fromOffset(5, 4)
	gloss.BackgroundTransparency = 0.82
	gloss.ZIndex = 3
	UITheme.corner(gloss, UDim.new(0, 10))

	local label = UITheme.label({
		name = "Text",
		text = p.text or "",
		textSize = p.textSize or 26,
		color = p.textColor or C.White,
		stroke = UITheme.darker(color, 0.55),
		strokeThickness = 2,
		size = UDim2.new(1, -16, 1, -4),
		position = UDim2.fromScale(0.5, 0.5),
		anchor = Vector2.new(0.5, 0.5),
		zIndex = 4,
		parent = face,
	})

	local enabled = true
	local currentColor = color
	local pressed = false

	local function paint()
		local c = if enabled then currentColor else C.Grey
		face.BackgroundColor3 = c
		base.BackgroundColor3 = UITheme.darker(c, 0.4)
		faceStroke.Color = UITheme.darker(c, 0.45)
		local ls = label:FindFirstChildOfClass("UIStroke")
		if ls then
			ls.Color = UITheme.darker(c, 0.55)
		end
	end

	local function press()
		if pressed then
			return
		end
		pressed = true
		UITheme.tween(face, 0.07, { Position = UDim2.fromOffset(0, DEPTH - 1) })
	end
	local function release()
		if not pressed then
			return
		end
		pressed = false
		UITheme.tween(face, 0.28, { Position = UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	end

	face.InputBegan:Connect(function(input: InputObject)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			press()
		end
	end)
	face.InputEnded:Connect(function(input: InputObject)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			release()
		end
	end)
	face.MouseLeave:Connect(release)
	face.Activated:Connect(function()
		if enabled then
			UITheme.sound(p.sound or "UIClick")
			if p.onClick then
				task.spawn(p.onClick)
			end
		else
			UITheme.sound("Error")
			UITheme.shake(face)
		end
	end)

	local btn = {} :: Button
	btn.Instance = holder
	btn.Face = face
	btn.Label = label
	function btn.SetText(_self: Button, text: string)
		label.Text = text
	end
	function btn.SetColor(_self: Button, c: Color3)
		currentColor = c
		paint()
	end
	function btn.SetEnabled(_self: Button, on: boolean)
		enabled = on
		paint()
	end
	function btn.IsEnabled(_self: Button): boolean
		return enabled
	end
	function btn.Destroy(_self: Button)
		holder:Destroy()
	end
	if p.parent then
		holder.Parent = p.parent
	end
	return btn
end

-- Round icon button (e.g. the close X). Size in design px, >= 56 so it stays >= 40 px on phones.
function UITheme.iconButton(name: string, size: number, color: Color3, glyph: (number, Color3, Instance?) -> Frame, onClick: () -> ()): Button
	local b = UITheme.button({
		name = name,
		text = "",
		size = UDim2.fromOffset(size, size),
		color = color,
		onClick = onClick,
	})
	for _, d in b.Instance:GetDescendants() do
		if d:IsA("UICorner") then
			d.CornerRadius = UITheme.Pill
		end
	end
	local g = glyph(math.floor(size * 0.5), UITheme.Color.White, b.Face)
	g.AnchorPoint = Vector2.new(0.5, 0.5)
	g.Position = UDim2.fromScale(0.5, 0.5)
	g.ZIndex = 5
	for _, d in g:GetDescendants() do
		if d:IsA("GuiObject") then
			d.ZIndex = 5
		end
	end
	return b
end

---------------------------------------------------------------------------
-- Sounds (quiet rule)
---------------------------------------------------------------------------

local soundsModule: any = nil
local soundsTried = false
local lastPlayed: { [string]: number } = {}

local function sounds(): any
	if not soundsTried then
		soundsTried = true
		local shared = ReplicatedStorage:FindFirstChild("Shared")
		local mod = shared and shared:FindFirstChild("Sounds")
		if mod and mod:IsA("ModuleScript") then
			local ok, res = pcall(require, mod)
			if ok and type(res) == "table" then
				soundsModule = res
			end
		end
	end
	return soundsModule
end

-- Plays a 2D UI sound from Shared/Sounds (gameplay) by name at UITheme.Volume (0.3).
-- Ids are "" until M2, and Sounds.play skips those silently. Throttled per name (60 ms).
function UITheme.sound(name: string, volumeScale: number?)
	if not RunService:IsClient() then
		return
	end
	local now = os.clock()
	local last = lastPlayed[name]
	if last and now - last < 0.06 then
		return
	end
	lastPlayed[name] = now
	local S = sounds()
	if S and type(S.play) == "function" then
		pcall(S.play, name, nil, { volume = UITheme.Volume * (volumeScale or 1) })
	end
end

return UITheme
