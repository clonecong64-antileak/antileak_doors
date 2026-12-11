local Module = { Name = "AutoDamseek", ApiVersion = 1 }
local Initialized = false

function Module.Init(ctx)
    assert(type(ctx) == "table", "AutoDamseek.Init: thiếu ctx")
    if Initialized then return Module end
    for _, Key in ipairs({ "State", "Functions", "Objects", "Globals", "GetFloor", "GetRefs" }) do
        assert(ctx[Key] ~= nil, "AutoDamseek.Init: ctx thiếu " .. Key)
    end
    Initialized = true

    local Functions, Objects, Globals = ctx.Functions, ctx.Objects, ctx.Globals
    local GetFloor, GetRefs, RemotesFolder = ctx.GetFloor, ctx.GetRefs, ctx.RemotesFolder

    Globals.AutoDamRunning = false
    Globals.AutoDamCancel = false

    function Module.Run()
        if Globals.AutoDamRunning or GetFloor() ~= "Mines" then return end
        Globals.AutoDamRunning = true
        Globals.AutoDamCancel = false
        task.spawn(function()
            local StartChar = GetRefs()
            local CutUntil = 0
            local Cut = RemotesFolder and RemotesFolder:FindFirstChild("Cutscene")
            local CutConn = Cut and Cut.OnClientEvent:Connect(function() CutUntil = tick() + 7 end)
            local Visited = {}
            local Deadline = tick() + 180

            local function Aborted()
                local Char, Hum = GetRefs()
                return Globals.AutoDamCancel or Char ~= StartChar or not Hum
                    or Hum.Health <= 0 or tick() > Deadline
            end

            local function GetNextPump()
                local Highest, Obj = -69420, nil
                for _, O in Objects.Objectives do
                    if O and O.Parent and O.Name == "WaterPump" and not Visited[O] and O:GetAttribute("Abysall_Completed") ~= true then
                        local Ok, Pos = pcall(function() return (O.PrimaryPart and O.PrimaryPart.Position) or O:GetPivot().Position end)
                        if Ok and Pos.X == Pos.X and Pos.Y == Pos.Y and Pos.Z == Pos.Z and Pos.Magnitude < 1e5 and Pos.Y > Highest then
                            Highest, Obj = Pos.Y, O
                        end
                    end
                end
                return Obj
            end

            pcall(function()
                while not Aborted() do
                    local Pump = GetNextPump()
                    if not Pump then break end
                    Visited[Pump] = true
                    local PumpStart = tick()
                    while not Aborted() and Pump.Parent and Pump:GetAttribute("Abysall_Completed") ~= true do
                        task.wait(0.1)
                        if tick() - PumpStart > 40 then break end
                        local Char = GetRefs()
                        if tick() < CutUntil or not Char then continue end
                        pcall(function() Char:PivotTo(Pump:GetPivot()) end)
                        local Prompt = Pump:FindFirstChild("ValvePrompt", true)
                        if Prompt then Functions.ForceFirePrompt(Prompt) end
                    end
                    task.wait(0.1)
                end
            end)

            if CutConn then CutConn:Disconnect() end
            Globals.AutoDamRunning = false
        end)
    end

    function Module.Cancel()
        Globals.AutoDamCancel = true
    end

    Functions.RunAutoDam = Module.Run
    Functions.CancelAutoDam = Module.Cancel

    function Module.Cleanup()
        Globals.AutoDamCancel = true
    end

    return Module
end

return Module
