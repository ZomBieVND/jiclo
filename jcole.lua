--!nocheck
-- GPO Halloween (bản mobile): khi kẹo đầy (500/500) tự đến witch, mua các món đã chọn, rồi quay về.
-- Luau executor script. Chưa được chạy thử trong game.
--
-- Điều khiển bằng bảng nút trên màn hình (kéo thanh tiêu đề để di chuyển, nút "–" để thu nhỏ).
-- Phím tắt cho bàn phím vẫn còn: F6 auto, F7 ghi, F8 lưu món, F10 tạo từ mẫu, Home xóa.
--
-- Cách dùng nhanh:
--   1. Bấm "Kiểm tra" xem đọc được kẹo, tìm được witch, executor có đủ hàm không.
--   2. Đến witch, bấm "Ghi", mua thủ công MỘT món nhiều từ (vd Ghost Face Costume),
--      bấm "Tạo từ mẫu", rồi bấm "Ghi" lần nữa để tắt ghi.
--   3. Bấm "Auto" để bật.
--   Cần gửi log cho mình: bấm "Copy log" rồi dán vào chat.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")

local CFG = {
    CandyMax = 500,                 -- từ yêu cầu: "500/500"
    SaveFile = "GPO_CandyShop.json",
    CheckInterval = 1,
    BuyDelay = 0.6,                 -- giây giữa hai lần mua (chưa tinh chỉnh)
    ConfirmDelay = 0.4,             -- chờ kẹo cập nhật sau mỗi lần mua (chưa tinh chỉnh)
    StrikeMinCandy = 250,           -- chỉ tính "mua không trừ kẹo" khi kẹo >= số này (chưa tinh chỉnh)
    MoveMode = "tween",             -- "tween" | "teleport"
    TweenSpeed = 80,                -- studs/giây (chưa tinh chỉnh)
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

    Keys = {
        Toggle = Enum.KeyCode.F6,
        Record = Enum.KeyCode.F7,
        SaveLast = Enum.KeyCode.F8,
        BuildTemplate = Enum.KeyCode.F10,
        Clear = Enum.KeyCode.Home,
    },
}

local genv = (getgenv and getgenv()) or _G
if genv.GPO_CS_Unload then pcall(genv.GPO_CS_Unload) end

local lp = Players.LocalPlayer
local conns = {}
local ui = {}
local state = { enabled = false, recording = false, busy = false }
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
    local ok, err = pcall(writefile, CFG.SaveFile, HttpService:JSONEncode({ items = items }))
    if not ok then log("lưu file lỗi:", err) end
end

local function loadItems()
    if not (isfile and readfile and isfile(CFG.SaveFile)) then return end
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(CFG.SaveFile)) end)
    if ok and type(data) == "table" and type(data.items) == "table" then
        items = data.items
        log("đã nạp", #items, "món từ file")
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
    MaxSpeed = 120,             -- studs/giây, chưa tinh chỉnh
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
    log("Tốc độ tween tối đa: " .. PROT.MaxSpeed .. " | jitter ±" .. (PROT.Jitter * 100) .. "%")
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

local function moveTo(cf)
    local h = hrp()
    if not h then return false end
    markAction("move")
    if CFG.MoveMode == "teleport" then h.CFrame = cf; return true end
    local speed = math.max(math.min(CFG.TweenSpeed, PROT.MaxSpeed), 1)
    local dist = (h.Position - cf.Position).Magnitude
    local tw = TweenService:Create(h, TweenInfo.new(math.max(dist / speed, 0.1), Enum.EasingStyle.Linear), { CFrame = cf })
    tw:Play()
    tw.Completed:Wait()
    return hrp() ~= nil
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
    if not moveTo(witch:GetPivot() * CFrame.new(0, 0, 5)) then return false end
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
    if CFG.ReturnAfterBuy and hrp() then moveTo(origin) end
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

    local fullH = 28 + LOGH + 3 * ROWH + 14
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

    local ON, OFF = Color3.fromRGB(40, 130, 70), Color3.fromRGB(52, 52, 64)
    ui.refresh = function()
        btnAuto.Text = state.enabled and "Auto: BẬT" or "Auto: TẮT"
        btnAuto.BackgroundColor3 = state.enabled and ON or OFF
        btnRec.Text = state.recording and "Ghi: BẬT" or "Ghi: TẮT"
        btnRec.BackgroundColor3 = state.recording and Color3.fromRGB(170, 60, 60) or OFF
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
    end
end)

genv.GPO_CS_Unload = function()
    alive = false
    state.enabled = false
    state.recording = false
    genv.GPO_CS_OnRemote = nil
    genv.GPO_CS_Guard = nil
    for _, c in ipairs(conns) do c:Disconnect() end
    if ui.gui then pcall(function() ui.gui:Destroy() end) end
    ui.log = nil
    ui.refresh = nil
end

loadItems()
printProtectionStatus()
log("sẵn sàng. Bấm 'Kiểm tra' trước.")
