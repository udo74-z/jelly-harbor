-- Puddingvulkan: Gipfel-Ausbau des Vulkans (Zone X4).
--
-- Was hier entsteht (das Gelände selbst macht Gelaende.luau, die Straße Strassen.luau):
--   * Parkplatz mit Wendeplatz am Ende der Vulkanstraße (auf einer Stein-Bastion)
--   * Gipfeltreppe: geschwungene Steintreppe mit Podesten, Geländer und Laternen bis zum Kraterrand
--   * Aussichtsplattform auf dem Kraterrand mit Geländer, Fernrohr, Bank, Gipfelschild und Gipfelhütte
--   * Gelee-See im Krater (rosa, durchsichtig, leuchtet nachts, blubbert)
--   * Sahne-Rand mit Kirsche, Karamell-Tropfen und Dampfschwaden am Hang
--   * Rastplatz mit Picknicktisch und Infotafel am Fuß des Vulkans
--   * Gleitschirm-Start: Holzrampe von der Aussichtsplattform nach außen, mit Torbogen, Windsack und
--     Schirm-Gestell (fliegen lässt Gleitschirm.luau, Tag "Gleitschirmstart")
--
-- Die Treppe wird beim Bauen aus dem Gelände (Weltkarte.hoehe) berechnet: Jede Stufe liegt so,
-- dass der Hang darunter mindestens KLAR Studs tiefer ist. So schneidet nie Gelände durch die Treppe.
--
-- API: Puddingvulkan.bauen(ordner: Folder) -> ZonenErgebnis
--      Puddingvulkan.plan() -> berechnete Lage von Parkplatz, Treppe und Plattform (für Tests)

local Puddingvulkan = {}

----------------------------------------------------------------------
-- Dienste und Daten
----------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)

local V = Weltkarte.Vulkan
local OBEN = Vector3.yAxis
local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- dreht die Zylinder-Achse (X) nach oben

-- Maße der Treppe und Plattform
local TREPPE_BREITE = 5 -- Breite der Stufen
local TRITT = 2.2 -- Tiefe einer Stufe (waagrecht)
local STUFEN = 40 -- Anzahl der Stufen vom Parkplatz bis zur Plattform
local PODEST_ALLE = 10 -- nach so vielen Stufen kommt ein flaches Podest
local PODEST_LAENGE = 4
local KLAR = 0.75 -- so viel liegt das Gelände mindestens unter einer Trittfläche
local MAX_DR = 0.9 -- so viel darf sich der Abstand zur Kratermitte pro Stufe ändern
local PLATTFORM_RADIUS = 11
local PLATTFORM_MITTE_R = 93 -- Abstand der Plattform-Mitte zur Kratermitte (Kraterrand: 92)
local PLATTFORM_UEBER_RAND = 1.45 -- Plattform-Oberkante über der höchsten Stelle des Rands

-- Gleitschirm-Startrampe: zeigt von der Plattform nach außen, um RAMPE_WINKEL zur Seite der Gipfelhütte
-- gedreht (dort ist zwischen Bank und Hütte Platz, und die Richtung zeigt grob zur Stadt)
local RAMPE_WINKEL = 35 -- Grad zwischen "gerade nach außen" und der Rampe
local RAMPE_LAENGE = 12 -- ab dem Plattform-Rand
local RAMPE_BREITE = 6
local RAMPE_ABFALL = 1.2 -- so viel tiefer liegt die Startkante als die Plattform

-- Parkplatz im Rahmen des Straßenendes: a = vorwärts (Fahrtrichtung), b = nach außen (talwärts).
-- Groß genug für mehrere Autos und zum Wenden: innen eine breite Fahrfläche neben der Straße, außen an der
-- Brüstung eine Reihe Parkbuchten (auch für Kombis), dazwischen Platz zum Rangieren.
local PARK_A0, PARK_A1 = -14, 26
local PARK_B0, PARK_B1 = 0.5, 27
local PARK_BUCHT_TIEFE = 13 -- Parkbuchten an der Brüstung, so tief (Kombi 12 Studs)
local PARK_BUCHT_BREITE = 7
local PARK_UEBER_STRASSE = 0.05 -- Oberkante knapp über der Fahrbahn (kein Flackern)

----------------------------------------------------------------------
-- Farben
----------------------------------------------------------------------

local FARBE = {
	Asphalt = Color3.fromRGB(104, 108, 122),
	Linie = Color3.fromRGB(245, 245, 245),
	Bastion = Color3.fromRGB(214, 188, 160), -- warmer Karamell-Stein
	BastionDunkel = Color3.fromRGB(184, 154, 128),
	Stufe = Color3.fromRGB(222, 196, 168),
	Tritt = Color3.fromRGB(255, 240, 214), -- cremefarbene Trittbretter
	Holz = Color3.fromRGB(176, 124, 84),
	HolzHell = Color3.fromRGB(224, 184, 138),
	Gelaender = Color3.fromRGB(255, 182, 206), -- Pastellrosa
	GelaenderHand = Color3.fromRGB(255, 244, 232),
	Metall = Color3.fromRGB(120, 128, 150),
	Lampe = Color3.fromRGB(255, 236, 180),
	Creme = Color3.fromRGB(255, 248, 236),
	SchildBlau = Color3.fromRGB(64, 92, 150),
	Rosa = Color3.fromRGB(255, 170, 200),
	Gelee = Color3.fromRGB(255, 128, 184),
	GeleeTief = Color3.fromRGB(240, 90, 160),
	GeleeHell = Color3.fromRGB(255, 196, 222),
	Sahne = Color3.fromRGB(255, 250, 242),
	Kirsche = Color3.fromRGB(222, 40, 70),
	Stiel = Color3.fromRGB(110, 150, 70),
	Blatt = Color3.fromRGB(120, 190, 100),
	Karamell = Color3.fromRGB(196, 118, 52),
	KaramellHell = Color3.fromRGB(226, 160, 90),
	Huette = Color3.fromRGB(181, 234, 215), -- Mint
	Dach = Color3.fromRGB(214, 96, 86),
	Fenster = Color3.fromRGB(190, 226, 255),
	Weiss = Color3.fromRGB(255, 255, 255),
	Kies = Color3.fromRGB(226, 214, 196),
	Tisch = Color3.fromRGB(196, 142, 96),
	Mint = Color3.fromRGB(181, 234, 215),
	Flieder = Color3.fromRGB(199, 206, 234),
}

----------------------------------------------------------------------
-- Bau-Helfer
----------------------------------------------------------------------

-- Zustand eines Bau-Durchgangs (wird in bauen() neu angelegt)
local bau = {
	teile = 0,
	lichter = 0,
	wegpunkte = {} :: { Vector3 },
	hindernisse = {} :: { { x: number, z: number, r: number } },
	parkplaetze = {} :: { { cf: CFrame, art: string? } },
	-- Flächen, unter denen das Gelände kein hohes Gras haben soll (Gelaende.pflasterHinzufuegen)
	pflaster = {} :: { { x0: number, x1: number, z0: number, z1: number } },
}

