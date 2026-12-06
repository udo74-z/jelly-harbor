-- Job Holzfäller im Wackelwald (Holzfäller-Lager, Zonen/Holzlager.luau)
-- Ablauf: Axt am Hackklotz nehmen (Tag HolzAxtStelle): Dann läuft die Uhr (Config.Holz.Dauer, Jobs.uhrStarten).
-- Bis sie abläuft, so viele markierte Bäume wie möglich umhacken und die Stämme auf der Schulter zum
-- Holzplatz tragen (Tag HolzAblage). Jeder Stamm bringt Lohn; mit dem Stamm läuft man langsamer
-- (Faehigkeiten.luau, Config.Holz.TrageTempo). Ein Baum hat die Härte Config.Holz.Haerte, ein Hieb zieht den
-- Schaden der Axt ab (Werkzeuge.luau: Stufe aus der Werkbank in der Hütte). Ist die Zeit um, endet der Job
-- (ein Stamm auf der Schulter zählt nicht mehr) und es gibt eine Zusammenfassung, bei neuem Rekord einen Bonus.
-- Die Bäume baut dieser Job auf den Baumplätzen (Tag HolzBaumplatz) selbst und lässt sie nachwachsen.
-- Der Fall wird nur über Attribute gemeldet, die Clients spielen ihn ab (Holzfaeller.luau).
--
-- Wichtig: Der Server liest nie CFrame oder Position von Baum- oder Stammteilen (der Client bewegt sie
-- beim Fallen lokal). Er rechnet nur mit b.basis, b.liegeCFrame und a.stammLage.
--
-- Attribute am Baum-Modell (Tag HolzBaum, für Holzfaeller.luau):
--   Nr, Zustand ("Bereit", "Reserviert", "Faellt", "Waechst"), Besitzer (UserId, 0 = keiner), Hiebe,
--   Basis (Vector3), FallRichtung (Grad), FallStart (Serverzeit), LiegeCFrame (CFrame), Massstab
-- Spieler-Attribut HolzTraegt (true, solange er einen Stamm trägt), Figur-Attribut HolzAxt (true mit Axt).
-- Die Axt (Shared/Axt.luau) hängt mit dem Weld "AxtWeld" an der rechten Hand (C0 = Griffpunkt,
-- C1 = Stiel-Mitte) oder beim Tragen am UpperTorso.
-- Abgeladene Stämme (Tag HolzStapel, Modell StapelStamm): Attribute Besitzer (UserId), Platz (1 … 15) und
-- Abholen (Serverzeit, ab der sie verschwinden). Sie stapeln sich zur Pyramide 5-4-3-2-1 (alle Spieler
-- gemeinsam). Ist die Pyramide voll, wird sie 1,5 s später abgeholt und ein neuer Stapel beginnt.
-- Wer in einer Runde 15 Stämme gestapelt hat (dann 30, 45 …), bekommt den Pyramiden-Bonus
-- (Config.Holz.PyramideBonus). Endet die Runde, verschwinden die eigenen Stämme vom Holzplatz; die Stämme
-- anderer Spieler darüber rutschen nach.
-- Baum-Attribut HiebeNoetig: so viele Hiebe braucht der reservierte Baum mit der Axt seines Besitzers.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Axt = require(ReplicatedStorage.Shared.Axt)
local Config = require(ReplicatedStorage.Shared.Config)
local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local Gruppe = require(script.Parent.Gruppe)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)
local Ragdoll = require(script.Parent.Ragdoll)
local Werkzeuge = require(script.Parent.Werkzeuge)

local HolzJob = {}

local ART = "Holz" -- Name dieses Jobs für Jobs.luau (Spieler-Attribut JobArt)
local TAG_AXTSTELLE = "HolzAxtStelle"
local TAG_ABLAGE = "HolzAblage"
local TAG_BAUMPLATZ = "HolzBaumplatz"
local TAG_BAUM = "HolzBaum"
local TAG_STAMM = "HolzStamm"
local TAG_STAPEL = "HolzStapel" -- abgeladene Stämme auf dem Holzplatz (Attribute Besitzer, Platz, Abholen)

-- Halterungen: Axt-Lagen kommen aus Shared/Axt.luau (GRIFF_RUHE in der Hand, RUECKEN beim Tragen).
-- TRAGE_STAMM: Stamm quer über den Schultern (X-Achse des Stamms = Schulterlinie)
local TRAGE_STAMM = CFrame.new(0, 1.35, 0.25)

local STAMM = 9 -- Länge des liegenden Stamms (beginnt 1 Stud neben der Stumpfmitte)
local KRONE = 13 -- so weit reicht die Krone beim Fallen
local FREI_ABSTAND = 2.6 -- so weit muss ein fallender Baum von anderen liegenden Stämmen bleiben
local MAX_STAPEL = 15 -- so viele Plätze hat die Pyramide auf dem Holzplatz (5 unten, darüber 4, 3, 2 und 1)
local ABHOL_WARTEN = 1.5 -- Sekunden nach dem letzten Stamm der Pyramide, bis sie abgeholt wird
local HIEB_LUFT = 0.85 -- der Server zählt Hiebe schon ab 85 % der Pause (Netz-Schwankungen)
local ABHOL_DAUER = 0.7 -- so lange schrumpfen sie (Holzfaeller.luau: ABHOL_ANIM 0,6), dann löscht der Server sie
local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- dreht die Zylinder-Achse (X) nach oben

local SYMBOL_BAUM = "🌲"
local SYMBOL_STAMM = "🪵"
local SYMBOL_WAECHST = "🌱"

local FARBE = {
	Rinde = Color3.fromRGB(122, 84, 52),
	Wurzel = Color3.fromRGB(100, 68, 44),
	Schnitt = Color3.fromRGB(226, 190, 140),
	Markierung = Color3.fromRGB(255, 140, 40),
	-- Grüntöne wie die Waldbäume der Natur (Natur.luau WALD_GRUEN)
	Kronen = {
		Color3.fromRGB(122, 192, 118),
		Color3.fromRGB(100, 172, 112),
		Color3.fromRGB(150, 206, 112),
		Color3.fromRGB(134, 198, 142),
		Color3.fromRGB(168, 214, 122),
		Color3.fromRGB(112, 182, 132),
	},
}

-- Teile eines Job-Baums bei Maßstab 1. lage = Mitte über der Basis, drehung = Ausrichtung.
-- stelleMassstab rechnet daraus Größe und Lage für jeden Maßstab (die Wurzel bleibt am Boden).
local BAUM_TEILE = {
	{
		name = "Wurzel",
		form = Enum.PartType.Cylinder,
		groesse = Vector3.new(0.6, 2.4, 2.4),
		lage = Vector3.new(0, 0.3, 0),
		drehung = AUFRECHT,
	},
	{
		name = "Stamm",
		form = Enum.PartType.Cylinder,
		groesse = Vector3.new(10.5, 1.6, 1.6),
		lage = Vector3.new(0, 4.65, 0),
		drehung = AUFRECHT,
	},
	{
		name = "Krone1",
		form = Enum.PartType.Ball,
		groesse = Vector3.new(5.6, 5.6, 5.6),
		lage = Vector3.new(0, 8.4, 0),
		drehung = CFrame.identity,
	},
	{
		name = "Krone2",
		form = Enum.PartType.Ball,
		groesse = Vector3.new(4.4, 4.4, 4.4),
		lage = Vector3.new(0.9, 10.4, 0.4),
		drehung = CFrame.identity,
	},
	{
		name = "Krone3",
		form = Enum.PartType.Ball,
		groesse = Vector3.new(3.6, 3.6, 3.6),
		lage = Vector3.new(-0.8, 11.2, -0.5),
		drehung = CFrame.identity,
	},
}

type Zustand = "Bereit" | "Reserviert" | "Faellt" | "Liegt" | "Stumpf" | "Waechst"

type Baum = {
	nr: number,
	marker: BasePart,
	basis: Vector3,
	winkel: { number }, -- erlaubte Fallwinkel (Grad) aus dem Attribut Fallwinkel
	modell: Model?, -- stehender Baum (Tag HolzBaum) oder nil
	teile: { [string]: BasePart }, -- Wurzel, Stamm, Krone1..3 (für stelleMassstab)
	stumpf: Model?,
	zustand: Zustand,
	besitzer: Player?,
	hiebe: number,
	letzterHieb: number, -- os.clock()
	hiebeNoetig: number, -- mit der Axt des Besitzers (beim Reservieren berechnet)
	hiebPause: number, -- Pause der Axt des Besitzers (Sekunden)
	reserviertSeit: number,
	reserviertAb: Vector3, -- wo der Spieler beim Reservieren stand (für die Zeitprüfung)
	helfer: { [Player]: number }, -- Gruppenmitglieder, die mithacken: Zeit ihres letzten Hiebs (os.clock)
	fallWinkel: number?,
	liegeCFrame: CFrame?, -- vom Server berechnet, nie aus den Teilen gelesen
	bereitAb: number, -- os.clock(), ab wann der Baum wieder wählbar ist
	bauNr: number, -- veraltete task.delay-Aufrufe erkennen sich daran
	entfernt: boolean, -- Marker ist weg (Festland abgeräumt)
}

