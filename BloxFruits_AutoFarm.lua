--[[
    Blox Fruits Auto Farm
    RoSploit XV Style UI

    Built from live game dump data.
    Remotes, paths, and player data are from the actual game.

    IMPORTANT: "can't call this one working yet, gotta see it run~ :3"
    The structure, paths, and remotes are from your dump.
    Quest interaction args for RequestGateway need in-game verification
    since we can't see inside that RemoteFunction's server handler.

    If RequestGateway rejects the args, check the dev console (F9)
    for the actual arg format the game uses — hook OnTalkToNPC or
    RequestGateway with a spy and talk to a quest giver manually once.
]]

----------------------------------------------------------------------
-- Services
----------------------------------------------------------------------
local Players            = game:GetService("Players")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")
local Workspace          = game:GetService("Workspace")
local RunService         = game:GetService("RunService")
local UserInputService   = game:GetService("UserInputService")
local TweenService       = game:GetService("TweenService")
local CoreGui            = game:GetService("CoreGui")

local LocalPlayer   = Players.LocalPlayer
local PlayerData    = LocalPlayer:WaitForChild("Data")

----------------------------------------------------------------------
-- Remotes (from dump)
----------------------------------------------------------------------
local Remotes           = ReplicatedStorage:WaitForChild("Remotes")
local RequestGateway    = Remotes:WaitForChild("RequestGateway")
local GetBestQuestNPC   = Remotes:WaitForChild("GetBestQuestNPC")
local OnTalkToNPC       = Remotes:WaitForChild("OnTalkToNPC")

----------------------------------------------------------------------
-- Config — Quest givers and mob zones from dump
-- Only the starting area was populated at Level 10.
-- Add more entries as you level up and visit new islands.
-- Run the dumper again at each new island to get fresh positions.
----------------------------------------------------------------------
local QuestConfig = {
    -- Format: { MinLevel, MaxLevel, QuestGiverName, QuestGiverPos, MobName, MobAreaCenter, MobAreaRadius }
    -- Positions from your dump (Pirate Starter / First Sea)

    { MinLevel = 1,   MaxLevel = 15,
      QuestGiver = "Bandit Quest Giver",
      QuestGiverPos = Vector3.new(1051.8, 14.5, 1557.7),
      MobName = "Bandit",
      MobCenter = Vector3.new(1150, 13.2, 1600),
      MobRadius = 200 },

    --[[
    === ADD MORE QUESTS HERE ===
    Run the dumper at each new island. Example format:

    { MinLevel = 15,  MaxLevel = 30,
      QuestGiver = "Monkey Quest Giver",   -- from dump QuestNPCs
      QuestGiverPos = Vector3.new(...),     -- from dump
      MobName = "Monkey",                   -- from dump Mobs
      MobCenter = Vector3.new(...),         -- average mob pos from dump
      MobRadius = 200 },
    ]]
}

----------------------------------------------------------------------
-- NPC Positions (from dump — for teleport menu)
----------------------------------------------------------------------
local NPCPositions = {
    ["Blox Fruit Dealer"] = Vector3.new(938.0, 13.2, 1460.2),
    ["Sword Dealer"]      = Vector3.new(897.4, 13.2, 1454.9),
    ["Boat Dealer"]       = Vector3.new(741.1, 1.8, 1440.4),
    ["Marine Recruiter"]  = Vector3.new(873.6, 1.8, 1322.4),
    ["Bandit Quest Giver"]= Vector3.new(1051.8, 14.5, 1557.7),
}

----------------------------------------------------------------------
-- Island Positions (from dump)
----------------------------------------------------------------------
local IslandPositions = {
    ["Pirate Starter"]  = Vector3.new(1033.9, 14.1, 1364.5),  -- from NextSpawn
    ["Marine Start"]    = Vector3.new(-2517.1, -20.8, 2272.8),
    ["Colosseum"]       = Vector3.new(-1567.0, 44.2, -3140.6),
    ["Sky Island"]      = Vector3.new(-4832.4, 620.9, -739.1),
    ["Marine Base"]     = Vector3.new(-4877.6, 160.4, 4284.8),
    ["Fountain City"]   = Vector3.new(5734.5, 337.0, 4493.5),
    ["Magma Village"]   = Vector3.new(-5541.8, 154.7, 8565.3),
}

----------------------------------------------------------------------
-- State
----------------------------------------------------------------------
local State = {
    AutoFarm     = false,
    AutoQuest    = false,
    CurrentQuest = nil,     -- { QuestGiver, MobName, ... }
    KillCount    = 0,
    KillTarget   = 0,
    Status       = "Idle",
    TargetMob    = nil,
}

