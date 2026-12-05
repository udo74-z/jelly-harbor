-- Autohaus (Stadtinsel, 150°, r 192): Showroom mit Glasfront, sechs Drehtellern mit den Autos aus dem
-- Autohaus, Preisschildern zum Ansehen, Abholplatz an der Seite und bunter Vorplatz.
--
-- WorldBuilder ruft Autohaus.bauen(welt, cf, hilfen) auf:
--   cf      Mitte des alten Platzhalters auf Bodenhöhe (BODEN), Blick zur Inselmitte (lokal -Z)
--   hilfen  { pflaster = function(cf, breiteX, laengeZ), hindernis = function(pos) }
-- Rückgabe: { modell, abholplaetze = { CFrame }, mitte = Vector3, eingang = Vector3 }
--
-- Lokale Lage (Studs, +X = rechts von der Stadt aus gesehen, +Z = von der Stadt weg):
--   Hof (Pflaster)  x -29..40, z -14..42      Showroom  x -27..27, z -2..38 (Glasfront bei z -2)
--   Drehteller      x -17, 0, 17 und z 10, 27  Abholplatz x 29..39 (zwei Plätze bei z 8 und 24)
-- Die Autos auf den Drehtellern drehen sich auf dem Client (Tag "Dreht", siehe Client/Drehteile.luau).
-- Ihr Preisschild hat den Prompt "Ansehen" (Tag "AutohausPrompt", Attribut Fahrzeugtyp): Der Client
-- (Client/Autohaus.luau) öffnet dann die Infokarte.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Automodelle = require(ReplicatedStorage.Shared.Automodelle)
local Fahrzeugtypen = require(ReplicatedStorage.Shared.Fahrzeugtypen)

local Autohaus = {}

Autohaus.PROMPT_TAG = "AutohausPrompt"

local OBEN = 0.4 -- Oberkante des Hofpflasters über BODEN
local BODEN_INNEN = 0.5 -- Oberkante des Showroom-Bodens
local WAND_H = 14
local TELLER_X = { -17, 0, 17 }
local TELLER_Z = { 10, 27 }
local TELLER_D = 13.2
local ABHOL_X = 34
local ABHOL_Z = { 8, 24 }

local F = {
	Hof = Color3.fromRGB(230, 228, 240),
	HofStreifen = Color3.fromRGB(214, 210, 230),
	Boden = Color3.fromRGB(224, 220, 236), -- nicht reinweiß: nachts mit Lampen sonst überstrahlt
	Wand = Color3.fromRGB(242, 236, 228),
	Sockel = Color3.fromRGB(196, 178, 246),
	Saeule = Color3.fromRGB(255, 255, 255),
	Glas = Color3.fromRGB(190, 226, 248),
	Gelee = Color3.fromRGB(255, 150, 190),
	GeleeHell = Color3.fromRGB(255, 196, 220),
	Dach = Color3.fromRGB(236, 230, 250),
	Schild = Color3.fromRGB(110, 170, 236),
	SchildText = Color3.fromRGB(255, 255, 255),
	Tinte = Color3.fromRGB(62, 70, 118),
	Teller = Color3.fromRGB(232, 232, 242),
	Metall = Color3.fromRGB(150, 156, 178),
	Linie = Color3.fromRGB(252, 250, 240),
	Lampe = Color3.fromRGB(255, 232, 170),
	Gruen = Color3.fromRGB(120, 196, 120),
	Erde = Color3.fromRGB(150, 110, 84),
}
local BUNT = {
	Color3.fromRGB(255, 150, 170),
	Color3.fromRGB(130, 214, 190),
	Color3.fromRGB(130, 186, 244),
	Color3.fromRGB(255, 220, 120),
	Color3.fromRGB(186, 162, 238),
	Color3.fromRGB(255, 178, 130),
}

local AUFRECHT = CFrame.Angles(0, 0, math.rad(90))

-- Abschnitt: kleine Helfer -------------------------------------------------------------------------

local basis = CFrame.new()
local function L(x: number, y: number, z: number): CFrame
	return basis * CFrame.new(x, y, z)
