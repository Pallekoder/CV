--!strict
-- Drawing helpers for wall boards. A board is a fixed pixel canvas, so everything here is placed in pixels.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Format = require(Shared:WaitForChild("Format")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any

local Kit = {}
Kit.HEADER = 84
Kit.WHITE = Color3.new(1, 1, 1)
Kit.DIM = Color3.fromRGB(165, 175, 210)
Kit.ROW = Color3.fromRGB(52, 63, 114)
Kit.DARK = Color3.fromRGB(20, 25, 48)
Kit.SHORT = Color3.fromRGB(255, 160, 150) -- price you cannot pay yet

-- Write a property only when it differs: refreshes run several times a second and most of them change nothing.
function Kit.put(i: any, prop: string, value: any)
	if i[prop] ~= value then
		i[prop] = value
	end
end

export type Opts = { align: string?, color: Color3?, max: number?, wrap: boolean?, z: number? }

function Kit.text(parent: Instance, text: string, x: number, y: number, w: number, h: number, o: Opts?): TextLabel
	local opts: Opts = o or {}
	local l = Ui.label(text, {
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), TextColor3 = opts.color or Kit.WHITE,
		TextXAlignment = if opts.align == "left" then Enum.TextXAlignment.Left elseif opts.align == "right" then Enum.TextXAlignment.Right else Enum.TextXAlignment.Center,
		ZIndex = opts.z or 1, TextWrapped = opts.wrap == true,
	})
	Ui.make("UITextSizeConstraint", { MaxTextSize = math.clamp(math.floor(opts.max or 40), 8, 100), MinTextSize = 6, Parent = l })
	l.Parent = parent
	return l
end

function Kit.box(parent: Instance, x: number, y: number, w: number, h: number, color: Color3, radius: number?, stroke: number?, strokeColor: Color3?): Frame
	local f = Ui.make("Frame", { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), BackgroundColor3 = color }, { Ui.corner(radius or 12) })
	if stroke then
		Ui.stroke(stroke, strokeColor).Parent = f
	end
	f.Parent = parent
	return f
end

function Kit.button(parent: Instance, text: string, x: number, y: number, w: number, h: number, color: Color3, onClick: () -> (), max: number?): any
	local b = Ui.button(text, color, onClick, { Size = UDim2.fromOffset(w, h), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(x + w / 2, y + h / 2) })
	Ui.make("UITextSizeConstraint", { MaxTextSize = max or 44, MinTextSize = 6, Parent = b.Label })
	b.Parent = parent
	return b
end

function Kit.setButton(b: any, text: string, on: boolean, color: Color3?)
	Kit.put(b.Label, "Text", text)
	Kit.put(b, "BackgroundColor3", if on then color or Ui.GREEN else Ui.GREY)
	Kit.put(b, "AutoButtonColor", on)
end

-- Horizontal progress bar; returns a setter taking 0..1, and the back frame.
function Kit.bar(parent: Instance, x: number, y: number, w: number, h: number, color: Color3): ((number, Color3?) -> (), Frame)
	local back = Kit.box(parent, x, y, w, h, Kit.DARK, math.floor(h / 2))
	local fill = Kit.box(back, 0, 0, w, h, color, math.floor(h / 2))
	return function(f: number, c: Color3?)
		f = if f ~= f then 0 else math.clamp(f, 0, 1)
		-- never narrower than its own rounding, or it looks broken
		Kit.put(fill, "Size", UDim2.fromOffset(if f <= 0 then 0 else math.floor(math.max(math.min(h, w), w * f) + 0.5), math.floor(h + 0.5)))
		Kit.put(fill, "Visible", f > 0)
		if c then
			Kit.put(fill, "BackgroundColor3", c)
		end
	end, back
end

-- "1.00K" -> "1K", "1.50M" -> "1.5M": for fixed figures such as odds and requirements, where trailing zeros are noise.
function Kit.neat(s: string): string
	s = string.gsub(s, "(%.%d-)0+(%a)", "%1%2")
	return (string.gsub(s, "%.(%a)", "%1"))
end

function Kit.icon(cur: string): string
	local c = Config.Currencies[cur]
	return if c then c.icon elseif cur == "luck" then "🍀" else "✨"
end

function Kit.money(cur: string, n: number): string
	return Kit.icon(cur) .. " " .. Format.num(n)
end

function Kit.color(cur: string): Color3
	local c = Config.Currencies[cur]
	return if c then Ui.rgb(c.color) elseif cur == "luck" then Color3.fromRGB(120, 230, 110) else Ui.GOLD
end

local EXTRA: { [string]: string } = { -- stats that never appear on a chart tile
	cashSpeed = "Cash Speed", fuelCount = "Barrels", gemPlots = "Plots", hearts = "Hearts", magmaCap = "Gauge Size", echoCount = "Echoes", slots = "Crew Slots",
}
function Kit.stat(stat: string): string
	local c = Config.Currencies[stat]
	return if c then c.name else Config.StatLabel[stat] or EXTRA[stat] or stat
end

function Kit.mult(n: number): string
	-- two decimals stop mattering above 10, and long numbers shrink the text
	n = if n >= 1000 then n elseif n >= 100 then math.floor(n + 0.5) elseif n >= 10 then math.floor(n * 10 + 0.5) / 10 else n
	return Kit.neat(Format.mult(n))
end

-- "x1.5" for multipliers, "+4" for flat bonuses.
function Kit.effect(kind: string, v: number): string
	return if kind == "flat" then "+" .. Format.num(v) else Kit.mult(v)
end

function Kit.escape(s: string): string
	return (string.gsub(string.gsub(string.gsub(s, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

-- Background, coloured frame and title strip, with a balance chip per currency. `right` = pixels to leave free
-- at the strip's right end. Returns a refresh function for the chips.
function Kit.shell(b: any, title: string, curs: { string }?, right: number?): () -> ()
	local W, H = b.W, b.H
	local accent = b.accent
	local bg = Kit.box(b.gui, 0, 0, W, H, Ui.PANEL, 26)
	Ui.make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Kit.WHITE, Color3.fromRGB(150, 150, 185)), Parent = bg })
	local edge = Kit.box(b.gui, 5, 5, W - 10, H - 10, Ui.PANEL, 22, 8, accent)
	edge.BackgroundTransparency = 1
	local n = if curs then #curs else 0
	local chipW = math.min(190, W * 0.5 / math.max(1, n))
	local head = Kit.box(b.gui, 18, 16, W - 36, Kit.HEADER - 22, Ui.NAVY, 16)
	Kit.text(head, title, 18, 7, W - 66 - n * (chipW + 8) - (right or 0), Kit.HEADER - 36, { align = "left", color = accent:Lerp(Kit.WHITE, 0.45), max = 46 })
	local chips = {}
	for i, cur in curs or {} do
		local chip = Kit.box(head, W - 36 - (n - i + 1) * (chipW + 8), 8, chipW, Kit.HEADER - 38, Kit.DARK, 14, 2, Kit.color(cur))
		chips[cur] = Kit.text(chip, "", 8, 5, chipW - 16, Kit.HEADER - 48, { max = 32 })
	end
	return function()
		for cur, l in chips do
			Kit.put(l, "Text", Kit.money(cur, b.Ctx.state.cur[cur] or 0))
		end
	end
end

return Kit
