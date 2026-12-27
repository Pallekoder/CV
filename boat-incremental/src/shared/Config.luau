--!strict
-- All game data. Nothing here touches the Roblox API, so tools/ can run it headless.
-- Values marked REF come from the reference spec; everything else is our own tuning.

local Config = {}

Config.TOTAL = 1010 -- REF: "860/1010" on the map
Config.PIECE = 8 -- studs of canal per passage
Config.ROOM_X = 68
Config.ROOM_Z = 72

export type Room = {
	id: string, name: string, kind: string, region: number, piece: number,
	zone: string?, board: { string }?, tree: string?, pool: string?, boss: string?,
	stock: string?, hall: string?, rateGate: number?,
}

-- ---------------------------------------------------------------- currencies
Config.CurrencyOrder = { "cash", "fuel", "gems", "bubbles", "fish", "pearls", "magma", "sugar", "echoes", "stars" }
Config.Currencies = {
	cash = { name = "Cash", icon = "💵", color = { 70, 205, 80 } },
	fuel = { name = "Fuel", icon = "🛢️", color = { 130, 138, 155 } },
	gems = { name = "Sea Gems", icon = "💎", color = { 50, 160, 240 } },
	bubbles = { name = "Bubbles", icon = "🫧", color = { 245, 180, 70 } },
	fish = { name = "Fish", icon = "🐟", color = { 80, 190, 235 } },
	pearls = { name = "Pearls", icon = "🦪", color = { 240, 225, 245 } },
	magma = { name = "Magma", icon = "🌋", color = { 255, 125, 40 } },
	sugar = { name = "Sugar", icon = "🍬", color = { 255, 110, 190 } },
	echoes = { name = "Echoes", icon = "👻", color = { 110, 240, 170 } },
	stars = { name = "Stars", icon = "⭐", color = { 150, 90, 230 } },
}

-- ---------------------------------------------------------------- regions
-- Boundaries come from measuring the region bar in the frames (REF, about +-3 passages).
Config.Regions = {
	{ id = "grotto", name = "Glowcap Grotto", from = 1, to = 110, rock = { 104, 74, 168 }, floor = { 150, 110, 215 }, accent = { 255, 120, 210 }, wood = { 235, 145, 50 }, sky = { 60, 36, 110 }, water = { 60, 90, 200 }, boat = "Leaky Rowboat" },
	{ id = "canyon", name = "Sunstone Canyon", from = 111, to = 230, rock = { 178, 74, 48 }, floor = { 214, 100, 60 }, accent = { 255, 200, 70 }, wood = { 220, 130, 60 }, sky = { 255, 170, 110 }, water = { 40, 140, 170 }, boat = "Motor Dinghy" },
	{ id = "shallows", name = "Coral Shallows", from = 231, to = 360, rock = { 30, 110, 140 }, floor = { 190, 185, 140 }, accent = { 255, 130, 140 }, wood = { 230, 160, 90 }, sky = { 90, 200, 230 }, water = { 40, 190, 200 }, boat = "Speedboat" },
	{ id = "glacier", name = "Glacier Sound", from = 361, to = 490, rock = { 90, 130, 200 }, floor = { 200, 220, 240 }, accent = { 150, 240, 255 }, wood = { 170, 100, 60 }, sky = { 40, 60, 130 }, water = { 40, 90, 170 }, boat = "Cabin Cruiser" },
	{ id = "lantern", name = "Lantern Gardens", from = 491, to = 620, rock = { 150, 50, 50 }, floor = { 170, 150, 130 }, accent = { 255, 170, 200 }, wood = { 200, 60, 50 }, sky = { 255, 200, 190 }, water = { 70, 160, 170 }, boat = "Sport Yacht" },
	{ id = "ember", name = "Ember Straits", from = 621, to = 745, rock = { 78, 34, 34 }, floor = { 110, 62, 50 }, accent = { 255, 150, 40 }, wood = { 150, 80, 40 }, sky = { 90, 30, 25 }, water = { 150, 60, 40 }, boat = "Superyacht" },
	{ id = "sugar", name = "Sugar Coast", from = 746, to = 870, rock = { 220, 70, 150 }, floor = { 255, 130, 190 }, accent = { 255, 240, 250 }, wood = { 250, 170, 90 }, sky = { 255, 170, 220 }, water = { 240, 120, 190 }, boat = "Mega Yacht" },
	{ id = "phantom", name = "Phantom Deep", from = 871, to = 1010, rock = { 52, 40, 80 }, floor = { 80, 70, 105 }, accent = { 90, 255, 160 }, wood = { 90, 80, 90 }, sky = { 20, 30, 35 }, water = { 30, 110, 80 }, boat = "Crazy Yacht" },
}

