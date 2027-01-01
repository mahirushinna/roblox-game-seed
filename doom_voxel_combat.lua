-- [🎄DOOM] Trận chiến phép thuật Voxel (PlaceId: 126782143050830)
-- Auto Shield + Sky Orbit Combat + Lowest HP Hunt + Anti-Projectile Dodge + Unshielded Skill Spam

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")
local CollectionService = game:GetService("CollectionService")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then return end

local env = (getgenv and getgenv()) or _G
if type(env.__DOOM_VOXEL_CLEANUP) == "function" then
    pcall(env.__DOOM_VOXEL_CLEANUP)
end

local Remotes = ReplicatedStorage:WaitForChild("Remotes", 15)
if not Remotes then
    warn("[DoomCombat] Remotes folder not found")
    return
end

local CastRemote = Remotes:WaitForChild("Cast", 10)
local ShieldRemote = Remotes:WaitForChild("Shield", 10)
local DashRemote = Remotes:FindFirstChild("Dash")
local RequestRemote = Remotes:FindFirstChild("Request")
local StateRemote = Remotes:FindFirstChild("State")
local FXRemote = Remotes:FindFirstChild("FX")
local FXRRemote = Remotes:FindFirstChild("FXR")

local Shared = ReplicatedStorage:FindFirstChild("Shared")
local GameData = nil
if Shared and Shared:FindFirstChild("GameData") then
    local ok, mod = pcall(require, Shared.GameData)
    if ok and type(mod) == "table" then
        GameData = mod
    end
end

local UIModule = nil
task.spawn(function()
    local ps = LocalPlayer:FindFirstChild("PlayerScripts")
    local client = ps and ps:FindFirstChild("Client")
    local uiMod = client and client:FindFirstChild("UI")
    if uiMod then
        local ok, mod = pcall(require, uiMod)
        if ok and type(mod) == "table" then
            UIModule = mod
        end
    end
end)

local liveState = nil
local function getState()
    if UIModule and type(UIModule.state) == "table" then
        liveState = UIModule.state
    end
    return liveState
end

local cfg = {
    autoShield = true,
    autoHunt = false,
    autoSpam = true,
    autoDodge = true,
    autoDashDodge = true,
    autoNoclipOnFly = true,
    noclip = false,
    autoArena = true,
    skipDashAndShort = true,
    useSlot4Ult = true,
    targetMode = "All", -- "All", "Players", "Bots"
    orbitDist = 66,
    skyHeight = 42,
    flySpeed = 96,
    orbitSpeed = 1.65,
    shieldMargin = 11,
    shieldHoldGrace = 0.24,
}

local conns = {}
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

local function isInSafeZone(pos)
    if not pos then return false end
    if GameData and type(GameData.inSafeZone) == "function" then
        local ok, res = pcall(GameData.inSafeZone, pos)
        if ok then return res == true end
    end
    local c = Vector3.new(0, 762, 60)
    if pos.Y < 730 or pos.Y > 860 then return false end
    local d = pos - c
    return (d.X * d.X + d.Z * d.Z) <= (154 * 154)
end

local function safeZoneCenter()
    if GameData and GameData.SafeZone and GameData.SafeZone.center then
        return GameData.SafeZone.center, (GameData.SafeZone.radius or 154), (GameData.SafeZone.minY or 730), (GameData.SafeZone.maxY or 860)
    end
    return Vector3.new(0, 762, 60), 154, 730, 860
end

local function getHRP(model)
    if not model then return nil end
    return model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
end

local function getHum(model)
    if not model then return nil end
    return model:FindFirstChildOfClass("Humanoid")
end

-- Threat tracking from Remotes.FX / FXR
local activeProjs = {}
local activeCasts = {}
local activeZones = {}
local activeWalls = {}

local stats = {
    shields = 0,
    dodges = 0,
    casts = 0,
    threats = 0,
}

local function isMyChar(inst)
    local ch = LocalPlayer.Character
    if not ch or typeof(inst) ~= "Instance" then return false end
    return inst == ch or inst:IsDescendantOf(ch)
end

local function getSpellDef(name)
    if GameData and GameData.Spells and name then
        return GameData.Spells[name]
    end
    return nil
end

