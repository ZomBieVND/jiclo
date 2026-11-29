-- witch_autobuy.lua
-- Khi kẹo đạt max (vd 500/500): đi bộ (PathfindingService) tới phù thủy, mua đồ theo thứ tự ưu tiên, đi bộ về chỗ cũ.
-- Giả định: executor có fireproximityprompt (chỉ cần khi interactMethod = "prompt").
-- Chưa chạy trên executor nào, chưa kiểm chứng trong GPO.
-- Còn 3 chỗ UNSET (getCandyInstance, getWitch, purchase): lấy từ output của discover.lua.

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local lp = Players.LocalPlayer
local genv = (getgenv and getgenv()) or _G

if genv.GPO_WITCH_STOP then
    pcall(genv.GPO_WITCH_STOP) -- tránh chạy hai bản cùng lúc
end

----------------------------------------------------------------------
-- CẤU HÌNH. UNSET = chưa biết, lấy từ discover.lua
----------------------------------------------------------------------
local CFG = {
    -- (1) UNSET: trả về Instance chứa số kẹo: TextLabel "x/500", hoặc IntValue/NumberValue.
    -- Ví dụ: function() return lp.PlayerGui.<...>.<Label> end
    getCandyInstance = nil,
    candyMax = 500,              -- dùng khi nguồn là Value (không có "/max" trong chuỗi)

    -- (2) UNSET: trả về Model hoặc BasePart của phù thủy.
    getWitch = nil,

    -- (3) UNSET: function(itemName, qty) -> ok:boolean, reason:string?
    -- Gọi remote mua hàng đúng như log của discover.lua. reason == "no_candy" thì dừng mua.
    purchase = nil,

    interactMethod = "prompt",   -- "prompt" (ProximityPrompt trong phù thủy) hoặc "none"
    stopDistance = 6,            -- dừng khi cách phù thủy bấy nhiêu studs (tạm, chưa chỉnh theo game)
    waypointTimeout = 4,         -- giây tối đa cho mỗi waypoint trước khi coi là kẹt
    maxPathRetries = 5,          -- số lần tính lại đường khi kẹt hoặc đường bị chặn
    walkTotalTimeout = 90,       -- giây tối đa cho cả chặng đi
    agent = { AgentRadius = 2, AgentHeight = 5, AgentCanJump = true, AgentCanClimb = true }, -- chung chung, chưa chỉnh

    interactDelay = 0.6,         -- giây chờ sau khi tới nơi và sau mỗi lần mua
    pollInterval = 1.0,
    cooldownAfterCycle = 8,      -- giây nghỉ sau mỗi vòng mua
    returnToOrigin = true,

    -- Chống phát hiện: toàn bộ thông số bên dưới CHƯA hiệu chỉnh, chỉ là giá trị khởi điểm.
    blockClientKick = true,      -- chặn lp:Kick() do script client của game gọi (kick/ban từ server thì không chặn được)
    humanize = {
        enabled = true,
        jitter = 0.35,               -- sai lệch ngẫu nhiên ± tỉ lệ này áp lên mọi thời gian chờ
        reactionDelay = { 1.5, 6 },  -- giây chờ ngẫu nhiên từ lúc kẹo đầy tới lúc bắt đầu đi
        stopDistanceJitter = 1.5,    -- studs, khoảng đứng cách phù thủy thay đổi mỗi vòng
        maxCyclesPerSession = 8,     -- dừng sau bấy nhiêu vòng mua; nil = không giới hạn
    },
    shouldAbort = nil,           -- tùy chọn (UNSET): function() -> true để hủy vòng mua, vd khi có staff trong server

    -- Thứ tự ưu tiên lấy từ ghi chú của bạn. Phần tử thứ hai là số lượng mỗi lần mua.
    items = {
        { "SP Reset Essence", 1 }, { "Dark Root", 1 }, { "Race Reroll", 5 },
        { "Lantern", 1 }, { "Spirit Color Essence", 1 }, { "Ghost Face Costume", 1 },
        { "Joker Costume", 1 }, { "Plague Doctor Costume", 1 },
        { "Legendary Fruit Chest Blueprint", 1 }, { "Mummy Wrappings", 1 },
        { "Trading Sign", 1 }, { "Devil Fruit Journal", 1 }, { "Frankenstein Costume", 1 },
        { "Shark Costume", 1 }, { "Wizard Costume", 1 }, { "Rare Fruit Chest", 1 },
        { "Spare Fruit Bag", 1 }, { "Blood Scythe", 1 }, { "Tung Sahur Costume", 1 },
    },
}

----------------------------------------------------------------------
-- Ngẫu nhiên hóa thời gian và chặn Kick phía client
----------------------------------------------------------------------
local rng = Random.new()

