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

say("\n== HOOK TEST (passthrough, guarded) ==")
local gm = nil
if genv then gm = genv.getnamecallmethod end
if gm == nil then
	pcall(function() gm = getnamecallmethod end)
end
say("getnamecallmethod: " .. typeof(gm))
local hm = nil
if genv then hm = genv.hookmetamethod end
if hm == nil then pcall(function() hm = hookmetamethod end) end
say("hookmetamethod: " .. typeof(hm))

if typeof(hm) == "function" then
	local calls, errs, lastErr = 0, 0, nil
	local old = nil
	local okh, herr = pcall(function()
		old = hm(game, "__namecall", function(self, ...)
			calls += 1
			local method = nil
			if typeof(gm) == "function" then
				local okm, m = pcall(gm)
				if okm then method = m else errs += 1; lastErr = tostring(m) end
			end
			return old(self, ...)
		end)
	end)
	say("install hook: " .. (okh and ("ok, old=" .. typeof(old)) or ("FAIL " .. errline(herr))))
	if okh and old ~= nil then
		local t1 = test("after hook: game:GetService('Players')", function() return game:GetService("Players") ~= nil end)
		local t2 = test("after hook: game:GetChildren()", function() return #game:GetChildren() >= 0 end)
		local t3 = test("after hook: lp:GetFullName()", function() return lp and lp:GetFullName() or "no lp" end)
		say(string.format("hook stats: calls=%d errs=%d lastErr=%s", calls, errs, tostring(lastErr)))
	end
else
	say("hook test skipped: hookmetamethod unavailable")
end

local text = table.concat(out, "\n")
print(text)
pcall(function() writefile("probe.txt", text) end)
return text
