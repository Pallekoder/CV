#!/usr/bin/env python3
"""Santa's Workshop Tycoon: pacing sim + Catalog exporter. Owner: economy.

    python3 qa/sim/model.py              timeline (seed 1) + target checks + variants + seed spread
    python3 qa/sim/model.py --export     write src/ReplicatedStorage/Shared/Config/Catalog.luau
    python3 qa/sim/model.py --check      exit 1 if Catalog.luau on disk differs from the data below
    python3 qa/sim/model.py --seeds 40   robustness over 40 seeds
    python3 qa/sim/model.py --quiet      checks only, no per-purchase timeline
    python3 qa/sim/model.py --tables     Markdown price/rate tables for design/ECONOMY.md

The DATA section is the single source of truth for every price and rate in the game.
Edit numbers here, re-run the sim, then `--export`. Never hand-edit Catalog.luau.

Model (discrete events, exact times):
  * Items flow: dropper -> Turn Gate -> belt 1 end (sell) | tube 1 -> Wrap stop -> belt 2 end (sell)
    | tube 2 -> Sorter -> chute -> bay pile (or sell bin) -> sleigh. Transit = track length / speed.
  * Queues have physical caps (2.8-stud gap): 3 toys between the spout and the Turn Gate (the dropper
    stalls), ~38 items between the gate and the wrap table, ~22 between the table and the sorter,
    40 items per plot on tracks (LineService cap), pileMax per bay pile (overflow sells in the bin).
  * The player is ONE worker. Hand jobs cost HAND seconds. With 2 hand jobs the player batches:
    stays while the station has work, walks (TRAVEL) to another station when its backlog reaches a
    batch or the current one has been idle IDLE_WAIT seconds. Buying = walking to the pad (PAD_WALK)
    or tapping the machine (UPGRADE_TAP); the line keeps flowing (and stalls) meanwhile.
  * Elves walk in (ELF_WALK) and work at Rates.elf x upgrade multipliers.
  * Purchase policy "greedy": target = cheapest available non-decor item (pad or upgrade); buy it
    when affordable; buy the cheapest decor pad when it costs < DECOR_RULE x target and is affordable.
    "minimal": only pads + the upgrades some pad requires. Variants: no decor, slow hands (x1.5),
    old random tags (before the adopted rule). "First payout" is timed from the dropper going live.
"""
import argparse
import heapq
import math
import os
import random
import statistics
import sys
from collections import deque

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
CATALOG_PATH = os.path.join(ROOT, "src", "ReplicatedStorage", "Shared", "Config", "Catalog.luau")

# =====================================================================================
# 1. DATA (exported to Catalog.luau)
# =====================================================================================

# id, display name, base value ($). Unlock order. The i-th unlocked toy has mix weight i.
TOYS = [
    ("ToyTrain", "Toy Train", 5),
    ("TeddyBear", "Teddy Bear", 8),
    ("RockingHorse", "Rocking Horse", 12),
    ("ToyRobot", "Toy Robot", 18),
    ("ToyPlane", "Toy Plane", 26),
    ("JackInTheBox", "Jack-in-the-Box", 38),
]

# Level n = the first n entries bought. Dropper entry 1 is the base machine (level 1 when built).
# WrapBelt / Sorter / Loader start at level 0. Effect fields:
#   interval (s between drops, from this level on), addToy (toy id), mult (value x of that room's stage),
#   work (job seconds x, hand and elf), beltSpeed (Belt2 studs/s from this level on, like interval),
#   chute (adds a sorter colour), unlock (Layout.UnlockBuilds key built on purchase), perTap (gifts per tap).
UPGRADES = {
    "Dropper": [
        dict(name="Toy Dropper", desc="Drops a Toy Train every 3 s.", price=0, interval=3.0, addToy="ToyTrain"),
        dict(name="Oiled Gears", desc="Drops a toy every 2.6 s.", price=15, interval=2.6),
        dict(name="Teddy Bear Mould", desc="Adds Teddy Bears ($8).", price=60, addToy="TeddyBear"),
        dict(name="Bigger Cogs", desc="Drops a toy every 2.3 s.", price=140, interval=2.3),
        dict(name="Rocking Horse Mould", desc="Adds Rocking Horses ($12).", price=320, addToy="RockingHorse"),
        dict(name="Steam Boiler", desc="Drops a toy every 2.0 s.", price=700, interval=2.0),
        dict(name="Toy Robot Mould", desc="Adds Toy Robots ($18).", price=1500, addToy="ToyRobot"),
        dict(name="Twin Pistons", desc="Drops a toy every 1.8 s.", price=3000, interval=1.8),
        dict(name="Toy Plane Mould", desc="Adds Toy Planes ($26).", price=8500, addToy="ToyPlane"),
        dict(name="Turbo Spout", desc="Drops a toy every 1.6 s.", price=16000, interval=1.6),
        dict(name="Jack-in-the-Box Mould", desc="Adds Jack-in-the-Boxes ($38).", price=24000, addToy="JackInTheBox"),
    ],
    "WrapBelt": [
        dict(name="Bow Machine", desc="Ties the bows for you: wrapping 15% quicker, wrapped gifts x1.15.",
             price=450, work=0.85, mult=1.15),
        dict(name="Gold Ribbon", desc="Wrapped gifts are worth x1.25.", price=1100, mult=1.25),
        dict(name="Bigger Paper Rolls", desc="Wrapping 30% quicker and fancier folds: wrapped gifts x1.15.",
             price=2400, work=0.7, mult=1.15),
        dict(name="Glitter Paper", desc="Wrapped gifts are worth x1.25.", price=6500, mult=1.25),
    ],
    "Sorter": [
        dict(name="Blue Chute", desc="Adds a Blue chute. Gifts now get Blue tags too.", price=5000, chute="Blue", unlock="ChuteBlue"),
        dict(name="Gold Chute", desc="Adds a Gold chute. Gifts now get Gold tags too.", price=11000, chute="Gold", unlock="ChuteGold"),
        dict(name="Shiny Tags", desc="Foil tags that sparkle: sorted gifts are worth x1.2.", price=22000, mult=1.2),
    ],
    "Loader": [
        dict(name="Toss Two", desc="Each tap loads two gifts, packed neatly: loaded gifts x1.15.", price=8000,
             perTap=2, mult=1.15),
        dict(name="Jingle Bells", desc="Loaded gifts are worth x1.25.", price=14000, mult=1.25),
    ],
}

RATES = {
    # Server-side validation minimums (anti-autoclick), NOT the human pace the sim assumes (see HAND).
    "turnHand": 0.25,        # min s between accepted turn taps
    "wrapMinSeconds": 1.2,   # min s for a whole 3-step wrap (x WrapBelt work mults)
    "sortHand": 0.25,        # min s between accepted sort taps
    "loadHand": 0.3,         # min s between accepted load taps
    # Elf seconds per item (x the room's upgrade work mults). Turner: per toy (avg 1.1 taps).
    "elf": {"turner": 1.0, "wrapper": 1.6, "sorter": 0.9, "loader": 0.8},
    "elfWalkSpeed": 10,      # studs/s, door -> work spot
    "beltSpeed": {"Belt1": 10, "Belt2": 8, "Tube": 14, "Sort": 14},  # studs/s
    "itemGap": 2.8,          # studs between queued items
    "damageChance": 0.25,
    "damageGrace": 3,        # the first N toys of a fresh plot are never damaged (clean first lesson)
    # Landing facing (degrees off correct) and chance. 90/270 need one tap, 180 needs two.
    "facing": [{"angle": 90, "chance": 0.45}, {"angle": 270, "chance": 0.45}, {"angle": 180, "chance": 0.10}],
    "toyWeightStep": 1,      # weight of the i-th unlocked toy = i * step (newer toys likelier)
    "startChutes": ["Red", "Green"],
    "sleighCapacity": 90,
    "pileMax": 12,           # gifts waiting on one bay pile; extra gifts sell in the bin (x sort)
}

