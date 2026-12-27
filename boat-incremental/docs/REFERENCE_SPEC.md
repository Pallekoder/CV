# Reference spec: the train game, and its boat version

Reference: "100% COMPLETING Roblox train incremental..." by OTTER EXTENDED (3:06:54),
https://www.youtube.com/watch?v=6fePzi2h78Q. The game's own name is still unknown.

Every fact carries one tag:

| Tag | Meaning |
|---|---|
| **SEEN** | Readable in a video frame |
| **SAID** | From the narration, via the ChatGPT handoff; auto-captions can mishear |
| **LIKELY** | Inferred from what is seen or said |
| **UNKNOWN** | No evidence. Must be captured, or designed by us and labelled as ours |

The creator was boosted (gamepasses, packs, group luck), so his times are faster than a free player's.

## 1. Core loop

1. Cash arrives every second without input. SEEN
2. Cash buys the next piece of track; the train follows along it. SEEN, SAID
3. The top bar counts pieces: "next room in N", then "boss in N". SEEN. That N means pieces is LIKELY.
4. Rooms open beside the track. Each holds one system (dig, coal, ranks, tree...). SEEN
5. When track gets too expensive, go back and upgrade the rooms. SAID
6. The region's boss gives a key; the key allows a rebirth; the rebirth opens the next region. SEEN for region 1.

The whole line is **1010 pieces** (map panel "Your Line 860/1010"). SEEN

## 2. Regions, in order

Room counts are tiles on the map menu.

| # | Region | Look | Map rooms | New systems | Boss |
|---|---|---|---|---|---|
| 1 | Mushroom Grove | Purple cave, pink mushrooms | 7 | Ticket office, dig, coal, tree, ranks | Rockslide Golem (SEEN) |
| 2 | Amber Canyon | Orange rock, cacti | 6 | Canyon dig, fossil dig, crystal garden, merchant, automation | UNKNOWN name |
| 3 | Coral Lagoon | Teal, coral | 6 | Reef dig and a second dig, Puffer Den, bubbles, lagoon ranks | Giant red crab (SEEN) |
| 4 | Frost Peaks | Dark blue, ice | 6 | Ice fishing, pearls, frost dig | Frost Yeti (SAID) |
| 5 | Blossom Forest (second word LIKELY) | Red shrine, pink blossom | 6 | Blossom dig, second merchant, blossom ranks, koi shrine | Shrine guardian (SAID, LIKELY this region) |
| 6 | Magma Forge | Dark red, gold, forge | 6 | Magma, forge upgrades, cinder dig | Magma Dragon (SEEN) |
| 7 | Candy Caverns | Hot pink, candy canes | 5 | Sugar factory line, candy dig | UNKNOWN name |
| 8 | Haunted Hollow | Dark purple, ghost green | UNKNOWN | Souls, graves, rites, ghost dig, ghost ranks | Final boss, UNKNOWN name |

Track positions known: "110 PIECES!" shown early in Amber Canyon (SEEN 11:55); a room at 120 (SAID 6:38,
conflicts with 110 being in Amber unless it was the target ahead); 500 near Frost (SAID 53:19);
891 around the start of Haunted (SAID 2:41:12). Boundaries of each region: UNKNOWN.

**Correction to the handoff:** its chapter plan has 7 regions. It leaves out Blossom, which the map menu
(1:42:48) and frames from 1:03 to 1:09 show between Frost and Magma. This spec uses 8.

## 3. Systems

### Dig zones (cargo)
- A dirt rectangle with a glowing border. Standing in it digs repeatedly with a shovel. SEEN
- Left board: cargo table with name, odds and boost, about 10 rows, plus an "N rolled" total. SEEN
- Right board: "Buffs", the total boost from the collection. At 5:20: Cash 32.488x, Coal 2.848x,
  Cargo Luck 1.27x (last digits unclear), "11 crates every 0.5s". SEEN
- Wall board: three cargo upgrades (amount, speed, luck). SEEN; exact names unclear.
- Partly readable names. Grove: Pine Logs, Apple Crate, Honey Jars, Copper Ore, Star Seed (rarest; 1 in 300
  SAID). Fossil: Ammonite, Raptor Claw, Dino Egg, T-Rex Tooth, Meteorite.
- Shiny versions unlock after rebirth 2 and survive rebirths. SAID

### Coal
- Cyan bordered area with lumps on the ground; walk over to collect; rare golden ones. SEEN, SAID
- Upgrades: value, lump count, spawn. Coal also multiplies cash. SAID

### Ranks
- Slot machine, "Roll a Rank" $1.1K. Titles show above the player's head. SEEN
- Known odds: Lamp Lighter 1 in 7, Ticket Inspector 1 in 1K (digit slightly unclear), Stoker 1 in 2K,
  Rail Baron 1 in 1M. Best in the first pool 1 in 10M (SAID). Also Sleeper Layer, Coal Shoveler, Porter.
