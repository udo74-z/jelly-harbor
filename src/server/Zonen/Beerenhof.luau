-- Beerenhof: der Bauernhof im Westen (Zone x -860..-590, z -230..40, Boden eben auf 12).
--
-- Die Hofstraße endet am Hoftor (-590, 0) im Osten, der Feldweg nach Norden beginnt bei
-- HofNord (-720, -230). Aufteilung (Norden = -Z):
--   * Osten: Hoftor mit Torbogen, Hofladen-Stand mit Briefkasten, Hofweg mit Obstbäumen.
--   * Mitte: Bauernhaus mit Veranda und Vorgarten, Hühnerstall, Gemüsebeet.
--   * Westen: Hofplatz, große beerenrote Scheune mit weißen Kanten, Silo mit Kuppel,
--     Schafweide, Himbeeren südlich der Scheune.
--   * Norden: Erdbeer- und Heidelbeerfelder, Windmühle mit drehenden Flügeln (Tag "Dreht").
--
-- API: Beerenhof.bauen(ordner: Folder) -> ZonenErgebnis (siehe welt-spec.md)

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)

local Beerenhof = {}

----------------------------------------------------------------------
-- Grundwerte und Farben
----------------------------------------------------------------------

local BODEN = 12 -- Geländehöhe der Zone
local WEG = BODEN + 0.3 -- Oberkante von Hofweg und Hofplatz
local MAX_LICHTER = 6

local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- Zylinder stehen sonst liegend
local ACHSE_Z = CFrame.Angles(0, math.rad(90), 0) -- Zylinderachse entlang Z

local FARBE = {
	Rosa = Color3.fromRGB(255, 183, 178),
	Vanille = Color3.fromRGB(255, 241, 168),
	Mint = Color3.fromRGB(181, 234, 215),
	Himmel = Color3.fromRGB(178, 221, 247),
	Lavendel = Color3.fromRGB(226, 194, 255),
	Aprikose = Color3.fromRGB(255, 218, 158),
	Creme = Color3.fromRGB(255, 246, 228),
	Weiss = Color3.fromRGB(250, 248, 242),
	Scheune = Color3.fromRGB(214, 96, 112),
	ScheuneDunkel = Color3.fromRGB(170, 70, 90),
	Dach = Color3.fromRGB(122, 116, 146),
	DachRot = Color3.fromRGB(214, 110, 100),
	Holz = Color3.fromRGB(176, 130, 88),
	HolzHell = Color3.fromRGB(214, 176, 128),
	HolzDunkel = Color3.fromRGB(122, 88, 62),
	Erde = Color3.fromRGB(150, 110, 78),
	Weg = Color3.fromRGB(206, 178, 132),
	Kies = Color3.fromRGB(222, 206, 176),
	Stein = Color3.fromRGB(196, 188, 182),
	Glas = Color3.fromRGB(184, 222, 242),
	Metall = Color3.fromRGB(150, 156, 176),
	MetallHell = Color3.fromRGB(206, 212, 226),
	Dunkel = Color3.fromRGB(78, 84, 108),
	Heu = Color3.fromRGB(240, 210, 120),
	HeuDunkel = Color3.fromRGB(214, 180, 96),
	Laub = Color3.fromRGB(128, 198, 112),
	LaubDunkel = Color3.fromRGB(98, 172, 108),
	Busch = Color3.fromRGB(96, 168, 96),
	Stamm = Color3.fromRGB(150, 110, 80),
	Lampe = Color3.fromRGB(255, 226, 150),
	Rot = Color3.fromRGB(232, 84, 96),
	Erdbeere = Color3.fromRGB(240, 70, 92),
	Heidelbeere = Color3.fromRGB(96, 110, 200),
	Himbeere = Color3.fromRGB(236, 96, 150),
	Orange = Color3.fromRGB(250, 160, 80),
	SchildBlau = Color3.fromRGB(66, 98, 156),
	Wolle = Color3.fromRGB(252, 250, 246),
}

-- Dekoteile: keine Kollision, keine Abfragen
local DEKO = { CanCollide = false, CanQuery = false, CanTouch = false }

----------------------------------------------------------------------
-- Hilfsfunktionen
----------------------------------------------------------------------

local zaehler = { teile = 0, lichter = 0 }

