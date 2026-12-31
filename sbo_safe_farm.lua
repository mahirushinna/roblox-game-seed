--[[
    SBO:R Safe Hub v1.2 (Adonis Safe Bypass + Fly/Noclip + Integrated Fly+Noclip Auto Farm + Zero-Lag Mob ESP)
    Upgrades in v1.2:
      - Standalone Fly (Joystick + Camera LookVector + Up/Down buttons + adjustable speed 38/60/90/120)
      - Safe Noclip (RunService.Stepped CanCollide=false; NEVER uses StrafingNoPhysics which Adonis detects)
      - Auto Farm defaults to "Fly+Noclip": flies straight through walls/tables to mobs, supports Behind/Above(+6)
      - Smart Auto-Leave-Town: if 0 mobs are loaded nearby while Auto Farm is ON, flies through field waypoints (W3..W10) until mobs stream in!
]]

local env = (type(getgenv) == "function" and getgenv()) or _G
if type(env.__SBOR_SAFE_CLEANUP) == "function" then
    pcall(env.__SBOR_SAFE_CLEANUP)
end

-- Services (NEVER call GetService on VirtualInputManager / VirtualUser — Adonis checkServ flags them!)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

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
local fn_checkcaller = ex("checkcaller") or function() return false end
local fn_iscclosure = ex("iscclosure")
local fn_getinfo = ex("getinfo") or (debug and debug.getinfo) or nil
local fn_getconnections = ex("getconnections")
local fn_firesignal = ex("firesignal")
local fn_writefile = ex("writefile")
local fn_makefolder = ex("makefolder")
local fn_isfolder = ex("isfolder")
local MY_ENV = getfenv(1)

local FLY_SPEED_PRESETS = { 38, 60, 90, 120 }
local FIELD_SEARCH_ORDER = { 3, 4, 5, 6, 7, 8, 9, 10, 1, 2 }

-- Config & State
local Config = {
    espMobs = true,
    espHighlight = false,
    espMaterials = false,
    espMaxDist = 900,
    fly = false,
    noclip = false,
    flySpeedIdx = 1,
    flySpeed = 38,
    autoFarm = false,
    moveMode = "FlyNoclip", -- "FlyNoclip" | "Walk"
    hitPosMode = "Behind",  -- "Behind" | "Above"
    farmRange = 3000,
    attackRange = 8.5,
    standOffset = 5.0,
    aboveOffset = 6.5,
    autoSkill = true,
    autoRetreat = true,
    retreatHpPct = 0.28,
    resumeHpPct = 0.70,
    targetFilter = "",
}

