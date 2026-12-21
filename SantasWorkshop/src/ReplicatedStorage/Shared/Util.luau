--!strict
--[[ Util (systems)
Small shared helpers. No state except the server-side rate-limit table.

	Util.optionalRequire(parent, name) -> any?     require a ModuleScript if it exists (nil otherwise)
	Util.catalog() -> any                          Shared.Config.Catalog (economy) or an empty fallback
	Util.characterRoot(player) -> BasePart?        HumanoidRootPart of a live character
	Util.withinDistance(player, worldPos, maxDist) -> boolean
	Util.rateLimit(player, key, minInterval) -> boolean   true = allowed (and stamps the time)
	Util.clearRate(player)                         drop a player's rate-limit entries (on leave)
	Util.deepCopy(t) / Util.reconcile(target, template)
	Util.weightedPick(weights, rng?) -> index
	Util.tween(inst, seconds, props, style?, dir?) -> Tween   (created and played)
	Util.part(props) -> Part                       anchored Part with props applied
	Util.setModelVisible(model, visible)           hides/shows BaseParts and remembers transparency
	Util.isFinite(n) / Util.isFiniteVector(v)      remote argument validation helpers
]]

local TweenService = game:GetService("TweenService")

local Util = {}

function Util.optionalRequire(parent: Instance?, name: string): any
	if not parent then
		return nil
	end
	local m = parent:FindFirstChild(name)
	if m and m:IsA("ModuleScript") then
		local ok, result = pcall(require, m)
		if ok then
			return result
		end
		warn("[Util] require failed for", m:GetFullName(), result)
	end
	return nil
end

local catalogCache: any = nil

-- The generated Catalog (economy). Read through here so systems code still loads before it exists.
function Util.catalog(): any
	if catalogCache then
		return catalogCache
	end
	local shared = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
	local config = shared and shared:FindFirstChild("Config")
	local c = Util.optionalRequire(config, "Catalog")
	if type(c) ~= "table" then
		warn("[Util] Shared.Config.Catalog missing: no pads, toys or upgrades")
		c = { Toys = {}, Pads = {}, Upgrades = {}, Rates = {}, Mult = {} }
	end
	catalogCache = c
	return c
end

function Util.characterRoot(player: Player): BasePart?
	local char = player.Character
	if not char then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return nil
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

function Util.withinDistance(player: Player, worldPos: Vector3, maxDist: number): boolean
	local root = Util.characterRoot(player)
	if not root then
		return false
	end
	return (root.Position - worldPos).Magnitude <= maxDist
end

local rates: { [Player]: { [string]: number } } = {}

function Util.rateLimit(player: Player, key: string, minInterval: number): boolean
	local t = rates[player]
	if not t then
		t = {}
		rates[player] = t
	end
	local now = os.clock()
	local last = t[key]
	if last and now - last < minInterval then
		return false
	end
	t[key] = now
	return true
end

function Util.clearRate(player: Player)
	rates[player] = nil
end

function Util.deepCopy<T>(t: T): T
	if type(t) ~= "table" then
		return t
	end
	local out = {}
	for k, v in t :: any do
		out[k] = Util.deepCopy(v)
	end
	return out :: any
end

-- Fill keys missing in target from template (recursively). Returns target.
function Util.reconcile(target: { [any]: any }, template: { [any]: any }): { [any]: any }
	for k, v in template do
		local cur = target[k]
		if cur == nil then
			target[k] = Util.deepCopy(v)
		elseif type(v) == "table" and type(cur) == "table" then
			Util.reconcile(cur, v)
		end
	end
	return target
end

function Util.weightedPick(weights: { number }, rng: Random?): number
	local total = 0
	for _, w in weights do
		total += math.max(w, 0)
	end
	if total <= 0 then
		return 1
	end
	local r = (if rng then rng:NextNumber() else math.random()) * total
	for i, w in weights do
		r -= math.max(w, 0)
		if r <= 0 then
			return i
		end
	end
	return #weights
end

function Util.tween(
	inst: Instance,
	seconds: number,
	props: { [string]: any },
	style: Enum.EasingStyle?,
	dir: Enum.EasingDirection?
): Tween
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out)
	local tw = TweenService:Create(inst, info, props)
	tw:Play()
	return tw
end

function Util.part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		if k ~= "Parent" then
			(p :: any)[k] = v
		end
	end
	if props.Parent then
		p.Parent = props.Parent
	end
	return p
end

-- Hide/show every BasePart under `root` (the Root part of AssetLib models stays invisible).
-- Original transparency is remembered in the attribute "BaseTransparency".
function Util.setModelVisible(root: Instance, visible: boolean)
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Root" and not d.Name:match("^Seg_") then
			Util.setPartVisible(d, visible)
		elseif d:IsA("Decal") then
			d.Transparency = if visible then 0 else 1
		end
	end
end

function Util.setPartVisible(p: BasePart, visible: boolean)
	local base = p:GetAttribute("BaseTransparency")
	if base == nil then
		base = p.Transparency
		p:SetAttribute("BaseTransparency", base)
	end
	local baseCollide = p:GetAttribute("BaseCollide")
	if baseCollide == nil then
		baseCollide = p.CanCollide
		p:SetAttribute("BaseCollide", baseCollide)
	end
	p.Transparency = if visible then base :: number else 1
	p.CanCollide = if visible then baseCollide :: boolean else false
	p.CanQuery = visible
end

function Util.isFinite(n: any): boolean
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end

function Util.isFiniteVector(v: any): boolean
	return typeof(v) == "Vector3" and Util.isFinite(v.X) and Util.isFinite(v.Y) and Util.isFinite(v.Z)
end

return Util
