-- Fahrzeugmodelle: baut niedliche, rundliche Spielzeugautos im Pastell-Stil.
--
-- Das Modul ist ein reiner "Bauer": Es erzeugt nur Teile und gibt ein fertiges Model zurück.
-- Es funktioniert auf dem Server und auf dem Client (es wartet nie und ändert nichts Globales).
--
-- Benutzung:
--   local Fahrzeugmodelle = require(ReplicatedStorage.Shared.Fahrzeugmodelle)
--   local auto = Fahrzeugmodelle.bauen("Kleinwagen", nil, CFrame.new(10, 8, 20), workspace)
--
-- `cf` ist die Bodenmitte des Fahrzeugs (Unterkante der Räder) und seine Blickrichtung:
-- vorne ist -Z (wie bei jedem CFrame die LookVector-Richtung), rechts ist +X, oben +Y.
--
-- Aufbau jedes Fahrzeug-Models (schon vorbereitet, damit Autos später fahrbar werden können):
--   Fahrgestell        unsichtbarer Grundkörper = PrimaryPart, sitzt genau auf `cf`
--                      (deshalb gilt: model:PivotTo(cf) stellt das Auto wieder genau so hin)
--   Fahrgestell.Fahrersitz   Attachment an der Sitzposition des Fahrers
--   RadVL, RadVR, RadHL, RadHR   die vier Reifen (vorne/hinten, links/rechts) als eigene Teile
--   Karosserie         der Hauptteil, nur er hat CanCollide = true
-- Alle Teile sind verankert. Scheinwerfer (und Rücklichter) haben den Tag "Nachtlicht".

local CollectionService = game:GetService("CollectionService")

local Fahrzeugmodelle = {}

----------------------------------------------------------------------
-- Farben
----------------------------------------------------------------------

-- Lackfarben (kräftige Pastelltöne, damit die Autos vor Gras und Häusern gut zu sehen sind)
local LACK = {
	Erdbeere = Color3.fromRGB(255, 166, 182),
	Minze = Color3.fromRGB(146, 220, 198),
	Himmel = Color3.fromRGB(148, 198, 244),
	Vanille = Color3.fromRGB(255, 224, 138),
	Flieder = Color3.fromRGB(194, 174, 238),
	Pfirsich = Color3.fromRGB(255, 190, 150),
	Pistazie = Color3.fromRGB(184, 224, 148),
	Koralle = Color3.fromRGB(255, 150, 140),
}

-- Alle Lackfarben als Liste (Reihenfolge fest, damit Zufall mit Startwert reproduzierbar bleibt)
Fahrzeugmodelle.FARBEN = {
	LACK.Erdbeere,
	LACK.Minze,
	LACK.Himmel,
	LACK.Vanille,
	LACK.Flieder,
	LACK.Pfirsich,
	LACK.Pistazie,
	LACK.Koralle,
}

-- Bevorzugte Farben je Art (wenn keine Farbe übergeben wird)
local LIEBLINGSFARBEN: { [string]: { Color3 } } = {
	Bus = { LACK.Vanille, LACK.Himmel, LACK.Minze },
	Traktor = { LACK.Koralle, LACK.Minze, LACK.Pistazie, LACK.Erdbeere },
	Gabelstapler = { LACK.Vanille, LACK.Pfirsich },
	Eiswagen = { LACK.Erdbeere, LACK.Minze, LACK.Flieder },
}

-- Feste Farben für Einzelteile
local F = {
	Creme = Color3.fromRGB(255, 250, 240), -- Dach, Zierstreifen
	Reifen = Color3.fromRGB(56, 56, 68),
	Felge = Color3.fromRGB(246, 244, 236),
	Glas = Color3.fromRGB(172, 214, 240), -- leicht bläulich
	Chrom = Color3.fromRGB(226, 229, 236), -- Stoßstangen
	Dunkel = Color3.fromRGB(74, 76, 92), -- Kühlergrill, Fugen, Gummi
	Scheinwerfer = Color3.fromRGB(255, 250, 226),
	Ruecklicht = Color3.fromRGB(238, 86, 98),
	Blinklicht = Color3.fromRGB(255, 176, 84), -- Rundumleuchte (Traktor, Gabelstapler)
	Schild = Color3.fromRGB(252, 252, 255), -- Nummernschild
	SchildText = Color3.fromRGB(50, 56, 84),
	Holz = Color3.fromRGB(198, 148, 102),
	Metall = Color3.fromRGB(150, 154, 168),
}

-- Farbe dunkler (f < 1) oder heller machen (Mischung mit Weiß)
local function dunkler(c: Color3, f: number): Color3
	return Color3.new(c.R * f, c.G * f, c.B * f)
end

local function heller(c: Color3, t: number): Color3
	return Color3.new(c.R + (1 - c.R) * t, c.G + (1 - c.G) * t, c.B + (1 - c.B) * t)
end

----------------------------------------------------------------------
-- Maße und Arten
----------------------------------------------------------------------

Fahrzeugmodelle.ARTEN = {
	"Kleinwagen",
	"Kombi",
	"Pickup",
	"Lieferwagen",
	"Bus",
	"Traktor",
	"Gabelstapler",
	"Eiswagen",
}

-- Äußere Maße (Breite X, Höhe Y, Länge Z) in Studs, inklusive Spiegel, Räder und Aufbauten.
-- Gemeint ist ein Quader MITTIG um die Bodenmitte (cf): von -X/2 bis X/2, 0 bis Y, -Z/2 bis Z/2.
-- Er enthält das ganze Fahrzeug, auch wenn es nicht symmetrisch ist (Bus, Gabelstapler mit Gabel,
-- Eiswagen mit Markise). Nachgemessen mit dem Selbsttest (Hüllquader aller Teile, aufgerundet).
local GROESSEN: { [string]: Vector3 } = {
	Kleinwagen = Vector3.new(6, 6, 9.5),
	Kombi = Vector3.new(6.5, 6, 12),
	Pickup = Vector3.new(7, 6.5, 12.5),
	Lieferwagen = Vector3.new(7, 8, 13.5),
	Bus = Vector3.new(8.5, 9, 23),
	Traktor = Vector3.new(7, 7.5, 9.5),
	Gabelstapler = Vector3.new(4.5, 7, 11),
	Eiswagen = Vector3.new(8.5, 12.5, 13.5),
}

local NUMMERN_VORSILBEN = { "GLB", "WBL", "PUD", "HFN", "GEL" }

----------------------------------------------------------------------
-- Bau-Helfer (ein Teil, Ellipsoid, Rad, Schild-Text)
----------------------------------------------------------------------

-- Alles, was beim Bau eines Fahrzeugs gebraucht wird, steckt in dieser Tabelle.
-- Alle Positionen sind "lokal": relativ zur Bodenmitte des Fahrzeugs (vorne = -Z, rechts = +X).
type Bau = {
	model: Model,
	basis: CFrame, -- Bodenmitte und Blickrichtung (das übergebene cf)
	lack: Color3, -- Hauptfarbe
	nummer: string, -- Text auf dem Nummernschild
	teile: number, -- Zähler: so viele Teile wurden schon gebaut
	sitz: CFrame?, -- lokale Fahrersitz-Position (für das Attachment)
}

