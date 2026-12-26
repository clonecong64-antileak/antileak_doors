local CONFIG = {
	BASE_URL  = "https://congkunkey.congkun432.workers.dev",
	KEY_FILE  = "CourierCatKey.txt",
	ADMIN_FILE = "CC_Admin.txt",
	SEEN_FILE = "CC_InboxSeen.txt",
	POLL_SECONDS = 60,
	HUB_NAME = "CourierCat_Hub | KEY SYSTEM",
	GUI_NAME  = "CongKunKeySystem",

	COLOR_BG      = Color3.fromHex("#12131A"),
	COLOR_PANEL   = Color3.fromHex("#1A1C26"),
	COLOR_ACCENT  = Color3.fromHex("#5865F2"),
	COLOR_ACCENT2 = Color3.fromHex("#00A8FF"),
	COLOR_TEXT    = Color3.fromRGB(235, 237, 245),
	COLOR_MUTED   = Color3.fromRGB(140, 145, 165),
	COLOR_OK      = Color3.fromRGB(67, 214, 130),
	COLOR_ERR     = Color3.fromRGB(240, 71, 71),
	COLOR_WARN    = Color3.fromRGB(250, 190, 60),
}

local Players          = game:GetService("Players")
local TweenService     = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local HttpService      = game:GetService("HttpService")
local CoreGui          = game:GetService("CoreGui")

local function getHWID()
	local ok, id = pcall(function()
		return game:GetService("RbxAnalyticsService"):GetClientId()
	end)
	if ok and type(id) == "string" and #id > 0 then
		return id
	end
	return "UNKNOWN_HWID"
end

local HWID = getHWID()

local function readSavedKey()
	if not (isfile and readfile) then return nil end
	local ok, exists = pcall(isfile, CONFIG.KEY_FILE)
	if not (ok and exists) then return nil end
	local ok2, content = pcall(readfile, CONFIG.KEY_FILE)
	if not (ok2 and type(content) == "string") then return nil end
	content = content:gsub("%s+", "")
	if #content == 0 then return nil end
	return content
end

local function saveKey(key)
	if writefile then
		pcall(writefile, CONFIG.KEY_FILE, key)
	end
end

local function deleteSavedKey()
	if delfile and isfile then
		local ok, exists = pcall(isfile, CONFIG.KEY_FILE)
		if ok and exists then pcall(delfile, CONFIG.KEY_FILE) end
	end
end

local function httpGet(url, timeout)
	timeout = timeout or 20
	local requestFn = request
		or http_request
		or (syn and syn.request)
		or (http and http.request)
		or (fluxus and fluxus.request)

	local done, rBody, rStatus, rErr = false, nil, nil, nil

	task.spawn(function()
		if requestFn then
			local ok, res = pcall(requestFn, { Url = url, Method = "GET" })
			if ok and type(res) == "table" and type(res.Body) == "string" then
				rBody, rStatus = res.Body, res.StatusCode
				done = true
				return
			end
			rErr = ok and "request trả về dữ liệu lạ" or tostring(res)
		end
		local ok, body = pcall(function()
			return game:HttpGet(url)
		end)
		if ok and type(body) == "string" then
			rBody = body
		else
			rErr = tostring(body)
		end
		done = true
	end)

	local t0 = os.clock()
	while not done and os.clock() - t0 < timeout do
		task.wait(0.05)
	end
	if not done then return nil, nil, "quá thời gian chờ (" .. timeout .. "s)" end
	return rBody, rStatus, rErr
end

local function checkKey(key)
	local url = string.format(
		"%s/check?hwid=%s&key=%s",
		CONFIG.BASE_URL,
		HttpService:UrlEncode(HWID),
		HttpService:UrlEncode(key)
	)
	local body = httpGet(url)
	if not body then return "error" end
	body = body:gsub("%s+", "")
	if body == "HOP_LE" then return "valid" end
	if body == "SAI_KEY" then return "invalid" end
	return "error"
end

local function copyText(text)
	local fn = setclipboard or toclipboard or (syn and syn.write_clipboard)
	if fn then
		return pcall(fn, text)
	end
	return false
end

local function fetchScript(key)
	if type(loadstring) ~= "function" then
		return "error", "Executor không hỗ trợ loadstring"
	end
	local url = string.format(
		"%s/script?hwid=%s&key=%s",
		CONFIG.BASE_URL,
		HttpService:UrlEncode(HWID),
		HttpService:UrlEncode(key or "")
	)
	local body, status, err = httpGet(url, 25)
	if not body then
		return "error", "Không kết nối được máy chủ: " .. tostring(err or "không phản hồi")
	end

	local head = (body:sub(1, 32):gsub("%s+", ""))
	if head:sub(1, 7) == "SAI_KEY" then
		return "invalid"
	end
	if #(body:gsub("%s+", "")) == 0 then
		return "error", "Máy chủ trả về script RỖNG (kiểm tra KV script:main)"
	end
	if status and status ~= 200 then
		return "error", "HTTP " .. tostring(status) .. ": " .. string.sub(body, 1, 60)
	end

	local fn, cerr = loadstring(body, "=CourierCat")
	if not fn then
		return "error", "Script lỗi cú pháp/không phải Lua: " .. string.sub(tostring(cerr or body), 1, 80)
	end
	return "ok", fn
end

local function runMain(fn, key)
	print("[CongKun] Đang chạy script chính...")
	local ok, err = xpcall(fn, function(e)
		return debug.traceback(tostring(e), 2)
	end, key, HWID)
	if ok then
		print("[CongKun] Script chính đã chạy xong phần khởi tạo.")
	else
		warn("[CongKun] Script chính bị lỗi:\n" .. tostring(err))
	end
end

local function readAdminSecret()
	if not (isfile and readfile) then return nil end
	local ok, exists = pcall(isfile, CONFIG.ADMIN_FILE)
	if not (ok and exists) then return nil end
	local ok2, c = pcall(readfile, CONFIG.ADMIN_FILE)
	if not (ok2 and type(c) == "string") then return nil end
	c = c:gsub("%s+", "")
	if #c == 0 then return nil end
	return c
end

local function saveAdminSecret(secret)
	if writefile then pcall(writefile, CONFIG.ADMIN_FILE, secret) end
