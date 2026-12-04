-- Job: Zeitungsrunde in Wackelhausen
--
-- 1. Am Zeitungsständer des Kiosks "Zeitungen holen": Der Glibb bekommt eine Tasche mit
--    Config.Zeitung.Zeitungen Zeitungen auf den Rücken, Config.Zeitung.Ziele Häuser warten auf eine Zeitung.
-- 2. Die Zielmarke zeigt auf das nächste Haus der Runde (eine kurze Kette, siehe ZeitungPlan.luau).
-- 3. Werfen (Taste F, Controller R2, Touch-Knopf in ZeitungUi.luau): Der Client schickt nur Blick-Richtungen
--    und seine Position, der Server plant die Bahn (Zeitungswurf.luau), fliegt sie mit Strahlen ab und
--    entscheidet: Volltreffer, zugestellt, daneben oder weg. Bezahlt wird bei der Landung.
-- 4. Daneben gegangene Zeitungen liegen am Boden (nur ihr Werfer sieht sie) und können aufgehoben werden.
-- 5. Wer umplumpst, verliert Zeitungen aus der Tasche. Sie liegen dann neben ihm.
-- 6. Alle Häuser beliefert: Runden-Bonus, der Job ist zu Ende. Keine Zeitungen mehr: Runde vorbei.
--
-- Den Ständer (Tag "ZeitungsStand") baut Wackelhausen.luau, die Briefkästen (Tag "Briefkasten",
-- Attribut HausNr) markiert CourierJob.luau. Das Festland entsteht erst nach dem Start, darum warten wir
-- mit GetInstanceAddedSignal auf die Teile.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local Zeitungswurf = require(ReplicatedStorage.Shared.Zeitungswurf)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)
local ZeitungPlan = require(script.Parent.ZeitungPlan)

local ZeitungJob = {}

local ART = "Zeitung" -- Name dieses Jobs für Jobs.luau (Spieler-Attribut JobArt)
local TAG_STAND = "ZeitungsStand"
local TAG_KASTEN = "Briefkasten" -- setzt CourierJob.luau
local SYMBOL = "📰"
local ORT_VON, ORT_BIS = 101, 199 -- Hausnummern von Wackelhausen (wie ORTE in CourierJob.luau)
local VON_TOLERANZ = 5 -- Studs: so weit darf die Wurzel-Position des Clients von der Figur abweichen
local HAND_TOLERANZ = VON_TOLERANZ + 2 -- Studs: so weit darf der Startpunkt der Zeitung von der Figur sein
local BEWEGUNG_LUFT = 10 -- Studs Spielraum der Bewegungsprüfung (Prompt-Reichweite, Rempler)
local MAX_IM_FLUG = 3 -- so viele Zeitungen eines Spielers dürfen gleichzeitig fliegen
local WURF_SPIELRAUM = 0.1 -- Sekunden: so viel früher als WurfPause darf ein Wurf ankommen (Netz-Schwankung)
local GEHWEG_ABSTAND = 7.5 -- Studs vom Briefkasten zum Ziel-Punkt auf dem Gehweg (9,7 von der Straßenmitte)
local BEWOHNER_NAH = 1.5 -- Studs: so nah fliegt eine Zeitung an einem Bewohner vorbei, um ihn zu treffen
local DACH_HOEHE = Zeitungswurf.DACH_HOEHE -- Studs über dem Gelände: dort rollt die Zeitung zurück (Dach)
local FALL_TIEFE = Zeitungswurf.FALL_TIEFE -- Studs: so weit sucht der Strahl senkrecht nach unten den Boden
local PLUMPS_TIEFE = 12 -- Studs: so weit sucht der Strahl beim Umplumpsen nach dem Boden
local AUFHEBEN_ABSTAND = 10 -- Studs: so nah muss man beim Aufheben an der Zeitung stehen
-- Lage der Tasche am UpperTorso (Rücken). Der einzige Wert, den man in Studio nachstellen muss: Die
-- Tasche soll knapp hinter der Gelee-Hülle sitzen (meist reicht der z-Wert).
local TASCHE_VERSATZ = CFrame.new(0.35, -0.55, 1.75) * CFrame.Angles(0, 0, math.rad(-8))
local ROLLEN = 8 -- so viele Rollen stecken sichtbar in der Tasche

local FARBE = {
	Tasche = Color3.fromRGB(255, 196, 92),
	Klappe = Color3.fromRGB(232, 150, 70),
	Papier = Color3.fromRGB(244, 240, 228),
	Liegend = Color3.fromRGB(240, 236, 224),
	Gummiband = Color3.fromRGB(255, 120, 150),
}
local ROLLE_GROESSE = Vector3.new(1.1, 0.42, 0.42) -- liegende, steckende (und fliegende) Zeitung

-- Ein Haus der Runde
type Ziel = {
	nr: number,
	kasten: BasePart,
	gehweg: Vector3, -- Punkt auf dem Gehweg davor (JobZielPos)
	strasse: Vector3, -- Einheitsrichtung vom Kasten zur Straße (für die steckende Zeitung)
	erledigt: boolean,
}

type Runde = {
	ziele: { Ziel }, -- in Kettenreihenfolge aus ZeitungPlan.waehleZiele
	tasche: number, -- Zeitungen in der Tasche
	imFlug: number, -- Würfe, deren Landung noch aussteht
	liegend: { [BasePart]: number }, -- liegende Zeitung -> os.clock() beim Hinlegen
	geliefert: number,
	volltreffer: number,
	verdient: number, -- Perlen dieser Runde (für Tests)
	letzterWurf: number, -- os.clock() des letzten Wurfs (auch eines abgelehnten "zu schnell")
	letzterOrt: Vector3, -- wo die Figur zuletzt sicher war (Stand, Wurf, Aufheben)
	letzteZeit: number, -- os.clock() dazu
	nahTippGezeigt: boolean, -- Meldung "aus mehr Abstand ..." schon gezeigt
	tasche_teil: BasePart?, -- die Tasche am Rücken
	rollen: { BasePart }, -- Rollen in der Tasche (sichtbar = noch da)
	naechstes: number?, -- HausNr, auf die JobZiel gerade zeigt
	zielSchluessel: string?, -- zuletzt gesetztes Ziel ("haus:108" oder "liegt:<nr>")
}

