local KeyItemNames = { "Key", "KeyBackdoor" }
local KeyPickupName = "KeyObtain"
local DrawerPromptName = "ActivateEventPrompt"
local DoorWait = 1
local HoverHeight = 3
local EmptyList = {}

-- Walking / pathing (physics based, the Humanoid does the moving so map collision always applies)
local ArriveFlat = 2.5      -- studs: distance at which a waypoint counts as reached
local VerticalSlack = 6     -- studs: allowed height difference when judging "arrived"
local PathRetry = 1         -- seconds between path requests
local StuckCheck = 0.6      -- seconds between stuck checks
local StuckMove = 0.4       -- studs: less movement than this per check = stuck

-- Partial collision bypass.
-- Only these parts of OUR character keep collision, so walls/floors/ceilings/map bounds still block us.
-- Everything else on our character (arms, legs, hands, feet, accessories, tools) stops colliding,
-- which removes snagging on props/doorframes. Map geometry is never modified.
local CoreParts = { HumanoidRootPart = true, Head = true, Torso = true, UpperTorso = true, LowerTorso = true }

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")

local Module = { ApiVersion = 1 }

local S = { On = false, Room = nil, RoomNum = nil, AttrSeen = nil, Active = nil, CollChar = nil, Walking = false, Character = nil, Humanoid = nil, Root = nil, Gen = 0 }
local Conditions = {}
local Env = {}

-- Original CanCollide values we changed (so they can always be restored)
local OwnSaved = setmetatable({}, { __mode = "k" })
local OtherSaved = setmetatable({}, { __mode = "k" })

local function Flat(V)
    return Vector3.new(V.X, 0, V.Z)
end

local function FlatDist(A, B)
    return Flat(A - B).Magnitude
end

local function RestoreCollisions()
    for Part, Original in OwnSaved do
        if Part.Parent then Part.CanCollide = Original end
    end
    table.clear(OwnSaved)
    for Part, Original in OtherSaved do
        if Part.Parent then Part.CanCollide = Original end
    end
    table.clear(OtherSaved)
    S.CollChar = nil
end

-- Stop driving the Humanoid and hand control back to the player.
local function StopMove()
    if not S.Walking then return end
    S.Walking = false
    S.Aim = nil
    S.Waypoints = nil
    local Humanoid = S.Humanoid
    if Humanoid and Humanoid.Parent then Humanoid:Move(Vector3.zero, false) end
    S.Humanoid = nil
    S.Character = nil
    S.Root = nil
end

