-- ====================================================================
--  VICIOUS BEE SERVER HOPPER
-- ====================================================================
--  SETUP:
--  1. jsonbin.io → новый bin: {"servers": []}
--  2. Впиши BIN_ID и BIN_MASTER_KEY ниже
--  3. Захости этот скрипт онлайн → вставь URL в SCRIPT_URL
--  4. Впиши GAME_ID, EXIT_NICKNAME, WEBHOOK_URL, USER_ID
--  5. Запусти на всех аккаунтах
-- ====================================================================

-- ===== CONFIG =====
local GAME_ID       = 1537690962            -- ID игры (PlaceId)
local EXIT_NICKNAME = "tilox_da"   -- ник, при котором твинк уходит с сервера
local WEBHOOK_URL   = "https://discord.com/api/webhooks/1581373664098787378/BVl6VbDHuHE32J_J2nRnC6_ZbFUrOCvjhUgagrLeuxiPwu-B1_AGaFgcAEwXnUr5RH7D"
local USER_ID       = "449250054184763402"  -- Discord ID (для пинга)

local BIN_ID        = "6b2bbf9b20bef432c7413f67"
local BIN_MASTER_KEY = "$2a$10$4Ur3.zS9nawdrj6XWO7Rwe0rm/PyWX2WYmhyWZAsWad37xqGEJrbO"

local SCRIPT_URL    = ""  -- ссылка на этот же скрипт (для авто-перезапуска)

-- ===== TUNING =====
local SERVER_TTL         = 600  -- 10 минут — время блокировки сервера в БД
local HOP_INTERVAL       = 3    -- пауза перед хопом если Vicious Bee нет
local STAY_CHECK_INTERVAL = 2   -- проверка условий, пока стоим
local INITIAL_WAIT       = 5    -- ожидание загрузки после захода

-- ===== SERVICES =====
local Players         = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local HttpService     = game:GetService("HttpService")
local player          = Players.LocalPlayer

-- ===== ПОЛЯ =====
local FIELDS = {
    {Name="Mountain",   minX=28,   maxX=124,  minZ=-224, maxZ=-113, minY=150, maxY=250},
    {Name="Pineapple",  minX=188,  maxX=322,  minZ=-255, maxZ=-165, minY=50,  maxY=100},
    {Name="Clover",     minX=104,  maxX=208,  minZ=136,  maxZ=252,  minY=10,  maxY=60},
    {Name="Pumpkin",    minX=-256, maxX=-123, minZ=-221, maxZ=-152, minY=50,  maxY=100},
    {Name="Forest",     minX=-375, maxX=-284, minZ=-251, maxZ=-129, minY=50,  maxY=100},
    {Name="Cactus",     minX=-254, maxX=-125, minZ=-138, maxZ=-69,  minY=50,  maxY=100},
    {Name="Strawberry", minX=-223, maxX=-137, minZ=-63,  maxZ=39,   minY=0,   maxY=50},
    {Name="Rose",       minX=-392, maxX=-269, minZ=87,   maxZ=168,  minY=0,   maxY=50},
    {Name="Sunflower",  minX=-251, maxX=-174, minZ=109,  maxZ=239,  minY=-10, maxY=30},
    {Name="Dandelion",  minX=-106, maxX=39,   minZ=185,  maxZ=255,  minY=-10, maxY=30},
    {Name="Mushroom",   minX=-155, maxX=-29,  minZ=65,   maxZ=156,  minY=-10, maxY=30},
    {Name="Pepper",     minX=-531, maxX=-449, minZ=480,  maxZ=587,  minY=100, maxY=150},
    {Name="Coconut",    minX=-317, maxX=-197, minZ=428,  maxZ=507,  minY=50,  maxY=100},
    {Name="Blue Flower",minX=62,   maxX=230,  minZ=65,   maxZ=132,  minY=-10, maxY=30},
    {Name="Bamboo",     minX=55,   maxX=196,  minZ=-64,  maxZ=7,    minY=0,   maxY=50},
    {Name="Spider",     minX=-135, maxX=50,   minZ=-70,  maxZ=45,   minY=0,   maxY=60}
}

