-- Fähigkeiten der Glibbs: Tempo, Sprungkraft, Gummi-Körper, dazu Speed-Booster und Turbo-Glibb.
--
-- Die Stufen liegen in PlayerData (werden gespeichert). Dieses Modul zeigt sie als Spieler-Attribute
-- an (Stufe_Tempo, Stufe_Sprung, Stufe_Gummi, TurboPass, BoosterBis, HarteLandung) und wendet sie
-- auf den Humanoid an.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local PlayerData = require(script.Parent.PlayerData)

local Faehigkeiten = {}

local remotes = nil
local turbo: { [Player]: boolean } = {}
local defs: { [string]: { id: string, name: string, maxStufe: number, proStufe: number } } = {}
for _, f in Config.Faehigkeiten do
	defs[f.id] = f
end

local function meldung(player: Player, text: string)
	if remotes and remotes.Meldung then
		remotes.Meldung:FireClient(player, text)
	end
end

local function jetzt(): number
	return workspace:GetServerTimeNow()
end

-- Abschnitt: Abfragen --------------------------------------------------------------------------

-- Gibt es eine Fähigkeit mit dieser id?
function Faehigkeiten.gibtEs(id: any): boolean
	return type(id) == "string" and defs[id] ~= nil
end

function Faehigkeiten.maxStufe(id: string): number
	local f = defs[id]
	return f and f.maxStufe or 0
end

-- Aktuelle Stufe (0, wenn die Daten noch nicht geladen sind)
function Faehigkeiten.stufe(player: Player, id: string): number
	local d = PlayerData.get(player)
	local wert = d and d.Faehigkeiten and d.Faehigkeiten[id]
	if type(wert) == "number" then
		return wert
	end
	return 0
end

function Faehigkeiten.hatTurbo(player: Player): boolean
	return turbo[player] == true
end

-- Verbleibende Booster-Sekunden (0 = kein Booster)
function Faehigkeiten.boosterRest(player: Player): number
	local bis = player:GetAttribute("BoosterBis")
	if type(bis) == "number" then
		return math.max(0, bis - jetzt())
	end
	return 0
end

-- Chance (0..1), dass das Paket beim Umplumpsen im Bauch bleibt
function Faehigkeiten.halteChance(player: Player): number
	return math.clamp(Config.GummiHalteChance * Faehigkeiten.stufe(player, "Gummi"), 0, 0.95)
end

-- Abschnitt: Anwenden --------------------------------------------------------------------------

local function zeigeAttribute(player: Player)
	for id in defs do
		player:SetAttribute("Stufe_" .. id, Faehigkeiten.stufe(player, id))
	end
	player:SetAttribute("TurboPass", turbo[player] == true)
	local gummi = defs.Gummi
	local proStufe = gummi and gummi.proStufe or 0
	player:SetAttribute("HarteLandung", Config.Ragdoll.HarteLandung + proStufe * Faehigkeiten.stufe(player, "Gummi"))
end

-- Setzt Attribute und Humanoid-Werte neu (nach Spawn, Kauf, Booster-Ende)
function Faehigkeiten.anwenden(player: Player)
	if not player.Parent then
		return
	end
	zeigeAttribute(player)

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local tempo = defs.Tempo and defs.Tempo.proStufe or 2
	local sprung = defs.Sprung and defs.Sprung.proStufe or 1.2
	local laufen = Config.Basis.Tempo + tempo * Faehigkeiten.stufe(player, "Tempo")
	if turbo[player] then
		laufen += Config.Robux.TurboBonus
	end
	if Faehigkeiten.boosterRest(player) > 0 then
		laufen += Config.Robux.BoosterBonus
	end
	-- Mit einem Baumstamm auf der Schulter geht es langsamer (Config.Holz.TrageTempo, HolzJob setzt HolzTraegt)
	if player:GetAttribute("HolzTraegt") == true then
		local holz = (Config :: any).Holz
		local faktor = if type(holz) == "table" then holz.TrageTempo else nil
		if type(faktor) == "number" and faktor == faktor and faktor > 0 and faktor <= 1 then
			laufen *= faktor
		end
	end

	humanoid.WalkSpeed = laufen
	humanoid.UseJumpPower = false
	humanoid.JumpHeight = Config.Basis.Sprung + sprung * Faehigkeiten.stufe(player, "Sprung")