MULT = {
    "damagedUnchecked": 0.25,
    "damagedFlagged": 0.5,
    "repaired": 1.0,
    "magic": 1.5,
    "wrap": 2,
    "sort": 1.5,
    "load": 1.5,
}


def _pad(id, name, price, dept, kind, order, owned=(), levels=None, counters=None):
    req = {}
    if owned:
        req["owned"] = list(owned)
    if levels:
        req["levels"] = dict(levels)
    if counters:
        req["counters"] = dict(counters)
    return {"id": id, "name": name, "price": price, "dept": dept, "kind": kind, "requires": req, "order": order}


# dept = the department the pad's thing belongs to (a hire's dept is the job the elf takes over).
# order = intended purchase order (guide arrow): gameplay 1..15, decor 101.. grouped by dept.
GAMEPLAY_PADS = [
    _pad("Belt1", "Conveyor Belt", 0, 1, "belt", 1),
    _pad("Dropper", "Toy Dropper", 0, 1, "machine", 2, owned=["Belt1"]),
    _pad("Checker", "Damage Checker", 40, 1, "attachment", 3, owned=["Dropper"], levels={"Dropper": 2}),
    _pad("Repairer", "Repairer", 100, 1, "attachment", 4, owned=["Checker"], levels={"Dropper": 3}),
    _pad("Magic", "Magic Maker", 200, 1, "attachment", 5, owned=["Repairer"], levels={"Dropper": 4}),
    _pad("Belt2", "Wrapping Belt", 550, 2, "belt", 6, owned=["Checker", "Repairer", "Magic"]),
    _pad("HireTurner", "Hire Toy Turner", 250, 1, "hire", 7, owned=["Belt2"], counters={"wrapsByHand": 5}),
    _pad("SortRoom", "Sorting Room", 3800, 3, "room", 8, owned=["HireTurner"]),
    _pad("HireWrapper", "Hire Wrapping Elf", 2100, 2, "hire", 9, owned=["SortRoom"], counters={"sortsByHand": 5}),
    _pad("LoadRoom", "Sleigh Loading", 13000, 4, "room", 10, owned=["HireWrapper"]),
    _pad("HireSorter", "Hire Sorting Elf", 6000, 3, "hire", 11, owned=["LoadRoom"], counters={"loadsByHand": 5}),
    _pad("BayGreen", "Green Bay", 12000, 4, "bay", 12, owned=["LoadRoom"]),
    _pad("BayBlue", "Blue Bay", 18000, 4, "bay", 13, owned=["BayGreen"], levels={"Sorter": 1}),
    _pad("HireLoader", "Hire Loading Elf", 20000, 4, "hire", 14, owned=["HireSorter", "BayGreen"],
         counters={"loadsByHand": 20}),
    _pad("BayGold", "Gold Bay", 26000, 4, "bay", 15, owned=["BayBlue"], levels={"Sorter": 2}),
]

DECOR_PADS = [
    # Dept 1, Toy Preparation: a few at a time after dropper Lv2.
    _pad("D1_Floor", "Plank Floor", 30, 1, "decor", 101, owned=["Dropper"], levels={"Dropper": 2}),
    _pad("D1_Workbench", "Workbench", 40, 1, "decor", 102, owned=["Dropper"], levels={"Dropper": 2}),
    _pad("D1_Shelves", "Toy Shelves", 60, 1, "decor", 103, owned=["D1_Workbench", "Checker"]),
    _pad("D1_Walls", "Workshop Walls", 75, 1, "decor", 104, owned=["D1_Floor"], levels={"Dropper": 3}),
    _pad("D1_Lights", "Lanterns", 90, 1, "decor", 105, owned=["D1_Walls"]),
    _pad("D1_Windows", "Frosty Windows", 110, 1, "decor", 106, owned=["D1_Walls"]),
    _pad("D1_Roof", "Snowy Roof", 150, 1, "decor", 107, owned=["D1_Walls"], levels={"Dropper": 4}),
    # Dept 2, Wrapping
    _pad("D2_Floor", "Candy Tile Floor", 275, 2, "decor", 201, owned=["Belt2"]),
    _pad("D2_Racks", "Paper Racks", 330, 2, "decor", 202, owned=["Belt2"]),
    _pad("D2_Walls", "Wrapping Room Walls", 450, 2, "decor", 203, owned=["D2_Floor", "HireTurner"]),
    _pad("D2_Ribbon", "Ribbon Wall", 550, 2, "decor", 204, owned=["D2_Walls"]),
    _pad("D2_Lights", "Fairy Lights", 600, 2, "decor", 205, owned=["D2_Walls"]),
    _pad("D2_Windows", "Frosty Windows", 700, 2, "decor", 206, owned=["D2_Walls"]),
    _pad("D2_Roof", "Snowy Roof", 900, 2, "decor", 207, owned=["D2_Walls"]),
    # Dept 3, Sorting
    _pad("D3_Floor", "Stone Floor", 2100, 3, "decor", 301, owned=["SortRoom"]),
    _pad("D3_TagBoard", "Tag Board", 2500, 3, "decor", 302, owned=["SortRoom"]),
    _pad("D3_Lights", "Star Lamps", 3100, 3, "decor", 303, owned=["HireWrapper"]),
    _pad("D3_Walls", "Sorting Room Walls", 3500, 3, "decor", 304, owned=["D3_Floor", "HireWrapper"]),
    _pad("D3_Windows", "Frosty Windows", 4200, 3, "decor", 305, owned=["D3_Walls"]),
    _pad("D3_Roof", "Snowy Roof", 4900, 3, "decor", 306, owned=["D3_Walls"]),
    # Dept 4, Sleigh Loading: spread over the long last department so there is always something to buy.
    _pad("D4_Hay", "Hay Bales", 5000, 4, "decor", 401, owned=["LoadRoom"]),
    _pad("D4_Floor", "Straw Floor", 6000, 4, "decor", 402, owned=["LoadRoom"]),
    _pad("D4_Harness", "Harness Rack", 7000, 4, "decor", 403, owned=["HireSorter"]),
    _pad("D4_Walls", "Stable Walls", 8000, 4, "decor", 404, owned=["D4_Floor", "BayGreen"]),
    _pad("D4_Windows", "Frosty Windows", 8500, 4, "decor", 405, owned=["D4_Walls"]),
    _pad("D4_Lights", "Lanterns", 9000, 4, "decor", 406, owned=["D4_Walls", "BayBlue"]),
    _pad("D4_Tree", "Christmas Tree", 10000, 4, "decor", 407, owned=["BayBlue"]),
    _pad("D4_Roof", "Snowy Roof", 9500, 4, "decor", 408, owned=["D4_Walls", "HireLoader"]),
]

PADS = GAMEPLAY_PADS + DECOR_PADS

