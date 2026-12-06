-- Glibbwiese: die Siedlung mit den eigenen Häusern der Spieler (Zone x -600..-490, z -440..-290, Boden 9).
--
-- Hier baut die Zone nur, was immer da ist: Torbogen an der Einfahrt, Laternen, und je Grundstück Zaun,
-- Gartenweg, Stellplatz fürs Auto, Briefkasten und ein Namensschild ("Frei"). Das Haus selbst setzt
-- src/server/Zuhause.luau, sobald ein Spieler das Grundstück bekommt, und nimmt es wieder weg, wenn er geht.
--
-- Grundstücke: 6 je Straßenseite, je 23 Studs breit und 40 tief. Lokale Koordinaten eines Grundstücks
-- (Glibbwiese.grundstuecke): Ursprung = Mitte der Vorderkante (zur Straße) auf Bodenhöhe, lokales -Z zeigt
-- zur Straße, +Z ins Grundstück hinein, +X nach rechts (von der Straße aus gesehen).
--   Haus:       Mitte bei (HAUS_X, 0, HAUS_Z), höchstens 20 breit und 18 tief, Tür am Ende des Gartenwegs
--   Stellplatz: x 4..11, z 1..14 (Auto steht bei STELLPLATZ, Nase zur Straße)
--   Gartenweg:  x -5..-2, z 0..17, Schild vorne links davon, Briefkasten vorne rechts daneben (x -0,5)

local Workspace = game:GetService("Workspace")

local Glibbwiese = {}

----------------------------------------------------------------------
-- Grundwerte
----------------------------------------------------------------------

local BODEN = 9 -- ebener Boden der Zone (Weltkarte.Zonen, hoehe = 9)
local STRASSE_X = -545 -- Mitte des Wiesenwegs
local STRASSE_RAND = 15 -- Fahrbahn (7) + Gehweg (6) + 2: hier beginnen die Grundstücke
local TIEFE = 40
local BREITE = 23
local REIHEN = 6
local Z_START = -432 -- Vorderkante der ersten Reihe (Nord)

Glibbwiese.BODEN = BODEN
Glibbwiese.BREITE = BREITE
Glibbwiese.TIEFE = TIEFE
Glibbwiese.HAUS_X = -1
Glibbwiese.HAUS_Z = 27
Glibbwiese.STELLPLATZ = Vector3.new(7.5, 0, 8)

local FARBE = {
	Zaun = Color3.fromRGB(255, 252, 244),
	Weg = Color3.fromRGB(226, 214, 196),
	Asphalt = Color3.fromRGB(120, 122, 134),
	Holz = Color3.fromRGB(196, 150, 110),
	Briefkasten = Color3.fromRGB(122, 176, 255),
	Schild = Color3.fromRGB(255, 248, 230),
	Tinte = Color3.fromRGB(62, 70, 118),
	Lampe = Color3.fromRGB(255, 236, 190),
	Bogen = Color3.fromRGB(255, 196, 214),
}

local zaehler = { teile = 0, lichter = 0 }

----------------------------------------------------------------------
-- Plan der Grundstücke (auch für Zuhause.luau)
----------------------------------------------------------------------

export type Grundstueck = {
	nr: number, -- 1..12 (1-6 Westseite von Nord nach Süd, 7-12 Ostseite)
	cf: CFrame, -- Mitte der Vorderkante auf Bodenhöhe, LookVector zur Straße
	mitte: Vector3, -- Mitte des Grundstücks (für "Nach Hause")
}

local plan: { Grundstueck }? = nil

function Glibbwiese.grundstuecke(): { Grundstueck }
	if plan then
		return plan
	end
	local liste = {}
	for seite = 1, 2 do
		-- Westseite: Vorderkante bei x = Straße - Rand, das Grundstück liegt weiter westlich (Blick nach Osten)
		local richtung = if seite == 1 then 1 else -1 -- Blick zur Straße: +X (West) bzw. -X (Ost)
		local vorneX = STRASSE_X - richtung * STRASSE_RAND
		for reihe = 1, REIHEN do
			local z = Z_START + (reihe - 0.5) * BREITE
			local vorne = Vector3.new(vorneX, BODEN, z)
			local cf = CFrame.lookAt(vorne, vorne + Vector3.new(richtung, 0, 0))
			table.insert(liste, {
				nr = (seite - 1) * REIHEN + reihe,
				cf = cf,
				mitte = (cf * CFrame.new(0, 0, TIEFE / 2)).Position,
			})
		end
	end
	plan = liste
	return liste
