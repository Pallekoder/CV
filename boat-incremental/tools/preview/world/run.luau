-- builds the world headless with stubs, tests it, dumps parts.json
local fs = require("@lune/fs"); local roblox = require("@lune/roblox"); local luau = require("@lune/luau"); local net = require("@lune/serde")
local ROOT = "/home/user/CV/boat-incremental/src/"
local Config = require("../../../../../../home/user/CV/boat-incremental/src/shared/Config")
local Layout = require("../../../../../../home/user/CV/boat-incremental/src/shared/Layout")
local fills = {}
local terrain = {}
function terrain.FillBlock(_, cf, size, mat) table.insert(fills, { cf, size, mat }) end
local lighting = roblox.Instance.new("Folder") -- Lighting is a service; plain table below
lighting = {}
local mods = { Config = Config, Layout = Layout }
local env
local function node(name) return setmetatable({ __mod = name }, { __index = function(_, k)
	if k == "WaitForChild" then return function(_, n) return node(n) end end
	if k == "Parent" then return node("parent") end end }) end
local function load(path)
	return luau.load(fs.readFile(path), { debugName = path, environment = env, injectGlobals = true })()
end
env = { game = { GetService = function(_, n) return if n == "Lighting" then lighting else node(n) end }, workspace = { Terrain = terrain }, script = node("script"),
	Instance = roblox.Instance, Vector3 = roblox.Vector3, CFrame = roblox.CFrame, Color3 = roblox.Color3, Enum = roblox.Enum,
	require = function(m) return mods[m.__mod] or load(ROOT .. "server/" .. m.__mod .. ".luau") end }
local World = load(ROOT .. "server/World.luau")
local top = roblox.Instance.new("Folder")
local t0 = os.clock(); World.build(top); print(("built in %.2fs"):format(os.clock() - t0))
local world = top:FindFirstChild("World")
local fails, checks = 0, 0
local function ok(c, msg) checks += 1; if not c then fails += 1; if fails < 60 then print("FAIL", msg) end end end

local parts, byFolder, byTag = {}, {}, {}
for _, f in world:GetChildren() do
	for _, p in f:GetDescendants() do
		if p:IsA("BasePart") then
			table.insert(parts, p); byFolder[f.Name] = (byFolder[f.Name] or 0) + 1
			ok(p.Anchored, "unanchored " .. f.Name)
			local s, q = p.Size, p.CFrame.Position
			ok(s.X >= 0.04 and s.Y >= 0.04 and s.Z >= 0.04, `tiny part {s} in {f.Name}`)
			ok(q.X == q.X and math.abs(q.X) < 600, `bad pos {q} {s} {f.Name}`)
			for _, t in p:GetTags() do byTag[t] = byTag[t] or {}; table.insert(byTag[t], { p = p, f = f.Name }) end
		end
	end