# Small lookup tables that save every service re-deriving them (exported too).
BAYS = [("Red", "LoadRoom"), ("Green", "BayGreen"), ("Blue", "BayBlue"), ("Gold", "BayGold")]
HIRES = {"Turn": "HireTurner", "Wrap": "HireWrapper", "Sort": "HireSorter", "Load": "HireLoader"}
MACHINE_PAD = {"Dropper": "Dropper", "WrapBelt": "Belt2", "Sorter": "SortRoom", "Loader": "LoadRoom"}
COUNTERS = ("toysTurned", "wrapsByHand", "sortsByHand", "loadsByHand", "giftsMade")

# =====================================================================================
# 2. SIM ASSUMPTIONS (not exported)
# =====================================================================================
HAND = {"turn": 0.8, "wrap": 2.0, "sort": 0.8, "load": 1.0}  # human s per item (turn: per toy)
AVG_TAPS = 1.1                      # 90/270 = 1 tap (90%), 180 = 2 taps (10%)
STATIONS = ("turn", "wrap", "sort", "load")
# Walk + re-aim between work spots (s). Reach is 24 studs, so the walk is short; the camera turn is not.
_HOP = {("turn", "wrap"): 3.0, ("wrap", "sort"): 2.0, ("sort", "load"): 2.5}
BAY_SWITCH = 1.5                    # player: step to another bay pile (bays 22 studs apart)
ELF_BAY_SWITCH = 1.0
PAD_WALK = 4.0                      # walk to a pad and back to the work spot
UPGRADE_TAP = 2.5                   # tap machine, read panel, buy
ELF_WALK = 6.0                      # elf walks from the door to its spot
IDLE_WAIT = 4.0                     # idle this long at a starved station -> go where any work is
BATCH = {"turn": 3, "wrap": 6, "sort": 6, "load": 6}
DECOR_RULE = 0.4                    # buy decor when price < 40% of the item being saved for
# Track lengths in studs (Layout in GAME_DESIGN 2): belt 1 = pi*18, gate at t=0.12.
LEN = {"spoutToGate": 6.8, "gateToEnd": 49.8, "tube1": 35.0, "belt2ToTable": 22.0,
       "tableToEnd": 22.0, "tube2": 42.0, "chute": 30.0}
DROP_FALL = 0.3                     # spout to belt
CHUTE_FALL = 0.5                    # belt end to sell bin
TURN_CAP = 3                        # toys that fit spout -> gate before the dropper stalls
WRAP_CAP = int((LEN["gateToEnd"] + LEN["tube1"] + LEN["belt2ToTable"]) / RATES["itemGap"])
SORT_CAP = int((LEN["tableToEnd"] + LEN["tube2"]) / RATES["itemGap"])
MAX_ITEMS = 40
# Opening: spawn (0,30) -> Belt1 pad (0,36) -> Dropper pad (8,32) -> turn spot.
START_BELT1 = 1.4                   # walk + read
BUILD = 0.6                         # rise animation; the next pad shows after it
START_DROPPER = 0.6                 # walk to the Dropper pad
START_TO_GATE = 1.0                 # walk to the turn spot
FIRST_REACTION = 1.0                # first toy: read "Tap the train to turn it!"

TARGETS = {  # minutes unless noted
    "firstPayout_s": 10, "firstPaid_s": 30, "Belt2": (8, 12), "SortRoom": (20, 25),
    "LoadRoom": (35, 40), "ending": (65, 85), "maxGap": 4, "finale": (1, 3),
}

# =====================================================================================
# 3. VALUE (mirror of src/ReplicatedStorage/Shared/Value.luau; keep in sync, tests pin both)
# =====================================================================================
TOY_VALUE = {t[0]: t[2] for t in TOYS}
STAGES = ("belt1End", "belt2End", "sortBin", "loaded")


def upgrade_product(machine, level, field):
    p = 1.0
    for up in UPGRADES[machine][:max(0, level)]:
        v = up.get(field)
        if v is not None:
            p *= v
    return p


def payout(item, stage, levels):
    base = TOY_VALUE.get(item.toy, 0)
    if base == 0:
        return 0
    if item.damaged and not item.repaired:
        v = base * (MULT["damagedFlagged"] if item.flagged else MULT["damagedUnchecked"])
    else:
        v = base * MULT["repaired"] if item.repaired else base
    if item.magic:
        v *= MULT["magic"]
    si = STAGES.index(stage)
    if si >= 1 and item.wrapped:
        v *= MULT["wrap"] * upgrade_product("WrapBelt", levels.get("WrapBelt", 0), "mult")
    if si >= 2:
        v *= MULT["sort"] * upgrade_product("Sorter", levels.get("Sorter", 0), "mult")
    if si >= 3:
        v *= MULT["load"] * upgrade_product("Loader", levels.get("Loader", 0), "mult")
    return max(1, math.floor(v + 0.5))


def dropper_interval(level):
    iv = UPGRADES["Dropper"][0]["interval"]
    for up in UPGRADES["Dropper"][:max(1, level)]:
        iv = up.get("interval", iv)
    return iv


def unlocked_toys(level):
    return [up["addToy"] for up in UPGRADES["Dropper"][:max(1, level)] if "addToy" in up]


def requires_met(pad, owned, levels, counters):
    r = pad["requires"]
    return (all(o in owned for o in r.get("owned", ()))
            and all(levels.get(m, 0) >= n for m, n in r.get("levels", {}).items())
            and all(counters.get(c, 0) >= n for c, n in r.get("counters", {}).items()))


# =====================================================================================
# 4. SIM
# =====================================================================================
class Item:
    __slots__ = ("toy", "damaged", "flagged", "repaired", "magic", "taps", "wrapped", "tag")

    def __init__(self, toy, damaged, taps):
        self.toy, self.damaged, self.taps = toy, damaged, taps
        self.flagged = self.repaired = self.magic = self.wrapped = False
        self.tag = None


def travel(a, b):
    if a == b or a is None or b is None:
        return 0.0 if a == b else 1.5
    i, j = sorted((STATIONS.index(a), STATIONS.index(b)))
    return sum(_HOP[(STATIONS[k], STATIONS[k + 1])] for k in range(i, j))


