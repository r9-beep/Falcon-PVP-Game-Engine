--[[
	FPVPE Official Component: WeaponSystem
	Complete weapon system with shooting, damage, recoil, and ammo
	
	Features:
	- Hitscan shooting (raycast-based)
	- Weapon types (Rifle, Pistol, Shotgun, Sniper)
	- Recoil and spread
	- Ammo management and reloading
	- Damage falloff with distance
	- Headshot multipliers
	- Weapon switching
	- Muzzle flash and hit effects
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local WeaponSystem = {
	Name = "WeaponSystem",
	Version = "1.0.0",
	Type = "Weapon",
	Dependencies = {"CharacterSystem"},
	
	-- Active weapons per player
	PlayerWeapons = {},
}

-- ============================================================================
-- WEAPON CONFIGURATIONS
-- ============================================================================

local WeaponConfigs = {
	Rifle = {
		Name = "Assault Rifle",
		Damage = 25,
		HeadshotMultiplier = 2.0,
		FireRate = 0.1, -- Seconds between shots
		MagazineSize = 30,
		ReserveAmmo = 120,
		ReloadTime = 2.0,
		Range = 300,
		Spread = 2, -- Degrees
		RecoilAmount = 5,
		RecoilRecovery = 0.15,
		Automatic = true,
		DamageFalloff = {
			{Distance = 0, Multiplier = 1.0},
			{Distance = 100, Multiplier = 0.8},
			{Distance = 200, Multiplier = 0.5},
		},
	},
	
	Pistol = {
		Name = "Pistol",
		Damage = 30,
		HeadshotMultiplier = 2.5,
		FireRate = 0.2,
		MagazineSize = 12,
		ReserveAmmo = 60,
		ReloadTime = 1.5,
		Range = 150,
		Spread = 3,
		RecoilAmount = 8,
		RecoilRecovery = 0.2,
		Automatic = false,
		DamageFalloff = {
			{Distance = 0, Multiplier = 1.0},
			{Distance = 50, Multiplier = 0.7},
			{Distance = 100, Multiplier = 0.4},
		},
	},
	
	Shotgun = {
		Name = "Shotgun",
		Damage = 15, -- Per pellet
		Pellets = 8, -- Number of pellets per shot
		HeadshotMultiplier = 1.5,
		FireRate = 0.8,
		MagazineSize = 6,
		ReserveAmmo = 24,
		ReloadTime = 0.5, -- Per shell
		ReloadIndividual = true, -- Reload one shell at a time
		Range = 50,
		Spread = 15,
		RecoilAmount = 20,
		RecoilRecovery = 0.3,
		Automatic = false,
		DamageFalloff = {
			{Distance = 0, Multiplier = 1.0},
			{Distance = 20, Multiplier = 0.6},
			{Distance = 40, Multiplier = 0.2},
		},
	},
	
	Sniper = {
		Name = "Sniper Rifle",
		Damage = 80,
		HeadshotMultiplier = 3.0,
		FireRate = 1.5,
		MagazineSize = 5,
		ReserveAmmo = 25,
		ReloadTime = 3.0,
		Range = 1000,
		Spread = 0, -- Perfect accuracy when not moving
		RecoilAmount = 30,
		RecoilRecovery = 0.5,
		Automatic = false,
		DamageFalloff = {
			{Distance = 0, Multiplier = 1.0},
			{Distance = 500, Multiplier = 1.0},
		},
	},
}

-- ============================================================================
-- WEAPON CLASS
-- ============================================================================

local Weapon = {}
Weapon.__index = Weapon

function Weapon.new(weaponType, player)
	local config = WeaponConfigs[weaponType]
	if not config then
		warn("[WeaponSystem] Unknown weapon type:", weaponType)
		return nil
	end
	
	local self = setmetatable({}, Weapon)
	
	self.Player = player
	self.Config = config
	self.Type = weaponType
	
	-- Ammo
	self.MagazineAmmo = config.MagazineSize
	self.ReserveAmmo = config.ReserveAmmo
	
	-- State
	self.CanFire = true
	self.IsReloading = false
	self.IsFiring = false
	self.LastFireTime = 0
	
	-- Recoil
	self.CurrentRecoil = 0
	
	return self
end

function Weapon:Fire()
	if not self.CanFire then return false end
	if self.IsReloading then return false end
	if self.MagazineAmmo <= 0 then
		self:Reload()
		return false
	end
	
	-- Check fire rate
	local currentTime = tick()
	if currentTime - self.LastFireTime < self.Config.FireRate then
		return false
	end
	
	-- Fire weapon
	self.LastFireTime = currentTime
	self.MagazineAmmo = self.MagazineAmmo - 1
	
	-- Apply recoil
	self.CurrentRecoil = self.CurrentRecoil + self.Config.RecoilAmount
	
	-- Shoot (raycast)
	if self.Config.Pellets then
		-- Shotgun - multiple pellets
		for i = 1, self.Config.Pellets do
			self:ShootRaycast()
		end
	else
		-- Single shot
		self:ShootRaycast()
	end
	
	-- Publish fire event
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("WeaponFired", self.Player, self.Type, self.MagazineAmmo, self.ReserveAmmo)
	
	-- Visual effects (client-side)
	if RunService:IsClient() and self.Player == Players.LocalPlayer then
		self:PlayMuzzleFlash()
		self:PlayFireSound()
	end
	
	return true
end

function Weapon:ShootRaycast()
	local character = self.Player.Character
	if not character then return end
	
	local head = character:FindFirstChild("Head")
	if not head then return end
	
	-- Get camera for aiming
	local camera = workspace.CurrentCamera
	local origin = head.Position
	local direction = camera.CFrame.LookVector
	
	-- Apply spread
	local spreadRad = math.rad(self.Config.Spread)
	local randomX = (math.random() - 0.5) * spreadRad
	local randomY = (math.random() - 0.5) * spreadRad
	
	direction = (CFrame.Angles(randomX, randomY, 0) * CFrame.new(0, 0, -1)).LookVector
	direction = (camera.CFrame * CFrame.Angles(randomX, randomY, 0)).LookVector
	
	-- Raycast
	local raycastParams = RaycastParams.new()
	raycastParams.FilterDescendantsInstances = {character}
	raycastParams.FilterType = Enum.RaycastFilterType.Blacklist
	
	local result = workspace:Raycast(origin, direction * self.Config.Range, raycastParams)
	
	if result then
		self:ProcessHit(result)
	end
	
	-- Visualize shot (client-side only)
	if RunService:IsClient() and self.Player == Players.LocalPlayer then
		self:DrawBulletTracer(origin, result and result.Position or (origin + direction * self.Config.Range))
	end
end

function Weapon:ProcessHit(raycastResult)
	local hitPart = raycastResult.Instance
	local hitPosition = raycastResult.Position
	
	-- Find player that was hit
	local hitCharacter = hitPart:FindFirstAncestorOfClass("Model")
	if not hitCharacter then return end
	
	local hitPlayer = Players:GetPlayerFromCharacter(hitCharacter)
	if not hitPlayer then return end
	
	-- Don't hit yourself or teammates
	if hitPlayer == self.Player then return end
	if hitPlayer.Team == self.Player.Team and hitPlayer.Team then return end
	
	-- Calculate damage
	local baseDamage = self.Config.Damage
	
	-- Headshot check
	local isHeadshot = hitPart.Name == "Head"
	if isHeadshot then
		baseDamage = baseDamage * self.Config.HeadshotMultiplier
	end
	
	-- Distance falloff
	local distance = (hitPosition - self.Player.Character.Head.Position).Magnitude
	local falloffMultiplier = self:GetDamageFalloff(distance)
	
	local finalDamage = baseDamage * falloffMultiplier
	
	-- Apply damage (server-side only)
	if RunService:IsServer() then
		local FPVPE = require(ReplicatedStorage.FPVPE_Core)
		FPVPE.EventBus:Publish("DamagePlayer", hitPlayer, finalDamage, self.Player, self.Config.Name)
		
		if isHeadshot then
			FPVPE.EventBus:Publish("HeadshotLanded", self.Player, hitPlayer)
		end
	end
	
	-- Hit marker (client-side)
	if RunService:IsClient() and self.Player == Players.LocalPlayer then
		self:ShowHitMarker(isHeadshot)
	end
	
	-- Hit effect
	self:PlayHitEffect(hitPosition, hitPart)
end

function Weapon:GetDamageFalloff(distance)
	local falloff = self.Config.DamageFalloff
	
	-- Find which falloff range we're in
	for i = 1, #falloff - 1 do
		local current = falloff[i]
		local next = falloff[i + 1]
		
		if distance >= current.Distance and distance <= next.Distance then
			-- Interpolate between the two points
			local t = (distance - current.Distance) / (next.Distance - current.Distance)
			return current.Multiplier + (next.Multiplier - current.Multiplier) * t
		end
	end
	
	-- Beyond max range
	return falloff[#falloff].Multiplier
end

function Weapon:Reload()
	if self.IsReloading then return false end
	if self.ReserveAmmo <= 0 then return false end
	if self.MagazineAmmo >= self.Config.MagazineSize then return false end
	
	self.IsReloading = true
	self.CanFire = false
	
	local reloadTime = self.Config.ReloadTime
	
	-- Individual reload (shotgun)
	if self.Config.ReloadIndividual then
		local shellsNeeded = self.Config.MagazineSize - self.MagazineAmmo
		local shellsToLoad = math.min(shellsNeeded, self.ReserveAmmo)
		
		for i = 1, shellsToLoad do
			task.wait(reloadTime)
			if not self.IsReloading then break end -- Reload cancelled
			
			self.MagazineAmmo = self.MagazineAmmo + 1
			self.ReserveAmmo = self.ReserveAmmo - 1
			
			-- Publish ammo update
			local FPVPE = require(ReplicatedStorage.FPVPE_Core)
			FPVPE.EventBus:Publish("WeaponAmmoChanged", self.Player, self.Type, self.MagazineAmmo, self.ReserveAmmo)
		end
	else
		-- Standard reload
		task.wait(reloadTime)
		
		if self.IsReloading then
			local ammoNeeded = self.Config.MagazineSize - self.MagazineAmmo
			local ammoToReload = math.min(ammoNeeded, self.ReserveAmmo)
			
			self.MagazineAmmo = self.MagazineAmmo + ammoToReload
			self.ReserveAmmo = self.ReserveAmmo - ammoToReload
			
			-- Publish ammo update
			local FPVPE = require(ReplicatedStorage.FPVPE_Core)
			FPVPE.EventBus:Publish("WeaponAmmoChanged", self.Player, self.Type, self.MagazineAmmo, self.ReserveAmmo)
		end
	end
	
	self.IsReloading = false
	self.CanFire = true
	
	return true
end

function Weapon:CancelReload()
	self.IsReloading = false
	self.CanFire = true
end

-- ============================================================================
-- VISUAL EFFECTS (Client-Side)
-- ============================================================================

function Weapon:PlayMuzzleFlash()
	-- TODO: Add actual muzzle flash particle effect
	-- This would attach to the weapon model
end

function Weapon:PlayFireSound()
	-- TODO: Add weapon fire sound
	-- Different sounds per weapon type
end

function Weapon:DrawBulletTracer(startPos, endPos)
	-- Create bullet tracer line
	local tracer = Instance.new("Part")
	tracer.Anchored = true
	tracer.CanCollide = false
	tracer.Size = Vector3.new(0.1, 0.1, (endPos - startPos).Magnitude)
	tracer.CFrame = CFrame.lookAt(startPos, endPos) * CFrame.new(0, 0, -(endPos - startPos).Magnitude / 2)
	tracer.Material = Enum.Material.Neon
	tracer.Color = Color3.fromRGB(255, 255, 0)
	tracer.Transparency = 0.5
	tracer.Parent = workspace.CurrentCamera
	
	-- Fade out
	TweenService:Create(tracer, TweenInfo.new(0.1), {Transparency = 1}):Play()
	task.delay(0.1, function()
		tracer:Destroy()
	end)
end

function Weapon:ShowHitMarker(isHeadshot)
	-- TODO: Add UI hit marker
	-- Show different marker for headshots
	print(isHeadshot and "[HEADSHOT]" or "[HIT]")
end

function Weapon:PlayHitEffect(position, hitPart)
	-- Create impact particle
	local impact = Instance.new("Part")
	impact.Anchored = true
	impact.CanCollide = false
	impact.Size = Vector3.new(0.5, 0.5, 0.5)
	impact.Position = position
	impact.Material = Enum.Material.Neon
	impact.Color = Color3.fromRGB(255, 100, 0)
	impact.Transparency = 0.5
	impact.Parent = workspace
	
	-- Fade and destroy
	TweenService:Create(impact, TweenInfo.new(0.2), {Transparency = 1, Size = Vector3.new(1, 1, 1)}):Play()
	task.delay(0.2, function()
		impact:Destroy()
	end)
end

-- ============================================================================
-- RECOIL UPDATE
-- ============================================================================

function Weapon:UpdateRecoil(deltaTime)
	-- Recover from recoil
	if self.CurrentRecoil > 0 then
		self.CurrentRecoil = math.max(0, self.CurrentRecoil - (self.Config.RecoilRecovery * deltaTime * 100))
	end
end

-- ============================================================================
-- PLAYER WEAPON HANDLER
-- ============================================================================

local PlayerWeaponHandler = {}
PlayerWeaponHandler.__index = PlayerWeaponHandler

function PlayerWeaponHandler.new(player)
	local self = setmetatable({}, PlayerWeaponHandler)
	
	self.Player = player
	self.CurrentWeapon = nil
	self.Weapons = {} -- Loadout
	
	-- Input
	self.IsMouseDown = false
	
	return self
end

function PlayerWeaponHandler:Initialize()
	-- Give default weapons
	self:GiveWeapon("Rifle")
	self:GiveWeapon("Pistol")
	self:EquipWeapon("Rifle")
	
	-- Setup input (client-side only)
	if RunService:IsClient() and self.Player == Players.LocalPlayer then
		self:SetupInput()
	end
end

function PlayerWeaponHandler:GiveWeapon(weaponType)
	local weapon = Weapon.new(weaponType, self.Player)
	if weapon then
		self.Weapons[weaponType] = weapon
		print("[WeaponSystem] Gave", weaponType, "to", self.Player.Name)
	end
end

function PlayerWeaponHandler:EquipWeapon(weaponType)
	local weapon = self.Weapons[weaponType]
	if not weapon then
		warn("[WeaponSystem] Player doesn't have weapon:", weaponType)
		return false
	end
	
	-- Cancel reload on current weapon
	if self.CurrentWeapon then
		self.CurrentWeapon:CancelReload()
	end
	
	self.CurrentWeapon = weapon
	
	-- Publish weapon switch event
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("WeaponSwitched", self.Player, weaponType)
	
	return true
end

function PlayerWeaponHandler:SetupInput()
	-- Mouse click to shoot
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then return end
		
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			self.IsMouseDown = true
			self:TryFire()
		elseif input.KeyCode == Enum.KeyCode.R then
			if self.CurrentWeapon then
				self.CurrentWeapon:Reload()
			end
		elseif input.KeyCode == Enum.KeyCode.One then
			self:EquipWeapon("Rifle")
		elseif input.KeyCode == Enum.KeyCode.Two then
			self:EquipWeapon("Pistol")
		elseif input.KeyCode == Enum.KeyCode.Three then
			self:EquipWeapon("Shotgun")
		end
	end)
	
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			self.IsMouseDown = false
		end
	end)
end

function PlayerWeaponHandler:TryFire()
	if not self.CurrentWeapon then return end
	
	-- Fire weapon
	self.CurrentWeapon:Fire()
	
	-- Continue firing if automatic
	if self.IsMouseDown and self.CurrentWeapon.Config.Automatic then
		task.wait(self.CurrentWeapon.Config.FireRate)
		if self.IsMouseDown then
			self:TryFire()
		end
	end
end

function PlayerWeaponHandler:Update(deltaTime)
	-- Update current weapon recoil
	if self.CurrentWeapon then
		self.CurrentWeapon:UpdateRecoil(deltaTime)
	end
end

-- ============================================================================
-- FPVPE COMPONENT INTERFACE
-- ============================================================================

function WeaponSystem:Initialize(config)
	print("[WeaponSystem] Initializing...")
	
	-- Config for custom weapons
	if config and config.CustomWeapons then
		for name, weaponConfig in pairs(config.CustomWeapons) do
			WeaponConfigs[name] = weaponConfig
		end
	end
end

function WeaponSystem:Start()
	print("[WeaponSystem] Starting...")
end

function WeaponSystem:OnPlayerAdded(player)
	-- Create weapon handler
	local handler = PlayerWeaponHandler.new(player)
	handler:Initialize()
	
	self.PlayerWeapons[player] = handler
end

function WeaponSystem:OnPlayerRemoving(player)
	self.PlayerWeapons[player] = nil
end

function WeaponSystem:Update(deltaTime)
	-- Update all player weapons
	for player, handler in pairs(self.PlayerWeapons) do
		handler:Update(deltaTime)
	end
end

function WeaponSystem:Cleanup()
	print("[WeaponSystem] Cleaning up...")
	self.PlayerWeapons = {}
end

-- ============================================================================
-- PUBLIC API
-- ============================================================================

function WeaponSystem:GiveWeapon(player, weaponType)
	local handler = self.PlayerWeapons[player]
	if handler then
		handler:GiveWeapon(weaponType)
	end
end

function WeaponSystem:GetPlayerWeapon(player)
	local handler = self.PlayerWeapons[player]
	if handler then
		return handler.CurrentWeapon
	end
	return nil
end

--[[
	USAGE:
	
	FPVPE.ComponentLoader:RegisterComponent(require(script.WeaponSystem))
	
	-- Custom weapons
	FPVPE.Config.Components.WeaponSystem = {
		CustomWeapons = {
			LaserGun = {
				Name = "Laser Gun",
				Damage = 50,
				FireRate = 0.05,
				-- etc.
			}
		}
	}
]]

return WeaponSystem
