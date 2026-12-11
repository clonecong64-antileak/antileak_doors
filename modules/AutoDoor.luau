local KeyItemNames = { "Key", "KeyBackdoor" }
local KeyPickupName = "KeyObtain"
local DrawerPromptName = "ActivateEventPrompt"
local FlySpeed = 45
local DoorWait = 1                 -- chờ sau khi cửa mở (để cánh cửa mở hết) trước khi đi qua
local DoorOpenTimeout = 5          -- đứng trước cửa tối đa bao lâu để chờ cửa mở (không lao qua cửa đóng)
local HoverHeight = 3
local EmptyList = {}

local Module = { ApiVersion = 1 }

local S = {
    On = false, Room = nil, RoomNum = nil, AttrSeen = nil, Flying = false, Character = nil, Humanoid = nil,
    -- Cutscene / cúi người: giữ xuyên suốt các phòng nên không nằm trong ResetRoomState
    CutUntil = 0, CamUntil = 0, CamNormal = false, CutWaitStart = nil,
    Crouched = false, CrouchAt = 0, WantCrouch = false,
    PathToken = 0,
}
local Conditions = {}
local Env = {}
local Noclip = {}

local OtherSaved = {}
local CoreParts = { HumanoidRootPart = true, Head = true, Torso = true, UpperTorso = true, LowerTorso = true }
local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")

---------------------------------------------------------------------------
-- CẤU HÌNH
---------------------------------------------------------------------------
-- Né vật cản (chỉ còn dùng làm phương án dự phòng khi không tìm được đường)
local AvoidRadius = 0.9
local AvoidLook = 8
local AvoidStep = 6
local AvoidAngles = { 30, 60, 90, 120 }
local AvoidClearTime = 0.2
local AvoidSwitchTime = 1
local AvoidSqueezeTime = 0.6

-- Bám node (PathfindNodes) - phương án dự phòng khi PathfindingService không ra đường
local NodeLift = 3
local NodeReach = 2.5              -- tới gần điểm này trong khoảng này thì coi là đã qua
local NodeLookAhead = 5
local NodeRadius = 0.7
local NodeFar = 40

-- Chế độ chui xuyên tường. MẶC ĐỊNH TẮT: đây chính là thứ làm nhân vật lao qua tường rồi bị game kéo giật lại.
-- Chỉ bật nếu bạn thật sự muốn dùng lại hành vi cũ.
local AllowSqueeze = false
local StuckTime = 0.7
local StuckDist = 0.8
local SqueezeHold = 1.5

-- Tìm đường (PathfindingService)
local StandLift = 3                -- RootPart cách sàn bao nhiêu stud khi đứng (chỉnh nếu bị chìm/lơ lửng)
local CrouchLift = 2               -- ... khi cúi
local BodyWidth = 3                -- bề ngang thân dùng để quét va chạm
local StandBody = { H = 4, Off = 0.5 }   -- hộp quét khi đứng: cách sàn ~1.5 -> ~5.5 (bỏ qua bậc thang/vật thấp)
local CrouchBody = { H = 1.6, Off = 0.4 } -- hộp quét khi cúi: cách sàn ~1.6 -> ~3.2
local RelaxScale = 0.7             -- thu nhỏ bề ngang hộp quét khi bị kẹt lâu (lối quá hẹp)
local HeadY, HeadSize = 4.45, Vector3.new(1.6, 2.1, 1.6) -- vùng đầu (cách sàn 3.4 -> 5.5) để biết trần thấp cần cúi
local DirectMax = 60               -- đi thẳng nếu quét thấy sạch và gần hơn mức này
local DirectDY = 2.5               -- ... và chênh cao không quá mức này
local PathTries = 6                -- số điểm đích thử cho mỗi cấu hình tìm đường
local PathRetry = 1                -- tìm đường thất bại thì thử lại sau bao lâu (giây)
local PathDeviate = 30             -- lệch khỏi đường quá xa (bị kéo lại...) thì tìm lại
local PathLookAhead = 6            -- đi tắt tối đa N điểm phía trước nếu quét thấy sạch
local ShortcutEvery = 0.1
local BlockedRepath = 0.5          -- bị chặn quá lâu thì tìm lại đường
local GoalRings = { 0.5, 0.85 }    -- đứng cách mục tiêu bao nhiêu phần của tầm với khi mục tiêu nằm trong kệ/tường
local GoalSamples = 8
local PathProfiles = {
    { Radius = 2.0, Height = 5.5, Jump = false, Crouch = false },
    { Radius = 1.2, Height = 5.5, Jump = false, Crouch = false },
    { Radius = 1.2, Height = 3.2, Jump = false, Crouch = true },
    { Radius = 1.2, Height = 3.2, Jump = true, Crouch = true },
}