end

----------------------------------------------------------------------
-- Bau-Helfer
----------------------------------------------------------------------

local function teil(props: { [string]: any }, parent: Instance): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	zaehler.teile += 1
	return p
end

-- Quader im Grundstück: Mitte (x, z) lokal, Unterkante bei y lokal
local function quader(
	gs: Grundstueck,
	x: number,
	y: number,
	z: number,
	groesse: Vector3,
	props: { [string]: any },
	parent: Instance
): Part
	local p = teil(props, parent)
	p.Size = groesse
	p.CFrame = gs.cf * CFrame.new(x, y + groesse.Y / 2, z)
	return p
end

local function schildText(teilchen: BasePart, text: string, seite: Enum.NormalId): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Text"
	gui.Face = seite
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = teilchen
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = FARBE.Tinte
	l.Text = text
	l.Parent = gui
	return l
end

----------------------------------------------------------------------
-- Ein Grundstück
----------------------------------------------------------------------

local function zaun(gs: Grundstueck, parent: Instance)
	local h = 2.2
	local halb = BREITE / 2 - 0.3
	-- Seiten (von z 2 bis hinten) und Rückseite: Querlatten und Pfosten
	local function latten(x0: number, z0: number, x1: number, z1: number)
		local a = Vector3.new(x0, 0, z0)
		local b = Vector3.new(x1, 0, z1)
		local laenge = (b - a).Magnitude
		local mitte = (a + b) / 2
		for _, y in { 0.7, 1.6 } do
			local l = teil({ Name = "Zaun", Color = FARBE.Zaun, CanCollide = true }, parent)
			l.Size = Vector3.new(0.25, 0.35, laenge)
			l.CFrame = gs.cf * CFrame.lookAt(mitte + Vector3.new(0, y, 0), b + Vector3.new(0, y, 0))
		end
		local n = math.max(1, math.floor(laenge / 2.5))
		for i = 0, n do
			local p = a:Lerp(b, i / n)
			quader(gs, p.X, 0, p.Z, Vector3.new(0.35, h, 0.35), { Name = "Pfosten", Color = FARBE.Zaun }, parent)
		end
	end
	latten(-halb, 3, -halb, TIEFE - 0.3)
	latten(halb, 15, halb, TIEFE - 0.3)
	latten(-halb, TIEFE - 0.3, halb, TIEFE - 0.3)
end