local function handleFXPacket(kind, data)
    if type(kind) ~= "string" or type(data) ~= "table" then return end
    local now = os.clock()

    if kind == "cast" then
        local caster = data.c
        if isMyChar(caster) then return end
        local sp = getSpellDef(data.s)
        local range = (sp and (sp.range or sp.length)) or 220
        local r = (sp and (sp.hitRadius or sp.width or sp.radius)) or 5
        local w = tonumber(data.w) or (sp and sp.cast) or 0.45
        local id = data.id or (caster and caster.Name .. "_" .. tostring(now))
        if typeof(data.o) == "Vector3" and typeof(data.d) == "Vector3" then
            activeCasts[id] = {
                c = caster,
                s = data.s,
                o = data.o,
                d = data.d.Magnitude > 0.001 and data.d.Unit or Vector3.new(0, 0, 1),
                a = typeof(data.a) == "Vector3" and data.a or nil,
                range = range,
                r = r,
                t0 = now,
                fireAt = now + math.clamp(w, 0.05, 1.5),
                exp = now + math.clamp(w, 0.05, 1.5) + 0.35,
            }
        end
    elseif kind == "castCancel" then
        if data.id then
            activeCasts[data.id] = nil
        end
    elseif kind == "proj" then
        local caster = data.c
        if isMyChar(caster) then return end
        local id = data.id or now
        local sp = getSpellDef(data.s)
        local v = typeof(data.v) == "Vector3" and data.v or Vector3.new(0, 0, 0)
        local o = typeof(data.o) == "Vector3" and data.o or nil
        if not o then return end
        local speed = math.max(v.Magnitude, 1)
        local range = (sp and sp.range) or 260
        local life = math.clamp(range / speed + 0.35, 0.5, 4.0)
        local guide = nil
        if typeof(data.guide) == "Instance" and GameData and GameData.shotGuide then
            pcall(function()
                guide = GameData.shotGuide(data.guide, o, v, data.g or 0)
            end)
        end
        activeProjs[id] = {
            c = caster,
            s = data.s,
            pos = o,
            vel = v,
            g = tonumber(data.g) or 0,
            r = tonumber(data.r) or (sp and sp.hitRadius) or 2.5,
            guideInst = typeof(data.guide) == "Instance" and data.guide or nil,
            guide = guide,
            t = 0,
            life = life,
            cid = data.cid,
        }
        if data.cid then
            activeCasts[data.cid] = nil
        end
    elseif kind == "pierce" then
        local p = activeProjs[data.id]
        if p and typeof(data.e) == "Vector3" then
            p.pos = data.e
        end
    elseif kind == "impact" or kind == "projEnd" then
        if data.id then
            activeProjs[data.id] = nil
        end
    elseif kind == "beam" then
        if isMyChar(data.c) then return end
        if typeof(data.o) == "Vector3" and typeof(data.e) == "Vector3" then
            local sp = getSpellDef(data.s)
            local id = data.id or ("beam_" .. tostring(now))
            activeZones[id] = {
                kind = "beam",
                c = data.c,
                o = data.o,
                e = data.e,
                r = (sp and sp.width) or 3,
                exp = now + 0.35,
            }
        end
    elseif kind == "areaWarn" or kind == "subWarn" or kind == "strikeWarn" then
        if isMyChar(data.c) then return end
        if typeof(data.p) == "Vector3" then
            local w = tonumber(data.w) or 0.65
            local id = data.id or (kind .. "_" .. tostring(now))
            activeZones[id] = {
                kind = "area",
                c = data.c,
                p = data.p,
                r = tonumber(data.r) or 14,
                hitAt = now + w,
                exp = now + w + 0.3,
            }
        end
    elseif kind == "well" or kind == "maelstrom" then
        if isMyChar(data.c) then return end
        if typeof(data.p) == "Vector3" then
            local id = data.id or (kind .. "_" .. tostring(now))
            activeZones[id] = {
                kind = "area",
                c = data.c,
                p = data.p,
                r = tonumber(data.r) or 20,
                hitAt = now,
                exp = now + math.min(tonumber(data.t) or 2.5, 4),
            }
        end
    elseif kind == "maelstromEnd" or kind == "subEnd" or kind == "waveBreak" or kind == "glacierEnd" then
        if data.id then
            activeZones[data.id] = nil
            activeWalls[data.id] = nil
        end
    elseif kind == "undertow" or kind == "glacier" or kind == "wave" or kind == "vortex" then
        if isMyChar(data.c) then return end
        local o = data.o or data.p
        if typeof(o) == "Vector3" and typeof(data.d) == "Vector3" then
            local id = data.id or (kind .. "_" .. tostring(now))
            local dur = tonumber(data.t) or 1.2
            activeWalls[id] = {
                c = data.c,
                o = o,
                pos = o,
                d = data.d.Magnitude > 0.001 and data.d.Unit or Vector3.new(0, 0, 1),
                v = tonumber(data.v) or 70,
                r = math.max((tonumber(data.w) or tonumber(data.r) or 12) * 0.55, 6),
                h = tonumber(data.h) or 14,
                exp = now + math.clamp(dur, 0.2, 4.0),
            }
        end
    elseif kind == "undertowTurn" then
        local w = activeWalls[data.id]
        if w then
            if typeof(data.p) == "Vector3" then w.pos = data.p end
            if typeof(data.d) == "Vector3" and data.d.Magnitude > 0.001 then w.d = data.d.Unit end
        end
    elseif kind == "chCoil" then
        if isMyChar(data.c) then return end
        if typeof(data.o) == "Vector3" and typeof(data.d) == "Vector3" then
            local id = data.id or ("coil_" .. tostring(now))
            local spd = tonumber(data.v) or 110
            activeProjs[id] = {
                c = data.c,
                s = data.s,
                pos = data.o,
                vel = data.d.Unit * spd,
                g = tonumber(data.g) or 0,
                r = math.max(tonumber(data.r) or 4, 3.5),
                t = 0,
                life = 2.0,
            }
        end
    elseif kind == "chCoilEnd" then
        if data.id then activeProjs[data.id] = nil end
    end
end

if FXRemote then
    trackConn(FXRemote.OnClientEvent:Connect(function(kind, data)
        pcall(handleFXPacket, kind, data)
    end))
end
if FXRRemote then
    trackConn(FXRRemote.OnClientEvent:Connect(function(kind, data)
        pcall(handleFXPacket, kind, data)
    end))
end
if StateRemote then
    trackConn(StateRemote.OnClientEvent:Connect(function(st)
        if type(st) == "table" then
            liveState = st
        end
    end))
end

-- Geometry helpers for threat evaluation
local function distPointToSegment(pt, a, b)
    local ab = b - a
    local lenSq = ab:Dot(ab)
    if lenSq < 1e-6 then
        return (pt - a).Magnitude, a, 0
    end
    local t = math.clamp((pt - a):Dot(ab) / lenSq, 0, 1)
    local closest = a + ab * t
    return (pt - closest).Magnitude, closest, t
end

local function flatPerpAway(myPos, origin, dir)
    local toMe = myPos - origin
    local side = dir:Cross(Vector3.new(0, 1, 0))
    if side.Magnitude < 0.05 then
        side = dir:Cross(Vector3.new(1, 0, 0))
    end
    if side.Magnitude < 0.01 then
        return Vector3.new(1, 0, 0)
    end
    side = side.Unit
    if side:Dot(toMe) < 0 then
        side = -side
    end
    return side
end

local function stepProjectiles(dt)
    local now = os.clock()
    for id, p in pairs(activeProjs) do
        if p.t > p.life or (p.c and not p.c.Parent) then
            activeProjs[id] = nil
        else
            if p.guide and GameData and GameData.turnShot then
                local ok, nv = pcall(GameData.turnShot, p.guide, p.pos, p.vel, dt)
                if ok and typeof(nv) == "Vector3" then
                    p.vel = nv
                end
            end
            if p.g ~= 0 then
                p.vel = p.vel - Vector3.new(0, p.g * dt, 0)
            end
            p.pos = p.pos + p.vel * dt
            p.t = p.t + dt
        end
    end
    for id, w in pairs(activeWalls) do
        if now > w.exp then
            activeWalls[id] = nil
        else
            w.pos = w.pos + w.d * (w.v * dt)
        end
    end
    for id, c in pairs(activeCasts) do
        if now > c.exp then activeCasts[id] = nil end
    end
    for id, z in pairs(activeZones) do
        if now > z.exp then activeZones[id] = nil end
    end
end