local State = {
    unloaded = false,
    minimized = false,
    acBypassed = false,
    acPatchedCount = 0,
    acDetectorTables = 0,
    kickHooked = false,
    oldKick = nil,
    retreating = false,
    currentTarget = nil,
    goFieldActive = false,
    waypointIdx = 3,
    autoSearchIdx = 1,
    wasNoclip = false,
    flyUpHeld = false,
    flyDownHeld = false,
    statusMsg = "Bypassing Adonis...",
    connections = {},
    espEntries = {},
    matEntries = {},
    lastAttackTime = 0,
    nextAttackDelay = 0.40,
    lastSkillTime = 0,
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
    if not ps then return nil, nil end
    local lv = ps:FindFirstChild("Level")
    local exp = ps:FindFirstChild("EXP")
    return lv and lv.Value or nil, exp and exp.Value or nil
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
                patched += 1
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
                        if rawget(obj, dk) ~= nil then hits += 1 end
                    end
                    if rawget(obj, "namecallInstance") ~= nil or hits >= 2 then
                        tablesPatched += 1
                        for k, v in pairs(obj) do
                            if type(v) == "function" then
                                hookNoop(v, false)
                                pcall(rawset, obj, k, function() return false end)
                            end
                        end
                    end

                    if type(rawget(obj, "Detected")) == "function" and type(rawget(obj, "AddDetector")) == "function" then
                        tablesPatched += 1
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
                        tablesPatched += 1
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
    State.statusMsg = string.format("AC Ready (%d fn / %d tbl | Kick:%s)", patched, tablesPatched, State.kickHooked and "Guard" or "No")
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
-- 2. ZERO-LAG MOB & MATERIAL ESP
-- =========================================================================
local function destroyMobEsp(model)
    local entry = State.espEntries[model]
    if not entry then return end
    if entry.bb and entry.bb.Parent then pcall(function() entry.bb:Destroy() end) end
    if entry.hl and entry.hl.Parent then pcall(function() entry.hl:Destroy() end) end
    State.espEntries[model] = nil
end

local function getMobRootAndHum(model)
    if not model or not model.Parent then return nil, nil end
    local hum = model:FindFirstChildOfClass("Humanoid")
    local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
    return root, hum
end

local function isMobAliveModel(inst)
    if not inst or not inst:IsA("Model") or not inst.Parent then return false end
    local hum = inst:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return false end
    local root = inst:FindFirstChild("HumanoidRootPart") or inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
    return root ~= nil
end

local function attachMobEsp(model)
    if State.unloaded or not Config.espMobs or State.espEntries[model] then return end
    local root, hum = getMobRootAndHum(model)
    if not root or not hum or hum.Health <= 0 then return end

    local bb = Instance.new("BillboardGui")
    bb.Name = "SBOR_MobESP"
    bb.Adornee = root
    bb.Size = UDim2.new(0, 145, 0, 38)
    bb.StudsOffset = Vector3.new(0, 4.2, 0)
    bb.AlwaysOnTop = true
    bb.MaxDistance = Config.espMaxDist
    bb.ResetOnSpawn = false

    local nameLbl = Instance.new("TextLabel")
    nameLbl.Size = UDim2.new(1, 0, 0, 18)
    nameLbl.BackgroundTransparency = 1
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.TextSize = 12
    nameLbl.TextColor3 = Color3.fromRGB(255, 225, 110)
    nameLbl.TextStrokeTransparency = 0.25
    nameLbl.Text = cleanMobName(model.Name)
    nameLbl.Parent = bb

    local infoLbl = Instance.new("TextLabel")
    infoLbl.Size = UDim2.new(1, 0, 0, 16)
    infoLbl.Position = UDim2.new(0, 0, 0, 18)
    infoLbl.BackgroundTransparency = 1
    infoLbl.Font = Enum.Font.Code
    infoLbl.TextSize = 11
    infoLbl.TextColor3 = Color3.fromRGB(115, 240, 150)
    infoLbl.TextStrokeTransparency = 0.25
    infoLbl.Text = ""
    infoLbl.Parent = bb

    local uiParent = (fn_gethui and safeCall(fn_gethui)) or safeCall(function() return CoreGui end) or LocalPlayer:FindFirstChildOfClass("PlayerGui")
    bb.Parent = uiParent

    local hl = nil
    if Config.espHighlight then
        hl = Instance.new("Highlight")
        hl.Name = "SBOR_HL"
        hl.Adornee = model
        hl.FillColor = Color3.fromRGB(255, 95, 75)
        hl.FillTransparency = 0.72
        hl.OutlineColor = Color3.fromRGB(255, 210, 100)
        hl.OutlineTransparency = 0.15
        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        hl.Parent = model
    end

    State.espEntries[model] = {
        bb = bb,
        nameLbl = nameLbl,
        infoLbl = infoLbl,
        hl = hl,
        root = root,
        hum = hum,
    }
end

local function refreshAllMobEsp()
    for m in pairs(State.espEntries) do destroyMobEsp(m) end
    if not Config.espMobs then return end
    local mobsFolder = workspace:FindFirstChild("Mobs")
    if mobsFolder then
        for _, child in ipairs(mobsFolder:GetChildren()) do
            attachMobEsp(child)
        end
    end
end

local function clearMaterialEsp()
    for inst, bb in pairs(State.matEntries) do
        if bb and bb.Parent then pcall(function() bb:Destroy() end) end
        State.matEntries[inst] = nil
    end
end

local function refreshMaterialEsp()
    clearMaterialEsp()
    if not Config.espMaterials then return end
    local matFolder = workspace:FindFirstChild("Materials")
    if not matFolder then return end
    local uiParent = (fn_gethui and safeCall(fn_gethui)) or safeCall(function() return CoreGui end) or LocalPlayer:FindFirstChildOfClass("PlayerGui")
    for _, item in ipairs(matFolder:GetChildren()) do
        local adornee = item:IsA("BasePart") and item or (item:IsA("Model") and (item.PrimaryPart or item:FindFirstChildWhichIsA("BasePart")))
        if adornee then
            local bb = Instance.new("BillboardGui")
            bb.Name = "SBOR_MatESP"
            bb.Adornee = adornee
            bb.Size = UDim2.new(0, 110, 0, 22)
            bb.StudsOffset = Vector3.new(0, 2.2, 0)
            bb.AlwaysOnTop = true
            bb.MaxDistance = Config.espMaxDist
            bb.Parent = uiParent
            local lbl = Instance.new("TextLabel")
            lbl.Size = UDim2.new(1, 0, 1, 0)
            lbl.BackgroundTransparency = 1
            lbl.Font = Enum.Font.Code
            lbl.TextSize = 11
            lbl.TextColor3 = Color3.fromRGB(105, 225, 255)
            lbl.TextStrokeTransparency = 0.25
            lbl.Text = "[Mat] " .. cleanMobName(item.Name)
            lbl.Parent = bb
            State.matEntries[item] = bb
        end
    end
end

local function bindWorkspaceMobWatchers()
    local watched = setmetatable({}, { __mode = "k" })
    local function watchFolder(folder)
        if not folder or watched[folder] then return end
        watched[folder] = true
        trackConn(folder.ChildAdded:Connect(function(child)
            if State.unloaded or not Config.espMobs then return end
            task.delay(0.15, function()
                if not State.unloaded and Config.espMobs and child.Parent then
                    attachMobEsp(child)
                end
            end)
        end))
        trackConn(folder.ChildRemoved:Connect(function(child)
            destroyMobEsp(child)
        end))
    end

    local mobs = workspace:FindFirstChild("Mobs")
    if mobs then watchFolder(mobs) end
    trackConn(workspace.ChildAdded:Connect(function(c)
        if c.Name == "Mobs" and c:IsA("Folder") then
            watchFolder(c)
            refreshAllMobEsp()
        elseif c.Name == "Materials" and c:IsA("Folder") and Config.espMaterials then
            refreshMaterialEsp()
        end
    end))
end

local function updateEspLabels()
    if not Config.espMobs then return end
    local _, playerRoot = getCharRootHum()
    local pPos = playerRoot and playerRoot.Position
    for model, entry in pairs(State.espEntries) do
        if not model.Parent or not entry.hum or entry.hum.Health <= 0 or not entry.root or not entry.root.Parent then
            destroyMobEsp(model)
        else
            local hp = math.floor(entry.hum.Health + 0.5)
            local maxHp = math.max(1, math.floor(entry.hum.MaxHealth + 0.5))
            local pct = hp / maxHp
            if pct > 0.55 then
                entry.infoLbl.TextColor3 = Color3.fromRGB(115, 240, 150)
            elseif pct > 0.25 then
                entry.infoLbl.TextColor3 = Color3.fromRGB(255, 210, 95)
            else
                entry.infoLbl.TextColor3 = Color3.fromRGB(255, 95, 95)
            end
            local distStr = pPos and string.format("%.0fm", (entry.root.Position - pPos).Magnitude) or "?"
            entry.infoLbl.Text = string.format("%d/%d | %s", hp, maxHp, distStr)
        end
    end
end

-- =========================================================================
-- 3. SAFE NOCLIP, FREE FLY, AND INTEGRATED FLY+NOCLIP AUTO FARM
-- =========================================================================
local function isNoclipNeeded()
    if Config.noclip or Config.fly then return true end
    if (Config.autoFarm or State.goFieldActive) and Config.moveMode == "FlyNoclip" then return true end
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

local function triggerGuiButton(btn)
    if not btn or not btn.Visible then return false end
    local fired = false
    if fn_firesignal then
        for _, sigName in ipairs({ "MouseButton1Down", "Activated", "MouseButton1Click", "MouseButton1Up" }) do
            local okS, sig = pcall(function() return btn[sigName] end)
            if okS and sig then
                if pcall(fn_firesignal, sig) then fired = true end
            end
        end
        if fired then return true end
    end
    if fn_getconnections then
        for _, sigName in ipairs({ "MouseButton1Down", "Activated", "MouseButton1Click", "InputBegan" }) do
            local okSig, sig = pcall(function() return btn[sigName] end)
            if okSig and sig then
                local okC, conns = pcall(fn_getconnections, sig)
                if okC and type(conns) == "table" then
                    for _, conn in ipairs(conns) do
                        if conn.Enabled then
                            if sigName == "InputBegan" then
                                local fakeInput = { UserInputType = Enum.UserInputType.Touch, UserInputState = Enum.UserInputState.Begin, Position = Vector3.zero }
                                if type(conn.Fire) == "function" then
                                    task.spawn(pcall, conn.Fire, conn, fakeInput, false)
                                    fired = true
                                elseif conn.Function then
                                    task.spawn(pcall, conn.Function, fakeInput, false)
                                    fired = true
                                end
                            else
                                if type(conn.Fire) == "function" then
                                    task.spawn(pcall, conn.Fire, conn)
                                    fired = true
                                elseif conn.Function then
                                    task.spawn(pcall, conn.Function)
                                    fired = true
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return fired
end

local function triggerRealAttack()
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

local function triggerSkillSafe()
    local now = os.clock()
    if now - State.lastSkillTime < (2.6 + math.random() * 1.4) then return end
    State.lastSkillTime = now
    local skillBtn = findGuiButton({ "MobileSkillButton", "SkillButton" })
    if skillBtn and triggerGuiButton(skillBtn) then return end
    local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    local bar = pgui and pgui:FindFirstChild("SkillBarGui")
    local orbs = bar and bar:FindFirstChild("SkillOrbs")
    if orbs then
        for _, keyName in ipairs({ "KeyF", "KeyG", "KeyT" }) do
            local keyFrame = orbs:FindFirstChild(keyName)
            local pad = keyFrame and keyFrame:FindFirstChild("HitPad")
            if pad and triggerGuiButton(pad) then return end
        end
    end
end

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

local function moveTowardsPoint(root, hum, targetPos, facePos, dt, forceFly)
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
        local stepDist = math.min(delta.Magnitude, Config.flySpeed * math.min(dt, 0.05))
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        if delta.Magnitude > 0.2 then
            local nextPos = myPos + delta.Unit * stepDist
            local lookAtPos = facePos or targetPos
            root.CFrame = CFrame.lookAt(nextPos, Vector3.new(lookAtPos.X, nextPos.Y, lookAtPos.Z))
        else
            local lookAtPos = facePos or (myPos + root.CFrame.LookVector)
            root.CFrame = CFrame.lookAt(myPos, Vector3.new(lookAtPos.X, myPos.Y, lookAtPos.Z))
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
    if State.flyUpHeld then vel += Vector3.new(0, 1, 0) end
    if State.flyDownHeld then vel += Vector3.new(0, -1, 0) end

    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    if vel.Magnitude > 0.05 then
        local nextPos = root.Position + vel.Unit * (Config.flySpeed * math.min(dt, 0.05))
        local lookDir = cam and Vector3.new(cam.CFrame.LookVector.X, 0, cam.CFrame.LookVector.Z) or root.CFrame.LookVector
        if lookDir.Magnitude < 0.01 then lookDir = Vector3.new(0, 0, -1) end
        root.CFrame = CFrame.lookAt(nextPos, nextPos + lookDir.Unit)
    else
        root.CFrame = CFrame.new(root.Position) * (root.CFrame - root.CFrame.Position)
    end
end

local function findBestMob(playerPos)
    local mobsFolder = workspace:FindFirstChild("Mobs")
    if not mobsFolder then return nil end

    if State.currentTarget and isMobAliveModel(State.currentTarget) then
        local tRoot = getMobRootAndHum(State.currentTarget)
        if tRoot and (tRoot.Position - playerPos).Magnitude <= Config.farmRange * 1.25 then
            return State.currentTarget
        end
    end

    local filter = string.lower((Config.targetFilter or ""):match("^%s*(.-)%s*$") or "")
    local bestMob, bestDist = nil, Config.farmRange
    for _, mob in ipairs(mobsFolder:GetChildren()) do
        if isMobAliveModel(mob) then
            local clean = string.lower(cleanMobName(mob.Name))
            if filter == "" or string.find(clean, filter, 1, true) then
                local mRoot = getMobRootAndHum(mob)
                if mRoot then
                    local d = (mRoot.Position - playerPos).Magnitude
                    if d < bestDist then
                        bestDist = d
                        bestMob = mob
                    end
                end
            end
        end
    end
    State.currentTarget = bestMob
    return bestMob
end

local function stepSafeFarm(dt)
    local char, root, hum = getCharRootHum()
    if not char or not root or not hum or hum.Health <= 0 then
        State.currentTarget = nil
        return
    end
    pulseAntiAfk()

    -- Manual "To WP" runner (uses Fly+Noclip when FlyNoclip mode is active!)
    if State.goFieldActive then
        local wpPart = getWaypointPart(State.waypointIdx)
        if wpPart then
            local targetPos = wpPart.Position + Vector3.new(0, 4, 0)
            local d = (targetPos - root.Position).Magnitude
            if d <= 12 then
                State.goFieldActive = false
                root.AssemblyLinearVelocity = Vector3.zero
                hum:MoveTo(root.Position)
                State.statusMsg = "Arrived W" .. tostring(State.waypointIdx) .. "!"
            else
                moveTowardsPoint(root, hum, targetPos, nil, dt, Config.moveMode == "FlyNoclip")
                State.statusMsg = string.format("Flying -> W%d (%.0fm)", State.waypointIdx, d)
            end
        else
            State.goFieldActive = false
            State.statusMsg = "Waypoint W" .. tostring(State.waypointIdx) .. " not loaded"
        end
        return
    end

    if Config.autoRetreat then
        local hpPct = hum.Health / math.max(1, hum.MaxHealth)
        if not State.retreating and hpPct <= Config.retreatHpPct then
            State.retreating = true
            local potBtn = findGuiButton({ "MobileConsumeButton" })
            if potBtn then triggerGuiButton(potBtn) end
        elseif State.retreating and hpPct >= Config.resumeHpPct then
            State.retreating = false
        end
        if State.retreating then
            local mRoot = State.currentTarget and getMobRootAndHum(State.currentTarget)
            local safePos = root.Position + Vector3.new(0, 18, 0)
            if mRoot and Config.moveMode == "Walk" then
                local away = root.Position - mRoot.Position
                local flat = Vector3.new(away.X, 0, away.Z)
                local dir = (flat.Magnitude > 0.5) and flat.Unit or Vector3.new(1, 0, 0)
                safePos = root.Position + dir * 24
            end
            moveTowardsPoint(root, hum, safePos, nil, dt, Config.moveMode == "FlyNoclip")
            State.statusMsg = string.format("Retreating HP %.0f%%...", hpPct * 100)
            return
        end
    end

    local mob = findBestMob(root.Position)
    if not mob then
        -- Smart Auto-Leave-Town: fly through field waypoints until mobs stream in!
        if Config.moveMode == "FlyNoclip" then
            local wpNum = FIELD_SEARCH_ORDER[State.autoSearchIdx] or 3
            local wpPart = getWaypointPart(wpNum)
            if wpPart then
                local searchPos = wpPart.Position + Vector3.new(0, 6, 0)
                local d = (searchPos - root.Position).Magnitude
                if d <= 14 then
                    State.autoSearchIdx = (State.autoSearchIdx % #FIELD_SEARCH_ORDER) + 1
                else
                    moveTowardsPoint(root, hum, searchPos, nil, dt, true)
                end
                State.statusMsg = string.format("Scanning Field W%d (%.0fm)...", wpNum, d)
            else
                State.autoSearchIdx = (State.autoSearchIdx % #FIELD_SEARCH_ORDER) + 1
                State.statusMsg = "0 Mobs nearby; checking fields..."
            end
        else
            State.statusMsg = "0 Mobs nearby (Switch to Fly+Noclip!)"
        end
        return
    end

    local mRoot, mHum = getMobRootAndHum(mob)
    if not mRoot or not mHum then
        State.currentTarget = nil
        return
    end

    ensureWeaponDrawn(char)

    local mobPos = mRoot.Position
    local myPos = root.Position
    local flatDelta = Vector3.new(mobPos.X - myPos.X, 0, mobPos.Z - myPos.Z)

    local standPos
    if Config.moveMode == "FlyNoclip" and Config.hitPosMode == "Above" then
        standPos = mobPos - mRoot.CFrame.LookVector * 2.5 + Vector3.new(0, Config.aboveOffset, 0)
    else
        standPos = mobPos - mRoot.CFrame.LookVector * Config.standOffset
        standPos = Vector3.new(standPos.X, mobPos.Y + 0.5, standPos.Z)
    end

    local distToStand = (standPos - myPos).Magnitude
    local distToMob = (mobPos - myPos).Magnitude

    if distToMob > Config.attackRange or distToStand > 3.5 then
        moveTowardsPoint(root, hum, standPos, mobPos, dt, Config.moveMode == "FlyNoclip")
        if distToMob <= Config.attackRange then
            -- Attack while tightening final offset
            local now = os.clock()
            if now - State.lastAttackTime >= State.nextAttackDelay then
                State.lastAttackTime = now
                State.nextAttackDelay = 0.34 + math.random() * 0.16
                triggerRealAttack()
                if Config.autoSkill then triggerSkillSafe() end
            end
        end
        State.statusMsg = string.format("-> %s (%.0fm)", cleanMobName(mob.Name), distToMob)
    else
        if Config.moveMode == "FlyNoclip" then
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            local flatAim = Vector3.new(mobPos.X, standPos.Y, mobPos.Z)
            if (flatAim - standPos).Magnitude > 0.1 then
                root.CFrame = CFrame.lookAt(standPos, flatAim)
            else
                root.CFrame = CFrame.new(standPos)
            end
        else
            if flatDelta.Magnitude > 0.2 then
                root.CFrame = CFrame.lookAt(myPos, Vector3.new(mobPos.X, myPos.Y, mobPos.Z))
            end
            hum:MoveTo(myPos)
        end
        local now = os.clock()
        if now - State.lastAttackTime >= State.nextAttackDelay then
            State.lastAttackTime = now
            State.nextAttackDelay = 0.34 + math.random() * 0.16
            triggerRealAttack()
            if Config.autoSkill then
                triggerSkillSafe()
            end
        end
        State.statusMsg = string.format("Hit %s (%d/%d)", cleanMobName(mob.Name), math.floor(mHum.Health), math.floor(mHum.MaxHealth))
    end
end

-- =========================================================================
-- 4. OPTIONAL 10s COMBAT-ONLY REMOTE LOGGER
-- =========================================================================
local function fmtCombatArgs(packed)
    local out = {}
    for i = 1, math.min(packed.n or #packed, 8) do
        local v = packed[i]
        local tv = typeof(v)
        if tv == "Instance" then
            table.insert(out, v.ClassName .. ":" .. v:GetFullName())
        elseif tv == "Vector3" or tv == "CFrame" then
            table.insert(out, tv .. "(" .. tostring(v) .. ")")
        elseif type(v) == "table" then
            local parts, c = {}, 0
            for k, val in pairs(v) do
                c += 1
                if c > 6 then break end
                table.insert(parts, tostring(k) .. "=" .. tostring(val))
            end
            table.insert(out, "{" .. table.concat(parts, ",") .. "}")
        else
            table.insert(out, tostring(v))
        end
    end
    return table.concat(out, " | ")
end

local function runCombatRemoteCapture10s()
    if State.combatLogging then return end
    if not fn_hookfunction then
        State.statusMsg = "No hookfunction on executor"
        return
    end
    if not State.combatHookInstalled then
        local re = Instance.new("RemoteEvent")
        local ok1, oldF = pcall(fn_hookfunction, re.FireServer, fn_newcclosure(function(self, ...)
            if State.combatLogging and not State.unloaded and not fn_checkcaller() and typeof(self) == "Instance" and (self:IsA("RemoteEvent") or self:IsA("UnreliableRemoteEvent")) then
                local n = self.Name
                if n == "DamageMob" or n == "SwordSkillActive" or n == "SkillFxHit" or n == "SkillFx" or n == "QuestEvent" or n == "TutorialV2" then
                    local args = table.pack(...)
                    table.insert(State.combatLogs, string.format("[%.2f] %s:FireServer(%s)", os.clock(), n, fmtCombatArgs(args)))
                end
            end
            return State.oldFireServer(self, ...)
        end))
        re:Destroy()
        if ok1 and typeof(oldF) == "function" then
            State.oldFireServer = oldF
            State.combatHookInstalled = true
        end

        local rf = Instance.new("RemoteFunction")
        local ok2, oldI = pcall(fn_hookfunction, rf.InvokeServer, fn_newcclosure(function(self, ...)
            if State.combatLogging and not State.unloaded and not fn_checkcaller() and typeof(self) == "Instance" and self:IsA("RemoteFunction") then
                local n = self.Name
                if n == "SwordConn" or n == "UseSwordSkill" or n == "ClaimMaterial" or n == "MEVENT" then
                    local args = table.pack(...)
                    table.insert(State.combatLogs, string.format("[%.2f] %s:InvokeServer(%s)", os.clock(), n, fmtCombatArgs(args)))
                end
            end
            return State.oldInvokeServer(self, ...)
        end))
        rf:Destroy()
        if ok2 and typeof(oldI) == "function" then
            State.oldInvokeServer = oldI
            State.combatHookInstalled = true
        end
    end

    State.combatLogs = {}
    State.combatLogging = true
    State.statusMsg = "Logging combat remotes (10s)..."
    task.delay(10, function()
        State.combatLogging = false
        if fn_writefile then
            pcall(function()
                if fn_makefolder and fn_isfolder and not fn_isfolder("AI_GameDump") then fn_makefolder("AI_GameDump") end
                fn_writefile("AI_GameDump/sbor_combat_capture.txt", table.concat(State.combatLogs, "\n"))
            end)
        end
        State.statusMsg = string.format("Combat log saved (%d calls)", #State.combatLogs)
    end)
end

-- =========================================================================
-- 5. COMPACT MOBILE + PC HUD
-- =========================================================================
local uiParent = (fn_gethui and safeCall(fn_gethui)) or safeCall(function() return CoreGui end) or LocalPlayer:WaitForChild("PlayerGui")
local gui = Instance.new("ScreenGui")
gui.Name = "SBOR_SafeHub_UI"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = uiParent

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 296, 0, 382)
frame.Position = UDim2.new(0, 14, 0, 64)
frame.BackgroundColor3 = Color3.fromRGB(19, 22, 30)
frame.BorderSizePixel = 0
frame.ClipsDescendants = true
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 9)
local stroke = Instance.new("UIStroke", frame)
stroke.Color = Color3.fromRGB(58, 72, 98)
stroke.Thickness = 1

local titleBar = Instance.new("Frame")
titleBar.Size = UDim2.new(1, 0, 0, 32)
titleBar.BackgroundColor3 = Color3.fromRGB(27, 32, 44)
titleBar.BorderSizePixel = 0
titleBar.Parent = frame
Instance.new("UICorner", titleBar).CornerRadius = UDim.new(0, 9)

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -68, 1, 0)
titleLbl.Position = UDim2.new(0, 10, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "SBO:R Safe Hub v1.2"
titleLbl.TextColor3 = Color3.fromRGB(235, 240, 250)
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 13
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = titleBar

local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.new(0, 26, 0, 22)
minBtn.Position = UDim2.new(1, -58, 0, 5)
minBtn.BackgroundColor3 = Color3.fromRGB(45, 54, 74)
minBtn.Text = "-"
minBtn.TextColor3 = Color3.fromRGB(235, 240, 250)
minBtn.Font = Enum.Font.Code
minBtn.TextSize = 14
minBtn.Parent = titleBar
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 5)

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 26, 0, 22)
closeBtn.Position = UDim2.new(1, -29, 0, 5)
closeBtn.BackgroundColor3 = Color3.fromRGB(165, 55, 60)
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(245, 245, 245)
closeBtn.Font = Enum.Font.Code
closeBtn.TextSize = 12
closeBtn.Parent = titleBar
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 5)

