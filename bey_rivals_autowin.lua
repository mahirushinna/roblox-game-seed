-- Bey Rivals ([🔥] Đối thủ Bey) - Auto Play / Auto Win
-- Hooks BattleInput.sample safely without mutating sim.rng (zero server desync)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

local ENV = (getgenv and getgenv()) or _G
if ENV._BeyAutoWin and type(ENV._BeyAutoWin.cleanup) == "function" then
    pcall(ENV._BeyAutoWin.cleanup)
end

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()
local PlayerScripts = LocalPlayer:WaitForChild("PlayerScripts", 15)

local function safeRequire(inst)
    if not inst then return nil end
    local ok, res = pcall(require, inst)
    return ok and res or nil
end

local BeyFolder = ReplicatedStorage:WaitForChild("Bey", 15)
local Sim = safeRequire(BeyFolder and BeyFolder:WaitForChild("Sim", 10))
local Stadiums = safeRequire(BeyFolder and BeyFolder:WaitForChild("Stadiums", 10))
local TipSkills = safeRequire(BeyFolder and BeyFolder:WaitForChild("TipSkills", 10))
local Abilities = safeRequire(BeyFolder and BeyFolder:WaitForChild("Abilities", 10))
local PartCatalog = safeRequire(BeyFolder and BeyFolder:WaitForChild("PartCatalog", 10))

local BattleController = safeRequire(PlayerScripts and PlayerScripts:WaitForChild("Controllers", 10):WaitForChild("BattleController", 10))
local BattleInput = safeRequire(PlayerScripts and PlayerScripts:WaitForChild("Battle", 10):WaitForChild("BattleInput", 10))
local InputActions = safeRequire(PlayerScripts and PlayerScripts:WaitForChild("Dev", 10):WaitForChild("InputActions", 10))

if not (Sim and Stadiums and BattleController and BattleInput) then
    warn("[BeyAutoWin] Failed to load required Bey Rivals modules.")
    return
end

local Tuning = Sim.Tuning or {}
local SLOT_BITS = (Abilities and Abilities.SLOT_BITS) or { 32, 64, 8 }

local BIT_DASH = 1
local BIT_CA = Tuning.CA_BIT or 2
local BIT_BRACE = 4
local BIT_ULT = SLOT_BITS[3] or 8
local BIT_CLASH = Tuning.CLASH_Q_BIT or 16
local BIT_PRI = SLOT_BITS[1] or 32
local BIT_SEC = SLOT_BITS[2] or 64
local BIT_AWAKEN = Tuning.AWAKEN_BIT or 128

local Config = {
    enabled = true,
    autoLockIn = true,
    perfectRip = true,
    perfectClash = true,
    combatAI = true,
    useSkills = true,
    autoAwaken = true,
    bankMode = "Auto", -- "Auto" (Attack only) | "Always" | "Off"
    playStyle = "Auto", -- "Auto" | "Aggro" | "Defense" | "Stamina"
    statusText = "Waiting for battle..."
}

local Runtime = {
    unloaded = false,
    connections = {},
    origSample = nil,
    lastLaunchToken = nil,
    launchEnteredAt = 0,
    lastTriggerAt = 0,
    lastRipTickFired = -1,
    lastClashNoteTick = -1,
    lastRimTick = -1,
    lastDashAt = 0,
    gui = nil
}

local function unit2(x, z)
    local m = math.sqrt(x * x + z * z)
    if m < 1e-4 then
        return 0, 0, 0
    end
    return x / m, z / m, m
end

local function isEnemy(battle, mySlot, otherSlot, otherBey)
    if otherSlot == mySlot or not otherBey or otherBey.out or not otherBey.launched then
        return false
    end
    if battle.rules and battle.rules.ffa then
        return true
    end
    return ((otherSlot - 1) % 2) ~= ((mySlot - 1) % 2)
end

local function pickTarget(battle, sim, me, scale)
    local bestSlot, bestBey, bestScore = nil, nil, -1e9
    local myTeam = ((me.slot - 1) % 2)
    for slot, b in pairs(sim.beys) do
        if slot ~= me.slot and b and b.launched and not b.out then
            local enemy = (battle.rules and battle.rules.ffa) or (((slot - 1) % 2) ~= myTeam)
            if enemy then
                local dx = b.x - me.x
                local dz = b.z - me.z
                local dist = math.sqrt(dx * dx + dz * dz) / math.max(scale, 0.1)
                local burstRatio = (b.burstMax and b.burstMax > 0) and (b.burst / b.burstMax) or 0
                local score = burstRatio * 3.0 + (1 - math.clamp(b.spin or 1, 0, 1)) * 2.5 - dist * 0.25
                if (b.expT or 0) > 0 or (b.stun or 0) > 0 or (b.gbT or 0) > 0 then
                    score = score + 1.8
                end
                if score > bestScore then
                    bestScore = score
                    bestSlot = slot
                    bestBey = b
                end
            end
        end
    end
    return bestSlot, bestBey
end