local function evaluateThreats(myPos)
    local now = os.clock()
    local needShield = false
    local urgentEta = 99
    local dodgeSum = Vector3.new(0, 0, 0)
    local threatCount = 0
    local margin = cfg.shieldMargin

    -- 1. Evaluate enemy casts in windup
    for _, c in pairs(activeCasts) do
        local distFromOrigin = (myPos - c.o).Magnitude
        if distFromOrigin <= c.range + 30 then
            local aimedAtMe = false
            local rayEnd = c.o + c.d * math.min(c.range, distFromOrigin + 30)
            local rayDist = distPointToSegment(myPos, c.o, rayEnd)
            local aimPointDist = c.a and (myPos - c.a).Magnitude or 999
            local dotToMe = distFromOrigin > 1 and ((myPos - c.o).Unit:Dot(c.d)) or 1

            if rayDist <= (c.r + margin) or aimPointDist <= math.max(c.r * 2 + 8, 18) or dotToMe >= 0.94 then
                aimedAtMe = true
            end

            if aimedAtMe then
                threatCount = threatCount + 1
                local perp = flatPerpAway(myPos, c.o, c.d)
                dodgeSum = dodgeSum + perp * 1.4 + Vector3.new(0, 0.25, 0)
                local timeLeft = c.fireAt - now
                if timeLeft <= 0.30 then
                    needShield = true
                    urgentEta = math.min(urgentEta, math.max(0, timeLeft))
                end
            end
        end
    end

    -- 2. Evaluate flying projectiles (both straight & homing)
    for _, p in pairs(activeProjs) do
        local speed = math.max(p.vel.Magnitude, 1)
        local homingMe = p.guideInst and isMyChar(p.guideInst)
        local lookAhead = math.min(math.max(p.life - p.t, 0.1), 1.15)
        local endPos = p.pos + p.vel * lookAhead - Vector3.new(0, 0.5 * p.g * lookAhead * lookAhead, 0)
        local segDist, closestPt, segFrac = distPointToSegment(myPos, p.pos, endPos)
        local toMeDist = (myPos - p.pos).Magnitude
        local movingToward = (myPos - p.pos):Dot(p.vel) > 0
        local eta = toMeDist / speed

        if homingMe or (movingToward and segDist <= (p.r + margin)) or (toMeDist <= p.r + 14) then
            threatCount = threatCount + 1
            local away
            if segDist > 0.2 then
                away = (myPos - closestPt)
            else
                away = flatPerpAway(myPos, p.pos, p.vel.Unit)
            end
            away = Vector3.new(away.X, math.clamp(away.Y, -0.3, 0.5), away.Z)
            if away.Magnitude < 0.1 then
                away = flatPerpAway(myPos, p.pos, p.vel.Unit)
            end
            local weight = homingMe and 2.2 or (1.8 / math.max(eta, 0.15))
            dodgeSum = dodgeSum + away.Unit * math.clamp(weight, 1.0, 4.0)

            local shieldDist = p.r + 7.5
            if (homingMe and (eta <= 0.42 or toMeDist <= 42)) or (segDist <= shieldDist and eta <= 0.42) or toMeDist <= (p.r + 11) then
                needShield = true
                urgentEta = math.min(urgentEta, eta)
            end
        end
    end

    -- 3. Evaluate beams & AOE warnings
    for _, z in pairs(activeZones) do
        if z.kind == "beam" then
            local d, closest = distPointToSegment(myPos, z.o, z.e)
            if d <= z.r + 11 then
                threatCount = threatCount + 1
                local away = myPos - closest
                if away.Magnitude < 0.1 then
                    away = flatPerpAway(myPos, z.o, (z.e - z.o).Unit)
                end
                dodgeSum = dodgeSum + away.Unit * 2.0
                if d <= z.r + 7 then
                    needShield = true
                    urgentEta = math.min(urgentEta, 0.1)
                end
            end
        elseif z.kind == "area" then
            local diff = myPos - z.p
            local hDist = Vector3.new(diff.X, 0, diff.Z).Magnitude
            if hDist <= z.r + 10 and math.abs(diff.Y) <= math.max(z.r + 14, 28) then
                threatCount = threatCount + 1
                local out = Vector3.new(diff.X, 0, diff.Z)
                out = out.Magnitude > 0.1 and out.Unit or Vector3.new(1, 0, 0)
                dodgeSum = dodgeSum + out * 1.8 + Vector3.new(0, 0.35, 0)
                local timeLeft = (z.hitAt or now) - now
                if hDist <= z.r + 4 and timeLeft <= 0.38 then
                    needShield = true
                    urgentEta = math.min(urgentEta, math.max(0, timeLeft))
                end
            end
        end
    end

    -- 4. Evaluate moving walls/waves
    for _, w in pairs(activeWalls) do
        local endPos = w.pos + w.d * (w.v * 0.65)
        local d = distPointToSegment(myPos, w.pos, endPos)
        if d <= w.r + 12 and math.abs(myPos.Y - w.pos.Y) <= w.h + 12 then
            threatCount = threatCount + 1
            dodgeSum = dodgeSum + flatPerpAway(myPos, w.pos, w.d) * 1.7 + Vector3.new(0, 0.6, 0)
            if (myPos - w.pos).Magnitude <= w.r + 10 then
                needShield = true
                urgentEta = math.min(urgentEta, 0.25)
            end
        end
    end

    stats.threats = threatCount
    local dodgeDir = dodgeSum.Magnitude > 0.05 and dodgeSum.Unit or nil
    return needShield, dodgeDir, threatCount, urgentEta
end

-- Shield state controller
local lastThreatShieldAt = 0
local shieldSentState = false
local lastShieldKeepalive = 0

local function canActivateShield()
    local ch = LocalPlayer.Character
    local hum = getHum(ch)
    local hrp = getHRP(ch)
    if not ch or not hum or not hrp or hum.Health <= 0 then return false end
    if ch:GetAttribute("OnSanctuary") or isInSafeZone(hrp.Position) then return false end
    local readyAt = tonumber(LocalPlayer:GetAttribute("ShieldReady")) or 0
    if serverNow() < readyAt then return false end
    local sh = tonumber(LocalPlayer:GetAttribute("Shield"))
    if sh and sh <= 3 then return false end
    return true
end

local function setShieldWanted(want)
    if not ShieldRemote then return end
    local now = os.clock()
    local actual = LocalPlayer:GetAttribute("Shielding") == true
    if want then
        if shieldSentState ~= true or (not actual and now - lastShieldKeepalive > 0.25) then
            shieldSentState = true
            lastShieldKeepalive = now
            pcall(function()
                ShieldRemote:FireServer(true)
            end)
            if not actual then
                stats.shields = stats.shields + 1
            end
        end
    else
        if shieldSentState ~= false or actual then
            shieldSentState = false
            pcall(function()
                ShieldRemote:FireServer(false)
            end)
        end
    end
