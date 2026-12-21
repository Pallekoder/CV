--!strict
--[[ Layout (systems) - every position on a plot, in PLOT-LOCAL studs.

Frame (design section 2): the plot origin is the floor centre, Y = 0 is the floor top,
LookVector (-Z) points to the FRONT (big doors, takeoff field), +X is the plot's right when
facing the doors. Footprint X -50..50, Z -75..75. Convert with plotCF * CFrame.new(local)
or plotCF * localCF.

Yaw convention used below: yaw(deg) = CFrame.Angles(0, rad(deg), 0)
	0 -> faces -Z (front)   90 -> faces -X (left)   -90 -> faces +X (right)   180 -> faces +Z (back)
A model's front faces its LookVector (-Z), per the asset contract.

Main tables
	PlotSpacing, PlotCount, Spawn (CFrame), Rooms[dept] = {zMin, zMax}
	Pads[padId] = Vector3                     pad centre on the floor
	Builds[padId] = { BuildEntry }            what each pad makes appear (BuildService)
	UnlockBuilds[unlock] = { BuildEntry }     built when an upgrade with that `unlock` is bought
	UpgradeMachines[machineId] = {pad, model, click, sign?}
	Tracks[trackId] = {points = {Vector3}, speed, tube?, ctrl?, arc?}
	Stops[stopId] = {track, s, t?}            Turn (Belt1), Wrap (Belt2), Sort (end of Tube2)
	Sensors[id] = {track, s, t}               Checker, Repairer, Magic (Belt1)
	Bays[color] = {x, pile, sleigh, stand, team = {4 x Vector3}, track, pad}
	ElfDoor (CFrame), ElfOut (Vector3), ElfPaths[job] = {Vector3}, WorkSpots[job] = CFrame
		jobs: "Turn" | "Wrap" | "Sort" | "Load"
	Doors = {frame, left, right, slide}, Takeoff[color] = {Vector3}, TakeoffRamp
	Feeder = {track, s}                       where the Dropper puts toys on the line

BuildEntry fields
	name        instance name under plot.Built (unique per plot; default = model)
	set, model  AssetLib set/model;  cf = plot-local CFrame of the model origin
	tube        trackId: build a glass tube along that track instead of a model
	align       {anchor?, to? (Vector3), toModel?, toAnchor?, offset?, axes? ("XZ" default | "XYZ")}
	            after placing at cf, translate so the model's `anchor` (origin if nil) lands on
	            `to` (plot-local) or on another built model's anchor (+ offset, plot-local axes)
	untilOwned  padId: the instance is removed once that pad is owned (end chutes, sell bins)
	hidden      { {parts = {partName}, untilPad? , untilUnlock?} }  parts stay hidden until then
	upgrade     machineId: model gets attribute UpgradeMachine (+ ClickDetector, see UpgradeMachines)
]]

local Path = require(script.Parent.Parent.Path)

export type Align = {
	anchor: string?,
	to: Vector3?,
	toModel: string?,
	toAnchor: string?,
	offset: Vector3?,
	axes: string?,
}

export type Hidden = { parts: { string }, untilPad: string?, untilUnlock: string? }

export type BuildEntry = {
	name: string?,
	set: string?,
	model: string?,
	cf: CFrame?,
	tube: string?,
	align: Align?,
	untilOwned: string?,
	hidden: { Hidden }?,
	upgrade: string?,
}

export type Track = {
	points: { Vector3 },
	speed: number,
	tube: boolean?,
	ctrl: { Vector3 }?,
	arc: { center: Vector3, radius: number, a0: number, a1: number, y: number }?,
}

local function yaw(deg: number): CFrame
	return CFrame.Angles(0, math.rad(deg), 0)
end

local function at(x: number, z: number, deg: number?, y: number?): CFrame
	return CFrame.new(x, y or 0, z) * yaw(deg or 0)
end

local V = Vector3.new

local Layout = {}

Layout.PlotSpacing = 130
Layout.PlotCount = 6
Layout.Footprint = V(100, 0, 150)
Layout.FloorY = 0
Layout.BeltY = 3
Layout.WallHeight = 22
Layout.ItemGap = 2.8
Layout.MaxItems = 40
Layout.TickRate = 30
Layout.TubeRadius = 1.4
Layout.TubeLift = 1.3 -- tube axis = track point + (0, TubeLift, 0) (track points are item bottoms)
Layout.yaw = yaw
Layout.at = at