local V = Vector3.new

local function P(x: number, y: number, z: number): CFrame
	return CFrame.new(x, y, z)
end

local LAENGS = CFrame.Angles(0, math.rad(90), 0) -- dreht die Zylinder-Achse von X (quer) nach Z (längs)
local SENKRECHT = CFrame.Angles(0, 0, math.rad(90)) -- dreht die Zylinder-Achse von X nach Y (stehend)

-- Ein Teil bauen. form: "Block", "Kugel", "Zylinder" (Achse quer = X), "Ellipsoid" (Block mit
-- Kugel-Mesh, rund in alle Richtungen, beliebige Maße), "Keil" (WedgePart).
-- Standard: verankert, ohne Kollision, nicht anklickbar, glattes Plastik.
local function teil(
	bau: Bau,
	name: string,
	form: string,
	groesse: Vector3,
	lokal: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	transparenz: number?
): BasePart
	local p: BasePart
	if form == "Keil" then
		p = Instance.new("WedgePart")
	else
		local part = Instance.new("Part")
		if form == "Kugel" then
			part.Shape = Enum.PartType.Ball
		elseif form == "Zylinder" then
			part.Shape = Enum.PartType.Cylinder
		end
		p = part
	end
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = groesse
	p.CFrame = bau.basis * lokal
	p.Color = farbe
	p.Material = material or Enum.Material.SmoothPlastic
	if transparenz then
		p.Transparency = transparenz
	end
	if math.max(groesse.X, groesse.Y, groesse.Z) < 1 then
		p.CastShadow = false -- sehr kleine Teile werfen keinen Schatten (spart Leistung)
	end
	if form == "Ellipsoid" then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere -- füllt genau die Größe des Teils aus
		mesh.Parent = p
	end
	p.Parent = bau.model
	bau.teile += 1
	return p
end

-- Tag "Nachtlicht": die Atmosphäre lässt das Teil nachts leuchten (Neon)
local function nachtlicht(p: BasePart)
	pcall(function()
		CollectionService:AddTag(p, "Nachtlicht")
	end)
end

-- Ein Rad: schwarzer Reifen (eigenes Teil mit dem Namen RadVL/RadVR/RadHL/RadHR) und eine helle
-- Felge, die auf beiden Seiten ein Stückchen aus dem Reifen herausschaut.
local function rad(bau: Bau, name: string, x: number, z: number, r: number, breite: number, felge: Color3?): BasePart
	local reifen = teil(bau, name, "Zylinder", V(breite, 2 * r, 2 * r), P(x, r, z), F.Reifen)
	local d = 2 * r * 0.58
	teil(bau, "Felge" .. string.sub(name, 4), "Zylinder", V(breite + 0.1, d, d), P(x, r, z), felge or F.Felge)
	return reifen
end

-- Vier Räder. x = Abstand der Radmitte von der Fahrzeugmitte (seitlich).
local function raeder(
	bau: Bau,
	xVorn: number,
	xHinten: number,
	zVorn: number,
	zHinten: number,
	rVorn: number,
	rHinten: number,
	bVorn: number,
	bHinten: number,
	felge: Color3?
)
	rad(bau, "RadVL", -xVorn, zVorn, rVorn, bVorn, felge)
	rad(bau, "RadVR", xVorn, zVorn, rVorn, bVorn, felge)
	rad(bau, "RadHL", -xHinten, zHinten, rHinten, bHinten, felge)
	rad(bau, "RadHR", xHinten, zHinten, rHinten, bHinten, felge)
end

-- Eine Oberflächen-Beschriftung (SurfaceGui mit einem Text, der die ganze Fläche füllt)
local function aufschrift(p: BasePart, seite: Enum.NormalId, text: string, textFarbe: Color3, pixelProStud: number)
	pcall(function()
		local gui = Instance.new("SurfaceGui")
		gui.Name = "Aufschrift"
		gui.Face = seite
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = pixelProStud
		gui.LightInfluence = 1
		local label = Instance.new("TextLabel")
		label.Name = "Text"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.Text = text
		label.TextScaled = true
		label.Font = Enum.Font.GothamBold
		label.TextColor3 = textFarbe
		label.Parent = gui
		gui.Parent = p
	end)
end

-- Eine große Werbetafel auf einer Seitenfläche: abgerundetes Feld mit Titel und Untertitel.
-- Lage auf der Fläche in Anteilen (0..1): x, y = linke obere Ecke, b, h = Größe.
local function werbeTafel(
	p: BasePart,
	seite: Enum.NormalId,
	titel: string,
	unter: string,
	tafelFarbe: Color3,
	textFarbe: Color3,
	lage: { x: number, y: number, b: number, h: number }
)
	pcall(function()
		local gui = Instance.new("SurfaceGui")
		gui.Name = "Werbung" .. seite.Name
		gui.Face = seite
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 1
		local feld = Instance.new("Frame")
		feld.Name = "Tafel"
		feld.Position = UDim2.fromScale(lage.x, lage.y)
		feld.Size = UDim2.fromScale(lage.b, lage.h)
		feld.BackgroundColor3 = tafelFarbe
		feld.BorderSizePixel = 0
		local ecke = Instance.new("UICorner")
		ecke.CornerRadius = UDim.new(0.25, 0)
		ecke.Parent = feld
		local t1 = Instance.new("TextLabel")
		t1.Name = "Titel"
		t1.Position = UDim2.fromScale(0.06, 0.08)
		t1.Size = UDim2.fromScale(0.88, 0.56)
		t1.BackgroundTransparency = 1
		t1.Text = titel
		t1.TextScaled = true
		t1.Font = Enum.Font.FredokaOne
		t1.TextColor3 = textFarbe
		t1.Parent = feld
		local t2 = Instance.new("TextLabel")
		t2.Name = "Unter"
		t2.Position = UDim2.fromScale(0.1, 0.64)
		t2.Size = UDim2.fromScale(0.8, 0.28)
		t2.BackgroundTransparency = 1
		t2.Text = unter
		t2.TextScaled = true
		t2.Font = Enum.Font.GothamBold
		t2.TextColor3 = textFarbe
		t2.Parent = feld
		feld.Parent = gui
		gui.Parent = p
	end)
end

-- Streifen-Muster auf einer Seitenfläche (z. B. Markise): senkrechte Streifen im Wechsel
local function streifenMuster(p: BasePart, seite: Enum.NormalId, farbeA: Color3, farbeB: Color3, anzahl: number)
	pcall(function()
		local gui = Instance.new("SurfaceGui")
		gui.Name = "Streifen"
		gui.Face = seite
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 20
		gui.LightInfluence = 1
		for i = 0, anzahl - 1 do
			local s = Instance.new("Frame")
			s.Name = "Streifen" .. i
			s.Position = UDim2.fromScale(i / anzahl, 0)
			s.Size = UDim2.fromScale(1 / anzahl, 1)
			s.BorderSizePixel = 0
			s.BackgroundColor3 = if i % 2 == 0 then farbeA else farbeB
			s.Parent = gui
		end
		gui.Parent = p
	end)
end

----------------------------------------------------------------------
-- Gemeinsame Baugruppen (Wanne, Kabine, Lichter, Stoßstangen, Innenraum)
----------------------------------------------------------------------