end

-- Target selection (lowest HP valid opponent)
local function isEntityShielding(model)
    if not model then return false end
    if model:GetAttribute("Shielding") == true then return true end
    local plr = Players:GetPlayerFromCharacter(model)
    if plr and plr:GetAttribute("Shielding") == true then return true end
    return false
end

local function isValidTargetModel(model, playerObj)
    if not model or model == LocalPlayer.Character then return false end
    local hum = getHum(model)
    local hrp = getHRP(model)
    if not hum or not hrp or hum.Health <= 0 then return false end
    if model:GetAttribute("Dummy") == true then return false end
    if isInSafeZone(hrp.Position) then return false end
    if model:GetAttribute("OnSanctuary") or model:GetAttribute("ArenaPending") or model:GetAttribute("Banished") or model:GetAttribute("AtTitle") then
        return false
    end
    if model:FindFirstChildOfClass("ForceField") then return false end
    local nowS = serverNow()
    if (model:GetAttribute("SpawnShield") or 0) > nowS then return false end
    if playerObj then
        if playerObj == LocalPlayer then return false end
        if playerObj:GetAttribute("Newcomer") then return false end
        if (playerObj:GetAttribute("SpawnShield") or 0) > nowS then return false end
        local hAttr = playerObj:GetAttribute("Heavens")
        if hAttr == "rising" or hAttr == "falling" then return false end
    end
    return true
end

local currentTarget = nil
local lastTargetVel = {}

local function selectLowestHpTarget()
    local candidates = {}

    if cfg.targetMode ~= "Bots" then
        for _, plr in ipairs(Players:GetPlayers()) do
            local ch = plr.Character
            if isValidTargetModel(ch, plr) then
                local hum = getHum(ch)
                table.insert(candidates, {
                    model = ch,
                    hrp = getHRP(ch),
                    hum = hum,
                    hp = hum.Health,
                    name = plr.DisplayName or plr.Name,
                    isBot = false,
                })
            end
        end
    end

    if cfg.targetMode ~= "Players" then
        local seen = {}
        local botsFolder = workspace:FindFirstChild("Bots")
        if botsFolder then
            for _, m in ipairs(botsFolder:GetChildren()) do
                if not seen[m] and isValidTargetModel(m, nil) then
                    seen[m] = true
                    local hum = getHum(m)
                    table.insert(candidates, {
                        model = m,
                        hrp = getHRP(m),
                        hum = hum,
                        hp = hum.Health,
                        name = m.Name,
                        isBot = true,
                    })
                end
            end
        end
        for _, m in ipairs(CollectionService:GetTagged("Bot")) do
            if not seen[m] and isValidTargetModel(m, nil) then
                seen[m] = true
                local hum = getHum(m)
                table.insert(candidates, {
                    model = m,
                    hrp = getHRP(m),
                    hum = hum,
                    hp = hum.Health,
                    name = m.Name,
                    isBot = true,
                })
            end
        end
    end

    if #candidates == 0 then
        currentTarget = nil
        return nil
    end

    table.sort(candidates, function(a, b)
        if math.abs(a.hp - b.hp) > 0.5 then
            return a.hp < b.hp
        end
        -- Tie-break: prefer unshielded, then closer
        local sa = isEntityShielding(a.model) and 1 or 0
        local sb = isEntityShielding(b.model) and 1 or 0
        if sa ~= sb then return sa < sb end
        local myHRP = getHRP(LocalPlayer.Character)
        if myHRP then
            return (a.hrp.Position - myHRP.Position).Magnitude < (b.hrp.Position - myHRP.Position).Magnitude
        end
        return a.name < b.name
    end)

    currentTarget = candidates[1]
    return currentTarget
end

-- Spell loadout & spam helpers
local function getUsableSpellsInfo()
    local st = getState()
    local loadout = st and st.Loadout
    local equipId = (st and st.Equipped) or "W01"
    local equip = (GameData and GameData.Equipment and GameData.Equipment[equipId]) or { stats = { ManaEfficiency = 1, CastSpeed = 1 } }
    local manaEff = (equip.stats and equip.stats.ManaEfficiency) or 1
    local list = {}
    local maxRanged = nil

    local slots = (GameData and GameData.LoadoutSlots) or 4
    for slot = 1, slots do
        local spellName = nil
        if loadout then
            if GameData and GameData.slotSpell then
                spellName = GameData.slotSpell(LocalPlayer, loadout, slot)
            else
                spellName = loadout[slot] or loadout[tostring(slot)]
            end
        end
        local sp = getSpellDef(spellName)
        if sp and sp.range and sp.kind ~= "dash" and sp.kind ~= "cone" then
            if not (slot == 4 and not cfg.useSlot4Ult) then
                maxRanged = maxRanged and math.max(maxRanged, sp.range) or sp.range
            end
        end
        table.insert(list, {
            slot = slot,
            name = spellName,
            def = sp,
            manaEff = manaEff,
            equipId = equipId,
        })
    end
    return list, (maxRanged or 180)
end

local lastCastAttempt = 0
local heldBusyUntil = 0
local localCastUntil = 0
local fallbackSlot = 0

trackConn(LocalPlayer:GetAttributeChangedSignal("CastLock"):Connect(function()
    localCastUntil = 0
end))

local function predictAimPos(targetHRP, spellDef, myPos)
    local tPos = targetHRP.Position
    local vel = targetHRP.AssemblyLinearVelocity or Vector3.new(0, 0, 0)
    -- Clamp crazy teleport spikes
    if vel.Magnitude > 140 then
        vel = vel.Unit * 140
    end
    local dist = (tPos - myPos).Magnitude
    local lead = 0.08
    if spellDef and spellDef.speed and spellDef.speed > 10 then
        lead = math.clamp(dist / spellDef.speed, 0.03, 0.52)
    end
    return tPos + vel * lead + Vector3.new(0, 0.5, 0)
end

