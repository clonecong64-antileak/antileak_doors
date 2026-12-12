

local ESP = {}

local CloneRef = cloneref or function(O) return O end
local Players        = CloneRef(game:GetService("Players"))
local Workspace      = CloneRef(workspace)
local RunService     = CloneRef(game:GetService("RunService"))
local TweenService   = CloneRef(game:GetService("TweenService"))
local UserInputService = CloneRef(game:GetService("UserInputService"))
local LocalPlayer    = Players.LocalPlayer

-- ============================================================
-- STATE
-- ============================================================
ESP.Font                 = Enum.Font.RobotoCondensed
ESP.Rainbow              = false
ESP.Tracers              = true
ESP.Unloaded             = false
ESP.ShowDistance         = true
ESP.MatchColors          = true
ESP.Arrows               = false
ESP.TextTransparency     = 0
ESP.TracerOrigin         = "Top"
ESP.FillTransparency     = 0.75
ESP.OutlineTransparency  = 0
ESP.TextOutlineTransparency = 0
ESP.FadeTime             = 0
ESP.RenderLimit          = 240
ESP.TracerSize           = 0.5
ESP.ArrowRadius          = 200
ESP.TextSize             = 10
ESP.DistanceSizeRatio    = 1
ESP.OutlineColor         = Color3.fromRGB(255, 255, 255)
ESP.RainbowColor         = Color3.fromRGB(255, 255, 255)
ESP.ElementsEnabled      = {}
ESP.TransparencyEnabled  = {}
ESP.Highlights           = {}
ESP.Labels               = {}
ESP.Frames               = {}
ESP.Lines                = {}
ESP.ArrowsTable          = {}
ESP.ColorTable           = {}
ESP.TextTable            = {}
ESP.ConnectionsTable     = {}
ESP.Objects              = {}
ESP.TotalObjects         = {}
ESP.Meta                 = {}
ESP.MaxDistance          = {}
ESP.GlobalMaxDistance    = 0
ESP.NameFilter           = {}
ESP.HitboxData           = {}
ESP.HitboxRev            = 0
ESP.Hitbox               = {
    Enabled      = false,
    Style        = "Both",
    Color        = nil,
    Rainbow      = false,
    Transparency = 0.7,
    Thickness    = 0.15,
    Expand       = 0,
    Source       = "Model",
    AlwaysOnTop  = true,
}

local RainbowConnection, EntityAlertConnection   -- khai báo trước để ESP:Unload() thấy được
local RainbowState = { HueSetup = 0, Hue = 0, Step = 0, Color = Color3.new() }

-- ============================================================
-- UI
-- ============================================================
local function GetHiddenUI()
    if gethui then return gethui() end
    local Folder = Instance.new("Folder", CloneRef(game:GetService("CoreGui")))
    Folder.Name = ("%032x"):format(math.random(0, 2^31))
    return Folder
end
local HiddenUI = GetHiddenUI()

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.Name = "ESP_" .. tostring(math.random(1, 999999))
ScreenGui.Parent = HiddenUI

local HighlightsFolder = Instance.new("Folder", ScreenGui)
local BillboardsFolder = Instance.new("Folder", ScreenGui)
local HitboxFolder = Instance.new("Folder", ScreenGui)

local TracersFrame = Instance.new("Frame", ScreenGui)
TracersFrame.Size = UDim2.fromScale(1, 1)
TracersFrame.BackgroundTransparency = 1
TracersFrame.Visible = false

local ArrowsFrame = Instance.new("Frame", ScreenGui)
ArrowsFrame.Size = UDim2.fromScale(1, 1)
ArrowsFrame.BackgroundTransparency = 1
ArrowsFrame.Visible = false

