-- Baut die Hafeninsel von Jelly Harbor beim Serverstart aus Gelände und Grundformen.
-- Alles landet im Ordner Workspace.Welt. Eigene Bauten außerhalb dieses Ordners bleiben unberührt.
--
-- Koordinaten: Die Insel ist rund, Mitte bei (0, 0). Der Hafen liegt Richtung +Z.
-- Die Inseloberfläche ist auf Höhe BODEN, der Meeresspiegel auf Höhe 0.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local WorldBuilder = {}

local BODEN = 8
local RING_RADIUS = 150 -- Ringstraße
local STRASSEN_BREITE = 22
local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- Zylinder stehen sonst liegend

local HOLZ = Color3.fromRGB(160, 120, 80)
local HOLZ_DUNKEL = Color3.fromRGB(110, 85, 60)

WorldBuilder.BODEN = BODEN

----------------------------------------------------------------------
-- Hilfsfunktionen
----------------------------------------------------------------------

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

-- Stehender Zylinder, pos = Mittelpunkt
local function zylinder(pos: Vector3, hoehe: number, durchmesser: number, props, parent): Part
	props = props or {}
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(hoehe, durchmesser, durchmesser)
	props.CFrame = CFrame.new(pos) * AUFRECHT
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

-- Schild, das über einem Teil schwebt
local function schwebeSchild(adornee: BasePart, text: string, hoehe: number, maxDistanz: number?)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Schild"
	gui.Size = UDim2.fromOffset(220, 50)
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

-- Schrift auf der Vorderseite (-Z) eines Teils
local function frontSchrift(p: BasePart, text: string, farbe: Color3)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.3

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = farbe
	label.Parent = gui

	gui.Parent = p
end