-- Spawn: facing +Z toward the first pads.
Layout.Spawn = at(0, 30, 180)

Layout.Rooms = {
	[1] = { zMin = 35, zMax = 75 },
	[2] = { zMin = 5, zMax = 35 },
	[3] = { zMin = -25, zMax = 5 },
	[4] = { zMin = -75, zMax = -25 },
}

---------------------------------------------------------------- tracks
-- Belt 1: half circle, centre (0, 45), r 18, from (-18,45) through the back (0,63) to (18,45).
local B1C, B1R = V(0, 0, 45), 18
local function belt1Angle(t: number): number
	return math.pi * (1 - t)
end
-- Point on the belt-1 centreline at fraction t, at height y (default belt top).
function Layout.belt1Point(t: number, y: number?): Vector3
	local a = belt1Angle(t)
	return V(B1C.X + B1R * math.cos(a), y or Layout.BeltY, B1C.Z + B1R * math.sin(a))
end
-- Floor CFrame at fraction t facing the direction of travel.
function Layout.belt1CF(t: number): CFrame
	local a = belt1Angle(t)
	local p = Layout.belt1Point(t, 0)
	local dir = V(math.sin(a), 0, -math.cos(a))
	return CFrame.lookAt(p, p + dir)
end

local belt1Points = Path.arc(B1C, B1R, math.pi, 0, Layout.BeltY, 36)

local tube1Ctrl = {
	V(18, 3, 45),
	V(18, 3.6, 42.6),
	V(19, 8, 38),
	V(21, 10.5, 31),
	V(22, 9.5, 25.5),
	V(22, 5.2, 22.2),
	V(22, 3, 20),
}

local belt2Points = { V(22, 3, 20), V(-22, 3, 20) }

local SORT_HOLD = V(0, 7.5, -10) -- where a gift waits in the sorter (end of Tube2)

local tube2Ctrl = {
	V(-22, 3, 20),
	V(-24.6, 3.8, 20),
	V(-28, 8, 17),
	V(-28, 11, 8),
	V(-20, 12.5, -1),
	V(-8, 12.5, -6.5),
	V(0, 11, -9.5),
	SORT_HOLD,
}

local function sortCtrl(out: number, mid: number, bx: number): { Vector3 }
	return {
		SORT_HOLD,
		V(out, 5, -14),
		V(out * 2, 7, -17),
		V(mid, 9.5, -23),
		V(bx, 9, -28.5),
		V(bx, 7, -30),
	}
end

local tubeSpeed = 10

local function tubeTrack(ctrl: { Vector3 }): Track
	return { points = Path.smooth(ctrl, 4), speed = tubeSpeed, tube = true, ctrl = ctrl }
end

Layout.Tracks = {
	Belt1 = {
		points = belt1Points,
		speed = 7,
		arc = { center = V(0, 0, 45), radius = B1R, a0 = math.pi, a1 = 0, y = Layout.BeltY },
	},
	Tube1 = tubeTrack(tube1Ctrl),
	Belt2 = { points = belt2Points, speed = 6 },
	Tube2 = tubeTrack(tube2Ctrl),
	SortRed = tubeTrack(sortCtrl(-4.5, -22, -33)),
	SortGreen = tubeTrack(sortCtrl(-1.5, -9, -11)),
	SortBlue = tubeTrack(sortCtrl(1.5, 9, 11)),
	SortGold = tubeTrack(sortCtrl(4.5, 22, 33)),
} :: { [string]: Track }

-- Which belt-speed key in Catalog.Rates.beltSpeed (Value.beltSpeed) drives each track.
Layout.TrackSpeedKey = {
	Belt1 = "Belt1",
	Belt2 = "Belt2",
	Tube1 = "Tube",
	Tube2 = "Tube",
	SortRed = "Sort",
	SortGreen = "Sort",
	SortBlue = "Sort",
	SortGold = "Sort",
} :: { [string]: string }

local pathCache: { [string]: Path.Path } = {}
-- Plot-local Path for a track (cached).
function Layout.trackPath(trackId: string): Path.Path
	local p = pathCache[trackId]
	if not p then
		local tr = Layout.Tracks[trackId]
		assert(tr, "Layout: no track " .. trackId)
		p = Path.new(tr.points)
		pathCache[trackId] = p
	end
	return p
