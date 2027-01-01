-- Tran chien sinh ton (PlaceId: 108448382032231)
-- Priority: Anti-Cheat Bypass (Zero __namecall/__index hooks, CrashReport silence, Honeypot safe, Server sanity)
-- Features: ESP (Health, Line, Box), Aim Slide (Bullet Track), Aim Kill (Free Fire Kill Aura style), Torso Lock

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then return end

local env = (getgenv and getgenv()) or _G
if type(env.__BR_SURVIVAL_CLEANUP) == "function" then
    pcall(env.__BR_SURVIVAL_CLEANUP)
end

-- Load game modules directly (pure Lua references, zero metamethod hooks)
local function safeReq(inst)
    if not inst then return nil end
    local ok, mod = pcall(require, inst)
    if ok then return mod end
    return nil
end

local Shared = ReplicatedStorage:WaitForChild("Shared", 15)
local Client = ReplicatedStorage:WaitForChild("Client", 15)
if not Shared or not Client then return end

local Net = safeReq(Shared:FindFirstChild("Net"))
local Teams = safeReq(Shared:FindFirstChild("Config") and Shared.Config:FindFirstChild("Teams"))
local Tags = safeReq(Shared:FindFirstChild("Config") and Shared.Config:FindFirstChild("Tags"))
local CombatConfig = safeReq(Shared:FindFirstChild("Config") and Shared.Config:FindFirstChild("CombatConfig"))
local Simulation = safeReq(Shared:FindFirstChild("Config") and Shared.Config:FindFirstChild("Simulation"))
local Rarities = safeReq(Shared:FindFirstChild("Config") and Shared.Config:FindFirstChild("Rarities"))
local MapConfig = safeReq(Shared:FindFirstChild("Config") and Shared.Config:FindFirstChild("MapConfig"))
local MatchClock = safeReq(Shared:FindFirstChild("Utils") and Shared.Utils:FindFirstChild("MatchClock"))
local BattleRoyaleUtils = safeReq(Shared:FindFirstChild("Utils") and Shared.Utils:FindFirstChild("BattleRoyaleUtils"))
local WeaponInfo = safeReq(Shared:FindFirstChild("Weapons") and Shared.Weapons:FindFirstChild("WeaponInfo"))
local ProjectileMod = safeReq(Shared:FindFirstChild("Weapons") and Shared.Weapons:FindFirstChild("Projectiles") and Shared.Weapons.Projectiles:FindFirstChild("Projectile"))
local ProjectileManager = safeReq(Shared:FindFirstChild("Weapons") and Shared.Weapons:FindFirstChild("Projectiles") and Shared.Weapons.Projectiles:FindFirstChild("ProjectileManager"))
local WeaponController = safeReq(Client:FindFirstChild("Combat") and Client.Combat:FindFirstChild("WeaponController"))
local State = safeReq(Client:FindFirstChild("State"))
local Me = safeReq(Client:FindFirstChild("Utils") and Client.Utils:FindFirstChild("Me"))
local BattleRoyaleConfig = safeReq(ReplicatedFirst:FindFirstChild("BattleRoyaleConfig"))

if not Net or not Net.packets then return end

-- Config
local cfg = {
    -- Auto Clear Map (Safe Anti-Ban defaults)
    autoClear = false,       -- Auto Drop -> Open Epic/Leg Chests -> Grab Guns -> Sky Hunt + Auto AimKill
    prioritizeLowHp = true,  -- Uu tien ke dich it mau (HP + Shield thap nhat)
    neverHeadshot = true,    -- Cam ban vao dau (luon giu 0% Headshot tranh 0xD512)
    autoFlySpeed = 75,       -- Toc do bay an toan (studs/s, tranh speedhack flag)
    autoFlyHeight = 34,      -- Do cao thoai (~12-20 do, tranh ban thang tu dinh dau)
    autoChestGoal = 3,       -- So ruong uu tien mo toi da khi bat dau/chua du sung tim/vang
    -- ESP
    espBox = true,
    espLine = true,
    espHealth = true,
    espInfo = true,
    espBots = true,
    espMaxDist = 850,
    -- Aim
    aimSlide = true,      -- Dan duoi (Silent Aim + Tracer redirect)
    aimKill = false,      -- Aim Kill (Free Fire Kill Aura style)
    aimPart = "LowerTorso", -- Luon nham than duoi / hong (0% Headshot)
    wallCheck = true,     -- Respect server LOS/Penetration (AC safe)
    smartPeek = false,    -- Keep OFF for strict origin integrity (no muzzle spoof)
    ignoreKnocked = false,
    ignoreSpawnProt = true,
    autoEquipGun = true,  -- Aim Kill auto-switches from Fists to a gun in loadout
    autoReload = true,
    -- Ranges & FOV
    fovRadius = 175,
    drawFov = true,
    killRange = 230,
    maxPredictVel = 75,
}

local isUnloaded = false
local conns = {}
local hookRestores = {}

local function trackConn(c)
    if c then table.insert(conns, c) end
    return c
end

local function serverNow()
    local ok, t = pcall(function()
        return workspace:GetServerTimeNow()
    end)
    return ok and type(t) == "number" and t or os.clock()
end

-- =========================================================================
-- LAYER 1: ANTI-CHEAT BYPASS (Pure-Lua hooks, CrashReport silence, Honeypot guard)
-- Never hooks game.__namecall / __index / __newindex (avoids namecallInstance kicks)
-- Never fires ReplicatedStorage.RemoteEvents or fake RayNet nothing packets
-- =========================================================================

local function hookLuaField(tbl, key, wrapperFactory)
    if type(tbl) ~= "table" or type(tbl[key]) ~= "function" then
        return false
    end
    local orig = tbl[key]
    local wrapped = wrapperFactory(orig)
    if type(table.isfrozen) == "function" and table.isfrozen(tbl) then
        if type(hookfunction) == "function" then
            local callOrig
            local closure = newcclosure and newcclosure(function(...)
                return wrapperFactory(callOrig)(...)
            end) or function(...)
                return wrapperFactory(callOrig)(...)
            end
            callOrig = hookfunction(orig, closure)
            table.insert(hookRestores, function()
                pcall(hookfunction, orig, callOrig)
            end)
            return true
        end
        return false
    end
    tbl[key] = wrapped
    table.insert(hookRestores, function()
        if tbl[key] == wrapped then
            tbl[key] = orig
        end
    end)
    return true
end

-- Silence CrashReport telemetry if our code or Drawing API triggers anything noisy
if Net.packets.reportError and type(Net.packets.reportError.send) == "function" then
    hookLuaField(Net.packets.reportError, "send", function(orig)
        return function(pkt, ...)
            if isUnloaded then
                return orig(pkt, ...)
            end
            local msg = type(pkt) == "table" and tostring(pkt.message or "") or ""
            local low = string.lower(msg)
            if string.find(low, "drawing", 1, true)
                or string.find(low, "executor", 1, true)
                or string.find(low, "hook", 1, true)
                or string.find(low, "sysoverlay", 1, true)
                or string.find(low, "coregui", 1, true)
                or string.find(low, "gethui", 1, true) then
                return
            end
            return orig(pkt, ...)
        end
    end)
end

-- =========================================================================
-- LAYER 2: TEAM, BOT, STATE & TARGET IDENTIFICATION
-- =========================================================================

local TAG_BOT = (Tags and Tags.Bot) or "Bot"
local TAG_MINE = (Tags and Tags.Mine) or "Mine"
local TAG_DRONE = (Tags and Tags.Drone) or "Drone"
local TAG_TURRET = (Tags and Tags.Turret) or "Turret"
local TAG_DUMMY = (Tags and Tags.Dummy) or "Dummy"

local function isGadgetOrNonCombatant(model)
    if CollectionService:HasTag(model, TAG_MINE)
        or CollectionService:HasTag(model, TAG_DRONE)
        or CollectionService:HasTag(model, TAG_TURRET) then
        return true
    end
    -- Skip lobby/menu decoration rigs (no UserId attribute and not a player character)
    local name = model.Name
    if name == "SoloGuy" or name == "DuoGuy1" or name == "DuoGuy2"
        or name == "TrioGuy1" or name == "TrioGuy3" or name == "Shirt" or name == "Rig" then
        return true
    end
    return false
end

local function isMatchActiveForMe()
    if State and State.Combat then
        local okLanded, landed = pcall(State.Combat.hasLanded)
        if okLanded and not landed then
            return false
        end
        local okKnocked, knocked = pcall(State.Combat.isKnocked)
        if okKnocked and knocked then
            return false
        end
    end
    if Teams and Teams.of and Teams.isLobbyTeam then
        local myTeam = Teams.of(LocalPlayer)
        if myTeam and Teams.isLobbyTeam(myTeam) then
            return false
        end
    end
    local myCh = LocalPlayer.Character
    if not myCh or not myCh.Parent then return false end
    local myHum = myCh:FindFirstChildOfClass("Humanoid")
    if not myHum or myHum.Health <= 0 then return false end
    return true
end

local function getMatchBotsTable()
    if State and State.Match and State.Match.bots then
        local ok, b = pcall(State.Match.bots)
        if ok and type(b) == "table" then return b end
    end
    return nil
end

local function isFriendlyEntity(plr, model)
    if plr then
        if plr == LocalPlayer then return true end
        if Teams and Teams.yJjidxbrDnTwknbg then
            local ok, fr = pcall(Teams.yJjidxbrDnTwknbg, LocalPlayer, plr)
            if ok then return fr == true end
        end
        local myTeam = LocalPlayer:GetAttribute("Team")
        local oTeam = plr:GetAttribute("Team")
        if myTeam and oTeam and myTeam ~= "Player" and myTeam == oTeam then
            return true
        end
        local myParty = LocalPlayer:GetAttribute("Party")
        local oParty = plr:GetAttribute("Party")
        if myParty and oParty and myParty == oParty then
            return true
        end
        return false
    end
    if model then
        local uid = model:GetAttribute("UserId")
        if uid then
            local bots = getMatchBotsTable()
            if bots then
                local info = bots[tostring(uid)]
                if info and info.Team and Teams and Teams.fromEnum and Teams.areTeamsFriendly then
                    local ok, tEnum = pcall(Teams.fromEnum, info.Team)
                    if ok and tEnum then
                        local ok2, fr = pcall(Teams.areTeamsFriendly, Teams.of(LocalPlayer), tEnum)
                        if ok2 then return fr == true end
                    end
                end
            end
            local myTeam = LocalPlayer:GetAttribute("Team")
            local bTeam = model:GetAttribute("Team")
            if myTeam and bTeam and myTeam ~= "Player" and myTeam == bTeam then
                return true
            end
            return false
        end
        local ownerId = model:GetAttribute("OwnerId")
        if ownerId then
            local ownerPlr = Players:GetPlayerByUserId(ownerId)
            if ownerPlr then
                return isFriendlyEntity(ownerPlr, nil)
            end
        end
    end
    return false