-- Cảnh phim (cutscene): cutscene boss (Figure, Seek...) phải chờ xong mới bay tiếp
local CutsceneHold = 7             -- remote Cutscene bắn -> chờ tối thiểu bấy nhiêu giây (giống AutoDamseek)
local CutsceneGrace = 0.8          -- chờ thêm sau khi camera trả về bình thường
local CutsceneMaxWait = 30         -- chờ tối đa (chống kẹt nếu nhận diện nhầm)

-- Thư viện (Figure) / cần gạt
local ScanEvery = 3                -- quét lại các vật phẩm trong phòng mỗi N giây
local MaxTries = 8                 -- bấm 1 mục tiêu quá số lần này mà không được thì bỏ qua
local PadlockReach = 6
local PadlockSettle = 3            -- sau khi nhập mã, chờ bấy nhiêu giây rồi đi tiếp ra cửa

local CastParams = RaycastParams.new()
CastParams.FilterType = Enum.RaycastFilterType.Exclude
CastParams.RespectCanCollide = true
CastParams.IgnoreWater = true

local OvParams = OverlapParams.new()
OvParams.FilterType = Enum.RaycastFilterType.Exclude
OvParams.RespectCanCollide = true

local FilterStamp, FilterChar = -1, nil

local IdMap = setmetatable({}, { __mode = "k" })
local IdCounter = 0
local function IdOf(Inst)
    local Id = IdMap[Inst]
    if not Id then
        IdCounter += 1
        Id = IdCounter
        IdMap[Inst] = Id
    end
    return Id
end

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

local ReleaseCrouch = function() end -- được gán lại trong Init

local function StopFly()
    S.Squeeze = false
    S.StuckPos = nil
    ReleaseCrouch()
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
    S.OpenSeenAt = nil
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
    -- Tìm đường
    S.Path = nil
    S.Job = nil
    S.JobId = nil
    S.PathToken += 1               -- huỷ mọi job tìm đường đang chạy dở của phòng cũ
    S.PathState = nil
    S.PathFailAt = -1e9
    S.BlockedSince = nil
    S.BlockRepaths = 0
    S.Stucks = 0
    S.Relax = false
    S.LosWaived = nil
    S.WantCrouch = false
    -- Thư viện / cần gạt
    S.Scan = nil
    S.Skip = setmetatable({}, { __mode = "k" })
    S.Tries = setmetatable({}, { __mode = "k" })
    S.Sticky = {}
    S.PadSeen = false
    S.PadDone = false
    S.PadSentAt = nil
    S.PadCodeAt = 0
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

function Module.Cleanup()
    Module.SetEnabled(false)
end

