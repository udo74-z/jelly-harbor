-- Rennen: Beschleunigungsrennen auf der Rennbahn (Zone "Rennbahn", Maße in Shared/Rennbahn.luau).
--
-- Ablauf (alles auf dem Server, die Zeiten kommen aus Workspace:GetServerTimeNow()):
--   Frei     -> ein Auto steht still in einer Startbox: dieser Fahrer ist "bereit" auf seiner Bahn
--   Sammeln  -> SAMMELN Sekunden warten, damit Gegner in die anderen Boxen fahren können
--   Ampel    -> Bereit-Lichter an, dann Gelb 1, 2, 3 und Grün zur Zeit GruenUm (die Lichter schaltet jeder
--               Client selbst zu dieser Server-Zeit, so sehen alle Grün gleichzeitig). Startlinie vor Grün
--               überfahren = Frühstart.
--   Rennen   -> je Auto: Zeit von der Startlinie bis zur Ziellinie (zwischen zwei Messungen genau
--               eingerechnet), Reaktion = Startlinie minus Grün, Tempo im Ziel. Wer zuerst im Ziel ist,
--               gewinnt. Bahn verlassen, Aussteigen oder zu lange brauchen = raus.
--   Ergebnis -> Anzeige über den Bahnen, Bestenliste, Perlen, Bestzeit je Autotyp (Fortschritt
--               "Renn_<Typ>" in Tausendstel). Nach NACHLAUF Sekunden ist die Bahn wieder frei.
--
-- Der Zustand steht als Attribute an ReplicatedStorage.RennbahnZustand (für Client/Rennen.luau):
--   Phase ("Frei", "Sammeln", "Ampel", "Rennen", "Ergebnis"), SammelnBis, AmpelAn, GruenUm (Server-Zeiten),
--   Bahn1..Bahn4 (Status: "bereit", "faehrt", "ziel", "fruehstart", "raus") und Name1..Name4.
-- Am Spieler: RennBahn (Nummer, solange er mitfährt) und RennStart (Server-Zeit an der Startlinie).
-- Das Ergebnis bekommt jeder Fahrer über das Remote "Rennen" ({ art = "ergebnis", ... }).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Fahrzeugtypen = require(ReplicatedStorage.Shared.Fahrzeugtypen)
local Rennbahn = require(ReplicatedStorage.Shared.Rennbahn)
local Fahrzeuge = require(script.Parent.Fahrzeuge)
local PlayerData = require(script.Parent.PlayerData)

local Rennen = {}

local R = Rennbahn
local BAHNEN = #R.BAHNEN
local START_FRIST = 5 -- so lange nach Grün darf ein Auto stehen bleiben, dann ist es raus
local BESTENLISTE_PLAETZE = 5

type Teilnehmer = {
	player: Player,
	model: Model,
	typId: string,
	status: string, -- "bereit", "faehrt", "ziel", "fruehstart", "raus"
	grund: string?, -- warum raus
	letzteX: number?,
	letzteT: number?,
	startZeit: number?,
	zielZeit: number?,
	zeit: number?,
	reaktion: number?,
	tempo: number?,
}

local zustand = {
	phase = "Frei",
	sammelnBis = 0,
	ampelAn = 0,
	gruenUm = 0,
	ergebnisBis = 0,
	bahnen = {} :: { [number]: Teilnehmer? },
	teilnehmerZahl = 0,
}
local gesperrt: { [Player]: boolean } = {} -- nach "nicht losgefahren": erst wieder, wenn er die Box verlässt
local bestenliste: { { name: string, auto: string, zeit: number, userId: number } } = {}
local anzeige: Folder? = nil
local remote: RemoteEvent? = nil
local gestartet = false

----------------------------------------------------------------------
-- Helfer
----------------------------------------------------------------------

local function jetzt(): number
	return Workspace:GetServerTimeNow()
end

local function wurzelVon(model: Model): BasePart?
	local w = model.PrimaryPart or model:FindFirstChild("Fahrgestell")
	if w and w:IsA("BasePart") and w.Parent then
		return w
	end
	return nil
end

local function tempoVon(teil: BasePart): number
	local ok, v = pcall(function()
		return teil.AssemblyLinearVelocity
	end)
	if ok and typeof(v) == "Vector3" then
		return Vector3.new(v.X, 0, v.Z).Magnitude
	end
	return 0
end

