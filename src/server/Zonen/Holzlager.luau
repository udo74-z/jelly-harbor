-- Holzfäller-Lager im Wackelwald (Zone X4, östlich vom Bach, südlich der Waldstraße).
--
-- Was hier entsteht:
--   * Tor "Holzfäller-Lager" am Weg von der Waldstraße, Weg aus Holzscheiben bis zum Lagerplatz
--   * Hütte mit Vordach, Bank, Sägebock, Axtbrett mit drei Deko-Äxten und Brennholz; drinnen die Axt-Werkbank
--     mit Schleifstein (Tag "WerkzeugBank", Attribut Werkzeug = "Axt"): hier verbessert man die Axt (Werkzeuge.luau)
--   * Hackklotz mit Deko-Axt (Shared/Axt.luau, Tag "HolzAxtStelle"): hier beginnt der Job (HolzJob.luau)
--   * Holzplatz mit Unterlegern und Haltepfählen (Tag "HolzAblage"): hier stapeln sich die Stämme zur Pyramide
--   * 17 unsichtbare Baumplätze (Tag "HolzBaumplatz"): die Job-Bäume selbst baut HolzJob.luau
--
-- Die Bauflächen in Weltkarte.luau (Zone Wackelwald) halten den Platz frei: Die Natur setzt dort
-- keine Bäume und Büsche. Das Gelände wird nach den Zonen gebaut, darum folgen alle Bauten der
-- natürlichen Bodenhöhe (Weltkarte.hoehe), statt den Boden einzuebnen.
--
-- API: Holzlager.bauen(ordner: Instance) -> ZonenErgebnis
--      Holzlager.plan() -> Lagen und erlaubte Fallwinkel der Bäume (reine Rechnung, für Bau und Tests)

local Holzlager = {}

----------------------------------------------------------------------
-- Dienste und Daten
----------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)

-- Die Deko-Äxte (Shared/Axt.luau) laden wir erst beim Bauen: Holzlager.plan() braucht nur Weltkarte,
-- so können Prüfwerkzeuge den Plan ohne das Axt-Modul lesen.
local function axtModul()
	return require(ReplicatedStorage.Shared.Axt)
end

local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- dreht die Zylinder-Achse (X) nach oben

-- Die zwei Bauflächen (gleich wie in Weltkarte.luau, Zone Wackelwald)
local FAELLGEBIET = { x0 = -474, z0 = -636, x1 = -404, z1 = -562 }
local ZUGANG = { x0 = -446, z0 = -562, x1 = -432, z1 = -548 }

-- Grundflächen der Bauten mit dem Rand, in den kein Baum fallen darf
local BAUTEN = {
	{ name = "Huette", x0 = -449, z0 = -634.5, x1 = -431, z1 = -620.5, rand = 1.5 }, -- samt Vordach
	{ name = "Hackklotz", x0 = -437.1, z0 = -617.1, x1 = -434.9, z1 = -614.9, rand = 1 },
	{ name = "Holzplatz", x0 = -461, z0 = -603, x1 = -451, z1 = -593, rand = 2 },
	{ name = "Platz", x0 = -449, z0 = -618, x1 = -428, z1 = -592, rand = 0 },
	{ name = "Weg", x0 = -442, z0 = -592, x1 = -438, z1 = -548, rand = 1 },
	{ name = "Tor", x0 = -444.5, z0 = -557, x1 = -435.5, z1 = -555, rand = 2 },
	{ name = "Stumpf1", x0 = -464.3, z0 = -596.3, x1 = -462.7, z1 = -594.7, rand = 0.5 },
	{ name = "Stumpf2", x0 = -464.3, z0 = -601.3, x1 = -462.7, z1 = -599.7, rand = 0.5 },
}

-- Die 17 Baumplätze der Job-Bäume (keiner näher als 22 an der Ablage und 21 am Hackklotz)
local BAEUME = {
	{ x = -466, z = -570 },
	{ x = -454, z = -573 },
	{ x = -447, z = -566 },
	{ x = -470, z = -581 },
	{ x = -471, z = -617 },
	{ x = -470, z = -632 },
	{ x = -459, z = -629 },
	{ x = -426, z = -572 },
	{ x = -414, z = -570 },
	{ x = -420, z = -584 },
	{ x = -410, z = -588 },
	{ x = -414, z = -604 },
	{ x = -410, z = -628 },
	{ x = -428, z = -584 },
	{ x = -407, z = -618 },
	{ x = -407, z = -578 },
	{ x = -420, z = -596 },
}

local STAMM = 9 -- Länge des liegenden Stamms (beginnt 1 Stud neben der Stumpfmitte)
local KRONE = 13 -- so weit reicht die Krone beim Umfallen
local AXTSTELLE = { x = -436, z = -616 } -- Hackklotz
local ABLAGE = { x = -456, z = -598 } -- Holzplatz
-- Liegemitte mindestens so weit vom Hackklotz: "Stamm tragen" (9) + "Axt zurückhängen" (10) + 3 Luft
local LIEGEMITTE_AXT = 22
local WINKEL_SCHRITT = 15 -- Kandidaten für die Fallrichtung (Grad)