local body = Instance.new("Frame")
body.Size = UDim2.new(1, -16, 1, -40)
body.Position = UDim2.new(0, 8, 0, 36)
body.BackgroundTransparency = 1
body.Parent = frame

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, 0, 0, 40)
statusLbl.BackgroundColor3 = Color3.fromRGB(26, 30, 40)
statusLbl.TextColor3 = Color3.fromRGB(175, 215, 245)
statusLbl.Font = Enum.Font.Code
statusLbl.TextSize = 11
statusLbl.TextWrapped = true
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.TextYAlignment = Enum.TextYAlignment.Top
statusLbl.Text = "Loading..."
statusLbl.Parent = body
Instance.new("UICorner", statusLbl).CornerRadius = UDim.new(0, 6)
local pad = Instance.new("UIPadding", statusLbl)
pad.PaddingLeft = UDim.new(0, 6)
pad.PaddingTop = UDim.new(0, 4)

local filterBox = Instance.new("TextBox")
filterBox.Size = UDim2.new(1, 0, 0, 26)
filterBox.Position = UDim2.new(0, 0, 0, 45)
filterBox.BackgroundColor3 = Color3.fromRGB(30, 36, 48)
filterBox.PlaceholderText = "Mob Filter (empty = Nearest, e.g. Boar)"
filterBox.Text = ""
filterBox.TextColor3 = Color3.fromRGB(235, 240, 250)
filterBox.PlaceholderColor3 = Color3.fromRGB(125, 136, 156)
filterBox.Font = Enum.Font.Code
filterBox.TextSize = 11
filterBox.ClearTextOnFocus = false
filterBox.Parent = body
Instance.new("UICorner", filterBox).CornerRadius = UDim.new(0, 6)