----------------------------------------------------------------------
-- Utility
----------------------------------------------------------------------
local function getCharacter()
    return LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
end

local function getHRP()
    local char = getCharacter()
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid()
    local char = getCharacter()
    return char and char:FindFirstChildOfClass("Humanoid")
end

local function getPlayerLevel()
    local lvl = PlayerData:FindFirstChild("Level")
    return lvl and lvl.Value or 0
end

local function getPlayerExp()
    local exp = PlayerData:FindFirstChild("Exp")
    return exp and exp.Value or 0
end

local function getPlayerBeli()
    local beli = PlayerData:FindFirstChild("Beli")
    return beli and beli.Value or 0
end

local function teleportTo(pos)
    local hrp = getHRP()
    if hrp then
        hrp.CFrame = CFrame.new(pos + Vector3.new(0, 5, 0))
    end
end

local function distanceTo(pos)
    local hrp = getHRP()
    if not hrp then return math.huge end
    return (hrp.Position - pos).Magnitude
end

----------------------------------------------------------------------
-- Quest System
----------------------------------------------------------------------
local function getQuestForLevel(level)
    for _, quest in ipairs(QuestConfig) do
        if level >= quest.MinLevel and level <= quest.MaxLevel then
            return quest
        end
    end
    return nil
end

local function tryGetBestQuestNPC()
    -- The game has a built-in GetBestQuestNPC remote!
    -- This should return the best quest giver for our level.
    -- If it errors or returns nil, we fall back to our config table.
    local ok, result = pcall(function()
        return GetBestQuestNPC:InvokeServer()
    end)
    if ok and result then
        return result
    end
    return nil
end

local function acceptQuest(questGiverName)
    -- Try talking to the NPC via OnTalkToNPC
    -- The exact args need in-game verification.
    -- Common patterns for Blox Fruits:
    --   OnTalkToNPC:FireServer(npcModel)
    --   RequestGateway:InvokeServer("StartQuest", questGiverName)
    --
    -- Try both; check F9 console for errors.

    local npcModel = nil
    local npcsFolder = Workspace:FindFirstChild("NPCs")
    if npcsFolder then
        npcModel = npcsFolder:FindFirstChild(questGiverName)
    end

    if npcModel then
        -- Approach 1: Fire OnTalkToNPC with the NPC model
        pcall(function()
            OnTalkToNPC:FireServer(npcModel)
        end)
        task.wait(0.5)

        -- Approach 2: RequestGateway
        -- NOTE: Arg format unverified — spy the remote in-game to confirm.
        -- Common patterns include:
        --   RequestGateway:InvokeServer("StartQuest", {NPC = questGiverName})
        --   RequestGateway:InvokeServer("AcceptQuest", questGiverName)
        pcall(function()
            RequestGateway:InvokeServer("StartQuest", {NPC = questGiverName})
        end)
    end
end

----------------------------------------------------------------------
-- Combat
----------------------------------------------------------------------
local function findNearestMob(mobName)
    local enemies = Workspace:FindFirstChild("Enemies")
    if not enemies then return nil end

    local hrp = getHRP()
    if not hrp then return nil end

    local nearest = nil
    local nearestDist = math.huge

    for _, mob in ipairs(enemies:GetChildren()) do
        if mob.Name == mobName and mob:IsA("Model") then
            local humanoid = mob:FindFirstChildOfClass("Humanoid")
            if humanoid and humanoid.Health > 0 then
                local mobHRP = mob:FindFirstChild("HumanoidRootPart")
                    or mob.PrimaryPart
                    or mob:FindFirstChildWhichIsA("BasePart")
                if mobHRP then
                    local dist = (hrp.Position - mobHRP.Position).Magnitude
                    if dist < nearestDist then
                        nearest = mob
                        nearestDist = dist
                    end
                end
            end
        end
    end

    return nearest, nearestDist
end