local HUETTE = { x0 = -449, z0 = -634.5, x1 = -431, z1 = -623.5, vordach = -620.5 }
local TOR_Z = -556
local TOR_X = { -443.6, -436.4 }
local WEG = { x0 = -442, z0 = -592, x1 = -438, z1 = -548 }
local LAGERPLATZ = { x0 = -449, z0 = -618, x1 = -428, z1 = -592 }
local HOLZPLATZ = { x0 = -461, z0 = -603, x1 = -451, z1 = -593 }

----------------------------------------------------------------------
-- Farben
----------------------------------------------------------------------

local FARBE = {
	Rinde = Color3.fromRGB(122, 84, 52),
	RindeDunkel = Color3.fromRGB(100, 68, 44),
	Holz = Color3.fromRGB(176, 124, 84),
	HolzHell = Color3.fromRGB(226, 190, 140),
	Planke = Color3.fromRGB(204, 160, 112),
	Wand = Color3.fromRGB(196, 140, 92),
	Dach = Color3.fromRGB(196, 92, 72),
	DachDunkel = Color3.fromRGB(160, 72, 58),
	Fenster = Color3.fromRGB(190, 226, 255),
	Lampe = Color3.fromRGB(255, 226, 160),
	Metall = Color3.fromRGB(120, 128, 150),
	MetallHell = Color3.fromRGB(200, 206, 216),
	Schild = Color3.fromRGB(240, 222, 186),
	Schrift = Color3.fromRGB(92, 58, 34),
}

----------------------------------------------------------------------
-- Bau-Helfer (wie in Wackelwald.luau, hier kopiert, damit die Dateien unabhängig bleiben)
----------------------------------------------------------------------

-- Zustand eines Bau-Durchgangs (wird in bauen() neu angelegt)
local bau = {
	teile = 0,
	lichter = 0,
	hindernisse = {} :: { { x: number, z: number, r: number } },
}

