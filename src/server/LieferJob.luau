-- Job: Gelee-Lieferjob mit dem Gelee-Express (Wabbel-Werke)
--
-- 1. Freischalten: Jede geschaffte Kisten-Schicht (5 Kisten zur Laderampe, KistenJob.luau) belädt den
--    Gelee-Express für genau EINE Liefertour. Ist die letzte Kiste der Tour abgegeben, braucht die
--    nächste Tour erst wieder eine Kisten-Schicht. Mehrere Schichten hintereinander sammeln keine
--    Touren an. Bricht man eine Tour ab, bleibt die Freigabe. Gespeichert (Fortschritt "LieferFreigabe").
-- 2. Am rosa Gelee-Express vor Laderampe 2 "Lieferjob annehmen": Auf einem Abholplatz daneben steht
--    der eigene, fahrbare Lieferwagen mit 5 Gelee-Kisten. Nur der Spieler selbst darf ihn fahren.
-- 3. Zu Adresse 1 fahren (Ziel-Marke und Navi), hinten am Wagen "Kiste ausladen" und die Kiste zum
--    Briefkasten tragen: "Gelee-Kiste abgeben" bringt Perlen. Weite Wege bringen mehr.
-- 4. Nach 5 Adressen den Wagen zurück zu den Wabbel-Werken fahren: Rückgabe-Bonus, der Job ist fertig.
-- 5. Abbruch (anderer Job, neue Figur, Spiel verlassen): Der Wagen verschwindet. Ist der Wagen weg
--    oder steckt fest, gibt es am Stand einen neuen ("Neuer Lieferwagen"), die Tour läuft weiter.
--
-- Adressen: Briefkästen des Kurier-Jobs (Tag "Briefkasten", Attribut HausNr) in der Stadt, in
-- Wackelhausen, am Beerenhof und in der Perlenbucht, nie zweimal dieselben wie in der letzten Tour.
-- Die Stellen baut WabbelWerke.luau (Tags "LieferwagenStand" und "LieferwagenAbholung").

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Fahrzeugtypen = require(ReplicatedStorage.Shared.Fahrzeugtypen)
local Fahrzeuge = require(script.Parent.Fahrzeuge)
local Gruppe = require(script.Parent.Gruppe)
local Jobs = require(script.Parent.Jobs)
local KistenJob = require(script.Parent.KistenJob)
local PlayerData = require(script.Parent.PlayerData)

local LieferJob = {}

local ART = "Liefer" -- Name dieses Jobs für Jobs.luau (Spieler-Attribut JobArt)
local TYP = "GeleeExpress" -- Fahrzeugtyp (Shared/Fahrzeugtypen.luau)
local TAG_STAND = "LieferwagenStand"
local TAG_ABHOLUNG = "LieferwagenAbholung"
local TAG_KASTEN = "Briefkasten"
local SYMBOL = "🍮"
local FORTSCHRITT = "KistenSchichten" -- gespeichert: so viele Kisten-Schichten hat der Spieler geschafft
local FREIGABE = "LieferFreigabe" -- gespeichert: 1 = Gelee-Express beladen, eine Tour ist frei

-- Lage der Kiste vor der Brust (an UpperTorso), wie bei der Kisten-Schicht
local TRAGE_VERSATZ = CFrame.new(0, -0.45, -1.45)
local KISTE = Vector3.new(1.7, 1.25, 1.35)
local FARBE = {
	Holz = Color3.fromRGB(250, 228, 196),
	Band = Color3.fromRGB(255, 150, 190),
	Gelee = Color3.fromRGB(255, 120, 165),
}
-- Hecktür des Gelee-Express (lokal zum Fahrgestell: hinten ist +Z)
local HECK = Vector3.new(0, 3.2, 7.4)