end

local function getTorsoPart(model)
    if not model then return nil end
    -- Strictly aim at LowerTorso / Root (well below Head to avoid accidental headshots)
    return model:FindFirstChild("LowerTorso")
        or model:FindFirstChild("HumanoidRootPart")
        or model:FindFirstChild("Torso")
        or model:FindFirstChild("LeftUpperLeg")
        or model:FindFirstChild("UpperTorso")
        or model.PrimaryPart
end

local function collectBodyCandidatePoints(model)
    local pts = {}
    if not model then return pts end
    local lt = model:FindFirstChild("LowerTorso")
    local hrp = model:FindFirstChild("HumanoidRootPart")
    local ut = model:FindFirstChild("UpperTorso")
    local torso = model:FindFirstChild("Torso")
    local lLeg = model:FindFirstChild("LeftUpperLeg")
    local rLeg = model:FindFirstChild("RightUpperLeg")

    if lt and lt:IsA("BasePart") then
        table.insert(pts, lt.Position - Vector3.new(0, 0.15, 0))
    end
    if hrp and hrp:IsA("BasePart") then
        table.insert(pts, hrp.Position - Vector3.new(0, 0.45, 0))
    end
    if torso and torso:IsA("BasePart") then
        table.insert(pts, torso.Position - Vector3.new(0, 0.45, 0))
    end
    if lLeg and lLeg:IsA("BasePart") then
        table.insert(pts, lLeg.Position)
    end
    if rLeg and rLeg:IsA("BasePart") then
        table.insert(pts, rLeg.Position)
    end
    if ut and ut:IsA("BasePart") then
        table.insert(pts, ut.Position - Vector3.new(0, 0.72, 0))
    end
    if #pts == 0 then
        local fallback = getTorsoPart(model)
        if fallback then
            table.insert(pts, fallback.Position - Vector3.new(0, 0.35, 0))
        end
    end
    return pts
end

local function isInLobbyArea(pos)
    if not pos then return true end
    -- Game LobbyOffset ~ (24000, 0, 0) and WaitingRoomOffset ~ (20000, 0, 0)
    if math.abs(pos.X) > 15000 then
        return true
    end
    return false
end

local function isTargetInvincible(hum)
    if not cfg.ignoreSpawnProt or not hum then return false end
    local invUntil = hum:GetAttribute("InvincibleTime")
    if type(invUntil) == "number" and invUntil > serverNow() then
        return true
    end
    return false
end

local function isTargetKnocked(model, hum)
    if model and model:GetAttribute("KnockedUntil") ~= nil then return true end
    if hum and hum:GetAttribute("KnockedUntil") ~= nil then return true end
    return false
end

local function collectEnemies(forESP)
    local results = {}
    local seenModels = {}

    local function tryAdd(model, plr, isBot)
        if not model or seenModels[model] or not model:IsDescendantOf(workspace) then return end
        seenModels[model] = true
        if model == LocalPlayer.Character then return end
        if isGadgetOrNonCombatant(model) then return end

        local hum = model:FindFirstChildOfClass("Humanoid")
        if not hum or hum.Health <= 0 then return end

        local torso = getTorsoPart(model)
        local hrp = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or torso
        if not torso or not hrp then return end

        if isInLobbyArea(hrp.Position) then return end
        if isFriendlyEntity(plr, model) then return end

        if not forESP then
            if isTargetInvincible(hum) then return end
            if cfg.ignoreKnocked and isTargetKnocked(model, hum) then return end
        end

        local shields = hum:GetAttribute("Shields")
        local shieldVal = type(shields) == "number" and math.max(0, shields) or 0
        local displayName = (plr and (plr.DisplayName or plr.Name)) or model.Name
        if isBot and not plr then
            local bots = getMatchBotsTable()
            local uid = model:GetAttribute("UserId")
            if bots and uid and bots[tostring(uid)] and bots[tostring(uid)].Name then
                displayName = bots[tostring(uid)].Name
            end
        end

        table.insert(results, {
            model = model,
            player = plr,
            isBot = isBot,
            hum = hum,
            torso = torso,
            hrp = hrp,
            hp = hum.Health,
            maxHp = hum.MaxHealth > 0 and hum.MaxHealth or 250,
            shields = shieldVal,
            knocked = isTargetKnocked(model, hum),
            invincible = isTargetInvincible(hum),
            name = displayName,
        })
    end

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            tryAdd(plr.Character, plr, false)
        end
    end

    if cfg.espBots or not forESP then
        local ok, tagged = pcall(function()
            return CollectionService:GetTagged(TAG_BOT)
        end)
        if ok and type(tagged) == "table" then
            for _, inst in ipairs(tagged) do
                if inst:IsA("Model") then
                    -- Respect espBots for visual ESP; combat always targets hostile bots unless espBots toggled? Keep combat targeting hostile bots!
                    if not forESP or cfg.espBots then
                        tryAdd(inst, nil, true)
                    end
                end
            end
        end
    end

    return results
end

-- =========================================================================
-- LAYER 3: EXACT BALLISTICS, PENETRATION & VISIBILITY SOLVER
-- Matches Projectile.lua (GRAVITY_Y=-100, DRAG=0.01, LIFT=0.002, step=0.01)
-- Matches ServerPooledActor.lua Raycast + penetrate()
-- =========================================================================

local GRAVITY_Y = (ProjectileMod and ProjectileMod.GRAVITY_Y) or -100
local DRAG_COEFF = (ProjectileMod and ProjectileMod.DRAG_COEFF) or 0.01
local LIFT_COEFF = (ProjectileMod and ProjectileMod.LIFT_COEFF) or 0.002
local PROJ_STEP = (Simulation and Simulation.ProjectileStep) or 0.01

local function stepProjectileSim(pos, vel, dt)
    local mag = vel.Magnitude
    local accel = Vector3.new(0, GRAVITY_Y, 0)
    if mag > 1e-6 then
        local u = vel / mag
        local magSq = mag * mag
        if mag * DRAG_COEFF > 1 then
            accel = accel - vel
        else
            accel = accel - u * (magSq * DRAG_COEFF)
        end
        local uy = u.Y
        local upPerp = Vector3.new(0, 1, 0) - u * uy
        local denomSq = 1 - uy * uy
        if denomSq > 1e-12 then
            local lift = math.min(magSq * LIFT_COEFF, -GRAVITY_Y) / math.sqrt(denomSq)
            accel = accel + upPerp * lift
        end
    end
    if accel.Y > 0 then
        accel = Vector3.new(accel.X, 0, accel.Z)
    end
    local nextVel = vel + accel * dt
    return pos + nextVel * dt, nextVel
end

local function simulateTrajectoryDrop(origin, dirUnit, speed, flightTime)
    local pos = origin
    local vel = dirUnit * speed
    local t = 0
    local steps = math.min(math.floor(flightTime / PROJ_STEP + 0.5), 180)
    for _ = 1, steps do
        pos, vel = stepProjectileSim(pos, vel, PROJ_STEP)
        t = t + PROJ_STEP
    end
    local rem = flightTime - t
    if rem > 1e-4 then
        pos, vel = stepProjectileSim(pos, vel, rem)
    end
    local idealStraight = origin + dirUnit * (speed * flightTime)
    return pos - idealStraight, vel
end

local bodyCheckParams = RaycastParams.new()
bodyCheckParams.FilterType = Enum.RaycastFilterType.Include
bodyCheckParams.RespectCanCollide = false

local function isPartHeadOrAccessory(inst, targetModel)
    if not inst or not targetModel or not inst:IsDescendantOf(targetModel) then
        return false
    end
    if inst.Name == "Head" then return true end
    local acc = inst:FindFirstAncestorWhichIsA("Accessory")
    if acc and acc:IsDescendantOf(targetModel) then
        local head = targetModel:FindFirstChild("Head")
        if head and inst.Position.Y >= head.Position.Y - 0.8 then
            return true
        end
    end
    return false
end

local function isArrivalSafeFromHead(targetPoint, incomingUnit, targetEntry)
    if not cfg.neverHeadshot then return true end
    if not targetEntry or not targetEntry.model then return false end
    bodyCheckParams.FilterDescendantsInstances = { targetEntry.model }
    local startCheck = targetPoint - incomingUnit * 4.5
    local hit = workspace:Raycast(startCheck, incomingUnit * 7.5, bodyCheckParams)
    if not hit then
        return true
    end
    if isPartHeadOrAccessory(hit.Instance, targetEntry.model) then
        return false
    end
    local head = targetEntry.model:FindFirstChild("Head")
    if head and head:IsA("BasePart") and hit.Position.Y >= (head.Position.Y - head.Size.Y * 0.6) then
        return false
    end
    return true
end

local function solvePointBallisticAim(origin, targetPos, targetEntry, weaponCfg)
    local vel = targetEntry.hrp.AssemblyLinearVelocity
    if vel.Magnitude > cfg.maxPredictVel then
        vel = vel.Unit * cfg.maxPredictVel
    end
    if math.abs(vel.Y) < 2 then
        vel = Vector3.new(vel.X, 0, vel.Z)
    end

    local projCfg = weaponCfg and weaponCfg.Projectile
    if not projCfg or not projCfg.Velocity or projCfg.Velocity <= 0 then
        local d = targetPos - origin
        if d.Magnitude < 1e-4 then return Vector3.new(0, 0, -1), targetPos, Vector3.new(0, 0, -1) end
        local u = d.Unit
        return u, targetPos, u
    end

    local speed = projCfg.Velocity
    local aimPos = targetPos
    local predTarget = targetPos
    local dist = (aimPos - origin).Magnitude
    local flightTime = dist / speed
    local arrivalVel = (targetPos - origin).Unit * speed

    for _ = 1, 2 do
        predTarget = targetPos + vel * math.min(flightTime, 1.5)
        local directVec = predTarget - origin
        if directVec.Magnitude < 1e-4 then break end
        local dirTry = directVec.Unit
        local dropDelta, endVel = simulateTrajectoryDrop(origin, dirTry, speed, math.min(flightTime, 1.8))
        arrivalVel = endVel
        aimPos = predTarget - dropDelta
        local newVec = aimPos - origin
        if newVec.Magnitude > 1e-4 then
            flightTime = newVec.Magnitude / speed
        end
    end

    local finalVec = aimPos - origin
    if finalVec.Magnitude < 1e-4 then
        return Vector3.new(0, 0, -1), targetPos, Vector3.new(0, 0, -1)
    end
    local arrUnit = arrivalVel.Magnitude > 1e-4 and arrivalVel.Unit or finalVec.Unit
    return finalVec.Unit, aimPos, arrUnit, predTarget
end

