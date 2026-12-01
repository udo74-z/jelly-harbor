-- Bergwerk am Südfuß des Puddingvulkans (Zone "Bergwerk" in Weltkarte.luau).
--
-- Was hier entsteht:
--   * Hof (Plateau auf 12) mit Grubenhaus, Hackenbrett, Erzbunker, Zaun, Torbogen, Laterne und Bank
--   * Kiesweg von der Vulkanstraße bis zum Torbogen
--   * Mundloch-Vorbau aus Holz mit Satteldach und Schild "Bergwerk", dahinter der Hauptstollen
--   * Erzgang quer zum Hauptstollen und die Kristallhöhle am Westende
--   * Gleis mit Prellbock und die Lore (Modell, Tag "ErzLore"), daneben die Rutsche (Tag "ErzAnnahme")
--   * 9 Grubenlampen (immer an) und 19 unsichtbare Aderplätze (Tag "ErzAderplatz")
--   * Hackenbrett (Tag "ErzHackeStelle"): hier beginnt der Job (BergbauJob.luau)
--
-- Der Berg selbst ist Gelände: Gelaende.luau lässt die Kisten aus Weltkarte.Hohlraeume leer, und
-- diese Datei kleidet sie innen mit Teilen aus (Bohlen-Boden mit Oberkante 12,25, Wände, Decken).
-- Die Wände stehen 0,2 Studs vor der Stelle, bis zu der das Gelände in den Hohlraum hineinragt.
-- Alle Maße stammen aus dem Bauplan jobs3/bergbau/rev2/plan.py (spec-bergbau.md 3.3).
-- Koordinaten: x = Osten, z = Süden (-z = Norden = in den Berg), y = oben.
--
-- API: Bergwerk.bauen(ordner: Instance) -> ZonenErgebnis
--      Bergwerk.plan() -> Aderplätze und wichtige Punkte (reine Rechnung, für Bau und Tests)

local Bergwerk = {}

----------------------------------------------------------------------
-- Dienste und Maße
----------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")

local BODEN = 12.25 -- Oberkante der Bohlen im Berg
local HOF = 12 -- Plateau des Hofs (Weltkarte-Zone Bergwerk, hoehe 12)
local DECKE = 24 -- Unterkante der Decke in Vorbau, Stollen und Erzgang
local DECKE_HALLE = 29.8 -- Unterkante der Decke in der Kristallhöhle

local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- dreht die Zylinder-Achse (X) nach oben
local M = Enum.Material

-- Wandflächen des Erzgangs (Nord und Süd)
local NORDWAND = -757.8
local SUEDWAND = -746.2

-- Die 19 Aderplätze: Wandpunkt (x, z) und Normale (zeigt in den Gang). Gruppe "Gang" oder "Halle".
local ADERPLAETZE = {
	{ id = "E1", x = -38, z = NORDWAND, nx = 0, nz = 1 },
	{ id = "E2", x = -24, z = NORDWAND, nx = 0, nz = 1 },
	{ id = "E3", x = -12, z = NORDWAND, nx = 0, nz = 1 },
	{ id = "E4", x = 12, z = NORDWAND, nx = 0, nz = 1 },
	{ id = "E5", x = 24, z = NORDWAND, nx = 0, nz = 1 },
	{ id = "E6", x = 38, z = NORDWAND, nx = 0, nz = 1 },
	{ id = "E7", x = -32, z = SUEDWAND, nx = 0, nz = -1 },
	{ id = "E8", x = -18, z = SUEDWAND, nx = 0, nz = -1 },
	{ id = "E9", x = 18, z = SUEDWAND, nx = 0, nz = -1 },
	{ id = "E10", x = 32, z = SUEDWAND, nx = 0, nz = -1 },
	{ id = "E11", x = 41.8, z = -752, nx = -1, nz = 0 },
	{ id = "H1", x = -5.8, z = -735.5, nx = 1, nz = 0 },
	{ id = "H2", x = 5.8, z = -735.5, nx = -1, nz = 0 },
	{ id = "K1", x = -73.8, z = -752, nx = 1, nz = 0, halle = true },
	{ id = "K2", x = -73.8, z = -746, nx = 1, nz = 0, halle = true },
	{ id = "K3", x = -66, z = NORDWAND, nx = 0, nz = 1, halle = true },
	{ id = "K4", x = -56, z = NORDWAND, nx = 0, nz = 1, halle = true },
	{ id = "K5", x = -66, z = -742.2, nx = 0, nz = -1, halle = true },
	{ id = "K6", x = -56, z = -742.2, nx = 0, nz = -1, halle = true },
}
local ADER_MITTE_Y = 15 -- Mitte des Ader-Felsens
local ADER_VOR_WAND = 0.4 -- so weit steht die Felsmitte vor der Wand
local STAND_VOR_WAND = 3.4 -- hier steht der Spieler beim Hauen

-- Grubenlampen: (x, z, seite). Zahl = an einer Stollenwand (Arm nach +x/-x), "s"/"n" = an der Nord- bzw.
-- Südwand (Arm nach Süden/Norden), "...h" = in der Kristallhöhle (höher, größere Reichweite, Schatten)
local LAMPEN: { { any } } = {
	{ -9.4, -714.5, 1 },
	{ 5.4, -735.5, -1 },
	{ 0, -757.4, "s" },
	{ -18, -757.4, "s" },
	{ 18, -757.4, "s" },
	{ 36, -746.6, "n" },
	{ -36, -746.6, "n" },
	{ -64, -757.4, "sh" },
	{ -64, -742.6, "nh" },
}

local LORE = Vector3.new(0, 0, -714) -- Lore auf dem Gleis (x, z)
local HACKENBRETT = Vector3.new(-10.2, HOF + 2.9, -692)
local RUTSCHE = Vector3.new(3.3, BODEN + 4.9, -714) -- unteres Ende über dem Lore-Rand (16,45)

-- Flächen, unter denen das Gelände Weg-Boden statt Gras bekommt
local PFLASTER = {
	{ x0 = -20, z0 = -702, x1 = 20, z1 = -662 }, -- Hof
	{ x0 = -80, z0 = -672, x1 = -22, z1 = -668 }, -- Kiesweg
}

----------------------------------------------------------------------
-- Farben (pastellig wie der Pudding-Vulkan: Karamell, Schoko, Minze)
----------------------------------------------------------------------