local function trySpamCast(target, myHRP)
    if not CastRemote or not target or not target.hrp then return end
    if isEntityShielding(target.model) then return end

    local now = os.clock()
    if now < heldBusyUntil or now < localCastUntil or (now - lastCastAttempt) < 0.085 then return end

    local sNow = serverNow()
    local castLock = tonumber(LocalPlayer:GetAttribute("CastLock")) or 0
    if sNow < castLock - 0.03 then return end

    local mana = tonumber(LocalPlayer:GetAttribute("Mana")) or 100
    local myPos = myHRP.Position
    local dist3D = (target.hrp.Position - myPos).Magnitude
    local spells = getUsableSpellsInfo()

    local ordered = spells
    local hasKnownLoadout = spells[1] and spells[1].def ~= nil
    if not hasKnownLoadout then
        fallbackSlot = (fallbackSlot % #spells) + 1
        ordered = {}
        for i = 0, #spells - 1 do
            local idx = ((fallbackSlot - 1 + i) % #spells) + 1
            table.insert(ordered, spells[idx])
        end
    end

    for _, info in ipairs(ordered) do
        local slot = info.slot
        local skipSlot = (slot == 4 and not cfg.useSlot4Ult)
        if not skipSlot then
            local sp = info.def
            local okSpell = true

            if sp then
                if cfg.skipDashAndShort and (sp.kind == "dash" or (sp.kind == "cone" and dist3D > (sp.length or 28) + 4)) then
                    okSpell = false
                elseif sp.needsItem and info.equipId ~= sp.needsItem then
                    okSpell = false
                elseif sp.range and dist3D > (sp.range + 6) then
                    okSpell = false
                else
                    local cost = (sp.mana or 0) * info.manaEff
                    if mana < cost then
                        okSpell = false
                    end
                end
                if okSpell and info.name then
                    local cdAt = tonumber(LocalPlayer:GetAttribute("CD_" .. info.name)) or 0
                    if sNow < cdAt - 0.03 then
                        okSpell = false
                    end
                end
            end

            if okSpell then
                local aimPos = predictAimPos(target.hrp, sp, myPos)
                lastCastAttempt = now
                localCastUntil = now + math.clamp((sp and sp.cast) or 0.22, 0.12, 0.85)
                stats.casts = stats.casts + 1
                pcall(function()
                    CastRemote:FireServer(slot, aimPos, nil, target.hrp)
                end)

                if sp and (sp.held or sp.kind == "stream") then
                    local dur = math.clamp(sp.hold or 0.45, 0.2, 0.65)
                    heldBusyUntil = now + dur + 0.08
                    task.spawn(function()
                        local tEnd = os.clock() + dur
                        while os.clock() < tEnd and cfg.autoHunt and cfg.autoSpam and target.model.Parent and target.hum.Health > 0 and not isEntityShielding(target.model) and not shieldSentState do
                            task.wait(0.08)
                            local cHRP = getHRP(LocalPlayer.Character)
                            if not cHRP or not target.hrp.Parent then break end
                            local ap = predictAimPos(target.hrp, sp, cHRP.Position)
                            pcall(function()
                                CastRemote:FireServer(slot, ap, "aim", target.hrp)
                            end)
                        end
                        local cHRP = getHRP(LocalPlayer.Character)
                        local ap = (cHRP and target.hrp.Parent) and predictAimPos(target.hrp, sp, cHRP.Position) or aimPos
                        pcall(function()
                            CastRemote:FireServer(slot, ap, "stop")
                        end)
                    end)
                elseif sp and GameData and GameData.aimFollow then
                    local follow = GameData.aimFollow(sp, 1)
                    if follow and follow > 0.05 then
                        task.spawn(function()
                            local tEnd = os.clock() + math.min(follow + (sp.cast or 0.2), 1.4)
                            while os.clock() < tEnd and cfg.autoHunt and target.hrp.Parent do
                                task.wait(0.07)
                                local cHRP = getHRP(LocalPlayer.Character)
                                if not cHRP then break end
                                local ap = predictAimPos(target.hrp, sp, cHRP.Position)
                                pcall(function()
                                    CastRemote:FireServer(slot, ap, "aim", target.hrp)
                                end)
                            end
                        end)
                    end
                end
                return
            end
        end
    end
end

-- Sky flight constraints manager
local skyVelObj, skyAttObj, skyOrientObj, skyOrientAtt = nil, nil, nil, nil
local orbitAngle = 0
local lastDashAt = 0
local lastArenaInvokeAt = 0

local function destroyFlightConstraints()
    if skyVelObj then pcall(function() skyVelObj:Destroy() end) skyVelObj = nil end
    if skyOrientObj then pcall(function() skyOrientObj:Destroy() end) skyOrientObj = nil end
    if skyOrientAtt then pcall(function() skyOrientAtt:Destroy() end) skyOrientAtt = nil end
    skyAttObj = nil
end

local function ensureFlightConstraints(hrp)
    if skyVelObj and skyVelObj.Parent == hrp then
        return true
    end
    destroyFlightConstraints()

    local rootAtt = hrp:FindFirstChild("RootAttachment") or hrp:FindFirstChildOfClass("Attachment")
    if not rootAtt then
        rootAtt = Instance.new("Attachment")
        rootAtt.Name = "DoomFlyAtt"
        rootAtt.Parent = hrp
    end
    skyAttObj = rootAtt

    local lv = Instance.new("LinearVelocity")
    lv.Name = "DoomSkyVel"
    lv.Attachment0 = rootAtt
    lv.MaxForce = math.huge
    lv.RelativeTo = Enum.ActuatorRelativeTo.World
    lv.VectorVelocity = Vector3.new(0, 0, 0)
    lv.Parent = hrp
    skyVelObj = lv

    local oa = Instance.new("Attachment")
    oa.Name = "DoomSkyOrientAtt"
    oa.CFrame = CFrame.fromMatrix(Vector3.new(0, 0, 0), Vector3.new(0, 1, 0), Vector3.new(-1, 0, 0))
    oa.Parent = hrp
    skyOrientAtt = oa

    local ao = Instance.new("AlignOrientation")
    ao.Name = "DoomSkyOrient"
    ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
    ao.Attachment0 = oa
    ao.AlignType = Enum.AlignType.PrimaryAxisParallel
    ao.PrimaryAxis = Vector3.new(0, 1, 0)
    ao.MaxTorque = math.huge
    ao.Responsiveness = 180
    ao.Parent = hrp
    skyOrientObj = ao
    return true
end

local function pushOutOfSafeZone(pos)
    local szCenter, szRad, minY, maxY = safeZoneCenter()
    if pos.Y >= minY - 12 and pos.Y <= maxY + 18 then
        local flat = Vector3.new(pos.X - szCenter.X, 0, pos.Z - szCenter.Z)
        local safeR = szRad + 20
        if flat.Magnitude < safeR then
            local dir = flat.Magnitude > 0.1 and flat.Unit or Vector3.new(1, 0, 0)
            return Vector3.new(szCenter.X + dir.X * safeR, pos.Y, szCenter.Z + dir.Z * safeR)
        end
    end
    return pos
end

-- Main loop & Noclip Stepped handler
local uiLabels = {}
local lastStatusUpdate = 0
local wasNoclipApplied = false
local restoreColliderNames = {
    HumanoidRootPart = true,
    UpperTorso = true,
    LowerTorso = true,
    Torso = true,
    Head = true,
}

local function restoreCharCollide(ch)
    if not ch then return end
    for _, inst in ipairs(ch:GetDescendants()) do
        if inst:IsA("BasePart") and restoreColliderNames[inst.Name] then
            inst.CanCollide = true
        end
    end
end

trackConn(RunService.Stepped:Connect(function()
    local ch = LocalPlayer.Character
    if not ch then
        wasNoclipApplied = false
        return
    end
    local hum = getHum(ch)
    local hrp = getHRP(ch)
    local inSafe = (not hrp) or (ch:GetAttribute("OnSanctuary") == true) or isInSafeZone(hrp.Position)
    local wantNoclip = (hum and hum.Health > 0 and hrp) and ((cfg.noclip) or (cfg.autoHunt and cfg.autoNoclipOnFly and not inSafe))

    if wantNoclip then
        wasNoclipApplied = true
        for _, inst in ipairs(ch:GetDescendants()) do
            if inst:IsA("BasePart") and inst.CanCollide then
                inst.CanCollide = false
            end
        end
    elseif wasNoclipApplied then
        wasNoclipApplied = false
        restoreCharCollide(ch)
    end
end))

trackConn(RunService.Heartbeat:Connect(function(dt)
    stepProjectiles(dt)

    local ch = LocalPlayer.Character
    local hum = getHum(ch)
    local hrp = getHRP(ch)

    if not ch or not hum or not hrp or hum.Health <= 0 then
        destroyFlightConstraints()
        shieldSentState = false
        return
    end

    local myPos = hrp.Position
    local onSanctuary = (ch:GetAttribute("OnSanctuary") == true) or isInSafeZone(myPos)

    -- Auto Enter Arena if in Sanctuary when Auto Hunt is active
    if cfg.autoHunt and cfg.autoArena and onSanctuary and RequestRemote then
        local now = os.clock()
        if not ch:GetAttribute("ArenaPending") and not ch:GetAttribute("AtTitle") and (now - lastArenaInvokeAt) > 2.5 then
            lastArenaInvokeAt = now
            task.spawn(function()
                pcall(function()
                    RequestRemote:InvokeServer("GoArena")
                end)
            end)
        end
    end

    -- If in SafeZone / Sanctuary, disable shield & flight
    if onSanctuary then
        destroyFlightConstraints()
        if shieldSentState then
            setShieldWanted(false)
        end
        if os.clock() - lastStatusUpdate > 0.2 then
            lastStatusUpdate = os.clock()
            if uiLabels.status then
                uiLabels.status.Text = "Sanctuary / SafeZone | Threats: 0"
            end
        end
        return
    end

    -- Evaluate incoming spells/projectiles
    local threatShield, dodgeDir, threatCount, urgentEta = evaluateThreats(myPos)
    local now = os.clock()
    if threatShield then
        lastThreatShieldAt = now
    end

    local wantShield = false
    if cfg.autoShield and (threatShield or (now - lastThreatShieldAt) <= cfg.shieldHoldGrace) then
        if canActivateShield() then
            wantShield = true
        end
    end
    setShieldWanted(wantShield)

    -- Sky Hunt + Standoff + Evasion Flight
    local tgt = nil
    if cfg.autoHunt then
        tgt = selectLowestHpTarget()
        ensureFlightConstraints(hrp)

        local _, maxSpellRange = getUsableSpellsInfo()
        -- Clamp orbit distance so spells actually reach from the sky!
        local maxHorizForRange = math.sqrt(math.max(100, (maxSpellRange - 18) ^ 2 - (cfg.skyHeight ^ 2)))
        local effOrbitDist = math.clamp(cfg.orbitDist, 28, math.max(36, maxHorizForRange))

        orbitAngle = orbitAngle + cfg.orbitSpeed * dt
        local desiredPos

        if tgt and tgt.hrp then
            local tp = tgt.hrp.Position
            local offset = Vector3.new(math.cos(orbitAngle) * effOrbitDist, cfg.skyHeight, math.sin(orbitAngle) * effOrbitDist)
            desiredPos = tp + offset
        else
            -- Hover high above current XZ when no targets exist
            desiredPos = Vector3.new(myPos.X, math.max(myPos.Y, cfg.skyHeight + 25), myPos.Z)
        end

        -- Keep outside Sanctuary SafeZone dome
        desiredPos = pushOutOfSafeZone(desiredPos)
        if desiredPos.Y < -10 then
            desiredPos = Vector3.new(desiredPos.X, cfg.skyHeight + 10, desiredPos.Z)
        end

        local toDesired = desiredPos - myPos
        local moveVel = Vector3.new(0, 0, 0)
        if toDesired.Magnitude > 1.5 then
            local speed = math.min(cfg.flySpeed, toDesired.Magnitude * 6.5)
            moveVel = toDesired.Unit * speed
        end

        -- Blend active perpendicular + vertical dodge when projectiles/beams threaten
        if cfg.autoDodge and dodgeDir then
            stats.dodges = stats.dodges + 1
            -- Flip orbit direction subtly on threat so we break enemy lead prediction
            if urgentEta < 0.65 then
                orbitAngle = orbitAngle + (cfg.orbitSpeed * 1.4 * dt)
            end
            local dodgeSpeed = cfg.flySpeed * 1.15
            moveVel = (moveVel * 0.35) + (dodgeDir * dodgeSpeed)

            -- Keep sky altitude safe while dodging
            if tgt and tgt.hrp and myPos.Y < tgt.hrp.Position.Y + 14 and moveVel.Y < 15 then
                moveVel = Vector3.new(moveVel.X, 24, moveVel.Z)
            end

            -- Emergency Dash dodge if threat is super close and shield isn't protecting
            if cfg.autoDashDodge and DashRemote and not wantShield and urgentEta <= 0.32 and (now - lastDashAt) >= 3.15 then
                local mana = tonumber(LocalPlayer:GetAttribute("Mana")) or 0
                if mana >= 15 then
                    local flatDodge = Vector3.new(dodgeDir.X, 0, dodgeDir.Z)
                    if flatDodge.Magnitude > 0.1 then
                        lastDashAt = now
                        pcall(function()
                            DashRemote:FireServer(flatDodge.Unit)
                        end)
                    end
                end
            end
        end

        if skyVelObj then
            skyVelObj.VectorVelocity = moveVel
        end

        -- Keep character facing target horizontally
        if tgt and tgt.hrp and (tgt.hrp.Position - myPos).Magnitude > 1 then
            local tp = tgt.hrp.Position
            local lookFlat = Vector3.new(tp.X - myPos.X, 0, tp.Z - myPos.Z)
            if lookFlat.Magnitude > 0.5 then
                hrp.CFrame = CFrame.lookAt(myPos, myPos + lookFlat.Unit)
            end
        end

        -- Spam skills when opponent is NOT shielding and we are NOT holding shield
        if cfg.autoSpam and tgt and not wantShield then
            trySpamCast(tgt, hrp)
        end
    else
        destroyFlightConstraints()
        if cfg.autoSpam and not wantShield then
            -- Even if Sky Hunt is OFF, optionally don't auto-spam unless AutoHunt is ON
            -- (Wait: user asked for Auto Shield standalone + Auto Hunt with sky fly + chase + distance + spam)
        end
    end

    if os.clock() - lastStatusUpdate > 0.18 then
        lastStatusUpdate = os.clock()
        if uiLabels.status then
            local shVal = math.floor(tonumber(LocalPlayer:GetAttribute("Shield")) or 0)
            local shText = wantShield and "ON" or ((tonumber(LocalPlayer:GetAttribute("ShieldReady")) or 0) > serverNow() and "CD" or tostring(shVal))
            local tgtText = "None"
            if tgt then
                local shieldTag = isEntityShielding(tgt.model) and " [SHIELD]" or ""
                local distNow = math.floor((tgt.hrp.Position - myPos).Magnitude)
                tgtText = string.format("%s (%dHP, %dm)%s", tgt.name, math.ceil(tgt.hp), distNow, shieldTag)
            end
            uiLabels.status.Text = string.format("Target: %s\nShield: %s | Threats: %d | Blocked: %d | Casts: %d", tgtText, shText, threatCount, stats.shields, stats.casts)
        end
    end
end))

-- Compact Mobile-Friendly UI
local guiParent = (gethui and gethui()) or CoreGui
local oldGui = guiParent:FindFirstChild("DoomVoxelCombatUI")
if oldGui then oldGui:Destroy() end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "DoomVoxelCombatUI"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.DisplayOrder = 50
ScreenGui.Parent = guiParent

local Main = Instance.new("Frame")
Main.Size = UDim2.fromOffset(278, 354)
Main.Position = UDim2.new(0, 14, 0.5, -177)
Main.BackgroundColor3 = Color3.fromRGB(16, 18, 26)
Main.BorderSizePixel = 0
Main.Active = true
Main.Parent = ScreenGui
Instance.new("UICorner", Main).CornerRadius = UDim.new(0, 10)
local mainStroke = Instance.new("UIStroke", Main)
mainStroke.Color = Color3.fromRGB(58, 128, 255)
mainStroke.Thickness = 1.4

-- Dragging support (mouse + touch)
local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 32)
Header.BackgroundColor3 = Color3.fromRGB(24, 28, 42)
Header.BorderSizePixel = 0
Header.Parent = Main
Instance.new("UICorner", Header).CornerRadius = UDim.new(0, 10)

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -64, 1, 0)
Title.Position = UDim2.fromOffset(10, 0)
Title.BackgroundTransparency = 1
Title.Font = Enum.Font.GothamBold
Title.Text = "DOOM VOXEL AI"
Title.TextColor3 = Color3.fromRGB(235, 242, 255)
Title.TextSize = 13
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.Parent = Header

