-- Startpunkt auf dem Client: Klänge, Startmusik, Anzeige, Shop, Navigation, Karte, Wackeln, Effekte, Kamera, Stimmung,
-- Leben, drehende Teile (Riesenrad, Karussell, Windräder), Lobby-Anzeige (Fähren), Zeitungsrunde,
-- Holzfäller-Effekte, Inselboot, Schatzsuche, Cocktailbar/Eisdiele, Mitfahren (Riesenrad, Karussell),
-- Gleitschirm, Autos (Fahren, Autohaus), Rennbahn und Umfallen.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Spielmodus = require(Shared:WaitForChild("Spielmodus"))
local Autohaus = require(script.Parent.Autohaus)
local Bergbau = require(script.Parent.Bergbau)
local Drehteile = require(script.Parent.Drehteile)
local Effekte = require(script.Parent.Effekte)
local Fahren = require(script.Parent.Fahren)
local Gleitschirm = require(script.Parent.Gleitschirm)
local GruppeUi = require(script.Parent.GruppeUi)
local Holzfaeller = require(script.Parent.Holzfaeller)
local Inselboot = require(script.Parent.Inselboot)
local Mitfahren = require(script.Parent.Mitfahren)
local Rennen = require(script.Parent.Rennen)
local Hud = require(script.Parent.Hud)
local JobUhr = require(script.Parent.JobUhr)
local Kamera = require(script.Parent.Kamera)
local Klaenge = require(script.Parent.Klaenge)
local Karte = require(script.Parent.Karte)
local Leben = require(script.Parent.Leben)
local LobbyUi = require(script.Parent.LobbyUi)
local Navi = require(script.Parent.Navi)
local Lieferdienst = require(script.Parent.Lieferdienst)
local Schatzsuche = require(script.Parent.Schatzsuche)
local Leckereien = require(script.Parent.Leckereien)
local ShopUi = require(script.Parent.ShopUi)
local KleiderschrankUi = require(script.Parent.KleiderschrankUi)
local Startmusik = require(script.Parent.Startmusik)
local Startziele = require(script.Parent.Startziele)
local Zuhause = require(script.Parent.Zuhause)
local Stimmung = require(script.Parent.Stimmung)
local Tastenpfad = require(script.Parent.Tastenpfad)
local Ueberraschungen = require(script.Parent.Ueberraschungen)
local Wackeln = require(script.Parent.Wackeln)
local ZeitungUi = require(script.Parent.ZeitungUi)

local spieler = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local ragdollEvent = remotes:WaitForChild("Ragdoll") :: RemoteEvent
local ragdollAnfrage = remotes:WaitForChild("RagdollAnfrage") :: RemoteEvent
local meldungEvent = remotes:WaitForChild("Meldung") :: RemoteEvent

-- In der Lobby (Fähranleger) gibt es keine Welt und darum keine Karte.
-- In Studio gibt es beides: Dort schaltet LobbyUi die Karte je nach Aufenthaltsort an und aus.
local inLobbyServer = Spielmodus.get() == "Lobby"

