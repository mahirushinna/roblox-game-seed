-- Blox Fruits Boss Notifier & Discord Webhook + JobId Joiner
-- Verified against Blox Fruits Sea 3 dump:
--   * Boss models live in Workspace.Enemies, Workspace.SeaBeasts, and ReplicatedStorage
--     (NPCStreaming temporarily reparents out-of-range models to ReplicatedStorage).
--   * BossBar identifies bosses via Attributes ("RaidBoss" / "IsBoss") and ignores "SegmentOf".
--   * Health may be on Humanoid, FakeHumanoid, or Health (Int/Number/ConstrainedValue).
-- Pure client observer + HTTP webhook + TeleportService (no risky hooks or movement exploits).

local VERSION = "1.0"
local CONFIG_FILE = "bf_boss_notify_cfg.json"
local VISITED_FILE = "bf_boss_visited_jobs.json"
local RAW_SCRIPT_URL = "https://raw.githubusercontent.com/mahirushinna/roblox-game-seed/master/bf_boss_notify.lua"

if type(_G.__BF_BOSS_NOTIFY_CLEANUP) == "function" then
    pcall(_G.__BF_BOSS_NOTIFY_CLEANUP)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    task.wait(0.1)
    LocalPlayer = Players.LocalPlayer
end

local RARE_BOSSES = {
    ["rip_indra"] = true,
    ["rip_indra true form"] = true,
    ["dough king"] = true,
    ["cake prince"] = true,
    ["soul reaper"] = true,
    ["tyrant of the skies"] = true,
    ["leviathan"] = true,
    ["darkbeard"] = true,
    ["cursed captain"] = true,
    ["order"] = true,
    ["greybeard"] = true,
    ["longma"] = true,
    ["core"] = true,
    ["don swan"] = true,
    ["diablo"] = true,
    ["deandre"] = true,
    ["urban"] = true,
}

local ALL_KNOWN_BOSSES = {
    ["the gorilla king"] = true,
    ["bobby"] = true,
    ["yeti"] = true,
    ["mob leader"] = true,
    ["vice admiral"] = true,
    ["warden"] = true,
    ["chief warden"] = true,
    ["swan"] = true,
    ["magma admiral"] = true,
    ["fishman lord"] = true,
    ["wysper"] = true,
    ["thunder god"] = true,
    ["cyborg"] = true,
    ["the saw"] = true,
    ["diamond"] = true,
    ["jeremy"] = true,
    ["fajita"] = true,
    ["smoke admiral"] = true,
    ["awakened ice admiral"] = true,
    ["tide keeper"] = true,
    ["stone"] = true,
    ["island empress"] = true,
    ["kilo admiral"] = true,
    ["captain elephant"] = true,
    ["beautiful pirate"] = true,
    ["cake queen"] = true,
    ["hydra leader"] = true,
}
for k, v in pairs(RARE_BOSSES) do
    ALL_KNOWN_BOSSES[k] = v
end

local Config = {
    webhookUrl = "",
    filterMode = "rare", -- "rare" | "all" | "custom"
    customFilter = "rip_indra, Dough King, Tyrant, Soul Reaper, Leviathan",
    autoHop = false,
    stopOnFound = true,
    hopWaitSec = 7,
    discordEnabled = true,
    toastEnabled = true,
}

local State = {
    running = true,
    connections = {},
    notified = {},
    activeBosses = {},
    sentCount = 0,
    hopStatus = "Idle",
    hoppingNow = false,
    lastFoundText = "Chua thay boss phu hop",
    lastJobId = tostring(game.JobId or ""),
    lastBossName = "",
}

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function safeCall(fn, ...)
    local ok, res = pcall(fn, ...)
    if ok then return res end
    return nil
end

local function getRequestFn()
    if type(request) == "function" then return request end
    if type(http_request) == "function" then return http_request end
    if type(syn) == "table" and type(syn.request) == "function" then return syn.request end
    if type(http) == "table" and type(http.request) == "function" then return http.request end
    return nil
end

