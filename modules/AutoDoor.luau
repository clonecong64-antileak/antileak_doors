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

-- Né vật cản (dùng khi không có node hoặc đã tới node cuối)
local AvoidRadius = 0.9        -- giảm từ 1.1 để lọt lối hẹp
local AvoidLook = 8
local AvoidStep = 6
local AvoidAngles = { 30, 60, 90, 120 }
local AvoidClearTime = 0.2
local AvoidSwitchTime = 1
local AvoidSqueezeTime = 0.6   -- bị chặn kín mọi hướng quá lâu -> chui xuyên

-- Bám node (PathfindNodes)
local NodeLift = 3             -- nâng RootPart cách node bao nhiêu stud (chỉnh nếu bị chìm/lơ lửng)
local NodeReach = 3            -- tới gần node trong khoảng này thì coi là đã qua
local NodeLookAhead = 5        -- thử đi tắt tới tối đa N node phía trước nếu nhìn thẳng thấy được
local NodeRadius = 0.7         -- bán kính spherecast khi kiểm tra đi tắt giữa các node
local NodeFar = 40             -- cách node đang bám quá xa thì tìm lại node gần nhất

-- Phát hiện kẹt + chế độ chui xuyên (tắt va chạm cả phần lõi của nhân vật)
local StuckTime = 0.7          -- đứng yên quá lâu (giây) khi đang cần di chuyển -> kẹt
local StuckDist = 0.8          -- di chuyển ít hơn mức này trong StuckTime thì tính là kẹt
local SqueezeHold = 1.5        -- giữ chế độ chui tối thiểu bao lâu

local CastParams = RaycastParams.new()
CastParams.FilterType = Enum.RaycastFilterType.Exclude
CastParams.RespectCanCollide = true
CastParams.IgnoreWater = true