end

local belt1Len = Layout.trackPath("Belt1"):length()

Layout.Stops = {
	Turn = { track = "Belt1", t = 0.12, s = 0.12 * belt1Len },
	Wrap = { track = "Belt2", s = 22 },
	Sort = { track = "Tube2", s = Layout.trackPath("Tube2"):length() },
}

Layout.Sensors = {
	Checker = { track = "Belt1", t = 0.35, s = 0.35 * belt1Len },
	Repairer = { track = "Belt1", t = 0.55, s = 0.55 * belt1Len },
	Magic = { track = "Belt1", t = 0.75, s = 0.75 * belt1Len },
}

Layout.Feeder = { track = "Belt1", s = 0 }
Layout.DropperSpout = Layout.belt1Point(0, 3.2)

---------------------------------------------------------------- bays
local BAY_X = { Red = -33, Green = -11, Blue = 11, Gold = 33 }
Layout.BayOrder = { "Red", "Green", "Blue", "Gold" }
Layout.Bays = {}
for _, color in Layout.BayOrder do
	local x = BAY_X[color]
	Layout.Bays[color] = {
		x = x,
		pile = V(x, 0, -30),
		drop = V(x, 7, -30), -- end of the sort tube
		sleigh = V(x, 0, -40),
		stand = at(x, -24.5, 0),
		team = { V(x - 3, 0, -52.5), V(x + 3, 0, -52.5), V(x - 3, 0, -60.5), V(x + 3, 0, -60.5) },
		track = "Sort" .. color,
		pad = if color == "Red" then "LoadRoom" else "Bay" .. color,
	}
end

---------------------------------------------------------------- elves & work spots
Layout.ElfDoor = at(-49.4, 10, -90) -- door faces into the hall (+X)
Layout.ElfOut = V(-46, 0, 10)

local turnStand = V(-11.6, 0, 49.6) -- inside the half circle, beside the Turn Gate
local gateP = Layout.belt1Point(0.12, 0)

Layout.WorkSpots = {
	Turn = CFrame.lookAt(turnStand, V(gateP.X, 0, gateP.Z)),
	Wrap = at(0, 13, 180),
	Sort = at(0, -2, 0),
	Load = at(0, -25, 0),
}

Layout.ElfPaths = {
	Turn = { Layout.ElfOut, V(-30, 0, 10), V(-30, 0, 30), V(-10, 0, 37), V(-9, 0, 44), turnStand },
	Wrap = { Layout.ElfOut, V(-20, 0, 10), V(-4, 0, 12), V(0, 0, 13) },
	Sort = { Layout.ElfOut, V(-30, 0, 4), V(-12, 0, -1), V(0, 0, -2) },
	Load = { Layout.ElfOut, V(-40, 0, -5), V(-30, 0, -20), V(-20, 0, -24), V(0, 0, -25) },
}

---------------------------------------------------------------- doors & takeoff
Layout.Doors = {
	frame = at(0, -75, 0),
	left = at(-20, -75, 0),
	right = at(20, -75, 0),
	slide = 40, -- each leaf slides outward along X by this much
}

Layout.TakeoffRamp = { cf = at(0, -118, 0), size = V(90, 3, 24) } -- short slope, rises toward -Z
Layout.Takeoff = {}
for _, color in Layout.BayOrder do
	local x = BAY_X[color]
	Layout.Takeoff[color] = {
		V(x, 0, -66),
		V(x, 0, -80),
		V(x * 0.6, 0, -100),
		V(x * 0.6, 3, -128),
		V(x * 0.55, 14, -155),
		V(x * 0.5, 42, -205),
		V(x * 0.4, 95, -285),
		V(x * 0.3, 170, -390),
	}
end

Layout.PlotSign = at(-46, -84, 0)