-- Das Auto, das dieser Spieler gerade selbst fährt (nil: läuft, sitzt hinten oder fährt nicht)
local function eigenesAuto(player: Player): (Model?, BasePart?)
	if not Fahrzeuge.istFahrer(player) then
		return nil, nil
	end
	local model = Fahrzeuge.fahrzeugVon(player)
	if not model then
		return nil, nil
	end
	return model, wurzelVon(model)
end

local function autoName(typId: string): string
	local typ = Fahrzeugtypen.get(typId)
	return typ and typ.name or typId
end

local function setzeAnzeige(name: string, wert: any)
	if anzeige then
		anzeige:SetAttribute(name, wert)
	end
end

local function bahnAnzeigen()
	for i = 1, BAHNEN do
		local t = zustand.bahnen[i]
		setzeAnzeige("Bahn" .. i, t and t.status or nil)
		setzeAnzeige("Name" .. i, t and t.player.DisplayName or nil)
	end
end

local function phaseSetzen(phase: string)
	zustand.phase = phase
	setzeAnzeige("Phase", phase)
end

-- Text auf einer Tafel der Rennbahn (Tag "RennTafel") setzen: alle SurfaceGuis des Teils
local function tafelText(art: string, bahn: number?, text: string)
	for _, tafel in CollectionService:GetTagged("RennTafel") do
		if tafel:GetAttribute("Art") == art and (bahn == nil or tafel:GetAttribute("Bahn") == bahn) then
			for _, gui in tafel:GetChildren() do
				local t = gui:IsA("SurfaceGui") and gui:FindFirstChild("Text")
				if t and t:IsA("TextLabel") then
					t.Text = text
				end
			end
		end
	end
end

local function bestenlisteZeigen()
	local zeilen = { "BESTZEITEN" }
	if #bestenliste == 0 then
		table.insert(zeilen, "Noch keine. Fahr die erste!")
	end
	for i, e in bestenliste do
		table.insert(zeilen, string.format("%d. %s  %s (%s)", i, R.zeitText(e.zeit), e.name, e.auto))
	end
	tafelText("Bestenliste", nil, table.concat(zeilen, "\n"))
end

-- Eintrag in die Bestenliste des Servers (je Spieler nur die beste Zeit)
local function inBestenliste(player: Player, typId: string, zeit: number): boolean
	for i, e in bestenliste do
		if e.userId == player.UserId then
			if zeit >= e.zeit then
				return false
			end
			table.remove(bestenliste, i)
			break
		end
	end
	table.insert(
		bestenliste,
		{ name = player.DisplayName, auto = autoName(typId), zeit = zeit, userId = player.UserId }
	)
	table.sort(bestenliste, function(a, b)
		return a.zeit < b.zeit
	end)
	while #bestenliste > BESTENLISTE_PLAETZE do
		table.remove(bestenliste)
	end
	for _, e in bestenliste do
		if e.userId == player.UserId then
			return true
		end
	end
	return false
end

local function spielerZuruecksetzen(player: Player)
	player:SetAttribute("RennBahn", nil)
	player:SetAttribute("RennStart", nil)
end

----------------------------------------------------------------------
-- Phasen
----------------------------------------------------------------------

-- Frei und Sammeln: wer steht still in welcher Startbox?
local function startboxenPruefen()
	-- weg, wer nicht mehr in seiner Box steht oder ausgestiegen ist
	for i = 1, BAHNEN do
		local t = zustand.bahnen[i]
		if t then
			local model, w = eigenesAuto(t.player)
			if model ~= t.model or not w or R.boxBei(w.Position.X, w.Position.Z) ~= i then
				zustand.bahnen[i] = nil
				spielerZuruecksetzen(t.player)
			end
		end
	end
	-- dazu, wer neu still in einer freien Box steht
	for _, player in Players:GetPlayers() do
		local model, w = eigenesAuto(player)
		local bahn = w and R.boxBei(w.Position.X, w.Position.Z)
		if not bahn then
			gesperrt[player] = nil
			continue
		end
		if gesperrt[player] or zustand.bahnen[bahn] or player:GetAttribute("RennBahn") then
			continue
		end
		if model and w and tempoVon(w) <= R.STILL then
			local typId = Fahrzeuge.typVon(model) or "?"
			zustand.bahnen[bahn] = {
				player = player,
				model = model,
				typId = typId,
				status = "bereit",
			}
			player:SetAttribute("RennBahn", bahn)
		end
	end
end

local function anzahlTeilnehmer(): number
	local n = 0
	for i = 1, BAHNEN do
		if zustand.bahnen[i] then
			n += 1
		end
	end
	return n
end