-- Führt eine Bau-Funktion aus. Ein Fehler wird gemeldet, der Rest wird trotzdem gebaut.
local function sicher(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[Holzlager] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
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

-- Stehender Zylinder, pos = Mittelpunkt
local function zylinder(pos: Vector3, hoehe: number, durchmesser: number, props, parent: Instance): BasePart
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(hoehe, durchmesser, durchmesser)
	props.CFrame = CFrame.new(pos) * AUFRECHT
	return teil(props, parent)
end

-- Liegender Zylinder entlang einer waagrechten Richtung (Grad, 0 = +X, 90 = +Z)
local function rolle(pos: Vector3, laenge: number, durchmesser: number, winkel: number, props, parent: Instance)
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(laenge, durchmesser, durchmesser)
	props.CFrame = CFrame.new(pos) * CFrame.Angles(0, -math.rad(winkel), 0)
	return teil(props, parent)
end

local function modell(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

-- Lampenkopf, der nachts leuchtet (Tag "Nachtlicht", die Atmosphäre schaltet das Licht ein)
local function nachtlicht(p: BasePart, reichweite: number?)
	markiere(p, "Nachtlicht")
	if reichweite and bau.lichter < 3 then
		local licht = Instance.new("PointLight")
		licht.Range = math.min(reichweite, 40)
		licht.Brightness = 1.2
		licht.Color = Color3.fromRGB(255, 214, 150)
		licht.Shadows = false
		licht.Enabled = false -- tagsüber aus
		licht.Parent = p
		bau.lichter += 1
	end
end

local function fensterLicht(p: BasePart)
	p:SetAttribute("TagFarbe", p.Color)
	markiere(p, "Fensterlicht")
end

-- Schrift auf einer Seite eines Teils (Standard: Vorderseite = lokales -Z)
local function schrift(p: BasePart, text: string, farbe: Color3, seite: Enum.NormalId?)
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
	label.TextColor3 = farbe
	label.Parent = gui
	gui.Parent = p
	return gui
end

local function hindernis(x: number, z: number, r: number)
	table.insert(bau.hindernisse, { x = x, z = z, r = r })
end

----------------------------------------------------------------------
-- Geometrie-Helfer
----------------------------------------------------------------------

local function boden(x: number, z: number): number
	return Weltkarte.hoehe(x, z)
end

-- Höchster und tiefster Boden unter einem Rechteck (Raster 1 Stud)
local function bodenSpanne(x0: number, z0: number, x1: number, z1: number): (number, number)
	local tief, hoch = math.huge, -math.huge
	for x = x0, x1, 1 do
		for z = z0, z1, 1 do
			local h = boden(x, z)
			tief = math.min(tief, h)
			hoch = math.max(hoch, h)
		end
	end
	return tief, hoch
end

-- Liegt (x, z) im Rechteck r, um rand vergrößert (negativ = verkleinert)?
local function imRechteck(x: number, z: number, r, rand: number): boolean
	return x >= r.x0 - rand and x <= r.x1 + rand and z >= r.z0 - rand and z <= r.z1 + rand
end

----------------------------------------------------------------------
-- Plan: Baumplätze und erlaubte Fallrichtungen (reine Rechnung, keine Instanzen)
----------------------------------------------------------------------

-- Darf Baum b in Richtung w (Bogenmaß) fallen? Proben 1 … 13 Studs in Fallrichtung, seitlich -2, 0, +2:
-- im Fällgebiet (um 1 verkleinert), nicht in Bauten samt Rand, nicht über Wasser, mehr als 3 Studs vom
-- Fahrbahnrand, nicht in einen anderen Job-Baum. Dazu: Liegemitte weit genug vom Hackklotz und keine
-- Bodenbuckel unter dem liegenden Stamm. Dieselbe Rechnung wie das Prüfskript pruef-lager2.luau.
local function fallFrei(b: { x: number, z: number }, w: number): boolean
	local dx, dz = math.cos(w), math.sin(w)
	local qx, qz = -dz, dx
	for s = 1, KRONE do
		for _, q in { -2, 0, 2 } do
			local x, z = b.x + dx * s + qx * q, b.z + dz * s + qz * q
			if not imRechteck(x, z, FAELLGEBIET, -1) then
				return false
			end
			for _, r in BAUTEN do
				if imRechteck(x, z, r, r.rand) then
					return false
				end
			end
			if Weltkarte.wasserspiegel(x, z) then
				return false
			end
			local strasse, d = Weltkarte.naechsteStrasse(x, z, 30)
			if strasse and d - strasse.breite / 2 < 3 then
				return false
			end
			local abstand = if s <= STAMM + 1 then 2.6 else 2.2
			for _, o in BAEUME do
				if o ~= b and math.sqrt((o.x - x) ^ 2 + (o.z - z) ^ 2) < abstand then
					return false
				end
			end
		end
	end
	local mx, mz = b.x + dx * (1 + STAMM / 2), b.z + dz * (1 + STAMM / 2)
	if math.sqrt((mx - AXTSTELLE.x) ^ 2 + (mz - AXTSTELLE.z) ^ 2) < LIEGEMITTE_AXT then
		return false
	end
	local h0 = boden(b.x, b.z)
	local h1 = boden(b.x + dx * (STAMM + 1), b.z + dz * (STAMM + 1))
	for s = 1, STAMM do
		local h = boden(b.x + dx * s, b.z + dz * s)
		if math.abs(h - (h0 + (h1 - h0) * s / (STAMM + 1))) > 0.6 then
			return false
		end
	end
	return true
end

export type BaumPlan = { nr: number, x: number, z: number, basis: Vector3, winkel: { number } }

local planCache = nil

-- Liefert { baeume = { BaumPlan }, axtStelle = Vector3, ablage = Vector3, faellgebiet, zugang, bauten }.
-- Winkel in Grad (0 = +X, 90 = +Z), aufsteigend. Wird nur einmal gerechnet.
function Holzlager.plan()
	if planCache then
		return planCache
	end
	local baeume = {}
	for i, b in BAEUME do
		local winkel = {}
		for k = 0, 360 / WINKEL_SCHRITT - 1 do
			local grad = k * WINKEL_SCHRITT
			if fallFrei(b, math.rad(grad)) then
				table.insert(winkel, grad)
			end
		end
		table.insert(baeume, {
			nr = i,
			x = b.x,
			z = b.z,
			basis = Vector3.new(b.x, boden(b.x, b.z), b.z),
			winkel = winkel,
		})
	end
	planCache = {
		baeume = baeume,
		axtStelle = Vector3.new(AXTSTELLE.x, boden(AXTSTELLE.x, AXTSTELLE.z), AXTSTELLE.z),
		ablage = Vector3.new(ABLAGE.x, boden(ABLAGE.x, ABLAGE.z), ABLAGE.z),
		faellgebiet = table.clone(FAELLGEBIET),
		zugang = table.clone(ZUGANG),
		bauten = table.clone(BAUTEN),
	}
	return planCache
end

----------------------------------------------------------------------
-- Bauten
----------------------------------------------------------------------

-- Kleine Laterne: Arm mit Lampe an einem Punkt (z. B. oben an einem Pfosten), richtung = Arm nach außen
local function laterne(an: Vector3, richtung: Vector3, parent: Instance, reichweite: number)
	local m = modell("Laterne", parent)
	local spitze = an + richtung * 1.1
	deko({
		Name = "Arm",
		Size = Vector3.new(0.18, 0.18, 1.1),
		CFrame = CFrame.lookAt((an + spitze) / 2, spitze),
		Color = FARBE.Metall,
	}, m)
	local lampe = deko({
		Name = "Laterne",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.8, 0.8, 0.8),
		CFrame = CFrame.new(spitze - Vector3.new(0, 0.6, 0)),
		Color = FARBE.Lampe,
	}, m)
	nachtlicht(lampe, reichweite)
	deko({
		Name = "Hut",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.25, 0.9, 0.9),
		CFrame = CFrame.new(spitze - Vector3.new(0, 0.1, 0)) * AUFRECHT,
		Color = FARBE.Metall,
	}, m)
end