local function computeBallisticAim(origin, targetEntry, weaponCfg)
    local candidates = collectBodyCandidatePoints(targetEntry.model)
    for _, pt in ipairs(candidates) do
        local dir, aimPos, arrUnit, predPt = solvePointBallisticAim(origin, pt, targetEntry, weaponCfg)
        if isArrivalSafeFromHead(predPt or pt, arrUnit or dir, targetEntry) then
            return dir, aimPos
        end
    end
    return nil, nil
end

local losParams = RaycastParams.new()
losParams.FilterType = Enum.RaycastFilterType.Exclude
losParams.CollisionGroup = "Projectiles"
losParams.RespectCanCollide = true

local function buildIgnoreList()
    local list = {}
    if LocalPlayer.Character then
        table.insert(list, LocalPlayer.Character)
    end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character and isFriendlyEntity(plr, nil) then
            table.insert(list, plr.Character)
        end
    end
    return list
end

local function isPartOfModel(inst, model)
    return inst and model and inst:IsDescendantOf(model)
end

local function canHitFromOrigin(origin, targetEntry, penetration)
    local candidates = collectBodyCandidatePoints(targetEntry.model)
    local targetPos = candidates[1] or targetEntry.torso.Position
    local dir = targetPos - origin
    local dist = dir.Magnitude
    if dist < 2 then
        return isArrivalSafeFromHead(targetPos, Vector3.new(0, 0, -1), targetEntry)
    end

    if not cfg.wallCheck then
        return true
    end

    losParams.FilterDescendantsInstances = buildIgnoreList()
    local pen = type(penetration) == "number" and penetration or 0
    local hit = workspace:Raycast(origin, dir, losParams)
    if not hit then
        return true
    end
    if isPartOfModel(hit.Instance, targetEntry.model) then
        if isPartHeadOrAccessory(hit.Instance, targetEntry.model) then
            return false
        end
        return true
    end
    -- Try exact server penetration logic
    local filterList = buildIgnoreList()
    local curParams = RaycastParams.new()
    curParams.FilterType = Enum.RaycastFilterType.Exclude
    curParams.CollisionGroup = "Projectiles"
    curParams.RespectCanCollide = true
    curParams.FilterDescendantsInstances = filterList

    local safety = 0
    while hit and pen > 0 and not isPartOfModel(hit.Instance, targetEntry.model) and safety < 6 do
        safety = safety + 1
        local backParams = RaycastParams.new()
        backParams.FilterType = Enum.RaycastFilterType.Include
        backParams:AddToFilter(hit.Instance)
        local backVec = dir.Unit * -pen
        local exitHit = workspace:Raycast(hit.Position - backVec, 2 * backVec, backParams)
        if not exitHit then
            return false
        end
        pen = pen - (exitHit.Position - hit.Position).Magnitude
        if pen < 0 then
            return false
        end
        curParams:AddToFilter(hit.Instance)
        hit = workspace:Raycast(origin, dir, curParams)
        if not hit then
            return true
        end
        if isPartOfModel(hit.Instance, targetEntry.model) then
            return not isPartHeadOrAccessory(hit.Instance, targetEntry.model)
        end
    end

    return false
end

local PEEK_OFFSETS = {
    Vector3.new(0, 3.0, 0),
    Vector3.new(2.8, 1.2, 0),
    Vector3.new(-2.8, 1.2, 0),
    Vector3.new(0, 1.2, 2.8),
    Vector3.new(0, 1.2, -2.8),
}

local function resolveBestOriginForTarget(baseOrigin, targetEntry, penetration)
    if canHitFromOrigin(baseOrigin, targetEntry, penetration) then
        return baseOrigin, true
    end
    if not cfg.wallCheck then
        return baseOrigin, true
    end
    if not cfg.smartPeek then
        return nil, false
    end
    local myCh = LocalPlayer.Character
    local head = myCh and myCh:FindFirstChild("Head")
    local root = (head and head.Position) or baseOrigin
    losParams.FilterDescendantsInstances = buildIgnoreList()
    for _, off in ipairs(PEEK_OFFSETS) do
        local cand = root + off
        -- Ensure our character can actually peek to cand unobstructed (prevents clipping walls)
        local peekCheck = workspace:Raycast(root, cand - root, losParams)
        if not peekCheck and canHitFromOrigin(cand, targetEntry, penetration) then
            return cand, true
        end
    end
    return nil, false
end

-- =========================================================================
-- LAYER 4: TARGET SELECTORS (AIM SLIDE FOV + AIM KILL 360 AURA)
-- =========================================================================

local function getScreenCenter()
    local cam = workspace.CurrentCamera
    if State and State.Combat and State.Combat.crosshairPosition then
        local ok, pos = pcall(State.Combat.crosshairPosition)
        if ok and typeof(pos) == "Vector2" and pos.Magnitude > 1 then
            return pos
        end
    end
    if cam then
        local vp = cam.ViewportSize
        return Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    end
    return Vector2.new(500, 300)
end

local function getEquippedWeaponObj()
    if WeaponController and type(WeaponController.getEquipped) == "function" then
        local ok, w = pcall(WeaponController.getEquipped)
        if ok and type(w) == "table" and w.Config then
            return w
        end
    end
    return nil
end

local function getWeaponOriginAndStats(baseRay)
    local w = getEquippedWeaponObj()
    local wCfg = w and w.Config
    local maxRange = (wCfg and wCfg.Projectile and wCfg.Projectile.Range)
        or (wCfg and wCfg.Melee and ((wCfg.Melee.AttackRadius and wCfg.Melee.AttackRadius * 3) or (wCfg.Melee.AttackCone and wCfg.Melee.AttackCone.Height * 1.5)))
        or 500
    local pen = wCfg and wCfg.Projectile and wCfg.Projectile.Penetration or 0
    local origin = baseRay and baseRay.Origin
    if not origin or origin.Magnitude < 0.01 then
        if Me and Me.getPosition then
            origin = Me.getPosition()
        end
        if not origin then
            local cam = workspace.CurrentCamera
            origin = cam and cam.CFrame.Position or Vector3.new(0, 0, 0)
        end
    end
    return origin, maxRange, pen, wCfg, w
end

local function selectAimSlideTarget(baseRay)
    local cam = workspace.CurrentCamera
    if not cam then return nil, nil, nil end
    local center = getScreenCenter()
    local origin, maxRange, pen, wCfg = getWeaponOriginAndStats(baseRay)
    local enemies = collectEnemies(false)
    local best, bestScore, bestOrigin = nil, math.huge, nil

    for _, e in ipairs(enemies) do
        local dist3D = (e.torso.Position - origin).Magnitude
        if dist3D <= maxRange then
            local screenPos, onScreen = cam:WorldToViewportPoint(e.torso.Position)
            if onScreen and screenPos.Z > 0 then
                local fovDist = (Vector2.new(screenPos.X, screenPos.Y) - center).Magnitude
                if fovDist <= cfg.fovRadius then
                    local useOrig, okHit = resolveBestOriginForTarget(origin, e, pen)
                    if okHit then
                        -- Slight penalty for knocked targets so standing enemies always die first
                        local score = fovDist + (e.knocked and 120 or 0)
                        if score < bestScore then
                            bestScore = score
                            best = e
                            bestOrigin = useOrig
                        end
                    end
                end
            end
        end
    end

    if best then
        local dir, aimPos = computeBallisticAim(bestOrigin, best, wCfg)
        if dir then
            return best, bestOrigin, dir, aimPos
        end
    end
    return nil, nil, nil, nil
end

local function selectAimKillTarget(origin, maxRange, pen, wCfg)
    local enemies = collectEnemies(false)
    local best, bestScore, bestOrigin, bestDir, bestAimPos = nil, math.huge, nil, nil, nil
    local rangeLimit = math.min(cfg.killRange, maxRange * 0.95)
    local lowHpMode = cfg.prioritizeLowHp or cfg.autoClear

    for _, e in ipairs(enemies) do
        local dist3D = (e.torso.Position - origin).Magnitude
        if dist3D <= rangeLimit then
            local useOrig, okHit = resolveBestOriginForTarget(origin, e, pen)
            if okHit then
                local dir, aimPos = computeBallisticAim(useOrig, e, wCfg)
                if dir then
                    local totalHp = e.hp + e.shields
                    local score
                    if lowHpMode then
                        score = totalHp + (e.knocked and 85 or 0) + (dist3D * 0.02)
                    else
                        score = dist3D + (e.knocked and 85 or 0) + (e.hp * 0.15)
                    end
                    if score < bestScore then
                        bestScore = score
                        best = e
                        bestOrigin = useOrig
                        bestDir = dir
                        bestAimPos = aimPos
                    end
                end
            end
        end
    end

    if best and bestDir then
        return best, bestOrigin, bestDir, bestAimPos
    end
    return nil, nil, nil, nil
end

-- =========================================================================
-- LAYER 5: STEALTH PURE-LUA HOOKS (NO METAMETHODS!)
-- Intercepts Net.packets.GQvD7hNh33MTxxMt (Weapon Fire),
-- Net.packets.TdivWwgbyQgD0Auy (AimIK Sync),
-- and ProjectileManager.RegisterProjectile (Visual "Dan Duoi" Tracer)
-- =========================================================================

local activeLockedTarget = nil
local activeOverrideDir = nil
local activeOverrideOrigin = nil
local overrideExpiresAt = 0

local function refreshRedirectState(baseRay)
    local now = os.clock()
    if activeOverrideDir and now < overrideExpiresAt and activeLockedTarget then
        return activeLockedTarget, activeOverrideOrigin, activeOverrideDir
    end
    if cfg.aimKill then
        local origin, maxRange, pen, wCfg = getWeaponOriginAndStats(baseRay)
        local tgt, orig, dir = selectAimKillTarget(origin, maxRange, pen, wCfg)
        if tgt and dir then
            activeLockedTarget = tgt
            activeOverrideOrigin = orig
            activeOverrideDir = dir
            overrideExpiresAt = now + 0.12
            return tgt, orig, dir
        end
    end
    if cfg.aimSlide then
        local tgt, orig, dir = selectAimSlideTarget(baseRay)
        if tgt and dir then
            activeLockedTarget = tgt
            activeOverrideOrigin = orig
            activeOverrideDir = dir
            overrideExpiresAt = now + 0.12
            return tgt, orig, dir
        end
    end
    return nil, nil, nil
end

-- 1) Redirect client tracer projectile ("Dan Duoi") visibly toward target torso
if ProjectileManager and type(ProjectileManager.RegisterProjectile) == "function" then
    hookLuaField(ProjectileManager, "RegisterProjectile", function(orig)
        return function(selfMgr, proj, unstepped, ...)
            if not isUnloaded and (cfg.aimSlide or cfg.aimKill) and proj and proj.UserId == LocalPlayer.UserId then
                local baseRay = Ray.new(proj.Origin, proj.Velocity)
                local tgt, useOrig, dir = refreshRedirectState(baseRay)
                if tgt and dir and proj.Velocity then
                    local spd = proj.Velocity.Magnitude
                    if spd > 1 then
                        if useOrig and (useOrig - proj.Origin).Magnitude <= 6 then
                            proj.Origin = useOrig
                            proj.Position = useOrig
                        end
                        proj.Velocity = dir * spd
                    end
                end
            end
            return orig(selfMgr, proj, unstepped, ...)
        end
    end)
