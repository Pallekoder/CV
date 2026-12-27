--!strict
-- Emoji pictures for rooms, cargo and crew, in the same order as Config lists them.
local Art = {}
Art.ROOM = {
	home = "🏠", board = "🏢", salvage = "🏗️", field = "🛢️", tree = "📐", ranks = "🧑‍✈️", merchant = "🛒", hall = "🖼️", den = "🐡",
	fishing = "🎣", pearls = "🦪", forge = "🌋", factory = "🍬", boss = "💀",
}
Art.ROOM_ID = { gems = "💎", echo = "👻", merchant2 = "🍵", sweetshop = "🧁", boss1 = "🗿", boss2 = "🐍", boss3 = "🦀", boss4 = "🐋", boss5 = "🏮", boss6 = "🐉", boss7 = "🐙", boss8 = "☠️" }
Art.CARGO = {
	grotto = { "🪵", "🪢", "🍎", "🪔", "🫖", "🍄", "🧭", "🔔", "🛶", "⭐" },
	canyon = { "🧱", "🏺", "🌵", "🔶", "🎨", "🌹", "🎭", "🧪", "🪲", "🌞" },
	fossil = { "🐚", "🪸", "🦷", "🦐", "🦔", "🦴", "🦕", "💀", "🦈", "☄️" },
	reef = { "🌿", "🪙", "🌸", "🦪", "🔷", "🐟", "🎵", "🐌", "💇", "🔱" },
	sunken = { "🪵", "🍷", "⛓️", "🎡", "🔘", "💣", "🗺️", "📖", "🧰", "👑" },
	frost = { "🧊", "🧥", "🛷", "🐟", "🔮", "🦭", "🔍", "🦄", "🌌", "💙" },
	icebound = { "⛵", "🎺", "⛏️", "🧳", "📐", "🔱", "🐘", "📓", "♦️", "❄️" },
	lantern = { "🏮", "🍵", "🪭", "🐠", "🪷", "💍", "🌙", "🪁", "🗡️", "⚪" },
	temple = { "📦", "🦊", "🛎️", "📜", "🍂", "🐯", "🥁", "🕊️", "🗝️", "🐲" },
	cinder = { "🪨", "🧱", "🔩", "💡", "🏺", "🔥", "🔴", "👑", "🐦", "❤️" },
	obsidian = { "⬛", "⛰️", "🔧", "🌫️", "🔪", "🧲", "🪞", "🥚", "🔨", "🌍" },
	candy = { "🍮", "🫘", "➰", "⬜", "🍭", "🎄", "🍫", "🍬", "🎁", "🟣" },
	ghost = { "🏴", "🗝️", "🎲", "🏮", "🪙", "🕸️", "🏆", "🪞", "⚫", "👻" },
}
Art.CREW = {
	harbor = { "🧹", "⚓", "🔦", "🪢", "🍳", "📯", "📋", "🧭", "🥾", "🎩", "💰", "👑" },
	lagoon = { "🐚", "🤿", "🔭", "🧵", "🦪", "🌊", "🏄", "🛡️", "⛈️", "🔱", "🪸", "🎶" },
	garden = { "🏮", "🍵", "🌸", "🐠", "🪁", "🌙", "⛩️", "🧘", "💠", "🗡️", "🌕", "🐉" },
	phantom = { "👻", "🪦", "🔔", "🌫️", "🏴", "🕸️", "💣", "🛶", "🦇", "☠️", "🔱", "🌀" },
}
function Art.room(r: any): string
	return Art.ROOM_ID[r.id] or Art.ROOM[r.kind] or "⚓"
end
function Art.crew(id: string): string
	local pool, i = string.match(id, "^(%a+)(%d+)$")
	local list = pool and Art.CREW[pool]
	return list and list[tonumber(i) :: number] or "⚓"
end
return Art