end

local function teil(
	eltern: Instance,
	name: string,
	groesse: Vector3,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	form: string?,
	kollision: boolean?
): BasePart
	local p: BasePart
	if form == "Keil" then
		p = Instance.new("WedgePart")
	else
		local part = Instance.new("Part")
		if form == "Zylinder" then
			part.Shape = Enum.PartType.Cylinder
		elseif form == "Kugel" then
			part.Shape = Enum.PartType.Ball
		end
		p = part
	end
	p.Name = name
	p.Anchored = true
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
	if math.max(groesse.X, groesse.Y, groesse.Z) < 1.2 then
		p.CastShadow = false
	end
	if form == "Ellipsoid" then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end
	p.Parent = eltern
	return p
end

-- Stehender Zylinder: unten = Mitte der Unterseite (lokal), h = Höhe
local function saeule(
	eltern: Instance,
	name: string,
	x: number,
	y: number,
	z: number,
	h: number,
	d: number,
	farbe: Color3,
	kollision: boolean?
)
	return teil(eltern, name, Vector3.new(h, d, d), L(x, y + h / 2, z) * AUFRECHT, farbe, nil, "Zylinder", kollision)
end

local function nachtlicht(p: BasePart, reichweite: number?)
	pcall(function()
		CollectionService:AddTag(p, "Nachtlicht")
	end)
	if reichweite then
		local licht = Instance.new("PointLight")
		licht.Range = reichweite
		licht.Brightness = 1.2
		licht.Color = Color3.fromRGB(255, 220, 170)
		licht.Shadows = false
		licht.Enabled = false
		licht.Parent = p
	end
end

local function aufschrift(p: BasePart, text: string, seite: Enum.NormalId, farbe: Color3, pps: number?)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Schrift"
	gui.Face = seite
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pps or 40
	gui.LightInfluence = 0.2
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(0.92, 0.82)
	t.Position = UDim2.fromScale(0.04, 0.09)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.TextColor3 = farbe
	t.Text = text
	t.Parent = gui
	gui.Parent = p
	return t
end

-- Abschnitt: Teile des Autohauses ------------------------------------------------------------------

local function baueHof(m: Model, hilfen)
	-- Hof: x -29..40, z -14..42
	local hof = teil(m, "Hof", Vector3.new(69, 1, 56), L(5.5, OBEN - 0.5, 14), F.Hof, Enum.Material.Concrete)
	hof.Name = "Boden"
	hilfen.pflaster(L(5.5, 0, 14), 69, 56)
	-- Zufahrt bis zum Gehweg am Ring (r 162,8 = lokal z -29,2); Oberkante wie der Navi-Weg (8,38)
	local von, bis = -13.9, -29.5
	teil(m, "Zufahrt", Vector3.new(12, 1, von - bis), L(0, -0.12, (von + bis) / 2), F.Hof, Enum.Material.Concrete)
	hilfen.pflaster(L(0, 0, (von + bis) / 2), 12, von - bis)
	-- helle Streifen im Pflaster des Vorplatzes
	for i = 0, 7 do
		local x = -26 + i * 8.6
		teil(m, "Pflasterstreifen", Vector3.new(4.3, 0.05, 11.6), L(x, OBEN + 0.02, -8), F.HofStreifen, nil, nil, false)
	end
	-- Pfeile auf der Zufahrt
	for _, z in { -18, -25 } do
		teil(m, "Pfeil", Vector3.new(0.6, 0.05, 3.2), L(-2.6, 0.4, z), F.Linie, nil, nil, false)
		teil(m, "Pfeil", Vector3.new(0.6, 0.05, 3.2), L(2.6, 0.4, z + 1.5), F.Linie, nil, nil, false)
	end
end