local function makeBtn(text, xScale, yPos, wScale, color)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(wScale, -3, 0, 28)
    b.Position = UDim2.new(xScale, 0, 0, yPos)
    b.BackgroundColor3 = color
    b.Text = text
    b.TextColor3 = Color3.fromRGB(240, 244, 252)
    b.Font = Enum.Font.GothamSemibold
    b.TextSize = 11
    b.Parent = body
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    return b
end

local farmBtn     = makeBtn("Auto Farm: OFF",      0,   78,  0.5, Color3.fromRGB(70, 78, 98))
local moveBtn     = makeBtn("Move: Fly+Noclip",    0.5, 78,  0.5, Color3.fromRGB(150, 96, 40))
local flyBtn      = makeBtn("Fly (Bay): OFF",      0,   111, 0.5, Color3.fromRGB(64, 72, 90))
local noclipBtn   = makeBtn("Noclip: OFF",         0.5, 111, 0.5, Color3.fromRGB(64, 72, 90))
local flySpdBtn   = makeBtn("Fly Spd: 38",         0,   144, 0.5, Color3.fromRGB(48, 86, 130))
local hitPosBtn   = makeBtn("HitPos: Behind",      0.5, 144, 0.5, Color3.fromRGB(48, 86, 130))
local espBtn      = makeBtn("ESP Mobs: ON",        0,   177, 0.5, Color3.fromRGB(40, 138, 92))
local hlBtn       = makeBtn("Chams HL: OFF",       0.5, 177, 0.5, Color3.fromRGB(64, 72, 90))
local skillBtn    = makeBtn("Auto Skill: ON",      0,   210, 0.5, Color3.fromRGB(40, 138, 92))
local retreatBtn  = makeBtn("Safe Heal: ON",       0.5, 210, 0.5, Color3.fromRGB(40, 138, 92))
local goFieldBtn  = makeBtn("Fly To W3: OFF",      0,   243, 0.5, Color3.fromRGB(58, 86, 135))
local nextWpBtn   = makeBtn("WP: W3 (Cycle)",      0.5, 243, 0.5, Color3.fromRGB(58, 72, 98))
local matEspBtn   = makeBtn("ESP Mats: OFF",       0,   276, 0.5, Color3.fromRGB(64, 72, 90))
local acReBtn     = makeBtn("Re-Run AC Bypass",    0.5, 276, 0.5, Color3.fromRGB(42, 124, 96))
local logBtn      = makeBtn("Log Combat (10s) [Optional]", 0, 309, 1.0, Color3.fromRGB(52, 58, 76))

