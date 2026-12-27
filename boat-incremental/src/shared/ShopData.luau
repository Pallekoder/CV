--!strict
-- Everything the shop sells. Pure data; the rules are in Core, the purchases in server/Shop.luau.
--
-- HOW TO TURN ROBUX SALES ON (all ids below start at 0, which means "not made yet": the button says "Soon")
--   1. Open create.roblox.com > Creations > your game > Monetization.
--   2. For every item with kind = "pass": make a Pass and paste its number into `id`.
--      To let players gift that pass, also make a Developer Product with the same name and price and paste it into `giftId`.
--   3. For every item with kind = "product": make a Developer Product and paste its number into `id`. Gifting needs nothing more.
--   4. Publish. The shop then shows the price set on the website; `robux` here is only the suggestion shown until then.
-- Star prices need no ids. In Studio, items with id 0 can be "bought" for free to try them out.
-- Never reuse an id, and never change a `key`: saves refer to it.

local ShopData = {}

export type Part = { key: string, n: number }
export type Item = {
	key: string, kind: string, group: string, id: number, giftId: number, robux: number, stars: number?,
	name: string, desc: string, icon: string, colour: { number },
	stats: { [string]: number }?, -- multipliers while owned
	flat: { [string]: number }?, -- added to the stat's base while owned
	winch: number?, sail: number?, -- salvage speed and boat speed factors
	days: number?, packs: number?, seconds: number?, -- VIP days, packs opened, seconds of income
	potion: string?, count: number?, -- potion kind (Config.Potions) and how many
	gives: { Part }?, -- bundles: other items
}

local GREEN, BLUE, SKY, GREY, ORANGE, GOLD = { 72, 200, 62 }, { 52, 128, 232 }, { 60, 160, 235 }, { 148, 142, 158 }, { 244, 150, 44 }, { 250, 182, 32 }
local LOCAL = { "fuel", "gems", "bubbles", "fish", "magma", "sugar", "echoes" }
local double: { [string]: number } = { pearls = 2 ^ 0.5 } -- pearls grow with the square root of fish, so this makes them x2 as well
for _, cur in LOCAL do
	double[cur] = 2
end

