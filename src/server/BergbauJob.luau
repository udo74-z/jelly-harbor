-- Job Bergwerk am Puddingvulkan (Bergwerk in Zonen/Bergwerk.luau)
-- Ablauf: Am Hackenbrett Spitzhacke und Grubenhelm nehmen (Tag ErzHackeStelle): Dann läuft die Uhr
-- (Config.Erz.Dauer, Jobs.uhrStarten). Bis sie abläuft, die markierte Erzader hauen, der Erzbrocken springt in
-- den Bauch. Mit vollem Bauch zur Lore am Mundloch und an der Rutsche abladen (Tag ErzAnnahme). Jede Ader hat
-- die Härte ihrer Sorte (Config.Erz.Haerte), ein Schlag zieht den Schaden der Spitzhacke ab (Werkzeuge.luau:
-- Stufe aus der Schmiede vor dem Bergwerk). Ist die Zeit um, endet die Schicht (Erz im Bauch zählt nicht) mit
-- einer Zusammenfassung, bei neuem Rekord mit Bonus.
-- Die Adern baut dieser Job auf den Aderplätzen (Tag ErzAderplatz) selbst und lässt sie nachwachsen.
-- Gruppen: "Gang" (Hauptstollen, Erzgang, Nordstollen), "Tiefe" (Tiefe Kammer am Ende des Nordstollens),
-- "Halle" (Kristallhöhle = Glitzerdom hinter der Vorhalle, Adern K1 .. K6). Die Halle bekommt nur, wer schon
-- Config.Erz.KristallAb Erze abgeladen hat (Spieler-Attribut ErzGesamt, gespeichert); vorher sperrt ein Gitter am
-- Durchbruch (Bergbau.luau, nur auf dem eigenen Client). Wer in die Tiefe Kammer oder in die Kristallhöhle geht,
-- bekommt dort eine Ader markiert, solange er an seiner alten noch nicht gehauen hat.
--
-- Was der Client daraus macht (Bergbau.luau): Arm-Schwung, Funken und Klang ErzSchlag aus den Ader-
-- Attributen, Lore-Fahrt aus FahrtStart. Der Server bewegt die Lore nie; er setzt nur Attribute.
--
-- Attribute am Ader-Modell (Tag ErzAder):
--   Nr, Id, Gruppe ("Gang"/"Tiefe"/"Halle"), Basis, Normale, Zustand ("Bereit", "Reserviert", "Leer", "Waechst"),
--   Besitzer (UserId oder nil), Schlaege, SchlaegeNoetig (mit der Hacke des Besitzers), Art ("Kupfer", "Eisen",
--   "Gold", "Kristall"), Stufe (1..3), LetzterHauer (UserId des letzten Schlags)
-- Attribute an der Lore (Tag ErzLore): Fuellung, FahrtStart (Serverzeit oder nil), FahrtDauer
-- Spieler-Attribut ErzImBauch (Zahl, nil ohne Job), Figur-Attribut ErzHacke (true mit Spitzhacke).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local Gruppe = require(script.Parent.Gruppe)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)
local Ragdoll = require(script.Parent.Ragdoll)
local Werkzeuge = require(script.Parent.Werkzeuge)

local BergbauJob = {}

local ART = "Erz" -- Name dieses Jobs für Jobs.luau (Spieler-Attribut JobArt)
local TAG_HACKESTELLE = "ErzHackeStelle"
local TAG_ANNAHME = "ErzAnnahme"
local TAG_LORE = "ErzLore"
local TAG_ADERPLATZ = "ErzAderplatz"
local TAG_ADER = "ErzAder"

local SYMBOL_ADER = "⛏️"
local SYMBOL_LORE = "🚃"
local SYMBOL_WAECHST = "⏳"

-- Zielmarke "Lore": westlich der Lore an der freien Spur (die Rutsche ist 6,8 bis 8,9 Studs entfernt)
local LORE_ZIEL = Vector3.new(-3.5, 17.5, -714)

-- Die Erzsorten in fester Reihenfolge (so würfelt der Zufall in jedem Lauf gleich)
local SORTEN = { "Kupfer", "Eisen", "Gold", "Kristall" }
local SORTE_FARBE = {
	Kupfer = Color3.fromRGB(255, 150, 90),
	Eisen = Color3.fromRGB(196, 208, 232),
	Gold = Color3.fromRGB(255, 214, 70),
	Kristall = Color3.fromRGB(255, 140, 214),
}

local FARBE = {
	Fels = Color3.fromRGB(104, 80, 76),
	FelsLeer = Color3.fromRGB(150, 128, 120),
	Markierung = Color3.fromRGB(255, 140, 40),
	Stiel = Color3.fromRGB(204, 150, 96),
	Knauf = Color3.fromRGB(120, 78, 52),
	Zwinge = Color3.fromRGB(110, 118, 140),
	Kopf = Color3.fromRGB(150, 160, 184),
	Arm = Color3.fromRGB(176, 186, 206),
	Spitze = Color3.fromRGB(236, 240, 248),
	Helm = Color3.fromRGB(255, 206, 84),
	Krempe = Color3.fromRGB(240, 184, 60),
	Lampenring = Color3.fromRGB(110, 118, 140),
	Lampe = Color3.fromRGB(255, 248, 214),
	Licht = Color3.fromRGB(255, 236, 190),
}

-- Standardwerte, falls in Config.Erz etwas fehlt (dieselben Zahlen wie dort)
local STANDARD_PREISE = { Kupfer = 12, Eisen = 16, Gold = 25, Kristall = 45 }
local STANDARD_HAERTE = { Kupfer = 6, Eisen = 8, Gold = 11, Kristall = 14 }
local STANDARD_GEWICHTE = {
	Gang = { Kupfer = 55, Eisen = 35, Gold = 10 },
	Tiefe = { Kupfer = 25, Eisen = 45, Gold = 30 },
	Halle = { Gold = 30, Kristall = 70 },
}
local SCHLAG_LUFT = 0.85 -- der Server zählt Schläge schon ab 85 % der Pause (Netz-Schwankungen)
-- Bereiche im Berg (Weltkarte.Hohlraeume): Wer dort steht, bekommt eine Ader dieser Gruppe markiert
local BEREICHE = { Glitzerdom = "Halle", Durchgang = "Halle", TiefeKammer = "Tiefe" }

-- Spitzhacke in der rechten Hand. Gemessen (spec-bergbau Anhang C): Stiel 15° hoch und 40° nach außen,
-- der Kopf steht quer zur Kamera. So sieht man aus der Standardkamera von hinten den ganzen Kopf.
-- HACKE_DREHUNG gilt relativ zum Fäustling (BasisC0), die Faust sitzt 0,5 über dem Stielende.
local HACKE_DREHUNG =
	CFrame.fromMatrix(Vector3.zero, Vector3.new(-0.307, -0.931, -0.198), Vector3.new(0.670, -0.063, -0.740))
local HACKE_GRIFF = HACKE_DREHUNG * CFrame.new(0, 1.3, 0)
-- Ohne rechte Hand: Hacke schräg auf dem Rücken (am UpperTorso)
local HACKE_RUECKEN = CFrame.new(0, 0, 0.9) * CFrame.Angles(0, 0, math.rad(40))
-- Grubenhelm auf der Kopf-Hülle (GlibbKoerper.Kopf), im Raum der Hülle: wackelt mit dem Gelee
local HELM_C0 = CFrame.new(0, 1.18, 0.12)

-- Erzbrocken im Bauch (an LowerTorso): links, rechts, Mitte vorn (vorn = -Z)
local BAUCH_PLAETZE = {
	Vector3.new(-0.32, -0.38, -0.3),
	Vector3.new(0.34, -0.42, -0.26),
	Vector3.new(0, -0.05, -0.42),
}
local BAUCH_ERZ = 0.55 -- Durchmesser eines Brockens im Bauch

-- Die vier Erzbrocken auf dem Ader-Felsen: (u, v) auf der Vorderseite und Durchmesser bei voller Größe
local ADER_ERZE = {
	{ u = -0.85, v = 0.55, d = 0.75 },
	{ u = 0.75, v = 0.75, d = 0.6 },
	{ u = 0.2, v = -0.6, d = 0.8 },
	{ u = -0.4, v = -0.25, d = 0.65 },
}
local STUFE_GROESSE = { 0.35, 0.7, 1 } -- Größe der Brocken beim Nachwachsen (Stufe 1, 2, 3)
local FELS_GROESSE = Vector3.new(3.6, 3.0, 1.9)
local MARKIERUNG_GROESSE = Vector3.new(4.6, 4.0, 0.5)

type Ader = {
	nr: number,
	id: string,
	gruppe: string, -- "Gang", "Tiefe" oder "Halle"
	basis: Vector3, -- Mitte des Felsens
	normale: Vector3, -- zeigt von der Wand in den Gang
	stand: Vector3, -- hier steht man beim Hauen
	marker: BasePart,
	modell: Model?,
	fels: BasePart?,
	erze: { BasePart },
	markierung: BasePart?,
	zustand: string, -- "Bereit", "Reserviert", "Leer", "Waechst"
	art: string,
	stufe: number,
	besitzer: Player?,
	schlaege: number,
	schlaegeNoetig: number, -- mit der Hacke des Besitzers (beim Reservieren berechnet)
	schlagPause: number, -- Pause der Hacke des Besitzers (Sekunden)
	letzterSchlag: number, -- os.clock()
	ersterSchlag: number, -- os.clock() des ersten Schlags seit dem Reservieren (für bauchStart)
	reserviertSeit: number,
	reserviertAb: Vector3, -- wo der Spieler beim Reservieren stand (für die Zeitprüfung)
	helfer: { [Player]: number }, -- Gruppenmitglieder, die mithauen: Zeit ihres letzten Schlags (os.clock)
	bereitAb: number, -- os.clock(), ab wann die Ader wieder bereit ist
	bauNr: number, -- veraltete task.delay-Aufrufe erkennen sich daran
	entfernt: boolean, -- Marker ist weg (Festland abgeräumt)
}

