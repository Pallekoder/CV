local fs=require("@lune/fs") local luau=require("@lune/luau") local r=require("@lune/roblox") local task=require("@lune/task")
local R="/home/user/CV/boat-incremental/src/"
-- signals
local function sig() local s={f={}} function s:Connect(f) table.insert(s.f,f) return {Disconnect=function() local i=table.find(s.f,f) if i then table.remove(s.f,i) end end} end function s:Fire(...) for _,f in table.clone(s.f) do f(...) end end return s end
local store=setmetatable({},{__mode="k"})
local ids={}
local function sigOf(inst,name) -- lune userdata are not identity stable: key by unique attribute
 local k=inst:GetAttribute("_id") if not k then k=tostring(#ids+1) table.insert(ids,k) inst:SetAttribute("_id",k) end
 store[k]=store[k] or {} store[k][name]=store[k][name] or sig() return store[k][name] end
for c,names in {ProximityPrompt={"Triggered"},GuiObject={"InputBegan","InputEnded"},GuiButton={"Activated"},Humanoid={"Died"}} do for _,n in names do r.implementProperty(c,n,function(i) return sigOf(i,n) end) end end
r.implementProperty("BasePart","Position",function(p) return p.CFrame.Position end)
local vel={} for _,n in {"AssemblyLinearVelocity","AssemblyAngularVelocity"} do r.implementProperty("BasePart",n,function() return r.Vector3.zero end,function() end) end
local emits=0 r.implementMethod("ParticleEmitter","Emit",function() emits+=1 end)
r.implementMethod("Humanoid","ChangeState",function() end)
r.implementMethod("Instance","WaitForChild",function(s,n) return s:FindFirstChild(n) end)
local I=r.Instance
local function svc(t) return setmetatable(t,{__index=function(_,k) error("missing stub "..k) end}) end
local mods={} local Shared,Parent={},{}
local function fakeFolder(tag) return setmetatable({},{__index=function(_,k) if k=="WaitForChild" then return function(_,n) return tag..n end end end}) end
local step local keys={}
local pgui=I.new("Folder")
local lp=setmetatable({UserId=1,DisplayName="Me",CameraMinZoomDistance=.5,CameraMaxZoomDistance=128,CharacterAdded=sig(),CharacterRemoving=sig(),attrs={Stage=1},Character=nil},{__index={WaitForChild=function(_,n) return pgui end,GetAttribute=function(s,k) return s.attrs[k] end}})
local plist={lp}
local Players=svc{PlayerRemoving=sig(),GetPlayers=function() return plist end,LocalPlayer=lp}
local UIS=svc{TouchEnabled=true,InputBegan=sig(),InputChanged=sig(),GetFocusedTextBox=function() return nil end,IsKeyDown=function(_,k) return keys[k.Name] or false end}
local services={Players=Players,ReplicatedStorage=fakeFolder(""),RunService=svc{BindToRenderStep=function(_,n,p,f) step=f end},TweenService=svc{Create=function(_,i,_,g) return {Play=function() for k,v in g do i[k]=v end end} end},UserInputService=UIS}
services.ReplicatedStorage=setmetatable({},{__index=function(_,k) if k=="WaitForChild" then return function() return fakeFolder("shared/") end end end})
local ws=I.new("Folder")
local env={Instance=I,Vector3=r.Vector3,Vector2=r.Vector2,CFrame=r.CFrame,Color3=r.Color3,Enum=r.Enum,UDim=r.UDim,UDim2=r.UDim2,ColorSequence=r.ColorSequence,NumberSequence=r.NumberSequence,NumberRange=r.NumberRange,
 TweenInfo={new=function() return {} end},workspace=ws,script={Parent=fakeFolder("client/")},game={GetService=function(_,n) return services[n] or error("svc "..n) end},
 task={delay=function(_,f,...) f(...) end,wait=function() end,spawn=function(f,...) f(...) end}}
env.require=function(p) p=p:gsub("^%./","shared/") if not mods[p] then mods[p]=luau.load(fs.readFile(R..p..".luau"),{environment=env,debugName=p})() end return mods[p] end
local Core=env.require("./Core") local Layout=env.require("./Layout") local Config=env.require("./Config") local BB=env.require("./BoatBuilder")
-- Ctx
local subs={} local Ctx={player=lp,state=Core.newState(),lite={cur={},piece=0,maxPiece=0},rt=Core.newRuntime(),ready=false,sailing=false}
function Ctx.on(k,f) subs[k]=subs[k] or {} table.insert(subs[k],f) end function Ctx.fire(k,d) for _,f in subs[k] or {} do f(d) end end
function Ctx.root() return lp.Character and lp.Character:FindFirstChild("HumanoidRootPart") end
function Ctx.where() local q=Ctx.root() if not q then return {piece=0} end local p=q.Position return Layout.locate(p.X,p.Y-3,p.Z) end
function Ctx.stats() return Core.stats(Ctx.state,Ctx.rt) end
local function char(x,z) local h=setmetatable({CFrame=r.CFrame.new(x,3,z)},{__index=function(s,k) if k=="Position" then return s.CFrame.Position end end})
 local u=I.new("Humanoid") u.Health=100 u.PlatformStand=false
 local function f(_,n) return if n=="HumanoidRootPart" then h elseif n=="Humanoid" then u else nil end
 return {Humanoid=u,FindFirstChild=f,WaitForChild=f,FindFirstChildOfClass=f} end
local function lite(p) Ctx.lite.piece=p Ctx.lite.maxPiece=math.max(p,Ctx.lite.maxPiece) Ctx.state.piece=p Ctx.state.maxPiece=Ctx.lite.maxPiece Ctx.state.voyage=math.max(Ctx.state.voyage,Core.regionOf(math.max(1,p))-1) Ctx.fire("lite",Ctx.lite) end
local function run(t,dt) for _=1,math.ceil(t/(dt or 1/60)) do step(dt or 1/60) end end
lp.Character=char(0,0)
env.require("client/BoatView").start(Ctx)
local folder=ws:FindFirstChild("Boats")
local function mine() return folder:FindFirstChild("MyBoat") end
local checks=0 local function ok(c,m) checks+=1 if not c then error("FAIL "..m,2) end end
ok(not mine(),"no boat before ready") run(.1)
Ctx.ready=true Ctx.fire("state",Ctx.state) run(3)
ok(mine() and mine():GetAttribute("Stage")==1,"stage1") ok(emits==0,"no launch on join")
local bp=mine().PrimaryPart.CFrame.Position ok(math.abs(bp.X-28)<.1 and math.abs(bp.Z)<1,"at lane")
-- follow at every stage
for p=1,1010,7 do lite(p) Ctx.root().CFrame=r.CFrame.new(Layout.sway(p),3,Layout.z(p)) run(2.5) Ctx.fire("lite",Ctx.lite)
 ok(mine():GetAttribute("Stage")==Core.boatStage(p),"stage at "..p.." "..mine():GetAttribute("Stage")) local c=0 for _,x in folder:GetChildren() do if x.Name=="MyBoat" then c+=1 end end ok(c==1,"one boat") end
ok(emits>=23*4,"launch emits "..emits)
run(3) ok(math.abs(-mine().PrimaryPart.CFrame.Position.Z/8-1009)<1.5,"late follow "..mine().PrimaryPart.CFrame.Position.Z)
ok((mine().PrimaryPart.CFrame.LookVector.Z)<-.8,"bow -Z")
-- sail
local prompt=folder.SailPrompt.ProximityPrompt local hum=lp.Character.Humanoid
local function rp() return Ctx.root().Position end
ok(prompt.Enabled,"prompt on") prompt.Triggered:Fire() ok(Ctx.sailing and hum.PlatformStand,"sailing") run(1)
local helm=mine().PrimaryPart.CFrame*BB.info(24).helm ok((rp()-helm.Position).Magnitude<.01,"at helm") ok(not prompt.Enabled,"prompt off")
keys.S=true run(2) local z0=rp().Z run(2) local v=(rp().Z-z0)/2 local w=Ctx.stats().walk print("reverse speed",v,"3x walk",w*3) ok(math.abs(v-w*3)<w*.1,"3x walk")
keys.S=nil run(2) UIS.InputBegan:Fire({KeyCode=r.Enum.KeyCode.A})
keys.W=true run(30) keys.W=nil ok(Layout.pieceAt(rp().Z)>=Ctx.lite.piece-.6 and Layout.pieceAt(rp().Z)<Ctx.lite.piece+1,"reaches frontier "..Layout.pieceAt(rp().Z))
local gui=pgui.SailGui ok(gui.Enabled,"gui") gui.HopOff.Activated:Fire() ok(not Ctx.sailing and not hum.PlatformStand and not gui.Enabled,"hop")
local pc=Layout.pieceAt(rp().Z) ok(math.abs(rp().X-Layout.sway(pc))<.01 and pc<=Ctx.lite.piece and rp().Y==3.5,"on boardwalk") ok(lp.CameraMinZoomDistance==.5,"zoom back")
local solid=0 for _,d in mine():GetDescendants() do if d:IsA("BasePart") and d.CanCollide then solid+=1 end end ok(solid>10,"decks solid again")
-- thumbstick, pedal
prompt.Triggered:Fire() run(.2) local z=rp().Z UIS.InputChanged:Fire({KeyCode=r.Enum.KeyCode.Thumbstick1,Position=r.Vector3.new(0,-1,0)}) run(1) ok(rp().Z>z+20,"stick") UIS.InputChanged:Fire({KeyCode=r.Enum.KeyCode.Thumbstick1,Position=r.Vector3.zero}) run(2)
z=rp().Z gui.Reverse.InputBegan:Fire({UserInputType=r.Enum.UserInputType.Touch}) run(1) gui.Reverse.InputEnded:Fire({UserInputType=r.Enum.UserInputType.Touch}) ok(rp().Z>z+20,"pedal")
-- teleport
Ctx.root().CFrame=r.CFrame.new(0,4,-88) run(.05) ok(not Ctx.sailing and rp()==r.Vector3.new(0,4,-88),"teleport kept") run(1) ok(math.abs(Layout.pieceAt(mine().PrimaryPart.CFrame.Position.Z)-11)<1,"boat came")
-- voyage with and without earlier pivot, fight, lite.fight, death, respawn
prompt.Triggered:Fire() run(.2) Ctx.root().CFrame=r.CFrame.new(0,4,0) Ctx.fire("ev:voyage",1) ok(not Ctx.sailing and rp().Y==4,"voyage pivot kept")
run(1) prompt.Triggered:Fire() run(.2) Ctx.fire("ev:fightStart",{}) ok(not Ctx.sailing and rp().Y==3.5,"fight docks")
prompt.Triggered:Fire() run(.2) Ctx.lite.fight={} run(.05) ok(not Ctx.sailing and not prompt.Enabled,"lite fight") prompt.Triggered:Fire() ok(not Ctx.sailing,"no sail in fight") Ctx.lite.fight=nil
run(.1) prompt.Triggered:Fire() run(.2) hum.Health=0 hum.Died:Fire() ok(not Ctx.sailing,"death") run(.5)
lp.Character=nil run(.5) lp.Character=char(0,0) lp.CharacterAdded:Fire(lp.Character) run(1) prompt.Triggered:Fire() ok(Ctx.sailing,"after respawn") run(.2)
lp.CharacterRemoving:Fire() ok(not Ctx.sailing,"removing")
-- others
for i=2,14 do table.insert(plist,setmetatable({UserId=i*37,DisplayName="P"..i,attrs={Stage=(i*5)%24+1,Piece=i*3},Character=i%3==0 and char(0,-i*20) or nil},getmetatable(lp))) end
run(4) local function count() local n=0 for _,x in folder:GetChildren() do if x.Name=="Boat" then n+=1 end end return n end
ok(count()==8,"8 others, got "..count())
local bs={} for _,x in folder:GetChildren() do if x.Name=="Boat" then local pr=x.PrimaryPart local i=BB.info(x:GetAttribute("Stage")) ok(pr.CFrame.Position.X>=50,"x "..pr.CFrame.Position.X) for _,d in x:GetDescendants() do if d:IsA("BasePart") then ok(not d.CanCollide,"noncollide") end end table.insert(bs,{x=pr.CFrame.Position.X,z=pr.CFrame.Position.Z,l=i.length,b=i.beam}) end end
for i=1,8 do for j=i+1,8 do local a,b=bs[i],bs[j] ok(math.abs(a.z-b.z)>(a.l+b.l)/2-1 or math.abs(a.x-b.x)>=(a.b+b.b)/2-2,"overlap") end end
Players.PlayerRemoving:Fire(plist[2]) table.remove(plist,2) run(1)
Ctx.state.set.otherBoats=false run(1) ok(count()==0,"toggle off")
for p=0,12,.5 do lite(p) Ctx.root().CFrame=r.CFrame.new(0,3,-p*8) run(3) local q=mine().PrimaryPart.CFrame.Position ok(q==q,'nan at '..p) end
-- closed gate
Ctx.state=Core.newState() Ctx.state.maxPiece=1010 Ctx.lite.maxPiece=1010 lite(110) Ctx.state.voyage=0 Ctx.root().CFrame=r.CFrame.new(0,3,-880) run(4)
ok(mine().PrimaryPart.CFrame.Position.Z-45>=-881,"bow short of gate "..mine().PrimaryPart.CFrame.Position.Z)
Ctx.root().CFrame=r.CFrame.new(0,3,0) run(4) ok(mine().PrimaryPart.CFrame.Position.Z+45<=39,"stern clear of dock wall")
local t=os.clock() run(10) print("ms per frame (lune, slow bridge)",(os.clock()-t)/600*1000)
for s=1,24 do local a=BB.info(s) ok(a.length>0 and #BB.name(s)>0,"info") end
print("ALL OK",checks)
-- shop additions
do
 local G=r.Color3.fromRGB(255,190,48)
 local function gold(m) local n,g=0,0 for _,p in m:GetDescendants() do if p:IsA("BasePart") and p.Name=="Hull" then n+=1 local c=p.Color if math.abs(c.R-G.R)<.01 and math.abs(c.B-G.B)<.01 then g+=1 end end end return n>0 and g==n,g end
 if Ctx.sailing then pgui.SailGui.HopOff.Activated:Fire() end
 run(3) assert(not gold(mine()),"not gold yet") Ctx.state.pass.goldBoat=true run(4) Ctx.fire("state",Ctx.state) run(4) assert(gold(mine()),"golden")
 local prompt=folder.SailPrompt.ProximityPrompt local function pz() return Ctx.root().Position.Z end
 lite(900) Ctx.root().CFrame=r.CFrame.new(Layout.sway(890),3,Layout.z(890)) run(6) prompt.Triggered:Fire() assert(Ctx.sailing) run(1) keys.S=true run(2) local z=pz() run(2) local v1=(pz()-z)/2 Ctx.state.pass.engine=true run(2) z=pz() run(2) local v2=(pz()-z)/2 keys.S=nil print("sail",v1,v2) assert(math.abs(v2/v1-2)<.1,"twice as fast") print("GOLD AND ENGINE OK")
end
