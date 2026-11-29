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
    WalkStopDistance = 6,           -- dừng khi cách witch bấy nhiêu studs (chưa tinh chỉnh; nên nhỏ hơn MaxActivationDistance của prompt)
    WalkApproachRadius = 5,         -- nếu không có đường tới đúng chỗ witch, thử 8 điểm quanh witch ở bán kính này
    WalkWaypointTimeout = 4,        -- giây tối đa cho mỗi waypoint trước khi coi là kẹt (chưa tinh chỉnh)
    WalkMaxRetries = 5,             -- số lần tính lại đường cho mỗi điểm đích
    WalkTotalTimeout = 90,          -- giây tối đa cho cả chặng đi
    WalkAgent = { AgentRadius = 2, AgentHeight = 5, AgentCanJump = true, AgentCanClimb = true,
                  WaypointSpacing = 12 },  -- chung chung, chưa chỉnh theo nhân vật GPO; spacing lớn = ít waypoint, đi mượt hơn
    WalkReachRadius = 3,            -- coi là đã tới waypoint khi cách bấy nhiêu studs (theo mặt phẳng) rồi đi tiếp ngay, không dừng
    WalkSpeedOverride = nil,        -- nil = giữ WalkSpeed của game. Đặt số (vd 24) để tạm đổi WalkSpeed lúc đi rồi khôi phục;
                                    -- game có thể ghi đè lại hoặc kiểm tra tốc độ, chưa kiểm chứng trong GPO
                                    -- (thanh kéo trong menu cũng đổi giá trị này và được lưu vào file)
    SpeedSliderMax = 50,            -- giá trị lớn nhất của thanh kéo tốc độ trong menu (chưa tinh chỉnh)
    ReturnAfterBuy = true,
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

    -- Gõ cửa xin kẹo. Script tìm ProximityPrompt có chữ khớp Keywords (ActionText/ObjectText/tên cha).
    -- Chưa biết prompt gõ cửa trong GPO tên gì: bấm "Dò cửa" xem log, rồi chỉnh Keywords/Filter.
    Door = {
        Keywords = { "knock", "trick", "treat", "candy" },
        Exclude = { "witch", "shop" },   -- bỏ qua prompt có các chữ này
        Filter = nil,                    -- function(prompt) return true/false end; nếu đặt thì dùng thay Keywords/Exclude
        Revisit = 120,                   -- giây trước khi gõ lại cùng một cửa (chưa biết thời gian hồi của game)
        NoGainExtra = 300,               -- gõ mà kẹo không tăng: chờ thêm bấy nhiêu giây trước khi thử lại cửa đó
        AfterKnock = 1.2,                -- chờ sau mỗi lần gõ (có jitter) để kẹo cập nhật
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
local captured = {}         -- các lệnh remote vừa bắt được khi đang ghi
local rate = {}             -- chống spam: remote -> danh sách thời điểm
local spamBlocked = {}
local inOwnCall = false     -- true khi chính script đang gọi remote (để hook bỏ qua)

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
    local ok, err = pcall(writefile, CFG.SaveFile, HttpService:JSONEncode({ items = items, speed = CFG.WalkSpeedOverride or 0 }))
    if not ok then log("lưu file lỗi:", err) end
end

local function loadItems()
    if not (isfile and readfile and isfile(CFG.SaveFile)) then return end
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(CFG.SaveFile)) end)
    if ok and type(data) == "table" and type(data.items) == "table" then
        items = data.items
        log("đã nạp", #items, "món từ file")
        if type(data.speed) == "number" then
            if data.speed > 0 and data.speed <= 200 then
                CFG.WalkSpeedOverride = data.speed
            elseif data.speed == 0 then
                CFG.WalkSpeedOverride = nil
            end
        end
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
    log("bắt:", table.concat(p, "."), method, "args:", n)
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

local function groundAt(pos, ignore)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local ex = {}
    if lp.Character then ex[#ex + 1] = lp.Character end
    if ignore then ex[#ex + 1] = ignore end
    params.FilterDescendantsInstances = ex
    local r = workspace:Raycast(pos + Vector3.new(0, 8, 0), Vector3.new(0, -40, 0), params)
    return r and r.Position or pos
end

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

-- Đi tới một waypoint; true nếu tới nơi, false nếu hết giờ, kẹt hoặc bị tắt auto.
-- Không chờ MoveToFinished (gây dừng-chạy ở mỗi waypoint): coi là tới khi cách <= WalkReachRadius rồi đi tiếp.
local function stepTo(hum, pos, timeout)
    hum:MoveTo(pos)
    local t0 = os.clock()
    while canWalk() and os.clock() - t0 < timeout do
        local h = hrp()
        if not h then return false end
        local dx, dz = h.Position.X - pos.X, h.Position.Z - pos.Z
        if math.sqrt(dx * dx + dz * dz) <= CFG.WalkReachRadius and math.abs(h.Position.Y - pos.Y) < 8 then
            return true
        end
        task.wait(0.03)
    end
    return false
end

-- Đi bộ theo đường tới goal; thành công khi cách finishPos <= stopDist.
-- Trả về "arrived" | "nopath" | "stuck" | "timeout" | "aborted"
local function walkPathTo(goal, finishPos, stopDist, deadline)
    local retries = 0
    while canWalk() and os.clock() < deadline do
        local h = hrp()
        if (h.Position - finishPos).Magnitude <= stopDist then return "arrived" end
        local path = PathfindingService:CreatePath(CFG.WalkAgent)
        local okc = pcall(function() path:ComputeAsync(h.Position, goal) end)
        if not okc or path.Status ~= Enum.PathStatus.Success then return "nopath" end
        for _, wp in ipairs(path:GetWaypoints()) do
            local hum = humanoid()
            if not canWalk() or not hum then return "aborted" end
            if wp.Action == Enum.PathWaypointAction.Jump then hum.Jump = true end
            if not stepTo(hum, wp.Position, CFG.WalkWaypointTimeout) then break end
            local hh = hrp()
            if hh and (hh.Position - finishPos).Magnitude <= stopDist then return "arrived" end
        end
        retries = retries + 1
        if retries > CFG.WalkMaxRetries then return "stuck" end
    end
    return canWalk() and "timeout" or "aborted"
end

-- target: CFrame đích. stopDist: dừng khi cách target.Position bấy nhiêu studs.
-- ignore: (tùy chọn) Instance của witch; nếu có và không có đường tới đúng chỗ đó thì thử các điểm quanh nó.
local function moveToInner(target, stopDist, ignore)
    if not hrp() then return false end
    local finish = target.Position
    if finish ~= finish or finish.Magnitude > 1e6 then
        log("vị trí đích không hợp lệ")
        return false
    end
    markAction("move")
    local candidates = { finish }
    if ignore then
        for k = 0, 7 do
            local a = k * math.pi / 4
            candidates[#candidates + 1] = groundAt(
                finish + Vector3.new(math.cos(a), 0, math.sin(a)) * CFG.WalkApproachRadius, ignore)
        end
    end
    local deadline = os.clock() + CFG.WalkTotalTimeout
    local last = "nopath"
    for _, goal in ipairs(candidates) do
        last = walkPathTo(goal, finish, stopDist, deadline)
        if last == "arrived" then return true end
        if last == "aborted" or last == "timeout" then break end
    end
    stopMoving()
    log("không đi bộ tới được đích:", last)
    return false
end

local function moveTo(target, stopDist, ignore)
    local hum = humanoid()
    local oldWS
    local ov = CFG.WalkSpeedOverride
    if type(ov) == "number" and ov > 0 and ov <= 200 and hum then
        oldWS = hum.WalkSpeed
        hum.WalkSpeed = ov
    end
    local ok, res = pcall(moveToInner, target, stopDist, ignore)
    local hh = humanoid()
    if oldWS and hh then hh.WalkSpeed = oldWS end
    if not ok then
        log("lỗi khi đi bộ:", res)
        return false
    end
    return res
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
local learnedCost, noDeduct = {}, {}

local function buyAll()
    local witch = findWitch()
    if not witch then log("không tìm thấy witch; đặt CFG.WitchPath"); return false end
    local h0 = hrp()
    local origin = h0 and h0.CFrame
    if not origin then return false end
    if not moveTo(witch:GetPivot(), CFG.WalkStopDistance, witch) then return false end
    if CFG.InteractWithWitch and fireproximityprompt then
        local pp = witch:FindFirstChildWhichIsA("ProximityPrompt", true)
        if pp then pcall(fireproximityprompt, pp); task.wait(CFG.AfterInteractDelay) end
    end

    local list = items
    if CFG.BuyFunction then
        list = {}
        for _, nm in ipairs(CFG.ItemNames) do
            if not CFG.Skip[nm] then list[#list + 1] = { label = nm } end
        end
    end

    for i, it in ipairs(list) do
        if not state.enabled then break end
        local label = it.label or ("#" .. i)
        local before = readCandy()
        if (noDeduct[label] or 0) >= 2 then
            log("bỏ qua", label, "(2 lần mua không trừ kẹo, có thể đã sở hữu)")
        elseif before and learnedCost[label] and before < learnedCost[label] then
            log("bỏ qua", label, "(không đủ kẹo; giá học được:", learnedCost[label] .. ")")
        else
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
                    for j = 1, it.n do args[j] = dec(it.args[j]) end
                    ok, err = pcall(function()
                        if it.method == "InvokeServer" then
                            return remote:InvokeServer(table.unpack(args, 1, it.n))
                        end
                        remote:FireServer(table.unpack(args, 1, it.n))
                    end)
                end
            end
            inOwnCall = false
            if not ok then
                log("lỗi khi mua", label, tostring(err))
            else
                jwait(CFG.BuyDelay + CFG.ConfirmDelay)
                local after = readCandy()
                if before and after then
                    local d = before - after
                    if d > 0 then
                        learnedCost[label] = d
                        noDeduct[label] = 0
                    elseif before >= CFG.StrikeMinCandy then
                        noDeduct[label] = (noDeduct[label] or 0) + 1
                    end
                    log("mua", label, "-> kẹo", before, "=>", after)
                else
                    log("mua", label, "(không đọc được kẹo để xác nhận)")
                end
            end
        end
    end
    if CFG.ReturnAfterBuy and hrp() then moveTo(origin, 4) end
    return true
end

-- ===== Gõ cửa xin kẹo =====
local doorVisited = {}          -- prompt -> thời điểm gõ gần nhất (có thể là tương lai nếu bị phạt chờ)
local doorCache, doorCacheAt = {}, -1e9
local doorIdleLogAt = -1e9
local doorKnocks = 0

local function promptText(pp)
    local parts = { pp.ActionText, pp.ObjectText, pp.Name }
    local cur, depth = pp.Parent, 0
    while cur and cur ~= workspace and depth < 4 do
        parts[#parts + 1] = cur.Name
        cur = cur.Parent
        depth = depth + 1
    end
    return table.concat(parts, " "):lower()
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

local function isDoorPrompt(pp)
    if CFG.Door.Filter then
        local ok, r = pcall(CFG.Door.Filter, pp)
        return ok and r == true
    end
    local txt = promptText(pp)
    for _, bad in ipairs(CFG.Door.Exclude) do
        if txt:find(bad, 1, true) then return false end
    end
    for _, kw in ipairs(CFG.Door.Keywords) do
        if txt:find(kw, 1, true) then return true end
    end
    return false
end

local function scanDoors(force)
    local now = os.clock()
    if not force and #doorCache > 0 and now - doorCacheAt < CFG.Door.RescanEvery then return doorCache end
    local out = {}
    for i, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") and not (lp.Character and d:IsDescendantOf(lp.Character)) and isDoorPrompt(d) then
            out[#out + 1] = d
        end
        if i % 5000 == 0 then task.wait() end   -- tránh đơ khung hình khi map lớn
    end
    doorCache, doorCacheAt = out, os.clock()
    return out
end

-- Cửa gần nhất chưa gõ (hoặc đã hết thời gian chờ gõ lại)
local function nextDoor()
    local h = hrp()
    if not h then return nil end
    local now, best, bestD = os.clock(), nil, math.huge
    for _, pp in ipairs(scanDoors()) do
        if pp.Parent and pp.Enabled then
            local last = doorVisited[pp]
            if not last or now - last >= CFG.Door.Revisit then
                local pos = promptPos(pp)
                if pos then
                    local d = (pos - h.Position).Magnitude
                    if d < bestD and (not CFG.Door.MaxDistance or d <= CFG.Door.MaxDistance) then
                        best, bestD = pp, d
                    end
                end
            end
        end
    end
    return best, bestD
end

-- Đi tới một cửa, gõ (kích prompt), kiểm tra kẹo có tăng không. Mỗi lần gọi xử lý đúng MỘT cửa.
local function knockNext()
    local pp = nextDoor()
    if not pp then
        if os.clock() - doorIdleLogAt > 30 then
            doorIdleLogAt = os.clock()
            local n = #scanDoors(true)
            log(n == 0 and "gõ cửa: không thấy prompt cửa nào (bấm 'Dò cửa' để xem prompt quanh bạn)"
                or "gõ cửa: hết cửa chưa gõ, đợi hết thời gian chờ gõ lại")
        end
        task.wait(3)
        return false
    end
    local pos, part = promptPos(pp)
    local stop = math.min(CFG.WalkStopDistance, math.max(pp.MaxActivationDistance - 2, 2))
    local before = readCandy()
    markAction("door")
    if not moveTo(CFrame.new(pos), stop, part) then
        doorVisited[pp] = os.clock()    -- không đi tới được: tạm bỏ qua cửa này
        return false
    end
    if not (state.enabled and state.doors) or not pp.Parent then return false end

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
    if not okF then
        log("gõ cửa lỗi:", tostring(errF))
        return false
    end
    doorKnocks = doorKnocks + 1
    jwait(CFG.Door.AfterKnock)
    local after = readCandy()
    if before and after then
        if after > before then
            log(string.format("gõ cửa #%d: +%d kẹo (%d/%d) | %s", doorKnocks, after - before, after,
                CFG.CandyMax, pp.Parent.Name))
        else
            doorVisited[pp] = os.clock() + CFG.Door.NoGainExtra
            log(string.format("gõ cửa #%d: kẹo không tăng (%d) | %s, tạm bỏ cửa này", doorKnocks, after, pp.Parent.Name))
        end
    else
        log(string.format("gõ cửa #%d: %s (không đọc được kẹo để xác nhận)", doorKnocks, pp.Parent.Name))
    end
    return true
end

-- ===== Vòng lặp chính =====
local alive, fails = true, 0
task.spawn(function()
    while alive do
        jwait(CFG.CheckInterval)
        if tripped and PROT.TripwireStopsAuto then
            state.enabled = false
            tripped = false
            log("tripwire: có lệnh Kick bị chặn, auto đã tắt")
            if ui.refresh then ui.refresh() end
        end
        if state.enabled and not state.busy then
            local cur, max = readCandy()
            if cur and max and cur >= max then
                if #items == 0 and not CFG.BuyFunction then
                    log("kẹo đầy nhưng chưa có món nào được ghi (Ghi -> mua thủ công -> Tạo từ mẫu)")
                    task.wait(10)
                else
                    state.busy = true
                    genv.GPO_CandyShopBusy = true
                    local ok, err = pcall(buyAll)
                    state.busy = false
                    genv.GPO_CandyShopBusy = false
                    if not ok then log("lỗi:", err) end
                    task.wait(2)
                    local c2, m2 = readCandy()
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
            if not moveTo(witch:GetPivot(), CFG.WalkStopDistance, witch) then return false end
            local h = hrp()
            local d = h and (h.Position - witch:GetPivot().Position).Magnitude or -1
            local el = os.clock() - t0
            local travelled = h and (h.Position - origin.Position).Magnitude or 0
            local hum = humanoid()
            log(string.format("thử đi: TỚI NƠI sau %.1fs, cách witch %.1f studs (WalkStopDistance = %s)",
                el, d, tostring(CFG.WalkStopDistance)))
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

local function selfTest()
    local en = identifyexecutor and select(1, identifyexecutor())
    log("executor:", en or "không rõ")
    local cur, max = readCandy()
    log("kẹo:", cur and (cur .. "/" .. max) or "KHÔNG đọc được (đặt CFG.CandyReader)")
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

local function toggleDoors()
    state.doors = not state.doors
    if state.doors then doorCacheAt = -1e9 end
    local note = (state.doors and not state.enabled) and " (cần bật Auto để chạy)" or ""
    log("gõ cửa: " .. (state.doors and "BẬT" or "TẮT") .. note)
    if ui.refresh then ui.refresh() end
end

-- Liệt kê prompt cửa script nhận ra; nếu không có thì liệt kê mọi prompt trong 60 studs để chỉnh Keywords
local function probeDoors()
    local h = hrp()
    local list = scanDoors(true)
    log("dò cửa: khớp", #list, "prompt")
    local rows = {}
    for _, pp in ipairs(list) do
        local pos = promptPos(pp)
        rows[#rows + 1] = { pp = pp, d = (h and pos) and (pos - h.Position).Magnitude or math.huge }
    end
    table.sort(rows, function(a, b) return a.d < b.d end)
    for i = 1, math.min(#rows, 4) do
        local pp = rows[i].pp
        log(string.format("  %.0fst %s '%s' '%s' hold=%s", rows[i].d, pp:GetFullName(), pp.ActionText, pp.ObjectText,
            tostring(pp.HoldDuration)))
    end
    if #rows == 0 and h then
        local near = {}
        for _, d in ipairs(workspace:GetDescendants()) do
            if d:IsA("ProximityPrompt") then
                local pos = promptPos(d)
                if pos and (pos - h.Position).Magnitude <= 60 then near[#near + 1] = d end
            end
        end
        log("không khớp prompt nào; trong 60 studs có", #near, "prompt:")
        for i = 1, math.min(#near, 6) do
            log(string.format("  %s '%s' '%s'", near[i]:GetFullName(), near[i].ActionText, near[i].ObjectText))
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
    local okP = pcall(function() sg.Parent = guiParent() end)
    if not okP or not sg.Parent then sg.Parent = lp:WaitForChild("PlayerGui") end
    ui.gui = sg

    local function corner(o, r)
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, r)
        c.Parent = o
    end

    local fullH = 28 + LOGH + 4 * ROWH + 46 + 14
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
    mkBtn("Protection", 1, 2, printProtectionStatus)
    mkBtn("Gỡ", 2, 2, function() genv.GPO_CS_Unload() end)
    local btnTest = mkBtn("Thử đi witch", 0, 3, testWalk)
    local btnDoor = mkBtn("Gõ cửa: TẮT", 1, 3, toggleDoors)
    mkBtn("Dò cửa", 2, 3, probeDoors)

    -- thanh kéo tốc độ đi bộ (kéo hết bên trái = mặc định của game)
    local sy = y0 + 4 * ROWH + 2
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
end

loadItems()
if ui.refreshSpeed then ui.refreshSpeed() end
printProtectionStatus()
log("sẵn sàng. Bấm 'Kiểm tra' trước.")
