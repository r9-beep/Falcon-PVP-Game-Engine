--[[
	FPVPE (Falcon PVP Engine) - Core System
	A modular PVP game engine framework for Roblox
	
	Core Modules:
	- ComponentAPI: Interface specification for all components
	- EventBus: Central event system for component communication
	- ComponentLoader: Manages loading and lifecycle of components
	- GameLoop: Handles game states and round management
	- Config: Master configuration
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local FPVPE = {}

-- ============================================================================
-- COMPONENT API SPECIFICATION
-- ============================================================================
--[[
	All components (official or community) must implement this interface:
	
	Component = {
		Name = "ComponentName",
		Version = "1.0.0",
		Type = "Controller" | "Weapon" | "GameMode" | "UI" | "AI",
		Dependencies = {}, -- Array of component names this depends on
		
		-- Lifecycle methods (all optional)
		Initialize = function(config) end,  -- Called when component loads
		Start = function() end,              -- Called when game starts
		OnPlayerAdded = function(player) end,
		OnPlayerRemoving = function(player) end,
		Update = function(deltaTime) end,    -- Called every frame if needed
		Cleanup = function() end,            -- Called when component unloads
		
		-- Custom methods specific to component type
		-- ...
	}
]]

FPVPE.ComponentAPI = {
	-- Validates if a component follows the API spec
	ValidateComponent = function(component)
		if type(component) ~= "table" then
			return false, "Component must be a table"
		end
		
		if type(component.Name) ~= "string" or component.Name == "" then
			return false, "Component must have a valid Name string"
		end
		
		if type(component.Version) ~= "string" then
			return false, "Component must have a Version string"
		end
		
		local validTypes = {Controller = true, Weapon = true, GameMode = true, UI = true, AI = true, System = true}
		if not validTypes[component.Type] then
			return false, "Component Type must be one of: Controller, Weapon, GameMode, UI, AI, System"
		end
		
		component.Dependencies = component.Dependencies or {}
		
		return true, "Valid component"
	end,
}

-- ============================================================================
-- EVENT BUS - Central Communication System
-- ============================================================================
--[[
	Allows components to communicate without direct coupling
	
	Usage:
		EventBus:Subscribe("PlayerKilled", function(killer, victim, weapon)
			-- Handle player kill
		end)
		
		EventBus:Publish("PlayerKilled", killer, victim, weapon)
]]

FPVPE.EventBus = {
	_listeners = {},
	
	Subscribe = function(self, eventName, callback)
		if not self._listeners[eventName] then
			self._listeners[eventName] = {}
		end
		table.insert(self._listeners[eventName], callback)
		
		-- Return unsubscribe function
		return function()
			local listeners = self._listeners[eventName]
			if listeners then
				for i, cb in ipairs(listeners) do
					if cb == callback then
						table.remove(listeners, i)
						break
					end
				end
			end
		end
	end,
	
	Publish = function(self, eventName, ...)
		local listeners = self._listeners[eventName]
		if listeners then
			for _, callback in ipairs(listeners) do
				task.spawn(callback, ...)
			end
		end
	end,
	
	Clear = function(self, eventName)
		if eventName then
			self._listeners[eventName] = nil
		else
			self._listeners = {}
		end
	end,
}

-- ============================================================================
-- COMPONENT LOADER - Manages Component Lifecycle
-- ============================================================================
--[[
	Loads, validates, and manages all components
	Handles dependencies and initialization order
]]

FPVPE.ComponentLoader = {
	_components = {},
	_loadedComponents = {},
	_updateComponents = {}, -- Components that need Update() called
	
	-- Register a component for loading
	RegisterComponent = function(self, component)
		local valid, message = FPVPE.ComponentAPI.ValidateComponent(component)
		if not valid then
			warn("[FPVPE] Failed to register component:", message)
			return false
		end
		
		if self._components[component.Name] then
			warn("[FPVPE] Component already registered:", component.Name)
			return false
		end
		
		self._components[component.Name] = component
		print("[FPVPE] Registered component:", component.Name, "v" .. component.Version)
		return true
	end,
	
	-- Load all registered components
	LoadAll = function(self)
		print("[FPVPE] Loading all components...")
		
		-- Check dependencies
		for name, component in pairs(self._components) do
			for _, depName in ipairs(component.Dependencies or {}) do
				if not self._components[depName] then
					warn("[FPVPE] Missing dependency:", depName, "required by", name)
					return false
				end
			end
		end
		
		-- Initialize components (simple order for now, can add topological sort for complex deps)
		local loadOrder = {}
		for name, component in pairs(self._components) do
			table.insert(loadOrder, component)
		end
		
		-- Load components
		for _, component in ipairs(loadOrder) do
			local success, err = pcall(function()
				if component.Initialize then
					local config = FPVPE.Config.Components[component.Name] or {}
					component:Initialize(config)
				end
				
				self._loadedComponents[component.Name] = component
				
				-- Track components that need Update calls
				if component.Update then
					table.insert(self._updateComponents, component)
				end
				
				print("[FPVPE] Loaded component:", component.Name)
			end)
			
			if not success then
				warn("[FPVPE] Failed to load component:", component.Name, err)
			end
		end
		
		return true
	end,
	
	-- Start all loaded components
	StartAll = function(self)
		print("[FPVPE] Starting all components...")
		for name, component in pairs(self._loadedComponents) do
			if component.Start then
				local success, err = pcall(function()
					component:Start()
				end)
				if not success then
					warn("[FPVPE] Failed to start component:", name, err)
				end
			end
		end
	end,
	
	-- Get a loaded component by name
	GetComponent = function(self, name)
		return self._loadedComponents[name]
	end,
	
	-- Update loop for components that need it
	Update = function(self, deltaTime)
		for _, component in ipairs(self._updateComponents) do
			local success, err = pcall(function()
				component:Update(deltaTime)
			end)
			if not success then
				warn("[FPVPE] Component update error:", component.Name, err)
			end
		end
	end,
	
	-- Cleanup all components
	Cleanup = function(self)
		print("[FPVPE] Cleaning up components...")
		for name, component in pairs(self._loadedComponents) do
			if component.Cleanup then
				pcall(function()
					component:Cleanup()
				end)
			end
		end
		self._loadedComponents = {}
		self._updateComponents = {}
	end,
}

-- ============================================================================
-- GAME LOOP - Round and State Management
-- ============================================================================
--[[
	Manages game states: Lobby → Starting → Active → Ending → Lobby
	Handles round timers, win conditions, team management
]]

FPVPE.GameLoop = {
	State = "Lobby", -- Lobby, Starting, Active, Ending
	RoundNumber = 0,
	RoundTimer = 0,
	MinPlayers = 2,
	
	Teams = {
		Red = {Players = {}, Score = 0},
		Blue = {Players = {}, Score = 0},
	},
	
	Initialize = function(self)
		-- Setup player connections
		Players.PlayerAdded:Connect(function(player)
			self:OnPlayerAdded(player)
			FPVPE.EventBus:Publish("PlayerAdded", player)
			
			-- Notify all components
			for _, component in pairs(FPVPE.ComponentLoader._loadedComponents) do
				if component.OnPlayerAdded then
					component:OnPlayerAdded(player)
				end
			end
		end)
		
		Players.PlayerRemoving:Connect(function(player)
			self:OnPlayerRemoving(player)
			FPVPE.EventBus:Publish("PlayerRemoving", player)
			
			-- Notify all components
			for _, component in pairs(FPVPE.ComponentLoader._loadedComponents) do
				if component.OnPlayerRemoving then
					component:OnPlayerRemoving(player)
				end
			end
		end)
		
		-- Start main game loop
		RunService.Heartbeat:Connect(function(deltaTime)
			self:Update(deltaTime)
			FPVPE.ComponentLoader:Update(deltaTime)
		end)
	end,
	
	Update = function(self, deltaTime)
		if self.State == "Lobby" then
			self:LobbyState()
		elseif self.State == "Starting" then
			self:StartingState(deltaTime)
		elseif self.State == "Active" then
			self:ActiveState(deltaTime)
		elseif self.State == "Ending" then
			self:EndingState(deltaTime)
		end
	end,
	
	LobbyState = function(self)
		local playerCount = #Players:GetPlayers()
		if playerCount >= self.MinPlayers then
			self:StartRound()
		end
	end,
	
	StartingState = function(self, deltaTime)
		self.RoundTimer = self.RoundTimer - deltaTime
		
		if self.RoundTimer <= 0 then
			self.State = "Active"
			self.RoundTimer = FPVPE.Config.RoundTime
			FPVPE.EventBus:Publish("RoundStarted", self.RoundNumber)
			print("[FPVPE] Round", self.RoundNumber, "started!")
		end
	end,
	
	ActiveState = function(self, deltaTime)
		self.RoundTimer = self.RoundTimer - deltaTime
		
		-- Check win conditions
		if self.RoundTimer <= 0 then
			self:EndRound("TimeUp")
		end
		
		-- Let game mode component handle other win conditions
		FPVPE.EventBus:Publish("RoundUpdate", self.RoundTimer)
	end,
	
	EndingState = function(self, deltaTime)
		self.RoundTimer = self.RoundTimer - deltaTime
		
		if self.RoundTimer <= 0 then
			self:ResetRound()
		end
	end,
	
	StartRound = function(self)
		self.RoundNumber = self.RoundNumber + 1
		self.State = "Starting"
		self.RoundTimer = FPVPE.Config.StartDelay
		
		-- Reset scores
		for _, team in pairs(self.Teams) do
			team.Score = 0
		end
		
		FPVPE.EventBus:Publish("RoundStarting", self.RoundNumber, self.RoundTimer)
		print("[FPVPE] Round", self.RoundNumber, "starting in", self.RoundTimer, "seconds...")
	end,
	
	EndRound = function(self, reason, winningTeam)
		self.State = "Ending"
		self.RoundTimer = FPVPE.Config.EndDelay
		
		FPVPE.EventBus:Publish("RoundEnded", reason, winningTeam, self.Teams)
		print("[FPVPE] Round ended!", "Reason:", reason, "Winner:", winningTeam or "None")
	end,
	
	ResetRound = function(self)
		self.State = "Lobby"
		FPVPE.EventBus:Publish("RoundReset")
		print("[FPVPE] Returning to lobby...")
	end,
	
	OnPlayerAdded = function(self, player)
		-- Assign to team (simple alternating for now)
		local redCount = #self.Teams.Red.Players
		local blueCount = #self.Teams.Blue.Players
		
		if redCount <= blueCount then
			table.insert(self.Teams.Red.Players, player)
			player.Team = game.Teams:FindFirstChild("Red")
		else
			table.insert(self.Teams.Blue.Players, player)
			player.Team = game.Teams:FindFirstChild("Blue")
		end
	end,
	
	OnPlayerRemoving = function(self, player)
		-- Remove from teams
		for _, team in pairs(self.Teams) do
			for i, p in ipairs(team.Players) do
				if p == player then
					table.remove(team.Players, i)
					break
				end
			end
		end
		
		-- Check if we should end round due to low players
		if self.State == "Active" and #Players:GetPlayers() - 1 < self.MinPlayers then
			self:EndRound("NotEnoughPlayers")
		end
	end,
	
	AddScore = function(self, teamName, points)
		if self.Teams[teamName] then
			self.Teams[teamName].Score = self.Teams[teamName].Score + points
			FPVPE.EventBus:Publish("ScoreUpdated", teamName, self.Teams[teamName].Score)
		end
	end,
}

-- ============================================================================
-- CONFIGURATION
-- ============================================================================
--[[
	Master configuration for the engine
	Developers customize this to set up their game
]]

FPVPE.Config = {
	-- Game Settings
	RoundTime = 300, -- 5 minutes
	StartDelay = 5,  -- Countdown before round starts
	EndDelay = 10,   -- Time to show results before next round
	MinPlayers = 2,
	
	-- Component Configuration
	-- Each component can have its own config table
	Components = {
		-- Example:
		-- FPSController = {
		--     WalkSpeed = 16,
		--     SprintSpeed = 24,
		--     JumpPower = 50,
		-- },
		-- HitscanWeapon = {
		--     Damage = 25,
		--     FireRate = 0.1,
		--     MagazineSize = 30,
		-- },
	},
	
	-- Teams
	Teams = {
		{Name = "Red", Color = Color3.fromRGB(255, 0, 0)},
		{Name = "Blue", Color = Color3.fromRGB(0, 0, 255)},
	},
}

-- ============================================================================
-- FPVPE INITIALIZATION
-- ============================================================================

function FPVPE:Initialize()
	print("=" .. string.rep("=", 60) .. "=")
	print("[FPVPE] Falcon PVP Engine Initializing...")
	print("=" .. string.rep("=", 60) .. "=")
	
	-- Create teams
	local Teams = game:GetService("Teams")
	for _, teamData in ipairs(self.Config.Teams) do
		local team = Instance.new("Team")
		team.Name = teamData.Name
		team.TeamColor = BrickColor.new(teamData.Color)
		team.AutoAssignable = false
		team.Parent = Teams
	end
	
	-- Initialize game loop
	self.GameLoop.MinPlayers = self.Config.MinPlayers
	self.GameLoop:Initialize()
	
	print("[FPVPE] Core systems initialized")
	return true
end

function FPVPE:Start()
	print("[FPVPE] Starting engine...")
	
	-- Load all components
	if not self.ComponentLoader:LoadAll() then
		warn("[FPVPE] Failed to load components!")
		return false
	end
	
	-- Start all components
	self.ComponentLoader:StartAll()
	
	print("=" .. string.rep("=", 60) .. "=")
	print("[FPVPE] Engine started successfully!")
	print("=" .. string.rep("=", 60) .. "=")
	
	return true
end

function FPVPE:Shutdown()
	print("[FPVPE] Shutting down engine...")
	self.ComponentLoader:Cleanup()
	self.EventBus:Clear()
	print("[FPVPE] Engine shutdown complete")
end

--[[
	USAGE EXAMPLE:
	
	-- In a ServerScript:
	local FPVPE = require(game.ReplicatedStorage.FPVPE_Core)
	
	-- Register your components
	FPVPE.ComponentLoader:RegisterComponent(require(script.FPSController))
	FPVPE.ComponentLoader:RegisterComponent(require(script.HitscanWeapon))
	FPVPE.ComponentLoader:RegisterComponent(require(script.TeamDeathmatch))
	
	-- Configure
	FPVPE.Config.RoundTime = 600
	FPVPE.Config.Components.FPSController = {
		WalkSpeed = 16,
		SprintSpeed = 24,
	}
	
	-- Initialize and start
	FPVPE:Initialize()
	FPVPE:Start()
]]

return FPVPE