-- Was ein Wurf ergibt. Entschieden wird beim Wurf, ausgeführt bei der Landung.
type Ergebnis = {
	art: string, -- "Volltreffer" | "Zugestellt" | "Daneben" | "Weg"
	t: number, -- Sekunden bis zur Landung
	ort: Vector3, -- Aufprall
	endOrt: Vector3?, -- Steckort im Kasten bzw. Ruheort am Boden (nil: zurückgerollt oder weg)
	ziel: Ziel?, -- beliefertes Haus
	info: string?, -- "schonDa" | "keinAbo" | "bewohner" | "zurueck"
	nr: number?, -- Hausnummer zu schonDa/keinAbo
	nah: boolean, -- Kasten getroffen, aber aus zu kurzer Entfernung für einen Volltreffer
	model: Model?, -- getroffener Bewohner
	v: Vector3, -- Startgeschwindigkeit (für den Stoß auf den Bewohner)
}

type KastenInfo = { kasten: BasePart, gehweg: Vector3, strasse: Vector3 }

local runden: { [Player]: Runde } = {}
local letzteAuswahl: { [Player]: string } = {} -- Schlüssel der letzten Häuser-Auswahl je Spieler
local stand: BasePart? = nil
local kaesten: { [number]: KastenInfo } = {} -- HausNr -> Briefkasten in Wackelhausen
local bekannt: { [Instance]: boolean } = {}
local ordner: Folder? = nil -- welt.Ordner.Zeitungen: liegende und steckende Zeitungen
local remotes: any = nil
local bewohner: any = nil -- das Bewohner-Modul (oder nil)
local welt: any = nil
local zufall = Random.new()
local rollenNr = 0 -- fortlaufende Nummer der liegenden Zeitungen (für den Ziel-Schlüssel)
local ohneStrasse: { [number]: boolean } = {} -- Hausnummern, die schon einmal gewarnt wurden

-- Abschnitt: Kleine Helfer -----------------------------------------------------------------------

-- Config.Zeitung geschützt und begrenzt (bei jedem Gebrauch neu gelesen)
local function cfg(): Zeitungswurf.Einstellungen
	return Zeitungswurf.einstellungen((Config :: any).Zeitung)
end

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function gueltig(inst: Instance?): boolean
	return inst ~= nil and inst.Parent ~= nil and inst:IsDescendantOf(Workspace)
end

local function wurzelVon(player: Player): BasePart?
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	return if wurzel and wurzel:IsA("BasePart") then wurzel else nil
end

-- Teil ohne Kollision und ohne Strahlen-Treffer (alles, was die Zeitungsrunde selbst baut)
local function nurDeko(p: BasePart)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
end

local function teil(name: string, groesse: Vector3, farbe: Color3, material: Enum.Material, zylinder: boolean): Part
	local p = Instance.new("Part")
	p.Name = name
	if zylinder then
		p.Shape = Enum.PartType.Cylinder
	end
	p.Size = groesse
	p.Color = farbe
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	nurDeko(p)
	return p
end

local function nichtUnter(wert: number, min: number): number
	return if wert < min then min else wert
end

-- Ordner für liegende und steckende Zeitungen (welt.Ordner.Zeitungen)
local function zeitungsOrdner(): Instance
	if ordner and ordner.Parent then
		return ordner
	end
	local basis: Instance = if welt and typeof(welt.Ordner) == "Instance" then welt.Ordner else Workspace
	local f = basis:FindFirstChild("Zeitungen")
	if not (f and f:IsA("Folder")) then
		f = Instance.new("Folder")
		f.Name = "Zeitungen"
		f.Parent = basis
	end
	ordner = f :: Folder
	return f :: Folder
end

-- Ordner der Bewohner (Bewohner.luau legt welt.Ordner.Bewohner an), oder nil
local function bewohnerOrdner(): Instance?
	local basis: Instance? = if welt and typeof(welt.Ordner) == "Instance" then welt.Ordner else nil
	return if basis then basis:FindFirstChild("Bewohner") else nil
end

-- Abschnitt: Ziele und Anzeige -------------------------------------------------------------------

-- Offene Briefkästen für Zeitungswurf.zielen (nur gültige, in Kettenreihenfolge)
local function offeneZiele(runde: Runde): { Zeitungswurf.Ziel }
	local liste = {}
	for _, z in runde.ziele do
		if not z.erledigt and gueltig(z.kasten) then
			table.insert(liste, { nr = z.nr, pos = z.kasten.Position, groesse = z.kasten.Size })
		end
	end
	return liste
end

local function zielVon(runde: Runde, nr: number?): Ziel?
	for _, z in runde.ziele do
		if z.nr == nr then
			return z
		end
	end
	return nil
end

-- Häuser für eine neue Runde: eine der kürzesten Ketten ab dem Ständer (ZeitungPlan.luau).
-- Merkt sich die Auswahl noch nicht: Das macht starten erst, wenn die Runde wirklich beginnt
-- (sonst würde schon das Drücken, das nur die Job-Wechsel-Warnung zeigt, die letzte Auswahl überschreiben).
local function zieleFuer(player: Player, standPos: Vector3): ({ Ziel }, string?)
	local liste = {}
	for nr, info in kaesten do
		if gueltig(info.kasten) then
			table.insert(liste, { nr = nr, pos = info.kasten.Position })
		end
	end
	local nrn, schluessel = ZeitungPlan.waehleZiele(liste, standPos, cfg().Ziele, letzteAuswahl[player], zufall)
	local ziele = {}
	for _, nr in nrn do
		local info = kaesten[nr]
		table.insert(ziele, {
			nr = nr,
			kasten = info.kasten,
			gehweg = info.gehweg,
			strasse = info.strasse,
			erledigt = false,
		})
	end
	return ziele, schluessel
end