local function saveConfig()
    if type(writefile) ~= "function" then return false end
    local ok, encoded = pcall(function()
        return HttpService:JSONEncode(Config)
    end)
    if not ok or not encoded then return false end
    return pcall(writefile, CONFIG_FILE, encoded)
end

local function loadConfig()
    if type(readfile) ~= "function" then return end
    if type(isfile) == "function" and not safeCall(isfile, CONFIG_FILE) then return end
    local raw = safeCall(readfile, CONFIG_FILE)
    if type(raw) ~= "string" or #raw == 0 then return end
    local ok, parsed = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if ok and type(parsed) == "table" then
        for k, v in pairs(parsed) do
            if Config[k] ~= nil and type(v) == type(Config[k]) then
                Config[k] = v
            end
        end
    end
end

local function loadVisitedJobs()
    if type(readfile) ~= "function" then return {} end
    if type(isfile) == "function" and not safeCall(isfile, VISITED_FILE) then return {} end
    local raw = safeCall(readfile, VISITED_FILE)
    if type(raw) ~= "string" or #raw == 0 then return {} end
    local ok, tbl = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if ok and type(tbl) == "table" then
        return tbl
    end
    return {}
end

local function markVisitedJob(jobId)
    if type(writefile) ~= "function" or not jobId or jobId == "" then return end
    local visited = loadVisitedJobs()
    local now = os.time()
    local cleaned = {}
    for id, ts in pairs(visited) do
        if type(ts) == "number" and (now - ts) < 1800 then
            cleaned[id] = ts
        end
    end
    cleaned[tostring(jobId)] = now
    local ok, encoded = pcall(function()
        return HttpService:JSONEncode(cleaned)
    end)
    if ok and encoded then
        pcall(writefile, VISITED_FILE, encoded)
    end
end

local function formatId(n)
    local num = tonumber(n)
    if num then
        return string.format("%.0f", num)
    end
    return tostring(n or "")
end

local function getSeaName(placeId)
    local pid = tonumber(placeId) or 0
    if pid == 2753915549 then return "Sea 1" end
    if pid == 4442272183 then return "Sea 2" end
    if pid == 7449423635 or pid == 100117331123089 then return "Sea 3" end
    return "Sea (" .. formatId(pid) .. ")"
end

local function formatNum(n)
    local num = math.floor(tonumber(n) or 0)
    local str = tostring(num)
    while true do
        local nextStr, k = str:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        str = nextStr
        if k == 0 then break end
    end
    return str
end

local function getModelHealth(model)
    local hum = model:FindFirstChild("FakeHumanoid")
        or model:FindFirstChildWhichIsA("Humanoid")
        or model:FindFirstChild("Health")
    if not hum then return nil, nil end
    if hum:IsA("Humanoid") then
        return hum.Health, hum.MaxHealth
    end
    local okVal, val = pcall(function() return hum.Value end)
    if not okVal or type(val) ~= "number" then return nil, nil end
    local maxVal = safeCall(function() return hum.MaxValue end) or model:GetAttribute("MaxHealth") or val
    return val, maxVal
end

local function isBossModel(model)
    if not model or not model:IsA("Model") then return false, false end
    if model:FindFirstChild("SegmentOf") then return false, false end
    local okPlayers, isPlr = pcall(function()
        return Players:GetPlayerFromCharacter(model) ~= nil
    end)
    if okPlayers and isPlr then return false, false end

    local isRaidAttr = model:GetAttribute("RaidBoss") == true
    local isBossAttr = model:GetAttribute("IsBoss") == true
    local low = string.lower(model.Name or "")
    local isRareName = RARE_BOSSES[low] == true
    if not isRareName then
        for key in pairs(RARE_BOSSES) do
            if low:find(key, 1, true) then
                isRareName = true
                break
            end
        end
    end
    local isKnownName = isRareName or (ALL_KNOWN_BOSSES[low] == true)
    local isBoss = isRaidAttr or isBossAttr or isKnownName
    local isRare = isRaidAttr or isRareName
    return isBoss, isRare
end

