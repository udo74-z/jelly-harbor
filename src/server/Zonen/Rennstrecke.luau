-- Rennstrecke: die Rennbahn für Beschleunigungsrennen östlich von Wackelhausen (Zone "Rennbahn",
-- x 560..952, z -512..-384, Boden eben auf 10). Alle Maße stehen in Shared/Rennbahn.luau.
--
-- Gebaut wird (Norden = -Z):
--   * vier gerade Asphalt-Bahnen von West nach Ost mit Startboxen, Startlinie und karierter Ziellinie
--   * Start-Ampel über den Bahnen: je Bahn Bereit (blau), drei Gelb, Grün und Rot (Frühstart).
--     Die Lichter schaltet der Client (Client/Rennen.luau), sie tragen den Tag "RennLicht"
--     mit den Attributen Bahn (1..4) und Lampe ("Bereit", "Gelb1", "Gelb2", "Gelb3", "Gruen", "Rot").
--   * Ziel-Brücke mit einer Zeit-Anzeige über jeder Bahn (Tag "RennTafel", Art "Bahn", Bahn 1..4) und
--     eine große Bestenliste an der Tribüne (Tag "RennTafel", Art "Bestenliste"). Die Texte schreibt
--     Server/Rennen.luau.
--   * Tribüne im Norden, Rückfahrt im Süden, Vorstart-Platz im Westen, Gelee-Polster am Ende des Auslaufs,
--     Torbogen an der Zufahrt und eine Tafel "So geht's".
--
-- API: Rennstrecke.bauen(ordner: Folder) -> ZonenErgebnis (Pflaster für das Gelände, sonst leer)

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rennbahn = require(ReplicatedStorage.Shared.Rennbahn)

local Rennstrecke = {}

local R = Rennbahn
local OBEN = R.OBEN
local AUFRECHT = CFrame.Angles(0, 0, math.rad(90))
local MAX_LICHTER = 6

local F = {
	Asphalt = Color3.fromRGB(78, 80, 96),
	AsphaltHell = Color3.fromRGB(98, 100, 116),
	Weiss = Color3.fromRGB(250, 250, 255),
	Schwarz = Color3.fromRGB(40, 40, 52),
	Gelb = Color3.fromRGB(255, 214, 92),
	Rosa = Color3.fromRGB(255, 150, 186),
	RosaHell = Color3.fromRGB(255, 206, 222),
	Minze = Color3.fromRGB(150, 222, 196),
	Himmel = Color3.fromRGB(140, 196, 250),
	Flieder = Color3.fromRGB(196, 176, 240),
	Beton = Color3.fromRGB(214, 210, 222),
	Gestell = Color3.fromRGB(92, 96, 128),
	Kasten = Color3.fromRGB(56, 58, 78),
	Holz = Color3.fromRGB(214, 170, 120),
	Tinte = Color3.fromRGB(62, 70, 118),
}

-- Farben der Ampel-Lampen (an); aus sind sie dunkel (Client/Rennen.luau)
Rennstrecke.LAMPEN = {
	{ name = "Bereit", farbe = Color3.fromRGB(110, 190, 255) },
	{ name = "Gelb1", farbe = Color3.fromRGB(255, 196, 60) },
	{ name = "Gelb2", farbe = Color3.fromRGB(255, 196, 60) },
	{ name = "Gelb3", farbe = Color3.fromRGB(255, 196, 60) },
	{ name = "Gruen", farbe = Color3.fromRGB(90, 230, 120) },
	{ name = "Rot", farbe = Color3.fromRGB(255, 80, 90) },
}

local zaehler = { teile = 0, lichter = 0 }

----------------------------------------------------------------------
-- Bau-Helfer
----------------------------------------------------------------------

