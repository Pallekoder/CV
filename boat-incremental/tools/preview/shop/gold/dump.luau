local fs=require("@lune/fs") local serde=require("@lune/serde") local luau=require("@lune/luau") local r=require("@lune/roblox")
local S="/home/user/CV/boat-incremental/src/shared/"
local Config=luau.load(fs.readFile(S.."Config.luau"))()
local env={Instance=r.Instance,Vector3=r.Vector3,CFrame=r.CFrame,Color3=r.Color3,Enum=r.Enum,require=function() return Config end}
local B=luau.load(fs.readFile(S.."BoatBuilder.luau"),{environment=env,debugName="BoatBuilder"})()
local out={}
for s=1,24 do
 local m=B.build(s) local ps={} local lo,hi={1e9,1e9,1e9},{-1e9,-1e9,-1e9} local n=0
 for _,p in m:GetDescendants() do if p:IsA("BasePart") and p.Name~="Root" then
  n+=1 local cf=p.CFrame local c={cf:GetComponents()} local sz=p.Size
  for _,v in {{-1,-1,-1},{1,-1,-1},{-1,-1,1},{1,-1,1},{-1,1,1},{1,1,1},{-1,1,-1},{1,1,-1}} do
   if not (p.ClassName=="WedgePart" and v[2]==1 and v[3]==-1) then local q=cf*r.Vector3.new(v[1]*sz.X/2,v[2]*sz.Y/2,v[3]*sz.Z/2) local a={q.X,q.Y,q.Z}
   for i=1,3 do assert(a[i]==a[i],"nan") lo[i]=math.min(lo[i],a[i]) hi[i]=math.max(hi[i],a[i]) end end end
  local w=p:FindFirstChildOfClass("Weld") assert(w and w.Part0==m.PrimaryPart and w.Part1==p)
  table.insert(ps,{c=c,s={sz.X,sz.Y,sz.Z},k=(if p.Name=="Hull" then {1,190/255,48/255} else {p.Color.R,p.Color.G,p.Color.B}),m=(if p.Name=="Hull" then "Metal" else p.Material.Name),t=p.Transparency,cl=p.ClassName,sh=if p.ClassName=="Part" then p.Shape.Name else "",solid=p.CanCollide})
 end end
 local i=B.info(s)
 print(s,B.name(s),"parts",n,string.format("beam %.1f height %.1f len %.1f z %.1f..%.1f y0 %.1f helm %.1f %.1f",hi[1]-lo[1],hi[2],hi[3]-lo[3],lo[3],hi[3],lo[2],i.helm.Position.Y,i.helm.Position.Z))
 out[s]={parts=ps,name=B.name(s),L=i.length,helm={i.helm.X,i.helm.Y,i.helm.Z}}
end
fs.writeFile("boats.json",serde.encode("json",out))