-- Führt eine Bau-Funktion aus. Ein Fehler wird gemeldet, der Rest wird trotzdem gebaut.
local function sicher(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[Puddingvulkan] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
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

-- Zylinder (oder Stab) von Punkt a nach Punkt b
local function stab(a: Vector3, b: Vector3, durchmesser: number, props, parent: Instance): BasePart?
	local d = b - a
	local laenge = d.Magnitude
	if laenge < 0.05 then
		return nil
	end
	local x = d / laenge
	local hilf = if math.abs(x.Y) > 0.95 then Vector3.xAxis else OBEN
	local z = x:Cross(hilf).Unit
	local y = z:Cross(x).Unit
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(laenge, durchmesser, durchmesser)
	props.CFrame = CFrame.fromMatrix((a + b) / 2, x, y, z)
	return teil(props, parent)
end

local function kugel(pos: Vector3, durchmesser: number, props, parent: Instance): BasePart
	props.Shape = Enum.PartType.Ball
	props.Size = Vector3.new(durchmesser, durchmesser, durchmesser)
	props.CFrame = CFrame.new(pos)
	return teil(props, parent)
end

-- Ellipsoid: Block mit Kugel-Mesh (füllt genau die Teilgröße aus). Immer ohne Kollision.
local function ellipsoid(cf: CFrame, groesse: Vector3, props, parent: Instance): BasePart
	props.Size = groesse
	props.CFrame = cf
	local p = deko(props, parent)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

local function modell(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function ordnerNeu(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- Lampenkopf, der nachts leuchtet. Licht nur, wenn reichweite angegeben (Budget: 3 im Modul).
local function nachtlicht(p: BasePart, reichweite: number?, farbe: Color3?, helligkeit: number?)
	markiere(p, "Nachtlicht")
	if reichweite and bau.lichter < 3 then
		local licht = Instance.new("PointLight")
		licht.Range = math.min(reichweite, 40)
		licht.Brightness = helligkeit or 1.2
		licht.Color = farbe or Color3.fromRGB(255, 214, 150)
		licht.Shadows = false
		licht.Enabled = false -- tagsüber aus, die Atmosphäre schaltet es ein
		licht.Parent = p
		bau.lichter += 1
	end
end

local function fensterLicht(p: BasePart)
	p:SetAttribute("TagFarbe", p.Color)
	markiere(p, "Fensterlicht")
end

-- Schrift auf einer Seite eines Teils (Standard: Vorderseite = lokales -Z)
local function schrift(p: BasePart, text: string, farbe: Color3, seite: Enum.NormalId?, schriftart: Enum.Font?)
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
	label.Font = schriftart or Enum.Font.FredokaOne
	label.TextColor3 = farbe
	label.Parent = gui
	gui.Parent = p
	return gui
end

-- Partikel-Quelle (unsichtbares Teil mit ParticleEmitter)
local function partikelQuelle(cf: CFrame, groesse: Vector3, parent: Instance, einstellen: (ParticleEmitter) -> ())
	local q = deko({
		Name = "Partikelquelle",
		Size = groesse,
		CFrame = cf,
		Transparency = 1,
		CastShadow = false,
	}, parent)
	local e = Instance.new("ParticleEmitter")
	local ok, fehler = pcall(einstellen, e)
	if not ok then
		warn("[Puddingvulkan] Partikel: " .. tostring(fehler))
	end
	e.Parent = q
	return q, e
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

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- waagrecht quer zu einer Richtung (90 Grad gedreht)
local function quer(richtung: Vector3): Vector3
	return Vector3.new(-richtung.Z, 0, richtung.X)
end

-- Punkt auf dem Kreis um die Kratermitte (Winkel im Bogenmaß, wie atan2(z, x))
local function umKrater(winkel: number, r: number, y: number?): Vector3
	return Vector3.new(V.x + math.cos(winkel) * r, y or 0, V.z + math.sin(winkel) * r)
end

local function kraterAbstand(x: number, z: number): number
	return math.sqrt((x - V.x) ^ 2 + (z - V.z) ^ 2)
end

-- Höchster und tiefster Boden unter einem gedrehten Rechteck (Mitte, Richtung, Länge, Breite)
local function bodenSpanne(mitte: Vector3, richtung: Vector3, laenge: number, breite: number, raster: number?)
	local q = Vector3.new(-richtung.Z, 0, richtung.X)
	local n = math.max(1, math.ceil(laenge / (raster or 1.5)))
	local m = math.max(1, math.ceil(breite / (raster or 1.5)))
	local hoch, tief = -math.huge, math.huge
	for i = 0, n do
		for k = 0, m do
			local p = mitte + richtung * ((i / n - 0.5) * laenge) + q * ((k / m - 0.5) * breite)
			local h = boden(p.X, p.Z)
			hoch = math.max(hoch, h)
			tief = math.min(tief, h)
		end
	end
	return hoch, tief
end

-- Höchster/tiefster Boden unter einem Kreis
local function bodenSpanneKreis(x: number, z: number, r: number)
	local hoch, tief = boden(x, z), boden(x, z)
	for ring = 1, 3 do
		local rr = r * ring / 3
		local n = 6 * ring
		for i = 1, n do
			local w = i / n * math.pi * 2
			local h = boden(x + math.cos(w) * rr, z + math.sin(w) * rr)
			hoch = math.max(hoch, h)
			tief = math.min(tief, h)
		end
	end
	return hoch, tief
end

----------------------------------------------------------------------
-- Plan: Parkplatz, Treppe, Plattform (reine Rechnung, keine Instanzen)
----------------------------------------------------------------------

export type Tritt = {
	mitte: Vector3, -- Mitte der Trittfläche (Y = Oberkante)
	richtung: Vector3, -- waagrechte Laufrichtung (Einheitsvektor)
	laenge: number, -- Länge in Laufrichtung
	oben: number, -- Oberkante
	podest: boolean,
	bodenTief: number, -- tiefster Boden unter dem Tritt
	bodenHoch: number, -- höchster Boden unter dem Tritt
}

local planCache = nil

-- Rechnet alles aus, was zueinander passen muss. Ergebnis wird zwischengespeichert.
function Puddingvulkan.plan()
	if planCache then
		return planCache
	end
	local strasse = Weltkarte.strasse("Vulkanstrasse")
	local ende: Vector3 = V.strassenEnde or (strasse and strasse.punkte[#strasse.punkte])
	assert(ende, "Vulkanstraße hat kein Ende")

	-- Rahmen am Straßenende: T = Fahrtrichtung, R = nach außen (weg vom Krater)
	local T = Vector3.new(1, 0, 0)
	if strasse and #strasse.punkte >= 3 then
		local p = strasse.punkte
		T = flach(p[#p] - p[#p - 2])
		T = if T.Magnitude > 0.01 then T.Unit else Vector3.new(1, 0, 0)
	end
	local radial = flach(ende - Vector3.new(V.x, 0, V.z)).Unit
	local R = Vector3.new(-T.Z, 0, T.X)
	if R:Dot(radial) < 0 then
		R = -R
	end
	local function lokal(a: number, b: number, y: number): Vector3
		return Vector3.new(ende.X, y, ende.Z) + T * a + R * b
	end

	-- Parkplatz
	local parkOben = ende.Y + PARK_UEBER_STRASSE
	local parkMitte = lokal((PARK_A0 + PARK_A1) / 2, (PARK_B0 + PARK_B1) / 2, parkOben)
	local parkLaenge, parkBreite = PARK_A1 - PARK_A0, PARK_B1 - PARK_B0
	local parkHoch, parkTief = bodenSpanne(parkMitte, T, parkLaenge, parkBreite, 1)

	-- Plattform-Höhe: knapp über dem höchsten Punkt des Kraterrands
	local plattformOben = V.hRand + PLATTFORM_UEBER_RAND
	local steigung = (plattformOben - parkOben) / STUFEN

	-- Treppe: beginnt an der Vorderkante des Parkplatzes, innen am Hang
	local startB = PARK_B0 + TREPPE_BREITE / 2 + 0.5
	local knoten = { lokal(PARK_A1, startB, parkOben) } -- Punkte zwischen den Tritten
	local tritte: { Tritt } = {}
	local r = kraterAbstand(knoten[1].X, knoten[1].Z)
	local winkel = math.atan2(knoten[1].Z - V.z, knoten[1].X - V.x)
	-- Drehsinn der Treppe: wie die Straße (vorwärts um den Krater herum)
	local tang = Vector3.new(-math.sin(winkel), 0, math.cos(winkel))
	local sinn = if tang:Dot(T) >= 0 then 1 else -1
	local rStop = PLATTFORM_MITTE_R + PLATTFORM_RADIUS + TREPPE_BREITE / 2 + 0.6

	local function trittPruefen(von: Vector3, nach: Vector3, oben: number)
		local mitte = (von + nach) / 2
		local d = flach(nach - von)
		local laenge = d.Magnitude
		local hoch, tief = bodenSpanne(mitte, d.Unit, laenge, TREPPE_BREITE, 0.75)
		return hoch, tief, mitte, d.Unit, laenge
	end

	-- Baut die Treppe für eine feste Einwärts-Rate delta (Studs pro Stufe) und meldet,
	-- wie viel Luft mindestens zwischen Trittfläche und Hang bleibt.
	local startDr = math.clamp(T:Dot(flach(knoten[1] - Vector3.new(V.x, 0, V.z)).Unit) * TRITT, -MAX_DR, MAX_DR)
	local function pfad(delta: number)
		local kn = { knoten[1] }
		local tr: { Tritt } = {}
		local rr = r
		local ww = winkel
		local oben = parkOben
		local stufe = 0
		local minLuft = math.huge
		local sicherheit = 0
		while stufe < STUFEN and sicherheit < 200 do
			sicherheit += 1
			local istPodest = stufe > 0 and stufe % PODEST_ALLE == 0 and #tr > 0 and not tr[#tr].podest
			local laenge = if istPodest then PODEST_LAENGE else TRITT
			local neuOben = if istPodest then oben else oben + steigung
			-- sanft vom Geradeaus-Start auf die Einwärts-Rate einschwenken, vor rStop sanft auslaufen
			local dr = startDr + (-delta - startDr) * math.min(1, #tr / 4)
			dr = math.max(dr, -(rr - rStop) * 0.3)
			dr *= laenge / TRITT
			if rr + dr < rStop and dr < 0 then
				dr = math.min(0, rStop - rr)
			end
			local rNeu = rr + dr
			local bogen = math.sqrt(math.max(laenge * laenge - dr * dr, 0.01))
			local wNeu = ww + sinn * bogen / ((rr + rNeu) / 2)
			local nach = umKrater(wNeu, rNeu, neuOben)
			local hoch, tief, mitte, richtung, l = trittPruefen(kn[#kn], nach, neuOben)
			minLuft = math.min(minLuft, neuOben - hoch)
			table.insert(tr, {
				mitte = Vector3.new(mitte.X, neuOben, mitte.Z),
				richtung = richtung,
				laenge = l,
				oben = neuOben,
				podest = istPodest,
				bodenTief = tief,
				bodenHoch = hoch,
			})
			table.insert(kn, nach)
			rr, ww, oben = rNeu, wNeu, neuOben
			if not istPodest then
				stufe += 1
			end
		end
		return tr, kn, minLuft, rr, ww
	end

	-- Die steilste Einwärts-Rate wählen, bei der überall genug Luft bleibt
	local gewaehlt = nil
	for k = 0, 16 do
		local delta = 0.8 - k * 0.05
		local tr, kn, minLuft, rEnde, wEnde = pfad(delta)
		gewaehlt = { tr, kn, rEnde, wEnde }
		if minLuft >= KLAR then
			break
		end
	end
	tritte, knoten = gewaehlt[1], gewaehlt[2]
	r, winkel = gewaehlt[3], gewaehlt[4]

	-- Plattform auf dem Kraterrand: so weit voraus, dass der Steg schräg nach innen abzweigt
	local letzter = knoten[#knoten]
	local letzteRichtung = tritte[#tritte].richtung
	local bestePlattform, besterFehler = nil, math.huge
	for k = 0, 40 do
		local w = winkel + sinn * math.rad(k * 0.5)
		local c = umKrater(w, PLATTFORM_MITTE_R, plattformOben)
		local zu = flach(c - letzter)
		local abstand = zu.Magnitude
		if abstand > PLATTFORM_RADIUS + 3 then
			local winkelZuRichtung = math.deg(math.acos(math.clamp(zu.Unit:Dot(letzteRichtung), -1, 1)))
			local fehler = math.abs(winkelZuRichtung - 45)
			if fehler < besterFehler then
				besterFehler = fehler
				bestePlattform = { mitte = c, winkel = w }
			end
		end
	end
	assert(bestePlattform, "keine Plattform-Lage gefunden")
	local zuPlattform = flach(bestePlattform.mitte - letzter)
	local stegRichtung = zuPlattform.Unit
	local stegLaenge = zuPlattform.Magnitude - PLATTFORM_RADIUS + 0.6
	local stegMitte = letzter + stegRichtung * (stegLaenge / 2)
	local stegHoch, stegTief = bodenSpanne(stegMitte, stegRichtung, stegLaenge, TREPPE_BREITE, 1.1)

	-- Gleitschirm-Rampe: Seite der Gipfelhütte wie in bauPlattform (die Hütte steht weg vom Eingang)
	local C = bestePlattform.mitte
	local innen = flach(Vector3.new(V.x, 0, V.z) - C).Unit
	local tangente = quer(innen)
	local seite = if (-stegRichtung):Dot(tangente) > 0 then -1 else 1
	local w = math.rad(RAMPE_WINKEL)
	local rampeRichtung = (-innen * math.cos(w) + tangente * (seite * math.sin(w))).Unit
	local rampeStart = C + rampeRichtung * (PLATTFORM_RADIUS - 1) -- greift 1 Stud in die Plattform
	local rampeSpitze = C + rampeRichtung * (PLATTFORM_RADIUS + RAMPE_LAENGE)
	-- 0,03 tiefer als die Plattform, damit sich die Flächen im überlappenden Stück nicht flackernd decken
	rampeStart = Vector3.new(rampeStart.X, plattformOben - 0.03, rampeStart.Z)
	rampeSpitze = Vector3.new(rampeSpitze.X, plattformOben - RAMPE_ABFALL, rampeSpitze.Z)
	local rampeMitte = (rampeStart + rampeSpitze) / 2
	local rampeHoch, rampeTief =
		bodenSpanne(rampeMitte, rampeRichtung, flach(rampeSpitze - rampeStart).Magnitude, RAMPE_BREITE, 1)

	planCache = {
		ende = ende,
		T = T,
		R = R,
		lokal = lokal,
		park = {
			mitte = parkMitte,
			laenge = parkLaenge,
			breite = parkBreite,
			oben = parkOben,
			bodenHoch = parkHoch,
			bodenTief = parkTief,
		},
		steigung = steigung,
		tritte = tritte,
		knoten = knoten,
		steg = {
			von = letzter,
			richtung = stegRichtung,
			laenge = stegLaenge,
			mitte = Vector3.new(stegMitte.X, plattformOben, stegMitte.Z),
			oben = plattformOben,
			bodenHoch = stegHoch,
			bodenTief = stegTief,
		},
		plattform = {
			mitte = bestePlattform.mitte,
			winkel = bestePlattform.winkel,
			oben = plattformOben,
			radius = PLATTFORM_RADIUS,
		},
		rampe = {
			richtung = rampeRichtung, -- waagrecht, von der Plattform weg (Startrichtung)
			start = rampeStart, -- Mitte der Oberkante am Plattform-Ende
			spitze = rampeSpitze, -- Mitte der Startkante
			breite = RAMPE_BREITE,
			bodenHoch = rampeHoch,
			bodenTief = rampeTief,
		},
	}
	return planCache
end

----------------------------------------------------------------------
-- Parkplatz und Wendeplatz
----------------------------------------------------------------------

-- Laterne: Fuß, Mast, Lampenkopf (Nachtlicht), Hut. pos = Boden unter der Laterne.
local function laterne(pos: Vector3, parent: Instance, mitLicht: boolean, hoehe: number?)
	local h = hoehe or 9
	local m = modell("Laterne", parent)
	zylinder(pos + Vector3.new(0, 0.35, 0), 0.9, 1.2, { Name = "Fuss", Color = FARBE.Metall }, m)
	zylinder(pos + Vector3.new(0, h / 2, 0), h, 0.42, { Name = "Mast", Color = FARBE.Gelaender }, m)
	local kopf = kugel(pos + Vector3.new(0, h + 0.75, 0), 1.6, {
		Name = "Lampe",
		Color = FARBE.Lampe,
		CanCollide = false,
		CastShadow = false,
	}, m)
	nachtlicht(kopf, if mitLicht then 28 else nil)
	zylinder(pos + Vector3.new(0, h + 1.7, 0), 0.35, 2, { Name = "Hut", Color = FARBE.Metall, CanCollide = false }, m)
	kugel(pos + Vector3.new(0, h + 2.1, 0), 0.5, { Name = "Spitze", Color = FARBE.Gelaender, CanCollide = false }, m)
	return m
end

-- Gerade Mauer (mit cremefarbener Abdeckung) von a nach b, Unterkante unten, Oberkante oben
local function mauer(a: Vector3, b: Vector3, unten: number, oben: number, dicke: number, parent: Instance)
	local d = flach(b - a)
	local laenge = d.Magnitude
	if laenge < 0.2 then
		return
	end
	local mitte = (a + b) / 2
	local cf = CFrame.fromMatrix(Vector3.new(mitte.X, (unten + oben) / 2, mitte.Z), d.Unit, OBEN)
	teil({
		Name = "Mauer",
		Size = Vector3.new(laenge, oben - unten, dicke),
		CFrame = cf,
		Color = FARBE.Bastion,
		Material = Enum.Material.Cobblestone,
	}, parent)
	teil({
		Name = "Abdeckung",
		Size = Vector3.new(laenge + 0.3, 0.3, dicke + 0.3),
		CFrame = CFrame.fromMatrix(Vector3.new(mitte.X, oben + 0.15, mitte.Z), d.Unit, OBEN),
		Color = FARBE.Creme,
	}, parent)
end

-- Bank mit Lehne. pos = Boden-Mitte, blick = Richtung, in die man sitzend schaut
local function bank(pos: Vector3, blick: Vector3, parent: Instance)
	local m = modell("Bank", parent)
	local cf = CFrame.lookAt(pos, pos + flach(blick))
	for _, seite in { -1, 1 } do
		teil({
			Name = "Bein",
			Size = Vector3.new(0.4, 1.6, 1.6),
			CFrame = cf * CFrame.new(seite * 2.4, 0.8, 0),
			Color = FARBE.Metall,
		}, m)
	end
	teil({
		Name = "Sitz",
		Size = Vector3.new(5.6, 0.3, 1.7),
		CFrame = cf * CFrame.new(0, 1.65, 0),
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, m)
	teil({
		Name = "Lehne",
		Size = Vector3.new(5.6, 1.2, 0.25),
		CFrame = cf * CFrame.new(0, 2.6, 0.85) * CFrame.Angles(math.rad(-12), 0, 0),
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, m)
	return m
end

-- Blumenkübel mit drei bunten Blüten. pos = Boden-Mitte
local BLUETEN = {
	Color3.fromRGB(255, 150, 190),
	Color3.fromRGB(255, 226, 120),
	Color3.fromRGB(196, 170, 240),
	Color3.fromRGB(150, 210, 255),
}
local function blumenKuebel(pos: Vector3, nr: number, parent: Instance)
	local m = modell("Blumenkuebel", parent)
	zylinder(pos + Vector3.new(0, 0.7, 0), 1.4, 2.2, { Name = "Kuebel", Color = FARBE.Creme }, m)
	zylinder(
		pos + Vector3.new(0, 1.35, 0),
		0.2,
		2,
		{ Name = "Erde", Color = Color3.fromRGB(120, 90, 70), CanCollide = false },
		m
	)
	kugel(
		pos + Vector3.new(0, 1.7, 0),
		1.6,
		{ Name = "Blaetter", Color = Color3.fromRGB(130, 196, 120), CanCollide = false },
		m
	)
	for k = 0, 2 do
		local w = k / 3 * math.pi * 2 + nr
		kugel(pos + Vector3.new(math.cos(w) * 0.55, 2.35, math.sin(w) * 0.55), 0.6, {
			Name = "Bluete",
			Color = BLUETEN[(k + nr) % #BLUETEN + 1],
			CanCollide = false,
		}, m)
	end
end

local function bauParkplatz(plan, parent: Instance)
	local m = modell("Parkplatz", parent)
	local P = plan.park
	local T, R = plan.T, plan.R
	local lokal = plan.lokal
	local oben = P.oben
	local mitte = P.mitte

	-- Fahrbahn-Platte
	teil({
		Name = "Belag",
		Size = Vector3.new(P.laenge, 1.2, P.breite),
		CFrame = CFrame.fromMatrix(Vector3.new(mitte.X, oben - 0.6, mitte.Z), T, OBEN),
		Color = FARBE.Asphalt,
		Material = Enum.Material.Asphalt,
	}, m)

	-- Bastion darunter bis unter den tiefsten Boden (nichts schwebt)
	local unten = P.bodenTief - 2
	local hoehe = (oben - 1.2) - unten
	if hoehe > 0.3 then
		teil({
			Name = "Bastion",
			Size = Vector3.new(P.laenge - 0.4, hoehe, P.breite - 0.4),
			CFrame = CFrame.fromMatrix(Vector3.new(mitte.X, unten + hoehe / 2, mitte.Z), T, OBEN),
			Color = FARBE.BastionDunkel,
			Material = Enum.Material.Cobblestone,
		}, m)
	end

	-- Brüstung außen, hinten neben der Straße (Öffnung für die Einfahrt) und vorne (Öffnung für die Treppe)
	local trB0 = PARK_B0 + 0.5
	local trB1 = trB0 + TREPPE_BREITE
	mauer(lokal(PARK_A0, PARK_B1 - 0.5, 0), lokal(PARK_A1, PARK_B1 - 0.5, 0), oben - 1, oben + 1.2, 1, m)
	mauer(lokal(PARK_A0 + 0.5, 9.5, 0), lokal(PARK_A0 + 0.5, PARK_B1 - 1, 0), oben - 1, oben + 1.2, 1, m)
	mauer(lokal(PARK_A1 - 0.5, trB1 + 0.2, 0), lokal(PARK_A1 - 0.5, PARK_B1 - 1, 0), oben - 1, oben + 1.2, 1, m)

	-- Stützmauer innen (hangseitig): fängt den Hang ab
	mauer(lokal(2, PARK_B0 - 0.6, 0), lokal(PARK_A1, PARK_B0 - 0.6, 0), oben - 1, oben + 4, 1.2, m)

	-- Parkbuchten an der Brüstung: weiße Linien, Autos schauen ins Tal. Davor bleibt eine breite Fahrfläche
	-- (b 0,5 bis 13,5, dazu die halbe Straße) zum Wenden. Drei Buchten haben ein Deko-Auto, der Rest ist frei.
	local buchtInnen = PARK_B1 - 1 - PARK_BUCHT_TIEFE
	local buchtMitte = buchtInnen + PARK_BUCHT_TIEFE / 2
	local buchten = math.floor((PARK_A1 - PARK_A0 - 5) / PARK_BUCHT_BREITE)
	local a0 = PARK_A0 + 2.5 + ((PARK_A1 - PARK_A0 - 5) - buchten * PARK_BUCHT_BREITE) / 2
	for i = 0, buchten do
		local p = lokal(a0 + i * PARK_BUCHT_BREITE, buchtMitte, oben + 0.03)
		deko({
			Name = "Linie",
			Size = Vector3.new(0.4, 0.06, PARK_BUCHT_TIEFE - 0.6),
			CFrame = CFrame.fromMatrix(p, T, OBEN),
			Color = FARBE.Linie,
			CastShadow = false,
		}, m)
	end
	-- Haltelinie vor den Buchten
	do
		local p = lokal((a0 + a0 + buchten * PARK_BUCHT_BREITE) / 2, buchtInnen, oben + 0.03)
		deko({
			Name = "Linie",
			Size = Vector3.new(buchten * PARK_BUCHT_BREITE, 0.06, 0.4),
			CFrame = CFrame.fromMatrix(p, T, OBEN),
			Color = FARBE.Linie,
			CastShadow = false,
		}, m)
	end
	for i = 1, buchten do
		if i % 2 == 1 and i ~= buchten then -- jede zweite Bucht ein Deko-Auto, die letzte (an der Treppe) frei
			local pos = lokal(a0 + (i - 0.5) * PARK_BUCHT_BREITE, buchtMitte + 0.8, oben)
			table.insert(bau.parkplaetze, { cf = CFrame.lookAt(pos, pos + R), art = "Kleinwagen" })
		end
	end

	-- Parkschild "P" an der Einfahrt
	do
		local fuss = lokal(PARK_A0 + 1.2, PARK_B1 - 1.6, oben)
		zylinder(fuss + Vector3.new(0, 3.5, 0), 7, 0.35, { Name = "Pfosten", Color = FARBE.Metall }, m)
		local schild = teil({
			Name = "ParkSchild",
			Size = Vector3.new(2.4, 2.4, 0.2),
			CFrame = CFrame.lookAt(fuss + Vector3.new(0, 6.6, 0), fuss + Vector3.new(0, 6.6, 0) - T),
			Color = Color3.fromRGB(90, 140, 220),
			CanCollide = false,
		}, m)
		schrift(schild, "P", FARBE.Weiss, Enum.NormalId.Front)
		schrift(schild, "P", FARBE.Weiss, Enum.NormalId.Back)
	end

	-- Laternen auf der Brüstung (eine mit echtem Licht), ein Blumenkübel in der Ecke neben der Treppe.
	-- Parkbuchten und Fahrfläche bleiben frei.
	laterne(lokal(PARK_A0 + 4, PARK_B1 - 0.5, oben + 1.5), m, true)
	laterne(lokal((PARK_A0 + PARK_A1) / 2, PARK_B1 - 0.5, oben + 1.5), m, false)
	laterne(lokal(PARK_A1 - 2, PARK_B1 - 0.5, oben + 1.5), m, false)
	blumenKuebel(lokal(PARK_A1 - 2.2, trB1 + 2.4, oben), 2, m)

	-- Torbogen "Gipfeltreppe" über dem Treppenanfang
	do
		local links = lokal(PARK_A1 - 0.6, trB0 - 0.5, oben)
		local rechts = lokal(PARK_A1 - 0.6, trB1 + 0.5, oben)
		for _, fuss in { links, rechts } do
			zylinder(fuss + Vector3.new(0, 3.75, 0), 7.5, 0.9, { Name = "Torpfosten", Color = FARBE.Gelaender }, m)
			kugel(fuss + Vector3.new(0, 7.9, 0), 1.3, { Name = "Torkugel", Color = FARBE.Creme }, m)
		end
		local brettMitte = (links + rechts) / 2 + Vector3.new(0, 6.9, 0)
		local brett = teil({
			Name = "Torschild",
			Size = Vector3.new((rechts - links).Magnitude + 0.6, 1.5, 0.3),
			CFrame = CFrame.fromMatrix(brettMitte, (rechts - links).Unit, OBEN),
			Color = FARBE.Creme,
			CanCollide = false,
		}, m)
		schrift(brett, "Gipfeltreppe ⛰", FARBE.SchildBlau, Enum.NormalId.Front)
		schrift(brett, "Gipfeltreppe ⛰", FARBE.SchildBlau, Enum.NormalId.Back)
	end

	-- Wegpunkte (auf dem Belag) und Hindernis für die Natur
	for _, ab in { { -8, 1.5 }, { 5, 1.5 }, { 14, 1.5 }, { 23, 1.5 }, { 0, 9 }, { 14, 9 } } do
		table.insert(bau.wegpunkte, lokal(ab[1], ab[2], oben + 0.5))
	end
	hindernis(mitte.X, mitte.Z, math.sqrt((P.laenge / 2) ^ 2 + (P.breite / 2) ^ 2) + 2)
end

----------------------------------------------------------------------
-- Gipfeltreppe
----------------------------------------------------------------------

-- Geländerpfosten mit Kopf; liefert den Punkt, an dem der Handlauf ansetzt
local function pfosten(fuss: Vector3, hoehe: number, parent: Instance, mitKnauf: boolean): Vector3
	zylinder(fuss + Vector3.new(0, hoehe / 2 - 0.2, 0), hoehe + 0.4, 0.45, {
		Name = "Pfosten",
		Color = FARBE.Gelaender,
	}, parent)
	if mitKnauf then
		kugel(fuss + Vector3.new(0, hoehe + 0.25, 0), 0.75, {
			Name = "Knauf",
			Color = FARBE.Creme,
			CanCollide = false,
		}, parent)
	end
	return fuss + Vector3.new(0, hoehe, 0)
end

-- Handlauf oben und Zwischenseil auf halber Höhe zwischen zwei Pfostenköpfen
local function handlauf(a: Vector3, b: Vector3, hoehe: number, parent: Instance)
	stab(a, b, 0.38, { Name = "Handlauf", Color = FARBE.GelaenderHand }, parent)
	local halb = Vector3.new(0, hoehe / 2, 0)
	stab(a - halb, b - halb, 0.22, { Name = "Zwischenlauf", Color = FARBE.Gelaender, CanCollide = false }, parent)
end

local GELAENDER_HOEHE = 3.2

local function bauTreppe(plan, parent: Instance)
	local m = modell("Gipfeltreppe", parent)
	local tritte = plan.tritte
	local stufenOrdner = modell("Stufen", m)
	local gelaender = modell("Gelaender", m)

	-- Stufen: Steinkörper bis unter den Boden, oben ein cremefarbenes Trittbrett
	for i, t in tritte do
		-- Nahe am Hang: massiver Steinkörper bis in den Boden. Weit über dem Hang: dicke Platte
		-- auf Steinsäulen (siehe unten), damit keine riesigen Mauern entstehen.
		local stelzen = t.oben - t.bodenTief > 5
		local unten = if stelzen then t.oben - 2 else math.min(t.bodenTief - 1, t.oben - 1.4)
		local hoehe = (t.oben - 0.25) - unten
		local mitte = t.mitte
		teil({
			Name = if stelzen then "Platte" elseif t.podest then "Podest" else "Stufe" .. i,
			Size = Vector3.new(t.laenge + 0.14, hoehe, TREPPE_BREITE),
			CFrame = CFrame.fromMatrix(Vector3.new(mitte.X, unten + hoehe / 2, mitte.Z), t.richtung, OBEN),
			Color = FARBE.Stufe,
			Material = Enum.Material.Slate,
		}, stufenOrdner)
		-- Podeste liegen 0,03 tiefer als die Stufe davor, damit sich keine gleich hohen Flächen überlappen
		local brettOben = if t.podest then t.oben - 0.03 else t.oben
		teil({
			Name = "Trittbrett",
			Size = Vector3.new(t.laenge + 0.14, 0.25, TREPPE_BREITE + 0.2),
			CFrame = CFrame.fromMatrix(Vector3.new(mitte.X, brettOben - 0.125, mitte.Z), t.richtung, OBEN),
			Color = if t.podest then FARBE.HolzHell else FARBE.Tritt,
			Material = Enum.Material.WoodPlanks,
		}, stufenOrdner)
		if stelzen and (i % 3 == 0 or t.podest) then
			-- zwei Steinsäulen unter der Platte bis in den Boden, mit Querbalken
			local q = quer(t.richtung)
			for _, seite in { -1, 1 } do
				local p = mitte + q * (seite * (TREPPE_BREITE / 2 - 0.9))
				local b = boden(p.X, p.Z) - 1.5
				local o = t.oben - 1.9
				zylinder(Vector3.new(p.X, (o + b) / 2, p.Z), o - b, 1.6, {
					Name = "Saeule",
					Color = FARBE.Stufe,
					Material = Enum.Material.Slate,
				}, stufenOrdner)
			end
			teil({
				Name = "Querbalken",
				Size = Vector3.new(1.2, 0.8, TREPPE_BREITE - 0.6),
				CFrame = CFrame.fromMatrix(Vector3.new(mitte.X, t.oben - 2.3, mitte.Z), t.richtung, OBEN),
				Color = FARBE.Holz,
				Material = Enum.Material.Wood,
			}, stufenOrdner)
		end
		if i % 4 == 0 then
			hindernis(mitte.X, mitte.Z, 5)
		end
	end

	-- Geländer auf beiden Seiten: Pfosten auf jeder dritten Stufe und auf jedem Podest
	local seitenKoepfe = { [-1] = {}, [1] = {} }
	for i, t in tritte do
		if i == 1 or i % 3 == 0 or t.podest or i == #tritte then
			local q = quer(t.richtung)
			for _, seite in { -1, 1 } do
				local fuss = Vector3.new(t.mitte.X, t.oben, t.mitte.Z) + q * (seite * (TREPPE_BREITE / 2 - 0.3))
				local kopf = pfosten(fuss, GELAENDER_HOEHE, gelaender, t.podest or i == 1)
				local liste = seitenKoepfe[seite]
				if #liste > 0 then
					handlauf(liste[#liste], kopf, GELAENDER_HOEHE, gelaender)
				end
				table.insert(liste, kopf)
			end
			-- Laterne an jedem Podest (außen, nur Nachtlicht-Neon, kein echtes Licht)
			if t.podest then
				local aussenSeite = if q:Dot(flach(t.mitte - Vector3.new(V.x, 0, V.z))) > 0 then 1 else -1
				local fuss = Vector3.new(t.mitte.X, t.oben, t.mitte.Z) + q * (aussenSeite * (TREPPE_BREITE / 2 - 0.9))
				laterne(fuss, m, false, 6)
			end
		end
	end

	-- Zwischenpodest oben (Knick zur Plattform) mit Steinsäule darunter
	local S = plan.steg
	local knick = S.von
	do
		local _, tief = bodenSpanneKreis(knick.X, knick.Z, TREPPE_BREITE / 2)
		local unten = tief - 1
		zylinder(
			Vector3.new(knick.X, (S.oben - 0.25 + unten) / 2, knick.Z),
			S.oben - 0.25 - unten,
			TREPPE_BREITE,
			{ Name = "Knicksaeule", Color = FARBE.Stufe, Material = Enum.Material.Slate },
			m
		)
		-- Höhen: letzte Stufe = oben, Knickpodest 0,08 tiefer, Steg 0,04 tiefer, Plattform = oben
		zylinder(
			Vector3.new(knick.X, S.oben - 0.08 - 0.125, knick.Z),
			0.25,
			TREPPE_BREITE + 0.3,
			{ Name = "Knickpodest", Color = FARBE.HolzHell, Material = Enum.Material.WoodPlanks },
			m
		)
	end

	-- Steg vom Knick zur Plattform (Holzbohlen auf Stelzen)
	do
		local cf = CFrame.fromMatrix(Vector3.new(S.mitte.X, S.oben - 0.04 - 0.35, S.mitte.Z), S.richtung, OBEN)
		teil({
			Name = "Steg",
			Size = Vector3.new(S.laenge, 0.7, TREPPE_BREITE),
			CFrame = cf,
			Color = FARBE.HolzHell,
			Material = Enum.Material.WoodPlanks,
		}, m)
		local q = quer(S.richtung)
		for _, seite in { -1, 1 } do
			for _, anteil in { 0.35, 0.75 } do
				local p = S.von + S.richtung * (S.laenge * anteil) + q * (seite * (TREPPE_BREITE / 2 - 0.6))
				local b = boden(p.X, p.Z)
				local unten = b - 1.5
				local oben = S.oben - 0.7
				if oben - unten > 0.5 then
					zylinder(Vector3.new(p.X, (oben + unten) / 2, p.Z), oben - unten, 1, {
						Name = "Stelze",
						Color = FARBE.Holz,
						Material = Enum.Material.Wood,
					}, m)
				end
			end
			-- Geländer am Steg: schließt an das Treppengeländer an, Ende an der Plattform offen
			local liste = seitenKoepfe[seite]
			local start = Vector3.new(S.von.X, S.oben, S.von.Z) + q * (seite * (TREPPE_BREITE / 2 - 0.3))
			local ende = start + S.richtung * (S.laenge - 1.2)
			local k1 = pfosten(start, GELAENDER_HOEHE, gelaender, false)
			local k2 = pfosten(ende, GELAENDER_HOEHE, gelaender, true)
			if #liste > 0 then
				handlauf(liste[#liste], k1, GELAENDER_HOEHE, gelaender)
			end
			handlauf(k1, k2, GELAENDER_HOEHE, gelaender)
		end
	end
end

----------------------------------------------------------------------
-- Aussichtsplattform mit Hütte, Fernrohr, Bank und Schild
----------------------------------------------------------------------

-- Satteldach aus zwei Keilen. cf = Mitte der Dach-Unterkante, First entlang lokal X.
local function satteldach(cf: CFrame, laenge: number, tiefe: number, hoehe: number, farbe: Color3, parent: Instance)
	-- WedgePart: volle Höhe an der lokalen +Z-Seite, die Schräge zeigt nach -Z und oben
	teil({
		Name = "Dach",
		Size = Vector3.new(laenge, hoehe, tiefe / 2),
		CFrame = cf * CFrame.new(0, hoehe / 2, -tiefe / 4),
		Color = farbe,
		Material = Enum.Material.Slate,
	}, parent, "WedgePart")
	teil({
		Name = "Dach",
		Size = Vector3.new(laenge, hoehe, tiefe / 2),
		CFrame = cf * CFrame.new(0, hoehe / 2, tiefe / 4) * CFrame.Angles(0, math.pi, 0),
		Color = farbe,
		Material = Enum.Material.Slate,
	}, parent, "WedgePart")
end

-- Kleine Gipfelhütte. cf = Boden-Mitte, Tür an der lokalen -X-Seite
local function gipfelHuette(cf: CFrame, parent: Instance)
	local m = modell("Gipfelhuette", parent)
	local L, D, H = 6, 5, 4.6
	teil({
		Name = "Haus",
		Size = Vector3.new(L, H, D),
		CFrame = cf * CFrame.new(0, H / 2, 0),
		Color = FARBE.Huette,
		Material = Enum.Material.WoodPlanks,
	}, m)
	-- weiße Eckleisten
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			teil({
				Name = "Ecke",
				Size = Vector3.new(0.35, H, 0.35),
				CFrame = cf * CFrame.new(sx * L / 2, H / 2, sz * D / 2),
				Color = FARBE.Weiss,
				CanCollide = false,
			}, m)
		end
	end
	satteldach(cf * CFrame.new(0, H, 0), L + 1, D + 1.4, 2.6, FARBE.Dach, m)
	-- Schornstein
	teil({
		Name = "Schornstein",
		Size = Vector3.new(0.9, 2.2, 0.9),
		CFrame = cf * CFrame.new(L / 4, H + 2.2, D / 5),
		Color = FARBE.Bastion,
		Material = Enum.Material.Brick,
	}, m)
	-- Tür mit Vordach-Lampe (echtes Licht der Plattform)
	local tuerCf = cf * CFrame.new(-L / 2 - 0.1, 1.6, 0) * CFrame.Angles(0, math.rad(90), 0)
	teil({
		Name = "Tuer",
		Size = Vector3.new(1.9, 3.2, 0.2),
		CFrame = tuerCf,
		Color = FARBE.Holz,
		Material = Enum.Material.Wood,
		CanCollide = false,
	}, m)
	kugel(
		(tuerCf * CFrame.new(0.6, 0, -0.15)).Position,
		0.3,
		{ Name = "Klinke", Color = FARBE.Lampe, CanCollide = false },
		m
	)
	local lampe = kugel((cf * CFrame.new(-L / 2 - 0.5, 3.9, 1.6)).Position, 0.8, {
		Name = "Tuerlampe",
		Color = FARBE.Lampe,
		CanCollide = false,
	}, m)
	nachtlicht(lampe, 26)
	-- Schild über der Tür
	local schild = teil({
		Name = "Huettenschild",
		Size = Vector3.new(3.6, 0.9, 0.2),
		CFrame = cf * CFrame.new(-L / 2 - 0.15, H - 0.6, 0) * CFrame.Angles(0, math.rad(90), 0),
		Color = FARBE.Creme,
		CanCollide = false,
	}, m)
	schrift(schild, "Gipfelhütte", FARBE.SchildBlau, Enum.NormalId.Front)
	-- runde Fenster an den Längsseiten
	for _, sz in { -1, 1 } do
		local fcf = cf * CFrame.new(0.6, 2.6, sz * (D / 2 + 0.05)) * CFrame.Angles(0, math.rad(90), 0)
		teil({
			Name = "Fensterrahmen",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.2, 2, 2),
			CFrame = fcf,
			Color = FARBE.Weiss,
			CanCollide = false,
		}, m)
		local scheibe = teil({
			Name = "Fenster",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.26, 1.5, 1.5),
			CFrame = fcf,
			Color = FARBE.Fenster,
			Material = Enum.Material.Glass,
			Transparency = 0.2,
			CanCollide = false,
		}, m)
		fensterLicht(scheibe)
	end
	-- Wimpel auf dem First
	local mast = cf * CFrame.new(-L / 2 + 0.6, H + 2.6, 0)
	zylinder(
		mast.Position + Vector3.new(0, 1.6, 0),
		3.2,
		0.18,
		{ Name = "Fahnenmast", Color = FARBE.Weiss, CanCollide = false },
		m
	)
	teil({
		Name = "Wimpel",
		Size = Vector3.new(1.8, 1, 0.08),
		CFrame = CFrame.new(mast.Position + Vector3.new(0, 2.6, 0)) * CFrame.new(0.95, 0, 0),
		Color = FARBE.Gelaender,
		CanCollide = false,
	}, m)
	return m
end

-- Fernrohr auf Dreibein, blickt in Richtung ziel
local function fernrohr(fuss: Vector3, ziel: Vector3, parent: Instance)
	local m = modell("Fernrohr", parent)
	local kopf = fuss + Vector3.new(0, 3.4, 0)
	for i = 0, 2 do
		local w = i / 3 * math.pi * 2
		stab(fuss + Vector3.new(math.cos(w) * 1.1, 0, math.sin(w) * 1.1), kopf, 0.22, {
			Name = "Bein",
			Color = FARBE.Metall,
		}, m)
	end
	kugel(kopf, 0.6, { Name = "Gelenk", Color = FARBE.Metall }, m)
	local blick = (ziel - kopf).Unit
	local hinten = kopf - blick * 1.1 + Vector3.new(0, 0.35, 0)
	local vorne = kopf + blick * 1.3 + Vector3.new(0, 0.35, 0)
	stab(hinten, vorne, 0.75, { Name = "Rohr", Color = FARBE.Gelaender }, m)
	stab(vorne - blick * 0.15, vorne + blick * 0.25, 0.95, { Name = "Linsenring", Color = FARBE.Creme }, m)
	stab(hinten - blick * 0.35, hinten, 0.45, { Name = "Okular", Color = FARBE.Metall }, m)
	return m
end

local function bauPlattform(plan, parent: Instance)
	local m = modell("Aussichtsplattform", parent)
	local P = plan.plattform
	local C = P.mitte
	local R = P.radius
	local oben = P.oben
	local innen = flach(Vector3.new(V.x, 0, V.z) - C).Unit -- zur Kratermitte
	local tangente = quer(innen)
	local eingang = -plan.steg.richtung -- von der Mitte zum Steg

	-- Boden, Zierkante und Unterbau
	zylinder(C - Vector3.new(0, 0.5, 0), 1, R * 2, {
		Name = "Plattform",
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, m)
	zylinder(C - Vector3.new(0, 1.05, 0), 0.5, R * 2 + 0.5, {
		Name = "Zierkante",
		Color = FARBE.Gelaender,
		CanCollide = false,
	}, m)
	do
		local _, tief = bodenSpanneKreis(C.X, C.Z, 2.5)
		local unten = tief - 2
		local o = oben - 1
		zylinder(Vector3.new(C.X, (o + unten) / 2, C.Z), o - unten, 5, {
			Name = "Saeule",
			Color = FARBE.Stufe,
			Material = Enum.Material.Slate,
		}, m)
	end
	for i = 0, 7 do
		local w = (i + 0.5) / 8 * math.pi * 2
		local p = C + Vector3.new(math.cos(w), 0, math.sin(w)) * (R - 1.4)
		local unten = boden(p.X, p.Z) - 1.5
		local o = oben - 1
		if o - unten > 0.4 then
			zylinder(Vector3.new(p.X, (o + unten) / 2, p.Z), o - unten, 1.1, {
				Name = "Stuetze",
				Color = FARBE.Holz,
				Material = Enum.Material.Wood,
			}, m)
		end
	end

	-- Geländer rundherum, mit Öffnung zum Steg und (falls geplant) zur Gleitschirm-Rampe
	do
		local gelaender = modell("Gelaender", m)
		-- ein Geländerbogen von Winkel w0 bis w1, mit Knauf an beiden Enden
		local function bogenStueck(w0: number, w1: number)
			local n = math.max(1, math.ceil(math.deg(w1 - w0) / 18))
			local vorher = nil
			for i = 0, n do
				local w = w0 + (w1 - w0) * i / n
				local fuss = Vector3.new(C.X + math.cos(w) * (R - 0.35), oben, C.Z + math.sin(w) * (R - 0.35))
				local kopf = pfosten(fuss, GELAENDER_HOEHE, gelaender, i == 0 or i == n)
				if vorher then
					handlauf(vorher, kopf, GELAENDER_HOEHE, gelaender)
				end
				vorher = kopf
			end
		end
		local wEingang = math.atan2(eingang.Z, eingang.X)
		local luecke = math.asin(math.min((TREPPE_BREITE / 2 + 0.6) / (R - 0.35), 0.99))
		local w0, w1 = wEingang + luecke, wEingang + math.pi * 2 - luecke
		local rampe = plan.rampe
		if rampe then
			-- Lücke für die Rampe: Pfosten knapp außerhalb ihrer Seitenkanten
			local wRampe = math.atan2(rampe.richtung.Z, rampe.richtung.X)
			while wRampe < w0 do
				wRampe += math.pi * 2
			end
			while wRampe > w0 + math.pi * 2 do
				wRampe -= math.pi * 2
			end
			local lR = math.asin(math.min((rampe.breite / 2 + 0.3) / (R - 0.35), 0.99))
			if wRampe - lR > w0 + 0.05 and wRampe + lR < w1 - 0.05 then
				bogenStueck(w0, wRampe - lR)
				bogenStueck(wRampe + lR, w1)
			else
				bogenStueck(w0, w1)
			end
		else
			bogenStueck(w0, w1)
		end
	end

	-- Gipfelhütte auf der Seite, die vom Eingang weg zeigt
	local seite = if eingang:Dot(tangente) > 0 then -1 else 1
	local hMitte = C + tangente * (seite * 5.4)
	-- Tür (lokal -X) zeigt zur Plattform-Mitte
	local zurMitte = flach(C - hMitte).Unit
	gipfelHuette(CFrame.fromMatrix(hMitte, -zurMitte, OBEN), m)

	-- Fernrohr am inneren Rand (Blick auf den Gelee-See), Bank am äußeren Rand (Blick ins Land)
	fernrohr(C + innen * (R - 2.2) - tangente * (seite * 1.5), Vector3.new(V.x, V.seeHoehe, V.z), m)
	bank(C - innen * (R - 2.7) - tangente * (seite * 1.2), -innen, m)
	-- Kübel so weit innen, dass die Blätter nicht durch das Geländer ragen, und nicht an der Hütte
	blumenKuebel(C - innen * (R - 3.1) - tangente * (seite * 5.2), 3, m)
	blumenKuebel(hMitte + zurMitte * 4.2 + innen * 3.6, 4, m)

	-- Gipfelschild neben dem Eingang, auf der Seite ohne Bank (Pfosten neben dem Laufweg)
	do
		local q = quer(eingang)
		local zurBank = if q:Dot(-innen) > 0 then 1 else -1
		local fuss = C + eingang * (R - 4) - q * (zurBank * (TREPPE_BREITE / 2 + 2))
		local sm = modell("Gipfelschild", m)
		for _, s in { -1, 1 } do
			zylinder(fuss + q * (s * 1.9) + Vector3.new(0, 2.1, 0), 4.2, 0.4, {
				Name = "Pfosten",
				Color = FARBE.Holz,
				Material = Enum.Material.Wood,
			}, sm)
		end
		local brettCf = CFrame.fromMatrix(fuss + Vector3.new(0, 3.3, 0), q, OBEN)
		local brett = teil({
			Name = "Schild",
			Size = Vector3.new(4.6, 2.2, 0.3),
			CFrame = brettCf,
			Color = FARBE.Creme,
			CanCollide = false,
		}, sm)
		local text = "Puddingvulkan\n" .. tostring(math.floor(V.hRand + 0.5)) .. " m"
		schrift(brett, text, FARBE.SchildBlau, Enum.NormalId.Front)
		schrift(brett, text, FARBE.SchildBlau, Enum.NormalId.Back)
		teil({
			Name = "Schilddach",
			Size = Vector3.new(5.2, 0.3, 0.9),
			CFrame = brettCf * CFrame.new(0, 1.3, 0),
			Color = FARBE.Dach,
			CanCollide = false,
		}, sm)
	end

	hindernis(C.X, C.Z, R + 2)
end

----------------------------------------------------------------------
-- Gleitschirm-Start (Rampe an der Aussichtsplattform)
----------------------------------------------------------------------

local SCHIRM_FARBEN = {
	Color3.fromRGB(255, 120, 170),
	Color3.fromRGB(255, 200, 90),
	Color3.fromRGB(120, 200, 255),
	Color3.fromRGB(150, 225, 140),
}

-- Holzrampe von der Plattform nach außen. Das Fliegen macht Gleitschirm.luau: Es sucht das Modell über den
-- Tag "Gleitschirmstart", hängt den Prompt an das Teil "Verleih" und startet an der Startkante
-- (Attribute StartPunkt = Mitte der Startkante, Oberkante; Richtung = waagrechte Startrichtung).
local function bauStartrampe(plan, parent: Instance)
	local r = plan.rampe
	local m = modell("Gleitschirmstart", parent)
	local d = r.richtung
	local q = quer(d)
	local B = r.breite
	local laenge = flach(r.spitze - r.start).Magnitude
	local function oberkante(s: number): number
		return r.start.Y + (r.spitze.Y - r.start.Y) * (s / laenge)
	end
	local function punkt(s: number, b: number): Vector3
		local p = r.start + d * s + q * b
		return Vector3.new(p.X, oberkante(s), p.Z)
	end

	-- Rampe (leicht abschüssig) mit bunter Startkante
	local schraeg = (r.spitze - r.start).Unit
	local mitteOben = (r.start + r.spitze) / 2
	local cf = CFrame.lookAt(mitteOben, mitteOben + schraeg)
	teil({
		Name = "Rampe",
		Size = Vector3.new(B, 0.6, (r.spitze - r.start).Magnitude),
		CFrame = cf * CFrame.new(0, -0.3, 0),
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, m)
	for i = 1, 4 do
		local s = laenge - 0.4
		local b = (i - 2.5) * (B / 4)
		deko({
			Name = "Startkante",
			Size = Vector3.new(B / 4, 0.06, 0.7),
			CFrame = CFrame.lookAt(punkt(s, b), punkt(s, b) + schraeg) * CFrame.new(0, 0.03, 0),
			Color = SCHIRM_FARBEN[i],
		}, m)
	end

	-- Stelzen bis in den Hang, mit Querbalken
	for _, s in { 2.5, 7, laenge - 0.8 } do
		local paar = {}
		for _, seite in { -1, 1 } do
			local p = punkt(s, seite * (B / 2 - 0.5))
			local unten = boden(p.X, p.Z) - 1.5
			local o = p.Y - 0.6
			if o - unten > 0.4 then
				zylinder(Vector3.new(p.X, (o + unten) / 2, p.Z), o - unten, 1.1, {
					Name = "Stelze",
					Color = FARBE.Holz,
					Material = Enum.Material.Wood,
				}, m)
				table.insert(paar, Vector3.new(p.X, o - 1.2, p.Z))
			end
		end
		if #paar == 2 then
			stab(paar[1], paar[2], 0.5, { Name = "Querbalken", Color = FARBE.Holz, Material = Enum.Material.Wood }, m)
		end
	end

	-- Geländer an beiden Seiten; vorne an der Startkante bleibt es offen
	local gelaender = modell("Gelaender", m)
	for _, seite in { -1, 1 } do
		local vorher = nil
		local n = 4
		for i = 0, n do
			local s = 1.3 + (laenge - 2.2) * i / n
			local kopf = pfosten(punkt(s, seite * (B / 2 - 0.25)), GELAENDER_HOEHE, gelaender, i == 0 or i == n)
			if vorher then
				handlauf(vorher, kopf, GELAENDER_HOEHE, gelaender)
			end
			vorher = kopf
		end
	end

	-- Torbogen mit Schild über dem Anfang der Rampe
	do
		local s = 2.2
		local hoehe = 8
		local fussL, fussR = punkt(s, -(B / 2 + 0.45)), punkt(s, B / 2 + 0.45)
		for _, fuss in { fussL, fussR } do
			zylinder(fuss + Vector3.new(0, hoehe / 2, 0), hoehe, 0.6, { Name = "Torpfosten", Color = FARBE.Holz }, m)
			kugel(
				fuss + Vector3.new(0, hoehe + 0.3, 0),
				0.9,
				{ Name = "Knauf", Color = FARBE.Gelaender, CanCollide = false },
				m
			)
		end
		local mitte = (fussL + fussR) / 2 + Vector3.new(0, hoehe - 1.3, 0)
		local schildCf = CFrame.fromMatrix(mitte, q, OBEN) -- Vorderseite (-Z) zeigt zur Plattform
		if schildCf.LookVector:Dot(d) > 0 then
			schildCf = CFrame.fromMatrix(mitte, -q, OBEN)
		end
		local schild = teil({
			Name = "Schild",
			Size = Vector3.new(B + 0.6, 2.2, 0.3),
			CFrame = schildCf,
			Color = FARBE.Creme,
			CanCollide = false,
		}, m)
		local preis = 100
		pcall(function()
			local Config = require(ReplicatedStorage.Shared.Config)
			preis = Config.Gleitschirm.Preis
		end)
		schrift(
			schild,
			"🪂 Gleitschirm-Start\n" .. tostring(preis) .. " Perlen",
			FARBE.SchildBlau,
			Enum.NormalId.Front
		)
		schrift(schild, "Guten Flug! 🪂", FARBE.SchildBlau, Enum.NormalId.Back)
		satteldach(schildCf * CFrame.new(0, 1.35, 0), B + 1.4, 1.2, 0.7, FARBE.Dach, m)
	end

	-- Unsichtbarer Halter für den Prompt "Gleitschirm leihen" (Gleitschirm.luau hängt ihn an)
	local verleih = deko({
		Name = "Verleih",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(punkt(3.5, 0) + Vector3.new(0, 2.5, 0)),
		Transparency = 1,
		CastShadow = false,
	}, m)
	verleih:SetAttribute("Gleitschirm", true)

	-- Zusammengerollte Schirme außen am Geländer (nur Deko)
	for i = 1, 3 do
		local s = 4.2 + (i - 1) * 1.6
		local fuss = punkt(s, -(B / 2 + 0.45))
		local a = fuss + Vector3.new(0, 1.6, 0) + d * 0.55
		local b = fuss + Vector3.new(0, 1.6, 0) - d * 0.55
		local rolle = stab(a, b, 0.9, { Name = "Schirmrolle", Color = SCHIRM_FARBEN[i] }, m)
		if rolle then
			rolle.CanCollide = false
			rolle.CanQuery = false
		end
	end

	-- Windsack an der Startkante: zeigt zur Plattform (Gegenwind von vorne, wie es zum Starten sein soll)
	do
		local fuss = punkt(laenge - 0.5, B / 2 + 0.6)
		local unten = boden(fuss.X, fuss.Z) - 1
		local spitze = fuss.Y + 9
		zylinder(Vector3.new(fuss.X, (spitze + unten) / 2, fuss.Z), spitze - unten, 0.35, {
			Name = "Windsackmast",
			Color = FARBE.Metall,
		}, m)
		local start = Vector3.new(fuss.X, spitze - 0.4, fuss.Z)
		local stuecke =
			{ { 1.5, Color3.fromRGB(255, 120, 60) }, { 1.2, FARBE.Weiss }, { 0.9, Color3.fromRGB(255, 120, 60) } }
		for i, st in stuecke do
			local a = start - d * ((i - 1) * 1.1) - Vector3.new(0, (i - 1) * 0.15, 0)
			local b = a - d * 1.1 - Vector3.new(0, 0.15, 0)
			local p = stab(a, b, st[1], { Name = "Windsack", Color = st[2] }, m)
			if p then
				p.CanCollide = false
				p.CanQuery = false
			end
		end
	end

	m:SetAttribute("StartPunkt", r.spitze)
	m:SetAttribute("Richtung", d)
	markiere(m, "Gleitschirmstart")
	local mitte = (r.start + r.spitze) / 2
	hindernis(mitte.X, mitte.Z, laenge / 2 + 2)
end

----------------------------------------------------------------------
-- Gelee-See im Krater
----------------------------------------------------------------------

-- Radius, bei dem die Kraterwand die Seeoberfläche erreicht
local function seeRadius(): number
	local groesster = V.rKrater
	for i = 0, 7 do
		local w = i / 8 * math.pi * 2
		local r = V.rKrater
		while r < V.rRand do
			local p = umKrater(w, r)
			if boden(p.X, p.Z) >= V.seeHoehe then
				break
			end
			r += 0.5
		end
		groesster = math.max(groesster, r)
	end
	return groesster
end

local function bauSee(parent: Instance)
	local m = modell("GeleeSee", parent)
	local rand = Random.new(183)
	local rSee = seeRadius() + 0.8 -- etwas in die Kraterwand hinein, damit kein Rand sichtbar ist
	local oben = V.seeHoehe
	local unten = V.hKrater - 1.5
	local mitte = Vector3.new(V.x, 0, V.z)

	-- Der See: rosa, leicht durchsichtig, glänzend. Begehbar (wie fester Wackelpudding).
	zylinder(Vector3.new(V.x, (oben + unten) / 2, V.z), oben - unten, rSee * 2, {
		Name = "Gelee",
		Color = FARBE.Gelee,
		Material = Enum.Material.Glass,
		Transparency = 0.35,
		Reflectance = 0.12,
		CastShadow = false,
	}, m)

	-- Leuchtscheibe unter der Oberfläche: tagsüber tiefes Rosa, nachts leuchtet sie (Nachtlicht)
	local glut = zylinder(Vector3.new(V.x, oben - 1.3, V.z), 0.5, (rSee - 5) * 2, {
		Name = "Leuchtkern",
		Color = FARBE.GeleeTief,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, m)
	nachtlicht(glut, 40, Color3.fromRGB(255, 120, 190), 2)

	-- Glanzlichter auf der Oberfläche
	for i = 1, 4 do
		local w = rand:NextNumber(0, math.pi * 2)
		local r = rand:NextNumber(10, rSee * 0.6)
		local p = mitte + Vector3.new(math.cos(w) * r, oben + 0.04, math.sin(w) * r)
		ellipsoid(
			CFrame.new(p) * CFrame.Angles(0, rand:NextNumber(0, math.pi), 0),
			Vector3.new(rand:NextNumber(8, 16), 0.08, rand:NextNumber(3, 5)),
			{ Name = "Glanz", Color = FARBE.Weiss, Transparency = 0.55, CastShadow = false },
			m
		)
	end

	-- Blubberblasen (fest) mit Wellenringen
	for i = 1, 16 do
		local w = rand:NextNumber(0, math.pi * 2)
		local r = rand:NextNumber(4, rSee * 0.85)
		local d = rand:NextNumber(1.2, 3.6)
		local p = mitte + Vector3.new(math.cos(w) * r, oben + d * 0.12, math.sin(w) * r)
		kugel(p, d, {
			Name = "Blase",
			Color = FARBE.GeleeHell,
			Transparency = 0.25,
			Reflectance = 0.2,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		}, m)
		if i % 3 == 0 then
			zylinder(Vector3.new(p.X, oben + 0.03, p.Z), 0.05, d * 2.2, {
				Name = "Wellenring",
				Color = FARBE.Weiss,
				Transparency = 0.6,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
			}, m)
		end
	end

	-- Aufsteigende Blasen (Partikel) über einer quadratischen Fläche, die ganz im See liegt
	local seite = rSee * 1.35
	partikelQuelle(CFrame.new(V.x, oben + 0.2, V.z), Vector3.new(seite, 0.2, seite), m, function(e)
		e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		e.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, FARBE.GeleeHell),
			ColorSequenceKeypoint.new(1, FARBE.Gelee),
		})
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.4),
			NumberSequenceKeypoint.new(0.6, 1.3),
			NumberSequenceKeypoint.new(1, 1.6),
		})
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.8, 0.5),
			NumberSequenceKeypoint.new(1, 1),
		})
		e.Lifetime = NumberRange.new(1.2, 2.4)
		e.Rate = 14
		e.Speed = NumberRange.new(1.5, 3.5)
		e.SpreadAngle = Vector2.new(12, 12)
		e.EmissionDirection = Enum.NormalId.Top
		e.Acceleration = Vector3.new(0, 1.5, 0)
		e.LightEmission = 0.4
		e.LightInfluence = 0.6
	end)

	hindernis(V.x, V.z, rSee + 2)
end

----------------------------------------------------------------------
-- Sahne-Rand, Kirsche, Karamell-Tropfen, Dampf
----------------------------------------------------------------------

-- kleinster Winkelabstand zweier Winkel (Bogenmaß)
local function winkelAbstand(a: number, b: number): number
	return math.abs((a - b + math.pi) % (math.pi * 2) - math.pi)
end

-- Liegt (x, z) zu nah an Treppe, Steg, Plattform, Parkplatz oder einer Straße?
local function besetzt(plan, x: number, z: number, abstand: number): boolean
	if Weltkarte.naechsteStrasse(x, z, 8 + abstand) then
		return true
	end
	if plan then
		for i, k in plan.knoten do
			if i % 2 == 1 and (k.X - x) ^ 2 + (k.Z - z) ^ 2 < (TREPPE_BREITE / 2 + abstand + 1.5) ^ 2 then
				return true
			end
		end
		local S = plan.steg
		for t = 0, 1, 0.25 do
			local p = S.von + S.richtung * (S.laenge * t)
			if (p.X - x) ^ 2 + (p.Z - z) ^ 2 < (TREPPE_BREITE / 2 + abstand + 1) ^ 2 then
				return true
			end
		end
		local C = plan.plattform.mitte
		if (C.X - x) ^ 2 + (C.Z - z) ^ 2 < (PLATTFORM_RADIUS + abstand + 1) ^ 2 then
			return true
		end
		local pm = plan.park.mitte
		if (pm.X - x) ^ 2 + (pm.Z - z) ^ 2 < (plan.park.laenge / 2 + abstand + 2) ^ 2 then
			return true
		end
	end
	return false
end

local function bauSahnerand(plan, parent: Instance)
	local m = modell("Sahnerand", parent)
	local rand = Random.new(225)
	local plattformWinkel = if plan then plan.plattform.winkel else 0
	local kirschWinkel = plattformWinkel + math.pi
	local schritt = 8.5
	local anzahl = math.floor(math.pi * 2 * V.rRand / schritt)
	local streuselFarben = {
		Color3.fromRGB(255, 150, 190),
		Color3.fromRGB(150, 210, 255),
		Color3.fromRGB(255, 226, 120),
		Color3.fromRGB(170, 230, 170),
		Color3.fromRGB(210, 170, 255),
	}
	for i = 1, anzahl do
		local w = i / anzahl * math.pi * 2 + rand:NextNumber(-0.02, 0.02)
		local d = rand:NextNumber(5, 7.5)
		local frei = winkelAbstand(w, plattformWinkel) > (PLATTFORM_RADIUS + 4) / V.rRand
			and winkelAbstand(w, kirschWinkel) > 9 / V.rRand
		local p = umKrater(w, V.rRand + rand:NextNumber(-0.6, 0.6))
		if frei and not besetzt(plan, p.X, p.Z, d / 2) then
			local y = boden(p.X, p.Z) + d * 0.18
			local blob = kugel(Vector3.new(p.X, y, p.Z), d, { Name = "Sahne", Color = FARBE.Sahne }, m)
			-- auf jedem dritten Tupfen ein paar bunte Streusel
			if i % 3 == 0 then
				for k = 1, 2 do
					local sw = rand:NextNumber(0, math.pi * 2)
					local sp = blob.Position + Vector3.new(math.cos(sw) * d * 0.18, d * 0.47, math.sin(sw) * d * 0.18)
					deko({
						Name = "Streusel",
						Shape = Enum.PartType.Cylinder,
						Size = Vector3.new(1, 0.3, 0.3),
						CFrame = CFrame.new(sp)
							* CFrame.Angles(0, rand:NextNumber(0, math.pi), rand:NextNumber(-0.3, 0.3)),
						Color = streuselFarben[(i + k) % #streuselFarben + 1],
						CastShadow = false,
					}, m)
				end
			end
		end
	end

	-- Die Kirsche obendrauf (gegenüber der Plattform)
	do
		local p = umKrater(kirschWinkel, V.rRand)
		local y = boden(p.X, p.Z)
		local mitte = Vector3.new(p.X, y + 4.6, p.Z)
		local km = modell("Kirsche", m)
		kugel(mitte, 11, { Name = "Kirsche", Color = FARBE.Kirsche, Reflectance = 0.15 }, km)
		ellipsoid(
			CFrame.new(mitte + Vector3.new(-2, 2.6, -2)),
			Vector3.new(2.6, 1.6, 2.6),
			{ Name = "Glanzpunkt", Color = FARBE.Weiss, Transparency = 0.3 },
			km
		)
		local a = mitte + Vector3.new(0, 5.2, 0)
		local b = a + Vector3.new(1.2, 3, 0.3)
		local c = b + Vector3.new(2.4, 2, 0.6)
		stab(a, b, 0.6, { Name = "Stiel", Color = FARBE.Stiel, CanCollide = false }, km)
		stab(b, c, 0.55, { Name = "Stiel", Color = FARBE.Stiel, CanCollide = false }, km)
		ellipsoid(
			CFrame.new(b + Vector3.new(1.6, 0.4, -0.8)) * CFrame.Angles(0.3, 0.6, 0.4),
			Vector3.new(3.2, 0.3, 1.6),
			{ Name = "Blatt", Color = FARBE.Blatt },
			km
		)
		hindernis(p.X, p.Z, 8)
	end
end

local function dampfQuelle(pos: Vector3, parent: Instance, rosa: boolean)
	zylinder(pos + Vector3.new(0, 0.05, 0), 0.4, 2.6, {
		Name = "Dampfloch",
		Color = FARBE.Karamell,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	}, parent)
	partikelQuelle(CFrame.new(pos + Vector3.new(0, 0.5, 0)), Vector3.new(1.5, 0.3, 1.5), parent, function(e)
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, FARBE.Weiss),
			ColorSequenceKeypoint.new(1, if rosa then FARBE.GeleeHell else FARBE.Creme),
		})
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.5),
			NumberSequenceKeypoint.new(1, 7),
		})
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.6),
			NumberSequenceKeypoint.new(0.5, 0.75),
			NumberSequenceKeypoint.new(1, 1),
		})
		e.Lifetime = NumberRange.new(4, 6)
		e.Rate = 2.5
		e.Speed = NumberRange.new(1.2, 2.5)
		e.SpreadAngle = Vector2.new(15, 15)
		e.EmissionDirection = Enum.NormalId.Top
		e.Acceleration = Vector3.new(0, 0.8, 0)
		e.Drag = 0.6
		e.Rotation = NumberRange.new(0, 360)
		e.RotSpeed = NumberRange.new(-20, 20)
		e.LightInfluence = 0.8
	end)
end

local function bauKaramellUndDampf(plan, parent: Instance)
	local m = modell("Karamell", parent)
	local rand = Random.new(1700)
	local plattformWinkel = if plan then plan.plattform.winkel else 0

	-- Karamell-Tropfen: laufen vom Rand ein Stück den Hang hinunter
	local tropfen = 0
	for i = 0, 11 do
		local w = plattformWinkel + 0.35 + i / 12 * math.pi * 2
		local radien = { V.rRand - 0.5, V.rRand + 2.5, V.rRand + 5, V.rRand + 7.5, V.rRand + 9.5 }
		local frei = winkelAbstand(w, plattformWinkel) > 0.3 and winkelAbstand(w, plattformWinkel + math.pi) > 0.15
		for _, r in radien do
			local p = umKrater(w, r)
			if besetzt(plan, p.X, p.Z, 1) then
				frei = false
			end
		end
		if frei and tropfen < 8 then
			tropfen += 1
			local breiten = { 3.4, 2.8, 2.2, 1.6 }
			local punkte = {}
			for k, r in radien do
				local p = umKrater(w + rand:NextNumber(-0.01, 0.01), r)
				punkte[k] = Vector3.new(p.X, boden(p.X, p.Z), p.Z)
			end
			for k = 1, #punkte - 1 do
				local a, b = punkte[k], punkte[k + 1]
				local x = (b - a).Unit
				local z = x:Cross(OBEN).Unit
				local y = z:Cross(x).Unit
				ellipsoid(
					CFrame.fromMatrix((a + b) / 2 + y * 0.2, x, y, z),
					Vector3.new((b - a).Magnitude + 1.4, 1, breiten[k]),
					{ Name = "Karamell", Color = FARBE.Karamell, Reflectance = 0.12 },
					m
				)
			end
			local ende = punkte[#punkte]
			kugel(ende + Vector3.new(0, 0.5, 0), 2.2, {
				Name = "Tropfen",
				Color = FARBE.Karamell,
				Reflectance = 0.12,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
			}, m)
		end
	end

	-- Dampfschwaden: einige am Außenhang, zwei innen über dem See
	local aussen = 0
	for i = 0, 9 do
		if aussen >= 3 then
			break
		end
		local w = plattformWinkel + 0.9 + i * 0.61
		local p = umKrater(w, V.rRand + rand:NextNumber(6, 10))
		if winkelAbstand(w, plattformWinkel) > 0.35 and not besetzt(plan, p.X, p.Z, 3) then
			aussen += 1
			dampfQuelle(Vector3.new(p.X, boden(p.X, p.Z), p.Z), m, false)
		end
	end
	local rSee = seeRadius()
	for _, w in { plattformWinkel + 2.2, plattformWinkel + 4.1 } do
		local p = umKrater(w, rSee + 4)
		dampfQuelle(Vector3.new(p.X, boden(p.X, p.Z), p.Z), m, true)
	end
end

----------------------------------------------------------------------
-- Rastplatz am Fuß
----------------------------------------------------------------------

-- Picknicktisch mit zwei Bänken. cf = Boden-Mitte, Bänke an den lokalen ±Z-Seiten
local function picknickTisch(cf: CFrame, parent: Instance)
	local m = modell("Picknicktisch", parent)
	local holz = { Color = FARBE.Tisch, Material = Enum.Material.WoodPlanks }
	local function holzTeil(name: string, groesse: Vector3, lage: CFrame)
		teil({ Name = name, Size = groesse, CFrame = lage, Color = holz.Color, Material = holz.Material }, m)
	end
	holzTeil("Tischplatte", Vector3.new(6, 0.3, 2.8), cf * CFrame.new(0, 2.75, 0))
	for _, s in { -1, 1 } do
		holzTeil("Sitzbank", Vector3.new(6, 0.3, 1.1), cf * CFrame.new(0, 1.55, s * 2.4))
		-- schräge Tischbeine (A-Form) an beiden Enden
		holzTeil(
			"Bein",
			Vector3.new(0.35, 3.4, 0.35),
			cf * CFrame.new(s * 2.3, 1.45, -0.9) * CFrame.Angles(math.rad(-28), 0, 0)
		)
		holzTeil(
			"Bein",
			Vector3.new(0.35, 3.4, 0.35),
			cf * CFrame.new(s * 2.3, 1.45, 0.9) * CFrame.Angles(math.rad(28), 0, 0)
		)
		holzTeil("Querholz", Vector3.new(0.35, 0.3, 5.8), cf * CFrame.new(s * 2.3, 1.3, 0))
	end
	-- Sonnenschirm in der Mitte
	zylinder((cf * CFrame.new(0, 4.4, 0)).Position, 5.4, 0.25, { Name = "Schirmstock", Color = FARBE.Weiss }, m)
	zylinder(
		(cf * CFrame.new(0, 7, 0)).Position,
		0.35,
		7,
		{ Name = "Schirm", Color = FARBE.Gelaender, CanCollide = false },
		m
	)
	zylinder(
		(cf * CFrame.new(0, 7.3, 0)).Position,
		0.3,
		4.5,
		{ Name = "Schirm", Color = FARBE.Creme, CanCollide = false },
		m
	)
	kugel(
		(cf * CFrame.new(0, 7.6, 0)).Position,
		0.6,
		{ Name = "Spitze", Color = FARBE.Gelaender, CanCollide = false },
		m
	)
	return m
end

local function bauRastplatz(parent: Instance)
	local K = Weltkarte.Knoten and Weltkarte.Knoten.VulkanFuss
	local strasse = Weltkarte.strasse("Vulkanstrasse")
	if not K or not strasse then
		return
	end
	-- Richtung der Straße am Knoten
	local punkte = strasse.punkte
	local bester, besterD = 2, math.huge
	for i = 2, #punkte - 1 do
		local d = (punkte[i].X - K.x) ^ 2 + (punkte[i].Z - K.z) ^ 2
		if d < besterD then
			bester, besterD = i, d
		end
	end
	local richtung = flach(punkte[bester + 1] - punkte[bester - 1]).Unit
	local seite = quer(richtung)
	local knoten = Vector3.new(K.x, 0, K.z)
	if seite:Dot(knoten - Vector3.new(V.x, 0, V.z)) < 0 then
		seite = -seite -- weg vom Vulkan, ins flache Land
	end
	-- Mitte des Rastplatzes: nahe am Knoten, aber weit genug neben jeder Straße und möglichst eben.
	-- Gesucht wird ringförmig um den Knoten, zuerst auf der Seite weg vom Vulkan.
	local grundWinkel = math.atan2(seite.Z, seite.X)
	local mitte = nil
	for abstand = 24, 56, 4 do
		for k = 0, 23 do
			local versatz = math.ceil(k / 2) * math.rad(15) * (if k % 2 == 0 then 1 else -1)
			local w = grundWinkel + versatz
			local p = knoten + Vector3.new(math.cos(w), 0, math.sin(w)) * abstand
			-- 10 (Platz mit Steinen) + 9 (halbe Fahrbahn + Rand) + 6: Strassen.luau glättet die
			-- S-Kurve am Spiralbeginn, die gebaute Fahrbahn liegt dort bis zu ~4 Studs neben Weltkarte
			if not Weltkarte.naechsteStrasse(p.X, p.Z, 10 + 9 + 6) then
				local h1, t1 = bodenSpanneKreis(p.X, p.Z, 10)
				if h1 - t1 < 2.5 and h1 - boden(K.x, K.z) < 6 then
					mitte = p
					break
				end
			end
		end
		if mitte then
			break
		end
	end
	if not mitte then
		return
	end
	-- Blickrichtung: lokales -Z zeigt zum Knoten (zur Straße)
	seite = flach(mitte - knoten).Unit
	local hoch, tief = bodenSpanneKreis(mitte.X, mitte.Z, 9)
	local oben = hoch + 0.1
	local m = modell("Rastplatz", parent)

	-- Kiesfläche
	zylinder(Vector3.new(mitte.X, (oben + tief - 0.6) / 2, mitte.Z), oben - (tief - 0.6), 18, {
		Name = "Kies",
		Color = FARBE.Kies,
		Material = Enum.Material.Pebble,
	}, m)
	-- lokales -Z zeigt zur Straße
	local boden0 = Vector3.new(mitte.X, oben, mitte.Z)
	local grund = CFrame.lookAt(boden0, boden0 - seite)

	picknickTisch(grund * CFrame.new(-2.5, 0, 1.5), m)

	-- Infotafel zur Straße hin
	do
		local tm = modell("Infotafel", m)
		local tafelCf = grund * CFrame.new(3.5, 0, -6.2)
		for _, s in { -1, 1 } do
			teil({
				Name = "Pfosten",
				Size = Vector3.new(0.5, 6, 0.5),
				CFrame = tafelCf * CFrame.new(s * 3.3, 2.5, 0),
				Color = FARBE.Holz,
				Material = Enum.Material.Wood,
			}, tm)
		end
		-- Vorderseite (lokal -Z) zeigt zur Straße
		local brett = teil({
			Name = "Tafel",
			Size = Vector3.new(6.4, 3.6, 0.3),
			CFrame = tafelCf * CFrame.new(0, 3.4, 0),
			Color = FARBE.Creme,
		}, tm)
		local text = "🌋 Puddingvulkan\nGipfel "
			.. tostring(math.floor(V.hRand + 0.5))
			.. " m · Gelee-See im Krater\nStraße bis oben, dann 40 Stufen zur Aussicht"
		schrift(brett, text, FARBE.SchildBlau, Enum.NormalId.Front, Enum.Font.GothamBold)
		schrift(brett, "Guten Aufstieg! 🍮", FARBE.SchildBlau, Enum.NormalId.Back)
		satteldach(tafelCf * CFrame.new(0, 5.5, 0), 7.4, 1.6, 0.8, FARBE.Dach, tm)
	end

	-- Mülleimer
	zylinder((grund * CFrame.new(5.5, 0.9, 3)).Position, 1.8, 1.4, { Name = "Muelleimer", Color = FARBE.Mint }, m)
	zylinder((grund * CFrame.new(5.5, 1.9, 3)).Position, 0.25, 1.6, { Name = "Deckel", Color = FARBE.Weiss }, m)

	-- ein paar Steine am Rand
	local rand = Random.new(350)
	for i = 1, 5 do
		local w = i / 5 * math.pi * 2 + rand:NextNumber(-0.2, 0.2)
		local p = mitte + Vector3.new(math.cos(w), 0, math.sin(w)) * 9.6
		local d = rand:NextNumber(1.4, 2.4)
		kugel(Vector3.new(p.X, boden(p.X, p.Z) + d * 0.2, p.Z), d, {
			Name = "Stein",
			Color = Color3.fromRGB(196, 190, 186),
			Material = Enum.Material.Rock,
		}, m)
	end

	table.insert(bau.wegpunkte, Vector3.new(mitte.X, oben + 0.5, mitte.Z) + seite * 5)
	table.insert(bau.wegpunkte, Vector3.new(mitte.X, oben + 0.5, mitte.Z) - seite * 5)
	hindernis(mitte.X, mitte.Z, 12)
	-- Der Rastplatz liegt auf Wiese: unter dem Kies kein hohes Gras (es würde durchwachsen)
	table.insert(bau.pflaster, { x0 = mitte.X - 9, x1 = mitte.X + 9, z0 = mitte.Z - 9, z1 = mitte.Z + 9 })
end

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------

function Puddingvulkan.bauen(ordner: Instance)
	bau = { teile = 0, lichter = 0, wegpunkte = {}, hindernisse = {}, parkplaetze = {}, pflaster = {} }
	local zone = ordnerNeu("Puddingvulkan", ordner)

	local ok, plan = pcall(Puddingvulkan.plan)
	if not ok then
		warn("[Puddingvulkan] Plan fehlgeschlagen: " .. tostring(plan))
		plan = nil
	end

	if plan then
		sicher("Parkplatz", function()
			bauParkplatz(plan, zone)
		end)
		sicher("Treppe", function()
			bauTreppe(plan, zone)
		end)
		sicher("Plattform", function()
			bauPlattform(plan, zone)
		end)
		sicher("Gleitschirm-Start", function()
			bauStartrampe(plan, zone)
		end)
	end
	sicher("Gelee-See", function()
		bauSee(zone)
	end)
	sicher("Sahnerand", function()
		bauSahnerand(plan, zone)
	end)
	sicher("Karamell", function()
		bauKaramellUndDampf(plan, zone)
	end)
	sicher("Rastplatz", function()
		bauRastplatz(zone)
	end)

	print(string.format("[Puddingvulkan] %d Teile, %d Lichter", bau.teile, bau.lichter))
	return {
		Briefkaesten = {},
		Parkplaetze = bau.parkplaetze,
		Wegpunkte = bau.wegpunkte,
		Hindernisse = bau.hindernisse,
		Pflaster = bau.pflaster,
		Teile = bau.teile,
		Lichter = bau.lichter,
	}
end

return Puddingvulkan