-- Hinweis oben in der Mitte
local function hinweis(player: Player, runde: Runde)
	local text = if runde.tasche == 0 and next(runde.liegend) ~= nil
		then "Tasche leer! Heb deine Zeitungen auf (%d/%d)"
		else "Wirf Zeitungen in die Briefkästen (%d/%d)"
	Jobs.hinweis(player, string.format(text, runde.geliefert, #runde.ziele))
end

-- Zielmarke, Randpfeil und Stecknadel: zum nächsten Haus der Kette oder zur nächsten liegenden Zeitung.
-- Das Ziel wird mitten in der Runde nie gelöscht (sonst beendet Navi.luau die Führung), erst in beenden.
local function zielAktualisieren(player: Player, runde: Runde)
	local wurzel = wurzelVon(player)
	local ich = if wurzel then wurzel.Position else runde.letzterOrt
	local offene = {}
	local nummern = {}
	for _, z in runde.ziele do
		if not z.erledigt then
			table.insert(offene, { nr = z.nr, gehweg = z.gehweg })
			table.insert(nummern, tostring(z.nr))
		end
	end
	local liste = table.concat(nummern, ",")
	if player:GetAttribute("ZeitungZiele") ~= liste then
		player:SetAttribute("ZeitungZiele", liste)
	end

	if runde.tasche > 0 and #offene > 0 then
		local nr = ZeitungPlan.naechstesZiel(offene, runde.naechstes, ich)
		local z = zielVon(runde, nr)
		runde.naechstes = nr
		if z and runde.zielSchluessel ~= "haus:" .. z.nr then
			runde.zielSchluessel = "haus:" .. z.nr
			Jobs.zielSetzen(player, { nr = z.nr, pos = z.gehweg, name = "Haus " .. z.nr, symbol = SYMBOL })
		end
		return
	end
	-- Tasche leer: zur nächsten liegenden Zeitung (Luftlinie)
	local beste, besterAbstand = nil, math.huge
	for z in runde.liegend do
		local d = (z.Position - ich).Magnitude
		if d < besterAbstand then
			beste, besterAbstand = z, d
		end
	end
	if beste then
		local schluessel = "liegt:" .. tostring(beste:GetAttribute("ZeitungNr"))
		if runde.zielSchluessel ~= schluessel then
			runde.zielSchluessel = schluessel
			Jobs.zielSetzen(player, { pos = beste.Position, name = "Deine Zeitung", symbol = SYMBOL })
		end
	end
	-- Sonst fliegen nur noch Zeitungen: das alte Ziel bleibt stehen, bis die letzte gelandet ist
end

-- Abschnitt: Tasche ------------------------------------------------------------------------------

-- Rollen in der Tasche zeigen (so viele wie noch drin sind) und das Attribut für ZeitungUi setzen
local function tascheZeigen(player: Player, runde: Runde)
	for i, rolle in runde.rollen do
		rolle.Transparency = if i <= runde.tasche then 0 else 1
	end
	player:SetAttribute("Zeitungen", runde.tasche)
end

-- Tasche auf den Rücken: Stoff-Tasche mit Klappe und 8 stehenden Zeitungsrollen (alle an die Tasche
-- geschweißt, die Tasche mit einem Weld am UpperTorso). false = keine Figur.
local function tascheAnziehen(player: Player, runde: Runde): boolean
	local character = player.Character
	local torso = character and character:FindFirstChild("UpperTorso")
	if not character or not torso or not torso:IsA("BasePart") then
		return false
	end
	local tasche = teil("Zeitungstasche", Vector3.new(1.5, 1.2, 0.6), FARBE.Tasche, Enum.Material.Fabric, false)
	tasche.CFrame = torso.CFrame * TASCHE_VERSATZ
	local klappe = teil("Klappe", Vector3.new(1.56, 0.45, 0.66), FARBE.Klappe, Enum.Material.Fabric, false)
	klappe.CFrame = tasche.CFrame * CFrame.new(0, 0.4, 0)
	local kleinteile = { klappe }
	runde.rollen = {}
	for i = 1, ROLLEN do
		-- zwei Reihen zu vier, ragen 0,45 Studs oben heraus (Achse senkrecht)
		local x = -0.54 + ((i - 1) % 4) * 0.36
		local z = if i <= 4 then -0.14 else 0.14
		local rolle = teil("Rolle" .. i, Vector3.new(1.0, 0.3, 0.3), FARBE.Papier, Enum.Material.SmoothPlastic, true)
		rolle.CFrame = tasche.CFrame * CFrame.new(x, 0.55, z) * CFrame.Angles(0, 0, math.rad(90))
		table.insert(kleinteile, rolle)
		table.insert(runde.rollen, rolle)
	end
	for _, kind in kleinteile do
		local w = Instance.new("WeldConstraint")
		w.Part0 = tasche
		w.Part1 = kind
		w.Parent = kind
		kind.Parent = tasche
	end
	local weld = Instance.new("Weld")
	weld.Part0 = torso
	weld.Part1 = tasche
	weld.C0 = TASCHE_VERSATZ
	weld.Parent = tasche
	tasche.Parent = character
	runde.tasche_teil = tasche
	tascheZeigen(player, runde)
	return true
end

-- Abschnitt: Strahlen ----------------------------------------------------------------------------

-- Was eine Zeitung nie trifft: eigene Zeitungen, alle Spielerfiguren (so wird nie ein Spieler
-- getroffen) und die Bewohner (sie blockieren nie eine Zustellung, siehe auswerten)
local function ausschluss(): { Instance }
	local liste: { Instance } = { zeitungsOrdner() }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(liste, p.Character)
		end
	end
	local b = bewohnerOrdner()
	if b then
		table.insert(liste, b)
	end
	return liste
end

-- Strahl-Einstellungen wie ein Glibb: durch Deko ohne Kollision fliegt die Zeitung durch,
-- Wasser fängt sie (dann ist sie weg)
local function strahlParams(extra: { Instance }?): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	params.IgnoreWater = false
	local liste = ausschluss()
	for _, inst in extra or {} do
		table.insert(liste, inst)
	end
	params.FilterDescendantsInstances = liste
	return params
end

-- Abschnitt: Zeitungen in der Welt ---------------------------------------------------------------

-- Eine einzelne Zeitungsrolle (1 Teil, verankert, ohne Kollision)
local function neueRolle(farbe: Color3): Part
	local rolle = teil("Zeitung", ROLLE_GROESSE, farbe, Enum.Material.SmoothPlastic, true)
	rolle.Anchored = true
	return rolle
end

-- Zugestellte Zeitung steckt im Briefkasten (alle sehen sie), mit rosa Gummiband, bis SteckZeit vorbei ist
local function steckendeZeitung(steckOrt: Vector3, strasse: Vector3)
	local cf = CFrame.lookAt(steckOrt, steckOrt + strasse) * CFrame.Angles(0, math.rad(90), 0)
	local rolle = neueRolle(FARBE.Papier)
	rolle.CFrame = cf
	local band = teil("Gummiband", Vector3.new(0.14, 0.46, 0.46), FARBE.Gummiband, Enum.Material.SmoothPlastic, true)
	band.Anchored = true
	band.CFrame = rolle.CFrame * CFrame.new(0, 0, 0)
	local o = zeitungsOrdner()
	rolle.Parent = o
	band.Parent = o
	local zeit = cfg().SteckZeit
	Debris:AddItem(rolle, zeit)
	Debris:AddItem(band, zeit)
end

local aufheben -- wird weiter unten festgelegt

-- Daneben gegangene Zeitung liegt am Boden: 1 Teil, nur der Werfer sieht sie und kann sie aufheben
local function liegendeZeitung(player: Player, runde: Runde, liegeOrt: Vector3)
	rollenNr += 1
	local rolle = neueRolle(FARBE.Liegend)
	rolle.CFrame = CFrame.new(liegeOrt + Vector3.new(0, 0.22, 0))
		* CFrame.Angles(0, zufall:NextNumber(0, 2 * math.pi), 0)
	rolle:SetAttribute("Besitzer", player.UserId)
	rolle:SetAttribute("NurFuerBesitzer", true) -- andere Spieler sehen die Zeitung nicht (Hud.luau)
	rolle:SetAttribute("ZeitungNr", rollenNr)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ZeitungAufhebenPrompt"
	prompt.ActionText = "Zeitung aufheben"
	prompt.ObjectText = "Zeitungsrunde"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	Jobs.besitzerPrompt(prompt, player) -- nur der Besitzer sieht den Prompt
	prompt.Parent = rolle
	prompt.Triggered:Connect(function(wer)
		if wer == player then
			aufheben(player, runde, rolle)
		end
	end)
	rolle.Parent = zeitungsOrdner()
	runde.liegend[rolle] = os.clock()
end

-- Abschnitt: Ende --------------------------------------------------------------------------------

local function beenden(player: Player)
	local runde = runden[player]
	runden[player] = nil
	if runde then
		for z in runde.liegend do
			z:Destroy()
		end
		table.clear(runde.liegend)
		if runde.tasche_teil then
			runde.tasche_teil:Destroy()
			runde.tasche_teil = nil
		end
		table.clear(runde.rollen)
		player:SetAttribute("Zeitungen", nil)
		player:SetAttribute("ZeitungZiele", nil)
		Jobs.anzeigeLoeschen(player)
	end
	Jobs.beenden(player, ART)
end

-- Keine Zeitung mehr in der Tasche, am Boden oder in der Luft: Runde vorbei (bezahlt ist schon alles)
local function rundeVorbei(player: Player, runde: Runde)
	if runden[player] ~= runde or runde.tasche > 0 or runde.imFlug > 0 or next(runde.liegend) ~= nil then
		return
	end
	Jobs.meldung(
		player,
		string.format(
			"Keine Zeitungen mehr! %d von %d Häusern haben ihre Zeitung. Neue Runde am Kiosk.",
			runde.geliefert,
			#runde.ziele
		)
	)
	Jobs.klang(player, "Nein")
	beenden(player)
end

-- Bewegungsprüfung: Ist die Figur seit dem letzten sicheren Ort nicht schneller gewesen, als ein
-- ehrlicher Glibb laufen kann? (Schutz gegen Teleport-Tricks)
local function bewegungOk(player: Player, runde: Runde, ort: Vector3, jetzt: number): boolean
	local weg = flach(ort - runde.letzterOrt).Magnitude
	return weg <= (jetzt - runde.letzteZeit) * Jobs.tempoFuer(player) + BEWEGUNG_LUFT
end

aufheben = function(player: Player, runde: Runde, rolle: BasePart)
	if runden[player] ~= runde or runde.liegend[rolle] == nil then
		return
	end
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, rolle.Position, AUFHEBEN_ABSTAND) then
		return
	end
	local jetzt = os.clock()
	if not bewegungOk(player, runde, rolle.Position, jetzt) then
		Jobs.meldung(player, "Hoppla, zu schnell! Kurz verschnaufen und nochmal.")
		Jobs.klang(player, "Nein")
		return
	end
	runde.liegend[rolle] = nil
	local ort = rolle.Position
	rolle:Destroy()
	runde.tasche = math.min(runde.tasche + 1, cfg().Zeitungen)
	runde.letzterOrt = ort
	runde.letzteZeit = jetzt
	tascheZeigen(player, runde)
	Jobs.klang(player, "ZeitungAuf")
	Jobs.meldung(player, "Zeitung wieder in der Tasche.")
	hinweis(player, runde)
	zielAktualisieren(player, runde)
end

-- Abschnitt: Auswerten ---------------------------------------------------------------------------

local function istKasten(inst: any): boolean
	return typeof(inst) == "Instance" and CollectionService:HasTag(inst, TAG_KASTEN)
end

-- Wo bleibt eine daneben gegangene Zeitung liegen? Liefert (liegeOrt, art, zurueck):
--   flache Fläche getroffen (Boden, Gehweg): dort.
--   Wand, Mast, Briefkasten oder Bewohner: senkrecht darunter auf den Boden.
--   kein Boden oder Wasser: nil, "Weg". Liegt sie auf einem Dach (zu hoch über dem Gelände):
--   nil, "Daneben", true (sie rollt in die Tasche zurück).
local function ruheOrt(treffer: any, ort: Vector3, info: string?, model: Model?): (Vector3?, string, boolean)
	local normal = if treffer and typeof(treffer.Normal) == "Vector3" then treffer.Normal else Vector3.new(0, 1, 0)
	local flachGenug = treffer ~= nil and normal.Y >= 0.7
	local kasten = treffer ~= nil and istKasten(treffer.Instance)
	local boden = ort
	if not (flachGenug and not kasten and info ~= "bewohner") then
		local start = if treffer then ort + normal * 0.5 else ort
		local extra = {}
		if kasten then
			table.insert(extra, treffer.Instance)
		end
		if model then
			table.insert(extra, model)
		end
		local unten = Workspace:Raycast(start, Vector3.new(0, -FALL_TIEFE, 0), strahlParams(extra))
		if not unten or unten.Material == Enum.Material.Water then
			return nil, "Weg", false
		end
		boden = unten.Position
	end
	local okHoehe, gelaende = pcall(Weltkarte.hoehe, boden.X, boden.Z)
	if not okHoehe or type(gelaende) ~= "number" then
		gelaende = boden.Y
	end
	if boden.Y > gelaende + DACH_HOEHE then
		return nil, "Daneben", true -- Dach, Garage, Laternenkopf
	end
	return boden, "Daneben", false
end

-- Fliegt die Bahn (bis zur Zeit t) an einem Bewohner vorbei? Liefert Model, Zeit und Ort oder nil.
-- Nur Bewohner (Attribut Bewohner), nie Spielerfiguren.
local function bewohnerAufBahn(hand: Vector3, v: Vector3, t: number, reichweite: number): (Model?, number, Vector3)
	local b = bewohnerOrdner()
	if not b then
		return nil, 0, hand
	end
	local nahe = {}
	for _, model in b:GetChildren() do
		if model:IsA("Model") and model:GetAttribute("Bewohner") == true then
			local wurzel = model:FindFirstChild("HumanoidRootPart")
			if
				wurzel
				and wurzel:IsA("BasePart")
				and Players:GetPlayerFromCharacter(model) == nil
				and (wurzel.Position - hand).Magnitude <= reichweite
			then
				table.insert(nahe, { model = model, wurzel = wurzel })
			end
		end
	end
	if #nahe == 0 then
		return nil, 0, hand
	end
	local k = 1
	while k * Zeitungswurf.SCHRITT <= t + 1e-9 do
		local tk = k * Zeitungswurf.SCHRITT
		local p = Zeitungswurf.punkt(hand, v, tk)
		for _, n in nahe do
			if (p - n.wurzel.Position).Magnitude < BEWOHNER_NAH then
				return n.model, tk, p
			end
		end
		k += 1
	end
	return nil, 0, hand
end

-- Entscheidet, was der Wurf ergibt (nichts wird bezahlt, nichts gebaut). treffer, t und ort kommen aus
-- Zeitungswurf.bahn, hand ist der Startpunkt, plan das Ergebnis von Zeitungswurf.zielen.
local function auswerten(runde: Runde, treffer: any, t: number, ort: Vector3, hand: Vector3, plan: any): Ergebnis
	local c = cfg()
	local e: Ergebnis = { art = "Daneben", t = t, ort = ort, nah = false, v = plan.v }
	if not treffer or treffer.Material == Enum.Material.Water then
		e.art = "Weg" -- ins Leere (über die Klippe) oder ins Wasser
	else
		for _, z in runde.ziele do
			if not z.erledigt and treffer.Instance == z.kasten then
				local weite = flach(z.kasten.Position - hand).Magnitude
				e.art = if weite >= c.VolltrefferMinWeite then "Volltreffer" else "Zugestellt"
				e.nah = weite < c.VolltrefferMinWeite
				e.ziel = z
				break
			end
		end
		if not e.ziel then
			-- Gelandet: nah genug an einem offenen Kasten? Sonst an einem schon belieferten oder fremden?
			local function nahAm(kasten: BasePart): (boolean, number)
				local d = flach(ort - kasten.Position).Magnitude
				return d <= c.LieferRadius and math.abs(ort.Y - kasten.Position.Y) <= Zeitungswurf.LIEFER_HOEHE, d
			end
			local bester = math.huge
			local schonDa: number? = nil
			for _, z in runde.ziele do
				if gueltig(z.kasten) then
					local nah, d = nahAm(z.kasten)
					if nah and not z.erledigt and d < bester then
						bester, e.ziel = d, z
					elseif nah and z.erledigt then
						schonDa = z.nr
					end
				end
			end
			if e.ziel then
				e.art = "Zugestellt"
			elseif schonDa then
				e.info, e.nr = "schonDa", schonDa
			else
				for nr, info in kaesten do
					if gueltig(info.kasten) and (nahAm(info.kasten)) then
						e.info, e.nr = "keinAbo", nr
						break
					end
				end
			end
		end
	end

	-- Bewohner: nur ein Wurf, der ohnehin danebengeht, "trifft" einen (er kostet nie eine Zustellung)
	if (e.art == "Daneben" and e.info == nil) or e.art == "Weg" then
		local model, tb, pb = bewohnerAufBahn(hand, plan.v, t, c.MaxWeite + 5)
		if model then
			e.art, e.info, e.model, e.t, e.ort = "Daneben", "bewohner", model, tb, pb
			treffer = nil -- der Fall-Strahl startet am Bewohner
		end
	end

	if e.art == "Daneben" then
		local liegeOrt, art, zurueck = ruheOrt(treffer, e.ort, e.info, e.model)
		e.art = art
		e.endOrt = liegeOrt
		if zurueck then
			e.info = "zurueck"
		end
	elseif e.ziel then
		local z = e.ziel
		e.endOrt = z.kasten.Position + z.strasse * (z.kasten.Size.Z / 2 + 0.1) + Vector3.new(0, 0.25, 0)
	end
	return e
end

-- Abschnitt: Landen ------------------------------------------------------------------------------

-- Runde geschafft: Runden-Bonus auszahlen, Job zu Ende
local function geschafft(player: Player, runde: Runde)
	local bonus = cfg().RundenBonus
	if bonus > 0 then
		PlayerData.addPerlen(player, bonus)
		runde.verdient += bonus
		Jobs.klang(player, "Bonus", bonus)
	end
	local treffer = if runde.volltreffer > 0 then string.format(" (%d Volltreffer)", runde.volltreffer) else ""
	Jobs.meldung(player, string.format("Zeitungsrunde geschafft! +%d Perlen Runden-Bonus%s", bonus, treffer))
	beenden(player)
end

-- Zeitung ist angekommen (e.t Sekunden nach dem Wurf): jetzt wird bezahlt bzw. hingelegt
local function landen(player: Player, runde: Runde, e: Ergebnis)
	runde.imFlug = nichtUnter(runde.imFlug - 1, 0)
	if runden[player] ~= runde then
		return -- Runde inzwischen beendet: nichts liegt herum, nichts wird bezahlt
	end
	local c = cfg()
	local z = e.ziel
	if (e.art == "Volltreffer" or e.art == "Zugestellt") and z then
		if z.erledigt then
			-- Zwei Zeitungen gleichzeitig zum selben Haus: die zweite prallt ab und rollt zurück
			runde.tasche = math.min(runde.tasche + 1, c.Zeitungen)
			tascheZeigen(player, runde)
			Jobs.klang(player, "ZeitungLand")
			Jobs.meldung(player, string.format("Haus %d hat seine Zeitung schon.", z.nr))
		else
			z.erledigt = true
			runde.geliefert += 1
			local voll = e.art == "Volltreffer"
			local lohn = c.LohnProZeitung + (if voll then c.VolltrefferBonus else 0)
			PlayerData.addPerlen(player, lohn)
			runde.verdient += lohn
			if e.endOrt then
				steckendeZeitung(e.endOrt, z.strasse)
			end
			if voll then
				runde.volltreffer += 1
				Jobs.klang(player, "ZeitungVoll", lohn)
				Jobs.meldung(player, string.format("Volltreffer! +%d Perlen (Haus %d)", lohn, z.nr))
			else
				Jobs.klang(player, "ZeitungRein", runde.geliefert)
				if e.nah and not runde.nahTippGezeigt then
					runde.nahTippGezeigt = true
					Jobs.meldung(
						player,
						string.format("Zugestellt! +%d Perlen. Aus mehr Abstand gibt es einen Volltreffer!", lohn)
					)
				else
					Jobs.meldung(player, string.format("Zugestellt! +%d Perlen (Haus %d)", lohn, z.nr))
				end
			end
			if runde.geliefert >= #runde.ziele then
				geschafft(player, runde)
				return
			end
		end
	elseif e.art == "Daneben" and e.info == "zurueck" then
		runde.tasche = math.min(runde.tasche + 1, c.Zeitungen)
		tascheZeigen(player, runde)
		Jobs.klang(player, "ZeitungLand")
		Jobs.meldung(player, "Die Zeitung ist zurückgerollt.")
	elseif e.art == "Daneben" and e.endOrt then
		liegendeZeitung(player, runde, e.endOrt)
		Jobs.klang(player, "ZeitungLand")
		if e.info == "schonDa" then
			Jobs.meldung(player, string.format("Haus %d hat seine Zeitung schon.", e.nr or 0))
		elseif e.info == "keinAbo" then
			Jobs.meldung(player, string.format("Haus %d hat keine Zeitung bestellt.", e.nr or 0))
		elseif e.info == "bewohner" and e.model then
			local name = e.model:GetAttribute("BewohnerName")
			local wen = if type(name) == "string" and name ~= "" then name else "einen Nachbarn"
			Jobs.meldung(player, string.format("Huch! Die Zeitung hat %s getroffen.", wen))
		else
			Jobs.meldung(player, "Daneben! Heb die Zeitung wieder auf.")
		end
	else
		Jobs.klang(player, "ZeitungLand")
		Jobs.meldung(player, "Platsch! Die Zeitung ist weg.")
	end
	-- Ein Bewohner auf der Bahn plumpst um (Stufe 2): nur Bewohner, nie Spieler
	if e.model and bewohner and type(bewohner.anstossen) == "function" then
		local richtung = flach(e.v)
		local stoss = (if richtung.Magnitude > 0.01 then richtung.Unit * 12 else Vector3.zero) + Vector3.new(0, 10, 0)
		local ok, fehler = pcall(bewohner.anstossen, e.model, stoss)
		if not ok then
			warn("[ZeitungJob] Bewohner anstoßen: " .. tostring(fehler))
		end
	end
	hinweis(player, runde)
	zielAktualisieren(player, runde)
	rundeVorbei(player, runde)
end

-- Abschnitt: Werfen (Remote ZeitungWurf) ---------------------------------------------------------

-- blick = Kamera-Blick, von = HumanoidRootPart-Position, blickFigur = Blick der Figur (alles vom Client,
-- also nichts davon glauben, bevor es geprüft ist)
local function werfen(player: Player, blick: any, von: any, blickFigur: any)
	-- 1. Prüfen und vereinheitlichen: ab hier nur noch flache Einheitsvektoren
	local wurzel = wurzelVon(player)
	if not wurzel then
		return
	end
	local richtungFigur = Zeitungswurf.richtung(blickFigur) or Zeitungswurf.richtung(wurzel.CFrame.LookVector)
	-- Kamera ganz nach unten gekippt: dann wirft der Glibb in seine eigene Blickrichtung
	local richtung = Zeitungswurf.wurfRichtung(blick, richtungFigur)
	if not richtung then
		return -- ungültiger Blick: still ignorieren
	end
	if von ~= nil and not Zeitungswurf.gueltig(von) then
		return
	end
	-- 2. bis 4. Runde, Tasche, Figur, Wurf-Pause
	local runde = runden[player]
	if not runde or Jobs.aktiv(player) ~= ART or runde.tasche <= 0 or runde.imFlug >= MAX_IM_FLUG then
		return
	end
	local character = player.Character
	if not Jobs.lebt(player) or (character and character:GetAttribute("Ragdoll") == true) then
		return
	end
	local c = cfg()
	local jetzt = os.clock()
	-- 0,1 s Spielraum: Netz-Schwankungen schieben zwei Würfe beim Ankommen etwas zusammen
	if jetzt - runde.letzterWurf < c.WurfPause - WURF_SPIELRAUM then
		return
	end
	-- 5. Startpunkt: die Position des Clients, wenn sie nah an der echten Figur ist (dann trifft der Ring
	--    auch im Laufen), sonst die Server-Position
	local hrp = wurzel.Position
	local basis = if von and (von - hrp).Magnitude <= VON_TOLERANZ then von :: Vector3 else hrp
	-- 6. Bewegung seit dem letzten sicheren Ort
	if not bewegungOk(player, runde, basis, jetzt) then
		runde.letzterWurf = jetzt -- zählt als Versuch: höchstens eine Meldung pro Wurf-Pause
		Jobs.meldung(player, "Hoppla, zu schnell! Kurz verschnaufen und nochmal.")
		Jobs.klang(player, "Nein")
		return
	end
	-- 7. Planen, Bahn abfliegen, entscheiden
	local hand = Zeitungswurf.hand(basis, richtung)
	if (hand - hrp).Magnitude > HAND_TOLERANZ then
		return
	end
	local plan = Zeitungswurf.zielen(hand, richtung, offeneZiele(runde), c, richtungFigur)
	if not plan then
		return
	end
	local params = strahlParams(nil)
	local treffer, t, ort = Zeitungswurf.bahn(hand, plan.v, plan.dauer, function(a: Vector3, r: Vector3)
		return Workspace:Raycast(a, r, params)
	end)
	local e = auswerten(runde, treffer, t, ort, hand, plan)
	-- 8. Zeitung aus der Tasche
	runde.tasche -= 1
	runde.imFlug += 1
	runde.letzterWurf = jetzt
	runde.letzterOrt = basis
	runde.letzteZeit = jetzt
	tascheZeigen(player, runde)
	Jobs.klang(player, "ZeitungWurf")
	-- 9. Alle Clients zeigen die fliegende Zeitung (nur lokale Teile)
	if remotes and remotes.ZeitungFlug then
		remotes.ZeitungFlug:FireAllClients(player.UserId, hand, plan.v, e.t, e.art, e.endOrt)
	end
	-- 10. Landung
	task.delay(e.t, function()
		local ok, fehler = pcall(landen, player, runde, e)
		if not ok then
			warn("[ZeitungJob] Landung: " .. tostring(fehler))
		end
	end)
end

-- Abschnitt: Umplumpsen --------------------------------------------------------------------------

-- Beim Umplumpsen fallen bis zu Config.Zeitung.Verlust Zeitungen aus der Tasche und liegen neben der Figur
local function verlieren(player: Player, runde: Runde)
	if runde.tasche <= 0 then
		return
	end
	-- Gummi-Körper: Manchmal hält der Glibb die Zeitungen fest
	local chance = Faehigkeiten.halteChance(player)
	if chance > 0 and math.random() < chance then
		Jobs.meldung(player, "Gummi-Griff hält die Zeitungen fest!")
		return
	end
	local n = math.min(cfg().Verlust, runde.tasche)
	if n <= 0 then
		return
	end
	runde.tasche -= n
	local wurzel = wurzelVon(player)
	if wurzel then
		local params = strahlParams(nil)
		for _ = 1, n do
			local ort = wurzel.Position + Vector3.new(zufall:NextNumber(-3, 3), 0, zufall:NextNumber(-3, 3))
			local unten = Workspace:Raycast(ort, Vector3.new(0, -PLUMPS_TIEFE, 0), params)
			-- kein Boden oder Wasser: diese Zeitung ist weg
			if unten and unten.Material ~= Enum.Material.Water then
				liegendeZeitung(player, runde, unten.Position)
			end
		end
		runde.letzterOrt = wurzel.Position
		runde.letzteZeit = os.clock()
	end
	Jobs.klang(player, "Plopp")
	Jobs.meldung(
		player,
		if n == 1
			then "Plopp! Eine Zeitung ist aus der Tasche gefallen."
			else string.format("Plopp! %d Zeitungen sind aus der Tasche gefallen.", n)
	)
	tascheZeigen(player, runde)
	hinweis(player, runde)
	zielAktualisieren(player, runde)
	rundeVorbei(player, runde)
end

-- Abschnitt: Runde starten -----------------------------------------------------------------------

-- Prompt "Zeitungen holen" am Ständer
local function starten(player: Player, stelle: BasePart)
	local c = cfg()
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, c.MaxAbstand) then
		return
	end
	if runden[player] then
		Jobs.meldung(player, "Du trägst schon Zeitungen aus!")
		Jobs.klang(player, "Nein")
		return
	end
	local ziele, schluessel = zieleFuer(player, stelle.Position)
	if #ziele == 0 then
		Jobs.meldung(player, "Die Zeitungen sind noch nicht gedruckt. Schau gleich nochmal vorbei!")
		Jobs.klang(player, "Nein")
		return
	end
	-- Ein Job pro Spieler: läuft ein anderer, gibt es zuerst nur eine Warnung (siehe Jobs.luau)
	if not Jobs.beginnen(player, ART) then
		return
	end
	local jetzt = os.clock()
	local runde: Runde = {
		ziele = ziele,
		tasche = c.Zeitungen,
		imFlug = 0,
		liegend = {},
		geliefert = 0,
		volltreffer = 0,
		verdient = 0,
		letzterWurf = 0,
		letzterOrt = stelle.Position, -- auch der Weg vom Ständer zum ersten Haus zählt
		letzteZeit = jetzt,
		nahTippGezeigt = false,
		tasche_teil = nil,
		rollen = {},
		naechstes = nil,
		zielSchluessel = nil,
	}
	runden[player] = runde
	if not tascheAnziehen(player, runde) then
		beenden(player)
		return
	end
	letzteAuswahl[player] = schluessel -- erst jetzt: die nächste Runde bekommt andere Häuser
	hinweis(player, runde)
	zielAktualisieren(player, runde)
	Jobs.klang(player, "JobStart")
	Jobs.meldung(player, string.format("Zeitungsrunde! %d Häuser warten auf ihre Zeitung. Zielen und werfen!", #ziele))
end

-- Abschnitt: Ständer und Briefkästen finden (das Festland kommt erst nach dem Start) -------------

local function neuerStand(teilStand: Instance)
	if bekannt[teilStand] or not teilStand:IsA("BasePart") or teilStand:FindFirstChild("ZeitungPrompt") then
		return
	end
	bekannt[teilStand] = true
	if not (remotes and remotes.ZeitungWurf) then
		warn("[ZeitungJob] Remote ZeitungWurf fehlt: ohne Werfen gibt es keine Zeitungsrunde.")
		return
	end
	stand = stand or teilStand
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ZeitungPrompt"
	prompt.ActionText = "Zeitungen holen"
	prompt.ObjectText = "Zeitungsrunde"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	Jobs.jobPrompt(prompt, nil, ART) -- während der eigenen Runde ausgeblendet
	prompt.Parent = teilStand
	prompt.Triggered:Connect(function(player)
		starten(player, teilStand)
	end)
end

-- Briefkasten in Wackelhausen merken, mit dem Punkt auf dem Gehweg davor (zur nächsten Straße hin)
local function neuerKasten(k: Instance)
	if bekannt[k] or not k:IsA("BasePart") then
		return
	end
	local nr = k:GetAttribute("HausNr")
	if type(nr) ~= "number" or nr ~= math.floor(nr) or nr < ORT_VON or nr > ORT_BIS then
		return
	end
	if k:FindFirstAncestor("KioskWackelhausen") then
		return -- der Kiosk-Briefkasten bekommt keine Zeitung (dort holt man sie ja)
	end
	local alt = kaesten[nr]
	if alt and gueltig(alt.kasten) then
		return -- Hausnummer schon vergeben
	end
	-- Von den vier Achsen die, in deren Richtung die Straße am nächsten ist
	local p = k.Position
	local beste, besterAbstand, besteY = nil, math.huge, 0
	for _, r in { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) } do
		local s, abstand, fahrbahnY = Weltkarte.naechsteStrasse(p.X + r.X * 8, p.Z + r.Z * 8, 60)
		if s and type(abstand) == "number" and abstand < besterAbstand then
			beste, besterAbstand, besteY = r, abstand, fahrbahnY
		end
	end
	if not beste then
		if not ohneStrasse[nr] then
			ohneStrasse[nr] = true
			warn("[ZeitungJob] Briefkasten " .. nr .. " hat keine Straße in der Nähe und wird ignoriert.")
		end
		return
	end
	bekannt[k] = true
	kaesten[nr] = {
		kasten = k,
		gehweg = Vector3.new(
			p.X + beste.X * GEHWEG_ABSTAND,
			besteY + Weltkarte.STRASSE.bordHoehe + 0.5,
			p.Z + beste.Z * GEHWEG_ABSTAND
		),
		strasse = beste,
	}
end

local function beobachte(tag: string, fn: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst)
		local ok, fehler = pcall(fn, inst)
		if not ok then
			warn("[ZeitungJob] " .. tag .. ": " .. tostring(fehler))
		end
	end)
	for _, inst in CollectionService:GetTagged(tag) do
		local ok, fehler = pcall(fn, inst)
		if not ok then
			warn("[ZeitungJob] " .. tag .. ": " .. tostring(fehler))
		end
	end
