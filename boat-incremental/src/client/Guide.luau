--!strict
-- The tutorial. Every step is worked out from the real state, so it survives rejoining and never gets stuck:
-- it always shows the first thing that has not been done yet, and goes away once the second region is open.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Core = require(Shared:WaitForChild("Core")) :: any
local Layout = require(Shared:WaitForChild("Layout")) :: any
local Format = require(Shared:WaitForChild("Format")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any

local Guide = {}
local FAR = 26 -- passages; beyond this the map is quicker than walking

export type Step = { id: string, icon: string, text: string, room: string?, x: number?, z: number? }

-- Pure: the step for a state, or nil when the tutorial is over. `piece` is where the player stands.
function Guide.step(s: any, rt: any, piece: number): Step?
	local open = Core.roomOpen
	local function room(id: string, step: string, icon: string, text: string, x: number?, z: number?): Step
		local r = Config.RoomById[id]
		if math.abs(piece - r.piece) > FAR then
			return { id = "map", icon = "🗺️", text = `Open the Map (T) and tap {r.name}`, room = id }
		end
		return { id = step, icon = icon, text = text, room = id, x = x, z = z }
	end
	local function office(): boolean -- a cheap income upgrade is waiting
		local u = Config.Upgrades.moreCash
		local l = s.lv.moreCash or 0
		return open(s, "office") and l < u.max and Core.get(s, "cash") >= Core.upgradePrice(u, l)
	end
	if s.passed["1"] or s.voyage >= 2 then
		return nil
	end
	local final = Config.RoomById.boss1
	if s.voyage == 0 then
		if s.key then
			if Core.voyageBlock(s) == "cash" then
				return { id = "voyageCash", icon = "💵", text = `Save {Format.num(Core.voyagePrice(s))} cash for your New Voyage`, room = "boss1" }
			end
			return room("boss1", "voyage", "⛵", "Start your New Voyage at the board")
		elseif open(s, "office") and (s.lv.moreCash or 0) == 0 then
			return room("office", "office", "🏢", "Step into the Harbour Office and buy More Cash")
		elseif (s.lv.moreCash or 0) < 3 and office() then
			return room("office", "moreCash", "💵", "Buy more cash upgrades")
		elseif open(s, "sGrotto") and (s.stats.crates or 0) == 0 then
			return room("sGrotto", "salvage", "📦", "Stand in the salvage pit to dig up cargo")
		elseif open(s, "fuel") and Core.get(s, "fuel") == 0 and (s.lv.fuelValue or 0) + (s.lv.fuelCount or 0) + (s.lv.fuelCash or 0) == 0 then
			return room("fuel", "fuel", "🛢️", "Walk over the barrels to collect fuel")
		elseif open(s, "tree1") and not next(s.tree) then
			return room("tree1", "tree", "🧭", "Step on a glowing chart tile to buy it")
		elseif open(s, "ranks1") and (s.stats.rankRolls or 0) == 0 then
			return room("ranks1", "rank", "🎲", "Recruit a crew rank at the machine")
		end
	end
	if open(s, "boss1") then
		-- after a voyage the same guardian must fall once more; that opens the way on
		return room("boss1", "boss", "⚔️", if s.voyage == 0 then `Beat {final.name} to win the voyage key` else `Beat {final.name} again to open {Config.Regions[2].name}`)
	end
	if s.piece < 1 then
		return { id = "passage", icon = "🌊", text = "Walk to the end of the dock to open the next passage" }
	end
	local why, info = Core.passageBlock(s, rt)
	if why == "cost" or why == "rate" then
		if office() then
			return room("office", "moreCash", "💵", "Upgrade the Harbour Office to earn faster")
		elseif why == "rate" then
			return { id = "wait", icon = "📈", text = `Reach {Format.num(info)} cash per second to go on` }
		end
		return { id = "wait", icon = "💵", text = `Next passage costs {Config.Currencies[info.cur].icon} {Format.num(info.price)}. Keep earning` }
	end
	local goal = nil
	for _, r in Config.Rooms do
		if r.piece > s.piece then
			goal = r
			break
		end
	end
	return { id = "passage", icon = "🌊", text = if goal then `Keep opening passages: {goal.name} is in {goal.piece - s.piece}` else "Keep opening passages" }
end

-- Where the arrow points for a step.
function Guide.target(step: Step, s: any): Vector3
	if step.room then
		local cx, cz = Layout.roomCenter(step.room)
		return Vector3.new(cx + (step.x or 0), Layout.FLOOR, cz + (step.z or 0))
	end
	return Vector3.new(Layout.sway(s.piece), Layout.FLOOR, Layout.z(s.piece))
end

function Guide.start(Ctx: any)
	local gui = Ctx.player:WaitForChild("PlayerGui")
	local screen = Ui.make("ScreenGui", { Name = "Guide", ResetOnSpawn = false, DisplayOrder = 3, Parent = gui })
	local card = Ui.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 104), Size = UDim2.new(0.46, 0, 0, 46),
		BackgroundColor3 = Ui.NAVY, BackgroundTransparency = 0.1, Visible = false, Parent = screen,
	}, { Ui.corner(14), Ui.stroke(3, Ui.GOLD), Ui.make("UISizeConstraint", { MaxSize = Vector2.new(470, 46), MinSize = Vector2.new(280, 40) }) })
	local pulse = Ui.make("UIScale", { Parent = card })
	local icon = Ui.label("", { Size = UDim2.new(0, 34, 1, -10), Position = UDim2.fromOffset(8, 5), Parent = card })
	local text = Ui.label("", { Size = UDim2.new(1, -56, 1, -18), Position = UDim2.fromOffset(48, 9), TextXAlignment = Enum.TextXAlignment.Left, Parent = card })

	-- a chevron that floats ahead of you, and a bouncing marker over the target
	local folder = Ui.make("Folder", { Name = "Guide", Parent = workspace })
	local function piece(class: string, size: Vector3): any
		return Ui.make(class, { Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false, Material = Enum.Material.Neon, Color = Ui.GOLD, Size = size })
	end
	-- each arrow: a flat head from two wedges and a shaft, tip towards -Z
	local function arrow(k: number): { { any } }
		return {
			{ piece("WedgePart", Vector3.new(0.5, 1.6, 2) * k), CFrame.new(0.8 * k, 0, -0.6 * k) * CFrame.Angles(0, 0, -math.pi / 2) },
			{ piece("WedgePart", Vector3.new(0.5, 1.6, 2) * k), CFrame.new(-0.8 * k, 0, -0.6 * k) * CFrame.Angles(0, 0, math.pi / 2) },
			{ piece("Part", Vector3.new(1.3, 0.5, 1.7) * k), CFrame.new(0, 0, 1.2 * k) },
		}
	end
	local lead, mark = arrow(0.8), arrow(1.7)
	local shownLead, shownMark = false, false
	local function visible(list: { { any } }, on: boolean)
		for _, a in list do
			a[1].Parent = if on then folder else nil
		end
	end

	local current: Step? = nil
	local function update()
		local s = Ctx.state
		local step = if Ctx.ready and not Ctx.lite.fight then Guide.step(s, Ctx.rt, Ctx.where().piece) else nil
		if (step and step.text) ~= (current and current.text) and step then
			icon.Text, text.Text = step.icon, step.text
			if not current or current.id ~= step.id then
				pulse.Scale = 1.15
				Ui.tween(pulse, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
			end
		end
		current = step
		card.Visible = step ~= nil
	end
	Ctx.on("lite", update)
	Ctx.on("state", update)

	local clock = 0
	RunService.Heartbeat:Connect(function(dt)
		clock += dt
		local root = Ctx.root()
		local step = current
		local lookOn, markOn = false, false
		if step and root and not Ctx.sailing and step.id ~= "wait" and step.id ~= "voyageCash" then
			local pos = root.CFrame.Position
			local goal = Guide.target(step, Ctx.state)
			local aim = goal
			local here = Ctx.where().room
			if step.room and here ~= step.room then
				-- go along the boardwalk first, then in through the door
				if math.abs(pos.Z - goal.Z) > 9 or (here and here ~= step.room) then
					aim = Vector3.new(0, 0, if here then pos.Z else goal.Z)
				end
			end
			local flat = Vector3.new(aim.X - pos.X, 0, aim.Z - pos.Z)
			if step.id ~= "map" then
				markOn = (goal - pos).Magnitude < 260
				local y = 11 + math.sin(clock * 4) * 1.2
				local cf = CFrame.new(goal + Vector3.new(0, y, 0)) * CFrame.Angles(0, clock * 1.6, 0) * CFrame.Angles(-math.pi / 2, 0, 0)
				if markOn then
					for _, a in mark do
						a[1].CFrame = cf * a[2]
					end
				end
				if flat.Magnitude > 9 then
					lookOn = true
					local dir = flat.Unit
					local at = pos + dir * (5.5 + math.sin(clock * 6) * 0.6) + Vector3.new(0, -1.6, 0)
					local c = CFrame.lookAt(at, at + dir)
					for _, a in lead do
						a[1].CFrame = c * a[2]
					end
				end
			end
		end
		if lookOn ~= shownLead then
			shownLead = lookOn
			visible(lead, lookOn)
		end
		if markOn ~= shownMark then
			shownMark = markOn
			visible(mark, markOn)
		end
	end)
end

return Guide
