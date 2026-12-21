--!strict
--[[ EndingService (gameplay) - the end of the game, and "Start a New Christmas".

Trigger: all four bays built and all four sleighs full (StationService.isComplete), checked
whenever a sleigh fills (StationService.SleighFull) and when a plot becomes ready.
The sequence is server-driven, so anyone nearby can watch; the owner's camera follows it
(Client/Ending.luau, via Net.Ending phases):
	"start"(camCF)                   camera to the workshop doorway, music swells
	   the big doors (DoorLeft / DoorRight, BigDoorLeaf) swing 90 deg OUTWARD (toward the
	   takeoff field, -Z) about their outer hinge anchor HingeL / HingeR
	"team"(color, sleigh, i, n)      each team, Red first, Layout.Takeoff.gap s apart: reindeer
	                                 trot out along Layout.Takeoff[color], run up the slope and
	                                 lift off in a climbing arc with a sparkle trail, bells ringing
	"title"({seconds, gifts, stars}) after the last sleigh is gone: the title card
	"reset"()                        after a New Christmas: client restores everything
State: completed = true, completedTime = seconds of this Christmas (playTime - runStart).
The plot gets attribute Complete = true (idle elves cheer). On a rejoin with completed = true
the end state is restored after Ready: teams hidden (attribute Hidden), doors swung open; the
line keeps running and gifts sell at the bay bins.

Net.NewChristmas() (only when completed and the sequence is over): fresh state
(DataService.reset keeps stars/totals), stars + 1, then PlotService.restart (Released -> reset ->
Main's pipeline -> Ready), player back at spawn. Plot attribute Stars = state.stars, shown as
gold stars over the plot sign (WorldService.plotSign).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Net = require(Shared:WaitForChild("Net"))
local Util = require(Shared:WaitForChild("Util"))
local Path = require(Shared:WaitForChild("Path"))
local Sounds = require(Shared:WaitForChild("Sounds"))
local Rig = require(Shared:WaitForChild("Rig"))
local AssetLib = require(Shared:WaitForChild("AssetLib"))
local Logic = require(Shared:WaitForChild("StationLogic"))
local Layout = require(Config:WaitForChild("Layout"))

local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)
local BuildService = require(script.Parent.BuildService)
local PadService = require(script.Parent.PadService)
local LineService = require(script.Parent.LineService)
local StationService = require(script.Parent.StationService)
local ElfService = require(script.Parent.ElfService)

local WorldService: any = Util.optionalRequire(script.Parent, "WorldService")

local EndingService = {}

local DOOR_TIME = 3.0
local running: { [Player]: boolean } = {}
local teamsFlown: { [Player]: { Model } } = {}

type Member = { model: Model, rel: CFrame, lag: number, deer: boolean, flying: boolean }

local function runTime(st: DataService.State): number
	local start = if type(st.runStart) == "number" then st.runStart else 0
	return math.max(0, st.playTime - start)
end

---------------------------------------------------------------- gold stars
-- Plot attribute Stars = state.stars; a row of gold stars floats over the plot sign
-- (WorldService.plotSign). Hidden at 0 stars.
local function setStars(plot: Model, n: number)
	plot:SetAttribute("Stars", if n > 0 then n else nil)
	local sign: Model? = nil
	if WorldService and type(WorldService.plotSign) == "function" then
		local ok, r = pcall(WorldService.plotSign, plot)
		sign = if ok and typeof(r) == "Instance" and r:IsA("Model") then r else nil
	end
	if not sign then
		return
	end
	local board = sign:FindFirstChild("Board", true)
	local adornee = if board and board:IsA("BasePart") then board else sign.PrimaryPart
	if not adornee then
		return
	end
	local gui = adornee:FindFirstChild("StarsGui") :: BillboardGui?
	if not gui then
		local g = Instance.new("BillboardGui")
		g.Name = "StarsGui"
		g.Size = UDim2.fromScale(6, 1.4)
		g.StudsOffsetWorldSpace = Vector3.new(0, adornee.Size.Y / 2 + 1.2, 0)
		g.MaxDistance = 160
		g.LightInfluence = 0
		local t = Instance.new("TextLabel")
		t.Name = "Stars"
		t.BackgroundTransparency = 1
		t.Size = UDim2.fromScale(1, 1)
		t.Font = Enum.Font.FredokaOne
		t.TextScaled = true
		t.TextColor3 = Color3.fromRGB(255, 205, 60)
		t.TextStrokeColor3 = Color3.fromRGB(120, 70, 10)
		t.TextStrokeTransparency = 0.2
		t.Parent = g
		g.Parent = adornee
		gui = g
	end
	local g = gui :: BillboardGui
	g.Enabled = n > 0
	local label = g:FindFirstChild("Stars")
	if label and label:IsA("TextLabel") then
		label.Text = if n <= 5 then string.rep("\u{2605}", n) else "\u{2605} x" .. n
	end
end

local function showStars(player: Player)
	local plot = PlotService.getPlot(player)
	local st = DataService.get(player)
	if plot and st then
		setStars(plot, math.max(0, math.floor(st.stars or 0)))
	end
end

---------------------------------------------------------------- doors
-- The two 40-wide BigDoorLeaf leaves (DoorLeft / DoorRight) swing OUTWARD, toward the takeoff
-- field (plot -Z), about their outer hinge anchor (HingeL / HingeR, whichever is farther from
-- the plot's centre line). The sign of the swing is picked so the leaf ends up on the -Z side.
-- No hinge anchors (old art): the leaves slide apart along X by Layout.Doors.slide instead.
local DOOR_SWING = math.rad(90)

type Leaf = { model: Model, from: CFrame, hinge: CFrame?, angle: number, dir: number }

local function doorLeaves(player: Player, cf: CFrame): { Leaf }
	local out: { Leaf } = {}
	for name, dir in { DoorLeft = -1, DoorRight = 1 } :: { [string]: number } do
		local m = BuildService.getModel(player, name)
		if not m or m:GetAttribute("DoorOpen") == true then
			continue
		end
		local from = m:GetPivot()
		local hinge: CFrame? = nil
		local best = -1
		for _, an in { "HingeL", "HingeR" } do
			if AssetLib.anchorLocal(m, an) then
				local h = AssetLib.anchor(m, an)
				local x = math.abs(cf:PointToObjectSpace(h.Position).X)
				if x > best then
					best = x
					hinge = h
				end
			end
		end
		local angle = DOOR_SWING
		if hinge then
			local h = hinge :: CFrame
			local function zAfter(a: number): number
				local p = (h * CFrame.Angles(0, a, 0) * h:Inverse() * from).Position
				return cf:PointToObjectSpace(p).Z
			end
			angle = if zAfter(DOOR_SWING) <= zAfter(-DOOR_SWING) then DOOR_SWING else -DOOR_SWING
		end
		table.insert(out, { model = m, from = from, hinge = hinge, angle = angle, dir = dir })
	end
	return out
end

local function poseLeaf(l: Leaf, u: number, cf: CFrame)
	if not l.model.Parent then
		return
	end
	local h = l.hinge
	if h then
		l.model:PivotTo(h * CFrame.Angles(0, l.angle * u, 0) * h:Inverse() * l.from)
	else
		local slide = Layout.Doors.slide or 40
		l.model:PivotTo(l.from + cf:VectorToWorldSpace(Vector3.new(l.dir * slide * u, 0, 0)))
	end
end

-- Opens the big doors over DOOR_TIME (yields), or at once with `instant` (completed rejoin).
local function openDoors(player: Player, cf: CFrame, instant: boolean?)
	local leaves = doorLeaves(player, cf)
	if #leaves == 0 then
		return
	end
	for _, l in leaves do
		l.model:SetAttribute("DoorOpen", true)
	end
	if instant then
		for _, l in leaves do
			poseLeaf(l, 1, cf)
		end
		return
	end
	Sounds.play("Door", leaves[1].model.PrimaryPart)
	local t = 0
	while t < DOOR_TIME do
		t += RunService.Heartbeat:Wait()
		local u = math.min(1, t / DOOR_TIME)
		u = u * u * (3 - 2 * u)
		for _, l in leaves do
			poseLeaf(l, u, cf)
		end
	end
end

-- Hides a flown team member for good: invisible, emitters and lights off, rig not animated.
local function hideMember(m: Model)
	Util.setModelVisible(m, false)
	m:SetAttribute("Hidden", true)
	for _, d in m:GetDescendants() do
		if d:IsA("ParticleEmitter") then
			d.Enabled = false
		elseif d:IsA("PointLight") then
			d.Enabled = false
		elseif d:IsA("BillboardGui") then
			d.Enabled = false
		end
	end
end

-- Completed plot after a rejoin (critic P2-7): the end state of the sequence. Sleighs, shafts
-- and reindeer gone, big doors open. The line keeps running; gifts sell at the bay bins.
local function applyCompletedState(player: Player)
	local plot = PlotService.getPlot(player)
	if not plot then
		return
	end
	plot:SetAttribute("Complete", true)
	for _, color in Logic.Colors do
		for _, m in StationService.teamModels(player, color) do
			hideMember(m)
		end
	end
	openDoors(player, PlotService.plotCF(plot), true)
end

---------------------------------------------------------------- one team's flight
local function trail(model: Model)
	local root = model.PrimaryPart
	if not root or root:FindFirstChild("Trail") then
		return
	end
	local a = Instance.new("Attachment")
	a.Name = "Trail"
	a.Parent = root
	local p = Instance.new("ParticleEmitter")
	p.Name = "Sparkles"
	p.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	p.Color = ColorSequence.new(Color3.fromRGB(255, 230, 150), Color3.fromRGB(255, 255, 255))
	p.LightEmission = 1
	p.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0) })
	p.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
	p.Lifetime = NumberRange.new(1.2, 2.2)
	p.Speed = NumberRange.new(0.5, 2)
	p.SpreadAngle = Vector2.new(180, 180)
	p.Rate = 35
	p.Parent = a