function Module.Init(Ctx)
    local Functions, Connections = Ctx.Functions, Ctx.Connections
    local RunService, LocalPlayer = Ctx.RunService, Ctx.LocalPlayer
    local CurrentRooms, GetRefs = Ctx.CurrentRooms, Ctx.GetRefs
    local State, Globals = Ctx.State, Ctx.Globals
    local RemotesFolder, GetMainGame = Ctx.RemotesFolder, Ctx.GetMainGame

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

    local function InstPos(Inst)
        if Inst:IsA("BasePart") then return Inst.Position end
        if Inst:IsA("Model") then
            local Ok, P = pcall(function()
                return (Inst.PrimaryPart and Inst.PrimaryPart.Position) or Inst:GetPivot().Position
            end)
            return Ok and P or nil
        end
        local B = Inst:FindFirstChildWhichIsA("BasePart", true)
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

    ---------------------------------------------------------------------------
    -- Cast / quét va chạm
    ---------------------------------------------------------------------------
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
        OvParams.FilterDescendantsInstances = Filter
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

    -- Có nhìn thẳng thấy mục tiêu không (bỏ qua chính vật thể mục tiêu)
    local function HasLOS(Character, From, To, Inst)
        RefreshFilter(Character)
        local Dir = To - From
        if Dir.Magnitude < 0.5 then return true end
        local Hit = workspace:Raycast(From, Dir, CastParams)
        if not Hit then return true end
        return Inst ~= nil and Hit.Instance:IsDescendantOf(Inst)
    end

    -- Điểm sàn dưới một vị trí
    local function FloorAt(Character, Pos, Up, Down)
        RefreshFilter(Character)
        local Hit = workspace:Raycast(Pos + Vector3.new(0, Up, 0), Vector3.new(0, -Down, 0), CastParams)
        return Hit and Hit.Position or nil
    end

    -- Quét thân người (hộp) từ From tới To. true = bị chặn.
    local function Sweep(Character, From, To, Crouch)
        local Delta = To - From
        local Len = Delta.Magnitude
        if Len < 0.3 then return false end
        RefreshFilter(Character)
        local Dim = Crouch and CrouchBody or StandBody
        local W = S.Relax and BodyWidth * RelaxScale or BodyWidth
        local Size = Vector3.new(W, Dim.H, W)
        local Unit = Delta.Unit
        local Origin, Remain = From, Len
        for _ = 1, 4 do
            local Center = Origin + Vector3.new(0, Dim.Off, 0)
            local Hit = workspace:Blockcast(CFrame.new(Center), Size, Unit * Remain, CastParams)
            if not Hit then return false end
            local Ignorable = false
            if Hit.Distance < 0.05 and Hit.Normal:Dot(Unit) > -0.1 then
                Ignorable = true -- đang chạm sẵn và không đi vào vật đó
            elseif Hit.Normal.Y > 0.85 then
                -- mặt hướng lên (sàn/bậc thang) sát đáy hộp thì không tính là vật cản
                local Bottom = Center.Y + Unit.Y * Hit.Distance - Dim.H / 2
                if Hit.Position.Y < Bottom + 0.4 then Ignorable = true end
            end
            if not Ignorable then return true end
            local Adv = Hit.Distance + 0.3
            Origin = Origin + Unit * Adv
            Remain = Remain - Adv
            if Remain <= 0.3 then return false end
        end
        return false
    end

    -- Quét đứng; nếu bị chặn thì thử cúi. Trả về: bị chặn?, cần cúi?, điểm bay tới thực tế
    local function SweepAuto(Character, From, StandAim, HintCrouch)
        local CrouchAim = StandAim - Vector3.new(0, StandLift - CrouchLift, 0)
        if HintCrouch then
            if not Sweep(Character, From, CrouchAim, true) then return false, true, CrouchAim end
            if not Sweep(Character, From, StandAim, false) then return false, false, StandAim end
            return true, false, StandAim
        end
        if not Sweep(Character, From, StandAim, false) then return false, false, StandAim end
        if not Sweep(Character, From, CrouchAim, true) then return false, true, CrouchAim end
        return true, false, StandAim
    end

    -- Trần thấp tại điểm sàn này (đứng không lọt đầu)?
    local function HeadBlocked(Character, FloorPos)
        RefreshFilter(Character)
        local Ok, Parts = pcall(function()
            return workspace:GetPartBoundsInBox(CFrame.new(FloorPos + Vector3.new(0, HeadY, 0)), HeadSize, OvParams)
        end)
        return Ok and #Parts > 0
    end

    local function MarkCrouch(Character, Wps)
        local N = #Wps
        local Flags = {}
        for I = 1, N do Flags[I] = HeadBlocked(Character, Wps[I].Pos) end
        for I = 1, N - 1 do
            if not Flags[I] or not Flags[I + 1] then
                if HeadBlocked(Character, (Wps[I].Pos + Wps[I + 1].Pos) / 2) then
                    Flags[I], Flags[I + 1] = true, true
                end
            end
        end
        for I = 1, N do
            Wps[I].Crouch = Flags[I] or Flags[I - 1] == true or Flags[I + 1] == true
        end
    end

    ---------------------------------------------------------------------------
    -- Tìm đường ngắn nhất không vật cản (PathfindingService)
    ---------------------------------------------------------------------------
    -- Các điểm sàn có thể đứng để với tới mục tiêu (mục tiêu có thể nằm trong kệ/tường/hầm nên không đứng thẳng tại đó được)
    local function BuildGoals(Character, Obj, StartFloor, NeedLos)
        local Reach = (Obj.Reach or 2) - 0.15
        local Primary, Ring, Seen = {}, {}, {}
        local function Add(List, Floor)
            if not Floor then return end
            local Lifted = Floor + Vector3.new(0, StandLift, 0)
            if (Lifted - Obj.Pos).Magnitude > Reach then return end
            local Key = string.format("%d,%d,%d", math.floor(Floor.X / 1.5), math.floor(Floor.Y / 1.5), math.floor(Floor.Z / 1.5))
            if Seen[Key] then return end
            if NeedLos and not HasLOS(Character, Lifted, Obj.Pos, Obj.Inst) then return end
            Seen[Key] = true
            table.insert(List, Floor)
        end
        Add(Primary, Obj.Floor)
        Add(Primary, FloorAt(Character, Obj.Pos, 1, 14))
        for _, Mul in GoalRings do
            local R = math.max(Reach * Mul, 1)
            for K = 0, GoalSamples - 1 do
                local A = (K / GoalSamples) * math.pi * 2
                local P = Obj.Pos + Vector3.new(math.cos(A) * R, 0, math.sin(A) * R)
                Add(Ring, FloorAt(Character, P, 1, 40))
            end
        end
        table.sort(Ring, function(A, B) return FlatDist(A, StartFloor) < FlatDist(B, StartFloor) end)
        for _, F in Ring do table.insert(Primary, F) end
        return Primary
    end

    local function BuildPath(Character, StartPos, Obj)
        local StartFloor = FloorAt(Character, StartPos, 1, 14) or (StartPos - Vector3.new(0, StandLift, 0))
        local Goals = BuildGoals(Character, Obj, StartFloor, Obj.Inst ~= nil and not Obj.NoLos)
        local Waived = false
        if #Goals == 0 and Obj.Inst ~= nil and not Obj.NoLos then
            -- Không có chỗ nào nhìn thấy mục tiêu: chấp nhận đứng gần là đủ
            Goals = BuildGoals(Character, Obj, StartFloor, false)
            Waived = true
        end
        if #Goals == 0 then return nil end
        for _, Pr in PathProfiles do
            for I = 1, math.min(#Goals, PathTries) do
                local G = Goals[I]
                if FlatDist(G, StartFloor) < 2 and math.abs(G.Y - StartFloor.Y) < 3 then
                    return { Wps = { { Pos = G, Crouch = false } }, Idx = 1, Goal = G, ObjPos = Obj.Pos, Waived = Waived }
                end
                local Path = PathfindingService:CreatePath({
                    AgentRadius = Pr.Radius, AgentHeight = Pr.Height,
                    AgentCanJump = Pr.Jump, AgentCanClimb = false, WaypointSpacing = 4,
                })
                local Ok = pcall(function() Path:ComputeAsync(StartFloor, G) end)
                if Ok and Path.Status == Enum.PathStatus.Success then
                    local Wps = {}
                    for _, W in Path:GetWaypoints() do table.insert(Wps, { Pos = W.Position, Crouch = false }) end
                    if #Wps > 0 then
                        if Pr.Crouch then MarkCrouch(Character, Wps) end
                        return { Wps = Wps, Idx = 1, Goal = G, ObjPos = Obj.Pos, Waived = Waived }
                    end
                end
            end
        end
        return nil
    end

    -- Tìm đường chạy ngầm (không chặn vòng lặp chính). Trong lúc chờ nhân vật đứng yên, không lao đại.
    local function RequestPath(Character, RootPart, Obj)
        if S.Job and S.JobId == Obj.Id then
            S.PathState = "pending"
            return
        end
        if Env.Now - S.PathFailAt < PathRetry then
            S.PathState = "failed"
            return
        end
        S.PathToken += 1
        local Token = S.PathToken
        S.Job, S.JobId = Token, Obj.Id
        S.PathState = "pending"
        local StartPos = RootPart.Position
        task.spawn(function()
            local Ok, Res = pcall(BuildPath, Character, StartPos, Obj)
            if S.Job == Token then S.Job, S.JobId = nil, nil end
            if Token ~= S.PathToken then return end -- đã đổi mục tiêu/phòng, bỏ kết quả cũ
            if Ok and Res then
                Res.Id = Obj.Id
                S.Path = Res
                S.PathState = "ok"
                if Res.Waived then S.LosWaived = Obj.Id end
            else
                S.Path = nil
                S.PathFailAt = tick()
                S.PathState = "failed"
            end
        end)
    end

    local function WpStand(P, I)
        local W = P.Wps[I]
        return W.Pos + Vector3.new(0, StandLift, 0), W.Crouch
    end

    -- Điểm cần bay tới theo đường đã tính, hoặc nil nếu phải đứng chờ
    local function PlanAim(Character, RootPart, Obj)
        local Now = Env.Now
        local P = S.Path
        if P and (P.Id ~= Obj.Id or (Obj.Pos - P.ObjPos).Magnitude > 6) then
            P = nil
            S.Path = nil
        end
        if not P then
            RequestPath(Character, RootPart, Obj)
            return nil
        end
        local Pos = RootPart.Position
        local N = #P.Wps
        local I = math.min(P.Idx, N)
        local function Actual(K)
            local W = P.Wps[K]
            return W.Pos + Vector3.new(0, W.Crouch and CrouchLift or StandLift, 0)
        end
        if (Actual(I) - Pos).Magnitude > PathDeviate then
            S.Path = nil
            S.PathFailAt = -1e9
            return nil
        end
        while I < N and (Actual(I) - Pos).Magnitude <= NodeReach do I += 1 end

        -- Đi tắt: chọn điểm xa nhất phía trước mà quét thân người thấy sạch
        if Now - (P.ShortAt or 0) >= ShortcutEvery then
            P.ShortAt = Now
            local Best = I
            for K = I + 1, math.min(N, I + PathLookAhead) do
                local Stand, Hint = WpStand(P, K)
                if not SweepAuto(Character, Pos, Stand, Hint) then Best = K end
            end
            I = Best
        end
        P.Idx = I

        if I >= N and (Actual(I) - Pos).Magnitude <= NodeReach then
            S.LosWaived = Obj.Id -- đã tới cuối đường: đứng gần là đủ, khỏi đòi nhìn thẳng thấy mục tiêu
        end

        local Stand, Hint = WpStand(P, I)
        local Blocked, Crouch, Aim = SweepAuto(Character, Pos, Stand, Hint)
        if Blocked then
            -- Không lao vào vật cản: đứng lại, quá lâu thì tính lại đường
            S.BlockedSince = S.BlockedSince or Now
            if Now - S.BlockedSince > BlockedRepath then
                S.BlockedSince = nil
                S.Path = nil
                S.PathFailAt = -1e9
                S.BlockRepaths += 1
                if S.BlockRepaths >= 3 and not S.Relax then
                    S.Relax = true
                    Notify("Relax", "Lối rất hẹp, thu nhỏ vùng quét để lọt qua")
                end
            end
            return nil
        end
        S.BlockedSince = nil
        S.WantCrouch = Crouch
        return Aim
    end

    ---------------------------------------------------------------------------
    -- Phương án dự phòng: bám node PathfindNodes + né cục bộ (chỉ dùng khi PathfindingService không ra đường)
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
        if AllowSqueeze and Now - S.PausedSince > AvoidSqueezeTime then
            S.Squeeze, S.SqueezeAt = true, Now
            Notify("Squeeze", "Lối hẹp, đang chui xuyên qua")
            return Aim
        end
        return Pos
    end

    ---------------------------------------------------------------------------
    -- Điều hướng tổng hợp: đi thẳng nếu sạch -> đường PathfindingService -> node/né cục bộ -> đứng chờ
    ---------------------------------------------------------------------------
    local function Navigate(Character, RootPart, Obj, Aim)
        if S.Squeeze then return Aim end
        local Pos = RootPart.Position
        local Delta = Aim - Pos
        S.WantCrouch = false
        if Delta.Magnitude <= DirectMax and math.abs(Delta.Y) <= DirectDY then
            local Blocked, Crouch, Used = SweepAuto(Character, Pos, Aim, false)
            if not Blocked then
                S.WantCrouch = Crouch
                S.BlockedSince = nil
                return Used
            end
        end
        local Planned = PlanAim(Character, RootPart, Obj)
        if Planned then return Planned end
        if S.PathState ~= "failed" then return nil end

        local Fallback = NodeAim(Character, RootPart, Obj, Aim)
        if not Fallback then Fallback = Steer(Character, RootPart, Obj, Aim) end
        if S.Squeeze then return Fallback or Aim end
        if Fallback then
            local Blocked, Crouch, Used = SweepAuto(Character, Pos, Fallback, false)
            if not Blocked then
                S.WantCrouch = Crouch
                return Used
            end
        end
        Notify("NoPath", "Chưa tìm được đường đi an toàn, đang thử lại")
        return nil
    end

    -- Đang cần di chuyển mà không nhích được -> kẹt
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
            S.StuckPos = nil
            if AllowSqueeze then
                S.Squeeze, S.SqueezeAt = true, Now
                Notify("Squeeze", "Bị kẹt ở lối hẹp, đang chui xuyên qua")
            else
                -- Tính lại đường thay vì xuyên tường; kẹt nhiều lần thì thu nhỏ vùng quét
                S.Path = nil
                S.PathFailAt = -1e9
                S.Stucks += 1
                if S.Stucks >= 2 and not S.Relax then
                    S.Relax = true
                    Notify("Relax", "Bị kẹt, thu nhỏ vùng quét để lọt qua")
                end
            end
        end
    end

    ---------------------------------------------------------------------------
    -- Cúi người
    ---------------------------------------------------------------------------
    local function ApplyCrouch(Want, Force)
        if S.Crouched == Want then return end
        local Now = tick()
        if not Force and Now - S.CrouchAt < 0.25 then return end
        S.CrouchAt = Now
        S.Crouched = Want
        local Done = false
        local MG = GetMainGame()
        if type(MG) == "table" and type(MG.crouch) == "function" then
            Done = pcall(function() MG.crouch(Want) end) -- cùng cách MinecartAutoDrive đang dùng
        end
        if not Done then
            local R = RemotesFolder and RemotesFolder:FindFirstChild("Crouch")
            if R then
                pcall(function() R:FireServer(Want, true) end)
                Globals.RealCrouch = Want
            end
        end
    end
    ReleaseCrouch = function()
        if S.Crouched then ApplyCrouch(false, true) end
    end

    ---------------------------------------------------------------------------
    -- Cảnh phim (cutscene)
    ---------------------------------------------------------------------------
    local CutRemote = RemotesFolder and RemotesFolder:FindFirstChild("Cutscene")
    if CutRemote and CutRemote:IsA("RemoteEvent") then
        Connections.AutoDoorCutscene = CutRemote.OnClientEvent:Connect(function()
            S.CutUntil = tick() + CutsceneHold
        end)
    end

    local function CutsceneActive(Now)
        if State.RemoveCutscenes then return false end -- người dùng đã tắt cutscene, khỏi chờ
        local Cam = workspace.CurrentCamera
        local Free = State.Freecam == true or (Globals.Fly ~= nil and Globals.Fly.Active == true)
        if Cam then
            if Cam.CameraType == Enum.CameraType.Scriptable then
                -- Chỉ tin dấu hiệu này nếu từng thấy camera ở trạng thái bình thường (khỏi nhận nhầm nếu game luôn Scriptable)
                if S.CamNormal and not Free then S.CamUntil = Now + CutsceneGrace end
            else
                S.CamNormal = true
            end
        end
        if math.max(S.CutUntil, S.CamUntil) > Now then
            S.CutWaitStart = S.CutWaitStart or Now
            return Now - S.CutWaitStart < CutsceneMaxWait
        end
        S.CutWaitStart = nil
        return false
    end

    ---------------------------------------------------------------------------
    -- Quét vật phẩm trong phòng (sách, giấy, cần gạt, ổ khoá) - có giới hạn tần suất
    ---------------------------------------------------------------------------
    local function GetScan()
        local Room = Env.Room
        local Sc = S.Scan
        if Sc and Sc.Room == Room and Env.Now - Sc.At < ScanEvery then return Sc end
        Sc = { Room = Room, At = Env.Now, Books = {}, Levers = {}, Papers = {}, Padlock = nil }
        for _, D in Room:GetDescendants() do
            local N = D.Name
            if N == "LiveHintBook" then
                table.insert(Sc.Books, D)
            elseif N == "LeverForGate" then
                table.insert(Sc.Levers, D)
            elseif N == "LibraryHintPaper" or N == "LibraryHintPaperHard" then
                if D:FindFirstChildWhichIsA("ProximityPrompt", true) then table.insert(Sc.Papers, D) end
            elseif N == "Padlock" then
                Sc.Padlock = D
            end
        end
        S.Scan = Sc
        return Sc
    end

    local PromptCache = setmetatable({}, { __mode = "k" })
    local function PromptOf(Inst)
        local P = PromptCache[Inst]
        if P and P.Parent then return P end
        if Inst:IsA("ProximityPrompt") then
            P = Inst
        else
            P = Inst:FindFirstChildWhichIsA("ProximityPrompt", true)
        end
        PromptCache[Inst] = P
        return P
    end

    local function LiveTargets(List)
        local Out = {}
        for _, Inst in List do
            if Inst.Parent and not S.Skip[Inst] then
                local Prompt = PromptOf(Inst)
                if Prompt and Prompt.Parent then table.insert(Out, { Inst = Inst, Prompt = Prompt }) end
            end
        end
        return Out
    end

    -- Chọn mục tiêu gần nhất, giữ nguyên mục tiêu đang theo cho tới khi xong (khỏi bay qua bay lại)
    local function Nearest(Kind, List)
        local Cur = S.Sticky[Kind]
        if Cur then
            for _, T in List do
                if T.Inst == Cur then return T end
            end
        end
        local Best, BestD
        for _, T in List do
            local P = PromptPos(T.Prompt)
            if P then
                local D = (P - Env.Pos).Magnitude
                if not BestD or D < BestD then Best, BestD = T, D end
            end
        end
        S.Sticky[Kind] = Best and Best.Inst or nil
        return Best
    end

    local function PromptObj(Id, Prompt, Inst, Cooldown)
        local Pos = PromptPos(Prompt)
        if not Pos then
            S.Skip[Inst] = true
            return nil
        end
        return {
            Id = Id .. ":" .. IdOf(Inst),
            Pos = Pos,
            Reach = math.clamp((Prompt.MaxActivationDistance or 8) - 2, 3, 8),
            Inst = Inst,
            Act = function()
                if Env.Now - (S.ActAt[Prompt] or 0) < (Cooldown or 0.7) then return end
                S.ActAt[Prompt] = Env.Now
                S.Tries[Inst] = (S.Tries[Inst] or 0) + 1
                if S.Tries[Inst] > MaxTries then
                    S.Skip[Inst] = true
                    S.Sticky[Id] = nil
                end
                Functions.FirePrompt(Prompt)
            end,
        }
    end

    local function HasPaper()
        return Functions.HasItem("LibraryHintPaper") ~= nil or Functions.HasItem("LibraryHintPaperHard") ~= nil
    end

    ---------------------------------------------------------------------------
    -- Bay + vòng lặp chính
    ---------------------------------------------------------------------------
    local function Follow(Obj)
        if (Obj.Pos - Env.Pos).Magnitude <= (Obj.Reach or 2) then
            -- Mục tiêu có thể nằm sau tường/dưới sàn: phải nhìn thẳng thấy (hoặc đã tới cuối đường) mới tính là tới
            if Obj.NoLos or Obj.Inst == nil or S.LosWaived == Obj.Id or HasLOS(Env.Character, Env.Pos, Obj.Pos, Obj.Inst) then
                if Obj.Act then Obj.Act() end
                return Obj.Pos, true
            end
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

    ---------------------------------------------------------------------------
    -- Các điều kiện (ưu tiên số nhỏ chạy trước; trả false = dừng và không làm gì)
    ---------------------------------------------------------------------------
    Module.AddCondition("Cutscene", 1, function()
        if CutsceneActive(Env.Now) then
            Notify("Cutscene", "Đang chờ cảnh phim kết thúc")
            return false
        end
        return nil
    end)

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

    -- Phòng Figure (thư viện): giấy ghi nhớ -> lần lượt từng sách -> ổ khoá nhập mật mã -> ra cửa
    Module.AddCondition("Library", 8, function()
        if not Env.Room or S.PadDone then return nil end
        local Scan = GetScan()
        local Pad = Scan.Padlock
        if not Pad and Globals.Padlock and Globals.Padlock.Parent and Globals.Padlock:IsDescendantOf(Env.Room) then
            Pad = Globals.Padlock
        end
        if Pad then S.PadSeen = true end
        if S.PadSeen and (not Pad or not Pad.Parent) then
            S.PadDone = true -- ổ khoá đã biến mất = đã mở
            return nil
        end
        local Books = LiveTargets(Scan.Books)
        local Papers = (not HasPaper()) and LiveTargets(Scan.Papers) or EmptyList
        if not Pad and #Books == 0 and #Papers == 0 then return nil end
        if Env.Door and IsOpen(Env.Door) then return nil end
        if S.PadSentAt and Env.Now - S.PadSentAt > PadlockSettle then
            S.PadDone = true
            return nil
        end

        local Code = Functions.GetLibraryCode and Functions.GetLibraryCode() or nil
        local Complete = type(Code) == "string" and Code ~= "" and not string.find(Code, "_", 1, true)

        if #Papers > 0 then
            local T = Nearest("paper", Papers)
            if T then
                Notify("LibPaper", "Thư viện: đi lấy giấy ghi nhớ")
                return PromptObj("paper", T.Prompt, T.Inst, 0.7)
            end
        end
        if not Complete then
            local T = Nearest("book", Books)
            if T then
                Notify("LibBooks", "Thư viện: đi lấy từng cuốn sách")
                return PromptObj("book", T.Prompt, T.Inst, 0.7)
            end
            Notify("LibMissing", "Đã hết sách nhưng mật mã vẫn chưa đủ")
            return false
        end
        if not Pad then return nil end
        local Pos = InstPos(Pad)
        if not Pos then return nil end
        Notify("LibPad", "Thư viện: đủ mật mã, đi tới ổ khoá")
        return {
            Id = "padlock:" .. IdOf(Pad),
            Pos = Pos,
            Reach = PadlockReach,
            Inst = Pad,
            Act = function()
                if Env.Now - S.PadCodeAt < 1.2 then return end
                S.PadCodeAt = Env.Now
                local Remote = RemotesFolder and RemotesFolder:FindFirstChild("PL")
                if not Remote then
                    Notify("NoPL", "Không tìm thấy remote nhập mật mã")
                    return
                end
                pcall(function() Remote:FireServer(Code) end)
                S.PadSentAt = S.PadSentAt or Env.Now
                Notify("PadSent", "Đã nhập mật mã: " .. Code)
            end,
        }
    end)

    -- Phòng có cần gạt (LeverForGate): tự tìm đường (kể cả xuống hầm, chui qua chỗ thấp) tới gạt
    Module.AddCondition("Lever", 9, function()
        if not Env.Room then return nil end
        local Scan = GetScan()
        if #Scan.Levers == 0 then return nil end
        local List = {}
        for _, T in LiveTargets(Scan.Levers) do
            local Used = T.Prompt:GetAttribute("Interactions")
            if not (Used and Used ~= 0) then table.insert(List, T) end
        end
        local T = Nearest("lever", List)
        if not T then return nil end
        Notify("Lever", "Phòng có cần gạt, đang đi tìm để gạt")
        return PromptObj("lever", T.Prompt, T.Inst, 0.8)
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
            NoLos = true, -- chìa khoá hay nằm trong ngăn kéo đóng nên không đòi nhìn thấy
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
            NoLos = true,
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
            S.OpenSeenAt = nil
            if (Stand - Env.Pos).Magnitude > 3 then
                return { Id = "stand", Pos = Stand, Reach = 3, NoLos = true }
            end
            S.StandSince = S.StandSince or Env.Now
            -- Chờ cửa mở thật sự (không lao qua cửa còn đóng rồi bị game kéo lại)
            if Env.Now - S.StandSince < DoorOpenTimeout then return false end
        else
            S.OpenSeenAt = S.OpenSeenAt or Env.Now
            if Env.Now - S.OpenSeenAt < DoorWait then return false end
        end
        if Flat(Env.Pos - DoorPos):Dot(Side) < -3 then
            local Next = S.RoomNum + 1
            if CurrentRooms:FindFirstChild(tostring(Next)) then SetRoom(Next) end
            return false
        end
        return { Id = "cross", Pos = Vector3.new(DoorPos.X, Stand.Y, DoorPos.Z) - Side * 10, Reach = 2, NoLos = true }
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
        Env.Locked = Env.Lock ~= nil and not S.PadDone
        Env.Nodes, Env.Count = Nodes, Count
        Env.Pos, Env.Humanoid, Env.Now = RootPart.Position, Humanoid, tick()
        Env.Character = Character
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
            S.BlockedSince = nil
        else
            if S.ObjSeen ~= Obj.Id then
                S.ObjSeen = Obj.Id
                S.Squeeze, S.StuckPos = false, nil
                S.BlockRepaths, S.Stucks, S.Relax = 0, 0, false
                S.BlockedSince = nil
            end
            local Target = Navigate(Character, RootPart, Obj, Aim)
            if Target then
                Aim = Target
                TrackStuck(Character, RootPart.Position, Aim)
            else
                Aim = RootPart.Position -- chưa có đường an toàn: đứng yên chờ, không lao vào tường
                S.StuckPos = nil
            end
            ApplyCrouch(S.WantCrouch)
        end
        Fly(Character, Humanoid, RootPart, Aim, Arrived, Dt)
    end)
end

return Module