local function raus(t: Teilnehmer, grund: string)
	if t.status == "bereit" or t.status == "faehrt" then
		t.status = "raus"
		t.grund = grund
	end
end

-- Ein Auto in Ampel- oder Rennphase messen
local function messen(t: Teilnehmer, bahn: number, zeit: number)
	if t.status ~= "bereit" and t.status ~= "faehrt" then
		return
	end
	local model, w = eigenesAuto(t.player)
	if not t.player.Parent or model ~= t.model or not w then
		raus(t, "ausgestiegen")
		return
	end
	local pos = w.Position
	local x0, t0 = t.letzteX, t.letzteT
	t.letzteX, t.letzteT = pos.X, zeit
	-- Nur wer ganz in einer fremden Bahn fährt oder die Rennbahn verlässt, ist raus (Schlenker sind erlaubt)
	local S = R.STREIFEN
	local daneben = math.abs(pos.Z - R.BAHNEN[bahn]) > R.SPUR or pos.Z < S.z0 or pos.Z > S.z1
	if daneben and pos.X > R.START_X and pos.X < R.ZIEL_X then
		raus(t, "Bahn verlassen")
		return
	end
	if not x0 or not t0 then
		return
	end
	if t.status == "bereit" then
		local ueber = R.durchfahrt(R.START_X, t0, x0, zeit, pos.X)
		if ueber then
			if zustand.phase ~= "Rennen" or ueber < zustand.gruenUm then
				t.status = "fruehstart"
				return
			end
			t.status = "faehrt"
			t.startZeit = ueber
			t.reaktion = ueber - zustand.gruenUm
			t.player:SetAttribute("RennStart", ueber)
		elseif zustand.phase == "Rennen" and zeit > zustand.gruenUm + START_FRIST then
			raus(t, "nicht losgefahren")
			gesperrt[t.player] = true
		end
	end
	if t.status == "faehrt" then
		local ziel = R.durchfahrt(R.ZIEL_X, t0, x0, zeit, pos.X)
		if ziel and t.startZeit then
			t.status = "ziel"
			t.zielZeit = ziel
			t.zeit = ziel - t.startZeit
			t.tempo = tempoVon(w)
		elseif zeit > zustand.gruenUm + R.HOECHSTZEIT then
			raus(t, "zu langsam")
		end
	end
end

-- Alle fertig: Plätze, Perlen, Bestzeiten, Anzeigen
local function auswerten()
	local imZiel: { Teilnehmer } = {}
	for i = 1, BAHNEN do
		local t = zustand.bahnen[i]
		if t and t.status == "ziel" then
			table.insert(imZiel, t)
		end
	end
	table.sort(imZiel, function(a, b)
		return (a.zielZeit or math.huge) < (b.zielZeit or math.huge)
	end)
	local platzVon: { [Teilnehmer]: number } = {}
	for platz, t in imZiel do
		platzVon[t] = platz
	end
	local listeGeaendert = false
	for i = 1, BAHNEN do
		local t = zustand.bahnen[i]
		if not t then
			tafelText("Bahn", i, "Bahn " .. i)
			continue
		end
		local player = t.player
		local platz = platzVon[t]
		local sieger = platz == 1 and zustand.teilnehmerZahl >= 2
		local perlen = 0
		local neueBest = false
		local alteBest: number? = nil
		if t.status == "ziel" and t.zeit then
			perlen = R.PERLEN_ZIEL + (if sieger then R.PERLEN_SIEG else 0)
			local name = R.bestzeitName(t.typId)
			local alt = PlayerData.getFortschritt(player, name)
			alteBest = if alt > 0 then alt / 1000 else nil
			local neu = math.floor(t.zeit * 1000 + 0.5)
			if alt == 0 or neu < alt then
				neueBest = PlayerData.setFortschritt(player, name, neu)
			end
			if player.Parent and inBestenliste(player, t.typId, t.zeit) then
				listeGeaendert = true
			end
			tafelText(
				"Bahn",
				i,
				string.format(
					"%s%s  %d km/h",
					if sieger then "🏆 " else "",
					R.zeitText(t.zeit),
					Fahrzeugtypen.kmh(t.tempo or 0)
				)
			)
		elseif t.status == "fruehstart" then
			tafelText("Bahn", i, "FRÜHSTART")
		else
			tafelText("Bahn", i, "RAUS")
		end
		if perlen > 0 and player.Parent then
			PlayerData.addPerlen(player, perlen)
		end
		if remote and player.Parent then
			remote:FireClient(player, {
				art = "ergebnis",
				bahn = i,
				status = t.status,
				grund = t.grund,
				zeit = t.zeit,
				reaktion = t.reaktion,
				kmh = if t.tempo then Fahrzeugtypen.kmh(t.tempo) else nil,
				platz = platz,
				von = zustand.teilnehmerZahl,
				sieger = sieger,
				perlen = perlen,
				neueBest = neueBest,
				alteBest = alteBest,
				auto = autoName(t.typId),
			})
		end
	end
	if listeGeaendert then
		bestenlisteZeigen()
	end