end

-- Plays one team (sleigh + sack + shaft + 4 reindeer) along its takeoff path. Yields until
-- the last member has flown off; then the team is hidden.
local function flyTeam(player: Player, cf: CFrame, color: string)
	local models = StationService.teamModels(player, color)
	local ctrl = Layout.Takeoff[color]
	if #models == 0 or not ctrl then
		return
	end
	local pts = {}
	for _, p in ctrl do
		table.insert(pts, cf:PointToWorldSpace(p))
	end
	local path = Path.new(Path.smooth(pts, 4))
	local total = path:length()
	local startCF = path:cframeAt(0)
	local groundY = startCF.Position.Y
	local runway = total
	for s = 0, total, 1 do
		if path:positionAt(s).Y > groundY + 0.5 then
			runway = s
			break
		end
	end
	local function frameAt(u: number): CFrame
		if u < 0 then
			return startCF * CFrame.new(0, 0, -u)
		elseif u <= total then
			return path:cframeAt(u)
		end
		return path:cframeAt(total) * CFrame.new(0, 0, -(u - total))
	end

	local members: { Member } = {}
	local maxLag = 0
	for _, m in models do
		local pivot = m:GetPivot()
		local lag = math.max(0, startCF:PointToObjectSpace(pivot.Position).Z) -- studs behind the start
		local rel = (startCF * CFrame.new(0, 0, lag)):ToObjectSpace(pivot)
		local deer = m:GetAttribute("Rig") == "Reindeer" or m:GetAttribute("AssetModel") == "Reindeer"
		table.insert(members, { model = m, rel = rel, lag = lag, deer = deer, flying = false })
		maxLag = math.max(maxLag, lag)
		if deer then
			Rig.setAnim(m, "trot")
		end
	end
	local sleigh = models[1]
	local root = sleigh.PrimaryPart
	local bell = root and root:FindFirstChild("Bell")
	Sounds.play("Bells", bell or root)
	Sounds.play("Snort", root)

	local duration = Logic.flightDuration(total, runway, maxLag) + 0.8
	local t = 0
	while t < duration do
		t += RunService.Heartbeat:Wait()
		local s = Logic.flightS(t, total, runway)
		for _, mem in members do
			if mem.model.Parent then
				local u = s - mem.lag
				mem.model:PivotTo(frameAt(u) * mem.rel)
				if not mem.flying and u > runway then
					mem.flying = true
					if mem.deer then
						Rig.setAnim(mem.model, "fly")
					end
					if mem.deer or mem.model == sleigh then
						trail(mem.model)
					end
				end
			end
		end
	end
	local flown = teamsFlown[player] or {}
	teamsFlown[player] = flown
	for _, mem in members do
		hideMember(mem.model)
		table.insert(flown, mem.model)
	end