-- Tor über dem Weg: zwei Pfosten, Querbalken, Schild "Holzfäller-Lager", Laterne am Ostpfosten
local function bauTor(parent: Instance)
	local m = modell("Tor", parent)
	local hoch = -math.huge
	for _, x in TOR_X do
		hoch = math.max(hoch, boden(x, TOR_Z))
	end
	for _, x in TOR_X do
		local unten = boden(x, TOR_Z) - 0.3
		local oben = hoch + 7
		zylinder(
			Vector3.new(x, (unten + oben) / 2, TOR_Z),
			oben - unten,
			1,
			{ Name = "Pfosten", Color = FARBE.Rinde, Material = Enum.Material.Wood },
			m
		)
	end
	local mitte = (TOR_X[1] + TOR_X[2]) / 2
	teil({
		Name = "Querbalken",
		Size = Vector3.new(9.5, 1, 1),
		CFrame = CFrame.new(mitte, hoch + 6.5, TOR_Z),
		Color = FARBE.Holz,
		Material = Enum.Material.Wood,
	}, m)
	local schild = deko({
		Name = "Schild",
		Size = Vector3.new(6, 1.4, 0.2),
		CFrame = CFrame.new(mitte, hoch + 7.7, TOR_Z),
		Color = FARBE.Schild,
		Material = Enum.Material.Wood,
	}, m)
	schrift(schild, "Holzfäller-Lager", FARBE.Schrift, Enum.NormalId.Front)
	schrift(schild, "Holzfäller-Lager", FARBE.Schrift, Enum.NormalId.Back)
	laterne(Vector3.new(TOR_X[2] + 0.5, hoch + 5.6, TOR_Z), Vector3.xAxis, m, 22)
end

-- Weg vom Tor zum Lagerplatz: flache Holzscheiben alle 4 Studs, abwechselnd etwas zur Seite
local function bauWeg(parent: Instance)
	local m = modell("Weg", parent)
	local mitteX = (WEG.x0 + WEG.x1) / 2
	for k = 0, 10 do
		local x = mitteX + (if k % 2 == 0 then 0.6 else -0.6)
		local z = WEG.z1 - 2 - k * 4
		zylinder(
			Vector3.new(x, boden(x, z) + 0.06, z),
			0.2,
			2.6,
			{ Name = "Holzscheibe", Color = FARBE.HolzHell, Material = Enum.Material.Wood, CanCollide = false },
			m
		)
	end
end

-- Wand-Stück als Block von (x0, y0, z0) bis (x1, y1, z1)
local function block(name: string, a: Vector3, b: Vector3, props, parent: Instance): BasePart
	props.Name = name
	props.Size = Vector3.new(math.abs(b.X - a.X), math.abs(b.Y - a.Y), math.abs(b.Z - a.Z))
	props.CFrame = CFrame.new((a + b) / 2)
	return teil(props, parent)
end

