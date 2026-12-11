local Module = { Name = "MinecartAutoDrive", ApiVersion = 1 }
local Initialized = false

function Module.Init(ctx)
    assert(type(ctx) == "table", "MinecartAutoDrive.Init: thiếu ctx")
    if Initialized then return Module end
    for _, Key in ipairs({ "State", "Functions", "Objects", "Connections", "Globals", "LocalPlayer", "RunService", "GetFloor", "GetMainGame" }) do
        assert(ctx[Key] ~= nil, "MinecartAutoDrive.Init: ctx thiếu " .. Key)
    end
    Initialized = true

    local State, Functions, Objects, Connections, Globals = ctx.State, ctx.Functions, ctx.Objects, ctx.Connections, ctx.Globals
    local LocalPlayer, RunService = ctx.LocalPlayer, ctx.RunService
    local GetFloor, GetMainGame = ctx.GetFloor, ctx.GetMainGame

    local Cfg = { PassMargin = 3, PassMemory = 1.5, DuckInterval = 0.1 }
    local Track = setmetatable({}, { __mode = "k" })
    local Passed = setmetatable({}, { __mode = "k" })

    Globals.NearestTurnNode = nil
    Globals.AutoMinecartDucked = false
    Globals.LastDuck = 0

    local function Active()
        return State.AutoSteerMinecart == true and GetFloor() == "Mines" and Functions.GetMinecart()
    end
    Functions.IsMinecartAutoActive = Active

    function Functions.GetNearestTurnNode()
        local Now = tick()
        local Best, BestDist = nil, math.huge
        for _, Node in Objects.SeekNodes do
            if Node and Node.Parent then
                local D = LocalPlayer:DistanceFromCharacter(Node.Position)
                local T = Track[Node]
                if not T then
                    T = { Min = D }
                    Track[Node] = T
                end
                if D < T.Min then T.Min = D end
                if D > T.Min + Cfg.PassMargin and T.Min < State.MinecartTurnDistance then
                    Passed[Node] = Now + Cfg.PassMemory
                end
                if D > State.MinecartTurnDistance + 10 then
                    T.Min = D
                end
                local PassUntil = Passed[Node]
                if PassUntil and Now >= PassUntil and D > State.MinecartTurnDistance then
                    Passed[Node] = nil
                    T.Min = D
                end
                if not (PassUntil and Now < PassUntil) and D < State.MinecartTurnDistance and D < BestDist then
                    BestDist = D
                    Best = Node
                end
            end
        end
        return Best
    end

    function Functions.GetNearestDuckBoard()
        local Nearest = { Distance = math.huge, Object = nil }
        for _, Board in Objects.SeekDuckBoards do
            if Board and Board.PrimaryPart and Board.Parent then
                local D = LocalPlayer:DistanceFromCharacter(Board.PrimaryPart.Position)
                if D < State.MinecartDuckDistance and D < Nearest.Distance then Nearest.Distance = D; Nearest.Object = Board end
            end
        end
        return Nearest.Object
    end

    local function TurnDir(Node)
        local Turn = Node:GetAttribute("Turn")
        if Turn == "Left" then return -1 end
        if Turn == "Right" then return 1 end
        return 0
    end

    local function SteerVector(Dir)
        if Dir == 0 then return Vector3.zero end
        local MG = GetMainGame()
        local Ax = 0
        if type(MG) == "table" then Ax = tonumber(MG.ax) or 0 end
        return CFrame.Angles(0, -math.rad(Ax), 0):VectorToWorldSpace(Vector3.new(Dir, 0, 0))
    end

    Functions.RegisterMoveFilter("MinecartAutoDrive", function(Mode)
        if not Active() then return nil end
        if Mode == "get" then
            local Node = Globals.NearestTurnNode
            if Node and Node.Parent then return SteerVector(TurnDir(Node)) end
            return Vector3.zero
        end
        return Vector3.zero
    end, 10)

    Connections.MinecartNodeTracker = RunService.Heartbeat:Connect(function()
        if not Active() then
            Globals.NearestTurnNode = nil
            return
        end
        Globals.NearestTurnNode = Functions.GetNearestTurnNode()
    end)

    Connections.AutoSteerMinecartDuckHandler = RunService.Heartbeat:Connect(function()
        local InCart = State.AutoSteerMinecart == true and Functions.GetMinecart()
        if not InCart then return end
        if tick() - Globals.LastDuck < Cfg.DuckInterval then return end
        local MG = Functions.GetMainGame()
        if not MG or type(MG) ~= "table" or type(MG.crouch) ~= "function" then
            Globals.LastDuck = tick()
            return
        end
        local Board = Functions.GetNearestDuckBoard()
        if not Globals.AutoMinecartDucked and Board then
            pcall(function() MG.crouch(true) end)
            Globals.AutoMinecartDucked = true
        elseif not Board and Globals.AutoMinecartDucked then
            pcall(function() MG.crouch(false) end)
            Globals.AutoMinecartDucked = false
        end
        Globals.LastDuck = tick()
    end)

    function Module.SetEnabled(On)
        State.AutoSteerMinecart = On and true or false
        if not On then
            Globals.NearestTurnNode = nil
            if Globals.AutoMinecartDucked then
                local MG = Functions.GetMainGame()
                if type(MG) == "table" and type(MG.crouch) == "function" then pcall(function() MG.crouch(false) end) end
                Globals.AutoMinecartDucked = false
            end
        end
    end

    function Module.Cleanup()
        State.AutoSteerMinecart = false
        Globals.NearestTurnNode = nil
        Globals.AutoMinecartDucked = false
        pcall(Functions.UnregisterMoveFilter, "MinecartAutoDrive")
        for _, Name in ipairs({ "MinecartNodeTracker", "AutoSteerMinecartDuckHandler" }) do
            local C = Connections[Name]
            if C then pcall(function() C:Disconnect() end); Connections[Name] = nil end
        end
    end

    return Module
end

return Module