class Sim:
    def __init__(self, seed=1, decor=True, policy="greedy", hand_scale=1.0, tmax=6 * 3600, tag_rule="open"):
        self.rng = random.Random(seed)
        self.tag_rule = tag_rule  # "open": skip colours whose bay is built and full (adopted); "random": any chute
        self.decor, self.policy, self.hand_scale, self.tmax = decor, policy, hand_scale, tmax
        self.t = 0.0
        self.ev = []
        self.seq = 0
        self.money = 0.0
        self.earned = 0.0
        self.owned = set()
        self.levels = {"Dropper": 0, "WrapBelt": 0, "Sorter": 0, "Loader": 0}
        self.counters = {c: 0 for c in COUNTERS}
        self.fill = {c: 0 for c, _ in BAYS}
        self.full_at = {}
        self.turnQ, self.wrapQ, self.sortQ = deque(), deque(), deque()
        self.piles = {c: deque() for c, _ in BAYS}
        self.n = {"toTurn": 0, "toWrap": 0, "toSort": 0, "toEnd": 0, "toPile": 0, "held": 0}
        self.hired = {s: False for s in STATIONS}
        self.elf_ready = {s: False for s in STATIONS}
        self.elf_busy = {s: False for s in STATIONS}
        self.elf_bay = None
        self.pbusy = True       # opening sequence
        self.ploc = None
        self.pbay = None
        self.pidle_since = None
        self.think_pending = False
        self.dropper_waiting = False
        self.first_turn = True
        self.spawned = 0
        self.hand_times = []    # completion times of the player's hand actions
        self.recent = deque()   # (t, amount) payouts, for income rate
        self.purchases = []     # (t, label, price, kind, money_after, income_per_min)
        self.events = []        # (t, text)
        self.first_payout = None
        self.dropper_live = None
        self.end_t = None
        self.dirty = True
        self.cand_nd, self.cand_decor = [], []
        self.broke_since = None
        self.max_broke = (0.0, 0.0)  # longest stretch with nothing at all affordable (s, from)
        if policy == "minimal":
            self.need_levels = {}
            for p in GAMEPLAY_PADS:
                for m, n in p["requires"].get("levels", {}).items():
                    self.need_levels[m] = max(self.need_levels.get(m, 0), n)

    # ---- plumbing
    def at(self, dt, *ev):
        self.seq += 1
        heapq.heappush(self.ev, (self.t + dt, self.seq, ev))

    def note(self, text):
        self.events.append((self.t, text))

    def income_per_min(self):
        while self.recent and self.recent[0][0] < self.t - 60:
            self.recent.popleft()
        return sum(a for _, a in self.recent)

    def pay(self, item, stage):
        v = payout(item, stage, self.levels)
        self.money += v
        self.earned += v
        self.recent.append((self.t, v))
        if self.first_payout is None:
            self.first_payout = self.t
            self.note(f"first payout +${v}")
        if item.wrapped:
            self.counters["giftsMade"] += 1

    # ---- derived state
    def work_mult(self, machine):
        return upgrade_product(machine, self.levels[machine], "work")

    def belt2_speed(self):
        speed = RATES["beltSpeed"]["Belt2"]
        for up in UPGRADES["WrapBelt"][:self.levels["WrapBelt"]]:
            speed = up.get("beltSpeed", speed)
        return speed

    def chutes(self):
        c = list(RATES["startChutes"])
        for up in UPGRADES["Sorter"][:self.levels["Sorter"]]:
            if "chute" in up:
                c.append(up["chute"])
        return c

    def tag_colors(self):
        """Value.tagColors: owned chutes whose bay is not built or whose sleigh is not full."""
        allc = self.chutes()
        if self.tag_rule == "random":
            return allc
        out = [c for c in allc if not self.bay_owned(c) or self.fill[c] < RATES["sleighCapacity"]]
        return out or allc

    def per_tap(self):
        p = 1
        for up in UPGRADES["Loader"][:self.levels["Loader"]]:
            p = max(p, up.get("perTap", 1))
        return p

    def bay_owned(self, color):
        return dict(BAYS)[color] in self.owned

    def wrap_side(self):
        return self.n["toWrap"] + len(self.wrapQ)

    def sort_side(self):
        return self.n["toSort"] + len(self.sortQ)

    def on_line(self):
        return (sum(self.n.values()) + len(self.turnQ) + len(self.wrapQ) + len(self.sortQ))

    def job_open(self, job):
        return {"turn": "Dropper", "wrap": "Belt2", "sort": "SortRoom", "load": "LoadRoom"}[job] in self.owned

    # ---- dropper
    def try_spawn(self):
        if "Dropper" not in self.owned:
            return
        if self.n["toTurn"] + len(self.turnQ) >= TURN_CAP or self.on_line() >= MAX_ITEMS:
            self.dropper_waiting = True
            return
        self.dropper_waiting = False
        toys = unlocked_toys(self.levels["Dropper"])
        weights = [(i + 1) * RATES["toyWeightStep"] for i in range(len(toys))]
        toy = self.rng.choices(toys, weights)[0]
        r = self.rng.random()
        acc, taps = 0.0, 1
        for f in RATES["facing"]:
            acc += f["chance"]
            if r < acc:
                taps = 2 if f["angle"] == 180 else 1
                break
        damaged = self.rng.random() < RATES["damageChance"] and self.spawned >= RATES["damageGrace"]
        self.spawned += 1
        item = Item(toy, damaged, taps)
        self.n["toTurn"] += 1
        self.at(DROP_FALL + LEN["spoutToGate"] / RATES["beltSpeed"]["Belt1"], "arr", "turnQ", item)
        self.at(dropper_interval(self.levels["Dropper"]), "spawn")

    # ---- arrivals
    def arrive(self, stage, item):
        if stage == "turnQ":
            self.n["toTurn"] -= 1
            self.turnQ.append(item)
        elif stage == "belt1End":
            self.n["toEnd"] -= 1
            self.pay(item, "belt1End")
        elif stage == "wrapQ":
            self.n["toWrap"] -= 1
            self.wrapQ.append(item)
        elif stage == "belt2End":
            self.n["toEnd"] -= 1
            self.pay(item, "belt2End")
        elif stage == "sortQ":
            self.n["toSort"] -= 1
            self.sortQ.append(item)
        elif stage == "chute":
            self.n["toPile"] -= 1
            c = item.tag
            pile = self.piles[c]
            if (self.bay_owned(c) and self.fill[c] + len(pile) < RATES["sleighCapacity"]
                    and len(pile) < RATES["pileMax"]):
                pile.append(item)
            else:
                self.pay(item, "sortBin")

    # ---- jobs
    def work_avail(self, job):
        if job == "turn":
            if "Belt2" in self.owned and self.wrap_side() >= WRAP_CAP:
                return 0
            return len(self.turnQ)
        if job == "wrap":
            if "SortRoom" in self.owned and self.sort_side() >= SORT_CAP:
                return 0
            return len(self.wrapQ)
        if job == "sort":
            return len(self.sortQ)
        return sum(len(p) for p in self.piles.values())

    def try_start(self, job, who):
        if self.work_avail(job) <= 0:
            return False
        hand = who == "player"
        hs = self.hand_scale
        extra = 0.0
        if job == "turn":
            item = self.turnQ.popleft()
            per_tap = (HAND["turn"] * hs if hand else RATES["elf"]["turner"]) / AVG_TAPS
            dur = item.taps * per_tap
            if hand and self.first_turn:
                dur += FIRST_REACTION
                self.first_turn = False
            payload = item
        elif job == "wrap":
            item = self.wrapQ.popleft()
            dur = (HAND["wrap"] * hs if hand else RATES["elf"]["wrapper"]) * self.work_mult("WrapBelt")
            payload = item
        elif job == "sort":
            item = self.sortQ.popleft()
            dur = (HAND["sort"] * hs if hand else RATES["elf"]["sorter"]) * self.work_mult("Sorter")
            payload = item
        else:
            cur = self.pbay if hand else self.elf_bay
            opts = [c for c, _ in BAYS if self.piles[c]]
            color = cur if cur in opts else max(opts, key=lambda c: len(self.piles[c]))
            if color != cur and cur is not None:
                extra = BAY_SWITCH if hand else ELF_BAY_SWITCH
            if hand:
                self.pbay = color
            else:
                self.elf_bay = color
            room = RATES["sleighCapacity"] - self.fill[color]
            k = min(self.per_tap(), len(self.piles[color]), room)
            items = [self.piles[color].popleft() for _ in range(k)]
            dur = (HAND["load"] * hs if hand else RATES["elf"]["loader"]) + extra
            payload = (color, items)
        self.n["held"] += 1
        if hand:
            self.pbusy = True
            self.pidle_since = None
            self.at(dur, "pdone", "work", (job, payload))
        else:
            self.elf_busy[job] = True
            self.at(dur, "edone", job, payload)
        return True

    def finish(self, job, payload, hand):
        self.n["held"] -= 1
        if hand:
            self.hand_times.append(self.t)
        if job == "turn":
            item = payload
            self.counters["toysTurned"] += 1
            if item.damaged and "Checker" in self.owned:
                item.flagged = True
                if "Repairer" in self.owned:
                    item.repaired = True
            if "Magic" in self.owned:
                item.magic = True
            b1 = RATES["beltSpeed"]["Belt1"]
            if "Belt2" in self.owned:
                self.n["toWrap"] += 1
                self.at(LEN["gateToEnd"] / b1 + LEN["tube1"] / RATES["beltSpeed"]["Tube"]
                        + LEN["belt2ToTable"] / self.belt2_speed(), "arr", "wrapQ", item)
            else:
                self.n["toEnd"] += 1
                self.at(LEN["gateToEnd"] / b1 + CHUTE_FALL, "arr", "belt1End", item)
        elif job == "wrap":
            item = payload
            item.wrapped = True
            item.tag = self.rng.choice(self.tag_colors())
            if hand:
                self.counters["wrapsByHand"] += 1
                self.dirty = True
            tail = LEN["tableToEnd"] / self.belt2_speed()
            if "SortRoom" in self.owned:
                self.n["toSort"] += 1
                self.at(tail + LEN["tube2"] / RATES["beltSpeed"]["Tube"], "arr", "sortQ", item)
            else:
                self.n["toEnd"] += 1
                self.at(tail + CHUTE_FALL, "arr", "belt2End", item)
        elif job == "sort":
            if hand:
                self.counters["sortsByHand"] += 1
                self.dirty = True
            self.n["toPile"] += 1
            self.at(LEN["chute"] / RATES["beltSpeed"]["Sort"], "arr", "chute", payload)
        else:
            color, items = payload
            for item in items:
                if self.fill[color] < RATES["sleighCapacity"]:
                    self.fill[color] += 1
                    self.pay(item, "loaded")
                    if hand:
                        self.counters["loadsByHand"] += 1
                        self.dirty = True
                else:
                    self.pay(item, "sortBin")
            if self.fill[color] >= RATES["sleighCapacity"] and color not in self.full_at:
                self.full_at[color] = self.t
                self.note(f"{color} sleigh full")
                while self.piles[color]:
                    self.pay(self.piles[color].popleft(), "sortBin")
                if len(self.full_at) == 4:
                    self.end_t = self.t
                    self.note("ENDING: all four sleighs full")

    # ---- buying
    def recompute(self):
        self.dirty = False
        nd, dec = [], []
        for p in PADS:
            if p["id"] in self.owned or not requires_met(p, self.owned, self.levels, self.counters):
                continue
            (dec if p["kind"] == "decor" else nd).append((p["price"], "pad", p["id"], p["name"]))
        for m, ups in UPGRADES.items():
            if MACHINE_PAD[m] not in self.owned:
                continue
            lvl = self.levels[m]
            if lvl >= len(ups):
                continue
            if self.policy == "minimal" and lvl >= self.need_levels.get(m, 0):
                continue
            up = ups[lvl]
            nd.append((up["price"], "up", m, f"{m} Lv{lvl + 1}: {up['name']}"))
        nd.sort()
        dec.sort()
        self.cand_nd, self.cand_decor = nd, dec

    def choose_purchase(self):
        if self.dirty:
            self.recompute()
        target = self.cand_nd[0] if self.cand_nd else None
        if target and self.money >= target[0]:
            return target
        if self.decor and self.cand_decor:
            lim = DECOR_RULE * target[0] if target else float("inf")
            d = self.cand_decor[0]
            if d[0] < lim and self.money >= d[0]:
                return d
        return None

    def apply_purchase(self, cand):
        price, kind, ref, label = cand
        if self.money < price:
            return
        self.money -= price
        self.dirty = True
        if kind == "up":
            self.levels[ref] += 1
        else:
            self.owned.add(ref)
            if ref == "Dropper":
                self.levels["Dropper"] = 1
            for job, pid in zip(STATIONS, ("HireTurner", "HireWrapper", "HireSorter", "HireLoader")):
                if ref == pid:
                    self.hired[job] = True
                    self.at(ELF_WALK, "elfin", job)
        pkind = "upgrade" if kind == "up" else dict((p["id"], p["kind"]) for p in PADS)[ref]
        self.purchases.append((self.t, label if kind == "up" else ref, price, pkind, self.money,
                               self.income_per_min()))

    # ---- the player
    def choose_job(self):
        manual = [j for j in STATIONS if self.job_open(j) and not self.hired[j]]
        if not manual:
            return None
        if len(manual) == 1:
            return manual[0]
        cur = self.ploc if self.ploc in manual else None
        w = {j: self.work_avail(j) for j in manual}
        if cur and w[cur] > 0:
            return cur
        others = [j for j in manual if j != cur and w[j] > 0]
        full = [j for j in others if w[j] >= BATCH[j]]
        if full:
            return max(full, key=lambda j: w[j] / BATCH[j])
        idle_long = self.pidle_since is not None and self.t - self.pidle_since >= IDLE_WAIT
        if others and (cur is None or idle_long):
            return max(others, key=lambda j: w[j])
        return cur or manual[-1]

    def player_decide(self):
        cand = self.choose_purchase()
        if cand:
            self.pbusy = True
            self.at(UPGRADE_TAP if cand[1] == "up" else PAD_WALK, "pdone", "buy", cand)
            return
        job = self.choose_job()
        if job is None:
            return
        if self.ploc != job:
            self.pbusy = True
            self.pidle_since = None
            self.at(travel(self.ploc, job), "pdone", "move", job)
            return
        if self.try_start(job, "player"):
            return
        if self.pidle_since is None:
            self.pidle_since = self.t
        if not self.think_pending:
            self.think_pending = True
            self.at(0.5, "think")

    # ---- main loop
    def handle(self, ev):
        kind = ev[0]
        if kind == "spawn":
            self.try_spawn()
        elif kind == "arr":
            self.arrive(ev[1], ev[2])
        elif kind == "pdone":
            self.pbusy = False
            what, arg = ev[1], ev[2]
            if what == "work":
                self.finish(arg[0], arg[1], True)
            elif what == "move":
                self.ploc = arg
            elif what == "buy":
                self.apply_purchase(arg)
            elif what == "open1":
                self.apply_purchase((0, "pad", "Belt1", "Belt1"))
                self.pbusy = True
                self.at(BUILD + START_DROPPER, "pdone", "open2", None)
            elif what == "open2":
                self.apply_purchase((0, "pad", "Dropper", "Dropper"))
                self.dropper_live = self.t + BUILD
                self.at(BUILD, "spawn")
                self.pbusy = True
                self.at(START_TO_GATE, "pdone", "move", "turn")
        elif kind == "edone":
            self.elf_busy[ev[1]] = False
            self.finish(ev[1], ev[2], False)
        elif kind == "elfin":
            self.elf_ready[ev[1]] = True
            self.note(f"elf starts: {ev[1]}")
        elif kind == "think":
            self.think_pending = False

    def track_affordable(self):
        if self.dirty:
            self.recompute()
        cheapest = min([c[0] for c in self.cand_nd] + [c[0] for c in self.cand_decor], default=None)
        broke = cheapest is not None and self.money < cheapest
        if broke and self.broke_since is None:
            self.broke_since = self.t
        elif not broke and self.broke_since is not None:
            if self.t - self.broke_since > self.max_broke[0]:
                self.max_broke = (self.t - self.broke_since, self.broke_since)
            self.broke_since = None

    def poke(self):
        self.track_affordable()
        for job in STATIONS:
            if self.elf_ready[job] and not self.elf_busy[job]:
                self.try_start(job, "elf")
        if not self.pbusy:
            self.player_decide()
        if self.dropper_waiting:
            self.try_spawn()

    def run(self):
        self.at(START_BELT1, "pdone", "open1", None)
        while self.ev and self.end_t is None:
            t, _, ev = heapq.heappop(self.ev)
            if t > self.tmax:
                break
            self.t = t
            self.handle(ev)
            self.poke()
        return self

    # ---- results
    def when(self, pid):
        for p in self.purchases:
            if p[1] == pid:
                return p[0]
        return None

    def gaps(self, kinds=None):
        """Longest stretch between purchases (any kind), up to the last purchase."""
        ts = [0.0] + [p[0] for p in self.purchases if kinds is None or p[3] in kinds]
        best, at = 0.0, 0.0
        for a, b in zip(ts, ts[1:]):
            if b - a > best:
                best, at = b - a, a
        return best, at