-- Das Hauptteil bekommt als einziges eine Kollision (man kann gegen das Auto laufen)
local function alsKarosserie(p: BasePart)
	p.Name = "Karosserie"
	p.CanCollide = true
	p.CanQuery = true
	p.CanTouch = true
end

-- "Wanne": der untere Teil der Karosserie. Ein Block mit zwei liegenden Zylindern vorne und
-- hinten; von der Seite gesehen ist die Wanne vorne und hinten ganz rund (wie eine Kapsel).
-- b = Breite, h = Höhe (= Durchmesser der Rundungen), l = Gesamtlänge, yU = Unterkante.
local function wanne(bau: Bau, b: number, h: number, l: number, yU: number, farbe: Color3): BasePart
	local yM = yU + h / 2
	local kern = teil(bau, "Wanne", "Block", V(b, h, l - h), P(0, yM, 0), farbe)
	teil(bau, "Bug", "Zylinder", V(b, h, h), P(0, yM, -(l - h) / 2), farbe)
	teil(bau, "Heck", "Zylinder", V(b, h, h), P(0, yM, (l - h) / 2), farbe)
	return kern
end

-- Wie weit reicht die Kapsel-Wanne in der Höhe dy über ihrer Mitte nach vorne bzw. hinten?
-- (damit Lichter und Schilder genau auf der runden Fläche sitzen)
local function wannenEnde(l: number, h: number, dy: number): number
	local r = h / 2
	local q = r * r - dy * dy
	return (l - h) / 2 + math.sqrt(if q > 0 then q else 0)
end

-- Runde Kotflügel über einer Achse: ein flaches Ellipsoid, das links und rechts etwas über die
-- Wanne hinausragt und die Räder oben umschließt (typisch für Spielzeugautos).
local function kotfluegel(bau: Bau, b: number, y: number, z: number, r: number, farbe: Color3)
	teil(bau, "Kotfluegel", "Ellipsoid", V(b + 0.5, 1.2 * r, 2.7 * r), P(0, y, z), farbe)
end

-- Kabine: ein Glaskasten (die Fenster rundherum), vier Säulen an den Ecken, darauf ein Dach mit
-- Überstand und auf Wunsch eine runde Dachkuppel. Gibt die Oberkante des Dachs zurück.
type KabinenWerte = {
	b: number,
	h: number,
	l: number,
	z: number, -- Mitte der Kabine in Längsrichtung
	y: number, -- Unterkante
	dach: Color3,
	saeule: Color3,
	kuppel: Color3?, -- nil = flaches Dach
	nurVorne: boolean?, -- nur die vorderen Säulen (hinten schließt ein Kasten an)
}
local function kabine(bau: Bau, k: KabinenWerte): number
	teil(bau, "Scheiben", "Block", V(k.b, k.h, k.l), P(0, k.y + k.h / 2, k.z), F.Glas, Enum.Material.Glass, 0.35)
	local s = 0.36
	local x = k.b / 2 - s / 2 + 0.04 -- Säulen stehen 0,04 über das Glas hinaus (kein Flimmern)
	local zV = k.z - k.l / 2 + s / 2 - 0.04
	local zH = k.z + k.l / 2 - s / 2 + 0.04
	local ys = k.y + k.h / 2
	teil(bau, "Saeule", "Block", V(s, k.h, s), P(-x, ys, zV), k.saeule)
	teil(bau, "Saeule", "Block", V(s, k.h, s), P(x, ys, zV), k.saeule)
	if not k.nurVorne then
		teil(bau, "Saeule", "Block", V(s, k.h, s), P(-x, ys, zH), k.saeule)
		teil(bau, "Saeule", "Block", V(s, k.h, s), P(x, ys, zH), k.saeule)
	end
	local yDach = k.y + k.h
	teil(bau, "Dach", "Block", V(k.b + 0.3, 0.34, k.l + 0.3), P(0, yDach + 0.17, k.z), k.dach)
	local oben = yDach + 0.34
	if k.kuppel then
		-- nur die obere Hälfte des Ellipsoids schaut aus dem Dach heraus
		teil(bau, "Dachkuppel", "Ellipsoid", V(k.b + 0.1, 0.9, k.l + 0.1), P(0, oben, k.z), k.kuppel)
		oben += 0.45
	end
	return oben
end

-- Zwei runde Scheinwerfer vorne (Tag Nachtlicht). x = seitlicher Abstand, d = Durchmesser.
local function scheinwerfer(bau: Bau, x: number, y: number, z: number, d: number)
	for _, sx in { -x, x } do
		nachtlicht(teil(bau, "Scheinwerfer", "Kugel", V(d, d, d), P(sx, y, z), F.Scheinwerfer))
	end
end

-- Zwei rote Rücklichter hinten (runde "Knöpfe", auch Tag Nachtlicht: leuchten nachts rot)
local function ruecklichter(bau: Bau, x: number, y: number, z: number, d: number)
	for _, sx in { -x, x } do
		nachtlicht(teil(bau, "Ruecklicht", "Kugel", V(d, d, d), P(sx, y, z), F.Ruecklicht))
	end
end

-- Stoßstange: liegender, heller Zylinder quer zur Fahrtrichtung
local function stossstange(bau: Bau, breite: number, y: number, z: number)
	teil(bau, "Stossstange", "Zylinder", V(breite, 0.55, 0.55), P(0, y, z), F.Chrom)
end

-- Nummernschild mit Text (vorne: Seite Front = -Z, hinten: Seite Back = +Z)
local function nummernschild(bau: Bau, y: number, z: number, vorne: boolean)
	local p = teil(bau, "Nummernschild", "Block", V(1.5, 0.44, 0.1), P(0, y, z), F.Schild)
	aufschrift(p, if vorne then Enum.NormalId.Front else Enum.NormalId.Back, bau.nummer, F.SchildText, 64)
end

-- Zwei Außenspiegel (kleine Ellipsoide in Wagenfarbe)
local function spiegel(bau: Bau, x: number, y: number, z: number, farbe: Color3)
	for _, sx in { -x, x } do
		teil(bau, "Spiegel", "Ellipsoid", V(0.3, 0.46, 0.6), P(sx, y, z), farbe)
	end
end

-- Innenraum: Sitzbank und Lenkrad (durch die Scheiben zu sehen). Merkt sich die Fahrersitz-Lage.
-- xFahrer = Sitzmitte des Fahrers (links ist -X), ySitz = Sitzfläche, zSitz = Mitte der Sitzfläche.
local function innenraum(
	bau: Bau,
	breite: number,
	xFahrer: number,
	ySitz: number,
	zSitz: number,
	lenkradD: number,
	farbe: Color3
)
	-- Sitzbank mit Lehne in einem Teil: steht auf dem Wagenboden, hinten etwas höher
	local h = 1.25
	teil(bau, "Sitz", "Block", V(breite, h, 0.9), P(0, ySitz - 0.5 + h / 2, zSitz + 0.45), farbe, Enum.Material.Fabric)
	-- Lenkrad: Scheibe, leicht nach hinten oben geneigt
	local achse = V(0, 0.5, 0.866)
	local hoch = V(0, 0.866, -0.5)
	local mitte = V(xFahrer, ySitz + 0.75, zSitz - 1.15)
	teil(bau, "Lenkrad", "Zylinder", V(0.14, lenkradD, lenkradD), CFrame.fromMatrix(mitte, achse, hoch), F.Dunkel)
	bau.sitz = P(xFahrer, ySitz, zSitz)