- Rank Luck max 10 = x2. Rank Speed max 10 = 1.5 s per roll. SEEN
- Rare rolls play a "SOMETHING RARE..." reveal. SEEN
- Auto-roll in the room first, then anywhere. A merchant item adds an equip slot. SAID

### Upgrade tree
- Physical tiles on the floor in 3 columns, joined by connectors; step on one to buy. SEEN
- Borders: teal = owned, dark = locked. White = affordable and yellow = not yet affordable are LIKELY.
- Each tile is one multiplier, named with Roman numerals. SEEN: More Sugar III x1.5, IV x2, V x2, VI x2;
  More Cash XXXVII x2 and a later one x3; Coal Value III x2; Cargo Luck VIII x2; More Cargo IX x1.5 crates.
- So there are at least 37 "More Cash" tiles over the game. Each region adds its own stretch of tree. LIKELY

### Automation hall
- Row of framed posters headed "AUTOMATION" and "SPECIAL UPGRADES", each a one-time buy. SEEN
- Auto cash, auto coal, auto boards; "keep X after rebirth" upgrades. SAID

### Later systems

| System | How it works |
|---|---|
| Crystal garden | Grid of round plots, some locked; crystals grow and are collected; auto later. SEEN |
| Merchant | Striped stall; timed stock of 3 or more items with quantities. SEEN |
| Puffer Den | Side boss in a round arena: hearts, jump over hazards, 2 phases, red telegraph lines, 45 min cooldown, pays bubbles. SEEN, SAID |
| Fishing | Stand on the glowing end of a pier; catches add fish; fish boost cash and trade into pearls. SEEN, SAID |
| Fish awakening | Fishing anywhere at 25% speed. SAID |
| Magma | Made at the forge; spent on its own boards; auto-buy later. SAID |
| Sugar factory | Machines along a conveyor line; belt and cooker speed; gate costs 300T sugar. SEEN, SAID |
| Souls and graves | Souls appear in a ring area; graves add bonuses; "Soul Rites" is a small prestige that resets only souls and graves. SEEN, SAID |

### Bosses
- Gate shows the boss name and requirements. Fight has a health bar, a timer and player hearts. SEEN
- Damage scales with a stat (fish, for the Yeti). SAID
- Win screen: "BOSS BEATEN / THE VAULT KEY IS YOURS". SEEN
- Health, damage, attack patterns: UNKNOWN.

### Rebirth
- Rebirth 1: x1K Cash (SEEN) and x3 Coal (SAID), unlocks Amber Canyon (SEEN).
- Keeps ranks, boss kills, automation, stats. Resets track, cash and some early boards. SAID
- Times in the video: 1st 9:25, 2nd 22:21, 3rd 39:12, one at 1:08:51, 7th discussed about 1:45. SAID
- Other rebirth multipliers: UNKNOWN.

## 4. Screen layout (SEEN)
- Top centre: progress bar with room dots, red boss dot, avatar marker, region name and distance.
- Left: Shop, Inventory (Q), Map (T), Cargo, Profile, Settings.
- Right: stacked currency bars with amount and rate; the purple star bar is always last.
- Bottom centre: Auto and Roll toggles. Bottom left: timed gift, luck bonuses, active potions.
- Map: rooms grouped by region, tap to teleport; side panel "Your Line N/1010".
- Tutorial prompts, in order: buy the next piece of track; go inside Ticket Office; open the Map to
  teleport; buy a tile on the tree; roll for a rank; fight the Rockslide Golem.
- Leaderboards on a wall in the starting area.

## 5. Economy samples (SEEN)

| Moment | Cash | Per second | Star |
|---|---|---|---|
| Early region 1 | 587 | 70 | 2 |
| Region 1, before rebirth | 1.66B | 30.7M | 17 |
| Region 1, after rebirth 1 | 11.9T | 210B | 27 |

Gate at 4:31: "need 15.1K/s" while earning 6.68K/s, so some gates check **income**, not cash. SEEN
Price growth per track piece: UNKNOWN. A similar game, Tunnel Incremental, uses about x1.10 per step.

## 6. Boat version

Same structure and numbers wherever they are known; original names, models, art and code.

| Train game | Boat game |
|---|---|
| Track piece | Stretch of canal between buoys |
| Train that improves | Boat that improves into a mega yacht |
| Wooden walkway by the track | Dock boardwalk by the water |
| Ticket office | Harbour office |
| Dig zone | Salvage zone |
| Coal | Fuel barrels |
| Conductor ranks | Crew ranks, Deckhand to Admiral |
| Tree, automation hall, merchant | Shipyard chart, crew hall, trading dock |
| Rock pile gate and golem | Wreck-blocked sea gate and guardian |
| Rebirth | New Voyage |