# =====================================================================================
# 5. REPORTING
# =====================================================================================
def mmss(t):
    if t is None:
        return "  --  "
    return f"{int(t // 60):3d}:{int(t % 60):02d}"


def summary(sim):
    s = {k: sim.when(k) for k in ("Belt2", "HireTurner", "SortRoom", "HireWrapper", "LoadRoom",
                                  "HireSorter", "BayGreen", "BayBlue", "HireLoader", "BayGold")}
    s["ending"] = sim.end_t
    s["firstPayout"] = sim.first_payout
    s["firstPayoutFromDropper"] = (sim.first_payout - sim.dropper_live) if sim.first_payout else None
    paid = [p for p in sim.purchases if p[2] > 0]
    s["firstPaid"] = paid[0][0] if paid else None
    s["maxGap"], s["maxGapAt"] = sim.gaps()
    s["maxBroke"], s["maxBrokeAt"] = sim.max_broke
    s["decorSpent"] = sum(p[2] for p in sim.purchases if p[3] == "decor")
    s["decorCount"] = sum(1 for p in sim.purchases if p[3] == "decor")
    s["lastBuy"] = sim.purchases[-1][0] if sim.purchases else 0
    s["finale"] = (sim.end_t - s["lastBuy"]) if sim.end_t else None
    s["finaleGold"] = (sim.end_t - s["BayGold"]) if sim.end_t and s["BayGold"] else None
    s["handGap"], s["handGapAt"] = hand_gap(sim, s["LoadRoom"], s["HireLoader"] or sim.end_t)
    return s


