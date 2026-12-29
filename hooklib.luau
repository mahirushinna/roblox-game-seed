--!nonstrict
-- hooklib.luau — safe __namecall hook helper (Arceus X / Delta / ARC / Solara).
--
-- Why this exists: on some Arceus X builds hookmetamethod(game, "__namecall", ...)
-- returns nil (or a wrapper around nil) as the "original" function. Calling
-- `old(self, ...)` from the hook then throws "attempt to call a nil value" for
-- every method call on every Instance — the game freezes.
--
-- Strategy:
--   1. Prefer getrawmetatable(game).__namecall directly; keep a reference.
--   2. Fall back to hookmetamethod only to read the old function, verify it is
--      a function, otherwise abort without touching anything.
--   3. Handler protocol: handler(self, method, ...) returns
--        handled (boolean), ...results
--      If handled is true the hook returns results; otherwise it calls the
--      original with (self, ...) — dot call, never colon.
--   4. Verify with a real call (game:GetService("Players")); on failure restore
--      the original and report failure.
--
-- Returns: ok (boolean), info (string), unhook (function)

local M = {}

local function ex(name)
	local v = nil
	pcall(function() v = getgenv()[name] end)
	if v == nil then pcall(function() v = rawget(_G, name) end) end
	if v == nil then
		local ok, gv = pcall(function() return loadstring("return " .. name)() end)
		if ok then v = gv end
	end
	return v
end

local function pack(...)
	return table.pack(...)
end

function M.hookNamecall(handler)
	local getname = ex("getnamecallmethod")
	if typeof(getname) ~= "function" then
		return false, "getnamecallmethod unavailable", function() end
	end

	local original, mt = nil, nil
	local getraw = ex("getrawmetatable")
	if typeof(getraw) == "function" then
		local ok, m = pcall(getraw, game)
		if ok and type(m) == "table" then
			local okn, nc = pcall(function() return m.__namecall end)
			if okn and typeof(nc) == "function" then
				mt, original = m, nc
			end
		end
	end

	if not original then
		-- last resort: ask hookmetamethod for the old function, but only accept a real function
		local hm = ex("hookmetamethod")
		if typeof(hm) ~= "function" then
			return false, "no raw metatable and no hookmetamethod", function() end
		end
		local okh, old = pcall(hm, game, "__namecall", function() end)
		if not okh or typeof(old) ~= "function" then
			pcall(hm, game, "__namecall", old)
			return false, "hookmetamethod old is " .. typeof(old) .. ", aborting", function() end
		end
		-- hookmetamethod installed its own wrapper; restore then use metatable write if possible
		local okr = pcall(hm, game, "__namecall", old)
		if not okr then
			return false, "could not restore hookmetamethod stub", function() end
		end
		if typeof(getraw) == "function" then
			local ok2, m = pcall(getraw, game)
			if ok2 and type(m) == "table" then mt = m end
		end
		if not mt then
			return false, "hookmetamethod path not writable safely", function() end
		end
		original = old
	end

	if mt and ex("isreadonly") then
		pcall(function() if ex("isreadonly")(mt) then ex("setreadonly")(mt, false) end end)
	end

	-- re-entrancy guard: any namecall made by the handler itself passes through
	local busy = false
	local hooked = function(self, ...)
		if busy then return original(self, ...) end
		local method = nil
		pcall(function() method = getname() end)
		busy = true
		local p = pack(pcall(handler, self, method, ...))
		busy = false
		if p[1] and p[2] then
			return table.unpack(p, 3, p.n)
		end
		-- handler errored (p[1] false) or returned handled=false (p[2] falsy)
		return original(self, ...)
	end

	local okw, werr = pcall(function() mt.__namecall = hooked end)
	if not okw then
		return false, "write __namecall failed: " .. tostring(werr), function() end
	end

	local okv, v = pcall(function() return game:GetService("Players") ~= nil end)
	if not okv or not v then
		pcall(function() mt.__namecall = original end)
		return false, "verify failed: " .. tostring(v), function() end
	end

	local active = true
	local function unhook()
		if not active then return end
		active = false
		pcall(function() mt.__namecall = original end)
		if ex("setreadonly") then pcall(function() ex("setreadonly")(mt, true) end) end
	end

	return true, "ok", unhook
end

return M