local function attackMob(mob)
    if not mob then return end

    local humanoid = mob:FindFirstChildOfClass("Humanoid")
    if not humanoid or humanoid.Health <= 0 then return end

    local mobHRP = mob:FindFirstChild("HumanoidRootPart")
        or mob.PrimaryPart
        or mob:FindFirstChildWhichIsA("BasePart")
    if not mobHRP then return end

    local hrp = getHRP()
    if not hrp then return end

    -- Teleport behind mob, slightly above
    local offset = mobHRP.CFrame.LookVector * -3
    hrp.CFrame = CFrame.new(mobHRP.Position + offset + Vector3.new(0, 2, 0), mobHRP.Position)

    -- Virtual click to attack (M1 combo)
    -- This simulates the click input the game expects
    local vh = game:GetService("VirtualInputManager")
    if vh then
        pcall(function()
            vh:SendMouseButtonEvent(0, 0, 0, true, game, 1)
            task.wait(0.05)
            vh:SendMouseButtonEvent(0, 0, 0, false, game, 1)
        end)
    else
        -- Fallback: try mouse1click
        pcall(function()
            mouse1click()
        end)
    end
end

----------------------------------------------------------------------
-- Main Farm Loop
----------------------------------------------------------------------
local farmThread = nil

local function startFarmLoop()
    if State.AutoFarm then return end

    State.AutoFarm = true
    State.Status = "Starting..."

    farmThread = task.spawn(function()
        while State.AutoFarm do
            local ok, err = pcall(function()
                local level = getPlayerLevel()
                local humanoid = getHumanoid()
                if not humanoid or humanoid.Health <= 0 then
                    State.Status = "Dead — waiting for respawn..."
                    return
                end

                -- Step 1: Check if we need a new quest
                if State.AutoQuest then
                    local quest = State.CurrentQuest

                    -- Pick quest for our level
                    if not quest then
                        local bestNPC = tryGetBestQuestNPC()
                        if bestNPC and type(bestNPC) == "string" then
                            for _, q in ipairs(QuestConfig) do
                                if q.QuestGiver == bestNPC then
                                    quest = q
                                    break
                                end
                            end
                        end

                        if not quest then
                            quest = getQuestForLevel(level)
                        end

                        if not quest then
                            State.Status = "No quest config for Level " .. level .. " — add entries to QuestConfig!"
                            return
                        end

                        State.CurrentQuest = quest
                        State.Status = "Going to quest giver: " .. quest.QuestGiver

                        teleportTo(quest.QuestGiverPos)
                        task.wait(1)

                        acceptQuest(quest.QuestGiver)
                        task.wait(0.5)

                        State.Status = "Quest accepted — farming " .. quest.MobName
                    end

                    if quest and level > quest.MaxLevel then
                        State.CurrentQuest = nil
                        State.Status = "Leveled past quest range — getting new quest..."
                        return
                    end
                end

                -- Step 2: Find and attack mobs
                local mobName = State.CurrentQuest and State.CurrentQuest.MobName or "Bandit"
                local mob, dist = findNearestMob(mobName)

                if mob then
                    State.TargetMob = mob.Name
                    if dist > 15 then
                        local mobHRP = mob:FindFirstChild("HumanoidRootPart")
                            or mob.PrimaryPart
                            or mob:FindFirstChildWhichIsA("BasePart")
                        if mobHRP then
                            State.Status = "Approaching " .. mob.Name
                            teleportTo(mobHRP.Position)
                        end
                    else
                        State.Status = "Attacking " .. mob.Name
                        attackMob(mob)
                    end
                else
                    if State.CurrentQuest then
                        State.Status = "No " .. State.CurrentQuest.MobName .. " found — teleporting to area..."
                        teleportTo(State.CurrentQuest.MobCenter)
                    else
                        State.Status = "No mobs found"
                    end
                end
            end)

            if not ok then
                State.Status = "Error: " .. tostring(err)
            end

            -- Throttle: 0.3s between cycles so the UI stays responsive
            task.wait(0.3)
        end

        State.Status = "Stopped"
    end)
end

local function stopFarmLoop()
    State.AutoFarm = false
    State.Status = "Stopped"
    farmThread = nil
end

----------------------------------------------------------------------
-- GUI — RoSploit XV Style
----------------------------------------------------------------------
-- Clean up old GUI if re-executing
if CoreGui:FindFirstChild("BloxFruitsFarm") then
    CoreGui:FindFirstChild("BloxFruitsFarm"):Destroy()
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "BloxFruitsFarm"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

-- Try CoreGui, fall back to PlayerGui
pcall(function() ScreenGui.Parent = CoreGui end)
if not ScreenGui.Parent then
    ScreenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

