-- Stub harness: virtual clock, services, layout engine, HTML dump.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local net = require("@lune/net")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local ROOT = "/home/user/CV/boat-incremental/src/"
local OUT = "/tmp/claude-0/s/144384017438/scratchpad/agent_shop/"
local H = { errors = {}, acts = {}, VW = 1280, VH = 720, keyboard = true, now = 0 }

-- scheduler
local Q = {}
local seq = 0
local function resume(th, ...)
	local ok, err = coroutine.resume(th, ...)
	if not ok then table.insert(H.errors, tostring(err) .. "\n" .. debug.traceback(th)); print("ERR", err, debug.traceback(th)) end
end
local function at(t, th, args) seq += 1; table.insert(Q, { t = t, s = seq, th = th, args = args }) end
local task_ = {}
function task_.spawn(f, ...) local th = if type(f) == "thread" then f else coroutine.create(f); resume(th, ...); return th end
function task_.defer(f, ...) local th = coroutine.create(f); at(H.now, th, { ... }); return th end
function task_.delay(t, f, ...) local th = coroutine.create(f); at(H.now + t, th, { ... }); return th end
function task_.wait(t) t = math.max(t or 0, 1 / 30); at(H.now + t, coroutine.running(), { t }); return coroutine.yield() end
function task_.cancel(th) for i = #Q, 1, -1 do if Q[i].th == th then table.remove(Q, i) end end end

local function signal()
	local s = { fns = {} }
	function s:Connect(f) table.insert(s.fns, f); return { Disconnect = function() local i = table.find(s.fns, f); if i then table.remove(s.fns, i) end end } end
	function s:Once(f) return s:Connect(f) end
	function s.fire(...) for _, f in table.clone(s.fns) do task_.spawn(f, ...) end end
	return s
end
-- signals live per instance and per name
local sigs = setmetatable({}, { __mode = "k" })
local store = {}
local nextId = 0
local function key(i)
	local id = i:GetAttribute("__id")
	if not id then nextId += 1; id = nextId; i:SetAttribute("__id", id) end
	return id
end
local function sig(i, name)
	local k = key(i)
	store[k] = store[k] or {}
	store[k][name] = store[k][name] or signal()
	return store[k][name]
end
H.sig = sig
roblox.implementProperty("GuiButton", "Activated", function(i) return sig(i, "Activated") end, function() end)
roblox.implementProperty("TextBox", "FocusLost", function(i) return sig(i, "FocusLost") end, function() end)
for _, n in { "MouseEnter", "MouseLeave", "InputBegan", "InputEnded" } do roblox.implementProperty("GuiObject", n, function(i) return sig(i, n) end, function() end) end
roblox.implementMethod("Instance", "GetPropertyChangedSignal", function(i, p) return sig(i, "P_" .. p) end)
local waitFor = function(i, n) return i:FindFirstChild(n) or error("infinite yield " .. n) end
roblox.implementMethod("Instance", "WaitForChild", waitFor)
local abs = {}
local function absOf(i)
	if i:IsA("ScreenGui") then return roblox.Vector2.new(H.VW, H.VH) end
	H.layout(); local a = abs[key(i)]; return if a then roblox.Vector2.new(a.w, a.h) else roblox.Vector2.new(0, 0)
end

-- tweens
local tweens = {}
local TweenService = {}
function TweenService:Create(i, info, goal)
	local t = { Completed = signal() }
	function t:Play()
		local from = {}
		for k in goal do from[k] = i[k] end
		for n = #tweens, 1, -1 do if tweens[n].i == i then for k in goal do tweens[n].goal[k] = nil end end end
		table.insert(tweens, { i = i, t0 = H.now, d = info.time, from = from, goal = table.clone(goal), back = info.style == "Back", done = t.Completed })
	end
	function t:Cancel() for n = #tweens, 1, -1 do if tweens[n].i == i then table.remove(tweens, n) end end end
	return t
end
local function stepTweens()
	for n = #tweens, 1, -1 do
		local t = tweens[n]
		if not t then continue end
		local f = math.clamp((H.now - t.t0) / t.d, 0, 1)
		for k, v in t.goal do
			local a = t.from[k]
			pcall(function() t.i[k] = if type(v) == "number" then a + (v - a) * f else a:Lerp(v, f) end) -- fine on destroyed instances in Roblox
		end
		if f >= 1 then table.remove(tweens, n); t.done.fire() end
	end
end

