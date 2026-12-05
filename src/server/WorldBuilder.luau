-- Baut die Hafeninsel von Jelly Harbor beim Serverstart aus Gelände und Grundformen.
-- Alles landet im Ordner Workspace.Welt. Eigene Bauten außerhalb dieses Ordners bleiben unberührt.
--
-- Koordinaten: Die Insel ist rund, Mitte bei (0, 0). Der Hafen liegt Richtung +Z.
-- Die Inseloberfläche ist auf Höhe BODEN, der Meeresspiegel auf Höhe 0.
--
-- Wer macht was:
--   WorldBuilder (hier): Gelände, Straßen, Platz, Häuser, Post, Läden, Leuchtturm, Hafen.
--   Natur.luau: Bäume, Büsche, Blumen, Felsen, Strand. Atmosphaere.luau: Licht, Himmel, Wasserfarbe,
--   Tag und Nacht (schaltet alles mit den Tags "Nachtlicht" und "Fensterlicht").
--   Leben.luau (Client): Leuchtfeuer drehen, Boote schaukeln ("Schwimmt"), Möwen.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local GeleeLaterne = require(ReplicatedStorage.Shared.GeleeLaterne)
local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)

local WorldBuilder = {}

local BODEN = 8
local RING_RADIUS = 150 -- Ringstraße (Mittellinie)
local RING_BREITE = 22
local RING_STUECKE = 32
local GERADE_BREITE = 18 -- die vier geraden Straßen vom Platz zum Ring
local GEHWEG_GERADE = 3 -- Gehweg neben den geraden Straßen: |x| bzw. |z| von 9 bis 12
local PLATZ_RADIUS = 33
local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- Zylinder stehen sonst liegend
local QUER_Z = CFrame.Angles(0, math.rad(90), 0) -- Zylinderachse entlang Z

-- Gehwege am Ring (Abstand von der Inselmitte, gemessen in der Mitte jedes geraden Stücks)
local GEHWEG_INNEN = { 137.5, 139.7 }
local GEHWEG_AUSSEN = { 161, 162.8 }

-- Oberkanten. Leicht versetzt, damit sich überlappende Flächen nicht flackern.
local RING_OBEN = { BODEN + 0.70, BODEN + 0.73 }
local GERADE_OBEN = BODEN + 0.76
local GEHWEG_RING_OBEN = { BODEN + 0.95, BODEN + 0.98 }
local GEHWEG_GERADE_OBEN = BODEN + 1.01
local PLATZ_OBEN = BODEN + 0.83 -- innerer Pflasterring
local HAFENPLATZ_OBEN = BODEN + 0.45

-- Wabbel-Werkstatt (Fähigkeiten-Laden): Mitte und Blickrichtung zur +Z-Straße
local WERKSTATT_MITTE = Vector3.new(-27, BODEN, 90)

-- Ausfahrtstraßen zum Festland (Grad, wie bei den Häusern): Nord, Ost, West. Die Straßen selbst baut
-- Strassen.luau vom Ring-Außenrand (r = 161) bis zum Inselrand (r = 262); hier bleibt dort alles frei.
local AUSFAHRT_WINKEL = { 255, 345, 165 }
-- Lücke im äußeren Ring-Gehweg und -Bordstein nur für die Fahrbahn der Ausfahrt (18 breit, etwas Luft):
-- Strassen.luau lässt die Gehwege der Ausfahrt (bis ±15) erst hinter dem Ring-Gehweg bei r = 163
-- beginnen. Wäre die Lücke so breit wie die Gehwege, bliebe dort ein 2 Studs tiefes Loch.
local AUSFAHRT_HALB = 9.1

local FARBE = {
	Holz = Color3.fromRGB(176, 130, 88),
	HolzDunkel = Color3.fromRGB(112, 84, 62),
	Weiss = Color3.fromRGB(250, 248, 242),
	Creme = Color3.fromRGB(255, 244, 224),
	Stein = Color3.fromRGB(196, 188, 182),
	SteinHell = Color3.fromRGB(222, 214, 204),
	Fels = Color3.fromRGB(146, 142, 156),
	Metall = Color3.fromRGB(78, 84, 108),
	Asphalt = Color3.fromRGB(100, 104, 122),
	Gehweg = Color3.fromRGB(216, 210, 202),
	Bordstein = Color3.fromRGB(240, 236, 228),
	Linie = Color3.fromRGB(252, 248, 236),
	Glas = Color3.fromRGB(184, 222, 242),
	Lampe = Color3.fromRGB(255, 226, 150),
	Laub = Color3.fromRGB(128, 198, 112),
	LaubDunkel = Color3.fromRGB(98, 172, 108),
	Hecke = Color3.fromRGB(112, 182, 104),
	Stiel = Color3.fromRGB(96, 160, 88),
	SchildBlau = Color3.fromRGB(66, 98, 156),
	Koralle = Color3.fromRGB(250, 122, 134),
	Gold = Color3.fromRGB(240, 198, 96),
}

local BLUETEN = {
	Color3.fromRGB(255, 150, 182),
	Color3.fromRGB(255, 226, 110),
	Color3.fromRGB(250, 250, 255),
	Color3.fromRGB(200, 162, 255),
	Color3.fromRGB(255, 172, 120),
}

-- Türfarben und Fensterläden, abwechselnd nach Hausnummer
local TUER_FARBEN = {
	Color3.fromRGB(86, 136, 200),
	Color3.fromRGB(204, 92, 104),
	Color3.fromRGB(96, 168, 140),
	Color3.fromRGB(150, 110, 192),
	Color3.fromRGB(226, 146, 72),
}
local LADEN_FARBEN = {
	Color3.fromRGB(116, 174, 222),
	Color3.fromRGB(240, 142, 152),
	Color3.fromRGB(140, 202, 160),
	Color3.fromRGB(250, 202, 112),
	Color3.fromRGB(190, 160, 230),
}

WorldBuilder.BODEN = BODEN
WorldBuilder.AUSFAHRT_WINKEL = table.clone(AUSFAHRT_WINKEL)

-- Wird beim Bauen gefüllt
local hindernisse: { Vector3 } = {} -- für Natur: hier keine Bäume
local pflasterFormen = {} -- Flächen, unter denen das Gras entfernt wird

----------------------------------------------------------------------
-- Hilfsfunktionen
----------------------------------------------------------------------