local function resolveEffectiveStyle(me, rival)
    if Config.playStyle ~= "Auto" then
        return Config.playStyle
    end
    local typ = me.typ or "Balance"
    if typ == "Balance" then
        if rival then
            if (me.spin or 1) + 0.15 < (rival.spin or 1) then
                return "Aggro"
            elseif rival.typ == "Stamina" then
                return "Aggro"
            elseif rival.typ == "Attack" and (me.spin or 1) > (rival.spin or 1) then
                return "Defense"
            end
        end
        return "Aggro"
    elseif typ == "Attack" then
        return "Aggro"
    elseif typ == "Defense" then
        return "Defense"
    elseif typ == "Stamina" then
        return "Stamina"
    end
    return "Aggro"
end

local function shouldBankLaunch(me)
    if Config.bankMode == "Always" then return true end
    if Config.bankMode == "Off" then return false end
    return me and (me.typ == "Attack" or Config.playStyle == "Aggro")
end

local function findNearestPocketDir(stadium, x, z)
    if not stadium or not stadium.pockets or #stadium.pockets == 0 then
        return unit2(x, z)
    end
    local ang = math.deg(math.atan2(z, x))
    local bestDeg, bestDiff = nil, 999
    for _, deg in ipairs(stadium.pockets) do
        local diff = math.abs((deg - ang + 180) % 360 - 180)
        if diff < bestDiff then
            bestDiff = diff
            bestDeg = deg
        end
    end
    if bestDeg then
        local rad = math.rad(bestDeg)
        return math.cos(rad), math.sin(rad)
    end
    return unit2(x, z)
end

local function detectIncomingAbilityHazard(sim, stadium, me, rival, scale)
    if not rival or (rival.ab or 0) == 0 or not rival.kit then return nil end
    local ab = rival.kit[rival.ab]
    local ph = ab and ab.phases and ab.phases[rival.abPh or 1]
    if not ph then return nil end

    local hx, hz, hr
    local nextPh = ab.phases[(rival.abPh or 1) + 1]
    if ph.zones and ph.zones.at ~= "self" and Abilities and Abilities.zonePoint then
        local idx = math.floor((rival.abT or 0) / ph.zones.every) + 1
        if idx <= ph.zones.n and (idx * ph.zones.every - (rival.abT or 0)) <= 12 then
            local ok, px, pz = pcall(Abilities.zonePoint, rival, me, ph.zones, idx, stadium.bowlRadius)
            if ok and px and pz then
                hx, hz, hr = px, pz, ph.zones.r
            end
        end
    elseif ph.path and ph.path.shape == "track" and (rival.air or 0) > 0 and (rival.air or 0) <= 12 then
        hx = rival.x + rival.vx * rival.air / 30
        hz = rival.z + rival.vz * rival.air / 30
        hr = (nextPh and nextPh.wave and nextPh.wave.r) or 2
    elseif nextPh and nextPh.wave and nextPh.wave.at == "rival" and ((ph.len or 0) - (rival.abT or 0)) <= 14 and (me.air or 0) <= 0 then
        hx, hz, hr = rival.abRx, rival.abRz, nextPh.wave.r
    end

    if not (hx and hz and hr) then return nil end
    local dx = me.x - hx
    local dz = me.z - hz
    local reach = 1.5 * hr * scale + (me.radius or 0.5)
    if dx * dx + dz * dz <= reach * reach then
        local ux, uz = unit2(dx, dz)
        if ux == 0 and uz == 0 then
            ux, uz = unit2(-rival.vz, rival.vx)
            if ux == 0 and uz == 0 then ux = 1 end
        end
        -- Blend escape slightly inward toward arena center so we don't dodge into a pocket
        local cx, cz = unit2(-me.x, -me.z)
        return unit2(ux + cx * 0.45, uz + cz * 0.45)
    end
    return nil
end

local DASH_OFFENSIVE_TIPS = {
    SantasSleigh = 4.5,
    RushDash = 3.2,
    XtremeDash = 4.5,
    AssaultCombo = 3.6,
    SpiralCutter = 4.5,
    TransitionCharge = 4.5
}