local EntityAlertLabel = Instance.new("TextLabel")
EntityAlertLabel.Name = "EntityAlertLabel"
EntityAlertLabel.Size = UDim2.fromScale(1, 0.08)
EntityAlertLabel.Position = UDim2.fromScale(0, 0.12)
EntityAlertLabel.BackgroundTransparency = 1
EntityAlertLabel.Text = ""
EntityAlertLabel.TextColor3 = Color3.fromRGB(255, 50, 50)
EntityAlertLabel.TextStrokeTransparency = 0
EntityAlertLabel.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
EntityAlertLabel.TextTransparency = 1
EntityAlertLabel.Font = Enum.Font.RobotoCondensed
EntityAlertLabel.TextSize = 32
EntityAlertLabel.RichText = true
EntityAlertLabel.ZIndex = 999
EntityAlertLabel.Parent = ScreenGui

local ArrowTemplate = Instance.new("ImageLabel")
ArrowTemplate.Image = "rbxassetid://16368985219"
ArrowTemplate.Size = UDim2.fromOffset(50, 50)
ArrowTemplate.AnchorPoint = Vector2.new(0.5, 0.5)
ArrowTemplate.BackgroundTransparency = 1
ArrowTemplate.ImageTransparency = 1

local function MakeTween(I, P) return TweenService:Create(I, TweenInfo.new(ESP.FadeTime, Enum.EasingStyle.Quad), P) end
local function PlayTween(I, P) MakeTween(I, P):Play() end

-- ============================================================
-- INTERNAL HELPERS
-- ============================================================
local function DestroyHitbox(Object)
    local Data = ESP.HitboxData[Object]
    if not Data then return end
    ESP.HitboxData[Object] = nil
    if Data.Solid then Data.Solid:Destroy() end
    for _, E in ipairs(Data.Edges) do E:Destroy() end
end

local function DestroyObjectData(Object)
    DestroyHitbox(Object)
    if ESP.Highlights[Object] then ESP.Highlights[Object]:Destroy(); ESP.Highlights[Object] = nil end
    if ESP.Frames[Object] then ESP.Frames[Object]:Destroy(); ESP.Frames[Object] = nil end
    if ESP.Lines[Object] then if ESP.Lines[Object][1] then ESP.Lines[Object][1]:Destroy() end ESP.Lines[Object] = nil end
    if ESP.ArrowsTable[Object] then ESP.ArrowsTable[Object]:Destroy(); ESP.ArrowsTable[Object] = nil end
    if ESP.ConnectionsTable[Object] then for _, C in ipairs(ESP.ConnectionsTable[Object]) do C:Disconnect() end ESP.ConnectionsTable[Object] = nil end
    ESP.Labels[Object] = nil
    ESP.ColorTable[Object] = nil
    ESP.TextTable[Object] = nil
    ESP.ElementsEnabled[Object] = nil
    ESP.TransparencyEnabled[Object] = nil
    ESP.Objects[Object] = nil
    ESP.Meta[Object] = nil
    for I = #ESP.TotalObjects, 1, -1 do
        if ESP.TotalObjects[I] == Object then table.remove(ESP.TotalObjects, I); break end
    end
end

-- ============================================================
-- PUBLIC API
-- ============================================================