end

-- Abschnitt: Ändern ----------------------------------------------------------------------------

-- Erhöht eine Fähigkeit um eine Stufe. false, wenn schon Maximalstufe oder Daten fehlen.
function Faehigkeiten.erhoehen(player: Player, id: string): boolean
	local f = defs[id]
	local d = PlayerData.get(player)
	if not f or not d then
		return false
	end
	local stufe = Faehigkeiten.stufe(player, id)
	if stufe >= f.maxStufe then
		return false
	end
	d.Faehigkeiten[id] = stufe + 1
	Faehigkeiten.anwenden(player)
	return true
end

-- Speed-Booster verlängern (läuft eine Zeit lang, auch über mehrere Käufe addiert)
function Faehigkeiten.boosterHinzufuegen(player: Player, sekunden: number)
	if type(sekunden) ~= "number" or sekunden ~= sekunden or sekunden <= 0 then
		return
	end
	local bis = jetzt() + Faehigkeiten.boosterRest(player) + sekunden
	player:SetAttribute("BoosterBis", bis)
	Faehigkeiten.anwenden(player)
end

function Faehigkeiten.setzeTurbo(player: Player, an: boolean)
	turbo[player] = an == true
	Faehigkeiten.anwenden(player)
end

-- Abschnitt: Start -----------------------------------------------------------------------------

-- Game Pass schon gekauft? (nur mit echter ID)
local function pruefeTurboPass(player: Player)
	local id = Config.Robux.TurboPassId
	if type(id) ~= "number" or id == 0 then
		return
	end
	-- Bei einem kurzen Netzwerkfehler noch einmal versuchen, sonst fehlt der gekaufte Pass die ganze
	-- Sitzung (ein neuer Kaufdialog meldet dann nur "schon gekauft" und wird nicht als Kauf gemeldet)
	for versuch = 1, 3 do
		local ok, besitzt = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, id)
		end)
		if ok then
			if besitzt and player.Parent then
				Faehigkeiten.setzeTurbo(player, true)
			end
			return
		end
		warn("[Faehigkeiten] Game-Pass-Prüfung fehlgeschlagen (Versuch " .. versuch .. "): " .. tostring(besitzt))
		if versuch < 3 then
			task.wait(2 * versuch)
		end
		if not player.Parent then
			return
		end
	end
end

local function spielerDazu(player: Player)
	if turbo[player] == nil then
		turbo[player] = false
	end
	zeigeAttribute(player)
	task.spawn(pruefeTurboPass, player)
end

function Faehigkeiten.init(r, Glibb)
	remotes = r

	Players.PlayerAdded:Connect(spielerDazu)
	for _, player in Players:GetPlayers() do
		task.spawn(spielerDazu, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		turbo[player] = nil
	end)

	PlayerData.beimLaden(Faehigkeiten.anwenden)

	Glibb.beimSpawnen(function(player: Player, character: Model)
		Faehigkeiten.anwenden(player)
		-- Sicherheitshalber noch einmal, falls beim Laden der Figur Standardwerte nachkommen
		task.delay(1, function()
			if player.Character == character then
				Faehigkeiten.anwenden(player)
			end
		end)
	end)

	-- Booster-Ablauf: jede Sekunde prüfen
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				local bis = player:GetAttribute("BoosterBis")
				if type(bis) == "number" and bis <= jetzt() then
					player:SetAttribute("BoosterBis", nil)
					Faehigkeiten.anwenden(player)
					meldung(player, "Dein Speed-Booster ist abgelaufen.")
				elseif bis ~= nil and type(bis) ~= "number" then
					player:SetAttribute("BoosterBis", nil)
				end
			end
		end
	end)
end

return Faehigkeiten