end

-- 2) Redirect outgoing attack rays cleanly to server
if Net.packets.GQvD7hNh33MTxxMt and type(Net.packets.GQvD7hNh33MTxxMt.send) == "function" then
    hookLuaField(Net.packets.GQvD7hNh33MTxxMt, "send", function(orig)
        return function(pkt, ...)
            if not isUnloaded and (cfg.aimSlide or cfg.aimKill) and type(pkt) == "table" and type(pkt.ttuzhcI2rJ9PYLJg) == "table" then
                local rays = pkt.ttuzhcI2rJ9PYLJg
                local firstRay = rays[1]
                local tgt, useOrig, dir = refreshRedirectState(firstRay)
                if tgt and dir and useOrig then
                    local _, _, _, wCfg = getWeaponOriginAndStats(firstRay)
                    for i = 1, #rays do
                        local r = rays[i]
                        -- Keep authentic muzzle/character ray.Origin so server origin checks always pass
                        local rOrig = (r and r.Origin) or useOrig
                        local rDist = (r and r.Direction and r.Direction.Magnitude > 1) and r.Direction.Magnitude or ((tgt.torso.Position - rOrig).Magnitude)
                        local d = dir
                        if #rays > 1 and wCfg and wCfg.Projectile and wCfg.Projectile.Bullets then
                            -- Keep pellet spread strictly horizontal/downward (jy <= 0) so pellets never touch Head
                            local jx = ((i % 3) - 1) * 0.0022
                            local jy = -((math.floor(i / 3) % 3) * 0.0014)
                            d = (dir + Vector3.new(jx, jy, 0)).Unit
                        end
                        rays[i] = Ray.new(rOrig, d * rDist)
                    end
                end
            end
            return orig(pkt, ...)
        end
    end)
end

-- 3) Sync outgoing AimIK lookVector with locked target during shots (preserve natural recoil)
if Net.packets.TdivWwgbyQgD0Auy and type(Net.packets.TdivWwgbyQgD0Auy.send) == "function" then
    hookLuaField(Net.packets.TdivWwgbyQgD0Auy, "send", function(orig)
        return function(pkt, ...)
            if not isUnloaded and (cfg.aimSlide or cfg.aimKill) and type(pkt) == "table" and activeOverrideDir and os.clock() < overrideExpiresAt then
                pkt.lookVector = activeOverrideDir
            end
            return orig(pkt, ...)
        end
    end)
end

-- =========================================================================
-- LAYER 6: AIM KILL LOOP (Free Fire Kill Aura style — 360 Auto Fire & Reload)
-- =========================================================================

local statusInfo = {
    weapon = "-",
    targetName = "None",
    targetDist = 0,
    enemyCount = 0,
    lastShotAt = 0,
    shotsFired = 0,
    autoMode = "Idle",
}

local function isCombatGunInfo(info, wCfg)
    if not info or not wCfg or not wCfg.General then return false end
    if info.Id == "Leviathan Hook" or info.Id == "Fists" then return false end
    if wCfg.General.Slot == "Melee" then return false end
    if not wCfg.Projectile and not wCfg.Spray then return false end
    return true
end

local function tryAutoEquipBestGun()
    if not cfg.autoEquipGun or not State or not State.Combat then return end
    local okSlot, curSlot = pcall(State.Combat.equippedSlot)
    local okInfo, loadoutInfo = pcall(State.Combat.loadoutInfo)
    local okCfgs, loadoutCfgs = pcall(State.Combat.loadoutConfigs)
    if not okSlot or type(loadoutInfo) ~= "table" or type(loadoutCfgs) ~= "table" then return end

    local numSlots = 3
    if State.Loadout and State.Loadout.numSlots then
        local okN, n = pcall(State.Loadout.numSlots)
        if okN and type(n) == "number" and n >= 1 then numSlots = n end
    end

    local curInfo = curSlot and loadoutInfo[curSlot]
    local curCfg = curSlot and loadoutCfgs[curSlot]
    local curValid = isCombatGunInfo(curInfo, curCfg)
    local curRarity = (curValid and curCfg.General and curCfg.General.Rarity) or -1

    local bestSlot, bestScore = nil, -1
    for slot = 1, numSlots do
        local info = loadoutInfo[slot]
        local c = loadoutCfgs[slot]
        if isCombatGunInfo(info, c) then
            local rarity = (c.General and c.General.Rarity) or 1
            local rangeBonus = (c.Projectile and c.Projectile.Range and math.min(c.Projectile.Range, 500) * 0.05) or 0
            local score = rarity * 100 + rangeBonus + (slot == curSlot and 5 or 0)
            if score > bestScore then
                bestScore = score
                bestSlot = slot
            end
        end
    end

    if bestSlot and bestSlot ~= curSlot then
        if not curValid or ((loadoutCfgs[bestSlot].General.Rarity or 1) > curRarity) then
            pcall(State.Combat.equippedSlot, bestSlot)
        end
    end
end

-- =========================================================================
-- LAYER 6B: AUTO FARM / CLEAR MAP ENGINE
-- Drop -> Open Epic(4)/Legendary(5) Chests -> Grab Guns -> Sky Orbit + LowHP AimKill
-- =========================================================================

local TAG_CHEST = (Tags and Tags.Chest) or "Chest"
local RARITY_EPIC = 4
local RARITY_LEGENDARY = 5
if type(Rarities) == "table" then
    for idx, rName in ipairs(Rarities) do
        if rName == "Epic" then RARITY_EPIC = idx end
        if rName == "Legendary" then RARITY_LEGENDARY = idx end
    end
end

local autoState = {
    flightTarget = nil,
    flightLook = nil,
    hoverPos = nil,
    openedChests = {},      -- [chestInst] = timestamp
    holdChest = nil,
    holdChestSince = 0,
    lootWaitUntil = 0,
    pickupCooldown = {},    -- [id] = timestamp
    chestsOpenedCount = 0,
    lootPhaseDone = false,
    lastDropSend = 0,
    savedCollide = {},      -- kept for compatibility
    linearVel = nil,
    isFlying = false,
    orbitSeed = math.random() * 6.28,
}

local function restoreCollision()
    if autoState.linearVel then
        pcall(function()
            autoState.linearVel.Enabled = false
            autoState.linearVel:Destroy()
        end)
        autoState.linearVel = nil
    end
    for part, orig in pairs(autoState.savedCollide) do
        if typeof(part) == "Instance" and part.Parent then
            pcall(function() part.CanCollide = orig end)
        end
    end
    table.clear(autoState.savedCollide)
    autoState.isFlying = false
end

local function ensureFlightMover(hrp)
    if not hrp or not hrp.Parent then return nil end
    local att = hrp:FindFirstChild("RootAttachment") or hrp:FindFirstChildOfClass("Attachment")
    if not att then return nil end
    if not autoState.linearVel or autoState.linearVel.Parent ~= hrp then
        if autoState.linearVel then
            pcall(function() autoState.linearVel:Destroy() end)
        end
        local lv = Instance.new("LinearVelocity")
        lv.Name = "SysGlideVel"
        lv.MaxForce = 120000
        lv.RelativeTo = Enum.ActuatorRelativeTo.World
        lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
        lv.VectorVelocity = Vector3.zero
        lv.Attachment0 = att
        lv.Enabled = true
        lv.Parent = hrp
        autoState.linearVel = lv
    end
    autoState.linearVel.Attachment0 = att
    autoState.linearVel.Enabled = true
    return autoState.linearVel
end

local navRayParams = RaycastParams.new()
navRayParams.FilterType = Enum.RaycastFilterType.Exclude
navRayParams.CollisionGroup = "Characters"
navRayParams.RespectCanCollide = true

local function computeObstacleFreeVelocity(myPos, dest, ch, maxSpd)
    local delta = dest - myPos
    local dist = delta.Magnitude
    if dist <= 3.0 then
        -- Smooth hover hold with slight anti-gravity damping
        return delta * 4.5
    end
    local dir = delta.Unit
    navRayParams.FilterDescendantsInstances = { ch }
    local lookDist = math.min(dist, 22)
    local hit = workspace:Raycast(myPos, dir * lookDist, navRayParams)
    if hit then
        -- Obstacle ahead: never noclip through walls! Check overhead and steer UP/AROUND cleanly
        local upHit = workspace:Raycast(myPos, Vector3.new(0, 18, 0), navRayParams)
        if not upHit then
            local steer = (Vector3.new(0, 1.0, 0) + Vector3.new(dir.X, 0, dir.Z) * 0.35).Unit
            return steer * math.min(maxSpd, 70)
        end
        local right = Vector3.new(-dir.Z, 0, dir.X)
        if right.Magnitude > 0.05 then
            right = right.Unit
            if not workspace:Raycast(myPos, right * 14, navRayParams) then
                return right * math.min(maxSpd, 65)
            else
                return -right * math.min(maxSpd, 65)
            end
        end
    end
    local spd = math.min(maxSpd, math.max(18, dist * 3.8))
    return dir * spd
end

local function getMatchNow()
    if MatchClock and type(MatchClock.now) == "function" then
        local ok, t = pcall(MatchClock.now)
        if ok and type(t) == "number" then return t end
    end
    return serverNow()
end

local function getSafeZoneInfo()
    if BattleRoyaleUtils and type(BattleRoyaleUtils.getSafeZoneNow) == "function" then
        local ok, z = pcall(BattleRoyaleUtils.getSafeZoneNow)
        if ok and type(z) == "table" and typeof(z.Position) == "Vector3" and type(z.Radius) == "number" then
            return z.Position, z.Radius
        end
    end
    if State and State.BattleRoyale and State.BattleRoyale.safeZone then
        local ok, z = pcall(State.BattleRoyale.safeZone)
        if ok and type(z) == "table" and typeof(z.Position) == "Vector3" and type(z.Radius) == "number" then
            return z.Position, z.Radius
        end
    end
    return nil, nil
end

local function clampToSafeZone(pos, margin)
    local zCenter, zRadius = getSafeZoneInfo()
    if not zCenter or not zRadius or zRadius <= 25 then
        return pos
    end
    local maxR = math.max(15, zRadius - (margin or 18))
    local dx = pos.X - zCenter.X
    local dz = pos.Z - zCenter.Z
    local xzMag = math.sqrt(dx * dx + dz * dz)
    if xzMag > maxR and xzMag > 1e-4 then
        local s = maxR / xzMag
        return Vector3.new(zCenter.X + dx * s, pos.Y, zCenter.Z + dz * s)
    end
    return pos
end

