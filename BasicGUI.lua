--[[
	FPVPE Official Component: BasicGUI
	Provides essential UI elements for PVP games
	
	Includes:
	- HUD (health, ammo, timer)
	- Kill Feed
	- Scoreboard
	- Round Status
	- Death Screen
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local BasicGUI = {
	Name = "BasicGUI",
	Version = "1.0.0",
	Type = "UI",
	Dependencies = {},
	
	-- UI References
	ScreenGui = nil,
	HUD = nil,
	KillFeed = nil,
	Scoreboard = nil,
	RoundStatus = nil,
	DeathScreen = nil,
}

-- ============================================================================
-- INITIALIZATION
-- ============================================================================

function BasicGUI:Initialize(config)
	print("[BasicGUI] Initializing...")
	
	self.config = config or {}
	self.config.ShowHealth = self.config.ShowHealth ~= false -- default true
	self.config.ShowAmmo = self.config.ShowAmmo ~= false
	self.config.ShowTimer = self.config.ShowTimer ~= false
	self.config.KillFeedDuration = self.config.KillFeedDuration or 5
	self.config.MaxKillFeedItems = self.config.MaxKillFeedItems or 5
	
	-- Subscribe to events
	local EventBus = require(game.ReplicatedStorage.FPVPE_Core).EventBus
	
	EventBus:Subscribe("PlayerKilled", function(killer, victim, weapon)
		self:AddKillFeedEntry(killer, victim, weapon)
	end)
	
	EventBus:Subscribe("RoundStarting", function(roundNumber, countdown)
		self:ShowRoundStatus("Round " .. roundNumber .. " starting in " .. math.ceil(countdown) .. "...", Color3.fromRGB(255, 255, 0))
	end)
	
	EventBus:Subscribe("RoundStarted", function(roundNumber)
		self:ShowRoundStatus("FIGHT!", Color3.fromRGB(0, 255, 0))
		task.wait(2)
		self:HideRoundStatus()
	end)
	
	EventBus:Subscribe("RoundEnded", function(reason, winner)
		local message = winner and (winner .. " Team Wins!") or "Round Over!"
		self:ShowRoundStatus(message, Color3.fromRGB(255, 215, 0))
	end)
	
	EventBus:Subscribe("RoundUpdate", function(timeRemaining)
		self:UpdateTimer(timeRemaining)
	end)
end

function BasicGUI:Start()
	print("[BasicGUI] Starting...")
end

function BasicGUI:OnPlayerAdded(player)
	-- Wait for player character
	player.CharacterAdded:Connect(function(character)
		self:CreatePlayerGUI(player)
	end)
	
	if player.Character then
		self:CreatePlayerGUI(player)
	end
end

-- ============================================================================
-- GUI CREATION
-- ============================================================================

function BasicGUI:CreatePlayerGUI(player)
	-- Remove existing GUI if any
	local existingGui = player.PlayerGui:FindFirstChild("FPVPE_GUI")
	if existingGui then
		existingGui:Destroy()
	end
	
	-- Create main ScreenGui
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "FPVPE_GUI"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	
	-- Create all UI elements
	self:CreateHUD(screenGui, player)
	self:CreateKillFeed(screenGui)
	self:CreateScoreboard(screenGui, player)
	self:CreateRoundStatus(screenGui)
	self:CreateDeathScreen(screenGui, player)
	
	screenGui.Parent = player.PlayerGui
	self.ScreenGui = screenGui
	
	-- Setup input for scoreboard toggle
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then return end
		if input.KeyCode == Enum.KeyCode.Tab then
			self:ToggleScoreboard()
		end
	end)
	
	UserInputService.InputEnded:Connect(function(input, gameProcessed)
		if input.KeyCode == Enum.KeyCode.Tab then
			self:ToggleScoreboard()
		end
	end)
end

-- ============================================================================
-- HUD (Health, Ammo, Timer)
-- ============================================================================

function BasicGUI:CreateHUD(parent, player)
	local hudFrame = Instance.new("Frame")
	hudFrame.Name = "HUD"
	hudFrame.Size = UDim2.new(1, 0, 1, 0)
	hudFrame.BackgroundTransparency = 1
	hudFrame.Parent = parent
	
	-- Health Bar
	if self.config.ShowHealth then
		local healthBg = Instance.new("Frame")
		healthBg.Name = "HealthBg"
		healthBg.Position = UDim2.new(0.02, 0, 0.9, 0)
		healthBg.Size = UDim2.new(0.2, 0, 0.04, 0)
		healthBg.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
		healthBg.BorderSizePixel = 2
		healthBg.BorderColor3 = Color3.fromRGB(0, 0, 0)
		healthBg.Parent = hudFrame
		
		local healthBar = Instance.new("Frame")
		healthBar.Name = "HealthBar"
		healthBar.Size = UDim2.new(1, 0, 1, 0)
		healthBar.BackgroundColor3 = Color3.fromRGB(0, 255, 0)
		healthBar.BorderSizePixel = 0
		healthBar.Parent = healthBg
		
		local healthText = Instance.new("TextLabel")
		healthText.Name = "HealthText"
		healthText.Size = UDim2.new(1, 0, 1, 0)
		healthText.BackgroundTransparency = 1
		healthText.Font = Enum.Font.GothamBold
		healthText.TextSize = 18
		healthText.TextColor3 = Color3.fromRGB(255, 255, 255)
		healthText.Text = "100"
		healthText.TextStrokeTransparency = 0.5
		healthText.Parent = healthBg
		
		-- Update health
		local function updateHealth()
			local character = player.Character
			if character then
				local humanoid = character:FindFirstChild("Humanoid")
				if humanoid then
					local healthPercent = humanoid.Health / humanoid.MaxHealth
					healthBar.Size = UDim2.new(healthPercent, 0, 1, 0)
					healthText.Text = math.floor(humanoid.Health)
					
					-- Color based on health
					if healthPercent > 0.6 then
						healthBar.BackgroundColor3 = Color3.fromRGB(0, 255, 0)
					elseif healthPercent > 0.3 then
						healthBar.BackgroundColor3 = Color3.fromRGB(255, 165, 0)
					else
						healthBar.BackgroundColor3 = Color3.fromRGB(255, 0, 0)
					end
				end
			end
		end
		
		player.CharacterAdded:Connect(function(character)
			local humanoid = character:WaitForChild("Humanoid")
			humanoid.HealthChanged:Connect(updateHealth)
			updateHealth()
		end)
	end
	
	-- Ammo Display (placeholder - will be updated by weapon component)
	if self.config.ShowAmmo then
		local ammoText = Instance.new("TextLabel")
		ammoText.Name = "AmmoText"
		ammoText.Position = UDim2.new(0.9, 0, 0.85, 0)
		ammoText.Size = UDim2.new(0.08, 0, 0.1, 0)
		ammoText.BackgroundTransparency = 1
		ammoText.Font = Enum.Font.GothamBold
		ammoText.TextSize = 36
		ammoText.TextColor3 = Color3.fromRGB(255, 255, 255)
		ammoText.Text = "30 / 120"
		ammoText.TextStrokeTransparency = 0.5
		ammoText.TextXAlignment = Enum.TextXAlignment.Right
		ammoText.Parent = hudFrame
	end
	
	-- Timer
	if self.config.ShowTimer then
		local timerText = Instance.new("TextLabel")
		timerText.Name = "TimerText"
		timerText.Position = UDim2.new(0.45, 0, 0.02, 0)
		timerText.Size = UDim2.new(0.1, 0, 0.05, 0)
		timerText.BackgroundTransparency = 1
		timerText.Font = Enum.Font.GothamBold
		timerText.TextSize = 28
		timerText.TextColor3 = Color3.fromRGB(255, 255, 255)
		timerText.Text = "5:00"
		timerText.TextStrokeTransparency = 0.5
		timerText.Parent = hudFrame
	end
	
	self.HUD = hudFrame
end

function BasicGUI:UpdateTimer(timeRemaining)
	if not self.HUD then return end
	
	local timerText = self.HUD:FindFirstChild("TimerText")
	if timerText then
		local minutes = math.floor(timeRemaining / 60)
		local seconds = math.floor(timeRemaining % 60)
		timerText.Text = string.format("%d:%02d", minutes, seconds)
		
		-- Color warning when time is low
		if timeRemaining < 30 then
			timerText.TextColor3 = Color3.fromRGB(255, 0, 0)
		elseif timeRemaining < 60 then
			timerText.TextColor3 = Color3.fromRGB(255, 165, 0)
		else
			timerText.TextColor3 = Color3.fromRGB(255, 255, 255)
		end
	end
end

-- ============================================================================
-- KILL FEED
-- ============================================================================

function BasicGUI:CreateKillFeed(parent)
	local killFeed = Instance.new("Frame")
	killFeed.Name = "KillFeed"
	killFeed.Position = UDim2.new(0.75, 0, 0.1, 0)
	killFeed.Size = UDim2.new(0.23, 0, 0.4, 0)
	killFeed.BackgroundTransparency = 1
	killFeed.Parent = parent
	
	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 5)
	listLayout.Parent = killFeed
	
	self.KillFeed = killFeed