ShopData.Items = {
	-- ------------------------------------------------------------ VIP
	{ key = "vip7", kind = "product", group = "vip", id = 0, giftId = 0, robux = 99, stars = 250, days = 7, name = "VIP 7 days", desc = "", icon = "👑", colour = GOLD },
	{ key = "vip30", kind = "product", group = "vip", id = 0, giftId = 0, robux = 249, stars = 800, days = 30, name = "VIP 30 days", desc = "", icon = "👑", colour = GOLD },
	{ key = "vip", kind = "pass", group = "vip", id = 0, giftId = 0, robux = 699, stars = nil, name = "VIP forever", desc = "x1.5 Cash, +10% luck, +2 walk speed and a gold [VIP] by your name", icon = "👑", colour = GOLD, stats = { cash = 1.5, luck = 1.1 }, flat = { walk = 2 } },
	-- ------------------------------------------------------------ Abyss Pack
	{ key = "pack1", kind = "product", group = "pack", id = 0, giftId = 0, robux = 79, stars = 150, packs = 1, name = "1 Abyss Pack", desc = "", icon = "🌀", colour = { 80, 40, 170 } },
	{ key = "pack3", kind = "product", group = "pack", id = 0, giftId = 0, robux = 199, stars = 400, packs = 3, name = "3 Abyss Packs", desc = "", icon = "🌀", colour = { 80, 40, 170 } },
	{ key = "pack10", kind = "product", group = "pack", id = 0, giftId = 0, robux = 599, stars = 1200, packs = 10, name = "10 Abyss Packs", desc = "", icon = "🌀", colour = { 80, 40, 170 } },
	-- ------------------------------------------------------------ passes, in shop order: wide, six halves, wide
	{ key = "cash2", kind = "pass", group = "pass", id = 0, giftId = 0, robux = 299, stars = 1500, name = "Double Cash", desc = "Every coin you earn counts twice, forever", icon = "💵", colour = GREEN, stats = { cash = 2 } },
	{ key = "luck2", kind = "pass", group = "pass", id = 0, giftId = 0, robux = 249, stars = 1200, name = "Lucky Tide", desc = "x2 Cargo Luck and x2 Rank Luck", icon = "🍀", colour = BLUE, stats = { luck = 2, rankLuck = 2 } },
	{ key = "autoCaptain", kind = "pass", group = "pass", id = 0, giftId = 0, robux = 199, stars = 800, name = "Auto Captain", desc = "Auto passage at once, and crew rolls wherever you are", icon = "🧭", colour = GREY },
	{ key = "crew2", kind = "pass", group = "pass", id = 0, giftId = 0, robux = 249, stars = 1000, name = "Bigger Quarters", desc = "+2 berths: two more crew ranks on duty", icon = "🛏️", colour = ORANGE, flat = { slots = 2 } },
	{ key = "winch2", kind = "pass", group = "pass", id = 0, giftId = 0, robux = 199, stars = 800, name = "Turbo Winch", desc = "Salvage twice as fast in every zone", icon = "🏗️", colour = SKY, winch = 2 },
	{ key = "res2", kind = "pass", group = "pass", id = 0, giftId = 0, robux = 249, stars = 1000, name = "Double Harvest", desc = "x2 fuel, gems, bubbles, fish, pearls, magma, sugar and echoes", icon = "💎", colour = SKY, stats = double },
	{ key = "engine", kind = "pass", group = "pass", id = 0, giftId = 0, robux = 99, stars = 400, name = "Racing Engine", desc = "Your boat sails twice as fast", icon = "🚤", colour = ORANGE, sail = 2 },
	{ key = "goldBoat", kind = "pass", group = "pass", id = 0, giftId = 0, robux = 399, stars = 1500, name = "Golden Hull", desc = "Your boat turns to gold for everyone to see, and earns x1.25 Cash", icon = "🛥️", colour = GOLD, stats = { cash = 1.25 } },
	-- ------------------------------------------------------------ potions: `count` of them go into the bag
	{ key = "potCash", kind = "product", group = "potion", id = 0, giftId = 0, robux = 49, stars = 15, potion = "cash", count = 3, name = "Cash Tonic", desc = "x2 Cash", icon = "🧪", colour = { 76, 190, 70 } },
	{ key = "potLuck", kind = "product", group = "potion", id = 0, giftId = 0, robux = 49, stars = 15, potion = "luck", count = 3, name = "Lucky Brew", desc = "x2 Cargo and Fish Luck", icon = "🍀", colour = { 142, 84, 222 } },
	{ key = "potRank", kind = "product", group = "potion", id = 0, giftId = 0, robux = 49, stars = 24, potion = "rank", count = 3, name = "Recruiter's Rum", desc = "x2 Rank Luck", icon = "🍹", colour = { 240, 146, 46 } },
	{ key = "potLocal", kind = "product", group = "potion", id = 0, giftId = 0, robux = 59, stars = 30, potion = "local", count = 3, name = "Harvest Elixir", desc = "x2 other resources", icon = "⚗️", colour = { 236, 100, 170 } },
	-- ------------------------------------------------------------ cash: seconds of your own income, so it is fair at any stage
	{ key = "cashS", kind = "product", group = "cash", id = 0, giftId = 0, robux = 49, stars = 18, seconds = 30 * 60, name = "Coin Pouch", desc = "30 min of income", icon = "👛", colour = { 104, 198, 84 } },
	{ key = "cashM", kind = "product", group = "cash", id = 0, giftId = 0, robux = 129, stars = 60, seconds = 2 * 3600, name = "Captain's Coffer", desc = "2 hours of income", icon = "🧰", colour = { 222, 170, 52 } },
	{ key = "cashL", kind = "product", group = "cash", id = 0, giftId = 0, robux = 299, stars = 200, seconds = 8 * 3600, name = "Sunken Vault", desc = "8 hours of income", icon = "🏦", colour = { 238, 140, 52 } },
	-- ------------------------------------------------------------ featured bundles, one at a time
	{ key = "bundleTide", kind = "product", group = "bundle", id = 0, giftId = 0, robux = 299, stars = nil, name = "Treasure Tide", desc = "", icon = "🪙", colour = { 142, 66, 236 }, gives = { { key = "cashL", n = 1 }, { key = "vip7", n = 1 }, { key = "potCash", n = 1 }, { key = "potLuck", n = 1 } } },
	{ key = "bundleDeep", kind = "product", group = "bundle", id = 0, giftId = 0, robux = 279, stars = nil, name = "Deep Dive", desc = "", icon = "🤿", colour = { 36, 112, 230 }, gives = { { key = "vip30", n = 1 }, { key = "potCash", n = 1 }, { key = "potLuck", n = 1 }, { key = "potRank", n = 1 }, { key = "potLocal", n = 1 } } },
	{ key = "bundleWatch", kind = "product", group = "bundle", id = 0, giftId = 0, robux = 249, stars = nil, name = "Night Watch", desc = "", icon = "🔭", colour = { 206, 62, 140 }, gives = { { key = "vip30", n = 1 }, { key = "cashM", n = 1 }, { key = "potRank", n = 1 } } },
	-- ------------------------------------------------------------ one-time offers, shown as a pop-up
	{ key = "starter", kind = "product", group = "offer", id = 0, giftId = 0, robux = 99, stars = nil, name = "First Mate's Kit", desc = "", icon = "🎒", colour = GOLD, gives = { { key = "cashM", n = 1 }, { key = "vip7", n = 1 }, { key = "potLuck", n = 1 } } },
	{ key = "brews", kind = "product", group = "offer", id = 0, giftId = 0, robux = 129, stars = nil, name = "Galley Brew Crate", desc = "", icon = "🧪", colour = { 110, 196, 70 }, gives = { { key = "potCash", n = 1 }, { key = "potLuck", n = 1 }, { key = "potRank", n = 1 }, { key = "potLocal", n = 1 } } },
} :: { Item }

