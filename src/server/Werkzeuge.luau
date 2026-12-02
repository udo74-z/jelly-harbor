-- Werkzeug-Stufen (Axt und Spitzhacke), Rekorde und Zähler der Jobs mit Countdown (Holzfäller, Bergwerk).
--
-- Die Werte liegen in PlayerData (Fortschritt) und werden gespeichert. Dieses Modul zeigt sie als
-- Spieler-Attribute für den Client (JobUhr.luau, Bergbau.luau):
--   Werkzeug_Axt, Werkzeug_Hacke (Stufe 0 .. 4), RekordHolz, RekordErz, ErzGesamt
-- An den Werkbänken (Tag "WerkzeugBank", Attribut Werkzeug = "Axt" oder "Hacke") gibt es den Prompt
-- "verbessern": Er kostet Perlen (Config.Werkzeuge) und hebt die Stufe um eins. Den Text des Prompts
-- (nächste Stufe und Preis) setzt jeder Client für sich (JobUhr.luau).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local Werkzeuge = {}

local TAG_BANK = "WerkzeugBank"
local ARTEN = { "Axt", "Hacke" }
-- Gespeicherte Zahlen (PlayerData.Fortschritt), die auch als Attribut beim Spieler stehen
local ZAEHLER = { "RekordHolz", "RekordErz", "ErzGesamt" }
local NAME = { Axt = "Axt", Hacke = "Spitzhacke" }

-- Wer seine Stufe gerade verbessert hat: Rückrufe der Jobs (färben das Werkzeug in der Hand neu)
local beimVerbessernListe: { (Player, string, number) -> () } = {}
local gestartet = false

-- Abschnitt: Stufen lesen ------------------------------------------------------------------------

local function stufen(art: string): { { [string]: any } }
	local w = (Config :: any).Werkzeuge
	local liste = if type(w) == "table" then w[art] else nil
	return if type(liste) == "table" and #liste > 0 then liste else { { name = art, schaden = 1, pause = 0.3 } }
end

-- Höchste Stufe (0 = nur das Start-Werkzeug)
function Werkzeuge.maxStufe(art: string): number
	return #stufen(art) - 1
end

-- Stufe des Spielers (0 .. maxStufe)
function Werkzeuge.stufe(player: Player, art: string): number
	return math.clamp(PlayerData.getFortschritt(player, art), 0, Werkzeuge.maxStufe(art))
end

-- Eintrag aus Config.Werkzeuge für die Stufe des Spielers
function Werkzeuge.daten(player: Player, art: string): { [string]: any }
	return stufen(art)[Werkzeuge.stufe(player, art) + 1]
end

local function zahl(x: any, standard: number): number
	return if type(x) == "number" and x == x and math.abs(x) ~= math.huge then x else standard
end

-- So viel zieht ein Hieb von der Härte ab (mindestens 0,1)
function Werkzeuge.schaden(player: Player, art: string): number
	return math.max(0.1, zahl(Werkzeuge.daten(player, art).schaden, 1))
end

-- Sekunden zwischen zwei Hieben, die zählen (Config-Wert; der Server lässt 15 % Luft fürs Netz)
function Werkzeuge.pause(player: Player, art: string): number
	return math.max(0.05, zahl(Werkzeuge.daten(player, art).pause, 0.3))
end

-- Wie viele Hiebe braucht etwas mit dieser Härte?
function Werkzeuge.hiebe(player: Player, art: string, haerte: number): number
	return math.max(1, math.ceil(haerte / Werkzeuge.schaden(player, art) - 1e-6))
end

-- Farbe der Schneide bzw. des Hacken-Kopfs (nil = Standard)
function Werkzeuge.farbe(player: Player, art: string): Color3?
	local f = Werkzeuge.daten(player, art).farbe
	return if typeof(f) == "Color3" then f else nil
end

-- Abschnitt: Zähler und Rekorde ------------------------------------------------------------------

local function zeige(player: Player)
	if not player.Parent then
		return
	end
	for _, art in ARTEN do
		player:SetAttribute("Werkzeug_" .. art, Werkzeuge.stufe(player, art))
	end
	for _, name in ZAEHLER do
		player:SetAttribute(name, PlayerData.getFortschritt(player, name))
	end
end

function Werkzeuge.zaehler(player: Player, name: string): number
	return PlayerData.getFortschritt(player, name)
end