-- Jedes System einzeln starten (in dieser Reihenfolge, Klänge und Anzeige zuerst):
-- Ein Fehler in einem Teil soll die anderen nicht aufhalten.
-- Die Klänge kommen vor den Fenstern, damit Shop, Lobby und Karte gleich Töne machen können.
-- Die Karte kommt zuletzt: Sie zeichnet sich über viele Bilder hinweg und würde die anderen aufhalten.
-- Die Navigation startet direkt davor (die Karte zeigt ihre Route); ihr Straßennetz baut sie im Hintergrund.
local SYSTEME = {
	{ "Klaenge", Klaenge },
	{ "Startmusik", Startmusik }, -- Titelmusik beim Spielstart (lädt im Hintergrund)
	{ "Hud", Hud },
	{ "ShopUi", ShopUi },
	{ "KleiderschrankUi", KleiderschrankUi },
	{ "LobbyUi", LobbyUi },
	{ "Wackeln", Wackeln },
	{ "Effekte", Effekte },
	{ "Kamera", Kamera },
	{ "Stimmung", Stimmung },
	{ "Leben", Leben },
	{ "Drehteile", Drehteile },
	-- Die Festland-Jobs mit eigenem Client-Teil (nicht im Lobby-Server, dort gibt es keine Welt)
	{ "ZeitungUi", if inLobbyServer then nil else ZeitungUi },
	{ "Holzfaeller", if inLobbyServer then nil else Holzfaeller },
	{ "Bergbau", if inLobbyServer then nil else Bergbau },
	{ "Tastenpfad", if inLobbyServer then nil else Tastenpfad },
	{ "Inselboot", if inLobbyServer then nil else Inselboot },
	{ "Mitfahren", if inLobbyServer then nil else Mitfahren },
	{ "Gleitschirm", if inLobbyServer then nil else Gleitschirm },
	{ "Schatzsuche", if inLobbyServer then nil else Schatzsuche },
	{ "Leckereien", if inLobbyServer then nil else Leckereien },
	-- Fahrbare Autos und das Autohaus (Infokarte, "Meine Autos")
	{ "Fahren", if inLobbyServer then nil else Fahren },
	{ "Autohaus", if inLobbyServer then nil else Autohaus },
	{ "Rennen", if inLobbyServer then nil else Rennen },
	{ "JobUhr", if inLobbyServer then nil else JobUhr },
	{ "Navi", if inLobbyServer then nil else Navi },
	-- Gelee-Lieferjob: Navigation zur nächsten Adresse startet von selbst
	{ "Lieferdienst", if inLobbyServer then nil else Lieferdienst },
	-- Zielkarte für neue Spieler (braucht die Navigation für "Hinführen")
	{ "Startziele", if inLobbyServer then nil else Startziele },
	-- Knopf "Nach Hause" (Navigation zum eigenen Grundstück in der Glibbwiese)
	{ "Zuhause", if inLobbyServer then nil else Zuhause },
	-- Gruppen-Knopf "🤝": Freunde einladen, Jobs zusammen machen
	{ "GruppeUi", if inLobbyServer then nil else GruppeUi },
	-- Goldene Bohnen, Trampolin, Muschel-Töne, Konfetti, Glühwürmchen
	{ "Ueberraschungen", if inLobbyServer then nil else Ueberraschungen },
	{ "Karte", if inLobbyServer then nil else Karte },
}
for _, eintrag in SYSTEME do
	local name, system = eintrag[1], eintrag[2]
	if not system then
		continue
	end
	local ok, fehler = pcall(system.start)
	if not ok then
		warn("[Jelly Harbor] " .. name .. " konnte nicht starten: " .. tostring(fehler))
	end
end

-- Die Roblox-Spielerliste oben rechts würde den Shop-Knopf verdecken. Das Spiel zeigt die
-- Mitspieler selbst (Namensschilder über den Glibbs). Klappt das Abschalten nicht, ist es egal.
pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.PlayerList, false)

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

-- Wie schnell man nach einem ganz normalen Sprung auf ebenem Boden wieder aufkommt (Studs/s).
-- Mit viel Sprungkraft (Stufe 5: über 70 Studs/s) wäre das sonst schon eine "harte Landung".
local function sprungTempo(humanoid: Humanoid): number
	local ok, wert = pcall(function()
		if humanoid.UseJumpPower then
			return humanoid.JumpPower
		end
		return math.sqrt(2 * workspace.Gravity * humanoid.JumpHeight)
	end)
	return if ok and typeof(wert) == "number" and wert == wert then wert else 0
end

-- Ab welcher Fallgeschwindigkeit man beim Landen umplumpst.
-- Der Server setzt den Wert als Attribut (die Fähigkeit "Gummi-Körper" erhöht ihn).
-- Ein normaler Sprung bringt einen nie zum Plumpsen: Die Schwelle liegt immer deutlich darüber.
local function landeSchwelle(humanoid: Humanoid): number
	-- Nach dem Pudding-Trampolin landet man eine Weile weich (setzt Ueberraschungen.luau nur hier im Client)
	local weich = spieler:GetAttribute("WeichLandenBis")
	if typeof(weich) == "number" and os.clock() < weich then
		return math.huge
	end
	local wert = spieler:GetAttribute("HarteLandung")
	local schwelle = if typeof(wert) == "number" then wert else Config.Ragdoll.HarteLandung
	return math.max(schwelle, sprungTempo(humanoid) * 1.25)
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
			if schnellsterFall < -landeSchwelle(humanoid) then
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
