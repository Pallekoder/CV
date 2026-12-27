--!strict
-- Purchases. Clients only say what they want; ownership, prices, receipts, gifts and region rules are all checked here.
--
-- A receipt is granted once: what it gives and its id go into the same save, and Roblox is told "granted" only after that
-- save worked. If the save fails, Roblox sends the receipt again; the id is then already in the state, so only the save is repeated.
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Core = require(Shared:WaitForChild("Core")) :: any
local ShopData = require(Shared:WaitForChild("ShopData")) :: any
local Data = require(script.Parent:WaitForChild("Data")) :: any

local Shop = {}
local STUDIO = RunService:IsStudio()
local GRANTED, LATER = Enum.ProductPurchaseDecision.PurchaseGranted, Enum.ProductPurchaseDecision.NotProcessedYet

-- Codes live only on the server. Once per player; capitals and spaces around them don't matter.
local CODES: { [string]: { stars: number?, bag: { [string]: number }? } } = {
	SETSAIL = { stars = 20, bag = { cash = 2 } },
	DEEPWATER = { stars = 10, bag = { luck = 2, rank = 1 } },
}

local byId: { [number]: { item: any, gift: boolean } } = {} -- developer products only
local passById: { [number]: any } = {}
for _, item in ShopData.Items do
	if item.kind == "pass" then
		if item.id ~= 0 then
			passById[item.id] = item
		end
		if item.giftId ~= 0 then
			byId[item.giftId] = { item = item, gift = true }
		end
	elseif item.id ~= 0 then
		byId[item.id] = { item = item, gift = false }
	end
end

local sessions: { [Player]: any } = {}
local Sync: RemoteEvent = nil :: any
local refresh: (Player, any) -> () = nil :: any

local function note(player: Player, text: string, good: boolean)
	if player.Parent then
		Sync:FireClient(player, "shop", { text = text, good = good })
	end
end
local function changed(player: Player, ses: any)
	if sessions[player] == ses then
		ses.full = true
		refresh(player, ses)
	end
end
local function save(player: Player, ses: any): boolean
	if not ses.save then
		return STUDIO -- Studio without API access: nothing can be kept, but testing goes on
	end
	return Data.save(player.UserId, ses.s, false) == true
end
local function canKeep(ses: any): boolean
	return ses.save or STUDIO
end
local function retry(times: number, fn: () -> any): (boolean, any)
	local ok, res = false, nil
	for i = 1, times do
		ok, res = pcall(fn)
		if ok then
			break
		end
		task.wait(i)
	end
	return ok, res
end

-- ---------------------------------------------------------------- joining: owned passes and region rules
function Shop.join(player: Player, ses: any)
	ses.joined = os.time()
	Core.refreshVip(ses.s, ses.rt, ses.joined)
	ses.packs = nil -- nil = not known yet, which counts as "no"
	task.spawn(function()
		local ok, info = retry(3, function()
			return PolicyService:GetPolicyInfoForPlayerAsync(player)
		end)
		ses.packs = ok and type(info) == "table" and info.ArePaidRandomItemsRestricted == false
	end)
	local open = 0
	for id, item in passById do
		open += 1
		task.spawn(function()
			while sessions[player] == ses do
				local ok, owns = retry(4, function()
					return MarketplaceService:UserOwnsGamePassAsync(player.UserId, id)
				end)
				if ok then
					if owns and not ses.s.pass[item.key] then
						ses.s.pass[item.key] = true
						ses.rt.dirty = true
						changed(player, ses)
					end
					break
				end
				task.wait(30) -- Roblox is having trouble; the pass is found as soon as it answers
			end
			open -= 1
			if open == 0 and sessions[player] == ses then
				Core.fitEquip(ses.s, ses.rt)
				changed(player, ses)
			end
		end)
	end
	if open == 0 then
		Core.fitEquip(ses.s, ses.rt)
	end
end

-- ---------------------------------------------------------------- receipts
local function give(ses: any, item: any)
	if item.packs then
		local t = 0
		while ses.packs == nil and t < 15 do
			t += task.wait(0.25)
		end
		if not ses.packs then -- paid for, but random rewards are not allowed here: same worth in potions
			Core.compensate(ses.s, ses.rt, item.robux)
			return
		end
	end
	Core.grant(ses.s, ses.rt, item.key, os.time(), "passGift")
end

