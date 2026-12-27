--!strict
-- Name tags over every player: "[Crew rank]" in its rarity colour, then the name and voyage count.
local Players = game:GetService("Players")
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Names = {}

local function tag(player: Player, head: BasePart)
	local old = head:FindFirstChild("NameTag")
	if old then
		old:Destroy()
	end
	local gui = Ui.make("BillboardGui", {
		Name = "NameTag", Size = UDim2.fromOffset(240, 52), StudsOffsetWorldSpace = Vector3.new(0, 2.4, 0), MaxDistance = 110, LightInfluence = 0, ResetOnSpawn = false,
	})
	local title = Ui.label("", { Name = "Title", Size = UDim2.fromOffset(240, 24), Parent = gui })
	local name = Ui.label("", { Name = "PlayerName", Size = UDim2.fromOffset(240, 26), Position = UDim2.fromOffset(0, 25), RichText = false, Parent = gui })
	local function refresh()
		local rank = player:GetAttribute("Title")
		local tier = player:GetAttribute("TitleTier")
		local vip = if player:GetAttribute("VIP") == true then `<font color="#FFCB42">[VIP]</font> ` else ""
		title.Text = vip .. (if type(rank) == "string" and rank ~= "" then `[{rank}]` else "")
		title.TextColor3 = if type(tier) == "number" and Ui.TIERS[tier] then Ui.TIERS[tier] else Color3.new(1, 1, 1)
		name.Text = `{player.DisplayName} ⭐{player:GetAttribute("Voyage") or 0}`
	end
	refresh()
	local links = {}
	for _, a in { "Title", "TitleTier", "Voyage", "VIP" } do
		table.insert(links, player:GetAttributeChangedSignal(a):Connect(refresh))
	end
	gui.Destroying:Once(function()
		for _, c in links do
			c:Disconnect()
		end
	end)
	gui.Adornee = head
	gui.Parent = head
end

local function character(player: Player, char: Model)
	local function part(p: Instance)
		if p:IsA("Humanoid") then
			p.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		elseif p.Name == "Head" and p:IsA("BasePart") then
			tag(player, p)
		end
	end
	-- parts can stream in late, or leave and come back
	char.ChildAdded:Connect(part)
	for _, p in char:GetChildren() do
		part(p)
	end
end

function Names.start()
	local function join(player: Player)
		player.CharacterAdded:Connect(function(char)
			character(player, char)
		end)
		if player.Character then
			character(player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(join)
	for _, p in Players:GetPlayers() do
		task.spawn(join, p)
	end
end

return Names