local function decideDriverSkill(sim, stadium, me, rival, style, dist, relClosing, rivalApproach, scale)
    if (me.dashCd or 0) > 0 and (me.tipT or 0) <= 0 then
        return false, false
    end
    local tip = me.tip
    if not tip then return false, false end

    if tip == "ModeChange" then
        local wantAtk = (style == "Aggro")
        local wantMode = wantAtk and 1 or 2
        if me.tipM ~= wantMode then
            return true, false
        end
        return false, false
    end

    local offRange = DASH_OFFENSIVE_TIPS[tip]
    if offRange then
        if dist < offRange * scale and relClosing > -2 * scale then
            return true, true
        end
        return false, false
    end

    if tip == "QuakeSlam" then
        return dist >= 1.0 * scale and dist <= 4.0 * scale, true
    elseif tip == "RailRebound" then
        return dist >= 2.8 * scale and dist <= 9.5 * scale and rivalApproach < 6 * scale, false
    elseif tip == "WindRelease" then
        return dist < 2.4 * scale and rivalApproach > 3 * scale, false
    elseif tip == "ZenBreath" then
        if (me.tipT or 0) > 0 then
            return dist > 3.0 * scale and rivalApproach < 4 * scale, false
        end
        return (me.spin or 1) < 0.78 and dist > 4.5 * scale and rivalApproach < 2.5 * scale, false
    elseif tip == "FreeSpin" then
        return (dist > 3.2 * scale and (me.spin or 1) < 0.85) or (rivalApproach > 6 * scale and dist < 2.8 * scale), false
    elseif tip == "Updraft" then
        return dist > 3.2 * scale or (me.spin or 1) < 0.65, false
    elseif tip == "GyroLock" or tip == "BiteRoot" or tip == "IronWall" or tip == "Equalizer" or tip == "OrbitShield" then
        return dist < 3.0 * scale and rivalApproach > 3.5 * scale, false
    elseif tip == "PhantomStep" or tip == "CounterPress" or tip == "MergeCounter" then
        return dist < 3.2 * scale and rivalApproach > 4.5 * scale, false
    elseif tip == "ScrapeCharge" then
        if (me.tipT or 0) > 0 then
            return (me.tipC or 0) < 0.92 and dist > 1.8 * scale, (me.tipC or 0) >= 0.92
        end
        return dist >= 2.8 * scale and dist <= 8.5 * scale and rivalApproach < 5 * scale, false
    elseif tip == "WallBank" then
        local r = math.sqrt(me.x * me.x + me.z * me.z)
        return r > 0.45 * stadium.bowlRadius and dist > 2.8 * scale, false
    elseif tip == "Ricochet" then
        return (dist < 3.0 * scale and rivalApproach > 5 * scale) or (dist > 4.0 * scale and dist < 11 * scale), false
    elseif tip == "NothingBreak" then
        return (me.spin or 1) < (rival.spin or 1) and dist > 2.5 * scale and dist < 8 * scale, false
    end

    return false, false
end

local function checkAbilityCondition(stadium, me, rival, cond, dist, aimX, aimZ, scale)
    local when = cond.when
    local minR = (cond.min or 0) * scale
    local maxR = (cond.max or 99) * scale
    if when == "close" then
        return dist >= minR and dist <= maxR
    elseif when == "centred" then
        local r = math.sqrt(me.x * me.x + me.z * me.z)
        return r <= maxR
    elseif when == "always" then
        if dist < minR or dist > maxR then return false end
        return (me.air or 0) <= 0
    elseif when == "facing" then
        if dist < minR or dist > maxR then return false end
        local spd = math.sqrt(me.vx * me.vx + me.vz * me.vz)
        return spd < scale or (me.vx * aimX + me.vz * aimZ) > spd * 0.65
    elseif when == "incoming" then
        local rsp = math.sqrt(rival.vx * rival.vx + rival.vz * rival.vz)
        return rsp > scale * 5 and dist < maxR and ((rival.vx * (me.x - rival.x) + rival.vz * (me.z - rival.z)) / (rsp * math.max(dist, 0.001))) > 0.72
    elseif when == "lowSpin" then
        return (me.spin or 1) < (cond.min or 0.45)
    elseif when == "behind" then
        return (me.spin or 1) + 0.08 < (rival.spin or 1)
    elseif when == "ahead" then
        return (me.spin or 1) > (rival.spin or 1) + 0.08
    elseif when == "knockout" then
        local rr = math.sqrt(rival.x * rival.x + rival.z * rival.z)
        return rr > 0.65 * stadium.bowlRadius
    elseif when == "rivalMove" then
        return (rival.ab or 0) ~= 0 and dist < maxR
    end
    return dist >= minR and dist <= maxR
end

local function decideAbility(sim, stadium, me, rival, dist, aimX, aimZ, scale)
    if not Config.useSkills or not Sim.canUse or not me.kit then
        return 0, false
    end
    if (rival.air or 0) > 4 or (rival.down or 0) > 0 then
        return 0, false -- don't whiff abilities while opponent is unreachable in air
    end

    for _, slot in ipairs({ 3, 2, 1 }) do
        local ab = me.kit[slot]
        if ab and Sim.canUse(sim, me, slot) then
            local canFire = false
            if slot == 3 then
                -- Only fire Ultimate inside reliable range so we don't waste 60% Ult meter on a whiff
                canFire = dist <= 5.5 * scale
            end
            if not canFire and ab.ai then
                for _, cond in ipairs(ab.ai) do
                    if checkAbilityCondition(stadium, me, rival, cond, dist, aimX, aimZ, scale) then
                        canFire = true
                        break
                    end
                end
            elseif not canFire and not ab.ai then
                canFire = dist <= 4.5 * scale
            end
            if canFire then
                local lunge = ab.phases and ab.phases[1] and ab.phases[1].lunge
                return SLOT_BITS[slot] or 0, (lunge ~= nil and lunge.aim == "stick")
            end
        end
    end
    return 0, false
end

