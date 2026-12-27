local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local targetParent = nil

local ok, res = pcall(function()
	if gethui then
		return gethui()
	end
	return CoreGui
end)

if ok and res then
	targetParent = res
else
	targetParent = player:WaitForChild("PlayerGui")
end

local old = targetParent:FindFirstChild("CourierCatMaintenanceUI")
if old then
	old:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "CourierCatMaintenanceUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 999999
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = targetParent

local backdrop = Instance.new("Frame")
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(5, 6, 10)
backdrop.BackgroundTransparency = 1
backdrop.BorderSizePixel = 0
backdrop.Parent = screenGui

local card = Instance.new("Frame")
card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.fromScale(0.5, 0.5)
card.Size = UDim2.fromOffset(440, 240)
card.BackgroundColor3 = Color3.fromRGB(16, 18, 25)
card.BackgroundTransparency = 0.08
card.BorderSizePixel = 0
card.ClipsDescendants = true
card.Parent = backdrop

local uiScale = Instance.new("UIScale")
uiScale.Scale = 0.88
uiScale.Parent = card

local cardCorner = Instance.new("UICorner")
cardCorner.CornerRadius = UDim.new(0, 18)
cardCorner.Parent = card

local cardStroke = Instance.new("UIStroke")
cardStroke.Color = Color3.fromRGB(255, 190, 80)
cardStroke.Thickness = 1.2
cardStroke.Transparency = 0.65
cardStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
cardStroke.Parent = card

local bgGradient = Instance.new("UIGradient")
bgGradient.Rotation = 135
bgGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(26, 29, 41)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(13, 15, 22))
})
bgGradient.Parent = card

local topAccent = Instance.new("Frame")
topAccent.Size = UDim2.new(1, 0, 0, 3)
topAccent.Position = UDim2.new(0, 0, 0, 0)
topAccent.BorderSizePixel = 0
topAccent.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
topAccent.Parent = card

local accentGradient = Instance.new("UIGradient")
accentGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 145, 77)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 204, 92)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 120, 90))
})
accentGradient.Parent = topAccent

local badge = Instance.new("Frame")
badge.Position = UDim2.fromOffset(24, 24)
badge.Size = UDim2.fromOffset(108, 26)
badge.BackgroundColor3 = Color3.fromRGB(255, 190, 80)
badge.BackgroundTransparency = 0.86
badge.BorderSizePixel = 0
badge.Parent = card

local badgeCorner = Instance.new("UICorner")
badgeCorner.CornerRadius = UDim.new(1, 0)
badgeCorner.Parent = badge

local badgeStroke = Instance.new("UIStroke")
badgeStroke.Color = Color3.fromRGB(255, 190, 80)
badgeStroke.Thickness = 1
badgeStroke.Transparency = 0.55
badgeStroke.Parent = badge

local statusDot = Instance.new("Frame")
statusDot.AnchorPoint = Vector2.new(0, 0.5)
statusDot.Position = UDim2.new(0, 11, 0.5, 0)
statusDot.Size = UDim2.fromOffset(7, 7)
statusDot.BackgroundColor3 = Color3.fromRGB(255, 198, 88)
statusDot.BorderSizePixel = 0
statusDot.Parent = badge

local dotCorner = Instance.new("UICorner")
dotCorner.CornerRadius = UDim.new(1, 0)
dotCorner.Parent = statusDot

local badgeText = Instance.new("TextLabel")
badgeText.Position = UDim2.fromOffset(24, 0)
badgeText.Size = UDim2.new(1, -28, 1, 0)
badgeText.BackgroundTransparency = 1
badgeText.Font = Enum.Font.GothamBold
badgeText.Text = "BẢO TRÌ"
badgeText.TextColor3 = Color3.fromRGB(255, 206, 108)
badgeText.TextSize = 11
badgeText.TextXAlignment = Enum.TextXAlignment.Left
badgeText.Parent = badge