-- Führt eine Bau-Funktion aus. Ein Fehler wird gemeldet, der Rest der Welt wird trotzdem gebaut.
local function sicher(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[WorldBuilder] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
	end
end

local function teil(props, parent): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	if props.Shape then
		p.Shape = props.Shape
	end
	for k, v in props do
		if k ~= "Shape" then
			(p :: any)[k] = v
		end
	end
	p.Parent = parent
	return p
end

-- Keil (WedgePart): volle Höhe an der lokalen +Z-Seite, die Schräge zeigt nach -Z und oben
local function keil(props, parent): WedgePart
	local p = Instance.new("WedgePart")
	p.Anchored = true
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

-- Stehender Zylinder, pos = Mittelpunkt
local function zylinder(pos: Vector3, hoehe: number, durchmesser: number, props, parent): Part
	props = props or {}
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(hoehe, durchmesser, durchmesser)
	props.CFrame = CFrame.new(pos) * AUFRECHT
	return teil(props, parent)
end

-- Zylinder mit beliebiger Lage: die Achse ist die lokale X-Achse von cf
local function zylinderAchseX(cf: CFrame, laenge: number, durchmesser: number, props, parent): Part
	props = props or {}
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(laenge, durchmesser, durchmesser)
	props.CFrame = cf
	return teil(props, parent)
end

local function kugel(pos: Vector3, durchmesser: number, props, parent): Part
	props = props or {}
	props.Shape = Enum.PartType.Ball
	props.Size = Vector3.new(durchmesser, durchmesser, durchmesser)
	props.CFrame = CFrame.new(pos)
	return teil(props, parent)
end

local function modell(name: string, parent): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function markiere(inst: Instance, tag: string)
	CollectionService:AddTag(inst, tag)
end

-- Modelle, die der Client bewegt, sollen beim Streaming vollständig ankommen
local function alsGanzes(m: Model)
	pcall(function()
		(m :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
end

-- Lampenkopf, der nachts leuchtet. Atmosphaere schaltet Material und Lichter um.
local function nachtlicht(p: BasePart, reichweite: number?, helligkeit: number?): BasePart
	markiere(p, "Nachtlicht")
	if reichweite then
		local licht = Instance.new("PointLight")
		licht.Range = reichweite
		licht.Brightness = helligkeit or 1.2
		licht.Color = Color3.fromRGB(255, 214, 150)
		licht.Shadows = false
		licht.Enabled = false -- tagsüber aus
		licht.Parent = p
	end
	return p
end

-- Fensterscheibe, die nachts warm leuchtet. Die Tagesfarbe steht im Attribut TagFarbe.
local function fensterLicht(p: BasePart)
	p:SetAttribute("TagFarbe", p.Color)
	markiere(p, "Fensterlicht")
end

local function hindernis(pos: Vector3)
	table.insert(hindernisse, Vector3.new(pos.X, BODEN, pos.Z))
end

-- Schild, das über einem Teil schwebt
local function schwebeSchild(
	adornee: BasePart,
	text: string,
	hoehe: number,
	maxDistanz: number?,
	breite: number?,
	hoehePixel: number?
)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Schild"
	gui.Size = UDim2.fromOffset(breite or 220, hoehePixel or 50)
	gui.StudsOffset = Vector3.new(0, hoehe, 0)
	gui.MaxDistance = maxDistanz or 120
	gui.LightInfluence = 0
	gui.Adornee = adornee

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0.3
	label.TextStrokeColor3 = Color3.fromRGB(40, 60, 110)
	label.Parent = gui

	gui.Parent = adornee
	return gui
end

-- Schrift auf einer Seite eines Teils (Standard: Vorderseite, lokales -Z)
local function schrift(p: BasePart, text: string, farbe: Color3, seite: Enum.NormalId?)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Schrift"
	gui.Face = seite or Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.3

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(0.92, 0.84)
	label.Position = UDim2.fromScale(0.04, 0.08)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = farbe
	label.Parent = gui

	gui.Parent = p
	return gui
end

-- Weißer Strich auf der Straße (Mittellinie, Zebrastreifen)
local function strich(cf: CFrame, groesse: Vector3, parent)
	teil({
		Name = "Strich",
		Size = groesse,
		CFrame = cf,
		Color = FARBE.Linie,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, parent)
end

-- Gelee-Laterne: Fuß, weißer Mast, Gelee-Tropfen (Nachtlicht) mit Perle. pos = Boden unter der Laterne.
local function laterne(pos: Vector3, parent, mitLicht: boolean)
	local m = modell("Laterne", parent)
	zylinder(pos + Vector3.new(0, 0.4, 0), 0.8, 1.1, { Name = "Fuss", Color = GeleeLaterne.MAST }, m)
	zylinder(pos + Vector3.new(0, 4.6, 0), 8.4, 0.38, { Name = "Mast", Color = GeleeLaterne.MAST }, m)
	local kopf = kugel(pos + Vector3.new(0, 9.6, 0), 1.7, {
		Name = "Lampe",
		Color = FARBE.Lampe,
		CanCollide = false,
		CastShadow = false,
	}, m)
	nachtlicht(kopf, if mitLicht then 22 else nil, 1.5)
	local farbe = GeleeLaterne.kopf(kopf)
	kugel(pos + Vector3.new(0, 3.2, 0), 0.65, { Name = "Zierring", Color = farbe, CanCollide = false }, m)
	kugel(pos + Vector3.new(0, 10.8, 0), 0.55, {
		Name = "Spitze",
		Color = farbe,
		Material = Enum.Material.Glass,
		Transparency = GeleeLaterne.DURCHSICHT,
		CanCollide = false,
	}, m)
	return m
end

-- Wimpelkette (Stil "Bonbon-Hafen") von a nach b mit Durchhang: Leine aus geraden Stücken, an jedem
-- Stück hängt in der Mitte ein Dreieck (zwei Keile) mit der Spitze nach unten. Rein dekorativ.
local WIMPEL_FARBEN = {
	Color3.fromRGB(255, 111, 142),
	Color3.fromRGB(255, 210, 58),
	Color3.fromRGB(63, 191, 149),
	Color3.fromRGB(90, 142, 234),
	Color3.fromRGB(255, 255, 255),
	Color3.fromRGB(155, 107, 255),
}
local function wimpelkette(a: Vector3, b: Vector3, anzahl: number, durchhang: number, parent)
	local m = modell("Wimpelkette", parent)
	local function punkt(t: number): Vector3
		return a:Lerp(b, t) - Vector3.new(0, durchhang * 4 * t * (1 - t), 0)
	end
	local entlang = Vector3.new(b.X - a.X, 0, b.Z - a.Z).Unit
	local quer = Vector3.yAxis:Cross(entlang)
	local w = math.min(1.3, (b - a).Magnitude / anzahl * 0.75)
	local h = w * 1.3
	for i = 1, anzahl do
		local p0, p1 = punkt((i - 1) / anzahl), punkt(i / anzahl)
		local l = (p1 - p0).Magnitude
		local leine = CFrame.lookAt((p0 + p1) / 2, p1) * CFrame.Angles(0, math.pi / 2, 0)
		teil({
			Name = "Leine",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(l, 0.08, 0.08),
			CFrame = leine,
			Color = FARBE.Weiss,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
		}, m)
		-- Dreieck: lokal Z entlang der Leine, Y oben; zwei rechtwinklige Hälften (Keile)
		local r = CFrame.fromMatrix((p0 + p1) / 2, quer, Vector3.yAxis)
		local farbe = WIMPEL_FARBEN[(i - 1) % #WIMPEL_FARBEN + 1]
		for _, seite in { 1, -1 } do
			local dreh = if seite == 1 then CFrame.Angles(math.pi, 0, 0) else CFrame.Angles(0, 0, math.pi)
			keil({
				Name = "Wimpel",
				Size = Vector3.new(0.06, h, w / 2),
				CFrame = r * CFrame.new(0, -h / 2 - 0.04, seite * w / 4) * dreh,
				Color = farbe,
				Material = Enum.Material.Fabric,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
			}, m)
		end
	end
	return m
end

-- Wegweiser mit Pfeil-Schildern. ziele: { { text = "Hafen", ort = Vector3 } }
local function wegweiser(pos: Vector3, ziele, parent)
	local m = modell("Wegweiser", parent)
	zylinder(pos + Vector3.new(0, 4.4, 0), 8.8, 0.45, {
		Name = "Pfahl",
		Color = FARBE.Holz,
		Material = Enum.Material.Wood,
	}, m)
	kugel(pos + Vector3.new(0, 8.95, 0), 0.75, { Name = "Knauf", Color = FARBE.Koralle, CanCollide = false }, m)
	for i, ziel in ziele do
		local richtung = Vector3.new(ziel.ort.X - pos.X, 0, ziel.ort.Z - pos.Z)
		if richtung.Magnitude > 0.1 then
			richtung = richtung.Unit
			local laenge = 1.6 + 0.6 * string.len(ziel.text)
			-- 0,15 vom Mittelpunkt: das Brett steckt etwas im Pfahl (Radius 0,225) statt davor zu schweben
			local mitte = pos + richtung * (0.15 + laenge / 2) + Vector3.new(0, 8.1 - (i - 1) * 1.15, 0)
			local cf = CFrame.fromMatrix(mitte, richtung, Vector3.yAxis)
			local brett = teil({
				Name = "Pfeil",
				Size = Vector3.new(laenge, 0.95, 0.22),
				CFrame = cf,
				Color = FARBE.Creme,
				CanCollide = false,
			}, m)
			teil({
				Name = "Pfeilspitze",
				Size = Vector3.new(0.68, 0.68, 0.22),
				CFrame = cf * CFrame.new(laenge / 2, 0, 0) * CFrame.Angles(0, 0, math.rad(45)),
				Color = FARBE.Creme,
				CanCollide = false,
			}, m)
			schrift(brett, ziel.text, FARBE.SchildBlau, Enum.NormalId.Front)
			schrift(brett, ziel.text, FARBE.SchildBlau, Enum.NormalId.Back)
		end
	end
	return m
end

-- Holzfass mit zwei Metallringen. pos = Boden unter dem Fass.
local function fass(pos: Vector3, parent, farbe: Color3?)
	local m = modell("Fass", parent)
	zylinder(pos + Vector3.new(0, 1.4, 0), 2.8, 2.2, {
		Name = "Fass",
		Color = farbe or FARBE.Holz,
		Material = Enum.Material.Wood,
	}, m)
	for _, y in { 0.65, 2.15 } do
		zylinder(pos + Vector3.new(0, y, 0), 0.22, 2.3, { Name = "Ring", Color = FARBE.Metall, CanCollide = false }, m)
	end
	return m
end

-- Holzkiste. cf = Boden-Mitte der Kiste.
local function kiste(cf: CFrame, groesse: number, parent)
	local k = teil({
		Name = "Kiste",
		Size = Vector3.new(groesse, groesse, groesse),
		CFrame = cf * CFrame.new(0, groesse / 2, 0),
		Color = FARBE.Holz,
		Material = Enum.Material.WoodPlanks,
	}, parent)
	-- dunkle Leisten oben (Oberkante knapp unter dem Deckel, sonst flackern die Flächen)
	teil({
		Name = "Leiste",
		Size = Vector3.new(groesse + 0.08, 0.25, groesse + 0.08),
		CFrame = cf * CFrame.new(0, groesse - 0.145, 0),
		Color = FARBE.HolzDunkel,
		Material = Enum.Material.Wood,
		CanCollide = false,
	}, parent)
	return k
end

-- Sitzbank. cf = Boden-Mitte, Sitzende schauen nach lokal -Z.
local function bank(cf: CFrame, parent)
	local m = modell("Bank", parent)
	teil({
		Name = "Sitz",
		Size = Vector3.new(6, 0.35, 1.8),
		CFrame = cf * CFrame.new(0, 1.75, 0),
		Color = FARBE.Holz,
		Material = Enum.Material.WoodPlanks,
	}, m)
	teil({
		Name = "Lehne",
		Size = Vector3.new(6, 1.3, 0.3),
		CFrame = cf * CFrame.new(0, 2.5, 0.85) * CFrame.Angles(math.rad(12), 0, 0), -- steht auf dem Sitz
		Color = FARBE.Holz,
		Material = Enum.Material.WoodPlanks,
	}, m)
	for _, x in { -2.6, 2.6 } do
		teil({
			Name = "Bein",
			Size = Vector3.new(0.3, 2.0, 1.6),
			CFrame = cf * CFrame.new(x, 0.85, 0.1),
			Color = FARBE.Metall,
		}, m)
	end
	return m
end

-- Rundes Blumenbeet mit Steinrand. mitte = Boden in der Mitte.
local function blumenbeet(mitte: Vector3, durchmesser: number, parent, versatz: number)
	local m = modell("Blumenbeet", parent)
	zylinder(mitte + Vector3.new(0, 0.3, 0), 0.8, durchmesser + 0.6, {
		Name = "Rand",
		Color = FARBE.Stein,
		Material = Enum.Material.Cobblestone,
	}, m)
	zylinder(mitte + Vector3.new(0, 0.4, 0), 0.7, durchmesser, {
		Name = "Erde",
		Color = Color3.fromRGB(122, 192, 104),
		Material = Enum.Material.Grass,
	}, m)
	local anzahl = 7
	for i = 1, anzahl do
		local w = (i / anzahl + versatz) * math.pi * 2
		local r = if i % 2 == 0 then durchmesser * 0.34 else durchmesser * 0.22
		local p = mitte + Vector3.new(math.cos(w) * r, 0, math.sin(w) * r)
		zylinder(p + Vector3.new(0, 1.15, 0), 0.8, 0.16, {
			Name = "Stiel",
			Color = FARBE.Stiel,
			CanCollide = false,
			CastShadow = false,
		}, m)
		kugel(p + Vector3.new(0, 1.6, 0), 0.62, {
			Name = "Bluete",
			Color = BLUETEN[(i + math.floor(versatz * 10)) % #BLUETEN + 1],
			CanCollide = false,
		}, m)
	end
	kugel(mitte + Vector3.new(0, 1.25, 0), 1.8, { Name = "Busch", Color = FARBE.Laub, CanCollide = false }, m)
	return m
end

----------------------------------------------------------------------
-- Gelände: Meer, Strand, Wiese (Farben und Wasser-Optik macht Atmosphaere)
----------------------------------------------------------------------

local function baueGelaende()
	local terrain = Workspace.Terrain
	terrain:Clear()

	-- Meeresgrund und Wasser (Wasseroberfläche auf Höhe 0)
	terrain:FillBlock(CFrame.new(0, -30, 0), Vector3.new(2048, 12, 2048), Enum.Material.Sand)
	terrain:FillBlock(CFrame.new(0, -12, 0), Vector3.new(2048, 24, 2048), Enum.Material.Water)

	-- Strand in Stufen, damit man aus dem Wasser wieder hochkommt
	terrain:FillCylinder(CFrame.new(0, -10.5, 0), 27, 285, Enum.Material.Sand) -- Oberkante 3
	terrain:FillCylinder(CFrame.new(0, -9.25, 0), 29.5, 274, Enum.Material.Sand) -- Oberkante 5,5
	terrain:FillCylinder(CFrame.new(0, -8, 0), 32, 262, Enum.Material.Sand) -- Oberkante 8

	-- Wiese
	terrain:FillCylinder(CFrame.new(0, -8, 0), 32, 228, Enum.Material.Grass)
end

-- Prüft, ob ein Punkt auf einer gepflasterten Fläche liegt (rand: so viel größer gelten die Flächen)
local function aufPflaster(x: number, z: number, rand: number?): boolean
	local m = rand or 0
	for _, f in pflasterFormen do
		if f.art == "ring" then
			local r = math.sqrt(x * x + z * z)
			if r >= f.innen - m and r <= f.aussen + m then
				return true
			end
		elseif f.art == "kreis" then
			local dx, dz = x - f.x, z - f.z
			local rr = f.r + m
			if dx * dx + dz * dz <= rr * rr then
				return true
			end
		elseif f.art == "rechteck" then
			local lokal = f.cf:PointToObjectSpace(Vector3.new(x, f.cf.Y, z))
			if math.abs(lokal.X) <= f.halbX + m and math.abs(lokal.Z) <= f.halbZ + m then
				return true
			end
		end
	end
	return false
end

local function pflasterRechteck(cf: CFrame, breiteX: number, laengeZ: number)
	table.insert(pflasterFormen, { art = "rechteck", cf = cf, halbX = breiteX / 2, halbZ = laengeZ / 2 })
end

-- Unter Straßen und Plätzen wird das Gras zu Sand, damit kein Deko-Gras durch das Pflaster wächst.
-- Eine Zelle (4x4 Studs) zählt, wenn ihre Mitte auf dem Pflaster liegt oder höchstens PFLASTER_RAND daneben
-- (mehr gäbe sichtbare Sandstreifen neben den Wegen). Früher mussten alle vier Ecken auf dem Pflaster liegen, dann blieb unter schmalen, schrägen Wegen
-- (Zufahrt zum Autohaus, Ausfahrten) fast überall Gras. Das fiel erst auf, als das Stadtgelände 2 Studs
-- tiefer kam (vorher lag es über den Wegen).
local PFLASTER_RAND = 0.5
local function entferneGrasUnterPflaster()
	local terrain = Workspace.Terrain
	local R = 264
	local region = Region3.new(Vector3.new(-R, BODEN - 4, -R), Vector3.new(R, BODEN, R))
	local materialien, belegung = terrain:ReadVoxels(region, 4)
	local groesse = materialien.Size
	for i = 1, groesse.X do
		local x = -R + (i - 0.5) * 4
		local spalte = materialien[i][1]
		for k = 1, groesse.Z do
			if spalte[k] == Enum.Material.Grass then
				local z = -R + (k - 0.5) * 4
				if aufPflaster(x, z, PFLASTER_RAND) then
					spalte[k] = Enum.Material.Sand
				end
			end
		end
	end
	terrain:WriteVoxels(region, 4, materialien, belegung)
end

-- Stadtinsel-Gelände auf die geplante Höhe bringen.
-- FillBlock, FillCylinder und FillBall schreiben die Füllung als Anteil der Zelle (Oberkante 8 = Zelle
-- 4..8 ganz voll). Roblox zeichnet die Oberfläche aber bei Unterkante + 2 + 4 * Füllung (gemessen am
-- Festland, siehe Gelaende.luau): Die ganze Stadtinsel lag dadurch 2 Studs zu hoch, Vorplätze,
-- Hafenplatz und Sockel steckten im Sand. Hier wird jede Landspalte so umgeschrieben, dass die
-- Oberfläche wieder dort liegt, wo die Füllung sie meint. Nur Zellen, die Gelaende.luau nie anfasst
-- (näher als STADT.schutz an der Mitte); Wasser und Meeresgrund bleiben, wie sie sind.
local ANGLEICH_R = 296 -- = Weltkarte.STADT.schutz
local ANGLEICH_UNTEN, ANGLEICH_OBEN = -8, 24 -- Höhenbereich (Vielfache von 4)

local function stadtGelaendeAngleichen(): number
	local terrain = Workspace.Terrain
	local R = math.ceil(ANGLEICH_R / 4) * 4
	local region = Region3.new(Vector3.new(-R, ANGLEICH_UNTEN, -R), Vector3.new(R, ANGLEICH_OBEN, R))
	local materialien, belegung = terrain:ReadVoxels(region, 4)
	local groesse = materialien.Size
	local LUFT, WASSER = Enum.Material.Air, Enum.Material.Water
	local geaendert = 0
	for i = 1, groesse.X do
		local x0 = -R + (i - 1) * 4
		local nx = math.max(x0, math.min(0, x0 + 4)) -- nächster Punkt der Zelle zur Mitte
		local mx, mb = materialien[i], belegung[i]
		for k = 1, groesse.Z do
			local z0 = -R + (k - 1) * 4
			local nz = math.max(z0, math.min(0, z0 + 4))
			if nx * nx + nz * nz >= ANGLEICH_R * ANGLEICH_R then
				continue
			end
			-- oberste feste Zelle der Spalte (Wasser zählt nicht als fest)
			local oben = nil
			for j = groesse.Y, 1, -1 do
				local mat = mx[j][k]
				if mat ~= LUFT and mat ~= WASSER and mb[j][k] > 0 then
					oben = j
					break
				end
			end
			if not oben or oben < 2 then
				continue
			end
			-- Unter Wasser nichts ändern (Meeresgrund, Hafenbecken)
			if oben < groesse.Y and mx[oben + 1][k] == WASSER then
				continue
			end
			local yb = ANGLEICH_UNTEN + (oben - 1) * 4
			local hoehe = yb + 4 * mb[oben][k] -- so hoch soll die Oberfläche liegen
			if hoehe <= 0.5 then
				continue
			end
			local material = mx[oben][k]
			local fOben = math.clamp((hoehe - 2 - yb) / 4, 0, 1)
			local fDarunter = math.clamp((hoehe - 2 - (yb - 4)) / 4, 0, 1)
			if fOben < 0.02 then
				mx[oben][k] = LUFT
				mb[oben][k] = 0
				mx[oben - 1][k] = material -- das Oberflächen-Material wandert eine Zelle nach unten
			else
				mb[oben][k] = fOben
			end
			mb[oben - 1][k] = fDarunter
			geaendert += 1
		end
	end
	terrain:WriteVoxels(region, 4, materialien, belegung)
	return geaendert
end

-- Misst nach dem Bau, wo das Gelände der Stadtinsel wirklich liegt (Ausgabe im Output-Fenster).
local function stadtBodenMessen()
	task.delay(2, function()
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { Workspace.Terrain }
		local punkte = {
			{ "Wiese bei der Wabbel-Werkstatt", Vector3.new(-27, 40, 118) },
			{ "Wiese innen", Vector3.new(60, 40, 60) },
			{ "Strand", Vector3.new(-245, 40, -20) },
			{ "Meer vor dem Hafen (Soll 0)", Vector3.new(60, 40, 300) },
		}
		local teile = {}
		for _, p in punkte do
			local treffer = Workspace:Raycast(p[2], Vector3.new(0, -80, 0), params)
			table.insert(
				teile,
				string.format("%s %s", p[1], if treffer then string.format("%.1f", treffer.Position.Y) else "?")
			)
		end
		print(string.format("[Gelaende] Stadtinsel-Boden (Soll %d): %s", BODEN, table.concat(teile, ", ")))
	end)
end

----------------------------------------------------------------------
-- Straßen, Gehwege, Laternen, Wegweiser
----------------------------------------------------------------------

-- Entfernt das offene Intervall (t1, t2) aus einer Liste von Intervallen
local function schneideAus(intervalle, t1: number, t2: number)
	local neu = {}
	for _, iv in intervalle do
		local a, b = iv[1], iv[2]
		if t2 <= a or t1 >= b then
			table.insert(neu, iv)
		else
			if t1 > a then
				table.insert(neu, { a, t1 })
			end
			if t2 < b then
				table.insert(neu, { t2, b })
			end
		end
	end
	return neu
end

-- Ein Streifen rund um den Ring aus 64 geraden Stücken (Gehweg oder Bordstein).
-- Lücken dort, wo eine gerade Straße hindurchführt.
-- luecken: { { achse = "x" | "z", seite = 1 | -1 } }: "x" = Straße entlang Z bei |x| < 9 auf der Seite z*seite > 0
--          oder { winkel = Grad, halb = Studs }: Lücke ±halb um die Gerade von der Mitte in Richtung winkel
local function ringStreifen(ordner, name: string, innen: number, aussen: number, hoehen, farbe, material, luecken)
	local n = 64
	local halb = math.pi / n
	local mitte = (innen + aussen) / 2
	local breite = aussen - innen
	local laenge = 2 * aussen * math.tan(halb) + 0.2
	local grenze = GERADE_BREITE / 2
	for j = 0, n - 1 do
		local w = j * 2 * halb
		local normale = Vector3.new(math.cos(w), 0, math.sin(w))
		local tangente = Vector3.new(-math.sin(w), 0, math.cos(w))
		local m = normale * mitte
		local intervalle = { { -laenge / 2, laenge / 2 } }
		for _, l in luecken do
			local mitteAchse, tangAchse, andere
			local halbLuecke = grenze
			local seite = l.seite or 1
			if l.winkel then
				-- quer = Abstand seitlich der Geraden, andere = Abstand entlang der Geraden
				local wl = math.rad(l.winkel)
				local richtung = Vector3.new(math.cos(wl), 0, math.sin(wl))
				local querR = Vector3.new(-math.sin(wl), 0, math.cos(wl))
				mitteAchse, tangAchse, andere = m:Dot(querR), tangente:Dot(querR), m:Dot(richtung)
				halbLuecke = l.halb or grenze
			elseif l.achse == "x" then
				mitteAchse, tangAchse, andere = m.X, tangente.X, m.Z
			else
				mitteAchse, tangAchse, andere = m.Z, tangente.Z, m.X
			end
			if andere * seite > 0 and math.abs(tangAchse) > 1e-6 then
				local t1 = (-halbLuecke - mitteAchse) / tangAchse
				local t2 = (halbLuecke - mitteAchse) / tangAchse
				intervalle = schneideAus(intervalle, math.min(t1, t2), math.max(t1, t2))
			end
		end
		local oben = hoehen[j % 2 + 1]
		for _, iv in intervalle do
			local a, b = iv[1], iv[2]
			if b - a > 0.4 then
				local pos = m + tangente * ((a + b) / 2) + Vector3.new(0, oben - 0.6, 0)
				teil({
					Name = name,
					Size = Vector3.new(breite, 1.2, b - a),
					CFrame = CFrame.lookAt(pos, pos + tangente),
					Color = farbe,
					Material = material,
				}, ordner)
			end
		end
	end
end

local function baueStrassen(welt: Folder)
	local ordner = modell("Strassen", welt)

	-- Ringstraße aus geraden Stücken
	local halb = math.pi / RING_STUECKE
	local aussenKante = RING_RADIUS + RING_BREITE / 2
	local laenge = 2 * aussenKante * math.tan(halb) + 0.3
	for i = 0, RING_STUECKE - 1 do
		local w = (2 * i + 1) * halb
		local oben = RING_OBEN[i % 2 + 1]
		local pos = Vector3.new(math.cos(w) * RING_RADIUS, oben - 0.5, math.sin(w) * RING_RADIUS)
		local tangente = Vector3.new(-math.sin(w), 0, math.cos(w))
		local cf = CFrame.lookAt(pos, pos + tangente)
		teil({
			Name = "Strasse",
			Size = Vector3.new(RING_BREITE, 1, laenge),
			CFrame = cf,
			Color = FARBE.Asphalt,
			Material = Enum.Material.Asphalt,
		}, ordner)
		-- gestrichelte Mittellinie
		for _, z in { -7.9, 7.9 } do
			strich(cf * CFrame.new(0, 0.52, z), Vector3.new(0.5, 0.1, 5), ordner)
		end
	end
	table.insert(pflasterFormen, { art = "ring", innen = GEHWEG_INNEN[1] + 0.4, aussen = GEHWEG_AUSSEN[2] - 0.2 })

	-- Vier gerade Straßen vom Platz zum Ring, die nach +Z läuft weiter bis zum Hafenplatz
	local function gerade(mitte: Vector3, laengeStrasse: number, entlangX: boolean)
		local cf = CFrame.new(mitte.X, GERADE_OBEN - 0.5, mitte.Z)
		if entlangX then
			cf = cf * CFrame.Angles(0, math.rad(90), 0)
		end
		teil({
			Name = "Strasse",
			Size = Vector3.new(GERADE_BREITE, 1, laengeStrasse),
			CFrame = cf,
			Color = FARBE.Asphalt,
			Material = Enum.Material.Asphalt,
		}, ordner)
		pflasterRechteck(cf, GERADE_BREITE + 2 * GEHWEG_GERADE - 0.6, laengeStrasse)
	end
	gerade(Vector3.new(0, 0, (30 + 240) / 2), 240 - 30, false)
	gerade(Vector3.new(0, 0, -90), 120, false)
	gerade(Vector3.new(90, 0, 0), 120, true)
	gerade(Vector3.new(-90, 0, 0), 120, true)

	-- Mittellinien der geraden Straßen (nicht auf der Kreuzung mit dem Ring)
	local function striche(richtung: Vector3, von: number, bis: number)
		local d = von
		while d <= bis do
			if math.abs(d - RING_RADIUS) > 16 then
				local p = Vector3.new(richtung.X * d, GERADE_OBEN + 0.02, richtung.Z * d)
				strich(CFrame.lookAt(p, p + richtung), Vector3.new(0.5, 0.1, 5), ordner)
			end
			d += 12
		end
	end
	striche(Vector3.zAxis, 50, 232)
	striche(-Vector3.zAxis, 50, 134)
	striche(Vector3.xAxis, 50, 134)
	striche(-Vector3.xAxis, 50, 134)

	-- Zebrastreifen am Platz
	for _, richtung in { Vector3.zAxis, -Vector3.zAxis, Vector3.xAxis, -Vector3.xAxis } do
		local quer = Vector3.new(richtung.Z, 0, -richtung.X)
		for k = 0, 5 do
			local p = richtung * 37.5 + quer * (-7.5 + 3 * k)
			local pos = Vector3.new(p.X, GERADE_OBEN + 0.02, p.Z)
			strich(CFrame.lookAt(pos, pos + richtung), Vector3.new(1.6, 0.1, 5), ordner)
		end
	end

	-- Gehwege und Bordsteine rund um den Ring
	local alleLuecken = {
		{ achse = "x", seite = 1 },
		{ achse = "x", seite = -1 },
		{ achse = "z", seite = 1 },
		{ achse = "z", seite = -1 },
	}
	-- außen: Lücken für die Hafenstraße und die drei Ausfahrten zum Festland
	local hafenLuecke = { { achse = "x", seite = 1 } }
	for _, grad in AUSFAHRT_WINKEL do
		table.insert(hafenLuecke, { winkel = grad, halb = AUSFAHRT_HALB })
	end
	local bordHoehen = { GEHWEG_RING_OBEN[1] + 0.05, GEHWEG_RING_OBEN[2] + 0.05 }
	ringStreifen(
		ordner,
		"Gehweg",
		GEHWEG_INNEN[1],
		GEHWEG_INNEN[2],
		GEHWEG_RING_OBEN,
		FARBE.Gehweg,
		Enum.Material.Concrete,
		alleLuecken
	)
	ringStreifen(
		ordner,
		"Bordstein",
		GEHWEG_INNEN[2] - 0.45,
		GEHWEG_INNEN[2] + 0.1,
		bordHoehen,
		FARBE.Bordstein,
		Enum.Material.SmoothPlastic,
		alleLuecken
	)
	ringStreifen(
		ordner,
		"Gehweg",
		GEHWEG_AUSSEN[1],
		GEHWEG_AUSSEN[2],
		GEHWEG_RING_OBEN,
		FARBE.Gehweg,
		Enum.Material.Concrete,
		hafenLuecke
	)
	ringStreifen(
		ordner,
		"Bordstein",
		GEHWEG_AUSSEN[1] - 0.1,
		GEHWEG_AUSSEN[1] + 0.45,
		bordHoehen,
		FARBE.Bordstein,
		Enum.Material.SmoothPlastic,
		hafenLuecke
	)

	-- Gehwege neben den geraden Straßen (beide Seiten), von bis = Abstand von der Mitte
	local function gehwegeEntlang(entlangZ: boolean, von: number, bis: number)
		local laengeWeg = bis - von
		local mitteL = (von + bis) / 2
		for _, seite in { -1, 1 } do
			local function streifen(name: string, quer: number, breite: number, oben: number, farbe, material)
				local pos = if entlangZ
					then Vector3.new(quer, oben - 0.6, mitteL)
					else Vector3.new(mitteL, oben - 0.6, quer)
				local groesse = if entlangZ
					then Vector3.new(breite, 1.2, laengeWeg)
					else Vector3.new(laengeWeg, 1.2, breite)
				teil({
					Name = name,
					Size = groesse,
					CFrame = CFrame.new(pos),
					Color = farbe,
					Material = material,
				}, ordner)
			end
			streifen(
				"Gehweg",
				seite * (GERADE_BREITE / 2 + GEHWEG_GERADE / 2),
				GEHWEG_GERADE,
				GEHWEG_GERADE_OBEN,
				FARBE.Gehweg,
				Enum.Material.Concrete
			)
			streifen(
				"Bordstein",
				seite * (GERADE_BREITE / 2 + 0.175),
				0.55,
				GEHWEG_GERADE_OBEN + 0.05,
				FARBE.Bordstein,
				Enum.Material.SmoothPlastic
			)
		end
	end
	gehwegeEntlang(true, 30.6, 137.6)
	gehwegeEntlang(true, -137.6, -30.6)
	gehwegeEntlang(false, 30.6, 137.6)
	gehwegeEntlang(false, -137.6, -30.6)
	gehwegeEntlang(true, 162.2, 236.5)

	-- Laternen am Ring: innerer Gehweg, jede zweite mit Licht
	for k = 0, 15 do
		local w = math.rad(11.25 + 22.5 * k)
		local r = GEHWEG_INNEN[1] + 0.4
		local pos = Vector3.new(math.cos(w) * r, GEHWEG_RING_OBEN[1], math.sin(w) * r)
		laterne(pos, ordner, k % 2 == 0)
	end

	-- Laternen an den geraden Straßen, außen auf dem Gehweg, abwechselnd die Seiten
	local q = GERADE_BREITE / 2 + GEHWEG_GERADE - 0.4 -- 11.6
	local nr = 0
	local function laterneBei(x: number, z: number)
		nr += 1
		laterne(Vector3.new(x, GEHWEG_GERADE_OBEN, z), ordner, nr % 3 == 1)
	end
	for _, d in { 50, 100 } do
		laterneBei(q, d) -- +Z, Ostseite
		laterneBei(-q, -d) -- -Z, Westseite
		laterneBei(d, -q) -- +X
		laterneBei(-d, q) -- -X
	end
	for _, d in { 75, 125 } do
		laterneBei(-q, d)
		laterneBei(q, -d)
		laterneBei(d, q)
		laterneBei(-d, -q)
	end
	laterneBei(q, 192)
	laterneBei(-q, 218)

	-- Wegweiser an der Kreuzung Ring / Hafenstraße (innen, auf der Wiese neben dem Gehweg)
	local kreuzung = Vector3.new(-13.6, BODEN, 134.6)
	wegweiser(kreuzung, {
		{ text = "Hafen", ort = Vector3.new(0, 0, 250) },
		{ text = "Leuchtturm", ort = Vector3.new(119, 0, 206) },
		{ text = "Werkstatt", ort = WERKSTATT_MITTE },
		{ text = "Marktplatz", ort = Vector3.zero },
	}, ordner)
	hindernis(kreuzung)
end

----------------------------------------------------------------------
-- Marktplatz mit Brunnen und Glibb-Statue
----------------------------------------------------------------------

-- Glibb-Statue aus Gelee-Kugeln. basis = Oberkante des Sockels, blick = Blickrichtung
local function glibbStatue(parent, basis: Vector3, blick: Vector3)
	local m = modell("GlibbStatue", parent)
	local cf = CFrame.lookAt(basis, basis + blick)
	local gelee = {
		Color = Config.Farben.Glibb,
		Material = Enum.Material.Glass,
		Transparency = 0.22,
		Reflectance = 0.12,
	}
	local function geleeKugel(name: string, y: number, d: number)
		local props = table.clone(gelee)
		props.Name = name
		return kugel((cf * CFrame.new(0, y, 0)).Position, d, props, m)
	end
	geleeKugel("Bauch", 2.6, 6)
	local brust = geleeKugel("Brust", 4.7, 4.8)
	local spitze = geleeKugel("Spitze", 6.5, 3.4)

	-- Punkt auf der Kugeloberfläche in Richtung (lokal), etwas eingesunken
	local function aufKugel(k: BasePart, radius: number, richtung: Vector3, einsinken: number): Vector3
		local lokal = cf:VectorToWorldSpace(richtung.Unit)
		return k.Position + lokal * (radius - einsinken)
	end
	local fein = { CanCollide = false, CanQuery = false, CastShadow = false }
	for _, s in { -1, 1 } do
		local richtung = Vector3.new(s * 0.33, 0.42, -0.85)
		local auge = aufKugel(brust, 2.4, richtung, 0.25)
		kugel(auge, 1.25, { Name = "Auge", Color = Config.Farben.Auge, CanCollide = false }, m)
		local pupille = aufKugel(brust, 2.4, richtung, -0.28)
		kugel(pupille, 0.62, { Name = "Pupille", Color = Config.Farben.Pupille, CanCollide = false }, m)
		local glanz = pupille + cf:VectorToWorldSpace(Vector3.new(-0.12, 0.14, -0.2))
		kugel(glanz, 0.22, {
			Name = "Glanz",
			Color = Color3.fromRGB(255, 255, 255),
			Material = Enum.Material.Neon,
			CanCollide = false,
			CastShadow = false,
		}, m)
		local backe = aufKugel(brust, 2.4, Vector3.new(s * 0.66, 0.06, -0.75), 0.12)
		local props = table.clone(fein)
		props.Name = "Backe"
		props.Color = Color3.fromRGB(255, 160, 190)
		props.Transparency = 0.15
		kugel(backe, 0.62, props, m)
	end
	-- kleiner, flacher Mund
	local mundPos = aufKugel(brust, 2.4, Vector3.new(0, 0.08, -1), 0.06)
	local mund = teil({
		Name = "Mund",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(mundPos) * cf.Rotation,
		Color = Color3.fromRGB(70, 34, 56),
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	}, m)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = Vector3.new(0.9, 0.3, 0.32)
	mesh.Parent = mund
	-- Glanzpunkt oben auf dem Gelee
	local hoch = aufKugel(spitze, 1.7, Vector3.new(-0.45, 0.75, -0.45), 0.35)
	local props = table.clone(fein)
	props.Name = "Glanzpunkt"
	props.Color = Color3.fromRGB(255, 255, 255)
	props.Transparency = 0.35
	kugel(hoch, 0.8, props, m)
	return spitze
end

local function bauePlatz(welt: Folder)
	local platz = modell("Marktplatz", welt)
	local mitte = Vector3.new(0, BODEN, 0)

	-- Pflaster in drei Ringen
	zylinder(Vector3.new(0, BODEN + 0.3, 0), 1, 2 * PLATZ_RADIUS, {
		Name = "Pflaster",
		Color = Color3.fromRGB(204, 188, 170),
		Material = Enum.Material.Cobblestone,
	}, platz)
	zylinder(Vector3.new(0, PLATZ_OBEN - 0.5, 0), 1, 60, {
		Name = "Pflaster",
		Color = Color3.fromRGB(232, 220, 202),
		Material = Enum.Material.Cobblestone,
	}, platz)
	zylinder(Vector3.new(0, BODEN + 0.36, 0), 1, 25, {
		Name = "Pflaster",
		Color = Color3.fromRGB(214, 200, 186),
		Material = Enum.Material.Cobblestone,
	}, platz)
	table.insert(pflasterFormen, { art = "kreis", x = 0, z = 0, r = PLATZ_RADIUS - 0.4 })

	-- Brunnen: Becken, Wasser, Säule, obere Schale
	local stein = { Color = Color3.fromRGB(210, 206, 224), Material = Enum.Material.Concrete }
	local function steinProps(name: string)
		local p = table.clone(stein)
		p.Name = name
		return p
	end
	zylinder(Vector3.new(0, BODEN + 2.03, 0), 2.34, 18, steinProps("Becken"), platz) -- 8,86 bis 11,2
	local wasser = {
		Color = Color3.fromRGB(120, 205, 245),
		Material = Enum.Material.Glass,
		Transparency = 0.35,
		CanCollide = false,
		CastShadow = false,
	}
	local w1 = table.clone(wasser)
	w1.Name = "Wasser"
	zylinder(Vector3.new(0, BODEN + 3.1, 0), 0.3, 15.6, w1, platz)
	zylinder(Vector3.new(0, BODEN + 5.1, 0), 3.8, 2.8, steinProps("Saeule"), platz) -- bis 15
	zylinder(Vector3.new(0, BODEN + 7.45, 0), 0.9, 7, steinProps("Schale"), platz) -- 15 bis 15,9
	local w2 = table.clone(wasser)
	w2.Name = "Wasser"
	zylinder(Vector3.new(0, BODEN + 7.85, 0), 0.2, 6, w2, platz)
	zylinder(Vector3.new(0, BODEN + 8.4, 0), 1, 3.4, {
		Name = "Sockel",
		Color = Color3.fromRGB(242, 238, 232),
		Material = Enum.Material.Marble,
	}, platz) -- bis 16,9

	-- Statue schaut zum Spawn und zur Hafenstraße (+Z)
	local spitze = glibbStatue(platz, Vector3.new(0, BODEN + 8.9, 0), Vector3.zAxis)

	-- Fontäne aus dem Kopf der Statue und Glitzern auf dem Wasser
	local unsichtbar = {
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}
	local d1 = table.clone(unsichtbar)
	d1.Name = "Fontaene"
	d1.Size = Vector3.new(0.6, 0.3, 0.6)
	d1.CFrame = CFrame.new(spitze.Position + Vector3.new(0, 1.8, 0))
	local duese = teil(d1, platz)
	local strahl = Instance.new("ParticleEmitter")
	strahl.Name = "Wasser"
	strahl.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	strahl.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(170, 230, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(70, 160, 255)),
	})
	strahl.LightEmission = 0.35
	strahl.LightInfluence = 0.6
	strahl.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 0.25),
	})
	strahl.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(0.75, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	strahl.Lifetime = NumberRange.new(1.1, 1.5)
	strahl.Rate = 60
	strahl.Speed = NumberRange.new(11, 14)
	strahl.SpreadAngle = Vector2.new(14, 14)
	strahl.Acceleration = Vector3.new(0, -26, 0)
	strahl.EmissionDirection = Enum.NormalId.Top
	strahl.Parent = duese

	local d2 = table.clone(unsichtbar)
	d2.Name = "Wasserglitzer"
	d2.Size = Vector3.new(11, 0.2, 11)
	d2.CFrame = CFrame.new(0, BODEN + 3.35, 0)
	local flaeche = teil(d2, platz)
	local glitzer = Instance.new("ParticleEmitter")
	glitzer.Name = "Glitzer"
	glitzer.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	glitzer.Color = ColorSequence.new(Color3.fromRGB(205, 240, 255))
	glitzer.LightEmission = 0.8
	glitzer.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(0.5, 0.45),
		NumberSequenceKeypoint.new(1, 0),
	})
	glitzer.Lifetime = NumberRange.new(0.6, 1.0)
	glitzer.Rate = 14
	glitzer.Speed = NumberRange.new(0.2, 0.8)
	glitzer.SpreadAngle = Vector2.new(30, 30)
	glitzer.Parent = flaeche

	-- Bänke (schauen zum Brunnen), Blumenbeete dahinter, Laternen am Rand
	for k = 0, 3 do
		local w = math.rad(45 + 90 * k)
		local richtung = Vector3.new(math.cos(w), 0, math.sin(w))
		local bankPos = Vector3.new(0, PLATZ_OBEN, 0) + richtung * 14.5
		bank(CFrame.lookAt(bankPos, Vector3.new(0, PLATZ_OBEN, 0)), platz)
		blumenbeet(Vector3.new(0, PLATZ_OBEN, 0) + richtung * 19.5, 5.6, platz, k * 0.13)
		laterne(Vector3.new(0, BODEN + 0.8, 0) + richtung * 30.5, platz, true)
	end

	-- Wegweiser zwischen Hafenstraße und Laterne, gut sichtbar vom Spawn
	local w = math.rad(60)
	wegweiser(Vector3.new(math.cos(w) * 30, PLATZ_OBEN, math.sin(w) * 30), {
		{ text = "Hafen", ort = Vector3.new(0, 0, 250) },
		{ text = "Werkstatt", ort = WERKSTATT_MITTE },
		{ text = "Post", ort = Vector3.new(-60, 0, -60) },
		{ text = "Leuchtturm", ort = Vector3.new(119, 0, 206) },
	}, platz)

	-- Hier tauchen die Spieler auf, Blick zur Hafenstraße (+Z)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = CFrame.new(0, BODEN + 0.4, 22) * CFrame.Angles(0, math.pi, 0)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = platz

	hindernis(mitte)
