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
local ProjectileMod = safeReq(Shared:FindFirstChild("Weapons") and Shared.Weapons:FindFirstChild("Projectiles") and Shared.Weapons.Projectiles:FindFirstChild("Projectile"))
local ProjectileManager = safeReq(Shared:FindFirstChild("Weapons") and Shared.Weapons:FindFirstChild("Projectiles") and Shared.Weapons.Projectiles:FindFirstChild("ProjectileManager"))
local WeaponController = safeReq(Client:FindFirstChild("Combat") and Client.Combat:FindFirstChild("WeaponController"))
local State = safeReq(Client:FindFirstChild("State"))
local Me = safeReq(Client:FindFirstChild("Utils") and Client.Utils:FindFirstChild("Me"))
local BattleRoyaleConfig = safeReq(ReplicatedFirst:FindFirstChild("BattleRoyaleConfig"))

if not Net or not Net.packets then return end

-- Config
local cfg = {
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
    aimPart = "Torso",    -- Fixed to Torso per user request ("aim vao than")
    wallCheck = true,     -- Respect server LOS/Penetration (AC safe)
    smartPeek = true,     -- Micro peek offset (<= 3.2 studs) over low cover when LOS clear
    ignoreKnocked = false,
    ignoreSpawnProt = true,
    autoEquipGun = true,  -- Aim Kill auto-switches from Fists to a gun in loadout
    autoReload = true,
    -- Ranges & FOV
    fovRadius = 210,
    drawFov = true,
    killRange = 360,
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
    -- Strictly aim at torso ("aim vao than")
    return model:FindFirstChild("UpperTorso")
        or model:FindFirstChild("HumanoidRootPart")
        or model:FindFirstChild("Torso")
        or model:FindFirstChild("LowerTorso")
        or model.PrimaryPart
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
    return pos - idealStraight
end

local function computeBallisticAim(origin, targetEntry, weaponCfg)
    local targetPos = targetEntry.torso.Position
    local vel = targetEntry.hrp.AssemblyLinearVelocity
    if vel.Magnitude > cfg.maxPredictVel then
        vel = vel.Unit * cfg.maxPredictVel
    end
    -- Zero tiny vertical jitter while grounded
    if math.abs(vel.Y) < 2 then
        vel = Vector3.new(vel.X, 0, vel.Z)
    end

    local projCfg = weaponCfg and weaponCfg.Projectile
    if not projCfg or not projCfg.Velocity or projCfg.Velocity <= 0 then
        local d = targetPos - origin
        if d.Magnitude < 1e-4 then return Vector3.new(0, 0, -1), targetPos end
        return d.Unit, targetPos
    end

    local speed = projCfg.Velocity
    local aimPos = targetPos
    local dist = (aimPos - origin).Magnitude
    local flightTime = dist / speed

    -- 2-pass exact ballistic solver accounting for gravity, drag, lift, and target velocity
    for _ = 1, 2 do
        local predTarget = targetPos + vel * math.min(flightTime, 1.5)
        local directVec = predTarget - origin
        if directVec.Magnitude < 1e-4 then break end
        local dirTry = directVec.Unit
        local dropDelta = simulateTrajectoryDrop(origin, dirTry, speed, math.min(flightTime, 1.8))
        aimPos = predTarget - dropDelta
        local newVec = aimPos - origin
        if newVec.Magnitude > 1e-4 then
            flightTime = newVec.Magnitude / speed
        end
    end

    local finalVec = aimPos - origin
    if finalVec.Magnitude < 1e-4 then
        return Vector3.new(0, 0, -1), targetPos
    end
    return finalVec.Unit, aimPos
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
    if not cfg.wallCheck then
        return true
    end
    local targetPos = targetEntry.torso.Position
    local dir = targetPos - origin
    local dist = dir.Magnitude
    if dist < 2 then return true end

    losParams.FilterDescendantsInstances = buildIgnoreList()
    local pen = type(penetration) == "number" and penetration or 0
    local hit = workspace:Raycast(origin, dir, losParams)
    if not hit then
        return true
    end
    if isPartOfModel(hit.Instance, targetEntry.model) then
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
        if not hit or isPartOfModel(hit.Instance, targetEntry.model) then
            return true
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
        return best, bestOrigin, dir, aimPos
    end
    return nil, nil, nil, nil
end

local function selectAimKillTarget(origin, maxRange, pen, wCfg)
    local enemies = collectEnemies(false)
    local best, bestScore, bestOrigin = nil, math.huge, nil
    local rangeLimit = math.min(cfg.killRange, maxRange * 0.98)

    for _, e in ipairs(enemies) do
        local dist3D = (e.torso.Position - origin).Magnitude
        if dist3D <= rangeLimit then
            local useOrig, okHit = resolveBestOriginForTarget(origin, e, pen)
            if okHit then
                -- Prioritize closest active threat; finish knocked enemies if none standing closer
                local score = dist3D + (e.knocked and 85 or 0) + (e.hp * 0.15)
                if score < bestScore then
                    bestScore = score
                    best = e
                    bestOrigin = useOrig
                end
            end
        end
    end

    if best then
        local dir, aimPos = computeBallisticAim(bestOrigin, best, wCfg)
        return best, bestOrigin, dir, aimPos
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
                        local rOrig = useOrig
                        -- Keep original distance scaling so weapon range validation matches
                        local rDist = (r and r.Direction and r.Direction.Magnitude > 1) and r.Direction.Magnitude or ((tgt.torso.Position - rOrig).Magnitude)
                        local d = dir
                        if #rays > 1 and wCfg and wCfg.Projectile and wCfg.Projectile.Bullets then
                            -- Minimal deterministic micro-cone on multi-pellet shotgun while still dead on torso
                            local jx = ((i % 3) - 1) * 0.0025
                            local jy = ((math.floor(i / 3) % 3) - 1) * 0.0025
                            d = (dir + Vector3.new(jx, jy, 0)).Unit
                        end
                        rays[i] = Ray.new(rOrig, d * rDist)
                    end
                    if pkt.vfxOrigin and (useOrig - pkt.vfxOrigin).Magnitude <= 6 then
                        pkt.vfxOrigin = useOrig
                    end
                end
            end
            return orig(pkt, ...)
        end
    end)