local function pause(t)
    local j = CFG.humanize.enabled and CFG.humanize.jitter or 0
    task.wait(math.max(0.05, t * (1 + rng:NextNumber(-j, j))))
end

local function shouldAbort()
    if not CFG.shouldAbort then
        return false
    end
    local ok, r = pcall(CFG.shouldAbort)
    return ok and r == true
end

-- Hook được cài một lần cho cả phiên executor; cờ GPO_WITCH_GUARD bật/tắt tác dụng của nó.
local function installKickGuard()
    genv.GPO_WITCH_GUARD = CFG.blockClientKick and true or false
    if not CFG.blockClientKick or genv.GPO_WITCH_KICKHOOK then
        return
    end
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
        warn("[witch] executor thiếu hookmetamethod/getnamecallmethod, không chặn được Kick phía client")
        return
    end
    local wrap = newcclosure or function(f) return f end
    local installed = pcall(function()
        local oldNamecall
        oldNamecall = hookmetamethod(game, "__namecall", wrap(function(self, ...)
            if genv.GPO_WITCH_GUARD and self == lp and getnamecallmethod() == "Kick"
                and not (checkcaller and checkcaller()) then
                warn("[witch] đã chặn một lần Kick phía client; dừng tự động hóa")
                if genv.GPO_WITCH_HALT then
                    task.spawn(genv.GPO_WITCH_HALT)
                end
                return nil
            end
            return oldNamecall(self, ...)
        end))
    end)
    if installed then
        genv.GPO_WITCH_KICKHOOK = true
    else
        warn("[witch] cài hook chặn Kick thất bại")
    end
end

----------------------------------------------------------------------
-- Hàm thuần và tiện ích
----------------------------------------------------------------------
local function parseCount(text)
    local a, b = tostring(text):match("(%d+)%s*/%s*(%d+)")
    if a then
        return tonumber(a), tonumber(b)
    end
    return nil
end

local function readCandy()
    local inst = CFG.getCandyInstance()
    if typeof(inst) ~= "Instance" then
        return nil
    end
    if inst:IsA("TextLabel") or inst:IsA("TextButton") then
        return parseCount(inst.Text)
    elseif inst:IsA("ValueBase") then
        local v = inst.Value
        if type(v) == "number" and v == v then
            return v, CFG.candyMax
        end
    end
    return nil
end

