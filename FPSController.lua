--[[
	FPVPE Official Component: FPSController
	First-person shooter character controller
	
	Features:
	- WASD movement
	- Sprint (Shift)
	- Crouch (Ctrl/C)
	- Jump (Space)
	- Mouse camera control
	- Customizable speeds and settings
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local FPSController = {
	Name = "FPSController",
	Version = "1.0.0",
	Type = "Controller",
	Dependencies = {},
	
	-- Player controllers (one per player)
	Controllers = {},
}

-- ============================================================================
-- CONFIGURATION
-- ============================================================================

local DefaultConfig = {
	-- Movement speeds
	WalkSpeed = 16,
	SprintSpeed = 24,
	CrouchSpeed = 8,
	
	-- Jump
	JumpPower = 50,
	
	-- Camera
	CameraSensitivity = 0.3,
	CameraMaxAngle = 80, -- Max look up/down angle
	FirstPersonOnly = false, -- Force first person
	
	-- Stamina (optional)
	EnableStamina = false,
	MaxStamina = 100,
	StaminaDrainRate = 10, -- Per second while sprinting
	StaminaRegenRate = 15, -- Per second while not sprinting
	
	-- Crouch
	CrouchHeight = 2, -- Character height when crouched
	CrouchTransitionSpeed = 0.15,
}

-- ============================================================================
-- PLAYER CONTROLLER CLASS
-- ============================================================================

local PlayerController = {}
PlayerController.__index = PlayerController

function PlayerController.new(player, config)
	local self = setmetatable({}, PlayerController)
	
	self.Player = player
	self.Config = config
	
	self.Character = nil
	self.Humanoid = nil
	self.RootPart = nil
	self.Camera = workspace.CurrentCamera
	
	-- State
	self.IsSprinting = false
	self.IsCrouching = false
	self.Stamina = config.MaxStamina
	
	-- Input tracking
	self.MoveVector = Vector3.new(0, 0, 0)
	self.InputActive = {}
	
	-- Camera
	self.CameraCFrame = CFrame.new()
	self.CameraAngleX = 0
	self.CameraAngleY = 0
	
	return self
end

function PlayerController:Initialize()
	-- Wait for character
	if self.Player.Character then
		self:OnCharacterAdded(self.Player.Character)
	end
	
	self.Player.CharacterAdded:Connect(function(character)
		self:OnCharacterAdded(character)
	end)
	
	self.Player.CharacterRemoving:Connect(function()
		self:OnCharacterRemoving()
	end)
	
	-- Setup input
	self:SetupInput()
end

function PlayerController:OnCharacterAdded(character)
	self.Character = character
	self.Humanoid = character:WaitForChild("Humanoid")
	self.RootPart = character:WaitForChild("HumanoidRootPart")
	
	-- Configure humanoid
	self.Humanoid.WalkSpeed = self.Config.WalkSpeed
	self.Humanoid.JumpPower = self.Config.JumpPower
	
	-- Force first person if configured
	if self.Config.FirstPersonOnly then
		self.Player.CameraMode = Enum.CameraMode.LockFirstPerson
	end
	
	-- Reset state
	self.IsSprinting = false
	self.IsCrouching = false
	self.Stamina = self.Config.MaxStamina
	
	-- Setup camera
	self.Camera.CameraType = Enum.CameraType.Custom
	
	-- Connect render step for smooth camera
	RunService:BindToRenderStep("FPSController_" .. self.Player.UserId, Enum.RenderPriority.Camera.Value, function()
		self:UpdateCamera()
	end)
	
	print("[FPSController] Character loaded for", self.Player.Name)
end

function PlayerController:OnCharacterRemoving()
	-- Unbind camera update
	RunService:UnbindFromRenderStep("FPSController_" .. self.Player.UserId)
	
	self.Character = nil
	self.Humanoid = nil
	self.RootPart = nil
end

-- ============================================================================
-- INPUT HANDLING
-- ============================================================================

function PlayerController:SetupInput()
	-- Movement keys
	local function handleInput(actionName, inputState, inputObject)
		local isPressed = inputState == Enum.UserInputState.Begin
		
		if actionName == "MoveForward" then
			self.InputActive.Forward = isPressed
		elseif actionName == "MoveBackward" then
			self.InputActive.Backward = isPressed
		elseif actionName == "MoveLeft" then
			self.InputActive.Left = isPressed
		elseif actionName == "MoveRight" then
			self.InputActive.Right = isPressed
		elseif actionName == "Sprint" then
			self:SetSprinting(isPressed)
		elseif actionName == "Crouch" then
			if inputState == Enum.UserInputState.Begin then
				self:ToggleCrouch()
			end
		end
		
		self:UpdateMovement()
	end
	
	-- Bind movement
	ContextActionService:BindAction("MoveForward", handleInput, false, Enum.KeyCode.W)
	ContextActionService:BindAction("MoveBackward", handleInput, false, Enum.KeyCode.S)
	ContextActionService:BindAction("MoveLeft", handleInput, false, Enum.KeyCode.A)
	ContextActionService:BindAction("MoveRight", handleInput, false, Enum.KeyCode.D)
	ContextActionService:BindAction("Sprint", handleInput, false, Enum.KeyCode.LeftShift)
	ContextActionService:BindAction("Crouch", handleInput, false, Enum.KeyCode.LeftControl, Enum.KeyCode.C)
	
	-- Mouse movement for camera
	UserInputService.InputChanged:Connect(function(input, gameProcessed)
		if gameProcessed then return end
		
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			local delta = input.Delta
			self:RotateCamera(delta.X, delta.Y)
		end
	end)
end

function PlayerController:UpdateMovement()
	if not self.Character or not self.Humanoid then return end
	
	-- Calculate move direction
	local moveX = 0
	local moveZ = 0
	
	if self.InputActive.Forward then moveZ = moveZ - 1 end
	if self.InputActive.Backward then moveZ = moveZ + 1 end
	if self.InputActive.Left then moveX = moveX - 1 end
	if self.InputActive.Right then moveX = moveX + 1 end
	
	-- Normalize diagonal movement
	local moveVector = Vector3.new(moveX, 0, moveZ)
	if moveVector.Magnitude > 0 then
		moveVector = moveVector.Unit
	end
	
	self.MoveVector = moveVector
	
	-- Apply movement relative to camera
	if self.RootPart then
		local cameraCFrame = self.Camera.CFrame
		local moveDirection = (cameraCFrame.RightVector * moveVector.X) + (cameraCFrame.LookVector * moveVector.Z)
		moveDirection = Vector3.new(moveDirection.X, 0, moveDirection.Z).Unit
		
		-- Humanoid will handle the actual movement
		self.Humanoid:Move(moveDirection, false)
	end
end

-- ============================================================================
-- SPRINTING
-- ============================================================================

function PlayerController:SetSprinting(sprinting)
	if not self.Humanoid then return end
	
	-- Check stamina if enabled
	if sprinting and self.Config.EnableStamina then
		if self.Stamina <= 0 then
			sprinting = false
		end
	end
	
	-- Can't sprint while crouching
	if sprinting and self.IsCrouching then
		sprinting = false
	end
	
	self.IsSprinting = sprinting
	
	-- Update speed
	if self.IsSprinting then
		self.Humanoid.WalkSpeed = self.Config.SprintSpeed
	elseif self.IsCrouching then
		self.Humanoid.WalkSpeed = self.Config.CrouchSpeed
	else
		self.Humanoid.WalkSpeed = self.Config.WalkSpeed
	end
end

-- ============================================================================
-- CROUCHING
-- ============================================================================

function PlayerController:ToggleCrouch()
	if not self.Character or not self.Humanoid then return end
	
	self.IsCrouching = not self.IsCrouching
	
	if self.IsCrouching then
		-- Stop sprinting when crouching
		self:SetSprinting(false)
		
		-- Adjust character height
		self:SetCrouchHeight(self.Config.CrouchHeight)
		self.Humanoid.WalkSpeed = self.Config.CrouchSpeed
	else
		-- Restore normal height
		self:SetCrouchHeight(2)
		self.Humanoid.WalkSpeed = self.Config.WalkSpeed
	end
end

function PlayerController:SetCrouchHeight(targetHeight)
	if not self.Character then return end
	
	local humanoid = self.Character:FindFirstChild("Humanoid")
	if not humanoid then return end
	
	-- Scale the character
	-- This is a simplified version - in production you'd want smoother scaling
	local currentHeight = humanoid.HipHeight + 2
	local scale = targetHeight / currentHeight
	
	-- Adjust hip height
	if targetHeight < 2 then
		humanoid.HipHeight = -0.5 -- Crouched
	else
		humanoid.HipHeight = 0 -- Normal
	end
end

-- ============================================================================
-- CAMERA CONTROL
-- ============================================================================

function PlayerController:RotateCamera(deltaX, deltaY)
	if not self.Character then return end
	
	-- Apply sensitivity
	deltaX = deltaX * self.Config.CameraSensitivity
	deltaY = deltaY * self.Config.CameraSensitivity
	
	-- Update angles
	self.CameraAngleX = self.CameraAngleX - deltaX
	self.CameraAngleY = math.clamp(
		self.CameraAngleY - deltaY,
		-self.Config.CameraMaxAngle,
		self.Config.CameraMaxAngle
	)
end

function PlayerController:UpdateCamera()
	if not self.Character or not self.RootPart then return end
	
	-- Get head position
	local head = self.Character:FindFirstChild("Head")
	if not head then return end
	
	-- Calculate camera position
	local rootCFrame = self.RootPart.CFrame
	local headOffset = Vector3.new(0, head.Position.Y - self.RootPart.Position.Y, 0)
	
	-- Apply camera angles
	local cameraCFrame = CFrame.new(self.RootPart.Position + headOffset)
		* CFrame.Angles(0, math.rad(self.CameraAngleX), 0)
		* CFrame.Angles(math.rad(self.CameraAngleY), 0, 0)
	
	-- Set camera
	self.Camera.CFrame = cameraCFrame
	
	-- Also rotate character to face camera direction
	local lookVector = Vector3.new(cameraCFrame.LookVector.X, 0, cameraCFrame.LookVector.Z).Unit
	self.RootPart.CFrame = CFrame.new(self.RootPart.Position, self.RootPart.Position + lookVector)
end

-- ============================================================================
-- STAMINA SYSTEM
-- ============================================================================

function PlayerController:UpdateStamina(deltaTime)
	if not self.Config.EnableStamina then return end
	
	if self.IsSprinting then
		-- Drain stamina
		self.Stamina = math.max(0, self.Stamina - (self.Config.StaminaDrainRate * deltaTime))
		
		-- Stop sprinting if out of stamina
		if self.Stamina <= 0 then
			self:SetSprinting(false)
		end
	else
		-- Regenerate stamina
		self.Stamina = math.min(self.Config.MaxStamina, self.Stamina + (self.Config.StaminaRegenRate * deltaTime))
	end
	
	-- Publish stamina update event
	local FPVPE = require(game.ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("StaminaUpdated", self.Player, self.Stamina, self.Config.MaxStamina)
end

-- ============================================================================
-- UPDATE LOOP
-- ============================================================================

function PlayerController:Update(deltaTime)
	if not self.Character then return end
	
	-- Update stamina
	self:UpdateStamina(deltaTime)
end

function PlayerController:Cleanup()
	-- Unbind inputs
	ContextActionService:UnbindAction("MoveForward")
	ContextActionService:UnbindAction("MoveBackward")
	ContextActionService:UnbindAction("MoveLeft")
	ContextActionService:UnbindAction("MoveRight")
	ContextActionService:UnbindAction("Sprint")
	ContextActionService:UnbindAction("Crouch")
	
	-- Unbind camera
	if self.Player then
		RunService:UnbindFromRenderStep("FPSController_" .. self.Player.UserId)
	end
end

-- ============================================================================
-- FPVPE COMPONENT INTERFACE
-- ============================================================================

function FPSController:Initialize(config)
	print("[FPSController] Initializing...")
	
	-- Merge with default config
	self.Config = DefaultConfig
	if config then
		for key, value in pairs(config) do
			self.Config[key] = value
		end
	end
end

function FPSController:Start()
	print("[FPSController] Starting...")
end

function FPSController:OnPlayerAdded(player)
	-- Only run on client
	if not RunService:IsClient() then return end
	
	-- Only control local player
	if player ~= Players.LocalPlayer then return end
	
	-- Create controller for this player
	local controller = PlayerController.new(player, self.Config)
	controller:Initialize()
	
	self.Controllers[player] = controller
	
	print("[FPSController] Controller created for", player.Name)
end

function FPSController:OnPlayerRemoving(player)
	local controller = self.Controllers[player]
	if controller then
		controller:Cleanup()
		self.Controllers[player] = nil
	end
end

function FPSController:Update(deltaTime)
	-- Update all controllers
	for player, controller in pairs(self.Controllers) do
		controller:Update(deltaTime)
	end
end

function FPSController:Cleanup()
	print("[FPSController] Cleaning up...")
	
	-- Cleanup all controllers
	for player, controller in pairs(self.Controllers) do
		controller:Cleanup()
	end
	
	self.Controllers = {}
end

-- ============================================================================
-- HELPER FUNCTIONS
-- ============================================================================

-- Get controller for a specific player
function FPSController:GetController(player)
	return self.Controllers[player]
end

-- Set sprint state for a player
function FPSController:SetPlayerSprinting(player, sprinting)
	local controller = self.Controllers[player]
	if controller then
		controller:SetSprinting(sprinting)
	end
end

-- Get player stamina
function FPSController:GetPlayerStamina(player)
	local controller = self.Controllers[player]
	if controller then
		return controller.Stamina, controller.Config.MaxStamina
	end
	return 0, 0
end

--[[
	USAGE EXAMPLE:
	
	-- In FPVPE setup:
	FPVPE.ComponentLoader:RegisterComponent(require(script.FPSController))
	
	-- Configure:
	FPVPE.Config.Components.FPSController = {
		WalkSpeed = 16,
		SprintSpeed = 24,
		CrouchSpeed = 8,
		JumpPower = 50,
		CameraSensitivity = 0.3,
		EnableStamina = true,
		MaxStamina = 100,
	}
	
	-- Get controller in other components:
	local fpsController = FPVPE.ComponentLoader:GetComponent("FPSController")
	local stamina = fpsController:GetPlayerStamina(player)
]]

return FPSController