-- ---------------------------------------------------------------- rooms
-- kind: home | board | salvage | field | tree | ranks | merchant | hall | den | fishing | pearls | forge | factory | boss
-- Order and spacing are REF: rooms sit about 20 passages apart, at roughly 8/24/40/56/71/89% of a region.
-- rateGate = cash per second needed to open the room, as a multiple of the cash price curve there.
local R: { Room } = {
	{ id = "home", name = "Home Dock", kind = "home", region = 1, piece = 0 },
	{ id = "office", name = "Harbour Office", kind = "board", region = 1, piece = 11, board = { "moreCash", "fastCash", "walk" } },
	{ id = "sGrotto", name = "Grotto Salvage", kind = "salvage", region = 1, piece = 22, zone = "grotto" },
	{ id = "fuel", name = "Fuel Dock", kind = "field", region = 1, piece = 42, board = { "fuelValue", "fuelCount", "fuelCash" } },
	{ id = "tree1", name = "Shipyard Chart I", kind = "tree", region = 1, piece = 62, tree = "t1" },
	{ id = "ranks1", name = "Crew Office", kind = "ranks", region = 1, piece = 81, pool = "harbor", board = { "rankLuck", "rankSpeed" } },
	{ id = "boss1", name = "Wreck Golem", kind = "boss", region = 1, piece = 102, boss = "golem", rateGate = 0.1 }, -- REF: "need 15.1K/s"

	{ id = "sCanyon", name = "Canyon Salvage", kind = "salvage", region = 2, piece = 122, zone = "canyon" },
	{ id = "gems", name = "Gem Garden", kind = "field", region = 2, piece = 137, board = { "gemGrow", "gemValue", "gemPlots", "gemCash" } },
	{ id = "sFossil", name = "Fossil Salvage", kind = "salvage", region = 2, piece = 157, zone = "fossil" },
	{ id = "merchant1", name = "Trading Dock", kind = "merchant", region = 2, piece = 176, stock = "m1" },
	{ id = "hall1", name = "Crew Hall", kind = "hall", region = 2, piece = 195, hall = "h1" },
	{ id = "boss2", name = "Dune Serpent", kind = "boss", region = 2, piece = 217, boss = "serpent", rateGate = 0.1 },

	{ id = "sReef", name = "Reef Salvage", kind = "salvage", region = 3, piece = 241, zone = "reef" },
	{ id = "den", name = "Puffer Den", kind = "den", region = 3, piece = 260, boss = "puffer", board = { "bubbleCash", "bubbleHaul", "bubbleDamage" } },
	{ id = "tree2", name = "Shipyard Chart II", kind = "tree", region = 3, piece = 281, tree = "t2" },
	{ id = "sSunken", name = "Sunken Salvage", kind = "salvage", region = 3, piece = 302, zone = "sunken" },
	{ id = "ranks2", name = "Lagoon Crew", kind = "ranks", region = 3, piece = 322, pool = "lagoon" },
	{ id = "boss3", name = "Titan Crab", kind = "boss", region = 3, piece = 347, boss = "crab", rateGate = 0.05 },

	{ id = "sFrost", name = "Frost Salvage", kind = "salvage", region = 4, piece = 371, zone = "frost" },
	{ id = "fishing", name = "Ice Fishing Pier", kind = "fishing", region = 4, piece = 391, board = { "fishSpeed", "fishValue", "fishLuck", "fishCash" } },
	{ id = "tree3", name = "Shipyard Chart III", kind = "tree", region = 4, piece = 412, tree = "t3" },
	{ id = "sIcebound", name = "Icebound Salvage", kind = "salvage", region = 4, piece = 433, zone = "icebound" },
	{ id = "hall2", name = "Officers' Hall", kind = "hall", region = 4, piece = 453, hall = "h2" },
	{ id = "boss4", name = "Frost Leviathan", kind = "boss", region = 4, piece = 476, boss = "leviathan", rateGate = 0.03 },

	{ id = "sLantern", name = "Lantern Salvage", kind = "salvage", region = 5, piece = 501, zone = "lantern" },
	{ id = "merchant2", name = "Tea Merchant", kind = "merchant", region = 5, piece = 522, stock = "m2" },
	{ id = "pearls", name = "Koi Shrine", kind = "pearls", region = 5, piece = 542, board = { "pearlCash", "pearlFish", "pearlLuck", "pearlHeart", "koiCash", "koiFortune", "koiFish" } },
	{ id = "sTemple", name = "Temple Salvage", kind = "salvage", region = 5, piece = 563, zone = "temple" },
	{ id = "ranks3", name = "Garden Crew", kind = "ranks", region = 5, piece = 583, pool = "garden" },
	{ id = "boss5", name = "Lantern Guardian", kind = "boss", region = 5, piece = 606, boss = "guardian", rateGate = 0.03 },

	{ id = "forge", name = "Magma Forge", kind = "forge", region = 6, piece = 631, board = { "towers", "magmaHeat", "magmaTank", "magmaCash" } },
	{ id = "sCinder", name = "Cinder Salvage", kind = "salvage", region = 6, piece = 651, zone = "cinder" },
	{ id = "tree4", name = "Shipyard Chart IV", kind = "tree", region = 6, piece = 671, tree = "t4" },
	{ id = "sObsidian", name = "Obsidian Salvage", kind = "salvage", region = 6, piece = 690, zone = "obsidian" },
	{ id = "hall3", name = "Admiral's Hall", kind = "hall", region = 6, piece = 710, hall = "h3" },
	{ id = "boss6", name = "Magma Wyrm", kind = "boss", region = 6, piece = 732, boss = "wyrm", rateGate = 0.03 },

	{ id = "factory", name = "Sugar Works", kind = "factory", region = 7, piece = 757, board = { "machines", "sugarBelt", "sugarCarry", "sugarQuality", "sugarCash" } },
	{ id = "sCandy", name = "Candy Salvage", kind = "salvage", region = 7, piece = 777, zone = "candy" },
	{ id = "sweetshop", name = "Sweet Shop", kind = "merchant", region = 7, piece = 797, stock = "m3" },
	{ id = "tree5", name = "Shipyard Chart V", kind = "tree", region = 7, piece = 817, tree = "t5" },
	{ id = "boss7", name = "Gumdrop Kraken", kind = "boss", region = 7, piece = 860, boss = "kraken" },

	{ id = "echo", name = "Echo Graveyard", kind = "field", region = 8, piece = 884, board = { "echoCount", "echoValue", "echoCash", "wrecks" } },
	{ id = "sGhost", name = "Ghost Salvage", kind = "salvage", region = 8, piece = 904, zone = "ghost" },
	{ id = "tree6", name = "Shipyard Chart VI", kind = "tree", region = 8, piece = 928, tree = "t6" },
	{ id = "ranks4", name = "Seance Crew", kind = "ranks", region = 8, piece = 948, pool = "phantom" },
	{ id = "boss8", name = "The Drowned Captain", kind = "boss", region = 8, piece = 995, boss = "captain" },
}
Config.Rooms = R
Config.RoomById = {} :: { [string]: Room }
for _, r in R do
	Config.RoomById[r.id] = r
end

-- Late passages cost the local resource, not cash (REF). Prices interpolate on a log scale.
-- REF points: 3.1B sugar near the tree, 300T sugar near the boss, 260 echoes at 898, about 1.4T echoes near 1000.
Config.LocalPassage = {
	{ cur = "sugar", from = 762, to = 870, points = { { 762, 40 }, { 817, 3.1e9 }, { 860, 3e14 }, { 861, 1e14 }, { 870, 1.2e14 } } },
	{ cur = "echoes", from = 889, to = 1010, points = { { 889, 40 }, { 898, 260 }, { 1000, 1.4e12 }, { 1010, 2e12 } } },
} :: { { cur: string, from: number, to: number, points: { { number } } } }

-- ---------------------------------------------------------------- upgrades (wall boards)
-- effect: "lin" = 1 + amt*level, "pow" = amt^level, "flat" = amt*level added to the stat's base.
-- cash prices follow the passage price curve: priceAt(at + span*level/max) * k.
-- other prices: base * growth^level.
export type Upgrade = {
	id: string, name: string, stat: string, kind: string, amt: number, max: number, cur: string,
	at: number?, span: number?, k: number?, base: number?, growth: number?, unit: string?,
}
local U: { [string]: Upgrade } = {}
local function up(id: string, name: string, stat: string, kind: string, amt: number, max: number, cur: string, a: number, b: number, c: number?)
	local u: Upgrade = { id = id, name = name, stat = stat, kind = kind, amt = amt, max = max, cur = cur }
	if cur == "cash" then
		u.at, u.span, u.k = a, b, c
	else
		u.base, u.growth = a, b
	end
	U[id] = u
