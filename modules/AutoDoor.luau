local KeyItemNames = { "Key", "KeyBackdoor" }
local KeyPickupName = "KeyObtain"
local DrawerPromptName = "ActivateEventPrompt"
local FlySpeed = 45
local DoorWait = 1
local HoverHeight = 3
local EmptyList = {}

local Module = { ApiVersion = 1 }

local S = { On = false, Room = nil, RoomNum = nil, AttrSeen = nil, Flying = false, Character = nil, Humanoid = nil }
local Conditions = {}
local Env = {}
local Noclip = {}

local OtherSaved = {}
local CoreParts = { HumanoidRootPart = true, Head = true, Torso = true, UpperTorso = true, LowerTorso = true }
local Players = game:GetService("Players")

local AvoidRadius = 1.1
local AvoidLook = 8
local AvoidStep = 6
local AvoidAngles = { 30, 60, 90, 120 }
local AvoidClearTime = 0.2
local AvoidSwitchTime = 1
local AvoidNotifyTime = 3

local CastParams = RaycastParams.new()
CastParams.FilterType = Enum.RaycastFilterType.Exclude
CastParams.RespectCanCollide = true
CastParams.IgnoreWater = true

local function RestoreCollisions()
    for Part, Original in Noclip do
        if Part.Parent then Part.CanCollide = Original end
    end
    table.clear(Noclip)
    for Part, Original in OtherSaved do
        if Part.Parent then Part.CanCollide = Original end
    end
    table.clear(OtherSaved)
end

local function Flat(V)
    return Vector3.new(V.X, 0, V.Z)
end

local function FlatDist(A, B)
    return Flat(A - B).Magnitude
end

local function StopFly()
    if not S.Flying then return end
    S.Flying = false
    RestoreCollisions()
    local Humanoid = S.Humanoid
    if Humanoid and Humanoid.Parent then Humanoid.PlatformStand = false end
    S.Humanoid = nil
    S.Character = nil
end

local function ResetRoomState()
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
    S.AvoidId = nil
    S.AvoidSide = nil
    S.AvoidIdx = 1
    S.ClearSince = nil
    S.PausedSince = nil
    S.SwitchAt = 0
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
    S.Room = nil
    S.RoomNum = nil
    S.AttrSeen = nil
    ResetRoomState()
    if not S.On then StopFly() end
end