local function computeAutoInput(battle, round, sim)
    local mySlot = battle.mySlot
    local me = sim and sim.beys and sim.beys[mySlot]
    if not sim or not me or me.out then
        return nil
    end

    local nextTick = sim.tick + 1
    local sx, sz, b, t = 0, 0, 0, 0

    -- 1) Perfect Rip Timing (3 beats + RIP_TICK)
    if me.ripTick == 0 and (me.aimS or 0) > 0 and Config.perfectRip then
        local ripTick = Tuning.RIP_TICK or 168
        local ripBeat = Tuning.RIP_BEAT or 42
        local beatStart = ripTick - 3 * ripBeat
        local isBeatTick = (nextTick == beatStart)
            or (nextTick == beatStart + ripBeat)
            or (nextTick == beatStart + 2 * ripBeat)
            or (nextTick == ripTick)

        if isBeatTick and Runtime.lastRipTickFired ~= nextTick and bit32.band(me.prevB or 0, BIT_CLASH) == 0 then
            Runtime.lastRipTickFired = nextTick
            b = bit32.bor(b, BIT_CLASH)
            if nextTick == ripTick and shouldBankLaunch(me) then
                b = bit32.bor(b, BIT_BRACE)
            end
            Config.statusText = (nextTick == ripTick) and "PERFECT RIP!" or ("Beat " .. tostring(math.floor((nextTick - beatStart) / ripBeat) + 1))
        elseif nextTick == ripTick and shouldBankLaunch(me) then
            b = bit32.bor(b, BIT_BRACE)
        end
        return { sx = 0, sz = 0, b = b, t = 0 }
    end

    if not me.launched then
        return nil
    end

    -- 2) Rim Save (if enabled by stadium/rules)
    if (me.rimT or 0) > 0 and (me.rimT >= (Tuning.RIM_CALL or 48)) and Runtime.lastRimTick ~= nextTick then
        Runtime.lastRimTick = nextTick
        b = bit32.bor(b, BIT_CLASH)
        Config.statusText = "RIM SAVE!"
        local rrx, rrz = unit2(me.x, me.z)
        return { sx = -rrx, sz = -rrz, b = b, t = 0 }
    end

    -- 3) 100% Perfect Clash Dial
    if sim.clash == 2 and (sim.clashA == mySlot or sim.clashB == mySlot or sim.clashAsA == mySlot or sim.clashAsB == mySlot) then
        if Config.perfectClash and Sim.clashNote and Sim.clashGrade then
            local notes = Tuning.CLASH_NOTES or 5
            for i = 1, notes do
                if Sim.clashGrade(me, i) == 0 then
                    local noteTick = Sim.clashNote(sim, i)
                    if nextTick >= noteTick and nextTick <= noteTick + 2 and Runtime.lastClashNoteTick ~= noteTick and bit32.band(me.prevB or 0, BIT_CLASH) == 0 then
                        Runtime.lastClashNoteTick = noteTick
                        b = bit32.bor(b, BIT_CLASH)
                        Config.statusText = string.format("CLASH PERFECT %d/%d", i, notes)
                    end
                    break
                end
            end
        end
        return { sx = 0, sz = 0, b = b, t = 0 }
    end

    if not Config.combatAI then
        return nil
    end

    -- 4) Live Combat Brain
    local stadium = Stadiums.get(sim.stadium)
    local scale = stadium.bowlRadius / 7.56
    local rivalSlot, rival = pickTarget(battle, sim, me, scale)
    if not rival then
        local cx, cz = unit2(-me.x, -me.z)
        Config.statusText = "Center Hold"
        return { sx = cx * 0.4, sz = cz * 0.4, b = 0, t = 0 }
    end

    t = math.clamp(rivalSlot, 0, 7)

    local rx, rz, r = unit2(me.x, me.z)
    if r < 1e-4 then rx, rz = 1, 0 end

    local toRivX, toRivZ, dist = unit2(rival.x - me.x, rival.z - me.z)
    local lead = math.clamp(dist / (scale * 18), 0, 0.35)
    local aimX, aimZ = unit2(rival.x + rival.vx * lead - me.x, rival.z + rival.vz * lead - me.z)
    if aimX == 0 and aimZ == 0 then
        aimX, aimZ = toRivX, toRivZ
    end

    local style = resolveEffectiveStyle(me, rival)
    local meSpd = math.sqrt(me.vx * me.vx + me.vz * me.vz)
    local rivSpd = math.sqrt(rival.vx * rival.vx + rival.vz * rival.vz)
    local relClosing = (dist > 0.001) and (((me.vx - rival.vx) * (rival.x - me.x) + (me.vz - rival.vz) * (rival.z - me.z)) / dist) or 0
    local rivalApproach = (dist > 0.001) and (((rival.vx) * (me.x - rival.x) + (rival.vz) * (me.z - rival.z)) / dist) or 0
    local tti = (dist - (me.radius or 0.5) - (rival.radius or 0.5)) / math.max(relClosing, 0.001)

    local tanDir = (math.abs(me.vx * -rz + me.vz * rx) > scale) and ((me.vx * -rz + me.vz * rx) > 0 and 1 or -1) or (-(me.spinDir or 1))
    local tanX, tanZ = -rz * tanDir, rx * tanDir

    -- A. Movement Decision
    if style == "Aggro" then
        if me.onRidge then
            local inwardDot = aimX * (-rx) + aimZ * (-rz)
            local pockX, pockZ = findNearestPocketDir(stadium, rival.x, rival.z)
            local pocketShot = (aimX * pockX + aimZ * pockZ) > 0.45
            local minCharge = pocketShot and 0.78 or 0.96
            if (me.ridge or 0) >= minCharge and inwardDot > (Tuning.RUSH_DOT or 0.35) + 0.05 then
                -- Steer just slightly behind rival toward pocket if possible for ring-out
                sx, sz = unit2(aimX + pockX * 0.2, aimZ + pockZ * 0.2)
                Config.statusText = "RAIL RUSH!"
            else
                sx, sz = tanX, tanZ
                Config.statusText = string.format("Rail Ride %.0f%%", (me.ridge or 0) * 100)
            end
        elseif dist < 3.4 * scale and ((rival.expT or 0) > 0 or (rival.stun or 0) > 0 or (rival.gbT or 0) > 0 or (me.smashC or 0) >= (Tuning.SMASH_CHARGE or 0.35)) then
            sx, sz = aimX, aimZ
            Config.statusText = ((me.smashC or 0) >= (Tuning.SMASH_CHARGE or 0.35)) and "SMASH STRIKE!" or "Punishing Rival"
        elseif (me.spin or 1) < 0.35 or (rival.typ == "Stamina" and (rival.spin or 1) < 0.45) then
            sx, sz = aimX, aimZ
            Config.statusText = "Direct Rush"
        else
            -- Ride out onto the rail to build speed + Smash + Rail Charge
            local radialBias = math.clamp((stadium.ridgeRadius - r) * 0.55 / scale, -0.5, 1.0)
            sx, sz = unit2(tanX + rx * radialBias, tanZ + rz * radialBias)
            Config.statusText = "Orbiting to Rail"
        end
    elseif style == "Defense" then
        local orbitR = (Tuning.DEF_ORBIT or 0.08) * stadium.bowlRadius
        local pull = math.clamp((orbitR - r) * 1.4 / scale, -1, 1)
        sx, sz = unit2(tanX * 0.7 + rx * pull, tanZ * 0.7 + rz * pull)
        if (rival.expT or 0) > 0 or (rival.stun or 0) > 0 or (rival.typ ~= "Attack" and (me.spin or 1) < (rival.spin or 1) + 0.15) then
            sx, sz = unit2(sx * 0.3 + aimX * 0.7, sz * 0.3 + aimZ * 0.7)
            Config.statusText = "Defense Counter"
        else
            Config.statusText = "Defense Guard Center"
        end
    else -- Stamina
        local orbitR = (Tuning.STA_ORBIT or 0.15) * stadium.bowlRadius
        local pull = math.clamp((orbitR - r) * 1.4 / scale, -1, 1)
        sx, sz = unit2(tanX * 0.8 + rx * pull, tanZ * 0.8 + rz * pull)
        if rivalApproach > scale * 5.5 and dist < scale * 6.5 and rivSpd > 0.001 then
            local side = ((rival.vx * (me.z - rival.z) - rival.vz * (me.x - rival.x)) > 0) and 1 or -1
            sx, sz = unit2(-rival.vz / rivSpd * side - rx * 0.25, rival.vx / rivSpd * side - rz * 0.25)
            Config.statusText = "Evading Striker"
        elseif (rival.expT or 0) > 0 and dist < scale * 4.5 then
            sx, sz = aimX, aimZ
            Config.statusText = "Punishing Whiff"
        else
            Config.statusText = "Stamina Outlast"
        end
    end

    -- B. Handle ongoing multi-phase / held ability
    local activeAb = (me.ab or 0) ~= 0 and me.kit and me.kit[me.ab]
    local activePh = activeAb and activeAb.phases and activeAb.phases[me.abPh or 1]
    if activePh then
        if activePh.release == "hold" then
            if dist > 2.2 * scale then
                b = bit32.bor(b, SLOT_BITS[me.ab] or 0)
            end
        elseif activePh.release == "press" and (aimX * (-rx) + aimZ * (-rz)) > 0.45 then
            b = bit32.bor(b, SLOT_BITS[me.ab] or 0)
            sx, sz = aimX, aimZ
        end
    else
        -- C. Choose New Ability
        local abBit, wantsStick = decideAbility(sim, stadium, me, rival, dist, aimX, aimZ, scale)
        if abBit ~= 0 then
            b = bit32.bor(b, abBit)
            if wantsStick then
                sx, sz = aimX, aimZ
            end
        end
    end

    -- D. Driver Skill & Ability Hazard Dodge
    local hazX, hazZ = detectIncomingAbilityHazard(sim, stadium, me, rival, scale)
    if hazX then
        sx, sz = hazX, hazZ
        if (me.dashCd or 0) <= 0 and bit32.band(me.prevB or 0, BIT_DASH) == 0 then
            b = bit32.bor(b, BIT_DASH)
            Config.statusText = "JUST DODGE HAZARD!"
        end
    elseif Config.useSkills then
        local useDash, useAim = decideDriverSkill(sim, stadium, me, rival, style, dist, relClosing, rivalApproach, scale)
        if useDash and (bit32.band(me.prevB or 0, BIT_DASH) == 0 or (me.tipT or 0) > 0) then
            b = bit32.bor(b, BIT_DASH)
            if useAim then
                sx, sz = aimX, aimZ
            end
        end
    end

    -- E. Auto Counter Attack right after Perfect Guard
    if (me.caT or 0) > 0 and dist < 5.0 * scale and bit32.band(me.prevB or 0, BIT_CA) == 0 then
        b = bit32.bor(b, BIT_CA)
        sx, sz = aimX, aimZ
        Config.statusText = "COUNTER ATTACK!"
    end

    -- F. Auto Perfect Guard + Yaw (1.4x dmg) + Emergency Dodge
    local prevBrace = bit32.band(me.prevB or 0, BIT_BRACE) ~= 0
    local canGuard = (me.guardN or 0) > 0 and (me.guard or 0) <= 0 and (me.gbT or 0) <= 0 and (me.air or 0) <= 0 and not me.brace and not prevBrace
    local rivalThreat = ((rival.ab or 0) ~= 0) or ((rival.rush or 0) > 0) or ((rival.smashC or 0) >= (Tuning.SMASH_CHARGE or 0.35)) or (rivalApproach > meSpd + 1.5 * scale)
    local weAreStriking = meSpd >= 6.0 * scale and (me.vx * aimX + me.vz * aimZ) / math.max(meSpd, 0.001) >= 0.78 and style ~= "Stamina"

    if relClosing >= 5.5 * scale and dist < 4.5 * scale then
        if rivalThreat and tti <= 0.22 then
            if canGuard then
                b = bit32.bor(b, BIT_BRACE)
                Config.statusText = "PERFECT GUARD!"
            elseif (me.dashCd or 0) <= 0 and bit32.band(me.prevB or 0, BIT_DASH) == 0 and tti <= 0.16 and (me.tip == "PhantomStep" or style == "Stamina") then
                b = bit32.bor(b, BIT_DASH)
                sx, sz = unit2(-toRivZ, toRivX)
                Config.statusText = "JUST DODGE!"
            end
        elseif weAreStriking and canGuard and tti <= 0.11 then
            b = bit32.bor(b, BIT_BRACE)
            Config.statusText = "YAW (1.4x HIT)!"
        end
    elseif me.typ == "Stamina" and dist <= ((me.radius or 0.5) + (rival.radius or 0.5)) * 1.25 and (me.gbT or 0) <= 0 and (rival.shoveT or 0) < 0.45 and (me.spin or 1) < 0.92 then
        -- Hold brace momentarily while pressed together for Stamina Siphon spin drain
        b = bit32.bor(b, BIT_BRACE)
    end

    -- G. Auto Awaken
    if Config.autoAwaken and (me.awoke or 0) == 0 and (me.awakeM or 0) >= 1 and (me.air or 0) <= 0 and bit32.band(me.prevB or 0, BIT_AWAKEN) == 0 then
        if dist < 6.0 * scale or (me.teeter or 0) > 0 or (me.spin or 1) < 0.55 or (me.burstMax and me.burst >= me.burstMax * 0.45) then
            b = bit32.bor(b, BIT_AWAKEN)
            Config.statusText = "AWAKENING!"
        end
    end

    -- H. Rim & Pocket Safety Override (prevents accidental self ring-outs)
    local projX = me.x + me.vx * 0.32
    local projZ = me.z + me.vz * 0.32
    local projR = math.sqrt(projX * projX + projZ * projZ)
    local outVel = me.vx * rx + me.vz * rz
    if (me.lip or 0) > 0 or (projR > stadium.bowlRadius * 0.88 and outVel > scale * 2.0 and Stadiums.inPocket and Stadiums.inPocket(stadium, math.deg(math.atan2(projZ, projX)), -4)) then
        sx, sz = -rx, -rz
        b = bit32.band(b, bit32.bnot(bit32.bor(BIT_DASH, BIT_PRI, BIT_SEC)))
        Config.statusText = "POCKET SAVE!"
    end

    return { sx = sx, sz = sz, b = b, t = t }