| # | Water region | Replaces | Boat on arrival |
|---|---|---|---|
| 1 | Glowcap Grotto | Mushroom Grove | Leaky rowboat |
| 2 | Sunstone Canyon | Amber Canyon | Motor dinghy |
| 3 | Coral Shallows | Coral Lagoon | Speedboat |
| 4 | Glacier Sound | Frost Peaks | Cabin cruiser |
| 5 | Lantern Gardens | Blossom | Sport yacht |
| 6 | Ember Straits | Magma Forge | Superyacht |
| 7 | Sugar Coast | Candy Caverns | Mega yacht: pool, helipad |
| 8 | Phantom Deep | Haunted Hollow | Crazy yacht: slides, jets, neon, submarine bay |

The boat should also change several times inside each region, so upgrades are always visible.

## 7. Still needed for a true 1:1

Full-resolution pauses at these moments settle most unknowns, best first. Times are from the video.

| Time | What to capture |
|---|---|
| 0:00-0:50 | Price of each early track piece (3 or more in a row) |
| 0:24-0:45, 4:36 | Ticket office upgrades: names, levels, prices |
| 1:38, 9:52 | Grove cargo table and cargo upgrades board |
| 2:28, 6:10 | Coal boards |
| 3:05, 16:51 | Tree tiles: names, effects, prices |
| 3:29 | Rank machine and full rank list (Inventory) |
| 8:25-8:55 | Golem gate requirements and the fight |
| 9:00-9:20 | Rebirth screen: keeps and resets |
| 12:20, 14:48 | Canyon and Fossil tables |
| 12:57 | Crystal garden boards |
| 17:28 | Every automation poster |
| 18:42, 2:34:12, 2:38:06 | Map menu, scrolled through every region |
| 31:20-32:10 | Puffer Den fight |
| 36:35 | Merchant stock |
| 38:39 | Crab fight |
| 47:29, 1:02:18 | Fishing boards and automation posters |
| 1:36:50 | Magma Dragon gate |
| 2:13:26, 2:20:13 | Candy factory boards |
| 2:43-2:58 | Souls, graves, Soul Rites |
| 3:03:24-3:03:55 | Final boss |

## 8. Second pass (V2 frames, 298 images)

These readings replace anything above that disagrees. "Measured" means taken from pixel positions, about +-3 pieces.

**Track**
- "Next room in N" counts from where the player **stands**. The bar's fill is the track built; the marker is the player. LIKELY
- Rooms sit at about 8, 24, 40, 56 and 71% of a region, about 20 pieces apart, boss at about 89%. Measured
- Region ends, measured: 110, 230, 360, 490, 620, 745, 870, 1010. Haunted Hollow has 5 rooms. SEEN
- **Late track costs the local resource, not cash.** SEEN: 260 Souls for piece 898; 3.1B Sugar near the Candy tree.
  LIKELY: about 1.4T Souls near piece 1000.
- Pop-ups every 10 pieces: "70 PIECES!", "110 PIECES!", "830 PIECES!", "940 PIECES!". SEEN

**Room order**

| Region | Rooms |
|---|---|
| Amber | Canyon dig, crystal garden, fossil dig, merchant, automation, boss |
| Coral | Reef dig, Puffer Den, tree, Sunken dig, ranks, crab |
| Frost | Frost dig, fishing, tree, Glacier dig, special upgrades, Yeti |
| Blossom | Lantern dig, tea merchant, Koi Shrine with pearl awakening, Temple dig, ranks, Guardian |
| Magma | Forge, Cinder dig, tree IV, Obsidian dig, automation, Magma Dragon |
| Candy | Factory, candy dig, sweet shop, tree, boss |
| Haunted | Soul graveyard, ghost dig, tree VI, seance ranks, boss |

**Systems**
- Magma: a boiler fills a gauge (cap 480 early, 128M at 5 towers); stand in the ring to collect. Up to 8 towers,
  "NEXT TOWER x3 FILL". SEEN
- Sugar: machines are bought one by one on pads along the line; 4/sec with the first, 9/sec with the second. Boards: Line Speed,
  Carry More, Quality. SEEN, names slightly unclear
- Rebirth button also has a cash price. LIKELY
- Shiny Cargo is a poster you buy. Trees also hold Swift Feet (+4 walk speed), Pickup Range and Shiny Chance. SEEN
- Every upgrade column has two buttons, LIKELY buy one and buy max. Walk Speed has 5 levels. LIKELY
- Boss prompt: "Are you sure you want to fight...". Playtime gifts: a card grid. SEEN
- Top ranks: 1 in 10M and 1 in 1M. SEEN

## 8b. Third pass (V3, one frame every 10 s)

