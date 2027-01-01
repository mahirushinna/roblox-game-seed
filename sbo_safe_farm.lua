--[[
    monica | SBO:R Safe Hub v3.5
    - Surgical Adonis Anti-Cheat Bypass (no __namecall hook, no VirtualUser/VirtualInputManager)
    - Auto Floor Check (Tang 1: 4733293382 | Tang 2: 4734865416 + GameLoader/LastFloor)
    - Floor 2 Anti-[Lag][Distance] Wall-Clock Governor (auto <=24 st/s T2, uncapped T1)
    - Permanent Bo Bai (160m Zone + Mobs) & Permanent Cam Loai Quai + Smooth Farm Underground
    - Safe Auto Skill (KeyF) + Potato Graphics (Xam Be Tong) & Android Battery Saver
]]

local env = (type(getgenv) == "function" and getgenv()) or _G
if type(env.__MONICA_SBOR_CLEANUP) == "function" then
    pcall(env.__MONICA_SBOR_CLEANUP)
elseif type(env.__SBOR_SAFE_CLEANUP) == "function" then
    pcall(env.__SBOR_SAFE_CLEANUP)
end

-- Services (NEVER call GetService on VirtualInputManager / VirtualUser — Adonis checkServ flags them!)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    Players.PlayerAdded:Wait()
    LocalPlayer = Players.LocalPlayer
end

local function ex(name)
    local v = nil
    pcall(function() v = env[name] end)
    if v == nil then pcall(function() v = rawget(_G, name) end) end
    if v == nil then
        local ok, gv = pcall(function() return loadstring("return " .. name)() end)
        if ok then v = gv end
    end
    return typeof(v) == "function" and v or nil
end

local fn_gethui = ex("gethui")
local fn_getgc = ex("getgc")
local fn_hookfunction = ex("hookfunction")
local fn_newcclosure = ex("newcclosure") or function(f) return f end
local fn_setsimulationradius = ex("setsimulationradius")
local fn_sethiddenproperty = ex("sethiddenproperty")
local fn_isnetworkowner = ex("isnetworkowner")
local fn_checkcaller = ex("checkcaller") or function() return false end
local fn_iscclosure = ex("iscclosure")
local fn_getinfo = ex("getinfo") or (debug and debug.getinfo) or nil
local fn_getconnections = ex("getconnections")
local fn_firesignal = ex("firesignal")
local fn_getupvalues = ex("getupvalues") or (debug and debug.getupvalues) or nil
local fn_setupvalue = ex("setupvalue") or (debug and debug.setupvalue) or nil
local fn_getconstants = ex("getconstants") or (debug and debug.getconstants) or nil
local fn_decompile = ex("decompile")
local fn_writefile = ex("writefile")
local fn_makefolder = ex("makefolder")
local fn_isfolder = ex("isfolder")
local fn_setfpscap = ex("setfpscap") or ex("set_fps_cap") or ex("fpscap")
local MY_ENV = getfenv(1)

local FPS_CAP_PRESETS = {
    { label = "Mac dinh",         cap = 0 },
    { label = "30 FPS (Pin Nhat)", cap = 30 },
    { label = "45 FPS (Muot+Pin)", cap = 45 },
    { label = "60 FPS (Muot)",     cap = 60 },
    { label = "15 FPS (Treo AFK)", cap = 15 },
}
local FLY_SPEED_PRESETS = { 20, 24, 28, 36, 48, 85 }
local MOVE_SPEED_PRESETS = {
    { label = "1.0x (Off)", extra = 0 },
    { label = "1.4x (+8)",  extra = 8 },
    { label = "1.8x (+15)", extra = 15 },
    { label = "2.3x (+24)", extra = 24 },
    { label = "3.0x (+34)", extra = 34 },
}
local FIELD_SEARCH_ORDER = { 3, 4, 5, 6, 7, 8, 9, 10, 1, 2 }

-- Floor PlaceId catalog verified from F1 (4733293382) & F2 (4734865416) dumps
local FLOOR_CATALOG = {
    [1] = {
        num = 1,
        name = "Town of Beginnings",
        placeId = 4733293382,
        defaultWp = 3,
        bossSummary = "Fierce Bull (1519,-2421) | Illfang (IsBoss)",
    },
    [2] = {
        num = 2,
        name = "Swordsman Fields",
        placeId = 4734865416,
        defaultWp = 1,
        bossSummary = "BossFloor / Miniboss / Lord Slug (IsBoss)",
    },
}

local PLACE_ID_TO_FLOOR = {
    [4733293382] = 1,
    [4734865416] = 2,
}

-- Known Boss data verified from Floor 1 & Floor 2 dumps (Map.Quest Props, CraftingRecipes, Interactions)
local KNOWN_BOSSES = {
    {
        name = "Fierce Bulbous Bull",
        floor = 1,
        recLevel = 5,
        padPos = Vector3.new(1519, 255, -2421),
        note = "Field Boss F1 (Pad 1519, -2421)",
    },
    {
        name = "Illfang (Kobold Lord)",
        floor = 1,
        recLevel = 12,
        padPos = nil,
        note = "Floor 1 Boss (IsBoss auto-detect)",
    },
    {
        name = "Floor 2 Boss / Miniboss",
        floor = 2,
        recLevel = 12,
        padPos = nil,
        note = "Floor 2 BossFloor / Miniboss / Auto IsBoss",
    },
}

local Config = {
    -- Visual / ESP
    espMobs = true,
    espBoss = true,
    espHighlight = false,
    espMaterials = false,
    espMaxDist = 900,

    -- Movement / Fly / Speed (24 st/s + Floor 2 cap keeps server [Lag][Distance] AC safe)
    fly = false,
    noclip = false,
    flySpeedIdx = 2,
    flySpeed = 24,
    safeFloor2Cap = true,
    moveSpeedIdx = 1, -- 1 = Off
    waypointIdx = 3,

    -- Combat / Farm
    autoFarm = false,
    farmRouteMode = "BossLine", -- "BossLine" | "Circle"
    moveMode = "FlyNoclip",   -- "FlyNoclip" | "Walk"
    hitPosMode = "Behind",    -- "Behind" | "Underground"
    underDepth = 7.5,
    bossSkillDodge = true,
    bossSkillExtraDepth = 3.5,
    standOffset = 4.5,
    farmRange = 3000,
    encounterRadius = 115,
    attackRange = 9.0,
    autoSkill = true,
    autoRetreat = true,
    retreatHpPct = 0.28,
    resumeHpPct = 0.70,
    targetFilter = "",

    -- Mob Gather (Integrated 150m with Auto Farm)
    gomQuai = false,
    gomMode = "Vacuum",       -- "Vacuum" | "AggroLure"
    gomRadius = 150,
    gomMaxMobs = 12,

    -- Boss
    autoBoss = false,
    bossMinLevel = 5,
    autoRoamBossPad = true,

    -- Graphics / Fix Lag / Battery Saver
    potatoMode = false,
    hideFoliage = true,
    hidePlayers = false,
    muteAudio = false,
    afkNo3D = false,
    fpsCapIdx = 1,
}

local State = {
    unloaded = false,
    menuVisible = true,
    activeTab = "Farm",
    acBypassed = false,
    acPatchedCount = 0,
    acDetectorTables = 0,
    kickHooked = false,
    oldKick = nil,
    retreating = false,
    currentTarget = nil,
    targetIsBoss = false,
    goFieldActive = false,
    goBossPadActive = false,
    goBossDoorActive = false,
    goShopActive = false,
    lastBossPadTry = 0,
    bossTargets = {},
    bossIdx = 1,
    bossTargetSub = nil,
    shopTargets = {},
    shopIdx = 1,
    shopSummarySub = nil,
    autoSearchIdx = 1,
    wasNoclip = false,
    wasSubmerged = false,
    surfacingTargetY = nil,
    activeSupineCF = nil,
    gatherAnchor = nil,
    gatherHeldParts = {},
    gatherMobCache = {},
    gatherLastSimTry = 0,
    gatherStatusSub = nil,
    gatherStats = {
        total = 0,
        owned = 0,
        unknownOwner = true,
        simOk = false,
        phase = "idle",
    },
    lureBatch = {},
    lureIdx = 1,
    lureStepUntil = 0,
    lureCenter = nil,
    lurePhase = "lure",
    lureCleaveUntil = 0,
    lureConvergeUntil = nil,
    flyUpHeld = false,
    flyDownHeld = false,
    statusMsg = "Bypassing Adonis...",
    connections = {},
    espEntries = {},
    matEntries = {},
    mobMetaCache = setmetatable({}, { __mode = "k" }),
    lastAttackTime = 0,
    nextAttackDelay = 0.40,
    lastSkillTime = 0,
    lastSkillFiredTime = 0,
    lastSkillPoll = 0,
    lastCdRaw = "",
    lastCdTbl = nil,
    lastCdChangedAt = 0,
    skillConfirmedMethod = nil,
    skillPauseM1Until = 0,
    skillLastErr = "",
    skillWaitingM1 = false,
    skillDumped = false,
    lastNoclipScan = 0,
    lastSkillBySlot = {},
    skillPressPendingUntil = 0,
    skillMethodIdx = 1,
    skillFailCount = 0,
    skillBackoffUntil = 0,
    skillStatusSub = nil,
    bossRouteStartPos = nil,
    bossRouteLeg = "ToBoss",
    skippedMobs = {},
    skippedZones = {},
    skippedNames = {},
    skipMoveGoal = nil,
    skipTargetMob = nil,
    skipMoveUntil = 0,
    skipSummarySub = nil,
    lastFlyClock = 0,
    lastFlyPos = nil,
    flyWindowStart = 0,
    flyWindowDist = 0,
    flyHoldUntil = 0,
    cachedMapBossPos = nil,
    cachedMapBossName = nil,
    cachedMapBossFloor = nil,
    cachedMapBossTs = 0,
    bossWatchedModel = nil,
    bossWatchConns = {},
    bossAttackAnimIds = {},
    bossActiveTracks = {},
    bossActiveFx = {},
    bossSignalUntil = 0,
    bossSkillActive = false,
    bossSkillReason = "",
    bossSkillHoldUntil = 0,
    globalFxConns = {},
    detectedFloor = 1,
    detectedFloorName = "Town of Beginnings",
    lastMoveTime = 0,
    lastJumpCheck = 0,
    lastPos = nil,
    stuckSince = 0,
    lastWeaponCheck = 0,
    lastAfkPulse = os.clock(),
    combatLogging = false,
    combatHookInstalled = false,
    oldFireServer = nil,
    oldInvokeServer = nil,
    combatLogs = {},
    combatDumped = false,
    combatDumping = false,
    gfxApplied = false,
    gfxEpoch = 0,
    gfxProcessed = 0,
    gfxOrig = nil,
    gfxQueue = {},
    gfxQueueHead = 1,
    gfxConn = nil,
    gfxLightConn = nil,
    gfxCamConn = nil,
    gfxLastEnforce = 0,
    gfxLastSweep = 0,
    gfxStatusSub = nil,
    uiSg = nil,
    uiRefreshers = {},
    toastFn = nil,
}

local function trackConn(c)
    if c then table.insert(State.connections, c) end
    return c
end

local function safeCall(fn, ...)
    local ok, res = pcall(fn, ...)
    if ok then return res end
    return nil
end

