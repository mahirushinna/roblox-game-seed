--!nonstrict
-- Dump.luau — one-shot seed dumper for a Roblox game, run inside an executor.
-- Collects: executor identity/globals, DataModel tree, client scripts
-- (decompiled / bytecode / source), and RemoteEvent/RemoteFunction traffic.
-- Writes plain text files to the executor workspace (same folder as this script).

local dump = {}

local startClock = os.clock()
local summary = {}

local function now() return string.format("%.2fs", os.clock() - startClock) end
local function note(fmt, ...) summary[#summary + 1] = string.format(fmt, ...) end

-- utf8-safe truncation for binary blobs (bytecode)
local function truncateUtf8(s, n)
	if #s <= n then return s end
	local cut = n
	for _ = 1, 4 do
		if cut <= 0 then break end
		local ok = pcall(function() return utf8.len(s, 1, cut) end)
		if ok then break end
		cut -= 1
	end
	local ok2, len = pcall(function() return utf8.len(s, 1, cut) end)
	if ok2 and len then
		return string.sub(s, 1, cut)
	end
	return string.sub(s, 1, n)
end

local function stripComments(s)
	if type(s) ~= "string" then return s end
	-- long comment blocks then line comments
	s = s:gsub("%-%-%[(=*)%[.-%]%1%]", "")
	s = s:gsub("%-%-[^\n]*", "")
	return s
end

-- ============================================================ executor
local function dump_executor()
	local lines = {}
	local function say(s) lines[#lines + 1] = tostring(s) end

	say("== IDENTITY ==")
	local ok, id = pcall(function() return identifyexecutor() end)
	say("identifyexecutor: " .. tostring(ok and id or ("ERR " .. tostring(id))))
	local okv, ver = pcall(function() return getexecutorname() end)
	say("version: " .. tostring(okv and ver or "n/a"))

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

	say("\n== GC / LOADED MODULES ==")
	local okgc, gc = pcall(function() return getgc(false) end)
	say("  #getgc(false) = " .. tostring(okgc and #gc or "ERR"))
	local okl, mods = pcall(getloadedmodules)
	if okl and type(mods) == "table" then
		for _, m in pairs(mods) do
			pcall(function() say("  module: " .. tostring(m.Name) .. " (" .. tostring(m) .. ")") end)
		end
	end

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

	local out = table.concat(lines, "\n")
	print(out)
	return out
end

-- ============================================================ datamodel map
local function dump_map(maxNodes, budget)
	maxNodes = maxNodes or 12000
	local lines, count = {}, 0

	local function walk(root, depth)
		for _, inst in ipairs(root:GetChildren()) do
			if count >= maxNodes or os.clock() > budget then return end
			count += 1

			local okc, cls = pcall(function() return inst.ClassName end)
			cls = okc and cls or "?"
			local okn, nm = pcall(function() return inst.Name end)
			nm = okn and nm or "?"

			local flags = {}
			if inst:IsA("BasePart") then
				local okp, p = pcall(function() return inst.Position end)
				local oks, s = pcall(function() return inst.Size end)
				if okp and oks and typeof(p) == "Vector3" and typeof(s) == "Vector3" then
					flags[#flags + 1] = string.format("pos=(%.0f,%.0f,%.0f)", p.X, p.Y, p.Z)
					flags[#flags + 1] = string.format("size=(%.0f,%.0f,%.0f)", s.X, s.Y, s.Z)
				end
			end
			if inst:IsA("Model") then
				local okh, h = pcall(function() return inst:FindFirstChildOfClass("Humanoid") end)
				if okh and h then flags[#flags + 1] = "humanoid" end
			end
			local okpr, pr = pcall(function() return inst:FindFirstChildOfClass("ProximityPrompt") end)
			if okpr and pr then flags[#flags + 1] = "prompt" end
			if inst:IsA("LuaSourceContainer") then
				local oksrc, src = pcall(function() return inst.Source end)
				if oksrc and type(src) == "string" then
					flags[#flags + 1] = "src=" .. #src .. "b"
				else
					flags[#flags + 1] = "src=?"
				end
				local okd, d = pcall(function() return inst.Disabled end)
				if okd and d then flags[#flags + 1] = "disabled" end
			end
			local okat, at = pcall(function() return inst:GetAttributes() end)
			if okat and type(at) == "table" then
				local parts, n = {}, 0
				for k, v in pairs(at) do
					n += 1
					if n > 12 then parts[#parts + 1] = "..." break end
					parts[#parts + 1] = tostring(k) .. "=" .. tostring(v):gsub("\n", " ")
				end
				if #parts > 0 then flags[#flags + 1] = "attrs{" .. table.concat(parts, ",") .. "}" end
			end

			lines[#lines + 1] = string.rep("  ", depth) .. cls .. ' "' .. tostring(nm):gsub('"', "'") .. '"'
				.. (#flags > 0 and (" [" .. table.concat(flags, " ") .. "]") or "")
			walk(inst, depth + 1)
		end
	end

	walk(game, 0)
	if count >= maxNodes then
		lines[#lines + 1] = "...TRUNCATED at " .. count .. " nodes"
	end
	note("map: %d nodes", count)
	return table.concat(lines, "\n"), count
end

-- ============================================================ scripts
local function dump_scripts(maxScripts)
	maxScripts = maxScripts or 2000
	local outdir = "scripts_dump"
	pcall(function() if not isfolder(outdir) then makefolder(outdir) end end)

	local index = {}
	local got = 0
	local function safeName(i, inst)
		local p = inst:GetFullName():gsub("[^%w_%-%.]", "_")
		if #p > 120 then p = string.sub(p, -120) end
		return string.format("%03d_%s", i, p)
	end

	local function try(label, fn)
		local ok, v = pcall(fn)
		if ok and type(v) == "string" and #v > 0 then return v end
		return nil
	end

	-- gather sources: prefer game:GetDescendants, fallback to getinstances gc scan
	local list = {}
	local okd, desc = pcall(function() return game:GetDescendants() end)
	if okd and type(desc) == "table" then
		for _, inst in ipairs(desc) do
			local okc = pcall(function() return inst:IsA("LuaSourceContainer") end)
			if okc and inst:IsA("LuaSourceContainer") then list[#list + 1] = inst end
		end
	else
		local okg, gc = pcall(function() return getgc(false) end)
		if okg then
			for _, v in ipairs(gc) do
				local oki, inst = pcall(function() return v end)
				if oki and typeof(inst) == "Instance" then
					local okl = pcall(function() return inst:IsA("LuaSourceContainer") end)
					if okl and inst:IsA("LuaSourceContainer") then list[#list + 1] = inst end
				end
			end
		end
	end

	for i, inst in ipairs(list) do
		if i > maxScripts then break end
		local cls = "?"
		pcall(function() cls = inst.ClassName end)

		local body, tag
		local d = try("decompile", function() return decompile(inst) end)
		if d then body, tag = d, "decompiled" end
		if not body then
			local b = try("bytecode", function() return getscriptbytecode(inst) end)
			if b then body, tag = b, "bytecode" end
		end
		if not body then
			local s = try("source", function() return inst.Source end)
			if s then body, tag = s, "source" end
		end

		if body then
			got += 1
			local fname = safeName(i, inst) .. "." .. (tag == "bytecode" and "luauc" or "luau")
			pcall(function() writefile(outdir .. "/" .. fname, body) end)
			index[#index + 1] = string.format("%s\t%s\t%s\t%d", tag, cls, inst:GetFullName(), #body)
		else
			index[#index + 1] = string.format("failed\t%s\t%s\t-", cls, inst:GetFullName())
		end
	end

	local idx = table.concat(index, "\n")
	pcall(function() writefile(outdir .. "/_index.txt", idx) end)
	note("scripts: %d dumped / %d found", got, #list)
	return idx, got
end

-- ============================================================ remote hooks
local remoteLog, remoteLogCap = {}, 4000
local remoteHookNote = "installed"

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

-- live log: appended to remote_log.txt on every call so the file grows while you play
local LOG_FILE = "remote_log.txt"
local logFails = 0

local function logAppend(line)
	if appendfile then
		local ok = pcall(function() appendfile(LOG_FILE, line .. "\n") end)
		if ok then return true end
		logFails += 1
	end
	return false
end

local function logInit()
	pcall(function()
		writefile(LOG_FILE, "# remote traffic log — started " .. os.date("!%Y-%m-%d %H:%M:%S UTC") .. "\n")
	end)
end

local function rec(kind, inst, arg)
	local ok, p = pcall(function() return inst:GetFullName() end)
	local path = ok and p or "?"
	local line = string.format("[+%s] [%s] %s %s", now(), kind, path, describe(arg))
	remoteLog[#remoteLog + 1] = line
	print(line)
	logAppend(line)
	if #remoteLog > remoteLogCap then table.remove(remoteLog, 1) end
end

local function installRemoteHooks()
	local wrapped = {}
	local fail = 0
	local okd, desc = pcall(function() return game:GetDescendants() end)
	if not okd or type(desc) ~= "table" then return "no GetDescendants" end

	for _, d in ipairs(desc) do
		local ok = pcall(function()
			if d:IsA("RemoteEvent") and not wrapped[d] then
				wrapped[d] = true
				pcall(function()
					d.OnClientEvent:Connect(function(...)
						local n = select("#", ...)
						local args = {}
						for i = 1, n do args[i] = select(i, ...) end
						rec("<-event", d, args)
					end)
				end)
			elseif d:IsA("RemoteFunction") and not wrapped[d] then
				wrapped[d] = true
			end
		end)
		if not ok then fail += 1 end
	end

	-- outbound: hook __namecall once, catch FireServer / InvokeServer on any remote
	-- remotes spawned after the hook is installed (streaming, new rooms, etc.)
	pcall(function()
		game.DescendantAdded:Connect(function(d)
			pcall(function()
				if d:IsA("RemoteEvent") and not wrapped[d] then
					wrapped[d] = true
					d.OnClientEvent:Connect(function(...)
						local n = select("#", ...)
						local args = {}
						for i = 1, n do args[i] = select(i, ...) end
						rec("<-event", d, args)
					end)
				end
			end)
		end)
	end)

	local hooked = false
	pcall(function()
		local oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
			local method = getnamecallmethod()
			if typeof(self) == "Instance" then
				if method == "FireServer" and self:IsA("RemoteEvent") then
					local n = select("#", ...)
					local args = {}
					for i = 1, n do args[i] = select(i, ...) end
					rec("->event", self, args)
					return oldNamecall(self, ...)
				elseif method == "InvokeServer" and self:IsA("RemoteFunction") then
					local n = select("#", ...)
					local args = {}
					for i = 1, n do args[i] = select(i, ...) end
					rec("->func", self, args)
					local res = table.pack(pcall(function(...) return oldNamecall(self, ...) end, ...))
					if res[1] then
						rec("<-func", self, res[2])
					else
						rec("<-func ERR", self, res[2])
					end
					return table.unpack(res, 2, res.n)
				end
			end
			return oldNamecall(self, ...)
		end)
		if oldNamecall then hooked = true end
	end)

	if not hooked then return "partial (onclient only, namecall hook failed)" end
	return string.format("ok (fail=%d)", fail)
end

-- ============================================================ main
local args = ...
local mode = "all"
if typeof(args) == "string" and args ~= "" then mode = args end

-- 1) executor
local execTxt = dump_executor()
pcall(function() writefile("exec_dump.txt", execTxt) end)

-- 2) map (bounded by node cap + time budget)
local mapTxt, _ = dump_map(12000, os.clock() + 20)
pcall(function() writefile("datamodel_map.txt", mapTxt) end)

-- 3) scripts
local idxTxt, nscripts = dump_scripts(2000)

-- 4) remote hooks (stay installed after this script returns)
if mode == "all" then
	logInit()
	remoteHookNote = installRemoteHooks()
end

note("remote hooks: %s", remoteHookNote)
note("live log: %s (appendfile=%s)", LOG_FILE, tostring(appendfile ~= nil and "yes" or "no"))

local manifest = table.concat({
	"seed-dump manifest",
	"executor: " .. tostring((select(1, pcall(function() return identifyexecutor() end)))),
	"took: " .. now(),
	table.concat(summary, "\n"),
}, "\n")
pcall(function() writefile("dump_manifest.txt", manifest) end)

print("== DONE ==")
print(manifest)
return {
	exec = execTxt,
	map = mapTxt,
	scripts = idxTxt,
	manifest = manifest,
}