local FilterStamp, FilterChar = -1, nil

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
    S.Squeeze = false
    S.StuckPos = nil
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
    S.NodeIdx = nil
    S.NodeObj = nil
    S.ObjSeen = nil
    S.Squeeze = false
    S.SqueezeAt = 0
    S.StuckPos = nil
    S.StuckAt = 0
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

    -- Danh sách bỏ qua của cast: chỉ dựng lại 1 lần mỗi frame
    local function RefreshFilter(Character)
        if FilterStamp == Env.Now and FilterChar == Character then return end
        FilterStamp, FilterChar = Env.Now, Character
        local Filter = { Character }
        if Env.Door then table.insert(Filter, Env.Door) end
        for _, Plr in Players:GetPlayers() do
            if Plr ~= LocalPlayer and Plr.Character then table.insert(Filter, Plr.Character) end
        end
        CastParams.FilterDescendantsInstances = Filter
    end

    local function CastBlocked(Character, Origin, Dir, Len, Radius)
        if Len <= 0.5 then return false end
        RefreshFilter(Character)
        local Unit = Dir.Unit
        local Hit = workspace:Spherecast(Origin, Radius or AvoidRadius, Unit * Len, CastParams)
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

    ---------------------------------------------------------------------------
    -- Bám node: đi dọc đường tâm của PathfindNodes (server dùng cho quái nên
    -- chắc chắn đủ rộng), tự đi tắt khi nhìn thẳng thấy node phía trước.
    ---------------------------------------------------------------------------
    local function NodePos(I)
        return Env.Nodes[I].Position + Vector3.new(0, NodeLift, 0)
    end

    local function NearestNode(Point)
        local Best, BestD
        for I = 1, Env.Count do
            local D = (NodePos(I) - Point).Magnitude
            if not BestD or D < BestD then Best, BestD = I, D end
        end
        return Best
    end

    -- Trả về điểm cần bay tới, hoặc nil nếu để Steer xử lý (không có node / đã sát node đích)
    local function NodeAim(Character, RootPart, Obj, Aim)
        local Count = Env.Count
        if Count == 0 then return nil end
        local Pos = RootPart.Position

        -- Nhìn thẳng tới đích được thì đi thẳng, không cần vòng node
        local ToAim = Aim - Pos
        if not CastBlocked(Character, Pos, ToAim, ToAim.Magnitude - 1, NodeRadius) then
            S.NodeIdx = nil
            return Aim
        end

        local Goal = NearestNode(Aim)
        local Cur = S.NodeIdx
        if S.NodeObj ~= Obj.Id or not Cur or Cur > Count or (NodePos(Cur) - Pos).Magnitude > NodeFar then
            Cur = NearestNode(Pos)
            S.NodeObj = Obj.Id
        end

        local Dir = Goal >= Cur and 1 or -1
        while Cur ~= Goal do
            local Here = (NodePos(Cur) - Pos).Magnitude
            local Nxt = Cur + Dir
            local NxtD = (NodePos(Nxt) - Pos).Magnitude
            if Here < NodeReach or NxtD <= Here then
                Cur = Nxt
            else
                break
            end
        end
        S.NodeIdx = Cur
        if Cur == Goal then return nil end

        -- Đi tắt: chọn node xa nhất trong tầm nhìn thẳng
        local Best = Cur
        for K = 1, NodeLookAhead do
            local I = Cur + Dir * K
            if (Dir > 0 and I > Goal) or (Dir < 0 and I < Goal) then break end
            local P = NodePos(I)
            local To = P - Pos
            if not CastBlocked(Character, Pos, To, To.Magnitude, NodeRadius) then Best = I end
        end
        S.NodeIdx = Best
        return NodePos(Best)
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
        if Now - S.PausedSince > AvoidSqueezeTime then
            -- Kín hết mọi hướng: thay vì đứng chờ, bật chế độ chui xuyên
            S.Squeeze, S.SqueezeAt = true, Now
            Notify("Squeeze", "Lối hẹp, đang chui xuyên qua")
            return Aim
        end
        return Pos
    end

    -- Đang cần di chuyển mà không nhích được -> kẹt -> bật chế độ chui
    local function TrackStuck(Character, Pos, Aim)
        local Now = Env.Now
        if S.Squeeze then
            local Delta = Aim - Pos
            if CastBlocked(Character, Pos, Delta, Delta.Magnitude, 0.5) then S.SqueezeAt = Now end
            if Now - S.SqueezeAt > SqueezeHold then
                S.Squeeze = false
                S.StuckPos = nil
            end
            return
        end
        if not S.StuckPos or (Pos - S.StuckPos).Magnitude > StuckDist then
            S.StuckPos, S.StuckAt = Pos, Now
        elseif Now - S.StuckAt > StuckTime then
            S.Squeeze, S.SqueezeAt = true, Now
            S.StuckPos = nil
            Notify("Squeeze", "Bị kẹt ở lối hẹp, đang chui xuyên qua")
        end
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
            if P:IsA("BasePart") then
                if P.Parent == Character and CoreParts[P.Name] then
                    -- Phần lõi chỉ tắt va chạm khi đang ở chế độ chui; hết chế độ thì trả lại
                    if S.Squeeze then
                        if Noclip[P] == nil then Noclip[P] = P.CanCollide end
                        P.CanCollide = false
                    elseif Noclip[P] ~= nil then
                        P.CanCollide = Noclip[P]
                        Noclip[P] = nil
                    end
                else
                    if Noclip[P] == nil then Noclip[P] = P.CanCollide end
                    P.CanCollide = false
                end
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
        if Arrived then
            S.Squeeze, S.StuckPos = false, nil
        else
            if S.ObjSeen ~= Obj.Id then
                S.ObjSeen = Obj.Id
                S.Squeeze, S.StuckPos = false, nil
            end
            local Via = NodeAim(Character, RootPart, Obj, Aim)
            if Via then
                Aim = Via
            elseif not S.Squeeze then
                Aim = Steer(Character, RootPart, Obj, Aim)
            end
            TrackStuck(Character, RootPart.Position, Aim)
        end
        Fly(Character, Humanoid, RootPart, Aim, Arrived, Dt)
    end)
end

return Module