local function getFieldByPosition(pos)
    for _, f in ipairs(FIELDS) do
        if pos.X >= f.minX and pos.X <= f.maxX
           and pos.Z >= f.minZ and pos.Z <= f.maxZ
           and pos.Y >= f.minY and pos.Y <= f.maxY then
            return f.Name
        end
    end
    return "Unknown"
end

-- ===== ЛОГ =====
local function log(msg)
    print("[VBHunter] " .. tostring(msg))
end

-- ===== HTTP =====
local function httpRequest(method, url, headers, body)
    local opts = { Url = url, Method = method, Headers = headers or {} }
    if body then
        opts.Body = body
        opts.Headers["Content-Type"] = "application/json"
    end
    local ok, res = pcall(function() return HttpService:RequestAsync(opts) end)
    if not ok then
        log("HTTP " .. method .. " error: " .. tostring(res))
        return nil
    end
    return res
end

-- ===== ОБЩАЯ БД (JSONBin) =====
local function dbRead()
    local res = httpRequest("GET",
        "https://api.jsonbin.io/v3/b/" .. BIN_ID .. "/latest",
        { ["X-Master-Key"] = BIN_MASTER_KEY })
    if not res or not res.Success then
        return { servers = {} }
    end
    local ok, data = pcall(function() return HttpService:JSONDecode(res.Body) end)
    if not ok or type(data) ~= "table" then return { servers = {} } end
    local record = data.record or data
    if type(record.servers) ~= "table" then record.servers = {} end
    return record
end

local function dbWrite(data)
    local res = httpRequest("PUT",
        "https://api.jsonbin.io/v3/b/" .. BIN_ID,
        { ["X-Master-Key"] = BIN_MASTER_KEY },
        HttpService:JSONEncode(data))
    return res and res.Success or false
end

local function pruneServers(db)
    local now = os.time()
    local fresh = {}
    for _, e in ipairs(db.servers) do
        if now - e.t < SERVER_TTL then
            table.insert(fresh, e)
        end
    end
    db.servers = fresh
    return db
end

-- ===== СПИСОК СЕРВЕРОВ =====
local function fetchServersList()
    local url = string.format(
        "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100",
        GAME_ID)
    local res = httpRequest("GET", url)
    if not res or not res.Success then
        log("Server list fetch failed (" .. tostring(res and res.StatusCode) .. ")")
        return {}
    end
    local ok, data = pcall(function() return HttpService:JSONDecode(res.Body) end)
    if not ok or type(data) ~= "table" or not data.data then return {} end
    return data.data
end

