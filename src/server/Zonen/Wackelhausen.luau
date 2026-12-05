-- Wackelhausen: der Vorort nördlich der Hafenstadt (Zone x 160..520, z -720..-420, Boden auf Höhe 14).
--
-- Hier stehen zweistöckige Pastell-Häuser mit Veranden, weiße Lattenzäune, Hecken, Einfahrten,
-- Gärten mit Bäumen und Spielsachen, ein Spielplatz und der "Kiosk Wackelhausen".
-- Die Straßen selbst (Ahornweg, Lindenweg, Birkenweg, Kastanienweg) baut Strassen.luau.
-- Alle Positionen kommen aus dem gemeinsamen Bauplan Weltkarte.luau.
--
-- So ist der Code aufgebaut:
--   1. Grundwerte und Farben
--   2. Kleine Bau-Helfer (Teil, Keil, Kugel, Zylinder, Dreieck, Schilder)
--   3. Hausteile (Fenster, Tür, Dächer, Schornstein, Veranda)
--   4. Die vier Haustypen
--   5. Grundstück (Zäune, Hecken, Einfahrt, Weg, Briefkasten, Bäume, Beete)
--   6. Gartendeko (Schaukel, Trampolin, Hundehütte, ...)
--   7. Kiosk und Spielplatz
--   8. Plan der Grundstücke und Prüfung gegen die Straßen
--   9. Parkplätze am Straßenrand
--  10. bauen()
--
-- Lokale Koordinaten eines Grundstücks: Ursprung = Mitte der Vorderkante (zur Straße) auf Höhe 14,
-- lokales -Z zeigt zur Straße, +Z ins Grundstück hinein, X quer dazu.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local GeleeLaterne = require(ReplicatedStorage.Shared.GeleeLaterne)

local Wackelhausen = {}

----------------------------------------------------------------------
-- 1. Grundwerte und Farben
----------------------------------------------------------------------

local BODEN = 14 -- ebener Boden der Zone (Straßenoberkante 14, Gehweg 14,35)
local SAAT = 20260 -- fester Startwert: jedes Mal entsteht derselbe Ort
local MAX_LICHTER = 8 -- PointLights in der ganzen Zone
local STRASSEN_ABSTAND = 15 -- Fahrbahn (9) + Gehweg (6) ab Straßenmitte: hier darf nichts stehen

-- Hausfarben: Pastell-Palette aus Config, falls vorhanden (sonst eigene)
local HAUS_FARBEN = {
	Color3.fromRGB(255, 183, 178), -- Lachs
	Color3.fromRGB(255, 218, 158), -- Aprikose
	Color3.fromRGB(181, 234, 215), -- Mint
	Color3.fromRGB(199, 206, 234), -- Flieder
	Color3.fromRGB(255, 241, 168), -- Vanille
	Color3.fromRGB(178, 221, 247), -- Himmelblau
	Color3.fromRGB(226, 194, 255), -- Lavendel
	Color3.fromRGB(204, 238, 170), -- Pistazie
}
do
	local ok, Config = pcall(function()
		return require(ReplicatedStorage.Shared.Config)
	end)
	if ok and type(Config) == "table" and type(Config.HausFarben) == "table" and #Config.HausFarben >= 4 then
		HAUS_FARBEN = Config.HausFarben
	end
end

-- Dachfarben: kräftige Bonbonfarben (Stil "Bonbon-Hafen")
local DACH_FARBEN = {
	Color3.fromRGB(255, 111, 142), -- Himbeere
	Color3.fromRGB(90, 142, 234), -- Blaubeere
	Color3.fromRGB(63, 191, 149), -- Minze
	Color3.fromRGB(155, 107, 255), -- Traube
	Color3.fromRGB(242, 169, 59), -- Karamell
	Color3.fromRGB(255, 138, 74), -- Orange
}

local TUER_FARBEN = {
	Color3.fromRGB(86, 136, 200),
	Color3.fromRGB(204, 92, 104),
	Color3.fromRGB(96, 168, 140),
	Color3.fromRGB(150, 110, 192),
	Color3.fromRGB(226, 146, 72),
	Color3.fromRGB(236, 120, 160),
}

local LADEN_FARBEN = {
	Color3.fromRGB(116, 174, 222),
	Color3.fromRGB(240, 142, 152),
	Color3.fromRGB(140, 202, 160),
	Color3.fromRGB(250, 202, 112),
	Color3.fromRGB(190, 160, 230),
	Color3.fromRGB(110, 190, 196),
}

local BLUETEN = {
	Color3.fromRGB(255, 150, 182),
	Color3.fromRGB(255, 226, 110),
	Color3.fromRGB(250, 250, 255),
	Color3.fromRGB(200, 162, 255),
	Color3.fromRGB(255, 172, 120),
	Color3.fromRGB(255, 120, 140),
}

local FARBE = {
	Weiss = Color3.fromRGB(250, 248, 242),
	Creme = Color3.fromRGB(255, 244, 224),
	Holz = Color3.fromRGB(176, 130, 88),
	HolzHell = Color3.fromRGB(214, 172, 124),
	HolzDunkel = Color3.fromRGB(112, 84, 62),
	Beton = Color3.fromRGB(214, 210, 204),
	BetonHell = Color3.fromRGB(230, 226, 220),
	Stein = Color3.fromRGB(196, 188, 182),
	Sockel = Color3.fromRGB(176, 168, 164),
	Ziegel = Color3.fromRGB(196, 120, 104),
	Glas = Color3.fromRGB(184, 222, 242),
	Lampe = Color3.fromRGB(255, 226, 150),
	Metall = Color3.fromRGB(96, 102, 124),
	MetallHell = Color3.fromRGB(196, 202, 214),
	Laub = Color3.fromRGB(128, 198, 112),
	LaubHell = Color3.fromRGB(160, 214, 120),
	LaubDunkel = Color3.fromRGB(96, 168, 104),
	Hecke = Color3.fromRGB(84, 150, 92),
	HeckeHell = Color3.fromRGB(104, 170, 100),
	Stamm = Color3.fromRGB(140, 100, 72),
	Erde = Color3.fromRGB(122, 92, 70),
	Sand = Color3.fromRGB(240, 222, 170),
	Wasser = Color3.fromRGB(120, 200, 240),
	Glibb = Color3.fromRGB(90, 170, 255),
	Schwarz = Color3.fromRGB(40, 40, 52),
	Gold = Color3.fromRGB(240, 198, 96),
}

-- Fahrzeugarten für die Einfahrten (baut später der Integrator mit Fahrzeugmodelle)
local AUTO_ARTEN = { "Kleinwagen", "Kombi", "Pickup" }

----------------------------------------------------------------------
-- 2. Kleine Bau-Helfer
----------------------------------------------------------------------

-- Zähler (werden in bauen() zurückgesetzt)
local zaehler = { teile = 0, lichter = 0 }

local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- Zylinder stehen sonst liegend (Achse = X)
local QUER_Z = CFrame.Angles(0, math.rad(90), 0) -- Zylinderachse entlang Z

local function hell(c: Color3, t: number): Color3
	return c:Lerp(Color3.new(1, 1, 1), t)
end

local function dunkel(c: Color3, t: number): Color3
	return c:Lerp(Color3.new(0, 0, 0), t)
end

local function markiere(inst: Instance, tag: string)
	pcall(function()
		CollectionService:AddTag(inst, tag)
	end)
end

-- Setzt die Eigenschaften in sicherer Reihenfolge: Form, Größe, Lage, dann der Rest.
local function eigenschaften(p: BasePart, props)
	if props.Shape then
		(p :: any).Shape = props.Shape
	end
	if props.Size then
		p.Size = props.Size
	end
	if props.CFrame then
		p.CFrame = props.CFrame
	end
	for k, v in props do
		if k ~= "Shape" and k ~= "Size" and k ~= "CFrame" then
			(p :: any)[k] = v
		end
	end
	-- Kleine Dekoteile: kein Schatten, nicht anfassbar (spart Rechenzeit)
	local s = p.Size
	if p.CanCollide == false then
		p.CanTouch = false
		if s.X < 2 and s.Y < 2 and s.Z < 2 then
			p.CanQuery = false
		end
	end
	if s.X < 1 and s.Y < 1 and s.Z < 1 then
		p.CastShadow = false
	end
end

local function teil(props, parent: Instance): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	eigenschaften(p, props)
	p.Parent = parent
	zaehler.teile += 1
	return p
end

-- Keil (WedgePart): volle Höhe an der lokalen +Z-Seite, die Schräge zeigt nach -Z und oben
local function keil(props, parent: Instance): WedgePart
	local p = Instance.new("WedgePart")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	eigenschaften(p, props)
	p.Parent = parent
	zaehler.teile += 1
	return p
end

-- Dekoteil: ohne Kollision
local function deko(props, parent: Instance): Part
	if props.CanCollide == nil then
		props.CanCollide = false
	end
	return teil(props, parent)
end

-- Zylinder mit beliebiger Lage: die Achse ist die lokale X-Achse von cf
local function zylinderX(cf: CFrame, laenge: number, durchmesser: number, props, parent: Instance): Part
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(laenge, durchmesser, durchmesser)
	props.CFrame = cf
	return teil(props, parent)
end

-- Stehender Zylinder, pos = Mittelpunkt
local function saeule(pos: Vector3, hoehe: number, durchmesser: number, props, parent: Instance): Part
	return zylinderX(CFrame.new(pos) * AUFRECHT, hoehe, durchmesser, props, parent)
end

local function kugel(pos: Vector3, durchmesser: number, props, parent: Instance): Part
	props.Shape = Enum.PartType.Ball
	props.Size = Vector3.new(durchmesser, durchmesser, durchmesser)
	props.CFrame = CFrame.new(pos)
	return teil(props, parent)
end

-- Gerader Balken von a nach b (Block, quadratischer Querschnitt d)
local function balken(a: Vector3, b: Vector3, d: number, props, parent: Instance): Part?
	local laenge = (b - a).Magnitude
	if laenge < 0.05 then
		return nil
	end
	-- senkrechte Balken brauchen einen anderen Oben-Vektor (sonst ist lookAt nicht eindeutig)
	local richtung = (b - a) / laenge
	local oben = if math.abs(richtung.Y) > 0.98 then Vector3.new(1, 0, 0) else Vector3.new(0, 1, 0)
	props.Size = Vector3.new(d, d, laenge)
	props.CFrame = CFrame.lookAt((a + b) / 2, b, oben)
	return teil(props, parent)
end

-- Dreieck aus zwei Keilen (für Walmdächer). Die Fläche a-b-c ist die Außenseite, die Platte
-- (Dicke dicke) liegt auf der Seite gegen "aussen" (Vektor, der nach außen zeigt).
local function dreieck(a: Vector3, b: Vector3, c: Vector3, dicke: number, aussen: Vector3, props, parent: Instance)
	-- längste Kante finden: P liegt gegenüber, Q-S ist die längste Kante
	local ab, bc, ca = (b - a).Magnitude, (c - b).Magnitude, (a - c).Magnitude
	local p, q, s = c, a, b
	if bc >= ab and bc >= ca then
		p, q, s = a, b, c
	elseif ca >= ab and ca >= bc then
		p, q, s = b, c, a
	end
	local qs = s - q
	local laenge = qs.Magnitude
	if laenge < 0.05 then
		return
	end
	local t = math.clamp((p - q):Dot(qs) / (laenge * laenge), 0, 1)
	local h = q + qs * t -- Fußpunkt des Lotes von P auf Q-S
	local hoehe = (p - h).Magnitude
	if hoehe < 0.05 then
		return
	end
	local normal = (b - a):Cross(c - a)
	if normal.Magnitude < 1e-6 then
		return
	end
	normal = normal.Unit
	if normal:Dot(aussen) < 0 then
		normal = -normal
	end
	local y = (p - h).Unit
	for _, f in { q, s } do
		local laengeF = (f - h).Magnitude
		if laengeF > 0.05 then
			local z = (h - f).Unit
			local x = y:Cross(z)
			local mitte = (p + f) / 2 - normal * (dicke / 2)
			local kopie = table.clone(props)
			kopie.Size = Vector3.new(dicke, hoehe, laengeF)
			kopie.CFrame = CFrame.fromMatrix(mitte, x, y, z)
			keil(kopie, parent)
		end
	end
end

