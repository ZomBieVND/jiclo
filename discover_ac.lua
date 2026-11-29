-- discover_ac.lua
-- Liệt kê script/remote có tên đáng ngờ (anti, report, heartbeat...), đếm remote client tự gửi định kỳ,
-- và log mọi lần game gọi LocalPlayer:Kick() kèm traceback. Chỉ ghi log, không chặn gì.
-- Giả định: executor có hookmetamethod, getnamecallmethod, newcclosure, checkcaller.
-- Chưa chạy trên executor nào, chưa kiểm chứng trong GPO.
-- Dùng: chạy, chơi bình thường 2 đến 3 phút (đừng bấm gì liên quan phù thủy), đọc output rồi dán cho tôi.
-- Dừng: getgenv().GPO_AC_STOP()

local Players = game:GetService("Players")
local lp = Players.LocalPlayer
local genv = (getgenv and getgenv()) or _G
if genv.GPO_AC_STOP then pcall(genv.GPO_AC_STOP) end

local KEYWORDS = { "anti", "cheat", "report", "flag", "ban", "kick", "crash", "heartbeat",
    "reconcil", "verify", "detect", "secur", "integrity", "validate", "exploit", "suspic" }

local function matches(name)
    name = name:lower()
    for _, k in ipairs(KEYWORDS) do
        if name:find(k, 1, true) then return true end
    end
    return false
end

local function path(i)
    local parts = {}
    while i and i ~= game do
        table.insert(parts, 1, ("%q"):format(i.Name))
        i = i.Parent
    end
    return "game[" .. table.concat(parts, "][") .. "]"
end

local CLASSES = { LocalScript = true, ModuleScript = true, RemoteEvent = true,
    RemoteFunction = true, BindableEvent = true, UnreliableRemoteEvent = true }

print("=== Script/remote có tên đáng ngờ ===")
local roots = {
    game:GetService("ReplicatedStorage"), game:GetService("ReplicatedFirst"),
    game:GetService("StarterPlayer"), lp:FindFirstChild("PlayerScripts"),
    lp:FindFirstChild("PlayerGui"), lp.Character,
}
for _, root in ipairs(roots) do
    if root then
        for _, d in ipairs(root:GetDescendants()) do
            if CLASSES[d.ClassName] and matches(d.Name) then
                print(d.ClassName, path(d))
            end
        end
    end
end

print("=== Đang đếm remote client gửi (chơi bình thường, không tự bấm gì) ===")
local counts = {}
local t0 = os.clock()
local running = true

local function ser(v, depth)
    depth = depth or 0
    if type(v) == "table" and depth < 2 then
        local t = {}
        for k, x in pairs(v) do t[#t + 1] = tostring(k) .. "=" .. ser(x, depth + 1) end
        return "{" .. table.concat(t, ", ") .. "}"
    end
    return typeof(v) .. ":" .. tostring(v)
end

local old
old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
    if running then
        local m = getnamecallmethod()
        if (m == "FireServer" or m == "InvokeServer") and not checkcaller() then
            local key = path(self)
            local c = counts[key]
            if not c then
                local a = table.pack(...)
                local out = {}
                for i = 1, math.min(a.n, 6) do out[i] = ser(a[i]) end
                c = { n = 0, first = os.clock(), last = os.clock(), sample = table.concat(out, " | ") }
                counts[key] = c
            end
            c.n += 1
            c.last = os.clock()
        elseif m == "Kick" and self == lp then
            warn("[KICK] game gọi LocalPlayer:Kick()\n" .. debug.traceback())
        end
    end
    return old(self, ...)
end))

local function summary()
    print(("--- tổng kết sau %.0fs (remote gọi >= 3 lần, sắp theo tần suất) ---"):format(os.clock() - t0))
    local rows = {}
    for k, c in pairs(counts) do
        if c.n >= 3 then
            rows[#rows + 1] = { k = k, c = c, interval = (c.last - c.first) / (c.n - 1) }
        end
    end
    table.sort(rows, function(a, b) return a.interval < b.interval end)
    for _, r in ipairs(rows) do
        print(("%s | %d lần | trung bình %.2fs/lần | mẫu args: %s"):format(r.k, r.c.n, r.interval, r.c.sample))
    end
end

task.spawn(function()
    while running do
        task.wait(30)
        if running then summary() end
    end
end)

genv.GPO_AC_STOP = function()
    running = false
    summary()
    genv.GPO_AC_STOP = nil
end