---------------------------------------------------------------- pads
Layout.Pads = {
	-- Dept 1
	Belt1 = V(0, 0, 36),
	Dropper = V(-8, 0, 32),
	Checker = V(8, 0, 32),
	Repairer = V(-28, 0, 38),
	Magic = V(28, 0, 38),
	Belt2 = V(0, 0, 26),
	D1_Floor = V(-32, 0, 46),
	D1_Workbench = V(-40, 0, 40),
	D1_Shelves = V(-40, 0, 48),
	D1_Walls = V(28, 0, 46),
	D1_Windows = V(40, 0, 40),
	D1_Lights = V(40, 0, 48),
	D1_Roof = V(28, 0, 54),
	-- Dept 2
	HireTurner = V(-14, 0, 8),
	SortRoom = V(14, 0, 8),
	D2_Floor = V(28, 0, 10),
	D2_Racks = V(36, 0, 10),
	D2_Ribbon = V(44, 0, 10),
	D2_Walls = V(28, 0, 18),
	D2_Windows = V(36, 0, 18),
	D2_Lights = V(44, 0, 18),
	D2_Roof = V(36, 0, 25),
	-- Dept 3
	HireWrapper = V(-16, 0, -2),
	LoadRoom = V(16, 0, -2),
	D3_Floor = V(30, 0, 2),
	D3_TagBoard = V(38, 0, 2),
	D3_Walls = V(46, 0, 2),
	D3_Windows = V(30, 0, -6),
	D3_Lights = V(38, 0, -6),
	D3_Roof = V(46, 0, -6),
	-- Dept 4
	HireSorter = V(0, 0, -38),
	HireLoader = V(0, 0, -50),
	BayGreen = V(-11, 0, -38),
	BayBlue = V(11, 0, -38),
	BayGold = V(33, 0, -38),
	D4_Floor = V(-44, 0, -28),
	D4_Hay = V(-44, 0, -37),
	D4_Harness = V(-44, 0, -46),
	D4_Tree = V(-44, 0, -55),
	D4_Walls = V(44, 0, -28),
	D4_Windows = V(44, 0, -37),
	D4_Lights = V(44, 0, -46),
	D4_Roof = V(44, 0, -55),
} :: { [string]: Vector3 }

-- Fallback slots for pads the Catalog has but Layout does not (PadService warns).
Layout.SparePadSlots = { V(-20, 0, 26), V(-28, 0, 26), V(-36, 0, 26), V(-20, 0, -14), V(20, 0, -14), V(-44, 0, 2) }

---------------------------------------------------------------- builds
local builds: { [string]: { BuildEntry } } = {}
Layout.Builds = builds

local function belt1Machine(name: string, model: string, t: number, anchor: string): BuildEntry
	return {
		name = name,
		set = "Machines",
		model = model,
		cf = Layout.belt1CF(t),
		align = { anchor = anchor, to = Layout.belt1Point(t) },
	}
end

builds.Belt1 = {
	{ name = "Belt1", set = "Machines", model = "Belt1Arc", cf = CFrame.new(0, 0, 45) },
	belt1Machine("TurnGate", "TurnGate", 0.12, "Toy"),
	{
		name = "EndChute1",
		set = "Machines",
		model = "EndChute",
		cf = at(18, 43, 0),
		align = { anchor = "In", to = Layout.belt1Point(1) },
		untilOwned = "Belt2",
	},
	{
		name = "SellBin1",
		set = "Machines",
		model = "SellBin",
		cf = at(18, 39, 0),
		align = { anchor = "In", toModel = "EndChute1", toAnchor = "Out" },
		untilOwned = "Belt2",
	},
}

builds.Dropper = {
	{
		name = "Dropper",
		set = "Machines",
		model = "ToyDropper",
		cf = at(-22, 45, -90), -- front (sign) faces +X, toward the player inside the arc
		align = { anchor = "Spout", to = Layout.DropperSpout },
		upgrade = "Dropper",
	},
}
builds.Checker = { belt1Machine("Checker", "DamageChecker", 0.35, "Scan") }
builds.Repairer = { belt1Machine("Repairer", "Repairer", 0.55, "Strike") }
builds.Magic = { belt1Machine("Magic", "MagicMaker", 0.75, "Burst") }

builds.Belt2 = {
	{ name = "Belt2", set = "Machines", model = "Belt2Straight", cf = CFrame.new(0, 0, 20), upgrade = "WrapBelt" },
	{ name = "Tube1", tube = "Tube1" },
	{
		name = "WrapTable",
		set = "Machines",
		model = "WrapTable",
		cf = at(0, 16, 0),
		align = { anchor = "Gift", to = V(0, 3, 20) },
	},
	{
		name = "EndChute2",
		set = "Machines",
		model = "EndChute",
		cf = at(-24, 20, 90),
		align = { anchor = "In", to = V(-22, 3, 20) },
		untilOwned = "SortRoom",
	},
	{
		name = "SellBin2",
		set = "Machines",
		model = "SellBin",
		cf = at(-28, 20, 90),
		align = { anchor = "In", toModel = "EndChute2", toAnchor = "Out" },
		untilOwned = "SortRoom",
	},
}

