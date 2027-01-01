--[[
    Roblox Game Data Collector v4.2 UNIVERSAL (Executor Inspector)
    Target: Luau / Roblox Client Executors (Mobile & PC) - All Genres
    Output: <ExecutorWorkspace>/AI_GameDump/<PlaceId>_<GameName>/
      - 00_env_and_game.json        (Place, Executor, UNC capabilities)
      - 01_services_tree.txt        (Bounded tree + ALL RemoteEvent/Function inventory + Tags)
      - 02_remotes_log.jsonl        (C->S & S->C Remote traffic + [MARK] bookmarks)
      - 02_remotes_summary.json     (Deduplicated remote signatures, hit counts, callers)
      - 03_player_and_entities.json (Character rig, Tools, Stats, UIs, Teams, Vehicles, grouped NPC/Prompt/Click/Touch templates)
      - 04_interactions_log.jsonl   (Prompts, Clicks, Tools/Backpack, Gui open, Character/Stat/Data changes)
      - 05_scripts_and_ac.json      (Scripts list, getconnections AC audit, universal getgc config/keyword scan)
      - 99_AI_BRIEF.md              (Single condensed multi-genre report to send back for feature development)
      - decompiled/                 (Collision-safe script dumps + _index.txt via "Dump Scripts" button)
]]

local env = (type(getgenv) == "function" and getgenv()) or _G

-- Clean up previous instance if re-executed
if type(env.__AI_PROBE_CLEANUP) == "function" then
    pcall(env.__AI_PROBE_CLEANUP)
end

-- Services
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local StarterGui = game:GetService("StarterGui")
local StarterPack = game:GetService("StarterPack")
local StarterPlayer = game:GetService("StarterPlayer")
local Lighting = game:GetService("Lighting")
local Teams = game:GetService("Teams")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local LogService = game:GetService("LogService")
local ScriptContext = game:GetService("ScriptContext")
local CoreGui = game:GetService("CoreGui")
local MarketplaceService = game:GetService("MarketplaceService")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    Players.PlayerAdded:Wait()
    LocalPlayer = Players.LocalPlayer
end

-- Executor capability resolution (checks getgenv, _G, and global environment)
local function ex(name)
    local v = nil
    pcall(function() v = getgenv()[name] end)
    if v == nil then pcall(function() v = rawget(_G, name) end) end
    if v == nil then
        local ok, gv = pcall(function() return loadstring("return " .. name)() end)
        if ok then v = gv end
    end
    return typeof(v) == "function" and v or nil
end

local fn_getgenv = ex("getgenv") or function() return _G end
local fn_gethui = ex("gethui")
local fn_getrawmetatable = ex("getrawmetatable")
local fn_isreadonly = ex("isreadonly")
local fn_setreadonly = ex("setreadonly")
local fn_hookmetamethod = ex("hookmetamethod")
local fn_hookfunction = ex("hookfunction")
local fn_newcclosure = ex("newcclosure") or function(f) return f end
local fn_getnamecallmethod = ex("getnamecallmethod")
local fn_checkcaller = ex("checkcaller") or function() return false end
local fn_getgc = ex("getgc")
local fn_getconnections = ex("getconnections")
local fn_getinfo = ex("getinfo") or (debug and debug.getinfo) or nil
local fn_getconstants = ex("getconstants") or (debug and debug.getconstants) or nil
local fn_getupvalues = ex("getupvalues") or (debug and debug.getupvalues) or nil
local fn_decompile = ex("decompile")
local fn_writefile = ex("writefile")
local fn_appendfile = ex("appendfile")
local fn_readfile = ex("readfile")
local fn_isfile = ex("isfile")
local fn_isfolder = ex("isfolder")
local fn_makefolder = ex("makefolder")
local fn_setclipboard = ex("setclipboard") or ex("toclipboard")
local fn_identifyexecutor = ex("identifyexecutor") or ex("getexecutorname")

local MY_ENV = getfenv(1)
local fn_iscclosure = ex("iscclosure")
local fn_getnilinstances = ex("getnilinstances")

-- State
local State = {
    unloaded = false,
    spyEnabled = true,
    spyMode = "SAFE_S2C",    -- "SAFE_S2C" | "HOOKFN" | "FULL_NC"
    acBypassActive = false,
    acBypassInfo = { funcs = 0, conns = 0, blocked = 0 },
    logIncoming = true,
    autoThrottle = true,
    connections = {},
    remoteHooksActive = false,
    hookStatus = "safe_s2c",
    unhookNamecall = nil,
    hookFnInstalled = false,
    kickHooked = false,
    oldKick = nil,
    oldFireServer = nil,
    oldInvokeServer = nil,
    oldUnreliableFireServer = nil,
    dirtyEntities = false,
    dirtyBrief = false,
    lastEntityScan = 0,
    isMinimized = false,
    dumpActive = false,
    dumpStop = false,
    dumpGatherLock = false,
    decompiledSet = setmetatable({}, { __mode = "k" }),
    decompiledPaths = {},
    replicatedMobSamples = {},
    recentInteractions = {},
    staticLogicLines = {},
    remoteQueue = {},
    interactionQueue = {},
    remoteSummary = {},      -- [key] = { dir, path, class, method, count, callers, lastArgs, firstSeen, lastSeen }
    remoteRate = {},         -- [path] = { sec = int, count = int, dropped = int }
    ignoredRemotes = {},     -- [path] = true
    lastRemotePath = nil,
    stats = {
        remotesLogged = 0,
        interactionsLogged = 0,
        entitiesFound = 0,
        scriptsFound = 0,
        gcHits = 0,
        decompiled = 0,
    },
    startTime = os.clock(),
    dumpDir = nil,
    lastBriefText = "",
}

local DEFAULT_NOISY_PATTERNS = {
    "ping", "heartbeat", "keepalive", "latency", "mouse", "camera", "lookvector", "replicatesignal"
}

-- Helpers
local function safeCall(fn, ...)
    local ok, res = pcall(fn, ...)
    if ok then return res end
    return nil
end

local function sanitizeFileName(str, maxLen)
    str = tostring(str or "Unknown")
    str = str:gsub("[^%w%-%_ ]", ""):gsub("%s+", "_")
    if #str == 0 then str = "Unknown" end
    local cap = maxLen or 48
    if #str > cap then str = str:sub(1, cap) end
    return str
end

local function shortHash(str)
    local h = 5381
    str = tostring(str or "")
    for i = 1, #str do
        h = (h * 33 + string.byte(str, i)) % 1048576
    end
    return string.format("%05x", h)
end

