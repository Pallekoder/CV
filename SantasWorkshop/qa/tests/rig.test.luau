-- Plain-Luau tests for the pure part of Shared/Rig.luau (gameplay). Run: bash tools/test.sh
local Rig = require("../../src/ReplicatedStorage/Shared/Rig")

local fails = 0
local function check(cond: boolean, msg: string)
	if not cond then
		fails += 1
		print("FAIL: " .. msg)
	end
end

local function finitePose(p: { [string]: { number } }, label: string)
	local n = 0
	for k, e in p do
		n += 1
		for i = 1, 6 do
			local v = e[i] or 0
			check(v == v and v > -10 and v < 10, label .. " " .. k .. "[" .. i .. "] finite and sane")
		end
		for i = 1, 3 do
			check(math.abs(e[i] or 0) <= math.pi, label .. " " .. k .. " rotation within +-pi")
		end
	end
	check(n > 0, label .. " has joints")
end

local elfJoints = { "Neck", "ShoulderL", "ShoulderR", "HipL", "HipR" }
local deerJoints = { "Neck", "HipFL", "HipFR", "HipBL", "HipBR", "TailBase" }

local anims = {
	{ "Elf", "idle" },
	{ "Elf", "walk" },
	{ "Elf", "tap" },
	{ "Elf", "work:turn" },
	{ "Elf", "work:wrap" },
	{ "Elf", "work:sort" },
	{ "Elf", "work:load" },
	{ "Elf", "cheer" },
	{ "Reindeer", "idle" },
	{ "Reindeer", "trot" },
	{ "Reindeer", "fly" },
	{ "Repairer", "idle" },
	{ "Repairer", "strike" },
}

for _, a in anims do
	for t = 0, 3, 0.07 do
		finitePose(Rig.pose(a[1], a[2], t, 1.3, 1.25), a[1] .. "/" .. a[2] .. "@" .. t)
	end
end

-- every elf pose drives all five joints, every reindeer pose all six
for _, a in anims do
	local p = Rig.pose(a[1], a[2], 0.5, 0, 1)
	local need = if a[1] == "Elf" then elfJoints elseif a[1] == "Reindeer" then deerJoints else { "Arm1", "Arm2" }
	for _, j in need do
		check(p[j] ~= nil, a[1] .. "/" .. a[2] .. " drives " .. j)
	end
end

-- walk: legs swing opposite each other, arms opposite their legs
do
	local p = Rig.pose("Elf", "walk", 0.1, 0)
	check(p.HipL[1] * p.HipR[1] < 0, "legs opposite")
	check(p.HipL[1] * p.ShoulderL[1] < 0, "left arm opposite left leg")
end

-- trot: diagonal pairs in phase
do
	local p = Rig.pose("Reindeer", "trot", 0.1, 0)
	check(math.abs(p.HipFL[1] - p.HipBR[1]) < 1e-9, "FL with BR")
	check(math.abs(p.HipFR[1] - p.HipBL[1]) < 1e-9, "FR with BL")
	check(p.HipFL[1] * p.HipFR[1] < 0, "front legs opposite")
end

-- work cycles are periodic at the given rate
do
	for _, job in { "turn", "wrap", "sort", "load" } do
		local rate = 1 / 1.6
		local a = Rig.pose("Elf", "work:" .. job, 0.3, 0, rate)
		local b = Rig.pose("Elf", "work:" .. job, 0.3 + 1 / rate, 0, rate)
		for k, e in a do
			for i = 1, 6 do
				check(math.abs((e[i] or 0) - (b[k][i] or 0)) < 1e-6, job .. " periodic " .. k)
			end
		end
	end
end

-- the repairer strike raises, slams below rest, and returns to rest
do
	local up = Rig.pose("Repairer", "strike", Rig.StrikeTime * 0.44, 0)
	local hit = Rig.pose("Repairer", "strike", Rig.StrikeTime * 0.58, 0)
	local done = Rig.pose("Repairer", "strike", Rig.StrikeTime, 0)
	-- art meta: joints turn about Z; +Z lowers the hammer (strikeDeg Shoulder 9.5, Elbow -3.25)
	check(up.Arm1[3] < -0.2 and up.Arm1[1] == 0, "arm winds up (lifts) about Z only")
	check(math.abs(hit.Arm1[3] - math.rad(9.5)) < 1e-3, "shoulder at the artist's strike angle")
	check(math.abs(hit.Arm2[3] - math.rad(-3.25)) < 1e-3, "elbow at the artist's strike angle")
	check(math.abs(done.Arm1[3]) < 1e-6 and math.abs(done.Arm2[3]) < 1e-6, "arm back at rest")
	-- the hammer is down around StationService's HIT_DELAY (0.3 s)
	local at = Rig.pose("Repairer", "strike", 0.33, 0)
	check(at.Arm1[3] > 0.1, "hammer down near 0.33 s")
	local idle = Rig.pose("Repairer", "idle", 1.3, 0)
	check(math.abs(idle.Arm1[3]) < 0.02, "idle stays near rest")
end

-- unknown names fall back to idle instead of erroring
do
	local p = Rig.pose("Elf", "work:juggle", 1)
	check(p.Neck ~= nil, "unknown work anim falls back")
	local q = Rig.pose("Snowman", "idle", 1)
	check(q.Neck ~= nil, "unknown kind falls back to elf")
end

-- blend
do
	local a = { X = { 0, 0, 0, 0, 0, 0 } }
	local b = { X = { 1, 2, 3, 0, 1, 0 }, Y = { 1, 0, 0 } }
	local m = Rig.blend(a, b, 0.5)
	check(math.abs(m.X[1] - 0.5) < 1e-9 and math.abs(m.X[5] - 0.5) < 1e-9, "blend halfway")
	check(math.abs(m.Y[1] - 0.5) < 1e-9, "blend missing key from rest")
	local s1, s2 = Rig.seedFrom("ElfA"), Rig.seedFrom("ElfB")
	check(s1 ~= s2 and s1 >= 0 and s1 < math.pi * 2, "seeds differ and are angles")
end

if fails > 0 then
	error(fails .. " rig checks failed")
end
print("rig: all checks passed")
