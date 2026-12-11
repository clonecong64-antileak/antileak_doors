local PathfindingService = game:GetService("PathfindingService")

local KeyItemNames = { "Key", "KeyBackdoor" }
local KeyPickupName = "KeyObtain"
local DrawerPromptName = "ActivateEventPrompt"
local NodeReach = 4
local NodeWait = 2.5
local EmptyList = {}

local Module = { ApiVersion = 1 }

local S = { On = false, Dir = nil, Room = nil, RoomNum = nil, AttrSeen = nil }
local Nav = { Epoch = 0 }
local Conditions = {}
local Env = {}

local function Flat(V)
    return Vector3.new(V.X, 0, V.Z)
end

local function FlatDist(A, B)
    return Flat(A - B).Magnitude
end

local function ResetNav()
    Nav.Epoch += 1
    Nav.Id = nil
    Nav.Mode = "direct"
    Nav.Waypoints = nil
    Nav.Wp = 1
    Nav.WinPos = nil
    Nav.WinT = 0
    Nav.Stuck = 0
end

local function ResetRoomState()
    S.Idx = nil
    S.Detoured = false
    S.Side = nil
    S.SideDoor = nil
    S.SideHadNodes = false
    S.KeyPrompt = nil
    S.KeySearchAt = 0
    S.KeyStart = nil
    S.LockStart = nil
    S.StandSince = nil
    S.OpenAt = 0
    S.NodeFolder = nil
    S.NodeKids = nil
    S.NodeList = EmptyList
    S.Notified = {}
    S.ActAt = {}
    S.Since = tick()
    ResetNav()
end

ResetRoomState()

function Module.AddCondition(Name, Priority, Fn)
    for I = #Conditions, 1, -1 do
        if Conditions[I].Name == Name then table.remove(Conditions, I) end
    end
    table.insert(Conditions, { Name = Name, Priority = Priority, Fn = Fn })
    table.sort(Conditions, function(A, B) return A.Priority < B.Priority end)
end

function Module.SetEnabled(On)
    S.On = On and true or false
    S.Dir = nil
    S.Room = nil
    S.RoomNum = nil
    S.AttrSeen = nil
    ResetRoomState()
end