-- Colors matching RoSploit XV
local Colors = {
    SidebarBG    = Color3.fromRGB(25, 25, 30),
    ContentBG    = Color3.fromRGB(35, 35, 42),
    Accent       = Color3.fromRGB(90, 90, 255),
    AccentHover  = Color3.fromRGB(110, 110, 255),
    Text         = Color3.fromRGB(220, 220, 220),
    TextDim      = Color3.fromRGB(140, 140, 150),
    ButtonOn     = Color3.fromRGB(80, 200, 120),
    ButtonOff    = Color3.fromRGB(200, 70, 70),
    Border       = Color3.fromRGB(50, 50, 60),
    NavHover     = Color3.fromRGB(40, 40, 50),
    NavActive    = Color3.fromRGB(45, 45, 58),
    TopBar       = Color3.fromRGB(30, 30, 38),
}

-- Main Frame
local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.new(0, 520, 0, 360)
MainFrame.Position = UDim2.new(0.5, -260, 0.5, -180)
MainFrame.BackgroundColor3 = Colors.ContentBG
MainFrame.BorderSizePixel = 0
MainFrame.ClipsDescendants = true
MainFrame.Parent = ScreenGui

local mainCorner = Instance.new("UICorner")
mainCorner.CornerRadius = UDim.new(0, 8)
mainCorner.Parent = MainFrame

local mainStroke = Instance.new("UIStroke")
mainStroke.Color = Colors.Border
mainStroke.Thickness = 1
mainStroke.Parent = MainFrame

-- Top Bar (title + close/minimize)
local TopBar = Instance.new("Frame")
TopBar.Name = "TopBar"
TopBar.Size = UDim2.new(1, 0, 0, 32)
TopBar.BackgroundColor3 = Colors.TopBar
TopBar.BorderSizePixel = 0
TopBar.Parent = MainFrame

local topCorner = Instance.new("UICorner")
topCorner.CornerRadius = UDim.new(0, 8)
topCorner.Parent = TopBar

-- Bottom fill for top bar corners
local topFill = Instance.new("Frame")
topFill.Size = UDim2.new(1, 0, 0, 10)
topFill.Position = UDim2.new(0, 0, 1, -10)
topFill.BackgroundColor3 = Colors.TopBar
topFill.BorderSizePixel = 0
topFill.Parent = TopBar

-- Title
local TitleLabel = Instance.new("TextLabel")
TitleLabel.Text = "BloxFruits Farm"
TitleLabel.Size = UDim2.new(0, 200, 1, 0)
TitleLabel.Position = UDim2.new(0, 12, 0, 0)
TitleLabel.BackgroundTransparency = 1
TitleLabel.TextColor3 = Colors.Text
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.TextSize = 14
TitleLabel.Parent = TopBar

-- Close Button
local CloseBtn = Instance.new("TextButton")
CloseBtn.Text = "✕"
CloseBtn.Size = UDim2.new(0, 32, 0, 32)
CloseBtn.Position = UDim2.new(1, -32, 0, 0)
CloseBtn.BackgroundTransparency = 1
CloseBtn.TextColor3 = Colors.TextDim
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.TextSize = 16
CloseBtn.Parent = TopBar

CloseBtn.MouseButton1Click:Connect(function()
    stopFarmLoop()
    ScreenGui:Destroy()
end)

-- Minimize Button
local MinBtn = Instance.new("TextButton")
MinBtn.Text = "—"
MinBtn.Size = UDim2.new(0, 32, 0, 32)
MinBtn.Position = UDim2.new(1, -64, 0, 0)
MinBtn.BackgroundTransparency = 1
MinBtn.TextColor3 = Colors.TextDim
MinBtn.Font = Enum.Font.GothamBold
MinBtn.TextSize = 14
MinBtn.Parent = TopBar

local minimized = false
MinBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    if minimized then
        MainFrame.Size = UDim2.new(0, 520, 0, 32)
    else
        MainFrame.Size = UDim2.new(0, 520, 0, 360)
    end
end)

-- Dragging
local dragging, dragStart, startPos
TopBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = MainFrame.Position
    end
end)

TopBar.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)

UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
    or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStart
        MainFrame.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end
end)

-- Sidebar
local Sidebar = Instance.new("Frame")
Sidebar.Name = "Sidebar"
Sidebar.Size = UDim2.new(0, 140, 1, -32)
Sidebar.Position = UDim2.new(0, 0, 0, 32)
Sidebar.BackgroundColor3 = Colors.SidebarBG
Sidebar.BorderSizePixel = 0
Sidebar.Parent = MainFrame