local function sellBinAtBay(color: string, untilPad: string): BuildEntry
	local bay = Layout.Bays[color]
	return {
		name = "SortBin_" .. color,
		set = "Machines",
		model = "SellBin",
		cf = CFrame.new(bay.pile),
		align = { anchor = "In", to = bay.drop },
		untilOwned = untilPad,
	}
end

builds.SortRoom = {
	{
		name = "Sorter",
		set = "Machines",
		model = "Sorter",
		cf = at(0, -10, 0),
		upgrade = "Sorter",
		hidden = {
			{ parts = { "ChuteBlue", "ButtonBlue" }, untilUnlock = "ChuteBlue" },
			{ parts = { "ChuteGold", "ButtonGold" }, untilUnlock = "ChuteGold" },
		},
	},
	{ name = "Tube2", tube = "Tube2" },
	{ name = "SortTube_Red", tube = "SortRed" },
	{ name = "SortTube_Green", tube = "SortGreen" },
	sellBinAtBay("Red", "LoadRoom"),
	sellBinAtBay("Green", "BayGreen"),
}

Layout.UnlockBuilds = {
	ChuteBlue = { { name = "SortTube_Blue", tube = "SortBlue" }, sellBinAtBay("Blue", "BayBlue") },
	ChuteGold = { { name = "SortTube_Gold", tube = "SortGold" }, sellBinAtBay("Gold", "BayGold") },
} :: { [string]: { BuildEntry } }

local function bayBuild(color: string): { BuildEntry }
	local bay = Layout.Bays[color]
	local x = bay.x
	local list: { BuildEntry } = {
		{
			name = "Bay_" .. color,
			set = "Machines",
			model = "LoadingBay",
			cf = CFrame.new(bay.pile),
			upgrade = if color == "Red" then "Loader" else nil,
		},
		{ name = "Sleigh_" .. color, set = "Characters", model = "Sleigh", cf = CFrame.new(bay.sleigh) },
		{
			name = "Shaft_" .. color,
			set = "Characters",
			model = "SleighShaft",
			cf = at(x, -54, 0),
			align = { anchor = "Back", toModel = "Sleigh_" .. color, toAnchor = "Hitch", axes = "XYZ" },
		},
	}
	for i, p in bay.team do
		local pair = if i <= 2 then "Pair1" else "Pair2"
		local side = if i % 2 == 1 then -3 else 3
		table.insert(list, {
			name = "Reindeer_" .. color .. "_" .. i,
			set = "Characters",
			model = "Reindeer",
			cf = CFrame.new(p),
			align = { toModel = "Shaft_" .. color, toAnchor = pair, offset = V(side, 0, 0) },
		})
	end
	return list
end

builds.LoadRoom = bayBuild("Red")
table.insert(builds.LoadRoom, { name = "DoorFrame", set = "Workshop", model = "DoorFrame", cf = Layout.Doors.frame })
table.insert(builds.LoadRoom, { name = "DoorLeft", set = "Workshop", model = "BigDoorLeaf", cf = Layout.Doors.left })
table.insert(builds.LoadRoom, { name = "DoorRight", set = "Workshop", model = "BigDoorLeaf", cf = Layout.Doors.right })
builds.BayGreen = bayBuild("Green")
builds.BayBlue = bayBuild("Blue")
builds.BayGold = bayBuild("Gold")

builds.HireTurner = {
	{ name = "ElfDoor", set = "Machines", model = "ElfDoor", cf = Layout.ElfDoor },
}
builds.HireWrapper = {}
builds.HireSorter = {}
builds.HireLoader = {}

---------------------------------------------------------------- decor (rooms)
local FLOOR_MODEL = { "FloorPlanks", "FloorTiles", "FloorStone", "FloorStraw" }

