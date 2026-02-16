--[[
	FPVPE Official Component: TeamDeathmatch
	Team-based deathmatch game mode
	
	Features:
	- Team-based kill scoring
	- Multiple win conditions (score limit, time limit)
	- Round management integration
	- Score tracking and announcements
	- Sudden death overtime
	- Match statistics
	- MVP tracking
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local TeamDeathmatch = {
	Name = "TeamDeathmatch",
	Version = "1.0.0",
	Type = "GameMode",
	Dependencies = {"CharacterSystem"},
	
	-- Match state
	MatchActive = false,
	CurrentRound = 0,
	
	-- Scores
	TeamScores = {
		Red = 0,
		Blue = 0,
	},
	
	-- Player stats
	PlayerStats = {},
	
	-- Match history
	MatchHistory = {},
}

-- ============================================================================
-- CONFIGURATION
-- ============================================================================

local DefaultConfig = {
	-- Win conditions
	ScoreLimit = 50, -- First team to this score wins
	TimeLimit = 300, -- Round time in seconds (0 = no limit)
	
	-- Scoring
	KillPoints = 1, -- Points for a kill
	AssistPoints = 0, -- Points for an assist (0 = no points)
	HeadshotBonus = 0, -- Bonus points for headshot
	MultiKillBonus = true, -- Award bonus for multi-kills
	
	-- Multi-kill settings
	MultiKillWindow = 4, -- Seconds to get next kill for multi-kill
	DoubleKillBonus = 1,
	TripleKillBonus = 2,
	QuadKillBonus = 3,
	
	-- Overtime
	EnableOvertime = true, -- If tied at time limit, play until tie is broken
	OvertimeMessage = "OVERTIME - Next point wins!",
	
	-- Round settings
	AutoStartRounds = true, -- Start rounds automatically
	RoundStartDelay = 5, -- Countdown before round
	RoundEndDelay = 10, -- Time to show results
	
	-- Announcements
	AnnounceKillStreak = true, -- Announce kill streaks
	AnnounceLeadChange = true, -- Announce when team takes the lead
	AnnounceMultiKill = true, -- Announce multi-kills
	
	-- Kill streaks
	KillStreaks = {
		{Kills = 3, Name = "Killing Spree"},
		{Kills = 5, Name = "Rampage"},
		{Kills = 10, Name = "Unstoppable"},
		{Kills = 15, Name = "Legendary"},
	},
}

-- ============================================================================
-- PLAYER STATS TRACKING
-- ============================================================================

local PlayerStat = {}
PlayerStat.__index = PlayerStat

function PlayerStat.new(player)
	local self = setmetatable({}, PlayerStat)
	
	self.Player = player
	self.Kills = 0
	self.Deaths = 0
	self.Assists = 0
	self.Score = 0
	self.Headshots = 0
	self.KillStreak = 0
	self.BestKillStreak = 0
	self.MultiKills = 0
	self.LastKillTime = 0
	self.KillsInWindow = 0
	
	return self
end

function PlayerStat:AddKill(isHeadshot)
	self.Kills = self.Kills + 1
	self.KillStreak = self.KillStreak + 1
	
	if isHeadshot then
		self.Headshots = self.Headshots + 1
	end
	
	-- Track best kill streak
	if self.KillStreak > self.BestKillStreak then
		self.BestKillStreak = self.KillStreak
	end
	
	-- Multi-kill tracking
	local currentTime = tick()
	if currentTime - self.LastKillTime <= TeamDeathmatch.Config.MultiKillWindow then
		self.KillsInWindow = self.KillsInWindow + 1
	else
		self.KillsInWindow = 1
	end
	self.LastKillTime = currentTime
	
	-- Award score
	local points = TeamDeathmatch.Config.KillPoints
	
	if isHeadshot and TeamDeathmatch.Config.HeadshotBonus > 0 then
		points = points + TeamDeathmatch.Config.HeadshotBonus
	end
	
	-- Multi-kill bonus
	if TeamDeathmatch.Config.MultiKillBonus and self.KillsInWindow >= 2 then
		if self.KillsInWindow == 2 then
			points = points + TeamDeathmatch.Config.DoubleKillBonus
		elseif self.KillsInWindow == 3 then
			points = points + TeamDeathmatch.Config.TripleKillBonus
		elseif self.KillsInWindow >= 4 then
			points = points + TeamDeathmatch.Config.QuadKillBonus
		end
	end
	
	self.Score = self.Score + points
	
	return points
end

function PlayerStat:AddDeath()
	self.Deaths = self.Deaths + 1
	self.KillStreak = 0
	self.KillsInWindow = 0
end

function PlayerStat:AddAssist()
	self.Assists = self.Assists + 1
	
	if TeamDeathmatch.Config.AssistPoints > 0 then
		self.Score = self.Score + TeamDeathmatch.Config.AssistPoints
	end
end

function PlayerStat:GetKDA()
	local deaths = math.max(1, self.Deaths)
	return (self.Kills + (self.Assists * 0.5)) / deaths
end

function PlayerStat:Reset()
	self.Kills = 0
	self.Deaths = 0
	self.Assists = 0
	self.Score = 0
	self.Headshots = 0
	self.KillStreak = 0
	self.BestKillStreak = 0
	self.MultiKills = 0
	self.LastKillTime = 0
	self.KillsInWindow = 0
end

-- ============================================================================
-- GAME MODE LOGIC
-- ============================================================================

function TeamDeathmatch:StartMatch()
	print("[TeamDeathmatch] Starting match!")
	
	self.MatchActive = true
	self.CurrentRound = self.CurrentRound + 1
	
	-- Reset scores
	self.TeamScores.Red = 0
	self.TeamScores.Blue = 0
	
	-- Reset player stats
	for _, stats in pairs(self.PlayerStats) do
		stats:Reset()
	end
	
	-- Publish event
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("MatchStarted", self.CurrentRound)
end

function TeamDeathmatch:EndMatch(winningTeam, reason)
	print("[TeamDeathmatch] Match ended! Winner:", winningTeam or "None", "Reason:", reason)
	
	self.MatchActive = false
	
	-- Save match history
	local matchData = {
		Round = self.CurrentRound,
		Winner = winningTeam,
		Reason = reason,
		Scores = {
			Red = self.TeamScores.Red,
			Blue = self.TeamScores.Blue,
		},
		MVP = self:GetMVP(),
		Timestamp = os.time(),
	}
	table.insert(self.MatchHistory, matchData)
	
	-- Publish event
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("MatchEnded", winningTeam, reason, matchData)
	
	-- Tell GameLoop to end round
	FPVPE.EventBus:Publish("RequestRoundEnd", reason, winningTeam)
end

function TeamDeathmatch:CheckWinConditions()
	if not self.MatchActive then return end
	
	local redScore = self.TeamScores.Red
	local blueScore = self.TeamScores.Blue
	
	-- Check score limit
	if self.Config.ScoreLimit > 0 then
		if redScore >= self.Config.ScoreLimit then
			self:EndMatch("Red", "Score Limit Reached")
			return
		elseif blueScore >= self.Config.ScoreLimit then
			self:EndMatch("Blue", "Score Limit Reached")
			return
		end
	end
end

function TeamDeathmatch:OnTimeUp()
	if not self.MatchActive then return end
	
	local redScore = self.TeamScores.Red
	local blueScore = self.TeamScores.Blue
	
	if redScore == blueScore then
		-- Tie - check if overtime enabled
		if self.Config.EnableOvertime then
			print("[TeamDeathmatch] OVERTIME!")
			local FPVPE = require(ReplicatedStorage.FPVPE_Core)
			FPVPE.EventBus:Publish("OvertimeStarted")
			FPVPE.EventBus:Publish("Announcement", self.Config.OvertimeMessage, Color3.fromRGB(255, 165, 0))
			-- Match continues, next point wins
		else
			self:EndMatch(nil, "Time Up - Tie")
		end
	elseif redScore > blueScore then
		self:EndMatch("Red", "Time Up - Red Leads")
	else
		self:EndMatch("Blue", "Time Up - Blue Leads")
	end
end

-- ============================================================================
-- EVENT HANDLERS
-- ============================================================================

function TeamDeathmatch:OnPlayerKilled(killer, victim, weapon)
	if not self.MatchActive then return end
	if not killer or not victim then return end
	
	-- Get stats
	local killerStats = self.PlayerStats[killer]
	local victimStats = self.PlayerStats[victim]
	
	if not killerStats or not victimStats then return end
	
	-- Update victim stats
	victimStats:AddDeath()
	
	-- Don't award points for suicide or team kill
	if killer == victim then
		print("[TeamDeathmatch]", victim.Name, "committed suicide")
		return
	end
	
	if killer.Team == victim.Team and killer.Team then
		print("[TeamDeathmatch]", killer.Name, "team killed", victim.Name)
		return
	end
	
	-- Update killer stats
	local isHeadshot = weapon and string.find(weapon, "Head") -- Simple headshot detection
	local points = killerStats:AddKill(isHeadshot)
	
	-- Add points to team
	local killerTeam = killer.Team and killer.Team.Name
	if killerTeam and self.TeamScores[killerTeam] then
		local oldScore = self.TeamScores[killerTeam]
		self.TeamScores[killerTeam] = self.TeamScores[killerTeam] + points
		
		-- Announce lead change
		if self.Config.AnnounceLeadChange then
			local otherTeam = killerTeam == "Red" and "Blue" or "Red"
			if oldScore <= self.TeamScores[otherTeam] and self.TeamScores[killerTeam] > self.TeamScores[otherTeam] then
				self:AnnounceLeadChange(killerTeam)
			end
		end
		
		-- Update scoreboard
		local FPVPE = require(ReplicatedStorage.FPVPE_Core)
		FPVPE.EventBus:Publish("ScoreUpdated", killerTeam, self.TeamScores[killerTeam])
	end
	
	-- Announce kill streak
	if self.Config.AnnounceKillStreak then
		self:CheckKillStreak(killer, killerStats.KillStreak)
	end
	
	-- Announce multi-kill
	if self.Config.AnnounceMultiKill and killerStats.KillsInWindow >= 2 then
		self:AnnounceMultiKill(killer, killerStats.KillsInWindow)
	end
	
	-- Check win conditions
	self:CheckWinConditions()
end

function TeamDeathmatch:OnPlayerAssist(assisters, victim)
	if not self.MatchActive then return end
	
	for _, assister in ipairs(assisters) do
		local stats = self.PlayerStats[assister]
		if stats then
			stats:AddAssist()
		end
	end
end

-- ============================================================================
-- ANNOUNCEMENTS
-- ============================================================================

function TeamDeathmatch:CheckKillStreak(player, streak)
	-- Find matching kill streak
	for _, streakData in ipairs(self.Config.KillStreaks) do
		if streak == streakData.Kills then
			self:Announce(player.Name .. " is on a " .. streakData.Name .. "!", Color3.fromRGB(255, 215, 0))
			break
		end
	end
end

function TeamDeathmatch:AnnounceMultiKill(player, killCount)
	local message
	if killCount == 2 then
		message = player.Name .. " got a DOUBLE KILL!"
	elseif killCount == 3 then
		message = player.Name .. " got a TRIPLE KILL!"
	elseif killCount >= 4 then
		message = player.Name .. " got a QUAD KILL!"
	end
	
	if message then
		self:Announce(message, Color3.fromRGB(255, 100, 0))
	end
end

function TeamDeathmatch:AnnounceLeadChange(teamName)
	local color = teamName == "Red" and Color3.fromRGB(255, 0, 0) or Color3.fromRGB(0, 0, 255)
	self:Announce(teamName:upper() .. " TEAM TAKES THE LEAD!", color)
end

function TeamDeathmatch:Announce(message, color)
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	FPVPE.EventBus:Publish("GameAnnouncement", message, color or Color3.fromRGB(255, 255, 255))
	print("[TeamDeathmatch]", message)
end

-- ============================================================================
-- STATISTICS
-- ============================================================================

function TeamDeathmatch:GetMVP()
	local mvp = nil
	local highestScore = 0
	
	for player, stats in pairs(self.PlayerStats) do
		if stats.Score > highestScore then
			highestScore = stats.Score
			mvp = player
		end
	end
	
	return mvp
end

function TeamDeathmatch:GetTeamStats(teamName)
	local totalKills = 0
	local totalDeaths = 0
	local players = {}
	
	for player, stats in pairs(self.PlayerStats) do
		if player.Team and player.Team.Name == teamName then
			totalKills = totalKills + stats.Kills
			totalDeaths = totalDeaths + stats.Deaths
			table.insert(players, {
				Player = player,
				Stats = stats,
			})
		end
	end
	
	return {
		Kills = totalKills,
		Deaths = totalDeaths,
		Players = players,
		Score = self.TeamScores[teamName] or 0,
	}
end

function TeamDeathmatch:GetMatchSummary()
	return {
		Round = self.CurrentRound,
		Active = self.MatchActive,
		Scores = {
			Red = self.TeamScores.Red,
			Blue = self.TeamScores.Blue,
		},
		MVP = self:GetMVP(),
		RedTeam = self:GetTeamStats("Red"),
		BlueTeam = self:GetTeamStats("Blue"),
	}
end

-- ============================================================================
-- FPVPE COMPONENT INTERFACE
-- ============================================================================

function TeamDeathmatch:Initialize(config)
	print("[TeamDeathmatch] Initializing...")
	
	-- Server-side only
	if not RunService:IsServer() then return end
	
	-- Merge config
	self.Config = DefaultConfig
	if config then
		for key, value in pairs(config) do
			self.Config[key] = value
		end
	end
	
	-- Subscribe to events
	local FPVPE = require(ReplicatedStorage.FPVPE_Core)
	
	FPVPE.EventBus:Subscribe("PlayerKilled", function(killer, victim, weapon)
		self:OnPlayerKilled(killer, victim, weapon)
	end)
	
	FPVPE.EventBus:Subscribe("PlayerAssist", function(assisters, victim)
		self:OnPlayerAssist(assisters, victim)
	end)
	
	FPVPE.EventBus:Subscribe("RoundStarted", function(roundNumber)
		self:StartMatch()
	end)
	
	FPVPE.EventBus:Subscribe("RoundUpdate", function(timeRemaining)
		-- Check if time is up
		if timeRemaining <= 0 then
			self:OnTimeUp()
		end
	end)
	
	FPVPE.EventBus:Subscribe("HeadshotLanded", function(shooter, victim)
		-- Already handled in OnPlayerKilled
	end)
end

function TeamDeathmatch:Start()
	print("[TeamDeathmatch] Starting...")
end

function TeamDeathmatch:OnPlayerAdded(player)
	if not RunService:IsServer() then return end
	
	-- Create player stats
	local stats = PlayerStat.new(player)
	self.PlayerStats[player] = stats
	
	print("[TeamDeathmatch] Player added:", player.Name)
end

function TeamDeathmatch:OnPlayerRemoving(player)
	if not RunService:IsServer() then return end
	
	self.PlayerStats[player] = nil
end

function TeamDeathmatch:Update(deltaTime)
	-- No per-frame updates needed
end

function TeamDeathmatch:Cleanup()
	print("[TeamDeathmatch] Cleaning up...")
	self.MatchActive = false
	self.PlayerStats = {}
	self.TeamScores = {Red = 0, Blue = 0}
end

-- ============================================================================
-- PUBLIC API
-- ============================================================================

-- Get player statistics
function TeamDeathmatch:GetPlayerStats(player)
	local stats = self.PlayerStats[player]
	if stats then
		return {
			Kills = stats.Kills,
			Deaths = stats.Deaths,
			Assists = stats.Assists,
			Score = stats.Score,
			KDA = stats:GetKDA(),
			Headshots = stats.Headshots,
			BestStreak = stats.BestKillStreak,
		}
	end
	return nil
end

-- Get current scores
function TeamDeathmatch:GetScores()
	return {
		Red = self.TeamScores.Red,
		Blue = self.TeamScores.Blue,
	}
end

-- Force end match
function TeamDeathmatch:ForceEndMatch(winningTeam)
	self:EndMatch(winningTeam, "Forced End")
end

--[[
	USAGE:
	
	-- Register component
	FPVPE.ComponentLoader:RegisterComponent(require(script.TeamDeathmatch))
	
	-- Configure
	FPVPE.Config.Components.TeamDeathmatch = {
		ScoreLimit = 50,
		TimeLimit = 300,
		KillPoints = 1,
		EnableOvertime = true,
		AnnounceKillStreak = true,
		MultiKillBonus = true,
	}
	
	-- Use API
	local tdm = FPVPE.ComponentLoader:GetComponent("TeamDeathmatch")
	local stats = tdm:GetPlayerStats(player)
	print("Player KDA:", stats.KDA)
	
	local scores = tdm:GetScores()
	print("Red:", scores.Red, "Blue:", scores.Blue)
]]

return TeamDeathmatch