end

up("moreCash", "More Cash", "cash", "lin", 0.5, 50, "cash", 11, 95, 1.5)
up("fastCash", "Faster Cash", "cashSpeed", "lin", 0.1, 10, "cash", 12, 60, 4)
up("walk", "Walk Speed", "walk", "flat", 2, 5, "cash", 12, 90, 4) -- REF: "?/5"
up("fuelValue", "Fuel Value", "fuel", "lin", 0.5, 25, "fuel", 10, 1.16)
up("fuelCount", "More Barrels", "fuelCount", "flat", 1, 10, "fuel", 25, 1.4)
up("fuelCash", "Fuel Power", "cash", "lin", 0.25, 40, "fuel", 15, 1.12)
up("rankLuck", "Rank Luck", "rankLuck", "lin", 0.1, 10, "cash", 81, 40, 3) -- REF: 10/10 = x2
up("rankSpeed", "Rank Speed", "rankSpeed", "lin", 0.1, 10, "cash", 81, 40, 3) -- REF: 10/10 = 1.5s
up("gemGrow", "Faster Growth", "gemGrow", "lin", 0.15, 20, "gems", 8, 1.33)
up("gemValue", "Gem Value", "gems", "lin", 0.5, 25, "gems", 12, 1.28)
up("gemPlots", "More Plots", "gemPlots", "flat", 1, 12, "gems", 20, 1.5)
up("gemCash", "Gem Shine", "cash", "lin", 0.5, 30, "gems", 15, 1.28)
up("bubbleCash", "Bubble Boost", "cash", "lin", 0.5, 25, "bubbles", 10, 1.28)
up("bubbleHaul", "Bubble Lift", "crates", "lin", 0.1, 10, "bubbles", 20, 1.7)
up("bubbleDamage", "Bubble Cannon", "damage", "lin", 0.2, 15, "bubbles", 15, 1.35)
up("fishSpeed", "Faster Casts", "fishSpeed", "lin", 0.15, 20, "fish", 20, 2)
up("fishValue", "Bigger Catch", "fish", "lin", 0.5, 40, "fish", 15, 1.55)
up("fishLuck", "Lucky Lure", "fishLuck", "lin", 0.2, 20, "fish", 40, 2.2)
up("fishCash", "Fish Market", "cash", "lin", 0.5, 40, "fish", 25, 1.55)
up("pearlCash", "Pearl Trade", "cash", "lin", 1, 25, "pearls", 3, 1.7)
up("pearlFish", "Pearl Bait", "fish", "lin", 0.5, 25, "pearls", 3, 1.7)
up("pearlLuck", "Pearl Fortune", "luck", "lin", 0.05, 10, "pearls", 5, 1.7)
up("pearlHeart", "Extra Heart", "hearts", "flat", 1, 2, "pearls", 40, 8)
up("koiCash", "Koi Blessing", "cash", "pow", 1.5, 15, "fish", 5e4, 6)
up("koiFortune", "Koi Fortune", "luck", "lin", 0.08, 10, "fish", 1e5, 6)
up("koiFish", "Koi Spirit", "fish", "pow", 1.4, 12, "fish", 5e4, 8)
up("towers", "Next Tower", "magma", "pow", 3, 8, "magma", 60, 14) -- REF: eight towers, "NEXT TOWER x3 FILL"
up("magmaHeat", "Furnace Heat", "magma", "lin", 0.5, 40, "magma", 15, 1.72)
up("magmaTank", "Bigger Gauge", "magmaCap", "pow", 2, 10, "magma", 40, 4)
up("magmaCash", "Magma Engine", "cash", "lin", 1, 40, "magma", 25, 1.77)
up("machines", "Next Machine", "sugar", "pow", 3.5, 6, "sugar", 420, 60) -- REF: pads on the line, 420 sugar and up
up("sugarBelt", "Line Speed", "sugar", "lin", 0.5, 40, "sugar", 15, 2.2) -- REF: Line Speed, Carry More, Quality
up("sugarCarry", "Carry More", "sugar", "lin", 0.5, 40, "sugar", 30, 2.2)
up("sugarQuality", "Quality", "sugar", "pow", 1.5, 25, "sugar", 60, 3.5)
up("sugarCash", "Sugar Rush", "cash", "lin", 1, 40, "sugar", 30, 1.6)
up("echoCount", "More Echoes", "echoCount", "flat", 1, 10, "echoes", 20, 3)
up("echoValue", "Louder Echoes", "echoes", "lin", 0.5, 40, "echoes", 12, 1.44)
up("echoCash", "Haunted Hull", "cash", "lin", 1, 40, "echoes", 20, 1.5)
up("wrecks", "Raise a Wreck", "echoes", "pow", 1.25, 25, "echoes", 50, 1.8)
Config.Upgrades = U

-- ---------------------------------------------------------------- salvage zones
-- REF odds pattern: common first, rarest 1 in 300 in the first zone.
local BASE_ODDS = { 1, 3, 6, 12, 25, 45, 80, 130, 200, 300 }
local BASE_CASH = { 0.10, 0.15, 0.20, 0.30, 0.40, 0.60, 0.80, 1.20, 1.60, 3.00 }
Config.CARGO_MAX = 10 -- levels per item; level n needs n(n+1)/2 copies

export type Item = { id: string, name: string, odds: number, cash: number, side: string?, sideAmt: number }
export type Zone = { id: string, name: string, cur: string, items: { Item }, base: number, k: number, at: number, color: { number } }
Config.Zones = {} :: { [string]: Zone }
Config.ZoneOrder = { "grotto", "canyon", "fossil", "reef", "sunken", "frost", "icebound", "lantern", "temple", "cinder", "obsidian", "candy", "ghost" }
local function zone(id: string, name: string, cur: string, scale: number, side: string, base: number, at: number, names: { string })
	local items = {}
	for i, n in names do
		table.insert(items, {
			id = id .. i, name = n, odds = if i == 1 then 1 else math.floor(BASE_ODDS[i] * scale + 0.5), cash = BASE_CASH[i],
			side = if i == 4 or i == 8 then side elseif i == 6 or i == 10 then "luck" else nil,
			sideAmt = if i == 4 then 0.04 elseif i == 8 then 0.12 elseif i == 6 then 0.003 elseif i == 10 then 0.007 else 0,
		})
	end
	Config.Zones[id] = { id = id, name = name, cur = cur, items = items, base = base, k = 3, at = at, color = { 0, 0, 0 } }
