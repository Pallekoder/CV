--!strict
-- Shared bits for Hud and Menus: scaled full-screen roots, text, bars, scroll areas and setting toggles.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Ui = require(script.Parent:WaitForChild("Ui")) :: any

local Kit = {}
Kit.Config = require(Shared:WaitForChild("Config")) :: any
Kit.Core = require(Shared:WaitForChild("Core")) :: any
Kit.Format = require(Shared:WaitForChild("Format")) :: any
local Config, Format = Kit.Config, Kit.Format

Kit.CREAM = Color3.fromRGB(255, 246, 222)
Kit.INK = Color3.fromRGB(12, 14, 28)
Kit.SOFT = Color3.fromRGB(184, 196, 232)
Kit.DEEP = Color3.fromRGB(20, 26, 50)
Kit.PURPLE = Color3.fromRGB(150, 90, 230)
Kit.LEFT = { TextXAlignment = Enum.TextXAlignment.Left }

-- The room where each currency is made; its region is where that currency's bar belongs.
Kit.CURRENCY_ROOM = { fuel = "fuel", gems = "gems", bubbles = "den", fish = "fishing", pearls = "pearls", magma = "forge", sugar = "factory", echoes = "echo" }

local STAT_ICON = {
	luck = "🍀", crates = "📦", rankLuck = "🎲", rankSpeed = "⏩", damage = "💥", gemGrow = "🌱", fishSpeed = "🎣", fishLuck = "🎏",
	salvageSpeed = "🏗️", walk = "👟", shiny = "✨", range = "🧲", hearts = "❤️", slots = "🎖️", cashSpeed = "⚡",
}
local STAT_NAME = { cashSpeed = "Cash Speed", hearts = "Hearts", slots = "Crew Slots" }

function Kit.statIcon(stat: string): string
	local c = Config.Currencies[stat]
	return if c then c.icon else STAT_ICON[stat] or "⭐"
end
function Kit.statName(stat: string): string
	local c = Config.Currencies[stat]
	return if c then c.name else STAT_NAME[stat] or Config.StatLabel[stat] or stat
end
-- "x1.00K" -> "x1K"
local function trim(t: string): string
	return (string.gsub(t, "%.0+(%a)", "%1"))
end
function Kit.mult(n: number): string
	return trim(Format.mult(n))
end
-- "x9 💵  x1.6 🛢️", cash first, then alphabetical.
function Kit.statLine(stats: { [string]: number }): string
	local keys = {}
	for k in stats do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		return if a == "cash" or b == "cash" then a == "cash" and b ~= "cash" else a < b
	end)
	for i, k in keys do
		keys[i] = `{Kit.mult(stats[k])} {Kit.statIcon(k)}`
	end
	return table.concat(keys, "  ")
end
function Kit.money(cur: string, n: number): string
	return `{Format.num(n)} {Config.Currencies[cur].icon}`
end
-- 0.30000000000000004 -> "0.3"
function Kit.short(n: number): string
	return (string.gsub(string.format("%.2f", n), "%.?0+$", ""))
end
function Kit.odds(n: number): string
	return if n <= 1 then "Common" else `1 in {trim(Format.num(n))}`
end

-- Write a property only when it changes.
function Kit.put(i: any, prop: string, v: any)
	if i[prop] ~= v then
		i[prop] = v
	end
end

-- Label at an offset position that shrinks to fit but never grows past `size`.
function Kit.text(parent: Instance, text: string, size: number, x: number, y: number, w: number, h: number, props: { [string]: any }?): any
	local l = Ui.label(text, { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h) })
	Ui.make("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = 6, Parent = l })
	for k, v in props or {} do
		l[k] = v
	end
	l.Parent = parent
	return l
end

function Kit.box(parent: Instance, color: Color3, x: number, y: number, w: number, h: number, corner: number?, stroke: number?, class: string?): any
	local f = Ui.make(class or "Frame", { BackgroundColor3 = color, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h) })
	if corner then
		Ui.corner(corner).Parent = f
	end
	if stroke then
		Ui.stroke(stroke).Parent = f
	end
	f.Parent = parent
	return f
end

