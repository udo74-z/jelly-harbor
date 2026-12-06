-- Speichert Perlen, Fähigkeiten, Booster-Restzeit und verarbeitete Robux-Käufe jedes Spielers im DataStore.
--
-- Hinweis für Roblox Studio: Damit das Speichern beim Testen klappt, muss unter
-- Spieleinstellungen > Sicherheit "Studio-Zugriff auf API-Dienste aktivieren" an sein.
-- Ohne diese Einstellung läuft das Spiel trotzdem, es wird nur nichts gespeichert.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local PlayerData = {}

local STORE_NAME = "JellyHarbor_Spieler_v1" -- nicht ändern, sonst sind alte Spielstände weg
local AUTOSPEICHERN_SEKUNDEN = 120
local MAX_KAEUFE = 50 -- so viele zuletzt verarbeitete Kauf-IDs merken wir uns
local MAX_BOOSTER_REST = 24 * 60 * 60 -- Schutz gegen kaputte Werte
local BOOSTER_TOLERANZ = 5 -- so viele Sekunden Booster-Unterschied allein sind kein Grund, neu zu speichern
local WARTEN_AUF_SPEICHERN = 30 -- so lange wartet ein Speichern höchstens auf ein laufendes Speichern
local NACHLADEN_ABSTAND = 15 -- Sekunden zwischen zwei neuen Ladeversuchen, wenn das Laden beim Beitritt scheitert
local NACHLADEN_VERSUCHE = 20 -- also etwa 5 Minuten lang
-- Wechselt ein Spieler schnell den Server (verlassen und gleich wieder beitreten), kann der alte Server
-- noch beim letzten Speichern sein, während der neue schon lädt. Dafür trägt jeder Server beim Speichern
-- eine Sitzungs-Marke ein (und löscht sie beim Verlassen) und zählt einen Speicherstand hoch:
-- - Findet der neue Server beim Laden eine fremde Marke, wartet er kurz und lädt noch einmal.
-- - Ein Server schreibt nie über einen neueren Speicherstand eines anderen Servers.
local SITZUNG_WARTEN = 3 -- Sekunden zwischen zwei Ladeversuchen, solange eine fremde Sitzungs-Marke da ist
local SITZUNG_VERSUCHE = 2 -- so oft wird höchstens gewartet (danach gilt der alte Server als abgestürzt)
local SITZUNG_ALTER = 30 * 60 -- ältere Marken stammen sicher von einem abgestürzten Server
local INTERNE_FELDER = { Speicherstand = true, Sitzung = true } -- nur im DataStore, nicht im Spielstand

export type Daten = {
	Perlen: number,
	Fahrzeuge: { string },
	Faehigkeiten: { [string]: number },
	BoosterRest: number, -- verbleibende Booster-Sekunden (zählt nur, während man online ist)
	Kaeufe: { string }, -- zuletzt verarbeitete PurchaseIds (älteste zuerst)
	-- Werkzeug-Stufen, Rekorde und Zähler der Jobs (Werkzeuge.luau): z. B. Axt = 2, RekordHolz = 11, ErzGesamt = 37
	Fortschritt: { [string]: number },
	Version: number,
}

local store: DataStore? = nil
local cache: { [Player]: Daten } = {}
local darfSpeichern: { [Player]: boolean } = {}
-- Was zuletzt geladen oder gespeichert wurde: Fingerabdruck ohne Booster-Restzeit, dazu die Restzeit.
-- Ist der Spielstand noch genauso, wird nicht noch einmal geschrieben. Roblox erlaubt pro Spieler nur
-- alle 6 Sekunden einen Schreibzugriff (z. B. Speichern vor der Fährfahrt und gleich danach beim Verlassen).
local imSpeicher: { [Player]: { abdruck: string, booster: number } } = {}
-- Speicherstand (Zähler), der zuletzt geladen oder von diesem Server geschrieben wurde
local speicherstand: { [Player]: number } = {}
-- Hat dieser Server für den Spieler schon einmal geschrieben (und damit eine Sitzungs-Marke gesetzt)?
local markeGesetzt: { [Player]: boolean } = {}
local speichertGerade: { [Player]: boolean } = {}
local beimLadenListe: { (Player) -> () } = {}
local offeneSpeicherungen = 0
local nurLesen = false -- in der Lobby wird nur gelesen (Perlen anzeigen), nie gespeichert

