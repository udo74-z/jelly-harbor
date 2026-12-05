-- Lobby-Logik: Einsteigen in die Fähren am Wackelkai, Countdown, Ablegen, Teleport in ein eigenes
-- Spiel, Nachspielen der Fahrt in Studio, Rückfahrt aus der Stadt und die Grenze von 5 Glibbs pro Spiel.
--
-- So läuft eine Fahrt (Modus "Lobby", veröffentlichtes Spiel):
--   1. Wer auf dem Deck einer Fähre steht, ist an Bord. Der Erste ist Kapitän, ein Countdown läuft.
--   2. Beim Ablegen wird die Gruppe festgehalten. Alle bekommen "Abfahrt" (Fahrt-Bildschirm).
--   3. Der Server reserviert einen eigenen Server (TeleportService:ReserveServer) und schickt die
--      ganze Gruppe dorthin (TeleportService:TeleportAsync). Dort ist der Modus "Spiel".
-- In Studio gibt es keine Teleports: Dort wird die Gruppe nur in die Stadt versetzt.
--
-- Wichtig gegen Datenverlust: In der Lobby wird nie gespeichert (PlayerData nurLesen). Vor jedem
-- Teleport aus einem Spiel zurück zur Lobby wird der Spielstand mit PlayerData.speichernJetzt gesichert.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local Lobby = {}

-- Abschnitt: Einstellungen ---------------------------------------------------------------------

local TAKT = 0.25 -- so oft (Sekunden) werden alle Fähren geprüft
local ABSCHIED = 2 -- Sekunden in "Ablegen", bevor das Boot losfährt
local TELEPORT_VERZOEGERUNG = 1.6 -- frühestens so lange nach "Abfahrt" wird teleportiert (Bildschirm)
local NACHSPIEL_VERZOEGERUNG = 1.2 -- Studio: so lange nach "Abfahrt" wird versetzt
local SOFORT_ABLEGEN = 3 -- "Jetzt ablegen": noch so viele Sekunden
local VERSUCHE = 3 -- Versuche für ReserveServer, TeleportAsync und pro Spieler nach TeleportInitFailed
local TELEPORT_WAECHTER = 30 -- ist ein Spieler so lange nach dem Teleport noch da, gilt er als gescheitert
local MELDUNG_PAUSE = 4 -- "Fähre ist voll" höchstens alle so viele Sekunden an denselben Spieler
local ANFRAGE_PAUSE = 1 -- höchstens eine "Ablegen"-Anfrage pro Sekunde und Spieler
local STADT_STANDARD = Vector3.new(0, 10, 22) -- falls die Stadt keinen Spawn hat
-- Wer schon an Bord ist, bleibt es auch knapp neben der Deck-Box (sonst flackert "an Bord" an der
-- Kante) und beim Springen: Die Box ist nur etwa 8 hoch, ein Sprung (JumpHeight 7,2, mit Upgrades bis
-- über 13) trägt die HumanoidRootPart deutlich darüber hinaus.
local RAND_BLEIBEN = 0.75
local SPRUNG_HOEHE = 18

local TEXT_VOLL = "Diese Fähre ist voll. Nimm einfach die nächste!"
local TEXT_LEGT_AB = "Diese Fähre legt gerade ab. Nimm einfach die nächste!"
local TEXT_FEHLER = "Die Fahrt hat leider nicht geklappt. Versuch es gleich noch einmal!"
local TEXT_SPEICHERN = "Dein Spielstand konnte gerade nicht gesichert werden. Versuch es gleich noch einmal!"
local TEXT_SPIEL_VOLL = "Dieses Spiel ist voll (höchstens %d Glibbs). Die Fähre bringt dich zurück zum Wackelkai."
local NAME_RUECKFAHRT = "Fähre zum Wackelkai"

-- Liest eine Zahl aus Config.Lobby. Fehlt sie oder ist sie unsinnig, gilt der Standard.
local function zahl(name: string, standard: number, minimum: number, maximum: number): number
	local lobby = (Config :: any).Lobby
	local wert = if type(lobby) == "table" then lobby[name] else nil
	if type(wert) ~= "number" or wert ~= wert then
		return standard
	end
	return math.clamp(wert, minimum, maximum)
end

local function schalter(name: string, standard: boolean): boolean
	local lobby = (Config :: any).Lobby
	local wert = if type(lobby) == "table" then lobby[name] else nil
	if type(wert) ~= "boolean" then
		return standard
	end
	return wert
end

local function maxSpieler(): number
	return math.floor(zahl("MaxSpieler", 5, 1, 50))
end

-- Abschnitt: Zustand ---------------------------------------------------------------------------

type Faehre = {
	Nummer: number,
	Name: string,
	Farbe: Color3,
	Boot: Model,
	Deck: CFrame,
	DeckGroesse: Vector3,
	Steg: CFrame,
	Schild: TextLabel?,
}

type FaehrenZustand = {
	daten: Faehre,
	zustand: string, -- "Wartet", "Einsteigen", "Ablegen", "Unterwegs"
	anBord: { Player }, -- in der Reihenfolge des Einsteigens (der Erste ist Kapitän)
	abfahrt: number, -- Server-Zeit des Ablegens (0 = kein Countdown)
	fahrt: number, -- Server-Zeit, zu der das Boot losgefahren ist (0 = liegt am Anleger)
	schildText: string,
	schildZeit: number,
}

local modus = "Spiel"
local istStudio = false
local remotes: { [string]: RemoteEvent } = {}
local lobbyErgebnis: any = nil
local weltErgebnis: any = nil
local playerData: any = nil
local faehren: { FaehrenZustand } = {}