def hand_gap(sim, t0, t1):
    """Longest stretch in [t0, t1] with no hand action by the player (hand-job dead time)."""
    if t0 is None or t1 is None:
        return 0.0, 0.0
    ts = [t0] + [t for t in sim.hand_times if t0 < t < t1] + [t1]
    return max(((b - a, a) for a, b in zip(ts, ts[1:])), default=(0.0, t0))


def print_timeline(sim):
    print(f"{'time':>7}  {'bought':<40} {'price':>8} {'left':>8} {'$/min':>7}")
    for t, label, price, kind, left, ipm in sim.purchases:
        tag = "" if kind != "decor" else "  (decor)"
        print(f"{mmss(t)}  {label + tag:<40} {price:>8,} {left:>8,.0f} {ipm:>7,.0f}")
    for t, text in sim.events:
        if "sleigh" in text or "ENDING" in text or "first" in text:
            print(f"{mmss(t)}  ** {text}")


def check(name, ok, detail):
    print(f"  [{'PASS' if ok else 'FAIL'}] {name:<34} {detail}")
    return ok


def run_checks(s, nodecor, minimal):
    m = lambda k: (s[k] or 1e9) / 60  # noqa: E731
    ok = True
    ok &= check("first payout < 10 s (dropper live)", s["firstPayoutFromDropper"] < TARGETS["firstPayout_s"],
                f"{s['firstPayoutFromDropper']:.1f} s after the dropper is built ({s['firstPayout']:.1f} s after spawn)")
    ok &= check("first paid purchase < 30 s", s["firstPaid"] < TARGETS["firstPaid_s"], f"{s['firstPaid']:.1f} s")
    for k in ("Belt2", "SortRoom", "LoadRoom", "ending"):
        lo, hi = TARGETS[k]
        ok &= check(f"{k} in {lo}-{hi} min", lo <= m(k) <= hi, f"{m(k):.1f} min")
    ok &= check("max purchase gap <= 4 min", s["maxGap"] / 60 <= TARGETS["maxGap"],
                f"{s['maxGap'] / 60:.1f} min (from {mmss(s['maxGapAt']).strip()})")
    ok &= check("nothing affordable <= 4 min", s["maxBroke"] / 60 <= TARGETS["maxGap"],
                f"{s['maxBroke'] / 60:.1f} min (from {mmss(s['maxBrokeAt']).strip()})")
    ok &= check("hand job LoadRoom->HireLoader, gap <= 4", s["handGap"] / 60 <= TARGETS["maxGap"],
                f"longest stretch without a hand action {s['handGap'] / 60:.1f} min (from {mmss(s['handGapAt']).strip()})")
    lo, hi = TARGETS["finale"]
    ok &= check(f"finale {lo}-{hi} min after last purchase", lo <= s["finale"] / 60 <= hi,
                f"{s['finale'] / 60:.1f} min after the last purchase ({s['finaleGold'] / 60:.1f} after BayGold)")
    ok &= check("no-decor run completes", nodecor["ending"] is not None,
                f"ending {m_of(nodecor, 'ending')} min, max gap {nodecor['maxGap'] / 60:.1f} min")
    check("(info) minimal-upgrades run", minimal["ending"] is not None, f"ending {m_of(minimal, 'ending')} min")
    return ok


def m_of(s, k):
    return "never" if s[k] is None else f"{s[k] / 60:.1f}"


def seed_spread(n):
    keys = ("Belt2", "SortRoom", "LoadRoom", "HireLoader", "BayGold", "ending", "finale", "maxGap", "maxBroke",
            "handGap")
    vals = {k: [] for k in keys}
    for seed in range(1, n + 1):
        s = summary(Sim(seed=seed).run())
        for k in keys:
            vals[k].append((s[k] if s[k] is not None else float("nan")) / 60)
    print(f"\nSeed spread over {n} seeds (minutes): min / median / max")
    for k in keys:
        v = sorted(vals[k])
        print(f"  {k:<11} {v[0]:6.1f} {statistics.median(v):6.1f} {v[-1]:6.1f}")