type Auftrag = {
	geschafft: number, -- abgeladene Stämme in dieser Runde
	verdient: number, -- Perlen in dieser Runde
	baum: Baum?, -- reservierter, fallender oder gefällter Baum (bis zum Aufheben des Stamms)
	stamm: Model?, -- liegender oder getragener Stamm
	stammStart: number, -- os.clock() beim Reservieren des Baums, aus dem dieser Stamm ist
	stammBasis: Vector3, -- Basis dieses Baums (für die Mindestzeit beim Abladen)
	stammHacken: number, -- so lange dauerte das Hacken dieses Baums mindestens (Hiebe × Pause)
	stammLage: CFrame?, -- Lage des liegenden oder heruntergefallenen Stamms (nie aus Teilen gelesen)
	traegt: boolean,
	verloren: boolean, -- Stamm liegt nach dem Umplumpsen herum
	verlorenSeit: number,
	aufgehobenSeit: number, -- os.clock() beim Aufheben (für MinZeit)
	aufgehobenBei: Vector3,
	axt: Model?,
	wartet: boolean, -- kein freier Baum
}

local baeume: { Baum } = {}
local auftraege: { [Player]: Auftrag } = {}
local warteliste: { Player } = {}
local ordner: Folder? = nil -- alle Teile, die der Job in der Welt baut
local axtStelle: BasePart? = nil
local ablage: BasePart? = nil
local ablagePos: Vector3? = nil
type StapelStamm = {
	modell: Model,
	besitzer: Player?, -- wer ihn abgeladen hat
	platz: number, -- 1 … MAX_STAPEL (Index in PLAETZE); 0 = Platz schon frei (wird gerade abgeholt)
	drehung: number, -- kleine Zufallsdrehung in Grad, bleibt beim Nachrutschen
	nr: number, -- Ankunft (stapelZahl), kleiner = älter
	weg: boolean, -- wird gerade abgeholt
	zeit: number, -- Workspace:GetServerTimeNow() beim Ablegen
	abholSoll: number?, -- Serverzeit, ab der er mit seiner Pyramide abgeholt wird (nil = noch nicht geplant)
}
local stapel: { StapelStamm } = {} -- Stämme auf dem Holzplatz (älteste zuerst)
local stapelZahl = 0
-- Zähler für die Test-API: abgeholt = mit einer fertigen Pyramide gelöscht, pyramiden = fertige Pyramiden
local abgeholt, pyramiden = 0, 0
local welt = nil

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
	local h = (Config :: any).Holz
	return if type(h) == "table" then h else {}
end

-- Nur endliche Zahlen gelten, sonst der Standard
local function zahl(x: any, standard: number): number
	return if type(x) == "number" and x == x and math.abs(x) ~= math.huge then x else standard
end

-- Config.Holz-Wert, bei jedem Gebrauch neu gelesen (die Sim kürzt Zeiten zur Laufzeit)
local function wert(name: string, standard: number): number
	return zahl(cfg()[name], standard)
end

local function rundenDauer(): number
	return math.max(1, wert("Dauer", 180))
end

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function richtung(grad: number): Vector3
	local w = math.rad(grad)
	return Vector3.new(math.cos(w), 0, math.sin(w))
end

local function wurzelVon(player: Player): BasePart?
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	return if wurzel and wurzel:IsA("BasePart") then wurzel else nil
end

local function istUmgefallen(player: Player): boolean
	local character = player.Character
	return character ~= nil and Ragdoll.istUmgefallen(character)
end