local function sicher(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[Rennstrecke] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
	end
end

local function teil(
	eltern: Instance,
	name: string,
	groesse: Vector3,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	form: Enum.PartType?,
	kollision: boolean?
): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Name = name
	if form then
		p.Shape = form
	end
	p.Size = groesse
	p.CFrame = cf
	p.Color = farbe
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = kollision ~= false
	if not p.CanCollide then
		p.CanQuery = false
		p.CanTouch = false
	end
	if math.max(groesse.X, groesse.Y, groesse.Z) < 1.5 then
		p.CastShadow = false
	end
	p.Parent = eltern
	zaehler.teile += 1
	return p
end

-- Flaches Rechteck auf dem Boden (x0..x1, z0..z1), Oberkante oben
local function flaeche(
	eltern: Instance,
	name: string,
	x0: number,
	z0: number,
	x1: number,
	z1: number,
	oben: number,
	dicke: number,
	farbe: Color3,
	material: Enum.Material?,
	kollision: boolean?
): Part
	return teil(
		eltern,
		name,
		Vector3.new(x1 - x0, dicke, z1 - z0),
		CFrame.new((x0 + x1) / 2, oben - dicke / 2, (z0 + z1) / 2),
		farbe,
		material,
		nil,
		kollision
	)
end

-- Farbe auf dem Asphalt (ohne Kollision, ganz dünn)
local function farbstrich(eltern: Instance, name: string, x0: number, z0: number, x1: number, z1: number, farbe: Color3)
	return flaeche(eltern, name, x0, z0, x1, z1, OBEN + 0.04, 0.05, farbe, Enum.Material.SmoothPlastic, false)
end

-- Stehender Zylinder (Pfosten)
local function pfosten(
	eltern: Instance,
	name: string,
	x: number,
	z: number,
	unten: number,
	h: number,
	d: number,
	farbe: Color3
)
	return teil(
		eltern,
		name,
		Vector3.new(h, d, d),
		CFrame.new(x, unten + h / 2, z) * AUFRECHT,
		farbe,
		Enum.Material.Metal,
		Enum.PartType.Cylinder
	)
end

local function markiere(inst: Instance, tag: string)
	pcall(function()
		CollectionService:AddTag(inst, tag)
	end)
end

local function schrift(p: BasePart, text: string, seite: Enum.NormalId, farbe: Color3, pps: number?): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Schrift" .. seite.Name
	gui.Face = seite
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pps or 30
	gui.LightInfluence = 0.15
	local t = Instance.new("TextLabel")
	t.Name = "Text"
	t.Size = UDim2.fromScale(0.94, 0.86)
	t.Position = UDim2.fromScale(0.03, 0.07)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextWrapped = true
	t.TextColor3 = farbe
	t.Text = text
	t.Parent = gui
	gui.Parent = p
	return t
end

local function nachtlicht(p: BasePart, reichweite: number?)
	markiere(p, "Nachtlicht")
	if reichweite and zaehler.lichter < MAX_LICHTER then
		zaehler.lichter += 1
		local licht = Instance.new("PointLight")
		licht.Range = reichweite
		licht.Brightness = 1.3
		licht.Color = Color3.fromRGB(255, 224, 180)
		licht.Shadows = false
		licht.Enabled = false
		licht.Parent = p
	end
end

local function modell(name: string, eltern: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = eltern
	return m
end

----------------------------------------------------------------------
-- Asphalt und Markierungen
----------------------------------------------------------------------

local pflaster: { { [string]: number } } = {}

local function asphalt(m: Instance, name: string, x0: number, z0: number, x1: number, z1: number, farbe: Color3?)
	flaeche(m, name, x0, z0, x1, z1, OBEN, 1.2, farbe or F.Asphalt, Enum.Material.Asphalt)
	table.insert(pflaster, { x0 = x0, z0 = z0, x1 = x1, z1 = z1 })
end

local function baueAsphalt(zone: Instance)
	local m = modell("Asphalt", zone)
	local S = R.STREIFEN
	local V = R.VORSTART
	-- Rennbahn von den Startboxen bis zu den Polstern
	asphalt(m, "Bahnen", V.x1, S.z0, R.POLSTER_X, S.z1)
	-- Vorstart-Platz (etwas heller), Rückfahrt und Zufahrt
	asphalt(m, "Vorstart", V.x0, S.z0, V.x1, V.z1, F.AsphaltHell)
	asphalt(m, "Rueckfahrt", V.x1, R.RUECK.z0 - 2, R.POLSTER_X, R.RUECK.z1)
	asphalt(m, "Zufahrt", R.ZUFAHRT.x - 8, V.z1, R.ZUFAHRT.x + 8, R.ZONE.z1 + 2, F.AsphaltHell)
end

local function baueMarkierungen(zone: Instance)
	local m = modell("Markierungen", zone)
	local S = R.STREIFEN
	local B = R.BAHN_BREITE
	-- Randlinien der Rennbahn
	farbstrich(m, "RandNord", R.BOX_X0, S.z0 + 0.4, R.POLSTER_X - 2, S.z0 + 0.9, F.Weiss)
	farbstrich(m, "RandSued", R.BOX_X0, S.z1 - 0.9, R.POLSTER_X - 2, S.z1 - 0.4, F.Weiss)
	-- gestrichelte Linien zwischen den Bahnen, von der Startlinie bis zur Ziellinie
	for i = 1, #R.BAHNEN - 1 do
		local z = (R.BAHNEN[i] + R.BAHNEN[i + 1]) / 2
		local x = R.START_X + 2
		while x < R.ZIEL_X - 2 do
			farbstrich(m, "Bahnlinie", x, z - 0.25, math.min(x + 6, R.ZIEL_X - 2), z + 0.25, F.Weiss)
			x += 12
		end
		-- in den Startboxen durchgezogen
		farbstrich(m, "Boxlinie", R.BOX_X0, z - 0.25, R.START_X, z + 0.25, F.Gelb)
	end
	-- Startboxen: gelber Rahmen hinten, Bahn-Nummer auf dem Asphalt
	for i, bz in R.BAHNEN do
		farbstrich(m, "BoxHinten", R.BOX_X0, bz - B / 2 + 1, R.BOX_X0 + 0.6, bz + B / 2 - 1, F.Gelb)
		local nummer = flaeche(
			m,
			"BahnNummer" .. i,
			R.BOX_X0 - 9,
			bz - 4,
			R.BOX_X0 - 1,
			bz + 4,
			OBEN + 0.04,
			0.05,
			F.AsphaltHell,
			nil,
			false
		)
		nummer.Transparency = 1
		local t = schrift(nummer, tostring(i), Enum.NormalId.Top, F.Gelb, 20)
		t.Rotation = 90
	end
	-- Startlinie (weiß) und Ziellinie (kariert)
	farbstrich(m, "Startlinie", R.START_X - 0.6, S.z0 + 1, R.START_X, S.z1 - 1, F.Weiss)
	local feld = 2
	local reihe = 0
	for x = R.ZIEL_X - feld * 2, R.ZIEL_X - feld, feld do
		reihe += 1
		local z = S.z0 + 1
		local n = reihe
		while z + feld <= S.z1 - 1 + 0.01 do
			farbstrich(m, "Ziellinie", x, z, x + feld, z + feld, if n % 2 == 0 then F.Schwarz else F.Weiss)
			z += feld
			n += 1
		end
	end
	-- Pfeile auf der Rückfahrt (zeigen nach Westen)
	local rz = (R.RUECK.z0 + R.RUECK.z1) / 2
	for x = R.WENDE_X - 40, R.START_X + 20, -70 do
		farbstrich(m, "Pfeil", x, rz - 0.3, x + 8, rz + 0.3, F.Weiss)
		-- Spitze: auf die Ecke gestelltes Quadrat am Westende
		teil(
			m,
			"PfeilSpitze",
			Vector3.new(2.6, 0.05, 2.6),
			CFrame.new(x, OBEN + 0.04, rz) * CFrame.Angles(0, math.rad(45), 0),
			F.Weiss,
			nil,
			nil,
			false
		)
	end
	-- Abstands-Tafeln am Nordrand: 50, 100, 150, 200 Studs nach der Startlinie
	for _, d in { 50, 100, 150, 200 } do
		local x = R.START_X + d
		-- auf der Nordmauer (die Tribüne beginnt direkt dahinter)
		pfosten(m, "TafelPfosten", x, S.z0 - 1, OBEN, 5.5, 0.4, F.Gestell)
		local tafel = teil(m, "Abstand", Vector3.new(0.4, 2, 3.4), CFrame.new(x, OBEN + 6.5, S.z0 - 1), F.Weiss)
		schrift(tafel, tostring(d), Enum.NormalId.Left, F.Tinte, 30)
		schrift(tafel, tostring(d), Enum.NormalId.Right, F.Tinte, 30)
	end
end

----------------------------------------------------------------------
-- Mauern, Polster und Zaun
----------------------------------------------------------------------

-- Niedrige Mauer mit rosa-weißen Streifen oben (wie Curbs), von (x0, z) nach (x1, z)
local function mauer(
	eltern: Instance,
	name: string,
	x0: number,
	x1: number,
	zMitte: number,
	dicke: number,
	hoehe: number
)
	local m = modell(name, eltern)
	flaeche(
		m,
		"Mauer",
		x0,
		zMitte - dicke / 2,
		x1,
		zMitte + dicke / 2,
		OBEN + hoehe,
		hoehe + 1,
		F.Beton,
		Enum.Material.Concrete
	)
	local x = x0
	local n = 0
	while x < x1 - 0.01 do
		local x2 = math.min(x + 6, x1)
		flaeche(
			m,
			"Streifen",
			x,
			zMitte - dicke / 2 - 0.05,
			x2,
			zMitte + dicke / 2 + 0.05,
			OBEN + hoehe + 0.3,
			0.3,
			if n % 2 == 0 then F.Rosa else F.Weiss,
			nil,
			false
		)
		x = x2
		n += 1
	end
	return m
end

local function baueMauern(zone: Instance)
	local S = R.STREIFEN
	-- Nordmauer zwischen Bahn 1 und Tribüne (der Vorstart bleibt nach Westen offen: Pfad von Wackelhausen)
	mauer(zone, "Nordmauer", R.BOX_X0 - 10, R.POLSTER_X, S.z0 - 1, 2, 2.5)
	-- Trennmauer zwischen Bahn 4 und Rückfahrt (offen am Start und an der Wende)
	mauer(zone, "Trennmauer", R.START_X + 2, R.WENDE_X, S.z1 + 1, 2, 1.6)
	-- Südzaun (niedrig) entlang der Rückfahrt, Lücke für die Zufahrt
	mauer(zone, "Suedmauer", R.ZUFAHRT.x + 10, R.POLSTER_X, R.RUECK.z1 + 1, 2, 1.2)

	-- Gelee-Polster am Ende des Auslaufs: dicke, weiche Kissen in Pastell
	local p = modell("Polster", zone)
	local farben = { F.Rosa, F.Minze, F.Himmel, F.Flieder, F.Gelb }
	local n = 0
	local z = S.z0 - 1
	while z < R.RUECK.z1 do
		n += 1
		local kissen = teil(
			p,
			"Kissen",
			Vector3.new(5, 4.5, 6),
			CFrame.new(R.POLSTER_X + 2.5, OBEN + 2.25, z + 3),
			farben[(n - 1) % #farben + 1],
			Enum.Material.SmoothPlastic
		)
		kissen.Transparency = 0.15
		local rund = Instance.new("SpecialMesh")
		rund.MeshType = Enum.MeshType.Sphere
		rund.Scale = Vector3.new(1.05, 1.1, 1.05)
		rund.Parent = kissen
		z += 6
	end
	-- Rückwand hinter den Kissen
	flaeche(
		p,
		"Rueckwand",
		R.POLSTER_X + 5,
		S.z0 - 2,
		R.POLSTER_X + 7,
		R.RUECK.z1 + 2,
		OBEN + 5,
		6,
		F.Beton,
		Enum.Material.Concrete
	)
end

----------------------------------------------------------------------
-- Start-Ampel und Ziel-Brücke
----------------------------------------------------------------------

-- Brücke quer über alle Bahnen bei x: zwei Pfosten und ein Balken in Höhe hoehe
local function bruecke(eltern: Instance, name: string, x: number, hoehe: number, farbe: Color3): Model
	local m = modell(name, eltern)
	local S = R.STREIFEN
	-- Pfosten stehen in der Nordmauer und in der Trennmauer
	local zN, zS = S.z0 - 1, S.z1 + 1
	pfosten(m, "PfostenNord", x, zN, OBEN - 0.5, hoehe + 1.5, 1.6, F.Gestell)
	pfosten(m, "PfostenSued", x, zS, OBEN - 0.5, hoehe + 1.5, 1.6, F.Gestell)
	teil(m, "Balken", Vector3.new(2.4, 2.4, zS - zN + 3), CFrame.new(x, OBEN + hoehe, (zN + zS) / 2), farbe)
	return m
end

local function baueAmpel(zone: Instance)
	local x = R.AMPEL_X
	local m = bruecke(zone, "StartAmpel", x, 19, F.Rosa)
	-- Schild "START" über dem Balken
	local schild = teil(
		m,
		"Schild",
		Vector3.new(0.6, 3, 18),
		CFrame.new(x, OBEN + 21.7, (R.STREIFEN.z0 + R.STREIFEN.z1) / 2),
		F.Weiss
	)
	schrift(schild, "START", Enum.NormalId.Left, F.Tinte, 24)
	schrift(schild, "START", Enum.NormalId.Right, F.Tinte, 24)
	-- je Bahn ein Lichter-Kasten unter dem Balken, Lampen nach Westen (zu den Fahrern)
	-- Kästen und Lampen ohne Kollision: hohe Autos und Glibbs auf dem Dach passen immer darunter durch
	local abstand = 1.45
	local anzahl = #Rennstrecke.LAMPEN
	local hoeheKasten = anzahl * abstand + 0.8
	local oberkante = OBEN + 17.8
	for i, bz in R.BAHNEN do
		local kasten = teil(
			m,
			"Kasten" .. i,
			Vector3.new(1.6, hoeheKasten, 2.6),
			CFrame.new(x, oberkante - hoeheKasten / 2, bz),
			F.Kasten,
			nil,
			nil,
			false
		)
		kasten.CastShadow = false
		-- Bahn-Nummer auf dem Kasten (für die Zuschauer von der Seite gut genug)
		local nummer = teil(m, "Nummer" .. i, Vector3.new(1.6, 1.4, 2.6), CFrame.new(x, oberkante + 0.7, bz), F.Weiss)
		schrift(nummer, tostring(i), Enum.NormalId.Left, F.Tinte, 30)
		schrift(nummer, tostring(i), Enum.NormalId.Right, F.Tinte, 30)
		for k, lampe in Rennstrecke.LAMPEN do
			local y = oberkante - 0.4 - (k - 0.5) * abstand
			-- Lampen auf beiden Seiten: nach Westen für die Fahrer, nach Osten für die Tribüne
			for _, seite in { -1, 1 } do
				local licht = teil(
					m,
					"Lampe" .. lampe.name,
					Vector3.new(1.15, 1.15, 1.15),
					CFrame.new(x + seite * 0.75, y, bz),
					lampe.farbe:Lerp(F.Kasten, 0.75),
					Enum.Material.SmoothPlastic,
					Enum.PartType.Ball,
					false
				)
				licht:SetAttribute("Bahn", i)
				licht:SetAttribute("Lampe", lampe.name)
				licht:SetAttribute("Farbe", lampe.farbe)
				markiere(licht, "RennLicht")
			end
		end
	end
end

local function baueZiel(zone: Instance)
	local x = R.ZIEL_X + 1
	local m = bruecke(zone, "ZielBruecke", x, 15, F.Schwarz)
	-- Karo-Banner auf dem Balken
	local S = R.STREIFEN
	local z = S.z0 - 4.5
	local n = 0
	while z < S.z1 + 4.5 do
		n += 1
		for reihe = 0, 1 do
			teil(
				m,
				"Karo",
				Vector3.new(2.5, 1.2, 1.5),
				CFrame.new(x, OBEN + 14.4 + reihe * 1.2, z + 0.75),
				if (n + reihe) % 2 == 0 then F.Schwarz else F.Weiss,
				nil,
				nil,
				false
			)
		end
		z += 1.5
	end
	local schild = teil(m, "Schild", Vector3.new(0.6, 3, 14), CFrame.new(x, OBEN + 18.2, (S.z0 + S.z1) / 2), F.Gelb)
	schrift(schild, "ZIEL", Enum.NormalId.Left, F.Tinte, 24)
	schrift(schild, "ZIEL", Enum.NormalId.Right, F.Tinte, 24)
	-- Zeit-Anzeige je Bahn unter dem Balken (beide Seiten), Text schreibt Rennen.luau
	for i, bz in R.BAHNEN do
		local tafel =
			teil(m, "Zeit" .. i, Vector3.new(0.8, 2.6, 11), CFrame.new(x, OBEN + 11.6, bz), F.Kasten, nil, nil, false)
		tafel:SetAttribute("Art", "Bahn")
		tafel:SetAttribute("Bahn", i)
		local w = schrift(tafel, "Bahn " .. i, Enum.NormalId.Left, F.Gelb, 24)
		local o = schrift(tafel, "Bahn " .. i, Enum.NormalId.Right, F.Gelb, 24)
		w.Font = Enum.Font.Code
		o.Font = Enum.Font.Code
		markiere(tafel, "RennTafel")
	end
end

----------------------------------------------------------------------
-- Tribüne, Bestenliste, Torbogen, Erklär-Tafel und Lampen
----------------------------------------------------------------------

local TRIBUENE = { x0 = 650, x1 = 830 }

local function baueTribuene(zone: Instance)
	local m = modell("Tribuene", zone)
	local S = R.STREIFEN
	local vorne = S.z0 - 3 -- Vorderkante (zur Bahn)
	local stufen = 4
	local tiefe = 4
	local farben = { F.RosaHell, F.Weiss, F.RosaHell, F.Weiss }
	for k = 1, stufen do
		local z1 = vorne - (k - 1) * tiefe
		local z0 = z1 - tiefe
		flaeche(
			m,
			"Stufe" .. k,
			TRIBUENE.x0,
			z0,
			TRIBUENE.x1,
			z1,
			OBEN + k * 1.6,
			1.6 * k + 1,
			F.Beton,
			Enum.Material.Concrete
		)
		-- Sitzbank auf jeder Stufe
		flaeche(
			m,
			"Bank" .. k,
			TRIBUENE.x0 + 2,
			z0 + 1.2,
			TRIBUENE.x1 - 2,
			z0 + 2.6,
			OBEN + k * 1.6 + 1,
			1,
			farben[k],
			Enum.Material.Wood
		)
	end
	-- Treppe an beiden Enden
	for _, x in { TRIBUENE.x0 - 2, TRIBUENE.x1 + 2 } do
		for k = 1, stufen do
			local z1 = vorne - (k - 1) * tiefe
			flaeche(
				m,
				"Treppe",
				x - 2,
				z1 - tiefe,
				x + 2,
				z1,
				OBEN + k * 1.6,
				1.6 * k + 1,
				F.Beton,
				Enum.Material.Concrete
			)
		end
	end
	-- Dach auf Pfosten, gestreift in Pastell
	local hinten = vorne - stufen * tiefe
	local dachY = OBEN + stufen * 1.6 + 9
	for x = TRIBUENE.x0, TRIBUENE.x1, 30 do
		pfosten(m, "DachPfosten", x, hinten + 1, OBEN, dachY - OBEN, 0.8, F.Gestell)
	end
	local streifen = { F.Rosa, F.Weiss, F.Himmel, F.Weiss }
	local n = 0
	for x = TRIBUENE.x0 - 2, TRIBUENE.x1 + 1, 10 do
		n += 1
		local dach = teil(
			m,
			"Dach",
			Vector3.new(10, 0.6, stufen * tiefe + 6),
			CFrame.new(x + 5, dachY, (vorne + hinten) / 2 + 1) * CFrame.Angles(math.rad(-8), 0, 0),
			streifen[(n - 1) % #streifen + 1]
		)
		dach.CastShadow = true
	end
	-- Rückwand
	flaeche(
		m,
		"Rueckwand",
		TRIBUENE.x0 - 4,
		hinten - 1,
		TRIBUENE.x1 + 4,
		hinten,
		dachY,
		dachY - OBEN + 1,
		F.Beton,
		Enum.Material.Concrete
	)
	-- Fähnchen auf dem Dach
	local fahnen = { F.Rosa, F.Gelb, F.Minze, F.Himmel, F.Flieder }
	local i = 0
	for x = TRIBUENE.x0 + 10, TRIBUENE.x1 - 10, 20 do
		i += 1
		pfosten(m, "Fahnenstange", x, hinten + 2, dachY, 6, 0.3, F.Weiss)
		teil(
			m,
			"Fahne",
			Vector3.new(3, 1.8, 0.15),
			CFrame.new(x + 1.6, dachY + 5, hinten + 2),
			fahnen[(i - 1) % #fahnen + 1],
			nil,
			nil,
			false
		)
	end
end

local function baueBestenliste(zone: Instance)
	local m = modell("Bestenliste", zone)
	local x = TRIBUENE.x1 + 30
	local z = R.STREIFEN.z0 - 12
	pfosten(m, "Bein", x - 9, z, OBEN, 10, 1.2, F.Gestell)
	pfosten(m, "Bein", x + 9, z, OBEN, 10, 1.2, F.Gestell)
	local rahmen = teil(m, "Rahmen", Vector3.new(24, 15, 1.2), CFrame.new(x, OBEN + 17, z), F.Rosa)
	rahmen.CastShadow = true
	local tafel = teil(m, "Tafel", Vector3.new(22, 13, 0.4), CFrame.new(x, OBEN + 17, z + 0.7), F.Kasten)
	tafel:SetAttribute("Art", "Bestenliste")
	local t = schrift(tafel, "BESTZEITEN\n–", Enum.NormalId.Back, F.Gelb, 20)
	t.Font = Enum.Font.Code
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextYAlignment = Enum.TextYAlignment.Top
	markiere(tafel, "RennTafel")
	-- Rückseite (Richtung Berge) einfach beschriften
	schrift(rahmen, "RENNBAHN", Enum.NormalId.Front, F.Weiss, 12)
end

local function baueTorbogen(zone: Instance)
	local m = modell("Torbogen", zone)
	local x, z = R.ZUFAHRT.x, R.ZONE.z1 - 6
	pfosten(m, "Saeule", x - 11, z, OBEN - 0.5, 13, 1.6, F.Rosa)
	pfosten(m, "Saeule", x + 11, z, OBEN - 0.5, 13, 1.6, F.Rosa)
	local schild = teil(m, "Schild", Vector3.new(26, 4, 0.8), CFrame.new(x, OBEN + 13.5, z), F.Weiss)
	schrift(schild, "🏁 RENNBAHN 🏁", Enum.NormalId.Back, F.Tinte, 18)
	schrift(schild, "🏁 RENNBAHN 🏁", Enum.NormalId.Front, F.Tinte, 18)
	for _, sx in { -11, 11 } do
		local kugel = teil(
			m,
			"Kugel",
			Vector3.new(2.6, 2.6, 2.6),
			CFrame.new(x + sx, OBEN + 13.6, z),
			F.Gelb,
			Enum.Material.SmoothPlastic,
			Enum.PartType.Ball
		)
		nachtlicht(kugel, if sx < 0 then 28 else nil)
	end
end

local function baueErklaerung(zone: Instance)
	local m = modell("SoGehts", zone)
	local V = R.VORSTART
	local x, z = V.x0 + 2, (R.STREIFEN.z0 + V.z1) / 2
	pfosten(m, "Bein", x, z - 5, OBEN, 5, 0.6, F.Gestell)
	pfosten(m, "Bein", x, z + 5, OBEN, 5, 0.6, F.Gestell)
	local tafel = teil(m, "Tafel", Vector3.new(0.6, 8, 13), CFrame.new(x, OBEN + 8, z), F.Weiss)
	local t = schrift(
		tafel,
		"SO GEHT'S\n1. Auto holen (Taste V)\n2. In eine Startbox fahren und anhalten\n"
			.. "3. Gelb, Gelb, Gelb ... bei GRÜN Vollgas!\nZu früh los = Frühstart, raus!",
		Enum.NormalId.Right,
		F.Tinte,
		26
	)
	t.TextXAlignment = Enum.TextXAlignment.Left
	-- Rand in Rosa
	teil(m, "Rahmen", Vector3.new(0.4, 8.6, 13.6), CFrame.new(x - 0.4, OBEN + 8, z), F.Rosa)
end

local function baueLampen(zone: Instance)
	local m = modell("Lampen", zone)
	local S = R.STREIFEN
	-- Mastleuchten an der Nordmauer und an der Südmauer
	local mitLicht = 0
	for x = R.START_X + 30, R.POLSTER_X - 20, 80 do
		for _, z in { S.z0 - 1, R.RUECK.z1 + 1 } do
			pfosten(m, "Mast", x, z, OBEN, 12, 0.6, F.Gestell)
			local kopf = teil(
				m,
				"Leuchte",
				Vector3.new(1.6, 1.6, 1.6),
				CFrame.new(x, OBEN + 12.4, z),
				Color3.fromRGB(255, 236, 200),
				Enum.Material.SmoothPlastic,
				Enum.PartType.Ball
			)
			mitLicht += 1
			nachtlicht(kopf, if mitLicht % 2 == 1 then 40 else nil)
		end
	end
end

----------------------------------------------------------------------
-- bauen()
----------------------------------------------------------------------

function Rennstrecke.bauen(ordner: Folder)
	zaehler.teile = 0
	zaehler.lichter = 0
	table.clear(pflaster)

	local zone = Instance.new("Folder")
	zone.Name = "Rennbahn"
	zone.Parent = ordner

	sicher("Asphalt", function()
		baueAsphalt(zone)
	end)
	sicher("Markierungen", function()
		baueMarkierungen(zone)
	end)
	sicher("Mauern", function()
		baueMauern(zone)
	end)
	sicher("Ampel", function()
		baueAmpel(zone)
	end)
	sicher("Ziel", function()
		baueZiel(zone)
	end)
	sicher("Tribuene", function()
		baueTribuene(zone)
	end)
	sicher("Bestenliste", function()
		baueBestenliste(zone)
	end)
	sicher("Torbogen", function()
		baueTorbogen(zone)
	end)
	sicher("Erklaerung", function()
		baueErklaerung(zone)
	end)
	sicher("Lampen", function()
		baueLampen(zone)
	end)

	print(string.format("[Rennstrecke] %d Teile, %d Lichter", zaehler.teile, zaehler.lichter))
	return {
		Briefkaesten = {},
		Parkplaetze = {},
		Wegpunkte = {},
		Hindernisse = {},
		Pflaster = table.clone(pflaster),
		Teile = zaehler.teile,
		Lichter = zaehler.lichter,
	}
end

return Rennstrecke
