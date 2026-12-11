local Module = { Name = "ObjectHandler", ApiVersion = 1 }
local Initialized = false

function Module.Init(ctx)
    assert(type(ctx) == "table", "ObjectHandler.Init: thiếu ctx")
    if Initialized then return Module end
    for _, Key in ipairs({ "State", "Functions", "Objects", "Connections", "ObjConns", "Globals", "ESP", "FakePrompts", "Reg",
        "RandStr", "Entities", "ItemNames", "LockPromptNames", "CurrentRooms", "RemotesFolder", "LocalPlayer", "Workspace",
        "RunService", "GetFloor", "GetRootPart" }) do
        assert(ctx[Key] ~= nil or Key == "RemotesFolder" or Key == "CurrentRooms", "ObjectHandler.Init: ctx thiếu " .. Key)
    end
    Initialized = true

    local State, Functions, Objects, Connections, ObjConns, Globals = ctx.State, ctx.Functions, ctx.Objects, ctx.Connections, ctx.ObjConns, ctx.Globals
    local ESP, FakePrompts, Reg, _RandStr = ctx.ESP, ctx.FakePrompts, ctx.Reg, ctx.RandStr
    local Entities, ItemNames, LockPromptNames = ctx.Entities, ctx.ItemNames, ctx.LockPromptNames
    local CurrentRooms, RemotesFolder, LocalPlayer, Workspace, RunService = ctx.CurrentRooms, ctx.RemotesFolder, ctx.LocalPlayer, ctx.Workspace, ctx.RunService
    local GetFloor, GetRootPart = ctx.GetFloor, ctx.GetRootPart

    function Functions.StartSeekTrigger(Object)
        if not Object or Object:GetAttribute("_SeekTriggerRunning") then return end
        if typeof(firetouchinterest) ~= "function" then return end
        if not (GetFloor() == "Fools" or GetFloor() == "OldHotel") then return end
        Object:SetAttribute("_SeekTriggerRunning", true)
        task.spawn(function()
            while State.RemoveSeekTrigger and Object:IsDescendantOf(game) do
                for _, Part in Object:GetChildren() do
                    if Part:IsA("BasePart") and GetRootPart() then
                        firetouchinterest(GetRootPart(), Part, 0)
                        task.wait()
                        firetouchinterest(GetRootPart(), Part, 1)
                    end
                end
                task.wait()
            end
            pcall(function() Object:SetAttribute("_SeekTriggerRunning", nil) end)
        end)
    end

    function Functions.LockParts(Root, Resolve, SelfOnly, OnPart)
        local Conns = {}
        local function Lock(Part)
            if not Part:IsA("BasePart") then return end
            local _, Props = Resolve(Part)
            if OnPart then OnPart(Part) end
            local function Enforce()
                local On = Resolve(Part)
                if not On then return end
                for Prop, Value in Props do
                    if Part[Prop] ~= Value then Part[Prop] = Value end
                end
            end
            Enforce()
            for Prop in Props do
                table.insert(Conns, Part:GetPropertyChangedSignal(Prop):Connect(Enforce))
            end
        end
        if SelfOnly then
            Lock(Root)
        else
            for _, D in Root:GetDescendants() do Lock(D) end
            table.insert(Conns, Root.DescendantAdded:Connect(Lock))
        end

        local Handle = {}
        function Handle.Disconnect()
            for _, C in Conns do C:Disconnect() end
            table.clear(Conns)
            ObjConns[Handle] = nil
        end
        ObjConns[Handle] = true
        Root.Destroying:Once(Handle.Disconnect)
    end

    function Functions.HandleObject(Object)

        local RoomRoot, Cur = nil, Object
        while Cur do
            local P = Cur.Parent
            if P == CurrentRooms then RoomRoot = Cur; break end
            Cur = P
        end
        if RoomRoot and RoomRoot ~= Object then Object:SetAttribute("ParentRoom", tonumber(RoomRoot.Name)) end
        local Name = Object.Name

        if Name == "Door" and Object.Parent and tonumber(Object.Parent.Name) then
            local DoorParts = {}
            for _, C in Object:GetChildren() do
                if C.Name == "Door" and C:IsA("BasePart") then table.insert(DoorParts, C) end
            end
            if #DoorParts == 0 then
                local T0 = os.clock()
                repeat
                    task.wait(0.05)
                    for _, C in Object:GetChildren() do
                        if C.Name == "Door" and C:IsA("BasePart") then table.insert(DoorParts, C) end
                    end
                until #DoorParts >= 1 or os.clock() - T0 > 5 or not Object:IsDescendantOf(Workspace)
            end
            if #DoorParts >= 1 and Object:IsDescendantOf(Workspace) then

                local Model = Instance.new("Model", Object)
                Model.Name = "ESPModel"; Instance.new("Humanoid", Model).Name = "ESPHumanoid"
                Model:SetAttribute("ParentRoom", tonumber(Object.Parent.Name))
                for _, D in DoorParts do
                    local HP = Instance.new("Part", Model)
                    HP.Transparency = 0.999; HP.Size = D.Size; HP.CanCollide = false; HP.CFrame = D.CFrame
                    HP:SetAttribute("ParentRoom", tonumber(Object.Parent.Name))
                    local W = Instance.new("WeldConstraint", HP); W.Part0 = HP; W.Part1 = D
                end
                Reg("Doors", Model)
                if State.DoorESP then
                    Functions.AddESP({ Object = Model, Text = "Cửa " .. Functions.GetDoorNumber(Object), Color = State.DoorColor, Priority = 100 }, true)
                end
            end
            Functions.SetupDoorReach(Object)

        elseif Name == "Wardrobe" or Name == "Locker_Large" or Name == "Bed"
            or Name == "RetroWardrobe" or Name == "Backdoor_Wardrobe" or Name == "Rooms_Locker" then
            local Label = "Tủ"
            if Name == "Locker_Large" or Name == "Rooms_Locker" then Label = "Tủ lớn"
            elseif Name == "Bed" then Label = "Giường" end
            table.insert(Objects.HidingSpots, Object)
            if State.HidingESP then Functions.AddESP({ Object = Object, Text = Label, Color = State.HidingColor }, true) end

        elseif Name == "ChestBox" or Name == "ChestBoxLocked" or Name == "Toolbox"
            or Name == "Toolbox_Locked" or Name == "Locker_Small_Locked" then
            Reg("Chests", Object)
            if State.ChestESP then Functions.AddESP({ Object = Object, Text = "Rương", Color = State.ChestColor }, true) end

        elseif Functions.IsChestVine(Name) then
            Reg("Chests", Object)
            if State.ChestESP then
                Functions.AddESP({ Object = Object, Text = "Rương rêu", Color = State.ChestColor }, Object:GetAttribute("ParentRoom") ~= nil)
            end

        elseif Name == "FuseObtain" then

            if not Object:FindFirstChild("ModulePrompt") then Object:WaitForChild("ModulePrompt", 5) end
            if not Object.Parent then return end
            Reg("Items", Object)
            Object:SetAttribute("ESP_Label", "Cầu chì")
            if State.ItemESP then
                Functions.AddESP({ Object = Object, Text = "Cầu chì", Color = State.ItemColor }, Object:GetAttribute("ParentRoom") ~= nil)
            end

        elseif ItemNames[Name] and (Object:FindFirstChild("ModulePrompt") or Name == "FuseHolder") then
            Reg("Items", Object)
            if State.ItemESP then
                local Label = ItemNames[Name]
                local Col = State.ItemColor
                Functions.AddESP({ Object = Object, Text = Label, Color = Col }, Object:GetAttribute("ParentRoom") ~= nil)
            end

        elseif Name == "Key" then
            Reg("Items", Object)
            Object:SetAttribute("ESP_Label", "Chìa khoá")
            if State.ItemESP then
                Functions.AddESP({ Object = Object, Text = "Chìa khoá", Color = Color3.fromRGB(255, 215, 0) }, true)
            end
        elseif Name == "LiveHintBook" then
            Reg("Items", Object)
            Object:SetAttribute("ESP_Label", "Sách")
            if State.ItemESP or State.HintBookESP then
                Functions.AddESP({ Object = Object, Text = "Sách", Color = State.ItemColor }, true)
            end
        elseif Name == "LotusPetalPickup" then
            Reg("Items", Object)
            Object:SetAttribute("ESP_Label", "Hoa sen")
            if State.ItemESP then
                Functions.AddESP({ Object = Object, Text = "Hoa sen", Color = State.LotusColor }, Object:GetAttribute("ParentRoom") ~= nil)
            end
        elseif Name == "LeverForGate" then
            Reg("Items", Object)
            Object:SetAttribute("ESP_Label", "Cần gạt")
            if State.ItemESP or State.LeverESP then
                Functions.AddESP({ Object = Object, Text = "Cần gạt", Color = State.ItemColor }, true)
            end

        elseif Name == "LiveBreakerPolePickup" or Name == "MinesAnchor" then

            if not Object.PrimaryPart then
                for _, P in ipairs(Object:GetDescendants()) do
                    if P:IsA("BasePart") then
                        Object.PrimaryPart = P
                        break
                    end
                end
            end
            Reg("Items", Object)
            local MLabel = ItemNames[Name] or "Máy"
            Object:SetAttribute("ESP_Label", MLabel)
            if State.ItemESP then
                Functions.AddESP({
                    Object = Object,
                    Text   = MLabel,
                    Color  = State.ItemColor
                }, false)
            end

        elseif Name == "GoldPile" and Object:IsA("Model") then
            Reg("Gold", Object)
            if State.GoldESP then Functions.AddESP({ Object = Object, Text = "Vàng", Color = State.GoldColor }, true) end

        elseif Name == "WaterPump" and Object:IsA("Model") then
            table.insert(Objects.Objectives, Object)
            local Wheel = Object:WaitForChild("Wheel", 10)
            local Snd = Wheel and Wheel:FindFirstChild("Sound")
            if Snd then
                Snd.Played:Once(function() Object:SetAttribute("Abysall_Completed", true) end)
            end

        elseif Name == "Ladder" then
            table.insert(Objects.Ladders, Object)
            if State.DoorESP then Functions.AddESP({ Object = Object, Text = "Thang", Color = State.LadderColor }, true) end

        elseif Name == "Lava" then
            table.insert(Objects.Obstructions, Object)
            if State.BypassKillbricks then Object.CanTouch = false end

        elseif Name == "ScaryWall" then
            Functions.LockParts(Object, function(Part)
                return State.BypassSeekingWall, { CanTouch = false, CanCollide = false }
            end)
            table.insert(Objects.Obstructions, Object)

        elseif Name == "SideroomSpace" then
            if State.BypassVacuum then
                local Col = Object:WaitForChild("Collision", 10)
                if Col then Col.CanCollide = true; Col.CanTouch = false end
            end
            table.insert(Objects.Traps, Object)

        elseif Name == "BananaPeel" then
            if State.BypassBanana then Object.CanTouch = false end
            table.insert(Objects.Traps, Object)

        elseif Name == "JeffTheKiller" then
            if State.BypassJeff then
                for _, Part in Object:GetDescendants() do
                    if Part:IsA("BasePart") then Part.CanCollide = false; Part.CanTouch = false end
                end
                local Hum = Object:WaitForChild("Humanoid", 10)
                if Hum then Hum.Health = 0 end
            end
            table.insert(Objects.Traps, Object)

        elseif Name == "Seek_Arm" or Name == "ChandelierObstruction" then
            Functions.LockParts(Object, function()
                return State.BypassSeekObstructions, { CanTouch = false }
            end, false, function(Part) table.insert(Objects.SeekObstructions, Part) end)
        elseif Name == "SeekFloodline" then
            Functions.LockParts(Object, function()
                return State.BypassSeekObstructions, { CanCollide = true }
            end, true)
            table.insert(Objects.SeekObstructions, Object)

        elseif Name == "TriggerEventCollision" then
            table.insert(Objects.EventTriggers, Object)
            if State.RemoveSeekTrigger then Functions.StartSeekTrigger(Object) end

    elseif Entities[Name] then
        table.insert(Objects.Entities, Object)
        if State.EntityESP then
            Functions.AddESP({ Object = Object, Text = Functions.GetEntityText(Object), Color = State.EntityColor, AlwaysTracer = (Object.Name ~= "Snare"), NoTracer = (Object.Name == "Snare") })
        end

        if Name == "GiggleCeiling" then
            local function KillHitbox(Part)
                if Part.Name == "Hitbox" and Part:IsA("BasePart") then
                    Part.CanTouch = false
                end
            end
            if State.BypassGiggle then
                for _, D in Object:GetDescendants() do KillHitbox(D) end
                local HC = Object.DescendantAdded:Connect(function(D)
                    if State.BypassGiggle then KillHitbox(D) end
                end)
                ObjConns[HC] = true
                Object.Destroying:Once(function() HC:Disconnect() end)
            end
        end

        if Name == "Snare" then
            if State.BypassSnare then
                for _, P in Object:GetDescendants() do
                    if P:IsA("BasePart") then P.CanTouch = false end
                end
            end
            local SC = Object.DescendantAdded:Connect(function(P)
                if P:IsA("BasePart") and State.BypassSnare then P.CanTouch = false end
            end)
            ObjConns[SC] = true
            Object.Destroying:Once(function() SC:Disconnect() end)

            task.spawn(function()
                local SnareFolder = Object:FindFirstChild("Snare") or Object:WaitForChild("Snare", 5)
                if SnareFolder then
                    local Roots = SnareFolder:FindFirstChild("Roots")
                    if Roots and Roots:IsA("BasePart") then Roots.Transparency = 1 end
                    local Base = SnareFolder:FindFirstChild("SnareBase")
                    if Base and Base:IsA("BasePart") then Base.Transparency = 1 end
                end
                local Void = Object:FindFirstChild("Void")
                if Void and Void:IsA("BasePart") then
                    Void.Transparency = 0
                    Void.Color = Color3.fromRGB(76, 67, 55)
                end
            end)
        end

    elseif Name == "GloomPile" then
        table.insert(Objects.Traps, Object)
        local function Apply(P)
            if State.BypassGloombatEggs and P:IsA("BasePart") then P.CanTouch = false end
        end
        for _, P in Object:GetDescendants() do Apply(P) end
        local GC = Object.DescendantAdded:Connect(Apply)
        ObjConns[GC] = true
        Object.Destroying:Once(function() GC:Disconnect() end)

    elseif Name == "DoorFake" or Name == "FakeDoor" then

        if Object.Parent and Object:FindFirstChild("Hidden") then
            table.insert(Objects.Traps, Object)
            if State.EntityESP then
                Functions.AddESP({ Object = Object, Text = "Dupe", Color = State.EntityColor, AlwaysTracer = true }, Object:GetAttribute("ParentRoom") ~= nil)
            end
            if State.BypassDupe then
                Object.Hidden.CanTouch = false
                local Lock = Object:FindFirstChild("Lock")
                local UP = Lock and Lock:FindFirstChild("UnlockPrompt")
                if UP then UP.Enabled = false end
            end
        end

    elseif Name == "ElevatorBreaker" then
        if State.AutoBreakerBox and not Globals.BreakerBoxNotified then
            Globals.BreakerBoxNotified = true
        end
        task.spawn(function()
            local SurfaceGui = Object:WaitForChild("SurfaceGui", 10)
            if not SurfaceGui then return end
            local Frame = SurfaceGui:WaitForChild("Frame", 5)
            if not Frame then return end
            local Code = Frame:WaitForChild("Code", 5)
            if not Code then return end

            if Connections.BreakerConnection then
                Connections.BreakerConnection:Disconnect()
            end

            Connections.BreakerConnection = Code:GetPropertyChangedSignal("Text"):Connect(function()
                Globals.BreakerBoxInteracted = true
                if State.AutoBreakerBox then
                    if not Globals.BreakerBoxStartNotified
                       and (GetFloor() == "Fools" or GetFloor() == "OldHotel") then
                        Globals.BreakerBoxStartNotified = true
                    end
                    pcall(function() RemotesFolder.EBF:FireServer() end)
                end
            end)
        end)
        Object.Destroying:Once(function()
            if Connections.BreakerConnection then
                Connections.BreakerConnection:Disconnect()
                Connections.BreakerConnection = nil
            end
        end)

    elseif Name == "ElevatorCar" then
        local ElevConn = Object.DescendantAdded:Connect(function(Desc)
            if State.AutoBreakerBox
               and Desc.Name == "TouchInterest"
               and not Globals.BreakerBoxFinishedNotified then
                Globals.BreakerBoxFinishedNotified = true
            end
        end)
        Object.Destroying:Once(function() ElevConn:Disconnect() end)

    elseif Name == "Padlock" then
            Globals.Padlock = Object
            if Connections.PadlockConnection then
                Connections.PadlockConnection:Disconnect()
                Connections.PadlockConnection = nil
            end
            local LastPadlockFire = 0
            local PadlockFired = false
            local PadlockDist = math.huge
            Connections.PadlockConnection = RunService.Heartbeat:Connect(function()
                if not Object or not Object.Parent or not Object.PrimaryPart then return end
                if not RemotesFolder or not RemotesFolder:FindFirstChild("PL") then return end
                if tick() - LastPadlockFire < 0.25 then return end
                LastPadlockFire = tick()
                local Dist = LocalPlayer:DistanceFromCharacter(Object.PrimaryPart.Position)
                PadlockDist = Dist
                if State.AutoUnlockPadlock then
                    local Code = Functions.GetLibraryCode()
                    if Code and tonumber(Code) and Dist < State.AutoUnlockDistance then
                        PadlockFired = true
                        pcall(function() RemotesFolder.PL:FireServer(Code) end)
                    end
                end
            end)

            Object.Destroying:Once(function()
                if Globals.Padlock == Object then Globals.Padlock = nil end
                if Connections.PadlockConnection then
                    Connections.PadlockConnection:Disconnect()
                    Connections.PadlockConnection = nil
                end
            end)

        elseif Name == "PathLights" then
            local ObjectsToHighlight = {}; local PreviousNode = nil
            local function CreateSeekNode(Light)
                if Light.Name ~= "SeekGuidingLight" or Light:GetAttribute("Highlighted") then return end
                Light:SetAttribute("Highlighted", true)
                local NewNode = Instance.new("Part")
                NewNode.Size = Vector3.one; NewNode.Transparency = 1; NewNode.Parent = Globals.SeekNodesFolder
                NewNode.Anchored = true; NewNode.CFrame = Light.CFrame; NewNode.CanCollide = false; NewNode.Name = "SeekLightNode"
                local PrevNode2 = PreviousNode or NewNode; PreviousNode = NewNode
                local Beam = Instance.new("Beam")
                Beam.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, State.ShowSeekPathColor), ColorSequenceKeypoint.new(1, State.ShowSeekPathColor) })
                Beam.FaceCamera = true; Beam.Width0 = 0.2; Beam.Width1 = 0.2; Beam.Brightness = 10
                Beam.LightInfluence = 0; Beam.LightEmission = 0; Beam.Enabled = true
                local Vis = State.ShowSeekPath and 0 or 1
                Beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, Vis), NumberSequenceKeypoint.new(1, Vis) })
                Beam.Parent = Globals.SeekNodesFolder
                local A0 = Instance.new("Attachment", NewNode); local A1 = Instance.new("Attachment", PrevNode2)
                Beam.Attachment0 = A0; Beam.Attachment1 = A1
                table.insert(Objects.SeekHighlights, Beam)
            end
            for _, Child in Object:GetChildren() do table.insert(ObjectsToHighlight, Child) end
            local PLConn = Object.ChildAdded:Connect(function(Child) table.insert(ObjectsToHighlight, Child) end)
            task.spawn(function()
                while Object and Object.Parent do
                    local Light = table.remove(ObjectsToHighlight, 1)
                    if Light then pcall(CreateSeekNode, Light); task.wait() else task.wait(0.2) end
                end
            end)
            ObjConns[PLConn] = true; table.insert(Objects.PathLights, Object)
            Object.Destroying:Once(function() PLConn:Disconnect() end)
        elseif Name == "SeekMovingNewClone" then
            local Conn = Object.Destroying:Connect(function()
                for _, Folder in pairs(Objects.PathLights) do if Folder and Folder.Parent then Folder:ClearAllChildren() end end
                if Globals.SeekNodesFolder then Globals.SeekNodesFolder:ClearAllChildren() end
                table.clear(Objects.SeekHighlights)
            end)
            ObjConns[Conn] = true

        elseif Name == "RunnerNodes" then
            local function IsBehind(P1, P2)
                local A = (P1.CFrame + P1.CFrame.LookVector).Position
                local B = (P1.CFrame + P1.CFrame.LookVector * -1).Position
                return (A - P2.Position).Magnitude > (B - P2.Position).Magnitude
            end
            local function GetDirection(P1, P2)
                local RD = P1.CFrame.RightVector:Dot(P1.Position - P2.Position)
                if RD > 0.5 then return IsBehind(P1, P2) and "Right" or "Left" end
                if RD < -0.5 then return IsBehind(P1, P2) and "Left" or "Right" end
                return "Straight"
            end
            local function GetClosestNode(Node)
                local Best, BestDist = nil, math.huge
                local ID2 = tonumber(Node.Name:match("MinecartNode(%d+)"))
                for _, Other in Object:GetChildren() do
                    local OID = tonumber(Other.Name:match("MinecartNode(%d+)"))
                    if Other ~= Node and OID and ID2 and OID > ID2 then
                        local D = (Node.Position - Other.Position).Magnitude
                        if D < BestDist and Other:GetAttribute("DistanceBlacklist") ~= true then BestDist = D; Best = Other end
                    end
                end
                return Best
            end
            local Registered = {}
            local function Register()
                for _, Node in Object:GetChildren() do
                    if not Registered[Node] and Node:GetAttribute("ForceConnect") then
                        local NextNode = GetClosestNode(Node)
                        if NextNode then
                            Registered[Node] = true
                            Node:SetAttribute("Turn", GetDirection(Node, NextNode))
                            table.insert(Objects.SeekNodes, Node)
                        end
                    end
                end
            end
            task.spawn(function()

                for _, Node in Object:GetChildren() do
                    local NID = tonumber(Node.Name:match("MinecartNode(%d+)"))
                    if Node:GetAttribute("DeathType") then Node:SetAttribute("DistanceBlacklist", true) end
                    for I = 1, 20 do
                        local NextNode = NID and Object:FindFirstChild("MinecartNode" .. (NID + I))
                        if NextNode and NextNode:GetAttribute("DeathType") ~= nil then Node:SetAttribute("DistanceBlacklist", true) end
                    end
                    local PrevNode3 = NID and Object:FindFirstChild("MinecartNode" .. (NID - 1))
                    if PrevNode3 and PrevNode3:GetAttribute("ForceConnect") then Node:SetAttribute("DistanceBlacklist", nil) end
                    task.wait()
                end

                Register()
                while Object and Object.Parent do
                    task.wait(1)
                    Register()
                end
            end)

        elseif Name == "DuckBoard" then
            table.insert(Objects.SeekDuckBoards, Object)

        elseif Name == "Bridge" then
            task.spawn(function()
                for _, Child in Object:GetChildren() do
                    if Child.Name == "PlayerBarrier" and Child.Size.Y == 2.75
                        and (Child.Rotation.X == 0 or Child.Rotation.X == 180) then
                        local NB = Child:Clone()
                        NB.CFrame = NB.CFrame * CFrame.new(0, 0, -5)
                        NB.Name = _RandStr()
                        NB.Size = Vector3.new(NB.Size.X, NB.Size.Y, 11)
                        NB.Parent = Object
                        NB.CanCollide = State.BypassSeekObstructions
                        NB.Color = Color3.fromRGB(0, 255, 255)
                        NB.Transparency = State.BypassSeekObstructions and 0 or 1
                        NB.Material = Enum.Material.ForceField
                        table.insert(Objects.SeekBridges, NB)
                    end
                    task.wait()
                end
            end)

        elseif Object:IsA("ProximityPrompt") and not Object:GetAttribute("FakePrompt") then
            if Object:HasTag("DisableWhenEnabledOnClient") then
                pcall(function() Object:RemoveTag("DisableWhenEnabledOnClient") end)
            end

            if Object:GetAttribute("HoldDuration_Old") == nil then
                Object:SetAttribute("HoldDuration_Old", Object.HoldDuration)
            end
            local ItemName = Functions.GetPromptItemName(Object)
            if ItemName then Functions.RegisterInstantItem(ItemName) end
            if State.InstantPrompts or (ItemName and State.InstantItems[ItemName]) then
                Object.HoldDuration = 0
            end
            if Object:GetAttribute("MaxActivationDistance_Old") == nil then
                Object:SetAttribute("MaxActivationDistance_Old", Object.MaxActivationDistance)
            end
            Object.MaxActivationDistance = Object:GetAttribute("MaxActivationDistance_Old") * State.PromptReach

            if typeof(fireproximityprompt) == "function" and GetFloor() ~= "OldHotel" and GetFloor() ~= "Fools" then
                local IsLockPrompt = LockPromptNames[Object.Name]
                    or (Object.Parent and Object.Parent:GetAttribute("Locked") == true)
                    or (Object.Parent and Object.Parent.Parent and Object.Parent.Parent.Name == "Locker_Small_Locked" and Object.Name == "ActivateEventPrompt")

                if IsLockPrompt then
                    local FakePrompt = Object:Clone()
                    FakePrompt:SetAttribute("FakePrompt", true)
                    task.wait()
                    FakePrompt.Parent = Object.Parent

                    FakePrompt:SetAttribute("HoldDuration_Old", Object:GetAttribute("HoldDuration_Old"))

                    FakePrompt.HoldDuration = Object.HoldDuration
                    FakePrompt.RequiresLineOfSight = Object.RequiresLineOfSight
                    FakePrompt.MaxActivationDistance = Object.MaxActivationDistance
                    FakePrompt:SetAttribute("MaxActivationDistance_Old", Object:GetAttribute("MaxActivationDistance_Old"))

                    if State.InstantPrompts then FakePrompt.HoldDuration = 0 end

                    FakePrompts[FakePrompt] = Object
                    pcall(function() Object.Parent = Globals.PromptContainer end)

                    local FPEnabledConn = Object:GetPropertyChangedSignal("Enabled"):Connect(function()
                        FakePrompt.Enabled = Object.Enabled
                    end)
                    Object:GetPropertyChangedSignal("ActionText"):Once(function()
                        Object.Parent = FakePrompt.Parent
                        FakePrompt:Destroy()
                        FPEnabledConn:Disconnect()
                    end)
                    Object.Destroying:Once(function()
                        FakePrompt:Destroy()
                        FPEnabledConn:Disconnect()
                    end)
                    ObjConns[FPEnabledConn] = true
                    table.insert(Objects.Prompts, FakePrompt)

                    FakePrompt.Enabled = false
                    task.wait()
                    FakePrompt.Enabled = Object.Enabled
                end
            end
            table.insert(Objects.Prompts, Object)
    	end
    end

    return Module
end

function Module.Cleanup()
    Initialized = false
end

return Module