function Module.Init(Ctx)
    local Functions, Connections = Ctx.Functions, Ctx.Connections
    local RunService, LocalPlayer = Ctx.RunService, Ctx.LocalPlayer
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
        local Fallback
        for _, D in Room:GetDescendants() do
            if D:IsA("ProximityPrompt") then
                local Parent = D.Parent
                if Parent and (Parent.Name == KeyPickupName or D:FindFirstAncestor(KeyPickupName)) then
                    if D.Enabled then return D end
                    Fallback = Fallback or D
                end
            end
        end
        return Fallback
    end

    local function FireDrawerNear(Room, Target, Now)
        for _, D in Room:GetDescendants() do
            if D:IsA("ProximityPrompt") and D.Name == DrawerPromptName and D.Enabled and Now - (S.ActAt[D] or 0) > 1.2 then
                local P = PromptPos(D)
                if P and (P - Target).Magnitude < 10 then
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

    local function StandPos(Side)
        local Part = Env.DoorPart
        local P = Part.Position
        local Y = math.clamp(P.Y - Part.Size.Y / 2 + HoverHeight, Env.Pos.Y - 10, Env.Pos.Y + 10)
        return Vector3.new(P.X, Y, P.Z) + Side * 4
    end

    local function Follow(Obj)
        if (Obj.Pos - Env.Pos).Magnitude <= (Obj.Reach or 2) then
            if Obj.Act then Obj.Act() end
            return Obj.Pos, true
        end
        return Obj.Pos, false
    end

    local function Fly(Character, Humanoid, RootPart, Aim, Arrived, Dt)
        if not S.Flying then
            S.Flying = true
            S.Character = Character
            S.Humanoid = Humanoid
            Humanoid.PlatformStand = true
        end
        RootPart.AssemblyLinearVelocity = Vector3.zero
        RootPart.AssemblyAngularVelocity = Vector3.zero
        if Arrived then return end
        local Delta = Aim - RootPart.Position
        local Dist = Delta.Magnitude
        if Dist < 0.05 then return end
        local Step = math.min(Dist, FlySpeed * math.min(Dt, 0.1))
        RootPart.CFrame = CFrame.new(RootPart.Position + Delta.Unit * Step) * RootPart.CFrame.Rotation
    end

    local function CastBlocked(Character, Origin, Dir, Len)
        if Len <= 0.5 then return false end
        local Filter = { Character }
        if Env.Door then table.insert(Filter, Env.Door) end
        for _, Plr in Players:GetPlayers() do
            if Plr ~= LocalPlayer and Plr.Character then table.insert(Filter, Plr.Character) end
        end
        CastParams.FilterDescendantsInstances = Filter
        local Unit = Dir.Unit
        local Hit = workspace:Spherecast(Origin, AvoidRadius, Unit * Len, CastParams)
        if not Hit then return false end
        if Hit.Distance < 0.05 and Hit.Normal:Dot(Unit) > -0.1 then return false end
        if math.abs(Hit.Normal.Y) > 0.85 and math.abs(Unit.Y) < 0.35 then return false end
        return true
    end

    local function Probe(Character, Pos, Base, Side, Idx)
        local Dir = CFrame.Angles(0, math.rad(AvoidAngles[Idx]) * Side, 0) * Base
        if CastBlocked(Character, Pos, Dir, AvoidLook) then return nil end
        return Dir
    end

    local function Steer(Character, RootPart, Obj, Aim)
        local Pos = RootPart.Position
        local Now = Env.Now
        if S.AvoidId ~= Obj.Id then
            S.AvoidId = Obj.Id
            S.AvoidSide, S.AvoidIdx, S.ClearSince, S.PausedSince = nil, 1, nil, nil
        end
        local Delta = Aim - Pos
        local Dist = Delta.Magnitude
        if Dist < 0.1 then return Aim end
        local Look = math.min(AvoidLook, Dist - (Obj.Reach or 2) - 1)
        if not CastBlocked(Character, Pos, Delta, Look) then
            if not S.AvoidSide then
                S.PausedSince = nil
                return Aim
            end
            S.ClearSince = S.ClearSince or Now
            if Now - S.ClearSince >= AvoidClearTime then
                S.AvoidSide, S.AvoidIdx, S.ClearSince, S.PausedSince = nil, 1, nil, nil
                return Aim
            end
        else
            S.ClearSince = nil
        end
        local Base = Flat(Delta)
        if Base.Magnitude < 0.1 then Base = Flat(RootPart.CFrame.LookVector) end
        if Base.Magnitude < 0.1 then return Pos end
        Base = Base.Unit
        if not S.AvoidSide then
            local BestSide, BestIdx
            for _, Side in { 1, -1 } do
                for Idx = 1, #AvoidAngles do
                    if Probe(Character, Pos, Base, Side, Idx) then
                        if not BestIdx or Idx < BestIdx then BestSide, BestIdx = Side, Idx end
                        break
                    end
                end
            end
            if BestSide then
                S.AvoidSide, S.AvoidIdx, S.SwitchAt = BestSide, BestIdx, Now
            end
        end
        local Side = S.AvoidSide
        while Side do
            local Idx = S.AvoidIdx
            while Idx <= #AvoidAngles do
                local Dir = Probe(Character, Pos, Base, Side, Idx)
                if Dir then
                    S.AvoidIdx = Idx
                    S.PausedSince = nil
                    return Vector3.new(Pos.X + Dir.X * AvoidStep, Pos.Y, Pos.Z + Dir.Z * AvoidStep)
                end
                Idx += 1
            end
            if Now - S.SwitchAt < AvoidSwitchTime then break end
            Side = -Side
            S.AvoidSide, S.AvoidIdx, S.SwitchAt = Side, 1, Now
        end
        S.PausedSince = S.PausedSince or Now
        if Now - S.PausedSince > AvoidNotifyTime then Notify("Blocked", "Bị vật cản chặn, đang chờ") end
        return Pos
    end

    Module.AddCondition("Open", 5, function()
        local Door, DoorPart = Env.Door, Env.DoorPart
        if not Door or not DoorPart or Env.Locked then return nil end
        Functions.SetupDoorReach(Door)
        if IsOpen(Door) then return nil end
        local Remote = Door:FindFirstChild("ClientOpen")
        if Remote and (DoorPart.Position - Env.Pos).Magnitude < 35 and Env.Now - S.OpenAt > 1 then
            S.OpenAt = Env.Now
            Remote:FireServer()
        end
        return nil
    end)

    Module.AddCondition("Key", 10, function()
        if not Env.Locked or HasKey() then return nil end
        local Prompt = S.KeyPrompt
        if Prompt and not Prompt.Parent then
            S.KeyPrompt = nil
            Prompt = nil
        end
        if not Prompt and Env.Now - S.KeySearchAt >= 0.5 then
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
        S.LockStart = S.LockStart or Env.Now
        if Env.Now - S.LockStart > 12 then Notify("UnlockFail", "Có chìa khoá nhưng chưa mở được khoá cửa") end
        local Lock = Env.Lock
        local Prompt = Lock:FindFirstChild("UnlockPrompt", true) or Lock:FindFirstChildWhichIsA("ProximityPrompt", true)
        return {
            Id = "unlock",
            Pos = StandPos(GetSide()),
            Reach = 3,
            Act = function()
                if not Prompt or Env.Now - (S.ActAt.Unlock or 0) < 0.8 then return end
                S.ActAt.Unlock = Env.Now
                Functions.FirePrompt(Prompt)
            end,
        }
    end)

    Module.AddCondition("Door", 50, function()
        local Door, DoorPart = Env.Door, Env.DoorPart
        if not Door or not DoorPart or Env.Locked then return false end
        local Side = GetSide()
        local DoorPos = DoorPart.Position
        local Stand = StandPos(Side)
        if not IsOpen(Door) then
            if (Stand - Env.Pos).Magnitude > 3 then
                return { Id = "stand", Pos = Stand, Reach = 3 }
            end
            S.StandSince = S.StandSince or Env.Now
            if Env.Now - S.StandSince < DoorWait then return false end
        end
        if Flat(Env.Pos - DoorPos):Dot(Side) < -3 then
            local Next = S.RoomNum + 1
            if CurrentRooms:FindFirstChild(tostring(Next)) then SetRoom(Next) end
            return false
        end
        return { Id = "cross", Pos = Vector3.new(DoorPos.X, Stand.Y, DoorPos.Z) - Side * 10, Reach = 2 }
    end)

    Connections.AutoDoorNoclip = RunService.Stepped:Connect(function()
        if not S.Flying or not S.Character then return end
        local Character = S.Character
        for _, P in Character:GetDescendants() do
            if P:IsA("BasePart") and not (P.Parent == Character and CoreParts[P.Name]) then
                if Noclip[P] == nil then Noclip[P] = P.CanCollide end
                P.CanCollide = false
            end
        end
        for _, Plr in Players:GetPlayers() do
            local Other = Plr ~= LocalPlayer and Plr.Character
            if Other then
                for _, P in Other:GetDescendants() do
                    if P:IsA("BasePart") then
                        if OtherSaved[P] == nil then OtherSaved[P] = P.CanCollide end
                        P.CanCollide = false
                    end
                end
            end
        end
    end)

    Connections.AutoDoorRespawn = LocalPlayer.CharacterRemoving:Connect(function()
        StopFly()
        RestoreCollisions()
    end)

    Connections.AutoDoorLoop = RunService.Heartbeat:Connect(function(Dt)
        if not S.On then
            StopFly()
            return
        end
        local Character, Humanoid, RootPart = GetRefs()
        if not Character or not Humanoid or not RootPart or not RootPart.Parent or Humanoid.Health <= 0 then
            StopFly()
            return
        end
        if Character:GetAttribute("Hiding") == true or Functions.GetMinecart() then
            StopFly()
            return
        end
        local Attr = tonumber(LocalPlayer:GetAttribute("CurrentRoom"))
        if Attr and Attr ~= S.AttrSeen then
            S.AttrSeen = Attr
            if Attr ~= S.RoomNum then SetRoom(Attr) end
        end
        if not S.RoomNum then return end
        if not S.Room or not S.Room.Parent then
            S.Room = CurrentRooms:FindFirstChild(tostring(S.RoomNum))
            if not S.Room then
                StopFly()
                return
            end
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
                if R == false then break end
                if R then
                    Obj = R
                    break
                end
            end
        end
        if not Obj then
            StopFly()
            return
        end
        local Aim, Arrived = Follow(Obj)
        if not Arrived then Aim = Steer(Character, RootPart, Obj, Aim) end
        Fly(Character, Humanoid, RootPart, Aim, Arrived, Dt)
    end)
end

return Module
