--!strict
-- Auto-roll strip: a Stop button and a sideways reel of crew cards that lands on the crew member actually rolled.
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local Config, Core = Kit.Config, Kit.Core
local Reel = {}
Reel.W, Reel.H = 420, 72
local STEP, CARD = 106, 100 -- card spacing and width
local WINDOW = 302
local COUNT, LAND = 9, 8 -- pooled cards, and which one the result goes on

local function filler(poolId: string): any
	local ranks = Config.Pools[poolId].ranks
	for i = #ranks, 2, -1 do -- odds halved in log terms, so rarer cards tease past now and then
		if math.random() < 1 / math.sqrt(ranks[i].odds) then
			return ranks[i]
		end
	end
	return ranks[1]
end

function Reel.start(Ctx: any, parent: any): any
	local strip = Kit.box(parent, Kit.DEEP, 0, 0, Reel.W, Reel.H, 16, 3)
	strip.Name, strip.BackgroundTransparency, strip.Visible = "Reel", 0.1, false
	local stop = Ui.button("Stop", Ui.GOLD, function()
		if Kit.setting(Ctx, "autoRoll") then
			Kit.flip(Ctx, "autoRoll")
		end
		strip.Visible = false
	end, { Name = "Stop", Position = UDim2.fromOffset(9, 12), Size = UDim2.fromOffset(92, 48), Parent = strip })
	stop.Label.Size, stop.Label.Position = UDim2.new(1, -16, 0, 28), UDim2.fromOffset(8, 10)
	local window = Kit.box(strip, Color3.fromRGB(12, 16, 34), 110, 5, WINDOW, 62, 10)
	window.ClipsDescendants = true
	local row = Ui.make("Frame", { Size = UDim2.fromOffset(COUNT * STEP, 62), BackgroundTransparency = 1, Parent = window })
	local cards: { any } = {}
	for i = 1, COUNT do
		local f = Kit.box(row, Ui.NAVY, (i - 1) * STEP + 3, 4, CARD, 54, 8, 3)
		cards[i] = { f = f, name = Kit.text(f, "", 16, 3, 2, CARD - 6, 33), odds = Kit.text(f, "", 15, 3, 35, CARD - 6, 17), rank = nil }
	end
	local pointer = Kit.box(window, Ui.GOLD, WINDOW / 2 - 2, 0, 4, 62)
	pointer.BackgroundTransparency, pointer.ZIndex = 0.35, 3
	for _, y in { 0, 62 } do -- small diamonds at both ends of the pointer
		local d = Kit.box(window, Ui.GOLD, WINDOW / 2, y, 14, 14, nil, 2)
		d.AnchorPoint, d.Rotation, d.ZIndex = Vector2.new(0.5, 0.5), 45, 4
	end
	local idle = Kit.text(window, "Crew rolls run in a crew room", 20, 10, 8, WINDOW - 20, 46, { ZIndex = 5, TextColor3 = Kit.CREAM })

	local function set(i: number, r: any)
		local c = cards[i]
		c.rank = r
		local color = Ui.TIERS[r.tier]
		c.f.BackgroundColor3 = color:Lerp(Kit.INK, 0.68)
		c.f.UIStroke.Color = color
		c.name.Text = `[{r.name}]`
		c.name.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.45)
		c.odds.Text = Kit.odds(r.odds)
	end
	local function at(i: number): UDim2 -- row position that puts card i under the pointer
		return UDim2.fromOffset(WINDOW / 2 - ((i - 1) * STEP + 3 + CARD / 2), 0)
	end
	local pool: string? = nil
	local function currentPool(): string?
		local room = Ctx.where().room
		local r = room and Config.RoomById[room]
		if r and r.pool and Core.roomOpen(Ctx.state, room) then
			return r.pool
		end
		return if Core.canRollAway(Ctx.state) then Core.awayPool(Ctx.state) else nil
	end
	local function fill(id: string)
		pool = id
		for i = 1, COUNT do
			set(i, filler(id))
		end
		row.Position = at(LAND)
	end
	fill("harbor")
	local function spin(): number
		return math.min(1, Core.rankTime(Ctx.state, Ctx.rt) * 0.75)
	end
	local moving: any = nil
	Ctx.on("ev:rank", function(d)
		if not strip.Visible then
			return
		end
		pool = d.pool
		if moving then
			moving:Cancel()
		end
		-- the three cards now in view move to the front, so the reel looks endless
		for i = 1, 3 do
			set(i, cards[LAND - 2 + i].rank)
		end
		for i = 4, COUNT do
			set(i, if i == LAND then Config.RankById[d.id] else filler(d.pool))
		end
		row.Position = at(2)
		moving = Ui.tween(row, spin(), { Position = at(LAND) }, Enum.EasingStyle.Quart)
	end)

	return {
		frame = strip,
		spin = function(): number
			return if strip.Visible then spin() else 0
		end,
		step = function(): boolean -- true while showing
			local on = Kit.canRoll(Ctx.state) and Kit.setting(Ctx, "autoRoll") and Ctx.lite.fight == nil
			Kit.put(strip, "Visible", on)
			if on then
				local now = currentPool()
				if now and now ~= pool then
					fill(now)
				end
				Kit.put(idle, "Visible", now == nil)
				Kit.put(row, "Visible", now ~= nil)
			end
			return on
		end,
	}
end

return Reel