end

-- Vorne und hinten an einer Kapsel-Wanne: Scheinwerfer ("Augen"), ovaler Kühlergrill ("Mund"),
-- Stoßstangen, beide Nummernschilder und die Rücklichter.
local function frontUndHeck(
	bau: Bau,
	b: number,
	l: number,
	h: number,
	yU: number,
	lichtX: number,
	lichtD: number,
	grillB: number,
	grillH: number,
	rueckX: number
)
	local yM = yU + h / 2
	scheinwerfer(bau, lichtX, yM + 0.25, -wannenEnde(l, h, 0.25) + lichtD * 0.25, lichtD)
	local zGrill = -wannenEnde(l, h, -0.4) + 0.12
	teil(bau, "Kuehlergrill", "Ellipsoid", V(grillB, grillH, 0.5), P(0, yM - 0.4, zGrill), F.Dunkel)
	local yS = yU + 0.3
	local zStoss = wannenEnde(l, h, yS - yM)
	stossstange(bau, b - 0.3, yS, -zStoss + 0.05)
	stossstange(bau, b - 0.3, yS, zStoss - 0.05)
	nummernschild(bau, yS, -zStoss - 0.25, true)
	ruecklichter(bau, rueckX, yM + 0.4, wannenEnde(l, h, 0.4) - 0.06, 0.62)
	nummernschild(bau, yM - 0.15, wannenEnde(l, h, -0.15) + 0.04, false)
end

----------------------------------------------------------------------
-- Die Arten: Kleinwagen, Kombi, Pickup
----------------------------------------------------------------------

-- Kleinwagen: kurzer, runder Knubbel mit Kuppeldach, cremefarbenem Dachrand und Zierstreifen
local function kleinwagen(bau: Bau)
	local lack = bau.lack
	local b, l, h, yU = 5.2, 9.0, 2.3, 0.95
	local yM, yO = yU + h / 2, yU + h
	local r, rb, zA = 1.25, 1.0, 2.85

	alsKarosserie(wanne(bau, b, h, l, yU, lack))
	local xRad = b / 2 - rb / 2 + 0.25 -- Räder stehen 0,25 seitlich heraus (Spielzeug-Look)
	raeder(bau, xRad, xRad, -zA, zA, r, r, rb, rb)
	kotfluegel(bau, b, 2 * r - 0.15, -zA, r, lack)
	kotfluegel(bau, b, 2 * r - 0.15, zA, r, lack)

	-- Zierstreifen, Türfuge und Türgriff: je ein Block etwas breiter als die Wanne,
	-- dadurch auf beiden Seiten sichtbar (spart Teile)
	teil(bau, "Zierstreifen", "Block", V(b + 0.06, 0.3, l - h - 0.4), P(0, yO - 0.3, 0), F.Creme)
	teil(bau, "Tuerfuge", "Block", V(b + 0.04, h * 0.6, 0.08), P(0, yM + 0.05, 0.95), dunkler(lack, 0.78))
	teil(bau, "Tuergriff", "Block", V(b + 0.1, 0.14, 0.5), P(0, yO - 0.65, 0.45), F.Chrom)

	-- runde Motorhaube (nur die obere Hälfte schaut heraus)
	teil(bau, "Motorhaube", "Ellipsoid", V(b - 0.9, 0.7, 2.6), P(0, yO, -2.95), lack)

	local kb, kl, kz = 4.5, 4.4, 0.35
	kabine(bau, { b = kb, h = 1.75, l = kl, z = kz, y = yO, dach = F.Creme, saeule = lack, kuppel = lack })
	spiegel(bau, kb / 2 + 0.17, yO + 0.35, kz - kl / 2 + 0.3, lack)
	innenraum(bau, 3.8, -1.0, yO + 0.45, 0.9, 0.95, dunkler(lack, 0.62))

	frontUndHeck(bau, b, l, h, yU, 1.55, 0.95, 1.7, 0.42, 1.75)
end

-- Kombi: länger, langes Glasdach bis ganz nach hinten, Holz-Seitenleiste und Dachreling
local function kombi(bau: Bau)
	local lack = bau.lack
	local b, l, h, yU = 5.6, 11.2, 2.3, 0.95
	local yO = yU + h
	local r, rb, zA = 1.3, 1.05, 3.55

	alsKarosserie(wanne(bau, b, h, l, yU, lack))
	local xRad = b / 2 - rb / 2 + 0.25
	raeder(bau, xRad, xRad, -zA, zA, r, r, rb, rb)
	kotfluegel(bau, b, 2 * r - 0.15, -zA, r, lack)
	kotfluegel(bau, b, 2 * r - 0.15, zA, r, lack)

	-- Holzleiste an beiden Seiten (klassischer "Woody"-Kombi)
	teil(
		bau,
		"Holzleiste",
		"Block",
		V(b + 0.06, 0.75, l - h - 0.8),
		P(0, yO - 0.5, 0.2),
		F.Holz,
		Enum.Material.WoodPlanks
	)
	teil(bau, "Motorhaube", "Ellipsoid", V(b - 0.9, 0.7, 2.8), P(0, yO, -3.9), lack)

	local kb, kh, kl, kz = 4.9, 1.85, 6.9, 0.85
	local oben = kabine(bau, { b = kb, h = kh, l = kl, z = kz, y = yO, dach = F.Creme, saeule = lack })
	-- Mittelsäulen zwischen vorderen und hinteren Türen
	local xs = kb / 2 - 0.18 + 0.04
	teil(bau, "Saeule", "Block", V(0.36, kh, 0.36), P(-xs, yO + kh / 2, 0.6), lack)
	teil(bau, "Saeule", "Block", V(0.36, kh, 0.36), P(xs, yO + kh / 2, 0.6), lack)
	-- Dachreling (zwei liegende Stangen)
	for _, sx in { -1, 1 } do
		teil(
			bau,
			"Dachreling",
			"Zylinder",
			V(kl - 0.9, 0.22, 0.22),
			P(sx * (kb / 2 - 0.35), oben + 0.1, kz) * LAENGS,
			F.Chrom
		)
	end
	spiegel(bau, kb / 2 + 0.17, yO + 0.35, kz - kl / 2 + 0.3, lack)
	innenraum(bau, 4.2, -1.1, yO + 0.45, -0.2, 0.95, dunkler(lack, 0.62))

	frontUndHeck(bau, b, l, h, yU, 1.7, 1.0, 2.0, 0.45, 1.9)
end