function Module.Init(Ctx)
    local Functions, Connections = Ctx.Functions, Ctx.Connections
    local Workspace, RunService, LocalPlayer = Ctx.Workspace, Ctx.RunService, Ctx.LocalPlayer
    local CurrentRooms, GetRefs = Ctx.CurrentRooms, Ctx.GetRefs

    local function Notify(Key, Body)
        if S.Notified[Key] then return end
        S.Notified[Key] = true
        Functions.Notify("Auto cửa", Body, "info")
    end

    local function SetRoom(Num)
        S.RoomNum = Num
        S.Room = CurrentRooms:FindFirstChild(tostring(Num))
        ResetRoomState()
    end

    local function HasKey()
        for _, Name in KeyItemNames do
            if Functions.HasItem(Name) then return true end
        end
        return false
    end

    local function IsOpen(Door)
        if Door:GetAttribute("Opened") == true then return true end
        return Functions.IsDoorDone ~= nil and Functions.IsDoorDone(Door) == true
    end

    local function PromptPos(Prompt)
        local P = Prompt.Parent
        if not P then return nil end
        if P:IsA("BasePart") then return P.Position end
        if P:IsA("Attachment") then return P.WorldPosition end
        if P:IsA("Model") then return P:GetPivot().Position end
        local B = P:FindFirstAncestorWhichIsA("BasePart")
        return B and B.Position
    end

    local function FindKeyPrompt(Room)
        for _, D in Room:GetDescendants() do
            if D:IsA("ProximityPrompt") and D.Parent and D.Parent.Name == KeyPickupName then return D end
        end
        return nil
    end

    local function FireDrawerNear(Room, Target, Now)
        for _, D in Room:GetDescendants() do
            if D:IsA("ProximityPrompt") and D.Name == DrawerPromptName and D.Enabled and Now - (S.ActAt[D] or 0) > 1.2 then
                local P = PromptPos(D)
                if P and (P - Target).Magnitude < 7 then
                    S.ActAt[D] = Now
                    Functions.FirePrompt(D)
                end
            end
        end
    end

    local function GetNodes(Room)
        local Folder = Room:FindFirstChild("PathfindNodes")
        if not Folder then
            S.NodeFolder, S.NodeKids, S.NodeList = nil, nil, EmptyList
            return EmptyList, 0
        end
        local Kids = Folder:GetChildren()
        if S.NodeFolder ~= Folder or S.NodeKids ~= #Kids then
            local List = {}
            for _, P in Kids do
                if P:IsA("BasePart") then table.insert(List, P) end
            end
            table.sort(List, function(A, B) return (tonumber(A.Name) or 0) < (tonumber(B.Name) or 0) end)
            S.NodeFolder, S.NodeKids, S.NodeList = Folder, #Kids, List
        end
        return S.NodeList, #S.NodeList
    end

    local function GetSide()
        local HasNodes = Env.Count > 0
        if S.Side and S.SideDoor == Env.Door and (S.SideHadNodes or not HasNodes) then return S.Side end
        local Part = Env.DoorPart
        local CF, Sz = Part.CFrame, Part.Size
        local DoorPos = Part.Position
        local Ref = HasNodes and Env.Nodes[1].Position or Env.Pos
        local N = Flat(Sz.X < Sz.Z and CF.RightVector or CF.LookVector)
        if N.Magnitude < 0.1 then N = Flat(Ref - DoorPos) end
        if N.Magnitude < 0.1 then N = Vector3.xAxis end
        N = N.Unit
        if N:Dot(Flat(Ref - DoorPos)) < 0 then N = -N end
        if HasNodes then
            local Last = Flat(Env.Nodes[Env.Count].Position - DoorPos)
            if Last.Magnitude > 1 and math.abs(N:Dot(Last.Unit)) < 0.3 then N = Last.Unit end
        end
        S.Side, S.SideDoor, S.SideHadNodes = N, Env.Door, HasNodes
        return N
    end

    local function RequestPath(Target, From)
        if Nav.Pending == Nav.Epoch then return end
        local Epoch = Nav.Epoch
        Nav.Pending = Epoch
        task.spawn(function()
            local Path = PathfindingService:CreatePath({
                AgentRadius = 2, AgentHeight = 5, AgentCanJump = true, WaypointSpacing = 4,
            })
            local Ok = pcall(function() Path:ComputeAsync(From, Target) end)
            if Nav.Pending == Epoch then Nav.Pending = nil end
            if Epoch ~= Nav.Epoch then return end
            if Ok and Path.Status == Enum.PathStatus.Success then
                Nav.Waypoints = Path:GetWaypoints()
                Nav.Wp = 2
                Nav.Mode = "path"
            end
        end)
    end

    local function Follow(Obj)
        local Pos, Now, Humanoid = Env.Pos, Env.Now, Env.Humanoid
        if Nav.Id ~= Obj.Id then
            ResetNav()
            Nav.Id = Obj.Id
            Nav.WinPos = Pos
            Nav.WinT = Now
            if Obj.Path then RequestPath(Obj.Pos, Pos) end
        end
        if FlatDist(Obj.Pos, Pos) <= (Obj.Reach or NodeReach) then
            if Obj.Act then Obj.Act() end
            Nav.WinPos = Pos
            Nav.WinT = Now
            return nil
        end
        if Now - Nav.WinT >= 1 then
            local Moved = FlatDist(Pos, Nav.WinPos)
            Nav.WinPos = Pos
            Nav.WinT = Now
            if Moved < 1.2 then
                Nav.Stuck += 1
                Humanoid.Jump = true
                if Nav.Stuck >= 2 then RequestPath(Obj.Pos, Pos) end
                if Nav.Stuck >= 7 then
                    Nav.Stuck = 0
                    if Obj.OnStuck then Obj.OnStuck() end
                    return nil
                end
            else
                Nav.Stuck = 0
            end
        end
        local Aim = Obj.Pos
        if Nav.Mode == "path" and Nav.Waypoints then
            local W = Nav.Waypoints[Nav.Wp]
            while W and FlatDist(W.Position, Pos) < 3 do
                Nav.Wp += 1
                W = Nav.Waypoints[Nav.Wp]
            end
            if W then
                Aim = W.Position
                if W.Action == Enum.PathWaypointAction.Jump then Humanoid.Jump = true end
            else
                Nav.Mode = "direct"
                Nav.Waypoints = nil
            end
        end
        local D = Flat(Aim - Pos)
        if D.Magnitude < 0.3 then return nil end
        return D.Unit
    end

    Module.AddCondition("Open", 5, function()
        local Door, DoorPart = Env.Door, Env.DoorPart
        if not Door or not DoorPart or Env.Locked then return nil end
        Functions.SetupDoorReach(Door)
        if IsOpen(Door) then return nil end
        local Remote = Door:FindFirstChild("ClientOpen")
        if Remote and (DoorPart.Position - Env.Pos).Magnitude < 25 and Env.Now - S.OpenAt > 1.5 then
            S.OpenAt = Env.Now
            Remote:FireServer()
        end
        return nil
    end)

    Module.AddCondition("Key", 10, function()
        if not Env.Locked or HasKey() then return nil end
        S.Detoured = true
        local Prompt = S.KeyPrompt
        if Prompt and not Prompt.Parent then
            S.KeyPrompt = nil
            Prompt = nil
        end
        if not Prompt and Env.Now - S.KeySearchAt >= 0.7 then
            S.KeySearchAt = Env.Now
            S.KeyPrompt = FindKeyPrompt(Env.Room)
            Prompt = S.KeyPrompt
        end
        if not Prompt then
            if Env.Now - S.Since > 4 then Notify("NoKey", "Cửa bị khoá, không tìm thấy chìa khoá trong phòng") end
            return false
        end
        local Pos = PromptPos(Prompt)
        if not Pos then return false end
        S.KeyStart = S.KeyStart or Env.Now
        if Env.Now - S.KeyStart > 25 then Notify("KeyFail", "Chưa lấy được chìa khoá, đang thử tiếp") end
        return {
            Id = "key",
            Pos = Pos,
            Reach = math.clamp((Prompt.MaxActivationDistance or 8) - 2, 3, 8),
            Path = true,
            Act = function()
                if Env.Now - (S.ActAt.Key or 0) < 0.6 then return end
                S.ActAt.Key = Env.Now
                if Prompt.Enabled then
                    Functions.FirePrompt(Prompt)
                else
                    FireDrawerNear(Env.Room, Pos, Env.Now)
                end
            end,
        }
    end)

    Module.AddCondition("Unlock", 20, function()
        if not Env.Locked or not HasKey() then return nil end
        S.Detoured = true
        S.LockStart = S.LockStart or Env.Now
        if Env.Now - S.LockStart > 12 then Notify("UnlockFail", "Có chìa khoá nhưng chưa mở được khoá cửa") end
        local Lock = Env.Lock
        local Prompt = Lock:FindFirstChild("UnlockPrompt", true) or Lock:FindFirstChildWhichIsA("ProximityPrompt", true)
        return {
            Id = "unlock",
            Pos = Env.DoorPart.Position + GetSide() * 4,
            Reach = 3,
            Path = true,
            Act = function()
                if not Prompt or Env.Now - (S.ActAt.Unlock or 0) < 0.8 then return end
                S.ActAt.Unlock = Env.Now
                Functions.FirePrompt(Prompt)
            end,
        }
    end)

    Module.AddCondition("Nodes", 40, function()
        local Nodes, Count, Pos = Env.Nodes, Env.Count, Env.Pos
        if Count == 0 then
            if Env.Now - S.Since < NodeWait then return false end
            return nil
        end
        if not S.Idx then
            local I = 1
            while I < Count and FlatDist(Nodes[I + 1].Position, Pos) < FlatDist(Nodes[I].Position, Pos) do I += 1 end
            S.Idx = I
        end
        if S.Detoured and Env.DoorPart and FlatDist(Env.DoorPart.Position, Pos) < 12 then S.Idx = Count + 1 end
        while S.Idx <= Count and FlatDist(Nodes[S.Idx].Position, Pos) < NodeReach do S.Idx += 1 end
        if S.Idx > Count then return nil end
        local Index = S.Idx
        return {
            Id = "node:" .. Index,
            Pos = Nodes[Index].Position,
            Reach = NodeReach,
            OnStuck = function() S.Idx = Index + 1 end,
        }
    end)

    Module.AddCondition("Door", 50, function()
        local Door, DoorPart = Env.Door, Env.DoorPart
        if not Door or not DoorPart or Env.Locked then return false end
        local Side = GetSide()
        local DoorPos = DoorPart.Position
        local Stand = DoorPos + Side * 4
        if not IsOpen(Door) then
            if FlatDist(Stand, Env.Pos) <= 3 then
                S.StandSince = S.StandSince or Env.Now
                if Env.Now - S.StandSince < 4 then return false end
            else
                return { Id = "stand", Pos = Stand, Reach = 3, Path = Env.Count == 0 }
            end
        end
        if Flat(Env.Pos - DoorPos):Dot(Side) < -3 then
            local Next = S.RoomNum + 1
            if CurrentRooms:FindFirstChild(tostring(Next)) then SetRoom(Next) end
            return false
        end
        return { Id = "cross", Pos = DoorPos - Side * 10, Reach = 2, Path = Env.Count == 0 and not S.StandSince }
    end)

    Connections.AutoDoorLoop = RunService.Heartbeat:Connect(function()
        S.Dir = nil
        if not S.On then return end
        local Character, Humanoid, RootPart = GetRefs()
        if not Character or not Humanoid or not RootPart or not RootPart.Parent or Humanoid.Health <= 0 then return end
        if Character:GetAttribute("Hiding") == true or Functions.GetMinecart() then return end
        local Attr = tonumber(LocalPlayer:GetAttribute("CurrentRoom"))
        if Attr and Attr ~= S.AttrSeen then
            S.AttrSeen = Attr
            if Attr ~= S.RoomNum then SetRoom(Attr) end
        end
        if not S.RoomNum then return end
        if not S.Room or not S.Room.Parent then
            S.Room = CurrentRooms:FindFirstChild(tostring(S.RoomNum))
            if not S.Room then return end
        end
        local Room = S.Room
        local Door = Room:FindFirstChild("Door")
        local Nodes, Count = GetNodes(Room)
        Env.Room = Room
        Env.Door = Door
        Env.DoorPart = Door and Door:FindFirstChild("Door")
        Env.Lock = Door and Door:FindFirstChild("Lock")
        Env.Locked = Env.Lock ~= nil
        Env.Nodes, Env.Count = Nodes, Count
        Env.Pos, Env.Humanoid, Env.Now = RootPart.Position, Humanoid, tick()
        if Env.DoorPart then GetSide() end
        local Obj
        for _, C in ipairs(Conditions) do
            local Ok, R = pcall(C.Fn)
            if Ok then
                if R == false then
                    Nav.Id = nil
                    return
                end
                if R then
                    Obj = R
                    break
                end
            end
        end
        if not Obj then return end
        S.Dir = Follow(Obj)
    end)

    Functions.RegisterMoveFilter("AutoDoor", function(Mode, Vec)
        local Dir = S.Dir
        if not S.On or not Dir then return nil end
        if typeof(Vec) == "Vector3" and Vec.Magnitude > 0.2 then return nil end
        local Cam = Workspace.CurrentCamera
        if not Cam then return nil end
        local Right = Flat(Cam.CFrame.RightVector)
        if Right.Magnitude < 0.05 then return nil end
        Right = Right.Unit
        local Forward = Vector3.yAxis:Cross(Right)
        local Out = Vector3.new(Dir:Dot(Right), 0, -Dir:Dot(Forward))
        if Out.Magnitude < 0.01 then return nil end
        return Out.Unit
    end, 50)
end

return Module