local unterwegs: { [Player]: boolean } = {} -- Spieler, die gerade fahren (Teleport oder Nachspielen)
local letzteMeldung: { [Player]: number } = {}
local letzteAnfrage: { [Player]: number } = {}

-- Teleports, die noch laufen: Spieler -> Angaben für einen neuen Versuch
type TeleportAuftrag = {
	optionen: TeleportOptions,
	versuche: number,
	ziel: string, -- "Spiel" oder "Lobby"
	faehre: FaehrenZustand?,
	kennung: number,
}
local auftraege: { [Player]: TeleportAuftrag } = {}
local naechsteKennung = 0

-- Abschnitt: Kleine Helfer ---------------------------------------------------------------------

local function jetzt(): number
	return Workspace:GetServerTimeNow()
end

local function sende(player: Player, ...)
	local remote = remotes.Lobby
	if remote and player.Parent == Players then
		local ok, fehler = pcall(remote.FireClient, remote, player, ...)
		if not ok then
			warn("[Lobby] Senden an " .. player.Name .. " fehlgeschlagen: " .. tostring(fehler))
		end
	end
end

local function meldung(player: Player, text: string)
	local remote = remotes.Meldung
	if remote and player.Parent == Players then
		pcall(remote.FireClient, remote, player, text)
	end
end

local function imSpiel(player: Player): boolean
	return player.Parent == Players
end

-- HumanoidRootPart und Humanoid einer lebenden Figur (sonst nil)
local function lebendeFigur(player: Player): (Model?, BasePart?, Humanoid?)
	local figur = player.Character
	if not figur or not figur.Parent then
		return nil, nil, nil
	end
	local wurzel = figur:FindFirstChild("HumanoidRootPart")
	local humanoid = figur:FindFirstChildOfClass("Humanoid")
	if not wurzel or not wurzel:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return nil, nil, nil
	end
	return figur, wurzel, humanoid
end

-- Stellt eine Figur mit den Füßen auf "fuss" (CFrame: Fußpunkt und Blickrichtung).
-- Die HumanoidRootPart landet über dem Fußpunkt, der Rest der Figur wandert mit.
-- nochGueltig (optional): wird nach dem Streamen gefragt; false = doch nicht versetzen.
local function figurAbstellen(player: Player, fuss: CFrame, streamen: boolean, nochGueltig: (() -> boolean)?)
	local figur, wurzel, humanoid = lebendeFigur(player)
	if not figur or not wurzel or not humanoid then
		return
	end
	if streamen then
		-- Lädt die Umgebung am Ziel auf den Client, bevor die Figur dort steht (yieldet)
		pcall(function()
			player:RequestStreamAroundAsync(fuss.Position, 5)
		end)
		-- Während des Wartens kann viel passieren (gegangen, gestorben, neue Figur): neu nachsehen.
		-- Ist inzwischen eine neue Figur da, wird eben die versetzt.
		if not imSpiel(player) or (nochGueltig and not nochGueltig()) then
			return
		end
		figur, wurzel, humanoid = lebendeFigur(player)
		if not figur or not wurzel or not humanoid then
			return
		end
	end
	local hoehe = humanoid.HipHeight + wurzel.Size.Y / 2
	if hoehe <= 0.5 or hoehe > 20 then
		hoehe = 3
	end
	local zielWurzel = fuss + Vector3.new(0, hoehe, 0)
	local ok, fehler = pcall(function()
		local versatz = wurzel.CFrame:Inverse() * figur:GetPivot()
		figur:PivotTo(zielWurzel * versatz)
		for _, teil in figur:GetDescendants() do
			if teil:IsA("BasePart") then
				teil.AssemblyLinearVelocity = Vector3.zero
				teil.AssemblyAngularVelocity = Vector3.zero
			end
		end
	end)
	if not ok then
		warn("[Lobby] Figur von " .. player.Name .. " versetzen fehlgeschlagen: " .. tostring(fehler))
	end
end

-- Ein freier Punkt im Kreis um "mitte" (Fußpunkt-CFrame), möglichst weit weg von anderen Figuren.
local function freierPunkt(mitte: CFrame, radius: number): CFrame
	local andere = {}
	for _, p in Players:GetPlayers() do
		local _, wurzel = lebendeFigur(p)
		if wurzel then
			table.insert(andere, wurzel.Position)
		end
	end
	local nutzbar = math.max(radius - 2, 0)
	local besterPunkt, besterAbstand = mitte, -1
	for _ = 1, 12 do
		local winkel = math.random() * math.pi * 2
		local r = math.sqrt(math.random()) * nutzbar
		local punkt = mitte * CFrame.new(math.cos(winkel) * r, 0, math.sin(winkel) * r)
		local naechster = math.huge
		for _, pos in andere do
			local d = Vector3.new(pos.X - punkt.X, 0, pos.Z - punkt.Z).Magnitude
			naechster = math.min(naechster, d)
		end
		if naechster > besterAbstand then
			besterPunkt, besterAbstand = punkt, naechster
		end
		if naechster >= 5 then
			break
		end
	end
	return besterPunkt
end

-- Fußpunkt Nummer i von n im Kreis um "mitte" (zum Verteilen einer Gruppe)
local function kreisPunkt(mitte: CFrame, i: number, n: number, radius: number): CFrame
	if n <= 1 then
		return mitte
	end
	local winkel = (i - 1) / n * math.pi * 2
	return mitte * CFrame.new(math.cos(winkel) * radius, 0, math.sin(winkel) * radius)