local MinBtn = Instance.new("TextButton")
MinBtn.Size = UDim2.fromOffset(26, 22)
MinBtn.Position = UDim2.new(1, -56, 0.5, -11)
MinBtn.BackgroundColor3 = Color3.fromRGB(40, 46, 68)
MinBtn.Text = "-"
MinBtn.Font = Enum.Font.GothamBold
MinBtn.TextColor3 = Color3.new(1, 1, 1)
MinBtn.TextSize = 14
MinBtn.Parent = Header
Instance.new("UICorner", MinBtn).CornerRadius = UDim.new(0, 6)

local CloseBtn = Instance.new("TextButton")
CloseBtn.Size = UDim2.fromOffset(24, 22)
CloseBtn.Position = UDim2.new(1, -28, 0.5, -11)
CloseBtn.BackgroundColor3 = Color3.fromRGB(170, 50, 60)
CloseBtn.Text = "X"
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.TextColor3 = Color3.new(1, 1, 1)
CloseBtn.TextSize = 12
CloseBtn.Parent = Header
Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(0, 6)

local Body = Instance.new("Frame")
Body.Size = UDim2.new(1, -14, 1, -38)
Body.Position = UDim2.fromOffset(7, 35)
Body.BackgroundTransparency = 1
Body.Parent = Main

