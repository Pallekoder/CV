--!strict
--[[ ElfService (gameplay) - hired elves.

When a Hire pad is built (BuildService.Built: HireTurner / HireWrapper / HireSorter /
HireLoader), an Elf is spawned (AssetLib.spawn("Characters", "Elf")) into plot.Elves,
its Tunic tinted with its job colour (StationLogic.TunicPal), and a little name tag
added. If the purchase happened live, the ElfDoor swings open, the elf steps out and
walks Layout.ElfPaths[job] (Anim = "walk"; Client/Animate.luau moves the legs), turns
to face Layout.WorkSpots[job], and the door closes. Then StationService.setWorker
hands it the job. On load (Built fires during buildAll, before PlotService.Ready) the
elf simply appears at its work spot.

API
	ElfService.getElf(player, job) -> Model?
	ElfService.resetPlayer(player)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Util = require(Shared:WaitForChild("Util"))
local AssetLib = require(Shared:WaitForChild("AssetLib"))
local Sounds = require(Shared:WaitForChild("Sounds"))
local Rig = require(Shared:WaitForChild("Rig"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local Logic = require(Shared:WaitForChild("StationLogic"))
local Layout = require(Config:WaitForChild("Layout"))
local Catalog: any = Util.optionalRequire(Config, "Catalog") or {}

local PlotService = require(script.Parent.PlotService)
local BuildService = require(script.Parent.BuildService)
local StationService = require(script.Parent.StationService)

local ElfService = {}

local JOB_TITLE = { Turn = "Toy Turner", Wrap = "Wrapping Elf", Sort = "Sorting Elf", Load = "Loading Elf" }
local NAMES = { "Pip", "Jingle", "Tinsel", "Sprocket", "Holly", "Buttons", "Twinkle", "Nutmeg", "Sprout", "Pudding" }

local ready: { [Player]: boolean } = {}
local elves: { [Player]: { [string]: Model } } = {}
local doorBusy: { [Player]: number } = {}

local function pal(name: string): Color3
	local c = Logic.Pal[name] or Logic.Pal.WHITE
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function walkSpeed(): number
	local r = Catalog.Rates
	local v = if type(r) == "table" then r.elfWalkSpeed else nil
	return if type(v) == "number" and v > 0 then v else 10
end

local function nameTag(elf: Model, job: string)
	local root = elf.PrimaryPart
	if not root then
		return
	end
	-- the Elf manifest's "Above" anchor (y 5, just over the hat) is meant for this
	local above = root:FindFirstChild("Above")
	local bb = Instance.new("BillboardGui")
	bb.Name = "NameTag"
	bb.Size = UDim2.fromScale(6, 1.2)
	bb.Adornee = if above and above:IsA("Attachment") then above else root
	bb.StudsOffsetWorldSpace = if above and above:IsA("Attachment") then Vector3.new(0, 0.6, 0) else Vector3.new(0, 5.6, 0)
	bb.MaxDistance = 55
	bb.LightInfluence = 0
	local name = NAMES[math.random(1, #NAMES)]
	local label = UITheme.label({
		name = "Text",
		text = name .. " the " .. (JOB_TITLE[job] or "Elf"),
		color = UITheme.Color.White,
		stroke = UITheme.Color.PineDark,
		strokeThickness = 2,
		parent = bb,
	})
	label.TextScaled = true
	bb.Parent = root
end

local function makeElf(plot: Model, job: string): Model
	local elf = AssetLib.spawn("Characters", "Elf")
	elf.Name = "Elf_" .. job
	elf:SetAttribute("Rig", "Elf")
	elf:SetAttribute("Job", job)
	AssetLib.tint(elf, "Tunic", pal(Logic.TunicPal[job] or "TGREEN"))
	for _, d in elf:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanTouch = false
		end
	end
	nameTag(elf, job)
	Rig.setAnim(elf, "idle")
	local folder = plot:FindFirstChild("Elves") or plot
	elf.Parent = folder
	return elf
end

-- Swing the ElfDoor open (toward the hall) and shut again after `holdFor` seconds.
local function openDoor(player: Player, holdFor: number)
	local door = BuildService.getModel(player, "ElfDoor")
	if not door then
		return
	end
	local parts = Rig.segParts(door, "Door")
	if #parts == 0 then
		return
	end
	local token = (doorBusy[player] or 0) + 1
	doorBusy[player] = token
	local hinge = AssetLib.anchor(door, "Hinge")
	local hl = AssetLib.anchorLocal(door, "Hinge")
	-- the leaf extends away from the hinge; this sign swings it toward the door's front
	local dir = if hl and hl.X > 0 then -1 else 1
	local set = Rig.hinge(parts, hinge, Vector3.yAxis)
	Sounds.play("Door", door.PrimaryPart)
	local function swing(from: number, to: number, time: number)
		local t = 0
		while t < time do
			t += RunService.Heartbeat:Wait()
			local u = math.min(1, t / time)
			u = u * u * (3 - 2 * u)
			set(math.rad(from + (to - from) * u) * dir)
		end
	end
	task.spawn(function()
		swing(0, 100, 0.45)
		task.wait(holdFor)
		if doorBusy[player] == token and door.Parent then
			swing(100, 0, 0.5)
		end
	end)
end

local function hire(player: Player, job: string, animate: boolean)
	local plot = PlotService.getPlot(player)
	local spot = Layout.WorkSpots[job]
	if not plot or not spot then
		return
	end
	local mine = elves[player] or {}
	elves[player] = mine
	local existing = mine[job]
	if existing and existing.Parent then
		return
	end
	local cf = PlotService.plotCF(plot)
	local elf = makeElf(plot, job)
	mine[job] = elf
	local spotCF = cf * spot
	if not animate then
		elf:PivotTo(spotCF)
		StationService.setWorker(player, job, elf)
		return
	end
	elf:PivotTo(cf * Layout.ElfDoor)
	local path = {}
	for _, p in Layout.ElfPaths[job] or {} do
		table.insert(path, cf:PointToWorldSpace(p))
	end
	table.insert(path, spotCF.Position)
	task.spawn(function()
		local speed = walkSpeed()
		-- a freshly bought ElfDoor rises out of the snow for 0.6 s (BuildService animate); hinging
		-- anchors the leaf, so let the rise finish first
		task.wait(0.7)
		if mine[job] ~= elf or not elf.Parent then
			return
		end
		-- door opens, the elf walks out; door shuts behind it
		openDoor(player, 1.6)
		task.wait(0.35)
		Rig.setAnim(elf, "walk")
		local ok = Rig.walkPath(elf, path, speed, spotCF, function()
			return mine[job] ~= elf or not elf.Parent
		end)
		if not ok then
			return
		end
		Rig.setAnim(elf, "idle")
		task.wait(0.3)
		if mine[job] == elf and elf.Parent then
			StationService.setWorker(player, job, elf)
		end
	end)
end

function ElfService.getElf(player: Player, job: string): Model?
	local mine = elves[player]
	local e = mine and mine[job]
	return if e and e.Parent then e else nil
end

function ElfService.resetPlayer(player: Player)
	local mine = elves[player]
	if mine then
		for _, e in mine do
			if e.Parent then
				e:Destroy()
			end
		end
	end
	elves[player] = nil
	doorBusy[player] = nil
end

function ElfService.Start()
	BuildService.Built:Connect(function(player: Player, padId: string)
		local job = Logic.HireJob[padId]
		if job then
			local ok, err = pcall(hire :: any, player, job, ready[player] == true)
			if not ok then
				warn("[ElfService] hire", padId, err)
			end
		end
	end)
	PlotService.Ready:Connect(function(player: Player)
		ready[player] = true
	end)
	PlotService.Released:Connect(function(player: Player)
		ready[player] = nil
		ElfService.resetPlayer(player)
	end)
	-- reset() alone (no Released) also destroys the elves' folder: drop our records
	PlotService.Cleared:Connect(function(player: Player)
		ElfService.resetPlayer(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		ready[player] = nil
		ElfService.resetPlayer(player)
	end)
end

return ElfService