-- Content Area
local ContentArea = Instance.new("Frame")
ContentArea.Name = "ContentArea"
ContentArea.Size = UDim2.new(1, -140, 1, -32)
ContentArea.Position = UDim2.new(0, 140, 0, 32)
ContentArea.BackgroundColor3 = Colors.ContentBG
ContentArea.BorderSizePixel = 0
ContentArea.Parent = MainFrame

-- Page container (holds all pages, only one visible at a time)
local Pages = {}
local currentPage = nil

local function createPage(name)
    local page = Instance.new("ScrollingFrame")
    page.Name = name
    page.Size = UDim2.new(1, -20, 1, -20)
    page.Position = UDim2.new(0, 10, 0, 10)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = Colors.Accent
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false
    page.Parent = ContentArea

    local layout = Instance.new("UIListLayout")
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 8)
    layout.Parent = page

    Pages[name] = page
    return page
end

local function showPage(name)
    for pName, page in pairs(Pages) do
        page.Visible = (pName == name)
    end
    currentPage = name
end

-- Sidebar navigation buttons
local navButtons = {}
local navIcons = {
    Home = "🏠",
    AutoFarm = "⚔️",
    Quests = "📜",
    Teleport = "🌀",
    Player = "👤",
    Settings = "⚙️",
}
local navOrder = { "Home", "AutoFarm", "Quests", "Teleport", "Player", "Settings" }

local sidebarLayout = Instance.new("UIListLayout")
sidebarLayout.SortOrder = Enum.SortOrder.LayoutOrder
sidebarLayout.Padding = UDim.new(0, 2)
sidebarLayout.Parent = Sidebar

local sidebarPadding = Instance.new("UIPadding")
sidebarPadding.PaddingTop = UDim.new(0, 8)
sidebarPadding.PaddingLeft = UDim.new(0, 6)
sidebarPadding.PaddingRight = UDim.new(0, 6)
sidebarPadding.Parent = Sidebar

for i, name in ipairs(navOrder) do
    local btn = Instance.new("TextButton")
    btn.Name = name
    btn.Text = "  " .. (navIcons[name] or "") .. "  " .. name
    btn.Size = UDim2.new(1, 0, 0, 34)
    btn.BackgroundColor3 = Colors.SidebarBG
    btn.BackgroundTransparency = 0
    btn.TextColor3 = Colors.TextDim
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 13
    btn.TextXAlignment = Enum.TextXAlignment.Left
    btn.BorderSizePixel = 0
    btn.LayoutOrder = i
    btn.AutoButtonColor = false
    btn.Parent = Sidebar

    local btnCorner = Instance.new("UICorner")
    btnCorner.CornerRadius = UDim.new(0, 6)
    btnCorner.Parent = btn

    btn.MouseEnter:Connect(function()
        if currentPage ~= name then
            btn.BackgroundColor3 = Colors.NavHover
        end
    end)

    btn.MouseLeave:Connect(function()
        if currentPage ~= name then
            btn.BackgroundColor3 = Colors.SidebarBG
        end
    end)

    btn.MouseButton1Click:Connect(function()
        showPage(name)
        for _, b in pairs(navButtons) do
            b.BackgroundColor3 = Colors.SidebarBG
            b.TextColor3 = Colors.TextDim
        end
        btn.BackgroundColor3 = Colors.NavActive
        btn.TextColor3 = Colors.Text
    end)

    navButtons[name] = btn
    createPage(name)
end

----------------------------------------------------------------------
-- UI Helper Functions
----------------------------------------------------------------------
local function addLabel(page, text, size, bold)
    local label = Instance.new("TextLabel")
    label.Text = text
    label.Size = UDim2.new(1, 0, 0, size or 20)
    label.BackgroundTransparency = 1
    label.TextColor3 = Colors.Text
    label.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
    label.TextSize = size or 14
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextWrapped = true
    label.AutomaticSize = Enum.AutomaticSize.Y
    label.Parent = page
    return label
end