local heartbeat = signal()
H.input = signal()
local GuiService = { MenuOpened = signal() }
local UIS = { InputBegan = H.input, InputEnded = signal(), KeyboardEnabled = true, TouchEnabled = false }
H.uis, H.guis = UIS, GuiService
function UIS:GetFocusedTextBox() return nil end
H.lastInput = "Keyboard"
function UIS:GetLastInputType() return { Name = H.lastInput } end
local playerGui = roblox.Instance.new("Folder"); playerGui.Name = "PlayerGui"
H.playerGui = playerGui
local player = { UserId = 1, DisplayName = "Captain <b>Test", Name = "test", Character = nil }
function player:WaitForChild(n) return playerGui end
H.pos = { x = 0, y = 4, z = 0 }
player.Character = { FindFirstChild = function(_, n) return { Position = roblox.Vector3.new(H.pos.x, H.pos.y, H.pos.z) } end }

local cache = {}
local function mod(path) return { __path = path, FindFirstChild = function() return nil end } end
local function dir(d)
	local t = {}
	t.WaitForChild = function(_, n) return assert(t:FindFirstChild(n), "missing " .. n) end
	t.FindFirstChild = function(_, n)
		if fs.isFile(ROOT .. d .. "/" .. n .. ".luau") then return mod(d .. "/" .. n) end
		return nil
	end
	return t
end
local Net = { WaitForChild = function(_, n) return { FireServer = function(_, ...) table.insert(H.acts, { ... }); if H.server then H.server(...) end end, OnClientEvent = signal() } end }
local RS = {}
RS.WaitForChild = function(_, n) return if n == "Shared" then dir("shared") elseif n == "Net" then Net else error(n) end
RS.FindFirstChild = RS.WaitForChild
-- a second player with a real character model, for name tags
local function attrs(t, vals)
	local sg = {}
	t.GetAttribute = function(_, k) return vals[k] end
	t.GetAttributeChangedSignal = function(_, k) sg[k] = sg[k] or signal(); return sg[k] end
	t.set = function(k, v) vals[k] = v; if sg[k] then sg[k].fire() end end
	t.CharacterAdded = signal()
	return t
end
attrs(player, { Title = "Tide Reader", TitleTier = 6, Voyage = 3 })
player.Character.GetChildren = function() return {} end
player.Character.ChildAdded = signal()
roblox.implementProperty("Instance", "ChildAdded", function(i) return sig(i, "ChildAdded") end, function() end)
roblox.implementProperty("Instance", "Destroying", function(i) return sig(i, "Destroying") end, function() end)
local other = attrs({ DisplayName = "Ravi <i>", UserId = 2 }, { Title = "Grand Admiral", TitleTier = 12, Voyage = 5 })
H.other, H.me = other, player
H.model = roblox.Instance.new("Model")
local hum = roblox.Instance.new("Humanoid"); hum.Parent = H.model
local head = roblox.Instance.new("Part"); head.Name = "Head"; head.Parent = H.model
other.Character = H.model
local services = {
	Players = { LocalPlayer = player, PlayerAdded = signal(), GetPlayers = function() return { player, other } end, GetUserThumbnailAsync = function() if H.noThumb then error("offline") end return "thumb" end }, ReplicatedStorage = RS, TweenService = TweenService, UserInputService = UIS, GuiService = GuiService,
	RunService = { Heartbeat = heartbeat, RenderStepped = heartbeat, IsStudio = function() return H.studio ~= false end }, MarketplaceService = { GetProductInfoAsync = function(_, id) if H.info then return H.info(id) end error("no") end },
	StarterGui = { SetCoreGuiEnabled = function() end },
}
local env = setmetatable({}, { __index = getfenv and getfenv() or {} })
local base = {
	__abs = absOf,
	task = task_, Enum = roblox.Enum, Instance = roblox.Instance, Color3 = roblox.Color3, UDim = roblox.UDim, UDim2 = roblox.UDim2, Vector2 = roblox.Vector2,
	Vector3 = roblox.Vector3, CFrame = roblox.CFrame, ColorSequence = roblox.ColorSequence, ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
	NumberSequence = roblox.NumberSequence, NumberSequenceKeypoint = roblox.NumberSequenceKeypoint, NumberRange = roblox.NumberRange, Rect = roblox.Rect, Font = roblox.Font,
	math = math,
	TweenInfo = { new = function(t, style) return { time = t or 1, style = style and style.Name } end },
	game = { GetService = function(_, n) return services[n] or error("service " .. n) end },
	os = { clock = function() return H.now end, time = function() return 1.8e9 + math.floor(H.now) end }, warn = print,
}
local function load(path)
	if cache[path] then return cache[path] end
	local folder = string.match(path, "^(.*)/")
	local e = table.clone(base)
	e.script = { Parent = dir(folder), Name = path }
	e.require = function(m) return load(if type(m) == "string" then folder .. string.sub(m, 2) else m.__path) end
	local f = luau.load((string.gsub(fs.readFile(ROOT .. path .. ".luau"), "([%w_]+)%.AbsoluteSize", "__abs(%1)")), { debugName = path, environment = e })
	cache[path] = f()
	return cache[path]