local function laterne(pos: Vector3, parent)
	local m = modell("Laterne", parent)
	zylinder(pos + Vector3.new(0, 4.5, 0), 9, 0.6, { Color = Color3.fromRGB(60, 64, 80) }, m)
	local kopf = kugel(pos + Vector3.new(0, 9.5, 0), 1.8, {
		Color = Color3.fromRGB(255, 226, 150),
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, m)
	local licht = Instance.new("PointLight")
	licht.Range = 20
	licht.Brightness = 1.4
	licht.Color = Color3.fromRGB(255, 214, 150)
	licht.Shadows = false
	licht.Parent = kopf
end

----------------------------------------------------------------------
-- Gelände: Meer, Strand, Wiese
----------------------------------------------------------------------

local function baueGelaende()
	local terrain = Workspace.Terrain
	terrain:Clear()

	terrain.WaterColor = Color3.fromRGB(60, 170, 200)
	terrain.WaterTransparency = 0.6
	terrain.WaterWaveSize = 0.15
	terrain.WaterWaveSpeed = 8
	terrain.WaterReflectance = 0.6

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

----------------------------------------------------------------------
-- Straßen und Platz
----------------------------------------------------------------------

local function strasse(cf: CFrame, laenge: number, breite: number, parent)
	teil({
		Name = "Strasse",
		Size = Vector3.new(breite, 1, laenge),
		CFrame = cf,
		Color = Color3.fromRGB(96, 100, 114),
		Material = Enum.Material.Asphalt,
	}, parent)
end

local function baueStrassen(welt)
	local ordner = modell("Strassen", welt)
	local y = BODEN + 0.2

	-- Ringstraße aus vielen geraden Stücken
	local stuecke = 32
	local laenge = 2 * math.pi * RING_RADIUS / stuecke + 2
	for i = 0, stuecke - 1 do
		local winkel = (i + 0.5) / stuecke * math.pi * 2
		local pos = Vector3.new(math.cos(winkel) * RING_RADIUS, y, math.sin(winkel) * RING_RADIUS)
		local richtung = Vector3.new(-math.sin(winkel), 0, math.cos(winkel))
		strasse(CFrame.lookAt(pos, pos + richtung), laenge, STRASSEN_BREITE, ordner)

		-- Jede vierte Stelle eine Laterne außen am Straßenrand
		if i % 4 == 0 then
			local r = RING_RADIUS + STRASSEN_BREITE / 2 + 2
			laterne(Vector3.new(math.cos(winkel) * r, BODEN, math.sin(winkel) * r), ordner)
		end
	end

	-- Vier Straßen vom Platz zum Ring, die nach +Z läuft weiter bis zum Hafen
	strasse(CFrame.new(0, y, (30 + 245) / 2), 245 - 30, 18, ordner)
	strasse(CFrame.new(0, y, -90), 120, 18, ordner)
	strasse(CFrame.new(90, y, 0) * CFrame.Angles(0, math.rad(90), 0), 120, 18, ordner)
	strasse(CFrame.new(-90, y, 0) * CFrame.Angles(0, math.rad(90), 0), 120, 18, ordner)
end

local function bauePlatz(welt)
	local platz = modell("Marktplatz", welt)

	zylinder(Vector3.new(0, BODEN + 0.3, 0), 1, 66, {
		Name = "Pflaster",
		Color = Color3.fromRGB(226, 214, 196),
		Material = Enum.Material.Cobblestone,
	}, platz)

	-- Brunnen mit Glibb-Statue
	zylinder(Vector3.new(0, BODEN + 1.8, 0), 3, 18, { Color = Color3.fromRGB(200, 200, 210) }, platz)
	zylinder(Vector3.new(0, BODEN + 3.1, 0), 0.6, 16, {
		Color = Color3.fromRGB(90, 190, 255),
		Material = Enum.Material.Glass,
		Transparency = 0.4,
		CanCollide = false,
	}, platz)
	zylinder(Vector3.new(0, BODEN + 5.5, 0), 5, 2.4, { Color = Color3.fromRGB(200, 200, 210) }, platz)
	local statue = kugel(Vector3.new(0, BODEN + 10, 0), 6, {
		Name = "GlibbStatue",
		Color = Config.Farben.Glibb,
		Material = Enum.Material.Glass,
		Transparency = 0.25,
		Reflectance = 0.1,
	}, platz)
	kugel(statue.Position + Vector3.new(-0.9, 1, -2.6), 1.3, { Color = Config.Farben.Auge, CanCollide = false }, platz)
	kugel(statue.Position + Vector3.new(0.9, 1, -2.6), 1.3, { Color = Config.Farben.Auge, CanCollide = false }, platz)
	kugel(
		statue.Position + Vector3.new(-0.9, 1, -3.15),
		0.6,
		{ Color = Config.Farben.Pupille, CanCollide = false },
		platz
	)
	kugel(
		statue.Position + Vector3.new(0.9, 1, -3.15),
		0.6,
		{ Color = Config.Farben.Pupille, CanCollide = false },
		platz
	)

	-- Hier tauchen die Spieler auf
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = CFrame.new(0, BODEN + 0.4, 22)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = platz
end

----------------------------------------------------------------------
-- Häuser
----------------------------------------------------------------------

-- cf: Mitte der Grundfläche auf dem Boden, Vorderseite zeigt in -Z
local function baueHaus(cf: CFrame, nr: number, parent): Part
	local haus = modell("Haus" .. nr, parent)
	local farbe = Config.HausFarben[(nr - 1) % #Config.HausFarben + 1]
	local dachFarbe = Config.DachFarben[(nr - 1) % #Config.DachFarben + 1]
	local B, H, T = 20, 14, 18 -- Breite, Höhe, Tiefe

	-- Holzsockel (Stelzen-Look)
	teil({
		Name = "Sockel",
		Size = Vector3.new(B + 2, 2, T + 2),
		CFrame = cf * CFrame.new(0, 1, 0),
		Color = HOLZ,
		Material = Enum.Material.WoodPlanks,
	}, haus)
	for _, x in { -B / 2, B / 2 } do
		for _, z in { -T / 2, T / 2 } do
			zylinder((cf * CFrame.new(x, 0.5, z)).Position, 3, 1.4, { Color = HOLZ_DUNKEL }, haus)
		end
	end

	teil({ Name = "Wand", Size = Vector3.new(B, H, T), CFrame = cf * CFrame.new(0, 2 + H / 2, 0), Color = farbe }, haus)

	-- Satteldach: um 45 Grad gedrehter Block, die untere Hälfte steckt im Haus
	local d = 15.6
	teil({
		Name = "Dach",
		Size = Vector3.new(d, d, T + 2),
		CFrame = cf * CFrame.new(0, 2 + H, 0) * CFrame.Angles(0, 0, math.rad(45)),
		Color = dachFarbe,
	}, haus)
	teil(
		{
			Name = "Schornstein",
			Size = Vector3.new(2, 6, 2),
			CFrame = cf * CFrame.new(5, 2 + H + 7, 3),
			Color = HOLZ_DUNKEL,
		},
		haus
	)

	-- Tür, Fenster, Stufe
	teil({
		Name = "Tuer",
		Size = Vector3.new(5, 8, 0.6),
		CFrame = cf * CFrame.new(0, 6, -T / 2 - 0.2),
		Color = farbe:Lerp(Color3.new(0, 0, 0), 0.35),
	}, haus)
	for _, x in { -6.5, 6.5 } do
		teil({
			Name = "Fenster",
			Size = Vector3.new(4, 4, 0.4),
			CFrame = cf * CFrame.new(x, 10, -T / 2 - 0.1),
			Color = Color3.fromRGB(215, 238, 255),
		}, haus)
	end
	teil({
		Name = "Stufe",
		Size = Vector3.new(6, 1, 2),
		CFrame = cf * CFrame.new(0, 0.5, -T / 2 - 2),
		Color = HOLZ,
		Material = Enum.Material.WoodPlanks,
	}, haus)

	-- Briefkasten mit Hausnummer
	teil(
		{
			Name = "Pfosten",
			Size = Vector3.new(0.6, 3.5, 0.6),
			CFrame = cf * CFrame.new(7, 1.75, -T / 2 - 5),
			Color = HOLZ_DUNKEL,
		},
		haus
	)
	local kasten = teil({
		Name = "Briefkasten",
		Size = Vector3.new(2.2, 1.8, 2.8),
		CFrame = cf * CFrame.new(7, 4.4, -T / 2 - 5),
		Color = Color3.fromRGB(240, 96, 96),
	}, haus)
	kasten:SetAttribute("HausNr", nr)
	schwebeSchild(kasten, "Nr. " .. nr, 2.2, 70)

	return kasten
end

local function baueHaeuser(welt): { Part }
	local ordner = modell("Haeuser", welt)
	local briefkaesten = {}
	local nr = 0

	local function setze(winkelGrad: number, radius: number)
		nr += 1
		local w = math.rad(winkelGrad)
		local pos = Vector3.new(math.cos(w) * radius, BODEN, math.sin(w) * radius)
		local cf = CFrame.lookAt(pos, Vector3.new(0, BODEN, 0))
		table.insert(briefkaesten, baueHaus(cf, nr, ordner))
	end

	-- Außen am Ring (die Hafenseite um 90 Grad bleibt frei)
	for _, w in { 0, 30, 180, 210, 240, 270, 300, 330 } do
		setze(w, 190)
	end
	-- Innen zwischen den Straßen
	for _, w in { 45, 135, 315 } do
		setze(w, 105)
	end

	return briefkaesten
end

----------------------------------------------------------------------
-- Post (Startpunkt des Kurier-Jobs)
----------------------------------------------------------------------

local function bauePost(welt): Part
	local post = modell("Post", welt)
	local w = math.rad(225)
	local pos = Vector3.new(math.cos(w) * 85, BODEN, math.sin(w) * 85)
	local cf = CFrame.lookAt(pos, Vector3.new(0, BODEN, 0))
	local B, H, T = 30, 16, 22

	teil(
		{
			Name = "Wand",
			Size = Vector3.new(B, H, T),
			CFrame = cf * CFrame.new(0, H / 2, 0),
			Color = Color3.fromRGB(255, 205, 120),
		},
		post
	)
	teil(
		{
			Name = "Dach",
			Size = Vector3.new(B + 3, 1.5, T + 3),
			CFrame = cf * CFrame.new(0, H + 0.75, 0),
			Color = Color3.fromRGB(86, 120, 170),
		},
		post
	)
	teil(
		{
			Name = "Tor",
			Size = Vector3.new(8, 10, 0.6),
			CFrame = cf * CFrame.new(0, 5, -T / 2 - 0.2),
			Color = Color3.fromRGB(90, 70, 50),
		},
		post
	)

	local schild = teil({
		Name = "Schild",
		Size = Vector3.new(16, 4, 0.5),
		CFrame = cf * CFrame.new(0, H - 2.5, -T / 2 - 0.4),
		Color = Color3.fromRGB(86, 120, 170),
	}, post)
	frontSchrift(schild, "POST", Color3.fromRGB(255, 255, 255))

	-- Markise und Schalter vor dem Gebäude
	for i = 0, 5 do
		teil({
			Name = "Markise",
			Size = Vector3.new(2.5, 0.4, 6),
			CFrame = cf * CFrame.new(-6.25 + i * 2.5, 11, -T / 2 - 3) * CFrame.Angles(math.rad(-15), 0, 0),
			Color = (i % 2 == 0) and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(86, 120, 170),
			CanCollide = false,
		}, post)
	end

	local schalter = teil({
		Name = "Schalter",
		Size = Vector3.new(10, 4, 3),
		CFrame = cf * CFrame.new(0, 2, -T / 2 - 5),
		Color = HOLZ,
		Material = Enum.Material.WoodPlanks,
	}, post)
	-- Paketstapel als Deko
	for i = 0, 2 do
		teil({
			Name = "Paket",
			Size = Vector3.new(1.6, 1.2, 1.6),
			CFrame = cf * CFrame.new(-3 + i * 0.4, 4.6 + i * 1.2, -T / 2 - 5) * CFrame.Angles(0, i * 0.5, 0),
			Color = Config.Farben.Paket,
		}, post)
	end
	schwebeSchild(schalter, "Job: Bauch-Kurier", 6, 150)

	return schalter
end

----------------------------------------------------------------------
-- Fischmarkt (Job folgt später)
----------------------------------------------------------------------

local function baueFischmarkt(welt)
	local markt = modell("Fischmarkt", welt)
	local pos = Vector3.new(-86, BODEN, 186)
	local cf = CFrame.lookAt(pos, Vector3.new(0, BODEN, 0))

	for _, x in { -9, 9 } do
		for _, z in { -5, 5 } do
			zylinder((cf * CFrame.new(x, 5, z)).Position, 10, 0.8, { Color = HOLZ_DUNKEL }, markt)
		end
	end
	for i = 0, 6 do
		teil({
			Name = "Markise",
			Size = Vector3.new(3, 0.4, 13),
			CFrame = cf * CFrame.new(-9 + i * 3, 10.2, 0),
			Color = (i % 2 == 0) and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(70, 150, 220),
		}, markt)
	end
	local theke = teil({
		Name = "Theke",
		Size = Vector3.new(18, 3, 4),
		CFrame = cf * CFrame.new(0, 1.5, -4),
		Color = HOLZ,
		Material = Enum.Material.WoodPlanks,
	}, markt)
	-- Eis und Fische auf der Theke
	teil(
		{
			Name = "Eis",
			Size = Vector3.new(17, 0.4, 3.4),
			CFrame = cf * CFrame.new(0, 3.2, -4),
			Color = Color3.fromRGB(230, 245, 255),
			Material = Enum.Material.Ice,
		},
		markt
	)
	local fischFarben = { Color3.fromRGB(255, 150, 80), Color3.fromRGB(150, 200, 255), Color3.fromRGB(255, 210, 90) }
	for i = 0, 7 do
		local p = (cf * CFrame.new(-7 + i * 2, 3.9, -4)).Position
		teil(
			{
				Name = "Fisch",
				Size = Vector3.new(0.8, 0.8, 1.8),
				CFrame = CFrame.new(p) * cf.Rotation,
				Color = fischFarben[i % 3 + 1],
			},
			markt
		)
	end
	-- Kisten
	for i = 0, 3 do
		teil({
			Name = "Kiste",
			Size = Vector3.new(3, 3, 3),
			CFrame = cf
				* CFrame.new(-12 - (i % 2) * 3.2, 1.5 + math.floor(i / 2) * 3, 4)
				* CFrame.Angles(0, i * 0.2, 0),
			Color = HOLZ,
			Material = Enum.Material.WoodPlanks,
		}, markt)
	end
	schwebeSchild(theke, "Fischmarkt\n(Job bald verfügbar)", 9, 150)
end

----------------------------------------------------------------------
-- Leuchtturm
----------------------------------------------------------------------

local function baueLeuchtturm(welt): Part
	local turm = modell("Leuchtturm", welt)
	local basis = Vector3.new(119, BODEN, 206)

	zylinder(
		basis + Vector3.new(0, 1.5, 0),
		3,
		22,
		{ Color = Color3.fromRGB(150, 150, 160), Material = Enum.Material.Slate },
		turm
	)

	local segmente = 6
	local hoehe = 3
	for i = 0, segmente - 1 do
		local d = 16 - i * 0.8
		zylinder(basis + Vector3.new(0, hoehe + 5, 0), 10, d, {
			Name = "Turm",
			Color = (i % 2 == 0) and Color3.fromRGB(235, 80, 80) or Color3.fromRGB(250, 250, 250),
		}, turm)
		hoehe += 10
	end

	-- Fenster am Turm (für den späteren Putz-Job)
	for i = 1, 4 do
		local w = math.rad(i * 90 + 45)
		local y = 8 + i * 12
		local segment = math.floor((y - 3) / 10)
		local r = (16 - segment * 0.8) / 2 + 0.2 -- knapp vor der Turmwand
		local pos = basis + Vector3.new(math.cos(w) * r, y, math.sin(w) * r)
		local fenster = teil({
			Name = "Fenster",
			Size = Vector3.new(2.5, 3.5, 0.4),
			CFrame = CFrame.lookAt(pos, Vector3.new(basis.X, pos.Y, basis.Z)),
			Color = Color3.fromRGB(150, 190, 220),
		}, turm)
		fenster:SetAttribute("PutzFenster", true)
	end

	-- Galerie und Laternenhaus
	zylinder(basis + Vector3.new(0, hoehe + 0.5, 0), 1, 16, { Color = Color3.fromRGB(60, 64, 80) }, turm)
	zylinder(basis + Vector3.new(0, hoehe + 4.5, 0), 7, 9, {
		Color = Color3.fromRGB(200, 230, 255),
		Material = Enum.Material.Glass,
		Transparency = 0.5,
	}, turm)
	zylinder(basis + Vector3.new(0, hoehe + 8.5, 0), 1, 11, { Color = Color3.fromRGB(235, 80, 80) }, turm)
	kugel(basis + Vector3.new(0, hoehe + 10, 0), 5, { Color = Color3.fromRGB(235, 80, 80) }, turm)

	local feuer = teil({
		Name = "Leuchtfeuer",
		Size = Vector3.new(2.5, 2.5, 2.5),
		CFrame = CFrame.new(basis + Vector3.new(0, hoehe + 4.5, 0)),
		Color = Color3.fromRGB(255, 236, 160),
		Material = Enum.Material.Neon,
		CanCollide = false,
	}, turm)
	local punkt = Instance.new("PointLight")
	punkt.Range = 40
	punkt.Brightness = 2
	punkt.Color = Color3.fromRGB(255, 230, 170)
	punkt.Parent = feuer
	local strahl = Instance.new("SpotLight")
	strahl.Face = Enum.NormalId.Front
	strahl.Range = 60
	strahl.Angle = 30
	strahl.Brightness = 6
	strahl.Color = Color3.fromRGB(255, 240, 200)
	strahl.Parent = feuer

	return feuer
end

----------------------------------------------------------------------
-- Hafen: Steg, Boote, Kisten
----------------------------------------------------------------------

local function boot(pos: Vector3, drehung: number, farbe: Color3, parent)
	local m = modell("Boot", parent)
	local cf = CFrame.new(pos) * CFrame.Angles(0, drehung, 0)
	teil({ Name = "Rumpf", Size = Vector3.new(7, 2.5, 15), CFrame = cf, Color = farbe }, m)
	teil(
		{
			Name = "Deck",
			Size = Vector3.new(6, 0.4, 14),
			CFrame = cf * CFrame.new(0, 1.3, 0),
			Color = HOLZ,
			Material = Enum.Material.WoodPlanks,
		},
		m
	)
	teil(
		{
			Name = "Kabine",
			Size = Vector3.new(4.5, 3.5, 5),
			CFrame = cf * CFrame.new(0, 3.2, 2),
			Color = Color3.fromRGB(250, 250, 250),
		},
		m
	)
	zylinder((cf * CFrame.new(0, 7, -3)).Position, 10, 0.5, { Color = HOLZ_DUNKEL }, m)
end

local function baueHafen(welt)
	local hafen = modell("Hafen", welt)
	local deckY = BODEN - 0.5 -- Oberkante genau auf Bodenhöhe

	local function steg(mitte: Vector3, groesse: Vector3)
		teil({
			Name = "Steg",
			Size = groesse,
			CFrame = CFrame.new(mitte.X, deckY, mitte.Z),
			Color = HOLZ,
			Material = Enum.Material.WoodPlanks,
		}, hafen)
		-- Pfähle an den Längsseiten
		local laengsX = groesse.X > groesse.Z
		local laenge = laengsX and groesse.X or groesse.Z
		local breite = laengsX and groesse.Z or groesse.X
		local anzahl = math.floor(laenge / 14)
		for i = 0, anzahl do
			local entlang = -laenge / 2 + i * (laenge / math.max(anzahl, 1))
			for _, seite in { -breite / 2 + 0.6, breite / 2 - 0.6 } do
				local x = laengsX and entlang or seite
				local z = laengsX and seite or entlang
				zylinder(Vector3.new(mitte.X + x, -6, mitte.Z + z), 27, 1.4, { Color = HOLZ_DUNKEL }, hafen)
			end
		end
	end

	steg(Vector3.new(0, 0, 290), Vector3.new(16, 1, 110)) -- Hauptsteg
	steg(Vector3.new(0, 0, 300), Vector3.new(64, 1, 10)) -- Querstege
	steg(Vector3.new(0, 0, 338), Vector3.new(44, 1, 10))

	boot(Vector3.new(24, 1, 282), 0, Color3.fromRGB(70, 150, 220), hafen)
	boot(Vector3.new(-25, 1, 322), math.rad(10), Color3.fromRGB(235, 100, 90), hafen)
	boot(Vector3.new(30, 1, 325), math.rad(-8), Color3.fromRGB(250, 210, 90), hafen)

	for i = 0, 4 do
		teil({
			Name = "Kiste",
			Size = Vector3.new(3, 3, 3),
			CFrame = CFrame.new(-5.5 + (i % 2) * 3.2, BODEN + 1.5 + math.floor(i / 4) * 3, 255 + i * 3.5)
				* CFrame.Angles(0, i * 0.3, 0),
			Color = HOLZ,
			Material = Enum.Material.WoodPlanks,
		}, hafen)
	end

	for _, z in { 250, 280, 310, 340 } do
		laterne(Vector3.new(7.5, BODEN, z), hafen)
	end
	schwebeSchild(hafen:FindFirstChild("Steg") :: BasePart, "Hafen", 6, 200)
end

----------------------------------------------------------------------
-- Autohaus (Platzhalter) und Bäume
----------------------------------------------------------------------

local function baueAutohausSchild(welt)
	local m = modell("Autohaus", welt)
	local w = math.rad(150)
	local pos = Vector3.new(math.cos(w) * 192, BODEN, math.sin(w) * 192)
	local cf = CFrame.lookAt(pos, Vector3.new(0, BODEN, 0))
	teil(
		{
			Name = "Boden",
			Size = Vector3.new(30, 0.6, 22),
			CFrame = cf * CFrame.new(0, 0.3, 0),
			Color = Color3.fromRGB(220, 220, 228),
		},
		m
	)
	for _, x in { -10, 10 } do
		zylinder((cf * CFrame.new(x, 5, -9)).Position, 10, 0.8, { Color = Color3.fromRGB(60, 64, 80) }, m)
	end
	local schild = teil({
		Name = "Schild",
		Size = Vector3.new(22, 4, 0.5),
		CFrame = cf * CFrame.new(0, 11, -9),
		Color = Color3.fromRGB(70, 150, 220),
	}, m)
	frontSchrift(schild, "AUTOHAUS - bald", Color3.fromRGB(255, 255, 255))
end

local function baueBaeume(welt, hindernisse: { Vector3 })
	local ordner = modell("Baeume", welt)
	local rng = Random.new(7) -- fester Startwert: jeder Server hat die gleichen Bäume
	local gruen = {
		Color3.fromRGB(120, 200, 120),
		Color3.fromRGB(150, 215, 110),
		Color3.fromRGB(100, 180, 140),
	}

	local gesetzt = 0
	local versuche = 0
	while gesetzt < 45 and versuche < 600 do
		versuche += 1
		local winkel = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(42, 220)
		local x, z = math.cos(winkel) * r, math.sin(winkel) * r

		local frei = math.abs(r - RING_RADIUS) > 18 and math.abs(x) > 15 and math.abs(z) > 15
		if frei then
			for _, h in hindernisse do
				if (Vector3.new(x, 0, z) - Vector3.new(h.X, 0, h.Z)).Magnitude < 24 then
					frei = false
					break
				end
			end
		end

		if frei then
			gesetzt += 1
			local baum = modell("Baum", ordner)
			local hoehe = rng:NextNumber(7, 10)
			zylinder(Vector3.new(x, BODEN + hoehe / 2, z), hoehe, 1.8, { Color = HOLZ_DUNKEL }, baum)
			local d = rng:NextNumber(7, 10)
			local farbe = gruen[rng:NextInteger(1, #gruen)]
			kugel(Vector3.new(x, BODEN + hoehe + d * 0.3, z), d, { Color = farbe }, baum)
			kugel(Vector3.new(x + d * 0.3, BODEN + hoehe + d * 0.6, z - d * 0.2), d * 0.7, { Color = farbe }, baum)
		end
	end
end

----------------------------------------------------------------------
-- Licht und Tag-Nacht-Wechsel
----------------------------------------------------------------------

local function stelleLichtEin()
	Lighting.ClockTime = 13
	Lighting.Brightness = 2.5
	Lighting.GlobalShadows = true
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 160, 185)

	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if not atmo then
		atmo = Instance.new("Atmosphere")
		atmo.Parent = Lighting
	end
	atmo.Density = 0.25
	atmo.Haze = 1
	atmo.Color = Color3.fromRGB(199, 220, 255)
	atmo.Decay = Color3.fromRGB(120, 150, 200)
end

----------------------------------------------------------------------
-- Alles bauen
----------------------------------------------------------------------

export type Welt = {
	Ordner: Folder,
	Briefkaesten: { Part },
	Postschalter: Part,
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

	local welt = Instance.new("Folder")
	welt.Name = "Welt"
	welt.Parent = Workspace

	baueGelaende()
	baueStrassen(welt)
	bauePlatz(welt)
	local briefkaesten = baueHaeuser(welt)
	local schalter = bauePost(welt)
	baueFischmarkt(welt)
	local feuer = baueLeuchtturm(welt)
	baueHafen(welt)
	baueAutohausSchild(welt)

	local hindernisse = { schalter.Position, Vector3.new(-86, 0, 186), feuer.Position }
	for _, kasten in briefkaesten do
		table.insert(hindernisse, kasten.Position)
	end
	local w = math.rad(150)
	table.insert(hindernisse, Vector3.new(math.cos(w) * 192, 0, math.sin(w) * 192))
	baueBaeume(welt, hindernisse)

	stelleLichtEin()

	-- Leuchtfeuer dreht sich, die Uhrzeit läuft weiter
	local feuerBasis = feuer.CFrame
	local stundenProSekunde = 24 / Config.TagLaenge
	RunService.Heartbeat:Connect(function(dt)
		feuer.CFrame = feuerBasis * CFrame.Angles(0, os.clock() * 1.2, 0)
		Lighting.ClockTime = (Lighting.ClockTime + dt * stundenProSekunde) % 24
	end)

	return {
		Ordner = welt,
		Briefkaesten = briefkaesten,
		Postschalter = schalter,
	}
end

return WorldBuilder