-- Zähler erhöhen (z. B. ErzGesamt); liefert den neuen Wert
function Werkzeuge.zaehlerDazu(player: Player, name: string, dazu: number): number
	local neu = PlayerData.getFortschritt(player, name) + math.max(0, math.floor(dazu))
	if PlayerData.setFortschritt(player, name, neu) then
		player:SetAttribute(name, neu)
	end
	return PlayerData.getFortschritt(player, name)
end

-- Neuer Rekord? Merkt ihn sich und liefert true und den alten Rekord
function Werkzeuge.rekord(player: Player, name: string, wert: number): (boolean, number)
	local alt = PlayerData.getFortschritt(player, name)
	if wert > alt and PlayerData.setFortschritt(player, name, wert) then
		player:SetAttribute(name, wert)
		return true, alt
	end
	return false, alt
end

-- Abschnitt: Werkbank ----------------------------------------------------------------------------

function Werkzeuge.beimVerbessern(fn: (Player, string, number) -> ())
	table.insert(beimVerbessernListe, fn)
end

local function verbessern(player: Player, bank: BasePart, art: string)
	if not Jobs.nahGenug(player, bank.Position, 14) then
		return
	end
	if not PlayerData.get(player) then
		Jobs.meldung(player, "Dein Spielstand lädt noch. Versuch es gleich nochmal!")
		Jobs.klang(player, "Nein")
		return
	end
	local stufe = Werkzeuge.stufe(player, art)
	if stufe >= Werkzeuge.maxStufe(art) then
		Jobs.meldung(
			player,
			string.format("Deine %s ist schon die beste, die es gibt!", Werkzeuge.daten(player, art).name)
		)
		Jobs.klang(player, "Nein")
		return
	end
	local naechste = stufen(art)[stufe + 2]
	local preis = math.max(0, math.floor(zahl(naechste.preis, 0)))
	if not PlayerData.ausgeben(player, preis) then
		Jobs.meldung(
			player,
			string.format(
				"Die %s kostet %d Perlen. Dir fehlen noch %d.",
				tostring(naechste.name),
				preis,
				preis - PlayerData.getPerlen(player)
			)
		)
		Jobs.klang(player, "Nein")
		return
	end
	PlayerData.setFortschritt(player, art, stufe + 1)
	zeige(player)
	Jobs.klang(player, "Gekauft")
	Jobs.meldung(
		player,
		string.format("Neue %s! Jetzt brauchst du weniger Schläge und schwingst schneller.", tostring(naechste.name))
	)
	for _, fn in beimVerbessernListe do
		local ok, fehler = pcall(fn, player, art, stufe + 1)
		if not ok then
			warn("[Werkzeuge] " .. tostring(fehler))
		end
	end
end

local function neueBank(bank: Instance)
	if not bank:IsA("BasePart") or bank:FindFirstChild("VerbessernPrompt") then
		return
	end
	local art = bank:GetAttribute("Werkzeug")
	if art ~= "Axt" and art ~= "Hacke" then
		warn("[Werkzeuge] Werkbank ohne gültiges Attribut Werkzeug: " .. bank:GetFullName())
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "VerbessernPrompt"
	prompt.ActionText = NAME[art] .. " verbessern"
	prompt.ObjectText = if art == "Axt" then "Werkbank" else "Schmiede"
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("Werkzeug", art)
	prompt.Parent = bank
	prompt.Triggered:Connect(function(player)
		local ok, fehler = pcall(verbessern, player, bank :: BasePart, art)
		if not ok then
			warn("[Werkzeuge] verbessern: " .. tostring(fehler))
		end
	end)
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function Werkzeuge.init()
	if gestartet then
		return
	end
	gestartet = true
	PlayerData.beimLaden(zeige)
	CollectionService:GetInstanceAddedSignal(TAG_BANK):Connect(function(bank)
		local ok, fehler = pcall(neueBank, bank)
		if not ok then
			warn("[Werkzeuge] " .. tostring(fehler))
		end
	end)
	for _, bank in CollectionService:GetTagged(TAG_BANK) do
		local ok, fehler = pcall(neueBank, bank)
		if not ok then
			warn("[Werkzeuge] " .. tostring(fehler))
		end
	end
	for _, player in Players:GetPlayers() do
		if PlayerData.get(player) then
			task.spawn(zeige, player)
		end
	end
end

-- Nur für Tests: Stufe direkt setzen (ohne Perlen)
function Werkzeuge._setzeStufe(player: Player, art: string, stufe: number)
	PlayerData.setFortschritt(player, art, math.clamp(math.floor(stufe), 0, Werkzeuge.maxStufe(art)))
	zeige(player)
end

return Werkzeuge