end

function BasicGUI:AddKillFeedEntry(killer, victim, weapon)
	if not self.KillFeed then return end
	
	-- Create kill entry
	local entry = Instance.new("Frame")
	entry.Size = UDim2.new(1, 0, 0, 30)
	entry.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	entry.BackgroundTransparency = 0.5
	entry.BorderSizePixel = 1
	entry.BorderColor3 = Color3.fromRGB(255, 255, 255)
	
	local killerName = Instance.new("TextLabel")
	killerName.Size = UDim2.new(0.4, 0, 1, 0)
	killerName.BackgroundTransparency = 1
	killerName.Font = Enum.Font.Gotham
	killerName.TextSize = 14
	killerName.TextColor3 = Color3.fromRGB(255, 255, 255)
	killerName.Text = killer and killer.Name or "???"
	killerName.TextXAlignment = Enum.TextXAlignment.Right
	killerName.TextStrokeTransparency = 0.5
	killerName.Parent = entry
	
	local weaponIcon = Instance.new("TextLabel")
	weaponIcon.Position = UDim2.new(0.4, 0, 0, 0)
	weaponIcon.Size = UDim2.new(0.2, 0, 1, 0)
	weaponIcon.BackgroundTransparency = 1
	weaponIcon.Font = Enum.Font.GothamBold
	weaponIcon.TextSize = 16
	weaponIcon.TextColor3 = Color3.fromRGB(255, 200, 0)
	weaponIcon.Text = weapon or "💀"
	weaponIcon.TextStrokeTransparency = 0.5
	weaponIcon.Parent = entry
	
	local victimName = Instance.new("TextLabel")
	victimName.Position = UDim2.new(0.6, 0, 0, 0)
	victimName.Size = UDim2.new(0.4, 0, 1, 0)
	victimName.BackgroundTransparency = 1
	victimName.Font = Enum.Font.Gotham
	victimName.TextSize = 14
	victimName.TextColor3 = Color3.fromRGB(200, 200, 200)
	victimName.Text = victim and victim.Name or "???"
	victimName.TextXAlignment = Enum.TextXAlignment.Left
	victimName.TextStrokeTransparency = 0.5
	victimName.Parent = entry
	
	entry.Parent = self.KillFeed
	
	-- Remove old entries if too many
	local children = self.KillFeed:GetChildren()
	local entryCount = 0
	for _, child in ipairs(children) do
		if child:IsA("Frame") then
			entryCount = entryCount + 1
		end
	end
	
	if entryCount > self.config.MaxKillFeedItems then
		for _, child in ipairs(children) do
			if child:IsA("Frame") then
				child:Destroy()
				break
			end
		end
	end
	
	-- Fade out and remove after duration
	task.delay(self.config.KillFeedDuration, function()
		if entry and entry.Parent then
			for i = 1, 10 do
				entry.BackgroundTransparency = 0.5 + (i * 0.05)
				task.wait(0.05)
			end
			entry:Destroy()
		end
	end)
