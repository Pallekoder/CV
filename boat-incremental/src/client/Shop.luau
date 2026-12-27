--!strict
-- Shop parts that live outside the window: messages from the server, pack opening and the moment for a pop-up offer.
local UserInputService = game:GetService("UserInputService")
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local ShopKit = require(script.Parent:WaitForChild("ShopKit")) :: any
local ShopPack = require(script.Parent:WaitForChild("ShopPack")) :: any
local Data = ShopKit.Data

local Shop = {}

local function pill(root: any, message: string, good: boolean): any
	local f = Kit.box(root, if good then Color3.fromRGB(28, 104, 66) else Color3.fromRGB(122, 44, 56), 0, 0, 560, 50, 18, 3)
	f.Name, f.AnchorPoint, f.Position, f.ZIndex = "Note", Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 20), 9
	f.UIStroke.Color = if good then Color3.fromRGB(150, 255, 160) else Color3.fromRGB(255, 160, 160)
	Kit.text(f, if good then "🎉" else "⚠️", 26, 12, 10, 34, 32)
	Kit.text(f, message, 20, 54, 4, 494, 42, { RichText = false, TextXAlignment = Enum.TextXAlignment.Left }) -- may hold player names
	return f
end

function Shop.start(Ctx: any, Menus: any)
	local W, H = 1280, 720
	local gui = Kit.screen("BoatShop", 40) -- above the menus
	local root = Kit.root(gui, function(w: number, h: number)
		W, H = w, h
	end)
	local pack = ShopPack.start(Ctx, root, function()
		return W, H
	end)

	-- ---------------------------------------------------------------- messages: up to three pills at the top
	local live: { any } = {}
	local function place()
		for i, f in live do
			Ui.tween(f, 0.15, { Position = UDim2.new(0.5, 0, 0, 64 + (i - 1) * 58) })
		end
	end
	local function note(message: string, good: boolean)
		local f = pill(root, message, good)
		table.insert(live, f)
		if #live > 3 then
			table.remove(live, 1):Destroy()
		end
		place()
		task.wait(4.5)
		local at = table.find(live, f)
		if at then
			table.remove(live, at)
			f:Destroy()
			place()
		end
	end
	Ctx.on("shop", function(d: any)
		note(tostring(d.text), d.good == true)
	end)
	Ctx.on("ev:swapped", function(n: number)
		note(`You had that already, so you got {n} potions instead. They are in your Inventory.`, true)
	end)

	Ctx.on("ev:bought", function(key: string)
		if key == "brews" then
			Ctx.act("shop", "seen", key) -- no need to offer it again
		end
	end)

	-- ---------------------------------------------------------------- pop-up offers: each at most once a session, never in the way
	local shown: { [string]: boolean } = {}
	local lastAt = -1e9
	local function offer(key: string, name: string): boolean
		local _, open = ShopKit.price(Data.byKey[key])
		if shown[key] or Ctx.state.offer[key] or not open then
			return false
		end
		shown[key] = true
		lastAt = os.clock()
		Menus.open(name)
		return true
	end
	local since = 0
	Ctx.on("lite", function()
		since += 1
		if since < 10 then -- about every two seconds
			return
		end
		since = 0
		local s = Ctx.state
		if not Ctx.ready or Ctx.lite.fight or Ctx.sailing or Menus.isOpen() or pack.busy() or UserInputService:GetFocusedTextBox()
			or s.session < 60 or os.clock() - lastAt < 600 then
			return
		end
		if s.maxPiece >= Data.STARTER_PIECE and offer("starter", "OfferStarter") then
			Ctx.act("shop", "seen", "starter") -- once ever
		elseif s.session >= Data.BREWS_AFTER then
			offer("brews", "OfferBrews")
		end
	end)
end

return Shop
