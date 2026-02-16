--[[
	FPVPE Official Component: SpawnSystem
	Manages player spawning with team-based spawn points
	
	Features:
	- Team-based spawn points
	- Random spawn selection
	- Spawn queue management
	- Initial game spawn
	- Respawn handling
	- Spawn point validation (not occupied/not in combat)
	- Wave spawning (optional)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local SpawnSystem = {
	Name = "SpawnSystem",
	Version = "1.0.0",
	Type = "System",
	Dependencies = {"CharacterSystem"},
	
	-- Spawn points storage
	SpawnPoints = {
		Red = {},
		Blue = {},
		Neutral = {},
	},
	
	-- Spawn queue
	SpawnQueue = {},
}

-- ============================================================================
-- CONFIGURATION
-- ============================================================================

local DefaultConfig = {
	-- Spawn behavior
	UseTeamSpawns = true, -- If false, spawn at neutral spawns
	RandomSpawn = true, -- Pick random spawn vs sequential
	SpawnQueueEnabled = false, -- Wave-based spawning
	SpawnWaveInterval = 10, -- Seconds between spawn waves
	
	-- Spawn validation
	CheckSpawnOccupied = true, -- Don't spawn if player nearby
	OccupiedRadius = 10, -- Studs
	CheckSpawnSafety = true, -- Don't spawn in combat zone
	SafetyRadius = 20, -- Studs
	
	-- Initial spawn
	SpawnOnJoin = true, -- Spawn immediately when joining
	SpawnOnRoundStart = true, -- Spawn when round starts
	
	-- Spawn offset
	SpawnHeight = 3, -- Spawn slightly above spawn point
}

-- ============================================================================
-- SPAWN POINT DETECTION
-- ============================================================================

function SpawnSystem:FindSpawnPoints()
	print("[SpawnSystem] Scanning for spawn points...")
	
	-- Clear existing
	self.SpawnPoints = {
		Red = {},
		Blue = {},
		Neutral = {},
	}
	
	-- Method 1: Use Collection Service tags
	local redSpawns = CollectionService:GetTagged("RedSpawn")
	local blueSpawns = CollectionService:GetTagged("BlueSpawn")
	local neutralSpawns = CollectionService:GetTagged("NeutralSpawn")
	
	for _, spawn in ipairs(redSpawns) do
		table.insert(self.SpawnPoints.Red, spawn)
	end
	
	for _, spawn in ipairs(blueSpawns) do
		table.insert(self.SpawnPoints.Blue, spawn)
	end
	
	for _, spawn in ipairs(neutralSpawns) do
		table.insert(self.SpawnPoints.Neutral, spawn)
	end
	
	-- Method 2: Search workspace for spawn folders
	local spawnFolder = workspace:FindFirstChild("SpawnPoints")
	if spawnFolder then
		local redFolder = spawnFolder:FindFirstChild("Red")
		local blueFolder = spawnFolder:FindFirstChild("Blue")
		local neutralFolder = spawnFolder:FindFirstChild("Neutral")
		
		if redFolder then
			for _, spawn in ipairs(redFolder:GetChildren()) do
				if spawn:IsA("BasePart") or spawn:IsA("SpawnLocation") then
					table.insert(self.SpawnPoints.Red, spawn)
				end
			end
		end
		
		if blueFolder then
			for _, spawn in ipairs(blueFolder:GetChildren()) do
				if spawn:IsA("BasePart") or spawn:IsA("SpawnLocation") then
					table.insert(self.SpawnPoints.Blue, spawn)
				end
			end
		end
		
		if neutralFolder then
			for _, spawn in ipairs(neutralFolder:GetChildren()) do
				if spawn:IsA("BasePart") or spawn:IsA("SpawnLocation") then
					table.insert(self.SpawnPoints.Neutral, spawn)
				end
			end
		end
	end
	
	-- Fallback: Use default Roblox SpawnLocations
	if #self.SpawnPoints.Red == 0 and #self.SpawnPoints.Blue == 0 and #self.SpawnPoints.Neutral == 0 then
		for _, spawn in ipairs(workspace:GetDescendants()) do
			if spawn:IsA("SpawnLocation") then
				table.insert(self.SpawnPoints.Neutral, spawn)
			end
		end
	end
	
	-- Log results
	print("[SpawnSystem] Found spawn points:")
	print("  Red:", #self.SpawnPoints.Red)
	print("  Blue:", #self.SpawnPoints.Blue)
	print("  Neutral:", #self.SpawnPoints.Neutral)
	
	-- Create default spawns if none found
	if #self.SpawnPoints.Red == 0 and #self.SpawnPoints.Blue == 0 and #self.SpawnPoints.Neutral == 0 then
		warn("[SpawnSystem] No spawn points found! Creating defaults...")
		self:CreateDefaultSpawns()
	end
end

function SpawnSystem:CreateDefaultSpawns()
	-- Create a spawn folder
	local spawnFolder = Instance.new("Folder")
	spawnFolder.Name = "SpawnPoints"
	spawnFolder.Parent = workspace
	
	-- Create red spawns
	local redFolder = Instance.new("Folder")
	redFolder.Name = "Red"
	redFolder.Parent = spawnFolder
	
	for i = 1, 5 do
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "RedSpawn" .. i
		spawn.Position = Vector3.new(-50, 5, i * 10 - 30)
		spawn.BrickColor = BrickColor.new("Bright red")
		spawn.Transparency = 0.5
		spawn.CanCollide = false
		spawn.Anchored = true
		spawn.Size = Vector3.new(6, 1, 6)
		spawn.Parent = redFolder
		table.insert(self.SpawnPoints.Red, spawn)
	end
	
	-- Create blue spawns
	local blueFolder = Instance.new("Folder")
	blueFolder.Name = "Blue"
	blueFolder.Parent = spawnFolder
	
	for i = 1, 5 do
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "BlueSpawn" .. i
		spawn.Position = Vector3.new(50, 5, i * 10 - 30)
		spawn.BrickColor = BrickColor.new("Bright blue")
		spawn.Transparency = 0.5
		spawn.CanCollide = false
		spawn.Anchored = true
		spawn.Size = Vector3.new(6, 1, 6)
		spawn.Parent = blueFolder
		table.insert(self.SpawnPoints.Blue, spawn)
	end
	
	print("[SpawnSystem] Created default spawn points")
end

-- ============================================================================
-- SPAWN SELECTION
-- ============================================================================

function SpawnSystem:GetSpawnPoint(player)
	local teamName = player.Team and player.Team.Name or "Neutral"
	local spawnList = self.SpawnPoints[teamName] or self.SpawnPoints.Neutral
	
	if #spawnList == 0 then
		warn("[SpawnSystem] No spawn points available for team:", teamName)
		return nil
	end
	
	-- Get valid spawns
	local validSpawns = {}
	for _, spawn in ipairs(spawnList) do
		if self:IsSpawnValid(spawn) then
			table.insert(validSpawns, spawn)
		end
	end
	
	-- If no valid spawns, use any spawn
	if #validSpawns == 0 then
		validSpawns = spawnList
	end
	
	-- Select spawn
	local selectedSpawn
	if self.Config.RandomSpawn then
		-- Random selection
		selectedSpawn = validSpawns[math.random(1, #validSpawns)]
	else
		-- Sequential selection (cycle through)
		local lastIndex = player:GetAttribute("LastSpawnIndex") or 0
		local nextIndex = (lastIndex % #validSpawns) + 1
		selectedSpawn = validSpawns[nextIndex]
		player:SetAttribute("LastSpawnIndex", nextIndex)
	end
	
	return selectedSpawn
end

function SpawnSystem:IsSpawnValid(spawnPoint)
	if not spawnPoint then return false end
	
	local spawnPos = spawnPoint.Position
	
	-- Check if occupied
	if self.Config.CheckSpawnOccupied then
		local region = Region3.new(
			spawnPos - Vector3.new(self.Config.OccupiedRadius, 10, self.Config.OccupiedRadius),
			spawnPos + Vector3.new(self.Config.OccupiedRadius, 10, self.Config.OccupiedRadius)
		)
		region = region:ExpandToGrid(4)
		
		local parts = workspace:FindPartsInRegion3(region, nil, 100)
		for _, part in ipairs(parts) do
			local character = part.Parent
			if character and character:FindFirstChild("Humanoid") then
				-- Spawn is occupied
				return false
			end
		end
	end
	
	-- Check safety (not in combat zone)
	if self.Config.CheckSpawnSafety then
		-- Simple check: are there enemies nearby?
		for _, otherPlayer in ipairs(Players:GetPlayers()) do
			if otherPlayer.Character and otherPlayer.Character:FindFirstChild("HumanoidRootPart") then
				local distance = (otherPlayer.Character.HumanoidRootPart.Position - spawnPos).Magnitude
				if distance < self.Config.SafetyRadius then
					-- Check if enemy
					-- For now, just check if spawn is very close to combat
					return false
				end
			end
		end
	end
	
	return true
end

-- ============================================================================
-- SPAWNING
-- ============================================================================

function SpawnSystem:SpawnPlayer(player, spawnPoint)
	if not player.Parent then return false end
	
	-- Get spawn point
	if not spawnPoint then
		spawnPoint = self:GetSpawnPoint(player)
	end
	
	if not spawnPoint then
		warn("[SpawnSystem] Could not find spawn point for", player.Name)
		return false
	end
	
	-- Calculate spawn position
	local spawnCFrame = spawnPoint.CFrame
	local spawnPosition = spawnCFrame.Position + Vector3.new(0, self.Config.SpawnHeight, 0)
	
	-- Spawn character
	if player.Character then
		-- Move existing character
		local rootPart = player.Character:FindFirstChild("HumanoidRootPart")
		if rootPart then
			rootPart.CFrame = CFrame.new(spawnPosition) * CFrame.Angles(0, spawnCFrame.Rotation.Y, 0)
		end
	else
		-- Load new character
		player:LoadCharacter()
		
		-- Wait for character to load
		local character = player.Character or player.CharacterAdded:Wait()
		local rootPart = character:WaitForChild("HumanoidRootPart")
		
		-- Position character
		rootPart.CFrame = CFrame.new(spawnPosition) * CFrame.Angles(0, spawnCFrame.Rotation.Y, 0)
	end
	
	-- Publish spawn event
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("PlayerSpawned", player, spawnPoint)
	
	print("[SpawnSystem] Spawned", player.Name, "at", spawnPoint.Name or "spawn point")
	return true
end

function SpawnSystem:QueueSpawn(player)
	if not self.Config.SpawnQueueEnabled then
		-- Immediate spawn
		self:SpawnPlayer(player)
		return
	end
	
	-- Add to spawn queue
	if not table.find(self.SpawnQueue, player) then
		table.insert(self.SpawnQueue, player)
		print("[SpawnSystem] Queued", player.Name, "for spawn")
	end
end

function SpawnSystem:ProcessSpawnQueue()
	if #self.SpawnQueue == 0 then return end
	
	print("[SpawnSystem] Processing spawn queue:", #self.SpawnQueue, "players")
	
	-- Spawn all queued players
	for _, player in ipairs(self.SpawnQueue) do
		if player.Parent then
			self:SpawnPlayer(player)
		end
	end
	
	-- Clear queue
	self.SpawnQueue = {}
end

-- ============================================================================
-- FPVPE COMPONENT INTERFACE
-- ============================================================================

function SpawnSystem:Initialize(config)
	print("[SpawnSystem] Initializing...")
	
	-- Server-side only
	if not RunService:IsServer() then return end
	
	-- Merge config
	self.Config = DefaultConfig
	if config then
		for key, value in pairs(config) do
			self.Config[key] = value
		end
	end
	
	-- Find spawn points
	self:FindSpawnPoints()
	
	-- Subscribe to events
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	
	-- Listen for respawn requests
	FPVPE.EventBus:Subscribe("PlayerRespawnRequested", function(player)
		if self.Config.SpawnQueueEnabled then
			self:QueueSpawn(player)
		else
			self:SpawnPlayer(player)
		end
	end)
	
	-- Listen for round start
	FPVPE.EventBus:Subscribe("RoundStarted", function(roundNumber)
		if self.Config.SpawnOnRoundStart then
			-- Spawn all players
			for _, player in ipairs(Players:GetPlayers()) do
				self:SpawnPlayer(player)
			end
		end
	end)
	
	-- Spawn wave timer
	if self.Config.SpawnQueueEnabled then
		task.spawn(function()
			while true do
				task.wait(self.Config.SpawnWaveInterval)
				self:ProcessSpawnQueue()
			end
		end)
	end
end

function SpawnSystem:Start()
	print("[SpawnSystem] Starting...")
end

function SpawnSystem:OnPlayerAdded(player)
	if not RunService:IsServer() then return end
	
	-- Spawn on join if configured
	if self.Config.SpawnOnJoin then
		player.CharacterAdded:Wait()
		task.wait(0.1) -- Small delay for everything to load
		self:SpawnPlayer(player)
	end
end

function SpawnSystem:OnPlayerRemoving(player)
	-- Remove from spawn queue
	local index = table.find(self.SpawnQueue, player)
	if index then
		table.remove(self.SpawnQueue, index)
	end
end

function SpawnSystem:Update(deltaTime)
	-- No per-frame updates needed
end

function SpawnSystem:Cleanup()
	print("[SpawnSystem] Cleaning up...")
	self.SpawnQueue = {}
end

-- ============================================================================
-- PUBLIC API
-- ============================================================================

-- Manually spawn a player
function SpawnSystem:ForceSpawn(player, teamName)
	-- Optionally change team before spawning
	if teamName and game.Teams:FindFirstChild(teamName) then
		player.Team = game.Teams[teamName]
	end
	
	return self:SpawnPlayer(player)
end

-- Add spawn point dynamically
function SpawnSystem:RegisterSpawnPoint(spawnPoint, teamName)
	teamName = teamName or "Neutral"
	
	if not self.SpawnPoints[teamName] then
		self.SpawnPoints[teamName] = {}
	end
	
	table.insert(self.SpawnPoints[teamName], spawnPoint)
	print("[SpawnSystem] Registered spawn point for team:", teamName)
end

-- Get spawn statistics
function SpawnSystem:GetSpawnStats()
	return {
		Red = #self.SpawnPoints.Red,
		Blue = #self.SpawnPoints.Blue,
		Neutral = #self.SpawnPoints.Neutral,
		QueueLength = #self.SpawnQueue,
	}
end

--[[
	USAGE:
	
	-- Register component
	FPVPE.ComponentLoader:RegisterComponent(require(script.SpawnSystem))
	
	-- Configure
	FPVPE.Config.Components.SpawnSystem = {
		UseTeamSpawns = true,
		RandomSpawn = true,
		SpawnQueueEnabled = false,
		SpawnOnJoin = true,
		SpawnOnRoundStart = true,
		CheckSpawnOccupied = true,
		OccupiedRadius = 10,
	}
	
	-- Create spawn points in workspace:
	-- 1. Create folder: workspace/SpawnPoints/Red
	-- 2. Add parts or SpawnLocations to the folder
	-- OR
	-- Tag parts with CollectionService: "RedSpawn", "BlueSpawn", "NeutralSpawn"
	
	-- Use API
	local spawnSystem = FPVPE.ComponentLoader:GetComponent("SpawnSystem")
	spawnSystem:ForceSpawn(player, "Red")
]]

return SpawnSystem