local function deliver(player: Player, ses: any, info: any): boolean
	local id = tostring(info.PurchaseId)
	local sold = byId[info.ProductId] or info.sold
	if not sold then
		warn("[Boat] receipt for an unknown product", info.ProductId)
		return false
	end
	local item, slot = sold.item, tostring(info.ProductId)
	if info.sold then
		slot = "test:" .. item.key
	end
	if not Core.hasReceipt(ses.s, id) then
		local p = ses.s.pending[slot]
		if p then
			local target = Players:GetPlayerByUserId(p.to)
			local other = target and sessions[target]
			local gone = false
			if p.gave ~= id then
				if other and canKeep(other) and not Core.owns(other.s, item.key) and (not item.packs or other.packs == true) then
					if not Core.hasReceipt(other.s, id) then
						Core.grant(other.s, other.rt, item.key, os.time(), "passGift")
						Core.addReceipt(other.s, id)
						note(target :: Player, `{player.DisplayName} gave you {item.name}! Say thanks!`, true)
					end
					p.gave = id -- set before anything waits: from here on the gift is theirs and a retry can't also pay the buyer
				else
					gone = true
				end
			end
			if gone then
				give(ses, item)
				note(player, `{p.name} could not receive {item.name}, so it is yours. Thank you!`, true)
			elseif other then
				changed(target :: Player, other)
				-- if they leave during this, their final save carries the gift
				if not save(target :: Player, other) and sessions[target :: Player] == other then
					return false
				end
			end
			if not gone then
				note(player, `{p.name} got your gift: {item.name}. Thank you!`, true)
			end
			ses.s.pending[slot] = nil
		else
			give(ses, item)
			note(player, `Thank you! {item.name} is yours.`, true)
		end
		Core.addReceipt(ses.s, id)
		changed(player, ses)
	end
	-- the player leaving right now runs its own final save; without proof that it worked, ask Roblox to come back
	return save(player, ses) and sessions[player] == ses
end

