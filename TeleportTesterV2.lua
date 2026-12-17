local players = game:GetService("Players")
local userInputService = game:GetService("UserInputService")
local tweenService = game:GetService("TweenService")
local runService = game:GetService("RunService")
local starterGui = game:GetService("StarterGui")
local coreGui = game:GetService("CoreGui")

local localPlayer = players.LocalPlayer
local camera = workspace.CurrentCamera

-- ==========================================
-- SETTINGS
-- ==========================================
local scriptEnabled = true
local HEIGHT_OFFSET = Vector3.new(0, 3, 0) -- keeps you above the surface
local SPEED = 120                          -- studs per second (Tween / Lerp / Arc)
local MIN_TIME, MAX_TIME = 0.15, 4         -- clamp for travel time
local HOP_DISTANCE = 25                    -- studs per hop
local HOP_TIME = 0.08                      -- seconds per hop
local ARC_HEIGHT = 20                      -- peak height of the arc

local modes = { "Instant", "Tween", "Lerp", "Walk", "Hop", "Arc" }
local modeIndex = 2 -- start on Tween

-- ==========================================
-- HELPERS
-- ==========================================
local moveToken = 0
local activeTween = nil

local function showNotification(title, text)
    starterGui:SetCore("SendNotification", {
        Title = title;
        Text = text;
        Duration = 3;
    })
end

local function cancelMovement()
    moveToken += 1
    if activeTween then
        activeTween:Cancel()
        activeTween = nil
    end
end

local function travelTime(distance)
    return math.clamp(distance / SPEED, MIN_TIME, MAX_TIME)
end

-- ==========================================
-- TELEPORT MODES
-- ==========================================
local teleportFunctions = {}

-- 1. Instant CFrame teleport (original behavior)
teleportFunctions.Instant = function(hrp, humanoid, targetPos)
    hrp.CFrame = CFrame.new(targetPos)
end