local function floorBuild(dept: number): { BuildEntry }
	local r = Layout.Rooms[dept]
	local list: { BuildEntry } = {}
	local z = r.zMin + 5
	while z < r.zMax do
		for x = -45, 45, 10 do
			table.insert(list, {
				name = string.format("Floor%d_%d_%d", dept, x, z),
				set = "Workshop",
				model = FLOOR_MODEL[dept],
				cf = CFrame.new(x, 0, z),
			})
		end
		z += 10
	end
	return list
end

local function roofBuild(dept: number): { BuildEntry }
	local r = Layout.Rooms[dept]
	local list: { BuildEntry } = {}
	local z = r.zMin + 5
	while z < r.zMax do
		table.insert(list, {
			name = string.format("Roof%d_%d", dept, z),
			set = "Workshop",
			model = "RoofSection",
			cf = CFrame.new(0, Layout.WallHeight, z),
		})
		z += 10
	end
	if dept == 1 then
		table.insert(list, { name = "GableBack", set = "Workshop", model = "RoofGable", cf = at(0, 74.4, 180, Layout.WallHeight) })
	elseif dept == 4 then
		table.insert(list, { name = "GableFront", set = "Workshop", model = "RoofGable", cf = at(0, -74.4, 0, Layout.WallHeight) })
	end
	return list
end

-- kinds: "P" plain, "W" window, "D" elf door
local function wall(dept: number, name: string, kind: string, cf: CFrame): BuildEntry
	local model = if kind == "W" then "WallWindow" elseif kind == "D" then "WallElfDoor" else "WallPlain"
	local e: BuildEntry = { name = name, set = "Workshop", model = model, cf = cf }
	if kind == "W" then
		e.hidden = { { parts = { "Frame", "Glass", "Sill" }, untilPad = "D" .. dept .. "_Windows" } }
	end
	return e
end

local function wallsBuild(dept: number, left: { string }, right: { string }): { BuildEntry }
	local r = Layout.Rooms[dept]
	local list: { BuildEntry } = {}
	local i = 0
	local z = r.zMin + 5
	while z < r.zMax do
		i += 1
		table.insert(list, wall(dept, string.format("WallL%d_%d", dept, z), left[i] or "P", at(-49.4, z, 90)))
		table.insert(list, wall(dept, string.format("WallR%d_%d", dept, z), right[i] or "P", at(49.4, z, -90)))
		z += 10
	end
	return list
end

do
	local w1 = wallsBuild(1, { "P", "W", "P", "W" }, { "P", "W", "P", "W" })
	local back = { "P", "W", "P", "W", "P", "P", "W", "P", "W", "P" }
	for k, x in { -45, -35, -25, -15, -5, 5, 15, 25, 35, 45 } do
		table.insert(w1, wall(1, "WallB_" .. x, back[k], at(x, 74.4, 180)))
	end
	table.insert(w1, { name = "CornerBL", set = "Workshop", model = "WallCorner", cf = at(-49.4, 74.4, 0) })
	table.insert(w1, { name = "CornerBR", set = "Workshop", model = "WallCorner", cf = at(49.4, 74.4, 0) })
	builds.D1_Walls = w1

	builds.D2_Walls = wallsBuild(2, { "D", "W", "P" }, { "W", "P", "W" })
	builds.D3_Walls = wallsBuild(3, { "W", "P", "W" }, { "W", "P", "W" })

	local w4 = wallsBuild(4, { "P", "W", "P", "W", "P" }, { "P", "W", "P", "W", "P" })
	table.insert(w4, wall(4, "WallF_-45", "P", at(-45, -74.4, 0)))
	table.insert(w4, wall(4, "WallF_45", "P", at(45, -74.4, 0)))
	table.insert(w4, { name = "CornerFL", set = "Workshop", model = "WallCorner", cf = at(-49.4, -74.4, 0) })
	table.insert(w4, { name = "CornerFR", set = "Workshop", model = "WallCorner", cf = at(49.4, -74.4, 0) })
	builds.D4_Walls = w4
end

for dept = 1, 4 do
	builds["D" .. dept .. "_Floor"] = floorBuild(dept)
	builds["D" .. dept .. "_Roof"] = roofBuild(dept)
	builds["D" .. dept .. "_Windows"] = {} -- reveals Frame/Glass/Sill on this room's WallWindow models
end

local function deco(name: string, set: string, model: string, cf: CFrame): BuildEntry
	return { name = name, set = set, model = model, cf = cf }
