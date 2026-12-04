-- Perlenbucht: der Badestrand an der Südküste des Westarms.
--
-- Hier entstehen ein erhöhter Strandparkplatz am Ende der Strandstraße, eine lange Promenade aus
-- Holzplanken, bunte Strandhäuschen, die Eisdiele (Briefkasten 501), ein Rettungsturm, ein
-- Volleyballfeld, Sonnenschirme, Liegestühle, Palmen, Boote und Bojen. Ein langer Holzsteg führt
-- in die Bucht zu einer Plattform mit dem Riesenrad "Glibberrad" und einem kleinen Karussell.
--
-- Das Riesenrad und das Karussell bewegt NICHT der Server. Sie bekommen den Tag "Dreht" und die
-- Attribute Mitte/Achse/Grad (Gondeln zusätzlich Aufrecht = true). Der Client (Drehteile.luau)
-- dreht sie. Der Server baut alles im Winkel 0.
--
-- Alle Höhen kommen aus Weltkarte.hoehe, damit nichts schwebt oder im Sand versinkt.
-- Die Hilfsfunktionen (Bauer, Palmen, Boote, ...) benutzt auch Inseln.luau.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local GeleeLaterne = require(ReplicatedStorage.Shared.GeleeLaterne)

local Perlenbucht = {}

----------------------------------------------------------------------
-- Farben und feste Werte
----------------------------------------------------------------------

local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end

local F = {
	weiss = rgb(250, 248, 244),
	creme = rgb(255, 246, 228),
	holz = rgb(196, 152, 112),
	holzHell = rgb(222, 190, 150),
	holzDunkel = rgb(150, 108, 78),
	sand = rgb(240, 222, 178),
	stein = rgb(214, 206, 196),
	steinDunkel = rgb(176, 168, 160),
	asphalt = rgb(96, 100, 114),
	metall = rgb(200, 204, 214),
	rosa = rgb(255, 170, 196),
	rosaHell = rgb(255, 204, 220),
	lachs = rgb(255, 183, 178),
	aprikose = rgb(255, 218, 158),
	vanille = rgb(255, 241, 168),
	mint = rgb(181, 234, 215),
	himmel = rgb(178, 221, 247),
	flieder = rgb(199, 206, 234),
	lavendel = rgb(226, 194, 255),
	pistazie = rgb(204, 238, 170),
	rot = rgb(232, 98, 98),
	blattGruen = rgb(118, 190, 120),
	blattHell = rgb(150, 212, 140),
	stamm = rgb(176, 136, 98),
	glibb = rgb(110, 170, 255),
	dunkel = rgb(60, 60, 72),
	glas = rgb(200, 232, 255),
	gold = rgb(255, 214, 110),
}
Perlenbucht.Farben = F

-- Bunte Pastellfarben für Häuschen, Gondeln, Schirme
local BUNT = { F.lachs, F.aprikose, F.vanille, F.mint, F.himmel, F.lavendel, F.pistazie, F.rosa }
-- Leuchtende Glühbirnenfarben (nachts Neon)
local BIRNEN = { rgb(255, 120, 170), rgb(255, 214, 90), rgb(120, 230, 190), rgb(120, 190, 255), rgb(200, 150, 255) }
-- Kräftigere Pastelltöne für Dächer und Türen
local DACH = { rgb(236, 120, 150), rgb(110, 160, 230), rgb(100, 190, 160), rgb(186, 136, 222), rgb(245, 160, 90) }
Perlenbucht.Bunt = BUNT
Perlenbucht.Dach = DACH
Perlenbucht.Birnen = BIRNEN

local M = Enum.Material

-- Höhen und Lage der Bucht (geprüft mit Weltkarte.hoehe: Wasserlinie bei z ≈ 290..305)
local STRASSEN_Y = 6 -- Fahrbahn am Knoten "Bucht" (-640, 240)
local PROMENADE_Y = 3 -- Oberkante der Holzpromenade und des Stegs
local PROM_Z0, PROM_Z1 = 262, 272 -- Promenade (Nord- und Südkante)
local PROM_X0, PROM_X1 = -788, -496
local PARK_X0, PARK_X1, PARK_Z0, PARK_Z1 = -714, -641, 222, 250 -- Strandparkplatz
local STEG_X = -640 -- Mitte des Stegs
local STEG_BREITE = 12
local PLATT_X0, PLATT_X1, PLATT_Z0, PLATT_Z1 = -702, -578, 330, 398 -- Plattform im Wasser

----------------------------------------------------------------------
-- Der Bauer: kleine Helfer zum Erzeugen von Teilen (zählt mit)
----------------------------------------------------------------------

local Bauer = {}
Bauer.__index = Bauer

function Bauer.neu(maxLichter: number)
	local self = setmetatable({}, Bauer)
	self.teile = 0
	self.lichter = 0
	self.maxLichter = maxLichter
	self.bodenTeile = {} -- Teile, deren Unterkante im Boden stecken soll (für den Selbsttest)
	self.flaechen = {} -- Grundflächen von Bauten (für den Selbsttest)
	self.hindernisse = nil -- Liste für Hindernis-Kreise (die Zone setzt sie auf ihr ZonenErgebnis)
	self.fehler = 0
	return self
end

local function setzeSicher(inst, eigenschaft, wert)
	pcall(function()
		inst[eigenschaft] = wert
	end)
end

local function markiere(inst, tag)
	pcall(function()
		CollectionService:AddTag(inst, tag)
	end)
end
Perlenbucht.markiere = markiere

-- Ein verankertes Teil. form: "Block", "Ball", "Zylinder" (Achse = X), "Keil", "Ecke",
-- "Ei" (Block mit Kugel-Mesh: Ellipsoid in Teilgröße). kollision = true für begehbare/feste Teile.
function Bauer:teil(eltern, name, form, groesse, cf, farbe, material, kollision)
	local p
	if form == "Keil" then
		p = Instance.new("WedgePart")
	elseif form == "Ecke" then
		p = Instance.new("CornerWedgePart")
	else
		p = Instance.new("Part")
		if form == "Ball" then
			p.Shape = Enum.PartType.Ball
		elseif form == "Zylinder" then
			p.Shape = Enum.PartType.Cylinder
		end
	end
	p.Name = name
	p.Anchored = true
	p.Size = groesse
	p.CFrame = cf
	p.Color = farbe
	p.Material = material or M.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if kollision then
		p.CanCollide = true
	else
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
	end
	local groesste = math.max(groesse.X, groesse.Y, groesse.Z)
	if groesste < 2.5 then
		p.CastShadow = false
	end
	if form == "Ei" then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end
	p.Parent = eltern
	self.teile += 1
	return p
end

-- Senkrechte Säule (Zylinder) von "unten" (Vector3) aus nach oben
function Bauer:saeule(eltern, name, unten, hoehe, dicke, farbe, material, kollision)
	return self:teil(
		eltern,
		name,
		"Zylinder",
		Vector3.new(hoehe, dicke, dicke),
		CFrame.new(unten + Vector3.new(0, hoehe / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2),
		farbe,
		material,
		kollision
	)
end

-- Stab zwischen zwei Punkten. form "Block" oder "Zylinder".
function Bauer:stab(eltern, name, a, b, dicke, farbe, material, form, kollision)
	local d = b - a
	local laenge = d.Magnitude
	if laenge < 0.05 then
		return nil
	end
	local mitte = (a + b) / 2
	local oben = Vector3.new(0, 1, 0)
	if math.abs(d.Unit.Y) > 0.98 then
		oben = Vector3.new(1, 0, 0)
	end
	local cf = CFrame.lookAt(mitte, b, oben)
	if form == "Zylinder" then
		return self:teil(
			eltern,
			name,
			"Zylinder",
			Vector3.new(laenge, dicke, dicke),
			cf * CFrame.Angles(0, math.pi / 2, 0),
			farbe,
			material,
			kollision
		)
	end
	return self:teil(eltern, name, "Block", Vector3.new(dicke, dicke, laenge), cf, farbe, material, kollision)
end

-- Ein Licht nur, solange das Budget reicht (sonst nil). Die Atmosphäre schaltet es nachts an.
function Bauer:licht(teil, farbe, reichweite, helligkeit)
	if self.lichter >= self.maxLichter then
		return nil
	end
	local l = Instance.new("PointLight")
	l.Color = farbe
	l.Range = math.min(reichweite or 24, 40)
	l.Brightness = helligkeit or 1.2
	l.Shadows = false
	l.Enabled = false
	l.Parent = teil
	self.lichter += 1
	return l
end

-- Teil, das nachts leuchtet (Tag Nachtlicht)
function Bauer:nachtlicht(teil)
	markiere(teil, "Nachtlicht")
	return teil
end

-- Fensterscheibe (Tag Fensterlicht, Tagesfarbe merken)
function Bauer:fenster(teil)
	pcall(function()
		teil:SetAttribute("TagFarbe", teil.Color)
	end)
	markiere(teil, "Fensterlicht")
	return teil
end

-- Beschriftung auf einer Fläche eines Teils
function Bauer:schrift(teil, text, flaeche, schriftFarbe, pixelProStud)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Schrift"
	gui.Face = flaeche or Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelProStud or 30
	setzeSicher(gui, "LightInfluence", 1)
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = schriftFarbe or F.dunkel
	label.Parent = gui
	gui.Parent = teil
	return gui
end

-- Partikel (nur die erlaubten eingebauten Texturen)
function Bauer:partikel(teil, art, farbe, rate, groesse, lebensdauer, tempo)
	local ok, e = pcall(function()
		local pe = Instance.new("ParticleEmitter")
		pe.Name = art == "Rauch" and "Rauch" or "Glitzer"
		pe.Texture = art == "Rauch" and "rbxasset://textures/particles/smoke_main.dds"
			or "rbxasset://textures/particles/sparkles_main.dds"
		pe.Color = ColorSequence.new(farbe)
		pe.Rate = rate
		pe.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, groesse),
			NumberSequenceKeypoint.new(1, groesse * 0.3),
		})
		pe.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		pe.Lifetime = NumberRange.new(lebensdauer * 0.7, lebensdauer)
		pe.Speed = NumberRange.new(tempo * 0.6, tempo)
		pe.SpreadAngle = Vector2.new(25, 25)
		pe.LightEmission = 0.6
		pe.Parent = teil
		return pe
	end)
	if ok then
		return e
	end
	return nil
end

-- Merkt sich ein Teil, das im Boden stecken muss (Selbsttest prüft die Unterkante).
-- Steht man gerade auf einem Deck, gilt self.untergrund (Höhe der Deck-Oberkante) statt Gelände.
function Bauer:imBoden(teil)
	if teil then
		table.insert(self.bodenTeile, { teil = teil, auf = self.untergrund })
	end
	return teil
end

-- Grundfläche eines Baus (achsparallel, halbe Breiten rx/rz). trocken = muss auf Land stehen,
-- strasseErlaubt = darf an/über der Straße liegen (z. B. Parkplatz am Straßenende).
function Bauer:flaeche(name, x, z, rx, rz, trocken, strasseErlaubt)
	table.insert(self.flaechen, {
		name = name,
		x = x,
		z = z,
		rx = rx,
		rz = rz,
		trocken = trocken == true,
		strasseErlaubt = strasseErlaubt == true,
	})
end

Perlenbucht.Bauer = Bauer

----------------------------------------------------------------------
-- Boden-Helfer
----------------------------------------------------------------------

local function boden(x: number, z: number): number
	return Weltkarte.hoehe(x, z)
end
Perlenbucht.boden = boden

-- Niedrigste und höchste Bodenhöhe in einem Rechteck (lokal ±rx, ±rz um cf)
local function bodenSpanne(cf: CFrame, rx: number, rz: number): (number, number)
	local tief, hoch = math.huge, -math.huge
	for a = -1, 1 do
		for b = -1, 1 do
			local p = cf * Vector3.new(a * rx, 0, b * rz)
			local h = Weltkarte.hoehe(p.X, p.Z)
			tief = math.min(tief, h)
			hoch = math.max(hoch, h)
		end
	end
	return tief, hoch
end
Perlenbucht.bodenSpanne = bodenSpanne

-- CFrame auf dem Boden, entlang der eigenen Z-Richtung an die Neigung angepasst
-- (für flache Dinge wie Handtücher). Liegt 0,05 tief im Sand.
local function bodenCF(x: number, z: number, drehung: number, laenge: number): CFrame
	local dx, dz = math.sin(drehung) * laenge / 2, math.cos(drehung) * laenge / 2
	local h1 = Weltkarte.hoehe(x - dx, z - dz)
	local h2 = Weltkarte.hoehe(x + dx, z + dz)
	local neigung = math.atan2(h1 - h2, laenge)
	return CFrame.new(x, (h1 + h2) / 2 - 0.05, z) * CFrame.Angles(0, drehung, 0) * CFrame.Angles(-neigung, 0, 0)
end
Perlenbucht.bodenCF = bodenCF

-- Pfahl von unter dem Boden (oder Meeresgrund) bis obenY
function Bauer:pfahl(eltern, name, x, z, obenY, dicke, farbe, material, form)
	local unten = Weltkarte.hoehe(x, z) - 1.2
	local hoehe = math.max(obenY - unten, 0.5)
	local p
	if form == "Block" then
		p = self:teil(
			eltern,
			name,
			"Block",
			Vector3.new(dicke, hoehe, dicke),
			CFrame.new(x, unten + hoehe / 2, z),
			farbe,
			material,
			true
		)
	else
		p = self:saeule(eltern, name, Vector3.new(x, unten, z), hoehe, dicke, farbe, material, true)
	end
	return self:imBoden(p)
end

-- Rechtwinkliges Dreieck aus einem WedgePart: Ecken A, B, C, rechter Winkel bei B.
-- (Ein Keil hat seine volle Rückseite bei +Z und den Boden bei -Y; damit liegen die drei
-- Ecken bei (-Y,-Z) = A, (-Y,+Z) = B und (+Y,+Z) = C.)
function Bauer:dreieck(eltern, name, a, b, c, dicke, farbe, material)
	local ab, bc = b - a, c - b
	if ab.Magnitude < 0.05 or bc.Magnitude < 0.05 then
		return nil
	end
	local zAchse = ab.Unit
	local yAchse = bc.Unit
	local xAchse = yAchse:Cross(zAchse).Unit
	local cf = CFrame.fromMatrix((a + c) / 2, xAchse, yAchse, zAchse)
	return self:teil(eltern, name, "Keil", Vector3.new(dicke, bc.Magnitude, ab.Magnitude), cf, farbe, material, false)
end

