--!strict
-- Small UI kit so every panel, board and button looks the same: chunky, rounded, thick outlines.
local TweenService = game:GetService("TweenService")
local Ui = {}

Ui.FONT = Enum.Font.FredokaOne
Ui.NAVY = Color3.fromRGB(27, 33, 62)
Ui.PANEL = Color3.fromRGB(38, 47, 88)
Ui.GREEN = Color3.fromRGB(86, 214, 74)
Ui.GREY = Color3.fromRGB(120, 126, 145)
Ui.GOLD = Color3.fromRGB(255, 203, 66)
Ui.TEAL = Color3.fromRGB(64, 224, 200)
Ui.RED = Color3.fromRGB(240, 74, 74)
Ui.BLUE = Color3.fromRGB(70, 150, 255)
Ui.TIERS = { -- rank and item rarity colours, 1..12
	Color3.fromRGB(200, 205, 215), Color3.fromRGB(150, 230, 140), Color3.fromRGB(90, 210, 110), Color3.fromRGB(90, 190, 255),
	Color3.fromRGB(80, 130, 255), Color3.fromRGB(170, 110, 255), Color3.fromRGB(220, 90, 240), Color3.fromRGB(255, 170, 60),
	Color3.fromRGB(255, 120, 50), Color3.fromRGB(255, 70, 80), Color3.fromRGB(255, 230, 90), Color3.fromRGB(120, 255, 240),
}

function Ui.rgb(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

-- make("Frame", { Size = ..., Parent = ... }, { children })
function Ui.make(class: string, props: { [string]: any }?, children: { Instance }?): any
	local i = Instance.new(class) :: any
	if i:IsA("GuiObject") then
		i.BorderSizePixel = 0
	end
	if i:IsA("TextLabel") or i:IsA("TextButton") or i:IsA("TextBox") then
		i.Font = Ui.FONT
		i.TextColor3 = Color3.new(1, 1, 1)
		i.BackgroundTransparency = if i:IsA("TextLabel") then 1 else 0
		i.Text = ""
	end
	local parent = nil
	for k, v in props or {} do
		if k == "Parent" then
			parent = v
		else
			i[k] = v
		end
	end
	for _, c in children or {} do
		c.Parent = i
	end
	if parent then
		i.Parent = parent
	end
	return i
end

function Ui.corner(px: number): UICorner
	return Ui.make("UICorner", { CornerRadius = UDim.new(0, px) })
end

function Ui.stroke(px: number, color: Color3?, text: boolean?): UIStroke
	return Ui.make("UIStroke", {
		Thickness = px, Color = color or Color3.fromRGB(12, 14, 28),
		ApplyStrokeMode = if text then Enum.ApplyStrokeMode.Contextual else Enum.ApplyStrokeMode.Border,
	})
end

function Ui.pad(px: number): UIPadding
	local u = UDim.new(0, px)
	return Ui.make("UIPadding", { PaddingTop = u, PaddingBottom = u, PaddingLeft = u, PaddingRight = u })
end

function Ui.list(dir: Enum.FillDirection, gap: number, h: Enum.HorizontalAlignment?, v: Enum.VerticalAlignment?): UIListLayout
	return Ui.make("UIListLayout", {
		FillDirection = dir, Padding = UDim.new(0, gap), SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = h or Enum.HorizontalAlignment.Center, VerticalAlignment = v or Enum.VerticalAlignment.Top,
	})
end

-- Outlined label. Set TextScaled = false and TextSize for fixed-size text.
function Ui.label(text: string, props: { [string]: any }?): TextLabel
	local l = Ui.make("TextLabel", { Text = text, TextScaled = true, RichText = true, Size = UDim2.fromScale(1, 1) })
	for k, v in props or {} do
		l[k] = v
	end
	Ui.stroke(2, nil, true).Parent = l
	return l
end

-- Chunky button with a press bounce. Returns the button; its label is button.Label.
function Ui.button(text: string, color: Color3, onClick: () -> (), props: { [string]: any }?): TextButton
	local b = Ui.make("TextButton", { BackgroundColor3 = color, AutoButtonColor = true, Size = UDim2.fromOffset(140, 44) }, {
		Ui.corner(10), Ui.stroke(3),
		Ui.make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(190, 190, 200)) }),
	})
	local scale = Ui.make("UIScale", { Parent = b })
	Ui.label(text, { Name = "Label", Size = UDim2.new(1, -12, 1, -10), Position = UDim2.fromOffset(6, 5), Parent = b })
	for k, v in props or {} do
		b[k] = v
	end
	b.Activated:Connect(function()
		scale.Scale = 0.9
		TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
		onClick()
	end)
	return b
end

function Ui.tween(i: Instance, time: number, goal: { [string]: any }, style: Enum.EasingStyle?): Tween
	local t = TweenService:Create(i, TweenInfo.new(time, style or Enum.EasingStyle.Quad), goal)
	t:Play()
	return t
end

return Ui
