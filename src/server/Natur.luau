-- Natur der Stadtinsel: Bäume, Büsche, Blumenwiesen, Grasbüschel, Pilze, Felsen, kleine Hügel,
-- Sandwege, Küstenfelsen und ein Badestrand mit Sonnenschirmen, Liegestühlen und Rettungsturm.
--
-- Aufruf (macht WorldBuilder ganz am Ende): Natur.bauen(welt, hindernisse, boden)
--   welt        Folder Workspace.Welt, hier entsteht der Ordner Welt.Natur
--   hindernisse Liste wichtiger Positionen (Vector3). Im Umkreis von ABSTAND_HINDERNIS wächst nichts.
--   boden       Höhe der Inseloberfläche (8)
--
-- Zusätzlich hält das Modul selbst frei: Straßen samt Gehwegen, Marktplatz, Häuser mit Vorgarten,
-- Post, Fischmarkt, Leuchtturm, Autohaus, Wabbel-Werkstatt, Hafen und die drei Ausfahrtstraßen
-- zum Festland (255°, 345°, 165°).
--
-- Wiederverwendung (z. B. fürs Festland): Natur.Arten enthält alle Bau-Funktionen für einzelne
-- Pflanzen, Felsen und Strandmöbel. Jede bekommt (parent, pos, groesse, rng): pos ist der Punkt
-- auf dem Boden (Y = Bodenhöhe), groesse etwa 0.6 bis 1.5, rng ein Random-Objekt.
-- Jede Funktion gibt ein Model zurück. Alles ist verankert und auf der Server-Seite fest.

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Natur = {}

----------------------------------------------------------------------
-- 1. Einstellungen
----------------------------------------------------------------------

local STARTWERT = 4711 -- fester Zufall: die Insel sieht bei jedem Start gleich aus
local TEILE_BUDGET = 2500 -- höchstens so viele Teile baut die Natur auf der Insel
local ABSTAND_HINDERNIS = 22

-- Insel-Maße (siehe WorldBuilder)
local WIESE_RADIUS = 228 -- bis hier Gras, danach Sand
local SAND_RADIUS = 262 -- Oberkante BODEN bis hier, danach Strandstufen
local RING_RADIUS = 150
local RING_HALB = 13 -- Fahrbahn und Gehwege
local PLATZ_FREI = 38
local GERADE_HALB = 12
local GERADE_BIS = 165

-- Ausfahrtstraßen zum Festland (Winkel in Grad), Korridor ±20 Studs ab r = 150
local AUSFAHRTEN = { 255, 345, 165 }
local AUSFAHRT_HALB = 20
local AUSFAHRT_AB = 150

-- Strand mit Sonnenschirmen (muss zwischen den Ausfahrten 255° und 345° bleiben)
local STRAND_VON, STRAND_BIS = 290, 330
local STRAND_R1, STRAND_R2 = 234, 255

-- Fest bekannte Bauten: { x, z, Freiradius }. Häuser kommen unten automatisch dazu.
local FESTE_BEREICHE = {
	{ -60.1, -60.1, 32 }, -- Post (225°, r 85)
	{ -86, 186, 32 }, -- Fischmarkt
	{ 119, 206, 30 }, -- Leuchtturm mit Felssockel
	{ -175.7, 107.8, 46 }, -- Autohaus mit Hof und Abholplatz (Mitte des Hofs, Zonen/Autohaus.luau)
	{ -27, 90, 30 }, -- Wabbel-Werkstatt mit ~18 Studs Rand
	{ 0, 22, 12 }, -- Spawn
}
local HAEUSER_AUSSEN = { 0, 30, 180, 210, 240, 270, 300, 330 } -- r 190
local HAEUSER_INNEN = { 45, 135, 315 } -- r 105

-- Farben (Pastell)
local GRUEN = {
	Color3.fromRGB(140, 206, 124),
	Color3.fromRGB(110, 186, 122),
	Color3.fromRGB(172, 216, 118),
}
local TANNEN_GRUEN = {
	Color3.fromRGB(82, 156, 128),
	Color3.fromRGB(96, 172, 138),
	Color3.fromRGB(116, 186, 146),
}
local BLUETEN = {
	Color3.fromRGB(255, 150, 182),
	Color3.fromRGB(255, 226, 110),
	Color3.fromRGB(250, 250, 255),
	Color3.fromRGB(200, 162, 255),
	Color3.fromRGB(255, 172, 120),
	Color3.fromRGB(140, 196, 255),
}
-- Bonbon-Beeren an Laubbäumen (Stil "Bonbon-Hafen") und Sonnenseite der Kronen
local BEEREN = {
	Color3.fromRGB(255, 77, 106),
	Color3.fromRGB(255, 255, 255),
	Color3.fromRGB(255, 210, 58),
	Color3.fromRGB(255, 143, 208),
}
local SONNEN_GRUEN = Color3.fromRGB(214, 240, 140)
local FRUECHTE = {
	Color3.fromRGB(246, 104, 112), -- Apfel
	Color3.fromRGB(255, 176, 86), -- Orange
	Color3.fromRGB(255, 226, 104), -- Zitrone
}
local FARBE = {
	Stamm = Color3.fromRGB(148, 108, 82),
	StammHell = Color3.fromRGB(176, 134, 100),
	Palmstamm = Color3.fromRGB(198, 162, 116),
	PalmstammDunkel = Color3.fromRGB(170, 134, 96),
	Palmblatt = Color3.fromRGB(122, 196, 112),
	Kokos = Color3.fromRGB(132, 98, 70),
	Stiel = Color3.fromRGB(104, 168, 92),
	Gras = Color3.fromRGB(128, 194, 104),
	GrasHell = Color3.fromRGB(166, 214, 116),
	Duenengras = Color3.fromRGB(206, 210, 132),
	PilzStiel = Color3.fromRGB(250, 244, 228),
	Punkt = Color3.fromRGB(255, 252, 246),
	Fels = Color3.fromRGB(170, 166, 180),
	FelsDunkel = Color3.fromRGB(142, 138, 154),
	FelsWarm = Color3.fromRGB(186, 176, 170),
	Moos = Color3.fromRGB(132, 182, 112),
	Holz = Color3.fromRGB(190, 146, 102),
	HolzDunkel = Color3.fromRGB(128, 94, 70),
	Weiss = Color3.fromRGB(252, 250, 246),
	Sand = Color3.fromRGB(238, 214, 164),
	SandDunkel = Color3.fromRGB(218, 190, 140),
	Rot = Color3.fromRGB(240, 108, 118),
}
local PILZ_HUETE = {
	Color3.fromRGB(240, 106, 116),
	Color3.fromRGB(250, 168, 104),
	Color3.fromRGB(214, 156, 112),
}
local LEUCHT_HUETE = {
	Color3.fromRGB(150, 222, 255),
	Color3.fromRGB(200, 168, 255),
	Color3.fromRGB(170, 255, 214),
}
-- Streifenpaare für Sonnenschirme, Handtücher, Liegestühle
local STREIFEN = {
	{ Color3.fromRGB(255, 150, 170), Color3.fromRGB(255, 250, 244) },
	{ Color3.fromRGB(120, 196, 240), Color3.fromRGB(255, 250, 244) },
	{ Color3.fromRGB(255, 214, 104), Color3.fromRGB(255, 140, 120) },
	{ Color3.fromRGB(170, 228, 180), Color3.fromRGB(196, 168, 250) },
}

----------------------------------------------------------------------
-- 2. Bau-Helfer
----------------------------------------------------------------------

local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- Zylinder liegen sonst entlang X
local teileGebaut = 0 -- Zähler für das Budget
local budgetGrenze = TEILE_BUDGET -- wird in Natur.bauen neu gesetzt

-- Zufallszahl zwischen a und b
local function zw(rng, a: number, b: number): number
	return rng:NextNumber(a, b)
end