local function matchesUserFilter(name, isRare)
    if Config.filterMode == "all" then
        return true
    elseif Config.filterMode == "rare" then
        return isRare
    end
    local raw = Config.customFilter or ""
    local low = string.lower(name or "")
    local hasToken = false
    for token in string.gmatch(raw, "[^,;]+") do
        local t = string.lower(trim(token))
        if #t > 0 then
            hasToken = true
            if low:find(t, 1, true) then
                return true
            end
        end
    end
    return not hasToken
end

local function collectBosses()
    local found = {}
    local seen = {}
    local containers = {
        { inst = workspace:FindFirstChild("Enemies"), src = "Enemies" },
        { inst = workspace:FindFirstChild("SeaBeasts"), src = "SeaBeasts" },
        { inst = ReplicatedStorage, src = "ReplicatedStorage" },
    }
    for _, entry in ipairs(containers) do
        local container = entry.inst
        if container then
            for _, child in ipairs(container:GetChildren()) do
                if child:IsA("Model") and not seen[child] then
                    seen[child] = true
                    local bossFlag, rareFlag = isBossModel(child)
                    if bossFlag then
                        local hp, maxHp = getModelHealth(child)
                        if not hp or hp > 0 then
                            local root = child.PrimaryPart or child:FindFirstChild("HumanoidRootPart") or child:FindFirstChild("Head")
                            local pos = root and root.Position or Vector3.new(0, 0, 0)
                            table.insert(found, {
                                model = child,
                                name = child.Name,
                                source = entry.src,
                                isRare = rareFlag,
                                hp = hp or 0,
                                maxHp = maxHp or 0,
                                pos = pos,
                                matches = matchesUserFilter(child.Name, rareFlag),
                            })
                        end
                    end
                end
            end
        end
    end
    return found
end

local function buildJoinLua(placeId, jobId)
    return string.format(
        'game:GetService("TeleportService"):TeleportToPlaceInstance(%s, "%s", game:GetService("Players").LocalPlayer)',
        formatId(placeId),
        tostring(jobId)
    )
end

local function sendToast(title, text)
    if not Config.toastEnabled then return end
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = tostring(title),
            Text = tostring(text),
            Duration = 7,
        })
    end)
end

local function sendDiscordWebhook(bossInfo, isTest)
    local url = trim(Config.webhookUrl)
    if url == "" then
        return false, "Chua dan Discord Webhook URL"
    end
    local req = getRequestFn()
    if not req then
        return false, "Executor khong ho tro HTTP request"
    end

    local placeId = game.PlaceId
    local jobId = tostring(game.JobId or "")
    local playerCount = #Players:GetPlayers()
    local maxPlayers = Players.MaxPlayers or 12
    local hpText = "N/A"
    if bossInfo and (bossInfo.maxHp or 0) > 0 then
        local pct = math.floor((bossInfo.hp / bossInfo.maxHp) * 100 + 0.5)
        hpText = string.format("%s / %s (%d%%)", formatNum(bossInfo.hp), formatNum(bossInfo.maxHp), pct)
    end

    local joinLua = buildJoinLua(placeId, jobId)
    local title = isTest and "Test Webhook - BF Boss Notifier" or ("BOSS PHAT HIEN: " .. tostring(bossInfo.name))
    local color = isTest and 3447003 or (bossInfo and bossInfo.isRare and 15158332 or 3066993)

    local payload = {
        username = "BF Boss Notifier",
        content = "```lua\n" .. joinLua .. "\n```",
        embeds = {
            {
                title = title,
                color = color,
                fields = {
                    { name = "Boss", value = tostring(bossInfo and bossInfo.name or "Test Ping"), inline = true },
                    { name = "HP", value = hpText, inline = true },
                    { name = "Khu vuc", value = getSeaName(placeId) .. " (" .. formatId(placeId) .. ")", inline = true },
                    { name = "Nguoi choi", value = string.format("%d / %d", playerCount, maxPlayers), inline = true },
                    { name = "Vi tri nguon", value = tostring(bossInfo and bossInfo.source or "Manual Test"), inline = true },
                    { name = "Ma Server (JobId)", value = "```" .. jobId .. "```", inline = false },
                    { name = "Code Join Server", value = "```lua\n" .. joinLua .. "\n```", inline = false },
                },
                footer = { text = "BF Boss Notifier v" .. VERSION .. " | " .. os.date("%H:%M:%S") },
            }
        }
    }

    local okEnc, body = pcall(function()
        return HttpService:JSONEncode(payload)
    end)
    if not okEnc or not body then
        return false, "Loi JSONEncode"
    end

    local okReq, res = pcall(req, {
        Url = url,
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = body,
    })
    if not okReq then
        return false, "Loi HTTP: " .. tostring(res)
    end
    local code = type(res) == "table" and (res.StatusCode or res.Status) or 200
    if tonumber(code) and tonumber(code) >= 200 and tonumber(code) < 300 then
        return true, "Da gui Discord (" .. tostring(code) .. ")"
    end
    return false, "Discord tra ve ma " .. tostring(code)