end

-- 3) Sync outgoing AimIK lookVector with locked target during shots so server angle matches bullet
if Net.packets.TdivWwgbyQgD0Auy and type(Net.packets.TdivWwgbyQgD0Auy.send) == "function" then
    hookLuaField(Net.packets.TdivWwgbyQgD0Auy, "send", function(orig)
        return function(pkt, ...)
            if not isUnloaded and (cfg.aimSlide or cfg.aimKill) and type(pkt) == "table" and activeOverrideDir and os.clock() < overrideExpiresAt then
                pkt.lookVector = activeOverrideDir
                pkt.recoil = 0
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
}

local function tryAutoEquipBestGun()
    if not cfg.autoEquipGun or not State or not State.Combat then return end
    local okSlot, curSlot = pcall(State.Combat.equippedSlot)
    local okInfo, loadoutInfo = pcall(State.Combat.loadoutInfo)
    local okCfgs, loadoutCfgs = pcall(State.Combat.loadoutConfigs)
    if not okSlot or type(loadoutInfo) ~= "table" or type(loadoutCfgs) ~= "table" then return end

    local curCfg = curSlot and loadoutCfgs[curSlot]
    if curCfg and curCfg.Projectile and not (loadoutInfo[curSlot] and loadoutInfo[curSlot].Id == "Leviathan Hook") then
        return
    end

    for slot = 1, 4 do
        local info = loadoutInfo[slot]
        local c = loadoutCfgs[slot]
        if info and c and (c.Projectile or c.Spray) and info.Id ~= "Leviathan Hook" then
            pcall(State.Combat.equippedSlot, slot)
            return
        end
    end
end

local lastAimKillTick = 0
local killFiring = false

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
        -- Melee weapon: only swing when enemy is within melee reach (or switch to gun if available)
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

    statusInfo.targetName = tgt.name
    statusInfo.targetDist = math.floor((tgt.torso.Position - myPos).Magnitude + 0.5)

    local interval = (wCfg.General and wCfg.General.AttackInterval) or 0.15
    if CombatConfig and CombatConfig.WeaponEquipDelay and w.EquippedAt then
        if os.clock() - w.EquippedAt < CombatConfig.WeaponEquipDelay then
            return
        end
    end
    local safeInterval = math.max(interval * 1.03, 0.06)
    if os.clock() - lastAimKillTick < safeInterval then
        return
    end

    lastAimKillTick = os.clock()
    activeLockedTarget = tgt
    activeOverrideOrigin = useOrig
    activeOverrideDir = dir
    overrideExpiresAt = os.clock() + math.max(safeInterval + 0.08, 0.18)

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
main.Size = UDim2.new(0, 250, 0, 340)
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

    trackConn(btn.MouseButton1Click:Connect(function()
        cfg[key] = not cfg[key]
        sync()
        if onChange then pcall(onChange, cfg[key]) end
    end))
end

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

addSection("  AIMBOT (Lock: Than / Torso)")
addToggle("Aim Slide (Dan Duoi)", "aimSlide")
addToggle("Aim Kill (Kill Aura)", "aimKill")
addToggle("Wall Check (AC Safe)", "wallCheck")
addToggle("Smart Peek (Nup Goc)", "smartPeek")
addToggle("Draw FOV Circle", "drawFov")
addStepper("Aim Slide FOV", "fovRadius", 30, 60, 600, "px")
addStepper("Aim Kill Range", "killRange", 40, 80, 800, "m")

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
    main.Size = minimized and UDim2.new(0, 250, 0, 30) or UDim2.new(0, 250, 0, 340)
    minBtn.Text = minimized and "+" or "-"
end))

-- =========================================================================
-- LAYER 9: CLEANUP & MAIN LOOPS
-- =========================================================================

local function cleanupAll()
    if isUnloaded then return end
    isUnloaded = true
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
            statusLbl.Text = string.format(
                "AC: PureLua+LogSafe | Enemies: %d\nWpn: %s | Tgt: %s",
                statusInfo.enemyCount,
                tostring(statusInfo.weapon),
                tostring(tgtText)
            )
        end)
    end
end))

trackConn(RunService.Heartbeat:Connect(function()
    if isUnloaded then return end
    pcall(stepAimKill)
end))