local function grundstueckBauen(gs: Grundstueck, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = "Grundstueck" .. gs.nr
	m:SetAttribute("Grundstueck", gs.nr)

	zaun(gs, m)
	-- Gartenweg zum Haus
	quader(gs, -3.5, -0.05, 8.75, Vector3.new(3, 0.2, 17.5), {
		Name = "Gartenweg",
		Color = FARBE.Weg,
		Material = Enum.Material.Cobblestone,
		CanCollide = false,
	}, m)
	-- Stellplatz fürs Auto
	quader(gs, 7.5, -0.05, 7.5, Vector3.new(7.5, 0.2, 13), {
		Name = "Stellplatz",
		Color = FARBE.Asphalt,
		Material = Enum.Material.Asphalt,
		CanCollide = false,
	}, m)

	-- Briefkasten (für das Tagesgeschenk) vorne rechts neben dem Gartenweg, nicht hinter dem Namensschild:
	-- dort ragte er durch das Schild und verdeckte "Frei" bzw. den Namen
	local BX = -0.5
	local pfahl = quader(gs, BX, 0, 1.2, Vector3.new(0.4, 3, 0.4), { Name = "BriefkastenPfahl", Color = FARBE.Holz }, m)
	pfahl.Material = Enum.Material.Wood
	local kasten =
		quader(gs, BX, 3, 1.2, Vector3.new(1.4, 1.1, 2), { Name = "Briefkasten", Color = FARBE.Briefkasten }, m)
	kasten.Shape = Enum.PartType.Block
	quader(gs, BX, 4.1, 1.2, Vector3.new(1.4, 0.15, 2.1), { Name = "Deckel", Color = Color3.new(1, 1, 1) }, m)

	-- Rote Fahne am Briefkasten: oben = Tagesgeschenk wartet (Zuhause.luau macht sie sichtbar)
	local fahne = quader(gs, BX + 0.8, 3.6, 1.8, Vector3.new(0.12, 0.9, 0.7), {
		Name = "Fahne",
		Color = Color3.fromRGB(240, 80, 90),
		Transparency = 1,
		CanCollide = false,
	}, m)
	fahne.CastShadow = false

	-- Namensschild auf zwei Pfosten, Schrift zur Straße
	for _, x in { -11, -6.2 } do
		quader(gs, x - 0 + 0, 0, 0.6, Vector3.new(0.3, 3.4, 0.3), { Name = "SchildPfosten", Color = FARBE.Holz }, m)
	end
	local schild =
		quader(gs, -8.6, 2.3, 0.6, Vector3.new(5.4, 1.6, 0.25), { Name = "Namensschild", Color = FARBE.Schild }, m)
	local text = schildText(schild, "Frei", Enum.NormalId.Front)
	text.Name = "Name"

	m.Parent = parent
	return m
end

----------------------------------------------------------------------
-- Einfahrt und Laternen
----------------------------------------------------------------------

local function torbogen(parent: Instance)
	local mitte = Vector3.new(STRASSE_X, BODEN, Z_START - 4)
	for _, dx in { -9, 9 } do
		local saeule = teil({ Name = "TorSaeule", Color = FARBE.Bogen, Shape = Enum.PartType.Cylinder }, parent)
		saeule.Size = Vector3.new(9, 1.4, 1.4)
		saeule.CFrame = CFrame.new(mitte + Vector3.new(dx, 4.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
		local kugel =
			teil({ Name = "TorKugel", Color = Color3.fromRGB(255, 240, 160), Shape = Enum.PartType.Ball }, parent)
		kugel.Size = Vector3.new(2, 2, 2)
		kugel.Position = mitte + Vector3.new(dx, 9.8, 0)
	end
	local balken = teil({ Name = "TorSchild", Color = FARBE.Schild }, parent)
	balken.Size = Vector3.new(19.5, 2.4, 0.6)
	balken.CFrame = CFrame.new(mitte + Vector3.new(0, 8.4, 0))
	balken.CanCollide = false
	schildText(balken, "🏠 Glibbwiese", Enum.NormalId.Front)
	schildText(balken, "🏠 Glibbwiese", Enum.NormalId.Back)
end

local function laterne(pos: Vector3, parent: Instance)
	local mast =
		teil({ Name = "Laternenmast", Color = Color3.fromRGB(90, 96, 130), Shape = Enum.PartType.Cylinder }, parent)
	mast.Size = Vector3.new(7, 0.5, 0.5)
	mast.CFrame = CFrame.new(pos + Vector3.new(0, 3.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
	local kopf = teil(
		{ Name = "Laterne", Color = FARBE.Lampe, Material = Enum.Material.Neon, Shape = Enum.PartType.Ball },
		parent
	)
	kopf.Size = Vector3.new(1.4, 1.4, 1.4)
	kopf.Position = pos + Vector3.new(0, 7.4, 0)
	kopf.CanCollide = false
	if zaehler.lichter < 4 then
		local licht = Instance.new("PointLight")
		licht.Range = 18
		licht.Brightness = 0.8
		licht.Color = FARBE.Lampe
		licht.Parent = kopf
		zaehler.lichter += 1
	end
end

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------

local ordnerGlibbwiese: Instance? = nil

-- Rasen auf bewohnten Grundstücken (Carsten 2026-12-06: "bei bebauten Grundstücken das hohe Gras wegmachen").
-- Das hohe, wehende Gras ist die Terrain-Deko auf dem Material Grass. Steht ein Haus auf dem Grundstück, wird
-- jede Grass-Zelle im Zaun (und im schmalen Streifen bis zum Gehweg) zu LeafyGrass: kurzer, sattgrüner Rasen
-- ohne Halme. Wird das Grundstück frei, bekommen genau diese Zellen ihr Gras zurück.
local RASEN_RAND = 1 -- Studs über den Zaun hinaus (seitlich und hinten)
local RASEN_VORNE = 2.5 -- vorne bis an den Gehweg (die Grundstücke beginnen 2 Studs hinter ihm)
local gemaehtes: { [number]: { Vector3 } } = {} -- Grundstück -> Zellmitten, die wir zu Rasen gemacht haben

function Glibbwiese.rasen(nr: number, an: boolean): number
	local gs = Glibbwiese.grundstuecke()[nr]
	if not gs then
		return 0
	end
	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if not terrain then
		return 0
	end
	local halb = BREITE / 2 + RASEN_RAND
	-- Ausdehnung des Grundstücks in der Welt (es liegt achsenparallel), auf das 4er-Raster gerundet
	local a = (gs.cf * CFrame.new(-halb, 0, -RASEN_VORNE)).Position
	local b = (gs.cf * CFrame.new(halb, 0, TIEFE + RASEN_RAND)).Position
	local x0 = math.floor(math.min(a.X, b.X) / 4) * 4
	local x1 = math.ceil(math.max(a.X, b.X) / 4) * 4
	local z0 = math.floor(math.min(a.Z, b.Z) / 4) * 4
	local z1 = math.ceil(math.max(a.Z, b.Z) / 4) * 4
	local y0 = math.floor((BODEN - 8) / 4) * 4
	local y1 = math.ceil((BODEN + 4) / 4) * 4
	local region = Region3.new(Vector3.new(x0, y0, z0), Vector3.new(x1, y1, z1))
	local materialien, belegung = terrain:ReadVoxels(region, 4)
	local groesse = materialien.Size
	local GRAS, RASEN = Enum.Material.Grass, Enum.Material.LeafyGrass
	local geaendert = 0
	if an then
		local liste = gemaehtes[nr] or {}
		for i = 1, groesse.X do
			for k = 1, groesse.Z do
				local mitte = Vector3.new(x0 + (i - 0.5) * 4, BODEN, z0 + (k - 0.5) * 4)
				local lokal = gs.cf:PointToObjectSpace(mitte)
				if math.abs(lokal.X) <= halb and lokal.Z >= -RASEN_VORNE and lokal.Z <= TIEFE + RASEN_RAND then
					for j = 1, groesse.Y do
						if materialien[i][j][k] == GRAS then
							materialien[i][j][k] = RASEN
							table.insert(liste, Vector3.new(i, j, k))
							geaendert += 1
						end
					end
				end
			end
		end
		gemaehtes[nr] = liste
	else
		for _, z in gemaehtes[nr] or {} do
			if materialien[z.X][z.Y][z.Z] == RASEN then
				materialien[z.X][z.Y][z.Z] = GRAS
				geaendert += 1
			end
		end
		gemaehtes[nr] = nil
	end
	if geaendert > 0 then
		terrain:WriteVoxels(region, 4, materialien, belegung)
	end
	return geaendert
end

-- Das Modell eines Grundstücks (nach dem Bau), sonst nil
function Glibbwiese.modell(nr: number): Model?
	local o = ordnerGlibbwiese
	local m = o and o:FindFirstChild("Grundstueck" .. nr)
	return if m and m:IsA("Model") then m else nil
end

function Glibbwiese.bauen(ordner: Instance)
	zaehler.teile, zaehler.lichter = 0, 0
	local m = Instance.new("Model")
	m.Name = "Glibbwiese"
	local hindernisse = {}
	for _, gs in Glibbwiese.grundstuecke() do
		local ok, fehler = pcall(grundstueckBauen, gs, m)
		if not ok then
			warn("[Glibbwiese] Grundstück " .. gs.nr .. ": " .. tostring(fehler))
		end
		-- Natur hält sich vom ganzen Grundstück fern
		for _, t in { 8, 20, 32 } do
			local p = (gs.cf * CFrame.new(0, 0, t)).Position
			table.insert(hindernisse, { x = p.X, z = p.Z, r = 12 })
		end
	end
	pcall(torbogen, m)
	for reihe = 0, REIHEN, 2 do
		local z = Z_START + reihe * BREITE
		pcall(laterne, Vector3.new(STRASSE_X - 11.5, BODEN, z), m)
		pcall(laterne, Vector3.new(STRASSE_X + 11.5, BODEN, z + BREITE), m)
	end
	m.Parent = ordner
	ordnerGlibbwiese = m
	Workspace:SetAttribute("GlibbwieseFertig", true)
	print(
		string.format(
			"[Glibbwiese] %d Teile, %d Lichter, %d Grundstücke",
			zaehler.teile,
			zaehler.lichter,
			#Glibbwiese.grundstuecke()
		)
	)
	return {
		Briefkaesten = {},
		Parkplaetze = {},
		Wegpunkte = {},
		Hindernisse = hindernisse,
		Pflaster = {},
	}
end

return Glibbwiese
