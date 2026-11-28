-- Startpunkt auf dem Client: Anzeige, Shop, Wackeln, Effekte, Kamera, Stimmung, Leben, Umfallen.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Effekte = require(script.Parent.Effekte)
local Hud = require(script.Parent.Hud)
local Kamera = require(script.Parent.Kamera)
local Leben = require(script.Parent.Leben)
local ShopUi = require(script.Parent.ShopUi)
local Stimmung = require(script.Parent.Stimmung)
local Wackeln = require(script.Parent.Wackeln)

local spieler = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local ragdollEvent = remotes:WaitForChild("Ragdoll") :: RemoteEvent
local ragdollAnfrage = remotes:WaitForChild("RagdollAnfrage") :: RemoteEvent
local meldungEvent = remotes:WaitForChild("Meldung") :: RemoteEvent

-- Jedes System einzeln starten: Ein Fehler in einem Teil soll die anderen nicht aufhalten
for name, system in {
	Hud = Hud,
	ShopUi = ShopUi,
	Wackeln = Wackeln,
	Effekte = Effekte,
	Kamera = Kamera,
	Stimmung = Stimmung,
	Leben = Leben,
} do
	local ok, fehler = pcall(system.start)
	if not ok then
		warn("[Jelly Harbor] " .. name .. " konnte nicht starten: " .. tostring(fehler))
	end
end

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

-- Ab welcher Fallgeschwindigkeit man beim Landen umplumpst.
-- Der Server setzt den Wert als Attribut (die Fähigkeit "Gummi-Körper" erhöht ihn).
local function landeSchwelle(): number
	local wert = spieler:GetAttribute("HarteLandung")
	if typeof(wert) == "number" then
		return wert
	end
	return Config.Ragdoll.HarteLandung
end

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
			if schnellsterFall < -landeSchwelle() then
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