local function getGroundY(x, z, fallbackY)
    local p = RaycastParams.new()
    p.FilterType = Enum.RaycastFilterType.Exclude
    p.CollisionGroup = "Characters"
    p.RespectCanCollide = true
    p.FilterDescendantsInstances = buildIgnoreList()
    local hit = workspace:Raycast(Vector3.new(x, (fallbackY or 250) + 220, z), Vector3.new(0, -800, 0), p)
    if hit then
        return hit.Position.Y
    end
    return fallbackY or 20
end

local function evaluateMyLoadout()
    local numSlots = 3
    if State and State.Loadout and State.Loadout.numSlots then
        local okN, n = pcall(State.Loadout.numSlots)
        if okN and type(n) == "number" and n >= 1 then numSlots = n end
    end
    local gunCount = 0
    local emptySlot = nil
    local meleeSlot = nil
    local weakestSlot = nil
    local weakestRarity = 999
    local bestGunRarity = 0
    local maxGunRange = 220
    local hasLegendary = false

    local loadout = {}
    if State and State.Combat and State.Combat.myLoadout then
        local okL, l = pcall(State.Combat.myLoadout)
        if okL and type(l) == "table" then loadout = l end
    end

    for slot = 1, numSlots do
        local item = loadout[slot]
        if not item or item.weaponNetId == nil then
            if not emptySlot then emptySlot = slot end
        elseif WeaponInfo and WeaponInfo.fromNetId then
            local okW, info, baseCfg = pcall(WeaponInfo.fromNetId, item.weaponNetId)
            if okW and info and baseCfg then
                if isCombatGunInfo(info, baseCfg) then
                    gunCount = gunCount + 1
                    local rar = (baseCfg.General and baseCfg.General.Rarity) or 1
                    if rar >= RARITY_LEGENDARY then hasLegendary = true end
                    if rar > bestGunRarity then bestGunRarity = rar end
                    if rar < weakestRarity then
                        weakestRarity = rar
                        weakestSlot = slot
                    end
                    local rng = (baseCfg.Projectile and baseCfg.Projectile.Range) or 220
                    if rng > maxGunRange then maxGunRange = rng end
                else
                    if not meleeSlot then meleeSlot = slot end
                end
            end
        end
    end

    return {
        numSlots = numSlots,
        gunCount = gunCount,
        emptySlot = emptySlot,
        meleeSlot = meleeSlot,
        weakestSlot = weakestSlot,
        weakestRarity = weakestRarity,
        bestGunRarity = bestGunRarity,
        maxGunRange = maxGunRange,
        hasLegendary = hasLegendary,
    }
end

local function getChestRarity(chest)
    local r = chest:GetAttribute("Rarity")
    if type(r) == "number" then return r end
    for _, d in ipairs(chest:GetDescendants()) do
        local n = string.lower(d.Name)
        if string.find(n, "legendary", 1, true) then return RARITY_LEGENDARY end
        if string.find(n, "epic", 1, true) then return RARITY_EPIC end
        if string.find(n, "rare", 1, true) then return 3 end
        if string.find(n, "uncommon", 1, true) then return 2 end
    end
    return 1
end

local function getChestPosition(chest)
    local ok, pv = pcall(function() return chest:GetPivot() end)
    if ok and typeof(pv) == "CFrame" then return pv.Position end
    local pp = chest:FindFirstChild("Placement") or chest:FindFirstChild("RootPart") or chest:FindFirstChildWhichIsA("BasePart", true)
    return pp and pp.Position or nil
end

local function findBestChest(myPos, wantHighOnly)
    local now = os.clock()
    local best, bestScore, bestPos, bestRar = nil, math.huge, nil, 0
    local seen = {}

    local function consider(chest)
        if not chest or seen[chest] or not chest:IsA("Model") or not chest:IsDescendantOf(workspace) then return end
        seen[chest] = true
        if not CollectionService:HasTag(chest, TAG_CHEST) then return end
        local openedAt = autoState.openedChests[chest]
        if openedAt and now - openedAt < 4 then return end
        local pos = getChestPosition(chest)
        if not pos or isInLobbyArea(pos) then return end
        local rar = getChestRarity(chest)
        if wantHighOnly and rar < RARITY_EPIC then return end

        local dist = (pos - myPos).Magnitude
        local tierBias
        if rar >= RARITY_LEGENDARY then
            tierBias = 0
        elseif rar == RARITY_EPIC then
            tierBias = 160
        else
            tierBias = 50000 - (rar * 2000)
        end
        local score = tierBias + dist
        if score < bestScore then
            bestScore = score
            best = chest
            bestPos = pos
            bestRar = rar
        end
    end

    local okT, tagged = pcall(function() return CollectionService:GetTagged(TAG_CHEST) end)
    if okT and type(tagged) == "table" then
        for _, c in ipairs(tagged) do consider(c) end
    end
    local brFolder = workspace:FindFirstChild("BR_Chests")
    if brFolder then
        for _, c in ipairs(brFolder:GetChildren()) do consider(c) end
    end

    return best, bestPos, bestRar
end

local function findBestDroppedGun(myPos, loadEval, maxSearchDist)
    if not State or not State.Loadout or not State.Loadout.droppedItems or not WeaponInfo or not WeaponInfo.fromNetId then
        return nil
    end
    local okD, dropped = pcall(State.Loadout.droppedItems)
    if not okD or type(dropped) ~= "table" then return nil end

    local now = os.clock()
    local bestId, bestItem, bestRarity, bestSlot, bestScore, bestName = nil, nil, 0, nil, math.huge, ""

    for idKey, item in pairs(dropped) do
        local numId = tonumber(idKey)
        if numId and type(item) == "table" and item.weaponNetId and typeof(item.droppedAt) == "Vector3" then
            local cd = autoState.pickupCooldown[numId]
            if (not cd or now > cd) and not isInLobbyArea(item.droppedAt) then
                local dist = (item.droppedAt - myPos).Magnitude
                if not maxSearchDist or dist <= maxSearchDist then
                    local okW, info, baseCfg = pcall(WeaponInfo.fromNetId, item.weaponNetId)
                    if okW and isCombatGunInfo(info, baseCfg) then
                        local rar = (baseCfg.General and baseCfg.General.Rarity) or 1
                        local targetSlot = nil
                        if loadEval.emptySlot then
                            targetSlot = loadEval.emptySlot
                        elseif loadEval.meleeSlot then
                            targetSlot = loadEval.meleeSlot
                        elseif loadEval.weakestSlot and rar > loadEval.weakestRarity then
                            if not (rar >= RARITY_LEGENDARY and loadEval.hasLegendary and loadEval.weakestRarity < RARITY_LEGENDARY) then
                                targetSlot = loadEval.weakestSlot
                            end
                        end

                        if targetSlot then
                            -- Strongly prefer higher rarity guns near us
                            local score = dist - (rar * 95)
                            if score < bestScore then
                                bestScore = score
                                bestId = numId
                                bestItem = item
                                bestRarity = rar
                                bestSlot = targetSlot
                                bestName = (baseCfg.General and baseCfg.General.DisplayName) or info.Id or "Gun"
                            end
                        end
                    end
                end
            end
        end
    end

    if bestId then
        return bestId, bestItem, bestRarity, bestSlot, bestName
    end
    return nil
end

local function selectAutoHuntEnemy(myPos)
    local enemies = collectEnemies(false)
    local best, bestScore = nil, math.huge
    for _, e in ipairs(enemies) do
        local totalHp = e.hp + e.shields
        local dist = (e.torso.Position - myPos).Magnitude
        local score = totalHp + (e.knocked and 75 or 0) + (dist * 0.015)
        if score < bestScore then
            bestScore = score
            best = e
        end
    end
    return best
end

local function computeSkyHoverPosition(enemy, wCfg, myPos)
    local ePos = enemy.torso.Position
    local gunRange = (wCfg and wCfg.Projectile and wCfg.Projectile.Range) or 200
    local projLife = (Simulation and Simulation.ProjectileLifetime) or 2.5
    local maxFlightDist = (wCfg and wCfg.Projectile and wCfg.Projectile.Velocity and wCfg.Projectile.Velocity > 0)
        and (wCfg.Projectile.Velocity * projLife * 0.68)
        or 9999
    -- Keep distance around 65-75% of effective gun range, shallow elevation so shots hit LowerTorso cleanly (0% Headshot)
    local effRange = math.clamp(math.min(gunRange * 0.72, cfg.killRange * 0.88, maxFlightDist), 36, 260)

    local desiredHeight = math.clamp(math.min(cfg.autoFlyHeight, effRange * 0.36), 14, 52)
    local horiz = math.sqrt(math.max(0, effRange * effRange - desiredHeight * desiredHeight))

    local rayP = RaycastParams.new()
    rayP.FilterType = Enum.RaycastFilterType.Exclude
    rayP.CollisionGroup = "Projectiles"
    rayP.RespectCanCollide = true
    rayP.FilterDescendantsInstances = buildIgnoreList()

    local scales = {
        { h = horiz, y = desiredHeight },
        { h = horiz * 0.72, y = desiredHeight * 0.85 },
        { h = math.max(effRange * 0.45, 28), y = 14 },
        { h = 24, y = 6 },
    }
    local baseAngle = autoState.orbitSeed + os.clock() * 0.25

    for _, sc in ipairs(scales) do
        for step = 0, 7 do
            local ang = baseAngle + (step * 0.785398163)
            local cand = Vector3.new(
                ePos.X + math.cos(ang) * sc.h,
                ePos.Y + sc.y,
                ePos.Z + math.sin(ang) * sc.h
            )
            cand = clampToSafeZone(cand, 18)
            local dirToEnemy = ePos - cand
            local distToEnemy = dirToEnemy.Magnitude
            if distToEnemy <= gunRange * 0.90 and distToEnemy <= cfg.killRange * 0.94 then
                local shootFrom = cand + Vector3.new(0, 1.4, 0)
                local losHit = workspace:Raycast(shootFrom, ePos - shootFrom, rayP)
                if (not losHit or (isPartOfModel(losHit.Instance, enemy.model) and not isPartHeadOrAccessory(losHit.Instance, enemy.model)))
                    and isArrivalSafeFromHead(ePos, (ePos - shootFrom).Unit, enemy) then
                    return cand
                end
            end
        end
    end

    local fallbackY = ePos.Y + math.min(desiredHeight, 28)
    return clampToSafeZone(Vector3.new(ePos.X + math.max(horiz * 0.6, 35), fallbackY, ePos.Z), 18)
end