end

----------------------------------------------------------------------
-- Bausteine für Häuser
----------------------------------------------------------------------

-- Fenster. cf: Mitte des Fensters auf der Wandfläche, lokales -Z zeigt nach außen.
-- stil: { kreuz = bool, laeden = Color3?, blumen = bool, nr = number }
local function fenster(parent, cf: CFrame, b: number, h: number, stil)
	stil = stil or {}
	local deko = { CanCollide = false, CastShadow = false }
	local function dekoTeil(props)
		for k, v in deko do
			if props[k] == nil then
				props[k] = v
			end
		end
		return teil(props, parent)
	end
	dekoTeil({
		Name = "Fensterrahmen",
		Size = Vector3.new(b + 0.5, h + 0.5, 0.2),
		CFrame = cf * CFrame.new(0, 0, -0.1),
		Color = FARBE.Weiss,
	})
	local scheibe = dekoTeil({
		Name = "Fenster",
		Size = Vector3.new(b, h, 0.2),
		CFrame = cf * CFrame.new(0, 0, -0.15),
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
		Reflectance = 0.15,
	})
	fensterLicht(scheibe)
	if stil.kreuz then
		dekoTeil({
			Name = "Sprosse",
			Size = Vector3.new(0.16, h, 0.1),
			CFrame = cf * CFrame.new(0, 0, -0.3),
			Color = FARBE.Weiss,
		})
		dekoTeil({
			Name = "Sprosse",
			Size = Vector3.new(b, 0.16, 0.1),
			CFrame = cf * CFrame.new(0, h * 0.12, -0.3),
			Color = FARBE.Weiss,
		})
	end
	dekoTeil({
		Name = "Fensterbank",
		Size = Vector3.new(b + 0.8, 0.2, 0.5),
		CFrame = cf * CFrame.new(0, -h / 2 - 0.3, -0.25),
		Color = FARBE.Weiss,
	})
	if stil.laeden then
		local lb = b * 0.5 + 0.1
		for _, s in { -1, 1 } do
			dekoTeil({
				Name = "Fensterladen",
				Size = Vector3.new(lb, h + 0.3, 0.14),
				CFrame = cf * CFrame.new(s * (b / 2 + 0.25 + lb / 2), 0, -0.07),
				Color = stil.laeden,
				Material = Enum.Material.WoodPlanks,
			})
		end
	end
	if stil.blumen then
		dekoTeil({
			Name = "Blumenkasten",
			Size = Vector3.new(b + 0.4, 0.5, 0.6),
			CFrame = cf * CFrame.new(0, -h / 2 - 0.6, -0.7),
			Color = FARBE.Holz,
			Material = Enum.Material.WoodPlanks,
		})
		dekoTeil({
			Name = "Blaetter",
			Size = Vector3.new(b + 0.2, 0.25, 0.45),
			CFrame = cf * CFrame.new(0, -h / 2 - 0.25, -0.7),
			Color = FARBE.Laub,
		})
		local anzahl = math.max(2, math.floor(b / 0.8))
		for i = 1, anzahl do
			local x = -b / 2 + 0.3 + (b - 0.6) * (i - 1) / (anzahl - 1)
			local farbe = BLUETEN[((stil.nr or 0) + i) % #BLUETEN + 1]
			kugel((cf * CFrame.new(x, -h / 2 - 0.05, -0.72)).Position, 0.45, {
				Name = "Bluete",
				Color = farbe,
				CanCollide = false,
				CastShadow = false,
			}, parent)
		end
	end
	return scheibe
end

-- Rundes Fenster (Bullauge). cf wie bei fenster().
local function rundFenster(parent, cf: CFrame, d: number)
	zylinderAchseX(cf * CFrame.new(0, 0, -0.1) * QUER_Z, 0.2, d + 0.5, {
		Name = "Fensterrahmen",
		Color = FARBE.Weiss,
		CanCollide = false,
	}, parent)
	local scheibe = zylinderAchseX(cf * CFrame.new(0, 0, -0.15) * QUER_Z, 0.22, d, {
		Name = "Fenster",
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
		Reflectance = 0.15,
		CanCollide = false,
	}, parent)
	fensterLicht(scheibe)
	return scheibe
end

-- Satteldach. cf: Hausmitte am Boden, der First läuft entlang der lokalen Z-Achse von cf.
-- Für einen First entlang X: cf * CFrame.Angles(0, math.rad(90), 0) übergeben.
-- o: spann (Breite quer zum First), tiefe (Länge entlang First), wandOben, neigung (rad),
--    ueberstand, ueberstandGiebel, farbe, giebelFarbe, ortgang (bool), ortgangFarbe, reihen
local function satteldach(parent, cf: CFrame, o)
	local halb = o.spann / 2
	local p = o.neigung
	local d = 0.6
	local ue = o.ueberstand or 1
	local ueG = o.ueberstandGiebel or 1
	local yT = o.wandOben
	local hoeheG = halb * math.tan(p)
	local yF = yT + hoeheG
	local lang = o.tiefe + 2 * ueG
	local schraeg = (halb + ue) / math.cos(p)
	local dunkler = o.farbe:Lerp(Color3.new(0, 0, 0), 0.16)

	-- Giebeldreiecke: zwei Keile über die ganze Tiefe des Hauses
	for _, s in { 1, -1 } do
		keil({
			Name = "Giebel",
			Size = Vector3.new(o.tiefe, hoeheG, halb),
			CFrame = cf
				* CFrame.fromMatrix(Vector3.new(s * halb / 2, yT + hoeheG / 2, 0), Vector3.new(0, 0, s), Vector3.yAxis),
			Color = o.giebelFarbe,
		}, parent)
	end

	-- Dachflächen mit Ziegelreihen
	local reihen = o.reihen or 3
	for _, s in { 1, -1 } do
		local xm = s * (halb + ue) / 2
		local ym = yT + (halb - (halb + ue) / 2) * math.tan(p)
		local cfD = cf
			* CFrame.new(xm + s * math.sin(p) * d / 2, ym + math.cos(p) * d / 2, 0)
			* CFrame.Angles(0, 0, -s * p)
		teil({
			Name = "Dach",
			Size = Vector3.new(schraeg, d, lang),
			CFrame = cfD,
			Color = o.farbe,
		}, parent)
		for k = 1, reihen do
			local x = -schraeg / 2 + schraeg * (k - 0.5) / reihen
			teil({
				Name = "Ziegelreihe",
				Size = Vector3.new(schraeg / reihen * 0.34, 0.16, lang + 0.04),
				CFrame = cfD * CFrame.new(x, d / 2 + 0.05, 0),
				Color = dunkler,
				CanCollide = false,
				CastShadow = false,
			}, parent)
		end
		if o.ortgang then
			teil({
				Name = "Ortgang",
				Size = Vector3.new(schraeg + 0.1, d + 0.45, 0.28),
				-- Außenfläche 0,02 vor den Enden der Ziegelreihen (lang + 0,04), damit nichts flackert
				CFrame = cfD * CFrame.new(0, -0.1, -lang / 2 + 0.1),
				Color = o.ortgangFarbe or FARBE.Weiss,
				CanCollide = false,
			}, parent)
		end
	end
	-- Firstkappe: liegt auf den oberen Kanten der beiden Dachflächen (bei steilen Dächern tiefer und
	-- etwas dicker, sonst schwebt sie über der Kerbe zwischen den Platten)
	local eckeX, eckeY = d * math.sin(p), yF + d * math.cos(p)
	local firstY = math.min(yF + d / math.cos(p) - 0.12, eckeY + 0.15)
	local firstD = math.max(0.95, 2 * math.sqrt(eckeX * eckeX + (firstY - eckeY) ^ 2) + 0.06)
	zylinderAchseX(cf * CFrame.new(0, firstY, 0) * QUER_Z, lang + 0.3, firstD, {
		Name = "First",
		Color = dunkler,
	}, parent)

	return {
		firstY = yF,
		-- Höhe der Dach-Unterseite über dem Punkt x (quer zum First)
		hoeheBei = function(x: number): number
			return yT + (halb - math.min(math.abs(x), halb)) * math.tan(p)
		end,
	}
end

-- Schornstein. cf = Dach-Bezugssystem (wie bei satteldach), x/z dort.
local function schornstein(parent, cf: CFrame, x: number, z: number, dachY: number, firstY: number)
	local unten = dachY - 0.8
	local oben = firstY + 1.6
	teil({
		Name = "Schornstein",
		Size = Vector3.new(1.8, oben - unten, 1.8),
		CFrame = cf * CFrame.new(x, (unten + oben) / 2, z),
		Color = Color3.fromRGB(196, 116, 104),
		Material = Enum.Material.Brick,
	}, parent)
	teil({
		Name = "Schornsteinkappe",
		Size = Vector3.new(2.3, 0.4, 2.3),
		CFrame = cf * CFrame.new(x, oben + 0.2, z),
		Color = FARBE.Metall,
	}, parent)
end

-- Haustür mit Rahmen, Guckfenster, Knauf, Vordach, Türlampe und Hausnummer.
-- o: x, boden, front (z der Wandfläche), farbe, dachFarbe, nr, vordach, lampeX, lampeVor, nummerCF
local function tuerGruppe(parent, cf: CFrame, o)
	local x, boden, front = o.x, o.boden, o.front
	teil({
		Name = "Tuerrahmen",
		Size = Vector3.new(4.0, 6.1, 0.2),
		CFrame = cf * CFrame.new(x, boden + 3.05, front - 0.1),
		Color = FARBE.Weiss,
		CanCollide = false,
	}, parent)
	teil({
		Name = "Tuer",
		Size = Vector3.new(3.2, 5.7, 0.3),
		CFrame = cf * CFrame.new(x, boden + 2.85, front - 0.15),
		Color = o.farbe,
		Material = Enum.Material.WoodPlanks,
	}, parent)
	local guck = zylinderAchseX(cf * CFrame.new(x, boden + 4.3, front - 0.33) * QUER_Z, 0.12, 1.0, {
		Name = "Tuerfenster",
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
		CanCollide = false,
	}, parent)
	fensterLicht(guck)
	kugel((cf * CFrame.new(x + 1.15, boden + 2.6, front - 0.42)).Position, 0.36, {
		Name = "Knauf",
		Color = FARBE.Gold,
		Material = Enum.Material.Metal,
		CanCollide = false,
	}, parent)
	if o.vordach then
		teil({
			Name = "Vordach",
			Size = Vector3.new(5.0, 0.3, 1.9),
			CFrame = cf * CFrame.new(x, boden + 6.55, front - 0.9) * CFrame.Angles(math.rad(-14), 0, 0),
			Color = o.dachFarbe,
		}, parent)
	end
	-- Türlampe an einem kleinen Arm
	local lx = o.lampeX or (x + 2.55)
	local vor = o.lampeVor or 0
	teil({
		Name = "Lampenarm",
		Size = Vector3.new(0.2, 0.2, 0.75),
		CFrame = cf * CFrame.new(lx, boden + 5.0, front - vor - 0.37),
		Color = FARBE.Metall,
		CanCollide = false,
	}, parent)
	local lampe = kugel((cf * CFrame.new(lx, boden + 4.7, front - vor - 0.75)).Position, 0.8, {
		Name = "Tuerlampe",
		Color = FARBE.Lampe,
		CanCollide = false,
		CastShadow = false,
	}, parent)
	nachtlicht(lampe, 11, 1.1)
	-- Hausnummernschild
	local schild = teil({
		Name = "Hausnummer",
		Size = Vector3.new(1.3, 0.9, 0.15),
		CFrame = o.nummerCF or (cf * CFrame.new(x - 2.55, boden + 4.9, front - 0.08)),
		Color = Color3.fromRGB(70, 110, 170),
		CanCollide = false,
	}, parent)
	schrift(schild, tostring(o.nr), FARBE.Weiss)
end

-- Briefkasten an der Gartenpforte (Name, Attribut HausNr und Schild wie bisher)
local function briefkasten(parent, cf: CFrame, x: number, z: number, nr: number): Part
	teil({
		Name = "Pfosten",
		Size = Vector3.new(0.32, 3.0, 0.32),
		CFrame = cf * CFrame.new(x, 1.5, z),
		Color = FARBE.HolzDunkel,
		Material = Enum.Material.Wood,
	}, parent)
	local rot = Color3.fromRGB(240, 96, 104)
	local kasten = teil({
		Name = "Briefkasten",
		Size = Vector3.new(1.5, 1.3, 2.1),
		CFrame = cf * CFrame.new(x, 3.6, z),
		Color = rot,
	}, parent)
	kasten:SetAttribute("HausNr", nr)
	zylinderAchseX(cf * CFrame.new(x, 4.25, z) * QUER_Z, 2.1, 1.5, {
		Name = "Deckel",
		Color = rot,
		CanCollide = false,
	}, parent)
	teil({
		Name = "Faehnchen",
		Size = Vector3.new(0.08, 0.7, 0.45),
		CFrame = cf * CFrame.new(x + 0.8, 4.3, z + 0.4),
		Color = Color3.fromRGB(255, 210, 80),
		CanCollide = false,
	}, parent)
	schwebeSchild(kasten, "Nr. " .. nr, 2.4, 70)
	return kasten
end

-- Vorgarten: Zaun (Latten, Hecke oder Mauer) mit Pforte, Weg, Büsche und Blumen.
-- o: tuerX, zaunZ, breite, stil, wegVon, wegBis, beetZ (nil = keine Blumenstreifen), beetSeiten, seiteBis, nr
local function vorgarten(parent, cf: CFrame, o)
	local halb = o.breite / 2
	local pforte = 1.7
	-- Weg von der Tür bis zum Gehweg
	local wegLaenge = o.wegVon - o.wegBis
	teil({
		Name = "Gartenweg",
		Size = Vector3.new(2.8, 1, wegLaenge),
		CFrame = cf * CFrame.new(o.tuerX, -0.05, (o.wegVon + o.wegBis) / 2),
		Color = Color3.fromRGB(214, 200, 182),
		Material = Enum.Material.Cobblestone,
	}, parent)

	local abschnitte = {
		{ -halb, o.tuerX - pforte },
		{ o.tuerX + pforte, halb },
	}
	for _, a in abschnitte do
		local x0, x1 = a[1], a[2]
		local len = x1 - x0
		local mx = (x0 + x1) / 2
		if o.stil == "Latten" then
			for _, y in { 0.9, 1.7 } do
				teil({
					Name = "Zaunlatte",
					Size = Vector3.new(len, 0.22, 0.14),
					CFrame = cf * CFrame.new(mx, y, o.zaunZ),
					Color = FARBE.Weiss,
				}, parent)
			end
			local anzahl = math.max(2, math.floor(len / 1.9))
			for i = 0, anzahl - 1 do
				local px = x0 + 0.35 + (len - 0.7) * i / (anzahl - 1)
				teil({
					Name = "Zaunpfahl",
					Size = Vector3.new(0.34, 2.2, 0.14),
					CFrame = cf * CFrame.new(px, 1.1, o.zaunZ + 0.12),
					Color = FARBE.Weiss,
				}, parent)
			end
		elseif o.stil == "Hecke" then
			teil({
				Name = "Hecke",
				Size = Vector3.new(len, 2.3, 1.3),
				CFrame = cf * CFrame.new(mx, 1.0, o.zaunZ + 0.4),
				Color = FARBE.Hecke,
				Material = Enum.Material.Grass,
			}, parent)
		else
			teil({
				Name = "Mauer",
				Size = Vector3.new(len, 1.3, 0.9),
				CFrame = cf * CFrame.new(mx, 0.55, o.zaunZ + 0.3),
				Color = FARBE.Stein,
				Material = Enum.Material.Cobblestone,
			}, parent)
			teil({
				Name = "Mauerkrone",
				Size = Vector3.new(len + 0.1, 0.2, 1.05),
				CFrame = cf * CFrame.new(mx, 1.3, o.zaunZ + 0.3),
				Color = FARBE.SteinHell,
			}, parent)
		end
	end
	if o.stil == "Hecke" then
		-- Hecken an den Seiten bis zum Haus (minimal niedriger und schmaler als die vordere Hecke,
		-- damit die Flächen an den Ecken nicht flackern)
		local seitenLaenge = o.seiteBis - o.zaunZ
		for _, s in { -1, 1 } do
			teil({
				Name = "Hecke",
				Size = Vector3.new(1.3, 2.26, seitenLaenge),
				CFrame = cf * CFrame.new(s * (halb - 0.67), 1.0, o.zaunZ + seitenLaenge / 2),
				Color = FARBE.Hecke,
				Material = Enum.Material.Grass,
			}, parent)
		end
	end
	-- Pfortenpfosten mit Kugeln
	local mauer = o.stil == "Mauer"
	for _, s in { -1, 1 } do
		local px = o.tuerX + s * pforte
		local breite = if mauer then 1.2 else 0.5
		local hoehe = if mauer then 1.9 else 2.8
		teil({
			Name = "Pfortenpfosten",
			Size = Vector3.new(breite, hoehe, breite),
			CFrame = cf * CFrame.new(px, hoehe / 2 - 0.1, o.zaunZ + 0.12),
			Color = if mauer then FARBE.Stein else FARBE.Weiss,
			Material = if mauer then Enum.Material.Cobblestone else Enum.Material.SmoothPlastic,
		}, parent)
		kugel((cf * CFrame.new(px, hoehe - 0.05, o.zaunZ + 0.12)).Position, if mauer then 0.9 else 0.6, {
			Name = "Pfortenkugel",
			Color = if mauer then FARBE.SteinHell else FARBE.Weiss,
			CanCollide = false,
		}, parent)
	end
	-- Büsche in den vorderen Ecken
	for i, s in { -1, 1 } do
		kugel((cf * CFrame.new(s * (halb - 2.4), 1.0, o.zaunZ + 2.6)).Position, 2.6, {
			Name = "Busch",
			Color = if i == 1 then FARBE.Laub else FARBE.LaubDunkel,
		}, parent)
	end
	-- Blumenstreifen vor der Hauswand
	if o.beetZ then
		for _, s in o.beetSeiten or { -1, 1 } do
			local bx = o.tuerX + s * 5.2
			teil({
				Name = "Beet",
				Size = Vector3.new(4.2, 0.9, 1.1),
				CFrame = cf * CFrame.new(bx, 0.0, o.beetZ),
				Color = Color3.fromRGB(122, 184, 100),
				Material = Enum.Material.Grass,
			}, parent)
			for i = -1, 1 do
				kugel((cf * CFrame.new(bx + i * 1.3, 0.75, o.beetZ)).Position, 0.55, {
					Name = "Bluete",
					Color = BLUETEN[(o.nr + i + 2) % #BLUETEN + 1],
					CanCollide = false,
					CastShadow = false,
				}, parent)
			end
		end
	end
end

----------------------------------------------------------------------
-- Häuser in drei Varianten
----------------------------------------------------------------------
-- cf: Mitte der Grundfläche auf dem Boden, Vorderseite zeigt in lokales -Z (zur Inselmitte).

local function sockelUndWand(haus, cf: CFrame, B: number, T: number, H: number, boden: number, farbe: Color3)
	teil({
		Name = "Sockel",
		Size = Vector3.new(B + 0.8, 2.0, T + 0.8),
		CFrame = cf * CFrame.new(0, boden - 1.0, 0),
		Color = FARBE.Stein,
		Material = Enum.Material.Cobblestone,
	}, haus)
	teil({
		Name = "Wand",
		Size = Vector3.new(B, H, T),
		CFrame = cf * CFrame.new(0, boden + H / 2, 0),
		Color = farbe,
	}, haus)
end

local function eckleiste(haus, cf: CFrame, x: number, z: number, hoehe: number, boden: number, farbe: Color3?)
	teil({
		Name = "Eckleiste",
		Size = Vector3.new(0.55, hoehe, 0.55),
		CFrame = cf * CFrame.new(x, boden + hoehe / 2, z),
		Color = farbe or FARBE.Weiss,
		CanCollide = false,
	}, haus)
end

-- zwei Stufen vor der Tür (Boden auf Höhe 1,4)
local function stufen(haus, cf: CFrame, x: number, front: number)
	teil({
		Name = "Stufe",
		Size = Vector3.new(4.6, 2.0, 1.2),
		CFrame = cf * CFrame.new(x, 0.4, front - 0.6),
		Color = FARBE.SteinHell,
		Material = Enum.Material.Concrete,
	}, haus)
	teil({
		Name = "Stufe",
		Size = Vector3.new(4.6, 1.3, 1.2),
		CFrame = cf * CFrame.new(x, 0.05, front - 1.8),
		Color = FARBE.SteinHell,
		Material = Enum.Material.Concrete,
	}, haus)
end

-- Seitenwand-Rahmen: lokales -Z zeigt nach außen (s = 1 rechts, -1 links)
local function seitenRahmen(cf: CFrame, s: number, B: number): CFrame
	return cf * CFrame.new(s * B / 2, 0, 0) * CFrame.Angles(0, -s * math.pi / 2, 0)
end

-- Variante 1: Giebelhaus, Giebel zur Straße
local function hausGiebel(haus, cf: CFrame, o)
	local B, T, H = 18, 16, 11
	local boden = 1.4
	local front = -T / 2
	local wandOben = boden + H
	sockelUndWand(haus, cf, B, T, H, boden, o.farbe)
	for _, x in { -B / 2, B / 2 } do
		for _, z in { -T / 2, T / 2 } do
			eckleiste(haus, cf, x, z, H, boden)
		end
	end
	local dach = satteldach(haus, cf, {
		spann = B,
		tiefe = T,
		wandOben = wandOben,
		neigung = math.rad(40),
		ueberstand = 1.0,
		ueberstandGiebel = 1.0,
		farbe = o.dachFarbe,
		giebelFarbe = o.farbe,
		ortgang = true,
		reihen = 3,
	})
	rundFenster(haus, cf * CFrame.new(0, wandOben + 2.9, front), 2.2)
	schornstein(haus, cf, 4.6, 3.0, dach.hoeheBei(4.6), dach.firstY)
	tuerGruppe(haus, cf, {
		x = 0,
		boden = boden,
		front = front,
		farbe = o.tuerFarbe,
		dachFarbe = o.dachFarbe,
		nr = o.nr,
		vordach = true,
	})
	stufen(haus, cf, 0, front)
	for _, s in { -1, 1 } do
		fenster(
			haus,
			cf * CFrame.new(s * 5.5, boden + 3.6, front),
			2.8,
			3.2,
			{ kreuz = true, blumen = true, nr = o.nr }
		)
		fenster(haus, cf * CFrame.new(s * 4.5, boden + 8.4, front), 2.6, 2.8, { kreuz = true, laeden = o.ladenFarbe })
		local seite = seitenRahmen(cf, s, B)
		fenster(haus, seite * CFrame.new(0, boden + 3.6, 0), 2.6, 3.0, { kreuz = true })
		fenster(haus, seite * CFrame.new(0, boden + 8.4, 0), 2.4, 2.6, { laeden = o.ladenFarbe })
	end
	fenster(haus, cf * CFrame.new(0, boden + 8.4, T / 2) * CFrame.Angles(0, math.pi, 0), 2.6, 2.8, {})
	return { wegVon = front - 2.4, stil = "Latten", beetZ = front - 0.95 }
end

-- Variante 2: Haus mit rundem Türmchen an der vorderen linken Ecke
local function hausTurm(haus, cf: CFrame, o)
	local B, T, H = 16, 14, 10.6
	local boden = 1.4
	local front = -T / 2
	local wandOben = boden + H
	local tuerX = 1.6
	sockelUndWand(haus, cf, B, T, H, boden, o.farbe)
	eckleiste(haus, cf, B / 2, -T / 2, H, boden)
	eckleiste(haus, cf, B / 2, T / 2, H, boden)
	eckleiste(haus, cf, -B / 2, T / 2, H, boden)

	-- First parallel zur Straße; im Dach-System ist x > 0 vorne, x < 0 hinten
	local cfDach = cf * CFrame.Angles(0, math.rad(90), 0)
	local dach = satteldach(haus, cfDach, {
		spann = T,
		tiefe = B,
		wandOben = wandOben,
		neigung = math.rad(35),
		ueberstand = 1.1,
		ueberstandGiebel = 0.9,
		farbe = o.dachFarbe,
		giebelFarbe = o.farbe,
		reihen = 3,
	})
	schornstein(haus, cfDach, -3.2, 4.2, dach.hoeheBei(-3.2), dach.firstY)

	-- Türmchen
	local tx, tz = -B / 2 + 1, front + 1
	local turmD = 6.4
	local turmOben = wandOben + 5.2
	local turmFarbe = o.farbe:Lerp(FARBE.Weiss, 0.35)
	local dunkler = o.dachFarbe:Lerp(Color3.new(0, 0, 0), 0.16)
	local function turmPos(y: number): Vector3
		return (cf * CFrame.new(tx, y, tz)).Position
	end
	zylinder(turmPos(boden - 1.0), 2.0, turmD + 0.5, {
		Name = "Turmsockel",
		Color = FARBE.Stein,
		Material = Enum.Material.Cobblestone,
	}, haus)
	zylinder(turmPos((boden + turmOben) / 2), turmOben - boden, turmD, { Name = "Turm", Color = turmFarbe }, haus)
	zylinder(
		turmPos(wandOben),
		0.45,
		turmD + 0.35,
		{ Name = "Turmband", Color = FARBE.Weiss, CanCollide = false },
		haus
	)
	zylinder(turmPos(turmOben + 0.25), 0.5, turmD + 1.2, { Name = "Turmdach", Color = o.dachFarbe }, haus)
	local y = turmOben + 0.5
	for i, d in { 6.4, 5.2, 4.0, 2.8, 1.6 } do
		zylinder(turmPos(y + 0.55), 1.1, d, {
			Name = "Turmdach",
			Color = if i % 2 == 0 then dunkler else o.dachFarbe,
		}, haus)
		y += 1.1
	end
	kugel(turmPos(y + 0.3), 0.8, { Name = "Turmspitze", Color = FARBE.Gold, Material = Enum.Material.Metal }, haus)
	local blick = Vector3.new(-0.6, 0, -0.8)
	for _, fy in { boden + 4.2, boden + 8.8 } do
		local lokal = Vector3.new(tx, fy, tz) + blick * (turmD / 2 - 0.15)
		rundFenster(haus, cf * CFrame.lookAt(lokal, lokal + blick), 1.8)
	end

	tuerGruppe(haus, cf, {
		x = tuerX,
		boden = boden,
		front = front,
		farbe = o.tuerFarbe,
		dachFarbe = o.dachFarbe,
		nr = o.nr,
		vordach = false,
	})
	stufen(haus, cf, tuerX, front)
	fenster(haus, cf * CFrame.new(6.0, boden + 3.6, front), 2.2, 3.0, { kreuz = true, blumen = true, nr = o.nr })
	fenster(haus, cf * CFrame.new(6.0, boden + 8.3, front), 2.2, 2.6, { kreuz = true })
	fenster(haus, cf * CFrame.new(tuerX, boden + 8.3, front), 2.4, 2.6, { kreuz = true, blumen = true, nr = o.nr + 2 })
	local rechts = seitenRahmen(cf, 1, B)
	fenster(haus, rechts * CFrame.new(0, boden + 3.6, 0), 2.6, 3.0, { kreuz = true, laeden = o.ladenFarbe })
	fenster(haus, rechts * CFrame.new(0, boden + 8.3, 0), 2.4, 2.6, { laeden = o.ladenFarbe })
	-- linke Seite: im lokalen Rahmen zeigt +X nach hinten, das Fenster sitzt hinter dem Türmchen
	local links = seitenRahmen(cf, -1, B)
	fenster(haus, links * CFrame.new(3.2, boden + 3.6, 0), 2.4, 3.0, { kreuz = true })
	fenster(haus, links * CFrame.new(3.2, boden + 8.3, 0), 2.2, 2.6, {})
	fenster(haus, cf * CFrame.new(-2, boden + 8.3, T / 2) * CFrame.Angles(0, math.pi, 0), 2.4, 2.6, {})
	-- links steht das Türmchen, dort ist kein Platz für ein Beet
	return { wegVon = front - 2.4, stil = "Hecke", beetZ = front - 0.95, seiteBis = front - 2.6, beetSeiten = { 1 } }
end

-- Variante 3: schmales Fachwerkhaus auf Stelzen mit Veranda
local function hausFachwerk(haus, cf: CFrame, o)
	local B, T, H = 12, 12, 13
	local boden = 3.0
	local front = -T / 2
	local wandOben = boden + H
	local balken = Color3.fromRGB(112, 82, 62)
	local holz = { Color = FARBE.Holz, Material = Enum.Material.WoodPlanks }

	-- Plattform mit Veranda vorne, auf Stelzen
	teil({
		Name = "Plattform",
		Size = Vector3.new(B + 1, 0.5, T + 4),
		CFrame = cf * CFrame.new(0, boden - 0.25, -1.5),
		Color = holz.Color,
		Material = holz.Material,
	}, haus)
	for _, x in { -6.0, 6.0 } do
		for _, z in { -9.0, -1.5, 6.0 } do
			zylinder((cf * CFrame.new(x, 1.0, z)).Position, 3.2, 1.0, {
				Name = "Stelze",
				Color = FARBE.HolzDunkel,
				Material = Enum.Material.Wood,
			}, haus)
		end
	end
	-- Geländer der Veranda mit Lücke für die Treppe
	for _, x in { -6.2, -1.75, 1.75, 6.2 } do
		teil({
			Name = "Gelaenderpfosten",
			Size = Vector3.new(0.3, 1.6, 0.3),
			CFrame = cf * CFrame.new(x, boden + 0.8, -9.3),
			Color = FARBE.Weiss,
		}, haus)
	end
	for _, s in { -1, 1 } do
		teil({
			Name = "Gelaender",
			Size = Vector3.new(4.75, 0.25, 0.3),
			CFrame = cf * CFrame.new(s * 3.975, boden + 1.5, -9.3),
			Color = FARBE.Weiss,
		}, haus)
		teil({
			Name = "Gelaender",
			Size = Vector3.new(0.3, 0.25, 3.3),
			CFrame = cf * CFrame.new(s * 6.2, boden + 1.5, -7.65),
			Color = FARBE.Weiss,
		}, haus)
	end
	-- Treppe zur Veranda
	for k = 1, 3 do
		local oben = boden - 0.75 * k
		teil({
			Name = "Treppenstufe",
			Size = Vector3.new(3.0, oben + 0.6, 0.9),
			CFrame = cf * CFrame.new(0, (oben - 0.6) / 2, -9.5 - 0.45 - 0.9 * (k - 1)),
			Color = holz.Color,
			Material = holz.Material,
		}, haus)
	end

	teil({
		Name = "Wand",
		Size = Vector3.new(B, H, T),
		CFrame = cf * CFrame.new(0, boden + H / 2, 0),
		Color = o.farbe,
	}, haus)

	-- Fachwerk
	local function balkenTeil(groesse: Vector3, lage: CFrame)
		teil({
			Name = "Fachwerk",
			Size = groesse,
			CFrame = cf * lage,
			Color = balken,
			Material = Enum.Material.Wood,
			CanCollide = false,
		}, haus)
	end
	for _, x in { -5.9, 5.9 } do
		for _, z in { -5.9, 5.9 } do
			balkenTeil(Vector3.new(0.45, H, 0.45), CFrame.new(x, boden + H / 2, z))
		end
	end
	for _, x in { -2.6, 2.6 } do
		balkenTeil(Vector3.new(0.35, H, 0.2), CFrame.new(x, boden + H / 2, front - 0.1))
	end
	-- etwas dicker als der Türrahmen (0,2), sonst flackert die gemeinsame Vorderfläche an der Schwelle
	for _, y in { boden + 0.25, boden + 6.4, wandOben - 0.2 } do
		balkenTeil(Vector3.new(B + 0.3, 0.45, 0.24), CFrame.new(0, y, front - 0.1))
	end
	local diagWinkel = math.atan2(5.675 - 2.775, 15.575 - 9.625)
	local diagLaenge = math.sqrt((5.675 - 2.775) ^ 2 + (15.575 - 9.625) ^ 2)
	for _, s in { -1, 1 } do
		balkenTeil(
			Vector3.new(0.3, diagLaenge, 0.2),
			CFrame.new(s * 4.225, boden + 9.6, front - 0.1) * CFrame.Angles(0, 0, -s * diagWinkel)
		)
		for _, y in { boden + 6.4, wandOben - 0.2 } do
			balkenTeil(Vector3.new(0.2, 0.45, T + 0.3), CFrame.new(s * (B / 2 + 0.1), y, 0))
		end
		balkenTeil(Vector3.new(0.2, H, 0.35), CFrame.new(s * (B / 2 + 0.1), boden + H / 2, 0))
	end

	local neigung = math.rad(52)
	local dach = satteldach(haus, cf, {
		spann = B,
		tiefe = T,
		wandOben = wandOben,
		neigung = neigung,
		ueberstand = 0.8,
		ueberstandGiebel = 1.0,
		farbe = o.dachFarbe,
		giebelFarbe = o.farbe,
		ortgang = true,
		ortgangFarbe = balken,
		reihen = 4,
	})
	-- Kehlbalken im Giebel
	local hoeheG = B / 2 * math.tan(neigung)
	local kehlBreite = 2 * (hoeheG - 1.2) / math.tan(neigung)
	balkenTeil(Vector3.new(kehlBreite, 0.4, 0.2), CFrame.new(0, wandOben + 1.2, front - 0.1))
	schornstein(haus, cf, 3.0, 3.5, dach.hoeheBei(3.0), dach.firstY)

	tuerGruppe(haus, cf, {
		x = 0,
		boden = boden,
		front = front,
		farbe = o.tuerFarbe,
		dachFarbe = o.dachFarbe,
		nr = o.nr,
		vordach = false,
		lampeX = 2.6,
		lampeVor = 0.2,
		nummerCF = cf * CFrame.new(-3.975, boden + 2.1, -9.47),
	})
	for _, s in { -1, 1 } do
		fenster(haus, cf * CFrame.new(s * 4.225, boden + 3.4, front - 0.05), 2.0, 2.6, {
			kreuz = true,
			blumen = true,
			nr = o.nr + s,
		})
		local seite = seitenRahmen(cf, s, B)
		-- im Seitenrahmen zeigt lokales +X für s = 1 nach hinten, für s = -1 nach vorne
		fenster(haus, seite * CFrame.new(s * -3.0, boden + 9.6, 0), 2.0, 2.4, { kreuz = true })
		fenster(haus, seite * CFrame.new(s * 3.0, boden + 3.4, 0), 2.0, 2.4, {})
	end
	fenster(haus, cf * CFrame.new(0, boden + 9.6, front - 0.05), 2.4, 2.8, { kreuz = true, blumen = true, nr = o.nr })
	fenster(haus, cf * CFrame.new(0, wandOben + 3.0, front), 1.6, 1.6, {})
	-- Blumentöpfe auf der Veranda
	for _, s in { -1, 1 } do
		local p = cf * CFrame.new(s * 4.6, boden, -8.2)
		zylinder((p * CFrame.new(0, 0.45, 0)).Position, 0.9, 1.0, {
			Name = "Topf",
			Color = Color3.fromRGB(214, 124, 92),
		}, haus)
		kugel(
			(p * CFrame.new(0, 1.3, 0)).Position,
			1.1,
			{ Name = "Pflanze", Color = FARBE.Laub, CanCollide = false },
			haus
		)
	end
	return { wegVon = -12.2, stil = "Mauer", beetZ = nil }
end

local HAUS_VARIANTEN = { hausGiebel, hausTurm, hausFachwerk }
local TUER_X = { 0, 1.6, 0 }
local ZAUN_Z = -16

local function baueHaus(cf: CFrame, nr: number, parent, aussen: boolean, radius: number): Part
	local haus = modell("Haus" .. nr, parent)
	local variante = (nr - 1) % #HAUS_VARIANTEN + 1
	local tuerX = TUER_X[variante]

	-- Briefkasten zuerst: der Job funktioniert auch, falls bei der Deko etwas schiefgeht
	local kasten = briefkasten(haus, cf, tuerX + 3.1, ZAUN_Z - 0.9, nr)

	local o = {
		nr = nr,
		farbe = Config.HausFarben[(nr - 1) % #Config.HausFarben + 1],
		dachFarbe = Config.DachFarben[(nr - 1) % #Config.DachFarben + 1],
		tuerFarbe = TUER_FARBEN[(nr - 1) % #TUER_FARBEN + 1],
		ladenFarbe = LADEN_FARBEN[(nr + 1) % #LADEN_FARBEN + 1],
	}
	-- Weg bis auf den Gehweg am Ring (außen) oder ein kurzes Stück vor die Pforte (innen)
	local wegBis = if aussen then -(radius - GEHWEG_AUSSEN[2]) - 0.4 else ZAUN_Z - 4
	sicher("Haus " .. nr, function()
		local info = HAUS_VARIANTEN[variante](haus, cf, o)
		vorgarten(haus, cf, {
			tuerX = tuerX,
			zaunZ = ZAUN_Z,
			breite = 22,
			stil = info.stil,
			wegVon = info.wegVon,
			wegBis = wegBis,
			beetZ = info.beetZ,
			seiteBis = info.seiteBis,
			beetSeiten = info.beetSeiten,
			nr = nr,
		})
	end)

	hindernis(cf.Position)
	hindernis((cf * CFrame.new(0, 0, -12)).Position)
	if aussen then
		hindernis((cf * CFrame.new(0, 0, (ZAUN_Z + wegBis) / 2)).Position)
	end
	return kasten
end

local function baueHaeuser(welt: Folder): { Part }
	local ordner = Instance.new("Folder")
	ordner.Name = "Haeuser"
	ordner.Parent = welt
	local briefkaesten = {}
	local nr = 0

	local function setze(winkelGrad: number, radius: number, aussen: boolean)
		nr += 1
		local w = math.rad(winkelGrad)
		local pos = Vector3.new(math.cos(w) * radius, BODEN, math.sin(w) * radius)
		local cf = CFrame.lookAt(pos, Vector3.new(0, BODEN, 0))
		table.insert(briefkaesten, baueHaus(cf, nr, ordner, aussen, radius))
	end

	-- Außen am Ring (die Hafenseite um 90 Grad bleibt frei)
	for _, w in { 0, 30, 180, 210, 240, 270, 300, 330 } do
		setze(w, 190, true)
	end
	-- Innen zwischen den Straßen
	for _, w in { 45, 135, 315 } do
		setze(w, 105, false)
	end

	return briefkaesten
end

----------------------------------------------------------------------
-- Post mit Postschalter
----------------------------------------------------------------------

local POST_GELB = Color3.fromRGB(255, 216, 146)
local POST_BLAU = Color3.fromRGB(86, 126, 186)
local POST_WINKEL = 225
local POST_RADIUS = 85

-- Paket mit Klebeband. cf = Boden-Mitte.
local function paket(cf: CFrame, groesse: Vector3, parent)
	teil({
		Name = "Paket",
		Size = groesse,
		CFrame = cf * CFrame.new(0, groesse.Y / 2, 0),
		Color = Config.Farben.Paket,
		Material = Enum.Material.Fabric,
	}, parent)
	teil({
		Name = "Klebeband",
		Size = Vector3.new(0.35, groesse.Y + 0.04, groesse.Z + 0.04),
		CFrame = cf * CFrame.new(0, groesse.Y / 2, 0),
		Color = Color3.fromRGB(236, 214, 170),
		CanCollide = false,
		CastShadow = false,
	}, parent)
end

local function bauePost(welt: Folder): Part
	local post = modell("Post", welt)
	local w = math.rad(POST_WINKEL)
	local pos = Vector3.new(math.cos(w) * POST_RADIUS, BODEN, math.sin(w) * POST_RADIUS)
	local cf = CFrame.lookAt(pos, Vector3.new(0, BODEN, 0))
	local B, T, H = 28, 20, 12
	local boden = 0.8
	local front = -T / 2
	local wandOben = boden + H

	-- Schalter zuerst: der Job funktioniert auch, falls bei der Deko etwas schiefgeht
	local schalter = teil({
		Name = "Schalter",
		Size = Vector3.new(10, 3.6, 2.6),
		CFrame = cf * CFrame.new(0, 0.5 + 1.8, -14.5),
		Color = FARBE.Holz,
		Material = Enum.Material.WoodPlanks,
	}, post)
	schwebeSchild(schalter, "Job: Bauch-Kurier", 6.5, 150)

	sicher("Post", function()
		-- Vorplatz und Weg zum Marktplatz
		teil({
			Name = "Vorplatz",
			Size = Vector3.new(34, 1, 12.4),
			CFrame = cf * CFrame.new(0, 0, -16),
			Color = Color3.fromRGB(222, 206, 188),
			Material = Enum.Material.Cobblestone,
		}, post)
		pflasterRechteck(cf * CFrame.new(0, 0, -16), 34, 12.4)
		local wegVon, wegBis = -22, -(POST_RADIUS - PLATZ_RADIUS) - 0.5
		teil({
			Name = "Postweg",
			Size = Vector3.new(5, 1, wegVon - wegBis),
			CFrame = cf * CFrame.new(0, -0.04, (wegVon + wegBis) / 2),
			Color = Color3.fromRGB(214, 200, 182),
			Material = Enum.Material.Cobblestone,
		}, post)
		pflasterRechteck(cf * CFrame.new(0, 0, (wegVon + wegBis) / 2), 5, wegVon - wegBis)

		-- Gebäude
		teil({
			Name = "Sockel",
			Size = Vector3.new(B + 0.8, 1.6, T + 0.8),
			CFrame = cf * CFrame.new(0, 0, 0),
			Color = FARBE.Stein,
			Material = Enum.Material.Cobblestone,
		}, post)
		teil({
			Name = "Wand",
			Size = Vector3.new(B, H, T),
			CFrame = cf * CFrame.new(0, boden + H / 2, 0),
			Color = POST_GELB,
		}, post)
		teil({
			Name = "Gesims",
			Size = Vector3.new(B + 0.4, 0.45, T + 0.4),
			CFrame = cf * CFrame.new(0, boden + 6.2, 0),
			Color = FARBE.Weiss,
			CanCollide = false,
		}, post)
		for _, x in { -B / 2, B / 2 } do
			for _, z in { -T / 2, T / 2 } do
				eckleiste(post, cf, x, z, H, boden)
			end
		end
		satteldach(post, cf * CFrame.Angles(0, math.rad(90), 0), {
			spann = T,
			tiefe = B,
			wandOben = wandOben,
			neigung = math.rad(30),
			ueberstand = 1.2,
			ueberstandGiebel = 1.0,
			farbe = POST_BLAU,
			giebelFarbe = POST_GELB,
			ortgang = true,
			reihen = 4,
		})

		-- Tür links, Schaufenster hinter dem Schalter, Fenster rechts
		local tuerX = -9.5
		teil({
			Name = "Tuerrahmen",
			Size = Vector3.new(4.4, 6.6, 0.2),
			CFrame = cf * CFrame.new(tuerX, boden + 3.3, front - 0.1),
			Color = FARBE.Weiss,
			CanCollide = false,
		}, post)
		teil({
			Name = "Tuer",
			Size = Vector3.new(3.6, 6.1, 0.3),
			CFrame = cf * CFrame.new(tuerX, boden + 3.05, front - 0.15),
			Color = POST_BLAU,
			Material = Enum.Material.WoodPlanks,
		}, post)
		local tuerGlas = teil({
			Name = "Tuerfenster",
			Size = Vector3.new(2.2, 1.8, 0.1),
			CFrame = cf * CFrame.new(tuerX, boden + 4.4, front - 0.33),
			Color = FARBE.Glas,
			Material = Enum.Material.Glass,
			CanCollide = false,
		}, post)
		fensterLicht(tuerGlas)
		teil({
			Name = "Stufe",
			Size = Vector3.new(5, 1.3, 1.4),
			CFrame = cf * CFrame.new(tuerX, 0.15, front - 0.7),
			Color = FARBE.SteinHell,
			Material = Enum.Material.Concrete,
		}, post)
		fenster(post, cf * CFrame.new(0, boden + 3.9, front), 8, 3.4, { kreuz = true })
		fenster(post, cf * CFrame.new(9.5, boden + 3.6, front), 3.2, 3.4, { kreuz = true, blumen = true, nr = 3 })
		for _, x in { -10.5, 10.5 } do
			fenster(post, cf * CFrame.new(x, boden + 9.0, front), 2.6, 2.8, { kreuz = true, laeden = POST_BLAU })
		end
		for _, s in { -1, 1 } do
			local seite = seitenRahmen(cf, s, B)
			for _, x in { -4.5, 4.5 } do
				fenster(post, seite * CFrame.new(x, boden + 3.6, 0), 2.6, 3.0, { kreuz = true })
				fenster(post, seite * CFrame.new(x, boden + 9.0, 0), 2.4, 2.6, { laeden = POST_BLAU })
			end
		end
		for _, x in { -6, 6 } do
			fenster(post, cf * CFrame.new(x, boden + 6.0, T / 2) * CFrame.Angles(0, math.pi, 0), 2.6, 3.0, {})
		end

		-- Schild "POST" mit Posthorn-Punkt und Uhr darüber
		local schild = teil({
			Name = "Schild",
			Size = Vector3.new(11, 2.0, 0.4),
			CFrame = cf * CFrame.new(0, boden + 7.9, front - 0.25),
			Color = POST_BLAU,
		}, post)
		schrift(schild, "POST", FARBE.Weiss)
		zylinderAchseX(cf * CFrame.new(0, boden + 10.5, front - 0.15) * QUER_Z, 0.3, 2.8, {
			Name = "Uhrrand",
			Color = FARBE.Weiss,
			CanCollide = false,
		}, post)
		zylinderAchseX(cf * CFrame.new(0, boden + 10.5, front - 0.32) * QUER_Z, 0.1, 2.3, {
			Name = "Uhr",
			Color = FARBE.Creme,
			CanCollide = false,
		}, post)
		for _, zeiger in { { 0.12, 0.9, 0 }, { 0.12, 0.65, 70 } } do
			teil({
				Name = "Zeiger",
				Size = Vector3.new(zeiger[1], zeiger[2], 0.06),
				CFrame = cf
					* CFrame.new(0, boden + 10.5, front - 0.4)
					* CFrame.Angles(0, 0, math.rad(-zeiger[3]))
					* CFrame.new(0, zeiger[2] / 2, 0),
				Color = FARBE.Metall,
				CanCollide = false,
				CastShadow = false,
			}, post)
		end

		-- Schalter: Platte, Pakete, Markise mit Pfosten und Hängelampe
		teil({
			Name = "Schalterplatte",
			Size = Vector3.new(10.4, 0.3, 3.0),
			CFrame = cf * CFrame.new(0, 0.5 + 3.75, -14.5),
			Color = FARBE.Weiss,
		}, post)
		paket(cf * CFrame.new(-3.2, 4.4, -14.5) * CFrame.Angles(0, 0.3, 0), Vector3.new(1.6, 1.2, 1.6), post)
		paket(cf * CFrame.new(-3.0, 5.6, -14.5) * CFrame.Angles(0, -0.2, 0), Vector3.new(1.2, 0.9, 1.2), post)
		paket(cf * CFrame.new(3.4, 4.4, -14.3) * CFrame.Angles(0, 0.1, 0), Vector3.new(2.0, 1.0, 1.4), post)
		local markiseHinten, markiseVorne = front - 0.2, -16.6
		local neigung = math.rad(16)
		local laenge = (markiseHinten - markiseVorne) / math.cos(neigung)
		local yHinten = boden + 6.5
		local yMitte = yHinten - (markiseHinten - markiseVorne) / 2 * math.tan(neigung)
		for i = 0, 7 do
			teil({
				Name = "Markise",
				Size = Vector3.new(1.6, 0.25, laenge),
				CFrame = cf
					* CFrame.new(-5.6 + i * 1.6, yMitte, (markiseHinten + markiseVorne) / 2)
					* CFrame.Angles(-neigung, 0, 0),
				Color = if i % 2 == 0 then FARBE.Weiss else POST_BLAU,
				Material = Enum.Material.Fabric,
				CanCollide = false,
			}, post)
		end
		local yVorne = yHinten - (markiseHinten - markiseVorne) * math.tan(neigung)
		for _, x in { -6.2, 6.2 } do
			zylinder((cf * CFrame.new(x, (0.5 + yVorne) / 2, markiseVorne + 0.2)).Position, yVorne - 0.5, 0.35, {
				Name = "Markisenpfosten",
				Color = FARBE.Weiss,
			}, post)
		end
		-- Hängelampe vor dem Schalter, Kabel bis unter die Markise
		local lampeZ = -16.4
		local lampeY = yVorne - 0.7
		local haenge = kugel((cf * CFrame.new(0, lampeY, lampeZ)).Position, 0.9, {
			Name = "Haengelampe",
			Color = FARBE.Lampe,
			CanCollide = false,
			CastShadow = false,
		}, post)
		nachtlicht(haenge, 18, 1.3)
		local kabelOben = yHinten - (markiseHinten - lampeZ) * math.tan(neigung)
		teil({
			Name = "Lampenkabel",
			Size = Vector3.new(0.08, kabelOben - lampeY, 0.08),
			CFrame = cf * CFrame.new(0, (kabelOben + lampeY) / 2, lampeZ),
			Color = FARBE.Metall,
			CanCollide = false,
			CastShadow = false,
		}, post)
		for _, x in { tuerX - 2.8, tuerX + 2.8 } do
			local lampe = kugel((cf * CFrame.new(x, boden + 5.2, front - 0.35)).Position, 0.8, { -- an der Wand
				Name = "Wandlampe",
				Color = FARBE.Lampe,
				CanCollide = false,
				CastShadow = false,
			}, post)
			nachtlicht(lampe)
		end

		-- Gelber Postkasten, Paketstapel, Fahnenmast
		local kastenGelb = Color3.fromRGB(255, 206, 72)
		teil({
			Name = "Postkasten",
			Size = Vector3.new(1.8, 2.2, 1.4),
			CFrame = cf * CFrame.new(13.2, 0.5 + 1.9, -11.2),
			Color = kastenGelb,
		}, post)
		zylinderAchseX(cf * CFrame.new(13.2, 0.5 + 3.0, -11.2), 1.8, 1.4, {
			Name = "Postkastendeckel",
			Color = kastenGelb,
			CanCollide = false,
		}, post)
		teil({
			Name = "Postkastenfuss",
			Size = Vector3.new(0.5, 0.9, 0.5),
			CFrame = cf * CFrame.new(13.2, 0.5 + 0.4, -11.2),
			Color = FARBE.Metall,
		}, post)
		paket(cf * CFrame.new(-13.4, 0.5, -11.6), Vector3.new(2.2, 1.6, 2.2), post)
		paket(cf * CFrame.new(-13.2, 2.1, -11.6) * CFrame.Angles(0, 0.4, 0), Vector3.new(1.6, 1.2, 1.6), post)
		paket(cf * CFrame.new(-11.0, 0.5, -11.4) * CFrame.Angles(0, -0.3, 0), Vector3.new(1.4, 1.0, 1.4), post)
		local mast = Vector3.new(15.8, 0, -14)
		zylinder((cf * CFrame.new(mast.X, 0.5 + 7, mast.Z)).Position, 14, 0.4, {
			Name = "Fahnenmast",
			Color = FARBE.Weiss,
		}, post)
		kugel((cf * CFrame.new(mast.X, 14.7, mast.Z)).Position, 0.6, { Name = "Mastkugel", Color = FARBE.Gold }, post)
		teil({
			Name = "Fahne",
			Size = Vector3.new(0.1, 2.4, 3.6),
			CFrame = cf * CFrame.new(mast.X, 13.0, mast.Z + 1.9),
			Color = POST_BLAU,
			Material = Enum.Material.Fabric,
			CanCollide = false,
		}, post)
		teil({
			Name = "Fahnenstreifen",
			Size = Vector3.new(0.14, 0.5, 3.6),
			CFrame = cf * CFrame.new(mast.X, 13.0, mast.Z + 1.9),
			Color = kastenGelb,
			CanCollide = false,
		}, post)
	end)

	hindernis(pos)
	hindernis((cf * CFrame.new(0, 0, -16)).Position)
	hindernis((cf * CFrame.new(0, 0, -36)).Position)
	return schalter
end

----------------------------------------------------------------------
-- Fischmarkt
----------------------------------------------------------------------

local FISCH_FARBEN = {
	Color3.fromRGB(255, 156, 96),
	Color3.fromRGB(150, 200, 255),
	Color3.fromRGB(255, 214, 96),
	Color3.fromRGB(246, 150, 190),
	Color3.fromRGB(160, 214, 190),
}

-- Fisch aus einem Ellipsoid und einer Schwanzflosse. cf = Mitte, Kopf zeigt nach lokal -Z.
local function fisch(cf: CFrame, laenge: number, farbe: Color3, parent)
	local koerper = teil({
		Name = "Fisch",
		Size = Vector3.new(laenge * 0.36, laenge * 0.42, laenge),
		CFrame = cf,
		Color = farbe,
		CanCollide = false,
		CastShadow = false,
	}, parent)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = koerper
	keil({
		Name = "Flosse",
		Size = Vector3.new(laenge * 0.08, laenge * 0.4, laenge * 0.3),
		CFrame = cf * CFrame.new(0, 0, laenge * 0.58),
		Color = farbe:Lerp(Color3.new(0, 0, 0), 0.15),
		CanCollide = false,
		CastShadow = false,
	}, parent)
	for _, s in { -1, 1 } do
		kugel((cf * CFrame.new(s * laenge * 0.15, laenge * 0.06, -laenge * 0.3)).Position, laenge * 0.1, {
			Name = "Fischauge",
			Color = Config.Farben.Pupille,
			CanCollide = false,
			CastShadow = false,
		}, parent)
	end
end

-- Fischernetz zwischen zwei Punkten (lokal: Breite entlang X, Höhe entlang Y). cf = Mitte des Netzes.
local function netz(cf: CFrame, breite: number, hoehe: number, parent)
	local m = modell("Fischernetz", parent)
	local farbe = Color3.fromRGB(150, 128, 96)
	local fein = { Color = farbe, Material = Enum.Material.Fabric, CanCollide = false, CastShadow = false }
	local function faden(groesse: Vector3, lage: CFrame)
		local p = table.clone(fein)
		p.Name = "Faden"
		p.Size = groesse
		p.CFrame = cf * lage
		teil(p, m)
	end
	local nx, ny = 6, 4
	for i = 0, nx do
		local x = -breite / 2 + breite * i / nx
		-- leicht durchhängend: Fäden in der Mitte etwas weiter vorne
		faden(Vector3.new(0.08, hoehe, 0.08), CFrame.new(x, 0, -0.25 * math.sin(math.pi * i / nx)))
	end
	for j = 0, ny do
		local y = -hoehe / 2 + hoehe * j / ny
		faden(Vector3.new(breite, 0.08, 0.08), CFrame.new(0, y, -0.15))
	end
	-- Schwimmer (Korken) an der Oberkante
	for i = 1, nx - 1, 2 do
		kugel((cf * CFrame.new(-breite / 2 + breite * i / nx, hoehe / 2, -0.15)).Position, 0.5, {
			Name = "Korken",
			Color = FARBE.Koralle,
			CanCollide = false,
			CastShadow = false,
		}, m)
	end
	return m
end

local FISCHMARKT_MITTE = Vector3.new(-86, BODEN, 186)

local function baueFischmarkt(welt: Folder)
	local markt = modell("Fischmarkt", welt)
	local pos = FISCHMARKT_MITTE
	local cf = CFrame.lookAt(pos, Vector3.new(0, BODEN, 0))
	local radius = Vector3.new(pos.X, 0, pos.Z).Magnitude
	local blauWeiss = { FARBE.Weiss, Color3.fromRGB(96, 170, 226) }

	-- Boden aus Holzdielen, Weg zum Gehweg am Ring
	teil({
		Name = "Marktboden",
		Size = Vector3.new(26, 1, 16),
		CFrame = cf * CFrame.new(0, -0.1, 0),
		Color = Color3.fromRGB(196, 158, 116),
		Material = Enum.Material.WoodPlanks,
	}, markt)
	pflasterRechteck(cf, 26, 16)
	local wegVon, wegBis = -8, -(radius - GEHWEG_AUSSEN[2]) - 0.3
	teil({
		Name = "Marktweg",
		Size = Vector3.new(4, 1, wegVon - wegBis),
		CFrame = cf * CFrame.new(0, -0.12, (wegVon + wegBis) / 2),
		Color = Color3.fromRGB(214, 200, 182),
		Material = Enum.Material.Cobblestone,
	}, markt)
	pflasterRechteck(cf * CFrame.new(0, 0, (wegVon + wegBis) / 2), 4, wegVon - wegBis)

	-- Pfosten und gestreiftes Satteldach (First entlang X)
	for _, ort in { { -11, -6 }, { 11, -6 }, { -11, 6 }, { 0, 6 }, { 11, 6 } } do
		local x, z = ort[1], ort[2]
		do
			zylinder((cf * CFrame.new(x, 0.4 + 4.95, z)).Position, 9.9, 0.7, {
				Name = "Pfosten",
				Color = FARBE.HolzDunkel,
				Material = Enum.Material.Wood,
			}, markt)
		end
	end
	local neigung = math.rad(24)
	local halb = 7.2
	local schraeg = halb / math.cos(neigung)
	for _, s in { -1, 1 } do
		for i = 0, 7 do
			local x = -12.25 + i * 3.5
			teil({
				Name = "Markise",
				Size = Vector3.new(3.5, 0.3, schraeg),
				CFrame = cf
					* CFrame.new(x, 9.6 + halb / 2 * math.tan(neigung), s * halb / 2)
					* CFrame.Angles(s * neigung, 0, 0),
				Color = blauWeiss[i % 2 + 1],
				Material = Enum.Material.Fabric,
			}, markt)
		end
		-- Wimpelkante (Volant) an der Traufe
		for i = 0, 13 do
			keil({
				Name = "Volant",
				Size = Vector3.new(0.1, 0.9, 1.9),
				CFrame = cf
					* CFrame.new(-12.35 + i * 1.9, 9.05, s * (halb - 0.1))
					* CFrame.Angles(0, math.rad(90), math.rad(180)),
				Color = blauWeiss[(i + 1) % 2 + 1],
				CanCollide = false,
				CastShadow = false,
			}, markt)
		end
	end
	zylinderAchseX(cf * CFrame.new(0, 9.75 + halb * math.tan(neigung), 0), 28.2, 0.7, {
		Name = "First",
		Color = FARBE.Weiss,
	}, markt)
	-- großer Holzfisch auf dem First
	local firstY = 9.75 + halb * math.tan(neigung)
	fisch(cf * CFrame.new(0, firstY + 1.9, 0) * CFrame.Angles(0, math.rad(90), 0), 5.5, FISCH_FARBEN[1], markt)
	zylinder(
		(cf * CFrame.new(0, firstY + 0.8, 0)).Position,
		1.6,
		0.25,
		{ Name = "Fischstange", Color = FARBE.Metall },
		markt
	)

	-- Schild über der Theke, hängt oben an der Markise
	local schild = teil({
		Name = "Schild",
		Size = Vector3.new(12, 2.2, 0.35),
		CFrame = cf * CFrame.new(0, 8.7, -6.6),
		Color = FARBE.Creme,
		CanCollide = false,
	}, markt)
	schrift(schild, "Fischmarkt", FARBE.SchildBlau)

	-- Theke mit Eis und Fischen
	local theke = teil({
		Name = "Theke",
		Size = Vector3.new(18, 3, 3.6),
		CFrame = cf * CFrame.new(0, 0.4 + 1.5, -3.6),
		Color = FARBE.Holz,
		Material = Enum.Material.WoodPlanks,
	}, markt)
	for i = 0, 5 do
		teil({
			Name = "Thekenleiste",
			Size = Vector3.new(3.0, 2.4, 0.1),
			CFrame = cf * CFrame.new(-7.5 + i * 3, 0.4 + 1.5, -5.45),
			Color = blauWeiss[i % 2 + 1],
			CanCollide = false,
		}, markt)
	end
	teil({
		Name = "Eis",
		Size = Vector3.new(17.2, 0.5, 3.0),
		CFrame = cf * CFrame.new(0, 0.4 + 3.25, -3.6),
		Color = Color3.fromRGB(232, 246, 255),
		Material = Enum.Material.Ice,
	}, markt)
	for i = 0, 8 do
		local x = -7.6 + i * 1.9
		local schraeg2 = if i % 2 == 0 then 0.35 else -0.3
		fisch(
			cf * CFrame.new(x, 0.4 + 3.75, -3.6) * CFrame.Angles(0, schraeg2, math.rad(90)),
			1.9,
			FISCH_FARBEN[i % #FISCH_FARBEN + 1],
			markt
		)
	end
	-- Waage und Preisschilder
	teil({
		Name = "Waage",
		Size = Vector3.new(1.4, 1.0, 1.2),
		CFrame = cf * CFrame.new(8.2, 0.4 + 4.0, -2.6),
		Color = FARBE.Weiss,
	}, markt)
	zylinder((cf * CFrame.new(8.2, 0.4 + 4.6, -2.6)).Position, 0.15, 1.5, {
		Name = "Waagschale",
		Color = FARBE.Metall,
		Material = Enum.Material.Metal,
	}, markt)

	-- Hinten: Tisch mit Kisten, Fässer, Netz zwischen den Pfosten
	teil({
		Name = "Tisch",
		Size = Vector3.new(14, 0.4, 3),
		CFrame = cf * CFrame.new(-2, 0.4 + 2.6, 4.2),
		Color = FARBE.Holz,
		Material = Enum.Material.WoodPlanks,
	}, markt)
	for _, x in { -8.5, 4.5 } do
		teil({
			Name = "Tischbein",
			Size = Vector3.new(0.4, 2.4, 2.6),
			CFrame = cf * CFrame.new(x, 0.4 + 1.2, 4.2),
			Color = FARBE.HolzDunkel,
		}, markt)
	end
	for i = 0, 2 do
		kiste(cf * CFrame.new(-6 + i * 3.4, 0.4 + 2.8, 4.2) * CFrame.Angles(0, (i - 1) * 0.15, 0), 2.2, markt)
	end
	netz(cf * CFrame.new(5.5, 0.4 + 5.6, 6.1), 10.6, 3.6, markt) -- reicht in die Pfosten bei x = 0 und 11
	fass(cf.Position + cf:VectorToWorldSpace(Vector3.new(-14.6, 0, 3.5)), markt, Color3.fromRGB(150, 196, 226))
	fass(cf.Position + cf:VectorToWorldSpace(Vector3.new(-14.6, 0, 0.6)), markt)
	fass(cf.Position + cf:VectorToWorldSpace(Vector3.new(14.6, 0, 3.0)), markt)
	kiste(cf * CFrame.new(14.4, 0, -1.4) * CFrame.Angles(0, 0.2, 0), 2.6, markt)
	kiste(cf * CFrame.new(14.4, 2.6, -1.4) * CFrame.Angles(0, -0.15, 0), 2.0, markt)
	-- Laternen an den vorderen Ecken
	for i, x in { -12.4, 12.4 } do
		laterne(cf.Position + cf:VectorToWorldSpace(Vector3.new(x, 0, -9.4)), markt, i == 1)
	end
	wimpelkette(
		cf.Position + cf:VectorToWorldSpace(Vector3.new(-12.4, 8.8, -9.4)),
		cf.Position + cf:VectorToWorldSpace(Vector3.new(12.4, 8.8, -9.4)),
		11,
		1,
		markt
	)

	-- Hier beginnt das Angeln (FischJob.luau: "Angel holen" und "Fische verkaufen")
	markiere(theke, "FischTheke")
	schwebeSchild(theke, "Fischmarkt\nAngeln & Fische verkaufen", 9, 150, 240, 64)
	hindernis(pos)
	hindernis((cf * CFrame.new(0, 0, wegBis / 2)).Position)
end

----------------------------------------------------------------------
-- Leuchtturm
----------------------------------------------------------------------

local LEUCHTTURM_BASIS = Vector3.new(119, BODEN, 206)

local function baueLeuchtturm(welt: Folder): BasePart
	local turm = modell("Leuchtturm", welt)
	local basis = LEUCHTTURM_BASIS
	local rot = Color3.fromRGB(236, 104, 108)
	local weiss = Color3.fromRGB(252, 250, 246)
	-- Blickrichtung der Tür: zur Inselmitte
	local zurMitte = Vector3.new(-basis.X, 0, -basis.Z).Unit
	local quer = Vector3.new(-zurMitte.Z, 0, zurMitte.X)

	-- Das Leuchtfeuer zuerst, damit der Client es auch bei einem Deko-Fehler findet
	local hoehe = 3 + 6 * 10 -- Oberkante des Turms über dem Boden
	local feuer = teil({
		Name = "Leuchtfeuer",
		Size = Vector3.new(2.6, 2.2, 2.6),
		CFrame = CFrame.new(basis + Vector3.new(0, hoehe + 4.2, 0)),
		Color = Color3.fromRGB(255, 236, 160),
		CanCollide = false,
		CastShadow = false,
	}, turm)
	nachtlicht(feuer)
	local punkt = Instance.new("PointLight")
	punkt.Range = 30
	punkt.Brightness = 2
	punkt.Color = Color3.fromRGB(255, 230, 170)
	punkt.Shadows = false
	punkt.Enabled = false
	punkt.Parent = feuer
	local strahl = Instance.new("SpotLight")
	strahl.Face = Enum.NormalId.Front
	strahl.Range = 60
	strahl.Angle = 35
	strahl.Brightness = 6
	strahl.Color = Color3.fromRGB(255, 240, 200)
	strahl.Shadows = true
	strahl.Enabled = false
	strahl.Parent = feuer

	-- Fenster zum Putzen (Attribut PutzFenster), Winkel wie in der ersten Version. Jedes Fenster sitzt
	-- mittig in einem Turmabschnitt, nicht über einer Fuge (sonst steckt es halb im breiteren Abschnitt).
	for i = 1, 4 do
		local w = math.rad(i * 90 + 45)
		local segment = if i < 4 then i else 5
		local y = 3 + segment * 10 + 5
		local wandR = (16 - segment * 0.8) / 2
		local richtung = Vector3.new(math.cos(w), 0, math.sin(w))
		local mitte = basis + Vector3.new(0, y, 0)
		local rahmenPos = mitte + richtung * (wandR + 0.05)
		teil({
			Name = "Fensterrahmen",
			Size = Vector3.new(3.1, 4.1, 0.3),
			CFrame = CFrame.lookAt(rahmenPos, rahmenPos - richtung),
			Color = FARBE.Metall,
			CanCollide = false,
		}, turm)
		local glasPos = mitte + richtung * (wandR + 0.3)
		local scheibe = teil({
			Name = "Fenster",
			Size = Vector3.new(2.5, 3.5, 0.2),
			CFrame = CFrame.lookAt(glasPos, glasPos - richtung),
			Color = Color3.fromRGB(160, 206, 232),
			Material = Enum.Material.Glass,
			Reflectance = 0.15,
		}, turm)
		scheibe:SetAttribute("PutzFenster", true)
		fensterLicht(scheibe)
	end

	sicher("Leuchtturm", function()
		-- Felssockel mit Steinen
		zylinder(basis + Vector3.new(0, 1.5, 0), 3, 22, {
			Name = "Sockel",
			Color = Color3.fromRGB(170, 166, 178),
			Material = Enum.Material.Slate,
		}, turm)
		zylinder(basis + Vector3.new(0, 3.1, 0), 0.4, 19, {
			Name = "Sockelkante",
			Color = FARBE.SteinHell,
			Material = Enum.Material.Concrete,
		}, turm)
		for k = 0, 9 do
			local w = math.rad(k * 36 + 12)
			local richtung = Vector3.new(math.cos(w), 0, math.sin(w))
			-- vor der Tür bleibt Platz für die Treppe
			if richtung:Dot(zurMitte) < 0.85 then
				local d = 4.5 + (k % 3) * 1.4
				local p = basis + richtung * (10.6 + (k % 2) * 0.8) + Vector3.new(0, 0.6, 0)
				teil({
					Name = "Fels",
					Shape = Enum.PartType.Ball,
					Size = Vector3.new(d, d, d),
					CFrame = CFrame.new(p) * CFrame.Angles(k * 0.7, k * 1.3, 0),
					Color = if k % 2 == 0 then FARBE.Fels else Color3.fromRGB(162, 158, 170),
					Material = Enum.Material.Rock,
				}, turm)
			end
		end
		-- Treppe zur Tür
		for k = 1, 3 do
			local oben = k * 1.0
			local p = basis + zurMitte * (11 + 4 - k * 1.3) + Vector3.new(0, oben / 2, 0)
			teil({
				Name = "Stufe",
				Size = Vector3.new(5, oben, 1.4),
				CFrame = CFrame.lookAt(p, p + zurMitte),
				Color = FARBE.SteinHell,
				Material = Enum.Material.Concrete,
			}, turm)
		end

		-- Turm aus sechs Abschnitten, rot und weiß, mit Bändern an den Fugen
		local y = 3
		for i = 0, 5 do
			local d = 16 - i * 0.8
			zylinder(basis + Vector3.new(0, y + 5, 0), 10, d, {
				Name = "Turm",
				Color = if i % 2 == 0 then rot else weiss,
			}, turm)
			if i > 0 then
				zylinder(basis + Vector3.new(0, y, 0), 0.5, d + 0.9, {
					Name = "Band",
					Color = FARBE.Metall,
					CanCollide = false,
				}, turm)
			end
			y += 10
		end

		-- Tür
		local tuerPos = basis + zurMitte * 8.05 + Vector3.new(0, 3 + 2.9, 0)
		teil({
			Name = "Tuerrahmen",
			Size = Vector3.new(4.0, 6.2, 0.3),
			CFrame = CFrame.lookAt(tuerPos, tuerPos + zurMitte),
			Color = weiss,
			CanCollide = false,
		}, turm)
		local tuerMitte = tuerPos + zurMitte * 0.15 - Vector3.new(0, 0.3, 0)
		teil({
			Name = "Tuer",
			Size = Vector3.new(3.2, 5.6, 0.3),
			CFrame = CFrame.lookAt(tuerMitte, tuerMitte + zurMitte),
			Color = POST_BLAU,
			Material = Enum.Material.WoodPlanks,
		}, turm)
		local schildPos = tuerPos - zurMitte * 0.05 + Vector3.new(0, 4.0, 0) -- Rückseite steckt in der Turmwand
		local schild = teil({
			Name = "Schild",
			Size = Vector3.new(6, 1.2, 0.2),
			CFrame = CFrame.lookAt(schildPos, schildPos + zurMitte),
			Color = FARBE.Creme,
			CanCollide = false,
		}, turm)
		schrift(schild, "Leuchtturm", FARBE.SchildBlau)

		-- Galerie mit Geländer
		local galerieY = hoehe
		zylinder(basis + Vector3.new(0, galerieY + 0.5, 0), 1, 17.5, {
			Name = "Galerie",
			Color = Color3.fromRGB(70, 76, 98),
		}, turm)
		local n = 16
		local r = 8.3
		for k = 0, n - 1 do
			local w = k * 2 * math.pi / n
			local p = basis + Vector3.new(math.cos(w) * r, galerieY + 2.0, math.sin(w) * r)
			teil({
				Name = "Gelaenderpfosten",
				Size = Vector3.new(0.3, 2.0, 0.3),
				CFrame = CFrame.new(p),
				Color = weiss,
			}, turm)
			local w2 = (k + 0.5) * 2 * math.pi / n
			local p2 = basis
				+ Vector3.new(
					math.cos(w2) * r * math.cos(math.pi / n),
					galerieY + 3.0,
					math.sin(w2) * r * math.cos(math.pi / n)
				)
			local tangente = Vector3.new(-math.sin(w2), 0, math.cos(w2))
			teil({
				Name = "Gelaender",
				Size = Vector3.new(0.3, 0.3, 2 * r * math.sin(math.pi / n) + 0.3),
				CFrame = CFrame.lookAt(p2, p2 + tangente),
				Color = weiss,
			}, turm)
		end

		-- Laternenhaus mit Glas, Streben und rotem Dach
		zylinder(basis + Vector3.new(0, galerieY + 1.25, 0), 0.5, 9, {
			Name = "Laternenboden",
			Color = Color3.fromRGB(70, 76, 98),
		}, turm)
		zylinder(basis + Vector3.new(0, galerieY + 4.5, 0), 6, 8, {
			Name = "Laternenglas",
			Color = Color3.fromRGB(206, 234, 255),
			Material = Enum.Material.Glass,
			Transparency = 0.55,
			CastShadow = false,
		}, turm)
		for k = 0, 5 do
			local w = k * math.pi / 3
			local p = basis + Vector3.new(math.cos(w) * 4.05, galerieY + 4.5, math.sin(w) * 4.05)
			teil({
				Name = "Strebe",
				Size = Vector3.new(0.35, 6, 0.35),
				CFrame = CFrame.new(p),
				Color = rot,
				CanCollide = false,
			}, turm)
		end
		zylinder(basis + Vector3.new(0, galerieY + 7.75, 0), 0.5, 10.4, { Name = "Dachrand", Color = rot }, turm)
		local yd = galerieY + 8
		for i, d in { 9, 7.2, 5.2, 3.2 } do
			zylinder(basis + Vector3.new(0, yd + 0.5, 0), 1, d, {
				Name = "Dach",
				Color = if i % 2 == 1 then rot else Color3.fromRGB(214, 84, 92),
			}, turm)
			yd += 1
		end
		local spitze = kugel(basis + Vector3.new(0, yd + 0.6, 0), 1.6, {
			Name = "Spitze",
			Color = FARBE.Gold,
			Material = Enum.Material.Metal,
		}, turm)
		markiere(spitze, "Moewenplatz")
		zylinder(basis + Vector3.new(0, yd + 2.4, 0), 2.4, 0.18, { Name = "Wetterstange", Color = FARBE.Metall }, turm)
		teil({
			Name = "Wetterfahne",
			Size = Vector3.new(0.1, 0.8, 1.8),
			CFrame = CFrame.new(basis + Vector3.new(0, yd + 3.1, 0.8)),
			Color = FARBE.Gold,
			Material = Enum.Material.Metal,
			CanCollide = false,
		}, turm)

		-- Bank und Fässer des Leuchtturmwärters
		local seitlich = basis + zurMitte * 15.5 + quer * 6.5
		bank(CFrame.lookAt(seitlich, seitlich + zurMitte), turm)
		fass(basis + zurMitte * 15.5 - quer * 6, turm, Color3.fromRGB(150, 196, 226))
		fass(basis + zurMitte * 16.4 - quer * 8.4, turm)
	end)
	alsGanzes(turm)

	-- Holzsteg vom Gehweg am Ring zum Leuchtturm
	sicher("Leuchtturmsteg", function()
		local w = math.atan2(basis.Z, basis.X)
		local richtung = Vector3.new(math.cos(w), 0, math.sin(w))
		local von = GEHWEG_AUSSEN[2] - 0.3
		local bis = Vector3.new(basis.X, 0, basis.Z).Magnitude - 14.6 -- bis zur untersten Stufe
		local mitte = richtung * ((von + bis) / 2) + Vector3.new(0, BODEN + 0.2, 0)
		local cf = CFrame.lookAt(mitte, mitte + richtung)
		teil({
			Name = "Bohlenweg",
			Size = Vector3.new(4, 0.4, bis - von),
			CFrame = cf,
			Color = FARBE.Holz,
			Material = Enum.Material.WoodPlanks,
		}, turm)
		pflasterRechteck(cf, 4, bis - von)
		local anzahl = math.floor((bis - von) / 8)
		for k = 0, anzahl do
			local z = -(bis - von) / 2 + 1.0 + k * (bis - von - 2.0) / anzahl
			for _, s in { -1, 1 } do
				teil({
					Name = "Bohlenkante",
					Size = Vector3.new(0.5, 0.6, 0.5),
					CFrame = cf * CFrame.new(s * 2.15, 0.1, z),
					Color = FARBE.HolzDunkel,
					Material = Enum.Material.Wood,
				}, turm)
			end
		end
		for d = von + 10, bis, 18 do
			hindernis(richtung * d)
		end
	end)

	hindernis(basis)
	return feuer
end

----------------------------------------------------------------------
-- Boote und Bojen (Model mit PrimaryPart, Tag "Schwimmt": der Client lässt sie schaukeln)
----------------------------------------------------------------------

-- cf = Wasserlinie in der Bootsmitte, der Bug zeigt nach lokal -Z.
-- Der Rumpf (PrimaryPart) hat seine Mitte genau auf der Wasserlinie: darum schaukelt Leben das Boot.
local function boot(cf: CFrame, farbe: Color3, name: string, parent): Model
	local m = modell("Boot", parent)
	local dunkler = farbe:Lerp(Color3.new(0, 0, 0), 0.25)
	local rumpf = teil({
		Name = "Rumpf",
		Size = Vector3.new(7, 3.4, 10),
		CFrame = cf,
		Color = farbe,
	}, m)
	for _, z in { -5, 5 } do
		zylinder((cf * CFrame.new(0, 0, z)).Position, 3.4, 7, { Name = "Rumpfende", Color = farbe }, m)
		zylinder((cf * CFrame.new(0, 0.1, z)).Position, 0.5, 7.12, {
			Name = "Zierstreifen",
			Color = FARBE.Weiss,
			CanCollide = false,
		}, m)
	end
	teil({
		Name = "Zierstreifen",
		Size = Vector3.new(7.12, 0.5, 10),
		CFrame = cf * CFrame.new(0, 0.1, 0),
		Color = FARBE.Weiss,
		CanCollide = false,
	}, m)
	teil({
		Name = "Deck",
		Size = Vector3.new(6.2, 0.3, 10),
		CFrame = cf * CFrame.new(0, 1.8, 0),
		Color = FARBE.Holz,
		Material = Enum.Material.WoodPlanks,
	}, m)
	-- runde Deckenden minimal tiefer als das Mitteldeck, sonst flackern die Holzflächen
	for _, z in { -5, 5 } do
		zylinder((cf * CFrame.new(0, 1.78, z)).Position, 0.3, 6.2, {
			Name = "Deck",
			Color = FARBE.Holz,
			Material = Enum.Material.WoodPlanks,
		}, m)
	end
	-- Kabine mit Fenstern und Dach
	teil({
		Name = "Kabine",
		Size = Vector3.new(4.4, 3.0, 4.2),
		CFrame = cf * CFrame.new(0, 3.45, 1.6),
		Color = FARBE.Weiss,
	}, m)
	for _, s in { -1, 1 } do
		local glas = teil({
			Name = "Bullauge",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.12, 1.1, 1.1),
			CFrame = cf * CFrame.new(s * 2.22, 3.6, 1.6),
			Color = FARBE.Glas,
			Material = Enum.Material.Glass,
			CanCollide = false,
		}, m)
		fensterLicht(glas)
	end
	local front = teil({
		Name = "Fenster",
		Size = Vector3.new(3.2, 1.2, 0.12),
		CFrame = cf * CFrame.new(0, 3.8, 1.6 - 2.12),
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
		CanCollide = false,
	}, m)
	fensterLicht(front)
	teil({
		Name = "Kabinendach",
		Size = Vector3.new(5.0, 0.4, 4.8),
		CFrame = cf * CFrame.new(0, 5.15, 1.6),
		Color = dunkler,
	}, m)
	local laempchen = kugel((cf * CFrame.new(0, 5.7, 2.8)).Position, 0.6, {
		Name = "Bootslampe",
		Color = FARBE.Lampe,
		CanCollide = false,
		CastShadow = false,
	}, m)
	nachtlicht(laempchen)
	-- Mast mit Fahne
	zylinder((cf * CFrame.new(0, 1.95 + 4, -2.4)).Position, 8, 0.35, { Name = "Mast", Color = FARBE.HolzDunkel }, m)
	teil({
		Name = "Fahne",
		Size = Vector3.new(0.1, 1.3, 2.2),
		CFrame = cf * CFrame.new(0, 9.2, -2.4 + 1.2),
		Color = FARBE.Koralle,
		Material = Enum.Material.Fabric,
		CanCollide = false,
	}, m)
	-- Name auf beiden Bordwänden
	for _, s in { -1, 1 } do
		local schild = teil({
			Name = "Namensschild",
			Size = Vector3.new(3.6, 0.8, 0.1),
			CFrame = cf * CFrame.new(s * 3.56, 1.05, 2.0) * CFrame.Angles(0, -s * math.pi / 2, 0),
			Color = FARBE.Weiss,
			CanCollide = false,
		}, m)
		schrift(schild, name, dunkler)
	end
	m.PrimaryPart = rumpf
	markiere(m, "Schwimmt")
	alsGanzes(m)
	return m
end

-- Boje: Schwimmkörper mit Streifen und Lämpchen. pos = Wasserlinie (Mitte des Schwimmkörpers).
local function boje(pos: Vector3, farbe: Color3, parent): Model
	local m = modell("Boje", parent)
	local koerper = zylinder(pos, 2.0, 2.6, { Name = "Schwimmkoerper", Color = farbe }, m)
	zylinder(pos + Vector3.new(0, 0.7, 0), 0.4, 2.7, { Name = "Streifen", Color = FARBE.Weiss, CanCollide = false }, m)
	zylinder(pos + Vector3.new(0, 1.7, 0), 1.4, 1.5, { Name = "Turm", Color = farbe }, m)
	zylinder(pos + Vector3.new(0, 2.6, 0), 0.4, 1.0, { Name = "Kappe", Color = FARBE.Weiss }, m)
	local lampe = kugel(pos + Vector3.new(0, 3.1, 0), 0.7, {
		Name = "Bojenlicht",
		Color = Color3.fromRGB(255, 236, 160),
		CanCollide = false,
		CastShadow = false,
	}, m)
	nachtlicht(lampe)
	m.PrimaryPart = koerper
	markiere(m, "Schwimmt")
	alsGanzes(m)
	return m
end

----------------------------------------------------------------------
-- Hafen: Hafenplatz, Stege, Poller, Boote, Bojen
----------------------------------------------------------------------

local HAFENPLATZ = { x0 = -30, x1 = 30, z0 = 236, z1 = 258 }
local STEG_OBEN = BODEN + 0.1 -- Oberkante der Stege (nicht genau auf dem Sand bei 8, sonst flackert es)
local MEERESGRUND = -24

-- Rettungsring aus acht Stücken, rot und weiß. cf = Mitte, der Ring liegt in der lokalen XY-Ebene.
local function rettungsring(cf: CFrame, d: number, parent)
	local m = modell("Rettungsring", parent)
	local r = d * 0.38
	for k = 0, 7 do
		local w = k * math.pi / 4
		teil({
			Name = "Ringstueck",
			Size = Vector3.new(d * 0.34, d * 0.24, d * 0.24),
			CFrame = cf * CFrame.Angles(0, 0, w) * CFrame.new(0, r, 0),
			Color = if k % 2 == 0 then Color3.fromRGB(240, 92, 96) else FARBE.Weiss,
			CanCollide = false,
		}, m)
	end
	return m
end

-- Poller: kurzer Pfosten mit Kappe. pos = Oberkante des Stegs.
local function poller(pos: Vector3, parent)
	zylinder(pos + Vector3.new(0, 0.6, 0), 1.2, 1.0, { Name = "Poller", Color = FARBE.Metall }, parent)
	zylinder(pos + Vector3.new(0, 1.3, 0), 0.3, 1.4, { Name = "Pollerkappe", Color = FARBE.Metall }, parent)
end

local function baueHafen(welt: Folder)
	local hafen = modell("Hafen", welt)
	local holz = Color3.fromRGB(184, 140, 98)

	-- Hafenplatz am Ende der Hafenstraße
	local hp = HAFENPLATZ
	local platzCF = CFrame.new((hp.x0 + hp.x1) / 2, HAFENPLATZ_OBEN - 0.5, (hp.z0 + hp.z1) / 2)
	teil({
		Name = "Hafenplatz",
		Size = Vector3.new(hp.x1 - hp.x0, 1, hp.z1 - hp.z0),
		CFrame = platzCF,
		Color = Color3.fromRGB(214, 198, 178),
		Material = Enum.Material.Cobblestone,
	}, hafen)
	pflasterRechteck(platzCF, hp.x1 - hp.x0, hp.z1 - hp.z0)
	for _, x in { -19.5, 19.5 } do
		teil({
			Name = "Kaikante",
			Size = Vector3.new(21, 0.5, 0.9),
			CFrame = CFrame.new(x, HAFENPLATZ_OBEN + 0.1, hp.z1 - 0.43), -- 0,02 vor der Platzkante
			Color = FARBE.SteinHell,
			Material = Enum.Material.Concrete,
		}, hafen)
	end

	-- Stege mit Pfählen. Der Hauptsteg beginnt unter dem Hafenplatz.
	local function steg(x0: number, x1: number, z0: number, z1: number)
		teil({
			Name = "Steg",
			Size = Vector3.new(x1 - x0, 1, z1 - z0),
			CFrame = CFrame.new((x0 + x1) / 2, STEG_OBEN - 0.5, (z0 + z1) / 2),
			Color = holz,
			Material = Enum.Material.WoodPlanks,
		}, hafen)
	end
	local function pfahl(x: number, z: number)
		local oben = STEG_OBEN + 0.5
		zylinder(Vector3.new(x, (MEERESGRUND + oben) / 2, z), oben - MEERESGRUND, 1.3, {
			Name = "Pfahl",
			Color = FARBE.HolzDunkel,
			Material = Enum.Material.Wood,
		}, hafen)
	end
	steg(-8, 8, 256, 345) -- Hauptsteg
	steg(-32, -8, 295, 305) -- Quersteg bei z = 300
	steg(8, 32, 295, 305)
	steg(-22, -8, 333, 343) -- Quersteg bei z = 338
	steg(8, 22, 333, 343)
	for z = 262, 334, 12 do
		if math.abs(z - 300) > 4 then
			pfahl(-7.4, z)
			pfahl(7.4, z)
		end
	end
	pfahl(-7.4, 344.4)
	pfahl(7.4, 344.4)
	for _, s in { -1, 1 } do
		for _, x in { 20, 31.4 } do
			pfahl(s * x, 295.6)
			pfahl(s * x, 304.4)
		end
		pfahl(s * 21.4, 333.6)
		pfahl(s * 21.4, 342.4)
	end
	-- Leitern aus dem Wasser
	-- (Am Westende des Querstegs bei z 300 legt das Inselboot an, darum hängt die Leiter dort an der Südseite.)
	for _, l in { { 3, 345.9 }, { -19, 305.9 }, { 32.9, 300 } } do
		local truss = Instance.new("TrussPart")
		truss.Name = "Leiter"
		truss.Anchored = true
		truss.Size = Vector3.new(2, 10, 2)
		truss.CFrame = CFrame.new(l[1], STEG_OBEN - 5, l[2])
		truss.Color = FARBE.Metall
		truss.Parent = hafen
	end
	-- Poller an den Querstegen
	for _, s in { -1, 1 } do
		poller(Vector3.new(s * 14, STEG_OBEN, 304.2), hafen)
		poller(Vector3.new(s * 26, STEG_OBEN, 304.2), hafen)
		poller(Vector3.new(s * 14, STEG_OBEN, 333.8), hafen)
		poller(Vector3.new(s * 7.2, STEG_OBEN, 318), hafen)
	end

	-- Tor "HAFEN" über der Einfahrt
	local torZ = 241
	for _, s in { -1, 1 } do
		teil({
			Name = "Torpfeiler",
			Size = Vector3.new(1.8, 11, 1.8),
			CFrame = CFrame.new(s * 13.5, HAFENPLATZ_OBEN + 5.5, torZ),
			Color = FARBE.Weiss,
		}, hafen)
		teil({
			Name = "Torsockel",
			Size = Vector3.new(2.6, 1.2, 2.6),
			CFrame = CFrame.new(s * 13.5, HAFENPLATZ_OBEN + 0.6, torZ),
			Color = FARBE.Stein,
			Material = Enum.Material.Cobblestone,
		}, hafen)
		kugel(
			Vector3.new(s * 13.5, HAFENPLATZ_OBEN + 12.3, torZ),
			1.6,
			{ Name = "Torkugel", Color = FARBE.Koralle },
			hafen
		)
		rettungsring(CFrame.new(s * 13.5, HAFENPLATZ_OBEN + 6.5, torZ - 1.15), 2.4, hafen) -- liegt am Pfeiler an
	end
	teil({
		Name = "Torbalken",
		Size = Vector3.new(28.8, 1.4, 1.4),
		CFrame = CFrame.new(0, HAFENPLATZ_OBEN + 11.2, torZ),
		Color = FARBE.SchildBlau,
	}, hafen)
	local torSchild = teil({
		Name = "Torschild",
		Size = Vector3.new(14, 3, 0.4),
		CFrame = CFrame.new(0, HAFENPLATZ_OBEN + 9.0, torZ),
		Color = FARBE.Creme,
		CanCollide = false,
	}, hafen)
	schrift(torSchild, "HAFEN", FARBE.SchildBlau, Enum.NormalId.Front)
	schrift(torSchild, "HAFEN", FARBE.SchildBlau, Enum.NormalId.Back)
	schwebeSchild(torSchild, "Hafen", 5, 220)

	-- Westseite: Kisten, Fässer, Anker
	kiste(CFrame.new(-26, HAFENPLATZ_OBEN, 239.5) * CFrame.Angles(0, 0.2, 0), 3, hafen)
	kiste(CFrame.new(-22.6, HAFENPLATZ_OBEN, 239.2) * CFrame.Angles(0, -0.1, 0), 3, hafen)
	kiste(CFrame.new(-24.4, HAFENPLATZ_OBEN + 3, 239.4) * CFrame.Angles(0, 0.35, 0), 2.4, hafen)
	-- (Dahinter steht die Schatzsucher-Bude mit dem Metalldetektor, die baut Schatzsuche.luau.)
	local anker = modell("Anker", hafen)
	local ankerMitte = Vector3.new(-20, HAFENPLATZ_OBEN, 253)
	teil({
		Name = "Ankersockel",
		Size = Vector3.new(4, 0.8, 2.4),
		CFrame = CFrame.new(ankerMitte + Vector3.new(0, 0.4, 0)),
		Color = FARBE.Stein,
		Material = Enum.Material.Cobblestone,
	}, anker)
	local ankerFarbe = { Color = Color3.fromRGB(80, 90, 120), Material = Enum.Material.Metal }
	local function ankerTeil(name: string, groesse: Vector3, lage: CFrame)
		local p = table.clone(ankerFarbe)
		p.Name = name
		p.Size = groesse
		p.CFrame = CFrame.new(ankerMitte) * lage
		teil(p, anker)
	end
	ankerTeil("Schaft", Vector3.new(0.6, 6, 0.6), CFrame.new(0, 3.8, 0))
	ankerTeil("Stock", Vector3.new(3.4, 0.5, 0.5), CFrame.new(0, 5.9, 0))
	for _, s in { -1, 1 } do
		ankerTeil(
			"Arm",
			Vector3.new(2.6, 0.55, 0.55),
			CFrame.new(s * 1.1, 1.6, 0) * CFrame.Angles(0, 0, s * math.rad(35))
		)
		ankerTeil(
			"Flunke",
			Vector3.new(0.9, 0.9, 0.6),
			CFrame.new(s * 2.15, 2.4, 0) * CFrame.Angles(0, 0, s * math.rad(-20))
		)
	end
	zylinderAchseX(CFrame.new(ankerMitte + Vector3.new(0, 7.2, 0)) * QUER_Z, 0.35, 1.4, {
		Name = "Ankerring",
		Color = ankerFarbe.Color,
		Material = ankerFarbe.Material,
	}, anker)

	-- Ostseite: Netz zum Trocknen, Wegweiser
	for _, x in { 19.5, 28.5 } do
		zylinder(
			Vector3.new(x, HAFENPLATZ_OBEN + 3, 239.5),
			6,
			0.4,
			{ Name = "Netzpfosten", Color = FARBE.HolzDunkel },
			hafen
		)
	end
	netz(CFrame.new(24, HAFENPLATZ_OBEN + 3.6, 239.5) * CFrame.Angles(0, math.pi, 0), 8.6, 3.8, hafen)
	wegweiser(Vector3.new(26.5, HAFENPLATZ_OBEN, 248), {
		{ text = "Marktplatz", ort = Vector3.zero },
		{ text = "Leuchtturm", ort = LEUCHTTURM_BASIS },
		{ text = "Fischmarkt", ort = FISCHMARKT_MITTE },
	}, hafen)

	-- Bänke mit Blick aufs Meer, Laternen an den Ecken und auf dem Steg
	for _, x in { -14, 14 } do
		local p = Vector3.new(x, HAFENPLATZ_OBEN, 255.8)
		bank(CFrame.lookAt(p, p + Vector3.zAxis), hafen)
	end
	laterne(Vector3.new(-28.6, HAFENPLATZ_OBEN, 255.8), hafen, true)
	laterne(Vector3.new(28.6, HAFENPLATZ_OBEN, 255.8), hafen, false)
	wimpelkette(
		Vector3.new(-28.6, HAFENPLATZ_OBEN + 8.8, 255.8),
		Vector3.new(28.6, HAFENPLATZ_OBEN + 8.8, 255.8),
		22,
		1.6,
		hafen
	)
	laterne(Vector3.new(7.2, STEG_OBEN, 272), hafen, true)
	laterne(Vector3.new(-7.2, STEG_OBEN, 292), hafen, false)
	laterne(Vector3.new(7.2, STEG_OBEN, 326), hafen, true)
	laterne(Vector3.new(-15, STEG_OBEN, 342.2), hafen, false)
	-- Rettungsring am Stegende
	zylinder(Vector3.new(-5, STEG_OBEN + 1.6, 344.2), 3.2, 0.4, { Name = "Ringpfosten", Color = FARBE.Weiss }, hafen)
	rettungsring(CFrame.new(-5, STEG_OBEN + 2.2, 343.7) * CFrame.Angles(0, math.pi, 0), 2.2, hafen)

	-- Boote und Bojen im Wasser (außerhalb der Strandstufen, Radius > 285). Am Westende des Querstegs
	-- bei z 300 liegt das Inselboot (Inselboot.luau), dort bleibt das Wasser frei.
	local boote = {
		{ Vector3.new(20, 0, 319), 6, Color3.fromRGB(116, 178, 236), "Wackel I" },
		{ Vector3.new(-19.5, 0, 318), -8, Color3.fromRGB(240, 128, 128), "Plumps" },
		{ Vector3.new(43.5, 0, 297), -10, Color3.fromRGB(160, 214, 170), "Perle" },
	}
	for _, b in boote do
		boot(CFrame.new(b[1]) * CFrame.Angles(0, math.rad(b[2]), 0), b[3], b[4], hafen)
	end
	local bojen = {
		{ Vector3.new(0, 0, 364), Color3.fromRGB(240, 96, 104) },
		{ Vector3.new(-30, 0, 362), Color3.fromRGB(255, 206, 90) },
		{ Vector3.new(31, 0, 360), Color3.fromRGB(240, 96, 104) },
		{ Vector3.new(-60, 0, 332), Color3.fromRGB(110, 190, 150) },
		{ Vector3.new(61, 0, 330), Color3.fromRGB(255, 206, 90) },
	}
	for _, b in bojen do
		boje(b[1], b[2], hafen)
	end

	hindernis(Vector3.new(0, 0, 246))
	hindernis(Vector3.new(-25, 0, 246))
	hindernis(Vector3.new(25, 0, 246))
end

----------------------------------------------------------------------
-- Angelsteg hinter dem Fischmarkt (Maße in Weltkarte.Angelsteg, Job in FischJob.luau)
----------------------------------------------------------------------
-- Wird erst nach der Natur gebaut: Was die Natur zufällig auf die Steg-Fläche gestellt hat (Palme,
-- Liegestuhl, Küstenfels), wird dort weggeräumt. So bleibt der Zufall der übrigen Natur unverändert.

local function baueAngelsteg(welt: Folder)
	local A = Weltkarte.Angelsteg
	local P = Weltkarte.angelstegPunkt
	local steg = modell("Angelsteg", welt)
	local holz = Color3.fromRGB(184, 140, 98)
	-- Lage auf dem Steg: lokal -Z (LookVector) zeigt hinaus aufs Meer, lokal X quer zum Steg
	local function lage(r: number, quer: number, y: number): CFrame
		return CFrame.lookAt(P(r, quer, y), P(r + 1, quer, y))
	end

	-- Rechteck der Steg-Fläche (für Natur und Gelände): r von .. bis, quer -halb .. halb
	local flaechen = {
		{ von = A.von, bis = A.bis, halb = A.breite / 2 },
		{ von = A.kopfVon, bis = A.kopfBis, halb = A.kopfBreite / 2 },
	}
	local function aufSteg(pos: Vector3, rand: number): boolean
		local w = math.rad(A.grad)
		local dx, dz = math.cos(w), math.sin(w)
		local r = pos.X * dx + pos.Z * dz
		local quer = -pos.X * dz + pos.Z * dx
		for _, f in flaechen do
			if r > f.von - rand and r < f.bis + rand and math.abs(quer) < f.halb + rand then
				return true
			end
		end
		return false
	end

	-- 1. Natur (Palmen, Strandmöbel) von der Fläche räumen
	local natur = welt:FindFirstChild("Natur")
	if natur then
		for _, ding in natur:GetDescendants() do
			if
				ding:IsA("BasePart")
				and ding.Parent
				and ding.Position.Y > A.oben - 3
				and aufSteg(ding.Position, 1.5)
			then
				-- ganzes Modell (Palme, Schirm) weg, nicht nur das eine Teil
				local ganz: Instance = ding
				while ganz.Parent and ganz.Parent ~= natur and ganz.Parent:IsA("Model") do
					ganz = ganz.Parent
				end
				ganz:Destroy()
			end
		end
	end
	-- Küstenfelsen (Gelände) über den Brettern wegräumen. Über dem Sand (bis r 262, Oberkante 8) erst ab 8,
	-- weiter draußen (Stufen 5,5 und 3, dann Wasser) schon ab 4. Zellen sind 4 Studs groß.
	local terrain = Workspace.Terrain
	local raeumen = {
		{ von = A.von - 2, bis = 264, halb = A.breite / 2 + 2, unten = 8 },
		{ von = 264, bis = A.bis, halb = A.breite / 2 + 2, unten = 4 },
		{ von = A.kopfVon, bis = A.kopfBis + 2, halb = A.kopfBreite / 2 + 2, unten = 4 },
	}
	for _, f in raeumen do
		terrain:FillBlock(
			lage((f.von + f.bis) / 2, 0, (f.unten + 20) / 2),
			Vector3.new(f.halb * 2, 20 - f.unten, f.bis - f.von),
			Enum.Material.Air
		)
	end

	-- 2. Bretter und Pfähle
	for _, f in flaechen do
		local laenge = f.bis - f.von
		teil({
			Name = "Steg",
			Size = Vector3.new(f.halb * 2, 1, laenge),
			CFrame = lage((f.von + f.bis) / 2, 0, A.oben - 0.5),
			Color = holz,
			Material = Enum.Material.WoodPlanks,
		}, steg)
	end
	local function pfahl(r: number, quer: number)
		local oben = A.oben - 0.4
		zylinder(P(r, quer, (MEERESGRUND + oben) / 2), oben - MEERESGRUND, 1.2, {
			Name = "Pfahl",
			Color = FARBE.HolzDunkel,
			Material = Enum.Material.Wood,
		}, steg)
	end
	for r = 266, A.bis - 2, 8 do
		pfahl(r, -A.breite / 2 + 0.6)
		pfahl(r, A.breite / 2 - 0.6)
	end
	for _, quer in { -A.kopfBreite / 2 + 0.6, A.kopfBreite / 2 - 0.6 } do
		pfahl(A.kopfVon + 0.6, quer)
		pfahl(A.kopfBis - 0.6, quer)
	end
	-- Pfosten mit Rettungsring an der Ecke und ein paar Poller
	zylinder(P(A.kopfBis - 0.6, 0, A.oben + 1.6), 3.2, 0.4, { Name = "Ringpfosten", Color = FARBE.Weiss }, steg)
	rettungsring(lage(A.kopfBis - 0.85, 0, A.oben + 2.2), 2.2, steg)
	poller(P(A.kopfVon + 0.8, -A.kopfBreite / 2 + 2.2, A.oben), steg)
	poller(P(A.kopfVon + 0.8, A.kopfBreite / 2 - 2.2, A.oben), steg)

	-- Schild am Anfang (steht neben dem Steg im Sand, damit es niemandem im Weg ist)
	zylinder(P(A.von + 1, -A.breite / 2 - 1.2, BODEN + 2), 4, 0.35, {
		Name = "Schildpfosten",
		Color = FARBE.HolzDunkel,
		Material = Enum.Material.Wood,
	}, steg)
	local schild = teil({
		Name = "Schild",
		Size = Vector3.new(4.6, 1.4, 0.25),
		CFrame = lage(A.von + 1, -A.breite / 2 - 1.2, BODEN + 4.2),
		Color = FARBE.Creme,
		CanCollide = false,
	}, steg)
	schrift(schild, "Angelsteg", FARBE.SchildBlau, Enum.NormalId.Back)
	schrift(schild, "Angelsteg", FARBE.SchildBlau, Enum.NormalId.Front)

	-- 3. Angelplätze: Eimer und eine Markierung auf den Brettern. Den Prompt hängt FischJob.luau an.
	for nr, platz in Weltkarte.angelplaetze() do
		local fleck = teil({
			Name = "Angelplatz",
			Size = Vector3.new(2.4, 0.1, 2.4),
			CFrame = CFrame.new(platz.stand + Vector3.new(0, 0.03, 0)),
			Color = Color3.fromRGB(96, 170, 226),
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
			CanQuery = false,
		}, steg)
		fleck:SetAttribute("Nr", nr)
		fleck:SetAttribute("Wurf", platz.wurf)
		markiere(fleck, "Angelplatz")
		-- Eimer daneben (Richtung Stegmitte)
		local zurMitte = (P((A.kopfVon + A.kopfBis) / 2, 0, A.oben) - platz.stand) * Vector3.new(1, 0, 1)
		local eimer = platz.stand + (if zurMitte.Magnitude > 0.1 then zurMitte.Unit * 1.9 else Vector3.zero)
		zylinder(eimer + Vector3.new(0, 0.6, 0), 1.2, 1.1, {
			Name = "Eimer",
			Color = Color3.fromRGB(240, 128, 128),
			CanCollide = false,
		}, steg)
		zylinder(eimer + Vector3.new(0, 1.15, 0), 0.12, 1.15, {
			Name = "Eimerrand",
			Color = FARBE.Weiss,
			CanCollide = false,
		}, steg)
	end
	return steg
end

----------------------------------------------------------------------
-- Wabbel-Werkstatt (Fähigkeiten-Laden) an der Hafenstraße
----------------------------------------------------------------------

local WERKSTATT_FARBE = Color3.fromRGB(176, 230, 212)
local WERKSTATT_ROSA = Color3.fromRGB(255, 148, 182)
local WERKSTATT_LILA = Color3.fromRGB(176, 140, 230)

-- Hantel entlang der lokalen X-Achse von cf. cf = Mitte der Stange.
local function hantel(cf: CFrame, laenge: number, d: number, farbe: Color3, parent)
	local m = modell("Hantel", parent)
	zylinderAchseX(cf, laenge, d * 0.22, { Name = "Stange", Color = FARBE.Metall, Material = Enum.Material.Metal }, m)
	for _, s in { -1, 1 } do
		zylinderAchseX(cf * CFrame.new(s * (laenge / 2 - d * 0.22), 0, 0), d * 0.3, d, {
			Name = "Gewicht",
			Color = farbe,
		}, m)
		zylinderAchseX(cf * CFrame.new(s * (laenge / 2 - d * 0.52), 0, 0), d * 0.22, d * 0.78, {
			Name = "Gewicht",
			Color = farbe:Lerp(FARBE.Weiss, 0.35),
		}, m)
	end
	return m
end

local function baueWerkstatt(welt: Folder): Part
	local laden = modell("WabbelWerkstatt", welt)
	local mitte = WERKSTATT_MITTE
	-- Vorderseite (lokales -Z) zeigt nach +X zur Hafenstraße; lokales +X zeigt nach Welt +Z
	local cf = CFrame.lookAt(mitte, mitte + Vector3.xAxis)
	local B, T, H = 20, 14, 11
	local boden = 0.9
	local front = -T / 2
	local fensterUnten, fensterOben = boden + 3.0, boden + 8.0

	-- Theke zuerst: der Laden funktioniert auch, falls bei der Deko etwas schiefgeht
	local theke = teil({
		Name = "Ladentheke",
		Size = Vector3.new(12.8, 0.6, 2.6),
		CFrame = cf * CFrame.new(0, fensterUnten + 0.3, front - 0.4),
		Color = FARBE.Holz,
		Material = Enum.Material.WoodPlanks,
	}, laden)
	schwebeSchild(theke, "Wabbel-Werkstatt\nFähigkeiten", 9.5, 160, 260, 70)

	sicher("Wabbel-Werkstatt", function()
		-- Vorplatz bis an den Gehweg
		-- lokales z = mitte.X - Welt-x; der Vorplatz reicht bis unter den Gehweg (x = -12)
		local vorplatzVon, vorplatzBis = front + 0.2, -(-12 - mitte.X) - 0.2
		local vorLaenge = vorplatzVon - vorplatzBis
		local vorCF = cf * CFrame.new(0, 0.37, (vorplatzVon + vorplatzBis) / 2)
		teil({
			Name = "Vorplatz",
			Size = Vector3.new(B + 1, 1, vorLaenge),
			CFrame = vorCF,
			Color = Color3.fromRGB(236, 222, 206),
			Material = Enum.Material.Cobblestone,
		}, laden)
		pflasterRechteck(vorCF, B + 1, vorLaenge)
		-- Farbige Kreise auf dem Vorplatz (Hüpfspiel)
		for i = 0, 2 do
			zylinder((cf * CFrame.new(-3 + i * 3, 0.92, -12.6)).Position, 0.06, 2.2, {
				Name = "Huepfkreis",
				Color = ({ WERKSTATT_ROSA, Color3.fromRGB(255, 214, 110), WERKSTATT_LILA })[i + 1],
				CanCollide = false,
				CastShadow = false,
			}, laden)
		end

		-- Gebäude: Hauptkörper hinten, Rahmen mit Verkaufsfenster vorne
		teil({
			Name = "Sockel",
			Size = Vector3.new(B + 0.8, 1.8, T + 0.8),
			CFrame = cf * CFrame.new(0, 0, 0),
			Color = FARBE.Stein,
			Material = Enum.Material.Cobblestone,
		}, laden)
		teil({
			Name = "Wand",
			Size = Vector3.new(B, H, T - 2),
			CFrame = cf * CFrame.new(0, boden + H / 2, 1),
			Color = WERKSTATT_FARBE,
		}, laden)
		local function rahmen(name: string, x0: number, x1: number, y0: number, y1: number, farbe: Color3)
			teil({
				Name = name,
				Size = Vector3.new(x1 - x0, y1 - y0, 2),
				CFrame = cf * CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, front + 1),
				Color = farbe,
			}, laden)
		end
		rahmen("Pfeiler", -B / 2, -6, boden, boden + H, WERKSTATT_FARBE)
		rahmen("Pfeiler", 6, B / 2, boden, boden + H, WERKSTATT_FARBE)
		rahmen("Sturz", -6, 6, fensterOben, boden + H, WERKSTATT_FARBE)
		rahmen("Bruestung", -6, 6, boden, fensterUnten, WERKSTATT_ROSA)
		-- Innenwand und Regale im Verkaufsfenster
		teil({
			Name = "Innenwand",
			Size = Vector3.new(12, fensterOben - fensterUnten, 0.1),
			CFrame = cf * CFrame.new(0, (fensterUnten + fensterOben) / 2, front + 1.95),
			Color = Color3.fromRGB(255, 236, 214),
			CanCollide = false,
		}, laden)
		local flaschenFarben =
			{ WERKSTATT_ROSA, Color3.fromRGB(120, 200, 255), Color3.fromRGB(255, 214, 110), WERKSTATT_LILA }
		for r, y in { boden + 5.2, boden + 7.0 } do
			teil({
				Name = "Regal",
				Size = Vector3.new(11.6, 0.25, 1.0),
				CFrame = cf * CFrame.new(0, y, front + 1.45),
				Color = FARBE.Holz,
				CanCollide = false,
			}, laden)
			for i = 0, 4 do
				local x = -4.6 + i * 2.3
				if (i + r) % 2 == 0 then
					local farbe = flaschenFarben[(i + r) % #flaschenFarben + 1]
					zylinder((cf * CFrame.new(x, y + 0.65, front + 1.45)).Position, 1.0, 0.7, {
						Name = "Trank",
						Color = farbe,
						Material = Enum.Material.Glass,
						Transparency = 0.15,
						CanCollide = false,
					}, laden)
					kugel((cf * CFrame.new(x, y + 1.25, front + 1.45)).Position, 0.36, {
						Name = "Korken",
						Color = FARBE.Holz,
						CanCollide = false,
					}, laden)
				else
					hantel(
						cf * CFrame.new(x, y + 0.42, front + 1.45),
						1.7,
						0.66,
						flaschenFarben[i % #flaschenFarben + 1],
						laden
					)
				end
			end
		end
		-- Thekenfront mit Streifen
		for i = 0, 3 do
			teil({
				Name = "Thekenstreifen",
				Size = Vector3.new(1.4, fensterUnten - boden - 0.3, 0.1),
				CFrame = cf * CFrame.new(-4.5 + i * 3, (boden + fensterUnten) / 2, front - 0.05),
				Color = FARBE.Weiss,
				CanCollide = false,
			}, laden)
		end

		-- Markise über dem Fenster
		local neigung = math.rad(22)
		local tiefe = 3.6
		local laenge = tiefe / math.cos(neigung)
		local yOben = fensterOben + 0.7
		for i = 0, 5 do
			teil({
				Name = "Markise",
				Size = Vector3.new(2.3, 0.25, laenge),
				CFrame = cf
					* CFrame.new(-5.75 + i * 2.3, yOben - tiefe / 2 * math.tan(neigung), front - tiefe / 2)
					* CFrame.Angles(-neigung, 0, 0),
				Color = if i % 2 == 0 then WERKSTATT_ROSA else FARBE.Weiss,
				Material = Enum.Material.Fabric,
				CanCollide = false,
			}, laden)
		end
		local yVorne = yOben - tiefe * math.tan(neigung)
		zylinderAchseX(cf * CFrame.new(0, yVorne, front - tiefe), 13.9, 0.45, {
			Name = "Markisenstange",
			Color = FARBE.Weiss,
			CanCollide = false,
		}, laden)
		for i = 0, 5 do
			kugel((cf * CFrame.new(-5.75 + i * 2.3, yVorne - 0.35, front - tiefe)).Position, 0.7, {
				Name = "Bommel",
				Color = if i % 2 == 0 then FARBE.Weiss else WERKSTATT_ROSA,
				CanCollide = false,
				CastShadow = false,
			}, laden)
		end

		-- Schild über der Markise
		local schild = teil({
			Name = "Schild",
			Size = Vector3.new(15, 1.9, 0.3),
			CFrame = cf * CFrame.new(0, boden + 10.0, front - 0.15),
			Color = WERKSTATT_LILA,
		}, laden)
		schrift(schild, "Wabbel-Werkstatt", FARBE.Weiss)

		-- Flachdach mit runder Kante
		teil({
			Name = "Dach",
			Size = Vector3.new(B + 1.2, 0.8, T + 1.2),
			CFrame = cf * CFrame.new(0, boden + H + 0.4, 0),
			Color = WERKSTATT_ROSA,
		}, laden)
		zylinderAchseX(cf * CFrame.new(0, boden + H + 0.8, front - 0.6), B + 1.2, 0.9, {
			Name = "Dachkante",
			Color = FARBE.Weiss,
		}, laden)
		-- Riesenhantel auf dem Dach
		for _, x in { -3.2, 3.2 } do
			teil({
				Name = "Hantelbock",
				Size = Vector3.new(0.8, 1.6, 1.6),
				CFrame = cf * CFrame.new(x, boden + H + 1.6, 1),
				Color = FARBE.Weiss,
			}, laden)
		end
		hantel(cf * CFrame.new(0, boden + H + 2.6, 1), 11, 3.6, WERKSTATT_LILA, laden)
		-- Sprungfeder auf dem rechten Pfeiler (lokales +X): Kern vom Dach bis in die Kugel, Windungen darum
		zylinder((cf * CFrame.new(7.7, boden + H + 0.8 + 2.1, -4)).Position, 4.2, 1.3, {
			Name = "Federkern",
			Color = FARBE.Metall,
			Material = Enum.Material.Metal,
		}, laden)
		for k = 0, 5 do
			zylinder((cf * CFrame.new(7.6 + (k % 2) * 0.25, boden + H + 1.1 + k * 0.62, -4)).Position, 0.32, 2.2, {
				Name = "Feder",
				Color = FARBE.Metall,
				Material = Enum.Material.Metal,
			}, laden)
		end
		kugel(
			(cf * CFrame.new(7.7, boden + H + 5.0, -4)).Position,
			1.8,
			{ Name = "Federkugel", Color = WERKSTATT_ROSA },
			laden
		)
		-- Blitz am linken Pfeiler: leuchtet nachts
		local blitzFarbe = Color3.fromRGB(255, 222, 92)
		for i, b in { { -8.4, 7.4, 20 }, { -7.6, 5.6, -30 }, { -8.2, 3.8, 20 } } do
			local blitz = teil({
				Name = "Blitz",
				Size = Vector3.new(0.9, 2.3, 0.25),
				CFrame = cf * CFrame.new(b[1], boden + b[2], front - 0.13) * CFrame.Angles(0, 0, math.rad(b[3])),
				Color = blitzFarbe,
				CanCollide = false,
				CastShadow = false,
			}, laden)
			nachtlicht(blitz, if i == 2 then 14 else nil, 1.0)
		end
		-- Wandlampe rechts
		local lampe = kugel((cf * CFrame.new(8, boden + 6.4, front - 0.5)).Position, 0.9, {
			Name = "Wandlampe",
			Color = FARBE.Lampe,
			CanCollide = false,
			CastShadow = false,
		}, laden)
		nachtlicht(lampe)
		-- Seitenfenster
		for _, s in { -1, 1 } do
			local seite = seitenRahmen(cf, s, B)
			fenster(
				laden,
				seite * CFrame.new(-1.5, boden + 5.4, 0),
				3.0,
				3.0,
				{ kreuz = true, laeden = WERKSTATT_LILA }
			)
		end

		-- Kraftmesser ("Hau den Glibb") links und Hantelständer rechts auf dem Vorplatz
		local km = cf * CFrame.new(-8.8, 0.9, -11.8)
		teil({
			Name = "Kraftmessersockel",
			Size = Vector3.new(2.4, 0.6, 2.4),
			CFrame = km * CFrame.new(0, 0.3, 0),
			Color = WERKSTATT_LILA,
		}, laden)
		teil({
			Name = "Kraftmesser",
			Size = Vector3.new(0.9, 9, 0.6),
			CFrame = km * CFrame.new(0, 5.1, 0.3),
			Color = FARBE.Weiss,
		}, laden)
		local skala = {
			WERKSTATT_ROSA,
			Color3.fromRGB(255, 170, 110),
			Color3.fromRGB(255, 214, 110),
			Color3.fromRGB(150, 220, 140),
			Color3.fromRGB(120, 200, 255),
		}
		for i, farbe in skala do
			teil({
				Name = "Skala",
				Size = Vector3.new(0.7, 1.4, 0.1),
				CFrame = km * CFrame.new(0, 1.6 + i * 1.55, -0.03),
				Color = farbe,
				CanCollide = false,
			}, laden)
		end
		kugel(
			(km * CFrame.new(0, 10.1, 0.3)).Position,
			1.4,
			{ Name = "Glocke", Color = FARBE.Gold, Material = Enum.Material.Metal },
			laden
		)
		teil({
			Name = "Schlagplatte",
			Size = Vector3.new(1.4, 0.3, 1.4),
			CFrame = km * CFrame.new(0, 0.75, -0.9),
			Color = Color3.fromRGB(240, 96, 104),
		}, laden)
		local hs = cf * CFrame.new(8.8, 0.9, -11.8)
		for _, x in { -1.6, 1.6 } do
			teil({
				Name = "Staenderfuss",
				Size = Vector3.new(0.4, 3.2, 1.6),
				CFrame = hs * CFrame.new(x, 1.6, 0),
				Color = FARBE.Metall,
			}, laden)
		end
		for i, y in { 1.2, 2.4, 3.4 } do
			hantel(hs * CFrame.new(0, y, 0), 3.8, 1.0 + (3 - i) * 0.25, flaschenFarben[i], laden)
		end
	end)

	hindernis(mitte)
	hindernis(Vector3.new(-15, 0, mitte.Z))
	return theke
end

----------------------------------------------------------------------
-- Autohaus (Platzhalter)
----------------------------------------------------------------------

local AUTOHAUS_WINKEL = 150
local AUTOHAUS_RADIUS = 192

-- Leitkegel. pos = Boden.
local function leitkegel(pos: Vector3, parent)
	local orange = Color3.fromRGB(255, 150, 90)
	teil({
		Name = "Kegelfuss",
		Size = Vector3.new(1.6, 0.25, 1.6),
		CFrame = CFrame.new(pos + Vector3.new(0, 0.125, 0)),
		Color = orange,
	}, parent)
	zylinder(pos + Vector3.new(0, 0.65, 0), 0.8, 1.2, { Name = "Kegel", Color = orange }, parent)
	zylinder(pos + Vector3.new(0, 1.35, 0), 0.6, 0.9, { Name = "Kegel", Color = FARBE.Weiss }, parent)
	zylinder(pos + Vector3.new(0, 1.9, 0), 0.5, 0.55, { Name = "Kegel", Color = orange }, parent)
end

local function baueAutohaus(welt: Folder)
	local m = modell("Autohaus", welt)
	local w = math.rad(AUTOHAUS_WINKEL)
	local pos = Vector3.new(math.cos(w) * AUTOHAUS_RADIUS, BODEN, math.sin(w) * AUTOHAUS_RADIUS)
	local cf = CFrame.lookAt(pos, Vector3.new(0, BODEN, 0))
	local blau = Color3.fromRGB(110, 170, 230)

	teil({
		Name = "Boden",
		Size = Vector3.new(30, 1, 22),
		CFrame = cf * CFrame.new(0, -0.1, 0),
		Color = Color3.fromRGB(226, 224, 234),
		Material = Enum.Material.Concrete,
	}, m)
	pflasterRechteck(cf, 30, 22)
	local wegVon, wegBis = -11, -(AUTOHAUS_RADIUS - GEHWEG_AUSSEN[2]) - 0.3
	teil({
		Name = "Zufahrt",
		Size = Vector3.new(8, 1, wegVon - wegBis),
		CFrame = cf * CFrame.new(0, -0.12, (wegVon + wegBis) / 2),
		Color = Color3.fromRGB(206, 204, 214),
		Material = Enum.Material.Concrete,
	}, m)
	pflasterRechteck(cf * CFrame.new(0, 0, (wegVon + wegBis) / 2), 8, wegVon - wegBis)
	-- Parkplatz-Striche
	for _, x in { -10.5, -3.5, 3.5, 10.5 } do
		strich(cf * CFrame.new(x, 0.42, 4.5), Vector3.new(0.35, 0.05, 9), m)
	end

	-- Eingangsschild auf zwei Pfosten
	for _, x in { -11.5, 11.5 } do
		zylinder(
			(cf * CFrame.new(x, 0.4 + 6, -9.5)).Position,
			12,
			0.8,
			{ Name = "Schildpfosten", Color = FARBE.Weiss },
			m
		)
		kugel((cf * CFrame.new(x, 12.8, -9.5)).Position, 1.3, { Name = "Pfostenkugel", Color = blau }, m)
	end
	local schild = teil({
		Name = "Schild",
		Size = Vector3.new(22.6, 3.6, 0.5), -- reicht in beide Pfosten (x = ±11,5)
		CFrame = cf * CFrame.new(0, 10.6, -9.5),
		Color = blau,
	}, m)
	schrift(schild, "AUTOHAUS - bald", FARBE.Weiss, Enum.NormalId.Front)
	schrift(schild, "AUTOHAUS - bald", FARBE.Weiss, Enum.NormalId.Back)
	schwebeSchild(schild, "Autohaus\nbald geöffnet", 4.5, 140, 220, 60)

	-- Absperrungen links und rechts der Einfahrt
	for _, s in { -1, 1 } do
		local x = s * 9.5
		for _, dx in { -3, 3 } do
			teil({
				Name = "Absperrpfosten",
				Size = Vector3.new(0.35, 2.4, 0.35),
				CFrame = cf * CFrame.new(x + dx, 0.4 + 1.2, -10.4),
				Color = FARBE.Metall,
			}, m)
		end
		for k = 0, 3 do
			teil({
				Name = "Absperrbrett",
				Size = Vector3.new(1.5, 0.7, 0.15),
				CFrame = cf * CFrame.new(x - 2.25 + k * 1.5, 0.4 + 1.9, -10.6),
				Color = if k % 2 == 0 then Color3.fromRGB(240, 96, 104) else FARBE.Weiss,
				CanCollide = false,
			}, m)
		end
	end
	for _, p in { { -4.5, -8 }, { 4.5, -8 }, { -13, 9 }, { 13.6, -8.4 } } do
		leitkegel(cf.Position + cf:VectorToWorldSpace(Vector3.new(p[1], 0.4, p[2])), m)
	end

	-- Auto unter einer Plane (Vorfreude!)
	local plane = Color3.fromRGB(150, 196, 236)
	local auto = cf * CFrame.new(0, 0.4, 4.5)
	for _, x in { -2.7, 2.7 } do
		for _, z in { -3.3, 3.3 } do
			zylinderAchseX(
				auto * CFrame.new(x, 1.0, z),
				0.9,
				2.0,
				{ Name = "Rad", Color = Color3.fromRGB(70, 72, 86) },
				m
			)
		end
	end
	teil({
		Name = "Plane",
		Size = Vector3.new(6.0, 1.9, 10),
		CFrame = auto * CFrame.new(0, 1.85, 0),
		Color = plane,
		Material = Enum.Material.Fabric,
	}, m)
	teil({
		Name = "Plane",
		Size = Vector3.new(5.2, 1.5, 5.6),
		CFrame = auto * CFrame.new(0, 3.5, 0.6),
		Color = plane,
		Material = Enum.Material.Fabric,
	}, m)
	local schleife = teil({
		Name = "Schleife",
		Size = Vector3.new(6.2, 0.4, 0.5),
		CFrame = auto * CFrame.new(0, 2.9, -3.4),
		Color = Color3.fromRGB(240, 96, 104),
		CanCollide = false,
	}, m)
	kugel((schleife.CFrame * CFrame.new(0, 0.5, 0)).Position, 1.0, {
		Name = "Schleife",
		Color = Color3.fromRGB(240, 96, 104),
		CanCollide = false,
	}, m)

	-- Reifenstapel und Baucontainer
	for k = 0, 2 do
		local p = cf.Position + cf:VectorToWorldSpace(Vector3.new(10.5, 0.4 + 0.45 + k * 0.9, 6))
		zylinder(p, 0.9, 2.6, { Name = "Reifen", Color = Color3.fromRGB(70, 72, 86) }, m)
		zylinder(p, 0.95, 1.2, { Name = "Felge", Color = FARBE.SteinHell, CanCollide = false }, m)
	end
	teil({
		Name = "Baucontainer",
		Size = Vector3.new(4.5, 4.5, 8),
		CFrame = cf * CFrame.new(11.5, 0.4 + 2.25, -2),
		Color = Color3.fromRGB(255, 226, 140),
	}, m)
	local glas = teil({
		Name = "Fenster",
		Size = Vector3.new(0.15, 1.6, 3),
		CFrame = cf * CFrame.new(11.5 - 2.3, 0.4 + 2.8, -2),
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
		CanCollide = false,
	}, m)
	fensterLicht(glas)
	laterne(cf.Position + cf:VectorToWorldSpace(Vector3.new(-14, 0.4, -10)), m, true)

	hindernis(pos)
	hindernis((cf * CFrame.new(0, 0, (wegVon + wegBis) / 2)).Position)
end

----------------------------------------------------------------------
-- Ausfahrten zum Festland (die Straßen baut Strassen.luau) und Wegpunkte
----------------------------------------------------------------------

-- Die Natur pflanzt nichts auf die Ausfahrten
local function ausfahrtHindernisse()
	for _, grad in AUSFAHRT_WINKEL do
		local w = math.rad(grad)
		-- Fahrbahn und Gehwege (bis ±15) von Strassen.luau, vom Ring-Gehweg bis zum Strand: kein Gras darunter
		local richtung = Vector3.new(math.cos(w), 0, math.sin(w))
		local von, bis = GEHWEG_AUSSEN[1], 262
		pflasterRechteck(CFrame.lookAt(richtung * ((von + bis) / 2), richtung * bis), 30, bis - von)
		for r = 160, 290, 10 do
			hindernis(Vector3.new(math.cos(w) * r, 0, math.sin(w) * r))
		end
	end
end

-- Punkt auf dem Marktplatz (Ring zwischen Bänken und Rand)
local function platzPunkt(grad: number, radius: number?): Vector3
	local w = math.rad(grad)
	local r = radius or 26.5
	return Vector3.new(math.cos(w) * r, 0, math.sin(w) * r)
end

-- Rundweg für die Bewohner. Die Strecke von jedem Punkt zum nächsten (und vom letzten zum ersten)
-- führt nur über Gehwege, Plätze und Straßenübergänge.
local function berechneWegpunkte(): { Vector3 }
	local g = GERADE_BREITE / 2 + 0.9 -- 9,9: Mitte des Gehwegs, mit Abstand zu den Laternen
	local liste: { Vector3 } = {}
	local function p(x: number, z: number)
		table.insert(liste, Vector3.new(x, 0, z))
	end
	local function punkt(v: Vector3)
		table.insert(liste, v)
	end
	-- Post: Punkt im lokalen System der Post (x quer, z zur Platzmitte negativ)
	local postW = math.rad(POST_WINKEL)
	local postPos = Vector3.new(math.cos(postW) * POST_RADIUS, 0, math.sin(postW) * POST_RADIUS)
	local postCF = CFrame.lookAt(postPos, Vector3.zero)
	local function post(x: number, z: number)
		local v = (postCF * CFrame.new(x, 0, z)).Position
		p(v.X, v.Z)
	end

	-- Hafenstraße hin (Ostseite), Hafenplatz, zurück (Westseite) mit Abstecher zur Werkstatt
	punkt(platzPunkt(60))
	for _, z in { 34, 70, 105, 135, 165, 200, 234, 247 } do
		p(g, z)
	end
	p(16, 250)
	p(0, 252.5)
	p(-16, 250)
	for _, z in { 247, 234, 200, 165, 135, 104 } do
		p(-g, z)
	end
	p(WERKSTATT_MITTE.X + 12.4, WERKSTATT_MITTE.Z) -- vor der Ladentheke
	p(-g, 77)
	p(-g, 34)
	punkt(platzPunkt(120))
	punkt(platzPunkt(150))
	-- Weststraße hin und zurück
	for _, x in { -34, -70, -105, -135 } do
		p(x, g)
	end
	for _, x in { -135, -105, -70, -34 } do
		p(x, -g)
	end
	-- Abstecher zur Post über den Postweg
	punkt(platzPunkt(210))
	post(1.2, -(POST_RADIUS - 36))
	post(1.2, -(POST_RADIUS - 52))
	post(-12, -19)
	post(12, -19)
	post(-1.2, -(POST_RADIUS - 52))
	post(-1.2, -(POST_RADIUS - 36))
	punkt(platzPunkt(240))
	-- Nordstraße (-Z)
	for _, z in { -34, -70, -105, -135 } do
		p(-g, z)
	end
	for _, z in { -135, -105, -70, -34 } do
		p(g, z)
	end
	punkt(platzPunkt(300))
	punkt(platzPunkt(330))
	-- Oststraße (+X)
	for _, x in { 34, 70, 105, 135 } do
		p(x, -g)
	end
	for _, x in { 135, 105, 70, 34 } do
		p(x, g)
	end
	punkt(platzPunkt(30))

	local ergebnis = {}
	for _, v in liste do
		table.insert(ergebnis, Vector3.new(v.X, BODEN + 0.5, v.Z))
	end
	return ergebnis
end

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------

export type Welt = {
	Ordner: Folder,
	Briefkaesten: { Part },
	Postschalter: Part,
	Ladentheke: Part,
	Wegpunkte: { Vector3 },
}

function WorldBuilder.bauen(): Welt
	-- Standard-Baseplate und Spawn aus der Vorlage entfernen
	for _, name in { "Baseplate", "SpawnLocation" } do
		local alt = Workspace:FindFirstChild(name)
		if alt then
			alt:Destroy()
		end
	end
	local altWelt = Workspace:FindFirstChild("Welt")
	if altWelt then
		altWelt:Destroy()
	end
	table.clear(hindernisse)
	table.clear(pflasterFormen)

	local welt = Instance.new("Folder")
	welt.Name = "Welt"
	welt.Parent = Workspace

	sicher("Gelaende", baueGelaende)
	sicher("Strassen", function()
		baueStrassen(welt)
	end)
	sicher("Marktplatz", function()
		bauePlatz(welt)
	end)
	-- Häuser, Post und Laden werden für die Jobs gebraucht und deshalb nicht abgefangen
	local briefkaesten = baueHaeuser(welt)
	local schalter = bauePost(welt)
	local theke = baueWerkstatt(welt)
	sicher("Fischmarkt", function()
		baueFischmarkt(welt)
	end)
	sicher("Leuchtturm", function()
		baueLeuchtturm(welt)
	end)
	sicher("Hafen", function()
		baueHafen(welt)
	end)
	sicher("Autohaus", function()
		baueAutohaus(welt)
	end)
	ausfahrtHindernisse()
	sicher("Gras unter dem Pflaster", entferneGrasUnterPflaster)

	-- Bäume, Büsche, Blumen, Felsen und Strand
	local naturModul = script.Parent:FindFirstChild("Natur")
	if naturModul and naturModul:IsA("ModuleScript") then
		local ok, Natur = pcall(require, naturModul)
		if ok and type(Natur) == "table" and type(Natur.bauen) == "function" then
			sicher("Natur", function()
				Natur.bauen(welt, hindernisse, BODEN)
			end)
		else
			warn("[WorldBuilder] Natur konnte nicht geladen werden: " .. tostring(Natur))
		end
	else
		warn("[WorldBuilder] Modul Natur fehlt, die Insel bleibt ohne Bäume")
	end
	-- Erst nach der Natur: der Steg räumt seine Fläche selbst frei (siehe baueAngelsteg)
	sicher("Angelsteg", function()
		baueAngelsteg(welt)
	end)
	-- Erst nach Natur und Angelsteg: auch ihre Sandwege, Hügel und Küstenfelsen sind mit FillBlock/FillBall gebaut
	sicher("Gelände angleichen", function()
		stadtGelaendeAngleichen()
	end)
	stadtBodenMessen()

	return {
		Ordner = welt,
		Briefkaesten = briefkaesten,
		Postschalter = schalter,
		Ladentheke = theke,
		Wegpunkte = berechneWegpunkte(),
	}
end

return WorldBuilder