end

-- Fußpunkt in der Stadt (beim SpawnLocation "Spawn" der Welt)
local function stadtMitte(): CFrame
	local ordner = weltErgebnis and weltErgebnis.Ordner
	local spawn = if typeof(ordner) == "Instance" then ordner:FindFirstChild("Spawn", true) else nil
	if spawn and spawn:IsA("BasePart") then
		local oben = spawn.Position + Vector3.new(0, spawn.Size.Y / 2, 0)
		local _, ry, _ = spawn.CFrame:ToOrientation()
		return CFrame.new(oben) * CFrame.Angles(0, ry, 0)
	end
	return CFrame.new(STADT_STANDARD)
end

-- Fußpunkt-CFrame des Lobby-Spawns (oder nil ohne Lobby)
local function lobbySpawn(): (CFrame?, number)
	if not lobbyErgebnis or typeof(lobbyErgebnis.Spawn) ~= "CFrame" then
		return nil, 0
	end
	local radius = if type(lobbyErgebnis.SpawnRadius) == "number" then lobbyErgebnis.SpawnRadius else 8
	return lobbyErgebnis.Spawn, radius
end

-- Abschnitt: Fähren ----------------------------------------------------------------------------

-- Setzt ein Attribut nur, wenn sich der Wert ändert (spart Netzwerk)
local function setzeAttribut(objekt: Instance, name: string, wert: any)
	if objekt:GetAttribute(name) ~= wert then
		objekt:SetAttribute(name, wert)
	end
end