end

local ADMIN_TOKEN = (getgenv and getgenv().CC_ADMIN_TOKEN) or readAdminSecret()

local function getRequestFn()
	return request
		or http_request
		or (syn and syn.request)
		or (http and http.request)
		or (fluxus and fluxus.request)
end

local function adminPing()
	if not ADMIN_TOKEN or ADMIN_TOKEN == "" then return false end
	local requestFn = getRequestFn()
	if not requestFn then return false end
	local ok, res = pcall(requestFn, {
		Url = CONFIG.BASE_URL .. "/admin/ping",
		Method = "POST",
		Headers = { ["Content-Type"] = "application/json" },
		Body = HttpService:JSONEncode({ token = ADMIN_TOKEN }),
	})
	if not ok or type(res) ~= "table" then return false end
	return tostring(res.Body or ""):gsub("%s+", "") == "ADMIN"
end

local function adminGenKey(seconds, claimSeconds)
	local requestFn = request
		or http_request
		or (syn and syn.request)
		or (http and http.request)
		or (fluxus and fluxus.request)
	if not requestFn then
		return nil, "Executor không hỗ trợ request (POST)"
	end

	local ok, res = pcall(requestFn, {
		Url = CONFIG.BASE_URL .. "/admin/genkey",
		Method = "POST",
		Headers = {
			["Content-Type"] = "application/json",
		},
		Body = HttpService:JSONEncode({ token = ADMIN_TOKEN, sec = seconds, claim = claimSeconds }),
	})
	if not ok or type(res) ~= "table" then
		return nil, "Lỗi mạng khi gọi máy chủ"
	end

	local body = tostring(res.Body or "")
	local key = body:match("^KEY:(%S+)")
	if key then return key end
	if res.StatusCode == 403 then return nil, "Mã admin sai hoặc chưa cài ADMIN_TOKEN trên Worker" end
	return nil, "Lỗi: " .. string.sub(body, 1, 80)
end

local function parseDuration(text)
	text = (text or ""):lower():gsub("%s+", "")
	local n, u = text:match("^(%d+%.?%d*)([mhd])$")
	if not n then return nil end
	local mult = ({ m = 60, h = 3600, d = 86400 })[u]
	return math.floor(tonumber(n) * mult)
end

local function fetchInbox()
	local url = string.format(
		"%s/inbox?hwid=%s&_=%d",
		CONFIG.BASE_URL,
		HttpService:UrlEncode(HWID),
		os.time()
	)
	local body = httpGet(url)
	if not body then return nil, "Không kết nối được máy chủ" end
	local ok, data = pcall(function() return HttpService:JSONDecode(body) end)
	if not ok or type(data) ~= "table" or type(data.items) ~= "table" then
		return nil, "Dữ liệu hộp thư không hợp lệ"
	end
	return data
end

local function adminPost(path, payload)
	local requestFn = request
		or http_request
		or (syn and syn.request)
		or (http and http.request)
		or (fluxus and fluxus.request)
	if not requestFn then
		return nil, "Executor không hỗ trợ request (POST)"
	end
	payload.token = ADMIN_TOKEN
	local ok, res = pcall(requestFn, {
		Url = CONFIG.BASE_URL .. path,
		Method = "POST",
		Headers = { ["Content-Type"] = "application/json" },
		Body = HttpService:JSONEncode(payload),
	})
	if not ok or type(res) ~= "table" then
		return nil, "Lỗi mạng khi gọi máy chủ"
	end
	local body = tostring(res.Body or "")
	if body:sub(1, 2) == "OK" then return true end
	if res.StatusCode == 403 then return nil, "Mã admin sai hoặc chưa cài ADMIN_TOKEN trên Worker" end
	return nil, string.sub(body, 1, 80)
end

local function readSeen()
	if not (isfile and readfile) then return 0 end
	local ok, exists = pcall(isfile, CONFIG.SEEN_FILE)
	if not (ok and exists) then return 0 end
	local ok2, c = pcall(readfile, CONFIG.SEEN_FILE)
	if not (ok2 and type(c) == "string") then return 0 end
	return tonumber((c:gsub("%s+", ""))) or 0
end

local function saveSeen(t)
	if writefile then pcall(writefile, CONFIG.SEEN_FILE, string.format("%.0f", t)) end
end

local function timeAgo(ms)
	local s = math.max(0, math.floor(ms / 1000))
	if s < 60 then return "vừa xong" end
	if s < 3600 then return math.floor(s / 60) .. " phút trước" end
	if s < 86400 then return math.floor(s / 3600) .. " giờ trước" end
	return math.floor(s / 86400) .. " ngày trước"
end

local function create(className, props, children)
	local inst = Instance.new(className)
	for k, v in pairs(props or {}) do
		inst[k] = v
	end
	for _, child in ipairs(children or {}) do
		child.Parent = inst
	end
	return inst
end

local function tween(obj, info, props)
	local t = TweenService:Create(obj, info, props)
	t:Play()
	return t
end

local TI_FAST = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TI_OPEN = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local TI_CLOSE = TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.In)