-- Hütte: Boden auf Fundament-Balken, vier Wände mit Tür (zum Lagerplatz, +Z) und zwei Fenstern,
-- Satteldach, Vordach auf zwei Pfosten, darunter Bank und Sägebock. Axtbrett, Brennholz, Laterne, Schild.
local function bauHuette(parent: Instance)
	local m = modell("Huette", parent)
	local H = HUETTE
	local tief, hoch = bodenSpanne(H.x0, H.z0, H.x1, H.vordach)
	local yU = hoch + 0.3 -- Unterkante des Bodens
	local yF = yU + 0.3 -- Oberkante des Bodens
	local wandH = 8.5
	local yW = yF + wandH -- Oberkante der Wände
	local mx, mz = (H.x0 + H.x1) / 2, (H.z0 + H.z1) / 2
	local D = 0.4 -- Wanddicke
	local wand = { Color = FARBE.Wand, Material = Enum.Material.WoodPlanks }

	-- Fundament und Boden
	for _, z in { H.z0 + 0.5, mz - 1.5, mz + 1.5, H.z1 - 0.5 } do
		block(
			"Fundament",
			Vector3.new(H.x0, tief - 0.3, z - 0.3),
			Vector3.new(H.x1, yU, z + 0.3),
			{ Color = FARBE.RindeDunkel, Material = Enum.Material.Wood },
			m
		)
	end
	block(
		"Boden",
		Vector3.new(H.x0, yU, H.z0),
		Vector3.new(H.x1, yF, H.z1),
		{ Color = FARBE.Planke, Material = Enum.Material.WoodPlanks },
		m
	)

	-- Rückwand und Vorderwand mit breiter Tür (x -443 … -437, 7 hoch): man geht bequem hinein zur Werkbank
	local tuerX0, tuerX1, tuerH = -443, -437, 7
	block("Rueckwand", Vector3.new(H.x0, yF, H.z0), Vector3.new(H.x1, yW, H.z0 + D), table.clone(wand), m)
	block("Vorderwand", Vector3.new(H.x0, yF, H.z1 - D), Vector3.new(tuerX0, yW, H.z1), table.clone(wand), m)
	block("Vorderwand", Vector3.new(tuerX1, yF, H.z1 - D), Vector3.new(H.x1, yW, H.z1), table.clone(wand), m)
	block("Tuersturz", Vector3.new(tuerX0, yF + tuerH, H.z1 - D), Vector3.new(tuerX1, yW, H.z1), table.clone(wand), m)

	-- Seitenwände mit je einem Fenster in der Mitte
	local fz0, fz1, fy0, fy1 = mz - 0.9, mz + 0.9, yF + 2.6, yF + 4.2
	for _, x in { H.x0, H.x1 - D } do
		local x1 = x + D
		local za, zb = H.z0 + D, H.z1 - D
		block("Seitenwand", Vector3.new(x, yF, za), Vector3.new(x1, yW, fz0), table.clone(wand), m)
		block("Seitenwand", Vector3.new(x, yF, fz1), Vector3.new(x1, yW, zb), table.clone(wand), m)
		block("Seitenwand", Vector3.new(x, yF, fz0), Vector3.new(x1, fy0, fz1), table.clone(wand), m)
		block("Seitenwand", Vector3.new(x, fy1, fz0), Vector3.new(x1, yW, fz1), table.clone(wand), m)
		local scheibe = block(
			"Fenster",
			Vector3.new(x + 0.12, fy0, fz0),
			Vector3.new(x1 - 0.12, fy1, fz1),
			{ Color = FARBE.Fenster, Material = Enum.Material.Glass, Transparency = 0.3 },
			m
		)
		fensterLicht(scheibe)
	end

	-- Satteldach (First entlang X), Giebel aus Keilen
	local neigung = math.rad(30)
	local halb = (H.z1 - H.z0) / 2
	local firstH = halb * math.tan(neigung)
	local yR = yW + firstH
	local breite = (halb + 0.5) / math.cos(neigung)
	local dach = { Color = FARBE.Dach, Material = Enum.Material.WoodPlanks }
	for _, seite in { -1, 1 } do
		local props = table.clone(dach)
		props.Name = "Dach"
		props.Size = Vector3.new(H.x1 - H.x0 + 1, 0.3, breite)
		local dz = (halb + 0.5) / 2
		props.CFrame = CFrame.new(mx, yR - dz * math.tan(neigung) + 0.17, mz + seite * dz)
			* CFrame.Angles(seite * neigung, 0, 0)
		teil(props, m)
		for _, x in { H.x0 + D / 2, H.x1 - D / 2 } do
			-- Keil: hohe Seite am First (lokal +Z), Schräge nach außen
			local cf = CFrame.new(x, yW + firstH / 2, mz + seite * halb / 2)
			if seite > 0 then
				cf *= CFrame.Angles(0, math.pi, 0)
			end
			local giebel = table.clone(wand)
			giebel.Name = "Giebel"
			giebel.Size = Vector3.new(D, firstH, halb)
			giebel.CFrame = cf
			teil(giebel, m, "WedgePart")
		end
	end
	teil({
		Name = "First",
		Size = Vector3.new(H.x1 - H.x0 + 1, 0.4, 0.5),
		CFrame = CFrame.new(mx, yR + 0.3, mz),
		Color = FARBE.DachDunkel,
		Material = Enum.Material.Wood,
	}, m)

	-- Vordach auf zwei Pfosten
	local yV = yF + 7.9
	teil({
		Name = "Vordach",
		Size = Vector3.new(H.x1 - H.x0, 0.3, H.vordach - H.z1),
		CFrame = CFrame.new(mx, yV, (H.z1 + H.vordach) / 2),
		Color = FARBE.DachDunkel,
		Material = Enum.Material.WoodPlanks,
	}, m)
	for _, x in { H.x0 + 0.4, H.x1 - 0.4 } do
		local z = -620.8
		local unten = boden(x, z) - 0.2
		local oben = yV - 0.15
		zylinder(
			Vector3.new(x, (unten + oben) / 2, z),
			oben - unten,
			0.4,
			{ Name = "Pfosten", Color = FARBE.Holz, Material = Enum.Material.Wood },
			m
		)
	end
	local schild = deko({
		Name = "Schild",
		Size = Vector3.new(5, 1.1, 0.15),
		CFrame = CFrame.new(mx, yV + 0.7, H.vordach - 0.15),
		Color = FARBE.Schild,
		Material = Enum.Material.Wood,
	}, m)
	schrift(schild, "Holzfäller", FARBE.Schrift, Enum.NormalId.Back)
	schrift(schild, "Holzfäller", FARBE.Schrift, Enum.NormalId.Front)

	-- Laterne neben der Tür
	local lampe = deko({
		Name = "Laterne",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.6, 0.6, 0.6),
		CFrame = CFrame.new(-436.2, yF + 5.4, H.z1 + 0.35),
		Color = FARBE.Lampe,
	}, m)
	nachtlicht(lampe, 20)
	deko({
		Name = "Halter",
		Size = Vector3.new(0.15, 0.15, 0.4),
		CFrame = CFrame.new(-436.2, yF + 5.75, H.z1 + 0.2),
		Color = FARBE.Metall,
	}, m)
	return yF
end