-- Pickup: höher, große Geländeräder, kurze Kabine, offene Ladefläche mit Holzkiste, Lichtleiste
local function pickup(bau: Bau)
	local lack = bau.lack
	local b, l, h, yU = 5.8, 12.0, 2.3, 1.35
	local yO = yU + h
	local r, rb, zV, zH = 1.55, 1.25, -3.75, 3.6

	alsKarosserie(wanne(bau, b, h, l, yU, lack))
	local xRad = b / 2 - rb / 2 + 0.3
	raeder(bau, xRad, xRad, zV, zH, r, r, rb, rb)
	-- Kotflügel etwas tiefer, damit sie nicht in die Ladefläche ragen
	kotfluegel(bau, b, 2 * r - 0.4, zV, r, lack)
	kotfluegel(bau, b, 2 * r - 0.4, zH, r, lack)
	teil(bau, "Zierstreifen", "Block", V(b + 0.06, 0.3, l - h - 0.4), P(0, yO - 0.35, 0), F.Creme)

	local kb, kl, kz = 5.1, 3.7, -1.0
	local oben = kabine(bau, { b = kb, h = 1.8, l = kl, z = kz, y = yO, dach = F.Creme, saeule = lack })
	local leiste =
		teil(bau, "Lichtleiste", "Block", V(3.0, 0.3, 0.45), P(0, oben + 0.15, kz - kl / 2 + 0.5), F.Scheinwerfer)
	nachtlicht(leiste)
	spiegel(bau, kb / 2 + 0.17, yO + 0.4, kz - kl / 2 + 0.3, lack)
	innenraum(bau, 4.3, -1.1, yO + 0.45, -1.15, 1.0, dunkler(lack, 0.62))

	-- Ladefläche: zwei Bordwände und eine Heckklappe, darin eine Holzkiste
	local zAnfang, zEnde = kz + kl / 2 + 0.05, (l - h) / 2
	local bordL = zEnde - zAnfang
	for _, sx in { -1, 1 } do
		teil(bau, "Bordwand", "Block", V(0.3, 1.0, bordL), P(sx * (b / 2 - 0.15), yO + 0.5, zAnfang + bordL / 2), lack)
	end
	teil(bau, "Heckklappe", "Block", V(b, 1.0, 0.3), P(0, yO + 0.5, zEnde + 0.15), dunkler(lack, 0.9))
	teil(
		bau,
		"Kiste",
		"Block",
		V(1.5, 1.3, 1.5),
		P(-0.9, yO + 0.65, zAnfang + 1.4) * CFrame.Angles(0, math.rad(12), 0),
		F.Holz,
		Enum.Material.WoodPlanks
	)

	frontUndHeck(bau, b, l, h, yU, 1.8, 1.05, 2.4, 0.6, 2.0)
end

----------------------------------------------------------------------
-- Die Arten: Lieferwagen und Eiswagen (Kastenwagen)
----------------------------------------------------------------------

-- Ein Kastenwagen: runde Wanne unten, kurze Glaskabine vorne, großer Laderaum-Kasten hinten.
-- eis = true: Eiswagen mit Verkaufsfenster, gestreifter Markise und Riesen-Eistüte auf dem Dach.
local function kastenwagen(bau: Bau, eis: boolean)
	local lack = bau.lack
	local b, l, h, yU = 6.2, 12.6, 2.2, 1.0
	local yO = yU + h
	local r, rb, zV, zH = 1.35, 1.1, -3.9, 4.0

	wanne(bau, b, h, l, yU, lack)
	local xRad = b / 2 - rb / 2 + 0.25
	raeder(bau, xRad, xRad, zV, zH, r, r, rb, rb)
	if not eis then
		kotfluegel(bau, b, 2 * r - 0.3, zV, r, lack)
		kotfluegel(bau, b, 2 * r - 0.3, zH, r, lack)
	end

	-- Fahrerkabine vorne (hinten schließt der Kasten an, deshalb nur vordere Säulen)
	local kb, kl, kz = 5.6, 2.9, -3.45
	kabine(bau, { b = kb, h = 2.3, l = kl, z = kz, y = yO, dach = F.Creme, saeule = lack, nurVorne = true })
	spiegel(bau, kb / 2 + 0.17, yO + 0.5, kz - kl / 2 + 0.3, lack)
	innenraum(bau, 4.8, -1.3, yO + 0.45, -3.0, 1.0, dunkler(lack, 0.62))

	-- Laderaum-Kasten = Karosserie (hat die Kollision)
	local kastenH, kastenL, kastenZ = 4.3, 7.3, 1.65
	local kastenFarbe = if eis then heller(lack, 0.6) else lack
	local kasten = teil(bau, "Laderaum", "Block", V(b, kastenH, kastenL), P(0, yO + kastenH / 2, kastenZ), kastenFarbe)
	alsKarosserie(kasten)
	local yDach = yO + kastenH
	teil(bau, "Dachwoelbung", "Ellipsoid", V(b - 0.1, 0.8, kastenL - 0.1), P(0, yDach, kastenZ), kastenFarbe)

	if not eis then
		-- Lieferwagen: Zierstreifen, Hecktür-Fuge mit Griff, Werbung auf beiden Seiten
		-- (Streifen vorne und hinten 0,03 länger als der Kasten, sonst flimmern die Stirnflächen)
		teil(bau, "Zierstreifen", "Block", V(b + 0.06, 0.45, kastenL + 0.06), P(0, yO + 0.5, kastenZ), F.Creme)
		local zHinten = kastenZ + kastenL / 2
		teil(
			bau,
			"Tuerfuge",
			"Block",
			V(0.08, kastenH - 0.5, 0.06),
			P(0, yO + kastenH / 2 + 0.1, zHinten + 0.03),
			dunkler(lack, 0.75)
		)
		teil(bau, "Tuergriff", "Block", V(0.9, 0.16, 0.12), P(0, yO + 2.0, zHinten + 0.06), F.Chrom)
		local lage = { x = 0.07, y = 0.2, b = 0.86, h = 0.52 }
		for _, seite in { Enum.NormalId.Left, Enum.NormalId.Right } do
			werbeTafel(kasten, seite, "Gelee-Express", "🍮 schnell & wackelig", F.Creme, dunkler(lack, 0.5), lage)
		end
	else
		-- Eiswagen: Verkaufsfenster mit Theke und Markise auf der rechten Seite (+X)
		local zFenster = 1.3
		local yFenster = yO + 2.2
		teil(
			bau,
			"Verkaufsfenster",
			"Block",
			V(0.1, 1.6, 3.2),
			P(b / 2 + 0.03, yFenster, zFenster),
			Color3.fromRGB(128, 98, 118)
		)
		teil(
			bau,
			"Theke",
			"Block",
			V(0.7, 0.18, 3.5),
			P(b / 2 + 0.3, yFenster - 0.85, zFenster),
			F.Creme,
			Enum.Material.WoodPlanks
		)
		-- Markise: schräg nach außen geklappt; Streifen auf Ober- und Unterseite
		local winkel = math.rad(55)
		local mLaenge = 1.3
		local scharnierY = yFenster + 1.05
		local mitte = P(b / 2 + math.sin(winkel) * mLaenge / 2, scharnierY - math.cos(winkel) * mLaenge / 2, zFenster)
		local markise =
			teil(bau, "Markise", "Block", V(0.12, mLaenge, 3.8), mitte * CFrame.Angles(0, 0, winkel), F.Creme)
		streifenMuster(markise, Enum.NormalId.Right, lack, F.Creme, 9)
		streifenMuster(markise, Enum.NormalId.Left, lack, F.Creme, 9)
		werbeTafel(kasten, Enum.NormalId.Left, "Glibber-Eis", "🍦 kalt & wackelig", F.Creme, dunkler(lack, 0.5), {
			x = 0.08,
			y = 0.16,
			b = 0.84,
			h = 0.56,
		})

		-- Riesen-Eistüte auf dem Dach: Waffel (zwei Zylinder), zwei Kugeln Eis und eine Kirsche
		local zEis = kastenZ - 0.4
		local y0 = yDach + 0.35
		local waffel = Color3.fromRGB(232, 184, 120)
		teil(bau, "Waffel", "Zylinder", V(0.9, 0.7, 0.7), P(0, y0 + 0.45, zEis) * SENKRECHT, waffel, Enum.Material.Sand)
		teil(bau, "Waffel", "Zylinder", V(0.85, 1.3, 1.3), P(0, y0 + 1.3, zEis) * SENKRECHT, waffel, Enum.Material.Sand)
		teil(bau, "Eiskugel", "Kugel", V(1.7, 1.7, 1.7), P(0, y0 + 2.35, zEis), Color3.fromRGB(255, 196, 214))
		teil(
			bau,
			"Eiskugel",
			"Kugel",
			V(1.35, 1.35, 1.35),
			P(0.1, y0 + 3.3, zEis + 0.05),
			Color3.fromRGB(186, 236, 206)
		)
		teil(bau, "Kirsche", "Kugel", V(0.5, 0.5, 0.5), P(0.12, y0 + 4.1, zEis + 0.05), Color3.fromRGB(230, 72, 92))
	end

	frontUndHeck(bau, b, l, h, yU, 1.95, 1.05, 2.4, 0.5, 2.2)