end

local function queueReload()
    local qFn = (type(syn) == "table" and syn.queue_on_teleport)
        or queue_on_teleport
        or queueonteleport
    if type(qFn) ~= "function" then return end
    local prefix = ""
    if trim(Config.webhookUrl) ~= "" then
        prefix = string.format("_G.BF_WEBHOOK=%q;", trim(Config.webhookUrl))
    end
    local code
    if type(readfile) == "function" and type(isfile) == "function" and safeCall(isfile, "bf_boss_notify.lua") then
        code = prefix .. 'loadstring(readfile("bf_boss_notify.lua"))()'
    else
        code = prefix .. string.format('loadstring(game:HttpGet("%s"))()', RAW_SCRIPT_URL)
    end
    pcall(qFn, code)
end

local function fetchPublicServers(placeId, cursor)
    local url = string.format(
        "https://games.roblox.com/v1/games/%s/servers/Public?sortOrder=Asc&limit=100%s",
        formatId(placeId),
        cursor and ("&cursor=" .. tostring(cursor)) or ""
    )
    local bodyStr = nil
    local req = getRequestFn()
    if req then
        local ok, res = pcall(req, { Url = url, Method = "GET" })
        if ok and type(res) == "table" and (res.StatusCode == 200 or res.Status == 200) then
            bodyStr = res.Body
        end
    end
    if not bodyStr then
        bodyStr = safeCall(function() return game:HttpGet(url) end)
    end
    if type(bodyStr) ~= "string" or #bodyStr == 0 then
        return nil
    end
    local ok, decoded = pcall(function()
        return HttpService:JSONDecode(bodyStr)
    end)
    if ok and type(decoded) == "table" then
        return decoded
    end
    return nil
end