end
zone("grotto", "Grotto Cargo", "cash", 1, "fuel", 0, 20, { "Driftwood", "Rope Coil", "Apple Crate", "Lamp Oil", "Copper Kettle", "Glowcap Jar", "Brass Compass", "Silver Bell", "Gilded Oar", "Starfish Idol" })
zone("canyon", "Canyon Cargo", "cash", 1.5, "gems", 0, 120, { "Sandstone", "Clay Pot", "Cactus Fruit", "Amber Chip", "Painted Tile", "Desert Rose", "Sun Mask", "Ruby Flask", "Golden Scarab", "Sunstone" })
zone("fossil", "Fossil Cargo", "gems", 2.5, "gems", 15, 0, { "Shell Print", "Ancient Coral", "Shark Tooth", "Trilobite", "Sea Urchin", "Whale Rib", "Plesiosaur Fin", "Ichthyosaur Skull", "Megalodon Jaw", "Sky Iron" })
zone("reef", "Reef Cargo", "gems", 6, "bubbles", 150, 0, { "Kelp Bundle", "Sand Dollar", "Pink Coral", "Clam", "Sea Glass", "Blue Tang", "Coral Harp", "Nautilus", "Mermaid Comb", "Trident Shard" })
zone("sunken", "Sunken Cargo", "bubbles", 12, "bubbles", 60, 0, { "Barnacle Plank", "Wine Bottle", "Anchor Chain", "Ship's Wheel", "Porthole", "Cannon", "Treasure Map", "Captain's Log", "Coin Chest", "Crown of Tides" })
zone("frost", "Frost Cargo", "bubbles", 60, "fish", 1500, 0, { "Ice Block", "Wool Coat", "Sled Rope", "Frozen Herring", "Snow Globe", "Seal Charm", "Polar Lens", "Narwhal Horn", "Aurora Bottle", "Heart of Ice" })
zone("icebound", "Icebound Cargo", "fish", 250, "fish", 2000, 0, { "Frozen Sail", "Whaler's Pipe", "Ice Pick", "Fur Chest", "Sextant", "Silver Harpoon", "Mammoth Tusk", "Lost Logbook", "Glacier Ruby", "Frozen Star" })
zone("lantern", "Lantern Cargo", "fish", 3000, "fish", 2e6, 0, { "Paper Lantern", "Tea Tin", "Silk Fan", "Koi Scale", "Lotus Bowl", "Jade Ring", "Moon Flute", "Dragon Kite", "Blossom Blade", "Emperor's Pearl" })
zone("temple", "Temple Cargo", "pearls", 5000, "fish", 150, 0, { "Incense Box", "Stone Fox", "Prayer Bell", "Ink Scroll", "Gold Leaf", "Tiger Mask", "Spirit Gong", "Crane Statue", "Temple Key", "Sleeping Dragon" })
zone("cinder", "Cinder Cargo", "magma", 14000, "magma", 60, 0, { "Pumice", "Ash Brick", "Iron Ingot", "Lava Lamp", "Fire Clay", "Fire Opal", "Ember Core", "Basalt Crown", "Phoenix Ash", "Molten Heart" })
zone("obsidian", "Obsidian Cargo", "magma", 40000, "magma", 300000.0, 0, { "Black Glass", "Slag Heap", "Forge Tongs", "Smoky Quartz", "Obsidian Knife", "Magnet Stone", "Dark Mirror", "Volcano Egg", "Titan's Anvil", "Core of the World" })
zone("candy", "Candy Cargo", "sugar", 20000, "sugar", 150, 0, { "Toffee", "Jelly Bean", "Liquorice", "Sugar Cube", "Lollipop", "Candy Cane", "Fudge Bar", "Rock Candy", "Golden Wrapper", "Eternal Gobstone" }) -- REF: door at about 150 sugar
zone("ghost", "Ghost Cargo", "echoes", 30000, "echoes", 400, 0, { "Torn Sail", "Rusted Key", "Bone Dice", "Ghost Lantern", "Cursed Coin", "Widow's Veil", "Skull Goblet", "Siren's Mirror", "Black Pearl", "Captain's Soul" })
-- per-zone upgrades, same three on every salvage board (REF: three columns)
Config.ZoneUpgrades = {
	{ key = "crates", name = "Bigger Hauls", kind = "flat", amt = 1, max = 10, unit = "crates" }, -- REF: about 11 crates per 0.5s
	{ key = "speed", name = "Faster Winch", kind = "lin", amt = 0.2, max = 10, unit = "speed" },
	{ key = "luck", name = "Cargo Luck", kind = "lin", amt = 0.1, max = 10, unit = "luck" },
}
Config.SALVAGE_TIME = 1.5
Config.SALVAGE_MIN = 0.25
Config.SHINY_ODDS = 150
Config.SHINY_CASH = 1.1

-- ---------------------------------------------------------------- ranks
export type Rank = { id: string, name: string, odds: number, stats: { [string]: number }, tier: number }
export type Pool = { id: string, name: string, at: number, ranks: { Rank } }
Config.Pools = {} :: { [string]: Pool }
Config.PoolOrder = { "harbor", "lagoon", "garden", "phantom" }
Config.RankById = {} :: { [string]: Rank }
local ODDS = { 1, 4, 7, 15, 40, 120, 400, 1000, 5000, 5e4, 1e6, 1e7 } -- REF: 1 in 7, 1K, 1M and 10M exist
local RANK_CASH = { 1.2, 1.4, 1.7, 2, 2.5, 3.2, 4, 5.5, 8, 12, 22, 50 }
local function pool(id: string, name: string, at: number, power: number, side: string, names: { string })
	local list = {}
	for i, n in names do
		local stats: { [string]: number } = { cash = math.floor(RANK_CASH[i] ^ power * 100 + 0.5) / 100 }
		if i >= 4 then
			stats[side] = 1 + (i - 3) * 0.15
		end
		if i >= 7 then
			stats.luck = 1 + (i - 6) * 0.1
		end
		local r = { id = id .. i, name = n, odds = ODDS[i], stats = stats, tier = i }
		table.insert(list, r)
		Config.RankById[r.id] = r
	end
	Config.Pools[id] = { id = id, name = name, at = at, ranks = list }