local function baueShowroom(m: Model)
	local raum = Instance.new("Model")
	raum.Name = "Showroom"
	raum.Parent = m
	-- Boden: glänzend, minimal höher als der Hof
	local boden = teil(raum, "ShowroomBoden", Vector3.new(54, 0.3, 40), L(0, BODEN_INNEN - 0.15, 18), F.Boden)
	boden.Reflectance = 0.04
	-- Rückwand und Seitenwände (mit Sockelband)
	teil(raum, "Rueckwand", Vector3.new(56, WAND_H, 1), L(0, BODEN_INNEN + WAND_H / 2, 38.5), F.Wand)
	teil(raum, "Sockel", Vector3.new(56.2, 1.6, 1.2), L(0, BODEN_INNEN + 0.8, 38.4), F.Sockel, nil, nil, false)
	for _, sx in { -1, 1 } do
		local x = sx * 27.5
		teil(raum, "Seitenwand", Vector3.new(1, WAND_H, 41), L(x, BODEN_INNEN + WAND_H / 2, 18), F.Wand)
		teil(raum, "Sockel", Vector3.new(1.2, 1.6, 41.2), L(x, BODEN_INNEN + 0.8, 18), F.Sockel, nil, nil, false)
		-- runde Bullaugen-Fenster in der Seitenwand
		for _, z in { 6, 18, 30 } do
			local p = teil(
				raum,
				"Bullauge",
				Vector3.new(1.2, 4.2, 4.2),
				L(x, BODEN_INNEN + 8, z),
				F.Glas,
				Enum.Material.Glass,
				"Zylinder",
				false
			)
			p.Transparency = 0.3
			teil(
				raum,
				"Bullaugenrand",
				Vector3.new(1.1, 5, 5),
				L(x, BODEN_INNEN + 8, z),
				F.Sockel,
				nil,
				"Zylinder",
				false
			)
		end
	end

	-- Glasfront mit weißen Säulen, breite Öffnung in der Mitte (x -8..8, 10 hoch)
	local zF = -2
	for _, x in { -27, -18, -9, 9, 18, 27 } do
		saeule(raum, "Saeule", x, BODEN_INNEN, zF, WAND_H, 1.4, F.Saeule)
	end
	for _, feld in { { -22.5, 9 }, { -13.5, 9 }, { 13.5, 9 }, { 22.5, 9 } } do
		local p = teil(
			raum,
			"Glasfront",
			Vector3.new(feld[2] - 1.4, WAND_H, 0.4),
			L(feld[1], BODEN_INNEN + WAND_H / 2, zF),
			F.Glas,
			Enum.Material.Glass
		)
		p.Transparency = 0.55
	end
	local oberlicht = teil(
		raum,
		"Oberlicht",
		Vector3.new(16.6, WAND_H - 10, 0.4),
		L(0, BODEN_INNEN + 10 + (WAND_H - 10) / 2, zF),
		F.Glas,
		Enum.Material.Glass
	)
	oberlicht.Transparency = 0.55
	teil(raum, "Tuersturz", Vector3.new(18, 0.8, 1.2), L(0, BODEN_INNEN + 10, zF), F.Saeule)

	-- Gestreifte Markise über dem Eingang
	for i = 0, 7 do
		local x = -7 + i * 2
		local farbe = if i % 2 == 0 then F.Gelee else F.Saeule
		teil(
			raum,
			"Markise",
			Vector3.new(2, 0.3, 5),
			L(x, BODEN_INNEN + 10.6, zF - 2.2) * CFrame.Angles(math.rad(-18), 0, 0),
			farbe,
			nil,
			nil,
			false
		)
	end

	-- Dach mit Gelee-Rand: dicke runde Kante vorne, darunter Tropfen
	local dachY = BODEN_INNEN + WAND_H + 0.5
	teil(raum, "Dach", Vector3.new(57, 1, 42), L(0, dachY, 18), F.Dach)
	local rand =
		teil(raum, "Geleerand", Vector3.new(58, 2.6, 2.6), L(0, dachY + 0.3, zF - 0.4), F.Gelee, nil, "Zylinder", false)
	rand.Reflectance = 0.15
	for _, sx in { -1, 1 } do
		local p = teil(
			raum,
			"Geleerand",
			Vector3.new(43, 2.6, 2.6),
			L(sx * 28.5, dachY + 0.3, 18.5) * CFrame.Angles(0, math.rad(90), 0),
			F.Gelee,
			nil,
			"Zylinder",
			false
		)
		p.Reflectance = 0.15
	end
	local tropfen = {
		{ -24, 2.2 },
		{ -17.5, 3.4 },
		{ -11, 1.6 },
		{ -4.5, 2.6 },
		{ 4, 3.0 },
		{ 10.5, 1.8 },
		{ 17, 2.8 },
		{ 23.5, 2.0 },
	}
	for _, t in tropfen do
		local p = teil(
			raum,
			"Geleetropfen",
			Vector3.new(1.8, t[2] * 2, 1.8),
			L(t[1], dachY + 0.3, zF - 0.4),
			F.GeleeHell,
			nil,
			"Ellipsoid",
			false
		)
		p.Reflectance = 0.2
	end

	-- Dachschild auf zwei Stützen
	for _, x in { -12, 12 } do
		saeule(raum, "Schildstuetze", x, dachY + 0.5, 4, 3.5, 0.8, F.Metall, false)
	end
	local schild = teil(raum, "Dachschild", Vector3.new(34, 5.6, 1), L(0, dachY + 6.3, 4), F.Schild)
	aufschrift(schild, "GLIBB-AUTOHAUS", Enum.NormalId.Front, F.SchildText, 30)
	aufschrift(schild, "GLIBB-AUTOHAUS", Enum.NormalId.Back, F.SchildText, 30)
	teil(raum, "Schildrand", Vector3.new(34.8, 6.4, 0.8), L(0, dachY + 6.3, 4.15), F.Saeule, nil, nil, false)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Schild"
	gui.Size = UDim2.fromOffset(240, 56)
	gui.StudsOffset = Vector3.new(0, 6, 0)
	gui.MaxDistance = 160
	gui.LightInfluence = 0
	gui.Adornee = schild
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "🚗 Autohaus"
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeTransparency = 0.3
	label.TextStrokeColor3 = Color3.fromRGB(40, 60, 110)
	label.Parent = gui
	gui.Parent = schild

	-- Deckenlampen: runde Scheiben, vier Lampen immer an (drinnen ist es sonst düster). Kein Neon und
	-- schwache Lichter: zusammen mit dem hellen Raum überstrahlte es nachts alles (Carstens Foto 2026-12-05).
	for i, x in { -17, 0, 17 } do
		for _, z in { 10, 27 } do
			local lampe = teil(
				raum,
				"Deckenlampe",
				Vector3.new(0.4, 4.5, 4.5),
				L(x, BODEN_INNEN + WAND_H - 0.3, z) * AUFRECHT,
				F.Lampe,
				nil,
				"Zylinder",
				false
			)
			if z == 10 or i == 2 then
				local licht = Instance.new("PointLight")
				licht.Range = 22
				licht.Brightness = 0.4
				licht.Color = Color3.fromRGB(255, 236, 210)
				licht.Shadows = false
				licht.Parent = lampe
			end
		end
	end

	-- Infotafel an der Rückwand
	local tafel =
		teil(raum, "Infotafel", Vector3.new(20, 6.5, 0.4), L(0, BODEN_INNEN + 7.5, 37.8), F.Schild, nil, nil, false)
	local t = aufschrift(
		tafel,
		"So geht's: Preisschild antippen, Farbe aussuchen, kaufen!\n"
			.. "Deine Autos holst du überall mit „Meine Autos“ (Taste V).",
		Enum.NormalId.Front,
		F.SchildText,
		36
	)
	t.TextWrapped = true
	-- Streifen-Bild an der Rückwand
	for i, farbe in BUNT do
		local x = -26 + (i - 1) * 2
		teil(raum, "Wandstreifen", Vector3.new(1.2, 10, 0.2), L(x, BODEN_INNEN + 5.5, 37.9), farbe, nil, nil, false)
		teil(raum, "Wandstreifen", Vector3.new(1.2, 10, 0.2), L(-x, BODEN_INNEN + 5.5, 37.9), farbe, nil, nil, false)
	end