end

local function lieferwagen(bau: Bau)
	kastenwagen(bau, false)
end

local function eiswagen(bau: Bau)
	kastenwagen(bau, true)
end

----------------------------------------------------------------------
-- Die Arten: Bus
----------------------------------------------------------------------

-- Bus: langer Kasten mit runden Vorderecken, umlaufendem Fensterband, Zielanzeige "Hafenstadt",
-- Falttür rechts vorne und Sitzreihen, die man durch die Fenster sieht.
local function bus(bau: Bau)
	local lack = bau.lack
	local b, yU = 7.6, 1.3
	local yFenster, yDach, yOben = 4.7, 7.2, 7.7 -- Unterkante Fenster, Oberkante Fenster, Dach
	local zVorn, zHinten, rc = -10.0, 11.0, 1.0 -- rc = Radius der runden Vorderecken
	local hUnten = yFenster - yU

	-- Unterteil (Karosserie) und runde Vorderecken (stehende Zylinder bis zum Dach)
	local zKern = (zVorn + rc + zHinten) / 2
	local kern = teil(bau, "Unterteil", "Block", V(b, hUnten, zHinten - zVorn - rc), P(0, yU + hUnten / 2, zKern), lack)
	alsKarosserie(kern)
	teil(bau, "Front", "Block", V(b - 2 * rc, hUnten, rc), P(0, yU + hUnten / 2, zVorn + rc / 2), lack)
	-- 0,02 unter der Dach-Oberkante enden: sonst flimmert der Deckel mit Dach und Zielanzeige
	local hEcke = yOben - yU - 0.02
	for _, sx in { -1, 1 } do
		local ecke = P(sx * (b / 2 - rc), yU + hEcke / 2, zVorn + rc) * SENKRECHT
		teil(bau, "Ecke", "Zylinder", V(hEcke, 2 * rc, 2 * rc), ecke, lack)
	end

	-- Fensterband (Glaskasten) und Frontscheibe, darüber Dach, Zielanzeige und Dachwölbung
	local hF = yDach - yFenster
	local lF = zHinten - (zVorn + rc)
	local glas = Enum.Material.Glass
	teil(bau, "Fensterband", "Block", V(b, hF, lF), P(0, yFenster + hF / 2, zKern), F.Glas, glas, 0.35)
	teil(
		bau,
		"Frontscheibe",
		"Block",
		V(b - 2 * rc, hF, rc),
		P(0, yFenster + hF / 2, zVorn + rc / 2),
		F.Glas,
		glas,
		0.35
	)
	teil(bau, "Dach", "Block", V(b, yOben - yDach, lF), P(0, (yDach + yOben) / 2, zKern), F.Creme)
	local anzeige = teil(
		bau,
		"Zielanzeige",
		"Block",
		V(b - 2 * rc, yOben - yDach, rc),
		P(0, (yDach + yOben) / 2, zVorn + rc / 2),
		Color3.fromRGB(60, 62, 80)
	)
	aufschrift(anzeige, Enum.NormalId.Front, "Hafenstadt", Color3.fromRGB(255, 214, 120), 50)
	teil(bau, "Dachwoelbung", "Ellipsoid", V(b - 0.8, 0.8, lF - 1.2), P(0, yOben, zKern), F.Creme)

	-- Fenstersäulen (ein Block quer über die ganze Breite, sichtbar auf beiden Seiten)
	for _, z in { -3.6, 1.2, 6.0 } do
		teil(bau, "Saeule", "Block", V(b + 0.12, hF, 0.4), P(0, yFenster + hF / 2, z), lack)
	end
	-- Zierstreifen unter den Fenstern (hinten 0,04 länger als das Unterteil, damit die Heckfläche
	-- nicht mit dem Streifen flimmert)
	local lStreifen = zHinten - zVorn - rc + 0.04
	teil(bau, "Zierstreifen", "Block", V(b + 0.08, 0.5, lStreifen), P(0, yFenster - 0.45, zKern + 0.02), F.Creme)

	-- Falttür rechts vorne (Glas mit Mittelfuge)
	local zTuer = zVorn + rc + 0.95
	local hTuer = yDach - 0.2 - (yU + 0.2)
	teil(
		bau,
		"Tuer",
		"Block",
		V(0.08, hTuer, 1.6),
		P(b / 2 + 0.05, yU + 0.2 + hTuer / 2, zTuer),
		dunkler(F.Glas, 0.8),
		glas,
		0.2
	)
	teil(bau, "Tuerfuge", "Block", V(0.12, hTuer + 0.04, 0.1), P(b / 2 + 0.06, yU + 0.2 + hTuer / 2, zTuer), F.Dunkel)

	-- Räder (groß, stehen ein wenig seitlich heraus)
	local rb = 1.3
	local xRad = b / 2 - rb / 2 + 0.12
	raeder(bau, xRad, xRad, -5.6, 7.2, 1.6, 1.6, rb, rb)

	-- Gesicht vorne: Scheinwerfer, Grill, Stoßstange, Nummernschild; hinten Lichter und Schild
	scheinwerfer(bau, 2.0, 2.7, zVorn + 0.15, 1.0)
	teil(bau, "Kuehlergrill", "Ellipsoid", V(2.4, 0.55, 0.4), P(0, 2.2, zVorn), F.Dunkel)
	stossstange(bau, b - 0.8, 1.55, zVorn - 0.05)
	stossstange(bau, b - 0.2, 1.55, zHinten + 0.05)
	nummernschild(bau, 1.55, zVorn - 0.38, true)
	nummernschild(bau, 2.4, zHinten + 0.05, false)
	ruecklichter(bau, 3.1, 3.2, zHinten, 0.7)
	-- Außenspiegel an den Vorderecken
	for _, sx in { -1, 1 } do
		teil(bau, "Spiegel", "Ellipsoid", V(0.3, 0.8, 0.5), P(sx * (b / 2 + 0.15), 6.0, zVorn + rc), lack)
	end

	-- Innen: zwei lange Sitzreihen und das Lenkrad des Fahrers (links vorne)
	local sitzFarbe = dunkler(lack, 0.6)
	for _, sx in { -1, 1 } do
		teil(
			bau,
			"Sitzreihe",
			"Block",
			V(1.8, 0.9, 14.0),
			P(sx * 2.55, yFenster + 0.45, 2.6),
			sitzFarbe,
			Enum.Material.Fabric
		)
	end
	local achse = V(0, 0.5, 0.866)
	local hoch = V(0, 0.866, -0.5)
	teil(
		bau,
		"Lenkrad",
		"Zylinder",
		V(0.14, 1.1, 1.1),
		CFrame.fromMatrix(V(-2.4, yFenster + 0.6, -8.2), achse, hoch),
		F.Dunkel
	)
	bau.sitz = P(-2.4, yFenster + 0.1, -7.2)