end
pool("harbor", "Harbour Crew", 81, 1, "fuel", { "Dock Sweeper", "Deckhand", "Lamp Keeper", "Rope Hand", "Galley Cook", "Boatswain", "Quartermaster", "Harbour Pilot", "First Mate", "Captain", "Sea Baron", "Grand Admiral" })
pool("lagoon", "Lagoon Crew", 322, 1.35, "gems", { "Shell Picker", "Snorkeler", "Reef Scout", "Net Mender", "Pearl Diver", "Tide Reader", "Wave Rider", "Reef Warden", "Storm Caller", "Tide Lord", "Coral Monarch", "Voice of the Sea" })
pool("garden", "Garden Crew", 583, 1.7, "fish", { "Lantern Boy", "Tea Server", "Petal Sweeper", "Koi Feeder", "Kite Maker", "Moon Dancer", "Shrine Keeper", "River Sage", "Jade Navigator", "Blossom Shogun", "Moon Emperor", "Dragon of the East" })
pool("phantom", "Phantom Crew", 948, 2.2, "echoes", { "Lost Soul", "Grave Rower", "Bell Ringer", "Fog Walker", "Plank Ghost", "Wreck Haunter", "Cursed Gunner", "Ferryman", "Night Captain", "Dread Admiral", "King of the Drowned", "Death's Own Tide" })
Config.RANK_TIME = 3 -- REF: 1.5s at max speed

-- ---------------------------------------------------------------- tree tiles
-- Three columns per chart (REF). Each row is bought after the tile below it in its column.
export type Node = {
	id: string, tree: string, col: number, row: number, name: string, stat: string, mult: number, flat: number?,
	cur: string, at: number?, k: number?, cost: number?, voyage: number, piece: number?,
}
Config.Trees = {} :: { [string]: { id: string, rows: number, nodes: { Node } } }
Config.TreeOrder = { "t1", "t2", "t3", "t4", "t5", "t6" }
Config.NodeById = {} :: { [string]: Node }
local STAT_LABEL = {
	cash = "More Cash", fuel = "Fuel Value", luck = "Cargo Luck", crates = "More Cargo", rankLuck = "Rank Luck", gems = "Gem Value",
	bubbles = "More Bubbles", fish = "More Fish", fishLuck = "Fish Luck", magma = "More Magma", sugar = "More Sugar", echoes = "More Echoes",
	damage = "Cannon Power", gemGrow = "Gem Growth", fishSpeed = "Cast Speed", salvageSpeed = "Winch Speed", rankSpeed = "Rank Speed", pearls = "More Pearls",
	walk = "Swift Feet", shiny = "Shiny Chance", range = "Pickup Range",
}
Config.StatLabel = STAT_LABEL
local count: { [string]: number } = {}
local function roman(n: number): string
	local out = ""
	for _, p in { { 50, "L" }, { 40, "XL" }, { 10, "X" }, { 9, "IX" }, { 5, "V" }, { 4, "IV" }, { 1, "I" } } do
		while n >= (p[1] :: number) do
			out ..= p[2] :: string
			n -= p[1] :: number
		end
	end
	return out