local busy: { [string]: boolean } = {}
local function process(info: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local ses = player and sessions[player]
	if not player or not ses or not canKeep(ses) then
		return LATER
	end
	local id = tostring(info.PurchaseId)
	while busy[id] do -- the same receipt twice at once: let the first finish
		task.wait(0.1)
	end
	if sessions[player] ~= ses then
		return LATER
	end
	busy[id] = true
	local ok, done = pcall(deliver, player, ses, info)
	busy[id] = nil
	if not ok then
		warn("[Boat] receipt failed:", done)
	end
	return if ok and done then GRANTED else LATER
end

-- ---------------------------------------------------------------- requests
type Order = { key: any, to: any }

-- Common checks. Returns the item, and the receiver when it is a gift; nil when refused.
local function check(player: Player, ses: any, order: Order): (any, Player?, any)
	local item = type(order.key) == "string" and ShopData.byKey[order.key]
	if not item or ses.rt.fight then
		return nil
	end
	local target: Player? = nil
	local other = ses
	if order.to ~= nil then
		target = if type(order.to) == "number" and order.to == order.to then Players:GetPlayerByUserId(order.to) else nil
		if not target or target == player or not sessions[target] or not canKeep(sessions[target]) then
			note(player, "That player is not here any more.", false)
			return nil
		end
		other = sessions[target]
	end
	if item.group == "bundle" and ShopData.bundleAt(os.time()) ~= item then
		note(player, "That bundle has just rotated out.", false)
		return nil
	elseif item.packs and (ses.packs ~= true or other.packs ~= true) then
		note(player, if ses.packs ~= true then "Packs are not available in your region." else "That player cannot receive packs.", false)
		return nil
	elseif Core.owns(other.s, item.key) then
		note(player, if target then `{target.DisplayName} already has {item.name}.` else `You already have {item.name}.`, false)
		return nil
	end
	return item, target, other
end

local function buyStars(player: Player, ses: any, order: Order)
	local item, target, other = check(player, ses, order)
	if not item or not item.stars then
		return
	elseif not Core.starBuy(ses.s, ses.rt, item.key, os.time(), other.s, other.rt) then
		note(player, "Not enough stars yet.", false)
		return
	end
	changed(player, ses)
	if target then
		note(target, `{player.DisplayName} gave you {item.name}! Say thanks!`, true)
		note(player, `{target.DisplayName} got your gift: {item.name}`, true)
		changed(target, other)
	end
	if (target or item.kind == "pass") and ses.save then -- the big ones don't wait for the autosave
		save(player, ses)
		if target and sessions[target] == other then
			save(target, other)
		end
	end
end

local function buyRobux(player: Player, ses: any, order: Order)
	local item, target = check(player, ses, order)
	if not item then
		return
	elseif not canKeep(ses) then
		note(player, "Your progress is not being saved right now, so purchases are off. Please rejoin.", false)
		return
	end
	local asPass = item.kind == "pass" and target == nil
	local id = if item.kind == "pass" and target then item.giftId else item.id
	if id == 0 and not STUDIO then
		note(player, `{item.name} is coming soon.`, false)
		return
	end
	local slot = if id == 0 then "test:" .. item.key else tostring(id)
	if ses.prompt and os.clock() - ses.prompt.at < 20 then
		return -- one purchase window at a time
	end
	if not asPass then
		local p = ses.s.pending[slot]
		if p and p.bought and (p.job == ses.joined or os.time() - ses.joined < 120) then
			note(player, `Your gift for {p.name} is still being delivered.`, false)
			return
		end
		ses.prompt = { at = os.clock() }
		if target then
			-- remembered in the save before the window opens, so not even a crash can send the gift to the wrong player
			ses.s.pending[slot] = { to = target.UserId, name = target.DisplayName, key = item.key, job = ses.joined }
			if not save(player, ses) then
				ses.s.pending[slot] = nil
				ses.prompt = nil
				note(player, "Gifts are not working right now. Please try again in a minute.", false)
				return
			end
		else
			ses.s.pending[slot] = nil
		end
	end
	if sessions[player] ~= ses then
		return
	end
	if id == 0 then -- free test purchase in Studio, through the same steps
		ses.prompt = nil
		if asPass then
			Core.grant(ses.s, ses.rt, item.key, os.time(), "pass")
			changed(player, ses)
			note(player, `Test purchase: {item.name}`, true)
		else
			process({ PlayerId = player.UserId, PurchaseId = "test-" .. HttpService:GenerateGUID(false), ProductId = 0, sold = { item = item } })
		end
		return
	end
	ses.prompt = { at = os.clock() }
	local ok, err = pcall(function()
		if asPass then
			MarketplaceService:PromptGamePassPurchase(player, id)
		else
			MarketplaceService:PromptProductPurchase(player, id)
		end
	end)
	if not ok then
		ses.prompt = nil
		if not asPass then
			ses.s.pending[slot] = nil
		end
		warn("[Boat] could not open the purchase window:", err)
		note(player, "The purchase window did not open. Please try again.", false)
	end
end

local function redeem(player: Player, ses: any, text: any)
	if type(text) ~= "string" or #text > 60 or os.clock() - (ses.codeAt or -9) < 1 then
		return
	end
	ses.codeAt = os.clock()
	local code = string.upper(string.match(text, "^%s*(.-)%s*$") or "")
	local reward = CODES[code]
	if not reward then
		note(player, "That code does not work.", false)
	elseif not Core.redeem(ses.s, code, reward) then
		note(player, "You already used that code.", false)
	else
		local parts = {}
		if reward.stars then
			table.insert(parts, `{reward.stars} stars`)
		end
		for kind, n in reward.bag or {} do
			for _, item in ShopData.groups.potion do
				if item.potion == kind then
					table.insert(parts, `{n} x {item.name}`)
				end
			end
		end
		note(player, `Code accepted: {table.concat(parts, ", ")}`, true)
		changed(player, ses)
	end
end

-- Everything the client can ask: Act "shop", verb, argument.
function Shop.act(player: Player, ses: any, verb: any, arg: any)
	if verb == "buy" or verb == "stars" then
		if type(arg) == "table" then
			(if verb == "buy" then buyRobux else buyStars)(player, ses, { key = arg.key, to = arg.to })
		end
	elseif verb == "code" then
		redeem(player, ses, arg)
	elseif verb == "use" then
		if type(arg) == "table" and type(arg.kind) == "string" and type(arg.n) == "number" then
			Core.usePotion(ses.s, ses.rt, arg.kind, arg.n)
		end
	elseif verb == "seen" and (arg == "starter" or arg == "brews") then
		ses.s.offer[arg] = true
	end
end

function Shop.start(deps: { sessions: { [Player]: any }, Sync: RemoteEvent, refresh: (Player, any) -> () })
	sessions, Sync, refresh = deps.sessions, deps.Sync, deps.refresh
	MarketplaceService.ProcessReceipt = process
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, id: number, bought: boolean)
		local ses, item = sessions[player], passById[id]
		if not ses then
			return
		end
		ses.prompt = nil
		if bought and item then -- for this session; from the next join on Roblox itself says who owns it
			Core.grant(ses.s, ses.rt, item.key, os.time(), "pass")
			changed(player, ses)
			note(player, `Thank you! {item.name} is yours forever.`, true)
		end
	end)
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, id: number, bought: boolean)
		local player = Players:GetPlayerByUserId(userId)
		local ses = player and sessions[player]
		if not ses then
			return
		end
		ses.prompt = nil
		local p = ses.s.pending[tostring(id)]
		if p and bought then
			p.bought = true -- the receipt is on its way; keep the name until it is here
		elseif p and not p.bought then
			ses.s.pending[tostring(id)] = nil
		end
	end)
end

return Shop