end

-- ============================================================================
-- SCOREBOARD
-- ============================================================================

function BasicGUI:CreateScoreboard(parent, player)
	local scoreboard = Instance.new("Frame")
	scoreboard.Name = "Scoreboard"
	scoreboard.Position = UDim2.new(0.25, 0, 0.15, 0)
	scoreboard.Size = UDim2.new(0.5, 0, 0.7, 0)
	scoreboard.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	scoreboard.BackgroundTransparency = 0.1
	scoreboard.BorderSizePixel = 2
	scoreboard.BorderColor3 = Color3.fromRGB(255, 255, 255)
	scoreboard.Visible = false
	scoreboard.Parent = parent
	
	-- Title
	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0.1, 0)
	title.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	title.BackgroundTransparency = 0.3
	title.Font = Enum.Font.GothamBold
	title.TextSize = 24
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.Text = "SCOREBOARD"
	title.TextStrokeTransparency = 0.5
	title.Parent = scoreboard
	
	-- Team scores
	local redScore = Instance.new("TextLabel")
	redScore.Position = UDim2.new(0, 0, 0.12, 0)
	redScore.Size = UDim2.new(0.5, 0, 0.08, 0)
	redScore.BackgroundColor3 = Color3.fromRGB(139, 0, 0)
	redScore.Font = Enum.Font.GothamBold
	redScore.TextSize = 20
	redScore.TextColor3 = Color3.fromRGB(255, 255, 255)
	redScore.Text = "RED TEAM: 0"
	redScore.TextStrokeTransparency = 0.5
	redScore.Parent = scoreboard
	
	local blueScore = Instance.new("TextLabel")
	blueScore.Position = UDim2.new(0.5, 0, 0.12, 0)
	blueScore.Size = UDim2.new(0.5, 0, 0.08, 0)
	blueScore.BackgroundColor3 = Color3.fromRGB(0, 0, 139)
	blueScore.Font = Enum.Font.GothamBold
	blueScore.TextSize = 20
	blueScore.TextColor3 = Color3.fromRGB(255, 255, 255)
	blueScore.Text = "BLUE TEAM: 0"
	blueScore.TextStrokeTransparency = 0.5
	blueScore.Parent = scoreboard
	
	-- Player list
	local playerList = Instance.new("ScrollingFrame")
	playerList.Position = UDim2.new(0.05, 0, 0.22, 0)
	playerList.Size = UDim2.new(0.9, 0, 0.73, 0)
	playerList.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	playerList.BackgroundTransparency = 0.3
	playerList.BorderSizePixel = 0
	playerList.ScrollBarThickness = 6
	playerList.Parent = scoreboard
	
	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.Name
	listLayout.Padding = UDim.new(0, 2)
	listLayout.Parent = playerList
	
	self.Scoreboard = scoreboard