local function hopToNextServer()
    if State.hoppingNow then return false, "Dang hop..." end
    State.hoppingNow = true
    local myJob = tostring(game.JobId or "")
    markVisitedJob(myJob)
    local visited = loadVisitedJobs()
    local candidates = {}
    local cursor = nil

    for _ = 1, 2 do
        local data = fetchPublicServers(game.PlaceId, cursor)
        if not data or type(data.data) ~= "table" then break end
        for _, srv in ipairs(data.data) do
            local id = tostring(srv.id or "")
            local playing = tonumber(srv.playing) or 0
            local maxP = tonumber(srv.maxPlayers) or 12
            if id ~= "" and id ~= myJob and playing > 0 and playing < (maxP - 1) and not visited[id] then
                table.insert(candidates, id)
            end
        end
        cursor = data.nextPageCursor
        if #candidates >= 10 or not cursor then break end
        task.wait(0.3)
    end

    if #candidates == 0 then
        State.hoppingNow = false
        return false, "Khong lay duoc server trong (rate limit hoac het page)"
    end

    local targetId = candidates[math.random(1, #candidates)]
    markVisitedJob(targetId)
    queueReload()
    State.hopStatus = "Dang hop -> " .. targetId:sub(1, 8) .. "..."
    local okTp, errTp = pcall(function()
        TeleportService:TeleportToPlaceInstance(game.PlaceId, targetId, LocalPlayer)
    end)
    if not okTp then
        State.hoppingNow = false
        return false, "Teleport loi: " .. tostring(errTp)
    end
    return true, targetId
end

-- Build Compact Mobile UI (<= 318px wide)
loadConfig()
if type(_G.BF_WEBHOOK) == "string" and trim(_G.BF_WEBHOOK) ~= "" then
    Config.webhookUrl = trim(_G.BF_WEBHOOK)
    saveConfig()
end
if type(_G.BF_AUTO_HOP) == "boolean" then
    Config.autoHop = _G.BF_AUTO_HOP
    saveConfig()
end

local uiRoot = (type(gethui) == "function" and safeCall(gethui)) or CoreGui or LocalPlayer:FindFirstChildOfClass("PlayerGui")
local oldGui = uiRoot and uiRoot:FindFirstChild("BFBossNotifierUI")
if oldGui then oldGui:Destroy() end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "BFBossNotifierUI"
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = uiRoot

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 316, 0, 342)
mainFrame.Position = UDim2.new(0.03, 0, 0.14, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
mainFrame.BorderSizePixel = 0
mainFrame.Parent = screenGui
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 10)
local stroke = Instance.new("UIStroke", mainFrame)
stroke.Color = Color3.fromRGB(65, 95, 160)
stroke.Thickness = 1.2

local titleBar = Instance.new("Frame")
titleBar.Size = UDim2.new(1, 0, 0, 28)
titleBar.BackgroundColor3 = Color3.fromRGB(26, 33, 48)
titleBar.BorderSizePixel = 0
titleBar.Parent = mainFrame
Instance.new("UICorner", titleBar).CornerRadius = UDim.new(0, 10)

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -64, 1, 0)
titleLbl.Position = UDim2.new(0, 8, 0, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "BF Boss Notifier v" .. VERSION .. " | " .. getSeaName(game.PlaceId)
titleLbl.TextColor3 = Color3.fromRGB(230, 240, 255)
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 12
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = titleBar

local function makeTopBtn(txt, posX, bg)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0, 24, 0, 22)
    b.Position = UDim2.new(1, posX, 0, 3)
    b.BackgroundColor3 = bg
    b.Text = txt
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 12
    b.Parent = titleBar
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    return b
end

local minBtn = makeTopBtn("-", -54, Color3.fromRGB(58, 72, 98))
local closeBtn = makeTopBtn("X", -27, Color3.fromRGB(175, 55, 65))

local bodyFrame = Instance.new("Frame")
bodyFrame.Size = UDim2.new(1, -12, 1, -34)
bodyFrame.Position = UDim2.new(0, 6, 0, 31)
bodyFrame.BackgroundTransparency = 1
bodyFrame.Parent = mainFrame

local statusBox = Instance.new("TextLabel")
statusBox.Size = UDim2.new(1, 0, 0, 56)
statusBox.BackgroundColor3 = Color3.fromRGB(13, 17, 25)
statusBox.TextColor3 = Color3.fromRGB(175, 225, 255)
statusBox.Font = Enum.Font.Code
statusBox.TextSize = 10
statusBox.TextWrapped = true
statusBox.TextXAlignment = Enum.TextXAlignment.Left
statusBox.TextYAlignment = Enum.TextYAlignment.Top
statusBox.Text = "Dang quet boss..."
statusBox.Parent = bodyFrame
Instance.new("UICorner", statusBox).CornerRadius = UDim.new(0, 6)
local stPad = Instance.new("UIPadding", statusBox)
stPad.PaddingLeft = UDim.new(0, 6)
stPad.PaddingTop = UDim.new(0, 4)
stPad.PaddingRight = UDim.new(0, 6)

local function makeInput(placeholder, text, y, wOffset)
    local box = Instance.new("TextBox")
    box.Size = UDim2.new(1, wOffset or 0, 0, 26)
    box.Position = UDim2.new(0, 0, 0, y)
    box.BackgroundColor3 = Color3.fromRGB(25, 31, 45)
    box.TextColor3 = Color3.fromRGB(235, 240, 250)
    box.PlaceholderColor3 = Color3.fromRGB(130, 145, 170)
    box.PlaceholderText = placeholder
    box.Text = text or ""
    box.ClearTextOnFocus = false
    box.Font = Enum.Font.Gotham
    box.TextSize = 10
    box.TextXAlignment = Enum.TextXAlignment.Left
    box.Parent = bodyFrame
    Instance.new("UICorner", box).CornerRadius = UDim.new(0, 6)
    local pad = Instance.new("UIPadding", box)
    pad.PaddingLeft = UDim.new(0, 6)
    pad.PaddingRight = UDim.new(0, 6)
    return box