local function bootAttribute(f: FaehrenZustand)
	local boot = f.daten.Boot
	if not boot or not boot.Parent then
		return
	end
	setzeAttribut(boot, "Zustand", f.zustand)
	setzeAttribut(boot, "Plaetze", #f.anBord)
	setzeAttribut(boot, "MaxPlaetze", maxSpieler())
	setzeAttribut(boot, "Kapitaen", if f.anBord[1] then f.anBord[1].UserId else 0)
	setzeAttribut(boot, "Abfahrt", f.abfahrt)
	setzeAttribut(boot, "Fahrt", f.fahrt)
end

-- Statuszeile der Anzeigetafel: nur bei Änderung und höchstens einmal pro Sekunde schreiben
local function schildAktualisieren(f: FaehrenZustand, t: number)
	local schild = f.daten.Schild
	if not schild or not schild.Parent then
		return
	end
	local text
	local max = maxSpieler()
	if f.zustand == "Wartet" then
		text = "Leer – steig ein!"
	elseif f.zustand == "Einsteigen" then
		local rest = math.max(0, math.ceil(f.abfahrt - t))
		if #f.anBord >= max then
			text = string.format("Voll! Legt ab in %d s", rest)
		else
			text = string.format("%d/%d an Bord · legt ab in %d s", #f.anBord, max, rest)
		end
	elseif f.zustand == "Ablegen" then
		text = "Leinen los!"
	else
		local rest = math.max(0, math.ceil(f.fahrt + zahl("FahrtDauer", 20, 3, 600) - t))
		text = string.format("Unterwegs nach Jelly Harbor · zurück in %d s", rest)
	end
	if text == f.schildText or t - f.schildZeit < 1 then
		return
	end
	f.schildText = text
	f.schildZeit = t
	pcall(function()
		schild.Text = text
	end)
end

-- Ist die Figur dieses Spielers gerade auf dem Deck dieser Fähre?
-- schonAnBord = true: etwas großzügiger (Rand und Sprunghöhe), damit niemand beim Hüpfen aussteigt.
local function aufDeck(f: FaehrenZustand, player: Player, schonAnBord: boolean?): boolean
	if player:GetAttribute("Bereich") ~= "Lobby" or unterwegs[player] then
		return false
	end
	local _, wurzel = lebendeFigur(player)
	if not wurzel then
		return false
	end
	local lokal = f.daten.Deck:PointToObjectSpace(wurzel.Position)
	local halb = f.daten.DeckGroesse / 2
	if schonAnBord then
		return math.abs(lokal.X) <= halb.X + RAND_BLEIBEN
			and math.abs(lokal.Z) <= halb.Z + RAND_BLEIBEN
			and lokal.Y >= -halb.Y - RAND_BLEIBEN
			and lokal.Y <= halb.Y + SPRUNG_HOEHE
	end
	return math.abs(lokal.X) <= halb.X and math.abs(lokal.Y) <= halb.Y and math.abs(lokal.Z) <= halb.Z
end

-- Fußpunkt auf dem Seitensteg vor der Gangway, an dem gerade niemand steht. So landen mehrere Glibbs
-- (Fahrt gescheitert, Fähre voll, Fähre legt gerade ab) nicht ineinander. Vom Gangway-Punkt führt der
-- Steg nach Norden zum Kai: Das ist lokal +X von f.daten.Steg (LobbyBau baut den CFrame mit Blick zur
-- Fähre). Nach Süden endet der Steg schon nach gut 5 Studs, darum nur in diese Richtung.
-- Ein Punkt zählt nur, wenn darunter wirklich Steg ist (falls der Lobby-Bau einmal geändert wird).
local STEG_VERSAETZE = { 0, 2.5, 5, 7.5, 10 }
local function stegPunkt(f: FaehrenZustand, player: Player): CFrame
	local basis = f.daten.Steg
	local andere = {}
	local figuren = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(figuren, p.Character)
		end
		if p ~= player then
			local _, wurzel = lebendeFigur(p)
			if wurzel then
				table.insert(andere, wurzel.Position)
			end
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = figuren
	params.IgnoreWater = true
	local besterPunkt, besterAbstand = basis, -1
	for _, versatz in STEG_VERSAETZE do
		local punkt = basis * CFrame.new(versatz, 0, 0)
		local okBoden, treffer = pcall(function()
			return Workspace:Raycast(punkt.Position + Vector3.new(0, 3, 0), Vector3.new(0, -6, 0), params)
		end)
		if versatz == 0 or (okBoden and treffer ~= nil) then
			local naechster = math.huge
			for _, pos in andere do
				naechster = math.min(naechster, Vector3.new(pos.X - punkt.X, 0, pos.Z - punkt.Z).Magnitude)
			end
			if naechster > besterAbstand then
				besterPunkt, besterAbstand = punkt, naechster
			end
			if naechster >= 3 then
				break
			end
		end
	end
	return besterPunkt
end

-- Stellt einen Spieler sanft auf den Anleger vor der Gangway zurück
local function zurueckAufSteg(f: FaehrenZustand, player: Player, text: string?)
	if text then
		local t = jetzt()
		if not letzteMeldung[player] or t - letzteMeldung[player] >= MELDUNG_PAUSE then
			letzteMeldung[player] = t
			meldung(player, text)
		end
	end
	figurAbstellen(player, stegPunkt(f, player), false)
end

local function aussteigen(f: FaehrenZustand, player: Player)
	local index = table.find(f.anBord, player)
	if index then
		table.remove(f.anBord, index)
	end
	if player.Parent and player:GetAttribute("Faehre") == f.daten.Nummer then
		player:SetAttribute("Faehre", nil)
	end
end

local function faehreNummer(nummer: any): FaehrenZustand?
	for _, f in faehren do
		if f.daten.Nummer == nummer then
			return f
		end
	end
	return nil
end

-- Abschnitt: Teleport (nur im veröffentlichten Spiel, nie in Studio) ---------------------------

local function enumName(wert: any): string
	if typeof(wert) == "EnumItem" then
		return wert.Name
	end
	return tostring(wert)
end

-- Endgültig gescheitert: Bildschirm weg, Meldung, zurück auf den Anleger
local function teleportGescheitert(player: Player, auftrag: TeleportAuftrag, grund: string)
	if auftraege[player] ~= auftrag then
		return
	end
	auftraege[player] = nil
	unterwegs[player] = nil
	warn("[Lobby] Fahrt für " .. player.Name .. " fehlgeschlagen: " .. grund)
	if not imSpiel(player) then
		return
	end
	sende(player, "Fehler", TEXT_FEHLER)
	local f = auftrag.faehre
	if f then
		if player:GetAttribute("Faehre") == f.daten.Nummer then
			player:SetAttribute("Faehre", nil)
		end
		-- Den Punkt erst hier suchen: Die schon zurückgestellten Mitfahrer stehen dann schon dort
		task.spawn(function()
			figurAbstellen(player, stegPunkt(f, player), false)
		end)
	end
end

-- Ist der Spieler nach einem geglückten TeleportAsync lange danach immer noch hier, ist etwas schief.
local function waechter(player: Player, auftrag: TeleportAuftrag)
	local kennung = auftrag.kennung
	task.delay(TELEPORT_WAECHTER, function()
		if auftraege[player] == auftrag and auftrag.kennung == kennung and imSpiel(player) then
			teleportGescheitert(player, auftrag, "nach " .. TELEPORT_WAECHTER .. " s immer noch hier")
		end
	end)
end

local function neueKennung(): number
	naechsteKennung += 1
	return naechsteKennung
end

-- Der einzige Ort, an dem TeleportAsync aufgerufen wird (yieldet, wirft bei Fehlern).
-- In Studio gibt es keine Teleports: dann gleich ein Fehler statt eines Aufrufs.
local function teleportAufruf(liste: { Player }, optionen: TeleportOptions)
	if istStudio then
		error("In Studio gibt es keine Teleports")
	end
	TeleportService:TeleportAsync(game.PlaceId, liste, optionen)
end

-- Schickt Spieler mit den gegebenen Optionen los (yieldet). Bis zu 3 Versuche, wenn der Aufruf scheitert.
local function teleportStarten(gruppe: { Player }, optionen: TeleportOptions, ziel: string, f: FaehrenZustand?)
	local eigene: { [Player]: TeleportAuftrag } = {}
	for _, p in gruppe do
		if imSpiel(p) then -- wer schon weg ist, bekäme sonst Einträge, die niemand mehr aufräumt
			local auftrag = { optionen = optionen, versuche = 0, ziel = ziel, faehre = f, kennung = neueKennung() }
			auftraege[p] = auftrag
			eigene[p] = auftrag
			unterwegs[p] = true
		end
	end

	local ok, fehler = false, nil
	for versuch = 1, VERSUCHE do
		-- Wer inzwischen gegangen ist, kommt nicht mit (sonst scheitert der ganze Aufruf)
		local liste = {}
		for p, auftrag in eigene do
			if imSpiel(p) and auftraege[p] == auftrag then
				table.insert(liste, p)
			else
				eigene[p] = nil
			end
		end
		if #liste == 0 then
			return
		end
		ok, fehler = pcall(teleportAufruf, liste, optionen)
		if ok or istStudio then
			break
		end
		warn("[Lobby] TeleportAsync Versuch " .. versuch .. " fehlgeschlagen: " .. tostring(fehler))
		if versuch < VERSUCHE then
			task.wait(versuch * 2)
		end
	end

	for p, auftrag in eigene do
		if ok then
			waechter(p, auftrag)
		else
			teleportGescheitert(p, auftrag, tostring(fehler))
		end
	end
end

-- TeleportService.TeleportInitFailed: für diesen Spieler mit denselben Optionen erneut versuchen
local function beiTeleportFehler(player: Player, ergebnis: any, text: any)
	local auftrag = auftraege[player]
	if not auftrag then
		return
	end
	local name = enumName(ergebnis)
	if name == "IsTeleporting" then
		return -- ein Teleport läuft schon, der Wächter passt auf
	end
	warn("[Lobby] Teleport für " .. player.Name .. " gescheitert (" .. name .. "): " .. tostring(text))
	-- Hoffnungslos: kein Zugriff, Ort fehlt, oder der eigene (reservierte) Server ist voll.
	-- (Bei der Rückfahrt in irgendeine Lobby kann ein neuer Versuch einen anderen Server finden.)
	local hoffnungslos = name == "Unauthorized"
		or name == "GameNotFound"
		or (name == "GameFull" and auftrag.ziel == "Spiel")
	if auftrag.versuche >= VERSUCHE or hoffnungslos then
		teleportGescheitert(player, auftrag, name)
		return
	end
	auftrag.versuche += 1
	local kennung = neueKennung()
	auftrag.kennung = kennung
	task.wait(auftrag.versuche * 2) -- wachsende Wartezeit: 2, 4, 6 s
	if auftraege[player] ~= auftrag or auftrag.kennung ~= kennung or not imSpiel(player) then
		return
	end
	local ok, fehler = pcall(teleportAufruf, { player }, auftrag.optionen)
	if ok then
		waechter(player, auftrag)
	else
		beiTeleportFehler(player, "Failure", fehler)
	end
end

-- Reserviert einen eigenen Server für eine Gruppe (yieldet). nil, wenn es nicht klappt.
local function reservieren(): string?
	if istStudio then
		return nil -- in Studio nie (doppelte Sicherung)
	end
	for versuch = 1, VERSUCHE do
		local ok, code = pcall(function()
			return TeleportService:ReserveServer(game.PlaceId)
		end)
		if ok and type(code) == "string" and code ~= "" then
			return code
		end
		warn("[Lobby] ReserveServer Versuch " .. versuch .. " fehlgeschlagen: " .. tostring(code))
		if versuch < VERSUCHE then
			task.wait(versuch * 2)
		end
	end
	return nil
end

-- Abschnitt: Ablegen und Nachspielen -----------------------------------------------------------

-- Studio: Gruppe in die Stadt versetzen, als wäre sie gefahren
local function nachspielenInStadt(gruppe: { Player })
	local mitte = stadtMitte()
	for i, p in gruppe do
		task.spawn(function()
			if not imSpiel(p) then
				unterwegs[p] = nil
				return
			end
			p:SetAttribute("Bereich", "Spiel")
			p:SetAttribute("Faehre", nil)
			figurAbstellen(p, kreisPunkt(mitte, i, #gruppe, 4), true)
			unterwegs[p] = nil
			sende(p, "Ankunft")
		end)
	end
end

-- Veröffentlicht: eigenen Server reservieren und die Gruppe hinschicken
local function gruppeTeleportieren(f: FaehrenZustand, gruppe: { Player })
	local code = reservieren()
	if not code then
		for _, p in gruppe do
			local auftrag = { optionen = nil :: any, versuche = VERSUCHE, ziel = "Spiel", faehre = f, kennung = 0 }
			auftraege[p] = auftrag
			teleportGescheitert(p, auftrag, "kein Server reserviert")
		end
		return
	end
	local optionen = Instance.new("TeleportOptions")
	optionen.ReservedServerAccessCode = code
	optionen:SetTeleportData({ von = "Wackelkai", faehre = f.daten.Name })
	teleportStarten(gruppe, optionen, "Spiel", f)
end

local function ablegen(f: FaehrenZustand)
	local gruppe = {}
	for _, p in f.anBord do
		if imSpiel(p) then
			table.insert(gruppe, p)
			unterwegs[p] = true
		end
	end
	if #gruppe == 0 then
		f.anBord = {}
		f.zustand = "Wartet"
		f.abfahrt = 0
		return
	end
	f.anBord = gruppe
	f.zustand = "Ablegen"

	local namen = {}
	for _, p in gruppe do
		table.insert(namen, p.Name)
	end
	local simuliert = modus == "Studio"
	print(
		string.format(
			"[Lobby] %s legt ab mit %d Glibb(s)%s: %s",
			f.daten.Name,
			#gruppe,
			if simuliert then " (nachgespielt)" else "",
			table.concat(namen, ", ")
		)
	)
	for _, p in gruppe do
		sende(p, "Abfahrt", { ziel = "Spiel", name = f.daten.Name, simuliert = simuliert })
	end

	-- Nach dem Abschied fährt das Boot los, ist eine Weile unterwegs und legt dann wieder an
	task.delay(ABSCHIED, function()
		f.zustand = "Unterwegs"
		f.fahrt = jetzt()
		f.abfahrt = 0
		f.anBord = {}
		-- Wer noch auf den Teleport wartet, ist nicht mehr "an Bord" (das Boot fährt ja ohne ihn
		-- hinaus). So zeigt seine Bord-Anzeige nichts Veraltetes, falls der Teleport lange dauert.
		for _, p in gruppe do
			if p.Parent and p:GetAttribute("Faehre") == f.daten.Nummer then
				p:SetAttribute("Faehre", nil)
			end
		end
	end)

	task.spawn(function()
		if simuliert then
			task.wait(NACHSPIEL_VERZOEGERUNG)
			nachspielenInStadt(gruppe)
		elseif not istStudio then -- doppelte Sicherung: in Studio nie teleportieren
			task.wait(TELEPORT_VERZOEGERUNG)
			gruppeTeleportieren(f, gruppe)
		end
	end)
end

-- Abschnitt: Takt ------------------------------------------------------------------------------

local function faehreTakt(f: FaehrenZustand, t: number, spieler: { Player })
	local max = maxSpieler()
	if f.zustand == "Wartet" or f.zustand == "Einsteigen" then
		-- Wer nicht mehr auf dem Deck steht (oder gegangen ist), steigt aus
		for i = #f.anBord, 1, -1 do
			local p = f.anBord[i]
			if not imSpiel(p) or not aufDeck(f, p, true) then
				aussteigen(f, p)
			end
		end
		-- Neue an Bord
		for _, p in spieler do
			if not table.find(f.anBord, p) and aufDeck(f, p) then
				local andere = p:GetAttribute("Faehre")
				if andere ~= nil and andere ~= f.daten.Nummer and faehreNummer(andere) then
					continue -- steht noch auf einer anderen Fähre (nächster Takt klärt das)
				end
				if #f.anBord >= max then
					zurueckAufSteg(f, p, TEXT_VOLL)
				else
					table.insert(f.anBord, p)
					p:SetAttribute("Faehre", f.daten.Nummer)
				end
			end
		end
		if #f.anBord == 0 then
			f.zustand = "Wartet"
			f.abfahrt = 0
		else
			if f.zustand == "Wartet" then
				f.zustand = "Einsteigen"
				f.abfahrt = t + zahl("Wartezeit", 20, 1, 600)
			end
			if #f.anBord >= max then
				f.abfahrt = math.min(f.abfahrt, t + zahl("WartezeitVoll", 5, 0, 600))
			end
			if t >= f.abfahrt then
				ablegen(f)
			end
		end
	elseif f.zustand == "Ablegen" then
		-- Die Gruppe steht fest: Wer jetzt noch auf das Deck läuft, muss zurück
		for _, p in spieler do
			if not table.find(f.anBord, p) and aufDeck(f, p) then
				zurueckAufSteg(f, p, TEXT_LEGT_AB)
			end
		end
	elseif f.zustand == "Unterwegs" then
		if t >= f.fahrt + zahl("FahrtDauer", 20, 3, 600) then
			f.zustand = "Wartet"
			f.fahrt = 0
			f.abfahrt = 0
			f.anBord = {}
		end
	end
	bootAttribute(f)
	schildAktualisieren(f, t)
end

local takteMitFehler = 0
local function takt()
	local t = jetzt()
	local spieler = Players:GetPlayers()
	for _, f in faehren do
		local ok, fehler = pcall(faehreTakt, f, t, spieler)
		if not ok then
			takteMitFehler += 1
			if takteMitFehler <= 5 then
				warn("[Lobby] Fehler bei " .. tostring(f.daten.Name) .. ": " .. tostring(fehler))
			end
		end
	end
end

-- Abschnitt: Zurück zur Lobby (Rückfahrt aus der Stadt und Grenze im Spiel) --------------------

-- Spielstand vor dem Teleport sichern. false, wenn Speichern möglich wäre, aber nicht geklappt hat.
local function sichern(player: Player): boolean
	if not playerData or type(playerData.speichernJetzt) ~= "function" then
		return true
	end
	local moeglich = true
	if type(playerData.speichernMoeglich) == "function" then
		local ok, ergebnis = pcall(playerData.speichernMoeglich, player)
		moeglich = ok and ergebnis == true
	end
	local ok, gesichert = pcall(playerData.speichernJetzt, player)
	if not ok then
		warn("[Lobby] Speichern vor der Rückfahrt: " .. tostring(gesichert))
	end
	-- Ohne geladenen Spielstand (oder in Studio ohne API-Zugriff) gibt es nichts zu verlieren
	return (ok and gesichert == true) or not moeglich
end

-- Veröffentlicht: per Teleport in irgendeine Lobby (öffentlicher Server dieses Orts)
local function zurLobbyTeleportieren(player: Player, mussSpeichern: boolean)
	if unterwegs[player] or not imSpiel(player) or istStudio then
		return
	end
	unterwegs[player] = true
	print("[Lobby] " .. player.Name .. " fährt zurück zum Wackelkai")
	sende(player, "Abfahrt", { ziel = "Lobby", name = NAME_RUECKFAHRT, simuliert = false })
	task.wait(TELEPORT_VERZOEGERUNG)
	if not imSpiel(player) then
		unterwegs[player] = nil
		return
	end
	-- Erst kurz vor dem Teleport speichern, damit nichts Neues mehr dazukommt. Ohne Speicherpflicht
	-- (wer gleich wieder gehen muss, weil das Spiel voll ist) speichert nur das Verlassen, wie sonst auch.
	if mussSpeichern and not sichern(player) then
		unterwegs[player] = nil
		warn("[Lobby] Rückfahrt von " .. player.Name .. " abgebrochen: Speichern fehlgeschlagen")
		sende(player, "Fehler", TEXT_SPEICHERN)
		return
	end
	local optionen = Instance.new("TeleportOptions")
	optionen:SetTeleportData({ von = "Jelly Harbor" })
	teleportStarten({ player }, optionen, "Lobby", nil)
end

-- Studio: Rückfahrt nachspielen (zum Lobby-Spawn versetzen)
local function zurLobbyNachspielen(player: Player)
	local mitte, radius = lobbySpawn()
	if not mitte or unterwegs[player] or not imSpiel(player) then
		return
	end
	unterwegs[player] = true
	print("[Lobby] " .. player.Name .. " fährt zurück zum Wackelkai (nachgespielt)")
	sende(player, "Abfahrt", { ziel = "Lobby", name = NAME_RUECKFAHRT, simuliert = true })
	task.wait(NACHSPIEL_VERZOEGERUNG)
	if not imSpiel(player) then
		unterwegs[player] = nil
		return
	end
	player:SetAttribute("Bereich", "Lobby")
	player:SetAttribute("Faehre", nil)
	figurAbstellen(player, freierPunkt(mitte, radius), true)
	unterwegs[player] = nil
	sende(player, "Ankunft")
end

local function rueckfahrtGewuenscht(player: Player)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	if player:GetAttribute("Bereich") ~= "Spiel" or unterwegs[player] then
		return
	end
	if modus == "Studio" then
		zurLobbyNachspielen(player)
	elseif modus == "Spiel" then
		zurLobbyTeleportieren(player, true)
	end
end

-- Baut den Anleger "Fähre zum Wackelkai" in der Stadt und hängt den ProximityPrompt daran
local function rueckfahrtAufbauen()
	local ordner = weltErgebnis and weltErgebnis.Ordner
	if typeof(ordner) ~= "Instance" then
		warn("[Lobby] Kein Welt-Ordner, also kein Rückfahrt-Anleger")
		return
	end
	local modul = script.Parent:FindFirstChild("LobbyBau")
	if not modul then
		warn("[Lobby] LobbyBau fehlt, also kein Rückfahrt-Anleger")
		return
	end
	local ok, ergebnis = pcall(function()
		return require(modul :: any).rueckfahrt(ordner)
	end)
	if not ok then
		warn("[Lobby] Rückfahrt-Anleger konnte nicht gebaut werden: " .. tostring(ergebnis))
		return
	end
	local teil = if type(ergebnis) == "table" then ergebnis.PromptTeil else nil
	if typeof(teil) ~= "Instance" or not teil:IsA("BasePart") then
		warn("[Lobby] Kein Platz für den Rückfahrt-Anleger gefunden")
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RueckfahrtPrompt"
	prompt.ActionText = "Zum Wackelkai"
	prompt.ObjectText = "Fähre"
	prompt.HoldDuration = 0.5
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = teil
	prompt.Triggered:Connect(function(player)
		task.spawn(rueckfahrtGewuenscht, player)
	end)
end

-- Grenze im Spiel: Wer als Sechster (usw.) kommt, fährt freundlich zurück zur Lobby
local beitrittNummer: { [Player]: number } = {}
local beitritte = 0
local abgewiesen: { [Player]: boolean } = {} -- Spieler, die wegen der Grenze zurückfahren

local function grenzePruefen(player: Player)
	beitritte += 1
	beitrittNummer[player] = beitritte
	local meine = beitritte
	-- Wie viele waren vor ihm da (und bleiben)?
	local anzahl = 0
	for _, p in Players:GetPlayers() do
		local nr = beitrittNummer[p]
		if nr and nr <= meine and not abgewiesen[p] and p ~= player then
			anzahl += 1
		end
	end
	if anzahl < maxSpieler() then
		return
	end
	abgewiesen[player] = true
	-- Kurz warten, bis der Client bereit ist, damit er Meldung und Fahrt-Bildschirm sieht
	local start = jetzt()
	while imSpiel(player) and not player.Character and jetzt() - start < 8 do
		task.wait(0.25)
	end
	task.wait(1)
	if not imSpiel(player) then
		return
	end
	meldung(player, string.format(TEXT_SPIEL_VOLL, maxSpieler()))
	zurLobbyTeleportieren(player, false)
end

-- Abschnitt: Spieler kommen und gehen ----------------------------------------------------------

-- Studio: Jede neue Figur eines Spielers in der Lobby wird an den Lobby-Spawn gestellt
local function beiFigur(player: Player, figur: Model)
	-- Im Modus "Lobby" erledigt das die SpawnLocation der Lobby (nur falls sie fehlt, hilft dies hier)
	local ohneSpawn = modus == "Lobby" and not (lobbyErgebnis and typeof(lobbyErgebnis.SpawnLocation) == "Instance")
	if modus ~= "Studio" and not ohneSpawn then
		return
	end
	task.defer(function()
		if player:GetAttribute("Bereich") ~= "Lobby" or unterwegs[player] then
			return
		end
		local mitte, radius = lobbySpawn()
		if not mitte then
			return
		end
		local wurzel = figur:WaitForChild("HumanoidRootPart", 5)
		local function gueltig(): boolean
			return player.Character == figur and player:GetAttribute("Bereich") == "Lobby" and not unterwegs[player]
		end
		if not wurzel or not gueltig() then
			return
		end
		-- Nur diese Figur (eine neuere hat ihren eigenen Aufruf) und nur, solange sie in der Lobby ist
		figurAbstellen(player, freierPunkt(mitte, radius), true, gueltig)
	end)
end

local function spielerDazu(player: Player)
	if modus == "Lobby" then
		player:SetAttribute("Bereich", "Lobby")
	elseif modus == "Studio" then
		-- Ohne Lobby (Bau fehlgeschlagen) spielt man in Studio einfach in der Stadt
		player:SetAttribute("Bereich", if lobbySpawn() then "Lobby" else "Spiel")
	else
		player:SetAttribute("Bereich", "Spiel")
	end
	player.CharacterAdded:Connect(function(figur)
		beiFigur(player, figur)
	end)
	if player.Character then
		beiFigur(player, player.Character)
	end
end

local function spielerWeg(player: Player)
	for _, f in faehren do
		local index = table.find(f.anBord, player)
		if index and f.zustand ~= "Ablegen" then
			table.remove(f.anBord, index)
		end
	end
	unterwegs[player] = nil
	auftraege[player] = nil
	letzteMeldung[player] = nil
	letzteAnfrage[player] = nil
	beitrittNummer[player] = nil
	abgewiesen[player] = nil
end

-- Client -> Server: ("Ablegen") vom Kapitän. Alles wird hier selbst geprüft.
local function beiAnfrage(player: Player, aktion: any)
	if aktion ~= "Ablegen" then
		return
	end
	local t = jetzt()
	if letzteAnfrage[player] and t - letzteAnfrage[player] < ANFRAGE_PAUSE then
		return
	end
	letzteAnfrage[player] = t
	local f = faehreNummer(player:GetAttribute("Faehre"))
	if not f or f.zustand ~= "Einsteigen" or f.anBord[1] ~= player then
		return
	end
	local frueher = jetzt() + SOFORT_ABLEGEN
	if f.abfahrt > frueher then
		f.abfahrt = frueher
		bootAttribute(f)
	end
end

-- Abschnitt: Start -----------------------------------------------------------------------------

-- Übernimmt die Fähren aus dem LobbyErgebnis (nur gültige Einträge)
local function faehrenUebernehmen()
	local liste = lobbyErgebnis and lobbyErgebnis.Faehren
	if type(liste) ~= "table" then
		return
	end
	for _, daten in liste do
		if
			type(daten) == "table"
			and typeof(daten.Boot) == "Instance"
			and typeof(daten.Deck) == "CFrame"
			and typeof(daten.DeckGroesse) == "Vector3"
			and typeof(daten.Steg) == "CFrame"
			and type(daten.Nummer) == "number"
		then
			if typeof(daten.Schild) ~= "Instance" then
				daten.Schild = nil
			end
			daten.Name = if type(daten.Name) == "string" then daten.Name else "Fähre " .. daten.Nummer
			local f: FaehrenZustand = {
				daten = daten,
				zustand = "Wartet",
				anBord = {},
				abfahrt = 0,
				fahrt = 0,
				schildText = "",
				schildZeit = -math.huge,
			}
			table.insert(faehren, f)
			bootAttribute(f)
			schildAktualisieren(f, jetzt())
		else
			warn("[Lobby] Ungültiger Fähren-Eintrag übersprungen")
		end
	end
end

local function starten(kontext: any)
	if type(kontext) ~= "table" then
		warn("[Lobby] Lobby.init braucht eine Tabelle")
		return
	end
	modus = if kontext.modus == "Lobby" or kontext.modus == "Studio" then kontext.modus else "Spiel"
	remotes = if type(kontext.remotes) == "table" then kontext.remotes else {}
	lobbyErgebnis = if type(kontext.lobby) == "table" then kontext.lobby else nil
	weltErgebnis = if type(kontext.welt) == "table" then kontext.welt else nil
	playerData = kontext.PlayerData
	local ok, studio = pcall(function()
		return RunService:IsStudio()
	end)
	istStudio = ok and studio == true
	if istStudio and modus == "Lobby" then
		modus = "Studio" -- Lobby ohne Welt gibt es in Studio nicht (keine Teleports)
	end

	Players.PlayerAdded:Connect(spielerDazu)
	Players.PlayerRemoving:Connect(spielerWeg)
	for _, player in Players:GetPlayers() do
		task.spawn(spielerDazu, player)
	end

	if modus ~= "Spiel" then
		faehrenUebernehmen()
		local remote = remotes.Lobby
		if remote then
			remote.OnServerEvent:Connect(beiAnfrage)
		else
			warn("[Lobby] Remotes.Lobby fehlt")
		end
		if #faehren > 0 then
			task.spawn(function()
				while true do
					task.wait(TAKT)
					takt()
				end
			end)
		end
	end

	local lobbyAktiv = schalter("Aktiv", true)
	if not istStudio and modus == "Spiel" and lobbyAktiv then
		TeleportService.TeleportInitFailed:Connect(function(player, ergebnis, text)
			beiTeleportFehler(player, ergebnis, text)
		end)
		Players.PlayerAdded:Connect(grenzePruefen)
		for _, player in Players:GetPlayers() do
			task.spawn(grenzePruefen, player)
		end
	elseif modus == "Lobby" then
		TeleportService.TeleportInitFailed:Connect(function(player, ergebnis, text)
			beiTeleportFehler(player, ergebnis, text)
		end)
	end

	-- Rückfahrt-Anleger: im veröffentlichten Spiel (wenn es Lobbys gibt) und in Studio (wenn die Lobby steht)
	if (modus == "Studio" and lobbySpawn()) or (modus == "Spiel" and not istStudio and lobbyAktiv) then
		rueckfahrtAufbauen()
	end
end

-- Startet die Lobby-Logik. Ein Fehler hier hält das Spiel nicht auf.
function Lobby.init(kontext: {
	modus: string,
	remotes: { [string]: RemoteEvent },
	lobby: any?,
	welt: any?,
	PlayerData: any?,
})
	local ok, fehler = pcall(starten, kontext)
	if not ok then
		warn("[Lobby] Start fehlgeschlagen: " .. tostring(fehler))
	end
end

return Lobby