local function pickServer()
    local db = pruneServers(dbRead())

    local recent = {}
    for _, e in ipairs(db.servers) do recent[e.id] = true end

    local servers = fetchServersList()
    local candidates = {}
    for _, s in ipairs(servers) do
        if not recent[s.id] and s.playing < s.maxPlayers then
            table.insert(candidates, s)
        end
    end

    -- Если все сервера "свежие" — сбрасываем историю и берём любой
    if #candidates == 0 then
        log("Нет свежих серверов — очищаю историю")
        db.servers = {}
        for _, s in ipairs(servers) do
            if s.playing < s.maxPlayers then
                table.insert(candidates, s)
            end
        end
    end

    if #candidates == 0 then return nil end

    -- Сортируем по кол-ву игроков (меньше = лучше)
    table.sort(candidates, function(a, b) return a.playing < b.playing end)

    -- Берём случайный из топ-5 наименее населённых (чтобы аккаунты не долбились в один)
    local pool = math.min(5, #candidates)
    local chosen = candidates[math.random(1, pool)]

    -- Регистрируем в БД ДО телепорта
    table.insert(db.servers, { id = chosen.id, t = os.time() })
    dbWrite(db)

    return chosen
end

-- ===== ДЕТЕКЦИЯ VICIOUS BEE =====
local function isStatue(obj)
    if string.find(string.lower(obj.Name), "statue") then return true end
    local w = obj:FindFirstChild("wanted", true)
    if w and string.find(string.lower(w.Text or ""), "wanted") then return true end
    local f = obj:FindFirstChild("250", true)
    if f and string.find(f.Text or "", "250") then return true end
    return false
end

local function findViciousBee()
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("Model") then
            local nl = string.lower(obj.Name)
            local found = string.find(nl, "vicious") ~= nil
            if not found then
                local hum = obj:FindFirstChildOfClass("Humanoid")
                if hum then
                    found = string.find(string.lower(hum.DisplayName or ""), "vicious") ~= nil
                end
            end
            if found and not isStatue(obj) then
                local hum = obj:FindFirstChildOfClass("Humanoid")
                if not hum or hum.Health > 0 then
                    return obj
                end
            end
        end
    end
    return nil
end

-- ===== WEBHOOK =====
local function sendWebhook(fieldName)
    local jobId = game.JobId ~= "" and game.JobId or "?"
    local content = string.format(
        "🚨 **Vicious Bee** | Поле: **%s** | Аккаунт: **%s** | Сервер: `%s` | <@%s>",
        fieldName or "Unknown", player.Name, jobId, USER_ID)
    local body = HttpService:JSONEncode({
        content = content,
        username = "BSS Tracker"
    })
    httpRequest("POST", WEBHOOK_URL, {}, body)
end

-- ===== УСЛОВИЕ ВЫХОДА =====
local function shouldExit()
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Name == EXIT_NICKNAME then return true end
    end
    return false
end

-- ===== SERVER HOP =====
local function queueReload()
    if SCRIPT_URL == "" then return end
    local code = string.format("task.wait(1); loadstring(game:HttpGet('%s'))()", SCRIPT_URL)
    if syn and syn.queue_on_teleport then
        syn.queue_on_teleport(code)
    elseif queue_on_teleport then
        queue_on_teleport(code)
    else
        log("queue_on_teleport недоступен — перезапусти скрипт вручную")
    end
end

local function serverHop()
    queueReload()
    local chosen = pickServer()
    if not chosen then
        log("Серверов нет — retry через 10с")
        return false
    end
    log(string.format("→ hop на %s (%d/%d)", chosen.id, chosen.playing, chosen.maxPlayers))
    local ok, err = pcall(function()
        TeleportService:TeleportToPlaceInstance(GAME_ID, chosen.id, player)
    end)
    if not ok then
        log("Teleport failed: " .. tostring(err))
        return false
    end
    return true
end

-- Лог неудачных телепортов
TeleportService.TeleportInitFailed:Connect(function(plr, result, err)
    if plr == player then
        log("TeleportInitFailed: " .. tostring(result) .. " " .. tostring(err))
    end
end)

-- ===== MAIN =====
task.wait(INITIAL_WAIT)
while not game:IsLoaded() do task.wait(0.5) end
task.wait(3)

log("Started on " .. player.Name)

while true do
    local vic = findViciousBee()

    if vic then
        local root = vic:FindFirstChild("HumanoidRootPart") or vic.PrimaryPart
        local fieldName = root and getFieldByPosition(root.Position) or "Unknown"
        log("Vicious Bee найден на поле: " .. fieldName)
        sendWebhook(fieldName)

        -- Стоим, пока не убьют / не пропадёт / не зайдёт нужный ник
        local staying = true
        while staying do
            task.wait(STAY_CHECK_INTERVAL)

            if shouldExit() then
                log("Зашёл EXIT_NICKNAME — уходим")
                staying = false
            elseif not vic:IsDescendantOf(workspace) then
                log("Vicious Bee исчез — уходим")
                staying = false
            else
                local hum = vic:FindFirstChildOfClass("Humanoid")
                if hum and hum.Health <= 0 then
                    log("Vicious Bee убит — уходим")
                    staying = false
                end
            end
        end

        serverHop()
    else
        task.wait(HOP_INTERVAL)
        serverHop()
    end

    task.wait(5) -- если телепорт провалился — ретрай
end
