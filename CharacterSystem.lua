--[[
	FPVPE Official Component: CharacterSystem
	Manages player characters, health, damage, death, and respawning
	
	Features:
	- Health management
	- Damage handling with damage types
	- Death tracking and kill credits
	- Automatic respawning
	- Team assignment
	- Character customization (team colors)
	- Invincibility frames after respawn
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local RunService = game:GetService("RunService")

local CharacterSystem = {
	Name = "CharacterSystem",
	Version = "1.0.0",
	Type = "System",
	Dependencies = {},
	
	-- Character data storage
	CharacterData = {},
}

-- ============================================================================
-- CONFIGURATION
-- ============================================================================

local DefaultConfig = {
	-- Health
	MaxHealth = 100,
	StartHealth = 100,
	HealthRegen = 0, -- HP per second (0 = disabled)
	RegenDelay = 5, -- Seconds after taking damage before regen starts
	
	-- Respawn
	RespawnTime = 5, -- Seconds until respawn
	AutoRespawn = true,
	SpawnInvincibilityTime = 3, -- Seconds of invincibility after spawn
	
	-- Death
	DropWeaponsOnDeath = true,
	RagdollOnDeath = false, -- Ragdoll physics (requires additional setup)
	
	-- Teams
	TeamBasedColors = true, -- Color character based on team
	RedTeamColor = Color3.fromRGB(255, 0, 0),
	BlueTeamColor = Color3.fromRGB(0, 0, 255),
	
	-- Kill rewards (optional)
	KillRewardHealth = 0, -- HP restored on kill
	AssistTimeWindow = 5, -- Seconds for assist credit
}

-- ============================================================================
-- CHARACTER DATA CLASS
-- ============================================================================

local CharacterData = {}
CharacterData.__index = CharacterData

function CharacterData.new(player, config)
	local self = setmetatable({}, CharacterData)
	
	self.Player = player
	self.Config = config
	self.Character = nil
	self.Humanoid = nil
	self.RootPart = nil
	
	-- Stats
	self.Health = config.MaxHealth
	self.MaxHealth = config.MaxHealth
	self.IsAlive = false
	self.IsInvincible = false
	self.LastDamageTime = 0
	
	-- Combat tracking
	self.DamageDealt = {} -- Track damage for assists
	self.LastAttacker = nil
	self.LastDamageSource = nil
	
	-- Kill/Death stats
	self.Kills = 0
	self.Deaths = 0
	self.Assists = 0
	
	return self
end

function CharacterData:OnCharacterAdded(character)
	self.Character = character
	self.Humanoid = character:WaitForChild("Humanoid")
	self.RootPart = character:WaitForChild("HumanoidRootPart")
	self.IsAlive = true
	
	-- Set health
	self.Humanoid.MaxHealth = self.MaxHealth
	self.Humanoid.Health = self.Config.StartHealth
	self.Health = self.Humanoid.Health
	
	-- Apply spawn invincibility
	if self.Config.SpawnInvincibilityTime > 0 then
		self:SetInvincible(true)
		task.delay(self.Config.SpawnInvincibilityTime, function()
			self:SetInvincible(false)
		end)
	end
	
	-- Apply team colors
	if self.Config.TeamBasedColors then
		self:ApplyTeamColors()
	end
	
	-- Connect health changed
	self.Humanoid.HealthChanged:Connect(function(health)
		self:OnHealthChanged(health)
	end)
	
	-- Connect death
	self.Humanoid.Died:Connect(function()
		self:OnDeath()
	end)
	
	-- Clear damage tracking
	self.DamageDealt = {}
	self.LastAttacker = nil
	
	print("[CharacterSystem] Character loaded for", self.Player.Name)
end

function CharacterData:OnCharacterRemoving()
	self.IsAlive = false
	self.Character = nil
	self.Humanoid = nil
	self.RootPart = nil
end

-- ============================================================================
-- DAMAGE SYSTEM
-- ============================================================================

function CharacterData:TakeDamage(amount, attacker, damageType)
	if not self.IsAlive or not self.Humanoid then return false end
	if self.IsInvincible then return false end
	if amount <= 0 then return false end
	
	-- Record damage for assist tracking
	if attacker and attacker ~= self.Player then
		local attackerData = CharacterSystem.CharacterData[attacker]
		if attackerData then
			self.DamageDealt[attacker] = {
				Amount = (self.DamageDealt[attacker]?.Amount or 0) + amount,
				Time = tick(),
				Type = damageType or "Unknown"
			}
		end
	end
	
	-- Track last attacker
	self.LastAttacker = attacker
	self.LastDamageSource = damageType
	self.LastDamageTime = tick()
	
	-- Apply damage
	local newHealth = math.max(0, self.Humanoid.Health - amount)
	self.Humanoid.Health = newHealth
	
	-- Publish damage event
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("PlayerDamaged", self.Player, attacker, amount, damageType)
	
	return true
end

function CharacterData:Heal(amount)
	if not self.IsAlive or not self.Humanoid then return false end
	
	local newHealth = math.min(self.MaxHealth, self.Humanoid.Health + amount)
	self.Humanoid.Health = newHealth
	
	return true
end

function CharacterData:SetInvincible(invincible)
	self.IsInvincible = invincible
	
	-- Visual indicator (optional)
	if self.Character then
		local highlight = self.Character:FindFirstChild("InvincibilityHighlight")
		if invincible then
			if not highlight then
				highlight = Instance.new("Highlight")
				highlight.Name = "InvincibilityHighlight"
				highlight.FillColor = Color3.fromRGB(255, 255, 0)
				highlight.FillTransparency = 0.5
				highlight.OutlineTransparency = 1
				highlight.Parent = self.Character
			end
		else
			if highlight then
				highlight:Destroy()
			end
		end
	end
end

-- ============================================================================
-- HEALTH EVENTS
-- ============================================================================

function CharacterData:OnHealthChanged(newHealth)
	self.Health = newHealth
	
	-- Publish health update
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("PlayerHealthChanged", self.Player, newHealth, self.MaxHealth)
end

function CharacterData:OnDeath()
	if not self.IsAlive then return end
	
	self.IsAlive = false
	self.Deaths = self.Deaths + 1
	
	-- Determine killer and assists
	local killer = self.LastAttacker
	local assisters = {}
	
	-- Find assists (players who dealt damage within time window)
	local currentTime = tick()
	for attacker, damageInfo in pairs(self.DamageDealt) do
		if attacker ~= killer and (currentTime - damageInfo.Time) <= self.Config.AssistTimeWindow then
			table.insert(assisters, attacker)
			
			-- Award assist
			local attackerData = CharacterSystem.CharacterData[attacker]
			if attackerData then
				attackerData.Assists = attackerData.Assists + 1
			end
		end
	end
	
	-- Award kill
	if killer and killer ~= self.Player then
		local killerData = CharacterSystem.CharacterData[killer]
		if killerData then
			killerData.Kills = killerData.Kills + 1
			
			-- Kill reward health
			if self.Config.KillRewardHealth > 0 then
				killerData:Heal(self.Config.KillRewardHealth)
			end
		end
	end
	
	-- Publish death event
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("PlayerKilled", killer, self.Player, self.LastDamageSource)
	
	if #assisters > 0 then
		FPVPE.EventBus:Publish("PlayerAssist", assisters, self.Player)
	end
	
	print("[CharacterSystem]", self.Player.Name, "killed by", killer and killer.Name or "Unknown")
	
	-- Handle respawn
	if self.Config.AutoRespawn then
		task.delay(self.Config.RespawnTime, function()
			if self.Player.Parent then
				self:Respawn()
			end
		end)
	end
end

-- ============================================================================
-- RESPAWN
-- ============================================================================

function CharacterData:Respawn()
	if not self.Player.Parent then return end
	
	-- Publish respawn event (spawn system will handle actual spawning)
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("PlayerRespawnRequested", self.Player)
	
	-- Load character (this will trigger OnCharacterAdded)
	self.Player:LoadCharacter()
end

-- ============================================================================
-- TEAM COLORS
-- ============================================================================

function CharacterData:ApplyTeamColors()
	if not self.Character then return end
	if not self.Player.Team then return end
	
	local teamColor
	if self.Player.Team.Name == "Red" then
		teamColor = self.Config.RedTeamColor
	elseif self.Player.Team.Name == "Blue" then
		teamColor = self.Config.BlueTeamColor
	else
		return
	end
	
	-- Color all parts
	for _, part in ipairs(self.Character:GetDescendants()) do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			part.Color = teamColor
		end
	end
end

-- ============================================================================
-- HEALTH REGENERATION
-- ============================================================================

function CharacterData:UpdateRegen(deltaTime)
	if not self.IsAlive or not self.Humanoid then return end
	if self.Config.HealthRegen <= 0 then return end
	
	-- Check if enough time has passed since last damage
	local timeSinceDamage = tick() - self.LastDamageTime
	if timeSinceDamage < self.Config.RegenDelay then return end
	
	-- Regenerate health
	if self.Humanoid.Health < self.MaxHealth then
		local regenAmount = self.Config.HealthRegen * deltaTime
		self:Heal(regenAmount)
	end
end

-- ============================================================================
-- STATS
-- ============================================================================

function CharacterData:GetKDA()
	local kills = self.Kills
	local deaths = math.max(1, self.Deaths) -- Avoid division by zero
	local assists = self.Assists
	
	local kda = (kills + (assists * 0.5)) / deaths
	
	return {
		Kills = kills,
		Deaths = deaths,
		Assists = assists,
		KDA = kda
	}
end

-- ============================================================================
-- FPVPE COMPONENT INTERFACE
-- ============================================================================

function CharacterSystem:Initialize(config)
	print("[CharacterSystem] Initializing...")
	
	-- Merge config
	self.Config = DefaultConfig
	if config then
		for key, value in pairs(config) do
			self.Config[key] = value
		end
	end
	
	-- Server-side only
	if not RunService:IsServer() then return end
	
	-- Subscribe to game events
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	
	-- Listen for damage requests
	FPVPE.EventBus:Subscribe("DamagePlayer", function(player, amount, attacker, damageType)
		local data = self.CharacterData[player]
		if data then
			data:TakeDamage(amount, attacker, damageType)
		end
	end)
	
	-- Listen for heal requests
	FPVPE.EventBus:Subscribe("HealPlayer", function(player, amount)
		local data = self.CharacterData[player]
		if data then
			data:Heal(amount)
		end
	end)
end

function CharacterSystem:Start()
	print("[CharacterSystem] Starting...")
end

function CharacterSystem:OnPlayerAdded(player)
	-- Server-side only
	if not RunService:IsServer() then return end
	
	-- Create character data
	local data = CharacterData.new(player, self.Config)
	self.CharacterData[player] = data
	
	-- Handle character spawn
	if player.Character then
		data:OnCharacterAdded(player.Character)
	end
	
	player.CharacterAdded:Connect(function(character)
		data:OnCharacterAdded(character)
	end)
	
	player.CharacterRemoving:Connect(function()
		data:OnCharacterRemoving()
	end)
	
	print("[CharacterSystem] Player added:", player.Name)
end

function CharacterSystem:OnPlayerRemoving(player)
	if not RunService:IsServer() then return end
	
	self.CharacterData[player] = nil
end

function CharacterSystem:Update(deltaTime)
	if not RunService:IsServer() then return end
	
	-- Update health regen for all players
	for player, data in pairs(self.CharacterData) do
		data:UpdateRegen(deltaTime)
	end
end

function CharacterSystem:Cleanup()
	print("[CharacterSystem] Cleaning up...")
	self.CharacterData = {}
end

-- ============================================================================
-- PUBLIC API
-- ============================================================================

-- Damage a player
function CharacterSystem:DamagePlayer(player, amount, attacker, damageType)
	local data = self.CharacterData[player]
	if data then
		return data:TakeDamage(amount, attacker, damageType)
	end
	return false
end

-- Heal a player
function CharacterSystem:HealPlayer(player, amount)
	local data = self.CharacterData[player]
	if data then
		return data:Heal(amount)
	end
	return false
end

-- Get player stats
function CharacterSystem:GetPlayerStats(player)
	local data = self.CharacterData[player]
	if data then
		return data:GetKDA()
	end
	return nil
end

-- Get player health
function CharacterSystem:GetPlayerHealth(player)
	local data = self.CharacterData[player]
	if data then
		return data.Health, data.MaxHealth
	end
	return 0, 0
end

-- Check if player is alive
function CharacterSystem:IsPlayerAlive(player)
	local data = self.CharacterData[player]
	return data and data.IsAlive or false
end

-- Force respawn a player
function CharacterSystem:RespawnPlayer(player)
	local data = self.CharacterData[player]
	if data then
		data:Respawn()
	end
end

--[[
	USAGE EXAMPLE:
	
	-- Register component
	FPVPE.ComponentLoader:RegisterComponent(require(script.CharacterSystem))
	
	-- Configure
	FPVPE.Config.Components.CharacterSystem = {
		MaxHealth = 100,
		RespawnTime = 5,
		SpawnInvincibilityTime = 3,
		HealthRegen = 5,
		RegenDelay = 5,
		KillRewardHealth = 25,
	}
	
	-- Use in other components
	local charSystem = FPVPE.ComponentLoader:GetComponent("CharacterSystem")
	
	-- Damage a player
	charSystem:DamagePlayer(targetPlayer, 25, attackerPlayer, "Rifle")
	
	-- Get stats
	local stats = charSystem:GetPlayerStats(player)
	print("KDA:", stats.KDA, "Kills:", stats.Kills)
	
	-- Or use events
	FPVPE.EventBus:Publish("DamagePlayer", targetPlayer, 25, attackerPlayer, "Rifle")
]]

return CharacterSystem
