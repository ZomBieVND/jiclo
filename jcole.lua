--!nocheck
-- GPO Halloween (bản mobile): khi kẹo đầy (500/500) tự đến witch, mua các món đã chọn, rồi quay về.
-- Luau executor script. Chưa được chạy thử trong game.
--
-- Điều khiển bằng bảng nút trên màn hình (kéo thanh tiêu đề để di chuyển, nút "–" để thu nhỏ).
-- Phím tắt cho bàn phím vẫn còn: F6 auto, F7 ghi, F8 lưu món, F9 gõ cửa, F10 tạo từ mẫu, Home xóa.
--
-- Cách dùng nhanh:
--   1. Bấm "Kiểm tra" xem đọc được kẹo, tìm được witch, executor có đủ hàm không.
--   2. Đến witch, bấm "Ghi", mua thủ công MỘT món nhiều từ (vd Ghost Face Costume),
--      bấm "Tạo từ mẫu", rồi bấm "Ghi" lần nữa để tắt ghi.
--   3. Bấm "Auto" để bật.
--   4. (Mới) Bấm "Dò cửa" gần một nhà xem script nhận ra prompt gõ cửa chưa, rồi bấm "Gõ cửa" (F9).
--      Khi Auto + Gõ cửa cùng BẬT: kẹo chưa đầy thì đi gõ cửa nhà gần nhất, đầy thì đến witch mua rồi quay lại gõ tiếp.
--   Cần gửi log cho mình: bấm "Copy log" rồi dán vào chat.
--
-- Bản sửa đi bộ + dò cửa:
--   * Đi bộ bám theo đường, tự bỏ qua waypoint đã tới/đã vượt qua; bị quái đánh/knockback/choáng thì đứng chờ hết choáng
--     rồi tính lại đường từ chỗ mới, không còn chạy vòng vòng hay bỏ cửa oan.
--   * Điểm đứng quanh cửa/witch phải có mặt đất và nhìn thấy đích (không sau tường), chọn theo đường đi ngắn nhất.
--   * Cửa được chấm điểm, chọn theo đường đi thật, tự học loại prompt đúng; "Dò cửa" hiện điểm và lý do từng prompt.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local PathfindingService = game:GetService("PathfindingService")

local CFG = {
    CandyMax = 500,                 -- từ yêu cầu: "500/500"
    SaveFile = "GPO_CandyShop.json",
    CheckInterval = 1,
    BuyDelay = 0.6,                 -- giây giữa hai lần mua (chưa tinh chỉnh)
    ConfirmDelay = 0.4,             -- chờ kẹo cập nhật sau mỗi lần mua (chưa tinh chỉnh)
    StrikeMinCandy = 250,           -- chỉ tính "mua không trừ kẹo" khi kẹo >= số này (chưa tinh chỉnh)
    -- Di chuyển: đi bộ bằng PathfindingService + Humanoid:MoveTo (tốc độ do WalkSpeed của game quyết định)
    WalkStopDistance = 6,           -- dừng khi cách witch/cửa bấy nhiêu studs (chưa tinh chỉnh; nên nhỏ hơn MaxActivationDistance của prompt)
    WitchStopDistance = 2,          -- đứng sát witch: dừng khi cách prompt/witch bấy nhiêu studs (nhỏ hơn = sát hơn)
    WalkApproachRadius = 5,         -- bán kính tối đa của các điểm đứng thử quanh đích (tự thu nhỏ theo WalkStopDistance)
    WalkApproachTries = 4,          -- số điểm đứng gần nhất được tính đường thật để chọn đường ngắn nhất
    WalkMaxRetries = 5,             -- số lần tính lại đường LIÊN TIẾP mà không tiến gần đích hơn thì bỏ điểm đó (bị choáng không tính)
    WalkTotalTimeout = 90,          -- giây tối đa cho cả chặng đi
    WalkAgent = { AgentRadius = 2, AgentHeight = 5, AgentCanJump = true, AgentCanClimb = true,
                  WaypointSpacing = 8 },   -- chung chung, chưa chỉnh theo nhân vật GPO
    WalkReachRadius = 3,            -- coi là đã tới waypoint khi cách bấy nhiêu studs (theo mặt phẳng) rồi đi tiếp ngay, không dừng
    WalkDeviation = 9,              -- lệch khỏi đường quá bấy nhiêu studs (bị đẩy/knockback) thì tính lại đường
    WalkStuckTime = 1.6,            -- giây không tiến thêm được tới waypoint thì nhảy thử rồi tính lại đường (không tính lúc vừa bị đánh)
    WalkStunWaitMax = 6,            -- giây tối đa đứng chờ hết choáng/ragdoll/WalkSpeed=0 (quá thì bỏ qua kiểm tra 30s, tránh kẹt vĩnh viễn)
    StunFlags = { "Stunned", "Stun", "Ragdoll", "Ragdolled", "KnockedDown" },  -- Attribute/BoolValue trên nhân vật báo đang choáng (nếu game có)
    WalkSpeedOverride = nil,        -- nil = giữ WalkSpeed của game. Đặt số (vd 24) để tạm đổi WalkSpeed lúc đi rồi khôi phục;
                                    -- game có thể ghi đè lại hoặc kiểm tra tốc độ, chưa kiểm chứng trong GPO
                                    -- (thanh kéo trong menu cũng đổi giá trị này và được lưu vào file)
    SpeedSliderMax = 50,            -- giá trị lớn nhất của thanh kéo tốc độ trong menu (chưa tinh chỉnh)
    ReturnAfterBuy = true,
    AntiAFK = true,                 -- chống bị kick vì đứng yên 20 phút (không có thao tác): tự giả lập một cú bấm khi Roblox báo Idled
    InteractWithWitch = true,       -- bấm ProximityPrompt của witch nếu tìm thấy
    AfterInteractDelay = 1.0,
    MaxRetries = 3,

    -- GIÁ TRỊ CHƯA BIẾT: để nil thì script tự dò bằng heuristic
    WitchPath = nil,                -- ví dụ {"Workspace","NPCs","Witch"}; chưa xác nhận
    CandyReader = nil,              -- function() return cur, max end; nil = dò TextLabel dạng "x/500"
    RecordNameFilter = nil,         -- ví dụ {"shop","buy"}; nil = ghi mọi remote (đã lọc spam)
    RecordIgnoreNames = {           -- remote ồn thấy trong log của bạn: gọi liên tục, không phải lệnh mua
        footstep = true,
        GetPing = true,
    },
    BuyFunction = nil,              -- function(tênMón) ... end; nếu đặt thì dùng thay cho lệnh đã ghi
                                    -- (dành cho trường hợp executor không hook được; bạn tự biết cách mua)

    -- Thứ tự = thứ tự ưu tiên mua
    ItemNames = {
        "SP Reset Essence", "Dark Root", "Race Reroll x5", "Lantern", "Spirit Color Essence",
        "Ghost Face Costume", "Joker Costume", "Plague Doctor Costume",
        "Legendary Fruit Chest Blueprint", "Mummy Wrappings", "Trading Sign",
        "Devil Fruit Journal", "Frankenstein Costume", "Shark Costume", "Wizard Costume",
        "Rare Fruit Chest", "Spare Fruit Bag", "Blood Scythe", "Tung Sahur Costume",
    },
    Skip = {},                      -- ví dụ { ["Lantern"] = true }

    -- Chọn đồ mua ở witch (chỉnh bằng nút "Chọn đồ" trên màn hình, được lưu vào file)
    Selected = { ["Rare Fruit Chest"] = true },   -- mặc định chỉ mua Rare Fruit Chest; rỗng = mua mỗi món 1 lần theo thứ tự ưu tiên
    BuyMax = true,                  -- true: món đã chọn được mua lặp lại tới khi hết kẹo (vd giá 250, có 500 => mua 2)
    Prices = { ["Rare Fruit Chest"] = 250 },   -- (tùy chọn) giá biết trước, vd { ["Ghost Face Costume"] = 250 }; nếu không script tự học giá
                                    -- từ lần mua đầu tiên (kẹo trước - kẹo sau)
    MaxBuyPerItem = 30,             -- chặn an toàn: tối đa số lần mua một món trong một lượt

    -- Gõ cửa xin kẹo. Script tìm ProximityPrompt có chữ khớp Keywords (ActionText/ObjectText/tên cha).
    -- Chưa biết prompt gõ cửa trong GPO tên gì: bấm "Dò cửa" xem log, rồi chỉnh Keywords/Filter.
    Door = {
        Keywords = { "knock", "trick", "treat" },        -- chữ mạnh: ActionText/ObjectText/tên prompt/tên cha
        WeakKeywords = { "candy", "halloween", "door", "house" },   -- chữ yếu: chỉ cộng ít điểm
        Exclude = { "witch", "shop", "buy", "sell", "chest", "quest", "trade", "bank",
                    "pickup", "pick up", "collect", "craft" },    -- bỏ qua prompt có các chữ này (prompt + 3 cấp cha)
        MinScore = 4,                    -- điểm tối thiểu để coi là cửa (xem điểm bằng nút "Dò cửa")
        ExploreScore = 2, ExploreGroup = 4,   -- nếu không prompt nào đủ MinScore: thử prompt có >= ExploreScore điểm và >= ExploreGroup prompt giống hệt
        Filter = nil,                    -- function(prompt) return true/false end; nếu đặt thì dùng thay cho chấm điểm
        PlanTop = 3,                     -- so đường đi thật của bấy nhiêu cửa gần nhất rồi chọn cửa dễ tới nhất
        Revisit = 200,                   -- giây chờ sau khi gõ xong rồi mới gõ lại CÙNG một cửa (tính từ lúc gõ, kể cả ra trick)
        NoGainExtra = 0,                 -- gõ ra trick (không có kẹo) vẫn là cửa đúng: không phạt. Đặt số > 0 nếu muốn chờ thêm sau mỗi lần trick
        BadAfterNoGain = 10,             -- chỉ loại một loại prompt khi gõ >= bấy nhiêu lần liên tiếp mà chưa lần nào có kẹo hay tắt prompt

        AfterKnock = 1.2,                -- chờ sau mỗi lần gõ (có jitter) để kẹo cập nhật
        ConfirmExtra = 1.0,              -- nếu kẹo chưa tăng: chờ thêm tối đa bấy nhiêu giây trước khi kết luận "không tăng"
        RescanEvery = 30,                -- giây giữa hai lần quét lại workspace tìm cửa
        MaxDistance = nil,               -- nil = không giới hạn; đặt số (studs) để chỉ gõ cửa trong bán kính này
    },

    Keys = {
        Toggle = Enum.KeyCode.F6,
        Record = Enum.KeyCode.F7,
        SaveLast = Enum.KeyCode.F8,
        BuildTemplate = Enum.KeyCode.F10,
        Clear = Enum.KeyCode.Home,
        Door = Enum.KeyCode.F9,
    },
}

local genv = (getgenv and getgenv()) or _G
if genv.GPO_CS_Unload then pcall(genv.GPO_CS_Unload) end

local lp = Players.LocalPlayer
local conns = {}
local ui = {}
local state = { enabled = false, recording = false, busy = false, testing = false, doors = false }
local items = {}            -- các lệnh mua đã lưu
local learnedCost, noDeduct = {}, {}   -- giá học được (tên món -> kẹo) và số lần mua không trừ kẹo
local captured = {}         -- các lệnh remote vừa bắt được khi đang ghi
local rate = {}             -- chống spam: remote -> danh sách thời điểm
local spamBlocked = {}
local inOwnCall = false     -- true khi chính script đang gọi remote (để hook bỏ qua)
local doorSig, sigFail = {}, {}   -- chữ ký prompt cửa -> số lần gõ kẹo tăng / không tăng (tự học, lưu vào file)