-- Kleinkram an der Hütte: Bank und Sägebock unter dem Vordach, Axtbrett an der Vorderwand,
-- Brennholz an der Westwand
local function bauHuettenKram(parent: Instance, yF: number)
	local m = modell("Huettenkram", parent)
	local H = HUETTE
	local holz = { Color = FARBE.Holz, Material = Enum.Material.Wood }

	-- Bank (x -448 … -445, z -622,6 … -621,6), links neben der Tür
	local gb = boden(-446.5, -622.1)
	block("Bank", Vector3.new(-448, gb + 0.95, -622.6), Vector3.new(-445, gb + 1.25, -621.6), table.clone(holz), m)
	for _, x in { -447.6, -445.4 } do
		local bein = table.clone(holz)
		bein.Name = "Bankbein"
		bein.Size = Vector3.new(0.3, 1.15, 0.8)
		bein.CFrame = CFrame.new(x, gb + 0.38, -622.1)
		deko(bein, m)
	end

	-- Sägebock (x -434,2 … -431,8, z -622,6 … -621,4), rechts neben der Tür: zwei gekreuzte Beinpaare
	local gs = boden(-433, -622)
	for _, x in { -433.8, -432.2 } do
		for _, seite in { -1, 1 } do
			local bein = table.clone(holz)
			bein.Name = "Saegebock"
			bein.Size = Vector3.new(0.25, 1.7, 0.25)
			bein.CFrame = CFrame.new(x, gs + 0.75, -622) * CFrame.Angles(seite * math.rad(22), 0, 0)
			deko(bein, m)
		end
	end

	-- Axtbrett mit drei Deko-Äxten über der Bank
	local zw = H.z1 + 0.08
	deko({
		Name = "Axtbrett",
		Size = Vector3.new(3, 1.4, 0.15),
		CFrame = CFrame.new(-446.5, yF + 3.6, zw),
		Color = FARBE.Planke,
		Material = Enum.Material.Wood,
	}, m)
	-- Drei kleine Äxte (Maßstab 0,45, gleiche Form wie die Job-Axt), Stiel nach unten hängend,
	-- Schneide nach +X, flach am Brett. Axt.baue geht an teil() vorbei, darum hier selbst zählen.
	local Axt = axtModul()
	for _, x in { -447.65, -446.65, -445.65 } do
		local dekoAxt = Axt.baue(0.45, true, CFrame.new(x, yF + 2.95, zw + 0.2))
		dekoAxt.Parent = m
		bau.teile += Axt.TEILE_ZAHL
	end

	-- Brennholz an der Westwand: 2 + 2 + 1 Scheite entlang der Wand (Z)
	local gw = boden(H.x0 - 0.6, -628)
	local lagen = { { -0.35, 0.3 }, { -0.95, 0.3 }, { -0.35, 0.82 }, { -0.95, 0.82 }, { -0.65, 1.34 } }
	for _, l in lagen do
		rolle(
			Vector3.new(H.x0 + l[1], gw + l[2], -628),
			3,
			0.6,
			90,
			{ Name = "Brennholz", Color = FARBE.Rinde, Material = Enum.Material.Wood, CanCollide = false },
			m
		)
	end
end

-- Axt-Werkbank in der Hütte an der Rückwand: Tisch mit Schleifstein, Feile und Schild, eine kleine Lampe.
-- Die Tischplatte trägt den Tag WerkzeugBank (Werkzeuge.luau macht daraus den Prompt "Axt verbessern").
local function bauWerkbank(parent: Instance, yF: number)
	local m = modell("Werkbank", parent)
	local H = HUETTE
	local zr = H.z0 + 0.4 -- Innenseite der Rückwand
	local holz = { Color = FARBE.Holz, Material = Enum.Material.Wood }
	-- Tischplatte (x -442,2 … -437,8, 1,4 tief), Oberkante 1,6 über dem Hüttenboden
	local platte = block(
		"Werkbank",
		Vector3.new(-442.2, yF + 1.3, zr),
		Vector3.new(-437.8, yF + 1.6, zr + 1.4),
		{ Color = FARBE.Planke, Material = Enum.Material.WoodPlanks },
		m
	)
	for _, x in { -442, -438 } do
		for _, z in { zr + 0.2, zr + 1.2 } do
			local bein = table.clone(holz)
			bein.Name = "Tischbein"
			bein.Size = Vector3.new(0.3, 1.3, 0.3)
			bein.CFrame = CFrame.new(x, yF + 0.65, z)
			teil(bein, m)
		end
	end
	-- Schleifstein: graues Rad auf einem Holzbock, Achse entlang Z
	local mitte = Vector3.new(-441.4, yF + 2.45, zr + 0.7)
	teil({
		Name = "Schleifstein",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.35, 1.5, 1.5),
		CFrame = CFrame.new(mitte) * CFrame.Angles(0, math.rad(90), 0),
		Color = FARBE.MetallHell:Lerp(FARBE.Metall, 0.5),
		Material = Enum.Material.Slate,
		CanCollide = false,
	}, m)
	deko({
		Name = "Schleifbock",
		Size = Vector3.new(0.8, 0.9, 0.9),
		CFrame = CFrame.new(-441.4, yF + 2.05, zr + 0.7),
		Color = FARBE.RindeDunkel,
		Material = Enum.Material.Wood,
	}, m)
	deko({
		Name = "Kurbel",
		Size = Vector3.new(0.12, 0.7, 0.12),
		CFrame = CFrame.new(-441.4, yF + 2.45, zr + 1.0) * CFrame.Angles(0, 0, math.rad(30)),
		Color = FARBE.Metall,
		Material = Enum.Material.Metal,
	}, m)
	-- Feile und eine kleine Deko-Axt auf dem Tisch
	deko({
		Name = "Feile",
		Size = Vector3.new(1.2, 0.08, 0.18),
		CFrame = CFrame.new(-439.4, yF + 1.65, zr + 1.0) * CFrame.Angles(0, math.rad(20), 0),
		Color = FARBE.Metall,
		Material = Enum.Material.Metal,
	}, m)
	-- Deko-Axt flach auf dem Tisch: Stiel nach Osten, Schneide zur Tür (Kopf-Dicke zeigt nach oben)
	local Axt = axtModul()
	local lage = Axt.lage(Vector3.new(-440, yF + 1.75, zr + 0.4), Vector3.new(0, 0, 1), Vector3.new(1, 0, 0))
	local dekoAxt = Axt.baue(0.6, true, lage)
	dekoAxt.Parent = m
	bau.teile += Axt.TEILE_ZAHL
	-- Schild an der Rückwand über dem Tisch
	local schild = deko({
		Name = "Schild",
		Size = Vector3.new(3.6, 0.9, 0.12),
		CFrame = CFrame.new(-440, yF + 3.6, zr + 0.07),
		Color = FARBE.Schild,
		Material = Enum.Material.Wood,
	}, m)
	schrift(schild, "Axt verbessern", FARBE.Schrift, Enum.NormalId.Back)
	-- Kleine Lampe über dem Tisch (immer an: drinnen ist es dunkel)
	local lampe = deko({
		Name = "Werkbanklampe",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.5, 0.5, 0.5),
		CFrame = CFrame.new(-438.2, yF + 4.6, zr + 0.5),
		Color = FARBE.Lampe,
		Material = Enum.Material.Neon,
	}, m)
	local licht = Instance.new("PointLight")
	licht.Range = 10
	licht.Brightness = 0.8
	licht.Color = Color3.fromRGB(255, 214, 150)
	licht.Shadows = false
	licht.Parent = lampe
	bau.lichter += 1
	platte:SetAttribute("Werkzeug", "Axt")
	markiere(platte, "WerkzeugBank")