end
H.load = load
H.roblox = roblox

function H.step(sec)
	local n = math.ceil(sec * 30)
	for _ = 1, n do
		H.now += 1 / 30
		local due = {}
		for i = #Q, 1, -1 do if Q[i].t <= H.now then table.insert(due, table.remove(Q, i)) end end
		table.sort(due, function(a, b) return if a.t == b.t then a.s < b.s else a.t < b.t end)
		for _, d in due do resume(d.th, table.unpack(d.args)) end
		stepTweens()
		heartbeat.fire(1 / 30)
	end
end

-- layout: GuiObjects only, absolute px with UIScale inherited
local function ud(u, size, s) return u.X.Scale * size.w + u.X.Offset * s, u.Y.Scale * size.h + u.Y.Offset * s end
local function child(i, c) return i:FindFirstChildOfClass(c) end
local function place(i, parent, s, inherit)
	local w, h = ud(i.Size, parent, s)
	local us = child(i, "UIScale")
	local own = if us then us.Scale else 1
	w *= own; h *= own
	local x, y = ud(i.Position, parent, s)
	x -= i.AnchorPoint.X * w; y -= i.AnchorPoint.Y * h
	local a = { x = x, y = y, w = w, h = h, s = s * own }
	abs[key(i)] = a
	for _, c in i:GetChildren() do
		if c:IsA("GuiObject") then place(c, a, a.s) end
	end
end
function H.abs(i) return abs[key(i)] end
function H.layout()
	for _, g in playerGui:GetChildren() do
		for _, c in g:GetChildren() do if c:IsA("GuiObject") then place(c, { w = H.VW, h = H.VH }, 1) end end
	end