-- Floating Up/Down Fly Pads (visible only when manual Fly is ON)
local flyPad = Instance.new("Frame")
flyPad.Size = UDim2.new(0, 54, 0, 114)
flyPad.Position = UDim2.new(1, -72, 0.5, -57)
flyPad.BackgroundTransparency = 1
flyPad.Visible = false
flyPad.Parent = gui

local flyUpBtn = Instance.new("TextButton")
flyUpBtn.Size = UDim2.new(1, 0, 0, 52)
flyUpBtn.BackgroundColor3 = Color3.fromRGB(36, 112, 175)
flyUpBtn.Text = "UP"
flyUpBtn.TextColor3 = Color3.fromRGB(245, 250, 255)
flyUpBtn.Font = Enum.Font.GothamBold
flyUpBtn.TextSize = 13
flyUpBtn.Parent = flyPad
Instance.new("UICorner", flyUpBtn).CornerRadius = UDim.new(0, 10)

local flyDnBtn = Instance.new("TextButton")
flyDnBtn.Size = UDim2.new(1, 0, 0, 52)
flyDnBtn.Position = UDim2.new(0, 0, 0, 62)
flyDnBtn.BackgroundColor3 = Color3.fromRGB(36, 112, 175)
flyDnBtn.Text = "DN"
flyDnBtn.TextColor3 = Color3.fromRGB(245, 250, 255)
flyDnBtn.Font = Enum.Font.GothamBold
flyDnBtn.TextSize = 13
flyDnBtn.Parent = flyPad
Instance.new("UICorner", flyDnBtn).CornerRadius = UDim.new(0, 10)