-- "(🪵 2/15)" für den Hinweis: so viele Stämme sind in dieser Runde schon abgeladen, und das nächste Bonus-Ziel
local function zaehler(a: Auftrag): string
	local ziel = (a.geschafft // 15 + 1) * 15
	return string.format("(%s %d/%d)", SYMBOL_STAMM, a.geschafft, ziel)
end

-- HolzTraegt setzen und das Lauftempo neu rechnen (mit Stamm langsamer, Faehigkeiten.luau)
local function traegtSetzen(player: Player, traegt: boolean)
	player:SetAttribute("HolzTraegt", if traegt then true else nil)
	Faehigkeiten.anwenden(player)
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

-- Ordner für alles, was der Job in die Welt baut (Bäume, Stümpfe, Stämme, Stapel)
local function jobOrdner(): Folder
	local f = ordner
	if f and f.Parent then
		return f
	end
	local neu = Instance.new("Folder")
	neu.Name = "Holzfaeller"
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
	return p
end

-- Kürzester waagrechter Abstand zweier Strecken (a1-a2 und b1-b2)
local function punktStrecke(p: Vector3, a: Vector3, b: Vector3): number
	local ab = flach(b - a)
	local l2 = ab:Dot(ab)
	local t = if l2 > 1e-9 then math.clamp(flach(p - a):Dot(ab) / l2, 0, 1) else 0
	return flach(p - (a + ab * t)).Magnitude
end

local function seite(a: Vector3, b: Vector3, c: Vector3): number
	return (b.X - a.X) * (c.Z - a.Z) - (b.Z - a.Z) * (c.X - a.X)
end

local function streckenAbstand(a1: Vector3, a2: Vector3, b1: Vector3, b2: Vector3): number
	local s1, s2 = seite(a1, a2, b1), seite(a1, a2, b2)
	local s3, s4 = seite(b1, b2, a1), seite(b1, b2, a2)
	if s1 * s2 < 0 and s3 * s4 < 0 then
		return 0 -- die Strecken kreuzen sich
	end
	return math.min(
		punktStrecke(a1, b1, b2),
		punktStrecke(a2, b1, b2),
		punktStrecke(b1, a1, a2),
		punktStrecke(b2, a1, a2)
	)
end

-- Mittellinie eines liegenden Stamms (aus seiner Lage)
local function liegeStrecke(cf: CFrame): (Vector3, Vector3)
	local d = flach(cf.RightVector)
	d = if d.Magnitude > 1e-6 then d.Unit else Vector3.xAxis
	return cf.Position - d * (STAMM / 2), cf.Position + d * (STAMM / 2)
end

-- Abschnitt: Anzeige (Hinweis und Zielmarke) -------------------------------------------------------

local function zielBaum(player: Player, a: Auftrag, b: Baum)
	Jobs.zielSetzen(player, { pos = b.basis + Vector3.new(0, 6, 0), name = "Markierter Baum", symbol = SYMBOL_BAUM })
	Jobs.hinweis(player, "Hack den markierten Baum " .. zaehler(a))
end

local function zielStamm(player: Player, a: Auftrag, text: string)
	local lage = a.stammLage
	if lage then
		Jobs.zielSetzen(
			player,
			{ pos = lage.Position + Vector3.new(0, 2, 0), name = "Dein Stamm", symbol = SYMBOL_STAMM }
		)
	end
	Jobs.hinweis(player, text .. " " .. zaehler(a))
end

local function zielHolzplatz(player: Player, a: Auftrag)
	local pos = ablagePos
	if pos then
		Jobs.zielSetzen(player, { pos = pos + Vector3.new(0, 3, 0), name = "Holzplatz", symbol = SYMBOL_STAMM })
	else
		Jobs.zielLoeschen(player)
	end
	Jobs.hinweis(player, "Trag den Stamm zum Holzplatz " .. zaehler(a))
end

-- Warten: Zielmarke auf den Baum, der als Nächstes fertig wird
local function zielWarten(player: Player, a: Auftrag)
	local naechster: Baum? = nil
	for _, b in baeume do
		if
			(b.zustand == "Stumpf" or b.zustand == "Waechst") and (naechster == nil or b.bereitAb < naechster.bereitAb)
		then
			naechster = b
		end
	end
	if naechster then
		Jobs.zielSetzen(
			player,
			{ pos = naechster.basis + Vector3.new(0, 3, 0), name = "Wächst gerade", symbol = SYMBOL_WAECHST }
		)
	else
		Jobs.zielLoeschen(player)
	end
	Jobs.hinweis(player, "Warte kurz, ein Baum wächst nach " .. zaehler(a))
end

-- Abschnitt: Bäume bauen und wachsen lassen --------------------------------------------------------

local function setzeZustand(b: Baum, zustand: Zustand)
	b.zustand = zustand
	local m = b.modell
	if m then
		m:SetAttribute("Zustand", zustand)
	end
end

-- Größe ohne Model:ScaleTo: jedes Teil bekommt Größe und Lage aus BAUM_TEILE mal Maßstab.
-- So bleibt die Unterkante der Wurzel immer genau auf b.basis.Y.
local function stelleMassstab(b: Baum, m: number)
	for _, t in BAUM_TEILE do
		local p = b.teile[t.name]
		if p then
			p.Size = t.groesse * m
			p.CFrame = CFrame.new(b.basis) * (t.drehung + t.lage * m)
		end
	end
	local modell = b.modell
	if modell then
		modell:SetAttribute("Massstab", m)
	end
	if RunService:IsStudio() then
		-- Die Wurzel ist ein aufgerichteter Zylinder: ihre Höhe ist Size.X
		local wurzel = b.teile.Wurzel
		if wurzel and math.abs((wurzel.Position.Y - wurzel.Size.X / 2) - b.basis.Y) > 0.05 then
			warn(string.format("[HolzJob] Baum %d: Wurzel schwebt (Maßstab %.2f)", b.nr, m))
		end
	end
end

-- Baut das Baum-Modell (Tag HolzBaum) mit dem Zustand b.zustand. Kein PrimaryPart: WorldPivot gilt.
local function baueBaum(b: Baum, massstab: number)
	if b.modell then
		b.modell:Destroy()
	end
	local modell = Instance.new("Model")
	modell.Name = "HolzBaum"
	modell.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- der Client bewegt die Teile
	local gruen = FARBE.Kronen[math.clamp(math.floor(zufall() * #FARBE.Kronen) + 1, 1, #FARBE.Kronen)]
	local teile = {}
	for i, t in BAUM_TEILE do
		local farbe, material
		if t.name == "Wurzel" then
			farbe, material = FARBE.Wurzel, Enum.Material.Wood
		elseif t.name == "Stamm" then
			farbe, material = FARBE.Rinde, Enum.Material.Wood
		else
			-- drei Grüntöne: Hauptkrone und zwei hellere oder dunklere Nachbarn
			local nachbar = FARBE.Kronen[(i + math.floor(zufall() * 3)) % #FARBE.Kronen + 1]
			farbe, material = gruen:Lerp(nachbar, if t.name == "Krone1" then 0 else 0.4), Enum.Material.SmoothPlastic
		end
		local p = jobTeil(t.name, t.form, t.groesse, farbe, material)
		if t.name == "Stamm" then
			p.CanQuery = true -- der stehende Stamm ist ein echtes Hindernis
			p.CastShadow = true
			p.CanCollide = massstab >= 1 and (b.zustand == "Bereit" or b.zustand == "Reserviert")
		end
		p.Parent = modell
		teile[t.name] = p
	end
	b.modell = modell
	b.teile = teile
	stelleMassstab(b, massstab)
	modell.WorldPivot = CFrame.new(b.basis)
	modell:SetAttribute("Nr", b.nr)
	modell:SetAttribute("Basis", b.basis)
	modell:SetAttribute("Zustand", b.zustand)
	modell:SetAttribute("Besitzer", if b.besitzer then b.besitzer.UserId else 0)
	modell:SetAttribute("Hiebe", b.hiebe)
	modell.Parent = jobOrdner()
	markiere(modell, TAG_BAUM)
end

local function baueStumpf(b: Baum)
	if b.stumpf then
		return
	end
	local m = Instance.new("Model")
	m.Name = "HolzStumpf"
	local wurzel =
		jobTeil("Wurzel", Enum.PartType.Cylinder, Vector3.new(0.6, 2.4, 2.4), FARBE.Wurzel, Enum.Material.Wood)
	wurzel.CFrame = CFrame.new(b.basis + Vector3.new(0, 0.3, 0)) * AUFRECHT
	wurzel.Parent = m
	local stumpf =
		jobTeil("Stumpf", Enum.PartType.Cylinder, Vector3.new(1.1, 1.7, 1.7), FARBE.Rinde, Enum.Material.Wood)
	stumpf.CFrame = CFrame.new(b.basis + Vector3.new(0, 0.55, 0)) * AUFRECHT
	stumpf.CanCollide = true
	stumpf.Parent = m
	local scheibe = jobTeil(
		"Schnittflaeche",
		Enum.PartType.Cylinder,
		Vector3.new(0.08, 1.5, 1.5),
		FARBE.Schnitt,
		Enum.Material.Wood
	)
	scheibe.CFrame = CFrame.new(b.basis + Vector3.new(0, 1.12, 0)) * AUFRECHT
	scheibe.Parent = m
	m.WorldPivot = CFrame.new(b.basis)
	m.Parent = jobOrdner()
	b.stumpf = m
end

-- Ring am reservierten Baum, nur für den Besitzer sichtbar (Hud.luau blendet ihn bei anderen aus).
-- Darin der Prompt "Hacken".
local function baueMarkierung(b: Baum, player: Player, beimHacken: (Player, Baum) -> ())
	local m = b.modell
	if not m then
		return
	end
	local alt = m:FindFirstChild("Markierung")
	if alt then
		alt:Destroy()
	end
	local ring =
		jobTeil("Markierung", Enum.PartType.Cylinder, Vector3.new(0.5, 1.9, 1.9), FARBE.Markierung, Enum.Material.Neon)
	ring.CFrame = CFrame.new(b.basis + Vector3.new(0, 3.2, 0)) * AUFRECHT
	ring:SetAttribute("NurFuerBesitzer", true)
	local prompt = neuerPrompt("HackenPrompt", "Hacken", "Markierter Baum", 0, 8)
	Jobs.besitzerPrompt(prompt, player)
	-- Gruppenmitglieder mit Axt dürfen mithacken (Hud.luau zeigt ihnen Ring und Prompt)
	prompt:SetAttribute("GruppeDarf", true)
	prompt:SetAttribute("GruppeJob", ART)
	prompt.Parent = ring
	prompt.Triggered:Connect(function(wer)
		beimHacken(wer, b)
	end)
	ring.Parent = m
end

-- Stamm-Modell (Tag HolzStamm): Holz mit zwei hellen Endscheiben, alles verankert und ohne Kollision
local function baueStammModell(lage: CFrame, besitzer: Player?, nr: number): Model
	local m = Instance.new("Model")
	m.Name = "HolzStamm"
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local holz = jobTeil("Holz", Enum.PartType.Cylinder, Vector3.new(STAMM, 1.5, 1.5), FARBE.Rinde, Enum.Material.Wood)
	holz.CFrame = lage
	holz.Parent = m
	for i, x in { -STAMM / 2 - 0.02, STAMM / 2 + 0.02 } do
		local ende =
			jobTeil("Ende" .. i, Enum.PartType.Cylinder, Vector3.new(0.1, 1.3, 1.3), FARBE.Schnitt, Enum.Material.Wood)
		ende.CFrame = lage * CFrame.new(x, 0, 0)
		ende.Parent = m
		schweisse(holz, ende)
	end
	m.WorldPivot = lage
	m:SetAttribute("Besitzer", if besitzer then besitzer.UserId else 0)
	m:SetAttribute("Nr", nr)
	return m
end

-- Die Teile eines Stamms wieder an ihre Lage setzen (nach dem Tragen)
local function stammHinlegen(stamm: Model, lage: CFrame)
	for _, p in stamm:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.Massless = false
			p.AssemblyLinearVelocity = Vector3.zero
		end
	end
	local holz = stamm:FindFirstChild("Holz")
	if holz and holz:IsA("BasePart") then
		holz.CFrame = lage
	end
	for i, x in { -STAMM / 2 - 0.02, STAMM / 2 + 0.02 } do
		local ende = stamm:FindFirstChild("Ende" .. i)
		if ende and ende:IsA("BasePart") then
			ende.CFrame = lage * CFrame.new(x, 0, 0)
		end
	end
	stamm.WorldPivot = lage
end

-- Unsichtbarer Griff in der Stamm-Mitte mit dem Prompt "Stamm tragen" bzw. "Stamm aufheben"
local function baueGriff(stamm: Model, lage: CFrame, player: Player, name: string, text: string, beim: () -> ())
	local alt = stamm:FindFirstChild("StammGriff")
	if alt then
		alt:Destroy()
	end
	local griff = jobTeil("StammGriff", nil, Vector3.new(0.2, 0.2, 0.2), FARBE.Rinde, Enum.Material.SmoothPlastic)
	griff.Transparency = 1
	griff.CFrame = lage
	griff:SetAttribute("NurFuerBesitzer", true)
	local prompt = neuerPrompt(name, text, "Holzfäller", 0.2, 9)
	Jobs.besitzerPrompt(prompt, player)
	prompt.Parent = griff
	prompt.Triggered:Connect(function(wer)
		if wer == player then
			beim()
		end
	end)
	griff.Parent = stamm
	local holz = stamm:FindFirstChild("Holz")
	if holz and holz:IsA("BasePart") then
		schweisse(holz, griff)
	end
end

-- Abschnitt: Freie Fallrichtungen ----------------------------------------------------------------

-- Strecken aller Stämme, die gerade liegen oder gleich liegen werden (ohne Baum b selbst)
local function liegendeStrecken(ohne: Baum?): { { Vector3 } }
	local liste = {}
	for _, t in baeume do
		local lage = t.liegeCFrame
		if t ~= ohne and lage and (t.zustand == "Faellt" or t.zustand == "Liegt") then
			local a, b = liegeStrecke(lage)
			table.insert(liste, { a, b })
		end
	end
	for _, auftrag in auftraege do
		local lage = auftrag.stammLage
		if auftrag.verloren and lage then
			local a, b = liegeStrecke(lage)
			table.insert(liste, { a, b })
		end
	end
	return liste
end

-- Erlaubte Winkel, in denen gerade kein anderer Stamm liegt oder ein anderer Baum hinfällt
local function freieWinkel(b: Baum): { number }
	local strecken = liegendeStrecken(b)
	if #strecken == 0 then
		return table.clone(b.winkel)
	end
	local frei = {}
	for _, w in b.winkel do
		local d = richtung(w)
		local von, bis = b.basis + d, b.basis + d * KRONE
		local ok = true
		for _, s in strecken do
			if streckenAbstand(von, bis, s[1], s[2]) <= FREI_ABSTAND then
				ok = false
				break
			end
		end
		if ok then
			table.insert(frei, w)
		end
	end
	return frei
end

-- Abschnitt: Axt ---------------------------------------------------------------------------------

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

-- Die getragene Axt: 9 lose, masselose Teile, mit Welds "AxtTeil" am "Stiel" (Shared/Axt.luau).
-- Der Kopf hat die Farbe der Axt-Stufe (Config.Werkzeuge.Axt), die beste Stufe leuchtet.
local function faerbeAxt(player: Player, axt: Model)
	local farbe = Werkzeuge.farbe(player, "Axt")
	if farbe then
		Axt.faerbe(axt, farbe, Werkzeuge.stufe(player, "Axt") >= Werkzeuge.maxStufe("Axt"))
	end
end

local function baueAxt(player: Player): Model
	local axt = Axt.baue(1, false)
	faerbeAxt(player, axt)
	return axt
end

-- Axt in die rechte Hand (inHand = true) oder auf den Rücken (beim Tragen, oder wenn die Hand fehlt)
local function halteAxt(player: Player, a: Auftrag, inHand: boolean)
	local character = player.Character
	local axt = a.axt
	if not character or not axt then
		return
	end
	local stiel = axt:FindFirstChild("Stiel")
	if not stiel or not stiel:IsA("BasePart") then
		return
	end
	local hand = character:FindFirstChild("RightHand")
	local torso = character:FindFirstChild("UpperTorso")
	local teil0: BasePart?, c0 = nil, CFrame.new()
	if inHand and hand and hand:IsA("BasePart") then
		-- Griffpunkt = Mitte des Fäustlings, Ausrichtung der Hand (nicht die 28°-Neigung des Fäustlings)
		teil0, c0 = hand, CFrame.new(faeustlingC0(character, hand).Position) * Axt.GRIFF_RUHE
	elseif torso and torso:IsA("BasePart") then
		teil0, c0 = torso, Axt.RUECKEN
	end
	if not teil0 then
		return
	end
	-- Nicht "GlibbWeld" nennen: Wackeln.luau verändert alle GlibbWelds und ließe die Axt mitwackeln
	local weld = stiel:FindFirstChild("AxtWeld")
	if not weld or not weld:IsA("Weld") then
		weld = Instance.new("Weld")
		weld.Name = "AxtWeld"
		weld.Parent = stiel
	end
	local w = weld :: Weld
	-- Nur beim ersten Mal (Axt noch nicht an der Figur) selbst hinsetzen, und zwar ALLE Teile (wie
	-- BergbauJob.anheften): Außerhalb der Welt nimmt der Stiel die anderen Teile nicht mit. Hängt sie schon
	-- am Glibb, würde ein CFrame am Stiel die ganze Figur mitdrehen und versetzen; dann setzt der Weld allein um.
	local c1 = Axt.STIEL_MITTE:Inverse() -- der Weld greift den Stiel am Griffpunkt, nicht in seiner Mitte
	if axt.Parent ~= character then
		local ziel = teil0.CFrame * c0 * Axt.STIEL_MITTE -- = Part0 * C0 * C1:Inverse()
		-- Lagen relativ zum Stiel merken, bevor sich etwas bewegt
		local lagen = {}
		for _, p in axt:GetDescendants() do
			if p:IsA("BasePart") then
				table.insert(lagen, { p, stiel.CFrame:ToObjectSpace(p.CFrame) })
			end
		end
		for _, l in lagen do
			l[1].CFrame = ziel * l[2]
		end
	end
	w.Part0 = teil0
	w.Part1 = stiel
	w.C0 = c0
	w.C1 = c1
	if axt.Parent ~= character then
		axt.Parent = character
	end
end

-- Abschnitt: Reservieren, Warteliste, Nachwachsen ---------------------------------------------------

local hacken: (Player, Baum) -> () -- weiter unten (Prompt "Hacken")

local function ausWarteliste(player: Player)
	local i = table.find(warteliste, player)
	if i then
		table.remove(warteliste, i)
	end
end

-- Reserviert einen freien Baum für den Spieler. nurBaum: nur diesen (Warteliste), dann ohne Meldung,
-- wenn er nicht geht. Gibt true zurück, wenn ein Baum markiert ist.
local function reserviere(player: Player, a: Auftrag, nurBaum: Baum?): boolean
	if auftraege[player] ~= a or not Jobs.lebt(player) then
		return false
	end
	local kandidaten = {}
	for _, b in baeume do
		if b.zustand == "Bereit" and b.modell and not b.entfernt and (nurBaum == nil or b == nurBaum) then
			table.insert(kandidaten, b)
		end
	end
	-- Fenster nach Abstand zur Ablage (nicht zur Figur): so ist jeder Weg ungefähr gleich lang
	local fenster = {}
	local pos = ablagePos
	if pos then
		local minA, maxA = wert("BaumAbstandMin", 25), wert("BaumAbstandMax", 55)
		for _, b in kandidaten do
			local d = flach(b.basis - pos).Magnitude
			if d >= minA and d <= maxA then
				table.insert(fenster, b)
			end
		end
	end
	if #fenster == 0 then
		fenster = kandidaten
	end
	-- Bäume, die gerade frei fallen können, zuerst
	local liste = {}
	for _, b in fenster do
		if #freieWinkel(b) > 0 then
			table.insert(liste, b)
		end
	end
	if #liste == 0 then
		liste = fenster
	end

	if #liste > 0 then
		local b = liste[math.clamp(math.floor(zufall() * #liste) + 1, 1, #liste)]
		local wurzel = wurzelVon(player)
		b.besitzer = player
		b.hiebe = 0
		b.letzterHieb = 0
		b.helfer = {}
		b.hiebeNoetig = Werkzeuge.hiebe(player, "Axt", math.max(1, wert("Haerte", 12)))
		b.hiebPause = Werkzeuge.pause(player, "Axt")
		b.reserviertSeit = os.clock()
		b.reserviertAb = if wurzel then wurzel.Position else b.basis
		setzeZustand(b, "Reserviert")
		local m = b.modell :: Model
		m:SetAttribute("Besitzer", player.UserId)
		m:SetAttribute("HiebeNoetig", b.hiebeNoetig)
		m:SetAttribute("Hiebe", 0)
		baueMarkierung(b, player, hacken)
		a.baum = b
		a.wartet = false
		ausWarteliste(player)
		zielBaum(player, a, b)
		return true
	end
	if nurBaum then
		return false
	end
	a.wartet = true
	if not table.find(warteliste, player) then
		table.insert(warteliste, player)
	end
	Jobs.meldung(player, "Alle Bäume sind gerade gefällt. Gleich wächst ein neuer nach!")
	zielWarten(player, a)
	return false
end

-- Ein Baum ist wieder bereit: der am längsten Wartende bekommt ihn
local function bedieneWarteliste(b: Baum)
	if b.zustand ~= "Bereit" then
		return
	end
	for _, player in table.clone(warteliste) do
		local a = auftraege[player]
		if not a or not a.wartet then
			ausWarteliste(player)
		elseif Jobs.lebt(player) and reserviere(player, a, b) then
			Jobs.meldung(player, "Ein Baum ist nachgewachsen! Er ist markiert.")
			Jobs.klang(player, "JobStart")
			return
		end
	end
end

-- Markierung weg, Baum wieder frei (z. B. wenn der Job endet)
local function freigeben(b: Baum)
	b.bauNr += 1
	b.besitzer = nil
	b.hiebe = 0
	local m = b.modell
	if m then
		local ring = m:FindFirstChild("Markierung")
		if ring then
			ring:Destroy()
		end
		m:SetAttribute("Besitzer", 0)
		m:SetAttribute("Hiebe", 0)
		m:SetAttribute("HiebeNoetig", nil)
	end
	setzeZustand(b, "Bereit")
end

-- Steht gerade eine Figur auf der Basis? Dann wird der Stamm noch nicht fest (niemand steckt darin fest).
local function jemandAufBasis(b: Baum): boolean
	for _, p in Players:GetPlayers() do
		local w = wurzelVon(p)
		if w and flach(w.Position - b.basis).Magnitude < 2.5 then
			return true
		end
	end
	return false
end

-- Stumpf (StumpfZeit), dann wächst ein Bäumchen in drei Schritten (WachsZeit) zum großen Baum.
-- Alle Schritte laufen über task.delay; eine veraltete bauNr heißt: inzwischen ist etwas anderes passiert.
local function nachwachsen(b: Baum)
	if b.entfernt then
		return
	end
	b.bauNr += 1
	local nr = b.bauNr
	b.besitzer = nil
	b.hiebe = 0
	if b.modell then
		b.modell:Destroy()
		b.modell = nil
		b.teile = {}
	end
	baueStumpf(b)
	setzeZustand(b, "Stumpf")
	local stumpfZeit = math.max(0, wert("StumpfZeit", 6))
	b.bereitAb = os.clock() + stumpfZeit + math.max(0, wert("WachsZeit", 15))

	local function aktuell(): boolean
		return b.bauNr == nr and not b.entfernt
	end
	local function fertig()
		if not aktuell() then
			return
		end
		if jemandAufBasis(b) then
			task.delay(0.5, fertig)
			return
		end
		local stamm = b.teile.Stamm
		if stamm then
			stamm.CanCollide = true
		end
		setzeZustand(b, "Bereit")
		bedieneWarteliste(b)
	end
	local stufen = { 0.6, 0.85, 1 }
	local function wachse(i: number)
		task.delay(math.max(0, wert("WachsZeit", 15)) / #stufen, function()
			if not aktuell() then
				return
			end
			stelleMassstab(b, stufen[i])
			if i < #stufen then
				wachse(i + 1)
			else
				fertig()
			end
		end)
	end
	task.delay(stumpfZeit, function()
		if not aktuell() then
			return
		end
		if b.stumpf then
			b.stumpf:Destroy()
			b.stumpf = nil
		end
		b.zustand = "Waechst"
		baueBaum(b, 0.35)
		wachse(1)
	end)
end

-- Abschnitt: Hacken, Fällen, Landen -------------------------------------------------------------

local aufheben: (Player, Model) -> () -- weiter unten (Prompts "Stamm tragen" und "Stamm aufheben")

-- Der Baum kippt vom Spieler weg. Der Server rechnet die Liegelage nur aus Zahlen und meldet den Fall
-- über Attribute; die Clients drehen die Teile (Holzfaeller.luau), danach tauscht landen() sie aus.
local function faellen(b: Baum, player: Player, hacker: Player?)
	local a = auftraege[player]
	-- Der Baum fällt von dem weg, der den letzten Hieb gemacht hat
	local wurzel = wurzelVon(hacker or player)
	local weg = if wurzel then flach(b.basis - wurzel.Position) else Vector3.zero
	if weg.Magnitude < 0.5 then
		local w = zufall() * math.pi * 2
		weg = Vector3.new(math.cos(w), 0, math.sin(w))
	end
	weg = weg.Unit
	local frei = freieWinkel(b)
	local liste = if #frei > 0 then frei else b.winkel -- keiner frei: Überlappung wäre nur Optik
	local bester, besteWertung = liste[1], -math.huge
	for _, w in liste do
		local wertung = richtung(w):Dot(weg)
		if wertung > besteWertung then
			bester, besteWertung = w, wertung
		end
	end
	local d = richtung(bester)
	local mitte = b.basis + d * (1 + STAMM / 2)
	local y = math.max(
		Weltkarte.hoehe((b.basis + d).X, (b.basis + d).Z),
		Weltkarte.hoehe(mitte.X, mitte.Z),
		Weltkarte.hoehe((b.basis + d * 10).X, (b.basis + d * 10).Z)
	) + 0.75
	mitte = Vector3.new(mitte.X, y, mitte.Z)
	b.fallWinkel = bester
	b.liegeCFrame = CFrame.lookAt(mitte, mitte + d) * CFrame.Angles(0, math.rad(90), 0) -- RightVector = d

	local m = b.modell :: Model
	local ring = m:FindFirstChild("Markierung")
	if ring then
		ring:Destroy()
	end
	for _, p in b.teile do
		p.CanCollide = false
	end
	-- Erst die Werte, zuletzt FallStart und Zustand: der Client startet bei Zustand == "Faellt"
	m:SetAttribute("FallRichtung", bester)
	m:SetAttribute("LiegeCFrame", b.liegeCFrame)
	m:SetAttribute("FallStart", Workspace:GetServerTimeNow())
	setzeZustand(b, "Faellt")
	-- Danach ändert der Server bis zum Austausch nichts mehr an den Teilen

	if a then
		a.stammStart = b.reserviertSeit
		a.stammBasis = b.basis
		-- Mit Helfern geht das Hacken schneller (für die Zeitprüfung beim Abladen)
		local mit = 1
		for _ in b.helfer do
			mit += 1
		end
		a.stammHacken = math.max(0, b.hiebeNoetig - 1) * b.hiebPause * HIEB_LUFT / mit
	end
	Jobs.meldung(player, "Achtung, Baum fällt!")
	local nr = b.bauNr
	task.delay(wert("FallDauer", 1.4) + 0.35, function()
		if b.bauNr ~= nr or b.entfernt or b.zustand ~= "Faellt" then
			return
		end
		-- Landen: Baum weg, Stumpf und liegender Stamm an seine Stelle
		if b.modell then
			b.modell:Destroy()
			b.modell = nil
			b.teile = {}
		end
		local besitzer = b.besitzer
		local auftrag = besitzer and auftraege[besitzer]
		local lage = b.liegeCFrame
		if not besitzer or not auftrag or auftrag.baum ~= b or not lage then
			nachwachsen(b) -- der Job ist während des Falls zu Ende gegangen: kein Stamm
			return
		end
		baueStumpf(b)
		b.zustand = "Liegt"
		local stamm = baueStammModell(lage, besitzer, b.nr)
		baueGriff(stamm, lage, besitzer, "TragenPrompt", "Stamm tragen", function()
			aufheben(besitzer, stamm)
		end)
		stamm.Parent = jobOrdner()
		markiere(stamm, TAG_STAMM)
		auftrag.stamm = stamm
		auftrag.stammLage = lage
		auftrag.traegt = false
		auftrag.verloren = false
		zielStamm(besitzer, auftrag, "Heb den Stamm auf")
	end)
end

-- Ein Gruppenmitglied hackt am markierten Baum eines anderen mit. Jeder Hieb zählt wie einer des Besitzers;
-- den Stamm trägt der Besitzer, den Lohn teilt die Teamkasse (Gruppe.lohn).
local function mithacken(wer: Player, b: Baum)
	local besitzer = b.besitzer
	local eigener = auftraege[wer]
	if not besitzer or b.zustand ~= "Reserviert" or not Gruppe.zusammen(wer, besitzer) then
		return
	end
	if not eigener or eigener.traegt or not auftraege[besitzer] then
		return -- nur mit Axt in der Hand (eigene Runde läuft, kein Stamm auf der Schulter)
	end
	if not Jobs.lebt(wer) or istUmgefallen(wer) then
		return
	end
	if not Jobs.nahGenug(wer, b.basis, wert("HackAbstand", 9)) then
		return
	end
	local jetzt = os.clock()
	if jetzt - (b.helfer[wer] or -math.huge) < Werkzeuge.pause(wer, "Axt") * HIEB_LUFT then
		return
	end
	b.helfer[wer] = jetzt
	b.hiebe += 1
	Jobs.aktion(wer)
	local m = b.modell
	if m then
		m:SetAttribute("LetzterHauer", wer.UserId)
		m:SetAttribute("Hiebe", b.hiebe)
	end
	if b.hiebe >= b.hiebeNoetig then
		faellen(b, besitzer, wer)
	end
end

-- Prompt "Hacken" am markierten Baum
hacken = function(player: Player, b: Baum)
	if b.besitzer ~= player then
		mithacken(player, b)
		return
	end
	local a = auftraege[player]
	if not a or a.baum ~= b or b.zustand ~= "Reserviert" or b.besitzer ~= player then
		return
	end
	if not Jobs.lebt(player) or istUmgefallen(player) then
		return
	end
	if not Jobs.nahGenug(player, b.basis, wert("HackAbstand", 9)) then
		return
	end
	local jetzt = os.clock()
	if jetzt - b.letzterHieb < b.hiebPause * HIEB_LUFT then
		return -- zu schnell gedrückt: still ignorieren (Kinder hämmern gern auf die Taste)
	end
	if b.hiebe == 0 then
		-- Schutz vor Teleport-Tricks: der Weg vom Reservieren bis zum Baum braucht etwas Zeit
		local noetig = math.max(0, (b.reserviertAb - b.basis).Magnitude - 18) / Jobs.tempoFuer(player)
		if jetzt - b.reserviertSeit < noetig then
			zuSchnell(player)
			return
		end
	end
	b.hiebe += 1
	b.letzterHieb = jetzt
	local m = b.modell
	if m then
		m:SetAttribute("LetzterHauer", player.UserId)
		m:SetAttribute("Hiebe", b.hiebe)
	end
	if b.hiebe >= b.hiebeNoetig then
		faellen(b, player)
	end
end

-- Abschnitt: Tragen, Abladen, Fallenlassen ---------------------------------------------------------

-- Stamm auf die Schulter (Prompt "Stamm tragen" am Stumpf oder "Stamm aufheben" nach dem Umplumpsen)
aufheben = function(player: Player, stamm: Model)
	local a = auftraege[player]
	if not a or a.stamm ~= stamm or a.traegt or not stamm.Parent then
		return
	end
	if not Jobs.lebt(player) or istUmgefallen(player) then
		return
	end
	local lage = a.stammLage
	if not lage or not Jobs.nahGenug(player, lage.Position, wert("MaxAbstand", 12)) then
		return
	end
	local character = player.Character :: Model
	local torso = character:FindFirstChild("UpperTorso")
	local holz = stamm:FindFirstChild("Holz")
	local wurzel = wurzelVon(player)
	if not torso or not torso:IsA("BasePart") or not holz or not holz:IsA("BasePart") or not wurzel then
		return
	end
	local griff = stamm:FindFirstChild("StammGriff")
	if griff then
		griff:Destroy() -- sonst fiele er lose herunter; beim Fallenlassen kommt ein neuer
	end
	for _, p in stamm:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = false
			p.Massless = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
		end
	end
	holz.CFrame = torso.CFrame * TRAGE_STAMM
	local weld = Instance.new("Weld")
	weld.Name = "StammWeld"
	weld.Part0 = torso
	weld.Part1 = holz
	weld.C0 = TRAGE_STAMM
	weld.Parent = holz
	stamm.Parent = character -- verschwindet mit der Figur
	halteAxt(player, a, false)

	local b = a.baum
	a.traegt = true
	a.verloren = false
	a.stammLage = nil
	a.aufgehobenSeit = os.clock()
	a.aufgehobenBei = wurzel.Position
	traegtSetzen(player, true)
	Jobs.klang(player, "StammAuf")
	zielHolzplatz(player, a)
	-- War es der Stamm am Stumpf: Der Platz ist frei, der Baum wächst nach
	if b and b.zustand == "Liegt" then
		a.baum = nil
		nachwachsen(b)
	end
end

-- Abgeladene Stämme liegen auf dem untersten freien Platz der Pyramide: 5 unten, darüber 4, 3, 2 und 1.
-- Jeder obere Stamm liegt in der Mulde zwischen zwei unteren (1,6 Studs Abstand, 1,3 höher).
-- Ist die Pyramide voll (15), wird sie nach ABHOL_WARTEN abgeholt und ein neuer Stapel beginnt.
local PLAETZE = {
	Vector3.new(0, 0, -3.2),
	Vector3.new(0, 0, -1.6),
	Vector3.new(0, 0, 0),
	Vector3.new(0, 0, 1.6),
	Vector3.new(0, 0, 3.2),
	Vector3.new(0, 1.3, -2.4),
	Vector3.new(0, 1.3, -0.8),
	Vector3.new(0, 1.3, 0.8),
	Vector3.new(0, 1.3, 2.4),
	Vector3.new(0, 2.6, -1.6),
	Vector3.new(0, 2.6, 0),
	Vector3.new(0, 2.6, 1.6),
	Vector3.new(0, 3.9, -0.8),
	Vector3.new(0, 3.9, 0.8),
	Vector3.new(0, 5.2, 0),
}

local STAPEL_ZIEL = 15 -- so viele eigene Stämme pro Runde bringen den Pyramiden-Bonus (bei 15, 30, 45 …)

-- Lage eines Stapel-Platzes (nil, solange der Holzplatz fehlt)
local function stapelLage(platz: number, drehung: number): CFrame?
	local stelle, pos = ablage, ablagePos
	if not stelle or not pos then
		return nil
	end
	local auflage = stelle:GetAttribute("Auflage")
	local y = if type(auflage) == "number" then auflage else pos.Y - 0.55
	local p = PLAETZE[platz]
	return CFrame.new(pos.X + p.X, y + 0.75 + p.Y, pos.Z + p.Z) * CFrame.Angles(0, math.rad(drehung), 0)
end

-- Der unterste Platz, auf dem kein Stamm liegt (nil = alle belegt)
local function freierPlatz(): number?
	for i = 1, MAX_STAPEL do
		local belegt = false
		for _, e in stapel do
			if e.platz == i then
				belegt = true
				break
			end
		end
		if not belegt then
			return i
		end
	end
	return nil
end

-- Löcher schließen: der Stamm auf dem höchsten Platz rutscht auf das unterste freie Loch darunter.
-- So hängt nie ein Stamm in der Luft, wenn Stämme eines anderen Spielers verschwinden.
local function nachrutschen()
	while true do
		local loch = freierPlatz()
		local oben: StapelStamm? = nil
		for _, e in stapel do
			if not e.weg and e.platz > 0 and (oben == nil or e.platz > (oben :: StapelStamm).platz) then
				oben = e
			end
		end
		if not loch or not oben or oben.platz < loch then
			return
		end
		local lage = stapelLage(loch, oben.drehung)
		if not lage then
			return
		end
		oben.platz = loch
		stammHinlegen(oben.modell, lage)
		oben.modell:SetAttribute("Platz", loch) -- der Client pufft etwas Staub
	end
end

-- Stämme abholen: Attribut Abholen setzen (die Clients spielen den Effekt), nach ABHOL_DAUER löschen.
-- Ihr Platz ist sofort frei (Platz 0): Der nächste Stamm beginnt gleich die neue Pyramide unten.
local function abholen(liste: { StapelStamm })
	local jetzt = Workspace:GetServerTimeNow()
	local los: { StapelStamm } = {}
	for _, e in liste do
		if not e.weg and table.find(stapel, e) then
			e.weg = true
			e.platz = 0
			e.modell:SetAttribute("Abholen", jetzt)
			table.insert(los, e)
		end
	end
	if #los == 0 then
		return
	end
	nachrutschen()
	task.delay(ABHOL_DAUER, function()
		for _, e in los do
			local i = table.find(stapel, e)
			if i then
				table.remove(stapel, i)
			end
			e.modell:Destroy()
			abgeholt += 1
		end
	end)
end

-- Die Pyramide ist voll: alle Stämme darauf nach ABHOL_WARTEN abholen (die Liste wird JETZT festgehalten).
local function pyramideAbholen()
	local liste: { StapelStamm } = {}
	local soll = Workspace:GetServerTimeNow() + ABHOL_WARTEN
	for _, e in stapel do
		if not e.weg and e.platz > 0 and e.abholSoll == nil then
			e.abholSoll = soll
			table.insert(liste, e)
		end
	end
	if #liste > 0 then
		task.delay(ABHOL_WARTEN, abholen, liste)
	end
end

-- Abgeladenen Stamm auf den untersten freien Platz legen. Liefert true, wenn damit die Pyramide fertig ist.
-- Ist die Pyramide gerade voll und wartet aufs Abholen, wird sie sofort abgeholt (der neue Stamm liegt unten).
local function aufDenStapel(player: Player): boolean
	if not ablage or not ablagePos then
		return false
	end
	-- Einträge, deren Modell nicht mehr da ist (Festland neu gebaut), geben ihren Platz frei
	for i = #stapel, 1, -1 do
		if stapel[i].modell.Parent == nil then
			table.remove(stapel, i)
		end
	end
	local platz = freierPlatz()
	if not platz then
		local voll = {}
		for _, e in stapel do
			if e.platz > 0 and not e.weg then
				table.insert(voll, e)
			end
		end
		abholen(voll)
		platz = freierPlatz()
		if not platz then
			return false
		end
	end
	local hier = platz :: number
	stapelZahl += 1
	local drehung = (zufall() - 0.5) * 2
	local lage = stapelLage(hier, drehung)
	if not lage then
		return false
	end
	local m = baueStammModell(lage, player, 0)
	m.Name = "StapelStamm"
	m:SetAttribute("Platz", hier)
	markiere(m, TAG_STAPEL)
	m.Parent = jobOrdner()
	table.insert(stapel, {
		modell = m,
		besitzer = player,
		platz = hier,
		drehung = drehung,
		nr = stapelZahl,
		weg = false,
		zeit = Workspace:GetServerTimeNow(),
		abholSoll = nil,
	})
	if hier == MAX_STAPEL then
		pyramiden += 1
		pyramideAbholen()
		return true
	end
	return false
end

-- Prompt "Stamm abladen" am Holzplatz
local beenden: (Player, string?) -> () -- weiter unten
local function abladen(player: Player)
	local a = auftraege[player]
	if not a then
		return
	end
	if not a.traegt then
		if a.stamm then
			Jobs.meldung(player, "Dein Stamm liegt noch irgendwo herum. Heb ihn zuerst auf!")
		else
			Jobs.meldung(player, "Du trägst gerade keinen Stamm. Hack zuerst einen markierten Baum!")
		end
		Jobs.klang(player, "Nein")
		return
	end
	local pos = ablagePos
	if not pos or not Jobs.lebt(player) or not Jobs.nahGenug(player, pos, wert("MaxAbstand", 12)) then
		return
	end
	-- Schutz vor Tricks: Tragen und der ganze Stamm (Hacken, Fall, Weg) brauchen Zeit
	local jetzt = os.clock()
	local tragen = math.max(wert("MinZeit", 1), ((a.aufgehobenBei - pos).Magnitude - 19) / Jobs.tempoFuer(player))
	local ganz = a.stammHacken
		+ wert("FallDauer", 1.4)
		+ math.max(0, flach(a.stammBasis - pos).Magnitude - 19) / Jobs.tempoFuer(player)
		+ 0.5
	if jetzt - a.aufgehobenSeit < tragen or jetzt - a.stammStart < ganz then
		zuSchnell(player)
		return
	end

	local stamm = a.stamm
	if stamm then
		stamm:Destroy()
	end
	a.stamm = nil
	a.traegt = false
	a.geschafft += 1
	traegtSetzen(player, false)
	aufDenStapel(player)
	-- 15 eigene Stämme in dieser Runde (dann 30, 45 …): Pyramiden-Bonus
	local fertig = a.geschafft % STAPEL_ZIEL == 0

	local lohn = math.max(0, math.floor(wert("LohnProStamm", 20)))
	local bonus = if fertig then math.max(0, math.floor(wert("PyramideBonus", 100))) else 0
	Gruppe.lohn(player, ART, lohn + bonus)
	a.verdient += lohn + bonus
	Jobs.klang(player, "StammAb", math.min(a.geschafft, MAX_STAPEL))
	Jobs.klang(player, "Abgeliefert", lohn + bonus)
	if fertig then
		Jobs.klang(player, "Bonus", bonus)
		Jobs.meldung(
			player,
			string.format(
				"%d Stämme gestapelt! +%d Perlen (davon %d Pyramiden-Bonus)",
				a.geschafft,
				lohn + bonus,
				bonus
			)
		)
	else
		local fehlen = STAPEL_ZIEL - a.geschafft % STAPEL_ZIEL
		Jobs.meldung(
			player,
			string.format("Abgeladen! +%d Perlen (schon %d Stämme, noch %d bis zum Bonus)", lohn, a.geschafft, fehlen)
		)
	end
	halteAxt(player, a, true)
	reserviere(player, a)
end

-- Der Stamm ist weg (im Wasser, zu lange liegen geblieben): der Auftrag geht mit einem neuen Baum weiter
local function stammWeg(player: Player, a: Auftrag, text: string)
	local stamm = a.stamm
	if stamm then
		stamm:Destroy()
	end
	local b = a.baum
	if b and b.zustand == "Liegt" then
		a.baum = nil
		nachwachsen(b)
	end
	a.stamm = nil
	a.stammLage = nil
	a.traegt = false
	a.verloren = false
	traegtSetzen(player, false)
	Jobs.meldung(player, text)
	Jobs.klang(player, "Nein")
	halteAxt(player, a, true)
	reserviere(player, a)
end

-- Beim Umplumpsen rollt der Stamm von der Schulter und liegt neben dem Glibb
local function fallenLassen(player: Player, a: Auftrag)
	local stamm = a.stamm
	if not a.traegt or not stamm then
		return
	end
	-- Gummi-Körper: Manchmal hält der Glibb den Stamm fest
	local chance = Faehigkeiten.halteChance(player)
	if chance > 0 and zufall() < chance then
		Jobs.meldung(player, "Gummi-Griff hält den Stamm!")
		return
	end
	local wurzel = wurzelVon(player)
	local holz = stamm:FindFirstChild("Holz")
	if holz then
		local weld = holz:FindFirstChild("StammWeld")
		if weld then
			weld:Destroy()
		end
	end
	a.traegt = false
	traegtSetzen(player, false)

	-- Wo landet er? Strahl von der Figur nach unten (Figuren und Job-Teile zählen nicht)
	local treffer = nil
	if wurzel then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local filter: { Instance } = { jobOrdner() }
		for _, p in Players:GetPlayers() do
			if p.Character then
				table.insert(filter, p.Character)
			end
		end
		params.FilterDescendantsInstances = filter
		treffer = Workspace:Raycast(wurzel.Position + Vector3.new(0, 3, 0), Vector3.new(0, -25, 0), params)
	end
	local imWasser = treffer ~= nil and treffer.Instance:IsA("Terrain") and treffer.Material == Enum.Material.Water
	if not treffer or imWasser or treffer.Position.Y < -2 then
		a.stamm = stamm -- stammWeg räumt ihn weg
		stammWeg(player, a, "Blubb, der Stamm schwimmt davon. Hack den nächsten Baum!")
		return
	end
	-- Quer zur Blickrichtung hinlegen
	local quer = flach((wurzel :: BasePart).CFrame.RightVector)
	quer = if quer.Magnitude > 0.1 then quer.Unit else Vector3.xAxis
	local lage = CFrame.fromMatrix(treffer.Position + Vector3.new(0, 0.75, 0), quer, Vector3.yAxis)
	stammHinlegen(stamm, lage)
	stamm.Parent = jobOrdner()
	baueGriff(stamm, lage, player, "StammAufhebenPrompt", "Stamm aufheben", function()
		aufheben(player, stamm)
	end)
	a.stammLage = lage
	a.verloren = true
	a.verlorenSeit = os.clock()
	halteAxt(player, a, true)
	Jobs.klang(player, "StammPlumps")
	Jobs.meldung(player, "Plumps! Der Stamm ist dir von der Schulter gerollt.")
	zielStamm(player, a, "Stamm verloren! Heb ihn wieder auf")
end

-- Abschnitt: Beginnen und Beenden ----------------------------------------------------------------

-- Räumt alles auf, was zum Auftrag gehört, und beendet den Job bei Jobs.luau.
-- Jobs.beenden ruft abbrechen NICHT auf, darum muss das Aufräumen hier passieren.
beenden = function(player: Player, meldung: string?)
	-- Die eigenen abgeladenen Stämme verschwinden vom Holzplatz (die anderer Spieler rutschen nach)
	local eigene: { StapelStamm } = {}
	for _, e in stapel do
		if e.besitzer == player and not e.weg then
			table.insert(eigene, e)
		end
	end
	abholen(eigene)
	local a = auftraege[player]
	local frei: { Baum } = {}
	if a then
		auftraege[player] = nil
		if a.axt then
			a.axt:Destroy()
		end
		local character = player.Character
		if character then
			character:SetAttribute("HolzAxt", nil)
		end
		if a.stamm then
			a.stamm:Destroy()
		end
	end
	-- Kein Baum gehört danach noch diesem Spieler
	for _, b in baeume do
		if b.besitzer == player and not b.entfernt then
			if b.zustand == "Reserviert" then
				freigeben(b)
				table.insert(frei, b)
			elseif b.zustand == "Faellt" then
				b.besitzer = nil -- das Landen merkt das und lässt keinen Stamm liegen
			elseif b.zustand == "Liegt" then
				nachwachsen(b)
			else
				b.besitzer = nil
			end
		end
	end
	ausWarteliste(player)
	if player:GetAttribute("HolzTraegt") ~= nil then
		traegtSetzen(player, false)
	end
	if a or Jobs.aktiv(player) == ART then
		Jobs.anzeigeLoeschen(player)
	end
	Jobs.beenden(player, ART)
	if meldung then
		Jobs.meldung(player, meldung)
	end
	for _, b in frei do
		bedieneWarteliste(b)
	end
end

-- Die Uhr ist abgelaufen: Zusammenfassung, Rekord (mit Bonus) und Feierabend
local function zeitUm(player: Player)
	local a = auftraege[player]
	if not a then
		return
	end
	local anzahl, verdient = a.geschafft, a.verdient
	local neu, alt = Werkzeuge.rekord(player, "RekordHolz", anzahl)
	local bonus = 0
	if neu and anzahl > 0 then
		bonus = math.max(0, math.floor(wert("RekordBonus", 25)))
		PlayerData.addPerlen(player, bonus)
	end
	beenden(player, nil)
	Jobs.klang(player, "ZeitUm")
	local text = string.format(
		"Zeit um! %d %s, +%d Perlen.",
		anzahl,
		if anzahl == 1 then "Stamm" else "Stämme",
		verdient + bonus
	)
	if neu and anzahl > 0 then
		Jobs.klang(player, "Bonus", bonus)
		text ..= string.format(" Neuer Rekord (vorher %d)! +%d Rekord-Bonus.", alt, bonus)
	else
		text ..= string.format(" Dein Rekord: %d.", alt)
	end
	Jobs.meldung(player, text)
end

-- Prompt "Axt nehmen" am Hackklotz: der Job beginnt
local function axtNehmen(player: Player, stelle: BasePart)
	if auftraege[player] then
		return
	end
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, wert("MaxAbstand", 12)) then
		return
	end
	if #baeume == 0 or not ablagePos then
		Jobs.meldung(player, "Das Holzfäller-Lager ist noch nicht fertig. Schau gleich nochmal vorbei!")
		Jobs.klang(player, "Nein")
		return
	end
	-- Ein Job pro Spieler (läuft ein anderer, gibt es zuerst eine Warnung)
	if not Jobs.beginnen(player, ART) then
		return
	end
	local a: Auftrag = {
		geschafft = 0,
		verdient = 0,
		baum = nil,
		stamm = nil,
		stammStart = 0,
		stammBasis = Vector3.zero,
		stammHacken = 0,
		stammLage = nil,
		traegt = false,
		verloren = false,
		verlorenSeit = 0,
		aufgehobenSeit = 0,
		aufgehobenBei = Vector3.zero,
		axt = baueAxt(player),
		wartet = false,
	}
	auftraege[player] = a
	halteAxt(player, a, true)
	local character = player.Character
	if character then
		character:SetAttribute("HolzAxt", true)
	end
	Jobs.klang(player, "JobStart")
	local dauer = rundenDauer()
	Jobs.uhrStarten(player, ART, dauer, zeitUm)
	Jobs.meldung(
		player,
		string.format(
			"Holzfäller! Du hast %s: Fäll so viele markierte Bäume wie möglich und bring die Stämme zum Holzplatz.",
			if dauer % 60 == 0
				then string.format("%d Minuten", math.floor(dauer / 60))
				else string.format("%d Sekunden", math.floor(dauer))
		)
	)
	reserviere(player, a)
end

-- Prompt "Axt zurückhängen" am Hackklotz: Feierabend
local function axtZurueck(player: Player, stelle: BasePart)
	if not auftraege[player] then
		return
	end
	if not Jobs.nahGenug(player, stelle.Position, wert("MaxAbstand", 12)) then
		return
	end
	beenden(player, nil)
	Jobs.meldung(player, "Axt zurückgehängt. Feierabend!")
	Jobs.klang(player, "AxtAuf")
end

-- Abschnitt: Stellen finden (das Festland kommt erst nach dem Start) ------------------------------

local function neueAxtStelle(stelle: Instance)
	if not stelle:IsA("BasePart") or stelle:FindFirstChild("AxtNehmenPrompt") then
		return
	end
	if axtStelle and axtStelle.Parent then
		warn("[HolzJob] Zweiter Hackklotz wird nicht benutzt: " .. stelle:GetFullName())
		return
	end
	axtStelle = stelle
	local nehmen = neuerPrompt("AxtNehmenPrompt", "Axt nehmen", "Holzfäller", 0.3, 10)
	Jobs.jobPrompt(nehmen, nil, ART) -- nicht während des Holz-Jobs
	nehmen.Parent = stelle
	nehmen.Triggered:Connect(function(player)
		axtNehmen(player, stelle)
	end)
	local zurueck = neuerPrompt("AxtZurueckPrompt", "Axt zurückhängen", "Holzfäller", 0.5, 10)
	Jobs.jobPrompt(zurueck, ART, nil) -- nur während des Holz-Jobs
	zurueck.Parent = stelle
	zurueck.Triggered:Connect(function(player)
		axtZurueck(player, stelle)
	end)
end

local function neueAblage(stelle: Instance)
	if not stelle:IsA("BasePart") or stelle:FindFirstChild("AbladenPrompt") then
		return
	end
	if ablage and ablage.Parent then
		warn("[HolzJob] Zweiter Holzplatz wird nicht benutzt: " .. stelle:GetFullName())
		return
	end
	ablage = stelle
	ablagePos = stelle.Position
	-- Der Client macht den Prompt ohne Stamm unerreichbar (Holzfaeller.luau, MaxActivationDistance 0)
	local prompt = neuerPrompt("AbladenPrompt", "Stamm abladen", "Holzplatz", 0, 11)
	Jobs.jobPrompt(prompt, ART, nil)
	prompt.Parent = stelle
	prompt.Triggered:Connect(function(player)
		abladen(player)
	end)
	stelle.AncestryChanged:Connect(function()
		if not stelle:IsDescendantOf(game) and ablage == stelle then
			ablage = nil
			ablagePos = nil
		end
	end)
end

-- Baumplatz weg (Festland abgeräumt): Baum, Stumpf und Stamm abräumen, betroffene Aufträge beenden
local function baumplatzWeg(b: Baum)
	if b.entfernt then
		return
	end
	local betroffen = {}
	for player, a in auftraege do
		if a.baum == b or b.besitzer == player then
			table.insert(betroffen, player)
		end
	end
	b.entfernt = true
	b.bauNr += 1
	b.besitzer = nil
	for _, m in { b.modell, b.stumpf } do
		if m then
			m:Destroy()
		end
	end
	b.modell, b.stumpf, b.teile = nil, nil, {}
	local i = table.find(baeume, b)
	if i then
		table.remove(baeume, i)
	end
	for _, player in betroffen do
		beenden(player, "Deine Holzfäller-Arbeit wurde abgebrochen.")
	end
end

-- Fallwinkel aus dem Attribut lesen: "15,285,300,315" -> { 15, 285, 300, 315 } (Kaputtes wird ausgelassen)
local function leseWinkel(text: any): { number }
	local liste = {}
	if type(text) ~= "string" then
		return liste
	end
	for _, stueck in string.split(text, ",") do
		local w = tonumber(stueck)
		if w and w == w and w >= 0 and w < 360 and not table.find(liste, w) then
			table.insert(liste, w)
		end
	end
	return liste
end

local function neuerBaumplatz(marker: Instance)
	if not marker:IsA("BasePart") then
		return
	end
	for _, b in baeume do
		if b.marker == marker then
			return -- schon bekannt
		end
	end
	local basis = marker:GetAttribute("Basis")
	local winkel = leseWinkel(marker:GetAttribute("Fallwinkel"))
	local nr = marker:GetAttribute("Nr")
	if typeof(basis) ~= "Vector3" or basis.X ~= basis.X or basis.Y ~= basis.Y or basis.Z ~= basis.Z then
		warn("[HolzJob] Baumplatz ohne gültige Basis: " .. marker:GetFullName())
		return
	end
	if #winkel == 0 then
		warn("[HolzJob] Baumplatz ohne gültige Fallwinkel: " .. marker:GetFullName())
		return
	end
	local b: Baum = {
		nr = if type(nr) == "number" then nr else #baeume + 1,
		marker = marker,
		basis = basis,
		winkel = winkel,
		modell = nil,
		teile = {},
		stumpf = nil,
		zustand = "Bereit",
		besitzer = nil,
		hiebe = 0,
		letzterHieb = 0,
		hiebeNoetig = 1,
		hiebPause = 0.3,
		reserviertSeit = 0,
		reserviertAb = basis,
		helfer = {},
		fallWinkel = nil,
		liegeCFrame = nil,
		bereitAb = 0,
		bauNr = 0,
		entfernt = false,
	}
	table.insert(baeume, b)
	baueBaum(b, 1)
	marker.AncestryChanged:Connect(function()
		if not marker:IsDescendantOf(game) then
			baumplatzWeg(b)
		end
	end)
	bedieneWarteliste(b)
end

local function beobachte(tag: string, fn: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(teil)
		local ok, fehler = pcall(fn, teil)
		if not ok then
			warn("[HolzJob] " .. tag .. ": " .. tostring(fehler))
		end
	end)
	for _, teil in CollectionService:GetTagged(tag) do
		local ok, fehler = pcall(fn, teil)
		if not ok then
			warn("[HolzJob] " .. tag .. ": " .. tostring(fehler))
		end
	end
end

-- Abschnitt: Figur, Verlassen, Aufpassen ---------------------------------------------------------

local function beiFigur(player: Player, character: Model)
	-- Neue Figur (z. B. nach Tod): der Auftrag ist vorbei
	if auftraege[player] then
		beenden(player, "Deine Holzfäller-Arbeit wurde abgebrochen.")
	end
	character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
		local a = auftraege[player]
		if a and character:GetAttribute("Ragdoll") == true and player.Character == character then
			fallenLassen(player, a)
		end
	end)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.Died:Connect(function()
			if auftraege[player] and (player.Character == character or player.Character == nil) then
				beenden(player, "Deine Holzfäller-Arbeit wurde abgebrochen.")
			end
		end)
	end
end

-- Jede Sekunde: Stämme im Wasser oder zu lange am Boden wegräumen.
-- Spieler ohne lebende Figur überspringen (nie einen Baum für einen toten Spieler reservieren).
local function aufpassen()
	local liegezeit = wert("Liegezeit", 45)
	for player, a in auftraege do
		if not Jobs.lebt(player) then
			continue
		end
		local stamm = a.stamm
		if not stamm then
			continue
		end
		if stamm.Parent == nil then
			stammWeg(player, a, "Blubb, der Stamm schwimmt davon. Hack den nächsten Baum!")
		elseif a.verloren and os.clock() - a.verlorenSeit > liegezeit then
			stammWeg(player, a, "Der Stamm ist weg. Hack den nächsten Baum!")
		end
	end
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function HolzJob.init(w, r, Glibb)
	welt = w
	Jobs.init(r)
	-- Bei Jobs.luau anmelden: wechselt der Spieler zu einem anderen Job, wird alles weggeräumt
	Jobs.registrieren(ART, {
		name = "Holzfäller",
		bei = "als Holzfäller",
		wechsel = "zum Holzfäller",
		abbrechen = function(player: Player)
			beenden(player, nil) -- ohne eigene Meldung: Jobs.luau meldet "Dein Job als Holzfäller ist beendet."
		end,
	})

	beobachte(TAG_ABLAGE, neueAblage)
	beobachte(TAG_BAUMPLATZ, neuerBaumplatz)
	beobachte(TAG_AXTSTELLE, neueAxtStelle)

	-- Axt verbessert, während die Runde läuft: die Axt in der Hand bekommt gleich die neue Farbe
	-- (Hiebe und Pause gelten ab dem nächsten markierten Baum)
	Werkzeuge.beimVerbessern(function(player: Player, art: string)
		local a = auftraege[player]
		if art == "Axt" and a and a.axt then
			faerbeAxt(player, a.axt)
		end
	end)

	Glibb.beimSpawnen(beiFigur)
	Players.PlayerRemoving:Connect(function(player)
		beenden(player, nil)
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			local ok, fehler = pcall(aufpassen)
			if not ok then
				warn("[HolzJob] " .. tostring(fehler))
			end
		end
	end)
end

-- Nur für Tests (nur in Studio, sonst nil). optionen (alle optional):
--   zufall: (() -> number) | false   ersetzt zufall() für Reservierung, Gummi-Wurf und Farben
--                                    (false = zurück auf den echten Zufall; weglassen = unverändert)
--   setzeZustand: { [number]: "Stumpf" }   Baum Nr. -> sofort Stumpf (nur Bereit-Bäume, startet nachwachsen)
--   stapelDazu: { spieler: Player, anzahl: number, zaehlen: boolean? }   legt anzahl Stämme (1 … 15) für spieler
--                                    auf den Stapel (zaehlen = true: zählen für den 15-Stämme-Bonus mit)
--                                                      (wie abladen, ohne Lohn und Bonus)
-- Rückgabe (Kopien, nur lesen):
--   baeume    = { { nr, zustand, besitzer (Player?), hiebe, basis, bereitAb, liegeCFrame } }
--   auftraege = { [Player] = { geschafft, verdient, baumNr, hiebeNoetig, traegt, verloren, wartet } }
--   stapel    = Anzahl Stämme auf dem Holzplatz (auch die, die gerade abgeholt werden),
--   warteliste = Anzahl Wartende
--   stapelListe = { { besitzer = UserId (0 = keiner), platz, weg, nr, zeit, abholSoll } } (älteste zuerst)
--   abgeholt, pyramiden = Zähler seit Serverstart (abgeholte Stämme, fertige Pyramiden)
function HolzJob._test(optionen: { [string]: any }?): { [string]: any }?
	if not RunService:IsStudio() then
		return nil
	end
	if type(optionen) == "table" then
		if type(optionen.zufall) == "function" then
			zufallsQuelle = optionen.zufall
		elseif optionen.zufall == false then
			zufallsQuelle = nil
		end
		if type(optionen.setzeZustand) == "table" then
			for nr, zustand in optionen.setzeZustand do
				for _, b in baeume do
					if b.nr == nr and zustand == "Stumpf" and b.zustand == "Bereit" then
						nachwachsen(b)
					end
				end
			end
		end
		local dazu = optionen.stapelDazu
		if type(dazu) == "table" and typeof(dazu.spieler) == "Instance" and dazu.spieler:IsA("Player") then
			local a = auftraege[dazu.spieler]
			for _ = 1, math.clamp(math.floor(tonumber(dazu.anzahl) or 1), 1, MAX_STAPEL) do
				aufDenStapel(dazu.spieler)
				if dazu.zaehlen == true and a then
					a.geschafft += 1 -- zählt für den Bonus wie ein abgeladener Stamm (ohne Lohn)
				end
			end
		end
	end
	local kopieB = {}
	for _, b in baeume do
		table.insert(kopieB, {
			nr = b.nr,
			zustand = b.zustand,
			besitzer = b.besitzer,
			hiebe = b.hiebe,
			basis = b.basis,
			bereitAb = b.bereitAb,
			liegeCFrame = b.liegeCFrame,
		})
	end
	local kopieA = {}
	for player, a in auftraege do
		kopieA[player] = {
			geschafft = a.geschafft,
			verdient = a.verdient,
			baumNr = if a.baum then a.baum.nr else nil,
			hiebeNoetig = if a.baum then a.baum.hiebeNoetig else nil,
			traegt = a.traegt,
			verloren = a.verloren,
			wartet = a.wartet,
		}
	end
	local liste = {}
	for _, e in stapel do
		table.insert(liste, {
			besitzer = if e.besitzer then e.besitzer.UserId else 0,
			platz = e.platz,
			weg = e.weg,
			nr = e.nr,
			zeit = e.zeit,
			abholSoll = e.abholSoll,
		})
	end
	return {
		baeume = kopieB,
		auftraege = kopieA,
		stapel = #stapel,
		stapelListe = liste,
		abgeholt = abgeholt,
		pyramiden = pyramiden,
		warteliste = #warteliste,
	}
end

return HolzJob