end

function BasicGUI:ToggleScoreboard()
	if self.Scoreboard then
		self.Scoreboard.Visible = not self.Scoreboard.Visible
	end
end

-- ============================================================================
-- ROUND STATUS
-- ============================================================================

function BasicGUI:CreateRoundStatus(parent)
	local roundStatus = Instance.new("Frame")
	roundStatus.Name = "RoundStatus"
	roundStatus.Position = UDim2.new(0.35, 0, 0.4, 0)
	roundStatus.Size = UDim2.new(0.3, 0, 0.1, 0)
	roundStatus.BackgroundTransparency = 1
	roundStatus.Visible = false
	roundStatus.Parent = parent
	
	local statusText = Instance.new("TextLabel")
	statusText.Size = UDim2.new(1, 0, 1, 0)
	statusText.BackgroundTransparency = 1
	statusText.Font = Enum.Font.GothamBold
	statusText.TextSize = 48
	statusText.TextColor3 = Color3.fromRGB(255, 255, 255)
	statusText.Text = ""
	statusText.TextStrokeTransparency = 0.3
	statusText.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	statusText.Parent = roundStatus
	
	self.RoundStatus = roundStatus
end

function BasicGUI:ShowRoundStatus(text, color)
	if not self.RoundStatus then return end
	
	local statusText = self.RoundStatus:FindFirstChild("TextLabel")
	if statusText then
		statusText.Text = text
		statusText.TextColor3 = color or Color3.fromRGB(255, 255, 255)
	end
	
	self.RoundStatus.Visible = true