end

----------------------------------------------------------------------
-- Die Arten: Traktor und Gabelstapler
----------------------------------------------------------------------

-- Traktor: riesige Hinterräder, kleine Vorderräder, runde Motorhaube mit Auspuff, Glaskabine
-- mit Kuppeldach und orangefarbener Rundumleuchte, Anhängerkupplung hinten.
local function traktor(bau: Bau)
	local lack = bau.lack
	local felge = Color3.fromRGB(255, 232, 160)
	local zHA, rH, bH = 2.2, 2.2, 1.5 -- Hinterachse
	local zVA, rV, bV = -3.1, 1.15, 0.85 -- Vorderachse
	raeder(bau, 1.75, 2.5, zVA, zHA, rV, rH, bV, bH, felge)

	-- Rumpf unter der Kabine (Karosserie). 3,6 breit: reicht bis an die Hinterräder (innen bei 1,75),
	-- sonst bliebe zwischen Rumpf und Hinterrädern ein Spalt und die Räder würden schweben.
	local rumpf = teil(bau, "Rumpf", "Block", V(3.6, 1.8, 4.4), P(0, 2.5, 1.5), lack)
	alsKarosserie(rumpf)

	-- Motorhaube: Block mit rundem Bug, oben eine flache Wölbung
	local hb, hh, yHaube = 2.5, 1.9, 2.45 -- Breite, Höhe, Mitte
	teil(bau, "Haube", "Block", V(hb, hh, 2.7), P(0, yHaube, -2.05), lack)
	teil(bau, "Bug", "Zylinder", V(hb, hh, hh), P(0, yHaube, -3.4), lack)
	teil(bau, "Motorhaube", "Ellipsoid", V(hb - 0.2, 0.6, 3.6), P(0, yHaube + hh / 2, -2.3), lack)
	local function bugZ(dy: number): number
		local r = hh / 2
		return -3.4 - math.sqrt(math.max(0, r * r - dy * dy))
	end
	teil(bau, "Kuehlergrill", "Ellipsoid", V(1.6, 1.0, 0.4), P(0, yHaube - 0.15, bugZ(-0.15) + 0.1), F.Dunkel)
	scheinwerfer(bau, 0.8, yHaube + 0.5, bugZ(0.5) + 0.16, 0.65)
	teil(bau, "Vorderachse", "Block", V(2.8, 0.6, 0.6), P(0, 1.2, zVA), F.Dunkel)
	teil(
		bau,
		"Auspuff",
		"Zylinder",
		V(2.0, 0.32, 0.32),
		P(0.75, yHaube + hh / 2 + 0.9, -1.5) * SENKRECHT,
		F.Metall,
		Enum.Material.Metal
	)

	-- Kotflügel über den Hinterrädern
	for _, sx in { -1, 1 } do
		teil(bau, "Kotfluegel", "Ellipsoid", V(1.7, 1.3, 4.8), P(sx * 2.5, 4.25, zHA), lack)
	end

	-- Kabine mit Sitz und Lenkrad, Rundumleuchte auf dem Dach
	local yK = 3.4
	local oben =
		kabine(bau, { b = 3.2, h = 2.8, l = 3.2, z = 2.0, y = yK, dach = F.Creme, saeule = lack, kuppel = lack })
	local leuchte = teil(bau, "Rundumleuchte", "Kugel", V(0.6, 0.6, 0.6), P(1.1, oben - 0.1, 0.9), F.Blinklicht)
	nachtlicht(leuchte)
	innenraum(bau, 1.3, 0, yK + 0.45, 2.3, 0.9, dunkler(lack, 0.62))
	spiegel(bau, 1.6 + 0.17, yK + 1.7, 0.7, lack)

	-- Hinten: Anhängerkupplung, Rücklichter, Nummernschild
	teil(bau, "Kupplung", "Block", V(0.8, 0.5, 0.9), P(0, 1.6, 3.95), F.Dunkel)
	ruecklichter(bau, 1.2, 3.0, 3.75, 0.45)
	nummernschild(bau, 2.25, 3.75, false)
end

