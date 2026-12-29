--!nonstrict
-- Dump.luau — one-shot seed dumper for a Roblox game, run inside an executor.
-- Collects: executor identity/globals, DataModel tree, client scripts
-- (decompiled / bytecode / source), and RemoteEvent/RemoteFunction traffic.
-- Writes plain text files to the executor workspace (same folder as this script).
--
-- v3: runs in slices with task.wait() so the game stays responsive while
-- dumping. Map/script passes have wall-clock budgets and node caps.
-- Remote traffic is buffered in memory and flushed to disk every ~0.35s
-- by a background task, so a FireServer stream cannot stall the game.

local startClock = os.clock()
local summary = {}

local function now() return string.format("%.2fs", os.clock() - startClock) end
local function note(fmt, ...) summary[#summary + 1] = string.format(fmt, ...) end

-- monotonic seconds: Roblox `time()` if present, else os.clock()
local function nowsec()
	local ok, t = pcall(function() return time() end)
	if ok and type(t) == "number" then return t end
	return os.clock()
end

-- yield one scheduler step (returns the thread to the game for a frame)
local function yield(sec)
	local ok = pcall(function() task.wait(sec or 0) end)
	if not ok then pcall(function() wait(sec or 0) end) end
end

local function progress(stage, msg)
	local line = string.format("[%s] %s: %s", now(), stage, msg)
	pcall(function() writefile("dump_progress.txt", line) end)
end

local function writeOut(name, text)
	local ok, err = pcall(function() writefile(name, text) end)
	if not ok then note("write failed %s: %s", name, tostring(err)) end
	return ok
end

local function safeFileName(s, maxLen)
	local p = tostring(s):gsub("[^%w_%-%.]", "_")
	if #p > (maxLen or 120) then p = string.sub(p, -maxLen) end
	if #p == 0 then p = "x" end
	return p
end

-- ============================================================ executor info
local function dumpExecutor()
	local lines = {}
	local function say(s) lines[#lines + 1] = tostring(s) end

	say("== IDENTITY ==")
	local ok, id = pcall(function() return identifyexecutor() end)
	say("identifyexecutor: " .. tostring(ok and id or ("ERR " .. tostring(id))))
	local okv, ver = pcall(function() return getexecutorname() end)
	say("getexecutorname: " .. tostring(okv and ver or "n/a"))

	say("\n== SERVICES (game:GetChildren) ==")
	local svc = {}
	local okc, kids = pcall(function() return game:GetChildren() end)
	if okc and type(kids) == "table" then
		for _, s in ipairs(kids) do
			local okn, n = pcall(function() return s.ClassName end)
			svc[#svc + 1] = okn and n or "?"
		end
	end
	table.sort(svc)
	say("  " .. table.concat(svc, ", "))

	say("\n== GENV / RENV DIFF ==")
	local g, r = {}, {}
	pcall(function() for k, v in pairs(getgenv()) do g[k] = v end end)
	pcall(function() for k, v in pairs(getrenv()) do r[k] = v end end)
	local only, both = {}, {}
	for k, v in pairs(g) do
		if r[k] == nil then only[#only + 1] = k .. ":" .. typeof(v) else both[#both + 1] = k end
	end
	table.sort(only)
	table.sort(both)
	say("  genv-only (" .. #only .. "): " .. table.concat(only, ", "))
	say("  shared (" .. #both .. "): " .. table.concat(both, ", "))

	say("\n== GENV FUNCTIONS ==")
	local fn = {}
	for k, v in pairs(g) do
		if typeof(v) == "function" then fn[#fn + 1] = k end
	end
	table.sort(fn)
	say("  " .. table.concat(fn, ", "))

	say("\n== GAME INFO ==")
	say("  PlaceId: " .. tostring(game.PlaceId))
	say("  GameId: " .. tostring(game.GameId))
	say("  JobId: " .. tostring(game.JobId))
	say("  PlaceVersion: " .. tostring(game.PlaceVersion))

	say("\n== STREAMING ==")
	local okw, w = pcall(function() return workspace end)
	if okw then
		local oks, s = pcall(function() return w.StreamingEnabled end)
		say("  StreamingEnabled: " .. tostring(oks and s))
	end

	yield(0)
	say("\n== GC ==")
	local okgc, gc = pcall(function() return getgc(false) end)
	say("  #getgc(false) = " .. tostring(okgc and #gc or "ERR"))
	gc = nil

	yield(0)
	say("\n== LOADED MODULES ==")
	local okl, mods = pcall(function() return getloadedmodules() end)
	if okl and type(mods) == "table" then
		for _, m in pairs(mods) do
			pcall(function() say("  module: " .. tostring(m.Name)) end)
		end
	end

	return table.concat(lines, "\n")
end

-- ============================================================ datamodel tree
-- One traversal produces: indented map lines, LuaSourceContainer list, remote list.
local function nodeLine(inst, depth)
	local cls = inst.ClassName
	local nm = inst.Name
	local flags = {}

	if inst:IsA("BasePart") then
		local p, s = inst.Position, inst.Size
		flags[#flags + 1] = string.format("pos=(%.0f,%.0f,%.0f)", p.X, p.Y, p.Z)
		flags[#flags + 1] = string.format("size=(%.0f,%.0f,%.0f)", s.X, s.Y, s.Z)
	end
	if inst:IsA("Model") and inst:FindFirstChildOfClass("Humanoid") then
		flags[#flags + 1] = "humanoid"
	end
	if inst:FindFirstChildOfClass("ProximityPrompt") then
		flags[#flags + 1] = "prompt"
	end
	if inst:IsA("LuaSourceContainer") then
		local src = inst.Source
		if type(src) == "string" then
			flags[#flags + 1] = "src=" .. #src .. "b"
		else
			flags[#flags + 1] = "src=?"
		end
		if inst.Disabled then flags[#flags + 1] = "disabled" end
	end
	local at = inst:GetAttributes()
	if type(at) == "table" then
		local parts, n = {}, 0
		for k, v in pairs(at) do
			n += 1
			if n > 12 then parts[#parts + 1] = "..." break end
			parts[#parts + 1] = tostring(k) .. "=" .. tostring(v):gsub("\n", " ")
		end
		if #parts > 0 then flags[#flags + 1] = "attrs{" .. table.concat(parts, ",") .. "}" end
	end

	local line = string.rep("  ", depth) .. cls .. ' "' .. tostring(nm):gsub('"', "'") .. '"'
	if #flags > 0 then line ..= " [" .. table.concat(flags, " ") .. "]" end
	return line, cls, nm
end

local function buildTree(maxNodes, secondsBudget)
	local t0 = nowsec()
	local deadline = t0 + secondsBudget
	local lines = {}
	local scripts, remotes = {}, {}
	local stack = { { inst = game, depth = -1, path = "" } }
	local count = 0
	local truncated = false
	local lastYield = t0
	local lastProg = t0

	while #stack > 0 do
		local e = table.remove(stack)
		local inst = e.inst

		if e.depth >= 0 then
			if count >= maxNodes then truncated = true break end
			count += 1

			local okL, line, cls = pcall(nodeLine, inst, e.depth)
			if okL then
				lines[#lines + 1] = line
				if cls == "LuaSourceContainer" or cls == "LocalScript" or cls == "ModuleScript" or cls == "Script" then
					scripts[#scripts + 1] = { inst = inst, path = e.path }
				elseif cls == "RemoteEvent" or cls == "RemoteFunction" then
					remotes[#remotes + 1] = inst
				end
			else
				lines[#lines + 1] = string.rep("  ", e.depth) .. '? "<error>"'
			end
		end

		if count < maxNodes then
			local okk, kids = pcall(function() return inst:GetChildren() end)
			if okk and type(kids) == "table" then
				for i = #kids, 1, -1 do
					local kid = kids[i]
					local kname = "?"
					pcall(function() kname = kid.Name end)
					stack[#stack + 1] = {
						inst = kid,
						depth = e.depth + 1,
						path = e.path .. "/" .. tostring(kname),
					}
				end
			end
		end

		local t = nowsec()
		if t - lastYield >= 0.03 then
			yield(0)
			lastYield = nowsec()
			if t >= deadline then truncated = true break end
			if t - lastProg >= 2 then
				progress("map", string.format("%d nodes, %d scripts, %d remotes", count, #scripts, #remotes))
				lastProg = t
			end
		end
	end

	return lines, scripts, remotes, truncated, count
end

-- ============================================================ scripts
local function dumpScripts(scripts, maxScripts, secondsBudget, outdir)
	local t0 = nowsec()
	local deadline = t0 + secondsBudget
	pcall(function() if not isfolder(outdir) then makefolder(outdir) end end)

	local index = {}
	local got = 0
	local lastProg = t0

	local function try(fn)
		local ok, v = pcall(fn)
		if ok and type(v) == "string" and #v > 0 then return v end
		return nil
	end

	for i, s in ipairs(scripts) do
		if i > maxScripts then break end
		if nowsec() > deadline then break end

		local inst = s.inst
		local cls = "?"
		pcall(function() cls = inst.ClassName end)

		local body, tag
		local d = try(function() return decompile(inst) end)
		if d then body, tag = d, "decompiled" end
		if not body then
			local b = try(function() return getscriptbytecode(inst) end)
			if b then body, tag = b, "bytecode" end
		end
		if not body then
			local src = try(function() return inst.Source end)
			if src then body, tag = src, "source" end
		end

		local full = s.path
		pcall(function() full = inst:GetFullName() end)

		if body then
			got += 1
			local fname = string.format("%03d_%s.%s", i, safeFileName(full, 110), tag == "bytecode" and "luauc" or "luau")
			pcall(function() writefile(outdir .. "/" .. fname, body) end)
			index[#index + 1] = string.format("%s\t%s\t%s\t%d", tag, cls, full, #body)
		else
			index[#index + 1] = string.format("failed\t%s\t%s\t-", cls, full)
		end

		yield(0)
		local t = nowsec()
		if t - lastProg >= 2 then
			progress("scripts", string.format("%d/%d, got %d", i, #scripts, got))
			lastProg = t
		end
	end

	local idx = table.concat(index, "\n")
	pcall(function() writefile(outdir .. "/_index.txt", idx) end)
	return idx, got
end

-- ============================================================ remote hooks
local LOG_FILE = "remote_log.txt"
local remoteBuf = {}
local remoteBufCap = 4000
local remoteFlushed, remoteDropped = 0, 0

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

local function rec(kind, inst, arg)
	local ok, p = pcall(function() return inst:GetFullName() end)
	local path = ok and p or "?"
	local line = string.format("[+%s] [%s] %s %s", now(), kind, path, describe(arg))
	if #remoteBuf >= remoteBufCap then
		remoteDropped += 1
		return
	end
	remoteBuf[#remoteBuf + 1] = line
end

-- append text to remote_log.txt: appendfile first, readfile+writefile fallback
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

local function flushRemoteLog()
	if #remoteBuf == 0 then return end
	local chunk = table.concat(remoteBuf, "\n") .. "\n"
	remoteBuf = {}
	if appendText(LOG_FILE, chunk) then
		remoteFlushed += #chunk
	end
end

local function logInit()
	if writefile then
		pcall(function()
			writefile(LOG_FILE, "# remote traffic log — started " .. os.date("!%Y-%m-%d %H:%M:%S UTC") .. "\n")
		end)
	end
end

-- background flush task: ~every 0.35s, keeps hook path cheap
local function startFlushLoop()
	local ok = pcall(function()
		task.spawn(function()
			while true do
				task.wait(0.35)
				pcall(flushRemoteLog)
			end
		end)
	end)
	if not ok then note("flush loop failed to start") end
end

local remoteSet = {}
local function registerRemote(d)
	if remoteSet[d] ~= nil then return end
	local ok = pcall(function()
		if d:IsA("RemoteEvent") then
			remoteSet[d] = "event"
			d.OnClientEvent:Connect(function(...)
				local n = select("#", ...)
				local args = {}
				for i = 1, n do args[i] = select(i, ...) end
				rec("<-event", d, args)
			end)
		elseif d:IsA("RemoteFunction") then
			remoteSet[d] = "func"
		end
	end)
	if not ok then remoteSet[d] = nil end
end

-- hooklib is fetched once and cached in getgenv() so Dump and Tape share it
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

local function installRemoteHooks(remotes)
	local fail = 0
	for _, d in ipairs(remotes) do
		pcall(registerRemote, d)
	end

	-- remotes spawned later (streaming, new zones)
	pcall(function()
		game.DescendantAdded:Connect(function(d)
			pcall(function()
				if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
					registerRemote(d)
				end
			end)
		end)
	end)

	local lib, lerr = loadHookLib()
	if not lib then
		return "namecall hook skipped (" .. tostring(lerr) .. "), onclient only"
	end

	local function handler(self, method, ...)
		if method == "FireServer" and remoteSet[self] == "event" then
			local n = select("#", ...)
			local args = {}
			for i = 1, n do args[i] = select(i, ...) end
			rec("->event", self, args)
			return false
		elseif method == "InvokeServer" and remoteSet[self] then
			local n = select("#", ...)
			local args = {}
			for i = 1, n do args[i] = select(i, ...) end
			rec("->func", self, args)
			return false
		end
		return false
	end

	local ok, info = lib.hookNamecall(handler)
	if not ok then
		-- hook is not needed for return capture anyway: plain passthrough works
		return "namecall hook failed (" .. tostring(info) .. "), onclient only"
	end

	return string.format("ok (fail=%d, %s)", fail, tostring(info))
end

-- ============================================================ main
local rawArgs = ...
local cfg = {
	mode = "all",         -- "all" or "map"
	maxNodes = 12000,
	mapSeconds = 45,
	maxScripts = 400,
	scriptsSeconds = 45,
}
if typeof(rawArgs) == "string" and rawArgs ~= "" then
	cfg.mode = rawArgs
elseif typeof(rawArgs) == "table" then
	for k, v in pairs(rawArgs) do
		if k == "mode" then cfg.mode = tostring(v)
		elseif k == "maxNodes" then cfg.maxNodes = tonumber(v) or cfg.maxNodes
		elseif k == "mapSeconds" then cfg.mapSeconds = tonumber(v) or cfg.mapSeconds
		elseif k == "maxScripts" then cfg.maxScripts = tonumber(v) or cfg.maxScripts
		elseif k == "scriptsSeconds" then cfg.scriptsSeconds = tonumber(v) or cfg.scriptsSeconds
		end
	end
end

-- 1) executor
progress("executor", "start")
local execTxt = dumpExecutor()
writeOut("exec_dump.txt", execTxt)
progress("executor", "done " .. now())
yield(0)

-- 2) tree (bounded by node cap + wall-clock budget)
progress("map", "start")
local mapLines, scriptsFound, remotes, truncated, nodeCount = buildTree(cfg.maxNodes, cfg.mapSeconds)
local mapTxt = table.concat(mapLines, "\n")
if truncated then mapTxt ..= "\n...TRUNCATED (cap " .. tostring(cfg.maxNodes) .. " nodes / " .. tostring(cfg.mapSeconds) .. "s)\n" end
writeOut("datamodel_map.txt", mapTxt)
note("map: %d nodes, %d scripts, %d remotes, %s", nodeCount, #scriptsFound, #remotes, truncated and "truncated" or "full")
progress("map", string.format("done %d nodes %s", nodeCount, truncated and "(truncated)" or ""))
yield(0)

-- 3) scripts
local idxTxt, nscripts = "", 0
if cfg.mode ~= "map" then
	progress("scripts", "start")
	idxTxt, nscripts = dumpScripts(scriptsFound, cfg.maxScripts, cfg.scriptsSeconds, "scripts_dump")
	note("scripts: %d dumped / %d found", nscripts, #scriptsFound)
	progress("scripts", string.format("done %d/%d", nscripts, #scriptsFound))
end

-- 4) remote hooks (stay installed after this script returns)
local remoteHookNote = "skipped"
if cfg.mode ~= "map" then
	logInit()
	startFlushLoop()
	remoteHookNote = installRemoteHooks(remotes)
end

note("remote hooks: %s", remoteHookNote)
note("live log: %s (appendfile=%s)", LOG_FILE, tostring(appendfile ~= nil and "yes" or "no"))

local manifest = table.concat({
	"seed-dump manifest",
	"executor: " .. tostring((function() local ok, id = pcall(function() return identifyexecutor() end) return ok and id or "?" end)()),
	"took: " .. now(),
	table.concat(summary, "\n"),
}, "\n")
writeOut("dump_manifest.txt", manifest)
progress("done", manifest:gsub("\n", " | "))

-- helper API for the session: rescan area / flush log manually
pcall(function()
	getgenv().SeedDump = {
		flush = flushRemoteLog,
		scan = function(maxNodes, seconds)
			local lines2, scripts2, remotes2, trunc2 = buildTree(maxNodes or 6000, seconds or 30)
			writeOut("datamodel_map_2.txt", table.concat(lines2, "\n"))
			note("rescan: %d nodes %s", #lines2, trunc2 and "truncated" or "full")
			return #lines2
		end,
	}
end)

print("== DONE in " .. now() .. " ==")
print(manifest)
return {
	exec = execTxt,
	map = mapTxt,
	scripts = idxTxt,
	manifest = manifest,
}
