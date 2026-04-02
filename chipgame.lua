local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Main = {}
Main.__index = Main

local instances = {}

local QuestService = require(ServerScriptService.Server.Services.QuestService)
local Data = require(script.Parent.Data)
local Networking = require(ReplicatedStorage.Packages.Networking)

function Main.new(host, opponent, hostColor, tableModel)
	local self = setmetatable({}, Main)

	self.Host = host
	self.Opponent = opponent
	self.HostBombs = nil
	self.OpponentBombs = nil
	self.Turn = nil
	self.Winner = nil
	self.Loser = nil
	self.Started = false
	self.BeginPlacement = 0

	self.MatchData = {
		HostColor = hostColor,
		TableModel = tableModel,
		Players = { Host = host, Opponent = opponent },
		Profiles = {
			HostProfile = Data.Get(host).Data,
			OpponentProfile = Data.Get(opponent).Data,
		},
		Clickers = {},
	}

	instances[host.UserId] = self
	instances[opponent.UserId] = self

	return self
end

Networking.server:On("AllBombsPlaced", function(player, locations)
	local self = instances[player.UserId]
	if not self then
		return
	end
	if self.Turn then
		return
	end

	if player == self.Host then
		self.HostBombs = locations
	elseif player == self.Opponent then
		self.OpponentBombs = locations
	end

	if self.HostBombs and self.OpponentBombs then
		self.CurrentPlayer = self.Opponent
		self.Turn = true
		if self.CurrentPlayer.Character.Humanoid.Health <= 0 then
			self.Loser = self.CurrentPlayer
			self.Winner = self.CurrentPlayer == self.Host and self.Opponent or self.Host
			self:End()
		end
		Networking.server:Send(
			self.MatchData.Players,
			"Turn",
			{ CurrentPlayer = self.CurrentPlayer, MatchData = self.MatchData }
		)
	end
end)

local function emitExplosion(ExplosionName, char)
	local explosion = ReplicatedStorage.Assets.Explosions:FindFirstChild(ExplosionName):Clone()
	explosion.Parent = workspace
	explosion.CFrame = char:GetPivot()
	for i, v in explosion:GetDescendants() do
		RunService.Heartbeat:Wait()
		if v:IsA("ParticleEmitter") then
			v:Emit(v:GetAttribute("EmitCount"))
		end
	end
	local audio = ReplicatedStorage.Audio.Explosion:Clone()
	audio.Parent = char
	audio:Play()
	Debris:AddItem(audio, audio.TimeLength + 1)
end

Networking.server:On("ChosenSquare", function(player, square)
	local self = instances[player.UserId]
	if not self then
		return
	end
	if player ~= self.CurrentPlayer then
		return
	end
	if self.Winner then
		return
	end
	local character = player.Character or player.CharacterAdded:Wait()
	local hum = character:FindFirstChild("Humanoid")
	if not hum then
		return
	end
	hum.Died:Once(function()
		if self.Winner then
			return
		end
		local winner = (player == self.Host) and self.Opponent or self.Host
		local loser = player
		self.Loser = loser
		self.Winner = winner
		self:End()
	end)

	local nextPlayer = (self.CurrentPlayer == self.Host) and self.Opponent or self.Host
	local enemyBombs = (player == self.Host) and self.OpponentBombs or self.HostBombs

	local brainrot = self.MatchData.TableModel.Brainrots:FindFirstChild(square)
	local brainrotPart = brainrot.Model

	local rightHand = character:FindFirstChild("RightHand")

	local motor6D = Instance.new("Motor6D")
	motor6D.Part0 = rightHand
	motor6D.Part1 = brainrotPart
	motor6D.Parent = rightHand

	local animator = hum:FindFirstChild("Animator")
	animator:LoadAnimation(ReplicatedStorage.Assets.Animations.EatR15):Play()

	task.wait(3)

	if enemyBombs and table.find(enemyBombs, square) then
		task.spawn(function()
			table.remove(enemyBombs, table.find(enemyBombs, square))
			local bombOwner = (player == self.Host) and self.Opponent or self.Host
			local equippedExplosion = Data.Get(bombOwner).Data.EquippedExplosion

			print(equippedExplosion)
			emitExplosion(equippedExplosion, character)
			hum:TakeDamage(34)
		end)
	end

	brainrot:Destroy()
	motor6D:Destroy()

	task.wait(1.5)
	self.CurrentPlayer = nextPlayer
	Networking.server:Send(
		self.MatchData.Players,
		"Turn",
		{ CurrentPlayer = self.CurrentPlayer, MatchData = self.MatchData }
	)

	if self.MatchData.Clickers[square] then
		self.MatchData.Clickers[square]:Destroy()
		self.MatchData.Clickers[square] = nil
	end
end)