-- Führt eine Bau-Funktion aus. Ein Fehler wird gemeldet, der Rest wird trotzdem gebaut.
local function sicher(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[Beerenhof] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
	end
end

-- Legt ein Teil an. klasse: "Part", "WedgePart", "CornerWedgePart". form: Enum.PartType oder nil.
local function neuesTeil(
	klasse: string,
	form: Enum.PartType?,
	parent: Instance,
	name: string,
	groesse: Vector3,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	extra: { [string]: any }?
): BasePart
	local p = Instance.new(klasse) :: any
	p.Anchored = true
	p.Name = name
	if form then
		p.Shape = form -- vor Size setzen
	end
	p.Size = groesse
	p.CFrame = cf
	p.Color = farbe
	p.Material = material or Enum.Material.SmoothPlastic
	if klasse == "Part" then
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
	end
	if math.max(groesse.X, groesse.Y, groesse.Z) < 2 then
		p.CastShadow = false
	end
	if extra then
		for k, v in extra do
			p[k] = v
		end
	end
	p.Parent = parent
	zaehler.teile += 1
	return p
end

local function block(parent, name, groesse: Vector3, cf: CFrame, farbe: Color3, material: Enum.Material?, extra)
	return neuesTeil("Part", nil, parent, name, groesse, cf, farbe, material, extra)
end

-- WedgePart: volle Höhe an der lokalen +Z-Seite, die Schräge fällt nach -Z ab
local function keil(parent, name, groesse: Vector3, cf: CFrame, farbe: Color3, material: Enum.Material?, extra)
	return neuesTeil("WedgePart", nil, parent, name, groesse, cf, farbe, material, extra)
end

local function kugel(parent, name, d: number, pos: Vector3, farbe: Color3, material: Enum.Material?, extra)
	return neuesTeil(
		"Part",
		Enum.PartType.Ball,
		parent,
		name,
		Vector3.new(d, d, d),
		CFrame.new(pos),
		farbe,
		material,
		extra
	)
end

-- Zylinder, dessen Achse die lokale X-Achse von cf ist
local function walze(
	parent,
	name,
	laenge: number,
	d: number,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	extra
)
	return neuesTeil(
		"Part",
		Enum.PartType.Cylinder,
		parent,
		name,
		Vector3.new(laenge, d, d),
		cf,
		farbe,
		material,
		extra
	)
end

-- Stehender Zylinder, mitte = Mittelpunkt
local function saeule(
	parent,
	name,
	hoehe: number,
	d: number,
	mitte: Vector3,
	farbe: Color3,
	material: Enum.Material?,
	extra
)
	return walze(parent, name, hoehe, d, CFrame.new(mitte) * AUFRECHT, farbe, material, extra)
end

-- Rundliches Teil (Ellipsoid) über ein SpecialMesh. Kollision bleibt ein Quader, daher nur Deko.
local function ei(parent, name, groesse: Vector3, cf: CFrame, farbe: Color3, material: Enum.Material?)
	local p = block(parent, name, groesse, cf, farbe, material, DEKO)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

-- Zylinder von a nach b (z. B. Rohr, Strebe, Seil)
local function stange(parent, name, a: Vector3, b: Vector3, d: number, farbe: Color3, material: Enum.Material?, extra)
	local mitte = (a + b) / 2
	local laenge = (b - a).Magnitude
	local richtung = (b - a).Unit
	local hilf = if math.abs(richtung.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
	local hoch = richtung:Cross(hilf).Unit
	local cf = CFrame.fromMatrix(mitte, richtung, hoch)
	return walze(parent, name, laenge, d, cf, farbe, material, extra)
end

-- Dünne Dachfläche: traufe und first sind Punkte auf der Mittellinie (gleiches X), die Fläche
-- reicht laenge/2 nach beiden Seiten in X und ueberstand über die Traufe hinaus. Die Oberseite
-- liegt genau auf der Linie Traufe-First.
local function dachflaeche(
	parent,
	name,
	traufe: Vector3,
	first: Vector3,
	laenge: number,
	ueberstand: number,
	farbe: Color3,
	material: Enum.Material?
)
	local d = (first - traufe).Unit
	local n = d:Cross(Vector3.xAxis)
	if n.Y < 0 then
		n = -n
	end
	local a = traufe - d * ueberstand
	local dicke = 0.8
	local mitte = (a + first) / 2 - n * (dicke / 2)
	local cf = CFrame.fromMatrix(mitte, Vector3.xAxis, n)
	return neuesTeil("Part", nil, parent, name, Vector3.new(laenge, dicke, (first - a).Magnitude), cf, farbe, material)
end

local function modell(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function markiere(inst: Instance, tag: string)
	pcall(function()
		CollectionService:AddTag(inst, tag)
	end)
end

-- Modelle, die der Client bewegt, sollen beim Streaming vollständig ankommen
local function alsGanzes(m: Model)
	pcall(function()
		(m :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
end

-- Lampenkopf, der nachts leuchtet (Atmosphaere schaltet Material und Licht um)
local function nachtlicht(p: BasePart, reichweite: number?, farbe: Color3?)
	markiere(p, "Nachtlicht")
	if reichweite and zaehler.lichter < MAX_LICHTER then
		zaehler.lichter += 1
		local licht = Instance.new("PointLight")
		licht.Range = math.min(reichweite, 40)
		licht.Brightness = 1.4
		licht.Color = farbe or Color3.fromRGB(255, 214, 150)
		licht.Shadows = false
		licht.Enabled = false -- tagsüber aus
		licht.Parent = p
	end
	return p
end

-- Fensterscheibe, die nachts warm leuchtet
local function fensterLicht(p: BasePart)
	p:SetAttribute("TagFarbe", p.Color)
	markiere(p, "Fensterlicht")
end

-- Schrift auf einer Seite eines Teils
local function schrift(p: BasePart, text: string, farbe: Color3, seite: Enum.NormalId?, schriftart: Enum.Font?)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Schrift"
	gui.Face = seite or Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0.4
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(0.94, 0.86)
	label.Position = UDim2.fromScale(0.03, 0.07)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = schriftart or Enum.Font.FredokaOne
	label.TextColor3 = farbe
	label.Parent = gui
	gui.Parent = p
	return gui
end

local function boden(x: number, z: number): number
	return Weltkarte.hoehe(x, z)
end

----------------------------------------------------------------------
-- Ergebnis-Sammler
----------------------------------------------------------------------

local briefkaesten: { BasePart } = {}
local parkplaetze: { { cf: CFrame, art: string? } } = {}
local wegpunkte: { Vector3 } = {}
local hindernisse: { { x: number, z: number, r: number } } = {}

local function parkplatz(pos: Vector3, blick: Vector3, art: string)
	local richtung = Vector3.new(blick.X, 0, blick.Z).Unit
	table.insert(parkplaetze, { cf = CFrame.lookAt(pos, pos + richtung), art = art })
end

local function wegpunkt(x: number, y: number, z: number)
	table.insert(wegpunkte, Vector3.new(x, y + 0.5, z))
end

----------------------------------------------------------------------
-- Lageplan (Rechtecke, damit sich nichts überschneidet)
----------------------------------------------------------------------

local PLAN = {
	Hofweg = { x0 = -704, x1 = -592, z0 = -7, z1 = 7 },
	Hofplatz = { x0 = -800, x1 = -700, z0 = -58, z1 = 12 },
	Feldweg = { x0 = -725, x1 = -715, z0 = -232, z1 = -58 },
	Haus = { x0 = -700, x1 = -656, z0 = -112, z1 = -80 },
	Scheune = { x0 = -852, x1 = -802, z0 = -46, z1 = -6 },
	Silo = { x = -824, z = -80, d = 13 },
	Muehle = { x = -822, z = -190 },
	Erdbeeren = { x0 = -704, x1 = -618, z0 = -214, z1 = -132 },
	Heidelbeeren = { x0 = -800, x1 = -738, z0 = -214, z1 = -146 },
	Himbeeren = { x0 = -850, x1 = -772, z0 = 18, z1 = 36 },
	Weide = { x0 = -800, x1 = -740, z0 = -128, z1 = -68 },
	Stall = { x0 = -648, x1 = -630, z0 = -110, z1 = -96 },
	Auslauf = { x0 = -652, x1 = -620, z0 = -92, z1 = -68 },
	Gemuese = { x0 = -650, x1 = -616, z0 = -54, z1 = -26 },
	Laden = { x = -616, z = 19 },
}

----------------------------------------------------------------------
-- Kleine Bauteile: Zäune, Laternen, Bäume, Heuballen, Fässer, Kisten, Briefkasten
----------------------------------------------------------------------

-- Holzzaun (Pfosten und zwei Latten) von a nach b; Boden-Punkte, nur X/Z zählen
local function holzzaun(m: Instance, ax: number, az: number, bx: number, bz: number)
	local laenge = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
	if laenge < 0.5 then
		return
	end
	local felder = math.max(1, math.floor(laenge / 6 + 0.5))
	for i = 0, felder do
		local t = i / felder
		local x, z = ax + (bx - ax) * t, az + (bz - az) * t
		local y = boden(x, z)
		block(
			m,
			"Zaunpfosten",
			Vector3.new(0.6, 4.2, 0.6),
			CFrame.new(x, y + 1.6, z),
			FARBE.HolzDunkel,
			Enum.Material.Wood
		)
	end
	local a = Vector3.new(ax, boden(ax, az), az)
	local b = Vector3.new(bx, boden(bx, bz), bz)
	local richtung = (b - a).Unit
	for _, h in { 1.3, 2.8 } do
		local mitte = (a + b) / 2 + Vector3.new(0, h, 0)
		block(
			m,
			"Zaunlatte",
			Vector3.new(laenge + 0.4, 0.45, 0.25),
			CFrame.lookAt(mitte, mitte + richtung) * CFrame.Angles(0, math.rad(90), 0),
			FARBE.Holz,
			Enum.Material.Wood
		)
	end
end

-- Weißer Lattenzaun (einzelne Latten mit runder Spitze) von a nach b
local function lattenzaun(m: Instance, ax: number, az: number, bx: number, bz: number)
	local a = Vector3.new(ax, boden(ax, az), az)
	local b = Vector3.new(bx, boden(bx, bz), bz)
	local laenge = (b - a).Magnitude
	local richtung = (b - a).Unit
	local quer = CFrame.lookAt(Vector3.zero, richtung) * CFrame.Angles(0, math.rad(90), 0)
	local mitte = (a + b) / 2
	block(m, "Querlatte", Vector3.new(laenge, 0.3, 0.2), quer + mitte + Vector3.new(0, 1.9, 0), FARBE.Weiss, nil, DEKO)
	local latten = math.max(2, math.floor(laenge / 1.1))
	for i = 0, latten do
		local p = a:Lerp(b, i / latten)
		block(m, "Latte", Vector3.new(0.5, 2.6, 0.18), quer + p + Vector3.new(0, 1.1, 0.0), FARBE.Weiss)
		if i % 2 == 0 then
			kugel(m, "Lattenspitze", 0.5, p + Vector3.new(0, 2.45, 0), FARBE.Weiss, nil, DEKO)
		end
	end
end

-- Bauernlaterne: Holzpfahl mit Arm und Laterne (Nachtlicht)
local function laterne(m: Instance, x: number, z: number, blick: Vector3, mitLicht: boolean)
	local y = boden(x, z)
	local l = modell("Laterne", m)
	block(l, "Pfahl", Vector3.new(0.8, 9.4, 0.8), CFrame.new(x, y + 4.3, z), FARBE.HolzDunkel, Enum.Material.Wood)
	local arm = Vector3.new(x, y + 8.6, z) + blick * 1.2
	block(
		l,
		"Arm",
		Vector3.new(0.4, 0.4, 2.4),
		CFrame.lookAt(arm, arm + blick),
		FARBE.HolzDunkel,
		Enum.Material.Wood,
		DEKO
	)
	local kopf = Vector3.new(x, y + 7.4, z) + blick * 2.2
	block(
		l,
		"Laternendach",
		Vector3.new(1.4, 0.3, 1.4),
		CFrame.new(kopf + Vector3.new(0, 0.95, 0)),
		FARBE.Dunkel,
		nil,
		DEKO
	)
	local glas = block(l, "Laterne", Vector3.new(1, 1.5, 1), CFrame.new(kopf), FARBE.Lampe, nil, DEKO)
	nachtlicht(glas, if mitLicht then 26 else nil)
	block(
		l,
		"Laternenboden",
		Vector3.new(1.2, 0.25, 1.2),
		CFrame.new(kopf - Vector3.new(0, 0.85, 0)),
		FARBE.Dunkel,
		nil,
		DEKO
	)
end

-- Obstbaum: Stamm, runde Krone, Früchte
local function obstbaum(m: Instance, x: number, z: number, groesse: number, frucht: Color3?)
	local y = boden(x, z)
	local b = modell("Baum", m)
	local stammH = 4.6 * groesse
	saeule(
		b,
		"Stamm",
		stammH + 0.6,
		1 * groesse,
		Vector3.new(x, y + stammH / 2 - 0.3, z),
		FARBE.Stamm,
		Enum.Material.Wood
	)
	local k = Vector3.new(x, y + stammH + 2.4 * groesse, z)
	kugel(b, "Krone", 6.6 * groesse, k, FARBE.Laub, nil, { CanCollide = false })
	kugel(b, "Krone", 4.6 * groesse, k + Vector3.new(2.4, -0.8, 1) * groesse, FARBE.LaubDunkel, nil, DEKO)
	kugel(b, "Krone", 4.2 * groesse, k + Vector3.new(-2, 0.5, -1.6) * groesse, FARBE.LaubDunkel, nil, DEKO)
	if frucht then
		for i = 1, 5 do
			local w = i * 1.26
			local p = k + Vector3.new(math.cos(w) * 3.1, math.sin(i * 2.1) * 1.4 - 0.4, math.sin(w) * 3.1) * groesse
			kugel(b, "Frucht", 0.8, p, frucht, nil, DEKO)
		end
	end
	table.insert(hindernisse, { x = x, z = z, r = 4 * groesse })
end

-- Runder Heuballen (liegend), pos = Bodenpunkt
local function heuballen(m: Instance, pos: Vector3, drehung: number)
	local cf = CFrame.new(pos + Vector3.new(0, 2.1, 0)) * CFrame.Angles(0, drehung, 0)
	walze(m, "Heuballen", 4, 4.6, cf, FARBE.Heu, Enum.Material.Fabric)
	walze(m, "Heuseite", 4.1, 3.4, cf, FARBE.HeuDunkel, Enum.Material.Fabric, DEKO)
	walze(m, "Band", 0.3, 4.7, cf * CFrame.new(0.9, 0, 0), FARBE.Rosa, nil, DEKO)
end

-- Eckiger Heuballen, cf = Mitte
local function heukiste(m: Instance, cf: CFrame)
	block(m, "Heuballen", Vector3.new(4, 2, 2.4), cf, FARBE.Heu, Enum.Material.Fabric)
	for _, dx in { -1, 1 } do
		block(m, "Schnur", Vector3.new(0.15, 2.04, 2.44), cf * CFrame.new(dx, 0, 0), FARBE.HeuDunkel, nil, DEKO)
	end
end

local function fass(m: Instance, pos: Vector3, farbe: Color3)
	saeule(m, "Fass", 3.2, 2.4, pos + Vector3.new(0, 1.6, 0), farbe, Enum.Material.WoodPlanks)
	for _, dy in { 0.6, 2.6 } do
		saeule(m, "Fassreifen", 0.25, 2.5, pos + Vector3.new(0, dy, 0), FARBE.Dunkel, nil, DEKO)
	end
end

local function kiste(m: Instance, cf: CFrame, inhalt: Color3?)
	block(m, "Kiste", Vector3.new(2.6, 1.6, 1.8), cf, FARBE.HolzHell, Enum.Material.WoodPlanks)
	if inhalt then
		for i = -1, 1 do
			kugel(m, "Beere", 0.8, (cf * CFrame.new(i * 0.75, 0.75, 0)).Position, inhalt, nil, DEKO)
		end
	end
end

local function briefkasten(parent: Instance, pos: Vector3, blick: Vector3, nummer: number, farbe: Color3)
	local m = modell("Briefkasten" .. nummer, parent)
	local cf = CFrame.lookAt(pos, pos + blick)
	block(
		m,
		"Pfosten",
		Vector3.new(0.5, 1.6, 0.5),
		CFrame.new(pos + Vector3.new(0, 0.5, 0)),
		FARBE.HolzDunkel,
		Enum.Material.Wood,
		DEKO
	)
	local kasten = block(m, "Briefkasten", Vector3.new(2, 2.4, 2.4), cf * CFrame.new(0, 2.3, 0), farbe)
	kasten:SetAttribute("HausNr", nummer)
	-- Deckel 0,1 kürzer als der Kasten: sonst liegen seine Stirnseiten genau auf Vorder- und Rückseite (Flackern)
	walze(m, "Deckel", 2.3, 2, cf * CFrame.new(0, 3.3, 0) * CFrame.Angles(0, math.rad(90), 0), FARBE.Weiss, nil, DEKO)
	block(m, "Schlitz", Vector3.new(1.2, 0.18, 0.1), cf * CFrame.new(0, 3, -1.22), FARBE.Dunkel, nil, DEKO)
	block(m, "Faehnchen", Vector3.new(0.15, 1.1, 0.6), cf * CFrame.new(1.1, 3.4, 0.3), FARBE.Rot, nil, DEKO)
	schrift(kasten, tostring(nummer), FARBE.SchildBlau, Enum.NormalId.Front)
	table.insert(briefkaesten, kasten :: BasePart)
	return kasten
end

----------------------------------------------------------------------
-- Hofweg, Hofplatz, Feldweg und Hoftor
----------------------------------------------------------------------

local function flaeche(m: Instance, name: string, r, oben: number, farbe: Color3, material: Enum.Material)
	block(
		m,
		name,
		Vector3.new(r.x1 - r.x0, 1, r.z1 - r.z0),
		CFrame.new((r.x0 + r.x1) / 2, oben - 0.5, (r.z0 + r.z1) / 2),
		farbe,
		material
	)
end

local function baueWege(ordner: Instance)
	local m = modell("Wege", ordner)
	flaeche(m, "Hofweg", PLAN.Hofweg, WEG, FARBE.Weg, Enum.Material.Ground)
	flaeche(m, "Hofplatz", PLAN.Hofplatz, WEG - 0.02, FARBE.Kies, Enum.Material.Sand)
	flaeche(m, "Feldweg", PLAN.Feldweg, WEG - 0.04, FARBE.Weg, Enum.Material.Ground)
	-- Grasstreifen in der Mitte des Feldwegs
	local F = PLAN.Feldweg
	block(
		m,
		"Grasstreifen",
		Vector3.new(1.6, 0.2, F.z1 - F.z0 - 4),
		CFrame.new((F.x0 + F.x1) / 2, WEG + 0.02, (F.z0 + F.z1) / 2),
		FARBE.Laub,
		Enum.Material.Grass,
		DEKO
	)
	-- Runder Platz am Hoftor, damit die schräg ankommende Hofstraße weich anschließt
	local tx, tz = -592, 0
	walze(
		m,
		"Torplatz",
		1,
		22,
		CFrame.new(tx, boden(tx, tz) + 0.3 - 0.5, tz) * AUFRECHT,
		FARBE.Weg,
		Enum.Material.Ground
	)
	-- Weg vom Hofweg zum Bauernhaus und Pfad zum Gemüsegarten
	block(m, "Hausweg", Vector3.new(4, 1, 65), CFrame.new(-678, WEG - 0.52, -39.5), FARBE.Kies, Enum.Material.Sand)

	-- Hoftor: zwei Holzpfosten mit Querbalken und Schild "Beerenhof"
	local tor = modell("Hoftor", ordner)
	local gx = -604
	for _, z in { -10.5, 10.5 } do
		local y = boden(gx, z)
		block(
			tor,
			"Torpfosten",
			Vector3.new(1.6, 15, 1.6),
			CFrame.new(gx, y + 6.5, z),
			FARBE.HolzDunkel,
			Enum.Material.Wood
		)
		kugel(tor, "Torkugel", 1.8, Vector3.new(gx, y + 14.6, z), FARBE.Erdbeere)
		block(
			tor,
			"Strebe",
			Vector3.new(0.5, 4.2, 0.5),
			CFrame.new(gx, y + 10.6, z - math.sign(z) * 1.5) * CFrame.Angles(math.rad(45) * math.sign(z), 0, 0),
			FARBE.HolzDunkel,
			Enum.Material.Wood,
			DEKO
		)
	end
	local yb = boden(gx, 0) + 12.4
	block(tor, "Torbalken", Vector3.new(1.2, 1.2, 24), CFrame.new(gx, yb, 0), FARBE.HolzDunkel, Enum.Material.Wood)
	local schildPos = Vector3.new(gx, yb - 2.3, 0)
	local schild = block(
		tor,
		"Hofschild",
		Vector3.new(16, 3, 0.5),
		CFrame.lookAt(schildPos, schildPos + Vector3.xAxis),
		FARBE.Creme,
		Enum.Material.WoodPlanks
	)
	schrift(schild, "🍓 Beerenhof 🫐", FARBE.Scheune, Enum.NormalId.Front)
	schrift(schild, "🍓 Beerenhof 🫐", FARBE.Scheune, Enum.NormalId.Back)
	for _, dz in { -6, 6 } do
		block(tor, "Kette", Vector3.new(0.2, 1.4, 0.2), CFrame.new(gx, yb - 1.1, dz), FARBE.Dunkel, nil, DEKO)
	end
	-- Erdbeere oben auf dem Torbalken
	kugel(tor, "Torbeere", 2.6, Vector3.new(gx, yb + 1.9, 0), FARBE.Erdbeere)
	ei(tor, "Beerenblatt", Vector3.new(2.6, 0.6, 2.6), CFrame.new(gx, yb + 3.2, 0), FARBE.Laub)

	-- Wegpunkte
	for x = -690, -610, 20 do
		wegpunkt(x, WEG, -4)
		wegpunkt(x, WEG, 4)
	end
	for z = -220, -70, 30 do
		wegpunkt(-720, WEG, z)
	end
	wegpunkt(-750, WEG, -20)
	wegpunkt(-678, WEG, -40)
end

----------------------------------------------------------------------
-- Bauernhaus mit Veranda, Gauben, Schornstein und Vorgarten
----------------------------------------------------------------------

-- Fenster mit Rahmen, Sprosse, Läden und (optional) Blumenkasten; cf zeigt nach außen
local function hausfenster(m: Instance, cf: CFrame, breite: number, hoehe: number, blumen: boolean)
	block(m, "Fensterrahmen", Vector3.new(breite + 0.6, hoehe + 0.6, 0.3), cf, FARBE.Weiss, nil, DEKO)
	local glas = block(
		m,
		"Fenster",
		Vector3.new(breite, hoehe, 0.3),
		cf * CFrame.new(0, 0, -0.06),
		FARBE.Glas,
		Enum.Material.Glass,
		DEKO
	)
	fensterLicht(glas)
	block(m, "Sprosse", Vector3.new(0.25, hoehe, 0.2), cf * CFrame.new(0, 0, -0.22), FARBE.Weiss, nil, DEKO)
	for _, s in { -1, 1 } do
		block(
			m,
			"Fensterladen",
			Vector3.new(breite * 0.5, hoehe + 0.4, 0.2),
			cf * CFrame.new(s * (breite * 0.75 + 0.45), 0, -0.05),
			FARBE.Himmel,
			nil,
			DEKO
		)
	end
	if blumen then
		block(
			m,
			"Blumenkasten",
			Vector3.new(breite + 0.6, 0.7, 0.8),
			cf * CFrame.new(0, -hoehe / 2 - 0.5, -0.5),
			FARBE.HolzHell,
			Enum.Material.WoodPlanks,
			DEKO
		)
		local farben = { FARBE.Erdbeere, FARBE.Lavendel, FARBE.Vanille }
		for i = -1, 1 do
			kugel(
				m,
				"Blume",
				0.8,
				(cf * CFrame.new(i * breite * 0.32, -hoehe / 2 - 0.05, -0.5)).Position,
				farben[i + 2],
				nil,
				DEKO
			)
		end
	end
end

local function baueBauernhaus(ordner: Instance)
	local m = modell("Bauernhaus", ordner)
	local H = PLAN.Haus
	local w, t = H.x1 - H.x0, H.z1 - H.z0
	local mx, mz = (H.x0 + H.x1) / 2, (H.z0 + H.z1) / 2
	local y0 = BODEN + 0.8
	local wandH = 18
	block(
		m,
		"Sockel",
		Vector3.new(w + 0.4, 2.8, t + 0.4),
		CFrame.new(mx, BODEN - 0.6, mz),
		FARBE.Stein,
		Enum.Material.Cobblestone
	)
	block(m, "Hauswand", Vector3.new(w, wandH, t), CFrame.new(mx, y0 + wandH / 2, mz), FARBE.Vanille)
	-- waagrechte Leisten (Holzoptik) auf allen Seiten
	local leiste = FARBE.Vanille:Lerp(FARBE.Holz, 0.18)
	for y = y0 + 2, y0 + wandH - 1, 2 do
		block(m, "Leiste", Vector3.new(w + 0.2, 0.22, t + 0.2), CFrame.new(mx, y, mz), leiste, nil, DEKO)
	end
	for _, ex in { -1, 1 } do
		for _, ez in { -1, 1 } do
			block(
				m,
				"Eckbrett",
				Vector3.new(1, wandH, 1),
				CFrame.new(mx + ex * (w / 2 - 0.3), y0 + wandH / 2, mz + ez * (t / 2 - 0.3)),
				FARBE.Weiss,
				nil,
				DEKO
			)
		end
	end
	block(m, "Gurtgesims", Vector3.new(w + 0.6, 0.5, t + 0.6), CFrame.new(mx, y0 + 9, mz), FARBE.Weiss, nil, DEKO)

	-- Satteldach (First entlang X), Giebeldreiecke in Wandfarbe
	local dachH = 10
	local wandOben = y0 + wandH
	local first = Vector3.new(mx, wandOben + dachH, mz)
	for _, s in { -1, 1 } do
		dachflaeche(
			m,
			"Dach",
			Vector3.new(mx, wandOben, mz + s * t / 2),
			first,
			w + 3,
			2.2,
			FARBE.DachRot,
			Enum.Material.Slate
		)
	end
	-- Giebeldreiecke in Wandfarbe (knapp unter den Dachflächen)
	local gT, gH = t / 2 - 0.2, dachH - 0.4
	keil(m, "Giebel", Vector3.new(w, gH, gT), CFrame.new(mx, wandOben + gH / 2, mz - gT / 2), FARBE.Vanille)
	keil(
		m,
		"Giebel",
		Vector3.new(w, gH, gT),
		CFrame.new(mx, wandOben + gH / 2, mz + gT / 2) * CFrame.Angles(0, math.pi, 0),
		FARBE.Vanille
	)
	walze(m, "First", w + 3.4, 1.1, CFrame.new(mx, wandOben + dachH + 0.15, mz), FARBE.Weiss, nil, DEKO)
	-- Rundfenster in den Giebeln
	for _, s in { -1, 1 } do
		local p = Vector3.new(mx + s * (w / 2 + 0.1), y0 + wandH + 3.6, mz)
		walze(m, "Giebelrahmen", 0.3, 3.4, CFrame.new(p), FARBE.Weiss, nil, DEKO)
		local g = walze(
			m,
			"Giebelfenster",
			0.4,
			2.6,
			CFrame.new(p + Vector3.new(s * 0.05, 0, 0)),
			FARBE.Glas,
			Enum.Material.Glass,
			DEKO
		)
		fensterLicht(g)
	end
	-- Schornstein auf der Nordseite
	local sx, sz = mx + 12, mz - 6
	block(
		m,
		"Schornstein",
		Vector3.new(3, 9, 3),
		CFrame.new(sx, y0 + wandH + dachH - 1, sz),
		FARBE.ScheuneDunkel,
		Enum.Material.Brick
	)
	block(
		m,
		"Schornsteinkopf",
		Vector3.new(3.6, 0.6, 3.6),
		CFrame.new(sx, y0 + wandH + dachH + 3.6, sz),
		FARBE.Stein,
		nil,
		DEKO
	)
	-- Gauben auf der Südseite
	for _, dx in { -11, 11 } do
		local gx = mx + dx
		local gz = mz + 7.5
		local gy = y0 + wandH + 3.2
		block(m, "Gaube", Vector3.new(5, 4.4, 6), CFrame.new(gx, gy, gz), FARBE.Vanille)
		keil(
			m,
			"Gaubendach",
			Vector3.new(6, 2.2, 3.4),
			CFrame.new(gx - 1.5, gy + 3.3, gz + 0.3) * CFrame.Angles(0, math.rad(90), 0),
			FARBE.DachRot,
			Enum.Material.Slate
		)
		keil(
			m,
			"Gaubendach",
			Vector3.new(6, 2.2, 3.4),
			CFrame.new(gx + 1.5, gy + 3.3, gz + 0.3) * CFrame.Angles(0, math.rad(-90), 0),
			FARBE.DachRot,
			Enum.Material.Slate
		)
		local fcf = CFrame.lookAt(Vector3.new(gx, gy, gz + 3.05), Vector3.new(gx, gy, gz + 4))
		block(m, "Fensterrahmen", Vector3.new(3, 2.8, 0.3), fcf, FARBE.Weiss, nil, DEKO)
		local glas = block(
			m,
			"Fenster",
			Vector3.new(2.4, 2.2, 0.3),
			fcf * CFrame.new(0, 0, -0.06),
			FARBE.Glas,
			Enum.Material.Glass,
			DEKO
		)
		fensterLicht(glas)
	end

	-- Fenster: Süden (Front), Norden, Osten, Westen
	local front = H.z1
	for stock = 0, 1 do
		local fy = y0 + 4.6 + stock * 9
		for _, dx in { -17, -9.5, 9.5, 17, if stock == 1 then 0 else nil } do
			if dx then
				hausfenster(
					m,
					CFrame.lookAt(Vector3.new(mx + dx, fy, front + 0.1), Vector3.new(mx + dx, fy, front + 1)),
					3.4,
					4.4,
					stock == 0
				)
			end
		end
		for _, dx in { -13, 0, 13 } do
			hausfenster(
				m,
				CFrame.lookAt(Vector3.new(mx + dx, fy, H.z0 - 0.1), Vector3.new(mx + dx, fy, H.z0 - 1)),
				3.4,
				4.4,
				false
			)
		end
		for _, s in { -1, 1 } do
			hausfenster(
				m,
				CFrame.lookAt(Vector3.new(mx + s * (w / 2 + 0.1), fy, mz), Vector3.new(mx + s * (w / 2 + 1), fy, mz)),
				3.4,
				4.4,
				stock == 0
			)
		end
	end
	-- Haustür mit Fensterchen, Lampe
	local tcf = CFrame.lookAt(Vector3.new(mx, y0 + 3.6, front + 0.1), Vector3.new(mx, y0 + 3.6, front + 1))
	block(m, "Tuerrahmen", Vector3.new(4.4, 7.8, 0.3), tcf * CFrame.new(0, 0.3, 0), FARBE.Weiss, nil, DEKO)
	block(m, "Haustuer", Vector3.new(3.6, 7.2, 0.3), tcf * CFrame.new(0, 0, -0.08), FARBE.Himmel, nil, DEKO)
	local tf = block(
		m,
		"Tuerfenster",
		Vector3.new(1.6, 1.6, 0.2),
		tcf * CFrame.new(0, 2, -0.22),
		FARBE.Glas,
		Enum.Material.Glass,
		DEKO
	)
	fensterLicht(tf)
	kugel(m, "Klinke", 0.45, (tcf * CFrame.new(1.2, -0.3, -0.35)).Position, FARBE.Vanille, nil, DEKO)
	local lampe =
		block(m, "Tuerlampe", Vector3.new(0.9, 1.3, 0.9), tcf * CFrame.new(-3, 1.8, -0.45), FARBE.Lampe, nil, DEKO)
	nachtlicht(lampe, 24)

	-- Veranda über die ganze Front: Boden, Pfosten, Geländer, Dach, Stufen
	local vT = 8
	local vz = front + vT / 2
	local vOben = y0 + 0.2
	block(
		m,
		"Verandaboden",
		Vector3.new(w + 1, vOben - (BODEN - 1), vT),
		CFrame.new(mx, (vOben + BODEN - 1) / 2, vz),
		FARBE.HolzHell,
		Enum.Material.WoodPlanks
	)
	local pfostenX = { -21.6, -14.4, -7.2, 7.2, 14.4, 21.6 }
	for _, dx in pfostenX do
		block(
			m,
			"Verandapfosten",
			Vector3.new(0.8, 8.6, 0.8),
			CFrame.new(mx + dx, vOben + 4.3, front + vT - 0.6),
			FARBE.Weiss
		)
	end
	-- Geländer mit Stäben, Lücke in der Mitte für die Treppe
	for _, seite in { -1, 1 } do
		local xa, xb = mx + seite * 2.6, mx + seite * 21.6
		local z = front + vT - 0.6
		block(
			m,
			"Handlauf",
			Vector3.new(math.abs(xb - xa), 0.35, 0.5),
			CFrame.new((xa + xb) / 2, vOben + 3, z),
			FARBE.Weiss,
			nil,
			DEKO
		)
		block(
			m,
			"Unterlauf",
			Vector3.new(math.abs(xb - xa), 0.3, 0.4),
			CFrame.new((xa + xb) / 2, vOben + 0.6, z),
			FARBE.Weiss,
			nil,
			DEKO
		)
		for x = math.min(xa, xb) + 0.9, math.max(xa, xb) - 0.5, 1.4 do
			block(
				m,
				"Gelaenderstab",
				Vector3.new(0.25, 2.3, 0.25),
				CFrame.new(x, vOben + 1.8, z),
				FARBE.Weiss,
				nil,
				DEKO
			)
		end
	end
	keil(
		m,
		"Verandadach",
		Vector3.new(w + 1.6, 1.8, vT + 1),
		CFrame.new(mx, vOben + 9.5, front + (vT + 1) / 2) * CFrame.Angles(0, math.pi, 0),
		FARBE.DachRot,
		Enum.Material.Slate
	)
	block(
		m,
		"Verandatraufe",
		Vector3.new(w + 1.8, 0.5, 0.6),
		CFrame.new(mx, vOben + 8.6, front + vT + 0.3),
		FARBE.Weiss,
		nil,
		DEKO
	)
	for i = 1, 3 do
		local h = vOben - i * (vOben - WEG) / 3
		block(
			m,
			"Stufe",
			Vector3.new(5, h - (BODEN - 1), 1.2),
			CFrame.new(mx, (h + BODEN - 1) / 2, front + vT + 0.6 + (i - 1) * 1.2),
			FARBE.HolzHell,
			Enum.Material.WoodPlanks
		)
	end
	-- Schaukelbank am Ostende der Veranda
	local bx, bz = mx + 15, front + 2.2
	block(m, "Schaukelsitz", Vector3.new(5, 0.4, 1.6), CFrame.new(bx, vOben + 1.8, bz), FARBE.Mint, nil, DEKO)
	block(m, "Schaukellehne", Vector3.new(5, 1.8, 0.3), CFrame.new(bx, vOben + 2.8, bz - 0.8), FARBE.Mint, nil, DEKO)
	for _, dx in { -2.3, 2.3 } do
		block(m, "Kette", Vector3.new(0.12, 7, 0.12), CFrame.new(bx + dx, vOben + 5.3, bz), FARBE.Dunkel, nil, DEKO)
	end
	block(
		m,
		"Kissen",
		Vector3.new(1.6, 1.2, 0.5),
		CFrame.new(bx - 1.2, vOben + 2.5, bz - 0.4),
		FARBE.Rosa,
		Enum.Material.Fabric,
		DEKO
	)
	-- Blumentöpfe neben der Treppe
	for _, dx in { -4, 4 } do
		saeule(m, "Topf", 1.4, 1.6, Vector3.new(mx + dx, vOben + 0.7, front + vT - 1.6), FARBE.Orange, nil, DEKO)
		ei(m, "Pflanze", Vector3.new(2, 2, 2), CFrame.new(mx + dx, vOben + 2, front + vT - 1.6), FARBE.Laub)
	end

	-- Vorgarten: weißer Lattenzaun am Hofweg (mit Lücke am Hausweg), Blumenbeete
	local zz = PLAN.Hofweg.z0 - 2
	lattenzaun(m, H.x0, zz, mx - 3, zz)
	lattenzaun(m, mx + 3, zz, H.x1, zz)
	local farben = { FARBE.Erdbeere, FARBE.Lavendel, FARBE.Vanille, FARBE.Rosa, FARBE.Himmel }
	for _, s in { -1, 1 } do
		local bxm = mx + s * 8
		block(
			m,
			"Beet",
			Vector3.new(9, 0.6, 30),
			CFrame.new(bxm, BODEN + 0.1, -40),
			FARBE.Erde,
			Enum.Material.Ground,
			DEKO
		)
		for k = 0, 9 do
			local p = Vector3.new(bxm + ((k % 3) - 1) * 2.6, BODEN + 0.9, -53 + k * 3)
			kugel(m, "Blume", 1.1, p, farben[(k + (s + 1)) % #farben + 1], nil, DEKO)
		end
	end
	table.insert(hindernisse, { x = mx, z = mz, r = 30 })
end

----------------------------------------------------------------------
-- Scheune (beerenrot, weiße Kanten, Mansarddach, Heuluke) und Silo
----------------------------------------------------------------------

-- Scheunentor-Flügel mit weißem Rahmen und Andreaskreuz; cf = Mitte, LookVector nach außen
local function torfluegel(m: Instance, cf: CFrame, b: number, h: number)
	block(m, "Torfluegel", Vector3.new(b, h, 0.4), cf, FARBE.ScheuneDunkel, Enum.Material.WoodPlanks)
	local weiss = FARBE.Weiss
	block(m, "Torrahmen", Vector3.new(b, 0.6, 0.2), cf * CFrame.new(0, h / 2 - 0.3, -0.25), weiss, nil, DEKO)
	block(m, "Torrahmen", Vector3.new(b, 0.6, 0.2), cf * CFrame.new(0, -h / 2 + 0.3, -0.25), weiss, nil, DEKO)
	block(m, "Torrahmen", Vector3.new(0.6, h, 0.2), cf * CFrame.new(b / 2 - 0.3, 0, -0.25), weiss, nil, DEKO)
	block(m, "Torrahmen", Vector3.new(0.6, h, 0.2), cf * CFrame.new(-b / 2 + 0.3, 0, -0.25), weiss, nil, DEKO)
	local diag = math.sqrt(b * b + h * h) - 1.2
	local w = math.atan2(h, b)
	block(
		m,
		"Torkreuz",
		Vector3.new(diag, 0.5, 0.2),
		cf * CFrame.new(0, 0, -0.25) * CFrame.Angles(0, 0, w),
		weiss,
		nil,
		DEKO
	)
	block(
		m,
		"Torkreuz",
		Vector3.new(diag, 0.5, 0.2),
		cf * CFrame.new(0, 0, -0.25) * CFrame.Angles(0, 0, -w),
		weiss,
		nil,
		DEKO
	)
end

local function baueScheune(ordner: Instance)
	local m = modell("Scheune", ordner)
	local S = PLAN.Scheune
	local w, t = S.x1 - S.x0, S.z1 - S.z0
	local mx, mz = (S.x0 + S.x1) / 2, (S.z0 + S.z1) / 2
	local y0 = BODEN + 0.6
	local wandH = 14
	local oben = y0 + wandH
	block(
		m,
		"Sockel",
		Vector3.new(w + 0.4, 2.6, t + 0.4),
		CFrame.new(mx, BODEN - 0.7, mz),
		FARBE.Stein,
		Enum.Material.Cobblestone
	)
	block(
		m,
		"Scheunenwand",
		Vector3.new(w, wandH, t),
		CFrame.new(mx, y0 + wandH / 2, mz),
		FARBE.Scheune,
		Enum.Material.WoodPlanks
	)
	block(m, "Traufband", Vector3.new(w + 0.3, 0.7, t + 0.3), CFrame.new(mx, oben - 0.35, mz), FARBE.Weiss, nil, DEKO)
	for _, ex in { -1, 1 } do
		for _, ez in { -1, 1 } do
			block(
				m,
				"Eckbrett",
				Vector3.new(1.1, wandH, 1.1),
				CFrame.new(mx + ex * (w / 2 - 0.35), y0 + wandH / 2, mz + ez * (t / 2 - 0.35)),
				FARBE.Weiss,
				nil,
				DEKO
			)
		end
	end

	-- Mansarddach: unten steil, oben flach. Giebelflächen in Scheunenrot.
	local knick, knickH, firstH = t / 2 - 8, 8, 13
	local firstP = Vector3.new(mx, oben + firstH, mz)
	for _, s in { -1, 1 } do
		local traufe = Vector3.new(mx, oben, mz + s * t / 2)
		local knickP = Vector3.new(mx, oben + knickH, mz + s * knick)
		dachflaeche(m, "Dach", traufe, knickP, w + 2, 1.4, FARBE.Dach, Enum.Material.Slate)
		dachflaeche(m, "Dach", knickP, firstP, w + 2, 0.3, FARBE.Dach, Enum.Material.Slate)
	end
	block(
		m,
		"Giebelkern",
		Vector3.new(w, knickH - 0.3, 2 * knick),
		CFrame.new(mx, oben + (knickH - 0.3) / 2, mz),
		FARBE.Scheune,
		Enum.Material.WoodPlanks
	)
	local unten = { 8 - 0.2, knickH - 0.4 }
	keil(
		m,
		"Giebel",
		Vector3.new(w, unten[2], unten[1]),
		CFrame.new(mx, oben + unten[2] / 2, mz - knick - unten[1] / 2),
		FARBE.Scheune,
		Enum.Material.WoodPlanks
	)
	keil(
		m,
		"Giebel",
		Vector3.new(w, unten[2], unten[1]),
		CFrame.new(mx, oben + unten[2] / 2, mz + knick + unten[1] / 2) * CFrame.Angles(0, math.pi, 0),
		FARBE.Scheune,
		Enum.Material.WoodPlanks
	)
	local oH, oT = firstH - knickH - 0.4, knick - 0.2
	keil(
		m,
		"Giebel",
		Vector3.new(w, oH, oT),
		CFrame.new(mx, oben + knickH - 0.3 + oH / 2, mz - oT / 2),
		FARBE.Scheune,
		Enum.Material.WoodPlanks
	)
	keil(
		m,
		"Giebel",
		Vector3.new(w, oH, oT),
		CFrame.new(mx, oben + knickH - 0.3 + oH / 2, mz + oT / 2) * CFrame.Angles(0, math.pi, 0),
		FARBE.Scheune,
		Enum.Material.WoodPlanks
	)
	-- weiße Kanten entlang des Giebelumrisses (Ost- und Westseite)
	for _, gx in { S.x1 + 0.3, S.x0 - 0.3 } do
		for _, s in { -1, 1 } do
			local a = Vector3.new(gx, oben, mz + s * t / 2)
			local b = Vector3.new(gx, oben + knickH, mz + s * knick)
			stange(m, "Giebelkante", a, b, 0.7, FARBE.Weiss, nil, DEKO)
			stange(m, "Giebelkante", b, Vector3.new(gx, oben + firstH, mz), 0.7, FARBE.Weiss, nil, DEKO)
		end
	end

	-- Großes Tor nach Osten (zwei Flügel) mit Laufschiene
	local torB, torH = 7, 11
	local tx = S.x1 + 0.25
	for _, s in { -1, 1 } do
		local p = Vector3.new(tx, y0 + torH / 2, mz + s * torB / 2)
		torfluegel(m, CFrame.lookAt(p, p + Vector3.xAxis), torB, torH)
	end
	block(
		m,
		"Laufschiene",
		Vector3.new(0.4, 0.5, 2 * torB + 4),
		CFrame.new(tx, y0 + torH + 0.5, mz),
		FARBE.Dunkel,
		nil,
		DEKO
	)
	block(
		m,
		"Lampenarm",
		Vector3.new(1.4, 0.25, 0.25),
		CFrame.new(S.x1 + 0.7, y0 + torH + 2.1, mz),
		FARBE.Dunkel,
		nil,
		DEKO
	)
	local lampe = kugel(m, "Stalllampe", 1.2, Vector3.new(tx + 0.9, y0 + torH + 1.4, mz), FARBE.Lampe, nil, DEKO)
	nachtlicht(lampe, 28)
	block(
		m,
		"Lampenschirm",
		Vector3.new(1.6, 0.3, 1.6),
		CFrame.new(tx + 0.9, y0 + torH + 2.1, mz),
		FARBE.Dunkel,
		nil,
		DEKO
	)
	-- Heuluke im Giebel, Ladebalken mit Seil und Heuballen
	local lukeP = Vector3.new(tx, oben + 3.6, mz)
	torfluegel(m, CFrame.lookAt(lukeP, lukeP + Vector3.xAxis), 5, 5)
	ei(
		m,
		"Heu",
		Vector3.new(1.6, 1.4, 4),
		CFrame.new(lukeP + Vector3.new(0.8, -2.4, 0)),
		FARBE.Heu,
		Enum.Material.Fabric
	)
	local balkenY = oben + firstH - 2.2
	block(
		m,
		"Ladebalken",
		Vector3.new(4.4, 1, 1),
		CFrame.new(S.x1 + 2, balkenY, mz),
		FARBE.HolzDunkel,
		Enum.Material.Wood
	)
	walze(m, "Rolle", 0.6, 1.2, CFrame.new(S.x1 + 3.6, balkenY - 0.9, mz) * ACHSE_Z, FARBE.Dunkel, nil, DEKO)
	block(m, "Seil", Vector3.new(0.15, 4.6, 0.15), CFrame.new(S.x1 + 3.6, balkenY - 3.4, mz), FARBE.HolzHell, nil, DEKO)
	heukiste(m, CFrame.new(S.x1 + 3.6, balkenY - 6.6, mz) * CFrame.Angles(0, math.rad(90), 0))
	-- Fenster auf der Südseite (mit Kreuzsprossen)
	for _, dx in { -15, 0, 15 } do
		local cf = CFrame.lookAt(Vector3.new(mx + dx, y0 + 8, S.z1 + 0.1), Vector3.new(mx + dx, y0 + 8, S.z1 + 1))
		block(m, "Fensterrahmen", Vector3.new(4, 3.6, 0.3), cf, FARBE.Weiss, nil, DEKO)
		local glas = block(
			m,
			"Fenster",
			Vector3.new(3.2, 2.8, 0.3),
			cf * CFrame.new(0, 0, -0.06),
			FARBE.Glas,
			Enum.Material.Glass,
			DEKO
		)
		fensterLicht(glas)
		block(m, "Sprosse", Vector3.new(3.2, 0.25, 0.2), cf * CFrame.new(0, 0, -0.22), FARBE.Weiss, nil, DEKO)
		block(m, "Sprosse", Vector3.new(0.25, 2.8, 0.2), cf * CFrame.new(0, 0, -0.22), FARBE.Weiss, nil, DEKO)
	end
	-- Wetterhahn auf dem First
	local wx = mx + 10
	block(m, "Wetterstange", Vector3.new(0.3, 5, 0.3), CFrame.new(wx, oben + firstH + 2.4, mz), FARBE.Dunkel, nil, DEKO)
	block(m, "Wetterpfeil", Vector3.new(4, 0.3, 0.3), CFrame.new(wx, oben + firstH + 3.6, mz), FARBE.Dunkel, nil, DEKO)
	ei(m, "Wetterhahn", Vector3.new(1.8, 1.6, 0.4), CFrame.new(wx, oben + firstH + 5.4, mz), FARBE.Erdbeere)
	kugel(m, "Kamm", 0.6, Vector3.new(wx + 0.6, oben + firstH + 6.3, mz), FARBE.Rot, nil, DEKO)

	-- Heuballen-Pyramide neben dem Tor, Schubkarre, Traktorplatz
	local hx, hz = S.x1 + 4, S.z0 + 4
	for i, d in { { -2.1, 0 }, { 2.1, 0 }, { 0, 0 } } do
		local lage = if i <= 2 then 0 else 1
		heukiste(m, CFrame.new(hx, WEG + 1 + lage * 2, hz + d[1]) * CFrame.Angles(0, math.rad(90), 0))
	end
	heuballen(m, Vector3.new(S.x1 + 5, WEG, S.z1 - 4), 0)
	local kx, kz = S.x1 + 6, S.z1 + 6
	block(
		m,
		"Schubkarre",
		Vector3.new(3, 1.2, 2),
		CFrame.new(kx, WEG + 1.5, kz) * CFrame.Angles(0, 0, math.rad(-8)),
		FARBE.Mint,
		nil,
		DEKO
	)
	walze(m, "Rad", 0.5, 1.4, CFrame.new(kx + 2, WEG + 0.7, kz) * ACHSE_Z, FARBE.Dunkel, nil, DEKO)
	for _, dz in { -0.8, 0.8 } do
		block(
			m,
			"Griff",
			Vector3.new(2.6, 0.2, 0.2),
			CFrame.new(kx - 2.2, WEG + 1.4, kz + dz),
			FARBE.HolzDunkel,
			nil,
			DEKO
		)
	end
	parkplatz(Vector3.new(-770, WEG, -28), Vector3.new(1, 0, 0), "Traktor")
	table.insert(hindernisse, { x = mx, z = mz, r = 33 })

	-- Silo mit Kuppel
	local si = PLAN.Silo
	local sm = modell("Silo", ordner)
	local sy = BODEN
	saeule(sm, "Silosockel", 2.6, si.d + 2, Vector3.new(si.x, sy + 0.2, si.z), FARBE.Stein, Enum.Material.Concrete)
	local hoehe = 30
	saeule(sm, "Silo", hoehe, si.d, Vector3.new(si.x, sy + 1.5 + hoehe / 2, si.z), FARBE.Himmel)
	for k = 1, 4 do
		saeule(sm, "Siloring", 0.6, si.d + 0.3, Vector3.new(si.x, sy + 1.5 + k * 6, si.z), FARBE.Weiss, nil, DEKO)
	end
	ei(sm, "Kuppel", Vector3.new(si.d + 0.6, 9, si.d + 0.6), CFrame.new(si.x, sy + 1.5 + hoehe, si.z), FARBE.Rosa)
	kugel(sm, "Kuppelspitze", 1.4, Vector3.new(si.x, sy + 1.5 + hoehe + 4.6, si.z), FARBE.Weiss, nil, DEKO)
	for _, dz in { -0.7, 0.7 } do
		block(
			sm,
			"Leiterholm",
			Vector3.new(0.25, hoehe, 0.25),
			CFrame.new(si.x + si.d / 2 + 0.5, sy + 1.5 + hoehe / 2, si.z + dz),
			FARBE.Dunkel,
			nil,
			DEKO
		)
	end
	stange(
		sm,
		"Rutsche",
		Vector3.new(si.x + 2, sy + 26, si.z + si.d / 2 - 1),
		Vector3.new(si.x + 2, oben + 2, S.z0 + 1),
		1.4,
		FARBE.MetallHell,
		nil,
		DEKO
	)
	local tafel = block(
		sm,
		"Silotafel",
		Vector3.new(7, 2, 0.3),
		CFrame.lookAt(Vector3.new(si.x, sy + 20, si.z + si.d / 2 + 0.2), Vector3.new(si.x, sy + 20, si.z + si.d)),
		FARBE.Weiss,
		nil,
		DEKO
	)
	schrift(tafel, "Beerenhof", FARBE.Scheune)
	table.insert(hindernisse, { x = si.x, z = si.z, r = 9 })
end

----------------------------------------------------------------------
-- Windmühle (die Flügel drehen sich auf dem Client, Tag "Dreht")
----------------------------------------------------------------------

local function baueWindmuehle(ordner: Instance)
	local m = modell("Windmuehle", ordner)
	local M = PLAN.Muehle
	local x, z = M.x, M.z
	local y = BODEN
	saeule(m, "Muehlensockel", 3, 15.4, Vector3.new(x, y + 0.5, z), FARBE.Stein, Enum.Material.Cobblestone)
	local abschnitte = { { 13, 9 }, { 11.4, 9 }, { 9.8, 8 } }
	local yy = y + 2
	for i, a in abschnitte do
		saeule(m, "Turm", a[2], a[1], Vector3.new(x, yy + a[2] / 2, z), FARBE.Creme)
		yy += a[2]
		if i < #abschnitte then
			saeule(m, "Turmring", 0.8, a[1] + 0.3, Vector3.new(x, yy - 0.3, z), FARBE.Lavendel, nil, DEKO)
		end
	end
	local turmOben = yy
	saeule(m, "Kappenrand", 1, 11, Vector3.new(x, turmOben + 0.3, z), FARBE.Weiss, nil, DEKO)
	ei(m, "Kappe", Vector3.new(10.6, 8, 12.4), CFrame.new(x, turmOben + 1.4, z), FARBE.DachRot, Enum.Material.Slate)
	kugel(m, "Kappenknauf", 1.2, Vector3.new(x, turmOben + 5.6, z), FARBE.Weiss, nil, DEKO)
	-- Tür und Fenster nach Süden
	local front = z + 6.5
	local tcf = CFrame.lookAt(Vector3.new(x, y + 4.8, front - 0.15), Vector3.new(x, y + 4.8, front + 1))
	block(m, "Tuer", Vector3.new(3.2, 5.6, 0.4), tcf, FARBE.HolzDunkel, Enum.Material.WoodPlanks, DEKO)
	walze(
		m,
		"Tuerbogen",
		0.4,
		3.2,
		tcf * CFrame.new(0, 2.8, 0) * CFrame.Angles(0, math.rad(90), 0),
		FARBE.HolzDunkel,
		Enum.Material.WoodPlanks,
		DEKO
	)
	for _, fy in { 13, 21 } do
		local r = if fy < 18 then 5.7 else 4.9
		local p = Vector3.new(x, y + fy, z + r + 0.05)
		walze(m, "Fensterrahmen", 0.3, 2.6, CFrame.new(p) * ACHSE_Z, FARBE.Weiss, nil, DEKO)
		local g = walze(
			m,
			"Fenster",
			0.35,
			1.9,
			CFrame.new(p + Vector3.new(0, 0, 0.05)) * ACHSE_Z,
			FARBE.Glas,
			Enum.Material.Glass,
			DEKO
		)
		fensterLicht(g)
	end
	-- Welle aus der Kappe (fest)
	local nabe = Vector3.new(x, turmOben + 1.8, z + 7.2)
	stange(m, "Welle", Vector3.new(x, turmOben + 1.8, z + 4.5), nabe, 1.2, FARBE.HolzDunkel, nil, DEKO)

	-- Flügel: eigenes Model, dreht um die Welle (Achse Z)
	local f = modell("Muehlenfluegel", m)
	local ebene = nabe.Z + 0.6
	walze(f, "Nabe", 1.6, 2.6, CFrame.new(x, nabe.Y, ebene) * ACHSE_Z, FARBE.Erdbeere, nil, DEKO)
	kugel(f, "Nabenkappe", 1.6, Vector3.new(x, nabe.Y, ebene + 0.9), FARBE.Weiss, nil, DEKO)
	local laenge = 17
	for k = 0, 3 do
		local w = math.rad(45 + k * 90)
		local radial = Vector3.new(math.cos(w), math.sin(w), 0)
		local seitlich = Vector3.new(-math.sin(w), math.cos(w), 0)
		local basis = Vector3.new(x, nabe.Y, ebene)
		local cfR = CFrame.fromMatrix(basis + radial * (laenge / 2), seitlich, radial)
		block(f, "Rute", Vector3.new(0.6, laenge, 0.6), cfR, FARBE.HolzDunkel, Enum.Material.Wood, DEKO)
		local segel =
			CFrame.fromMatrix(basis + radial * 10 + seitlich * 2.2 + Vector3.new(0, 0, -0.2), seitlich, radial)
		block(f, "Segel", Vector3.new(3.8, 13, 0.2), segel, FARBE.Weiss, Enum.Material.Fabric, DEKO)
		for _, r in { -4.5, 0, 4.5 } do
			block(
				f,
				"Sprosse",
				Vector3.new(4.4, 0.25, 0.25),
				segel * CFrame.new(-0.2, r, 0.15),
				FARBE.HolzHell,
				nil,
				DEKO
			)
		end
		block(f, "Segelkante", Vector3.new(0.3, 13, 0.3), segel * CFrame.new(1.9, 0, 0.1), FARBE.Rosa, nil, DEKO)
	end
	f:SetAttribute("Mitte", Vector3.new(x, nabe.Y, ebene))
	f:SetAttribute("Achse", Vector3.zAxis)
	f:SetAttribute("Grad", -30)
	pcall(function()
		f.WorldPivot = CFrame.new(x, nabe.Y, ebene)
	end)
	alsGanzes(f)
	markiere(f, "Dreht")

	-- Schild und Bank am Fuß
	local sp = Vector3.new(x + 9, y + 2.6, z + 9)
	block(
		m,
		"Schildpfahl",
		Vector3.new(0.5, 3.6, 0.5),
		CFrame.new(sp - Vector3.new(0, 0.9, 0)),
		FARBE.HolzDunkel,
		Enum.Material.Wood,
		DEKO
	)
	local schild = block(
		m,
		"Schild",
		Vector3.new(6, 1.6, 0.3),
		CFrame.lookAt(sp + Vector3.new(0, 1.2, 0.2), sp + Vector3.new(0, 1.2, 2)),
		FARBE.Creme,
		Enum.Material.WoodPlanks,
		DEKO
	)
	schrift(schild, "Windmühle", FARBE.Scheune)
	table.insert(hindernisse, { x = x, z = z, r = 10 })
end

----------------------------------------------------------------------
-- Beerenfelder, Vogelscheuche
----------------------------------------------------------------------

-- Feld mit Reihen entlang X. art: { busch = Durchmesser, beere = Farbe, beereD = Größe, abstand = Reihenabstand,
-- name = Beerenart für den Job "Beeren-Ernte" }
-- Jeder Busch bekommt den Tag "Beerenbusch" und die Attribute Beerenart und BeerenFarbe: dort lässt
-- BeerenJob.luau die reifen Beeren wachsen.
local function beerenFeld(m: Instance, r, art, zufall)
	local laenge = r.x1 - r.x0
	local mx = (r.x0 + r.x1) / 2
	block(
		m,
		"Ackerboden",
		Vector3.new(laenge, 1, r.z1 - r.z0),
		CFrame.new(mx, BODEN - 0.3, (r.z0 + r.z1) / 2),
		FARBE.Erde,
		Enum.Material.Ground
	)
	local reihen = math.floor((r.z1 - r.z0 - 4) / art.abstand) + 1
	local z0 = (r.z0 + r.z1) / 2 - (reihen - 1) * art.abstand / 2
	local d = art.busch
	for i = 0, reihen - 1 do
		local z = z0 + i * art.abstand
		block(
			m,
			"Damm",
			Vector3.new(laenge - 2, 0.6, d + 1),
			CFrame.new(mx, BODEN + 0.35, z),
			FARBE.Erde:Lerp(FARBE.HolzDunkel, 0.2),
			Enum.Material.Ground,
			DEKO
		)
		walze(m, "Beerenreihe", laenge - 5, d * 0.8, CFrame.new(mx, BODEN + 0.5 + d * 0.32, z), FARBE.Busch, nil, DEKO)
		for x = r.x0 + 4, r.x1 - 4, 6 do
			local h = d * zufall:NextNumber(0.9, 1.15)
			local busch = ei(
				m,
				"Beerenbusch",
				Vector3.new(d * 1.4, h, d * 1.2),
				CFrame.new(x + zufall:NextNumber(-0.8, 0.8), BODEN + 0.5 + h * 0.42, z),
				if math.floor(x / 6) % 2 == 0 then FARBE.Laub else FARBE.Busch
			)
			busch:SetAttribute("Beerenart", art.name)
			busch:SetAttribute("BeerenFarbe", art.beere)
			markiere(busch, "Beerenbusch")
		end
		for x = r.x0 + 3.5, r.x1 - 3.5, 4.4 do
			local seite = if zufall:NextNumber() < 0.5 then -1 else 1
			local p = Vector3.new(
				x + zufall:NextNumber(-1, 1),
				BODEN + 0.5 + d * zufall:NextNumber(0.15, 0.55),
				z + seite * d * 0.4
			)
			kugel(m, "Beere", art.beereD, p, art.beere, nil, DEKO)
		end
	end
	table.insert(hindernisse, { x = mx, z = (r.z0 + r.z1) / 2, r = math.max(laenge, r.z1 - r.z0) * 0.6 })
end

local function feldSchild(m: Instance, x: number, z: number, text: string, blick: Vector3)
	local y = boden(x, z)
	block(
		m,
		"Schildpfahl",
		Vector3.new(0.5, 4, 0.5),
		CFrame.new(x, y + 1.7, z),
		FARBE.HolzDunkel,
		Enum.Material.Wood,
		DEKO
	)
	local p = Vector3.new(x, y + 3.6, z) + blick * 0.3
	local schild = block(
		m,
		"Feldschild",
		Vector3.new(6.4, 1.8, 0.3),
		CFrame.lookAt(p, p + blick),
		FARBE.Creme,
		Enum.Material.WoodPlanks,
		DEKO
	)
	schrift(schild, text, FARBE.Scheune)
end

local function vogelscheuche(m: Instance, x: number, z: number)
	local y = BODEN + 0.2
	local v = modell("Vogelscheuche", m)
	block(v, "Pfahl", Vector3.new(0.5, 8, 0.5), CFrame.new(x, y + 3.6, z), FARBE.HolzDunkel, Enum.Material.Wood, DEKO)
	block(v, "Arme", Vector3.new(7, 0.6, 0.6), CFrame.new(x, y + 5.6, z), FARBE.Himmel, Enum.Material.Fabric, DEKO)
	block(v, "Hemd", Vector3.new(3, 3.4, 1.4), CFrame.new(x, y + 4.8, z), FARBE.Himmel, Enum.Material.Fabric, DEKO)
	block(
		v,
		"Flicken",
		Vector3.new(1, 1, 0.1),
		CFrame.new(x + 0.6, y + 4.2, z + 0.72),
		FARBE.Erdbeere,
		Enum.Material.Fabric,
		DEKO
	)
	for _, s in { -1, 1 } do
		ei(v, "Strohhand", Vector3.new(1, 0.8, 0.8), CFrame.new(x + s * 3.8, y + 5.6, z), FARBE.Heu)
	end
	kugel(v, "Kopf", 2.4, Vector3.new(x, y + 7.6, z), FARBE.Heu, Enum.Material.Fabric, DEKO)
	kugel(v, "Auge", 0.4, Vector3.new(x - 0.45, y + 7.8, z + 1.1), FARBE.Dunkel, nil, DEKO)
	kugel(v, "Auge", 0.4, Vector3.new(x + 0.45, y + 7.8, z + 1.1), FARBE.Dunkel, nil, DEKO)
	saeule(v, "Hutkrempe", 0.25, 3.8, Vector3.new(x, y + 8.6, z), FARBE.HolzHell, nil, DEKO)
	saeule(v, "Hut", 1.4, 2.2, Vector3.new(x, y + 9.3, z), FARBE.HolzHell, nil, DEKO)
end

local function baueFelder(ordner: Instance)
	local m = modell("Felder", ordner)
	local zufall = Random.new(3011)
	local E, Hb, Hi = PLAN.Erdbeeren, PLAN.Heidelbeeren, PLAN.Himbeeren
	beerenFeld(m, E, { busch = 2.2, beere = FARBE.Erdbeere, beereD = 0.75, abstand = 8, name = "Erdbeere" }, zufall)
	beerenFeld(
		m,
		Hb,
		{ busch = 3.4, beere = FARBE.Heidelbeere, beereD = 0.6, abstand = 9, name = "Heidelbeere" },
		zufall
	)
	beerenFeld(m, Hi, { busch = 3, beere = FARBE.Himbeere, beereD = 0.7, abstand = 8, name = "Himbeere" }, zufall)
	-- Zäune an den Seiten zum Feldweg und zum Hof
	holzzaun(m, E.x0 - 1.5, E.z1 + 1.5, E.x1 + 1.5, E.z1 + 1.5)
	holzzaun(m, E.x0 - 1.5, E.z0, E.x0 - 1.5, E.z1 + 1.5)
	holzzaun(m, E.x1 + 1.5, E.z0, E.x1 + 1.5, E.z1 + 1.5)
	holzzaun(m, Hb.x1 + 1.5, Hb.z0, Hb.x1 + 1.5, Hb.z1 + 1.5)
	holzzaun(m, Hb.x0 - 1.5, Hb.z1 + 1.5, Hb.x1 + 1.5, Hb.z1 + 1.5)
	feldSchild(m, E.x0 - 3, E.z1 - 4, "🍓 Erdbeeren", -Vector3.xAxis)
	feldSchild(m, Hb.x1 + 3, Hb.z1 - 4, "🫐 Heidelbeeren", Vector3.xAxis)
	feldSchild(m, Hi.x1 + 3, Hi.z0 + 4, "Himbeeren", Vector3.xAxis)
	vogelscheuche(m, (E.x0 + E.x1) / 2 + 6, (E.z0 + E.z1) / 2 + 4)
	-- Erntekisten am Feldrand
	for i = 0, 2 do
		kiste(
			m,
			CFrame.new(
				E.x0 - 7,
				BODEN + 0.8 + (if i == 2 then 1.6 else 0),
				E.z1 - 12 + (if i == 2 then 0.9 else i * 1.9)
			),
			FARBE.Erdbeere
		)
	end
end

----------------------------------------------------------------------
-- Schafweide, Hühnerstall und Gemüsebeet
----------------------------------------------------------------------

local function schaf(m: Instance, x: number, z: number, drehung: number)
	local y = BODEN
	local cf = CFrame.new(x, y, z) * CFrame.Angles(0, drehung, 0)
	local s = modell("Schaf", m)
	ei(s, "Wolle", Vector3.new(4, 3.2, 5.4), cf * CFrame.new(0, 2.8, 0), FARBE.Wolle, Enum.Material.Fabric)
	ei(s, "Wollkopf", Vector3.new(2.2, 1.6, 1.8), cf * CFrame.new(0, 3.9, -2.4), FARBE.Wolle, Enum.Material.Fabric)
	ei(s, "Kopf", Vector3.new(1.6, 2, 1.8), cf * CFrame.new(0, 3.2, -3), FARBE.Dunkel)
	for _, dx in { -1, 1 } do
		block(s, "Ohr", Vector3.new(0.9, 0.3, 0.5), cf * CFrame.new(dx * 1.1, 3.6, -2.8), FARBE.Dunkel, nil, DEKO)
		block(s, "Beine", Vector3.new(0.5, 1.6, 3.4), cf * CFrame.new(dx * 1, 0.7, 0), FARBE.Dunkel, nil, DEKO)
	end
end

local function huhn(m: Instance, x: number, z: number, drehung: number)
	local cf = CFrame.new(x, BODEN, z) * CFrame.Angles(0, drehung, 0)
	ei(m, "Huhn", Vector3.new(1.4, 1.4, 1.8), cf * CFrame.new(0, 0.65, 0), FARBE.Wolle)
	kugel(m, "Huhnkopf", 0.9, (cf * CFrame.new(0, 1.6, -0.7)).Position, FARBE.Wolle, nil, DEKO)
	block(m, "Kamm", Vector3.new(0.15, 0.4, 0.5), cf * CFrame.new(0, 2.15, -0.7), FARBE.Rot, nil, DEKO)
	block(m, "Schnabel", Vector3.new(0.25, 0.2, 0.4), cf * CFrame.new(0, 1.6, -1.3), FARBE.Orange, nil, DEKO)
end

local function baueTiere(ordner: Instance)
	local m = modell("Tiere", ordner)
	-- Schafweide mit Zaun, Unterstand, Raufe, Tränke und Heuballen
	local W = PLAN.Weide
	holzzaun(m, W.x0, W.z0, W.x1, W.z0)
	holzzaun(m, W.x0, W.z1, W.x1, W.z1)
	holzzaun(m, W.x0, W.z0, W.x0, W.z1)
	holzzaun(m, W.x1, W.z0, W.x1, -102)
	holzzaun(m, W.x1, -94, W.x1, W.z1)
	local zufall = Random.new(3012)
	for i, p in { { -785, -110 }, { -772, -96 }, { -758, -116 }, { -790, -84 }, { -762, -80 } } do
		schaf(m, p[1], p[2], zufall:NextNumber(0, math.pi * 2) + i)
	end
	local ux, uz = W.x0 + 8, W.z0 + 8
	for _, d in { { -5, -4 }, { 5, -4 }, { -5, 4 }, { 5, 4 } } do
		block(
			m,
			"Unterstandpfosten",
			Vector3.new(0.7, 7.4, 0.7),
			CFrame.new(ux + d[1], BODEN + 3.3 - (if d[2] > 0 then 0.6 else 0), uz + d[2]),
			FARBE.HolzDunkel,
			Enum.Material.Wood
		)
	end
	keil(
		m,
		"Unterstanddach",
		Vector3.new(12, 1.4, 10),
		CFrame.new(ux, BODEN + 7, uz) * CFrame.Angles(0, math.pi, 0),
		FARBE.DachRot,
		Enum.Material.Slate
	)
	block(
		m,
		"Rueckwand",
		Vector3.new(11, 5, 0.5),
		CFrame.new(ux, BODEN + 2.4, uz - 4.4),
		FARBE.Holz,
		Enum.Material.WoodPlanks
	)
	block(
		m,
		"Traenke",
		Vector3.new(6, 1.4, 2),
		CFrame.new(W.x1 - 6, BODEN + 0.6, W.z1 - 6),
		FARBE.HolzHell,
		Enum.Material.WoodPlanks
	)
	block(
		m,
		"Wasser",
		Vector3.new(5.4, 0.2, 1.4),
		CFrame.new(W.x1 - 6, BODEN + 1.2, W.z1 - 6),
		FARBE.Himmel,
		nil,
		{ Transparency = 0.2, CanCollide = false, CanQuery = false, CanTouch = false }
	)
	heuballen(m, Vector3.new(W.x0 + 26, BODEN, W.z0 + 10), math.rad(30))
	heuballen(m, Vector3.new(W.x0 + 12, BODEN, W.z1 - 9), math.rad(80))
	table.insert(hindernisse, { x = (W.x0 + W.x1) / 2, z = (W.z0 + W.z1) / 2, r = 40 })

	-- Hühnerstall auf Stelzen mit Rampe, Auslauf mit Hühnern
	local S = PLAN.Stall
	local sx, sz = (S.x0 + S.x1) / 2, (S.z0 + S.z1) / 2
	local sw, st = S.x1 - S.x0, S.z1 - S.z0
	local unten = BODEN + 2.6
	for _, ex in { -1, 1 } do
		for _, ez in { -1, 1 } do
			block(
				m,
				"Stelze",
				Vector3.new(0.8, 3.4, 0.8),
				CFrame.new(sx + ex * (sw / 2 - 1), BODEN + 1, sz + ez * (st / 2 - 1)),
				FARBE.HolzDunkel,
				Enum.Material.Wood
			)
		end
	end
	block(m, "Stall", Vector3.new(sw, 6, st), CFrame.new(sx, unten + 3, sz), FARBE.Mint, Enum.Material.WoodPlanks)
	local oben = unten + 6
	local first = Vector3.new(sx, oben + 4, sz)
	for _, s in { -1, 1 } do
		dachflaeche(
			m,
			"Stalldach",
			Vector3.new(sx, oben, sz + s * st / 2),
			first,
			sw + 2,
			1.2,
			FARBE.DachRot,
			Enum.Material.Slate
		)
	end
	keil(
		m,
		"Stallgiebel",
		Vector3.new(sw, 3.6, st / 2 - 0.2),
		CFrame.new(sx, oben + 1.8, sz - st / 4 + 0.1),
		FARBE.Mint,
		Enum.Material.WoodPlanks
	)
	keil(
		m,
		"Stallgiebel",
		Vector3.new(sw, 3.6, st / 2 - 0.2),
		CFrame.new(sx, oben + 1.8, sz + st / 4 - 0.1) * CFrame.Angles(0, math.pi, 0),
		FARBE.Mint,
		Enum.Material.WoodPlanks
	)
	walze(m, "Huehnertuer", 0.3, 2.2, CFrame.new(sx, unten + 1.4, S.z1 + 0.05) * ACHSE_Z, FARBE.Dunkel, nil, DEKO)
	local rampeL = 6
	local rampeW = math.atan2(unten - BODEN, rampeL)
	block(
		m,
		"Huehnerleiter",
		Vector3.new(1.8, 0.3, math.sqrt(rampeL ^ 2 + (unten - BODEN) ^ 2)),
		CFrame.new(sx, (unten + BODEN) / 2 + 0.2, S.z1 + rampeL / 2) * CFrame.Angles(rampeW, 0, 0),
		FARBE.HolzHell,
		Enum.Material.WoodPlanks,
		DEKO
	)
	local schild = block(
		m,
		"Stallschild",
		Vector3.new(5, 1.4, 0.2),
		CFrame.lookAt(Vector3.new(sx, unten + 4.4, S.z1 + 0.15), Vector3.new(sx, unten + 4.4, S.z1 + 2)),
		FARBE.Creme,
		nil,
		DEKO
	)
	schrift(schild, "Hühnerhaus", FARBE.Scheune)
	local A = PLAN.Auslauf
	holzzaun(m, A.x0, A.z0, A.x0, A.z1)
	holzzaun(m, A.x0, A.z1, A.x1, A.z1)
	holzzaun(m, A.x1, A.z0, A.x1, A.z1)
	holzzaun(m, A.x0, A.z0, S.x0 - 0.5, A.z0)
	holzzaun(m, S.x1 + 0.5, A.z0, A.x1, A.z0)
	for i, p in { { -644, -84 }, { -636, -76 }, { -628, -86 }, { -642, -72 }, { -626, -74 } } do
		huhn(m, p[1], p[2], i * 1.3)
	end
	block(
		m,
		"Futtertrog",
		Vector3.new(4, 0.8, 1.2),
		CFrame.new(-634, BODEN + 0.4, -81),
		FARBE.HolzHell,
		Enum.Material.WoodPlanks,
		DEKO
	)
	table.insert(hindernisse, { x = (A.x0 + A.x1) / 2, z = -85, r = 24 })

	-- Gemüsebeet: Hochbeete mit Kohl, Möhren, Kürbissen und Salat
	local G = PLAN.Gemuese
	holzzaun(m, G.x0, G.z0, G.x1, G.z0)
	holzzaun(m, G.x0, G.z0, G.x0, G.z1)
	holzzaun(m, G.x1, G.z0, G.x1, G.z1)
	holzzaun(m, G.x0, G.z1, G.x0 + 14, G.z1)
	holzzaun(m, G.x0 + 20, G.z1, G.x1, G.z1)
	local bx = (G.x0 + G.x1) / 2
	local sorten = {
		{ farbe = Color3.fromRGB(150, 206, 120), d = 1.8, name = "Kohl" },
		{ farbe = FARBE.Orange, d = 0.7, name = "Moehre" },
		{ farbe = Color3.fromRGB(248, 170, 80), d = 2.4, name = "Kuerbis" },
		{ farbe = Color3.fromRGB(190, 230, 140), d = 1.4, name = "Salat" },
	}
	for i, sorte in sorten do
		local z = G.z0 + 4 + (i - 1) * 6.4
		block(
			m,
			"Hochbeet",
			Vector3.new(G.x1 - G.x0 - 6, 1.2, 4),
			CFrame.new(bx, BODEN + 0.5, z),
			FARBE.HolzHell,
			Enum.Material.WoodPlanks
		)
		block(
			m,
			"Beeterde",
			Vector3.new(G.x1 - G.x0 - 6.6, 0.2, 3.4),
			CFrame.new(bx, BODEN + 1.15, z),
			FARBE.Erde,
			Enum.Material.Ground,
			DEKO
		)
		for k = 0, 5 do
			local x = G.x0 + 6 + k * 4.4
			if sorte.name == "Moehre" then
				kugel(m, "Moehre", sorte.d, Vector3.new(x, BODEN + 1.3, z), sorte.farbe, nil, DEKO)
				ei(m, "Moehrenkraut", Vector3.new(0.8, 1.4, 0.8), CFrame.new(x, BODEN + 2, z), FARBE.Laub)
			elseif sorte.name == "Kuerbis" then
				if k % 2 == 0 then
					ei(m, "Kuerbis", Vector3.new(2.6, 1.8, 2.6), CFrame.new(x + 2, BODEN + 2.1, z), sorte.farbe)
				end
			else
				kugel(m, sorte.name, sorte.d, Vector3.new(x, BODEN + 1.25 + sorte.d * 0.35, z), sorte.farbe, nil, DEKO)
			end
		end
	end
	-- Gießkanne
	saeule(m, "Giesskanne", 1.4, 1.2, Vector3.new(G.x1 - 2.5, BODEN + 0.7, G.z1 - 2), FARBE.Himmel, nil, DEKO)
	stange(
		m,
		"Tuelle",
		Vector3.new(G.x1 - 2.5, BODEN + 0.9, G.z1 - 2),
		Vector3.new(G.x1 - 1.2, BODEN + 1.6, G.z1 - 2),
		0.25,
		FARBE.Himmel,
		nil,
		DEKO
	)
	table.insert(hindernisse, { x = bx, z = (G.z0 + G.z1) / 2, r = 22 })
end

----------------------------------------------------------------------
-- Hofladen-Stand mit Briefkasten (HausNr 301), Laternen, Obstbäume, Fässer
----------------------------------------------------------------------

local function baueHofladen(ordner: Instance)
	local m = modell("Hofladen", ordner)
	local L = PLAN.Laden
	local x, z = L.x, L.z
	local y = boden(x, z)
	-- Blick des Stands nach Norden zum Hofweg (-Z)
	block(m, "Ladenboden", Vector3.new(13, 0.8, 8), CFrame.new(x, y + 0.1, z), FARBE.HolzHell, Enum.Material.WoodPlanks)
	local theke = block(
		m,
		"Theke",
		Vector3.new(11, 3.2, 2.4),
		CFrame.new(x, y + 2, z - 2.2),
		FARBE.Creme,
		Enum.Material.WoodPlanks
	)
	-- An der Theke beginnt und endet die Beeren-Ernte (Prompts setzt BeerenJob.luau)
	markiere(theke, "BeerenTheke")
	block(
		m,
		"Thekenplatte",
		Vector3.new(11.6, 0.3, 3),
		CFrame.new(x, y + 3.75, z - 2.2),
		FARBE.HolzDunkel,
		Enum.Material.Wood
	)
	for _, d in { { -5.6, -3.4 }, { 5.6, -3.4 }, { -5.6, 3.4 }, { 5.6, 3.4 } } do
		block(m, "Standpfosten", Vector3.new(0.6, 8.4, 0.6), CFrame.new(x + d[1], y + 4.6, z + d[2]), FARBE.Weiss)
	end
	-- Markise aus rosa-weißen Streifen, leicht nach vorne geneigt
	local streifen = 7
	local neig = math.rad(14)
	for i = 0, streifen - 1 do
		local sx = x - 6.5 + (i + 0.5) * 13 / streifen
		block(
			m,
			"Markise",
			Vector3.new(13 / streifen, 0.3, 9.4),
			CFrame.new(sx, y + 9.1, z - 0.4) * CFrame.Angles(-neig, 0, 0),
			if i % 2 == 0 then FARBE.Rosa else FARBE.Weiss,
			Enum.Material.Fabric
		)
	end
	for i = 0, streifen - 1 do
		local sx = x - 6.5 + (i + 0.5) * 13 / streifen
		walze(
			m,
			"Volant",
			13 / streifen,
			1,
			CFrame.new(sx, y + 7.8, z - 5),
			if i % 2 == 0 then FARBE.Rosa else FARBE.Weiss,
			Enum.Material.Fabric,
			DEKO
		)
	end
	-- Schild oben und Preistafel
	local sp = Vector3.new(x, y + 11.2, z + 1.6)
	local schild = block(
		m,
		"Ladenschild",
		Vector3.new(10, 2.4, 0.4),
		CFrame.lookAt(sp, sp - Vector3.zAxis),
		FARBE.Creme,
		Enum.Material.WoodPlanks
	)
	schrift(schild, "🍓 Beerenhof 🫐", FARBE.Scheune)
	block(m, "Schildstuetze", Vector3.new(0.4, 2, 0.4), CFrame.new(x - 3, y + 9.6, z + 1.6), FARBE.Weiss, nil, DEKO)
	block(m, "Schildstuetze", Vector3.new(0.4, 2, 0.4), CFrame.new(x + 3, y + 9.6, z + 1.6), FARBE.Weiss, nil, DEKO)
	local tp = Vector3.new(x + 7.6, y + 2.2, z - 3)
	local tafel = block(
		m,
		"Preistafel",
		Vector3.new(3, 3.6, 0.3),
		CFrame.lookAt(tp, tp - Vector3.zAxis) * CFrame.Angles(math.rad(-12), 0, 0),
		FARBE.Dunkel,
		nil,
		DEKO
	)
	schrift(tafel, "Erntehelfer\ngesucht!", FARBE.Weiss)
	-- Körbe mit Beeren auf der Theke
	for i, farbe in { FARBE.Erdbeere, FARBE.Heidelbeere, FARBE.Himbeere } do
		kiste(m, CFrame.new(x - 4 + (i - 1) * 4, y + 4.7, z - 2.2), farbe)
	end
	local lampe = kugel(m, "Standlampe", 1, Vector3.new(x, y + 8.25, z - 1), FARBE.Lampe, nil, DEKO)
	nachtlicht(lampe, 22)
	-- Fässer und Kisten neben dem Stand
	fass(m, Vector3.new(x + 9, y, z + 2), FARBE.HolzHell)
	fass(m, Vector3.new(x + 9.6, y, z + 5), FARBE.Holz)
	kiste(m, CFrame.new(x - 9, y + 0.8, z + 1) * CFrame.Angles(0, 0.3, 0), FARBE.Erdbeere)
	kiste(m, CFrame.new(x - 9.2, y + 2.4, z + 1.2) * CFrame.Angles(0, 0.1, 0), FARBE.Heidelbeere)

	briefkasten(
		m,
		Vector3.new(x - 12, boden(x - 12, PLAN.Hofweg.z1 + 3), PLAN.Hofweg.z1 + 3),
		-Vector3.zAxis,
		301,
		FARBE.Erdbeere
	)
	wegpunkt(x, y, z - 6)
	table.insert(hindernisse, { x = x, z = z, r = 10 })
end

local function baueDeko(ordner: Instance)
	local m = modell("Hofdeko", ordner)
	-- Laternen entlang des Hofwegs (zwei mit Licht)
	laterne(m, -640, PLAN.Hofweg.z0 - 2.5, Vector3.zAxis, true)
	laterne(m, -700, PLAN.Hofweg.z0 - 2.5, Vector3.zAxis, false)
	laterne(m, -662, PLAN.Hofweg.z1 + 2.5, -Vector3.zAxis, false)
	laterne(m, -760, PLAN.Hofplatz.z0 + 2, Vector3.zAxis, true)
	-- Obstbäume
	for _, b in
		{
			{ -628, -16, 1.05, FARBE.Erdbeere },
			{ -652, 18, 1.15, FARBE.Orange },
			{ -684, 20, 1, FARBE.Erdbeere },
			{ -712, 28, 1.2, FARBE.Vanille },
			{ -742, 30, 0.95, nil },
			{ -708, -124, 1.1, FARBE.Erdbeere },
			{ -604, -60, 1.2, nil },
			{ -606, -110, 1, FARBE.Orange },
			{ -852, -110, 1.25, nil },
			{ -850, -150, 1.05, nil },
			{ -770, -222, 1, nil },
		}
	do
		obstbaum(m, b[1], b[2], b[3], b[4])
	end
	-- Fässer und Kisten vor der Scheune
	local S = PLAN.Scheune
	for i, p in { { 2.4, -17 }, { 2.6, -14.4 }, { 5, -15.6 } } do
		fass(m, Vector3.new(S.x1 + p[1], WEG, p[2]), if i == 2 then FARBE.Holz else FARBE.HolzHell)
	end
	-- Ziehbrunnen auf dem Hofplatz
	local wx, wz = -736, -40
	saeule(m, "Brunnenrand", 2.6, 6.4, Vector3.new(wx, WEG + 0.8, wz), FARBE.Stein, Enum.Material.Cobblestone)
	saeule(
		m,
		"Brunnenwasser",
		0.2,
		5.2,
		Vector3.new(wx, WEG + 2.05, wz),
		FARBE.Himmel,
		nil,
		{ Transparency = 0.15, CanCollide = false, CanQuery = false, CanTouch = false }
	)
	for _, dx in { -2.8, 2.8 } do
		block(
			m,
			"Brunnenpfosten",
			Vector3.new(0.6, 7.2, 0.6),
			CFrame.new(wx + dx, WEG + 3.6, wz),
			FARBE.HolzDunkel,
			Enum.Material.Wood
		)
	end
	local first = Vector3.new(wx, WEG + 7.8, wz)
	for _, sz in { -1, 1 } do
		dachflaeche(
			m,
			"Brunnendach",
			Vector3.new(wx, WEG + 6, wz + sz * 2.6),
			first,
			7.4,
			0.6,
			FARBE.DachRot,
			Enum.Material.Slate
		)
	end
	walze(m, "Seilwinde", 5.4, 0.8, CFrame.new(wx, WEG + 5.2, wz), FARBE.Holz, Enum.Material.Wood, DEKO)
	block(m, "Brunnenseil", Vector3.new(0.12, 2.2, 0.12), CFrame.new(wx, WEG + 4, wz), FARBE.HolzHell, nil, DEKO)
	saeule(m, "Eimer", 1, 1, Vector3.new(wx, WEG + 2.6, wz), FARBE.Himmel, nil, DEKO)
	block(m, "Kurbel", Vector3.new(0.3, 1.4, 0.3), CFrame.new(wx + 3.2, WEG + 4.7, wz), FARBE.Dunkel, nil, DEKO)
	table.insert(hindernisse, { x = wx, z = wz, r = 5 })

	-- Heuwagen auf dem Hofplatz
	local hx, hz = -752, 0
	local hy = WEG
	block(
		m,
		"Wagenboden",
		Vector3.new(11, 0.6, 5.4),
		CFrame.new(hx, hy + 2.5, hz),
		FARBE.Holz,
		Enum.Material.WoodPlanks
	)
	for _, dz in { -2.6, 2.6 } do
		block(
			m,
			"Seitenbrett",
			Vector3.new(11, 1.2, 0.3),
			CFrame.new(hx, hy + 3.3, hz + dz),
			FARBE.ScheuneDunkel,
			Enum.Material.WoodPlanks,
			DEKO
		)
	end
	for _, dx in { -3.6, 3.6 } do
		for _, dz in { -3, 3 } do
			walze(
				m,
				"Wagenrad",
				0.5,
				3.6,
				CFrame.new(hx + dx, hy + 1.8, hz + dz) * ACHSE_Z,
				FARBE.HolzDunkel,
				Enum.Material.Wood,
				DEKO
			)
			walze(m, "Radnabe", 0.7, 1, CFrame.new(hx + dx, hy + 1.8, hz + dz) * ACHSE_Z, FARBE.Rosa, nil, DEKO)
		end
	end
	ei(m, "Heuladung", Vector3.new(10, 4.4, 5.6), CFrame.new(hx, hy + 4.2, hz), FARBE.Heu, Enum.Material.Fabric)
	heukiste(m, CFrame.new(hx - 2.2, hy + 6.4, hz) * CFrame.Angles(0, 0.1, 0))
	stange(
		m,
		"Deichsel",
		Vector3.new(hx + 5.5, hy + 2.3, hz),
		Vector3.new(hx + 10, hy + 1, hz),
		0.4,
		FARBE.HolzDunkel,
		nil,
		DEKO
	)
	table.insert(hindernisse, { x = hx, z = hz, r = 7 })

	-- Bank vor dem Bauernhaus-Vorgarten
	local bx, bz = -662, -16
	block(
		m,
		"Bank",
		Vector3.new(5, 0.4, 1.4),
		CFrame.new(bx, BODEN + 1.6, bz),
		FARBE.HolzHell,
		Enum.Material.WoodPlanks
	)
	block(
		m,
		"Banklehne",
		Vector3.new(5, 1.4, 0.3),
		CFrame.new(bx, BODEN + 2.6, bz - 0.6),
		FARBE.HolzHell,
		Enum.Material.WoodPlanks,
		DEKO
	)
	for _, dx in { -2, 2 } do
		block(
			m,
			"Bankbein",
			Vector3.new(0.4, 1.6, 1.2),
			CFrame.new(bx + dx, BODEN + 0.7, bz),
			FARBE.HolzDunkel,
			nil,
			DEKO
		)
	end
end

----------------------------------------------------------------------
-- Bauen
----------------------------------------------------------------------

function Beerenhof.bauen(ordner: Folder)
	zaehler.teile = 0
	zaehler.lichter = 0
	table.clear(briefkaesten)
	table.clear(parkplaetze)
	table.clear(wegpunkte)
	table.clear(hindernisse)

	local zone = Instance.new("Folder")
	zone.Name = "Beerenhof"
	zone.Parent = ordner

	for _, schritt in
		{
			{ "Wege", baueWege },
			{ "Bauernhaus", baueBauernhaus },
			{ "Scheune", baueScheune },
			{ "Windmuehle", baueWindmuehle },
			{ "Felder", baueFelder },
			{ "Tiere", baueTiere },
			{ "Hofladen", baueHofladen },
			{ "Deko", baueDeko },
		}
	do
		sicher(schritt[1], function()
			schritt[2](zone)
		end)
	end

	print(string.format("[Beerenhof] %d Teile, %d Lichter", zaehler.teile, zaehler.lichter))
	return {
		Briefkaesten = table.clone(briefkaesten),
		Parkplaetze = table.clone(parkplaetze),
		Wegpunkte = table.clone(wegpunkte),
		Hindernisse = table.clone(hindernisse),
		-- Zusatz: Flächen (Rechtecke) mit Weg/Acker, unter denen kein hohes Gras wachsen sollte
		Pflaster = {
			table.clone(PLAN.Hofweg),
			table.clone(PLAN.Hofplatz),
			table.clone(PLAN.Feldweg),
			table.clone(PLAN.Erdbeeren),
			table.clone(PLAN.Heidelbeeren),
			table.clone(PLAN.Himbeeren),
			-- Hausweg, runder Torplatz (Radius 11), Vorgarten-Beete, Hofladen-Boden
			{ x0 = -680, x1 = -676, z0 = -72, z1 = -7 },
			{ x0 = -603, x1 = -581, z0 = -11, z1 = 11 },
			{ x0 = -690.5, x1 = -665.5, z0 = -55, z1 = -25 },
			{ x0 = PLAN.Laden.x - 6.5, x1 = PLAN.Laden.x + 6.5, z0 = PLAN.Laden.z - 4, z1 = PLAN.Laden.z + 4 },
			-- Sockel von Bauernhaus (mit Veranda, 8 tief) und Scheune
			{ x0 = PLAN.Haus.x0, x1 = PLAN.Haus.x1, z0 = PLAN.Haus.z0, z1 = PLAN.Haus.z1 + 8 },
			table.clone(PLAN.Scheune),
		},
		Teile = zaehler.teile,
		Lichter = zaehler.lichter,
	}
end

return Beerenhof