local function missingConfig()
    local m = {}
    if not CFG.getCandyInstance then m[#m + 1] = "getCandyInstance (nơi lưu số kẹo)" end
    if not CFG.getWitch then m[#m + 1] = "getWitch (vị trí phù thủy)" end
    if not CFG.purchase then m[#m + 1] = "purchase (remote mua hàng)" end
    return m
end

local function witchPosition(witch)
    local pivot
    if witch:IsA("Model") then
        pivot = witch:GetPivot()
    elseif witch:IsA("BasePart") then
        pivot = witch.CFrame
    end
    if not pivot then
        return nil
    end
    local p = pivot.Position
    if p ~= p or p.Magnitude > 1e6 then
        return nil
    end
    return p
end

local function getHumanoid()
    local ch = lp.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health > 0 then
        return hum
    end
end

local function getRoot()
    local ch = lp.Character
    local hum = getHumanoid()
    local root = ch and ch:FindFirstChild("HumanoidRootPart")
    if hum and root then
        return root
    end
end

local function firePromptIn(witch)
    if type(fireproximityprompt) ~= "function" then
        return false, "executor không có fireproximityprompt"
    end
    for _, d in ipairs(witch:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled then
            fireproximityprompt(d)
            return true
        end
    end
    return false, "không thấy ProximityPrompt trong phù thủy"
end

----------------------------------------------------------------------
-- Đi bộ
----------------------------------------------------------------------
local running, busy = true, false

local function moveToPoint(hum, pos, timeout)
    local done, reached = false, false
    local conn = hum.MoveToFinished:Connect(function(r)
        reached = r
        done = true
    end)
    hum:MoveTo(pos)
    local t0 = os.clock()
    while not done and running and os.clock() - t0 < timeout do
        task.wait(0.05)
    end
    conn:Disconnect()
    return reached
end

-- Đi bộ tới gần target. Trả về true nếu tới trong stopDist, ngược lại false và lý do.
local function walkTo(target, stopDist)
    local t0 = os.clock()
    local retries = 0
    while running and os.clock() - t0 < CFG.walkTotalTimeout do
        local root, hum = getRoot(), getHumanoid()
        if not root or not hum then
            return false, "nhân vật chết hoặc chưa load"
        end
        if (root.Position - target).Magnitude <= stopDist then
            return true
        end

        local path = PathfindingService:CreatePath(CFG.agent)
        local okCompute = pcall(function()
            path:ComputeAsync(root.Position, target)
        end)
        if not okCompute or path.Status ~= Enum.PathStatus.Success then
            retries += 1
            if retries > CFG.maxPathRetries then
                return false, "không tìm được đường tới đích"
            end
            task.wait(1)
        else
            local blocked = false
            for _, wp in ipairs(path:GetWaypoints()) do
                if not running then
                    return false, "đã dừng"
                end
                local h = getHumanoid()
                if not h then
                    return false, "nhân vật chết"
                end
                if wp.Action == Enum.PathWaypointAction.Jump then
                    h.Jump = true
                end
                if not moveToPoint(h, wp.Position, CFG.waypointTimeout) then
                    blocked = true
                    break
                end
                local r = getRoot()
                if r and (r.Position - target).Magnitude <= stopDist then
                    return true
                end
            end
            if blocked then
                retries += 1
                if retries > CFG.maxPathRetries then
                    return false, "bị kẹt quá nhiều lần"
                end
            end
        end
    end
    return false, running and "hết thời gian đi" or "đã dừng"
end

----------------------------------------------------------------------
-- Một vòng mua
----------------------------------------------------------------------
local function cycle()
    local root = getRoot()
    if not root then
        return
    end
    local witch = CFG.getWitch()
    if typeof(witch) ~= "Instance" or not witch:IsDescendantOf(workspace) then
        warn("[witch] không tìm thấy phù thủy (chưa load?)")
        return
    end
    local wpos = witchPosition(witch)
    if not wpos then
        warn("[witch] vị trí phù thủy không hợp lệ")
        return
    end

    local origin = root.Position
    local stopDist = CFG.stopDistance
    if CFG.humanize.enabled then
        stopDist = math.max(2, stopDist - rng:NextNumber(0, CFG.humanize.stopDistanceJitter))
    end
    local ok, why = walkTo(wpos, stopDist)
    if not ok then
        warn("[witch] không tới được phù thủy: " .. tostring(why))
        return
    end
    pause(CFG.interactDelay)

    if CFG.interactMethod == "prompt" then
        local fired, err = firePromptIn(witch)
        if not fired then
            warn("[witch] " .. tostring(err))
        end
        pause(CFG.interactDelay)
    end

    for _, it in ipairs(CFG.items) do
        if not running or not getRoot() or shouldAbort() then
            break
        end
        local called, bought, reason = pcall(CFG.purchase, it[1], it[2])
        if not called then
            warn("[witch] lỗi mua " .. it[1] .. ": " .. tostring(bought))
        end
        if reason == "no_candy" then
            break
        end
        pause(CFG.interactDelay)
    end

    if CFG.returnToOrigin and running then
        local back, bwhy = walkTo(origin, 4)
        if not back then
            warn("[witch] không quay về được: " .. tostring(bwhy))
        end
    end
end

----------------------------------------------------------------------
-- Dừng và vòng chính
----------------------------------------------------------------------
genv.GPO_WITCH_HALT = function()
    running = false
    local h = getHumanoid()
    local r = getRoot()
    if h and r then
        h:MoveTo(r.Position)
    end
end

genv.GPO_WITCH_STOP = function()
    genv.GPO_WITCH_GUARD = false
    genv.GPO_WITCH_HALT()
end

local miss = missingConfig()
if #miss > 0 then
    warn("[witch] Chưa chạy được, còn thiếu: " .. table.concat(miss, "; "))
    genv.GPO_WITCH_STOP = nil
    genv.GPO_WITCH_HALT = nil
    return
end

local cycles = 0
local warnedAbort = false
installKickGuard()

task.spawn(function()
    while running do
        local cur, max
        local ok = pcall(function()
            cur, max = readCandy()
        end)
        if ok and cur and max and max > 0 and cur >= max and not busy then
            if shouldAbort() then
                if not warnedAbort then
                    warn("[witch] shouldAbort() = true, bỏ qua vòng mua")
                    warnedAbort = true
                end
            else
                warnedAbort = false
                busy = true
                local hz = CFG.humanize
                if hz.enabled then
                    task.wait(rng:NextNumber(hz.reactionDelay[1], hz.reactionDelay[2]))
                end
                if running then
                    pcall(cycle)
                end
                busy = false
                cycles += 1
                if hz.maxCyclesPerSession and cycles >= hz.maxCyclesPerSession then
                    warn("[witch] đã đạt maxCyclesPerSession, tự dừng")
                    running = false
                    break
                end
                pause(CFG.cooldownAfterCycle)
            end
        end
        pause(CFG.pollInterval)
    end
    genv.GPO_WITCH_GUARD = false
    genv.GPO_WITCH_STOP = nil
    genv.GPO_WITCH_HALT = nil
end)