function ESP:AddESP(Params)
    local Object = Params.Object
    if ESP.Unloaded or not Object then return end
    if ESP.ElementsEnabled[Object] then return end
    if ESP.ElementsEnabled[Object] == false then DestroyObjectData(Object) end
    if not Object:IsA("BasePart") and not Object:IsA("Model") then return end

    ESP.ElementsEnabled[Object] = true
    ESP.TransparencyEnabled[Object] = false
    ESP.ConnectionsTable[Object] = ESP.ConnectionsTable[Object] or {}

    local Highlight = Instance.new("Highlight")
    Highlight.FillTransparency = 1
    Highlight.OutlineTransparency = 1
    Highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    Highlight.Enabled = false
    Highlight.Adornee = Object
    Highlight.Parent = HighlightsFolder
    ESP.Highlights[Object] = Highlight

    local TextFrame = Instance.new("Frame")
    TextFrame.Visible = false
    TextFrame.Size = UDim2.fromScale(1, 1)
    TextFrame.BackgroundTransparency = 1
    TextFrame.AnchorPoint = Vector2.new(0.5, 0.5)
    TextFrame.Parent = BillboardsFolder

    local TextLabel = Instance.new("TextLabel")
    TextLabel.BackgroundTransparency = 1
    TextLabel.Text = Params.Text
    TextLabel.TextTransparency = 1
    TextLabel.TextStrokeTransparency = ESP.TextOutlineTransparency
    TextLabel.Size = UDim2.fromScale(1, 1)
    TextLabel.Font = ESP.Font
    TextLabel.TextSize = ESP.TextSize
    TextLabel.RichText = true
    TextLabel.TextColor3 = Params.Color
    TextLabel.Parent = TextFrame

    ESP.Frames[Object] = TextFrame
    ESP.Labels[Object] = TextLabel
    ESP.ColorTable[Object] = Params.Color
    ESP.TextTable[Object] = Params.Text
    ESP.Objects[Object] = Object
    ESP.Meta[Object] = {
        NoTracer = Params.NoTracer and true or false,
        AlwaysTracer = Params.AlwaysTracer and true or false,
        Priority = Params.Priority or 0,
        Category = Params.Category,
        NameKey = Params.NameKey,
        DisplayName = Params.DisplayName or Params.Text,
        Hitbox = Params.Hitbox and true or false,
        Hidden = false,
    }
    table.insert(ESP.TotalObjects, Object)

    PlayTween(Highlight, { FillTransparency = ESP.FillTransparency })
    PlayTween(Highlight, { OutlineTransparency = ESP.OutlineTransparency })
    local Fade = MakeTween(TextLabel, { TextTransparency = ESP.TextTransparency })
    Fade.Completed:Once(function() ESP.TransparencyEnabled[Object] = true end)
    Fade:Play()

    local LineFrame = Instance.new("Frame")
    LineFrame.Size = UDim2.fromOffset(0, 0)
    LineFrame.BackgroundTransparency = 1
    LineFrame.AnchorPoint = Vector2.new(0.5, 0.5)
    LineFrame.Visible = false
    LineFrame.Parent = TracersFrame

    local Stroke = Instance.new("UIStroke", LineFrame)
    Stroke.Thickness = ESP.TracerSize
    Stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    Stroke.Transparency = 1

    PlayTween(LineFrame, { BackgroundTransparency = 0 })
    PlayTween(Stroke, { Transparency = 0 })
    ESP.Lines[Object] = { LineFrame, Stroke }
end

local HighlightBudget = 30
local Candidates = {}

local function ByPriority(a, b)
    if a.Priority ~= b.Priority then return a.Priority > b.Priority end
    return a.Dist < b.Dist
end

local function GetMaxDistance(Meta)
    local Limit = Meta.Category and ESP.MaxDistance[Meta.Category]
    if not Limit or Limit <= 0 then Limit = ESP.GlobalMaxDistance end
    if Limit and Limit > 0 then return Limit end
    return nil
end

local function ResolveName(Object, Meta)
    local Filter = Meta.Category and ESP.NameFilter[Meta.Category]
    if Filter and Filter.Enabled then
        local Key = Meta.NameKey
        if Key ~= nil and Filter.Selected[Key] then
            return Meta.DisplayName or ESP.TextTable[Object] or "", true
        end
        return "", true
    end
    return ESP.TextTable[Object] or "", false
end

local function GetHitboxRoot(Object)
    if Object:IsA("BasePart") then return Object end
    if Object.PrimaryPart then return Object.PrimaryPart end
    return Object:FindFirstChildWhichIsA("BasePart", true)
end

local function NewAdornment(Root)
    local A = Instance.new("BoxHandleAdornment")
    A.Adornee = Root
    A.ZIndex = 1
    A.AlwaysOnTop = true
    A.Visible = false
    A.Parent = HitboxFolder
    return A
end

