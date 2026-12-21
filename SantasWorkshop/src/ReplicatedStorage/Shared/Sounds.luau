--!strict
-- Sounds (gameplay): every sound id in one place, as top-level keys (Sounds.Click,
-- Sounds.Bells...), which is also how UITheme.sound(name) reads them.
-- Ids stay "" until M2 (uploads on the PC). Sounds.play skips "" silently, so code
-- can call it everywhere now. A bare number string becomes rbxassetid://<n>.
-- Volumes stay quiet (about 0.3) per the feel rules.

local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")

local Sounds = {
	-- world (played by the server at a part, so every player nearby hears it)
	Click = "", -- toy locks into place after a turn
	Pop = "", -- something rises out of the snow
	Chime = "", -- pad bought
	Ching = "", -- coin payout
	Rustle = "", -- wrapping paper folds
	Tape = "", -- tape seal
	Bow = "", -- ribbon pops on
	Clunk = "", -- sorter sends a gift down a chute
	Bonk = "", -- wrong chute
	Whoosh = "", -- gift arcs into a sleigh / through a tube
	Bells = "", -- sleigh bells (full sleigh, takeoff)
	Snort = "", -- reindeer
	Hammer = "", -- repairer strike
	Scan = "", -- damage checker beep
	Alarm = "", -- damaged toy flagged
	Magic = "", -- magic burst
	Door = "", -- elf door / big doors
	FootTap = "", -- idle elf tapping its foot
	BeltHum = "", -- conveyor loop
	-- ending / UI (played on the client)
	Music = "", -- ending swell
	Fanfare = "", -- title card
	Error = "", -- UI: refused press, warn toasts
	Step = "", -- UI: wrap step button
	UIClick = "", -- UI: button press (UITheme)
	Toast = "", -- UI: toast blip
	Objective = "", -- UI: new objective line
}

-- Overall volume and per-sound multipliers.
local VOLUME = 0.3
local GAIN: { [string]: number } = {
	Bells = 1.2,
	Music = 1.6,
	FootTap = 0.5,
	Scan = 0.6,
	BeltHum = 0.4,
}

export type PlayOpts = { volume: number?, speed: number?, looped: boolean? }

local function idFor(name: string): string?
	local id = (Sounds :: any)[name]
	if type(id) ~= "string" or id == "" then
		return nil
	end
	if string.match(id, "^%d+$") then
		return "rbxassetid://" .. id
	end
	return id
end

local api = {}

function api.has(name: string): boolean
	return idFor(name) ~= nil
end

-- Play a sound. `at` may be a BasePart/Attachment (3D, parented there), a Vector3
-- (3D, at a temporary attachment), or nil (2D, client UI). Returns the Sound or nil.
function api.play(name: string, at: (Instance | Vector3)?, opts: PlayOpts?): Sound?
	local id = idFor(name)
	if not id then
		return nil
	end
	local o: PlayOpts = opts or {}
	local s = Instance.new("Sound")
	s.Name = "SFX_" .. name
	s.SoundId = id
	s.Volume = (o.volume or VOLUME) * (GAIN[name] or 1)
	s.PlaybackSpeed = o.speed or 1
	s.Looped = o.looped == true
	s.RollOffMaxDistance = 120
	local holder: Instance? = nil
	if typeof(at) == "Vector3" then
		local a = Instance.new("Attachment")
		a.Name = "SFXAt"
		a.Position = at
		a.Parent = workspace.Terrain
		holder = a
		s.Parent = a
	elseif typeof(at) == "Instance" then
		s.Parent = at
	else
		s.Parent = SoundService
	end
	s:Play()
	if not s.Looped then
		Debris:AddItem(holder or s, 8)
	end
	return s
end

-- Merge the functions in (lower-case keys never clash with the Capitalised sound names).
local out = Sounds :: any
out.has = api.has
out.play = api.play
out.Volume = VOLUME

return out :: typeof(Sounds) & typeof(api) & { Volume: number }