end

local function makeBtn(text, xScale, xOff, y, wScale, wOff, h, bg)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(wScale, wOff, 0, h)
    b.Position = UDim2.new(xScale, xOff, 0, y)
    b.BackgroundColor3 = bg
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 11
    b.TextWrapped = true
    b.Text = text
    b.Parent = bodyFrame
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    return b
end

local webhookBox = makeInput("Dan Discord Webhook URL...", Config.webhookUrl, 62, -66)
local saveHookBtn = makeBtn("Luu", 1, -62, 62, 0, 62, 26, Color3.fromRGB(45, 125, 210))

local customBox = makeInput("Loc ten Boss (cach nhau dau ,)...", Config.customFilter, 94, 0)
local jobBox = makeInput("Dan JobId server muon vao...", "", 126, -66)
local joinJobBtn = makeBtn("Join", 1, -62, 126, 0, 62, 26, Color3.fromRGB(40, 155, 105))

local filterBtn = makeBtn("", 0, 0, 158, 0.5, -3, 30, Color3.fromRGB(68, 86, 130))
local discordBtn = makeBtn("", 0.5, 3, 158, 0.5, -3, 30, Color3.fromRGB(88, 101, 242))

local hopBtn = makeBtn("", 0, 0, 194, 0.5, -3, 30, Color3.fromRGB(60, 70, 90))
local stopFoundBtn = makeBtn("", 0.5, 3, 194, 0.5, -3, 30, Color3.fromRGB(48, 130, 95))

local testHookBtn = makeBtn("Test Discord", 0, 0, 230, 0.5, -3, 30, Color3.fromRGB(145, 95, 40))
local scanNowBtn = makeBtn("Quet Ngay", 0.5, 3, 230, 0.5, -3, 30, Color3.fromRGB(45, 125, 145))

local copyJobBtn = makeBtn("Copy JobId", 0, 0, 266, 0.5, -3, 30, Color3.fromRGB(70, 82, 108))
local copyLuaBtn = makeBtn("Copy Code Join", 0.5, 3, 266, 0.5, -3, 30, Color3.fromRGB(108, 74, 155))

local minimized = false
local function refreshUI()
    local modeLabel = Config.filterMode == "rare" and "Loc: Boss Hiem"
        or (Config.filterMode == "all" and "Loc: Tat Ca Boss" or "Loc: Tuy Chinh")
    filterBtn.Text = modeLabel

    discordBtn.Text = Config.discordEnabled and "Discord: BAT" or "Discord: TAT"
    discordBtn.BackgroundColor3 = Config.discordEnabled and Color3.fromRGB(88, 101, 242) or Color3.fromRGB(75, 80, 92)

    hopBtn.Text = Config.autoHop and "Auto-Hop: BAT" or "Auto-Hop: TAT"
    hopBtn.BackgroundColor3 = Config.autoHop and Color3.fromRGB(205, 120, 35) or Color3.fromRGB(60, 70, 90)

    stopFoundBtn.Text = Config.stopOnFound and "Thay Boss: DUNG" or "Thay Boss: HOP TIEP"
    stopFoundBtn.BackgroundColor3 = Config.stopOnFound and Color3.fromRGB(42, 135, 95) or Color3.fromRGB(150, 85, 45)

    local aliveNames = {}
    for _, b in ipairs(collectBosses()) do
        table.insert(aliveNames, b.name .. (b.matches and "*" or ""))
    end
    local bossLine = #aliveNames > 0 and table.concat(aliveNames, ", ") or "Khong co"
    if #bossLine > 52 then bossLine = bossLine:sub(1, 50) .. ".." end

    statusBox.Text = string.format(
        "Boss SV (%d): %s\nDiscord gui: %d | Hop: %s\nJobId: %s",
        #aliveNames,
        bossLine,
        State.sentCount,
        State.hopStatus,
        tostring(game.JobId or ""):sub(1, 22)
    )
