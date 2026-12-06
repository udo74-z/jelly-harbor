-- LobbyBau: baut den "Wackelkai", den kleinen Fähranleger, an dem alle Spieler zuerst landen.
--
-- Was hier entsteht (alles im Ordner Workspace.Lobby, weit südlich der Welt um LobbyBau.MITTE):
--   * Meer (Terrain), eine kleine Sandinsel mit Palmen, Blumen und einem runden Vorplatz mit dem Spawn
--   * ein großer Bogen "JELLY HARBOR" / "Wackelkai" und eine Tafel "So geht's"
--   * ein breiter Holzkai mit Laternen, Pollern, Kisten, Fässern, Wimpelketten und einem Fährhaus mit Uhr
--   * je Fähre ein Liegeplatz mit Seitensteg, Gangway und Anzeigetafel, dazu die Fähre selbst
--   * am Strand ein Eiswagen, eine Strandwache, Liegestühle, Seesterne, Muscheln und Uferfelsen
--   * in der Ferne ein kleiner Leuchtturm, Bojen, Ruder- und Segelboote und flache Insel-Silhouetten
--
-- Außerdem baut LobbyBau.rueckfahrt den kleinen Anleger "Fähre zum Wackelkai" im Hafen der Stadt.
--
-- Wer macht was: Lobby.luau (Server) zählt, wer an Bord ist, und schickt die Fähren los,
-- LobbyUi.luau (Client) zeigt die Anzeigen und lässt die Fähren hinausfahren. Dieses Modul baut nur.
--
-- Koordinaten: "lokal" heißt hier immer relativ zu MITTE (x nach Osten, z nach Süden, y = Höhe über dem
-- Meer). Das Meer liegt auf y = 0, der Kai und die Decks haben ihre Oberkante auf KAI_OBEN.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local LobbyBau = {}

LobbyBau.MITTE = Vector3.new(0, 0, 4200)

export type Faehre = {
	Nummer: number,
	Name: string,
	Farbe: Color3,
	Boot: Model,
	Deck: CFrame,
	DeckGroesse: Vector3,
	Steg: CFrame,
	Schild: TextLabel,
}

export type LobbyErgebnis = {
	Ordner: Folder,
	Mitte: Vector3,
	Spawn: CFrame,
	SpawnRadius: number,
	Faehren: { Faehre },
	Wegpunkte: { Vector3 },
	SpawnLocation: SpawnLocation?,
}

----------------------------------------------------------------------
-- Maße (lokal, relativ zu MITTE)
----------------------------------------------------------------------

local MITTE = LobbyBau.MITTE
local KAI_OBEN = 5 -- Oberkante von Vorplatz, Kai, Seitenstegen und Fähren-Decks
local SAND_OBEN = 4 -- Oberkante der Sandinsel
local MEERESGRUND = -24

local PLATZ_MITTE = Vector3.new(0, 0, -16) -- runder Vorplatz mit dem Spawn
local PLATZ_RADIUS = 19
local SPAWN_RADIUS = 10

local WEG_HALB = 7 -- halbe Breite des Weges vom Vorplatz zum Kai
local BOGEN_Z = 12 -- hier steht der Bogen "JELLY HARBOR"
local KAI_Z0, KAI_Z1 = 22, 36 -- Kai von Nord nach Süd
local FINGER_Z1 = 64 -- Südende der Seitenstege
local FINGER_BREITE = 7

local FAEHRE_ABSTAND = 32 -- Abstand der Liegeplätze (Mitte zu Mitte)
local FAEHRE_LAENGE = 38 -- vom Heck bis zur Bugspitze
local FAEHRE_BREITE = 18
local FAEHRE_SPALT = 1.2 -- Wasser zwischen Kai/Seitensteg und Bordwand
local HECK_Z = KAI_Z1 + FAEHRE_SPALT -- Heck der Fähren (am Kai)
local FAEHRE_MITTE_Z = HECK_Z + FAEHRE_LAENGE / 2

local MAX_TEILE = 2600
local MAX_LICHTER = 12

-- Pastellfarben für die Fähren, der Reihe nach
local FAEHREN_ARTEN = {
	{ name = "Erdbeer-Fähre", farbe = Color3.fromRGB(255, 140, 172), frucht = "Erdbeere" },
	{ name = "Minz-Fähre", farbe = Color3.fromRGB(122, 220, 186), frucht = "Minze" },
	{ name = "Zitronen-Fähre", farbe = Color3.fromRGB(255, 220, 96), frucht = "Zitrone" },
	{ name = "Blaubeer-Fähre", farbe = Color3.fromRGB(140, 168, 250), frucht = "Blaubeere" },
}

local FARBE = {
	Holz = Color3.fromRGB(190, 146, 102),
	HolzHell = Color3.fromRGB(214, 172, 124),
	HolzDunkel = Color3.fromRGB(112, 84, 62),
	Weiss = Color3.fromRGB(250, 248, 242),
	Creme = Color3.fromRGB(255, 244, 224),
	Stein = Color3.fromRGB(214, 204, 192),
	SteinHell = Color3.fromRGB(236, 228, 216),
	Fels = Color3.fromRGB(150, 146, 162),
	FelsDunkel = Color3.fromRGB(120, 118, 136),
	Metall = Color3.fromRGB(78, 84, 108),
	Glas = Color3.fromRGB(184, 222, 242),
	Lampe = Color3.fromRGB(255, 226, 150),
	Laub = Color3.fromRGB(128, 198, 112),
	LaubHell = Color3.fromRGB(156, 214, 120),
	LaubDunkel = Color3.fromRGB(92, 166, 104),
	Stamm = Color3.fromRGB(168, 128, 92),
	SchildBlau = Color3.fromRGB(66, 98, 156),
	Nacht = Color3.fromRGB(46, 58, 104),
	Koralle = Color3.fromRGB(250, 122, 134),
	Gold = Color3.fromRGB(240, 198, 96),
	Rot = Color3.fromRGB(240, 92, 96),
	Lila = Color3.fromRGB(190, 160, 230),
	Himmel = Color3.fromRGB(150, 206, 240),
}

local BLUETEN = {
	Color3.fromRGB(255, 150, 182),
	Color3.fromRGB(255, 226, 110),
	Color3.fromRGB(250, 250, 255),
	Color3.fromRGB(200, 162, 255),
	Color3.fromRGB(255, 172, 120),
}

local M = Enum.Material
local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- Zylinder stehen sonst liegend

----------------------------------------------------------------------
-- Zähler (werden bei jedem Bau zurückgesetzt)
----------------------------------------------------------------------

local zaehler = { teile = 0, lichter = 0, maxLichter = MAX_LICHTER, maxSpieler = 5 }

