-- Startziele: führen neue Spieler durch die ersten Minuten (Werte in Config.Startziele).
--
-- Roblox empfiehlt Spiele vor allem dann weiter, wenn neue Spieler in der ersten Minute nicht wieder gehen
-- und wiederkommen. Darum bekommt jeder neue Glibb rechts oben eine kleine Zielkarte:
--   Stufe 1  "Hol dir deinen ersten Job"     -> Navi zur Post (Bauch-Kurier), erledigt, sobald ein Job läuft
--   Stufe 2  "Verdiene deine ersten Perlen"   -> erledigt beim ersten Lohn, dazu der Willkommensbonus
--   Stufe 3  "Spare N Perlen für <Auto>"      -> Fortschrittsbalken, erledigt bei genug Perlen
--   Stufe 4  "Kauf dein erstes Auto"          -> Navi zum Autohaus, erledigt, sobald ein Auto gekauft ist
-- Gibt es (noch) kein Autohaus, heißen Stufe 3 und 4 "Spare für dein erstes Upgrade" und "Verbessere eine
-- Fähigkeit im Shop".
--
-- Der Server rechnet alles aus und schreibt es in Spieler-Attribute, der Bildschirm (src/client/Startziele.luau)
-- zeigt sie nur an:
--   StartzielStufe (number)  1..4, nil = keine Karte
--   StartzielText  (string)  Aufgabe
--   StartzielOrt   (string)  id eines Orts aus Weltkarte.Orte für "Hinführen" (fehlt = kein Knopf)
--   StartzielWert  (number)  Fortschritt (nur Stufe 3) ...
--   StartzielMax   (number)  ... von so viel
-- Gespeichert wird die erreichte Stufe im Fortschritt "Startziele" (FERTIG = alles geschafft oder ✕).
-- Über das Remote "Startziel" schickt der Bildschirm "aus" (✕ gedrückt).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local Startziele = {}

local SCHLUESSEL = "Startziele"
local FERTIG = 9
local TAKT = 0.5 -- Sekunden zwischen zwei Prüfungen
local OHNE_JOB = 4 -- Sekunden ohne Job und ohne Lohn in Stufe 2: dann wieder "Hol dir deinen ersten Job"
local ATTRIBUTE = { "StartzielStufe", "StartzielText", "StartzielOrt", "StartzielWert", "StartzielMax" }

type Zustand = {
	stufe: number,
	tiefstePerlen: number, -- kleinster Perlen-Stand seit Stufe 2 (Ausgeben soll nicht als Lohn zählen)
	ohneJobSeit: number?, -- Stufe 2: seit wann kein Job mehr läuft (Job abgebrochen -> zurück zu Stufe 1)
}

local zustaende: { [Player]: Zustand } = {}
local gestartet = false

-- Liest einen Wert aus Config.Startziele (fehlt er oder hat den falschen Typ: Standard)
local function wert(name: string, standard: any): any
	local c = (Config :: any).Startziele
	local w = if type(c) == "table" then c[name] else nil
	return if type(w) == type(standard) then w else standard
end

-- Gibt es das Autohaus (Fahrzeuge kaufen)? Dann ist das erste Auto das Ziel.
local function mitAutohaus(): boolean
	return typeof((PlayerData :: any).getFahrzeuge) == "function"
end

-- Das günstigste Auto im Autohaus: Preis und Name (oder die Werte aus der Config)
local billigstesAuto: { preis: number, name: string }? = nil
local function erstesAuto(): { preis: number, name: string }
	if billigstesAuto then
		return billigstesAuto
	end
	local preis, name = wert("AutoPreis", 300), wert("AutoName", "Tröpfchen")
	local modul = ReplicatedStorage:FindFirstChild("Shared")
	modul = modul and modul:FindFirstChild("Fahrzeugtypen")
	if modul and modul:IsA("ModuleScript") then
		local ok, typen = pcall(require, modul)
		local liste = ok and type(typen) == "table" and typen.TYPEN
		if type(liste) == "table" then
			local bester = math.huge
			for _, t in liste do
				if type(t) == "table" and type(t.preis) == "number" and t.preis > 0 and t.preis < bester then
					bester = t.preis
					preis = t.preis
					if type(t.name) == "string" then
						name = t.name
					end
				end
			end
		end
	end
	billigstesAuto = { preis = math.floor(preis), name = name }
	return billigstesAuto :: any
end

-- Preis des ersten Upgrades im Shop (ohne Autohaus)
local function upgradePreis(): number
	local preise = (Config :: any).UpgradePreise
	return if type(preise) == "table" and type(preise[1]) == "number" then preise[1] else 100
end

-- Hat der Spieler schon gekauft, worum es in Stufe 4 geht?
local function hatGekauft(player: Player): boolean
	if mitAutohaus() then
		local ok, liste = pcall((PlayerData :: any).getFahrzeuge, player)
		return ok and type(liste) == "table" and #liste > 0
	end
	local d = PlayerData.get(player)
	if d and type(d.Faehigkeiten) == "table" then
		for _, stufe in d.Faehigkeiten do
			if type(stufe) == "number" and stufe > 0 then
				return true
			end
		end
	end
	return false
end

local function zielPreis(): number
	return if mitAutohaus() then erstesAuto().preis else upgradePreis()
end

