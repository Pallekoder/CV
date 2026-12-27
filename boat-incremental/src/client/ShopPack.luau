--!strict
-- Opening Abyss Packs: up to eight reels side by side, then the best find. The server has already rolled; this only shows it.
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local ShopKit = require(script.Parent:WaitForChild("ShopKit")) :: any
local text, box = Kit.text, Kit.box
local Crew = ShopKit.Data.Crew

local Pack = {}
local REELS, STRIP = 8, 13 -- reels at once; cards on each strip
local MID = Vector2.new(0.5, 0.5)
local WHITE = Color3.new(1, 1, 1)
local byId: { [string]: any } = {}
local order: { [string]: number } = {}
for i, c in Crew do
	byId[c.id], order[c.id] = c, i
end

-- Cards that only pass by follow the real odds too, so the reel never makes a rare one look common.
local function passing(): any
	local at = math.random() * 100
	for _, c in Crew do
		at -= c.pct
		if at < 0 then
			return c
		end
	end
	return Crew[1]
end

-- size(): width and height of the root in design units
function Pack.start(Ctx: any, root: any, size: () -> (number, number)): { busy: () -> boolean }
	local queue: { any } = {}
	local live: any = nil -- the open screen
	local skip = false

	local function face(parent: Instance, c: any, y: number, w: number, h: number)
		local color = Ui.TIERS[c.tier]
		local f = box(parent, color:Lerp(Kit.INK, 0.7), 4, y, w - 8, h - 8, 12, 3)
		f.UIStroke.Color = color
		text(f, c.icon, math.floor(h * 0.42), 6, 6, w - 20, h * 0.42)
		text(f, c.name, 17, 4, h * 0.46, w - 16, h * 0.3, { TextColor3 = color:Lerp(WHITE, 0.35) })
		text(f, `{Kit.short(c.pct)}%`, 17, 4, h * 0.73, w - 16, h * 0.16)
	end
	local function wait(sec: number, dim: any)
		local t = 0
		while t < sec and not skip and dim.Parent do
			t += task.wait()
		end
	end
	local function close(dim: any)
		if live == dim then
			live = nil
		end
		dim:Destroy()
	end

	local function show(d: any)
		local W, H = size()
		skip = false
		local dim = Ui.make("TextButton", { Name = "PackOpening", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(24, 8, 52), BackgroundTransparency = 1, AutoButtonColor = false, Selectable = false, ZIndex = 5, Parent = root })
		live = dim
		dim.Activated:Connect(function()
			skip = true
		end)
		Ui.tween(dim, 0.25, { BackgroundTransparency = 0.04 })
		-- slow rings, like looking down into deep water
		for i = 1, 4 do
			local ring = box(dim, Color3.fromRGB(110, 60, 210), 0, 0, i * 230, i * 230, i * 115)
			ring.AnchorPoint, ring.Position, ring.BackgroundTransparency = MID, UDim2.fromScale(0.5, 0.5), 0.86
			Ui.tween(ring, 8, { Size = UDim2.fromOffset(i * 280, i * 280) }, Enum.EasingStyle.Linear)
		end
		text(dim, ShopKit.Data.PACK_NAME, 44, W / 2 - 220, 26, 440, 52)
		text(dim, "Tap to skip", 20, W / 2 - 150, H - 40, 300, 26, { TextColor3 = Kit.SOFT })
		for from = 1, #d.got, REELS do
			local n = math.min(REELS, #d.got - from + 1)
			local w = math.min(150, (W - 40) / n)
			local h = math.min(118, w * 1.05)
			local tall = math.min(h * 3, H - 160)
			local group = Ui.make("Frame", { AnchorPoint = MID, Position = UDim2.fromScale(0.5, 0.52), Size = UDim2.fromOffset(w * n, tall), BackgroundTransparency = 1, Parent = dim })
			local strips = {}
			for i = 1, n do
				local window = box(group, Color3.fromRGB(14, 6, 32), (i - 1) * w + 3, 0, w - 6, tall, 14, 3)
				window.UIStroke.Color = Color3.fromRGB(120, 74, 220)
				window.ClipsDescendants = true
				local strip = Ui.make("Frame", { Size = UDim2.fromOffset(w - 6, h * STRIP), BackgroundTransparency = 1, Parent = window })
				for k = 1, STRIP do
					face(strip, if k == STRIP - 1 then byId[d.got[from + i - 1]] else passing(), (k - 1) * h, w - 6, h)
				end
				strip.Position = UDim2.fromOffset(0, tall / 2 - h * 1.5)
				strips[i] = Ui.tween(strip, 1.5 + i * 0.22, { Position = UDim2.fromOffset(0, tall / 2 - h * (STRIP - 1.5)) }, Enum.EasingStyle.Quart)
				box(window, Ui.GOLD, 0, tall / 2 - h / 2 - 2, w - 6, 3).ZIndex = 3
				box(window, Ui.GOLD, 0, tall / 2 + h / 2 - 5, w - 6, 3).ZIndex = 3
			end
			wait(1.5 + n * 0.22 + 0.9, dim)
			if not dim.Parent then
				return
			end
			group:Destroy()
		end

		-- the best find
		local best = d.got[1]
		local count: { [string]: number } = {}
		for _, id in d.got do
			best = if order[id] > order[best] then id else best
			count[id] = (count[id] or 0) + 1
		end
		local c = byId[best]
		local color = Ui.TIERS[c.tier]
		dim:ClearAllChildren()
		local glow = box(dim, color, 0, 0, 560, 560, 280)
		glow.AnchorPoint, glow.Position, glow.BackgroundTransparency = MID, UDim2.fromScale(0.5, 0.42), 0.82
		Ui.tween(glow, 6, { Size = UDim2.fromOffset(680, 680) }, Enum.EasingStyle.Linear)
		local card = Ui.make("Frame", { AnchorPoint = MID, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(620, 460), BackgroundTransparency = 1, Parent = dim })
		local scale = Ui.make("UIScale", { Scale = 0.2, Parent = card })
		Ui.tween(scale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
		local ring = box(card, color, 230, 0, 160, 160, 80, 6)
		local glass = box(ring, Ui.NAVY, 14, 14, 132, 132, 66, 4)
		text(glass, c.icon, 88, 14, 14, 104, 104)
		if d.fresh[best] then
			local tag = box(card, Ui.RED, 366, 6, 84, 36, 12, 3)
			tag.Rotation = 10
			text(tag, "NEW", 25, 4, 3, 76, 30)
		end
		text(card, `[{c.name}]`, 46, 0, 170, 620, 54, { TextColor3 = color:Lerp(WHITE, 0.2) })
		text(card, `{Kit.short(c.pct)}% chance`, 25, 0, 224, 620, 30)
		text(card, Kit.statLine(c.stats), 27, 0, 254, 620, 34, { TextColor3 = Kit.CREAM })
		if #d.got > 1 then
			local all = {}
			for i = #Crew, 1, -1 do
				if count[Crew[i].id] then
					table.insert(all, `{Crew[i].icon} x{count[Crew[i].id]}`)
				end
			end
			text(card, table.concat(all, "     "), 28, 0, 294, 620, 38)
		end
		if d.stars > 0 then
			text(card, `Copies paid you {d.stars} {ShopKit.STAR}`, 22, 0, 336, 620, 30, { TextColor3 = Ui.GOLD })
		end
		Ui.button("Nice!", Ui.GREEN, function()
			close(dim)
		end, { Name = "PackDone", Position = UDim2.fromOffset(200, 384), Size = UDim2.fromOffset(220, 58), Parent = card })
		while dim.Parent do -- until the button, or a fight
			task.wait(0.1)
		end
	end

	Ctx.on("ev:pack", function(d: any)
		table.insert(queue, d)
		if live or #queue > 1 then
			return
		end
		while #queue > 0 do
			while Ctx.lite.fight do
				task.wait(0.5)
			end
			show(queue[1])
			table.remove(queue, 1)
		end
	end)
	Ctx.on("lite", function(data: any)
		if data.fight and live then
			close(live) -- the crew are already in the Inventory
		end
	end)
	return {
		busy = function(): boolean
			return live ~= nil
		end,
	}
end

return Pack
