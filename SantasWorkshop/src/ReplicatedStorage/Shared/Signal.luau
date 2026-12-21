--!strict
--[[ Signal (systems)
A tiny synchronous signal. Handlers run in order of connection, each in the
calling thread wrapped in task.spawn so one erroring handler cannot break the others.

	local s = Signal.new()
	local c = s:Connect(function(a, b) ... end)
	s:Once(function(...) ... end)
	s:Fire(1, 2)
	local a, b = s:Wait()
	c:Disconnect()
	s:DisconnectAll()
]]

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal = {
	Connect: (self: Signal, fn: (...any) -> ()) -> Connection,
	Once: (self: Signal, fn: (...any) -> ()) -> Connection,
	Fire: (self: Signal, ...any) -> (),
	Wait: (self: Signal) -> ...any,
	DisconnectAll: (self: Signal) -> (),
}

type Handler = { fn: (...any) -> (), conn: Connection, once: boolean }

local Signal = {}

function Signal.new(): Signal
	local handlers: { Handler } = {}
	local self = {} :: any

	local function remove(h: Handler)
		local i = table.find(handlers, h)
		if i then
			table.remove(handlers, i)
		end
	end

	local function connect(fn: (...any) -> (), once: boolean): Connection
		local conn = { Connected = true } :: any
		local h: Handler = { fn = fn, conn = conn, once = once }
		function conn.Disconnect(_c: Connection)
			if conn.Connected then
				conn.Connected = false
				remove(h)
			end
		end
		table.insert(handlers, h)
		return conn :: Connection
	end

	function self.Connect(_s: Signal, fn: (...any) -> ()): Connection
		return connect(fn, false)
	end

	function self.Once(_s: Signal, fn: (...any) -> ()): Connection
		return connect(fn, true)
	end

	function self.Fire(_s: Signal, ...: any)
		-- copy so handlers may disconnect while firing
		local list = table.clone(handlers)
		for _, h in list do
			if h.conn.Connected then
				if h.once then
					h.conn:Disconnect()
				end
				task.spawn(h.fn, ...)
			end
		end
	end

	function self.Wait(s: Signal): ...any
		local thread = coroutine.running()
		s:Once(function(...)
			task.spawn(thread, ...)
		end)
		return coroutine.yield()
	end

	function self.DisconnectAll(_s: Signal)
		for _, h in table.clone(handlers) do
			h.conn:Disconnect()
		end
	end

	return self :: Signal
end

return Signal