# =====================================================================================
# 6. VALIDATION + EXPORT
# =====================================================================================
def validate():
    errs = []
    ids = [p["id"] for p in PADS]
    if len(ids) != len(set(ids)):
        errs.append("duplicate pad ids")
    need = ["Belt1", "Dropper", "Checker", "Repairer", "Magic", "Belt2", "HireTurner", "SortRoom",
            "HireWrapper", "LoadRoom", "HireSorter", "BayGreen", "BayBlue", "BayGold", "HireLoader"]
    for pid in need:
        if pid not in ids:
            errs.append(f"missing gameplay pad {pid}")
    kinds = {p["id"]: p["kind"] for p in PADS}
    for p in PADS:
        r = p["requires"]
        for o in r.get("owned", ()):
            if o not in kinds:
                errs.append(f"{p['id']} requires unknown pad {o}")
            elif p["kind"] != "decor" and kinds[o] == "decor":
                errs.append(f"gameplay pad {p['id']} requires decor {o}")
        for mname, n in r.get("levels", {}).items():
            if mname not in UPGRADES:
                errs.append(f"{p['id']} requires unknown machine {mname}")
            elif n > len(UPGRADES[mname]):
                errs.append(f"{p['id']} requires {mname} level {n} > max")
        for c in r.get("counters", {}):
            if c not in COUNTERS:
                errs.append(f"{p['id']} requires unknown counter {c}")
        if p["kind"] not in ("machine", "belt", "attachment", "decor", "hire", "bay", "room"):
            errs.append(f"{p['id']} bad kind")
        if not 1 <= p["dept"] <= 4:
            errs.append(f"{p['id']} bad dept")
    # reachability: everything buyable with unlimited money, all upgrades, counters satisfied
    owned, levels = set(), {m: (0) for m in UPGRADES}
    counters = {c: 10 ** 9 for c in COUNTERS}
    for _ in range(200):
        for p in PADS:
            if p["id"] not in owned and requires_met(p, owned, levels, counters):
                owned.add(p["id"])
                if p["id"] == "Dropper":
                    levels["Dropper"] = 1
        for mname, pid in MACHINE_PAD.items():
            if pid in owned:
                levels[mname] = len(UPGRADES[mname])
    for pid in ids:
        if pid not in owned:
            errs.append(f"pad {pid} is unreachable")
    for t in unlocked_toys(len(UPGRADES["Dropper"])):
        if t not in TOY_VALUE:
            errs.append(f"addToy {t} not in TOYS")
    if len(UPGRADES["Dropper"]) != 11:
        errs.append("Dropper must have base + 10 upgrades")
    errs += selftest()
    return errs


def selftest():
    """Golden payouts shared with qa/tests/value.test.luau: Python sim and game must pay the same."""
    def it(toy, **kw):
        i = Item(toy, kw.get("damaged", False), 1)
        i.flagged, i.repaired = kw.get("flagged", False), kw.get("repaired", False)
        i.magic, i.wrapped = kw.get("magic", False), kw.get("wrapped", False)
        return i
    w2, mx, w4 = {"WrapBelt": 2}, {"WrapBelt": 4, "Sorter": 3, "Loader": 2}, {"WrapBelt": 4}
    jack = it("JackInTheBox", magic=True, wrapped=True)
    cases = [
        (it("ToyTrain"), "belt1End", {}, 5),
        (it("ToyTrain", damaged=True), "belt1End", {}, 1),
        (it("ToyTrain", damaged=True, flagged=True), "belt1End", {}, 3),
        (it("ToyTrain", damaged=True, flagged=True, repaired=True), "belt1End", {}, 5),
        (it("ToyTrain", magic=True), "belt1End", {}, 8),
        (it("TeddyBear", damaged=True, magic=True), "belt1End", {}, 3),
        (jack, "belt2End", {}, 114), (jack, "belt2End", w2, 164), (jack, "belt2End", mx, 236),
        (jack, "sortBin", mx, 424), (jack, "loaded", w4, 530), (jack, "loaded", mx, 914),
        (it("ToyTrain"), "belt2End", {}, 5), (it("Nope", wrapped=True), "loaded", mx, 0),
        (it("ToyRobot", wrapped=True), "sortBin", {}, 54),
    ]
    return [f"selftest: payout({c[0].toy}, {c[1]}, {c[2]}) = {payout(c[0], c[1], c[2])}, want {c[3]}"
            for c in cases if payout(c[0], c[1], c[2]) != c[3]]


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def lua_key(k):
    if isinstance(k, str) and k.isidentifier():
        return k
    if isinstance(k, str):
        return f"[{lua_str(k)}]"
    return f"[{lua_num(k)}]"


def lua_num(x):
    if isinstance(x, bool):
        return "true" if x else "false"
    if isinstance(x, int) or (isinstance(x, float) and x.is_integer()):
        return str(int(x))
    return repr(round(x, 6))


def lua_inline(v):
    if isinstance(v, str):
        return lua_str(v)
    if isinstance(v, (int, float)):
        return lua_num(v)
    if isinstance(v, dict):
        if not v:
            return "{}"
        return "{ " + ", ".join(f"{lua_key(k)} = {lua_inline(x)}" for k, x in v.items()) + " }"
    if isinstance(v, (list, tuple)):
        if not v:
            return "{}"
        return "{ " + ", ".join(lua_inline(x) for x in v) + " }"
    raise TypeError(type(v))


def lua_block(v, ind=1):
    """Multi-line table: one entry per line at depth 1, nested inline."""
    pad = "\t" * ind
    if isinstance(v, dict):
        lines = [f"{pad}{lua_key(k)} = {lua_block(x, ind + 1) if isinstance(x, (dict, list)) and ind == 1 and _wide(x) else lua_inline(x)}," for k, x in v.items()]
        return "{\n" + "\n".join(lines) + "\n" + "\t" * (ind - 1) + "}"
    lines = [f"{pad}{lua_inline(x)}," for x in v]
    return "{\n" + "\n".join(lines) + "\n" + "\t" * (ind - 1) + "}"


def _wide(x):
    return len(lua_inline(x)) > 100