end

-- Hackklotz mit Axt (Tag HolzAxtStelle): hier nimmt man die Axt und hängt sie zurück
local function bauHackklotz(parent: Instance): BasePart
	local m = modell("Hackklotz", parent)
	local x, z = AXTSTELLE.x, AXTSTELLE.z
	local tief, hoch = bodenSpanne(x - 1, z - 1, x + 1, z + 1)
	local oben = hoch + 1.6
	local klotz = zylinder(
		Vector3.new(x, (tief - 0.1 + oben) / 2, z),
		oben - tief + 0.1,
		2.2,
		{ Name = "Hackklotz", Color = FARBE.Rinde, Material = Enum.Material.Wood },
		m
	)
	zylinder(
		Vector3.new(x, oben + 0.02, z),
		0.06,
		2,
		{ Name = "Schnittflaeche", Color = FARBE.HolzHell, Material = Enum.Material.Wood, CanCollide = false },
		m
	)
	-- Deko-Axt: die Schneide steckt 0,2 tief im Klotz, der Stiel steigt 35° nach +X (immer sichtbar)
	local Axt = axtModul()
	local w = math.rad(35)
	local schneide = Vector3.new(math.sin(w), -math.cos(w), 0)
	local lage = Axt.lage(Vector3.zero, schneide, Vector3.new(-math.cos(w), -math.sin(w), 0))
	local ziel = Vector3.new(x - 0.1, oben - 0.2, z) -- hier soll die Mitte der Schneide sitzen
	lage = lage + (ziel - lage * Axt.SCHNEIDE_MITTE)
	Axt.baue(1, true, lage).Parent = m
	bau.teile += Axt.TEILE_ZAHL
	markiere(klotz, "HolzAxtStelle")
	return klotz
end

-- Holzplatz: zwei Unterleger quer zu den Stämmen, vier Haltepfähle, Schild, Laterne.
-- Platz für die Pyramide aus 15 Stämmen (HolzJob: 5 unten, 4, 3, 2, 1 oben; Stamm-Mitten unten bei z 0,
-- ±1,6 und ±3,2).
-- Das unsichtbare Teil "Ablage" trägt den Tag HolzAblage; Attribut Auflage = Oberkante der Unterleger
-- (dort legt HolzJob.luau die abgeladenen Stämme hin).
local function bauHolzplatz(parent: Instance): BasePart
	local m = modell("Holzplatz", parent)
	local P = HOLZPLATZ
	local mx, mz = ABLAGE.x, ABLAGE.z
	local tief, hoch = bodenSpanne(P.x0, P.z0, P.x1, P.z1)
	local auflage = hoch + 0.95
	for _, x in { mx - 3, mx + 3 } do
		rolle(
			Vector3.new(x, auflage - 0.5, mz),
			9.6,
			1,
			90,
			{ Name = "Unterleger", Color = FARBE.RindeDunkel, Material = Enum.Material.Wood, CanCollide = false },
			m
		)
	end
	for _, x in { mx - 4.2, mx + 4.2 } do
		-- außen an den Stämmen (Rand bei ±3,95), 0,25 Luft, ganz innerhalb der Grundfläche (±5)
		for _, z in { mz - 4.45, mz + 4.45 } do
			local unten = boden(x, z) - 0.2
			zylinder(
				Vector3.new(x, unten + 1.5, z),
				3,
				0.5,
				{ Name = "Haltepfahl", Color = FARBE.Holz, Material = Enum.Material.Wood },
				m
			)
		end
	end
	-- Schild an einem Pfosten an der Ostseite (zum Lagerplatz)
	local sx, sz = P.x1 + 0.8, P.z0 + 0.4
	local gs = boden(sx, sz)
	zylinder(
		Vector3.new(sx, gs + 1.2, sz),
		2.8,
		0.3,
		{ Name = "Schildpfosten", Color = FARBE.Holz, Material = Enum.Material.Wood },
		m
	)
	local schild = deko({
		Name = "Schild",
		Size = Vector3.new(3.2, 1, 0.15),
		CFrame = CFrame.new(sx + 0.12, gs + 2.4, sz) * CFrame.Angles(0, -math.pi / 2, 0),
		Color = FARBE.Schild,
		Material = Enum.Material.Wood,
	}, m)
	schrift(schild, "Holzplatz", FARBE.Schrift, Enum.NormalId.Front)
	schrift(schild, "Holzplatz", FARBE.Schrift, Enum.NormalId.Back)
	-- Laterne an der Nordost-Ecke
	local lx, lz = P.x1 + 0.8, P.z1 - 0.5
	local gl = boden(lx, lz)
	zylinder(
		Vector3.new(lx, gl + 2.6, lz),
		5.8,
		0.4,
		{ Name = "Laternenpfahl", Color = FARBE.Holz, Material = Enum.Material.Wood },
		m
	)
	laterne(Vector3.new(lx, gl + 5.2, lz), Vector3.new(-1, 0, 0), m, 24)

	local ablage = deko({
		Name = "Ablage",
		Size = Vector3.new(10, 3, 10),
		CFrame = CFrame.new(mx, tief + 1.5, mz),
		Transparency = 1,
		CastShadow = false,
	}, m)
	ablage:SetAttribute("Auflage", auflage)
	markiere(ablage, "HolzAblage")
	return ablage
