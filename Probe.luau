--!nonstrict
-- Probe.luau — safe diagnostics for an executor environment. No loops, no hooks
-- that can break namecalls (the hook test is passthrough and guarded).
-- Writes probe.txt to the executor workspace and prints the same text.
--
-- Run: loadstring(game:HttpGet(".../Probe.luau"))()

local out = {}
local function say(s) out[#out + 1] = tostring(s) end

local function errline(e)
	local s = tostring(e)
	return (s:gsub("\n.*$", ""))
end

local function test(name, fn)
	local ok, res = pcall(fn)
	if ok then
		say("OK   " .. name .. (res ~= nil and (" = " .. tostring(res)) or ""))
	else
		say("FAIL " .. name .. " -> " .. errline(res))
	end
	return ok, res
end

say("== EXECUTOR ==")
local okid, id = pcall(function() return identifyexecutor() end)
say("identifyexecutor: " .. tostring(okid and id or errline(id)))

local genv = nil
pcall(function() genv = getgenv() end)
say("getgenv type: " .. typeof(genv))

say("\n== GLOBALS (typeof) ==")
local names = {
	"getnamecallmethod", "hookmetamethod", "getrawmetatable", "setrawmetatable",
	"newcclosure", "hookfunction", "getgenv", "getrenv", "getgc", "getloadedmodules",
	"getscriptbytecode", "decompile", "readfile", "writefile", "appendfile", "isfile",
	"isfolder", "makefolder", "getinstances", "getconnections", "firetouchinterest",
	"setclipboard", "request", "task", "game", "workspace",
}
for _, n in ipairs(names) do
	local v = nil
	if genv then v = genv[n] end
	if v == nil then
		-- global may live in the script env only
		local okg, gv = pcall(function() return loadstring("return " .. n)() end)
		if okg then v = gv end
	end
	say(string.format("  %-20s %s", n, typeof(v)))
end

say("\n== METHOD ACCESS ==")
local Players = nil
test("game:GetService('Players')", function() Players = game:GetService("Players"); return Players ~= nil end)
local lp = nil
test("Players.LocalPlayer", function() lp = Players.LocalPlayer; return lp ~= nil end)
if lp then
	test("lp:GetFullName()", function() return lp:GetFullName() end)
	test("lp:GetAttributes()", function() return next(lp:GetAttributes()) ~= nil end)
	test("lp:FindFirstChild('leaderstats')", function() return lp:FindFirstChild("leaderstats") ~= nil end)
	test("lp:FindFirstChildOfClass('PlayerGui')", function() return lp:FindFirstChildOfClass("PlayerGui") ~= nil end)
	test("lp.Character", function() return lp.Character ~= nil end)
	local char = lp.Character
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		test("Humanoid found", function() return hum ~= nil end)
		if hum then
			test("hum.Health", function() return hum.Health end)
			test("hum:GetState()", function() return tostring(hum:GetState()) end)
			test("hum.WalkSpeed", function() return hum.WalkSpeed end)
		end
		local root = char:FindFirstChild("HumanoidRootPart")
		test("HumanoidRootPart", function() return root ~= nil end)
		if root and root:IsA("BasePart") then
			test("root.Position", function() return tostring(root.Position) end)
		end
		test("char:FindFirstChildOfClass('Tool')", function() return tostring(char:FindFirstChildOfClass("Tool")) end)
	end
end

say("\n== FIRST REMOTE ==")
test("find a RemoteEvent via GetDescendants", function()
	local desc = game:GetDescendants()
	for _, d in ipairs(desc) do
		if d:IsA("RemoteEvent") then
			say("  remote: " .. d:GetFullName() .. " (ClassName=" .. d.ClassName .. ")")
			return "found"
		end
	end
	return "none"
end)

say("\n== TEXTCHATSERVICE ==")
test("TextChatService.SendingMessage", function()
	local tcs = game:GetService("TextChatService")
	return typeof(tcs) .. " SendingMessage=" .. typeof(tcs.SendingMessage)
end)

say("\n== HOOK SURFACE (no hook installed here) ==")
for _, n in ipairs({ "getnamecallmethod", "hookmetamethod", "getrawmetatable", "setrawmetatable", "setreadonly", "isreadonly" }) do
	local v = nil
	if genv then v = genv[n] end
	if v == nil then pcall(function() v = loadstring("return " .. n)() end) end
	say(string.format("  %-18s %s", n, typeof(v)))
end

-- read-only probe: what does the raw metatable expose?
local rawNC = nil
if genv and typeof(genv.getrawmetatable) == "function" then
	local okr, mt = pcall(genv.getrawmetatable, game)
	if okr and type(mt) == "table" then
		local okn, nc = pcall(function() return mt.__namecall end)
		say("raw metatable __namecall: " .. (okn and typeof(nc) or ("ERR " .. tostring(nc))))
		if okn then rawNC = nc end
	else
		say("getrawmetatable(game): FAIL " .. tostring(mt))
	end
else
	say("getrawmetatable unavailable")
end

-- safe hook test: only via hooklib, which never calls a nil original
say("\n== HOOKLIB TEST (installs + verifies + unhooks) ==")
local okhl, hlib = pcall(function()
	return loadstring(game:HttpGet("https://raw.githubusercontent.com/mahirushinna/roblox-game-seed/master/hooklib.luau"))()
end)
if not okhl or type(hlib) ~= "table" or typeof(hlib.hookNamecall) ~= "function" then
	say("hooklib load: FAIL " .. tostring(hlib))
else
	local seen = {}
	local okh, info, unhook = hlib.hookNamecall(function(self, method, ...)
		seen[#seen + 1] = tostring(method)
		return false
	end)
	say("hookNamecall: ok=" .. tostring(okh) .. " info=" .. tostring(info))
	local t1 = test("after hook: game:GetService('Players')", function() return game:GetService("Players") ~= nil end)
	local t2 = test("after hook: lp:GetFullName()", function() return lp and lp:GetFullName() or "no lp" end)
	say("hook observed methods: " .. table.concat(seen, ","))
	if typeof(unhook) == "function" then
		unhook()
		test("after unhook: game:GetService('Players')", function() return game:GetService("Players") ~= nil end)
	end
end

local text = table.concat(out, "\n")
print(text)
pcall(function() writefile("probe.txt", text) end)
return text