local function modell(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function ordnerNeu(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- Lampenkopf, der nachts leuchtet (Atmosphaere schaltet Neon und Lichter). Licht nur, solange
-- das Budget reicht.
local function nachtlicht(p: BasePart, mitLicht: boolean?, reichweite: number?)
	markiere(p, "Nachtlicht")
	if mitLicht and zaehler.lichter < MAX_LICHTER then
		zaehler.lichter += 1
		local licht = Instance.new("PointLight")
		licht.Range = math.min(reichweite or 18, 40)
		licht.Brightness = 1.2
		licht.Color = Color3.fromRGB(255, 214, 150)
		licht.Shadows = false
		licht.Enabled = false -- tagsüber aus
		licht.Parent = p
	end
end

-- Fensterscheibe, die nachts warm leuchtet. Die Tagesfarbe steht im Attribut TagFarbe.
local function fensterLicht(p: BasePart)
	p:SetAttribute("TagFarbe", p.Color)
	markiere(p, "Fensterlicht")
end

-- Schrift auf einer Seite eines Teils (Standard: Vorderseite = lokales -Z)
local function schrift(p: BasePart, text: string, farbe: Color3, seite: Enum.NormalId?, schriftart: Enum.Font?)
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
	label.Font = schriftart or Enum.Font.FredokaOne
	label.TextColor3 = farbe
	label.Parent = gui
	gui.Parent = p
	return gui
end

-- Schild, das über einem Teil schwebt (z. B. "Nr. 101" über dem Briefkasten)
local function schwebeSchild(adornee: BasePart, text: string, hoehe: number, maxDistanz: number)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Schild"
	gui.Size = UDim2.fromOffset(200, 46)
	gui.StudsOffset = Vector3.new(0, hoehe, 0)
	gui.MaxDistance = maxDistanz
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

-- Bodenhöhe an einer Weltposition (Gelände aus dem Bauplan)
local function bodenWelt(x: number, z: number): number
	local ok, h = pcall(Weltkarte.hoehe, x, z)
	if ok and type(h) == "number" then
		return h
	end
	return BODEN
end

-- Bodenhöhe relativ zu einem Grundstücks-Rahmen (lokale x, z) als lokales y
local function bodenLokal(cf: CFrame, x: number, z: number): number
	local p = cf * Vector3.new(x, 0, z)
	return bodenWelt(p.X, p.Z) - cf.Y
end

local function waehle(rng: Random, liste)
	return liste[rng:NextInteger(1, #liste)]
end

----------------------------------------------------------------------
-- 3. Hausteile
----------------------------------------------------------------------

-- Rahmen an einer Hauswand. hcf = Hausmitte am Boden (Front zeigt nach lokal -Z).
-- seite: "vorne", "hinten", "links" (-X), "rechts" (+X); x = waagrecht auf der Wand (von außen
-- gesehen nach rechts), y = Höhe. Ergebnis zeigt mit -Z aus der Wand heraus.
local function wandRahmen(hcf: CFrame, B: number, T: number, seite: string, x: number, y: number): CFrame
	if seite == "vorne" then
		return hcf * CFrame.new(x, y, -T / 2)
	elseif seite == "hinten" then
		return hcf * CFrame.new(-x, y, T / 2) * CFrame.Angles(0, math.pi, 0)
	elseif seite == "links" then
		return hcf * CFrame.new(-B / 2, y, -x) * CFrame.Angles(0, math.pi / 2, 0)
	end
	return hcf * CFrame.new(B / 2, y, x) * CFrame.Angles(0, -math.pi / 2, 0)
end

-- Fenster mit weißem Rahmen, Sprossenkreuz, Fensterläden und Blumenkasten (je nach stil).
-- cf: Mitte der Öffnung auf der Wandoberfläche, -Z zeigt nach außen.
local function fenster(parent: Instance, cf: CFrame, b: number, h: number, stil)
	deko({
		Name = "Fensterrahmen",
		Size = Vector3.new(b + 0.6, h + 0.6, 0.3),
		CFrame = cf * CFrame.new(0, 0, -0.05),
		Color = FARBE.Weiss,
	}, parent)
	local scheibe = deko({
		Name = "Fenster",
		Size = Vector3.new(b, h, 0.2),
		CFrame = cf * CFrame.new(0, 0, -0.18),
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
		Reflectance = 0.15,
	}, parent)
	fensterLicht(scheibe)
	if stil.kreuz ~= false then
		deko({
			Name = "Sprosse",
			Size = Vector3.new(0.18, h, 0.12),
			CFrame = cf * CFrame.new(0, 0, -0.32),
			Color = FARBE.Weiss,
		}, parent)
		deko({
			Name = "Sprosse",
			Size = Vector3.new(b, 0.18, 0.12),
			CFrame = cf * CFrame.new(0, h * 0.1, -0.32),
			Color = FARBE.Weiss,
		}, parent)
	end
	if stil.laeden then
		local lb = b * 0.48 + 0.1
		for _, s in { -1, 1 } do
			deko({
				Name = "Fensterladen",
				Size = Vector3.new(lb, h + 0.4, 0.16),
				CFrame = cf * CFrame.new(s * (b / 2 + 0.35 + lb / 2), 0, -0.08),
				Color = stil.laeden,
				Material = Enum.Material.WoodPlanks,
			}, parent)
		end
	end
	if stil.blumen then
		deko({
			Name = "Blumenkasten",
			Size = Vector3.new(b + 0.4, 0.6, 0.7),
			CFrame = cf * CFrame.new(0, -h / 2 - 0.55, -0.5),
			Color = stil.kasten or FARBE.Weiss,
			Material = Enum.Material.WoodPlanks,
		}, parent)
		local anzahl = math.max(2, math.floor(b / 1.1))
		for i = 1, anzahl do
			local x = -b / 2 + 0.35 + (b - 0.7) * (i - 1) / (anzahl - 1)
			kugel((cf * CFrame.new(x, -h / 2 - 0.12, -0.52)).Position, 0.6, {
				Name = "Bluete",
				Color = BLUETEN[((stil.nr or 0) + i) % #BLUETEN + 1],
				CanCollide = false,
			}, parent)
		end
	elseif stil.bank ~= false then
		deko({
			Name = "Fensterbank",
			Size = Vector3.new(b + 0.8, 0.2, 0.5),
			CFrame = cf * CFrame.new(0, -h / 2 - 0.35, -0.25),
			Color = FARBE.Weiss,
		}, parent)
	end
	return scheibe
end

-- Rundes Fenster (Bullauge, z. B. im Giebel oder Turm)
local function rundFenster(parent: Instance, cf: CFrame, d: number)
	zylinderX(cf * CFrame.new(0, 0, -0.05) * QUER_Z, 0.3, d + 0.6, {
		Name = "Fensterrahmen",
		Color = FARBE.Weiss,
		CanCollide = false,
	}, parent)
	local scheibe = zylinderX(cf * CFrame.new(0, 0, -0.18) * QUER_Z, 0.3, d, {
		Name = "Fenster",
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
		Reflectance = 0.15,
		CanCollide = false,
	}, parent)
	fensterLicht(scheibe)
	return scheibe
end

-- Haustür mit Rahmen, Glaseinsatz, Knauf, Vordach, Türlampe und Hausnummer.
-- cf: Mitte der Türunterkante auf der Wandoberfläche (Höhe = Fußboden), -Z nach außen.
local function haustuer(parent: Instance, cf: CFrame, o)
	local farbe = o.farbe
	deko({
		Name = "Tuerrahmen",
		Size = Vector3.new(4.6, 7.8, 0.3),
		CFrame = cf * CFrame.new(0, 3.9, -0.05),
		Color = FARBE.Weiss,
	}, parent)
	local tuer = teil({
		Name = "Haustuer",
		Size = Vector3.new(3.6, 7, 0.3),
		CFrame = cf * CFrame.new(0, 3.5, -0.2),
		Color = farbe,
	}, parent)
	tuer.CanCollide = true
	local glas = deko({
		Name = "Fenster",
		Size = Vector3.new(2, 1.6, 0.12),
		CFrame = cf * CFrame.new(0, 5.4, -0.38),
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
	}, parent)
	fensterLicht(glas)
	deko({
		Name = "Fuellung",
		Size = Vector3.new(2.2, 2.4, 0.1),
		CFrame = cf * CFrame.new(0, 2.2, -0.38),
		Color = hell(farbe, 0.25),
	}, parent)
	kugel((cf * CFrame.new(1.25, 3.4, -0.45)).Position, 0.38, { Name = "Knauf", Color = FARBE.Gold }, parent)
	-- Vordach: ein Keil, der zur Straße hin abfällt
	if o.vordach ~= false then
		-- gestreift wie eine Markise: 5 Bahnen abwechselnd Dachfarbe und Weiß
		for k = 1, 5 do
			keil({
				Name = "Vordach",
				Size = Vector3.new(1.12, 1, 2.6),
				CFrame = cf * CFrame.new(-2.24 + (k - 1) * 1.12, 8.3, -1.3),
				Color = if k % 2 == 1 then o.dach or DACH_FARBEN[1] else FARBE.Weiss,
				CanCollide = false,
			}, parent)
		end
		for _, s in { -1, 1 } do
			deko({
				Name = "Konsole",
				Size = Vector3.new(0.3, 0.9, 1.6),
				CFrame = cf * CFrame.new(s * 2.5, 7.5, -0.8),
				Color = FARBE.Weiss,
			}, parent)
		end
	end
	-- Türlampe: Halter + leuchtender Kopf
	local lx = (o.lampeSeite or 1) * 3.1
	deko({
		Name = "Lampenhalter",
		Size = Vector3.new(0.3, 0.3, 0.6),
		CFrame = cf * CFrame.new(lx, 5.6, -0.3),
		Color = FARBE.Metall,
	}, parent)
	local kopf = deko({
		Name = "Tuerlampe",
		Size = Vector3.new(0.7, 1, 0.7),
		CFrame = cf * CFrame.new(lx, 5.3, -0.75),
		Color = FARBE.Lampe,
	}, parent)
	nachtlicht(kopf, o.licht, 16)
	-- Hausnummer (liegt an der Wand an; o.nummerX verschiebt sie, wenn neben der Tür kein Platz ist)
	if o.nr then
		local schild = deko({
			Name = "Hausnummer",
			Size = Vector3.new(1.6, 1, 0.26),
			CFrame = cf * CFrame.new(o.nummerX or -(o.lampeSeite or 1) * 3.2, 5.4, -0.01),
			Color = FARBE.Weiss,
		}, parent)
		schrift(schild, tostring(o.nr), Color3.fromRGB(60, 80, 130))
	end
	return tuer
end

-- Treppe aus n Stufen von Bodenhöhe 0 bis hoehe. cf: Mitte der obersten Stufen-Hinterkante,
-- die Treppe läuft nach lokal -Z hinunter.
local function treppe(parent: Instance, cf: CFrame, breite: number, hoehe: number, n: number, farbe: Color3)
	for i = 1, n do
		local oben = hoehe * (n - i + 1) / (n + 1)
		local tiefe = 1.1
		teil({
			Name = "Stufe",
			Size = Vector3.new(breite, oben + 1, tiefe),
			CFrame = cf * CFrame.new(0, oben - (oben + 1) / 2, -(i - 0.5) * tiefe),
			Color = farbe,
			Material = Enum.Material.Concrete,
		}, parent)
	end
end

-- Satteldach. cf: Mitte der Wandoberkante, der First läuft entlang lokal X.
-- o: laenge (entlang First), tiefe (quer), neigung (rad), ue (Traufe), ueG (Giebel), wand, dach,
--    ohneRinne. Liefert die Firsthöhe über cf.
local function satteldach(parent: Instance, cf: CFrame, o): number
	local p = o.neigung
	local halb = o.tiefe / 2
	local ue = o.ue or 1
	local ueG = o.ueG or 1
	local hG = halb * math.tan(p)
	local dicke = o.dicke or 0.6
	-- Giebeldreiecke in Wandfarbe (zwei Keile ergeben das ganze Dreieck)
	keil({
		Name = "Giebel",
		Size = Vector3.new(o.laenge, hG, halb),
		CFrame = cf * CFrame.new(0, hG / 2, -halb / 2),
		Color = o.wand,
	}, parent)
	keil({
		Name = "Giebel",
		Size = Vector3.new(o.laenge, hG, halb),
		CFrame = cf * CFrame.new(0, hG / 2, halb / 2) * CFrame.Angles(0, math.pi, 0),
		Color = o.wand,
	}, parent)
	-- Dachflächen
	local laengeSchraeg = (halb + ue) / math.cos(p) + dicke * math.tan(p) * 0.5
	local yM = (hG - ue * math.tan(p)) / 2 + math.cos(p) * dicke / 2
	local zM = -(halb + ue) / 2 - math.sin(p) * dicke / 2
	for _, dreh in { 0, math.pi } do
		teil({
			Name = "Dachflaeche",
			Size = Vector3.new(o.laenge + 2 * ueG, dicke, laengeSchraeg),
			CFrame = cf * CFrame.Angles(0, dreh, 0) * CFrame.new(0, yM, zM) * CFrame.Angles(-p, 0, 0),
			Color = o.dach,
			Material = o.material or Enum.Material.SmoothPlastic,
		}, parent)
	end
	-- Firstkappe
	zylinderX(cf * CFrame.new(0, hG + dicke * 0.75, 0), o.laenge + 2 * ueG + 0.2, dicke * 1.8, {
		Name = "First",
		Color = dunkel(o.dach, 0.12),
	}, parent)
	-- Dachrinnen an beiden Traufen
	if not o.ohneRinne then
		for _, s in { -1, 1 } do
			zylinderX(
				cf * CFrame.new(0, -ue * math.tan(p) - 0.15, s * (halb + ue + 0.15)),
				o.laenge + 2 * ueG,
				0.55,
				{ Name = "Dachrinne", Color = FARBE.Weiss, CanCollide = false },
				parent
			)
		end
	end
	return hG
end

-- Walmdach aus Dreiecken (alle vier Seiten geneigt). cf: Mitte der Wandoberkante.
-- o: laenge (X), tiefe (Z), neigung, ue, dach. Der First läuft entlang der längeren Seite.
local function walmdach(parent: Instance, cf: CFrame, o): number
	local rahmen = cf
	local L, T = o.laenge, o.tiefe
	if T > L then
		rahmen = cf * CFrame.Angles(0, math.pi / 2, 0)
		L, T = T, L
	end
	local p = o.neigung
	local ue = o.ue or 1
	local w, d = L / 2 + ue, T / 2 + ue
	local yE = -ue * math.tan(p)
	local yR = yE + d * math.tan(p)
	local r = w - d
	local function P(x, y, z)
		return rahmen * Vector3.new(x, y, z)
	end
	local vl, vr = P(-w, yE, -d), P(w, yE, -d)
	local hl, hr = P(-w, yE, d), P(w, yE, d)
	local fl, fr = P(-r, yR, 0), P(r, yR, 0)
	local innen = P(0, yE, 0)
	local props = { Name = "Dachflaeche", Color = o.dach, Material = o.material or Enum.Material.SmoothPlastic }
	local function flaeche(a, b, c)
		local mitte = (a + b + c) / 3
		dreieck(a, b, c, 0.6, mitte - innen, props, parent)
	end
	flaeche(vl, vr, fr)
	if r > 0.05 then
		flaeche(vl, fr, fl)
		flaeche(hr, hl, fl)
		flaeche(hr, fl, fr)
	else
		flaeche(hr, hl, fl)
	end
	flaeche(hl, vl, fl)
	flaeche(vr, hr, fr)
	-- Unterseite der Traufe (schließt das Dach von unten)
	teil({
		Name = "Traufkasten",
		Size = Vector3.new(2 * w - 0.4, 0.3, 2 * d - 0.4),
		CFrame = rahmen * CFrame.new(0, yE - 0.1, 0),
		Color = FARBE.Weiss,
		CanCollide = false,
	}, parent)
	if r > 0.05 then
		zylinderX(rahmen * CFrame.new(0, yR + 0.25, 0), 2 * r + 0.6, 0.9, {
			Name = "First",
			Color = dunkel(o.dach, 0.12),
		}, parent)
	end
	for _, s in { -1, 1 } do
		zylinderX(rahmen * CFrame.new(0, yE - 0.2, s * (d + 0.1)), 2 * w, 0.55, {
			Name = "Dachrinne",
			Color = FARBE.Weiss,
			CanCollide = false,
		}, parent)
	end
	return yR
end

-- Schornstein aus Ziegeln mit heller Abdeckung. cf: Hausmitte am Boden.
local function schornstein(parent: Instance, cf: CFrame, x: number, z: number, yUnten: number, yOben: number)
	local h = yOben - yUnten
	teil({
		Name = "Schornstein",
		Size = Vector3.new(2.2, h, 2.2),
		CFrame = cf * CFrame.new(x, yUnten + h / 2, z),
		Color = FARBE.Ziegel,
		Material = Enum.Material.Brick,
	}, parent)
	deko({
		Name = "Schornsteinkappe",
		Size = Vector3.new(2.7, 0.5, 2.7),
		CFrame = cf * CFrame.new(x, yOben + 0.25, z),
		Color = FARBE.BetonHell,
	}, parent)
end

-- Höhen eines Hauses (über dem Boden)
local FUSS = 1.5 -- Fußboden Erdgeschoss
local EG = 8 -- Höhe Erdgeschoss
local OG = 7 -- Höhe Obergeschoss
local SPALT = 0.12 -- so weit stehen die breiteren Wandbretter vor

-- Hauskörper: Sockel, Wände aus waagrechten Brettern (abwechselnd etwas breiter = Holzoptik),
-- Gurtband zwischen den Geschossen, weiße Eckleisten und Traufbrett.
local function hausKoerper(haus: Instance, hcf: CFrame, B: number, T: number, H: number, farbe: Color3, o)
	o = o or {}
	teil({
		Name = "Sockel",
		Size = Vector3.new(B + 0.8, FUSS + 2, T + 0.8),
		CFrame = hcf * CFrame.new(0, (FUSS - 2) / 2, 0),
		Color = o.sockel or FARBE.Sockel,
		Material = o.sockelMaterial or Enum.Material.Concrete,
	}, haus)
	local n = math.max(3, math.floor(H / 1.9 + 0.5))
	local hs = H / n
	local unten = 0
	if o.ziegelEG then
		-- Erdgeschoss aus Ziegeln, nur das Obergeschoss mit Brettern
		teil({
			Name = "Wand",
			Size = Vector3.new(B + 2 * SPALT, EG, T + 2 * SPALT),
			CFrame = hcf * CFrame.new(0, FUSS + EG / 2, 0),
			Color = o.ziegelFarbe or FARBE.Ziegel,
			Material = Enum.Material.Brick,
		}, haus)
		unten = EG
		n = math.max(2, math.floor((H - EG) / 1.9 + 0.5))
		hs = (H - EG) / n
	end
	for i = 1, n do
		local breit = (i % 2 == 0) and 2 * SPALT or 0
		teil({
			Name = "Wand",
			Size = Vector3.new(B + breit, hs, T + breit),
			CFrame = hcf * CFrame.new(0, FUSS + unten + (i - 0.5) * hs, 0),
			Color = if i % 2 == 0 then farbe else dunkel(farbe, 0.05),
		}, haus)
	end
	if H > EG + 1 then
		deko({
			Name = "Gurtband",
			Size = Vector3.new(B + 0.6, 0.45, T + 0.6),
			CFrame = hcf * CFrame.new(0, FUSS + EG, 0),
			Color = FARBE.Weiss,
		}, haus)
	end
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			deko({
				Name = "Eckleiste",
				Size = Vector3.new(0.6, H, 0.6),
				CFrame = hcf * CFrame.new(sx * (B / 2 + 0.06), FUSS + H / 2, sz * (T / 2 + 0.06)),
				Color = FARBE.Weiss,
			}, haus)
		end
	end
	deko({
		Name = "Traufbrett",
		Size = Vector3.new(B + 0.5, 0.6, T + 0.5),
		CFrame = hcf * CFrame.new(0, FUSS + H - 0.3, 0),
		Color = FARBE.Weiss,
	}, haus)
end

-- Fenster an einer Hauswand (berücksichtigt die vorstehenden Bretter)
local function wandFenster(
	haus: Instance,
	hcf: CFrame,
	B: number,
	T: number,
	seite: string,
	x: number,
	y: number,
	b: number,
	h: number,
	stil
)
	-- im Obergeschoss ohne Fensterbank (spart Teile)
	if y > FUSS + EG and stil.bank == nil and not stil.blumen then
		stil = table.clone(stil)
		stil.bank = false
	end
	return fenster(haus, wandRahmen(hcf, B + 2 * SPALT, T + 2 * SPALT, seite, x, y), b, h, stil)
end

-- Gaube (Dachfenster) auf der vorderen Fläche eines Satteldachs mit First entlang X.
-- yW: Wandoberkante über hcf, T: Haustiefe.
local function gaube(haus: Instance, hcf: CFrame, x: number, yW: number, T: number, farbe: Color3, dach: Color3)
	local zVorn = -T / 2 + 1.2
	local tiefe = 6.5
	local zMitte = zVorn + tiefe / 2
	teil({
		Name = "Gaube",
		Size = Vector3.new(5, 4.4, tiefe),
		CFrame = hcf * CFrame.new(x, yW + 0.6 + 2.2, zMitte),
		Color = farbe,
	}, haus)
	for _, s in { -1, 1 } do
		deko({
			Name = "Eckleiste",
			Size = Vector3.new(0.4, 4.4, 0.4),
			CFrame = hcf * CFrame.new(x + s * 2.45, yW + 2.8, zVorn - 0.05),
			Color = FARBE.Weiss,
		}, haus)
	end
	-- hoch genug, damit der Rahmen nicht in der Dachfläche davor steckt (auch bei 48° Neigung)
	fenster(haus, hcf * CFrame.new(x, yW + 3.65, zVorn), 2.6, 2, { kreuz = true, bank = false })
	satteldach(haus, hcf * CFrame.new(x, yW + 5, zMitte) * CFrame.Angles(0, math.pi / 2, 0), {
		laenge = tiefe,
		tiefe = 5,
		neigung = math.rad(40),
		ue = 0.45,
		ueG = 0.4,
		wand = farbe,
		dach = dach,
		dicke = 0.4,
		ohneRinne = true,
	})
end

-- Geländer zwischen zwei Pfosten (a, b im Hausrahmen, Höhe = Fußboden der Veranda)
local function gelaender(parent: Instance, hcf: CFrame, a: Vector3, b: Vector3, farbe: Color3)
	local laenge = (b - a).Magnitude
	if laenge < 0.8 then
		return
	end
	local wa, wb = hcf * a, hcf * b
	balken(wa + Vector3.new(0, 3, 0), wb + Vector3.new(0, 3, 0), 0.35, {
		Name = "Handlauf",
		Color = farbe,
		CanCollide = true,
	}, parent)
	balken(wa + Vector3.new(0, 0.5, 0), wb + Vector3.new(0, 0.5, 0), 0.25, {
		Name = "Fussleiste",
		Color = farbe,
		CanCollide = false,
	}, parent)
	local anzahl = math.floor(laenge / 1.8)
	for i = 1, anzahl do
		local t = i / (anzahl + 1)
		local p = wa:Lerp(wb, t)
		deko({
			Name = "Sprosse",
			Size = Vector3.new(0.22, 2.4, 0.22),
			CFrame = CFrame.new(p + Vector3.new(0, 1.75, 0)),
			Color = farbe,
		}, parent)
	end
end

-- Hängende Schaukelbank unter dem Verandadach. cf: Mitte der Sitzfläche am Boden der Veranda,
-- Blick nach -Z (Lehne hinten). hoch = Abstand bis zur Decke.
local function schaukelbank(parent: Instance, cf: CFrame, hoch: number, farbe: Color3)
	deko({
		Name = "Sitz",
		Size = Vector3.new(3.8, 0.3, 1.4),
		CFrame = cf * CFrame.new(0, 1.7, 0),
		Color = farbe,
		Material = Enum.Material.WoodPlanks,
	}, parent)
	deko({
		Name = "Lehne",
		Size = Vector3.new(3.8, 1.4, 0.25),
		CFrame = cf * CFrame.new(0, 2.5, 0.65) * CFrame.Angles(math.rad(-12), 0, 0),
		Color = farbe,
		Material = Enum.Material.WoodPlanks,
	}, parent)
	deko({
		Name = "Kissen",
		Size = Vector3.new(1.2, 0.8, 0.4),
		CFrame = cf * CFrame.new(-1, 2.2, 0.35) * CFrame.Angles(math.rad(-15), 0, 0),
		Color = waehle(Random.new(math.floor(cf.X * 7 + cf.Z)), BLUETEN),
		Material = Enum.Material.Fabric,
	}, parent)
	for _, s in { -1, 1 } do
		local unten = (cf * CFrame.new(s * 1.8, 1.8, 0)).Position
		local oben = (cf * CFrame.new(s * 1.8, hoch, 0)).Position
		balken(unten, oben, 0.12, { Name = "Kette", Color = FARBE.Metall, CanCollide = false }, parent)
	end
end

-- Veranda vor dem Haus, auf Wunsch um eine Ecke herum (o.wrap = -1 links, 1 rechts, 0 keine).
-- o: B, T, tiefe, wrapLaenge, treppeX, dach, holz, trim, schaukel (bool)
local function veranda(haus: Instance, hcf: CFrame, o)
	local B, T, t = o.B, o.T, o.tiefe
	local trim = o.trim or FARBE.Weiss
	local xa = -B / 2 - (if o.wrap == -1 then t else 0)
	local xb = B / 2 + (if o.wrap == 1 then t else 0)
	local zf = -T / 2 - t -- Vorderkante
	local streifen = { { x0 = xa, x1 = xb, z0 = zf, z1 = -T / 2 } }
	if o.wrap ~= 0 then
		local s = o.wrap
		local x0 = if s == 1 then B / 2 else -B / 2 - t
		table.insert(streifen, { x0 = x0, x1 = x0 + t, z0 = -T / 2, z1 = -T / 2 + o.wrapLaenge })
	end
	local yDach = FUSS + EG - 0.2
	for i, st in streifen do
		local sx, sz = st.x1 - st.x0, st.z1 - st.z0
		local mitte = Vector3.new((st.x0 + st.x1) / 2, 0, (st.z0 + st.z1) / 2)
		teil({
			Name = "Verandasockel",
			Size = Vector3.new(sx - 0.2, FUSS + 0.7, sz - (if i == 1 then 0.2 else 0)),
			CFrame = hcf * CFrame.new(mitte.X, (FUSS - 0.3 - 1) / 2, mitte.Z),
			Color = trim,
		}, haus)
		teil({
			Name = "Verandaboden",
			Size = Vector3.new(sx, 0.3, sz),
			CFrame = hcf * CFrame.new(mitte.X, FUSS - 0.15, mitte.Z),
			Color = o.holz or FARBE.HolzHell,
			Material = Enum.Material.WoodPlanks,
		}, haus)
		-- Dach: leicht nach außen geneigt
		local neig = if i == 1
			then CFrame.Angles(math.rad(-6), 0, 0)
			else CFrame.Angles(0, 0, math.rad(if o.wrap == 1 then -6 else 6))
		teil({
			Name = "Verandadach",
			Size = Vector3.new(sx + (if i == 1 then 1 else 0.8), 0.5, sz + (if i == 1 then 0.8 else 0)),
			CFrame = hcf * CFrame.new(mitte.X, yDach + 0.6, mitte.Z) * neig,
			Color = o.dach,
		}, haus)
	end
	-- Pfosten entlang der Außenkanten
	local pfosten = {}
	local function pfostenAn(x: number, z: number)
		for _, p in pfosten do
			if math.abs(p.X - x) < 0.5 and math.abs(p.Z - z) < 0.5 then
				return
			end
		end
		table.insert(pfosten, Vector3.new(x, FUSS, z))
		deko({
			Name = "Verandapfosten",
			Size = Vector3.new(0.7, yDach - FUSS, 0.7),
			CFrame = hcf * CFrame.new(x, (FUSS + yDach) / 2, z),
			Color = trim,
			CanCollide = true,
		}, haus)
	end
	local zp = zf + 0.4
	local tx = o.treppeX
	local xl, xr = xa + 0.4, xb - 0.4
	local frontX = { xl, xr, tx - 2.4, tx + 2.4 }
	local schritte = math.ceil((xr - xl) / 7)
	for i = 1, schritte - 1 do
		local x = xl + (xr - xl) * i / schritte
		if math.abs(x - tx) > 4 then
			table.insert(frontX, x)
		end
	end
	table.sort(frontX)
	for _, x in frontX do
		pfostenAn(x, zp)
	end
	-- Balken über den vorderen Pfosten
	deko({
		Name = "Verandabalken",
		Size = Vector3.new(xb - xa, 0.7, 0.7),
		CFrame = hcf * CFrame.new((xa + xb) / 2, yDach - 0.1, zp),
		Color = trim,
	}, haus)
	-- Geländer vorne (Lücke bei der Treppe)
	for i = 1, #frontX - 1 do
		local a, b = frontX[i], frontX[i + 1]
		if not (a >= tx - 2.5 and b <= tx + 2.5) then
			gelaender(haus, hcf, Vector3.new(a, FUSS, zp), Vector3.new(b, FUSS, zp), trim)
		end
	end
	-- Seitenkanten
	local wrapSeite = o.wrap
	for _, s in { -1, 1 } do
		local xKante = if s == -1 then xl else xr
		if s == wrapSeite then
			local zEnde = -T / 2 + o.wrapLaenge - 0.4
			local zs = { zp, (zp + zEnde) / 2, zEnde }
			for _, z in zs do
				pfostenAn(xKante, z)
			end
			deko({
				Name = "Verandabalken",
				Size = Vector3.new(0.7, 0.7, zEnde - zp),
				CFrame = hcf * CFrame.new(xKante, yDach - 0.1, (zp + zEnde) / 2),
				Color = trim,
			}, haus)
			for i = 1, #zs - 1 do
				gelaender(haus, hcf, Vector3.new(xKante, FUSS, zs[i]), Vector3.new(xKante, FUSS, zs[i + 1]), trim)
			end
			local xWand = s * B / 2
			gelaender(haus, hcf, Vector3.new(xKante, FUSS, zEnde), Vector3.new(xWand, FUSS, zEnde), trim)
		else
			gelaender(haus, hcf, Vector3.new(xKante, FUSS, zp), Vector3.new(xKante, FUSS, -T / 2), trim)
		end
	end
	-- Treppe zur Veranda
	treppe(haus, hcf * CFrame.new(tx, 0, zf), 4.2, FUSS, 3, FARBE.BetonHell)
	-- Schaukelbank am anderen Ende
	if o.schaukel then
		local sx = if tx > (xa + xb) / 2 then xa + 3 else xb - 3
		-- Ketten reichen bis ins Verandadach (dessen Unterkante liegt etwa 0,4 über yDach)
		schaukelbank(haus, hcf * CFrame.new(sx, FUSS, zf + t / 2 + 0.3), yDach - FUSS + 0.55, o.holz or FARBE.HolzHell)
	end
end

----------------------------------------------------------------------
-- 4. Die vier Haustypen
----------------------------------------------------------------------
-- Jeder Typ baut im Hausrahmen hcf (Hausmitte am Boden, Front nach -Z). o.s = Seite der Einfahrt
-- (+1 = lokal +X, -1 = lokal -X). Rückgabe: tuerX (Mitte der Treppe) und vorne (z der untersten Stufe).
-- links/rechts in der Typ-Tabelle: Platzbedarf zur Seite ohne bzw. mit Einfahrt.

-- Seitenfenster und Rückfenster, die bei allen Typen gleich sind
-- rechtsHinten: das rechte Erdgeschoss-Fenster in die hintere Hälfte (vorne steht dort ein Turm)
local function seitenFenster(
	haus: Instance,
	hcf: CFrame,
	B: number,
	T: number,
	zweiStock: boolean,
	rechtsHinten: boolean?
)
	local stil = { kreuz = true }
	for _, seite in { "links", "rechts" } do
		local x = if seite == "rechts" and rechtsHinten then T / 5 else -T / 5
		wandFenster(haus, hcf, B, T, seite, x, FUSS + 4, 2.6, 3.2, stil)
		if zweiStock then
			wandFenster(haus, hcf, B, T, seite, T / 5, FUSS + EG + 3.4, 2.6, 3, stil)
		end
	end
	wandFenster(haus, hcf, B, T, "hinten", -B / 4, FUSS + 4, 3.2, 3.2, stil)
	if zweiStock then
		wandFenster(haus, hcf, B, T, "hinten", B / 4, FUSS + EG + 3.4, 2.8, 3, stil)
	end
end

local Typen = {}

-- Typ 1: zweistöckiges Haus mit umlaufender Veranda, Satteldach und Schaukelbank
Typen.Verandahaus = {
	T = 18,
	links = 16.5,
	rechts = 10.5,
	bauen = function(haus: Instance, hcf: CFrame, o)
		local s = o.s
		local B, T, H = 21, 18, EG + OG
		hausKoerper(haus, hcf, B, T, H, o.farbe)
		local tx = s * 4
		veranda(haus, hcf, {
			B = B,
			T = T,
			tiefe = 6,
			wrap = -s,
			wrapLaenge = 10,
			treppeX = tx,
			dach = o.dach,
			schaukel = true,
		})
		-- Lampe und Hausnummer rechts der Tür (zur Hausecke hin), die zwei Fenster mit Läden links
		-- davon, so dass sich Läden, Türrahmen und Eckleisten nicht berühren
		haustuer(haus, wandRahmen(hcf, B + 2 * SPALT, T + 2 * SPALT, "vorne", tx, FUSS), {
			farbe = o.tuer,
			vordach = false,
			lampeSeite = s,
			nummerX = s * 4.7,
			licht = o.licht,
			nr = o.nr,
		})
		local laden = { kreuz = true, laeden = o.laeden }
		wandFenster(haus, hcf, B, T, "vorne", -s * 1.6, FUSS + 4, 2.4, 3.6, laden)
		wandFenster(haus, hcf, B, T, "vorne", -s * 7.3, FUSS + 4, 2.4, 3.6, laden)
		for i, x in { -6.8, 0, 6.8 } do
			wandFenster(haus, hcf, B, T, "vorne", x, FUSS + EG + 3.4, 2.8, 3.2, {
				kreuz = true,
				laeden = o.laeden,
				blumen = i ~= 2,
				nr = o.nr + i,
			})
		end
		seitenFenster(haus, hcf, B, T, true)
		local yW = FUSS + H
		local first = satteldach(haus, hcf * CFrame.new(0, yW, 0), {
			laenge = B,
			tiefe = T,
			neigung = math.rad(36),
			ue = 1.3,
			ueG = 1,
			wand = o.farbe,
			dach = o.dach,
		})
		-- Rundfenster in beiden Giebeln
		for _, seite in { "links", "rechts" } do
			rundFenster(haus, wandRahmen(hcf, B, T, seite, 0, yW + first * 0.4), 2.4)
		end
		schornstein(haus, hcf, -s * 6, 3, yW, yW + first + 2.5)
		return { tuerX = tx, vorne = -T / 2 - 6 - 3.3 }
	end,
}

-- Typ 2: Haus mit Walmdach und Erker (dreiseitiger Vorbau mit Fenstern)
Typen.Walmdachhaus = {
	T = 18,
	links = 11,
	rechts = 11,
	bauen = function(haus: Instance, hcf: CFrame, o)
		local s = o.s
		local B, T, H = 22, 18, EG + OG
		hausKoerper(haus, hcf, B, T, H, o.farbe, { ziegelEG = o.variante == 2 })
		-- Erker
		local ex = -s * 5
		local eb, et, eh = 8, 2.6, 6.4
		local ecf = hcf * CFrame.new(ex, 0, -T / 2 - et / 2)
		teil({
			Name = "Erker",
			Size = Vector3.new(eb, eh + FUSS + 1, et),
			CFrame = ecf * CFrame.new(0, (eh + FUSS - 1) / 2, 0),
			Color = o.farbe,
		}, haus)
		deko({
			Name = "Erkersockel",
			Size = Vector3.new(eb + 0.4, 1.4, et + 0.4),
			CFrame = ecf * CFrame.new(0, 0.5, 0),
			Color = FARBE.Weiss,
		}, haus)
		fenster(haus, ecf * CFrame.new(0, FUSS + 3, -et / 2), 5, 3.6, { kreuz = true, blumen = true, nr = o.nr })
		for _, sx in { -1, 1 } do
			fenster(
				haus,
				ecf * CFrame.new(sx * eb / 2, FUSS + 3, 0) * CFrame.Angles(0, -sx * math.pi / 2, 0),
				1.3,
				3.6,
				{ kreuz = false }
			)
		end
		keil({
			Name = "Erkerdach",
			Size = Vector3.new(eb + 0.8, 1.6, et + 0.8),
			CFrame = ecf * CFrame.new(0, FUSS + eh + 0.8, -0.4),
			Color = o.dach,
		}, haus)
		-- Tür mit Podest und Stufen
		local tx = s * 5.5
		teil({
			Name = "Podest",
			Size = Vector3.new(5.6, FUSS + 1, 2.8),
			CFrame = hcf * CFrame.new(tx, (FUSS - 1) / 2, -T / 2 - 1.4),
			Color = FARBE.BetonHell,
			Material = Enum.Material.Concrete,
		}, haus)
		treppe(haus, hcf * CFrame.new(tx, 0, -T / 2 - 2.8), 4, FUSS, 3, FARBE.BetonHell)
		haustuer(haus, wandRahmen(hcf, B + 2 * SPALT, T + 2 * SPALT, "vorne", tx, FUSS), {
			farbe = o.tuer,
			dach = o.dach,
			lampeSeite = s,
			licht = o.licht,
			nr = o.nr,
		})
		for _, sx in { -1, 1 } do
			saeule((hcf * CFrame.new(tx + sx * 2.4, FUSS + 0.4, -T / 2 - 2.5)).Position, 0.8, 0.9, {
				Name = "Blumentopf",
				Color = FARBE.Ziegel,
			}, haus)
			kugel((hcf * CFrame.new(tx + sx * 2.4, FUSS + 1.35, -T / 2 - 2.5)).Position, 1.3, {
				Name = "Buchskugel",
				Color = FARBE.HeckeHell,
				CanCollide = false,
			}, haus)
		end
		for i, x in { -7, 0, 7 } do
			wandFenster(haus, hcf, B, T, "vorne", x, FUSS + EG + 3.4, 2.8, 3.2, {
				kreuz = true,
				laeden = o.laeden,
				blumen = i == 2,
				nr = o.nr + i,
			})
		end
		seitenFenster(haus, hcf, B, T, true)
		local yW = FUSS + H
		local first = walmdach(haus, hcf * CFrame.new(0, yW, 0), {
			laenge = B,
			tiefe = T,
			neigung = math.rad(30),
			ue = 1.1,
			dach = o.dach,
		})
		schornstein(haus, hcf, s * 5, 2.5, yW, yW + first + 2)
		return { tuerX = tx, vorne = -T / 2 - 2.8 - 3.3 }
	end,
}

-- Typ 3: Haus mit angebauter Garage (Giebel zur Straße) und Gaube im Dach
Typen.Garagenhaus = {
	T = 18,
	links = 11,
	rechts = 21.5,
	garage = true,
	bauen = function(haus: Instance, hcf: CFrame, o)
		local s = o.s
		local B, T, H = 20, 18, EG + OG
		hausKoerper(haus, hcf, B, T, H, o.farbe)
		-- Garage
		local gb, gt, gh = 10.6, 16, 8.5
		local gx = s * (B / 2 + gb / 2)
		local gz = -T / 2 + gt / 2
		local gcf = hcf * CFrame.new(gx, 0, gz)
		local gFarbe = hell(o.farbe, 0.15)
		teil({
			Name = "Garage",
			Size = Vector3.new(gb, gh + 2, gt),
			CFrame = gcf * CFrame.new(0, gh / 2 - 1, 0),
			Color = gFarbe,
		}, haus)
		local tor = teil({
			Name = "Garagentor",
			Size = Vector3.new(8, 6.6, 0.3),
			CFrame = gcf * CFrame.new(0, 3.5, -gt / 2 - 0.1),
			Color = FARBE.Weiss,
		}, haus)
		tor.CanCollide = true
		for i = 1, 4 do
			deko({
				Name = "Torleiste",
				Size = Vector3.new(7.6, 0.16, 0.12),
				CFrame = gcf * CFrame.new(0, 0.2 + i * 1.32, -gt / 2 - 0.3),
				Color = FARBE.MetallHell,
			}, haus)
		end
		deko({
			Name = "Torrahmen",
			Size = Vector3.new(8.8, 7.2, 0.2),
			CFrame = gcf * CFrame.new(0, 3.6, -gt / 2 - 0.02),
			Color = dunkel(gFarbe, 0.12),
		}, haus)
		local lampe = deko({
			Name = "Garagenlampe",
			Size = Vector3.new(0.8, 0.8, 0.6),
			CFrame = gcf * CFrame.new(0, 7.6, -gt / 2 - 0.4),
			Color = FARBE.Lampe,
		}, haus)
		nachtlicht(lampe, false)
		satteldach(haus, gcf * CFrame.new(0, gh, 0) * CFrame.Angles(0, math.pi / 2, 0), {
			laenge = gt,
			tiefe = gb,
			neigung = math.rad(30),
			ue = 0.8,
			ueG = 0.8,
			wand = gFarbe,
			dach = o.dach,
		})
		-- Haustür mit kleiner Veranda
		local tx = -s * 3.5
		veranda(haus, hcf * CFrame.new(tx, 0, 0), {
			B = 9,
			T = T,
			tiefe = 4.5,
			wrap = 0,
			treppeX = 0,
			dach = o.dach,
			schaukel = false,
		})
		haustuer(haus, wandRahmen(hcf, B + 2 * SPALT, T + 2 * SPALT, "vorne", tx, FUSS), {
			farbe = o.tuer,
			vordach = false,
			lampeSeite = s,
			licht = o.licht,
			nr = o.nr,
		})
		-- weit genug von der Veranda weg, damit der Handlauf nicht in den Laden stößt
		wandFenster(haus, hcf, B, T, "vorne", s * 5.3, FUSS + 4, 4, 3.6, {
			kreuz = true,
			laeden = o.laeden,
			blumen = true,
			nr = o.nr,
		})
		for i, x in { -6, 6 } do
			wandFenster(haus, hcf, B, T, "vorne", x, FUSS + EG + 3.4, 2.8, 3.2, {
				kreuz = true,
				laeden = o.laeden,
				nr = o.nr + i,
			})
		end
		seitenFenster(haus, hcf, B, T, true)
		local yW = FUSS + H
		local first = satteldach(haus, hcf * CFrame.new(0, yW, 0), {
			laenge = B,
			tiefe = T,
			neigung = math.rad(40),
			ue = 1.2,
			ueG = 1,
			wand = o.farbe,
			dach = o.dach,
		})
		gaube(haus, hcf, 0, yW, T, o.farbe, o.dach)
		schornstein(haus, hcf, -s * 6.5, 4, yW, yW + first + 2)
		return { tuerX = tx, vorne = -T / 2 - 4.5 - 3.3, garageX = gx }
	end,
}

-- Typ 4: kleines Häuschen mit rundem Türmchen (Kuppel) und steilem Dach mit Gaube
Typen.Turmhaus = {
	T = 14,
	links = 13.3,
	rechts = 9,
	bauen = function(haus: Instance, hcf: CFrame, o)
		local s = o.s
		-- H 10,5: so bleibt die Traufe über dem Vordach der Haustür
		local B, T, H = 18, 14, 10.5
		hausKoerper(haus, hcf, B, T, H, o.farbe)
		-- Turm an der vorderen Ecke (Seite ohne Einfahrt)
		local d = 8
		local turmX, turmZ = -s * (B / 2), -T / 2 + 1
		local turmH = FUSS + 15
		local tcf = hcf * CFrame.new(turmX, 0, turmZ)
		local turmFarbe = hell(o.farbe, 0.2)
		saeule((tcf * CFrame.new(0, (turmH - 2) / 2, 0)).Position, turmH + 2, d, {
			Name = "Turm",
			Color = turmFarbe,
			CanCollide = true,
		}, haus)
		saeule((tcf * CFrame.new(0, (FUSS - 2) / 2, 0)).Position, FUSS + 2, d + 0.8, {
			Name = "Turmsockel",
			Color = FARBE.Sockel,
			Material = Enum.Material.Concrete,
			CanCollide = true,
		}, haus)
		for _, y in { FUSS + EG, turmH } do
			saeule((tcf * CFrame.new(0, y, 0)).Position, 0.5, d + 0.5, {
				Name = "Turmband",
				Color = FARBE.Weiss,
				CanCollide = false,
			}, haus)
		end
		-- runde Fenster im Turm (nach vorne und zur Seite); etwas eingesenkt, damit der flache
		-- Rahmen auch an den Seiten an der runden Turmwand anliegt
		for _, w in { 0, -s * 50 } do
			local rcf = tcf * CFrame.Angles(0, math.rad(w), 0)
			rundFenster(haus, rcf * CFrame.new(0, FUSS + 4, -d / 2 + 0.1), 2.4)
			rundFenster(haus, rcf * CFrame.new(0, FUSS + EG + 3.8, -d / 2 + 0.1), 2.4)
		end
		kugel((tcf * CFrame.new(0, turmH, 0)).Position, d + 0.6, { Name = "Kuppel", Color = o.dach }, haus)
		saeule((tcf * CFrame.new(0, turmH + d / 2 + 0.8, 0)).Position, 1.6, 0.35, {
			Name = "Spitze",
			Color = FARBE.Gold,
			CanCollide = false,
		}, haus)
		kugel((tcf * CFrame.new(0, turmH + d / 2 + 1.8, 0)).Position, 0.8, {
			Name = "Knauf",
			Color = FARBE.Gold,
			CanCollide = false,
		}, haus)
		-- Tür mit Podest
		local tx = s * 1.5
		teil({
			Name = "Podest",
			Size = Vector3.new(5.6, FUSS + 1, 2.6),
			CFrame = hcf * CFrame.new(tx, (FUSS - 1) / 2, -T / 2 - 1.3),
			Color = FARBE.BetonHell,
			Material = Enum.Material.Concrete,
		}, haus)
		treppe(haus, hcf * CFrame.new(tx, 0, -T / 2 - 2.6), 4, FUSS, 3, FARBE.BetonHell)
		haustuer(haus, wandRahmen(hcf, B + 2 * SPALT, T + 2 * SPALT, "vorne", tx, FUSS), {
			farbe = o.tuer,
			dach = o.dach,
			lampeSeite = s,
			licht = o.licht,
			nr = o.nr,
		})
		-- zwischen Türlampe und Hausecke ist kein Platz für Läden
		wandFenster(haus, hcf, B, T, "vorne", s * 6.9, FUSS + 4, 2.8, 3.4, {
			kreuz = true,
			blumen = true,
			nr = o.nr,
		})
		-- steht der Turm rechts (s = -1), rückt das rechte Seitenfenster nach hinten
		seitenFenster(haus, hcf, B, T, false, s == -1)
		local yW = FUSS + H
		local first = satteldach(haus, hcf * CFrame.new(0, yW, 0), {
			laenge = B,
			tiefe = T,
			neigung = math.rad(48),
			ue = 1.1,
			ueG = 0.9,
			wand = o.farbe,
			dach = o.dach,
		})
		gaube(haus, hcf, s * 3, yW, T, o.farbe, o.dach)
		schornstein(haus, hcf, s * 5.5, 3, yW, yW + first + 1.5)
		return { tuerX = tx, vorne = -T / 2 - 2.6 - 3.3 }
	end,
}

local TYP_NAMEN = { "Verandahaus", "Walmdachhaus", "Garagenhaus", "Turmhaus" }

----------------------------------------------------------------------
-- 5. Grundstück: Zäune, Hecken, Einfahrt, Weg, Briefkasten, Bäume, Beete
----------------------------------------------------------------------

-- Niedrigste Bodenhöhe entlang einer Strecke (Welt), damit nichts schwebt
local function bodenMin(a: Vector3, b: Vector3): number
	local tief = math.huge
	local n = math.max(1, math.ceil((b - a).Magnitude / 6))
	for i = 0, n do
		local p = a:Lerp(b, i / n)
		tief = math.min(tief, bodenWelt(p.X, p.Z))
	end
	return tief
end

-- Weißer Lattenzaun von a nach b (Weltpositionen, y egal): Latten mit runden Köpfen, zwei Riegel,
-- Pfosten mit Kugel an den Enden.
local function lattenzaun(parent: Instance, a: Vector3, b: Vector3, farbe: Color3?)
	local flach = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local laenge = flach.Magnitude
	if laenge < 1 then
		return
	end
	local farbeZ = farbe or FARBE.Weiss
	local y0 = bodenMin(a, b) - 0.5 -- Unterkante (leicht im Boden)
	local richtung = CFrame.lookAt(Vector3.new(a.X, y0, a.Z), Vector3.new(b.X, y0, b.Z))
	-- Latten: lokal entlang -Z von richtung; Kopf = Zylinder quer zum Zaun
	local anzahl = math.floor((laenge - 1.2) / 1.35)
	for i = 0, anzahl do
		local d = 0.6 + (laenge - 1.2) * (if anzahl > 0 then i / anzahl else 0.5)
		local hoehe = 3.1
		local cf = richtung * CFrame.new(0, hoehe / 2, -d)
		teil({
			Name = "Latte",
			Size = Vector3.new(0.18, hoehe, 0.62),
			CFrame = cf,
			Color = farbeZ,
			CanCollide = false,
		}, parent)
		zylinderX(cf * CFrame.new(0, hoehe / 2, 0), 0.18, 0.62, {
			Name = "Lattenkopf",
			Color = farbeZ,
			CanCollide = false,
		}, parent)
	end
	for _, h in { 1.3, 2.6 } do
		teil({
			Name = "Riegel",
			Size = Vector3.new(0.22, 0.32, laenge),
			CFrame = richtung * CFrame.new(0.18, h, -laenge / 2),
			Color = farbeZ,
			CanCollide = false,
		}, parent)
	end
	-- Unsichtbare Wand über die ganze Zaunfläche: Zwischen Latten und Riegeln wären sonst Lücken,
	-- durch die die Wegsuche der Bewohner (Strahlen in Knie- und Bauchhöhe) hindurch "sieht".
	teil({
		Name = "Zaunwand",
		Size = Vector3.new(0.3, 3.4, laenge),
		CFrame = richtung * CFrame.new(0.1, 1.7, -laenge / 2),
		Transparency = 1,
		CastShadow = false,
		CanTouch = false,
		CanCollide = true,
	}, parent)
	for _, d in { 0, laenge } do
		local cf = richtung * CFrame.new(0, 0, -d)
		teil({
			Name = "Zaunpfosten",
			Size = Vector3.new(0.6, 3.6, 0.6),
			CFrame = cf * CFrame.new(0, 1.8, 0),
			Color = farbeZ,
		}, parent)
		kugel((cf * CFrame.new(0, 3.75, 0)).Position, 0.7, { Name = "Pfostenkugel", Color = farbeZ }, parent)
	end
end

-- Holzzaun (hinten und zwischen den Gärten): Pfosten und Bretterfelder
local function holzzaun(parent: Instance, a: Vector3, b: Vector3)
	local flach = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local laenge = flach.Magnitude
	if laenge < 1 then
		return
	end
	local y0 = bodenMin(a, b) - 0.6
	local richtung = CFrame.lookAt(Vector3.new(a.X, y0, a.Z), Vector3.new(b.X, y0, b.Z))
	local felder = math.max(1, math.ceil(laenge / 10))
	local feld = laenge / felder
	for i = 0, felder do
		teil({
			Name = "Zaunpfosten",
			Size = Vector3.new(0.7, 5, 0.7),
			CFrame = richtung * CFrame.new(0, 2.5, -i * feld),
			Color = FARBE.Holz,
			Material = Enum.Material.Wood,
		}, parent)
	end
	for i = 1, felder do
		teil({
			Name = "Zaunfeld",
			Size = Vector3.new(0.3, 4, feld - 0.7),
			CFrame = richtung * CFrame.new(0, 2.6, -(i - 0.5) * feld),
			Color = FARBE.HolzHell,
			Material = Enum.Material.WoodPlanks,
		}, parent)
	end
end

-- Hecke: dunkelgrüner Block mit runden Ballen obendrauf
local function hecke(parent: Instance, a: Vector3, b: Vector3, hoehe: number?)
	local flach = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
	local laenge = flach.Magnitude
	if laenge < 1.5 then
		return
	end
	local h = hoehe or 3
	local y0 = bodenMin(a, b) - 0.5
	local richtung = CFrame.lookAt(Vector3.new(a.X, y0, a.Z), Vector3.new(b.X, y0, b.Z))
	teil({
		Name = "Hecke",
		Size = Vector3.new(1.9, h, math.max(laenge - 0.6, 0.5)),
		CFrame = richtung * CFrame.new(0, h / 2, -laenge / 2),
		Color = FARBE.Hecke,
	}, parent)
	local ballen = math.max(1, math.floor(laenge / 4))
	for i = 1, ballen do
		local d = laenge * (i - 0.5) / ballen
		kugel((richtung * CFrame.new(0, h - 0.1, -d)).Position, 2.7, {
			Name = "Heckenballen",
			Color = if i % 2 == 0 then FARBE.Hecke else FARBE.HeckeHell,
			CanCollide = false,
		}, parent)
	end
end

-- Briefkasten am Gehweg (Name genau "Briefkasten", Attribut HausNr). cf: Grundstücksrahmen.
local function briefkasten(parent: Instance, cf: CFrame, x: number, z: number, nr: number, farbe: Color3): Part
	local boden = bodenLokal(cf, x, z)
	teil({
		Name = "Pfosten",
		Size = Vector3.new(0.4, 3, 0.4),
		CFrame = cf * CFrame.new(x, boden + 1, z),
		Color = FARBE.Weiss,
		CanCollide = false,
	}, parent)
	local kasten = teil({
		Name = "Briefkasten",
		Size = Vector3.new(1.6, 1.4, 2.2),
		CFrame = cf * CFrame.new(x, boden + 2.9, z),
		Color = farbe,
		CanCollide = true,
	}, parent)
	kasten:SetAttribute("HausNr", nr)
	-- Deckel 0,1 kürzer als der Kasten: sonst liegen seine Stirnseiten genau auf Vorder- und Rückseite (Flackern)
	zylinderX(cf * CFrame.new(x, boden + 3.6, z) * QUER_Z, 2.1, 1.6, {
		Name = "Deckel",
		Color = farbe,
		CanCollide = false,
	}, parent)
	deko({
		Name = "Faehnchen",
		Size = Vector3.new(0.1, 0.8, 0.5),
		CFrame = cf * CFrame.new(x + 0.86, boden + 3.6, z + 0.5),
		Color = Color3.fromRGB(255, 120, 120),
	}, parent)
	schwebeSchild(kasten, "Nr. " .. nr, 2.6, 70)
	return kasten
end

-- Platte auf dem Boden (Einfahrt, Weg): Oberkante bei lokal yOben, reicht 1,2 in den Boden.
local function bodenPlatte(
	parent: Instance,
	cf: CFrame,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	yOben: number,
	props
)
	local tief = math.min(
		bodenLokal(cf, x0, z0),
		bodenLokal(cf, x1, z0),
		bodenLokal(cf, x0, z1),
		bodenLokal(cf, x1, z1),
		bodenLokal(cf, (x0 + x1) / 2, (z0 + z1) / 2)
	)
	local h = yOben - tief + 1.2
	props.Size = Vector3.new(x1 - x0, h, z1 - z0)
	props.CFrame = cf * CFrame.new((x0 + x1) / 2, yOben - h / 2, (z0 + z1) / 2)
	return teil(props, parent)
end

-- Runder Laubbaum: Stamm mit mehreren Kugeln als Krone (Größe g ~ 0.8..1.3)
local function baum(parent: Instance, pos: Vector3, g: number, rng: Random)
	local stammH = 5.5 * g
	local boden = bodenWelt(pos.X, pos.Z)
	saeule(Vector3.new(pos.X, boden + stammH / 2 - 0.6, pos.Z), stammH + 1.2, 1.3 * g, {
		Name = "Stamm",
		Color = FARBE.Stamm,
		Material = Enum.Material.Wood,
		CanCollide = true,
	}, parent)
	local bluete = rng:NextNumber() < 0.22
	local farben = if bluete
		then { Color3.fromRGB(255, 190, 212), Color3.fromRGB(255, 210, 226), Color3.fromRGB(250, 176, 200) }
		else { FARBE.Laub, FARBE.LaubHell, FARBE.LaubDunkel }
	local spitze = Vector3.new(pos.X, boden + stammH, pos.Z)
	kugel(spitze + Vector3.new(0, 2.2 * g, 0), 7.4 * g, {
		Name = "Krone",
		Color = farben[1],
		CanCollide = false,
	}, parent)
	local n = rng:NextInteger(2, 3)
	local start = rng:NextNumber(0, math.pi * 2)
	for i = 1, n do
		local w = start + i * math.pi * 2 / n
		local r = 2.6 * g
		kugel(spitze + Vector3.new(math.cos(w) * r, 1 * g + rng:NextNumber(0, 1.2) * g, math.sin(w) * r), 4.8 * g, {
			Name = "Krone",
			Color = farben[(i % 3) + 1],
			CanCollide = false,
		}, parent)
	end
	kugel(spitze + Vector3.new(0.6 * g, 5.4 * g, -0.4 * g), 3.6 * g, {
		Name = "Krone",
		Color = farben[2],
		CanCollide = false,
	}, parent)
end

-- Gelee-Baum (besonderer Baum im Park): heller Stamm, Krone aus durchscheinenden Gelee-Kugeln in
-- Bonbonfarben, die abends leuchten (Nachtlicht-Tag, Licht nur in der ersten Kugel).
local GELEE_KRONE = {
	Color3.fromRGB(33, 212, 138),
	Color3.fromRGB(46, 196, 255),
	Color3.fromRGB(255, 61, 127),
	Color3.fromRGB(255, 184, 0),
}
local function geleebaum(parent: Instance, pos: Vector3, g: number, mitLicht: boolean)
	local stammH = 5 * g
	local boden = bodenWelt(pos.X, pos.Z)
	saeule(Vector3.new(pos.X, boden + stammH / 2 - 0.6, pos.Z), stammH + 1.2, 0.9 * g, {
		Name = "Stamm",
		Color = Color3.fromRGB(201, 162, 217),
		CanCollide = true,
	}, parent)
	local spitze = Vector3.new(pos.X, boden + stammH, pos.Z)
	for i, k in
		{
			{ 0, 2.4, 0, 5.2 },
			{ 1.9, 1.3, 0.6, 3.4 },
			{ -1.8, 1.6, -0.5, 3.6 },
			{ 0.3, 4.9, -0.3, 3 },
		}
	do
		local p = kugel(spitze + Vector3.new(k[1], k[2], k[3]) * g, k[4] * g, {
			Name = "GeleeKrone",
			Color = GELEE_KRONE[i],
			Material = Enum.Material.Glass,
			Transparency = 0.25,
			CanCollide = false,
			CastShadow = false,
		}, parent)
		nachtlicht(p, mitLicht and i == 1, 18)
		GeleeLaterne.lichtFarbe(p)
	end
end

-- Blumenbeet: Einfassung, Erde, bunte Blüten und kleine Büsche. cf: Mitte am Boden.
local function blumenbeet(parent: Instance, cf: CFrame, b: number, t: number, rng: Random)
	teil({
		Name = "Beetrand",
		Size = Vector3.new(b + 0.6, 1.4, t + 0.6),
		CFrame = cf * CFrame.new(0, -0.15, 0),
		Color = FARBE.Stein,
		CanCollide = false,
	}, parent)
	teil({
		Name = "Beeterde",
		Size = Vector3.new(b, 1.4, t),
		CFrame = cf * CFrame.new(0, -0.25, 0),
		Color = FARBE.Erde,
		Material = Enum.Material.Ground,
		CanCollide = false,
	}, parent)
	local anzahl = math.clamp(math.floor(b * t / 2.2), 3, 8)
	local farbe0 = rng:NextInteger(1, #BLUETEN)
	for i = 1, anzahl do
		local x = rng:NextNumber(-b / 2 + 0.4, b / 2 - 0.4)
		local z = rng:NextNumber(-t / 2 + 0.4, t / 2 - 0.4)
		if i % 3 == 0 then
			kugel((cf * CFrame.new(x, 0.75, z)).Position, 1.2, {
				Name = "Beetbusch",
				Color = FARBE.LaubDunkel,
				CanCollide = false,
			}, parent)
		else
			kugel((cf * CFrame.new(x, 0.75, z)).Position, 0.75, {
				Name = "Bluete",
				Color = BLUETEN[(farbe0 + i) % #BLUETEN + 1],
				CanCollide = false,
			}, parent)
		end
	end
end

----------------------------------------------------------------------
-- 6. Gartendeko (jedes Teil: cf = Mitte am Boden, Blick nach -Z)
----------------------------------------------------------------------

local PASTELL_SPIEL = {
	Color3.fromRGB(120, 196, 255),
	Color3.fromRGB(255, 150, 170),
	Color3.fromRGB(255, 214, 110),
	Color3.fromRGB(150, 220, 170),
	Color3.fromRGB(196, 160, 255),
}

-- Mini-Glibb als Gartenzwerg: blauer Gelee-Tropfen mit Glubschaugen und roter Zipfelmütze
local function miniGlibb(parent: Instance, cf: CFrame)
	kugel((cf * CFrame.new(0, 0.75, 0)).Position, 1.7, {
		Name = "Glibbkoerper",
		Color = FARBE.Glibb,
		Transparency = 0.2,
		Reflectance = 0.1,
		CanCollide = false,
	}, parent)
	for _, s in { -1, 1 } do
		kugel((cf * CFrame.new(s * 0.32, 1.05, -0.62)).Position, 0.5, {
			Name = "Auge",
			Color = FARBE.Weiss,
			CanCollide = false,
		}, parent)
		kugel((cf * CFrame.new(s * 0.32, 1.05, -0.84)).Position, 0.22, {
			Name = "Pupille",
			Color = FARBE.Schwarz,
			CanCollide = false,
		}, parent)
	end
	local rot = Color3.fromRGB(230, 80, 90)
	saeule(
		(cf * CFrame.new(0, 1.55, 0)).Position,
		0.3,
		1.2,
		{ Name = "Muetze", Color = rot, CanCollide = false },
		parent
	)
	saeule(
		(cf * CFrame.new(0, 1.85, 0)).Position,
		0.4,
		0.75,
		{ Name = "Muetze", Color = rot, CanCollide = false },
		parent
	)
	kugel(
		(cf * CFrame.new(0.1, 2.2, 0)).Position,
		0.45,
		{ Name = "Muetzenspitze", Color = rot, CanCollide = false },
		parent
	)
end

local Deko = {}

Deko.Schaukel = {
	b = 9,
	t = 5,
	bauen = function(p: Instance, cf: CFrame, rng: Random)
		local farbe = waehle(rng, PASTELL_SPIEL)
		for _, s in { -1, 1 } do
			for _, v in { -1, 1 } do
				balken(
					(cf * CFrame.new(s * 3.6, -0.5, v * 1.9)).Position,
					(cf * CFrame.new(s * 3.6, 6.2, 0)).Position,
					0.4,
					{ Name = "Schaukelbein", Color = farbe, CanCollide = true },
					p
				)
			end
		end
		zylinderX(cf * CFrame.new(0, 6.2, 0), 8, 0.5, { Name = "Schaukelstange", Color = FARBE.Weiss }, p)
		for _, x in { -1.6, 1.6 } do
			local sitz = cf * CFrame.new(x, 1.6, 0)
			deko({
				Name = "Schaukelsitz",
				Size = Vector3.new(1.6, 0.25, 0.9),
				CFrame = sitz,
				Color = waehle(rng, PASTELL_SPIEL),
			}, p)
			for _, s in { -0.7, 0.7 } do
				balken(
					(sitz * CFrame.new(s, 0, 0)).Position,
					(cf * CFrame.new(x + s, 6.1, 0)).Position,
					0.1,
					{ Name = "Seil", Color = FARBE.HolzHell, CanCollide = false },
					p
				)
			end
		end
	end,
}

Deko.Trampolin = {
	b = 8,
	t = 8,
	bauen = function(p: Instance, cf: CFrame, rng: Random)
		local farbe = waehle(rng, PASTELL_SPIEL)
		saeule((cf * CFrame.new(0, 1.6, 0)).Position, 0.45, 7.4, { Name = "Trampolinrand", Color = farbe }, p)
		saeule((cf * CFrame.new(0, 1.66, 0)).Position, 0.45, 6.2, { Name = "Sprungtuch", Color = FARBE.Schwarz }, p)
		for i = 0, 3 do
			local w = i * math.pi / 2 + math.pi / 4
			saeule((cf * CFrame.new(math.cos(w) * 3.2, 0.5, math.sin(w) * 3.2)).Position, 2.2, 0.3, {
				Name = "Trampolinbein",
				Color = FARBE.MetallHell,
				CanCollide = false,
			}, p)
		end
	end,
}

Deko.Hundehuette = {
	b = 5,
	t = 6,
	bauen = function(p: Instance, cf: CFrame, rng: Random)
		local farbe = waehle(rng, LADEN_FARBEN)
		teil({
			Name = "Hundehuette",
			Size = Vector3.new(3.4, 3.2, 4),
			CFrame = cf * CFrame.new(0, 1.2, 0),
			Color = farbe,
			Material = Enum.Material.WoodPlanks,
		}, p)
		for _, s in { -1, 1 } do
			keil({
				Name = "Huettendach",
				Size = Vector3.new(4.4, 1.5, 2.2),
				CFrame = cf * CFrame.new(0, 3.55, s * 1.1) * CFrame.Angles(0, if s < 0 then 0 else math.pi, 0),
				Color = FARBE.Ziegel,
				CanCollide = false,
			}, p)
		end
		deko({
			Name = "Eingang",
			Size = Vector3.new(0.12, 1.8, 1.6),
			CFrame = cf * CFrame.new(-1.72, 0.9, 0),
			Color = FARBE.HolzDunkel,
		}, p)
		local schild = deko({
			Name = "Namensschild",
			Size = Vector3.new(0.1, 0.6, 1.6),
			CFrame = cf * CFrame.new(-1.75, 2.3, 0),
			Color = FARBE.Weiss,
		}, p)
		schrift(schild, "Wuff", Color3.fromRGB(120, 80, 60), Enum.NormalId.Left)
		saeule(
			(cf * CFrame.new(-2.4, 0.15, 1.2)).Position,
			0.4,
			1.1,
			{ Name = "Napf", Color = Color3.fromRGB(255, 120, 120), CanCollide = false },
			p
		)
	end,
}

Deko.Planschbecken = {
	b = 7,
	t = 7,
	bauen = function(p: Instance, cf: CFrame, rng: Random)
		local farbe = waehle(rng, PASTELL_SPIEL)
		saeule((cf * CFrame.new(0, 0.35, 0)).Position, 1.3, 6.4, { Name = "Beckenrand", Color = farbe }, p)
		saeule((cf * CFrame.new(0, 0.3, 0)).Position, 1.1, 5.6, {
			Name = "Planschwasser",
			Color = FARBE.Wasser,
			Material = Enum.Material.Glass,
			Transparency = 0.25,
			CanCollide = false,
		}, p)
		local ente = cf * CFrame.new(rng:NextNumber(-1.2, 1.2), 1.25, rng:NextNumber(-1.2, 1.2))
		kugel(ente.Position, 0.8, { Name = "Ente", Color = Color3.fromRGB(255, 220, 80), CanCollide = false }, p)
		kugel(
			(ente * CFrame.new(0, 0.45, -0.3)).Position,
			0.5,
			{ Name = "Entenkopf", Color = Color3.fromRGB(255, 220, 80), CanCollide = false },
			p
		)
		deko({
			Name = "Schnabel",
			Size = Vector3.new(0.2, 0.1, 0.25),
			CFrame = ente * CFrame.new(0, 0.42, -0.6),
			Color = Color3.fromRGB(255, 150, 60),
		}, p)
	end,
}

Deko.Grill = {
	b = 4,
	t = 4,
	bauen = function(p: Instance, cf: CFrame, rng: Random)
		kugel((cf * CFrame.new(0, 2.6, 0)).Position, 2, { Name = "Grillkessel", Color = Color3.fromRGB(70, 74, 90) }, p)
		deko({
			Name = "Rost",
			Size = Vector3.new(1.9, 0.1, 1.9),
			CFrame = cf * CFrame.new(0, 2.65, 0),
			Color = FARBE.MetallHell,
		}, p)
		for i = 0, 2 do
			local w = i * math.pi * 2 / 3
			balken(
				(cf * CFrame.new(0, 2.2, 0)).Position,
				(cf * CFrame.new(math.cos(w) * 1.1, -0.2, math.sin(w) * 1.1)).Position,
				0.15,
				{ Name = "Grillbein", Color = FARBE.Metall, CanCollide = false },
				p
			)
		end
		kugel(
			(cf * CFrame.new(0, 3.7, 0)).Position,
			0.35,
			{ Name = "Griff", Color = FARBE.HolzDunkel, CanCollide = false },
			p
		)
	end,
}

Deko.Zwerge = {
	b = 4,
	t = 3,
	bauen = function(p: Instance, cf: CFrame, rng: Random)
		miniGlibb(p, cf * CFrame.new(-0.9, 0, 0))
		if rng:NextNumber() < 0.6 then
			miniGlibb(p, cf * CFrame.new(1, 0, 0.3) * CFrame.Angles(0, math.rad(-20), 0))
		end
		kugel(
			(cf * CFrame.new(0.1, -0.2, 0.9)).Position,
			1,
			{ Name = "Pilz", Color = Color3.fromRGB(240, 90, 100), CanCollide = false },
			p
		)
	end,
}

Deko.Waescheleine = {
	b = 10,
	t = 3,
	bauen = function(p: Instance, cf: CFrame, rng: Random)
		for _, s in { -1, 1 } do
			teil({
				Name = "Leinenpfosten",
				Size = Vector3.new(0.4, 6.4, 0.4),
				CFrame = cf * CFrame.new(s * 4.5, 2.6, 0),
				Color = FARBE.Weiss,
			}, p)
			deko({
				Name = "Leinenquerholz",
				Size = Vector3.new(0.3, 0.3, 2),
				CFrame = cf * CFrame.new(s * 4.5, 5.6, 0),
				Color = FARBE.Weiss,
			}, p)
		end
		for _, z in { -0.8, 0.8 } do
			balken((cf * CFrame.new(-4.5, 5.5, z)).Position, (cf * CFrame.new(4.5, 5.5, z)).Position, 0.08, {
				Name = "Leine",
				Color = FARBE.Weiss,
				CanCollide = false,
			}, p)
		end
		for i = 1, 4 do
			local x = -3.4 + (i - 1) * 2.2 + rng:NextNumber(-0.3, 0.3)
			local z = if i % 2 == 0 then 0.8 else -0.8
			local h = rng:NextNumber(1.4, 2.4)
			deko({
				Name = "Waesche",
				Size = Vector3.new(rng:NextNumber(1.2, 1.8), h, 0.1),
				CFrame = cf * CFrame.new(x, 5.45 - h / 2, z),
				Color = waehle(rng, BLUETEN),
				Material = Enum.Material.Fabric,
			}, p)
		end
	end,
}

Deko.Gartenhaeuschen = {
	b = 8,
	t = 7,
	bauen = function(p: Instance, cf: CFrame, rng: Random)
		local farbe = waehle(rng, HAUS_FARBEN)
		teil({
			Name = "Gartenhaeuschen",
			Size = Vector3.new(6, 6, 5),
			CFrame = cf * CFrame.new(0, 2.5, 0.5),
			Color = farbe,
			Material = Enum.Material.WoodPlanks,
		}, p)
		for _, s in { -1, 1 } do
			keil({
				Name = "Haeuschendach",
				Size = Vector3.new(7, 2.2, 3.4),
				CFrame = cf * CFrame.new(0, 6.6, 0.5 + s * 1.7) * CFrame.Angles(0, if s < 0 then 0 else math.pi, 0),
				Color = waehle(rng, DACH_FARBEN),
			}, p)
		end
		deko({
			Name = "Gartentuer",
			Size = Vector3.new(2, 4, 0.2),
			CFrame = cf * CFrame.new(-1.2, 2, -2.05),
			Color = FARBE.Weiss,
		}, p)
		local glas = deko({
			Name = "Fenster",
			Size = Vector3.new(1.4, 1.4, 0.15),
			CFrame = cf * CFrame.new(1.4, 3, -2.05),
			Color = FARBE.Glas,
			Material = Enum.Material.Glass,
		}, p)
		fensterLicht(glas)
		deko({
			Name = "Fensterrahmen",
			Size = Vector3.new(1.9, 1.9, 0.1),
			CFrame = cf * CFrame.new(1.4, 3, -2.0),
			Color = FARBE.Weiss,
		}, p)
	end,
}

Deko.Sitzgruppe = {
	b = 7,
	t = 7,
	bauen = function(p: Instance, cf: CFrame, rng: Random)
		saeule((cf * CFrame.new(0, 2.4, 0)).Position, 0.25, 3.4, { Name = "Tischplatte", Color = FARBE.Weiss }, p)
		saeule(
			(cf * CFrame.new(0, 1.1, 0)).Position,
			2.6,
			0.4,
			{ Name = "Tischbein", Color = FARBE.Weiss, CanCollide = false },
			p
		)
		saeule(
			(cf * CFrame.new(0, 4.2, 0)).Position,
			6,
			0.2,
			{ Name = "Schirmstange", Color = FARBE.Weiss, CanCollide = false },
			p
		)
		local farbe = waehle(rng, PASTELL_SPIEL)
		saeule(
			(cf * CFrame.new(0, 7, 0)).Position,
			0.5,
			6.4,
			{ Name = "Sonnenschirm", Color = farbe, CanCollide = false },
			p
		)
		kugel(
			(cf * CFrame.new(0, 7.3, 0)).Position,
			2.2,
			{ Name = "Sonnenschirm", Color = hell(farbe, 0.3), CanCollide = false },
			p
		)
		for _, s in { -1, 1 } do
			local stuhl = cf * CFrame.new(s * 2.6, 0, 0) * CFrame.Angles(0, s * math.pi / 2, 0)
			teil({
				Name = "Stuhlsitz",
				Size = Vector3.new(1.6, 1.6, 1.6),
				CFrame = stuhl * CFrame.new(0, 0.6, 0),
				Color = FARBE.Weiss,
			}, p)
			deko({
				Name = "Stuhllehne",
				Size = Vector3.new(1.6, 1.6, 0.25),
				CFrame = stuhl * CFrame.new(0, 2.2, 0.7),
				Color = FARBE.Weiss,
			}, p)
		end
	end,
}

local DEKO_NAMEN = {
	"Schaukel",
	"Trampolin",
	"Hundehuette",
	"Planschbecken",
	"Grill",
	"Zwerge",
	"Waescheleine",
	"Gartenhaeuschen",
	"Sitzgruppe",
}

----------------------------------------------------------------------
-- 7. Kiosk und Spielplatz (Block zwischen Ahorn-, Linden-, Birken- und Kastanienweg)
----------------------------------------------------------------------

-- Parkbank. cf: Mitte am Boden, man sitzt mit Blick nach -Z.
local function parkbank(parent: Instance, cf: CFrame, farbe: Color3)
	teil({
		Name = "Banksitz",
		Size = Vector3.new(5, 0.35, 1.6),
		CFrame = cf * CFrame.new(0, 1.6, 0),
		Color = farbe,
		Material = Enum.Material.WoodPlanks,
	}, parent)
	deko({
		Name = "Banklehne",
		Size = Vector3.new(5, 1.3, 0.3),
		CFrame = cf * CFrame.new(0, 2.42, 0.75) * CFrame.Angles(math.rad(-10), 0, 0),
		Color = farbe,
		Material = Enum.Material.WoodPlanks,
	}, parent)
	for _, s in { -1, 1 } do
		deko({
			Name = "Bankfuss",
			Size = Vector3.new(0.35, 2.2, 1.5),
			CFrame = cf * CFrame.new(s * 2.1, 0.5, 0.1),
			Color = FARBE.Metall,
		}, parent)
	end
end

-- Gelee-Laterne im Park: weißer Mast, Gelee-Tropfen (Nachtlicht) und Perle. pos = Boden.
local function parklaterne(parent: Instance, pos: Vector3, mitLicht: boolean)
	saeule(
		pos + Vector3.new(0, 3.4, 0),
		8,
		0.45,
		{ Name = "Laternenmast", Color = GeleeLaterne.MAST, CanCollide = true },
		parent
	)
	local kopf = kugel(
		pos + Vector3.new(0, 8.2, 0),
		1.7,
		{ Name = "Laternenkopf", Color = FARBE.Lampe, CanCollide = false },
		parent
	)
	nachtlicht(kopf, mitLicht, 26)
	local farbe = GeleeLaterne.kopf(kopf)
	kugel(pos + Vector3.new(0, 9.4, 0), 0.55, {
		Name = "Laternenkappe",
		Color = farbe,
		Material = Enum.Material.Glass,
		Transparency = 0.2,
		CanCollide = false,
	}, parent)
end

-- Rutsche mit Turm, Leiter und Dach. cf: Mitte des Turms am Boden, die Rutsche zeigt nach -Z.
local function rutsche(parent: Instance, cf: CFrame)
	local hoch = 6
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			teil({
				Name = "Turmpfosten",
				Size = Vector3.new(0.6, 11, 0.6),
				CFrame = cf * CFrame.new(sx * 2.2, 4.9, sz * 2.2),
				Color = PASTELL_SPIEL[1],
			}, parent)
		end
	end
	teil({
		Name = "Plattform",
		Size = Vector3.new(5, 0.5, 5),
		CFrame = cf * CFrame.new(0, hoch, 0),
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, parent)
	for _, s in { -1, 1 } do
		keil({
			Name = "Turmdach",
			Size = Vector3.new(5.8, 2, 2.9),
			CFrame = cf * CFrame.new(0, 11.4, s * 1.45) * CFrame.Angles(0, if s < 0 then 0 else math.pi, 0),
			Color = PASTELL_SPIEL[2],
		}, parent)
		-- Geländer links und rechts auf der Plattform
		teil({
			Name = "Turmgelaender",
			Size = Vector3.new(0.3, 2.4, 5),
			CFrame = cf * CFrame.new(s * 2.4, hoch + 1.4, 0),
			Color = PASTELL_SPIEL[3],
		}, parent)
	end
	-- Leiter hinten (+Z)
	for _, s in { -1, 1 } do
		balken((cf * CFrame.new(s * 1, -0.3, 5)).Position, (cf * CFrame.new(s * 1, hoch + 0.2, 2.6)).Position, 0.3, {
			Name = "Leiterholm",
			Color = PASTELL_SPIEL[4],
			CanCollide = true,
		}, parent)
	end
	for i = 1, 5 do
		local t = i / 6
		local p = (cf * CFrame.new(0, -0.3 + (hoch + 0.5) * t, 5 - 2.4 * t)).Position
		deko(
			{ Name = "Sprosse", Size = Vector3.new(2, 0.25, 0.25), CFrame = CFrame.new(p), Color = FARBE.Weiss },
			parent
		)
	end
	-- Rutschbahn nach vorne
	local oben = (cf * CFrame.new(0, hoch + 0.2, -2.5)).Position
	local unten = (cf * CFrame.new(0, 0.6, -10.5)).Position
	local mitte = (oben + unten) / 2
	local bahn = CFrame.lookAt(mitte, unten)
	teil({
		Name = "Rutschbahn",
		Size = Vector3.new(2.4, 0.3, (oben - unten).Magnitude + 0.6),
		CFrame = bahn,
		Color = PASTELL_SPIEL[3],
		Reflectance = 0.1,
	}, parent)
	for _, s in { -1, 1 } do
		deko({
			Name = "Rutschrand",
			Size = Vector3.new(0.25, 0.8, (oben - unten).Magnitude + 0.6),
			CFrame = bahn * CFrame.new(s * 1.3, 0.3, 0),
			Color = PASTELL_SPIEL[2],
		}, parent)
	end
	deko({
		Name = "Auslauf",
		Size = Vector3.new(2.4, 0.3, 2),
		CFrame = cf * CFrame.new(0, 0.45, -11.4),
		Color = PASTELL_SPIEL[3],
	}, parent)
end

-- Wippe. cf: Mitte am Boden, Balken entlang X.
local function wippe(parent: Instance, cf: CFrame)
	teil({
		Name = "Wippenbock",
		Size = Vector3.new(1.2, 1.6, 1.2),
		CFrame = cf * CFrame.new(0, 0.6, 0),
		Color = PASTELL_SPIEL[5],
	}, parent)
	local balkenCf = cf * CFrame.new(0, 1.55, 0) * CFrame.Angles(0, 0, math.rad(10))
	teil({ Name = "Wippbalken", Size = Vector3.new(11, 0.4, 1.1), CFrame = balkenCf, Color = PASTELL_SPIEL[3] }, parent)
	for _, s in { -1, 1 } do
		deko({
			Name = "Wippsitz",
			Size = Vector3.new(1.4, 0.3, 1.4),
			CFrame = balkenCf * CFrame.new(s * 4.6, 0.3, 0),
			Color = PASTELL_SPIEL[2],
		}, parent)
		deko({
			Name = "Wippgriff",
			Size = Vector3.new(0.25, 1.2, 1),
			CFrame = balkenCf * CFrame.new(s * 3.8, 0.8, 0),
			Color = FARBE.Weiss,
		}, parent)
	end
end

-- Karussell (dreht sich auf dem Client, Tag "Dreht"). pos = Boden-Mitte.
local function karussell(parent: Instance, pos: Vector3): Model
	local m = modell("Karussell", parent)
	saeule(
		pos + Vector3.new(0, 0.6, 0),
		0.6,
		8,
		{ Name = "Drehscheibe", Color = PASTELL_SPIEL[1], CanCollide = false },
		m
	)
	saeule(pos + Vector3.new(0, 0.95, 0), 0.15, 7, { Name = "Drehscheibe", Color = FARBE.Weiss, CanCollide = false }, m)
	saeule(
		pos + Vector3.new(0, 2.2, 0),
		2.6,
		0.5,
		{ Name = "Mittelstange", Color = FARBE.MetallHell, CanCollide = false },
		m
	)
	kugel(pos + Vector3.new(0, 3.6, 0), 0.9, { Name = "Knauf", Color = PASTELL_SPIEL[2], CanCollide = false }, m)
	for i = 0, 3 do
		local w = i * math.pi / 2
		local aussen = pos + Vector3.new(math.cos(w) * 3.3, 2.6, math.sin(w) * 3.3)
		balken(
			pos + Vector3.new(0, 3.2, 0),
			aussen,
			0.2,
			{ Name = "Haltestange", Color = PASTELL_SPIEL[(i % 4) + 2], CanCollide = false },
			m
		)
		balken(
			aussen,
			aussen - Vector3.new(0, 1.6, 0),
			0.2,
			{ Name = "Haltestange", Color = PASTELL_SPIEL[(i % 4) + 2], CanCollide = false },
			m
		)
	end
	-- fester Sockel (gehört nicht zum drehenden Model)
	saeule(
		pos + Vector3.new(0, 0.05, 0),
		0.6,
		2,
		{ Name = "Karussellsockel", Color = FARBE.Metall, CanCollide = true },
		parent
	)
	m:SetAttribute("Mitte", pos)
	m:SetAttribute("Achse", Vector3.new(0, 1, 0))
	m:SetAttribute("Grad", 25)
	pcall(function()
		(m :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
	markiere(m, "Dreht")
	return m
end

-- Der Kiosk. cf: Mitte der Grundstücks-Vorderkante (zur Straße), -Z zur Straße.
local function kiosk(parent: Instance, cf: CFrame, ergebnis)
	local m = modell("KioskWackelhausen", parent)
	local farbe = Color3.fromRGB(181, 234, 215)
	local akzent = Color3.fromRGB(255, 150, 170)
	-- Vorplatz
	bodenPlatte(
		m,
		cf,
		-18,
		18,
		-1,
		9,
		0.32,
		{ Name = "Vorplatz", Color = FARBE.BetonHell, Material = Enum.Material.Concrete }
	)
	local kcf = cf * CFrame.new(0, 0, 15)
	local B, T, H = 18, 11, 9.5
	teil({
		Name = "Kioskwand",
		Size = Vector3.new(B, H + 2, T),
		CFrame = kcf * CFrame.new(0, H / 2 - 1, 0),
		Color = farbe,
	}, m)
	deko({
		Name = "Kiosksockel",
		Size = Vector3.new(B + 0.4, 1.2, T + 0.4),
		CFrame = kcf * CFrame.new(0, 0.3, 0),
		Color = FARBE.Weiss,
	}, m)
	-- Flachdach mit Rand
	teil({
		Name = "Kioskdach",
		Size = Vector3.new(B + 2, 0.8, T + 2),
		CFrame = kcf * CFrame.new(0, H + 0.4, 0),
		Color = FARBE.Weiss,
	}, m)
	-- Verkaufsfenster und Theke
	local glas = deko({
		Name = "Fenster",
		Size = Vector3.new(9, 3.6, 0.2),
		CFrame = kcf * CFrame.new(0, 4.6, -T / 2 - 0.1),
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
		Transparency = 0.3,
	}, m)
	fensterLicht(glas)
	deko({
		Name = "Fensterrahmen",
		Size = Vector3.new(9.8, 4.4, 0.15),
		CFrame = kcf * CFrame.new(0, 4.6, -T / 2 - 0.02),
		Color = FARBE.Weiss,
	}, m)
	teil({
		Name = "Kiosktheke",
		Size = Vector3.new(10, 0.5, 1.6),
		CFrame = kcf * CFrame.new(0, 2.6, -T / 2 - 0.8),
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, m)
	-- gestreifte Markise
	for i = 1, 9 do
		local x = -6.75 + (i - 0.5) * 1.5
		deko({
			Name = "Markise",
			Size = Vector3.new(1.5, 0.2, 3.4),
			CFrame = kcf * CFrame.new(x, 7.1, -T / 2 - 1.5) * CFrame.Angles(math.rad(-22), 0, 0),
			Color = if i % 2 == 0 then FARBE.Weiss else akzent,
			Material = Enum.Material.Fabric,
		}, m)
	end
	-- Schild auf dem Dach
	local schild = teil({
		Name = "Kioskschild",
		Size = Vector3.new(16, 3, 0.4),
		CFrame = kcf * CFrame.new(0, H + 2.2, -T / 2 + 0.6),
		Color = akzent,
	}, m)
	schrift(schild, "Kiosk Wackelhausen", Color3.fromRGB(255, 255, 255))
	-- Rieseneis auf dem Dach: Waffel (gestapelte Zylinder) und zwei Kugeln
	local eis = kcf * CFrame.new(-5, H + 0.8, 2)
	for i = 1, 4 do
		saeule((eis * CFrame.new(0, 0.8 + (i - 1) * 1.5, 0)).Position, 1.6, 0.9 + i * 0.95, {
			Name = "Waffel",
			Color = Color3.fromRGB(226, 176, 112),
			Material = Enum.Material.Sand,
			CanCollide = false,
		}, m)
	end
	kugel(
		(eis * CFrame.new(0, 7.4, 0)).Position,
		5,
		{ Name = "Eiskugel", Color = Color3.fromRGB(255, 190, 210), CanCollide = false },
		m
	)
	kugel(
		(eis * CFrame.new(0.3, 10.4, 0)).Position,
		4,
		{ Name = "Eiskugel", Color = Color3.fromRGB(255, 244, 200), CanCollide = false },
		m
	)
	kugel(
		(eis * CFrame.new(0.4, 12.7, 0)).Position,
		1.2,
		{ Name = "Kirsche", Color = Color3.fromRGB(230, 60, 80), CanCollide = false },
		m
	)
	-- Seitentür
	deko({
		Name = "Kiosktuer",
		Size = Vector3.new(0.2, 7, 3.4),
		CFrame = kcf * CFrame.new(B / 2 + 0.1, 3.5, 1),
		Color = akzent,
	}, m)
	-- Gefriertruhe und Zeitungsständer neben der Theke
	teil({
		Name = "Eistruhe",
		Size = Vector3.new(4, 2.6, 2),
		CFrame = kcf * CFrame.new(-6.5, 1.1, -T / 2 - 2),
		Color = FARBE.Weiss,
	}, m)
	deko({
		Name = "Truhenglas",
		Size = Vector3.new(3.6, 0.1, 1.6),
		CFrame = kcf * CFrame.new(-6.5, 2.45, -T / 2 - 2),
		Color = FARBE.Glas,
		Material = Enum.Material.Glass,
		Transparency = 0.3,
	}, m)
	local zeitungen = teil({
		Name = "Zeitungen",
		Size = Vector3.new(2.4, 3.6, 1),
		CFrame = kcf * CFrame.new(6.8, 1.6, -T / 2 - 1.2),
		Color = Color3.fromRGB(110, 150, 210),
	}, m)
	-- Startpunkt der Zeitungsrunde (ZeitungJob.luau wartet auf diesen Tag)
	markiere(zeitungen, "ZeitungsStand")
	-- Ein Stapel Zeitungen oben drauf und ein gelbes Schild vorne: so erkennt man den Ständer
	deko({
		Name = "Zeitungsstapel",
		Size = Vector3.new(2.0, 0.5, 0.7),
		CFrame = kcf * CFrame.new(6.8, 3.65, -T / 2 - 1.25),
		Color = Color3.fromRGB(244, 240, 228),
	}, m)
	deko({
		Name = "Zeitungsstapel",
		Size = Vector3.new(2.0, 0.08, 0.72),
		CFrame = kcf * CFrame.new(6.8, 3.55, -T / 2 - 1.25),
		Color = Color3.fromRGB(150, 156, 170),
	}, m)
	local zeitungsschild = deko({
		Name = "Zeitungsschild",
		Size = Vector3.new(2.2, 0.8, 0.12),
		CFrame = kcf * CFrame.new(6.8, 2.6, -T / 2 - 1.76),
		Color = Color3.fromRGB(255, 230, 120),
	}, m)
	schrift(zeitungsschild, "ZEITUNG", Color3.fromRGB(60, 70, 110))
	-- Bistrotische mit Schirm auf dem Vorplatz
	for i, x in { -11, 11 } do
		local tisch = cf * CFrame.new(x, 0.32, 4.5)
		Deko.Sitzgruppe.bauen(m, tisch, Random.new(SAAT + i))
	end
	-- Laternen (mit Licht)
	parklaterne(m, (cf * CFrame.new(-16, 0, 1.5)).Position + Vector3.new(0, 0.32, 0), true)
	parklaterne(m, (cf * CFrame.new(16, 0, 1.5)).Position + Vector3.new(0, 0.32, 0), true)
	-- Briefkasten
	local kasten = briefkasten(m, cf, -7, 1, 125, Color3.fromRGB(240, 96, 104))
	table.insert(ergebnis.Briefkaesten, kasten)
	-- Wegpunkt ganz vorne auf dem Vorplatz: Verbindungen zum Gehweg laufen dann vor den Bistrotischen
	-- und mit Abstand am Briefkasten vorbei
	table.insert(ergebnis.Wegpunkte, (cf * CFrame.new(0, 0.82, -0.5)).Position)
	table.insert(ergebnis.Hindernisse, { x = kcf.X, z = kcf.Z, r = 14 })
end

-- Federwippe in Gelee-Form (Wackeltier auf einer Feder). cf: Boden.
local function federwippe(parent: Instance, cf: CFrame, farbe: Color3)
	saeule(
		(cf * CFrame.new(0, 0.6, 0)).Position,
		1.6,
		0.7,
		{ Name = "Feder", Color = FARBE.MetallHell, CanCollide = false },
		parent
	)
	kugel(
		(cf * CFrame.new(0, 2.3, 0)).Position,
		2.6,
		{ Name = "Geleetier", Color = farbe, Transparency = 0.15, Reflectance = 0.1 },
		parent
	)
	for _, s in { -1, 1 } do
		kugel(
			(cf * CFrame.new(s * 0.45, 2.9, -1.05)).Position,
			0.55,
			{ Name = "Auge", Color = FARBE.Weiss, CanCollide = false },
			parent
		)
		kugel(
			(cf * CFrame.new(s * 0.45, 2.9, -1.3)).Position,
			0.25,
			{ Name = "Pupille", Color = FARBE.Schwarz, CanCollide = false },
			parent
		)
	end
	deko({
		Name = "Griff",
		Size = Vector3.new(1.6, 0.25, 0.25),
		CFrame = cf * CFrame.new(0, 3.5, -0.6),
		Color = FARBE.Weiss,
	}, parent)
end

-- Klettergerüst: Würfel aus bunten Stangen. cf: Mitte am Boden.
local function klettergeruest(parent: Instance, cf: CFrame)
	local a = 3
	local h = 6
	local function P(x, y, z)
		return (cf * CFrame.new(x, y, z)).Position
	end
	for i, e in { { -a, -a }, { a, -a }, { a, a }, { -a, a } } do
		balken(
			P(e[1], -0.5, e[2]),
			P(e[1], h, e[2]),
			0.4,
			{ Name = "Kletterstange", Color = PASTELL_SPIEL[(i % 5) + 1], CanCollide = true },
			parent
		)
	end
	for _, y in { 2, 4, h } do
		balken(
			P(-a, y, -a),
			P(a, y, -a),
			0.3,
			{ Name = "Kletterstange", Color = FARBE.Weiss, CanCollide = true },
			parent
		)
		balken(P(-a, y, a), P(a, y, a), 0.3, { Name = "Kletterstange", Color = FARBE.Weiss, CanCollide = true }, parent)
		balken(
			P(-a, y, -a),
			P(-a, y, a),
			0.3,
			{ Name = "Kletterstange", Color = FARBE.Weiss, CanCollide = true },
			parent
		)
		balken(P(a, y, -a), P(a, y, a), 0.3, { Name = "Kletterstange", Color = FARBE.Weiss, CanCollide = true }, parent)
	end
	-- Netz oben als Plattform
	teil({
		Name = "Kletternetz",
		Size = Vector3.new(2 * a, 0.2, 2 * a),
		CFrame = cf * CFrame.new(0, h - 0.05, 0),
		Color = PASTELL_SPIEL[4],
		Material = Enum.Material.Fabric,
	}, parent)
end

-- Picknicktisch mit zwei Bänken. cf: Mitte am Boden, Tisch entlang X.
local function picknicktisch(parent: Instance, cf: CFrame)
	teil({
		Name = "Tischplatte",
		Size = Vector3.new(6, 0.35, 2.6),
		CFrame = cf * CFrame.new(0, 2.7, 0),
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, parent)
	for _, s in { -1, 1 } do
		teil({
			Name = "Picknickbank",
			Size = Vector3.new(6, 0.3, 1.1),
			CFrame = cf * CFrame.new(0, 1.6, s * 2.2),
			Color = FARBE.HolzHell,
			Material = Enum.Material.WoodPlanks,
		}, parent)
		deko({
			Name = "Tischbein",
			Size = Vector3.new(0.4, 3.2, 5.4),
			CFrame = cf * CFrame.new(s * 2.4, 1.1, 0),
			Color = FARBE.Holz,
			Material = Enum.Material.Wood,
		}, parent)
	end
end

-- Spielplatz mit Zaun, Rutsche, Schaukel, Sandkasten, Wippe, Karussell, Bänken, Bäumen
local function spielplatz(parent: Instance, ergebnis, rng: Random)
	local m = modell("Spielplatz", parent)
	local function V(x: number, z: number): Vector3
		return Vector3.new(x, BODEN, z)
	end
	local function cfAn(x: number, z: number, grad: number?): CFrame
		return CFrame.new(x, bodenWelt(x, z), z) * CFrame.Angles(0, math.rad(grad or 0), 0)
	end
	-- Zäune (Tore: Süden zum Ahornweg, Westen zum Lindenweg)
	lattenzaun(m, V(296.6, -586.6), V(321, -586.6))
	lattenzaun(m, V(331, -586.6), V(362.6, -586.6))
	hecke(m, V(362.6, -588), V(362.6, -633.4))
	hecke(m, V(364, -633.4), V(402.8, -633.4))
	hecke(m, V(402.8, -634), V(402.8, -682.8), 3.4)
	hecke(m, V(402.8, -682.8), V(297.2, -682.8), 3.4)
	hecke(m, V(297.2, -682.8), V(297.2, -642), 3.4)
	hecke(m, V(297.2, -632), V(297.2, -587.2), 3.4)
	-- Torbogen mit Schild am Südtor
	local torY = bodenWelt(326, -586.6)
	for _, x in { 321.4, 330.6 } do
		teil({
			Name = "Torpfosten",
			Size = Vector3.new(0.8, 8, 0.8),
			CFrame = CFrame.new(x, torY + 3.4, -586.6),
			Color = PASTELL_SPIEL[1],
		}, m)
		kugel(Vector3.new(x, torY + 7.6, -586.6), 1.1, { Name = "Pfostenkugel", Color = PASTELL_SPIEL[3] }, m)
	end
	local torSchild = teil({
		Name = "Spielplatzschild",
		Size = Vector3.new(9.6, 1.8, 0.3),
		CFrame = CFrame.new(326, torY + 6.6, -586.6) * CFrame.Angles(0, math.pi, 0),
		Color = PASTELL_SPIEL[2],
	}, m)
	schrift(torSchild, "Spielplatz", Color3.fromRGB(255, 255, 255))
	schrift(torSchild, "Spielplatz", Color3.fromRGB(255, 255, 255), Enum.NormalId.Back)
	-- Sandflächen
	local function sand(x0: number, x1: number, z0: number, z1: number)
		bodenPlatte(m, CFrame.new(0, BODEN, 0), x0, x1, z0, z1, 0.12, {
			Name = "Sandflaeche",
			Color = FARBE.Sand,
			Material = Enum.Material.Sand,
			CanCollide = true,
		})
	end
	sand(337, 353, -614, -592)
	sand(318, 332, -630, -620)
	-- Sandkasten
	teil({
		Name = "Sandkastenrand",
		Size = Vector3.new(12.8, 1.6, 10.8),
		CFrame = CFrame.new(312, BODEN - 0.2, -604),
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, m)
	teil({
		Name = "Sandkasten",
		Size = Vector3.new(12, 1.6, 10),
		CFrame = CFrame.new(312, BODEN - 0.3, -604),
		Color = FARBE.Sand,
		Material = Enum.Material.Sand,
	}, m)
	saeule(
		Vector3.new(309, BODEN + 0.9, -603),
		1,
		0.9,
		{ Name = "Eimer", Color = PASTELL_SPIEL[2], CanCollide = false },
		m
	)
	deko({
		Name = "Schaufel",
		Size = Vector3.new(0.2, 0.15, 2),
		CFrame = CFrame.new(314, BODEN + 0.55, -605) * CFrame.Angles(0, 0.6, 0),
		Color = PASTELL_SPIEL[1],
	}, m)
	-- Wege aus hellem Pflaster (Südtor -> Mitte -> Westtor)
	for _, w in
		{
			{ 323.5, 328.5, -619, -587.5 },
			{ 323.5, 337, -619, -615 },
			{ 333, 337, -639.5, -615 },
			{ 297.5, 337, -639.5, -634.5 },
		}
	do
		bodenPlatte(m, CFrame.new(0, BODEN, 0), w[1], w[2], w[3], w[4], 0.18, {
			Name = "Parkweg",
			Color = Color3.fromRGB(232, 222, 206),
			Material = Enum.Material.Cobblestone,
		})
	end
	-- Geräte
	rutsche(m, cfAn(345, -606, 180))
	klettergeruest(m, cfAn(372, -648, 15))
	picknicktisch(m, cfAn(318, -668, 0))
	Deko.Schaukel.bauen(m, cfAn(325, -625, 0), rng)
	wippe(m, cfAn(312, -650, 0))
	karussell(m, Vector3.new(384, bodenWelt(384, -660), -660))
	federwippe(m, cfAn(350, -652, 20), PASTELL_SPIEL[1])
	federwippe(m, cfAn(358, -658, -30), PASTELL_SPIEL[2])
	-- Bänke, Laternen, Bäume, Beet
	parkbank(m, cfAn(330, -676, 180), FARBE.HolzHell)
	parkbank(m, cfAn(304, -628, -90), FARBE.HolzHell)
	parkbank(m, cfAn(396, -668, 90), FARBE.HolzHell)
	parklaterne(m, V(338, -640), true)
	parklaterne(m, V(372, -672), true)
	for _, b in
		{
			{ 306, -674, 1.1 },
			{ 352, -675, 1 },
			{ 395, -676, 1.1 },
			{ 395, -644, 0.9 },
			{ 383, -677, 0.9 },
		}
	do
		baum(m, V(b[1], b[2]), b[3], rng)
	end
	-- zwei Gelee-Bäume als Blickfang (leuchten abends), an Stellen früherer Laubbäume
	geleebaum(m, V(306, -594), 0.9, false)
	geleebaum(m, V(338, -660), 0.85, true)
	blumenbeet(m, cfAn(342, -590), 10, 2, rng)
	blumenbeet(m, cfAn(358, -605), 4, 2, rng)
	-- (kein Punkt in der Nordost-Ecke: zwischen Klettergerüst, Karussell und Hecke gäbe es von
	-- dort keine freie Verbindung zu den anderen Punkten)
	for _, p in { { 330, -610 }, { 330, -640 }, { 350, -662 }, { 312, -662 }, { 326, -592 } } do
		table.insert(ergebnis.Wegpunkte, Vector3.new(p[1], bodenWelt(p[1], p[2]) + 0.5, p[2]))
	end
	table.insert(ergebnis.Hindernisse, { x = 350, z = -635, r = 52 })
end

----------------------------------------------------------------------
-- 8. Plan der Grundstücke und Prüfung gegen die Straßen
----------------------------------------------------------------------
-- Rechtecke in Weltkoordinaten. blick = Richtung zur Straße vor dem Haus:
-- "S" (+Z), "N" (-Z), "O" (+X), "W" (-X). Alle liegen mindestens 16 Studs von jeder
-- Straßenmitte entfernt (Fahrbahn 9 + Gehweg 6 + 1).

local GRUNDSTUECKE = {
	-- Block Nordwest (zwischen Ahornweg und Zonenrand, westlich vom Lindenweg)
	{ x0 = 160, x1 = 196, z0 = -642, z1 = -586, blick = "S" },
	{ x0 = 196, x1 = 230, z0 = -642, z1 = -586, blick = "S" },
	{ x0 = 230, x1 = 264, z0 = -642, z1 = -586, blick = "S" },
	{ x0 = 160, x1 = 264, z0 = -681, z1 = -642, blick = "O" },
	{ x0 = 160, x1 = 264, z0 = -720, z1 = -681, blick = "O" },
	-- Block Nordost (östlich vom Birkenweg)
	{ x0 = 436, x1 = 520, z0 = -720, z1 = -680, blick = "W" },
	{ x0 = 436, x1 = 520, z0 = -680, z1 = -640, blick = "W" },
	{ x0 = 436, x1 = 478, z0 = -640, z1 = -586, blick = "S" },
	{ x0 = 478, x1 = 520, z0 = -640, z1 = -586, blick = "S" },
	-- Block Südwest (südlich vom Ahornweg, westlich vom Lindenweg)
	{ x0 = 162, x1 = 196, z0 = -554, z1 = -498, blick = "N" },
	{ x0 = 196, x1 = 230, z0 = -554, z1 = -498, blick = "N" },
	{ x0 = 230, x1 = 264, z0 = -554, z1 = -498, blick = "N" },
	{ x0 = 160, x1 = 264, z0 = -498, z1 = -459, blick = "O" },
	{ x0 = 160, x1 = 264, z0 = -459, z1 = -420, blick = "O" },
	-- Block Süd-Mitte (zwischen Linden- und Birkenweg)
	{ x0 = 296, x1 = 350, z0 = -554, z1 = -509, blick = "W" },
	{ x0 = 296, x1 = 350, z0 = -509, z1 = -464.5, blick = "W" },
	{ x0 = 296, x1 = 350, z0 = -464.5, z1 = -420, blick = "W" },
	{ x0 = 350, x1 = 404, z0 = -554, z1 = -509, blick = "O" },
	{ x0 = 350, x1 = 404, z0 = -509, z1 = -464.5, blick = "O" },
	{ x0 = 350, x1 = 404, z0 = -464.5, z1 = -420, blick = "O" },
	-- Block Südost (östlich vom Birkenweg)
	{ x0 = 436, x1 = 478, z0 = -554, z1 = -500, blick = "N" },
	{ x0 = 478, x1 = 520, z0 = -554, z1 = -500, blick = "N" },
	{ x0 = 436, x1 = 520, z0 = -500, z1 = -460, blick = "W" },
	{ x0 = 436, x1 = 520, z0 = -460, z1 = -421, blick = "W" },
}

-- Kiosk an der Ecke Ahornweg/Birkenweg, dahinter und daneben der Spielplatz
local KIOSK = { x0 = 364, x1 = 404, z0 = -632, z1 = -586, blick = "S" }
local SPIELPLATZ = { x0 = 296, x1 = 404, z0 = -684, z1 = -586 }

local VORNE = 15 -- Abstand der Hausfront von der Grundstücks-Vorderkante

-- Rahmen eines Grundstücks: Ursprung Mitte Vorderkante, -Z zur Straße. Liefert cf, Breite, Tiefe.
local function grundstuecksRahmen(g): (CFrame, number, number)
	local cx, cz = (g.x0 + g.x1) / 2, (g.z0 + g.z1) / 2
	local fx, fz, lx, lz, breite, tiefe
	if g.blick == "S" then
		fx, fz, lx, lz, breite, tiefe = cx, g.z1, 0, 1, g.x1 - g.x0, g.z1 - g.z0
	elseif g.blick == "N" then
		fx, fz, lx, lz, breite, tiefe = cx, g.z0, 0, -1, g.x1 - g.x0, g.z1 - g.z0
	elseif g.blick == "O" then
		fx, fz, lx, lz, breite, tiefe = g.x1, cz, 1, 0, g.z1 - g.z0, g.x1 - g.x0
	else
		fx, fz, lx, lz, breite, tiefe = g.x0, cz, -1, 0, g.z1 - g.z0, g.x1 - g.x0
	end
	local pos = Vector3.new(fx, BODEN, fz)
	return CFrame.lookAt(pos, pos + Vector3.new(lx, 0, lz)), breite, tiefe
end

-- Wie weit darf etwas an (x, z) höchstens an eine Straße heran? Liefert den Abstand zur
-- verbotenen Zone (negativ = steht auf Fahrbahn oder Gehweg).
local function strassenFreiheit(x: number, z: number): number
	local ok, strasse, d = pcall(Weltkarte.naechsteStrasse, x, z, 40)
	if not ok or not strasse then
		return math.huge
	end
	if strasse.nurKarte then
		return math.huge
	end
	-- vorsichtig: mindestens 15 Studs um jede Straßenmitte frei halten (auch ohne Gehweg)
	local halb = math.max(strasse.breite / 2 + (if strasse.gehweg then 6 else 0), STRASSEN_ABSTAND)
	return d - halb
end

-- Oberkante des Gehwegs bei (x, z): Fahrbahnhöhe der nächsten Straße plus Bordsteinhöhe
local BORD_HOEHE = (Weltkarte.STRASSE and Weltkarte.STRASSE.bordHoehe) or 0.35
local function gehwegOben(x: number, z: number): number
	local ok, strasse, _, fahrbahnY = pcall(Weltkarte.naechsteStrasse, x, z, 20)
	if ok and strasse and type(fahrbahnY) == "number" then
		return fahrbahnY + BORD_HOEHE
	end
	return bodenWelt(x, z) + BORD_HOEHE
end

-- Prüft ein Rechteck (Welt) auf Abstand zu allen Straßen. Liefert den kleinsten Abstand.
local function rechteckFreiheit(g): number
	local minimum = math.huge
	local nx = math.max(1, math.ceil((g.x1 - g.x0) / 2))
	local nz = math.max(1, math.ceil((g.z1 - g.z0) / 2))
	for i = 0, nx do
		local x = g.x0 + (g.x1 - g.x0) * i / nx
		minimum = math.min(minimum, strassenFreiheit(x, g.z0), strassenFreiheit(x, g.z1))
	end
	for k = 0, nz do
		local z = g.z0 + (g.z1 - g.z0) * k / nz
		minimum = math.min(minimum, strassenFreiheit(g.x0, z), strassenFreiheit(g.x1, z))
	end
	return minimum
end

-- Liegt eine Kante (Weltpunkte a, b) an einer Straße? (dann weißer Zaun statt Holzzaun)
local function kanteAnStrasse(a: Vector3, b: Vector3): boolean
	for _, t in { 0.25, 0.5, 0.75 } do
		local p = a:Lerp(b, t)
		if strassenFreiheit(p.X, p.Z) < 8 then
			return true
		end
	end
	return false
end

-- Register der schon gebauten Grundstücksgrenzen, damit gemeinsame Grenzen nur einen Zaun bekommen.
-- Schlüssel: Achse + Koordinate der Linie; Wert: Liste belegter Abschnitte.
local function freieAbschnitte(register, a: Vector3, b: Vector3): { { Vector3 } }
	local entlangX = math.abs(a.Z - b.Z) < 0.01
	local schluessel = if entlangX
		then "z" .. tostring(math.floor(a.Z * 2 + 0.5))
		else "x" .. tostring(math.floor(a.X * 2 + 0.5))
	local u0 = if entlangX then math.min(a.X, b.X) else math.min(a.Z, b.Z)
	local u1 = if entlangX then math.max(a.X, b.X) else math.max(a.Z, b.Z)
	local belegt = register[schluessel]
	if not belegt then
		belegt = {}
		register[schluessel] = belegt
	end
	-- freie Teile von [u0, u1] bestimmen
	local frei = { { u0, u1 } }
	for _, iv in belegt do
		local neu = {}
		for _, f in frei do
			if iv[2] <= f[1] or iv[1] >= f[2] then
				table.insert(neu, f)
			else
				if iv[1] > f[1] then
					table.insert(neu, { f[1], iv[1] })
				end
				if iv[2] < f[2] then
					table.insert(neu, { iv[2], f[2] })
				end
			end
		end
		frei = neu
	end
	table.insert(belegt, { u0, u1 })
	local ergebnis = {}
	for _, f in frei do
		if f[2] - f[1] > 1.5 then
			if entlangX then
				table.insert(ergebnis, { Vector3.new(f[1], BODEN, a.Z), Vector3.new(f[2], BODEN, a.Z) })
			else
				table.insert(ergebnis, { Vector3.new(a.X, BODEN, f[1]), Vector3.new(a.X, BODEN, f[2]) })
			end
		end
	end
	return ergebnis
end

-- Belegte Flächen auf einem Grundstück (lokale Rechtecke), damit sich nichts überschneidet
local function belegungNeu(breite: number, tiefe: number)
	return { breite = breite, tiefe = tiefe, liste = {} }
end

local function belege(b, x0: number, x1: number, z0: number, z1: number)
	table.insert(
		b.liste,
		{ x0 = math.min(x0, x1), x1 = math.max(x0, x1), z0 = math.min(z0, z1), z1 = math.max(z0, z1) }
	)
end

local function istFrei(b, x0: number, x1: number, z0: number, z1: number, rand: number): boolean
	if x0 < -b.breite / 2 + rand or x1 > b.breite / 2 - rand or z0 < rand or z1 > b.tiefe - rand then
		return false
	end
	for _, r in b.liste do
		if x0 < r.x1 + rand and x1 > r.x0 - rand and z0 < r.z1 + rand and z1 > r.z0 - rand then
			return false
		end
	end
	return true
end

-- Sucht einen freien Platz für ein Rechteck b x t in einem Bereich (lokal). Liefert x, z oder nil.
local function suchePlatz(bel, rng: Random, b: number, t: number, zMin: number, zMax: number, rand: number)
	for _ = 1, 30 do
		local x = rng:NextNumber(-bel.breite / 2 + b / 2, bel.breite / 2 - b / 2)
		local z = rng:NextNumber(zMin + t / 2, math.max(zMin + t / 2, zMax - t / 2))
		if istFrei(bel, x - b / 2, x + b / 2, z - t / 2, z + t / 2, rand) then
			belege(bel, x - b / 2, x + b / 2, z - t / 2, z + t / 2)
			return x, z
		end
	end
	return nil, nil
end

-- Baut ein ganzes Grundstück mit Haus, Garten, Zäunen und Briefkasten.
local function baueGrundstueck(
	parent: Instance,
	g,
	nr: number,
	typName: string,
	index: number,
	rng: Random,
	ergebnis,
	register
)
	local cf, W, D = grundstuecksRahmen(g)
	local typ = Typen[typName]
	local haus = modell("Haus" .. nr, parent)
	haus:SetAttribute("HausNr", nr)
	haus:SetAttribute("Haustyp", typName)

	-- Seite der Einfahrt: weg von einer Seitenstraße (Eckgrundstück), sonst zufällig
	local links = (cf * CFrame.new(-W / 2, 0, D / 2)).Position
	local rechts = (cf * CFrame.new(W / 2, 0, D / 2)).Position
	local s = if rng:NextNumber() < 0.5 then 1 else -1
	if strassenFreiheit(links.X, links.Z) < 20 then
		s = 1
	elseif strassenFreiheit(rechts.X, rechts.Z) < 20 then
		s = -1
	end

	-- Lage des Hauses quer zur Straße
	-- Einfahrt 8,5 breit an der Seite s; bei der Garage genau vor dem Tor
	local einfahrtU = if typ.garage then W / 2 - 7.3 else W / 2 - 5.25
	local hx
	if typ.garage then
		hx = s * (einfahrtU - 15.3)
	else
		local u0 = -(W / 2 - 1.2) + typ.links
		local u1 = (einfahrtU - 4.25 - 0.8) - typ.rechts
		hx = s * (u0 + u1) / 2
	end
	local hcf = cf * CFrame.new(hx, 0, VORNE + typ.T / 2)
	local farbe = HAUS_FARBEN[(nr * 3 + rng:NextInteger(0, 2)) % #HAUS_FARBEN + 1]
	local info = typ.bauen(haus, hcf, {
		s = s,
		nr = nr,
		farbe = farbe,
		dach = waehle(rng, DACH_FARBEN),
		tuer = waehle(rng, TUER_FARBEN),
		laeden = waehle(rng, LADEN_FARBEN),
		licht = index % 6 == 3,
		variante = rng:NextInteger(1, 2),
	})
	local bel = belegungNeu(W, D)
	local hausLinks = if s == 1 then hx - typ.links else hx - typ.rechts
	local hausRechts = if s == 1 then hx + typ.rechts else hx + typ.links
	local stufenZ = VORNE + typ.T / 2 + info.vorne
	belege(bel, hausLinks, hausRechts, stufenZ - 0.5, VORNE + typ.T + 1.5)

	-- Einfahrt (Beton, Oberkante wie der Gehweg)
	local dx0, dx1 = s * (einfahrtU - 4.25), s * (einfahrtU + 4.25)
	if dx0 > dx1 then
		dx0, dx1 = dx1, dx0
	end
	local einfahrtEnde = if typ.garage then VORNE else VORNE + 10
	local mitteX = (dx0 + dx1) / 2
	if rng:NextNumber() < 0.3 then
		for _, sx in { -1, 1 } do
			bodenPlatte(haus, cf, mitteX + sx * 2.6 - 1.3, mitteX + sx * 2.6 + 1.3, -1, einfahrtEnde, 0.3, {
				Name = "Einfahrt",
				Color = FARBE.Beton,
				Material = Enum.Material.Concrete,
			})
		end
	else
		bodenPlatte(haus, cf, dx0, dx1, -1, einfahrtEnde, 0.3, {
			Name = "Einfahrt",
			Color = FARBE.Beton,
			Material = Enum.Material.Concrete,
		})
	end
	belege(bel, dx0, dx1, -1, einfahrtEnde)
	local parkPos = (cf * CFrame.new(mitteX, 0.3, 7)).Position
	table.insert(ergebnis.Parkplaetze, {
		cf = CFrame.lookAt(parkPos, parkPos - cf.LookVector),
		art = AUTO_ARTEN[(nr % #AUTO_ARTEN) + 1],
	})
	table.insert(
		ergebnis.Pflaster,
		{ cf = cf * CFrame.new(mitteX, 0, (einfahrtEnde - 1) / 2), groesse = Vector3.new(8.5, 1, einfahrtEnde + 1) }
	)
	table.insert(ergebnis._muendungen, { pos = (cf * CFrame.new(mitteX, 0, -1)).Position })
	table.insert(ergebnis._oeffnungen, { pos = (cf * CFrame.new(mitteX, 0, -1)).Position, halb = 4.25 })

	-- Weg zur Haustür
	local px = hx + info.tuerX
	if rng:NextNumber() < 0.5 then
		bodenPlatte(haus, cf, px - 1.6, px + 1.6, -1, stufenZ + 0.3, 0.25, {
			Name = "Hausweg",
			Color = Color3.fromRGB(226, 214, 200),
			Material = Enum.Material.Cobblestone,
		})
	else
		local n = math.max(2, math.floor((stufenZ + 1) / 2.1))
		for i = 1, n do
			local z = -0.2 + (stufenZ - 0.6) * (i - 0.5) / n
			local y = bodenLokal(cf, px, z)
			saeule((cf * CFrame.new(px + (if i % 2 == 0 then 0.3 else -0.3), y + 0.05, z)).Position, 0.5, 2.2, {
				Name = "Trittplatte",
				Color = Color3.fromRGB(222, 212, 204),
				Material = Enum.Material.Slate,
				CanCollide = true,
			}, haus)
		end
	end
	belege(bel, px - 1.7, px + 1.7, -1, stufenZ)
	table.insert(
		ergebnis.Pflaster,
		{ cf = cf * CFrame.new(px, 0, (stufenZ - 1) / 2), groesse = Vector3.new(3.2, 1, stufenZ + 1) }
	)
	-- Wegpunkte: vor der Treppe und mitten auf dem Gehweg genau vor dem Weg. So führt die
	-- Verbindung zum Haus gerade durch die Zaunlücke (ein Punkt dicht hinter dem Zaun würde
	-- schräge Verbindungen an Zaunpfosten und Briefkasten vorbei erzeugen).
	do
		local p = cf * Vector3.new(px, 0, stufenZ - 0.5)
		table.insert(ergebnis.Wegpunkte, Vector3.new(p.X, bodenWelt(p.X, p.Z) + 0.5, p.Z))
	end
	table.insert(ergebnis._oeffnungen, { pos = (cf * CFrame.new(px, 0, -1)).Position, halb = 1.9 })
	local vorWeg = cf * Vector3.new(px, 0, -4)
	table.insert(ergebnis.Wegpunkte, Vector3.new(vorWeg.X, gehwegOben(vorWeg.X, vorWeg.Z) + 0.5, vorWeg.Z))

	-- Briefkasten neben dem Weg, auf der Seite ohne Einfahrt
	local ms = -s
	if math.abs(px + ms * 2.9) > W / 2 - 1.2 then
		ms = s
	end
	local mx = px + ms * 2.9
	local kasten = briefkasten(haus, cf, mx, 1.2, nr, waehle(rng, LADEN_FARBEN))
	table.insert(ergebnis.Briefkaesten, kasten)
	belege(bel, mx - 1, mx + 1, -1, 2)

	-- Zaun vorne mit Lücken für Einfahrt und Weg (samt Briefkasten)
	local luecken = {
		{ dx0 - 0.3, dx1 + 0.3 },
		{ math.min(px - 1.9, mx - 1.1), math.max(px + 1.9, mx + 1.1) },
	}
	table.sort(luecken, function(a, b)
		return a[1] < b[1]
	end)
	local start = -W / 2 + 0.45
	local function zaunStueck(x0: number, x1: number)
		if x1 - x0 >= 1.5 then
			lattenzaun(haus, cf * Vector3.new(x0, 0, 0.6), cf * Vector3.new(x1, 0, 0.6))
		end
	end
	for _, l in luecken do
		zaunStueck(start, l[1])
		start = math.max(start, l[2])
	end
	zaunStueck(start, W / 2 - 0.45)

	-- Seiten und Rückseite: an Straßen weißer Zaun, sonst Hecke (vorne) und Holzzaun (hinten)
	local seiten = {
		{ a = Vector3.new(-W / 2, 0, 0.6), b = Vector3.new(-W / 2, 0, D), seite = true },
		{ a = Vector3.new(W / 2, 0, 0.6), b = Vector3.new(W / 2, 0, D), seite = true },
		{ a = Vector3.new(-W / 2, 0, D), b = Vector3.new(W / 2, 0, D), seite = false },
	}
	for _, k in seiten do
		local wa, wb = cf * k.a, cf * k.b
		if kanteAnStrasse(wa, wb) then
			-- 0,6 nach innen versetzt
			local innen = (cf * Vector3.new(0, 0, D / 2) - (wa + wb) / 2)
			innen = Vector3.new(innen.X, 0, innen.Z).Unit * 0.6
			-- vorne (bis zur Hausfront) Lattenzaun, dahinter eine hohe Hecke
			local knick = cf * Vector3.new(k.a.X, 0, VORNE - 1)
			if k.seite then
				lattenzaun(haus, wa + innen, knick + innen)
				-- Steht das Haus dicht an dieser Seite, schließt seine Wand die Grenze, und die Hecke
				-- beginnt erst hinter dem Haus (sonst wüchse sie durch Sockel und Wand)
				local luecke = if k.a.X < 0 then hausLinks + W / 2 else W / 2 - hausRechts
				local heckeStart = knick
				if luecke < 3 then
					heckeStart = cf * Vector3.new(k.a.X, 0, VORNE + typ.T + 1)
				end
				hecke(haus, heckeStart + innen * 2, wb + innen * 2, 3.4)
			else
				hecke(haus, wa + innen * 2, wb + innen * 2, 3.4)
			end
		else
			-- Stücke im Vorgartenbereich (nahe einer Straße) als Hecke, dahinter Holzzaun
			local teile = {}
			local laenge = (wb - wa).Magnitude
			local n = math.max(1, math.ceil(laenge))
			local startT, startArt = 0, nil
			for i = 0, n do
				local t = i / n
				local p = wa:Lerp(wb, t)
				local art = if strassenFreiheit(p.X, p.Z) < VORNE then "Hecke" else "Holz"
				if startArt == nil then
					startArt = art
				elseif art ~= startArt then
					table.insert(teile, { wa:Lerp(wb, startT), p, startArt })
					startT, startArt = t, art
				end
			end
			table.insert(teile, { wa:Lerp(wb, startT), wb, startArt })
			for _, t in teile do
				for _, ab in freieAbschnitte(register, t[1], t[2]) do
					if t[3] == "Hecke" then
						-- Hintere Ecke an einer Straße: dort beginnt der Lattenzaun des Nachbarn,
						-- die Hecke endet 1,3 Studs vorher
						local a1, b1 = ab[1], ab[2]
						if not k.seite and (b1 - a1).Magnitude > 4 then
							local richtung = (b1 - a1).Unit
							if strassenFreiheit(a1.X, a1.Z) < 3 then
								a1 += richtung * 1.3
							end
							if strassenFreiheit(b1.X, b1.Z) < 3 then
								b1 -= richtung * 1.3
							end
						end
						hecke(haus, a1, b1, 2.8)
					else
						holzzaun(haus, ab[1], ab[2])
					end
				end
			end
		end
	end

	-- Garten: Beet vor dem Haus, Büsche, Bäume und Deko
	local function amBoden(x: number, z: number, grad: number?): CFrame
		return cf * CFrame.new(x, bodenLokal(cf, x, z), z) * CFrame.Angles(0, math.rad(grad or 0), 0)
	end
	do
		local bb = rng:NextNumber(5, 8)
		local bx, bz = suchePlatz(bel, rng, bb, 2.2, 3, VORNE - 1, 1)
		if bx then
			blumenbeet(haus, amBoden(bx, bz), bb, 2.2, rng)
		end
	end
	for _, sx in { -1, 1 } do
		local x = (if sx < 0 then hausLinks else hausRechts) + sx * 1.6
		local z = VORNE + 1.5
		if istFrei(bel, x - 1, x + 1, z - 1, z + 1, 0.3) then
			belege(bel, x - 1, x + 1, z - 1, z + 1)
			kugel((amBoden(x, z) * CFrame.new(0, 0.9, 0)).Position, 2.6, {
				Name = "Busch",
				Color = if sx < 0 then FARBE.Hecke else FARBE.LaubDunkel,
				CanCollide = false,
			}, haus)
		end
	end
	-- Bäume: einer vorne (klein, wenn Platz), ein bis zwei hinten
	local function setzeBaum(gMin: number, gMax: number, zMin: number, zMax: number)
		local gr = rng:NextNumber(gMin, gMax)
		local r = 6.4 * gr
		local x, z = suchePlatz(bel, rng, 2 * r, 2 * r, zMin, zMax, 0.6)
		if x then
			baum(haus, cf * Vector3.new(x, 0, z), gr, rng)
		end
	end
	if rng:NextNumber() < 0.6 then
		setzeBaum(0.65, 0.8, 1, VORNE + 6)
	end
	local hinten = VORNE + typ.T + 2
	for _ = 1, rng:NextInteger(1, 2) + (if D > 70 then 1 else 0) do
		setzeBaum(0.85, 1.2, hinten, D)
	end
	-- Gartendeko: zwei verschiedene Dinge hinter dem Haus. An den Grenzen stehen Hecken (an Straßen
	-- 1,2 nach innen versetzt, mit Ballen bis etwa 2,6) und Zäune; dort bleibt ein Streifen frei,
	-- damit keine Deko in einer Hecke steckt.
	for _, k in seiten do
		local streifen = if kanteAnStrasse(cf * k.a, cf * k.b) then 2 else 0.5
		if k.seite then
			belege(bel, k.a.X, k.a.X - math.sign(k.a.X) * streifen, hinten, D)
		else
			belege(bel, -W / 2, W / 2, D - streifen, D)
		end
	end
	local namen = table.clone(DEKO_NAMEN)
	for i = #namen, 2, -1 do
		local k = rng:NextInteger(1, i)
		namen[i], namen[k] = namen[k], namen[i]
	end
	local gesetzt = 0
	for _, name in namen do
		if gesetzt >= 2 then
			break
		end
		local d = Deko[name]
		local x, z = suchePlatz(bel, rng, d.b, d.t, hinten, D, 1)
		if x then
			local ok, fehler = pcall(d.bauen, haus, amBoden(x, z, if rng:NextNumber() < 0.5 then 0 else 180), rng)
			if not ok then
				warn("[Wackelhausen] Deko " .. name .. " fehlgeschlagen: " .. tostring(fehler))
			end
			gesetzt += 1
		end
	end
	local mitte = cf * Vector3.new(0, 0, D / 2)
	table.insert(ergebnis.Hindernisse, { x = mitte.X, z = mitte.Z, r = math.min(W, D) / 2 })
	return haus
end

-- Passt ein Haustyp auf ein Grundstück der Breite W?
local function passt(typ, W: number): boolean
	if typ.garage then
		return W >= 34
	end
	return typ.links + typ.rechts <= W - 11.5
end

-- Haustyp für jedes Grundstück: abwechslungsreich (nie zweimal derselbe nebeneinander,
-- seltene Typen bevorzugt), nur Typen, die passen.
local function verteileTypen(rng: Random): { string }
	local liste = {}
	local anzahl = {}
	local vorher = nil
	for i, g in GRUNDSTUECKE do
		local _, W = grundstuecksRahmen(g)
		local bester, besterWert = nil, math.huge
		for _, name in TYP_NAMEN do
			if passt(Typen[name], W) and name ~= vorher then
				local wert = (anzahl[name] or 0) + rng:NextNumber() * 1.5
				if wert < besterWert then
					bester, besterWert = name, wert
				end
			end
		end
		bester = bester or "Garagenhaus"
		liste[i] = bester
		anzahl[bester] = (anzahl[bester] or 0) + 1
		vorher = bester
	end
	return liste
end

----------------------------------------------------------------------
-- 9. Parkplätze am Straßenrand (längs, rechts in Fahrtrichtung)
----------------------------------------------------------------------

local RAND_STRASSEN = { "Ahornweg", "Lindenweg", "Birkenweg", "Kastanienweg" }

local function randParkplaetze(rng: Random, muendungen, anzahlZiel: number)
	-- Kreuzungen und Enden, an denen nicht geparkt wird
	local sperren = {}
	for _, id in
		{
			"LindenKreuz",
			"BirkenKreuz",
			"LindenNord",
			"BirkenNord",
			"HausenWest",
			"HausenSued",
			"AhornOst",
			"LindenSued",
		}
	do
		local k = Weltkarte.Knoten and Weltkarte.Knoten[id]
		if k then
			table.insert(sperren, Vector3.new(k.x, 0, k.z))
		end
	end
	local kandidaten = {}
	for _, id in RAND_STRASSEN do
		local strasse = Weltkarte.strasse(id)
		if strasse and strasse.punkte and #strasse.punkte >= 2 then
			local p = strasse.punkte
			for i = 4, #p - 4, 3 do
				local a, b = p[i - 1], p[i + 1]
				local richtung = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
				if richtung.Magnitude > 0.1 then
					richtung = richtung.Unit
					local rechts = Vector3.new(-richtung.Z, 0, richtung.X)
					for _, seite in { 1, -1 } do
						local pos = Vector3.new(p[i].X, p[i].Y, p[i].Z) + rechts * seite * 5.6
						local gut = true
						for _, sp in sperren do
							if (Vector3.new(pos.X, 0, pos.Z) - sp).Magnitude < 26 then
								gut = false
								break
							end
						end
						if gut then
							for _, m in muendungen do
								if (Vector3.new(pos.X - m.pos.X, 0, pos.Z - m.pos.Z)).Magnitude < 12 then
									gut = false
									break
								end
							end
						end
						if gut then
							table.insert(kandidaten, { pos = pos, blick = richtung * seite })
						end
					end
				end
			end
		end
	end
	-- zufällig auswählen, mit Abstand zueinander
	local gewaehlt = {}
	for _ = 1, 200 do
		if #gewaehlt >= anzahlZiel or #kandidaten == 0 then
			break
		end
		local k = kandidaten[rng:NextInteger(1, #kandidaten)]
		local frei = true
		for _, g in gewaehlt do
			if (g.pos - k.pos).Magnitude < 30 then
				frei = false
				break
			end
		end
		if frei then
			table.insert(gewaehlt, k)
		end
	end
	local ergebnis = {}
	for i, k in gewaehlt do
		table.insert(ergebnis, {
			cf = CFrame.lookAt(k.pos, k.pos + k.blick),
			art = AUTO_ARTEN[(i % #AUTO_ARTEN) + 1],
		})
	end
	return ergebnis
end

-- Wegpunkte mitten auf den Gehwegen (12 Studs neben der Straßenmitte, alle 32 Studs, beide Seiten).
-- Sie verbinden die Hauswege und den Spielplatz miteinander. Punkte, die auf einer kreuzenden
-- Fahrbahn lägen, entfallen; die Bewohner gehen dort von Ecke zu Ecke über die Straße.
local function gehwegWegpunkte(): { Vector3 }
	local punkte = {}
	for _, id in RAND_STRASSEN do
		local strasse = Weltkarte.strasse(id)
		if strasse and strasse.gehweg and strasse.punkte and #strasse.punkte >= 3 then
			local p = strasse.punkte
			local quer = strasse.breite / 2 + 3
			for i = 2, #p - 1, 8 do
				local richtung = Vector3.new(p[i + 1].X - p[i - 1].X, 0, p[i + 1].Z - p[i - 1].Z)
				if richtung.Magnitude > 0.1 then
					richtung = richtung.Unit
					local rechts = Vector3.new(-richtung.Z, 0, richtung.X)
					for _, seite in { 1, -1 } do
						local pos = Vector3.new(p[i].X, 0, p[i].Z) + rechts * (seite * quer)
						local ok, andere, abstand = pcall(Weltkarte.naechsteStrasse, pos.X, pos.Z, 20)
						local aufFahrbahn = ok
							and andere ~= nil
							and andere ~= strasse
							and type(abstand) == "number"
							and abstand < andere.breite / 2 + 0.5
						local inZone = pos.X > 158 and pos.X < 522 and pos.Z > -722 and pos.Z < -418
						if inZone and not aufFahrbahn then
							table.insert(punkte, Vector3.new(pos.X, p[i].Y + BORD_HOEHE + 0.5, pos.Z))
						end
					end
				end
			end
		end
	end
	return punkte
end

----------------------------------------------------------------------
-- 10. bauen()
----------------------------------------------------------------------

-- Für Tests und andere Module: der Plan (nur lesen)
Wackelhausen.GRUNDSTUECKE = GRUNDSTUECKE
Wackelhausen.KIOSK = KIOSK
-- Dünne Bodenplatten (Sandfläche, Parkweg, Kiosk-Vorplatz, Beete, Beckenränder ...): Darunter soll kein
-- Gras wachsen, sonst stechen die Halme durch. Jede Platte wird als waagrechte Pflaster-Fläche gemeldet
-- (Mitte, Drehung nur um die Hochachse, Größe der beiden flachen Seiten).
local DUENNE_PLATTEN = {
	Sandflaeche = true,
	Parkweg = true,
	Vorplatz = true,
	Kiosksockel = true,
	Sandkasten = true,
	Sandkastenrand = true,
	Drehscheibe = true,
	Beeterde = true,
	Beetrand = true,
	Beckenrand = true,
}
local function plattenAlsPflaster(wurzel: Instance, namen: { [string]: boolean }, liste: { any })
	for _, teil in wurzel:GetDescendants() do
		if not (teil:IsA("BasePart") and namen[teil.Name]) then
			continue
		end
		local cf, g = teil.CFrame, teil.Size
		local achsen = { { cf.RightVector, g.X }, { cf.UpVector, g.Y }, { cf.LookVector, g.Z } }
		-- die Achse, die am meisten nach oben zeigt, ist die Dicke; die anderen beiden liegen flach
		local dicke, beste = 1, -1
		for i, a in achsen do
			if math.abs(a[1].Y) > beste then
				dicke, beste = i, math.abs(a[1].Y)
			end
		end
		local flach = {}
		for i, a in achsen do
			if i ~= dicke then
				table.insert(flach, a)
			end
		end
		local r = flach[1][1]
		if r.X * r.X + r.Z * r.Z > 1e-6 then
			local winkel = math.atan2(-r.Z, r.X) -- CFrame.Angles(0, w, 0).RightVector = (cos w, 0, -sin w)
			table.insert(liste, {
				cf = CFrame.new(teil.Position) * CFrame.Angles(0, winkel, 0),
				groesse = Vector3.new(flach[1][2], 1, flach[2][2]),
			})
		end
	end
end

-- Laternen baut Strassen.luau vor den Orten, ohne die Gartentore und Einfahrten zu kennen. Steht eine
-- genau vor einem Tor oder einer Einfahrt, rückt sie ein Stück den Gehweg entlang (gleiche Straße, gleicher
-- Abstand zur Fahrbahn, nicht auf einen Wegpunkt, Briefkasten oder anderen Pfosten). Liefert die Anzahl.
local LATERNE_LUFT = 2.2 -- so viel Platz bleibt mindestens zwischen Laterne und Rand der Öffnung
local function laternenFreiraeumen(ordner: Instance, ergebnis): number
	local strassen = ordner:FindFirstChild("Strassen")
	local oeffnungen = ergebnis._oeffnungen
	if not strassen or type(oeffnungen) ~= "table" or #oeffnungen == 0 then
		return 0
	end
	-- feste Punkte, denen eine verschobene Laterne nicht zu nahe kommen darf
	local PFOSTEN_NAMEN =
		{ Mast = true, Pfosten = true, Sockel = true, Pfahl = true, Leitpfosten = true, Begrenzungsstein = true }
	local pfosten: { Vector3 } = {}
	for _, teil in strassen:GetDescendants() do
		if teil:IsA("BasePart") and PFOSTEN_NAMEN[teil.Name] then
			table.insert(pfosten, teil.Position)
		end
	end
	for _, b in ergebnis.Briefkaesten do
		if typeof(b) == "Instance" and b:IsA("BasePart") then
			table.insert(pfosten, b.Position)
		end
	end
	local function vorOeffnung(x: number, z: number): boolean
		for _, o in oeffnungen do
			local dx, dz = x - o.pos.X, z - o.pos.Z
			local r = o.halb + LATERNE_LUFT
			if dx * dx + dz * dz < r * r then
				return true
			end
		end
		return false
	end
	local function platzFrei(x: number, z: number, eigene: Vector3): boolean
		if vorOeffnung(x, z) then
			return false
		end
		for _, p in pfosten do
			local dx, dz = x - p.X, z - p.Z
			local ex, ez = p.X - eigene.X, p.Z - eigene.Z
			if dx * dx + dz * dz < 2.5 * 2.5 and ex * ex + ez * ez > 0.5 then
				return false
			end
		end
		for _, w in ergebnis.Wegpunkte do
			local dx, dz = x - w.X, z - w.Z
			if dx * dx + dz * dz < 2.2 * 2.2 then
				return false
			end
		end
		return true
	end
	local anzahl = 0
	for _, m in strassen:GetDescendants() do
		if not (m:IsA("Model") and m.Name == "Laterne") then
			continue
		end
		local sockel = m:FindFirstChild("Sockel")
		local lampe = m:FindFirstChild("Lampe")
		if not (sockel and lampe and sockel:IsA("BasePart") and lampe:IsA("BasePart")) then
			continue
		end
		local fuss = sockel.Position
		if not vorOeffnung(fuss.X, fuss.Z) then
			continue
		end
		local arm = Vector3.new(lampe.Position.X - fuss.X, 0, lampe.Position.Z - fuss.Z)
		local okS, strasse, abstand = pcall(Weltkarte.naechsteStrasse, fuss.X, fuss.Z, 30)
		if arm.Magnitude < 0.1 or not okS or not strasse or type(abstand) ~= "number" then
			continue
		end
		arm = arm.Unit
		local entlang = Vector3.new(-arm.Z, 0, arm.X)
		for _, d in { 5, -5, 6.5, -6.5, 8, -8, 10, -10, 12, -12 } do
			local x, z = fuss.X + entlang.X * d, fuss.Z + entlang.Z * d
			local okN, strasseN, abstandN = pcall(Weltkarte.naechsteStrasse, x, z, 30)
			if
				okN
				and strasseN == strasse
				and type(abstandN) == "number"
				and math.abs(abstandN - abstand) < 0.6
				and platzFrei(x, z, fuss)
			then
				local dy = gehwegOben(x, z) - gehwegOben(fuss.X, fuss.Z)
				m:PivotTo(m:GetPivot() + Vector3.new(entlang.X * d, dy, entlang.Z * d))
				anzahl += 1
				break
			end
		end
	end
	return anzahl
end

Wackelhausen.SPIELPLATZ = SPIELPLATZ
Wackelhausen.grundstuecksRahmen = grundstuecksRahmen
Wackelhausen.rechteckFreiheit = rechteckFreiheit
Wackelhausen._intern = { dreieck = dreieck, Typen = Typen }

-- Baut ganz Wackelhausen in einen Ordner "Wackelhausen" unter ordner.
-- Rückgabe (ZonenErgebnis): Briefkaesten, Parkplaetze, Wegpunkte, Hindernisse
-- (dazu Pflaster: Flächen, unter denen das Gelände kein hohes Gras haben sollte).
function Wackelhausen.bauen(ordner: Instance)
	local t0 = os.clock()
	zaehler.teile = 0
	zaehler.lichter = 0
	local ergebnis = {
		Briefkaesten = {},
		Parkplaetze = {},
		Wegpunkte = {},
		Hindernisse = {},
		Pflaster = {},
		_muendungen = {},
		_oeffnungen = {},
	}
	local zone = ordnerNeu("Wackelhausen", ordner)
	local rng = Random.new(SAAT)

	-- Häuser
	local haeuser = ordnerNeu("Haeuser", zone)
	local typen = verteileTypen(rng)
	local register = {}
	local nr = 100
	for i, g in GRUNDSTUECKE do
		nr += 1
		local frei = rechteckFreiheit(g)
		if frei < 0.99 then
			warn(
				string.format(
					"[Wackelhausen] Grundstück %d liegt zu nah an einer Straße (%.1f) und wird ausgelassen",
					nr,
					frei
				)
			)
		else
			local hausRng = Random.new(SAAT + nr * 17)
			local ok, fehler = pcall(baueGrundstueck, haeuser, g, nr, typen[i], i, hausRng, ergebnis, register)
			if not ok then
				warn("[Wackelhausen] Haus " .. nr .. " fehlgeschlagen: " .. tostring(fehler))
			end
		end
	end

	-- Kiosk und Spielplatz
	local ok1, fehler1 = pcall(function()
		local kcf = grundstuecksRahmen(KIOSK)
		kiosk(zone, kcf, ergebnis)
	end)
	if not ok1 then
		warn("[Wackelhausen] Kiosk fehlgeschlagen: " .. tostring(fehler1))
	end
	local ok2, fehler2 = pcall(spielplatz, zone, ergebnis, Random.new(SAAT + 5))
	if not ok2 then
		warn("[Wackelhausen] Spielplatz fehlgeschlagen: " .. tostring(fehler2))
	end

	-- Dünne Platten in Gärten, am Kiosk und auf dem Spielplatz: dort Erde statt Gras
	local ok5, fehler5 = pcall(plattenAlsPflaster, zone, DUENNE_PLATTEN, ergebnis.Pflaster)
	if not ok5 then
		warn("[Wackelhausen] Pflaster der Platten fehlgeschlagen: " .. tostring(fehler5))
	end

	-- Wegpunkte auf den Gehwegen, damit die Bewohner von Haus zu Haus laufen können
	local ok4, gehweg = pcall(gehwegWegpunkte)
	if ok4 and type(gehweg) == "table" then
		-- Punkte dicht neben einem schon vorhandenen (z. B. vor einem Hausweg) entfallen: Von der
		-- Haustür aus führte sonst eine schräge Verbindung knapp an Zaunpfosten und Briefkasten vorbei.
		local vorher = table.clone(ergebnis.Wegpunkte)
		for _, p in gehweg do
			local frei = true
			for _, q in vorher do
				local dx, dz = p.X - q.X, p.Z - q.Z
				if dx * dx + dz * dz < 7 * 7 then
					frei = false
					break
				end
			end
			if frei then
				table.insert(ergebnis.Wegpunkte, p)
			end
		end
	elseif not ok4 then
		warn("[Wackelhausen] Gehweg-Wegpunkte fehlgeschlagen: " .. tostring(gehweg))
	end

	-- Laternen vor Gartentoren und Einfahrten ein Stück zur Seite rücken
	local ok6, laternen = pcall(laternenFreiraeumen, ordner, ergebnis)
	if not ok6 then
		warn("[Wackelhausen] Laternen verschieben fehlgeschlagen: " .. tostring(laternen))
	end

	-- Autos am Straßenrand
	local ok3, rand = pcall(randParkplaetze, Random.new(SAAT + 9), ergebnis._muendungen, 6)
	if ok3 and type(rand) == "table" then
		for _, p in rand do
			table.insert(ergebnis.Parkplaetze, p)
		end
	elseif not ok3 then
		warn("[Wackelhausen] Parkplätze am Rand fehlgeschlagen: " .. tostring(rand))
	end

	ergebnis._muendungen = nil
	ergebnis._oeffnungen = nil
	ergebnis.Teile = zaehler.teile
	ergebnis.Lichter = zaehler.lichter
	print(
		string.format(
			"[Wackelhausen] fertig: %d Teile, %d Lichter, %d Briefkästen, %d Parkplätze (%.2f s)",
			zaehler.teile,
			zaehler.lichter,
			#ergebnis.Briefkaesten,
			#ergebnis.Parkplaetze,
			os.clock() - t0
		)
	)
	return ergebnis
end

return Wackelhausen