end

-- Zwei Deko-Stümpfe westlich vom Holzplatz
local function bauStuempfe(parent: Instance)
	local m = modell("Stuempfe", parent)
	for _, p in { { -463.5, -595.5 }, { -463.5, -600.5 } } do
		local g = boden(p[1], p[2])
		zylinder(
			Vector3.new(p[1], g + 0.3, p[2]),
			1.0,
			1.6,
			{ Name = "Stumpf", Color = FARBE.Rinde, Material = Enum.Material.Wood },
			m
		)
		zylinder(
			Vector3.new(p[1], g + 0.82, p[2]),
			0.06,
			1.4,
			{ Name = "Schnittflaeche", Color = FARBE.HolzHell, Material = Enum.Material.Wood, CanCollide = false },
			m
		)
	end
end

-- Unsichtbare Marker der 17 Baumplätze (Tag HolzBaumplatz). Attribute: Nr, Basis (Vector3 am Boden),
-- Fallwinkel (Grad als Text, z. B. "15,285,300,315"). Die Bäume selbst baut HolzJob.luau.
local function bauBaumplaetze(plan, parent: Instance)
	local f = Instance.new("Folder")
	f.Name = "Baumplaetze"
	f.Parent = parent
	for _, b in plan.baeume do
		local marker = deko({
			Name = "HolzBaumplatz",
			Size = Vector3.new(1, 1, 1),
			CFrame = CFrame.new(b.basis + Vector3.new(0, 0.5, 0)),
			Transparency = 1,
			CastShadow = false,
		}, f)
		marker:SetAttribute("Nr", b.nr)
		marker:SetAttribute("Basis", b.basis)
		marker:SetAttribute("Fallwinkel", table.concat(b.winkel, ","))
		markiere(marker, "HolzBaumplatz")
	end
end

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------

function Holzlager.bauen(ordner: Instance)
	bau = { teile = 0, lichter = 0, hindernisse = {} }
	local leer = { Briefkaesten = {}, Parkplaetze = {}, Wegpunkte = {}, Hindernisse = {}, Pflaster = {} }
	local ok, plan = pcall(Holzlager.plan)
	if not ok then
		warn("[Holzlager] Plan fehlgeschlagen: " .. tostring(plan))
		return leer
	end

	-- Ein Modell mit Standard-Streaming (nicht Atomic: es ist groß und bewegt sich nicht)
	local lager = modell("Holzlager", ordner)
	sicher("Tor", function()
		bauTor(lager)
	end)
	sicher("Weg", function()
		bauWeg(lager)
	end)
	sicher("Hütte", function()
		local yF = bauHuette(lager)
		bauHuettenKram(lager, yF)
		bauWerkbank(lager, yF)
	end)
	sicher("Holzplatz", function()
		bauHolzplatz(lager)
	end)
	sicher("Stümpfe", function()
		bauStuempfe(lager)
	end)
	-- Hackklotz und Baumplätze zuletzt: Sobald ihre Tags erscheinen, legt HolzJob.luau los
	sicher("Baumplätze", function()
		bauBaumplaetze(plan, lager)
	end)
	sicher("Hackklotz", function()
		bauHackklotz(lager)
	end)
	-- Wegmündung zwischen Fahrbahnrand und Zugang (außerhalb der Bauflächen) frei von Natur halten
	hindernis(-440, -544, 4)

	print(string.format("[Holzlager] %d Teile, %d Lichter, %d Baumplätze", bau.teile, bau.lichter, #plan.baeume))
	return {
		Briefkaesten = {},
		Parkplaetze = {},
		Wegpunkte = {}, -- keine Bewohner
		Hindernisse = bau.hindernisse,
		Pflaster = {
			table.clone(WEG),
			table.clone(LAGERPLATZ),
			table.clone(HOLZPLATZ),
		},
		Teile = bau.teile,
		Lichter = bau.lichter,
	}
end

return Holzlager