local FARBE = {
	Bohle = Color3.fromRGB(196, 150, 104),
	Holz = Color3.fromRGB(214, 160, 108),
	HolzHell = Color3.fromRGB(240, 206, 160),
	Balken = Color3.fromRGB(150, 104, 70),
	Fels = Color3.fromRGB(170, 132, 112),
	FelsDunkel = Color3.fromRGB(120, 92, 82),
	Dach = Color3.fromRGB(122, 78, 62),
	Schiene = Color3.fromRGB(150, 158, 178),
	Schwelle = Color3.fromRGB(126, 90, 64),
	Lore = Color3.fromRGB(134, 204, 190),
	LoreRand = Color3.fromRGB(236, 186, 96),
	Rad = Color3.fromRGB(90, 92, 110),
	Lampe = Color3.fromRGB(255, 226, 160),
	Zaun = Color3.fromRGB(244, 228, 216),
	Kies = Color3.fromRGB(214, 196, 150),
	Kristall = Color3.fromRGB(255, 140, 214),
	Kristall2 = Color3.fromRGB(150, 230, 255),
	Schild = Color3.fromRGB(255, 240, 214),
	Huette = Color3.fromRGB(255, 214, 176),
	Fenster = Color3.fromRGB(255, 236, 170),
	Kupfer = Color3.fromRGB(255, 150, 90),
	Eisen = Color3.fromRGB(196, 208, 232),
	Gold = Color3.fromRGB(255, 214, 70),
	Erzfels = Color3.fromRGB(104, 80, 76),
	Helm = Color3.fromRGB(255, 206, 84),
	Licht = Color3.fromRGB(255, 214, 160),
	Schrift = Color3.fromRGB(92, 58, 34),
}

----------------------------------------------------------------------
-- Bau-Helfer (wie in Holzlager.luau, hier kopiert, damit die Dateien unabhängig bleiben)
----------------------------------------------------------------------

-- Zustand eines Bau-Durchgangs (wird in bauen() neu angelegt)
local bau = {
	teile = 0,
	lichter = 0,
	nachtlichter = 0,
	hindernisse = {} :: { { x: number, z: number, r: number } },
}

