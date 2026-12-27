-- instance tree -> plain parts for three.js
local serde = require("@lune/serde"); local fs = require("@lune/fs")
return function(roots, file, extra)
  local out = {}
  for _, r in roots do for _, p in r:GetDescendants() do
    if p:IsA("BasePart") and p.Transparency < 0.98 and p.ClassName ~= "Terrain" then
      local shape = if p.ClassName == "WedgePart" then "wedge" else "block"
      if p.ClassName == "Part" then shape = string.lower(p.Shape.Name) end
      for _, c in p:GetChildren() do if c.ClassName == "SpecialMesh" then shape = "egg" end end
      local c, s = p.Color, p.Size
      table.insert(out, { s = shape, d = { s.X, s.Y, s.Z }, m = { p.CFrame:GetComponents() }, c = { c.R, c.G, c.B }, t = p.Transparency, n = p.Material.Name })
    end
  end end
  fs.writeFile(file, serde.encode("json", { parts = out, extra = extra or {} }))
  return #out
end
