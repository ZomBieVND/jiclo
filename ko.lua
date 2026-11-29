print("executor:", identifyexecutor and identifyexecutor() or "không có identifyexecutor")
for _, n in ipairs({"hookmetamethod","getnamecallmethod","newcclosure","checkcaller","hookfunction","fireproximityprompt","getgenv","writefile","readfile","request"}) do
    print(n, (getgenv and getgenv()[n]) ~= nil or _G[n] ~= nil)
end
print("HttpGet", pcall(function() return #game:HttpGet("https://raw.githubusercontent.com/ZomBieVND/jiclo/refs/heads/main/discover_ac.lua") end))