end

local function rennenBeenden()
	for i = 1, BAHNEN do
		local t = zustand.bahnen[i]
		if t then
			spielerZuruecksetzen(t.player)
		end
		zustand.bahnen[i] = nil
	end
	zustand.teilnehmerZahl = 0
	bahnAnzeigen()
	phaseSetzen("Frei")
end

local function schritt()
	local zeit = jetzt()
	local phase = zustand.phase
	if phase == "Frei" or phase == "Sammeln" then
		startboxenPruefen()
		local n = anzahlTeilnehmer()
		if n == 0 then
			if phase ~= "Frei" then
				phaseSetzen("Frei")
			end
		elseif phase == "Frei" then
			zustand.sammelnBis = zeit + R.SAMMELN
			setzeAnzeige("SammelnBis", zustand.sammelnBis)
			phaseSetzen("Sammeln")
		elseif zeit >= zustand.sammelnBis then
			-- Ampel an: ab jetzt fährt mit, wer in einer Box steht
			zustand.teilnehmerZahl = n
			zustand.ampelAn = zeit
			zustand.gruenUm = zeit + R.VORLAUF + R.gelbVorGruen(1)
			setzeAnzeige("AmpelAn", zustand.ampelAn)
			setzeAnzeige("GruenUm", zustand.gruenUm)
			for i = 1, BAHNEN do
				local t = zustand.bahnen[i]
				if t then
					local _, w = eigenesAuto(t.player)
					t.letzteX = w and w.Position.X or nil
					t.letzteT = zeit
					tafelText("Bahn", i, t.player.DisplayName)
				else
					tafelText("Bahn", i, "")
				end
			end
			phaseSetzen("Ampel")
		end
		bahnAnzeigen()
		return
	end
	if phase == "Ampel" or phase == "Rennen" then
		if phase == "Ampel" and zeit >= zustand.gruenUm then
			phaseSetzen("Rennen")
		end
		local offen = 0
		for i = 1, BAHNEN do
			local t = zustand.bahnen[i]
			if t then
				messen(t, i, zeit)
				if t.status == "bereit" or t.status == "faehrt" then
					offen += 1
				end
			end
		end
		bahnAnzeigen()
		if offen == 0 then
			auswerten()
			zustand.ergebnisBis = zeit + R.NACHLAUF
			phaseSetzen("Ergebnis")
		end
		return
	end
	if phase == "Ergebnis" and zeit >= zustand.ergebnisBis then
		rennenBeenden()
	end
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

-- Für Tests: Zustand lesen und einen Schritt von Hand machen
Rennen._test = {
	zustand = zustand,
	schritt = schritt,
	bestenliste = bestenliste,
}

function Rennen.init(remotes: { [string]: RemoteEvent })
	if gestartet then
		return
	end
	gestartet = true
	remote = remotes.Rennen
	local ordner = Instance.new("Folder")
	ordner.Name = "RennbahnZustand"
	ordner:SetAttribute("Phase", "Frei")
	ordner.Parent = ReplicatedStorage
	anzeige = ordner
	-- Tafeln beschriften, sobald die Rennbahn steht (sie wird nach dem Server-Start gebaut)
	task.spawn(function()
		for _ = 1, 120 do
			if #CollectionService:GetTagged("RennTafel") > 0 then
				break
			end
			task.wait(1)
		end
		bestenlisteZeigen()
	end)
	Players.PlayerRemoving:Connect(function(player)
		gesperrt[player] = nil
		for i = 1, BAHNEN do
			local t = zustand.bahnen[i]
			if t and t.player == player then
				if zustand.phase == "Frei" or zustand.phase == "Sammeln" then
					zustand.bahnen[i] = nil
				else
					raus(t, "weg")
				end
			end
		end
	end)
	RunService.Heartbeat:Connect(function()
		local ok, fehler = pcall(schritt)
		if not ok then
			warn("[Rennen] " .. tostring(fehler))
		end
	end)
end

return Rennen