local function stepAutoClear(dt)
    if not cfg.autoClear then
        if autoState.isFlying then
            restoreCollision()
        end
        autoState.flightTarget = nil
        statusInfo.autoMode = "Idle"
        return
    end

    local ch = LocalPlayer.Character
    local hrp = ch and (ch:FindFirstChild("HumanoidRootPart") or ch.PrimaryPart)
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if not ch or not hrp or not hum or hum.Health <= 0 then
        statusInfo.autoMode = "Wait Respawn"
        return
    end

    -- Check Lobby
    if Teams and Teams.of and Teams.isLobbyTeam then
        local myTeam = Teams.of(LocalPlayer)
        if myTeam and Teams.isLobbyTeam(myTeam) then
            autoState.chestsOpenedCount = 0
            autoState.lootPhaseDone = false
            autoState.holdChest = nil
            statusInfo.autoMode = "Lobby Wait"
            if autoState.isFlying then restoreCollision() end
            return
        end
    end

    local myPos = hrp.Position
    if isInLobbyArea(myPos) then
        statusInfo.autoMode = "Lobby/Staging"
        if autoState.isFlying then restoreCollision() end
        return
    end

    -- Phase 0: Drop from Blimp / Land from Skydive so weapons unlock
    if State and State.Combat and State.Combat.hasDropped then
        local okDr, droppedFlag = pcall(State.Combat.hasDropped)
        if okDr and not droppedFlag then
            statusInfo.autoMode = "Blimp Drop..."
            local dropStart = -1
            if State.BattleRoyale and State.BattleRoyale.droppingStartTime then
                local okDs, ds = pcall(State.BattleRoyale.droppingStartTime)
                if okDs and type(ds) == "number" then dropStart = ds end
            end
            if dropStart > 0 and getMatchNow() >= dropStart and os.clock() - autoState.lastDropSend > 0.7 then
                autoState.lastDropSend = os.clock()
                local lookCf = CFrame.new(myPos, myPos + Vector3.new(0, -1, -0.5))
                pcall(function() Net.packets.drop.send(lookCf) end)
            end
            return
        end
    end

    local hasLandedFlag = true
    if State and State.Combat and State.Combat.hasLanded then
        local okL, landed = pcall(State.Combat.hasLanded)
        if okL then hasLandedFlag = landed end
    end

    if not hasLandedFlag then
        if autoState.isFlying then
            restoreCollision()
        end
        statusInfo.autoMode = "Skydiving..."
        autoState.flightTarget = nil
        return
    else
        -- On map: keep AimKill ON so once armed we clear fast
        if not cfg.aimKill then
            cfg.aimKill = true
            if env.__BR_SYNC_TOGGLES and env.__BR_SYNC_TOGGLES.aimKill then
                pcall(env.__BR_SYNC_TOGGLES.aimKill)
            end
        end

        local loadEval = evaluateMyLoadout()
        local now = os.clock()

        -- Check if still in initial loot window (post-chest spawn pause or lacking good guns)
        local dropId, dropItem, dropRar, dropSlot, dropName = findBestDroppedGun(
            myPos,
            loadEval,
            (loadEval.gunCount == 0 or not autoState.lootPhaseDone) and 900 or 45
        )

        local chestTarget, chestPos, chestRar = nil, nil, 0
        if loadEval.gunCount == 0 or (not autoState.lootPhaseDone and autoState.chestsOpenedCount < cfg.autoChestGoal and loadEval.bestGunRarity < RARITY_EPIC) then
            -- First search Epic/Legendary chests across map; if none and 0 guns, take any chest
            chestTarget, chestPos, chestRar = findBestChest(myPos, loadEval.gunCount > 0)
            if not chestTarget and loadEval.gunCount == 0 then
                chestTarget, chestPos, chestRar = findBestChest(myPos, false)
            end
        end

        if dropId and dropItem and ((now < autoState.lootWaitUntil) or loadEval.gunCount == 0 or dropRar >= RARITY_EPIC or (dropItem.droppedAt - myPos).Magnitude <= 55) then
            -- Phase 1A: Grab dropped gun
            local pPos = dropItem.droppedAt
            statusInfo.autoMode = "Loot: " .. tostring(dropName)
            autoState.flightTarget = pPos + Vector3.new(0, 3.2, 0)
            autoState.flightLook = pPos
            if (pPos - myPos).Magnitude <= 12 then
                autoState.pickupCooldown[dropId] = now + 1.5
                pcall(function()
                    Net.packets.e38ABKk4S1dQL0nZ.send({
                        id = dropId,
                        slot = dropSlot
                    })
                end)
            end
        elseif now < autoState.lootWaitUntil then
            -- Brief wait right after opening a chest so dropped guns appear
            statusInfo.autoMode = "Loot: Cho do..."
            autoState.flightTarget = myPos
        elseif chestTarget and chestPos then
            -- Phase 1B: Go open priority chest (Purple/Epic & Gold/Legendary first)
            local rarName = (chestRar >= RARITY_LEGENDARY and "Vang") or (chestRar == RARITY_EPIC and "Tim" or "Thuong")
            statusInfo.autoMode = "Mo ruong " .. rarName
            autoState.flightTarget = chestPos + Vector3.new(0, 3.8, 0)
            autoState.flightLook = chestPos

            if (chestPos - myPos).Magnitude <= 14 then
                if autoState.holdChest ~= chestTarget then
                    autoState.holdChest = chestTarget
                    autoState.holdChestSince = now
                elseif now - autoState.holdChestSince >= 0.42 then
                    autoState.openedChests[chestTarget] = now
                    autoState.chestsOpenedCount = autoState.chestsOpenedCount + 1
                    autoState.holdChest = nil
                    autoState.lootWaitUntil = now + 0.65
                    pcall(function() CollectionService:RemoveTag(chestTarget, TAG_CHEST) end)
                    pcall(function() Net.packets.K3roVbYgVmeW51QA.send(chestTarget) end)
                end
            else
                autoState.holdChest = nil
            end
        else
            -- Phase 2: Done gearing -> Fly up to Sky Hunt & Clear Map!
            if loadEval.gunCount >= 1 then
                autoState.lootPhaseDone = true
            end
            tryAutoEquipBestGun()
            local w = getEquippedWeaponObj()
            local wCfg = w and w.Config

            local enemy = selectAutoHuntEnemy(myPos)
            if enemy then
                local hoverPos = computeSkyHoverPosition(enemy, wCfg, myPos)
                local eDist = math.floor((enemy.torso.Position - myPos).Magnitude + 0.5)
                statusInfo.autoMode = string.format("SkyKill: %s [%dHP/%dm]", enemy.name, math.ceil(enemy.hp + enemy.shields), eDist)
                autoState.flightTarget = hoverPos
                autoState.flightLook = enemy.torso.Position
            else
                -- No enemies spotted yet: cruise high above Safe Zone center scanning map
                local zCenter, zRadius = getSafeZoneInfo()
                local patrolX = zCenter and zCenter.X or myPos.X
                local patrolZ = zCenter and zCenter.Z or myPos.Z
                if zRadius and zRadius > 60 then
                    local a = os.clock() * 0.45
                    local r = math.min(zRadius * 0.45, 220)
                    patrolX = patrolX + math.cos(a) * r
                    patrolZ = patrolZ + math.sin(a) * r
                end
                local cruiseY = getGroundY(patrolX, patrolZ, myPos.Y) + cfg.autoFlyHeight
                statusInfo.autoMode = "Sky Scan Map..."
                autoState.flightTarget = Vector3.new(patrolX, cruiseY, patrolZ)
                autoState.flightLook = nil
            end
        end
    end

    -- Apply real physics LinearVelocity flight with wall avoidance (no CFrame warp, no noclip)
    local dest = autoState.flightTarget
    if dest then
        autoState.isFlying = true
        local minY = (MapConfig and MapConfig.VoidKillY and (MapConfig.VoidKillY + 45)) or -240
        if dest.Y < minY then
            dest = Vector3.new(dest.X, minY, dest.Z)
        end

        local flyDest = dest
        local horizDist = Vector3.new(dest.X - myPos.X, 0, dest.Z - myPos.Z).Magnitude
        if myPos.Y < dest.Y - 12 and horizDist > 45 then
            -- Climb above buildings/trees before cruising across the map
            flyDest = Vector3.new(myPos.X + (dest.X - myPos.X) * 0.35, dest.Y + 8, myPos.Z + (dest.Z - myPos.Z) * 0.35)
        end

        local lv = ensureFlightMover(hrp)
        if lv then
            lv.VectorVelocity = computeObstacleFreeVelocity(myPos, flyDest, ch, math.clamp(cfg.autoFlySpeed, 40, 130))
        end

        -- Gently align character yaw and camera toward hunted enemy so AimIK & muzzle rays face naturally forward
        if autoState.flightLook then
            local lookVec = autoState.flightLook - myPos
            local lookXZ = Vector3.new(lookVec.X, 0, lookVec.Z)
            if lookXZ.Magnitude > 0.1 then
                local targetYawCf = CFrame.new(myPos, myPos + lookXZ.Unit)
                hrp.CFrame = hrp.CFrame:Lerp(targetYawCf, 0.35)
            end
            local cam = workspace.CurrentCamera
            if cam and autoState.lootPhaseDone then
                local desiredCam = CFrame.lookAt(cam.CFrame.Position, autoState.flightLook)
                cam.CFrame = cam.CFrame:Lerp(desiredCam, 0.28)
            end
        end
    end
end

local lastAimKillTick = 0
local killFiring = false
local lastAimKillTargetModel = nil
local targetSwitchHoldUntil = 0