-- Zufälliges Element einer Liste
local function wahl(rng, liste)
	return liste[rng:NextInteger(1, #liste)]
end

-- Farbe leicht verändern (Helligkeit), damit nicht alles gleich aussieht
local function variiere(farbe: Color3, rng, staerke: number?): Color3
	local s = staerke or 0.06
	local f = 1 + zw(rng, -s, s)
	return Color3.new(math.clamp(farbe.R * f, 0, 1), math.clamp(farbe.G * f, 0, 1), math.clamp(farbe.B * f, 0, 1))
end

-- Leeres Model (Gruppe) für eine Pflanze
local function modell(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

-- Grund-Teil. o: { form, groesse, cf, farbe, material, kollision, transparenz, schatten, klasse, name }
local function teil(parent: Instance, o): BasePart
	local p: BasePart
	if o.klasse == "Keil" then
		p = Instance.new("WedgePart")
	else
		local pp = Instance.new("Part")
		pp.Shape = o.form or Enum.PartType.Block
		p = pp
	end
	p.Name = o.name or "Teil"
	p.Anchored = true
	p.Size = o.groesse
	p.CFrame = o.cf
	p.Color = o.farbe
	p.Material = o.material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if o.transparenz then
		p.Transparency = o.transparenz
	end
	if o.kollision == false then
		p.CanCollide = false
		p.CanTouch = false
	end
	if o.schatten == false then
		p.CastShadow = false
	end
	p.Parent = parent
	teileGebaut += 1
	return p
end

-- Kugel mit Durchmesser d
local function kugel(parent: Instance, pos: Vector3, d: number, farbe: Color3, material: Enum.Material?, o): BasePart
	o = o or {}
	return teil(parent, {
		form = Enum.PartType.Ball,
		groesse = Vector3.new(d, d, d),
		cf = CFrame.new(pos),
		farbe = farbe,
		material = material,
		kollision = o.kollision,
		schatten = o.schatten,
		name = o.name,
	})
end

-- Stehender Zylinder: Unterkante bei unten.Y, Höhe h, Durchmesser d
local function saeule(
	parent: Instance,
	unten: Vector3,
	h: number,
	d: number,
	farbe: Color3,
	material: Enum.Material?,
	o
): BasePart
	o = o or {}
	return teil(parent, {
		form = Enum.PartType.Cylinder,
		groesse = Vector3.new(h, d, d),
		cf = CFrame.new(unten + Vector3.new(0, h / 2, 0)) * AUFRECHT,
		farbe = farbe,
		material = material,
		kollision = o.kollision,
		schatten = o.schatten,
		name = o.name,
	})
end

-- Zylinder von Punkt a nach Punkt b (Durchmesser d)
local function stab(
	parent: Instance,
	a: Vector3,
	b: Vector3,
	d: number,
	farbe: Color3,
	material: Enum.Material?,
	o
): BasePart
	o = o or {}
	local laenge = (b - a).Magnitude
	local mitte = (a + b) / 2
	local cf
	if laenge < 0.01 then
		cf = CFrame.new(mitte)
		laenge = 0.05
	else
		-- lookAt dreht -Z zum Ziel, die Drehung um Y legt die Zylinderachse (X) auf diese Richtung
		local richtung = (b - a).Unit
		local oben = if math.abs(richtung.Y) > 0.98 then Vector3.new(1, 0, 0) else Vector3.new(0, 1, 0)
		cf = CFrame.lookAt(mitte, mitte + richtung, oben) * CFrame.Angles(0, math.rad(90), 0)
	end
	return teil(parent, {
		form = Enum.PartType.Cylinder,
		groesse = Vector3.new(laenge, d, d),
		cf = cf,
		farbe = farbe,
		material = material,
		kollision = o.kollision,
		schatten = o.schatten,
		name = o.name,
	})
end

-- Ellipsoid (abgeflachte Kugel) über ein SpecialMesh, Kollision als Kasten
local function ellipsoid(
	parent: Instance,
	cf: CFrame,
	groesse: Vector3,
	farbe: Color3,
	material: Enum.Material?,
	o
): BasePart
	o = o or {}
	local p = teil(parent, {
		groesse = groesse,
		cf = cf,
		farbe = farbe,
		material = material,
		kollision = o.kollision,
		schatten = o.schatten,
		name = o.name,
	})
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

-- Eigener Zufall für reine Deko (Beeren, Blüten) aus der Position: so bleibt die Zufallsfolge, mit
-- der die Natur ihre Standorte wählt, unverändert (Wege und Hindernisse bleiben, wo sie geprüft sind).
local function dekoZufall(pos: Vector3): Random
	return Random.new(math.floor(pos.X * 7.3) * 7919 + math.floor(pos.Z * 5.1))
end

-- Zufällige Drehung um die Hochachse
local function drehY(rng): CFrame
	return CFrame.Angles(0, zw(rng, 0, math.pi * 2), 0)
end

----------------------------------------------------------------------
-- 3. Bäume: laubbaum, tanne, palme, obstbaum
----------------------------------------------------------------------

-- Runder Laubbaum: Stamm und 2 bis 3 Laubkugeln, die obere hell wie von der Sonne beschienen, oft mit
-- zwei Bonbon-Beeren (3 bis 7 Teile). Höhe etwa 11 * groesse.
local function laubbaum(parent: Instance, pos: Vector3, groesse: number, rng): Model
	local g = groesse
	local m = modell("Laubbaum", parent)
	local gruen = variiere(wahl(rng, GRUEN), rng, 0.05)
	local stammH = (4.6 + zw(rng, 0, 1.6)) * g
	local kroneD = (8 + zw(rng, 0, 2.6)) * g
	local mitte = pos + Vector3.new(zw(rng, -0.3, 0.3) * g, stammH + kroneD * 0.36, zw(rng, -0.3, 0.3) * g)

	-- Stamm steckt 1 Stud im Boden und reicht bis in die Krone
	saeule(
		m,
		pos - Vector3.new(0, 1, 0),
		stammH + 1 + kroneD * 0.2,
		1.3 * g,
		variiere(FARBE.Stamm, rng),
		Enum.Material.Wood
	)
	if rng:NextNumber() < 0.5 then
		-- Stammfuß
		saeule(m, pos - Vector3.new(0, 0.6, 0), 1.2, 1.9 * g, variiere(FARBE.Stamm, rng), Enum.Material.Wood)
	end

	kugel(m, mitte, kroneD, gruen)
	local a = zw(rng, 0, math.pi * 2)
	local seite = Vector3.new(math.cos(a), 0, math.sin(a))
	kugel(
		m,
		mitte + seite * kroneD * 0.36 - Vector3.new(0, kroneD * 0.16, 0),
		kroneD * 0.68,
		variiere(gruen, rng, 0.08)
	)
	if rng:NextNumber() < 0.65 then
		local b = a + math.pi + zw(rng, -0.7, 0.7)
		local seite2 = Vector3.new(math.cos(b), 0, math.sin(b))
		kugel(
			m,
			mitte + seite2 * kroneD * 0.24 + Vector3.new(0, kroneD * 0.24, 0),
			kroneD * 0.6,
			variiere(gruen:Lerp(SONNEN_GRUEN, 0.35), rng, 0.05)
		)
	end
	local deko = dekoZufall(pos)
	if deko:NextNumber() < 0.5 then
		-- Bonbon-Beeren außen an der Krone
		local farbe = wahl(deko, BEEREN)
		for k = 1, 2 do
			local phi = a + 1.2 + k * 2.3
			local richtung = Vector3.new(math.cos(phi), zw(deko, -0.3, 0.3), math.sin(phi)).Unit
			kugel(m, mitte + richtung * kroneD * 0.49, 0.75 * g, farbe, nil, { kollision = false, schatten = false })
		end
	end
	return m
end

-- Tanne aus gestapelten, nach oben schmaler werdenden Scheiben und einer Spitze (5 bis 6 Teile)
local function tanne(parent: Instance, pos: Vector3, groesse: number, rng): Model
	local g = groesse
	local m = modell("Tanne", parent)
	local gruen = variiere(wahl(rng, TANNEN_GRUEN), rng, 0.05)
	local stufen = if g > 1.15 then 4 else 3
	local D = (9 + zw(rng, 0, 2)) * g
	local dicke = 2.7 * g
	local abstand = 2.35 * g
	local start = 2.6 * g

	saeule(m, pos - Vector3.new(0, 1, 0), start + 1 + dicke, 1.2 * g, variiere(FARBE.Stamm, rng), Enum.Material.Wood)
	local oben = pos.Y
	for i = 0, stufen - 1 do
		local anteil = i / stufen
		local d = D * (1 - anteil * 0.78)
		local y = pos.Y + start + i * abstand
		local farbe = gruen:Lerp(Color3.fromRGB(200, 236, 200), anteil * 0.22)
		saeule(m, Vector3.new(pos.X, y, pos.Z), dicke, d, farbe)
		oben = y + dicke
	end
	kugel(m, Vector3.new(pos.X, oben + 0.35 * g, pos.Z), D * 0.2, gruen:Lerp(Color3.fromRGB(200, 236, 200), 0.25))
	return m
end

-- Palme mit gebogenem Stamm, 6 Wedeln und Kokosnüssen (11 Teile). Höhe etwa 13 * groesse.
local function palme(parent: Instance, pos: Vector3, groesse: number, rng): Model
	local g = groesse
	local m = modell("Palme", parent)
	local neigung = zw(rng, 0, math.pi * 2)
	local seite = Vector3.new(math.cos(neigung), 0, math.sin(neigung))
	local hoehe = (11.5 + zw(rng, 0, 3)) * g
	local stueck = hoehe / 3
	local punkt = pos - Vector3.new(0, 0.8, 0)
	local winkel = zw(rng, 0.05, 0.12)
	for i = 1, 3 do
		local richtung = (Vector3.new(0, 1, 0) * math.cos(winkel) + seite * math.sin(winkel)).Unit
		local ende = punkt + richtung * (stueck + (if i == 1 then 0.8 else 0))
		local farbe = if i % 2 == 0 then FARBE.PalmstammDunkel else FARBE.Palmstamm
		-- Etwas länger, damit die Stücke ohne Lücke ineinander stecken
		stab(m, punkt - richtung * 0.4, ende, (1.6 - i * 0.18) * g, variiere(farbe, rng), Enum.Material.Wood)
		punkt = ende
		winkel += zw(rng, 0.1, 0.18)
	end
	local krone = punkt

	local wedel = 6
	local start = zw(rng, 0, math.pi * 2)
	local blatt = variiere(FARBE.Palmblatt, rng, 0.06)
	for k = 1, wedel do
		local phi = start + (k - 1) * (math.pi * 2 / wedel) + zw(rng, -0.2, 0.2)
		local haengen = zw(rng, 0.3, 0.6)
		local laenge = (7 + zw(rng, -0.6, 1)) * g
		local cf = CFrame.new(krone)
			* CFrame.Angles(0, phi, 0)
			* CFrame.Angles(-haengen, 0, 0)
			* CFrame.new(0, 0, -laenge / 2 + 0.4 * g)
			* CFrame.Angles(0, 0, zw(rng, -0.25, 0.25))
		teil(m, {
			name = "Wedel",
			groesse = Vector3.new(1.7 * g, 0.25 * g, laenge),
			cf = cf,
			farbe = variiere(blatt, rng, 0.05),
			kollision = false,
		})
	end
	for k = 1, 2 do
		local phi = start + k * 2.4
		local versatz = Vector3.new(math.cos(phi), 0, math.sin(phi)) * 0.55 * g
		kugel(
			m,
			krone + versatz - Vector3.new(0, 0.55 * g, 0),
			0.95 * g,
			variiere(FARBE.Kokos, rng),
			nil,
			{ kollision = false }
		)
	end
	return m
end

-- Kleiner Obstbaum mit runder Krone und 4 bunten Früchten (6 Teile)
local function obstbaum(parent: Instance, pos: Vector3, groesse: number, rng, fruchtFarbe: Color3?): Model
	local g = groesse
	local m = modell("Obstbaum", parent)
	local stammH = (3 + zw(rng, 0, 0.8)) * g
	local kroneD = (6.4 + zw(rng, 0, 1.2)) * g
	local mitte = pos + Vector3.new(0, stammH + kroneD * 0.4, 0)
	saeule(
		m,
		pos - Vector3.new(0, 1, 0),
		stammH + 1 + kroneD * 0.2,
		1.05 * g,
		variiere(FARBE.StammHell, rng),
		Enum.Material.Wood
	)
	kugel(m, mitte, kroneD, variiere(GRUEN[1], rng, 0.07))
	local frucht = fruchtFarbe or wahl(rng, FRUECHTE)
	local start = zw(rng, 0, math.pi * 2)
	for k = 1, 4 do
		local phi = start + k * (math.pi * 2 / 4) + zw(rng, -0.4, 0.4)
		local hoch = zw(rng, -0.45, 0.35)
		local richtung = Vector3.new(math.cos(phi), hoch, math.sin(phi)).Unit
		kugel(m, mitte + richtung * kroneD * 0.47, 0.85 * g, variiere(frucht, rng, 0.05), nil, { kollision = false })
	end
	return m
end

----------------------------------------------------------------------
-- 4. Kleine Pflanzen: busch, blumengruppe, grasbueschel, pilz
----------------------------------------------------------------------

-- Busch aus 2 bis 3 Laubkugeln, manchmal mit Blüten (2 bis 5 Teile). Durchmesser etwa 4 * groesse.
local function busch(parent: Instance, pos: Vector3, groesse: number, rng): Model
	local g = groesse
	local m = modell("Busch", parent)
	local gruen = variiere(wahl(rng, GRUEN), rng, 0.08)
	local d = (3.2 + zw(rng, 0, 1)) * g
	local mitte = pos + Vector3.new(0, d * 0.3, 0)
	kugel(m, mitte, d, gruen)
	local a = zw(rng, 0, math.pi * 2)
	local anzahl = rng:NextInteger(1, 2)
	for k = 1, anzahl do
		local phi = a + k * 2.5
		local dk = d * zw(rng, 0.6, 0.75)
		local p = pos + Vector3.new(math.cos(phi) * d * 0.42, dk * 0.28, math.sin(phi) * d * 0.42)
		kugel(m, p, dk, variiere(gruen, rng, 0.07))
	end
	local deko = dekoZufall(pos)
	local mitBlueten = rng:NextNumber() < 0.35
	local r2 = rng
	if not mitBlueten and deko:NextNumber() < 0.4 then
		mitBlueten, r2 = true, deko -- öfter Blüten, ohne die Zufallsfolge der Insel zu ändern
	end
	if mitBlueten then
		local bluete = wahl(r2, BLUETEN)
		for k = 1, 2 do
			local phi = a + k * 2.1 + 0.5
			local richtung = Vector3.new(math.cos(phi), zw(r2, 0.2, 0.7), math.sin(phi)).Unit
			kugel(m, mitte + richtung * d * 0.48, 0.55 * g, bluete, nil, { kollision = false, schatten = false })
		end
	end
	return m
end

-- Gruppe aus 3 bis 4 Blumen (Stängel und Blütenkugel) auf einer Blattrosette (7 bis 9 Teile)
local function blumengruppe(parent: Instance, pos: Vector3, groesse: number, rng, farbe: Color3?): Model
	local g = groesse
	local m = modell("Blumen", parent)
	local f1 = farbe or wahl(rng, BLUETEN)
	local f2 = wahl(rng, BLUETEN)
	ellipsoid(
		m,
		CFrame.new(pos + Vector3.new(0, 0.1, 0)) * drehY(rng),
		Vector3.new(2.6 * g, 0.7 * g, 2.2 * g),
		variiere(FARBE.Stiel, rng, 0.06),
		nil,
		{ kollision = false, schatten = false, name = "Blaetter" }
	)
	local anzahl = rng:NextInteger(3, 4)
	local a = zw(rng, 0, math.pi * 2)
	for k = 1, anzahl do
		local phi = a + k * (math.pi * 2 / anzahl) + zw(rng, -0.3, 0.3)
		local r = zw(rng, 0.3, 1.1) * g
		local fuss = pos + Vector3.new(math.cos(phi) * r, 0, math.sin(phi) * r)
		local h = zw(rng, 1.1, 2.1) * g
		teil(m, {
			name = "Stiel",
			groesse = Vector3.new(0.16 * g, h + 0.2, 0.16 * g),
			cf = CFrame.new(fuss + Vector3.new(0, h / 2 - 0.1, 0))
				* CFrame.Angles(zw(rng, -0.12, 0.12), 0, zw(rng, -0.12, 0.12)),
			farbe = FARBE.Stiel,
			kollision = false,
			schatten = false,
		})
		local bluete = if rng:NextNumber() < 0.7 then f1 else f2
		kugel(m, fuss + Vector3.new(0, h, 0), zw(rng, 0.65, 0.95) * g, variiere(bluete, rng, 0.04), nil, {
			kollision = false,
			schatten = false,
			name = "Bluete",
		})
	end
	return m
end

-- Grasbüschel aus 3 schmalen Keilen (3 Teile). farbe optional (z. B. Dünengras am Strand).
local function grasbueschel(parent: Instance, pos: Vector3, groesse: number, rng, farbe: Color3?): Model
	local g = groesse
	local m = modell("Gras", parent)
	local grund = farbe or (if rng:NextNumber() < 0.5 then FARBE.Gras else FARBE.GrasHell)
	local a = zw(rng, 0, math.pi * 2)
	for k = 1, 3 do
		local h = zw(rng, 1.1, 2) * g
		local tiefe = zw(rng, 0.5, 0.8) * g
		local cf = CFrame.new(pos + Vector3.new(0, h / 2 - 0.15, 0))
			* CFrame.Angles(0, a + k * 2.1, 0)
			* CFrame.Angles(zw(rng, -0.2, 0.1), 0, zw(rng, -0.18, 0.18))
		teil(m, {
			klasse = "Keil",
			name = "Halm",
			groesse = Vector3.new(0.14 * g, h, tiefe),
			cf = cf,
			farbe = variiere(grund, rng, 0.07),
			kollision = false,
			schatten = false,
		})
	end
	return m
end

-- Pilz mit Stiel und flachem Hut, oft mit weißen Punkten (2 bis 4 Teile).
-- leuchtend = true: pastellblauer/-violetter Hut mit Tag "Nachtlicht" (leuchtet nachts, ohne Lichtquelle).
local function pilz(parent: Instance, pos: Vector3, groesse: number, rng, leuchtend: boolean?): Model
	local g = groesse
	local m = modell("Pilz", parent)
	local stielH = zw(rng, 0.8, 1.2) * g
	saeule(
		m,
		pos - Vector3.new(0, 0.2, 0),
		stielH + 0.2,
		0.5 * g,
		FARBE.PilzStiel,
		nil,
		{ kollision = false, schatten = false }
	)
	local hutD = zw(rng, 1.4, 1.9) * g
	local hutMitte = pos + Vector3.new(0, stielH + 0.05 * g, 0)
	local hut = ellipsoid(
		m,
		CFrame.new(hutMitte) * CFrame.Angles(zw(rng, -0.12, 0.12), 0, zw(rng, -0.12, 0.12)),
		Vector3.new(hutD, hutD * 0.55, hutD),
		if leuchtend then wahl(rng, LEUCHT_HUETE) else variiere(wahl(rng, PILZ_HUETE), rng, 0.05),
		Enum.Material.SmoothPlastic,
		{ kollision = false, name = "Hut" }
	)
	if leuchtend then
		CollectionService:AddTag(hut, "Nachtlicht")
	elseif rng:NextNumber() < 0.7 then
		local a = zw(rng, 0, math.pi * 2)
		for k = 1, 2 do
			local phi = a + k * 2.6
			local p = hutMitte + Vector3.new(math.cos(phi) * hutD * 0.24, hutD * 0.22, math.sin(phi) * hutD * 0.24)
			kugel(m, p, 0.3 * g, FARBE.Punkt, nil, { kollision = false, schatten = false, name = "Punkt" })
		end
	end
	return m
end

----------------------------------------------------------------------
-- 5. Steine: fels, kiesel
----------------------------------------------------------------------

-- Fels: großer Stein (Kasten leicht gekippt oder Kugel), ein kleiner daneben, manchmal Moos (2 bis 3 Teile).
-- Durchmesser etwa 4 * groesse. Steckt zu gut einem Drittel im Boden.
local function fels(parent: Instance, pos: Vector3, groesse: number, rng, mitMoos: boolean?): Model
	local g = groesse
	local m = modell("Fels", parent)
	local farbe = variiere(wahl(rng, { FARBE.Fels, FARBE.FelsDunkel, FARBE.FelsWarm }), rng, 0.05)
	local material = if rng:NextNumber() < 0.5 then Enum.Material.Rock else Enum.Material.Slate
	local hoehe
	if rng:NextNumber() < 0.6 then
		local s = Vector3.new(zw(rng, 3.4, 4.6), zw(rng, 2.2, 3.2), zw(rng, 2.8, 3.8)) * g
		hoehe = s.Y * 0.32
		teil(m, {
			name = "Stein",
			groesse = s,
			cf = CFrame.new(pos + Vector3.new(0, hoehe, 0))
				* drehY(rng)
				* CFrame.Angles(zw(rng, -0.3, 0.3), 0, zw(rng, -0.3, 0.3)),
			farbe = farbe,
			material = material,
		})
		hoehe = s.Y * 0.82
	else
		local d = zw(rng, 3.4, 4.4) * g
		kugel(m, pos + Vector3.new(0, d * 0.16, 0), d, farbe, Enum.Material.Rock, { name = "Stein" })
		hoehe = d * 0.66
	end
	-- kleiner Begleitstein
	local a = zw(rng, 0, math.pi * 2)
	local k = zw(rng, 1.2, 1.8) * g
	local p = pos + Vector3.new(math.cos(a) * 2.5 * g, k * 0.2, math.sin(a) * 2.5 * g)
	teil(m, {
		name = "Stein",
		groesse = Vector3.new(k * 1.2, k, k),
		cf = CFrame.new(p) * drehY(rng) * CFrame.Angles(zw(rng, -0.35, 0.35), 0, zw(rng, -0.35, 0.35)),
		farbe = variiere(farbe, rng, 0.06),
		material = material,
	})
	if mitMoos then
		ellipsoid(
			m,
			CFrame.new(pos + Vector3.new(0, hoehe - 0.15 * g, 0)) * drehY(rng),
			Vector3.new(2.6 * g, 0.7 * g, 2.2 * g),
			variiere(FARBE.Moos, rng, 0.06),
			Enum.Material.Grass,
			{ kollision = false, schatten = false, name = "Moos" }
		)
	end
	return m
end

-- Einzelner kleiner Stein (1 Teil)
local function kiesel(parent: Instance, pos: Vector3, groesse: number, rng): BasePart
	local g = groesse
	local s = Vector3.new(zw(rng, 0.8, 1.4), zw(rng, 0.5, 0.8), zw(rng, 0.7, 1.2)) * g
	return teil(parent, {
		name = "Kiesel",
		groesse = s,
		cf = CFrame.new(pos + Vector3.new(0, s.Y * 0.2, 0))
			* drehY(rng)
			* CFrame.Angles(zw(rng, -0.2, 0.2), 0, zw(rng, -0.2, 0.2)),
		farbe = variiere(wahl(rng, { FARBE.Fels, FARBE.FelsWarm, FARBE.Weiss }), rng, 0.05),
		material = Enum.Material.Slate,
		kollision = false,
		schatten = false,
	})
end

----------------------------------------------------------------------
-- 6. Strand: sonnenschirm, handtuch, liegestuhl, sandburg, muschel, surfbrett, rettungsturm, ...
----------------------------------------------------------------------
-- Diese Funktionen bekommen ein CFrame auf dem Boden: Position = Bodenpunkt, -Z = Blickrichtung.

-- Gestreifter Sonnenschirm: Stange und vier ineinander liegende Ringe (6 Teile)
local function sonnenschirm(parent: Instance, pos: Vector3, groesse: number, rng, farben): Model
	local g = groesse
	local m = modell("Sonnenschirm", parent)
	local f = farben or wahl(rng, STREIFEN)
	local hoehe = 7.2 * g
	local kipp = CFrame.Angles(zw(rng, -0.12, 0.12), 0, zw(rng, -0.12, 0.12))
	local spitze = (CFrame.new(pos) * kipp * CFrame.new(0, hoehe, 0)).Position
	stab(m, pos - Vector3.new(0, 1.2, 0), spitze + (spitze - pos).Unit * 1.1 * g, 0.32 * g, FARBE.Weiss)
	local dach = CFrame.new(spitze) * kipp
	local ringe = { 8.4, 6.4, 4.4, 2.4 }
	for i, d in ringe do
		teil(m, {
			form = Enum.PartType.Cylinder,
			name = "Schirm",
			groesse = Vector3.new(0.4 * g, d * g, d * g),
			cf = dach * CFrame.new(0, (i - 1) * 0.34 * g, 0) * AUFRECHT,
			farbe = f[(i - 1) % 2 + 1],
			material = Enum.Material.Fabric,
			kollision = i == 1,
		})
	end
	kugel(m, (dach * CFrame.new(0, 1.3 * g, 0)).Position, 0.6 * g, f[1], nil, { kollision = false })
	return m
end

-- Handtuch mit zwei Streifen (3 Teile)
local function handtuch(parent: Instance, cf: CFrame, rng, farben): Model
	local m = modell("Handtuch", parent)
	local f = farben or wahl(rng, STREIFEN)
	teil(m, {
		name = "Tuch",
		groesse = Vector3.new(3.2, 0.2, 6),
		cf = cf * CFrame.new(0, 0.04, 0),
		farbe = f[1],
		material = Enum.Material.Fabric,
		kollision = false,
	})
	for _, z in { -2.1, 2.1 } do
		teil(m, {
			name = "Streifen",
			groesse = Vector3.new(3.22, 0.22, 0.55),
			cf = cf * CFrame.new(0, 0.05, z),
			farbe = f[2],
			material = Enum.Material.Fabric,
			kollision = false,
		})
	end
	return m
end

-- Liegestuhl aus Holzgestell und Stoffbespannung, Fußende zeigt nach -Z (6 Teile)
local function liegestuhl(parent: Instance, cf: CFrame, rng, farben): Model
	local m = modell("Liegestuhl", parent)
	local f = farben or wahl(rng, STREIFEN)
	local lehne = math.rad(52)
	local fuss = math.rad(24)
	-- Sitzfläche
	teil(m, {
		name = "Sitz",
		groesse = Vector3.new(2.6, 0.22, 3.4),
		cf = cf * CFrame.new(0, 1.25, 0.2),
		farbe = f[1],
		material = Enum.Material.Fabric,
	})
	-- Lehne (Gelenk am hinteren Ende der Sitzfläche)
	local lehneCf = cf * CFrame.new(0, 1.25, 1.85) * CFrame.Angles(-lehne, 0, 0) * CFrame.new(0, 0, 1.6)
	teil(m, {
		name = "Lehne",
		groesse = Vector3.new(2.6, 0.22, 3.2),
		cf = lehneCf,
		farbe = f[1],
		material = Enum.Material.Fabric,
	})
	teil(m, {
		name = "Streifen",
		groesse = Vector3.new(2.62, 0.24, 0.6),
		cf = lehneCf * CFrame.new(0, 0, 0.6),
		farbe = f[2],
		material = Enum.Material.Fabric,
		kollision = false,
	})
	-- Fußteil schräg nach unten
	teil(m, {
		name = "Fussteil",
		groesse = Vector3.new(2.6, 0.22, 1.6),
		cf = cf * CFrame.new(0, 1.25, -1.5) * CFrame.Angles(-fuss, 0, 0) * CFrame.new(0, 0, -0.8),
		farbe = f[1],
		material = Enum.Material.Fabric,
	})
	-- Beine
	for _, z in { -1.2, 1.7 } do
		teil(m, {
			name = "Gestell",
			groesse = Vector3.new(2.8, 1.25, 0.28),
			cf = cf * CFrame.new(0, 0.53, z),
			farbe = FARBE.Holz,
			material = Enum.Material.Wood,
		})
	end
	return m
end

-- Sandburg mit Ecktürmen, Bergfried, Fähnchen und Eimer (10 Teile)
local function sandburg(parent: Instance, cf: CFrame, rng): Model
	local m = modell("Sandburg", parent)
	local sand = FARBE.Sand
	local dunkel = FARBE.SandDunkel
	teil(m, {
		name = "Sockel",
		groesse = Vector3.new(5, 1.2, 5),
		cf = cf * CFrame.new(0, 0.35, 0),
		farbe = dunkel,
		material = Enum.Material.Sand,
	})
	for _, ecke in { { -2.3, -2.3 }, { 2.3, -2.3 }, { -2.3, 2.3 }, { 2.3, 2.3 } } do
		local unten = (cf * CFrame.new(ecke[1], 0.5, ecke[2])).Position
		saeule(m, unten, 2.2, 1.4, sand, Enum.Material.Sand)
	end
	teil(m, {
		name = "Bergfried",
		groesse = Vector3.new(2.6, 2.4, 2.6),
		cf = cf * CFrame.new(0, 2.1, 0),
		farbe = sand,
		material = Enum.Material.Sand,
	})
	saeule(m, (cf * CFrame.new(0, 3.3, 0)).Position, 1.3, 1.5, dunkel, Enum.Material.Sand)
	local fahneUnten = (cf * CFrame.new(0, 4.5, 0)).Position
	stab(m, fahneUnten, fahneUnten + Vector3.new(0, 2, 0), 0.12, FARBE.Holz, nil, { kollision = false })
	teil(m, {
		name = "Faehnchen",
		groesse = Vector3.new(0.08, 0.6, 0.9),
		cf = CFrame.new(fahneUnten + Vector3.new(0, 1.65, 0)) * (cf - cf.Position) * CFrame.new(0, 0, 0.45),
		farbe = FARBE.Rot,
		kollision = false,
	})
	-- Eimer daneben
	local eimer = (cf * CFrame.new(3.8, -0.1, -1.4)).Position
	saeule(m, eimer, 1.1, 1.1, wahl(rng, STREIFEN)[1], nil, { kollision = false })
	return m
end

-- Muschel: flache Schale in Pastell (1 Teil)
local function muschel(parent: Instance, pos: Vector3, groesse: number, rng): BasePart
	local g = groesse
	local farbe = wahl(rng, {
		Color3.fromRGB(255, 206, 214),
		Color3.fromRGB(255, 236, 222),
		Color3.fromRGB(250, 214, 180),
		Color3.fromRGB(232, 214, 250),
	})
	return ellipsoid(
		parent,
		CFrame.new(pos + Vector3.new(0, 0.08 * g, 0)) * drehY(rng) * CFrame.Angles(zw(rng, -0.15, 0.15), 0, 0),
		Vector3.new(1.1 * g, 0.4 * g, 0.9 * g),
		farbe,
		nil,
		{ kollision = false, schatten = false, name = "Muschel" }
	)
end

-- Surfbrett, schräg in den Sand gesteckt (2 Teile)
local function surfbrett(parent: Instance, cf: CFrame, rng, farben): Model
	local m = modell("Surfbrett", parent)
	local f = farben or wahl(rng, STREIFEN)
	local brettCf = cf * CFrame.Angles(zw(rng, 0.08, 0.16), 0, zw(rng, -0.06, 0.06)) * CFrame.new(0, 2.9, 0)
	ellipsoid(m, brettCf, Vector3.new(1.8, 7, 0.36), f[2], nil, { name = "Brett" })
	teil(m, {
		name = "Streifen",
		groesse = Vector3.new(0.3, 6, 0.38),
		cf = brettCf,
		farbe = f[1],
		kollision = false,
	})
	return m
end

-- Volleyballnetz mit Ball (5 Teile). Netz quer zu -Z.
local function volleyballnetz(parent: Instance, cf: CFrame, rng): Model
	local m = modell("Volleyballnetz", parent)
	for _, x in { -7, 7 } do
		local unten = (cf * CFrame.new(x, -1, 0)).Position
		saeule(m, unten, 7.4, 0.36, FARBE.Weiss)
	end
	teil(m, {
		name = "Netz",
		groesse = Vector3.new(14, 2.2, 0.08),
		cf = cf * CFrame.new(0, 4.7, 0),
		farbe = FARBE.Weiss,
		transparenz = 0.45,
		kollision = false,
		schatten = false,
	})
	teil(m, {
		name = "Band",
		groesse = Vector3.new(14, 0.25, 0.14),
		cf = cf * CFrame.new(0, 5.85, 0),
		farbe = FARBE.Weiss,
		kollision = false,
	})
	kugel(
		m,
		(cf * CFrame.new(zw(rng, -4, 4), 0.62, -4.5)).Position,
		1.4,
		wahl(rng, STREIFEN)[1],
		nil,
		{ name = "Ball" }
	)
	return m
end

-- Rettungsturm auf Holzbeinen: Plattform, Häuschen, Geländer, Kletter-Leiter, Rettungsring, Fahne
-- (20 Teile). -Z zeigt aufs Meer.
local function rettungsturm(parent: Instance, cf: CFrame, rng): Model
	local m = modell("Rettungsturm", parent)
	local koralle = Color3.fromRGB(246, 128, 128)
	local function p(x: number, y: number, z: number): Vector3
		return (cf * CFrame.new(x, y, z)).Position
	end
	-- Beine und Streben
	for _, e in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		stab(m, p(e[1] * 3.1, -0.8, e[2] * 3.1), p(e[1] * 2.7, 7.1, e[2] * 2.7), 0.55, FARBE.Holz, Enum.Material.Wood)
	end
	for _, x in { -2.85, 2.85 } do
		stab(m, p(x, 0.8, -2.9), p(x, 6.6, 2.9), 0.35, FARBE.HolzDunkel, Enum.Material.Wood)
	end
	-- Plattform (Oberkante 7,5)
	teil(m, {
		name = "Plattform",
		groesse = Vector3.new(7, 0.5, 7),
		cf = cf * CFrame.new(0, 7.25, 0),
		farbe = FARBE.Holz,
		material = Enum.Material.WoodPlanks,
	})
	-- Häuschen
	teil(
		m,
		{ name = "Haeuschen", groesse = Vector3.new(4.6, 4, 4), cf = cf * CFrame.new(0, 9.5, 1.2), farbe = FARBE.Weiss }
	)
	teil(m, {
		name = "Band",
		groesse = Vector3.new(4.7, 0.7, 4.1),
		cf = cf * CFrame.new(0, 10.7, 1.2),
		farbe = koralle,
		kollision = false,
	})
	teil(m, {
		name = "Fenster",
		groesse = Vector3.new(3.4, 1.3, 0.15),
		cf = cf * CFrame.new(0, 9.6, -0.86),
		farbe = Color3.fromRGB(170, 218, 240),
		material = Enum.Material.Glass,
		transparenz = 0.2,
		kollision = false,
	})
	teil(
		m,
		{ name = "Dach", groesse = Vector3.new(5.6, 0.45, 5.2), cf = cf * CFrame.new(0, 11.72, 1.2), farbe = koralle }
	)
	-- Geländer vorne und links (rechts ist der Aufstieg)
	teil(m, {
		name = "Gelaender",
		groesse = Vector3.new(7, 0.25, 0.25),
		cf = cf * CFrame.new(0, 8.9, -3.38),
		farbe = FARBE.Weiss,
	})
	teil(m, {
		name = "Gelaender",
		groesse = Vector3.new(0.25, 0.25, 7),
		cf = cf * CFrame.new(-3.38, 8.9, 0),
		farbe = FARBE.Weiss,
	})
	for _, x in { -3.38, 3.38 } do
		teil(m, {
			name = "Pfosten",
			groesse = Vector3.new(0.25, 1.4, 0.25),
			cf = cf * CFrame.new(x, 8.2, -3.38),
			farbe = FARBE.Weiss,
		})
	end
	-- Leiter zum Hochklettern (TrussPart ist in Roblox kletterbar)
	local leiter = Instance.new("TrussPart")
	leiter.Name = "Leiter"
	leiter.Anchored = true
	leiter.Size = Vector3.new(2, 8, 2)
	leiter.CFrame = cf * CFrame.new(4.5, 3.6, -1.8)
	leiter.Color = FARBE.Weiss
	leiter.Material = Enum.Material.SmoothPlastic
	leiter.Parent = m
	teileGebaut += 1
	-- Rettungsring an der Seitenwand (Zylinderachse = X = Wandnormale)
	teil(m, {
		form = Enum.PartType.Cylinder,
		name = "Rettungsring",
		groesse = Vector3.new(0.3, 1.8, 1.8),
		cf = cf * CFrame.new(-2.42, 9.3, 1.2),
		farbe = koralle,
		kollision = false,
	})
	teil(m, {
		form = Enum.PartType.Cylinder,
		name = "RingInnen",
		groesse = Vector3.new(0.34, 0.85, 0.85),
		cf = cf * CFrame.new(-2.42, 9.3, 1.2),
		farbe = FARBE.Weiss,
		kollision = false,
	})
	-- Fahne auf dem Dach
	stab(m, p(1.9, 11.9, 2.9), p(1.9, 15.2, 2.9), 0.16, FARBE.Weiss, nil, { kollision = false })
	teil(m, {
		name = "Fahne",
		groesse = Vector3.new(0.08, 1.1, 1.8),
		cf = cf * CFrame.new(1.9, 14.55, 2.0),
		farbe = Color3.fromRGB(255, 214, 104),
		kollision = false,
	})
	return m
end

----------------------------------------------------------------------
-- 7. Freiflächen: wo darf etwas stehen?
----------------------------------------------------------------------

local hindernisListe: { Vector3 } = {} -- von WorldBuilder
local festeBereiche = {} -- { x, z, r }: Bauten, die das Modul selbst kennt
local belegt = {} -- { x, z, r, rBoden }: schon gesetzte Natur (r = Platzbedarf, rBoden = am Boden)
local huegel = {} -- { x, z, rBasis, hoehe }
local wege = {} -- { ax, az, bx, bz, halb }: Sandwege

local function punktAusWinkel(grad: number, r: number): (number, number)
	local w = math.rad(grad)
	return math.cos(w) * r, math.sin(w) * r
end

local function abstandZurStrecke(px: number, pz: number, ax: number, az: number, bx: number, bz: number): number
	local dx, dz = bx - ax, bz - az
	local laenge2 = dx * dx + dz * dz
	local t = 0
	if laenge2 > 0 then
		t = math.clamp(((px - ax) * dx + (pz - az) * dz) / laenge2, 0, 1)
	end
	local qx, qz = ax + dx * t - px, az + dz * t - pz
	return math.sqrt(qx * qx + qz * qz)
end

-- Liegt (x, z) mit Sicherheitsrand auf Straße, Gehweg, Platz, Hafen oder einer Ausfahrt?
local function aufVerkehrsflaeche(x: number, z: number, rand: number): boolean
	local r = math.sqrt(x * x + z * z)
	if r < PLATZ_FREI + rand then
		return true
	end
	if math.abs(r - RING_RADIUS) < RING_HALB + rand then
		return true
	end
	if r < GERADE_BIS + rand and (math.abs(x) < GERADE_HALB + rand or math.abs(z) < GERADE_HALB + rand) then
		return true
	end
	-- +Z-Straße bis zum Hafen
	if z > 0 and z < 245 + rand and math.abs(x) < GERADE_HALB + rand then
		return true
	end
	-- Hafen
	if math.abs(x) < 45 + rand and z > 225 - rand then
		return true
	end
	-- Ausfahrtstraßen zum Festland
	for _, grad in AUSFAHRTEN do
		local w = math.rad(grad)
		local c, s = math.cos(w), math.sin(w)
		local laengs = x * c + z * s
		local quer = math.abs(-x * s + z * c)
		if laengs > AUSFAHRT_AB - rand and quer < AUSFAHRT_HALB + rand then
			return true
		end
	end
	return false
end

-- Liegt (x, z) im Badestrand (dort nur Strandmöbel, Palmen und Dünengras)?
local function imStrand(x: number, z: number, rand: number): boolean
	local r = math.sqrt(x * x + z * z)
	if r < STRAND_R1 - 4 - rand then
		return false
	end
	local grad = math.deg(math.atan2(z, x)) % 360
	return grad > STRAND_VON - 3 and grad < STRAND_BIS + 3
end

-- Darf an (x, z) etwas mit Radius rand stehen?
-- o: { huegelOk = true (Hügel ignorieren), hindernisAbstand = Zahl (statt ABSTAND_HINDERNIS), strandOk = true,
--      randStrasse = Zahl (Abstand zu Straßen/Strand, z. B. Kronenradius) }
local function istFrei(x: number, z: number, rand: number, o): boolean
	o = o or {}
	local r = math.sqrt(x * x + z * z)
	if r + math.min(rand, 2) > SAND_RADIUS - 5 then
		return false
	end
	-- Baumkronen ragen weiter als der Stamm: für Straßen und Strand zählt ihre Reichweite
	local randOben = o.randStrasse or rand
	if aufVerkehrsflaeche(x, z, randOben) then
		return false
	end
	if not o.strandOk and imStrand(x, z, randOben) then
		return false
	end
	local hAbstand = o.hindernisAbstand or (ABSTAND_HINDERNIS + rand * 0.5)
	for _, h in hindernisListe do
		local dx, dz = h.X - x, h.Z - z
		if dx * dx + dz * dz < hAbstand * hAbstand then
			return false
		end
	end
	for _, b in festeBereiche do
		local dx, dz = b[1] - x, b[2] - z
		local grenze = b[3] + rand
		if dx * dx + dz * dz < grenze * grenze then
			return false
		end
	end
	for _, w in wege do
		if abstandZurStrecke(x, z, w[1], w[2], w[3], w[4]) < w[5] + rand then
			return false
		end
	end
	if not o.huegelOk then
		for _, hg in huegel do
			local dx, dz = hg[1] - x, hg[2] - z
			local grenze = hg[3] + rand + 1
			if dx * dx + dz * dz < grenze * grenze then
				return false
			end
		end
	end
	local klein = rand < 1.5
	for _, b in belegt do
		local dx, dz = b[1] - x, b[2] - z
		local grenze = (if klein then b[4] else b[3]) + rand
		if dx * dx + dz * dz < grenze * grenze then
			return false
		end
	end
	return true
end

local function belege(x: number, z: number, r: number, rBoden: number?)
	table.insert(belegt, { x, z, r, rBoden or r })
end

-- Feste Bereiche einmal aufbauen (Häuser mit Vorgarten und Weg zum Gehweg)
local function festeBereicheAnlegen()
	festeBereiche = {}
	for _, b in FESTE_BEREICHE do
		table.insert(festeBereiche, { b[1], b[2], b[3] })
	end
	for _, grad in HAEUSER_AUSSEN do
		local x, z = punktAusWinkel(grad, 190)
		table.insert(festeBereiche, { x, z, 25 })
		x, z = punktAusWinkel(grad, 172)
		table.insert(festeBereiche, { x, z, 17 })
	end
	for _, grad in HAEUSER_INNEN do
		local x, z = punktAusWinkel(grad, 105)
		table.insert(festeBereiche, { x, z, 25 })
		x, z = punktAusWinkel(grad, 89)
		table.insert(festeBereiche, { x, z, 17 })
	end
end

----------------------------------------------------------------------
-- 8. Gelände-Details (Terrain): Hügel, Sandwege, Küstenfelsen
----------------------------------------------------------------------

-- Sandwege durch die Wiese (Punkte in X/Z). Die Terrain-Zellen sind 4 Studs groß, der Weg ersetzt nur
-- die oberste Schicht (Y 4 bis 8) durch Sand, die Höhe bleibt gleich.
local SANDWEGE = {
	-- vom Gehweg am Ring zum Badestrand
	{ { 164, 315, "w" }, { 200, 313, "w" }, { 233, 314, "w" } },
	-- Waldweg im Wäldchen beim Leuchtturm (Winkel 33° bis 58°)
	{ { 164, 41, "w" }, { 186, 46, "w" }, { 206, 43, "w" }, { 222, 47, "w" } },
	-- Parkweg zwischen +X-Straße und -Z-Straße
	{ { 40, -14 }, { 52, -40 }, { 38, -76 }, { 14, -96 } },
}
local WEG_BREITE = 5

local function wegPunkt(p): (number, number)
	if p[3] == "w" then
		return punktAusWinkel(p[2], p[1])
	end
	return p[1], p[2]
end

local function baueSandwege(terrain: Terrain, boden: number)
	for _, weg in SANDWEGE do
		for i = 1, #weg - 1 do
			local ax, az = wegPunkt(weg[i])
			local bx, bz = wegPunkt(weg[i + 1])
			table.insert(wege, { ax, az, bx, bz, WEG_BREITE / 2 + 0.5 })
			local a = Vector3.new(ax, boden - 2, az)
			local b = Vector3.new(bx, boden - 2, bz)
			local laenge = (b - a).Magnitude
			if laenge > 0.5 then
				local cf = CFrame.lookAt((a + b) / 2, b)
				-- 2 Studs länger, damit die Stücke an den Knicken ineinander übergehen
				terrain:FillBlock(cf, Vector3.new(WEG_BREITE, 4, laenge + 2), Enum.Material.Sand)
			end
		end
	end
end

-- Kleine Hügel: Kugelkappe aus Gras, Mitte der Kugel unter dem Boden. Nur wo nichts steht.
local function baueHuegel(terrain: Terrain, boden: number, rng)
	local plaetze = {
		{ 20, 130, 35, 110 }, -- Wiese innen (Winkel von, bis, Radius von, bis)
		{ 280, 350, 45, 120 },
		{ 160, 260, 45, 125 },
		{ 30, 60, 170, 222 },
		{ 180, 340, 214, 224 },
	}
	local gesetzt = 0
	for versuch = 1, 200 do
		if gesetzt >= 7 then
			break
		end
		local z = plaetze[(versuch - 1) % #plaetze + 1]
		local hoehe = zw(rng, 2.2, 3.2)
		local R = zw(rng, 14, 18)
		local basis = math.sqrt(R * R - (R - hoehe) * (R - hoehe))
		local x, zz = punktAusWinkel(zw(rng, z[1], z[2]), math.sqrt(zw(rng, z[3] * z[3], z[4] * z[4])))
		local r = math.sqrt(x * x + zz * zz)
		-- Hügel bleiben ganz auf der Wiese und haben viel Abstand zu Wegen und Bauten
		if r + basis < WIESE_RADIUS - 3 and istFrei(x, zz, basis + 5) then
			terrain:FillBall(Vector3.new(x, boden + hoehe - R, zz), R, Enum.Material.Grass)
			table.insert(huegel, { x, zz, basis, hoehe })
			gesetzt += 1
		end
	end
end

-- Felsen an der Küste (Terrain Rock/Basalt), halb im Wasser, nicht vor Strand, Hafen, Leuchtturm, Ausfahrten
local function baueKuestenfelsen(terrain: Terrain, rng)
	local leuchtX, leuchtZ = 119, 206
	local gesetzt = 0
	local grad = zw(rng, 0, 20)
	while grad < 360 do
		local r = zw(rng, 267, 279)
		local x, z = punktAusWinkel(grad, r)
		local imBadestrand = grad > STRAND_VON - 6 and grad < STRAND_BIS + 6
		local amHafen = math.abs(x) < 80 and z > 190
		local dl = math.sqrt((x - leuchtX) ^ 2 + (z - leuchtZ) ^ 2)
		if not imBadestrand and not amHafen and dl > 40 and not aufVerkehrsflaeche(x, z, 10) then
			local groesse = zw(rng, 4, 6.5)
			local material = if rng:NextNumber() < 0.55 then Enum.Material.Rock else Enum.Material.Basalt
			terrain:FillBall(Vector3.new(x, zw(rng, 1.5, 3), z), groesse, material)
			local anzahl = rng:NextInteger(1, 2)
			for _ = 1, anzahl do
				local w = zw(rng, 0, math.pi * 2)
				local d = groesse * zw(rng, 0.7, 1.1)
				local px, pz = x + math.cos(w) * d, z + math.sin(w) * d
				if math.sqrt(px * px + pz * pz) > 265 and not aufVerkehrsflaeche(px, pz, 8) then
					terrain:FillBall(Vector3.new(px, zw(rng, 0, 2), pz), groesse * zw(rng, 0.45, 0.7), material)
				end
			end
			gesetzt += 1
		end
		grad += zw(rng, 18, 30)
	end
	return gesetzt
end

----------------------------------------------------------------------
-- 9. Verteilung auf der Insel
----------------------------------------------------------------------

-- Bereiche als { Winkel von, Winkel bis, Radius von, Radius bis } (Grad, Studs)
local ZONE_INNEN = { 0, 360, 42, 133 }
local ZONE_AUSSEN = { 0, 360, 166, 225 }
local ZONE_WALD = { 33, 58, 165, 226 }
local ZONE_SUEDWEST = { 115, 147, 166, 225 } -- zwischen Fischmarkt und Autohaus
local ZONE_SAND = { 0, 360, 232, 254 }

-- Setzt bis zu `anzahl` Dinge zufällig in die Zonen. bau(pos) baut eines, rand = Platzbedarf.
-- teile = geschätzte Teile pro Stück (für das Budget). Gibt die gesetzten Positionen zurück.
local function streue(rng, boden: number, o): { Vector3 }
	local liste = {}
	local versuche = o.versuche or o.anzahl * 30
	for _ = 1, versuche do
		if #liste >= o.anzahl or teileGebaut + (o.teile or 4) > budgetGrenze then
			break
		end
		local zone = wahl(rng, o.zonen)
		local r = math.sqrt(zw(rng, zone[3] * zone[3], zone[4] * zone[4])) -- gleichmäßig über die Fläche
		local x, z = punktAusWinkel(zw(rng, zone[1], zone[2]), r)
		if istFrei(x, z, o.rand, o.frei) then
			local pos = Vector3.new(x, boden, z)
			o.bau(pos)
			belege(x, z, o.rand, o.randBoden)
			table.insert(liste, pos)
		end
	end
	return liste
end

-- Badestrand: Rettungsturm, Sonnenschirme mit Handtuch und Liegestuhl, Sandburg, Volleyball,
-- Surfbretter, Palmen, Muscheln, Dünengras
local function baueStrand(ordner: Instance, boden: number, rng)
	local strand = Instance.new("Folder")
	strand.Name = "Strand"
	strand.Parent = ordner
	local frei = { strandOk = true, hindernisAbstand = 8 }

	-- CFrame am Boden, -Z zeigt aufs Meer, X entlang der Küste
	local function ort(grad: number, r: number): CFrame
		local x, z = punktAusWinkel(grad, r)
		local pos = Vector3.new(x, boden, z)
		return CFrame.lookAt(pos, Vector3.new(x * 2, boden, z * 2))
	end
	local function frage(cf: CFrame, rand: number): boolean
		return istFrei(cf.Position.X, cf.Position.Z, rand, frei)
	end
	local function merke(cf: CFrame, rand: number, rBoden: number?)
		belege(cf.Position.X, cf.Position.Z, rand, rBoden)
	end

	-- Rettungsturm in der Mitte
	local turm = ort(310, 248)
	if frage(turm, 6) then
		rettungsturm(strand, turm, rng)
		merke(turm, 6.5, 4.6)
		for _, z in { 0.9, 3.1 } do
			local brett = turm * CFrame.new(-5.3, 0, z)
			if frage(brett, 0.5) then
				surfbrett(strand, brett * CFrame.Angles(0, math.rad(90), 0), rng)
			end
		end
	end

	-- Liegeplätze: Schirm, daneben Handtuch oder Liegestuhl
	local plaetze = { { 294, 242 }, { 301, 240 }, { 320, 241 }, { 327, 243 } }
	for i, pl in plaetze do
		local cf = ort(pl[1], pl[2])
		local farben = STREIFEN[(i - 1) % #STREIFEN + 1]
		if frage(cf, 5) then
			sonnenschirm(strand, cf.Position, zw(rng, 0.95, 1.08), rng, farben)
			merke(cf, 6.5)
			local links = cf * CFrame.new(-2.6, 0, 1.2) * CFrame.Angles(0, zw(rng, -0.2, 0.2), 0)
			local rechts = cf * CFrame.new(2.8, 0, 0.8) * CFrame.Angles(0, zw(rng, -0.2, 0.2), 0)
			if i % 2 == 1 then
				handtuch(strand, links, rng, farben)
				liegestuhl(strand, rechts, rng, STREIFEN[i % #STREIFEN + 1])
			else
				liegestuhl(strand, links, rng, farben)
				handtuch(strand, rechts, rng, STREIFEN[i % #STREIFEN + 1])
			end
		end
	end

	-- Sandburg und Volleyballnetz
	local burg = ort(305.5, 237.5) * CFrame.Angles(0, zw(rng, -0.4, 0.4), 0)
	if frage(burg, 4.5) then
		sandburg(strand, burg, rng)
		merke(burg, 4.5)
	end
	local netz = ort(316.5, 243) * CFrame.Angles(0, math.rad(90), 0)
	if frage(netz, 7.5) then
		volleyballnetz(strand, netz, rng)
		merke(netz, 8)
	end

	-- Palmen am Strandrand
	for _, pl in { { 289, 236 }, { 297.5, 251 }, { 312, 236 }, { 323.5, 251 }, { 331, 237 } } do
		local cf = ort(pl[1], pl[2])
		if frage(cf, 2.5) then
			palme(strand, cf.Position, zw(rng, 0.9, 1.15), rng)
			merke(cf, 3, 1.5)
		end
	end

	-- Muscheln und Kiesel
	local muschelZone = { { STRAND_VON, STRAND_BIS, STRAND_R1, STRAND_R2 + 2 } }
	streue(rng, boden, {
		anzahl = 16,
		zonen = muschelZone,
		rand = 0.7,
		teile = 1,
		frei = frei,
		bau = function(pos)
			if rng:NextNumber() < 0.75 then
				muschel(strand, pos, zw(rng, 0.8, 1.3), rng)
			else
				kiesel(strand, pos, zw(rng, 0.8, 1.2), rng)
			end
		end,
	})
	-- Dünengras am oberen Strandrand
	streue(rng, boden, {
		anzahl = 14,
		zonen = { { STRAND_VON - 2, STRAND_BIS + 2, 230, 236 } },
		rand = 1,
		teile = 3,
		frei = frei,
		bau = function(pos)
			grasbueschel(strand, pos, zw(rng, 1, 1.4), rng, FARBE.Duenengras)
		end,
	})
end

----------------------------------------------------------------------
-- Bäume, Büsche, Blumen, Pilze, Gras, Felsen auf Wiese und Sand
local function baueVegetation(ordner: Instance, boden: number, rng)
	local function unterordner(name: string): Folder
		local f = Instance.new("Folder")
		f.Name = name
		f.Parent = ordner
		return f
	end
	local baeume = unterordner("Baeume")
	local pflanzen = unterordner("Pflanzen")
	local steine = unterordner("Steine")

	-- Ein Baum auf jedem Hügel (Stamm steckt tief genug, falls das Terrain etwas flacher wird)
	for i, hg in huegel do
		local pos = Vector3.new(hg[1], boden + hg[4] - 0.8, hg[2])
		if i % 3 == 0 then
			tanne(baeume, pos, zw(rng, 1.1, 1.35), rng)
		else
			laubbaum(baeume, pos, zw(rng, 1.15, 1.4), rng)
		end
	end

	-- Obstgarten zwischen +X- und +Z-Straße (Winkel 20°): 3 x 3 Bäume in Reihen, jede Reihe eine Fruchtsorte
	do
		local w = math.rad(20)
		local mx, mz = punktAusWinkel(20, 84)
		local rx, rz = math.cos(w), math.sin(w)
		local tx, tz = -rz, rx
		for reihe = -1, 1 do
			for spalte = -1, 1 do
				local x = mx + rx * reihe * 12 + tx * spalte * 11 + zw(rng, -1, 1)
				local z = mz + rz * reihe * 12 + tz * spalte * 11 + zw(rng, -1, 1)
				if istFrei(x, z, 4, { randStrasse = 6 }) then
					obstbaum(baeume, Vector3.new(x, boden, z), zw(rng, 0.95, 1.15), rng, FRUECHTE[reihe + 2])
					belege(x, z, 4.5, 1.4)
				end
			end
		end
	end

	-- Wäldchen zwischen Haus bei 30° und Leuchtturm: Tannen und Laubbäume gemischt
	local waldBaeume = {}
	local function merkeWald(liste)
		for _, p in liste do
			table.insert(waldBaeume, p)
		end
	end
	merkeWald(streue(rng, boden, {
		anzahl = 13,
		zonen = { ZONE_WALD },
		rand = 4.4,
		randBoden = 1.5,
		teile = 6,
		frei = { randStrasse = 8 },
		bau = function(pos)
			tanne(baeume, pos, zw(rng, 0.9, 1.4), rng)
		end,
	}))
	merkeWald(streue(rng, boden, {
		anzahl = 9,
		zonen = { ZONE_WALD },
		rand = 4.8,
		randBoden = 1.5,
		teile = 5,
		frei = { randStrasse = 9 },
		bau = function(pos)
			laubbaum(baeume, pos, zw(rng, 0.9, 1.3), rng)
		end,
	}))

	-- Laubbäume überall auf der Wiese
	streue(rng, boden, {
		anzahl = 56,
		zonen = { ZONE_INNEN, ZONE_INNEN, ZONE_AUSSEN, ZONE_AUSSEN, ZONE_SUEDWEST },
		rand = 5,
		randBoden = 1.6,
		teile = 5,
		frei = { randStrasse = 9 },
		bau = function(pos)
			laubbaum(baeume, pos, zw(rng, 0.8, 1.3), rng)
		end,
	})
	-- Tannengruppen hinter den Häusern (180° bis 345°) und im Post-Viertel
	merkeWald(streue(rng, boden, {
		anzahl = 20,
		zonen = { { 180, 345, 200, 226 }, { 190, 265, 45, 130 } },
		rand = 4.2,
		randBoden = 1.5,
		teile = 6,
		frei = { randStrasse = 7.5 },
		bau = function(pos)
			tanne(baeume, pos, zw(rng, 0.85, 1.3), rng)
		end,
	}))
	-- Palmen auf dem Sand rund um die Insel
	streue(rng, boden, {
		anzahl = 12,
		zonen = { ZONE_SAND },
		rand = 3,
		randBoden = 1.4,
		teile = 11,
		frei = { randStrasse = 8 },
		bau = function(pos)
			palme(baeume, pos, zw(rng, 0.85, 1.15), rng)
		end,
	})

	-- Pilze unter den Waldbäumen, manche leuchten nachts
	for _, baum in waldBaeume do
		if rng:NextNumber() < 0.45 and teileGebaut + 12 <= budgetGrenze then
			local anzahl = rng:NextInteger(2, 3)
			local leuchtend = rng:NextNumber() < 0.35
			local a = zw(rng, 0, math.pi * 2)
			for k = 1, anzahl do
				local phi = a + k * zw(rng, 0.5, 0.9)
				local d = zw(rng, 2.4, 4)
				local x, z = baum.X + math.cos(phi) * d, baum.Z + math.sin(phi) * d
				if istFrei(x, z, 0.6) then
					pilz(pflanzen, Vector3.new(x, boden, z), zw(rng, 0.75, 1.2), rng, leuchtend)
					belege(x, z, 0.8)
				end
			end
		end
	end

	-- Büsche
	streue(rng, boden, {
		anzahl = 70,
		zonen = { ZONE_INNEN, ZONE_AUSSEN, ZONE_WALD },
		rand = 2.4,
		teile = 5,
		frei = { randStrasse = 4.5 },
		bau = function(pos)
			busch(pflanzen, pos, zw(rng, 0.8, 1.25), rng)
		end,
	})

	-- Felsen: im Wald mit Moos, sonst auf Wiese und Sand.
	-- Der Begleitstein liegt bis etwa 4 * Größe von der Mitte weg: so viel Abstand zu Straßen und Ausfahrten.
	local felsFrei = { randStrasse = 5.5 }
	streue(rng, boden, {
		anzahl = 8,
		zonen = { ZONE_WALD },
		rand = 3,
		teile = 3,
		frei = felsFrei,
		bau = function(pos)
			fels(steine, pos, zw(rng, 0.8, 1.3), rng, true)
		end,
	})
	streue(rng, boden, {
		anzahl = 8,
		zonen = { ZONE_AUSSEN, ZONE_INNEN },
		rand = 3,
		teile = 3,
		frei = felsFrei,
		bau = function(pos)
			fels(steine, pos, zw(rng, 0.7, 1.1), rng, rng:NextNumber() < 0.3)
		end,
	})
	streue(rng, boden, {
		anzahl = 9,
		zonen = { ZONE_SAND },
		rand = 3,
		teile = 3,
		frei = felsFrei,
		bau = function(pos)
			fels(steine, pos, zw(rng, 0.8, 1.4), rng, false)
		end,
	})

	-- Blumenwiesen: Gruppen von Blumen rund um einen Mittelpunkt
	streue(rng, boden, {
		anzahl = 22,
		zonen = { ZONE_INNEN, ZONE_INNEN, ZONE_AUSSEN },
		rand = 5,
		randBoden = 0.5,
		teile = 36,
		bau = function(pos)
			local farbe = wahl(rng, BLUETEN)
			local anzahl = rng:NextInteger(3, 5)
			for _ = 1, anzahl do
				local phi = zw(rng, 0, math.pi * 2)
				local d = zw(rng, 0, 4.5)
				local x, z = pos.X + math.cos(phi) * d, pos.Z + math.sin(phi) * d
				if istFrei(x, z, 1.1) then
					blumengruppe(pflanzen, Vector3.new(x, boden, z), zw(rng, 0.85, 1.2), rng, farbe)
					belege(x, z, 1.3)
				end
			end
		end,
	})

	-- Einzelne Pilze auf der Wiese
	streue(rng, boden, {
		anzahl = 10,
		zonen = { ZONE_AUSSEN, ZONE_INNEN },
		rand = 0.8,
		teile = 4,
		bau = function(pos)
			pilz(pflanzen, pos, zw(rng, 0.8, 1.1), rng, false)
		end,
	})

	-- Grasbüschel überall auf der Wiese
	streue(rng, boden, {
		anzahl = 170,
		zonen = { ZONE_INNEN, ZONE_AUSSEN, ZONE_WALD },
		rand = 1,
		teile = 3,
		bau = function(pos)
			grasbueschel(pflanzen, pos, zw(rng, 0.8, 1.3), rng)
		end,
	})
	-- Dünengras und Kiesel auf dem Sand
	streue(rng, boden, {
		anzahl = 24,
		zonen = { ZONE_SAND },
		rand = 1,
		teile = 3,
		bau = function(pos)
			grasbueschel(pflanzen, pos, zw(rng, 1, 1.4), rng, FARBE.Duenengras)
		end,
	})
	streue(rng, boden, {
		anzahl = 14,
		zonen = { ZONE_SAND },
		rand = 0.8,
		teile = 1,
		bau = function(pos)
			kiesel(steine, pos, zw(rng, 0.8, 1.4), rng)
		end,
	})
end

----------------------------------------------------------------------
-- 10. Öffentliche Schnittstelle
----------------------------------------------------------------------

-- Bau-Funktionen zum Wiederverwenden (z. B. für das Festland)
Natur.Arten = {
	laubbaum = laubbaum,
	tanne = tanne,
	palme = palme,
	obstbaum = obstbaum,
	busch = busch,
	blumengruppe = blumengruppe,
	grasbueschel = grasbueschel,
	pilz = pilz,
	fels = fels,
	kiesel = kiesel,
	sonnenschirm = sonnenschirm,
	handtuch = handtuch,
	liegestuhl = liegestuhl,
	sandburg = sandburg,
	muschel = muschel,
	surfbrett = surfbrett,
	volleyballnetz = volleyballnetz,
	rettungsturm = rettungsturm,
}

-- Zahl der bisher von diesem Modul gebauten Teile (für Budget-Prüfungen anderer Module)
function Natur.teileGebaut(): number
	return teileGebaut
end

function Natur.bauen(welt: Folder, hindernisse: { Vector3 }, boden: number)
	local bodenHoehe = if type(boden) == "number" then boden else 8
	hindernisListe = {}
	if type(hindernisse) == "table" then
		for _, h in hindernisse do
			if typeof(h) == "Vector3" then
				table.insert(hindernisListe, h)
			end
		end
	end
	belegt = {}
	huegel = {}
	wege = {}
	festeBereicheAnlegen()

	local alt = welt:FindFirstChild("Natur")
	if alt then
		alt:Destroy()
	end
	local ordner = Instance.new("Folder")
	ordner.Name = "Natur"
	ordner.Parent = welt

	local rng = Random.new(STARTWERT)
	local terrain = Workspace.Terrain
	local start = teileGebaut
	budgetGrenze = teileGebaut + TEILE_BUDGET

	-- Jeder Schritt einzeln geschützt: ein Fehler stoppt nicht die ganze Natur
	local function schritt(name: string, fn: () -> ())
		local ok, fehler = pcall(fn)
		if not ok then
			warn("[Natur] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
		end
	end
	schritt("Sandwege", function()
		baueSandwege(terrain, bodenHoehe)
	end)
	schritt("Hügel", function()
		baueHuegel(terrain, bodenHoehe, rng)
	end)
	schritt("Küstenfelsen", function()
		baueKuestenfelsen(terrain, rng)
	end)
	schritt("Strand", function()
		baueStrand(ordner, bodenHoehe, rng)
	end)
	schritt("Vegetation", function()
		baueVegetation(ordner, bodenHoehe, rng)
	end)
	print(string.format("[Natur] %d Teile gebaut", teileGebaut - start))
	return ordner
end

----------------------------------------------------------------------
-- 11. Festland und Inseln: Natur.festland(ordner, hindernisse)
----------------------------------------------------------------------
-- Pflanzt Wälder, Wiesen, Alleen, Strände, Bergkiefern, Schneetannen, Vulkanfelsen und die Bäume
-- der Inseln. Grundlage ist der gemeinsame Bauplan Weltkarte (Höhe, Bodenart, Zonen, Straßen).
--
-- Ablauf:
--   1. Standorte suchen (nichts bauen): Alleen an einigen Straßen, Blumen am Wegrand, dann ein
--      Raster über das ganze Festland (mit Zufallsversatz), danach die drei Inseln und die fernen
--      Hintergrund-Inseln. Jeder Standort bekommt eine Art, eine Größe und eine Wichtigkeit.
--   2. Budget: Sind es zu viele Teile, fallen zuerst Kleinigkeiten weg (Gras, Blumen, Steinchen).
--   3. Bauen, nahe der Stadt zuerst, alle ~300 Teile eine kurze Pause (task.wait).
--
-- Alles steht in eigenen Unterordnern (eine Gegend = ein Ordner) im Ordner "NaturFestland".
-- Der ganze Abschnitt steht in einem do-Block, damit seine Hilfsfunktionen lokal bleiben.

do
	------------------------------------------------------------------
	-- 11.1 Einstellungen und Farben
	------------------------------------------------------------------

	local F_STARTWERT = 90210 -- fester Zufall: das Festland sieht bei jedem Start gleich aus
	local F_BUDGET = 9000 -- höchstens so viele Teile (harte Grenze)
	local F_ZIEL = 8600 -- so viele Teile werden bei der Auswahl angepeilt (Reserve für Ausreißer)
	local F_RASTER = 9 -- Rasterweite der Standortsuche in Studs (mit Zufallsversatz)
	local F_PAUSE = 300 -- nach so vielen Teilen eine kurze Pause (task.wait)
	local KNOTEN_FREI = 24 -- um Kreuzungen und Brückenköpfe (Wegweiser, Schilder) bleibt es frei
	local BRUECKE_FREI = 14 -- zusätzlicher Abstand zu Brücken (Pylone, Pfeiler, Geländer)

	-- Gegenden mit Häusern: dort nur locker am Rand (die Zonen bringen eigene Gärten mit)
	local BEWOHNT = { Wackelhausen = true, WabbelWerke = true, Beerenhof = true, Perlenbucht = true }

	-- Alleen: an diesen Straßen stehen Baumreihen auf beiden Seiten.
	-- von/bis = Anteil der Straßenlänge, abstand = Baumabstand, seite = Abstand vom Fahrbahnrand.
	local ALLEEN = {
		{ id = "BirkenZufahrt", art = "birke", abstand = 19, seite = 5.5, von = 0.08, bis = 1 },
		{ id = "HausenerStrasse", art = "laubbaum", abstand = 23, seite = 8.5, von = 0.12, bis = 1 },
		{ id = "Hofstrasse", art = "obstbaum", abstand = 17, seite = 5.5, von = 0.15, bis = 1 },
		{ id = "Werkstrasse", art = "pappel", abstand = 15, seite = 5, von = 0.1, bis = 1 },
		{ id = "Strandstrasse", art = "palme", abstand = 21, seite = 10, von = 0.4, bis = 1 },
		{ id = "Vulkanstrasse", art = "tanne", abstand = 26, seite = 7.5, von = 0.03, bis = 0.16 },
	}

	-- Grüntöne im Wald (etwas kräftiger als auf der Insel, damit der Wald Tiefe bekommt)
	local WALD_GRUEN = {
		Color3.fromRGB(122, 192, 118),
		Color3.fromRGB(100, 172, 112),
		Color3.fromRGB(150, 206, 112),
		Color3.fromRGB(134, 198, 142),
		Color3.fromRGB(168, 214, 122),
		Color3.fromRGB(112, 182, 132),
	}
	local BIRKEN_GRUEN = {
		Color3.fromRGB(190, 224, 128),
		Color3.fromRGB(172, 216, 122),
		Color3.fromRGB(204, 228, 140),
	}
	local BLUETEN_KRONE = {
		Color3.fromRGB(255, 196, 214), -- Kirschblüte
		Color3.fromRGB(255, 228, 238), -- fast weiß
		Color3.fromRGB(232, 198, 255), -- Flieder
	}
	local RIESENPILZ_HUETE = {
		Color3.fromRGB(242, 112, 126),
		Color3.fromRGB(255, 164, 112),
		Color3.fromRGB(246, 128, 160),
	}
	local LEUCHT_RIESENPILZ = {
		Color3.fromRGB(150, 214, 255),
		Color3.fromRGB(196, 166, 255),
		Color3.fromRGB(150, 240, 210),
	}
	local F = {
		Birke = Color3.fromRGB(244, 240, 232),
		BirkeMal = Color3.fromRGB(96, 92, 100),
		StammDunkel = Color3.fromRGB(122, 90, 70),
		Farn = Color3.fromRGB(108, 178, 108),
		FarnHell = Color3.fromRGB(138, 198, 112),
		Kiefer = Color3.fromRGB(84, 150, 116),
		KieferHell = Color3.fromRGB(104, 166, 124),
		Schnee = Color3.fromRGB(250, 252, 255),
		SchneeSchatten = Color3.fromRGB(226, 236, 250),
		Lamellen = Color3.fromRGB(250, 228, 214),
		Schnitt = Color3.fromRGB(230, 198, 150),
		Treibholz = Color3.fromRGB(222, 210, 190),
		Trocken = Color3.fromRGB(158, 126, 96),
		TrockenLaub = Color3.fromRGB(196, 190, 132),
		Karamell = Color3.fromRGB(214, 160, 104),
		KaramellDunkel = Color3.fromRGB(190, 134, 88),
		KaramellHell = Color3.fromRGB(234, 186, 128),
		Kuestenfels = Color3.fromRGB(160, 156, 172),
	}

	------------------------------------------------------------------
	-- 11.2 Hilfen: Boden, Kollision, Platz-Raster
	------------------------------------------------------------------

	local WK = nil -- die Weltkarte, wird in Natur.festland geladen

	-- Steigung des Bodens (Höhenänderung pro Stud) und ihre Richtung bergauf (gx, gz)
	local function steigungBei(x: number, z: number): (number, number, number)
		local gx = (WK.hoehe(x + 3, z) - WK.hoehe(x - 3, z)) / 6
		local gz = (WK.hoehe(x, z + 3) - WK.hoehe(x, z - 3)) / 6
		return math.sqrt(gx * gx + gz * gz), gx, gz
	end

	-- Tiefster Bodenpunkt unter einer runden Grundfläche (Mitte und 6 Punkte auf dem Rand)
	local function bodenMin(x: number, z: number, r: number): number
		local h = WK.hoehe(x, z)
		if r > 0.2 then
			for i = 0, 5 do
				local a = i * math.pi / 3 + 0.3
				h = math.min(h, WK.hoehe(x + math.cos(a) * r, z + math.sin(a) * r))
			end
		end
		return h
	end

	-- Teile aus Natur.Arten: nur Stämme und große Steine bleiben fest, alles andere (Kronen, Blätter,
	-- Blüten, kleine Steine) wird durchlässig. Sehr kleine Teile werfen keinen Schatten.
	local function nurStammFest(inst: Instance)
		local liste = if inst:IsA("BasePart") then { inst } else inst:GetDescendants()
		for _, p in liste do
			if p:IsA("BasePart") then
				local s = p.Size
				local gross = math.max(s.X, s.Y, s.Z)
				local fest = false
				if p.Material == Enum.Material.Wood then
					fest = math.min(s.Y, s.Z) >= 0.8
				elseif p.Material == Enum.Material.Rock or p.Material == Enum.Material.Slate then
					fest = gross >= 3
				end
				if not fest then
					p.CanCollide = false
					p.CanTouch = false
				end
				if gross < 1.2 then
					p.CastShadow = false
				end
			end
		end
	end

	-- Platz-Raster: schon vergebene Standorte (Kreis x, z, r) für Mindestabstände
	local PLATZ_ZELLE = 16
	local PLATZ_MAX_R = 9 -- größter Radius, der eingetragen wird
	local platzRaster = {}
	local function platzSchluessel(cx: number, cz: number): number
		return (cx + 2000) * 4096 + (cz + 2000)
	end
	local function platzFrei(x: number, z: number, r: number): boolean
		local reichweite = math.ceil((r + PLATZ_MAX_R) / PLATZ_ZELLE)
		local cx0, cz0 = math.floor(x / PLATZ_ZELLE), math.floor(z / PLATZ_ZELLE)
		for cx = cx0 - reichweite, cx0 + reichweite do
			for cz = cz0 - reichweite, cz0 + reichweite do
				local liste = platzRaster[platzSchluessel(cx, cz)]
				if liste then
					for _, e in liste do
						local dx, dz = e.x - x, e.z - z
						local mind = e.r + r
						if dx * dx + dz * dz < mind * mind then
							return false
						end
					end
				end
			end
		end
		return true
	end
	local function platzBelegen(x: number, z: number, r: number)
		local s = platzSchluessel(math.floor(x / PLATZ_ZELLE), math.floor(z / PLATZ_ZELLE))
		local liste = platzRaster[s]
		if not liste then
			liste = {}
			platzRaster[s] = liste
		end
		table.insert(liste, { x = x, z = z, r = math.min(r, PLATZ_MAX_R) })
	end

	-- Hindernis-Raster: Kreise, in denen nichts wachsen soll (Zonen, Laternen, Schilder)
	local HIND_ZELLE = 32
	local HIND_RAND = 14 -- größter Zusatzabstand, mit dem abgefragt wird (reicht für Kronen bis Größe 1,6)
	local hindRaster = {}
	local hindAnzahl = 0
	-- klein = true: Kleinteil am Fahrbahnrand (Leitpfosten usw.), dort zählt nur die Reichweite der
	-- tief hängenden Teile, nicht die der Krone
	local function hindernisEintragen(x: number, z: number, r: number, klein: boolean?)
		hindAnzahl += 1
		local e = { x = x, z = z, r = r, klein = klein }
		local w = r + HIND_RAND
		for cx = math.floor((x - w) / HIND_ZELLE), math.floor((x + w) / HIND_ZELLE) do
			for cz = math.floor((z - w) / HIND_ZELLE), math.floor((z + w) / HIND_ZELLE) do
				local s = platzSchluessel(cx, cz)
				local liste = hindRaster[s]
				if not liste then
					liste = {}
					hindRaster[s] = liste
				end
				table.insert(liste, e)
			end
		end
	end
	-- true, wenn (x, z) näher als r + rand an einem Hindernis liegt (bei Kleinteilen r + randKlein)
	local function amHindernis(x: number, z: number, rand: number, randKlein: number?): boolean
		local liste = hindRaster[platzSchluessel(math.floor(x / HIND_ZELLE), math.floor(z / HIND_ZELLE))]
		if not liste then
			return false
		end
		local w = math.min(rand, HIND_RAND)
		local wKlein = math.min(randKlein or rand, HIND_RAND)
		for _, e in liste do
			local dx, dz = e.x - x, e.z - z
			local mind = e.r + (if e.klein then wKlein else w)
			if dx * dx + dz * dz < mind * mind then
				return true
			end
		end
		return false
	end

	-- Knoten (Kreuzungen, Brückenköpfe, Straßenenden): dort stehen Wegweiser und Schilder
	local knotenListe = {}
	local function amKnoten(x: number, z: number, rand: number): boolean
		for _, k in knotenListe do
			local dx, dz = k.x - x, k.z - z
			local mind = KNOTEN_FREI + rand
			if dx * dx + dz * dz < mind * mind then
				return true
			end
		end
		return false
	end

	-- Halbe Breite einer Straße samt Gehweg
	local function strassenHalb(strasse): number
		return strasse.breite / 2 + (if strasse.gehweg then WK.STRASSE.gehwegBreite else 0)
	end

	-- Bauflächen aller Zonen (dort baut die Zone selbst; auch Kronen sollen nicht hineinragen)
	local alleBauflaechen = {}
	local function bauflaechenAbstand(x: number, z: number): number
		local best = math.huge
		for _, f in alleBauflaechen do
			local dx = math.max(f.x0 - x, 0, x - f.x1)
			local dz = math.max(f.z0 - z, 0, z - f.z1)
			best = math.min(best, math.sqrt(dx * dx + dz * dz))
		end
		return best
	end

	-- Gemeinsame Prüfung für jeden Standort: Weltkarte frei, kein Hindernis, keine Kreuzung,
	-- nicht zu nah an einer Brücke, nicht auf dem Vulkankrater und Platz frei.
	-- rand = Abstand zu Straßenrand/Bach/Baufläche, r = eigener Platzbedarf (Mindestabstand),
	-- randKrone = Abstand zu Hindernissen und Bauflächen (Kronen ragen weiter als der Stamm),
	-- randUnten = Abstand der tief hängenden Teile zu Kleinteilen am Fahrbahnrand
	local function standortOk(
		x: number,
		z: number,
		rand: number,
		r: number,
		randKrone: number?,
		randUnten: number?
	): boolean
		if not WK.istFrei(x, z, rand) then
			return false
		end
		local rk = math.max(randKrone or rand, rand)
		if amHindernis(x, z, rk, randUnten) or amKnoten(x, z, rand) then
			return false
		end
		if rk > rand and bauflaechenAbstand(x, z) < rk then
			return false
		end
		local strasse, d = WK.naechsteStrasse(x, z, 30)
		if strasse and strasse.art == "Bruecke" and d < strassenHalb(strasse) + rand + BRUECKE_FREI then
			return false
		end
		local V = WK.Vulkan
		local dvx, dvz = x - V.x, z - V.z
		if dvx * dvx + dvz * dvz < (V.rRand + 28) ^ 2 then
			return false -- Krater, Kraterrand mit Aussichtsplattform und Treppe
		end
		local ende = V.strassenEnde
		if ende and (x - ende.X) ^ 2 + (z - ende.Z) ^ 2 < 60 * 60 then
			return false -- Wendeplatz am Ende der Vulkanstraße
		end
		return platzFrei(x, z, r)
	end

	------------------------------------------------------------------
	-- 11.3 Neue Arten fürs Festland
	------------------------------------------------------------------
	-- Wie bei Natur.Arten: pos = Bodenpunkt, groesse etwa 0.7 bis 1.6, rng = Random.
	-- Stämme und große Steine sind fest, alles Dekorative durchlässig (kollision = false).

	local FA = {}
	local OHNE = { kollision = false } -- durchlässig, wirft Schatten
	local KLEIN = { kollision = false, schatten = false } -- durchlässig, ohne Schatten

	-- Großer Waldbaum: dicker Stamm, Hauptkrone und 2 bis 3 Nebenkugeln in Nachbar-Grüntönen (4 bis 6 Teile)
	function FA.waldbaum(parent: Instance, pos: Vector3, groesse: number, rng, gruen: Color3?): Model
		local g = groesse
		local m = modell("Waldbaum", parent)
		local farbe = gruen or variiere(wahl(rng, WALD_GRUEN), rng, 0.05)
		local stammH = (5.2 + zw(rng, 0, 2)) * g
		local kroneD = (8.5 + zw(rng, 0, 3)) * g
		local mitte = pos + Vector3.new(zw(rng, -0.3, 0.3) * g, stammH + kroneD * 0.38, zw(rng, -0.3, 0.3) * g)
		saeule(
			m,
			pos - Vector3.new(0, 1, 0),
			stammH + 1 + kroneD * 0.25,
			1.5 * g,
			variiere(FARBE.Stamm, rng),
			Enum.Material.Wood
		)
		if rng:NextNumber() < 0.6 then
			-- Wurzelfuß
			saeule(m, pos - Vector3.new(0, 0.8, 0), 1.4, 2.3 * g, variiere(F.StammDunkel, rng), Enum.Material.Wood)
		end
		kugel(m, mitte, kroneD, farbe, nil, OHNE)
		local a = zw(rng, 0, math.pi * 2)
		local nebenzahl = rng:NextInteger(2, 3)
		for k = 1, nebenzahl do
			local phi = a + k * (math.pi * 2 / nebenzahl) + zw(rng, -0.4, 0.4)
			local d = kroneD * zw(rng, 0.55, 0.72)
			local hoch = zw(rng, -0.22, 0.12) * kroneD
			local ton = farbe:Lerp(wahl(rng, WALD_GRUEN), 0.35)
			if k == 1 then
				-- Sonnenseite: höher und heller (zweifarbige Krone)
				hoch = 0.2 * kroneD
				ton = farbe:Lerp(SONNEN_GRUEN, 0.3)
			end
			local p = mitte + Vector3.new(math.cos(phi) * kroneD * 0.36, hoch, math.sin(phi) * kroneD * 0.36)
			kugel(m, p, d, variiere(ton, rng, 0.06), nil, OHNE)
		end
		return m
	end

	-- Birke: weißer Stamm mit dunklen Ringen, zwei hohe, hellgrüne Kronen-Ovale (5 bis 6 Teile)
	function FA.birke(parent: Instance, pos: Vector3, groesse: number, rng): Model
		local g = groesse
		local m = modell("Birke", parent)
		local stammH = (8.5 + zw(rng, 0, 2)) * g
		local d = 0.95 * g
		saeule(m, pos - Vector3.new(0, 1, 0), stammH + 1, d, F.Birke, Enum.Material.Wood)
		for k = 1, 2 do
			local y = pos.Y + (1.2 + k * 1.9 + zw(rng, -0.4, 0.4)) * g
			saeule(m, Vector3.new(pos.X, y, pos.Z), 0.22 * g, d + 0.06, F.BirkeMal, nil, KLEIN)
		end
		local farbe = variiere(wahl(rng, BIRKEN_GRUEN), rng, 0.05)
		local oben = pos + Vector3.new(0, stammH - 0.5 * g, 0)
		ellipsoid(m, CFrame.new(oben) * drehY(rng), Vector3.new(6 * g, 8.5 * g, 6 * g), farbe, nil, OHNE)
		local a = zw(rng, 0, math.pi * 2)
		ellipsoid(
			m,
			CFrame.new(oben + Vector3.new(math.cos(a) * 1.6 * g, -2.2 * g, math.sin(a) * 1.6 * g)),
			Vector3.new(4.6 * g, 6 * g, 4.6 * g),
			variiere(farbe, rng, 0.07),
			nil,
			OHNE
		)
		return m
	end

	-- Pappel: schlanke Säule aus zwei hohen Ovalen (3 Teile)
	function FA.pappel(parent: Instance, pos: Vector3, groesse: number, rng): Model
		local g = groesse
		local m = modell("Pappel", parent)
		local h = (15 + zw(rng, 0, 3)) * g
		saeule(m, pos - Vector3.new(0, 1, 0), 4.5 * g + 1, 1 * g, variiere(FARBE.Stamm, rng), Enum.Material.Wood)
		local farbe = variiere(wahl(rng, WALD_GRUEN), rng, 0.05)
		local mitte = pos + Vector3.new(0, 3 * g + (h - 3 * g) / 2, 0)
		ellipsoid(m, CFrame.new(mitte), Vector3.new(4.4 * g, h - 3 * g, 4.4 * g), farbe, nil, OHNE)
		ellipsoid(
			m,
			CFrame.new(mitte + Vector3.new(zw(rng, -0.6, 0.6) * g, -h * 0.12, zw(rng, -0.6, 0.6) * g)),
			Vector3.new(5 * g, (h - 3 * g) * 0.6, 5 * g),
			variiere(farbe, rng, 0.07),
			nil,
			OHNE
		)
		return m
	end

	-- Blütenbaum: runder Baum mit rosa, weißer oder fliederfarbener Krone (4 bis 5 Teile)
	function FA.bluetenbaum(parent: Instance, pos: Vector3, groesse: number, rng): Model
		local g = groesse
		local m = modell("Bluetenbaum", parent)
		local farbe = variiere(wahl(rng, BLUETEN_KRONE), rng, 0.03)
		local stammH = (4.2 + zw(rng, 0, 1.2)) * g
		local kroneD = (8 + zw(rng, 0, 2)) * g
		local mitte = pos + Vector3.new(0, stammH + kroneD * 0.36, 0)
		saeule(
			m,
			pos - Vector3.new(0, 1, 0),
			stammH + 1 + kroneD * 0.2,
			1.3 * g,
			variiere(F.StammDunkel, rng),
			Enum.Material.Wood
		)
		kugel(m, mitte, kroneD, farbe, nil, OHNE)
		local a = zw(rng, 0, math.pi * 2)
		for k = 1, rng:NextInteger(2, 3) do
			local phi = a + k * 2.2
			local p = mitte
				+ Vector3.new(
					math.cos(phi) * kroneD * 0.34,
					zw(rng, -0.18, 0.1) * kroneD,
					math.sin(phi) * kroneD * 0.34
				)
			kugel(m, p, kroneD * zw(rng, 0.55, 0.68), variiere(farbe, rng, 0.05), nil, OHNE)
		end
		return m
	end

	-- Tanne aus gestapelten Scheiben. schnee = true: helle Spitze und weiße Schneedecken (6 bis 10 Teile)
	function FA.tanne(parent: Instance, pos: Vector3, groesse: number, rng, schnee: boolean?): Model
		local g = groesse
		local m = modell(if schnee then "Schneetanne" else "Tanne", parent)
		local gruen = variiere(wahl(rng, TANNEN_GRUEN), rng, 0.05)
		local stufen = if g > 1.1 then 4 else 3
		local D = (9 + zw(rng, 0, 2.2)) * g
		local dicke = 2.8 * g
		local abstand = 2.4 * g
		local start = 2.4 * g
		saeule(
			m,
			pos - Vector3.new(0, 1, 0),
			start + 1 + dicke,
			1.3 * g,
			variiere(FARBE.Stamm, rng),
			Enum.Material.Wood
		)
		local oben = pos.Y
		for i = 0, stufen - 1 do
			local anteil = i / stufen
			local d = D * (1 - anteil * 0.76)
			local y = pos.Y + start + i * abstand
			local farbe = gruen:Lerp(Color3.fromRGB(200, 236, 200), anteil * 0.2)
			saeule(m, Vector3.new(pos.X, y, pos.Z), dicke, d, farbe, nil, OHNE)
			if schnee then
				-- Schneedecke oben auf der Scheibe (etwas schmaler, damit das Grün am Rand sichtbar bleibt)
				saeule(
					m,
					Vector3.new(pos.X, y + dicke - 0.05, pos.Z),
					0.45 * g,
					d * 0.8,
					if i % 2 == 0 then F.Schnee else F.SchneeSchatten,
					nil,
					OHNE
				)
			end
			oben = y + dicke
		end
		local spitze = if schnee then F.Schnee else gruen:Lerp(Color3.fromRGB(200, 236, 200), 0.25)
		kugel(m, Vector3.new(pos.X, oben + 0.3 * g, pos.Z), D * 0.21, spitze, nil, OHNE)
		return m
	end

	-- Bergkiefer: krummer Stamm aus zwei Stücken und flache, dunkle Nadelpolster (5 bis 6 Teile)
	function FA.bergkiefer(parent: Instance, pos: Vector3, groesse: number, rng): Model
		local g = groesse
		local m = modell("Bergkiefer", parent)
		local a = zw(rng, 0, math.pi * 2)
		local seite = Vector3.new(math.cos(a), 0, math.sin(a))
		local fuss = pos - Vector3.new(0, 1, 0)
		local knick = pos + Vector3.new(0, 3.6 * g, 0) + seite * 0.9 * g
		local top = knick + Vector3.new(0, 3.2 * g, 0) - seite * 0.5 * g
		stab(m, fuss, knick + Vector3.new(0, 0.3, 0), 1.1 * g, variiere(F.StammDunkel, rng), Enum.Material.Wood)
		stab(m, knick - Vector3.new(0, 0.3, 0), top, 0.85 * g, variiere(F.StammDunkel, rng), Enum.Material.Wood)
		local farbe = variiere(if rng:NextNumber() < 0.5 then F.Kiefer else F.KieferHell, rng, 0.05)
		ellipsoid(
			m,
			CFrame.new(top + Vector3.new(0, 0.6 * g, 0)) * drehY(rng),
			Vector3.new(7 * g, 2.6 * g, 6 * g),
			farbe,
			nil,
			OHNE
		)
		ellipsoid(
			m,
			CFrame.new(knick + seite * 2 * g + Vector3.new(0, 0.6 * g, 0)) * drehY(rng),
			Vector3.new(5 * g, 2 * g, 4.4 * g),
			variiere(farbe, rng, 0.06),
			nil,
			OHNE
		)
		if rng:NextNumber() < 0.6 then
			ellipsoid(
				m,
				CFrame.new(top - seite * 2.2 * g - Vector3.new(0, 0.8 * g, 0)) * drehY(rng),
				Vector3.new(4.2 * g, 1.8 * g, 3.8 * g),
				variiere(farbe, rng, 0.06),
				nil,
				OHNE
			)
		end
		return m
	end

	-- Farn: 5 bis 6 gebogene Wedel, die aus der Mitte nach oben und außen wachsen (5 bis 6 Teile)
	function FA.farn(parent: Instance, pos: Vector3, groesse: number, rng): Model
		local g = groesse
		local m = modell("Farn", parent)
		local farbe = variiere(if rng:NextNumber() < 0.5 then F.Farn else F.FarnHell, rng, 0.06)
		local anzahl = rng:NextInteger(5, 6)
		local a = zw(rng, 0, math.pi * 2)
		for k = 1, anzahl do
			local phi = a + k * (math.pi * 2 / anzahl) + zw(rng, -0.25, 0.25)
			local laenge = zw(rng, 2.6, 3.6) * g
			local steil = zw(rng, 0.45, 0.8)
			local cf = CFrame.new(pos + Vector3.new(0, 0.15, 0))
				* CFrame.Angles(0, phi, 0)
				* CFrame.Angles(steil, 0, 0)
				* CFrame.new(0, 0, -laenge / 2)
			ellipsoid(m, cf, Vector3.new(0.95 * g, 0.18 * g, laenge), variiere(farbe, rng, 0.05), nil, KLEIN)
		end
		return m
	end

	-- Großer, niedlicher Pilz: dicker Stiel mit Knolle, Hut mit hellen Lamellen und weißen Punkten.
	-- leuchtend = true: pastellblauer/-violetter Hut mit Tag "Nachtlicht" (ohne Lichtquelle). 6 bis 9 Teile.
	function FA.riesenpilz(parent: Instance, pos: Vector3, groesse: number, rng, leuchtend: boolean?): Model
		local g = groesse
		local m = modell("Riesenpilz", parent)
		local stielH = (3.4 + zw(rng, 0, 1.4)) * g
		local stielD = 1.5 * g
		-- der Stiel ist fest (man kann dagegen laufen), der Rest ist Deko
		saeule(m, pos - Vector3.new(0, 1, 0), stielH + 1, stielD, FARBE.PilzStiel, nil, { name = "Stiel" })
		kugel(m, pos + Vector3.new(0, 0.25 * g, 0), 2.1 * g, FARBE.PilzStiel:Lerp(F.Lamellen, 0.4), nil, KLEIN)
		if rng:NextNumber() < 0.5 then
			saeule(m, pos + Vector3.new(0, stielH * 0.6, 0), 0.35 * g, stielD * 1.45, F.Lamellen, nil, KLEIN)
		end
		local hutD = (5.6 + zw(rng, 0, 1.6)) * g
		local hutH = hutD * 0.5
		local A, B = hutD / 2, hutH / 2
		local mitte = pos + Vector3.new(0, stielH + hutH * 0.18, 0)
		local hutFarbe = if leuchtend
			then wahl(rng, LEUCHT_RIESENPILZ)
			else variiere(wahl(rng, RIESENPILZ_HUETE), rng, 0.04)
		local hut = ellipsoid(
			m,
			CFrame.new(mitte) * drehY(rng),
			Vector3.new(hutD, hutH, hutD),
			hutFarbe,
			nil,
			{ kollision = false, name = "Hut" }
		)
		if leuchtend then
			CollectionService:AddTag(hut, "Nachtlicht")
		end
		-- Lamellen: schauen unten als heller Ring unter dem Hut hervor
		ellipsoid(
			m,
			CFrame.new(mitte - Vector3.new(0, B * 0.62, 0)),
			Vector3.new(hutD * 0.86, hutH * 0.4, hutD * 0.86),
			F.Lamellen,
			nil,
			KLEIN
		)
		-- weiße Punkte genau auf der Hutoberfläche (Ellipsoid-Gleichung)
		local a = zw(rng, 0, math.pi * 2)
		local punkte = rng:NextInteger(3, 4)
		for k = 1, punkte do
			local phi = a + k * (math.pi * 2 / punkte) + zw(rng, -0.3, 0.3)
			local theta = math.rad(zw(rng, 28, 62))
			local p = mitte
				+ Vector3.new(
						A * math.cos(theta) * math.cos(phi),
						B * math.sin(theta),
						A * math.cos(theta) * math.sin(phi)
					)
					* 0.97
			kugel(
				m,
				p,
				zw(rng, 0.7, 1.1) * g,
				FARBE.Punkt,
				nil,
				{ kollision = false, schatten = false, name = "Punkt" }
			)
		end
		return m
	end

	-- Umgefallener Baumstamm zwischen den Achsenpunkten a und b, helle Schnittflächen, Moos obendrauf,
	-- manchmal kleine Pilze (4 bis 9 Teile). Der Stamm selbst ist fest.
	function FA.baumstamm(parent: Instance, a: Vector3, b: Vector3, groesse: number, rng): Model
		local g = groesse
		local m = modell("Baumstamm", parent)
		local d = 2 * g
		local r = (b - a).Unit
		local laenge = (b - a).Magnitude
		stab(m, a, b, d, variiere(FARBE.Stamm, rng), Enum.Material.Wood, { name = "Stamm" })
		stab(m, a - r * 0.06, a + r * 0.1, d * 0.8, F.Schnitt, nil, KLEIN)
		stab(m, b - r * 0.1, b + r * 0.06, d * 0.8, F.Schnitt, nil, KLEIN)
		local mitte = (a + b) / 2
		local oben = mitte + Vector3.new(0, d * 0.4, 0)
		ellipsoid(
			m,
			CFrame.lookAt(oben, oben + r),
			Vector3.new(d * 0.75, 0.5 * g, laenge * zw(rng, 0.35, 0.55)),
			variiere(FARBE.Moos, rng, 0.06),
			Enum.Material.Grass,
			{ kollision = false, schatten = false, name = "Moos" }
		)
		if rng:NextNumber() < 0.4 then
			local p = mitte + r * laenge * zw(rng, 0.15, 0.3) + Vector3.new(0, d * 0.45, 0)
			pilz(m, p, 0.6 * g, rng, false)
		end
		return m
	end

	local FELS_FARBEN = {
		Grau = { FARBE.Fels, FARBE.FelsDunkel, FARBE.FelsWarm },
		Karamell = { F.Karamell, F.KaramellDunkel, F.KaramellHell },
		Kueste = { F.Kuestenfels, FARBE.FelsDunkel, FARBE.Fels },
	}

	-- Felsbrocken (Kasten oder Kugel) mit Begleitstein. stil: "Grau", "Moos", "Schnee", "Karamell",
	-- "Kueste" oder "Feld" (kleiner Feldstein). Der große Stein ist fest. 2 bis 4 Teile.
	function FA.brocken(parent: Instance, pos: Vector3, groesse: number, rng, stil: string?): Model
		local g = groesse
		local m = modell("Fels", parent)
		local art = stil or "Grau"
		local farben = FELS_FARBEN[art] or FELS_FARBEN.Grau
		local farbe = variiere(wahl(rng, farben), rng, 0.05)
		local material = if rng:NextNumber() < 0.55 then Enum.Material.Rock else Enum.Material.Slate
		local fest = g >= 0.75
		local oberkante -- CFrame der Oberseite (für Moos/Schnee)
		local breite
		if rng:NextNumber() < 0.65 then
			local s = Vector3.new(zw(rng, 3.6, 5), zw(rng, 2.4, 3.4), zw(rng, 3, 4.2)) * g
			local cf = CFrame.new(pos + Vector3.new(0, s.Y * 0.28, 0))
				* drehY(rng)
				* CFrame.Angles(zw(rng, -0.22, 0.22), 0, zw(rng, -0.22, 0.22))
			teil(m, {
				name = "Stein",
				groesse = s,
				cf = cf,
				farbe = farbe,
				material = material,
				kollision = if fest then nil else false,
			})
			oberkante = cf * CFrame.new(0, s.Y / 2 - 0.1 * g, 0)
			breite = Vector2.new(s.X * 0.85, s.Z * 0.85)
		else
			local d = zw(rng, 3.4, 4.6) * g
			local mitte = pos + Vector3.new(0, d * 0.18, 0)
			kugel(m, mitte, d, farbe, Enum.Material.Rock, { name = "Stein", kollision = if fest then nil else false })
			oberkante = CFrame.new(mitte + Vector3.new(0, d * 0.4, 0)) * drehY(rng)
			breite = Vector2.new(d * 0.62, d * 0.56)
		end
		local a = zw(rng, 0, math.pi * 2)
		local k = zw(rng, 1.2, 1.9) * g
		teil(m, {
			name = "Stein",
			groesse = Vector3.new(k * 1.25, k, k),
			cf = CFrame.new(pos + Vector3.new(math.cos(a) * 2.7 * g, k * 0.18, math.sin(a) * 2.7 * g))
				* drehY(rng)
				* CFrame.Angles(zw(rng, -0.35, 0.35), 0, zw(rng, -0.35, 0.35)),
			farbe = variiere(farbe, rng, 0.06),
			material = material,
			kollision = false,
		})
		if art == "Moos" or art == "Schnee" then
			local kappe = if art == "Schnee" then F.Schnee else variiere(FARBE.Moos, rng, 0.06)
			ellipsoid(
				m,
				oberkante,
				Vector3.new(breite.X, 0.9 * g, breite.Y),
				kappe,
				if art == "Schnee" then Enum.Material.SmoothPlastic else Enum.Material.Grass,
				{ kollision = false, name = if art == "Schnee" then "Schnee" else "Moos" }
			)
		elseif rng:NextNumber() < 0.35 then
			local b = a + zw(rng, 1.5, 3)
			local k2 = zw(rng, 0.7, 1.1) * g
			teil(m, {
				name = "Stein",
				groesse = Vector3.new(k2 * 1.2, k2 * 0.8, k2),
				cf = CFrame.new(pos + Vector3.new(math.cos(b) * 2.9 * g, k2 * 0.1, math.sin(b) * 2.9 * g)) * drehY(rng),
				farbe = variiere(farbe, rng, 0.08),
				material = material,
				kollision = false,
				schatten = false,
			})
		end
		return m
	end

	-- Geröll: 3 bis 5 kleine Steine verstreut (durchlässig)
	function FA.geroell(parent: Instance, pos: Vector3, groesse: number, rng, stil: string?): Model
		local g = groesse
		local m = modell("Geroell", parent)
		local farben = FELS_FARBEN[stil or "Grau"] or FELS_FARBEN.Grau
		local anzahl = rng:NextInteger(3, 5)
		for _ = 1, anzahl do
			local a = zw(rng, 0, math.pi * 2)
			local r = zw(rng, 0, 2.4) * g
			local s = Vector3.new(zw(rng, 0.8, 1.6), zw(rng, 0.5, 1), zw(rng, 0.7, 1.4)) * g
			local x, z = pos.X + math.cos(a) * r, pos.Z + math.sin(a) * r
			-- Jeder Stein liegt auf seinem eigenen Bodenpunkt (am Hang wäre er sonst ganz vergraben):
			-- Mitte knapp über dem tiefsten Boden unter dem Stein, gut die Hälfte schaut heraus.
			local y = if WK then bodenMin(x, z, math.max(s.X, s.Z) * 0.5) + s.Y * 0.1 else pos.Y + s.Y * 0.15
			teil(m, {
				name = "Stein",
				groesse = s,
				cf = CFrame.new(x, y, z) * drehY(rng) * CFrame.Angles(zw(rng, -0.3, 0.3), 0, zw(rng, -0.3, 0.3)),
				farbe = variiere(wahl(rng, farben), rng, 0.06),
				material = Enum.Material.Slate,
				kollision = false,
				schatten = s.Y > 0.8,
			})
		end
		return m
	end

	-- Trockener Busch: dünne braune Zweige und zwei kleine, blasse Laubkugeln (5 bis 7 Teile)
	function FA.trockenbusch(parent: Instance, pos: Vector3, groesse: number, rng): Model
		local g = groesse
		local m = modell("Trockenbusch", parent)
		local a = zw(rng, 0, math.pi * 2)
		local anzahl = rng:NextInteger(4, 5)
		local spitzen = {}
		for k = 1, anzahl do
			local phi = a + k * (math.pi * 2 / anzahl) + zw(rng, -0.3, 0.3)
			local laenge = zw(rng, 1.6, 2.6) * g
			local ende = pos + Vector3.new(math.cos(phi) * laenge * 0.6, laenge * 0.8, math.sin(phi) * laenge * 0.6)
			stab(m, pos - Vector3.new(0, 0.4, 0), ende, 0.22 * g, variiere(F.Trocken, rng, 0.06), nil, KLEIN)
			table.insert(spitzen, ende)
		end
		for k = 1, 2 do
			kugel(m, spitzen[k * 2 - 1], zw(rng, 0.9, 1.3) * g, variiere(F.TrockenLaub, rng, 0.06), nil, KLEIN)
		end
		return m
	end

	-- Treibholz: ausgebleichter Ast, halb im Sand, mit einem Seitenzweig (2 Teile, durchlässig)
	function FA.treibholz(parent: Instance, pos: Vector3, groesse: number, rng): Model
		local g = groesse
		local m = modell("Treibholz", parent)
		local a = zw(rng, 0, math.pi * 2)
		local r = Vector3.new(math.cos(a), 0, math.sin(a))
		local laenge = zw(rng, 4.5, 7) * g
		local d = 0.8 * g
		local hoch = Vector3.new(0, d * 0.2, 0)
		local p0 = pos - r * laenge / 2 + hoch
		local p1 = pos + r * laenge / 2 + hoch
		stab(m, p0, p1, d, variiere(F.Treibholz, rng, 0.04), Enum.Material.Wood, OHNE)
		local ast = p0 + r * laenge * 0.35
		local quer = Vector3.new(-r.Z, 0, r.X)
		stab(
			m,
			ast,
			ast + quer * 2 * g + r * 1.2 * g + Vector3.new(0, 0.5 * g, 0),
			d * 0.45,
			variiere(F.Treibholz, rng, 0.04),
			Enum.Material.Wood,
			KLEIN
		)
		return m
	end

	------------------------------------------------------------------
	-- 11.4 Bau-Tabelle: Art -> Funktion, Teilezahl
	------------------------------------------------------------------
	-- max/mittel = höchste und mittlere Teilezahl, r = Platzbedarf (mal Größe), rand = Abstand zu
	-- Straßenrand, Bach und Bauflächen, fuss = Radius der Grundfläche für die Bodenhöhe,
	-- tiefe = zusätzliches Einsinken unter den tiefsten Bodenpunkt, maxS = größte erlaubte Steigung,
	-- unten = Reichweite tief hängender Teile (mal Größe, hält Straßen frei), krone = Reichweite der
	-- Krone (mal Größe, hält Hindernisse und Bauflächen frei).
	-- (Die Bäume stecken von sich aus schon 1 Stud tief im Boden.)
	local INFO = {
		-- Kronen: Nebenkugeln reichen bis 0,72 * Kronendurchmesser (Waldbaum bis 11,5 * Größe,
		-- Laubbaum 0,7 * 10,6 * Größe), dazu der Versatz der Kronenmitte
		waldbaum = { max = 6, mittel = 5, r = 3.8, rand = 6, fuss = 1.3, tiefe = 0.3, maxS = 0.7, krone = 8.7 },
		laubbaum = { max = 7, mittel = 4.2, r = 4, rand = 6, fuss = 1, tiefe = 0.3, maxS = 0.7, krone = 7.9 },
		birke = { max = 6, mittel = 5.5, r = 3, rand = 4.5, fuss = 0.8, tiefe = 0.3, maxS = 0.7, krone = 4 },
		pappel = { max = 3, mittel = 3, r = 2.6, rand = 4, fuss = 0.8, tiefe = 0.3, maxS = 0.7, krone = 2.6 },
		bluetenbaum = { max = 5, mittel = 4.5, r = 4, rand = 6, fuss = 1, tiefe = 0.3, maxS = 0.6, krone = 6.9 },
		obstbaum = { max = 6, mittel = 6, r = 3.4, rand = 4.5, fuss = 0.8, tiefe = 0.3, maxS = 0.6, krone = 4.5 },
		tanne = {
			max = 6,
			mittel = 5.8,
			r = 3.5,
			rand = 5.5,
			fuss = 1,
			tiefe = 0.3,
			maxS = 0.8,
			unten = 5.6,
			krone = 5.6,
		},
		schneetanne = {
			max = 10,
			mittel = 9,
			r = 3.8,
			rand = 5.5,
			fuss = 1,
			tiefe = 0.3,
			maxS = 0.85,
			unten = 5.6,
			krone = 5.6,
		},
		bergkiefer = {
			max = 6,
			mittel = 5.6,
			r = 3.4,
			rand = 5,
			fuss = 1,
			tiefe = 0.3,
			maxS = 1,
			unten = 5.4, -- das seitliche Nadelpolster reicht bis 2,9 + 2,5 = 5,4 * Größe
			krone = 5.4,
		},
		-- Palme: Stamm neigt sich bis ~4 * Größe, die Wedel reichen von dort noch ~7 * Größe weiter
		palme = { max = 11, mittel = 11, r = 4, rand = 7, fuss = 1, tiefe = 0.3, maxS = 0.5, krone = 10.8 },
		busch = {
			max = 5,
			mittel = 3.4,
			r = 2.3,
			rand = 3.5,
			fuss = 1.6,
			tiefe = 0.5,
			maxS = 0.8,
			unten = 3.3, -- Nebenkugeln: 0,42 * d + 0,375 * d bei d bis 4,2 * Größe
			krone = 3.3,
		},
		farn = { max = 6, mittel = 5.5, r = 2, rand = 3, fuss = 1.2, tiefe = 0.35, maxS = 0.8, unten = 3.3 },
		riesenpilz = { max = 9, mittel = 7.5, r = 3.4, rand = 5, fuss = 1.1, tiefe = 0.3, maxS = 0.55, krone = 3.8 },
		pilz = { max = 4, mittel = 3.2, r = 0.9, rand = 2.5, fuss = 0.5, tiefe = 0.45, maxS = 0.7 },
		baumstamm = { max = 9, mittel = 6, r = 5.5, rand = 5, fuss = 0, tiefe = 0, maxS = 0.45 },
		fels = {
			max = 4,
			mittel = 2.6,
			r = 3.4,
			rand = 4,
			fuss = 2.2,
			tiefe = 0.5,
			maxS = 1.5,
			unten = 4.5,
			krone = 4.5,
		},
		geroell = { max = 5, mittel = 4, r = 2.4, rand = 3, fuss = 2.4, tiefe = 0.3, maxS = 1.5, unten = 3.5 },
		trockenbusch = { max = 7, mittel = 6.5, r = 2, rand = 3, fuss = 1, tiefe = 0.3, maxS = 0.9 },
		treibholz = { max = 2, mittel = 2, r = 3.2, rand = 3, fuss = 2.8, tiefe = 0.15, maxS = 0.3 },
		gras = { max = 3, mittel = 3, r = 0.9, rand = 2, fuss = 0.6, tiefe = 0.25, maxS = 0.9 },
		blumen = { max = 9, mittel = 8, r = 1.3, rand = 2.5, fuss = 1.2, tiefe = 0.35, maxS = 0.5 },
		-- Muschel: nicht zusätzlich einsinken, sonst schaut sie kaum noch aus dem Sand
		muschel = { max = 1, mittel = 1, r = 0.7, rand = 2, fuss = 0.5, tiefe = 0, maxS = 0.35 },
	}

	-- Ein Standort k: { art, pos (Bodenpunkt, schon eingesunken), g, prio, gegend, ... Extras }
	local BAU = {}
	function BAU.waldbaum(p, k, rng)
		return FA.waldbaum(p, k.pos, k.g, rng, k.farbe)
	end
	function BAU.laubbaum(p, k, rng)
		local m = laubbaum(p, k.pos, k.g, rng)
		nurStammFest(m)
		return m
	end
	function BAU.birke(p, k, rng)
		return FA.birke(p, k.pos, k.g, rng)
	end
	function BAU.pappel(p, k, rng)
		return FA.pappel(p, k.pos, k.g, rng)
	end
	function BAU.bluetenbaum(p, k, rng)
		return FA.bluetenbaum(p, k.pos, k.g, rng)
	end
	function BAU.obstbaum(p, k, rng)
		local m = obstbaum(p, k.pos, k.g, rng, k.farbe)
		nurStammFest(m)
		return m
	end
	function BAU.tanne(p, k, rng)
		return FA.tanne(p, k.pos, k.g, rng, false)
	end
	function BAU.schneetanne(p, k, rng)
		return FA.tanne(p, k.pos, k.g, rng, true)
	end
	function BAU.bergkiefer(p, k, rng)
		return FA.bergkiefer(p, k.pos, k.g, rng)
	end
	function BAU.palme(p, k, rng)
		local m = palme(p, k.pos, k.g, rng)
		nurStammFest(m)
		return m
	end
	function BAU.busch(p, k, rng)
		local m = busch(p, k.pos, k.g, rng)
		nurStammFest(m)
		return m
	end
	function BAU.farn(p, k, rng)
		return FA.farn(p, k.pos, k.g, rng)
	end
	function BAU.riesenpilz(p, k, rng)
		return FA.riesenpilz(p, k.pos, k.g, rng, k.leuchtend == true)
	end
	function BAU.pilz(p, k, rng)
		local m = pilz(p, k.pos, k.g, rng, k.leuchtend == true)
		nurStammFest(m)
		return m
	end
	function BAU.baumstamm(p, k, rng)
		return FA.baumstamm(p, k.a, k.b, k.g, rng)
	end
	function BAU.fels(p, k, rng)
		return FA.brocken(p, k.pos, k.g, rng, k.stil)
	end
	function BAU.geroell(p, k, rng)
		return FA.geroell(p, k.pos, k.g, rng, k.stil)
	end
	function BAU.trockenbusch(p, k, rng)
		return FA.trockenbusch(p, k.pos, k.g, rng)
	end
	function BAU.treibholz(p, k, rng)
		return FA.treibholz(p, k.pos, k.g, rng)
	end
	function BAU.gras(p, k, rng)
		local m = grasbueschel(p, k.pos, k.g, rng, k.farbe)
		nurStammFest(m)
		return m
	end
	function BAU.blumen(p, k, rng)
		local m = blumengruppe(p, k.pos, k.g, rng, k.farbe)
		nurStammFest(m)
		return m
	end
	function BAU.muschel(p, k, rng)
		local teilM = muschel(p, k.pos, k.g, rng)
		nurStammFest(teilM)
		return teilM
	end

	-- Liste aller vorgemerkten Standorte (wird in Natur.festland neu angelegt)
	local standorte = {}

	-- Prüft einen Standort und merkt ihn vor. extra = zusätzliche Felder (farbe, stil, leuchtend).
	-- Liefert den Standort oder nil.
	local function vormerken(art: string, x: number, z: number, g: number, prio: number, gegend: string, extra)
		local info = INFO[art]
		if not info then
			return nil
		end
		local r = math.min(info.r * g, PLATZ_MAX_R)
		-- tief hängende Teile (Tannenscheiben, Steine) dürfen nicht über Straße oder Gehweg ragen
		local rand = math.max(info.rand, (info.unten or 0) * g + 0.4)
		-- ohne eigene Angabe reicht unten nur der Stamm (mit Wurzelfuß) etwa 1,2 * Größe weit
		local randUnten = (info.unten or 1.2) * g + 0.4
		if not standortOk(x, z, rand, r, (info.krone or 0) * g, randUnten) then
			return nil
		end
		local s = steigungBei(x, z)
		if s > info.maxS then
			return nil
		end
		local hMin = bodenMin(x, z, info.fuss * g)
		local hMitte = WK.hoehe(x, z)
		if hMin < 1 or hMitte < 1.5 then
			return nil -- zu nah am Wasser
		end
		platzBelegen(x, z, r)
		local k = {
			art = art,
			pos = Vector3.new(x, hMin - info.tiefe, z),
			g = g,
			prio = prio,
			gegend = gegend,
			kosten = info.mittel,
			max = info.max,
			boden = hMitte,
		}
		if extra then
			for name, wert in extra do
				k[name] = wert
			end
		end
		table.insert(standorte, k)
		return k
	end

	-- Liegender Baumstamm: quer zum Hang, damit er nicht wegrollt und überall aufliegt
	local function stammVormerken(x: number, z: number, g: number, prio: number, gegend: string, rng)
		local info = INFO.baumstamm
		if not standortOk(x, z, info.rand, info.r * g) then
			return nil
		end
		local s, gx, gz = steigungBei(x, z)
		if s > info.maxS then
			return nil
		end
		local rx, rz
		if s > 0.05 then
			rx, rz = -gz / s, gx / s -- quer zur Fallrichtung
		else
			local a = rng:NextNumber(0, math.pi * 2)
			rx, rz = math.cos(a), math.sin(a)
		end
		local laenge = rng:NextNumber(8, 12) * g
		local d = 2 * g
		local ax, az = x - rx * laenge / 2, z - rz * laenge / 2
		local bx, bz = x + rx * laenge / 2, z + rz * laenge / 2
		if not (WK.istFrei(ax, az, 2) and WK.istFrei(bx, bz, 2)) then
			return nil
		end
		if amHindernis(ax, az, 2) or amHindernis(bx, bz, 2) then
			return nil
		end
		local hA, hB, hM = bodenMin(ax, az, 0.8), bodenMin(bx, bz, 0.8), bodenMin(x, z, 0.8)
		if math.min(hA, hB, hM) < 1.5 then
			return nil
		end
		-- liegt der Stamm in der Mitte hohl, lieber woanders hin
		if hM < (hA + hB) / 2 - 0.5 then
			return nil
		end
		local sinken = math.max(0.8, d * 0.4)
		local a = Vector3.new(ax, hA + d / 2 - sinken, az)
		local b = Vector3.new(bx, hB + d / 2 - sinken, bz)
		platzBelegen(x, z, info.r * g)
		local k = {
			art = "baumstamm",
			pos = (a + b) / 2,
			a = a,
			b = b,
			g = g,
			prio = prio,
			gegend = gegend,
			kosten = info.mittel,
			max = info.max,
			boden = WK.hoehe(x, z),
		}
		table.insert(standorte, k)
		return k
	end

	------------------------------------------------------------------
	-- 11.5 Gegenden und Biome (was wächst wo, wie dicht)
	------------------------------------------------------------------

	-- weicher Übergang von 0 (v <= a) nach 1 (v >= b)
	local function weich(a: number, b: number, v: number): number
		local t = math.clamp((v - a) / (b - a), 0, 1)
		return t * t * (3 - 2 * t)
	end

	-- Nähe zu Straßen: grobes Raster mit dem Abstand zur nächsten Straßenmitte. Nahe an Straßen wächst
	-- mehr (das sieht man beim Fahren), weit weg lockerer.
	local NAEHE_ZELLE = 16
	local NAEHE_MAX = 200
	local naeheRaster = {}
	local function naeheAufbauen()
		naeheRaster = {}
		local reichweite = math.ceil(NAEHE_MAX / NAEHE_ZELLE)
		for _, s in WK.Strassen do
			if not s.nurKarte then
				for i = 1, #s.punkte, 3 do
					local p = s.punkte[i]
					local cx0, cz0 = math.floor(p.X / NAEHE_ZELLE), math.floor(p.Z / NAEHE_ZELLE)
					for cx = cx0 - reichweite, cx0 + reichweite do
						local mx = (cx + 0.5) * NAEHE_ZELLE - p.X
						for cz = cz0 - reichweite, cz0 + reichweite do
							local mz = (cz + 0.5) * NAEHE_ZELLE - p.Z
							local d = math.sqrt(mx * mx + mz * mz)
							if d < NAEHE_MAX then
								local s2 = platzSchluessel(cx, cz)
								local alt = naeheRaster[s2]
								if alt == nil or d < alt then
									naeheRaster[s2] = d
								end
							end
						end
					end
				end
				task.wait()
			end
		end
	end
	-- 1 = direkt an einer Straße, 0 = weit weg
	local function strassenNaehe(x: number, z: number): number
		local d = naeheRaster[platzSchluessel(math.floor(x / NAEHE_ZELLE), math.floor(z / NAEHE_ZELLE))] or NAEHE_MAX
		return 1 - weich(45, NAEHE_MAX, d)
	end

	-- Bauflächen der bewohnten Zonen (und das Baumhausdorf): dort nur locker am Rand
	local bewohntFlaechen = {}
	local function dorfAbstand(x: number, z: number): number
		local best = math.huge
		for _, f in bewohntFlaechen do
			local dx = math.max(f.x0 - x, 0, x - f.x1)
			local dz = math.max(f.z0 - z, 0, z - f.z1)
			best = math.min(best, math.sqrt(dx * dx + dz * dz))
		end
		return best
	end

	local INSEL_IDS = {}

	-- Biom aus Bodenart und Zone: "Wald", "Wiese", "Kueste", "Fels", "Schnee", "Vulkan", "Insel" oder nil
	local function biomFuer(bodenArt: string, zone): string?
		if zone and INSEL_IDS[zone.id] then
			return "Insel"
		end
		if bodenArt == "Krater" or bodenArt == "Kies" or bodenArt == "Meeresgrund" then
			return nil
		elseif bodenArt == "Vulkan" then
			return "Vulkan"
		elseif bodenArt == "Schnee" then
			return "Schnee"
		elseif bodenArt == "Fels" then
			return "Fels"
		elseif bodenArt == "Sand" then
			return "Kueste"
		elseif bodenArt == "Wald" then
			return "Wald"
		end
		return "Wiese" -- Gras, Wiese, Erde
	end

	-- Name des Unterordners (eine Gegend = ein Ordner)
	local function gegendFuer(x: number, z: number, zone, biom: string): string
		if zone and zone.id ~= "Hafenstadt" and zone.id ~= "Gebirge" then
			return zone.id
		end
		if biom == "Fels" or biom == "Schnee" then
			return "Gebirge"
		elseif biom == "Kueste" then
			return "Kueste"
		elseif x < -320 then
			return "WiesenWest"
		elseif x > 320 then
			return "WiesenOst"
		end
		return "WiesenNord"
	end

	-- Würfeln mit Gewichten ohne Tabellen: vor jeder Zelle wWurf setzen und wSumme = 0,
	-- dann nacheinander nimm(gewicht) fragen. Die Summe aller Gewichte bleibt unter 1 (Rest = nichts).
	local wWurf, wSumme = 0, 0
	local function nimm(gewicht: number): boolean
		wSumme += gewicht
		return wWurf < wSumme
	end

	------------------------------------------------------------------
	-- 11.6 Standortsuche
	------------------------------------------------------------------

	local SEITEN = { -1, 1 }
	local hatHindernisse = false -- hat der Integrator Hindernisse übergeben? (wichtig für die Inseln)
	local waldZone = nil -- Kreis des Wackelwalds

	-- Wie das Gelände-Modul: hoch oben wird Fels zu "Zuckerguss"-Schnee (nicht am Vulkan)
	local function zuckerguss(x: number, z: number, h: number, s: number, art: string): string
		if art ~= "Fels" and art ~= "Schnee" then
			return art
		end
		local V = WK.Vulkan
		if (x - V.x) ^ 2 + (z - V.z) ^ 2 < V.rFuss * V.rFuss then
			return art
		end
		local hEff = h + 14 * math.noise(x / 37 + 0.5, z / 37 - 0.25, 4.4)
		if hEff > 245 then
			return if s < 2.4 then "Schnee" else art
		elseif hEff > 195 then
			return if s < 1 + (hEff - 195) / 50 * 1.2 then "Schnee" else art
		end
		return art
	end

	-- Blumenwiese: 3 bis 6 Blumengruppen in einer Hauptfarbe, dazu ein Grasbüschel
	local function blumenfeld(x: number, z: number, rng, gegend: string, prio: number)
		local haupt = wahl(rng, BLUETEN)
		local anzahl = rng:NextInteger(3, 6)
		local a0 = zw(rng, 0, math.pi * 2)
		for i = 1, anzahl do
			local a = a0 + i * 2.4 + zw(rng, -0.4, 0.4)
			local r = if i == 1 then 0 else zw(rng, 2.6, 7.5)
			local farbe = if rng:NextNumber() < 0.75 then haupt else wahl(rng, BLUETEN)
			vormerken(
				"blumen",
				x + math.cos(a) * r,
				z + math.sin(a) * r,
				zw(rng, 1.1, 1.4),
				prio,
				gegend,
				{ farbe = farbe }
			)
		end
		if rng:NextNumber() < 0.6 then
			local a = zw(rng, 0, math.pi * 2)
			vormerken("gras", x + math.cos(a) * 8.5, z + math.sin(a) * 8.5, zw(rng, 0.9, 1.2), 4, gegend, nil)
		end
	end

	-- 2 bis 3 kleine Pilze dicht beieinander, manchmal leuchtend
	local function pilzgruppe(x: number, z: number, rng, gegend: string, leuchtChance: number)
		local leuchtend = rng:NextNumber() < leuchtChance
		local anzahl = rng:NextInteger(2, 3)
		for i = 1, anzahl do
			local a = i * 2.1 + zw(rng, -0.5, 0.5)
			local r = if i == 1 then 0 else zw(rng, 1.2, 2.4)
			vormerken(
				"pilz",
				x + math.cos(a) * r,
				z + math.sin(a) * r,
				zw(rng, 0.8, 1.2),
				4,
				gegend,
				{ leuchtend = leuchtend }
			)
		end
	end

	-- Wald (Wackelwald): dichter Mischwald mit Lichtungen, Unterholz, Pilzen und liegenden Stämmen
	local function waldZelle(x: number, z: number, gegend: string, rng, wurf2: number)
		local dw = 999
		if waldZone then
			dw = waldZone.r - math.sqrt((x - waldZone.x) ^ 2 + (z - waldZone.z) ^ 2)
		end
		local amRand = dw < 24
		local dorf = dorfAbstand(x, z)
		if math.noise(x / 85, z / 85, 4.2) > 0.36 then
			-- Lichtung: Blumen, Gras, ein paar Büsche und Pilze
			if nimm(0.006) then
				blumenfeld(x, z, rng, gegend, 3)
			elseif nimm(0.018) then
				vormerken("gras", x, z, zw(rng, 0.9, 1.3), 4, gegend, nil)
			elseif nimm(0.01) then
				vormerken("busch", x, z, zw(rng, 1, 1.4), 3, gegend, nil)
			elseif nimm(0.012) then
				vormerken("farn", x, z, zw(rng, 0.9, 1.2), 3, gegend, nil)
			elseif nimm(0.007) then
				pilzgruppe(x, z, rng, gegend, 0.3)
			elseif nimm(0.004) then
				vormerken("riesenpilz", x, z, zw(rng, 0.8, 1.2), 2, gegend, { leuchtend = rng:NextNumber() < 0.35 })
			elseif nimm(0.006) then
				vormerken("waldbaum", x, z, zw(rng, 1.1, 1.5), 2, gegend, nil)
			end
			return
		end
		local nadel = 0.2 + 0.5 * weich(-0.3, 0.35, math.noise(x / 230, z / 230, 8.1))
		local dichte = (if dorf < 30 then 0.45 else 1) * (if amRand then 0.75 else 1)
		if nimm(0.4 * dichte) then
			if wurf2 < nadel then
				vormerken("tanne", x, z, zw(rng, 1, 1.45), 1, gegend, nil)
			else
				vormerken("waldbaum", x, z, zw(rng, 1.1, 1.6), 1, gegend, nil)
			end
		elseif nimm(0.025 + (if amRand then 0.08 else 0)) then
			vormerken("busch", x, z, zw(rng, 1, 1.5), 3, gegend, nil)
		elseif nimm(0.055 + (if amRand then 0.03 else 0)) then
			vormerken("farn", x, z, zw(rng, 0.9, 1.3), 3, gegend, nil)
		elseif nimm(0.005) then
			vormerken("riesenpilz", x, z, zw(rng, 0.8, 1.25), 2, gegend, { leuchtend = rng:NextNumber() < 0.3 })
		elseif nimm(0.012) then
			pilzgruppe(x, z, rng, gegend, 0.15)
		elseif nimm(0.0045) then
			stammVormerken(x, z, zw(rng, 0.9, 1.2), 2, gegend, rng)
		elseif nimm(0.007) then
			vormerken("fels", x, z, zw(rng, 0.8, 1.3), 2, gegend, { stil = "Moos" })
		elseif nimm(0.002) then
			vormerken("blumen", x, z, zw(rng, 1.1, 1.3), 4, gegend, nil)
		end
	end

	-- Wiese und Gras: einzelne Bäume und Haine, Büsche, Blumenwiesen, Grasbüschel, Feldsteine
	local function wieseZelle(
		x: number,
		z: number,
		h: number,
		zone,
		bodenArt: string,
		gegend: string,
		naehe: number,
		rng,
		wurf2: number
	)
		local hain = weich(0.05, 0.4, math.noise(x / 170, z / 170, 1.7))
		local locker = if dorfAbstand(x, z) < 70 then 0.35 else 1
		if zone and zone.id == "Puddingvulkan" then
			locker *= 0.6
		end
		if nimm((0.014 + 0.24 * hain) * naehe * locker) then
			local tannen = if h > 42 then 0.55 else 0.1
			local prio = if hain > 0.5 then 1 else 2
			if wurf2 < tannen then
				vormerken("tanne", x, z, zw(rng, 0.95, 1.35), prio, gegend, nil)
			else
				local w = (wurf2 - tannen) / (1 - tannen)
				if w < 0.55 then
					vormerken("laubbaum", x, z, zw(rng, 0.95, 1.4), prio, gegend, nil)
				elseif w < 0.72 then
					vormerken("waldbaum", x, z, zw(rng, 1, 1.4), prio, gegend, nil)
				elseif w < 0.85 then
					vormerken("bluetenbaum", x, z, zw(rng, 0.9, 1.2), prio, gegend, nil)
				elseif w < 0.95 then
					vormerken("birke", x, z, zw(rng, 0.9, 1.1), prio, gegend, nil)
				else
					vormerken("obstbaum", x, z, zw(rng, 0.95, 1.15), prio, gegend, nil)
				end
			end
		elseif nimm((0.01 + 0.035 * hain) * naehe) then
			vormerken("busch", x, z, zw(rng, 0.9, 1.4), 3, gegend, nil)
		elseif nimm((if bodenArt == "Wiese" then 0.012 else 0.005) * naehe * (1 - 0.6 * hain)) then
			blumenfeld(x, z, rng, gegend, 4)
		elseif nimm(0.008 * naehe) then
			vormerken("gras", x, z, zw(rng, 0.9, 1.3), 4, gegend, nil)
		elseif nimm(0.003 * naehe) then
			vormerken(
				"fels",
				x,
				z,
				zw(rng, 0.6, 1),
				3,
				gegend,
				{ stil = if rng:NextNumber() < 0.4 then "Moos" else "Grau" }
			)
		elseif nimm(0.0015 * hain) then
			stammVormerken(x, z, zw(rng, 0.8, 1.1), 3, gegend, rng)
		end
	end

	-- Küste (Sand): Palmen, Strandgras, Treibholz, Muscheln, Küstenfelsen
	local function kuesteZelle(x: number, z: number, gegend: string, naehe: number, rng)
		if nimm(0.022 * (0.5 + 0.5 * naehe)) then
			vormerken("palme", x, z, zw(rng, 0.9, 1.25), 2, gegend, nil)
		elseif nimm(0.03) then
			vormerken("gras", x, z, zw(rng, 0.9, 1.3), 4, gegend, { farbe = FARBE.Duenengras })
		elseif nimm(0.004) then
			vormerken("treibholz", x, z, zw(rng, 0.9, 1.2), 4, gegend, nil)
		elseif nimm(0.016) then
			vormerken("muschel", x, z, zw(rng, 0.8, 1.4), 4, gegend, nil)
		elseif nimm(0.006) then
			vormerken("fels", x, z, zw(rng, 0.7, 1.3), 2, gegend, { stil = "Kueste" })
		elseif nimm(0.003) then
			vormerken("busch", x, z, zw(rng, 0.8, 1.1), 3, gegend, nil)
		end
	end

	-- Fels und Gebirge: Bergkiefern, Felsbrocken, Geröll (an sehr steilen Stellen nur Steine)
	local function felsZelle(x: number, z: number, s: number, gegend: string, rng)
		if s > 1 then
			if nimm(0.016) then
				vormerken("fels", x, z, zw(rng, 0.9, 1.6), 2, gegend, { stil = "Grau" })
			elseif nimm(0.018) then
				vormerken("geroell", x, z, zw(rng, 0.9, 1.3), 4, gegend, { stil = "Grau" })
			end
			return
		end
		if nimm(0.035) then
			vormerken("bergkiefer", x, z, zw(rng, 0.9, 1.3), 2, gegend, nil)
		elseif nimm(0.018) then
			vormerken("fels", x, z, zw(rng, 0.8, 1.5), 2, gegend, { stil = "Grau" })
		elseif nimm(0.01) then
			vormerken("geroell", x, z, zw(rng, 0.9, 1.3), 4, gegend, { stil = "Grau" })
		elseif nimm(0.004) then
			vormerken("gras", x, z, zw(rng, 0.8, 1.1), 4, gegend, nil)
		end
	end

	-- Schnee: verschneite Tannen und Felsen mit Schneekappe
	local function schneeZelle(x: number, z: number, gegend: string, rng)
		if nimm(0.024) then
			vormerken("schneetanne", x, z, zw(rng, 0.95, 1.35), 2, gegend, nil)
		elseif nimm(0.014) then
			vormerken("fels", x, z, zw(rng, 0.9, 1.5), 2, gegend, { stil = "Schnee" })
		elseif nimm(0.004) then
			vormerken("geroell", x, z, zw(rng, 0.9, 1.2), 4, gegend, { stil = "Grau" })
		end
	end

	-- Vulkanhang: kaum Pflanzen, karamellfarbene Felsen und trockene Büsche
	local function vulkanZelle(x: number, z: number, gegend: string, rng)
		if nimm(0.006) then
			vormerken("fels", x, z, zw(rng, 0.8, 1.5), 2, gegend, { stil = "Karamell" })
		elseif nimm(0.006) then
			vormerken("trockenbusch", x, z, zw(rng, 0.9, 1.2), 4, gegend, nil)
		elseif nimm(0.004) then
			vormerken("geroell", x, z, zw(rng, 0.9, 1.3), 4, gegend, { stil = "Karamell" })
		end
	end

	-- Die drei kleinen Inseln: Palmen, Büsche, Muscheln (ohne Hindernisliste nur Kleinkram,
	-- weil dann unklar ist, wo Hütte und Steg stehen)
	local function inselZelle(x: number, z: number, bodenArt: string, gegend: string, rng)
		local sand = bodenArt == "Sand"
		if hatHindernisse then
			if nimm(0.05) then
				vormerken("palme", x, z, zw(rng, 0.95, 1.3), 1, gegend, nil)
				return
			elseif nimm(if sand then 0.008 else 0.025) then
				vormerken("busch", x, z, zw(rng, 0.8, 1.2), 3, gegend, nil)
				return
			end
		end
		if nimm(if sand then 0.025 else 0.006) then
			vormerken("muschel", x, z, zw(rng, 0.9, 1.4), 4, gegend, nil)
		elseif nimm(0.02) then
			vormerken("gras", x, z, zw(rng, 0.9, 1.2), 4, gegend, { farbe = if sand then FARBE.Duenengras else nil })
		elseif not sand and nimm(0.008) then
			vormerken("blumen", x, z, zw(rng, 1.1, 1.3), 4, gegend, nil)
		end
	end

	-- Eine Rasterzelle: Ort prüfen, Biom bestimmen, würfeln, was hier wächst
	local function zelleVormerken(x: number, z: number, rng)
		wWurf = rng:NextNumber()
		wSumme = 0
		local wurf2 = rng:NextNumber()
		if not WK.istFrei(x, z, 2) or amHindernis(x, z, 2) then
			return
		end
		local h = WK.hoehe(x, z)
		local s = steigungBei(x, z)
		local zone = WK.zoneAn(x, z)
		local bodenArt = zuckerguss(x, z, h, s, WK.bodenArt(x, z, h, s))
		local biom = biomFuer(bodenArt, zone)
		if not biom then
			return
		end
		local gegend = gegendFuer(x, z, zone, biom)
		if biom == "Wald" then
			waldZelle(x, z, gegend, rng, wurf2)
		elseif biom == "Insel" then
			inselZelle(x, z, bodenArt, gegend, rng)
		else
			local naehe = 0.15 + 0.85 * strassenNaehe(x, z)
			if biom == "Wiese" then
				wieseZelle(x, z, h, zone, bodenArt, gegend, naehe, rng, wurf2)
			elseif biom == "Kueste" then
				kuesteZelle(x, z, gegend, naehe, rng)
			elseif biom == "Fels" then
				felsZelle(x, z, s, gegend, rng)
			elseif biom == "Schnee" then
				schneeZelle(x, z, gegend, rng)
			elseif biom == "Vulkan" then
				vulkanZelle(x, z, gegend, rng)
			end
		end
	end

	-- Raster über ein Rechteck mit Zufallsversatz in jeder Zelle (keine sichtbaren Reihen)
	local function rasterVormerken(x0: number, z0: number, x1: number, z1: number, rng)
		local zaehler = 0
		local nx = math.floor((x1 - x0) / F_RASTER)
		local nz = math.floor((z1 - z0) / F_RASTER)
		for i = 0, nx - 1 do
			for j = 0, nz - 1 do
				local x = x0 + (i + 0.5 + rng:NextNumber(-0.48, 0.48)) * F_RASTER
				local z = z0 + (j + 0.5 + rng:NextNumber(-0.48, 0.48)) * F_RASTER
				zelleVormerken(x, z, rng)
				zaehler += 1
				if zaehler % 500 == 0 then
					task.wait()
				end
			end
		end
	end

	-- Alleen: Baumreihen auf beiden Seiten ausgewählter Straßen (siehe ALLEEN)
	local function alleenVormerken(rng)
		for _, A in ALLEEN do
			for _, s in WK.Strassen do
				local passt = s.id == A.id or string.sub(s.id, 1, #A.id + 1) == A.id .. "_"
				if passt and not s.nurKarte and s.art ~= "Bruecke" and #s.punkte >= 3 then
					local p = s.punkte
					local weg = table.create(#p, 0)
					for i = 2, #p do
						weg[i] = weg[i - 1] + math.sqrt((p[i].X - p[i - 1].X) ^ 2 + (p[i].Z - p[i - 1].Z) ^ 2)
					end
					local gesamt = weg[#p]
					local halb = strassenHalb(s)
					local stelle = A.von * gesamt + A.abstand * 0.5
					local i = 1
					while stelle < A.bis * gesamt - 4 do
						while i < #p - 1 and weg[i + 1] < stelle do
							i += 1
						end
						local stueck = math.max(weg[i + 1] - weg[i], 1e-6)
						local t = math.clamp((stelle - weg[i]) / stueck, 0, 1)
						local px = p[i].X + (p[i + 1].X - p[i].X) * t
						local pz = p[i].Z + (p[i + 1].Z - p[i].Z) * t
						local dx, dz = (p[i + 1].X - p[i].X) / stueck, (p[i + 1].Z - p[i].Z) / stueck
						for _, seite in SEITEN do
							local quer = halb + A.seite + zw(rng, -0.5, 0.5)
							local laengs = zw(rng, -1.2, 1.2)
							local x = px - dz * quer * seite + dx * laengs
							local z = pz + dx * quer * seite + dz * laengs
							local g = zw(rng, 1, 1.15)
							-- keine Allee-Bäume an fremden Straßen oder in Orten
							local s2 = WK.naechsteStrasse(x, z, 30)
							local zone = WK.zoneAn(x, z)
							local fremd = s2 ~= nil and s2 ~= s
							if not fremd and not (zone and zone.id == "Wackelhausen") then
								vormerken(A.art, x, z, g, 1, "Alleen", nil)
							end
						end
						stelle += A.abstand
					end
				end
			end
		end
	end

	-- Wegränder: Blumen in Flecken, Grasbüschel, im Wald Büsche und Farne als Waldsaum
	local function wegrandVormerken(rng)
		for _, s in WK.Strassen do
			if not s.nurKarte and s.art ~= "Bruecke" then
				local halb = strassenHalb(s)
				local p = s.punkte
				for i = 2, #p - 1, 3 do
					local dx, dz = p[i + 1].X - p[i - 1].X, p[i + 1].Z - p[i - 1].Z
					local l = math.sqrt(dx * dx + dz * dz)
					if l > 0.01 then
						dx, dz = dx / l, dz / l
						for _, seite in SEITEN do
							local wurf = rng:NextNumber()
							local quer = halb + zw(rng, 3.5, 6.5)
							local x = p[i].X - dz * quer * seite
							local z = p[i].Z + dx * quer * seite
							local zone = WK.zoneAn(x, z)
							local s2 = WK.naechsteStrasse(x, z, 30)
							if s2 == s and not (zone and (BEWOHNT[zone.id] or INSEL_IDS[zone.id])) then
								local h = WK.hoehe(x, z)
								local st = steigungBei(x, z)
								local biom = biomFuer(WK.bodenArt(x, z, h, st), zone)
								if biom == "Wald" then
									if wurf < 0.2 then
										vormerken("busch", x, z, zw(rng, 1, 1.4), 3, "Wegrand", nil)
									elseif wurf < 0.4 then
										vormerken("farn", x, z, zw(rng, 0.9, 1.2), 3, "Wegrand", nil)
									end
								elseif biom == "Wiese" then
									local fleck = math.noise(x / 60, z / 60, 3.3)
									if fleck > 0 then
										if wurf < 0.65 then
											vormerken("blumen", x, z, zw(rng, 1.1, 1.35), 3, "Wegrand", nil)
										end
									elseif fleck < -0.3 then
										if wurf < 0.3 then
											vormerken("busch", x, z, zw(rng, 0.9, 1.2), 3, "Wegrand", nil)
										end
									elseif wurf < 0.1 then
										vormerken("gras", x, z, zw(rng, 0.9, 1.2), 4, "Wegrand", nil)
									end
								end
							end
						end
					end
				end
				task.wait()
			end
		end
	end

	-- Ferne Hintergrund-Inseln: nur wenige große Baum-Silhouetten
	local function hintergrundVormerken(rng)
		for _, insel in WK.Hintergrund do
			local ziel = math.clamp(math.floor(insel.r / 34), 6, 9)
			local gesetzt, versuche = 0, 0
			while gesetzt < ziel and versuche < 150 do
				versuche += 1
				local a = zw(rng, 0, math.pi * 2)
				local rr = math.sqrt(rng:NextNumber()) * insel.r * 0.85
				local x, z = insel.x + math.cos(a) * rr, insel.z + math.sin(a) * rr
				local h = WK.hoehe(x, z)
				if h > 4 and h < insel.hoehe * 0.7 then
					local art = if h > 45 or rng:NextNumber() < 0.4 then "tanne" else "waldbaum"
					if vormerken(art, x, z, zw(rng, 2.2, 3), 1, "Hintergrund", nil) then
						gesetzt += 1
					end
				end
			end
		end
	end

	------------------------------------------------------------------
	-- 11.7 Budget und Bau, öffentliche Funktion
	------------------------------------------------------------------

	-- Wählt so viele Standorte aus, dass etwa F_ZIEL Teile entstehen. Wichtiges zuerst (prio 1),
	-- von der ersten Stufe, die nicht mehr ganz passt, bleibt ein zufälliger Anteil.
	local function budgetAuswahl(rng)
		local summe = { 0, 0, 0, 0 }
		for _, k in standorte do
			summe[k.prio] += k.kosten
		end
		local rest = F_ZIEL
		local anteil = {}
		for prio = 1, 4 do
			if summe[prio] <= rest then
				anteil[prio] = 1
				rest -= summe[prio]
			else
				anteil[prio] = math.max(rest, 0) / summe[prio]
				rest = 0
			end
		end
		local auswahl = {}
		for _, k in standorte do
			local a = anteil[k.prio]
			if a >= 1 or rng:NextNumber() < a then
				table.insert(auswahl, k)
			end
		end
		return auswahl, summe
	end

	-- Baut die ausgewählten Standorte in ihre Gegend-Ordner. Hält die harte Grenze F_BUDGET ein.
	local function allesBauen(wurzel: Folder, auswahl, rng): number
		local ordnerNachName = {}
		local function gegendOrdner(name: string): Folder
			local o = ordnerNachName[name]
			if not o then
				o = Instance.new("Folder")
				o.Name = name
				o.Parent = wurzel
				ordnerNachName[name] = o
			end
			return o
		end
		local start = teileGebaut
		local seitPause = 0
		local fehler = 0
		for _, k in auswahl do
			if teileGebaut - start + k.max <= F_BUDGET then
				local vorher = teileGebaut
				local ok, meldung = pcall(BAU[k.art], gegendOrdner(k.gegend), k, rng)
				if not ok then
					fehler += 1
					if fehler <= 3 then
						warn("[Natur] Festland: " .. tostring(k.art) .. " fehlgeschlagen: " .. tostring(meldung))
					end
				end
				seitPause += teileGebaut - vorher
				if seitPause >= F_PAUSE then
					seitPause = 0
					task.wait()
				end
			end
		end
		return teileGebaut - start
	end

	-- Zum Nachprüfen (Selbsttest): die zuletzt gebauten Standorte
	Natur.festlandStandorte = {}

	-- Baut die Natur für Festland, Inseln und Hintergrund-Inseln in ordner.NaturFestland.
	-- hindernisse = Kreise { x, z, r } (von den Zonen), in denen nichts wachsen soll.
	-- Yieldet (task.wait) zwischendurch, deshalb in task.spawn aufrufen. Gibt die Teilezahl zurück.
	function Natur.festland(ordner: Folder, hindernisse: { { x: number, z: number, r: number } }?): number
		local startZeit = os.clock()
		if typeof(ordner) ~= "Instance" then
			warn("[Natur] Festland: kein Ordner übergeben")
			return 0
		end
		local ReplicatedStorage = game:GetService("ReplicatedStorage")
		local shared = ReplicatedStorage:FindFirstChild("Shared")
		local modul = shared and shared:FindFirstChild("Weltkarte")
		if not modul then
			warn("[Natur] Festland: ReplicatedStorage.Shared.Weltkarte fehlt")
			return 0
		end
		local ok, karte = pcall(require, modul)
		if not ok or type(karte) ~= "table" then
			warn("[Natur] Festland: Weltkarte konnte nicht geladen werden: " .. tostring(karte))
			return 0
		end
		WK = karte

		-- Zustand zurücksetzen
		platzRaster = {}
		hindRaster = {}
		hindAnzahl = 0
		standorte = {}
		knotenListe = {}
		bewohntFlaechen = {}
		alleBauflaechen = {}
		INSEL_IDS = {}
		waldZone = WK.zone("Wackelwald")
		for _, insel in WK.Inseln do
			INSEL_IDS[insel.id] = true
		end
		for _, zone in WK.Zonen do
			for _, f in zone.bauflaechen or {} do
				table.insert(alleBauflaechen, f)
			end
			if BEWOHNT[zone.id] or zone.id == "Wackelwald" then
				for _, f in zone.bauflaechen do
					table.insert(bewohntFlaechen, f)
				end
			end
		end
		for _, k in WK.Knoten do
			table.insert(knotenListe, { x = k.x, z = k.z })
		end

		-- Hindernisse der Zonen
		local zahl = 0
		if type(hindernisse) == "table" then
			for _, h in hindernisse do
				if type(h) == "table" and type(h.x) == "number" and type(h.z) == "number" then
					local r = if type(h.r) == "number" then math.max(h.r, 0) else 8
					hindernisEintragen(h.x, h.z, r)
					zahl += 1
				elseif typeof(h) == "Vector3" then
					hindernisEintragen(h.X, h.Z, 10)
					zahl += 1
				end
			end
		end
		hatHindernisse = zahl > 0

		-- Straßenmöbel (Laternen, Wegweiser, Schilder) als kleine Hindernisse, falls schon gebaut.
		-- Der Radius reicht mindestens bis zum entferntesten Teil (z. B. die langen Pfeile der Wegweiser).
		local STRASSEN_MOEBEL = { Laterne = 3.5, Wegweiser = 5, Ortsschild = 4, Strassenschild = 3.5, Absperrung = 4 }
		-- Kleinteile direkt am Fahrbahnrand (Leitplanken mit Pfosten, Leitpfosten, Begrenzungssteine)
		local RAND_MOEBEL = { Leitplanke = 0.6, Pfosten = 0.6, Leitpfosten = 0.6, Begrenzungsstein = 0.8 }
		local strassenOrdner = ordner:FindFirstChild("Strassen")
		if strassenOrdner then
			for _, inst in strassenOrdner:GetDescendants() do
				local r = STRASSEN_MOEBEL[inst.Name]
				local rKlein = RAND_MOEBEL[inst.Name]
				if r and inst:IsA("Model") then
					local teilM = inst:FindFirstChildWhichIsA("BasePart")
					if teilM then
						local p = teilM.Position
						for _, d in inst:GetDescendants() do
							if d:IsA("BasePart") then
								local dx, dz = d.Position.X - p.X, d.Position.Z - p.Z
								r = math.max(r, math.sqrt(dx * dx + dz * dz) + math.max(d.Size.X, d.Size.Z) / 2)
							end
						end
						hindernisEintragen(p.X, p.Z, math.min(r, HIND_RAND))
					end
				elseif rKlein and inst:IsA("BasePart") and inst.Parent and not inst.Parent:IsA("Model") then
					-- lange Teile (Leitplanke) alle ~3 Studs entlang ihrer längsten Achse eintragen
					local s, cf = inst.Size, inst.CFrame
					local laenge, achse = s.X, cf.RightVector
					if s.Y > laenge then
						laenge, achse = s.Y, cf.UpVector
					end
					if s.Z > laenge then
						laenge, achse = s.Z, cf.LookVector
					end
					local stuecke = math.max(1, math.ceil(laenge / 3))
					for i = 0, stuecke do
						local p = cf.Position + achse * ((i / stuecke - 0.5) * laenge)
						hindernisEintragen(p.X, p.Z, rKlein, true)
					end
				end
			end
		end

		local alt = ordner:FindFirstChild("NaturFestland")
		if alt then
			alt:Destroy()
		end
		local wurzel = Instance.new("Folder")
		wurzel.Name = "NaturFestland"
		wurzel.Parent = ordner

		local rng = Random.new(F_STARTWERT)
		local function schritt(name: string, fn: () -> ())
			local okS, fehler = pcall(fn)
			if not okS then
				warn("[Natur] Festland " .. name .. " fehlgeschlagen: " .. tostring(fehler))
			end
		end
		schritt("Straßennähe", naeheAufbauen)
		schritt("Alleen", function()
			alleenVormerken(rng)
		end)
		schritt("Wegränder", function()
			wegrandVormerken(rng)
		end)
		schritt("Festland", function()
			local B = WK.GelaendeBereiche[1]
			rasterVormerken(B.x0, B.z0, B.x1, B.z1, rng)
		end)
		schritt("Inseln", function()
			for _, insel in WK.Inseln do
				local r = insel.r + 25
				rasterVormerken(insel.x - r, insel.z - r, insel.x + r, insel.z + r, rng)
			end
		end)
		schritt("Hintergrund", function()
			hintergrundVormerken(rng)
		end)

		-- Auswahl nach Budget, dann von der Stadt nach außen bauen
		local auswahl, summe = budgetAuswahl(rng)
		table.sort(auswahl, function(a, b)
			return a.pos.X * a.pos.X + a.pos.Z * a.pos.Z < b.pos.X * b.pos.X + b.pos.Z * b.pos.Z
		end)
		local teile = 0
		schritt("Bauen", function()
			teile = allesBauen(wurzel, auswahl, Random.new(F_STARTWERT + 1))
		end)
		Natur.festlandStandorte = auswahl
		print(
			string.format(
				"[Natur] Festland: %d Standorte (Teile je Wichtigkeit %d/%d/%d/%d), %d gebaut, %d Teile, %d Hindernisse, %.1f s",
				#standorte,
				math.floor(summe[1]),
				math.floor(summe[2]),
				math.floor(summe[3]),
				math.floor(summe[4]),
				#auswahl,
				teile,
				hindAnzahl,
				os.clock() - startZeit
			)
		)
		return teile
	end
end

return Natur