trackConn(flyUpBtn.InputBegan:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
        State.flyUpHeld = true
    end
end))
trackConn(flyDnBtn.InputBegan:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
        State.flyDownHeld = true
    end
end))
trackConn(UserInputService.InputEnded:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
        State.flyUpHeld = false
        State.flyDownHeld = false
    end
end))

local function styleToggle(btn, onText, offText, val, onCol)
    btn.Text = val and onText or offText
    btn.BackgroundColor3 = val and (onCol or Color3.fromRGB(40, 138, 92)) or Color3.fromRGB(64, 72, 90)
end

-- Dragging (PC + Touch)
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

-- Button handlers
trackConn(minBtn.MouseButton1Click:Connect(function()
    State.minimized = not State.minimized
    body.Visible = not State.minimized
    frame.Size = State.minimized and UDim2.new(0, 210, 0, 32) or UDim2.new(0, 296, 0, 382)
    minBtn.Text = State.minimized and "+" or "-"
end))

trackConn(filterBox.FocusLost:Connect(function()
    Config.targetFilter = filterBox.Text or ""
    State.currentTarget = nil
end))

trackConn(farmBtn.MouseButton1Click:Connect(function()
    Config.autoFarm = not Config.autoFarm
    if Config.autoFarm then State.goFieldActive = false end
    Config.targetFilter = filterBox.Text or ""
    State.currentTarget = nil
    State.retreating = false
    styleToggle(farmBtn, "Auto Farm: ON", "Auto Farm: OFF", Config.autoFarm, Color3.fromRGB(190, 122, 32))
    styleToggle(goFieldBtn, "Fly To W" .. State.waypointIdx .. ": ON", "Fly To W" .. State.waypointIdx .. ": OFF", State.goFieldActive, Color3.fromRGB(46, 134, 222))
    if not Config.autoFarm then
        local _, root, hum = getCharRootHum()
        if hum and root then
            root.AssemblyLinearVelocity = Vector3.zero
            hum:MoveTo(root.Position)
        end
        State.statusMsg = "Auto Farm stopped."
    end
end))