local function stepAimKill()
    if not cfg.aimKill or killFiring or not isMatchActiveForMe() then
        return
    end
    if State and State.Core then
        local okMenu, menuOpen = pcall(State.Core.isMenuOpen)
        if okMenu and menuOpen then return end
    end

    local w = getEquippedWeaponObj()
    if not w or not w.Config then
        tryAutoEquipBestGun()
        return
    end
    statusInfo.weapon = (w.WeaponInfo and w.WeaponInfo.Id) or "-"

    local okEq, isEq = pcall(w.IsEquipped)
    if not okEq or not isEq then
        tryAutoEquipBestGun()
        return
    end

    local wCfg = w.Config
    -- Skip special grapple tool in auto-kill
    if w.WeaponInfo and w.WeaponInfo.Id == "Leviathan Hook" then
        tryAutoEquipBestGun()
        return
    end

    -- Auto reload if empty
    if wCfg.Ammo and not wCfg.Ammo.Infinite then
        local okRel, reloading = pcall(State.Combat.isReloading)
        if okRel and reloading then return end
        if w.Ammo and w.Ammo <= 0 then
            if cfg.autoReload then
                pcall(function() w:Reload() end)
            end
            return
        end
    end

    if State and State.Combat and State.Combat.isDisarmed then
        local okDis, dis = pcall(State.Combat.isDisarmed)
        if okDis and dis then return end
    end

    local myPos = (Me and Me.getPosition and Me.getPosition()) or (LocalPlayer.Character and LocalPlayer.Character.PrimaryPart and LocalPlayer.Character.PrimaryPart.Position)
    if not myPos then return end

    local origin = myPos + Vector3.new(0, 1.5, 0)
    local _, maxRange, pen = getWeaponOriginAndStats(Ray.new(origin, Vector3.new(0, 0, -1)))
    if not wCfg.Projectile and not wCfg.Spray and wCfg.Melee then
        tryAutoEquipBestGun()
        maxRange = (wCfg.Melee.AttackRadius and wCfg.Melee.AttackRadius * 1.6)
            or (wCfg.Melee.AttackCone and wCfg.Melee.AttackCone.Height * 1.2)
            or 12
    end

    local tgt, useOrig, dir = selectAimKillTarget(origin, maxRange, pen, wCfg)
    if not tgt or not dir then
        statusInfo.targetName = "None"
        statusInfo.targetDist = 0
        return
    end

    local now = os.clock()
    -- Human-like target switch pause (~0.42s) to prevent instant 360 multi-kill ban flags
    if lastAimKillTargetModel ~= nil and lastAimKillTargetModel ~= tgt.model then
        lastAimKillTargetModel = tgt.model
        targetSwitchHoldUntil = now + 0.42
        return
    end
    lastAimKillTargetModel = tgt.model
    if now < targetSwitchHoldUntil then
        return
    end

    statusInfo.targetName = tgt.name
    statusInfo.targetDist = math.floor((tgt.torso.Position - myPos).Magnitude + 0.5)

    local interval = (wCfg.General and wCfg.General.AttackInterval) or 0.15
    if CombatConfig and CombatConfig.WeaponEquipDelay and w.EquippedAt then
        if now - w.EquippedAt < CombatConfig.WeaponEquipDelay then
            return
        end
    end
    -- Match natural human fire cadence (~1.4x interval with light jitter)
    local safeInterval = math.max(interval * 1.4, 0.16) + (math.random(0, 4) * 0.01)
    if now - lastAimKillTick < safeInterval then
        return
    end

    lastAimKillTick = now
    activeLockedTarget = tgt
    activeOverrideOrigin = useOrig
    activeOverrideDir = dir
    overrideExpiresAt = now + math.max(safeInterval + 0.1, 0.22)

    killFiring = true
    task.spawn(function()
        pcall(function()
            if wCfg.Charged then
                w:Attack(wCfg.Charged.MaxTime)
            else
                w:Attack()
            end
            statusInfo.shotsFired = statusInfo.shotsFired + 1
            statusInfo.lastShotAt = os.clock()
        end)
        killFiring = false
    end)
end

-- =========================================================================
-- LAYER 7: DRAWING ESP (HEALTH BAR, LINE/TRACER, 2D BOX) + FOV CIRCLE
-- =========================================================================

local hasDrawing = type(Drawing) == "table" and type(Drawing.new) == "function"
local espPool = {}
local fovCircle = nil

local function makeDraw(kind, props)
    if not hasDrawing then return nil end
    local ok, obj = pcall(Drawing.new, kind)
    if not ok or not obj then return nil end
    for k, v in pairs(props) do
        pcall(function() obj[k] = v end)
    end
    return obj
end

if hasDrawing then
    fovCircle = makeDraw("Circle", {
        Visible = false,
        Radius = cfg.fovRadius,
        Thickness = 1.3,
        NumSides = 48,
        Filled = false,
        Transparency = 0.65,
        Color = Color3.fromRGB(90, 215, 255),
    })
end

local function createEspEntry()
    return {
        boxOutline = makeDraw("Square", { Visible = false, Filled = false, Thickness = 2.6, Color = Color3.fromRGB(0, 0, 0), Transparency = 0.7 }),
        box = makeDraw("Square", { Visible = false, Filled = false, Thickness = 1.3, Color = Color3.fromRGB(255, 85, 85), Transparency = 1 }),
        line = makeDraw("Line", { Visible = false, Thickness = 1.2, Color = Color3.fromRGB(255, 85, 85), Transparency = 0.85 }),
        hpBg = makeDraw("Line", { Visible = false, Thickness = 4, Color = Color3.fromRGB(15, 15, 18), Transparency = 0.85 }),
        hpFill = makeDraw("Line", { Visible = false, Thickness = 2.2, Color = Color3.fromRGB(70, 240, 120), Transparency = 1 }),
        label = makeDraw("Text", { Visible = false, Size = 13, Center = true, Outline = true, Font = 2, Color = Color3.fromRGB(240, 245, 255), Transparency = 1 }),
    }
end

local function hideEspEntry(entry)
    if not entry then return end
    for _, d in pairs(entry) do
        if d then
            pcall(function() d.Visible = false end)
        end
    end
end

local function destroyEspEntry(entry)
    if not entry then return end
    for _, d in pairs(entry) do
        if d then
            pcall(function() d.Visible = false; d:Remove() end)
        end
    end
end

local function healthColor(ratio)
    if ratio > 0.6 then
        return Color3.fromRGB(70, 240, 120)
    elseif ratio > 0.3 then
        return Color3.fromRGB(250, 200, 60)
    end
    return Color3.fromRGB(255, 75, 75)
end

local function updateVisuals()
    local cam = workspace.CurrentCamera
    if not cam then
        for _, entry in pairs(espPool) do
            hideEspEntry(entry)
        end
        if fovCircle then pcall(function() fovCircle.Visible = false end) end
        return
    end

    local vp = cam.ViewportSize
    local center = getScreenCenter()

    if fovCircle then
        pcall(function()
            fovCircle.Visible = cfg.drawFov and cfg.aimSlide and not isUnloaded
            fovCircle.Position = center
            fovCircle.Radius = cfg.fovRadius
            fovCircle.Color = (activeLockedTarget and os.clock() < overrideExpiresAt)
                and Color3.fromRGB(255, 95, 95)
                or Color3.fromRGB(90, 215, 255)
        end)
    end

    local anyEsp = cfg.espBox or cfg.espLine or cfg.espHealth
    if not anyEsp then
        for _, entry in pairs(espPool) do
            hideEspEntry(entry)
        end
        return
    end

    local enemies = collectEnemies(true)
    statusInfo.enemyCount = #enemies
    local activeKeys = {}
    local camPos = cam.CFrame.Position
    local myPos = (Me and Me.getPosition and Me.getPosition()) or camPos
    local lineOrigin = Vector2.new(vp.X * 0.5, vp.Y - 4)

    for _, e in ipairs(enemies) do
        local dist = (e.hrp.Position - myPos).Magnitude
        if dist <= cfg.espMaxDist then
            local hrpPos = e.hrp.Position
            local top3D = hrpPos + Vector3.new(0, 2.75, 0)
            local bot3D = hrpPos - Vector3.new(0, 3.15, 0)
            local top2D, onTop = cam:WorldToViewportPoint(top3D)
            local bot2D, onBot = cam:WorldToViewportPoint(bot3D)
            local mid2D, onMid = cam:WorldToViewportPoint(hrpPos)

            if (onTop or onBot or onMid) and mid2D.Z > 0.5 then
                local key = e.model
                activeKeys[key] = true
                local entry = espPool[key]
                if not entry then
                    entry = createEspEntry()
                    espPool[key] = entry
                end

                local h = math.clamp(math.abs(bot2D.Y - top2D.Y), 12, 700)
                local w = h * 0.58
                local topY = math.min(top2D.Y, bot2D.Y)
                local x = mid2D.X - w * 0.5

                local col = e.knocked and Color3.fromRGB(255, 165, 55)
                    or (e.isBot and Color3.fromRGB(255, 195, 75) or Color3.fromRGB(255, 75, 85))
                if activeLockedTarget and activeLockedTarget.model == e.model and os.clock() < overrideExpiresAt then
                    col = Color3.fromRGB(110, 255, 140)
                end

                -- ESP Box
                if entry.box and entry.boxOutline then
                    pcall(function()
                        local showBox = cfg.espBox
                        entry.box.Visible = showBox
                        entry.boxOutline.Visible = showBox
                        if showBox then
                            entry.box.Position = Vector2.new(x, topY)
                            entry.box.Size = Vector2.new(w, h)
                            entry.box.Color = col
                            entry.boxOutline.Position = Vector2.new(x, topY)
                            entry.boxOutline.Size = Vector2.new(w, h)
                        end
                    end)
                end

                -- ESP Line
                if entry.line then
                    pcall(function()
                        entry.line.Visible = cfg.espLine
                        if cfg.espLine then
                            entry.line.From = lineOrigin
                            entry.line.To = Vector2.new(mid2D.X, topY + h)
                            entry.line.Color = col
                        end
                    end)
                end

                -- ESP Health Bar (HP + Shields)
                local totalHp = e.hp + e.shields
                local totalMax = e.maxHp + (e.shields > 0 and 100 or 0)
                local ratio = math.clamp(e.hp / math.max(e.maxHp, 1), 0, 1)
                if entry.hpBg and entry.hpFill then
                    pcall(function()
                        local showHp = cfg.espHealth
                        entry.hpBg.Visible = showHp
                        entry.hpFill.Visible = showHp
                        if showHp then
                            local barX = x - 5
                            local botY = topY + h
                            entry.hpBg.From = Vector2.new(barX, topY)
                            entry.hpBg.To = Vector2.new(barX, botY)
                            entry.hpFill.From = Vector2.new(barX, botY - h * ratio)
                            entry.hpFill.To = Vector2.new(barX, botY)
                            entry.hpFill.Color = healthColor(ratio)
                        end
                    end)
                end

                -- Info label (Name + HP/Shield + Distance)
                if entry.label then
                    pcall(function()
                        local showLbl = cfg.espInfo and (cfg.espBox or cfg.espHealth or cfg.espLine)
                        entry.label.Visible = showLbl
                        if showLbl then
                            local tag = e.isBot and "[BOT] " or ""
                            local hpText = cfg.espHealth
                                and (e.shields > 0 and string.format(" | %d+%dHP", math.ceil(e.hp), math.ceil(e.shields))
                                    or string.format(" | %dHP", math.ceil(e.hp)))
                                or ""
                            local knockText = e.knocked and " [KNOCK]" or ""
                            entry.label.Text = string.format("%s%s%s [%dm]%s", tag, e.name, hpText, math.floor(dist + 0.5), knockText)
                            entry.label.Position = Vector2.new(mid2D.X, topY - 15)
                            entry.label.Color = col
                        end
                    end)
                end
            end
        end
    end

    for k, entry in pairs(espPool) do
        if not activeKeys[k] then
            if typeof(k) ~= "Instance" or not k:IsDescendantOf(workspace) then
                destroyEspEntry(entry)
                espPool[k] = nil
            else
                hideEspEntry(entry)
            end
        end
    end
end

-- =========================================================================
-- LAYER 8: CLEAN MOBILE FLOATING UI
-- =========================================================================

local uiParent = (gethui and gethui()) or CoreGui or LocalPlayer:WaitForChild("PlayerGui")
local guiName = "SysPanel_" .. tostring(math.random(10000, 99999))
local screenGui = Instance.new("ScreenGui")
screenGui.Name = guiName
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
pcall(function() screenGui.Parent = uiParent end)
if not screenGui.Parent then
    screenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

