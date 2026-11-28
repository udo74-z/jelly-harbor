-- Startpunkt auf dem Client: Anzeige, Wackeln, Umfallen.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Hud = require(script.Parent.Hud)
local Wackeln = require(script.Parent.Wackeln)

local spieler = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local ragdollEvent = remotes:WaitForChild("Ragdoll") :: RemoteEvent
local ragdollAnfrage = remotes:WaitForChild("RagdollAnfrage") :: RemoteEvent
local meldungEvent = remotes:WaitForChild("Meldung") :: RemoteEvent

Hud.start()
Wackeln.start()

meldungEvent.OnClientEvent:Connect(function(text)
	if typeof(text) == "string" then
		Hud.meldung(text)
	end
end)

-- Der Server sagt: umfallen (true) oder aufstehen (false)
ragdollEvent.OnClientEvent:Connect(function(an)
	local character = spieler.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	if an then
		humanoid.AutoRotate = false
		humanoid:ChangeState(Enum.HumanoidStateType.Physical)
	else
		humanoid.AutoRotate = true
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
end)

-- Taste R: absichtlich umplumpsen
UserInputService.InputBegan:Connect(function(eingabe, vomSpielBenutzt)
	if vomSpielBenutzt then
		return
	end
	if eingabe.KeyCode == Enum.KeyCode.R or eingabe.KeyCode == Enum.KeyCode.ButtonY then
		ragdollAnfrage:FireServer("Taste")
	end
end)

-- Harte Landung: nach schnellem Fall umplumpsen
local function beobachteFigur(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local wurzel = character:WaitForChild("HumanoidRootPart") :: BasePart
	local schnellsterFall = 0

	humanoid.StateChanged:Connect(function(_alt, neu)
		if neu == Enum.HumanoidStateType.Freefall then
			schnellsterFall = 0
			task.spawn(function()
				while humanoid:GetState() == Enum.HumanoidStateType.Freefall and wurzel.Parent do
					schnellsterFall = math.min(schnellsterFall, wurzel.AssemblyLinearVelocity.Y)
					task.wait()
				end
			end)
		elseif neu == Enum.HumanoidStateType.Landed then
			if schnellsterFall < -Config.Ragdoll.HarteLandung then
				ragdollAnfrage:FireServer("Landung")
			end
			schnellsterFall = 0
		end
	end)
end

if spieler.Character then
	task.spawn(beobachteFigur, spieler.Character)
end
spieler.CharacterAdded:Connect(beobachteFigur)