-- Abschnitt: Standardwerte und Laden alter Spielstände -----------------------------------------

local function standardFaehigkeiten(): { [string]: number }
	local t = {}
	for _, f in Config.Faehigkeiten do
		t[f.id] = 0
	end
	return t
end

local function standardDaten(): Daten
	return {
		Perlen = Config.StartPerlen,
		Fahrzeuge = {},
		Faehigkeiten = standardFaehigkeiten(),
		BoosterRest = 0,
		Kaeufe = {},
		Fortschritt = {},
		Version = 2,
	}
end

-- Gültige, endliche Zahl?
local function istZahl(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function maxStufe(id: string): number
	for _, f in Config.Faehigkeiten do
		if f.id == id then
			return f.maxStufe
		end
	end
	return 0
end

-- Übernimmt einen geladenen Spielstand in frische Standarddaten. Fehlende oder kaputte Felder
-- (z. B. aus alten Spielständen ohne Fähigkeiten) bleiben auf dem Standardwert. Unbekannte Felder
-- werden mitgenommen, damit spätere Erweiterungen nichts verlieren.
local function uebernehmen(geladen: { [any]: any }): Daten
	local daten = standardDaten()

	for k, v in geladen do
		if type(k) == "string" and (daten :: any)[k] == nil and not INTERNE_FELDER[k] then
			(daten :: any)[k] = v
		end
	end

	if istZahl(geladen.Perlen) then
		daten.Perlen = math.max(0, math.floor(geladen.Perlen))
	end

	if type(geladen.Fahrzeuge) == "table" then
		for _, name in geladen.Fahrzeuge do
			if type(name) == "string" then
				table.insert(daten.Fahrzeuge, name)
			end
		end
	end

	if type(geladen.Faehigkeiten) == "table" then
		for id, stufe in geladen.Faehigkeiten do
			if type(id) == "string" and istZahl(stufe) then
				local max = maxStufe(id)
				if daten.Faehigkeiten[id] ~= nil then
					daten.Faehigkeiten[id] = math.clamp(math.floor(stufe), 0, max)
				else
					daten.Faehigkeiten[id] = math.max(0, math.floor(stufe)) -- unbekannte Fähigkeit aufheben
				end
			end
		end
	end

	if istZahl(geladen.BoosterRest) then
		daten.BoosterRest = math.clamp(geladen.BoosterRest, 0, MAX_BOOSTER_REST)
	end

	if type(geladen.Kaeufe) == "table" then
		for _, id in geladen.Kaeufe do
			if type(id) == "string" then
				table.insert(daten.Kaeufe, id)
			end
		end
		while #daten.Kaeufe > MAX_KAEUFE do
			table.remove(daten.Kaeufe, 1)
		end
	end

	-- Fortschritt: nur Zahlen ab 0 (ganze Zahlen), Unbekanntes wird ausgelassen
	daten.Fortschritt = {}
	if type(geladen.Fortschritt) == "table" then
		for k, v in geladen.Fortschritt do
			if type(k) == "string" and istZahl(v) then
				daten.Fortschritt[k] = math.max(0, math.floor(v))
			end
		end
	end

	daten.Version = 2
	return daten
end

local function schluessel(player: Player): string
	return "Spieler_" .. player.UserId
end

-- Speicherstand eines geladenen Datensatzes (alte Spielstände ohne Zähler: 0)
local function standVon(geladen: any): number
	if type(geladen) == "table" and istZahl(geladen.Speicherstand) then
		return math.max(0, math.floor(geladen.Speicherstand))
	end
	return 0
end

-- Liegt im geladenen Datensatz die Marke eines anderen, wohl noch speichernden Servers?
local function fremdeSitzung(geladen: any): boolean
	local s = type(geladen) == "table" and geladen.Sitzung
	if type(s) ~= "table" or type(s.Server) ~= "string" or not istZahl(s.Zeit) then
		return false
	end
	return s.Server ~= game.JobId and os.time() - s.Zeit < SITZUNG_ALTER
end

-- Fingerabdruck eines Spielstands ohne die Booster-Restzeit (die ändert sich jede Sekunde), auf Wunsch auch
-- ohne die Perlen. nil, wenn er sich nicht berechnen lässt. Dann wird einfach jedes Mal gespeichert.
local function abdruck(d: Daten, ohnePerlen: boolean?): string?
	local ok, text = pcall(function()
		local kopie = table.clone(d) :: any
		kopie.BoosterRest = nil
		if ohnePerlen then
			kopie.Perlen = nil
		end
		return HttpService:JSONEncode(kopie)
	end)
	if ok and type(text) == "string" then
		return text
	end
	return nil
end

-- Liegt genau dieser Stand schon im DataStore? (die Booster-Restzeit auf ein paar Sekunden genau)
local function schonGespeichert(player: Player, d: Daten): boolean
	local s = imSpeicher[player]
	if not s or math.abs(d.BoosterRest - s.booster) > BOOSTER_TOLERANZ then
		return false
	end
	return abdruck(d) == s.abdruck
end

local function zeigePerlen(player: Player)
	local d = cache[player]
	if not d then
		return
	end
	player:SetAttribute("Perlen", d.Perlen)
	local stats = player:FindFirstChild("leaderstats")
	local wert = stats and stats:FindFirstChild("Perlen")
	if wert and wert:IsA("IntValue") then
		wert.Value = d.Perlen
	end
end

-- Fehler, bei denen ein neuer Versuch nichts bringt (Studio ohne API-Zugriff oder ein Ort, der noch
-- nicht veröffentlicht ist: "You must publish this place to the web to access DataStore.")
local function hoffnungslos(fehler: any): boolean
	local text = tostring(fehler)
	return string.find(text, "403", 1, true) ~= nil
		or string.find(text, "Studio", 1, true) ~= nil
		or string.find(text, "publish", 1, true) ~= nil
end

-- Kurze Meldung an den Spieler (über das Remote "Meldung" aus Main.server, falls es schon da ist)
local function melde(player: Player, text: string)
	local ordner = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = ordner and ordner:FindFirstChild("Meldung")
	if remote and remote:IsA("RemoteEvent") and player.Parent then
		remote:FireClient(player, text)
	end
end

-- Das Laden ist beim Beitritt gescheitert (z. B. eine kurze Störung der Roblox-Datenspeicher). Solange spielt
-- der Spieler mit einem leeren Ersatz-Spielstand, der nie gespeichert wird. Hier wird im Hintergrund weiter
-- geladen. Klappt es, gilt ab dann der echte Spielstand, und die Perlen, die der Spieler inzwischen verdient
-- (oder ausgegeben) hat, kommen dazu. Hat er inzwischen mehr verändert (Fähigkeiten, Robux-Käufe), lässt sich
-- das nicht sauber zusammenführen: Dann bleibt sein alter Spielstand unverändert, und er bekommt Bescheid.
local function nachladen(player: Player, ersatz: Daten)
	local startPerlen = ersatz.Perlen
	local startAbdruck = abdruck(ersatz, true)
	melde(
		player,
		"Dein Spielstand ließ sich gerade nicht laden. Wir versuchen es weiter, bis dahin wird nichts gespeichert."
	)

	for _ = 1, NACHLADEN_VERSUCHE do
		task.wait(NACHLADEN_ABSTAND)
		if not store or not player.Parent or cache[player] ~= ersatz then
			return
		end
		local ok, ergebnis = pcall(function()
			return (store :: DataStore):GetAsync(schluessel(player))
		end)
		if not player.Parent or cache[player] ~= ersatz then
			return
		end

		if ok then
			local daten = standardDaten()
			if type(ergebnis) == "table" then
				local ok2, uebernommen = pcall(uebernehmen, ergebnis)
				if not ok2 then
					-- Sehr kaputter Spielstand: wie beim Beitritt lieber nichts überschreiben
					warn("[PlayerData] Spielstand von " .. player.Name .. " unlesbar: " .. tostring(uebernommen))
					return
				end
				daten = uebernommen
			end
			if not startAbdruck or abdruck(ersatz, true) ~= startAbdruck then
				melde(
					player,
					"Dein Spielstand ist wieder da, aber du hast inzwischen schon eingekauft. Dieser Besuch wird nicht gespeichert, dein alter Spielstand bleibt erhalten."
				)
				return
			end

			-- So liegt der Spielstand im DataStore (vor dem Dazurechnen der neuen Perlen)
			local imStore = abdruck(daten)
			local imStoreBooster = daten.BoosterRest
			daten.Perlen = math.max(0, daten.Perlen + (ersatz.Perlen - startPerlen))

			cache[player] = daten
			darfSpeichern[player] = true
			speicherstand[player] = standVon(ergebnis)
			if imStore then
				imSpeicher[player] = { abdruck = imStore, booster = imStoreBooster }
			end
			-- Gespeicherte Booster-Restzeit läuft ab jetzt weiter (zu einem schon laufenden Booster dazu)
			if daten.BoosterRest > 0 then
				local bis = player:GetAttribute("BoosterBis")
				local jetzt = workspace:GetServerTimeNow()
				local basis = if istZahl(bis) and (bis :: number) > jetzt then bis :: number else jetzt
				player:SetAttribute("BoosterBis", basis + daten.BoosterRest)
			end
			zeigePerlen(player)
			for _, fn in beimLadenListe do
				task.spawn(fn, player)
			end
			print("[PlayerData] Spielstand von " .. player.Name .. " im zweiten Anlauf geladen")
			melde(player, "Dein Spielstand ist jetzt geladen. Ab jetzt wird wieder gespeichert.")
			return
		end
		if hoffnungslos(ergebnis) then
			break
		end
	end

	if player.Parent and cache[player] == ersatz then
		melde(
			player,
			"Dein Spielstand ließ sich leider nicht laden. Dieser Besuch wird nicht gespeichert, dein alter Spielstand bleibt erhalten."
		)
	end
end

local function laden(player: Player)
	if cache[player] then
		return
	end
	local daten = standardDaten()
	local geladen = false
	local spaeterNochmal = false

	if store then
		local ok, ergebnis
		for versuch = 1, 3 do
			ok, ergebnis = pcall(function()
				return (store :: DataStore):GetAsync(schluessel(player))
			end)
			if ok or hoffnungslos(ergebnis) or not player.Parent or versuch == 3 then
				break
			end
			task.wait(versuch)
		end

		-- Speichert gerade noch ein anderer Server diesen Spieler (schneller Serverwechsel)? Kurz warten.
		local gewartet = 0
		while ok and fremdeSitzung(ergebnis) and gewartet < SITZUNG_VERSUCHE and player.Parent do
			gewartet += 1
			task.wait(SITZUNG_WARTEN)
			local ok3, ergebnis3 = pcall(function()
				return (store :: DataStore):GetAsync(schluessel(player))
			end)
			if not ok3 then
				break -- beim ersten Ergebnis bleiben
			end
			ergebnis = ergebnis3
		end

		if ok then
			geladen = true
			speicherstand[player] = standVon(ergebnis)
			if type(ergebnis) == "table" then
				local ok2, uebernommen = pcall(uebernehmen, ergebnis)
				if ok2 then
					daten = uebernommen
				else
					-- Sehr kaputter Spielstand: lieber nichts überschreiben
					geladen = false
					warn("[PlayerData] Spielstand von " .. player.Name .. " unlesbar: " .. tostring(uebernommen))
				end
			end
		else
			warn("[PlayerData] Laden fehlgeschlagen für " .. player.Name .. ": " .. tostring(ergebnis))
			-- Eine Störung geht meist schnell vorbei: später im Hintergrund noch einmal versuchen. Nicht in
			-- Studio ohne API-Zugriff und nicht in der Lobby (dort wird ohnehin nie gespeichert).
			spaeterNochmal = not hoffnungslos(ergebnis) and not nurLesen
		end
	end

	if not player.Parent or cache[player] then
		return -- Spieler ist schon wieder weg (oder doppelt geladen)
	end

	cache[player] = daten
	-- Nur speichern, wenn das Laden geklappt hat. Sonst würden alte Daten überschrieben.
	darfSpeichern[player] = geladen and store ~= nil and not nurLesen
	-- Dieser Stand kam gerade aus dem DataStore: Solange sich nichts ändert, muss er nicht zurück
	local stand = if darfSpeichern[player] then abdruck(daten) else nil
	if stand then
		imSpeicher[player] = { abdruck = stand, booster = daten.BoosterRest }
	end

	if not player:FindFirstChild("leaderstats") then
		local stats = Instance.new("Folder")
		stats.Name = "leaderstats"
		local perlen = Instance.new("IntValue")
		perlen.Name = "Perlen"
		perlen.Parent = stats
		stats.Parent = player
	end

	-- Booster-Restzeit läuft ab jetzt weiter. In der Lobby bleibt sie stehen (dort wird nie gespeichert, sie
	-- würde sonst scheinbar ablaufen und im nächsten Spiel wieder auftauchen).
	if daten.BoosterRest > 0 and not nurLesen then
		player:SetAttribute("BoosterBis", workspace:GetServerTimeNow() + daten.BoosterRest)
	end

	zeigePerlen(player)

	for _, fn in beimLadenListe do
		task.spawn(fn, player)
	end

	if spaeterNochmal then
		task.spawn(nachladen, player, daten)
	end
end

-- Abschnitt: Speichern -------------------------------------------------------------------------

-- Booster-Restzeit aus dem Attribut BoosterBis übernehmen
local function boosterRestAktualisieren(player: Player, d: Daten)
	local bis = player:GetAttribute("BoosterBis")
	if istZahl(bis) then
		d.BoosterRest = math.clamp((bis :: number) - workspace:GetServerTimeNow(), 0, MAX_BOOSTER_REST)
	else
		d.BoosterRest = 0
	end
end

-- Gibt true zurück, wenn der aktuelle Spielstand sicher im DataStore liegt (gerade geschrieben, oder
-- seit dem letzten Laden bzw. Speichern unverändert).
local function speichern(player: Player, versuche: number?, abschied: boolean?): boolean
	-- Zählt schon beim Warten mit, damit BindToClose auch auf wartende Speicherungen wartet
	offeneSpeicherungen += 1

	-- Läuft für diesen Spieler schon ein Speichern? Dann erst darauf warten, statt denselben Schlüssel
	-- gleich zweimal zu schreiben. Danach ist oft nichts mehr zu tun.
	local start = os.clock()
	while speichertGerade[player] and os.clock() - start < WARTEN_AUF_SPEICHERN do
		task.wait(0.1)
	end

	local d = cache[player]
	if not store or not d or not darfSpeichern[player] then
		offeneSpeicherungen -= 1
		return false
	end
	boosterRestAktualisieren(player, d)
	-- Beim Abschied muss die eigene Sitzungs-Marke weg, auch wenn sich sonst nichts geändert hat
	if schonGespeichert(player, d) and not (abschied and markeGesetzt[player]) then
		offeneSpeicherungen -= 1
		return true -- nichts Neues seit dem letzten Laden oder Speichern
	end
	local stand = abdruck(d)
	local booster = d.BoosterRest
	local meinStand = speicherstand[player] or 0
	local ueberholt = false

	speichertGerade[player] = true
	local ok, fehler = false, nil
	for versuch = 1, versuche or 1 do
		ok, fehler = pcall(function()
			(store :: DataStore):UpdateAsync(schluessel(player), function(alt)
				-- Ein anderer Server hat inzwischen neuer gespeichert: nicht überschreiben
				if standVon(alt) > meinStand then
					ueberholt = true
					return nil
				end
				ueberholt = false
				local neu = table.clone(d) :: any
				neu.Speicherstand = meinStand + 1
				neu.Sitzung = if abschied then nil else { Server = game.JobId, Zeit = os.time() }
				return neu
			end)
		end)
		if ok then
			break
		end
		if versuch < (versuche or 1) then
			task.wait(versuch)
		end
	end
	speichertGerade[player] = nil
	offeneSpeicherungen -= 1

	if ok and ueberholt then
		-- Ab jetzt nicht mehr speichern, sonst ginge der neuere Stand verloren
		darfSpeichern[player] = false
		warn("[PlayerData] Spielstand von " .. player.Name .. " wurde inzwischen auf einem anderen Server gespeichert")
		melde(
			player,
			"Dein Spielstand wurde inzwischen auf einem anderen Server gespeichert. Dieser Besuch wird nicht mehr gespeichert."
		)
		return false
	end
	if ok then
		speicherstand[player] = meinStand + 1
		markeGesetzt[player] = not abschied
		-- Merken, was jetzt im DataStore liegt (nur, solange der Spieler noch da ist)
		if stand and cache[player] == d then
			imSpeicher[player] = { abdruck = stand, booster = booster }
		end
	else
		warn("[PlayerData] Speichern fehlgeschlagen für " .. player.Name .. ": " .. tostring(fehler))
	end
	return ok
end

-- Abschnitt: Öffentliche Funktionen ------------------------------------------------------------

-- Daten des Spielers oder nil, wenn sie (noch) nicht geladen sind
function PlayerData.get(player: Player): Daten?
	return cache[player]
end

-- Wartet, bis die Daten geladen sind (Standard höchstens 30 s). nil, wenn der Spieler geht.
function PlayerData.warteAufDaten(player: Player, timeout: number?): Daten?
	local start = os.clock()
	local grenze = timeout or 30
	while not cache[player] do
		if not player.Parent or os.clock() - start >= grenze then
			return nil
		end
		task.wait(0.1)
	end
	return cache[player]
end

-- Sofort speichern (z. B. nach einem Robux-Kauf). true = sicher gespeichert. Ist seit dem letzten
-- Laden oder Speichern nichts dazugekommen, wird nicht noch einmal geschrieben.
function PlayerData.speichernJetzt(player: Player): boolean
	return speichern(player, 3)
end

-- Kann für diesen Spieler überhaupt gespeichert werden? (false z. B. in Studio ohne API-Zugriff)
function PlayerData.speichernMoeglich(player: Player): boolean
	return store ~= nil and darfSpeichern[player] == true
end

-- Registriert eine Funktion, die aufgerufen wird, sobald die Daten eines Spielers geladen sind.
-- Für Spieler, deren Daten schon da sind, wird sie sofort aufgerufen.
function PlayerData.beimLaden(fn: (Player) -> ())
	table.insert(beimLadenListe, fn)
	for player in cache do
		task.spawn(fn, player)
	end
end

function PlayerData.getPerlen(player: Player): number
	local d = cache[player]
	return d and d.Perlen or 0
end

function PlayerData.addPerlen(player: Player, anzahl: number)
	local d = cache[player]
	if not d or not istZahl(anzahl) then
		return
	end
	d.Perlen = math.max(0, d.Perlen + math.floor(anzahl))
	zeigePerlen(player)
end

-- Zieht Perlen ab, wenn genug da sind. true = bezahlt.
function PlayerData.ausgeben(player: Player, anzahl: number): boolean
	local d = cache[player]
	if not d or not istZahl(anzahl) or anzahl < 0 then
		return false
	end
	anzahl = math.floor(anzahl)
	if d.Perlen < anzahl then
		return false
	end
	d.Perlen -= anzahl
	zeigePerlen(player)
	return true
end

-- Gekaufte Fahrzeuge (Autohaus): Liste der Fahrzeugtyp-ids (Kopie)
function PlayerData.getFahrzeuge(player: Player): { string }
	local d = cache[player]
	return if d then table.clone(d.Fahrzeuge) else {}
end

function PlayerData.hatFahrzeug(player: Player, id: string): boolean
	local d = cache[player]
	return d ~= nil and table.find(d.Fahrzeuge, id) ~= nil
end

-- Fahrzeug dazu (nur einmal je id). false, wenn die Daten noch nicht geladen sind.
function PlayerData.fahrzeugDazu(player: Player, id: string): boolean
	local d = cache[player]
	if not d or type(id) ~= "string" then
		return false
	end
	if not table.find(d.Fahrzeuge, id) then
		table.insert(d.Fahrzeuge, id)
	end
	return true
end

-- Fortschritt (Werkzeug-Stufen, Rekorde, Zähler): Wert unter diesem Namen, 0, wenn es ihn noch nicht gibt
function PlayerData.getFortschritt(player: Player, name: string): number
	local d = cache[player]
	local f = d and d.Fortschritt
	local v = if type(f) == "table" then f[name] else nil
	return if istZahl(v) then v else 0
end

-- Fortschritt setzen (ganze Zahl ab 0). false, wenn die Daten noch nicht geladen sind.
function PlayerData.setFortschritt(player: Player, name: string, wert: number): boolean
	local d = cache[player]
	if not d or not istZahl(wert) then
		return false
	end
	if type(d.Fortschritt) ~= "table" then
		d.Fortschritt = {}
	end
	d.Fortschritt[name] = math.max(0, math.floor(wert))
	return true
end

-- Wurde dieser Robux-Kauf schon verarbeitet?
function PlayerData.hatKauf(player: Player, kaufId: string): boolean
	local d = cache[player]
	if not d then
		return false
	end
	return table.find(d.Kaeufe, kaufId) ~= nil
end

-- Merkt sich einen verarbeiteten Robux-Kauf (höchstens MAX_KAEUFE, älteste fliegen raus)
function PlayerData.merkeKauf(player: Player, kaufId: string)
	local d = cache[player]
	if not d or table.find(d.Kaeufe, kaufId) then
		return
	end
	table.insert(d.Kaeufe, kaufId)
	while #d.Kaeufe > MAX_KAEUFE do
		table.remove(d.Kaeufe, 1)
	end
end

-- Abschnitt: Start -----------------------------------------------------------------------------

-- optionen.nurLesen = true: Spielstände nur laden, nie speichern (Lobby). So kann die Lobby beim
-- Wechsel ins Spiel nie einen neueren Spielstand mit alten Daten überschreiben.
function PlayerData.init(optionen: { nurLesen: boolean? }?)
	nurLesen = optionen ~= nil and optionen.nurLesen == true
	local ok, ergebnis = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = ergebnis
	else
		warn("[PlayerData] DataStore nicht verfügbar, es wird nicht gespeichert: " .. tostring(ergebnis))
	end

	Players.PlayerAdded:Connect(laden)
	for _, player in Players:GetPlayers() do
		task.spawn(laden, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		-- schreibt nur, wenn sich seit dem letzten Speichern etwas geändert hat oder die Sitzungs-Marke weg muss
		speichern(player, 2, true)
		cache[player] = nil
		darfSpeichern[player] = nil
		imSpeicher[player] = nil
		speicherstand[player] = nil
		markeGesetzt[player] = nil
	end)

	-- Regelmäßig zwischenspeichern
	task.spawn(function()
		while true do
			task.wait(AUTOSPEICHERN_SEKUNDEN)
			for _, player in Players:GetPlayers() do
				task.spawn(speichern, player)
			end
		end
	end)

	-- Beim Herunterfahren des Servers alle speichern
	game:BindToClose(function()
		for _, player in Players:GetPlayers() do
			task.spawn(speichern, player, 2, true)
		end
		task.wait(0.1)
		local start = os.clock()
		while offeneSpeicherungen > 0 and os.clock() - start < 25 do
			task.wait(0.1)
		end
	end)
end

return PlayerData
