local H = require("./harness")
local dump = require("./dump")
local R, Ctx, Config, Core = H.roblox, H.Ctx, H.Config, H.Core
local V, CF = R.Vector3.new, R.CFrame
local Layout = H.req({ __path = "/home/user/CV/boat-incremental/src/shared/Layout.luau" })
local s = Ctx.state
s.voyage, s.piece, s.maxPiece = 0, 100, 100
s.cur = { cash = 1e60, fuel = 1e9 }
for _, n in Config.Trees.t1.nodes do if n.row <= n.col then Core.buyNode(s, Ctx.rt, n.id) end end
s.cur = { cash = Core.cashAt(110) * 5, fuel = 700 }
local tilesParts, depth = {}, Layout.tileDepth("t1")
for i, n in Config.Trees.t1.nodes do
	local p = R.Instance.new("Part")
	local x, z = Layout.tile("t1", n.col, n.row)
	-- every other tile is turned a quarter, half or three quarters, as a careless builder might
	local turn = i % 4
	p.Size = turn % 2 == 0 and V(depth, 0.5, Layout.TILE[2]) or V(Layout.TILE[2], 0.5, depth)
	p.CFrame = CF.new(x, 0.25, z) * CF.Angles(0, turn * math.pi / 2, 0)
	p:SetAttribute("Node", n.id) H.tag("TreeTile", p) table.insert(tilesParts, p)
end
local mod = H.req(H.client.Tiles)
mod.start(Ctx)
local machines = {}
for i = 1, 6 do local p = R.Instance.new("Part") p.Size, p.CFrame, p.Transparency = V(8, 11, 7), CF.new(-18, 6, 24 - (i - 1) * 9.6), 0.1 p.CanCollide = true p:SetAttribute("Index", i) H.tag("Machine", p) machines[i] = p end
local belt = R.Instance.new("Part") belt.Size, belt.CFrame = V(7, 0.6, 58), CF.new(-10, 3, 0) H.tag("Conveyor", belt)
for _ = 1, 20 do H.step(0.11) end
local out, bad, looks = {}, 0, {}
for _, p in tilesParts do
	local t = mod.tiles[p]
	looks[t.look] = (looks[t.look] or 0) + 1
	local c = t.pad.CFrame
	-- a Front face is seen with -RightVector to the viewer's right; walking in along -X, right is -Z and "up the page" is -X
	if (c.LookVector - V(0, 1, 0)).Magnitude > 1e-3 or (c.UpVector - V(-1, 0, 0)).Magnitude > 1e-3 or (-c.RightVector - V(0, 0, -1)).Magnitude > 1e-3 then bad += 1 end
	if math.abs(t.pad.Size.X - Layout.TILE[2]) > 0.01 or math.abs(t.pad.Size.Y - depth) > 0.01 or math.abs(c.Position.Y - 0.56) > 0.02 then bad += 1 end
	local col = p.Color
	table.insert(out, { row = t.node.row, z = c.Position.Z, name = t.node.id .. " " .. t.look, w = t.pad.Size.X * 28, h = t.pad.Size.Y * 28, bg = string.format("rgb(%d,%d,%d)", col.R * 255, col.G * 255, col.B * 255), tree = dump(t.gui) })
end
-- as seen from above by someone at the door: last row at the top, +z on the left
table.sort(out, function(a, b) if a.row ~= b.row then return a.row > b.row end return a.z > b.z end)
H.write("tiles.json", H.json(out))
print("looks", H.json(looks), "orientation problems", bad)
local function show() local t = {} for i, p in machines do t[i] = string.format("%.2f%s", p.Transparency, p.CanCollide and "C" or "-") end print("machines", table.concat(t, " "), "sweets", #mod.belts[belt].sweets) end
show()
s.piece = 800 s.lv.machines = 2 Ctx.fire("ev:upgrade", "machines") Ctx.fire("state", s) Ctx.rt.dirty = true
H.step(0.1) show()
local a = mod.belts[belt].sweets[3].CFrame.Position H.step(0.1) local b = mod.belts[belt].sweets[3].CFrame.Position
print("sweet moved", b - a, "(machine 1 is at z=24, 6 at z=-24: must be -z)")
s.lv.machines = nil Ctx.fire("state", s) show()
-- buy a tile
local before = {} for _, p in tilesParts do if mod.tiles[p].look == "ready" then before = p break end end
local id = mod.tiles[before].node.id s.tree[id] = true Ctx.fire("ev:node", id) Ctx.fire("state", s) for _ = 1, 4 do H.step(0.11) end
print("bought", id, mod.tiles[before].look)
-- stream out everything
for _, p in tilesParts do H.untag("TreeTile", p) end H.untag("Conveyor", belt) for _, p in machines do H.untag("Machine", p) end
for _ = 1, 20 do H.step(0.2) end
print("left in client folder", #H.ws:FindFirstChild("ClientTiles"):GetChildren(), "labels", #H.playerGui:FindFirstChild("TileLabels"):GetChildren(), "errors", #H.errors)
