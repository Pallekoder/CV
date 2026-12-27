--!strict
-- Shared by the shop screens: live prices, what can be bought right now, buy requests, and the price and gift buttons.
local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local ShopData = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopData")) :: any
local Core = Kit.Core

local ShopKit = {}
ShopKit.Data = ShopData
ShopKit.stars = false -- the Robux / stars switch; stays where it was left
ShopKit.STAR = Kit.Config.Currencies.stars.icon
ShopKit.SOON = Color3.fromRGB(96, 102, 124)
ShopKit.OWNED = Color3.fromRGB(36, 120, 70)
local STUDIO = RunService:IsStudio()
local PURPLE, PURPLE_OFF = Color3.fromRGB(164, 88, 240), Color3.fromRGB(94, 66, 140)

-- Robux price shown on the website, asked once per id. `false` = not for sale there.
local prices: { [number]: number | false } = {}
local asking: { [number]: boolean } = {}
local function ask(id: number, isPass: boolean)
	if asking[id] then
		return
	end
	asking[id] = true
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(id, if isPass then Enum.InfoType.GamePass else Enum.InfoType.Product)
		end)
		if ok and type(info) == "table" then
			prices[id] = if info.IsForSale ~= false and type(info.PriceInRobux) == "number" then info.PriceInRobux else false
		else
			task.wait(30)
			asking[id] = nil -- try again the next time it is shown
		end
	end)
end

-- Price in Robux and whether it can be bought now.
function ShopKit.price(item: any, gift: boolean?): (number, boolean)
	local pass = item.kind == "pass" and not gift
	local id = if gift and item.kind == "pass" then item.giftId else item.id
	if id == 0 then
		return item.robux, STUDIO
	end
	local p = prices[id]
	if p == nil then
		ask(id, pass)
		return item.robux, true
	end
	return p or item.robux, p ~= false
end
-- What the parts of a bundle cost one by one.
function ShopKit.worth(item: any): number
	local sum = 0
	for _, part in item.gives or {} do
		sum += ShopKit.price(ShopData.byKey[part.key]) * part.n
	end
	return sum
end
-- "SAVE 40%" as a whole number, 0 when it is no saving.
function ShopKit.saving(item: any): number
	return math.max(0, math.floor((1 - ShopKit.price(item) / math.max(1, ShopKit.worth(item))) * 100))
end

function ShopKit.packs(Ctx: any): boolean
	return Ctx.lite.packs == true
end
function ShopKit.now(Ctx: any): number
	return Ctx.lite.now or os.time()
end
function ShopKit.long(t: number): string
	t = math.max(0, math.floor(t))
	if t >= 86400 then
		return `{t // 86400}d {t % 86400 // 3600}h`
	elseif t >= 3600 then
		return `{t // 3600}h {t % 3600 // 60}m`
	end
	return `{math.max(1, t // 60)}m`
end

function ShopKit.buy(Ctx: any, item: any, to: number?, robuxOnly: boolean?)
	Ctx.act("shop", if ShopKit.stars and not robuxOnly then "stars" else "buy", { key = item.key, to = to })
end

-- One line per part of a bundle: icon and text.
function ShopKit.partText(Ctx: any, key: string): (string, string)
	local item = ShopData.byKey[key]
	if item.potion then
		return item.icon, `{item.count} x {item.name} ({item.desc})`
	elseif item.seconds then
		return item.icon, `{item.desc}: {Kit.money("cash", Core.packCash(Ctx.state, Ctx.rt, item.seconds))}`
	end
	return item.icon, item.name
end

-- Green Robux button or purple star button. Returns the button and refresh(). prefix e.g. "7 days".
function ShopKit.priceButton(Ctx: any, parent: Instance, item: any, x: number, y: number, w: number, h: number, prefix: string?, robuxOnly: boolean?): (any, () -> ())
	local function stars(): boolean
		return ShopKit.stars and not robuxOnly
	end
	local function ready(): boolean
		if Core.owns(Ctx.state, item.key) then
			return false
		elseif stars() then
			return item.stars ~= nil and Ctx.cur("stars") >= item.stars
		end
		local _, open = ShopKit.price(item)
		return open
	end
	local last = -9
	local b = Ui.button("", Ui.GREEN, function()
		if ready() and os.clock() - last > 0.6 then
			last = os.clock()
			ShopKit.buy(Ctx, item, nil, robuxOnly)
		end
	end, { Name = "Buy_" .. item.key, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), Parent = parent })
	b.Label.Position, b.Label.Size = UDim2.fromOffset(8, math.floor(h * 0.17)), UDim2.new(1, -16, 0, math.floor(h * 0.66))
	local start = if prefix then prefix .. "   " else ""
	return b, function()
		local text, color
		if Core.owns(Ctx.state, item.key) then
			text, color = "Owned", ShopKit.OWNED
		elseif stars() then
			if item.stars then
				text, color = `{start}{item.stars} {ShopKit.STAR}`, if ready() then PURPLE else PURPLE_OFF
			else
				text, color = `{start}Robux only`, ShopKit.SOON
			end
		else
			local price, open = ShopKit.price(item)
			if open then
				text, color = `{start}R$ {price}`, Ui.GREEN
			else
				text, color = `{start}Soon`, ShopKit.SOON
			end
		end
		Kit.put(b.Label, "Text", text)
		Kit.put(b, "BackgroundColor3", color)
	end
end

-- Square gift button; pick(item) opens the list of players.
function ShopKit.giftButton(parent: Instance, item: any, x: number, y: number, size: number, pick: (any) -> ()): () -> ()
	local function open(): boolean
		if ShopKit.stars then
			return item.stars ~= nil
		end
		local _, yes = ShopKit.price(item, true)
		return yes
	end
	local b = Ui.button("🎁", Ui.BLUE, function()
		if open() then
			pick(item)
		end
	end, { Name = "Gift_" .. item.key, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(size, size), Parent = parent })
	return function()
		Kit.put(b, "BackgroundColor3", if open() then Ui.BLUE else ShopKit.SOON)
		Kit.put(b.Label, "TextTransparency", if open() then 0 else 0.5)
	end
end

return ShopKit