-- Führt eine Bau-Funktion aus. Ein Fehler wird gemeldet, der Rest wird trotzdem gebaut.
local function sicher(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[Bergwerk] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
	end
end

local function markiere(inst: Instance, tag: string)
	pcall(function()
		CollectionService:AddTag(inst, tag)
	end)
end

-- Grundteil: verankert, glatt. props: Eigenschaften (Shape zuerst gesetzt)
local function teil(props, parent: Instance, klasse: string?): BasePart
	local p = Instance.new(klasse or "Part") :: any
	p.Anchored = true
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props.Shape then
		p.Shape = props.Shape
	end
	for k, v in props do
		if k ~= "Shape" then
			p[k] = v
		end
	end
	-- sehr kleine Teile werfen keine Schatten (spart Leistung)
	local s = p.Size
	if s.X * s.Y * s.Z < 1.5 then
		p.CastShadow = false
	end
	p.Parent = parent
	bau.teile += 1
	return p
end

-- rein dekoratives Teil: keine Kollision, keine Abfragen, keine Berührung
local function deko(props, parent: Instance, klasse: string?): BasePart
	props.CanCollide = false
	props.CanQuery = false
	props.CanTouch = false
	return teil(props, parent, klasse)
end

-- Drehung in Grad, wie CFrame.Angles (erst um X, dann Y, dann Z im gedrehten Raum)
local function rot(gx: number, gy: number, gz: number): CFrame
	return CFrame.Angles(math.rad(gx), math.rad(gy), math.rad(gz))
end

-- Block von Ecke a bis Ecke b (achsparallel). props: Farbe, Material usw.
local function kiste(name: string, a: Vector3, b: Vector3, props, parent: Instance): BasePart
	props.Name = name
	props.Size = Vector3.new(math.abs(b.X - a.X), math.abs(b.Y - a.Y), math.abs(b.Z - a.Z))
	props.CFrame = CFrame.new((a + b) / 2)
	return teil(props, parent)
end

-- Farbe und Material als neue Eigenschafts-Tabelle (teil() trägt Name, Size usw. dort ein)
local function art(farbe: Color3, material: Enum.Material?)
	return { Color = farbe, Material = material or M.SmoothPlastic }
end

-- Weitere Angaben für stueck(): Drehung, Form, Klasse, Durchsicht, Schatten, Deko, Kugel-Mesh
type Extra = {
	r: CFrame?,
	form: Enum.PartType?,
	klasse: string?,
	durchsicht: number?,
	ohneSchatten: boolean?,
	deko: boolean?,
	kugel: boolean?, -- SpecialMesh Sphere (Ellipsoid in Teil-Größe, Scale 1)
}

-- Ein Teil wie im Bauplan: Name, Mitte, Größe, Farbe, Material und Extras
local function stueck(
	parent: Instance,
	name: string,
	pos: Vector3,
	groesse: Vector3,
	farbe: Color3,
	material: Enum.Material?,
	extra: Extra?
): BasePart
	local e: Extra = extra or {}
	local props: { [string]: any } = art(farbe, material)
	props.Name = name
	props.Size = groesse
	props.CFrame = if e.r then CFrame.new(pos) * e.r else CFrame.new(pos)
	if e.form then
		props.Shape = e.form
	end
	if e.durchsicht then
		props.Transparency = e.durchsicht
	end
	if e.ohneSchatten then
		props.CastShadow = false
	end
	local p = if e.deko then deko(props, parent, e.klasse) else teil(props, parent, e.klasse)
	if e.kugel then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end
	return p
end

local function ordner(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- Lampenkopf, der nachts leuchtet (Tag "Nachtlicht", die Atmosphäre schaltet das Licht ein)
local function nachtlicht(p: BasePart, reichweite: number?)
	markiere(p, "Nachtlicht")
	if reichweite and bau.nachtlichter < 3 then
		local licht = Instance.new("PointLight")
		licht.Range = math.min(reichweite, 40)
		licht.Brightness = 1.2
		licht.Color = Color3.fromRGB(255, 214, 150)
		licht.Shadows = false
		licht.Enabled = false -- tagsüber aus
		licht.Parent = p
		bau.lichter += 1
		bau.nachtlichter += 1
	end
end

-- Grubenlampe: immer an (kein Tag "Nachtlicht"), im Berg ist es auch mittags dunkel
local function grubenlicht(p: BasePart, reichweite: number, schatten: boolean)
	local licht = Instance.new("PointLight")
	licht.Range = reichweite
	licht.Brightness = 1.3
	licht.Color = FARBE.Licht
	licht.Shadows = schatten
	licht.Enabled = true
	licht.Parent = p
	bau.lichter += 1
end

local function fensterLicht(p: BasePart)
	p:SetAttribute("TagFarbe", p.Color)
	markiere(p, "Fensterlicht")
end

-- Schrift auf einer Seite eines Teils (Standard: Vorderseite = lokales -Z).
-- maxGroesse: höchstens so große Schrift (Pixel), damit Schilder nebeneinander gleich groß lesbar sind.
local function schrift(p: BasePart, text: string, seite: Enum.NormalId?, maxGroesse: number?)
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
	label.TextWrapped = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = FARBE.Schrift
	if maxGroesse then
		local grenze = Instance.new("UITextSizeConstraint")
		grenze.MaxTextSize = maxGroesse
		grenze.Parent = label
	end
	label.Parent = gui
	gui.Parent = p
	return gui
end

local function hindernis(x: number, z: number, r: number)
	table.insert(bau.hindernisse, { x = x, z = z, r = r })
end

----------------------------------------------------------------------
-- Plan: Aderplätze und wichtige Punkte (reine Rechnung, keine Instanzen)
----------------------------------------------------------------------

export type AderPlan = {
	nr: number,
	id: string,
	gruppe: string, -- "Gang" (Hauptstollen und Erzgang) oder "Halle" (Kristallhöhle)
	basis: Vector3, -- Mitte des Ader-Felsens (y 15)
	normale: Vector3, -- zeigt von der Wand in den Gang
	stand: Vector3, -- hier steht der Spieler beim Hauen (auf den Bohlen)
}

local planCache = nil

-- Liefert { adern = { AderPlan }, lore, rutsche, hackenbrett (Vector3), boden, hof }. Wird nur einmal gerechnet.
function Bergwerk.plan(): { [string]: any }
	if planCache then
		return planCache
	end
	local adern = {}
	for nr, a in ADERPLAETZE do
		local normale = Vector3.new(a.nx, 0, a.nz)
		local wand = Vector3.new(a.x, 0, a.z)
		local basis = wand + normale * ADER_VOR_WAND
		local stand = wand + normale * STAND_VOR_WAND
		table.insert(adern, {
			nr = nr,
			id = a.id,
			gruppe = if a.halle then "Halle" else "Gang",
			basis = Vector3.new(basis.X, ADER_MITTE_Y, basis.Z),
			normale = normale,
			stand = Vector3.new(stand.X, BODEN, stand.Z),
		})
	end
	planCache = {
		adern = adern,
		lore = Vector3.new(LORE.X, BODEN, LORE.Z),
		rutsche = RUTSCHE,
		hackenbrett = HACKENBRETT,
		boden = BODEN,
		hof = HOF,
	}
	return planCache
end

----------------------------------------------------------------------
-- Auskleidung der Hohlräume: Böden, Wände, Decken (alle mit Kollision)
----------------------------------------------------------------------

local function bauAuskleidung(parent: Instance)
	local f = ordner("Auskleidung", parent)
	local V = Vector3.new
	-- Böden (Bohlen, Oberkante 12,25)
	kiste("BodenVorbau", V(-9.8, BODEN - 0.5, -725.8), V(9.8, BODEN, -704), art(FARBE.Bohle, M.WoodPlanks), f)
	kiste("BodenStollen", V(-5.8, BODEN - 0.5, -746.2), V(5.8, BODEN, -725.8), art(FARBE.Bohle, M.WoodPlanks), f)
	kiste("BodenErzgang", V(-46.2, BODEN - 0.5, -757.8), V(41.8, BODEN, -746.2), art(FARBE.Bohle, M.WoodPlanks), f)
	kiste("BodenHalle", V(-73.8, BODEN - 0.5, -757.8), V(-46.2, BODEN, -742.2), art(FARBE.Bohle, M.WoodPlanks), f)
	-- Wände (1,2 dick): Vorbau aus Holz, Stirnwände (Stufe vom breiten Vorbau in den Hauptstollen), Fels dahinter
	kiste("WandVorbauWest", V(-11, BODEN, -725.8), V(-9.8, DECKE, -704), art(FARBE.Holz, M.WoodPlanks), f)
	kiste("WandVorbauOst", V(9.8, BODEN, -725.8), V(11, DECKE, -704), art(FARBE.Holz, M.WoodPlanks), f)
	kiste("WandStirnWest", V(-11, BODEN, -727), V(-5.8, DECKE, -725.8), art(FARBE.Holz, M.WoodPlanks), f)
	kiste("WandStirnOst", V(5.8, BODEN, -727), V(11, DECKE, -725.8), art(FARBE.Holz, M.WoodPlanks), f)
	kiste("WandStollenWest", V(-7, BODEN, -746.2), V(-5.8, DECKE, -727), art(FARBE.Fels, M.Slate), f)
	kiste("WandStollenOst", V(5.8, BODEN, -746.2), V(7, DECKE, -727), art(FARBE.Fels, M.Slate), f)
	kiste("WandNord", V(-46.2, BODEN, -759), V(43, DECKE, -757.8), art(FARBE.Fels, M.Slate), f)
	kiste("WandNordHalle", V(-75, BODEN, -759), V(-46.2, DECKE_HALLE, -757.8), art(FARBE.Fels, M.Slate), f)
	kiste("WandSuedWest", V(-46.2, BODEN, -746.2), V(-5.8, DECKE, -745), art(FARBE.Fels, M.Slate), f)
	kiste("WandSuedOst", V(5.8, BODEN, -746.2), V(43, DECKE, -745), art(FARBE.Fels, M.Slate), f)
	kiste("WandOstende", V(41.8, BODEN, -757.8), V(43, DECKE, -746.2), art(FARBE.Fels, M.Slate), f)
	kiste("WandHalleWest", V(-75, BODEN, -757.8), V(-73.8, DECKE_HALLE, -741), art(FARBE.Fels, M.Slate), f)
	kiste("WandHalleSued", V(-73.8, BODEN, -742.2), V(-45, DECKE_HALLE, -741), art(FARBE.Fels, M.Slate), f)
	kiste("WandHalleOst", V(-46.2, BODEN, -746.2), V(-45, DECKE_HALLE, -742.2), art(FARBE.Fels, M.Slate), f)
	kiste("SturzHalle", V(-46.2, DECKE, -757.8), V(-45, DECKE_HALLE, -746.2), art(FARBE.Fels, M.Slate), f)
	-- Decken
	kiste("DeckeVorbau", V(-11, DECKE, -725.8), V(11, DECKE + 0.6, -704), art(FARBE.Bohle, M.WoodPlanks), f)
	kiste("DeckeStollen", V(-7, DECKE, -746.2), V(7, DECKE + 0.6, -725.8), art(FARBE.Bohle, M.WoodPlanks), f)
	kiste("DeckeErzgang", V(-46.2, DECKE, -759), V(43, DECKE + 0.6, -745), art(FARBE.Bohle, M.WoodPlanks), f)
	kiste("DeckeHalle", V(-75, DECKE_HALLE, -759), V(-45, DECKE_HALLE + 0.6, -741), art(FARBE.FelsDunkel, M.Slate), f)
end

-- Holzrahmen (Türstock): zwei Pfosten an den Wänden, Kappe oben. laengsX = Gang verläuft in x (Erzgang)
local function tuerstock(
	parent: Instance,
	name: string,
	x: number,
	z: number,
	laengsX: boolean,
	breite: number?,
	staerke: number?
)
	local b = breite or 11.6
	local d = staerke or 0.9
	local h = DECKE - BODEN
	for _, s in { -1, 1 } do
		local pos = if laengsX
			then Vector3.new(x, BODEN + h / 2, z + s * (b / 2 - d / 2))
			else Vector3.new(x + s * (b / 2 - d / 2), BODEN + h / 2, z)
		stueck(parent, name .. "Pfosten", pos, Vector3.new(d, h, d), FARBE.Balken, M.Wood)
	end
	local kappe = if laengsX then Vector3.new(d, d, b) else Vector3.new(b, d, d)
	stueck(parent, name .. "Kappe", Vector3.new(x, DECKE - d / 2, z), kappe, FARBE.Balken, M.Wood)
end

----------------------------------------------------------------------
-- Mundloch-Vorbau: Rahmen, Türstöcke, Satteldach, Giebel, Schild "Bergwerk"
----------------------------------------------------------------------

local function bauVorbau(parent: Instance)
	local f = ordner("Vorbau", parent)
	-- Mundloch: dicker Rahmen am Hang, dann Türstöcke im Vorbau (breit) und im Hauptstollen (schmal)
	tuerstock(f, "Mundloch", 0, -704.6, false, 21.6, 1.3)
	for _, z in { -711, -718, -725 } do
		tuerstock(f, "Tuerstock", 0, z, false, 19.6)
	end
	for _, z in { -732, -739 } do
		tuerstock(f, "Tuerstock", 0, z, false)
	end
	-- Satteldach: zwei Platten, First entlang z (Traufe x ±11,8 auf 24,6, First 28,8), hinten bis an den Hang
	local neigung = math.deg(math.atan2(4.2, 11.8))
	for _, s in { -1, 1 } do
		stueck(
			f,
			"Dach",
			Vector3.new(s * 5.9, 27.0, -714.8),
			Vector3.new(13, 0.5, 23.6),
			FARBE.Dach,
			M.WoodPlanks,
			{ r = rot(0, 0, -s * neigung) }
		)
		-- Giebeldreieck über dem Mundloch: je Seite ein Keil, die hohe Seite (lokal +Z) zeigt zur Mitte
		stueck(
			f,
			"Giebel",
			Vector3.new(s * 5.5, 26.7, -704.3),
			Vector3.new(0.6, 4.2, 11),
			FARBE.Holz,
			M.WoodPlanks,
			{ r = rot(0, -s * 90, 0), klasse = "WedgePart" }
		)
	end
	local schild =
		stueck(f, "SchildMundloch", Vector3.new(0, 26.4, -703.4), Vector3.new(8, 2.2, 0.35), FARBE.Schild, M.Wood)
	schrift(schild, "Bergwerk", Enum.NormalId.Back)
	-- zwei gekreuzte Hacken neben dem Schild
	for _, s in { -1, 1 } do
		stueck(
			f,
			"SchildHackeStiel",
			Vector3.new(s * 5.6, 26.4, -703.3),
			Vector3.new(0.22, 2.4, 0.22),
			FARBE.Holz,
			M.Wood,
			{ r = rot(0, 0, s * 35), deko = true }
		)
		stueck(
			f,
			"SchildHackeKopf",
			Vector3.new(s * 5.6 - s * 0.6, 27.3, -703.3),
			Vector3.new(1.8, 0.35, 0.3),
			FARBE.Eisen,
			M.Metal,
			{ r = rot(0, 0, s * 35), deko = true }
		)
	end
end

----------------------------------------------------------------------
-- Erzgang (Türstöcke, Drehscheibe, Wegweiser) und Kristallhöhle (Stützen, Kristall-Büschel)
----------------------------------------------------------------------

local function bauErzgang(parent: Instance)
	local f = ordner("Erzgang", parent)
	for _, x in { -44.4, -28, 28 } do
		tuerstock(f, "Tuerstock", x, -752, true)
	end
	for _, x in { -6.6, 6.6 } do
		tuerstock(f, "TuerstockKreuz", x, -752, true)
	end
	-- Drehscheibe an der Kreuzung
	stueck(
		f,
		"Drehscheibe",
		Vector3.new(0, BODEN + 0.05, -752),
		Vector3.new(0.1, 6, 6),
		FARBE.Schiene,
		M.Metal,
		{ r = AUFRECHT, form = Enum.PartType.Cylinder }
	)
	-- Wegweiser an der Nordwand der Kreuzung (Schrift nach Süden): zwei Bretter übereinander, zwischen den
	-- Pfosten (x ±6,15) und unter der Lampe (y 21). Beide Schriften gleich groß (höchstens 30 Pixel).
	local w1 = stueck(f, "Wegweiser", Vector3.new(-1, 19.4, -757.6), Vector3.new(8, 1.2, 0.25), FARBE.Schild, M.Wood, {
		deko = true,
	})
	schrift(w1, "← Kristallhöhle", Enum.NormalId.Back, 30)
	local w2 = stueck(f, "Wegweiser", Vector3.new(1, 18, -757.6), Vector3.new(6, 1.2, 0.25), FARBE.Schild, M.Wood, {
		deko = true,
	})
	schrift(w2, "Erzgang →", Enum.NormalId.Back, 30)
end

-- Kristall-Büschel: (x, y, z, wo) mit wo 0 = Westwand, 1 = Decke, 2 = Nordwand, 3 = Südwand
local KRISTALLE = {
	{ -73.6, 22, -756, 0 },
	{ -73.6, 24, -745, 0 },
	{ -62, 29.6, -748, 1 },
	{ -50, 29.6, -754, 1 },
	{ -61, 26, -757.6, 2 },
	{ -48, 25, -742.4, 3 },
}

local function bauKristallhoehle(parent: Instance)
	local f = ordner("Kristallhoehle", parent)
	-- Stützen neben der Navi-Linie (z -750), zwischen den Adern K3/K4 bzw. K5/K6
	for _, z in { -755, -745 } do
		stueck(
			f,
			"Stuetze",
			Vector3.new(-61, (BODEN + DECKE_HALLE) / 2, z),
			Vector3.new(1.3, DECKE_HALLE - BODEN, 1.3),
			FARBE.Balken,
			M.Wood
		)
	end
	-- je drei leuchtende Keile, nur Deko (keine Adern)
	for i, b in KRISTALLE do
		local x, y, z, wo = b[1], b[2], b[3], b[4]
		for k = 0, 2 do
			local farbe = if (i - 1 + k) % 2 == 0 then FARBE.Kristall else FARBE.Kristall2
			local d = k - 1
			local r, pos
			if wo == 0 then
				r = rot(0, 90, 0) * rot(20 * d, 0, 0)
				pos = Vector3.new(x + 0.6, y + 0.7 * d, z + 1.0 * d)
			elseif wo == 1 then
				r = rot(180 + 15 * d, 0, 10 * d)
				pos = Vector3.new(x + 0.9 * d, y - 0.9, z)
			elseif wo == 2 then
				r = rot(0, 180, 0) * rot(15 * d, 0, 0)
				pos = Vector3.new(x + 1.0 * d, y, z + 0.6)
			else
				r = rot(15 * d, 0, 0)
				pos = Vector3.new(x + 1.0 * d, y, z - 0.6)
			end
			stueck(f, "Kristall", pos, Vector3.new(0.8, 2.2 - 0.4 * math.abs(d), 1), farbe, M.Neon, {
				r = r,
				klasse = "WedgePart",
				durchsicht = 0.15,
				deko = true,
			})
		end
	end
end

----------------------------------------------------------------------
-- Grubenlampen (immer an)
----------------------------------------------------------------------

local function bauLampen(parent: Instance)
	local f = ordner("Lampen", parent)
	for _, l in LAMPEN do
		local x, z, seite = l[1], l[2], l[3]
		local inHalle = type(seite) == "string" and string.sub(seite, -1) == "h"
		local y = if inHalle then 24 else 21.5
		local lampe: Vector3
		if type(seite) == "number" then
			-- an einer Stollenwand: Arm in den Gang (x)
			lampe = Vector3.new(x + seite * 1.1, y, z)
			stueck(
				f,
				"Arm",
				Vector3.new(x + seite * 0.5, y + 0.6, z),
				Vector3.new(1.2, 0.25, 0.25),
				FARBE.Balken,
				M.Wood,
				{
					deko = true,
				}
			)
		else
			-- an der Nord- ("s": Arm nach Süden) oder Südwand ("n": Arm nach Norden)
			local n = if string.sub(seite, 1, 1) == "s" then 1 else -1
			lampe = Vector3.new(x, y, z + n * 1.1)
			stueck(f, "Arm", Vector3.new(x, y + 0.6, z + n * 0.5), Vector3.new(0.25, 0.25, 1.2), FARBE.Balken, M.Wood, {
				deko = true,
			})
		end
		local kugel = stueck(f, "Lampe", lampe, Vector3.new(0.9, 0.9, 0.9), FARBE.Lampe, M.Neon, {
			form = Enum.PartType.Ball,
			ohneSchatten = true,
			deko = true,
		})
		stueck(f, "Lampenhut", lampe + Vector3.new(0, 0.5, 0), Vector3.new(0.25, 1, 1), FARBE.Rad, M.Metal, {
			r = AUFRECHT,
			form = Enum.PartType.Cylinder,
			deko = true,
		})
		-- Stollen und Erzgang: Reichweite 16 ohne Schatten; Halle: 20 mit Schatten (hohe Decke)
		grubenlicht(kugel, if inHalle then 20 else 16, inHalle)
	end
end

----------------------------------------------------------------------
-- Gleis: Hauptgleis von der Kreuzung bis zum Prellbock, Nebengleis im Erzgang
----------------------------------------------------------------------

local function bauSchienen(parent: Instance)
	local f = ordner("Schienen", parent)
	-- im Berg auf den Bohlen, im Hof auf dem Gelände
	for _, abschnitt in { { -750, -704, BODEN }, { -704, -687, HOF } } do
		local z0, z1, unten = abschnitt[1], abschnitt[2], abschnitt[3]
		for _, s in { -1, 1 } do
			stueck(
				f,
				"Schiene",
				Vector3.new(s * 1.5, unten + 0.375, (z0 + z1) / 2),
				Vector3.new(0.3, 0.35, z1 - z0),
				FARBE.Schiene,
				M.Metal
			)
		end
		local z = z1 - 1.75
		while z > z0 do
			stueck(f, "Schwelle", Vector3.new(0, unten + 0.1, z), Vector3.new(4.2, 0.2, 0.8), FARBE.Schwelle, M.Wood)
			z -= 3.5
		end
	end
	-- Nebengleis im Erzgang nach Osten
	for _, s in { -1, 1 } do
		stueck(
			f,
			"Schiene",
			Vector3.new(19, BODEN + 0.375, -752 + s * 1.5),
			Vector3.new(32, 0.35, 0.3),
			FARBE.Schiene,
			M.Metal
		)
	end
	for x = 4, 32, 4 do
		stueck(f, "Schwelle", Vector3.new(x, BODEN + 0.1, -752), Vector3.new(0.8, 0.2, 4.2), FARBE.Schwelle, M.Wood)
	end
	stueck(f, "Prellbock", Vector3.new(0, HOF + 0.8, -686.6), Vector3.new(4.4, 1.6, 0.8), FARBE.Balken, M.Wood)
	stueck(f, "PrellbockPolster", Vector3.new(0, HOF + 1.1, -687.1), Vector3.new(3, 0.7, 0.3), FARBE.LoreRand)
end

----------------------------------------------------------------------
-- Lore (Modell, Tag ErzLore): fährt nur beim Client zum Auskippen hinaus (Bergbau.luau)
----------------------------------------------------------------------

local function bauLore(parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = "Lore"
	-- Atomic: Der Client bewegt alle Teile zusammen; ohne Atomic könnten einzelne Teile fehlen
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local x, z = LORE.X, LORE.Z
	local unten = BODEN + 0.2 + 0.35 -- Schienen-Oberkante 12,8
	local radY = unten + 0.6
	local kastenU = radY + 0.2
	local lx, lz = 3.6, 5
	local boden =
		stueck(m, "LoreBoden", Vector3.new(x, kastenU + 0.2, z), Vector3.new(lx, 0.4, lz), FARBE.Lore, M.Metal)
	for _, s in { -1, 1 } do
		stueck(
			m,
			"LoreSeite",
			Vector3.new(x + s * (lx / 2 - 0.15), kastenU + 1.4, z),
			Vector3.new(0.3, 2.4, lz),
			FARBE.Lore,
			M.Metal
		)
		stueck(
			m,
			"LoreWand",
			Vector3.new(x, kastenU + 1.4, z + s * (lz / 2 - 0.15)),
			Vector3.new(lx, 2.4, 0.3),
			FARBE.Lore,
			M.Metal
		)
		stueck(
			m,
			"LoreRand",
			Vector3.new(x + s * (lx / 2 - 0.15), kastenU + 2.7, z),
			Vector3.new(0.45, 0.3, lz + 0.2),
			FARBE.LoreRand,
			M.Metal
		)
	end
	for _, a in { -1, 1 } do
		for _, b in { -1, 1 } do
			stueck(
				m,
				"Rad",
				Vector3.new(x + a * 1.5, radY, z + b * 1.5),
				Vector3.new(0.5, 1.2, 1.2),
				FARBE.Rad,
				M.Metal,
				{
					form = Enum.PartType.Cylinder,
				}
			)
		end
	end
	-- 12 unsichtbare Plätze für Erzbrocken (3 x 4), Attribut Platz; BergbauJob zeigt sie je nach Füllung
	local platz = 0
	for i = 0, 2 do
		for j = 0, 3 do
			platz += 1
			local p = stueck(
				m,
				"LoreErz" .. platz,
				Vector3.new(x + (i - 1) * 1.0, kastenU + 2.2, z + (j - 1.5) * 1.05),
				Vector3.new(0.9, 0.9, 0.9),
				FARBE.Kupfer,
				M.SmoothPlastic,
				{ form = Enum.PartType.Ball, durchsicht = 1, ohneSchatten = true, deko = true }
			)
			p:SetAttribute("Platz", platz)
		end
	end
	m.PrimaryPart = boden
	m.Parent = parent
	markiere(m, "ErzLore")
	return m
end

----------------------------------------------------------------------
-- Ladestelle östlich der Lore: Rutsche (Tag ErzAnnahme) und Schild an der Ostwand
----------------------------------------------------------------------

local function bauLadestelle(parent: Instance)
	local f = ordner("Ladestelle", parent)
	stueck(f, "RutschePfosten", Vector3.new(4.6, BODEN + 2.6, -714), Vector3.new(0.5, 5.2, 0.5), FARBE.Balken, M.Wood)
	local neigung = rot(0, 0, 25) -- zur Lore hin geneigt
	local rutsche = stueck(f, "Rutsche", RUTSCHE, Vector3.new(3, 0.25, 1.6), FARBE.Holz, M.WoodPlanks, { r = neigung })
	for _, s in { -1, 1 } do
		stueck(
			f,
			"RutscheBrett",
			Vector3.new(3.3, BODEN + 5.25, -714 + s * 0.75),
			Vector3.new(3, 0.6, 0.12),
			FARBE.Holz,
			M.Wood,
			{ r = neigung }
		)
	end
	local sch = stueck(f, "SchildLore", Vector3.new(9.65, 18, -714), Vector3.new(0.2, 1.1, 3), FARBE.Schild, M.Wood, {
		deko = true,
	})
	schrift(sch, "Erz hier rein!", Enum.NormalId.Left)
	-- Die freie Spur in den Berg liegt westlich der Lore (x -9,8 .. -1,9)
	markiere(rutsche, "ErzAnnahme")
end

----------------------------------------------------------------------
-- Grubenhaus, Hackenbrett (Tag ErzHackeStelle), Hof mit Erzbunker, Zaun, Torbogen, Laterne, Bank
----------------------------------------------------------------------

local function bauGrubenhaus(parent: Instance)
	local f = ordner("Grubenhaus", parent)
	local V = Vector3.new
	local x0, x1, z0, z1 = -21, -11, -701, -691
	local yb, yt = HOF + 0.4, HOF + 8.4
	kiste("Fussboden", V(x0, HOF, z0), V(x1, yb, z1), art(FARBE.Bohle, M.WoodPlanks), f)
	kiste("WandWest", V(x0, yb, z0), V(x0 + 0.6, yt, z1), art(FARBE.Huette, M.WoodPlanks), f)
	kiste("WandNord", V(x0, yb, z0), V(x1, yt, z0 + 0.6), art(FARBE.Huette, M.WoodPlanks), f)
	kiste("WandSued", V(x0, yb, z1 - 0.6), V(x1, yt, z1), art(FARBE.Huette, M.WoodPlanks), f)
	-- Ostwand mit Türöffnung (z -697,5 .. -694,5, Sturz ab 6,5 über dem Fußboden)
	kiste("WandOstNord", V(x1 - 0.6, yb, z0), V(x1, yt, -697.5), art(FARBE.Huette, M.WoodPlanks), f)
	kiste("WandOstSued", V(x1 - 0.6, yb, -694.5), V(x1, yt, z1), art(FARBE.Huette, M.WoodPlanks), f)
	kiste("Sturz", V(x1 - 0.6, yb + 6.5, -697.5), V(x1, yt, -694.5), art(FARBE.Huette, M.WoodPlanks), f)
	local neigung = math.deg(math.atan2(3.4, 5.6))
	for _, s in { -1, 1 } do
		stueck(f, "Dach", V(-16 + s * 2.9, yt + 1.75, -696), V(6.9, 0.5, 11.6), FARBE.Dach, M.WoodPlanks, {
			r = rot(0, 0, -s * neigung),
		})
		-- Giebel an beiden Enden (Nord- und Südwand), je Seite ein Keil mit der hohen Seite zur Mitte
		for _, gz in { z0 + 0.25, z1 - 0.25 } do
			stueck(f, "Giebel", V(-16 + s * 2.6, yt + 1.6, gz), V(0.5, 3.2, 5.2), FARBE.Huette, M.WoodPlanks, {
				r = rot(0, -90 * s, 0),
				klasse = "WedgePart",
			})
		end
	end
	local fenster = stueck(
		f,
		"Fenster",
		V(-16, HOF + 4.8, z1 + 0.05),
		V(2.6, 2, 0.2),
		FARBE.Fenster,
		M.Glass,
		{ durchsicht = 0.2, deko = true }
	)
	fensterLicht(fenster)
	local sch = stueck(f, "SchildHaus", V(x1 + 0.1, yb + 7.2, -696), V(0.25, 1, 4.4), FARBE.Schild, M.Wood)
	schrift(sch, "Grubenhaus", Enum.NormalId.Right)
end

-- Hackenbrett vor der Ostwand des Grubenhauses: Brett auf zwei Pfosten, Deko-Hacken und ein Deko-Helm
local function bauHackenbrett(parent: Instance): BasePart
	local f = ordner("Hackenbrett", parent)
	local V = Vector3.new
	for _, s in { -1, 1 } do
		stueck(f, "Pfosten", V(-10.2, HOF + 2.2, -692 + s * 2.1), V(0.4, 4.4, 0.4), FARBE.Balken, M.Wood)
	end
	local brett = stueck(f, "Hackenbrett", HACKENBRETT, V(0.3, 3, 4.6), FARBE.HolzHell, M.WoodPlanks)
	schrift(brett, "Spitzhacke + Helm", Enum.NormalId.Right)
	for i, z in { -693.4, -691.9 } do
		stueck(f, "DekoHackeStiel", V(-10, HOF + 2.6, z), V(0.18, 2.4, 0.18), FARBE.Holz, M.Wood, { deko = true })
		stueck(f, "DekoHackeKopf", V(-10, HOF + 3.8, z), V(0.22, 0.32, 1.8), FARBE.Eisen, M.Metal, {
			r = rot(if i == 2 then 12 else -12, 0, 0),
			deko = true,
		})
	end
	stueck(f, "DekoHelm", V(-9.8, HOF + 4.6, -690.6), V(1.3, 0.7, 1.3), FARBE.Helm, M.SmoothPlastic, {
		kugel = true,
		deko = true,
	})
	stueck(f, "DekoHelmLampe", V(-9.15, HOF + 4.65, -690.6), V(0.15, 0.32, 0.32), FARBE.Lampe, M.Neon, {
		form = Enum.PartType.Cylinder,
		deko = true,
	})
	markiere(brett, "ErzHackeStelle")
	return brett
end

-- bunte Brocken im Erzbunker: (dx, dz, Farbe)
local BUNKER_ERZ = {
	{ -2, -1, "Kupfer" },
	{ -0.6, 0.6, "Gold" },
	{ 1.2, -0.8, "Eisen" },
	{ 2.2, 0.8, "Kupfer" },
	{ 0.2, -1.6, "Eisen" },
	{ -1.6, 1.2, "Kristall" },
	{ 1.0, 1.4, "Kupfer" },
	{ -0.4, -0.2, "Gold" },
}

-- Gold und Kristall leuchten (Neon), Kupfer und Eisen nicht
local function erzMaterial(name: string): Enum.Material
	return if name == "Gold" or name == "Kristall" then M.Neon else M.SmoothPlastic
end

local function bauHof(parent: Instance)
	local f = ordner("Hof", parent)
	local V = Vector3.new
	-- Erzbunker hinter dem Prellbock (hier kippt die Lore aus)
	kiste("BunkerBoden", V(-4, HOF, -686), V(4, HOF + 0.4, -680), art(FARBE.Bohle, M.WoodPlanks), f)
	kiste("BunkerWandNord", V(-4, HOF + 0.4, -686), V(4, HOF + 2.6, -685.5), art(FARBE.Holz, M.WoodPlanks), f)
	kiste("BunkerWandSued", V(-4, HOF + 0.4, -680.5), V(4, HOF + 3.6, -680), art(FARBE.Holz, M.WoodPlanks), f)
	kiste("BunkerWandWest", V(-4, HOF + 0.4, -686), V(-3.5, HOF + 3.6, -680), art(FARBE.Holz, M.WoodPlanks), f)
	kiste("BunkerWandOst", V(3.5, HOF + 0.4, -686), V(4, HOF + 3.6, -680), art(FARBE.Holz, M.WoodPlanks), f)
	stueck(
		f,
		"Erzhaufen",
		V(0, HOF + 1.6, -683),
		V(6.6, 2.6, 4.6),
		FARBE.Erzfels,
		M.Slate,
		{ kugel = true, deko = true }
	)
	for i, b in BUNKER_ERZ do
		stueck(
			f,
			"BunkerErz",
			V(b[1], HOF + 2.6 + 0.2 * (((i - 1) % 3) - 1), -683 + b[2]),
			V(0.9, 0.9, 0.9),
			FARBE[b[3]],
			erzMaterial(b[3]),
			{ form = Enum.PartType.Ball, deko = true }
		)
	end
	-- Zaun am Süd- und Ostrand (dort fällt das Gelände ab)
	for x = -14, 22, 6 do
		stueck(f, "ZaunPfosten", V(x, HOF + 1, -660.6), V(0.4, 2, 0.4), FARBE.Zaun, M.Wood)
	end
	for z = -666, -700, -6 do
		stueck(f, "ZaunPfosten", V(21.4, HOF + 1, z), V(0.4, 2, 0.4), FARBE.Zaun, M.Wood)
	end
	for _, y in { HOF + 0.8, HOF + 1.6 } do
		stueck(f, "ZaunLatte", V(4, y, -660.6), V(36.4, 0.25, 0.2), FARBE.Zaun, M.Wood)
		stueck(f, "ZaunLatte", V(21.4, y, -680.3), V(0.2, 0.25, 39.4), FARBE.Zaun, M.Wood)
	end
	-- Torbogen über dem Kiesweg am Westrand des Hofs (Schild nach Westen, zum Kiesweg)
	for _, s in { -1, 1 } do
		stueck(f, "TorPfosten", V(-23, HOF + 4, -670 + s * 3.4), V(0.7, 8, 0.7), FARBE.Balken, M.Wood)
	end
	stueck(f, "TorBalken", V(-23, HOF + 8.2, -670), V(0.8, 0.8, 8.4), FARBE.Balken, M.Wood)
	local tor = stueck(f, "TorSchild", V(-23.45, HOF + 6.6, -670), V(0.25, 1.8, 6.4), FARBE.Schild, M.Wood)
	schrift(tor, "Bergwerk · Glück auf!", Enum.NormalId.Left)
	-- Laterne (Nachtlicht) und Bank
	stueck(f, "LaternePfahl", V(-8, HOF + 2.5, -676), V(0.4, 5, 0.4), FARBE.Balken, M.Wood)
	local lampe = stueck(f, "LaterneLampe", V(-8, HOF + 5.3, -676), V(0.8, 0.8, 0.8), FARBE.Lampe, M.Neon, {
		form = Enum.PartType.Ball,
	})
	nachtlicht(lampe, 16)
	stueck(f, "LaterneHut", V(-8, HOF + 5.8, -676), V(0.25, 1.1, 1.1), FARBE.Dach, M.Metal, {
		r = AUFRECHT,
		form = Enum.PartType.Cylinder,
	})
	for _, s in { -1, 1 } do
		stueck(f, "BankBein", V(10 + s * 1.6, HOF + 0.5, -696), V(0.4, 1, 1.4), FARBE.Balken, M.Wood)
	end
	stueck(f, "BankSitz", V(10, HOF + 1.1, -696), V(4.2, 0.3, 1.6), FARBE.Holz, M.WoodPlanks)
	-- kleiner Erzhaufen am Felsen (Deko)
	stueck(f, "Geroell", V(14, HOF + 0.8, -701), V(5, 2, 3.6), FARBE.Erzfels, M.Slate, { kugel = true, deko = true })
	for _, g in { { -1, "Kupfer" }, { 0.6, "Eisen" }, { 1.6, "Kupfer" } } do
		stueck(f, "GeroellErz", V(14 + g[1], HOF + 1.6, -700.4), V(0.8, 0.8, 0.8), FARBE[g[2]], M.SmoothPlastic, {
			form = Enum.PartType.Ball,
			deko = true,
		})
	end
end

-- Kiesweg: vier schräge Platten entlang z -670; die Oberkanten an den Knicken haben genau die Höhen der
-- Punkte des Navi-Wegs "Bergwerkweg" (Weltkarte.luau)
local KIES = { { -76, -62, 8.8, 9.5 }, { -62, -48, 9.5, 9.8 }, { -48, -34, 9.8, 10.2 }, { -34, -22, 10.2, HOF } }

local function bauKiesweg(parent: Instance)
	local f = ordner("Kiesweg", parent)
	for _, k in KIES do
		local x0, x1, y0, y1 = k[1], k[2], k[3], k[4]
		local laenge = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
		local w = math.deg(math.atan2(y1 - y0, x1 - x0))
		stueck(
			f,
			"Kies",
			Vector3.new((x0 + x1) / 2, (y0 + y1) / 2 - 0.05, -670),
			Vector3.new(laenge + 0.2, 0.3, 4),
			FARBE.Kies,
			M.Pebble,
			{ r = rot(0, 0, w) }
		)
	end
end

-- Unsichtbare Marker der 19 Aderplätze (Tag ErzAderplatz). Attribute: Nr, Id, Gruppe, Basis, Normale, Stand.
-- Die Adern selbst baut BergbauJob.luau.
local function bauAderplaetze(plan, parent: Instance)
	local f = ordner("Aderplaetze", parent)
	for _, a in plan.adern do
		local marker = stueck(f, "ErzAderplatz", a.basis, Vector3.new(1, 1, 1), FARBE.Erzfels, M.SmoothPlastic, {
			durchsicht = 1,
			ohneSchatten = true,
			deko = true,
		})
		marker:SetAttribute("Nr", a.nr)
		marker:SetAttribute("Id", a.id)
		marker:SetAttribute("Gruppe", a.gruppe)
		marker:SetAttribute("Basis", a.basis)
		marker:SetAttribute("Normale", a.normale)
		marker:SetAttribute("Stand", a.stand)
		markiere(marker, "ErzAderplatz")
	end
end

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------

function Bergwerk.bauen(zonenOrdner: Instance)
	bau = { teile = 0, lichter = 0, nachtlichter = 0, hindernisse = {} }
	local plan = Bergwerk.plan()

	-- Ein Modell mit Standard-Streaming (nicht Atomic: es ist groß und bewegt sich nicht; nur die Lore ist Atomic)
	local m = Instance.new("Model")
	m.Name = "Bergwerk"
	m.Parent = zonenOrdner
	sicher("Auskleidung", function()
		bauAuskleidung(m)
	end)
	sicher("Vorbau", function()
		bauVorbau(m)
	end)
	sicher("Erzgang", function()
		bauErzgang(m)
	end)
	sicher("Kristallhöhle", function()
		bauKristallhoehle(m)
	end)
	sicher("Lampen", function()
		bauLampen(m)
	end)
	sicher("Schienen", function()
		bauSchienen(m)
	end)
	sicher("Grubenhaus", function()
		bauGrubenhaus(m)
	end)
	sicher("Hof", function()
		bauHof(m)
	end)
	sicher("Kiesweg", function()
		bauKiesweg(m)
	end)
	-- Aderplätze, Lore, Rutsche und Hackenbrett zuletzt: Sobald ihre Tags erscheinen, legt BergbauJob.luau los
	sicher("Aderplätze", function()
		bauAderplaetze(plan, m)
	end)
	sicher("Lore", function()
		bauLore(m)
	end)
	sicher("Ladestelle", function()
		bauLadestelle(m)
	end)
	sicher("Hackenbrett", function()
		bauHackenbrett(m)
	end)
	-- Mündung des Kieswegs an der Vulkanstraße (außerhalb der Bauflächen) frei von Natur halten
	hindernis(-80, -670, 4)

	print(string.format("[Bergwerk] %d Teile, %d Lichter, %d Aderplätze", bau.teile, bau.lichter, #plan.adern))
	local pflaster = {}
	for _, p in PFLASTER do
		table.insert(pflaster, table.clone(p))
	end
	return {
		Briefkaesten = {},
		Parkplaetze = {},
		Wegpunkte = {}, -- keine Bewohner (im Berg stimmt Weltkarte.hoehe nicht)
		Hindernisse = bau.hindernisse,
		Pflaster = pflaster,
		Teile = bau.teile,
		Lichter = bau.lichter,
	}
end

return Bergwerk