-- ===== Log (in ra console và bảng trên màn hình) =====
local logLines = {}
local function pushLog(line)
    logLines[#logLines + 1] = line
    if #logLines > 200 then table.remove(logLines, 1) end
    if ui.log then
        local from = math.max(1, #logLines - 7)
        ui.log.Text = table.concat(logLines, "\n", from, #logLines)
    end
end
local function fmt(...)
    local n = select("#", ...)
    local t = {}
    for i = 1, n do t[i] = tostring((select(i, ...))) end
    return table.concat(t, " ")
end
local function log(...)
    local s = fmt(...)
    print("[CandyShop]", s)
    pushLog(s)
end

-- ===== Serialize / resolve =====
local function pathOf(inst)
    local t, cur = {}, inst
    while cur and cur ~= game do
        table.insert(t, 1, cur.Name)
        cur = cur.Parent
    end
    if cur ~= game then return nil end
    return t
end

local function resolve(path)
    local cur = game
    for _, n in ipairs(path) do
        cur = cur and cur:FindFirstChild(n)
        if not cur then return nil end
    end
    return cur
end

local function enc(v)
    local ty = typeof(v)
    if v == nil then return { t = "nil" } end
    if ty == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return nil, "số không hữu hạn" end
        return { t = "p", v = v }
    elseif ty == "string" or ty == "boolean" then
        return { t = "p", v = v }
    elseif ty == "Instance" then
        local p = pathOf(v)
        if not p then return nil, "Instance không nằm trong game" end
        return { t = "i", p = p }
    elseif ty == "Vector3" then
        return { t = "v3", x = v.X, y = v.Y, z = v.Z }
    elseif ty == "table" then
        local e = {}
        for k, val in pairs(v) do
            local ek, r1 = enc(k)
            if not ek then return nil, r1 end
            local ev, r2 = enc(val)
            if not ev then return nil, r2 end
            e[#e + 1] = { k = ek, v = ev }
        end
        return { t = "t", e = e }
    end
    return nil, "kiểu không hỗ trợ: " .. ty
end

local function dec(x)
    if x.t == "nil" then return nil
    elseif x.t == "p" then return x.v
    elseif x.t == "i" then return resolve(x.p)
    elseif x.t == "v3" then return Vector3.new(x.x, x.y, x.z)
    elseif x.t == "t" then
        local r = {}
        for _, kv in ipairs(x.e) do r[dec(kv.k)] = dec(kv.v) end
        return r
    end
end

local function saveItems()
    if not writefile then return log("executor không có writefile: danh sách chỉ giữ trong phiên này") end
    local ok, err = pcall(writefile, CFG.SaveFile, HttpService:JSONEncode({
        items = items, speed = CFG.WalkSpeedOverride or 0,
        selected = (function() local l = {}; for n in pairs(CFG.Selected) do l[#l + 1] = n end; return l end)(),
        costs = learnedCost, buyMax = CFG.BuyMax, doors = doorSig,
    }))
    if not ok then log("lưu file lỗi:", err) end
end

local function loadItems()
    if not (isfile and readfile and isfile(CFG.SaveFile)) then return end
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(CFG.SaveFile)) end)
    if ok and type(data) == "table" and type(data.items) == "table" then
        items = data.items
        log("đã nạp", #items, "món từ file")
        if type(data.selected) == "table" and #data.selected > 0 then
            CFG.Selected = {}
            for _, n in ipairs(data.selected) do CFG.Selected[n] = true end
        end
        if type(data.costs) == "table" then
            for n, c in pairs(data.costs) do
                if type(n) == "string" and type(c) == "number" and c > 0 then learnedCost[n] = c end
            end
        end
        if type(data.buyMax) == "boolean" then CFG.BuyMax = data.buyMax end
        if type(data.doors) == "table" then
            for k, n in pairs(data.doors) do
                if type(k) == "string" and type(n) == "number" then doorSig[k] = n end
            end
        end
        if type(data.speed) == "number" then
            if data.speed > 0 and data.speed <= 200 then
                CFG.WalkSpeedOverride = data.speed
            elseif data.speed == 0 then
                CFG.WalkSpeedOverride = nil
            end
        end
    end
end

-- ===== Anti-AFK =====
-- Roblox kick sau 20 phút không có thao tác. Script đi bộ bằng code nên không tính là thao tác;
-- khi Roblox báo Idled (không có input), giả lập một cú bấm để đặt lại bộ đếm.
local afkCount = 0
do
    local okVU, VirtualUser = pcall(function() return game:GetService("VirtualUser") end)
    if not okVU or not VirtualUser then
        log("anti-AFK: không lấy được VirtualUser, tính năng không hoạt động")
    else
        conns[#conns + 1] = lp.Idled:Connect(function()
            if not CFG.AntiAFK then return end
            local ok, err = pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new(0, 0))
            end)
            afkCount = afkCount + 1
            if ok then log("anti-AFK: đã chống treo máy, lần", afkCount) else log("anti-AFK lỗi:", err) end
        end)
    end
end

-- ===== Bắt remote (chỉ khi đang ghi) =====
local function nameMatches(n)
    if not CFG.RecordNameFilter then return true end
    n = n:lower()
    for _, s in ipairs(CFG.RecordNameFilter) do
        if n:find(s:lower(), 1, true) then return true end
    end
    return false
end

local function descArgs(args, n)
    local t = {}
    for i = 1, n do
        local v = args[i]
        local ty = typeof(v)
        if ty == "string" then t[#t + 1] = i .. ':"' .. v:sub(1, 40) .. '"'
        elseif ty == "number" or ty == "boolean" then t[#t + 1] = i .. ":" .. tostring(v)
        elseif ty == "Instance" then t[#t + 1] = i .. ":" .. v:GetFullName()
        elseif v == nil then t[#t + 1] = i .. ":nil"
        else t[#t + 1] = i .. ":" .. ty end
    end
    return table.concat(t, " | ")
end

genv.GPO_CS_OnRemote = function(self, method, ...)
    if not state.recording or typeof(self) ~= "Instance" then return end
    if not (self:IsA("RemoteEvent") or self:IsA("RemoteFunction")) then return end
    if spamBlocked[self] or CFG.RecordIgnoreNames[self.Name] or not nameMatches(self.Name) then return end
    local now = os.clock()
    local list = rate[self] or {}
    rate[self] = list
    list[#list + 1] = now
    while list[1] and now - list[1] > 2 do table.remove(list, 1) end
    if #list > 5 then spamBlocked[self] = true; return end   -- remote spam (di chuyển, v.v.)
    local n = select("#", ...)
    local args = { ... }
    local encArgs = {}
    for i = 1, n do
        local e, why = enc(args[i])
        if not e then log("bỏ qua", self.Name, "-", why); return end
        encArgs[i] = e
    end
    local p = pathOf(self)
    if not p then return end
    captured[#captured + 1] = { remote = p, method = method, n = n, args = encArgs }
    if #captured > 50 then table.remove(captured, 1) end
    log("bắt:", table.concat(p, "."), method, "|", descArgs(args, n))
end

-- ===== Protection =====
local PROT = {
    BlockRemotePaths = {},   -- chưa xác nhận: { {"ReplicatedStorage","...","..."} }
    BlockNameExact = {},     -- chưa xác nhận: { "TênRemote" }
    SuspectPatterns = { "report", "cheat", "ban", "kick", "detect", "flag",
                        "violation", "heartbeat", "anticheat" },  -- heuristic để log
    LogAllGameRemotes = false,  -- true: log mọi remote do game gọi (giới hạn 1 lần/2s mỗi remote)
    BlockLocalKick = true,
    TripwireStopsAuto = true,
    Jitter = 0.25,              -- ±25% cho các khoảng chờ
    LogFile = "GPO_CS_Guard.log",
}
local tripped = false
local lastAction = { name = "-", t = 0 }
local lastLogged = {}
local blockedSet, nameSet = {}, {}
for _, p in ipairs(PROT.BlockRemotePaths) do blockedSet[table.concat(p, ".")] = true end
for _, n in ipairs(PROT.BlockNameExact) do nameSet[n] = true end

local function markAction(name) lastAction = { name = name, t = os.clock() } end

local function jwait(t)
    task.wait(t * (1 + (math.random() * 2 - 1) * PROT.Jitter))
end

local function glog(line)
    print("[Guard]", line)
    pushLog("[G] " .. line)
    if appendfile then
        pcall(appendfile, PROT.LogFile, string.format("[%.1f] %s\n", os.clock(), line))
    end
end

local function argSummary(...)
    local n, t = select("#", ...), {}
    for i = 1, math.min(n, 4) do
        local v = select(i, ...)
        local ty = typeof(v)
        if ty == "string" then t[#t + 1] = '"' .. v:sub(1, 24) .. '"'
        elseif ty == "number" or ty == "boolean" then t[#t + 1] = tostring(v)
        else t[#t + 1] = ty end
    end
    return table.concat(t, ",") .. (n > 4 and ",..." or "")
end

-- Trả về true nếu lời gọi phải bị chặn
genv.GPO_CS_Guard = function(self, method, ...)
    if inOwnCall then return false end
    if typeof(self) ~= "Instance" then return false end
    if method == "Kick" then
        if self == lp and PROT.BlockLocalKick then
            glog("Kick cục bộ bị chặn: " .. argSummary(...))
            tripped = true
            return true
        end
        return false
    end
    if not (self:IsA("RemoteEvent") or self:IsA("RemoteFunction")) then return false end
    local p = pathOf(self)
    local key = p and table.concat(p, ".") or self.Name
    if nameSet[self.Name] or blockedSet[key] then
        glog("chặn " .. method .. " " .. key .. " (" .. argSummary(...) .. ")")
        return true
    end
    local now = os.clock()
    local lname = self.Name:lower()
    local suspect = false
    for _, pat in ipairs(PROT.SuspectPatterns) do
        if lname:find(pat, 1, true) then suspect = true; break end
    end
    if (suspect or PROT.LogAllGameRemotes) and now - (lastLogged[key] or -10) > 2 then
        lastLogged[key] = now
        glog(string.format("%s%s %s (%s) | sau '%s' +%.1fs", suspect and "ĐÁNG NGỜ " or "",
            method, key, argSummary(...), lastAction.name, now - lastAction.t))
    end
    local rec = genv.GPO_CS_OnRemote
    if rec then rec(self, method, ...) end
    return false
end

if not genv.GPO_CS_Hook2 then
    if not (hookmetamethod and getnamecallmethod) then
        log("executor thiếu hookmetamethod/getnamecallmethod: không ghi được lệnh và Protection không hoạt động")
    else
        local ok, err = pcall(function()
            local old
            local wrap = newcclosure or function(f) return f end
            old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
                local m = getnamecallmethod()
                if m == "FireServer" or m == "InvokeServer" or m == "Kick" then
                    local g = genv.GPO_CS_Guard
                    if g and not (checkcaller and checkcaller()) then
                        local okg, drop = pcall(g, self, m, ...)
                        if setnamecallmethod then setnamecallmethod(m) end
                        if okg and drop then return nil end
                    end
                end
                return old(self, ...)
            end))
            genv.GPO_CS_Hook2 = true
        end)
        if not ok then log("cài hook lỗi:", err) end
    end
end

local function printProtectionStatus()
    log("--- Protection ---")
    log("Hook namecall: " .. (genv.GPO_CS_Hook2 and "đã cài" or "KHÔNG cài được (thiếu hàm executor)"))
    log("Chặn report remote: " .. ((next(blockedSet) or next(nameSet)) and "đã cấu hình (chưa xác nhận hiệu quả)"
        or "CHƯA cấu hình (BlockRemotePaths/BlockNameExact trống)"))
    log("Kick cục bộ: " .. (PROT.BlockLocalKick and "chặn (không chặn được kick từ server)" or "tắt"))
    log("Di chuyển: đi bộ bằng pathfinding (không tween/teleport) | jitter ±" .. (PROT.Jitter * 100) .. "%")
    log("Anti-cheat heartbeat / crash fuse / movement reconciler: KHÔNG biết tên trong GPO, chưa xử lý")
end

-- ===== Đọc số kẹo =====
local candyLabel
local function readCandy()
    if CFG.CandyReader then return CFG.CandyReader() end
    local function parse(l)
        local txt = l.Text:gsub("<[^>]+>", "")
        local a, b = txt:match("(%d+)%s*/%s*(%d+)")
        if a and tonumber(b) == CFG.CandyMax then return tonumber(a), tonumber(b) end
    end
    if candyLabel and candyLabel:IsDescendantOf(game) then
        local a, b = parse(candyLabel)
        if a then return a, b end
    end
    local pg = lp:FindFirstChildOfClass("PlayerGui")
    if not pg then return nil end
    -- đường dẫn đã dò được bằng nút Kiểm tra: PlayerGui.CandyIndicator.CandyBox.Price
    local known = pg:FindFirstChild("CandyIndicator")
    known = known and known:FindFirstChild("CandyBox")
    known = known and known:FindFirstChild("Price")
    if known and known:IsA("TextLabel") then
        local a, b = parse(known)
        if a then candyLabel = known; return a, b end
        local low = known.Text:lower()
        if low:find("max", 1, true) or low:find("full", 1, true) then
            candyLabel = known
            return CFG.CandyMax, CFG.CandyMax
        end
    end
    for _, d in ipairs(pg:GetDescendants()) do
        if d:IsA("TextLabel") and d ~= ui.log then
            local a, b = parse(d)
            if a then candyLabel = d; return a, b end
        end
    end
end

-- ===== Witch và di chuyển =====
local function findWitch()
    if CFG.WitchPath then return resolve(CFG.WitchPath) end
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("Model") and d.Name:lower():find("witch", 1, true)
            and not Players:GetPlayerFromCharacter(d) and d:FindFirstChildWhichIsA("BasePart", true) then
            return d
        end
    end
end

local function hrp()
    local c = lp.Character
    local h = c and c:FindFirstChild("HumanoidRootPart")
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if h and hum and hum.Health > 0 then return h end
end

-- ===== Đi bộ (pathfinding + bám đường + chịu được bị quái đánh) =====
local function humanoid()
    local c = lp.Character
    return c and c:FindFirstChildOfClass("Humanoid")
end

local function canWalk()
    return (state.enabled or state.testing) and hrp() ~= nil
end

local function stopMoving()
    local hum, h = humanoid(), hrp()
    if hum and h then hum:MoveTo(h.Position) end
end

local lastHurt = -1e9           -- lần gần nhất bị mất máu (bị quái đánh)
local stunIgnoreUntil = 0       -- chờ choáng quá lâu thì bỏ qua kiểm tra choáng tới mốc này
local activeSpeed = nil         -- WalkSpeed đang ép trong lúc đi (nil = không ép)
local lastSpeedApply = 0

local function hookCharacter(char)
    local hum = char:WaitForChild("Humanoid", 10)
    if not hum then return end
    local last = hum.Health
    conns[#conns + 1] = hum.HealthChanged:Connect(function(hp)
        if hp < last - 0.01 then lastHurt = os.clock() end
        last = hp
    end)
end
if lp.Character then task.spawn(hookCharacter, lp.Character) end
conns[#conns + 1] = lp.CharacterAdded:Connect(function(c) task.spawn(hookCharacter, c) end)

local STUN_STATES = {}
for _, n in ipairs({ "Ragdoll", "FallingDown", "PlatformStanding", "Physics" }) do
    local ok, st = pcall(function() return Enum.HumanoidStateType[n] end)
    if ok and st then STUN_STATES[st] = true end
end

-- Cờ choáng do game đặt trên nhân vật (Attribute hoặc BoolValue/NumberValue); không đoán theo tên Instance thường
local function hasStunFlag(char)
    for _, n in ipairs(CFG.StunFlags) do
        if char:GetAttribute(n) == true then return true end
        local v = char:FindFirstChild(n)
        if v and v:IsA("ValueBase") then
            local ok, val = pcall(function() return v.Value end)
            if ok and (val == true or (type(val) == "number" and val > 0)) then return true end
        end
    end
    return false
end

-- true nếu nhân vật đang không đi được (chết, choáng, ragdoll, ngồi, WalkSpeed = 0)
local function isImmobile(hum)
    if hum.Health <= 0 then return true end
    if os.clock() < stunIgnoreUntil then return false end
    if hum.PlatformStand or hum.Sit or hum.WalkSpeed < 1 then return true end
    if STUN_STATES[hum:GetState()] then return true end
    local c = lp.Character
    return c ~= nil and hasStunFlag(c)
end

-- Đứng yên chờ hết choáng/knockback. Trả về true nếu đã đi lại được, false nếu hết giờ hoặc bị tắt
local function waitMobile()
    stopMoving()
    local t0 = os.clock()
    while canWalk() do
        local hum = humanoid()
        if not hum then return false end
        if not isImmobile(hum) then
            task.wait(0.15)     -- chờ knockback dứt hẳn rồi mới đi tiếp
            return true
        end
        if os.clock() - t0 > CFG.WalkStunWaitMax then
            stunIgnoreUntil = os.clock() + 30
            log(string.format("chờ hết choáng quá %ds: bỏ qua kiểm tra choáng trong 30s", CFG.WalkStunWaitMax))
            return false
        end
        task.wait(0.1)
    end
    return false
end

-- Giữ WalkSpeed theo thanh kéo nếu game đặt lại (không đụng vào lúc bị choáng WalkSpeed = 0)
local function keepSpeed(hum)
    if activeSpeed and hum.WalkSpeed >= 1 and hum.WalkSpeed ~= activeSpeed and os.clock() - lastSpeedApply > 1 then
        lastSpeedApply = os.clock()
        hum.WalkSpeed = activeSpeed
    end
end

local function rayParams(ignore)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local ex = {}
    if lp.Character then ex[#ex + 1] = lp.Character end
    if ignore then ex[#ex + 1] = ignore end
    params.FilterDescendantsInstances = ex
    return params
end

-- Mặt đất ngay dưới base (dò từ độ cao của đích); nil nếu không có đất hoặc là nước
local function groundNear(base, refY, ignore)
    local r = workspace:Raycast(Vector3.new(base.X, refY + 3, base.Z), Vector3.new(0, -14, 0), rayParams(ignore))
    if not r or r.Material == Enum.Material.Water then return nil end
    return r.Position
end

-- Từ vị trí `from` nhìn thẳng tới `to` không bị tường chắn (đụng chính cửa/đích thì vẫn tính là thấy)
local function hasLOS(from, to, ignore)
    local o = from + Vector3.new(0, 2.5, 0)
    local r = workspace:Raycast(o, to - o, rayParams(ignore))
    return r == nil or (r.Position - to).Magnitude <= 3
end

local function flatDist(a, b)
    local dx, dz = a.X - b.X, a.Z - b.Z
    return math.sqrt(dx * dx + dz * dz)
end

-- Khoảng cách (mặt phẳng XZ) từ p tới đoạn a-b, và tham số t chiếu lên đoạn (t >= 1: đã vượt qua b)
local function segInfo(p, a, b)
    local abx, abz = b.X - a.X, b.Z - a.Z
    local len2 = abx * abx + abz * abz
    if len2 < 1e-4 then return flatDist(p, a), 0 end
    local t = ((p.X - a.X) * abx + (p.Z - a.Z) * abz) / len2
    local tc = math.clamp(t, 0, 1)
    local dx, dz = p.X - (a.X + abx * tc), p.Z - (a.Z + abz * tc)
    return math.sqrt(dx * dx + dz * dz), t
end

local function makePath(from, goal)
    for attempt = 1, 2 do
        local path = PathfindingService:CreatePath(CFG.WalkAgent)
        local ok = pcall(function() path:ComputeAsync(from, goal) end)
        if ok then
            if path.Status == Enum.PathStatus.Success then return path end
            return nil          -- NoPath: tính lại cũng vậy
        end
        if attempt == 1 then task.wait(0.1) end
    end
    return nil
end

local function pathLength(path)
    local wps = path:GetWaypoints()
    local len = 0
    for i = 2, #wps do len = len + (wps[i].Position - wps[i - 1].Position).Magnitude end
    return len
end

-- Bám theo danh sách waypoint. Trả về:
--   "arrived"  tới đích (theo hàm arrived)    "done"     hết đường mà chưa tới đích
--   "deviated" bị đẩy lệch khỏi đường          "stuck"    không tiến thêm được
--   "stunned"  vừa chờ hết choáng/knockback    "aborted"  chết hoặc bị tắt   "timeout" hết giờ
-- Khác bản cũ: không chờ cố định mỗi waypoint. Tự bỏ qua waypoint đã tới/đã vượt qua, nên bị đẩy đi vẫn đi tiếp đúng hướng.
local function followWaypoints(wps, arrived, deadline)
    local n = #wps
    if n == 0 then return "done" end
    local i = n >= 2 and 2 or 1
    local curIdx, best, bestT, hopT = 0, math.huge, os.clock(), 0
    local lastCmd, lastCmdIdx = 0, 0
    while os.clock() < deadline do
        if not canWalk() then return "aborted" end
        local hum, h = humanoid(), hrp()
        if not (hum and h) then return "aborted" end
        local pos = h.Position
        if arrived(pos) then return "arrived" end

        if isImmobile(hum) then
            waitMobile()
            if not canWalk() then return "aborted" end
            return "stunned"            -- vị trí đã đổi: tính lại đường từ chỗ mới
        end
        keepSpeed(hum)

        -- bỏ qua waypoint đã tới hoặc đã đi quá
        while i <= n do
            local wp = wps[i].Position
            local radius = (i == n) and math.min(CFG.WalkReachRadius, 1.5) or CFG.WalkReachRadius
            local reached = flatDist(pos, wp) <= radius and math.abs(pos.Y - wp.Y) < 8
            if not reached and i > 1 and i < n then
                local d, t = segInfo(pos, wps[i - 1].Position, wp)
                if t >= 1 and d <= CFG.WalkDeviation * 0.6 then reached = true end
            end
            if not reached then break end
            i = i + 1
        end
        if i > n then return "done" end

        local wp = wps[i]
        if i ~= curIdx then
            curIdx, best, bestT = i, math.huge, os.clock()
            if wp.Action == Enum.PathWaypointAction.Jump then hum.Jump = true end
        end
        if i > 1 and segInfo(pos, wps[i - 1].Position, wp.Position) > CFG.WalkDeviation then
            return "deviated"
        end

        -- phát hiện kẹt: không tiến gần waypoint thêm >= 0.5 stud trong WalkStuckTime giây (không tính lúc vừa bị đánh)
        local now = os.clock()
        local d = flatDist(pos, wp.Position)
        if now - lastHurt < 1.0 then
            best, bestT = d, now
        elseif d < best - 0.5 then
            best, bestT = d, now
        end
        local idle = now - bestT
        if idle > CFG.WalkStuckTime * 0.5 and now - hopT > 1 then
            hopT = now
            hum.Jump = true
        end
        if idle > CFG.WalkStuckTime then return "stuck" end

        if now - lastCmd > 0.2 or lastCmdIdx ~= i then
            hum:MoveTo(wp.Position)
            lastCmd, lastCmdIdx = now, i
        end
        task.wait(0.04)
    end
    return "timeout"
end

-- Đi tới goal bằng pathfinding, tính lại đường khi bị lệch/kẹt. Trả về "arrived" | "nopath" | "unreached" | "stuck" | "timeout" | "aborted"
-- Bị choáng/knockback không tính là thất bại; chỉ tính khi tính lại nhiều lần liên tiếp mà không tiến gần goal hơn.
local function walkGoal(goal, arrived, deadline, firstPath)
    local path = firstPath
    local fails, bestD = 0, math.huge
    while canWalk() and os.clock() < deadline do
        local h = hrp()
        if not h then return "aborted" end
        if arrived(h.Position) then return "arrived" end
        if not path then path = makePath(h.Position, goal) end
        if not path then return "nopath" end
        local res = followWaypoints(path:GetWaypoints(), arrived, deadline)
        path = nil
        if res == "arrived" or res == "aborted" or res == "timeout" then return res end
        if res == "done" then return "unreached" end    -- hết đường mà chưa tới: điểm này không chạm tới được, thử điểm khác
        local h2 = hrp()
        if not h2 then return "aborted" end
        if res ~= "stunned" then
            local d = (h2.Position - goal).Magnitude
            if d < bestD - 3 then bestD, fails = d, 0 else fails = fails + 1 end
            if fails > CFG.WalkMaxRetries then return "stuck" end
        end
        task.wait(0.05)
    end
    return canWalk() and "timeout" or "aborted"
end

-- Các điểm đứng quanh đích: có mặt đất, không phải nước, nhìn thấy đích (nếu needLos); gần người chơi nhất xếp trước.
local function approachGoals(finish, ignore, stopDist, needLos)
    local out, h = {}, hrp()
    if not h then return out end
    local r1 = math.clamp(stopDist - 1.5, 2, CFG.WalkApproachRadius)
    local radii = { r1, math.max(1.5, r1 * 0.6) }
    for _, r in ipairs(radii) do
        for k = 0, 11 do
            local a = k * math.pi / 6
            local g = groundNear(finish + Vector3.new(math.cos(a), 0, math.sin(a)) * r, finish.Y, ignore)
            if g and math.abs(g.Y - finish.Y) <= 8 and (not needLos or hasLOS(g, finish, ignore)) then
                out[#out + 1] = g
            end
        end
    end
    table.sort(out, function(a, b) return (a - h.Position).Magnitude < (b - h.Position).Magnitude end)
    return out
end

-- target: CFrame đích. stopDist: dừng khi cách target.Position bấy nhiêu studs.
-- ignore: (tùy chọn) Instance của đích (witch / part của cửa): có thì chọn điểm đứng quanh nó theo đường đi ngắn nhất.
-- needLos: true thì chỉ coi là tới khi nhìn thấy đích (prompt cần RequiresLineOfSight).
-- Trả về true, hoặc false + lý do
local function moveToInner(target, stopDist, ignore, needLos)
    if not hrp() then return false, "aborted" end
    local finish = target.Position
    if finish ~= finish or finish.Magnitude > 1e6 then
        log("vị trí đích không hợp lệ")
        return false, "badtarget"
    end
    markAction("move")
    local function arrived(pos)
        if (pos - finish).Magnitude > stopDist then return false end
        if needLos and ignore then return hasLOS(pos, finish, ignore) end
        return true
    end
    local deadline = os.clock() + CFG.WalkTotalTimeout
    local plans = {}
    if ignore then
        local goals = approachGoals(finish, ignore, stopDist, needLos)
        local h = hrp()
        for i = 1, math.min(#goals, CFG.WalkApproachTries) do
            local p = h and makePath(h.Position, goals[i])
            if p then plans[#plans + 1] = { goal = goals[i], path = p, len = pathLength(p) } end
        end
        table.sort(plans, function(a, b) return a.len < b.len end)
    end
    plans[#plans + 1] = { goal = finish }       -- cuối cùng: thử đi thẳng tới chính đích
    local last = "nopath"
    for _, pl in ipairs(plans) do
        last = walkGoal(pl.goal, arrived, deadline, pl.path)
        if last == "arrived" then return true end
        if last == "aborted" or last == "timeout" then break end
    end
    stopMoving()
    log("không đi bộ tới được đích:", last)
    return false, last
end

-- Độ dài đường đi thật tới một đích (nil = không có đường); dùng để chọn cửa dễ tới nhất
local function routeLength(finish, ignore, stopDist, needLos)
    local h = hrp()
    if not h then return nil end
    local goals = approachGoals(finish, ignore, stopDist, needLos)
    for i = 1, math.min(#goals, 2) do
        local p = makePath(h.Position, goals[i])
        if p then return pathLength(p) end
    end
    return nil
end

local function moveTo(target, stopDist, ignore, needLos)
    local hum = humanoid()
    local ov, oldWS
    local want = CFG.WalkSpeedOverride
    if type(want) == "number" and want > 0 and want <= 200 and hum then
        ov, oldWS = want, hum.WalkSpeed
        if oldWS >= 1 then hum.WalkSpeed = ov end
    end
    activeSpeed = ov
    local ok, res, why = pcall(moveToInner, target, stopDist, ignore, needLos)
    activeSpeed = nil
    local hh = humanoid()
    -- chỉ trả WalkSpeed cũ nếu vẫn là giá trị mình đặt (game có thể đã đổi trong lúc đi: sprint, choáng...)
    if ov and hh and oldWS and oldWS >= 1 and hh.WalkSpeed == ov then hh.WalkSpeed = oldWS end
    if not ok then
        log("lỗi khi đi bộ:", res)
        return false, "error"
    end
    return res, why
end

-- ===== Tạo danh sách mua từ một lệnh mẫu =====
local TRANSFORMS = {
    { "identity",        function(s) return s end },
    { "nospace",         function(s) return (s:gsub("%s+", "")) end },
    { "alnum",           function(s) return (s:gsub("[^%w]", "")) end },
    { "lower",           function(s) return s:lower() end },
    { "lowernospace",    function(s) return (s:lower():gsub("%s+", "")) end },
    { "loweralnum",      function(s) return (s:lower():gsub("[^%w]", "")) end },
    { "underscore",      function(s) return (s:gsub("%s+", "_")) end },
    { "underscorelower", function(s) return (s:lower():gsub("%s+", "_")) end },
}

local function describeArgs(tpl)
    local t = {}
    for i = 1, tpl.n do
        local a = tpl.args[i]
        t[#t + 1] = i .. ":" .. a.t .. (a.t == "p" and ("=" .. tostring(a.v):sub(1, 30)) or "")
    end
    return table.concat(t, " | ")
end

-- Trả về "ok", "ambiguous" hoặc nil (không nhận ra tên món trong tham số)
local function tryBuild(tpl)
    for idx = 1, tpl.n do
        local a = tpl.args[idx]
        if a.t == "p" and type(a.v) == "string" then
            for _, nm in ipairs(CFG.ItemNames) do
                local fits = {}
                for _, tr in ipairs(TRANSFORMS) do
                    if tr[2](nm) == a.v then fits[#fits + 1] = tr end
                end
                if #fits > 0 then
                    -- nhiều phép biến đổi cùng khớp nhưng cho kết quả khác nhau ở món khác => mơ hồ
                    for k = 2, #fits do
                        for _, other in ipairs(CFG.ItemNames) do
                            if fits[1][2](other) ~= fits[k][2](other) then return "ambiguous" end
                        end
                    end
                    local fn, out = fits[1][2], {}
                    log("mẫu dùng remote:", table.concat(tpl.remote, "."), tpl.method, "|", describeArgs(tpl))
                    for _, name in ipairs(CFG.ItemNames) do
                        if not CFG.Skip[name] then
                            local copy = HttpService:JSONDecode(HttpService:JSONEncode(tpl))
                            copy.args[idx] = { t = "p", v = fn(name) }
                            copy.label = name
                            out[#out + 1] = copy
                        end
                    end
                    items = out
                    saveItems()
                    log(string.format("đã tạo %d món từ mẫu (tham số %d, kiểu '%s', mẫu: %s)",
                        #out, idx, fits[1][1], nm))
                    return "ok"
                end
            end
        end
    end
    return nil
end

local function buildFromTemplate()
    if #captured == 0 and #items == 0 then
        return log("chưa có lệnh mẫu: bấm Ghi, mua thủ công một món trong danh sách, rồi bấm Tạo từ mẫu")
    end
    for i = #captured, 1, -1 do
        local r = tryBuild(captured[i])
        if r == "ok" then return end
        if r == "ambiguous" then
            return log("mẫu mơ hồ (tên món một từ khớp nhiều dạng). Hãy mua một món nhiều từ,"
                .. " ví dụ Ghost Face Costume, rồi bấm Tạo từ mẫu lại")
        end
    end
    local lastItem = items[#items]
    if lastItem then
        local r = tryBuild(lastItem)
        if r == "ok" then return end
        if r == "ambiguous" then
            return log("mẫu mơ hồ. Hãy ghi lại một món nhiều từ rồi bấm Tạo từ mẫu")
        end
    end
    local sample = captured[#captured] or lastItem
    log("không thấy tên món trong tham số của lệnh mẫu. Tham số: " .. describeArgs(sample))
    log("=> bấm Copy log và gửi cho mình, hoặc ghi từng món bằng Ghi + Lưu món")
end

-- ===== Chuỗi mua =====
-- Gửi một lệnh mua. Trả về ok, err
local function buyOne(it, label)
    local ok, err
    markAction("buy")
    inOwnCall = true
    if CFG.BuyFunction then
        ok, err = pcall(CFG.BuyFunction, label)
    else
        local remote = resolve(it.remote)
        if not remote then
            ok, err = false, "không tìm thấy remote"
        else
            local args = {}
            local missing
            for j = 1, it.n do
                args[j] = dec(it.args[j])
                if args[j] == nil and it.args[j].t == "i" and not missing then
                    missing = j .. ":" .. table.concat(it.args[j].p, ".")
                end
            end
            if missing then
                inOwnCall = false
                return false, "tham số Instance không tìm thấy trong game (" .. missing .. ")"
            end
            ok, err = pcall(function()
                if it.method == "InvokeServer" then
                    return remote:InvokeServer(table.unpack(args, 1, it.n))
                end
                remote:FireServer(table.unpack(args, 1, it.n))
            end)
        end
    end
    inOwnCall = false
    return ok, err
end

local serverOk = 0          -- số lệnh mua được server xác nhận (InvokeServer trả về true) trong lượt mua hiện tại

local function witchPrompt(witch)
    return witch:FindFirstChildWhichIsA("ProximityPrompt", true)
end

-- Vị trí để đứng gần: ưu tiên vị trí của ProximityPrompt (nơi bấm mở shop), không có thì dùng tâm model witch
local function witchPoint(witch)
    local pp = witchPrompt(witch)
    local par = pp and pp.Parent
    if par then
        if par:IsA("BasePart") then return par.Position end
        if par:IsA("Attachment") then return par.WorldPosition end
        if par:IsA("Model") then return par:GetPivot().Position end
    end
    return witch:GetPivot().Position
end

-- Khoảng cách tối đa vẫn coi là "đang đứng cạnh witch" (witch có va chạm nên thường không áp sát tới WitchStopDistance được)
local function witchReach(witch)
    local pp = witchPrompt(witch)
    local r = CFG.WitchStopDistance + 3
    if pp then r = math.min(r, math.max(pp.MaxActivationDistance - 1, CFG.WitchStopDistance)) end
    return r
end

local function nearWitch(witch)
    local h = hrp()
    return h ~= nil and (h.Position - witchPoint(witch)).Magnitude <= witchReach(witch)
end

-- Đoán bảng shop đã mở chưa: có chữ tên món (trong ItemNames) đang hiện trên màn hình
local function shopOpen()
    local pg = lp:FindFirstChildOfClass("PlayerGui")
    if not pg then return false end
    local names = {}
    for _, n in ipairs(CFG.ItemNames) do names[#names + 1] = n:lower() end
    for _, d in ipairs(pg:GetDescendants()) do
        if d:IsA("TextLabel") and d ~= ui.log and d.Text ~= "" then
            local t = d.Text:lower()
            for _, n in ipairs(names) do
                if t:find(n, 1, true) then
                    local vis, c = true, d
                    while c and c ~= pg do
                        if (c:IsA("GuiObject") and not c.Visible) or (c:IsA("ScreenGui") and not c.Enabled) then
                            vis = false
                            break
                        end
                        c = c.Parent
                    end
                    if vis then return true end
                    break
                end
            end
        end
    end
    return false
end

local function moveToWitch(witch)
    if moveTo(CFrame.new(witchPoint(witch)), CFG.WitchStopDistance, witch) then return true end
    -- áp sát tới mức đó có thể bị witch chặn: đã đủ gần để bấm prompt thì vẫn tính là tới nơi
    local h = hrp()
    if h and (h.Position - witchPoint(witch)).Magnitude <= witchReach(witch) then
        log("witch: không áp sát được tới", CFG.WitchStopDistance, "studs nhưng đã đủ gần để bấm prompt")
        return true
    end
    return false
end

local function interactWitch(witch)
    if not CFG.InteractWithWitch then return end
    local pp = witchPrompt(witch)
    if not pp then return log("witch: không thấy ProximityPrompt để mở shop") end
    for attempt = 1, 2 do
        local h = hrp()
        if not h then return end
        local d = (h.Position - witchPoint(witch)).Magnitude
        if d > pp.MaxActivationDistance + 1 then
            log(string.format("witch: đang cách %.1f studs (prompt bấm được trong %.0f): đi sát hơn", d, pp.MaxActivationDistance))
            if not moveToWitch(witch) then return end
        end
        pcall(function()
            if pp.HoldDuration > 0 then
                pp:InputHoldBegin()
                task.wait(pp.HoldDuration + 0.15)
                pp:InputHoldEnd()
            elseif fireproximityprompt then
                fireproximityprompt(pp)
            else
                pp:InputHoldBegin()
                task.wait(0.1)
                pp:InputHoldEnd()
            end
        end)
        task.wait(CFG.AfterInteractDelay)
        if shopOpen() then
            log("witch: bảng shop đã mở")
            return true
        end
        if attempt == 1 then log("witch: chưa thấy bảng shop, bấm lại") end
    end
    log("witch: vẫn chưa thấy bảng shop (có thể không nhận ra được chữ); vẫn thử mua")
    return false
end

-- Bị đánh văng khỏi witch giữa chừng: chờ hết choáng, đi lại tới witch, bấm prompt lại. false nếu không quay lại được.
local function ensureAtWitch(witch)
    for _ = 1, 3 do
        local hum = humanoid()
        if hum and isImmobile(hum) then waitMobile() end
        if not hrp() then return false end
        if nearWitch(witch) then return true end
        log("bị đẩy ra xa witch: đi lại để mua tiếp")
        if not moveToWitch(witch) then return false end
        interactWitch(witch)
    end
    return nearWitch(witch)
end

local function buyAll()
    local witch = findWitch()
    if not witch then log("không tìm thấy witch; đặt CFG.WitchPath"); return false end
    local h0 = hrp()
    local origin = h0 and h0.CFrame
    if not origin then return false end
    if not moveToWitch(witch) then return false end
    interactWitch(witch)

    local list = items
    if CFG.BuyFunction then
        list = {}
        for _, nm in ipairs(CFG.ItemNames) do
            if not CFG.Skip[nm] then list[#list + 1] = { label = nm } end
        end
    end

    -- Có chọn đồ: chỉ mua các món đã chọn (giữ thứ tự ưu tiên của danh sách)
    local picked = next(CFG.Selected) ~= nil
    if picked then
        local filtered = {}
        for _, it in ipairs(list) do
            if it.label and CFG.Selected[it.label] then filtered[#filtered + 1] = it end
        end
        if #filtered == 0 then
            log("đã chọn đồ nhưng không món nào khớp danh sách mua đã lưu (thử Tạo từ mẫu lại)")
        end
        list = filtered
    end
    local repeatBuy = picked and CFG.BuyMax

    local lost = false
    for i, it in ipairs(list) do
        if not (state.enabled or state.testing) or lost then break end
        local label = it.label or ("#" .. i)
        local bought, displacedTries = 0, 0
        while state.enabled or state.testing do
            if not ensureAtWitch(witch) then
                log("không quay lại được witch: dừng lượt mua này (kẹo còn lại giữ cho lần sau)")
                lost = true
                break
            end
            local before = readCandy()
            local price = learnedCost[label] or CFG.Prices[label]
            if (noDeduct[label] or 0) >= 2 then
                if bought == 0 then log("bỏ qua", label, "(2 lần mua không trừ kẹo, có thể đã sở hữu)") end
                break
            elseif before and price and before < price then
                if bought == 0 then log("bỏ qua", label, "(không đủ kẹo; giá:", price .. ")") end
                break
            end
            local again = false
            if bought == 0 and displacedTries == 0 and it.remote then
                log("gửi:", table.concat(it.remote, "."), it.method, "|", describeArgs(it))
            end
            local ok, err = buyOne(it, label)
            if not ok then
                log("lỗi khi mua", label, tostring(err))
                break
            end
            if err ~= nil then log("server trả về:", tostring(err)) end
            if err == false then
                log("mua", label, "-> server từ chối (false)")
                break
            end
            local accepted = (err == true)      -- server xác nhận đã nhận lệnh mua
            jwait(CFG.BuyDelay + CFG.ConfirmDelay)
            local after = readCandy()
            if accepted and before and after and after >= before then
                -- nhãn kẹo có thể cập nhật chậm: chờ thêm tối đa 2.5s
                local tw = os.clock()
                while after >= before and os.clock() - tw < 2.5 and (state.enabled or state.testing) do
                    task.wait(0.25)
                    after = readCandy() or after
                end
            end
            if accepted then serverOk = serverOk + 1 end
            if before and after then
                local d = before - after
                if d > 0 then
                    learnedCost[label] = d
                    noDeduct[label] = 0
                    bought = bought + 1
                    log("mua", label, "-> kẹo", before, "=>", after)
                elseif accepted then
                    -- server nói đã mua nhưng nhãn kẹo chưa đổi: tin server, không tính là "không trừ kẹo", không lặp lại
                    bought = bought + 1
                    log("mua", label, "-> server xác nhận (true) nhưng nhãn kẹo chưa đổi:", before, "=>", after)
                    break
                elseif displacedTries < 3 and (os.clock() - lastHurt < 3 or not nearWitch(witch)) then
                    -- không trừ kẹo vì vừa bị đánh/đẩy ra xa (server có thể từ chối do xa witch): thử lại, không tính là "đã sở hữu"
                    displacedTries = displacedTries + 1
                    again = true
                    log("mua", label, "không trừ kẹo do bị đánh/đẩy ra xa: thử lại", displacedTries .. "/3")
                else
                    if before >= CFG.StrikeMinCandy then
                        noDeduct[label] = (noDeduct[label] or 0) + 1
                    end
                    log("mua", label, "không trừ kẹo", before, "=>", after)
                    break
                end
            else
                bought = bought + 1
                log("mua", label, "(không đọc được kẹo để xác nhận; chỉ mua 1 lần)")
                break
            end
            if not again and (not repeatBuy or bought >= CFG.MaxBuyPerItem) then break end
        end
        if bought > 1 then log("tổng cộng đã mua", bought, "x", label) end
    end
    if CFG.ReturnAfterBuy and hrp() then moveTo(origin, 4) end
    return true
end

-- ===== Gõ cửa xin kẹo =====
-- Nhận diện cửa bằng điểm số (không còn "có chữ candy ở thư mục cha là tính"):
--   * chữ mạnh (knock/trick/treat) ở ActionText > ObjectText/tên prompt > tên cha gần > cha xa
--   * chữ yếu (candy/door/house...) chỉ cộng ít; prompt NPC (model có Humanoid) bị trừ điểm
--   * nhiều prompt giống hệt nhau (một dãy nhà) được cộng điểm
--   * tự học: prompt nào gõ xong kẹo tăng (>= 2 lần) thì "chữ ký" của nó được tin; khi đã học xong chỉ đi gõ đúng loại đó
-- Chọn cửa theo ĐƯỜNG ĐI THẬT (pathfinding), bỏ cửa không có đường (tạm bỏ có tăng dần thời gian chờ).
local doorVisited = {}          -- prompt -> thời điểm gõ gần nhất (có thể là tương lai nếu bị phạt chờ)
local doorBad, doorFails = {}, {}   -- prompt -> hết hạn tạm bỏ / số lần không tới được
local doorSpots = {}            -- vị trí cửa vừa gõ { pos, t }: tránh gõ lại cửa có nhiều prompt
local doorCache, doorAll, doorCacheAt = {}, {}, -1e9
local doorExploring = false     -- true khi chưa prompt nào đủ điểm và đang thử các prompt trùng nhau để tự học
local doorIdleLogAt = -1e9
local doorKnocks = 0

local function lowerStr(s) return tostring(s or ""):lower() end
local function normKey(s) return (lowerStr(s):gsub("[%d%s_%-%.]+", "")) end
local function firstHit(text, list)
    for _, k in ipairs(list) do
        if text:find(k, 1, true) then return k end
    end
    return nil
end

-- Trả về vị trí world của prompt và part để loại khỏi raycast
local function promptPos(pp)
    local p = pp.Parent
    if not p then return nil end
    if p:IsA("BasePart") then return p.Position, p end
    if p:IsA("Attachment") then return p.WorldPosition, p.Parent end
    if p:IsA("Model") then return p:GetPivot().Position, p end
    local b = p:FindFirstAncestorWhichIsA("BasePart")
    if b then return b.Position, b end
end

-- "Chữ ký" của loại prompt (bỏ số/khoảng trắng; ObjectText không dùng vì có thể là tên chủ nhà)
local function doorKey(pp)
    local par = pp.Parent
    local key = normKey(pp.ActionText) .. "|" .. normKey(pp.Name) .. "|" .. (par and par.ClassName or "")
    if pp.ActionText == "" and par then key = key .. "|" .. normKey(par.Name) end
    return key
end

-- Chấm điểm một prompt; trả về điểm và lý do (chuỗi)
local function evaluatePrompt(pp)
    local D = CFG.Door
    if not promptPos(pp) then return -100, "không có part" end
    local act, obj, nm = lowerStr(pp.ActionText), lowerStr(pp.ObjectText), lowerStr(pp.Name)
    local anc, hasHum = {}, false
    local cur, depth = pp.Parent, 0
    while cur and cur ~= workspace and depth < 4 do
        anc[#anc + 1] = cur.Name:lower()
        if cur:IsA("Model") and cur:FindFirstChildOfClass("Humanoid") then hasHum = true end
        cur = cur.Parent
        depth = depth + 1
    end
    local near = act .. " " .. obj .. " " .. nm
    for i = 1, math.min(#anc, 3) do near = near .. " " .. anc[i] end
    local bad = firstHit(near, D.Exclude)
    if bad then return -100, "loại:" .. bad end

    local score, why = 0, {}
    local function add(n, what) score = score + n; why[#why + 1] = what end
    local k
    local textStrong = false
    k = firstHit(act, D.Keywords); if k then add(6, "action:" .. k); textStrong = true end
    k = firstHit(obj, D.Keywords); if k then add(4, "object:" .. k); textStrong = true end
    k = firstHit(nm, D.Keywords); if k then add(4, "tên:" .. k) end
    for i, a in ipairs(anc) do
        k = firstHit(a, D.Keywords)
        if k then add(i == 1 and 3 or (i == 2 and 2 or 1), "cha" .. i .. ":" .. k) end
    end
    k = firstHit(act, D.WeakKeywords); if k then add(2, "action~" .. k) end
    k = firstHit(obj, D.WeakKeywords); if k then add(2, "object~" .. k) end
    k = firstHit(nm, D.WeakKeywords); if k then add(1, "tên~" .. k) end
    for i = 1, math.min(#anc, 2) do
        k = firstHit(anc[i], D.WeakKeywords)
        if k then add(1, "cha" .. i .. "~" .. k) end
    end
    if hasHum and not textStrong then add(-3, "NPC") end   -- prompt của NPC/quái mà không có chữ knock/trick/treat ở text
    return score, table.concat(why, ",")
end

local function scanDoors(force)
    local now = os.clock()
    if not force and #doorCache > 0 and now - doorCacheAt < CFG.Door.RescanEvery then return doorCache end
    local D = CFG.Door
    local entries, groups = {}, {}
    for i, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") and not (lp.Character and d:IsDescendantOf(lp.Character)) then
            local e = { pp = d, key = doorKey(d) }
            if D.Filter then
                local ok, r = pcall(D.Filter, d)
                e.score, e.why = (ok and r == true) and 10 or -100, "Filter"
            else
                e.score, e.why = evaluatePrompt(d)
            end
            if e.score > 0 then groups[e.key] = (groups[e.key] or 0) + 1 end
            entries[#entries + 1] = e
        end
        if i % 5000 == 0 then task.wait() end   -- tránh đơ khung hình khi map lớn
    end
    -- loại prompt đã học là đúng cửa (>= 2 lần kẹo tăng) và có >= 3 prompt cùng loại trên map => chỉ nhận loại đó
    local strictKeys, strict = {}, false
    for key, n in pairs(groups) do
        if (doorSig[key] or 0) >= 2 and n >= 3 then strictKeys[key] = true; strict = true end
    end
    local out = {}
    for _, e in ipairs(entries) do
        local n = groups[e.key] or 0
        local s = e.score
        if s > 0 and not D.Filter then
            if n >= 10 then s = s + 2 elseif n >= 4 then s = s + 1 end
            local okc = doorSig[e.key] or 0
            if okc >= 2 then s = s + 10 elseif okc == 1 then s = s + 3 end
            if (sigFail[e.key] or 0) >= D.BadAfterNoGain and okc == 0 then s = -100 end   -- trick liên tục nên ngưỡng cao
        end
        e.final, e.group = s, n
        e.accepted = s >= D.MinScore and (D.Filter ~= nil or not strict or strictKeys[e.key] == true or s >= 14)
        if e.accepted then out[#out + 1] = e end
    end
    -- chưa prompt nào đủ điểm: thử các prompt lặp lại nhiều lần (một dãy nhà) có chút điểm; gõ xong kẹo tăng thì tự học, không tăng thì tự loại
    if #out == 0 and not D.Filter then
        for _, e in ipairs(entries) do
            if e.final >= D.ExploreScore and e.group >= D.ExploreGroup then
                e.accepted = true
                out[#out + 1] = e
            end
        end
        if #out > 0 and not doorExploring then
            log("dò cửa: chưa prompt nào đủ điểm, thử " .. #out .. " prompt trùng nhau để tự học (xem nút 'Dò cửa')")
        end
        doorExploring = #out > 0
    else
        doorExploring = false
    end
    doorAll, doorCache, doorCacheAt = entries, out, os.clock()
    return out
end

local function doorStop(pp)
    return math.min(CFG.WalkStopDistance, math.max(pp.MaxActivationDistance - 2, 2))
end

local function nearRecent(pos, now)
    for i = #doorSpots, 1, -1 do
        local s = doorSpots[i]
        if now - s.t >= CFG.Door.Revisit then
            table.remove(doorSpots, i)
        elseif (s.pos - pos).Magnitude < 3.5 then
            return true
        end
    end
    return false
end

local function markDoorBad(pp, why)
    local n = (doorFails[pp] or 0) + 1
    doorFails[pp] = n
    local wait = math.min(600, 30 * 2 ^ (n - 1))
    doorBad[pp] = os.clock() + wait
    log(string.format("cửa '%s': tạm bỏ %.0fs (%s)", pp.Parent and pp.Parent.Name or "?", wait, why))
end

-- Chọn cửa: lọc theo điểm/thời gian chờ, lấy vài cửa gần nhất theo đường chim bay rồi so ĐƯỜNG ĐI THẬT.
-- Trả về pp, độ dài đường, số ứng viên
local function nextDoor()
    local h = hrp()
    if not h then return nil end
    local now = os.clock()
    local cands = {}
    for _, e in ipairs(scanDoors()) do
        local pp = e.pp
        if pp.Parent and pp.Enabled and (doorBad[pp] or 0) <= now then
            local last = doorVisited[pp]
            if not last or now - last >= CFG.Door.Revisit then
                local pos = promptPos(pp)
                if pos and not nearRecent(pos, now) then
                    local d = (pos - h.Position).Magnitude
                    if not CFG.Door.MaxDistance or d <= CFG.Door.MaxDistance then
                        cands[#cands + 1] = { pp = pp, pos = pos, d = d }
                    end
                end
            end
        end
    end
    table.sort(cands, function(a, b) return a.d < b.d end)
    local best, bestLen
    local routed, unreachable = 0, 0
    for _, c in ipairs(cands) do
        if routed >= CFG.Door.PlanTop or unreachable >= 8 then break end
        local _, part = promptPos(c.pp)
        local len = routeLength(c.pos, part, doorStop(c.pp), c.pp.RequiresLineOfSight)
        if len then
            routed = routed + 1
            if not bestLen or len < bestLen then best, bestLen = c.pp, len end
        else
            unreachable = unreachable + 1
            markDoorBad(c.pp, "không có đường tới")
        end
    end
    return best, bestLen, #cands
end

-- Đi tới một cửa, gõ (kích prompt), kiểm tra kẹo có tăng không. Mỗi lần gọi xử lý đúng MỘT cửa.
local function knockNext()
    local pp, len = nextDoor()
    if not pp then
        if os.clock() - doorIdleLogAt > 30 then
            doorIdleLogAt = os.clock()
            local n = #scanDoors(true)
            log(n == 0 and "gõ cửa: không thấy prompt cửa nào (bấm 'Dò cửa' để xem điểm của từng prompt)"
                or "gõ cửa: chưa có cửa nào đi tới được hoặc đang chờ gõ lại")
        end
        task.wait(3)
        return false
    end
    local pos, part = promptPos(pp)
    local stop = doorStop(pp)
    local before = readCandy()
    markAction("door")
    log(string.format("tới cửa '%s' (đường đi ~%.0f studs)", pp.Parent and pp.Parent.Name or "?", len or 0))

    local ok, why = moveTo(CFrame.new(pos), stop, part, pp.RequiresLineOfSight)
    if not ok then
        if why ~= "aborted" and why ~= "timeout" then markDoorBad(pp, why or "?") end   -- chết/tắt auto thì không phạt cửa
        return false
    end
    if not (state.enabled and state.doors) or not pp.Parent then return false end

    -- chờ hết choáng, và nếu bị đẩy ra xa trong lúc tới nơi thì đi lại một lần
    local hum = humanoid()
    if hum and isImmobile(hum) then waitMobile() end
    local h = hrp()
    if not h then return false end
    if (h.Position - pos).Magnitude > pp.MaxActivationDistance - 0.5 then
        local ok2 = moveTo(CFrame.new(pos), stop, part, pp.RequiresLineOfSight)
        h = hrp()
        if not (ok2 and h) then return false end
    end
    if not pp.Enabled then
        doorVisited[pp] = os.clock()    -- cửa vừa bị tắt (đã gõ rồi / người khác gõ)
        return false
    end

    markAction("knock")
    local okF, errF = pcall(function()
        if pp.HoldDuration > 0 then
            pp:InputHoldBegin()
            task.wait(pp.HoldDuration + 0.15)
            pp:InputHoldEnd()
        elseif fireproximityprompt then
            fireproximityprompt(pp)
        else
            pp:InputHoldBegin()
            task.wait(0.1)
            pp:InputHoldEnd()
        end
    end)
    doorVisited[pp] = os.clock()
    doorSpots[#doorSpots + 1] = { pos = pos, t = os.clock() }
    if not okF then
        log("gõ cửa lỗi:", tostring(errF))
        return false
    end
    doorKnocks = doorKnocks + 1
    jwait(CFG.Door.AfterKnock)
    local after = readCandy()
    local t0 = os.clock()
    while before and after and after <= before and os.clock() - t0 < CFG.Door.ConfirmExtra and state.enabled do
        task.wait(0.3)      -- kẹo có thể cập nhật chậm: chờ thêm rồi mới kết luận
        after = readCandy()
    end

    local key = doorKey(pp)
    local name = pp.Parent and pp.Parent.Name or "?"
    local gained = before and after and after > before
    -- kẹo không tăng = trúng "trick" (vẫn là cửa đúng). Cửa tự tắt sau khi gõ cũng là bằng chứng đúng cửa.
    local consumed = (not pp.Parent) or (not pp.Enabled)
    if gained or consumed then
        doorFails[pp] = nil
        doorSig[key] = (doorSig[key] or 0) + 1
        if doorSig[key] <= 2 or doorSig[key] % 10 == 0 then saveItems() end
    elseif before and after then
        sigFail[key] = (sigFail[key] or 0) + 1     -- chỉ để loại prompt "gõ rất nhiều lần mà không bao giờ có gì"
    end
    if gained then
        log(string.format("gõ cửa #%d: +%d kẹo (%d/%d) | %s", doorKnocks, after - before, after, CFG.CandyMax, name))
    elseif before and after then
        if CFG.Door.NoGainExtra > 0 then doorVisited[pp] = os.clock() + CFG.Door.NoGainExtra end
        log(string.format("gõ cửa #%d: TRICK, không có kẹo (%d) | %s", doorKnocks, after, name))
    else
        log(string.format("gõ cửa #%d: %s (không đọc được kẹo để xác nhận)", doorKnocks, name))
    end
    return true
end

-- ===== Vòng lặp chính =====
local alive, fails = true, 0
local lastStatusAt = -1e9
task.spawn(function()
    while alive do
        jwait(CFG.CheckInterval)
        if tripped and PROT.TripwireStopsAuto then
            state.enabled = false
            tripped = false
            log("tripwire: có lệnh Kick bị chặn, auto đã tắt")
            if ui.refresh then ui.refresh() end
        end
        if state.enabled and not state.busy and not hrp() then
            task.wait(1.5)      -- đang chết/hồi sinh: chờ nhân vật sẵn sàng
        elseif state.enabled and not state.busy then
            local cur, max = readCandy()
            if os.clock() - lastStatusAt > 20 then
                lastStatusAt = os.clock()
                log(string.format("auto: kẹo %s | gõ cửa %s | %d món", cur and (cur .. "/" .. max)
                    or ("KHÔNG đọc được" .. (candyLabel and (" (nhãn='" .. candyLabel.Text:sub(1, 24) .. "')") or "")),
                    state.doors and "BẬT" or "TẮT", #items))
            end
            if cur and max and cur >= max then
                if #items == 0 and not CFG.BuyFunction then
                    log("kẹo đầy nhưng chưa có món nào được ghi (Ghi -> mua thủ công -> Tạo từ mẫu)")
                    task.wait(10)
                else
                    state.busy = true
                    genv.GPO_CandyShopBusy = true
                    serverOk = 0
                    local ok, err = pcall(buyAll)
                    state.busy = false
                    genv.GPO_CandyShopBusy = false
                    if not ok then log("lỗi:", err) end
                    task.wait(2)
                    local c2, m2 = readCandy()
                    if c2 and m2 and c2 >= m2 and serverOk > 0 then
                        log("server đã xác nhận mua nhưng nhãn kẹo chưa cập nhật: chờ thêm 5s")
                        task.wait(5)
                        c2, m2 = readCandy()
                    end
                    if c2 and m2 and c2 >= m2 then
                        fails = fails + 1
                        log("kẹo vẫn đầy sau khi mua, lần", fails)
                        if fails >= CFG.MaxRetries then
                            log("dừng thử lại; auto tắt")
                            state.enabled = false
                            fails = 0
                            if ui.refresh then ui.refresh() end
                        else
                            task.wait(10)
                        end
                    else
                        fails = 0
                    end
                end
            elseif state.doors then
                state.busy = true
                genv.GPO_CandyShopBusy = true
                local ok, err = pcall(knockNext)
                state.busy = false
                genv.GPO_CandyShopBusy = false
                if not ok then log("lỗi gõ cửa:", err); task.wait(3) end
            end
        end
    end
end)

-- ===== Hành động (dùng chung cho nút và phím) =====
local function toggleAuto()
    state.enabled = not state.enabled
    log("auto:", state.enabled and "BẬT" or "TẮT")
    if ui.refresh then ui.refresh() end
end

local function toggleRecord()
    if not state.recording and not genv.GPO_CS_Hook2 then
        return log("chưa cài được hook nên không ghi được (xem nút Kiểm tra)")
    end
    state.recording = not state.recording
    log("ghi:", state.recording and "BẬT" or "TẮT")
    if ui.refresh then ui.refresh() end
end

local function saveLast()
    local last = captured[#captured]
    if last then
        items[#items + 1] = last
        saveItems()
        log("đã lưu món", #items, table.concat(last.remote, "."), last.method)
    else
        log("chưa bắt được lệnh nào; bật Ghi rồi mua thủ công")
    end
end

local function clearAll()
    items = {}
    captured = {}
    saveItems()
    log("đã xóa danh sách")
end

local function copyLog()
    local text = table.concat(logLines, "\n")
    if setclipboard then
        setclipboard(text)
        log("đã sao chép", #logLines, "dòng log")
    elseif writefile then
        pcall(writefile, "GPO_CS_Log.txt", text)
        log("không có setclipboard; đã ghi log vào file GPO_CS_Log.txt")
    else
        log("không sao chép được (thiếu setclipboard và writefile)")
    end
end

-- Thử đi bộ tới witch rồi về chỗ cũ, không mua gì và không bấm prompt. Bấm lại lần nữa để hủy.
local function testWalk()
    if state.testing then
        state.testing = false
        log("thử đi: đã hủy")
        if ui.refresh then ui.refresh() end
        return
    end
    if state.busy then return log("thử đi: đang bận (auto đang chạy vòng mua)") end
    local witch = findWitch()
    if not witch then return log("thử đi: không tìm thấy witch; đặt CFG.WitchPath") end
    local h0 = hrp()
    if not h0 then return log("thử đi: nhân vật chưa sẵn sàng") end
    local origin = h0.CFrame
    state.testing = true
    state.busy = true
    if ui.refresh then ui.refresh() end
    task.spawn(function()
        local t0 = os.clock()
        local ok, res = pcall(function()
            log("thử đi: bắt đầu đi bộ tới", witch.Name)
            if not moveToWitch(witch) then return false end
            local h = hrp()
            local d = h and (h.Position - witchPoint(witch)).Magnitude or -1
            local el = os.clock() - t0
            local travelled = h and (h.Position - origin.Position).Magnitude or 0
            local hum = humanoid()
            log(string.format("thử đi: TỚI NƠI sau %.1fs, cách witch %.1f studs (WitchStopDistance = %s)",
                el, d, tostring(CFG.WitchStopDistance)))
            log(string.format("thử đi: đường thẳng %.0f studs, trung bình %.1f studs/s, WalkSpeed hiện tại %s",
                travelled, travelled / math.max(el, 0.1), hum and tostring(hum.WalkSpeed) or "?"))
            if CFG.ReturnAfterBuy and state.testing then
                local t1 = os.clock()
                if moveTo(origin, 4) then
                    log(string.format("thử đi: đã về chỗ cũ sau %.1fs", os.clock() - t1))
                end
            end
            return true
        end)
        if not ok then
            log("thử đi: lỗi", res)
        elseif res == false then
            log("thử đi: KHÔNG tới được hoặc bị hủy (xem dòng log phía trên)")
        end
        state.testing = false
        state.busy = false
        if ui.refresh then ui.refresh() end
    end)
end

-- Dò kẹo: liệt kê nơi có thể chứa số kẹo (giá trị/thuộc tính trên player + nhãn chữ trong PlayerGui)
local function probeCandy()
    log("--- dò kẹo ---")
    local pg = lp:FindFirstChildOfClass("PlayerGui")
    local function shown(d)
        local c = d
        while c and c ~= game do
            if c:IsA("GuiObject") and not c.Visible then return false end
            if c:IsA("ScreenGui") and not c.Enabled then return false end
            c = c.Parent
        end
        return true
    end
    local function hit(name)
        local l = tostring(name):lower()
        return l:find("candy", 1, true) or l:find("candies", 1, true) or l:find("kẹo", 1, true)
    end
    local nv = 0
    for k, v in pairs(lp:GetAttributes()) do
        if hit(k) and nv < 8 then nv = nv + 1; log("thuộc tính player:", k, "=", tostring(v)) end
    end
    for _, d in ipairs(lp:GetDescendants()) do
        if nv >= 8 then break end
        if d:IsA("ValueBase") and not (pg and d:IsDescendantOf(pg)) and hit(d.Name) then
            nv = nv + 1
            local ok, val = pcall(function() return d.Value end)
            log("giá trị:", (d:GetFullName():gsub("^Players%.[^%.]+%.", "")), "=", ok and tostring(val) or "?")
        end
    end
    local list = {}
    if pg then
        for _, d in ipairs(pg:GetDescendants()) do
            if (d:IsA("TextLabel") or d:IsA("TextButton")) and d ~= ui.log then
                local txt = d.Text:gsub("<[^>]+>", "")
                local slash = txt:match("%d+%s*/%s*%d+")
                if slash or hit(txt) then
                    local vis = shown(d)
                    local score = (txt:match("/%s*500") and 3 or 0) + (hit(txt) and 2 or 0) + (vis and 1 or 0)
                    list[#list + 1] = { score = score, line = string.format("%s | '%s' | %s",
                        (d:GetFullName():gsub("^Players%.[^%.]+%.PlayerGui%.", "")), txt:sub(1, 36), vis and "hiện" or "ẨN") }
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.score > b.score end)
    for i = 1, math.min(#list, 20) do log("nhãn:", list[i].line) end
    if #list == 0 and nv == 0 then
        log("không thấy gì: mở giao diện có hiện số kẹo (shop/túi đồ) rồi bấm Kiểm tra lại")
    end
end

-- Mua thử: chạy đúng một lượt mua (đi tới witch, mua, quay về) ngay bây giờ, không cần kẹo đầy.
-- Bấm "Dừng thử" (nút Thử đi witch) để hủy giữa chừng.
local function testBuy()
    if state.busy then return log("mua thử: đang bận") end
    if #items == 0 and not CFG.BuyFunction then
        return log("mua thử: chưa có món nào (Ghi -> mua tay -> Tạo từ mẫu)")
    end
    state.testing = true
    state.busy = true
    if ui.refresh then ui.refresh() end
    task.spawn(function()
        log("mua thử: bắt đầu")
        local ok, err = pcall(buyAll)
        if not ok then log("mua thử: lỗi", err) end
        log("mua thử: xong")
        state.testing = false
        state.busy = false
        if ui.refresh then ui.refresh() end
    end)
end

local function selfTest()
    local en = identifyexecutor and select(1, identifyexecutor())
    log("executor:", en or "không rõ")
    log("anti-AFK:", CFG.AntiAFK and "bật" or "tắt", "| đã kích hoạt", afkCount, "lần")
    local cur, max = readCandy()
    log("kẹo:", cur and (cur .. "/" .. max) or "KHÔNG đọc được (đặt CFG.CandyReader)")
    if cur and candyLabel then log("nhãn kẹo đang dùng:", (candyLabel:GetFullName():gsub("^Players%.[^%.]+%.PlayerGui%.", ""))) end
    if not cur then probeCandy() end
    local w = findWitch()
    log("witch:", w and w:GetFullName() or "KHÔNG tìm thấy (đặt CFG.WitchPath)")
    log("món đã lưu:", #items, "| ghi:", state.recording, "| auto:", state.enabled)
    local have = {
        hookmetamethod = hookmetamethod ~= nil,
        getnamecallmethod = getnamecallmethod ~= nil,
        setnamecallmethod = setnamecallmethod ~= nil,
        newcclosure = newcclosure ~= nil,
        checkcaller = checkcaller ~= nil,
        writefile = writefile ~= nil,
        readfile = readfile ~= nil,
        isfile = isfile ~= nil,
        appendfile = appendfile ~= nil,
        fireproximityprompt = fireproximityprompt ~= nil,
        setclipboard = setclipboard ~= nil,
        gethui = gethui ~= nil,
    }
    local missing = {}
    for name, okf in pairs(have) do
        if not okf then missing[#missing + 1] = name end
    end
    table.sort(missing)
    log("thiếu hàm executor:", #missing == 0 and "không" or table.concat(missing, ", "))
end

local function toggleBuyMax()
    CFG.BuyMax = not CFG.BuyMax
    saveItems()
    log("mua hết kẹo cho món đã chọn:", CFG.BuyMax and "BẬT" or "TẮT (mỗi món 1 lần)")
    if ui.refresh then ui.refresh() end
end

local function clearSelection()
    CFG.Selected = {}
    saveItems()
    log("đã bỏ chọn hết: auto mua mỗi món 1 lần theo thứ tự ưu tiên")
    if ui.refreshPicker then ui.refreshPicker() end
end

local function toggleDoors()
    state.doors = not state.doors
    if state.doors then doorCacheAt = -1e9 end
    local note = (state.doors and not state.enabled) and " (cần bật Auto để chạy)" or ""
    log("gõ cửa: " .. (state.doors and "BẬT" or "TẮT") .. note)
    if ui.refresh then ui.refresh() end
end

-- Liệt kê prompt cửa script nhận ra, kèm điểm và lý do; nếu không có thì liệt kê prompt quanh bạn (trong 60 studs) để chỉnh Keywords
local function probeDoors()
    local h = hrp()
    local list = scanDoors(true)
    local learned = {}
    for key, n in pairs(doorSig) do learned[#learned + 1] = key .. " x" .. n end
    log(string.format("dò cửa: nhận %d prompt (điểm tối thiểu %d)%s", #list, CFG.Door.MinScore,
        #learned > 0 and (" | đã học: " .. table.concat(learned, "; ")) or " | chưa học chữ ký nào"))
    local acc, nearAll = {}, {}
    for _, e in ipairs(doorAll) do
        local pos = promptPos(e.pp)
        if pos then
            e.dist = h and (pos - h.Position).Magnitude or math.huge
            if e.accepted then acc[#acc + 1] = e end
            if e.dist <= 60 then nearAll[#nearAll + 1] = e end
        end
    end
    local function byDist(a, b) return a.dist < b.dist end
    table.sort(acc, byDist)
    table.sort(nearAll, byDist)
    for i = 1, math.min(#acc, 3) do
        local e = acc[i]
        local pp = e.pp
        log(string.format("  %.0fst điểm %d (nhóm %d) '%s' '%s' hold=%s act=%s [%s]", e.dist, e.final, e.group,
            pp.ActionText, pp.ObjectText, tostring(pp.HoldDuration), tostring(pp.MaxActivationDistance), e.why))
        log("    " .. pp:GetFullName())
    end
    if #acc == 0 then
        log(string.format("không có prompt nào đủ điểm; trong 60 studs có %d prompt:", #nearAll))
        for i = 1, math.min(#nearAll, 6) do
            local e = nearAll[i]
            log(string.format("  %.0fst điểm %d '%s' '%s' [%s] %s", e.dist, e.final, e.pp.ActionText, e.pp.ObjectText,
                e.why, e.pp:GetFullName()))
        end
        log("=> đứng gần một cửa nhà rồi bấm Dò cửa, sau đó Copy log gửi mình")
    end
end

-- ===== Giao diện cảm ứng =====
local function guiParent()
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then return h end
    end
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and cg then return cg end
    return lp:WaitForChild("PlayerGui")
end

local function buildGui()
    local W, LOGH, ROWH = 270, 104, 34
    local sg = Instance.new("ScreenGui")
    sg.Name = "CS_" .. tostring(math.random(1000, 9999))
    sg.ResetOnSpawn = false
    sg.DisplayOrder = 999
    pcall(function() sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling end)   -- nếu là Global thì nền bảng chọn đồ che mất nút bên trong
    local okP = pcall(function() sg.Parent = guiParent() end)
    if not okP or not sg.Parent then sg.Parent = lp:WaitForChild("PlayerGui") end
    ui.gui = sg

    local function corner(o, r)
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, r)
        c.Parent = o
    end

    local fullH = 28 + LOGH + 5 * ROWH + 46 + 14
    local main = Instance.new("Frame")
    main.Size = UDim2.fromOffset(W, fullH)
    main.Position = UDim2.new(0, 8, 0, 60)
    main.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
    main.BackgroundTransparency = 0.08
    main.BorderSizePixel = 0
    main.Active = true
    main.Parent = sg
    corner(main, 8)

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -34, 0, 28)
    title.BackgroundTransparency = 1
    title.Text = "  GPO Candy Shop"
    title.TextColor3 = Color3.fromRGB(235, 235, 245)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Font = Enum.Font.GothamBold
    title.TextSize = 13
    title.Active = true
    title.Parent = main

    local body = Instance.new("Frame")
    body.Position = UDim2.fromOffset(0, 28)
    body.Size = UDim2.new(1, 0, 1, -28)
    body.BackgroundTransparency = 1
    body.Parent = main

    local minBtn = Instance.new("TextButton")
    minBtn.Size = UDim2.fromOffset(30, 24)
    minBtn.Position = UDim2.new(1, -32, 0, 2)
    minBtn.Text = "–"
    minBtn.TextSize = 16
    minBtn.Font = Enum.Font.GothamBold
    minBtn.TextColor3 = Color3.fromRGB(235, 235, 245)
    minBtn.BackgroundColor3 = Color3.fromRGB(52, 52, 64)
    minBtn.BorderSizePixel = 0
    minBtn.Parent = main
    corner(minBtn, 6)
    minBtn.Activated:Connect(function()
        body.Visible = not body.Visible
        main.Size = UDim2.fromOffset(W, body.Visible and fullH or 28)
    end)

    local lg = Instance.new("TextLabel")
    lg.Position = UDim2.fromOffset(6, 2)
    lg.Size = UDim2.new(1, -12, 0, LOGH)
    lg.BackgroundColor3 = Color3.fromRGB(12, 12, 16)
    lg.BorderSizePixel = 0
    lg.Text = ""
    lg.TextWrapped = true
    lg.ClipsDescendants = true
    lg.TextXAlignment = Enum.TextXAlignment.Left
    lg.TextYAlignment = Enum.TextYAlignment.Bottom
    lg.Font = Enum.Font.Code
    lg.TextSize = 11
    lg.TextColor3 = Color3.fromRGB(210, 235, 210)
    lg.Parent = body
    corner(lg, 6)
    ui.log = lg

    -- kéo thả theo thanh tiêu đề
    local dragging, dragStart, startPos = false, nil, nil
    title.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    conns[#conns + 1] = UIS.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.Touch
            or input.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = input.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end)

    local cellW = (W - 12) / 3
    local y0 = 2 + LOGH + 6
    local function mkBtn(text, col, row, cb)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(cellW - 4, ROWH - 4)
        b.Position = UDim2.fromOffset(6 + col * cellW, y0 + row * ROWH)
        b.Text = text
        b.TextWrapped = true
        b.TextSize = 12
        b.Font = Enum.Font.GothamMedium
        b.TextColor3 = Color3.fromRGB(235, 235, 245)
        b.BackgroundColor3 = Color3.fromRGB(52, 52, 64)
        b.BorderSizePixel = 0
        b.Parent = body
        corner(b, 6)
        b.Activated:Connect(function()
            local ok, e = pcall(cb)
            if not ok then log("lỗi nút:", e) end
        end)
        return b
    end

    local btnAuto = mkBtn("Auto: TẮT", 0, 0, toggleAuto)
    local btnRec = mkBtn("Ghi: TẮT", 1, 0, toggleRecord)
    mkBtn("Lưu món", 2, 0, saveLast)
    mkBtn("Tạo từ mẫu", 0, 1, buildFromTemplate)
    mkBtn("Kiểm tra", 1, 1, selfTest)
    mkBtn("Copy log", 2, 1, copyLog)
    mkBtn("Xóa DS", 0, 2, clearAll)
    mkBtn("Mua thử", 1, 2, testBuy)
    mkBtn("Gỡ", 2, 2, function() genv.GPO_CS_Unload() end)
    local btnTest = mkBtn("Thử đi witch", 0, 3, testWalk)
    local btnDoor = mkBtn("Gõ cửa: TẮT", 1, 3, toggleDoors)
    mkBtn("Dò cửa", 2, 3, probeDoors)
    mkBtn("Chọn đồ", 0, 4, function() if ui.openPicker then ui.openPicker() end end)
    local btnMax = mkBtn("Mua hết: BẬT", 1, 4, toggleBuyMax)
    mkBtn("Bỏ chọn", 2, 4, clearSelection)

    -- bảng chọn đồ mua ở witch (phủ lên bảng chính; bấm "Xong" để lưu và đóng)
    local pop = Instance.new("Frame")
    pop.Size = UDim2.fromOffset(W, 296)
    pop.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
    pop.BorderSizePixel = 0
    pop.Active = true
    pop.Visible = false
    pop.ZIndex = 10
    pop.Parent = sg
    corner(pop, 8)

    local pTitle = Instance.new("TextLabel")
    pTitle.Position = UDim2.fromOffset(6, 4)
    pTitle.Size = UDim2.new(1, -48, 0, 16)
    pTitle.BackgroundTransparency = 1
    pTitle.Text = "Chọn đồ mua ở witch"
    pTitle.TextXAlignment = Enum.TextXAlignment.Left
    pTitle.Font = Enum.Font.GothamBold
    pTitle.TextSize = 13
    pTitle.TextColor3 = Color3.fromRGB(235, 235, 245)
    pTitle.Parent = pop

    local pHint = Instance.new("TextLabel")
    pHint.Position = UDim2.fromOffset(6, 21)
    pHint.Size = UDim2.new(1, -12, 0, 32)
    pHint.BackgroundTransparency = 1
    pHint.Text = "Chọn món: khi 500/500 sẽ mua hết số kẹo cho món đó. Không chọn gì: mua mỗi món 1 lần. Số sau dấu · là giá đã học."
    pHint.TextWrapped = true
    pHint.TextXAlignment = Enum.TextXAlignment.Left
    pHint.TextYAlignment = Enum.TextYAlignment.Top
    pHint.Font = Enum.Font.Gotham
    pHint.TextSize = 10
    pHint.TextColor3 = Color3.fromRGB(170, 170, 190)
    pHint.Parent = pop

    local pClose = Instance.new("TextButton")      -- nút X luôn nằm góc trên phải, không phụ thuộc chiều cao màn hình
    pClose.Position = UDim2.new(1, -38, 0, 2)
    pClose.Size = UDim2.fromOffset(32, 24)
    pClose.Text = "X"
    pClose.Font = Enum.Font.GothamBold
    pClose.TextSize = 14
    pClose.TextColor3 = Color3.fromRGB(255, 255, 255)
    pClose.BackgroundColor3 = Color3.fromRGB(170, 60, 60)
    pClose.BorderSizePixel = 0
    pClose.Parent = pop
    corner(pClose, 6)
    pClose.Activated:Connect(function()
        pop.Visible = false
        saveItems()
    end)

    local scroll = Instance.new("ScrollingFrame")
    scroll.Position = UDim2.fromOffset(6, 56)
    scroll.Size = UDim2.new(1, -12, 1, -100)      -- chiếm phần còn lại giữa phần chữ và hàng nút dưới
    scroll.BackgroundColor3 = Color3.fromRGB(12, 12, 16)
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = 6
    scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.Parent = pop
    corner(scroll, 6)
    local lay = Instance.new("UIListLayout")
    lay.Padding = UDim.new(0, 3)
    lay.Parent = scroll

    local rowBtns = {}
    local OFFC, ONC = Color3.fromRGB(52, 52, 64), Color3.fromRGB(40, 130, 70)
    local function refreshPicker()
        for name, b in pairs(rowBtns) do
            local on = CFG.Selected[name]
            local cost = learnedCost[name] or CFG.Prices[name]
            b.Text = (on and "[x] " or "[  ] ") .. name .. (cost and ("  · " .. cost) or "")
            b.BackgroundColor3 = on and ONC or OFFC
        end
    end
    for _, name in ipairs(CFG.ItemNames) do
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, -8, 0, 30)
        b.TextXAlignment = Enum.TextXAlignment.Left
        b.TextTruncate = Enum.TextTruncate.AtEnd
        b.Font = Enum.Font.GothamMedium
        b.TextSize = 11
        b.TextColor3 = Color3.fromRGB(235, 235, 245)
        b.BorderSizePixel = 0
        b.AutoButtonColor = true
        b.Parent = scroll
        corner(b, 5)
        b.Activated:Connect(function()
            CFG.Selected[name] = (not CFG.Selected[name]) or nil
            refreshPicker()
        end)
        rowBtns[name] = b
    end
    ui.refreshPicker = refreshPicker
    refreshPicker()

    local function pBtn(text, x, w, cb)
        local b = Instance.new("TextButton")
        b.Position = UDim2.new(0, x, 1, -38)
        b.Size = UDim2.fromOffset(w, 32)
        b.Text = text
        b.Font = Enum.Font.GothamMedium
        b.TextSize = 12
        b.TextColor3 = Color3.fromRGB(235, 235, 245)
        b.BackgroundColor3 = Color3.fromRGB(52, 52, 64)
        b.BorderSizePixel = 0
        b.Parent = pop
        corner(b, 6)
        b.Activated:Connect(function() local ok, e = pcall(cb); if not ok then log("lỗi nút:", e) end end)
    end
    local pw = (W - 12 - 8) / 3
    pBtn("Chọn hết", 6, pw, function()
        for _, n in ipairs(CFG.ItemNames) do CFG.Selected[n] = true end
        refreshPicker()
    end)
    pBtn("Bỏ hết", 6 + pw + 4, pw, function() CFG.Selected = {}; refreshPicker() end)
    pBtn("Xong", 6 + 2 * (pw + 4), pw, function()
        pop.Visible = false
        saveItems()
        local n, names = 0, {}
        for _, nm in ipairs(CFG.ItemNames) do
            if CFG.Selected[nm] then n = n + 1; names[#names + 1] = nm end
        end
        log(n == 0 and "chưa chọn món nào: mỗi món sẽ mua 1 lần" or ("đã chọn " .. n .. " món: " .. table.concat(names, ", ")))
    end)
    for _, d in ipairs(pop:GetDescendants()) do
        if d:IsA("GuiObject") then d.ZIndex = 11 end     -- luôn nằm trên nền của bảng
    end
    ui.openPicker = function()
        if pop.Visible then          -- bấm "Chọn đồ" lần nữa = đóng
            pop.Visible = false
            saveItems()
            return
        end
        local vp = sg.AbsoluteSize
        local h = math.clamp(296, 170, math.max(170, vp.Y - 8))
        pop.Size = UDim2.fromOffset(W, h)
        local x = math.clamp(main.Position.X.Offset, 0, math.max(0, vp.X - W))
        local y = math.clamp(main.Position.Y.Offset, 0, math.max(0, vp.Y - h))
        pop.Position = UDim2.fromOffset(x, y)
        pop.Visible = true
        refreshPicker()
    end

    -- thanh kéo tốc độ đi bộ (kéo hết bên trái = mặc định của game)
    local sy = y0 + 5 * ROWH + 2
    local speedLabel = Instance.new("TextLabel")
    speedLabel.Position = UDim2.fromOffset(6, sy)
    speedLabel.Size = UDim2.new(1, -12, 0, 16)
    speedLabel.BackgroundTransparency = 1
    speedLabel.TextXAlignment = Enum.TextXAlignment.Left
    speedLabel.Font = Enum.Font.GothamMedium
    speedLabel.TextSize = 12
    speedLabel.TextColor3 = Color3.fromRGB(235, 235, 245)
    speedLabel.Parent = body

    local track = Instance.new("Frame")
    track.Position = UDim2.fromOffset(14, sy + 30)
    track.Size = UDim2.new(1, -28, 0, 6)
    track.BackgroundColor3 = Color3.fromRGB(70, 70, 86)
    track.BorderSizePixel = 0
    track.Parent = body
    corner(track, 3)

    local knob = Instance.new("Frame")
    knob.AnchorPoint = Vector2.new(0.5, 0.5)
    knob.Size = UDim2.fromOffset(20, 20)
    knob.Position = UDim2.new(0, 0, 0.5, 0)
    knob.BackgroundColor3 = Color3.fromRGB(90, 170, 120)
    knob.BorderSizePixel = 0
    knob.Parent = track
    corner(knob, 10)

    local hit = Instance.new("TextButton")
    hit.Position = UDim2.fromOffset(6, sy + 16)
    hit.Size = UDim2.new(1, -12, 0, 34)
    hit.BackgroundTransparency = 1
    hit.Text = ""
    hit.AutoButtonColor = false
    hit.Parent = body

    ui.refreshSpeed = function()
        local v = CFG.WalkSpeedOverride
        local frac = type(v) == "number" and math.clamp(v / CFG.SpeedSliderMax, 0, 1) or 0
        knob.Position = UDim2.new(frac, 0, 0.5, 0)
        speedLabel.Text = type(v) == "number" and ("Tốc độ đi bộ: " .. v) or "Tốc độ đi bộ: mặc định của game"
    end

    local function setFromX(x)
        local w = track.AbsoluteSize.X
        if w <= 0 then return end
        local frac = math.clamp((x - track.AbsolutePosition.X) / w, 0, 1)
        local v = math.floor(frac * CFG.SpeedSliderMax + 0.5)
        CFG.WalkSpeedOverride = v > 0 and v or nil
        ui.refreshSpeed()
    end

    local sliding = false
    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            sliding = true
            setFromX(input.Position.X)
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End and sliding then
                    sliding = false
                    saveItems()
                    log("tốc độ đi bộ:", CFG.WalkSpeedOverride or "mặc định của game")
                end
            end)
        end
    end)
    conns[#conns + 1] = UIS.InputChanged:Connect(function(input)
        if sliding and (input.UserInputType == Enum.UserInputType.Touch
            or input.UserInputType == Enum.UserInputType.MouseMovement) then
            setFromX(input.Position.X)
        end
    end)
    ui.refreshSpeed()

    local ON, OFF = Color3.fromRGB(40, 130, 70), Color3.fromRGB(52, 52, 64)
    ui.refresh = function()
        btnAuto.Text = state.enabled and "Auto: BẬT" or "Auto: TẮT"
        btnAuto.BackgroundColor3 = state.enabled and ON or OFF
        btnRec.Text = state.recording and "Ghi: BẬT" or "Ghi: TẮT"
        btnRec.BackgroundColor3 = state.recording and Color3.fromRGB(170, 60, 60) or OFF
        btnTest.Text = state.testing and "Dừng thử" or "Thử đi witch"
        btnTest.BackgroundColor3 = state.testing and Color3.fromRGB(170, 120, 40) or OFF
        btnDoor.Text = state.doors and "Gõ cửa: BẬT" or "Gõ cửa: TẮT"
        btnDoor.BackgroundColor3 = state.doors and ON or OFF
        btnMax.Text = CFG.BuyMax and "Mua hết: BẬT" or "Mua hết: TẮT"
        btnMax.BackgroundColor3 = CFG.BuyMax and ON or OFF
    end
    ui.refresh()
end

local okGui, errGui = pcall(buildGui)
if not okGui then
    log("không tạo được giao diện:", errGui, "(vẫn dùng được phím F6/F7/F8/F10/Home)")
end

-- ===== Phím (khi có bàn phím) =====
conns[#conns + 1] = UIS.InputBegan:Connect(function(input, processed)
    if processed then return end
    local k = input.KeyCode
    if k == CFG.Keys.Toggle then toggleAuto()
    elseif k == CFG.Keys.Record then toggleRecord()
    elseif k == CFG.Keys.SaveLast then saveLast()
    elseif k == CFG.Keys.BuildTemplate then buildFromTemplate()
    elseif k == CFG.Keys.Clear then clearAll()
    elseif k == CFG.Keys.Door then toggleDoors()
    end
end)

genv.GPO_CS_Unload = function()
    alive = false
    state.enabled = false
    state.recording = false
    state.testing = false
    state.doors = false
    genv.GPO_CS_OnRemote = nil
    genv.GPO_CS_Guard = nil
    for _, c in ipairs(conns) do c:Disconnect() end
    if ui.gui then pcall(function() ui.gui:Destroy() end) end
    ui.log = nil
    ui.refresh = nil
    ui.refreshSpeed = nil
    ui.refreshPicker = nil
    ui.openPicker = nil
end

loadItems()
if ui.refreshSpeed then ui.refreshSpeed() end
printProtectionStatus()
log("sẵn sàng. Bấm 'Kiểm tra' trước.")
