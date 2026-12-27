--!strict
-- Interactive wall boards: one SurfaceGui per tagged part, built when you first come near and refreshed only while near.
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local BoardKinds = require(script.Parent:WaitForChild("BoardKinds")) :: any

local Boards = {}

local NEAR = 120 -- studs from the camera or character
local CANVAS = 600 -- pixels high, whatever the part's size
local STEP = 0.2

type Board = { part: BasePart, kind: string, gui: any, refresh: (() -> ())?, info: any, near: boolean, at: number }
local boards: { [BasePart]: Board } = {}
Boards.list = boards

function Boards.start(Ctx: any)
	local playerGui = Ctx.player:WaitForChild("PlayerGui")
	local folder = Instance.new("Folder")
	folder.Name = "Boards"
	folder.Parent = playerGui

	local function build(board: Board)
		local part = board.part
		local roomId = part:GetAttribute("Room") :: string?
		local room = roomId and Config.RoomById[roomId] or nil
		local make = BoardKinds.kinds[board.kind]
		if not make then
			warn("[Boat] unknown board kind", board.kind)
			board.refresh = function() end
			return
		end
		local pps = math.clamp((if board.kind == "sign" then 190 else CANVAS) / math.max(0.5, part.Size.Y), 15, 150)
		local W, H = math.floor(part.Size.X * pps + 0.5), math.floor(part.Size.Y * pps + 0.5)
		local gui = Ui.make("SurfaceGui", {
			Name = board.kind, Adornee = part, Face = Enum.NormalId.Front, SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud, PixelsPerStud = pps,
			MaxDistance = NEAR + 20, LightInfluence = 0, ResetOnSpawn = false, ClipsDescendants = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		})
		local arg = part:GetAttribute("Arg")
		local region = Config.Regions[if room then room.region else 1]
		local info = { gui = gui, W = W, H = H, room = room, arg = if type(arg) == "string" and arg ~= "" then arg else nil, accent = Ui.rgb(region.accent), Ctx = Ctx, flash = {} }
		board.gui, board.info = gui, info
		board.refresh = function() end -- a kind that errors is reported once, not every step
		board.refresh = make(info)
		gui.Parent = folder
	end

	local function show(board: Board, near: boolean)
		board.near = near
		if board.gui then
			board.gui.Enabled = near
		end
	end

	local function add(inst: Instance, kind: string)
		if inst:IsA("BasePart") and not boards[inst] then
			boards[inst] = { part = inst, kind = kind, gui = nil, refresh = nil, info = nil, near = false, at = -1 }
		end
	end
	local function remove(inst: Instance)
		local board = boards[inst :: any]
		if board then
			boards[inst :: any] = nil
			if board.gui then
				board.gui:Destroy()
			end
		end
	end
	for _, tag in { "Board", "RankMachine" } do
		local function added(inst: Instance)
			add(inst, if tag == "RankMachine" then "machine" else (inst:GetAttribute("Kind") :: string?) or "sign")
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(added)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(remove)
		for _, inst in CollectionService:GetTagged(tag) do
			added(inst)
		end
	end

	local acc, clock = 0, 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		clock += dt
		if acc < STEP then
			return
		end
		acc = 0
		local camera = workspace.CurrentCamera
		local root = Ctx.root()
		local eye = if camera then camera.CFrame.Position elseif root then root.Position else Vector3.new()
		local body = if root then root.Position else eye
		local here = Ctx.where().room
		local built = 0
		for part, board in boards do
			local p = part.CFrame.Position
			local d = math.min((p - eye).Magnitude, (p - body).Magnitude)
			-- a little slack on the way out, so the edge does not flicker
			local near = d < (if board.near then NEAR + 15 else NEAR)
			if near ~= board.near and (board.refresh or not near) then
				show(board, near)
				board.at = -1
			end
			if near and not board.refresh and built < 2 then -- spread building over several steps
				built += 1
				local ok, err = pcall(build, board)
				if not ok then
					warn(`[Boat] board {board.kind} failed: {err}`)
				end
				show(board, true)
				board.at = -1
			end
			-- boards in your room follow every step; ones across the wall only once a second
			if near and board.refresh and clock >= board.at then
				board.at = clock + (if board.info and board.info.room and board.info.room.id ~= here then 1 else 0)
				local ok, err = pcall(board.refresh)
				if not ok then
					warn(`[Boat] board {board.kind} failed: {err}`)
					board.refresh = function() end
				end
			end
		end
	end)

	-- a white flash on the card you just levelled
	Ctx.on("ev:upgrade", function(id: string)
		for _, board in boards do
			local card = board.near and board.info and board.info.flash[id]
			if card then
				board.at = -1
				local glow = Ui.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.35, ZIndex = 9, Parent = card }, { Ui.corner(18) })
				Ui.tween(glow, 0.35, { BackgroundTransparency = 1 })
				task.delay(0.4, function()
					glow:Destroy()
				end)
			end
		end
	end)
	Ctx.on("ev:rank", function(e: any)
		for _, board in boards do
			if board.near and board.info and board.info.onRank then
				board.info.onRank(e)
			end
		end
	end)
	Ctx.on("leaders", function(data: any)
		BoardKinds.leaders = data
	end)
end

return Boards