local function GetHitbox(Object)
    local Root = GetHitboxRoot(Object)
    if not Root then return nil end
    local Data = ESP.HitboxData[Object]
    if Data and Data.Root == Root then return Data end
    if Data then DestroyHitbox(Object) end
    Data = { Root = Root, Solid = NewAdornment(Root), Edges = {}, Rev = -1, Next = 0, On = false }
    ESP.HitboxData[Object] = Data
    return Data
end

local function HideHitbox(Data)
    if not Data or not Data.On then return end
    Data.On = false
    Data.Next = 0
    Data.Solid.Visible = false
    for _, E in ipairs(Data.Edges) do E.Visible = false end
end

local function ComputeBox(Object, Root, Source)
    if Object:IsA("BasePart") then return Object.CFrame, Object.Size end
    if Source == "Part" then return Root.CFrame, Root.Size end
    local Ok, CF, Size = pcall(Object.GetBoundingBox, Object)
    if Ok and CF and Size then return CF, Size end
    return Root.CFrame, Root.Size
end

local EdgeSigns = { -1, 1 }

local function LayoutEdges(Data, Offset, Size, T, Transparency, OnTop)
    local Hx, Hy, Hz = Size.X / 2, Size.Y / 2, Size.Z / 2
    local Index = 0
    local function Place(CF, S)
        Index = Index + 1
        local E = Data.Edges[Index]
        if not E then
            E = NewAdornment(Data.Root)
            Data.Edges[Index] = E
        end
        E.CFrame = CF
        E.Size = S
        E.Transparency = Transparency
        E.AlwaysOnTop = OnTop
        E.Visible = true
    end
    for _, A in ipairs(EdgeSigns) do
        for _, B in ipairs(EdgeSigns) do
            Place(Offset * CFrame.new(0, A * Hy, B * Hz), Vector3.new(Size.X, T, T))
            Place(Offset * CFrame.new(A * Hx, 0, B * Hz), Vector3.new(T, Size.Y, T))
            Place(Offset * CFrame.new(A * Hx, B * Hy, 0), Vector3.new(T, T, Size.Z))
        end
    end
end

local function UpdateHitbox(Object, Meta, ActiveColor)
    local H = ESP.Hitbox
    if not (H.Enabled and Meta.Hitbox) or Meta.Hidden then
        HideHitbox(ESP.HitboxData[Object])
        return
    end
    local Data = GetHitbox(Object)
    if not Data then return end
    if not Data.On then
        Data.On = true
        Data.Next = 0
    end
    local Now = os.clock()
    if Data.Rev ~= ESP.HitboxRev or Now >= Data.Next then
        Data.Rev = ESP.HitboxRev
        Data.Next = Now + 0.1
        local BoxCF, Size = ComputeBox(Object, Data.Root, H.Source)
        local Pad = (H.Expand or 0) * 2
        Size = Vector3.new(math.max(Size.X + Pad, 0.05), math.max(Size.Y + Pad, 0.05), math.max(Size.Z + Pad, 0.05))
        local Offset = Data.Root.CFrame:ToObjectSpace(BoxCF)
        local Style = H.Style
        local OnTop = H.AlwaysOnTop ~= false
        if Style ~= "Outline" then
            Data.Solid.CFrame = Offset
            Data.Solid.Size = Size
            Data.Solid.Transparency = H.Transparency
            Data.Solid.AlwaysOnTop = OnTop
            Data.Solid.Visible = true
        else
            Data.Solid.Visible = false
        end
        if Style ~= "Solid" then
            LayoutEdges(Data, Offset, Size, math.max(H.Thickness or 0.15, 0.01), 0, OnTop)
        else
            for _, E in ipairs(Data.Edges) do E.Visible = false end
        end
    end
    local Col = H.Rainbow and RainbowState.Color or H.Color or ActiveColor or Color3.new(1, 1, 1)
    Data.Solid.Color3 = Col
    for _, E in ipairs(Data.Edges) do E.Color3 = Col end
end