local function sicher(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[LobbyBau] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
	end
end

-- Lokale Position -> Welt
local function W(x: number, y: number, z: number): Vector3
	return MITTE + Vector3.new(x, y, z)
end

local function markiere(inst: Instance, tag: string)
	pcall(function()
		CollectionService:AddTag(inst, tag)
	end)
end

local function modell(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

-- Modelle sollen beim Streaming vollständig ankommen
local function alsGanzes(m: Model)
	pcall(function()
		(m :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
end

-- Ein verankertes Teil. form: "Block", "Ball", "Zylinder" (Achse = lokales X), "Keil", "Ecke",
-- "Ei" (Block mit Kugel-Mesh = Ellipsoid in Teilgröße).
-- kollision = true für begehbare oder feste Teile, sonst ist es Deko (kein Anstoßen, kein Treffer).
local function teil(
	eltern: Instance,
	name: string,
	form: string,
	groesse: Vector3,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	kollision: boolean?
): BasePart
	local p: BasePart
	if form == "Keil" then
		p = Instance.new("WedgePart")
	elseif form == "Ecke" then
		p = Instance.new("CornerWedgePart")
	else
		local part = Instance.new("Part")
		if form == "Ball" then
			part.Shape = Enum.PartType.Ball
		elseif form == "Zylinder" then
			part.Shape = Enum.PartType.Cylinder
		end
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		p = part
	end
	p.Name = name
	p.Anchored = true
	p.Size = groesse
	p.CFrame = cf
	p.Color = farbe
	p.Material = material or M.SmoothPlastic
	if kollision then
		p.CanCollide = true
	else
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
	end
	if math.max(groesse.X, groesse.Y, groesse.Z) < 2.5 then
		p.CastShadow = false
	end
	if form == "Ei" then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end
	p.Parent = eltern
	zaehler.teile += 1
	return p
end

-- Block mit Mitte cf
local function block(
	eltern,
	name,
	groesse: Vector3,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	kollision: boolean?
)
	return teil(eltern, name, "Block", groesse, cf, farbe, material, kollision)
end

-- Stehender Zylinder von "unten" (Weltpunkt) nach oben
local function saeule(
	eltern,
	name,
	unten: Vector3,
	hoehe: number,
	dicke: number,
	farbe: Color3,
	material: Enum.Material?,
	kollision: boolean?
)
	return teil(
		eltern,
		name,
		"Zylinder",
		Vector3.new(hoehe, dicke, dicke),
		CFrame.new(unten + Vector3.new(0, hoehe / 2, 0)) * AUFRECHT,
		farbe,
		material,
		kollision
	)
end

local function kugel(
	eltern,
	name,
	mitte: Vector3,
	d: number,
	farbe: Color3,
	material: Enum.Material?,
	kollision: boolean?
)
	return teil(eltern, name, "Ball", Vector3.new(d, d, d), CFrame.new(mitte), farbe, material, kollision)
end

-- Stab zwischen zwei Weltpunkten. form "Block" oder "Zylinder".
local function stab(
	eltern,
	name,
	a: Vector3,
	b: Vector3,
	dicke: number,
	farbe: Color3,
	material: Enum.Material?,
	form: string?,
	kollision: boolean?
)
	local d = b - a
	local laenge = d.Magnitude
	if laenge < 0.05 then
		return nil
	end
	local oben = if math.abs(d.Unit.Y) > 0.98 then Vector3.xAxis else Vector3.yAxis
	local cf = CFrame.lookAt((a + b) / 2, b, oben)
	if form == "Zylinder" then
		return teil(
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
	return teil(eltern, name, "Block", Vector3.new(dicke, dicke, laenge), cf, farbe, material, kollision)
end

-- Flaches Dreieck mit rechtem Winkel: Prisma der Höhe "hoehe" (entlang achseOben), Schenkel a entlang
-- richtungA und b entlang richtungB, ausgehend von der Ecke "ecke" (Mitte der Höhe). Alles in Weltkoordinaten
-- bzw. im Raum von "rahmen". Gebaut aus einem WedgePart.
local function dreieck(
	eltern,
	name,
	rahmen: CFrame,
	ecke: Vector3,
	richtungA: Vector3,
	a: number,
	richtungB: Vector3,
	b: number,
	hoehe: number,
	farbe: Color3,
	material: Enum.Material?,
	kollision: boolean?
)
	-- WedgePart: rechter Winkel bei (y = -Y/2, z = +Z/2), Schenkel entlang +Y (Länge Y) und -Z (Länge Z)
	local yAchse = richtungA.Unit
	local zAchse = -richtungB.Unit
	local xAchse = yAchse:Cross(zAchse)
	local mitte = ecke + yAchse * (a / 2) - zAchse * (b / 2)
	local cf = rahmen * CFrame.fromMatrix(mitte, xAchse, yAchse, zAchse)
	return teil(eltern, name, "Keil", Vector3.new(hoehe, a, b), cf, farbe, material, kollision)
end

-- Licht (nur solange das Budget reicht). Tagsüber aus, Atmosphaere schaltet es abends an.
local function licht(p: BasePart, reichweite: number, helligkeit: number?, farbe: Color3?): PointLight?
	if zaehler.lichter >= zaehler.maxLichter then
		return nil
	end
	local l = Instance.new("PointLight")
	l.Range = math.min(reichweite, 40)
	l.Brightness = helligkeit or 1.2
	l.Color = farbe or Color3.fromRGB(255, 214, 150)
	l.Shadows = false
	l.Enabled = false
	l.Parent = p
	zaehler.lichter += 1
	return l
end

-- Lampenkopf, der nachts leuchtet (Tag Nachtlicht), optional mit Licht
local function nachtlicht(p: BasePart, reichweite: number?, helligkeit: number?): BasePart
	markiere(p, "Nachtlicht")
	if reichweite then
		licht(p, reichweite, helligkeit)
	end
	return p
end

-- Fensterscheibe, die nachts warm leuchtet (Tag Fensterlicht, Tagesfarbe im Attribut TagFarbe)
local function fensterLicht(p: BasePart): BasePart
	pcall(function()
		p:SetAttribute("TagFarbe", p.Color)
	end)
	markiere(p, "Fensterlicht")
	return p
end

-- Schrift auf einer Seite eines Teils
local function schrift(p: BasePart, text: string, farbe: Color3, seite: Enum.NormalId?, kontur: Color3?): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Schrift"
	gui.Face = seite or Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.3
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(0.92, 0.84)
	label.Position = UDim2.fromScale(0.04, 0.08)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = farbe
	if kontur then
		label.TextStrokeColor3 = kontur
		label.TextStrokeTransparency = 0.2
	end
	label.Parent = gui
	gui.Parent = p
	return label
end

----------------------------------------------------------------------
-- Gelände: Meer, Sandinsel, ferne Inseln (Terrain)
----------------------------------------------------------------------

-- Meer als Rechteck x -1400..1400, z 2560..5800 (schließt in Studio an das Meer der Welt an)
local MEER = { x0 = -1400, x1 = 1400, z0 = 2560, z1 = 5800 }

-- Schichten der Insel: je Schicht eine Oberkante und Kreise (lokale Mitte, Radius).
-- Von unten nach oben, damit höhere Schichten die tieferen überschreiben.
local INSEL_SCHICHTEN = {
	{ oben = -20, kreise = { { 0, -18, 92 }, { -24, -14, 76 }, { 24, -14, 76 } } },
	{ oben = -14, kreise = { { 0, -18, 78 }, { -24, -14, 64 }, { 24, -14, 64 } } },
	{ oben = -8, kreise = { { 0, -18, 66 }, { -24, -14, 54 }, { 24, -14, 54 } } },
	{ oben = -3, kreise = { { 0, -18, 57 }, { -24, -14, 46 }, { 24, -14, 46 } } },
	{ oben = 1, kreise = { { 0, -18, 50 }, { -24, -14, 40 }, { 24, -14, 40 } } },
	{ oben = 2.5, kreise = { { 0, -18, 45 }, { -24, -14, 35 }, { 24, -14, 35 } } },
	{ oben = SAND_OBEN, kreise = { { 0, -18, 40 }, { -24, -14, 30 }, { 24, -14, 30 } } },
}
-- Wiese oben auf der Insel (gleiche Höhe wie der Sand, nur anderes Material)
local INSEL_WIESE = { { 0, -26, 30 }, { -27, -16, 19 }, { 27, -16, 19 } }

-- Ferne Inseln am Horizont (lokale Mitte x, z, Radius an der Wasserlinie, Höhe, Material oben)
local FERNE_INSELN = {
	{ -560, 360, 52, 14, "Grass" },
	{ -470, 430, 26, 8, "Sand" },
	{ 640, 250, 64, 18, "Grass" },
	{ 200, 880, 44, 11, "Grass" },
	{ -300, 780, 34, 22, "Rock" },
	{ 420, -620, 40, 10, "Grass" },
	{ -720, -260, 30, 9, "Sand" },
}

-- Kugel, deren Kappe "hoehe" über das Wasser ragt und die an der Wasserlinie den Radius "r" hat
local function kugelKappe(x: number, z: number, r: number, hoehe: number): (Vector3, number)
	-- Radius R und Mitte (unter Wasser) aus r^2 = R^2 - m^2 und R - m = hoehe
	local R = (r * r + hoehe * hoehe) / (2 * hoehe)
	return W(x, hoehe - R, z), R
end

local function baueGelaende()
	local terrain = Workspace.Terrain
	-- Meer in Kacheln: Sandboden unten, darüber Wasser bis y = 0
	local kachelX, kachelZ = 700, 810
	local x = MEER.x0
	while x < MEER.x1 do
		local z = MEER.z0
		local bx = math.min(kachelX, MEER.x1 - x)
		while z < MEER.z1 do
			local bz = math.min(kachelZ, MEER.z1 - z)
			local mitteX, mitteZ = x + bx / 2, z + bz / 2
			sicher("Meer-Kachel", function()
				terrain:FillBlock(CFrame.new(mitteX, MEERESGRUND - 6, mitteZ), Vector3.new(bx, 12, bz), M.Sand)
				terrain:FillBlock(
					CFrame.new(mitteX, MEERESGRUND / 2, mitteZ),
					Vector3.new(bx, -MEERESGRUND, bz),
					M.Water
				)
			end)
			z += bz
		end
		x += bx
	end

	-- Sandinsel in Stufen (wie ein flacher Kegel, damit man aus dem Wasser wieder herauskommt)
	for _, schicht in INSEL_SCHICHTEN do
		local unten = MEERESGRUND - 4
		local hoehe = schicht.oben - unten
		for _, k in schicht.kreise do
			sicher("Insel", function()
				terrain:FillCylinder(CFrame.new(W(k[1], unten + hoehe / 2, k[2])), hoehe, k[3], M.Sand)
			end)
		end
	end
	for _, k in INSEL_WIESE do
		sicher("Wiese", function()
			terrain:FillCylinder(CFrame.new(W(k[1], SAND_OBEN - 3, k[2])), 6, k[3], M.Grass)
		end)
	end

	-- Ferne Inseln: flache Kugelkappen, oben Gras (oder Fels), unten ein Sandrand
	for _, f in FERNE_INSELN do
		sicher("Ferne Insel", function()
			local mitte, R = kugelKappe(f[1], f[2], f[3], f[4])
			terrain:FillBall(mitte, R, M.Sand)
			if f[5] ~= "Sand" then
				local mitte2, R2 = kugelKappe(f[1], f[2], f[3] - 6, f[4] + 0.8)
				terrain:FillBall(mitte2, R2, if f[5] == "Rock" then M.Rock else M.Grass)
			end
		end)
	end
end

----------------------------------------------------------------------
-- Kleine Bauteile (Deko)
----------------------------------------------------------------------

-- Rettungsring aus acht Stücken, rot und weiß. cf = Mitte, der Ring liegt in der lokalen XY-Ebene.
local function rettungsring(eltern, cf: CFrame, d: number)
	local r = d * 0.38
	for k = 0, 7 do
		local w = k * math.pi / 4
		block(
			eltern,
			"Ringstueck",
			Vector3.new(d * 0.34, d * 0.24, d * 0.24 + (k % 2) * 0.06),
			cf * CFrame.Angles(0, 0, w) * CFrame.new(0, r, 0),
			if k % 2 == 0 then FARBE.Rot else FARBE.Weiss
		)
	end
end

-- Wimpelkette von a nach b (Weltpunkte) mit etwas Durchhang. Jeder Wimpel ist ein Dreieck mit der
-- Spitze nach unten (zwei Keile). Die Leine sind zwei dünne Stäbe.
local function wimpelkette(eltern, a: Vector3, b: Vector3, anzahl: number, farben: { Color3 }, durchhang: number?)
	local m = modell("Wimpelkette", eltern)
	local tief = durchhang or 1
	local function punkt(t: number): Vector3
		return a:Lerp(b, t) - Vector3.new(0, tief * 4 * t * (1 - t), 0)
	end
	-- Leine aus 4 geraden Stücken; die Wimpel hängen genau an diesen Stücken (nicht an der Parabel)
	local STUECKE = 4
	for k = 1, STUECKE do
		stab(m, "Leine", punkt((k - 1) / STUECKE), punkt(k / STUECKE), 0.08, FARBE.Weiss, M.Fabric, "Zylinder")
	end
	local function aufLeine(t: number): Vector3
		local k = math.clamp(math.floor(t * STUECKE), 0, STUECKE - 1)
		local u = t * STUECKE - k
		return punkt(k / STUECKE):Lerp(punkt((k + 1) / STUECKE), u)
	end
	local laenge = (b - a).Magnitude
	local breite = math.min(1.1, laenge / anzahl * 0.7)
	for i = 1, anzahl do
		local t = (i - 0.5) / anzahl
		local p = aufLeine(t)
		-- Rahmen: X entlang der Leine (waagerecht), Y nach oben
		local entlang = Vector3.new(b.X - a.X, 0, b.Z - a.Z).Unit
		local rahmen = CFrame.fromMatrix(p, entlang, Vector3.yAxis)
		local farbe = farben[(i - 1) % #farben + 1]
		local h = breite * 1.25
		for _, s in { -1, 1 } do
			dreieck(
				m,
				"Wimpel",
				rahmen,
				Vector3.new(0, -0.04, 0),
				Vector3.new(s, 0, 0),
				breite / 2,
				Vector3.new(0, -1, 0),
				h,
				0.06,
				farbe,
				M.Fabric
			)
		end
	end
	return m
end

-- Laterne. unten = Fußpunkt. Der Lampenkopf leuchtet nachts, mit Licht nur wenn mitLicht.
local function laterne(eltern, unten: Vector3, mitLicht: boolean, farbe: Color3?)
	local m = modell("Laterne", eltern)
	local mast = farbe or FARBE.Nacht
	saeule(m, "Fuss", unten, 0.8, 1.2, mast, M.SmoothPlastic, true)
	saeule(m, "Mast", unten + Vector3.new(0, 0.8, 0), 7.6, 0.45, mast, M.SmoothPlastic, true)
	saeule(m, "Ring", unten + Vector3.new(0, 8.3, 0), 0.3, 1.2, FARBE.Gold, M.Metal)
	local kopf =
		teil(m, "Lampe", "Ei", Vector3.new(1.4, 1.9, 1.4), CFrame.new(unten + Vector3.new(0, 9.5, 0)), FARBE.Lampe)
	kopf.CastShadow = false
	nachtlicht(kopf, if mitLicht then 26 else nil, 1.4)
	saeule(m, "Hut", unten + Vector3.new(0, 10.35, 0), 0.35, 1.9, mast)
	kugel(m, "Spitze", unten + Vector3.new(0, 10.95, 0), 0.55, FARBE.Gold, M.Metal)
	return m, kopf
end

-- Poller. pos = Oberkante des Stegs.
local function poller(eltern, pos: Vector3)
	saeule(eltern, "Poller", pos, 1.3, 1.0, FARBE.Nacht, M.SmoothPlastic, true)
	saeule(eltern, "Pollerkappe", pos + Vector3.new(0, 1.3, 0), 0.35, 1.4, FARBE.Nacht)
end

-- Fass. pos = Boden.
local function fass(eltern, pos: Vector3, farbe: Color3?)
	saeule(eltern, "Fass", pos, 2.8, 2.2, farbe or FARBE.Holz, M.Wood, true)
	for _, y in { 0.55, 2.05 } do
		saeule(eltern, "Fassring", pos + Vector3.new(0, y, 0), 0.22, 2.3, FARBE.Metall)
	end
end

-- Holzkiste. cf = Boden-Mitte.
local function kiste(eltern, cf: CFrame, g: number, farbe: Color3?)
	block(
		eltern,
		"Kiste",
		Vector3.new(g, g, g),
		cf * CFrame.new(0, g / 2, 0),
		farbe or FARBE.HolzHell,
		M.WoodPlanks,
		true
	)
	block(
		eltern,
		"Leiste",
		Vector3.new(g + 0.08, 0.25, g + 0.08),
		cf * CFrame.new(0, g - 0.145, 0),
		FARBE.HolzDunkel,
		M.Wood
	)
	block(
		eltern,
		"Leiste",
		Vector3.new(g + 0.08, 0.25, g + 0.08),
		cf * CFrame.new(0, 0.145, 0),
		FARBE.HolzDunkel,
		M.Wood
	)
end

-- Sitzbank. cf = Boden-Mitte, wer sitzt, schaut nach lokal -Z.
local function bank(eltern, cf: CFrame, farbe: Color3?)
	local m = modell("Bank", eltern)
	block(
		m,
		"Sitz",
		Vector3.new(6, 0.35, 1.8),
		cf * CFrame.new(0, 1.75, 0),
		farbe or FARBE.HolzHell,
		M.WoodPlanks,
		true
	)
	block(
		m,
		"Lehne",
		Vector3.new(5.9, 1.3, 0.3),
		cf * CFrame.new(0, 2.5, 0.85) * CFrame.Angles(math.rad(12), 0, 0),
		farbe or FARBE.HolzHell,
		M.WoodPlanks,
		true
	)
	for _, x in { -2.6, 2.6 } do
		block(m, "Bein", Vector3.new(0.3, 1.58, 1.6), cf * CFrame.new(x, 0.79, 0.1), FARBE.Nacht, M.SmoothPlastic, true)
	end
	return m
end

-- Blumenkasten (Holzkasten mit Blüten). cf = Boden-Mitte, laenge entlang lokal X.
local function blumenkasten(eltern, cf: CFrame, laenge: number, versatz: number)
	local m = modell("Blumenkasten", eltern)
	block(m, "Kasten", Vector3.new(laenge, 1.4, 1.8), cf * CFrame.new(0, 0.7, 0), FARBE.Weiss, M.WoodPlanks, true)
	block(
		m,
		"Erde",
		Vector3.new(laenge - 0.4, 0.3, 1.4),
		cf * CFrame.new(0, 1.33, 0),
		Color3.fromRGB(120, 92, 70),
		M.Ground
	)
	local anzahl = math.max(2, math.floor(laenge / 1.1))
	for i = 1, anzahl do
		local x = -laenge / 2 + 0.6 + (i - 1) * (laenge - 1.2) / math.max(anzahl - 1, 1)
		local z = if i % 2 == 0 then 0.3 else -0.3
		kugel(m, "Blatt", (cf * CFrame.new(x, 1.75, z)).Position, 0.9, FARBE.LaubDunkel, M.Grass)
		kugel(m, "Bluete", (cf * CFrame.new(x, 2.25, z)).Position, 0.62, BLUETEN[(i + versatz) % #BLUETEN + 1])
	end
	return m
end

-- Rundes Blumenbeet mit Steinrand. mitte = Boden.
local function blumenbeet(eltern, mitte: Vector3, d: number, versatz: number)
	local m = modell("Blumenbeet", eltern)
	saeule(m, "Rand", mitte - Vector3.new(0, 0.3, 0), 1.0, d + 0.6, FARBE.SteinHell, M.Cobblestone, true)
	saeule(m, "Erde", mitte - Vector3.new(0, 0.28, 0), 1.12, d, Color3.fromRGB(126, 196, 108), M.Grass)
	local anzahl = 7
	for i = 1, anzahl do
		local w = (i / anzahl + versatz * 0.13) * math.pi * 2
		local r = if i % 2 == 0 then d * 0.34 else d * 0.22
		local p = mitte + Vector3.new(math.cos(w) * r, 0, math.sin(w) * r)
		saeule(m, "Stiel", p + Vector3.new(0, 0.8, 0), 0.8, 0.16, FARBE.LaubDunkel)
		kugel(m, "Bluete", p + Vector3.new(0, 1.65, 0), 0.62, BLUETEN[(i + versatz) % #BLUETEN + 1])
	end
	kugel(m, "Busch", mitte + Vector3.new(0, 1.2, 0), 1.8, FARBE.Laub, M.Grass)
	return m
end

-- Palme mit leicht gebogenem Stamm. unten = Fußpunkt (steckt etwas im Sand).
local function palme(eltern, unten: Vector3, zufall: Random, groesse: number?)
	local g = groesse or 1
	local m = modell("Palme", eltern)
	local h = (12 + zufall:NextNumber(0, 4)) * g
	local w = zufall:NextNumber(0, math.pi * 2)
	local biegung = zufall:NextNumber(1.5, 3.5) * g
	local nx, nz = math.cos(w) * biegung, math.sin(w) * biegung
	local vorher = unten - Vector3.new(0, 0.8, 0)
	for i = 1, 5 do
		local t = i / 5
		local p = unten + Vector3.new(nx * t * t, h * t, nz * t * t)
		stab(
			m,
			"Stamm",
			vorher,
			p + (p - vorher).Unit * 0.3,
			(1.6 - 0.5 * t) * g,
			if i % 2 == 0 then FARBE.Stamm else Color3.fromRGB(150, 112, 80),
			M.Wood,
			"Zylinder",
			true
		)
		vorher = p
	end
	kugel(m, "Krone", vorher, 1.8 * g, Color3.fromRGB(140, 110, 80), M.Wood)
	for k = 1, 7 do
		local gier = k / 7 * math.pi * 2 + zufall:NextNumber(-0.2, 0.2)
		local farbe = if k % 2 == 0 then FARBE.Laub else FARBE.LaubHell
		local innen = CFrame.new(vorher) * CFrame.Angles(0, gier, 0) * CFrame.Angles(0.15, 0, 0)
		teil(m, "Wedel", "Ei", Vector3.new(2.4, 0.35, 6) * g, innen * CFrame.new(0, 0, -2.6 * g), farbe, M.Grass)
		local ende = innen * Vector3.new(0, 0, -5.2 * g)
		local aussen = CFrame.new(ende)
			* CFrame.Angles(0, gier, 0)
			* CFrame.Angles(-0.55 - zufall:NextNumber(0, 0.25), 0, 0)
		teil(m, "Wedel", "Ei", Vector3.new(2.1, 0.3, 5.6) * g, aussen * CFrame.new(0, 0, -2.4 * g), farbe, M.Grass)
	end
	for k = 1, 3 do
		local wk = k / 3 * math.pi * 2
		kugel(
			m,
			"Kokosnuss",
			vorher + Vector3.new(math.cos(wk) * 0.9, -1.0, math.sin(wk) * 0.9) * g,
			1.1 * g,
			Color3.fromRGB(132, 96, 66)
		)
	end
	return m
end

-- Busch aus drei Kugeln, optional mit Blüten. unten = Boden.
local function busch(eltern, unten: Vector3, d: number, versatz: number, mitBlueten: boolean)
	local m = modell("Busch", eltern)
	kugel(m, "Busch", unten + Vector3.new(0, d * 0.32, 0), d, FARBE.Laub, M.Grass)
	kugel(m, "Busch", unten + Vector3.new(d * 0.42, d * 0.22, d * 0.12), d * 0.7, FARBE.LaubDunkel, M.Grass)
	kugel(m, "Busch", unten + Vector3.new(-d * 0.36, d * 0.2, -d * 0.2), d * 0.66, FARBE.LaubHell, M.Grass)
	if mitBlueten then
		for i = 1, 4 do
			local wk = (i / 4 + versatz * 0.1) * math.pi * 2
			local p = unten + Vector3.new(math.cos(wk) * d * 0.42, d * 0.62, math.sin(wk) * d * 0.42)
			kugel(m, "Bluete", p, 0.55, BLUETEN[(i + versatz) % #BLUETEN + 1])
		end
	end
	return m
end

-- Frucht als Wahrzeichen einer Fähre. unten = Auflagepunkt, g = Größe.
local function frucht(eltern, art: string, unten: Vector3, g: number)
	local m = modell("Frucht", eltern)
	local gruen = Color3.fromRGB(96, 190, 100)
	if art == "Erdbeere" then
		local rot = Color3.fromRGB(240, 70, 96)
		teil(m, "Beere", "Ei", Vector3.new(2.4, 2.8, 2.4) * g, CFrame.new(unten + Vector3.new(0, 1.35 * g, 0)), rot)
		teil(m, "Spitze", "Ei", Vector3.new(1.4, 1.4, 1.4) * g, CFrame.new(unten + Vector3.new(0, 0.55 * g, 0)), rot)
		for k = 0, 4 do
			local wk = k * math.pi * 2 / 5
			local cf = CFrame.new(unten + Vector3.new(0, 2.7 * g, 0))
				* CFrame.Angles(0, wk, 0)
				* CFrame.Angles(0.35, 0, 0)
			teil(m, "Kelchblatt", "Ei", Vector3.new(0.7, 0.2, 1.6) * g, cf * CFrame.new(0, 0, -0.6 * g), gruen)
			local samen = CFrame.new(unten + Vector3.new(0, 1.6 * g, 0))
				* CFrame.Angles(0, wk + 0.6, 0)
				* CFrame.new(0, 0, -1.16 * g)
			kugel(m, "Samen", samen.Position, 0.22 * g, Color3.fromRGB(255, 236, 150))
		end
		saeule(m, "Stiel", unten + Vector3.new(0, 2.7 * g, 0), 0.6 * g, 0.25 * g, gruen)
	elseif art == "Zitrone" then
		local gelb = Color3.fromRGB(255, 224, 70)
		teil(m, "Zitrone", "Ei", Vector3.new(3.2, 2.3, 2.3) * g, CFrame.new(unten + Vector3.new(0, 1.15 * g, 0)), gelb)
		for _, s in { -1, 1 } do
			teil(
				m,
				"Zipfel",
				"Ei",
				Vector3.new(0.8, 0.7, 0.7) * g,
				CFrame.new(unten + Vector3.new(s * 1.55 * g, 1.15 * g, 0)),
				gelb
			)
		end
		teil(
			m,
			"Blatt",
			"Ei",
			Vector3.new(0.5, 0.2, 1.8) * g,
			CFrame.new(unten + Vector3.new(0.4 * g, 2.3 * g, 0.2 * g)) * CFrame.Angles(0.3, 0.6, 0),
			gruen
		)
		saeule(m, "Stiel", unten + Vector3.new(0, 2.1 * g, 0), 0.5 * g, 0.22 * g, Color3.fromRGB(120, 150, 80))
	elseif art == "Minze" then
		local minz = Color3.fromRGB(70, 196, 140)
		saeule(m, "Stiel", unten, 2.6 * g, 0.3 * g, Color3.fromRGB(90, 160, 100))
		for k = 0, 4 do
			local wk = k * 2.4
			local hoehe = (0.8 + k * 0.45) * g
			local cf = CFrame.new(unten + Vector3.new(0, hoehe, 0))
				* CFrame.Angles(0, wk, 0)
				* CFrame.Angles(-0.35, 0, 0)
			teil(
				m,
				"Minzblatt",
				"Ei",
				Vector3.new(1.3, 0.22, 2.2) * g * (1 - k * 0.12),
				cf * CFrame.new(0, 0, -0.8 * g * (1 - k * 0.12)), -- kleinere Blätter näher am Stiel
				if k % 2 == 0 then minz else Color3.fromRGB(110, 220, 160)
			)
		end
	else -- Blaubeere
		local blau = Color3.fromRGB(86, 104, 200)
		kugel(m, "Beere", unten + Vector3.new(0, 1.3 * g, 0), 2.6 * g, blau)
		kugel(m, "Beere", unten + Vector3.new(1.3 * g, 0.85 * g, 0.5 * g), 1.7 * g, Color3.fromRGB(106, 124, 220))
		for k = 0, 4 do
			local wk = k * math.pi * 2 / 5
			kugel(
				m,
				"Krone",
				unten + Vector3.new(math.cos(wk) * 0.4 * g, 2.6 * g, math.sin(wk) * 0.4 * g),
				0.36 * g,
				Color3.fromRGB(60, 70, 140)
			)
		end
		teil(
			m,
			"Glanz",
			"Ei",
			Vector3.new(0.6, 0.9, 0.3) * g,
			CFrame.new(unten + Vector3.new(-0.6 * g, 1.8 * g, -1.0 * g)),
			Color3.fromRGB(190, 200, 255)
		)
	end
	return m
end

----------------------------------------------------------------------
-- Fähre
----------------------------------------------------------------------
-- Im Rahmen der Fähre zeigt der Bug nach lokal -Z (bei z = -19), das Heck (+19) liegt am Kai.
-- Lokal +X ist die Seite mit der Gangway. Bis z = -9 ist der Rumpf ein Rechteck, davor der spitze Bug.
-- Die Kabine steht hinten (z 9 .. 18,5), die freie Stehfläche liegt davor (z -18 .. 8,6).

local GANGWAY_Z = -2 -- Mitte der Lücke in der Bordwand (lokal)
local GANGWAY_LUECKE = 6
local DECK_BOX = Vector3.new(16.6, 8, 26.6)
local DECK_BOX_Z = -4.7

local function baueFaehre(eltern: Instance, nummer: number, art, rahmen: CFrame)
	local farbe: Color3 = art.farbe
	local dunkel = farbe:Lerp(Color3.new(0, 0, 0), 0.25)
	local tief = farbe:Lerp(FARBE.Nacht, 0.55)
	local F = rahmen
	local function LC(x: number, y: number, z: number): CFrame
		return F * CFrame.new(x, y, z)
	end
	local function LP(x: number, y: number, z: number): Vector3
		return (F * CFrame.new(x, y, z)).Position
	end
	local boot = modell("Faehre" .. nummer, eltern)
	local teileVorher = zaehler.teile

	-- Rumpf (PrimaryPart) und spitzer Bug
	local rumpf = block(boot, "Rumpf", Vector3.new(18, 6.2, 28), LC(0, 1.3, 5), farbe, nil, true)
	for _, s in { -1, 1 } do
		dreieck(
			boot,
			"Bug",
			F,
			Vector3.new(0, 1.6, -9),
			Vector3.new(s, 0, 0),
			9,
			Vector3.new(0, 0, -1),
			10,
			5.6,
			farbe,
			nil,
			true
		)
	end
	-- Streifen um den Rumpf: dunkel an der Wasserlinie, weiß oben
	for _, streifen in { { y = 0.2, h = 1.0, farbe = tief }, { y = 2.9, h = 0.8, farbe = FARBE.Weiss } } do
		block(boot, "Streifen", Vector3.new(18.1, streifen.h, 28.05), LC(0, streifen.y, 5.025), streifen.farbe)
		for _, s in { -1, 1 } do
			dreieck(
				boot,
				"Streifen",
				F,
				Vector3.new(0, streifen.y, -9),
				Vector3.new(s, 0, 0),
				9.08,
				Vector3.new(0, 0, -1),
				10.12,
				streifen.h,
				streifen.farbe
			)
		end
	end
	-- Deck (Oberkante = Kai)
	block(boot, "Deck", Vector3.new(18, 0.6, 28), LC(0, KAI_OBEN - 0.3, 5), FARBE.HolzHell, M.WoodPlanks, true)
	for _, s in { -1, 1 } do
		dreieck(
			boot,
			"Deck",
			F,
			Vector3.new(0, KAI_OBEN - 0.3, -9),
			Vector3.new(s, 0, 0),
			9,
			Vector3.new(0, 0, -1),
			10,
			0.6,
			FARBE.HolzHell,
			M.WoodPlanks,
			true
		)
	end

	-- Aufgemalter Kreis mitten auf der Stehfläche (flach, ohne Kollision, nicht im Weg):
	-- weißer Rand, innen die Farbe der Fähre, weißer Punkt. So sieht das Deck nicht leer aus.
	local kreis = LP(0, KAI_OBEN, -0.5)
	for _, k in { { 0.04, 9, FARBE.Weiss }, { 0.06, 7.8, farbe }, { 0.08, 3, FARBE.Weiss } } do
		saeule(boot, "Deckkreis", kreis, k[1], k[2], k[3]).CastShadow = false
	end

	-- Bordwand rundum (1,6 hoch) mit weißer Kappe, auf der Gangway-Seite mit einer Lücke
	local bwY = KAI_OBEN + 0.8
	local bordwandNr = 0
	local function bordwand(a: Vector3, b: Vector3)
		bordwandNr += 1
		local mitte = (a + b) / 2
		local laenge = (b - a).Magnitude
		local cf = F * CFrame.lookAt(mitte, b)
		local bh = 1.6 - bordwandNr * 0.02 -- leicht verschiedene Höhen: keine gleichen Oberkanten an den Ecken
		block(boot, "Bordwand", Vector3.new(0.7, bh, laenge), cf * CFrame.new(0, (bh - 1.6) / 2, 0), farbe, nil, true)
		block(
			boot,
			"Reling",
			Vector3.new(0.95, 0.3, laenge + 0.1),
			cf * CFrame.new(0, 0.95 + bordwandNr * 0.025, 0),
			FARBE.Weiss,
			nil,
			true
		)
	end
	local luecke0, luecke1 = GANGWAY_Z - GANGWAY_LUECKE / 2, GANGWAY_Z + GANGWAY_LUECKE / 2
	bordwand(Vector3.new(-8.65, bwY, -9.2), Vector3.new(-8.65, bwY, 19))
	bordwand(Vector3.new(8.65, bwY, -9.2), Vector3.new(8.65, bwY, luecke0))
	bordwand(Vector3.new(8.65, bwY, luecke1), Vector3.new(8.65, bwY, 19))
	for _, s in { -1, 1 } do
		-- entlang der Bugkante, 0,35 nach innen versetzt
		bordwand(Vector3.new(s * 8.74, bwY, -8.77), Vector3.new(s * -0.26, bwY, -18.77))
	end
	for _, z in { luecke0, luecke1 } do
		saeule(boot, "Pfosten", LP(8.65, KAI_OBEN, z), 2.4, 0.9, FARBE.Weiss)
		kugel(boot, "Knauf", LP(8.65, KAI_OBEN + 2.55, z), 0.7, FARBE.Gold, M.Metal)
	end

	-- Kabine hinten
	block(boot, "Kabine", Vector3.new(16.5, 5.6, 9.5), LC(0, KAI_OBEN + 2.8, 13.75), FARBE.Creme, nil, true)
	block(boot, "Tuer", Vector3.new(3, 4.2, 0.2), LC(0, KAI_OBEN + 2.1, 8.92), dunkel)
	kugel(boot, "Tuerknauf", LP(1.0, KAI_OBEN + 2.0, 8.78), 0.35, FARBE.Gold, M.Metal)
	-- Steuerrad an der Kabinenwand unter dem linken Fenster (für den Kapitän)
	local rad = LC(-5.6, KAI_OBEN + 1.2, 0)
	teil(
		boot,
		"Steuerradnabe",
		"Zylinder",
		Vector3.new(0.6, 0.5, 0.5),
		rad * CFrame.new(0, 0, 8.75) * CFrame.Angles(0, math.pi / 2, 0),
		FARBE.Gold,
		M.Metal
	)
	teil(
		boot,
		"Steuerrad",
		"Zylinder",
		Vector3.new(0.16, 1.8, 1.8),
		rad * CFrame.new(0, 0, 8.8) * CFrame.Angles(0, math.pi / 2, 0),
		FARBE.Holz,
		M.Wood
	)
	for k = 0, 3 do
		local t = 0.12 + k * 0.02
		block(
			boot,
			"Speiche",
			Vector3.new(0.16, 2.24, t),
			rad * CFrame.new(0, 0, 8.74 - t / 2) * CFrame.Angles(0, 0, k * math.pi / 4),
			FARBE.HolzDunkel,
			M.Wood
		)
	end
	for _, s in { -1, 1 } do
		block(boot, "Rahmen", Vector3.new(3.4, 2.4, 0.1), LC(s * 5.6, KAI_OBEN + 3.5, 8.97), FARBE.Weiss)
		fensterLicht(
			block(boot, "Fenster", Vector3.new(3.0, 2.0, 0.16), LC(s * 5.6, KAI_OBEN + 3.5, 8.92), FARBE.Glas, M.Glass)
		)
		rettungsring(boot, LC(s * 2.85, KAI_OBEN + 3.3, 8.85), 1.9)
		fensterLicht(
			block(boot, "Fenster", Vector3.new(2.6, 1.6, 0.16), LC(s * 4.2, KAI_OBEN + 2.3, 18.58), FARBE.Glas, M.Glass)
		)
		saeule(boot, "Kabinenecke", LP(s * 8.1, KAI_OBEN, 9.1), 5.6, 1.0, FARBE.Weiss, nil, true)
		for _, z in { 11, 13.75, 16.5 } do
			teil(
				boot,
				"Bullaugenring",
				"Zylinder",
				Vector3.new(0.1, 1.9, 1.9),
				LC(s * 8.27, KAI_OBEN + 3.5, z),
				FARBE.Gold,
				M.Metal
			)
			fensterLicht(
				teil(
					boot,
					"Bullauge",
					"Zylinder",
					Vector3.new(0.12, 1.5, 1.5),
					LC(s * 8.31, KAI_OBEN + 3.5, z),
					FARBE.Glas,
					M.Glass
				)
			)
		end
	end
	block(boot, "Dach", Vector3.new(18.4, 0.6, 11.2), LC(0, KAI_OBEN + 5.9, 13.75), farbe, nil, true)
	block(boot, "Dachkante", Vector3.new(18.6, 0.25, 11.4), LC(0, KAI_OBEN + 5.555, 13.75), FARBE.Weiss)

	-- Brücke mit Fensterband
	block(boot, "Bruecke", Vector3.new(10, 3.6, 6), LC(0, KAI_OBEN + 8.0, 12.5), FARBE.Weiss, nil, true)
	fensterLicht(
		block(boot, "Fensterband", Vector3.new(10.12, 1.5, 6.12), LC(0, KAI_OBEN + 8.4, 12.5), FARBE.Glas, M.Glass)
	)
	block(boot, "Brueckendach", Vector3.new(11.4, 0.5, 7.4), LC(0, KAI_OBEN + 10.05, 12.5), farbe, nil, true)
	block(boot, "Dachkante", Vector3.new(11.6, 0.2, 7.6), LC(0, KAI_OBEN + 9.79, 12.5), FARBE.Weiss)

	-- Schornstein
	saeule(boot, "Schornstein", LP(0, KAI_OBEN + 6.2, 17.6), 7.0, 3.2, FARBE.Weiss, nil, true)
	saeule(boot, "Schornsteinband", LP(0, KAI_OBEN + 10.6, 17.6), 1.3, 3.32, farbe)
	saeule(boot, "Schornsteinkappe", LP(0, KAI_OBEN + 12.7, 17.6), 0.6, 3.36, FARBE.Nacht)

	-- Mast mit Fahne, Lampe und Wimpelkette zum Bug
	local mastFuss = LP(0, KAI_OBEN + 10.3, 11)
	saeule(boot, "Mast", mastFuss, 7.2, 0.35, FARBE.Weiss)
	kugel(boot, "Mastspitze", mastFuss + Vector3.new(0, 7.35, 0), 0.6, FARBE.Gold, M.Metal)
	block(boot, "Fahne", Vector3.new(0.1, 1.4, 2.4), LC(0, KAI_OBEN + 16.6, 12.25), farbe, M.Fabric)
	local lampe = kugel(boot, "Mastlampe", LP(0, KAI_OBEN + 14.2, 10.6), 0.7, FARBE.Lampe)
	nachtlicht(lampe, 24, 1.2)
	local bugStock = LP(0, KAI_OBEN, -17.2)
	saeule(boot, "Bugflaggenstock", bugStock, 6.5, 0.25, FARBE.Weiss)
	kugel(boot, "Stockknauf", bugStock + Vector3.new(0, 6.6, 0), 0.45, FARBE.Gold, M.Metal)
	wimpelkette(
		boot,
		mastFuss + Vector3.new(0, 6.6, 0),
		bugStock + Vector3.new(0, 6.3, 0),
		8,
		{ FARBE.Weiss, farbe, FARBE.Gold, FARBE.Himmel },
		1.0
	)
	local heckStock = LP(0, KAI_OBEN, 18.85)
	saeule(boot, "Heckflaggenstock", heckStock, 9.5, 0.25, FARBE.Weiss)
	block(boot, "Heckflagge", Vector3.new(0.08, 1.6, 2.6), LC(0, KAI_OBEN + 8.6, 20.15), FARBE.Weiss, M.Fabric)
	block(boot, "Heckflaggenstreifen", Vector3.new(0.1, 0.55, 2.5), LC(0, KAI_OBEN + 8.6, 20.15), farbe, M.Fabric)

	-- Sonnendeck: weiße Reling rund um das Kabinendach (hinten offen zum Schornstein)
	local dachY = KAI_OBEN + 6.2
	local function relingStueck(a: Vector3, b: Vector3, pfosten: number, ab: number)
		stab(
			boot,
			"Dachreling",
			LP(a.X, dachY + 1.2, a.Z),
			LP(b.X, dachY + 1.2, b.Z),
			0.18,
			FARBE.Weiss,
			nil,
			"Zylinder"
		)
		for k = ab, pfosten do
			local p = a:Lerp(b, k / pfosten)
			saeule(boot, "Relingpfosten", LP(p.X, dachY, p.Z), 1.2, 0.16, FARBE.Weiss)
		end
	end
	relingStueck(Vector3.new(-8.9, 0, 8.4), Vector3.new(8.9, 0, 8.4), 6, 0)
	relingStueck(Vector3.new(-8.9, 0, 8.4), Vector3.new(-8.9, 0, 16), 3, 1)
	relingStueck(Vector3.new(8.9, 0, 8.4), Vector3.new(8.9, 0, 16), 3, 1)
	-- Rettungsboote neben der Brücke
	for _, s in { -1, 1 } do
		teil(
			boot,
			"Rettungsboot",
			"Ei",
			Vector3.new(1.7, 1.1, 5.2),
			LC(s * 7.1, dachY + 0.85, 12.5),
			Color3.fromRGB(255, 150, 70)
		)
		block(boot, "Bootsplane", Vector3.new(1.5, 0.2, 4.4), LC(s * 7.1, dachY + 1.3, 12.5), FARBE.Weiss, M.Fabric)
		for _, z in { 10.8, 14.2 } do
			block(boot, "Bootsbock", Vector3.new(1.2, 0.5, 0.4), LC(s * 7.1, dachY + 0.25, z), FARBE.Nacht)
		end
	end

	-- Frucht auf dem Brückendach
	frucht(boot, art.frucht, LP(0, KAI_OBEN + 10.3, 14.2), 1.05)

	-- Namensschilder: am Heck (zum Kai) und an beiden Seiten vorn
	local heck = block(boot, "Namensschild", Vector3.new(13, 1.9, 0.2), LC(0, KAI_OBEN + 4.35, 18.6), FARBE.Weiss)
	block(boot, "Namensrahmen", Vector3.new(13.4, 2.3, 0.1), LC(0, KAI_OBEN + 4.35, 18.53), farbe)
	schrift(heck, art.name, tief, Enum.NormalId.Back)
	for _, s in { -1, 1 } do
		local seite = block(boot, "Namensschild", Vector3.new(0.2, 1.5, 8), LC(s * 9.12, 1.65, -3), FARBE.Weiss)
		schrift(seite, art.name, tief, if s > 0 then Enum.NormalId.Right else Enum.NormalId.Left)
		local anker = LC(s * 9.12, 2.2, -7.6)
		block(boot, "Ankerschaft", Vector3.new(0.12, 2.2, 0.3), anker, FARBE.Nacht, M.Metal)
		block(boot, "Ankerstock", Vector3.new(0.18, 0.3, 1.4), anker * CFrame.new(0, 0.85, 0), FARBE.Nacht, M.Metal)
		for _, t in { -1, 1 } do
			block(
				boot,
				"Ankerarm",
				Vector3.new(0.16 + t * 0.02, 0.3, 1.2),
				anker * CFrame.new(0, -0.8, t * 0.45) * CFrame.Angles(-t * 0.6, 0, 0),
				FARBE.Nacht,
				M.Metal
			)
		end
		for _, z in { 5, 9, 13, 17 } do
			fensterLicht(
				teil(
					boot,
					"Bullauge",
					"Zylinder",
					Vector3.new(0.14, 1.2, 1.2),
					LC(s * 9.05, 1.6, z),
					FARBE.Glas,
					M.Glass
				)
			)
		end
	end

	boot.PrimaryPart = rumpf
	alsGanzes(boot)
	local deck = F * CFrame.new(0, KAI_OBEN + DECK_BOX.Y / 2, DECK_BOX_Z)
	return boot, deck, zaehler.teile - teileVorher
end

----------------------------------------------------------------------
-- Kai, Seitenstege, Gangways und Anzeigetafeln
----------------------------------------------------------------------

-- x-Mitte (lokal) der Fähre Nummer i von n
local function faehreX(i: number, n: number): number
	return (i - (n + 1) / 2) * FAEHRE_ABSTAND
end

local function kaiHalbX(n: number): number
	return FAEHRE_ABSTAND / 2 * (n - 1) + 22
end

-- Holzpfahl von unten (im Meeresgrund) bis zur Unterkante eines Stegs
local function pfahl(eltern, x: number, z: number)
	local oben = KAI_OBEN - 1
	local unten = MEERESGRUND - 2
	saeule(eltern, "Pfahl", W(x, unten, z), oben - unten, 1.3, FARBE.HolzDunkel, M.Wood, true)
end

-- Steg-Fläche mit dunkler Blende rundum. x0..x1, z0..z1 lokal, Oberkante KAI_OBEN.
-- finger = Seitensteg am Kai: ohne Blende an der Kaiseite und mit etwas tieferer Blende (keine gleichen Unterkanten)
local function stegFlaeche(eltern, name: string, x0: number, x1: number, z0: number, z1: number, finger: boolean?)
	local mx, mz = (x0 + x1) / 2, (z0 + z1) / 2
	local bx, bz = x1 - x0, z1 - z0
	block(eltern, name, Vector3.new(bx, 1, bz), CFrame.new(W(mx, KAI_OBEN - 0.5, mz)), FARBE.Holz, M.WoodPlanks, true)
	-- Blende 0,02 unter der Oberkante, damit die Flächen nicht flackern
	local bh = if finger then 1.26 else 1.2
	local by = KAI_OBEN - 0.02 - bh / 2
	if not finger then
		block(
			eltern,
			"Blende",
			Vector3.new(bx + 0.6, bh, 0.3),
			CFrame.new(W(mx, by, z0 - 0.15)),
			FARBE.HolzDunkel,
			M.Wood
		)
	end
	block(eltern, "Blende", Vector3.new(bx + 0.6, bh, 0.3), CFrame.new(W(mx, by, z1 + 0.15)), FARBE.HolzDunkel, M.Wood)
	-- Seitenblenden eines Fingers beginnen hinter der Kai-Blende
	local sz0 = if finger then z0 + 0.3 else z0
	for _, x in { x0 - 0.15, x1 + 0.15 } do
		block(
			eltern,
			"Blende",
			Vector3.new(0.3, bh, z1 - sz0),
			CFrame.new(W(x, by, (sz0 + z1) / 2)),
			FARBE.HolzDunkel,
			M.Wood
		)
	end
end

-- Anzeigetafel als Tor über dem Seitensteg. Gibt die Statuszeile zurück.
local function anzeigetafel(eltern, xf: number, z: number, art, nummer: number): TextLabel
	local m = modell("Anzeigetafel" .. nummer, eltern)
	local farbe: Color3 = art.farbe
	for _, s in { -1, 1 } do
		local x = xf + s * (FINGER_BREITE / 2 - 0.5)
		saeule(m, "Torpfosten", W(x, KAI_OBEN, z), 14.6, 0.9, farbe, nil, true)
		saeule(m, "Torsockel", W(x, KAI_OBEN, z), 1.0, 1.4, FARBE.Weiss, nil, true)
		kugel(m, "Torkugel", W(x, KAI_OBEN + 15.1, z), 1.3, FARBE.Weiss)
	end
	block(
		m,
		"Torbalken",
		Vector3.new(FINGER_BREITE + 0.2, 0.6, 0.6),
		CFrame.new(W(xf, KAI_OBEN + 14.2, z)),
		FARBE.Weiss
	)
	block(
		m,
		"Tafelrahmen",
		Vector3.new(8.4, 4.8, 0.3),
		CFrame.new(W(xf, KAI_OBEN + 11.4, z + 0.12)),
		FARBE.Gold,
		M.Metal
	)
	local tafel = block(m, "Tafel", Vector3.new(8, 4.4, 0.3), CFrame.new(W(xf, KAI_OBEN + 11.4, z)), FARBE.Nacht)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "Anzeige"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0
	gui.Brightness = 1.2
	-- Nummer im Kreis links
	local nr = Instance.new("TextLabel")
	nr.Name = "Nummer"
	nr.AnchorPoint = Vector2.new(0, 0.5)
	nr.Position = UDim2.new(0, 14, 0.3, 0)
	nr.Size = UDim2.fromOffset(84, 84)
	nr.BackgroundColor3 = farbe
	nr.Text = tostring(nummer)
	nr.TextScaled = true
	nr.Font = Enum.Font.FredokaOne
	nr.TextColor3 = FARBE.Nacht
	nr.Parent = gui
	local rund = Instance.new("UICorner")
	rund.CornerRadius = UDim.new(0.5, 0)
	rund.Parent = nr
	local name = Instance.new("TextLabel")
	name.Name = "Name"
	name.Position = UDim2.new(0, 110, 0.05, 0)
	name.Size = UDim2.new(1, -124, 0.48, 0)
	name.BackgroundTransparency = 1
	name.Text = art.name
	name.TextScaled = true
	name.Font = Enum.Font.FredokaOne
	name.TextColor3 = farbe
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.Parent = gui
	local linie = Instance.new("Frame")
	linie.Name = "Linie"
	linie.Position = UDim2.new(0.04, 0, 0.58, 0)
	linie.Size = UDim2.new(0.92, 0, 0, 4)
	linie.BackgroundColor3 = farbe
	linie.BorderSizePixel = 0
	linie.Parent = gui
	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.Position = UDim2.new(0.04, 0, 0.64, 0)
	status.Size = UDim2.new(0.92, 0, 0.3, 0)
	status.BackgroundTransparency = 1
	status.Text = "Leer – steig ein!"
	status.TextScaled = true
	status.Font = Enum.Font.FredokaOne
	status.TextColor3 = FARBE.Weiss
	status.Parent = gui
	gui.Parent = tafel
	-- Rückseite (zur Fähre hin): nur der Name
	schrift(tafel, art.name, farbe, Enum.NormalId.Back)
	alsGanzes(m)
	return status
end

-- Gangway vom Seitensteg aufs Deck: füllt genau den Spalt zwischen Steg und Bordkante, Oberkante bündig
-- mit Steg und Deck (keine Stufe). Sie endet 0,04 vor dem Rumpf, damit die ablegende Fähre frei vorbeigleitet.
local function gangway(eltern, xFaehre: number, zWelt: number)
	local m = modell("Gangway", eltern)
	local x0 = xFaehre - FAEHRE_BREITE / 2 - FAEHRE_SPALT
	local x1 = xFaehre - FAEHRE_BREITE / 2 - 0.04
	local breite = GANGWAY_LUECKE - 1
	block(
		m,
		"Gangway",
		Vector3.new(x1 - x0, 0.3, breite),
		CFrame.new(W((x0 + x1) / 2, KAI_OBEN - 0.15, zWelt)),
		FARBE.HolzHell,
		M.WoodPlanks,
		true
	)
	-- weiße Kanten (Deko) reichen ein Stück auf den Steg
	local k0 = x0 - 1.4
	for _, s in { -1, 1 } do
		block(
			m,
			"Gangwaykante",
			Vector3.new(x1 - k0, 0.16, 0.3),
			CFrame.new(W((k0 + x1) / 2, KAI_OBEN + 0.08, zWelt + s * (breite / 2 - 0.15))),
			FARBE.Weiss
		)
		-- Pfosten auf dem Steg, neben der Gangway
		local p = W(x0 - 0.5, KAI_OBEN, zWelt + s * (breite / 2 + 0.55))
		saeule(m, "Gangwaypfosten", p, 2.6, 0.5, FARBE.Weiss, nil, true)
		kugel(m, "Knauf", p + Vector3.new(0, 2.75, 0), 0.6, FARBE.Gold, M.Metal)
	end
	return m
end

-- Baut Kai, Seitenstege und Fähren. Gibt die Liste der Fähren (Typ Faehre) zurück.
local function baueKaiUndFaehren(lobby: Folder, n: number): { Faehre }
	local kai = modell("Kai", lobby)
	local halbX = kaiHalbX(n)
	stegFlaeche(kai, "Kai", -halbX, halbX, KAI_Z0, KAI_Z1)
	-- Pfähle unter dem Kai (an der Nordkante nur dort, wo kein Sand mehr ist)
	local x = -halbX + 1
	while x <= halbX - 0.9 do
		pfahl(kai, x, KAI_Z1 - 0.7)
		if math.abs(x) > 14 then
			pfahl(kai, x, KAI_Z0 + 0.7)
		end
		x += (2 * halbX - 2) / math.max(1, math.round((2 * halbX - 2) / 9))
	end

	local faehren: { Faehre } = {}
	local fingerXs = {}
	for i = 1, n do
		table.insert(fingerXs, faehreX(i, n) - FAEHRE_BREITE / 2 - FAEHRE_SPALT - FINGER_BREITE / 2)
	end
	-- Aussichtssteg östlich der letzten Fähre
	table.insert(fingerXs, faehreX(n, n) + FAEHRE_BREITE / 2 + FAEHRE_SPALT + FINGER_BREITE / 2)

	for k, xf in fingerXs do
		local steg = modell(if k <= n then "Liegeplatz" .. k else "Aussichtssteg", kai)
		stegFlaeche(steg, "Seitensteg", xf - FINGER_BREITE / 2, xf + FINGER_BREITE / 2, KAI_Z1, FINGER_Z1, true)
		for _, z in { KAI_Z1 + 7, KAI_Z1 + 15, KAI_Z1 + 22, FINGER_Z1 - 0.7 } do
			pfahl(steg, xf - FINGER_BREITE / 2 + 0.7, z)
			pfahl(steg, xf + FINGER_BREITE / 2 - 0.7, z)
		end
		-- Fender an der Seite zur Fähre (Ostseite), Poller vorn und hinten
		for _, z in { KAI_Z1 + 6, KAI_Z1 + 14, FINGER_Z1 - 2 } do
			saeule(steg, "Fender", W(xf + FINGER_BREITE / 2 + 0.66, KAI_OBEN - 2.2, z), 1.8, 0.7, FARBE.Nacht)
		end
		poller(steg, W(xf + FINGER_BREITE / 2 - 0.9, KAI_OBEN, KAI_Z1 + 3))
		poller(steg, W(xf + FINGER_BREITE / 2 - 0.9, KAI_OBEN, FINGER_Z1 - 1.0))
	end

	for i = 1, n do
		local art = FAEHREN_ARTEN[i]
		local xi = faehreX(i, n)
		local xf = fingerXs[i]
		-- Rahmen der Fähre: um 180 Grad gedreht, damit der Bug (lokal -Z) aufs offene Meer (+Z) zeigt
		local rahmen = CFrame.new(W(xi, 0, FAEHRE_MITTE_Z)) * CFrame.Angles(0, math.pi, 0)
		local boot, deck, anzahl = baueFaehre(lobby, i, art, rahmen)
		if anzahl > 180 then
			warn(string.format("[LobbyBau] %s hat %d Teile (Budget 180)", art.name, anzahl))
		end
		local zGangway = FAEHRE_MITTE_Z - GANGWAY_Z
		gangway(kai, xi, zGangway)
		local schild = anzeigetafel(kai, xf, KAI_Z1 + 0.6, art, i)
		local stegPos = W(xf, KAI_OBEN, zGangway)
		local basis = boot:GetPivot()
		boot:SetAttribute("Nummer", i)
		boot:SetAttribute("Name", art.name)
		boot:SetAttribute("Basis", basis)
		boot:SetAttribute("Zustand", "Wartet")
		boot:SetAttribute("Plaetze", 0)
		boot:SetAttribute("MaxPlaetze", zaehler.maxSpieler)
		boot:SetAttribute("Abfahrt", 0)
		boot:SetAttribute("Fahrt", 0)
		boot:SetAttribute("Kapitaen", 0)
		markiere(boot, "LobbyFaehre")
		table.insert(faehren, {
			Nummer = i,
			Name = art.name,
			Farbe = art.farbe,
			Boot = boot,
			Deck = deck,
			DeckGroesse = DECK_BOX,
			Steg = CFrame.lookAt(stegPos, stegPos - Vector3.xAxis),
			Schild = schild,
		})
	end
	return faehren
end

----------------------------------------------------------------------
-- Vorplatz, Weg zum Kai, Bogen "JELLY HARBOR"
----------------------------------------------------------------------

local function bauePlatz(lobby: Folder)
	local platz = modell("Vorplatz", lobby)
	local c = PLATZ_MITTE
	-- Bordstein, Pflaster und Mosaik (jede Schicht etwas höher, damit nichts flackert)
	saeule(
		platz,
		"Bordstein",
		W(c.X, SAND_OBEN - 0.6, c.Z),
		KAI_OBEN - 0.1 - (SAND_OBEN - 0.6),
		(PLATZ_RADIUS + 0.7) * 2,
		FARBE.Weiss,
		M.Concrete,
		true
	)
	saeule(
		platz,
		"Pflaster",
		W(c.X, SAND_OBEN - 0.4, c.Z),
		KAI_OBEN - (SAND_OBEN - 0.4),
		PLATZ_RADIUS * 2,
		Color3.fromRGB(240, 226, 204),
		M.Cobblestone,
		true
	)
	saeule(
		platz,
		"Mosaikring",
		W(c.X, KAI_OBEN - 0.16, c.Z),
		0.2,
		24,
		Color3.fromRGB(255, 190, 206),
		M.SmoothPlastic,
		true
	)
	saeule(
		platz,
		"Mosaik",
		W(c.X, KAI_OBEN - 0.13, c.Z),
		0.2,
		21.6,
		Color3.fromRGB(250, 242, 228),
		M.SmoothPlastic,
		true
	)
	-- Windrose: acht Spitzen aus je zwei flachen Keilen (eine Hälfte hell, eine dunkel)
	for k = 0, 7 do
		local haupt = k % 2 == 0
		local laenge = if haupt then 8.2 else 5.0
		local halb = if haupt then 1.5 else 1.0
		local y = if haupt then KAI_OBEN + 0.02 else KAI_OBEN
		local rahmen = CFrame.new(W(c.X, y, c.Z)) * CFrame.Angles(0, k * math.pi / 4, 0)
		for _, sx in { -1, 1 } do
			local farbe = if haupt
				then (if sx < 0 then FARBE.SchildBlau else Color3.fromRGB(150, 206, 240))
				else (if sx < 0 then FARBE.Gold else Color3.fromRGB(255, 232, 160))
			dreieck(
				platz,
				"Windrose",
				rahmen,
				Vector3.zero,
				Vector3.new(0, 0, -1),
				laenge,
				Vector3.new(sx, 0, 0),
				halb,
				0.2,
				farbe,
				M.SmoothPlastic,
				true
			)
		end
	end
	-- Die Mitte deckt die Stelle, an der sich die vier Hauptspitzen überlappen (bis 1,8 von der Mitte)
	saeule(platz, "Windrosenmitte", W(c.X, KAI_OBEN - 0.04, c.Z), 0.2, 4.0, FARBE.Koralle, M.SmoothPlastic, true)
	-- Weg vom Platz zum Kai (Holz, 0,05 tiefer als Platz und Kai)
	local wegZ0, wegZ1 = c.Z + PLATZ_RADIUS - 2, KAI_Z0 + 1
	block(
		platz,
		"Weg",
		Vector3.new(WEG_HALB * 2, 1, wegZ1 - wegZ0),
		CFrame.new(W(0, KAI_OBEN - 0.55, (wegZ0 + wegZ1) / 2)),
		FARBE.Holz,
		M.WoodPlanks,
		true
	)
	for _, s in { -1, 1 } do
		block(
			platz,
			"Wegkante",
			Vector3.new(0.4, 1.0, KAI_Z0 - 0.3 - (wegZ0 + 0.75)),
			CFrame.new(W(s * (WEG_HALB + 0.2), KAI_OBEN - 0.62, (wegZ0 + 0.75 + KAI_Z0 - 0.3) / 2)),
			FARBE.HolzDunkel,
			M.Wood
		)
	end

	-- Bänke und Blumenkästen am Nordrand, mit Blick zur Platzmitte
	local function amRand(grad: number, r: number): Vector3
		local w = math.rad(grad)
		return W(c.X + math.cos(w) * r, KAI_OBEN, c.Z + math.sin(w) * r)
	end
	for i, grad in { -150, -110, -70, -30 } do
		local p = amRand(grad, 16.6)
		bank(
			platz,
			CFrame.lookAt(p, W(c.X, KAI_OBEN, c.Z)),
			if i % 2 == 0 then FARBE.HolzHell else Color3.fromRGB(150, 206, 240)
		)
	end
	for i, grad in { -170, -130, -50, -10 } do
		local p = amRand(grad, 17.6)
		blumenkasten(platz, CFrame.lookAt(p, W(c.X, KAI_OBEN, c.Z)), 3.6, i)
	end
	-- Laternen an den Ecken zum Weg und hinten
	for _, eintrag in { { 52, true }, { 128, true }, { -90, false } } do
		laterne(platz, amRand(eintrag[1], 17.4), eintrag[2])
	end
	return platz
end

-- Säule aus Wackelpudding-Schichten mit Sahne-Ringen. unten = Fußpunkt auf dem Sand.
local function puddingSaeule(eltern, unten: Vector3, hoehe: number)
	local farben = {
		Color3.fromRGB(255, 150, 180),
		Color3.fromRGB(130, 222, 190),
		Color3.fromRGB(255, 222, 110),
		Color3.fromRGB(150, 176, 250),
	}
	block(
		eltern,
		"Saeulensockel",
		Vector3.new(3.8, 1.6, 3.8),
		CFrame.new(unten + Vector3.new(0, 0.6, 0)),
		FARBE.SteinHell,
		M.Cobblestone,
		true
	)
	local y = 1.4
	local schicht = (hoehe - y) / 4
	for i, farbe in farben do
		local p = saeule(eltern, "Pudding", unten + Vector3.new(0, y, 0), schicht, 3.0, farbe, M.SmoothPlastic, true)
		p.Transparency = 0.12
		p.Reflectance = 0.08
		y += schicht
		if i < #farben then
			saeule(eltern, "Sahnering", unten + Vector3.new(0, y - 0.22, 0), 0.44, 3.3, FARBE.Weiss)
		end
	end
	saeule(eltern, "Saeulenkopf", unten + Vector3.new(0, hoehe, 0), 0.6, 3.8, FARBE.Weiss, nil, true)
	return unten + Vector3.new(0, hoehe + 0.6, 0)
end

-- Windrädchen, das sich dreht (Tag Dreht, Achse waagerecht nach Norden). fuss = Fußpunkt des Stabs.
local function windrad(eltern, fuss: Vector3, farben: { Color3 })
	local m = modell("Windrad", eltern)
	local mitte = fuss + Vector3.new(0, 2.6, -0.3)
	saeule(eltern, "Windradstab", fuss, 2.6, 0.22, FARBE.Weiss)
	for k = 0, 3 do
		local cf = CFrame.new(mitte) * CFrame.Angles(0, 0, k * math.pi / 2)
		dreieck(
			m,
			"Fluegel",
			cf,
			Vector3.new(0, 0, 0),
			Vector3.new(0, 1, 0),
			1.3,
			Vector3.new(1, 0, 0),
			1.3,
			0.08,
			farben[k % #farben + 1]
		)
	end
	kugel(m, "Nabe", mitte + Vector3.new(0, 0, -0.1), 0.35, FARBE.Gold, M.Metal)
	-- feste Achse vom Stab bis in die Nabe (dreht sich nicht mit, ist aber rund um die Drehachse)
	stab(
		eltern,
		"Windradachse",
		Vector3.new(mitte.X, mitte.Y - 0.08, fuss.Z),
		mitte + Vector3.new(0, -0.08, -0.12),
		0.12,
		FARBE.Weiss,
		nil,
		"Zylinder"
	)
	m:SetAttribute("Mitte", mitte)
	m:SetAttribute("Achse", Vector3.new(0, 0, 1))
	m:SetAttribute("Grad", -120)
	alsGanzes(m)
	markiere(m, "Dreht")
	return m
end

-- Großer Bogen über dem Weg: zwei Puddingsäulen, oben das Schild "JELLY HARBOR", darunter "Wackelkai"
local function baueBogen(lobby: Folder)
	local bogen = modell("Bogen", lobby)
	local z = BOGEN_Z
	local saeuleX = WEG_HALB + 3
	local hoehe = 11
	local kopf
	for _, s in { -1, 1 } do
		kopf = puddingSaeule(bogen, W(s * saeuleX, SAND_OBEN, z), hoehe)
	end
	local unten = kopf.Y -- Oberkante der Säulenköpfe
	local hb = 7.6 -- Höhe des Schilds
	local yb = unten + hb / 2
	local laenge = 2 * saeuleX + 2
	-- Pillenform: Mittelstück und runde Enden. Gold etwas dünner, damit es rundum als Rand vorsteht.
	block(bogen, "Schildrand", Vector3.new(laenge, hb + 0.7, 0.8), CFrame.new(W(0, yb, z)), FARBE.Gold, M.Metal, true)
	local schild =
		block(bogen, "Schild", Vector3.new(laenge, hb, 1.3), CFrame.new(W(0, yb, z)), FARBE.SchildBlau, nil, true)
	for _, s in { -1, 1 } do
		teil(
			bogen,
			"Schildrand",
			"Zylinder",
			Vector3.new(0.78, hb + 0.7, hb + 0.7), -- etwas dünner als der Rand: keine gleichen Flächen
			CFrame.new(W(s * laenge / 2, yb, z)) * CFrame.Angles(0, math.pi / 2, 0),
			FARBE.Gold,
			M.Metal,
			true
		)
		teil(
			bogen,
			"Schild",
			"Zylinder",
			Vector3.new(1.34, hb, hb),
			CFrame.new(W(s * laenge / 2, yb, z)) * CFrame.Angles(0, math.pi / 2, 0),
			FARBE.SchildBlau,
			nil,
			true
		)
	end
	-- Vorn "JELLY HARBOR" und darunter ein rosa Band "Wackelkai", hinten "Gute Fahrt!"
	for _, eintrag in { { Enum.NormalId.Front, "Wackelkai" }, { Enum.NormalId.Back, "Gute Fahrt!" } } do
		local t = schrift(schild, "JELLY HARBOR", FARBE.Weiss, eintrag[1], Color3.fromRGB(30, 44, 90))
		t.Size = UDim2.fromScale(0.96, 0.5)
		t.Position = UDim2.fromScale(0.02, 0.06)
		local gui = t.Parent
		local band = Instance.new("Frame")
		band.Name = "Band"
		band.AnchorPoint = Vector2.new(0.5, 0)
		band.Position = UDim2.fromScale(0.5, 0.6)
		band.Size = UDim2.fromScale(0.5, 0.32)
		band.BackgroundColor3 = FARBE.Koralle
		band.BorderSizePixel = 0
		band.Parent = gui
		local rund = Instance.new("UICorner")
		rund.CornerRadius = UDim.new(0.5, 0)
		rund.Parent = band
		local unter = Instance.new("TextLabel")
		unter.Name = "Untertitel"
		unter.AnchorPoint = Vector2.new(0.5, 0)
		unter.Position = UDim2.fromScale(0.5, 0.62)
		unter.Size = UDim2.fromScale(0.44, 0.28)
		unter.BackgroundTransparency = 1
		unter.Text = eintrag[2]
		unter.TextScaled = true
		unter.Font = Enum.Font.FredokaOne
		unter.TextColor3 = FARBE.Weiss
		unter.Parent = gui
	end
	-- Kirsche mit Sahne obendrauf (Möwenplatz) und zwei Windrädchen an den Enden
	local oben = yb + hb / 2
	for k = 0, 4 do
		local wk = k * math.pi * 2 / 5
		kugel(bogen, "Sahne", W(math.cos(wk) * 0.9, oben + 0.5, z + math.sin(wk) * 0.5), 1.5, FARBE.Weiss)
	end
	kugel(bogen, "Sahne", W(0, oben + 1.3, z), 1.6, FARBE.Weiss)
	local kirsche = kugel(bogen, "Kirsche", W(0, oben + 2.4, z), 1.7, Color3.fromRGB(226, 40, 70))
	markiere(kirsche, "Moewenplatz")
	stab(
		bogen,
		"Kirschstiel",
		W(0, oben + 3.1, z),
		W(0.5, oben + 4.4, z),
		0.18,
		Color3.fromRGB(110, 150, 70),
		nil,
		"Zylinder"
	)
	teil(
		bogen,
		"Kirschblatt",
		"Ei",
		Vector3.new(1.1, 0.15, 0.6),
		CFrame.new(W(0.9, oben + 4.2, z)) * CFrame.Angles(0, 0, 0.4),
		Color3.fromRGB(110, 190, 90)
	)
	for _, s in { -1, 1 } do
		windrad(
			bogen,
			W(s * (laenge / 2 - 1.2), oben, z),
			{ FARBE.Koralle, FARBE.Gold, Color3.fromRGB(130, 222, 190), FARBE.Himmel }
		)
	end
	-- Kirmes-Birnen vorn rund um das Schild, auf dem goldenen Rand. Tagsüber kleine gelbe Punkte,
	-- abends leuchten sie (Tag Nachtlicht, ohne eigenes Licht). Ausgelassen, wo Sahne oder Säulen davor sind.
	local randR = hb / 2 + 0.17
	local function birne(x: number, y: number)
		local b = kugel(bogen, "Birne", W(x, yb + y, z - 0.58), 0.45, FARBE.Lampe)
		nachtlicht(b)
	end
	local stuecke = math.floor(laenge / 2.2)
	for i = 0, stuecke do
		local x = -laenge / 2 + i * laenge / stuecke
		if math.abs(x) > 1.5 then
			birne(x, randR)
		end
		if math.abs(math.abs(x) - saeuleX) > 2.3 then
			birne(x, -randR)
		end
	end
	for _, s in { -1, 1 } do
		for k = 1, 5 do
			local w = k / 6 * math.pi
			birne(s * (laenge / 2 + math.sin(w) * randR), math.cos(w) * randR)
		end
	end

	alsGanzes(bogen)
	return bogen
end

-- Tafel "So geht's" auf zwei Pfosten mit kleinem Dach. fuss = Mitte am Boden, blick = wohin die Schrift zeigt.
local function soGehts(lobby: Folder, fuss: Vector3, blickZiel: Vector3)
	local m = modell("SoGehts", lobby)
	local cf = CFrame.lookAt(fuss, Vector3.new(blickZiel.X, fuss.Y, blickZiel.Z))
	for _, s in { -1, 1 } do
		block(
			m,
			"Tafelpfosten",
			Vector3.new(0.6, 8.6, 0.6),
			cf * CFrame.new(s * 4.7, 4.3, 0.2),
			FARBE.HolzDunkel,
			M.Wood,
			true
		)
	end
	block(m, "Tafelrahmen", Vector3.new(9.8, 6.6, 0.4), cf * CFrame.new(0, 5.2, 0.2), FARBE.Holz, M.Wood, true)
	local tafel = block(m, "Tafel", Vector3.new(9.2, 6.0, 0.3), cf * CFrame.new(0, 5.2, 0.0), FARBE.Creme)
	for _, s in { -1, 1 } do
		block(
			m,
			"Tafeldach",
			Vector3.new(5.6 - (s + 1) * 0.05, 0.3, 1.8 + s * 0.04),
			cf * CFrame.new(s * 2.5, 8.95, 0.2) * CFrame.Angles(0, 0, -s * 0.38),
			FARBE.Koralle
		)
	end
	kugel(m, "Dachknauf", (cf * CFrame.new(0, 9.85, 0.2)).Position, 0.6, FARBE.Gold, M.Metal)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "Anleitung"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0.4
	local function zeile(text: string, y: number, h: number, farbe: Color3, links: boolean)
		local l = Instance.new("TextLabel")
		l.Name = "Zeile"
		l.Position = UDim2.fromScale(0.06, y)
		l.Size = UDim2.fromScale(0.88, h)
		l.BackgroundTransparency = 1
		l.Text = text
		l.TextScaled = true
		l.Font = Enum.Font.FredokaOne
		l.TextColor3 = farbe
		l.TextXAlignment = if links then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
		l.Parent = gui
	end
	zeile("So geht's", 0.05, 0.2, FARBE.Koralle, false)
	zeile("1. Steig in eine Fähre.", 0.3, 0.13, FARBE.Nacht, true)
	-- Zahl aus Config.Lobby.MaxSpieler (in LobbyBau.bauen gesetzt, bevor das Schild gebaut wird)
	local plaetze = zaehler.maxSpieler
	zeile(
		string.format("2. Höchstens %d %s pro Fähre.", plaetze, if plaetze == 1 then "Glibb" else "Glibbs"),
		0.46,
		0.13,
		FARBE.Nacht,
		true
	)
	zeile("3. Freunde? Steigt zusammen ein!", 0.62, 0.13, FARBE.Nacht, true)
	zeile("Wer zuerst an Bord ist, ist Kapitän.", 0.8, 0.11, FARBE.SchildBlau, false)
	gui.Parent = tafel
	return m
end

----------------------------------------------------------------------
-- Fährhaus mit Uhr, Fahrkartenschalter und Markise
----------------------------------------------------------------------

local FAEHRHAUS = Vector3.new(28, 0, 4) -- Mitte (lokal), die Vorderseite mit dem Schalter zeigt nach Westen

local function baueFaehrhaus(lobby: Folder)
	local m = modell("Faehrhaus", lobby)
	-- Rahmen: lokal -Z = Vorderseite (nach Westen)
	local F = CFrame.lookAt(W(FAEHRHAUS.X, KAI_OBEN, FAEHRHAUS.Z), W(FAEHRHAUS.X - 1, KAI_OBEN, FAEHRHAUS.Z))
	local function LC(x: number, y: number, z: number): CFrame
		return F * CFrame.new(x, y, z)
	end
	local wand = Color3.fromRGB(176, 214, 246)
	local dach = FARBE.Koralle
	local B, T, H = 9.6, 9.6, 6 -- Breite (lokal X), Tiefe (lokal Z), Wandhöhe
	block(m, "Sockel", Vector3.new(B + 0.8, 1.4, T + 0.8), LC(0, -0.7, 0), FARBE.SteinHell, M.Cobblestone, true)
	block(m, "Wand", Vector3.new(B, H, T), LC(0, H / 2, 0), wand, nil, true)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			block(
				m,
				"Eckleiste",
				Vector3.new(0.6, H - 0.34, 0.6),
				LC(sx * B / 2, (H - 0.34) / 2, sz * T / 2),
				FARBE.Weiss
			)
		end
	end
	block(m, "Traufleiste", Vector3.new(B + 0.6, 0.4, T + 0.6), LC(0, H - 0.1, 0), FARBE.Weiss)
	-- Satteldach, First entlang lokal Z (Giebel vorn mit der Uhr)
	local dachH = 3.6
	for _, s in { -1, 1 } do
		local cf = LC(s * (B / 4 + 0.35), H + 0.1 + dachH / 2, 0) * CFrame.Angles(0, -s * math.pi / 2, 0)
		teil(m, "Dach", "Keil", Vector3.new(T + 1.4, dachH, B / 2 + 0.7), cf, dach, nil, true)
	end
	teil(
		m,
		"First",
		"Zylinder",
		Vector3.new(T + 1.6, 0.8, 0.8),
		LC(0, H + 0.1 + dachH, 0) * CFrame.Angles(0, math.pi / 2, 0),
		FARBE.Weiss
	)
	-- Wetterfahne auf dem First (Möwenplatz)
	saeule(m, "Fahnenstange", LC(0, H + dachH + 0.4, 2.5).Position, 2.6, 0.18, FARBE.Metall)
	local knauf = kugel(m, "Fahnenknauf", LC(0, H + dachH + 3.1, 2.5).Position, 0.6, FARBE.Gold, M.Metal)
	markiere(knauf, "Moewenplatz")
	block(m, "Wetterfahne", Vector3.new(0.1, 0.7, 1.8), LC(0, H + dachH + 2.4, 3.3), FARBE.Gold, M.Metal)

	-- Uhr im vorderen Giebel (10 nach 10)
	local uhrY = H + 1.5
	local z0 = -T / 2 - 0.7 -- Giebelfläche vorn
	teil(
		m,
		"Uhrrand",
		"Zylinder",
		Vector3.new(0.3, 3.2, 3.2),
		LC(0, uhrY, z0 - 0.1) * CFrame.Angles(0, math.pi / 2, 0),
		FARBE.Gold,
		M.Metal
	)
	teil(
		m,
		"Zifferblatt",
		"Zylinder",
		Vector3.new(0.3, 2.7, 2.7),
		LC(0, uhrY, z0 - 0.2) * CFrame.Angles(0, math.pi / 2, 0),
		FARBE.Weiss
	)
	for k = 0, 3 do
		local w = k * math.pi / 2
		kugel(
			m,
			"Stundenpunkt",
			LC(math.cos(w) * 1.05, uhrY + math.sin(w) * 1.05, z0 - 0.38).Position,
			0.25,
			FARBE.Nacht
		)
	end
	block(
		m,
		"Stundenzeiger",
		Vector3.new(0.18, 0.75, 0.06),
		LC(0, uhrY, z0 - 0.4) * CFrame.Angles(0, 0, math.rad(60)) * CFrame.new(0, 0.38, 0),
		FARBE.Nacht
	)
	block(
		m,
		"Minutenzeiger",
		Vector3.new(0.14, 1.05, 0.06),
		LC(0, uhrY, z0 - 0.42) * CFrame.Angles(0, 0, math.rad(-60)) * CFrame.new(0, 0.52, 0),
		FARBE.Nacht
	)
	kugel(m, "Uhrmitte", LC(0, uhrY, z0 - 0.43).Position, 0.22, FARBE.Gold, M.Metal)

	-- Vorderseite: Schalterfenster mit Theke und Markise, Tür, Schild
	local vz = -T / 2
	block(m, "Schalterrahmen", Vector3.new(4.2, 2.8, 0.12), LC(-1.8, 3.2, vz - 0.04), FARBE.Weiss)
	fensterLicht(block(m, "Schalterfenster", Vector3.new(3.8, 2.4, 0.12), LC(-1.8, 3.2, vz - 0.1), FARBE.Glas, M.Glass))
	block(m, "Theke", Vector3.new(4.6, 0.3, 1.2), LC(-1.8, 1.85, vz - 0.6), FARBE.Holz, M.WoodPlanks, true)
	for k = 0, 5 do
		local x = -1.8 - 2.25 + 0.375 + k * 0.9
		block(
			m,
			"Markise",
			Vector3.new(0.9, 0.12, 2.0),
			LC(x, 5.0, vz - 0.9) * CFrame.Angles(math.rad(-22), 0, 0),
			if k % 2 == 0 then FARBE.Koralle else FARBE.Weiss,
			M.Fabric
		)
	end
	block(m, "Tuer", Vector3.new(2.4, 4.2, 0.14), LC(2.6, 2.1, vz - 0.05), FARBE.SchildBlau)
	kugel(m, "Tuerknauf", LC(1.8, 2.0, vz - 0.2).Position, 0.3, FARBE.Gold, M.Metal)
	local lampe = kugel(m, "Wandlampe", LC(4.15, 4.6, vz - 0.45).Position, 0.8, FARBE.Lampe)
	lampe.CastShadow = false
	nachtlicht(lampe, 22, 1.2)
	local schild = block(m, "Hausschild", Vector3.new(6.4, 1.1, 0.15), LC(0.4, 5.25, vz - 0.12), FARBE.Creme)
	schrift(schild, "Fährhaus", FARBE.SchildBlau)

	-- Fenster mit Läden an den anderen Seiten
	for _, seite in
		{
			{ x = B / 2, z = 0, gier = -math.pi / 2 },
			{ x = -B / 2, z = 0, gier = math.pi / 2 },
			{ x = 0, z = T / 2, gier = math.pi },
		}
	do
		local cf = LC(seite.x, 3.4, seite.z) * CFrame.Angles(0, seite.gier, 0)
		block(m, "Fensterrahmen", Vector3.new(2.8, 2.6, 0.12), cf * CFrame.new(0, 0, -0.04), FARBE.Weiss)
		fensterLicht(block(m, "Fenster", Vector3.new(2.4, 2.2, 0.12), cf * CFrame.new(0, 0, -0.1), FARBE.Glas, M.Glass))
		for _, s in { -1, 1 } do
			block(m, "Laden", Vector3.new(1.1, 2.4, 0.12), cf * CFrame.new(s * 2.0, 0, -0.08), FARBE.Koralle)
		end
	end
	alsGanzes(m)
	return m
end

----------------------------------------------------------------------
-- Deko auf Insel und Kai
----------------------------------------------------------------------

-- Wackelpudding-Denkmal: großer Pudding auf einem Teller mit Sahne und Kirsche. unten = Boden.
local function puddingDenkmal(eltern, unten: Vector3)
	local m = modell("Puddingdenkmal", eltern)
	saeule(m, "Sockel", unten - Vector3.new(0, 0.4, 0), 1.6, 7.4, FARBE.SteinHell, M.Cobblestone, true)
	saeule(m, "Teller", unten + Vector3.new(0, 1.2, 0), 0.5, 8.2, FARBE.Weiss, nil, true)
	local y = 1.7
	for i, eintrag in
		{
			{ 6.6, 2.2, Color3.fromRGB(255, 120, 150) },
			{ 5.6, 2.0, Color3.fromRGB(255, 160, 184) },
			{ 4.6, 1.8, Color3.fromRGB(255, 196, 210) },
		}
	do
		local p = saeule(m, "Pudding", unten + Vector3.new(0, y, 0), eintrag[2], eintrag[1], eintrag[3], nil, true)
		p.Transparency = 0.1
		p.Reflectance = 0.1
		y += eintrag[2]
		if i < 3 then
			saeule(m, "Sahnerand", unten + Vector3.new(0, y - 0.2, 0), 0.4, eintrag[1] - 0.6, FARBE.Weiss)
		end
	end
	for k = 0, 5 do
		local wk = k * math.pi / 3
		kugel(m, "Sahne", unten + Vector3.new(math.cos(wk) * 1.4, y + 0.3, math.sin(wk) * 1.4), 1.4, FARBE.Weiss)
	end
	kugel(m, "Sahne", unten + Vector3.new(0, y + 0.9, 0), 2.0, FARBE.Weiss)
	local kirsche = kugel(m, "Kirsche", unten + Vector3.new(0, y + 2.4, 0), 1.6, Color3.fromRGB(226, 40, 70))
	markiere(kirsche, "Moewenplatz")
	stab(
		m,
		"Kirschstiel",
		unten + Vector3.new(0, y + 3.1, 0),
		unten + Vector3.new(0.6, y + 4.2, 0.2),
		0.16,
		Color3.fromRGB(110, 150, 70),
		nil,
		"Zylinder"
	)
	return m
end

-- Sonnenschirm mit Handtuch. unten = Sandboden.
local function sonnenschirm(eltern, unten: Vector3, a: Color3, b: Color3, ohneTuch: boolean?)
	local m = modell("Sonnenschirm", eltern)
	saeule(m, "Schirmstock", unten - Vector3.new(0, 0.5, 0), 6.5, 0.25, FARBE.Weiss, nil, true)
	for k = 0, 5 do
		-- etwas verschiedene Höhe und Dicke je Bahn: keine gleichen Flächen in der Mitte
		local cf = CFrame.new(unten + Vector3.new(0, 5.6 + k * 0.012, 0))
			* CFrame.Angles(0, k * math.pi / 3, 0)
			* CFrame.Angles(math.rad(14), 0, 0)
		block(
			m,
			"Schirm",
			Vector3.new(2.5 - (k % 2) * 0.05, 0.12 + (k % 2) * 0.03, 4.2),
			cf * CFrame.new(0, 0, -2.0),
			if k % 2 == 0 then a else b,
			M.Fabric
		)
	end
	kugel(m, "Schirmspitze", unten + Vector3.new(0, 6.15, 0), 0.5, a)
	if not ohneTuch then
		block(
			m,
			"Handtuch",
			Vector3.new(3.2, 0.1, 6),
			CFrame.new(unten + Vector3.new(3.2, 0.05, 0.6)) * CFrame.Angles(0, 0.3, 0),
			b,
			M.Fabric
		)
	end
	return m
end

-- Sandburg. unten = Sandboden.
local function sandburg(eltern, unten: Vector3)
	local m = modell("Sandburg", eltern)
	local sand = Color3.fromRGB(236, 206, 150)
	block(m, "Burg", Vector3.new(5, 2.2, 5), CFrame.new(unten + Vector3.new(0, 0.8, 0)), sand, M.Sand)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			saeule(m, "Burgturm", unten + Vector3.new(sx * 2.5, -0.32, sz * 2.5), 3.6, 1.6, sand, M.Sand)
		end
	end
	saeule(m, "Hauptturm", unten + Vector3.new(0, 1.9, 0), 2.2, 2.2, sand, M.Sand)
	saeule(m, "Fahnenstock", unten + Vector3.new(0, 4.1, 0), 1.8, 0.1, FARBE.Weiss)
	block(
		m,
		"Fahne",
		Vector3.new(0.9, 0.6, 0.05),
		CFrame.new(unten + Vector3.new(0.45, 5.55, 0)),
		FARBE.Koralle,
		M.Fabric
	)
	return m
end

-- Liegestuhl. cf = Boden-Mitte, wer liegt, schaut nach lokal +Z (das Kopfende ist bei -Z).
local function liegestuhl(eltern, cf: CFrame, farbe: Color3)
	local m = modell("Liegestuhl", eltern)
	block(m, "Gestell", Vector3.new(2.2, 0.3, 4.2), cf * CFrame.new(0, 0.6, 0.6), FARBE.Weiss)
	for _, sx in { -1, 1 } do
		for _, sz in { -1.2, 2.4 } do
			block(m, "Stuhlbein", Vector3.new(0.25, 0.6, 0.25), cf * CFrame.new(sx * 0.95, 0.15, sz), FARBE.Weiss)
		end
	end
	block(m, "Liegeflaeche", Vector3.new(2.0, 0.12, 4.0), cf * CFrame.new(0, 0.81, 0.6), farbe, M.Fabric)
	block(
		m,
		"Lehne",
		Vector3.new(1.94, 0.15, 2.6),
		cf * CFrame.new(0, 1.6, -1.3) * CFrame.Angles(math.rad(40), 0, 0),
		farbe,
		M.Fabric
	)
	return m
end

-- Höhe der Sandinsel an (lokal x, z): oberste Terrain-Stufe, deren Kreis den Punkt enthält
local function inselHoehe(x: number, z: number): number
	local h = MEERESGRUND
	for _, schicht in INSEL_SCHICHTEN do
		for _, k in schicht.kreise do
			if (x - k[1]) ^ 2 + (z - k[2]) ^ 2 <= k[3] ^ 2 then
				h = math.max(h, schicht.oben)
			end
		end
	end
	return h
end

-- Seestern: fünf runde Arme und eine Mitte. pos = Sandoberfläche.
local function seestern(eltern, pos: Vector3, farbe: Color3, dreh: number)
	local m = modell("Seestern", eltern)
	for k = 0, 4 do
		local w = dreh + k * math.pi * 2 / 5
		local richtung = Vector3.new(math.cos(w), 0, math.sin(w))
		local mitte = pos + richtung * 0.62 + Vector3.new(0, 0.05, 0)
		teil(m, "Arm", "Ei", Vector3.new(0.5, 0.26, 1.35), CFrame.lookAt(mitte, mitte + richtung), farbe)
	end
	kugel(m, "Mitte", pos + Vector3.new(0, 0.08, 0), 0.72, farbe:Lerp(FARBE.Weiss, 0.25))
	return m
end

-- Muschel: flache Schale mit kleinem Buckel. pos = Sandoberfläche.
local function muschel(eltern, pos: Vector3, farbe: Color3, dreh: number)
	local m = modell("Muschel", eltern)
	local cf = CFrame.new(pos) * CFrame.Angles(0, dreh, 0)
	teil(m, "Schale", "Ei", Vector3.new(1.1, 0.5, 0.9), cf * CFrame.new(0, 0.1, 0), farbe)
	teil(m, "Buckel", "Ei", Vector3.new(0.5, 0.36, 0.4), cf * CFrame.new(0, 0.18, 0.38), farbe:Lerp(FARBE.Weiss, 0.4))
	return m
end

-- Wasserball mit zwei farbigen Bändern. pos = Sandoberfläche.
local function wasserball(eltern, pos: Vector3, a: Color3, b: Color3, dreh: number)
	local m = modell("Wasserball", eltern)
	local mitte = pos + Vector3.new(0, 0.72, 0)
	local cf = CFrame.new(mitte) * CFrame.Angles(0, dreh, 0.3)
	kugel(m, "Ball", mitte, 1.6, FARBE.Weiss)
	teil(m, "Band", "Zylinder", Vector3.new(0.5, 1.62, 1.62), cf, a)
	teil(m, "Band", "Zylinder", Vector3.new(0.5, 1.64, 1.64), cf * CFrame.Angles(0, math.pi / 2, 0), b)
	return m
end

-- Eiswagen "Glibber-Eis". cf = Boden in der Mitte, Verkaufsseite (mit Schild) nach lokal -Z.
local function eiswagen(eltern, cf: CFrame)
	local m = modell("Eiswagen", eltern)
	local minz = Color3.fromRGB(150, 226, 200)
	local rosa = Color3.fromRGB(255, 170, 196)
	local function L(x: number, y: number, z: number): CFrame
		return cf * CFrame.new(x, y, z)
	end
	block(m, "Wagenkasten", Vector3.new(5, 2.4, 2.8), L(0, 2.2, 0), minz, nil, true)
	block(m, "Wagenstreifen", Vector3.new(5.1, 0.3, 2.9), L(0, 3.0, 0), FARBE.Weiss)
	block(m, "Theke", Vector3.new(5.6, 0.25, 3.2), L(0, 3.525, 0), FARBE.Creme, nil, true)
	local tafel = block(m, "Eisschild", Vector3.new(4.2, 1.1, 0.1), L(0, 2.05, -1.44), FARBE.Creme)
	schrift(tafel, "Glibber-Eis", FARBE.Koralle, Enum.NormalId.Front)
	-- Räder an beiden Enden, Schiebegriff hinten links
	for _, s in { -1, 1 } do
		teil(m, "Rad", "Zylinder", Vector3.new(0.3, 1.8, 1.8), L(s * 2.64, 0.86, 0.3), FARBE.Nacht)
		teil(m, "Radkappe", "Zylinder", Vector3.new(0.2, 0.6, 0.6), L(s * 2.85, 0.86, 0.3), FARBE.Gold)
		block(m, "Griffarm", Vector3.new(0.8, 0.16, 0.16), L(-2.85, 2.9, s * 1.0), FARBE.Weiss)
	end
	teil(m, "Griff", "Zylinder", Vector3.new(2.4, 0.22, 0.22), L(-3.3, 2.9, 0) * CFrame.Angles(0, math.pi / 2, 0), rosa)
	-- Gestreiftes Dach auf zwei Stangen, vorn mit runden Bommeln
	for _, s in { -1, 1 } do
		stab(m, "Dachstange", (L(s * 2.3, 3.6, 0.9)).Position, (L(s * 2.3, 7.3, 0.9)).Position, 0.2, FARBE.Weiss)
	end
	for k = 0, 3 do
		local x = -2.25 + k * 1.5
		local farbe = if k % 2 == 0 then FARBE.Koralle else FARBE.Weiss
		block(m, "Dach", Vector3.new(1.5, 0.2, 3.6), L(x, 7.35, 0.2), farbe)
		kugel(m, "Bommel", (L(x, 7.05, -1.6)).Position, 0.55, if k % 2 == 0 then FARBE.Weiss else FARBE.Koralle)
	end
	-- Riesiges Eis auf dem Dach
	teil(m, "Waffel", "Zylinder", Vector3.new(1.5, 1.0, 1.0), L(0, 8.2, 0.2) * AUFRECHT, FARBE.Gold)
	kugel(m, "Kugel", (L(0, 9.35, 0.2)).Position, 1.7, rosa)
	kugel(m, "Kugel", (L(0.1, 10.5, 0.2)).Position, 1.4, minz)
	kugel(m, "Kirsche", (L(0.15, 11.35, 0.2)).Position, 0.55, FARBE.Rot)
	-- Zwei Eisbecher auf der Theke
	for i, x in { -1.6, 1.7 } do
		saeule(m, "Becher", (L(x, 3.65, -0.6)).Position, 0.5, 0.6, FARBE.Weiss)
		kugel(m, "Eiskugel", (L(x, 4.25, -0.6)).Position, 0.62, if i == 1 then rosa else FARBE.Gold)
	end
	alsGanzes(m)
	return m
end

-- Taurolle auf dem Steg. pos = Stegoberkante.
local function taurolle(eltern, pos: Vector3)
	local tau = Color3.fromRGB(226, 200, 150)
	saeule(eltern, "Taurolle", pos, 0.32, 1.9, tau, M.Fabric)
	saeule(eltern, "Taurolle", pos + Vector3.new(0, 0.3, 0), 0.32, 1.7, tau:Lerp(FARBE.Weiss, 0.2), M.Fabric)
	saeule(eltern, "Taurolle", pos + Vector3.new(0, 0.6, 0), 0.3, 1.4, tau, M.Fabric)
	saeule(eltern, "Taukern", pos + Vector3.new(0, 0.02, 0), 0.98, 0.6, FARBE.HolzDunkel, M.Wood)
end

-- Felsen am Ufer als Terrain-Kugeln (kosten keine Teile). Lokal x, z, Radius, Mitte y.
local UFERFELSEN = {
	{ 58, -8, 3.2, -0.6 },
	{ 60.5, -4.5, 2.2, -0.8 },
	{ -58.5, -30, 3.4, -0.6 },
	{ -55, -34.5, 2.2, -0.8 },
	{ -30, -57, 3.0, -0.8 },
	{ 30, -57.5, 2.6, -0.8 },
	{ 33.5, -55, 1.8, -0.6 },
	{ -59, 6, 2.6, -0.8 },
}

-- Hochsitz der Strandwache. cf = Sand in der Mitte, Blick (Vorderseite) nach lokal -Z.
local function strandwache(eltern, cf: CFrame)
	local m = modell("Strandwache", eltern)
	local function L(x: number, y: number, z: number): CFrame
		return cf * CFrame.new(x, y, z)
	end
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			block(m, "Bein", Vector3.new(0.4, 4.6, 0.4), L(sx * 1.4, 2.2, sz * 1.4), FARBE.Weiss, nil, true)
			block(m, "Dachpfosten", Vector3.new(0.26, 2.3, 0.26), L(sx * 1.75, 6.95, sz * 1.6), FARBE.Weiss)
		end
	end
	block(m, "Plattform", Vector3.new(3.8, 0.3, 3.8), L(0, 4.65, 0), FARBE.HolzHell, M.WoodPlanks, true)
	local front = block(m, "Bruestung", Vector3.new(3.8, 1.1, 0.2), L(0, 5.35, -1.78), FARBE.Koralle)
	for _, sx in { -1, 1 } do
		block(m, "Bruestung", Vector3.new(0.2, 1.1, 3.36), L(sx * 1.75, 5.35, 0), FARBE.Koralle)
	end
	schrift(front, "Strandwache", FARBE.Weiss, Enum.NormalId.Front)
	block(m, "Wachdach", Vector3.new(4.6, 0.3, 4.6), L(0, 8.25, 0), FARBE.Weiss)
	block(m, "Wachdachrand", Vector3.new(4.8, 0.2, 4.8), L(0, 8.0, 0), FARBE.Koralle)
	-- Leiter hinten
	for _, sx in { -1, 1 } do
		stab(m, "Leiterholm", (L(sx * 0.6, -0.1, 3.3)).Position, (L(sx * 0.6, 4.75, 1.85)).Position, 0.16, FARBE.Weiss)
	end
	for k = 1, 4 do
		local t = k / 5
		block(m, "Sprosse", Vector3.new(1.3, 0.12, 0.16), L(0, -0.1 + 4.85 * t, 3.3 - 1.45 * t), FARBE.Weiss)
	end
	-- Fahne auf dem Dach
	stab(
		m,
		"Fahnenstange",
		(L(1.6, 8.3, 1.6)).Position,
		(L(1.6, 11.2, 1.6)).Position,
		0.14,
		FARBE.Weiss,
		nil,
		"Zylinder"
	)
	block(m, "Wachfahne", Vector3.new(0.06, 0.9, 1.4), L(1.6, 10.7, 0.88), FARBE.Rot, M.Fabric)
	alsGanzes(m)
	return m
end

-- Strand: Eiswagen, Seesterne, Muscheln, Wasserbälle und Uferfelsen
local function baueStrandDeko(lobby: Folder)
	local strand = modell("Strand", lobby)
	local terrain = Workspace.Terrain
	for _, f in UFERFELSEN do
		sicher("Uferfelsen", function()
			terrain:FillBall(W(f[1], f[4], f[2]), f[3], M.Rock)
		end)
	end
	local blick = W(PLATZ_MITTE.X, SAND_OBEN, PLATZ_MITTE.Z)
	local wagenPos = W(24, SAND_OBEN, -9)
	eiswagen(strand, CFrame.lookAt(wagenPos, Vector3.new(blick.X, wagenPos.Y, blick.Z)))
	local sternFarben = { Color3.fromRGB(255, 150, 120), Color3.fromRGB(250, 122, 134), Color3.fromRGB(255, 196, 96) }
	local sterne = {
		{ 57.3, 2.9 },
		{ -61, -18 },
		{ -36.8, -48.9 },
		{ 8.2, -64.3 },
		{ 53.1, -37.3 },
		{ -21, -54.4 },
		{ 32.2, -45 },
	}
	for i, p in sterne do
		seestern(strand, W(p[1], inselHoehe(p[1], p[2]), p[2]), sternFarben[i % #sternFarben + 1], i * 0.7)
	end
	local muschelFarben =
		{ Color3.fromRGB(255, 226, 214), Color3.fromRGB(246, 206, 226), Color3.fromRGB(255, 240, 200) }
	for i, p in
		{
			{ -53.1, -37.3 },
			{ 23.8, -59.1 },
			{ 61, -18 },
			{ -57.3, 2.9 },
			{ -7.3, -59.4 },
			{ 47.9, -35.4 },
			{ -23.8, -59.1 },
			{ 52.6, 1.2 },
		}
	do
		muschel(strand, W(p[1], inselHoehe(p[1], p[2]), p[2]), muschelFarben[i % #muschelFarben + 1], i * 1.3)
	end
	local wachPos = W(-46, SAND_OBEN, -20)
	strandwache(strand, CFrame.lookAt(wachPos, wachPos - Vector3.xAxis))
	wasserball(strand, W(-6, inselHoehe(-6, -50), -50), FARBE.Koralle, FARBE.Himmel, 0.4)
	wasserball(strand, W(-34, inselHoehe(-34, -36), -36), FARBE.Gold, Color3.fromRGB(130, 222, 190), 1.2)
	return strand
end

local function baueInselDeko(lobby: Folder)
	local deko = modell("Inseldeko", lobby)
	local zufall = Random.new(4200)
	-- Palmen (lokal x, z, Größe) auf dem Sand rund um Platz und Weg
	for _, p in
		{
			{ -19, 17, 1 },
			{ 19, 17, 0.95 },
			{ -31, 6, 1.1 },
			{ -37, -12, 0.9 },
			{ -26, -38, 1 },
			{ -6, -46, 0.85 },
			{ 15, -44, 1.05 },
			{ 33, -30, 0.95 },
			{ 39, -12, 1 },
			{ 40, 6, 0.85 },
		}
	do
		palme(deko, W(p[1], SAND_OBEN, p[2]), zufall, p[3])
	end
	-- Blumenbeete und Büsche
	for i, b in { { -13, 6, 4 }, { 13, 6, 4 }, { -24, -26, 3.6 }, { 24, -26, 3.6 } } do
		blumenbeet(deko, W(b[1], SAND_OBEN, b[2]), b[3], i)
	end
	for i, b in
		{
			{ -22, 14, 3 },
			{ 22, 13, 2.6 },
			{ -30, -22, 3.4 },
			{ 30, -20, 3 },
			{ -14, -36, 2.8 },
			{ 12, -36, 3.2 },
			{ -38, 2, 2.6 },
			{ 34, -4, 2.4 },
			{ 2, -38, 2.4 },
		}
	do
		busch(deko, W(b[1], SAND_OBEN - 0.3, b[2]), b[3], i, i % 2 == 1)
	end
	puddingDenkmal(deko, W(-27, SAND_OBEN, 2))
	sonnenschirm(deko, W(-14, SAND_OBEN, -50), FARBE.Koralle, FARBE.Weiss)
	sonnenschirm(deko, W(20, SAND_OBEN - 0.2, -48), Color3.fromRGB(130, 222, 190), FARBE.Weiss)
	sandburg(deko, W(4, SAND_OBEN, -52))
	-- Liegestühle hinter dem Fährhaus, Blick aufs Meer, auf der obersten Sandstufe
	sonnenschirm(deko, W(28.2, SAND_OBEN, 13.4), FARBE.Gold, FARBE.Weiss, true)
	for i, l in { { 25.5, 12, 0.12 }, { 31, 12, -0.1 } } do
		liegestuhl(
			deko,
			CFrame.new(W(l[1], SAND_OBEN, l[2])) * CFrame.Angles(0, l[3], 0),
			if i == 1 then FARBE.Koralle else Color3.fromRGB(130, 222, 190)
		)
	end
	return deko
end

local function baueKaiDeko(lobby: Folder, n: number)
	local deko = modell("Kaideko", lobby)
	local halbX = kaiHalbX(n)
	-- Laternen: am Weg und an den Kai-Enden (mit Licht)
	local lampen = {}
	for _, s in { -1, 1 } do
		local _, a = laterne(deko, W(s * (WEG_HALB + 2.2), KAI_OBEN, KAI_Z0 + 0.8), true)
		local _, b = laterne(deko, W(s * (halbX - 1.2), KAI_OBEN, KAI_Z1 - 1.2), true)
		table.insert(lampen, { a, b })
	end
	-- Wimpelketten von Laterne zu Laterne
	local wimpelFarben = { FARBE.Koralle, FARBE.Gold, Color3.fromRGB(130, 222, 190), FARBE.Himmel, FARBE.Weiss }
	for _, paar in lampen do
		local a, b = paar[1].Position + Vector3.new(0, 0.9, 0), paar[2].Position + Vector3.new(0, 0.9, 0)
		wimpelkette(deko, a, b, math.floor((b - a).Magnitude / 2.6), wimpelFarben, 1.8)
	end
	-- Kisten, Fässer und ein Rettungsring an beiden Enden
	for _, s in { -1, 1 } do
		local x = s * (halbX - 3)
		kiste(deko, CFrame.new(W(x, KAI_OBEN, KAI_Z0 + 2.4)) * CFrame.Angles(0, 0.15 * s, 0), 3)
		kiste(
			deko,
			CFrame.new(W(x - s * 3.4, KAI_OBEN, KAI_Z0 + 2.2)) * CFrame.Angles(0, -0.2 * s, 0),
			2.6,
			Color3.fromRGB(150, 206, 240)
		)
		kiste(deko, CFrame.new(W(x - s * 0.2, KAI_OBEN + 3, KAI_Z0 + 2.5)) * CFrame.Angles(0, 0.5, 0), 2.2)
		fass(deko, W(x + s * 0.4, KAI_OBEN, KAI_Z0 + 6.2), if s > 0 then Color3.fromRGB(240, 150, 150) else nil)
		fass(deko, W(x - s * 2.4, KAI_OBEN, KAI_Z0 + 6.8))
		local pfosten = W(s * (halbX - 0.6), KAI_OBEN, KAI_Z0 + 10)
		saeule(deko, "Ringpfosten", pfosten, 3.4, 0.4, FARBE.Weiss, nil, true)
		rettungsring(
			deko,
			CFrame.new(pfosten + Vector3.new(0, 2.4, 0)) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.new(0, 0, s * 0.45),
			2.2
		)
	end
	-- Bänke an der Nordkante des Kais mit Blick auf die Fähren
	local bx = 18
	while bx <= halbX - 12 do
		for _, s in { -1, 1 } do
			local p = W(s * bx, KAI_OBEN, KAI_Z0 + 1.6)
			bank(
				deko,
				CFrame.lookAt(p, p + Vector3.zAxis),
				if s > 0 then Color3.fromRGB(150, 206, 240) else Color3.fromRGB(255, 190, 206)
			)
		end
		bx += 16
	end
	-- Aussichtssteg: Bank mit Blick aufs Meer und ein Fernrohr
	local xa = faehreX(n, n) + FAEHRE_BREITE / 2 + FAEHRE_SPALT + FINGER_BREITE / 2
	local bankPos = W(xa, KAI_OBEN, FINGER_Z1 - 6)
	bank(deko, CFrame.lookAt(bankPos, bankPos + Vector3.zAxis), Color3.fromRGB(255, 190, 206))
	local fern = W(xa - 1.6, KAI_OBEN, FINGER_Z1 - 2.2)
	saeule(deko, "Fernrohrfuss", fern, 3.2, 0.4, FARBE.Nacht, nil, true)
	teil(
		deko,
		"Fernrohr",
		"Zylinder",
		Vector3.new(2.6, 0.7, 0.7),
		CFrame.new(fern + Vector3.new(0, 3.5, 0.4)) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(0, 0, 0.25),
		FARBE.Gold,
		M.Metal
	)
	-- Dalben an den Stegspitzen (Möwen sitzen gern darauf), Taurollen auf den Liegeplatz-Stegen
	for i = 1, n + 1 do
		local xf = if i <= n then faehreX(i, n) - FAEHRE_BREITE / 2 - FAEHRE_SPALT - FINGER_BREITE / 2 else xa
		if i <= n then
			taurolle(deko, W(xf - 1.7, KAI_OBEN, FINGER_Z1 - 2.4))
		end
		-- Dalben neben dem Steg auf der Seite ohne Fähre: bei den Liegeplätzen westlich, beim
		-- Aussichtssteg östlich (westlich davon liegt die letzte Fähre, die beim Ablegen vorbeifährt)
		local x = if i <= n then xf - FINGER_BREITE / 2 - 0.9 else xf + FINGER_BREITE / 2 + 0.9
		saeule(
			deko,
			"Dalben",
			W(x, MEERESGRUND - 2, FINGER_Z1 - 0.8),
			KAI_OBEN + 3 - (MEERESGRUND - 2),
			1.6,
			FARBE.HolzDunkel,
			M.Wood,
			true
		)
		local kappe = saeule(deko, "Dalbenkappe", W(x, KAI_OBEN + 3, FINGER_Z1 - 0.8), 0.3, 1.8, FARBE.Weiss)
		if i % 2 == 1 then
			markiere(kappe, "Moewenplatz")
		end
	end
	return deko
end

----------------------------------------------------------------------
-- In der Ferne: Leuchtturm auf dem Felsen, Bojen, Ruderboote
----------------------------------------------------------------------

local LEUCHTTURM = Vector3.new(-80, 0, 132) -- lokal, Mitte des Felsens

local function baueLeuchtturm(lobby: Folder)
	local m = modell("Leuchtturm", lobby)
	local terrain = Workspace.Terrain
	local fuss = W(LEUCHTTURM.X, 6, LEUCHTTURM.Z)
	sicher("Leuchtturmfelsen", function()
		terrain:FillBall(W(LEUCHTTURM.X, -16, LEUCHTTURM.Z), 23, M.Rock)
		terrain:FillBall(W(LEUCHTTURM.X + 9, -6, LEUCHTTURM.Z - 5), 10, M.Rock)
	end)
	local rot, weiss = Color3.fromRGB(236, 104, 108), FARBE.Weiss
	saeule(m, "Turmsockel", fuss - Vector3.new(0, 2, 0), 4.6, 9, FARBE.SteinHell, M.Cobblestone, true)
	local y = 2.6
	for i = 1, 6 do
		local d = 7 - i * 0.4
		saeule(m, "Turm", fuss + Vector3.new(0, y, 0), 3.4, d, if i % 2 == 1 then rot else weiss, nil, true)
		y += 3.4
	end
	block(m, "Turmtuer", Vector3.new(0.3, 3.2, 1.8), CFrame.new(fuss + Vector3.new(3.42, 4.2, 0)), FARBE.SchildBlau)
	saeule(m, "Galerie", fuss + Vector3.new(0, y, 0), 0.6, 7.2, weiss, nil, true)
	for k = 0, 7 do
		local w = k * math.pi / 4
		saeule(m, "Gelaenderstab", fuss + Vector3.new(math.cos(w) * 3.35, y + 0.6, math.sin(w) * 3.35), 1.4, 0.2, rot)
	end
	for k = 0, 7 do
		local w0, w1 = k * math.pi / 4, (k + 1) * math.pi / 4
		local a = fuss + Vector3.new(math.cos(w0) * 3.35, y + 1.95, math.sin(w0) * 3.35)
		local b = fuss + Vector3.new(math.cos(w1) * 3.35, y + 1.95, math.sin(w1) * 3.35)
		stab(m, "Gelaender", a, b, 0.2, rot, nil, "Zylinder")
	end
	local laterneY = y + 0.6
	local glas =
		saeule(m, "Laternenglas", fuss + Vector3.new(0, laterneY, 0), 3.4, 3.8, Color3.fromRGB(206, 234, 255), M.Glass)
	glas.Transparency = 0.5
	saeule(m, "Laternendach", fuss + Vector3.new(0, laterneY + 3.4, 0), 0.5, 4.8, rot)
	kugel(m, "Kuppel", fuss + Vector3.new(0, laterneY + 3.9, 0), 3.4, rot)
	local spitze = kugel(m, "Turmspitze", fuss + Vector3.new(0, laterneY + 5.7, 0), 1.0, FARBE.Gold, M.Metal)
	markiere(spitze, "Moewenplatz")
	-- Leuchtfeuer: zwei Lampen, die sich drehen (Tag Dreht), nachts hell
	local feuer = modell("Leuchtfeuer", m)
	local mitte = fuss + Vector3.new(0, laterneY + 1.7, 0)
	local kern = saeule(feuer, "Feuerkern", mitte - Vector3.new(0, 0.9, 0), 1.8, 1.2, FARBE.Lampe)
	nachtlicht(kern, 40, 2)
	for _, s in { -1, 1 } do
		local lampe = block(
			feuer,
			"Feuerlampe",
			Vector3.new(0.9, 1.2, 1.2),
			CFrame.new(mitte + Vector3.new(s * 1.0, 0, 0)),
			Color3.fromRGB(255, 236, 160)
		)
		nachtlicht(lampe)
	end
	feuer:SetAttribute("Mitte", mitte)
	feuer:SetAttribute("Achse", Vector3.yAxis)
	feuer:SetAttribute("Grad", 40)
	alsGanzes(feuer)
	markiere(feuer, "Dreht")
	alsGanzes(m)
	return m
end

-- Boje: Mitte des Schwimmkörpers (PrimaryPart) auf der Wasserlinie
local function boje(eltern, pos: Vector3, farbe: Color3)
	local m = modell("Boje", eltern)
	local koerper = saeule(m, "Schwimmkoerper", pos - Vector3.new(0, 1, 0), 2.0, 2.6, farbe, nil, true)
	saeule(m, "Streifen", pos + Vector3.new(0, 0.5, 0), 0.4, 2.7, FARBE.Weiss)
	saeule(m, "Bojenturm", pos + Vector3.new(0, 1.0, 0), 1.4, 1.5, farbe)
	saeule(m, "Kappe", pos + Vector3.new(0, 2.4, 0), 0.4, 1.0, FARBE.Weiss)
	nachtlicht(kugel(m, "Bojenlicht", pos + Vector3.new(0, 3.1, 0), 0.7, Color3.fromRGB(255, 236, 160)))
	m.PrimaryPart = koerper
	markiere(m, "Schwimmt")
	alsGanzes(m)
	return m
end

-- Kleines Ruderboot. cf = Wasserlinie in der Bootsmitte (Mitte des Rumpfs), Bug nach lokal -Z.
local function ruderboot(eltern, cf: CFrame, farbe: Color3)
	local m = modell("Ruderboot", eltern)
	local rumpf = block(m, "Rumpf", Vector3.new(3.4, 1.6, 6), cf, farbe, nil, true)
	teil(m, "Bug", "Ei", Vector3.new(3.4, 1.6, 3.2), cf * CFrame.new(0, 0, -3), farbe)
	teil(m, "Heck", "Ei", Vector3.new(3.4, 1.6, 1.8), cf * CFrame.new(0, 0, 3), farbe)
	-- Bordwand als Rahmen über dem Rumpf, damit man in das Boot hineinsieht (Seiten zwischen den
	-- Querstücken, so decken sich keine Flächen); der Boden liegt tiefer als der Rand
	for _, s in { -1, 1 } do
		block(m, "Bootsrand", Vector3.new(0.3, 0.45, 5.6), cf * CFrame.new(s * 1.65, 1.025, 0), FARBE.Weiss)
		block(m, "Bootsrand", Vector3.new(3.6, 0.45, 0.3), cf * CFrame.new(0, 1.025, s * 2.95), FARBE.Weiss)
	end
	block(m, "Boden", Vector3.new(3.0, 0.1, 5.6), cf * CFrame.new(0, 0.85, 0), FARBE.HolzHell, M.WoodPlanks)
	for _, z in { -1.6, 1.4 } do
		block(m, "Sitzbrett", Vector3.new(3.0, 0.2, 0.9), cf * CFrame.new(0, 1.0, z), FARBE.Holz, M.Wood)
	end
	for _, s in { -1, 1 } do
		-- der Riemen liegt auf der Bordwand auf
		local a = (cf * CFrame.new(s * 1.1, 1.6, 0)).Position
		local b = (cf * CFrame.new(s * 3.4, 0.05, 1.4)).Position
		stab(m, "Ruder", a, b, 0.2, FARBE.HolzDunkel, M.Wood, "Zylinder")
		teil(m, "Ruderblatt", "Ei", Vector3.new(0.15, 0.6, 1.4), CFrame.new(b) * cf.Rotation, FARBE.HolzDunkel, M.Wood)
	end
	m.PrimaryPart = rumpf
	markiere(m, "Schwimmt")
	alsGanzes(m)
	return m
end

-- Kleines Segelboot in der Ferne. cf = Wasserlinie Rumpfmitte, Bug nach lokal -Z.
local function segelboot(eltern, cf: CFrame, farbe: Color3, segel: Color3)
	local m = modell("Segelboot", eltern)
	local rumpf = block(m, "Rumpf", Vector3.new(3.6, 1.8, 8), cf, farbe, nil, true)
	teil(m, "Bug", "Ei", Vector3.new(3.6, 1.8, 5), cf * CFrame.new(0, 0, -4), farbe)
	block(m, "Bootsrand", Vector3.new(3.8, 0.3, 8.2), cf * CFrame.new(0, 0.85, 0), FARBE.Weiss)
	local mastFuss = cf * CFrame.new(0, 1.0, -0.6)
	stab(m, "Mast", mastFuss.Position, (mastFuss * CFrame.new(0, 11, 0)).Position, 0.3, FARBE.Weiss, nil, "Zylinder")
	-- Großsegel hinter dem Mast, Vorsegel davor (etwas dünner, damit sich nichts deckt)
	dreieck(
		m,
		"Grosssegel",
		cf,
		Vector3.new(0, 1.9, -0.5),
		Vector3.new(0, 1, 0),
		9.4,
		Vector3.new(0, 0, 1),
		4.6,
		0.14,
		segel,
		M.Fabric
	)
	dreieck(
		m,
		"Vorsegel",
		cf,
		Vector3.new(0, 1.9, -0.7),
		Vector3.new(0, 1, 0),
		7.6,
		Vector3.new(0, 0, -1),
		3.4,
		0.1,
		FARBE.Weiss,
		M.Fabric
	)
	block(m, "Wimpel", Vector3.new(0.06, 0.5, 1.2), mastFuss * CFrame.new(0, 10.6, 0.75), FARBE.Rot, M.Fabric)
	m.PrimaryPart = rumpf
	markiere(m, "Schwimmt")
	alsGanzes(m)
	return m
end

local function baueWasserDeko(lobby: Folder)
	local wasser = modell("Wasserdeko", lobby)
	for _, b in
		{
			{ -64, 86, FARBE.Rot },
			{ 64, 86, Color3.fromRGB(110, 190, 150) },
			{ 72, 136, FARBE.Gold },
			{ -106, 96, Color3.fromRGB(110, 190, 150) },
			{ 100, 40, FARBE.Gold },
			{ -68, 178, FARBE.Rot },
		}
	do
		boje(wasser, W(b[1], 0, b[2]), b[3])
	end
	ruderboot(wasser, CFrame.new(W(-76, 0, -10)) * CFrame.Angles(0, math.rad(30), 0), Color3.fromRGB(150, 206, 240))
	ruderboot(wasser, CFrame.new(W(72, 0, -42)) * CFrame.Angles(0, math.rad(-50), 0), Color3.fromRGB(255, 190, 206))
	segelboot(wasser, CFrame.new(W(-150, 0, 46)) * CFrame.Angles(0, math.rad(64), 0), FARBE.Weiss, FARBE.Koralle)
	segelboot(
		wasser,
		CFrame.new(W(156, 0, 150)) * CFrame.Angles(0, math.rad(-28), 0),
		Color3.fromRGB(150, 206, 240),
		FARBE.Gold
	)
	return wasser
end

----------------------------------------------------------------------
-- Rundweg für die Lobby-Bewohner
----------------------------------------------------------------------

-- Ecken des Rundwegs (lokal x, z, Bodenhöhe). Zwischen den Ecken wird so unterteilt, dass benachbarte
-- Punkte höchstens 40 Studs auseinander liegen. Der Weg führt um die Platzmitte herum (nicht über den
-- Spawn), über den Holzweg unter dem Bogen durch, den Kai entlang und zurück.
local function berechneWegpunkte(n: number): { Vector3 }
	local c = PLATZ_MITTE
	local r = 13
	local ende = kaiHalbX(n) - 8
	local zNord, zSued = KAI_Z0 + 4.5, KAI_Z1 - 4
	local wegY = KAI_OBEN - 0.05
	local ecken = {
		{ c.X - r, c.Z, KAI_OBEN },
		{ c.X - r * 0.7, c.Z - r * 0.7, KAI_OBEN },
		{ c.X, c.Z - r, KAI_OBEN },
		{ c.X + r * 0.7, c.Z - r * 0.7, KAI_OBEN },
		{ c.X + r, c.Z, KAI_OBEN },
		{ c.X + r * 0.68, c.Z + r * 0.74, KAI_OBEN },
		{ 3.5, 6, wegY },
		{ 3.5, KAI_Z0 - 1, wegY },
		-- erst gerade auf den Kai, dann seitlich: schräg ginge es dicht an den Laternen vorbei
		{ 3.5, zNord, KAI_OBEN },
		{ ende, zNord, KAI_OBEN },
		{ ende, zSued, KAI_OBEN },
		{ -ende, zSued, KAI_OBEN },
		{ -ende, zNord, KAI_OBEN },
		{ -3.5, zNord, KAI_OBEN },
		{ -3.5, KAI_Z0 - 1, wegY },
		{ -3.5, 6, wegY },
		{ c.X - r * 0.68, c.Z + r * 0.74, KAI_OBEN },
	}
	local punkte: { Vector3 } = {}
	for i, e in ecken do
		local a = Vector3.new(e[1], e[3] + 0.5, e[2])
		local f = ecken[i % #ecken + 1]
		local b = Vector3.new(f[1], f[3] + 0.5, f[2])
		local stuecke = math.max(1, math.ceil((b - a).Magnitude / 40))
		for k = 0, stuecke - 1 do
			table.insert(punkte, MITTE + a:Lerp(b, k / stuecke))
		end
	end
	return punkte
end

----------------------------------------------------------------------
-- Bauen
----------------------------------------------------------------------

local function zahlAusConfig(feld: string, standard: number): number
	local lobby = (Config :: any).Lobby
	local wert = if type(lobby) == "table" then lobby[feld] else nil
	if type(wert) == "number" and wert == wert then
		return wert
	end
	return standard
end

function LobbyBau.bauen(optionen: { mitSpawn: boolean? }?): LobbyErgebnis
	local mitSpawn = optionen ~= nil and optionen.mitSpawn == true
	zaehler.teile = 0
	zaehler.lichter = 0
	zaehler.maxLichter = MAX_LICHTER
	zaehler.maxSpieler = math.clamp(math.floor(zahlAusConfig("MaxSpieler", 5)), 1, 50)
	local n = math.clamp(math.floor(zahlAusConfig("Faehren", 3)), 1, #FAEHREN_ARTEN)

	if mitSpawn then
		-- Vorlagen-Teile entfernen (wie WorldBuilder.bauen)
		for _, name in { "Baseplate", "SpawnLocation" } do
			local alt = Workspace:FindFirstChild(name)
			if alt then
				alt:Destroy()
			end
		end
	end
	local alt = Workspace:FindFirstChild("Lobby")
	if alt then
		alt:Destroy()
	end
	local lobby = Instance.new("Folder")
	lobby.Name = "Lobby"
	lobby.Parent = Workspace

	sicher("Gelaende", baueGelaende)
	-- Die Fähren werden für die Logik gebraucht und deshalb nicht abgefangen
	local faehren = baueKaiUndFaehren(lobby, n)
	sicher("Vorplatz", function()
		bauePlatz(lobby)
	end)
	sicher("Bogen", function()
		baueBogen(lobby)
	end)
	sicher("So geht's", function()
		soGehts(lobby, W(-12.5, KAI_OBEN, -4.5), W(PLATZ_MITTE.X, KAI_OBEN, PLATZ_MITTE.Z))
	end)
	sicher("Faehrhaus", function()
		baueFaehrhaus(lobby)
	end)
	sicher("Kaideko", function()
		baueKaiDeko(lobby, n)
	end)
	sicher("Inseldeko", function()
		baueInselDeko(lobby)
	end)
	sicher("Leuchtturm", function()
		baueLeuchtturm(lobby)
	end)
	sicher("Wasserdeko", function()
		baueWasserDeko(lobby)
	end)
	sicher("Strand", function()
		baueStrandDeko(lobby)
	end)

	-- Fußpunkt auf der Oberkante der Windrosen-Mitte (das Mosaik liegt bis zu 0,16 über dem Pflaster)
	local spawnPos = W(PLATZ_MITTE.X, KAI_OBEN + 0.16, PLATZ_MITTE.Z)
	local spawnCF = CFrame.lookAt(spawnPos, spawnPos + Vector3.zAxis)
	local spawnTeil: SpawnLocation? = nil
	if mitSpawn then
		local s = Instance.new("SpawnLocation")
		s.Name = "LobbySpawn"
		s.Anchored = true
		s.Size = Vector3.new(8, 1, 8)
		s.CFrame = spawnCF * CFrame.new(0, -0.5, 0)
		s.Transparency = 1
		s.CanCollide = false
		s.CanQuery = false
		s.CanTouch = true
		s.Neutral = true
		s.Duration = 0
		s.Parent = lobby
		zaehler.teile += 1
		spawnTeil = s
	end

	if zaehler.teile > MAX_TEILE then
		warn(string.format("[LobbyBau] %d Teile (Budget %d)", zaehler.teile, MAX_TEILE))
	end
	lobby:SetAttribute("Teile", zaehler.teile)
	lobby:SetAttribute("Lichter", zaehler.lichter)

	return {
		Ordner = lobby,
		Mitte = MITTE,
		Spawn = spawnCF,
		SpawnRadius = SPAWN_RADIUS,
		Faehren = faehren,
		Wegpunkte = berechneWegpunkte(n),
		SpawnLocation = spawnTeil,
	}
end

----------------------------------------------------------------------
-- Rückfahrt-Anleger "Fähre zum Wackelkai" im Hafen der Stadt
----------------------------------------------------------------------
-- Der Anleger verlängert einen Quersteg des Stadthafens (Oberkante 8,1). Bevor gebaut wird, wird
-- geprüft, ob der Platz wirklich frei ist (nichts aus der Welt im Weg) und ob der Quersteg da ist.

local STADT_STEG_OBEN = 8.1

-- Mögliche Plätze: Anschluss an das Ende eines Querstegs. richtung = +1 (nach Osten) oder -1 (nach Westen).
local RUECKFAHRT_PLAETZE = {
	{ anschlussX = 22, z0 = 333, z1 = 343, richtung = 1 },
	{ anschlussX = -22, z0 = 333, z1 = 343, richtung = -1 },
}
local RUECK_LAENGE = 14 -- Länge des neuen Stegs
local RUECK_BOOT_ABSTAND = 1.2

-- Achsenparalleler Quader eines Teils (Mitte, halbe Ausdehnung)
local function huelle(p: BasePart): (Vector3, Vector3)
	local cf, h = p.CFrame, p.Size / 2
	local r, o, v = cf.RightVector, cf.UpVector, cf.LookVector
	local ex = math.abs(r.X) * h.X + math.abs(o.X) * h.Y + math.abs(v.X) * h.Z
	local ey = math.abs(r.Y) * h.X + math.abs(o.Y) * h.Y + math.abs(v.Y) * h.Z
	local ez = math.abs(r.Z) * h.X + math.abs(o.Z) * h.Y + math.abs(v.Z) * h.Z
	return cf.Position, Vector3.new(ex, ey, ez)
end

-- Bereich (min/max) frei von Teilen der Welt?
local function bereichFrei(welt: Instance, mn: Vector3, mx: Vector3): boolean
	for _, d in welt:GetDescendants() do
		if d:IsA("BasePart") then
			local p, e = huelle(d)
			if
				p.X + e.X > mn.X
				and p.X - e.X < mx.X
				and p.Y + e.Y > mn.Y
				and p.Y - e.Y < mx.Y
				and p.Z + e.Z > mn.Z
				and p.Z - e.Z < mx.Z
			then
				return false
			end
		end
	end
	return true
end

-- Gibt es einen Quersteg, der genau an anschlussX endet (Oberkante 8,1, deckt z0..z1)?
local function anschlussDa(welt: Instance, platz): boolean
	for _, d in welt:GetDescendants() do
		if d:IsA("BasePart") and d.Name == "Steg" then
			local p, e = huelle(d)
			local oben = p.Y + e.Y
			local ende = if platz.richtung > 0 then p.X + e.X else p.X - e.X
			if
				math.abs(oben - STADT_STEG_OBEN) < 0.05
				and math.abs(ende - platz.anschlussX) < 0.05
				and p.Z - e.Z <= platz.z0 + 0.05
				and p.Z + e.Z >= platz.z1 - 0.05
			then
				return true
			end
		end
	end
	return false
end

-- Der Bauplatz eines Platzes: Steg + Boot daneben (Süden), als Weltquader
local function rueckfahrtBereich(platz): (Vector3, Vector3)
	local x0 = platz.anschlussX + platz.richtung * 0.1
	local x1 = x0 + platz.richtung * (RUECK_LAENGE + 4) -- bis über die Bugspitze der kleinen Fähre
	return Vector3.new(math.min(x0, x1), MEERESGRUND - 2, platz.z0 - 0.6),
		Vector3.new(math.max(x0, x1), STADT_STEG_OBEN + 13, platz.z1 + RUECK_BOOT_ABSTAND + 9.5)
end

-- Kleine Fähre am Rückfahrt-Anleger (schaukelt, Tag Schwimmt). cf = Wasserlinie Mitte, Bug nach lokal -Z.
local function kleineFaehre(eltern, cf: CFrame)
	local m = modell("KleineFaehre", eltern)
	local farbe = FAEHREN_ARTEN[1].farbe
	local dunkel = farbe:Lerp(Color3.new(0, 0, 0), 0.25)
	local rumpf = block(m, "Rumpf", Vector3.new(7, 3.2, 11), cf, farbe, nil, true)
	for _, s in { -1, 1 } do
		dreieck(
			m,
			"Bug",
			cf,
			Vector3.new(0, 0.2, -5.5),
			Vector3.new(s, 0, 0),
			3.5,
			Vector3.new(0, 0, -1),
			4,
			2.8,
			farbe,
			nil,
			true
		)
	end
	block(m, "Streifen", Vector3.new(7.08, 0.5, 11.04), cf * CFrame.new(0, 0.9, 0.02), FARBE.Weiss)
	block(m, "Deck", Vector3.new(7, 0.3, 11), cf * CFrame.new(0, 1.75, 0), FARBE.HolzHell, M.WoodPlanks, true)
	for _, s in { -1, 1 } do
		dreieck(
			m,
			"Deck",
			cf,
			Vector3.new(0, 1.75, -5.5),
			Vector3.new(s, 0, 0),
			3.5,
			Vector3.new(0, 0, -1),
			4,
			0.3,
			FARBE.HolzHell,
			M.WoodPlanks,
			true
		)
		block(m, "Reling", Vector3.new(0.3, 0.9, 11), cf * CFrame.new(s * 3.35, 2.35, 0), FARBE.Weiss)
	end
	block(m, "Kabine", Vector3.new(5, 3, 4.4), cf * CFrame.new(0, 3.4, 2.6), FARBE.Creme, nil, true)
	fensterLicht(block(m, "Fensterband", Vector3.new(5.1, 1.0, 4.5), cf * CFrame.new(0, 3.9, 2.6), FARBE.Glas, M.Glass))
	block(m, "Kabinendach", Vector3.new(5.8, 0.4, 5.2), cf * CFrame.new(0, 5.1, 2.6), farbe)
	local fuss = (cf * CFrame.new(0, 5.3, 3.8)).Position
	saeule(m, "Schornstein", fuss, 2.4, 1.6, FARBE.Weiss)
	saeule(m, "Schornsteinband", fuss + Vector3.new(0, 1.2, 0), 0.6, 1.68, farbe)
	local mast = (cf * CFrame.new(0, 5.3, 1.4)).Position
	saeule(m, "Mast", mast, 4, 0.22, FARBE.Weiss)
	block(
		m,
		"Fahne",
		Vector3.new(0.08, 0.9, 1.5),
		CFrame.new(mast + Vector3.new(0, 3.5, 0)) * cf.Rotation * CFrame.new(0, 0, 0.75),
		farbe,
		M.Fabric
	)
	frucht(m, "Erdbeere", (cf * CFrame.new(0, 5.3, 0.6)).Position, 0.45)
	for _, s in { -1, 1 } do
		local schild =
			block(m, "Namensschild", Vector3.new(0.12, 0.9, 4.4), cf * CFrame.new(s * 3.56, 0.1, -1.4), FARBE.Weiss)
		schrift(schild, "Wackelkai", dunkel, if s > 0 then Enum.NormalId.Right else Enum.NormalId.Left)
	end
	m.PrimaryPart = rumpf
	markiere(m, "Schwimmt")
	alsGanzes(m)
	return m
end

local function baueRueckfahrt(weltOrdner: Instance, platz): (Model, BasePart)
	local m = modell("RueckfahrtAnleger", weltOrdner)
	local r = platz.richtung
	local x0 = platz.anschlussX + r * 0.1
	local x1 = x0 + r * RUECK_LAENGE
	local mx, mz = (x0 + x1) / 2, (platz.z0 + platz.z1) / 2
	local breite = platz.z1 - platz.z0
	local oben = STADT_STEG_OBEN
	local function P(x: number, y: number, z: number): Vector3
		return Vector3.new(x, y, z)
	end
	-- Steg mit Pfählen und Blende
	block(
		m,
		"Steg",
		Vector3.new(RUECK_LAENGE, 1, breite),
		CFrame.new(mx, oben - 0.5, mz),
		FARBE.Holz,
		M.WoodPlanks,
		true
	)
	block(
		m,
		"Blende",
		Vector3.new(RUECK_LAENGE, 1.2, 0.3),
		CFrame.new(mx, oben - 0.62, platz.z0 - 0.15),
		FARBE.HolzDunkel,
		M.Wood
	)
	block(
		m,
		"Blende",
		Vector3.new(RUECK_LAENGE, 1.2, 0.3),
		CFrame.new(mx, oben - 0.62, platz.z1 + 0.15),
		FARBE.HolzDunkel,
		M.Wood
	)
	block(
		m,
		"Blende",
		Vector3.new(0.3, 1.2, breite + 0.6),
		CFrame.new(x1 + r * 0.15, oben - 0.62, mz),
		FARBE.HolzDunkel,
		M.Wood
	)
	for _, x in { x0 + r * 4, x1 - r * 0.8 } do
		for _, z in { platz.z0 + 0.8, platz.z1 - 0.8 } do
			saeule(
				m,
				"Pfahl",
				P(x, MEERESGRUND - 2, z),
				oben - 1 - (MEERESGRUND - 2),
				1.3,
				FARBE.HolzDunkel,
				M.Wood,
				true
			)
		end
	end
	-- Tor mit Schild am Anfang des Stegs (Schrift nach beiden Seiten)
	local torX = x0 + r * 1.2
	for _, z in { platz.z0 + 0.6, platz.z1 - 0.6 } do
		saeule(m, "Torpfosten", P(torX, oben, z), 10.2, 0.8, FAEHREN_ARTEN[1].farbe, nil, true)
		kugel(m, "Torkugel", P(torX, oben + 10.6, z), 1.1, FARBE.Weiss)
	end
	local schild =
		block(m, "Schild", Vector3.new(0.4, 2.6, breite - 0.6), CFrame.new(torX, oben + 8.4, mz), FARBE.SchildBlau)
	block(m, "Schildrand", Vector3.new(0.25, 3.0, breite - 0.2), CFrame.new(torX, oben + 8.4, mz), FARBE.Gold, M.Metal)
	for _, seite in { Enum.NormalId.Left, Enum.NormalId.Right } do
		schrift(schild, "Fähre zum Wackelkai", FARBE.Weiss, seite, Color3.fromRGB(30, 44, 90))
	end
	local lampe = kugel(m, "Torlampe", P(torX, oben + 6.6, mz), 0.9, FARBE.Lampe)
	lampe.CastShadow = false
	nachtlicht(lampe, 20, 1.2)
	block(m, "Lampenhalter", Vector3.new(0.2, 0.9, 0.2), CFrame.new(torX, oben + 7.3, mz), FARBE.Metall)
	-- Schalter am Ende des Stegs (hier hängt Lobby.luau den ProximityPrompt an)
	local sx = x1 - r * 1.8
	local saeuleFuss = P(sx, oben, mz)
	saeule(m, "Schaltersockel", saeuleFuss, 0.5, 2.2, FARBE.Weiss, nil, true)
	local schalter =
		saeule(m, "Faehrschalter", saeuleFuss + Vector3.new(0, 0.5, 0), 3.2, 1.3, FAEHREN_ARTEN[1].farbe, nil, true)
	schalter.CanQuery = true
	local glocke = teil(
		m,
		"Glocke",
		"Ei",
		Vector3.new(1.4, 1.2, 1.4),
		CFrame.new(saeuleFuss + Vector3.new(0, 4.2, 0)),
		FARBE.Gold,
		M.Metal
	)
	glocke.CastShadow = false
	local tafel = block(
		m,
		"Schaltertafel",
		Vector3.new(0.15, 1.2, 1.6),
		CFrame.new(saeuleFuss + Vector3.new(-r * 0.72, 2.6, 0)),
		FARBE.Creme
	)
	schrift(tafel, "Zum Wackelkai", FARBE.SchildBlau, if r > 0 then Enum.NormalId.Left else Enum.NormalId.Right)
	-- Rettungsring, Poller und Wimpel
	poller(m, P(x0 + r * 6, oben, platz.z1 - 0.9))
	poller(m, P(x1 - r * 1.2, oben, platz.z1 - 0.9))
	saeule(m, "Ringpfosten", P(x0 + r * 9, oben, platz.z0 + 0.5), 3.2, 0.4, FARBE.Weiss, nil, true)
	rettungsring(m, CFrame.new(x0 + r * 9, oben + 2.2, platz.z0 + 0.95), 2.0)
	wimpelkette(
		m,
		P(torX, oben + 10.6, platz.z1 - 0.6),
		P(sx, oben + 4.8, mz),
		6,
		{ FARBE.Koralle, FARBE.Gold, FARBE.Weiss },
		0.8
	)
	-- Kleine Fähre südlich am Steg, Bug zeigt vom Anschluss weg
	local bootZ = platz.z1 + RUECK_BOOT_ABSTAND + 3.5
	local bootX = mx + r * 0.6
	local blick = Vector3.new(r, 0, 0)
	kleineFaehre(m, CFrame.lookAt(Vector3.new(bootX, 0, bootZ), Vector3.new(bootX, 0, bootZ) + blick))
	alsGanzes(m)
	return m, schalter
end

function LobbyBau.rueckfahrt(weltOrdner: Instance): { Modell: Model, PromptTeil: BasePart }?
	if typeof(weltOrdner) ~= "Instance" then
		return nil
	end
	local alt = weltOrdner:FindFirstChild("RueckfahrtAnleger")
	if alt then
		alt:Destroy()
	end
	for _, platz in RUECKFAHRT_PLAETZE do
		local mn, mx = rueckfahrtBereich(platz)
		if anschlussDa(weltOrdner, platz) and bereichFrei(weltOrdner, mn, mx) then
			local merk = { zaehler.teile, zaehler.lichter, zaehler.maxLichter }
			zaehler.teile, zaehler.lichter, zaehler.maxLichter = 0, 0, 2
			local ok, modellOderFehler, schalter = pcall(baueRueckfahrt, weltOrdner, platz)
			local teile = zaehler.teile
			zaehler.teile, zaehler.lichter, zaehler.maxLichter = merk[1], merk[2], merk[3]
			if ok then
				modellOderFehler:SetAttribute("Teile", teile)
				return { Modell = modellOderFehler, PromptTeil = schalter }
			end
			warn("[LobbyBau] Rückfahrt-Anleger fehlgeschlagen: " .. tostring(modellOderFehler))
			local rest = weltOrdner:FindFirstChild("RueckfahrtAnleger")
			if rest then
				rest:Destroy()
			end
			return nil
		end
	end
	warn("[LobbyBau] Kein freier Platz für den Rückfahrt-Anleger gefunden")
	return nil
end

return LobbyBau