end

-- Abschnitt: Figur, Verlassen, Aufpassen ---------------------------------------------------------

local function beiFigur(player: Player, character: Model)
	-- Neue Figur (z. B. nach Tod): die Runde ist vorbei
	if runden[player] then
		beenden(player)
		Jobs.meldung(player, "Deine Zeitungsrunde wurde abgebrochen.")
	end
	character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
		local runde = runden[player]
		if runde and character:GetAttribute("Ragdoll") == true and player.Character == character then
			verlieren(player, runde)
		end
	end)
end

-- Jede Sekunde: liegende Zeitungen wegwehen, verschwundene Kästen erkennen, Zielmarke nachführen
local function aufpassen()
	local liegezeit = cfg().Liegezeit
	local jetzt = os.clock()
	for player, runde in table.clone(runden) do
		if runden[player] == runde then
			for z, seit in table.clone(runde.liegend) do
				if z.Parent == nil or z.Position.Y < -2 then
					runde.liegend[z] = nil
					z:Destroy()
				elseif jetzt - seit > liegezeit then
					runde.liegend[z] = nil
					z:Destroy()
					Jobs.meldung(player, "Eine Zeitung hat der Wind weggeweht.")
				end
			end
			local kaputt = false
			for _, ziel in runde.ziele do
				if not gueltig(ziel.kasten) then
					kaputt = true
				end
			end
			if kaputt then
				-- nur wenn das Festland weggeräumt wird: bezahlt ist schon jede Zustellung, kein Bonus
				beenden(player)
				Jobs.meldung(player, "Die Zeitungsrunde ist vorbei.")
			else
				hinweis(player, runde)
				zielAktualisieren(player, runde)
				rundeVorbei(player, runde)
			end
		end
	end
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function ZeitungJob.init(w, r, Glibb, BewohnerModul: any?)
	welt = w
	remotes = r
	bewohner = BewohnerModul
	Jobs.init(r)
	-- Bei Jobs.luau anmelden: wechselt der Spieler zu einem anderen Job, wird die Runde weggeräumt
	Jobs.registrieren(ART, {
		name = "Zeitungsrunde",
		bei = "bei der Zeitungsrunde",
		wechsel = "zur Zeitungsrunde",
		abbrechen = function(player: Player)
			beenden(player)
		end,
	})

	if r and r.ZeitungWurf then
		r.ZeitungWurf.OnServerEvent:Connect(function(player, blick, von, blickFigur)
			local ok, fehler = pcall(werfen, player, blick, von, blickFigur)
			if not ok then
				warn("[ZeitungJob] Wurf: " .. tostring(fehler))
			end
		end)
	end

	beobachte(TAG_KASTEN, neuerKasten)
	beobachte(TAG_STAND, neuerStand)

	Glibb.beimSpawnen(beiFigur)
	Players.PlayerRemoving:Connect(function(player)
		beenden(player)
		letzteAuswahl[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local ok, fehler = pcall(aufpassen)
			if not ok then
				warn("[ZeitungJob] " .. tostring(fehler))
			end
		end
	end)
end

-- Nur für Tests (Sim-Szenario): reine Funktionen und der Zustand
ZeitungJob._intern = {
	waehleZiele = ZeitungPlan.waehleZiele, -- (kaesten, stand, anzahl, letzte, rng) -> ({ number }, string?)
	naechstesZiel = ZeitungPlan.naechstesZiel, -- (offene, aktuell, ich) -> number?
	auswerten = auswerten, -- (runde, treffer, t, ort, hand, plan) -> Ergebnis
	ruheOrt = ruheOrt, -- (treffer, ort, info, model) -> (Vector3?, string, boolean)
	runden = runden,
	kaesten = kaesten,
	letzteAuswahl = letzteAuswahl,
}

return ZeitungJob