-- 2. TweenService (eased glide)
teleportFunctions.Tween = function(hrp, humanoid, targetPos)
    local distance = (hrp.Position - targetPos).Magnitude
    local info = TweenInfo.new(travelTime(distance), Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    activeTween = tweenService:Create(hrp, info, { CFrame = CFrame.new(targetPos) })
    activeTween:Play()
end

-- 3. Lerp (Heartbeat-driven linear glide)
teleportFunctions.Lerp = function(hrp, humanoid, targetPos)
    local token = moveToken
    local startCF = hrp.CFrame
    local goalCF = CFrame.new(targetPos)
    local duration = travelTime((startCF.Position - targetPos).Magnitude)
    local elapsed = 0
    local connection
    connection = runService.Heartbeat:Connect(function(dt)
        if token ~= moveToken or not hrp.Parent then
            connection:Disconnect()
            return
        end
        elapsed += dt
        local alpha = math.min(elapsed / duration, 1)
        hrp.CFrame = startCF:Lerp(goalCF, alpha)
        if alpha >= 1 then
            connection:Disconnect()
        end
    end)
end

-- 4. Walk (humanoid walks to the point)
teleportFunctions.Walk = function(hrp, humanoid, targetPos)
    humanoid:MoveTo(targetPos)
end

-- 5. Hop (short tween steps toward the target)
teleportFunctions.Hop = function(hrp, humanoid, targetPos)
    local token = moveToken
    local startPos = hrp.Position
    local steps = math.max(1, math.ceil((startPos - targetPos).Magnitude / HOP_DISTANCE))
    task.spawn(function()
        for i = 1, steps do
            if token ~= moveToken or not hrp.Parent then return end
            local info = TweenInfo.new(HOP_TIME, Enum.EasingStyle.Linear)
            activeTween = tweenService:Create(hrp, info, { CFrame = CFrame.new(startPos:Lerp(targetPos, i / steps)) })
            activeTween:Play()
            activeTween.Completed:Wait()
        end
    end)
end

-- 6. Arc (parabolic jump to the target)
teleportFunctions.Arc = function(hrp, humanoid, targetPos)
    local token = moveToken
    local startPos = hrp.Position
    local duration = travelTime((startPos - targetPos).Magnitude)
    local elapsed = 0
    local connection
    connection = runService.Heartbeat:Connect(function(dt)
        if token ~= moveToken or not hrp.Parent then
            connection:Disconnect()
            return
        end
        elapsed += dt
        local alpha = math.min(elapsed / duration, 1)
        local pos = startPos:Lerp(targetPos, alpha) + Vector3.new(0, math.sin(alpha * math.pi) * ARC_HEIGHT, 0)
        hrp.CFrame = CFrame.new(pos)
        if alpha >= 1 then
            connection:Disconnect()
        end
    end)
end

-- ==========================================
-- MAIN TELEPORT LOGIC
-- ==========================================
local function teleportPlayerToTouchPosition(touchPosition)
    if not scriptEnabled then return end

    local character = localPlayer.Character
    local hrp = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not hrp or not humanoid then
        showNotification("Error", "Could not find HumanoidRootPart!")
        return
    end

    local ray = camera:ScreenPointToRay(touchPosition.X, touchPosition.Y)
    local raycastParams = RaycastParams.new()
    raycastParams.FilterDescendantsInstances = { character }
    raycastParams.FilterType = Enum.RaycastFilterType.Exclude

    local result = workspace:Raycast(ray.Origin, ray.Direction * 1000, raycastParams)
    if not result then
        showNotification("Error", "No valid surface found at the touched position!")
        return
    end

    cancelMovement()
    local mode = modes[modeIndex]
    teleportFunctions[mode](hrp, humanoid, result.Position + HEIGHT_OFFSET)
end

userInputService.InputBegan:Connect(function(input, gameProcessedEvent)
    if gameProcessedEvent then return end
    if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
        teleportPlayerToTouchPosition(input.Position)
    end
end)

-- ==========================================
-- FLOATING PANEL GUI
-- ==========================================
if coreGui:FindFirstChild("TeleportToggleGui") then
    coreGui.TeleportToggleGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "TeleportToggleGui"
screenGui.ResetOnSpawn = false
screenGui.Parent = coreGui

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(0, 160, 0, 115)
mainFrame.Position = UDim2.new(0.05, 0, 0.2, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Draggable = true
mainFrame.Parent = screenGui

local mainCorner = Instance.new("UICorner")
mainCorner.CornerRadius = UDim.new(0, 8)
mainCorner.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Name = "TitleLabel"
titleLabel.Size = UDim2.new(1, 0, 0, 25)
titleLabel.Position = UDim2.new(0, 0, 0, 4)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "Winter"
titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLabel.Font = Enum.Font.SourceSansBold
titleLabel.TextSize = 16
titleLabel.Parent = mainFrame

local toggleButton = Instance.new("TextButton")
toggleButton.Name = "ToggleButton"
toggleButton.Size = UDim2.new(1, -14, 0, 35)
toggleButton.Position = UDim2.new(0, 7, 0, 33)
toggleButton.BackgroundColor3 = Color3.fromRGB(46, 204, 113)
toggleButton.TextColor3 = Color3.fromRGB(255, 255, 255)
toggleButton.Font = Enum.Font.SourceSansBold
toggleButton.TextSize = 14
toggleButton.Text = "Teleport: ON"
toggleButton.BorderSizePixel = 0
toggleButton.Parent = mainFrame

local toggleCorner = Instance.new("UICorner")
toggleCorner.CornerRadius = UDim.new(0, 6)
toggleCorner.Parent = toggleButton

local modeButton = Instance.new("TextButton")
modeButton.Name = "ModeButton"
modeButton.Size = UDim2.new(1, -14, 0, 35)
modeButton.Position = UDim2.new(0, 7, 0, 74)
modeButton.BackgroundColor3 = Color3.fromRGB(52, 152, 219)
modeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
modeButton.Font = Enum.Font.SourceSansBold
modeButton.TextSize = 14
modeButton.Text = "Mode: " .. modes[modeIndex]
modeButton.BorderSizePixel = 0
modeButton.Parent = mainFrame

local modeCorner = Instance.new("UICorner")
modeCorner.CornerRadius = UDim.new(0, 6)
modeCorner.Parent = modeButton

toggleButton.MouseButton1Click:Connect(function()
    scriptEnabled = not scriptEnabled
    if scriptEnabled then
        toggleButton.Text = "Teleport: ON"
        toggleButton.BackgroundColor3 = Color3.fromRGB(46, 204, 113)
    else
        cancelMovement()
        toggleButton.Text = "Teleport: OFF"
        toggleButton.BackgroundColor3 = Color3.fromRGB(231, 76, 60)
    end
end)

modeButton.MouseButton1Click:Connect(function()
    modeIndex = modeIndex % #modes + 1
    modeButton.Text = "Mode: " .. modes[modeIndex]
end)

showNotification("Script Active", "Teleport script activated. Tap Mode to switch teleport type.")