local function spawnBrainrots(data, colorName)
	local HostEquippedBrainrot = data.MatchData.Profiles["HostProfile"].EquippedBrainrot
	local OpponentEquippedBrainrot = data.MatchData.Profiles["OpponentProfile"].EquippedBrainrot

	local colorFolder = data.MatchData.TableModel.Table:FindFirstChild(colorName)
	if not colorFolder then
		return
	end

	local equippedName = (data.MatchData.HostColor == colorName) and OpponentEquippedBrainrot or HostEquippedBrainrot

	local template = ReplicatedStorage.Assets.Brainrots:FindFirstChild(equippedName)
	if not template then
		return
	end

	for _, card in colorFolder:GetChildren() do
		card.Name = colorName .. card.Name
		local brainrotModel = template:Clone()
		brainrotModel.Parent = data.MatchData.TableModel:FindFirstChild("Brainrots")
		brainrotModel:PivotTo(card.CFrame)
		brainrotModel.Name = card.Name
		brainrotModel:AddTag("BrainrotTemp")
		local clickDetector = Instance.new("ClickDetector")
		clickDetector.Parent = card
		data.MatchData.Clickers[card.Name] = clickDetector
	end
end

function Main:End()
	for i, player in self.MatchData.Players do
		local character = player.Character or player.CharacterAdded:Wait()
		if character then
			character.Humanoid.Jump = true
			character.Humanoid.Health = 100
		end
	end
	for i, clicker in self.MatchData.TableModel.Table.Blue:GetChildren() do
		clicker:ClearAllChildren()
	end
	for i, clicker in self.MatchData.TableModel.Table.Red:GetChildren() do
		clicker:ClearAllChildren()
	end
	self.MatchData.TableModel.Brainrots:ClearAllChildren()
	table.clear(self.MatchData.Clickers)

	local loserProfile = Data.Get(self.Loser)
	if self.Loser then
		self.Loser:SetAttribute("PreviousWinStreak", Data.Get(self.Loser).Data.WinStreak) -- used to prompt for restore streak
		if loserProfile then
			loserProfile.Data.WinStreak = 0
		end
	end

	local winnerProfile = Data.Get(self.Winner)
	winnerProfile.Data.Money += 100
	winnerProfile.Data.WinStreak += 1
	winnerProfile.Data.Wins += 1
	-- 2x WinStreak
	if table.find(winnerProfile.Data.Gamepasses, 1694874428) then
		winnerProfile.Data.WinStreak += 1
	end
	-- 2x Money
	if table.find(winnerProfile.Data.Gamepasses, 1694562662) then
		winnerProfile.Data.Money += 100
	end
	-- 2x wins
	if table.find(winnerProfile.Data.Gamepasses, 1694748525) then
		winnerProfile.Data.Wins += 1
	end
	local moneyBoost = winnerProfile.Data.Boosts["Money"]
	if moneyBoost then
		local remaining = moneyBoost.TimeLeft

		if moneyBoost.StartTime then
			remaining -= (time() - moneyBoost.StartTime)
		end

		if remaining > 0 then
			winnerProfile.Data.Money += 100
		else
			-- Expired, clean it up
			winnerProfile.Data.Boosts["Money"] = nil
		end
	end
	local success, isFriend = pcall(function()
		return self.Winner:IsFriendsWithAsync(self.Loser.UserId)
	end)
	if not success then
		warn(isFriend)
	end
	if isFriend then
		QuestService:AddProgress(self.Winner, "DuelFriend", 1)
		QuestService:AddProgress(self.Loser, "DuelFriend", 1)
	end
	QuestService:AddProgress(self.Winner, "WinDuel", 1)
	Networking.server:Send(self.Winner, "DataUpdate", winnerProfile.Data)
	Networking.server:Send({ self.Host, self.Opponent }, "EndGame", self.MatchData.TableModel.Name)
	instances[self.Host.UserId] = nil
	instances[self.Opponent.UserId] = nil
end

Players.PlayerRemoving:Connect(function(player)
	if instances[player.UserId] then
		if player == instances[player.UserId].Host then
			instances[player.UserId].Winner = instances[player.UserId].Opponent
			instances[player.UserId].Loser = instances[player.UserId].Host
		elseif player == instances[player.UserId].Opponent then
			instances[player.UserId].Winner = instances[player.UserId].Host
			instances[player.UserId].Loser = instances[player.UserId].Opponent
		end

		instances[player.UserId]:End()
	end
end)

function Main:BeginBombPlacement()
	if self.Started then
		return
	end
	self.Started = true
	spawnBrainrots(self, "Red")
	spawnBrainrots(self, "Blue")
	Networking.server:Send({ self.Host, self.Opponent }, "BeginBombPlacement", self.MatchData)
end

return Main