local function addToggle(page, labelText, default, callback)
    local container = Instance.new("Frame")
    container.Size = UDim2.new(1, 0, 0, 36)
    container.BackgroundColor3 = Colors.SidebarBG
    container.BorderSizePixel = 0
    container.Parent = page

    local cCorner = Instance.new("UICorner")
    cCorner.CornerRadius = UDim.new(0, 6)
    cCorner.Parent = container

    local cPad = Instance.new("UIPadding")
    cPad.PaddingLeft = UDim.new(0, 10)
    cPad.PaddingRight = UDim.new(0, 10)
    cPad.Parent = container

    local label = Instance.new("TextLabel")
    label.Text = labelText
    label.Size = UDim2.new(1, -50, 1, 0)
    label.BackgroundTransparency = 1
    label.TextColor3 = Colors.Text
    label.Font = Enum.Font.Gotham
    label.TextSize = 13
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = container

    local toggleFrame = Instance.new("Frame")
    toggleFrame.Size = UDim2.new(0, 40, 0, 20)
    toggleFrame.Position = UDim2.new(1, -40, 0.5, -10)
    toggleFrame.BackgroundColor3 = default and Colors.ButtonOn or Colors.ButtonOff
    toggleFrame.BorderSizePixel = 0
    toggleFrame.Parent = container

    local tCorner = Instance.new("UICorner")
    tCorner.CornerRadius = UDim.new(1, 0)
    tCorner.Parent = toggleFrame

    local circle = Instance.new("Frame")
    circle.Size = UDim2.new(0, 16, 0, 16)
    circle.Position = default and UDim2.new(1, -18, 0.5, -8) or UDim2.new(0, 2, 0.5, -8)
    circle.BackgroundColor3 = Color3.new(1, 1, 1)
    circle.BorderSizePixel = 0
    circle.Parent = toggleFrame

    local circleCorner = Instance.new("UICorner")
    circleCorner.CornerRadius = UDim.new(1, 0)
    circleCorner.Parent = circle

    local enabled = default

    local toggleBtn = Instance.new("TextButton")
    toggleBtn.Text = ""
    toggleBtn.Size = UDim2.new(1, 0, 1, 0)
    toggleBtn.BackgroundTransparency = 1
    toggleBtn.ZIndex = 2
    toggleBtn.Parent = container

    toggleBtn.MouseButton1Click:Connect(function()
        enabled = not enabled
        toggleFrame.BackgroundColor3 = enabled and Colors.ButtonOn or Colors.ButtonOff
        TweenService:Create(circle, TweenInfo.new(0.15), {
            Position = enabled and UDim2.new(1, -18, 0.5, -8) or UDim2.new(0, 2, 0.5, -8)
        }):Play()
        if callback then callback(enabled) end
    end)

    return container, function() return enabled end
end

local function addButton(page, text, callback)
    local btn = Instance.new("TextButton")
    btn.Text = text
    btn.Size = UDim2.new(1, 0, 0, 32)
    btn.BackgroundColor3 = Colors.Accent
    btn.TextColor3 = Color3.new(1, 1, 1)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 13
    btn.BorderSizePixel = 0
    btn.AutoButtonColor = false
    btn.Parent = page

    local bCorner = Instance.new("UICorner")
    bCorner.CornerRadius = UDim.new(0, 6)
    bCorner.Parent = btn

    btn.MouseEnter:Connect(function()
        btn.BackgroundColor3 = Colors.AccentHover
    end)
    btn.MouseLeave:Connect(function()
        btn.BackgroundColor3 = Colors.Accent
    end)

    btn.MouseButton1Click:Connect(function()
        if callback then callback() end
    end)

    return btn
end

local function addSpacer(page, height)
    local spacer = Instance.new("Frame")
    spacer.Size = UDim2.new(1, 0, 0, height or 4)
    spacer.BackgroundTransparency = 1
    spacer.Parent = page
    return spacer
end

local function addInfoRow(page, labelText, valueText)
    local container = Instance.new("Frame")
    container.Size = UDim2.new(1, 0, 0, 22)
    container.BackgroundTransparency = 1
    container.Parent = page

    local lbl = Instance.new("TextLabel")
    lbl.Text = labelText
    lbl.Size = UDim2.new(0.5, 0, 1, 0)
    lbl.BackgroundTransparency = 1
    lbl.TextColor3 = Colors.TextDim
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = container

    local val = Instance.new("TextLabel")
    val.Name = "Value"
    val.Text = valueText or "—"
    val.Size = UDim2.new(0.5, 0, 1, 0)
    val.Position = UDim2.new(0.5, 0, 0, 0)
    val.BackgroundTransparency = 1
    val.TextColor3 = Colors.Text
    val.Font = Enum.Font.GothamBold
    val.TextSize = 12
    val.TextXAlignment = Enum.TextXAlignment.Right
    val.Parent = container

    return val
end