local title = Instance.new("TextLabel")
title.Position = UDim2.fromOffset(24, 62)
title.Size = UDim2.new(1, -48, 0, 30)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.Text = "Courier Cat đang tạm bảo trì"
title.TextColor3 = Color3.fromRGB(245, 247, 252)
title.TextSize = 21
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = card

local message = Instance.new("TextLabel")
message.Position = UDim2.fromOffset(24, 98)
message.Size = UDim2.new(1, -48, 0, 66)
message.BackgroundTransparency = 1
message.Font = Enum.Font.Gotham
message.Text = "Lần update này sẽ lâu hơn bình thường vì đang cập nhật map mới cho DOORS. Cảm ơn bạn đã kiên nhẫn chờ đợi."
message.TextColor3 = Color3.fromRGB(182, 188, 204)
message.TextSize = 14
message.LineHeight = 1.25
message.TextWrapped = true
message.TextXAlignment = Enum.TextXAlignment.Left
message.TextYAlignment = Enum.TextYAlignment.Top
message.Parent = card

local divider = Instance.new("Frame")
divider.Position = UDim2.new(0, 24, 1, -68)
divider.Size = UDim2.new(1, -48, 0, 1)
divider.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
divider.BackgroundTransparency = 0.92
divider.BorderSizePixel = 0
divider.Parent = card

local footerText = Instance.new("TextLabel")
footerText.AnchorPoint = Vector2.new(0, 0.5)
footerText.Position = UDim2.new(0, 24, 1, -34)
footerText.Size = UDim2.new(1, -170, 0, 24)
footerText.BackgroundTransparency = 1
footerText.Font = Enum.Font.GothamMedium
footerText.Text = "Map mới • DOORS Update"
footerText.TextColor3 = Color3.fromRGB(128, 136, 156)
footerText.TextSize = 12
footerText.TextXAlignment = Enum.TextXAlignment.Left
footerText.Parent = card

local closeBtn = Instance.new("TextButton")
closeBtn.AnchorPoint = Vector2.new(1, 0.5)
closeBtn.Position = UDim2.new(1, -24, 1, -34)
closeBtn.Size = UDim2.fromOffset(112, 36)
closeBtn.BackgroundColor3 = Color3.fromRGB(255, 194, 82)
closeBtn.AutoButtonColor = false
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Text = "Đã hiểu"
closeBtn.TextColor3 = Color3.fromRGB(18, 20, 26)
closeBtn.TextSize = 13
closeBtn.BorderSizePixel = 0
closeBtn.Parent = card

local btnCorner = Instance.new("UICorner")
btnCorner.CornerRadius = UDim.new(0, 10)
btnCorner.Parent = closeBtn

local btnGradient = Instance.new("UIGradient")
btnGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 208, 104)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 166, 74))
})
btnGradient.Parent = closeBtn

closeBtn.MouseEnter:Connect(function()
	TweenService:Create(closeBtn, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromOffset(118, 38)
	}):Play()
end)

closeBtn.MouseLeave:Connect(function()
	TweenService:Create(closeBtn, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromOffset(112, 36)
	}):Play()
end)

TweenService:Create(backdrop, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
	BackgroundTransparency = 0.45
}):Play()

TweenService:Create(uiScale, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
	Scale = 1
}):Play()

local pulseActive = true
task.spawn(function()
	while pulseActive and screenGui.Parent do
		local t1 = TweenService:Create(statusDot, TweenInfo.new(0.75, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
			BackgroundTransparency = 0.65
		})
		t1:Play()
		t1.Completed:Wait()
		if not pulseActive or not screenGui.Parent then
			break
		end
		local t2 = TweenService:Create(statusDot, TweenInfo.new(0.75, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
			BackgroundTransparency = 0
		})
		t2:Play()
		t2.Completed:Wait()
	end
end)

local closing = false
closeBtn.MouseButton1Click:Connect(function()
	if closing then
		return
	end
	closing = true
	pulseActive = false

	TweenService:Create(backdrop, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		BackgroundTransparency = 1
	}):Play()

	local shrink = TweenService:Create(uiScale, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Scale = 0.9
	})
	shrink:Play()
	shrink.Completed:Wait()
	screenGui:Destroy()
end)