end

function BasicGUI:HideRoundStatus()
	if self.RoundStatus then
		self.RoundStatus.Visible = false
	end
end

-- ============================================================================
-- DEATH SCREEN
-- ============================================================================

function BasicGUI:CreateDeathScreen(parent, player)
	local deathScreen = Instance.new("Frame")
	deathScreen.Name = "DeathScreen"
	deathScreen.Size = UDim2.new(1, 0, 1, 0)
	deathScreen.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	deathScreen.BackgroundTransparency = 0.7
	deathScreen.Visible = false
	deathScreen.Parent = parent
	
	local deathText = Instance.new("TextLabel")
	deathText.Position = UDim2.new(0.3, 0, 0.45, 0)
	deathText.Size = UDim2.new(0.4, 0, 0.1, 0)
	deathText.BackgroundTransparency = 1
	deathText.Font = Enum.Font.GothamBold
	deathText.TextSize = 48
	deathText.TextColor3 = Color3.fromRGB(255, 0, 0)
	deathText.Text = "YOU DIED"
	deathText.TextStrokeTransparency = 0.5
	deathText.Parent = deathScreen
	
	local respawnText = Instance.new("TextLabel")
	respawnText.Position = UDim2.new(0.3, 0, 0.55, 0)
	respawnText.Size = UDim2.new(0.4, 0, 0.05, 0)
	respawnText.BackgroundTransparency = 1
	respawnText.Font = Enum.Font.Gotham
	respawnText.TextSize = 20
	respawnText.TextColor3 = Color3.fromRGB(200, 200, 200)
	respawnText.Text = "Respawning in 5..."
	respawnText.Parent = deathScreen
	
	self.DeathScreen = deathScreen
	
	-- Monitor player health
	player.CharacterAdded:Connect(function(character)
		local humanoid = character:WaitForChild("Humanoid")
		
		humanoid.Died:Connect(function()
			self:ShowDeathScreen(player)
		end)
		
		-- Hide death screen when character spawns
		deathScreen.Visible = false
	end)
end

function BasicGUI:ShowDeathScreen(player)
	if not self.DeathScreen then return end
	
	self.DeathScreen.Visible = true
	
	-- Countdown
	local respawnText = self.DeathScreen:FindFirstChild("TextLabel").Parent:FindFirstChild("TextLabel", true)
	for i = 5, 1, -1 do
		if respawnText then
			respawnText.Text = "Respawning in " .. i .. "..."
		end
		task.wait(1)
	end
end

-- ============================================================================
-- UPDATE & CLEANUP
-- ============================================================================

function BasicGUI:Update(deltaTime)
	-- Any per-frame updates can go here
end

function BasicGUI:Cleanup()
	print("[BasicGUI] Cleaning up...")
	if self.ScreenGui then
		self.ScreenGui:Destroy()
	end
end

return BasicGUI