trackConn(moveBtn.MouseButton1Click:Connect(function()
    Config.moveMode = (Config.moveMode == "FlyNoclip") and "Walk" or "FlyNoclip"
    moveBtn.Text = (Config.moveMode == "FlyNoclip") and "Move: Fly+Noclip" or "Move: Safe Walk"
    moveBtn.BackgroundColor3 = (Config.moveMode == "FlyNoclip") and Color3.fromRGB(150, 96, 40) or Color3.fromRGB(46, 118, 185)
end))

trackConn(flyBtn.MouseButton1Click:Connect(function()
    Config.fly = not Config.fly
    flyPad.Visible = Config.fly
    State.flyUpHeld = false
    State.flyDownHeld = false
    styleToggle(flyBtn, "Fly (Bay): ON", "Fly (Bay): OFF", Config.fly, Color3.fromRGB(46, 134, 222))
    if not Config.fly then
        local _, root = getCharRootHum()
        if root then root.AssemblyLinearVelocity = Vector3.zero end
    end
end))

trackConn(noclipBtn.MouseButton1Click:Connect(function()
    Config.noclip = not Config.noclip
    styleToggle(noclipBtn, "Noclip: ON", "Noclip: OFF", Config.noclip, Color3.fromRGB(150, 96, 40))
end))