local function buildScriptFileName(fullPath)
    local p = tostring(fullPath or "Unknown")
    local lpPrefix = "Players." .. tostring(LocalPlayer.Name) .. "."
    if string.sub(p, 1, #lpPrefix) == lpPrefix then
        p = "Player." .. string.sub(p, #lpPrefix + 1)
    end
    local clean = p:gsub("%.", "_"):gsub("[^%w%-%_]", "_")
    if #clean > 86 then
        clean = string.sub(clean, 1, 28) .. "__" .. string.sub(clean, -54)
    end
    return clean .. "_" .. shortHash(fullPath)
end

local function safeFullName(inst)
    if typeof(inst) ~= "Instance" then return tostring(inst) end
    local ok, parts = pcall(function()
        local chain = {}
        local cur = inst
        local guard = 0
        while cur and cur ~= game and guard < 32 do
            guard += 1
            table.insert(chain, 1, cur.Name)
            cur = cur.Parent
        end
        return table.concat(chain, ".")
    end)
    return (ok and parts and #parts > 0) and parts or ("<Instance:" .. tostring(safeCall(function() return inst.ClassName end) or "?") .. ">")
end

local function formatClock()
    return string.format("%.3f", os.clock() - State.startTime)
end

local function trackConn(conn)
    if conn then
        table.insert(State.connections, conn)
    end
    return conn
end

-- Sanitize arbitrary Luau/Roblox values for safe JSONEncode (no cycles, mixed keys, NaN/Inf, or raw Instances)
local function sanitizeValue(val, depth, seen)
    depth = depth or 0
    seen = seen or {}
    local t = typeof(val)

    if t == "nil" or t == "boolean" then
        return val
    elseif t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            return "<Number:" .. tostring(val) .. ">"
        end
        return math.floor(val * 10000 + 0.5) / 10000
    elseif t == "string" then
        if #val > 256 then
            return string.sub(val, 1, 256) .. "...(len=" .. #val .. ")"
        end
        return val
    elseif t == "Instance" then
        return {
            __type = "Instance",
            class = safeCall(function() return val.ClassName end) or "Instance",
            path = safeFullName(val),
        }
    elseif t == "Vector3" then
        return { __type = "Vector3", x = math.round(val.X * 1000) / 1000, y = math.round(val.Y * 1000) / 1000, z = math.round(val.Z * 1000) / 1000 }
    elseif t == "Vector2" then
        return { __type = "Vector2", x = math.round(val.X * 1000) / 1000, y = math.round(val.Y * 1000) / 1000 }
    elseif t == "CFrame" then
        local p = val.Position
        return {
            __type = "CFrame",
            pos = { math.round(p.X * 100) / 100, math.round(p.Y * 100) / 100, math.round(p.Z * 100) / 100 },
            look = { math.round(val.LookVector.X * 1000) / 1000, math.round(val.LookVector.Y * 1000) / 1000, math.round(val.LookVector.Z * 1000) / 1000 },
        }
    elseif t == "Color3" then
        return { __type = "Color3", r = math.round(val.R * 255), g = math.round(val.G * 255), b = math.round(val.B * 255) }
    elseif t == "UDim2" then
        return { __type = "UDim2", tostring(val) }
    elseif t == "EnumItem" then
        return tostring(val)
    elseif t == "buffer" then
        local len = buffer and buffer.len and buffer.len(val) or 0
        local hexPreview = ""
        if buffer and buffer.readu8 and len > 0 then
            local parts = {}
            for i = 0, math.min(len - 1, 23) do
                table.insert(parts, string.format("%02X", buffer.readu8(val, i)))
            end
            hexPreview = table.concat(parts, " ") .. (len > 24 and " ..." or "")
        end
        return { __type = "buffer", len = len, hex = hexPreview }
    elseif t == "function" then
        local infoStr = "function"
        if fn_getinfo then
            local ok, info = pcall(fn_getinfo, val)
            if ok and type(info) == "table" then
                infoStr = string.format("fn(%s:%s)", tostring(info.name or "?"), tostring(info.short_src or "?"))
            end
        end
        return infoStr
    elseif t == "table" then
        if seen[val] then return "<Cycle>" end
        if depth >= 4 then return "<MaxDepth>" end
        seen[val] = true

        local out = {}
        local count = 0
        for k, v in pairs(val) do
            count += 1
            if count > 25 then
                out["__truncated"] = "more_keys"
                break
            end
            local keyStr = tostring(k)
            if typeof(k) == "Instance" then
                keyStr = safeFullName(k)
            end
            out[keyStr] = sanitizeValue(v, depth + 1, seen)
        end
        seen[val] = nil
        return out
    else
        return "<" .. t .. ":" .. tostring(val) .. ">"
    end
end

local function jsonEncodeSafe(tbl)
    local ok, res = pcall(function()
        return HttpService:JSONEncode(tbl)
    end)
    if ok then return res end
    return HttpService:JSONEncode({ error = "json_encode_failed", raw = tostring(res) })
end

-- Early declaration so namecall/kick/bypass hooks can log interactions without nil forward calls
local hookedTools = setmetatable({}, { __mode = "k" })
local hookedClicks = setmetatable({}, { __mode = "k" })
local hookedGuis = setmetatable({}, { __mode = "k" })

local function logInteraction(kind, detail)
    if State.unloaded then return end
    local rec = {
        t = formatClock(),
        kind = kind,
        detail = sanitizeValue(detail, 0, {}),
    }
    table.insert(State.interactionQueue, rec)
    table.insert(State.recentInteractions, rec)
    if #State.recentInteractions > 25 then
        table.remove(State.recentInteractions, 1)
    end
    State.stats.interactionsLogged += 1
    State.dirtyBrief = true
end

-- File I/O layer
local FileSystemReady = (fn_writefile ~= nil)
local FileFallbackBuffers = {}

local function ensureDir(path)
    if not FileSystemReady then return false end
    if fn_isfolder and fn_makefolder then
        local ok, exists = pcall(fn_isfolder, path)
        if ok and not exists then
            pcall(fn_makefolder, path)
        end
        return true
    end
    return true
end

local function writeDumpFile(relName, content)
    if not State.dumpDir then return end
    local fullPath = State.dumpDir .. "/" .. relName
    if FileSystemReady then
        pcall(fn_writefile, fullPath, content)
    else
        FileFallbackBuffers[relName] = content
    end
end

local function appendDumpFile(relName, line)
    if not State.dumpDir then return end
    local fullPath = State.dumpDir .. "/" .. relName
    if FileSystemReady then
        if fn_appendfile then
            local ok = pcall(fn_appendfile, fullPath, line)
            if ok then return end
        end
        -- Fallback for executors with writefile but no appendfile
        local prev = ""
        if fn_isfile and fn_readfile then
            local okExists, exists = pcall(fn_isfile, fullPath)
            if okExists and exists then
                local okRead, content = pcall(fn_readfile, fullPath)
                if okRead and type(content) == "string" then prev = content end
            end
        end
        pcall(fn_writefile, fullPath, prev .. line)
    else
        FileFallbackBuffers[relName] = (FileFallbackBuffers[relName] or "") .. line
    end
end

-- Init output folder
local placeName = safeCall(function()
    return MarketplaceService:GetProductInfo(game.PlaceId).Name
end) or "RobloxGame"

local rootFolder = "AI_GameDump"
ensureDir(rootFolder)
State.dumpDir = string.format("%s/%d_%s", rootFolder, game.PlaceId, sanitizeFileName(placeName))
ensureDir(State.dumpDir)
ensureDir(State.dumpDir .. "/decompiled")

-- 1. Environment & Executor Capabilities
local function collectEnvReport()
    local execName, execVer = "Unknown", ""
    if fn_identifyexecutor then
        local ok, a, b = pcall(fn_identifyexecutor)
        if ok then
            execName = tostring(a or "Unknown")
            execVer = tostring(b or "")
        end
    end

    local report = {
        timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        game = {
            Name = placeName,
            PlaceId = game.PlaceId,
            GameId = game.GameId,
            PlaceVersion = game.PlaceVersion,
            JobId = game.JobId,
        },
        localPlayer = {
            Name = LocalPlayer.Name,
            DisplayName = LocalPlayer.DisplayName,
            UserId = LocalPlayer.UserId,
            AccountAge = LocalPlayer.AccountAge,
            Team = LocalPlayer.Team and LocalPlayer.Team.Name or nil,
        },
        executor = {
            name = execName,
            version = execVer,
            capabilities = {
                hookmetamethod = fn_hookmetamethod ~= nil,
                hookfunction = fn_hookfunction ~= nil,
                getnamecallmethod = fn_getnamecallmethod ~= nil,
                checkcaller = fn_checkcaller ~= nil,
                newcclosure = type(newcclosure) == "function",
                getgc = fn_getgc ~= nil,
                getconnections = fn_getconnections ~= nil,
                getconstants = fn_getconstants ~= nil,
                getupvalues = fn_getupvalues ~= nil,
                decompile = fn_decompile ~= nil,
                writefile = fn_writefile ~= nil,
                appendfile = fn_appendfile ~= nil,
                setclipboard = fn_setclipboard ~= nil,
                gethui = fn_gethui ~= nil,
                Drawing = type(Drawing) == "table" or type(Drawing) == "userdata",
                fireclickdetector = type(fireclickdetector) == "function",
                fireproximityprompt = type(fireproximityprompt) == "function",
                firetouchinterest = type(firetouchinterest) == "function",
            },
        },
        dumpDir = State.dumpDir,
    }
    writeDumpFile("00_env_and_game.json", jsonEncodeSafe(report))
    return report
end

-- 2. Bounded Services Tree + CollectionService Tags
local function dumpInstanceTree(root, maxDepth, maxChildren)
    local lines = {}
    local visited = 0
    local function walk(inst, depth)
        if depth > maxDepth then return end
        visited += 1
        if visited % 400 == 0 then task.wait() end
        local indent = string.rep("  ", depth)
        local extra = ""

        if inst:IsA("ValueBase") then
            local v = safeCall(function() return inst.Value end)
            extra = extra .. " [Val=" .. tostring(v) .. "]"
        elseif inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction") or inst:IsA("UnreliableRemoteEvent") then
            extra = extra .. " [REMOTE]"
        elseif inst:IsA("ProximityPrompt") then
            extra = extra .. string.format(" [Prompt:%s/%s]", tostring(inst.ActionText), tostring(inst.ObjectText))
        elseif inst:IsA("ClickDetector") then
            extra = extra .. string.format(" [ClickDist=%.1f]", inst.MaxActivationDistance)
        elseif inst:IsA("VehicleSeat") then
            extra = extra .. string.format(" [VehicleSeat MaxSpd=%.1f]", inst.MaxSpeed)
        elseif inst:IsA("TextLabel") or inst:IsA("TextButton") then
            local txt = safeCall(function() return inst.Text end)
            if txt and #txt > 0 and #txt <= 40 then
                extra = extra .. string.format(" [Text=%q]", txt)
            end
        end

        local attrs = safeCall(function() return inst:GetAttributes() end)
        if attrs and next(attrs) ~= nil then
            local keys = {}
            for k, v in pairs(attrs) do
                table.insert(keys, string.format("%s=%s", tostring(k), tostring(v)))
                if #keys >= 5 then break end
            end
            extra = extra .. " {Attr: " .. table.concat(keys, ", ") .. "}"
        end

        table.insert(lines, string.format("%s- %s (%s)%s", indent, inst.Name, inst.ClassName, extra))

        if depth == maxDepth then return end
        local ok, children = pcall(function() return inst:GetChildren() end)
        if not ok then return end

        local limit = (depth == 0 and maxChildren < 100) and math.max(maxChildren, 90) or maxChildren
        local shown = 0
        for _, child in ipairs(children) do
            shown += 1
            if shown > limit then
                table.insert(lines, string.format("%s  ... (+%d more children)", indent, #children - limit))
                break
            end
            walk(child, depth + 1)
        end
    end

    walk(root, 0)
    return table.concat(lines, "\n")
end

local function collectServicesTree()
    local sections = {}
    local targets = {
        { name = "ReplicatedStorage", inst = ReplicatedStorage, depth = 4, max = 50 },
        { name = "ReplicatedFirst", inst = ReplicatedFirst, depth = 3, max = 35 },
        { name = "Workspace (Top 4 Levels)", inst = workspace, depth = 4, max = 45 },
        { name = "CurrentCamera (ViewModel/Effects)", inst = workspace.CurrentCamera, depth = 3, max = 30 },
        { name = "LocalPlayer (leaderstats/data)", inst = LocalPlayer, depth = 3, max = 40 },
        { name = "PlayerGui", inst = LocalPlayer:FindFirstChildOfClass("PlayerGui"), depth = 4, max = 40 },
        { name = "PlayerScripts", inst = LocalPlayer:FindFirstChild("PlayerScripts"), depth = 3, max = 40 },
        { name = "StarterPack", inst = StarterPack, depth = 3, max = 35 },
        { name = "StarterPlayerScripts", inst = StarterPlayer:FindFirstChild("StarterPlayerScripts"), depth = 3, max = 35 },
        { name = "StarterGui", inst = StarterGui, depth = 3, max = 30 },
        { name = "Lighting", inst = Lighting, depth = 2, max = 30 },
        { name = "Teams", inst = Teams, depth = 2, max = 30 },
    }

    for _, t in ipairs(targets) do
        if t.inst then
            table.insert(sections, "=== " .. t.name .. " ===")
            table.insert(sections, dumpInstanceTree(t.inst, t.depth, t.max))
            table.insert(sections, "")
        end
    end

    -- Full RemoteEvent / RemoteFunction / UnreliableRemoteEvent Inventory (untruncated by folder child caps)
    local remoteList = {}
    local remoteSeen = {}
    local repMobs, repMobSeen = {}, {}
    local function scanRemotes(root, capNodes, collectMobs)
        if not root then return end
        local n = 0
        for _, inst in ipairs(root:GetDescendants()) do
            n += 1
            if n % 450 == 0 then task.wait() end
            if capNodes and n > capNodes then break end
            if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction") or inst:IsA("UnreliableRemoteEvent") then
                if not remoteSeen[inst] and #remoteList < 400 then
                    remoteSeen[inst] = true
                    table.insert(remoteList, string.format("  [%s] %s", inst.ClassName, safeFullName(inst)))
                end
            elseif collectMobs and inst:IsA("Humanoid") and #repMobs < 80 then
                local m = inst.Parent
                if m and m:IsA("Model") and not repMobSeen[m] then
                    repMobSeen[m] = true
                    table.insert(repMobs, {
                        name = m.Name,
                        path = safeFullName(m),
                        hp = inst.MaxHealth,
                    })
                end
            end
        end
    end
    scanRemotes(ReplicatedStorage, nil, true)
    State.replicatedMobSamples = repMobs
    scanRemotes(ReplicatedFirst)
    scanRemotes(Lighting)
    scanRemotes(StarterPack)
    scanRemotes(LocalPlayer, 2500)
    scanRemotes(workspace, 3000)
    table.sort(remoteList)
    State.discoveredRemotes = remoteList
    table.insert(sections, "=== ALL DISCOVERED REMOTES (" .. #remoteList .. ") ===")
    for _, line in ipairs(remoteList) do
        table.insert(sections, line)
    end
    table.insert(sections, "")

    -- CollectionService Tags
    local tagsOk, tags = pcall(function() return CollectionService:GetAllTags() end)
    if tagsOk and type(tags) == "table" then
        table.insert(sections, "=== CollectionService Tags (" .. #tags .. ") ===")
        for i, tag in ipairs(tags) do
            if i > 120 then
                table.insert(sections, "... (+more tags)")
                break
            end
            local tagged = safeCall(function() return CollectionService:GetTagged(tag) end) or {}
            local sample = tagged[1] and safeFullName(tagged[1]) or "none"
            table.insert(sections, string.format("  [%s] count=%d sample=%s", tostring(tag), #tagged, sample))
        end
    end

    local fullTree = table.concat(sections, "\n")
    writeDumpFile("01_services_tree.txt", fullTree)
    return fullTree
end

local SPECIAL_ATTR_HINTS = {
    "price", "cost", "stage", "checkpoint", "egg", "hatch", "pet",
    "dropper", "tycoon", "owner", "plot", "level", "tower", "door",
    "key", "loot", "ore", "tree", "fish", "crate", "chest", "coin", "gem", "rarity"
}

local function hasSpecialGameplayAttr(attrs)
    if type(attrs) ~= "table" or next(attrs) == nil then return false end
    for k, _ in pairs(attrs) do
        local low = string.lower(tostring(k))
        for _, hint in ipairs(SPECIAL_ATTR_HINTS) do
            if string.find(low, hint, 1, true) then
                return true
            end
        end
    end
    return false
end

-- 3. Player, Character, Tools, UI, Vehicles & Grouped Multi-Genre Entities / Interactables
local function collectPlayerAndEntities()
    local char = LocalPlayer.Character
    local charInfo = nil
    if char then
        local parts = {}
        local humInfo = nil
        local charScripts = {}
        for _, desc in ipairs(char:GetChildren()) do
            if desc:IsA("BasePart") then
                table.insert(parts, {
                    name = desc.Name,
                    class = desc.ClassName,
                    size = { math.round(desc.Size.X * 100) / 100, math.round(desc.Size.Y * 100) / 100, math.round(desc.Size.Z * 100) / 100 },
                    canCollide = desc.CanCollide,
                })
            elseif desc:IsA("Humanoid") then
                humInfo = {
                    Name = desc.Name,
                    RigType = tostring(desc.RigType),
                    Health = desc.Health,
                    MaxHealth = desc.MaxHealth,
                    WalkSpeed = desc.WalkSpeed,
                    JumpPower = desc.JumpPower,
                    JumpHeight = desc.JumpHeight,
                    UseJumpPower = desc.UseJumpPower,
                    HipHeight = desc.HipHeight,
                }
            elseif desc:IsA("LocalScript") or desc:IsA("Script") then
                table.insert(charScripts, desc.Name .. " (" .. desc.ClassName .. ")")
            end
        end
        charInfo = {
            path = safeFullName(char),
            attributes = sanitizeValue(char:GetAttributes(), 0, {}),
            humanoid = humInfo,
            parts = parts,
            scripts = charScripts,
        }
    end

    -- Tools (Equipped + Backpack + StarterPack)
    local tools = {}
    local function inspectTool(tool, loc)
        local sub = {}
        for _, c in ipairs(tool:GetChildren()) do
            table.insert(sub, c.Name .. "(" .. c.ClassName .. ")")
        end
        table.insert(tools, {
            name = tool.Name,
            location = loc,
            attributes = sanitizeValue(tool:GetAttributes(), 0, {}),
            children = sub,
        })
    end
    if char then
        for _, c in ipairs(char:GetChildren()) do
            if c:IsA("Tool") then inspectTool(c, "Character") end
        end
    end
    local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
    if backpack then
        for _, c in ipairs(backpack:GetChildren()) do
            if c:IsA("Tool") then inspectTool(c, "Backpack") end
        end
    end
    for _, c in ipairs(StarterPack:GetChildren()) do
        if c:IsA("Tool") then inspectTool(c, "StarterPack") end
    end

    -- Player stats / leaderstats / data folders
    local playerValues = {}
    for _, c in ipairs(LocalPlayer:GetChildren()) do
        if c:IsA("Folder") or c:IsA("Configuration") or c.Name == "leaderstats" then
            local entries = {}
            for _, v in ipairs(c:GetChildren()) do
                if v:IsA("ValueBase") then
                    entries[v.Name] = sanitizeValue(v.Value, 0, {})
                end
            end
            if next(entries) ~= nil then
                playerValues[c.Name] = entries
            end
        end
    end

    -- UI Screens & Teams (helpful for Simulator / Tycoon / Pet / FPS / RPG)
    local uiScreens = {}
    local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pgui then
        for _, sg in ipairs(pgui:GetChildren()) do
            if sg:IsA("ScreenGui") and sg.Name ~= "AI_GameProbe_UI" then
                table.insert(uiScreens, { name = sg.Name, enabled = sg.Enabled })
            end
        end
    end
    local teamsList = {}
    for _, tm in ipairs(Teams:GetTeams()) do
        table.insert(teamsList, { name = tm.Name, players = #tm:GetPlayers() })
    end

    -- Camera (+ direct children such as FPS ViewModels)
    local cam = workspace.CurrentCamera
    local camKids = {}
    if cam then
        for i, kc in ipairs(cam:GetChildren()) do
            if i > 20 then break end
            table.insert(camKids, kc.Name .. "(" .. kc.ClassName .. ")")
        end
    end
    local camInfo = cam and {
        CameraType = tostring(cam.CameraType),
        FieldOfView = cam.FieldOfView,
        Subject = cam.CameraSubject and safeFullName(cam.CameraSubject) or nil,
        children = camKids,
    } or nil

    -- Scan Workspace for NPCs/Mobs, Prompts, ClickDetectors, Touchables, Vehicles & Special Models
    local entityTemplates = {}
    local promptTemplates, promptCount, promptUnique = {}, 0, 0
    local clickTemplates, clickCount, clickUnique = {}, 0, 0
    local touchTemplates, touchCount, touchUnique = {}, 0, 0
    local vehicleTemplates, vehicleCount, vehicleUnique = {}, 0, 0
    local specialTemplates, specialUnique = {}, 0

    local seenModels = {}
    local playerChars = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character then playerChars[p.Character] = true end
    end

    local totalDesc = 0
    for _, inst in ipairs(workspace:GetDescendants()) do
        totalDesc += 1
        if totalDesc % 450 == 0 then task.wait() end

        if inst:IsA("Humanoid") then
            local model = inst.Parent
            if model and model:IsA("Model") and not seenModels[model] and not playerChars[model] then
                seenModels[model] = true
                local parentPath = model.Parent and safeFullName(model.Parent) or "Workspace"
                local key = parentPath .. " :: " .. model.Name:gsub("%d+$", "#")
                if not entityTemplates[key] then
                    local childParts = {}
                    for _, cp in ipairs(model:GetChildren()) do
                        if cp:IsA("BasePart") or cp:IsA("Humanoid") or cp:IsA("Folder") then
                            table.insert(childParts, cp.Name .. "(" .. cp.ClassName .. ")")
                        end
                    end
                    entityTemplates[key] = {
                        samplePath = safeFullName(model),
                        parentFolder = parentPath,
                        count = 0,
                        health = inst.Health,
                        maxHealth = inst.MaxHealth,
                        attributes = sanitizeValue(model:GetAttributes(), 0, {}),
                        tags = CollectionService:GetTags(model),
                        parts = childParts,
                    }
                end
                entityTemplates[key].count += 1
            end
        elseif inst:IsA("ProximityPrompt") then
            promptCount += 1
            local p = inst.Parent
            local pFolder = (p and p.Parent) and safeFullName(p.Parent) or "Workspace"
            local pName = p and p.Name:gsub("%d+$", "#") or "Prompt"
            local key = string.format("%s :: %s [%s/%s]", pFolder, pName, tostring(inst.ActionText), tostring(inst.ObjectText))
            if promptTemplates[key] then
                promptTemplates[key].count += 1
            elseif promptUnique < 80 then
                promptUnique += 1
                promptTemplates[key] = {
                    samplePath = safeFullName(inst),
                    action = inst.ActionText,
                    object = inst.ObjectText,
                    hold = inst.HoldDuration,
                    maxDist = inst.MaxActivationDistance,
                    count = 1,
                }
            end
        elseif inst:IsA("ClickDetector") then
            clickCount += 1
            local p = inst.Parent
            local pFolder = (p and p.Parent) and safeFullName(p.Parent) or "Workspace"
            local pName = p and p.Name:gsub("%d+$", "#") or "Click"
            local key = pFolder .. " :: " .. pName
            if clickTemplates[key] then
                clickTemplates[key].count += 1
            elseif clickUnique < 80 then
                clickUnique += 1
                clickTemplates[key] = {
                    samplePath = safeFullName(inst),
                    maxDist = inst.MaxActivationDistance,
                    count = 1,
                }
            end
        elseif inst:IsA("TouchTransmitter") then
            local p = inst.Parent
            if p and not (char and p:IsDescendantOf(char)) then
                touchCount += 1
                local pFolder = p.Parent and safeFullName(p.Parent) or "Workspace"
                local key = pFolder .. " :: " .. p.Name:gsub("%d+$", "#")
                if touchTemplates[key] then
                    touchTemplates[key].count += 1
                elseif touchUnique < 80 then
                    touchUnique += 1
                    touchTemplates[key] = {
                        samplePath = safeFullName(p),
                        count = 1,
                    }
                end
            end
        elseif inst:IsA("VehicleSeat") then
            vehicleCount += 1
            local p = inst.Parent
            local pFolder = p and safeFullName(p) or "Workspace"
            local key = pFolder:gsub("%d+$", "#")
            if vehicleTemplates[key] then
                vehicleTemplates[key].count += 1
            elseif vehicleUnique < 30 then
                vehicleUnique += 1
                vehicleTemplates[key] = {
                    samplePath = safeFullName(inst),
                    maxSpeed = inst.MaxSpeed,
                    torque = inst.Torque,
                    count = 1,
                }
            end
        elseif inst:IsA("Model") and not seenModels[inst] and not playerChars[inst] and specialUnique < 60 then
            local attrs = inst:GetAttributes()
            if hasSpecialGameplayAttr(attrs) then
                seenModels[inst] = true
                local parentPath = inst.Parent and safeFullName(inst.Parent) or "Workspace"
                local key = parentPath .. " :: " .. inst.Name:gsub("%d+$", "#")
                if specialTemplates[key] then
                    specialTemplates[key].count += 1
                else
                    specialUnique += 1
                    specialTemplates[key] = {
                        samplePath = safeFullName(inst),
                        count = 1,
                        attributes = sanitizeValue(attrs, 0, {}),
                        tags = CollectionService:GetTags(inst),
                    }
                end
            end
        end
    end

    local entityCount = 0
    for _, v in pairs(entityTemplates) do entityCount += v.count end
    State.stats.entitiesFound = entityCount
    State.lastEntityScan = os.clock()

    local genreHints = {}
    if #teamsList >= 2 then table.insert(genreHints, "Teams/PvP(" .. #teamsList .. ")") end
    if #camKids > 0 then table.insert(genreHints, "CameraObj(" .. table.concat(camKids, ",") .. ")") end
    if #tools > 0 then table.insert(genreHints, "Tools(" .. #tools .. ")") end
    if entityCount > 0 then table.insert(genreHints, "NPC/Mobs(" .. entityCount .. ")") end
    if promptCount > 0 then table.insert(genreHints, "Prompts(" .. promptCount .. "/" .. promptUnique .. "uniq)") end
    if clickCount > 0 then table.insert(genreHints, "Clicks(" .. clickCount .. "/" .. clickUnique .. "uniq)") end
    if touchCount > 0 then table.insert(genreHints, "TouchPads(" .. touchCount .. "/" .. touchUnique .. "uniq)") end
    if vehicleCount > 0 then table.insert(genreHints, "Vehicles(" .. vehicleCount .. ")") end
    if specialUnique > 0 then table.insert(genreHints, "AttrObjects(" .. specialUnique .. ")") end

    local data = {
        genreHints = genreHints,
        camera = camInfo,
        teams = teamsList,
        uiScreens = uiScreens,
        playerAttributes = sanitizeValue(LocalPlayer:GetAttributes(), 0, {}),
        playerValues = playerValues,
        character = charInfo,
        tools = tools,
        npcOrMobTemplates = entityTemplates,
        proximityPrompts = promptTemplates,
        clickDetectors = clickTemplates,
        touchInterests = touchTemplates,
        vehicleSeats = vehicleTemplates,
        specialAttrModels = specialTemplates,
        interactableTotals = {
            prompts = promptCount,
            clicks = clickCount,
            touchables = touchCount,
            vehicles = vehicleCount,
        },
    }
    writeDumpFile("03_player_and_entities.json", jsonEncodeSafe(data))
    return data
end

local GC_CONFIG_KEYS = {
    -- Combat / FPS
    "Damage", "Cooldown", "Range", "Speed", "WalkSpeed", "MaxHealth", "Ammo", "FireRate",
    "Hitbox", "Spread", "Recoil", "ReloadTime", "ClipSize", "CritChance", "AttackSpeed",
    -- RPG / Anime / Simulator / Tycoon / Pet / Economy / RNG
    "Price", "Cost", "Multiplier", "Income", "Reward", "Luck", "HatchTime", "DropRate",
    "Rarity", "Weight", "Chance", "Rebirth", "Capacity", "Upgrade", "Value",
    "Beli", "Fragments", "Level", "Mastery", "ReqLevel", "Requirement", "Quest", "Drops", "Exp",
    -- Movement / Vehicle / Physics
    "JumpPower", "MaxSpeed", "Torque", "Horsepower", "Fuel", "Stamina", "Duration", "Delay", "WaitTime"
}
local GC_AC_KEYWORDS = {
    "namecallinstance", "indexinstance", "newindexinstance", "namecall", "detector",
    "anticheat", "anti_cheat", "cheat", "kick", "ban", "exploit", "speedhack",
    "fly", "noclip", "teleport", "tamper", "detected", "flag", "sanity"
}

-- Collect interesting config tables & AC-keyword functions from one GC entry
local function inspectGcEntry(obj, ot, gcFindings)
    if ot == "table" and #gcFindings.interestingTables < 75 then
        local matched = 0
        for _, k in ipairs(GC_CONFIG_KEYS) do
            if rawget(obj, k) ~= nil or rawget(obj, k:lower()) ~= nil then
                matched += 1
                if matched >= 2 then break end
            end
        end
        if matched >= 2 then
            table.insert(gcFindings.interestingTables, sanitizeValue(obj, 0, {}))
        end
    elseif ot == "function" and fn_getconstants and #gcFindings.keywordFunctions < 60 then
        local fEnv = safeCall(getfenv, obj)
        if fEnv ~= MY_ENV then
            local okC, consts = pcall(fn_getconstants, obj)
            if okC and type(consts) == "table" then
                local hits = {}
                for _, c in pairs(consts) do
                    if type(c) == "string" and #c < 64 then
                        local low = c:lower()
                        for _, kw in ipairs(GC_AC_KEYWORDS) do
                            if low:find(kw, 1, true) then
                                table.insert(hits, c)
                                break
                            end
                        end
                    end
                end
                if #hits > 0 then
                    local src = "?"
                    if fn_getinfo then
                        local okI, info = pcall(fn_getinfo, obj)
                        if okI and info then
                            src = tostring(info.short_src or "?") .. ":" .. tostring(info.name or "?")
                        end
                    end
                    table.insert(gcFindings.keywordFunctions, { src = src, constants = hits })
                end
            end
        end
    end
end

-- 4. Scripts & Anti-Cheat / GC Scanner
local function collectScriptsAndAC(deepGc)
    local scripts = {
        PlayerScripts = {},
        PlayerGui = {},
        Backpack = {},
        Character = {},
        StarterPack = {},
        Lighting = {},
        ReplicatedFirst = {},
        ReplicatedStorage = {},
        NilInstances = {},
    }
    local function gatherScripts(root, bucket)
        if not root then return end
        for _, d in ipairs(root:GetDescendants()) do
            if d:IsA("LocalScript") or d:IsA("ModuleScript") then
                table.insert(bucket, {
                    class = d.ClassName,
                    path = safeFullName(d),
                })
            end
        end
    end
    gatherScripts(LocalPlayer:FindFirstChild("PlayerScripts"), scripts.PlayerScripts)
    gatherScripts(LocalPlayer:FindFirstChildOfClass("PlayerGui"), scripts.PlayerGui)
    gatherScripts(LocalPlayer:FindFirstChildOfClass("Backpack"), scripts.Backpack)
    gatherScripts(LocalPlayer.Character, scripts.Character)
    gatherScripts(StarterPack, scripts.StarterPack)
    gatherScripts(Lighting, scripts.Lighting)
    gatherScripts(ReplicatedFirst, scripts.ReplicatedFirst)
    gatherScripts(ReplicatedStorage, scripts.ReplicatedStorage)
    if fn_getnilinstances then
        local okN, nils = pcall(fn_getnilinstances)
        if okN and type(nils) == "table" then
            for _, inst in ipairs(nils) do
                if typeof(inst) == "Instance" and (inst:IsA("LocalScript") or inst:IsA("ModuleScript")) then
                    table.insert(scripts.NilInstances, {
                        class = inst.ClassName,
                        path = "NIL." .. tostring(inst.Name),
                    })
                end
            end
        end
    end

    State.stats.scriptsFound = #scripts.PlayerScripts + #scripts.PlayerGui + #scripts.Backpack + #scripts.Character + #scripts.StarterPack + #scripts.Lighting + #scripts.ReplicatedFirst + #scripts.ReplicatedStorage + #scripts.NilInstances

    -- Anti-cheat connection audit via getconnections
    local acConnections = {}
    if fn_getconnections then
        local function auditSignal(label, signal)
            if not signal then return end
            local ok, conns = pcall(fn_getconnections, signal)
            if not ok or type(conns) ~= "table" then return end
            local infoList = {}
            for i, conn in ipairs(conns) do
                if i > 15 then break end
                local src = "?"
                if conn.Function and fn_getinfo then
                    local okI, info = pcall(fn_getinfo, conn.Function)
                    if okI and info then
                        src = string.format("%s:%s", tostring(info.short_src or "?"), tostring(info.name or "?"))
                    end
                end
                table.insert(infoList, {
                    enabled = conn.Enabled,
                    foreign = conn.ForeignState,
                    src = src,
                })
            end
            acConnections[label] = { count = #conns, sample = infoList }
        end

        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if hum then
            auditSignal("Humanoid.WalkSpeed", hum:GetPropertyChangedSignal("WalkSpeed"))
            auditSignal("Humanoid.JumpPower", hum:GetPropertyChangedSignal("JumpPower"))
            auditSignal("Humanoid.JumpHeight", hum:GetPropertyChangedSignal("JumpHeight"))
            auditSignal("Humanoid.HipHeight", hum:GetPropertyChangedSignal("HipHeight"))
            auditSignal("Humanoid.PlatformStand", hum:GetPropertyChangedSignal("PlatformStand"))
            auditSignal("Humanoid.StateChanged", hum.StateChanged)
        end
        auditSignal("Workspace.Gravity", workspace:GetPropertyChangedSignal("Gravity"))
        auditSignal("UserInputService.JumpRequest", UserInputService.JumpRequest)
        auditSignal("LocalPlayer.Idled", LocalPlayer.Idled)
        auditSignal("ScriptContext.Error", ScriptContext.Error)
        auditSignal("LogService.MessageOut", LogService.MessageOut)
        auditSignal("RunService.Heartbeat", RunService.Heartbeat)
        auditSignal("RunService.RenderStepped", RunService.RenderStepped)
    end

    -- Optional batched getgc scan for configs, weapons, stats, and AC keywords
    local gcFindings = { interestingTables = {}, keywordFunctions = {} }
    if deepGc and fn_getgc then
        local ok, objects = pcall(fn_getgc, true)
        if ok and type(objects) == "table" then
            for i, obj in ipairs(objects) do
                if i % 350 == 0 then task.wait() end
                inspectGcEntry(obj, type(obj), gcFindings)
            end
        end
        State.stats.gcHits = #gcFindings.interestingTables + #gcFindings.keywordFunctions
    end

    local result = {
        scripts = scripts,
        antiCheatAudit = acConnections,
        gcScan = gcFindings,
    }
    writeDumpFile("05_scripts_and_ac.json", jsonEncodeSafe(result))
    return result
end

-- 5. Remote Spy + Caller Identification + Rate Limiting
local function isNoisyName(name)
    local low = string.lower(tostring(name or ""))
    for _, pat in ipairs(DEFAULT_NOISY_PATTERNS) do
        if string.find(low, pat, 1, true) then return true end
    end
    return false
end

local function getCallerHint()
    if not fn_getinfo then return "unknown" end
    for level = 3, 7 do
        local ok, info = pcall(fn_getinfo, level)
        if not ok or not info then break end
        local src = tostring(info.short_src or "")
        if #src > 0 and not string.find(src, "AI_Probe", 1, true) then
            return string.format("%s:%s", src, tostring(info.name or "?"))
        end
    end
    return "unknown"
end

local function enqueueRemoteEvent(dir, remoteInst, method, caller, rawArgs, argCount)
    if State.unloaded or not State.spyEnabled then return end
    local path = safeFullName(remoteInst)
    if State.ignoredRemotes[path] then return end

    -- Per-second rate throttle so heartbeat/mouse remotes don't freeze file I/O
    local curSec = math.floor(os.clock())
    local rate = State.remoteRate[path]
    if not rate or rate.sec ~= curSec then
        rate = { sec = curSec, count = 0, dropped = 0 }
        State.remoteRate[path] = rate
    end
    rate.count += 1
    if State.autoThrottle and rate.count > (isNoisyName(remoteInst.Name) and 2 or 12) then
        rate.dropped += 1
        return
    end

    State.lastRemotePath = path
    local resolvedCaller = caller or getCallerHint()

    local cleanArgs = {}
    for i = 1, math.min(argCount or #rawArgs, 12) do
        cleanArgs[i] = sanitizeValue(rawArgs[i], 0, {})
    end

    local record = {
        t = formatClock(),
        dir = dir,
        class = remoteInst.ClassName,
        method = method,
        remote = path,
        caller = resolvedCaller,
        args = cleanArgs,
    }

    table.insert(State.remoteQueue, record)
    State.stats.remotesLogged += 1
    State.dirtyBrief = true

    local key = dir .. "|" .. path .. "|" .. method
    local sum = State.remoteSummary[key]
    if not sum then
        sum = {
            dir = dir,
            remote = path,
            class = remoteInst.ClassName,
            method = method,
            count = 0,
            callers = {},
            sampleArgs = cleanArgs,
            firstSeen = record.t,
            lastSeen = record.t,
        }
        State.remoteSummary[key] = sum
    end
    sum.count += 1
    sum.lastSeen = record.t
    if resolvedCaller and resolvedCaller ~= "unknown" and #sum.callers < 5 then
        local exists = false
        for _, c in ipairs(sum.callers) do
            if c == resolvedCaller then exists = true break end
        end
        if not exists then table.insert(sum.callers, resolvedCaller) end
    end
end

local hookedIncoming = setmetatable({}, { __mode = "k" })

local function hookIncomingRemote(remote)
    if not State.logIncoming or hookedIncoming[remote] then return end
    local cls = safeCall(function() return remote.ClassName end)
    if cls == "RemoteEvent" or cls == "UnreliableRemoteEvent" then
        hookedIncoming[remote] = true
        trackConn(remote.OnClientEvent:Connect(function(...)
            if not State.spyEnabled or State.unloaded then return end
            local packed = table.pack(...)
            pcall(enqueueRemoteEvent, "S->C", remote, "OnClientEvent", "Server", packed, packed.n)
        end))
    end
end

local function isAcReportCall(remoteInst, rawArgs, argCount)
    local rLow = string.lower(tostring(remoteInst.Name or ""))
    if string.find(rLow, "anticheat", 1, true) or string.find(rLow, "cheat", 1, true) or string.find(rLow, "detect", 1, true) then
        return true
    end
    for i = 1, math.min(argCount or 0, 4) do
        local v = rawArgs[i]
        if type(v) == "string" then
            local low = string.lower(v)
            if string.find(low, "namecallinstance", 1, true)
                or string.find(low, "indexinstance", 1, true)
                or string.find(low, "detector detected", 1, true)
                or string.find(low, "anticheat", 1, true) then
                return true
            end
        end
    end
    return false
end

local function installIncomingHooksOnly()
    local containers = { ReplicatedStorage, ReplicatedFirst, workspace, LocalPlayer, Lighting, StarterPack }
    for _, root in ipairs(containers) do
        local idx = 0
        for _, inst in ipairs(root:GetDescendants()) do
            idx += 1
            if idx % 500 == 0 then task.wait() end
            hookIncomingRemote(inst)
        end
        trackConn(root.DescendantAdded:Connect(hookIncomingRemote))
    end
end

local function installSafeNamecall()
    if State.unhookNamecall then return true end
    if not fn_getnamecallmethod then
        State.hookStatus = "no_getnamecallmethod"
        return false
    end

    local original, mt = nil, nil
    if fn_getrawmetatable then
        local ok, m = pcall(fn_getrawmetatable, game)
        if ok and type(m) == "table" then
            local okn, nc = pcall(function() return m.__namecall end)
            if okn and typeof(nc) == "function" then
                mt, original = m, nc
            end
        end
    end

    if not original and fn_hookmetamethod then
        local okh, old = pcall(fn_hookmetamethod, game, "__namecall", function() end)
        if not okh or typeof(old) ~= "function" then
            if old ~= nil then pcall(fn_hookmetamethod, game, "__namecall", old) end
            State.hookStatus = "hookmetamethod_old_" .. typeof(old)
            return false
        end
        pcall(fn_hookmetamethod, game, "__namecall", old)
        if fn_getrawmetatable then
            local ok2, m = pcall(fn_getrawmetatable, game)
            if ok2 and type(m) == "table" then mt = m end
        end
        if not mt then
            State.hookStatus = "mt_not_writable"
            return false
        end
        original = old
    end

    if not mt or typeof(original) ~= "function" then
        State.hookStatus = "no_rawmt"
        return false
    end

    if fn_isreadonly and fn_setreadonly then
        pcall(function()
            if fn_isreadonly(mt) then fn_setreadonly(mt, false) end
        end)
    end

    local busy = false
    local hooked = fn_newcclosure(function(self, ...)
        if busy then return original(self, ...) end
        local method = fn_getnamecallmethod()
        if not State.unloaded and not fn_checkcaller() then
            if State.acBypassActive and method == "Kick" and self == LocalPlayer then
                State.acBypassInfo.blocked += 1
                busy = true
                pcall(logInteraction, "BLOCKED_KICK", { args = table.pack(...) })
                busy = false
                return
            end
            if typeof(self) == "Instance" then
                local cls = self.ClassName
                if cls == "RemoteEvent" or cls == "RemoteFunction" or cls == "UnreliableRemoteEvent" then
                    if method == "FireServer" or method == "InvokeServer" then
                        local packed = table.pack(...)
                        if State.acBypassActive and isAcReportCall(self, packed, packed.n) then
                            State.acBypassInfo.blocked += 1
                            busy = true
                            pcall(enqueueRemoteEvent, "BLOCKED_AC", self, method, nil, packed, packed.n)
                            busy = false
                            return
                        end
                        if State.spyEnabled and State.spyMode == "FULL_NC" then
                            busy = true
                            pcall(enqueueRemoteEvent, "C->S", self, method, nil, packed, packed.n)
                            busy = false
                        end
                    end
                end
            end
        end
        return original(self, ...)
    end)

    local okw = pcall(function() mt.__namecall = hooked end)
    if not okw then
        State.hookStatus = "write_failed"
        return false
    end

    local okv, v = pcall(function() return game:GetService("Players") ~= nil end)
    if not okv or not v then
        pcall(function() mt.__namecall = original end)
        State.hookStatus = "verify_failed"
        return false
    end

    State.hookStatus = "rawmt_ok"
    State.remoteHooksActive = true
    State.unhookNamecall = function()
        pcall(function() mt.__namecall = original end)
        if fn_setreadonly then pcall(function() fn_setreadonly(mt, true) end) end
    end
    return true
end

local function installHookFnSpy()
    if State.hookFnInstalled then return true end
    if not fn_hookfunction then
        State.hookStatus = "no_hookfunction"
        return false
    end
    local re = Instance.new("RemoteEvent")
    local reFireFn = re.FireServer
    local ok1, oldFire = pcall(fn_hookfunction, reFireFn, fn_newcclosure(function(self, ...)
        if State.spyEnabled and State.spyMode == "HOOKFN" and not State.unloaded and not fn_checkcaller() and typeof(self) == "Instance" and (self:IsA("RemoteEvent") or self:IsA("UnreliableRemoteEvent")) then
            local packed = table.pack(...)
            if State.acBypassActive and isAcReportCall(self, packed, packed.n) then
                State.acBypassInfo.blocked += 1
                pcall(enqueueRemoteEvent, "BLOCKED_AC", self, "FireServer", nil, packed, packed.n)
                return
            end
            pcall(enqueueRemoteEvent, "C->S", self, "FireServer", nil, packed, packed.n)
        end
        return State.oldFireServer(self, ...)
    end))
    re:Destroy()
    if ok1 and typeof(oldFire) == "function" then
        State.oldFireServer = oldFire
        State.hookFnInstalled = true
        State.remoteHooksActive = true
        State.hookStatus = "hookfn_ok"
    end

    -- Also hook UnreliableRemoteEvent.FireServer if Roblox exposes a separate C method closure (FPS/Vehicles/Physics)
    pcall(function()
        local ure = Instance.new("UnreliableRemoteEvent")
        local ureFireFn = ure.FireServer
        if ureFireFn and ureFireFn ~= reFireFn and not State.oldUnreliableFireServer then
            local okU, oldU = pcall(fn_hookfunction, ureFireFn, fn_newcclosure(function(self, ...)
                if State.spyEnabled and State.spyMode == "HOOKFN" and not State.unloaded and not fn_checkcaller() and typeof(self) == "Instance" and self:IsA("UnreliableRemoteEvent") then
                    local packed = table.pack(...)
                    if State.acBypassActive and isAcReportCall(self, packed, packed.n) then
                        State.acBypassInfo.blocked += 1
                        pcall(enqueueRemoteEvent, "BLOCKED_AC", self, "FireServer", nil, packed, packed.n)
                        return
                    end
                    pcall(enqueueRemoteEvent, "C->S", self, "FireServer", nil, packed, packed.n)
                end
                return State.oldUnreliableFireServer(self, ...)
            end))
            if okU and typeof(oldU) == "function" then
                State.oldUnreliableFireServer = oldU
                State.hookFnInstalled = true
                State.remoteHooksActive = true
            end
        end
        ure:Destroy()
    end)

    local rf = Instance.new("RemoteFunction")
    local ok2, oldInv = pcall(fn_hookfunction, rf.InvokeServer, fn_newcclosure(function(self, ...)
        if State.spyEnabled and State.spyMode == "HOOKFN" and not State.unloaded and not fn_checkcaller() and typeof(self) == "Instance" and self:IsA("RemoteFunction") then
            local packed = table.pack(...)
            if State.acBypassActive and isAcReportCall(self, packed, packed.n) then
                State.acBypassInfo.blocked += 1
                pcall(enqueueRemoteEvent, "BLOCKED_AC", self, "InvokeServer", nil, packed, packed.n)
                return nil
            end
            pcall(enqueueRemoteEvent, "C->S", self, "InvokeServer", nil, packed, packed.n)
        end
        return State.oldInvokeServer(self, ...)
    end))
    rf:Destroy()
    if ok2 and typeof(oldInv) == "function" then
        State.oldInvokeServer = oldInv
        State.hookFnInstalled = true
        State.remoteHooksActive = true
    end
    return State.hookFnInstalled
end

local function runAcBypass(statusCb, acDataOut)
    local patchedFuncs, disabledConns = 0, 0
    local acSources = {}
    local neutralized = {}

    local strongTerms = {
        "namecallinstance", "indexinstance", "newindexinstance",
        "detector detected", "anti kick found", "tamper protection",
        "acli-", "getundetectedcontent", "loading error [environment",
        "hookmetamethod", "getrawmetatable"
    }

    local mySrc = fn_getinfo and safeCall(function() return fn_getinfo(function() end).short_src end) or nil

    local function isProtectedGameOrSelf(fn)
        if safeCall(getfenv, fn) == MY_ENV then return true end
        if fn_getinfo then
            local okI, info = pcall(fn_getinfo, fn)
            if okI and info and info.short_src then
                local s = tostring(info.short_src)
                if mySrc and s == mySrc then return true end
                -- Never neutralize core Roblox or game gameplay/camera/UI modules
                if string.find(s, "CoreGui", 1, true)
                    or string.find(s, "CorePackages", 1, true)
                    or string.find(s, "RobloxGui", 1, true)
                    or string.sub(s, 1, 8) == "Players."
                    or string.sub(s, 1, 18) == "ReplicatedStorage."
                    or string.sub(s, 1, 16) == "ReplicatedFirst."
                    or string.sub(s, 1, 10) == "Workspace." then
                    return true
                end
            end
        end
        return false
    end

    local function isAdonisSource(s)
        if type(s) ~= "string" then return false end
        return (s == ".Client.Core.Anti")
            or string.find(s, "Anti_Cheat", 1, true) ~= nil
    end

    local function isAcFunction(fn)
        if type(fn) ~= "function" then return false end
        if fn_iscclosure and safeCall(fn_iscclosure, fn) then return false end
        if isProtectedGameOrSelf(fn) then return false end
        local src = ""
        if fn_getinfo then
            local okI, info = pcall(fn_getinfo, fn)
            if okI and info and info.short_src then
                src = tostring(info.short_src)
            end
        end
        local inAnti = isAdonisSource(src)
        if not fn_getconstants then return false end
        local okC, consts = pcall(fn_getconstants, fn)
        if not okC or type(consts) ~= "table" then return false end
        for _, c in pairs(consts) do
            if type(c) == "string" and #c < 80 then
                local low = string.lower(c)
                if inAnti and (string.find(low, "detected", 1, true) or string.find(low, "tamper protection", 1, true) or string.find(low, "anti kick", 1, true) or string.find(low, "exploiting", 1, true)) then
                    return true
                end
                for _, s in ipairs(strongTerms) do
                    if string.find(low, s, 1, true) then
                        return true
                    end
                end
            end
        end
        return false
    end

    if fn_getgc then
        if statusCb then statusCb("AC Bypass: scanning GC...") end
        local ok, objects = pcall(fn_getgc, true)
        if ok and type(objects) == "table" then
            local detectorTableKeys = {
                "namecallInstance", "indexInstance", "newindexInstance",
                "rawmetamethod", "Detected", "RLocked"
            }
            local function neutralizeFn(fn, returnVal, label)
                if type(fn) ~= "function" or isProtectedGameOrSelf(fn) then return end
                if fn_iscclosure and safeCall(fn_iscclosure, fn) then return end
                local src = label or "?"
                if fn_getinfo then
                    local okI, info = pcall(fn_getinfo, fn)
                    if okI and info and info.short_src then
                        src = tostring(info.short_src)
                        acSources[src] = true
                    end
                end
                table.insert(neutralized, src)
                if fn_hookfunction then
                    local okH = pcall(fn_hookfunction, fn, fn_newcclosure(function() return returnVal end))
                    if okH then patchedFuncs += 1 end
                end
            end

            local gcFindings = acDataOut and { interestingTables = {}, keywordFunctions = {} } or nil
            for i, obj in ipairs(objects) do
                if i % 220 == 0 then task.wait() end
                local ot = type(obj)
                if gcFindings then
                    inspectGcEntry(obj, ot, gcFindings)
                end
                if ot == "function" and isAcFunction(obj) then
                    neutralizeFn(obj, false)
                elseif ot == "table" then
                    local keyHits = 0
                    for _, dk in ipairs(detectorTableKeys) do
                        if rawget(obj, dk) ~= nil then keyHits += 1 end
                    end
                    if rawget(obj, "namecallInstance") ~= nil or keyHits >= 2 then
                        for k, v in pairs(obj) do
                            if type(v) == "function" then
                                neutralizeFn(v, false, "Table." .. tostring(k))
                                pcall(rawset, obj, k, function() return false end)
                            end
                        end
                    elseif type(rawget(obj, "Detected")) == "function" and type(rawget(obj, "AddDetector")) == "function" then
                        neutralizeFn(rawget(obj, "Detected"), true, "Anti.Detected")
                    end
                end
            end
            if acDataOut and gcFindings then
                acDataOut.gcScan = gcFindings
                State.stats.gcHits = #gcFindings.interestingTables + #gcFindings.keywordFunctions
                writeDumpFile("05_scripts_and_ac.json", jsonEncodeSafe(acDataOut))
            end
        end
    end

    if fn_getconnections then
        local signals = {
            RunService.Heartbeat,
            RunService.RenderStepped,
            RunService.Stepped,
            ScriptContext.Error,
            LogService.MessageOut,
        }
        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if hum then
            table.insert(signals, hum:GetPropertyChangedSignal("WalkSpeed"))
            table.insert(signals, hum:GetPropertyChangedSignal("JumpPower"))
            table.insert(signals, hum:GetPropertyChangedSignal("HipHeight"))
        end
        for _, sig in ipairs(signals) do
            local ok, conns = pcall(fn_getconnections, sig)
            if ok and type(conns) == "table" then
                for _, conn in ipairs(conns) do
                    local fn = conn.Function
                    if fn and safeCall(getfenv, fn) ~= MY_ENV then
                        local hit = isAcFunction(fn)
                        if not hit and fn_getinfo then
                            local okI, info = pcall(fn_getinfo, fn)
                            if okI and info and info.short_src and acSources[tostring(info.short_src)] then
                                hit = true
                            end
                        end
                        if hit then
                            local okD = pcall(function() conn:Disable() end)
                            if okD then disabledConns += 1 end
                        end
                    end
                end
            end
        end
    end

    if fn_hookfunction and not State.kickHooked then
        local okK, oldK = pcall(fn_hookfunction, LocalPlayer.Kick, fn_newcclosure(function(self, ...)
            if State.acBypassActive and not fn_checkcaller() and self == LocalPlayer then
                State.acBypassInfo.blocked += 1
                pcall(logInteraction, "BLOCKED_KICK_FN", { args = table.pack(...) })
                return
            end
            return State.oldKick(self, ...)
        end))
        if okK and typeof(oldK) == "function" then
            State.oldKick = oldK
            State.kickHooked = true
        end
    end

    State.acBypassActive = true
    State.acBypassInfo.funcs += patchedFuncs
    State.acBypassInfo.conns += disabledConns
    writeDumpFile("05b_ac_bypass_log.json", jsonEncodeSafe({
        patchedFuncs = patchedFuncs,
        disabledConns = disabledConns,
        kickHooked = State.kickHooked,
        sources = neutralized,
    }))
    if statusCb then
        statusCb(string.format("AC Bypass: %d fn, %d conn", patchedFuncs, disabledConns))
    end
end

-- 6. Gameplay Interaction Logger (Prompts, Clicks, Tools, Backpack, Animations, UI, Player Data)
local function watchClickDetector(cd)
    if hookedClicks[cd] then return end
    hookedClicks[cd] = true
    trackConn(cd.MouseClick:Connect(function(player)
        if player == LocalPlayer then
            logInteraction("ClickDetector", { path = safeFullName(cd) })
        end
    end))
end

local function watchScreenGui(sg)
    if hookedGuis[sg] then return end
    hookedGuis[sg] = true
    trackConn(sg:GetPropertyChangedSignal("Enabled"):Connect(function()
        logInteraction("GuiToggled", { name = sg.Name, enabled = sg.Enabled })
    end))
end

local function installInteractionWatchers()
    trackConn(ProximityPromptService.PromptTriggered:Connect(function(prompt, player)
        if player == LocalPlayer then
            logInteraction("PromptTriggered", { path = safeFullName(prompt), action = prompt.ActionText, object = prompt.ObjectText })
        end
    end))

    local cdIdx = 0
    for _, inst in ipairs(workspace:GetDescendants()) do
        cdIdx += 1
        if cdIdx % 500 == 0 then task.wait() end
        if inst:IsA("ClickDetector") then
            watchClickDetector(inst)
        end
    end
    trackConn(workspace.DescendantAdded:Connect(function(inst)
        if State.unloaded then return end
        if inst:IsA("ClickDetector") then
            watchClickDetector(inst)
            if os.clock() - State.lastEntityScan >= 45 then State.dirtyEntities = true end
        elseif (inst:IsA("Humanoid") or inst:IsA("ProximityPrompt")) and (os.clock() - State.lastEntityScan >= 45) then
            State.dirtyEntities = true
        end
    end))

    local function bindCharacter(char)
        if not char then return end
        local function bindTool(t)
            if hookedTools[t] then return end
            hookedTools[t] = true
            trackConn(t.Activated:Connect(function()
                logInteraction("ToolActivated", { name = t.Name })
            end))
        end
        for _, c in ipairs(char:GetChildren()) do
            if c:IsA("Tool") then bindTool(c) end
        end
        trackConn(char.ChildAdded:Connect(function(child)
            if child:IsA("Tool") then
                logInteraction("ToolEquipped", { name = child.Name, attrs = child:GetAttributes() })
                bindTool(child)
            elseif not child:IsA("BasePart") and not child:IsA("Accessory") and not child:IsA("CharacterAppearance") then
                logInteraction("CharacterChildAdded", { name = child.Name, class = child.ClassName })
            end
        end))
        trackConn(char.AttributeChanged:Connect(function(attr)
            logInteraction("CharacterAttrChanged", { attr = attr, value = char:GetAttribute(attr) })
        end))

        local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 5)
        if hum then
            local animTarget = hum:FindFirstChildOfClass("Animator") or hum
            trackConn(animTarget.AnimationPlayed:Connect(function(track)
                local anim = track and track.Animation
                if anim then
                    logInteraction("AnimationPlayed", { id = anim.AnimationId, name = anim.Name })
                end
            end))
            trackConn(hum:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
                logInteraction("WalkSpeedChanged", { value = hum.WalkSpeed })
            end))
        end
    end

    if LocalPlayer.Character then bindCharacter(LocalPlayer.Character) end
    trackConn(LocalPlayer.CharacterAdded:Connect(function(char)
        logInteraction("CharacterAdded", { path = safeFullName(char) })
        task.wait(0.5)
        bindCharacter(char)
    end))

    trackConn(LocalPlayer.AttributeChanged:Connect(function(attr)
        logInteraction("PlayerAttrChanged", { attr = attr, value = LocalPlayer:GetAttribute(attr) })
    end))

    local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pgui then
        for _, child in ipairs(pgui:GetChildren()) do
            if child:IsA("ScreenGui") and child.Name ~= "AI_GameProbe_UI" then watchScreenGui(child) end
        end
        trackConn(pgui.ChildAdded:Connect(function(child)
            if child:IsA("ScreenGui") and child.Name ~= "AI_GameProbe_UI" then
                logInteraction("GuiAdded", { name = child.Name, enabled = child.Enabled })
                watchScreenGui(child)
            end
        end))
    end

    -- Watch Backpack additions (buying weapons, pets, tools, items in any genre)
    local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
    if bp then
        trackConn(bp.ChildAdded:Connect(function(child)
            if child:IsA("Tool") then
                logInteraction("ToolAddedToBackpack", { name = child.Name, attrs = child:GetAttributes() })
            end
        end))
    end

    -- Watch ValueBase stats across leaderstats AND Data/PlayerData/Stats folders (including delayed folders)
    local watchedValues = setmetatable({}, { __mode = "k" })
    local lastValueLogAt = setmetatable({}, { __mode = "k" })
    local watchedValueCount = 0

    local function bindValueFolder(folder)
        if not folder or not (folder:IsA("Folder") or folder:IsA("Configuration") or folder.Name == "leaderstats") then return end
        local function attachVal(v)
            if watchedValueCount >= 80 or watchedValues[v] or not v:IsA("ValueBase") then return end
            watchedValues[v] = true
            watchedValueCount += 1
            local low = string.lower(v.Name)
            local isTimer = string.find(low, "playtime", 1, true) or string.find(low, "elapsed", 1, true) or string.find(low, "timer", 1, true)
            trackConn(v.Changed:Connect(function(newVal)
                local nowT = os.clock()
                local minGap = isTimer and 15.0 or 0.25
                if lastValueLogAt[v] and (nowT - lastValueLogAt[v] < minGap) then return end
                lastValueLogAt[v] = nowT
                logInteraction("StatChanged", { folder = folder.Name, stat = v.Name, value = newVal })
            end))
        end
        for _, v in ipairs(folder:GetChildren()) do
            attachVal(v)
        end
        trackConn(folder.ChildAdded:Connect(attachVal))
    end

    for _, c in ipairs(LocalPlayer:GetChildren()) do
        bindValueFolder(c)
    end
    trackConn(LocalPlayer.ChildAdded:Connect(function(c)
        if c:IsA("Backpack") then
            trackConn(c.ChildAdded:Connect(function(child)
                if child:IsA("Tool") then
                    logInteraction("ToolAddedToBackpack", { name = child.Name, attrs = child:GetAttributes() })
                end
            end))
        else
            bindValueFolder(c)
        end
    end))
end

-- 7. Marker & Master Brief Export
local function addBookmark(tagName)
    local t = formatClock()
    local markRemote = { t = t, dir = "MARK", remote = tagName, method = "BOOKMARK", args = {} }
    table.insert(State.remoteQueue, markRemote)
    logInteraction("BOOKMARK", { tag = tagName })
end

local function generateAIBrief(envReport, entityData, acData)
    local lines = {}
    table.insert(lines, "# Roblox Game Data Brief (AI Probe)")
    table.insert(lines, string.format("- **Game**: `%s` | PlaceId: `%d` | GameId: `%d` | Version: `%d`",
        placeName, game.PlaceId, game.GameId, game.PlaceVersion))
    table.insert(lines, string.format("- **Executor**: `%s %s` | HookActive: `%s` | OutputDir: `%s`",
        envReport.executor.name, envReport.executor.version, tostring(State.remoteHooksActive), State.dumpDir))
    table.insert(lines, "")

    -- Capabilities summary
    local caps = {}
    for k, v in pairs(envReport.executor.capabilities) do
        if v then table.insert(caps, k) end
    end
    table.sort(caps)
    table.insert(lines, "## Executor Supported APIs")
    table.insert(lines, "`" .. table.concat(caps, "`, `") .. "`")
    table.insert(lines, "")

    -- LocalPlayer, Tools & Multi-Genre Clues
    table.insert(lines, "## LocalPlayer, Tools & Genre Clues")
    if entityData.genreHints and #entityData.genreHints > 0 then
        table.insert(lines, "- Detected Clues: `" .. table.concat(entityData.genreHints, " | ") .. "`")
    end
    if entityData.character and entityData.character.humanoid then
        local h = entityData.character.humanoid
        table.insert(lines, string.format("- Rig: `%s` | WalkSpeed: `%.1f` | JumpPower: `%.1f` | Health: `%.1f/%.1f`",
            h.RigType, h.WalkSpeed, h.JumpPower, h.Health, h.MaxHealth))
    end
    if #entityData.tools > 0 then
        local tNames = {}
        for _, t in ipairs(entityData.tools) do table.insert(tNames, t.name .. "(" .. t.location .. ")") end
        table.insert(lines, "- Tools: `" .. table.concat(tNames, "`, `") .. "`")
    end
    if entityData.uiScreens and #entityData.uiScreens > 0 then
        local uNames = {}
        for i, u in ipairs(entityData.uiScreens) do
            if i > 20 then break end
            table.insert(uNames, u.name .. (u.enabled and "[ON]" or ""))
        end
        table.insert(lines, "- PlayerGui Screens: `" .. table.concat(uNames, "`, `") .. "`")
    end
    if next(entityData.playerValues) ~= nil then
        table.insert(lines, "- Player Values: `" .. jsonEncodeSafe(entityData.playerValues) .. "`")
    end
    table.insert(lines, "")

    -- Grouped Entities & World Interactables
    table.insert(lines, "## Discovered World Objects (All Genres)")
    local shownEnt = 0
    for key, info in pairs(entityData.npcOrMobTemplates) do
        shownEnt += 1
        if shownEnt > 25 then break end
        table.insert(lines, string.format("- [NPC/Mob] `%s` (x%d) | HP: `%.0f/%.0f` | Sample: `%s`",
            key, info.count, info.health, info.maxHealth, info.samplePath))
    end
    local shownInt = 0
    for key, info in pairs(entityData.specialAttrModels or {}) do
        shownInt += 1
        if shownInt > 15 then break end
        table.insert(lines, string.format("- [AttrObj] `%s` (x%d) | Sample: `%s` | Attrs: `%s`",
            key, info.count, info.samplePath, jsonEncodeSafe(info.attributes)))
    end
    for key, info in pairs(entityData.touchInterests or {}) do
        shownInt += 1
        if shownInt > 30 then break end
        table.insert(lines, string.format("- [Touch] `%s` (x%d) | Sample: `%s`", key, info.count, info.samplePath))
    end
    for key, info in pairs(entityData.proximityPrompts or {}) do
        shownInt += 1
        if shownInt > 40 then break end
        table.insert(lines, string.format("- [Prompt] `%s` (x%d) | Hold: `%.1f` | Sample: `%s`", key, info.count, info.hold, info.samplePath))
    end
    for key, info in pairs(entityData.vehicleSeats or {}) do
        shownInt += 1
        if shownInt > 50 then break end
        table.insert(lines, string.format("- [Vehicle] `%s` (x%d) | MaxSpd: `%.0f` | Sample: `%s`", key, info.count, info.maxSpeed, info.samplePath))
    end
    local totals = entityData.interactableTotals or { prompts = 0, clicks = 0, touchables = 0, vehicles = 0 }
    if State.replicatedMobSamples and #State.replicatedMobSamples > 0 then
        for i, rm in ipairs(State.replicatedMobSamples) do
            if i > 15 then break end
            table.insert(lines, string.format("- [RepMob] `%s` (MaxHP: `%.0f`) | `%s`", rm.name, rm.hp or 0, rm.path))
        end
    end
    table.insert(lines, string.format("- Totals -> Prompts: `%d` | ClickDetectors: `%d` | TouchPads: `%d` | Vehicles: `%d` | RepMobs: `%d`",
        totals.prompts, totals.clicks, totals.touchables, totals.vehicles, State.replicatedMobSamples and #State.replicatedMobSamples or 0))
    table.insert(lines, "")

    -- Top Remotes Summary
    table.insert(lines, "## Captured Remotes Summary")
    local sortedRemotes = {}
    for _, v in pairs(State.remoteSummary) do
        table.insert(sortedRemotes, v)
    end
    table.sort(sortedRemotes, function(a, b) return a.count > b.count end)
    for i, r in ipairs(sortedRemotes) do
        if i > 45 then
            table.insert(lines, string.format("- ... (+%d more remotes in `02_remotes_summary.json`)", #sortedRemotes - 45))
            break
        end
        table.insert(lines, string.format("- **[%s]** `%s:%s` (x%d) | Callers: `%s` | SampleArgs: `%s`",
            r.dir, r.remote, r.method, r.count,
            table.concat(r.callers, ", "),
            jsonEncodeSafe(r.sampleArgs)))
    end
    table.insert(lines, "")

    -- Anti-Cheat audit
    table.insert(lines, "## Scripts & Anti-Cheat Signals")
    table.insert(lines, string.format("- Scripts: PlayerScripts=`%d`, PlayerGui=`%d`, Backpack=`%d`, Char=`%d`, StarterPack=`%d`, Lighting=`%d`, ReplicatedFirst=`%d`, ReplicatedStorage=`%d`",
        #acData.scripts.PlayerScripts, #acData.scripts.PlayerGui, #(acData.scripts.Backpack or {}), #(acData.scripts.Character or {}), #(acData.scripts.StarterPack or {}), #(acData.scripts.Lighting or {}), #acData.scripts.ReplicatedFirst, #acData.scripts.ReplicatedStorage))
    if State.discoveredRemotes and #State.discoveredRemotes > 0 then
        table.insert(lines, string.format("- Discovered Remotes Inventory: `%d` (full list in `01_services_tree.txt`)", #State.discoveredRemotes))
    end
    for sig, info in pairs(acData.antiCheatAudit) do
        table.insert(lines, string.format("- Signal `%s`: `%d` connections | `%s`",
            sig, info.count, jsonEncodeSafe(info.sample)))
    end
    if #acData.gcScan.interestingTables > 0 or #acData.gcScan.keywordFunctions > 0 then
        table.insert(lines, string.format("- GC Scan: `%d` config tables, `%d` AC-keyword functions (see `05_scripts_and_ac.json`)",
            #acData.gcScan.interestingTables, #acData.gcScan.keywordFunctions))
    end
    table.insert(lines, "")

    if #State.staticLogicLines > 0 then
        table.insert(lines, "## Extracted Game Logic (from Decompiled Scripts)")
        for i, line in ipairs(State.staticLogicLines) do
            if i > 60 then
                table.insert(lines, string.format("- ... (+%d more lines in `06_static_logic.txt`)", #State.staticLogicLines - 60))
                break
            end
            table.insert(lines, line)
        end
        table.insert(lines, "")
    end

    if #State.recentInteractions > 0 then
        table.insert(lines, "## Recent Real-Time Interactions & Animations")
        for _, ev in ipairs(State.recentInteractions) do
            table.insert(lines, string.format("- `[%s]` **%s**: `%s`", ev.t, ev.kind, jsonEncodeSafe(ev.detail)))
        end
        table.insert(lines, "")
    end

    local brief = table.concat(lines, "\n")
    State.lastBriefText = brief
    writeDumpFile("99_AI_BRIEF.md", brief)
    writeDumpFile("02_remotes_summary.json", jsonEncodeSafe(sortedRemotes))
    return brief
end

-- Flush loop for JSONL logs
local function flushQueues()
    if #State.remoteQueue > 0 then
        local batch = {}
        for _, item in ipairs(State.remoteQueue) do
            table.insert(batch, jsonEncodeSafe(item))
        end
        State.remoteQueue = {}
        appendDumpFile("02_remotes_log.jsonl", table.concat(batch, "\n") .. "\n")
    end
    if #State.interactionQueue > 0 then
        local batch = {}
        for _, item in ipairs(State.interactionQueue) do
            table.insert(batch, jsonEncodeSafe(item))
        end
        State.interactionQueue = {}
        appendDumpFile("04_interactions_log.jsonl", table.concat(batch, "\n") .. "\n")
    end
end

-- Auto Decompiler + Universal Static Game Logic Extractor
local LOGIC_KEYWORDS = {
    "FireServer", "InvokeServer", "OnClientEvent", "OnClientInvoke",
    "UnreliableRemoteEvent", ":Fire(", ":Kick", "namecallInstance", "indexInstance",
    "WalkSpeed", "JumpPower", "JumpHeight", "HipHeight",
    "Raycast", "OverlapParams", "GetPartsInPart", "UserInputService",
    "ProximityPrompt", "ClickDetector", "Touched", "Equipped", "Activated",
    "MarketplaceService", "TeleportService", "SetAttribute", "GetAttribute",
    "Damage", "Cooldown", "Hitbox", "Recoil", "Spread", "Ammo",
    "Multiplier", "Hatch", "Rebirth", "Tycoon"
}

local function extractStaticLogic(scriptPath, src)
    local hits = 0
    for line in string.gmatch(src, "[^\r\n]+") do
        if #line <= 220 then
            for _, kw in ipairs(LOGIC_KEYWORDS) do
                if string.find(line, kw, 1, true) then
                    local trimmed = line:match("^%s*(.-)%s*$")
                    table.insert(State.staticLogicLines, string.format("- `[%s]` `%s`", scriptPath, trimmed))
                    hits += 1
                    break
                end
            end
            if hits >= 20 or #State.staticLogicLines >= 1200 then break end
        end
    end
end

local CORE_SCRIPT_SKIP = {
    PlayerModule = true, CameraModule = true, ControlModule = true, Animate = true,
    RbxCharacterSounds = true, BubbleChat = true, ChatScript = true, EmotesMenu = true,
    ChatMain = true, PlayerScriptsLoader = true, AtomicBinding = true, TouchThumbstick = true,
    DynamicThumbstick = true, TouchJump = true, Keyboard = true, MouseLockController = true,
    BaseCamera = true, ClassicCamera = true, Poppercam = true, Invisicam = true,
}

local LIB_UTILITY_SKIP = {
    Promise = true, Janitor = true, Trove = true, Maid = true, Signal = true,
    GoodSignal = true, FastSignal = true, Spring = true, Base64 = true,
    Roact = true, React = true, Fusion = true, Sift = true, TableUtil = true,
}

-- Universal multi-genre script name patterns (case-insensitive)
local PRIORITY_SCRIPT_PATTERNS = {
    "client", "controller", "manager", "handler", "network", "remote", "bridge", "packet", "service",
    "config", "data", "setting", "stat", "state", "anti", "detect", "security", "guide", "puzzle",
    "combat", "attack", "weapon", "gun", "shoot", "bullet", "recoil", "ammo", "reload",
    "skill", "ability", "spell", "parry", "dash", "dodge", "hitbox", "cooldown", "movement", "boss", "enemy", "mob",
    "farm", "shop", "store", "sale", "price", "stock", "buy", "sell", "upgrade", "rebirth", "prestige", "quest",
    "egg", "hatch", "pet", "roll", "gacha", "spin", "crate", "drop", "loot", "craft", "fruit", "dealer",
    "tycoon", "dropper", "collector", "conveyor", "plot", "base", "tower", "wave",
    "obby", "stage", "checkpoint", "door", "key", "monster",
    "vehicle", "car", "chassis", "drive", "fly", "fishing", "cast", "reel", "dig", "mine",
    "dialog", "npc", "interact", "prompt", "inventory", "equip", "trade", "input", "tool"
}

local JUNK_PATH_PATTERNS = {
    "localizationdata", "localization.", ".locales.", ".translations.",
    "spritesheet", ".packages.", "._index.", ".react.", ".roact.", ".fusion.",
    ".cmdr.", ".stories.", ".storybook", "playermodule.", "chatscript.", "bubblechat.",
    "cameramodule.", "controlmodule.",
    "housefx", "christmaslocal", "halloweenlocal", "easterlocal", "cutscene", ".puppet",
    "ambientmusic", "battlemusic", "footsteps", "camerashake", "boxanimation", "animateentrance"
}

local function isJunkScriptPath(fullPath, name)
    local lowName = string.lower(tostring(name or ""))
    if lowName:sub(-4) == ".png" or lowName:sub(-6) == ".story" or lowName:sub(-5) == ".spec" or lowName == "types" then
        return true
    end
    local lowPath = string.lower(tostring(fullPath or ""))
    for _, pat in ipairs(JUNK_PATH_PATTERNS) do
        if string.find(lowPath, pat, 1, true) then
            return true
        end
    end
    return false
end

local function isPriorityScriptName(name, fullPath)
    if LIB_UTILITY_SKIP[name] then return false end
    local lowName = string.lower(tostring(name or ""))
    local lowPath = string.lower(tostring(fullPath or name or ""))
    for _, pat in ipairs(PRIORITY_SCRIPT_PATTERNS) do
        if string.find(lowName, pat, 1, true) or string.find(lowPath, pat, 1, true) then
            return true
        end
    end
    return false
end

local function getFolderGroupKey(fullPath)
    local segs = {}
    for s in string.gmatch(tostring(fullPath or ""), "[^%.]+") do
        table.insert(segs, s)
        if #segs >= 4 then break end
    end
    if segs[1] == "Players" and #segs >= 4 then
        return segs[3] .. "." .. segs[4]
    elseif segs[1] == "Workspace" and #segs >= 3 then
        return segs[1] .. "." .. segs[2]
    elseif #segs >= 2 then
        return segs[1] .. "." .. segs[2]
    end
    return tostring(segs[1] or "Other")
end

local function dumpClientScripts(statusCb, isAuto, filterRaw, activeCb)
    if not fn_decompile then
        if statusCb then statusCb("No decompile() on this executor") end
        return
    end
    if not isAuto and State.dumpActive then
        State.dumpStop = true
        return
    end

    -- Optional comma-separated keyword filter from HUD textbox (e.g. "Shop,SaleService,Net")
    local filterTerms = {}
    if type(filterRaw) == "string" then
        local trimmed = filterRaw:match("^%s*(.-)%s*$")
        if #trimmed > 0 then
            for part in string.gmatch(trimmed, "[^,]+") do
                local t = string.lower((part:match("^%s*(.-)%s*$") or ""))
                if #t > 0 then table.insert(filterTerms, t) end
            end
        end
    end

    if not isAuto then
        State.dumpActive = true
        State.dumpStop = false
        if activeCb then pcall(activeCb, true) end
    end

    local startClock = os.clock()
    local durationSec = isAuto and 0 or 120
    local deadline = (durationSec > 0) and (startClock + durationSec) or nil
    local maxWorkers = isAuto and 4 or 200
    local waveCap = isAuto and 25 or 2000
    local totalAttempted = 0
    local totalSucceeded = 0
    local totalLeft = 0
    local waveCount = 0

    local okRun, runErr = pcall(function()
        while not State.unloaded and not State.dumpStop do
            if deadline and waveCount > 0 and os.clock() >= deadline then
                break
            end

            while State.dumpGatherLock and not State.unloaded do
                task.wait(0.05)
            end
            if State.unloaded or State.dumpStop then break end
            State.dumpGatherLock = true

            local tier1Targets, tier2Targets, otherTargets = {}, {}, {}
            local folderCounts = {}
            local seenScr = {}

            local function matchesFilter(lowFp)
                for _, term in ipairs(filterTerms) do
                    if string.find(lowFp, term, 1, true) then return true end
                end
                return false
            end

            local function addScr(inst, forcePriority)
                if not seenScr[inst] and not State.decompiledSet[inst] and not CORE_SCRIPT_SKIP[inst.Name] and (inst:IsA("LocalScript") or inst:IsA("ModuleScript")) then
                    seenScr[inst] = true
                    local fp = safeFullName(inst)
                    if State.decompiledPaths[fp] then return end
                    if isJunkScriptPath(fp, inst.Name) then return end
                    if #filterTerms > 0 then
                        if matchesFilter(string.lower(fp)) then
                            table.insert(tier1Targets, inst)
                        end
                        return
                    end
                    if forcePriority or isPriorityScriptName(inst.Name, fp) then
                        local gKey = getFolderGroupKey(fp)
                        local curCnt = folderCounts[gKey] or 0
                        if curCnt < 4 or forcePriority then
                            folderCounts[gKey] = curCnt + 1
                            table.insert(tier1Targets, inst)
                        else
                            table.insert(tier2Targets, inst)
                        end
                    else
                        table.insert(otherTargets, inst)
                    end
                end
            end

            local function gather(root, forcePriority)
                if not root then return end
                local idx = 0
                for _, d in ipairs(root:GetDescendants()) do
                    idx += 1
                    if idx % 600 == 0 then task.wait() end
                    addScr(d, forcePriority)
                end
            end

            local jobs = {}
            local totalAvailable = 0

            local okGather, gatherErr = pcall(function()
                -- Gameplay & ReplicatedStorage-first order so core modules dump before UI/event scripts
                gather(LocalPlayer.Character, true)
                gather(LocalPlayer:FindFirstChildOfClass("Backpack"), true)
                gather(StarterPack, true)
                gather(ReplicatedStorage, false)
                gather(LocalPlayer:FindFirstChild("PlayerScripts"), false)
                gather(LocalPlayer:FindFirstChildOfClass("PlayerGui"), false)
                gather(Lighting, false)
                gather(ReplicatedFirst, false)
                if not isAuto and fn_getnilinstances then
                    local okN, nils = pcall(fn_getnilinstances)
                    if okN and type(nils) == "table" then
                        for _, inst in ipairs(nils) do
                            if typeof(inst) == "Instance" then addScr(inst, true) end
                        end
                    end
                end

                local finalTargets = {}
                for _, inst in ipairs(tier1Targets) do table.insert(finalTargets, inst) end
                for _, inst in ipairs(tier2Targets) do table.insert(finalTargets, inst) end
                if #filterTerms == 0 then
                    for _, inst in ipairs(otherTargets) do table.insert(finalTargets, inst) end
                end

                totalAvailable = #finalTargets
                local maxDump = math.min(totalAvailable, waveCap)
                for i = 1, maxDump do
                    local scr = finalTargets[i]
                    local fullPath = safeFullName(scr)
                    -- Reserve during wave; unstarted jobs are released if timer/stop triggers early
                    State.decompiledSet[scr] = true
                    State.decompiledPaths[fullPath] = true
                    table.insert(jobs, {
                        scr = scr,
                        fullPath = fullPath,
                        name = tostring(safeCall(function() return scr.Name end) or "Script"),
                        className = tostring(safeCall(function() return scr.ClassName end) or "Script"),
                    })
                end
            end)

            State.dumpGatherLock = false
            if not okGather then
                if statusCb then statusCb("Dump gather err: " .. tostring(gatherErr)) end
                break
            end

            local maxDump = #jobs
            if maxDump == 0 then
                totalLeft = 0
                break
            end

            waveCount += 1
            State.decompileIndex = State.decompileIndex or {}
            local workerCount = math.min(maxDump, maxWorkers)
            local nextIdx = 0
            local waveCompleted = 0
            local doneWorkers = 0
            local lastStatusAt = 0

            if statusCb then
                statusCb(string.format("200x Dump starting %dw (%d queued)...", workerCount, maxDump))
            end

            for w = 1, workerCount do
                task.spawn(function()
                    while not State.unloaded and not State.dumpStop do
                        if deadline and os.clock() >= deadline then break end
                        nextIdx += 1
                        local idx = nextIdx
                        local job = jobs[idx]
                        if not job then break end

                        local t0 = os.clock()
                        local ok, src = pcall(fn_decompile, job.scr)
                        local dt = os.clock() - t0
                        waveCompleted += 1
                        totalAttempted += 1

                        if ok and type(src) == "string" and #src > 0 then
                            local safePath = buildScriptFileName(job.fullPath)
                            local relFile = "decompiled/" .. safePath .. ".lua"
                            writeDumpFile(relFile, "-- Path: " .. job.fullPath .. "\n" .. src)
                            table.insert(State.decompileIndex, string.format("%s <- %s (%s)", safePath .. ".lua", job.fullPath, job.className))
                            extractStaticLogic(job.fullPath, src)
                            State.stats.decompiled += 1
                            totalSucceeded += 1
                            if totalSucceeded % 100 == 0 then
                                writeDumpFile("decompiled/_index.txt", table.concat(State.decompileIndex, "\n"))
                                writeDumpFile("06_static_logic.txt", table.concat(State.staticLogicLines, "\n"))
                            end
                        end

                        local now = os.clock()
                        if statusCb and (now - lastStatusAt >= 0.25 or waveCompleted == maxDump) then
                            lastStatusAt = now
                            local elapsed = math.floor(now - startClock)
                            if deadline then
                                statusCb(string.format("200x %ds/%ds (%dw) | +%d ok (%s)", elapsed, durationSec, workerCount, totalSucceeded, job.name))
                            else
                                statusCb(string.format("Auto %d/%d (%dw): %s", waveCompleted, maxDump, workerCount, job.name))
                            end
                        end

                        if dt > 0.15 then
                            task.wait(math.min(0.20, dt * 0.25))
                        else
                            task.wait(0.02)
                        end
                    end
                    doneWorkers += 1
                end)
                if w % 40 == 0 then
                    task.wait()
                end
            end

            while doneWorkers < workerCount and not State.unloaded do
                task.wait(0.10)
            end

            -- Release unstarted jobs if stopped early by 2-min deadline or user click
            local unstarted = 0
            for j = nextIdx + 1, maxDump do
                local job = jobs[j]
                if job then
                    State.decompiledSet[job.scr] = nil
                    State.decompiledPaths[job.fullPath] = nil
                    unstarted += 1
                end
            end
            totalLeft = math.max(0, (totalAvailable - maxDump) + unstarted)

            if #State.decompileIndex > 0 then
                writeDumpFile("decompiled/_index.txt", table.concat(State.decompileIndex, "\n"))
            end
            writeDumpFile("06_static_logic.txt", table.concat(State.staticLogicLines, "\n"))
            State.dirtyBrief = true

            if isAuto or totalLeft == 0 or State.dumpStop or (deadline and os.clock() >= deadline) then
                break
            end
        end
    end)

    if not isAuto then
        State.dumpActive = false
        State.dumpStop = false
        if activeCb then pcall(activeCb, false) end
    end

    if not okRun then
        if statusCb then statusCb("Dump err: " .. tostring(runErr)) end
        return
    end

    if statusCb then
        if waveCount == 0 then
            if #filterTerms > 0 then
                statusCb("Filter 0 match (cleared/junk)")
            else
                statusCb(string.format("All dump targets done (%d total)", State.stats.decompiled))
            end
        else
            local elapsed = math.floor(os.clock() - startClock)
            statusCb(string.format("Done %ds | +%d/%d (+%d left) | Logic:%d", elapsed, totalSucceeded, totalAttempted, totalLeft, #State.staticLogicLines))
        end
    end
end

-- Initial data collection (Safe mode on startup: NO __namecall hook installed automatically)
local envReport = collectEnvReport()
collectServicesTree()
local latestEntityData = collectPlayerAndEntities()
local latestAcData = collectScriptsAndAC(false)
generateAIBrief(envReport, latestEntityData, latestAcData)

installIncomingHooksOnly()
installInteractionWatchers()

-- Background periodic flush + throttled auto-updater (mobile-friendly I/O)
task.spawn(function()
    local tickCount = 0
    while not State.unloaded do
        flushQueues()
        tickCount += 1
        if tickCount % 8 == 0 then -- ~16s
            if State.dirtyEntities and (os.clock() - State.lastEntityScan >= 45) then
                State.dirtyEntities = false
                pcall(function()
                    latestEntityData = collectPlayerAndEntities()
                end)
                State.dirtyBrief = true
            end
            if State.dirtyBrief then
                State.dirtyBrief = false
                pcall(generateAIBrief, envReport, latestEntityData, latestAcData)
            end
        end
        task.wait(2.0)
    end
end)

-- 8. Compact Draggable HUD (PC + Mobile)
local uiParent = (fn_gethui and safeCall(fn_gethui)) or safeCall(function() return CoreGui end) or LocalPlayer:WaitForChild("PlayerGui")
local gui = Instance.new("ScreenGui")
gui.Name = "AI_GameProbe_UI"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = uiParent

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 310, 0, 324)
frame.Position = UDim2.new(0, 18, 0, 80)
frame.BackgroundColor3 = Color3.fromRGB(20, 23, 31)
frame.BorderSizePixel = 0
frame.ClipsDescendants = true
frame.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = frame

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(54, 62, 82)
stroke.Thickness = 1
stroke.Parent = frame

local titleBar = Instance.new("Frame")
titleBar.Size = UDim2.new(1, 0, 0, 32)
titleBar.BackgroundColor3 = Color3.fromRGB(28, 33, 45)
titleBar.BorderSizePixel = 0
titleBar.Parent = frame

local titleCorner = Instance.new("UICorner")
titleCorner.CornerRadius = UDim.new(0, 8)
titleCorner.Parent = titleBar

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -70, 1, 0)
titleLbl.Position = UDim2.new(0, 10, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "AI Probe v4.2 UNIVERSAL | " .. tostring(game.PlaceId)
titleLbl.TextColor3 = Color3.fromRGB(230, 236, 245)
titleLbl.Font = Enum.Font.Code
titleLbl.TextSize = 13
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = titleBar

local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.new(0, 28, 0, 22)
minBtn.Position = UDim2.new(1, -62, 0, 5)
minBtn.BackgroundColor3 = Color3.fromRGB(45, 52, 70)
minBtn.Text = "-"
minBtn.TextColor3 = Color3.fromRGB(230, 236, 245)
minBtn.Font = Enum.Font.Code
minBtn.TextSize = 14
minBtn.Parent = titleBar
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 5)

local unloadBtn = Instance.new("TextButton")
unloadBtn.Size = UDim2.new(0, 28, 0, 22)
unloadBtn.Position = UDim2.new(1, -31, 0, 5)
unloadBtn.BackgroundColor3 = Color3.fromRGB(165, 55, 60)
unloadBtn.Text = "X"
unloadBtn.TextColor3 = Color3.fromRGB(245, 245, 245)
unloadBtn.Font = Enum.Font.Code
unloadBtn.TextSize = 13
unloadBtn.Parent = titleBar
Instance.new("UICorner", unloadBtn).CornerRadius = UDim.new(0, 5)

local body = Instance.new("Frame")
body.Size = UDim2.new(1, -16, 1, -40)
body.Position = UDim2.new(0, 8, 0, 36)
body.BackgroundTransparency = 1
body.Parent = frame

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, 0, 0, 52)
statusLbl.BackgroundColor3 = Color3.fromRGB(26, 30, 40)
statusLbl.TextColor3 = Color3.fromRGB(185, 200, 220)
statusLbl.Font = Enum.Font.Code
statusLbl.TextSize = 11
statusLbl.TextWrapped = true
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.TextYAlignment = Enum.TextYAlignment.Top
statusLbl.Text = "Initializing..."
statusLbl.Parent = body
Instance.new("UICorner", statusLbl).CornerRadius = UDim.new(0, 6)
local stPad = Instance.new("UIPadding")
stPad.PaddingLeft = UDim.new(0, 6)
stPad.PaddingRight = UDim.new(0, 6)
stPad.PaddingTop = UDim.new(0, 4)
stPad.Parent = statusLbl

local noteBox = Instance.new("TextBox")
noteBox.Size = UDim2.new(0.65, -4, 0, 28)
noteBox.Position = UDim2.new(0, 0, 0, 58)
noteBox.BackgroundColor3 = Color3.fromRGB(30, 35, 48)
noteBox.PlaceholderText = "Tag action OR Filter Dump (Shop,Net)"
noteBox.Text = ""
noteBox.TextColor3 = Color3.fromRGB(235, 240, 250)
noteBox.PlaceholderColor3 = Color3.fromRGB(120, 130, 150)
noteBox.Font = Enum.Font.Code
noteBox.TextSize = 12
noteBox.ClearTextOnFocus = false
noteBox.Parent = body
Instance.new("UICorner", noteBox).CornerRadius = UDim.new(0, 6)

local markBtn = Instance.new("TextButton")
markBtn.Size = UDim2.new(0.35, 0, 0, 28)
markBtn.Position = UDim2.new(0.65, 0, 0, 58)
markBtn.BackgroundColor3 = Color3.fromRGB(46, 134, 222)
markBtn.Text = "Mark Action"
markBtn.TextColor3 = Color3.fromRGB(245, 248, 255)
markBtn.Font = Enum.Font.Code
markBtn.TextSize = 11
markBtn.Parent = body
Instance.new("UICorner", markBtn).CornerRadius = UDim.new(0, 6)

local function makeBtn(text, xScale, yPos, wScale, color)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(wScale, -3, 0, 28)
    b.Position = UDim2.new(xScale, 0, 0, yPos)
    b.BackgroundColor3 = color
    b.Text = text
    b.TextColor3 = Color3.fromRGB(235, 240, 248)
    b.Font = Enum.Font.Code
    b.TextSize = 11
    b.Parent = body
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    return b
end

local spyBtn = makeBtn("Spy: Safe (S->C)", 0, 92, 0.5, Color3.fromRGB(39, 130, 86))
local acBypassBtn = makeBtn("AC Bypass (Targeted)", 0.5, 92, 0.5, Color3.fromRGB(165, 55, 60))
local resnapBtn = makeBtn("Re-Snap World/NPC", 0, 126, 0.5, Color3.fromRGB(55, 65, 88))
local gcScanBtn = makeBtn("Deep GC Scan", 0.5, 126, 0.5, Color3.fromRGB(55, 65, 88))
local decompBtn = makeBtn("Dump 200x (2m)", 0, 160, 0.5, Color3.fromRGB(85, 70, 130))
local exportBtn = makeBtn("Export Brief", 0.5, 160, 0.5, Color3.fromRGB(46, 134, 222))
local ignoreLastBtn = makeBtn("Ignore Last Remote", 0, 194, 0.5, Color3.fromRGB(70, 78, 98))
local copyBtn = makeBtn("Copy Brief / Path", 0.5, 194, 0.5, Color3.fromRGB(42, 49, 66))

local footerLbl = Instance.new("TextLabel")
footerLbl.Size = UDim2.new(1, 0, 0, 20)
footerLbl.Position = UDim2.new(0, 0, 0, 262)
footerLbl.BackgroundTransparency = 1
footerLbl.Text = "Dir: " .. State.dumpDir
footerLbl.TextColor3 = Color3.fromRGB(140, 152, 175)
footerLbl.Font = Enum.Font.Code
footerLbl.TextSize = 10
footerLbl.TextXAlignment = Enum.TextXAlignment.Left
footerLbl.TextTruncate = Enum.TextTruncate.AtEnd
footerLbl.Parent = body

local customMsg = "v4.2 READY (Safe S->C). Spy -> Mark -> Dump"

local function refreshStatusText()
    if State.isMinimized then return end
    statusLbl.Text = string.format(
        "Rem:%d | Evt:%d | NPC:%d | Dec:%d/%d\nMode:%s (%s) | %s",
        State.stats.remotesLogged,
        State.stats.interactionsLogged,
        State.stats.entitiesFound,
        State.stats.decompiled,
        State.stats.scriptsFound,
        State.spyMode,
        State.acBypassActive and ("AC:" .. State.acBypassInfo.funcs .. "f/" .. State.acBypassInfo.conns .. "c") or "NoAC",
        customMsg
    )
end

-- No heavy GC / HookFn / decompile auto-runs on startup (keeps 60 FPS & zero heat on mobile)

-- Dragging (Mouse + Touch)
do
    local dragging, dragStart, startPos = false, nil, nil
    trackConn(titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = frame.Position
        end
    end))
    trackConn(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
    trackConn(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
end

-- Button actions
local minimized = false
trackConn(minBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    State.isMinimized = minimized
    body.Visible = not minimized
    frame.Size = minimized and UDim2.new(0, 220, 0, 32) or UDim2.new(0, 310, 0, 324)
    minBtn.Text = minimized and "+" or "-"
end))

trackConn(markBtn.MouseButton1Click:Connect(function()
    local tag = noteBox.Text ~= "" and noteBox.Text or "ManualMark"
    noteBox.Text = ""
    addBookmark(tag)
    customMsg = "Marked: " .. tag
    refreshStatusText()
end))

trackConn(spyBtn.MouseButton1Click:Connect(function()
    if State.spyMode == "SAFE_S2C" then
        State.spyMode = "HOOKFN"
        installHookFnSpy()
        spyBtn.Text = "Spy: HookFn"
        spyBtn.BackgroundColor3 = Color3.fromRGB(185, 130, 35)
        customMsg = "HookFn active (no __namecall)."
    elseif State.spyMode == "HOOKFN" then
        task.spawn(function()
            if not State.acBypassActive then
                runAcBypass(function(msg)
                    customMsg = msg
                    refreshStatusText()
                end)
            end
            State.spyMode = "FULL_NC"
            local ok = installSafeNamecall()
            if ok then
                spyBtn.Text = "Spy: Full (__nc)"
                spyBtn.BackgroundColor3 = Color3.fromRGB(165, 55, 60)
                customMsg = "Full __namecall active!"
            else
                State.spyMode = "SAFE_S2C"
                spyBtn.Text = "Spy: Safe (S->C)"
                spyBtn.BackgroundColor3 = Color3.fromRGB(39, 130, 86)
                customMsg = "Full hook aborted (" .. State.hookStatus .. ")"
            end
            refreshStatusText()
        end)
    else
        State.spyMode = "SAFE_S2C"
        if State.unhookNamecall then
            pcall(State.unhookNamecall)
            State.unhookNamecall = nil
        end
        spyBtn.Text = "Spy: Safe (S->C)"
        spyBtn.BackgroundColor3 = Color3.fromRGB(39, 130, 86)
        customMsg = "Reverted to Safe (S->C only)."
    end
    refreshStatusText()
end))

trackConn(acBypassBtn.MouseButton1Click:Connect(function()
    task.spawn(function()
        runAcBypass(function(msg)
            customMsg = msg
            refreshStatusText()
        end)
        if State.acBypassActive then
            acBypassBtn.Text = "AC Bypassed"
            acBypassBtn.BackgroundColor3 = Color3.fromRGB(46, 130, 95)
        end
        refreshStatusText()
    end)
end))

trackConn(ignoreLastBtn.MouseButton1Click:Connect(function()
    if State.lastRemotePath then
        State.ignoredRemotes[State.lastRemotePath] = true
        customMsg = "Ignored: " .. State.lastRemotePath:match("[^%.]+$")
        refreshStatusText()
    else
        customMsg = "No remote logged yet"
        refreshStatusText()
    end
end))

trackConn(resnapBtn.MouseButton1Click:Connect(function()
    customMsg = "Scanning Workspace..."
    refreshStatusText()
    task.spawn(function()
        collectServicesTree()
        latestEntityData = collectPlayerAndEntities()
        generateAIBrief(envReport, latestEntityData, latestAcData)
        customMsg = "World & NPC snapshot updated!"
        refreshStatusText()
    end)
end))

trackConn(gcScanBtn.MouseButton1Click:Connect(function()
    customMsg = "Running batched GC scan..."
    refreshStatusText()
    task.spawn(function()
        latestAcData = collectScriptsAndAC(true)
        generateAIBrief(envReport, latestEntityData, latestAcData)
        customMsg = "GC Done (hits: " .. tostring(State.stats.gcHits) .. ")"
        refreshStatusText()
    end)
end))

trackConn(decompBtn.MouseButton1Click:Connect(function()
    if State.dumpActive then
        State.dumpStop = true
        customMsg = "Stopping 200x dump..."
        refreshStatusText()
        return
    end
    local filterText = noteBox.Text
    task.spawn(function()
        dumpClientScripts(function(msg)
            customMsg = msg
            refreshStatusText()
        end, false, filterText, function(active)
            if decompBtn and decompBtn.Parent then
                decompBtn.Text = active and "Stop Dump (200x)" or "Dump 200x (2m)"
            end
        end)
    end)
end))

trackConn(exportBtn.MouseButton1Click:Connect(function()
    flushQueues()
    latestEntityData = collectPlayerAndEntities()
    generateAIBrief(envReport, latestEntityData, latestAcData)
    customMsg = "Exported 99_AI_BRIEF.md!"
    refreshStatusText()
end))

trackConn(copyBtn.MouseButton1Click:Connect(function()
    flushQueues()
    generateAIBrief(envReport, latestEntityData, latestAcData)
    if fn_setclipboard then
        local payload = FileSystemReady and ("Dump saved at: " .. State.dumpDir .. "\n\n" .. State.lastBriefText) or State.lastBriefText
        pcall(fn_setclipboard, payload)
        customMsg = "Copied brief to clipboard!"
    else
        customMsg = "No setclipboard; read " .. State.dumpDir
    end
    refreshStatusText()
end))

-- Cleanup / Unload
local function cleanup()
    if State.unloaded then return end
    State.unloaded = true
    State.dumpStop = true
    State.spyEnabled = false
    pcall(flushQueues)

    -- Restore hooks safely if possible
    if State.unhookNamecall then
        pcall(State.unhookNamecall)
        State.unhookNamecall = nil
    end
    if State.oldFireServer and fn_hookfunction then
        local re = Instance.new("RemoteEvent")
        pcall(fn_hookfunction, re.FireServer, State.oldFireServer)
        re:Destroy()
    end
    if State.oldUnreliableFireServer and fn_hookfunction then
        local ure = Instance.new("UnreliableRemoteEvent")
        pcall(fn_hookfunction, ure.FireServer, State.oldUnreliableFireServer)
        ure:Destroy()
    end
    if State.oldInvokeServer and fn_hookfunction then
        local rf = Instance.new("RemoteFunction")
        pcall(fn_hookfunction, rf.InvokeServer, State.oldInvokeServer)
        rf:Destroy()
    end
    if State.oldKick and fn_hookfunction then
        pcall(fn_hookfunction, LocalPlayer.Kick, State.oldKick)
    end

    for _, conn in ipairs(State.connections) do
        pcall(function() conn:Disconnect() end)
    end
    State.connections = {}
    if gui and gui.Parent then
        pcall(function() gui:Destroy() end)
    end
end

fn_getgenv().__AI_PROBE_CLEANUP = cleanup
trackConn(unloadBtn.MouseButton1Click:Connect(cleanup))
trackConn(Players.PlayerRemoving:Connect(function(p)
    if p == LocalPlayer then
        pcall(flushQueues)
        pcall(generateAIBrief, envReport, latestEntityData, latestAcData)
    end
end))

-- Periodic UI counter refresh
task.spawn(function()
    while not State.unloaded do
        refreshStatusText()
        task.wait(1.0)
    end
end)