-- Kegeldach aus Dreiecken (gestreift), Spitze oben, Rand als Vieleck mit `sektoren` Ecken.
function Bauer:kegel(eltern, name, mitteRand: Vector3, radius, hoehe, sektoren, farben, material, drehung)
	local spitze = mitteRand + Vector3.new(0, hoehe, 0)
	local w0 = drehung or 0
	for k = 0, sektoren - 1 do
		local w1 = w0 + k / sektoren * math.pi * 2
		local w2 = w0 + (k + 1) / sektoren * math.pi * 2
		local p1 = mitteRand + Vector3.new(math.cos(w1) * radius, 0, math.sin(w1) * radius)
		local p2 = mitteRand + Vector3.new(math.cos(w2) * radius, 0, math.sin(w2) * radius)
		local mitte = (p1 + p2) / 2
		local farbe = farben[k % #farben + 1]
		self:dreieck(eltern, name, spitze, mitte, p1, 0.25, farbe, material)
		self:dreieck(eltern, name, spitze, mitte, p2, 0.25, farbe, material)
	end
	return spitze
end

----------------------------------------------------------------------
-- Gemeinsame Deko (auch für die Inseln)
----------------------------------------------------------------------

-- Palme mit gebogenem Stamm, Wedeln aus zwei Teilen und Kokosnüssen
function Perlenbucht.palme(B, eltern, x: number, z: number, zufall: Random, groesse: number?)
	local g = groesse or 1
	local modell = Instance.new("Model")
	modell.Name = "Palme"
	modell.Parent = eltern
	local h = (13 + zufall:NextNumber(0, 5)) * g
	local neigungW = zufall:NextNumber(0, math.pi * 2)
	local biegung = zufall:NextNumber(1.5, 4) * g
	local nx, nz = math.cos(neigungW) * biegung, math.sin(neigungW) * biegung
	-- Platz der Palme (mit der geneigten Krone) für die Natur sperren
	if B.hindernisse then
		table.insert(B.hindernisse, { x = x + nx / 2, z = z + nz / 2, r = 5 * g })
	end
	local y0 = boden(x, z) - 0.8
	local vorher = Vector3.new(x, y0, z)
	local stuecke = 5
	for i = 1, stuecke do
		local t = i / stuecke
		local p = Vector3.new(x + nx * t * t, y0 + h * t, z + nz * t * t)
		local dicke = (1.7 - 0.5 * t) * g
		local s = B:stab(
			modell,
			"Stamm",
			vorher,
			p + (p - vorher).Unit * 0.3,
			dicke,
			if i % 2 == 0 then F.stamm else rgb(160, 122, 88),
			M.Wood,
			"Zylinder",
			true
		)
		if i == 1 and s then
			B:imBoden(s)
		end
		vorher = p
	end
	local spitze = vorher
	B:teil(modell, "Krone", "Ball", Vector3.new(1.8, 1.8, 1.8) * g, CFrame.new(spitze), rgb(140, 110, 80), M.Wood)
	local wedel = 7
	for k = 1, wedel do
		local gier = k / wedel * math.pi * 2 + zufall:NextNumber(-0.2, 0.2)
		local farbe = if k % 2 == 0 then F.blattGruen else F.blattHell
		local innen = CFrame.new(spitze) * CFrame.Angles(0, gier, 0) * CFrame.Angles(0.18, 0, 0)
		B:teil(modell, "Wedel", "Ei", Vector3.new(2.4, 0.35, 6) * g, innen * CFrame.new(0, 0, -2.6 * g), farbe, M.Grass)
		local ende = innen * Vector3.new(0, 0, -5.2 * g)
		local aussen = CFrame.new(ende)
			* CFrame.Angles(0, gier, 0)
			* CFrame.Angles(-0.55 - zufall:NextNumber(0, 0.25), 0, 0)
		B:teil(
			modell,
			"Wedel",
			"Ei",
			Vector3.new(2.1, 0.3, 5.6) * g,
			aussen * CFrame.new(0, 0, -2.4 * g),
			farbe,
			M.Grass
		)
	end
	for k = 1, 3 do
		local w = k / 3 * math.pi * 2
		B:teil(
			modell,
			"Kokosnuss",
			"Ball",
			Vector3.new(1.1, 1.1, 1.1) * g,
			CFrame.new(spitze + Vector3.new(math.cos(w) * 0.9, -1.0, math.sin(w) * 0.9) * g),
			rgb(132, 96, 66),
			M.SmoothPlastic
		)
	end
	return modell
end

-- Gestreifter Sonnenschirm (Dach aus Dreiecken)
function Perlenbucht.sonnenschirm(B, eltern, x: number, z: number, farbeA: Color3, farbeB: Color3)
	local modell = Instance.new("Model")
	modell.Name = "Sonnenschirm"
	modell.Parent = eltern
	local y0 = boden(x, z) - 0.8
	B:imBoden(B:saeule(modell, "Stange", Vector3.new(x, y0, z), 8.6, 0.35, F.weiss, M.SmoothPlastic, true))
	local rand = Vector3.new(x, y0 + 7.2, z)
	local spitze = B:kegel(modell, "Schirm", rand, 4.6, 1.5, 6, { farbeA, farbeB }, M.Fabric)
	B:teil(modell, "Knauf", "Ball", Vector3.new(0.6, 0.6, 0.6), CFrame.new(spitze), farbeA, M.SmoothPlastic)
	return modell
end

-- Liegestuhl (cf = Boden-Mitte, Kopfende Richtung -Z)
function Perlenbucht.liegestuhl(B, eltern, cf: CFrame, farbe: Color3)
	local modell = Instance.new("Model")
	modell.Name = "Liegestuhl"
	modell.Parent = eltern
	for _, s in { -1, 1 } do
		B:teil(
			modell,
			"Gestell",
			"Block",
			Vector3.new(0.25, 0.25, 6),
			cf * CFrame.new(s * 1.3, 0.9, 0.6),
			F.holz,
			M.Wood
		)
		B:imBoden(
			B:teil(
				modell,
				"Bein",
				"Block",
				Vector3.new(0.25, 2.2, 0.25),
				cf * CFrame.new(s * 1.3, -0.1, 3.3),
				F.holz,
				M.Wood
			)
		)
		B:imBoden(
			B:teil(
				modell,
				"Bein",
				"Block",
				Vector3.new(0.25, 2.2, 0.25),
				cf * CFrame.new(s * 1.3, -0.1, -2.2),
				F.holz,
				M.Wood
			)
		)
	end
	B:teil(modell, "Liegeflaeche", "Block", Vector3.new(2.5, 0.2, 4), cf * CFrame.new(0, 1.05, 1.3), farbe, M.Fabric)
	B:teil(
		modell,
		"Lehne",
		"Block",
		Vector3.new(2.5, 0.2, 3),
		cf * CFrame.new(0, 1.9, -1.9) * CFrame.Angles(math.rad(35), 0, 0),
		farbe,
		M.Fabric
	)
	B:teil(
		modell,
		"Kissen",
		"Ei",
		Vector3.new(2, 0.6, 1),
		cf * CFrame.new(0, 2.6, -2.8) * CFrame.Angles(math.rad(35), 0, 0),
		F.weiss,
		M.Fabric
	)
	return modell
end

-- Gestreiftes Handtuch flach auf dem Sand
function Perlenbucht.handtuch(B, eltern, x: number, z: number, drehung: number, farbeA: Color3, farbeB: Color3)
	local cf = bodenCF(x, z, drehung, 6)
	B:teil(eltern, "Handtuch", "Block", Vector3.new(3.2, 0.12, 6), cf, farbeA, M.Fabric)
	for _, o in { -1.8, 0, 1.8 } do
		B:teil(eltern, "Streifen", "Block", Vector3.new(3.22, 0.13, 0.6), cf * CFrame.new(0, 0, o), farbeB, M.Fabric)
	end
end

-- Kleine Sandburg mit Türmen und Fähnchen
function Perlenbucht.sandburg(B, eltern, x: number, z: number, fahne: Color3)
	local modell = Instance.new("Model")
	modell.Name = "Sandburg"
	modell.Parent = eltern
	local y = boden(x, z) - 0.4
	B:imBoden(B:saeule(modell, "Sockel", Vector3.new(x, y, z), 1.6, 5, F.sand, M.Sand))
	for k = 0, 3 do
		local w = k * math.pi / 2 + math.pi / 4
		local px, pz = x + math.cos(w) * 2.2, z + math.sin(w) * 2.2
		B:saeule(modell, "Turm", Vector3.new(px, y + 1, pz), 1.9, 1.4, F.sand, M.Sand)
		B:teil(
			modell,
			"Zinne",
			"Ball",
			Vector3.new(1.2, 1.2, 1.2),
			CFrame.new(px, y + 3, pz),
			rgb(232, 212, 166),
			M.Sand
		)
	end
	B:saeule(modell, "Bergfried", Vector3.new(x, y + 1.4, z), 2.4, 2, F.sand, M.Sand)
	B:saeule(modell, "Fahnenstange", Vector3.new(x, y + 3.6, z), 2, 0.12, F.weiss)
	B:teil(modell, "Fahne", "Block", Vector3.new(0.05, 0.6, 0.9), CFrame.new(x, y + 5.2, z + 0.45), fahne, M.Fabric)
	return modell
end

-- Muschel: Fächer aus Rippen (groesse 1 = klein, 4 = Riesenmuschel)
function Perlenbucht.muschel(B, eltern, x: number, z: number, groesse: number, farbe: Color3, drehung: number)
	local modell = Instance.new("Model")
	modell.Name = "Muschel"
	modell.Parent = eltern
	local g = groesse
	local basis = CFrame.new(x, boden(x, z) - 0.1 * g, z) * CFrame.Angles(0, drehung, 0)
	local rippen = if g >= 2 then 7 else 5
	for k = 1, rippen do
		local w = (k - (rippen + 1) / 2) / rippen * 2.4
		local farbeK = if k % 2 == 0 then farbe else farbe:Lerp(F.weiss, 0.45)
		B:teil(
			modell,
			"Rippe",
			"Ei",
			Vector3.new(0.75 * g, 0.55 * g, 2.1 * g),
			basis * CFrame.Angles(0, w, 0) * CFrame.Angles(0.35, 0, 0) * CFrame.new(0, 0.35 * g, -0.9 * g),
			farbeK,
			M.SmoothPlastic,
			g >= 2
		)
	end
	B:teil(
		modell,
		"Schloss",
		"Ei",
		Vector3.new(1 * g, 0.5 * g, 0.6 * g),
		basis * CFrame.new(0, 0.15 * g, 0.2 * g),
		farbe,
		M.SmoothPlastic
	)
	return modell
end

-- Gelee-Baum (besonderer Baum der Perlenbucht): heller Stamm, Krone aus durchscheinenden Gelee-Kugeln
-- in Bonbonfarben, die abends leuchten (Nachtlicht). Gibt den Platz für die Natur nicht frei.
local GELEE_KRONE = { rgb(33, 212, 138), rgb(46, 196, 255), rgb(255, 61, 127), rgb(255, 184, 0) }
function Perlenbucht.geleebaum(B, eltern, x: number, z: number, groesse: number?, mitLicht: boolean?)
	local g = groesse or 1
	local modell = Instance.new("Model")
	modell.Name = "Geleebaum"
	modell.Parent = eltern
	if B.hindernisse then
		table.insert(B.hindernisse, { x = x, z = z, r = 4 * g })
	end
	local y0 = boden(x, z) - 0.8
	B:saeule(modell, "Stamm", Vector3.new(x, y0, z), 5.8 * g, 0.9 * g, rgb(201, 162, 217), M.SmoothPlastic, true)
	local spitze = Vector3.new(x, y0 + 5.8 * g, z)
	for i, k in { { 0, 2.4, 0, 5.2 }, { 1.9, 1.3, 0.6, 3.4 }, { -1.8, 1.6, -0.5, 3.6 }, { 0.3, 4.9, -0.3, 3 } } do
		local d = k[4] * g
		local p = B:teil(
			modell,
			"GeleeKrone",
			"Ball",
			Vector3.new(d, d, d),
			CFrame.new(spitze + Vector3.new(k[1], k[2], k[3]) * g),
			GELEE_KRONE[i],
			M.Glass
		)
		p.Transparency = 0.25
		p.CastShadow = false
		B:nachtlicht(p)
		if mitLicht and i == 1 then
			B:licht(p, GELEE_KRONE[i], 18, 1.2)
		end
	end
	return modell
end

-- Laterne im Pastell-Stil. Kopf mit Tag Nachtlicht, Licht nur wenn mitLicht und Budget frei.
function Perlenbucht.laterne(B, eltern, unten: Vector3, farbe: Color3, mitLicht: boolean)
	local modell = Instance.new("Model")
	modell.Name = "Laterne"
	modell.Parent = eltern
	B:imBoden(B:saeule(modell, "Fuss", unten - Vector3.new(0, 0.6, 0), 1.4, 1.3, F.weiss, M.SmoothPlastic, true))
	B:saeule(modell, "Mast", unten, 8.6, 0.45, F.weiss, M.SmoothPlastic, true)
	B:saeule(modell, "Ring", unten + Vector3.new(0, 8.4, 0), 0.35, 1.3, farbe)
	-- Gelee-Tropfen (GeleeLaterne.luau), Farbe je Ort; die Pastellfarbe bleibt am Ring
	local kopf = B:teil(
		modell,
		"Lampe",
		"Ball",
		Vector3.new(1.7, 1.7, 1.7),
		CFrame.new(unten + Vector3.new(0, 9.6, 0)),
		rgb(255, 238, 200),
		M.SmoothPlastic
	)
	B:nachtlicht(kopf)
	if mitLicht then
		B:licht(kopf, rgb(255, 222, 170), 30, 1.3)
	end
	local gelee = GeleeLaterne.kopf(kopf)
	local perle = B:teil(
		modell,
		"Kappe",
		"Ball",
		Vector3.new(0.55, 0.55, 0.55),
		CFrame.new(unten + Vector3.new(0, 10.8, 0)),
		gelee,
		M.Glass
	)
	perle.Transparency = GeleeLaterne.DURCHSICHT
	return kopf
end

-- Holzbank (cf = Boden-Mitte, Sitzende Richtung -Z)
function Perlenbucht.bank(B, eltern, cf: CFrame)
	local modell = Instance.new("Model")
	modell.Name = "Bank"
	modell.Parent = eltern
	for _, s in { -1, 1 } do
		B:imBoden(
			B:teil(
				modell,
				"Fuss",
				"Block",
				Vector3.new(0.4, 1.6, 2),
				cf * CFrame.new(s * 2.3, 0.6, 0),
				F.weiss,
				M.SmoothPlastic,
				true
			)
		)
	end
	B:teil(
		modell,
		"Sitz",
		"Block",
		Vector3.new(5.6, 0.3, 2),
		cf * CFrame.new(0, 1.45, 0),
		F.holzHell,
		M.WoodPlanks,
		true
	)
	B:teil(
		modell,
		"Lehne",
		"Block",
		Vector3.new(5.6, 1.2, 0.25),
		cf * CFrame.new(0, 2.4, 0.95) * CFrame.Angles(-0.2, 0, 0),
		F.holzHell,
		M.WoodPlanks
	)
	return modell
end

-- Briefkasten (Kurier-Ziel): cf = Boden-Mitte, Klappe Richtung -Z
function Perlenbucht.briefkasten(B, eltern, cf: CFrame, nr: number, farbe: Color3)
	local modell = Instance.new("Model")
	modell.Name = "Briefkasten" .. nr
	modell.Parent = eltern
	B:imBoden(
		B:teil(
			modell,
			"Pfosten",
			"Block",
			Vector3.new(0.5, 3, 0.5),
			cf * CFrame.new(0, 0.5, 0),
			F.weiss,
			M.SmoothPlastic,
			true
		)
	)
	local kasten = B:teil(
		modell,
		"Briefkasten",
		"Block",
		Vector3.new(2, 2.3, 2.6),
		cf * CFrame.new(0, 2.45, 0),
		farbe,
		M.SmoothPlastic,
		true
	)
	kasten:SetAttribute("HausNr", nr)
	B:teil(modell, "Deckel", "Ei", Vector3.new(2.1, 0.9, 2.7), cf * CFrame.new(0, 3.55, 0), farbe)
	B:teil(modell, "Klappe", "Block", Vector3.new(1.3, 0.25, 0.1), cf * CFrame.new(0, 2.9, -1.32), F.dunkel)
	B:teil(modell, "Faehnchen", "Block", Vector3.new(0.12, 1, 0.5), cf * CFrame.new(1.08, 3.3, 0.6), F.rot)
	local schild =
		B:teil(modell, "Nummer", "Block", Vector3.new(1.4, 0.7, 0.05), cf * CFrame.new(0, 1.95, -1.33), F.weiss)
	B:schrift(schild, tostring(nr), Enum.NormalId.Front, F.dunkel, 40)
	return kasten
end

-- Fass und Kiste (Hafen-Deko)
function Perlenbucht.fass(B, eltern, x: number, z: number, farbe: Color3?)
	local y = boden(x, z) - 0.2
	B:imBoden(B:saeule(eltern, "Fass", Vector3.new(x, y, z), 2.6, 2, farbe or F.holz, M.Wood, true))
	B:saeule(eltern, "Reif", Vector3.new(x, y + 0.5, z), 0.2, 2.08, F.metall, M.Metal)
	B:saeule(eltern, "Reif", Vector3.new(x, y + 1.9, z), 0.2, 2.08, F.metall, M.Metal)
end

function Perlenbucht.kiste(B, eltern, x: number, z: number, drehung: number, groesse: number?)
	local g = groesse or 2.2
	local y = boden(x, z) - 0.2
	local cf = CFrame.new(x, y + g / 2, z) * CFrame.Angles(0, drehung, 0)
	B:imBoden(B:teil(eltern, "Kiste", "Block", Vector3.new(g, g, g), cf, F.holzHell, M.WoodPlanks, true))
	B:teil(
		eltern,
		"Latte",
		"Block",
		Vector3.new(g + 0.06, 0.3, 0.3),
		cf * CFrame.new(0, 0, -g / 2) * CFrame.Angles(0, 0, 0.78),
		F.holzDunkel,
		M.Wood
	)
end

-- Boot (Model mit PrimaryPart, Tag Schwimmt). cf = Wasserlinie Mitte, Bug Richtung -Z.
function Perlenbucht.boot(B, eltern, cf: CFrame, farbe: Color3, art: string?)
	local modell = Instance.new("Model")
	modell.Name = if art == "Tretboot" then "Tretboot" else "Ruderboot"
	modell.Parent = eltern
	local rumpf = B:teil(
		modell,
		"Rumpf",
		"Ei",
		Vector3.new(4.6, 2.4, 10),
		cf * CFrame.new(0, 0.1, 0),
		farbe,
		M.SmoothPlastic,
		true
	)
	B:teil(modell, "Bord", "Ei", Vector3.new(4.9, 0.5, 10.3), cf * CFrame.new(0, 0.95, 0), F.weiss)
	B:teil(modell, "Innen", "Ei", Vector3.new(3.8, 0.4, 8.6), cf * CFrame.new(0, 1.05, 0), F.holzHell, M.WoodPlanks)
	for _, o in { -1.8, 1.6 } do
		B:teil(
			modell,
			"Sitzbrett",
			"Block",
			Vector3.new(3.6, 0.3, 1),
			cf * CFrame.new(0, 1.35, o),
			F.holz,
			M.WoodPlanks
		)
	end
	if art == "Tretboot" then
		-- Tretboot mit Glibb-Kopf vorne und Sonnendach
		B:teil(modell, "Kopf", "Ei", Vector3.new(2.6, 3, 2.6), cf * CFrame.new(0, 2.4, -4.2), F.glibb, M.Glass)
		for _, s in { -0.6, 0.6 } do
			B:teil(modell, "Auge", "Ball", Vector3.new(0.8, 0.8, 0.8), cf * CFrame.new(s, 3, -5.3), F.weiss)
			B:teil(modell, "Pupille", "Ball", Vector3.new(0.4, 0.4, 0.4), cf * CFrame.new(s, 3, -5.65), F.dunkel)
		end
		B:teil(modell, "Dach", "Ei", Vector3.new(4.4, 0.5, 4.6), cf * CFrame.new(0, 4.4, 0.6), F.weiss, M.Fabric)
		for _, s in { -1.6, 1.6 } do
			B:teil(modell, "Stuetze", "Block", Vector3.new(0.2, 3, 0.2), cf * CFrame.new(s, 2.9, 0.6), F.weiss)
		end
	elseif art == "Segelboot" then
		modell.Name = "Segelboot"
		B:saeule(modell, "Mast", cf.Position + Vector3.new(0, 1, 0), 11, 0.4, F.weiss)
		local mast = cf * CFrame.new(0, 0, 0)
		B:dreieck(
			modell,
			"Segel",
			(mast * CFrame.new(0, 11.6, -0.3)).Position,
			(mast * CFrame.new(0, 2.4, -0.3)).Position,
			(mast * CFrame.new(0, 2.4, 4.2)).Position,
			0.15,
			F.creme,
			M.Fabric
		)
		B:dreieck(
			modell,
			"Vorsegel",
			(mast * CFrame.new(0, 10.5, -0.5)).Position,
			(mast * CFrame.new(0, 2.4, -0.5)).Position,
			(mast * CFrame.new(0, 2.4, -4.3)).Position,
			0.15,
			F.rosaHell,
			M.Fabric
		)
		B:teil(modell, "Wimpel", "Block", Vector3.new(0.05, 0.5, 1.2), cf * CFrame.new(0, 12.3, 0.6), F.rot, M.Fabric)
	else
		for _, s in { -1, 1 } do
			B:teil(
				modell,
				"Ruder",
				"Block",
				Vector3.new(0.25, 0.2, 6),
				cf * CFrame.new(s * 2.6, 1.1, 0.4) * CFrame.Angles(0, s * 0.35, 0),
				F.holz,
				M.Wood
			)
		end
	end
	modell.PrimaryPart = rumpf
	markiere(modell, "Schwimmt")
	return modell
end

-- Boje (Model mit PrimaryPart, Tag Schwimmt)
function Perlenbucht.boje(B, eltern, x: number, z: number, farbe: Color3)
	local modell = Instance.new("Model")
	modell.Name = "Boje"
	modell.Parent = eltern
	local koerper =
		B:teil(modell, "Koerper", "Ball", Vector3.new(2, 2, 2), CFrame.new(x, 0.2, z), farbe, M.SmoothPlastic)
	B:saeule(modell, "Band", Vector3.new(x, 0.35, z), 0.5, 2.05, F.weiss)
	B:saeule(modell, "Stab", Vector3.new(x, 1, z), 1.4, 0.2, F.weiss)
	B:teil(modell, "Spitze", "Ball", Vector3.new(0.6, 0.6, 0.6), CFrame.new(x, 2.5, z), farbe)
	modell.PrimaryPart = koerper
	markiere(modell, "Schwimmt")
	return modell
end

----------------------------------------------------------------------
-- Strandparkplatz
----------------------------------------------------------------------

-- Der Parkplatz liegt erhöht auf Höhe der Straße (6) und schließt im Osten bündig an das
-- Straßenende an. Unten eine Stützmauer aus Pflasterstein, oben Asphalt mit Parkbuchten und eine
-- niedrige Brüstung mit Blumenkästen. Im Süden führt eine Treppe hinunter zur Promenade.
local function baueParkplatz(K)
	local B = K.B
	local ordner = Instance.new("Folder")
	ordner.Name = "Parkplatz"
	ordner.Parent = K.ordner
	local oben = STRASSEN_Y - 0.02 -- knapp unter der Fahrbahn, damit nichts flackert
	local mx, mz = (PARK_X0 + PARK_X1) / 2, (PARK_Z0 + PARK_Z1) / 2
	local bx, bz = PARK_X1 - PARK_X0, PARK_Z1 - PARK_Z0
	local tief = bodenSpanne(CFrame.new(mx, 0, mz), bx / 2, bz / 2)
	local unten = math.min(tief, oben - 1) - 2
	B:imBoden(
		B:teil(
			ordner,
			"Stuetzmauer",
			"Block",
			Vector3.new(bx, oben - 0.6 - unten, bz),
			CFrame.new(mx, (unten + oben - 0.6) / 2, mz),
			F.stein,
			M.Cobblestone,
			true
		)
	)
	-- Asphalt (2 Studs ins Straßenende hinein, dort 0,02 tiefer als die Fahrbahn)
	B:teil(
		ordner,
		"Asphalt",
		"Block",
		Vector3.new(bx + 2, 0.6, bz - 0.4),
		CFrame.new(mx + 1, oben - 0.3, mz),
		F.asphalt,
		M.Asphalt,
		true
	)
	-- Gesims unter dem Asphalt
	B:teil(
		ordner,
		"Gesims",
		"Block",
		Vector3.new(bx + 0.6, 0.5, bz + 0.6),
		CFrame.new(mx - 0.3, oben - 0.85, mz),
		F.creme,
		M.SmoothPlastic,
		true
	)
	B:flaeche("Parkplatz", mx, mz, bx / 2, bz / 2, false, true)

	-- Parkbuchten an der Nordseite (Autos schauen nach Norden)
	local arten = { "Kleinwagen", "Kombi", "Eiswagen", "Kleinwagen", "Pickup", "Kombi" }
	for k = 0, 6 do
		local x = PARK_X0 + 3 + k * 9
		B:teil(
			ordner,
			"Markierung",
			"Block",
			Vector3.new(0.35, 0.06, 11),
			CFrame.new(x, oben + 0.01, PARK_Z0 + 7.5),
			F.weiss,
			M.SmoothPlastic
		)
		if k < 6 then
			local p = Vector3.new(x + 4.5, oben, PARK_Z0 + 8)
			table.insert(K.erg.Parkplaetze, { cf = CFrame.lookAt(p, p + Vector3.new(0, 0, -1)), art = arten[k + 1] })
		end
	end
	B:teil(
		ordner,
		"Markierung",
		"Block",
		Vector3.new(54.35, 0.06, 0.35),
		CFrame.new(PARK_X0 + 30, oben + 0.01, PARK_Z0 + 13),
		F.weiss,
		M.SmoothPlastic
	)
	-- Gehweg-Streifen im Süden des Parkplatzes
	B:teil(
		ordner,
		"Gehweg",
		"Block",
		Vector3.new(bx - 1.2, 0.35, 5.2),
		CFrame.new(mx - 0.6, oben + 0.17, PARK_Z1 - 3.2),
		rgb(214, 210, 214),
		M.Concrete,
		true
	)

	-- Brüstung (Nord, West, Süd mit Lücke für die Treppe)
	local treppeX0, treppeX1 = -676, -664
	local function bruestung(x0, z0, x1, z1, versatz)
		local lx, lz = math.max(x1 - x0, 0.8), math.max(z1 - z0, 0.8)
		local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
		B:teil(
			ordner,
			"Bruestung",
			"Block",
			Vector3.new(lx, 1.3, lz),
			CFrame.new(cx, oben + 0.65, cz),
			F.creme,
			M.SmoothPlastic,
			true
		)
		-- versatz: Abdeckungen, die sich an Ecken überlappen, liegen minimal höher (kein Flackern)
		B:teil(
			ordner,
			"Abdeckung",
			"Block",
			Vector3.new(lx + 0.3, 0.3, lz + 0.3),
			CFrame.new(cx, oben + 1.45 + (versatz or 0), cz),
			F.rosaHell,
			M.SmoothPlastic,
			true
		)
	end
	bruestung(PARK_X0, PARK_Z0, PARK_X1 - 1, PARK_Z0 + 0.8)
	bruestung(PARK_X0, PARK_Z0 + 0.8, PARK_X0 + 0.8, PARK_Z1 - 0.8, 0.03)
	bruestung(PARK_X0, PARK_Z1 - 0.8, treppeX0, PARK_Z1)
	bruestung(treppeX1, PARK_Z1 - 0.8, PARK_X1 - 1, PARK_Z1)
	-- Blumenkästen auf der Brüstung
	for k = 0, 3 do
		local x = PARK_X0 + 10 + k * 17
		B:teil(
			ordner,
			"Blumenkasten",
			"Block",
			Vector3.new(3, 0.8, 1.2),
			CFrame.new(x, oben + 2, PARK_Z0 + 0.4),
			F.holzHell,
			M.WoodPlanks
		)
		for b = -1, 1 do
			B:teil(
				ordner,
				"Blume",
				"Ball",
				Vector3.new(0.9, 0.9, 0.9),
				CFrame.new(x + b, oben + 2.6, PARK_Z0 + 0.4),
				BIRNEN[(k + b) % #BIRNEN + 1]
			)
		end
	end
	-- Laternen an den Ecken (ohne eigenes Licht)
	B.untergrund = oben
	Perlenbucht.laterne(B, ordner, Vector3.new(PARK_X0 + 2, oben, PARK_Z1 - 2), F.rosa, false)
	Perlenbucht.laterne(B, ordner, Vector3.new(PARK_X0 + 2, oben, PARK_Z0 + 2), F.rosa, false)
	B.untergrund = nil
	-- Parkschild
	B:saeule(ordner, "Schildpfosten", Vector3.new(PARK_X1 - 4, oben, PARK_Z0 + 2), 6, 0.3, F.weiss)
	local schild = B:teil(
		ordner,
		"Parkschild",
		"Block",
		Vector3.new(2.6, 2.6, 0.2),
		CFrame.new(PARK_X1 - 4, oben + 6.4, PARK_Z0 + 2) * CFrame.Angles(0, math.rad(-90), 0),
		rgb(110, 160, 230)
	)
	B:schrift(schild, "P", Enum.NormalId.Front, F.weiss, 40)
	B:schrift(schild, "P", Enum.NormalId.Back, F.weiss, 40)

	-- Treppe hinunter zur Promenade (6 Stufen)
	local stufen = 6
	local tiefe = (PROM_Z0 - PARK_Z1) / stufen
	for k = 1, stufen do
		local stufeOben = oben - (oben - PROMENADE_Y) * k / stufen
		local z0 = PARK_Z1 + (k - 1) * tiefe
		local zm = z0 + tiefe / 2
		local bodenTief = bodenSpanne(CFrame.new((treppeX0 + treppeX1) / 2, 0, zm), 6, tiefe / 2)
		local u = math.min(bodenTief, stufeOben - 0.5) - 1
		B:imBoden(
			B:teil(
				ordner,
				"Stufe",
				"Block",
				Vector3.new(treppeX1 - treppeX0, stufeOben - u, tiefe + 0.05),
				CFrame.new((treppeX0 + treppeX1) / 2, (stufeOben + u) / 2, zm),
				F.holzHell,
				M.WoodPlanks,
				true
			)
		)
	end
	for _, x in { treppeX0 + 0.3, treppeX1 - 0.3 } do
		B:stab(
			ordner,
			"Handlauf",
			Vector3.new(x, oben + 2.6, PARK_Z1),
			Vector3.new(x, PROMENADE_Y + 2.6, PROM_Z0),
			0.3,
			F.weiss,
			M.SmoothPlastic,
			"Zylinder"
		)
		B:saeule(ordner, "Pfosten", Vector3.new(x, PROMENADE_Y, PROM_Z0 - 0.5), 2.6, 0.35, F.weiss)
	end
	B:flaeche("Treppe", (treppeX0 + treppeX1) / 2, (PARK_Z1 + PROM_Z0) / 2, 6, (PROM_Z0 - PARK_Z1) / 2 - 0.5)
	-- Parkplatz und Treppe für die Natur sperren (4 Kreise decken die Fläche samt Ecken ab)
	for k = 0, 3 do
		table.insert(K.erg.Hindernisse, { x = PARK_X0 + bx / 8 * (2 * k + 1), z = mz, r = 17 })
	end
	table.insert(K.erg.Hindernisse, { x = (treppeX0 + treppeX1) / 2, z = (PARK_Z1 + PROM_Z0) / 2, r = 9 })
	-- Keine Wegpunkte auf dem Parkplatz: Die Bewohner verbinden Punkte, deren Sichtlinie über die
	-- niedrige Brüstung geht, und würden dann an der Brüstung hängen bleiben oder neben der Treppe abstürzen.
end

----------------------------------------------------------------------
-- Promenade
----------------------------------------------------------------------

-- Teilt [a, b] in Stücke ohne die Ausnahme-Bereiche { {von, bis}, ... }
local function stueckeOhne(a: number, b: number, ausnahmen)
	local stuecke = { { a, b } }
	for _, aus in ausnahmen do
		local neu = {}
		for _, s in stuecke do
			if aus[2] <= s[1] or aus[1] >= s[2] then
				table.insert(neu, s)
			else
				if aus[1] > s[1] + 0.5 then
					table.insert(neu, { s[1], aus[1] })
				end
				if aus[2] < s[2] - 0.5 then
					table.insert(neu, { aus[2], s[2] })
				end
			end
		end
		stuecke = neu
	end
	return stuecke
end

-- Holzpromenade entlang des Strandes (erhöht auf Pfählen, mit Stufe zum Sand auf beiden Seiten)
local function bauePromenade(K)
	local B = K.B
	local ordner = Instance.new("Folder")
	ordner.Name = "Promenade"
	ordner.Parent = K.ordner
	local y = PROMENADE_Y
	local breite = PROM_Z1 - PROM_Z0
	local zm = (PROM_Z0 + PROM_Z1) / 2
	local abschnitte = math.ceil((PROM_X1 - PROM_X0) / 24)
	local laenge = (PROM_X1 - PROM_X0) / abschnitte
	for i = 0, abschnitte - 1 do
		local xa = PROM_X0 + i * laenge
		local xm = xa + laenge / 2
		B:teil(
			ordner,
			"Deck",
			"Block",
			Vector3.new(laenge + 0.05, 0.6, breite),
			CFrame.new(xm, y - 0.3, zm),
			F.holzHell,
			M.WoodPlanks,
			true
		)
		for _, z in { PROM_Z0 - 0.2, PROM_Z1 + 0.2 } do
			B:teil(
				ordner,
				"Blende",
				"Block",
				Vector3.new(laenge + 0.05, 1, 0.4),
				CFrame.new(xm, y - 0.7, z),
				F.holz,
				M.Wood,
				true
			)
		end
		for _, z in { PROM_Z0 + 1, zm, PROM_Z1 - 1 } do
			B:pfahl(ordner, "Pfahl", xa + 1, z, y - 0.6, 1, F.holzDunkel, M.Wood)
		end
	end
	B:pfahl(ordner, "Pfahl", PROM_X1 - 1, zm, y - 0.6, 1, F.holzDunkel, M.Wood)
	B:flaeche("Promenade", (PROM_X0 + PROM_X1) / 2, zm, (PROM_X1 - PROM_X0) / 2, breite / 2 + 2.2)

	-- Stufen zum Sand (nicht dort, wo Treppe und Steg anschließen)
	local function stufe(x0, x1, z0, z1)
		local xm2, zm2 = (x0 + x1) / 2, (z0 + z1) / 2
		local tief, hoch = bodenSpanne(CFrame.new(xm2, 0, zm2), (x1 - x0) / 2, (z1 - z0) / 2)
		local stufeOben = math.max(hoch + 0.3, (y + tief) / 2)
		if stufeOben > y - 0.6 then
			return
		end
		local u = tief - 1
		B:imBoden(
			B:teil(
				ordner,
				"Stufe",
				"Block",
				Vector3.new(x1 - x0, stufeOben - u, z1 - z0),
				CFrame.new(xm2, (stufeOben + u) / 2, zm2),
				F.holz,
				M.WoodPlanks,
				true
			)
		)
	end
	for i = 0, abschnitte - 1 do
		local xa = PROM_X0 + i * laenge
		for _, s in stueckeOhne(xa, xa + laenge, { { -677, -663 } }) do
			stufe(s[1], s[2], PROM_Z0 - 2.6, PROM_Z0 - 0.4)
		end
		for _, s in stueckeOhne(xa, xa + laenge, { { STEG_X - 10, STEG_X + 10 } }) do
			stufe(s[1], s[2], PROM_Z1 + 0.4, PROM_Z1 + 2.6)
		end
	end

	-- Laternen, Bänke und Blumenkübel auf der Nordkante
	B.untergrund = y
	for k = 0, 7 do
		local x = -770 + k * 36
		Perlenbucht.laterne(B, ordner, Vector3.new(x, y, PROM_Z0 + 0.9), BUNT[k % #BUNT + 1], k == 1 or k == 5)
	end
	for _, x in { -752, -716, -608, -572, -536 } do
		Perlenbucht.bank(B, ordner, CFrame.new(x, y, PROM_Z0 + 1.6) * CFrame.Angles(0, math.pi, 0))
	end
	for _, x in { -680, -626, -514 } do
		B:imBoden(
			B:saeule(ordner, "Kuebel", Vector3.new(x, y, PROM_Z0 + 1.4), 1.4, 2.2, F.rosaHell, M.SmoothPlastic, true)
		)
		B:teil(
			ordner,
			"Busch",
			"Ball",
			Vector3.new(2.4, 2.4, 2.4),
			CFrame.new(x, y + 2.2, PROM_Z0 + 1.4),
			F.blattGruen,
			M.Grass
		)
		B:teil(ordner, "Bluete", "Ball", Vector3.new(0.7, 0.7, 0.7), CFrame.new(x + 0.6, y + 3.2, PROM_Z0 + 1), F.rosa)
	end

	-- Torbogen "Perlenbucht" am Anfang des Stegs
	local zt = PROM_Z1 + 3
	for _, s in { -1, 1 } do
		local x = STEG_X + s * 8
		B:imBoden(B:saeule(ordner, "Torsaeule", Vector3.new(x, y, zt), 9, 1.6, F.weiss, M.SmoothPlastic, true))
		B:saeule(ordner, "Saeulenring", Vector3.new(x, y + 4, zt), 0.6, 1.9, F.rosa)
		B:teil(ordner, "Saeulenkugel", "Ball", Vector3.new(2.2, 2.2, 2.2), CFrame.new(x, y + 9.6, zt), F.rosa)
	end
	B.untergrund = nil
	local bogenTeile = 10
	for k = 0, bogenTeile - 1 do
		local w1 = math.pi * k / bogenTeile
		local w2 = math.pi * (k + 1) / bogenTeile
		local a = Vector3.new(STEG_X + math.cos(w1) * 8, y + 9.6 + math.sin(w1) * 3.2, zt)
		local b = Vector3.new(STEG_X + math.cos(w2) * 8, y + 9.6 + math.sin(w2) * 3.2, zt)
		B:stab(ordner, "Bogen", a, b, 0.7, F.himmel, M.SmoothPlastic, "Zylinder")
		local birne = B:teil(
			ordner,
			"Birne",
			"Ball",
			Vector3.new(0.6, 0.6, 0.6),
			CFrame.new(a + Vector3.new(0, 0.5, -0.4)),
			BIRNEN[k % #BIRNEN + 1]
		)
		B:nachtlicht(birne)
	end
	local tafel = B:teil(
		ordner,
		"Torschild",
		"Block",
		Vector3.new(13, 2.6, 0.4),
		CFrame.new(STEG_X, y + 10.6, zt),
		F.creme,
		M.SmoothPlastic
	)
	B:schrift(tafel, "🐚 Perlenbucht 🐚", Enum.NormalId.Front, rgb(230, 110, 150), 30)
	local rand =
		B:teil(ordner, "Schildrand", "Block", Vector3.new(13.4, 3, 0.3), CFrame.new(STEG_X, y + 10.6, zt + 0.1), F.rosa)
	B:schrift(rand, "Viel Spaß am Strand!", Enum.NormalId.Back, F.weiss, 30)

	for x = PROM_X0 + 6, PROM_X1 - 4, 20 do
		table.insert(K.erg.Wegpunkte, Vector3.new(x, y + 0.5, zm))
	end
end

----------------------------------------------------------------------
-- Strandhäuschen, Eisdiele, Rettungsturm, Volleyball
----------------------------------------------------------------------

-- Satteldach mit Streifen (First entlang der eigenen Z-Achse). cf = Mitte der Traufe (Wandoberkante).
local function streifenDach(B, eltern, cf: CFrame, breite, tiefe, hoehe, farben, streifen)
	local stueck = tiefe / streifen
	for i = 0, streifen - 1 do
		local z = -tiefe / 2 + (i + 0.5) * stueck
		local farbe = farben[i % #farben + 1]
		for _, s in { -1, 1 } do
			B:teil(
				eltern,
				"Dach",
				"Keil",
				Vector3.new(stueck + 0.02, hoehe, breite / 2),
				cf * CFrame.new(s * breite / 4, hoehe / 2, z) * CFrame.Angles(0, -s * math.pi / 2, 0),
				farbe,
				M.SmoothPlastic,
				true
			)
		end
	end
	B:teil(
		eltern,
		"First",
		"Zylinder",
		Vector3.new(tiefe + 0.3, 0.5, 0.5),
		cf * CFrame.new(0, hoehe, 0) * CFrame.Angles(0, math.pi / 2, 0),
		F.weiss
	)
end
Perlenbucht.streifenDach = streifenDach

-- Buntes Strandhäuschen, Tür nach Süden (+Z)
local function strandhaus(K, x, z, farbe, dachFarbe, nr)
	local B = K.B
	local modell = Instance.new("Model")
	modell.Name = "Strandhaus" .. nr
	modell.Parent = K.ordnerBauten
	local cf = CFrame.new(x, 0, z) * CFrame.Angles(0, math.pi, 0) -- lokale -Z zeigt nach Süden
	local tief, hoch = bodenSpanne(cf, 4.2, 3.8)
	local y = hoch + 0.5
	B:imBoden(
		B:teil(
			modell,
			"Sockel",
			"Block",
			Vector3.new(8.4, y - tief + 1, 7.6),
			cf * CFrame.new(0, (y + tief - 1) / 2, 0),
			F.holz,
			M.WoodPlanks,
			true
		)
	)
	local basis = cf + Vector3.new(0, y, 0)
	B:teil(modell, "Haus", "Block", Vector3.new(7, 6.5, 6), basis * CFrame.new(0, 3.25, 0.4), farbe, M.WoodPlanks, true)
	for _, e in { { -3.5, -2.6 }, { 3.5, -2.6 }, { -3.5, 3.4 }, { 3.5, 3.4 } } do
		B:teil(modell, "Ecke", "Block", Vector3.new(0.4, 6.5, 0.4), basis * CFrame.new(e[1], 3.25, e[2]), F.weiss)
	end
	B:teil(modell, "Tuerrahmen", "Block", Vector3.new(3, 5, 0.2), basis * CFrame.new(0, 2.5, -2.65), F.weiss)
	B:teil(modell, "Tuer", "Block", Vector3.new(2.4, 4.6, 0.25), basis * CFrame.new(0, 2.35, -2.7), dachFarbe)
	B:teil(
		modell,
		"Bullauge",
		"Zylinder",
		Vector3.new(0.3, 1.2, 1.2),
		basis * CFrame.new(0, 3.4, -2.85) * CFrame.Angles(0, math.pi / 2, 0),
		F.glas,
		M.Glass
	)
	B:teil(modell, "Knauf", "Ball", Vector3.new(0.35, 0.35, 0.35), basis * CFrame.new(0.8, 2.2, -2.9), F.gold)
	for _, s in { -1, 1 } do
		local f = B:teil(
			modell,
			"Fenster",
			"Block",
			Vector3.new(0.2, 1.6, 1.8),
			basis * CFrame.new(s * 3.55, 3.8, 0.6),
			F.glas,
			M.Glass
		)
		B:fenster(f)
		B:teil(
			modell,
			"Fensterrahmen",
			"Block",
			Vector3.new(0.15, 2, 2.2),
			basis * CFrame.new(s * 3.5, 3.8, 0.6),
			F.weiss
		)
	end
	streifenDach(B, modell, basis * CFrame.new(0, 6.5, 0.4), 8.4, 7.4, 3, { dachFarbe, F.weiss }, 4)
	-- Rettungsring an jedem zweiten Häuschen
	if nr % 2 == 0 then
		B:teil(
			modell,
			"Ring",
			"Zylinder",
			Vector3.new(0.4, 1.8, 1.8),
			basis * CFrame.new(2.4, 3.6, -2.75) * CFrame.Angles(0, math.pi / 2, 0),
			F.rot
		)
		B:teil(
			modell,
			"RingInnen",
			"Zylinder",
			Vector3.new(0.45, 0.9, 0.9),
			basis * CFrame.new(2.4, 3.6, -2.75) * CFrame.Angles(0, math.pi / 2, 0),
			farbe
		)
	end
	B:flaeche(modell.Name, x, z, 4.2, 3.8, true)
	table.insert(K.erg.Hindernisse, { x = x, z = z, r = 6 })
end

-- Eisdiele "Glibberino" mit Riesen-Eistüte auf dem Dach und Briefkasten 501
local function eisdiele(K, x, z)
	local B = K.B
	local modell = Instance.new("Model")
	modell.Name = "Eisdiele"
	modell.Parent = K.ordnerBauten
	local tief, hoch = bodenSpanne(CFrame.new(x, 0, z), 8, 8)
	local y = hoch + 0.6
	B:imBoden(B:saeule(modell, "Sockel", Vector3.new(x, tief - 1, z), y - tief + 1, 16, F.holzHell, M.WoodPlanks, true))
	B:saeule(modell, "Haus", Vector3.new(x, y, z), 7, 11, F.mint, M.SmoothPlastic, true)
	B:saeule(modell, "Sockelband", Vector3.new(x, y, z), 0.8, 11.3, F.weiss)
	B:saeule(modell, "Traufe", Vector3.new(x, y + 6.6, z), 0.6, 12.4, F.weiss, M.SmoothPlastic, true)
	-- Verkaufsfenster nach Süden
	local vorne = CFrame.new(x, y, z + 5.6)
	B:teil(
		modell,
		"Vorbau",
		"Block",
		Vector3.new(8, 5.6, 2),
		vorne * CFrame.new(0, 2.8, 0),
		F.mint,
		M.SmoothPlastic,
		true
	)
	local scheibe =
		B:teil(modell, "Scheibe", "Block", Vector3.new(6, 2.4, 0.2), vorne * CFrame.new(0, 3.3, 1.02), F.glas, M.Glass)
	B:fenster(scheibe)
	B:teil(
		modell,
		"Theke",
		"Block",
		Vector3.new(7.4, 0.4, 1.4),
		vorne * CFrame.new(0, 2, 1.4),
		F.weiss,
		M.SmoothPlastic,
		true
	)
	for i = 0, 5 do
		local farbe = if i % 2 == 0 then F.rosa else F.weiss
		B:teil(
			modell,
			"Markise",
			"Block",
			Vector3.new(1.4, 0.2, 2.6),
			vorne * CFrame.new(-3.5 + i * 1.4, 5.3, 1.9) * CFrame.Angles(math.rad(-22), 0, 0),
			farbe,
			M.Fabric
		)
	end
	local tafel = B:teil(modell, "Schild", "Block", Vector3.new(8, 1.6, 0.3), vorne * CFrame.new(0, 6.6, 1.1), F.creme)
	B:schrift(tafel, "🍦 Eisdiele Glibberino", Enum.NormalId.Back, rgb(230, 110, 150), 30)
	local lampe =
		B:teil(modell, "Lampe", "Ball", Vector3.new(0.9, 0.9, 0.9), vorne * CFrame.new(0, 4.9, 1.4), rgb(255, 236, 200))
	B:nachtlicht(lampe)
	B:licht(lampe, rgb(255, 210, 220), 24, 1.2)
	-- Dach und Riesen-Eistüte
	B:kegel(modell, "Dach", Vector3.new(x, y + 6.9, z), 7.4, 3, 10, { F.rosa, F.weiss }, M.SmoothPlastic)
	local tuete = Vector3.new(x, y + 15.5, z)
	B:kegel(modell, "Waffel", tuete, 2.6, -6.4, 8, { rgb(222, 170, 110), rgb(200, 146, 92) }, M.SmoothPlastic)
	B:teil(modell, "Kugel", "Ball", Vector3.new(4.6, 4.6, 4.6), CFrame.new(tuete + Vector3.new(0, 0.9, 0)), F.rosaHell)
	B:teil(modell, "Kugel", "Ball", Vector3.new(4, 4, 4), CFrame.new(tuete + Vector3.new(0, 3.9, 0)), F.mint)
	B:teil(modell, "Kugel", "Ball", Vector3.new(3.4, 3.4, 3.4), CFrame.new(tuete + Vector3.new(0, 6.5, 0)), F.vanille)
	B:teil(modell, "Kirsche", "Ball", Vector3.new(1.2, 1.2, 1.2), CFrame.new(tuete + Vector3.new(0, 8.6, 0)), F.rot)
	-- Tischchen
	for _, t in { { x - 15, z + 3 }, { x - 15, z + 10 } } do
		local ty = boden(t[1], t[2])
		B:imBoden(B:saeule(modell, "Tischbein", Vector3.new(t[1], ty - 0.5, t[2]), 3.3, 0.35, F.weiss))
		B:saeule(modell, "Tisch", Vector3.new(t[1], ty + 2.8, t[2]), 0.25, 3, F.weiss, M.SmoothPlastic, true)
		for _, s in { -1, 1 } do
			B:imBoden(
				B:saeule(
					modell,
					"Hocker",
					Vector3.new(t[1] + s * 2.4, ty - 0.5, t[2]),
					2.3,
					1.4,
					F.rosaHell,
					M.SmoothPlastic,
					true
				)
			)
		end
	end
	-- Eiskarte auf einem Ständer rechts neben dem Fenster
	local kartenCF = vorne * CFrame.new(5.2, 0, 0.4) * CFrame.Angles(0, math.rad(-20), 0)
	for _, sx in { -0.9, 0.9 } do
		B:stab(
			modell,
			"Kartenbein",
			(kartenCF * CFrame.new(sx, -0.2, 0)).Position,
			(kartenCF * CFrame.new(sx, 4.4, 0)).Position,
			0.2,
			F.weiss,
			M.SmoothPlastic,
			"Block"
		)
	end
	local eiskarte = B:teil(
		modell,
		"Eiskarte",
		"Block",
		Vector3.new(2.4, 3.2, 0.2),
		kartenCF * CFrame.new(0, 2.8, 0.1),
		F.rosaHell,
		M.SmoothPlastic,
		true
	)
	local zeilen = { "🍦 Eiskarte" }
	for _, k in (Config.Eis and Config.Eis.Karte) or {} do
		table.insert(zeilen, string.format("%s  %d 💎", k.name, k.preis))
	end
	B:schrift(eiskarte, table.concat(zeilen, "\n"), Enum.NormalId.Back, rgb(140, 60, 100), 50)
	-- Für Leckereien.luau: Eis kaufen an der Theke (Basis schaut mit -Z nach draußen, also nach Süden)
	modell:SetAttribute("Basis", vorne * CFrame.Angles(0, math.pi, 0))
	markiere(modell, "Eisdiele")
	B:flaeche("Eisdiele", x, z + 0.8, 8, 8.8, true)
	B:flaeche("Eistische", x - 15, z + 6.5, 3.5, 5, true)
	table.insert(K.erg.Hindernisse, { x = x, z = z, r = 12 })
	-- Briefkasten an der Promenade
	local bx, bz = x + 9, PROM_Z0 - 4.4
	local kasten = Perlenbucht.briefkasten(
		B,
		modell,
		CFrame.new(bx, boden(bx, bz) - 0.4, bz) * CFrame.Angles(0, math.pi, 0),
		501,
		F.himmel
	)
	table.insert(K.erg.Briefkaesten, kasten)
	-- Wegpunkt auf der Promenade neben dem Briefkasten (der Sockel der Eisdiele ist für Bewohner zu hoch)
	table.insert(K.erg.Wegpunkte, Vector3.new(bx, PROMENADE_Y + 0.5, PROM_Z0 + 1.5))
end

-- Rettungsturm auf Stelzen mit Rampe
local function rettungsturm(K, x, z)
	local B = K.B
	local modell = Instance.new("Model")
	modell.Name = "Rettungsturm"
	modell.Parent = K.ordnerBauten
	local _, hoch = bodenSpanne(CFrame.new(x, 0, z), 3, 3)
	local y = hoch + 7
	for _, e in { { -2.6, -2.6 }, { 2.6, -2.6 }, { -2.6, 2.6 }, { 2.6, 2.6 } } do
		B:pfahl(modell, "Stelze", x + e[1], z + e[2], y, 0.8, F.weiss, M.SmoothPlastic, "Block")
		B:teil(modell, "Streifen", "Block", Vector3.new(0.85, 1, 0.85), CFrame.new(x + e[1], y - 2, z + e[2]), F.rot)
	end
	for _, s in { -1, 1 } do
		B:stab(
			modell,
			"Strebe",
			Vector3.new(x + s * 2.6, y - 6, z - 2.6),
			Vector3.new(x - s * 2.6, y - 0.6, z - 2.6),
			0.35,
			F.weiss
		)
		B:stab(
			modell,
			"Strebe",
			Vector3.new(x + s * 2.6, y - 6, z + 2.6),
			Vector3.new(x - s * 2.6, y - 0.6, z + 2.6),
			0.35,
			F.weiss
		)
	end
	B:teil(
		modell,
		"Plattform",
		"Block",
		Vector3.new(7.4, 0.5, 7.4),
		CFrame.new(x, y - 0.25, z),
		F.holzHell,
		M.WoodPlanks,
		true
	)
	B:teil(
		modell,
		"Kabine",
		"Block",
		Vector3.new(5, 3.6, 4.4),
		CFrame.new(x, y + 1.8, z + 0.4),
		F.rot,
		M.SmoothPlastic,
		true
	)
	for _, s in { -1, 1 } do
		local f = B:teil(
			modell,
			"Fenster",
			"Block",
			Vector3.new(0.2, 1.4, 2.6),
			CFrame.new(x + s * 2.52, y + 2.3, z + 0.4),
			F.glas,
			M.Glass
		)
		B:fenster(f)
	end
	local f = B:teil(
		modell,
		"Fenster",
		"Block",
		Vector3.new(3.6, 1.4, 0.2),
		CFrame.new(x, y + 2.3, z + 2.62),
		F.glas,
		M.Glass
	)
	B:fenster(f)
	streifenDach(
		B,
		modell,
		CFrame.new(x, y + 3.6, z + 0.4) * CFrame.Angles(0, math.pi / 2, 0),
		5.8,
		6,
		1.6,
		{ F.weiss, F.rot },
		3
	)
	for _, s in { -1, 1 } do
		B:stab(
			modell,
			"Gelaender",
			Vector3.new(x - 3.6, y + 1.4, z + s * 3.6),
			Vector3.new(x + 3.6, y + 1.4, z + s * 3.6),
			0.25,
			F.weiss
		)
		B:saeule(modell, "Pfosten", Vector3.new(x - 3.6, y, z + s * 3.6), 1.4, 0.25, F.weiss)
		B:saeule(modell, "Pfosten", Vector3.new(x + 3.6, y, z + s * 3.6), 1.4, 0.25, F.weiss)
	end
	-- Rampe nach Osten zum Sand
	local ende = Vector3.new(x + 15, boden(x + 15, z) - 0.2, z)
	local anfang = Vector3.new(x + 3.7, y - 0.25, z)
	local rampe = B:stab(modell, "Rampe", anfang, ende, 0.4, F.holz, M.WoodPlanks, "Block", true)
	if rampe then
		rampe.Size = Vector3.new(2.6, 0.4, (anfang - ende).Magnitude)
	end
	B:pfahl(modell, "Rampenstuetze", x + 9, z, (anfang.Y + ende.Y) / 2 - 0.3, 0.6, F.holz, M.Wood, "Block")
	-- Fahne und Rettungsring
	B:saeule(modell, "Fahnenmast", Vector3.new(x + 2.2, y + 4.5, z - 1), 4.5, 0.2, F.weiss)
	B:teil(modell, "Fahne", "Block", Vector3.new(0.05, 1.2, 2), CFrame.new(x + 2.2, y + 8.3, z - 2), F.rot, M.Fabric)
	B:teil(
		modell,
		"Fahne2",
		"Block",
		Vector3.new(0.06, 0.6, 2),
		CFrame.new(x + 2.2, y + 8.0, z - 2),
		F.vanille,
		M.Fabric
	)
	B:teil(
		modell,
		"Ring",
		"Zylinder",
		Vector3.new(0.4, 1.8, 1.8),
		CFrame.new(x, y + 1.8, z - 1.86) * CFrame.Angles(0, math.pi / 2, 0),
		F.weiss
	)
	B:teil(
		modell,
		"RingRot",
		"Zylinder",
		Vector3.new(0.45, 1.0, 1.0),
		CFrame.new(x, y + 1.8, z - 1.86) * CFrame.Angles(0, math.pi / 2, 0),
		F.rot
	)
	B:flaeche("Rettungsturm", x + 5.5, z, 9.5, 4)
	table.insert(K.erg.Hindernisse, { x = x, z = z, r = 6 })
end

-- Volleyballfeld mit Netz (lange Seite entlang X)
local function volleyball(K, x, z)
	local B = K.B
	local modell = Instance.new("Model")
	modell.Name = "Volleyball"
	modell.Parent = K.ordnerBauten
	local blau = rgb(110, 160, 230)
	for _, s in { -1, 1 } do
		B:teil(
			modell,
			"Linie",
			"Block",
			Vector3.new(28, 0.1, 0.4),
			bodenCF(x, z + s * 7, math.pi / 2, 28) * CFrame.Angles(0, -math.pi / 2, 0),
			blau,
			M.Fabric
		)
		B:teil(modell, "Linie", "Block", Vector3.new(0.4, 0.1, 14), bodenCF(x + s * 14, z, 0, 14), blau, M.Fabric)
		B:pfahl(modell, "Netzpfosten", x, z + s * 8, boden(x, z + s * 8) + 8, 0.45, F.weiss, M.SmoothPlastic)
	end
	local hNetz = (boden(x, z - 8) + boden(x, z + 8)) / 2 + 6.6
	B:teil(modell, "Netz", "Block", Vector3.new(0.12, 2.6, 16), CFrame.new(x, hNetz, z), F.weiss, M.Fabric).Transparency =
		0.45
	B:teil(modell, "Netzband", "Block", Vector3.new(0.2, 0.35, 16), CFrame.new(x, hNetz + 1.3, z), F.weiss)
	B:teil(
		modell,
		"Ball",
		"Ball",
		Vector3.new(1.4, 1.4, 1.4),
		CFrame.new(x - 6, boden(x - 6, z + 2) + 0.55, z + 2),
		F.vanille
	)
	B:flaeche("Volleyball", x, z, 14, 8.5, true)
	table.insert(K.erg.Hindernisse, { x = x, z = z, r = 16 })
end

local function baueBauten(K)
	local ordner = Instance.new("Folder")
	ordner.Name = "Strandbauten"
	ordner.Parent = K.ordner
	K.ordnerBauten = ordner
	local nr = 0
	for i, x in { -782, -771, -760, -749, -738, -727, -529, -518, -507 } do
		nr += 1
		local z = if x > -600 then 250 else 246
		strandhaus(K, x, z, BUNT[i % #BUNT + 1], DACH[i % #DACH + 1], nr)
	end
	eisdiele(K, -552, 243)
	rettungsturm(K, -716, 289)
	volleyball(K, -762, 284)
end

----------------------------------------------------------------------
-- Strandleben: Schirme, Liegestühle, Handtücher, Sandburgen, Palmen
----------------------------------------------------------------------

-- Liegt (x, z) frei von allen bisher gemerkten Bauten (mit Rand)?
local function istFrei(B, x: number, z: number, rand: number): boolean
	for _, f in B.flaechen do
		if math.abs(x - f.x) < f.rx + rand and math.abs(z - f.z) < f.rz + rand then
			return false
		end
	end
	return true
end

local function baueStrandleben(K)
	local B = K.B
	local zufall = K.zufall
	local ordner = Instance.new("Folder")
	ordner.Name = "Strandleben"
	ordner.Parent = K.ordner

	-- Liegeplätze: Sonnenschirm mit zwei Liegestühlen oder Handtüchern
	local plaetze = { -738, -700, -684, -662, -620, -604, -588, -572, -556, -540, -524, -508 }
	for i, x in plaetze do
		local z = if i % 2 == 0 then 281 else 288
		if istFrei(B, x, z, 4) and boden(x, z + 3) > 0.15 then
			local a = BUNT[(i * 3) % #BUNT + 1]
			local b = if i % 3 == 0 then F.weiss else DACH[i % #DACH + 1]
			Perlenbucht.sonnenschirm(B, ordner, x, z, a, b)
			if i % 3 == 1 then
				Perlenbucht.handtuch(B, ordner, x - 2.2, z + 2.5, zufall:NextNumber(-0.2, 0.2), a, F.weiss)
				Perlenbucht.handtuch(
					B,
					ordner,
					x + 2.2,
					z + 2.5,
					zufall:NextNumber(-0.2, 0.2),
					DACH[(i + 1) % #DACH + 1],
					F.weiss
				)
			else
				for _, s in { -1, 1 } do
					local lx, lz = x + s * 2.1, z + 1.5
					Perlenbucht.liegestuhl(B, ordner, bodenCF(lx, lz, 0, 6), if s < 0 then a else b)
				end
			end
			B:flaeche("Liegeplatz", x, z + 1.5, 4.6, 4.5)
			-- (keine Wegpunkte im Sand: die Stufen hinauf zur Promenade sind für Bewohner zu hoch)
		end
	end

	-- Sandburgen nahe am Wasser
	for i, p in { { -690, 296 }, { -598, 295 }, { -530, 293 } } do
		if istFrei(B, p[1], p[2], 3) and boden(p[1], p[2]) > 0.1 then
			Perlenbucht.sandburg(B, ordner, p[1], p[2], BIRNEN[i % #BIRNEN + 1])
			B:flaeche("Sandburg", p[1], p[2], 3, 3)
		end
	end

	-- Palmen hinter den Häuschen, neben der Treppe und am Strand
	local palmen = {
		{ -787, 236 },
		{ -766, 236 },
		{ -744, 237 },
		{ -719, 256 },
		{ -652, 256 },
		{ -598, 257 },
		{ -575, 258 },
		{ -495, 254 },
		{ -786, 279 },
		{ -742, 296 },
		{ -679, 297 },
		{ -585, 299 },
		{ -500, 283 },
	}
	for i, p in palmen do
		if istFrei(B, p[1], p[2], 1.5) and boden(p[1], p[2]) > 0.15 then
			if i == 2 or i == 6 then
				-- zwei Gelee-Bäume hinter den Häuschen (leuchten abends)
				Perlenbucht.geleebaum(B, ordner, p[1], p[2], 0.9, i == 2)
			else
				Perlenbucht.palme(B, ordner, p[1], p[2], zufall)
			end
			B:flaeche("Palme", p[1], p[2], 1.2, 1.2)
		end
	end

	-- Muscheln im Sand (zufällig, aber immer gleich)
	local gesetzt = 0
	local versuche = 0
	while gesetzt < 18 and versuche < 200 do
		versuche += 1
		local x = zufall:NextNumber(-785, -495)
		local z = zufall:NextNumber(274, 300)
		local h = boden(x, z)
		if h > 0.1 and h < 2.5 and istFrei(B, x, z, 1) then
			gesetzt += 1
			local farbe = ({ F.rosaHell, F.creme, F.aprikose, F.lavendel, F.lachs })[gesetzt % 5 + 1]
			Perlenbucht.muschel(B, ordner, x, z, zufall:NextNumber(0.6, 1), farbe, zufall:NextNumber(0, math.pi * 2))
		end
	end

	-- Hinweistafel am Strand
	local tx, tz = -621, 257
	B:imBoden(
		B:teil(
			ordner,
			"Tafelpfosten",
			"Block",
			Vector3.new(0.4, 6, 0.4),
			CFrame.new(tx - 2.2, boden(tx - 2.2, tz) + 1.8, tz),
			F.weiss
		)
	)
	B:imBoden(
		B:teil(
			ordner,
			"Tafelpfosten",
			"Block",
			Vector3.new(0.4, 6, 0.4),
			CFrame.new(tx + 2.2, boden(tx + 2.2, tz) + 1.8, tz),
			F.weiss
		)
	)
	local tafel = B:teil(
		ordner,
		"Strandtafel",
		"Block",
		Vector3.new(5.2, 2.8, 0.3),
		CFrame.new(tx, math.max(boden(tx - 2.2, tz), boden(tx + 2.2, tz)) + 3.8, tz),
		F.himmel
	)
	B:schrift(tafel, "Perlenbucht\nBaden erlaubt 🌊", Enum.NormalId.Back, F.weiss, 30)
	B:schrift(tafel, "Riesenrad 🎡 am Ende des Stegs", Enum.NormalId.Front, F.weiss, 30)
end

----------------------------------------------------------------------
-- Steg und Plattform
----------------------------------------------------------------------

-- Geländer entlang einer Strecke (Pfosten alle ~abstand Studs, zwei Holme)
local function gelaender(B, eltern, a: Vector3, b: Vector3, abstand: number, farbe: Color3)
	local laenge = (b - a).Magnitude
	local n = math.max(1, math.floor(laenge / abstand + 0.5))
	for i = 0, n do
		local p = a:Lerp(b, i / n)
		B:saeule(eltern, "Geländerpfosten", p, 3, 0.4, farbe, M.SmoothPlastic, true)
	end
	B:stab(
		eltern,
		"Handlauf",
		a + Vector3.new(0, 3, 0),
		b + Vector3.new(0, 3, 0),
		0.4,
		farbe,
		M.SmoothPlastic,
		"Zylinder",
		true
	)
	B:stab(
		eltern,
		"Zwischenholm",
		a + Vector3.new(0, 1.6, 0),
		b + Vector3.new(0, 1.6, 0),
		0.25,
		farbe,
		M.SmoothPlastic,
		"Zylinder"
	)
end
Perlenbucht.gelaender = gelaender

-- Kleiner Stand mit gestreiftem Dach (Kasse, Zuckerwatte). Front nach -Z gedreht um `drehung`.
local function stand(K, eltern, x, z, drehung, farbe, text)
	local B = K.B
	local modell = Instance.new("Model")
	modell.Name = "Stand"
	modell.Parent = eltern
	local cf = CFrame.new(x, PROMENADE_Y, z) * CFrame.Angles(0, drehung, 0)
	B:teil(modell, "Unterbau", "Block", Vector3.new(5, 3.4, 4), cf * CFrame.new(0, 1.7, 0.3), farbe, M.WoodPlanks, true)
	B:teil(
		modell,
		"Theke",
		"Block",
		Vector3.new(5.4, 0.35, 1.2),
		cf * CFrame.new(0, 3.55, -1.6),
		F.weiss,
		M.SmoothPlastic,
		true
	)
	for _, s in { -1, 1 } do
		B:teil(modell, "Stuetze", "Block", Vector3.new(0.35, 3.6, 0.35), cf * CFrame.new(s * 2.3, 5.2, -1.5), F.weiss)
		B:teil(modell, "Stuetze", "Block", Vector3.new(0.35, 3.6, 0.35), cf * CFrame.new(s * 2.3, 5.2, 2.1), F.weiss)
	end
	streifenDach(
		B,
		modell,
		cf * CFrame.new(0, 7, 0.3) * CFrame.Angles(0, math.pi / 2, 0),
		5.4,
		6,
		1.8,
		{ F.rosa, F.weiss },
		4
	)
	local tafel = B:teil(modell, "Schild", "Block", Vector3.new(4.6, 1.1, 0.2), cf * CFrame.new(0, 6.4, -1.7), F.creme)
	B:schrift(tafel, text, Enum.NormalId.Front, rgb(230, 110, 150), 40)
	return modell
end

-- Steg vom Strand in die Bucht und die große Plattform im Wasser
local function baueSteg(K)
	local B = K.B
	local ordner = Instance.new("Folder")
	ordner.Name = "Steg"
	ordner.Parent = K.ordner
	K.ordnerSteg = ordner
	local y = PROMENADE_Y
	local halb = STEG_BREITE / 2

	-- Deckplatten: Vorplatz am Torbogen, Steg, Plattform
	local function deck(x0, z0, x1, z1)
		B:teil(
			ordner,
			"Deck",
			"Block",
			Vector3.new(x1 - x0, 0.6, z1 - z0),
			CFrame.new((x0 + x1) / 2, y - 0.3, (z0 + z1) / 2),
			F.holzHell,
			M.WoodPlanks,
			true
		)
	end
	deck(STEG_X - 10, PROM_Z1 - 0.02, STEG_X + 10, 280)
	deck(STEG_X - halb, 280, STEG_X + halb, 305)
	deck(STEG_X - halb, 305, STEG_X + halb, PLATT_Z0)
	deck(PLATT_X0, PLATT_Z0, PLATT_X1, PLATT_Z1)
	-- Blenden an der Plattform
	for _, r in
		{
			{ (PLATT_X0 + PLATT_X1) / 2, PLATT_Z0 - 0.2, PLATT_X1 - PLATT_X0 + 0.8, 0.4 },
			{ (PLATT_X0 + PLATT_X1) / 2, PLATT_Z1 + 0.2, PLATT_X1 - PLATT_X0 + 0.8, 0.4 },
			{ PLATT_X0 - 0.2, (PLATT_Z0 + PLATT_Z1) / 2, 0.4, PLATT_Z1 - PLATT_Z0 },
			{ PLATT_X1 + 0.2, (PLATT_Z0 + PLATT_Z1) / 2, 0.4, PLATT_Z1 - PLATT_Z0 },
		}
	do
		B:teil(
			ordner,
			"Blende",
			"Block",
			Vector3.new(r[3], 1.2, r[4]),
			CFrame.new(r[1], y - 0.8, r[2]),
			F.himmel,
			M.SmoothPlastic,
			true
		)
	end

	-- Pfähle bis zum Meeresgrund
	for _, x in { STEG_X - 8.5, STEG_X + 8.5 } do
		B:pfahl(ordner, "Pfahl", x, 277, y - 0.6, 1.2, F.holzDunkel, M.Wood)
	end
	for z = 286, PLATT_Z0 - 4, 12 do
		for _, s in { -1, 1 } do
			B:pfahl(ordner, "Pfahl", STEG_X + s * (halb - 0.8), z, y - 0.6, 1.2, F.holzDunkel, M.Wood)
		end
		B:teil(
			ordner,
			"Querbalken",
			"Block",
			Vector3.new(STEG_BREITE, 0.8, 0.8),
			CFrame.new(STEG_X, y - 1, z),
			F.holzDunkel,
			M.Wood,
			true
		)
	end
	for x = PLATT_X0 + 4, PLATT_X1 - 3, 20 do
		for _, z in { PLATT_Z0 + 4, PLATT_Z0 + 25, PLATT_Z0 + 46, PLATT_Z1 - 4 } do
			B:pfahl(ordner, "Pfahl", x, z, y - 0.6, 1.8, F.holzDunkel, M.Wood)
		end
	end

	-- Geländer am Steg und rund um die Plattform (Lücke für den Steg)
	B.untergrund = y
	gelaender(
		B,
		ordner,
		Vector3.new(STEG_X - halb + 0.3, y, 280),
		Vector3.new(STEG_X - halb + 0.3, y, PLATT_Z0),
		5,
		F.weiss
	)
	gelaender(
		B,
		ordner,
		Vector3.new(STEG_X + halb - 0.3, y, 280),
		Vector3.new(STEG_X + halb - 0.3, y, PLATT_Z0),
		5,
		F.weiss
	)
	local r = 0.3
	gelaender(
		B,
		ordner,
		Vector3.new(PLATT_X0 + r, y, PLATT_Z0 + r),
		Vector3.new(STEG_X - halb, y, PLATT_Z0 + r),
		6,
		F.weiss
	)
	gelaender(
		B,
		ordner,
		Vector3.new(STEG_X + halb, y, PLATT_Z0 + r),
		Vector3.new(PLATT_X1 - r, y, PLATT_Z0 + r),
		6,
		F.weiss
	)
	gelaender(
		B,
		ordner,
		Vector3.new(PLATT_X0 + r, y, PLATT_Z1 - r),
		Vector3.new(PLATT_X1 - r, y, PLATT_Z1 - r),
		6,
		F.weiss
	)
	gelaender(
		B,
		ordner,
		Vector3.new(PLATT_X0 + r, y, PLATT_Z0 + r),
		Vector3.new(PLATT_X0 + r, y, PLATT_Z1 - r),
		6,
		F.weiss
	)
	gelaender(
		B,
		ordner,
		Vector3.new(PLATT_X1 - r, y, PLATT_Z0 + r),
		Vector3.new(PLATT_X1 - r, y, PLATT_Z1 - r),
		6,
		F.weiss
	)

	-- Laternen am Steg und auf der Plattform
	for _, z in { 292, 316 } do
		Perlenbucht.laterne(B, ordner, Vector3.new(STEG_X - halb + 1.2, y, z), F.rosa, false)
		Perlenbucht.laterne(B, ordner, Vector3.new(STEG_X + halb - 1.2, y, z + 12), F.himmel, false)
	end
	for i, p in
		{
			{ PLATT_X0 + 2, PLATT_Z0 + 2 },
			{ PLATT_X1 - 2, PLATT_Z0 + 2 },
			{ PLATT_X0 + 2, PLATT_Z1 - 2 },
			{ PLATT_X1 - 2, PLATT_Z1 - 2 },
			{ (PLATT_X0 + PLATT_X1) / 2, PLATT_Z1 - 2 },
		}
	do
		Perlenbucht.laterne(B, ordner, Vector3.new(p[1], y, p[2]), BUNT[i % #BUNT + 1], i == 4)
	end
	-- Bänke an der Südkante mit Blick aufs Meer
	for _, x in { -690, -612, -592 } do
		Perlenbucht.bank(B, ordner, CFrame.new(x, y, PLATT_Z1 - 3) * CFrame.Angles(0, math.pi, 0))
	end
	-- Kasse und Zuckerwatte
	stand(K, ordner, -624, 339, 0, F.lavendel, "🎟️ Kasse")
	stand(K, ordner, -590, 388, math.pi / 2, F.rosaHell, "🍭 Zuckerwatte")
	-- Rettungsringe am Geländer der Plattform (innen am Handlauf eingehängt)
	for _, x in { PLATT_X0 + 0.65, PLATT_X1 - 0.65 } do
		B:teil(
			ordner,
			"Rettungsring",
			"Zylinder",
			Vector3.new(0.4, 2, 2),
			CFrame.new(x, y + 2.6, 364) * CFrame.Angles(0, 0, 0),
			F.rot
		)
		B:teil(ordner, "RingWeiss", "Zylinder", Vector3.new(0.45, 1.1, 1.1), CFrame.new(x, y + 2.6, 364), F.weiss)
	end
	B.untergrund = nil
	B:flaeche("Steg", STEG_X, (280 + PLATT_Z0) / 2, halb, (PLATT_Z0 - 280) / 2)
	B:flaeche("Stegvorplatz", STEG_X, 276, 10, 4)
	-- Steg und Plattform (mit Riesenrad und Karussell) für die Natur sperren
	for z = 280, PLATT_Z0, 20 do
		table.insert(K.erg.Hindernisse, { x = STEG_X, z = z, r = 12 })
	end
	local px, pz = (PLATT_X0 + PLATT_X1) / 2, (PLATT_Z0 + PLATT_Z1) / 2
	table.insert(
		K.erg.Hindernisse,
		{ x = px, z = pz, r = math.ceil(math.sqrt((PLATT_X1 - px) ^ 2 + (PLATT_Z1 - pz) ^ 2)) + 1 }
	)

	-- Wegpunkte für Bewohner: in der Mitte des Stegs (erst ab z 288, damit schräge Verbindungen von der
	-- Promenade am Geländer enden statt über den Sand zu führen) und ein Rundweg um Riesenrad und
	-- Karussell auf der Plattform. Alle Strecken dazwischen sind frei und ohne Stufen.
	for z = 288, PLATT_Z0 - 2, 10 do
		table.insert(K.erg.Wegpunkte, Vector3.new(STEG_X, y + 0.5, z))
	end
	for _, p in
		{
			{ -640, 340 },
			{ -668, 340 },
			{ -688, 358 },
			{ -686, 386 },
			{ -660, 386 },
			{ -634, 386 },
			{ -612, 386 },
			{ -606, 336 },
			{ -582, 356 },
		}
	do
		table.insert(K.erg.Wegpunkte, Vector3.new(p[1], y + 0.5, p[2]))
	end
end

----------------------------------------------------------------------
-- Riesenrad "Glibberrad"
----------------------------------------------------------------------

local RAD_X, RAD_Z = -652, 368 -- Mitte des Rads (in X/Z)
local RAD_R = 27 -- Radius bis zu den Gondel-Aufhängungen (Durchmesser 54)
local RAD_Y = PROMENADE_Y + 39 -- Höhe der Achse (hoch genug, dass die großen Gondeln über dem Podest hängen)
local RAD_GRAD = 6 -- Grad pro Sekunde (eine Runde pro Minute)
local RAD_SPEICHEN = 12 -- = Anzahl der Gondeln
local RAD_KRANZ_Z = 3 -- Abstand der beiden Radkränze von der Mitte (in Z)

-- Setzt die Dreh-Attribute (siehe Drehteile.luau): Mitte, Achse, Grad, optional Aufrecht
local function setzeDrehung(modell, mitte: Vector3, achse: Vector3, grad: number, aufrecht: boolean?)
	modell:SetAttribute("Mitte", mitte)
	modell:SetAttribute("Achse", achse)
	modell:SetAttribute("Grad", grad)
	if aufrecht then
		modell:SetAttribute("Aufrecht", true)
	end
	-- Atomic: der Client bekommt das ganze Model auf einmal (sonst fehlen beim Drehen Teile)
	pcall(function()
		modell.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
	markiere(modell, "Dreht")
end
Perlenbucht.setzeDrehung = setzeDrehung

-- Ein Sitz zum Mitfahren (siehe src/server/Fahrgeschaefte.luau): echter Seat im drehenden Model, mit Prompt.
-- Man setzt sich nur über den Prompt, nicht durch Berühren (der Server kennt nur die Bau-Lage des Sitzes).
-- sprungBisY: optional, höchste Sitz-Höhe, bei der man noch abspringen darf (src/client/Mitfahren.luau).
local function mitfahrSitz(
	eltern: Instance,
	cf: CFrame,
	groesse: Vector3,
	farbe: Color3,
	sichtbar: boolean,
	fahrt: string,
	aktion: string,
	nah: Vector3,
	nahRadius: number,
	reichweite: number,
	sprungBisY: number?
): Seat
	local s = Instance.new("Seat")
	s.Name = "Sitz"
	s.Anchored = true
	s.Size = groesse
	s.CFrame = cf
	s.Color = farbe
	s.Material = M.SmoothPlastic
	s.TopSurface = Enum.SurfaceType.Smooth
	s.BottomSurface = Enum.SurfaceType.Smooth
	s.CanCollide = false
	s.CanTouch = false -- niemand setzt sich aus Versehen, nur über den Prompt
	s.CastShadow = false
	if not sichtbar then
		s.Transparency = 1
	end
	s:SetAttribute("Fahrt", fahrt)
	s:SetAttribute("Nah", nah)
	s:SetAttribute("NahRadius", nahRadius)
	if sprungBisY then
		s:SetAttribute("SprungBisY", sprungBisY)
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Einsteigen"
	prompt.ActionText = aktion
	prompt.ObjectText = fahrt
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = reichweite
	prompt.RequiresLineOfSight = false
	prompt.Parent = s
	s.Parent = eltern
	markiere(s, "Mitfahrsitz")
	return s
end

local function baueRiesenrad(K)
	local B = K.B
	local ordner = Instance.new("Folder")
	ordner.Name = "Riesenrad"
	ordner.Parent = K.ordnerSteg or K.ordner
	local y = PROMENADE_Y
	local mitte = Vector3.new(RAD_X, RAD_Y, RAD_Z)

	-- Festes Gestell: A-Böcke vorne und hinten, Achse, Querstreben
	local gestell = Instance.new("Model")
	gestell.Name = "Gestell"
	gestell.Parent = ordner
	B.untergrund = y
	for _, s in { -1, 1 } do
		local zs = RAD_Z + s * 6.5
		local oben = Vector3.new(RAD_X, RAD_Y, zs)
		for _, sx in { -1, 1 } do
			local fuss = Vector3.new(RAD_X + sx * 20, y, zs)
			B:imBoden(
				B:teil(
					gestell,
					"Fussplatte",
					"Block",
					Vector3.new(3.4, 0.8, 3.4),
					CFrame.new(fuss + Vector3.new(0, 0.3, 0)),
					F.stein,
					M.Concrete,
					true
				)
			)
			B:stab(gestell, "Bein", fuss, oben, 1.6, F.weiss, M.SmoothPlastic, "Block", true)
		end
		for _, h in { 12, 24 } do
			local breite = 20 * (1 - h / (RAD_Y - y))
			B:stab(
				gestell,
				"Riegel",
				Vector3.new(RAD_X - breite, y + h, zs),
				Vector3.new(RAD_X + breite, y + h, zs),
				0.9,
				F.rosa,
				M.SmoothPlastic,
				"Block",
				true
			)
		end
	end
	for _, sx in { -1, 1 } do
		-- nur tief unten: weiter oben würden Speichen und Gondeln durch die Strebe fahren
		for _, h in { 4 } do
			local x = RAD_X + sx * 20 * (1 - h / (RAD_Y - y))
			B:stab(
				gestell,
				"Querstrebe",
				Vector3.new(x, y + h, RAD_Z - 6.5),
				Vector3.new(x, y + h, RAD_Z + 6.5),
				0.7,
				F.rosaHell,
				M.SmoothPlastic,
				"Block",
				true
			)
		end
	end
	B:teil(
		gestell,
		"Achse",
		"Zylinder",
		Vector3.new(14.6, 1.6, 1.6),
		CFrame.new(mitte) * CFrame.Angles(0, math.pi / 2, 0),
		F.metall,
		M.Metal,
		true
	)
	for _, s in { -1, 1 } do
		B:teil(
			gestell,
			"Achskappe",
			"Ball",
			Vector3.new(2.4, 2.4, 2.4),
			CFrame.new(mitte + Vector3.new(0, 0, s * 7.3)),
			F.rosa
		)
	end
	-- Einstiegspodest unter dem Rad mit Stufen nach Norden
	B:imBoden(
		B:teil(
			gestell,
			"Podest",
			"Block",
			Vector3.new(12, 1.2, 10),
			CFrame.new(RAD_X, y + 0.6, RAD_Z),
			F.holzHell,
			M.WoodPlanks,
			true
		)
	)
	for k = 1, 2 do
		B:imBoden(
			B:teil(
				gestell,
				"Stufe",
				"Block",
				Vector3.new(6, 1.2 - k * 0.4, 1.4),
				CFrame.new(RAD_X, y + (1.2 - k * 0.4) / 2, RAD_Z - 5 - (k - 0.5) * 1.4),
				F.holz,
				M.WoodPlanks,
				true
			)
		)
	end
	-- Schild "Glibberrad"
	for _, sx in { -1, 1 } do
		B:imBoden(
			B:saeule(
				gestell,
				"Schildpfosten",
				Vector3.new(RAD_X + sx * 7.5, y, RAD_Z - 9.5),
				8.8,
				0.5,
				F.weiss,
				M.SmoothPlastic,
				true
			)
		)
	end
	local tafel = B:teil(
		gestell,
		"Schild",
		"Block",
		Vector3.new(15.6, 2.8, 0.4),
		CFrame.new(RAD_X, y + 7.4, RAD_Z - 9.5),
		F.creme
	)
	B:schrift(tafel, "🎡 Glibberrad", Enum.NormalId.Front, rgb(230, 110, 150), 30)
	B:schrift(tafel, "🎡 Glibberrad", Enum.NormalId.Back, rgb(230, 110, 150), 30)
	B.untergrund = nil
	B:flaeche("Riesenrad", RAD_X, RAD_Z, 22, 8)

	-- Das drehende Rad (Tag Dreht). Alles in der X-Y-Ebene, Achse = Z.
	local rad = Instance.new("Model")
	rad.Name = "Glibberrad"
	rad.Parent = ordner
	local nabe = B:teil(
		rad,
		"Nabe",
		"Zylinder",
		Vector3.new(7, 5, 5),
		CFrame.new(mitte) * CFrame.Angles(0, math.pi / 2, 0),
		F.rosa
	)
	for _, s in { -1, 1 } do
		B:teil(
			rad,
			"Nabenscheibe",
			"Zylinder",
			Vector3.new(0.4, 7, 7),
			CFrame.new(mitte + Vector3.new(0, 0, s * 3.6)) * CFrame.Angles(0, math.pi / 2, 0),
			F.weiss
		)
	end
	-- Glibb-Gesicht auf der Vorderseite der Nabe (Blick nach Norden)
	local gesicht = mitte + Vector3.new(0, 0, -3.85)
	B:teil(
		rad,
		"Gesicht",
		"Zylinder",
		Vector3.new(0.2, 6, 6),
		CFrame.new(gesicht) * CFrame.Angles(0, math.pi / 2, 0),
		F.glibb
	)
	for _, sx in { -1, 1 } do
		B:teil(
			rad,
			"Auge",
			"Ball",
			Vector3.new(1.5, 1.5, 1.5),
			CFrame.new(gesicht + Vector3.new(sx * 1.2, 0.7, -0.2)),
			F.weiss
		)
		B:teil(
			rad,
			"Pupille",
			"Ball",
			Vector3.new(0.7, 0.7, 0.7),
			CFrame.new(gesicht + Vector3.new(sx * 1.2, 0.6, -0.8)),
			F.dunkel
		)
	end
	B:nachtlicht(nabe)
	B:licht(nabe, rgb(255, 190, 220), 40, 1.4)

	local function amKreis(winkel: number, r: number, z: number): Vector3
		return mitte + Vector3.new(math.cos(winkel) * r, math.sin(winkel) * r, z)
	end
	for _, s in { -1, 1 } do
		local z = s * RAD_KRANZ_Z
		-- äußerer und innerer Kranz
		for _, kranz in
			{ { r = RAD_R, n = 24, dicke = 0.9, farbe = F.weiss }, { r = 15, n = 12, dicke = 0.6, farbe = F.rosaHell } }
		do
			for k = 0, kranz.n - 1 do
				local w1 = k / kranz.n * math.pi * 2
				local w2 = (k + 1) / kranz.n * math.pi * 2
				local a, b = amKreis(w1, kranz.r, z), amKreis(w2, kranz.r, z)
				local richtung = (b - a).Unit
				B:stab(
					rad,
					"Kranz",
					a - richtung * 0.4,
					b + richtung * 0.4,
					kranz.dicke,
					kranz.farbe,
					M.SmoothPlastic,
					"Zylinder"
				)
				if kranz.r == RAD_R then
					local birne = B:teil(
						rad,
						"Birne",
						"Ball",
						Vector3.new(0.8, 0.8, 0.8),
						CFrame.new(amKreis((w1 + w2) / 2, RAD_R + 0.75, z + s * 0.2)),
						BIRNEN[k % #BIRNEN + 1]
					)
					B:nachtlicht(birne)
				end
			end
		end
		-- Speichen
		for k = 0, RAD_SPEICHEN - 1 do
			local w = (k + 0.5) / RAD_SPEICHEN * math.pi * 2
			B:stab(rad, "Speiche", amKreis(w, 2.4, z), amKreis(w, RAD_R, z), 0.5, F.weiss, M.SmoothPlastic, "Block")
			if s < 0 then
				for _, r in { 9, 21 } do
					local birne = B:teil(
						rad,
						"Birne",
						"Ball",
						Vector3.new(0.7, 0.7, 0.7),
						CFrame.new(amKreis(w, r, z - 0.45)),
						BIRNEN[(k + r) % #BIRNEN + 1]
					)
					B:nachtlicht(birne)
				end
			end
		end
	end
	-- Querstangen, an denen die Gondeln hängen
	for k = 0, RAD_SPEICHEN - 1 do
		local w = k / RAD_SPEICHEN * math.pi * 2
		B:teil(
			rad,
			"Querstange",
			"Zylinder",
			Vector3.new(RAD_KRANZ_Z * 2 + 0.8, 0.6, 0.6),
			CFrame.new(amKreis(w, RAD_R, 0)) * CFrame.Angles(0, math.pi / 2, 0),
			F.metall,
			M.Metal
		)
	end
	rad.PrimaryPart = nabe
	setzeSicher(rad, "WorldPivot", CFrame.new(mitte))
	setzeDrehung(rad, mitte, Vector3.new(0, 0, 1), RAD_GRAD)

	-- Gondeln: eigene Models (NICHT Kinder des Rads), drehen um dieselbe Achse, bleiben aufrecht.
	-- PrimaryPart = Aufhängung genau auf der Querstange, damit die Gondel dort hängen bleibt.
	local gondeln = Instance.new("Folder")
	gondeln.Name = "Gondeln"
	gondeln.Parent = ordner
	for k = 0, RAD_SPEICHEN - 1 do
		local w = k / RAD_SPEICHEN * math.pi * 2
		local p = amKreis(w, RAD_R, 0)
		local farbe = BUNT[k % #BUNT + 1]
		local g = Instance.new("Model")
		g.Name = "Gondel" .. (k + 1)
		g.Parent = gondeln
		local function bei(dy: number): CFrame
			return CFrame.new(p + Vector3.new(0, dy, 0))
		end
		local aufhaengung = B:teil(g, "Aufhaengung", "Ball", Vector3.new(0.9, 0.9, 0.9), bei(0), F.metall, M.Metal)
		B:teil(
			g,
			"Haenger",
			"Zylinder",
			Vector3.new(1.8, 0.35, 0.35),
			bei(-0.9) * CFrame.Angles(0, 0, math.pi / 2),
			F.metall,
			M.Metal
		)
		-- Groß genug, dass ein Glibb darin sitzen kann. Nicht tiefer als 5.2 in Z: oben im Rad hängt die
		-- Gondel zwischen den Speichen (bei z = ±3) hindurch.
		B:teil(g, "Dach", "Ei", Vector3.new(7, 1.8, 5.2), bei(-2.4), farbe)
		-- Haube aus SmoothPlastic, nicht Glass: Glass würde den durchsichtigen Glibb darin verschlucken
		B:teil(g, "Haube", "Ei", Vector3.new(6, 4.6, 4.8), bei(-4.9), F.glas, M.SmoothPlastic).Transparency = 0.75
		B:teil(g, "Korb", "Ei", Vector3.new(6.4, 3.4, 5.2), bei(-7.2), farbe)
		B:teil(
			g,
			"Band",
			"Zylinder",
			Vector3.new(0.35, 5.4, 5.4),
			bei(-6.2) * CFrame.Angles(0, 0, math.pi / 2),
			F.weiss
		)
		for _, sx in { -1, 1 } do
			B:teil(
				g,
				"Stange",
				"Zylinder",
				Vector3.new(3.4, 0.28, 0.28),
				bei(-4.6) * CFrame.new(sx * 2.7, 0, 0) * CFrame.Angles(0, 0, math.pi / 2),
				F.weiss
			)
		end
		local birne = B:teil(g, "Birne", "Ball", Vector3.new(0.6, 0.6, 0.6), bei(-9.1), BIRNEN[k % #BIRNEN + 1])
		B:nachtlicht(birne)
		if k % 3 == 1 then
			-- ein Glibb fährt mit
			B:teil(g, "Fahrgast", "Ei", Vector3.new(2.6, 2.9, 2.3), bei(-5.8), F.glibb, M.Glass).Transparency = 0.15
			for _, sx in { -0.55, 0.55 } do
				B:teil(g, "Auge", "Ball", Vector3.new(0.65, 0.65, 0.65), bei(-5.2) * CFrame.new(sx, 0, -1), F.weiss)
			end
		else
			-- ein freier Platz: einsteigen, wenn die Gondel unten am Podest vorbeikommt
			local sitzLage = bei(-7)
			local unten = RAD_Y - RAD_R - 7 -- Höhe dieses Sitzes, wenn die Gondel ganz unten ist
			mitfahrSitz(
				g,
				CFrame.lookAt(sitzLage.Position, sitzLage.Position + Vector3.new(0, 0, -1)), -- Blick nach Norden
				Vector3.new(2.4, 0.5, 2.2),
				F.weiss,
				true,
				"Glibberrad",
				"Einsteigen",
				mitte,
				RAD_R + 16,
				9,
				unten + 2
			)
		end
		g.PrimaryPart = aufhaengung
		setzeSicher(g, "WorldPivot", CFrame.new(p))
		setzeDrehung(g, mitte, Vector3.new(0, 0, 1), RAD_GRAD, true)
	end
end

----------------------------------------------------------------------
-- Karussell
----------------------------------------------------------------------

local KARUSSELL_X, KARUSSELL_Z = -602, 357

local function baueKarussell(K)
	local B = K.B
	local ordner = Instance.new("Folder")
	ordner.Name = "Karussell"
	ordner.Parent = K.ordnerSteg or K.ordner
	local y = PROMENADE_Y
	local x, z = KARUSSELL_X, KARUSSELL_Z
	local boden0 = y + 1 -- Oberkante des festen Sockels

	-- Fester, begehbarer Sockel
	B.untergrund = y
	B:imBoden(B:saeule(ordner, "Sockel", Vector3.new(x, y - 0.1, z), 1.1, 21, F.lavendel, M.SmoothPlastic, true))
	B:imBoden(B:saeule(ordner, "Stufe", Vector3.new(x, y - 0.1, z), 0.55, 23, F.weiss, M.SmoothPlastic, true))
	B.untergrund = nil
	B:flaeche("Karussell", x, z, 11.5, 11.5)

	-- Drehender Teil (Tag Dreht, Achse senkrecht)
	local modell = Instance.new("Model")
	modell.Name = "Karussell"
	modell.Parent = ordner
	local mitte = Vector3.new(x, boden0, z)
	local teller = B:saeule(modell, "Teller", Vector3.new(x, boden0, z), 0.12, 19.6, F.rosaHell, M.WoodPlanks)
	B:saeule(modell, "Mittelsaeule", Vector3.new(x, boden0, z), 11, 2.8, F.rosa)
	for _, h in { 2.5, 5.5, 8.5 } do
		B:saeule(modell, "Ring", Vector3.new(x, boden0 + h, z), 0.5, 3.1, F.weiss)
	end
	local randY = boden0 + 10.5
	local spitze = B:kegel(modell, "Dach", Vector3.new(x, randY, z), 11, 3.6, 12, { F.rosa, F.weiss }, M.SmoothPlastic)
	B:saeule(modell, "Dachrand", Vector3.new(x, randY - 0.4, z), 0.45, 21.6, F.vanille)
	for k = 0, 11 do
		local w = (k + 0.5) / 12 * math.pi * 2
		local p = Vector3.new(x + math.cos(w) * 10.6, randY - 1, z + math.sin(w) * 10.6)
		local cf = CFrame.lookAt(p, Vector3.new(x, randY - 1, z))
		B:teil(modell, "Behang", "Block", Vector3.new(5.6, 1.2, 0.25), cf, if k % 2 == 0 then F.himmel else F.vanille)
		local birne = B:teil(
			modell,
			"Birne",
			"Ball",
			Vector3.new(0.7, 0.7, 0.7),
			cf * CFrame.new(0, -0.9, 0.3),
			BIRNEN[k % #BIRNEN + 1]
		)
		B:nachtlicht(birne)
	end
	local kugel = B:teil(modell, "Spitze", "Ball", Vector3.new(1.6, 1.6, 1.6), CFrame.new(spitze), F.vanille)
	B:nachtlicht(kugel)
	B:licht(kugel, rgb(255, 214, 236), 30, 1.3)
	B:saeule(modell, "Fahnenstange", spitze + Vector3.new(0, 0.6, 0), 2.4, 0.15, F.weiss)
	B:teil(modell, "Wimpel", "Keil", Vector3.new(0.05, 0.9, 1.6), CFrame.new(spitze + Vector3.new(0, 2.5, 0.8)), F.rosa)

	-- Sechs Glibb-Reittiere an goldenen Stangen, Blick in Drehrichtung
	local farben = { F.glibb, rgb(255, 150, 190), rgb(120, 220, 180) }
	for k = 0, 5 do
		local w = k / 6 * math.pi * 2
		local px, pz = x + math.cos(w) * 7, z + math.sin(w) * 7
		local hoehe = boden0 + 3.4 + (k % 2) * 0.8
		B:saeule(modell, "Stange", Vector3.new(px, boden0, pz), 10.5, 0.35, F.gold, M.Metal)
		-- Vorwärts = Bewegungsrichtung bei positivem Grad um +Y (Rechte-Hand-Regel: ein Punkt
		-- bei Winkel w wandert nach w - Drehwinkel, also in Richtung (sin w, 0, -cos w))
		local vor = Vector3.new(math.sin(w), 0, -math.cos(w))
		local p = Vector3.new(px, hoehe, pz)
		local cf = CFrame.lookAt(p, p + vor)
		local glibb = B:teil(modell, "Glibb", "Ei", Vector3.new(2.6, 2.4, 3.4), cf, farben[k % 3 + 1], M.Glass)
		glibb.Transparency = 0.2
		B:teil(modell, "Sattel", "Ei", Vector3.new(2, 0.6, 1.8), cf * CFrame.new(0, 1.05, 0.4), F.lachs, M.Fabric)
		-- Aufsteigen und mitfahren: unsichtbarer Sitz hinter der Stange (die hat man dann vor sich)
		mitfahrSitz(
			modell,
			cf * CFrame.new(0, 1.15, 1),
			Vector3.new(1.8, 0.4, 1.6),
			F.lachs,
			false,
			"Karussell",
			"Aufsteigen",
			mitte,
			18,
			10
		)
		for _, sx in { -0.6, 0.6 } do
			B:teil(modell, "Auge", "Ball", Vector3.new(0.8, 0.8, 0.8), cf * CFrame.new(sx, 0.5, -1.45), F.weiss)
			B:teil(modell, "Pupille", "Ball", Vector3.new(0.4, 0.4, 0.4), cf * CFrame.new(sx, 0.45, -1.8), F.dunkel)
		end
	end
	modell.PrimaryPart = teller
	setzeSicher(modell, "WorldPivot", CFrame.new(mitte))
	setzeDrehung(modell, mitte, Vector3.new(0, 1, 0), 24)
end

----------------------------------------------------------------------
-- Auf dem Wasser: Boote und Bojen
----------------------------------------------------------------------

local function baueWasser(K)
	local B = K.B
	local ordner = Instance.new("Folder")
	ordner.Name = "Boote"
	ordner.Parent = K.ordner
	local function tiefGenug(x, z, tiefe)
		return boden(x, z) < -tiefe
	end
	-- Ruderboote am Steg, Tretboote und ein Segelboot in der Bucht
	local boote = {
		{ STEG_X + 10, 318, 0.1, F.himmel, "Ruderboot" },
		{ STEG_X - 10, 322, -0.15, F.lachs, "Ruderboot" },
		{ -722, 346, 0.6, F.mint, "Tretboot" },
		{ -738, 334, -0.4, F.rosaHell, "Tretboot" },
		{ -562, 342, 2.2, F.vanille, "Tretboot" },
		{ -548, 392, 1.1, F.weiss, "Segelboot" },
	}
	for _, b in boote do
		if tiefGenug(b[1], b[2], 1.6) then
			Perlenbucht.boot(B, ordner, CFrame.new(b[1], 0, b[2]) * CFrame.Angles(0, b[3], 0), b[4], b[5])
		end
	end
	-- Bojenkette (rot/weiß) um den Badebereich (im Westen nur bis vor die Plattform)
	local nr = 0
	for x = -786, PLATT_X0 - 10, 14 do
		nr += 1
		if tiefGenug(x, 335, 1.2) then
			Perlenbucht.boje(B, ordner, x, 335, if nr % 2 == 0 then F.rot else F.weiss)
		end
	end
	for x = -572, -500, 14 do
		nr += 1
		if tiefGenug(x, 335, 1.2) then
			Perlenbucht.boje(B, ordner, x, 335, if nr % 2 == 0 then F.rot else F.weiss)
		end
	end
end

----------------------------------------------------------------------
-- Alles bauen
----------------------------------------------------------------------

-- Baut die ganze Perlenbucht in einen eigenen Ordner und liefert das ZonenErgebnis.
function Perlenbucht.bauen(ordner: Instance)
	local zone = Instance.new("Folder")
	zone.Name = "Perlenbucht"
	zone.Parent = ordner
	local B = Bauer.neu(6)
	Perlenbucht._pruef = B -- nur für den Selbsttest
	local K = {
		B = B,
		ordner = zone,
		zufall = Random.new(501),
		erg = { Briefkaesten = {}, Parkplaetze = {}, Wegpunkte = {}, Hindernisse = {} },
	}
	B.hindernisse = K.erg.Hindernisse -- Palmen tragen sich selbst ein
	-- Reihenfolge wichtig: Steg vor Riesenrad/Karussell, Bauten und Steg vor dem Strandleben
	local schritte = {
		{ "Parkplatz", baueParkplatz },
		{ "Promenade", bauePromenade },
		{ "Steg", baueSteg },
		{ "Bauten", baueBauten },
		{ "Riesenrad", baueRiesenrad },
		{ "Karussell", baueKarussell },
		{ "Strandleben", baueStrandleben },
		{ "Wasser", baueWasser },
	}
	for _, schritt in schritte do
		local ok, fehler = pcall(schritt[2], K)
		if not ok then
			B.untergrund = nil
			warn("[Perlenbucht] " .. schritt[1] .. " fehlgeschlagen: " .. tostring(fehler))
		end
	end
	print(string.format("[Perlenbucht] fertig: %d Teile, %d Lichter", B.teile, B.lichter))
	return K.erg
end

return Perlenbucht
