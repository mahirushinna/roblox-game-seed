--!nonstrict
-- Tape.luau — session tape recorder for a Roblox game, run inside an executor.
-- Writes a timeline to session_tape.txt: state diffs (health, position, backpack,
-- leaderstats, attributes, visible UIs), remote traffic (in/out), and markers.
--
-- Run alongside Dump.luau: Dump = static seed (map/scripts), Tape = runtime timeline.
--
-- Markers:  getgenv().Tape.mark("label")   or type  !m label  in chat
-- Control:  getgenv().Tape.flush() / .stop() / .status() / .snapshot()
--
-- Line format:
--   [12.345] STATE hp=100/100 hstate=Running ws=16 pos=0,3,0 tool=- backpack=A,B ls{Coins=10} attrs{x=1} ui=Shop
--   [12.400] REMOTE ->event ReplicatedStorage.Remote.Fire {"a"=1}
--   [12.510] REMOTE <-event ReplicatedStorage.Remote.Fire {"ok"=true}
--   [15.000] MARK "opened shop"

local cfg = {
	sampleInterval = 0.5, -- seconds between state samples
	heartbeat = 10,       -- emit a full STATE snapshot at least every N seconds
	maxList = 12,         -- cap items per list field
}
local FILE = "session_tape.txt"

local function nowRaw()
	local ok, t = pcall(function() return time() end)
	if ok and type(t) == "number" then return t end
	return os.clock()
end
local t0 = nowRaw()
local function rel() return string.format("%.3f", nowRaw() - t0) end

local buf = {}
local bufCap = 6000
local dropped = 0
local running = true

local function appendText(file, text)
	if appendfile then
		if pcall(appendfile, file, text) then return true end
	end
	if readfile and writefile then
		local old = ""
		pcall(function() old = readfile(file) or "" end)
		if pcall(writefile, file, old .. text) then return true end
	end
	return false
end

local function flush()
	if #buf == 0 then return end
	local chunk = table.concat(buf, "\n") .. "\n"
	buf = {}
	if not appendText(FILE, chunk) then dropped += 1 end
end

