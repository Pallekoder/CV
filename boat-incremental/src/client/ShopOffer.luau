--!strict
-- The two pop-up offers. They are ordinary menu windows, so the close button, tapping outside and a starting fight all shut them.
local Ui = require(script.Parent:WaitForChild("Ui")) :: any
local Kit = require(script.Parent:WaitForChild("HudKit")) :: any
local ShopKit = require(script.Parent:WaitForChild("ShopKit")) :: any
local text, box, put = Kit.text, Kit.box, Kit.put

local function page(key: string, title: string, color: Color3, never: boolean): any
	local item = ShopKit.Data.byKey[key]
	local P = { icon = item.icon, title = title, color = color, w = 720, h = 452 }
	function P.build(body: any, api: any): (string) -> ()
		local Ctx = api.Ctx
		local pic = box(body, Ui.rgb(item.colour), 0, 4, 268, api.h - 8, 18, 3)
		Ui.make("UIGradient", { Rotation = 70, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(196, 170, 170)), Parent = pic })
		-- the contents piled up, first one biggest
		local spots = { { 58, 78, 150 }, { 20, 196, 92 }, { 112, 214, 88 }, { 186, 190, 76 } }
		for i, part in item.gives do
			local s = spots[i]
			local l = text(pic, ShopKit.Data.byKey[part.key].icon, s[3], s[1], s[2], s[3], s[3])
			l.Rotation = ({ 0, -10, 6, 12 })[i]
		end
		local tag = box(pic, Ui.RED, -8, 12, 150, 44, 12, 3)
		tag.Rotation = -5
		local tagText = text(tag, "", 28, 8, 6, 134, 32)
		text(pic, item.name, 28, 10, api.h - 62, 248, 40)
		local x, w = 288, api.w - 288
		local lines = {}
		for i in item.gives do
			local row = box(body, Ui.PANEL, x, 4 + (i - 1) * 46, w, 40, 12, 2)
			lines[i] = text(row, "", 21, 12, 5, w - 24, 30, Kit.LEFT)
		end
		local y = 4 + #item.gives * 46
		local old = text(body, "", 24, x, y + 4, w, 30, { TextColor3 = Color3.fromRGB(255, 160, 170) })
		local b, face = ShopKit.priceButton(Ctx, body, item, x + 30, y + 40, w - 60, 58, nil, true)
		b.Name = "First"
		Ui.button("No thanks", Ui.GREY, api.close, { Name = "No", Position = UDim2.fromOffset(x + 90, y + 108), Size = UDim2.fromOffset(w - 180, 40), Parent = body })
		if never then
			local on = false
			local check = Ui.button("", Ui.PANEL, function() end, { Name = "Never", Position = UDim2.fromOffset(x + 40, y + 154), Size = UDim2.fromOffset(w - 80, 32), Parent = body })
			check.Label:Destroy()
			local mark = box(check, Kit.DEEP, 8, 5, 22, 22, 6, 2)
			local tick = text(mark, "", 18, 1, 1, 20, 20)
			text(check, "Don't show again", 19, 40, 4, w - 130, 24, Kit.LEFT)
			check.Activated:Connect(function()
				if not on then
					on = true
					tick.Text = "✅"
					Ctx.act("shop", "seen", key)
				end
			end)
		end
		return function()
			face()
			for i, part in item.gives do
				local icon, what = ShopKit.partText(Ctx, part.key)
				put(lines[i], "Text", `{icon}  {what}`)
			end
			local save = ShopKit.saving(item)
			put(tag, "Visible", save > 0)
			put(tagText, "Text", `SAVE {save}%`)
			put(old, "Text", if save > 0 then `<s>R$ {ShopKit.worth(item)}</s>  one by one` else "")
		end
	end
	return P
end

return {
	OfferStarter = page("starter", "A Kit for New Captains", Color3.fromRGB(140, 84, 226), false),
	OfferBrews = page("brews", "Fancy a Brew?", Color3.fromRGB(46, 160, 96), true),
}