local function UpdateObject(Object, Camera, Allowed)
    local Meta = ESP.Meta[Object]
    local Frame = ESP.Frames[Object]
    local Label = ESP.Labels[Object]
    local HL = ESP.Highlights[Object]
    local Line = ESP.Lines[Object]
    if not Meta then return end
    local NoTracer, AlwaysTracer = Meta.NoTracer, Meta.AlwaysTracer
    local SP, OnScreen, ObjPos, Distance = Meta.SP, Meta.OnScreen, Meta.Pos, Meta.Dist
    local ActiveColor = ESP.Rainbow and RainbowState.Color or ESP.ColorTable[Object] or Color3.new(1, 1, 1)

    if Meta.Hidden then
        if Frame then Frame.Visible = false end
        if HL then HL.Enabled = false end
        if Line then Line[1].Visible = false end
        local HiddenArrow = ESP.ArrowsTable[Object]
        if HiddenArrow then HiddenArrow.Visible = false end
        UpdateHitbox(Object, Meta, ActiveColor)
        return
    end

    if Frame then
        Frame.Visible = OnScreen
        if OnScreen then Frame.Position = UDim2.fromOffset(SP.X, SP.Y) end
    end
    if Label then Label.TextColor3 = ActiveColor end

    local ShowHL = OnScreen and Allowed[Object] == true
    if HL then
        if HL.Adornee ~= Object then HL.Adornee = Object end
        HL.Enabled = ShowHL
        if ShowHL then
            HL.FillColor = ActiveColor
            HL.OutlineColor = ESP.MatchColors and ActiveColor or ESP.OutlineColor
            if ESP.TransparencyEnabled[Object] then
                HL.FillTransparency = ESP.FillTransparency
                HL.OutlineTransparency = ESP.OutlineTransparency
            end
        end
    end

    if OnScreen and Label then
        local Name, Filtered = ResolveName(Object, Meta)
        local Sep = (Filtered and Name == "") and "" or "\n"
        local DText = ESP.ShowDistance and (Sep .. "<font size='" .. math.round(ESP.TextSize * ESP.DistanceSizeRatio) .. "'>[" .. Distance .. "]</font>") or ""
        Label.Text = Name .. DText
        if ESP.TransparencyEnabled[Object] then
            Label.TextTransparency = ESP.TextTransparency
            Label.TextStrokeTransparency = ESP.TextOutlineTransparency
        end
    end

    if Line then
        local Draw = ESP.Tracers and not NoTracer and (OnScreen or AlwaysTracer)
        Line[1].Visible = Draw and true or false
        if Draw then
            local SS = Camera.ViewportSize
            local Origin
            if ESP.TracerOrigin == "Center" then
                Origin = Vector2.new(SS.X / 2, SS.Y / 2)
            elseif ESP.TracerOrigin == "Top" then
                Origin = Vector2.new(SS.X / 2, 0)
            elseif ESP.TracerOrigin == "Mouse" then
                local M = UserInputService:GetMouseLocation()
                Origin = Vector2.new(M.X, M.Y)
            else
                Origin = Vector2.new(SS.X / 2, SS.Y)
            end
            local Dest = Vector2.new(SP.X, SP.Y)
            if AlwaysTracer then
                local Center = Vector2.new(SS.X / 2, SS.Y / 2)
                local Dir = Dest - Center
                if SP.Z < 0 then Dir = -Dir end
                if Dir.Magnitude < 1 then Dir = Vector2.new(0, 1) end
                local SX = Dir.X ~= 0 and (Center.X - 24) / math.abs(Dir.X) or math.huge
                local SY = Dir.Y ~= 0 and (Center.Y - 24) / math.abs(Dir.Y) or math.huge
                local Scale = math.min(SX, SY)
                if SP.Z >= 0 then Scale = math.min(Scale, 1) end
                Dest = Center + Dir * Scale
            end
            local Mid = (Origin + Dest) / 2
            Line[1].Position = UDim2.fromOffset(Mid.X, Mid.Y)
            Line[1].Size = UDim2.fromOffset((Origin - Dest).Magnitude, 1)
            Line[1].Rotation = math.deg(math.atan2(Dest.Y - Origin.Y, Dest.X - Origin.X))
            Line[1].BackgroundColor3 = ActiveColor
            Line[1].BorderSizePixel = 0
            Line[2].Color = ActiveColor
            Line[2].Thickness = ESP.TracerSize
        end
    end

    if ESP.Arrows then
        local Arrow = ESP.ArrowsTable[Object]
        if not Arrow then
            Arrow = ArrowTemplate:Clone()
            Arrow.Parent = ArrowsFrame
            ESP.ArrowsTable[Object] = Arrow
            PlayTween(Arrow, { ImageTransparency = 0 })
        end
        if OnScreen and SP.Z > 0 then
            Arrow.Visible = false
        else
            local SS = Camera.ViewportSize
            local C = Vector2.new(SS.X / 2, SS.Y / 2)
            local ToObj = (ObjPos - Camera.CFrame.Position).Unit
            local Dir = Vector2.new(SP.X, SP.Y) - C
            if Camera.CFrame.LookVector:Dot(ToObj) < 0 then Dir = -Dir end
            if Dir.Magnitude < 1 then Dir = Vector2.new(0, 1) end
            local Ang = math.atan2(Dir.Y, Dir.X)
            local Rad = math.min(SS.X, SS.Y) / 2 - (400 - ESP.ArrowRadius)
            local AP = C + Dir.Unit * Rad
            Arrow.Position = UDim2.fromOffset(AP.X, AP.Y)
            Arrow.Rotation = math.deg(Ang) - 90
            Arrow.Visible = true
            Arrow.ImageColor3 = ESP.Rainbow and ESP.RainbowColor or ESP.ColorTable[Object] or Color3.new(1, 1, 1)
        end
    end

    UpdateHitbox(Object, Meta, ActiveColor)