local function add(line)
	if #buf >= bufCap then
		dropped += 1
		return
	end
	buf[#buf + 1] = line
end

local function capped(list, maxN)
	local n = #list
	if n <= maxN then return table.concat(list, ",") end
	return table.concat(list, ",", 1, maxN) .. ",..."
end

-- ============================================================ state snapshot
local function gameSnapshot()
	local parts = {}
	local players = game:GetService("Players")
	local lp = players.LocalPlayer
	if not lp then return "no local player" end

	local char = lp.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		parts[#parts + 1] = string.format("hp=%.0f/%.0f", hum.Health, hum.MaxHealth)
		local okst, st = pcall(function() return hum:GetState() end)
		if okst then
			parts[#parts + 1] = "hstate=" .. tostring(st):gsub("^Enum%.HumanoidStateType%.", "")
		end
		parts[#parts + 1] = string.format("ws=%.0f", hum.WalkSpeed)
	else
		parts[#parts + 1] = "hp=none"
	end

	if char then
		local root = char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
		if root and root:IsA("BasePart") then
			local p = root.Position
			parts[#parts + 1] = string.format("pos=%.0f,%.0f,%.0f", p.X, p.Y, p.Z)
		end
		local tool = char:FindFirstChildOfClass("Tool")
		parts[#parts + 1] = "tool=" .. (tool and tool.Name or "-")
	else
		parts[#parts + 1] = "char=nil"
	end

	local bp = lp:FindFirstChildOfClass("Backpack")
	if bp then
		local names = {}
		for _, c in ipairs(bp:GetChildren()) do
			if c:IsA("Tool") then names[#names + 1] = c.Name end
		end
		table.sort(names)
		parts[#parts + 1] = "backpack=" .. (#names > 0 and capped(names, cfg.maxList) or "-")
	end

	local ls = lp:FindFirstChild("leaderstats")
	if ls then
		local kv = {}
		for _, c in ipairs(ls:GetChildren()) do
			local okv, v = pcall(function() return c.Value end)
			if okv then kv[#kv + 1] = c.Name .. "=" .. tostring(v) end
		end
		table.sort(kv)
		parts[#parts + 1] = "ls{" .. capped(kv, cfg.maxList) .. "}"
	end

	local at = lp:GetAttributes()
	local ak = {}
	for k, v in pairs(at) do ak[#ak + 1] = tostring(k) .. "=" .. tostring(v) end
	table.sort(ak)
	if #ak > 0 then parts[#parts + 1] = "attrs{" .. capped(ak, cfg.maxList) .. "}" end

	local pg = lp:FindFirstChildOfClass("PlayerGui")
	if pg then
		local vis = {}
		for _, g in ipairs(pg:GetChildren()) do
			if g:IsA("ScreenGui") and g.Enabled then vis[#vis + 1] = g.Name end
		end
		table.sort(vis)
		parts[#parts + 1] = "ui=" .. (#vis > 0 and capped(vis, cfg.maxList) or "-")
	end

	local out = table.concat(parts, " ")
	if #out > 900 then out = string.sub(out, 1, 900) .. "..." end
	return out
end

local lastSnap, lastEmitT = nil, -1e9

local function sampleOnce(force)
	local ok, snap = pcall(gameSnapshot)
	if not ok then
		add(string.format("[%s] STATE ERR %s", rel(), tostring(snap)))
		return
	end
	local t = nowRaw()
	if force or snap ~= lastSnap or (t - lastEmitT) >= cfg.heartbeat then
		add(string.format("[%s] STATE %s", rel(), snap))
		lastSnap = snap
		lastEmitT = t
	end
end

-- ============================================================ remote capture
local function describe(v, depth)
	depth = depth or 0
	local t = typeof(v)
	if t == "string" then
		return string.format("%q", #v > 200 and (string.sub(v, 1, 200) .. "...") or v)
	end
	if t == "Instance" then return v:GetFullName() end
	if t == "table" and depth < 2 then
		local parts, n = {}, 0
		for k, x in pairs(v) do
			n += 1
			if n > 8 then parts[#parts + 1] = "..." break end
			parts[#parts + 1] = tostring(k) .. "=" .. describe(x, depth + 1)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return tostring(v)
end

local remoteSet = {}

local function recRemote(kind, inst, arg)
	local ok, p = pcall(function() return inst:GetFullName() end)
	add(string.format("[%s] REMOTE %s %s %s", rel(), kind, ok and p or "?", describe(arg)))
end

local function registerRemote(d)
	if remoteSet[d] then return end
	local ok = pcall(function()
		if d:IsA("RemoteEvent") then
			remoteSet[d] = "event"
			d.OnClientEvent:Connect(function(...)
				local n = select("#", ...)
				local args = {}
				for i = 1, n do args[i] = select(i, ...) end
				recRemote("<-event", d, args)
			end)
		elseif d:IsA("RemoteFunction") then
			remoteSet[d] = "func"
		end
	end)
	if not ok then remoteSet[d] = nil end
end

-- hooklib is fetched once and shared via getgenv() between Dump and Tape
local function loadHookLib()
	local g = getgenv()
	if type(g.__seedHookLib) == "table" then return g.__seedHookLib end
	local base = "https://raw.githubusercontent.com/mahirushinna/roblox-game-seed/master/hooklib.luau"
	local ok, src = pcall(function()
		if readfile and isfile and isfile("seed_libs/hooklib.luau") then
			return readfile("seed_libs/hooklib.luau")
		end
		local body = game:HttpGet(base)
		if writefile then
			pcall(function()
				if isfolder and not isfolder("seed_libs") then makefolder("seed_libs") end
				writefile("seed_libs/hooklib.luau", body)
			end)
		end
		return body
	end)
	if not ok or type(src) ~= "string" then
		return nil, "fetch failed: " .. tostring(src)
	end
	local chunk, cerr = loadstring(src)
	if not chunk then return nil, "compile failed: " .. tostring(cerr) end
	local okr, lib = pcall(chunk)
	if not okr or type(lib) ~= "table" then return nil, "run failed: " .. tostring(lib) end
	g.__seedHookLib = lib
	return lib
end

local function installRemoteHooks()
	local okd, desc = pcall(function() return game:GetDescendants() end)
	if okd and type(desc) == "table" then
		for _, d in ipairs(desc) do
			pcall(function()
				if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then registerRemote(d) end
			end)
		end
	end

	pcall(function()
		game.DescendantAdded:Connect(function(d)
			pcall(function()
				if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then registerRemote(d) end
			end)
		end)
	end)

	local lib, lerr = loadHookLib()
	if not lib then
		add(string.format("[%s] MARK %q", rel(), "namecall hook skipped: " .. tostring(lerr)))
		return false
	end

	local function handler(self, method, ...)
		if method == "FireServer" and remoteSet[self] == "event" then
			local n = select("#", ...)
			local args = {}
			for i = 1, n do args[i] = select(i, ...) end
			recRemote("->event", self, args)
			return false
		elseif method == "InvokeServer" and remoteSet[self] then
			local n = select("#", ...)
			local args = {}
			for i = 1, n do args[i] = select(i, ...) end
			recRemote("->func", self, args)
			return false
		end
		return false
	end

	local ok, info = lib.hookNamecall(handler)
	if not ok then
		add(string.format("[%s] MARK %q", rel(), "namecall hook failed: " .. tostring(info)))
		return false
	end
	return true
end

-- ============================================================ markers
local function hookChatMarkers()
	pcall(function()
		local tcs = game:GetService("TextChatService")
		tcs.SendingMessage:Connect(function(msg)
			local ok, txt = pcall(function() return msg.Text end)
			if not ok or type(txt) ~= "string" then return end
			local label = txt:match("^%s*[!/]m%s+(.+)$")
			if label then
				add(string.format("[%s] MARK %q", rel(), label))
			end
		end)
	end)
end

local function hookCharacter()
	pcall(function()
		local players = game:GetService("Players")
		local lp = players.LocalPlayer
		if not lp then return end
		lp.CharacterAdded:Connect(function(char)
			local ok, nm = pcall(function() return char.Name end)
			add(string.format("[%s] MARK %q", rel(), "character added: " .. tostring(ok and nm or "?")))
		end)
		lp.CharacterRemoving:Connect(function(char)
			local ok, nm = pcall(function() return char.Name end)
			add(string.format("[%s] MARK %q", rel(), "character removing: " .. tostring(ok and nm or "?")))
		end)
	end)
end

-- ============================================================ loops + api
local function startLoops()
	pcall(function()
		task.spawn(function()
			while running do
				pcall(sampleOnce, false)
				task.wait(cfg.sampleInterval)
			end
		end)
	end)
	pcall(function()
		task.spawn(function()
			while running do
				task.wait(0.35)
				pcall(flush)
			end
			pcall(flush)
		end)
	end)
end

if writefile then
	pcall(writefile, FILE, string.format("# session tape v1 — started %s\n", os.date("!%Y-%m-%d %H:%M:%S UTC")))
end

installRemoteHooks()
hookChatMarkers()
hookCharacter()
startLoops()
pcall(sampleOnce, true)

local api = {}
function api.mark(label)
	add(string.format("[%s] MARK %q", rel(), tostring(label)))
	flush()
end
function api.flush() flush() end
function api.stop()
	running = false
	flush()
end
function api.snapshot()
	pcall(sampleOnce, true)
	flush()
end
function api.status()
	return string.format("tape %s, buffer=%d, dropped=%d", running and "running" or "stopped", #buf, dropped)
end
pcall(function() getgenv().Tape = api end)

print("== TAPE RUNNING ==")
print("file: " .. FILE .. " | mark: getgenv().Tape.mark(\"label\") or !m label in chat")
return api