-- Gabelstapler: kompakter Körper mit rundem Gegengewicht hinten, Schutzdach auf vier Stangen,
-- Hubmast vorne mit Gabel und einer Palette mit Kiste darauf.
local function gabelstapler(bau: Bau)
	local lack = bau.lack
	local grau = Color3.fromRGB(112, 116, 132)
	raeder(bau, 1.65, 1.6, -1.0, 2.0, 0.85, 0.7, 0.8, 0.7)

	-- Körper (Karosserie) und rundes Gegengewicht. Das Gegengewicht ist etwas breiter als der Körper
	-- und der Zierstreifen etwas länger, damit keine gleich liegenden Flächen flimmern.
	local koerper = teil(bau, "Koerper", "Block", V(3.2, 1.6, 4.0), P(0, 1.4, 0.4), lack)
	alsKarosserie(koerper)
	teil(bau, "Gegengewicht", "Zylinder", V(3.3, 2.4, 2.4), P(0, 1.6, 2.4), grau)
	teil(bau, "Zierstreifen", "Block", V(3.26, 0.3, 4.1), P(0, 1.9, 0.4), F.Creme)

	-- Sitz und Lenkrad; die Lenksäule trägt das Lenkrad (Mitte bei y = ySitz + 0,75, z = zSitz - 1,15)
	local ySitz, zSitz = 2.2 + 0.45, 0.9
	innenraum(bau, 1.6, 0, ySitz, zSitz, 0.85, dunkler(lack, 0.55))
	local hSaeule = ySitz + 0.75 - 2.2 -- von der Oberkante des Körpers bis zur Lenkradmitte
	teil(bau, "Lenksaeule", "Block", V(0.16, hSaeule, 0.16), P(0, 2.2 + hSaeule / 2, zSitz - 1.15), F.Dunkel)

	-- Schutzdach auf vier Stangen
	for _, z in { -1.3, 1.95 } do
		for _, sx in { -1, 1 } do
			teil(bau, "Stange", "Block", V(0.22, 3.9, 0.22), P(sx * 1.45, 4.15, z), F.Dunkel)
		end
	end
	teil(bau, "Schutzdach", "Block", V(3.3, 0.22, 3.7), P(0, 6.2, 0.33), lack)
	local leuchte = teil(bau, "Rundumleuchte", "Kugel", V(0.55, 0.55, 0.55), P(0, 6.58, 1.4), F.Blinklicht)
	nachtlicht(leuchte)
	scheinwerfer(bau, 1.45, 4.8, -1.5, 0.5)

	-- Hubmast mit Querstrebe, Gabelträger und zwei Gabelzinken. Alles hängt zusammen: der Mast
	-- steckt vorne im Körper (Vorderkante z = -1,6), der Gabelträger liegt am Mast an und reicht
	-- unten bis zu den Zinken, die Zinken stecken hinten im Gabelträger.
	local zMast = -1.7
	for _, sx in { -1, 1 } do
		teil(bau, "Mast", "Block", V(0.32, 5.8, 0.32), P(sx * 0.85, 3.3, zMast), F.Dunkel)
	end
	teil(bau, "Querstrebe", "Block", V(2.0, 0.3, 0.3), P(0, 6.05, zMast), F.Dunkel)
	local zTraeger = zMast - 0.27 -- Rückseite 0,04 im Mast
	-- Unterkante 0,14: knapp über der Unterseite der Zinken (0,12), damit die Flächen nicht flimmern
	teil(bau, "Gabeltraeger", "Block", V(2.4, 1.56, 0.3), P(0, 0.92, zTraeger), dunkler(lack, 0.8))
	local zSpitze = -5.3 -- vorderes Ende der Zinken
	for _, sx in { -1, 1 } do
		local lZinke = zTraeger - zSpitze
		teil(bau, "Gabel", "Block", V(0.3, 0.16, lZinke), P(sx * 0.7, 0.2, zSpitze + lZinke / 2), F.Dunkel)
	end
	-- Palette mit Kiste (liegt auf der Gabel)
	teil(bau, "Palette", "Block", V(2.4, 0.3, 2.4), P(0, 0.43, -3.9), F.Holz, Enum.Material.WoodPlanks)
	teil(bau, "Kiste", "Block", V(1.8, 1.4, 1.8), P(0, 1.28, -3.9), Color3.fromRGB(236, 204, 168))

	-- Hinten: Rücklichter und Nummernschild am Gegengewicht
	ruecklichter(bau, 1.1, 2.2, 3.4, 0.45)
	nummernschild(bau, 1.6, 3.64, false)
end

----------------------------------------------------------------------
-- Öffentliche Funktionen
----------------------------------------------------------------------

-- Zufall für Farben und Nummernschilder (jeder Aufruf von bauen() zieht neue Werte)
local zufall = Random.new()

local BAUER: { [string]: (Bau) -> () } = {
	Kleinwagen = kleinwagen,
	Kombi = kombi,
	Pickup = pickup,
	Lieferwagen = lieferwagen,
	Bus = bus,
	Traktor = traktor,
	Gabelstapler = gabelstapler,
	Eiswagen = eiswagen,
}

-- Äußere Maße einer Art (Breite X, Höhe Y, Länge Z). Unbekannte Art: Maße des Kleinwagens.
function Fahrzeugmodelle.groesse(art: string): Vector3
	return GROESSEN[art] or GROESSEN.Kleinwagen
end

local function zufallsFarbe(art: string): Color3
	local liste = LIEBLINGSFARBEN[art] or Fahrzeugmodelle.FARBEN
	return liste[zufall:NextInteger(1, #liste)]
end

local function zufallsNummer(): string
	local vorsilbe = NUMMERN_VORSILBEN[zufall:NextInteger(1, #NUMMERN_VORSILBEN)]
	return vorsilbe .. " " .. tostring(zufall:NextInteger(100, 999))
end

-- Baut ein Fahrzeug und gibt das fertige Model zurück.
--   art    eine der Fahrzeugmodelle.ARTEN (unbekannt: "Kleinwagen")
--   farbe  Lackfarbe; nil = zufällige Pastellfarbe
--   cf     Bodenmitte (Unterkante der Räder) und Blickrichtung (vorne = -Z)
--   parent wohin das Model kommt (nil = noch nirgends, der Aufrufer setzt Parent selbst)
function Fahrzeugmodelle.bauen(art: string, farbe: Color3?, cf: CFrame, parent: Instance?): Model
	if type(art) ~= "string" or BAUER[art] == nil then
		warn("[Fahrzeugmodelle] Unbekannte Art " .. tostring(art) .. ", baue Kleinwagen")
		art = "Kleinwagen"
	end
	local lack: Color3 = if typeof(farbe) == "Color3" then farbe :: Color3 else zufallsFarbe(art)
	local basis: CFrame = cf
	if typeof(cf) ~= "CFrame" then
		warn("[Fahrzeugmodelle] cf fehlt oder ist kein CFrame, baue bei (0, 0, 0)")
		basis = CFrame.new()
	end

	local model = Instance.new("Model")
	model.Name = art

	-- Unsichtbarer Grundkörper genau auf der Bodenmitte (PrimaryPart, Drehpunkt des Models)
	local g = Fahrzeugmodelle.groesse(art)
	local fahrgestell = Instance.new("Part")
	fahrgestell.Name = "Fahrgestell"
	fahrgestell.Anchored = true
	fahrgestell.CanCollide = false
	fahrgestell.CanTouch = false
	fahrgestell.CanQuery = false
	fahrgestell.CastShadow = false
	fahrgestell.Transparency = 1
	fahrgestell.Size = V(g.X * 0.6, 0.4, g.Z * 0.6)
	fahrgestell.CFrame = basis
	fahrgestell.Parent = model
	model.PrimaryPart = fahrgestell

	local bau: Bau = {
		model = model,
		basis = basis,
		lack = lack,
		nummer = zufallsNummer(),
		teile = 1,
		sitz = nil,
	}
	-- Die Einzelteile in pcall: ein Fehler in einem Detail darf das Spiel nicht anhalten
	local ok, fehler = pcall(BAUER[art], bau)
	if not ok then
		warn("[Fahrzeugmodelle] Fehler beim Bau von " .. art .. ": " .. tostring(fehler))
	end

	-- Sitzposition für später (fahrbare Autos): Attachment im Fahrgestell
	local sitz = Instance.new("Attachment")
	sitz.Name = "Fahrersitz"
	sitz.CFrame = bau.sitz or P(0, 3, 0)
	sitz.Parent = fahrgestell

	model:SetAttribute("Fahrzeugart", art)
	model:SetAttribute("Farbe", lack)
	model:SetAttribute("Teile", bau.teile)
	pcall(function()
		-- ganzes Auto wird beim Streaming auf einmal geladen (keine halben Autos)
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
	pcall(function()
		CollectionService:AddTag(model, "Fahrzeug")
	end)

	if parent then
		model.Parent = parent
	end
	return model
end

return Fahrzeugmodelle
