-- LocalScript: StarterPlayer > StarterPlayerScripts
-- Keys: T on/off | M mode | Z undo | X save | C go saved | B burst

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local isOwner = game.CreatorType == Enum.CreatorType.User and game.CreatorId == player.UserId
if not (RunService:IsStudio() or isOwner) then
	warn("[TeleportTesterV2] Not Studio or owner. Disabled.")
	return
end

local CONFIG = {
	MaxDistance = 1000,
	TweenSpeed = 120, -- studs/sec
	StepSpeed = 60, -- studs/sec for Steps mode
	MinTweenTime = 0.15,
	MaxTweenTime = 2,
	NotifyCooldown = 0.75,
	HistorySize = 10,
	FarDistance = 10000,
	BurstCount = 10,
	BurstDelay = 0.05,
}

local MODES = { "Instant", "Tween", "Steps", "Walk" }
local state = { enabled = true, modeIndex = 2, burst = false }
local history = {}
local savedCF = nil
local activeTween, stepConn = nil, nil
local stats = { count = 0, last = 0 }
local playerIndex = 0
local lastNotify = 0
local refreshUI -- forward declaration

local function notify(text)
	if os.clock() - lastNotify < CONFIG.NotifyCooldown then return end
	lastNotify = os.clock()
	pcall(function()
		StarterGui:SetCore("SendNotification", { Title = "Teleport Tester", Text = text, Duration = 3 })
	end)
end

local function getParts()
	local char = player.Character
	if not char then return end
	local root = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if root and hum and hum.Health > 0 then return char, root, hum end
end

local function cancelMotion()
	local t = activeTween
	activeTween = nil
	if t then t:Cancel() end
	if stepConn then
		stepConn:Disconnect()
		stepConn = nil
	end
	local _, root = getParts()
	if root then root.Anchored = false end
end

local function pushHistory(cf)
	table.insert(history, cf)
	if #history > CONFIG.HistorySize then table.remove(history, 1) end
end

local function moveToCFrame(target, skipHistory, modeOverride)
	local char, root, hum = getParts()
	if not char then
		notify("Character not ready.")
		return
	end
	cancelMotion()

	local dist = (root.Position - target.Position).Magnitude
	if not skipHistory then pushHistory(root.CFrame) end
	stats.count += 1
	stats.last = dist
	refreshUI()

	local mode = modeOverride or MODES[state.modeIndex]
	if mode == "Instant" then
		char:PivotTo(target)
	elseif mode == "Tween" then
		local time = math.clamp(dist / CONFIG.TweenSpeed, CONFIG.MinTweenTime, CONFIG.MaxTweenTime)
		root.AssemblyLinearVelocity = Vector3.zero
		root.Anchored = true
		local tween = TweenService:Create(root, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = target })
		activeTween = tween
		tween.Completed:Once(function()
			if activeTween == tween then
				activeTween = nil
				if root.Parent then root.Anchored = false end
			end
		end)
		tween:Play()
	elseif mode == "Steps" then
		root.AssemblyLinearVelocity = Vector3.zero
		stepConn = RunService.Heartbeat:Connect(function(dt)
			if not root.Parent then
				cancelMotion()
				return
			end
			local offset = target.Position - root.Position
			local stepLen = CONFIG.StepSpeed * dt
			if offset.Magnitude <= stepLen then
				root.CFrame = target
				cancelMotion()
			else
				root.CFrame = root.CFrame + offset.Unit * stepLen
				root.AssemblyLinearVelocity = Vector3.zero
			end
		end)
	else -- Walk
		hum:MoveTo(target.Position)
	end
end

local function burst(target)
	local char, root = getParts()
	if not char then return end
	local origin = root.CFrame
	pushHistory(origin)
	cancelMotion()
	task.spawn(function()
		for i = 1, CONFIG.BurstCount do
			if not char.Parent then return end
			char:PivotTo(i % 2 == 1 and target or origin)
			stats.count += 1
			task.wait(CONFIG.BurstDelay)
		end
		if char.Parent then char:PivotTo(target) end
		stats.last = (origin.Position - target.Position).Magnitude
		refreshUI()
	end)
end

local function handleTap(screenPos)
	if not state.enabled then return end
	local char, root, hum = getParts()
	if not char then
		notify("Character not ready.")
		return
	end
	local ray = camera:ViewportPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	local result = workspace:Raycast(ray.Origin, ray.Direction * CONFIG.MaxDistance, params)
	if not result then
		notify("No surface at that spot.")
		return
	end
	local lift = hum.HipHeight + root.Size.Y / 2
	local rotation = root.CFrame - root.CFrame.Position
	local target = CFrame.new(result.Position + Vector3.new(0, lift, 0)) * rotation
	if state.burst then
		burst(target)
	else
		moveToCFrame(target)
	end
end

local function undo()
	local cf = table.remove(history)
	if not cf then
		notify("Nothing to undo.")
		return
	end
	moveToCFrame(cf, true)
end

local function savePos()
	local _, root = getParts()
	if root then
		savedCF = root.CFrame
		notify("Position saved.")
	end
end

local function goSaved()
	if savedCF then
		moveToCFrame(savedCF)
	else
		notify("Nothing saved yet.")
	end
end

local function toNextPlayer()
	local others = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
			table.insert(others, p)
		end
	end
	if #others == 0 then
		notify("No other players.")
		return
	end
	playerIndex = playerIndex % #others + 1
	moveToCFrame(others[playerIndex].Character.HumanoidRootPart.CFrame * CFrame.new(0, 0, 4))
end

local function farTest()
	local _, root = getParts()
	if root then
		moveToCFrame(root.CFrame + Vector3.new(CONFIG.FarDistance, 0, 0), false, "Instant")
	end
end