end

-- Drehteller mit Auto und Preisschild
local function baueTeller(m: Model, nummer: number, id: string, x: number, z: number)
	local typ = Fahrzeugtypen.get(id)
	if not typ then
		return
	end
	local platz = Instance.new("Model")
	platz.Name = "Drehteller_" .. id
	platz.Parent = m
	local farbe = BUNT[(nummer - 1) % #BUNT + 1]
	teil(
		platz,
		"Tellerrand",
		Vector3.new(0.4, TELLER_D + 0.6, TELLER_D + 0.6),
		L(x, BODEN_INNEN + 0.2, z) * AUFRECHT,
		farbe,
		nil,
		"Zylinder"
	)
	local teller = teil(
		platz,
		"Teller",
		Vector3.new(0.6, TELLER_D, TELLER_D),
		L(x, BODEN_INNEN + 0.3, z) * AUFRECHT,
		F.Teller,
		nil,
		"Zylinder"
	)
	teller.Reflectance = 0.1
	local leuchtring = teil(
		platz,
		"Leuchtring",
		Vector3.new(0.12, TELLER_D + 0.9, TELLER_D + 0.9),
		L(x, BODEN_INNEN + 0.06, z) * AUFRECHT,
		farbe,
		nil,
		"Zylinder",
		false
	)
	leuchtring.CastShadow = false -- (kein Neon: sechs leuchtende Ringe am Boden überstrahlten nachts)

	-- das Auto (ohne Kollision, es dreht sich ja), Blick zum Eingang
	local lack = Fahrzeugtypen.lack(typ.standardLack) or BUNT[1]
	local auto = Automodelle.bauen(typ.modell, lack, L(x, BODEN_INNEN + 0.6, z), nil)
	if auto then
		auto.Name = "Ausstellungsauto"
		for _, d in auto:GetDescendants() do
			if d:IsA("BasePart") then
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
			end
			-- Ausstellungsautos ohne Nachtlicht: sonst leuchten nachts 12 Scheinwerfer im Raum
			pcall(function()
				CollectionService:RemoveTag(d, "Nachtlicht")
			end)
		end
		local mitte = L(x, BODEN_INNEN + 0.6, z).Position
		auto:SetAttribute("Mitte", mitte)
		auto:SetAttribute("Achse", Vector3.new(0, 1, 0))
		auto:SetAttribute("Grad", if nummer % 2 == 0 then -9 else 9)
		auto:SetAttribute("Fahrzeugtyp", id)
		auto.Parent = platz
		pcall(function()
			CollectionService:AddTag(auto, "Dreht")
		end)
	end

	-- Preisschild vor dem Teller (schräges Pult auf einem Pfosten)
	local zS = z - TELLER_D / 2 - 1.6
	saeule(platz, "Pultpfosten", x, BODEN_INNEN, zS, 2.6, 0.35, F.Metall)
	local pult = teil(
		platz,
		"Preisschild",
		Vector3.new(4.6, 2.4, 0.3),
		L(x, BODEN_INNEN + 3.3, zS) * CFrame.Angles(math.rad(-30), 0, 0),
		F.Saeule
	)
	local t =
		aufschrift(pult, typ.name .. "\n" .. tostring(typ.preis or 0) .. " Perlen", Enum.NormalId.Front, F.Tinte, 50)
	t.TextWrapped = true
	teil(
		platz,
		"Pultrand",
		Vector3.new(4.9, 2.7, 0.2),
		L(x, BODEN_INNEN + 3.3, zS + 0.1) * CFrame.Angles(math.rad(-30), 0, 0),
		farbe,
		nil,
		nil,
		false
	)

	local punkt = Instance.new("Attachment")
	punkt.Name = "AnsehenPunkt"
	punkt.Parent = pult
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "AnsehenPrompt"
	prompt.ActionText = "Ansehen"
	prompt.ObjectText = typ.name
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 11
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("Fahrzeugtyp", id)
	prompt.Parent = punkt
	pcall(function()
		CollectionService:AddTag(prompt, Autohaus.PROMPT_TAG)
	end)
end

local function baueAbholplatz(m: Model): { CFrame }
	local plaetze = {}
	for _, z in ABHOL_Z do
		-- weißer Rahmen um jeden Platz
		local b, l = 9, 14
		teil(m, "Platzlinie", Vector3.new(0.35, 0.05, l), L(ABHOL_X - b / 2, OBEN + 0.02, z), F.Linie, nil, nil, false)
		teil(m, "Platzlinie", Vector3.new(0.35, 0.05, l), L(ABHOL_X + b / 2, OBEN + 0.02, z), F.Linie, nil, nil, false)
		teil(m, "Platzlinie", Vector3.new(b, 0.05, 0.35), L(ABHOL_X, OBEN + 0.02, z + l / 2), F.Linie, nil, nil, false)
		table.insert(plaetze, L(ABHOL_X, OBEN, z))
	end
	-- Torbogen "Abholung" vorne über der Ausfahrt der Plätze
	for _, sx in { -1, 1 } do
		saeule(m, "Torpfosten", ABHOL_X + sx * 5, OBEN, -1, 9.5, 0.9, F.Saeule)
		local kugel = teil(
			m,
			"Torkugel",
			Vector3.new(1.6, 1.6, 1.6),
			L(ABHOL_X + sx * 5, OBEN + 10.1, -1),
			F.Gelee,
			nil,
			"Kugel",
			false
		)
		kugel.Reflectance = 0.15
	end
	local schild =
		teil(m, "Abholschild", Vector3.new(9.6, 2.2, 0.5), L(ABHOL_X, OBEN + 8.6, -1), F.Schild, nil, nil, false)
	aufschrift(schild, "ABHOLUNG", Enum.NormalId.Front, F.SchildText, 40)
	aufschrift(schild, "ABHOLUNG", Enum.NormalId.Back, F.SchildText, 40)
	return plaetze
end

local function baueVorplatz(m: Model, hilfen)
	-- Fahnenmasten an den Ecken
	for i, p in { { -27, -12 }, { 39, -12 }, { -27, 40 } } do
		saeule(m, "Fahnenmast", p[1], OBEN, p[2], 16, 0.45, F.Saeule)
		local farbe = BUNT[(i - 1) % #BUNT + 1]
		teil(
			m,
			"Fahne",
			Vector3.new(0.15, 3, 4.6),
			L(p[1], OBEN + 14, p[2] + 2.5),
			farbe,
			Enum.Material.Fabric,
			nil,
			false
		)
		teil(m, "Mastkugel", Vector3.new(0.9, 0.9, 0.9), L(p[1], OBEN + 16.2, p[2]), F.Gelee, nil, "Kugel", false)
		hilfen.hindernis(L(p[1], 0, p[2]).Position)
	end
	-- Wimpelketten von der Dachkante zu den vorderen Masten
	local dachEcke = { L(-27, BODEN_INNEN + WAND_H + 0.5, -2).Position, L(27, BODEN_INNEN + WAND_H + 0.5, -2).Position }
	local masten = { L(-27, OBEN + 15.5, -12).Position, L(39, OBEN + 15.5, -12).Position }
	for k = 1, 2 do
		local a, e = dachEcke[k], masten[k]
		local n = 9
		for i = 1, n do
			local t = (i - 0.5) / n
			local pos = a:Lerp(e, t) - Vector3.new(0, math.sin(t * math.pi) * 2.2, 0)
			local w = Instance.new("WedgePart")
			w.Name = "Wimpel"
			w.Anchored = true
			w.CanCollide = false
			w.CanQuery = false
			w.CanTouch = false
			w.CastShadow = false
			w.Size = Vector3.new(0.1, 1.4, 1.1)
			w.CFrame = CFrame.lookAt(pos, pos + (e - a)) * CFrame.Angles(math.rad(180), 0, 0)
			w.Color = BUNT[(i - 1) % #BUNT + 1]
			w.Material = Enum.Material.Fabric
			w.Parent = m
		end
	end
	-- Luftballon-Trauben links und rechts vom Eingang
	for _, x in { -11, 11 } do
		for i = 1, 5 do
			local w = (i - 1) / 5 * math.pi * 2
			local p = L(x + math.cos(w) * 1.1, OBEN + 7.5 + (i % 2) * 1.0, -5 + math.sin(w) * 1.1)
			local ball = teil(m, "Ballon", Vector3.new(1.6, 1.9, 1.6), p, BUNT[i], nil, "Ellipsoid", false)
			ball.Reflectance = 0.2
		end
		teil(m, "Ballonschnur", Vector3.new(0.08, 6.6, 0.08), L(x, OBEN + 3.6, -5), F.Saeule, nil, nil, false)
		teil(m, "Ballongewicht", Vector3.new(1, 0.8, 1), L(x, OBEN + 0.4, -5), F.Metall)
	end
	-- Blumenkübel links auf dem Vorplatz
	for _, x in { -24, -18 } do
		local kuebel =
			teil(m, "Kuebel", Vector3.new(2.4, 3.4, 3.4), L(x, OBEN + 1.2, -10) * AUFRECHT, F.Sockel, nil, "Zylinder")
		kuebel.Name = "Kuebel"
		teil(m, "Erde", Vector3.new(0.2, 3, 3), L(x, OBEN + 2.45, -10) * AUFRECHT, F.Erde, nil, "Zylinder", false)
		teil(m, "Busch", Vector3.new(3.6, 3, 3.6), L(x, OBEN + 3.6, -10), F.Gruen, nil, "Ellipsoid", false)
		for i = 1, 4 do
			local w = i * math.pi / 2
			teil(
				m,
				"Bluete",
				Vector3.new(0.8, 0.8, 0.8),
				L(x + math.cos(w) * 1.3, OBEN + 4.4, -10 + math.sin(w) * 1.3),
				BUNT[i],
				nil,
				"Kugel",
				false
			)
		end
	end
	-- Hinweistafel auf dem Vorplatz
	saeule(m, "Tafelpfosten", -21, OBEN, -5, 3.2, 0.4, F.Metall)
	local tafel = teil(m, "Hinweistafel", Vector3.new(7, 3.2, 0.3), L(-21, OBEN + 4.6, -5), F.Saeule)
	local t = aufschrift(tafel, "Neu im Autohaus!\n6 Autos zum Ansehen und Fahren", Enum.NormalId.Front, F.Tinte, 40)
	t.TextWrapped = true
	-- zwei Laternen am Vorplatz
	for _, x in { -8.5, 8.5 } do
		saeule(m, "Laternenmast", x, OBEN, -13, 8, 0.4, F.Metall)
		local kopf = teil(m, "Lampe", Vector3.new(1.5, 1.5, 1.5), L(x, OBEN + 8.6, -13), F.Lampe, nil, "Kugel", false)
		nachtlicht(kopf, 20)
	end
end

-- Abschnitt: Bauen ---------------------------------------------------------------------------------

function Autohaus.bauen(welt: Instance, cf: CFrame, hilfen: { [string]: any })
	basis = cf
	local m = Instance.new("Model")
	m.Name = "Autohaus"
	m.Parent = welt

	baueHof(m, hilfen)
	baueShowroom(m)
	for i, id in Fahrzeugtypen.AUTOHAUS do
		local x = TELLER_X[(i - 1) % 3 + 1]
		local z = TELLER_Z[math.floor((i - 1) / 3) + 1]
		if z then
			baueTeller(m, i, id, x, z)
		end
	end
	local abholplaetze = baueAbholplatz(m)
	baueVorplatz(m, hilfen)
	-- Hof frei von Bäumen halten
	for _, p in { { 5, 14 }, { -20, -5 }, { 30, -5 }, { -20, 35 }, { 30, 35 }, { 36, 14 } } do
		hilfen.hindernis(L(p[1], 0, p[2]).Position)
	end

	m:SetAttribute("Mitte", L(5.5, 0, 14).Position)
	return {
		modell = m,
		abholplaetze = abholplaetze,
		mitte = L(5.5, 0, 14).Position,
		eingang = L(0, OBEN, -8).Position,
	}
end

return Autohaus
