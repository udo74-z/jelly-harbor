-- Wabbel-Werke: die Gelee-Fabrik im Osten (Zone x 600..940, z -250..60, Boden eben auf 11).
--
-- Die Werkstraße kommt von Westen und endet am Werkstor (600, -100). Von dort führt eine Werkstraße
-- durch das Gelände nach Osten. Aufteilung (Norden = -Z):
--   * Nördlich der Werkstraße: Bürogebäude am Tor, große Halle mit Sheddach und Laderampen,
--     Kesselhaus mit zwei gestreiften Schornsteinen.
--   * Südlich der Werkstraße: Parkplatz, Packhaus mit Förderband, drei Gelee-Tanks mit Rohrbrücke
--     zur Halle, Containerlager mit Turmkran.
--   * Rundherum ein Zaun, am Tor Pförtnerhaus, Schranke und Torbogen mit Firmenschild.
-- Die großen Zahnräder an der Halle drehen sich auf dem Client (Tag "Dreht", siehe Drehteile.luau).
--
-- API: WabbelWerke.bauen(ordner: Folder) -> ZonenErgebnis (siehe welt-spec.md)

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)

local WabbelWerke = {}

----------------------------------------------------------------------
-- Grundwerte und Farben
----------------------------------------------------------------------

local BODEN = 11 -- Geländehöhe der Zone
local OBEN = BODEN + 0.35 -- Oberkante von Hof und Werkstraße (wie Fahrbahn über Gelände)
local MAX_LICHTER = 6

local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- Zylinder stehen sonst liegend
local ACHSE_Z = CFrame.Angles(0, math.rad(90), 0) -- Zylinderachse entlang Z

local FARBE = {
	Wand = Color3.fromRGB(240, 238, 248),
	Flieder = Color3.fromRGB(199, 206, 234),
	FliederDunkel = Color3.fromRGB(150, 160, 206),
	Mint = Color3.fromRGB(181, 234, 215),
	Rosa = Color3.fromRGB(255, 183, 178),
	Vanille = Color3.fromRGB(255, 241, 168),
	Himmel = Color3.fromRGB(178, 221, 247),
	Lavendel = Color3.fromRGB(226, 194, 255),
	Aprikose = Color3.fromRGB(255, 218, 158),
	Dach = Color3.fromRGB(140, 152, 204),
	DachHell = Color3.fromRGB(176, 184, 216),
	Weiss = Color3.fromRGB(250, 248, 242),
	Glas = Color3.fromRGB(184, 222, 242),
	Metall = Color3.fromRGB(128, 136, 160),
	MetallHell = Color3.fromRGB(196, 202, 218),
	Dunkel = Color3.fromRGB(78, 84, 108),
	Gummi = Color3.fromRGB(58, 60, 72),
	Beton = Color3.fromRGB(214, 210, 204),
	Fuge = Color3.fromRGB(190, 186, 180),
	BetonHell = Color3.fromRGB(228, 224, 218),
	Asphalt = Color3.fromRGB(96, 100, 114),
	Linie = Color3.fromRGB(250, 248, 238),
	Warngelb = Color3.fromRGB(255, 214, 110),
	Rot = Color3.fromRGB(240, 120, 132),
	Gold = Color3.fromRGB(246, 206, 112),
	Karton = Color3.fromRGB(222, 184, 136),
	Holz = Color3.fromRGB(176, 130, 88),
	Laub = Color3.fromRGB(128, 198, 112),
	LaubDunkel = Color3.fromRGB(98, 172, 108),
	Stamm = Color3.fromRGB(150, 110, 80),
	Lampe = Color3.fromRGB(255, 226, 150),
	Glibb = Color3.fromRGB(110, 170, 255),
	SchildBlau = Color3.fromRGB(66, 98, 156),
}

-- Dekoteile: keine Kollision, keine Abfragen
local DEKO = { CanCollide = false, CanQuery = false, CanTouch = false }

----------------------------------------------------------------------
-- Hilfsfunktionen
----------------------------------------------------------------------

local zaehler = { teile = 0, lichter = 0 }