local function toggle()
	state.enabled = not state.enabled
	if not state.enabled then cancelMotion() end
	refreshUI()
end

local function cycleMode()
	state.modeIndex = state.modeIndex % #MODES + 1
	refreshUI()
end

local function toggleBurst()
	state.burst = not state.burst
	refreshUI()
end

player.CharacterAdded:Connect(function()
	cancelMotion()
	history = {}
end)

-- ==========================================
-- GUI
-- ==========================================
local playerGui = player:WaitForChild("PlayerGui")
local old = playerGui:FindFirstChild("TeleportTesterV2Gui")
if old then old:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = "TeleportTesterV2Gui"
gui.ResetOnSpawn = false
gui.Parent = playerGui

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(180, 0)
frame.AutomaticSize = Enum.AutomaticSize.Y
frame.Position = UDim2.fromScale(0.03, 0.15)
frame.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
frame.BorderSizePixel = 0
frame.Active = true
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
local framePad = Instance.new("UIPadding", frame)
framePad.PaddingTop, framePad.PaddingBottom = UDim.new(0, 6), UDim.new(0, 8)
framePad.PaddingLeft, framePad.PaddingRight = UDim.new(0, 7), UDim.new(0, 7)
local frameList = Instance.new("UIListLayout", frame)
frameList.Padding = UDim.new(0, 5)
frameList.SortOrder = Enum.SortOrder.LayoutOrder

local titleBar = Instance.new("Frame")
titleBar.Size = UDim2.new(1, 0, 0, 24)
titleBar.BackgroundTransparency = 1
titleBar.Active = true
titleBar.LayoutOrder = 0
titleBar.Parent = frame

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -30, 1, 0)
title.BackgroundTransparency = 1
title.Text = "Winter - Tester V2"
title.TextColor3 = Color3.new(1, 1, 1)
title.Font = Enum.Font.SourceSansBold
title.TextSize = 15
title.Parent = titleBar

local minButton = Instance.new("TextButton")
minButton.Size = UDim2.fromOffset(24, 24)
minButton.Position = UDim2.new(1, -24, 0, 0)
minButton.BackgroundColor3 = Color3.fromRGB(60, 60, 60)
minButton.BorderSizePixel = 0
minButton.Text = "-"
minButton.TextColor3 = Color3.new(1, 1, 1)
minButton.Font = Enum.Font.SourceSansBold
minButton.TextSize = 18
minButton.Parent = titleBar
Instance.new("UICorner", minButton).CornerRadius = UDim.new(0, 6)

local body = Instance.new("Frame")
body.Size = UDim2.new(1, 0, 0, 0)
body.AutomaticSize = Enum.AutomaticSize.Y
body.BackgroundTransparency = 1
body.LayoutOrder = 1
body.Parent = frame
local bodyList = Instance.new("UIListLayout", body)
bodyList.Padding = UDim.new(0, 5)
bodyList.SortOrder = Enum.SortOrder.LayoutOrder

minButton.Activated:Connect(function()
	body.Visible = not body.Visible
	minButton.Text = body.Visible and "-" or "+"
end)

local function makeButton(text, color, callback)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 32)
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.SourceSansBold
	b.TextSize = 14
	b.Text = text
	b.Parent = body
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
	b.Activated:Connect(callback)
	return b
end

local GREY, BLUE = Color3.fromRGB(70, 70, 70), Color3.fromRGB(52, 73, 94)
local toggleButton = makeButton("", GREY, toggle)
local modeButton = makeButton("", BLUE, cycleMode)
local burstButton = makeButton("", GREY, toggleBurst)
makeButton("Undo", BLUE, undo)
makeButton("Save Position", BLUE, savePos)
makeButton("Go To Saved", BLUE, goSaved)
makeButton("To Next Player", BLUE, toNextPlayer)
makeButton("Far Test (10000)", Color3.fromRGB(142, 68, 173), farTest)

local info = Instance.new("TextLabel")
info.Size = UDim2.new(1, 0, 0, 20)
info.BackgroundTransparency = 1
info.TextColor3 = Color3.fromRGB(200, 200, 200)
info.Font = Enum.Font.SourceSans
info.TextSize = 13
info.Parent = body

function refreshUI()
	toggleButton.Text = state.enabled and "Teleport: ON" or "Teleport: OFF"
	toggleButton.BackgroundColor3 = state.enabled and Color3.fromRGB(46, 204, 113) or Color3.fromRGB(231, 76, 60)
	modeButton.Text = "Mode: " .. MODES[state.modeIndex]
	burstButton.Text = state.burst and ("Burst x" .. CONFIG.BurstCount .. ": ON") or "Burst: OFF"
	burstButton.BackgroundColor3 = state.burst and Color3.fromRGB(230, 126, 34) or GREY
	info.Text = ("Last: %d studs | Count: %d"):format(stats.last, stats.count)
end
refreshUI()

-- Drag by the title bar
do
	local dragging, dragStart, startPos
	titleBar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, dragStart, startPos = true, input.Position, frame.Position
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then dragging = false end
			end)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - dragStart
			frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end)
end

-- ==========================================
-- Input
-- ==========================================
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	local t = input.UserInputType
	if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
		handleTap(Vector2.new(input.Position.X, input.Position.Y))
	elseif input.KeyCode == Enum.KeyCode.T then
		toggle()
	elseif input.KeyCode == Enum.KeyCode.M then
		cycleMode()
	elseif input.KeyCode == Enum.KeyCode.Z then
		undo()
	elseif input.KeyCode == Enum.KeyCode.X then
		savePos()
	elseif input.KeyCode == Enum.KeyCode.C then
		goSaved()
	elseif input.KeyCode == Enum.KeyCode.B then
		toggleBurst()
	end
end)

notify("Ready. Tap to teleport. Drag the title to move the panel.")