end

builds.D1_Workbench = { deco("Workbench", "Decor", "Workbench", at(-36, 58, -90)) }
builds.D1_Shelves = {
	deco("ToyShelvesL", "Decor", "ToyShelves", at(-30, 72.4, 0)),
	deco("ToyShelvesR", "Decor", "ToyShelves", at(30, 72.4, 0)),
}
builds.D1_Lights = {
	deco("Lantern1_1", "Outdoor", "Lantern", at(-48.2, 45, -90, 13)),
	deco("Lantern1_2", "Outdoor", "Lantern", at(-48.2, 65, -90, 13)),
	deco("Lantern1_3", "Outdoor", "Lantern", at(48.2, 45, 90, 13)),
	deco("Lantern1_4", "Outdoor", "Lantern", at(48.2, 65, 90, 13)),
	deco("Lantern1_5", "Outdoor", "Lantern", at(-20, 73.2, 0, 13)),
	deco("Lantern1_6", "Outdoor", "Lantern", at(20, 73.2, 0, 13)),
}
builds.D2_Racks = {
	deco("PaperRack1", "Decor", "PaperRack", at(34, 31, 0)),
	deco("PaperRack2", "Decor", "PaperRack", at(42, 31, 0)),
}
builds.D2_Ribbon = { deco("RibbonWall", "Decor", "RibbonWall", at(48.6, 12, 90)) }
builds.D2_Lights = {
	deco("Fairy2_1", "Outdoor", "FairyLights", at(-48.6, 20, -90, 19)),
	deco("Fairy2_2", "Outdoor", "FairyLights", at(-48.6, 30, -90, 19)),
	deco("Fairy2_3", "Outdoor", "FairyLights", at(48.6, 10, 90, 19)),
	deco("Fairy2_4", "Outdoor", "FairyLights", at(48.6, 20, 90, 19)),
	deco("Fairy2_5", "Outdoor", "FairyLights", at(48.6, 30, 90, 19)),
}
builds.D3_TagBoard = { deco("TagBoard", "Decor", "TagBoard", at(-48.6, -10, -90)) }
builds.D3_Lights = {
	deco("StarLamp1", "Outdoor", "StarLamp", at(-22, -4, 0)),
	deco("StarLamp2", "Outdoor", "StarLamp", at(22, -4, 0)),
	deco("StarLamp3", "Outdoor", "StarLamp", at(-42, -20, 0)),
	deco("StarLamp4", "Outdoor", "StarLamp", at(42, -20, 0)),
}
builds.D4_Hay = {
	deco("HayBale1", "Outdoor", "HayBale", at(43.5, -63.5, 0)),
	deco("HayBale2", "Outdoor", "HayBale", at(43.5, -69, 15)),
}
builds.D4_Harness = { deco("HarnessRack", "Decor", "HarnessRack", at(48.6, -66, 90)) }
builds.D4_Lights = {
	deco("Lantern4_1", "Outdoor", "Lantern", at(-48.2, -35, -90, 13)),
	deco("Lantern4_2", "Outdoor", "Lantern", at(-48.2, -55, -90, 13)),
	deco("Lantern4_3", "Outdoor", "Lantern", at(48.2, -35, 90, 13)),
	deco("Lantern4_4", "Outdoor", "Lantern", at(48.2, -55, 90, 13)),
}
builds.D4_Tree = { deco("ChristmasTree", "Outdoor", "ChristmasTree", at(-44, -68, 0)) }

---------------------------------------------------------------- upgradable machines
-- click = "model": ClickDetector "Upgrade" on the whole model (tap the machine).
-- click = "sign": a small upgrade sign is built at `sign` and carries the ClickDetector,
--                 because the model itself has job buttons/piles that must not open the panel.
Layout.UpgradeMachines = {
	Dropper = { pad = "Dropper", model = "Dropper", click = "model" },
	WrapBelt = { pad = "Belt2", model = "Belt2", click = "model" },
	Sorter = { pad = "SortRoom", model = "Sorter", click = "sign", sign = at(9, -4, 180) },
	Loader = { pad = "LoadRoom", model = "Bay_Red", click = "sign", sign = at(-22, -23, 180) },
} :: { [string]: { pad: string, model: string, click: string, sign: CFrame? } }

return Layout