end

-- Dragging
do
    local dragging, dragStart, startPos = false, nil, nil
    table.insert(State.connections, titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = mainFrame.Position
        end
    end))
    table.insert(State.connections, UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            mainFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
    table.insert(State.connections, UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
end

local function processBoss(bossInfo, forceNotify)
    if not bossInfo or not bossInfo.matches then return false end
    local model = bossInfo.model
    local lastTs = State.notified[model]
    local now = tick()
    if not forceNotify and lastTs and (now - lastTs) < 300 then
        return false
    end
    State.notified[model] = now
    State.lastBossName = bossInfo.name
    State.lastFoundText = bossInfo.name .. " | " .. formatNum(bossInfo.hp)

    sendToast("BOSS XUAT HIEN!", bossInfo.name .. " (" .. bossInfo.source .. ")\nJobId: " .. tostring(game.JobId):sub(1, 14) .. "...")
    if Config.discordEnabled and trim(Config.webhookUrl) ~= "" then
        task.spawn(function()
            local ok, msg = sendDiscordWebhook(bossInfo, false)
            if ok then
                State.sentCount = State.sentCount + 1
                State.hopStatus = "Da gui: " .. bossInfo.name
            else
                State.hopStatus = tostring(msg)
            end
            refreshUI()
        end)
    end
    return true
end

local function scanServer(forceNotify)
    local bosses = collectBosses()
    local matchedAny = false
    for _, b in ipairs(bosses) do
        if b.matches then
            matchedAny = true
            processBoss(b, forceNotify)
        end
    end
    refreshUI()
    return matchedAny, bosses
end

-- Button Actions
table.insert(State.connections, minBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    bodyFrame.Visible = not minimized
    mainFrame.Size = minimized and UDim2.new(0, 316, 0, 28) or UDim2.new(0, 316, 0, 342)
    minBtn.Text = minimized and "+" or "-"
end))

local function cleanup()
    State.running = false
    for _, c in ipairs(State.connections) do
        pcall(function() c:Disconnect() end)
    end
    State.connections = {}
    if screenGui and screenGui.Parent then
        screenGui:Destroy()
    end
end
_G.__BF_BOSS_NOTIFY_CLEANUP = cleanup

table.insert(State.connections, closeBtn.MouseButton1Click:Connect(cleanup))

table.insert(State.connections, saveHookBtn.MouseButton1Click:Connect(function()
    Config.webhookUrl = trim(webhookBox.Text)
    Config.customFilter = trim(customBox.Text)
    saveConfig()
    State.hopStatus = "Da luu Webhook"
    refreshUI()
end))

table.insert(State.connections, customBox.FocusLost:Connect(function()
    Config.customFilter = trim(customBox.Text)
    saveConfig()
    refreshUI()
end))

table.insert(State.connections, filterBtn.MouseButton1Click:Connect(function()
    if Config.filterMode == "rare" then
        Config.filterMode = "all"
    elseif Config.filterMode == "all" then
        Config.filterMode = "custom"
    else
        Config.filterMode = "rare"
    end
    saveConfig()
    State.notified = {}
    scanServer(false)
end))

table.insert(State.connections, discordBtn.MouseButton1Click:Connect(function()
    Config.discordEnabled = not Config.discordEnabled
    saveConfig()
    refreshUI()
end))

table.insert(State.connections, hopBtn.MouseButton1Click:Connect(function()
    Config.autoHop = not Config.autoHop
    saveConfig()
    State.hopStatus = Config.autoHop and ("Cho " .. tostring(Config.hopWaitSec) .. "s hop") or "Da tat Hop"
    refreshUI()
end))

table.insert(State.connections, stopFoundBtn.MouseButton1Click:Connect(function()
    Config.stopOnFound = not Config.stopOnFound
    saveConfig()
    refreshUI()
end))

table.insert(State.connections, testHookBtn.MouseButton1Click:Connect(function()
    Config.webhookUrl = trim(webhookBox.Text)
    saveConfig()
    State.hopStatus = "Dang gui test..."
    refreshUI()
    task.spawn(function()
        local ok, msg = sendDiscordWebhook({
            name = "Test Boss Notification",
            hp = 100000,
            maxHp = 100000,
            isRare = true,
            source = "Test Button",
        }, true)
        if ok then State.sentCount = State.sentCount + 1 end
        State.hopStatus = tostring(msg)
        refreshUI()
    end)
end))

table.insert(State.connections, scanNowBtn.MouseButton1Click:Connect(function()
    State.notified = {}
    local matched = scanServer(true)
    if not matched then
        State.hopStatus = "Chua co boss muc tieu"
        refreshUI()
    end
end))

table.insert(State.connections, joinJobBtn.MouseButton1Click:Connect(function()
    local target = trim(jobBox.Text)
    if target == "" then
        State.hopStatus = "Hay dan JobId vao o!"
        refreshUI()
        return
    end
    State.hopStatus = "Dang vao " .. target:sub(1, 8) .. "..."
    refreshUI()
    local ok, err = pcall(function()
        TeleportService:TeleportToPlaceInstance(game.PlaceId, target, LocalPlayer)
    end)
    if not ok then
        State.hopStatus = "Loi Join: " .. tostring(err)
        refreshUI()
    end
end))

table.insert(State.connections, copyJobBtn.MouseButton1Click:Connect(function()
    if type(setclipboard) == "function" then
        pcall(setclipboard, tostring(game.JobId or ""))
        State.hopStatus = "Da copy JobId!"
    else
        State.hopStatus = "Khong co setclipboard"
    end
    refreshUI()
end))

table.insert(State.connections, copyLuaBtn.MouseButton1Click:Connect(function()
    if type(setclipboard) == "function" then
        pcall(setclipboard, buildJoinLua(game.PlaceId, game.JobId))
        State.hopStatus = "Da copy Code Join!"
    else
        State.hopStatus = "Khong co setclipboard"
    end
    refreshUI()
end))

-- Watch real-time spawns across Enemies, SeaBeasts, and ReplicatedStorage
local function hookContainer(container)
    if not container then return end
    table.insert(State.connections, container.ChildAdded:Connect(function(child)
        if not State.running or not child:IsA("Model") then return end
        task.wait(0.25)
        if not State.running or not child.Parent then return end
        local bossFlag, rareFlag = isBossModel(child)
        if bossFlag and matchesUserFilter(child.Name, rareFlag) then
            local hp, maxHp = getModelHealth(child)
            if not hp or hp > 0 then
                processBoss({
                    model = child,
                    name = child.Name,
                    source = container.Name,
                    isRare = rareFlag,
                    hp = hp or 0,
                    maxHp = maxHp or 0,
                }, false)
                refreshUI()
            end
        end
    end))
end

hookContainer(workspace:FindFirstChild("Enemies"))
hookContainer(workspace:FindFirstChild("SeaBeasts"))
hookContainer(ReplicatedStorage)

-- Main observer + optional Auto-Hop loop
task.spawn(function()
    task.wait(1.5)
    local hopTimer = 0
    while State.running do
        local matched = scanServer(false)
        if Config.autoHop then
            if matched and Config.stopOnFound then
                Config.autoHop = false
                saveConfig()
                State.hopStatus = "Dung Hop vi da thay Boss!"
                refreshUI()
            elseif not State.hoppingNow then
                hopTimer = hopTimer + 2
                local remain = math.max(0, Config.hopWaitSec - hopTimer)
                State.hopStatus = "Hop sau " .. tostring(remain) .. "s..."
                refreshUI()
                if hopTimer >= Config.hopWaitSec then
                    hopTimer = 0
                    local okHop, msg = hopToNextServer()
                    if not okHop then
                        State.hopStatus = tostring(msg)
                        refreshUI()
                        task.wait(3)
                    end
                end
            end
        else
            hopTimer = 0
        end
        task.wait(2)
    end
end)

refreshUI()