local function cleanMobName(rawName)
    if type(rawName) ~= "string" then return "Mob" end
    local s = rawName:gsub("\226\128[\139-\143]", ""):gsub("[%c]", "")
    s = s:match("^%s*(.-)%s*$") or rawName
    return (#s > 0) and s or rawName
end

local function getCharRootHum()
    local char = LocalPlayer.Character
    if not char then return nil, nil, nil end
    local root = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    return char, root, hum
end

local function getPlayerLevelExp()
    local ps = LocalPlayer:FindFirstChild("PlayerStats")
    if not ps then return 1, 0 end
    local lv = ps:FindFirstChild("Level")
    local exp = ps:FindFirstChild("EXP")
    return (lv and tonumber(lv.Value) or 1), (exp and tonumber(exp.Value) or 0)
end

local function notify(title, msg, duration)
    if type(State.toastFn) == "function" then
        pcall(State.toastFn, title, msg, duration)
    end
end

local function getCurrentFloorInfo()
    local floorNum = PLACE_ID_TO_FLOOR[game.PlaceId]
    local floorName = nil

    local gl = workspace:FindFirstChild("GameLoader")
    local opts = gl and gl:FindFirstChild("Options")
    local fl = opts and opts:FindFirstChild("Floor")
    local fn = opts and opts:FindFirstChild("FloorName")
    if not floorNum and fl and tonumber(fl.Value) and tonumber(fl.Value) >= 1 then
        floorNum = math.floor(tonumber(fl.Value))
    end
    if fn and fn:IsA("StringValue") and fn.Value ~= "" then
        floorName = fn.Value
    end

    if not floorNum then
        local ps = LocalPlayer:FindFirstChild("PlayerStats")
        local lf = ps and ps:FindFirstChild("LastFloor")
        if lf and tonumber(lf.Value) and tonumber(lf.Value) >= 1 then
            floorNum = math.floor(tonumber(lf.Value))
        end
    end

    floorNum = floorNum or 1
    local cat = FLOOR_CATALOG[floorNum]
    if not floorName then
        floorName = (cat and cat.name) or ("Tang " .. tostring(floorNum))
    end
    State.detectedFloor = floorNum
    State.detectedFloorName = floorName
    return floorNum, floorName, cat
end

local function getCurrentFloorNum()
    local n = getCurrentFloorInfo()
    return n
end

-- =========================================================================
-- 1. SURGICAL ADONIS BYPASS (Anti.Detected, Client.Kill, Client.Disconnect, Detectors)
-- =========================================================================
local function runSafeAdonisBypass()
    local patched, tablesPatched = 0, 0
    local mySrc = fn_getinfo and safeCall(function() return fn_getinfo(function() end).short_src end) or nil

    local function isSelfOrCore(fn)
        if type(fn) ~= "function" then return true end
        if safeCall(getfenv, fn) == MY_ENV then return true end
        if fn_getinfo then
            local ok, info = pcall(fn_getinfo, fn)
            if ok and info and info.short_src then
                local s = tostring(info.short_src)
                if mySrc and s == mySrc then return true end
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

    local hookedFns = {}
    local function hookNoop(fn, retVal)
        if type(fn) ~= "function" or hookedFns[fn] or isSelfOrCore(fn) then return false end
        if fn_iscclosure and safeCall(fn_iscclosure, fn) then return false end
        hookedFns[fn] = true
        if fn_hookfunction then
            local okH = pcall(fn_hookfunction, fn, fn_newcclosure(function() return retVal end))
            if okH then
                patched = patched + 1
                return true
            end
        end
        return false
    end

    if fn_hookfunction and not State.kickHooked then
        local okK, oldK = pcall(fn_hookfunction, LocalPlayer.Kick, fn_newcclosure(function(self, reason, ...)
            if not fn_checkcaller() and self == LocalPlayer then
                State.statusMsg = "Blocked Kick: " .. tostring(reason or "?")
                return
            end
            return State.oldKick(self, reason, ...)
        end))
        if okK and typeof(oldK) == "function" then
            State.oldKick = oldK
            State.kickHooked = true
        end
    end

    if fn_getgc then
        local ok, objects = pcall(fn_getgc, true)
        if ok and type(objects) == "table" then
            local detectorKeys = { "namecallInstance", "indexInstance", "newindexInstance", "rawmetamethod", "RLocked" }
            for i, obj in ipairs(objects) do
                if i % 200 == 0 then task.wait() end
                if State.unloaded then return end
                if type(obj) == "table" then
                    local hits = 0
                    for _, dk in ipairs(detectorKeys) do
                        if rawget(obj, dk) ~= nil then hits = hits + 1 end
                    end
                    if rawget(obj, "namecallInstance") ~= nil or hits >= 2 then
                        tablesPatched = tablesPatched + 1
                        for k, v in pairs(obj) do
                            if type(v) == "function" then
                                hookNoop(v, false)
                                pcall(rawset, obj, k, function() return false end)
                            end
                        end
                    end

                    if type(rawget(obj, "Detected")) == "function" and type(rawget(obj, "AddDetector")) == "function" then
                        tablesPatched = tablesPatched + 1
                        hookNoop(rawget(obj, "Detected"), true)
                        local dets = rawget(obj, "Detectors")
                        if type(dets) == "table" then
                            for dk, dv in pairs(dets) do
                                if type(dv) == "function" and dk ~= "AntiCoreGui" then
                                    hookNoop(dv, false)
                                end
                            end
                        end
                    end

                    if type(rawget(obj, "Kill")) == "function" and type(rawget(obj, "Disconnect")) == "function" and type(rawget(obj, "Anti")) == "table" then
                        tablesPatched = tablesPatched + 1
                        hookNoop(rawget(obj, "Kill"), nil)
                        hookNoop(rawget(obj, "Disconnect"), nil)
                        local antiTbl = rawget(obj, "Anti")
                        if type(antiTbl) == "table" and type(rawget(antiTbl, "Detected")) == "function" then
                            hookNoop(rawget(antiTbl, "Detected"), true)
                        end
                    end
                end
            end
        end
    end

    State.acBypassed = true
    State.acPatchedCount = patched
    State.acDetectorTables = tablesPatched
    State.statusMsg = string.format("AC Ready (%d fn / %d tbl)", patched, tablesPatched)
end

local function pulseAntiAfk()
    local now = os.clock()
    if now - State.lastAfkPulse < 720 then return end
    State.lastAfkPulse = now
    local _, _, hum = getCharRootHum()
    if hum and hum.Health > 0 then
        hum.Jump = true
    end
end

-- =========================================================================
-- 2. REAL MOB NAME, LEVEL & BOSS RESOLVER + ZERO-LAG ESP
-- =========================================================================
local function resolveMobMeta(model, forceRefresh)
    if not model then return { name = "Mob", level = nil, isBoss = false } end
    local cached = State.mobMetaCache[model]
    if cached and not forceRefresh and (os.clock() - cached.ts < 4.0) and not string.match(cached.name, "^Mob%d") then
        return cached
    end

    local isBoss = false
    local isMiniBoss = false
    if model:FindFirstChild("IsBoss") ~= nil or model:GetAttribute("IsBoss") == true then
        isBoss = true
    end
    if model:FindFirstChild("IsMiniBoss") ~= nil or model:GetAttribute("IsMiniBoss") == true or model:GetAttribute("BossKit") ~= nil then
        isBoss = true
        isMiniBoss = true
    end

    local resolvedName = nil
    local resolvedLevel = nil

    -- Source 1: Config attributes/children
    local cfg = model:FindFirstChild("Config")
    if cfg then
        if cfg:GetAttribute("IsBoss") == true or cfg:FindFirstChild("IsBoss") ~= nil then
            isBoss = true
        end
        if cfg:GetAttribute("IsMiniBoss") == true or cfg:FindFirstChild("IsMiniBoss") ~= nil or cfg:GetAttribute("BossKit") ~= nil then
            isBoss = true
            isMiniBoss = true
        end
        for _, attrKey in ipairs({ "DisplayName", "MobName", "EnemyName", "Name", "Title" }) do
            local v = cfg:GetAttribute(attrKey)
            if type(v) == "string" and #v > 0 and not string.match(v, "^Mob%d") then
                resolvedName = cleanMobName(v)
                break
            end
        end
        for _, valKey in ipairs({ "DisplayName", "MobName", "EnemyName", "Title", "Name" }) do
            local ch = cfg:FindFirstChild(valKey)
            if ch and ch:IsA("StringValue") and #ch.Value > 0 and not string.match(ch.Value, "^Mob%d") then
                resolvedName = cleanMobName(ch.Value)
                break
            end
        end
        local lvAttr = cfg:GetAttribute("Level") or cfg:GetAttribute("Lv")
        if tonumber(lvAttr) then resolvedLevel = tonumber(lvAttr) end
        local lvObj = cfg:FindFirstChild("Level") or cfg:FindFirstChild("Lv")
        if not resolvedLevel and lvObj and (lvObj:IsA("IntValue") or lvObj:IsA("NumberValue")) then
            resolvedLevel = tonumber(lvObj.Value)
        end
    end

    -- Source 2: Workspace.CurrentCamera.HBGuis.<MobModelName>
    if not resolvedName or not resolvedLevel then
        local cam = workspace.CurrentCamera
        local hbFolder = cam and cam:FindFirstChild("HBGuis")
        local hb = hbFolder and hbFolder:FindFirstChild(model.Name)
        if hb then
            for _, d in ipairs(hb:GetDescendants()) do
                if d:IsA("TextLabel") then
                    local txt = cleanMobName(d.Text or "")
                    if #txt > 0 then
                        local lvNum = string.match(string.upper(txt), "LV%.?%s*(%d+)")
                        if lvNum and not resolvedLevel then
                            resolvedLevel = tonumber(lvNum)
                        end
                        local stripped = txt:gsub("^[Ll][Vv]%.?%s*%d+%s*", ""):match("^%s*(.-)%s*$")
                        if stripped and #stripped >= 3
                            and not string.match(stripped, "^[%d/%.,%%]+$")
                            and not string.match(stripped, "^Mob%d") then
                            resolvedName = stripped
                        end
                    end
                end
            end
        end
    end

    -- Source 3: Humanoid.DisplayName or Model name fallback
    if not resolvedName then
        local hum = model:FindFirstChildOfClass("Humanoid")
        if hum and type(hum.DisplayName) == "string" and #hum.DisplayName > 0 and not string.match(hum.DisplayName, "^Mob%d") then
            resolvedName = cleanMobName(hum.DisplayName)
        else
            resolvedName = cleanMobName(model.Name)
        end
    end

    local lowerName = string.lower(resolvedName)
    for _, kw in ipairs({
        "fierce", "boss", "miniboss", "illfang", "kobold lord",
        "lord slug", "stallord", "xrphan", "vesper", "morrow", "gorgemaw", "danse", "lich",
    }) do
        if string.find(lowerName, kw, 1, true) then
            isBoss = true
            break
        end
    end

    local meta = {
        name = resolvedName,
        level = resolvedLevel,
        isBoss = isBoss,
        isMiniBoss = isMiniBoss,
        ts = os.clock(),
    }
    State.mobMetaCache[model] = meta
    return meta
end

local function destroyMobEsp(model)
    local entry = State.espEntries[model]
    if not entry then return end
    if entry.billboard then pcall(function() entry.billboard:Destroy() end) end
    if entry.highlight then pcall(function() entry.highlight:Destroy() end) end
    State.espEntries[model] = nil
end

local function getMobRootAndHum(model)
    if not model or not model.Parent then return nil, nil end
    local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
    local hum = model:FindFirstChildOfClass("Humanoid")
    return root, hum
end

local function isMobAliveModel(inst)
    if not inst or not inst:IsA("Model") or not inst.Parent then return false end
    local root, hum = getMobRootAndHum(inst)
    if not root or not hum or hum.Health <= 0 then return false end
    return true
end

local function attachMobEsp(model)
    if State.unloaded or not (Config.espMobs or Config.espBoss) then return end
    if State.espEntries[model] or not isMobAliveModel(model) then return end

    local root, hum = getMobRootAndHum(model)
    if not root or not hum then return end

    local meta = resolveMobMeta(model, true)
    if meta.isBoss and not Config.espBoss then return end
    if not meta.isBoss and not Config.espMobs then return end

    local bb = Instance.new("BillboardGui")
    bb.Name = "MonicaMobEsp"
    bb.Adornee = root
    bb.Size = UDim2.fromOffset(170, 36)
    bb.StudsOffset = Vector3.new(0, 3.8, 0)
    bb.AlwaysOnTop = true
    bb.LightInfluence = 0
    bb.MaxDistance = Config.espMaxDist
    bb.Parent = root

    local title = Instance.new("TextLabel")
    title.Name = "Title"
    title.Size = UDim2.new(1, 0, 0.54, 0)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.GothamBold
    title.TextSize = meta.isBoss and 13 or 11
    title.TextColor3 = meta.isBoss and Color3.fromRGB(251, 191, 36) or Color3.fromRGB(52, 211, 153)
    title.TextStrokeTransparency = 0.25
    title.Text = (meta.isBoss and "[BOSS] " or "") .. (meta.level and ("LV." .. meta.level .. " ") or "") .. meta.name
    title.Parent = bb

    local sub = Instance.new("TextLabel")
    sub.Name = "Sub"
    sub.Position = UDim2.new(0, 0, 0.52, 0)
    sub.Size = UDim2.new(1, 0, 0.48, 0)
    sub.BackgroundTransparency = 1
    sub.Font = Enum.Font.GothamMedium
    sub.TextSize = 10
    sub.TextColor3 = Color3.fromRGB(226, 232, 240)
    sub.TextStrokeTransparency = 0.35
    sub.Text = string.format("%d/%d", math.floor(hum.Health), math.floor(hum.MaxHealth))
    sub.Parent = bb

    local hl = nil
    if Config.espHighlight then
        hl = Instance.new("Highlight")
        hl.Name = "MonicaMobHL"
        hl.Adornee = model
        hl.FillColor = meta.isBoss and Color3.fromRGB(245, 158, 11) or Color3.fromRGB(34, 197, 94)
        hl.FillTransparency = 0.72
        hl.OutlineColor = meta.isBoss and Color3.fromRGB(253, 224, 71) or Color3.fromRGB(167, 243, 208)
        hl.OutlineTransparency = 0.15
        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        hl.Parent = model
    end

    State.espEntries[model] = {
        billboard = bb,
        title = title,
        sub = sub,
        highlight = hl,
        root = root,
        hum = hum,
    }
end

local function refreshAllMobEsp()
    for m, _ in pairs(State.espEntries) do
        destroyMobEsp(m)
    end
    if not (Config.espMobs or Config.espBoss) then return end
    local mobsFolder = workspace:FindFirstChild("Mobs")
    if not mobsFolder then return end
    for _, ch in ipairs(mobsFolder:GetChildren()) do
        attachMobEsp(ch)
    end
end

local function clearMaterialEsp()
    for obj, bb in pairs(State.matEntries) do
        if bb then pcall(function() bb:Destroy() end) end
        State.matEntries[obj] = nil
    end
end

local function refreshMaterialEsp()
    clearMaterialEsp()
    if not Config.espMaterials then return end
    local mats = workspace:FindFirstChild("Materials")
    if not mats then return end
    for _, item in ipairs(mats:GetChildren()) do
        local part = item:IsA("BasePart") and item or item:FindFirstChildWhichIsA("BasePart", true)
        if part then
            local bb = Instance.new("BillboardGui")
            bb.Name = "MonicaMatEsp"
            bb.Adornee = part
            bb.Size = UDim2.fromOffset(125, 22)
            bb.StudsOffset = Vector3.new(0, 2.2, 0)
            bb.AlwaysOnTop = true
            bb.MaxDistance = 600
            bb.Parent = part

            local lbl = Instance.new("TextLabel")
            lbl.Size = UDim2.fromScale(1, 1)
            lbl.BackgroundTransparency = 1
            lbl.Font = Enum.Font.GothamBold
            lbl.TextSize = 11
            lbl.TextColor3 = Color3.fromRGB(96, 165, 250)
            lbl.TextStrokeTransparency = 0.3
            lbl.Text = cleanMobName(item.Name)
            lbl.Parent = bb

            State.matEntries[item] = bb
        end
    end
end

local function bindWorkspaceMobWatchers()
    local function hookMobsFolder(folder)
        if not folder then return end
        for _, ch in ipairs(folder:GetChildren()) do
            attachMobEsp(ch)
        end
        trackConn(folder.ChildAdded:Connect(function(ch)
            if State.unloaded then return end
            task.defer(function()
                if not State.unloaded then attachMobEsp(ch) end
            end)
        end))
        trackConn(folder.ChildRemoved:Connect(function(ch)
            destroyMobEsp(ch)
            if State.currentTarget == ch then State.currentTarget = nil end
        end))
    end

    local mobs = workspace:FindFirstChild("Mobs")
    if mobs then
        hookMobsFolder(mobs)
    else
        trackConn(workspace.ChildAdded:Connect(function(ch)
            if not State.unloaded and ch.Name == "Mobs" then hookMobsFolder(ch) end
        end))
    end
end

local function updateEspLabels()
    local _, pRoot = getCharRootHum()
    local pPos = pRoot and pRoot.Position
    for model, entry in pairs(State.espEntries) do
        if not model.Parent or not entry.hum or entry.hum.Health <= 0 or not entry.root or not entry.root.Parent then
            destroyMobEsp(model)
        else
            local meta = resolveMobMeta(model, false)
            if (meta.isBoss and not Config.espBoss) or (not meta.isBoss and not Config.espMobs) then
                destroyMobEsp(model)
            else
                entry.title.TextColor3 = meta.isBoss and Color3.fromRGB(251, 191, 36) or Color3.fromRGB(52, 211, 153)
                entry.title.Text = (meta.isBoss and "[BOSS] " or "") .. (meta.level and ("LV." .. meta.level .. " ") or "") .. meta.name
                local distStr = pPos and string.format(" | %.0fm", (entry.root.Position - pPos).Magnitude) or ""
                entry.sub.Text = string.format("%d/%d%s", math.floor(entry.hum.Health), math.floor(entry.hum.MaxHealth), distStr)
            end
        end
    end
end

-- =========================================================================
-- 3. SAFE NOCLIP, SAFE SURFACE RECOVERY, SPEED ASSIST & FLY
-- =========================================================================
local function isNoclipNeeded()
    if Config.noclip or Config.fly then return true end
    if (Config.autoFarm or State.goFieldActive or State.goBossPadActive or State.goBossDoorActive or State.goShopActive) and (Config.moveMode == "FlyNoclip" or Config.hitPosMode == "Underground") then
        return true
    end
    if State.bossSkillActive or State.surfacingTargetY then return true end
    if Config.autoFarm and Config.gomQuai and Config.gomMode == "AggroLure" then
        return true
    end
    if State.goShopActive then return true end
    return false
end

local function restoreCollision(char)
    if not char then return end
    for _, name in ipairs({ "HumanoidRootPart", "UpperTorso", "LowerTorso", "Torso", "Head" }) do
        local p = char:FindFirstChild(name)
        if p and p:IsA("BasePart") then
            p.CanCollide = true
        end
    end
end

local function surfaceAboveGround(char, root, instant)
    State.activeSupineCF = nil
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then hum.AutoRotate = true end
    if not root then
        State.wasSubmerged = false
        State.surfacingTargetY = nil
        return
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { char }
    local hit = workspace:Raycast(root.Position + Vector3.new(0, 24, 0), Vector3.new(0, -40, 0), params)
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    local targetY = root.Position.Y
    if hit then
        local safeY = hit.Position.Y + 3.8
        targetY = (root.Position.Y < safeY - 0.5) and safeY or root.Position.Y
    else
        targetY = root.Position.Y + Config.underDepth + 2.0
    end
    local rise = targetY - root.Position.Y
    local instantCap = (getCurrentFloorNum() >= 2 and Config.safeFloor2Cap) and 0.75 or 3.5
    if instant or rise <= instantCap then
        State.surfacingTargetY = nil
        if rise > 0.05 then
            root.CFrame = CFrame.new(root.Position.X, targetY, root.Position.Z)
        end
    else
        State.surfacingTargetY = targetY
    end
    State.wasSubmerged = false
end

-- =========================================================================
-- 3B. POTATO GRAPHICS (XAM BE TONG) & ANDROID BATTERY SAVER
-- =========================================================================
local POTATO_GROUND_COL  = Color3.fromRGB(164, 164, 168)
local POTATO_WALL_COL    = Color3.fromRGB(134, 134, 138)
local POTATO_MOB_COL     = Color3.fromRGB(110, 110, 116)
local POTATO_TERRAIN_COL = Color3.fromRGB(154, 154, 158)
local POTATO_FOG_COL     = Color3.fromRGB(168, 168, 172)

local TERRAIN_MAT_NAMES = {
    "Grass", "LeafyGrass", "Ground", "Mud", "Sand", "Rock", "Slate",
    "Concrete", "Brick", "Cobblestone", "Snow", "Ice", "Glacier",
    "Sandstone", "Limestone", "Basalt", "CrackedLava", "Salt",
    "Pavement", "WoodPlanks", "Asphalt",
}

local function applyFpsCap(resetDefault)
    if not fn_setfpscap then return false end
    local preset = FPS_CAP_PRESETS[Config.fpsCapIdx] or FPS_CAP_PRESETS[1]
    local targetCap = resetDefault and 0 or (preset.cap or 0)
    pcall(fn_setfpscap, targetCap)
    return true
end

local function apply3DRenderState(forceOn)
    local enabled = (forceOn == true) or (not Config.afkNo3D) or State.unloaded
    pcall(function() RunService:Set3dRenderingEnabled(enabled) end)
end

local function applyAudioMute(muted)
    if not State.gfxOrig then State.gfxOrig = {} end
    pcall(function()
        local gs = UserSettings():GetService("UserGameSettings")
        if gs then
            if muted then
                if State.gfxOrig.masterVol == nil then
                    State.gfxOrig.masterVol = gs.MasterVolume
                end
                gs.MasterVolume = 0
            elseif State.gfxOrig.masterVol ~= nil then
                gs.MasterVolume = State.gfxOrig.masterVol
            end
        end
    end)
    pcall(function()
        local ss = game:GetService("SoundService")
        if ss then
            for _, s in ipairs(ss:GetDescendants()) do
                if s:IsA("Sound") then
                    if muted then
                        if s:GetAttribute("MonicaOrigVol") == nil then
                            s:SetAttribute("MonicaOrigVol", s.Volume)
                        end
                        s.Volume = 0
                    else
                        local ov = s:GetAttribute("MonicaOrigVol")
                        if ov ~= nil then s.Volume = ov end
                    end
                end
            end
        end
    end)
end

local function isPotatoDangerPart(inst)
    if not inst or not inst.Parent then return false end
    local ok, has = pcall(function() return CollectionService:HasTag(inst, "SBODanger") end)
    return ok and has == true
end

local function isFoliageClutter(inst)
    if not inst or not inst:IsA("BasePart") or inst.CanCollide then return false end
    local okTag, hasWind = pcall(function() return CollectionService:HasTag(inst, "WindShake") end)
    if okTag and hasWind then return true end
    local nm = string.lower(inst.Name)
    for _, kw in ipairs({
        "leaf", "leaves", "grass", "bush", "fern", "flower", "vine",
        "petal", "snow", "cloud", "fish", "moss", "shrub", "twig", "weed",
    }) do
        if string.find(nm, kw, 1, true) then return true end
    end
    local p = inst.Parent
    local depth = 0
    while p and p ~= workspace and depth < 5 do
        local pn = string.lower(p.Name)
        if string.find(pn, "decoration", 1, true) or string.find(pn, "nature", 1, true) or string.find(pn, "foliage", 1, true) or string.find(pn, "river", 1, true) then
            return true
        end
        p = p.Parent
        depth = depth + 1
    end
    return false
end

local function buildPotatoCtx()
    local cam = workspace.CurrentCamera
    return {
        lpChar = LocalPlayer.Character,
        hbGuis = cam and cam:FindFirstChild("HBGuis"),
        mobsFolder = workspace:FindFirstChild("Mobs"),
        matsFolder = workspace:FindFirstChild("Materials"),
        wpsFolder = workspace:FindFirstChild("Waypoints"),
        interFolder = workspace:FindFirstChild("Interactions"),
        qgFolder = workspace:FindFirstChild("QuestGivers"),
        npcFolder = workspace:FindFirstChild("NPCSpawns"),
        tpPads = workspace:FindFirstChild("TeleportPads"),
    }
end

local function processPotatoObj(inst, ctx)
    if not inst or not inst.Parent then return false end
    local nm = inst.Name
    if nm == "MonicaMobEsp" or nm == "MonicaMatEsp" or nm == "MonicaMobHL" then
        return false
    end
    if ctx.hbGuis and (inst == ctx.hbGuis or inst:IsDescendantOf(ctx.hbGuis)) then
        return false
    end
    if State.uiSg and (inst == State.uiSg or inst:IsDescendantOf(State.uiSg)) then
        return false
    end

    -- Post-processing & Atmosphere / Clouds (Lighting & Camera)
    if inst:IsA("BloomEffect") or inst:IsA("BlurEffect") or inst:IsA("ColorCorrectionEffect")
        or inst:IsA("DepthOfFieldEffect") or inst:IsA("SunRaysEffect")
        or inst:IsA("Atmosphere") or inst:IsA("Clouds") then
        inst.Enabled = false
        return true
    elseif inst:IsA("Sky") then
        pcall(function()
            inst.CelestialBodiesShown = false
            inst.StarCount = 0
        end)
        return true
    end

    -- Heavy Effects & Dynamic Lights (keep instances intact so Boss watchers still fire)
    if inst:IsA("ParticleEmitter") or inst:IsA("Trail") or inst:IsA("Beam")
        or inst:IsA("Fire") or inst:IsA("Smoke") or inst:IsA("Sparkles") then
        inst.Enabled = false
        return true
    elseif inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
        inst.Enabled = false
        pcall(function() inst.Shadows = false end)
        return true
    elseif inst:IsA("Highlight") then
        inst.Enabled = false
        return true
    elseif inst:IsA("Explosion") then
        pcall(function() inst.Visible = false end)
        return true
    end

    local inOwnChar = ctx.lpChar and inst:IsDescendantOf(ctx.lpChar)
    local inKeepVisual = (ctx.matsFolder and inst:IsDescendantOf(ctx.matsFolder))
        or (ctx.wpsFolder and inst:IsDescendantOf(ctx.wpsFolder))
        or (ctx.interFolder and inst:IsDescendantOf(ctx.interFolder))
        or (ctx.qgFolder and inst:IsDescendantOf(ctx.qgFolder))
        or (ctx.npcFolder and inst:IsDescendantOf(ctx.npcFolder))
        or (ctx.tpPads and inst:IsDescendantOf(ctx.tpPads))

    if inst:IsA("SurfaceAppearance") then
        if not inOwnChar and not inKeepVisual then
            pcall(function() inst:Destroy() end)
            return true
        end
        return false
    elseif inst:IsA("Decal") or inst:IsA("Texture") then
        if not inOwnChar and not inKeepVisual and not isPotatoDangerPart(inst.Parent) then
            inst.Transparency = 1
            return true
        end
        return false
    elseif inst:IsA("SpecialMesh") then
        if not inOwnChar and not inKeepVisual then
            pcall(function() inst.TextureId = "" end)
            return true
        end
        return false
    end

    if not inst:IsA("BasePart") or inst:IsA("Terrain") then
        return false
    end
    if isPotatoDangerPart(inst) then
        inst.CastShadow = false
        return true
    end

    inst.CastShadow = false
    inst.Reflectance = 0

    if inOwnChar then
        if inst.Transparency < 0.95 then
            inst.Material = Enum.Material.SmoothPlastic
        end
        return true
    end

    -- Other player hiding / low-shader handling
    local topModel = inst:FindFirstAncestorOfClass("Model")
    local otherPlr = topModel and Players:GetPlayerFromCharacter(topModel)
    if otherPlr and otherPlr ~= LocalPlayer then
        if Config.hidePlayers then
            inst.Transparency = 1
        elseif inst.Transparency < 0.95 then
            inst.Material = Enum.Material.SmoothPlastic
        end
        return true
    end

    if inKeepVisual then
        if inst.Transparency < 0.95 then
            inst.Material = Enum.Material.SmoothPlastic
        end
        return true
    end

    if inst.Transparency >= 0.95 then
        return true
    end

    local inMobs = ctx.mobsFolder and inst:IsDescendantOf(ctx.mobsFolder)
    if not inMobs and Config.hideFoliage and isFoliageClutter(inst) then
        inst.Transparency = 1
        return true
    end

    inst.Material = Enum.Material.SmoothPlastic
    if inst:IsA("UnionOperation") then
        pcall(function() inst.UsePartColor = true end)
    elseif inst:IsA("MeshPart") then
        pcall(function() inst.TextureID = "" end)
    end

    if inMobs then
        inst.Color = POTATO_MOB_COL
    else
        local sz = inst.Size
        local isFlatGround = (sz.Y <= 14) and (sz.X >= 18 or sz.Z >= 18)
        inst.Color = isFlatGround and POTATO_GROUND_COL or POTATO_WALL_COL
    end
    return true
end

local function enforcePotatoLighting()
    if not Config.potatoMode then return end
    if Lighting.GlobalShadows ~= false then Lighting.GlobalShadows = false end
    if Lighting.Brightness ~= 1.6 then Lighting.Brightness = 1.6 end
    if Lighting.FogStart ~= 320 then Lighting.FogStart = 320 end
    if Lighting.FogEnd ~= 1350 then Lighting.FogEnd = 1350 end
    if Lighting.FogColor ~= POTATO_FOG_COL then Lighting.FogColor = POTATO_FOG_COL end
    if Lighting.OutdoorAmbient ~= POTATO_GROUND_COL then Lighting.OutdoorAmbient = POTATO_GROUND_COL end
    if Lighting.Ambient ~= Color3.fromRGB(145, 145, 148) then
        Lighting.Ambient = Color3.fromRGB(145, 145, 148)
    end
    pcall(function()
        Lighting.EnvironmentDiffuseScale = 0
        Lighting.EnvironmentSpecularScale = 0
        Lighting.ShadowSoftness = 0
    end)
    if fn_sethiddenproperty then
        pcall(fn_sethiddenproperty, Lighting, "Technology", Enum.Technology.Voxel)
    end
    pcall(function()
        settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
    end)
    local terr = workspace.Terrain
    if terr then
        pcall(function()
            terr.WaterWaveSize = 0
            terr.WaterWaveSpeed = 0
            terr.WaterReflectance = 0
            terr.WaterTransparency = 1
        end)
        if fn_sethiddenproperty then
            pcall(fn_sethiddenproperty, terr, "Decoration", false)
        end
    end
end

local function captureOrigGfx()
    if State.gfxOrig and State.gfxOrig.captured then return end
    local orig = State.gfxOrig or {}
    orig.captured = true
    orig.globalShadows = Lighting.GlobalShadows
    orig.brightness = Lighting.Brightness
    orig.fogStart = Lighting.FogStart
    orig.fogEnd = Lighting.FogEnd
    orig.fogColor = Lighting.FogColor
    orig.outdoorAmbient = Lighting.OutdoorAmbient
    orig.ambient = Lighting.Ambient
    pcall(function()
        orig.envDiff = Lighting.EnvironmentDiffuseScale
        orig.envSpec = Lighting.EnvironmentSpecularScale
        orig.shadowSoft = Lighting.ShadowSoftness
    end)
    pcall(function() orig.quality = settings().Rendering.QualityLevel end)
    pcall(function()
        local ugs = UserSettings():GetService("UserGameSettings")
        orig.savedQuality = ugs.SavedQualityLevel
    end)

    orig.lightStates = {}
    for _, ch in ipairs(Lighting:GetChildren()) do
        if ch:IsA("PostEffect") or ch:IsA("Atmosphere") then
            orig.lightStates[ch] = ch.Enabled
        end
    end
    local cam = workspace.CurrentCamera
    if cam then
        for _, ch in ipairs(cam:GetChildren()) do
            if ch:IsA("PostEffect") then
                orig.lightStates[ch] = ch.Enabled
            end
        end
    end

    local terr = workspace.Terrain
    if terr then
        orig.waterWaveSize = terr.WaterWaveSize
        orig.waterWaveSpeed = terr.WaterWaveSpeed
        orig.waterReflectance = terr.WaterReflectance
        orig.waterTransparency = terr.WaterTransparency
        local clouds = terr:FindFirstChildOfClass("Clouds")
        if clouds then orig.cloudsEnabled = clouds.Enabled end
        orig.terrainColors = {}
        for _, mName in ipairs(TERRAIN_MAT_NAMES) do
            pcall(function()
                local mat = Enum.Material[mName]
                if mat then
                    orig.terrainColors[mName] = terr:GetMaterialColor(mat)
                end
            end)
        end
    end

    local ps = LocalPlayer:FindFirstChildOfClass("PlayerScripts")
    local wc = ps and ps:FindFirstChild("WindController")
    if wc and wc:IsA("LocalScript") then
        orig.windDisabled = wc.Disabled
    end

    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then
        orig.guiStates = {}
        for _, gName in ipairs({ "SBOVignette", "SAOWorldFX" }) do
            local sg = pg:FindFirstChild(gName)
            if sg and sg:IsA("ScreenGui") then
                orig.guiStates[sg] = sg.Enabled
            end
        end
    end

    State.gfxOrig = orig
end

local function enqueuePotatoItem(obj)
    if not Config.potatoMode or not obj then return end
    table.insert(State.gfxQueue, obj)
end

local function runPotatoWorldSweep(showToast)
    State.gfxEpoch = State.gfxEpoch + 1
    local myEpoch = State.gfxEpoch
    State.gfxQueue = {}
    State.gfxQueueHead = 1
    State.gfxLastSweep = os.clock()
    task.spawn(function()
        local ctx = buildPotatoCtx()
        local count = 0
        local list = workspace:GetDescendants()
        for i = 1, #list do
            if State.unloaded or not Config.potatoMode or State.gfxEpoch ~= myEpoch then return end
            if processPotatoObj(list[i], ctx) then
                count = count + 1
                State.gfxProcessed = State.gfxProcessed + 1
            end
            if i % 350 == 0 then
                task.wait()
                ctx = buildPotatoCtx()
            end
        end
        if showToast and Config.potatoMode and not State.unloaded then
            notify("Do Hoa", string.format("Xam Be Tong OK (%d doi tuong toi uu).", count), 2.5)
        end
    end)
end

local function stepPotatoLoop()
    if not Config.potatoMode or State.unloaded then return end
    local now = os.clock()
    if now - State.gfxLastEnforce >= 1.0 then
        State.gfxLastEnforce = now
        enforcePotatoLighting()
    end
    local q = State.gfxQueue
    local head = State.gfxQueueHead
    local len = #q
    if head <= len then
        local ctx = buildPotatoCtx()
        local limit = math.min(len, head + 79)
        for i = head, limit do
            if processPotatoObj(q[i], ctx) then
                State.gfxProcessed = State.gfxProcessed + 1
            end
            q[i] = nil
        end
        if limit >= len then
            State.gfxQueue = {}
            State.gfxQueueHead = 1
        else
            State.gfxQueueHead = limit + 1
        end
    end
end

local function applyPotatoMode()
    captureOrigGfx()
    State.gfxApplied = true
    State.gfxProcessed = 0
    State.gfxLastEnforce = 0

    if Config.fpsCapIdx == 1 and fn_setfpscap then
        Config.fpsCapIdx = 3 -- Default smooth + battery saver: 45 FPS
    end
    applyFpsCap(false)
    enforcePotatoLighting()

    pcall(function()
        settings().Rendering.MeshPartDetailLevel = Enum.MeshPartDetailLevel.Level01
        settings().Rendering.EditQualityLevel = Enum.QualityLevel.Level01
    end)
    pcall(function()
        UserSettings():GetService("UserGameSettings").SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1
    end)

    for _, ch in ipairs(Lighting:GetChildren()) do
        if ch:IsA("PostEffect") or ch:IsA("Atmosphere") then
            ch.Enabled = false
        elseif ch:IsA("Sky") then
            pcall(function()
                ch.CelestialBodiesShown = false
                ch.StarCount = 0
            end)
        end
    end

    local cam = workspace.CurrentCamera
    if cam then
        for _, ch in ipairs(cam:GetChildren()) do
            if ch:IsA("PostEffect") then ch.Enabled = false end
        end
        if not State.gfxCamConn then
            State.gfxCamConn = trackConn(cam.ChildAdded:Connect(function(ch)
                if Config.potatoMode and not State.unloaded and ch:IsA("PostEffect") then
                    ch.Enabled = false
                end
            end))
        end
    end

    local terr = workspace.Terrain
    if terr then
        local clouds = terr:FindFirstChildOfClass("Clouds")
        if clouds then clouds.Enabled = false end
        for _, mName in ipairs(TERRAIN_MAT_NAMES) do
            pcall(function()
                local mat = Enum.Material[mName]
                if mat then terr:SetMaterialColor(mat, POTATO_TERRAIN_COL) end
            end)
        end
    end

    local ps = LocalPlayer:FindFirstChildOfClass("PlayerScripts")
    local wc = ps and ps:FindFirstChild("WindController")
    if wc and wc:IsA("LocalScript") then
        pcall(function() wc.Disabled = true end)
    end

    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pg then
        for _, gName in ipairs({ "SBOVignette", "SAOWorldFX" }) do
            local sg = pg:FindFirstChild(gName)
            if sg and sg:IsA("ScreenGui") then sg.Enabled = false end
        end
    end

    if not State.gfxConn then
        State.gfxConn = trackConn(workspace.DescendantAdded:Connect(enqueuePotatoItem))
    end
    if not State.gfxLightConn then
        State.gfxLightConn = trackConn(Lighting.ChildAdded:Connect(function(ch)
            if not Config.potatoMode or State.unloaded then return end
            if ch:IsA("PostEffect") or ch:IsA("Atmosphere") then
                ch.Enabled = false
            elseif ch:IsA("Sky") then
                pcall(function() ch.CelestialBodiesShown = false; ch.StarCount = 0 end)
            end
        end))
    end

    runPotatoWorldSweep(true)
end

local function disablePotatoMode(silent)
    State.gfxEpoch = State.gfxEpoch + 1
    State.gfxQueue = {}
    State.gfxQueueHead = 1
    State.gfxApplied = false
    if State.gfxConn then pcall(function() State.gfxConn:Disconnect() end) State.gfxConn = nil end
    if State.gfxLightConn then pcall(function() State.gfxLightConn:Disconnect() end) State.gfxLightConn = nil end
    if State.gfxCamConn then pcall(function() State.gfxCamConn:Disconnect() end) State.gfxCamConn = nil end

    local orig = State.gfxOrig
    if orig and orig.captured then
        pcall(function()
            Lighting.GlobalShadows = orig.globalShadows
            Lighting.Brightness = orig.brightness
            Lighting.FogStart = orig.fogStart
            Lighting.FogEnd = orig.fogEnd
            Lighting.FogColor = orig.fogColor
            Lighting.OutdoorAmbient = orig.outdoorAmbient
            Lighting.Ambient = orig.ambient
            if orig.envDiff ~= nil then Lighting.EnvironmentDiffuseScale = orig.envDiff end
            if orig.envSpec ~= nil then Lighting.EnvironmentSpecularScale = orig.envSpec end
            if orig.shadowSoft ~= nil then Lighting.ShadowSoftness = orig.shadowSoft end
        end)
        if orig.quality then
            pcall(function() settings().Rendering.QualityLevel = orig.quality end)
        end
        if orig.savedQuality then
            pcall(function() UserSettings():GetService("UserGameSettings").SavedQualityLevel = orig.savedQuality end)
        end
        if orig.lightStates then
            for inst, en in pairs(orig.lightStates) do
                if inst and inst.Parent then pcall(function() inst.Enabled = en end) end
            end
        end
        local terr = workspace.Terrain
        if terr then
            pcall(function()
                terr.WaterWaveSize = orig.waterWaveSize or 0.15
                terr.WaterWaveSpeed = orig.waterWaveSpeed or 10
                terr.WaterReflectance = orig.waterReflectance or 1
                terr.WaterTransparency = orig.waterTransparency or 0.3
            end)
            if fn_sethiddenproperty then
                pcall(fn_sethiddenproperty, terr, "Decoration", true)
            end
            local clouds = terr:FindFirstChildOfClass("Clouds")
            if clouds and orig.cloudsEnabled ~= nil then clouds.Enabled = orig.cloudsEnabled end
            if orig.terrainColors then
                for mName, col in pairs(orig.terrainColors) do
                    pcall(function()
                        local mat = Enum.Material[mName]
                        if mat then terr:SetMaterialColor(mat, col) end
                    end)
                end
            end
        end
        local ps = LocalPlayer:FindFirstChildOfClass("PlayerScripts")
        local wc = ps and ps:FindFirstChild("WindController")
        if wc and wc:IsA("LocalScript") and orig.windDisabled ~= nil then
            pcall(function() wc.Disabled = orig.windDisabled end)
        end
        if orig.guiStates then
            for sg, en in pairs(orig.guiStates) do
                if sg and sg.Parent then sg.Enabled = en end
            end
        end
    end

    if Config.fpsCapIdx == 3 and not silent then
        Config.fpsCapIdx = 1
        applyFpsCap(true)
    end
    if not silent then
        notify("Do Hoa", "Da khoi phuc Anh sang / Quality / FPS.", 2.6)
    end
end

local function refreshOtherPlayersVisibility()
    local ctx = buildPotatoCtx()
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            for _, d in ipairs(plr.Character:GetDescendants()) do
                if Config.hidePlayers then
                    if d:IsA("BasePart") then
                        d.Transparency = 1
                        d.CastShadow = false
                    elseif d:IsA("Decal") or d:IsA("Texture") then
                        d.Transparency = 1
                    elseif d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") or d:IsA("BillboardGui") then
                        d.Enabled = false
                    end
                elseif Config.potatoMode then
                    processPotatoObj(d, ctx)
                elseif d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
                    d.Transparency = 0
                elseif d:IsA("Decal") or d:IsA("BillboardGui") then
                    if d:IsA("BillboardGui") then d.Enabled = true else d.Transparency = 0 end
                end
            end
        end
    end
end

-- =========================================================================
-- 4. SAFE COMBAT & SKILLS
-- =========================================================================
local function findGuiButton(names)
    local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pgui then return nil end
    local devGui = pgui:FindFirstChild("DeviceGui")
    local mobile = devGui and devGui:FindFirstChild("Mobile")
    if mobile then
        for _, n in ipairs(names) do
            local btn = mobile:FindFirstChild(n)
            if btn then return btn end
        end
    end
    for _, n in ipairs(names) do
        local found = pgui:FindFirstChild(n, true)
        if found and (found:IsA("GuiButton") or found:IsA("ImageButton") or found:IsA("TextButton")) then
            return found
        end
    end
    return nil
end

local function isGuiVisibleOnScreen(inst)
    if not inst then return false end
    local sg = inst:FindFirstAncestorOfClass("ScreenGui")
    if sg and not sg.Enabled then return false end
    local cur = inst
    while cur and cur:IsA("GuiObject") do
        if not cur.Visible then return false end
        cur = cur.Parent
    end
    return true
end

local function makeMiniSignal()
    local list = {}
    local sig = {}
    function sig:Connect(fn)
        local entry = { fn = fn, active = true, once = false }
        if type(fn) == "function" then
            table.insert(list, entry)
        end
        return {
            Connected = true,
            Disconnect = function(c)
                entry.active = false
                c.Connected = false
            end,
        }
    end
    function sig:Once(fn)
        local entry = { fn = fn, active = true, once = true }
        if type(fn) == "function" then
            table.insert(list, entry)
        end
        return {
            Connected = true,
            Disconnect = function(c)
                entry.active = false
                c.Connected = false
            end,
        }
    end
    function sig:_fire(...)
        local snap = {}
        for _, e in ipairs(list) do
            if e.active then table.insert(snap, e) end
        end
        for _, e in ipairs(snap) do
            if e.active then
                if e.once then e.active = false end
                task.spawn(pcall, e.fn, ...)
            end
        end
    end
    return sig
end

local function makeTouchInputObj(btn, stateEnum)
    local cx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5
    local cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5
    local changedSig = makeMiniSignal()
    local destroySig = makeMiniSignal()
    local propSigs = {}
    local obj = {
        ClassName = "InputObject",
        Name = "InputObject",
        UserInputType = Enum.UserInputType.Touch,
        UserInputState = stateEnum,
        KeyCode = Enum.KeyCode.Unknown,
        Position = Vector3.new(cx, cy, 0),
        Delta = Vector3.zero,
        Changed = changedSig,
        Destroying = destroySig,
        GetPropertyChangedSignal = function(_, prop)
            local key = tostring(prop or "")
            if not propSigs[key] then
                propSigs[key] = makeMiniSignal()
            end
            return propSigs[key]
        end,
        IsA = function(_, cls)
            return cls == "InputObject" or cls == "Instance" or cls == "Object"
        end,
        GetAttribute = function() return nil end,
        SetAttribute = function() end,
        IsModifierKeyDown = function() return false end,
    }
    obj._emitState = function(newState)
        obj.UserInputState = newState
        changedSig:_fire("UserInputState")
        if propSigs["UserInputState"] then
            propSigs["UserInputState"]:_fire()
        end
    end
    return obj
end

local function hasSignalConns(sig)
    if not sig then return false end
    if fn_getconnections then
        local okC, conns = pcall(fn_getconnections, sig)
        if okC and type(conns) == "table" then
            for _, c in ipairs(conns) do
                if c and (c.Enabled == nil or c.Enabled) then
                    return true
                end
            end
            return false
        end
    end
    return fn_firesignal ~= nil
end

local function fireSignalWithConns(sig, ...)
    if not sig then return false, false end
    local args = table.pack(...)
    -- Zero-arg GUI signals are safe to dispatch natively via firesignal / c:Fire()
    if args.n == 0 then
        if fn_firesignal and pcall(fn_firesignal, sig) then
            return true, true
        end
        if fn_getconnections then
            local okC, conns = pcall(fn_getconnections, sig)
            if okC and type(conns) == "table" then
                local anyFired = false
                for _, c in ipairs(conns) do
                    if c and (c.Enabled == nil or c.Enabled) then
                        if type(c.Fire) == "function" then
                            task.spawn(pcall, c.Fire, c)
                            anyFired = true
                        elseif type(c.Function) == "function" then
                            task.spawn(pcall, c.Function)
                            anyFired = true
                        end
                    end
                end
                return anyFired, true
            end
        end
        return false, false
    end

    -- With fake Lua input tables, NEVER pass tables across native c:Fire / firesignal;
    -- invoke the Lua callback c.Function directly inside task.spawn(pcall, ...)
    if fn_getconnections then
        local okC, conns = pcall(fn_getconnections, sig)
        if okC and type(conns) == "table" then
            local anyFired = false
            for _, c in ipairs(conns) do
                if c and (c.Enabled == nil or c.Enabled) and type(c.Function) == "function" then
                    task.spawn(function(...)
                        local okCall, errCall = pcall(c.Function, ...)
                        if not okCall and errCall ~= nil then
                            State.skillLastErr = tostring(errCall)
                        end
                    end, table.unpack(args, 1, args.n))
                    anyFired = true
                end
            end
            return anyFired, true
        end
    end
    return false, false
end

local function triggerGuiButton(btn)
    if not isGuiVisibleOnScreen(btn) then return false end
    local fired = false
    for _, sigName in ipairs({ "MouseButton1Down", "Activated", "MouseButton1Click", "MouseButton1Up" }) do
        local okS, sig = pcall(function() return btn[sigName] end)
        if okS and sig then
            local did = fireSignalWithConns(sig)
            if did then fired = true end
        end
    end
    return fired
end

local function triggerRealAttack(hum)
    local atkBtn = findGuiButton({ "MobileAttackButton" })
    if triggerGuiButton(atkBtn) then
        return true
    end
    local char = LocalPlayer.Character
    if char then
        local tool = char:FindFirstChildOfClass("Tool")
        if tool then
            pcall(function() tool:Activate() end)
            return true
        end
    end
    if type(mouse1click) == "function" then
        pcall(mouse1click)
        return true
    end
    return false
end

local function ensureWeaponDrawn(char)
    local now = os.clock()
    if now - State.lastWeaponCheck < 2.5 then return end
    State.lastWeaponCheck = now
    local hasWeaponProp = char:FindFirstChild("Sword") or char:FindFirstChildOfClass("Tool")
    if not hasWeaponProp then
        for _, ch in ipairs(char:GetChildren()) do
            if ch:IsA("Model") and ch.Name ~= "Hair" and not string.find(ch.Name, "Hair", 1, true) then
                hasWeaponProp = ch
                break
            end
        end
    end
    if not hasWeaponProp then
        local eqBtn = findGuiButton({ "MobileEquipButton", "EquipButton" })
        if eqBtn then triggerGuiButton(eqBtn) end
    end
end

local function inspectSkillOrb(keyFrame, keyChar)
    if not isGuiVisibleOnScreen(keyFrame) then
        return false, "an"
    end
    -- 1. Live visible countdown text on KeyF is the most authoritative signal
    local sawKeyLabel = false
    for _, d in ipairs(keyFrame:GetDescendants()) do
        if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible and (d.TextTransparency or 0) < 0.95 then
            local txt = string.gsub(d.Text or "", "^%s*(.-)%s*$", "%1")
            if txt ~= "" then
                if string.upper(txt) == keyChar then
                    sawKeyLabel = true
                elseif string.match(txt, "^%d+%.?%d*s?$") then
                    local num = tonumber((string.gsub(txt, "s$", "")))
                    if num and num > 0 then
                        return false, txt
                    end
                end
            end
        end
    end
    -- If the orb clearly displays its ready letter ("F") with no countdown number, it is ready!
    if sawKeyLabel then
        return true, "ready"
    end

    -- 2. Fallback: inspect SBO_SkillPipeline.CD JSON safely (handles both epoch/clock timestamps and durations)
    local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    local pipe = pgui and pgui:FindFirstChild("SBO_SkillPipeline")
    local cdVal = pipe and pipe:FindFirstChild("CD")
    if cdVal and cdVal:IsA("StringValue") then
        local raw = cdVal.Value
        if raw ~= State.lastCdRaw then
            State.lastCdRaw = raw
            State.lastCdChangedAt = os.clock()
            if raw ~= "" and raw ~= "{}" then
                local okJ, tbl = pcall(function()
                    return game:GetService("HttpService"):JSONDecode(raw)
                end)
                State.lastCdTbl = (okJ and type(tbl) == "table") and tbl or nil
            else
                State.lastCdTbl = nil
            end
        end
        if State.lastCdTbl then
            local entry = State.lastCdTbl[keyChar] or State.lastCdTbl["Key" .. keyChar] or State.lastCdTbl[string.lower(keyChar)]
            if type(entry) == "number" and entry > 0 then
                local rem = 0
                if entry > 1e9 then
                    local okT, srvNow = pcall(function() return workspace:GetServerTimeNow() end)
                    rem = entry - ((okT and type(srvNow) == "number") and srvNow or os.time())
                elseif entry > 300 then
                    rem = entry - os.clock()
                else
                    rem = entry - (os.clock() - (State.lastCdChangedAt or 0))
                end
                if rem > 0.05 then
                    return false, string.format("%.1fs", rem)
                end
            end
        end
    end
    return true, "ready"
end

-- Fire ONE clean tap signal path only (avoid overlapping multi-signal storms)
local function fireGuiTapOnly(btn)
    if not isGuiVisibleOnScreen(btn) then return false end
    local okClick, clickSig = pcall(function() return btn.MouseButton1Click end)
    if okClick and hasSignalConns(clickSig) then
        State.skillPressPendingUntil = os.clock() + 0.08
        return (fireSignalWithConns(clickSig))
    end
    local okDown, downSig = pcall(function() return btn.MouseButton1Down end)
    if okDown and hasSignalConns(downSig) then
        State.skillPressPendingUntil = os.clock() + 0.09
        local fired = fireSignalWithConns(downSig)
        local okUp, upSig = pcall(function() return btn.MouseButton1Up end)
        if okUp and upSig then
            task.delay(0.04, function()
                if State.unloaded then return end
                pcall(fireSignalWithConns, upSig)
            end)
        end
        return fired
    end
    local okAct, actSig = pcall(function() return btn.Activated end)
    if okAct and hasSignalConns(actSig) then
        local sharedInp = makeTouchInputObj(btn, Enum.UserInputState.End)
        State.skillPressPendingUntil = os.clock() + 0.08
        return (fireSignalWithConns(actSig, sharedInp, 0))
    end
    local okTouch, touchSig = pcall(function() return btn.TouchTap end)
    if okTouch and hasSignalConns(touchSig) then
        local cx = btn.AbsolutePosition.X + btn.AbsoluteSize.X * 0.5
        local cy = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y * 0.5
        State.skillPressPendingUntil = os.clock() + 0.08
        return (fireSignalWithConns(touchSig, { Vector2.new(cx, cy) }, false))
    end
    return false
end

-- Clean up ONLY our own fake input table reference if a HitPad/KeyF closure kept it
local function releaseStuckInputRef(btn, inputObj)
    if not (btn and inputObj and fn_getconnections and fn_getupvalues) then return end
    local okB, begSig = pcall(function() return btn.InputBegan end)
    if not okB or not begSig then return end
    local okC, conns = pcall(fn_getconnections, begSig)
    if not okC or type(conns) ~= "table" then return end

    local seenFn, seenTbl = {}, {}
    local function scrubFn(fn, depth)
        if type(fn) ~= "function" or seenFn[fn] or depth > 2 then return end
        seenFn[fn] = true
        local okU, ups = pcall(fn_getupvalues, fn)
        if not okU or type(ups) ~= "table" then return end
        for idx, val in pairs(ups) do
            if rawequal(val, inputObj) then
                if fn_setupvalue then
                    pcall(fn_setupvalue, fn, idx, nil)
                end
            elseif type(val) == "table" and not seenTbl[val] then
                seenTbl[val] = true
                if rawget(val, inputObj) ~= nil then
                    pcall(rawset, val, inputObj, nil)
                end
                local arrIdx = nil
                for k, tv in pairs(val) do
                    if rawequal(tv, inputObj) then
                        if type(k) == "number" then
                            arrIdx = k
                        else
                            pcall(rawset, val, k, nil)
                        end
                    end
                end
                if arrIdx then
                    pcall(table.remove, val, arrIdx)
                end
            elseif type(val) == "function" then
                scrubFn(val, depth + 1)
            end
        end
    end

    for _, c in ipairs(conns) do
        if c and type(c.Function) == "function" then
            scrubFn(c.Function, 0)
        end
    end
end

-- Safe once-per-session skill diagnostics (NEVER touches UserInputService.getconnections)
local function dumpSkillDiagnosticOnce(keyF, reason)
    if State.skillDumped then return end
    State.skillDumped = true
    if not fn_writefile then return end
    task.spawn(function()
        pcall(function()
            local lines = {
                "=== SBO:R Skill F Diagnostic ===",
                "Reason: " .. tostring(reason),
                "LastErr: " .. tostring(State.skillLastErr),
                "ConfirmedMethod: " .. tostring(State.skillConfirmedMethod) .. " | CurrentMethod: " .. tostring(State.skillMethodIdx),
            }
            local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
            local pipe = pgui and pgui:FindFirstChild("SBO_SkillPipeline")
            local cdVal = pipe and pipe:FindFirstChild("CD")
            table.insert(lines, "CD.Value: " .. tostring(cdVal and cdVal.Value))
            for _, attr in ipairs({ "SkillSlot_G", "SkillSlot_T", "CritClass", "Guarding" }) do
                table.insert(lines, "LP.Attr." .. attr .. ": " .. tostring(LocalPlayer:GetAttribute(attr)))
            end
            local char = LocalPlayer.Character
            if char then
                for _, attr in ipairs({ "PostMotionUntil", "CombatUntil", "Attacking" }) do
                    local v = char:GetAttribute(attr)
                    if v ~= nil then
                        table.insert(lines, "Char.Attr." .. attr .. ": " .. tostring(v))
                    end
                end
                local hum = char:FindFirstChildOfClass("Humanoid")
                if hum then
                    local tracks = {}
                    for _, tr in ipairs(hum:GetPlayingAnimationTracks()) do
                        table.insert(tracks, string.format("%s(%.2f/%.2f)", tr.Name, tr.TimePosition, tr.Length))
                    end
                    table.insert(lines, "PlayingAnims: " .. table.concat(tracks, ", "))
                end
            end

            local function inspectBtn(label, b)
                if not b then return end
                table.insert(lines, string.format("-- %s (%s) Vis=%s --", label, b.ClassName, tostring(isGuiVisibleOnScreen(b))))
                for _, sName in ipairs({ "MouseButton1Click", "MouseButton1Down", "MouseButton1Up", "Activated", "TouchTap", "InputBegan", "InputEnded" }) do
                    local okS, s = pcall(function() return b[sName] end)
                    if okS and s and fn_getconnections then
                        local okC, conns = pcall(fn_getconnections, s)
                        if okC and type(conns) == "table" and #conns > 0 then
                            table.insert(lines, "  Signal " .. sName .. ": " .. #conns .. " conn(s)")
                            if sName == "InputBegan" and fn_getupvalues then
                                for ci, c in ipairs(conns) do
                                    if type(c.Function) == "function" then
                                        local okU, ups = pcall(fn_getupvalues, c.Function)
                                        if okU and type(ups) == "table" then
                                            local uParts = {}
                                            for k, v in pairs(ups) do
                                                table.insert(uParts, tostring(k) .. "=" .. typeof(v) .. "(" .. string.sub(tostring(v), 1, 28) .. ")")
                                            end
                                            table.insert(lines, "    Upvals[" .. ci .. "]: " .. table.concat(uParts, ", "))
                                        end
                                        if fn_getconstants then
                                            local okK, ks = pcall(fn_getconstants, c.Function)
                                            if okK and type(ks) == "table" then
                                                local kParts = {}
                                                for k, v in pairs(ks) do
                                                    if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then
                                                        table.insert(kParts, tostring(k) .. "=" .. tostring(v))
                                                    end
                                                end
                                                table.insert(lines, "    Consts[" .. ci .. "]: " .. table.concat(kParts, ", "))
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if keyF then
                inspectBtn("KeyF", keyF)
                inspectBtn("HitPad", keyF:FindFirstChild("HitPad"))
                inspectBtn("Body", keyF:FindFirstChild("Body"))
            end

            local chud = pgui and pgui:FindFirstChild("CombatHUD")
            local sb = chud and chud:FindFirstChild("SkillBar")
            if sb and fn_decompile then
                local okD, src = pcall(fn_decompile, sb)
                table.insert(lines, "-- Decompiled CombatHUD.SkillBar (" .. tostring(okD) .. ") --")
                table.insert(lines, okD and tostring(src) or tostring(src))
            end

            if fn_isfolder and fn_makefolder and not fn_isfolder("AI_GameDump") then
                fn_makefolder("AI_GameDump")
            end
            fn_writefile("AI_GameDump/sbor_skill_debug.txt", table.concat(lines, "\n"))
        end)
    end)
end

-- Fire clean paired Touch InputBegan -> delayed SAME-object InputEnded + safe ref cleanup
local function fireGuiPairedTouch(btn)
    if not isGuiVisibleOnScreen(btn) then return false end
    local okBeg, begSig = pcall(function() return btn.InputBegan end)
    if not (okBeg and hasSignalConns(begSig)) then
        return fireGuiTapOnly(btn)
    end

    local sharedInp = makeTouchInputObj(btn, Enum.UserInputState.Begin)
    State.skillPressPendingUntil = os.clock() + 0.14
    local fired = fireSignalWithConns(begSig, sharedInp, false)
    if not fired then
        State.skillPressPendingUntil = 0
        return false
    end

    task.delay(0.06, function()
        if State.unloaded then return end
        pcall(function()
            if sharedInp._emitState then
                sharedInp._emitState(Enum.UserInputState.End)
            else
                sharedInp.UserInputState = Enum.UserInputState.End
            end
            local okE, eSig = pcall(function() return btn.InputEnded end)
            if okE and eSig then
                fireSignalWithConns(eSig, sharedInp, false)
            end
            local par = btn.Parent
            if par and par:IsA("GuiObject") then
                local okPE, peSig = pcall(function() return par.InputEnded end)
                if okPE and peSig and hasSignalConns(peSig) then
                    fireSignalWithConns(peSig, sharedInp, false)
                end
            end
            local okU, uSig = pcall(function() return btn.MouseButton1Up end)
            if okU and uSig and hasSignalConns(uSig) then
                fireSignalWithConns(uSig)
            end
            releaseStuckInputRef(btn, sharedInp)
            if par and par:IsA("GuiObject") then
                releaseStuckInputRef(par, sharedInp)
            end
        end)
    end)
    return true
end

-- Button-only skill triggers (M1..M4); NEVER touches UserInputService getconnections
local function triggerSkillOrb(keyFrame, methodIdx)
    if not isGuiVisibleOnScreen(keyFrame) then return false end
    local pad = keyFrame:FindFirstChild("HitPad")
    if methodIdx == 1 then
        return (pad and fireGuiTapOnly(pad)) or false
    elseif methodIdx == 2 then
        return fireGuiTapOnly(keyFrame)
    elseif methodIdx == 3 then
        return (pad and fireGuiPairedTouch(pad)) or false
    else
        return fireGuiPairedTouch(keyFrame)
    end
end

local function isCharReadyForSkill()
    local now = os.clock()
    if (now - State.lastAttackTime) < 0.72 then
        return false
    end
    local char = LocalPlayer.Character
    if char then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then
            for _, tr in ipairs(hum:GetPlayingAnimationTracks()) do
                local n = tr.Name
                if n == "One" or n == "Two" or n == "Three" or n == "Four" or n == "Five" then
                    if tr.IsPlaying and tr.TimePosition < (tr.Length * 0.85) then
                        return false
                    end
                end
            end
        end
    end
    return true
end

local function triggerSkillSafe()
    local now = os.clock()
    if now - State.lastSkillPoll < 0.16 then
        return false
    end
    State.lastSkillPoll = now
    if now < State.skillPressPendingUntil or now < State.skillBackoffUntil then
        State.skillWaitingM1 = false
        return false
    end

    local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    local bar = pgui and pgui:FindFirstChild("SkillBarGui")
    local orbs = bar and bar:FindFirstChild("SkillOrbs")
    if orbs then
        local keyF = orbs:FindFirstChild("KeyF")
        if keyF then
            local readyF, detailF = inspectSkillOrb(keyF, "F")
            if not readyF then
                State.skillWaitingM1 = false
                State.skillPauseM1Until = 0
                if detailF ~= "an" then
                    -- Cooldown confirmed: lock in the working button method
                    if State.lastSkillFiredTime > 0 and (now - State.lastSkillFiredTime) <= 2.5 then
                        State.skillConfirmedMethod = State.skillMethodIdx
                    end
                    State.skillFailCount = 0
                    State.skillBackoffUntil = 0
                end
            elseif now - State.lastSkillTime >= 0.85 then
                -- Hold M1 briefly (only on early attempts) so F lands cleanly between sword swings
                if State.skillFailCount < 2 and not isCharReadyForSkill() then
                    if now >= State.skillPauseM1Until then
                        -- Start a fresh bounded M1 pause window (max 0.80s wait)
                        if (now - State.skillPauseM1Until) > 0.25 then
                            State.skillPauseM1Until = now + 0.80
                            State.skillWaitingM1 = true
                            return false
                        end
                    else
                        State.skillWaitingM1 = true
                        return false
                    end
                end
                State.skillWaitingM1 = false

                -- Rotate among button methods M1..M4 if previous attempt did not trigger cooldown
                if State.lastSkillFiredTime > 0 and (now - State.lastSkillFiredTime) >= 0.80 and (now - State.lastSkillFiredTime) <= 3.5 then
                    State.skillFailCount = State.skillFailCount + 1
                    if State.skillFailCount >= 2 then
                        State.skillConfirmedMethod = nil
                        State.skillMethodIdx = (State.skillMethodIdx % 4) + 1
                    end
                    if State.skillFailCount == 3 then
                        dumpSkillDiagnosticOnce(keyF, "Press retry #3 still ready")
                    end
                    if State.skillFailCount >= 5 then
                        State.skillBackoffUntil = now + 2.0
                        State.skillPauseM1Until = 0
                        State.skillFailCount = 0
                        return false
                    end
                end

                State.lastSkillTime = now
                local startM = State.skillConfirmedMethod or State.skillMethodIdx
                if startM < 1 or startM > 4 then startM = 1 end
                for step = 0, 3 do
                    local m = ((startM - 1 + step) % 4) + 1
                    if triggerSkillOrb(keyF, m) then
                        State.skillMethodIdx = m
                        State.lastSkillFiredTime = now
                        State.skillPauseM1Until = now + 0.30
                        State.lastAttackTime = math.max(State.lastAttackTime, now + 0.25)
                        return true
                    end
                end
            end
        end
        -- Optional secondary slots G/T if actually equipped and ready (tap-only safe)
        for _, slot in ipairs({ { name = "KeyG", key = "G", attr = "SkillSlot_G" }, { name = "KeyT", key = "T", attr = "SkillSlot_T" } }) do
            local eq = LocalPlayer:GetAttribute(slot.attr)
            if type(eq) == "string" and eq ~= "" and eq ~= "none" then
                local kf = orbs:FindFirstChild(slot.name)
                local lastT = State.lastSkillBySlot[slot.name] or 0
                if kf and (now - lastT >= 1.10) and inspectSkillOrb(kf, slot.key) then
                    State.lastSkillBySlot[slot.name] = now
                    local pad = kf:FindFirstChild("HitPad")
                    if (pad and fireGuiTapOnly(pad)) or fireGuiTapOnly(kf) then
                        State.lastSkillFiredTime = now
                        State.skillPauseM1Until = math.max(State.skillPauseM1Until, now + 0.25)
                        return true
                    end
                end
            end
        end
        return false
    end

    -- Legacy fallback only if SkillOrbs doesn't exist
    if now - State.lastSkillTime < 2.5 then return false end
    local skillBtn = findGuiButton({ "MobileSkillButton", "SkillButton" })
    if skillBtn and triggerGuiButton(skillBtn) then
        State.lastSkillTime = now
        State.lastSkillFiredTime = now
        return true
    end
    return false
end

-- =========================================================================
-- 5. WAYPOINTS, BOSS SCANNER & AUTO FARM ENGINE
-- =========================================================================
local function getWaypointPart(idx)
    local zones = workspace:FindFirstChild("Zones")
    local wz = zones and zones:FindFirstChild("WaypointZone" .. tostring(idx))
    if wz then
        local wp = wz:FindFirstChild("WaypointPart") or wz:FindFirstChildWhichIsA("BasePart")
        if wp then return wp end
    end
    local wpFolder = workspace:FindFirstChild("WaypointsTeleports")
    if wpFolder then
        local part = wpFolder:FindFirstChild("W" .. tostring(idx))
        if part and part:IsA("BasePart") then return part end
    end
    local wps = workspace:FindFirstChild("Waypoints")
    local wpModel = wps and wps:FindFirstChild(tostring(idx))
    if wpModel then
        return wpModel:FindFirstChild("SpawnLocation") or wpModel:FindFirstChildWhichIsA("BasePart")
    end
    return nil
end

local function getAvailableWaypointIndices()
    local list = {}
    for i = 0, 15 do
        if getWaypointPart(i) then
            table.insert(list, i)
        end
    end
    if #list == 0 then
        for i = 1, 10 do
            table.insert(list, i)
        end
    end
    return list
end

local function getValidWaypointIdx(preferField)
    local list = getAvailableWaypointIndices()
    for _, idx in ipairs(list) do
        if idx == Config.waypointIdx and getWaypointPart(idx) then
            return idx
        end
    end
    if preferField then
        for _, idx in ipairs(list) do
            if idx >= 1 then
                Config.waypointIdx = idx
                return idx
            end
        end
    end
    Config.waypointIdx = list[1] or 1
    return Config.waypointIdx
end

local function getEffectiveFlySpeed(speedOverride)
    local spd = speedOverride or Config.flySpeed
    if Config.safeFloor2Cap and getCurrentFloorNum() >= 2 then
        spd = math.min(spd, 24)
    end
    return spd
end

local function advanceRootPositionSafe(root, moveVec, totalDist, lookVec, baseSpeed, dt)
    local myPos = root.Position
    local floor = getCurrentFloorNum()
    local strictT2 = Config.safeFloor2Cap and (floor >= 2)
    local now = os.clock()

    if State.lastFlyClock == 0 or (now - State.lastFlyClock) > 0.25 or not State.lastFlyPos or (myPos - State.lastFlyPos).Magnitude > 10 then
        State.flyWindowStart = now
        State.flyWindowDist = 0
        State.lastFlyPos = myPos
        State.lastFlyClock = now
    elseif (now - State.flyWindowStart) >= 0.50 then
        State.flyWindowStart = now
        State.flyWindowDist = 0
    end

    local wallDt = math.max(0.001, math.min(now - State.lastFlyClock, 0.033))
    local safeDt = strictT2 and math.min(dt or 0.016, wallDt, 0.033) or math.min(dt or 0.016, 0.045)
    local maxFrameStep = strictT2 and 0.80 or 2.5
    local halfSecBudget = strictT2 and math.max(0, baseSpeed * 0.50 - State.flyWindowDist) or math.huge
    local stepDist = math.min(totalDist, baseSpeed * safeDt, maxFrameStep, halfSecBudget)

    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    State.flyHoldUntil = now + 0.12

    local nextPos = myPos
    if stepDist > 0.002 and moveVec.Magnitude > 0.001 then
        nextPos = myPos + moveVec.Unit * stepDist
        State.flyWindowDist = State.flyWindowDist + stepDist
    end
    State.lastFlyClock = now
    State.lastFlyPos = nextPos

    local lookFlat = Vector3.new(lookVec.X, 0, lookVec.Z)
    if lookFlat.Magnitude < 0.01 then
        lookFlat = root.CFrame.LookVector
        lookFlat = Vector3.new(lookFlat.X, 0, lookFlat.Z)
    end
    if lookFlat.Magnitude < 0.01 then lookFlat = Vector3.new(0, 0, -1) end
    root.CFrame = CFrame.lookAt(nextPos, nextPos + lookFlat.Unit)
end

local function moveTowardsPoint(root, hum, targetPos, facePos, dt, forceFly, speedOverride)
    local myPos = root.Position
    if not forceFly and Config.moveMode == "Walk" then
        if os.clock() - State.lastMoveTime >= 0.25 then
            State.lastMoveTime = os.clock()
            hum:MoveTo(targetPos)
        end
        if os.clock() - State.lastJumpCheck >= 0.6 then
            State.lastJumpCheck = os.clock()
            if State.lastPos and (myPos - State.lastPos).Magnitude < 1.2 then
                if State.stuckSince == 0 then
                    State.stuckSince = os.clock()
                elseif os.clock() - State.stuckSince >= 1.2 then
                    hum.Jump = true
                    State.stuckSince = os.clock()
                end
            else
                State.stuckSince = 0
            end
            State.lastPos = myPos
        end
    else
        local delta = targetPos - myPos
        local spd = getEffectiveFlySpeed(speedOverride)
        local lookAtPos = facePos or targetPos
        local lookVec = lookAtPos - myPos
        if delta.Magnitude > 0.2 then
            advanceRootPositionSafe(root, delta, delta.Magnitude, lookVec, spd, dt)
        else
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            local flatLook = Vector3.new(lookVec.X, 0, lookVec.Z)
            if flatLook.Magnitude < 0.05 then flatLook = root.CFrame.LookVector end
            root.CFrame = CFrame.lookAt(myPos, myPos + Vector3.new(flatLook.X, 0, flatLook.Z))
        end
    end
end

local function stepManualFly(dt)
    local char, root, hum = getCharRootHum()
    if not char or not root or not hum or hum.Health <= 0 then return end
    local cam = workspace.CurrentCamera
    local moveDir = hum.MoveDirection
    local vel = Vector3.zero
    if cam and moveDir.Magnitude > 0.05 then
        local flatLook = Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z)
        local flatRight = Vector3.new(cam.CFrame.RightVector.X, 0, cam.CFrame.RightVector.Z)
        local fUnit = (flatLook.Magnitude > 0.01) and flatLook.Unit or Vector3.new(0, 0, -1)
        local rUnit = (flatRight.Magnitude > 0.01) and flatRight.Unit or Vector3.new(1, 0, 0)
        local forwardAmt = moveDir:Dot(fUnit)
        local rightAmt = moveDir:Dot(rUnit)
        vel = cam.CFrame.LookVector * forwardAmt + cam.CFrame.RightVector * rightAmt
    end
    if State.flyUpHeld then vel = vel + Vector3.new(0, 1, 0) end
    if State.flyDownHeld then vel = vel + Vector3.new(0, -1, 0) end

    if vel.Magnitude > 0.05 then
        local spd = getEffectiveFlySpeed(nil)
        local lookDir = cam and cam.CFrame.LookVector or root.CFrame.LookVector
        advanceRootPositionSafe(root, vel, 10, lookDir, spd, dt)
    else
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.CFrame = CFrame.new(root.Position) * (root.CFrame - root.CFrame.Position)
    end
end

local function stepSafeMoveSpeed(dt)
    local preset = MOVE_SPEED_PRESETS[Config.moveSpeedIdx]
    if not preset or preset.extra <= 0 then return end
    if Config.fly or Config.autoFarm or State.goFieldActive or State.goBossPadActive or State.goBossDoorActive or State.goShopActive then return end

    local char, root, hum = getCharRootHum()
    if not char or not root or not hum or hum.Health <= 0 then return end
    local dir = hum.MoveDirection
    if dir.Magnitude < 0.05 then return end

    local extra = preset.extra
    if Config.safeFloor2Cap and getCurrentFloorNum() >= 2 then
        extra = math.min(extra, 8)
    end
    local step = dir.Unit * math.min(extra * math.min(dt, 0.033), 0.75)
    if not Config.noclip then
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = { char }
        local hit = workspace:Raycast(root.Position, step.Unit * (step.Magnitude + 1.8), params)
        if hit then return end
    end
    root.CFrame = root.CFrame + step
end

local function scanLiveBosses()
    local found = {}
    local mobsFolder = workspace:FindFirstChild("Mobs")
    if not mobsFolder then return found end
    for _, mob in ipairs(mobsFolder:GetChildren()) do
        if isMobAliveModel(mob) then
            local meta = resolveMobMeta(mob, false)
            if meta.isBoss then
                local mRoot, mHum = getMobRootAndHum(mob)
                table.insert(found, {
                    model = mob,
                    meta = meta,
                    root = mRoot,
                    hum = mHum,
                })
            end
        end
    end
    return found
end

local function extractInteractionPos(inst)
    if not inst then return nil, false end
    if inst:IsA("BasePart") then
        return inst.Position, true
    end
    for _, key in ipairs({ "ProxBase", "HumanoidRootPart", "Head", "UpperTorso", "Torso", "T2", "T1", "ProxBase2" }) do
        local p = inst:FindFirstChild(key)
        if p and p:IsA("BasePart") then
            return p.Position, true
        end
    end
    local anyPart = inst:FindFirstChildWhichIsA("BasePart", true)
    if anyPart then
        return anyPart.Position, true
    end
    if inst:IsA("Model") then
        local okP, piv = pcall(function() return inst:GetPivot() end)
        if okP and piv and (piv.Position - Vector3.zero).Magnitude > 5 then
            return piv.Position, false
        end
    end
    return nil, false
end

local function clearBossSkillWatchers()
    for _, c in ipairs(State.bossWatchConns) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(State.bossWatchConns)
    table.clear(State.bossAttackAnimIds)
    table.clear(State.bossActiveTracks)
    table.clear(State.bossActiveFx)
    State.bossWatchedModel = nil
    State.bossSkillActive = false
    State.bossSkillReason = ""
    State.bossSkillHoldUntil = 0
end

local function isBossAttackTrack(track)
    if not track or track.Looped then return false end
    local anim = track.Animation
    local rawId = anim and tostring(anim.AnimationId or "") or ""
    local lowerId = string.lower(rawId)
    local numId = string.match(rawId, "(%d+)$")
    if (lowerId ~= "" and State.bossAttackAnimIds[lowerId]) or (numId and State.bossAttackAnimIds[numId]) then
        return true
    end
    local nm = string.lower(tostring(track.Name or "") .. " " .. tostring(anim and anim.Name or ""))
    for _, ign in ipairs({ "idle", "walk", "run", "jump", "fall", "swim", "climb", "sit", "flinch", "hurt", "hitreact", "death", "die" }) do
        if string.find(nm, ign, 1, true) then
            return false
        end
    end
    local prio = track.Priority
    if prio == Enum.AnimationPriority.Action
        or prio == Enum.AnimationPriority.Action2
        or prio == Enum.AnimationPriority.Action3
        or prio == Enum.AnimationPriority.Action4 then
        return true
    end
    for _, kw in ipairs({ "skill", "attack", "slam", "stomp", "roar", "charge", "spin", "smash", "cast", "heavy", "special", "boss", "cleave", "slash", "lunge", "breath" }) do
        if string.find(nm, kw, 1, true) then
            return true
        end
    end
    return false
end

local function trackPotentialBossFx(inst, ttl)
    if not inst or not inst.Parent then return end
    if inst.Name == "MonicaMobEsp" or inst.Name == "MonicaMobHL" or inst.Name == "SAOOpening" or inst.Name == "SAOSkillGlow" or inst.Name == "ParryGlint" then
        return
    end
    if Players:GetPlayerFromCharacter(inst) then return end
    local mobsFolder = workspace:FindFirstChild("Mobs")
    if mobsFolder and inst:IsDescendantOf(mobsFolder) and inst.Parent == mobsFolder then
        return
    end
    State.bossActiveFx[inst] = { addedAt = os.clock(), ttl = ttl or 3.0 }
end

local function bindBossSkillWatchers(bossModel)
    if State.bossWatchedModel == bossModel and bossModel and bossModel.Parent then
        return
    end
    clearBossSkillWatchers()
    if not bossModel or not bossModel.Parent then return end
    State.bossWatchedModel = bossModel

    local atkFolder = bossModel:FindFirstChild("AttackAnimations")
    if atkFolder then
        for _, d in ipairs(atkFolder:GetDescendants()) do
            if d:IsA("Animation") and d.AnimationId ~= "" then
                State.bossAttackAnimIds[string.lower(d.AnimationId)] = true
                local num = string.match(d.AnimationId, "(%d+)$")
                if num then State.bossAttackAnimIds[num] = true end
            end
        end
    end

    local hum = bossModel:FindFirstChildOfClass("Humanoid")
    local anim = hum and hum:FindFirstChildOfClass("Animator")
    if anim then
        local cPlay = anim.AnimationPlayed:Connect(function(track)
            if not State.unloaded and isBossAttackTrack(track) then
                State.bossActiveTracks[track] = os.clock()
            end
        end)
        table.insert(State.bossWatchConns, cPlay)
        for _, tr in ipairs(anim:GetPlayingAnimationTracks()) do
            if isBossAttackTrack(tr) then
                State.bossActiveTracks[tr] = os.clock()
            end
        end
    end

    -- Watch dynamic VFX / Neon telegraph parts added onto boss during fight
    local cBossFx = bossModel.DescendantAdded:Connect(function(desc)
        if State.unloaded then return end
        if desc:IsA("ParticleEmitter") or desc:IsA("Beam") or desc:IsA("Highlight")
            or (desc:IsA("BasePart") and (desc.Material == Enum.Material.Neon or string.find(string.lower(desc.Name), "telegraph", 1, true) or string.find(string.lower(desc.Name), "aoe", 1, true) or string.find(string.lower(desc.Name), "warn", 1, true))) then
            trackPotentialBossFx(desc, 3.0)
        end
    end)
    table.insert(State.bossWatchConns, cBossFx)

    -- Watch World.Live / Effects folders for AoE indicators spawned near boss
    local worldFolder = workspace:FindFirstChild("World")
    local liveFolder = worldFolder and worldFolder:FindFirstChild("Live")
    if liveFolder then
        table.insert(State.bossWatchConns, liveFolder.ChildAdded:Connect(function(ch)
            if not State.unloaded then trackPotentialBossFx(ch, 3.2) end
        end))
    end
    local fxFolder = workspace:FindFirstChild("Effects")
    if fxFolder then
        table.insert(State.bossWatchConns, fxFolder.ChildAdded:Connect(function(ch)
            if not State.unloaded then trackPotentialBossFx(ch, 3.2) end
        end))
    end
end

local function installGlobalBossFxListeners()
    if #State.globalFxConns > 0 then return end
    local combatFx = ReplicatedStorage:FindFirstChild("CombatFx")
    if combatFx and combatFx:IsA("RemoteEvent") then
        local c1 = combatFx.OnClientEvent:Connect(function(option, a2, _, a4)
            if State.unloaded then return end
            if typeof(a2) == "Instance" and a2:IsA("Model") then
                local isWatchedBoss = (a2 == State.bossWatchedModel) or resolveMobMeta(a2, false).isBoss
                if isWatchedBoss then
                    if option == "glint" or option == "strain" then
                        local dur = math.clamp((tonumber(a4) or 0.45) + 0.65, 1.0, 2.2)
                        State.bossSignalUntil = math.max(State.bossSignalUntil, os.clock() + dur)
                    elseif option == "stun" or option == "offbalance" then
                        State.bossSignalUntil = 0
                    end
                end
            end
        end)
        table.insert(State.globalFxConns, c1)
        table.insert(State.connections, c1)
    end

    local clientFx = ReplicatedStorage:FindFirstChild("ClientEffects")
    if clientFx and clientFx:IsA("RemoteEvent") then
        local c2 = clientFx.OnClientEvent:Connect(function(target, option)
            if State.unloaded then return end
            if option == "VFX" and typeof(target) == "Instance" and State.bossWatchedModel then
                if target == State.bossWatchedModel or target:IsDescendantOf(State.bossWatchedModel) then
                    State.bossSignalUntil = math.max(State.bossSignalUntil, os.clock() + 1.8)
                end
            end
        end)
        table.insert(State.globalFxConns, c2)
        table.insert(State.connections, c2)
    end
end

local function checkBossSkillActive(bossModel, bossRoot)
    if not Config.bossSkillDodge or not bossModel or not bossRoot or not bossModel.Parent then
        State.bossSkillActive = false
        State.bossSkillReason = ""
        return false, ""
    end

    bindBossSkillWatchers(bossModel)
    local now = os.clock()
    local activeReason = nil

    -- 1. Animator non-looped attack/skill tracks (primary start + exact end signal)
    local hum = bossModel:FindFirstChildOfClass("Humanoid")
    local anim = hum and hum:FindFirstChildOfClass("Animator")
    if anim then
        for _, tr in ipairs(anim:GetPlayingAnimationTracks()) do
            if isBossAttackTrack(tr) and not State.bossActiveTracks[tr] then
                State.bossActiveTracks[tr] = now
            end
        end
    end
    for tr, startedAt in pairs(State.bossActiveTracks) do
        if not tr or not tr.IsPlaying or (now - startedAt) > 6.5 then
            State.bossActiveTracks[tr] = nil
        else
            activeReason = "Anim"
        end
    end

    -- 2. CombatFx ("glint" / "strain") & ClientEffects VFX timer
    if not activeReason and now < State.bossSignalUntil then
        activeReason = "CombatFx"
    end

    -- 3. Boss Attributes / Children flags for skill casting
    if not activeReason then
        for ak, av in pairs(bossModel:GetAttributes()) do
            if av == true then
                local kl = string.lower(tostring(ak))
                if string.find(kl, "skill", 1, true) or string.find(kl, "cast", 1, true) or string.find(kl, "danger", 1, true) or string.find(kl, "charge", 1, true) or string.find(kl, "telegraph", 1, true) then
                    activeReason = "Attr:" .. tostring(ak)
                    break
                end
            end
        end
    end

    -- 4. CollectionService "SBODanger" near Boss & PlayerGui.SBODangerCue
    if not activeReason then
        local okTag, dangerObjs = pcall(function() return CollectionService:GetTagged("SBODanger") end)
        if okTag and type(dangerObjs) == "table" then
            for _, obj in ipairs(dangerObjs) do
                if obj and obj.Parent then
                    if obj:IsDescendantOf(bossModel) then
                        activeReason = "SBODanger"
                        break
                    elseif obj:IsA("BasePart") and (obj.Position - bossRoot.Position).Magnitude <= 85 then
                        activeReason = "SBODanger"
                        break
                    end
                end
            end
        end
    end
    if not activeReason then
        local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        local dcue = pgui and pgui:FindFirstChild("SBODangerCue")
        if dcue and dcue:IsA("ScreenGui") and dcue.Enabled then
            for _, ch in ipairs(dcue:GetChildren()) do
                if ch:IsA("GuiObject") and ch.Visible then
                    if (ch:IsA("Frame") and ch.BackgroundTransparency < 0.94) or (ch:IsA("TextLabel") and ch.TextTransparency < 0.94) then
                        activeReason = "DangerCue"
                        break
                    end
                end
            end
        end
    end

    -- 5. Active dynamic Boss VFX instances (expire on Destroy or TTL)
    for inst, rec in pairs(State.bossActiveFx) do
        local stillAlive = inst and inst.Parent and (now - rec.addedAt <= rec.ttl)
        if stillAlive and inst:IsA("ParticleEmitter") and not inst.Enabled then
            stillAlive = false
        end
        if stillAlive and inst:IsA("BasePart") and (inst.Position - bossRoot.Position).Magnitude > 95 then
            stillAlive = false
        end
        if not stillAlive then
            State.bossActiveFx[inst] = nil
        elseif not activeReason then
            activeReason = "VFX"
        end
    end

    if activeReason then
        State.bossSkillActive = true
        State.bossSkillReason = activeReason
        State.bossSkillHoldUntil = now + 0.22
        return true, activeReason
    elseif now < State.bossSkillHoldUntil then
        State.bossSkillActive = true
        return true, State.bossSkillReason
    end

    State.bossSkillActive = false
    State.bossSkillReason = ""
    return false, ""
end

local function scanFloorBossDoors()
    local doors = {}
    local interactions = workspace:FindFirstChild("Interactions")
    if interactions then
        for _, obj in ipairs(interactions:GetChildren()) do
            if obj.Name == "Door" then
                local placeVal = obj:FindFirstChild("Place")
                if placeVal and placeVal:IsA("StringValue") and placeVal.Value == "Boss" then
                    local dispAttr = placeVal:GetAttribute("DisplayName")
                    local isMini = type(dispAttr) == "string" and string.find(string.lower(dispAttr), "mini", 1, true) ~= nil
                    local proxPos = obj:FindFirstChild("ProxBase") and obj.ProxBase:IsA("BasePart") and obj.ProxBase.Position or nil
                    local t2Pos = obj:FindFirstChild("T2") and obj.T2:IsA("BasePart") and obj.T2.Position or nil
                    local p = proxPos or t2Pos or extractInteractionPos(obj)
                    if p then
                        table.insert(doors, {
                            name = isMini and "Cua Miniboss" or "Cua Boss",
                            isMini = isMini,
                            door = obj,
                            pos = p,
                            t2Pos = t2Pos,
                            proxPos = proxPos,
                        })
                    end
                end
            end
        end
    end
    local floor = getCurrentFloorNum()
    if floor == 1 and KNOWN_BOSSES[1] and KNOWN_BOSSES[1].padPos then
        table.insert(doors, 1, {
            name = "Bai Boss F1 (Bull)",
            isMini = false,
            door = nil,
            pos = KNOWN_BOSSES[1].padPos,
            t2Pos = KNOWN_BOSSES[1].padPos,
            proxPos = KNOWN_BOSSES[1].padPos,
        })
    elseif floor >= 2 then
        local map = workspace:FindFirstChild("Map")
        local bf = map and map:FindFirstChild("BossFloor")
        local bfPos = bf and extractInteractionPos(bf)
        if bfPos then
            table.insert(doors, 1, {
                name = "Phong Boss F" .. tostring(floor) .. " (BossFloor)",
                isMini = false,
                door = bf,
                pos = bfPos,
                t2Pos = bfPos,
                proxPos = bfPos,
            })
        end
    end
    State.bossTargets = doors
    if #doors == 0 then
        State.bossIdx = 1
    elseif State.bossIdx > #doors then
        State.bossIdx = 1
    end
    return doors
end

local function getFloorBossGoal(playerPos)
    local bosses = scanLiveBosses()
    if #bosses > 0 then
        table.sort(bosses, function(a, b)
            if a.meta.isMiniBoss ~= b.meta.isMiniBoss then
                return not a.meta.isMiniBoss
            end
            return (a.root.Position - playerPos).Magnitude < (b.root.Position - playerPos).Magnitude
        end)
        return bosses[1].root.Position, bosses[1].meta.name
    end

    local floor = getCurrentFloorNum()
    if floor == 1 and KNOWN_BOSSES[1] and KNOWN_BOSSES[1].padPos then
        return KNOWN_BOSSES[1].padPos, KNOWN_BOSSES[1].name
    end

    local now = os.clock()
    if State.cachedMapBossPos and State.cachedMapBossFloor == floor and (now - State.cachedMapBossTs) < 10 then
        return State.cachedMapBossPos, State.cachedMapBossName or ("Boss F" .. tostring(floor))
    end

    local foundPos, foundName = nil, "Boss F" .. tostring(floor)

    -- 1. NPCSpawns boss markers
    local npcSpawns = workspace:FindFirstChild("NPCSpawns")
    if npcSpawns then
        for _, d in ipairs(npcSpawns:GetDescendants()) do
            if d:IsA("BasePart") or d:IsA("Model") then
                local nl = string.lower(d.Name)
                if string.find(nl, "boss", 1, true) then
                    local p = extractInteractionPos(d)
                    if p then
                        foundPos = p
                        foundName = d.Name
                        if not string.find(nl, "mini", 1, true) then break end
                    end
                end
            end
        end
    end

    -- 2. FloorAtlas boss coordinates if exposed by game
    if not foundPos then
        pcall(function()
            local mods = ReplicatedStorage:FindFirstChild("Modules")
            local shared = mods and mods:FindFirstChild("Shared")
            local atlasMod = shared and shared:FindFirstChild("FloorAtlas")
            if atlasMod then
                local okReq, atlas = pcall(require, atlasMod)
                if okReq and type(atlas) == "table" then
                    local fEntry = atlas[floor] or atlas[tostring(floor)]
                    local bossData = (fEntry and (fEntry.boss or fEntry.bosses)) or (fEntry and fEntry.map and (fEntry.map.boss or fEntry.map.bosses))
                    local rec = (type(bossData) == "table" and bossData[1]) or bossData
                    if type(rec) == "table" then
                        local at = rec.at or rec.pos or rec
                        if type(at) == "table" and tonumber(at[1]) and tonumber(at[2]) then
                            local estY = tonumber(at[3]) and tonumber(at[2]) or playerPos.Y
                            local estZ = tonumber(at[3]) or tonumber(at[2])
                            foundPos = Vector3.new(tonumber(at[1]), estY, estZ)
                            foundName = tostring(rec.name or foundName)
                        end
                    end
                end
            end
        end)
    end

    -- 3. Floor 2+ Prefer open-world Boss entrance (Door) or nearby BossFloor; avoid flying to distant skybox interior
    local function isOnMainFieldPos(p)
        if not p then return false end
        if math.abs(p.Y - playerPos.Y) > 280 then return false end
        if (p - playerPos).Magnitude <= 1450 then return true end
        for _, wpIdx in ipairs(getAvailableWaypointIndices()) do
            local wp = getWaypointPart(wpIdx)
            if wp and (p - wp.Position).Magnitude <= 1450 then
                return true
            end
        end
        return false
    end

    local map = workspace:FindFirstChild("Map")
    if not foundPos then
        local doors = scanFloorBossDoors()
        for _, d in ipairs(doors) do
            if not d.isMini and isOnMainFieldPos(d.proxPos or d.pos) then
                foundPos = d.proxPos or d.pos
                foundName = d.name
                break
            end
        end
    end

    if not foundPos and map then
        for _, key in ipairs({ "BossFloor", "BossPlatform" }) do
            local obj = map:FindFirstChild(key)
            if obj then
                local p = extractInteractionPos(obj)
                if p and isOnMainFieldPos(p) then
                    foundPos = p
                    foundName = key
                    break
                end
            end
        end
    end

    if not foundPos then
        local doors = scanFloorBossDoors()
        if doors[1] and isOnMainFieldPos(doors[1].proxPos or doors[1].pos) then
            foundPos = doors[1].proxPos or doors[1].pos
            foundName = doors[1].name
        end
    end

    if not foundPos and map then
        for _, d in ipairs(map:GetDescendants()) do
            if (d:IsA("BasePart") or d:IsA("Model")) and string.find(string.lower(d.Name), "boss", 1, true) then
                local p = extractInteractionPos(d)
                if p and isOnMainFieldPos(p) then
                    foundPos = p
                    foundName = d.Name
                    break
                end
            end
        end
    end

    -- Fallback: furthest active Waypoint on current floor
    if not foundPos then
        local bestDist = -1
        for _, wpIdx in ipairs(getAvailableWaypointIndices()) do
            local wp = getWaypointPart(wpIdx)
            if wp then
                local d = (wp.Position - playerPos).Magnitude
                if d > bestDist then
                    bestDist = d
                    foundPos = wp.Position
                    foundName = "W" .. tostring(wpIdx)
                end
            end
        end
    end

    State.cachedMapBossFloor = floor
    State.cachedMapBossTs = now
    State.cachedMapBossPos = foundPos
    State.cachedMapBossName = foundName
    return foundPos, foundName
end

local function clearSkippedSpots()
    table.clear(State.skippedMobs)
    table.clear(State.skippedZones)
    table.clear(State.skippedNames)
    State.skipMoveGoal = nil
    State.skipTargetMob = nil
    State.skipMoveUntil = 0
end

local function isMobOrSpotSkipped(mob, pos, mobNameLower)
    if mob and State.skippedMobs[mob] then
        return true
    end
    if mobNameLower and State.skippedNames[mobNameLower] then
        return true
    end
    if pos and #State.skippedZones > 0 then
        for _, z in ipairs(State.skippedZones) do
            if z and (pos - z.pos).Magnitude <= z.radius then
                return true
            end
        end
    end
    return false
end

local function findBestMob(playerPos, maxDistOverride)
    local mobsFolder = workspace:FindFirstChild("Mobs")
    if not mobsFolder then return nil, false end

    local lv = getPlayerLevelExp()
    local floor = getCurrentFloorNum()
    local allowBossSeek = Config.autoBoss and (lv >= Config.bossMinLevel)
    local searchCap = maxDistOverride or Config.farmRange

    -- 1. Priority: Live Boss ONLY when Auto Boss is enabled and Level >= bossMinLevel
    if allowBossSeek then
        local bosses = scanLiveBosses()
        local availBosses = {}
        for _, b in ipairs(bosses) do
            local bName = string.lower(b.meta.name)
            if not isMobOrSpotSkipped(b.model, b.root.Position, bName) then
                table.insert(availBosses, b)
            end
        end
        if #availBosses > 0 then
            table.sort(availBosses, function(a, b)
                if a.meta.isMiniBoss ~= b.meta.isMiniBoss then
                    return not a.meta.isMiniBoss
                end
                return (a.root.Position - playerPos).Magnitude < (b.root.Position - playerPos).Magnitude
            end)
            State.currentTarget = availBosses[1].model
            State.targetIsBoss = true
            return availBosses[1].model, true
        end
    end

    -- Collect reference position of Boss on Floor 2+ so normal mobs are picked FARTHEST from Boss
    local bossRefPos = nil
    if floor >= 2 then
        bossRefPos = getFloorBossGoal(playerPos)
    end

    -- 2. Keep locked normal target if still alive, non-Boss (unless allowBossSeek), not skipped, and in range
    if State.currentTarget and isMobAliveModel(State.currentTarget) then
        local meta = resolveMobMeta(State.currentTarget, false)
        if not meta.isBoss or allowBossSeek then
            local tRoot = getMobRootAndHum(State.currentTarget)
            if tRoot and not isMobOrSpotSkipped(State.currentTarget, tRoot.Position, string.lower(meta.name)) and (tRoot.Position - playerPos).Magnitude <= searchCap * 1.25 then
                -- Safety on Floor 2: unlock if a live Boss came right next to current normal mob
                local tooCloseToLiveBoss = false
                if floor >= 2 and not meta.isBoss then
                    for _, b in ipairs(scanLiveBosses()) do
                        if (b.root.Position - tRoot.Position).Magnitude < 28 then
                            tooCloseToLiveBoss = true
                            break
                        end
                    end
                end
                if not tooCloseToLiveBoss then
                    State.targetIsBoss = meta.isBoss
                    return State.currentTarget, meta.isBoss
                end
            end
        end
    end
    State.currentTarget = nil

    local filter = string.lower((Config.targetFilter or ""):match("^%s*(.-)%s*$") or "")
    local bestMob, bestDist, bestBoss = nil, searchCap, false
    local bestBossDist = -1

    for _, mob in ipairs(mobsFolder:GetChildren()) do
        if isMobAliveModel(mob) then
            local meta = resolveMobMeta(mob, false)
            -- Strictly ignore Bosses when Auto Boss is OFF or under bossMinLevel
            if allowBossSeek or not meta.isBoss then
                local clean = string.lower(meta.name)
                if filter == "" or string.find(clean, filter, 1, true) then
                    local mRoot = getMobRootAndHum(mob)
                    if mRoot and not isMobOrSpotSkipped(mob, mRoot.Position, clean) then
                        local dPlayer = (mRoot.Position - playerPos).Magnitude
                        if dPlayer < searchCap then
                            if floor >= 2 and bossRefPos then
                                local dBoss = (mRoot.Position - bossRefPos).Magnitude
                                if dBoss > bestBossDist + 0.5 or (math.abs(dBoss - bestBossDist) <= 0.5 and dPlayer < bestDist) then
                                    bestBossDist = dBoss
                                    bestDist = dPlayer
                                    bestMob = mob
                                    bestBoss = meta.isBoss
                                end
                            elseif dPlayer < bestDist then
                                bestDist = dPlayer
                                bestMob = mob
                                bestBoss = meta.isBoss
                            end
                        end
                    end
                end
            end
        end
    end
    State.currentTarget = bestMob
    State.targetIsBoss = bestBoss
    return bestMob, bestBoss
end

-- =========================================================================
-- 5B. SHOP & MERCHANT NPC SCANNER + RESOLVER
-- =========================================================================

local function isShopKeyword(str)
    if type(str) ~= "string" or str == "" then return false end
    local l = string.lower(str)
    for _, kw in ipairs({ "shop", "merchant", "potion", "gear", "smith", "blacksmith", "cut", "armor", "armour", "weapon", "store", "vendor", "buy", "sell" }) do
        if string.find(l, kw, 1, true) then
            return true
        end
    end
    return false
end

local function describeMerchantLabel(merchant, idx)
    if merchant:GetAttribute("PassMerchantCompanion") then
        return "Pass Companion (Shop)"
    end
    for _, attrName in ipairs({ "ShopName", "DialogueKey", "Title", "MerchantName" }) do
        local av = merchant:GetAttribute(attrName)
        if type(av) == "string" and av ~= "" then
            return av
        end
    end
    local interactTxt = merchant:FindFirstChild("InteractText")
    if interactTxt and interactTxt:IsA("StringValue") and interactTxt.Value ~= "" then
        return interactTxt.Value
    end
    local itemsPreview = {}
    local itemsFolder = merchant:FindFirstChild("Items")
    if itemsFolder then
        for _, ch in ipairs(itemsFolder:GetChildren()) do
            if #itemsPreview < 2 then
                table.insert(itemsPreview, ch.Name)
            end
        end
    end
    local guildNpc = merchant:FindFirstChild("GuildNPC")
    local baseLabel = guildNpc and ("Guild Merchant #" .. tostring(idx)) or ("Merchant #" .. tostring(idx))
    if #itemsPreview > 0 then
        return baseLabel .. " (" .. table.concat(itemsPreview, ", ") .. ")"
    end
    return baseLabel
end

local function scanShopNPCs()
    local list = {}
    local _, root = getCharRootHum()
    local baseY = root and root.Position.Y or 252
    local floorNum = getCurrentFloorNum()

    local function hasDuplicateNearXZ(xzVec, radius)
        for _, item in ipairs(list) do
            local ix = item.pos.X - xzVec.X
            local iz = item.pos.Z - xzVec.Z
            if math.sqrt(ix * ix + iz * iz) <= radius then
                return item
            end
        end
        return nil
    end

    -- 1. FloorAtlas official shop markers (works across whole floor even before streaming)
    pcall(function()
        local mods = ReplicatedStorage:FindFirstChild("Modules")
        local shared = mods and mods:FindFirstChild("Shared")
        local atlasMod = shared and shared:FindFirstChild("FloorAtlas")
        if atlasMod then
            local okReq, atlas = pcall(require, atlasMod)
            if okReq and type(atlas) == "table" then
                local fEntry = atlas[floorNum] or atlas[tostring(floorNum)]
                local map = fEntry and fEntry.map
                if map and type(map.shops) == "table" then
                    for _, s in ipairs(map.shops) do
                        if type(s) == "table" and type(s.at) == "table" and s.at[1] and s.at[2] then
                            local estY = baseY
                            if s.wp then
                                local wpPart = getWaypointPart(s.wp)
                                if wpPart then estY = wpPart.Position.Y + 3 end
                            end
                            local pos = Vector3.new(tonumber(s.at[1]), estY, tonumber(s.at[2]))
                            table.insert(list, {
                                name = tostring(s.name or "Shop"),
                                kind = "MapShop",
                                pos = pos,
                                wpNum = s.wp,
                                instance = nil,
                                hasExactY = false,
                            })
                        end
                    end
                end
            end
        end
    end)

    -- 2. Live Workspace.Interactions (PassMerchant, Shop Doors, Merchants, Shop Prompts)
    local interactions = workspace:FindFirstChild("Interactions")
    if interactions then
        local passM = interactions:FindFirstChild("PassMerchant")
        if passM then
            local pPos, exactY = extractInteractionPos(passM)
            if pPos then
                table.insert(list, {
                    name = "Pass Merchant (Shop)",
                    kind = "PassMerchant",
                    pos = pPos + Vector3.new(0, 3, 0),
                    instance = passM,
                    hasExactY = exactY,
                })
            end
        end

        local mCounter = 0
        for _, obj in ipairs(interactions:GetChildren()) do
            if obj.Name == "Door" or obj.Name == "TeleportDoor" then
                local valObj = obj:FindFirstChild("Place") or obj:FindFirstChild("Interior")
                if valObj and valObj:IsA("StringValue") and isShopKeyword(valObj.Value) then
                    local dPos, exactY = extractInteractionPos(obj)
                    if dPos then
                        local dup = hasDuplicateNearXZ(dPos, 24)
                        if dup and dup.kind == "MapShop" then
                            dup.instance = obj
                            dup.pos = dPos + Vector3.new(0, 3, 0)
                            dup.hasExactY = exactY
                        else
                            table.insert(list, {
                                name = valObj.Value .. " (Cua)",
                                kind = "ShopDoor",
                                pos = dPos + Vector3.new(0, 3, 0),
                                instance = obj,
                                hasExactY = exactY,
                            })
                        end
                    end
                end
            elseif obj.Name == "Smithing" then
                local sPos, exactY = extractInteractionPos(obj)
                if sPos and not hasDuplicateNearXZ(sPos, 20) then
                    table.insert(list, {
                        name = "Blacksmithing (Tho Ren)",
                        kind = "Smithing",
                        pos = sPos + Vector3.new(0, 3, 0),
                        instance = obj,
                        hasExactY = exactY,
                    })
                end
            elseif obj.Name == "Merchant" then
                mCounter = mCounter + 1
                local mPos, exactY = extractInteractionPos(obj)
                if mPos then
                    local label = describeMerchantLabel(obj, mCounter)
                    local isGuild = obj:FindFirstChild("GuildNPC") ~= nil
                    local dup = hasDuplicateNearXZ(mPos, isGuild and 28 or 16)
                    if dup and dup.kind == "MapShop" then
                        dup.instance = obj
                        dup.pos = mPos + Vector3.new(0, 3, 0)
                        dup.hasExactY = exactY
                    elseif not dup then
                        table.insert(list, {
                            name = label,
                            kind = "Merchant",
                            pos = mPos + Vector3.new(0, 3, 0),
                            instance = obj,
                            hasExactY = exactY,
                        })
                    end
                end
            end
        end

        -- Fallback: any ProximityPrompt in Interactions mentioning shop/buy/sell/merchant
        for _, desc in ipairs(interactions:GetDescendants()) do
            if desc:IsA("ProximityPrompt") and (isShopKeyword(desc.ObjectText) or isShopKeyword(desc.ActionText)) then
                local host = desc.Parent
                while host and not host:IsA("BasePart") do
                    host = host.Parent
                end
                if host and host:IsA("BasePart") then
                    local dup = hasDuplicateNearXZ(host.Position, 16)
                    if not dup then
                        local title = (desc.ObjectText ~= "" and desc.ObjectText) or desc.ActionText
                        table.insert(list, {
                            name = title .. " (NPC)",
                            kind = "PromptShop",
                            pos = host.Position + Vector3.new(0, 3, 0),
                            instance = host,
                            hasExactY = true,
                        })
                    end
                end
            end
        end
    end

    if root then
        table.sort(list, function(a, b)
            return (a.pos - root.Position).Magnitude < (b.pos - root.Position).Magnitude
        end)
    end

    State.shopTargets = list
    if #list == 0 then
        State.shopIdx = 1
    elseif State.shopIdx > #list then
        State.shopIdx = 1
    end
    return list
end

local function resolveShopTargetPos(entry, rootPos)
    if entry.instance and entry.instance.Parent then
        local livePos, exactY = extractInteractionPos(entry.instance)
        if livePos then
            entry.pos = livePos + Vector3.new(0, 3, 0)
            entry.hasExactY = exactY
        end
    end

    local horizDist = math.sqrt((entry.pos.X - rootPos.X) ^ 2 + (entry.pos.Z - rootPos.Z) ^ 2)
    if horizDist <= 160 then
        local char = LocalPlayer.Character
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = char and { char } or {}
        local hit = workspace:Raycast(Vector3.new(entry.pos.X, rootPos.Y + 80, entry.pos.Z), Vector3.new(0, -180, 0), params)
        if hit and not entry.hasExactY then
            return Vector3.new(entry.pos.X, hit.Position.Y + 3.8, entry.pos.Z)
        end
    end
    return entry.pos
end

-- =========================================================================
-- 5C. MOB GATHER (GOM QUAI - VACUUM & AGGRO LURE)
-- =========================================================================
local function boostSimRadiusSafe()
    local now = os.clock()
    if now - State.gatherLastSimTry < 1.25 then
        return State.gatherStats.simOk
    end
    State.gatherLastSimTry = now
    local ok = false
    if fn_setsimulationradius then
        local s = pcall(fn_setsimulationradius, math.huge, math.huge)
        if s then ok = true end
    end
    if fn_sethiddenproperty then
        local s1 = pcall(fn_sethiddenproperty, LocalPlayer, "MaximumSimulationRadius", math.huge)
        local s2 = pcall(fn_sethiddenproperty, LocalPlayer, "SimulationRadius", math.huge)
        if s1 or s2 then ok = true end
    end
    State.gatherStats.simOk = ok
    return ok
end

local function checkMobNetOwner(part)
    if not part or not part.Parent then return nil end
    if fn_isnetworkowner then
        local ok, owned = pcall(fn_isnetworkowner, part)
        if ok and type(owned) == "boolean" then
            return owned
        end
    end
    local okAge, age = pcall(function() return part.ReceiveAge end)
    if okAge and type(age) == "number" then
        return age <= 0.05
    end
    return nil
end

local function cacheAndDisableMobCollision(mob)
    local saved = State.gatherMobCache[mob]
    if not saved then
        saved = {}
        State.gatherMobCache[mob] = saved
    end
    for _, desc in ipairs(mob:GetDescendants()) do
        if desc:IsA("BasePart") then
            if saved[desc] == nil then
                saved[desc] = desc.CanCollide
            end
            if desc.CanCollide then
                desc.CanCollide = false
            end
        end
    end
end

local function releaseGatheredMob(mob)
    local saved = State.gatherMobCache[mob]
    if saved then
        for part, orig in pairs(saved) do
            if part and part.Parent and part:IsA("BasePart") then
                pcall(function() part.CanCollide = orig end)
            end
        end
        State.gatherMobCache[mob] = nil
    end
end

local function resetLureBatch()
    table.clear(State.lureBatch)
    State.lureIdx = 1
    State.lureStepUntil = 0
    State.lureCenter = nil
    State.lurePhase = "lure"
    State.lureCleaveUntil = 0
    State.lureConvergeUntil = nil
end

local function clearGatherState()
    table.clear(State.gatherHeldParts)
    State.gatherAnchor = nil
    for mob, _ in pairs(State.gatherMobCache) do
        releaseGatheredMob(mob)
    end
    resetLureBatch()
    State.gatherStats.total = 0
    State.gatherStats.owned = 0
    State.gatherStats.unknownOwner = true
    State.gatherStats.phase = "idle"
end

local function collectGatherMobs(originPos, radius, maxCount)
    local mobsFolder = workspace:FindFirstChild("Mobs")
    if not mobsFolder or not originPos then return {} end

    local filter = string.lower((Config.targetFilter or ""):match("^%s*(.-)%s*$") or "")
    local list = {}
    for _, mob in ipairs(mobsFolder:GetChildren()) do
        if isMobAliveModel(mob) then
            local meta = resolveMobMeta(mob, false)
            if not meta.isBoss then
                local clean = string.lower(meta.name)
                if filter == "" or string.find(clean, filter, 1, true) then
                    local mRoot, mHum = getMobRootAndHum(mob)
                    if mRoot and mHum and not mRoot.Anchored and not isMobOrSpotSkipped(mob, mRoot.Position, clean) then
                        local d = (mRoot.Position - originPos).Magnitude
                        if d <= radius then
                            table.insert(list, { mob = mob, root = mRoot, hum = mHum, dist = d })
                        end
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    if maxCount and #list > maxCount then
        local trimmed = {}
        for i = 1, maxCount do
            trimmed[i] = list[i]
        end
        return trimmed
    end
    return list
end

local function stepMobVacuum(myRoot)
    if not myRoot then
        table.clear(State.gatherHeldParts)
        return
    end

    boostSimRadiusSafe()

    local anchor = State.gatherAnchor
    if not Config.autoFarm then
        local flatLook = Vector3.new(myRoot.CFrame.LookVector.X, 0, myRoot.CFrame.LookVector.Z)
        local dir = (flatLook.Magnitude > 0.05) and flatLook.Unit or Vector3.new(0, 0, -1)
        if not anchor or (anchor - myRoot.Position).Magnitude > math.max(22, Config.gomRadius * 0.45) then
            anchor = myRoot.Position + dir * 7.5
            State.gatherAnchor = anchor
        end
    else
        local keepAnchor = false
        local prefRoot = nil
        local searchCap = (Config.farmRouteMode == "BossLine")
            and math.max(Config.encounterRadius, Config.gomRadius)
            or Config.farmRange
        if State.currentTarget and isMobAliveModel(State.currentTarget) then
            local tMeta = resolveMobMeta(State.currentTarget, false)
            if not tMeta.isBoss then
                local tr = getMobRootAndHum(State.currentTarget)
                if tr and (tr.Position - myRoot.Position).Magnitude <= searchCap * 1.25 then
                    prefRoot = tr
                end
            end
        end
        if anchor and (anchor - myRoot.Position).Magnitude <= Config.farmRange * 1.1 then
            local nearOld = collectGatherMobs(anchor, Config.gomRadius, 1)
            if #nearOld > 0 then
                if getCurrentFloorNum() >= 2 and prefRoot and (prefRoot.Position - anchor).Magnitude > 12 then
                    keepAnchor = false
                else
                    keepAnchor = true
                end
            end
        end
        if not keepAnchor then
            if prefRoot then
                anchor = prefRoot.Position
                State.gatherAnchor = anchor
            else
                local nearest = collectGatherMobs(myRoot.Position, searchCap, 1)
                if #nearest > 0 then
                    anchor = nearest[1].root.Position
                    State.gatherAnchor = anchor
                else
                    anchor = nil
                    State.gatherAnchor = nil
                end
            end
        end
    end

    if not anchor then
        table.clear(State.gatherHeldParts)
        for mob, _ in pairs(State.gatherMobCache) do
            releaseGatheredMob(mob)
        end
        State.gatherStats.total = 0
        State.gatherStats.owned = 0
        State.gatherStats.phase = "no mobs"
        return
    end

    local pack = collectGatherMobs(anchor, Config.gomRadius, Config.gomMaxMobs)
    local distPlayerToAnchor = (myRoot.Position - anchor).Magnitude
    local pullReach = math.max(Config.gomRadius + 85, 160)

    local activeMap = {}
    local newHeld = {}
    local ownedCount, knownCount = 0, 0

    for i, item in ipairs(pack) do
        activeMap[item.mob] = true
        local own = checkMobNetOwner(item.root)
        if own ~= nil then
            knownCount = knownCount + 1
            if own then
                ownedCount = ownedCount + 1
            end
        end

        if distPlayerToAnchor <= pullReach then
            cacheAndDisableMobCollision(item.mob)
            local angle = (i - 1) * 2.399963
            local r = (i == 1) and 0 or 0.55
            local slotPos = anchor + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
            local targetCF = CFrame.new(slotPos)
            item.root.AssemblyLinearVelocity = Vector3.zero
            item.root.AssemblyAngularVelocity = Vector3.zero
            item.root.CFrame = targetCF
            table.insert(newHeld, { mob = item.mob, root = item.root, cf = targetCF })
        end
    end

    for cachedMob, _ in pairs(State.gatherMobCache) do
        if not activeMap[cachedMob] or not isMobAliveModel(cachedMob) then
            releaseGatheredMob(cachedMob)
        end
    end

    State.gatherHeldParts = newHeld
    State.gatherStats.total = #pack
    State.gatherStats.owned = ownedCount
    State.gatherStats.unknownOwner = (knownCount == 0)
    State.gatherStats.phase = (distPlayerToAnchor <= pullReach)
        and (#pack > 0 and "pulling" or "empty")
        or "approaching"
end

local function addSkippedZone(pos, radius)
    if not pos then return end
    while #State.skippedZones >= 24 do
        table.remove(State.skippedZones, 1)
    end
    table.insert(State.skippedZones, {
        pos = pos,
        radius = radius or 160,
    })
end

local function routeAwayAfterSkip(myRoot, spotCenter, markedLabel, notifyTitle)
    local now = os.clock()
    if myRoot then
        local nextMob = findBestMob(myRoot.Position, 3000)
        local nextRoot = nextMob and getMobRootAndHum(nextMob) or nil
        if nextRoot then
            State.skipMoveGoal = nextRoot.Position
            State.skipTargetMob = nextMob
            State.skipMoveUntil = now + 45
            State.currentTarget = nil
            local dNext = (nextRoot.Position - myRoot.Position).Magnitude
            if Config.autoFarm then
                notify(notifyTitle, string.format("%s Bay sang bai moi (%.0fm)...", markedLabel, dNext), 2.6)
            else
                notify(notifyTitle, markedLabel .. " Bat Auto Farm se tim bai khac.", 2.6)
            end
            return
        end

        local chosenWpPos = nil
        local bestDist = -1
        for _, wpIdx in ipairs(getAvailableWaypointIndices()) do
            local wp = getWaypointPart(wpIdx)
            if wp and not isMobOrSpotSkipped(nil, wp.Position, nil) then
                local dSpot = (wp.Position - (spotCenter or myRoot.Position)).Magnitude
                if dSpot > 160 and dSpot > bestDist then
                    bestDist = dSpot
                    chosenWpPos = wp.Position
                end
            end
        end
        if Config.farmRouteMode == "BossLine" then
            State.bossRouteLeg = (State.bossRouteLeg == "ToBoss") and "ToStart" or "ToBoss"
        end
        if chosenWpPos then
            State.skipMoveGoal = chosenWpPos
            State.skipTargetMob = nil
            State.skipMoveUntil = now + 30
        end
    end
    notify(notifyTitle, markedLabel .. " Dang tim bai khac...", 2.5)
end

local function skipCurrentFarmSpot()
    local _, myRoot = getCharRootHum()
    local curTarget = State.currentTarget
    local curRoot = (curTarget and isMobAliveModel(curTarget)) and getMobRootAndHum(curTarget) or nil
    local spotCenter = (curRoot and curRoot.Position) or State.gatherAnchor or (myRoot and myRoot.Position)
    if not spotCenter then
        notify("Bo Bai", "Chua xac dinh duoc vi tri bai quai hien tai!", 2.2)
        return
    end

    local markedCount = 0
    if curTarget and not State.skippedMobs[curTarget] then
        State.skippedMobs[curTarget] = true
        markedCount = markedCount + 1
    end
    for gm, _ in pairs(State.gatherMobCache) do
        if gm and not State.skippedMobs[gm] then
            State.skippedMobs[gm] = true
            markedCount = markedCount + 1
        end
    end
    for _, lm in ipairs(State.lureBatch) do
        if lm and not State.skippedMobs[lm] then
            State.skippedMobs[lm] = true
            markedCount = markedCount + 1
        end
    end

    local mobsFolder = workspace:FindFirstChild("Mobs")
    if mobsFolder then
        for _, mob in ipairs(mobsFolder:GetChildren()) do
            if isMobAliveModel(mob) then
                local mr = getMobRootAndHum(mob)
                if mr and (mr.Position - spotCenter).Magnitude <= 140 then
                    if not State.skippedMobs[mob] then
                        markedCount = markedCount + 1
                    end
                    State.skippedMobs[mob] = true
                end
            end
        end
    end

    addSkippedZone(spotCenter, 160)
    if myRoot and (myRoot.Position - spotCenter).Magnitude > 25 then
        addSkippedZone(myRoot.Position, 115)
    end

    State.currentTarget = nil
    State.targetIsBoss = false
    State.activeSupineCF = nil
    clearGatherState()
    resetLureBatch()
    clearBossSkillWatchers()

    routeAwayAfterSkip(myRoot, spotCenter, string.format("Bo vinh vien bai + %d quai!", markedCount), "Bo Bai")
end

local function skipCurrentMobType()
    local _, myRoot = getCharRootHum()
    local target = (State.currentTarget and isMobAliveModel(State.currentTarget)) and State.currentTarget or nil
    if not target and myRoot then
        local mobsFolder = workspace:FindFirstChild("Mobs")
        local bestD = 120
        if mobsFolder then
            for _, mob in ipairs(mobsFolder:GetChildren()) do
                if isMobAliveModel(mob) then
                    local meta = resolveMobMeta(mob, false)
                    if not State.skippedNames[string.lower(meta.name)] then
                        local mr = getMobRootAndHum(mob)
                        local d = mr and (mr.Position - myRoot.Position).Magnitude or math.huge
                        if d < bestD then
                            bestD = d
                            target = mob
                        end
                    end
                end
            end
        end
    end

    if not target then
        notify("Cam Quai", "Khong thay quai nao gan ban de cam!", 2.2)
        return
    end

    local meta = resolveMobMeta(target, false)
    local key = string.lower(meta.name)
    State.skippedNames[key] = true
    local tr = getMobRootAndHum(target)
    local spotCenter = (tr and tr.Position) or (myRoot and myRoot.Position)

    State.currentTarget = nil
    State.targetIsBoss = false
    State.activeSupineCF = nil
    clearGatherState()
    resetLureBatch()
    clearBossSkillWatchers()

    routeAwayAfterSkip(myRoot, spotCenter, string.format("Cam vinh vien: %s!", meta.name), "Cam Quai")
end

local function getBossRouteGoal(playerPos)
    return getFloorBossGoal(playerPos)
end

local function stepSafeFarm(dt)
    local char, root, hum = getCharRootHum()
    if not char or not root or not hum or hum.Health <= 0 then
        State.activeSupineCF = nil
        State.currentTarget = nil
        clearBossSkillWatchers()
        return
    end
    pulseAntiAfk()

    local curFloor = getCurrentFloorNum()

    -- Manual "Fly to Current Floor Boss" runner
    if State.goBossPadActive then
        State.activeSupineCF = nil
        hum.AutoRotate = true
        local targetPos, bossLabel = getBossRouteGoal(root.Position)
        if not targetPos then
            State.goBossPadActive = false
            State.statusMsg = "Chua tim thay Boss F" .. tostring(curFloor)
            notify("Boss F" .. tostring(curFloor), "Chua tim thay toa do Boss tren tang nay!", 2.5)
            return
        end
        local d = (targetPos - root.Position).Magnitude
        if d <= 14 then
            State.goBossPadActive = false
            surfaceAboveGround(char, root)
            State.statusMsg = "Arrived " .. tostring(bossLabel) .. "!"
            notify("Boss F" .. tostring(curFloor), "Da den khu vuc " .. tostring(bossLabel) .. "!", 2.5)
        else
            moveTowardsPoint(root, hum, targetPos, nil, dt, true)
            State.statusMsg = string.format("Flying -> %s (%.0fm)", tostring(bossLabel), d)
        end
        return
    end

    -- Manual "Fly to Boss / Miniboss Door" runner
    if State.goBossDoorActive then
        State.activeSupineCF = nil
        hum.AutoRotate = true
        if #State.bossTargets == 0 then scanFloorBossDoors() end
        local bEntry = State.bossTargets[State.bossIdx]
        if not bEntry then
            State.goBossDoorActive = false
            State.statusMsg = "Khong co cua Boss F" .. tostring(curFloor)
            return
        end
        local dest = bEntry.proxPos or bEntry.pos
        local d = (dest - root.Position).Magnitude
        if d <= 10 then
            State.goBossDoorActive = false
            root.AssemblyLinearVelocity = Vector3.zero
            hum:MoveTo(root.Position)
            State.statusMsg = "Arrived: " .. bEntry.name
            notify("Boss Tele", "Da toi " .. bEntry.name .. "!", 2.4)
        else
            moveTowardsPoint(root, hum, dest, nil, dt, true)
            State.statusMsg = string.format("Tele -> %s (%.0fm)", bEntry.name, d)
        end
        return
    end

    -- Manual "To WP" runner
    if State.goFieldActive then
        State.activeSupineCF = nil
        hum.AutoRotate = true
        local wpIdx = getValidWaypointIdx(false)
        local wpPart = getWaypointPart(wpIdx)
        if wpPart then
            local targetPos = wpPart.Position + Vector3.new(0, 4, 0)
            local d = (targetPos - root.Position).Magnitude
            if d <= 12 then
                State.goFieldActive = false
                root.AssemblyLinearVelocity = Vector3.zero
                hum:MoveTo(root.Position)
                State.statusMsg = "Arrived W" .. tostring(wpIdx) .. "!"
            else
                moveTowardsPoint(root, hum, targetPos, nil, dt, Config.moveMode == "FlyNoclip")
                State.statusMsg = string.format("Moving -> W%d (%.0fm)", wpIdx, d)
            end
        else
            State.goFieldActive = false
            State.statusMsg = "W" .. tostring(wpIdx) .. " not loaded"
        end
        return
    end

    if Config.autoRetreat then
        local hpPct = hum.Health / math.max(1, hum.MaxHealth)
        if not State.retreating and hpPct <= Config.retreatHpPct then
            State.retreating = true
            clearGatherState()
            local potBtn = findGuiButton({ "MobileConsumeButton" })
            if potBtn then triggerGuiButton(potBtn) end
        elseif State.retreating and hpPct >= Config.resumeHpPct then
            State.retreating = false
        end
        if State.retreating then
            State.activeSupineCF = nil
            hum.AutoRotate = true
            local mRoot = State.currentTarget and getMobRootAndHum(State.currentTarget)
            local safePos = root.Position + Vector3.new(0, 20, 0)
            if mRoot and Config.moveMode == "Walk" then
                local away = root.Position - mRoot.Position
                local flat = Vector3.new(away.X, 0, away.Z)
                local dir = (flat.Magnitude > 0.5) and flat.Unit or Vector3.new(1, 0, 0)
                safePos = root.Position + dir * 24
            end
            moveTowardsPoint(root, hum, safePos, nil, dt, Config.moveMode == "FlyNoclip" or Config.hitPosMode == "Underground")
            State.statusMsg = string.format("Retreat HP %.0f%%...", hpPct * 100)
            return
        end
    end

    -- Manual "Fly to Shop NPC" runner
    if State.goShopActive then
        State.activeSupineCF = nil
        hum.AutoRotate = true
        local entry = State.shopTargets[State.shopIdx]
        if not entry then
            State.goShopActive = false
            State.statusMsg = "No shop selected"
            return
        end
        local targetPos = resolveShopTargetPos(entry, root.Position)
        local d = (targetPos - root.Position).Magnitude
        if d <= 8 then
            State.goShopActive = false
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            hum:MoveTo(root.Position)
            State.statusMsg = "Arrived: " .. entry.name
            notify("Shop Tele", "Da toi " .. entry.name .. "!", 2.5)
        else
            moveTowardsPoint(root, hum, targetPos, nil, dt, true)
            State.statusMsg = string.format("Tele -> %s (%.0fm)", entry.name, d)
        end
        return
    end

    -- Fly strictly away from skipped spot BEFORE picking any nearby mob
    if State.skipMoveGoal then
        if os.clock() >= State.skipMoveUntil then
            State.skipMoveGoal = nil
            State.skipTargetMob = nil
        else
            local tMob = State.skipTargetMob
            local tRoot = (tMob and isMobAliveModel(tMob)) and getMobRootAndHum(tMob) or nil
            if tRoot then
                local tMeta = resolveMobMeta(tMob, false)
                if not isMobOrSpotSkipped(tMob, tRoot.Position, string.lower(tMeta.name)) then
                    State.skipMoveGoal = tRoot.Position
                else
                    State.skipTargetMob = nil
                end
            elseif tMob then
                State.skipTargetMob = nil
            end

            local yOff = (Config.hitPosMode == "Underground") and -Config.underDepth or 4
            local skipDest = State.skipMoveGoal + Vector3.new(0, yOff, 0)
            local dSkip = (skipDest - root.Position).Magnitude
            if dSkip <= 18 then
                State.skipMoveGoal = nil
                if State.skipTargetMob and isMobAliveModel(State.skipTargetMob) then
                    State.currentTarget = State.skipTargetMob
                end
                State.skipTargetMob = nil
            else
                State.activeSupineCF = nil
                hum.AutoRotate = true
                moveTowardsPoint(root, hum, skipDest, nil, dt, Config.moveMode == "FlyNoclip")
                State.statusMsg = string.format("Bo bai -> Tim bai khac (%.0fm)", dSkip)
                return
            end
        end
    end

    local lv = getPlayerLevelExp()
    local floor = curFloor
    local encounterCap = (Config.farmRouteMode == "BossLine")
        and (Config.gomQuai and math.max(Config.encounterRadius, Config.gomRadius) or Config.encounterRadius)
        or Config.farmRange
    local mob, isBoss = findBestMob(root.Position, encounterCap)

    -- If inside a skipped zone (or Boss route unavailable), widen scan so we immediately escape to an unskipped spot
    if not mob and (isMobOrSpotSkipped(nil, root.Position, nil) or not getBossRouteGoal(root.Position)) then
        mob, isBoss = findBestMob(root.Position, Config.farmRange)
    end

    -- If on Floor 2+ near Boss area and nothing in 150m, widen scan slightly so outer mobs near Boss are caught first
    if not mob and floor >= 2 and Config.farmRouteMode == "BossLine" then
        local bossGoal = getBossRouteGoal(root.Position)
        if bossGoal and (root.Position - bossGoal).Magnitude <= 140 then
            mob, isBoss = findBestMob(root.Position, 260)
        end
    end

    -- In Circle mode only: periodically roam current floor Boss area if Auto Boss + enough level
    if Config.farmRouteMode ~= "BossLine" and Config.autoBoss and lv >= Config.bossMinLevel and not isBoss and Config.autoRoamBossPad then
        local now = os.clock()
        local bossPadGoal = getBossRouteGoal(root.Position)
        if bossPadGoal and (now - State.lastBossPadTry > 45) and (root.Position - bossPadGoal).Magnitude > 90 then
            State.lastBossPadTry = now
            State.activeSupineCF = nil
            hum.AutoRotate = true
            State.goBossPadActive = true
            notify("Auto Boss", "Lv." .. lv .. " du dieu kien! Dang bay check Boss F" .. tostring(floor) .. "...", 2.4)
            return
        end
    end

    if not mob then
        State.activeSupineCF = nil
        clearBossSkillWatchers()
        if State.wasSubmerged and Config.moveMode ~= "FlyNoclip" then
            surfaceAboveGround(char, root)
        end
        if Config.farmRouteMode == "BossLine" then
            local bossPos, bossName = getBossRouteGoal(root.Position)
            if bossPos then
                if not State.bossRouteStartPos then
                    State.bossRouteStartPos = root.Position
                end
                local startAnchor = State.bossRouteStartPos
                if (startAnchor - bossPos).Magnitude < 160 then
                    local wpIdx = getValidWaypointIdx(true)
                    local wpAlt = getWaypointPart(wpIdx) or getWaypointPart(0)
                    if wpAlt and (wpAlt.Position - bossPos).Magnitude >= 160 then
                        startAnchor = wpAlt.Position
                    end
                end

                local destPos = bossPos + Vector3.new(0, 7, 0)
                local arrivedRadius = (Config.autoBoss and lv >= Config.bossMinLevel) and 18 or 50
                if State.bossRouteLeg == "ToStart" then
                    destPos = startAnchor + Vector3.new(0, 7, 0)
                    arrivedRadius = 35
                end

                local d = (destPos - root.Position).Magnitude
                if d <= arrivedRadius then
                    if State.bossRouteLeg == "ToBoss" then
                        if Config.autoBoss and lv >= Config.bossMinLevel then
                            root.AssemblyLinearVelocity = Vector3.zero
                            State.statusMsg = string.format("Cho %s respawn...", tostring(bossName))
                        elseif (startAnchor - bossPos).Magnitude >= 160 then
                            State.bossRouteLeg = "ToStart"
                            State.statusMsg = "Toi Boss (bo qua) -> Quay lai duong..."
                        else
                            root.AssemblyLinearVelocity = Vector3.zero
                            State.statusMsg = "Gan Boss (tat Auto Boss) | Cho quai..."
                        end
                    else
                        State.bossRouteLeg = "ToBoss"
                        State.statusMsg = "Tiep tuc bay thang -> Boss..."
                    end
                else
                    moveTowardsPoint(root, hum, destPos, nil, dt, Config.moveMode == "FlyNoclip")
                    State.statusMsg = string.format(
                        "%s (%.0fm) | %s",
                        State.bossRouteLeg == "ToBoss" and ("Bay -> " .. tostring(bossName)) or "Bay -> Duong Nguoc",
                        d,
                        floor >= 2 and "F2: Xa Boss" or "Gap quai dung danh"
                    )
                end
            else
                State.statusMsg = "Chua thay toa do Boss tren tang nay"
            end
        elseif Config.moveMode == "FlyNoclip" then
            local availWps = {}
            if floor == 1 then
                for _, idx in ipairs(FIELD_SEARCH_ORDER) do
                    if getWaypointPart(idx) then table.insert(availWps, idx) end
                end
            end
            if #availWps == 0 then
                for _, idx in ipairs(getAvailableWaypointIndices()) do
                    if idx >= 1 then table.insert(availWps, idx) end
                end
                if #availWps == 0 then availWps = getAvailableWaypointIndices() end
            end
            if State.autoSearchIdx > #availWps then State.autoSearchIdx = 1 end
            local wpNum = availWps[State.autoSearchIdx] or 1
            local wpPart = getWaypointPart(wpNum)
            if wpPart then
                local searchPos = wpPart.Position + Vector3.new(0, 6, 0)
                local d = (searchPos - root.Position).Magnitude
                if d <= 14 then
                    State.autoSearchIdx = (State.autoSearchIdx % #availWps) + 1
                else
                    moveTowardsPoint(root, hum, searchPos, nil, dt, true)
                end
                State.statusMsg = string.format("Scan F%d W%d (%.0fm)...", floor, wpNum, d)
            else
                State.autoSearchIdx = (State.autoSearchIdx % math.max(1, #availWps)) + 1
                State.statusMsg = "0 Mobs nearby; scanning..."
            end
        else
            State.statusMsg = "0 Mobs nearby (Switch Fly+Noclip)"
        end
        return
    end

    local mRoot, mHum = getMobRootAndHum(mob)
    if not mRoot or not mHum then
        State.activeSupineCF = nil
        State.currentTarget = nil
        return
    end
    State.skipMoveGoal = nil

    local meta = resolveMobMeta(mob, false)
    ensureWeaponDrawn(char)
    if not meta.isBoss and State.bossWatchedModel then
        clearBossSkillWatchers()
    end

    -- Mode 2: Server-Safe Aggro Lure + Underground Cleave (non-Boss only)
    if Config.gomQuai and Config.gomMode == "AggroLure" and not meta.isBoss then
        local now = os.clock()
        if State.lurePhase == "lure" then
            if #State.lureBatch == 0 then
                local seed = mRoot.Position
                local pack = collectGatherMobs(seed, Config.gomRadius, 5)
                for _, it in ipairs(pack) do
                    table.insert(State.lureBatch, it.mob)
                end
                State.lureIdx = 1
                State.lureStepUntil = now + 1.15
                State.lureCenter = seed
                State.gatherStats.total = #State.lureBatch
            end

            while State.lureIdx <= #State.lureBatch do
                local lm = State.lureBatch[State.lureIdx]
                local lr = lm and isMobAliveModel(lm) and getMobRootAndHum(lm)
                if lr then
                    local pokePos = lr.Position + Vector3.new(0, 2.2, 0)
                    local dPoke = (pokePos - root.Position).Magnitude
                    State.activeSupineCF = nil
                    hum.AutoRotate = true
                    State.gatherStats.phase = string.format("lure %d/%d", State.lureIdx, #State.lureBatch)
                    State.statusMsg = string.format("Du Quai %d/%d (%.0fm)", State.lureIdx, #State.lureBatch, dPoke)
                    if dPoke <= 8.5 then
                        if now - State.lastAttackTime >= 0.30 then
                            State.lastAttackTime = now
                            triggerRealAttack(hum)
                        end
                        if now >= State.lureStepUntil - 0.85 then
                            State.lureIdx = State.lureIdx + 1
                            State.lureStepUntil = now + 1.15
                        else
                            moveTowardsPoint(root, hum, pokePos, lr.Position, dt, true)
                        end
                    elseif now >= State.lureStepUntil then
                        State.lureIdx = State.lureIdx + 1
                        State.lureStepUntil = now + 1.15
                    else
                        moveTowardsPoint(root, hum, pokePos, lr.Position, dt, true)
                    end
                    return
                else
                    State.lureIdx = State.lureIdx + 1
                    State.lureStepUntil = now + 1.15
                end
            end

            local center = State.lureCenter or mRoot.Position
            if not State.lureConvergeUntil then
                State.lureConvergeUntil = now + 0.70
            end
            if now < State.lureConvergeUntil then
                State.activeSupineCF = nil
                hum.AutoRotate = true
                State.gatherStats.phase = "converging"
                State.statusMsg = "Gom quai vao tam..."
                moveTowardsPoint(root, hum, center + Vector3.new(0, 2.5, 0), center, dt, true)
                return
            end
            State.lureConvergeUntil = nil
            State.lurePhase = "cleave"
            State.lureCleaveUntil = now + 5.5
            State.gatherAnchor = center
        end

        if State.lurePhase == "cleave" then
            local sumPos = Vector3.zero
            local aliveInPack = 0
            local minY = math.huge
            local centerRef = State.lureCenter or mRoot.Position
            for _, lm in ipairs(State.lureBatch) do
                if isMobAliveModel(lm) then
                    local lr = getMobRootAndHum(lm)
                    if lr and (lr.Position - centerRef).Magnitude <= 26 then
                        sumPos = sumPos + lr.Position
                        if lr.Position.Y < minY then minY = lr.Position.Y end
                        aliveInPack = aliveInPack + 1
                    end
                end
            end

            if aliveInPack == 0 or now >= State.lureCleaveUntil then
                resetLureBatch()
                State.gatherAnchor = nil
                State.activeSupineCF = nil
                return
            end

            local centroid = Vector3.new(sumPos.X / aliveInPack, minY, sumPos.Z / aliveInPack)
            State.gatherStats.total = aliveInPack
            State.gatherStats.phase = string.format("cleave x%d", aliveInPack)
            mRoot = { Position = centroid, CFrame = CFrame.new(centroid) }
        end
    end

    local mobPos = (Config.gomQuai and Config.gomMode == "Vacuum" and not meta.isBoss and State.gatherAnchor) or mRoot.Position
    local myPos = root.Position
    local flatDelta = Vector3.new(mobPos.X - myPos.X, 0, mobPos.Z - myPos.Z)

    local bossUsingSkill, bossSkillTag = false, ""
    if meta.isBoss and Config.bossSkillDodge then
        bossUsingSkill, bossSkillTag = checkBossSkillActive(mob, mRoot)
    end
    local extraDepth = (bossUsingSkill and Config.bossSkillExtraDepth) or 0
    local effUnderDepth = Config.underDepth + extraDepth
    local sinkUnder = (Config.hitPosMode == "Underground") or (meta.isBoss and bossUsingSkill)

    local useCFramePos = (Config.moveMode == "FlyNoclip") or sinkUnder
    local standPos
    local supineCF = nil
    if sinkUnder then
        local horiz = Vector3.new(mRoot.CFrame.LookVector.X, 0, mRoot.CFrame.LookVector.Z)
        if horiz.Magnitude < 0.05 then
            horiz = flatDelta
        end
        if horiz.Magnitude < 0.05 then
            horiz = Vector3.new(0, 0, -1)
        else
            horiz = horiz.Unit
        end
        -- Lie supine directly underneath mob; when Boss uses skill, sink extra +3-4m and restore to Config.underDepth when ended
        local baseDepth = (Config.hitPosMode == "Underground") and Config.underDepth or 4.5
        effUnderDepth = baseDepth + extraDepth
        standPos = Vector3.new(mobPos.X, mobPos.Y - effUnderDepth, mobPos.Z) - horiz * 0.65
        supineCF = CFrame.lookAt(standPos, mobPos, Vector3.new(0, 1, 0))
        State.wasSubmerged = true
    else
        State.activeSupineCF = nil
        hum.AutoRotate = true
        if State.wasSubmerged then
            surfaceAboveGround(char, root)
        end
        standPos = mobPos - mRoot.CFrame.LookVector * Config.standOffset
        standPos = Vector3.new(standPos.X, mobPos.Y + 0.5, standPos.Z)
    end

    local distToStand = (standPos - myPos).Magnitude
    local distToMob = (mobPos - myPos).Magnitude
    local atkRangeEff = sinkUnder and math.max(Config.attackRange, effUnderDepth + 4.5) or Config.attackRange

    local snapLimit = (getCurrentFloorNum() >= 2 and Config.safeFloor2Cap) and 0.65 or 2.2
    if distToMob > atkRangeEff or distToStand > snapLimit then
        State.activeSupineCF = nil
        moveTowardsPoint(root, hum, standPos, mobPos, dt, useCFramePos)
        if distToMob <= atkRangeEff then
            local now = os.clock()
            if Config.autoSkill then triggerSkillSafe() end
            if now >= State.skillPauseM1Until and now - State.lastAttackTime >= State.nextAttackDelay then
                State.lastAttackTime = now
                State.nextAttackDelay = 0.36 + math.random() * 0.14
                triggerRealAttack(hum)
            end
        end
        local bossTag = (meta.isBoss and bossUsingSkill) and string.format("[SKILL! -%.1fm] ", effUnderDepth) or (meta.isBoss and "[BOSS] " or "-> ")
        State.statusMsg = string.format("%s%s (%.0fm)", bossTag, meta.name, distToMob)
    else
        if sinkUnder and supineCF then
            local deltaHold = (supineCF.Position - myPos).Magnitude
            if deltaHold > snapLimit then
                State.activeSupineCF = nil
                moveTowardsPoint(root, hum, standPos, mobPos, dt, true)
            else
                hum.AutoRotate = false
                State.activeSupineCF = supineCF
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
                root.CFrame = supineCF
            end
        elseif useCFramePos then
            State.activeSupineCF = nil
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            local flatAim = Vector3.new(mobPos.X, standPos.Y, mobPos.Z)
            if (flatAim - standPos).Magnitude > 0.15 then
                root.CFrame = CFrame.lookAt(standPos, flatAim)
            else
                root.CFrame = CFrame.new(standPos) * (root.CFrame - root.CFrame.Position)
            end
        else
            State.activeSupineCF = nil
            if flatDelta.Magnitude > 0.2 then
                root.CFrame = CFrame.lookAt(myPos, Vector3.new(mobPos.X, myPos.Y, mobPos.Z))
            end
            hum:MoveTo(myPos)
        end

        local now = os.clock()
        if Config.autoSkill then triggerSkillSafe() end
        if now >= State.skillPauseM1Until and now - State.lastAttackTime >= State.nextAttackDelay then
            State.lastAttackTime = now
            State.nextAttackDelay = 0.36 + math.random() * 0.14
            triggerRealAttack(hum)
        end
        if meta.isBoss and bossUsingSkill then
            State.statusMsg = string.format("[BOSS SKILL:%s -%.1fm] %s (%d/%d)", bossSkillTag ~= "" and bossSkillTag or "Dodge", effUnderDepth, meta.name, math.floor(mHum.Health), math.floor(mHum.MaxHealth))
        else
            State.statusMsg = string.format("%s %s (%d/%d)", meta.isBoss and "[BOSS]" or "Hit", meta.name, math.floor(mHum.Health), math.floor(mHum.MaxHealth))
        end
    end
end

-- =========================================================================
-- 6. OPTIONAL 10s COMBAT-ONLY REMOTE LOGGER
-- =========================================================================
local function fmtCombatArgs(packed)
    local out = {}
    for i = 1, packed.n do
        local v = packed[i]
        local t = typeof(v)
        if t == "Instance" then
            table.insert(out, v:GetFullName() .. "(" .. v.ClassName .. ")")
        elseif t == "Vector3" then
            table.insert(out, string.format("V3(%.1f,%.1f,%.1f)", v.X, v.Y, v.Z))
        elseif t == "CFrame" then
            table.insert(out, string.format("CF(%.1f,%.1f,%.1f)", v.Position.X, v.Position.Y, v.Position.Z))
        elseif t == "string" then
            table.insert(out, string.format("%q", #v > 60 and string.sub(v, 1, 60) .. "..." or v))
        else
            table.insert(out, tostring(v))
        end
    end
    return table.concat(out, ", ")
end

local function runCombatRemoteCapture10s()
    if State.combatLogging then return end
    if not fn_hookfunction then
        State.statusMsg = "No hookfunction for Combat Log"
        return
    end
    State.combatLogging = true
    State.combatLogs = {}
    State.statusMsg = "Combat Log ON (10s): Hit a mob!"
    notify("Combat Log", "Dang ghi remote trong 10s — hay danh 1 quai!", 3)

    if not State.combatHookInstalled then
        local dummyRE = Instance.new("RemoteEvent")
        local dummyRF = Instance.new("RemoteFunction")
        local reFire = dummyRE.FireServer
        local rfInvoke = dummyRF.InvokeServer
        dummyRE:Destroy()
        dummyRF:Destroy()

        local ok1, old1 = pcall(fn_hookfunction, reFire, fn_newcclosure(function(self, ...)
            if State.combatLogging and typeof(self) == "Instance" and self:IsA("RemoteEvent") then
                local n = self.Name
                if n == "DamageMob" or n == "SwordSkillActive" or n == "ClaimMaterial" or n == "CombatAction" or string.find(n, "Sword", 1, true) or string.find(n, "Damage", 1, true) then
                    local packed = table.pack(...)
                    table.insert(State.combatLogs, string.format("[%.2f] RE:%s(%s)", os.clock(), n, fmtCombatArgs(packed)))
                end
            end
            return State.oldFireServer(self, ...)
        end))
        if ok1 and typeof(old1) == "function" then State.oldFireServer = old1 end

        local ok2, old2 = pcall(fn_hookfunction, rfInvoke, fn_newcclosure(function(self, ...)
            if State.combatLogging and typeof(self) == "Instance" and self:IsA("RemoteFunction") then
                local n = self.Name
                if n == "SwordConn" or n == "UseSwordSkill" or n == "DamageMob" or string.find(n, "Sword", 1, true) or string.find(n, "Combat", 1, true) then
                    local packed = table.pack(...)
                    table.insert(State.combatLogs, string.format("[%.2f] RF:%s(%s)", os.clock(), n, fmtCombatArgs(packed)))
                end
            end
            return State.oldInvokeServer(self, ...)
        end))
        if ok2 and typeof(old2) == "function" then State.oldInvokeServer = old2 end
        State.combatHookInstalled = true
    end

    task.delay(10, function()
        State.combatLogging = false
        if State.unloaded then return end
        local body = "=== SBO:R Combat Capture ===\n" .. (#State.combatLogs > 0 and table.concat(State.combatLogs, "\n") or "(No matching remotes)")
        if fn_writefile then
            pcall(function()
                if fn_isfolder and fn_makefolder and not fn_isfolder("AI_GameDump") then
                    fn_makefolder("AI_GameDump")
                end
                fn_writefile("AI_GameDump/sbor_combat_capture.txt", body)
            end)
        end
        State.statusMsg = "Saved " .. #State.combatLogs .. " combat calls"
        notify("Combat Log", "Da luu " .. #State.combatLogs .. " remote call!", 2.8)
    end)
end

-- Safe read-only Combat & Hitbox script diagnostic (no __namecall hook)
local function dumpCombatScriptsOnce(force)
    if State.combatDumping then return end
    if State.combatDumped and not force then return end
    if not fn_writefile then return end
    State.combatDumping = true

    pcall(function()
        local lines = {}
        table.insert(lines, "=== SBO:R Combat & Multi-Hit Diagnostic ===")

        local char = LocalPlayer.Character
        if char then
            for _, wName in ipairs({ "Sword", "Sword2" }) do
                local sword = char:FindFirstChild(wName) or (wName == "Sword" and char:FindFirstChildOfClass("Tool") or nil)
                if sword then
                    table.insert(lines, "Weapon[" .. wName .. "]: " .. sword:GetFullName() .. " (" .. sword.ClassName .. ")")
                    for _, d in ipairs(sword:GetDescendants()) do
                        if d:IsA("BasePart") then
                            table.insert(lines, string.format("  Part %s (%s) Size=(%.2f,%.2f,%.2f) Touch=%s Query=%s Massless=%s",
                                d.Name, d.ClassName, d.Size.X, d.Size.Y, d.Size.Z, tostring(d.CanTouch), tostring(d.CanQuery), tostring(d.Massless)))
                        elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") then
                            local p0 = d.Part0 and d.Part0:GetFullName() or "nil"
                            local p1 = d.Part1 and d.Part1:GetFullName() or "nil"
                            table.insert(lines, string.format("  Joint %s (%s) P0=%s -> P1=%s", d.Name, d.ClassName, p0, p1))
                        end
                    end
                elseif wName == "Sword" then
                    table.insert(lines, "Weapon[Sword]: nil (chua rut kiem)")
                end
            end
        end

        local pStats = LocalPlayer:FindFirstChild("PlayerStats")
        local wStat = pStats and pStats:FindFirstChild("Weapon")
        if wStat then
            table.insert(lines, "EquippedStat: " .. tostring(wStat.Value))
            local assets = ReplicatedStorage:FindFirstChild("Assets")
            if assets then
                for _, folderName in ipairs({ "Weapons", "Weapon", "Items", "Models" }) do
                    local f = assets:FindFirstChild(folderName)
                    local item = f and f:FindFirstChild(tostring(wStat.Value), true)
                    if item then
                        local attrs = {}
                        for ak, av in pairs(item:GetAttributes()) do
                            table.insert(attrs, tostring(ak) .. "=" .. tostring(av))
                        end
                        local kids = {}
                        for _, c in ipairs(item:GetChildren()) do
                            local cv = (c:IsA("ValueBase") and ("=" .. tostring(c.Value))) or ""
                            table.insert(kids, c.Name .. "(" .. c.ClassName .. cv .. ")")
                        end
                        table.insert(lines, "AssetWeapon: " .. item:GetFullName() .. " Attrs={" .. table.concat(attrs, ", ") .. "} Children={" .. table.concat(kids, ", ") .. "}")
                        break
                    end
                end
            end
        end

        local atkBtn = findGuiButton({ "MobileAttackButton" })
        if atkBtn and fn_getconnections then
            table.insert(lines, "-- MobileAttackButton: " .. atkBtn:GetFullName() .. " --")
            for _, sName in ipairs({ "MouseButton1Down", "Activated", "MouseButton1Click", "TouchTap", "InputBegan" }) do
                local okS, sig = pcall(function() return atkBtn[sName] end)
                if okS and sig then
                    local okC, conns = pcall(fn_getconnections, sig)
                    if okC and type(conns) == "table" and #conns > 0 then
                        table.insert(lines, string.format("  Signal %s: %d conn(s)", sName, #conns))
                        for ci, c in ipairs(conns) do
                            local fn = c and c.Function
                            if type(fn) == "function" then
                                local info = fn_getinfo and safeCall(fn_getinfo, fn) or nil
                                local src = info and tostring(info.short_src or info.source or "?") or "?"
                                table.insert(lines, string.format("    [%d] src=%s name=%s", ci, src, tostring(info and info.name or "")))
                                if fn_getconstants and not (fn_iscclosure and fn_iscclosure(fn)) then
                                    local okK, ks = pcall(fn_getconstants, fn)
                                    if okK and type(ks) == "table" then
                                        local kParts = {}
                                        for k, v in pairs(ks) do
                                            if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then
                                                table.insert(kParts, tostring(k) .. "=" .. string.sub(tostring(v), 1, 40))
                                            end
                                        end
                                        table.insert(lines, "      Consts: " .. table.concat(kParts, ", "))
                                    end
                                end
                                if fn_getupvalues and not (fn_iscclosure and fn_iscclosure(fn)) then
                                    local okU, ups = pcall(fn_getupvalues, fn)
                                    if okU and type(ups) == "table" then
                                        local uParts = {}
                                        for k, v in pairs(ups) do
                                            table.insert(uParts, tostring(k) .. "=" .. typeof(v) .. "(" .. string.sub(tostring(v), 1, 32) .. ")")
                                        end
                                        table.insert(lines, "      Upvals: " .. table.concat(uParts, ", "))
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        -- Scan Lua closures: Pass 1 high-priority DamageMob / SwordConn / Overlap / Range, Pass 2 BladePart / CombatAction
        if fn_getgc and fn_getconstants then
            table.insert(lines, "-- GC Combat Closures (Unlimited Priority Pass) --")
            local okG, objs = pcall(fn_getgc, false)
            local mySrc = fn_getinfo and safeCall(function() return fn_getinfo(function() end).short_src end) or nil
            local prioKeys = {
                DamageMob = true, SwordConn = true, MaxTargets = true, OneHit = true,
                GetPartsInPart = true, GetPartBoundsInBox = true, GetPartBoundsInRadius = true,
                OverlapParams = true, hitbox = true, Hitbox = true, Reach = true, reach = true,
                Touched = true, TouchEnded = true, bodyReach = true,
            }
            local secKeys = {
                CombatAction = true, RayTouchPart = true, RayService = true, BladePart = true,
                SwordSkillActive = true, UseSwordSkill = true, candamage = true, slashDeb = true,
            }
            local prioList, secList = {}, {}
            if okG and type(objs) == "table" then
                for _, obj in ipairs(objs) do
                    if type(obj) == "function" and not (fn_iscclosure and safeCall(fn_iscclosure, obj)) then
                        local okK, ks = pcall(fn_getconstants, obj)
                        if okK and type(ks) == "table" then
                            local pk, sk = nil, nil
                            for _, v in pairs(ks) do
                                if type(v) == "string" then
                                    if prioKeys[v] and not pk then pk = v end
                                    if secKeys[v] and not sk then sk = v end
                                end
                            end
                            if pk or sk then
                                local info = fn_getinfo and safeCall(fn_getinfo, obj) or nil
                                local src = info and tostring(info.short_src or "?") or "?"
                                if not mySrc or src ~= mySrc then
                                    local rec = { obj = obj, key = pk or sk, ks = ks, info = info, src = src }
                                    if pk then
                                        table.insert(prioList, rec)
                                    elseif #secList < 35 then
                                        table.insert(secList, rec)
                                    end
                                end
                            end
                        end
                    end
                end
            end

            local function emitGcRec(idx, tag, rec)
                local kParts = {}
                for k, v in pairs(rec.ks) do
                    if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then
                        table.insert(kParts, tostring(k) .. "=" .. string.sub(tostring(v), 1, 44))
                    end
                end
                table.insert(lines, string.format("  [%s#%d hit=%s] src=%s line=%s",
                    tag, idx, rec.key, rec.src, tostring(rec.info and (rec.info.currentline or rec.info.linedefined) or "?")))
                table.insert(lines, "    Consts: " .. table.concat(kParts, ", "))
                if tag == "PRIO" and fn_getupvalues then
                    local okU, ups = pcall(fn_getupvalues, rec.obj)
                    if okU and type(ups) == "table" then
                        local uParts = {}
                        for k, v in pairs(ups) do
                            table.insert(uParts, tostring(k) .. "=" .. typeof(v) .. "(" .. string.sub(tostring(v), 1, 36) .. ")")
                        end
                        if #uParts > 0 then
                            table.insert(lines, "    Upvals: " .. table.concat(uParts, ", "))
                        end
                    end
                end
            end

            table.insert(lines, "  Total PRIO hits: " .. #prioList .. " | SEC hits sampled: " .. #secList)
            for i, rec in ipairs(prioList) do
                if i > 60 then break end
                emitGcRec(i, "PRIO", rec)
            end
            for i, rec in ipairs(secList) do
                emitGcRec(i, "SEC", rec)
            end
        end

        -- Decompile missing / previously-truncated SBO:R combat scripts WITHOUT 30KB cutoff
        if fn_decompile then
            local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
            local chud = pgui and pgui:FindFirstChild("CombatHUD")
            local cli = pgui and pgui:FindFirstChild("CLIENT")
            local rt = cli and cli:FindFirstChild("Runtime")
            local cfeel = pgui and pgui:FindFirstChild("CombatFeel")
            local mods = ReplicatedStorage:FindFirstChild("Modules")
            local mShared = mods and mods:FindFirstChild("Shared")
            local cfMod = mShared and mShared:FindFirstChild("CombatFeel")

            local targets = {
                { "CLIENT.M06_WeaponPrime", rt and rt:FindFirstChild("M06_WeaponPrime") },
                { "CLIENT.SkillKitClient", rt and rt:FindFirstChild("SkillKitClient") },
                { "CLIENT.M23_RemotesItemOps", rt and rt:FindFirstChild("M23_RemotesItemOps") },
                { "CLIENT.M18_InputKeyDown", rt and rt:FindFirstChild("M18_InputKeyDown") },
                { "CombatHUD.CombatClient [FULL]", chud and chud:FindFirstChild("CombatClient") },
                { "CLIENT.M20_TargetingCombat [FULL]", rt and rt:FindFirstChild("M20_TargetingCombat") },
                { "CombatFeel.CombatFeelClient", cfeel and cfeel:FindFirstChild("CombatFeelClient") },
                { "Modules.Shared.CombatFeel", cfMod },
                { "Modules.Shared.CombatFeel.Predict", cfMod and cfMod:FindFirstChild("Predict") },
                { "Modules.Shared.CombatFeel.Util", cfMod and cfMod:FindFirstChild("Util") },
            }

            for _, pair in ipairs(targets) do
                if State.unloaded then break end
                local label, scr = pair[1], pair[2]
                if scr then
                    local okD, src = pcall(fn_decompile, scr)
                    local s = okD and tostring(src or "") or ("ERR: " .. tostring(src))
                    if #s > 250000 then
                        s = string.sub(s, 1, 250000) .. "\n-- [TRUNCATED " .. #s .. " bytes]"
                    end
                    table.insert(lines, "\n==== " .. label .. " (ok=" .. tostring(okD) .. ", len=" .. #s .. ") ====")
                    table.insert(lines, s)
                    task.wait(0.20)
                else
                    table.insert(lines, "\n==== " .. label .. " (NOT FOUND) ====")
                end
            end
        end

        if fn_isfolder and fn_makefolder and not fn_isfolder("AI_GameDump") then
            fn_makefolder("AI_GameDump")
        end
        fn_writefile("AI_GameDump/sbor_combat_debug.txt", table.concat(lines, "\n"))
        State.combatDumped = true
        if force then
            notify("Combat Debug", "Da luu AI_GameDump/sbor_combat_debug.txt!", 2.8)
        end
    end)

    State.combatDumping = false
end

-- =========================================================================
-- 7. FLUENT DARK UI ("monica") — SIDEBAR + CARDS + TOGGLES + FLOAT PILL + [X]
-- =========================================================================
local UI = {}

local function buildUiWindow()
local guiRoot = (fn_gethui and safeCall(fn_gethui)) or safeCall(function() return CoreGui end) or LocalPlayer:WaitForChild("PlayerGui")
local oldGui = guiRoot:FindFirstChild("MonicaSborHub")
if oldGui then oldGui:Destroy() end

local sg = Instance.new("ScreenGui")
sg.Name = "MonicaSborHub"
sg.ResetOnSpawn = false
sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
sg.DisplayOrder = 999
sg.Parent = guiRoot
State.uiSg = sg

local C = {
    bgMain     = Color3.fromRGB(20, 22, 30),
    bgSide     = Color3.fromRGB(16, 18, 25),
    bgHeader   = Color3.fromRGB(23, 26, 36),
    bgCard     = Color3.fromRGB(30, 34, 46),
    bgCardAlt  = Color3.fromRGB(36, 41, 56),
    border     = Color3.fromRGB(50, 56, 74),
    accent     = Color3.fromRGB(34, 197, 94),
    accentDark = Color3.fromRGB(21, 128, 61),
    amber      = Color3.fromRGB(245, 158, 11),
    red        = Color3.fromRGB(220, 38, 38),
    textMain   = Color3.fromRGB(241, 245, 249),
    textSub    = Color3.fromRGB(148, 163, 184),
    offTrack   = Color3.fromRGB(58, 65, 84),
}

local function addCorner(obj, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = obj
    return c
end

local function addStroke(obj, col, th, tr)
    local s = Instance.new("UIStroke")
    s.Color = col or C.border
    s.Thickness = th or 1
    s.Transparency = tr or 0.25
    s.Parent = obj
    return s
end

-- Helper: Make any GuiObject draggable without breaking clicks
local function makeDraggable(handle, target)
    local dragging, dragInput, dragStart, startPos
    trackConn(handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = target.Position
            dragInput = input
        end
    end))
    trackConn(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
    trackConn(UserInputService.InputEnded:Connect(function(input)
        if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
end

-- Compute safe responsive size for Android phone landscape
local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(900, 420)
local winW = math.clamp(math.floor(vp.X * 0.62), 400, 500)
local winH = math.clamp(math.floor(vp.Y * 0.72), 265, 315)

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainWindow"
mainFrame.Size = UDim2.fromOffset(winW, winH)
mainFrame.Position = UDim2.new(0.5, -math.floor(winW / 2), 0.5, -math.floor(winH / 2))
mainFrame.BackgroundColor3 = C.bgMain
mainFrame.BackgroundTransparency = 0.05
mainFrame.BorderSizePixel = 0
mainFrame.ClipsDescendants = true
mainFrame.Parent = sg
addCorner(mainFrame, 12)
addStroke(mainFrame, C.border, 1.2, 0.15)

-- Floating Show/Hide Pill ("monica") on the left edge (draggable)
local floatToggle = Instance.new("TextButton")
floatToggle.Name = "MonicaTogglePill"
floatToggle.Size = UDim2.fromOffset(88, 32)
floatToggle.Position = UDim2.new(0, 12, 0.24, 0)
floatToggle.BackgroundColor3 = C.bgSide
floatToggle.BackgroundTransparency = 0.06
floatToggle.Text = ""
floatToggle.AutoButtonColor = false
floatToggle.Parent = sg
addCorner(floatToggle, 16)
local floatStroke = addStroke(floatToggle, C.accent, 1.4, 0.15)

local floatBadge = Instance.new("Frame")
floatBadge.Size = UDim2.fromOffset(20, 20)
floatBadge.Position = UDim2.new(0, 6, 0.5, -10)
floatBadge.BackgroundColor3 = C.accent
floatBadge.Parent = floatToggle
addCorner(floatBadge, 10)

local floatBadgeTxt = Instance.new("TextLabel")
floatBadgeTxt.Size = UDim2.fromScale(1, 1)
floatBadgeTxt.BackgroundTransparency = 1
floatBadgeTxt.Font = Enum.Font.GothamBlack
floatBadgeTxt.TextSize = 11
floatBadgeTxt.TextColor3 = Color3.fromRGB(15, 23, 42)
floatBadgeTxt.Text = "M"
floatBadgeTxt.Parent = floatBadge

local floatLbl = Instance.new("TextLabel")
floatLbl.Position = UDim2.new(0, 30, 0, 0)
floatLbl.Size = UDim2.new(1, -34, 1, 0)
floatLbl.BackgroundTransparency = 1
floatLbl.Font = Enum.Font.GothamBold
floatLbl.TextSize = 12
floatLbl.TextColor3 = C.textMain
floatLbl.TextXAlignment = Enum.TextXAlignment.Left
floatLbl.Text = "monica"
floatLbl.Parent = floatToggle

-- Drag + tap detection for floating pill
do
    local startPos, dragStart, dragging, movedDist = nil, nil, false, 0
    trackConn(floatToggle.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragStart = inp.Position
            startPos = floatToggle.Position
            movedDist = 0
        end
    end))
    trackConn(UserInputService.InputChanged:Connect(function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = inp.Position - dragStart
            movedDist = d.Magnitude
            if movedDist > 5 then
                floatToggle.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
            end
        end
    end))
    trackConn(UserInputService.InputEnded:Connect(function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1) then
            dragging = false
            if movedDist <= 7 then
                State.menuVisible = not State.menuVisible
                mainFrame.Visible = State.menuVisible
                floatStroke.Color = State.menuVisible and C.accent or C.textSub
            end
        end
    end))
end

-- Header Bar
local header = Instance.new("Frame")
header.Name = "Header"
header.Size = UDim2.new(1, 0, 0, 40)
header.BackgroundColor3 = C.bgHeader
header.BorderSizePixel = 0
header.Parent = mainFrame
makeDraggable(header, mainFrame)

local headerDivider = Instance.new("Frame")
headerDivider.Position = UDim2.new(0, 0, 1, -1)
headerDivider.Size = UDim2.new(1, 0, 0, 1)
headerDivider.BackgroundColor3 = C.border
headerDivider.BackgroundTransparency = 0.3
headerDivider.BorderSizePixel = 0
headerDivider.Parent = header

local brandIcon = Instance.new("Frame")
brandIcon.Size = UDim2.fromOffset(24, 24)
brandIcon.Position = UDim2.new(0, 10, 0.5, -12)
brandIcon.BackgroundColor3 = C.accent
brandIcon.Parent = header
addCorner(brandIcon, 7)

local brandLetter = Instance.new("TextLabel")
brandLetter.Size = UDim2.fromScale(1, 1)
brandLetter.BackgroundTransparency = 1
brandLetter.Font = Enum.Font.GothamBlack
brandLetter.TextSize = 13
brandLetter.TextColor3 = Color3.fromRGB(15, 23, 42)
brandLetter.Text = "M"
brandLetter.Parent = brandIcon

local brandTitle = Instance.new("TextLabel")
brandTitle.Position = UDim2.new(0, 42, 0, 4)
brandTitle.Size = UDim2.new(0, 130, 0, 18)
brandTitle.BackgroundTransparency = 1
brandTitle.Font = Enum.Font.GothamBold
brandTitle.TextSize = 14
brandTitle.TextColor3 = C.textMain
brandTitle.TextXAlignment = Enum.TextXAlignment.Left
brandTitle.Text = "monica"
brandTitle.Parent = header

local brandSub = Instance.new("TextLabel")
brandSub.Position = UDim2.new(0, 42, 0, 20)
brandSub.Size = UDim2.new(1, -85, 0, 15)
brandSub.BackgroundTransparency = 1
brandSub.Font = Enum.Font.GothamMedium
brandSub.TextSize = 10
brandSub.TextColor3 = C.accent
brandSub.TextXAlignment = Enum.TextXAlignment.Left
brandSub.Text = "SBO:R | Adonis Bypass"
brandSub.Parent = header

-- Hide Button (-)
local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.fromOffset(26, 26)
minBtn.Position = UDim2.new(1, -34, 0.5, -13)
minBtn.BackgroundColor3 = C.bgCard
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 15
minBtn.TextColor3 = C.textMain
minBtn.Text = "-"
minBtn.Parent = header
addCorner(minBtn, 7)
addStroke(minBtn, C.border, 1, 0.35)

-- Body: Left Sidebar + Right Content
local sidebarW = 114
local sidebar = Instance.new("ScrollingFrame")
sidebar.Name = "Sidebar"
sidebar.Position = UDim2.new(0, 0, 0, 40)
sidebar.Size = UDim2.new(0, sidebarW, 1, -62)
sidebar.BackgroundColor3 = C.bgSide
sidebar.BorderSizePixel = 0
sidebar.ScrollBarThickness = 2
sidebar.CanvasSize = UDim2.new(0, 0, 0, 0)
sidebar.AutomaticCanvasSize = Enum.AutomaticSize.Y
sidebar.Parent = mainFrame

local sidePad = Instance.new("UIPadding")
sidePad.PaddingTop = UDim.new(0, 5)
sidePad.PaddingLeft = UDim.new(0, 8)
sidePad.PaddingRight = UDim.new(0, 8)
sidePad.PaddingBottom = UDim.new(0, 5)
sidePad.Parent = sidebar

local sideLayout = Instance.new("UIListLayout")
sideLayout.Padding = UDim.new(0, 3)
sideLayout.SortOrder = Enum.SortOrder.LayoutOrder
sideLayout.Parent = sidebar

local sideDivider = Instance.new("Frame")
sideDivider.Position = UDim2.new(0, sidebarW, 0, 40)
sideDivider.Size = UDim2.new(0, 1, 1, -62)
sideDivider.BackgroundColor3 = C.border
sideDivider.BackgroundTransparency = 0.35
sideDivider.BorderSizePixel = 0
sideDivider.Parent = mainFrame

local contentArea = Instance.new("Frame")
contentArea.Name = "ContentArea"
contentArea.Position = UDim2.new(0, sidebarW + 1, 0, 40)
contentArea.Size = UDim2.new(1, -(sidebarW + 1), 1, -62)
contentArea.BackgroundTransparency = 1
contentArea.ClipsDescendants = true
contentArea.Parent = mainFrame

local pageTitleLbl = Instance.new("TextLabel")
pageTitleLbl.Position = UDim2.new(0, 12, 0, 6)
pageTitleLbl.Size = UDim2.new(1, -24, 0, 20)
pageTitleLbl.BackgroundTransparency = 1
pageTitleLbl.Font = Enum.Font.GothamBold
pageTitleLbl.TextSize = 13
pageTitleLbl.TextColor3 = C.textMain
pageTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
pageTitleLbl.Text = "Farm"
pageTitleLbl.Parent = contentArea

-- Footer Status Strip inside Window
local footerBar = Instance.new("Frame")
footerBar.Position = UDim2.new(0, 0, 1, -22)
footerBar.Size = UDim2.new(1, 0, 0, 22)
footerBar.BackgroundColor3 = C.bgSide
footerBar.BorderSizePixel = 0
footerBar.Parent = mainFrame

local footerLine = Instance.new("Frame")
footerLine.Size = UDim2.new(1, 0, 0, 1)
footerLine.BackgroundColor3 = C.border
footerLine.BackgroundTransparency = 0.35
footerLine.BorderSizePixel = 0
footerLine.Parent = footerBar

local statusLbl = Instance.new("TextLabel")
statusLbl.Position = UDim2.new(0, 10, 0, 1)
statusLbl.Size = UDim2.new(1, -20, 1, -1)
statusLbl.BackgroundTransparency = 1
statusLbl.Font = Enum.Font.Code
statusLbl.TextSize = 10
statusLbl.TextColor3 = C.textSub
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.Text = "Ready"
statusLbl.Parent = footerBar

-- Bottom-Right Toast Notification (KS Hub style)
local toastFrame = Instance.new("Frame")
toastFrame.Size = UDim2.fromOffset(230, 56)
toastFrame.Position = UDim2.new(1, -242, 1, -68)
toastFrame.BackgroundColor3 = C.bgHeader
toastFrame.BackgroundTransparency = 0.06
toastFrame.Visible = false
toastFrame.Parent = sg
addCorner(toastFrame, 10)
addStroke(toastFrame, C.border, 1.1, 0.15)

local toastIcon = Instance.new("Frame")
toastIcon.Size = UDim2.fromOffset(22, 22)
toastIcon.Position = UDim2.new(0, 9, 0, 9)
toastIcon.BackgroundColor3 = C.accent
toastIcon.Parent = toastFrame
addCorner(toastIcon, 6)

local toastIconTxt = Instance.new("TextLabel")
toastIconTxt.Size = UDim2.fromScale(1, 1)
toastIconTxt.BackgroundTransparency = 1
toastIconTxt.Font = Enum.Font.GothamBlack
toastIconTxt.TextSize = 11
toastIconTxt.TextColor3 = Color3.fromRGB(15, 23, 42)
toastIconTxt.Text = "M"
toastIconTxt.Parent = toastIcon

local toastTitle = Instance.new("TextLabel")
toastTitle.Position = UDim2.new(0, 38, 0, 7)
toastTitle.Size = UDim2.new(1, -64, 0, 15)
toastTitle.BackgroundTransparency = 1
toastTitle.Font = Enum.Font.GothamBold
toastTitle.TextSize = 11
toastTitle.TextColor3 = C.textMain
toastTitle.TextXAlignment = Enum.TextXAlignment.Left
toastTitle.Text = "monica"
toastTitle.Parent = toastFrame

local toastMsg = Instance.new("TextLabel")
toastMsg.Position = UDim2.new(0, 38, 0, 23)
toastMsg.Size = UDim2.new(1, -46, 0, 26)
toastMsg.BackgroundTransparency = 1
toastMsg.Font = Enum.Font.Gotham
toastMsg.TextSize = 10
toastMsg.TextColor3 = C.textSub
toastMsg.TextXAlignment = Enum.TextXAlignment.Left
toastMsg.TextYAlignment = Enum.TextYAlignment.Top
toastMsg.TextWrapped = true
toastMsg.Text = ""
toastMsg.Parent = toastFrame

local toastClose = Instance.new("TextButton")
toastClose.Size = UDim2.fromOffset(18, 18)
toastClose.Position = UDim2.new(1, -23, 0, 6)
toastClose.BackgroundTransparency = 1
toastClose.Font = Enum.Font.GothamBold
toastClose.TextSize = 11
toastClose.TextColor3 = C.textSub
toastClose.Text = "X"
toastClose.Parent = toastFrame
trackConn(toastClose.MouseButton1Click:Connect(function() toastFrame.Visible = false end))

local toastToken = 0
State.toastFn = function(title, msg, duration)
    toastToken = toastToken + 1
    local myTok = toastToken
    toastTitle.Text = tostring(title or "monica")
    toastMsg.Text = tostring(msg or "")
    toastFrame.Visible = true
    task.delay(duration or 2.5, function()
        if not State.unloaded and toastToken == myTok then
            toastFrame.Visible = false
        end
    end)
end

-- Floating Fly Up/Down buttons (only visible when Fly is ON)
local flyPad = Instance.new("Frame")
flyPad.Name = "MonicaFlyPad"
flyPad.Size = UDim2.fromOffset(54, 102)
flyPad.Position = UDim2.new(1, -68, 0.42, 0)
flyPad.BackgroundTransparency = 1
flyPad.Visible = false
flyPad.Parent = sg

local function makeFlyBtn(text, yOff)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(50, 44)
    b.Position = UDim2.fromOffset(2, yOff)
    b.BackgroundColor3 = C.bgHeader
    b.BackgroundTransparency = 0.12
    b.Font = Enum.Font.GothamBold
    b.TextSize = 12
    b.TextColor3 = C.textMain
    b.Text = text
    b.Parent = flyPad
    addCorner(b, 10)
    addStroke(b, C.accent, 1.2, 0.25)
    return b
end

local flyUpBtn = makeFlyBtn("UP", 0)
local flyDnBtn = makeFlyBtn("DN", 54)

local function bindHoldBtn(btn, onHold)
    trackConn(btn.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
            onHold(true)
        end
    end))
    trackConn(btn.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
            onHold(false)
        end
    end))
    trackConn(btn.MouseLeave:Connect(function() onHold(false) end))
end
bindHoldBtn(flyUpBtn, function(v) State.flyUpHeld = v end)
bindHoldBtn(flyDnBtn, function(v) State.flyDownHeld = v end)
trackConn(UserInputService.InputEnded:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
        State.flyUpHeld = false
        State.flyDownHeld = false
    end
end))

UI.sg = sg
UI.C = C
UI.addCorner = addCorner
UI.addStroke = addStroke
UI.mainFrame = mainFrame
UI.floatStroke = floatStroke
UI.brandSub = brandSub
UI.minBtn = minBtn
UI.sidebar = sidebar
UI.contentArea = contentArea
UI.pageTitleLbl = pageTitleLbl
UI.statusLbl = statusLbl
UI.flyPad = flyPad
end

-- =========================================================================
-- 8. TAB & FLUENT CARD BUILDERS
-- =========================================================================
local function buildUiTabs()
local C = UI.C
local addCorner = UI.addCorner
local addStroke = UI.addStroke
local sidebar = UI.sidebar
local contentArea = UI.contentArea
local pageTitleLbl = UI.pageTitleLbl
local flyPad = UI.flyPad
local TabPages = {}
local TabButtons = {}

local function switchTab(tabName)
    State.activeTab = tabName
    pageTitleLbl.Text = tabName
    for name, page in pairs(TabPages) do
        page.Visible = (name == tabName)
    end
    for name, info in pairs(TabButtons) do
        local active = (name == tabName)
        info.btn.BackgroundColor3 = active and C.bgCard or C.bgSide
        info.btn.BackgroundTransparency = active and 0 or 1
        info.bar.Visible = active
        info.lbl.TextColor3 = active and C.textMain or C.textSub
        info.icon.TextColor3 = active and C.accent or C.textSub
    end
end

local function createTab(name, glyph, order)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 25)
    btn.BackgroundColor3 = C.bgCard
    btn.BackgroundTransparency = 1
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.LayoutOrder = order
    btn.Parent = sidebar
    addCorner(btn, 7)

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(0, 3, 0, 16)
    bar.Position = UDim2.new(0, 2, 0.5, -8)
    bar.BackgroundColor3 = C.accent
    bar.Visible = false
    bar.Parent = btn
    addCorner(bar, 2)

    local ic = Instance.new("TextLabel")
    ic.Position = UDim2.new(0, 9, 0, 0)
    ic.Size = UDim2.new(0, 18, 1, 0)
    ic.BackgroundTransparency = 1
    ic.Font = Enum.Font.GothamBold
    ic.TextSize = 12
    ic.TextColor3 = C.textSub
    ic.Text = glyph
    ic.Parent = btn

    local lbl = Instance.new("TextLabel")
    lbl.Position = UDim2.new(0, 30, 0, 0)
    lbl.Size = UDim2.new(1, -34, 1, 0)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.GothamSemibold
    lbl.TextSize = 11
    lbl.TextColor3 = C.textSub
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Text = name
    lbl.Parent = btn

    local page = Instance.new("ScrollingFrame")
    page.Name = "Page_" .. name
    page.Position = UDim2.new(0, 8, 0, 30)
    page.Size = UDim2.new(1, -16, 1, -36)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = C.border
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false
    page.Parent = contentArea

    local pLayout = Instance.new("UIListLayout")
    pLayout.Padding = UDim.new(0, 6)
    pLayout.SortOrder = Enum.SortOrder.LayoutOrder
    pLayout.Parent = page

    local pPad = Instance.new("UIPadding")
    pPad.PaddingRight = UDim.new(0, 4)
    pPad.PaddingBottom = UDim.new(0, 6)
    pPad.Parent = page

    TabPages[name] = page
    TabButtons[name] = { btn = btn, bar = bar, lbl = lbl, icon = ic }
    trackConn(btn.MouseButton1Click:Connect(function() switchTab(name) end))
    return page
end

local function makeCardBase(parent, title, subtitle, height, order)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, 0, 0, height or 44)
    card.BackgroundColor3 = C.bgCard
    card.BorderSizePixel = 0
    card.LayoutOrder = order or 1
    card.Parent = parent
    addCorner(card, 8)
    addStroke(card, C.border, 1, 0.35)

    local tLbl = Instance.new("TextLabel")
    tLbl.Position = UDim2.new(0, 10, 0, subtitle and 5 or 0)
    tLbl.Size = UDim2.new(1, -120, 0, subtitle and 17 or (height or 44))
    tLbl.BackgroundTransparency = 1
    tLbl.Font = Enum.Font.GothamSemibold
    tLbl.TextSize = 11
    tLbl.TextColor3 = C.textMain
    tLbl.TextXAlignment = Enum.TextXAlignment.Left
    tLbl.Text = title
    tLbl.Parent = card

    local sLbl = nil
    if subtitle then
        sLbl = Instance.new("TextLabel")
        sLbl.Position = UDim2.new(0, 10, 0, 22)
        sLbl.Size = UDim2.new(1, -120, 0, 16)
        sLbl.BackgroundTransparency = 1
        sLbl.Font = Enum.Font.Gotham
        sLbl.TextSize = 9.5
        sLbl.TextColor3 = C.textSub
        sLbl.TextXAlignment = Enum.TextXAlignment.Left
        sLbl.Text = subtitle
        sLbl.Parent = card
    end

    return card, tLbl, sLbl
end

local function addToggleCard(parent, title, subtitle, getter, setter, order)
    local card, _, sLbl = makeCardBase(parent, title, subtitle, 44, order)

    local track = Instance.new("TextButton")
    track.Size = UDim2.fromOffset(42, 22)
    track.Position = UDim2.new(1, -52, 0.5, -11)
    track.BackgroundColor3 = C.offTrack
    track.Text = ""
    track.AutoButtonColor = false
    track.Parent = card
    addCorner(track, 11)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(16, 16)
    knob.Position = UDim2.new(0, 3, 0.5, -8)
    knob.BackgroundColor3 = Color3.new(1, 1, 1)
    knob.Parent = track
    addCorner(knob, 8)

    local function sync()
        local on = getter() == true
        track.BackgroundColor3 = on and C.accent or C.offTrack
        knob.Position = on and UDim2.new(1, -19, 0.5, -8) or UDim2.new(0, 3, 0.5, -8)
    end
    sync()
    table.insert(State.uiRefreshers, sync)

    trackConn(track.MouseButton1Click:Connect(function()
        setter(not getter())
        for _, r in ipairs(State.uiRefreshers) do pcall(r) end
    end))
    return card, sLbl, sync
end

local function addCycleCard(parent, title, subtitle, getLabel, onCycle, order, accentCol)
    local card, _, sLbl = makeCardBase(parent, title, subtitle, 44, order)

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(96, 26)
    btn.Position = UDim2.new(1, -106, 0.5, -13)
    btn.BackgroundColor3 = accentCol or C.bgCardAlt
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 10
    btn.TextColor3 = C.textMain
    btn.Text = getLabel()
    btn.Parent = card
    addCorner(btn, 7)
    addStroke(btn, C.border, 1, 0.25)

    local function sync()
        btn.Text = getLabel()
    end
    table.insert(State.uiRefreshers, sync)

    trackConn(btn.MouseButton1Click:Connect(function()
        onCycle()
        for _, r in ipairs(State.uiRefreshers) do pcall(r) end
    end))
    return card, btn, sLbl
end

local function addStepperCard(parent, title, subtitle, getText, onMinus, onPlus, order)
    local card = makeCardBase(parent, title, subtitle, 44, order)

    local minusBtn = Instance.new("TextButton")
    minusBtn.Size = UDim2.fromOffset(24, 24)
    minusBtn.Position = UDim2.new(1, -104, 0.5, -12)
    minusBtn.BackgroundColor3 = C.bgCardAlt
    minusBtn.Font = Enum.Font.GothamBold
    minusBtn.TextSize = 13
    minusBtn.TextColor3 = C.textMain
    minusBtn.Text = "-"
    minusBtn.Parent = card
    addCorner(minusBtn, 6)

    local valLbl = Instance.new("TextLabel")
    valLbl.Size = UDim2.fromOffset(48, 24)
    valLbl.Position = UDim2.new(1, -78, 0.5, -12)
    valLbl.BackgroundTransparency = 1
    valLbl.Font = Enum.Font.GothamBold
    valLbl.TextSize = 10.5
    valLbl.TextColor3 = C.accent
    valLbl.Text = getText()
    valLbl.Parent = card

    local plusBtn = Instance.new("TextButton")
    plusBtn.Size = UDim2.fromOffset(24, 24)
    plusBtn.Position = UDim2.new(1, -28, 0.5, -12)
    plusBtn.BackgroundColor3 = C.bgCardAlt
    plusBtn.Font = Enum.Font.GothamBold
    plusBtn.TextSize = 13
    plusBtn.TextColor3 = C.textMain
    plusBtn.Text = "+"
    plusBtn.Parent = card
    addCorner(plusBtn, 6)

    local function sync() valLbl.Text = getText() end
    table.insert(State.uiRefreshers, sync)

    trackConn(minusBtn.MouseButton1Click:Connect(function()
        onMinus()
        for _, r in ipairs(State.uiRefreshers) do pcall(r) end
    end))
    trackConn(plusBtn.MouseButton1Click:Connect(function()
        onPlus()
        for _, r in ipairs(State.uiRefreshers) do pcall(r) end
    end))
    return card
end

local function addActionCard(parent, title, subtitle, btnText, btnCol, onClick, order)
    local card, _, sLbl = makeCardBase(parent, title, subtitle, 44, order)

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(96, 26)
    btn.Position = UDim2.new(1, -106, 0.5, -13)
    btn.BackgroundColor3 = btnCol or C.accentDark
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 10
    btn.TextColor3 = Color3.new(1, 1, 1)
    btn.Text = btnText
    btn.Parent = card
    addCorner(btn, 7)

    trackConn(btn.MouseButton1Click:Connect(function()
        onClick(btn)
        for _, r in ipairs(State.uiRefreshers) do pcall(r) end
    end))
    return card, btn, sLbl
end

-- Build Tabs (matches clean Fluent/KS sidebar layout)
local pInfo = createTab("Info", "i", 1)
local pFarm = createTab("Farm", "*", 2)
local pBoss = createTab("Boss", "!", 3)
local pShop = createTab("Shop", "$", 4)
local pMove = createTab("Move", ">", 5)
local pEsp  = createTab("ESP",  "#", 6)
local pGfx  = createTab("Do Hoa", "%", 7)

-- Auto-rescan shops whenever opening the Shop tab so newly streamed town merchants appear
trackConn(TabButtons["Shop"].btn.MouseButton1Click:Connect(function()
    scanShopNPCs()
    for _, r in ipairs(State.uiRefreshers) do pcall(r) end
end))

-- ---- TAB: INFO ----
local infoSummaryCard, _, infoSummarySub = makeCardBase(pInfo, "Trang thai He thong & Adonis", "Dang khoi tao...", 46, 1)
local infoLvCard, _, infoLvSub = makeCardBase(pInfo, "Nhan vat & Muc tieu", "Lv: ? | Mobs: 0 | Boss: 0", 44, 2)
addActionCard(pInfo, "Quet lai Adonis Bypass", "Chay lai quet GC khi vua chuyen map/hoi sinh", "Re-Bypass", C.accentDark, function()
    task.spawn(runSafeAdonisBypass)
    notify("Adonis", "Da quet lai bypass an toan.", 2.2)
end, 3)
addActionCard(pInfo, "Ghi Remote Combat (10s)", "Luu DamageMob / SwordConn vao AI_GameDump", "Capture 10s", Color3.fromRGB(59, 130, 246), function()
    runCombatRemoteCapture10s()
end, 4)
addActionCard(pInfo, "Phan Tich Code Danh Quai", "Dump CombatClient / M07 / RayTouchPart ra AI_GameDump", "Dump Combat", Color3.fromRGB(14, 165, 233), function()
    task.spawn(function() dumpCombatScriptsOnce(true) end)
end, 5)

-- ---- TAB: FARM ----
addToggleCard(pFarm, "Auto Farm Level", "Bay thang duong Boss, tu gom quai 150m & dung lai danh",
    function() return Config.autoFarm end,
    function(v)
        Config.autoFarm = v
        State.retreating = false
        State.currentTarget = nil
        if not v then
            State.bossRouteStartPos = nil
            State.bossRouteLeg = "ToBoss"
            State.skipMoveGoal = nil
            State.skipTargetMob = nil
            Config.gomQuai = false
            clearGatherState()
            if State.wasSubmerged then
                local char, root = getCharRootHum()
                surfaceAboveGround(char, root)
            end
            State.statusMsg = "Auto Farm: OFF"
        else
            Config.fly = false
            flyPad.Visible = false
            Config.gomQuai = true
            Config.gomRadius = 150
            State.surfacingTargetY = nil
            resetLureBatch()
            local _, r = getCharRootHum()
            State.bossRouteStartPos = r and r.Position or nil
            State.bossRouteLeg = "ToBoss"
            State.statusMsg = "Auto Farm: ON (" .. Config.hitPosMode .. " | Gom 150m)"
        end
        for _, r in ipairs(State.uiRefreshers) do pcall(r) end
        notify("Auto Farm", v and ("Bat Farm + Gom Quai 150m (" .. (Config.farmRouteMode == "BossLine" and "Thang -> Boss" or "Vong WP") .. ")") or "Da tat Auto Farm & Gom Quai", 2.2)
    end, 1)

do
    local _, _, skipSub = addActionCard(pFarm, "Bo Bai (Vinh Vien)", "Bo vinh vien bai + dam quai nay & bay tim bai khac", "Bo Bai", C.amber, function()
        skipCurrentFarmSpot()
    end, 2)
    State.skipSummarySub = skipSub
end

addActionCard(pFarm, "Cam Loai Quai Dang Danh", "Bo vinh vien ten loai quai nay (vd: Boar) tren ca map", "Cam Quai", Color3.fromRGB(220, 38, 38), function()
    skipCurrentMobType()
end, 3)

addActionCard(pFarm, "Xoa DS Bo Bai / Cam Quai", "Cho phep danh lai cac bai va loai quai da bo", "Reset DS", C.bgCardAlt, function()
    clearSkippedSpots()
    notify("Bo Bai", "Da xoa danh sach bo bai & cam quai!", 2.2)
end, 4)

addCycleCard(pFarm, "Kieu Danh Quai", "Dang sau / Nam ngua duoi dat huong kiem len",
    function() return Config.hitPosMode == "Underground" and "Nam Ngua" or "Dang Sau" end,
    function()
        if Config.hitPosMode == "Behind" then
            Config.hitPosMode = "Underground"
            State.surfacingTargetY = nil
            notify("Kieu Danh", "Nam Ngua Duoi Dat: nup duoi chan quai & chem len!", 2.6)
        else
            Config.hitPosMode = "Behind"
            State.activeSupineCF = nil
            if State.wasSubmerged then
                local char, root = getCharRootHum()
                surfaceAboveGround(char, root)
            end
            notify("Kieu Danh", "Dang Sau: danh sau lung quai.", 2)
        end
    end, 5, Color3.fromRGB(37, 99, 235))

addStepperCard(pFarm, "Do Sau Duoi Dat", "Khoang cach duoi quai khi nam ngua (3.5 - 20.0m)",
    function() return string.format("%.1fm", Config.underDepth) end,
    function() Config.underDepth = math.max(3.5, Config.underDepth - 0.5) end,
    function() Config.underDepth = math.min(20.0, Config.underDepth + 0.5) end, 6)

addToggleCard(pFarm, "Ne Skill Boss (Lun Sau)", "Boss dung skill tu lun them 3-4m, het skill tro ve so m dat",
    function() return Config.bossSkillDodge end,
    function(v)
        Config.bossSkillDodge = v
        if not v then State.bossSkillActive = false end
        notify("Boss Dodge", v and ("Bat ne skill Boss (+%.1fm)"):format(Config.bossSkillExtraDepth) or "Da tat ne skill Boss", 2.2)
    end, 7)

addStepperCard(pFarm, "Do Lun Them Skill Boss", "Muc lun sau them khi Boss dung skill (3.0 - 4.0m)",
    function() return string.format("+%.1fm", Config.bossSkillExtraDepth) end,
    function() Config.bossSkillExtraDepth = math.max(3.0, Config.bossSkillExtraDepth - 0.5) end,
    function() Config.bossSkillExtraDepth = math.min(4.0, Config.bossSkillExtraDepth + 0.5) end, 8)

addToggleCard(pFarm, "Gom Quai (Tich Hop 150m)", "Tu bat 150m khi chay Auto Farm Level (co the tat/doi kieu)",
    function() return Config.gomQuai end,
    function(v)
        Config.gomQuai = v
        if not v then
            clearGatherState()
            notify("Gom Quai", "Da tat Gom Quai & khoi phuc va cham quai.", 2)
        else
            resetLureBatch()
            notify("Gom Quai", "Bat (" .. (Config.gomMode == "Vacuum" and "Hut NetOwner" or "Du Quai Aggro") .. ") ban kinh " .. Config.gomRadius .. "m", 2.8)
        end
    end, 9)

addCycleCard(pFarm, "Kieu Gom Quai", "Hut (Net) / Du Quai (neu Server khoa NetOwner)",
    function() return Config.gomMode == "Vacuum" and "Hut (Net)" or "Du Quai" end,
    function()
        clearGatherState()
        if Config.gomMode == "Vacuum" then
            Config.gomMode = "AggroLure"
            notify("Kieu Gom", "Du Quai (Aggro): bay cham quai de du vao 1 cho (chay that tren Server).", 3)
        else
            Config.gomMode = "Vacuum"
            notify("Kieu Gom", "Hut (Net): keo CFrame quai ve 1 diem (can Server cho NetOwner).", 3)
        end
    end, 10, Color3.fromRGB(14, 165, 233))

addStepperCard(pFarm, "Ban Kinh Gom Quai", "Tam gom quai xung quanh diem neo (30 - 150m)",
    function() return string.format("%dm", Config.gomRadius) end,
    function() Config.gomRadius = math.max(30, Config.gomRadius - 10) end,
    function() Config.gomRadius = math.min(150, Config.gomRadius + 10) end, 11)

do
    local _, _, gomSub = makeCardBase(pFarm, "Trang Thai Gom Quai", "Cho bat Gom Quai...", 44, 12)
    State.gatherStatusSub = gomSub
end

addCycleCard(pFarm, "Tuyen Bay Tim Quai", "Bay thang duong den Boss hay xoay vong cac WP",
    function() return Config.farmRouteMode == "BossLine" and "Thang -> Boss" or "Vong WP" end,
    function()
        Config.farmRouteMode = (Config.farmRouteMode == "BossLine") and "Circle" or "BossLine"
        State.currentTarget = nil
        State.bossRouteLeg = "ToBoss"
        local _, r = getCharRootHum()
        State.bossRouteStartPos = r and r.Position or nil
        notify("Tuyen Farm", Config.farmRouteMode == "BossLine" and "Bay thang duong toi Boss, gap quai dung lai danh!" or "Che do xoay vong Waypoint.", 2.6)
    end, 13, Color3.fromRGB(16, 185, 129))

addCycleCard(pFarm, "Cach Di Chuyen Farm", "Fly+Noclip xuyen tuong hoac Walk thuong",
    function() return Config.moveMode == "FlyNoclip" and "Fly+Noclip" or "Walk Thuong" end,
    function()
        Config.moveMode = (Config.moveMode == "FlyNoclip") and "Walk" or "FlyNoclip"
    end, 14)

do
    local _, skillSub = addToggleCard(pFarm, "Auto Skill (Nut F)", "Tu bam nut F khi sang (an toan, khong khoa cam ung)",
        function() return Config.autoSkill end,
        function(v)
            Config.autoSkill = v
            State.skillPressPendingUntil = 0
            State.skillFailCount = 0
            State.skillBackoffUntil = 0
        end, 15)
    State.skillStatusSub = skillSub
end

addToggleCard(pFarm, "Auto Ne & Uong Mau", "HP < 28% tu uong binh mau va lui tam thoi",
    function() return Config.autoRetreat end,
    function(v) Config.autoRetreat = v end, 16)

-- Filter Box inside Farm
do
    local card = makeCardBase(pFarm, "Loc Ten Quai (Tuy chon)", "De trong = danh moi quai gan nhat", 44, 17)
    local box = Instance.new("TextBox")
    box.Size = UDim2.fromOffset(96, 26)
    box.Position = UDim2.new(1, -106, 0.5, -13)
    box.BackgroundColor3 = C.bgSide
    box.Font = Enum.Font.Gotham
    box.TextSize = 10
    box.TextColor3 = C.textMain
    box.PlaceholderColor3 = C.textSub
    box.PlaceholderText = "All mobs..."
    box.Text = Config.targetFilter
    box.ClearTextOnFocus = false
    box.Parent = card
    addCorner(box, 7)
    addStroke(box, C.border, 1, 0.25)
    trackConn(box.FocusLost:Connect(function()
        Config.targetFilter = box.Text or ""
        State.currentTarget = nil
    end))
end

-- ---- TAB: BOSS ----
local bossDumpCard, bossDumpTitle, bossDumpSub = makeCardBase(pBoss, "Boss Tang Hien Tai", "Dang kiem tra tang...", 46, 1)

addToggleCard(pBoss, "Auto Danh Boss (Du Level)", "Tu uu tien Boss neu Level >= muc cai dat",
    function() return Config.autoBoss end,
    function(v)
        Config.autoBoss = v
        local lv = getPlayerLevelExp()
        if v then
            if lv >= Config.bossMinLevel then
                notify("Auto Boss", "Da bat! Lv." .. lv .. " >= Lv." .. Config.bossMinLevel, 2.5)
            else
                notify("Auto Boss", "Da bat cho: can Lv." .. Config.bossMinLevel .. " (hien Lv." .. lv .. ")", 2.8)
            end
        end
    end, 2)

addStepperCard(pBoss, "Moc Level Di San Boss", "Chi san Boss khi Level dat nguong nay",
    function() return "Lv." .. tostring(Config.bossMinLevel) end,
    function() Config.bossMinLevel = math.max(1, Config.bossMinLevel - 1) end,
    function() Config.bossMinLevel = math.min(50, Config.bossMinLevel + 1) end, 3)

addToggleCard(pBoss, "Tu Bay Check Boss Tang", "Khi du Lv ma chua thay Boss, tu bay toi khu Boss tang nay",
    function() return Config.autoRoamBossPad end,
    function(v) Config.autoRoamBossPad = v end, 4)

addActionCard(pBoss, "Bay Toi Boss Tang Nay", "Tu dong bay toi khu Boss cua tang hien tai (F1/F2...)", "Bay Boss", C.amber, function()
    State.goBossPadActive = not State.goBossPadActive
    if State.goBossPadActive then
        Config.fly = false
        flyPad.Visible = false
        State.goFieldActive = false
        State.goBossDoorActive = false
        State.goShopActive = false
        local f = getCurrentFloorNum()
        notify("Boss F" .. tostring(f), "Dang bay toi khu Boss Tang " .. tostring(f) .. "...", 2.4)
    end
end, 5)

addCycleCard(pBoss, "Chon Cua / Phong Boss", "Doi giua BossFloor, Cua Boss & Cua Miniboss (F1/F2)",
    function()
        if #State.bossTargets == 0 then scanFloorBossDoors() end
        local e = State.bossTargets[State.bossIdx]
        return e and e.name or "Quet..."
    end,
    function()
        if #State.bossTargets == 0 then scanFloorBossDoors() end
        if #State.bossTargets > 0 then
            State.bossIdx = (State.bossIdx % #State.bossTargets) + 1
            local e = State.bossTargets[State.bossIdx]
            notify("Boss Door", "Da chon: " .. (e and e.name or "?"), 2.0)
        end
    end, 6, Color3.fromRGB(168, 85, 247))

addActionCard(pBoss, "Tele Toi Cua Boss Da Chon", "Bay xuyen tuong toi cua/phong Boss hoac Miniboss", "Tele Cua", Color3.fromRGB(217, 119, 6), function()
    if #State.bossTargets == 0 then scanFloorBossDoors() end
    if #State.bossTargets == 0 then
        notify("Boss Door", "Chua thay cua Boss/Miniboss nao!", 2.4)
        return
    end
    State.goBossDoorActive = not State.goBossDoorActive
    if State.goBossDoorActive then
        Config.autoFarm = false
        Config.fly = false
        flyPad.Visible = false
        State.goFieldActive = false
        State.goBossPadActive = false
        State.goShopActive = false
        local e = State.bossTargets[State.bossIdx]
        notify("Boss Door", "Dang bay toi: " .. (e and e.name or "Boss"), 2.4)
    end
end, 7)

addActionCard(pBoss, "Quet Boss Dang Spawn", "Kiem tra Workspace.Mobs tim IsBoss / IsMiniBoss", "Quet Ngay", C.accentDark, function()
    scanFloorBossDoors()
    local live = scanLiveBosses()
    if #live == 0 then
        notify("Quet Boss", "Chua thay Boss song nao trong vung hien tai.", 2.6)
    else
        local names = {}
        for _, b in ipairs(live) do
            table.insert(names, (b.meta.level and ("Lv." .. b.meta.level .. " ") or "") .. b.meta.name)
        end
        notify("Tim Thay Boss!", table.concat(names, ", "), 3.2)
    end
end, 8)

-- ---- TAB: SHOP / NPC ----
local _, _, shopSummarySub = makeCardBase(pShop, "Cua Hang & NPC Ban Do", "Dang quet danh sach Shop...", 44, 1)
State.shopSummarySub = shopSummarySub

do
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, 0, 0, 62)
    card.BackgroundColor3 = C.bgCard
    card.BorderSizePixel = 0
    card.LayoutOrder = 2
    card.Parent = pShop
    addCorner(card, 8)
    addStroke(card, C.border, 1, 0.35)

    local hdrLbl = Instance.new("TextLabel")
    hdrLbl.Position = UDim2.new(0, 10, 0, 5)
    hdrLbl.Size = UDim2.new(1, -20, 0, 16)
    hdrLbl.BackgroundTransparency = 1
    hdrLbl.Font = Enum.Font.GothamSemibold
    hdrLbl.TextSize = 11
    hdrLbl.TextColor3 = C.textMain
    hdrLbl.TextXAlignment = Enum.TextXAlignment.Left
    hdrLbl.Text = "Chon NPC Shop"
    hdrLbl.Parent = card

    local prevBtn = Instance.new("TextButton")
    prevBtn.Size = UDim2.fromOffset(30, 26)
    prevBtn.Position = UDim2.new(0, 10, 0, 28)
    prevBtn.BackgroundColor3 = C.bgCardAlt
    prevBtn.Font = Enum.Font.GothamBold
    prevBtn.TextSize = 13
    prevBtn.TextColor3 = C.textMain
    prevBtn.Text = "<"
    prevBtn.Parent = card
    addCorner(prevBtn, 7)

    local shopPickBtn = Instance.new("TextButton")
    shopPickBtn.Size = UDim2.new(1, -88, 0, 26)
    shopPickBtn.Position = UDim2.new(0, 44, 0, 28)
    shopPickBtn.BackgroundColor3 = C.bgSide
    shopPickBtn.Font = Enum.Font.GothamBold
    shopPickBtn.TextSize = 10
    shopPickBtn.TextColor3 = C.accent
    shopPickBtn.TextTruncate = Enum.TextTruncate.AtEnd
    shopPickBtn.Text = "Chua co NPC"
    shopPickBtn.Parent = card
    addCorner(shopPickBtn, 7)
    addStroke(shopPickBtn, C.border, 1, 0.25)

    local nextBtn = Instance.new("TextButton")
    nextBtn.Size = UDim2.fromOffset(30, 26)
    nextBtn.Position = UDim2.new(1, -40, 0, 28)
    nextBtn.BackgroundColor3 = C.bgCardAlt
    nextBtn.Font = Enum.Font.GothamBold
    nextBtn.TextSize = 13
    nextBtn.TextColor3 = C.textMain
    nextBtn.Text = ">"
    nextBtn.Parent = card
    addCorner(nextBtn, 7)

    local function syncShopSelector()
        local total = #State.shopTargets
        if total == 0 then
            hdrLbl.Text = "Chon NPC Shop (0)"
            shopPickBtn.Text = "Khong tim thay — bam Quet Lai"
            return
        end
        local entry = State.shopTargets[State.shopIdx]
        local _, root = getCharRootHum()
        local distTxt = root and string.format(" (%.0fm)", (entry.pos - root.Position).Magnitude) or ""
        hdrLbl.Text = string.format("Chon NPC Shop (%d/%d)", State.shopIdx, total)
        shopPickBtn.Text = entry.name .. distTxt
    end
    table.insert(State.uiRefreshers, syncShopSelector)

    local function stepShopIdx(delta)
        if #State.shopTargets == 0 then scanShopNPCs() end
        if #State.shopTargets == 0 then return end
        State.shopIdx = ((State.shopIdx - 1 + delta) % #State.shopTargets) + 1
        for _, r in ipairs(State.uiRefreshers) do pcall(r) end
    end

    trackConn(prevBtn.MouseButton1Click:Connect(function() stepShopIdx(-1) end))
    trackConn(nextBtn.MouseButton1Click:Connect(function() stepShopIdx(1) end))
    trackConn(shopPickBtn.MouseButton1Click:Connect(function() stepShopIdx(1) end))
end

addActionCard(pShop, "Tele Den NPC Shop", "Tu tat Farm va bay xuyen tuong toi NPC da chon", "Tele Shop", C.accentDark, function()
    if #State.shopTargets == 0 then scanShopNPCs() end
    local entry = State.shopTargets[State.shopIdx]
    if not entry then
        notify("Shop Tele", "Chua tim thay NPC Shop nao de tele!", 2.5)
        return
    end
    State.goShopActive = not State.goShopActive
    if State.goShopActive then
        Config.autoFarm = false
        Config.fly = false
        flyPad.Visible = false
        State.goFieldActive = false
        State.goBossPadActive = false
        State.goBossDoorActive = false
        notify("Shop Tele", "Dang tele toi: " .. entry.name, 2.4)
    else
        State.statusMsg = "Shop Tele: Stopped"
    end
end, 3)

addActionCard(pShop, "Quet Lai NPC Shop", "Cap nhat lai cac Shop & Merchant gan ban", "Quet Lai", Color3.fromRGB(37, 99, 235), function()
    local list = scanShopNPCs()
    notify("Shop Scanner", "Tim thay " .. #list .. " NPC/Cua hang Shop!", 2.4)
end, 4)

-- ---- TAB: MOVE ----
addToggleCard(pMove, "Fly (Bay Tu Do)", "Dung Joystick + Camera + nut UP/DN ben phai",
    function() return Config.fly end,
    function(v)
        Config.fly = v
        flyPad.Visible = v
        if not v then
            State.flyUpHeld = false
            State.flyDownHeld = false
            local _, root = getCharRootHum()
            if root then root.AssemblyLinearVelocity = Vector3.zero end
        end
        notify("Fly", v and "Da bat Bay (co nut UP/DN)" or "Da tat Bay", 2)
    end, 1)

addCycleCard(pMove, "Toc Do Bay (Fly Speed)", "T1: Tu do | T2+: Nen dung <=24 st/s tranh [Lag][Distance]",
    function()
        local eff = getEffectiveFlySpeed(nil)
        if Config.safeFloor2Cap and getCurrentFloorNum() >= 2 and Config.flySpeed > 24 then
            return tostring(Config.flySpeed) .. "->" .. tostring(eff)
        end
        return tostring(Config.flySpeed) .. (Config.flySpeed <= 28 and " st/s (OK)" or " st/s (T1)")
    end,
    function()
        Config.flySpeedIdx = (Config.flySpeedIdx % #FLY_SPEED_PRESETS) + 1
        Config.flySpeed = FLY_SPEED_PRESETS[Config.flySpeedIdx]
    end, 2)

addToggleCard(pMove, "Khoa Speed An Toan T2 (<=24)", "Tu gioi han <=24 st/s o Tang 2+ (Tang 1 van giu nguyen max)",
    function() return Config.safeFloor2Cap end,
    function(v)
        Config.safeFloor2Cap = v
        notify("An Toan T2", v and "Da KHOA <=24 st/s o Tang 2+ (chong kick [Distance])." or "Da mo khoa T2 (coi chung >28 st/s de bi kick!).", 2.5)
    end, 3)

addToggleCard(pMove, "Noclip (Xuyen Tuong An Toan)", "Tat CanCollide theo frame (khong dung StrafingNoPhysics)",
    function() return Config.noclip end,
    function(v)
        Config.noclip = v
        if not v and not isNoclipNeeded() then
            restoreCollision(LocalPlayer.Character)
        end
    end, 4)

addCycleCard(pMove, "Speed Chay Bo (An Toan)", "Tang toc CFrame theo MoveDirection (ko sua WalkSpeed)",
    function() return MOVE_SPEED_PRESETS[Config.moveSpeedIdx].label end,
    function()
        Config.moveSpeedIdx = (Config.moveSpeedIdx % #MOVE_SPEED_PRESETS) + 1
        notify("Safe Speed", "Toc do chay: " .. MOVE_SPEED_PRESETS[Config.moveSpeedIdx].label, 2)
    end, 5, Color3.fromRGB(16, 185, 129))

addStepperCard(pMove, "Chon Waypoint (Theo Tang)", "Tu loc cac Waypoint dang co tren tang hien tai",
    function()
        local wp = getValidWaypointIdx(false)
        return "W" .. tostring(wp)
    end,
    function()
        local list = getAvailableWaypointIndices()
        local cur = getValidWaypointIdx(false)
        local pos = 1
        for i, v in ipairs(list) do if v == cur then pos = i break end end
        local prevIdx = (pos <= 1) and #list or (pos - 1)
        Config.waypointIdx = list[prevIdx] or 1
    end,
    function()
        local list = getAvailableWaypointIndices()
        local cur = getValidWaypointIdx(false)
        local pos = 1
        for i, v in ipairs(list) do if v == cur then pos = i break end end
        local nextIdx = (pos >= #list) and 1 or (pos + 1)
        Config.waypointIdx = list[nextIdx] or 1
    end, 6)

addActionCard(pMove, "Di Chuyen Toi Waypoint", "Bay/chay toi Waypoint da chon", "Di Toi WP", Color3.fromRGB(37, 99, 235), function()
    State.goFieldActive = not State.goFieldActive
    if State.goFieldActive then
        Config.fly = false
        flyPad.Visible = false
        State.goBossPadActive = false
        State.goBossDoorActive = false
        State.goShopActive = false
    end
end, 7)

-- ---- TAB: ESP ----
addToggleCard(pEsp, "ESP Quai (Ten & Level That)", "Hien ten & LV tu HBGuis/Config + mau HP",
    function() return Config.espMobs end,
    function(v)
        Config.espMobs = v
        refreshAllMobEsp()
    end, 1)

addToggleCard(pEsp, "ESP Boss (Mau Vang)", "Noi bat Boss IsBoss tren ban do",
    function() return Config.espBoss end,
    function(v)
        Config.espBoss = v
        refreshAllMobEsp()
    end, 2)

addToggleCard(pEsp, "Highlight Xuyen Tuong", "To vien sang quanh mo hinh quai",
    function() return Config.espHighlight end,
    function(v)
        Config.espHighlight = v
        refreshAllMobEsp()
    end, 3)

addToggleCard(pEsp, "ESP Quang / Material", "Hien vi tri khoang san & nguyen lieu",
    function() return Config.espMaterials end,
    function(v)
        Config.espMaterials = v
        refreshMaterialEsp()
    end, 4)

-- ---- TAB: DO HOA (FIX LAG & TIET KIEM PIN) ----
local _, _, gfxStatusSub = makeCardBase(pGfx, "Fix Lag & Tiet Kiem Pin", "Tat | Mac dinh (bat de keo do hoa thap nhat)", 46, 1)
State.gfxStatusSub = gfxStatusSub

addToggleCard(pGfx, "Giam Do Hoa (Xam Be Tong)", "Keo Quality Level01, xoa mau -> xam be tong, tat bong/FX",
    function() return Config.potatoMode end,
    function(v)
        Config.potatoMode = v
        if v then
            applyPotatoMode()
        else
            disablePotatoMode(false)
        end
    end, 2)

addCycleCard(pGfx, "Gioi Han FPS (Pin & Muot)", "45 FPS muot & mat may | 30/15 FPS tiet kiem pin toi da",
    function()
        if not fn_setfpscap then return "Khong ho tro" end
        return (FPS_CAP_PRESETS[Config.fpsCapIdx] or FPS_CAP_PRESETS[1]).label
    end,
    function()
        Config.fpsCapIdx = (Config.fpsCapIdx % #FPS_CAP_PRESETS) + 1
        if not applyFpsCap(false) then
            notify("FPS Cap", "Executor khong ho tro setfpscap.", 2.2)
        end
    end, 3)

addToggleCard(pGfx, "An Cay Co & Trang Tri Map", "An la cay, co, bui ram (khong va cham) giam giat FPS",
    function() return Config.hideFoliage end,
    function(v)
        Config.hideFoliage = v
        if Config.potatoMode then runPotatoWorldSweep(false) end
    end, 4)

addToggleCard(pGfx, "An Nguoi Choi Khac", "An avatar & hieu ung nguoi choi quanh bai farm",
    function() return Config.hidePlayers end,
    function(v)
        Config.hidePlayers = v
        refreshOtherPlayersVisibility()
    end, 5)

addToggleCard(pGfx, "Tat Am Thanh Game", "Tat nhac nen & SFX giam tai CPU/loa khi treo farm",
    function() return Config.muteAudio end,
    function(v)
        Config.muteAudio = v
        applyAudioMute(v)
    end, 6)

addToggleCard(pGfx, "Tat Render 3D (Sieu Pin AFK)", "NGUNG ve 3D (~80% Pin) - chi bat khi dang Auto Farm!",
    function() return Config.afkNo3D end,
    function(v)
        Config.afkNo3D = v
        apply3DRenderState(false)
        notify("Tiet Kiem Pin", v and "Da TAT ve 3D! Tat nut nay de xem lai map." or "Da bat lai hinh anh 3D.", 2.6)
    end, 7)

addActionCard(pGfx, "Quet Lai Do Hoa Map Moi", "Chay lai Xam Be Tong cho khu vuc moi tai/stream", "Quet Lai", C.accentDark, function()
    if not Config.potatoMode then
        Config.potatoMode = true
        applyPotatoMode()
    else
        runPotatoWorldSweep(true)
    end
end, 8)

UI.switchTab = switchTab
UI.infoSummarySub = infoSummarySub
UI.infoLvSub = infoLvSub
UI.bossDumpTitle = bossDumpTitle
UI.bossDumpSub = bossDumpSub
end

buildUiWindow()
buildUiTabs()

-- =========================================================================
-- 9. RUNTIME LOOPS, HIDE/SHOW & INTERNAL RELOAD CLEANUP
-- =========================================================================
local function cleanup()
    if State.unloaded then return end
    State.unloaded = true
    State.activeSupineCF = nil
    Config.autoFarm = false
    Config.gomQuai = false
    clearGatherState()
    clearSkippedSpots()
    State.surfacingTargetY = nil
    Config.autoBoss = false
    Config.fly = false
    Config.noclip = false
    Config.moveSpeedIdx = 1
    Config.espMobs = false
    Config.espBoss = false
    Config.espMaterials = false
    State.goFieldActive = false
    State.goBossPadActive = false
    State.goBossDoorActive = false
    State.goShopActive = false
    State.combatLogging = false
    clearBossSkillWatchers()
    Config.afkNo3D = false
    apply3DRenderState(true)
    if Config.muteAudio then
        Config.muteAudio = false
        applyAudioMute(false)
    end
    if Config.potatoMode or State.gfxApplied then
        Config.potatoMode = false
        disablePotatoMode(true)
    end
    if Config.fpsCapIdx ~= 1 then
        Config.fpsCapIdx = 1
        applyFpsCap(true)
    end

    local char, root, hum = getCharRootHum()
    if hum then hum.AutoRotate = true end
    if State.wasSubmerged then
        surfaceAboveGround(char, root, true)
    end
    restoreCollision(char)

    for _, c in ipairs(State.connections) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(State.connections)
    for m, _ in pairs(State.espEntries) do destroyMobEsp(m) end
    clearMaterialEsp()
    if UI.sg then pcall(function() UI.sg:Destroy() end) end
    env.__MONICA_SBOR_CLEANUP = nil
    env.__SBOR_SAFE_CLEANUP = nil
end

env.__MONICA_SBOR_CLEANUP = cleanup
env.__SBOR_SAFE_CLEANUP = cleanup

trackConn(UI.minBtn.MouseButton1Click:Connect(function()
    State.menuVisible = false
    UI.mainFrame.Visible = false
    UI.floatStroke.Color = UI.C.textSub
end))

-- Safe Noclip & Supine Hold Step (Stepped)
trackConn(RunService.Stepped:Connect(function()
    if State.unloaded then return end
    local char, root = getCharRootHum()
    if Config.gomQuai and Config.gomMode == "Vacuum" and not State.retreating and not State.targetIsBoss then
        for _, item in ipairs(State.gatherHeldParts) do
            local mRoot = item.root
            if mRoot and mRoot.Parent and not mRoot.Anchored and isMobAliveModel(item.mob) then
                mRoot.AssemblyLinearVelocity = Vector3.zero
                mRoot.AssemblyAngularVelocity = Vector3.zero
                mRoot.CFrame = item.cf
            end
        end
    end
    if State.activeSupineCF and root and Config.autoFarm and (Config.hitPosMode == "Underground" or State.bossSkillActive) and not State.retreating then
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.CFrame = State.activeSupineCF
    elseif root and os.clock() <= State.flyHoldUntil then
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
    end
    local need = isNoclipNeeded()
    if need then
        local nowN = os.clock()
        if char and (not State.wasNoclip or (nowN - State.lastNoclipScan) >= 0.25) then
            State.lastNoclipScan = nowN
            for _, p in ipairs(char:GetDescendants()) do
                if p:IsA("BasePart") and p.CanCollide then
                    p.CanCollide = false
                end
            end
        end
        State.wasNoclip = true
    elseif State.wasNoclip then
        State.wasNoclip = false
        State.lastNoclipScan = 0
        restoreCollision(char)
    end
end))

-- Main Heartbeat (Fly, Safe Speed, Auto Farm / Boss, Mob Gather)
trackConn(RunService.Heartbeat:Connect(function(dt)
    if State.unloaded then return end
    if Config.fly then
        State.surfacingTargetY = nil
        stepManualFly(dt)
    elseif Config.autoFarm or State.goFieldActive or State.goBossPadActive or State.goBossDoorActive or State.goShopActive then
        State.surfacingTargetY = nil
        stepSafeFarm(dt)
    elseif State.surfacingTargetY then
        local _, sRoot = getCharRootHum()
        if sRoot and sRoot.Position.Y < State.surfacingTargetY - 0.2 then
            local maxRiseSpd = getEffectiveFlySpeed(24)
            local dy = math.min(State.surfacingTargetY - sRoot.Position.Y, math.min(maxRiseSpd * math.min(dt, 0.033), 0.75))
            sRoot.AssemblyLinearVelocity = Vector3.zero
            sRoot.AssemblyAngularVelocity = Vector3.zero
            sRoot.CFrame = sRoot.CFrame + Vector3.new(0, dy, 0)
        else
            State.surfacingTargetY = nil
        end
    elseif Config.moveSpeedIdx > 1 then
        stepSafeMoveSpeed(dt)
    end
    local _, root = getCharRootHum()
    if Config.gomQuai and Config.gomMode == "Vacuum" and not Config.fly and not State.retreating and not State.goFieldActive and not State.goBossPadActive and not State.goBossDoorActive and not State.goShopActive and not State.targetIsBoss then
        stepMobVacuum(root)
    elseif next(State.gatherMobCache) ~= nil or #State.gatherHeldParts > 0 then
        clearGatherState()
    end
    if Config.potatoMode then
        stepPotatoLoop()
    end
end))

-- 4 Hz UI & ESP Refresh (auto-throttles to ~1 Hz when UI minimized to save battery)
task.spawn(function()
    local idleTick = 0
    while not State.unloaded do
        local espActive = Config.espMobs or Config.espBoss or (next(State.espEntries) ~= nil)
        if espActive then
            updateEspLabels()
        end
        idleTick = idleTick + 1
        local shouldUpdateUi = State.menuVisible or (idleTick % 3 == 0)
        if shouldUpdateUi then
            local mobsFolder = workspace:FindFirstChild("Mobs")
            local mobCount, bossCount = 0, 0
            if mobsFolder then
                for _, m in ipairs(mobsFolder:GetChildren()) do
                    if isMobAliveModel(m) then
                        mobCount = mobCount + 1
                        if resolveMobMeta(m, false).isBoss then
                            bossCount = bossCount + 1
                        end
                    end
                end
            end
            local curFloor, curFloorName, curCatalog = getCurrentFloorInfo()
            local lv, exp = getPlayerLevelExp()
            local char, root, hum = getCharRootHum()
            local hpTxt = (hum and string.format("%d/%d", math.floor(hum.Health), math.floor(hum.MaxHealth))) or "--"
            local modeTag = Config.autoFarm and (Config.hitPosMode == "Underground" and "Farm:Under" or "Farm:Behind") or (Config.fly and "Fly" or "Idle")

            UI.brandSub.Text = string.format("T%d | Lv.%d | %s | %s", curFloor, lv, State.acBypassed and "AC:OK" or "AC:...", modeTag)
            UI.statusLbl.Text = string.format("T%d | HP:%s | Mobs:%d Boss:%d | %s", curFloor, hpTxt, mobCount, bossCount, State.statusMsg)

            if State.menuVisible then
                UI.infoSummarySub.Text = string.format("Tang %d (%s) | Bypass: %s (%d fn / %d tbl | Kick:%s)", curFloor, curFloorName, State.acBypassed and "OK" or "...", State.acPatchedCount, State.acDetectorTables, State.kickHooked and "Guard" or "Off")
                UI.infoLvSub.Text = string.format("Lv.%d (EXP %d) | HP %s | Quai: %d | Boss: %d%s", lv, exp, hpTxt, mobCount, bossCount, curFloor >= 2 and " | T2:XaBoss" or "")
                UI.bossDumpTitle.Text = string.format("Boss Tang %d (%s)", curFloor, curFloorName)
                local bossNote = (curCatalog and curCatalog.bossSummary) or "Auto IsBoss / BossFloor"
                local dodgeNote = State.bossSkillActive and (" | NE SKILL: " .. State.bossSkillReason) or ""
                UI.bossDumpSub.Text = string.format("%s | Live Boss: %d | Can Lv.%d%s", bossNote, bossCount, Config.bossMinLevel, dodgeNote)
                if State.gatherStatusSub then
                    if not Config.gomQuai then
                        State.gatherStatusSub.Text = string.format("Tat | Kieu: %s (%dm)", Config.gomMode == "Vacuum" and "Hut Net" or "Du Quai", Config.gomRadius)
                    elseif Config.gomMode == "AggroLure" then
                        State.gatherStatusSub.Text = string.format("Du Quai: %s (%d con)", State.gatherStats.phase, State.gatherStats.total)
                    else
                        local gs = State.gatherStats
                        local netTxt = gs.unknownOwner and "Net:?" or string.format("Net:%d/%d", gs.owned, gs.total)
                        local warnTxt = (not gs.unknownOwner and gs.total > 0 and gs.owned == 0) and " [Server lock -> thu Du Quai]" or ""
                        State.gatherStatusSub.Text = string.format("Hut: %d con (%s) | %s%s", gs.total, gs.phase, netTxt, warnTxt)
                    end
                end
                if State.skillStatusSub then
                    if not Config.autoSkill then
                        State.skillStatusSub.Text = "Dang tat | Bat de tu bam nut F khi sang"
                    else
                        local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
                        local bar = pgui and pgui:FindFirstChild("SkillBarGui")
                        local orbs = bar and bar:FindFirstChild("SkillOrbs")
                        local keyF = orbs and orbs:FindFirstChild("KeyF")
                        if not keyF then
                            State.skillStatusSub.Text = "Tu bam F khi sang | Cho thanh Skill..."
                        else
                            local readyF, detailF = inspectSkillOrb(keyF, "F")
                            if os.clock() - State.lastSkillFiredTime < 1.1 then
                                State.skillStatusSub.Text = string.format("Nut F: DA BAM (M%d)!", State.skillMethodIdx)
                            elseif State.skillWaitingM1 then
                                State.skillStatusSub.Text = string.format("Nut F: Cho dut don M1 de ra F (M%d)", State.skillConfirmedMethod or State.skillMethodIdx)
                            elseif os.clock() < State.skillBackoffUntil then
                                local errHint = (State.skillLastErr ~= "") and (" | Err:" .. string.sub(State.skillLastErr, 1, 24)) or ""
                                State.skillStatusSub.Text = string.format("Nut F: Tam nghi 2s | M%d%s", State.skillMethodIdx, errHint)
                            elseif readyF then
                                State.skillStatusSub.Text = string.format("Nut F: SANG (san sang M%d)", State.skillConfirmedMethod or State.skillMethodIdx)
                            elseif detailF == "an" then
                                State.skillStatusSub.Text = "Nut F: Dang an (chua rut kiem/UI)"
                            else
                                State.skillStatusSub.Text = string.format("Nut F: Hoi chieu (%s)", tostring(detailF))
                            end
                        end
                    end
                end
                if State.shopSummarySub then
                    local selShop = State.shopTargets[State.shopIdx]
                    local sDist = (selShop and root) and string.format("%.0fm", (selShop.pos - root.Position).Magnitude) or "--"
                    State.shopSummarySub.Text = selShop and string.format("Tim thay: %d | Chon: %s (%s)", #State.shopTargets, selShop.name, sDist) or string.format("Tim thay: %d (Bam Quet Lai khi vao thanh)", #State.shopTargets)
                end
                if State.gfxStatusSub then
                    local fpsLabel = (FPS_CAP_PRESETS[Config.fpsCapIdx] or FPS_CAP_PRESETS[1]).label
                    local no3dTxt = Config.afkNo3D and " | 3D:OFF" or ""
                    local muteTxt = Config.muteAudio and " | Mute" or ""
                    if Config.potatoMode then
                        State.gfxStatusSub.Text = string.format("BAT | Xam Be Tong + Lv1 | %s%s%s | %d obj", fpsLabel, no3dTxt, muteTxt, State.gfxProcessed)
                    else
                        State.gfxStatusSub.Text = string.format("Tat | FPS: %s%s%s", fpsLabel, no3dTxt, muteTxt)
                    end
                end
                if State.skipSummarySub then
                    local nTypes = 0
                    for _ in pairs(State.skippedNames) do nTypes = nTypes + 1 end
                    if #State.skippedZones == 0 and nTypes == 0 then
                        State.skipSummarySub.Text = "Bo vinh vien bai + dam quai nay & bay tim bai khac"
                    else
                        State.skipSummarySub.Text = string.format("Dang bo: %d bai | %d loai quai (vinh vien)", #State.skippedZones, nTypes)
                    end
                end
            end
        end

        if Config.espMaterials and next(State.matEntries) == nil then
            refreshMaterialEsp()
        end
        task.wait(State.menuVisible and 0.25 or 0.60)
    end
end)

UI.switchTab("Farm")
bindWorkspaceMobWatchers()
task.spawn(function()
    runSafeAdonisBypass()
    installGlobalBossFxListeners()
    local curF, curFName = getCurrentFloorInfo()
    getValidWaypointIdx(true)
    scanFloorBossDoors()
    scanShopNPCs()
    for _, r in ipairs(State.uiRefreshers) do pcall(r) end
    refreshAllMobEsp()
    notify("monica", string.format("San sang! Tang %d (%s) | AC Bypass OK.", curF, curFName), 3.4)
    task.delay(1.5, function()
        if not State.unloaded then
            dumpCombatScriptsOnce(false)
        end
    end)
end)