-- Führt eine Bau-Funktion aus. Ein Fehler wird gemeldet, der Rest wird trotzdem gebaut.
local function sicher(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[WabbelWerke] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
	end
end

-- Legt ein Teil an. klasse: "Part", "WedgePart", "CornerWedgePart". form: Enum.PartType oder nil.
local function neuesTeil(
	klasse: string,
	form: Enum.PartType?,
	parent: Instance,
	name: string,
	groesse: Vector3,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	extra: { [string]: any }?
): BasePart
	local p = Instance.new(klasse) :: any
	p.Anchored = true
	p.Name = name
	if form then
		p.Shape = form -- vor Size setzen
	end
	p.Size = groesse
	p.CFrame = cf
	p.Color = farbe
	p.Material = material or Enum.Material.SmoothPlastic
	if klasse == "Part" then
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
	end
	if math.max(groesse.X, groesse.Y, groesse.Z) < 2 then
		p.CastShadow = false
	end
	if extra then
		for k, v in extra do
			p[k] = v
		end
	end
	p.Parent = parent
	zaehler.teile += 1
	return p
end

local function block(parent, name, groesse: Vector3, cf: CFrame, farbe: Color3, material: Enum.Material?, extra)
	return neuesTeil("Part", nil, parent, name, groesse, cf, farbe, material, extra)
end

-- WedgePart: volle Höhe an der lokalen +Z-Seite, die Schräge fällt nach -Z ab
local function keil(parent, name, groesse: Vector3, cf: CFrame, farbe: Color3, material: Enum.Material?, extra)
	return neuesTeil("WedgePart", nil, parent, name, groesse, cf, farbe, material, extra)
end

local function kugel(parent, name, d: number, pos: Vector3, farbe: Color3, material: Enum.Material?, extra)
	return neuesTeil(
		"Part",
		Enum.PartType.Ball,
		parent,
		name,
		Vector3.new(d, d, d),
		CFrame.new(pos),
		farbe,
		material,
		extra
	)
end

-- Zylinder, dessen Achse die lokale X-Achse von cf ist
local function walze(
	parent,
	name,
	laenge: number,
	d: number,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	extra
)
	return neuesTeil(
		"Part",
		Enum.PartType.Cylinder,
		parent,
		name,
		Vector3.new(laenge, d, d),
		cf,
		farbe,
		material,
		extra
	)
end

-- Stehender Zylinder, mitte = Mittelpunkt
local function saeule(
	parent,
	name,
	hoehe: number,
	d: number,
	mitte: Vector3,
	farbe: Color3,
	material: Enum.Material?,
	extra
)
	return walze(parent, name, hoehe, d, CFrame.new(mitte) * AUFRECHT, farbe, material, extra)
end

-- Rundliches Teil (Ellipsoid) über ein SpecialMesh. Kollision bleibt ein Quader, daher nur Deko.
local function ei(parent, name, groesse: Vector3, cf: CFrame, farbe: Color3, material: Enum.Material?)
	local p = block(parent, name, groesse, cf, farbe, material, DEKO)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

-- Zylinder von a nach b (z. B. Rohr, Strebe, Seil)
local function stange(parent, name, a: Vector3, b: Vector3, d: number, farbe: Color3, material: Enum.Material?, extra)
	local mitte = (a + b) / 2
	local laenge = (b - a).Magnitude
	local richtung = (b - a).Unit
	local hilf = if math.abs(richtung.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
	local hoch = richtung:Cross(hilf).Unit
	local cf = CFrame.fromMatrix(mitte, richtung, hoch)
	return walze(parent, name, laenge, d, cf, farbe, material, extra)
end

local function modell(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function markiere(inst: Instance, tag: string)
	pcall(function()
		CollectionService:AddTag(inst, tag)
	end)
end

-- Modelle, die der Client bewegt, sollen beim Streaming vollständig ankommen
local function alsGanzes(m: Model)
	pcall(function()
		(m :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
end

-- Lampenkopf, der nachts leuchtet (Atmosphaere schaltet Material und Licht um)
local function nachtlicht(p: BasePart, reichweite: number?, farbe: Color3?)
	markiere(p, "Nachtlicht")
	if reichweite and zaehler.lichter < MAX_LICHTER then
		zaehler.lichter += 1
		local licht = Instance.new("PointLight")
		licht.Range = math.min(reichweite, 40)
		licht.Brightness = 1.4
		licht.Color = farbe or Color3.fromRGB(255, 214, 150)
		licht.Shadows = false
		licht.Enabled = false -- tagsüber aus
		licht.Parent = p
	end
	return p
end

-- Fensterscheibe, die nachts warm leuchtet
local function fensterLicht(p: BasePart)
	p:SetAttribute("TagFarbe", p.Color)
	markiere(p, "Fensterlicht")
end

-- Schrift auf einer Seite eines Teils
local function schrift(p: BasePart, text: string, farbe: Color3, seite: Enum.NormalId?, schriftart: Enum.Font?)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Schrift"
	gui.Face = seite or Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0.4
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(0.94, 0.86)
	label.Position = UDim2.fromScale(0.03, 0.07)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = schriftart or Enum.Font.FredokaOne
	label.TextColor3 = farbe
	label.Parent = gui
	gui.Parent = p
	return gui
end

local function boden(x: number, z: number): number
	return Weltkarte.hoehe(x, z)
end

----------------------------------------------------------------------
-- Ergebnis-Sammler
----------------------------------------------------------------------

local briefkaesten: { BasePart } = {}
local parkplaetze: { { cf: CFrame, art: string? } } = {}
local wegpunkte: { Vector3 } = {}
local hindernisse: { { x: number, z: number, r: number } } = {}

local function parkplatz(pos: Vector3, blick: Vector3, art: string)
	local richtung = Vector3.new(blick.X, 0, blick.Z).Unit
	table.insert(parkplaetze, { cf = CFrame.lookAt(pos, pos + richtung), art = art })
end

local function wegpunkt(x: number, y: number, z: number)
	table.insert(wegpunkte, Vector3.new(x, y + 0.5, z))
end

----------------------------------------------------------------------
-- Lageplan (alle Gebäude als Rechtecke, damit sich nichts überschneidet)
----------------------------------------------------------------------

local PLAN = {
	Strasse = { x0 = 600, x1 = 905, z0 = -109, z1 = -91 }, -- Werkstraße im Gelände
	Zaun = { x0 = 606, x1 = 934, z0 = -244, z1 = 54 },
	Tor = { z0 = -114, z1 = -86 }, -- Lücke im Westzaun
	Pforte = { x0 = 610, x1 = 620, z0 = -128, z1 = -118 },
	Buero = { x0 = 622, x1 = 690, z0 = -178, z1 = -132 },
	Halle = { x0 = 720, x1 = 900, z0 = -235, z1 = -137 },
	Kessel = { x0 = 904, x1 = 928, z0 = -232, z1 = -186 },
	Parkplatz = { x0 = 612, x1 = 708, z0 = -91, z1 = -62 },
	Lager = { x0 = 708, x1 = 934, z0 = -91, z1 = 48 },
	Packhaus = { x0 = 716, x1 = 748, z0 = -86, z1 = -56 },
	Container = { x0 = 872, x1 = 930, z0 = -62, z1 = 42 },
}

----------------------------------------------------------------------
-- Hof, Werkstraße und Parkplatz
----------------------------------------------------------------------

local function baueHof(ordner: Instance)
	local m = modell("Hof", ordner)
	local S = PLAN.Strasse
	local mz = (S.z0 + S.z1) / 2
	local breite = S.z1 - S.z0

	-- Rampe vom Ende der Werkstraße (Oberkante 11) auf den Hof (Oberkante OBEN)
	local rampeL = 24
	local neigung = math.atan2(OBEN - 11, rampeL)
	block(
		m,
		"Rampe",
		Vector3.new(rampeL + 0.2, 1.2, breite),
		CFrame.new(S.x0 + rampeL / 2, (11 + OBEN) / 2, mz) * CFrame.Angles(0, 0, neigung) * CFrame.new(0, -0.6, 0),
		FARBE.Asphalt,
		Enum.Material.Asphalt
	)
	local x0 = S.x0 + rampeL
	block(
		m,
		"Werkstrasse",
		Vector3.new(S.x1 - x0, 1.2, breite),
		CFrame.new((x0 + S.x1) / 2, OBEN - 0.6, mz),
		FARBE.Asphalt,
		Enum.Material.Asphalt
	)
	-- Markierung: gestrichelte Mittellinie und durchgehende Randlinien
	for x = x0 + 6, S.x1 - 8, 12 do
		block(m, "Strich", Vector3.new(6, 0.05, 0.5), CFrame.new(x, OBEN + 0.02, mz), FARBE.Linie, nil, DEKO)
	end
	for _, z in { S.z0 + 1, S.z1 - 1 } do
		block(
			m,
			"Randlinie",
			Vector3.new(S.x1 - x0 - 4, 0.05, 0.4),
			CFrame.new((x0 + S.x1) / 2, OBEN + 0.02, z),
			FARBE.Linie,
			nil,
			DEKO
		)
	end
	-- Haltelinie hinter der Schranke
	block(
		m,
		"Haltelinie",
		Vector3.new(0.8, 0.05, breite / 2 - 1),
		CFrame.new(x0 + 2, OBEN + 0.02, mz - breite / 4),
		FARBE.Linie,
		nil,
		DEKO
	)

	-- Parkplatz (Lieferwagen), Wagen stehen mit der Front zur Straße
	local P = PLAN.Parkplatz
	block(
		m,
		"Parkplatz",
		Vector3.new(P.x1 - P.x0, 1.2, P.z1 - P.z0),
		CFrame.new((P.x0 + P.x1) / 2, OBEN - 0.62, (P.z0 + P.z1) / 2),
		FARBE.Asphalt,
		Enum.Material.Asphalt
	)
	local plaetze = 6
	local platzB = (P.x1 - P.x0 - 8) / plaetze
	for i = 0, plaetze do
		local x = P.x0 + 4 + i * platzB
		block(m, "Parklinie", Vector3.new(0.4, 0.05, 20), CFrame.new(x, OBEN + 0.0, P.z1 - 13), FARBE.Linie, nil, DEKO)
		if i < plaetze then
			local mx = x + platzB / 2
			parkplatz(Vector3.new(mx, OBEN, P.z1 - 13), Vector3.new(0, 0, -1), "Lieferwagen")
		end
	end
	-- Bordstein am Südrand des Parkplatzes
	block(
		m,
		"Bordstein",
		Vector3.new(P.x1 - P.x0, 0.7, 0.8),
		CFrame.new((P.x0 + P.x1) / 2, OBEN + 0.1, P.z1 - 0.4),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)

	-- Betonfläche vor den Laderampen der Halle
	local H = PLAN.Halle
	block(
		m,
		"Rampenhof",
		Vector3.new(H.x1 - H.x0, 1.2, S.z0 - (H.z1 - 2)),
		CFrame.new((H.x0 + H.x1) / 2, OBEN - 0.62, (H.z1 - 2 + S.z0) / 2),
		FARBE.Beton,
		Enum.Material.Concrete
	)
	-- Weg zum Bürogebäude
	local B = PLAN.Buero
	block(
		m,
		"Bueroweg",
		Vector3.new(16, 1.2, S.z0 - B.z1),
		CFrame.new(656, OBEN - 0.62, (S.z0 + B.z1) / 2),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)

	-- Großer Lagerplatz südlich der Straße mit Fugen
	local L = PLAN.Lager
	block(
		m,
		"Lagerplatz",
		Vector3.new(L.x1 - L.x0, 1.2, L.z1 - L.z0),
		CFrame.new((L.x0 + L.x1) / 2, OBEN - 0.62, (L.z0 + L.z1) / 2),
		FARBE.Beton,
		Enum.Material.Concrete
	)
	for x = L.x0 + 24, L.x1 - 4, 24 do
		block(
			m,
			"Fuge",
			Vector3.new(0.3, 0.05, L.z1 - L.z0),
			CFrame.new(x, OBEN - 0.0, (L.z0 + L.z1) / 2),
			FARBE.Fuge,
			nil,
			DEKO
		)
	end
	for z = L.z0 + 24, L.z1 - 4, 24 do
		block(
			m,
			"Fuge",
			Vector3.new(L.x1 - L.x0, 0.05, 0.3),
			CFrame.new((L.x0 + L.x1) / 2, OBEN - 0.0, z),
			FARBE.Fuge,
			nil,
			DEKO
		)
	end

	-- Wegpunkte für Bewohner entlang der Werkstraße
	for x = 640, 880, 40 do
		wegpunkt(x, OBEN, S.z0 + 3)
		wegpunkt(x, OBEN, S.z1 - 3)
	end
	wegpunkt(656, OBEN, -122)
end

----------------------------------------------------------------------
-- Zaun, Tor, Schranke und Pförtnerhaus
----------------------------------------------------------------------

-- Schranke öffnet sich, sobald ein Glibb (zu Fuß oder im Fahrzeug) im Bereich davor oder dahinter
-- ist, und schließt sich 2 Sekunden nachdem der Letzte weg ist. Der Arm hat keine Kollision, er kann
-- also niemanden einklemmen oder wegschieben; er dreht sich nur am Pfosten nach oben.
local SCHRANKE_OFFEN = math.rad(-85) -- Arm zeigt fast senkrecht nach oben
local SCHRANKE_TEMPO = math.rad(150) -- Grad pro Sekunde
local SCHRANKE_NACHLAUF = 2

local function schrankeBewegen(drehpunkt: CFrame, armTeile: { { teil: BasePart, versatz: CFrame } }, bereich)
	local winkel = 0
	local zuletztDa = -math.huge
	local pruefZeit = 0
	local function jemandDa(): boolean
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local wurzel = character and character:FindFirstChild("HumanoidRootPart")
			if wurzel and wurzel:IsA("BasePart") then
				local pos = wurzel.Position
				if
					pos.X >= bereich.x0
					and pos.X <= bereich.x1
					and pos.Z >= bereich.z0
					and pos.Z <= bereich.z1
					and math.abs(pos.Y - bereich.y) < 15
				then
					return true
				end
			end
		end
		return false
	end
	RunService.Heartbeat:Connect(function(dt)
		local jetzt = os.clock()
		if jetzt - pruefZeit > 0.15 then
			pruefZeit = jetzt
			if jemandDa() then
				zuletztDa = jetzt
			end
		end
		local ziel = if jetzt - zuletztDa < SCHRANKE_NACHLAUF then SCHRANKE_OFFEN else 0
		if winkel == ziel then
			return
		end
		local schritt = SCHRANKE_TEMPO * dt
		if math.abs(ziel - winkel) <= schritt then
			winkel = ziel
		elseif ziel < winkel then
			winkel -= schritt
		else
			winkel += schritt
		end
		local dreh = drehpunkt * CFrame.Angles(winkel, 0, 0)
		for _, a in armTeile do
			a.teil.CFrame = dreh * a.versatz
		end
	end)
end

-- Zaun von a nach b (Boden-Punkte, nur X/Z zählen): Pfosten mit Kugel, zwei Holme, Gitterfeld
local function zaunStueck(m: Instance, ax: number, az: number, bx: number, bz: number)
	local laenge = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
	if laenge < 1 then
		return
	end
	local felder = math.max(1, math.floor(laenge / 12 + 0.5))
	for i = 0, felder do
		local t = i / felder
		local x, z = ax + (bx - ax) * t, az + (bz - az) * t
		local y = boden(x, z)
		saeule(m, "Pfosten", 7, 0.6, Vector3.new(x, y + 2.9, z), FARBE.FliederDunkel, nil, DEKO)
		kugel(m, "Kappe", 0.9, Vector3.new(x, y + 6.5, z), FARBE.Rosa, nil, DEKO)
	end
	local yA, yB = boden(ax, az), boden(bx, bz)
	local a = Vector3.new(ax, 0, az)
	local b = Vector3.new(bx, 0, bz)
	for _, h in { 0.8, 5.8 } do
		stange(
			m,
			"Holm",
			a + Vector3.new(0, yA + h, 0),
			b + Vector3.new(0, yB + h, 0),
			0.32,
			FARBE.FliederDunkel,
			nil,
			DEKO
		)
	end
	-- Gitterfeld: halbdurchsichtige Fläche, die aus der Ferne wie Maschendraht wirkt (mit Kollision)
	local mitte = (a + b) / 2 + Vector3.new(0, (yA + yB) / 2 + 3.3, 0)
	local cf = CFrame.lookAt(mitte, mitte + (b - a).Unit) * CFrame.Angles(0, math.rad(90), 0)
	block(m, "Gitter", Vector3.new(laenge, 5, 0.12), cf, FARBE.Weiss, nil, {
		Transparency = 0.72,
		CastShadow = false,
	})
end

local function baueZaun(ordner: Instance)
	local m = modell("Zaun", ordner)
	local Z = PLAN.Zaun
	zaunStueck(m, Z.x0, Z.z0, Z.x1, Z.z0)
	zaunStueck(m, Z.x1, Z.z0, Z.x1, Z.z1)
	zaunStueck(m, Z.x1, Z.z1, Z.x0, Z.z1)
	zaunStueck(m, Z.x0, Z.z1, Z.x0, PLAN.Tor.z1)
	zaunStueck(m, Z.x0, PLAN.Tor.z0, Z.x0, Z.z0)
end

local function baueTor(ordner: Instance)
	local m = modell("Werkstor", ordner)
	local x = PLAN.Zaun.x0
	local T = PLAN.Tor
	-- Torpfeiler (rund, lavendel) mit Kugel
	for _, z in { T.z0 - 1.5, T.z1 + 1.5 } do
		local y = boden(x, z)
		block(m, "Sockel", Vector3.new(4, 2.5, 4), CFrame.new(x, y + 0.75, z), FARBE.BetonHell, Enum.Material.Concrete)
		saeule(m, "Pfeiler", 14, 3.2, Vector3.new(x, y + 9, z), FARBE.Lavendel)
		saeule(m, "Ring", 0.6, 3.6, Vector3.new(x, y + 12.5, z), FARBE.Weiss, nil, DEKO)
		kugel(m, "Kugel", 3.4, Vector3.new(x, y + 16.6, z), FARBE.Rosa)
	end
	-- Torbogen mit Firmenschild (Schrift auf beiden Seiten)
	local yB = BODEN + 14.5
	local mitte = Vector3.new(x, yB, (T.z0 + T.z1) / 2)
	local laenge = T.z1 - T.z0 + 1
	local brett = block(
		m,
		"Firmenschild",
		Vector3.new(laenge, 3.6, 0.8),
		CFrame.lookAt(mitte, mitte + Vector3.new(-1, 0, 0)),
		FARBE.Weiss
	)
	schrift(brett, "Wabbel-Werke", FARBE.SchildBlau, Enum.NormalId.Front)
	schrift(brett, "Wabbel-Werke", FARBE.SchildBlau, Enum.NormalId.Back)
	for _, dy in { -2.1, 2.1 } do
		block(
			m,
			"Rahmen",
			Vector3.new(laenge + 0.4, 0.5, 1.1),
			CFrame.lookAt(mitte + Vector3.new(0, dy, 0), mitte + Vector3.new(-1, dy, 0)),
			FARBE.Himmel
		)
	end
	-- Maskottchen auf dem Torbogen: ein Glibb-Kopf
	local kopf = mitte + Vector3.new(0, 4.6, 0)
	ei(m, "Glibb", Vector3.new(4.2, 4.6, 4.2), CFrame.new(kopf), FARBE.Glibb, Enum.Material.Glass)
	for _, dz in { -0.9, 0.9 } do
		kugel(m, "Auge", 1.3, kopf + Vector3.new(-1.7, 0.6, dz), FARBE.Weiss, nil, DEKO)
		kugel(m, "Pupille", 0.6, kopf + Vector3.new(-2.25, 0.6, dz), FARBE.Dunkel, nil, DEKO)
	end

	-- Schranke: Pfosten nördlich der Straße, Arm quer über die Fahrbahn (ohne Kollision), öffnet sich von selbst
	local S = PLAN.Strasse
	local px, pz = x + 4, S.z0 - 2
	local py = boden(px, pz) - 0.4
	local armY = py + 3.6
	block(m, "Schrankenkasten", Vector3.new(1.4, 3.8, 1.4), CFrame.new(px, py + 1.9, pz), FARBE.Weiss)
	block(m, "Schrankenband", Vector3.new(1.5, 0.5, 1.5), CFrame.new(px, py + 3, pz), FARBE.Rot, nil, DEKO)
	local armL = (S.z1 + 1) - pz
	local stuecke = 6
	local arm = modell("Schrankenarm", m)
	local drehpunkt = CFrame.new(px, armY, pz)
	local armTeile: { { teil: BasePart, versatz: CFrame } } = {}
	for i = 0, stuecke - 1 do
		local z = pz + (i + 0.5) * armL / stuecke
		local cf = CFrame.new(px, armY, z)
		local teil = block(
			arm,
			"Schrankenarm",
			Vector3.new(0.35, 0.45, armL / stuecke),
			cf,
			if i % 2 == 0 then FARBE.Rot else FARBE.Weiss,
			nil,
			DEKO
		)
		table.insert(armTeile, { teil = teil, versatz = drehpunkt:ToObjectSpace(cf) })
	end
	schrankeBewegen(drehpunkt, armTeile, {
		x0 = px - 16,
		x1 = px + 16,
		z0 = pz - 3,
		z1 = S.z1 + 4,
		y = armY,
	})
	local sy = boden(px, S.z1 + 1) - 0.3
	block(
		m,
		"Stuetze",
		Vector3.new(0.4, armY - sy, 0.4),
		CFrame.new(px, (armY + sy) / 2, S.z1 + 1),
		FARBE.Weiss,
		nil,
		DEKO
	)

	-- Pförtnerhaus
	local P = PLAN.Pforte
	local pm = Vector3.new((P.x0 + P.x1) / 2, BODEN, (P.z0 + P.z1) / 2)
	local w, t = P.x1 - P.x0, P.z1 - P.z0
	block(
		m,
		"Sockel",
		Vector3.new(w, 2.6, t),
		CFrame.new(pm + Vector3.new(0, -0.7, 0)),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)
	block(m, "Wand", Vector3.new(w - 0.4, 8, t - 0.4), CFrame.new(pm + Vector3.new(0, 4.6, 0)), FARBE.Mint)
	block(m, "Dach", Vector3.new(w + 2.4, 0.8, t + 2.4), CFrame.new(pm + Vector3.new(0, 9, 0)), FARBE.Lavendel)
	block(
		m,
		"Dachkante",
		Vector3.new(w + 2.6, 0.3, t + 2.6),
		CFrame.new(pm + Vector3.new(0, 8.5, 0)),
		FARBE.Weiss,
		nil,
		DEKO
	)
	-- Fensterband auf drei Seiten, Tür nach Osten
	for _, s in { { 0, -1 }, { 0, 1 }, { -1, 0 } } do
		local n = Vector3.new(s[1], 0, s[2])
		local breiteF = if s[1] == 0 then w - 2.4 else t - 2.4
		local pos = pm + Vector3.new(s[1] * (w / 2 - 0.15), 5.4, s[2] * (t / 2 - 0.15))
		local cf = CFrame.lookAt(pos, pos + n)
		block(m, "Fensterrahmen", Vector3.new(breiteF + 0.6, 3.8, 0.3), cf, FARBE.Weiss, nil, DEKO)
		local glas = block(
			m,
			"Fenster",
			Vector3.new(breiteF, 3.2, 0.3),
			cf * CFrame.new(0, 0, -0.08),
			FARBE.Glas,
			Enum.Material.Glass,
			DEKO
		)
		fensterLicht(glas)
	end
	local schildPos = pm + Vector3.new(0, 7.9, t / 2 + 0.05)
	local schild = block(
		m,
		"Schild",
		Vector3.new(5, 0.9, 0.3),
		CFrame.lookAt(schildPos, schildPos + Vector3.zAxis),
		FARBE.Weiss,
		nil,
		DEKO
	)
	schrift(schild, "Pforte", FARBE.SchildBlau)
	-- Tür auf der Ostseite mit Vordach und Lampe
	local tuerPos = pm + Vector3.new(w / 2 - 0.1, 4, 0)
	local tuerCf = CFrame.lookAt(tuerPos, tuerPos + Vector3.xAxis)
	block(m, "Tuerrahmen", Vector3.new(3.8, 7.4, 0.3), tuerCf * CFrame.new(0, 0.1, 0), FARBE.Weiss, nil, DEKO)
	block(m, "Tuer", Vector3.new(3, 6.8, 0.3), tuerCf * CFrame.new(0, -0.1, -0.1), FARBE.Himmel, nil, DEKO)
	kugel(m, "Klinke", 0.4, (tuerCf * CFrame.new(1, 0, -0.35)).Position, FARBE.Gold, nil, DEKO)
	block(m, "Vordach", Vector3.new(5, 0.4, 2.4), tuerCf * CFrame.new(0, 4.2, -1.2), FARBE.Rosa, nil, DEKO)
	local lampe = kugel(m, "Lampe", 1, (tuerCf * CFrame.new(2.7, 2.6, -0.5)).Position, FARBE.Lampe, nil, DEKO)
	nachtlicht(lampe, 20)
end

----------------------------------------------------------------------
-- Bürogebäude mit Eingang, Fahnen und Briefkasten (HausNr 401)
----------------------------------------------------------------------

-- Fenster an einer Fassade: cf zeigt mit LookVector nach außen, Mitte des Fensters
local function fenster(m: Instance, cf: CFrame, breite: number, hoehe: number)
	block(m, "Fensterrahmen", Vector3.new(breite + 0.6, hoehe + 0.6, 0.3), cf, FARBE.Weiss, nil, DEKO)
	local glas = block(
		m,
		"Fenster",
		Vector3.new(breite, hoehe, 0.3),
		cf * CFrame.new(0, 0, -0.06),
		FARBE.Glas,
		Enum.Material.Glass,
		DEKO
	)
	fensterLicht(glas)
	block(
		m,
		"Fensterbank",
		Vector3.new(breite + 1, 0.3, 0.7),
		cf * CFrame.new(0, -hoehe / 2 - 0.35, -0.3),
		FARBE.Weiss,
		nil,
		DEKO
	)
end

local function briefkasten(parent: Instance, pos: Vector3, blick: Vector3, nummer: number, farbe: Color3)
	local m = modell("Briefkasten" .. nummer, parent)
	local cf = CFrame.lookAt(pos, pos + blick)
	saeule(m, "Pfosten", 1.6, 0.5, pos + Vector3.new(0, 0.5, 0), FARBE.Weiss, nil, DEKO)
	local kasten = block(m, "Briefkasten", Vector3.new(2, 2.4, 2.4), cf * CFrame.new(0, 2.3, 0), farbe)
	kasten:SetAttribute("HausNr", nummer)
	-- Deckel 0,1 kürzer als der Kasten: sonst liegen seine Stirnseiten genau auf Vorder- und Rückseite (Flackern)
	walze(m, "Deckel", 2.3, 2, cf * CFrame.new(0, 3.3, 0) * CFrame.Angles(0, math.rad(90), 0), FARBE.Weiss, nil, DEKO)
	block(m, "Schlitz", Vector3.new(1.2, 0.18, 0.1), cf * CFrame.new(0, 3, -1.22), FARBE.Dunkel, nil, DEKO)
	block(m, "Faehnchen", Vector3.new(0.15, 1.1, 0.6), cf * CFrame.new(1.1, 3.4, 0.3), FARBE.Rot, nil, DEKO)
	schrift(kasten, tostring(nummer), FARBE.SchildBlau, Enum.NormalId.Front)
	table.insert(briefkaesten, kasten :: BasePart)
	return kasten
end

local function blumenkuebel(m: Instance, pos: Vector3, farbe: Color3)
	block(
		m,
		"Kuebel",
		Vector3.new(3.2, 1.8, 3.2),
		CFrame.new(pos + Vector3.new(0, 0.7, 0)),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)
	ei(m, "Busch", Vector3.new(3, 2.2, 3), CFrame.new(pos + Vector3.new(0, 2.2, 0)), FARBE.Laub)
	for i = 1, 3 do
		local w = i * 2.1
		kugel(m, "Bluete", 0.7, pos + Vector3.new(math.cos(w) * 1.1, 3.1, math.sin(w) * 1.1), farbe, nil, DEKO)
	end
end

local function baueBuero(ordner: Instance)
	local m = modell("Buero", ordner)
	local B = PLAN.Buero
	local w, t = B.x1 - B.x0, B.z1 - B.z0
	local mx, mz = (B.x0 + B.x1) / 2, (B.z0 + B.z1) / 2
	local y0 = BODEN + 0.6 -- Fußboden
	local hoehe = 20

	block(
		m,
		"Sockel",
		Vector3.new(w + 0.4, 2.6, t + 0.4),
		CFrame.new(mx, BODEN - 0.7, mz),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)
	block(m, "Gebaeude", Vector3.new(w, hoehe, t), CFrame.new(mx, y0 + hoehe / 2, mz), FARBE.Vanille)
	block(m, "Gesims", Vector3.new(w + 0.6, 0.6, t + 0.6), CFrame.new(mx, y0 + 10, mz), FARBE.Weiss, nil, DEKO)
	block(m, "Dach", Vector3.new(w + 1, 1, t + 1), CFrame.new(mx, y0 + hoehe + 0.5, mz), FARBE.Lavendel)
	-- Attika (niedrige Brüstung rund ums Dach)
	for _, s in { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } } do
		local laenge = if s[1] == 0 then w + 1.6 else t + 1.6
		local pos = Vector3.new(mx + s[1] * (w / 2 + 0.5), y0 + hoehe + 1.6, mz + s[2] * (t / 2 + 0.5))
		block(
			m,
			"Attika",
			Vector3.new(laenge, 1.4, 0.6),
			CFrame.lookAt(pos, pos + Vector3.new(s[1], 0, s[2])),
			FARBE.Weiss
		)
	end
	-- Eckpfeiler in Flieder
	for _, ex in { -1, 1 } do
		for _, ez in { -1, 1 } do
			block(
				m,
				"Eckpfeiler",
				Vector3.new(1.4, hoehe, 1.4),
				CFrame.new(mx + ex * (w / 2 - 0.4), y0 + hoehe / 2, mz + ez * (t / 2 - 0.4)),
				FARBE.FliederDunkel,
				nil,
				DEKO
			)
		end
	end

	-- Fenster: Süd (mit Eingang in der Mitte), Nord, Ost, West
	local spalten = { -27, -16.5, -6, 6, 16.5, 27 }
	for stock = 0, 1 do
		local fy = y0 + 4.8 + stock * 10
		for _, dx in spalten do
			if stock == 1 or math.abs(dx) > 7 then
				fenster(
					m,
					CFrame.lookAt(Vector3.new(mx + dx, fy, B.z1 + 0.1), Vector3.new(mx + dx, fy, B.z1 + 1)),
					6.5,
					5
				)
			end
			fenster(m, CFrame.lookAt(Vector3.new(mx + dx, fy, B.z0 - 0.1), Vector3.new(mx + dx, fy, B.z0 - 1)), 6.5, 5)
		end
		for _, dz in { -13, 0, 13 } do
			fenster(m, CFrame.lookAt(Vector3.new(B.x0 - 0.1, fy, mz + dz), Vector3.new(B.x0 - 1, fy, mz + dz)), 6.5, 5)
			fenster(m, CFrame.lookAt(Vector3.new(B.x1 + 0.1, fy, mz + dz), Vector3.new(B.x1 + 1, fy, mz + dz)), 6.5, 5)
		end
	end

	-- Eingang: Glastür, Vordach auf zwei Säulen, Podest, Schild und Lampe
	local ex = 656
	local front = B.z1
	block(
		m,
		"Podest",
		Vector3.new(14, 0.6, 5),
		CFrame.new(ex, y0 - 0.3, front + 2.5),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)
	local tuerCf = CFrame.lookAt(Vector3.new(ex, y0 + 3.8, front + 0.1), Vector3.new(ex, y0 + 3.8, front + 1))
	block(m, "Tuerrahmen", Vector3.new(8.4, 7.9, 0.4), tuerCf * CFrame.new(0, 0.15, 0), FARBE.FliederDunkel, nil, DEKO)
	for _, dx in { -1.85, 1.85 } do
		local tuer = block(
			m,
			"Glastuer",
			Vector3.new(3.5, 7.4, 0.3),
			tuerCf * CFrame.new(dx, -0.05, -0.12),
			FARBE.Glas,
			Enum.Material.Glass,
			DEKO
		)
		fensterLicht(tuer)
		block(
			m,
			"Griff",
			Vector3.new(0.2, 2, 0.2),
			tuerCf * CFrame.new(dx * 0.25, 0, -0.4),
			FARBE.MetallHell,
			nil,
			DEKO
		)
	end
	block(m, "Vordach", Vector3.new(13, 0.7, 6), CFrame.new(ex, y0 + 8.6, front + 3), FARBE.Rosa)
	block(m, "Vordachkante", Vector3.new(13.2, 0.3, 6.2), CFrame.new(ex, y0 + 8.15, front + 3), FARBE.Weiss, nil, DEKO)
	for _, dx in { -5.8, 5.8 } do
		saeule(m, "Saeule", 8.3, 0.6, Vector3.new(ex + dx, y0 + 4.1, front + 5.4), FARBE.Weiss)
	end
	local lampe = kugel(m, "Lampe", 1.2, Vector3.new(ex, y0 + 7.6, front + 3), FARBE.Lampe, nil, DEKO)
	nachtlicht(lampe, 24)
	local schild = block(
		m,
		"Schild",
		Vector3.new(12, 2, 0.4),
		CFrame.lookAt(Vector3.new(ex, y0 + 9.95, front + 5.6), Vector3.new(ex, y0 + 9.95, front + 7)),
		FARBE.Weiss,
		nil,
		DEKO
	)
	schrift(schild, "Büro · Wabbel-Werke", FARBE.SchildBlau)
	blumenkuebel(m, Vector3.new(ex - 9, OBEN, front + 3), FARBE.Rosa)
	blumenkuebel(m, Vector3.new(ex + 9, OBEN, front + 3), FARBE.Lavendel)

	-- Lüftungsgeräte auf dem Dach
	for i, dx in { -18, 14 } do
		local p = Vector3.new(mx + dx, y0 + hoehe + 1, mz + (if i == 1 then -6 else 5))
		block(m, "Luefter", Vector3.new(7, 3.4, 5), CFrame.new(p + Vector3.new(0, 1.7, 0)), FARBE.MetallHell)
		walze(m, "Ventilator", 0.3, 3.6, CFrame.new(p + Vector3.new(0, 3.5, 0)) * AUFRECHT, FARBE.Metall, nil, DEKO)
	end

	-- Fahnen vor dem Gebäude
	for i, farbe in { FARBE.Rosa, FARBE.Mint, FARBE.Himmel } do
		local x, z = 628 + (i - 1) * 6, -121
		local y = boden(x, z)
		saeule(m, "Fahnenmast", 17, 0.4, Vector3.new(x, y + 8.2, z), FARBE.Weiss)
		kugel(m, "Knauf", 0.7, Vector3.new(x, y + 16.9, z), FARBE.Gold, nil, DEKO)
		local fahne = block(
			m,
			"Fahne",
			Vector3.new(4.6, 3, 0.15),
			CFrame.new(x + 2.5, y + 14.6, z),
			farbe,
			Enum.Material.Fabric,
			DEKO
		)
		if i == 2 then
			schrift(fahne, "🍮", FARBE.Weiss, Enum.NormalId.Front)
			schrift(fahne, "🍮", FARBE.Weiss, Enum.NormalId.Back)
		end
	end

	-- Briefkasten am Weg zum Eingang
	briefkasten(m, Vector3.new(667, boden(667, -116), -116), Vector3.new(-1, 0, 0), 401, FARBE.Himmel)
	table.insert(hindernisse, { x = mx, z = mz, r = 42 })
end

----------------------------------------------------------------------
-- Große Halle mit Sheddach, Fassadenfeldern und Laderampen
----------------------------------------------------------------------

local HALLE_WAND = 22 -- Wandhöhe über dem Hallenboden
local HALLE_Y0 = BODEN + 0.6 -- Hallenboden (Oberkante Sockel)
local FELD_FARBEN = { FARBE.Mint, FARBE.Rosa, FARBE.Vanille, FARBE.Himmel, FARBE.Lavendel }
local RAMPE_OBEN = HALLE_Y0 + 3 -- Oberkante der Laderampen
local TORE = { 747, 765, 837, 855 } -- x-Mitten der Rolltore (Südseite)

-- Fassade einer Hallenseite: Pfeiler, farbige Felder, Fensterband.
-- a, b = Ecken der Wand (y egal), aussen = Richtung nach außen
local function hallenFassade(
	m: Instance,
	a: Vector3,
	b: Vector3,
	aussen: Vector3,
	felder: number,
	mitFenstern: boolean,
	farbVersatz: number
)
	local richtung = (b - a).Unit
	local laenge = (b - a).Magnitude
	local feldL = laenge / felder
	for i = 0, felder do
		local p = a + richtung * (i * feldL) + aussen * 0.5
		block(
			m,
			"Pfeiler",
			Vector3.new(1.6, HALLE_WAND, 1.6),
			CFrame.lookAt(
				Vector3.new(p.X, HALLE_Y0 + HALLE_WAND / 2, p.Z),
				Vector3.new(p.X, HALLE_Y0 + HALLE_WAND / 2, p.Z) + aussen
			),
			FARBE.FliederDunkel
		)
	end
	for i = 0, felder - 1 do
		local p = a + richtung * ((i + 0.5) * feldL) + aussen * 0.15
		local mitte = Vector3.new(p.X, HALLE_Y0 + 7.8, p.Z)
		local cf = CFrame.lookAt(mitte, mitte + aussen)
		block(
			m,
			"Fassadenfeld",
			Vector3.new(feldL - 2.4, 14.6, 0.3),
			cf,
			FELD_FARBEN[(i + farbVersatz) % #FELD_FARBEN + 1],
			nil,
			DEKO
		)
		if mitFenstern then
			local fm = Vector3.new(p.X, HALLE_Y0 + 19, p.Z)
			local fcf = CFrame.lookAt(fm, fm + aussen)
			block(m, "Fensterrahmen", Vector3.new(feldL - 3, 3.6, 0.3), fcf, FARBE.Weiss, nil, DEKO)
			local glas = block(
				m,
				"Fenster",
				Vector3.new(feldL - 3.8, 2.8, 0.3),
				fcf * CFrame.new(0, 0, -0.08),
				FARBE.Glas,
				Enum.Material.Glass,
				DEKO
			)
			fensterLicht(glas)
		end
	end
	-- Gesims oben
	local gm = (a + b) / 2 + aussen * 0.4
	local gmitte = Vector3.new(gm.X, HALLE_Y0 + HALLE_WAND - 0.4, gm.Z)
	block(
		m,
		"Gesims",
		Vector3.new(laenge + 1.6, 0.8, 1),
		CFrame.lookAt(gmitte, gmitte + aussen),
		FARBE.Weiss,
		nil,
		DEKO
	)
end

local function rolltor(m: Instance, x: number, z: number, farbe: Color3)
	local breite, hoehe = 13, 11
	local unten = RAMPE_OBEN
	local cf = CFrame.lookAt(Vector3.new(x, unten + hoehe / 2, z), Vector3.new(x, unten + hoehe / 2, z + 1))
	block(m, "Torblatt", Vector3.new(breite, hoehe, 0.3), cf, farbe)
	for i = 1, 5 do
		block(
			m,
			"Lamelle",
			Vector3.new(breite - 0.2, 0.25, 0.2),
			cf * CFrame.new(0, -hoehe / 2 + i * hoehe / 6, -0.2),
			FARBE.Weiss,
			nil,
			DEKO
		)
	end
	for _, dx in { -1, 1 } do
		block(
			m,
			"Zarge",
			Vector3.new(0.8, hoehe + 0.8, 0.6),
			cf * CFrame.new(dx * (breite / 2 + 0.4), 0.4, -0.1),
			FARBE.Dunkel,
			nil,
			DEKO
		)
	end
	walze(m, "Rollkasten", breite + 1.6, 1.5, cf * CFrame.new(0, hoehe / 2 + 0.75, -0.5), FARBE.MetallHell, nil, DEKO)
	block(m, "Griff", Vector3.new(2, 0.3, 0.3), cf * CFrame.new(0, -hoehe / 2 + 0.8, -0.3), FARBE.Dunkel, nil, DEKO)
end

local function laderampe(m: Instance, x0: number, x1: number, zWand: number)
	local tiefe = 7
	local mx = (x0 + x1) / 2
	local unten = BODEN - 1
	block(
		m,
		"Laderampe",
		Vector3.new(x1 - x0, RAMPE_OBEN - unten, tiefe),
		CFrame.new(mx, (RAMPE_OBEN + unten) / 2, zWand + tiefe / 2),
		FARBE.Beton,
		Enum.Material.Concrete
	)
	block(
		m,
		"Warnkante",
		Vector3.new(x1 - x0, 0.06, 0.8),
		CFrame.new(mx, RAMPE_OBEN + 0.03, zWand + tiefe - 0.4),
		FARBE.Warngelb,
		nil,
		DEKO
	)
	-- Puffer an der Kante (zwei je Tor)
	for _, tx in TORE do
		if tx > x0 and tx < x1 then
			for _, dx in { -4, 4 } do
				block(
					m,
					"Puffer",
					Vector3.new(1.4, 1.6, 0.8),
					CFrame.new(tx + dx, RAMPE_OBEN - 1.4, zWand + tiefe + 0.4),
					FARBE.Gummi,
					nil,
					DEKO
				)
			end
		end
	end
	-- Treppe am östlichen Ende
	local stufen = 4
	local stufeH = (RAMPE_OBEN - OBEN) / stufen
	for i = 1, stufen do
		local h = OBEN + stufeH * i
		block(
			m,
			"Stufe",
			Vector3.new(1.4, h - unten, 4),
			CFrame.new(x1 + 0.7 + (stufen - i) * 1.4, (h + unten) / 2, zWand + tiefe - 2.2),
			FARBE.BetonHell,
			Enum.Material.Concrete
		)
	end
	-- Vordach über der Rampe mit Streben
	local dachY = RAMPE_OBEN + 12.9
	block(m, "Vordach", Vector3.new(x1 - x0 + 2, 0.6, 8.5), CFrame.new(mx, dachY, zWand + 4.25), FARBE.Rosa)
	block(
		m,
		"Vordachkante",
		Vector3.new(x1 - x0 + 2.2, 0.4, 0.4),
		CFrame.new(mx, dachY - 0.4, zWand + 8.5),
		FARBE.Weiss,
		nil,
		DEKO
	)
	for _, x in { x0 + 2, mx, x1 - 2 } do
		stange(
			m,
			"Strebe",
			Vector3.new(x, dachY - 4.5, zWand + 0.3),
			Vector3.new(x, dachY - 0.3, zWand + 7.6),
			0.35,
			FARBE.Dunkel,
			nil,
			DEKO
		)
	end
	-- Lampen unter dem Vordach
	for i, x in { x0 + (x1 - x0) * 0.25, x0 + (x1 - x0) * 0.75 } do
		local lampe =
			block(m, "Lampe", Vector3.new(3, 0.4, 1.2), CFrame.new(x, dachY - 0.5, zWand + 5), FARBE.Lampe, nil, DEKO)
		nachtlicht(lampe, if i == 1 and x0 < 800 then 30 else nil)
	end
end

local function baueHalle(ordner: Instance)
	local m = modell("Halle", ordner)
	local H = PLAN.Halle
	local w, t = H.x1 - H.x0, H.z1 - H.z0
	local mx, mz = (H.x0 + H.x1) / 2, (H.z0 + H.z1) / 2

	block(
		m,
		"Sockel",
		Vector3.new(w + 0.6, 2.6, t + 0.6),
		CFrame.new(mx, BODEN - 0.7, mz),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)
	block(m, "Hallenwand", Vector3.new(w, HALLE_WAND, t), CFrame.new(mx, HALLE_Y0 + HALLE_WAND / 2, mz), FARBE.Wand)

	local yy = 0
	local A = Vector3.new(H.x0, yy, H.z1) -- Südwest
	local Bp = Vector3.new(H.x1, yy, H.z1) -- Südost
	local C = Vector3.new(H.x1, yy, H.z0) -- Nordost
	local D = Vector3.new(H.x0, yy, H.z0) -- Nordwest
	hallenFassade(m, A, Bp, Vector3.zAxis, 10, true, 0)
	hallenFassade(m, C, D, -Vector3.zAxis, 10, true, 2)
	hallenFassade(m, Bp, C, Vector3.xAxis, 6, true, 1)
	hallenFassade(m, D, A, -Vector3.xAxis, 6, false, 3)

	-- Sheddach: fünf Sägezähne, steile Glasseite nach Norden
	local zaehne = 5
	local zT = t / zaehne
	local zahnH = 7
	local dachY = HALLE_Y0 + HALLE_WAND
	for i = 0, zaehne - 1 do
		local z0 = H.z0 + i * zT
		local zahnCf = CFrame.new(mx, dachY + zahnH / 2, z0 + zT / 2) * CFrame.Angles(0, math.pi, 0)
		keil(m, "Sheddach", Vector3.new(w + 0.8, zahnH, zT), zahnCf, FARBE.Dach, Enum.Material.SmoothPlastic)
		local glasMitte = Vector3.new(mx, dachY + zahnH / 2 - 0.2, z0 - 0.12)
		local glas = block(
			m,
			"Oberlicht",
			Vector3.new(w - 1, zahnH - 1.6, 0.3),
			CFrame.lookAt(glasMitte, glasMitte - Vector3.zAxis),
			FARBE.Glas,
			Enum.Material.Glass,
			DEKO
		)
		fensterLicht(glas)
		for x = H.x0 + 18, H.x1 - 17, 18 do
			block(
				m,
				"Sprosse",
				Vector3.new(0.5, zahnH - 1.2, 0.4),
				CFrame.new(x, dachY + zahnH / 2 - 0.2, z0 - 0.3),
				FARBE.Weiss,
				nil,
				DEKO
			)
		end
		block(
			m,
			"Firstleiste",
			Vector3.new(w + 1, 0.5, 0.9),
			CFrame.new(mx, dachY + zahnH + 0.05, z0 + 0.35),
			FARBE.Weiss,
			nil,
			DEKO
		)
	end

	-- Rolltore und Laderampen auf der Südseite
	for i, x in TORE do
		rolltor(m, x, H.z1 + 0.35, FELD_FARBEN[(i * 2) % #FELD_FARBEN + 1])
		local nr = block(
			m,
			"Tornummer",
			Vector3.new(2.2, 2.2, 0.1),
			CFrame.lookAt(Vector3.new(x, RAMPE_OBEN + 9.4, H.z1 + 0.75), Vector3.new(x, RAMPE_OBEN + 9.4, H.z1 + 2)),
			FARBE.Weiss,
			nil,
			DEKO
		)
		schrift(nr, tostring(i), FARBE.SchildBlau)
		-- Platz für einen Lieferwagen, rückwärts an die Rampe gestellt. An Laderampe 2 (Tor 3 und 4)
		-- stellt der Gelee-Lieferjob (LieferJob.luau) selbst Wagen hin: Tor 3 = Job-Stand mit
		-- "Lieferjob annehmen", Tor 4 = Abholplatz für den fahrbaren Job-Wagen.
		local stelle = Vector3.new(x, OBEN, H.z1 + 7 + 10)
		if i == 3 or i == 4 then
			local marke = block(
				m,
				if i == 3 then "LieferwagenStand" else "LieferwagenAbholung",
				Vector3.new(1, 0.2, 1),
				CFrame.lookAt(stelle, stelle + Vector3.zAxis),
				FARBE.Weiss,
				nil,
				{ CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1 }
			)
			markiere(marke, if i == 3 then "LieferwagenStand" else "LieferwagenAbholung")
		else
			parkplatz(stelle, Vector3.new(0, 0, 1), "Lieferwagen")
		end
	end
	-- Zweiter Abholplatz für Job-Wagen (zwei Spieler gleichzeitig): östlich von Laderampe 2.
	-- Zwischen den Rampen steht die Rohrbrücke, westlich der Halle ist kein Pflaster.
	for _, x in { 884 } do
		local stelle = Vector3.new(x, OBEN, H.z1 + 7 + 10)
		local marke = block(
			m,
			"LieferwagenAbholung",
			Vector3.new(1, 0.2, 1),
			CFrame.lookAt(stelle, stelle + Vector3.zAxis),
			FARBE.Weiss,
			nil,
			{ CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1 }
		)
		markiere(marke, "LieferwagenAbholung")
	end
	laderampe(m, 738, 774, H.z1)
	laderampe(m, 828, 864, H.z1)

	-- Großes Firmenschild auf dem Dach (Südkante)
	local sz = H.z1 - 3
	local sy = dachY + 5.2
	local tafel = block(
		m,
		"Dachschild",
		Vector3.new(58, 8, 0.8),
		CFrame.lookAt(Vector3.new(812, sy, sz), Vector3.new(812, sy, sz + 1)),
		FARBE.Weiss
	)
	schrift(tafel, "Wabbel-Werke", FARBE.SchildBlau)
	block(m, "Schildrahmen", Vector3.new(59, 0.8, 1), CFrame.new(812, sy + 4.2, sz), FARBE.Rosa, nil, DEKO)
	block(m, "Schildrahmen", Vector3.new(59, 0.8, 1), CFrame.new(812, sy - 4.2, sz), FARBE.Rosa, nil, DEKO)
	for _, dx in { -24, 0, 24 } do
		block(
			m,
			"Schildstuetze",
			Vector3.new(0.8, 6, 0.8),
			CFrame.new(812 + dx, dachY + 1.6, sz + 1.2),
			FARBE.Dunkel,
			nil,
			DEKO
		)
	end
	-- Glibb-Kopf links neben der Schrift
	local kopf = Vector3.new(776, sy + 0.5, sz)
	ei(m, "Glibb", Vector3.new(9, 10, 6), CFrame.new(kopf), FARBE.Glibb, Enum.Material.Glass)
	for _, dx in { -1.8, 1.8 } do
		kugel(m, "Auge", 2.6, kopf + Vector3.new(dx, 1.4, 2.4), FARBE.Weiss, nil, DEKO)
		kugel(m, "Pupille", 1.2, kopf + Vector3.new(dx, 1.4, 3.6), FARBE.Dunkel, nil, DEKO)
	end
	block(m, "Mund", Vector3.new(2.2, 0.4, 0.3), CFrame.new(kopf + Vector3.new(0, -1.8, 3)), FARBE.Dunkel, nil, DEKO)

	-- Regenrohre an den Ecken der Südseite
	for _, x in { H.x0 + 0.8, H.x1 - 0.8 } do
		saeule(
			m,
			"Fallrohr",
			HALLE_WAND,
			0.7,
			Vector3.new(x, HALLE_Y0 + HALLE_WAND / 2, H.z1 + 1.2),
			FARBE.MetallHell,
			nil,
			DEKO
		)
	end
	table.insert(hindernisse, { x = mx, z = mz, r = 100 })
end

----------------------------------------------------------------------
-- Zahnräder an der Westfassade der Halle (drehen sich auf dem Client)
----------------------------------------------------------------------

-- Ein Zahnrad in der Y-Z-Ebene, Achse entlang X. Winkel phi wird von +Z nach +Y gemessen.
-- phase = Winkel des ersten Zahns, grad = Drehung pro Sekunde (für Drehteile.luau).
local function zahnrad(
	parent: Instance,
	name: string,
	mitte: Vector3,
	zaehne: number,
	r: number,
	phase: number,
	grad: number,
	farbe: Color3,
	nabe: Color3
)
	local m = modell(name, parent)
	local dicke = 1.2
	walze(m, "Scheibe", dicke, 2 * (r - 0.85), CFrame.new(mitte), farbe, nil, DEKO)
	walze(m, "Innenring", dicke + 0.1, 2 * r * 0.7, CFrame.new(mitte), FARBE.Weiss, nil, DEKO)
	walze(m, "Innenscheibe", dicke + 0.2, 2 * r * 0.64, CFrame.new(mitte), farbe, nil, DEKO)
	-- Löcher (dunkle runde Flächen) zwischen Nabe und Rand
	for k = 0, 3 do
		local phi = math.rad(phase + 45 + k * 90)
		local p = mitte + Vector3.new(0, math.sin(phi), math.cos(phi)) * (r * 0.42)
		walze(m, "Loch", dicke + 0.3, r * 0.3, CFrame.new(p), FARBE.FliederDunkel, nil, DEKO)
	end
	walze(m, "Nabe", dicke + 0.6, r * 0.42, CFrame.new(mitte), nabe, nil, DEKO)
	kugel(m, "Schraube", r * 0.2, mitte - Vector3.new(dicke / 2 + 0.3, 0, 0), FARBE.Weiss, nil, DEKO)
	local zahnBreite = math.pi * r / zaehne * 1.05
	for k = 0, zaehne - 1 do
		local phi = math.rad(phase + k * 360 / zaehne)
		local d = Vector3.new(0, math.sin(phi), math.cos(phi))
		local cf = CFrame.fromMatrix(mitte + d * (r - 0.1), Vector3.xAxis, d)
		block(m, "Zahn", Vector3.new(dicke, 1.8, zahnBreite), cf, farbe, nil, DEKO)
	end
	m:SetAttribute("Mitte", mitte)
	m:SetAttribute("Achse", Vector3.xAxis)
	m:SetAttribute("Grad", grad)
	pcall(function()
		m.WorldPivot = CFrame.new(mitte)
	end)
	alsGanzes(m)
	markiere(m, "Dreht")
	return m
end

local function baueZahnraeder(ordner: Instance)
	local m = modell("Zahnraeder", ordner)
	local x = PLAN.Halle.x0 - 2.4
	local y = HALLE_Y0 + 10.4
	-- Rad A: 12 Zähne, Teilkreis 8. B und C: je 8 Zähne, Teilkreis 8 * 8 / 12.
	local rA, rB = 8, 8 * 8 / 12
	local a = Vector3.new(x, y, -216)
	local b = a + Vector3.new(0, 0, rA + rB)
	local w = math.rad(22.5)
	local c = b + Vector3.new(0, math.sin(w), math.cos(w)) * (2 * rB)
	-- Phasen so, dass die Zähne ineinandergreifen; Drehzahlen im Verhältnis der Zähne
	zahnrad(m, "ZahnradGross", a, 12, rA, 15, 18, FARBE.Gold, FARBE.Rosa)
	zahnrad(m, "ZahnradMitte", b, 8, rB, 180, -27, FARBE.Mint, FARBE.Weiss)
	zahnrad(m, "ZahnradKlein", c, 8, rB, 202.5, 27, FARBE.Lavendel, FARBE.Vanille)
	-- feste Achsstummel in der Wand (drehen nicht mit)
	for _, p in { a, b, c } do
		walze(m, "Achse", 2.2, 1.2, CFrame.new(p + Vector3.new(1.4, 0, 0)), FARBE.Dunkel, nil, DEKO)
	end
end

----------------------------------------------------------------------
-- Kesselhaus und zwei gestreifte Schornsteine mit Rauch
----------------------------------------------------------------------

local function rauch(p: BasePart)
	pcall(function()
		local e = Instance.new("ParticleEmitter")
		e.Name = "Rauch"
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new(Color3.fromRGB(250, 248, 255), Color3.fromRGB(226, 220, 240))
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 3),
			NumberSequenceKeypoint.new(0.5, 8),
			NumberSequenceKeypoint.new(1, 13),
		})
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(0.6, 0.7),
			NumberSequenceKeypoint.new(1, 1),
		})
		e.Lifetime = NumberRange.new(6, 9)
		e.Rate = 4
		e.Speed = NumberRange.new(4, 7)
		e.SpreadAngle = Vector2.new(10, 10)
		e.Acceleration = Vector3.new(1.6, 0.5, 0.4)
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-15, 15)
		e.EmissionDirection = Enum.NormalId.Top
		e.LightInfluence = 0.7
		e.Parent = p
	end)
end

local function schornstein(m: Instance, x: number, z: number)
	block(
		m,
		"Schornsteinsockel",
		Vector3.new(10, 4.5, 10),
		CFrame.new(x, BODEN + 0.25, z),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)
	local y = BODEN + 2.5
	local abschnitte = 6
	for i = 0, abschnitte - 1 do
		local d = 7.2 - i * 0.28
		saeule(m, "Schornstein", 10, d, Vector3.new(x, y + 5, z), if i % 2 == 0 then FARBE.Rosa else FARBE.Weiss)
		y += 10
	end
	saeule(m, "Kopfring", 1.6, 6.6, Vector3.new(x, y + 0.5, z), FARBE.Dunkel)
	local oben = saeule(m, "Krone", 0.6, 7.4, Vector3.new(x, y + 1.4, z), FARBE.FliederDunkel, nil, DEKO)
	rauch(oben)
	local warn = kugel(m, "Warnlicht", 1, Vector3.new(x + 3.2, y + 2.1, z), FARBE.Rot, nil, DEKO)
	nachtlicht(warn)
	-- Steigleiter (zwei Holme)
	for _, dz in { -0.6, 0.6 } do
		block(
			m,
			"Leiterholm",
			Vector3.new(0.2, y - BODEN - 6, 0.2),
			CFrame.new(x - 3.75, (y + BODEN + 4) / 2, z + dz),
			FARBE.Dunkel,
			nil,
			DEKO
		)
	end
end

local function baueKesselhaus(ordner: Instance)
	local m = modell("Kesselhaus", ordner)
	local K = PLAN.Kessel
	local w, t = K.x1 - K.x0, K.z1 - K.z0
	local mx, mz = (K.x0 + K.x1) / 2, (K.z0 + K.z1) / 2
	local y0 = BODEN + 0.6
	local hoehe = 15
	block(
		m,
		"Sockel",
		Vector3.new(w + 0.4, 2.6, t + 0.4),
		CFrame.new(mx, BODEN - 0.7, mz),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)
	block(m, "Mauer", Vector3.new(w, hoehe, t), CFrame.new(mx, y0 + hoehe / 2, mz), FARBE.Aprikose, Enum.Material.Brick)
	block(m, "Dach", Vector3.new(w + 1.2, 0.8, t + 1.2), CFrame.new(mx, y0 + hoehe + 0.4, mz), FARBE.Dach)
	block(m, "Dachkante", Vector3.new(w + 1.4, 0.4, t + 1.4), CFrame.new(mx, y0 + hoehe, mz), FARBE.Weiss, nil, DEKO)
	-- Runde Fenster (Bullaugen) auf der Ostseite
	for _, dz in { -14, 0, 14 } do
		local p = Vector3.new(K.x1 + 0.1, y0 + 9, mz + dz)
		walze(m, "Bullaugenrahmen", 0.3, 4.2, CFrame.new(p), FARBE.Weiss, nil, DEKO)
		local glas = walze(
			m,
			"Bullauge",
			0.4,
			3.4,
			CFrame.new(p + Vector3.new(0.05, 0, 0)),
			FARBE.Glas,
			Enum.Material.Glass,
			DEKO
		)
		fensterLicht(glas)
	end
	-- Tür nach Süden
	local tp = Vector3.new(mx, y0 + 3.6, K.z1 + 0.1)
	local tcf = CFrame.lookAt(tp, tp + Vector3.zAxis)
	block(m, "Tuerrahmen", Vector3.new(5.2, 7.6, 0.3), tcf * CFrame.new(0, 0.2, 0), FARBE.Weiss, nil, DEKO)
	block(m, "Tuer", Vector3.new(4.4, 7, 0.3), tcf * CFrame.new(0, -0.05, -0.08), FARBE.FliederDunkel, nil, DEKO)
	local schild = block(m, "Schild", Vector3.new(9, 1.6, 0.3), tcf * CFrame.new(0, 5.4, -0.05), FARBE.Weiss, nil, DEKO)
	schrift(schild, "Kesselhaus", FARBE.SchildBlau)
	-- Dampfleitung zur Halle
	local hx = PLAN.Halle.x1
	stange(
		m,
		"Dampfrohr",
		Vector3.new(K.x0 - 0.2, y0 + 11, mz - 8),
		Vector3.new(hx + 1, y0 + 11, mz - 8),
		1.4,
		FARBE.MetallHell,
		nil,
		DEKO
	)
	for _, x in { K.x0 - 0.6, hx + 1.4 } do
		walze(m, "Flansch", 0.5, 2, CFrame.new(x, y0 + 11, mz - 8), FARBE.Dunkel, nil, DEKO)
	end

	schornstein(m, 916, -172)
	schornstein(m, 916, -150)
	table.insert(hindernisse, { x = mx, z = mz, r = 30 })
	table.insert(hindernisse, { x = 916, z = -161, r = 18 })
end

----------------------------------------------------------------------
-- Drei Gelee-Tanks und die Rohrbrücke zur Halle
----------------------------------------------------------------------

local TANK_Z = 24
local TANK_D = 16
local TANKS = {
	{
		x = 750,
		name = "Erdbeere",
		gelee = Color3.fromRGB(255, 120, 150),
		rohr = Color3.fromRGB(255, 160, 180),
		spur = 794,
		querZ = 3,
	},
	{
		x = 782,
		name = "Limette",
		gelee = Color3.fromRGB(150, 225, 110),
		rohr = Color3.fromRGB(176, 232, 150),
		spur = 797,
		querZ = 8,
	},
	{
		x = 814,
		name = "Blaubeere",
		gelee = Color3.fromRGB(120, 150, 245),
		rohr = Color3.fromRGB(160, 182, 248),
		spur = 800,
		querZ = 8,
	},
}
local BRUECKE_Y = 22 -- Höhe der Rohre auf der Rohrbrücke

local function geleeTank(m: Instance, info)
	local x, z = info.x, TANK_Z
	local r = TANK_D / 2
	saeule(m, "Tanksockel", 1.6, TANK_D + 1.6, Vector3.new(x, OBEN + 0.8, z), FARBE.BetonHell, Enum.Material.Concrete)
	saeule(m, "Fussring", 1, TANK_D + 0.6, Vector3.new(x, OBEN + 2.1, z), FARBE.MetallHell)
	local y0 = OBEN + 1.6
	local hoehe = 22
	saeule(
		m,
		"Tankglas",
		hoehe,
		TANK_D,
		Vector3.new(x, y0 + hoehe / 2, z),
		Color3.fromRGB(232, 246, 255),
		Enum.Material.Glass,
		{
			Transparency = 0.62,
			CastShadow = false,
		}
	)
	local fuell = 14.5
	saeule(m, "Gelee", fuell, TANK_D - 0.8, Vector3.new(x, y0 + 0.2 + fuell / 2, z), info.gelee, nil, {
		Transparency = 0.18,
		Reflectance = 0.06,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	})
	ei(
		m,
		"Geleekuppe",
		Vector3.new(TANK_D - 1, 2.6, TANK_D - 1),
		CFrame.new(x, y0 + 0.2 + fuell, z),
		info.gelee:Lerp(FARBE.Weiss, 0.25)
	)
	for k = 1, 4 do
		local w = k * 1.7
		local p = Vector3.new(x + math.cos(w) * r * 0.5, y0 + 2 + k * 2.8, z + math.sin(w) * r * 0.5)
		kugel(m, "Blase", 0.6 + (k % 2) * 0.5, p, FARBE.Weiss, nil, {
			Transparency = 0.35,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		})
	end
	saeule(m, "Deckelring", 0.8, TANK_D + 0.8, Vector3.new(x, y0 + hoehe, z), FARBE.Weiss)
	ei(m, "Deckel", Vector3.new(TANK_D + 0.4, 5, TANK_D + 0.4), CFrame.new(x, y0 + hoehe + 0.3, z), info.rohr)
	kugel(m, "Deckelknauf", 1.4, Vector3.new(x, y0 + hoehe + 2.9, z), FARBE.Weiss, nil, DEKO)
	-- Leiter an der Nordseite
	for _, dx in { -0.9, 0.9 } do
		block(
			m,
			"Leiterholm",
			Vector3.new(0.25, hoehe + 1, 0.25),
			CFrame.new(x + dx, y0 + hoehe / 2 + 0.5, z - r - 0.6),
			FARBE.Dunkel,
			nil,
			DEKO
		)
	end
	for k = 1, 7 do
		block(
			m,
			"Sprosse",
			Vector3.new(1.8, 0.18, 0.18),
			CFrame.new(x, y0 + k * 3, z - r - 0.6),
			FARBE.Dunkel,
			nil,
			DEKO
		)
	end
	-- Schild auf der Südseite
	local sp = Vector3.new(x, y0 + 5, z + r + 0.12)
	local schild =
		block(m, "Tankschild", Vector3.new(8, 2.6, 0.3), CFrame.lookAt(sp, sp + Vector3.zAxis), FARBE.Weiss, nil, DEKO)
	schrift(schild, info.name, FARBE.SchildBlau)

	-- Rohr: nach Norden, dann quer zur Spur der Rohrbrücke, dann hoch
	local ry = OBEN + 3
	local a = Vector3.new(x, ry, z - r + 0.2)
	local b = Vector3.new(x, ry, info.querZ)
	local c = Vector3.new(info.spur, ry, info.querZ)
	local d = Vector3.new(info.spur, BRUECKE_Y, info.querZ)
	stange(m, "Rohr", a, b, 1.3, info.rohr, nil, DEKO)
	stange(m, "Rohr", b, c, 1.3, info.rohr, nil, DEKO)
	stange(m, "Rohr", c, d, 1.3, info.rohr, nil, DEKO)
	for _, p in { b, c, d } do
		kugel(m, "Bogen", 1.6, p, info.rohr, nil, DEKO)
	end
	walze(m, "Ventil", 0.5, 2.4, CFrame.new(a + Vector3.new(0, 0, -1.6)) * ACHSE_Z, FARBE.Rot, nil, DEKO)
	-- kleine Rohrstützen
	local mitte = (b + c) / 2
	block(
		m,
		"Rohrstuetze",
		Vector3.new(0.6, ry - OBEN, 0.6),
		CFrame.new(mitte.X, (ry + OBEN) / 2 - 0.3, mitte.Z),
		FARBE.Dunkel,
		nil,
		DEKO
	)
end

local function baueTanks(ordner: Instance)
	local m = modell("GeleeTanks", ordner)
	for _, info in TANKS do
		geleeTank(m, info)
		table.insert(hindernisse, { x = info.x, z = TANK_Z, r = 11 })
	end

	-- Rohrbrücke von den Tanks über die Werkstraße bis an die Halle
	local b = modell("Rohrbruecke", ordner)
	local hz = PLAN.Halle.z1
	local xl, xr = 790.5, 803.5
	local z0 = 10
	for _, z in { z0, -40, -82, -126 } do
		for _, x in { xl, xr } do
			block(
				b,
				"Stuetze",
				Vector3.new(1.2, BRUECKE_Y - 1.2 - OBEN + 0.2, 1.2),
				CFrame.new(x, (BRUECKE_Y - 1.2 + OBEN - 0.2) / 2, z),
				FARBE.FliederDunkel
			)
			block(b, "Fussplatte", Vector3.new(2.2, 0.3, 2.2), CFrame.new(x, OBEN + 0.12, z), FARBE.Dunkel, nil, DEKO)
		end
		block(
			b,
			"Querträger",
			Vector3.new(xr - xl + 1.6, 1, 1.4),
			CFrame.new((xl + xr) / 2, BRUECKE_Y - 1.4, z),
			FARBE.Lavendel
		)
	end
	for _, x in { xl, xr } do
		block(
			b,
			"Laengstraeger",
			Vector3.new(1, 1, z0 - hz + 1),
			CFrame.new(x, BRUECKE_Y - 1.4, (z0 + hz) / 2),
			FARBE.Lavendel
		)
	end
	for _, info in TANKS do
		local von = Vector3.new(info.spur, BRUECKE_Y, info.querZ)
		local bis = Vector3.new(info.spur, BRUECKE_Y, hz + 0.2)
		stange(b, "Leitung", von, bis, 1.3, info.rohr, nil, DEKO)
		walze(b, "Flansch", 0.6, 2.2, CFrame.new(info.spur, BRUECKE_Y, hz + 0.5) * ACHSE_Z, FARBE.Dunkel, nil, DEKO)
	end
	-- Schild über der Straße
	local sp = Vector3.new(xl - 0.7, BRUECKE_Y - 1.4, -100)
	local schild = block(
		b,
		"Leitungsschild",
		Vector3.new(16, 2.4, 0.3),
		CFrame.lookAt(sp, sp - Vector3.xAxis),
		FARBE.Weiss,
		nil,
		DEKO
	)
	schrift(schild, "🍓 🍋 🫐  Gelee-Leitung", FARBE.SchildBlau)
end

----------------------------------------------------------------------
-- Packhaus mit Förderband und Paletten
----------------------------------------------------------------------

local BAND_Z = -72
local BAND_OBEN = OBEN + 3.6 -- Oberkante des Förderbands
local BAND_X0, BAND_X1 = 748, 852

local function kiste(m: Instance, cf: CFrame, groesse: Vector3)
	block(m, "Kiste", groesse, cf, FARBE.Karton, nil, DEKO)
	block(
		m,
		"Klebeband",
		Vector3.new(groesse.X + 0.04, 0.06, 0.5),
		cf * CFrame.new(0, groesse.Y / 2, 0),
		FARBE.Rosa,
		nil,
		DEKO
	)
end

local function baueFoerderband(ordner: Instance)
	local m = modell("Packhaus", ordner)
	local P = PLAN.Packhaus
	local w, t = P.x1 - P.x0, P.z1 - P.z0
	local mx, mz = (P.x0 + P.x1) / 2, (P.z0 + P.z1) / 2
	local hoehe = 12
	block(m, "Wand", Vector3.new(w, hoehe + 0.3, t), CFrame.new(mx, OBEN + hoehe / 2 - 0.15, mz), FARBE.Mint)
	block(
		m,
		"Sockelleiste",
		Vector3.new(w + 0.3, 1, t + 0.3),
		CFrame.new(mx, OBEN + 0.5, mz),
		FARBE.FliederDunkel,
		nil,
		DEKO
	)
	-- Satteldach, First entlang X
	local dachH = 5
	local yD = OBEN + hoehe + dachH / 2
	keil(m, "Dach", Vector3.new(w + 2, dachH, t / 2 + 1), CFrame.new(mx, yD, mz - t / 4 - 0.5), FARBE.Rosa)
	keil(
		m,
		"Dach",
		Vector3.new(w + 2, dachH, t / 2 + 1),
		CFrame.new(mx, yD, mz + t / 4 + 0.5) * CFrame.Angles(0, math.pi, 0),
		FARBE.Rosa
	)
	block(m, "First", Vector3.new(w + 2.2, 0.5, 0.8), CFrame.new(mx, OBEN + hoehe + dachH, mz), FARBE.Weiss, nil, DEKO)
	-- Rolltor und Schild nach Norden (zur Werkstraße)
	local front = P.z0
	local tp = Vector3.new(mx - 5, OBEN + 4.5, front - 0.1)
	local tcf = CFrame.lookAt(tp, tp - Vector3.zAxis)
	block(m, "Torblatt", Vector3.new(10, 9, 0.3), tcf, FARBE.Vanille)
	for i = 1, 4 do
		block(
			m,
			"Lamelle",
			Vector3.new(9.8, 0.25, 0.2),
			tcf * CFrame.new(0, -4.5 + i * 1.8, -0.2),
			FARBE.Weiss,
			nil,
			DEKO
		)
	end
	block(m, "Torrahmen", Vector3.new(11, 9.8, 0.2), tcf * CFrame.new(0, 0.4, 0.1), FARBE.Weiss, nil, DEKO)
	local schild = block(
		m,
		"Schild",
		Vector3.new(12, 2, 0.3),
		CFrame.lookAt(Vector3.new(mx + 8, OBEN + 9.5, front - 0.2), Vector3.new(mx + 8, OBEN + 9.5, front - 2)),
		FARBE.Weiss,
		nil,
		DEKO
	)
	schrift(schild, "Verpackung", FARBE.SchildBlau)
	fenster(
		m,
		CFrame.lookAt(Vector3.new(mx + 9, OBEN + 5, front - 0.1), Vector3.new(mx + 9, OBEN + 5, front - 1)),
		5,
		3.6
	)
	for _, dz in { -8, 8 } do
		fenster(
			m,
			CFrame.lookAt(Vector3.new(P.x0 - 0.1, OBEN + 6, mz + dz), Vector3.new(P.x0 - 1, OBEN + 6, mz + dz)),
			5,
			3.6
		)
	end
	-- Öffnung für das Förderband (Ostseite)
	block(
		m,
		"Bandluke",
		Vector3.new(0.2, 4.4, 5),
		CFrame.new(P.x1 + 0.05, BAND_OBEN + 1.2, BAND_Z),
		FARBE.Dunkel,
		nil,
		DEKO
	)
	block(
		m,
		"Lukenrahmen",
		Vector3.new(0.3, 5.2, 5.8),
		CFrame.new(P.x1 + 0.02, BAND_OBEN + 1.2, BAND_Z),
		FARBE.Weiss,
		nil,
		DEKO
	)

	-- Förderband
	local f = modell("Foerderband", ordner)
	local laenge = BAND_X1 - BAND_X0
	local bx = (BAND_X0 + BAND_X1) / 2
	block(f, "Band", Vector3.new(laenge, 0.3, 3.4), CFrame.new(bx, BAND_OBEN - 0.15, BAND_Z), FARBE.Gummi)
	block(f, "Rahmen", Vector3.new(laenge, 0.9, 3), CFrame.new(bx, BAND_OBEN - 0.75, BAND_Z), FARBE.Lavendel)
	for _, dz in { -1.9, 1.9 } do
		block(
			f,
			"Seitenleiste",
			Vector3.new(laenge, 0.7, 0.4),
			CFrame.new(bx, BAND_OBEN + 0.05, BAND_Z + dz),
			FARBE.MetallHell,
			nil,
			DEKO
		)
	end
	for _, x in { BAND_X0 + 0.6, BAND_X1 - 0.6 } do
		walze(f, "Rolle", 3.6, 1.2, CFrame.new(x, BAND_OBEN - 0.5, BAND_Z) * ACHSE_Z, FARBE.MetallHell, nil, DEKO)
	end
	for x = BAND_X0 + 6, BAND_X1 - 4, 13 do
		for _, dz in { -1.3, 1.3 } do
			block(
				f,
				"Bein",
				Vector3.new(0.45, BAND_OBEN - 1.2 - OBEN + 0.2, 0.45),
				CFrame.new(x, (BAND_OBEN - 1.2 + OBEN - 0.2) / 2, BAND_Z + dz),
				FARBE.FliederDunkel,
				nil,
				DEKO
			)
		end
		block(
			f,
			"Querstrebe",
			Vector3.new(0.3, 0.3, 2.6),
			CFrame.new(x, OBEN + 0.9, BAND_Z),
			FARBE.FliederDunkel,
			nil,
			DEKO
		)
	end
	-- Kartons auf dem Band
	for x = BAND_X0 + 8, BAND_X1 - 6, 13 do
		kiste(
			f,
			CFrame.new(x, BAND_OBEN + 1, BAND_Z) * CFrame.Angles(0, math.rad((x % 7) - 3), 0),
			Vector3.new(2.6, 2, 2.4)
		)
	end
	-- Warnschild
	local ws = block(
		f,
		"Warnschild",
		Vector3.new(4, 1.4, 0.2),
		CFrame.lookAt(Vector3.new(bx, BAND_OBEN - 0.8, BAND_Z - 1.62), Vector3.new(bx, BAND_OBEN - 0.8, BAND_Z - 3)),
		FARBE.Warngelb,
		nil,
		DEKO
	)
	schrift(ws, "Vorsicht, wackelt!", FARBE.Dunkel)

	-- Ablage am Ende: Paletten mit Kartonstapeln
	for i, pz in { -78, -66 } do
		local px = 860
		block(
			f,
			"Palette",
			Vector3.new(6, 0.7, 6),
			CFrame.new(px, OBEN + 0.35, pz),
			FARBE.Holz,
			Enum.Material.WoodPlanks,
			DEKO
		)
		local stapel = if i == 1 then 3 else 2
		for k = 0, stapel - 1 do
			for _, d in { { -1.4, -1.4 }, { 1.4, 1.4 }, { 1.4, -1.4 }, { -1.4, 1.4 } } do
				if k < stapel - 1 or d[1] < 0 then
					kiste(f, CFrame.new(px + d[1], OBEN + 1.7 + k * 2.1, pz + d[2]), Vector3.new(2.7, 2, 2.7))
				end
			end
		end
	end
	parkplatz(Vector3.new(861, OBEN, -50), Vector3.new(-1, 0, 0), "Gabelstapler")
	parkplatz(Vector3.new(861, OBEN, -38), Vector3.new(-1, 0, 0), "Gabelstapler")
	-- Bodenmarkierung der Staplerplätze
	for _, z in { -56, -44, -32 } do
		block(f, "Parklinie", Vector3.new(9, 0.05, 0.4), CFrame.new(861, OBEN + 0.0, z), FARBE.Warngelb, nil, DEKO)
	end
	table.insert(hindernisse, { x = mx, z = mz, r = 24 })
end

----------------------------------------------------------------------
-- Containerlager und Turmkran (statisch)
----------------------------------------------------------------------

local CONTAINER = Vector3.new(8, 8.6, 24) -- Breite (X), Höhe, Länge (Z)
local CONTAINER_FARBEN = {
	Color3.fromRGB(255, 160, 170),
	Color3.fromRGB(150, 214, 196),
	Color3.fromRGB(150, 196, 236),
	Color3.fromRGB(250, 222, 130),
	Color3.fromRGB(200, 170, 236),
	Color3.fromRGB(255, 190, 140),
}

-- Ein Container; cf = Mitte der Unterseite, Länge entlang lokal Z
local function container(m: Instance, cf: CFrame, farbe: Color3, beschriften: boolean)
	local g = CONTAINER
	local mitte = cf * CFrame.new(0, g.Y / 2, 0)
	local koerper = block(m, "Container", Vector3.new(g.X - 0.3, g.Y - 0.3, g.Z - 0.6), mitte, farbe)
	local dunkel = farbe:Lerp(FARBE.Dunkel, 0.35)
	for _, dz in { -1, 1 } do
		block(
			m,
			"Stirnrahmen",
			Vector3.new(g.X, g.Y, 0.5),
			mitte * CFrame.new(0, 0, dz * (g.Z / 2 - 0.25)),
			dunkel,
			nil,
			DEKO
		)
	end
	for _, dx in { -1, 1 } do
		block(
			m,
			"Dachkante",
			Vector3.new(0.4, 0.4, g.Z - 0.6),
			mitte * CFrame.new(dx * (g.X / 2 - 0.1), g.Y / 2 - 0.1, 0),
			dunkel,
			nil,
			DEKO
		)
	end
	-- Verriegelungsstangen an der Tür (Stirnseite +Z)
	for _, dx in { -1.2, 1.2 } do
		block(
			m,
			"Riegel",
			Vector3.new(0.2, g.Y - 1.2, 0.2),
			mitte * CFrame.new(dx, 0, g.Z / 2 + 0.05),
			FARBE.MetallHell,
			nil,
			DEKO
		)
	end
	if beschriften then
		schrift(koerper, "WABBEL", FARBE.Weiss, Enum.NormalId.Left)
	end
	return koerper
end

local function baueContainerlager(ordner: Instance)
	local m = modell("Containerlager", ordner)
	local zufall = Random.new(4011)
	local spalten = { 877, 887, 897, 911, 921 }
	local reihen = { -46, -14, 18 }
	-- feste Stapelhöhen (0 = leer), damit der Kran über einer niedrigen Stelle hängt
	local hoehen = {
		{ 2, 1, 3, 2, 1 },
		{ 1, 3, 2, 0, 2 },
		{ 2, 1, 1, 2, 3 },
	}
	for r, z in reihen do
		for s, x in spalten do
			local anzahl = hoehen[r][s]
			for k = 0, anzahl - 1 do
				local farbe = CONTAINER_FARBEN[zufall:NextInteger(1, #CONTAINER_FARBEN)]
				local versatz = zufall:NextNumber(-0.4, 0.4)
				container(m, CFrame.new(x + versatz * 0.5, OBEN + k * CONTAINER.Y, z + versatz), farbe, s == 1)
			end
		end
	end
	table.insert(hindernisse, { x = 900, z = -14, r = 60 })
end

local function baueKran(ordner: Instance)
	local m = modell("Turmkran", ordner)
	local kx, kz = 852, 30
	local seite = 4
	local hoehe = 48
	local gelb = FARBE.Warngelb
	block(m, "Fundament", Vector3.new(9, 2, 9), CFrame.new(kx, OBEN + 0.4, kz), FARBE.BetonHell, Enum.Material.Concrete)
	local y0 = OBEN + 1.4
	local ecken = {
		Vector3.new(-seite / 2, 0, -seite / 2),
		Vector3.new(seite / 2, 0, -seite / 2),
		Vector3.new(seite / 2, 0, seite / 2),
		Vector3.new(-seite / 2, 0, seite / 2),
	}
	local basis = Vector3.new(kx, y0, kz)
	for _, e in ecken do
		stange(m, "Eckstiel", basis + e, basis + e + Vector3.new(0, hoehe, 0), 0.55, gelb, nil, DEKO)
	end
	local segH = 8
	for s = 0, hoehe / segH do
		local y = s * segH
		for i = 1, 4 do
			local a, b = ecken[i], ecken[i % 4 + 1]
			stange(
				m,
				"Riegel",
				basis + a + Vector3.new(0, y, 0),
				basis + b + Vector3.new(0, y, 0),
				0.3,
				gelb,
				nil,
				DEKO
			)
			if s < hoehe / segH then
				local unten = if s % 2 == 0 then a else b
				local oben = if s % 2 == 0 then b else a
				stange(
					m,
					"Diagonale",
					basis + unten + Vector3.new(0, y, 0),
					basis + oben + Vector3.new(0, y + segH, 0),
					0.25,
					gelb,
					nil,
					DEKO
				)
			end
		end
	end
	-- Drehkranz, Kabine, Turmspitze
	local top = y0 + hoehe
	saeule(m, "Drehkranz", 1.4, 5.4, Vector3.new(kx, top + 0.7, kz), FARBE.Dunkel, nil, DEKO)
	block(m, "Kabine", Vector3.new(3.6, 3.4, 3.6), CFrame.new(kx, top + 2.6, kz + 3.6), FARBE.Weiss, nil, DEKO)
	local kabGlas = block(
		m,
		"Kabinenfenster",
		Vector3.new(3.2, 1.8, 0.2),
		CFrame.new(kx, top + 3, kz + 5.45),
		FARBE.Glas,
		Enum.Material.Glass,
		DEKO
	)
	fensterLicht(kabGlas)
	block(m, "Kabinendach", Vector3.new(4, 0.4, 4), CFrame.new(kx, top + 4.5, kz + 3.6), FARBE.Rosa, nil, DEKO)
	local spitze = Vector3.new(kx, top + 11, kz)
	for _, e in ecken do
		stange(m, "Turmspitze", Vector3.new(kx, top + 1.4, kz) + e * 0.6, spitze, 0.4, gelb, nil, DEKO)
	end
	local warn1 = kugel(m, "Warnlicht", 0.9, spitze + Vector3.new(0, 0.6, 0), FARBE.Rot, nil, DEKO)
	nachtlicht(warn1)

	-- Ausleger nach Osten (Dreiecks-Fachwerk) und Gegenausleger nach Westen
	local yA = top + 1.6
	local laenge = 62
	local gegen = 18
	local unten1 = Vector3.new(kx, yA, kz - 1.2)
	local unten2 = Vector3.new(kx, yA, kz + 1.2)
	local obenA = Vector3.new(kx, yA + 2.6, kz)
	local dx = Vector3.new(laenge, 0, 0)
	stange(m, "Untergurt", unten1, unten1 + dx, 0.4, gelb, nil, DEKO)
	stange(m, "Untergurt", unten2, unten2 + dx, 0.4, gelb, nil, DEKO)
	stange(m, "Obergurt", obenA, obenA + dx - Vector3.new(1, 0, 0), 0.4, gelb, nil, DEKO)
	local schritt = 5
	for i = 0, math.floor(laenge / schritt) - 1 do
		local x = i * schritt
		local u = if i % 2 == 0 then unten1 else unten2
		stange(m, "Fachwerk", u + Vector3.new(x, 0, 0), obenA + Vector3.new(x + schritt, 0, 0), 0.22, gelb, nil, DEKO)
	end
	local warn2 = kugel(m, "Warnlicht", 0.8, obenA + dx - Vector3.new(1, -0.5, 0), FARBE.Rot, nil, DEKO)
	nachtlicht(warn2)
	-- Gegenausleger mit Betongewichten
	block(m, "Gegenausleger", Vector3.new(gegen, 0.8, 3), CFrame.new(kx - gegen / 2, yA, kz), FARBE.Lavendel, nil, DEKO)
	for i = 0, 2 do
		block(
			m,
			"Gewicht",
			Vector3.new(2.2, 3.6, 3.4),
			CFrame.new(kx - gegen + 1.4 + i * 2.4, yA - 1.4, kz),
			FARBE.BetonHell,
			Enum.Material.Concrete,
			DEKO
		)
	end
	-- Abspannungen von der Spitze
	stange(m, "Abspannung", spitze, obenA + dx * 0.7, 0.2, FARBE.Dunkel, nil, DEKO)
	stange(m, "Abspannung", spitze, Vector3.new(kx - gegen + 1, yA + 0.4, kz), 0.2, FARBE.Dunkel, nil, DEKO)
	local schild = block(
		m,
		"Kranschild",
		Vector3.new(10, 2.2, 0.3),
		CFrame.new(kx + 12, yA + 1.4, kz + 1.4),
		FARBE.Weiss,
		nil,
		DEKO
	)
	schrift(schild, "WABBEL", FARBE.SchildBlau, Enum.NormalId.Back)

	-- Laufkatze mit Seil, Haken und einem hängenden Container
	local katzeX = kx + 46
	block(m, "Laufkatze", Vector3.new(3, 1, 3), CFrame.new(katzeX, yA - 0.5, kz), FARBE.Dunkel, nil, DEKO)
	local hakenY = OBEN + 37
	stange(
		m,
		"Seil",
		Vector3.new(katzeX, yA - 1, kz),
		Vector3.new(katzeX, hakenY + 0.8, kz),
		0.18,
		FARBE.Dunkel,
		nil,
		DEKO
	)
	block(m, "Hakenflasche", Vector3.new(1.6, 1.6, 1), CFrame.new(katzeX, hakenY, kz), gelb, nil, DEKO)
	local lastUnten = hakenY - 7.5 - CONTAINER.Y
	local lastCf = CFrame.new(katzeX, lastUnten, kz) * CFrame.Angles(0, math.rad(90), 0)
	local last = container(m, lastCf, CONTAINER_FARBEN[3], false)
	last.CanCollide = false
	for _, sz in { -1, 1 } do
		stange(
			m,
			"Gehaenge",
			Vector3.new(katzeX, hakenY - 0.8, kz),
			Vector3.new(katzeX + sz * 10, lastUnten + CONTAINER.Y, kz),
			0.15,
			FARBE.Dunkel,
			nil,
			DEKO
		)
	end
	table.insert(hindernisse, { x = kx, z = kz, r = 8 })
end

----------------------------------------------------------------------
-- Hoflampen, Bäume, Hecken und Pausenplatz
----------------------------------------------------------------------

-- Hohe Hoflampe mit Ausleger; blick = Richtung, in die der Lampenkopf zeigt
local function hoflampe(m: Instance, x: number, z: number, blick: Vector3, mitLicht: boolean)
	local y = boden(x, z)
	local lm = modell("Hoflampe", m)
	saeule(lm, "Fuss", 1.2, 1.6, Vector3.new(x, y + 0.3, z), FARBE.Dunkel)
	saeule(lm, "Mast", 13, 0.6, Vector3.new(x, y + 6.9, z), FARBE.FliederDunkel)
	local oben = Vector3.new(x, y + 13.2, z)
	local kopfPos = oben + blick * 3 + Vector3.new(0, -0.4, 0)
	stange(lm, "Ausleger", oben, oben + blick * 3.2, 0.35, FARBE.FliederDunkel, nil, DEKO)
	block(
		lm,
		"Lampenhaube",
		Vector3.new(2.6, 0.6, 1.6),
		CFrame.lookAt(kopfPos + Vector3.new(0, 0.45, 0), kopfPos + Vector3.new(0, 0.45, 0) + blick),
		FARBE.Rosa,
		nil,
		DEKO
	)
	local kopf =
		block(lm, "Lampe", Vector3.new(2, 0.4, 1.2), CFrame.lookAt(kopfPos, kopfPos + blick), FARBE.Lampe, nil, DEKO)
	nachtlicht(kopf, if mitLicht then 36 else nil)
	kugel(lm, "Kappe", 0.7, oben + Vector3.new(0, 0.3, 0), FARBE.Rosa, nil, DEKO)
end

local function baum(m: Instance, x: number, z: number, groesse: number)
	local y = boden(x, z)
	local b = modell("Baum", m)
	local stammH = 5 * groesse
	saeule(
		b,
		"Stamm",
		stammH + 0.6,
		1.1 * groesse,
		Vector3.new(x, y + stammH / 2 - 0.3, z),
		FARBE.Stamm,
		Enum.Material.Wood
	)
	local k = Vector3.new(x, y + stammH + 2.6 * groesse, z)
	kugel(b, "Krone", 7 * groesse, k, FARBE.Laub, Enum.Material.SmoothPlastic, { CanCollide = false })
	kugel(b, "Krone", 5 * groesse, k + Vector3.new(2.6, -0.8, 1.2) * groesse, FARBE.LaubDunkel, nil, DEKO)
	kugel(b, "Krone", 4.6 * groesse, k + Vector3.new(-2.2, 0.6, -1.8) * groesse, FARBE.LaubDunkel, nil, DEKO)
	kugel(b, "Krone", 4 * groesse, k + Vector3.new(-0.4, 2.8, 0.6) * groesse, FARBE.Laub, nil, DEKO)
	table.insert(hindernisse, { x = x, z = z, r = 4 * groesse })
end

local function hecke(m: Instance, x0: number, z0: number, x1: number, z1: number)
	local a = Vector3.new(x0, boden(x0, z0) + 1.2, z0)
	local b = Vector3.new(x1, boden(x1, z1) + 1.2, z1)
	local laenge = (b - a).Magnitude
	local mitte = (a + b) / 2
	block(
		m,
		"Hecke",
		Vector3.new(laenge, 2.6, 2.4),
		CFrame.lookAt(mitte, mitte + (b - a).Unit) * CFrame.Angles(0, math.rad(90), 0),
		FARBE.LaubDunkel,
		Enum.Material.Grass
	)
	local stuecke = math.max(1, math.floor(laenge / 3.2))
	for i = 0, stuecke do
		local p = a:Lerp(b, i / stuecke) + Vector3.new(0, 1.3, 0)
		kugel(m, "Heckenballen", 2.6, p, FARBE.Laub, nil, DEKO)
	end
end

local function baueGruen(ordner: Instance)
	local m = modell("Gruen", ordner)
	-- Hoflampen entlang der Werkstraße (zwei davon mit Licht)
	local S = PLAN.Strasse
	hoflampe(m, 700, S.z0 - 2.5, Vector3.zAxis, true)
	hoflampe(m, 812, S.z0 - 2.5, Vector3.zAxis, false)
	hoflampe(m, 890, S.z0 - 2.5, Vector3.zAxis, false)
	hoflampe(m, 762, S.z1 + 2.5, -Vector3.zAxis, false)
	hoflampe(m, 845, S.z1 + 2.5, -Vector3.zAxis, true)

	-- Bäume rund ums Büro, am Parkplatz und an den Zaunecken
	for _, b in
		{
			{ 630, -200, 1.1 },
			{ 662, -206, 1.25 },
			{ 694, -196, 1 },
			{ 705, -150, 1.15 },
			{ 704, -122, 0.95 },
			{ 626, -48, 1.05 },
			{ 656, -42, 1.2 },
			{ 690, -50, 1 },
			{ 622, 30, 1.15 },
			{ 700, 34, 1 },
			{ 702, -226, 0.9 },
		}
	do
		baum(m, b[1], b[2], b[3])
	end
	-- Hecken vor dem Büro und am Parkplatz
	hecke(m, 624, -129, 644, -129)
	hecke(m, 668, -129, 688, -129)
	hecke(m, 614, -58, 704, -58)

	-- Pausenplatz mit Tisch, Bänken und Sonnenschirm
	local px, pz = 676, 0
	local py = boden(px, pz)
	block(
		m,
		"Pausenplatz",
		Vector3.new(20, 1, 16),
		CFrame.new(px, py - 0.35, pz),
		FARBE.BetonHell,
		Enum.Material.Concrete
	)
	local ty = py + 0.15
	block(
		m,
		"Tischplatte",
		Vector3.new(7, 0.4, 3.2),
		CFrame.new(px, ty + 2.6, pz),
		FARBE.Holz,
		Enum.Material.WoodPlanks
	)
	for _, dx in { -2.6, 2.6 } do
		block(m, "Tischbein", Vector3.new(0.4, 2.5, 2.4), CFrame.new(px + dx, ty + 1.25, pz), FARBE.Weiss, nil, DEKO)
	end
	for _, dz in { -2.8, 2.8 } do
		block(
			m,
			"Bank",
			Vector3.new(7, 0.4, 1.3),
			CFrame.new(px, ty + 1.6, pz + dz),
			FARBE.Holz,
			Enum.Material.WoodPlanks
		)
		for _, dx in { -2.6, 2.6 } do
			block(
				m,
				"Bankbein",
				Vector3.new(0.4, 1.6, 1),
				CFrame.new(px + dx, ty + 0.8, pz + dz),
				FARBE.Weiss,
				nil,
				DEKO
			)
		end
	end
	saeule(m, "Schirmstock", 7.4, 0.3, Vector3.new(px, ty + 3.7, pz), FARBE.Weiss, nil, DEKO)
	ei(m, "Sonnenschirm", Vector3.new(10, 2.6, 10), CFrame.new(px, ty + 7.3, pz), FARBE.Rosa, Enum.Material.Fabric)
	kugel(m, "Schirmknauf", 0.6, Vector3.new(px, ty + 8.6, pz), FARBE.Weiss, nil, DEKO)
	wegpunkt(px + 7, ty, pz)
end

-- Fässer, Kistenstapel und das Wahrzeichen: ein riesiger Wackelpudding auf einem Teller
local function fass(m: Instance, pos: Vector3, farbe: Color3)
	saeule(m, "Fass", 3.4, 2.4, pos + Vector3.new(0, 1.7, 0), farbe)
	for _, dy in { 0.8, 2.6 } do
		saeule(m, "Fassreifen", 0.25, 2.5, pos + Vector3.new(0, dy, 0), FARBE.Weiss, nil, DEKO)
	end
	saeule(m, "Fassdeckel", 0.12, 1.8, pos + Vector3.new(0, 3.43, 0), farbe:Lerp(FARBE.Weiss, 0.4), nil, DEKO)
end

local function baueLagerDeko(ordner: Instance)
	local m = modell("Lagerplatz", ordner)
	local farben = { FARBE.Rosa, FARBE.Mint, FARBE.Himmel, FARBE.Vanille }
	-- Fassgruppen
	for g, mitte in { Vector3.new(836, OBEN, -24), Vector3.new(764, OBEN, 42) } do
		local i = 0
		for _, d in { { 0, 0 }, { 2.6, 0 }, { 1.3, 2.2 }, { -2.6, 0 }, { -1.3, 2.2 }, { 1.3, -2.2 }, { -1.3, -2.2 } } do
			i += 1
			fass(m, mitte + Vector3.new(d[1], 0, d[2]), farben[(i + g) % #farben + 1])
		end
	end
	-- Paletten mit Kartons
	for _, p in { Vector3.new(782, OBEN, -36), Vector3.new(800, OBEN, -18) } do
		block(
			m,
			"Palette",
			Vector3.new(6, 0.7, 6),
			CFrame.new(p + Vector3.new(0, 0.35, 0)),
			FARBE.Holz,
			Enum.Material.WoodPlanks,
			DEKO
		)
		for k = 0, 1 do
			for _, d in { { -1.4, -1.4 }, { 1.4, 1.4 }, { 1.4, -1.4 }, { -1.4, 1.4 } } do
				if k == 0 or d[2] > 0 then
					kiste(m, CFrame.new(p + Vector3.new(d[1], 1.7 + k * 2.1, d[2])), Vector3.new(2.7, 2, 2.7))
				end
			end
		end
	end
	-- Abstellplatz für einen weiteren Lieferwagen
	parkplatz(Vector3.new(812, OBEN, -46), Vector3.new(-1, 0, 0), "Lieferwagen")
	for _, z in { -52, -40 } do
		block(m, "Parklinie", Vector3.new(20, 0.05, 0.4), CFrame.new(812, OBEN + 0.0, z), FARBE.Linie, nil, DEKO)
	end

	-- Wahrzeichen: Riesen-Wackelpudding mit Sahne und Kirsche
	local px, pz = 650, 16
	local y = boden(px, pz)
	local w = modell("Riesenpudding", ordner)
	saeule(w, "Podest", 1.4, 22, Vector3.new(px, y + 0.4, pz), FARBE.BetonHell, Enum.Material.Concrete)
	saeule(w, "Teller", 0.8, 18, Vector3.new(px, y + 1.5, pz), FARBE.Weiss)
	saeule(w, "Tellerrand", 0.5, 19, Vector3.new(px, y + 1.9, pz), FARBE.Himmel, nil, DEKO)
	local schichten = { FARBE.Rosa, FARBE.Vanille, FARBE.Rosa }
	local py = y + 1.9
	for i, farbe in schichten do
		local h = 3.2
		local d = 13 - i * 1.4
		saeule(
			w,
			"Puddingschicht",
			h,
			d,
			Vector3.new(px, py + h / 2, pz),
			farbe,
			nil,
			{ Transparency = 0.12, Reflectance = 0.05 }
		)
		py += h
	end
	ei(w, "Puddingkuppe", Vector3.new(8.4, 3, 8.4), CFrame.new(px, py, pz), FARBE.Rosa)
	for k = 0, 5 do
		local a = math.rad(k * 60)
		kugel(w, "Sahne", 1.6, Vector3.new(px + math.cos(a) * 3, py + 1, pz + math.sin(a) * 3), FARBE.Weiss, nil, DEKO)
	end
	kugel(w, "Sahne", 2.4, Vector3.new(px, py + 1.6, pz), FARBE.Weiss, nil, DEKO)
	kugel(w, "Kirsche", 2, Vector3.new(px, py + 3.4, pz), FARBE.Rot)
	stange(
		w,
		"Kirschstiel",
		Vector3.new(px, py + 4.2, pz),
		Vector3.new(px + 0.8, py + 5.8, pz + 0.3),
		0.2,
		FARBE.Stamm,
		nil,
		DEKO
	)
	local tafel = block(
		w,
		"Tafel",
		Vector3.new(7, 2, 0.4),
		CFrame.lookAt(Vector3.new(px, y + 0.9, pz - 11.6), Vector3.new(px, y + 0.9, pz - 13)),
		FARBE.Weiss,
		nil,
		DEKO
	)
	schrift(tafel, "Seit 1887 wabbelig", FARBE.SchildBlau)
	table.insert(hindernisse, { x = px, z = pz, r = 12 })
end

----------------------------------------------------------------------
-- Kisten-Schicht (Job, siehe KistenJob.luau): Kistenausgabe am Ende des Förderbands und
-- Kistenannahme auf Laderampe 2 der großen Halle. Je ein Teil trägt den Tag, an dem der Job
-- seinen Prompt anbringt ("KistenAusgabe" bzw. "KistenAnnahme").
----------------------------------------------------------------------

local KISTE = Vector3.new(1.7, 1.25, 1.35) -- Größe einer Gelee-Kiste (gleich wie in KistenJob.luau)
local KISTE_HOLZ = Color3.fromRGB(250, 228, 196)
local KISTE_BAND = Color3.fromRGB(255, 150, 190)
local KISTE_GELEE = Color3.fromRGB(255, 120, 165)

-- Gelee-Kiste als Deko: helles Holz, rosa Klebeband rundherum, vorne ein Fenster mit Gelee.
-- cf = Mitte der Kiste, das Fenster zeigt zur Vorderseite von cf.
local function geleeKiste(m: Instance, cf: CFrame)
	block(m, "GeleeKiste", KISTE, cf, KISTE_HOLZ, Enum.Material.WoodPlanks, DEKO)
	block(m, "Klebeband", Vector3.new(0.42, KISTE.Y + 0.04, KISTE.Z + 0.04), cf, KISTE_BAND, nil, DEKO)
	block(
		m,
		"Geleefenster",
		Vector3.new(0.5, 0.55, 0.06),
		cf * CFrame.new(-0.5, 0.05, -KISTE.Z / 2 - 0.02),
		KISTE_GELEE,
		Enum.Material.Glass,
		{ CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 0.25 }
	)
end

-- Tisch mit kleiner Rutsche am Ostende des Förderbands, darauf ein Kistenstapel und ein Schild.
-- Liegt zwischen den beiden Paletten (z -75 .. -69), blockiert weder Band noch Staplerplätze.
local function baueKistenausgabe(ordner: Instance)
	local m = modell("Kistenausgabe", ordner)
	local z = BAND_Z
	local tischOben = BAND_OBEN - 0.6 -- etwas tiefer als das Band, die Kisten rutschen herunter
	local tx = 855.6 -- Tischmitte
	-- Rutsche vom Band auf den Tisch
	local a = Vector3.new(BAND_X1 + 0.15, BAND_OBEN - 0.08, z)
	local b = Vector3.new(853.1, tischOben + 0.08, z)
	local neigung = math.atan2(b.Y - a.Y, b.X - a.X)
	block(
		m,
		"Rutsche",
		Vector3.new((b - a).Magnitude, 0.15, 3.2),
		CFrame.new((a + b) / 2) * CFrame.Angles(0, 0, neigung),
		FARBE.MetallHell,
		Enum.Material.Metal,
		DEKO
	)
	-- Tischplatte: an ihr hängt der Prompt "Kiste nehmen"
	local platte =
		block(m, "Ausgabetisch", Vector3.new(5, 0.3, 3.8), CFrame.new(tx, tischOben - 0.15, z), FARBE.Lavendel)
	markiere(platte, "KistenAusgabe")
	local beinH = tischOben - 0.3 - OBEN
	for _, dx in { -2.15, 2.15 } do
		for _, dz in { -1.6, 1.6 } do
			block(
				m,
				"Tischbein",
				Vector3.new(0.35, beinH, 0.35),
				CFrame.new(tx + dx, OBEN + beinH / 2, z + dz),
				FARBE.FliederDunkel,
				nil,
				DEKO
			)
		end
	end
	for _, dz in { -1.95, 1.95 } do
		block(
			m,
			"Kante",
			Vector3.new(5, 0.35, 0.12),
			CFrame.new(tx, tischOben + 0.17, z + dz),
			FARBE.MetallHell,
			nil,
			DEKO
		)
	end
	block(m, "Anschlag", Vector3.new(0.12, 0.5, 3.8), CFrame.new(tx + 2.56, tischOben + 0.25, z), FARBE.Rosa, nil, DEKO)
	-- Kistenstapel auf dem Tisch (Fenster nach Norden zur Werkstraße)
	local unten = tischOben + KISTE.Y / 2
	geleeKiste(m, CFrame.new(tx - 0.6, unten, z) * CFrame.Angles(0, math.rad(4), 0))
	geleeKiste(m, CFrame.new(tx + 1.25, unten, z) * CFrame.Angles(0, math.rad(-3), 0))
	geleeKiste(m, CFrame.new(tx + 0.3, unten + KISTE.Y, z) * CFrame.Angles(0, math.rad(6), 0))
	-- Schild "Gelee-Kisten" auf zwei Pfosten, nach Norden lesbar
	local sz = z - 2.5
	for _, dx in { -2.2, 2.2 } do
		block(
			m,
			"Schildpfosten",
			Vector3.new(0.3, 6.6, 0.3),
			CFrame.new(tx + dx, OBEN + 3.3, sz),
			FARBE.Weiss,
			nil,
			DEKO
		)
	end
	local sp = Vector3.new(tx, OBEN + 6, sz - 0.25)
	local schild =
		block(m, "Schild", Vector3.new(4.8, 1.3, 0.2), CFrame.lookAt(sp, sp - Vector3.zAxis), FARBE.Weiss, nil, DEKO)
	schrift(schild, "Gelee-Kisten", FARBE.SchildBlau)
end

-- Annahme auf Laderampe 2 (x 828..864): markierte Fläche mit Palette vor dem Pfeiler zwischen
-- den beiden Toren, darüber ein Schild am Pfeiler. Abgeladene Kisten stapelt KistenJob auf der Palette.
local function baueKistenannahme(ordner: Instance)
	local m = modell("Kistenannahme", ordner)
	local x, z = 846, -133.2
	block(m, "Markierung", Vector3.new(5.4, 0.05, 4.6), CFrame.new(x, RAMPE_OBEN + 0.025, z), FARBE.Warngelb, nil, DEKO)
	local palette = block(
		m,
		"Annahmepalette",
		Vector3.new(4.2, 0.5, 4.2),
		CFrame.new(x, RAMPE_OBEN + 0.25, z),
		FARBE.Holz,
		Enum.Material.WoodPlanks
	)
	markiere(palette, "KistenAnnahme")
	-- Schild am Pfeiler (Vorderseite des Pfeilers bei z -135.7), nach Süden lesbar
	local sp = Vector3.new(x, RAMPE_OBEN + 5.4, -135.55)
	local schild =
		block(m, "Schild", Vector3.new(4.4, 1.4, 0.2), CFrame.lookAt(sp, sp + Vector3.zAxis), FARBE.Weiss, nil, DEKO)
	schrift(schild, "Annahme", FARBE.SchildBlau)
	block(m, "Schildrand", Vector3.new(4.6, 0.2, 0.22), CFrame.new(x, RAMPE_OBEN + 4.6, -135.56), KISTE_BAND, nil, DEKO)
end

----------------------------------------------------------------------
-- Bauen
----------------------------------------------------------------------

function WabbelWerke.bauen(ordner: Folder)
	zaehler.teile = 0
	zaehler.lichter = 0
	table.clear(briefkaesten)
	table.clear(parkplaetze)
	table.clear(wegpunkte)
	table.clear(hindernisse)

	local zone = Instance.new("Folder")
	zone.Name = "WabbelWerke"
	zone.Parent = ordner

	sicher("Hof", function()
		baueHof(zone)
	end)
	sicher("Zaun", function()
		baueZaun(zone)
	end)
	sicher("Tor", function()
		baueTor(zone)
	end)
	sicher("Buero", function()
		baueBuero(zone)
	end)
	sicher("Halle", function()
		baueHalle(zone)
	end)
	sicher("Zahnraeder", function()
		baueZahnraeder(zone)
	end)
	sicher("Kesselhaus", function()
		baueKesselhaus(zone)
	end)
	sicher("Tanks", function()
		baueTanks(zone)
	end)
	sicher("Foerderband", function()
		baueFoerderband(zone)
	end)
	sicher("Container", function()
		baueContainerlager(zone)
	end)
	sicher("Kran", function()
		baueKran(zone)
	end)
	sicher("Gruen", function()
		baueGruen(zone)
	end)
	sicher("Lagerdeko", function()
		baueLagerDeko(zone)
	end)
	sicher("Kistenausgabe", function()
		baueKistenausgabe(zone)
	end)
	sicher("Kistenannahme", function()
		baueKistenannahme(zone)
	end)

	print(string.format("[WabbelWerke] %d Teile, %d Lichter", zaehler.teile, zaehler.lichter))
	return {
		Briefkaesten = table.clone(briefkaesten),
		Parkplaetze = table.clone(parkplaetze),
		Wegpunkte = table.clone(wegpunkte),
		Hindernisse = table.clone(hindernisse),
		-- Zusatz: gepflasterte Flächen (Rechtecke), unter denen kein hohes Gras wachsen sollte
		Pflaster = {
			{ x0 = PLAN.Strasse.x0, z0 = PLAN.Strasse.z0, x1 = PLAN.Strasse.x1, z1 = PLAN.Strasse.z1 },
			{ x0 = PLAN.Parkplatz.x0, z0 = PLAN.Parkplatz.z0, x1 = PLAN.Parkplatz.x1, z1 = PLAN.Parkplatz.z1 },
			{ x0 = PLAN.Lager.x0, z0 = PLAN.Lager.z0, x1 = PLAN.Lager.x1, z1 = PLAN.Lager.z1 },
			-- Halle samt Rampenhof davor (der Rampenhof reicht 2 Studs unter die Halle)
			{ x0 = PLAN.Halle.x0, z0 = PLAN.Halle.z0, x1 = PLAN.Halle.x1, z1 = PLAN.Strasse.z0 },
			-- Weg zum Büro, Pausenplatz und die Sockel von Büro, Pförtnerhaus und Kesselhaus
			{ x0 = 648, z0 = PLAN.Buero.z1, x1 = 664, z1 = PLAN.Strasse.z0 },
			{ x0 = 666, z0 = -8, x1 = 686, z1 = 8 },
			{ x0 = PLAN.Buero.x0, z0 = PLAN.Buero.z0, x1 = PLAN.Buero.x1, z1 = PLAN.Buero.z1 },
			{ x0 = PLAN.Pforte.x0, z0 = PLAN.Pforte.z0, x1 = PLAN.Pforte.x1, z1 = PLAN.Pforte.z1 },
			{ x0 = PLAN.Kessel.x0, z0 = PLAN.Kessel.z0, x1 = PLAN.Kessel.x1, z1 = PLAN.Kessel.z1 },
		},
		Teile = zaehler.teile,
		Lichter = zaehler.lichter,
	}
end

return WabbelWerke
