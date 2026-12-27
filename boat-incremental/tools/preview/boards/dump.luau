-- GUI instance tree -> plain table
local function c3(c) return { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) } end
local function ud(u) return { u.X.Scale, u.X.Offset, u.Y.Scale, u.Y.Offset } end
local function dump(i)
	local o = { k = i.ClassName, n = i.Name, c = {} }
	if i:IsA("GuiObject") then
		o.pos, o.size, o.bg, o.bt, o.vis, o.z, o.rot, o.clip, o.anchor = ud(i.Position), ud(i.Size), c3(i.BackgroundColor3), i.BackgroundTransparency, i.Visible, i.ZIndex, i.Rotation, i.ClipsDescendants, { i.AnchorPoint.X, i.AnchorPoint.Y }
	end
	if i:IsA("TextLabel") or i:IsA("TextButton") then
		o.text, o.tc, o.tt, o.xa, o.wrap = i.Text, c3(i.TextColor3), i.TextTransparency, i.TextXAlignment.Name, i.TextWrapped
	end
	if i.ClassName == "UICorner" then o.r = i.CornerRadius.Offset
	elseif i.ClassName == "UIStroke" then o.t, o.col, o.ctx = i.Thickness, c3(i.Color), i.ApplyStrokeMode.Name == "Contextual"
	elseif i.ClassName == "UITextSizeConstraint" then o.max = i.MaxTextSize
	elseif i.ClassName == "UIGradient" then o.g = { c3(i.Color.Keypoints[1].Value), c3(i.Color.Keypoints[#i.Color.Keypoints].Value) } end
	for _, ch in i:GetChildren() do table.insert(o.c, dump(ch)) end
	return o
end
return dump