end
print(#parts, "parts; lights", (function() local n = 0 for _, d in world:GetDescendants() do if d:IsA("PointLight") then n += 1 end end return n end)())
ok(#parts < 9000, "over budget")
local sum, nr, mx = 0, 0, 0
for k, n in byFolder do if k:sub(1, 5) == "Room_" then sum += n; nr += 1; mx = math.max(mx, n) else print("  ", k, n) end end
print(("   rooms %d, avg %.0f, max %d"):format(nr, sum / nr, mx))
for t, l in byTag do print("  tag", t, #l) end
-- world AABB half extents
local function half(p)
	local s, c = p.Size / 2, p.CFrame
	local r, u, l = c.RightVector, c.UpVector, c.LookVector
	return roblox.Vector3.new(
		math.abs(r.X) * s.X + math.abs(u.X) * s.Y + math.abs(l.X) * s.Z,
		math.abs(r.Y) * s.X + math.abs(u.Y) * s.Y + math.abs(l.Y) * s.Z,
		math.abs(r.Z) * s.X + math.abs(u.Z) * s.Y + math.abs(l.Z) * s.Z)
end
local function overlap(p, lo, hi) local q, h = p.CFrame.Position, half(p)
	return q.X + h.X > lo.X and q.X - h.X < hi.X and q.Y + h.Y > lo.Y and q.Y - h.Y < hi.Y and q.Z + h.Z > lo.Z and q.Z - h.Z < hi.Z end
local V = roblox.Vector3.new

-- contract
local boards = {}
for _, e in byTag.Board do
	local p = e.p; local room, kind, arg = p:GetAttribute("Room"), p:GetAttribute("Kind"), p:GetAttribute("Arg")
	boards[room] = boards[room] or {}
	table.insert(boards[room], { p = p, kind = kind, arg = arg })
	if kind ~= "sign" then
		ok(p.Size.X >= 16 and p.Size.X <= 24 and p.Size.Y >= 10 and p.Size.Y <= 14, `{room} {kind} size {p.Size}`)
		if room ~= "home" then
			local cx, cz = Layout.roomCenter(room)
			local to = V(cx, p.CFrame.Position.Y, cz) - p.CFrame.Position
			ok(p.CFrame.LookVector:Dot(to.Unit) > 0.6, `{room} {kind} faces away`)
			local loc = Layout.locate(p.CFrame.Position.X, 5, p.CFrame.Position.Z)
			ok(loc.room == room, `{room} {kind} outside its room`)
		end
	end
	ok(math.abs(p.CFrame.UpVector.Y - 1) < 1e-3, "tilted board")
end
local function has(room, kind, arg, n)
	local c = 0
	for _, b in boards[room] or {} do if b.kind == kind and (arg == nil or b.arg == arg) then c += 1 end end
	ok(c == (n or 1), `{room} needs {n or 1} {kind} {arg or ""}, has {c}`)
end
local perRoom = {}
for t, l in byTag do for _, e in l do perRoom[e.f] = perRoom[e.f] or {}; perRoom[e.f][t] = (perRoom[e.f][t] or 0) + 1 end end
local total = 0
for _, r in Config.Rooms do
	local id = r.id
	local want = 1
	local function w(k, a) has(id, k, a); want += 1 end
	if r.kind == "home" then for _, a in { "cash", "passages", "rolls", "time" } do w("leader", a) end
	else
		has(id, "sign", r.name, if r.kind == "tree" then 2 else 1)
		local rows = {}; if r.tree then for _, n in Config.Trees[r.tree].nodes do if n.piece and n.row > 1 then rows[n.row] = n.piece end end end
		for _, pc in rows do w("sign", `REACH PASSAGE {pc}`) end
		if r.kind == "tree" then want += 1 end
		local cx, cz = Layout.roomCenter(id)
		-- doorway clear, straight through to 8 studs in, and in front on the boardwalk
		for _, p in parts do
			if p.CanCollide and not p:HasTag("RoomDoor") then
				ok(not overlap(p, V(cx + 34 - 10, 0.6, cz - 7), V(cx + 34 + 11, 13, cz + 7)), `{id} doorway blocked by {p.Size} at {p.CFrame.Position - V(cx, 0, cz)}`)
			end
		end
		local d = 0
		for _, e in byTag.RoomDoor do if e.p:GetAttribute("Room") == id then d += 1; ok(half(e.p).Z * 2 >= 14, "door narrow") end end
		ok(d == 1, id .. " doors " .. d)
	end
	if r.board then w("upgrades") end
	if r.zone then w("zoneTable", r.zone); w("zoneBuffs", r.zone); w("zoneUpgrades", r.zone) end
	if r.pool then w("ranks", r.pool); ok(perRoom["Room_" .. id].RankMachine == 1, id .. " machine") end
	if r.stock then w("merchant", r.stock) end
	if r.hall then for _, p in Config.Halls[r.hall] do w("poster", p.id) end end
	if r.boss then w("boss", r.boss) end
	if r.kind == "boss" then w("voyage") end
	if id == "fishing" then w("fish") elseif id == "pearls" then w("pearls") elseif id == "echo" then w("rite") elseif id == "forge" then w("forge") elseif id == "factory" then w("works") end
	ok(#boards[id] == want, `{id} has {#boards[id]} boards, expected {want}`)
	-- boards: pairwise clearance, nothing in front
	for i, a in boards[id] do
		local ha, pa = half(a.p), a.p.CFrame.Position
		for j = i + 1, #boards[id] do ok(not overlap(boards[id][j].p, pa - ha - V(0.6, 0.2, 0.6), pa + ha + V(0.6, 0.2, 0.6)), `{id} boards {a.kind}/{boards[id][j].kind} overlap`) end
		-- view: rays from 16 studs in front at head height
		local hits, n = {}, 0
		for u = -2, 2 do for v = -1, 1 do
			n += 1
			local target = (a.p.CFrame * roblox.CFrame.new(u * a.p.Size.X * 0.23, v * a.p.Size.Y * 0.4, -0.25)).Position
			local eye = pa + a.p.CFrame.LookVector * 16; eye = V(eye.X, if a.kind == "sign" then math.max(pa.Y - 6, 4) else 6.5, eye.Z)
			for _, p in world:FindFirstChild(if id == "home" then "Home" else "Room_" .. id):GetDescendants() do
				if p:IsA("BasePart") and p ~= a.p and p.Transparency < 0.5 then
					local o, d = p.CFrame:PointToObjectSpace(eye), p.CFrame:VectorToObjectSpace(target - eye)
					local tmin, tmax = 0, 1
					for _, ax in { "X", "Y", "Z" } do
						local h = p.Size[ax] / 2
						if math.abs(d[ax]) < 1e-9 then if math.abs(o[ax]) > h then tmin = 2 end
						else local t1, t2 = (-h - o[ax]) / d[ax], (h - o[ax]) / d[ax]; if t1 > t2 then t1, t2 = t2, t1 end; tmin = math.max(tmin, t1); tmax = math.min(tmax, t2) end
					end
					if tmin <= tmax then hits[p] = (hits[p] or 0) + 1 end
				end
			end
		end end
		for p, h in hits do ok(h <= 1, `{id} {a.kind} view blocked {h}/{n} by {p.Size} {p.Name} at {p.CFrame.Position - V(Layout.ROOM_CX, 0, Layout.z(r.piece))}`) end
	end
	if r.kind == "boss" or r.kind == "den" then
		local cx, cz = Layout.roomCenter(id)
		for _, p in parts do
			local q, h = p.CFrame.Position, half(p)
			local dx, dz = math.max(0, math.abs(q.X - cx) - h.X), math.max(0, math.abs(q.Z - cz) - h.Z)
			if q.Y + h.Y > 0.6 and q.Y - h.Y < 16 and dx * dx + dz * dz < 900 then ok(false, `{id} arena obstacle {p.Size} at {q - V(cx, 0, cz)}`) end
		end
	end
end
-- indices
local function idx(t, n) local seen = {}; for _, e in byTag[t] or {} do seen[e.p:GetAttribute("Index")] = true end; local c = 0; for i = 1, n do if seen[i] then c += 1 end end; ok(c == n and #(byTag[t] or {}) == n, t .. " count") end
idx("Machine", 6); idx("Tower", 8); idx("Wreck", 25); ok(#byTag.Conveyor == 1, "conveyor")
local nn = 0; for _ in Config.NodeById do nn += 1 end
ok(#byTag.TreeTile == nn, "tiles"); ok(#byTag.RegionGate == 7, "gates"); ok(#byTag.RoomDoor == 46, "doors")
for _, e in byTag.TreeTile do
	local n = Config.NodeById[e.p:GetAttribute("Node")]; local x, z = Layout.tile(n.tree, n.col, n.row)
	local rid; for _, r in Config.Rooms do if r.tree == n.tree then rid = r.id end end
	local cx, cz = Layout.roomCenter(rid); ok((e.p.CFrame.Position - V(cx + x, 0.25, cz + z)).Magnitude < 0.01, "tile misplaced")
end
-- boardwalk (|x|<6, y 0.3..12) and boat lane (13 either side, y -2..46) free of static parts, all 1010 pieces
for _, p in parts do
	if p:HasTag("RegionGate") or p:HasTag("RoomDoor") then continue end
	local q, h = p.CFrame.Position, half(p)
	if q.X - h.X > 60 or q.X + h.X < -8 then continue end
	local z0 = Layout.z(0.5)
	local pc = p.CFrame
	for i = 0, 12 do -- sample walk points inside the part's z range
		local z = q.Z - h.Z + 2 * h.Z * i / 12
		if z < z0 and z > Layout.z(1010) then
			local piece = Layout.pieceAt(z); local sx = Layout.sway(piece)
			for _, spec in { { -5.9, 5.9, { 0.4, 4, 8, 12 }, "walk" }, { 15, 41, { -2, 5, 15, 30, 45 }, "lane" } } do
				for k = 0, 8 do for _, y in spec[3] do
					local lp = pc:PointToObjectSpace(V(sx + spec[1] + (spec[2] - spec[1]) * k / 8, y, z)); local s = p.Size / 2
					if math.abs(lp.X) < s.X and math.abs(lp.Y) < s.Y and math.abs(lp.Z) < s.Z then ok(false, `{spec[4]} blocked at {piece} y{y} k{k} lx{lp.X} lz{lp.Z} c{q.X} sx{sx} by {p.Size} in {p:GetFullName()}`) end
				end end
			end
		end
	end
end
-- ground under rooms, home and finale
local function ground(x, z) for _, p in parts do if p.CanCollide and overlap(p, V(x - 0.1, -1.7, z - 0.1), V(x + 0.1, 0.6, z + 0.1)) then return true end end return false end
for z = 39, -1, -4 do for x = -5, 5, 5 do ok(ground(x, z), `home hole {x} {z}`) end end
for z = -8082, -8128, -4 do ok(ground(0, z), `finale hole {z}`) end
for _, id in { "fishing", "pearls", "office" } do local cx, cz = Layout.roomCenter(id)
	for dx = -31, 33, 8 do for dz = -32, 32, 8 do ok(ground(cx + dx, cz + dz), `{id} hole {dx} {dz}`) end end end
for _, f in fills do ok(f[2].X * f[2].Y * f[2].Z / 64 < 4194304, "fill too big") end
print(#fills, "terrain fills;", checks, "checks,", fails, "failures")

local out = {}
for _, p in parts do
	local c = { p.CFrame:GetComponents() }
	local tags = p:GetTags()
	table.insert(out, { s = { p.Size.X, p.Size.Y, p.Size.Z }, c = c, k = { p.Color.R, p.Color.G, p.Color.B }, m = p.Material.Name, t = p.Transparency,
		h = if p.ClassName == "WedgePart" then "Wedge" elseif p:IsA("Part") and p.ClassName == "Part" then p.Shape.Name else "Block", g = tags[1], sh = p.CastShadow,
		kind = p:GetAttribute("Kind"), arg = p:GetAttribute("Arg"), room = p:GetAttribute("Room"), f = p:GetFullName() })
end
local sway = {}; for i = 0, 1010 do sway[i + 1] = Layout.sway(i) end
fs.writeFile("parts.json", net.encode("json", { parts = out, sway = sway, regions = Config.Regions, rooms = Config.Rooms }))
