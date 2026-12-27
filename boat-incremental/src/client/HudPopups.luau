--!strict
-- Everything that pops up over the game: banners, toasts, pickup floaters, crew reveals, the say feed and the ending.
-- Every channel has a hard cap, so auto-buying hundreds of passages can't flood the screen.
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local Art = require(script.Parent:WaitForChild("MenuArt")) :: any
local Config, Core, Format = Kit.Config, Kit.Core, Kit.Format

local Popups = {}
local BACK = Enum.EasingStyle.Back
local MID = Vector2.new(0.5, 0.5)
local FADE_ENDS = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.22, 0.08), NumberSequenceKeypoint.new(0.78, 0.08), NumberSequenceKeypoint.new(1, 1) })
local RAY = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.35), NumberSequenceKeypoint.new(1, 1) })

-- barAt(currency) -> where its bar's left edge is, or nil when hidden; spin() -> seconds the crew reel takes to land
function Popups.start(Ctx: any, root: any, barAt: (string) -> UDim2?, spin: () -> number): any
	local function layer(name: string, z: number): any
		return Ui.make("Frame", { Name = name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = z, Parent = root })
	end
	local toasts, floats, banners, feed, big = layer("Toasts", 5), layer("Floaters", 6), layer("Banners", 8), layer("Feed", 4), layer("Reveal", 20)

	local function rays(parent: any, color: Color3): any
		local hub = Ui.make("Frame", { AnchorPoint = MID, Position = UDim2.fromScale(0.5, 0.48), Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1, Parent = parent })
		for i = 1, 9 do
			local r = Ui.make("Frame", { AnchorPoint = MID, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(1100, 40), Rotation = i * 20, BackgroundColor3 = color, Parent = hub })
			Ui.make("UIGradient", { Transparency = RAY, Parent = r })
		end
		return hub
	end

	-- ---------------------------------------------------------------- banners: one at a time, one waiting per kind
	local queue: { any } = {}
	local showing = false
	local function banner(kind: string, title: string, sub: string, color: Color3, icon: string, huge: boolean?)
		for i, q in queue do
			if q.kind == kind then
				table.remove(queue, i)
				break
			end
		end
		table.insert(queue, { title = title, sub = sub, color = color, icon = icon, kind = kind, huge = huge })
		if #queue > 4 then
			for i, q in queue do -- drop the oldest ordinary one
				if not q.huge then
					table.remove(queue, i)
					break
				end
			end
		end
		if showing then
			return
		end
		showing = true
		while #queue > 0 do
			local q = table.remove(queue, 1)
			local f = Ui.make("Frame", { AnchorPoint = MID, Position = UDim2.new(0.5, 0, 0.32, 40), Size = UDim2.fromOffset(660, 128), BackgroundTransparency = 1, Parent = banners })
			local scale = Ui.make("UIScale", { Scale = 0.3, Parent = f })
			local hub = q.huge and rays(f, q.color)
			if hub then
				Ui.tween(hub, 6, { Rotation = 90 }, Enum.EasingStyle.Linear)
			end
			local band = Kit.box(f, q.color:Lerp(Kit.INK, 0.25), 0, 40, 660, 84)
			Ui.make("UIGradient", { Transparency = FADE_ENDS, Parent = band })
			local disc = Kit.box(f, Kit.CREAM, 299, 0, 62, 62, 31, 4)
			disc.UIStroke.Color = q.color
			Kit.text(disc, q.icon, 40, 7, 7, 48, 48)
			Kit.text(f, q.title, 40, 70, 56, 520, 40)
			Kit.text(f, q.sub, 22, 70, 94, 520, 25, { TextColor3 = Kit.CREAM })
			Ui.tween(scale, 0.3, { Scale = if q.huge then 1.25 else 1 }, BACK)
			local t = 0
			while t < (if q.huge then 4 elseif #queue > 0 then 1.1 else 2.4) do
				t += task.wait(0.1)
			end
			Ui.tween(scale, 0.15, { Scale = 0.05 })
			task.wait(0.16)
			f:Destroy()
		end
		showing = false
	end

	-- ---------------------------------------------------------------- toasts: four pills, repeats refresh the same pill
	local live: { any } = {}
	local lastNew = 0
	local toastLift = 72
	local function layoutToasts()
		for i, t in live do
			Ui.tween(t.f, 0.15, { Position = UDim2.new(0.5, 0, 1, -toastLift - (#live - i) * 42) })
		end
	end
	local function toast(key: string, icon: string, text: string, color: Color3, always: boolean?)
		for _, t in live do
			if t.key == key then
				t.n += 1
				t.till = os.clock() + 1.8
				t.label.Text = `{text}  <font color="#FFE08A">x{t.n}</font>`
				return
			end
		end
		local now = os.clock()
		if now - lastNew < 0.2 and not always then
			return
		end
		lastNew = now
		local f = Kit.box(toasts, Ui.NAVY, 0, 0, 400, 36, 18, 3)
		f.AnchorPoint, f.Position = Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, 12 - toastLift)
		f.UIStroke.Color = color
		local scale = Ui.make("UIScale", { Scale = 0.5, Parent = f })
		Kit.text(f, icon, 26, 10, 3, 34, 30)
		local label = Kit.text(f, text, 21, 50, 4, 336, 28, Kit.LEFT)
		Ui.tween(scale, 0.2, { Scale = 1 }, BACK)
		table.insert(live, { key = key, f = f, label = label, n = 1, till = now + 2.6 })
		if #live > 4 then
			table.remove(live, 1).f:Destroy()
		end
		layoutToasts()
	end

	-- ---------------------------------------------------------------- pickups: summed for a moment, then one floater per currency
	local pending: { [string]: { n: number, gold: boolean } } = {}
	local flushing = false
	local function pickup(d: any)
		local p = pending[d.cur] or { n = 0, gold = false }
		p.n += d.n
		p.gold = p.gold or d.gold == true
		pending[d.cur] = p
		if flushing then
			return
		end
		flushing = true
		task.wait(0.3)
		flushing = false
		local all = pending
		pending = {}
		for cur, v in all do
			local at = barAt(cur)
			if at then
				local l = Kit.text(floats, `+{Kit.money(cur, v.n)}`, if v.gold then 32 else 24, 0, 0, 180, 34, {
					AnchorPoint = Vector2.new(1, 0.5), Position = at, TextXAlignment = Enum.TextXAlignment.Right,
					TextColor3 = if v.gold then Ui.GOLD else Ui.rgb(Config.Currencies[cur].color):Lerp(Color3.new(1, 1, 1), 0.35),
				})
				local s = Ui.make("UIScale", { Scale = 0.6, Parent = l })
				Ui.tween(s, 0.2, { Scale = 1 }, BACK)
				Ui.tween(l, 0.8, { Position = at - UDim2.fromOffset(0, 26) })
				task.delay(0.8, function()
					l:Destroy()
				end)
			end
		end
	end

	-- ---------------------------------------------------------------- say feed: three lines
	local lines: { any } = {}
	local feedAt: UDim2, feedLeft = UDim2.fromOffset(12, 100), false
	local function placeFeed()
		for i, l in lines do
			l.Position = feedAt + UDim2.fromOffset(0, (i - 1) * 25)
			l.TextXAlignment = if feedLeft then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
		end
	end
	local function say(d: any)
		-- RichText off: the text contains player names
		local l = Kit.text(feed, tostring(d.text), 19, 0, 0, 520, 24, { RichText = false, TextColor3 = Ui.rgb(d.color) })
		table.insert(lines, l)
		if #lines > 3 then
			table.remove(lines, 1):Destroy()
		end
		placeFeed()
		task.wait(7)
		local at = table.find(lines, l)
		if at then
			table.remove(lines, at)
			l:Destroy()
			placeFeed()
		end
	end

	-- ---------------------------------------------------------------- crew reveal
	local revealing = false
	local nextRank: any = nil
	local function reveal(d: any)
		if revealing then -- keep only the rarest one waiting
			if not nextRank or Config.RankById[d.id].tier > Config.RankById[nextRank.id].tier then
				nextRank = d
			end
			return
		end
		revealing = true
		while d do
			local r = Config.RankById[d.id]
			local color = Ui.TIERS[r.tier]
			local full = d.new or r.tier >= 10 -- repeats get a short, light version
			local dim = Ui.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Kit.INK, BackgroundTransparency = 1, Parent = big })
			Ui.tween(dim, 0.25, { BackgroundTransparency = if full then 0.3 else 0.75 })
			if full then
				local fog = Ui.make("Frame", { AnchorPoint = MID, Position = UDim2.fromScale(0.5, 0.45), Size = UDim2.fromOffset(640, 60), BackgroundTransparency = 1, Parent = dim })
				Kit.text(fog, "Someone steps out of the fog...", 40, 0, 0, 640, 60, { TextColor3 = color })
				local s = Ui.make("UIScale", { Scale = 0.7, Parent = fog })
				Ui.tween(s, 1.1, { Scale = 1.15 })
				for i = 1, 11 do
					fog.Rotation = if i % 2 == 0 then i * 0.25 else -i * 0.25
					task.wait(0.1)
				end
				fog:Destroy()
			end
			local hub = rays(dim, color)
			Ui.tween(hub, 5, { Rotation = 90 }, Enum.EasingStyle.Linear)
			local card = Ui.make("Frame", { AnchorPoint = MID, Position = UDim2.fromScale(0.5, 0.48), Size = UDim2.fromOffset(460, 300), BackgroundTransparency = 1, Parent = dim })
			local s = Ui.make("UIScale", { Scale = 0.1, Parent = card })
			local hole = Kit.box(card, color, 155, 0, 150, 150, 75, 6)
			local glass = Kit.box(hole, Ui.NAVY, 14, 14, 122, 122, 61, 4)
			Kit.text(glass, Art.crew(r.id), 80, 14, 14, 94, 94)
			if d.new then
				local tag = Kit.box(card, Ui.RED, 280, 4, 80, 34, 12, 3)
				tag.Rotation = 12
				Kit.text(tag, "NEW", 24, 4, 3, 72, 28)
			end
			Kit.text(card, r.name, 52, 0, 158, 460, 56, { TextColor3 = color })
			Kit.text(card, Kit.odds(r.odds), 28, 0, 214, 460, 32)
			Kit.text(card, Kit.statLine(r.stats), 26, 0, 248, 460, 32, { TextColor3 = Kit.CREAM })
			Ui.tween(s, 0.4, { Scale = 1 }, BACK)
			task.wait(if full then 2.8 else 1.4)
			Ui.tween(s, 0.15, { Scale = 0.05 })
			Ui.tween(dim, 0.2, { BackgroundTransparency = 1 })
			hub:Destroy()
			task.wait(0.2)
			dim:Destroy()
			d, nextRank = nextRank, nil
		end
		revealing = false
	end

	-- ---------------------------------------------------------------- the ending
	local function ending()
		local s, st = Ctx.state, Ctx.state.stats
		local dim = Ui.make("TextButton", { Name = "Ending", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(10, 40, 48), BackgroundTransparency = 1, AutoButtonColor = false, Selectable = false, ZIndex = 5, Parent = big })
		Ui.tween(dim, 0.8, { BackgroundTransparency = 0.1 })
		Ui.tween(rays(dim, Ui.GOLD), 120, { Rotation = 720 }, Enum.EasingStyle.Linear)
		local card = Ui.make("Frame", { AnchorPoint = MID, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(700, 480), BackgroundTransparency = 1, Parent = dim })
		local scale = Ui.make("UIScale", { Scale = 0.2, Parent = card })
		Ui.tween(scale, 0.6, { Scale = 1 }, BACK)
		Kit.text(card, "🏆", 70, 300, 0, 100, 74)
		Kit.text(card, "THE EDGE OF THE SEA", 58, 0, 74, 700, 64, { TextColor3 = Ui.GOLD })
		Kit.text(card, `You sailed all {Config.TOTAL} passages, Captain {Ctx.player.DisplayName}. There is no more map to draw!`, 22, 40, 138, 620, 52, { RichText = false })
		local rows = {
			{ "⏱️", "Time at sea", Format.time(st.time or 0) }, { "⛵", "Voyages", Format.num(s.voyage) },
			{ "💵", "Cash earned", Format.num(st.cash or 0) }, { "💀", "Guardians beaten", Format.num(st.bossWins or 0) },
			{ "🎲", "Crew rolled", Format.num(st.rankRolls or 0) }, { "📦", "Crates hauled", Format.num(st.crates or 0) },
			{ "🎣", "Fish caught", Format.num(st.catches or 0) }, { "✨", "Shiny finds", Format.num(st.shinies or 0) },
		}
		for i, r in rows do
			local box = Kit.box(card, Ui.NAVY, (i - 1) % 2 * 342 + 15, math.floor((i - 1) / 2) * 51 + 200, 328, 42, 14, 3)
			Kit.text(box, r[1], 26, 8, 5, 34, 32)
			Kit.text(box, r[2], 20, 48, 6, 150, 30, { TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Kit.SOFT })
			Kit.text(box, r[3], 23, 200, 6, 116, 30, { TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Ui.GOLD })
		end
		Ui.button("Keep sailing!", Ui.GREEN, function()
			dim:Destroy()
		end, { Position = UDim2.fromOffset(230, 416), Size = UDim2.fromOffset(240, 56), Parent = card })
	end

	-- ---------------------------------------------------------------- events
	local function on(kind: string, fn: (any) -> ())
		Ctx.on("ev:" .. kind, fn)
	end
	on("pieces", function(n)
		banner("pieces", `{n} PASSAGES!`, "Your route keeps growing", Ui.BLUE, "🛟")
	end)
	on("room", function(id)
		local r = Config.RoomById[id]
		if r.kind == "boss" then
			banner("room", r.name, "A guardian blocks the way ahead", Ui.RED, Art.room(r))
		else
			banner("room", r.name, "New stop open. Head inside!", Ui.rgb(Config.Regions[r.region].rock), Art.room(r))
		end
	end)
	on("gateOpen", function(region)
		local next = Config.Regions[region + 1]
		if next then
			banner("gate", "SEA GATE OPEN!", `Welcome to {next.name}`, Ui.rgb(next.accent), "🌊", true)
		else
			banner("gate", "THE LAST GATE IS OPEN!", `Sail on to passage {Config.TOTAL}`, Ui.GOLD, "🌅", true)
		end
	end)
	on("rank", function(d)
		local r = Config.RankById[d.id]
		task.wait(spin()) -- let the reel land first
		if r.tier >= 7 then
			reveal(d)
		elseif d.new then
			toast("rank" .. d.id, Art.crew(d.id), `New crew: {r.name}  ({Kit.odds(r.odds)})`, Ui.TIERS[r.tier], true)
		end
	end)
	on("shiny", function(d)
		banner("shiny", `Shiny {Config.Zones[d.zone].items[d.item].name}!`, `{Kit.mult(Config.SHINY_CASH)} Cash forever`, Kit.PURPLE, "✨")
	end)
	on("find", function(d)
		local item = Config.Zones[d.zone].items[d.item]
		toast("find" .. item.id, Art.CARGO[d.zone][d.item], `Found {item.name}!  ({Kit.odds(item.odds)})`, Ui.TIERS[d.item], true)
	end)
	on("pickup", pickup)
	on("catch", function(d)
		local f = Config.Fish[d.fish]
		if d.fish >= 5 then
			toast("fish" .. d.fish, "🐟", `Caught a {f.name}!  ({Kit.odds(f.odds)})`, Ui.TIERS[d.fish + 2])
		end
	end)
	on("upgrade", function(id)
		local zoneId, key = string.match(id, "^zone:(%w+):(%w+)$")
		local name, room = "", nil
		if zoneId then
			for _, z in Config.ZoneUpgrades do
				name = if z.key == key then z.name else name
			end
			for _, r in Config.Rooms do
				room = if r.zone == zoneId then r.id else room
			end
		else
			name, room = Config.Upgrades[id].name, Core.upgradeRoom[id]
		end
		-- automation also buys from afar; only show boards the player is standing next to
		if Ctx.where().room == room then
			toast("up" .. id, "⬆️", `{name} upgraded`, Ui.GREEN)
		end
	end)
	on("node", function(id)
		local n = Config.NodeById[id]
		toast("node" .. id, "📐", `{n.name}  {if n.flat then "+" .. n.flat else Kit.mult(n.mult)}`, Ui.TEAL)
	end)
	on("poster", function(id)
		toast("poster" .. id, "🖼️", `{Config.PosterById[id].name} is yours`, Ui.GOLD, true)
	end)
	on("potion", function(kind)
		local p = Config.Potions[kind]
		toast("potion" .. kind, p.icon, `{p.name} for {Format.time(Config.POTION_TIME)}`, Kit.PURPLE, true)
	end)
	on("ware", function(id)
		local w = Config.WareById[id]
		if not w.potion then -- potions already announce themselves
			toast("ware" .. id, w.icon, w.name, Ui.GOLD, true)
		end
	end)
	on("pearls", function(n)
		toast("pearls", "🦪", `Traded for {Kit.money("pearls", n)}`, Ui.rgb(Config.Currencies.pearls.color), true)
	end)
	on("gift", function(i)
		local icon, text = Kit.giftText(Config.Gifts[i])
		banner("gift", "Gift opened!", `{icon} {text}`, Color3.fromRGB(255, 110, 160), "🎁")
	end)
	on("mile", function(id)
		for _, m in Config.Miles do
			if m.id == id then
				banner("mile", m.name, `Milestone reached   +{Kit.money("stars", m.stars)}`, Kit.PURPLE, "🏅")
			end
		end
	end)
	on("voyage", function(n)
		local next = Config.Regions[n + 1]
		banner("voyage", `VOYAGE {n}!  {Kit.mult(Config.Voyages[n].cash)} CASH`, `Beat {Config.RoomById["boss" .. n].name} again to {if next then "open " .. next.name else "reach the edge of the sea"}`, Ui.GOLD, "⛵", true)
	end)
	on("rite", function(n)
		banner("rite", `Echo Rite {n}`, `{Kit.mult(Config.Rite.cash)} Cash   {Kit.mult(Config.Rite.echoes)} Echoes`, Ui.rgb(Config.Currencies.echoes.color), "🕯️")
	end)
	on("finale", ending)
	Ctx.on("say", say)

	return {
		feed = function(at: UDim2, left: boolean)
			feedAt, feedLeft = at, left
			placeFeed()
		end,
		lift = function(y: number) -- height of the lowest toast above the bottom edge
			if y ~= toastLift then
				toastLift = y
				layoutToasts()
			end
		end,
		note = function(icon: string, text: string, color: Color3)
			toast("note", icon, text, color, true)
		end,
		step = function() -- a few times a second: retire old toasts
			local now, gone = os.clock(), false
			for i = #live, 1, -1 do
				if now > live[i].till then
					table.remove(live, i).f:Destroy()
					gone = true
				end
			end
			if gone then
				layoutToasts()
			end
		end,
	}
end

return Popups
