--!strict
-- Built-in engine sounds only, so nothing has to be uploaded. Music is a slow generated tune that changes key per region.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Core = require(Shared:WaitForChild("Core")) :: any
local Ui = require(script.Parent:WaitForChild("Ui")) :: any

local Sounds = {}

-- name -> file, volume, pitch, shortest gap between two plays
local LIST: { [string]: { any } } = {
	splash = { "impact_water.mp3", 0.35, 1.15, 0.12 },
	tick = { "clickfast.wav", 0.35, 1, 0.04 },
	coin = { "electronicpingshort.wav", 0.3, 1.5, 0.06 },
	gold = { "electronicpingshort.wav", 0.5, 2, 0.06 },
	buy = { "electronicpingshort.wav", 0.4, 1.1, 0.05 },
	dig = { "collide.wav", 0.18, 0.8, 0.3 },
	pop = { "snap.mp3", 0.35, 1.2, 0.08 },
	whoosh = { "swoosh.wav", 0.35, 1, 0.1 },
	slash = { "swordslash.wav", 0.3, 1.1, 0.09 },
	warn = { "electronicpingshort.wav", 0.35, 0.6, 0.15 },
	boom = { "bass.wav", 0.6, 0.7, 0.1 },
	hurt = { "splat.wav", 0.6, 0.8, 0.2 },
	fanfare = { "victory.wav", 0.5, 1, 1 },
	lose = { "bass.wav", 0.6, 0.45, 0.5 },
	flash = { "flashbulb.wav", 0.4, 1, 0.2 },
}
local SCALES = { -- semitones; one mood per region
	{ -12, -5, -2, 0, 3, 5, 7 }, { -10, -5, -3, 2, 4, 5, 9 }, { -12, -8, -5, 0, 2, 4, 7 }, { -9, -5, 0, 2, 3, 7, 10 },
	{ -10, -7, -5, 0, 2, 5, 7 }, { -12, -11, -7, -4, 0, 1, 5 }, { -7, -5, 0, 2, 4, 7, 9 }, { -12, -9, -6, 0, 3, 6, 8 },
}

local sfx: any, music: any
local pools: { [string]: { list: { any }, next: number, last: number } } = {}

function Sounds.play(name: string, pitch: number?, volume: number?)
	local d, pool = LIST[name], pools[name]
	if not d or not pool or sfx.Volume <= 0 then
		return
	end
	local now = os.clock()
	if now - pool.last < d[4] then
		return
	end
	pool.last = now
	local s = pool.list[pool.next]
	pool.next = pool.next % #pool.list + 1
	s.PlaybackSpeed = d[3] * (pitch or 1)
	s.Volume = d[2] * (volume or 1)
	s:Play()
end

function Sounds.start(Ctx: any)
	sfx = Ui.make("SoundGroup", { Name = "BoatSfx", Volume = 1, Parent = SoundService })
	music = Ui.make("SoundGroup", { Name = "BoatMusic", Volume = 0.5, Parent = SoundService })
	Ui.make("ReverbSoundEffect", { DecayTime = 3, WetLevel = -4, DryLevel = -8, Parent = music })
	Ui.make("EqualizerSoundEffect", { HighGain = -18, MidGain = -5, LowGain = 2, Parent = music })
	local function sound(file: string, group: any): any
		return Ui.make("Sound", { SoundId = "rbxasset://sounds/" .. file, SoundGroup = group, Parent = group })
	end
	for name, d in LIST do
		local list = {}
		for i = 1, 3 do
			list[i] = sound(d[1], sfx)
		end
		pools[name] = { list = list, next = 1, last = 0 }
	end

	local function volumes()
		local set = Ctx.state.set
		sfx.Volume = if set.sound then 1 else 0
		music.Volume = if set.music then 0.5 else 0
	end
	volumes()
	Ctx.on("state", volumes)

	local on = Ctx.on
	on("ev:passage", function(n)
		Sounds.play("splash", 0.95 + (n % 8) * 0.04, 0.7)
	end)
	-- plain events: event -> sound, pitch
	for kind, d in {
		pieces = { "gold", 0.8 }, room = { "fanfare", 1 }, upgrade = { "buy", 1 }, node = { "buy", 1.3 }, poster = { "fanfare", 1.2 },
		ware = { "buy", 0.8 }, gift = { "fanfare", 1.3 }, mile = { "gold", 0.9 }, potion = { "pop", 0.7 }, find = { "gold", 0.7 },
		shiny = { "flash", 1 }, pearls = { "gold", 1.2 }, voyage = { "fanfare", 0.8 }, rite = { "fanfare", 0.65 }, finale = { "fanfare", 0.9 },
		gateOpen = { "fanfare", 0.9 }, fightStart = { "boom", 0.8 }, hazard = { "warn", 1 }, hurt = { "hurt", 1 },
	} :: { [string]: { any } } do
		on("ev:" .. kind, function()
			Sounds.play(d[1], d[2])
		end)
	end
	on("ev:salvage", function()
		Sounds.play("dig", 0.9 + math.random() * 0.3)
	end)
	on("ev:catch", function(e)
		Sounds.play("splash", 1.3 + e.fish * 0.05, 0.6)
	end)
	on("ev:pickup", function(e)
		Sounds.play(if e.gold then "gold" else "coin", 0.9 + math.random() * 0.25)
	end)
	on("ev:rank", function(e)
		Sounds.play(if e.new then "fanfare" else "tick", if e.new then 1.15 else 1)
	end)
	on("ev:fightEnd", function(e)
		Sounds.play(if e.won then "fanfare" else "lose")
	end)

	-- every button in the game clicks, whoever made it
	local gui = Ctx.player:WaitForChild("PlayerGui")
	local function click(i: any)
		if i:IsA("GuiButton") then
			i.Activated:Connect(function()
				Sounds.play("tick")
			end)
		end
	end
	gui.DescendantAdded:Connect(click)
	for _, i in gui:GetDescendants() do
		click(i)
	end

	-- the tune: a wandering line over a low drone; quicker while a guardian is awake
	local voices, bass = {}, sound("bass.wav", music)
	for i = 1, 8 do
		voices[i] = sound("electronicpingshort.wav", music)
	end
	task.spawn(function()
		local step, at, voice = 0, 4, 1
		while true do
			local fight = Ctx.lite.fight ~= nil
			task.wait(if fight then 0.24 else 0.52)
			if music.Volume <= 0 then
				continue
			end
			step += 1
			local scale = SCALES[Core.regionOf(math.max(1, math.floor(Ctx.where().piece)))]
			if step % 8 == 1 then
				bass.PlaybackSpeed = 0.5 * 2 ^ (scale[if step % 32 < 16 then 1 else 2] / 12 + 1)
				bass.Volume = if fight then 0.35 else 0.16
				bass:Play()
			end
			if fight or step % 8 == 1 or math.random() < 0.55 then
				at = math.clamp(at + math.random(-2, 2), 1, #scale)
				local s = voices[voice]
				voice = voice % #voices + 1
				s.PlaybackSpeed = 0.55 * 2 ^ (scale[at] / 12)
				s.Volume = 0.12 + math.random() * 0.06
				s:Play()
			end
		end
	end)
end

return Sounds