- **Every region boss is fought twice:** win, key, rebirth, rebuy that region's track, win again, enter the next region. LIKELY for all, SEEN for most
- **A rebirth resets the track to the start of the current region**, not to zero. LIKELY
- **There are 8 rebirths.** SEEN: 6 = x100B cash and Candy, 7 = x1T and Haunted, 8 = x10T
- Boss names SEEN: Rockslide Golem, Sandstone Serpent, Spider Crab, Frost Yeti, Guardian Lion, Magma Dragon, Caramel Colossus,
  Lantern Wraith. Fights last 10-30 s, about two phases, "ENRAGED!" on the second
- Attack prompts SEEN: red lane, red fan, "GET IN A BUBBLE!" with safe circles, expanding ring with "JUMP!"
- Time per region in minutes: Grove 22, Canyon 18, Lagoon 16, Frost 39, Blossom 11.5, Magma 20, Candy 39, Haunted 20
- The train changes only once on screen (red to glowing blue). Our boat's steady growth into a yacht is our own addition
- No ending scene is shown; the video stops at an unbought "1.4T Souls" piece

## 8c. Clear screenshot: Frost tree (user, IMG_4294)

All SEEN. Door side first, three columns left to right:

| Row | Left | Middle | Right |
|---|---|---|---|
| 1 | Cargo Luck VII x2 | More Cash XIX x2 | More Fish I x2 |
| 2 | More Cash XX x2 | Fish Luck I x1.5 | Fish Value I x2 |
| 3 | Rank Speed III x1.25 | More Cargo VII x2 crates per roll | More Cash XXI x2.5 |
| 4 | More Cash XXII x3 | Faster Fishing I x1.25 | More Fish II x2 |
| 5 | Fish Value II x3 | More Cash XXIII x3 | Fish Luck II x1.5 |
| 6 (step up) | Cargo Luck VIII x2 | More Cash XXIV x3 (last digit unclear) | More Fish III x2 (unclear) |
| 7 | Rank Luck IV x1.? | More Cash XXV x4 | Swift Feet VI |

- A further section behind a fence: "REACH PIECE 500 TO UNLOCK". Contents unknown
- Resources there: cash 1.95Dd at +52.8Ud/s, fish 128M at +2.26M/s, 77 stars
- HUD bottom left: gift timer, Milestones, "20% Luck", "0% Luck" (friends icon), three potion timers (cash 42:44, two at 12:47)
- HUD bottom centre: "Auto: Off", "Roll: On". Bottom right: yellow Stop button and a sideways rank reel with a pointer; cards show
  title and odds, border coloured by rarity: Coral Engineer 1 in 250, Beacon Keeper 1 in 600
- Over the head: "[Leviathan Tamer]" in the title's colour, then name and star count ("OTTER *3")
- Every resource bar has its own per-second tag; the map marker is the player's face

## 8d. Shop (about 25 frames, enlarged; wording mostly unreadable)

Red header "Shop" with a **Robux / stars switch**, star balance and close button. Switching to stars turns every green price button
purple (SEEN 1:27:00): items can be bought with either. Nearly every item has a **gift button** beside its price. SEEN
One long scrolling page, in this order:

| Section | What is there | Certainty |
|---|---|---|
| Featured bundle | Wide card, old price struck out, red tag. Purple with gold art early, blue at 2:18:00, so it changes | SEEN |
| VIP | Wide yellow card with crown and **three** stacked price buttons, each giftable | SEEN; "VIP" LIKELY; what the three are is unknown |
| Void Pack | Black and purple. Five exclusive titles with odds, about 62.5 / 28 / 6 / 3 / 0.5 %, [Nova] second, the rarest framed. Buttons for one, several, many | SEEN; exact odds unclear |
| Passes | Wide green (cash art); then six half cards: blue, grey, orange, blue, blue, orange; then a wide orange card. "Owned" tags | SEEN: 8 passes. What each does is unreadable |
| Potions | Four cards: green, purple, orange, pink | SEEN |
| Cash | Three cards of growing size | SEEN |
| Codes | Blue card with a text box and a green button | SEEN |

- Opening several packs: dark purple screen, eight reels side by side, then the best result with a button. SEEN 1:40:30
- Offer pop-ups: a starter offer at 13:40 (cash, crown, potions, red discount tag, green buy and grey "no" button), and a potion offer
  at 40:50 with "Don't show this again". SEEN
- Bought potions go to the Inventory and are used from there, one or more at a time. SEEN 1:41:30, 1:53:20

## 9. What our build does where the reference is unknown
Prices, growth rates, boss health, attack patterns, later rebirth multipliers and most odds are **our own design**, tuned by
simulation. In `Config.luau`, values taken from the reference carry a `REF` comment; everything else is ours.