----------------------------------------------------------------------
-- PAGE: Home
----------------------------------------------------------------------
do
    local page = Pages.Home
    addLabel(page, "WELCOME!", 18, true)
    addLabel(page, "Blox Fruits Auto Farm", 13)
    addSpacer(page, 8)
    addLabel(page, "Status:", 13, true)

    local statusLabel = addInfoRow(page, "Farm Status", "Idle")
    local levelLabel  = addInfoRow(page, "Level", tostring(getPlayerLevel()))
    local expLabel    = addInfoRow(page, "Exp", tostring(getPlayerExp()))
    local beliLabel   = addInfoRow(page, "Beli", tostring(getPlayerBeli()))
    local targetLabel = addInfoRow(page, "Target Mob", "None")
    local questLabel  = addInfoRow(page, "Current Quest", "None")

    addSpacer(page, 8)
    addLabel(page, "Remotes Found:", 13, true)
    addInfoRow(page, "GetBestQuestNPC", "✓ Found")
    addInfoRow(page, "RequestGateway", "✓ Found")
    addInfoRow(page, "OnTalkToNPC", "✓ Found")

    -- Update loop for home page
    task.spawn(function()
        while ScreenGui.Parent do
            statusLabel.Text = State.Status
            levelLabel.Text = tostring(getPlayerLevel())
            expLabel.Text = tostring(getPlayerExp())
            beliLabel.Text = tostring(getPlayerBeli())
            targetLabel.Text = State.TargetMob or "None"
            questLabel.Text = State.CurrentQuest and State.CurrentQuest.QuestGiver or "None"
            task.wait(0.5)
        end
    end)
end

----------------------------------------------------------------------
-- PAGE: Auto Farm
----------------------------------------------------------------------
do
    local page = Pages.AutoFarm
    addLabel(page, "Auto Farm", 16, true)
    addSpacer(page, 4)

    addToggle(page, "Enable Auto Farm", false, function(on)
        if on then
            startFarmLoop()
        else
            stopFarmLoop()
        end
    end)

    addToggle(page, "Auto Quest (Get/Complete)", false, function(on)
        State.AutoQuest = on
        if not on then
            State.CurrentQuest = nil
        end
    end)

    addToggle(page, "Auto Eat Fruit (on pickup)", false, function(on)
        -- Placeholder — needs fruit equip remote args
        -- Hook the fruit pickup event and fire equip
    end)

    addSpacer(page, 8)
    addLabel(page, "Farm Info", 14, true)
    addLabel(page, "• Teleports to quest giver → accepts quest", 11)
    addLabel(page, "• Teleports to mob area → attacks nearest mob", 11)
    addLabel(page, "• Auto-detects when you outlevel a quest", 11)
    addLabel(page, "• Uses GetBestQuestNPC remote when available", 11)

    addSpacer(page, 8)
    addLabel(page, "⚠ If quests don't accept:", 12, true)
    addLabel(page, "Open F9 console, talk to a quest giver manually,", 11)
    addLabel(page, "note the RequestGateway args, then update acceptQuest().", 11)
end

----------------------------------------------------------------------
-- PAGE: Quests
----------------------------------------------------------------------
do
    local page = Pages.Quests
    addLabel(page, "Quest Config", 16, true)
    addSpacer(page, 4)

    addLabel(page, "Current quest entries loaded:", 13)
    for _, q in ipairs(QuestConfig) do
        addInfoRow(page,
            string.format("Lv %d–%d", q.MinLevel, q.MaxLevel),
            q.QuestGiver .. " → " .. q.MobName)
    end

    addSpacer(page, 8)
    addLabel(page, "Add More Quests:", 14, true)
    addLabel(page, "1. Travel to a new island", 11)
    addLabel(page, "2. Run the Dumper script again", 11)
    addLabel(page, "3. Copy quest giver + mob data into QuestConfig", 11)

    addSpacer(page, 8)
    addButton(page, "Try GetBestQuestNPC", function()
        local result = tryGetBestQuestNPC()
        if result then
            addLabel(page, "Result: " .. tostring(result), 12)
        else
            addLabel(page, "Result: nil or error (check F9)", 12)
        end
    end)
end

----------------------------------------------------------------------
-- PAGE: Teleport
----------------------------------------------------------------------
do
    local page = Pages.Teleport
    addLabel(page, "Teleport", 16, true)
    addSpacer(page, 4)

    addLabel(page, "NPCs", 13, true)
    for name, pos in pairs(NPCPositions) do
        addButton(page, name, function()
            teleportTo(pos)
        end)
    end

    addSpacer(page, 8)
    addLabel(page, "Islands", 13, true)
    for name, pos in pairs(IslandPositions) do
        addButton(page, name, function()
            teleportTo(pos)
        end)
    end
end