local function corner(r) return create("UICorner", { CornerRadius = UDim.new(0, r) }) end
local function stroke(color, thick, transp)
	return create("UIStroke", {
		Color = color,
		Thickness = thick or 1,
		Transparency = transp or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function getGuiParent()
	local ok, hui = pcall(function() return gethui and gethui() end)
	if ok and hui then return hui end
	return CoreGui
end

local function buildUI(isAdmin, prefillKey)
	local parent = getGuiParent()

	local old = parent:FindFirstChild(CONFIG.GUI_NAME)
	if old then old:Destroy() end

	local gui = create("ScreenGui", {
		Name = CONFIG.GUI_NAME,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 999,
	})
	if syn and syn.protect_gui then pcall(syn.protect_gui, gui) end
	gui.Parent = parent

	local toastHolder = create("Frame", {
		Name = "Toasts",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 16),
		Size = UDim2.new(0, 290, 1, -32),
		Parent = gui,
	}, {
		create("UIListLayout", {
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
		}),
	})

	local function toast(title, message, color, duration)
		duration = duration or 3.5
		color = color or CONFIG.COLOR_ACCENT

		local slot = create("Frame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(0, 290, 0, 64),
			Parent = toastHolder,
		})

		local card = create("Frame", {
			BackgroundColor3 = CONFIG.COLOR_PANEL,
			Position = UDim2.new(1, 320, 0, 0),
			Size = UDim2.new(1, 0, 1, 0),
			Parent = slot,
		}, {
			corner(10),
			stroke(color, 1.2, 0.35),
			create("Frame", {
				BackgroundColor3 = color,
				Size = UDim2.new(0, 4, 1, -16),
				Position = UDim2.new(0, 8, 0, 8),
				BorderSizePixel = 0,
			}, { corner(2) }),
			create("TextLabel", {
				BackgroundTransparency = 1,
				Position = UDim2.new(0, 22, 0, 8),
				Size = UDim2.new(1, -30, 0, 18),
				Font = Enum.Font.GothamBold,
				Text = title,
				TextColor3 = CONFIG.COLOR_TEXT,
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Left,
			}),
			create("TextLabel", {
				BackgroundTransparency = 1,
				Position = UDim2.new(0, 22, 0, 26),
				Size = UDim2.new(1, -30, 0, 32),
				Font = Enum.Font.Gotham,
				Text = message,
				TextColor3 = CONFIG.COLOR_MUTED,
				TextSize = 12,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
			}),
		})

		tween(card, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = UDim2.new(0, 0, 0, 0),
		})

		task.delay(duration, function()
			if not card.Parent then return end
			local t = tween(card, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.new(1, 320, 0, 0),
			})
			t.Completed:Wait()
			slot:Destroy()
		end)
	end

	local holder = create("Frame", {
		Name = "Holder",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(0, 420, 0, 296),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	local holderScale = create("UIScale", { Scale = 0.85, Parent = holder })

	local shadow = create("ImageLabel", {
		Name = "Shadow",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 6),
		Size = UDim2.new(1, 44, 1, 44),
		Image = "rbxassetid://6014261993",
		ImageColor3 = Color3.new(0, 0, 0),
		ImageTransparency = 1,
		ScaleType = Enum.ScaleType.Slice,
		SliceCenter = Rect.new(49, 49, 450, 450),
		ZIndex = 0,
		Parent = holder,
	})

	local main = create("CanvasGroup", {
		Name = "Main",
		BackgroundColor3 = CONFIG.COLOR_BG,
		Size = UDim2.new(1, 0, 1, 0),
		GroupTransparency = 1,
		ZIndex = 1,
		Parent = holder,
	}, {
		corner(14),
		stroke(CONFIG.COLOR_ACCENT, 1.5, 0.25),
	})

	local titleBar = create("Frame", {
		Name = "TitleBar",
		BackgroundColor3 = CONFIG.COLOR_PANEL,
		Size = UDim2.new(1, 0, 0, 46),
		BorderSizePixel = 0,
		Parent = main,
	})

	create("Frame", {
		BackgroundColor3 = CONFIG.COLOR_ACCENT2,
		Position = UDim2.new(0, 16, 0.5, -4),
		Size = UDim2.new(0, 8, 0, 8),
		Parent = titleBar,
	}, { corner(4) })

	create("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 34, 0, 0),
		Size = UDim2.new(1, -80, 1, 0),
		Font = Enum.Font.GothamBold,
		Text = CONFIG.HUB_NAME,
		TextColor3 = CONFIG.COLOR_TEXT,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = titleBar,
	})

	local closeBtn = create("TextButton", {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.new(0, 28, 0, 28),
		BackgroundColor3 = CONFIG.COLOR_BG,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		Text = "X",
		TextColor3 = CONFIG.COLOR_MUTED,
		TextSize = 13,
		Parent = titleBar,
	}, { corner(8) })

	create("Frame", {
		BackgroundColor3 = Color3.new(1, 1, 1),
		Position = UDim2.new(0, 0, 0, 46),
		Size = UDim2.new(1, 0, 0, 2),
		BorderSizePixel = 0,
		Parent = main,
	}, {
		create("UIGradient", {
			Color = ColorSequence.new(CONFIG.COLOR_ACCENT, CONFIG.COLOR_ACCENT2),
		}),
	})

	create("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 24, 0, 62),
		Size = UDim2.new(1, -48, 0, 24),
		Font = Enum.Font.GothamBold,
		Text = "Xác thực Key",
		TextColor3 = CONFIG.COLOR_TEXT,
		TextSize = 20,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = main,
	})

	create("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 24, 0, 88),
		Size = UDim2.new(1, -48, 0, 32),
		Font = Enum.Font.Gotham,
		Text = "Anh em chịu khó Get Key nhé, mình làm mất rất nhiều thời gian. Anh em làm chỉ mất 1-2 phút thôi, mong anh em thông cảm giúp 🥲🙏",
		TextColor3 = CONFIG.COLOR_MUTED,
		TextSize = 12,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = main,
	})

	local inputBox = create("TextBox", {
		Name = "KeyInput",
		Position = UDim2.new(0, 24, 0, 130),
		Size = UDim2.new(1, -48, 0, 42),
		BackgroundColor3 = CONFIG.COLOR_PANEL,
		Font = Enum.Font.GothamMedium,
		PlaceholderText = "Dán key của bạn vào đây...",
		PlaceholderColor3 = CONFIG.COLOR_MUTED,
		Text = "",
		TextColor3 = CONFIG.COLOR_TEXT,
		TextSize = 14,
		ClearTextOnFocus = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = main,
	}, {
		corner(10),
		create("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }),
	})
	local inputStroke = stroke(Color3.fromRGB(50, 53, 70), 1.5, 0)
	inputStroke.Parent = inputBox
	if prefillKey then inputBox.Text = prefillKey end

	local btnRow = create("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 24, 0, 186),
		Size = UDim2.new(1, -48, 0, 42),
		Parent = main,
	})

	local function makeButton(text, xScale, xOffset, filled)
		local btn = create("TextButton", {
			BackgroundColor3 = filled and CONFIG.COLOR_ACCENT or CONFIG.COLOR_PANEL,
			Position = UDim2.new(xScale, xOffset, 0, 0),
			Size = UDim2.new(0.5, -6, 1, 0),
			AutoButtonColor = false,
			Font = Enum.Font.GothamBold,
			Text = text,
			TextColor3 = CONFIG.COLOR_TEXT,
			TextSize = 14,
			Parent = btnRow,
		}, { corner(10) })
		if not filled then
			stroke(CONFIG.COLOR_ACCENT, 1.2, 0.2).Parent = btn
		end
		local scale = create("UIScale", { Scale = 1, Parent = btn })
		local base = btn.BackgroundColor3
		local hover = filled and CONFIG.COLOR_ACCENT2 or Color3.fromRGB(34, 37, 52)

		btn.MouseEnter:Connect(function()
			tween(btn, TI_FAST, { BackgroundColor3 = hover })
		end)
		btn.MouseLeave:Connect(function()
			tween(btn, TI_FAST, { BackgroundColor3 = base })
			tween(scale, TI_FAST, { Scale = 1 })
		end)
		btn.MouseButton1Down:Connect(function()
			tween(scale, TweenInfo.new(0.08), { Scale = 0.95 })
		end)
		btn.MouseButton1Up:Connect(function()
			tween(scale, TI_FAST, { Scale = 1 })
		end)
		return btn
	end

	local getKeyBtn = makeButton("Get Key", 0, 0, false)
	local verifyBtn = makeButton("Kiểm tra Key", 0.5, 6, true)

	local statusLabel = create("TextLabel", {
		Name = "Status",
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 24, 0, 238),
		Size = UDim2.new(1, -48, 0, 20),
		Font = Enum.Font.GothamMedium,
		Text = "Trạng thái: đang chờ nhập key",
		TextColor3 = CONFIG.COLOR_MUTED,
		TextSize = 12,
		Parent = main,
	})

	local function setStatus(text, color)
		statusLabel.Text = text
		tween(statusLabel, TI_FAST, { TextColor3 = color or CONFIG.COLOR_MUTED })
	end

	local closing = false
	local function openUI()
		tween(holderScale, TI_OPEN, { Scale = 1 })
		tween(main, TweenInfo.new(0.35), { GroupTransparency = 0 })
		tween(shadow, TweenInfo.new(0.35), { ImageTransparency = 0.45 })
	end

	local function closeUI(callback)
		if closing then return end
		closing = true
		tween(holderScale, TI_CLOSE, { Scale = 0.8 })
		tween(main, TI_CLOSE, { GroupTransparency = 1 })
		local t = tween(shadow, TI_CLOSE, { ImageTransparency = 1 })
		t.Completed:Connect(function()
			holder:Destroy()
			if callback then callback() end
		end)
	end

	do
		local dragging, dragInput, dragStart, startPos = false, nil, nil, nil

		titleBar.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch then
				dragging = true
				dragStart = input.Position
				startPos = holder.Position
				input.Changed:Connect(function()
					if input.UserInputState == Enum.UserInputState.End then
						dragging = false
					end
				end)
			end
		end)

		titleBar.InputChanged:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch then
				dragInput = input
			end
		end)

		UserInputService.InputChanged:Connect(function(input)
			if input == dragInput and dragging and holder.Parent then
				local delta = input.Position - dragStart
				tween(holder, TweenInfo.new(0.08, Enum.EasingStyle.Quad), {
					Position = UDim2.new(
						startPos.X.Scale, startPos.X.Offset + delta.X,
						startPos.Y.Scale, startPos.Y.Offset + delta.Y
					),
				})
			end
		end)
	end

	local function errorEffect()
		task.spawn(function()
			tween(inputStroke, TI_FAST, { Color = CONFIG.COLOR_ERR })
			local basePos = UDim2.new(0, 24, 0, 130)
			for _, dx in ipairs({ 9, -9, 6, -6, 3, 0 }) do
				tween(inputBox, TweenInfo.new(0.045), {
					Position = UDim2.new(0, 24 + dx, 0, 130),
				})
				task.wait(0.045)
			end
			inputBox.Position = basePos
			task.wait(1.5)
			if inputBox.Parent then
				tween(inputStroke, TI_FAST, { Color = Color3.fromRGB(50, 53, 70) })
			end
		end)
	end

	inputBox.Focused:Connect(function()
		tween(inputStroke, TI_FAST, { Color = CONFIG.COLOR_ACCENT })
	end)
	inputBox.FocusLost:Connect(function()
		tween(inputStroke, TI_FAST, { Color = Color3.fromRGB(50, 53, 70) })
	end)

	closeBtn.MouseEnter:Connect(function()
		tween(closeBtn, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_ERR, TextColor3 = CONFIG.COLOR_TEXT })
	end)
	closeBtn.MouseLeave:Connect(function()
		tween(closeBtn, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_BG, TextColor3 = CONFIG.COLOR_MUTED })
	end)
	closeBtn.Activated:Connect(function()
		closeUI(function() gui:Destroy() end)
	end)

	getKeyBtn.Activated:Connect(function()
		local link = CONFIG.BASE_URL .. "/getkey?hwid=" .. HttpService:UrlEncode(HWID)
		if copyText(link) then
			setStatus("Đã copy link lấy key vào clipboard", CONFIG.COLOR_OK)
			toast("Đã copy link!", "Dán link vào trình duyệt và vượt link để nhận key.", CONFIG.COLOR_ACCENT2, 5)
		else
			setStatus("Executor không hỗ trợ clipboard", CONFIG.COLOR_WARN)
			toast("Không copy được", "Executor thiếu setclipboard. Link đã in ra F9 (console).", CONFIG.COLOR_WARN, 6)
			print("[CongKun] Link lấy key: " .. link)
		end
	end)

	local busy = false
	verifyBtn.Activated:Connect(function()
		if busy or closing then return end

		local key = inputBox.Text:gsub("%s+", "")
		if #key == 0 then
			setStatus("Vui lòng nhập key trước", CONFIG.COLOR_ERR)
			toast("Thiếu key", "Ô nhập key đang trống.", CONFIG.COLOR_ERR)
			errorEffect()
			return
		end

		busy = true
		verifyBtn.Text = "Đang kiểm tra..."
		setStatus("Đang xác thực với máy chủ...", CONFIG.COLOR_ACCENT2)

		task.spawn(function()
			setStatus("Đang tải script...", CONFIG.COLOR_ACCENT2)
			local status, a = fetchScript(key)
			if not holder.Parent then return end

			verifyBtn.Text = "Kiểm tra Key"
			busy = false

			if status == "ok" then
				saveKey(key)
				setStatus("Key hợp lệ! Đang khởi chạy...", CONFIG.COLOR_OK)
				toast("Thành công", "Key hợp lệ. Đang khởi chạy Hub...", CONFIG.COLOR_OK, 3)
				busy = true
				task.wait(0.6)
				closeUI(function()
					task.delay(3, function() gui:Destroy() end)
					task.spawn(runMain, a, key)
				end)
			elseif status == "invalid" then
				setStatus("Key sai hoặc đã hết hạn", CONFIG.COLOR_ERR)
				toast("Key không hợp lệ", "Key sai, hết hạn hoặc không thuộc thiết bị này.", CONFIG.COLOR_ERR)
				errorEffect()
			else
				setStatus("Không tải được script", CONFIG.COLOR_ERR)
				toast("Không tải được script", tostring(a), CONFIG.COLOR_ERR, 8)
				warn("[CongKun] " .. tostring(a))
				errorEffect()
			end
		end)
	end)

	-- ============ HỘP THƯ ============
	local adminState = { lastKey = nil }
	local pages, currentPage = {}, nil

	local function showPage(name)
		if name == currentPage then name = nil end
		local prev = currentPage
		currentPage = name
		if prev then
			local f = pages[prev].frame
			local t = tween(f, TweenInfo.new(0.25, Enum.EasingStyle.Quint, Enum.EasingDirection.In), {
				Position = UDim2.new(1, 0, 0, 48),
			})
			t.Completed:Connect(function()
				if currentPage ~= prev then f.Visible = false end
			end)
			if pages[prev].onHide then pages[prev].onHide() end
		end
		if name then
			local f = pages[name].frame
			f.Visible = true
			f.Position = UDim2.new(1, 0, 0, 48)
			tween(f, TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
				Position = UDim2.new(0, 0, 0, 48),
			})
			if pages[name].onShow then pages[name].onShow() end
		end
	end

	do
		local mailBtn = create("TextButton", {
			Name = "Mail",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, isAdmin and -118 or -46, 0.5, 0),
			Size = UDim2.new(0, 28, 0, 28),
			BackgroundColor3 = CONFIG.COLOR_BG,
			AutoButtonColor = false,
			Text = "",
			Parent = titleBar,
		}, { corner(8) })

		-- phong bì vẽ bằng Frame (không phụ thuộc font/emoji)
		local envBody = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, 1),
			Size = UDim2.new(0, 16, 0, 11),
			BackgroundTransparency = 1,
			Parent = mailBtn,
		}, { corner(2) })
		local envStroke = stroke(CONFIG.COLOR_MUTED, 1.4, 0)
		envStroke.Parent = envBody
		local flaps = {}
		for _, def in ipairs({ { 4, 37 }, { 12, -37 } }) do
			table.insert(flaps, create("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0, def[1], 0, 3),
				Size = UDim2.new(0, 10, 0, 1),
				Rotation = def[2],
				BackgroundColor3 = CONFIG.COLOR_MUTED,
				BorderSizePixel = 0,
				Parent = envBody,
			}))
		end

		local mailActive = false
		local function setIcon(color)
			tween(envStroke, TI_FAST, { Color = color })
			for _, f in ipairs(flaps) do tween(f, TI_FAST, { BackgroundColor3 = color }) end
		end
		local function idleColor() return mailActive and CONFIG.COLOR_ACCENT2 or CONFIG.COLOR_MUTED end

		mailBtn.MouseEnter:Connect(function()
			tween(mailBtn, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_PANEL })
			setIcon(CONFIG.COLOR_TEXT)
		end)
		mailBtn.MouseLeave:Connect(function()
			tween(mailBtn, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_BG })
			setIcon(idleColor())
		end)

		local badge = create("Frame", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -2, 0, 2),
			Size = UDim2.new(0, 9, 0, 9),
			BackgroundColor3 = CONFIG.COLOR_ERR,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 3,
			Parent = mailBtn,
		}, { corner(5) })

		local mailPage = create("Frame", {
			Name = "MailPage",
			BackgroundColor3 = CONFIG.COLOR_BG,
			BorderSizePixel = 0,
			Active = true,
			Visible = false,
			Position = UDim2.new(1, 0, 0, 48),
			Size = UDim2.new(1, 0, 1, -48),
			ZIndex = 5,
			Parent = main,
		})

		local function smallBox(placeholder, parent, pos, size)
			return create("TextBox", {
				BackgroundColor3 = CONFIG.COLOR_PANEL,
				Position = pos,
				Size = size,
				Font = Enum.Font.GothamMedium,
				PlaceholderText = placeholder,
				PlaceholderColor3 = CONFIG.COLOR_MUTED,
				Text = "",
				TextColor3 = CONFIG.COLOR_TEXT,
				TextSize = 12,
				ClearTextOnFocus = false,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = parent,
			}, {
				corner(8),
				stroke(Color3.fromRGB(50, 53, 70), 1.2, 0),
				create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }),
			})
		end

		local listTop = isAdmin and 86 or 28
		local keyBox, msgBox, sendBtn

		if isAdmin then
			local row = create("Frame", {
				BackgroundTransparency = 1,
				Position = UDim2.new(0, 20, 0, 8),
				Size = UDim2.new(1, -40, 0, 32),
				Parent = mailPage,
			})
			keyBox = smallBox("Dán key muốn phát (VIP-...)", row, UDim2.new(0, 0, 0, 0), UDim2.new(0.62, -4, 1, 0))
			sendBtn = create("TextButton", {
				BackgroundColor3 = CONFIG.COLOR_ACCENT,
				Position = UDim2.new(0.62, 4, 0, 0),
				Size = UDim2.new(0.38, -4, 1, 0),
				AutoButtonColor = false,
				Font = Enum.Font.GothamBold,
				Text = "Gửi key",
				TextColor3 = CONFIG.COLOR_TEXT,
				TextSize = 12,
				Parent = row,
			}, { corner(8) })
			sendBtn.MouseEnter:Connect(function() tween(sendBtn, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_ACCENT2 }) end)
			sendBtn.MouseLeave:Connect(function() tween(sendBtn, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_ACCENT }) end)

			msgBox = smallBox("Lời nhắn (tùy ý, tối đa 200 ký tự)", mailPage, UDim2.new(0, 20, 0, 46), UDim2.new(1, -40, 0, 32))
		else
			create("TextLabel", {
				BackgroundTransparency = 1,
				Position = UDim2.new(0, 20, 0, 6),
				Size = UDim2.new(1, -40, 0, 18),
				Font = Enum.Font.Gotham,
				Text = "Hộp thư — bấm vào thư để copy key",
				TextColor3 = CONFIG.COLOR_MUTED,
				TextSize = 12,
				TextXAlignment = Enum.TextXAlignment.Left,
				Parent = mailPage,
			})
		end

		local mailList = create("ScrollingFrame", {
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.new(0, 20, 0, listTop),
			Size = UDim2.new(1, -40, 1, -(listTop + 8)),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = CONFIG.COLOR_ACCENT,
			Parent = mailPage,
		}, {
			create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
		})

		local mailEmpty = create("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 20, 0, listTop + 16),
			Size = UDim2.new(1, -40, 0, 40),
			Font = Enum.Font.Gotham,
			Text = "Đang tải hộp thư...",
			TextColor3 = CONFIG.COLOR_MUTED,
			TextSize = 13,
			TextWrapped = true,
			Parent = mailPage,
		})

		local mailOpen = false
		local lastSeen = readSeen()
		local seenAtOpen = lastSeen
		local notifiedT = lastSeen
		local inboxCache = nil
		local inboxBusy = false
		local refreshInbox

		local function newestOf(items)
			local n = 0
			for _, m in ipairs(items) do
				if type(m) == "table" and type(m.t) == "number" and m.t > n then n = m.t end
			end
			return n
		end

		local function renderItems(data)
			for _, c in ipairs(mailList:GetChildren()) do
				if c:IsA("GuiObject") then c:Destroy() end
			end

			local shown = 0
			for i, m in ipairs(data.items) do
				if type(m) == "table" and type(m.key) == "string" and type(m.t) == "number" then
					shown += 1
					local isNew = m.t > seenAtOpen
					local msgText = (type(m.msg) == "string" and #m.msg > 0) and m.msg or "(Admin không để lại lời nhắn)"
					local age = (tonumber(data.now) or m.t) - m.t

					local card = create("TextButton", {
						LayoutOrder = i,
						BackgroundColor3 = CONFIG.COLOR_PANEL,
						AutoButtonColor = false,
						Text = "",
						Size = UDim2.new(1, -8, 0, 64),
						Parent = mailList,
					}, {
						corner(10),
						stroke(isNew and CONFIG.COLOR_ACCENT2 or Color3.fromRGB(50, 53, 70), 1.2, isNew and 0.1 or 0),
						create("TextLabel", {
							BackgroundTransparency = 1,
							Position = UDim2.new(0, 12, 0, 7),
							Size = UDim2.new(1, isAdmin and -44 or -24, 0, 30),
							Font = Enum.Font.Gotham,
							Text = msgText,
							TextColor3 = CONFIG.COLOR_TEXT,
							TextSize = 12,
							TextWrapped = true,
							TextTruncate = Enum.TextTruncate.AtEnd,
							TextXAlignment = Enum.TextXAlignment.Left,
							TextYAlignment = Enum.TextYAlignment.Top,
						}),
						create("TextLabel", {
							BackgroundTransparency = 1,
							Position = UDim2.new(0, 12, 1, -22),
							Size = UDim2.new(0.62, -12, 0, 16),
							Font = Enum.Font.GothamBold,
							Text = m.key,
							TextColor3 = CONFIG.COLOR_OK,
							TextSize = 12,
							TextTruncate = Enum.TextTruncate.AtEnd,
							TextXAlignment = Enum.TextXAlignment.Left,
						}),
						create("TextLabel", {
							BackgroundTransparency = 1,
							Position = UDim2.new(0.62, 0, 1, -22),
							Size = UDim2.new(0.38, -12, 0, 16),
							Font = Enum.Font.Gotham,
							Text = timeAgo(age),
							TextColor3 = CONFIG.COLOR_MUTED,
							TextSize = 11,
							TextXAlignment = Enum.TextXAlignment.Right,
						}),
					})

					card.MouseEnter:Connect(function()
						tween(card, TI_FAST, { BackgroundColor3 = Color3.fromRGB(34, 37, 52) })
					end)
					card.MouseLeave:Connect(function()
						tween(card, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_PANEL })
					end)

					card.Activated:Connect(function()
						inputBox.Text = m.key
						if copyText(m.key) then
							toast("Đã copy key", m.key .. " (đã điền sẵn vào ô nhập key)", CONFIG.COLOR_OK, 4)
						else
							toast("Không copy được", "Key đã điền sẵn vào ô nhập: " .. m.key, CONFIG.COLOR_WARN, 6)
							print("[CongKun] Key từ hộp thư: " .. m.key)
						end
					end)

					if isAdmin then
						local del = create("TextButton", {
							AnchorPoint = Vector2.new(1, 0),
							Position = UDim2.new(1, -8, 0, 7),
							Size = UDim2.new(0, 22, 0, 22),
							BackgroundColor3 = CONFIG.COLOR_BG,
							AutoButtonColor = false,
							Font = Enum.Font.GothamBold,
							Text = "X",
							TextColor3 = CONFIG.COLOR_MUTED,
							TextSize = 11,
							ZIndex = 2,
							Parent = card,
						}, { corner(6) })
						del.MouseEnter:Connect(function()
							tween(del, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_ERR, TextColor3 = CONFIG.COLOR_TEXT })
						end)
						del.MouseLeave:Connect(function()
							tween(del, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_BG, TextColor3 = CONFIG.COLOR_MUTED })
						end)
						del.Activated:Connect(function()
							task.spawn(function()
								local ok, err = adminPost("/admin/inbox-delete", { id = m.id })
								if ok then
									toast("Đã xóa thư", "Thư đã được gỡ khỏi hộp thư.", CONFIG.COLOR_OK, 3)
									refreshInbox(true)
								else
									toast("Xóa thất bại", err or "Lỗi không xác định.", CONFIG.COLOR_ERR, 5)
								end
							end)
						end)
					end
				end
			end

			mailEmpty.Visible = shown == 0
			if shown == 0 then mailEmpty.Text = "Chưa có thư nào" end
		end

		refreshInbox = function(silent)
			if inboxBusy then return end
			inboxBusy = true
			task.spawn(function()
				local data, err = fetchInbox()
				inboxBusy = false
				if not holder.Parent then return end

				if not data then
					if not silent then toast("Hộp thư", tostring(err), CONFIG.COLOR_WARN, 4) end
					if not inboxCache then
						mailEmpty.Text = tostring(err)
						mailEmpty.Visible = true
					end
					return
				end

				inboxCache = data
				renderItems(data)

				local newest = newestOf(data.items)
				if mailOpen then
					if newest > lastSeen then
						lastSeen = newest
						saveSeen(lastSeen)
					end
					badge.Visible = false
				else
					badge.Visible = newest > lastSeen
					if newest > lastSeen and newest > notifiedT then
						notifiedT = newest
						toast("Có thư mới", "Admin vừa gửi key vào hộp thư (biểu tượng phong bì).", CONFIG.COLOR_ACCENT2, 5)
					end
				end
			end)
		end

		pages.mail = {
			frame = mailPage,
			onShow = function()
				mailOpen = true
				mailActive = true
				setIcon(CONFIG.COLOR_ACCENT2)
				seenAtOpen = lastSeen
				badge.Visible = false
				if isAdmin and keyBox.Text == "" and adminState.lastKey then
					keyBox.Text = adminState.lastKey
				end
				if inboxCache then
					renderItems(inboxCache)
					local newest = newestOf(inboxCache.items)
					if newest > lastSeen then
						lastSeen = newest
						saveSeen(lastSeen)
					end
				end
				refreshInbox(false)
			end,
			onHide = function()
				mailOpen = false
				mailActive = false
				setIcon(CONFIG.COLOR_MUTED)
			end,
		}
		mailBtn.Activated:Connect(function() showPage("mail") end)

		if isAdmin then
			local sendBusy = false
			sendBtn.Activated:Connect(function()
				if sendBusy then return end

				local key = keyBox.Text:gsub("%s+", "")
				if #key == 0 then
					toast("Thiếu key", "Dán key muốn phát vào ô key.", CONFIG.COLOR_ERR)
					return
				end

				local msg = msgBox.Text:gsub("^%s+", ""):gsub("%s+$", "")
				local n = utf8.len(msg)
				if n and n > 200 then
					msg = msg:sub(1, utf8.offset(msg, 201) - 1)
				end

				sendBusy = true
				sendBtn.Text = "Đang gửi..."
				task.spawn(function()
					local ok, err = adminPost("/admin/broadcast", { key = key, msg = msg })
					sendBusy = false
					if not holder.Parent then return end
					sendBtn.Text = "Gửi key"

					if ok then
						keyBox.Text = ""
						msgBox.Text = ""
						adminState.lastKey = nil
						toast("Đã gửi key", "Key đã lên hộp thư của mọi người.", CONFIG.COLOR_OK, 4)
						refreshInbox(true)
					else
						toast("Gửi thất bại", err or "Lỗi không xác định.", CONFIG.COLOR_ERR, 5)
					end
				end)
			end)
		end

		-- cập nhật định kỳ khi bảng key còn mở
		task.spawn(function()
			while holder.Parent do
				refreshInbox(true)
				for _ = 1, CONFIG.POLL_SECONDS do
					if not holder.Parent then return end
					task.wait(1)
				end
			end
		end)
	end

	if isAdmin then
		local adminPage = create("Frame", {
			Name = "AdminPage",
			BackgroundColor3 = CONFIG.COLOR_BG,
			BorderSizePixel = 0,
			Active = true,
			Visible = false,
			Position = UDim2.new(1, 0, 0, 48),
			Size = UDim2.new(1, 0, 1, -48),
			ZIndex = 5,
			Parent = main,
		})

		local function adminButton(parent, text, filled)
			local b = create("TextButton", {
				BackgroundColor3 = filled and CONFIG.COLOR_ACCENT or CONFIG.COLOR_PANEL,
				AutoButtonColor = false,
				Font = Enum.Font.GothamBold,
				Text = text,
				TextColor3 = CONFIG.COLOR_TEXT,
				TextSize = 12,
				ZIndex = 6,
				Parent = parent,
			}, { corner(8) })
			if not filled then
				stroke(CONFIG.COLOR_ACCENT, 1, 0.5).Parent = b
			end
			local base = b.BackgroundColor3
			local hover = filled and CONFIG.COLOR_ACCENT2 or Color3.fromRGB(34, 37, 52)
			b.MouseEnter:Connect(function() tween(b, TI_FAST, { BackgroundColor3 = hover }) end)
			b.MouseLeave:Connect(function() tween(b, TI_FAST, { BackgroundColor3 = base }) end)
			return b
		end

		local function adminBox(placeholder, y, w, x)
			return create("TextBox", {
				BackgroundColor3 = CONFIG.COLOR_PANEL,
				Position = UDim2.new(0, x or 24, 0, y),
				Size = w or UDim2.new(1, -48, 0, 32),
				Font = Enum.Font.GothamMedium,
				PlaceholderText = placeholder,
				PlaceholderColor3 = CONFIG.COLOR_MUTED,
				Text = "",
				TextColor3 = CONFIG.COLOR_TEXT,
				TextSize = 12,
				ClearTextOnFocus = false,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 6,
				Parent = adminPage,
			}, {
				corner(8),
				stroke(Color3.fromRGB(50, 53, 70), 1.2, 0),
				create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }),
			})
		end

		local grid = create("Frame", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 24, 0, 12),
			Size = UDim2.new(1, -48, 0, 72),
			ZIndex = 6,
			Parent = adminPage,
		}, {
			create("UIGridLayout", {
				CellSize = UDim2.new(1 / 3, -6, 0, 32),
				CellPadding = UDim2.new(0, 9, 0, 8),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
		})

		local customRow = create("Frame", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 24, 0, 94),
			Size = UDim2.new(1, -48, 0, 32),
			ZIndex = 6,
			Parent = adminPage,
		})
		local customBox = adminBox("Tùy chỉnh: 90m / 12h / 3d", 0)
		customBox.Parent = customRow
		customBox.Position = UDim2.new(0, 0, 0, 0)
		customBox.Size = UDim2.new(0.6, -4, 1, 0)
		local customBtn = adminButton(customRow, "Tạo key", true)
		customBtn.Position = UDim2.new(0.6, 4, 0, 0)
		customBtn.Size = UDim2.new(0.4, -4, 1, 0)

		local resultBox = adminBox("Key vừa tạo sẽ hiện ở đây", 136)
		resultBox.TextEditable = false
		resultBox.TextColor3 = CONFIG.COLOR_OK

		local claimBox = adminBox("Key phát: hạn nhận (vd 10m / 2h). Để trống = 30 ngày", 174)

		create("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 24, 0, 212),
			Size = UDim2.new(1, -48, 0, 24),
			Font = Enum.Font.Gotham,
			Text = "Key gắn với máy đầu tiên dùng nó (ai nhanh tay được). Hạn dùng tính từ lúc dùng lần đầu; quá hạn nhận mà chưa ai dùng thì key tự hủy.",
			TextColor3 = CONFIG.COLOR_MUTED,
			TextSize = 11,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			ZIndex = 6,
			Parent = adminPage,
		})

		local genBusy = false
		local function generate(seconds, label)
			if genBusy then return end
			if not seconds or seconds < 60 then
				toast("Thời hạn không hợp lệ", "Tối thiểu 1 phút. Ví dụ: 90m, 12h, 3d.", CONFIG.COLOR_ERR)
				return
			end

			local claimSec = nil
			local claimText = claimBox.Text:gsub("%s+", "")
			if #claimText > 0 then
				claimSec = parseDuration(claimText)
				if not claimSec or claimSec < 60 or claimSec > 30 * 86400 then
					toast("Hạn nhận không hợp lệ", "Từ 1m đến 30d. Ví dụ: 10m, 2h, 1d.", CONFIG.COLOR_ERR)
					return
				end
			end

			genBusy = true
			setStatus("Đang tạo key " .. label .. "...", CONFIG.COLOR_ACCENT2)
			task.spawn(function()
				local key, err = adminGenKey(seconds, claimSec)
				genBusy = false
				if not holder.Parent then return end

				if key then
					resultBox.Text = key
					adminState.lastKey = key
					local copied = copyText(key)
					setStatus("Đã tạo key " .. label, CONFIG.COLOR_OK)
					toast(
						"Đã tạo key " .. label,
						copied and "Key đã được copy vào clipboard." or "Executor không hỗ trợ clipboard, key hiện ở ô Key vừa tạo.",
						CONFIG.COLOR_OK, 4
					)
				else
					setStatus(err or "Không tạo được key", CONFIG.COLOR_ERR)
					toast("Tạo key thất bại", err or "Lỗi không xác định.", CONFIG.COLOR_ERR, 5)
				end
			end)
		end

		local presets = {
			{ "1 giờ", 3600 },
			{ "1 ngày", 86400 },
			{ "7 ngày", 7 * 86400 },
			{ "30 ngày", 30 * 86400 },
			{ "365 ngày", 365 * 86400 },
			{ "10000 ngày", 10000 * 86400 },
		}
		for i, preset in ipairs(presets) do
			local b = adminButton(grid, preset[1], false)
			b.LayoutOrder = i
			b.Activated:Connect(function() generate(preset[2], preset[1]) end)
		end

		customBtn.Activated:Connect(function()
			local sec = parseDuration(customBox.Text)
			if not sec then
				toast("Sai định dạng", "Dùng số + đơn vị: 90m, 12h hoặc 3d.", CONFIG.COLOR_ERR)
				return
			end
			generate(sec, customBox.Text)
		end)

		local tabBtn = create("TextButton", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -46, 0.5, 0),
			Size = UDim2.new(0, 64, 0, 26),
			BackgroundColor3 = CONFIG.COLOR_ACCENT,
			AutoButtonColor = false,
			Font = Enum.Font.GothamBold,
			Text = "ADMIN",
			TextColor3 = CONFIG.COLOR_TEXT,
			TextSize = 11,
			Parent = titleBar,
		}, { corner(8) })

		pages.admin = {
			frame = adminPage,
			onShow = function() tabBtn.Text = "KEY" end,
			onHide = function() tabBtn.Text = "ADMIN" end,
		}
		tabBtn.Activated:Connect(function() showPage("admin") end)
		tabBtn.MouseEnter:Connect(function() tween(tabBtn, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_ACCENT2 }) end)
		tabBtn.MouseLeave:Connect(function() tween(tabBtn, TI_FAST, { BackgroundColor3 = CONFIG.COLOR_ACCENT }) end)

		task.delay(0.8, function()
			if holder.Parent then
				toast("Chế độ Admin", "Bấm ADMIN để tạo key, bấm biểu tượng phong bì để phát key.", CONFIG.COLOR_ACCENT2, 4)
			end
		end)
	end

	openUI()
	return toast, setStatus
end

task.spawn(function()

	if adminPing() then
		buildUI(true)
		return
	end

	local saved = readSavedKey()
	local startupMessage

	if saved then
		local status, a
		for attempt = 1, 3 do
			status, a = fetchScript(saved)
			if status == "ok" then break end
			if status == "invalid" and attempt >= 2 then break end
			task.wait(1.5)
		end

		if status == "ok" then
			runMain(a, saved)
			return
		elseif status == "invalid" then
			deleteSavedKey()
			saved = nil
			startupMessage = { "Key đã hết hạn", "Key đã lưu không còn hợp lệ. Hãy lấy key mới.", CONFIG.COLOR_WARN }
		else
			startupMessage = { "Không tải được script", tostring(a), CONFIG.COLOR_WARN }
		end
	end

	local toast = buildUI(false, saved)
	if startupMessage then
		task.wait(0.5)
		toast(startupMessage[1], startupMessage[2], startupMessage[3], 6)
	end
end)