end

-- Hook BattleInput.sample cleanly
Runtime.origSample = BattleInput.sample
BattleInput.sample = function(origin)
    local human = Runtime.origSample(origin)
    if Runtime.unloaded or not Config.enabled then
        return human
    end
    local ok, battle = pcall(BattleController.DirBattle)
    if not ok or not battle or battle.watch or battle.replay then
        return human
    end
    local round = battle.round
    if not round or round.phase ~= "Battle" or not round.sim or round.sim.done then
        return human
    end
    local okAI, out = pcall(computeAutoInput, battle, round, round.sim)
    if okAI and out then
        return out
    end
    return human
end

-- Auto Launch Lock-in Watcher (runs cleanly on Heartbeat outside Sim.step)
table.insert(Runtime.connections, RunService.Heartbeat:Connect(function()
    if Runtime.unloaded then return end
    local ok, battle = pcall(BattleController.DirBattle)
    if not ok or not battle then
        Runtime.lastLaunchToken = nil
        return
    end
    local round = battle.round
    if not round then return end

    if round.phase == "Launch" and Config.enabled and Config.autoLockIn and not battle.watch and not battle.ready then
        if Runtime.lastLaunchToken ~= (tostring(battle.token) .. "_" .. tostring(round.no or 1)) then
            Runtime.lastLaunchToken = tostring(battle.token) .. "_" .. tostring(round.no or 1)
            Runtime.launchEnteredAt = os.clock()
            Runtime.lastRipTickFired = -1
            Runtime.lastClashNoteTick = -1
            Runtime.lastRimTick = -1
        end
        local elapsed = os.clock() - Runtime.launchEnteredAt
        if elapsed >= 0.45 and (os.clock() - Runtime.lastTriggerAt) >= 0.35 then
            Runtime.lastTriggerAt = os.clock()
            if battle.tilting and type(BattleController.setAngle) == "function" then
                pcall(BattleController.setAngle, battle)
                Config.statusText = "Angle Set..."
            else
                -- Position aim spot sensibly before locking in READY
                local cfg = battle.configs and battle.configs[battle.mySlot]
                local bowlR = battle.stadium and battle.stadium.bowlRadius or 7.56
                local nSlots = 0
                for _ in pairs(battle.configs or {}) do nSlots = nSlots + 1 end
                if nSlots == 0 then nSlots = 2 end
                local standAng = Stadiums.standAngle and Stadiums.standAngle(battle.mySlot, nSlots) or 0
                local layerTyp = (PartCatalog and cfg and cfg.combo and cfg.combo.layer and PartCatalog.layer) and (PartCatalog.layer(cfg.combo.layer) or {}).type or "Balance"
                local isAggro = (Config.playStyle == "Aggro") or (Config.playStyle == "Auto" and layerTyp == "Attack")
                if battle.aim then
                    local distRatio = shouldBankLaunch({ typ = isAggro and "Attack" or "Balance" }) and 0.72 or 0.42
                    battle.aim = Vector2.new(math.cos(standAng), math.sin(standAng)) * (bowlR * distRatio)
                end
                if InputActions and InputActions.trigger then
                    pcall(InputActions.trigger, "Rip", Enum.UserInputState.Begin)
                    Config.statusText = "Locked In (Ready)!"
                end
            end
        end
    end
end))