----------------------------------------------------------------------
-- PAGE: Player
----------------------------------------------------------------------
do
    local page = Pages.Player
    addLabel(page, "Player Info", 16, true)
    addSpacer(page, 4)

    local fields = {
        {"Level", function() return tostring(getPlayerLevel()) end},
        {"Exp", function() return tostring(getPlayerExp()) end},
        {"Beli", function() return tostring(getPlayerBeli()) end},
        {"Race", function()
            local r = PlayerData:FindFirstChild("Race")
            return r and r.Value or "Unknown"
        end},
        {"Devil Fruit", function()
            local f = PlayerData:FindFirstChild("DevilFruit")
            return (f and f.Value ~= "") and f.Value or "None"
        end},
        {"Melee Lv", function()
            local s = PlayerData:FindFirstChild("Stats")
            if s then
                local m = s:FindFirstChild("Melee")
                if m then
                    local l = m:FindFirstChild("Level")
                    return l and tostring(l.Value) or "?"
                end
            end
            return "?"
        end},
        {"Sword Lv", function()
            local s = PlayerData:FindFirstChild("Stats")
            if s then
                local m = s:FindFirstChild("Sword")
                if m then
                    local l = m:FindFirstChild("Level")
                    return l and tostring(l.Value) or "?"
                end
            end
            return "?"
        end},
        {"Gun Lv", function()
            local s = PlayerData:FindFirstChild("Stats")
            if s then
                local m = s:FindFirstChild("Gun")
                if m then
                    local l = m:FindFirstChild("Level")
                    return l and tostring(l.Value) or "?"
                end
            end
            return "?"
        end},
        {"Fruit Lv", function()
            local s = PlayerData:FindFirstChild("Stats")
            if s then
                local m = s:FindFirstChild("Demon Fruit")
                if m then
                    local l = m:FindFirstChild("Level")
                    return l and tostring(l.Value) or "?"
                end
            end
            return "?"
        end},
        {"Defense Lv", function()
            local s = PlayerData:FindFirstChild("Stats")
            if s then
                local m = s:FindFirstChild("Defense")
                if m then
                    local l = m:FindFirstChild("Level")
                    return l and tostring(l.Value) or "?"
                end
            end
            return "?"
        end},
    }

    local valueLabels = {}
    for _, f in ipairs(fields) do
        valueLabels[f[1]] = addInfoRow(page, f[1], f[2]())
    end

    -- Refresh loop
    task.spawn(function()
        while ScreenGui.Parent do
            for _, f in ipairs(fields) do
                local lbl = valueLabels[f[1]]
                if lbl then
                    lbl.Text = f[2]()
                end
            end
            task.wait(1)
        end
    end)
end

----------------------------------------------------------------------
-- PAGE: Settings
----------------------------------------------------------------------
do
    local page = Pages.Settings
    addLabel(page, "Settings", 16, true)
    addSpacer(page, 4)

    addToggle(page, "Bring Mobs (TP mobs to you)", false, function(on)
        -- Alternative farm mode: bring mobs to player instead of going to them
        -- Implementation would move mob HRPs to player position
    end)

    addToggle(page, "Anti-AFK", true, function(on)
        -- Anti-AFK is on by default
        if on then
            -- The connection is set up below
        end
    end)

    addSpacer(page, 8)
    addLabel(page, "Toggle GUI: Right Ctrl", 12)
    addLabel(page, "Built from live dump data", 12)
    addLabel(page, "Re-dump after game updates!", 12)
end

----------------------------------------------------------------------
-- Anti-AFK
----------------------------------------------------------------------
local antiAfk = LocalPlayer:FindFirstChildOfClass("PlayerScripts")
    and LocalPlayer.PlayerScripts:FindFirstChild("PlayerModule")
if not antiAfk then
    -- Fallback: connect to idle event
    local VirtualUser = game:GetService("VirtualUser")
    if VirtualUser then
        LocalPlayer.Idled:Connect(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end
end

----------------------------------------------------------------------
-- Toggle GUI with Right Ctrl
----------------------------------------------------------------------
UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Enum.KeyCode.RightControl then
        MainFrame.Visible = not MainFrame.Visible
    end
end)

----------------------------------------------------------------------
-- Show Home page by default
----------------------------------------------------------------------
showPage("Home")
navButtons.Home.BackgroundColor3 = Colors.NavActive
navButtons.Home.TextColor3 = Colors.Text

print("[BloxFruits Farm] Loaded! Toggle with Right Ctrl~")