trackConn(flySpdBtn.MouseButton1Click:Connect(function()
    Config.flySpeedIdx = (Config.flySpeedIdx % #FLY_SPEED_PRESETS) + 1
    Config.flySpeed = FLY_SPEED_PRESETS[Config.flySpeedIdx]
    flySpdBtn.Text = "Fly Spd: " .. tostring(Config.flySpeed)
end))

trackConn(hitPosBtn.MouseButton1Click:Connect(function()
    Config.hitPosMode = (Config.hitPosMode == "Behind") and "Above" or "Behind"
    hitPosBtn.Text = (Config.hitPosMode == "Behind") and "HitPos: Behind" or "HitPos: Above (+6)"
end))

trackConn(espBtn.MouseButton1Click:Connect(function()
    Config.espMobs = not Config.espMobs
    styleToggle(espBtn, "ESP Mobs: ON", "ESP Mobs: OFF", Config.espMobs)
    refreshAllMobEsp()
end))

trackConn(hlBtn.MouseButton1Click:Connect(function()
    Config.espHighlight = not Config.espHighlight
    styleToggle(hlBtn, "Chams HL: ON", "Chams HL: OFF", Config.espHighlight, Color3.fromRGB(170, 90, 45))
    refreshAllMobEsp()
end))

trackConn(skillBtn.MouseButton1Click:Connect(function()
    Config.autoSkill = not Config.autoSkill
    styleToggle(skillBtn, "Auto Skill: ON", "Auto Skill: OFF", Config.autoSkill)
end))

trackConn(retreatBtn.MouseButton1Click:Connect(function()
    Config.autoRetreat = not Config.autoRetreat
    styleToggle(retreatBtn, "Safe Heal: ON", "Safe Heal: OFF", Config.autoRetreat)
end))

trackConn(goFieldBtn.MouseButton1Click:Connect(function()
    State.goFieldActive = not State.goFieldActive
    if State.goFieldActive then
        Config.autoFarm = false
        styleToggle(farmBtn, "Auto Farm: ON", "Auto Farm: OFF", false)
    else
        local _, root, hum = getCharRootHum()
        if hum and root then
            root.AssemblyLinearVelocity = Vector3.zero
            hum:MoveTo(root.Position)
        end
    end
    styleToggle(goFieldBtn, "Fly To W" .. State.waypointIdx .. ": ON", "Fly To W" .. State.waypointIdx .. ": OFF", State.goFieldActive, Color3.fromRGB(46, 134, 222))
end))

trackConn(nextWpBtn.MouseButton1Click:Connect(function()
    State.waypointIdx = (State.waypointIdx % 10) + 1
    nextWpBtn.Text = "WP: W" .. tostring(State.waypointIdx) .. " (Cycle)"
    styleToggle(goFieldBtn, "Fly To W" .. State.waypointIdx .. ": ON", "Fly To W" .. State.waypointIdx .. ": OFF", State.goFieldActive, Color3.fromRGB(46, 134, 222))
end))

trackConn(matEspBtn.MouseButton1Click:Connect(function()
    Config.espMaterials = not Config.espMaterials
    styleToggle(matEspBtn, "ESP Mats: ON", "ESP Mats: OFF", Config.espMaterials, Color3.fromRGB(40, 130, 155))
    refreshMaterialEsp()
end))

trackConn(acReBtn.MouseButton1Click:Connect(function()
    task.spawn(runSafeAdonisBypass)
end))

trackConn(logBtn.MouseButton1Click:Connect(function()
    task.spawn(runCombatRemoteCapture10s)
end))

local function cleanup()
    if State.unloaded then return end
    State.unloaded = true
    Config.autoFarm = false
    Config.fly = false
    Config.noclip = false
    State.goFieldActive = false
    Config.espMobs = false
    Config.espMaterials = false
    State.combatLogging = false

    restoreCollision(LocalPlayer.Character)
    for m in pairs(State.espEntries) do destroyMobEsp(m) end
    clearMaterialEsp()

    if State.oldFireServer and fn_hookfunction then
        local re = Instance.new("RemoteEvent")
        pcall(fn_hookfunction, re.FireServer, State.oldFireServer)
        re:Destroy()
    end
    if State.oldInvokeServer and fn_hookfunction then
        local rf = Instance.new("RemoteFunction")
        pcall(fn_hookfunction, rf.InvokeServer, State.oldInvokeServer)
        rf:Destroy()
    end
    if State.oldKick and fn_hookfunction then
        pcall(fn_hookfunction, LocalPlayer.Kick, State.oldKick)
    end

    for _, c in ipairs(State.connections) do
        pcall(function() c:Disconnect() end)
    end
    State.connections = {}
    if gui and gui.Parent then pcall(function() gui:Destroy() end) end
end

env.__SBOR_SAFE_CLEANUP = cleanup
trackConn(closeBtn.MouseButton1Click:Connect(cleanup))

-- =========================================================================
-- 6. STARTUP, SAFE NOCLIP STEPPED & FLY/FARM HEARTBEAT
-- =========================================================================
task.spawn(function()
    runSafeAdonisBypass()
    if State.unloaded then return end
    bindWorkspaceMobWatchers()
    refreshAllMobEsp()
end)

-- Safe Noclip via CanCollide=false on Stepped (never uses StrafingNoPhysics!)
trackConn(RunService.Stepped:Connect(function()
    if State.unloaded then return end
    local char = LocalPlayer.Character
    if not char then return end
    if isNoclipNeeded() then
        State.wasNoclip = true
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") and part.CanCollide then
                part.CanCollide = false
            end
        end
    elseif State.wasNoclip then
        State.wasNoclip = false
        restoreCollision(char)
    end
end))

-- Unified smooth Heartbeat for Fly & Auto Farm
local prevTick = os.clock()
trackConn(RunService.Heartbeat:Connect(function()
    if not State.acBypassed then return end
    local now = os.clock()
    local dt = math.min(now - prevTick, 0.08)
    prevTick = now

    if Config.autoFarm or State.goFieldActive then
        pcall(stepSafeFarm, dt)
    elseif Config.fly then
        pcall(stepManualFly, dt)
    end
end))

-- Lightweight ~4 Hz loop for ESP distances & UI status
task.spawn(function()
    local tickNum = 0
    while not State.unloaded do
        if Config.espMobs then
            pcall(updateEspLabels)
        end
        tickNum += 1
        if not State.minimized and tickNum % 2 == 0 then
            local lv, exp = getPlayerLevelExp()
            local lvStr = lv and string.format("Lv.%s EXP:%s", tostring(lv), tostring(exp or 0)) or "Lv.?"
            local mobCount = 0
            for _ in pairs(State.espEntries) do mobCount += 1 end
            statusLbl.Text = string.format(
                "%s | Mobs:%d | AC:%s\n%s",
                lvStr, mobCount, State.acBypassed and "Protected" or "Pending", State.statusMsg
            )
        end
        task.wait(0.25)
    end
end)