local StatusBox = Instance.new("TextLabel")
StatusBox.Size = UDim2.new(1, 0, 0, 36)
StatusBox.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
StatusBox.Font = Enum.Font.Gotham
StatusBox.Text = "Ready | Auto Shield ON"
StatusBox.TextColor3 = Color3.fromRGB(170, 210, 255)
StatusBox.TextSize = 11
StatusBox.TextWrapped = true
StatusBox.Parent = Body
Instance.new("UICorner", StatusBox).CornerRadius = UDim.new(0, 6)
uiLabels.status = StatusBox

local Scroll = Instance.new("ScrollingFrame")
Scroll.Size = UDim2.new(1, 0, 1, -42)
Scroll.Position = UDim2.fromOffset(0, 40)
Scroll.BackgroundTransparency = 1
Scroll.ScrollBarThickness = 3
Scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
Scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
Scroll.Parent = Body

local ListLayout = Instance.new("UIListLayout", Scroll)
ListLayout.Padding = UDim.new(0, 5)
ListLayout.SortOrder = Enum.SortOrder.LayoutOrder

local orderCounter = 0
local function addToggle(labelText, key)
    orderCounter = orderCounter + 1
    local btn = Instance.new("TextButton")
    btn.LayoutOrder = orderCounter
    btn.Size = UDim2.new(1, -4, 0, 28)
    btn.Font = Enum.Font.GothamSemibold
    btn.TextSize = 12
    btn.TextColor3 = Color3.new(1, 1, 1)
    btn.Parent = Scroll
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

    local function repaint()
        local on = cfg[key] == true
        btn.BackgroundColor3 = on and Color3.fromRGB(36, 125, 220) or Color3.fromRGB(34, 38, 52)
        btn.Text = labelText .. (on and " [ON]" or " [OFF]")
    end
    repaint()
    btn.Activated:Connect(function()
        cfg[key] = not cfg[key]
        repaint()
        if key == "autoShield" and not cfg.autoShield then
            setShieldWanted(false)
        end
        if key == "autoHunt" and not cfg.autoHunt then
            destroyFlightConstraints()
            if not cfg.noclip then
                restoreCharCollide(LocalPlayer.Character)
            end
        end
        if (key == "noclip" or key == "autoNoclipOnFly") and not cfg.noclip and not (cfg.autoHunt and cfg.autoNoclipOnFly) then
            restoreCharCollide(LocalPlayer.Character)
        end
    end)