-- Fully release: stop walking and stop reducing collisions.
local function Release()
    S.Active = nil
    StopMove()
    RestoreCollisions()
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
    -- walking state
    S.Gen = (S.Gen or 0) + 1
    S.Aim = nil
    S.Waypoints = nil
    S.WpIdx = 1
    S.GoalId = nil
    S.GoalPos = nil
    S.PathAt = 0
    S.PathBusy = false
    S.LastPos = nil
    S.LastCheck = 0
    S.StuckCount = 0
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
    if not S.On then Release() end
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
        local Reach = Obj.Reach or 2
        local Here = Env.Pos
        local Arrived = (Obj.Pos - Here).Magnitude <= Reach
            or (FlatDist(Obj.Pos, Here) <= Reach and math.abs(Obj.Pos.Y - Here.Y) <= VerticalSlack)
        if Arrived and Obj.Act then Obj.Act() end
        return Obj.Pos, Arrived
    end

    -- Ask the engine's pathfinder for a route over real, collidable geometry.
    -- If it fails (e.g. door still closed) we simply walk straight and let physics block us.
    local function RequestPath(From, To)
        S.PathBusy = true
        S.PathAt = tick()
        local Gen = S.Gen
        task.spawn(function()
            pcall(function()
                local Path = PathfindingService:CreatePath({
                    AgentRadius = 2,
                    AgentHeight = 5,
                    AgentCanJump = true,
                    WaypointSpacing = 4,
                })
                Path:ComputeAsync(From, To)
                if Gen == S.Gen and Path.Status == Enum.PathStatus.Success then
                    S.Waypoints = Path:GetWaypoints()
                    S.WpIdx = 1
                end
            end)
            if Gen == S.Gen then S.PathBusy = false end
        end)
    end

    -- Record the objective for this frame; the actual movement is applied in Stepped (below),
    -- after the default control script, so our Humanoid:Move call is not overwritten.
    local function Walk(Character, Humanoid, RootPart, Obj, Aim, Arrived)
        if not S.Walking then
            S.Walking = true
            S.Character = Character
            S.Humanoid = Humanoid
            S.Root = RootPart
        end
        if Arrived then
            S.Aim = nil
            S.Waypoints = nil
            return
        end
        if S.GoalId ~= Obj.Id or not S.GoalPos or (S.GoalPos - Aim).Magnitude > 3 then
            S.GoalId, S.GoalPos = Obj.Id, Aim
            S.Waypoints = nil
            S.PathAt = 0
        end
        S.Aim = Aim
        if not S.Waypoints and not S.PathBusy and Env.Now - S.PathAt > PathRetry then
            RequestPath(RootPart.Position, Aim)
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
            if FlatDist(Stand, Env.Pos) > 3 or math.abs(Stand.Y - Env.Pos.Y) > VerticalSlack then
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

    -- Runs every physics step, before the simulation:
    --  1) partial collision bypass (never touches terrain / map parts, never the core body parts)
    --  2) applies the walking input to the Humanoid (normal Humanoid movement = normal collision)
    Connections.AutoDoorNoclip = RunService.Stepped:Connect(function()
        local Char = S.On and S.Active or nil
        if not Char or not Char.Parent then
            if next(OwnSaved) or next(OtherSaved) then RestoreCollisions() end
            return
        end
        if S.CollChar ~= Char then
            RestoreCollisions()
            S.CollChar = Char
        end

        -- own character: drop collision on non-core parts only
        for _, P in Char:GetDescendants() do
            if P:IsA("BasePart") and not (P.Parent == Char and CoreParts[P.Name]) then
                if OwnSaved[P] == nil then OwnSaved[P] = P.CanCollide end
                if P.CanCollide then P.CanCollide = false end
            end
        end

        -- other players: ignore them locally so we can slide through instead of getting pushed/blocked
        for _, Plr in Players:GetPlayers() do
            local Other = Plr ~= LocalPlayer and Plr.Character
            if Other then
                for _, P in Other:GetDescendants() do
                    if P:IsA("BasePart") then
                        if OtherSaved[P] == nil then OtherSaved[P] = P.CanCollide end
                        if P.CanCollide then P.CanCollide = false end
                    end
                end
            end
        end

        -- walking
        if not S.Walking then return end
        local Humanoid, Root = S.Humanoid, S.Root
        if not Humanoid or not Humanoid.Parent or not Root or not Root.Parent then return end
        local Aim = S.Aim
        if not Aim then
            Humanoid:Move(Vector3.zero, false)
            return
        end
        local Pos = Root.Position
        local Target = Aim
        local Wps = S.Waypoints
        if Wps then
            local Wp = Wps[S.WpIdx]
            while Wp and FlatDist(Wp.Position, Pos) < ArriveFlat do
                S.WpIdx += 1
                Wp = Wps[S.WpIdx]
            end
            if Wp then
                Target = Wp.Position
                if Wp.Action == Enum.PathWaypointAction.Jump then Humanoid.Jump = true end
            else
                S.Waypoints = nil
            end
        end
        local Dir = Flat(Target - Pos)
        if Dir.Magnitude > 0.5 then
            Humanoid:Move(Dir.Unit, false)
        else
            Humanoid:Move(Vector3.zero, false)
        end

        -- stuck handling: jump (legit) and ask for a fresh path, never force the position
        local Now = tick()
        if Now - S.LastCheck >= StuckCheck then
            if S.LastPos and FlatDist(S.LastPos, Pos) < StuckMove and Dir.Magnitude > 1.5 then
                Humanoid.Jump = true
                S.StuckCount += 1
                if S.StuckCount >= 3 then
                    S.Waypoints = nil
                    S.PathAt = 0
                    S.StuckCount = 0
                end
            else
                S.StuckCount = 0
            end
            S.LastPos, S.LastCheck = Pos, Now
        end
    end)

    -- Respawn / character removal: give every collision flag back immediately.
    Connections.AutoDoorRespawn = LocalPlayer.CharacterRemoving:Connect(function()
        Release()
    end)

    Connections.AutoDoorLoop = RunService.Heartbeat:Connect(function()
        if not S.On then
            Release()
            return
        end
        local Character, Humanoid, RootPart = GetRefs()
        if not Character or not Humanoid or not RootPart or not RootPart.Parent or Humanoid.Health <= 0 then
            Release()
            return
        end
        if Character:GetAttribute("Hiding") == true or Functions.GetMinecart() then
            Release()
            return
        end
        if S.Character and S.Character ~= Character then StopMove() end
        S.Active = Character
        local Attr = tonumber(LocalPlayer:GetAttribute("CurrentRoom"))
        if Attr and Attr ~= S.AttrSeen then
            S.AttrSeen = Attr
            if Attr ~= S.RoomNum then SetRoom(Attr) end
        end
        if not S.RoomNum then return end
        if not S.Room or not S.Room.Parent then
            S.Room = CurrentRooms:FindFirstChild(tostring(S.RoomNum))
            if not S.Room then
                Release()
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
            StopMove()
            return
        end
        local Aim, Arrived = Follow(Obj)
        Walk(Character, Humanoid, RootPart, Obj, Aim, Arrived)
    end)
end

return Module
