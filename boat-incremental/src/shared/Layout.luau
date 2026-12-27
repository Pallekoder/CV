--!strict
-- Where things are in the world. Pure numbers, shared by the world builder, server and client.
-- The canal runs along -Z. Facing down the canal, rooms are on the left (-X), boat and open water on the right (+X).
local Config = require("./Config")

local Layout = {}
Layout.FLOOR = 0 -- top of docks and room floors
Layout.WATER = -3 -- water surface
Layout.WALK_X = 0 -- centre of the boardwalk, before sway
Layout.WALK_W = 12
Layout.BOAT_X = 28 -- boat lane, before sway
Layout.CANAL_FROM = 6 -- open water starts here
Layout.CANAL_TO = 96 -- far bank
Layout.WALL_X = -6 -- room doors and the left cliff face
Layout.ROOM_CX = -6 - Config.ROOM_X / 2

local rooms = Config.Rooms
-- Sideways sway of the route: gentle bends between rooms, dead straight beside them.
function Layout.sway(piece: number): number
	for i = 1, #rooms - 1 do
		local a, b = rooms[i].piece + 5.5, rooms[i + 1].piece - 5.5
		if piece >= a and piece <= b then
			local amp = math.min(14, (b - a) * 0.9)
			return amp * math.sin(math.pi * (piece - a) / (b - a)) ^ 2
		end
	end
	return 0
end

function Layout.z(piece: number): number
	return -piece * Config.PIECE
end

-- Heading along the canal at a piece, as a unit (x, z).
function Layout.dir(piece: number): (number, number)
	local dx = Layout.sway(piece + 0.5) - Layout.sway(piece - 0.5)
	local len = math.sqrt(dx * dx + Config.PIECE ^ 2)
	return dx / len, -Config.PIECE / len
end

function Layout.pieceAt(z: number): number
	return -z / Config.PIECE
end

function Layout.roomCenter(id: string): (number, number)
	local r = Config.RoomById[id]
	return Layout.ROOM_CX, Layout.z(r.piece)
end

-- World x,y,z -> which room (if any) and room-local coordinates.
function Layout.locate(x: number, y: number, z: number): { room: string?, x: number, z: number, y: number, piece: number }
	local piece = Layout.pieceAt(z)
	local out = { room = nil :: string?, x = 0, z = 0, y = y - Layout.FLOOR, piece = piece }
	if x < Layout.WALL_X + 1 then
		for _, r in rooms do
			local lz = z - Layout.z(r.piece)
			if math.abs(lz) <= Config.ROOM_Z / 2 then
				local lx = x - Layout.ROOM_CX
				if math.abs(lx) <= Config.ROOM_X / 2 + 1 then
					out.room, out.x, out.z = r.id, lx, lz
				end
				break
			end
		end
	end
	return out
end

-- Spawn/teleport point just outside a room's door, on the boardwalk.
function Layout.dock(id: string): (number, number, number)
	return Layout.WALK_X, Layout.FLOOR + 4, Layout.z(Config.RoomById[id].piece)
end

-- Tree tiles, room-local. Columns run across z, rows go from the door (+x) to the back (-x).
Layout.TILE = { 9.5, 13 } -- x size, z size
function Layout.tile(tree: string, col: number, row: number): (number, number)
	local rows = Config.Trees[tree].rows
	local step = math.min(11, 56 / rows)
	return 24 - (row - 1) * step, (col - 2) * 17
end
function Layout.tileDepth(tree: string): number
	return math.min(9.5, 56 / Config.Trees[tree].rows - 1.2)
end

return Layout