end

local function addModeCycle()
    orderCounter = orderCounter + 1
    local modes = { "All", "Players", "Bots" }
    local labels = { All = "Target: Players + Bots", Players = "Target: Players Only", Bots = "Target: Bots Only" }
    local btn = Instance.new("TextButton")
    btn.LayoutOrder = orderCounter
    btn.Size = UDim2.new(1, -4, 0, 26)
    btn.BackgroundColor3 = Color3.fromRGB(48, 54, 78)
    btn.Font = Enum.Font.GothamSemibold
    btn.TextSize = 12
    btn.TextColor3 = Color3.fromRGB(235, 240, 255)
    btn.Text = labels[cfg.targetMode]
    btn.Parent = Scroll
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
    btn.Activated:Connect(function()
        local idx = table.find(modes, cfg.targetMode) or 1
        cfg.targetMode = modes[(idx % #modes) + 1]
        btn.Text = labels[cfg.targetMode]
    end)
end

local function addStepper(labelText, key, step, minV, maxV)
    orderCounter = orderCounter + 1
    local row = Instance.new("Frame")
    row.LayoutOrder = orderCounter
    row.Size = UDim2.new(1, -4, 0, 26)
    row.BackgroundColor3 = Color3.fromRGB(26, 30, 44)
    row.Parent = Scroll
    Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -68, 1, 0)
    lbl.Position = UDim2.fromOffset(8, 0)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 11
    lbl.TextColor3 = Color3.fromRGB(220, 230, 245)
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = row

    local minus = Instance.new("TextButton")
    minus.Size = UDim2.fromOffset(26, 20)
    minus.Position = UDim2.new(1, -60, 0.5, -10)
    minus.BackgroundColor3 = Color3.fromRGB(50, 56, 78)
    minus.Text = "-"
    minus.Font = Enum.Font.GothamBold
    minus.TextSize = 13
    minus.TextColor3 = Color3.new(1, 1, 1)
    minus.Parent = row
    Instance.new("UICorner", minus).CornerRadius = UDim.new(0, 5)

    local plus = Instance.new("TextButton")
    plus.Size = UDim2.fromOffset(26, 20)
    plus.Position = UDim2.new(1, -30, 0.5, -10)
    plus.BackgroundColor3 = Color3.fromRGB(50, 56, 78)
    plus.Text = "+"
    plus.Font = Enum.Font.GothamBold
    plus.TextSize = 13
    plus.TextColor3 = Color3.new(1, 1, 1)
    plus.Parent = row
    Instance.new("UICorner", plus).CornerRadius = UDim.new(0, 5)

    local function refresh()
        lbl.Text = string.format("%s: %d", labelText, cfg[key])
    end
    refresh()

    minus.Activated:Connect(function()
        cfg[key] = math.clamp(cfg[key] - step, minV, maxV)
        refresh()
    end)
    plus.Activated:Connect(function()
        cfg[key] = math.clamp(cfg[key] + step, minV, maxV)
        refresh()
    end)
end

addToggle("Auto Khiên (Auto Shield)", "autoShield")
addToggle("Auto Bay & Truy Sát (Sky Hunt)", "autoHunt")
addToggle("Noclip Khi Bay (Auto Noclip)", "autoNoclipOnFly")
addToggle("Noclip Tự Do (Always Noclip)", "noclip")
addToggle("Auto Spam Kỹ Năng (No Shield)", "autoSpam")
addToggle("Auto Né Chiêu (Dodge)", "autoDodge")
addToggle("Auto Lướt Né (Dash Dodge)", "autoDashDodge")
addToggle("Auto Vào Đấu Trường (GoArena)", "autoArena")
addToggle("Bỏ Chiêu Lướt / Tầm Gần", "skipDashAndShort")
addToggle("Dùng Slot 4 (Ult)", "useSlot4Ult")
addModeCycle()
addStepper("Khoảng Cách Giữ (Dist)", "orbitDist", 5, 30, 140)
addStepper("Độ Cao Bay (Sky Y)", "skyHeight", 5, 15, 95)
addStepper("Tốc Độ Bay (Fly Speed)", "flySpeed", 8, 45, 160)

-- Minimize & Drag
local minimized = false
MinBtn.Activated:Connect(function()
    minimized = not minimized
    Body.Visible = not minimized
    Main.Size = minimized and UDim2.fromOffset(278, 32) or UDim2.fromOffset(278, 354)
    MinBtn.Text = minimized and "+" or "-"
end)

local dragging, dragStart, startPos = false, nil, nil
trackConn(Header.InputBegan:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = inp.Position
        startPos = Main.Position
    end
end))
trackConn(UserInputService.InputChanged:Connect(function(inp)
    if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
        local d = inp.Position - dragStart
        Main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
end))
trackConn(UserInputService.InputEnded:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end))

local function cleanupAll()
    setShieldWanted(false)
    destroyFlightConstraints()
    restoreCharCollide(LocalPlayer.Character)
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(conns)
    if ScreenGui then
        pcall(function() ScreenGui:Destroy() end)
    end
end

env.__DOOM_VOXEL_CLEANUP = cleanupAll
CloseBtn.Activated:Connect(cleanupAll)