def generate():
    out = []
    w = out.append
    w("--!strict")
    w("-- GENERATED by qa/sim/model.py --export. Do not edit by hand:")
    w("-- change the DATA section of qa/sim/model.py, re-run the sim, then --export. design/ECONOMY.md explains it.")
    w("-- Plain Luau values only (no Roblox types), so plain-Luau tests can load it.")
    w("")
    w("export type Requires = {")
    w("\towned: { string }?,")
    w("\tlevels: { [string]: number }?,")
    w("\tcounters: { [string]: number }?,")
    w("}")
    w("export type Toy = { id: string, name: string, value: number, model: string }")
    w("export type Pad = {")
    w("\tid: string,")
    w("\tname: string,")
    w("\tprice: number,")
    w("\tdept: number,")
    w("\tkind: string, -- \"machine\" | \"belt\" | \"attachment\" | \"decor\" | \"hire\" | \"bay\" | \"room\"")
    w("\trequires: Requires,")
    w("\torder: number,")
    w("}")
    w("export type Upgrade = {")
    w("\tname: string,")
    w("\tdesc: string,")
    w("\tprice: number,")
    w("\tinterval: number?, -- Dropper: seconds between drops from this level on")
    w("\taddToy: string?, -- Dropper: toy id unlocked at this level")
    w("\tmult: number?, -- value multiplier of the room's stage (WrapBelt: wrapped; Sorter: sorted; Loader: loaded)")
    w("\twork: number?, -- multiplies the room's job seconds, by hand and by elf")
    w("\tbeltSpeed: number?, -- WrapBelt: Belt2 speed in studs/s from this level on (like interval)")
    w("\tchute: string?, -- Sorter: adds this chute colour (and its tags)")
    w("\tunlock: string?, -- Layout.UnlockBuilds key built when this upgrade is bought")
    w("\tperTap: number?, -- Loader: gifts loaded per tap")
    w("}")
    w("")
    w("local Toys: { Toy } = {")
    for tid, name, value in TOYS:
        w(f"\t{lua_inline({'id': tid, 'name': name, 'value': value, 'model': tid})},")
    w("}")
    w("")
    w("local Pads: { Pad } = {")
    for p in sorted(PADS, key=lambda p: p["order"]):
        w(f"\t{lua_inline(p)},")
    w("}")
    w("")
    w("local Upgrades: { [string]: { Upgrade } } = {")
    for m, ups in UPGRADES.items():
        w(f"\t{m} = {{")
        for up in ups:
            w(f"\t\t{lua_inline(up)},")
        w("\t},")
    w("}")
    w("")
    w(f"local Rates = {lua_block(RATES)}")
    w("")
    w(f"local Mult = {lua_block(MULT)}")
    w("")
    w("-- Bay colour -> the pad that builds it (Red comes with the Sleigh Loading room).")
    w("local Bays: { { color: string, pad: string } } = {")
    for c, pid in BAYS:
        w(f"\t{lua_inline({'color': c, 'pad': pid})},")
    w("}")
    w("")
    w("-- Job -> the pad that hires its elf.")
    w(f"local Hires: {{ [string]: string }} = {lua_inline(HIRES)}")
    w("")
    w("return {")
    for k in ("Toys", "Pads", "Upgrades", "Rates", "Mult", "Bays", "Hires"):
        w(f"\t{k} = {k},")
    w("}")
    return "\n".join(out) + "\n"


def markdown_tables():
    """Price/rate tables for design/ECONOMY.md, straight from DATA (python3 qa/sim/model.py --tables)."""
    out = ["### Toys", "", "| Toy | Value | Unlocks at |", "|---|---|---|"]
    lv = {up["addToy"]: i + 1 for i, up in enumerate(UPGRADES["Dropper"]) if "addToy" in up}
    out += [f"| {name} (`{tid}`) | ${v} | Dropper Lv{lv[tid]} |" for tid, name, v in TOYS]

    def req_text(r):
        parts = list(r.get("owned", []))
        parts += [f"{m} Lv{n}" for m, n in r.get("levels", {}).items()]
        parts += [f"{c} {n}" for c, n in r.get("counters", {}).items()]
        return ", ".join(parts) or "-"

    out += ["", "### Gameplay pads", "", "| Order | Pad id | Name | Price | Dept | Kind | Requires |",
            "|---|---|---|---|---|---|---|"]
    out += [f"| {p['order']} | `{p['id']}` | {p['name']} | ${p['price']:,} | {p['dept']} | {p['kind']} | "
            f"{req_text(p['requires'])} |" for p in GAMEPLAY_PADS]
    out += ["", "### Decor pads (cosmetic, never required)", "", "| Pad id | Name | Price | Requires |", "|---|---|---|---|"]
    out += [f"| `{p['id']}` | {p['name']} | ${p['price']:,} | {req_text(p['requires'])} |" for p in DECOR_PADS]
    for m, ups in UPGRADES.items():
        out += ["", f"### Upgrades: {m}" + (" (level 1 = base machine)" if m == "Dropper" else " (starts at level 0)"),
                "", "| Level | Name | Price | Effect |", "|---|---|---|---|"]
        for i, up in enumerate(ups):
            eff = ", ".join(f"{k}={v}" for k, v in up.items() if k not in ("name", "desc", "price"))
            out.append(f"| {i + 1} | {up['name']} | ${up['price']:,} | {eff} |")
    out += ["", "### Mult", "", "| Key | Value |", "|---|---|"] + [f"| {k} | {v} |" for k, v in MULT.items()]
    out += ["", "### Rates", "", "| Key | Value |", "|---|---|"]
    out += [f"| {k} | {lua_inline(v)} |" for k, v in RATES.items()]
    return "\n".join(out)


# =====================================================================================
# 7. MAIN
# =====================================================================================
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--export", action="store_true")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--seeds", type=int, default=12)
    ap.add_argument("--quiet", action="store_true")
    ap.add_argument("--tables", action="store_true", help="print Markdown tables for design/ECONOMY.md")
    a = ap.parse_args()

    errs = validate()
    if errs:
        print("CATALOG ERRORS:\n  " + "\n  ".join(errs))
        sys.exit(2)

    if a.tables:
        print(markdown_tables())
        return
    text = generate()
    if a.check:
        try:
            with open(CATALOG_PATH, encoding="utf-8", newline="") as f:
                disk = f.read()
        except FileNotFoundError:
            disk = None
        if disk != text:
            print(f"Catalog.luau is STALE or hand-edited: run python3 qa/sim/model.py --export")
            sys.exit(1)
        print("Catalog.luau matches qa/sim/model.py")
        return
    if a.export:
        with open(CATALOG_PATH, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        print(f"wrote {os.path.relpath(CATALOG_PATH, ROOT)} ({len(text):,} chars)")

    sim = Sim(seed=a.seed).run()
    s = summary(sim)
    if not a.quiet:
        print(f"== Timeline, seed {a.seed}, greedy player with decor ==")
        print_timeline(sim)
    nodecor = summary(Sim(seed=a.seed, decor=False).run())
    minimal = summary(Sim(seed=a.seed, decor=False, policy="minimal").run())
    slow = summary(Sim(seed=a.seed, hand_scale=1.5).run())
    skip = summary(Sim(seed=a.seed, tag_rule="random").run())
    print("\n== Milestones (min) ==   default | no decor | slow hands x1.5 | minimal upgrades | old random tags")
    for k in ("Belt2", "HireTurner", "SortRoom", "HireWrapper", "LoadRoom", "HireSorter", "BayGreen",
              "BayBlue", "HireLoader", "BayGold", "ending"):
        print(f"  {k:<12} {m_of(s, k):>8} {m_of(nodecor, k):>10} {m_of(slow, k):>10} {m_of(minimal, k):>12}"
              f" {m_of(skip, k):>12}")
    print(f"  decor bought: {s['decorCount']} pads, ${s['decorSpent']:,}; last purchase at {mmss(s['lastBuy']).strip()}, "
          f"finale watch {((s['ending'] or 0) - s['lastBuy']) / 60:.1f} min")
    ts = [0.0] + [p[0] for p in sim.purchases]
    top = sorted(((b - a, a, p[1]) for a, b, p in zip(ts, ts[1:], sim.purchases)), reverse=True)[:4]
    print("  longest waits: " + "; ".join(f"{g / 60:.1f} min before {lbl} ({mmss(a).strip()})" for g, a, lbl in top))
    print("\n== Target checks (seed %d) ==" % a.seed)
    ok = run_checks(s, nodecor, minimal)
    if a.seeds > 1:
        seed_spread(a.seeds)
    print("\nALL TARGETS MET" if ok else "\nSOME TARGETS MISSED")


if __name__ == "__main__":
    main()