end

local LastStep = 0
ESP.MainConnection = RunService.Heartbeat:Connect(function(Dt)
    if ESP.Unloaded then return end
    LastStep = LastStep + Dt
    if LastStep < 1 / ESP.RenderLimit then return end
    LastStep = 0
    local Camera = Workspace.CurrentCamera
    if not Camera then return end
    local CamPos = Camera.CFrame.Position
    table.clear(Candidates)
    local Snapshot = table.clone(ESP.TotalObjects)
    for _, Object in ipairs(Snapshot) do
        if ESP.ElementsEnabled[Object] then
            local Meta = ESP.Meta[Object]
            if not Object.Parent or not Object:IsDescendantOf(Workspace) then
                ESP:RemoveESP(Object)
            elseif Meta then
                local Ok, Pivot = pcall(Object.GetPivot, Object)
                if Ok then
                    local ObjPos = Pivot.Position
                    local SP, OnScreen = Camera:WorldToViewportPoint(ObjPos)
                    Meta.Pos = ObjPos
                    Meta.SP = SP
                    Meta.OnScreen = OnScreen
                    Meta.Dist = math.floor((CamPos - ObjPos).Magnitude)
                    local Limit = GetMaxDistance(Meta)
                    Meta.Hidden = Limit ~= nil and Meta.Dist > Limit
                    if OnScreen and not Meta.Hidden then
                        table.insert(Candidates, { Object = Object, Priority = Meta.Priority, Dist = Meta.Dist })
                    end
                else
                    Meta.OnScreen = false
                    Meta.Pos = Meta.Pos or CamPos
                    Meta.SP = Meta.SP or Vector3.zero
                    Meta.Dist = Meta.Dist or 0
                end
            end
        end
    end
    table.sort(Candidates, ByPriority)
    local Allowed = {}
    for I = 1, math.min(#Candidates, HighlightBudget) do
        Allowed[Candidates[I].Object] = true
    end
    for _, Object in ipairs(Snapshot) do
        if ESP.ElementsEnabled[Object] and ESP.Meta[Object] and ESP.Meta[Object].SP then
            UpdateObject(Object, Camera, Allowed)
        end
    end
end)

function ESP:RemoveESP(Object)
    if ESP.Unloaded or not ESP.ElementsEnabled[Object] then return end
    ESP.ElementsEnabled[Object] = false
    ESP.TransparencyEnabled[Object] = false
    HideHitbox(ESP.HitboxData[Object])
    if ESP.Labels[Object] then PlayTween(ESP.Labels[Object], { TextTransparency = 1 }) end
    if ESP.Lines[Object] then
        PlayTween(ESP.Lines[Object][1], { BackgroundTransparency = 1 })
        PlayTween(ESP.Lines[Object][2], { Transparency = 1 })
    end
    if ESP.Highlights[Object] then
        PlayTween(ESP.Highlights[Object], { FillTransparency = 1 })
        PlayTween(ESP.Highlights[Object], { OutlineTransparency = 1 })
    end
    if ESP.ArrowsTable[Object] then PlayTween(ESP.ArrowsTable[Object], { ImageTransparency = 1 }) end
    task.delay(ESP.FadeTime + 0.05, function()
        if ESP.ElementsEnabled[Object] == false then DestroyObjectData(Object) end
    end)
end

function ESP:UpdateObjectColor(Object, Color)
    ESP.ColorTable[Object] = Color
    if ESP.Labels[Object] and not ESP.Rainbow then ESP.Labels[Object].TextColor3 = Color end
end

function ESP:SetTextSize(V)
    ESP.TextSize = V
    for _, L in pairs(ESP.Labels) do L.TextSize = V end
end

function ESP:SetTracers(Enabled)
    ESP.Tracers = Enabled
    TracersFrame.Visible = Enabled
end

function ESP:SetMaxDistance(Category, Value)
    Value = tonumber(Value) or 0
    if Value < 0 then Value = 0 end
    if Category == nil or Category == "All" then
        ESP.GlobalMaxDistance = Value
    else
        ESP.MaxDistance[Category] = Value
    end
end

function ESP:SetNameFilter(Category, Enabled)
    local F = ESP.NameFilter[Category]
    if not F then
        F = { Enabled = false, Selected = {} }
        ESP.NameFilter[Category] = F
    end
    F.Enabled = Enabled and true or false
end

function ESP:SetNameSelection(Category, List)
    local F = ESP.NameFilter[Category]
    if not F then
        F = { Enabled = false, Selected = {} }
        ESP.NameFilter[Category] = F
    end
    local Set = {}
    for _, Name in ipairs(List or {}) do Set[Name] = true end
    F.Selected = Set
end

function ESP:SetHitbox(Key, Value)
    ESP.Hitbox[Key] = Value
    ESP.HitboxRev = ESP.HitboxRev + 1
end

function ESP:Unload()
    if ESP.Unloaded then return end
    ESP.Unloaded = true
    for _, C in pairs(ESP.ConnectionsTable) do
        for _, Conn in ipairs(C) do Conn:Disconnect() end
    end
    local objs = {}
    for O in pairs(ESP.Objects) do table.insert(objs, O) end
    for _, O in ipairs(objs) do DestroyObjectData(O) end
    if ESP.MainConnection then ESP.MainConnection:Disconnect() end
    if RainbowConnection then RainbowConnection:Disconnect() end
    if EntityAlertConnection then EntityAlertConnection:Disconnect() end
    ScreenGui.Enabled = false
end

-- ============================================================
-- RAINBOW
-- ============================================================
RainbowConnection = RunService.RenderStepped:Connect(function(Dt)
    RainbowState.Step = RainbowState.Step + Dt
    if RainbowState.Step >= 1 / 60 then
        RainbowState.Step = 0
        RainbowState.HueSetup = RainbowState.HueSetup + 1 / 400
        if RainbowState.HueSetup > 1 then RainbowState.HueSetup = 0 end
        RainbowState.Hue = RainbowState.HueSetup
        RainbowState.Color = Color3.fromHSV(RainbowState.Hue, 0.8, 1)
        ESP.RainbowColor = RainbowState.Color
    end
end)

-- ============================================================
-- ENTITY ALERT
-- ============================================================
local ActiveEntityAlerts = {}
local LastAlertUpdate    = 0
local LastAlertText      = ""
local AlertVisible       = false
local CurrentAlertTween  = nil

local AlertWhitelist = {
    ["RushMoving"]   = true,
    ["AmbushMoving"] = true,
    ["A60"]          = true,
    ["A120"]         = true,
}

local function CancelAlertTween()
    if CurrentAlertTween then
        pcall(function() CurrentAlertTween:Cancel() end)
        CurrentAlertTween = nil
    end
end

function ESP:AddEntityAlert(Entity, Alias)
    if not AlertWhitelist[Entity.Name] then return end
    ActiveEntityAlerts[Entity] = { Alias = Alias }
    Entity.Destroying:Once(function()
        ActiveEntityAlerts[Entity] = nil
    end)
end

function ESP:ClearEntityAlerts()
    ActiveEntityAlerts = {}
end

function ESP:RefreshEntityAlertLabel()
    for Entity in pairs(ActiveEntityAlerts) do
        if not Entity or not Entity.Parent or not Entity:IsDescendantOf(Workspace) then
            ActiveEntityAlerts[Entity] = nil
        end
    end
    local Entries = {}
    local Char = LocalPlayer.Character
    local RootPart = Char and Char:FindFirstChild("HumanoidRootPart")
    local Cam = Workspace.CurrentCamera
    local RefPos = (RootPart and RootPart.Position) or (Cam and Cam.CFrame.Position) or Vector3.zero
    for Entity, Data in pairs(ActiveEntityAlerts) do
        local Pos
        if Entity.PrimaryPart then
            Pos = Entity.PrimaryPart.Position
        else
            local Ok, P = pcall(function() return Entity:GetPivot().Position end)
            if Ok then Pos = P end
        end
        if Pos then
            local Dist = math.floor((RefPos - Pos).Magnitude)
            table.insert(Entries, { Alias = Data.Alias, Dist = Dist })
        end
    end
    table.sort(Entries, function(a, b) return a.Dist < b.Dist end)
    if #Entries == 0 then
        if AlertVisible then
            AlertVisible = false
            LastAlertText = ""
            CancelAlertTween()
            CurrentAlertTween = TweenService:Create(EntityAlertLabel,
                TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
                { TextTransparency = 1, TextStrokeTransparency = 1 })
            CurrentAlertTween.Completed:Once(function()
                if not AlertVisible then EntityAlertLabel.Text = "" end
            end)
            CurrentAlertTween:Play()
        end
        return
    end
    local AliasParts, DistParts = {}, {}
    for _, E in ipairs(Entries) do
        table.insert(AliasParts, string.lower(E.Alias))
        table.insert(DistParts, E.Dist .. "m")
    end
    local NewText = "⚠ " .. table.concat(AliasParts, "--") .. " ⚠\n" .. table.concat(DistParts, "--")
    if NewText ~= LastAlertText then
        LastAlertText = NewText
        EntityAlertLabel.Text = NewText
    end
    if not AlertVisible then
        AlertVisible = true
        CancelAlertTween()
        EntityAlertLabel.TextTransparency = 1
        EntityAlertLabel.TextStrokeTransparency = 1
        CurrentAlertTween = TweenService:Create(EntityAlertLabel,
            TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            { TextTransparency = 0, TextStrokeTransparency = 0 })
        CurrentAlertTween:Play()
    end
end

EntityAlertConnection = RunService.Heartbeat:Connect(function()
    local Now = tick()
    if Now - LastAlertUpdate < 0.1 then return end
    LastAlertUpdate = Now
    ESP:RefreshEntityAlertLabel()
end)

-- ============================================================
getgenv().ESPLibrary = ESP
return ESP