type Tour = {
	wagen: Model?,
	ziele: { BasePart }, -- Briefkästen in der Reihenfolge der Tour
	nr: number, -- aktuelle Adresse (1..#ziele); #ziele + 1 = zurück zu den Wabbel-Werken
	kiste: BasePart?, -- Kiste in den Ärmchen
	traeger: Player?, -- wer die Kiste trägt: der Fahrer oder ein Beifahrer aus seiner Gruppe
	helfer: { [Player]: boolean }, -- Gruppenmitglieder, die in dieser Tour Kisten abgegeben haben
	abgabe: ProximityPrompt?, -- "Gelee-Kiste abgeben" am aktuellen Briefkasten
	legVon: Vector3, -- hier begann der aktuelle Weg (Wabbel-Werke oder letzter Briefkasten)
	legStart: number, -- os.clock() beim Start des Wegs
	verdient: number,
}

local touren: { [Player]: Tour } = {}
local letzteZiele: { [Player]: { [BasePart]: boolean } } = {}
local freigeschaltet: { [Player]: boolean } = {} -- Stand dieser Sitzung (auch ohne Spielstände in Studio)
local stand: BasePart? = nil
local abholplaetze: { BasePart } = {}
local welt

-- Abschnitt: Kleine Helfer -----------------------------------------------------------------------

local function cfg(): { [string]: any }
	local k = (Config :: any).Liefer
	return if type(k) == "table" then k else {}
end

local function zahl(wert: any, standard: number): number
	return if type(wert) == "number" and wert == wert then wert else standard
end

local function anzahlKisten(): number
	return math.max(1, math.floor(zahl(cfg().Kisten, 5)))
end

local function gueltig(teil: Instance?): boolean
	return teil ~= nil and teil.Parent ~= nil and teil:IsDescendantOf(workspace)
end

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function nummer(kasten: BasePart): number
	local nr = kasten:GetAttribute("HausNr")
	return if type(nr) == "number" then nr else 0
end

local ORTE = {
	{ von = 101, bis = 199, name = "Wackelhausen" },
	{ von = 301, bis = 399, name = "Beerenhof" },
	{ von = 501, bis = 599, name = "Perlenbucht" },
}

local function adresse(kasten: BasePart): string
	local nr = nummer(kasten)
	for _, ort in ORTE do
		if nr >= ort.von and nr <= ort.bis then
			return string.format("Haus Nr. %d (%s)", nr, ort.name)
		end
	end
	return string.format("Haus Nr. %d (Hafenstadt)", nr)
end

-- Welche Briefkästen sind mit dem Wagen erreichbar? Stadt (1..99), Wackelhausen, Beerenhof,
-- Perlenbucht. Nicht: Baumhausdorf (oben in den Bäumen), Wabbel-Werke (hier ist das Lager),
-- Inseln (übers Meer).
local function erreichbar(nr: number): boolean
	if nr >= 1 and nr <= 99 then
		return true
	end
	for _, ort in ORTE do
		if nr >= ort.von and nr <= ort.bis then
			return true
		end
	end
	return false
end

local function istFrei(player: Player): boolean
	local hier = freigeschaltet[player]
	if hier ~= nil then
		return hier
	end
	return PlayerData.getFortschritt(player, FREIGABE) >= 1
end

local function freigabeSetzen(player: Player, frei: boolean)
	freigeschaltet[player] = frei
	PlayerData.setFortschritt(player, FREIGABE, if frei then 1 else 0)
end

local function wagenPos(t: Tour): Vector3?
	local w = t.wagen
	local p = w and w.PrimaryPart
	if w and p and gueltig(w) then
		return p.Position
	end
	return nil
end

-- Abschnitt: Adressen wählen ---------------------------------------------------------------------

-- 5 Briefkästen für eine Tour: die erste zufällig, jede weitere in passender Entfernung zur vorigen
-- (nicht zu nah, nicht quer über die ganze Insel), keine aus der letzten Tour.
local function adressenWaehlen(player: Player): { BasePart }?
	local n = anzahlKisten()
	local minA = zahl(cfg().MinAdressAbstand, 80)
	local maxA = zahl(cfg().MaxAdressAbstand, 450)
	local alt = letzteZiele[player] or {}
	local alle, frisch = {}, {}
	local gesehen: { [number]: boolean } = {}
	for _, k in CollectionService:GetTagged(TAG_KASTEN) do
		if k:IsA("BasePart") and gueltig(k) then
			local nr = nummer(k)
			if erreichbar(nr) and not gesehen[nr] then
				gesehen[nr] = true
				table.insert(alle, k)
				if not alt[k] then
					table.insert(frisch, k)
				end
			end
		end
	end
	-- Zu wenig neue Adressen (kleiner Ort, Festland lädt noch): dann dürfen alte mit dabei sein
	local auswahl = if #frisch >= n then frisch else alle
	if #auswahl < n then
		return nil
	end
	local rest = table.clone(auswahl)
	local tour: { BasePart } = {}
	local erste = table.remove(rest, math.random(1, #rest)) :: BasePart
	table.insert(tour, erste)
	while #tour < n and #rest > 0 do
		local von = tour[#tour].Position
		local passend = {}
		local weitGenug = {}
		for i, k in rest do
			local d = (flach(k.Position) - flach(von)).Magnitude
			if d >= minA then
				table.insert(weitGenug, { i = i, d = d })
				if d <= maxA then
					table.insert(passend, { i = i, d = d })
				end
			end
		end
		local liste = if #passend > 0 then passend elseif #weitGenug > 0 then weitGenug else nil
		local index
		if liste then
			table.sort(liste, function(a, b)
				return a.d < b.d
			end)
			index = liste[math.random(1, math.min(4, #liste))].i
		else
			index = math.random(1, #rest)
		end
		table.insert(tour, table.remove(rest, index) :: BasePart)
	end
	return tour
end

-- Abschnitt: Die Kiste ---------------------------------------------------------------------------

local function nurDeko(p: BasePart)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
end

local function teil(name: string, groesse: Vector3, farbe: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = groesse
	p.Color = farbe
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	nurDeko(p)
	return p
end

-- Gelee-Kiste wie bei der Kisten-Schicht. Alle Teile kommen an ihre Lage, BEVOR die Kiste in die Welt
-- kommt; die Kleinteile hängen per Weld mit festem C0 am Körper (siehe KistenJob.neueKiste).
local function kisteAnBrust(brust: BasePart, character: Model): Part
	local koerper = teil("LieferKiste", KISTE, FARBE.Holz, Enum.Material.WoodPlanks)
	local lage = brust.CFrame * TRAGE_VERSATZ
	koerper.CFrame = lage
	local band =
		teil("Klebeband", Vector3.new(0.42, KISTE.Y + 0.04, KISTE.Z + 0.04), FARBE.Band, Enum.Material.SmoothPlastic)
	local fenster = teil("Geleefenster", Vector3.new(0.5, 0.55, 0.06), FARBE.Gelee, Enum.Material.Glass)
	fenster.Transparency = 0.25
	for _, k in { { band, CFrame.new() }, { fenster, CFrame.new(-0.5, 0.05, -KISTE.Z / 2 - 0.02) } } do
		local kind, versatz = k[1], k[2]
		kind.CFrame = lage * versatz
		local w = Instance.new("Weld")
		w.Name = "KistenTeil"
		w.Part0 = koerper
		w.Part1 = kind
		w.C0 = versatz
		w.Parent = kind
		kind.Parent = koerper
	end
	local weld = Instance.new("Weld")
	weld.Name = "TrageWeld"
	weld.Part0 = brust
	weld.Part1 = koerper
	weld.C0 = TRAGE_VERSATZ
	weld.Parent = koerper
	koerper.Anchored = false
	koerper.Parent = character
	return koerper
end

local function kisteWeg(t: Tour)
	local k = t.kiste
	local traeger = t.traeger
	t.kiste = nil
	t.traeger = nil
	if k then
		k:Destroy()
	end
	if traeger and touren[traeger] ~= t then
		-- Ein Beifahrer hatte die Kiste: seine Anzeige wieder weg
		Jobs.anzeigeLoeschen(traeger)
	end
	local p = t.abgabe
	t.abgabe = nil
	if p then
		p:Destroy()
	end
end

-- Abschnitt: Anzeige -----------------------------------------------------------------------------

local function zielAnzeigen(player: Player, t: Tour)
	local n = #t.ziele
	local s = stand
	if not t.wagen then
		Jobs.hinweis(player, "Dein Lieferwagen ist weg. Hol am Gelee-Express-Stand einen neuen")
		if s then
			Jobs.zielSetzen(player, { pos = s.Position, name = "Gelee-Express", symbol = "🚐" })
		else
			Jobs.zielLoeschen(player)
		end
		return
	end
	if t.nr > n then
		Jobs.hinweis(player, "Alle Kisten geliefert! Bring den Gelee-Express zurück zu den Wabbel-Werken")
		if s then
			Jobs.zielSetzen(player, { pos = s.Position, name = "Wabbel-Werke", symbol = "🚐" })
		else
			Jobs.zielLoeschen(player)
		end
		return
	end
	local kasten = t.ziele[t.nr]
	local helfer = t.traeger
	if t.kiste and helfer and helfer ~= player then
		Jobs.hinweis(
			player,
			string.format("🤝 %s bringt die Kiste zu %s (%d/%d)", helfer.DisplayName, adresse(kasten), t.nr, n)
		)
	elseif t.kiste then
		Jobs.hinweis(
			player,
			string.format("Bring die Gelee-Kiste zum Briefkasten von %s (%d/%d)", adresse(kasten), t.nr, n)
		)
	else
		Jobs.hinweis(
			player,
			string.format("Fahr zu %s und lade hinten am Wagen eine Kiste aus (%d/%d)", adresse(kasten), t.nr, n)
		)
	end
	Jobs.zielSetzen(
		player,
		{ pos = kasten.Position, nr = nummer(kasten), name = "Haus " .. nummer(kasten), symbol = SYMBOL }
	)
end

local function beenden(player: Player)
	local t = touren[player]
	touren[player] = nil
	if t then
		kisteWeg(t)
		local w = t.wagen
		t.wagen = nil
		if w then
			Fahrzeuge.entfernen(w)
		end
	end
	Jobs.anzeigeLoeschen(player)
	Jobs.beenden(player, ART)
end

-- Abschnitt: Der Wagen ---------------------------------------------------------------------------

-- Freier Abholplatz (Bodenmitte und Blickrichtung) oder nil
local function freierPlatz(): CFrame?
	local groesse = Vector3.new(7, 8, 13.5)
	for _, p in abholplaetze do
		if gueltig(p) then
			local cf = p.CFrame
			if Fahrzeuge.platzFrei(cf, groesse) then
				return cf
			end
		end
	end
	return nil
end

local ausladen: (Player, Tour, Player?) -> ()

-- Prompt "Kiste ausladen" an der Hecktür (nur für den Fahrer-Besitzer sichtbar)
local function heckPrompt(player: Player, t: Tour, wagen: Model)
	local wurzel = wagen.PrimaryPart
	if not wurzel then
		return
	end
	local punkt = Instance.new("Attachment")
	punkt.Name = "Hecktuer"
	punkt.Position = HECK
	punkt.Parent = wurzel
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "AusladenPrompt"
	prompt.ActionText = "Kiste ausladen"
	prompt.ObjectText = "Gelee-Express"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	Jobs.besitzerPrompt(prompt, player)
	-- Beifahrer aus der Gruppe dürfen auch ausladen (Hud.luau zeigt ihnen den Prompt)
	prompt:SetAttribute("GruppeDarf", true)
	prompt.Parent = punkt
	prompt.Triggered:Connect(function(wer)
		if touren[player] == t and t.wagen == wagen and (wer == player or Gruppe.zusammen(wer, player)) then
			ausladen(player, t, wer)
		end
	end)
end

-- Neuen Wagen auf einen Abholplatz stellen. true = hat geklappt.
local function wagenHolen(player: Player, t: Tour): boolean
	local cf = freierPlatz()
	if not cf then
		Jobs.meldung(player, "Alle Abholplätze sind gerade belegt. Versuch es gleich nochmal!")
		Jobs.klang(player, "Nein")
		return false
	end
	local wagen = Fahrzeuge.erzeugen(TYP, cf, player, { farbe = Fahrzeugtypen.GELEE_EXPRESS_LACK })
	if not wagen then
		Jobs.meldung(player, "Der Lieferwagen springt gerade nicht an. Versuch es gleich nochmal!")
		Jobs.klang(player, "Nein")
		return false
	end
	t.wagen = wagen
	heckPrompt(player, t, wagen)
	return true
end

-- Abschnitt: Annehmen, Ausladen, Abgeben, Zurückbringen ----------------------------------------

local function annehmen(player: Player)
	local s = stand
	if not s or not Jobs.lebt(player) or not Jobs.nahGenug(player, s.Position, 16) then
		return
	end
	local t = touren[player]
	if t then
		-- Tour läuft schon: neuen Wagen holen (der alte steckt fest, ist weg oder zu weit weg)
		local w = t.wagen
		if w and Fahrzeuge.fahrzeugVon(player) == w then
			return
		end
		if w then
			Fahrzeuge.entfernen(w)
			t.wagen = nil
		end
		if wagenHolen(player, t) then
			Jobs.meldung(player, "Hier ist ein frischer Gelee-Express. Deine Tour geht weiter!")
			Jobs.klang(player, "Plopp")
		end
		zielAnzeigen(player, t)
		return
	end
	if not istFrei(player) then
		Jobs.meldung(
			player,
			"Der Gelee-Express ist noch leer: Bring erst 5 Kisten zur Laderampe (Kisten-Schicht), dann kannst Du ausliefern!"
		)
		Jobs.klang(player, "Nein")
		return
	end
	local ziele = adressenWaehlen(player)
	if not ziele then
		Jobs.meldung(player, "Die Adressen werden noch sortiert. Versuch es gleich nochmal!")
		Jobs.klang(player, "Nein")
		return
	end
	if not freierPlatz() then
		Jobs.meldung(player, "Alle Abholplätze sind gerade belegt. Versuch es gleich nochmal!")
		Jobs.klang(player, "Nein")
		return
	end
	-- Ein Job pro Spieler (läuft ein anderer, gibt es zuerst eine Warnung)
	if not Jobs.beginnen(player, ART) then
		return
	end
	local neu: Tour = {
		wagen = nil,
		ziele = ziele,
		nr = 1,
		kiste = nil,
		traeger = nil,
		helfer = {},
		abgabe = nil,
		legVon = s.Position,
		legStart = os.clock(),
		verdient = 0,
	}
	touren[player] = neu
	if not wagenHolen(player, neu) then
		beenden(player)
		return
	end
	local merken = {}
	for _, k in ziele do
		merken[k] = true
	end
	letzteZiele[player] = merken
	Jobs.klang(player, "JobStart")
	Jobs.meldung(
		player,
		string.format("Gelee-Lieferjob! Steig in den Gelee-Express und liefere %d Kisten aus.", #ziele)
	)
	zielAnzeigen(player, neu)
end

-- Zu schnell für einen ehrlichen Lieferwagen (Teleport-Schutz)
local function zuSchnell(player: Player)
	Jobs.meldung(player, "Hoppla, so schnell fährt nicht mal der Gelee-Express! Kurz verschnaufen.")
	Jobs.klang(player, "Nein")
end

local abgeben: (Player, Tour, BasePart, Player?) -> ()

-- player = Fahrer (seine Tour), wer = wer am Heck steht (der Fahrer oder ein Beifahrer aus seiner Gruppe)
ausladen = function(player: Player, t: Tour, wer: Player?)
	local traeger = wer or player
	if t.nr > #t.ziele then
		Jobs.meldung(traeger, "Der Wagen ist leer. Bring ihn zurück zu den Wabbel-Werken!")
		Jobs.klang(traeger, "Nein")
		return
	end
	if t.kiste then
		Jobs.meldung(
			traeger,
			if t.traeger == traeger
				then "Du trägst schon eine Kiste!"
				else "Die Kiste für dieses Haus ist schon unterwegs!"
		)
		Jobs.klang(traeger, "Nein")
		return
	end
	if traeger ~= player and Jobs.aktiv(traeger) ~= nil then
		Jobs.meldung(traeger, "Zum Mithelfen beende erst Deinen eigenen Job.")
		Jobs.klang(traeger, "Nein")
		return
	end
	local character = traeger.Character
	local h = character and character:FindFirstChildOfClass("Humanoid")
	local brust = character and character:FindFirstChild("UpperTorso")
	local w = t.wagen
	local wurzel = w and w.PrimaryPart
	if not (h and brust and brust:IsA("BasePart") and wurzel) or h.Health <= 0 or h.SeatPart then
		return
	end
	if not Jobs.nahGenug(traeger, wurzel.CFrame * HECK, 12) then
		return
	end
	local kasten = t.ziele[t.nr]
	if not gueltig(kasten) then
		return
	end
	local abstand = (flach(wurzel.Position) - flach(kasten.Position)).Magnitude
	if abstand > zahl(cfg().WagenAbstand, 40) then
		Jobs.meldung(traeger, "Fahr erst zu " .. adresse(kasten) .. ". Dort lädst du die Kiste aus!")
		Jobs.klang(traeger, "Nein")
		return
	end
	-- Teleport-Schutz: der Weg vom letzten Halt hierher braucht Zeit
	local weg = (flach(kasten.Position) - flach(t.legVon)).Magnitude
	local tempo = (Fahrzeugtypen.TYPEN[TYP].tempo or 44) * 1.2
	if os.clock() - t.legStart < math.max(1, (weg - 60) / tempo) then
		zuSchnell(traeger)
		return
	end

	t.kiste = kisteAnBrust(brust :: BasePart, character :: Model)
	t.traeger = traeger
	Jobs.klang(traeger, "KisteAuf")
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LieferPrompt"
	prompt.ActionText = "Gelee-Kiste abgeben"
	prompt.ObjectText = "Haus Nr. " .. nummer(kasten)
	prompt.HoldDuration = 0.2
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	Jobs.besitzerPrompt(prompt, traeger)
	prompt.Parent = kasten
	prompt.Triggered:Connect(function(wer)
		if wer == traeger and touren[player] == t and t.traeger == traeger then
			abgeben(player, t, kasten, traeger)
		end
	end)
	t.abgabe = prompt
	zielAnzeigen(player, t)
	if traeger ~= player then
		Jobs.aktion(traeger)
		Jobs.hinweis(traeger, "Bring die Gelee-Kiste zum Briefkasten von " .. adresse(kasten))
		Jobs.zielSetzen(
			traeger,
			{ pos = kasten.Position, nr = nummer(kasten), name = "Haus " .. nummer(kasten), symbol = SYMBOL }
		)
		Jobs.meldung(player, "🤝 " .. traeger.DisplayName .. " bringt die Kiste hin!")
	end
end

-- Hilfe der Gruppe in dieser Tour (noch da und noch in der Gruppe des Fahrers)
local function helferListe(player: Player, t: Tour): { Player }
	local liste = {}
	for p in t.helfer do
		if p.Parent and Gruppe.zusammen(player, p) then
			table.insert(liste, p)
		end
	end
	return liste
end

abgeben = function(player: Player, t: Tour, kasten: BasePart, wer: Player?)
	local traeger = wer or player
	if not t.kiste or t.ziele[t.nr] ~= kasten or t.traeger ~= traeger then
		return
	end
	if not Jobs.lebt(traeger) or not Jobs.nahGenug(traeger, kasten.Position, zahl(cfg().MaxAbstand, 12)) then
		return
	end
	local weg = (flach(kasten.Position) - flach(t.legVon)).Magnitude
	local lohn = math.floor(zahl(cfg().LohnProKiste, 12) + zahl(cfg().ProStud, 0.08) * weg + 0.5)
	kisteWeg(t)
	if traeger ~= player then
		t.helfer[traeger] = true
		Jobs.klang(traeger, "KisteAb", t.nr)
		Jobs.meldung(traeger, string.format("Geliefert! Kiste %d/%d für %s", t.nr, #t.ziele, player.DisplayName))
	end
	-- Fahrer und alle, die in dieser Tour mitgeholfen haben, teilen sich den Lohn (Teamkasse)
	Gruppe.lohn(player, ART, lohn, helferListe(player, t))
	t.verdient += lohn
	Jobs.klang(player, "KisteAb", t.nr)
	Jobs.klang(player, "Abgeliefert", lohn)
	Jobs.meldung(player, string.format("Geliefert! +%d Perlen (%d/%d)", lohn, t.nr, #t.ziele))
	if t.nr >= #t.ziele then
		-- Wagen leer: Für die nächste Tour braucht es wieder eine Kisten-Schicht
		freigabeSetzen(player, false)
	end
	t.nr += 1
	t.legVon = kasten.Position
	t.legStart = os.clock()
	zielAnzeigen(player, t)
end

-- Wagen ist zurück an den Wabbel-Werken: Rückgabe-Bonus, Tour geschafft
local function zurueck(player: Player, t: Tour)
	local p = wagenPos(t)
	if not p then
		return
	end
	local weg = (flach(p) - flach(t.legVon)).Magnitude
	local tempo = (Fahrzeugtypen.TYPEN[TYP].tempo or 44) * 1.2
	if os.clock() - t.legStart < math.max(1, (weg - 60) / tempo) then
		return -- später nochmal prüfen
	end
	local lohn = math.floor(zahl(cfg().RueckgabeBonus, 25) + zahl(cfg().ProStud, 0.08) * weg + 0.5)
	Gruppe.lohn(player, ART, lohn, helferListe(player, t))
	t.verdient += lohn
	Jobs.klang(player, "Abgeliefert", lohn)
	Jobs.klang(player, "Bonus", lohn)
	Jobs.meldung(
		player,
		string.format("Tour geschafft! +%d Perlen Rückgabe-Bonus, zusammen %d Perlen.", lohn, t.verdient)
	)
	task.delay(3, function()
		if player.Parent and not touren[player] and not istFrei(player) then
			Jobs.meldung(player, "Für die nächste Tour erst wieder 5 Kisten zur Laderampe bringen!")
		end
	end)
	beenden(player)
end

-- Abschnitt: Aufpassen ---------------------------------------------------------------------------

local function aufpassen()
	local s = stand
	local radius = zahl(cfg().Rueckgabe, 24)
	for player, t in touren do
		-- Trägt ein Beifahrer die Kiste: Ist er weg, umgeplumpst, nicht mehr in der Gruppe oder hat einen
		-- eigenen Job angefangen, zerplatscht sie (im Wagen sind noch genug)
		local helfer = t.traeger
		if t.kiste and helfer and helfer ~= player then
			local figur = helfer.Character
			local weg = not helfer.Parent
				or not Jobs.lebt(helfer)
				or not Gruppe.zusammen(player, helfer)
				or Jobs.aktiv(helfer) ~= nil
				or not (figur and t.kiste:IsDescendantOf(figur))
				or (figur ~= nil and figur:GetAttribute("Ragdoll") == true)
			if weg then
				kisteWeg(t)
				if helfer.Parent then
					Jobs.meldung(helfer, "Platsch! Die Kiste ist hin. Hol eine neue hinten aus dem Lieferwagen.")
				end
				zielAnzeigen(player, t)
			end
		end
		local w = t.wagen
		if w and (not gueltig(w) or (wagenPos(t) or Vector3.zero).Y < -30) then
			-- Wagen ist weg (ins Meer gefahren und versunken, aus der Welt gefallen)
			if gueltig(w) then
				Fahrzeuge.entfernen(w)
			end
			t.wagen = nil
			kisteWeg(t)
			Jobs.meldung(player, "Dein Lieferwagen ist weg! Hol am Gelee-Express-Stand einen neuen.")
			zielAnzeigen(player, t)
		elseif t.nr > #t.ziele and s then
			local p = wagenPos(t)
			if p then
				local nah = (flach(p) - flach(s.Position)).Magnitude <= radius
				for _, a in abholplaetze do
					if (flach(p) - flach(a.Position)).Magnitude <= radius then
						nah = true
					end
				end
				if nah then
					zurueck(player, t)
				end
			end
		end
	end
end

-- Abschnitt: Stand und Abholplätze (das Festland kommt erst nach dem Start) ----------------------

local function neuerStand(marke: Instance)
	if not marke:IsA("BasePart") or stand then
		return
	end
	stand = marke
	local typ = Fahrzeugtypen.TYPEN[TYP]
	local ok, wagen = pcall(typ.bauer, marke.CFrame * CFrame.new(0, typ.schwebe or 0.05, 0), nil)
	if not ok or not wagen then
		warn("[LieferJob] Stand-Wagen konnte nicht gebaut werden: " .. tostring(wagen))
		return
	end
	local m = wagen :: Model
	m.Name = "GeleeExpressStand"
	-- Vorne am Wagen (er schaut zum Hof) hängt "Lieferjob annehmen"
	local wurzel = m.PrimaryPart
	if wurzel then
		local punkt = Instance.new("Attachment")
		punkt.Name = "JobPunkt"
		punkt.Position = Vector3.new(0, 3.5, -5.5)
		punkt.Parent = wurzel
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "LieferJobPrompt"
		prompt.ActionText = "Lieferjob annehmen"
		prompt.ObjectText = "Gelee-Express"
		prompt.HoldDuration = 0.3
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		Jobs.jobPrompt(prompt, nil, ART) -- während der eigenen Tour: zweiter Prompt "Neuer Lieferwagen"
		prompt.Parent = punkt
		prompt.Triggered:Connect(annehmen)
		local neu = Instance.new("ProximityPrompt")
		neu.Name = "NeuerWagenPrompt"
		neu.ActionText = "Neuer Lieferwagen"
		neu.ObjectText = "Gelee-Express"
		neu.HoldDuration = 0.6
		neu.MaxActivationDistance = 10
		neu.RequiresLineOfSight = false
		Jobs.jobPrompt(neu, ART, nil)
		neu.Parent = punkt
		neu.Triggered:Connect(annehmen)
	end
	m.Parent = marke.Parent or (welt and welt.Ordner) or workspace
end

local function neuerAbholplatz(marke: Instance)
	if marke:IsA("BasePart") and not table.find(abholplaetze, marke) then
		table.insert(abholplaetze, marke)
		-- Tor 4 zuerst (direkt neben dem Stand), dann die anderen
		table.sort(abholplaetze, function(a, b)
			local s = stand
			if not s then
				return a.Position.X < b.Position.X
			end
			return (a.Position - s.Position).Magnitude < (b.Position - s.Position).Magnitude
		end)
	end
end

local function beobachte(tag: string, fn: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(marke)
		local ok, fehler = pcall(fn, marke)
		if not ok then
			warn("[LieferJob] " .. tag .. ": " .. tostring(fehler))
		end
	end)
	for _, marke in CollectionService:GetTagged(tag) do
		local ok, fehler = pcall(fn, marke)
		if not ok then
			warn("[LieferJob] " .. tag .. ": " .. tostring(fehler))
		end
	end
end

-- Abschnitt: Figur, Verlassen, Start -------------------------------------------------------------

local function beiFigur(player: Player, character: Model)
	if touren[player] then
		beenden(player)
		Jobs.meldung(player, "Dein Gelee-Lieferjob wurde abgebrochen.")
	end
	-- Umplumpsen mit Kiste in den Ärmchen: die Kiste zerplatscht, im Wagen sind noch genug
	character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
		local t = touren[player]
		if t and t.kiste and character:GetAttribute("Ragdoll") == true and player.Character == character then
			kisteWeg(t)
			Jobs.klang(player, "Plopp")
			Jobs.meldung(player, "Platsch! Die Kiste ist hin. Hol eine neue hinten aus dem Lieferwagen.")
			zielAnzeigen(player, t)
		end
	end)
end

function LieferJob.init(w, r, Glibb)
	welt = w
	Jobs.init(r)
	Jobs.registrieren(ART, {
		name = "Gelee-Lieferjob",
		bei = "beim Gelee-Lieferjob",
		wechsel = "zum Gelee-Lieferjob",
		abbrechen = function(player: Player)
			beenden(player)
		end,
	})

	-- Geschaffte Kisten-Schicht belädt den Gelee-Express für eine Tour (und wird gezählt)
	KistenJob.beiSchichtGeschafft(function(player: Player)
		local vorher = istFrei(player)
		local ersteSchicht = PlayerData.getFortschritt(player, FORTSCHRITT) == 0
		freigabeSetzen(player, true)
		PlayerData.setFortschritt(player, FORTSCHRITT, PlayerData.getFortschritt(player, FORTSCHRITT) + 1)
		if not vorher then
			task.wait(2.5)
			if player.Parent then
				Jobs.meldung(
					player,
					if ersteSchicht
						then "Neu: Am Gelee-Express vor der Laderampe wartet jetzt der Gelee-Lieferjob!"
						else "Der Gelee-Express ist beladen: Du kannst eine Liefertour fahren!"
				)
				Jobs.klang(player, "Bonus")
			end
		end
	end)

	beobachte(TAG_STAND, neuerStand)
	beobachte(TAG_ABHOLUNG, neuerAbholplatz)

	Glibb.beimSpawnen(beiFigur)
	Players.PlayerRemoving:Connect(function(player)
		beenden(player)
		letzteZiele[player] = nil
		freigeschaltet[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(0.5)
			local ok, fehler = pcall(aufpassen)
			if not ok then
				warn("[LieferJob] " .. tostring(fehler))
			end
		end
	end)
end

-- Nur für Tests in Studio / der Simulation
LieferJob._intern = {
	touren = touren,
	annehmen = annehmen,
	ausladen = function(player: Player)
		local t = touren[player]
		if t then
			ausladen(player, t)
		end
	end,
	abgeben = function(player: Player)
		local t = touren[player]
		if t and t.ziele[t.nr] then
			abgeben(player, t, t.ziele[t.nr])
		end
	end,
	aufpassen = aufpassen,
	adressenWaehlen = adressenWaehlen,
	freischalten = function(player: Player)
		freigabeSetzen(player, true)
	end,
	istFrei = istFrei,
}

return LieferJob