local main = Instance.new("Frame")
main.Name = "Main"
main.Size = UDim2.new(0, 250, 0, 390)
main.Position = UDim2.new(0, 14, 0, 86)
main.BackgroundColor3 = Color3.fromRGB(16, 18, 24)
main.BackgroundTransparency = 0.08
main.BorderSizePixel = 0
main.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = main

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(55, 165, 255)
stroke.Thickness = 1.2
stroke.Transparency = 0.35
stroke.Parent = main

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 30)
topBar.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
topBar.BorderSizePixel = 0
topBar.Parent = main

local topCorner = Instance.new("UICorner")
topCorner.CornerRadius = UDim.new(0, 8)
topCorner.Parent = topBar

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -64, 1, 0)
titleLbl.Position = UDim2.new(0, 10, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 12
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.TextColor3 = Color3.fromRGB(130, 215, 255)
titleLbl.Text = "BR Tactical [AC-Safe]"
titleLbl.Parent = topBar

local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.new(0, 26, 0, 22)
minBtn.Position = UDim2.new(1, -56, 0, 4)
minBtn.BackgroundColor3 = Color3.fromRGB(45, 50, 65)
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 13
minBtn.TextColor3 = Color3.fromRGB(220, 230, 245)
minBtn.Text = "-"
minBtn.BorderSizePixel = 0
minBtn.Parent = topBar
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 5)

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 26, 0, 22)
closeBtn.Position = UDim2.new(1, -28, 0, 4)
closeBtn.BackgroundColor3 = Color3.fromRGB(185, 55, 65)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 12
closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
closeBtn.Text = "X"
closeBtn.BorderSizePixel = 0
closeBtn.Parent = topBar
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 5)

local body = Instance.new("ScrollingFrame")
body.Size = UDim2.new(1, -12, 1, -38)
body.Position = UDim2.new(0, 6, 0, 34)
body.BackgroundTransparency = 1
body.BorderSizePixel = 0
body.ScrollBarThickness = 3
body.CanvasSize = UDim2.new(0, 0, 0, 0)
body.AutomaticCanvasSize = Enum.AutomaticSize.Y
body.Parent = main

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 5)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = body

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, -4, 0, 34)
statusLbl.BackgroundColor3 = Color3.fromRGB(22, 26, 34)
statusLbl.Font = Enum.Font.Code
statusLbl.TextSize = 11
statusLbl.TextWrapped = true
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.TextColor3 = Color3.fromRGB(170, 235, 195)
statusLbl.Text = "AC Shield: Active (PureLua)\nAim: Torso | Ready"
statusLbl.BorderSizePixel = 0
statusLbl.LayoutOrder = 1
statusLbl.Parent = body
Instance.new("UICorner", statusLbl).CornerRadius = UDim.new(0, 6)

local uiOrder = 2
local function addSection(txt)
    uiOrder = uiOrder + 1
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, -4, 0, 18)
    l.BackgroundTransparency = 1
    l.Font = Enum.Font.GothamBold
    l.TextSize = 11
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.TextColor3 = Color3.fromRGB(115, 185, 255)
    l.Text = txt
    l.LayoutOrder = uiOrder
    l.Parent = body
end

local toggleSyncFns = {}

local function addToggle(label, key, onChange)
    uiOrder = uiOrder + 1
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -4, 0, 28)
    btn.BorderSizePixel = 0
    btn.Font = Enum.Font.GothamMedium
    btn.TextSize = 12
    btn.TextXAlignment = Enum.TextXAlignment.Left
    btn.LayoutOrder = uiOrder
    btn.Parent = body
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 8)
    pad.Parent = btn

    local function sync()
        local on = cfg[key] == true
        btn.BackgroundColor3 = on and Color3.fromRGB(30, 110, 75) or Color3.fromRGB(34, 38, 48)
        btn.TextColor3 = on and Color3.fromRGB(235, 255, 245) or Color3.fromRGB(185, 195, 210)
        btn.Text = (on and "[ON]  " or "[OFF] ") .. label
    end
    sync()
    toggleSyncFns[key] = sync

    trackConn(btn.MouseButton1Click:Connect(function()
        cfg[key] = not cfg[key]
        sync()
        if onChange then pcall(onChange, cfg[key]) end
    end))
end
env.__BR_SYNC_TOGGLES = toggleSyncFns

local function addStepper(label, key, step, minV, maxV, suffix)
    uiOrder = uiOrder + 1
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -4, 0, 26)
    row.BackgroundColor3 = Color3.fromRGB(28, 32, 42)
    row.BorderSizePixel = 0
    row.LayoutOrder = uiOrder
    row.Parent = body
    Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -68, 1, 0)
    lbl.Position = UDim2.new(0, 8, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 11
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextColor3 = Color3.fromRGB(210, 220, 235)
    lbl.Parent = row

    local subBtn = Instance.new("TextButton")
    subBtn.Size = UDim2.new(0, 26, 0, 20)
    subBtn.Position = UDim2.new(1, -58, 0, 3)
    subBtn.BackgroundColor3 = Color3.fromRGB(48, 54, 70)
    subBtn.Text = "-"
    subBtn.Font = Enum.Font.GothamBold
    subBtn.TextSize = 13
    subBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    subBtn.BorderSizePixel = 0
    subBtn.Parent = row
    Instance.new("UICorner", subBtn).CornerRadius = UDim.new(0, 4)

    local addBtn = Instance.new("TextButton")
    addBtn.Size = UDim2.new(0, 26, 0, 20)
    addBtn.Position = UDim2.new(1, -29, 0, 3)
    addBtn.BackgroundColor3 = Color3.fromRGB(48, 54, 70)
    addBtn.Text = "+"
    addBtn.Font = Enum.Font.GothamBold
    addBtn.TextSize = 13
    addBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    addBtn.BorderSizePixel = 0
    addBtn.Parent = row
    Instance.new("UICorner", addBtn).CornerRadius = UDim.new(0, 4)

    local function sync()
        lbl.Text = label .. ": " .. tostring(cfg[key]) .. (suffix or "")
    end
    sync()

    trackConn(subBtn.MouseButton1Click:Connect(function()
        cfg[key] = math.max(minV, cfg[key] - step)
        sync()
    end))
    trackConn(addBtn.MouseButton1Click:Connect(function()
        cfg[key] = math.min(maxV, cfg[key] + step)
        sync()
    end))
end

addSection("  AUTO FARM / CLEAR MAP")
addToggle("Auto Clear Map (Full)", "autoClear", function(on)
    if on then
        autoState.lootPhaseDone = false
        autoState.chestsOpenedCount = 0
        autoState.holdChest = nil
        cfg.aimKill = true
        if toggleSyncFns.aimKill then pcall(toggleSyncFns.aimKill) end
    else
        restoreCollision()
        autoState.flightTarget = nil
        statusInfo.autoMode = "Idle"
    end
end)
addToggle("Uu tien It Mau (Low HP)", "prioritizeLowHp")
addToggle("Cam Ban Vao Dau (0% HS)", "neverHeadshot")
addStepper("Auto Fly Speed", "autoFlySpeed", 15, 40, 130, "")
addStepper("Auto Sky Height", "autoFlyHeight", 6, 18, 65, "m")

addSection("  AIMBOT (Lock: LowerTorso)")
addToggle("Aim Slide (Dan Duoi)", "aimSlide")
addToggle("Aim Kill (Kill Aura)", "aimKill")
addToggle("Wall Check (AC Safe)", "wallCheck")
addToggle("Draw FOV Circle", "drawFov")
addStepper("Aim Slide FOV", "fovRadius", 25, 60, 400, "px")
addStepper("Aim Kill Range", "killRange", 30, 80, 320, "m")

addSection("  ESP VISUALS")
addToggle("ESP Mau (Health Bar)", "espHealth")
addToggle("ESP Line (Tracer)", "espLine")
addToggle("ESP Box (Khung)", "espBox")
addToggle("Show Bots", "espBots")
addToggle("Ignore Knocked", "ignoreKnocked")

-- Dragging (Touch + Mouse compatible)
local dragging = false
local dragStart, startPos
trackConn(topBar.InputBegan:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = inp.Position
        startPos = main.Position
    end
end))
trackConn(UserInputService.InputChanged:Connect(function(inp)
    if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
        local d = inp.Position - dragStart
        main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
end))
trackConn(UserInputService.InputEnded:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end))

local minimized = false
trackConn(minBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    body.Visible = not minimized
    main.Size = minimized and UDim2.new(0, 250, 0, 30) or UDim2.new(0, 250, 0, 390)
    minBtn.Text = minimized and "+" or "-"
end))

-- =========================================================================
-- LAYER 9: CLEANUP & MAIN LOOPS
-- =========================================================================

local function cleanupAll()
    if isUnloaded then return end
    isUnloaded = true
    restoreCollision()
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(conns)
    for _, restore in ipairs(hookRestores) do
        pcall(restore)
    end
    table.clear(hookRestores)
    for k, entry in pairs(espPool) do
        destroyEspEntry(entry)
        espPool[k] = nil
    end
    if fovCircle then
        pcall(function() fovCircle.Visible = false; fovCircle:Remove() end)
        fovCircle = nil
    end
    if screenGui then
        pcall(function() screenGui:Destroy() end)
        screenGui = nil
    end
    if env.__BR_SURVIVAL_CLEANUP == cleanupAll then
        env.__BR_SURVIVAL_CLEANUP = nil
    end
end

env.__BR_SURVIVAL_CLEANUP = cleanupAll
trackConn(closeBtn.MouseButton1Click:Connect(cleanupAll))

local lastUiRefresh = 0
trackConn(RunService.RenderStepped:Connect(function()
    if isUnloaded then return end
    pcall(updateVisuals)
    local now = os.clock()
    if now - lastUiRefresh >= 0.2 then
        lastUiRefresh = now
        pcall(function()
            local tgtText = statusInfo.targetName ~= "None"
                and (statusInfo.targetName .. " (" .. tostring(statusInfo.targetDist) .. "m)")
                or (activeLockedTarget and os.clock() < overrideExpiresAt and activeLockedTarget.name or "None")
            local line2 = cfg.autoClear
                and ("Auto: " .. tostring(statusInfo.autoMode))
                or string.format("Wpn: %s | Tgt: %s", tostring(statusInfo.weapon), tostring(tgtText))
            statusLbl.Text = string.format(
                "AC: PureLua+LogSafe | Enemies: %d\n%s",
                statusInfo.enemyCount,
                line2
            )
        end)
    end
end))

trackConn(RunService.Heartbeat:Connect(function(dt)
    if isUnloaded then return end
    pcall(stepAutoClear, dt)
    pcall(stepAimKill)
end))
