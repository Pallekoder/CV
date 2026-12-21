--!strict
-- Boot (ui, LocalScript): requires every client module and calls its Start().
-- Each module boots in its own thread inside xpcall, so a missing module, a require error or a
-- Start() that throws or yields cannot stop the others. Failures are warned with a traceback.
-- ui modules share state through HUD (state snapshot, plot), so their start order does not matter.

local Client = script.Parent

local ORDER = {
	-- ui
	"HUD",
	"Toasts",
	"PadLabels",
	"UpgradePanel",
	"Guide",
	"RoofFader",
	-- gameplay
	"Interact",
	"WrapGame",
	"SortGame",
	"Ending",
	"Effects",
	"Animate",
}

local requireAny: (ModuleScript) -> any = require :: any

local function boot(name: string)
	local inst = Client:FindFirstChild(name) or Client:WaitForChild(name, 5)
	if not inst or not inst:IsA("ModuleScript") then
		warn(string.format("[Boot] client module %s is missing; skipped", name))
		return
	end
	local okReq, mod = xpcall(requireAny, debug.traceback, inst)
	if not okReq then
		warn(string.format("[Boot] require(%s) failed:\n%s", name, tostring(mod)))
		return
	end
	if type(mod) ~= "table" or type(mod.Start) ~= "function" then
		warn(string.format("[Boot] %s has no Start(); skipped", name))
		return
	end
	local okStart, err = xpcall(mod.Start, debug.traceback)
	if not okStart then
		warn(string.format("[Boot] %s.Start() failed:\n%s", name, tostring(err)))
	end
end

for _, name in ORDER do
	task.spawn(boot, name)
end