ShopData.byKey = {} :: { [string]: Item }
ShopData.groups = {} :: { [string]: { Item } }
for _, item in ShopData.Items do
	ShopData.byKey[item.key] = item
	ShopData.groups[item.group] = ShopData.groups[item.group] or {}
	table.insert(ShopData.groups[item.group], item)
end

-- The featured bundle changes at the same moment for everybody. Returns the bundle and the true time left.
ShopData.BUNDLE_TIME = 3 * 86400
function ShopData.bundleAt(now: number): (Item, number)
	local list = ShopData.groups.bundle
	local turn = math.floor(now / ShopData.BUNDLE_TIME)
	return list[turn % #list + 1], (turn + 1) * ShopData.BUNDLE_TIME - now
end

-- ---------------------------------------------------------------- Abyss crew: ranks that only come from the pack
-- `pct` is the real chance in percent and is what the shop shows. `dup` = stars paid for a copy you already have.
export type Crew = { id: string, name: string, pct: number, dup: number, tier: number, icon: string, stats: { [string]: number } }
ShopData.PACK_NAME = "Abyss Pack"
ShopData.Crew = {
	{ id = "abyss1", name = "Trench Lamplighter", pct = 62.5, dup = 5, tier = 7, icon = "🏮", stats = { cash = 3, luck = 1.1 } },
	{ id = "abyss2", name = "Pressure Diver", pct = 28, dup = 10, tier = 8, icon = "🤿", stats = { cash = 5, luck = 1.2 } },
	{ id = "abyss3", name = "Ink Oracle", pct = 6, dup = 30, tier = 9, icon = "🦑", stats = { cash = 10, luck = 1.35, rankLuck = 1.25 } },
	{ id = "abyss4", name = "Siren Duchess", pct = 3, dup = 60, tier = 11, icon = "🧜", stats = { cash = 20, luck = 1.6, rankLuck = 1.5 } },
	{ id = "abyss5", name = "Sovereign of the Abyss", pct = 0.5, dup = 200, tier = 12, icon = "🌌", stats = { cash = 60, luck = 2, rankLuck = 2 } },
} :: { Crew }

-- ---------------------------------------------------------------- when the pop-up offers appear
ShopData.STARTER_PIECE = 150
ShopData.BREWS_AFTER = 40 * 60 -- seconds in this session

return ShopData