-- The player's face, laid over whatever the parent shows until it loads (or if it never does).
function Kit.headshot(parent: Instance, corner: number)
	task.spawn(function()
		local ok, image = pcall(function()
			return Players:GetUserThumbnailAsync(Players.LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
		end)
		if ok and image and parent.Parent then
			Ui.make("ImageLabel", { Image = image, BackgroundColor3 = Kit.CREAM, Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = parent }, { Ui.corner(corner) })
		end
	end)
end

-- Progress bar; returns the frame and set(fraction, text).
function Kit.bar(parent: Instance, color: Color3, x: number, y: number, w: number, h: number): (any, (number, string?) -> ())
	local back = Kit.box(parent, Kit.DEEP, x, y, w, h, math.floor(h / 2), 2)
	local fill = Kit.box(back, color, 0, 0, 0, 0, math.floor(h / 2))
	local label = Kit.text(back, "", math.floor(h * 0.85), 4, 0, w - 8, h)
	return back, function(f: number, text: string?)
		f = if f == f then math.clamp(f, 0, 1) else 0
		Kit.put(fill, "Size", UDim2.fromScale(math.floor(f * 200 + 0.5) / 200, 1))
		Kit.put(label, "Text", text or "")
	end
end

-- Vertical scroll area with an explicit canvas height.
function Kit.scroll(parent: Instance, x: number, y: number, w: number, h: number, canvas: number): any
	return Ui.make("ScrollingFrame", {
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), CanvasSize = UDim2.fromOffset(0, canvas), Selectable = false,
		BackgroundTransparency = 1, ScrollBarThickness = 9, ScrollBarImageColor3 = Ui.GOLD, ScrollingDirection = Enum.ScrollingDirection.Y, Parent = parent,
	})
end

function Kit.screen(name: string, order: number): any
	return Ui.make("ScreenGui", {
		Name = name, ResetOnSpawn = false, DisplayOrder = order, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets, Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
end

-- Full-screen frame in design units. fn(width, height, scale) runs once laid out and on every resize.
function Kit.root(gui: any, fn: (number, number, number) -> ()): any
	local root = Ui.make("Frame", { Name = "Root", BackgroundTransparency = 1 })
	local scale = Ui.make("UIScale", { Parent = root })
	root.Parent = gui
	local function fit()
		local px = gui.AbsoluteSize
		if px.X < 50 or px.Y < 50 then
			return
		end
		local s = math.clamp(math.min(px.Y / (if px.Y < 500 then 610 else 720), px.X / 900), 0.5, 2.5)
		scale.Scale = s
		root.Size = UDim2.fromOffset(px.X / s, px.Y / s)
		fn(px.X / s, px.Y / s, s)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	task.defer(fit)
	return root
end

-- Settings answer at once here; the server's copy takes over a moment later.
local waiting: { [string]: { v: boolean, till: number } } = {}
function Kit.setting(Ctx: any, key: string): boolean
	local w = waiting[key]
	if w and os.clock() < w.till then
		return w.v
	end
	return Ctx.state.set[key] == true
end
function Kit.flip(Ctx: any, key: string)
	local v = not Kit.setting(Ctx, key)
	waiting[key] = { v = v, till = os.clock() + 1.5 }
	Ctx.act("set", key, v)
end
function Kit.canAuto(s: any): boolean
	return Kit.Core.canAuto(s)
end
function Kit.canRoll(s: any): boolean
	return s.maxPiece >= Config.RoomById.ranks1.piece
end

-- Gifts ready now, and seconds until the next one.
function Kit.giftsReady(Ctx: any): (number, number?)
	local ready, next = 0, nil :: number?
	for i, g in Config.Gifts do
		if not Ctx.state.gifts[tostring(i)] then
			local left = g.at - Ctx.state.session
			if left <= 0 then
				ready += 1
			elseif not next or left < next then
				next = left
			end
		end
	end
	return ready, next
end
function Kit.mileReady(Ctx: any, m: any): boolean
	return not Ctx.state.miles[m.id] and Kit.Core.mileValue(Ctx.state, m.stat) >= m.goal
end
function Kit.milesReady(Ctx: any): number
	local n = 0
	for _, m in Config.Miles do
		if Kit.mileReady(Ctx, m) then
			n += 1
		end
	end
	return n
end
function Kit.giftText(g: any): (string, string)
	if g.potion then
		local p = Config.Potions[g.potion]
		return p.icon, p.name
	end
	return Config.Currencies.stars.icon, `{g.stars} {Config.Currencies.stars.name}`
end

return Kit