local function loescheAnzeige(player: Player)
	for _, name in ATTRIBUTE do
		player:SetAttribute(name, nil)
	end
end

-- Schreibt die Anzeige der aktuellen Stufe in die Attribute
local function zeige(player: Player, z: Zustand)
	local text, ort, w, max = nil, nil, nil, nil
	if z.stufe == 1 then
		text = "Hol dir deinen ersten Job! An der Post wartet ein Paket."
		ort = "Post"
	elseif z.stufe == 2 then
		text = "Bring den Auftrag zu Ende und verdiene deine ersten Perlen."
	elseif z.stufe == 3 then
		max = zielPreis()
		w = math.min(PlayerData.getPerlen(player), max)
		text = if mitAutohaus()
			then "Spare " .. max .. " Perlen für dein erstes Auto: " .. erstesAuto().name .. "!"
			else "Spare " .. max .. " Perlen für dein erstes Upgrade!"
	elseif z.stufe == 4 then
		if mitAutohaus() then
			text = "Geschafft! Hol dir im Autohaus dein " .. erstesAuto().name .. "."
			ort = "Autohaus"
		else
			text = "Geschafft! Öffne den Shop und verbessere Tempo, Sprung oder Gummi."
		end
	end
	player:SetAttribute("StartzielText", text)
	player:SetAttribute("StartzielOrt", ort)
	player:SetAttribute("StartzielWert", w)
	player:SetAttribute("StartzielMax", max)
	player:SetAttribute("StartzielStufe", z.stufe) -- zuletzt: der Bildschirm liest beim Wechsel alle Werte
end

local function setzeStufe(player: Player, z: Zustand, stufe: number)
	z.stufe = stufe
	PlayerData.setFortschritt(player, SCHLUESSEL, stufe)
	if stufe >= FERTIG then
		zustaende[player] = nil
		loescheAnzeige(player)
	else
		zeige(player, z)
	end
end

-- Eine Prüfung: geht es eine Stufe weiter?
local function pruefe(player: Player, z: Zustand)
	local perlen = PlayerData.getPerlen(player)
	if z.stufe <= 4 and hatGekauft(player) then
		-- Schon ein Auto (bzw. Upgrade) gekauft: der Einstieg ist geschafft
		Jobs.meldung(player, "Super! Jetzt findest du alle Jobs auf der Karte (Taste M).")
		Jobs.klang(player, "Bonus")
		setzeStufe(player, z, FERTIG)
		return
	end
	if z.stufe == 1 then
		if Jobs.aktiv(player) ~= nil then
			z.tiefstePerlen = perlen
			setzeStufe(player, z, 2)
		end
	elseif z.stufe == 2 then
		z.tiefstePerlen = math.min(z.tiefstePerlen, perlen)
		if perlen > z.tiefstePerlen then
			-- Erster Lohn! Dazu gibt es den Willkommensbonus (Stufe vorher setzen: nie doppelt)
			setzeStufe(player, z, 3)
			local bonus = math.max(0, math.floor(wert("Willkommensbonus", 100)))
			if bonus > 0 then
				PlayerData.addPerlen(player, bonus)
				Jobs.meldung(player, "Willkommensbonus: +" .. bonus .. " Perlen!")
				Jobs.klang(player, "Bonus")
			end
			zeige(player, z)
		elseif Jobs.aktiv(player) == nil then
			local jetzt = os.clock()
			z.ohneJobSeit = z.ohneJobSeit or jetzt
			if jetzt - (z.ohneJobSeit :: number) >= OHNE_JOB then
				z.ohneJobSeit = nil
				setzeStufe(player, z, 1)
			end
		else
			z.ohneJobSeit = nil
		end
	elseif z.stufe == 3 then
		if perlen >= zielPreis() then
			setzeStufe(player, z, 4)
		else
			local alt = player:GetAttribute("StartzielWert")
			local neu = math.min(perlen, zielPreis())
			if alt ~= neu then
				player:SetAttribute("StartzielWert", neu)
			end
		end
	end
end

local function beimLaden(player: Player)
	if zustaende[player] or player.Parent ~= Players then
		return
	end
	local stufe = PlayerData.getFortschritt(player, SCHLUESSEL)
	if stufe >= FERTIG then
		return
	end
	local z: Zustand = { stufe = math.clamp(stufe, 1, 4), tiefstePerlen = PlayerData.getPerlen(player) }
	zustaende[player] = z
	zeige(player, z)
end

function Startziele.init(remotes: { [string]: RemoteEvent })
	if gestartet or not wert("Aktiv", true) then
		return
	end
	gestartet = true

	local remote = remotes and remotes.Startziel
	if remote then
		remote.OnServerEvent:Connect(function(player, was)
			local z = zustaende[player]
			if was == "aus" and z then
				setzeStufe(player, z, FERTIG)
			end
		end)
	end

	Players.PlayerRemoving:Connect(function(player)
		zustaende[player] = nil
	end)
	PlayerData.beimLaden(beimLaden)

	task.spawn(function()
		while true do
			task.wait(TAKT)
			for player, z in zustaende do
				if player.Parent ~= Players then
					zustaende[player] = nil
					continue
				end
				local ok, fehler = pcall(pruefe, player, z)
				if not ok then
					warn("[Startziele] " .. tostring(fehler))
				end
			end
		end
	end)
end

return Startziele