type Brocken = { art: string, teil: BasePart?, hauzeit: number } -- hauzeit: so lange dauerte das Hauen mindestens

type Schicht = {
	abgeladen: number, -- in dieser Schicht schon abgeladene Erze
	verdient: number, -- Perlen in dieser Schicht
	bauch: { Brocken }, -- Brocken im Bauch, in Hau-Reihenfolge
	ader: Ader?, -- reservierte Ader
	wartet: boolean, -- keine Ader frei
	hacke: Model?,
	helm: Model?,
	figur: Model?, -- Figur beim Start (für das Aufräumen)
	letztesErzSeit: number, -- os.clock() des letzten Brockens (für die Mindestzeit beim Abladen)
	letztesErzBei: Vector3, -- Basis der Ader dieses Brockens
	bauchStart: number, -- erster Schlag der Ader, deren Brocken als erster in den leeren Bauch kam
	zurLore: boolean, -- nach dem Umplumpsen mit vollem Bauch erst abladen
}

local adern: { Ader } = {}
local schichten: { [Player]: Schicht } = {}
local warteliste: { Player } = {}
local ordner: Folder? = nil -- alles, was der Job in die Welt baut (Adern, herausgekullerte Brocken)
local hackeStelle: BasePart? = nil
local annahme: BasePart? = nil
local welt = nil

-- Lore: Füllung, Plätze für die Brocken und die laufende Fahrt (der Client bewegt sie, Bergbau.luau)
local lore: Model? = nil
local lorePlaetze: { [number]: BasePart } = {}
local loreFuellung = 0
local loreWarte: { string } = {} -- Brocken, die während einer Fahrt vor dem Auskippen kamen
local letzteFahrt = -math.huge -- os.clock() beim Start der letzten Fahrt
local fahrtNr = 0
local faehrt = false
local fahrtSeit = 0 -- os.clock() beim Start der laufenden Fahrt
local fahrtDauer = 6

-- Ein Zufallsgenerator für alle Entscheidungen des Jobs (die Test-API kann ihn ersetzen)
local rng = Random.new()
local zufallsQuelle: (() -> number)? = nil
local function zufall(): number
	local q = zufallsQuelle
	if q then
		local ok, w = pcall(q)
		if ok and type(w) == "number" and w == w then
			return math.clamp(w, 0, 0.999999)
		end
	end
	return rng:NextNumber()
end

-- Abschnitt: Kleine Helfer -----------------------------------------------------------------------

local function cfg(): { [string]: any }
	local e = (Config :: any).Erz
	return if type(e) == "table" then e else {}
end

-- Nur endliche Zahlen gelten, sonst der Standard
local function zahl(x: any, standard: number): number
	return if type(x) == "number" and x == x and math.abs(x) ~= math.huge then x else standard
end

-- Config.Erz-Wert, bei jedem Gebrauch neu gelesen (die Sim kürzt Zeiten zur Laufzeit)
local function wert(name: string, standard: number): number
	return zahl(cfg()[name], standard)
end

local function schichtDauer(): number
	return math.max(1, wert("Dauer", 180))
end

local function bauchGroesse(): number
	return math.max(1, math.floor(wert("Bauch", 3)))
end

-- Härte einer Erzsorte (Config.Erz.Haerte)
local function haerte(art: string): number
	local h = cfg().Haerte
	if type(h) ~= "table" then
		h = STANDARD_HAERTE
	end
	return math.max(1, zahl(h[art], STANDARD_HAERTE[art] or 6))
end

-- Darf der Spieler in die Kristallhöhle? (insgesamt KristallAb Erze abgeladen)
local function kristallOffen(player: Player): boolean
	return Werkzeuge.zaehler(player, "ErzGesamt") >= math.max(0, wert("KristallAb", 20))
end

local function loreVoll(): number
	return math.max(1, math.floor(wert("LoreVoll", 12)))
end

-- Perlen für ein Erz dieser Sorte (Config.Erz.Preise; fehlt die Sorte, gibt es nichts)
local function preis(art: string): number
	local p = cfg().Preise
	if type(p) ~= "table" then
		p = STANDARD_PREISE
	end
	return math.max(0, math.floor(zahl(p[art], 0)))
end

-- Neue Sorte für eine Ader der Gruppe würfeln (Config.Erz.Gewichte). Ohne Gewichte: Kupfer.
local function wuerfleArt(gruppe: string): string
	local alle = cfg().Gewichte
	if type(alle) ~= "table" then
		alle = STANDARD_GEWICHTE
	end
	local g = alle[gruppe]
	if type(g) ~= "table" then
		return "Kupfer"
	end
	local summe = 0
	for _, sorte in SORTEN do
		summe += math.max(0, zahl(g[sorte], 0))
	end
	if summe <= 0 then
		return "Kupfer"
	end
	local r = zufall() * summe
	for _, sorte in SORTEN do
		local w = math.max(0, zahl(g[sorte], 0))
		if w > 0 then
			if r < w then
				return sorte
			end
			r -= w
		end
	end
	-- Rundung: die letzte Sorte mit Gewicht
	for i = #SORTEN, 1, -1 do
		if math.max(0, zahl(g[SORTEN[i]], 0)) > 0 then
			return SORTEN[i]
		end
	end
	return "Kupfer"
end

-- Gold und Kristall leuchten (Neon), Kupfer und Eisen nicht
local function erzMaterial(art: string): Enum.Material
	return if art == "Gold" or art == "Kristall" then Enum.Material.Neon else Enum.Material.SmoothPlastic
end

local function erzFarbe(art: string): Color3
	return SORTE_FARBE[art] or SORTE_FARBE.Kupfer
end

local function wurzelVon(player: Player): BasePart?
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	return if wurzel and wurzel:IsA("BasePart") then wurzel else nil
end

-- Liegt die Figur gerade (Umplumpsen)? Das Attribut setzt Ragdoll.luau, die Abfrage ist doppelt sicher.
local function istUmgefallen(player: Player): boolean
	local character = player.Character
	if not character then
		return false
	end
	return character:GetAttribute("Ragdoll") == true or Ragdoll.istUmgefallen(character)
end

-- Ist der Bauch voll? Dann geht es zur Lore.
local function bauchFertig(s: Schicht): boolean
	return #s.bauch >= bauchGroesse()
end

-- "(⛏️ 4)" für den Hinweis: so viele Erze sind in dieser Schicht schon abgeladen
local function zaehler(s: Schicht, _voll: boolean?): string
	return string.format("(%s %d)", SYMBOL_ADER, s.abgeladen)
end

local function zuSchnell(player: Player)
	Jobs.meldung(player, "Hoppla, zu schnell! Kurz verschnaufen und nochmal.")
	Jobs.klang(player, "Nein")
end

local function markiere(inst: Instance, tag: string)
	pcall(function()
		CollectionService:AddTag(inst, tag)
	end)
end

-- Ordner für alles, was der Job in die Welt baut (Workspace.Welt.Bergbau; das Zonen-Modell heißt "Bergwerk")
local function jobOrdner(): Folder
	local f = ordner
	if f and f.Parent then
		return f
	end
	local neu = Instance.new("Folder")
	neu.Name = "Bergbau"
	neu.Parent = (welt and welt.Ordner) or Workspace
	ordner = neu
	return neu
end

-- Teil, das der Job baut: verankert, glatt, ohne Kollision, Abfragen und Berührung
local function jobTeil(name: string, form: Enum.PartType?, groesse: Vector3, farbe: Color3, material: Enum.Material)
	local p = Instance.new("Part")
	p.Name = name
	if form then
		p.Shape = form
	end
	p.Size = groesse
	p.Color = farbe
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

-- Ellipsoid in der Größe des Teils (SpecialMesh Sphere mit Scale 1: Kollision und Form passen zusammen)
local function kugelMesh(p: BasePart)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = Vector3.new(1, 1, 1)
	mesh.Parent = p
end