-- Compact Mobile/PC Floating HUD
local function buildUI()
    local parent
    pcall(function() parent = gethui and gethui() end)
    if not parent then
        pcall(function() parent = CoreGui end)
    end
    if not parent then
        parent = LocalPlayer:WaitForChild("PlayerGui")
    end

    local sg = Instance.new("ScreenGui")
    sg.Name = "BeyAutoWinHUD"
    sg.ResetOnSpawn = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.Parent = parent
    Runtime.gui = sg

    local main = Instance.new("Frame")
    main.Size = UDim2.fromOffset(230, 224)
    main.Position = UDim2.new(1, -244, 0.22, 0)
    main.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
    main.BackgroundTransparency = 0.08
    main.BorderSizePixel = 0
    main.Parent = sg
    Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)
    local stroke = Instance.new("UIStroke", main)
    stroke.Color = Color3.fromRGB(70, 145, 255)
    stroke.Thickness = 1.5

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 30)
    header.BackgroundColor3 = Color3.fromRGB(24, 30, 44)
    header.BorderSizePixel = 0
    header.Parent = main
    Instance.new("UICorner", header).CornerRadius = UDim.new(0, 10)

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -56, 1, 0)
    title.Position = UDim2.fromOffset(10, 0)
    title.BackgroundTransparency = 1
    title.Text = "Bey AutoWin v1.0"
    title.Font = Enum.Font.GothamBold
    title.TextSize = 13
    title.TextColor3 = Color3.fromRGB(235, 242, 255)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = header

    local minBtn = Instance.new("TextButton")
    minBtn.Size = UDim2.fromOffset(22, 22)
    minBtn.Position = UDim2.new(1, -50, 0, 4)
    minBtn.BackgroundColor3 = Color3.fromRGB(48, 56, 78)
    minBtn.Text = "-"
    minBtn.Font = Enum.Font.GothamBold
    minBtn.TextSize = 14
    minBtn.TextColor3 = Color3.new(1, 1, 1)
    minBtn.Parent = header
    Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.fromOffset(22, 22)
    closeBtn.Position = UDim2.new(1, -25, 0, 4)
    closeBtn.BackgroundColor3 = Color3.fromRGB(190, 55, 65)
    closeBtn.Text = "X"
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.TextSize = 12
    closeBtn.TextColor3 = Color3.new(1, 1, 1)
    closeBtn.Parent = header
    Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

    local body = Instance.new("Frame")
    body.Size = UDim2.new(1, -12, 1, -36)
    body.Position = UDim2.fromOffset(6, 33)
    body.BackgroundTransparency = 1
    body.Parent = main

    local statusLbl = Instance.new("TextLabel")
    statusLbl.Size = UDim2.new(1, 0, 0, 32)
    statusLbl.BackgroundColor3 = Color3.fromRGB(11, 14, 22)
    statusLbl.Text = "Waiting for battle..."
    statusLbl.Font = Enum.Font.Code
    statusLbl.TextSize = 11
    statusLbl.TextWrapped = true
    statusLbl.TextColor3 = Color3.fromRGB(130, 230, 170)
    statusLbl.Parent = body
    Instance.new("UICorner", statusLbl).CornerRadius = UDim.new(0, 6)

    local grid = Instance.new("Frame")
    grid.Size = UDim2.new(1, 0, 1, -38)
    grid.Position = UDim2.fromOffset(0, 36)
    grid.BackgroundTransparency = 1
    grid.Parent = body

    local layout = Instance.new("UIGridLayout")
    layout.CellSize = UDim2.new(0.485, 0, 0, 28)
    layout.CellPadding = UDim2.new(0.03, 0, 0, 6)
    layout.Parent = grid

    local function addToggle(labelText, getVal, onClick)
        local btn = Instance.new("TextButton")
        btn.Font = Enum.Font.GothamSemibold
        btn.TextSize = 11
        btn.TextColor3 = Color3.new(1, 1, 1)
        btn.Parent = grid
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
        local function refresh()
            local v = getVal()
            if type(v) == "boolean" then
                btn.Text = labelText .. (v and ": ON" or ": OFF")
                btn.BackgroundColor3 = v and Color3.fromRGB(36, 135, 92) or Color3.fromRGB(52, 58, 72)
            else
                btn.Text = labelText .. ": " .. tostring(v)
                btn.BackgroundColor3 = Color3.fromRGB(52, 92, 165)
            end
        end
        btn.MouseButton1Click:Connect(function()
            onClick()
            refresh()
        end)
        refresh()
    end

    addToggle("AutoPlay", function() return Config.enabled end, function()
        Config.enabled = not Config.enabled
        Config.statusText = Config.enabled and "AutoPlay Resumed" or "Manual Control"
    end)
    addToggle("AutoReady", function() return Config.autoLockIn end, function()
        Config.autoLockIn = not Config.autoLockIn
    end)
    addToggle("PerfRip", function() return Config.perfectRip end, function()
        Config.perfectRip = not Config.perfectRip
    end)
    addToggle("PerfClash", function() return Config.perfectClash end, function()
        Config.perfectClash = not Config.perfectClash
    end)
    addToggle("Skills/Ult", function() return Config.useSkills end, function()
        Config.useSkills = not Config.useSkills
    end)
    addToggle("Awaken", function() return Config.autoAwaken end, function()
        Config.autoAwaken = not Config.autoAwaken
    end)
    addToggle("Bank", function() return Config.bankMode end, function()
        local order = { "Auto", "Always", "Off" }
        local idx = table.find(order, Config.bankMode) or 1
        Config.bankMode = order[(idx % #order) + 1]
    end)
    addToggle("Style", function() return Config.playStyle end, function()
        local order = { "Auto", "Aggro", "Defense", "Stamina" }
        local idx = table.find(order, Config.playStyle) or 1
        Config.playStyle = order[(idx % #order) + 1]
    end)

    -- Dragging
    local dragging, dragInput, dragStart, startPos
    header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    header.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)
    table.insert(Runtime.connections, UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging then
            local delta = input.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))

    local minimized = false
    minBtn.MouseButton1Click:Connect(function()
        minimized = not minimized
        body.Visible = not minimized
        main.Size = minimized and UDim2.fromOffset(230, 30) or UDim2.fromOffset(230, 224)
        minBtn.Text = minimized and "+" or "-"
    end)

    closeBtn.MouseButton1Click:Connect(function()
        if ENV._BeyAutoWin and ENV._BeyAutoWin.cleanup then
            ENV._BeyAutoWin.cleanup()
        end
    end)

    -- Live HUD refresher
    table.insert(Runtime.connections, RunService.RenderStepped:Connect(function()
        if Runtime.unloaded then return end
        local ok, battle = pcall(BattleController.DirBattle)
        if ok and battle and battle.round and battle.round.sim and battle.round.sim.beys then
            local sim = battle.round.sim
            local me = sim.beys[battle.mySlot]
            if me then
                local sp = math.floor((me.spin or 0) * 100)
                local br = (me.burstMax and me.burstMax > 0) and math.floor((me.burst or 0) / me.burstMax * 100) or 0
                local ul = math.floor((me.special or 0) * 100)
                statusLbl.Text = string.format("%s | S:%d%% B:%d%% U:%d%%", Config.statusText, sp, br, ul)
                return
            end
        end
        statusLbl.Text = Config.statusText
    end))
end

local function cleanup()
    if Runtime.unloaded then return end
    Runtime.unloaded = true
    if Runtime.origSample and BattleInput then
        BattleInput.sample = Runtime.origSample
    end
    for _, c in ipairs(Runtime.connections) do
        pcall(function() c:Disconnect() end)
    end
    table.clear(Runtime.connections)
    if Runtime.gui then
        pcall(function() Runtime.gui:Destroy() end)
        Runtime.gui = nil
    end
end

ENV._BeyAutoWin = {
    cleanup = cleanup,
    config = Config
}

buildUI()
print("[BeyAutoWin] Loaded cleanly.")