end
Config.Roman = roman
-- spec per row: { col1, col2, col3 }, each "stat:mult:currency:price"; cash price is a multiple of the cash curve.
-- walk and range tiles add flat studs. REF: teal owned, one multiplier per tile, roman numerals count across the game.
local function tree(id: string, at0: number, at1: number, rows: { { string } }, voyageAt: (number) -> number, pieceAt: ((number) -> number?)?)
	local nodes = {}
	for row, cols in rows do
		for col, spec in cols do
			local p = string.split(spec, ":")
			local stat, mult, cur, price = p[1], tonumber(p[2]) :: number, p[3], tonumber(p[4]) :: number
			count[stat] = (count[stat] or 0) + 1
			local n: Node = {
				id = `{id}_{row}_{col}`, tree = id, col = col, row = row, name = `{STAT_LABEL[stat] or stat} {roman(count[stat])}`,
				stat = stat, mult = mult, cur = cur, voyage = voyageAt(row), piece = pieceAt and pieceAt(row) or nil,
			}
			if stat == "walk" or stat == "range" then
				n.flat, n.mult = mult, 1
			end
			if cur == "cash" then
				n.at, n.k = at0 + (at1 - at0) * (row - 1) / math.max(1, #rows - 1), price
			else
				n.cost = price
			end
			table.insert(nodes, n)
			Config.NodeById[n.id] = n
		end
	end
	Config.Trees[id] = { id = id, rows = #rows, nodes = nodes }
end
tree("t1", 62, 214, {
	{ "cash:1.5:cash:2", "fuel:1.5:fuel:60", "luck:1.25:cash:3" },
	{ "cash:2:cash:3", "fuel:2:fuel:250", "crates:1.25:cash:4" },
	{ "cash:2:fuel:500", "fuel:2:cash:4", "rankLuck:1.25:cash:5" },
	{ "cash:2:cash:4", "cash:2:fuel:2000", "luck:1.25:fuel:3000" },
	{ "cash:2:cash:4", "fuel:2:fuel:2e4", "crates:1.25:fuel:3e4" },
	{ "cash:2:gems:40", "gems:1.5:gems:60", "luck:1.25:cash:6" },
	{ "cash:2:cash:5", "gems:2:gems:250", "rankLuck:1.5:gems:300" },
	{ "cash:2:gems:800", "gemGrow:1.5:gems:600", "crates:1.5:gems:1500" },
}, function(row)
	return if row <= 4 then 0 else 1
end)
tree("t2", 281, 345, { -- REF: More Cash XII x2, More Cargo V x1.5
	{ "cash:2:cash:3", "gems:2:gems:4000", "luck:1.25:cash:3" },
	{ "cash:2:gems:8000", "bubbles:1.5:bubbles:60", "crates:1.5:gems:1.5e4" },
	{ "cash:2:bubbles:150", "bubbles:2:bubbles:200", "damage:1.25:bubbles:250" },
	{ "cash:2.5:cash:5", "cash:2:bubbles:800", "rankSpeed:1.25:cash:6" },
	{ "cash:2:bubbles:2500", "gems:3:gems:8e4", "rankLuck:1.5:bubbles:2000" },
	{ "cash:2:cash:6", "bubbles:2:bubbles:5000", "luck:1.5:bubbles:7000" },
}, function() return 2 end)
tree("t3", 412, 474, { -- REF: rows 1-7 are read from a clear screenshot (Rank Luck IV and Swift Feet sizes are guesses); row 8 is ours
	{ "luck:2:cash:3", "cash:2:fish:300", "fish:2:bubbles:8000" },
	{ "cash:2:fish:1200", "fishLuck:1.5:fish:1500", "fish:2:cash:4" },
	{ "rankSpeed:1.25:bubbles:2e4", "crates:2:fish:6000", "cash:2.5:fish:8000" },
	{ "cash:3:fish:8e4", "fishSpeed:1.25:fish:6e4", "fish:2:cash:5" },
	{ "fish:3:cash:5", "cash:3:fish:4e5", "fishLuck:1.5:fish:4e5" },
	{ "luck:2:fish:2e6", "cash:3:fish:2e6", "fish:2:fish:3e6" },
	{ "rankLuck:1.5:cash:6", "cash:4:fish:8e6", "walk:4:fish:1e7" },
	{ "luck:1.5:fish:3e7", "cash:3:fish:2e7", "shiny:1.25:fish:4e7" },
}, function() return 3 end, function(row)
	return if row == 8 then 500 else nil -- REF: "REACH PIECE 500 TO UNLOCK"
end)
tree("t4", 671, 730, { -- REF: More Magma II x1.5
	{ "cash:2:cash:3", "magma:1.5:magma:400", "luck:1.25:magma:600" },
	{ "cash:3:magma:3000", "magma:1.5:magma:4000", "crates:1.5:magma:7000" },
	{ "cash:3:cash:4", "magma:2:magma:4e4", "salvageSpeed:1.25:magma:6e4" },
	{ "cash:3:magma:1e6", "magma:2:magma:1.5e6", "damage:1.5:magma:3e6" },
	{ "cash:3:magma:2e7", "fish:3:fish:1e10", "rankLuck:1.5:magma:4e7" },
	{ "cash:5:cash:6", "magma:2:magma:3e8", "shiny:1.5:magma:5e8" },
}, function() return 5 end)
tree("t5", 817, 868, { -- REF: More Sugar II-III x1.5, IV-VI x2, More Cash x3, Swift Feet +4
	{ "cash:3:sugar:1e9", "sugar:1.5:sugar:1e9", "luck:1.5:sugar:2e9" },
	{ "cash:2:sugar:5e9", "sugar:1.5:sugar:5e9", "walk:4:sugar:8e9" },
	{ "cash:3:sugar:3e10", "sugar:1.5:sugar:3e10", "crates:1.5:sugar:5e10" },
	{ "cash:3:sugar:2e11", "sugar:2:sugar:2e11", "sugar:2:sugar:4e11" },
	{ "cash:3:sugar:2e12", "sugar:2:sugar:2e12", "damage:1.5:sugar:4e12" },
	{ "cash:3:sugar:2e13", "sugar:2:sugar:2e13", "rankLuck:1.5:sugar:4e13" },
}, function() return 6 end)
tree("t6", 928, 994, { -- REF: More Souls I x2, Pickup Range
	{ "cash:3:echoes:3e4", "echoes:2:echoes:3e4", "range:3:echoes:5e4" },
	{ "cash:3:echoes:3e5", "echoes:1.5:echoes:3e5", "luck:1.5:echoes:5e5" },
	{ "cash:5:echoes:5e6", "echoes:2:echoes:5e6", "crates:2:echoes:1e7" },
	{ "cash:5:echoes:1e8", "echoes:2:echoes:1e8", "damage:1.5:echoes:2e8" },
	{ "cash:5:echoes:3e9", "echoes:3:echoes:3e9", "rankLuck:2:echoes:6e9" },
	{ "cash:5:echoes:1e11", "echoes:3:echoes:1e11", "luck:2:echoes:2e11" },
}, function() return 7 end)

-- ---------------------------------------------------------------- crew halls (one-time posters)
export type Poster = { id: string, name: string, desc: string, cur: string, at: number?, k: number?, cost: number?, group: string }
Config.Halls = {
	h1 = {
		{ id = "autoCash", name = "Auto Office", desc = "Buys Harbour Office upgrades for you", cur = "cash", at = 192, k = 3, group = "AUTOMATION" },
		{ id = "autoFuel", name = "Auto Fuel", desc = "Barrels are collected anywhere", cur = "fuel", cost = 5000, group = "AUTOMATION" },
		{ id = "autoFuelBoard", name = "Auto Fuel Board", desc = "Buys Fuel Dock upgrades for you", cur = "fuel", cost = 2e4, group = "AUTOMATION" },
		{ id = "autoRoll", name = "Roll Anywhere", desc = "Crew rolls continue outside the room", cur = "cash", at = 200, k = 4, group = "AUTOMATION" },
		{ id = "shiny", name = "Shiny Cargo", desc = "Salvage can now turn up shiny items", cur = "gems", cost = 1500, group = "PERMANENT" }, -- REF
		{ id = "keepGrotto", name = "Keep Grotto", desc = "Grotto Cargo survives a New Voyage", cur = "cash", at = 205, k = 5, group = "PERMANENT" },
		{ id = "keepT1", name = "Keep Chart I", desc = "Shipyard Chart I survives a New Voyage", cur = "gems", cost = 1000, group = "PERMANENT" },
	},
	h2 = {
		{ id = "autoGems", name = "Auto Garden", desc = "Gems are collected anywhere", cur = "gems", cost = 3e4, group = "AUTOMATION" },
		{ id = "autoSalvage", name = "Salvage Crew", desc = "Every open salvage zone works at 25% speed", cur = "cash", at = 440, k = 5, group = "AUTOMATION" },
		{ id = "autoFish", name = "Fish Awakening", desc = "Fish anywhere at 25% speed", cur = "fish", cost = 2e4, group = "AUTOMATION" }, -- REF: 25%
		{ id = "autoFishBoard", name = "Auto Fish Board", desc = "Buys Fishing Pier upgrades for you", cur = "fish", cost = 1e5, group = "AUTOMATION" },
		{ id = "keepCanyon", name = "Keep Canyon", desc = "Canyon and Fossil Cargo survive", cur = "gems", cost = 1e5, group = "PERMANENT" },
		{ id = "keepGarden", name = "Keep Garden", desc = "Gem Garden and gems survive", cur = "gems", cost = 1.5e5, group = "PERMANENT" },
		{ id = "keepReef", name = "Keep Reef", desc = "Sunken and Reef Cargo survive", cur = "bubbles", cost = 3e4, group = "PERMANENT" },
		{ id = "keepT2", name = "Keep Chart II", desc = "Shipyard Chart II survives", cur = "bubbles", cost = 4e4, group = "PERMANENT" },
	},
	h3 = {
		{ id = "autoMagma", name = "Auto Collect", desc = "The gauge empties itself, wherever you are", cur = "magma", cost = 5e4, group = "AUTOMATION" },
		{ id = "autoMagmaBoard", name = "Auto Forge Board", desc = "Buys Magma Forge upgrades for you", cur = "magma", cost = 1e5, group = "AUTOMATION" },
		{ id = "autoSalvage2", name = "Night Shift", desc = "Salvage Crew works at 60% speed", cur = "magma", cost = 3e5, group = "AUTOMATION" },
		{ id = "keepFrost", name = "Keep Frost", desc = "Frost, Icebound, Lantern and Temple Cargo survive", cur = "fish", cost = 1e9, group = "PERMANENT" },
		{ id = "keepFish", name = "Keep Fish", desc = "Fishing Pier, Koi Shrine and fish survive", cur = "fish", cost = 2e9, group = "PERMANENT" },
		{ id = "keepT3", name = "Keep Chart III", desc = "Shipyard Chart III survives", cur = "pearls", cost = 6000, group = "PERMANENT" },
		{ id = "keepForge", name = "Keep Forge", desc = "Forge, Cinder and Obsidian Cargo and Chart IV survive", cur = "magma", cost = 1e6, group = "PERMANENT" },
	},
} :: { [string]: { Poster } }
Config.PosterById = {} :: { [string]: Poster }
for _, list in Config.Halls do
	for _, p in list do
		Config.PosterById[p.id] = p
	end
end

-- ---------------------------------------------------------------- bosses
-- hp = seconds of the player's cash rate at the time the price curve expects them there.
export type Boss = { id: string, name: string, hpK: number, time: number, phases: { { string } }, stat: string?, color: { number }, stars: number, gap: number }
Config.Bosses = {
	golem = { id = "golem", name = "Wreck Golem", hpK = 5, time = 90, phases = { { "slam" } }, color = { 90, 150, 150 }, stars = 5, gap = 2.6 },
	serpent = { id = "serpent", name = "Dune Serpent", hpK = 5, time = 90, phases = { { "line", "slam" } }, color = { 230, 170, 70 }, stars = 8, gap = 2.4 },
	puffer = { id = "puffer", name = "Prickle the Puffer", hpK = 3, time = 90, phases = { { "line", "wave" }, { "flood", "wave", "line" } }, color = { 230, 60, 60 }, stars = 4, gap = 2.2 }, -- REF: two phases, jumping
	crab = { id = "crab", name = "Titan Crab", hpK = 20, time = 110, phases = { { "line", "slam" }, { "slam", "slam", "wave" } }, color = { 220, 60, 40 }, stars = 10, gap = 2.2 },
	leviathan = { id = "leviathan", name = "Frost Leviathan", hpK = 10, time = 110, phases = { { "line", "wave" }, { "wave", "slam" } }, stat = "fish", color = { 150, 210, 255 }, stars = 12, gap = 2.1 }, -- REF: damage tied to fish
	guardian = { id = "guardian", name = "Lantern Guardian", hpK = 30, time = 120, phases = { { "slam", "line" }, { "wave", "line" } }, color = { 255, 150, 180 }, stars = 14, gap = 2 },
	wyrm = { id = "wyrm", name = "Magma Wyrm", hpK = 120, time = 120, phases = { { "line", "line" }, { "slam", "wave" }, { "line", "wave", "slam" } }, stat = "magma", color = { 255, 110, 40 }, stars = 16, gap = 1.9 },
	kraken = { id = "kraken", name = "Gumdrop Kraken", hpK = 300, time = 120, phases = { { "slam", "slam" }, { "line", "wave" }, { "slam", "wave", "line" } }, stat = "sugar", color = { 255, 120, 200 }, stars = 18, gap = 1.8 },
	captain = { id = "captain", name = "The Drowned Captain", hpK = 200, time = 150, phases = { { "line", "slam" }, { "flood", "line" }, { "wave", "slam", "flood", "line" } }, stat = "echoes", color = { 90, 255, 160 }, stars = 30, gap = 1.7 },
} :: { [string]: Boss }
Config.BossOrder = { "golem", "serpent", "crab", "leviathan", "guardian", "wyrm", "kraken", "captain" }
Config.DEN_COOLDOWN = 45 * 60 -- REF: 45 minute return timer
Config.HEARTS = 3

-- Local currency needed before a region boss will fight you.
Config.BossNeed = {
	golem = nil, serpent = { cur = "gems", amount = 500 }, crab = { cur = "bubbles", amount = 500 },
	leviathan = { cur = "fish", amount = 1e5 }, guardian = { cur = "fish", amount = 1e9 },
	wyrm = { cur = "magma", amount = 3e8 }, kraken = { cur = "sugar", amount = 3e14 }, captain = { cur = "echoes", amount = 1e11 },
} :: { [string]: { cur: string, amount: number }? }

-- ---------------------------------------------------------------- voyages (rebirths)
Config.VOYAGE_PRICE = 6 -- each voyage also costs this multiple of the cash curve at the boss (REF: a cash price on the button)
Config.Voyages = { -- REF: 1 = x1K, 6 = x100B, 7 = x1T, 8 = x10T cash; the first also gives x3 fuel. The rest are ours.
	{ cash = 1e3, other = { fuel = 3 } },
	{ cash = 1e5, other = { gems = 3, fuel = 2 } },
	{ cash = 1e7, other = { bubbles = 3, gems = 2 } },
	{ cash = 1e8, other = { fish = 3, bubbles = 2 } },
	{ cash = 1e10, other = { fish = 5, luck = 1.25 } },
	{ cash = 1e11, other = { magma = 4, luck = 1.25 } },
	{ cash = 1e12, other = { fish = 3, luck = 1.25 } }, -- REF: rebirth 7 has no sugar bonus
	{ cash = 1e13, other = { echoes = 4, luck = 1.25 } },
} :: { { cash: number, other: { [string]: number } } }

-- Echo rites: resets echoes, their board and wrecks only (REF: soul rites)
Config.Rite = { base = 5e3, growth = 12, cash = 3, echoes = 2.5, max = 8 }

-- ---------------------------------------------------------------- merchants
Config.MERCHANT_WINDOW = 10 * 60
export type Ware = { id: string, name: string, desc: string, icon: string, weight: number, price: { cur: string, amount: number?, seconds: number? }, potion: string?, slot: string?, stars: number?, give: { cur: string, seconds: number }? }
Config.Wares = {
	{ id = "pCash", name = "Cash Tonic", desc = "x2 Cash for 15 min", icon = "🧪", weight = 10, price = { cur = "cash", seconds = 120 }, potion = "cash" }, -- REF: 15 min cash potion
	{ id = "pLuck", name = "Lucky Brew", desc = "x2 Cargo Luck for 15 min", icon = "🍀", weight = 8, price = { cur = "cash", seconds = 180 }, potion = "luck" },
	{ id = "pRank", name = "Recruiter's Rum", desc = "x2 Rank Luck for 15 min", icon = "🍹", weight = 6, price = { cur = "stars", amount = 8 }, potion = "rank" },
	{ id = "pLocal", name = "Harvest Elixir", desc = "x2 resources for 15 min", icon = "⚗️", weight = 6, price = { cur = "stars", amount = 10 }, potion = "local" },
	{ id = "cashBag", name = "Cash Bag", desc = "10 min of income now", icon = "💰", weight = 7, price = { cur = "stars", amount = 6 }, give = { cur = "cash", seconds = 600 } },
	{ id = "slotA", name = "Second Berth", desc = "Equip one more crew rank, forever", icon = "🎖️", weight = 5, price = { cur = "stars", amount = 25 }, slot = "a" },
	{ id = "slotB", name = "Third Berth", desc = "Equip one more crew rank, forever", icon = "🏅", weight = 4, price = { cur = "stars", amount = 60 }, slot = "b" },
	{ id = "slotC", name = "Fourth Berth", desc = "Equip one more crew rank, forever", icon = "👑", weight = 3, price = { cur = "stars", amount = 120 }, slot = "c" },
} :: { Ware }
Config.WareById = {} :: { [string]: Ware }
for _, w in Config.Wares do
	Config.WareById[w.id] = w
end
Config.Stocks = { m1 = { "pCash", "pLuck", "pRank", "cashBag", "slotA" }, m2 = { "pCash", "pLuck", "pRank", "pLocal", "cashBag", "slotA", "slotB" }, m3 = { "pLuck", "pRank", "pLocal", "cashBag", "slotA", "slotB", "slotC" } } :: { [string]: { string } }
Config.POTION_TIME = 15 * 60
Config.Potions = {
	cash = { name = "Cash x2", icon = "🧪", stats = { cash = 2 } },
	luck = { name = "Luck x2", icon = "🍀", stats = { luck = 2, fishLuck = 2 } },
	rank = { name = "Rank Luck x2", icon = "🍹", stats = { rankLuck = 2 } },
	["local"] = { name = "Resources x2", icon = "⚗️", stats = { fuel = 2, gems = 2, bubbles = 2, fish = 2, magma = 2, sugar = 2, echoes = 2 } },
} :: { [string]: { name: string, icon: string, stats: { [string]: number } } }

-- Star shop: always in stock, for stars. Everything sold for Robux is in ShopData.luau.
Config.StarShop = { "pCash", "pLuck", "pRank", "pLocal", "cashBag" }

-- ---------------------------------------------------------------- playtime gifts (REF: card grid of six)
Config.Gifts = {
	{ at = 2 * 60, potion = "cash" }, { at = 6 * 60, stars = 5 }, { at = 12 * 60, potion = "luck" },
	{ at = 20 * 60, stars = 10 }, { at = 35 * 60, potion = "local" }, { at = 60 * 60, stars = 25 },
} :: { { at: number, potion: string?, stars: number? } }

-- ---------------------------------------------------------------- milestones
export type Mile = { id: string, group: string, name: string, stat: string, goal: number, stars: number }
Config.Miles = {} :: { Mile }
local function miles(group: string, stat: string, label: string, goals: { number }, stars: number)
	for i, g in goals do
		table.insert(Config.Miles, { id = `{stat}{i}`, group = group, name = string.gsub(label, "#", tostring(g)), stat = stat, goal = g, stars = stars + i })
	end
end
miles("Route", "maxPiece", "Open # passages", { 10, 40, 70, 110, 230, 360, 490, 620, 745, 870, 940, 1010 }, 1) -- REF: "70 PIECES!", "110 PIECES!"
miles("Crew", "rankRolls", "Roll # crew ranks", { 10, 100, 500, 2000, 10000 }, 1)
miles("Salvage", "crates", "Salvage # crates", { 100, 2000, 20000, 200000, 2000000 }, 1)
miles("Salvage", "shinies", "Shiny items found: #", { 1, 10, 30, 60, 100 }, 2)
miles("Fishing", "catches", "Catch # times", { 10, 200, 2000 }, 2)
miles("Guardians", "bossWins", "Beat # guardians", { 1, 5, 12, 25 }, 3) -- REF: five and twelve bosses
miles("Guardians", "denWins", "Beat Prickle # times", { 1, 3, 10 }, 3) -- REF: puffer three times
miles("Voyage", "voyage", "Finish voyage #", { 1, 2, 3, 4, 5, 6, 7, 8 }, 3)

-- ---------------------------------------------------------------- fish
Config.Fish = {
	{ name = "Herring", odds = 1, value = 1 }, { name = "Ice Cod", odds = 4, value = 4 }, { name = "Silver Salmon", odds = 12, value = 14 },
	{ name = "Crystal Eel", odds = 40, value = 50 }, { name = "Lantern Fish", odds = 150, value = 200 }, { name = "Ghost Tuna", odds = 700, value = 1000 },
	{ name = "Royal Marlin", odds = 4000, value = 6000 }, { name = "Moon Whale", odds = 50000, value = 80000 },
}
Config.FISH_TIME = 2
Config.PEARL_COST = 1000 -- fish for the first pearl; pearls = sqrt(fish / this)

-- ---------------------------------------------------------------- pickup fields
Config.Fields = {
	fuel = { cur = "fuel", stat = "fuelCount", every = 0.4, value = 1, goldOdds = 20, goldMult = 10, auto = "autoFuel" },
	gems = { cur = "gems", stat = "gemPlots", every = 8, value = 1, grid = true, goldOdds = 30, goldMult = 5, auto = "autoGems" },
	echo = { cur = "echoes", stat = "echoCount", every = 0.4, value = 1, goldOdds = 25, goldMult = 10, auto = "none" },
} :: { [string]: { cur: string, stat: string, every: number, value: number, grid: boolean?, goldOdds: number, goldMult: number, auto: string } }
-- The forge fills a gauge; stand in the ring to collect it (REF). The works pays out nonstop.
Config.FORGE_CAP = 480 -- REF: gauge "?/480" with one tower
Config.FORGE_RATE = 2
Config.FACTORY_RATE = 4 -- REF: "4 Sugar/sec" with the first machine
Config.BUBBLE_RATE = 1 -- per second per den level after the first Puffer win
Config.DEN_BUBBLES = 120 -- seconds of bubbles paid per win

Config.StatBase = {
	cash = 1, cashSpeed = 1, walk = 24, fuel = 1, fuelCount = 5, rankLuck = 1, rankSpeed = 1, gemGrow = 1, gems = 1, gemPlots = 4,
	bubbles = 1, crates = 1, damage = 1, fish = 1, fishSpeed = 1, fishLuck = 1, luck = 1, hearts = Config.HEARTS, pearls = 1,
	magma = 1, magmaCap = 1, shiny = 1, range = 5, sugar = 1, echoes = 1, echoCount = 4, salvageSpeed = 1, slots = 1,
} :: { [string]: number }

return Config