local function schweisse(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

local function neuerPrompt(name: string, aktion: string, objekt: string, halten: number, weite: number)
	local p = Instance.new("ProximityPrompt")
	p.Name = name
	p.ActionText = aktion
	p.ObjectText = objekt
	p.HoldDuration = halten
	p.MaxActivationDistance = weite
	p.RequiresLineOfSight = false
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.GamepadKeyCode = Enum.KeyCode.ButtonX
	return p
end

-- Prompt-Rückruf sicher ausführen: ein Fehler stört den Server nicht
local function sicher(was: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[BergbauJob] " .. was .. ": " .. tostring(fehler))
	end
end

-- Abschnitt: Anzeige (Hinweis und Zielmarke) -------------------------------------------------------

local function zielAder(player: Player, s: Schicht, a: Ader)
	Jobs.zielSetzen(player, {
		pos = a.basis + a.normale * 1.5 + Vector3.new(0, 2.5, 0),
		name = a.art .. "-Ader",
		symbol = SYMBOL_ADER,
	})
	if a.gruppe == "Halle" then
		Jobs.hinweis(player, "Hau den Gelee-Kristall " .. zaehler(s))
	else
		Jobs.hinweis(player, "Hau die markierte Erzader " .. zaehler(s))
	end
end

-- Zur Lore: text = "Bauch voll! Bring das Erz zur Lore" oder (nach dem Umplumpsen) "Bring das Erz zur Lore"
local function zielLore(player: Player, s: Schicht, text: string)
	Jobs.zielSetzen(player, { pos = LORE_ZIEL, name = "Lore", symbol = SYMBOL_LORE })
	Jobs.hinweis(player, text .. " " .. zaehler(s, true))
end

-- Warten: Zielmarke vor die Ader, die als Nächstes fertig wird (wie zielAder 1,5 vor der Ader: basis liegt nur 0,4
-- vor der Wand, die Navi-Route dorthin lief an der Wand entlang durch die Türstock-Pfosten im Erzgang)
local function zielWarten(player: Player, s: Schicht)
	local naechste: Ader? = nil
	for _, a in adern do
		if
			(a.zustand == "Leer" or a.zustand == "Waechst")
			and not a.entfernt
			and (naechste == nil or a.bereitAb < naechste.bereitAb)
		then
			naechste = a
		end
	end
	if naechste then
		Jobs.zielSetzen(player, {
			pos = naechste.basis + naechste.normale * 1.5 + Vector3.new(0, 2.5, 0),
			name = "Wächst gerade",
			symbol = SYMBOL_WAECHST,
		})
	else
		Jobs.zielLoeschen(player)
	end
	Jobs.hinweis(player, "Warte kurz, Erz wächst nach " .. zaehler(s))
end

-- Abschnitt: Adern bauen und wachsen lassen ----------------------------------------------------------

local function setzeZustand(a: Ader, zustand: string)
	a.zustand = zustand
	local m = a.modell
	if m then
		m:SetAttribute("Zustand", zustand)
	end
end

-- Farbe, Leuchten und Größe der vier Erzbrocken (Stufe 1..3, sichtbar oder nicht)
local function zeigeErze(a: Ader, sichtbar: boolean)
	local faktor = STUFE_GROESSE[math.clamp(a.stufe, 1, #STUFE_GROESSE)]
	for i, erz in a.erze do
		local d = ADER_ERZE[i].d * faktor
		erz.Size = Vector3.new(d, d, d)
		erz.Color = erzFarbe(a.art)
		erz.Material = erzMaterial(a.art)
		erz.Transparency = if sichtbar then 0 else 1
	end
	local m = a.modell
	if m then
		m:SetAttribute("Art", a.art)
		m:SetAttribute("Stufe", a.stufe)
	end
end

-- Baut das Modell "Erzader" (Tag ErzAder) einmal; danach werden nur Attribute, Größen und Farben geändert
local function baueAder(a: Ader)
	local modell = Instance.new("Model")
	modell.Name = "Erzader"
	modell.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- der Client baut seine Animation am Stück
	-- lokales -Z des Felsens zeigt in den Gang
	local lage = CFrame.lookAt(a.basis, a.basis + a.normale)
	local fels = jobTeil("Fels", nil, FELS_GROESSE, FARBE.Fels, Enum.Material.Slate)
	kugelMesh(fels)
	fels.CFrame = lage
	fels.CanCollide = true
	fels.CanQuery = true -- ein echter Felsbrocken (Kamera, Strahlen)
	fels.CastShadow = true
	fels.Parent = modell
	local erze = {}
	for i, e in ADER_ERZE do
		local erz =
			jobTeil("Erz" .. i, Enum.PartType.Ball, Vector3.new(e.d, e.d, e.d), FARBE.Fels, Enum.Material.SmoothPlastic)
		erz.CFrame = lage * CFrame.new(e.u, e.v, -0.62)
		erz.Parent = modell
		table.insert(erze, erz)
	end
	a.modell = modell
	a.fels = fels
	a.erze = erze
	modell.PrimaryPart = fels
	modell:SetAttribute("Nr", a.nr)
	modell:SetAttribute("Id", a.id)
	modell:SetAttribute("Gruppe", a.gruppe)
	modell:SetAttribute("Basis", a.basis)
	modell:SetAttribute("Normale", a.normale)
	modell:SetAttribute("Zustand", a.zustand)
	modell:SetAttribute("Schlaege", a.schlaege)
	zeigeErze(a, true)
	modell.Parent = jobOrdner()
	markiere(modell, TAG_ADER)
end

-- Leuchtrand hinter dem Felsen, nur für den Besitzer sichtbar (Hud.luau blendet ihn bei anderen aus).
-- Darin der Prompt "Hauen".
local function baueMarkierung(a: Ader, player: Player, beimHauen: (Player, Ader) -> ())
	local m = a.modell
	local fels = a.fels
	if not m or not fels then
		return
	end
	local alt = a.markierung
	if alt then
		alt:Destroy()
	end
	local rand = jobTeil("Markierung", nil, MARKIERUNG_GROESSE, FARBE.Markierung, Enum.Material.Neon)
	kugelMesh(rand)
	rand.Transparency = 0.1
	rand.CFrame = fels.CFrame * CFrame.new(0, 0, 0.35)
	rand:SetAttribute("NurFuerBesitzer", true)
	local prompt = neuerPrompt("ErzHauenPrompt", "Hauen", "Markierte Ader", 0, 8)
	Jobs.besitzerPrompt(prompt, player)
	-- Gruppenmitglieder mit Spitzhacke dürfen mithauen (Hud.luau zeigt ihnen Markierung und Prompt)
	prompt:SetAttribute("GruppeDarf", true)
	prompt:SetAttribute("GruppeJob", ART)
	prompt.Parent = rand
	prompt.Triggered:Connect(function(wer)
		sicher("Hauen", function()
			beimHauen(wer, a)
		end)
	end)
	rand.Parent = m
	a.markierung = rand
end

local function markierungWeg(a: Ader)
	local rand = a.markierung
	if rand then
		rand:Destroy()
	end
	a.markierung = nil
end

-- Besitzer, Schläge und Zustand als Attribute (für Client und Tests)
local function besitzerSetzen(a: Ader, player: Player?)
	a.besitzer = player
	local m = a.modell
	if m then
		m:SetAttribute("Besitzer", if player then player.UserId else nil)
		m:SetAttribute("Schlaege", a.schlaege)
	end
end

-- Abschnitt: Reservieren, Warteliste, Nachwachsen ---------------------------------------------------

local hauen: (Player, Ader) -> () -- weiter unten (Prompt "Hauen")

local function ausWarteliste(player: Player)
	local i = table.find(warteliste, player)
	if i then
		table.remove(warteliste, i)
	end
end

-- Darf für diese Schicht gerade eine Ader reserviert werden?
local function darfReservieren(player: Player, s: Schicht): boolean
	return schichten[player] == s and Jobs.lebt(player) and not s.zurLore and not bauchFertig(s)
end

-- In welchem Bereich (Gruppe) steht der Spieler? "Halle" im Glitzerdom und im Gang dorthin, "Tiefe" in der
-- Tiefen Kammer, sonst nil (Weltkarte.Hohlraeume, BEREICHE)
local function bereichVon(player: Player): string?
	local wurzel = wurzelVon(player)
	if not wurzel then
		return nil
	end
	local p = wurzel.Position
	for _, h in Weltkarte.Hohlraeume do
		local gruppe = BEREICHE[h.id]
		if gruppe and p.X >= h.x0 and p.X < h.x1 and p.Z >= h.z0 and p.Z < h.z1 and p.Y < h.y1 then
			return gruppe
		end
	end
	return nil
end

-- Reserviert eine freie Ader für den Spieler: zufällig eine der Auswahl (3) nächsten freien Adern.
-- nurAder: nur diese (Warteliste), dann ohne Meldung, wenn sie nicht geht. gruppe: nur Adern dieser Gruppe
-- (ohne Meldung, wenn keine frei ist). Adern der Kristallhöhle nur, wenn sie für den Spieler offen ist.
-- true = eine Ader ist markiert.
local function reserviere(player: Player, s: Schicht, nurAder: Ader?, gruppe: string?): boolean
	if not darfReservieren(player, s) or s.ader ~= nil then
		return false
	end
	local halleOffen = kristallOffen(player)
	local frei = {}
	for _, a in adern do
		if
			a.zustand == "Bereit"
			and a.modell
			and not a.entfernt
			and (nurAder == nil or a == nurAder)
			and (gruppe == nil or a.gruppe == gruppe)
			and (halleOffen or a.gruppe ~= "Halle")
		then
			table.insert(frei, a)
		end
	end
	if #frei > 0 then
		local wurzel = wurzelVon(player)
		local von = if wurzel then wurzel.Position else frei[1].stand
		table.sort(frei, function(x: Ader, y: Ader)
			local dx, dy = (x.stand - von).Magnitude, (y.stand - von).Magnitude
			if dx == dy then
				return x.nr < y.nr
			end
			return dx < dy
		end)
		local n = math.clamp(math.floor(wert("Auswahl", 3)), 1, #frei)
		local a = frei[math.clamp(math.floor(zufall() * n) + 1, 1, n)]
		a.schlaege = 0
		a.schlaegeNoetig = Werkzeuge.hiebe(player, "Hacke", haerte(a.art))
		a.schlagPause = Werkzeuge.pause(player, "Hacke")
		a.letzterSchlag = 0
		a.ersterSchlag = 0
		a.helfer = {}
		a.reserviertSeit = os.clock()
		a.reserviertAb = von
		besitzerSetzen(a, player)
		setzeZustand(a, "Reserviert")
		local m = a.modell
		if m then
			m:SetAttribute("SchlaegeNoetig", a.schlaegeNoetig)
		end
		baueMarkierung(a, player, hauen)
		s.ader = a
		s.wartet = false
		ausWarteliste(player)
		zielAder(player, s, a)
		return true
	end
	if nurAder or gruppe then
		return false
	end
	s.wartet = true
	if not table.find(warteliste, player) then
		table.insert(warteliste, player)
	end
	Jobs.meldung(player, "Alle Adern sind gerade leer. Gleich wächst neues Erz nach!")
	zielWarten(player, s)
	return false
end

-- Eine Ader ist wieder bereit: der am längsten Wartende bekommt genau sie
local function bedieneWarteliste(a: Ader)
	if a.zustand ~= "Bereit" or a.entfernt then
		return
	end
	for _, player in table.clone(warteliste) do
		local s = schichten[player]
		if not s or not s.wartet then
			ausWarteliste(player)
		elseif Jobs.lebt(player) and reserviere(player, s, a) then
			Jobs.meldung(player, "Neues Erz ist nachgewachsen! Die Ader leuchtet.")
			Jobs.klang(player, "JobStart")
			return
		end
	end
end

-- Markierung weg, Ader wieder frei (z. B. wenn der Job endet). Die Warteliste bedient der Aufrufer.
local function freigeben(a: Ader)
	a.schlaege = 0
	a.ersterSchlag = 0
	markierungWeg(a)
	besitzerSetzen(a, nil)
	local m = a.modell
	if m then
		m:SetAttribute("SchlaegeNoetig", nil)
	end
	setzeZustand(a, "Bereit")
end

-- Ader ist leer gehauen: grau, die Brocken weg. Nach NachwachsZeit / 5 wächst neues Erz in drei Stufen,
-- nach NachwachsZeit ist sie wieder bereit. Eine veraltete bauNr heißt: inzwischen ist etwas anderes passiert.
local function leeren(a: Ader)
	if a.entfernt then
		return
	end
	a.bauNr += 1
	local nr = a.bauNr
	markierungWeg(a)
	a.schlaege = 0
	a.ersterSchlag = 0
	besitzerSetzen(a, nil)
	setzeZustand(a, "Leer")
	zeigeErze(a, false)
	local fels = a.fels
	if fels then
		fels.Color = FARBE.FelsLeer
	end
	local dauer = math.max(0, wert("NachwachsZeit", 15))
	a.bereitAb = os.clock() + dauer

	local function aktuell(): boolean
		return a.bauNr == nr and not a.entfernt
	end
	-- Die drei Schritte hängen aneinander (0,2 / 0,6 / 1,0 · dauer), so bleibt die Reihenfolge immer gleich
	local function fertig()
		if not aktuell() then
			return
		end
		a.stufe = 3
		zeigeErze(a, true)
		local f = a.fels
		if f then
			f.Color = FARBE.Fels
		end
		setzeZustand(a, "Bereit")
		bedieneWarteliste(a)
	end
	task.delay(dauer * 0.2, function()
		if not aktuell() then
			return
		end
		a.art = wuerfleArt(a.gruppe)
		a.stufe = 1
		setzeZustand(a, "Waechst")
		zeigeErze(a, true)
		task.delay(dauer * 0.4, function()
			if not aktuell() then
				return
			end
			a.stufe = 2
			zeigeErze(a, true)
			task.delay(dauer * 0.4, fertig)
		end)
	end)
end

-- Abschnitt: Spitzhacke und Grubenhelm -------------------------------------------------------------

-- BasisC0 des rechten Fäustlings (Glibb.luau: zwei Teile "Faeustling", gesucht ist der an RightHand)
local function faeustlingC0(character: Model, hand: BasePart): CFrame
	local koerper = character:FindFirstChild("GlibbKoerper")
	if koerper then
		for _, teil in koerper:GetChildren() do
			if teil.Name == "Faeustling" then
				for _, w in teil:GetChildren() do
					if w:IsA("Weld") and w.Name == "GlibbWeld" and w.Part0 == hand then
						local c0 = w:GetAttribute("BasisC0")
						if typeof(c0) == "CFrame" then
							return c0
						end
					end
				end
			end
		end
	end
	return CFrame.new()
end

-- Teil eines getragenen Werkzeugs: lose (am Weld), masselos, ohne Kollision, Abfragen und Berührung
local function werkzeugTeil(p: BasePart, parent: Instance, schatten: boolean)
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = schatten
	p.Parent = parent
end

-- Spitzhacke: Stiel mit Knauf und Zwinge, Kopf mit zwei schrägen Armen und spitzen Enden (spec 4.3).
-- Alle Lagen relativ zur Stielmitte (+Y = Stiel zum Kopf, +Z = Kopfachse); alles an den Stiel geschweißt.
local function baueHacke(): Model
	local m = Instance.new("Model")
	m.Name = "Spitzhacke"
	local stiel = jobTeil("Stiel", nil, Vector3.new(0.32, 3.6, 0.32), FARBE.Stiel, Enum.Material.Wood)
	stiel.CFrame = CFrame.new()
	werkzeugTeil(stiel, m, true)
	local function dazu(p: BasePart, lage: CFrame, schatten: boolean)
		p.CFrame = lage
		werkzeugTeil(p, m, schatten)
		schweisse(stiel, p)
	end
	dazu(
		jobTeil("Knauf", nil, Vector3.new(0.42, 0.3, 0.42), FARBE.Knauf, Enum.Material.Wood),
		CFrame.new(0, -1.8, 0),
		false
	)
	dazu(
		jobTeil("Zwinge", nil, Vector3.new(0.4, 0.35, 0.4), FARBE.Zwinge, Enum.Material.Metal),
		CFrame.new(0, 1.05, 0),
		false
	)
	dazu(
		jobTeil("Kopf", nil, Vector3.new(0.6, 0.72, 0.8), FARBE.Kopf, Enum.Material.Metal),
		CFrame.new(0, 1.6, 0),
		true
	)
	local armHinten = CFrame.new(0, 1.48, 0.95) * CFrame.Angles(math.rad(14), 0, 0)
	local armVorn = CFrame.new(0, 1.48, -0.95) * CFrame.Angles(math.rad(-14), 0, 0)
	dazu(jobTeil("ArmHinten", nil, Vector3.new(0.46, 0.46, 1.15), FARBE.Arm, Enum.Material.Metal), armHinten, true)
	dazu(jobTeil("ArmVorn", nil, Vector3.new(0.46, 0.46, 1.15), FARBE.Arm, Enum.Material.Metal), armVorn, true)
	-- Spitzen: Keile, die dünne Kante zeigt nach außen
	for _, sp in
		{
			{ name = "SpitzeHinten", lage = armHinten * CFrame.new(0, 0, 0.85) * CFrame.Angles(0, math.pi, 0) },
			{ name = "SpitzeVorn", lage = armVorn * CFrame.new(0, 0, -0.85) },
		}
	do
		local keil = Instance.new("WedgePart")
		keil.Name = sp.name
		keil.Size = Vector3.new(0.46, 0.46, 0.6)
		keil.Color = FARBE.Spitze
		keil.Material = Enum.Material.Metal
		keil.TopSurface = Enum.SurfaceType.Smooth
		keil.BottomSurface = Enum.SurfaceType.Smooth
		dazu(keil, sp.lage, false)
	end
	m.PrimaryPart = stiel
	return m
end

-- Färbt Kopf und Arme in der Farbe der Werkzeug-Stufe (Config.Werkzeuge.Hacke), die Spitzen heller.
-- Beste Stufe: die Spitzen leuchten.
local function faerbeHacke(player: Player, m: Model)
	local farbe = Werkzeuge.farbe(player, "Hacke")
	if not farbe then
		return
	end
	local leuchtet = Werkzeuge.stufe(player, "Hacke") >= Werkzeuge.maxStufe("Hacke")
	for _, name in { "Kopf", "ArmHinten", "ArmVorn" } do
		local p = m:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			p.Color = farbe
		end
	end
	for _, name in { "SpitzeHinten", "SpitzeVorn" } do
		local p = m:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			p.Color = farbe:Lerp(Color3.new(1, 1, 1), 0.55)
			p.Material = if leuchtet then Enum.Material.Neon else Enum.Material.Metal
		end
	end
end

local function baueHackeFuer(player: Player): Model
	local m = baueHacke()
	faerbeHacke(player, m)
	return m
end

-- Grubenhelm: gelbe Kappe (Ellipsoid), Krempe, Lampe vorn (das Licht macht Stimmung.luau lokal).
-- Alles an die Kappe geschweißt.
local function baueHelm(): Model
	local m = Instance.new("Model")
	m.Name = "Grubenhelm"
	local kappe = jobTeil("Kappe", nil, Vector3.new(1, 1, 1), FARBE.Helm, Enum.Material.SmoothPlastic)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = Vector3.new(2.9, 1.25, 3.0)
	mesh.Parent = kappe
	kappe.CFrame = CFrame.new()
	werkzeugTeil(kappe, m, true)
	local function dazu(p: BasePart, lage: CFrame)
		p.CFrame = lage
		werkzeugTeil(p, m, false)
		schweisse(kappe, p)
	end
	dazu(
		jobTeil(
			"Krempe",
			Enum.PartType.Cylinder,
			Vector3.new(0.14, 3.15, 3.15),
			FARBE.Krempe,
			Enum.Material.SmoothPlastic
		),
		CFrame.new(0, -0.32, 0) * CFrame.Angles(0, 0, math.rad(90))
	)
	dazu(
		jobTeil(
			"Lampenring",
			Enum.PartType.Cylinder,
			Vector3.new(0.24, 0.8, 0.8),
			FARBE.Lampenring,
			Enum.Material.Metal
		),
		CFrame.new(0, 0.1, -1.4) * CFrame.Angles(0, math.rad(90), 0)
	)
	local lampe =
		jobTeil("Lampe", Enum.PartType.Cylinder, Vector3.new(0.3, 0.62, 0.62), FARBE.Lampe, Enum.Material.Neon)
	dazu(lampe, CFrame.new(0, 0.1, -1.48) * CFrame.Angles(0, math.rad(90), 0))
	-- Kein Licht vom Server: Die Helmlampe leuchtet nur auf dem eigenen Bildschirm (Stimmung.luau)
	m.PrimaryPart = kappe
	return m
end

-- Ein Werkzeug per Weld an die Figur hängen. Nur beim ersten Mal (noch nicht an der Figur) wird das Teil
-- selbst hingesetzt; hängt es schon am Glibb, würde ein CFrame die ganze Figur mitdrehen. Dann setzt der
-- Weld allein um (nur Part0 und C0). Nicht "GlibbWeld" nennen: Wackeln.luau ließe es sonst mitwackeln.
local function anheften(
	werkzeug: Model,
	teil: BasePart,
	weldName: string,
	teil0: BasePart,
	c0: CFrame,
	character: Model
)
	local weld = teil:FindFirstChild(weldName)
	if not weld or not weld:IsA("Weld") then
		weld = Instance.new("Weld")
		weld.Name = weldName
		weld.Parent = teil
	end
	local w = weld :: Weld
	if werkzeug.Parent ~= character then
		-- Alle Teile an ihre Lage setzen (die Lagen relativ zum Hauptteil merken, bevor sich etwas bewegt)
		local ziel = teil0.CFrame * c0
		local lagen = {}
		for _, p in werkzeug:GetDescendants() do
			if p:IsA("BasePart") then
				table.insert(lagen, { p, teil.CFrame:ToObjectSpace(p.CFrame) })
			end
		end
		for _, l in lagen do
			l[1].CFrame = ziel * l[2]
		end
	end
	w.Part0 = teil0
	w.Part1 = teil
	w.C0 = c0
	w.C1 = CFrame.new()
	if werkzeug.Parent ~= character then
		werkzeug.Parent = character
	end
end

-- Spitzhacke in die rechte Hand (fehlt die Hand: auf den Rücken)
local function halteHacke(player: Player, s: Schicht)
	local character = player.Character
	local hacke = s.hacke
	local stiel = hacke and hacke:FindFirstChild("Stiel")
	if not character or not hacke or not stiel or not stiel:IsA("BasePart") then
		return
	end
	local hand = character:FindFirstChild("RightHand")
	local torso = character:FindFirstChild("UpperTorso")
	if hand and hand:IsA("BasePart") then
		anheften(hacke, stiel, "HackeWeld", hand, faeustlingC0(character, hand) * HACKE_GRIFF, character)
	elseif torso and torso:IsA("BasePart") then
		anheften(hacke, stiel, "HackeWeld", torso, HACKE_RUECKEN, character)
	end
end

-- Grubenhelm auf die Kopf-Hülle (wackelt mit), ohne Hülle auf den Kopf
local function halteHelm(player: Player, s: Schicht)
	local character = player.Character
	local helm = s.helm
	local kappe = helm and helm:FindFirstChild("Kappe")
	if not character or not helm or not kappe or not kappe:IsA("BasePart") then
		return
	end
	local koerper = character:FindFirstChild("GlibbKoerper")
	local huelle = koerper and koerper:FindFirstChild("Kopf")
	local kopf = character:FindFirstChild("Head")
	-- Hut oder Frisur aus dem Kleiderschrank passt nicht unter den Helm
	Jobs.kleidungZeigen(character, "Kopf", false)
	if huelle and huelle:IsA("BasePart") then
		anheften(helm, kappe, "HelmWeld", huelle, HELM_C0, character)
	elseif kopf and kopf:IsA("BasePart") then
		anheften(helm, kappe, "HelmWeld", kopf, HELM_C0, character)
	end
end

-- Abschnitt: Erz im Bauch --------------------------------------------------------------------------

local function bauchMelden(player: Player, s: Schicht)
	player:SetAttribute("ErzImBauch", #s.bauch)
end

-- Platz i im Bauch (mehr als 3 Brocken: die nächste Reihe 0,3 höher)
local function bauchPlatz(i: number): Vector3
	local basis = BAUCH_PLAETZE[((i - 1) % #BAUCH_PLAETZE) + 1]
	return basis + Vector3.new(0, 0.3 * math.floor((i - 1) / #BAUCH_PLAETZE), 0)
end

-- Erzbrocken in den Bauch (an LowerTorso, durch das Gelee zu sehen)
local function inDenBauch(player: Player, s: Schicht, art: string, hauzeit: number)
	local brocken: Brocken = { art = art, teil = nil, hauzeit = hauzeit }
	local character = player.Character
	local torso = character and character:FindFirstChild("LowerTorso")
	if character and torso and torso:IsA("BasePart") then
		local p = jobTeil(
			"BauchErz",
			Enum.PartType.Ball,
			Vector3.new(BAUCH_ERZ, BAUCH_ERZ, BAUCH_ERZ),
			erzFarbe(art),
			erzMaterial(art)
		)
		local c0 = CFrame.new(bauchPlatz(#s.bauch + 1))
		p.Anchored = false
		p.Massless = true
		-- CFrame nur vor dem Anheften setzen, danach hält der Weld den Brocken
		p.CFrame = torso.CFrame * c0
		p.Parent = character
		local weld = Instance.new("Weld")
		weld.Name = "ErzWeld"
		weld.Part0 = torso
		weld.Part1 = p
		weld.C0 = c0
		weld.Parent = p
		brocken.teil = p
	end
	table.insert(s.bauch, brocken)
	if #s.bauch == 1 then
		Jobs.bauchFenster(character, true)
	end
	bauchMelden(player, s)
end

-- Bauch leeren (Abladen, Job-Ende): alle Brocken weg, Bauch-Fenster zu
local function bauchLeeren(player: Player, s: Schicht)
	local figuren = {}
	for _, b in s.bauch do
		local teil = b.teil
		if teil then
			local f = teil.Parent
			if f and f:IsA("Model") and not table.find(figuren, f) then
				table.insert(figuren, f)
			end
			teil:Destroy()
		end
	end
	table.clear(s.bauch)
	for _, f in figuren do
		Jobs.bauchFenster(f, false)
	end
	Jobs.bauchFenster(player.Character, false)
end

-- Ein Brocken kullert heraus (nur zum Anschauen, nach 2 Sekunden ist er weg)
local function herauskullern(player: Player, b: Brocken)
	local teil = b.teil
	if not teil then
		return
	end
	local weld = teil:FindFirstChild("ErzWeld")
	if weld then
		weld:Destroy()
	end
	local wurzel = wurzelVon(player)
	local von = if wurzel then wurzel.Position else teil.Position
	teil.Name = "KullerErz"
	teil.Parent = jobOrdner()
	-- erst jetzt (nicht mehr an der Figur) darf die Lage gesetzt werden
	teil.CFrame = CFrame.new(von + Vector3.new(0, 0.5, 0))
	teil.Massless = false
	teil.CanCollide = true
	teil.Anchored = false
	local w = zufall() * math.pi * 2
	teil.AssemblyLinearVelocity = Vector3.new(math.cos(w) * 6, 10, math.sin(w) * 6)
	task.delay(2, function()
		teil:Destroy()
	end)
end

-- Abschnitt: Lore (der Server setzt nur den Zustand, Bergbau.luau bewegt sie) ---------------------------

local function loreAttribute()
	local m = lore
	if m then
		m:SetAttribute("Fuellung", loreFuellung)
	end
end

-- Wie viele Brocken passen sichtbar hinein (LoreVoll, höchstens so viele Plätze wie die Lore hat)
local function lorePlatzZahl(): number
	local plaetze = 0
	for _ in lorePlaetze do
		plaetze += 1
	end
	return if plaetze > 0 then math.min(loreVoll(), plaetze) else loreVoll()
end

-- Einen Brocken sichtbar in den nächsten freien Platz legen (volle Lore: der Rest verfällt, nur Optik)
local function legeInLore(art: string)
	if loreFuellung >= lorePlatzZahl() then
		return
	end
	loreFuellung += 1
	local p = lorePlaetze[loreFuellung]
	if p then
		p.Color = erzFarbe(art)
		p.Material = erzMaterial(art)
		p.Transparency = 0
	end
	loreAttribute()
end

local function loreAusleeren()
	for _, p in lorePlaetze do
		p.Transparency = 1
	end
	loreFuellung = 0
	loreAttribute()
end

-- Vor dem Auskippen einer Fahrt (0,55 · Dauer) warten neue Brocken, danach liegen sie gleich drin
local function vorDemAuskippen(): boolean
	return faehrt and os.clock() < fahrtSeit + 0.55 * fahrtDauer
end

-- Lore fährt zum Erzbunker, kippt aus und kommt zurück (nur Optik, der Client bewegt sie)
local function fahrt()
	if faehrt then
		return
	end
	fahrtNr += 1
	local nr = fahrtNr
	faehrt = true
	fahrtSeit = os.clock()
	letzteFahrt = fahrtSeit
	fahrtDauer = math.max(0, wert("FahrtDauer", 6))
	local m = lore
	if m then
		-- erst die Dauer, zuletzt der Start: der Client fährt los, sobald FahrtStart kommt
		m:SetAttribute("FahrtDauer", fahrtDauer)
		m:SetAttribute("FahrtStart", Workspace:GetServerTimeNow())
	end
	task.delay(0.55 * fahrtDauer, function()
		if fahrtNr ~= nr then
			return
		end
		loreAusleeren()
		local warte = loreWarte
		loreWarte = {}
		for _, art in warte do
			legeInLore(art)
		end
	end)
	task.delay(fahrtDauer, function()
		if fahrtNr ~= nr then
			return
		end
		faehrt = false
		local lm = lore
		if lm then
			lm:SetAttribute("FahrtStart", nil)
		end
		if loreFuellung >= lorePlatzZahl() then
			fahrt()
		end
	end)
end

-- Abgeladene Brocken in die Lore. Gibt je Brocken den Füllstand zurück (für den Klang ErzRein).
local function loreRein(arten: { string }): { number }
	local staende = {}
	for _, art in arten do
		if vorDemAuskippen() then
			if #loreWarte < loreVoll() then
				table.insert(loreWarte, art)
			end
			table.insert(staende, math.clamp(#loreWarte, 1, loreVoll()))
		else
			legeInLore(art)
			table.insert(staende, math.clamp(loreFuellung, 1, loreVoll()))
		end
	end
	if not faehrt and loreFuellung >= lorePlatzZahl() then
		fahrt()
	end
	return staende
end

-- Abschnitt: Hauen, Abladen, Umplumpsen --------------------------------------------------------------

-- Prompt "Hauen" an der Markierung der reservierten Ader
local aderGeschafft: (Player, Schicht, Ader, number) -> ()

-- Ein Gruppenmitglied haut an der markierten Ader eines anderen mit. Jeder Schlag zählt wie einer des
-- Besitzers; der Brocken springt in dessen Bauch, den Lohn teilt die Teamkasse (Gruppe.lohn).
local function mithauen(wer: Player, a: Ader)
	local besitzer = a.besitzer
	local s = besitzer and schichten[besitzer]
	if not besitzer or not s or s.ader ~= a or a.zustand ~= "Reserviert" or a.entfernt then
		return
	end
	if not Gruppe.zusammen(wer, besitzer) or not schichten[wer] then
		return -- nur in derselben Gruppe und mit Spitzhacke (eigene Schicht läuft)
	end
	if not Jobs.lebt(wer) or istUmgefallen(wer) then
		return
	end
	if not Jobs.nahGenug(wer, a.basis, wert("HauAbstand", 9)) then
		return
	end
	local jetzt = os.clock()
	if jetzt - (a.helfer[wer] or -math.huge) < Werkzeuge.pause(wer, "Hacke") * SCHLAG_LUFT then
		return
	end
	a.helfer[wer] = jetzt
	if a.schlaege == 0 then
		a.ersterSchlag = jetzt
	end
	a.schlaege += 1
	Jobs.aktion(wer)
	local m = a.modell
	if m then
		m:SetAttribute("LetzterHauer", wer.UserId)
		m:SetAttribute("Schlaege", a.schlaege)
	end
	if a.schlaege >= a.schlaegeNoetig then
		aderGeschafft(besitzer, s, a, jetzt)
	end
end

hauen = function(player: Player, a: Ader)
	if a.besitzer ~= player then
		mithauen(player, a)
		return
	end
	local s = schichten[player]
	if not s or s.ader ~= a or a.zustand ~= "Reserviert" or a.besitzer ~= player or a.entfernt then
		return
	end
	if not Jobs.lebt(player) or istUmgefallen(player) then
		return -- im Umgefallen-Zustand zählt kein Schlag (die schon gezählten bleiben)
	end
	if not Jobs.nahGenug(player, a.basis, wert("HauAbstand", 9)) then
		return
	end
	local jetzt = os.clock()
	if jetzt - a.letzterSchlag < a.schlagPause * SCHLAG_LUFT then
		return -- zu schnell gedrückt: still ignorieren (Kinder hämmern gern auf die Taste)
	end
	if a.schlaege == 0 then
		-- Schutz vor Teleport-Tricks: der Weg vom Reservieren bis zur Ader braucht etwas Zeit
		-- (18 = Prompt-Reichweite und Puffer, so wird ein ehrlicher Spieler mit allen Stufen nie abgelehnt)
		local noetig = math.max(0, (a.reserviertAb - a.basis).Magnitude - 18) / Jobs.tempoFuer(player)
		if jetzt - a.reserviertSeit < noetig then
			zuSchnell(player)
			return
		end
		a.ersterSchlag = jetzt
	end
	a.schlaege += 1
	a.letzterSchlag = jetzt
	local m = a.modell
	if m then
		-- Daraus machen die Clients Schwung, Funken, Wackeln und den Klang ErzSchlag
		m:SetAttribute("LetzterHauer", player.UserId)
		m:SetAttribute("Schlaege", a.schlaege)
	end
	if a.schlaege < a.schlaegeNoetig then
		return
	end
	aderGeschafft(player, s, a, jetzt)
end

-- Die Ader ist leer: der Brocken springt in den Bauch des Besitzers
aderGeschafft = function(player: Player, s: Schicht, a: Ader, jetzt: number)
	local art = a.art
	local erster = a.ersterSchlag
	-- Mit Helfern geht das Hauen schneller (für die Zeitprüfung beim Abladen)
	local mit = 1
	for _ in a.helfer do
		mit += 1
	end
	local hauzeit = math.max(0, a.schlaegeNoetig - 1) * a.schlagPause * SCHLAG_LUFT / mit
	leeren(a)
	s.ader = nil
	if #s.bauch == 0 then
		s.bauchStart = erster
	end
	inDenBauch(player, s, art, hauzeit)
	s.letztesErzSeit = jetzt
	s.letztesErzBei = a.basis
	Jobs.klang(player, "ErzPlopp")
	if art == "Gold" then
		Jobs.klang(player, "ErzKling", 1)
		Jobs.meldung(player, "Gold! Glück gehabt!")
	elseif art == "Kristall" then
		Jobs.klang(player, "ErzKling", 2)
		Jobs.meldung(player, "Ein Gelee-Kristall! Der ist selten!")
	end
	if bauchFertig(s) then
		zielLore(player, s, "Bauch voll! Bring das Erz zur Lore")
		if #s.bauch >= bauchGroesse() then
			Jobs.meldung(player, "Dein Bauch ist voll. Ab zur Lore!")
		end
	else
		reserviere(player, s)
	end
end

-- Klänge nacheinander: je Brocken ErzRein (0,12 s Abstand), danach Abgeliefert und Bonus
local function ablageKlaenge(player: Player, staende: { number }, lohn: number, bonus: number?)
	local function schluss()
		Jobs.klang(player, "Abgeliefert", lohn)
		if bonus then
			Jobs.klang(player, "Bonus", bonus)
		end
	end
	local function rein(i: number)
		if i > #staende then
			schluss()
			return
		end
		Jobs.klang(player, "ErzRein", staende[i])
		if i < #staende then
			task.delay(0.12, rein, i + 1)
		else
			schluss()
		end
	end
	rein(1)
end

-- Prompt "Erz abladen" an der Rutsche
local beenden: (Player, string?) -> () -- weiter unten
local function abladen(player: Player)
	local s = schichten[player]
	if not s then
		return
	end
	if #s.bauch == 0 then
		Jobs.meldung(player, "Du hast noch kein Erz im Bauch. Hau zuerst eine Erzader!")
		Jobs.klang(player, "Nein")
		return
	end
	local stelle = annahme
	if not stelle or not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, wert("MaxAbstand", 12)) then
		return
	end
	-- Schutz vor Tricks: der Weg von der letzten Ader und das Hauen aller Brocken brauchen Zeit.
	-- d - (HauAbstand + MaxAbstand): beim letzten Schlag höchstens 9 von der Ader, hier höchstens 12 weg.
	-- Kein fester Sockel: ein ehrlicher Turbo-Spieler ist von H1/H2 in gut 0,05 s da.
	local jetzt = os.clock()
	local reichweite = wert("HauAbstand", 9) + wert("MaxAbstand", 12)
	local weg = math.max(0, (s.letztesErzBei - stelle.Position).Magnitude - reichweite) / Jobs.tempoFuer(player)
	local ganz = 0
	for _, b in s.bauch do
		ganz += b.hauzeit
	end
	if jetzt - s.letztesErzSeit < weg or jetzt - s.bauchStart < ganz then
		zuSchnell(player)
		return
	end

	local arten = {}
	local lohn = 0
	for _, b in s.bauch do
		table.insert(arten, b.art)
		lohn += preis(b.art)
	end
	local vorher = Werkzeuge.zaehler(player, "ErzGesamt")
	s.abgeladen += #arten
	s.verdient += lohn
	bauchLeeren(player, s)
	bauchMelden(player, s)
	local staende = loreRein(arten)
	Gruppe.lohn(player, ART, lohn)
	ablageKlaenge(player, staende, lohn, nil)
	Jobs.meldung(player, string.format("Abgeladen! +%d Perlen (schon %d Erze)", lohn, s.abgeladen))
	-- Gesamtzahl (gespeichert): bei KristallAb öffnet sich die Kristallhöhle (Gitter am Durchbruch, Bergbau.luau)
	local gesamt = Werkzeuge.zaehlerDazu(player, "ErzGesamt", #arten)
	local ab = math.max(0, wert("KristallAb", 20))
	if vorher < ab and gesamt >= ab then
		Jobs.klang(player, "Bonus", 0)
		Jobs.meldung(
			player,
			"Die Kristallhöhle ist offen! Geh durch den Erzgang nach Westen: Gelee-Kristalle bringen am meisten Perlen."
		)
	end
	s.zurLore = false
	local a = s.ader
	if a then
		zielAder(player, s, a) -- Abladen geht auch mit 1 oder 2 Brocken: die markierte Ader bleibt
	elseif s.wartet then
		zielWarten(player, s)
	else
		reserviere(player, s)
	end
end

-- Umplumpsen: der zuletzt gehauene Brocken kullert heraus (Gummi-Körper hält ihn manchmal fest)
local function plumps(player: Player, s: Schicht)
	if #s.bauch == 0 then
		return
	end
	local chance = Faehigkeiten.halteChance(player)
	if chance > 0 and zufall() < chance then
		Jobs.meldung(player, "Gummi-Bauch hält das Erz fest!")
		return
	end
	local warVoll = bauchFertig(s)
	local b = table.remove(s.bauch)
	if b then
		herauskullern(player, b)
	end
	if #s.bauch == 0 then
		Jobs.bauchFenster(player.Character, false)
	end
	bauchMelden(player, s)
	Jobs.klang(player, "Plopp")
	Jobs.meldung(player, "Plumps! Ein Erzbrocken ist dir rausgekullert.")
	if #s.bauch > 0 and (warVoll or s.zurLore) then
		-- Wer zwei Brocken trägt, soll erst abladen: das Ziel bleibt die Lore, keine neue Ader
		s.zurLore = true
		zielLore(player, s, "Bring das Erz zur Lore")
		return
	end
	s.zurLore = false
	local a = s.ader
	if a then
		zielAder(player, s, a) -- der Zähler im Hinweis ist jetzt kleiner
	elseif s.wartet then
		zielWarten(player, s)
	else
		reserviere(player, s)
	end
end

-- Abschnitt: Beginnen und Beenden ----------------------------------------------------------------

-- Räumt alles auf, was zur Schicht gehört, und beendet den Job bei Jobs.luau. Mehrfach aufrufen schadet
-- nicht. Jobs.beenden ruft abbrechen NICHT auf, darum muss das Aufräumen hier passieren.
beenden = function(player: Player, meldung: string?)
	local s = schichten[player]
	-- Zuerst austragen: sonst bekäme der Spieler beim Freigeben die eigene Ader aus der Warteliste
	schichten[player] = nil
	local frei: { Ader } = {}
	if s then
		bauchLeeren(player, s)
		for _, werkzeug in { s.hacke, s.helm } do
			if werkzeug then
				werkzeug:Destroy()
			end
		end
		s.hacke, s.helm, s.ader = nil, nil, nil
		local figur = s.figur
		if figur then
			Jobs.kleidungZeigen(figur, "Kopf", true) -- Hut aus dem Kleiderschrank wieder zeigen
			figur:SetAttribute("ErzHacke", nil)
		end
	end
	local character = player.Character
	if character then
		character:SetAttribute("ErzHacke", nil)
	end
	-- Keine Ader gehört danach noch diesem Spieler
	for _, a in adern do
		if a.besitzer == player and not a.entfernt then
			if a.zustand == "Reserviert" then
				freigeben(a)
				table.insert(frei, a)
			else
				besitzerSetzen(a, nil)
			end
		end
	end
	ausWarteliste(player)
	player:SetAttribute("ErzImBauch", nil)
	if s or Jobs.aktiv(player) == ART then
		Jobs.anzeigeLoeschen(player)
	end
	Jobs.beenden(player, ART)
	if meldung then
		Jobs.meldung(player, meldung)
	end
	for _, a in frei do
		bedieneWarteliste(a)
	end
end

-- Die Uhr ist abgelaufen: Rekord prüfen, Schicht beenden (Erz im Bauch verfällt), Bilanz zeigen
local function zeitUm(player: Player)
	local s = schichten[player]
	if not s then
		return
	end
	local anzahl, verdient = s.abgeladen, s.verdient
	local neu, alt = Werkzeuge.rekord(player, "RekordErz", anzahl)
	local bonus = 0
	if neu and anzahl > 0 then
		bonus = math.max(0, math.floor(wert("RekordBonus", 25)))
		PlayerData.addPerlen(player, bonus)
	end
	beenden(player, nil)
	-- Feierabend-Fahrt: Die Lore fährt hinaus, wenn etwas drin ist und die letzte Fahrt lange genug her ist
	if anzahl > 0 and loreFuellung > 0 and not faehrt and os.clock() - letzteFahrt >= wert("FahrtPause", 30) then
		fahrt()
	end
	Jobs.klang(player, "ZeitUm")
	local text = string.format("Schicht vorbei! %d Erz, +%d Perlen.", anzahl, verdient + bonus)
	if neu and anzahl > 0 then
		Jobs.klang(player, "Bonus", bonus)
		text ..= string.format(" Neuer Rekord (vorher %d)! +%d Rekord-Bonus.", alt, bonus)
	else
		text ..= string.format(" Dein Rekord: %d.", alt)
	end
	local gesamt = Werkzeuge.zaehler(player, "ErzGesamt")
	local ab = math.max(0, wert("KristallAb", 20))
	if gesamt < ab then
		text ..= string.format(" Noch %d Erz bis zur Kristallhöhle.", ab - gesamt)
	end
	Jobs.meldung(player, text)
end

-- Prompt "Spitzhacke nehmen" am Hackenbrett: der Job beginnt
local function hackeNehmen(player: Player, stelle: BasePart)
	if schichten[player] then
		return
	end
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, wert("MaxAbstand", 12)) then
		return
	end
	if #adern == 0 or not annahme or not lore then
		Jobs.meldung(player, "Das Bergwerk ist noch nicht fertig. Schau gleich nochmal vorbei!")
		Jobs.klang(player, "Nein")
		return
	end
	-- Ein Job pro Spieler (läuft ein anderer, gibt es zuerst nur eine Warnung). Erst danach wird etwas gebaut.
	if not Jobs.beginnen(player, ART) then
		return
	end
	local s: Schicht = {
		abgeladen = 0,
		bauch = {},
		ader = nil,
		wartet = false,
		hacke = baueHackeFuer(player),
		helm = baueHelm(),
		figur = player.Character,
		letztesErzSeit = 0,
		letztesErzBei = Vector3.zero,
		bauchStart = 0,
		zurLore = false,
		verdient = 0,
	}
	schichten[player] = s
	halteHacke(player, s)
	halteHelm(player, s)
	local character = player.Character
	if character then
		character:SetAttribute("ErzHacke", true)
	end
	bauchMelden(player, s)
	Jobs.klang(player, "HackeAuf")
	Jobs.klang(player, "JobStart")
	local dauer = schichtDauer()
	local text = if dauer % 60 == 0
		then string.format("%d Minuten", math.floor(dauer / 60))
		else string.format("%d Sekunden", math.floor(dauer))
	Jobs.meldung(player, "Bergwerk! Du hast " .. text .. ": Hau so viel Erz wie möglich und bring es zur Lore.")
	Jobs.uhrStarten(player, ART, dauer, zeitUm)
	reserviere(player, s)
end

-- Prompt "Hacke zurückhängen" am Hackenbrett: Feierabend (Erz im Bauch wird nicht bezahlt)
local function hackeZurueck(player: Player, stelle: BasePart)
	if not schichten[player] then
		return
	end
	if not Jobs.nahGenug(player, stelle.Position, wert("MaxAbstand", 12)) then
		return
	end
	beenden(player, "Spitzhacke zurückgehängt. Feierabend!")
	Jobs.klang(player, "HackeAuf")
end

-- Abschnitt: Stellen finden (das Festland kommt erst nach dem Start) ------------------------------

local function neueHackeStelle(stelle: Instance)
	if not stelle:IsA("BasePart") or stelle:FindFirstChild("HackeNehmenPrompt") then
		return
	end
	if hackeStelle and hackeStelle.Parent then
		warn("[BergbauJob] Zweites Hackenbrett wird nicht benutzt: " .. stelle:GetFullName())
		return
	end
	hackeStelle = stelle
	local nehmen = neuerPrompt("HackeNehmenPrompt", "Spitzhacke nehmen", "Bergwerk", 0.3, 10)
	Jobs.jobPrompt(nehmen, nil, ART) -- nicht während des Bergwerk-Jobs
	nehmen.Parent = stelle
	nehmen.Triggered:Connect(function(player)
		sicher("Spitzhacke nehmen", function()
			hackeNehmen(player, stelle)
		end)
	end)
	local zurueck = neuerPrompt("HackeZurueckPrompt", "Hacke zurückhängen", "Bergwerk", 0.5, 10)
	Jobs.jobPrompt(zurueck, ART, nil) -- nur während des Bergwerk-Jobs
	zurueck.Parent = stelle
	zurueck.Triggered:Connect(function(player)
		sicher("Hacke zurückhängen", function()
			hackeZurueck(player, stelle)
		end)
	end)
end

local function neueAnnahme(stelle: Instance)
	if not stelle:IsA("BasePart") or stelle:FindFirstChild("ErzAbladenPrompt") then
		return
	end
	if annahme and annahme.Parent then
		warn("[BergbauJob] Zweite Rutsche wird nicht benutzt: " .. stelle:GetFullName())
		return
	end
	annahme = stelle
	-- Der Client macht den Prompt ohne Erz im Bauch unerreichbar (Bergbau.luau, MaxActivationDistance 0)
	local prompt = neuerPrompt("ErzAbladenPrompt", "Erz abladen", "Lore", 0, 10)
	Jobs.jobPrompt(prompt, ART, nil)
	prompt.Parent = stelle
	prompt.Triggered:Connect(function(player)
		sicher("Erz abladen", function()
			abladen(player)
		end)
	end)
	stelle.AncestryChanged:Connect(function()
		if not stelle:IsDescendantOf(game) and annahme == stelle then
			annahme = nil
		end
	end)
end

local function neueLore(m: Instance)
	if not m:IsA("Model") or m == lore then
		return
	end
	if lore and lore.Parent then
		warn("[BergbauJob] Zweite Lore wird nicht benutzt: " .. m:GetFullName())
		return
	end
	lore = m
	lorePlaetze = {}
	for _, p in m:GetDescendants() do
		local platz = p:GetAttribute("Platz")
		if p:IsA("BasePart") and type(platz) == "number" then
			lorePlaetze[platz] = p
		end
	end
	-- Neue Lore: leer und in Ruhe (eine laufende Fahrt der alten Lore zählt nicht mehr)
	fahrtNr += 1
	faehrt = false
	loreWarte = {}
	loreAusleeren()
	m:SetAttribute("FahrtStart", nil)
	m:SetAttribute("FahrtDauer", math.max(0, wert("FahrtDauer", 6)))
	m.AncestryChanged:Connect(function()
		if not m:IsDescendantOf(game) and lore == m then
			lore = nil
			lorePlaetze = {}
		end
	end)
end

-- Aderplatz weg (Festland abgeräumt): Ader abräumen, ihr Besitzer bekommt gleich eine neue
local function aderWeg(a: Ader)
	if a.entfernt then
		return
	end
	local besitzer = a.besitzer
	a.entfernt = true
	a.bauNr += 1
	a.besitzer = nil
	local m = a.modell
	if m then
		m:Destroy()
	end
	a.modell, a.fels, a.markierung, a.erze = nil, nil, nil, {}
	local i = table.find(adern, a)
	if i then
		table.remove(adern, i)
	end
	local s = besitzer and schichten[besitzer]
	if besitzer and s and s.ader == a then
		s.ader = nil
		reserviere(besitzer, s)
	end
end

local function neuerAderplatz(marker: Instance)
	if not marker:IsA("BasePart") then
		return
	end
	for _, a in adern do
		if a.marker == marker then
			return -- schon bekannt
		end
	end
	local function vektor(name: string): Vector3?
		local v = marker:GetAttribute(name)
		if typeof(v) ~= "Vector3" or v.X ~= v.X or v.Y ~= v.Y or v.Z ~= v.Z then
			return nil
		end
		if math.abs(v.X) == math.huge or math.abs(v.Y) == math.huge or math.abs(v.Z) == math.huge then
			return nil
		end
		return v
	end
	local basis, normale, stand = vektor("Basis"), vektor("Normale"), vektor("Stand")
	if not basis or not normale or not stand or normale.Magnitude < 0.5 then
		warn("[BergbauJob] Aderplatz ohne gültige Basis, Normale oder Stand: " .. marker:GetFullName())
		return
	end
	local nr = marker:GetAttribute("Nr")
	local id = marker:GetAttribute("Id")
	local g = marker:GetAttribute("Gruppe")
	local gruppe = if g == "Halle" or g == "Tiefe" then g else "Gang"
	local a: Ader = {
		nr = if type(nr) == "number" then nr else #adern + 1,
		id = if type(id) == "string" then id else "?",
		gruppe = gruppe,
		basis = basis,
		normale = normale.Unit,
		stand = stand,
		marker = marker,
		modell = nil,
		fels = nil,
		erze = {},
		markierung = nil,
		zustand = "Bereit",
		art = wuerfleArt(gruppe),
		stufe = 3,
		besitzer = nil,
		schlaege = 0,
		letzterSchlag = 0,
		ersterSchlag = 0,
		reserviertSeit = 0,
		reserviertAb = basis,
		helfer = {},
		bereitAb = 0,
		bauNr = 0,
		entfernt = false,
		schlaegeNoetig = 1,
		schlagPause = 0.3,
	}
	table.insert(adern, a)
	baueAder(a)
	marker.AncestryChanged:Connect(function()
		if not marker:IsDescendantOf(game) then
			aderWeg(a)
		end
	end)
	bedieneWarteliste(a)
end

local function beobachte(tag: string, fn: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(teil)
		sicher(tag, function()
			fn(teil)
		end)
	end)
	for _, teil in CollectionService:GetTagged(tag) do
		sicher(tag, function()
			fn(teil)
		end)
	end
end

-- Abschnitt: Figur, Verlassen, Aufpassen ---------------------------------------------------------

local ABBRUCH = "Deine Arbeit im Bergwerk wurde abgebrochen."

local function beiFigur(player: Player, character: Model)
	-- Neue Figur (z. B. nach dem Tod): die Schicht ist vorbei
	if schichten[player] then
		beenden(player, ABBRUCH)
	end
	character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
		local s = schichten[player]
		if s and character:GetAttribute("Ragdoll") == true and player.Character == character then
			sicher("Umplumpsen", function()
				plumps(player, s)
			end)
		end
	end)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.Died:Connect(function()
			if schichten[player] and (player.Character == character or player.Character == nil) then
				beenden(player, ABBRUCH)
			end
		end)
	end
end

-- Steckt das Werkzeug noch an der Figur? (Teil weg oder Weld gelöst: neu bauen und anheften)
local function werkzeugDa(m: Model?, teilName: string, weldName: string, character: Model): boolean
	if not m or m.Parent ~= character then
		return false
	end
	local teil = m:FindFirstChild(teilName)
	local weld = teil and teil:FindFirstChild(weldName)
	return weld ~= nil and weld:IsA("Weld") and weld.Part0 ~= nil and weld.Part0.Parent ~= nil
end

-- Jede Sekunde: verlorenes Werkzeug neu anheften, nach einer weggeräumten Ader eine neue reservieren,
-- Wartenden das Ziel auffrischen. Spieler ohne lebende Figur überspringen (nie für Tote reservieren).
local function aufpassen()
	for player, s in schichten do
		if not Jobs.lebt(player) then
			continue
		end
		local character = player.Character :: Model
		if not werkzeugDa(s.hacke, "Stiel", "HackeWeld", character) then
			if s.hacke then
				s.hacke:Destroy()
			end
			s.hacke = baueHackeFuer(player)
			halteHacke(player, s)
		end
		if not werkzeugDa(s.helm, "Kappe", "HelmWeld", character) then
			if s.helm then
				s.helm:Destroy()
			end
			s.helm = baueHelm()
			halteHelm(player, s)
		end
		local a = s.ader
		if a and (a.entfernt or a.besitzer ~= player or a.zustand ~= "Reserviert") then
			s.ader = nil
		end
		-- Bereichswechsel: Wer in die Tiefe Kammer oder die Kristallhöhle geht, bekommt dort eine Ader
		-- (nur, solange er an der alten noch nicht gehauen hat und nicht zur Lore muss)
		local bereich = bereichVon(player)
		local alt = s.ader
		if
			bereich
			and alt
			and alt.gruppe ~= bereich
			and alt.schlaege == 0
			and not s.zurLore
			and not bauchFertig(s)
			and (bereich ~= "Halle" or kristallOffen(player))
		then
			s.ader = nil
			if reserviere(player, s, nil, bereich) then
				freigeben(alt)
				bedieneWarteliste(alt)
			else
				s.ader = alt -- dort ist nichts frei: die alte Ader bleibt
			end
		elseif bereich and s.wartet and not s.ader then
			reserviere(player, s, nil, bereich)
		end
		if s.ader == nil and not s.wartet and darfReservieren(player, s) then
			reserviere(player, s)
		elseif s.wartet then
			zielWarten(player, s)
		end
	end
	-- Sicherheitsnetz: Wartende bekommen jede bereite Ader (falls ein Rückruf verloren ging)
	if #warteliste > 0 then
		for _, a in adern do
			if a.zustand == "Bereit" and not a.entfernt then
				bedieneWarteliste(a)
			end
		end
	end
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function BergbauJob.init(w, r, Glibb)
	welt = w
	Jobs.init(r)
	-- Bei Jobs.luau anmelden: wechselt der Spieler zu einem anderen Job, wird alles weggeräumt
	Jobs.registrieren(ART, {
		name = "Bergwerk",
		bei = "im Bergwerk",
		wechsel = "ins Bergwerk",
		abbrechen = function(player: Player)
			beenden(player, nil) -- ohne eigene Meldung: Jobs.luau meldet "Dein Job im Bergwerk ist beendet."
		end,
	})

	-- Hacke verbessert, während die Schicht läuft: neue Farbe sofort (Schläge und Pause ab der nächsten Ader)
	Werkzeuge.beimVerbessern(function(player: Player, art: string)
		local s = schichten[player]
		if art == "Hacke" and s and s.hacke then
			faerbeHacke(player, s.hacke)
		end
	end)

	beobachte(TAG_ADERPLATZ, neuerAderplatz)
	CollectionService:GetInstanceRemovedSignal(TAG_ADERPLATZ):Connect(function(marker)
		sicher(TAG_ADERPLATZ, function()
			for _, a in table.clone(adern) do
				if a.marker == marker then
					aderWeg(a)
				end
			end
		end)
	end)
	beobachte(TAG_ANNAHME, neueAnnahme)
	beobachte(TAG_LORE, neueLore)
	beobachte(TAG_HACKESTELLE, neueHackeStelle) -- zuletzt: erst dann gibt es den Start-Prompt

	Glibb.beimSpawnen(beiFigur)
	Players.PlayerRemoving:Connect(function(player)
		beenden(player, nil)
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local ok, fehler = pcall(aufpassen)
			if not ok then
				warn("[BergbauJob] " .. tostring(fehler))
			end
		end
	end)
end

-- Nur für Tests (nur in Studio, sonst nil). optionen (alle optional):
--   zufall: (() -> number) | false   ersetzt zufall() für Ader-Wahl, Sorten und Gummi-Wurf
--                                    (false = zurück auf den echten Zufall; weglassen = unverändert)
--   leeren: { [number]: true }       Ader Nr. -> sofort leer (nur Bereit-Adern, startet das Nachwachsen)
--   art: { [number]: string }        Sorte einer bereiten oder reservierten Ader setzen (mit Farbe; bei einer
--                                    reservierten auch SchlaegeNoetig neu)
-- Rückgabe (Kopien, nur lesen):
--   adern      = { { nr, id, gruppe, zustand, besitzer (Player?), schlaege, schlaegeNoetig, art, stufe, basis, stand,
--                  bereitAb } }
--   schichten  = { [Player] = { abgeladen, verdient, bauch = { Sorten }, aderNr, wartet, zurLore, bauchStart } }
--   warteliste = Anzahl Wartende
--   lore       = { fuellung, faehrt, warte = Anzahl wartender Brocken, letzteFahrt }
function BergbauJob._test(optionen: { [string]: any }?): { [string]: any }?
	if not RunService:IsStudio() then
		return nil
	end
	if type(optionen) == "table" then
		if type(optionen.zufall) == "function" then
			zufallsQuelle = optionen.zufall
		elseif optionen.zufall == false then
			zufallsQuelle = nil
		end
		if type(optionen.leeren) == "table" then
			for _, a in table.clone(adern) do
				if optionen.leeren[a.nr] == true and a.zustand == "Bereit" then
					leeren(a)
				end
			end
		end
		if type(optionen.art) == "table" then
			for _, a in adern do
				local art = optionen.art[a.nr]
				if
					type(art) == "string"
					and SORTE_FARBE[art] ~= nil
					and (a.zustand == "Bereit" or a.zustand == "Reserviert")
				then
					a.art = art
					zeigeErze(a, true)
					local besitzer = a.besitzer
					if a.zustand == "Reserviert" and besitzer then
						-- Schläge passen zur neuen Sorte (wie beim Reservieren)
						a.schlaegeNoetig = Werkzeuge.hiebe(besitzer, "Hacke", haerte(art))
						local m = a.modell
						if m then
							m:SetAttribute("SchlaegeNoetig", a.schlaegeNoetig)
						end
					end
					local s = a.besitzer and schichten[a.besitzer]
					if s and s.ader == a then
						zielAder(a.besitzer :: Player, s, a)
					end
				end
			end
		end
	end
	local kopieA = {}
	for _, a in adern do
		table.insert(kopieA, {
			nr = a.nr,
			id = a.id,
			gruppe = a.gruppe,
			zustand = a.zustand,
			besitzer = a.besitzer,
			schlaege = a.schlaege,
			schlaegeNoetig = a.schlaegeNoetig,
			art = a.art,
			stufe = a.stufe,
			basis = a.basis,
			stand = a.stand,
			bereitAb = a.bereitAb,
		})
	end
	local kopieS = {}
	for player, s in schichten do
		local arten = {}
		for _, b in s.bauch do
			table.insert(arten, b.art)
		end
		kopieS[player] = {
			abgeladen = s.abgeladen,
			bauch = arten,
			aderNr = if s.ader then s.ader.nr else nil,
			wartet = s.wartet,
			verdient = s.verdient,
			zurLore = s.zurLore,
			bauchStart = s.bauchStart,
		}
	end
	return {
		adern = kopieA,
		schichten = kopieS,
		warteliste = #warteliste,
		lore = { fuellung = loreFuellung, faehrt = faehrt, warte = #loreWarte, letzteFahrt = letzteFahrt },
	}
end

return BergbauJob