end
local function css(c) return string.format("%d,%d,%d", math.floor(c.R * 255 + .5), math.floor(c.G * 255 + .5), math.floor(c.B * 255 + .5)) end
local function esc(t) return (string.gsub(string.gsub(string.gsub(t, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")) end
H.strokeScaled = true
local function dump(i, out, path)
	if not i.Visible then return end
	local a = abs[key(i)]
	local st = { string.format("position:absolute;left:%.2fpx;top:%.2fpx;width:%.2fpx;height:%.2fpx;z-index:%d", a.x, a.y, a.w, a.h, i.ZIndex) }
	local function p(x) table.insert(st, x) end
	if i.Rotation ~= 0 then p(`transform:rotate({i.Rotation}deg)`) end
	local corner = child(i, "UICorner")
	if corner then p(string.format("border-radius:%.2fpx", math.min(corner.CornerRadius.Offset * a.s, a.w / 2, a.h / 2))) end
	local isScroll = i:IsA("ScrollingFrame")
	if i.ClipsDescendants or isScroll then p("overflow:hidden") end
	local bg = ""
	local alpha = 1 - i.BackgroundTransparency
	local grad = child(i, "UIGradient")
	if alpha > 0 and a.w > 0 and a.h > 0 then
		local b = i.BackgroundColor3
		if grad then
			local stops = {}
			for k = 0, 40 do
				local f = k / 40
				local function samp(seq, isC)
					local ks = seq.Keypoints
					for n = 2, #ks do
						if f <= ks[n].Time + 1e-6 then
							local t = (f - ks[n - 1].Time) / math.max(1e-6, ks[n].Time - ks[n - 1].Time)
							if isC then return ks[n - 1].Value:Lerp(ks[n].Value, t) end
							return ks[n - 1].Value + (ks[n].Value - ks[n - 1].Value) * t
						end
					end
					return ks[#ks].Value
				end
				local c, t = samp(grad.Color, true), samp(grad.Transparency, false)
				local m = roblox.Color3.new(c.R * b.R, c.G * b.G, c.B * b.B)
				table.insert(stops, string.format("rgba(%s,%.3f) %.1f%%", css(m), alpha * (1 - t), f * 100))
			end
			bg = `background:linear-gradient({grad.Rotation + 90}deg,{table.concat(stops, ",")})`
		else
			bg = string.format("background:rgba(%s,%.3f)", css(b), alpha)
		end
		p(bg)
	end
	if i:IsA("ImageLabel") and i.Image == "thumb" then table.insert(st, "background:radial-gradient(circle at 50% 40%,#e8b98a 0 32%,#5a3b22 33% 45%,#7fc9ff 46%)") end
	local isText = i:IsA("TextLabel") or i:IsA("TextButton") or i:IsA("TextBox")
	for _, c in i:GetChildren() do
		if c:IsA("UIStroke") and c.ApplyStrokeMode.Name == "Border" then
			local th = c.Thickness * (if H.strokeScaled then a.s else 1)
			p(string.format("box-shadow:0 0 0 %.2fpx rgb(%s)", th, css(c.Color)))
		end
	end
	table.insert(out, `<div style="{table.concat(st, ";")}" data-n="{i.Name}">`)
	if i:IsA("TextBox") and i.Text == "" then table.insert(out, `<div class="t" style="color:rgb({css(i.PlaceholderColor3)});font-size:{i.TextSize*a.s}px">{i.PlaceholderText}</div>`) end
	if isText and i.Text ~= "" then
		local stroke = nil
		for _, c in i:GetChildren() do if c:IsA("UIStroke") and c.ApplyStrokeMode.Name == "Contextual" then stroke = c end end
		local cons = child(i, "UITextSizeConstraint")
		local th = if stroke then stroke.Thickness * (if H.strokeScaled then a.s else 1) else 0
		local t = i.Text
		if not i.RichText then t = esc(t) end
		table.insert(out, string.format('<div class="t" data-max="%.2f" data-fit="%s" style="opacity:%.2f;justify-content:%s;color:rgb(%s);%s"><span style="text-align:%s">%s</span></div>',
			(if cons then cons.MaxTextSize elseif i.TextScaled then 100 else i.TextSize) * a.s, tostring(i.TextScaled), 1 - i.TextTransparency,
			({ Left = "flex-start", Right = "flex-end", Center = "center" })[i.TextXAlignment.Name], css(i.TextColor3),
			if th > 0 then string.format("-webkit-text-stroke:%.2fpx rgb(%s);paint-order:stroke fill", th * 2, css(stroke.Color)) else "", string.lower(i.TextXAlignment.Name), t))
	end
	local kids = {}
	for n, c in i:GetChildren() do if c:IsA("GuiObject") then table.insert(kids, c) end end
	if isScroll then
		local cy = i.CanvasPosition.Y
		local canvas = i.CanvasSize.Y.Offset * a.s
		cy = math.clamp(cy, 0, math.max(0, canvas - a.h))
		table.insert(out, string.format('<div style="position:absolute;left:0;top:%.1fpx;width:100%%;height:100%%">', -cy))
		for _, c in kids do dump(c, out) end
		table.insert(out, "</div>")
		if canvas > a.h then
			table.insert(out, string.format('<div style="position:absolute;right:0;top:%.1fpx;width:%.1fpx;height:%.1fpx;background:rgb(%s);border-radius:9px"></div>', cy / canvas * a.h, i.ScrollBarThickness * (if H.strokeScaled then a.s else 1), a.h * a.h / canvas, css(i.ScrollBarImageColor3)))
		end
	else
		for _, c in kids do dump(c, out) end
	end
	table.insert(out, "</div>")
end
function H.shot(name, bg)
	H.layout()
	local out = {}
	if bg then
		place(bg, { x = 0, y = 0, w = H.VW, h = H.VH }, 1)
		dump(bg, out)
	end
	local guis = playerGui:GetChildren()
	table.sort(guis, function(a, b) return a.DisplayOrder < b.DisplayOrder end)
	for _, g in guis do
		table.insert(out, `<div style="position:absolute;inset:0;z-index:{g.DisplayOrder}">`)
		for _, c in g:GetChildren() do if c:IsA("GuiObject") then dump(c, out) end end
		table.insert(out, "</div>")
	end
	if H.VW < 1000 or H.touch then
		table.insert(out, `<div style="position:absolute;right:25px;bottom:20px;width:70px;height:70px;border-radius:50%;background:rgba(255,255,255,.3);border:2px dashed #fff;z-index:99"></div>`)
	end
	table.insert(out, `<div style="position:absolute;left:16px;top:8px;width:44px;height:44px;border-radius:22px;background:rgba(0,0,0,.6);z-index:99"></div><div style="position:absolute;left:68px;top:8px;width:92px;height:44px;border-radius:22px;background:rgba(0,0,0,.6);z-index:99"></div>`)
	fs.writeFile(OUT .. "html/" .. name .. ".html", `<!doctype html><meta charset=utf8><link rel=stylesheet href="../f.css"><body data-w="{H.VW}" data-h="{H.VH}" style="margin:0;width:{H.VW}px;height:{H.VH}px;overflow:hidden;background:linear-gradient(#6fc3f0 0 45%,#3f8fd0 45% 100%)">{table.concat(out)}<script src="../fit.js"></script>`)
end
return H
