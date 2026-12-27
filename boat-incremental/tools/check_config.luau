-- Structural checks on the config: every reference resolves and the layout is sane.
local C = require("../src/shared/Config")
local errs = {}
local function ok(c, m) if not c then table.insert(errs, m) end end
local last = -99
for _, r in C.Rooms do
	ok(r.piece == 0 or r.piece - last >= 10, "rooms overlap at " .. r.id)
	last = r.piece
	local reg = C.Regions[r.region]
	ok(r.piece == 0 or (r.piece >= reg.from + 5 and r.piece <= reg.to - 5), r.id .. " outside its region")
	for _, b in r.board or {} do ok(C.Upgrades[b], "missing upgrade " .. b) end
	if r.zone then ok(C.Zones[r.zone], "missing zone " .. r.zone) end
	if r.tree then ok(C.Trees[r.tree], "missing tree " .. r.tree) end
	if r.pool then ok(C.Pools[r.pool], "missing pool " .. r.pool) end
	if r.boss then ok(C.Bosses[r.boss], "missing boss " .. r.boss) end
	if r.stock then ok(C.Stocks[r.stock], "missing stock " .. r.stock) end
	if r.hall then ok(C.Halls[r.hall], "missing hall " .. r.hall) end
	if r.kind == "field" then ok(C.Fields[r.id], "missing field " .. r.id) end
end
for id, u in C.Upgrades do ok(C.StatBase[u.stat] ~= nil, id .. " unknown stat " .. u.stat); ok(C.Currencies[u.cur], id .. " cur") end
local n, cash = 0, 0
for id, x in C.NodeById do n += 1; if x.stat == "cash" then cash += 1 end; ok(C.StatBase[x.stat] ~= nil, id .. " stat " .. x.stat); ok(C.Currencies[x.cur], id .. " cur") end
for _, z in C.ZoneOrder do ok(#C.Zones[z].items == 10, z .. " items") end
for i, reg in C.Regions do ok(i == 1 or C.Regions[i - 1].to + 1 == reg.from, "region gap") end
ok(C.Regions[8].to == C.TOTAL, "total")
print(#C.Rooms, "rooms", n, "tiles", cash, "cash tiles", #C.Miles, "milestones")
for _, e in errs do print("ERR", e) end
assert(#errs == 0, "config errors")