end

---------------------------------------------------------------- the sequence
local function sequence(player: Player)
	local plot = PlotService.getPlot(player)
	if not plot then
		running[player] = nil
		return
	end
	local p = plot :: Model
	DataService.save(player) -- flushes playTime (and saves the finished workshop)
	local st = DataService.get(player)
	if not st or not player.Parent then
		running[player] = nil
		return
	end
	local seconds = runTime(st)
	DataService.update(player, function(s)
		s.completed = true
		s.completedTime = seconds
	end)
	p:SetAttribute("Complete", true)
	local cf = PlotService.plotCF(p)

	-- the camera stands in the doorway, inside the hall, looking out over the field
	local camCF = cf * CFrame.lookAt(Vector3.new(0, 10, -64), Vector3.new(0, 24, -160))
	Net.Ending:FireClient(player, "start", camCF)
	Net.Fx:FireAllClients("Sparkle", (cf * CFrame.new(0, 12, -75)).Position)
	task.wait(1.2)
	openDoors(player, cf)

	local colors = Logic.Colors
	local remaining = #colors
	for i, color in colors do
		local sleigh = BuildService.getModel(player, "Sleigh_" .. color)
		Net.Ending:FireClient(player, "team", color, sleigh, i, #colors)
		task.spawn(function()
			local ok, err = pcall(flyTeam :: any, player, cf, color)
			if not ok then
				warn("[EndingService] team", color, err)
			end
			remaining -= 1
		end)
		if i < #colors then
			task.wait(Logic.Takeoff.gap)
		end
	end
	local deadline = os.clock() + 60
	while remaining > 0 and os.clock() < deadline do
		task.wait(0.2)
	end
	task.wait(1.0)
	local now = DataService.get(player)
	if player.Parent and now then
		Net.Ending:FireClient(player, "title", {
			seconds = seconds,
			gifts = now.counters.giftsMade or 0,
			stars = now.stars or 0,
		})
	end
	running[player] = nil
end

local function tryEnding(player: Player)
	if running[player] then
		return
	end
	local st = DataService.get(player)
	if not st or st.completed or not StationService.isComplete(player) then
		return
	end
	running[player] = true
	task.spawn(function()
		local ok, err = pcall(sequence :: any, player)
		if not ok then
			warn("[EndingService] sequence", err)
			running[player] = nil
		end
	end)
end

---------------------------------------------------------------- new Christmas
local function newChristmas(player: Player)
	local st = DataService.get(player)
	local plot = PlotService.getPlot(player)
	if not st or not st.completed or running[player] or not plot then
		return
	end
	running[player] = true
	DataService.save(player) -- flush playTime so this Christmas's clock starts right
	if not player.Parent then
		running[player] = nil
		return
	end
	-- stop elves and stations first (no yields from here to the rebuild)
	StationService.resetPlayer(player)
	ElfService.resetPlayer(player)
	teamsFlown[player] = nil
	plot:SetAttribute("Complete", nil)
	DataService.reset(player, true)
	DataService.update(player, function(s)
		s.stars = (s.stars or 0) + 1
		s.runStart = s.playTime
	end)
	local P = PlotService :: any
	if type(P.restart) == "function" then
		-- systems' path: Released -> reset (Cleared) -> Main's join pipeline -> Ready
		P.restart(player)
	else
		LineService.stopPlayer(player)
		PlotService.reset(player)
		LineService.startPlayer(player)
		BuildService.buildAll(player)
		PadService.refresh(player)
	end
	if type(P.teleportHome) == "function" then
		P.teleportHome(player)
	else
		local char = player.Character
		if char then
			char:PivotTo(PlotService.plotCF(plot) * Layout.Spawn + Vector3.new(0, 4, 0))
		end
	end
	showStars(player)
	Net.Ending:FireClient(player, "reset")
	Net.toast(player, "A new Christmas begins! You earned a gold star.", "good")
	running[player] = nil
end

function EndingService.isRunning(player: Player): boolean
	return running[player] == true
end

function EndingService.Start()
	StationService.SleighFull:Connect(function(player: Player)
		task.defer(tryEnding, player)
	end)
	PlotService.Ready:Connect(function(player: Player, plot: Model)
		showStars(player)
		local st = DataService.get(player)
		if st and st.completed then
			local ok, err = pcall(applyCompletedState :: any, player)
			if not ok then
				warn("[EndingService] completed state", err)
				plot:SetAttribute("Complete", true)
			end
		else
			task.delay(2, tryEnding, player)
		end
	end)
	Net.NewChristmas.OnServerEvent:Connect(function(player: Player)
		if not Util.rateLimit(player, "NewChristmas", 3) then
			return
		end
		local ok, err = pcall(newChristmas :: any, player)
		if not ok then
			warn("[EndingService] new christmas", err)
			running[player] = nil
		end
	end)
	PlotService.Released:Connect(function(_player: Player, plot: Model)
		-- leaving or restarting: the sign goes back to no stars until Ready shows them again
		pcall(setStars, plot, 0)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		running[player] = nil
		teamsFlown[player] = nil
	end)
end

return EndingService
