-- Wackelwald: Baumhausdorf am Teich (Zone X4).
--
-- Was hier entsteht (die allgemeinen Waldbäume setzt später die Natur):
--   * fünf Riesenbäume mit Baumhäusern (runde Hütte um den Stamm, Pilzdach, runde Fenster),
--     Plattform mit Geländer, Leiter (unsichtbarer TrussPart zum Klettern) und Briefkasten
--   * Hängebrücken aus Planken und Seilen zwischen den Plattformen
--   * Lagerfeuer mit Sitzstämmen, Weg aus Holzscheiben vom Knoten "Dorf", Torbogen "Baumhausdorf"
--   * Holzsteg in den Teich mit Ruderboot (Tag "Schwimmt"), Seerosen und Schilf
--   * am Bach: Trittsteine, ein kleiner Angelsteg und Schilf
--   * große, niedliche Pilze
--
-- Alle Lagen werden aus Weltkarte (Teich, Bach, Straßen, Bodenhöhe) berechnet und im Test geprüft:
-- nichts steht im Teich oder Bach, was dort nicht hingehört.
--
-- API: Wackelwald.bauen(ordner: Folder) -> ZonenErgebnis
--      Wackelwald.plan() -> berechnete Lage von Bäumen, Brücken, Weg und Steg (für Tests)

local Wackelwald = {}

----------------------------------------------------------------------
-- Dienste und Daten
----------------------------------------------------------------------

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)

local OBEN = Vector3.yAxis
local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- dreht die Zylinder-Achse (X) nach oben

-- Riesenbäume: Lage, Plattform-Oberkante (absolut), Dachfarbe
local BAEUME = {
	{ name = "Eichenhaus", x = -612, z = -742, deck = 28.5 },
	{ name = "Buchenhaus", x = -630, z = -694, deck = 27.5 },
	{ name = "Ahornhaus", x = -608, z = -645, deck = 27 },
	{ name = "Moosnest", x = -566, z = -760, deck = 29 },
	{ name = "Teichblick", x = -592, z = -704, deck = 27.5 },
}
-- Hängebrücken zwischen den Bäumen (Nummern in BAEUME)
local BRUECKEN = { { 4, 1 }, { 1, 2 }, { 2, 3 }, { 1, 5 } }

local PLATTFORM_R = 9 -- Radius der Baumhaus-Plattform
local HUETTE_R = 5 -- Radius der runden Hütte
local HUETTE_H = 7
local FEUER = { x = -600, z = -672 }
local BRUECKE_BREITE = 4.2

-- Tasten-Parcours (Runde 6, Logik in src/server/Tastenpfad.luau): Start am Ahornhaus, über die Brücke zum
-- Buchenhaus, auf schwebenden Tasten (J E L L Y) hinüber zum Teichblick, über die Brücken zum Eichenhaus und
-- zum Moosnest, dort auf Tasten (H A R B O R) hinauf zur Leertaste (Ziel).
--   von, nach = Baum-Nummern (nach = nil: der Pfad führt vom Baum weg in Richtung winkel, Grad, 0 = +x)
--   bogen = so weit wölbt sich der Pfad zur Seite (Studs, + = links in Laufrichtung)
--   hoehen = Oberkante jeder Taste über dem Deck des Start-Baums
local TASTE = Vector3.new(4, 1.2, 4) -- Größe einer Taste (Tastenkappe)
local TASTEN_PFADE = {
	{ von = 2, nach = 5, bogen = -13, text = "JELLY", hoehen = { 1.2, 2.6, 1.6, 3.2, 1.4 } },
	{ von = 4, winkel = -20, laenge = 30, bogen = -6, text = "HARBOR", hoehen = { 1.4, 2.8, 4.2, 5.6, 7, 8.4 } },
}
local LEERTASTE = Vector3.new(12, 1.2, 4.5) -- Ziel: breite Leertaste nach dem letzten Pfad
local TASTEN_START = 3 -- Start am Ahornhaus (Baum-Nummer)
local TASTEN_REIHE = { 3, 2, 5, 1, 4 } -- Baumhäuser in der Reihenfolge des Parcours (Kontrollpunkte)

----------------------------------------------------------------------
-- Farben
----------------------------------------------------------------------

local FARBE = {
	Rinde = Color3.fromRGB(150, 104, 74),
	RindeDunkel = Color3.fromRGB(122, 84, 60),
	Holz = Color3.fromRGB(176, 124, 84),
	HolzHell = Color3.fromRGB(222, 180, 132),
	Planke = Color3.fromRGB(204, 160, 112),
	PlankeHell = Color3.fromRGB(226, 186, 140),
	Seil = Color3.fromRGB(236, 214, 172),
	Laub = {
		Color3.fromRGB(140, 206, 122),
		Color3.fromRGB(118, 188, 112),
		Color3.fromRGB(166, 218, 136),
		Color3.fromRGB(128, 198, 140),
	},
	Daecher = {
		Color3.fromRGB(255, 160, 180), -- Rosa
		Color3.fromRGB(196, 170, 240), -- Flieder
		Color3.fromRGB(255, 190, 120), -- Aprikose
		Color3.fromRGB(150, 200, 240), -- Himmelblau
		Color3.fromRGB(240, 120, 120), -- Fliegenpilz-Rot
	},
	Waende = {
		Color3.fromRGB(255, 241, 214),
		Color3.fromRGB(240, 248, 230),
		Color3.fromRGB(255, 232, 220),
		Color3.fromRGB(236, 240, 255),
		Color3.fromRGB(255, 246, 226),
	},
	Weiss = Color3.fromRGB(255, 255, 255),
	Creme = Color3.fromRGB(255, 248, 236),
	Fenster = Color3.fromRGB(190, 226, 255),
	Lampe = Color3.fromRGB(255, 226, 160),
	Metall = Color3.fromRGB(120, 128, 150),
	SchildBlau = Color3.fromRGB(64, 92, 150),
	Stein = Color3.fromRGB(176, 172, 168),
	SteinHell = Color3.fromRGB(206, 202, 196),
	Feuer = Color3.fromRGB(255, 150, 60),
	FeuerHell = Color3.fromRGB(255, 220, 110),
	Glut = Color3.fromRGB(255, 110, 50),
	Seerose = Color3.fromRGB(116, 184, 104),
	Bluete = Color3.fromRGB(255, 176, 210),
	Schilf = Color3.fromRGB(116, 168, 88),
	Kolben = Color3.fromRGB(130, 88, 60),
	Pilzstiel = Color3.fromRGB(255, 246, 228),
	Pilzhuete = {
		Color3.fromRGB(240, 96, 96),
		Color3.fromRGB(255, 150, 190),
		Color3.fromRGB(200, 160, 240),
		Color3.fromRGB(255, 180, 110),
	},
	Boot = Color3.fromRGB(150, 200, 240),
	Briefkasten = Color3.fromRGB(255, 120, 140),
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
	briefkaesten = {} :: { BasePart },
}

-- Führt eine Bau-Funktion aus. Ein Fehler wird gemeldet, der Rest wird trotzdem gebaut.
local function sicher(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		warn("[Wackelwald] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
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

-- Lampenkopf, der nachts leuchtet. Licht nur, wenn reichweite angegeben (Budget: 6 im Modul).
local function nachtlicht(p: BasePart, reichweite: number?, farbe: Color3?, helligkeit: number?)
	markiere(p, "Nachtlicht")
	if reichweite and bau.lichter < 6 then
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
		warn("[Wackelwald] Partikel: " .. tostring(fehler))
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

-- waagrecht senkrecht zu einer Richtung (nach links)
local function quer(richtung: Vector3): Vector3
	return Vector3.new(-richtung.Z, 0, richtung.X)
end

local function richtungAusWinkel(w: number): Vector3
	return Vector3.new(math.cos(w), 0, math.sin(w))
end

local function winkelAbstand(a: number, b: number): number
	return math.abs((a - b + math.pi) % (math.pi * 2) - math.pi)
end

-- Nächste Stelle am Bach: Abstand zur Bachmitte, Wasserspiegel dort, Index und Fließrichtung
local function bachNaechster(x: number, z: number)
	local bach = Weltkarte.Bach
	local bestD2, bestI, bestT = math.huge, 1, 0
	for i = 1, #bach - 1 do
		local a, b = bach[i], bach[i + 1]
		local vx, vz = b.X - a.X, b.Z - a.Z
		local l2 = vx * vx + vz * vz
		local t = 0
		if l2 > 1e-9 then
			t = math.clamp(((x - a.X) * vx + (z - a.Z) * vz) / l2, 0, 1)
		end
		local qx, qz = a.X + vx * t - x, a.Z + vz * t - z
		local d2 = qx * qx + qz * qz
		if d2 < bestD2 then
			bestD2, bestI, bestT = d2, i, t
		end
	end
	local a, b = bach[bestI], bach[math.min(bestI + 1, #bach)]
	local richtung = flach(b - a)
	richtung = if richtung.Magnitude > 1e-6 then richtung.Unit else Vector3.xAxis
	return math.sqrt(bestD2), a.Y + (b.Y - a.Y) * bestT, bestI, richtung
end

-- Abstand zum Teichufer (negativ = im Teich)
local function teichAbstand(x: number, z: number): number
	local T = Weltkarte.Teich
	return math.sqrt((x - T.x) ^ 2 + (z - T.z) ^ 2) - T.r
end

-- Abstand zum Straßenrand (riesig, wenn keine Straße in der Nähe)
local function strassenRand(x: number, z: number): number
	local s, d = Weltkarte.naechsteStrasse(x, z, 40)
	if not s then
		return math.huge
	end
	return d - s.breite / 2 - (if s.gehweg then 6 else 0)
end

-- tiefster und höchster Boden unter einem Kreis
local function bodenSpanneKreis(x: number, z: number, r: number)
	local hoch, tief = boden(x, z), boden(x, z)
	for ring = 1, 2 do
		local rr = r * ring / 2
		for i = 1, 8 * ring do
			local w = i / (8 * ring) * math.pi * 2
			local h = boden(x + math.cos(w) * rr, z + math.sin(w) * rr)
			hoch = math.max(hoch, h)
			tief = math.min(tief, h)
		end
	end
	return hoch, tief
end

----------------------------------------------------------------------
-- Plan: Bäume, Brücken, Weg, Steg (reine Rechnung, keine Instanzen)
----------------------------------------------------------------------

local planCache = nil

function Wackelwald.plan()
	if planCache then
		return planCache
	end
	local T = Weltkarte.Teich
	local teichMitte = Vector3.new(T.x, 0, T.z)
	local feuer = Vector3.new(FEUER.x, 0, FEUER.z)

	-- Bäume
	local baeume = {}
	for i, b in BAEUME do
		local mitte = Vector3.new(b.x, 0, b.z)
		local _, tief = bodenSpanneKreis(b.x, b.z, 4)
		table.insert(baeume, {
			nr = i,
			name = b.name,
			mitte = mitte,
			deck = b.deck,
			boden = tief,
			bruecken = {} :: { number }, -- Winkel der Brücken an dieser Plattform
		})
	end

	-- Brücken: Anfang und Ende an den Plattformrändern
	local bruecken = {}
	for _, paar in BRUECKEN do
		local a, b = baeume[paar[1]], baeume[paar[2]]
		local u = flach(b.mitte - a.mitte).Unit
		local von = a.mitte + u * (PLATTFORM_R - 0.6)
		local nach = b.mitte - u * (PLATTFORM_R - 0.6)
		table.insert(bruecken, {
			a = paar[1],
			b = paar[2],
			von = Vector3.new(von.X, a.deck, von.Z),
			nach = Vector3.new(nach.X, b.deck, nach.Z),
			richtung = u,
		})
		table.insert(a.bruecken, math.atan2(u.Z, u.X))
		table.insert(b.bruecken, math.atan2(-u.Z, -u.X))
	end

	-- Tasten-Parcours: Lage jeder Taste (Oberkante) auf einem Bogen von Plattformrand zu Plattformrand
	local tasten = {}
	local ziel = nil
	for pfadNr, pf in TASTEN_PFADE do
		local a = baeume[pf.von]
		local u, laenge
		if pf.nach then
			local d = flach(baeume[pf.nach].mitte - a.mitte)
			u, laenge = d.Unit, d.Magnitude - 2 * (PLATTFORM_R + 2.2)
		else
			u, laenge = richtungAusWinkel(math.rad(pf.winkel)), pf.laenge
		end
		local q = Vector3.new(u.Z, 0, -u.X) -- links in Laufrichtung (x = Osten, z = Süden)
		local von = a.mitte + u * (PLATTFORM_R + 2.2)
		local nach = von + u * laenge
		local stuetz = (von + nach) / 2 + q * (pf.bogen * 2) -- Bezier-Stützpunkt (Scheitel = bogen)
		local function kurve(t: number): Vector3
			return von:Lerp(stuetz, t):Lerp(stuetz:Lerp(nach, t), t)
		end
		-- gleich weit auseinander entlang des Bogens (nicht gleiche t: am Scheitel lägen sie sonst dichter)
		local proben, laengen = {}, { 0 }
		for i = 0, 64 do
			proben[i + 1] = kurve(i / 64)
			if i > 0 then
				laengen[i + 1] = laengen[i] + (proben[i + 1] - proben[i]).Magnitude
			end
		end
		local function beiLaenge(soll: number): number
			for i = 2, #laengen do
				if laengen[i] >= soll then
					local f = (soll - laengen[i - 1]) / math.max(1e-6, laengen[i] - laengen[i - 1])
					return (i - 2 + f) / 64
				end
			end
			return 1
		end
		local gesamt = laengen[#laengen]
		local n = #pf.hoehen
		for k = 1, n do
			local anteil = if pf.nach then (k - 0.5) / n else (k - 1) / math.max(1, n - 1)
			local t = beiLaenge(gesamt * anteil)
			local p = kurve(t)
			local weiter = kurve(math.min(1, t + 0.01))
			if t >= 0.99 then
				weiter = p + (p - kurve(t - 0.01))
			end
			table.insert(tasten, {
				pfad = pfadNr,
				nr = #tasten + 1,
				buchstabe = string.sub(pf.text, k, k),
				lage = Vector3.new(p.X, a.deck + pf.hoehen[k], p.Z), -- Mitte der Oberkante
				richtung = flach(weiter - p).Unit,
			})
		end
		-- Lücken im Geländer dort, wo der Pfad die Plattform verlässt bzw. erreicht (Richtung zur ersten/letzten Taste)
		local erste, letzte = tasten[#tasten - n + 1], tasten[#tasten]
		local zuErster = flach(erste.lage - a.mitte)
		table.insert(a.bruecken, math.atan2(zuErster.Z, zuErster.X))
		if pf.nach then
			local zuLetzter = flach(letzte.lage - baeume[pf.nach].mitte)
			table.insert(baeume[pf.nach].bruecken, math.atan2(zuLetzter.Z, zuLetzter.X))
		else
			-- Ziel: die Leertaste ein Stück hinter der letzten Taste, etwas höher
			local r = letzte.richtung
			local p = letzte.lage + r * (TASTE.Z / 2 + 2.2 + LEERTASTE.Z / 2) + Vector3.new(0, 1, 0)
			ziel = { lage = p, richtung = r }
		end
	end

	-- Leiter: möglichst zum Lagerfeuer, aber weg von Brücken, Wasser und Straße
	for _, b in baeume do
		local zuFeuer = flach(feuer - b.mitte)
		local wunsch = math.atan2(zuFeuer.Z, zuFeuer.X)
		b.leiter = wunsch
		for k = 0, 24 do
			local w = wunsch + math.ceil(k / 2) * math.rad(15) * (if k % 2 == 0 then 1 else -1)
			local frei = true
			for _, wb in b.bruecken do
				if winkelAbstand(w, wb) < math.rad(40) then
					frei = false
				end
			end
			local fuss = b.mitte + richtungAusWinkel(w) * (PLATTFORM_R + 3)
			if teichAbstand(fuss.X, fuss.Z) < 4 or bachNaechster(fuss.X, fuss.Z) < 12 then
				frei = false
			end
			if frei then
				b.leiter = w
				break
			end
		end
	end

	-- Weg aus Holzscheiben vom Knoten "Dorf" zum Lagerfeuer
	local dorf = Weltkarte.Knoten and Weltkarte.Knoten.Dorf
	local dorfPos = if dorf then Vector3.new(dorf.x, 0, dorf.z) else Vector3.new(-560, 0, -610)
	local wegRichtung = flach(feuer - dorfPos).Unit
	local wegStart = dorfPos + wegRichtung * 16
	-- so weit vom Straßenende weg, dass die Scheiben nicht auf der Fahrbahn liegen
	for _ = 1, 20 do
		if strassenRand(wegStart.X, wegStart.Z) > 2.5 then
			break
		end
		wegStart += wegRichtung * 1
	end
	local wegEnde = feuer - wegRichtung * 8

	-- Steg in den Teich: auf der Seite zum Lagerfeuer, landwärts dort beginnen, wo der Boden
	-- unter die Stegoberkante fällt
	local stegRichtung = flach(feuer - teichMitte).Unit -- vom Teich zum Land
	local stegOben = T.spiegel + 1.2
	local landAbstand = T.r + 1
	for d = T.r + 8, T.r - 4, -0.25 do
		local p = teichMitte + stegRichtung * d
		if boden(p.X, p.Z) <= stegOben - 0.35 then
			landAbstand = d
			break
		end
	end
	local stegInnen = math.max(T.r - 24, 10)

	planCache = {
		baeume = baeume,
		bruecken = bruecken,
		-- Tasten-Parcours: Tasten (Oberkante), Ziel (Leertaste), Start-Baum und Reihenfolge der Baumhäuser
		tasten = { tasten = tasten, ziel = ziel, start = TASTEN_START, reihe = TASTEN_REIHE, groesse = TASTE },
		feuer = Vector3.new(feuer.X, boden(feuer.X, feuer.Z), feuer.Z),
		weg = { von = wegStart, nach = wegEnde, richtung = wegRichtung },
		steg = {
			richtung = stegRichtung,
			oben = stegOben,
			land = teichMitte + stegRichtung * (landAbstand + 1),
			wasser = teichMitte + stegRichtung * stegInnen,
		},
		dorf = dorfPos,
	}
	return planCache
end

----------------------------------------------------------------------
-- Riesenbaum mit Baumhaus
----------------------------------------------------------------------

-- Rundes Geländer um mitte (y = Boden des Geländers). luecken: { { winkel, halbeBreite } } im Bogenmaß
local function ringGelaender(mitte: Vector3, radius: number, y: number, luecken, farbe: Color3, parent: Instance)
	-- Lücken nach Winkel sortieren und in freie Bögen umrechnen
	local liste = {}
	for _, l in luecken do
		table.insert(liste, { w = l[1] % (math.pi * 2), h = l[2] })
	end
	table.sort(liste, function(a, b)
		return a.w < b.w
	end)
	local boegen = {}
	if #liste == 0 then
		table.insert(boegen, { 0, math.pi * 2, true })
	else
		for i, l in liste do
			local naechste = liste[i % #liste + 1]
			local von = l.w + l.h
			local bis = naechste.w - naechste.h
			if i == #liste then
				bis += math.pi * 2
			end
			if bis - von > math.rad(8) then
				table.insert(boegen, { von, bis, false })
			end
		end
	end
	local hoehe = 3
	for _, bogen in boegen do
		local laenge = bogen[2] - bogen[1]
		local n = math.max(1, math.ceil(laenge / math.rad(30)))
		local vorher = nil
		local letzter = if bogen[3] then n - 1 else n
		for k = 0, letzter do
			local w = bogen[1] + laenge * k / n
			local fuss = Vector3.new(mitte.X + math.cos(w) * radius, y, mitte.Z + math.sin(w) * radius)
			zylinder(
				fuss + Vector3.new(0, hoehe / 2 - 0.2, 0),
				hoehe + 0.4,
				0.4,
				{ Name = "Pfosten", Color = farbe },
				parent
			)
			local kopf = fuss + Vector3.new(0, hoehe, 0)
			if vorher then
				stab(vorher, kopf, 0.34, { Name = "Handlauf", Color = FARBE.HolzHell }, parent)
				stab(vorher - Vector3.new(0, 1.5, 0), kopf - Vector3.new(0, 1.5, 0), 0.2, {
					Name = "Seil",
					Color = FARBE.Seil,
					CanCollide = false,
				}, parent)
			end
			vorher = kopf
		end
		if bogen[3] and vorher then
			-- geschlossener Ring: letzten mit erstem Pfosten verbinden
			local erster =
				Vector3.new(mitte.X + math.cos(bogen[1]) * radius, y + hoehe, mitte.Z + math.sin(bogen[1]) * radius)
			stab(vorher, erster, 0.34, { Name = "Handlauf", Color = FARBE.HolzHell }, parent)
		end
	end
end

local function briefkasten(fuss: Vector3, blick: Vector3, nr: number, parent: Instance): BasePart
	local m = modell("Briefkasten" .. nr, parent)
	zylinder(
		fuss + Vector3.new(0, 0.9, 0),
		3,
		0.45,
		{ Name = "Pfahl", Color = FARBE.Holz, Material = Enum.Material.Wood },
		m
	)
	local cf = CFrame.lookAt(fuss + Vector3.new(0, 2.65, 0), fuss + Vector3.new(0, 2.65, 0) + flach(blick))
	local kasten = teil({
		Name = "Briefkasten",
		Size = Vector3.new(2, 1.5, 2.6),
		CFrame = cf,
		Color = FARBE.Briefkasten,
	}, m)
	kasten:SetAttribute("HausNr", nr)
	-- runder Deckel und Fähnchen
	-- Deckel 0,1 kürzer als der Kasten: sonst liegen seine Stirnseiten genau auf Vorder- und Rückseite (Flackern)
	deko({
		Name = "Deckel",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(2.5, 2, 2),
		CFrame = cf * CFrame.new(0, 0.75, 0) * CFrame.Angles(0, math.rad(90), 0),
		Color = FARBE.Briefkasten,
	}, m)
	deko({
		Name = "Faehnchen",
		Size = Vector3.new(0.12, 1, 0.6),
		CFrame = cf * CFrame.new(1.06, 1.1, 0.4),
		Color = FARBE.Lampe,
	}, m)
	schrift(kasten, tostring(nr), FARBE.Weiss, Enum.NormalId.Front)
	return kasten
end

local function bauBaum(b, nr: number, parent: Instance, mitLicht: boolean)
	local m = modell(b.name, parent)
	local rand = Random.new(400 + nr * 17)
	local x, z = b.mitte.X, b.mitte.Z
	local yd = b.deck
	local g = b.boden
	local dach = FARBE.Daecher[(nr - 1) % #FARBE.Daecher + 1]
	local wand = FARBE.Waende[(nr - 1) % #FARBE.Waende + 1]
	local stammD = 6.6 + (nr % 3) * 0.4

	-- Stamm mit Wurzeln und Astloch
	local stammUnten, stammOben = g - 2, yd + 22
	zylinder(Vector3.new(x, (stammUnten + stammOben) / 2, z), stammOben - stammUnten, stammD, {
		Name = "Stamm",
		Color = FARBE.Rinde,
		Material = Enum.Material.Wood,
	}, m)
	for k = 1, 5 do
		local w = k / 5 * math.pi * 2 + rand:NextNumber(-0.2, 0.2)
		local d = richtungAusWinkel(w)
		local p = Vector3.new(x, 0, z) + d * (stammD / 2 + 1.2)
		local py = boden(p.X, p.Z)
		ellipsoid(
			CFrame.lookAt(Vector3.new(p.X, py + 0.5, p.Z), Vector3.new(p.X, py + 0.5, p.Z) + d)
				* CFrame.Angles(math.rad(-18), math.rad(90), 0),
			Vector3.new(6, 2.6, 2.4),
			{ Name = "Wurzel", Color = FARBE.RindeDunkel },
			m
		)
	end
	do
		local w = b.leiter + math.rad(150)
		local p = Vector3.new(x, g + 7, z) + richtungAusWinkel(w) * (stammD / 2 - 0.2)
		ellipsoid(
			CFrame.lookAt(p, p + richtungAusWinkel(w)),
			Vector3.new(1.4, 2, 0.8),
			{ Name = "Astloch", Color = Color3.fromRGB(70, 48, 36) },
			m
		)
	end

	-- Brennholzstapel am Stamm, neben der Leiter (fest: Bewohner laufen nicht knapp am Stamm vorbei)
	do
		local ds = richtungAusWinkel(b.leiter + math.pi / 2)
		local tang = quer(ds)
		local basis = Vector3.new(x, 0, z) + ds * (stammD / 2 + 1)
		local by = boden(basis.X, basis.Z) - 0.1
		for _, lage in { { -0.85, 0.45 }, { 0, 0.45 }, { 0.85, 0.45 }, { -0.42, 1.2 }, { 0.42, 1.2 }, { 0, 1.95 } } do
			local p = basis + ds * lage[1] + Vector3.new(0, by + lage[2], 0)
			stab(p - tang * 1.6, p + tang * 1.6, 0.9, {
				Name = "Brennholz",
				Color = if lage[2] > 1 then FARBE.Rinde else FARBE.RindeDunkel,
				Material = Enum.Material.Wood,
			}, m)
		end
	end

	-- Streben unter der Plattform
	for k = 0, 3 do
		local d = richtungAusWinkel(b.leiter + math.rad(45) + k * math.pi / 2)
		stab(
			Vector3.new(x, yd - 7, z) + d * (stammD / 2 - 0.3),
			Vector3.new(x, yd - 1.1, z) + d * (PLATTFORM_R - 2),
			0.9,
			{ Name = "Strebe", Color = FARBE.Holz, Material = Enum.Material.Wood },
			m
		)
	end

	-- Plattform mit farbiger Kante
	zylinder(Vector3.new(x, yd - 0.6, z), 1.2, PLATTFORM_R * 2, {
		Name = "Plattform",
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, m)
	zylinder(Vector3.new(x, yd - 1.0, z), 0.5, PLATTFORM_R * 2 + 0.5, {
		Name = "Kante",
		Color = dach,
		CanCollide = false,
	}, m)

	-- Runde Hütte um den Stamm mit Pilzdach
	zylinder(Vector3.new(x, yd + HUETTE_H / 2, z), HUETTE_H, HUETTE_R * 2, {
		Name = "Huette",
		Color = wand,
		Material = Enum.Material.WoodPlanks,
	}, m)
	for _, hy in { 0.2, HUETTE_H - 0.3 } do
		zylinder(Vector3.new(x, yd + hy, z), 0.4, HUETTE_R * 2 + 0.3, {
			Name = "Zierring",
			Color = FARBE.HolzHell,
			CanCollide = false,
		}, m)
	end
	local dachA, dachB = 7, 3 -- Halbachsen des Pilzdachs (waagrecht, senkrecht)
	local dachMitte = Vector3.new(x, yd + HUETTE_H + 0.8, z)
	ellipsoid(
		CFrame.new(dachMitte),
		Vector3.new(dachA * 2, dachB * 2, dachA * 2),
		{ Name = "Pilzdach", Color = dach },
		m
	)
	-- weiße Tupfen auf dem Dach (liegen auf der Oberfläche)
	for k = 1, 5 do
		local w = k / 5 * math.pi * 2 + nr
		local rho = if k % 2 == 0 then 4.4 else 2.6
		local d = richtungAusWinkel(w)
		local hy = dachB * math.sqrt(1 - (rho / dachA) ^ 2)
		local p = dachMitte + d * rho + Vector3.new(0, hy, 0)
		local n = (d * (rho / dachA ^ 2) + Vector3.new(0, hy / dachB ^ 2, 0)).Unit
		local tx = quer(d)
		ellipsoid(
			CFrame.fromMatrix(p, tx, n, tx:Cross(n)),
			Vector3.new(1.9, 0.4, 1.9),
			{ Name = "Tupfen", Color = FARBE.Weiss },
			m
		)
	end

	-- Tür zur Leiter hin, mit rundem Bogen, Namensschild und Laterne
	local dL = richtungAusWinkel(b.leiter)
	do
		local p = Vector3.new(x, yd + 2.1, z) + dL * (HUETTE_R + 0.05)
		local cf = CFrame.lookAt(p, p + dL)
		teil({
			Name = "Tuer",
			Size = Vector3.new(2.4, 4.2, 0.4),
			CFrame = cf,
			Color = FARBE.Holz,
			Material = Enum.Material.Wood,
			CanCollide = false,
		}, m)
		deko({
			Name = "Tuerbogen",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.4, 2.4, 2.4),
			CFrame = cf * CFrame.new(0, 2.1, 0) * CFrame.Angles(0, math.rad(90), 0),
			Color = FARBE.Holz,
			Material = Enum.Material.Wood,
		}, m)
		kugel(
			(cf * CFrame.new(0.75, 0, -0.25)).Position,
			0.35,
			{ Name = "Klinke", Color = FARBE.Lampe, CanCollide = false },
			m
		)
		local schild = deko({
			Name = "Namensschild",
			Size = Vector3.new(2.2, 0.7, 0.12),
			CFrame = cf * CFrame.new(0, 0.9, -0.26),
			Color = FARBE.Creme,
		}, m)
		schrift(schild, b.name, FARBE.SchildBlau, Enum.NormalId.Front)
		-- Laterne an einem kleinen Arm neben der Tür
		local seite = quer(dL)
		local arm0 = Vector3.new(x, yd + 5.4, z) + dL * (HUETTE_R - 0.2) + seite * 2
		local arm1 = arm0 + dL * 1.3
		stab(arm0, arm1, 0.2, { Name = "Arm", Color = FARBE.Metall, CanCollide = false }, m)
		local lampe =
			kugel(arm1 - Vector3.new(0, 0.7, 0), 0.9, { Name = "Laterne", Color = FARBE.Lampe, CanCollide = false }, m)
		nachtlicht(lampe, if mitLicht then 22 else nil)
		zylinder(
			arm1 - Vector3.new(0, 0.15, 0),
			0.25,
			1,
			{ Name = "Laternenhut", Color = FARBE.Metall, CanCollide = false },
			m
		)
	end

	-- runde Fenster (nicht über der Tür), unter einem ein Blumenkasten
	for k = 1, 3 do
		local d = richtungAusWinkel(b.leiter + k * math.pi / 2)
		local p = Vector3.new(x, yd + 4.2, z) + d * (HUETTE_R + 0.05)
		local cf = CFrame.lookAt(p, p + d) * CFrame.Angles(0, math.rad(90), 0)
		deko({
			Name = "Fensterrahmen",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.3, 2.7, 2.7),
			CFrame = cf,
			Color = FARBE.Weiss,
		}, m)
		local scheibe = deko({
			Name = "Fenster",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.38, 2.1, 2.1),
			CFrame = cf,
			Color = FARBE.Fenster,
			Material = Enum.Material.Glass,
			Transparency = 0.15,
		}, m)
		fensterLicht(scheibe)
		if k == 2 then
			local kp = Vector3.new(x, yd + 2.6, z) + d * (HUETTE_R + 0.5)
			local kcf = CFrame.lookAt(kp, kp + d)
			deko({ Name = "Blumenkasten", Size = Vector3.new(2.6, 0.6, 0.8), CFrame = kcf, Color = dach }, m)
			for f = -1, 1 do
				kugel((kcf * CFrame.new(f * 0.8, 0.5, 0)).Position, 0.6, {
					Name = "Blume",
					Color = FARBE.Pilzhuete[(f + nr) % #FARBE.Pilzhuete + 1],
					CanCollide = false,
				}, m)
			end
		end
	end

	-- Geländer mit Lücken für Brücken und Leiter
	local luecken = { { b.leiter, math.asin(1.7 / (PLATTFORM_R - 0.4)) } }
	for _, wb in b.bruecken do
		table.insert(luecken, { wb, math.asin((BRUECKE_BREITE / 2 + 0.5) / (PLATTFORM_R - 0.4)) })
	end
	ringGelaender(Vector3.new(x, 0, z), PLATTFORM_R - 0.4, yd, luecken, dach, m)

	-- Leiter: unsichtbarer TrussPart zum Klettern, sichtbare Holme und Sprossen
	do
		local fuss = Vector3.new(x, 0, z) + dL * (PLATTFORM_R + 1)
		local gl = boden(fuss.X, fuss.Z)
		-- Höhe muss ein Vielfaches von 2 sein: oben genau 1 über dem Deck, unten mind. 1 im Boden
		local hoehe = math.ceil((yd + 1 - (gl - 1)) / 2) * 2
		local unten = yd + 1 - hoehe
		local mitte = Vector3.new(fuss.X, unten + hoehe / 2, fuss.Z)
		teil({
			Name = "Kletterhilfe",
			Size = Vector3.new(2, hoehe, 2),
			CFrame = CFrame.lookAt(mitte, mitte + dL),
			Transparency = 1,
			CastShadow = false,
		}, m, "TrussPart")
		local s = quer(dL)
		local holmBasis = Vector3.new(fuss.X, 0, fuss.Z) + dL * 0.1
		for _, seite in { -1, 1 } do
			-- jeder Holm steckt an seiner eigenen Stelle im Boden (der Hang kann seitlich abfallen)
			local hp = holmBasis + s * (seite * 0.95)
			local hu = math.min(gl, boden(hp.X, hp.Z)) - 0.4
			local a = hp + Vector3.new(0, hu, 0)
			stab(a, a + Vector3.new(0, yd + 2.8 - hu, 0), 0.36, {
				Name = "Holm",
				Color = FARBE.Holz,
				Material = Enum.Material.Wood,
				CanCollide = false,
			}, m)
		end
		local y = gl + 1
		while y < yd - 0.2 do
			local mittelpunkt = holmBasis + Vector3.new(0, y, 0)
			stab(mittelpunkt - s * 0.95, mittelpunkt + s * 0.95, 0.26, {
				Name = "Sprosse",
				Color = FARBE.HolzHell,
				CanCollide = false,
			}, m)
			y += 1.5
		end
		-- Briefkasten neben dem Leiterfuß, Blick zum Weg
		local bk = Vector3.new(fuss.X, 0, fuss.Z) + dL * 1.5 + s * 3
		local kasten = briefkasten(Vector3.new(bk.X, boden(bk.X, bk.Z), bk.Z), dL, 200 + nr, m)
		table.insert(bau.briefkaesten, kasten)
		-- Wegpunkt für Bewohner: 5 Studs vor dem Leiterfuß, damit Leiter und Briefkasten nicht im Weg stehen
		local wp = Vector3.new(fuss.X, 0, fuss.Z) + dL * 5
		if teichAbstand(wp.X, wp.Z) > 3 and bachNaechster(wp.X, wp.Z) > 8 then
			table.insert(bau.wegpunkte, Vector3.new(wp.X, boden(wp.X, wp.Z) + 0.5, wp.Z))
		end
	end

	-- Krone: große Laubkugeln über der Hütte, ein paar rosa Blüten
	local kroneMitte = Vector3.new(x, yd + 24, z)
	kugel(kroneMitte, 26, {
		Name = "Krone",
		Color = FARBE.Laub[(nr % #FARBE.Laub) + 1],
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	}, m)
	for k = 1, 6 do
		local w = k / 6 * math.pi * 2 + rand:NextNumber(-0.25, 0.25)
		local p = kroneMitte + richtungAusWinkel(w) * 8.5 + Vector3.new(0, rand:NextNumber(-6, -2), 0)
		kugel(p, rand:NextNumber(15, 18), {
			Name = "Laub",
			Color = FARBE.Laub[(k + nr) % #FARBE.Laub + 1],
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		}, m)
	end
	for k = 1, 7 do
		local w = rand:NextNumber(0, math.pi * 2)
		local hoch = rand:NextNumber(-0.2, 0.8)
		local d = (richtungAusWinkel(w) * math.sqrt(1 - hoch * hoch) + Vector3.new(0, hoch, 0)).Unit
		kugel(kroneMitte + d * 12.6, 1.4, {
			Name = "Bluete",
			Color = FARBE.Bluete,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		}, m)
	end

	hindernis(x, z, 17)
end

----------------------------------------------------------------------
-- Hängebrücken
----------------------------------------------------------------------

-- Höhe der Lauffläche einer Brücke an der Stelle t (0..1): gerade Linie mit Durchhang
local function brueckenHoehe(br, t: number): number
	local laenge = flach(br.nach - br.von).Magnitude
	local durchhang = math.min(1.8, laenge * 0.055)
	return br.von.Y + (br.nach.Y - br.von.Y) * t - durchhang * 4 * t * (1 - t)
end

local function brueckenPunkt(br, t: number, seitlich: number, hoch: number): Vector3
	local p = br.von:Lerp(br.nach, t)
	local q = quer(br.richtung)
	return Vector3.new(p.X, brueckenHoehe(br, t) + hoch, p.Z) + q * seitlich
end

local function bauBruecke(br, nr: number, parent: Instance)
	local m = modell("Haengebruecke" .. nr, parent)
	local laenge = flach(br.nach - br.von).Magnitude
	local halb = BRUECKE_BREITE / 2

	-- Planken (begehbar), leicht abwechselnde Farben
	local n = math.max(2, math.ceil(laenge / 1.1))
	for i = 1, n do
		local t0, t1 = (i - 1) / n, i / n
		local a = brueckenPunkt(br, t0, 0, 0)
		local b = brueckenPunkt(br, t1, 0, 0)
		local x = (b - a).Unit
		local z = x:Cross(OBEN).Unit
		local y = z:Cross(x).Unit
		local mitte = (a + b) / 2 - y * 0.18 -- 0,03 unter der Linie: kein Flackern mit der Plattform
		teil({
			Name = "Planke",
			Size = Vector3.new((b - a).Magnitude * 0.9, 0.3, BRUECKE_BREITE),
			CFrame = CFrame.fromMatrix(mitte, x, y, z),
			Color = if i % 2 == 0 then FARBE.Planke else FARBE.PlankeHell,
			Material = Enum.Material.WoodPlanks,
		}, m)
	end
	-- unter den Planken: zwei Tragbalken, damit keine Lücke durchfällt
	local stuecke = 8
	for _, seite in { -1, 1 } do
		for k = 1, stuecke do
			local a = brueckenPunkt(br, (k - 1) / stuecke, seite * (halb - 0.5), -0.45)
			local b = brueckenPunkt(br, k / stuecke, seite * (halb - 0.5), -0.45)
			stab(a, b, 0.45, { Name = "Tragseil", Color = FARBE.Seil }, m)
		end
	end

	-- Pfosten an beiden Enden
	for _, t in { 0, 1 } do
		for _, seite in { -1, 1 } do
			local fuss = brueckenPunkt(br, t, seite * (halb + 0.25), 0)
			zylinder(
				fuss + Vector3.new(0, 1.6, 0),
				4.2,
				0.55,
				{ Name = "Brueckenpfosten", Color = FARBE.Holz, Material = Enum.Material.Wood },
				m
			)
			kugel(
				fuss + Vector3.new(0, 3.85, 0),
				0.75,
				{ Name = "Knauf", Color = FARBE.HolzHell, CanCollide = false },
				m
			)
		end
	end

	-- Handseile (hängen etwas stärker durch), senkrechte Hänger, unsichtbare Schutzwände
	for _, seite in { -1, 1 } do
		local vorher = nil
		for k = 0, stuecke do
			local t = k / stuecke
			local extra = 0.6 * 4 * t * (1 - t)
			local p = brueckenPunkt(br, t, seite * (halb + 0.25), 3.4 - extra)
			if vorher then
				stab(vorher, p, 0.28, { Name = "Handseil", Color = FARBE.Seil, CanCollide = false }, m)
				-- Schutzwand: hält Glibbs auf der Brücke (unsichtbar)
				local u0 = brueckenPunkt(br, (k - 1) / stuecke, seite * (halb + 0.35), 0)
				local u1 = brueckenPunkt(br, t, seite * (halb + 0.35), 0)
				local x = flach(u1 - u0).Unit
				local mitte = (u0 + u1) / 2 + Vector3.new(0, 1.6, 0)
				teil({
					Name = "Schutzwand",
					Size = Vector3.new((u1 - u0).Magnitude + 0.2, 3.4, 0.2),
					CFrame = CFrame.fromMatrix(mitte, x, OBEN),
					Transparency = 1,
					CanQuery = false,
					CastShadow = false,
				}, m)
			end
			if k > 0 and k < stuecke then
				local unten = brueckenPunkt(br, t, seite * (halb + 0.1), -0.3)
				stab(unten, p, 0.14, { Name = "Haenger", Color = FARBE.Seil, CanCollide = false }, m)
			end
			vorher = p
		end
	end

	-- kleine Laterne in der Mitte (nur Nachtlicht, kein echtes Licht)
	local mitte = brueckenPunkt(br, 0.5, halb + 0.25, 3.4 - 0.6)
	stab(mitte, mitte - Vector3.new(0, 0.8, 0), 0.08, { Name = "Schnur", Color = FARBE.Seil, CanCollide = false }, m)
	local lampe =
		kugel(mitte - Vector3.new(0, 1.2, 0), 0.8, { Name = "Laterne", Color = FARBE.Lampe, CanCollide = false }, m)
	nachtlicht(lampe, nil)

	-- Hindernis entlang der Brücke (die Natur soll hier keine Bäume durch die Planken wachsen lassen)
	for t = 0.25, 0.75, 0.25 do
		local p = brueckenPunkt(br, t, 0, 0)
		hindernis(p.X, p.Z, 6)
	end
end

----------------------------------------------------------------------
-- Lagerfeuer
----------------------------------------------------------------------

local function bauLagerfeuer(plan, parent: Instance)
	local m = modell("Lagerfeuer", parent)
	local f = plan.feuer
	local y = f.Y
	local rand = Random.new(77)

	-- Steinring
	for k = 1, 10 do
		local w = k / 10 * math.pi * 2
		local p = Vector3.new(f.X, 0, f.Z) + richtungAusWinkel(w) * 2.7
		kugel(Vector3.new(p.X, boden(p.X, p.Z) + 0.25, p.Z), rand:NextNumber(1.2, 1.6), {
			Name = "Stein",
			Color = if k % 2 == 0 then FARBE.Stein else FARBE.SteinHell,
			Material = Enum.Material.Rock,
		}, m)
	end
	-- Holzscheite (über Kreuz)
	for k = 0, 2 do
		local d = richtungAusWinkel(k * math.pi / 3)
		stab(
			Vector3.new(f.X, y + 0.4, f.Z) - d * 1.6,
			Vector3.new(f.X, y + 0.9, f.Z) + d * 1.6,
			0.7,
			{ Name = "Scheit", Color = FARBE.Holz, Material = Enum.Material.Wood, CanCollide = false },
			m
		)
	end
	-- Glut (leuchtet nachts, trägt das echte Licht) und Flammen (immer Neon)
	local glut = zylinder(Vector3.new(f.X, y + 0.3, f.Z), 0.4, 3.2, {
		Name = "Glut",
		Color = FARBE.Glut,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	}, m)
	nachtlicht(glut, 30, Color3.fromRGB(255, 170, 90), 2)
	for k, info in
		{ { 0, 2.2, 3.2, FARBE.Feuer }, { 0.5, 1.4, 2.2, FARBE.FeuerHell }, { -0.45, 1.2, 1.8, FARBE.FeuerHell } }
	do
		local versatz = richtungAusWinkel(k * 2.1) * info[1]
		ellipsoid(
			CFrame.new(Vector3.new(f.X, y + 0.9 + info[3] / 2, f.Z) + versatz),
			Vector3.new(info[2], info[3], info[2]),
			{ Name = "Flamme", Color = info[4], Material = Enum.Material.Neon, Transparency = 0.15, CastShadow = false },
			m
		)
	end
	-- Flammen- und Funkenpartikel
	partikelQuelle(CFrame.new(f.X, y + 1.2, f.Z), Vector3.new(1.6, 0.4, 1.6), m, function(e)
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, FARBE.FeuerHell),
			ColorSequenceKeypoint.new(0.5, FARBE.Feuer),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(120, 110, 110)),
		})
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.6),
			NumberSequenceKeypoint.new(0.5, 1.2),
			NumberSequenceKeypoint.new(1, 0.4),
		})
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		e.Lifetime = NumberRange.new(0.6, 1.1)
		e.Rate = 22
		e.Speed = NumberRange.new(2, 4)
		e.SpreadAngle = Vector2.new(10, 10)
		e.EmissionDirection = Enum.NormalId.Top
		e.LightEmission = 1
		e.LightInfluence = 0
	end)
	partikelQuelle(CFrame.new(f.X, y + 1.6, f.Z), Vector3.new(1, 0.4, 1), m, function(e)
		e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		e.Color = ColorSequence.new(FARBE.FeuerHell)
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(1, 0.05),
		})
		e.Lifetime = NumberRange.new(1, 2)
		e.Rate = 6
		e.Speed = NumberRange.new(4, 7)
		e.SpreadAngle = Vector2.new(25, 25)
		e.EmissionDirection = Enum.NormalId.Top
		e.Acceleration = Vector3.new(0, -2, 0)
		e.LightEmission = 1
		e.LightInfluence = 0
	end)

	-- Unsichtbarer Schutz um die Feuerstelle: niemand läuft durch die Flammen, und die Bewohner
	-- erkennen die Feuerstelle als Hindernis (ihr Strahltest sieht nur feste Teile)
	zylinder(Vector3.new(f.X, y + 3.5, f.Z), 9, 7.2, {
		Name = "Feuerschutz",
		Transparency = 1,
		CanTouch = false,
		CastShadow = false,
	}, m)

	-- Sitzstämme im Halbkreis (zum Teich hin offen, dort kommen Weg und Steg an) und ein Kochtopf
	for k = 0, 2 do
		local w = math.pi * 3 / 4 + k * math.pi / 4
		local d = richtungAusWinkel(w)
		local p = Vector3.new(f.X, 0, f.Z) + d * 6
		local py = boden(p.X, p.Z)
		local t = quer(d)
		stab(Vector3.new(p.X, py + 0.55, p.Z) - t * 2.2, Vector3.new(p.X, py + 0.55, p.Z) + t * 2.2, 1.6, {
			Name = "Sitzstamm",
			Color = FARBE.Rinde,
			Material = Enum.Material.Wood,
		}, m)
		for _, s in { -1, 1 } do
			-- helle Schnittflächen an den Enden
			stab(
				Vector3.new(p.X, py + 0.55, p.Z) + t * (s * 2.2),
				Vector3.new(p.X, py + 0.55, p.Z) + t * (s * 2.28),
				1.45,
				{ Name = "Schnitt", Color = FARBE.HolzHell, CanCollide = false },
				m
			)
		end
	end
	local kopf = Vector3.new(f.X, y + 4.2, f.Z)
	for k = 0, 2 do
		local d = richtungAusWinkel(k * math.pi * 2 / 3 + 0.4)
		stab(Vector3.new(f.X, y, f.Z) + d * 2.3, kopf + Vector3.new(0, 0.3, 0), 0.22, {
			Name = "Dreibein",
			Color = FARBE.Holz,
			CanCollide = false,
		}, m)
	end
	stab(kopf, kopf - Vector3.new(0, 0.9, 0), 0.08, { Name = "Kette", Color = FARBE.Metall, CanCollide = false }, m)
	zylinder(
		kopf - Vector3.new(0, 1.5, 0),
		1.1,
		1.4,
		{ Name = "Topf", Color = Color3.fromRGB(70, 70, 84), CanCollide = false },
		m
	)

	-- Wegpunkt auf der offenen Seite (Osten, zum Teich), nicht zwischen Steinen und Stämmen
	local wp = Vector3.new(f.X + 6.5, 0, f.Z + 1.5)
	table.insert(bau.wegpunkte, Vector3.new(wp.X, boden(wp.X, wp.Z) + 0.5, wp.Z))
	hindernis(f.X, f.Z, 10)
end

----------------------------------------------------------------------
-- Teich: Steg, Ruderboot, Seerosen, Schilf
----------------------------------------------------------------------

-- Schilfbüschel: einige Halme, zwei davon mit braunem Kolben. pos = Boden-Mitte
local function schilf(pos: Vector3, rand, parent: Instance)
	local m = modell("Schilf", parent)
	for k = 1, 5 do
		local versatz = Vector3.new(rand:NextNumber(-1.1, 1.1), 0, rand:NextNumber(-1.1, 1.1))
		local fuss = pos + versatz
		local hoehe = rand:NextNumber(4, 6.5)
		local spitze = fuss + Vector3.new(rand:NextNumber(-0.5, 0.5), hoehe, rand:NextNumber(-0.5, 0.5))
		stab(
			fuss - Vector3.new(0, 0.6, 0),
			spitze,
			0.22,
			{ Name = "Halm", Color = FARBE.Schilf, CanCollide = false, CanQuery = false },
			m
		)
		if k <= 2 then
			local richtung = (spitze - fuss).Unit
			stab(spitze - richtung * 1.9, spitze - richtung * 0.5, 0.55, {
				Name = "Kolben",
				Color = FARBE.Kolben,
				CanCollide = false,
				CanQuery = false,
			}, m)
		end
	end
	return m
end

-- Ruderboot als Model mit PrimaryPart (Tag "Schwimmt"). cf = Wasserlinie Mitte, Bug bei lokal -Z
local function ruderboot(cf: CFrame, parent: Instance): Model
	local m = modell("Ruderboot", parent)
	local rumpf = deko(
		{ Name = "Rumpf", Size = Vector3.new(2.6, 0.5, 6.4), CFrame = cf * CFrame.new(0, -0.15, 0), Color = FARBE.Boot },
		m
	)
	for _, s in { -1, 1 } do
		deko({
			Name = "Bordwand",
			Size = Vector3.new(0.3, 1.1, 6.4),
			CFrame = cf * CFrame.new(s * 1.35, 0.45, 0),
			Color = FARBE.Boot,
		}, m)
		deko({
			Name = "Reling",
			Size = Vector3.new(0.42, 0.2, 6.5),
			CFrame = cf * CFrame.new(s * 1.35, 1.05, 0),
			Color = FARBE.Weiss,
		}, m)
	end
	local heck = deko(
		{ Name = "Heck", Size = Vector3.new(3, 1.3, 0.3), CFrame = cf * CFrame.new(0, 0.4, 3.2), Color = FARBE.Weiss },
		m
	)
	schrift(heck, "Glibbi", FARBE.SchildBlau, Enum.NormalId.Back)
	ellipsoid(cf * CFrame.new(0, 0.35, -3.1), Vector3.new(2.95, 1.5, 3.2), { Name = "Bug", Color = FARBE.Boot }, m)
	for _, z in { -1.3, 1.6 } do
		deko({
			Name = "Sitzbank",
			Size = Vector3.new(2.4, 0.22, 0.8),
			CFrame = cf * CFrame.new(0, 0.7, z),
			Color = FARBE.HolzHell,
			Material = Enum.Material.WoodPlanks,
		}, m)
	end
	for _, s in { -1, 1 } do
		local a = (cf * CFrame.new(s * 0.5, 0.95, -2)).Position
		local b = (cf * CFrame.new(s * 0.9, 0.95, 2.4)).Position
		stab(
			a,
			b,
			0.18,
			{ Name = "Ruder", Color = FARBE.Holz, CanCollide = false, CanQuery = false, CanTouch = false },
			m
		)
		ellipsoid(
			CFrame.lookAt(b, b + (b - a)) * CFrame.new(0, 0, -0.6),
			Vector3.new(0.6, 0.12, 1.4),
			{ Name = "Ruderblatt", Color = FARBE.HolzHell },
			m
		)
	end
	m.PrimaryPart = rumpf
	pcall(function()
		(m :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
	markiere(m, "Schwimmt")
	return m
end

local function bauTeich(plan, parent: Instance)
	local m = modell("Teich", parent)
	local T = Weltkarte.Teich
	local S = plan.steg
	local rein = -S.richtung -- vom Land in den Teich
	local q = quer(rein)
	local rand = Random.new(545)

	-- Steg: Bohlen, Querkopf am Ende, Pfähle bis in den Teichgrund
	local laenge = flach(S.wasser - S.land).Magnitude
	local stegMitte = (S.land + S.wasser) / 2
	teil({
		Name = "Steg",
		Size = Vector3.new(laenge, 0.6, 5),
		CFrame = CFrame.fromMatrix(Vector3.new(stegMitte.X, S.oben - 0.3, stegMitte.Z), rein, OBEN),
		Color = FARBE.HolzHell,
		Material = Enum.Material.WoodPlanks,
	}, m)
	local kopfMitte = S.wasser + rein * 2.2 -- schließt ohne Überlappung an (kein Flackern)
	teil({
		Name = "Stegkopf",
		Size = Vector3.new(4.4, 0.62, 11),
		CFrame = CFrame.fromMatrix(Vector3.new(kopfMitte.X, S.oben - 0.31, kopfMitte.Z), rein, OBEN),
		Color = FARBE.Planke,
		Material = Enum.Material.WoodPlanks,
	}, m)
	local pfahlPunkte = {}
	local schritte = math.max(1, math.floor(laenge / 5))
	for k = 0, schritte do
		local p = S.land + rein * (laenge * k / schritte)
		table.insert(pfahlPunkte, { p + q * 2.3, 0 })
		table.insert(pfahlPunkte, { p - q * 2.3, 0 })
	end
	for _, s in { -1, 1 } do
		table.insert(pfahlPunkte, { kopfMitte + rein * 1.8 + q * (s * 5.2), 1.3 })
		table.insert(pfahlPunkte, { kopfMitte - rein * 1.8 + q * (s * 5.2), 1.3 })
	end
	for _, pp in pfahlPunkte do
		local p = pp[1]
		local unten = boden(p.X, p.Z) - 1.2
		local oben = S.oben + pp[2] - (if pp[2] > 0 then 0 else 0.6)
		-- nur Pfähle, die aus dem Boden ragen (am Ufer liegt der Steg schon auf)
		if oben - unten > 1.3 then
			zylinder(Vector3.new(p.X, (oben + unten) / 2, p.Z), oben - unten, if pp[2] > 0 then 0.9 else 0.7, {
				Name = if pp[2] > 0 then "Poller" else "Pfahl",
				Color = FARBE.Holz,
				Material = Enum.Material.Wood,
			}, m)
		end
	end
	-- Laterne am Stegkopf (echtes Licht)
	do
		local fuss = kopfMitte + rein * 1.4 - q * 4
		local fussY = S.oben
		zylinder(
			Vector3.new(fuss.X, fussY + 3, fuss.Z),
			6,
			0.35,
			{ Name = "Laternenpfahl", Color = FARBE.Holz, Material = Enum.Material.Wood },
			m
		)
		local arm = Vector3.new(fuss.X, fussY + 5.8, fuss.Z)
		stab(arm, arm + rein * 1.2, 0.18, { Name = "Arm", Color = FARBE.Metall, CanCollide = false }, m)
		local lampe = kugel(
			arm + rein * 1.2 - Vector3.new(0, 0.7, 0),
			1,
			{ Name = "Laterne", Color = FARBE.Lampe, CanCollide = false },
			m
		)
		nachtlicht(lampe, 26)
	end

	-- Ruderboot längs neben dem Stegkopf, mit Leine am Poller
	local bootMitte = kopfMitte + q * 7.4 - rein * 0.5
	local bootCf = CFrame.lookAt(
		Vector3.new(bootMitte.X, T.spiegel, bootMitte.Z),
		Vector3.new(bootMitte.X, T.spiegel, bootMitte.Z) + rein
	)
	ruderboot(bootCf, m)
	do
		local poller = kopfMitte + rein * 1.8 + q * 5.2
		local bug = (bootCf * CFrame.new(0, 1, -3.6)).Position
		stab(
			Vector3.new(poller.X, S.oben + 1.1, poller.Z),
			bug,
			0.12,
			{ Name = "Leine", Color = FARBE.Seil, CanCollide = false, CanQuery = false },
			m
		)
	end

	-- Seerosen (nicht beim Steg)
	local stegWinkel = math.atan2(-rein.Z, -rein.X)
	local mitte = Vector3.new(T.x, 0, T.z)
	local blueten = 0
	local gesetzt = 0
	for versuch = 1, 60 do
		if gesetzt >= 11 then
			break
		end
		local w = rand:NextNumber(0, math.pi * 2)
		local r = rand:NextNumber(8, T.r - 9)
		local p = mitte + richtungAusWinkel(w) * r
		if winkelAbstand(w, stegWinkel) > math.rad(38) and (p - bootMitte).Magnitude > 8 then
			gesetzt += 1
			local d = rand:NextNumber(2.6, 4.4)
			zylinder(Vector3.new(p.X, T.spiegel + 0.06, p.Z), 0.12, d, {
				Name = "Seerose",
				Color = FARBE.Seerose,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
			}, m)
			if versuch % 2 == 0 and blueten < 5 then
				blueten += 1
				local bm = p + Vector3.new(0, T.spiegel + 0.3, 0)
				kugel(bm, 0.55, { Name = "Bluetenmitte", Color = FARBE.Lampe, CanCollide = false }, m)
				for k = 1, 5 do
					local bw = k / 5 * math.pi * 2
					local bd = richtungAusWinkel(bw)
					ellipsoid(
						CFrame.lookAt(bm + bd * 0.45, bm + bd * 2) * CFrame.Angles(math.rad(30), 0, 0),
						Vector3.new(0.5, 0.25, 1),
						{ Name = "Bluetenblatt", Color = FARBE.Bluete },
						m
					)
				end
			end
		end
	end

	-- Schilf am Ufer (nicht am Steg, nicht an Bach-Ein- und -Auslauf)
	local buschel = 0
	for k = 0, 23 do
		if buschel >= 12 then
			break
		end
		local w = k / 24 * math.pi * 2 + rand:NextNumber(-0.08, 0.08)
		local p = mitte + richtungAusWinkel(w) * (T.r - 1.5 + rand:NextNumber(-1, 1.5))
		local bachD = bachNaechster(p.X, p.Z)
		if winkelAbstand(w, stegWinkel) > math.rad(25) and bachD > 9 and k % 2 == 0 then
			buschel += 1
			schilf(Vector3.new(p.X, boden(p.X, p.Z), p.Z), rand, m)
		end
	end

	-- Wegpunkt an Land vor dem Steg (nicht auf dem Steg: von dort ginge es seitlich ins Wasser)
	local vorSteg = S.land - rein * 2.5
	table.insert(bau.wegpunkte, Vector3.new(vorSteg.X, boden(vorSteg.X, vorSteg.Z) + 0.5, vorSteg.Z))
	for t = 0, 1, 0.5 do
		local p = S.land:Lerp(S.wasser, t)
		hindernis(p.X, p.Z, 4)
	end
end

----------------------------------------------------------------------
-- Bach: Trittsteine, Angelsteg, Schilf
----------------------------------------------------------------------

-- Bachpunkt, der (x, z) am nächsten liegt: Lage, Wasserspiegel, Fließrichtung
local function bachStelle(x: number, z: number)
	local _, spiegel, i, richtung = bachNaechster(x, z)
	local bach = Weltkarte.Bach
	local a, b = bach[i], bach[math.min(i + 1, #bach)]
	local p = (a + b) / 2
	return Vector3.new(p.X, 0, p.Z), spiegel, richtung
end

local function bauBach(plan, parent: Instance)
	local m = modell("Bach", parent)
	local rand = Random.new(808)
	local feuer = plan.feuer

	-- Trittsteine nördlich des Teichs (vom Moosnest hinüber zum anderen Ufer)
	do
		local p, spiegel, richtung = bachStelle(-527, -776)
		local q = quer(richtung)
		for _, o in { -12, -9.5, -6.8, -3.4, 0, 3.4, 6.8, 9.5, 12 } do
			local s = p + q * (o + rand:NextNumber(-0.3, 0.3)) + richtung * rand:NextNumber(-0.5, 0.5)
			local b = boden(s.X, s.Z)
			local oben = math.max(spiegel + 0.5, b + 0.35)
			local dm = rand:NextNumber(2.6, 3.1)
			-- Unterkante unter der tiefsten Stelle des Ufers unter dem Stein (Böschung)
			local tiefst = b
			for k = 0, 7 do
				local r = richtungAusWinkel(k * math.pi / 4) * (dm / 2)
				tiefst = math.min(tiefst, boden(s.X + r.X, s.Z + r.Z))
			end
			local unten = math.min(b - 0.8, tiefst - 0.4)
			zylinder(Vector3.new(s.X, (oben + unten) / 2, s.Z), oben - unten, dm, {
				Name = "Trittstein",
				Color = if math.abs(o) < 7 then FARBE.Stein else FARBE.SteinHell,
				Material = Enum.Material.Rock,
			}, m)
		end
		-- kein Wegpunkt hier: Bewohner können nicht über die Steine springen
	end

	-- Angelsteg am Ablauf des Teichs (auf der Dorfseite)
	do
		local p, spiegel, richtung = bachStelle(-533, -630)
		local q = quer(richtung)
		if q:Dot(flach(feuer - p)) < 0 then
			q = -q -- q zeigt zum Dorf (zum Land)
		end
		local oben = spiegel + 1.3
		local landD = 8
		for d = 14, 3, -0.25 do
			local s = p + q * d
			if boden(s.X, s.Z) <= oben - 0.3 then
				landD = d
				break
			end
		end
		local vonD, bisD = landD + 0.8, 1.5
		local mitte = p + q * ((vonD + bisD) / 2)
		local laenge = vonD - bisD
		teil({
			Name = "Angelsteg",
			Size = Vector3.new(laenge, 0.5, 3.2),
			CFrame = CFrame.fromMatrix(Vector3.new(mitte.X, oben - 0.25, mitte.Z), -q, OBEN),
			Color = FARBE.HolzHell,
			Material = Enum.Material.WoodPlanks,
		}, m)
		for _, s in { -1, 1 } do
			for _, d in { bisD + 0.4, (vonD + bisD) / 2 } do
				local pp = p + q * d + richtung * (s * 1.3)
				local unten = boden(pp.X, pp.Z) - 1
				zylinder(Vector3.new(pp.X, (oben - 0.5 + unten) / 2, pp.Z), oben - 0.5 - unten, 0.5, {
					Name = "Pfahl",
					Color = FARBE.Holz,
					Material = Enum.Material.Wood,
				}, m)
			end
		end
		-- Angel mit Schnur und Schwimmer, Eimer
		local griff = p + q * (bisD + 1) + richtung * 1 + Vector3.new(0, oben + 0.3, 0)
		local spitze = p - q * 3 + richtung * 1.5 + Vector3.new(0, oben + 4.5, 0)
		stab(griff, spitze, 0.16, { Name = "Angelrute", Color = FARBE.Holz, CanCollide = false }, m)
		local schwimmer = Vector3.new(spitze.X, spiegel + 0.15, spitze.Z) - q * 1.2
		stab(
			spitze,
			schwimmer,
			0.06,
			{ Name = "Angelschnur", Color = FARBE.Weiss, CanCollide = false, CanQuery = false },
			m
		)
		kugel(schwimmer, 0.5, { Name = "Schwimmer", Color = Color3.fromRGB(240, 80, 80), CanCollide = false }, m)
		zylinder(p + q * (bisD + 1.8) - richtung * 0.9 + Vector3.new(0, oben + 0.55, 0), 1.1, 1.2, {
			Name = "Eimer",
			Color = Color3.fromRGB(150, 200, 240),
			CanCollide = false,
		}, m)
		local landEnde = p + q * (vonD + 1.5)
		table.insert(bau.wegpunkte, Vector3.new(landEnde.X, boden(landEnde.X, landEnde.Z) + 0.5, landEnde.Z))
		hindernis(mitte.X, mitte.Z, 5)
	end

	-- Wehr unterhalb des Teichs (Runde 6): Bohlenwand quer über den Bach, staut Teich und Bach im Dorf auf
	-- Weltkarte.BACH.stau; unterhalb fällt das Wasser über die Kante auf den alten Stand
	do
		local B = Weltkarte.BACH
		local i = B.wehrIndex
		local bach = Weltkarte.Bach
		if type(i) == "number" and bach[i] and bach[i + 1] then
			local a, b = bach[i], bach[i + 1]
			local mitte = Vector3.new((a.X + b.X) / 2, 0, (a.Z + b.Z) / 2)
			local richtung = flach(b - a).Unit
			local q = quer(richtung)
			local breit = B.breite + 6
			local oben = B.stau + 0.3
			local unten = B.stau - 5.2 -- reicht bis unter das Bachbett (4,5 unter dem Spiegel)
			teil({
				Name = "Wehr",
				Size = Vector3.new(breit, oben - unten, 0.8),
				CFrame = CFrame.fromMatrix(Vector3.new(mitte.X, (oben + unten) / 2, mitte.Z), q, OBEN),
				Color = FARBE.Holz,
				Material = Enum.Material.WoodPlanks,
			}, m)
			teil({
				Name = "WehrKante",
				Size = Vector3.new(breit + 0.4, 0.4, 1.2),
				CFrame = CFrame.fromMatrix(Vector3.new(mitte.X, oben + 0.2, mitte.Z), q, OBEN),
				Color = FARBE.HolzHell,
				Material = Enum.Material.Wood,
			}, m)
			for _, d in { -breit / 2, -breit / 6, breit / 6, breit / 2 } do
				local pp = mitte + q * d
				zylinder(Vector3.new(pp.X, (oben + 0.8 + unten) / 2, pp.Z), oben + 0.8 - unten, 0.6, {
					Name = "WehrPfahl",
					Color = FARBE.Holz,
					Material = Enum.Material.Wood,
				}, m)
			end
			hindernis(mitte.X, mitte.Z, breit / 2)
		end
	end

	-- Schilf an den Bachufern im Wald (abwechselnd links und rechts)
	local bach = Weltkarte.Bach
	local seite = 1
	local zaehler = 0
	for i = 1, #bach - 1, 9 do
		local a, b = bach[i], bach[i + 1]
		local zone = Weltkarte.zoneAn(a.X, a.Z)
		if zone and zone.id == "Wackelwald" and teichAbstand(a.X, a.Z) > 8 and zaehler < 8 then
			local richtung = flach(b - a)
			if richtung.Magnitude > 0.01 then
				local q = quer(richtung.Unit)
				local s = Vector3.new(a.X, 0, a.Z) + q * (seite * 6.2)
				local frei = strassenRand(s.X, s.Z) > 6
					and (s - Vector3.new(-527, 0, -776)).Magnitude > 16
					and (s - Vector3.new(-533, 0, -630)).Magnitude > 12
				if frei then
					zaehler += 1
					schilf(Vector3.new(s.X, boden(s.X, s.Z), s.Z), rand, m)
					seite = -seite
				end
			end
		end
	end
end

----------------------------------------------------------------------
-- Weg, Torbogen, Laternen, Pilze
----------------------------------------------------------------------

-- Abstand eines Punkts zur Strecke a-b (waagrecht)
local function streckenAbstand(p: Vector3, a: Vector3, b: Vector3): number
	local ab = flach(b - a)
	local l2 = ab:Dot(ab)
	local t = if l2 > 1e-9 then math.clamp(flach(p - a):Dot(ab) / l2, 0, 1) else 0
	return flach(p - (a + ab * t)).Magnitude
end

local function laternenPfahl(fuss: Vector3, parent: Instance, licht: boolean)
	local m = modell("Laterne", parent)
	zylinder(
		fuss + Vector3.new(0, 2.6, 0),
		5.8,
		0.45,
		{ Name = "Pfahl", Color = FARBE.Holz, Material = Enum.Material.Wood },
		m
	)
	local arm = fuss + Vector3.new(0, 5.2, 0)
	stab(arm, arm + Vector3.new(1.2, 0, 0), 0.18, { Name = "Arm", Color = FARBE.Metall, CanCollide = false }, m)
	local lampe =
		kugel(arm + Vector3.new(1.2, -0.7, 0), 0.9, { Name = "Laterne", Color = FARBE.Lampe, CanCollide = false }, m)
	nachtlicht(lampe, if licht then 24 else nil)
	zylinder(arm + Vector3.new(1.2, -0.15, 0), 0.25, 1, { Name = "Hut", Color = FARBE.Metall, CanCollide = false }, m)
end

local function bauWegUndSchild(plan, parent: Instance)
	local m = modell("Weg", parent)
	local W = plan.weg
	local q = quer(W.richtung)
	local rand = Random.new(911)
	local laenge = flach(W.nach - W.von).Magnitude
	local n = math.max(2, math.floor(laenge / 2.9))
	for k = 0, n do
		local p = W.von:Lerp(W.nach, k / n) + q * (math.sin(k * 1.3) * 0.7)
		if teichAbstand(p.X, p.Z) > 2 and strassenRand(p.X, p.Z) > 1.5 then
			local b = boden(p.X, p.Z)
			zylinder(Vector3.new(p.X, b - 0.15, p.Z), 0.55, rand:NextNumber(2.3, 2.9), {
				Name = "Holzscheibe",
				Color = if k % 2 == 0 then FARBE.HolzHell else FARBE.PlankeHell,
				Material = Enum.Material.Wood,
			}, m)
			if k % 2 == 0 then
				table.insert(bau.wegpunkte, Vector3.new(p.X, b + 0.5, p.Z))
			end
			if k % 3 == 0 then
				hindernis(p.X, p.Z, 2.5)
			end
		end
	end

	-- Laternen am Weg (abwechselnd links und rechts)
	for i, t in { 0.35, 0.72 } do
		local p = W.von:Lerp(W.nach, t) + q * (if i % 2 == 0 then 3.2 else -3.2)
		laternenPfahl(Vector3.new(p.X, boden(p.X, p.Z) - 0.3, p.Z), m, false)
	end

	-- Torbogen "Baumhausdorf" am Anfang des Wegs
	local tor = modell("Torbogen", m)
	local fuesse = {}
	for _, s in { -1, 1 } do
		local p = W.von + q * (s * 3.6)
		local b = boden(p.X, p.Z)
		zylinder(
			Vector3.new(p.X, b + 3.6, p.Z),
			8.6,
			0.95,
			{ Name = "Torpfosten", Color = FARBE.Rinde, Material = Enum.Material.Wood },
			tor
		)
		table.insert(fuesse, Vector3.new(p.X, b + 7.8, p.Z))
	end
	local links, rechts = fuesse[1], fuesse[2]
	local bogenPunkte = {}
	for k = 0, 6 do
		local t = k / 6
		local p = links:Lerp(rechts, t) + Vector3.new(0, 1.6 * math.sin(t * math.pi), 0)
		table.insert(bogenPunkte, p)
		if k > 0 then
			stab(bogenPunkte[k], p, 0.8, { Name = "Bogen", Color = FARBE.Rinde, Material = Enum.Material.Wood }, tor)
		end
		if k % 2 == 1 then
			kugel(
				p + Vector3.new(0, 0.5, 0),
				1.3,
				{ Name = "Blattbuendel", Color = FARBE.Laub[k % #FARBE.Laub + 1], CanCollide = false },
				tor
			)
		end
	end
	local schildMitte = (links + rechts) / 2 + Vector3.new(0, -0.9, 0)
	local schild = teil({
		Name = "Torschild",
		Size = Vector3.new(6.2, 1.5, 0.3),
		CFrame = CFrame.fromMatrix(schildMitte, flach(rechts - links).Unit, OBEN),
		Color = FARBE.Creme,
		CanCollide = false,
	}, tor)
	schrift(schild, "🌲 Baumhausdorf 🌲", FARBE.SchildBlau, Enum.NormalId.Front)
	schrift(schild, "🌲 Baumhausdorf 🌲", FARBE.SchildBlau, Enum.NormalId.Back)
	for i, f in fuesse do
		local lampe = kugel(f + Vector3.new(0, -1.6, 0) + q * (if i == 1 then 0.9 else -0.9), 0.8, {
			Name = "Torlaterne",
			Color = FARBE.Lampe,
			CanCollide = false,
		}, tor)
		nachtlicht(lampe, if i == 1 then 24 else nil)
	end
	hindernis(W.von.X, W.von.Z, 5)
end

-- Großer, niedlicher Pilz. pos = Boden-Mitte
local function pilz(pos: Vector3, hoehe: number, dicke: number, farbe: Color3, rand, parent: Instance)
	local m = modell("Pilz", parent)
	zylinder(
		pos + Vector3.new(0, (hoehe - 0.5) / 2, 0),
		hoehe + 0.5,
		dicke,
		{ Name = "Stiel", Color = FARBE.Pilzstiel },
		m
	)
	local hutBreite = dicke * 2.8
	local hutHoehe = dicke * 1.2
	local hutMitte = pos + Vector3.new(0, hoehe, 0)
	ellipsoid(CFrame.new(hutMitte), Vector3.new(hutBreite, hutHoehe, hutBreite), { Name = "Hut", Color = farbe }, m)
	local a, b = hutBreite / 2, hutHoehe / 2
	for k = 1, (if dicke > 2 then 4 else 2) do
		local w = rand:NextNumber(0, math.pi * 2)
		local rho = a * rand:NextNumber(0.25, 0.6)
		local d = richtungAusWinkel(w)
		local hy = b * math.sqrt(1 - (rho / a) ^ 2)
		local p = hutMitte + d * rho + Vector3.new(0, hy, 0)
		local n = (d * (rho / (a * a)) + Vector3.new(0, hy / (b * b), 0)).Unit
		local tx = quer(d)
		ellipsoid(
			CFrame.fromMatrix(p, tx, n, tx:Cross(n)),
			Vector3.new(dicke * 0.6, 0.2, dicke * 0.6),
			{ Name = "Tupfen", Color = FARBE.Weiss },
			m
		)
	end
end

----------------------------------------------------------------------
-- Tasten-Parcours (Runde 6): schwebende Tasten zwischen den Baumhäusern, Start und Ziel
----------------------------------------------------------------------

-- Pastellfarben der Tastenkappen (Kappe, Rand darunter etwas dunkler)
local TASTEN_FARBEN = {
	Color3.fromRGB(255, 196, 214),
	Color3.fromRGB(196, 226, 255),
	Color3.fromRGB(255, 232, 170),
	Color3.fromRGB(200, 240, 196),
	Color3.fromRGB(226, 204, 255),
	Color3.fromRGB(255, 210, 176),
}

-- Eine Taste: Sockel (mit Kollision, Tag TastenTaste) und eine etwas kleinere Kappe mit Buchstaben darauf.
-- lage = Mitte der Oberkante, richtung = Laufrichtung. Liefert den Sockel.
local function taste(name: string, lage: Vector3, richtung: Vector3, groesse: Vector3, farbe: Color3, text: string, m)
	local mitte = lage - Vector3.new(0, groesse.Y / 2, 0)
	local cf = CFrame.lookAt(mitte, mitte + richtung)
	local sockel = teil({
		Name = name,
		Size = groesse,
		CFrame = cf,
		Color = farbe:Lerp(Color3.new(0, 0, 0), 0.25),
		Material = Enum.Material.SmoothPlastic,
	}, m)
	-- Die Kappe hängt am Sockel: Der eigene Bildschirm drückt beide zusammen hinunter (src/client/Tastenpfad.luau)
	local kappe = deko({
		Name = "Kappe",
		Size = Vector3.new(groesse.X - 0.5, 0.12, groesse.Z - 0.5),
		CFrame = cf * CFrame.new(0, groesse.Y / 2 + 0.06, 0),
		Color = farbe,
		Material = Enum.Material.SmoothPlastic,
	}, m)
	kappe.Parent = sockel
	if text ~= "" then
		schrift(kappe, text, Color3.fromRGB(70, 60, 96), Enum.NormalId.Top)
	end
	return sockel
end

local function bauTastenpfad(plan, parent: Instance)
	local T = plan.tasten
	if not T then
		return
	end
	local m = modell("TastenParcours", parent)
	for i, k in T.tasten do
		local farbe = TASTEN_FARBEN[(i - 1) % #TASTEN_FARBEN + 1]
		local sockel = taste("Taste", k.lage, k.richtung, T.groesse, farbe, k.buchstabe, m)
		sockel:SetAttribute("Nr", k.nr)
		sockel:SetAttribute("Pfad", k.pfad)
		sockel:SetAttribute("Buchstabe", k.buchstabe)
		markiere(sockel, "TastenTaste")
		hindernis(k.lage.X, k.lage.Z, 7) -- keine Waldbäume in die Tasten
	end
	-- Ziel: breite Leertaste mit Zielfahne
	local z = T.ziel
	if z then
		local ziel = taste("Leertaste", z.lage, z.richtung, LEERTASTE, Color3.fromRGB(255, 255, 255), "ZIEL", m)
		ziel:SetAttribute("Nr", #T.tasten + 1)
		markiere(ziel, "TastenTaste")
		markiere(ziel, "TastenZiel")
		hindernis(z.lage.X, z.lage.Z, 9)
		local q = quer(z.richtung)
		local fuss = z.lage + q * (LEERTASTE.X / 2 - 0.6)
		zylinder(fuss + Vector3.new(0, 3, 0), 6, 0.3, { Name = "Fahnenstange", Color = FARBE.Weiss }, m)
		local fahne = deko({
			Name = "Zielfahne",
			Size = Vector3.new(0.1, 1.6, 2.6),
			CFrame = CFrame.lookAt(fuss + Vector3.new(0, 5.1, 0), fuss + Vector3.new(0, 5.1, 0) + q)
				* CFrame.new(0, 0, -1.35)
				* CFrame.Angles(0, math.rad(90), 0),
			Color = Color3.fromRGB(255, 120, 160),
		}, m)
		schrift(fahne, "ZIEL", FARBE.Weiss, Enum.NormalId.Right)
		schrift(fahne, "ZIEL", FARBE.Weiss, Enum.NormalId.Left)
	end
	-- Start am Ahornhaus: Start-Taste neben der Brücke zum Buchenhaus, mit Schild (Prompt: Tastenpfad.luau)
	local b = plan.baeume[T.start]
	if b then
		local zuNaechstem = flach(plan.baeume[T.reihe[2]].mitte - b.mitte).Unit
		local w = math.atan2(zuNaechstem.Z, zuNaechstem.X) + math.rad(32)
		local d = richtungAusWinkel(w)
		local lage = b.mitte + d * (PLATTFORM_R - 2.2) + Vector3.new(0, b.deck + 0.9, 0)
		local start =
			taste("StartTaste", lage, -d, Vector3.new(2.6, 0.9, 2.6), Color3.fromRGB(140, 220, 160), "START", m)
		start:SetAttribute("Baum", T.start)
		markiere(start, "TastenStart")
		local schild = deko({
			Name = "ParcoursSchild",
			Size = Vector3.new(4.2, 1.6, 0.2),
			CFrame = CFrame.lookAt(lage + d * 1.6 + Vector3.new(0, 2.2, 0), lage + Vector3.new(0, 2.2, 0)),
			Color = FARBE.Weiss,
		}, m)
		schrift(schild, "⌨ Tasten-Parcours", Color3.fromRGB(70, 60, 96), Enum.NormalId.Front)
	end
end

local function bauPilze(plan, parent: Instance)
	local m = modell("Pilze", parent)
	local rand = Random.new(2024)
	local gesetzt = {}
	local function frei(p: Vector3, abstand: number): boolean
		if teichAbstand(p.X, p.Z) < 5 or bachNaechster(p.X, p.Z) < 13 or strassenRand(p.X, p.Z) < 6 then
			return false
		end
		for _, b in plan.baeume do
			if flach(p - b.mitte).Magnitude < 8 then
				return false
			end
			local fuss = b.mitte + richtungAusWinkel(b.leiter) * (PLATTFORM_R + 2)
			if flach(p - fuss).Magnitude < 5 then
				return false
			end
		end
		if flach(p - plan.feuer).Magnitude < 10 then
			return false
		end
		if streckenAbstand(p, plan.weg.von, plan.weg.nach) < 4 then
			return false
		end
		if streckenAbstand(p, plan.steg.land, plan.steg.wasser) < 6 then
			return false
		end
		-- nicht auf die Wege der Bewohner (Strecken zwischen nahen Wegpunkten)
		for i, a in bau.wegpunkte do
			for k = i + 1, #bau.wegpunkte do
				local b = bau.wegpunkte[k]
				if flach(b - a).Magnitude < 48 and streckenAbstand(p, a, b) < 4 then
					return false
				end
			end
		end
		for _, g in gesetzt do
			if flach(p - g).Magnitude < abstand then
				return false
			end
		end
		return true
	end
	local gross = 0
	for _ = 1, 200 do
		if gross >= 4 then
			break
		end
		local p = Vector3.new(rand:NextNumber(-648, -570), 0, rand:NextNumber(-772, -628))
		if frei(p, 14) then
			gross += 1
			table.insert(gesetzt, p)
			local farbe = FARBE.Pilzhuete[(gross - 1) % #FARBE.Pilzhuete + 1]
			pilz(
				Vector3.new(p.X, boden(p.X, p.Z) - 0.2, p.Z),
				rand:NextNumber(4.5, 6.5),
				rand:NextNumber(2.3, 3),
				farbe,
				rand,
				m
			)
			hindernis(p.X, p.Z, 4)
			-- zwei kleine Pilze daneben
			for k = 1, 2 do
				local w = rand:NextNumber(0, math.pi * 2)
				local kp = p + richtungAusWinkel(w) * rand:NextNumber(3.2, 4.5)
				if frei(kp, 2.5) then
					table.insert(gesetzt, kp)
					pilz(
						Vector3.new(kp.X, boden(kp.X, kp.Z) - 0.1, kp.Z),
						rand:NextNumber(1.6, 2.6),
						rand:NextNumber(0.9, 1.4),
						FARBE.Pilzhuete[(gross + k) % #FARBE.Pilzhuete + 1],
						rand,
						m
					)
				end
			end
		end
	end
end

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------

function Wackelwald.bauen(ordner: Instance)
	bau = { teile = 0, lichter = 0, wegpunkte = {}, hindernisse = {}, parkplaetze = {}, briefkaesten = {} }
	local zone = ordnerNeu("Wackelwald", ordner)

	local ok, plan = pcall(Wackelwald.plan)
	if not ok then
		warn("[Wackelwald] Plan fehlgeschlagen: " .. tostring(plan))
		return { Briefkaesten = {}, Parkplaetze = {}, Wegpunkte = {}, Hindernisse = {}, Teile = 0, Lichter = 0 }
	end

	local dorf = modell("Baumhausdorf", zone)
	for i, b in plan.baeume do
		sicher("Baum " .. b.name, function()
			bauBaum(b, i, dorf, i <= 3)
		end)
	end
	for i, br in plan.bruecken do
		sicher("Brücke " .. i, function()
			bauBruecke(br, i, dorf)
		end)
	end
	sicher("Lagerfeuer", function()
		bauLagerfeuer(plan, dorf)
	end)
	-- Wegpunkt auf der Lichtung zwischen Eichenhaus, Buchenhaus und Teichblick: verbindet die
	-- Baumhäuser im Norden mit dem Dorfplatz (Bewohner gehen sonst am Teichblick-Stamm vorbei)
	sicher("Lichtung", function()
		local b1, b2, b5 = plan.baeume[1], plan.baeume[2], plan.baeume[5]
		if b1 and b2 and b5 then
			local p = (b1.mitte + b2.mitte + b5.mitte) / 3
			table.insert(bau.wegpunkte, Vector3.new(p.X, boden(p.X, p.Z) + 0.5, p.Z))
			hindernis(p.X, p.Z, 5)
		end
	end)
	sicher("Teich", function()
		bauTeich(plan, zone)
	end)
	sicher("Bach", function()
		bauBach(plan, zone)
	end)
	sicher("Weg", function()
		bauWegUndSchild(plan, zone)
	end)
	sicher("Pilze", function()
		bauPilze(plan, zone)
	end)
	sicher("Tasten-Parcours", function()
		bauTastenpfad(plan, dorf)
	end)
	-- Die Natur soll keine Bäume oder Büsche auf die Wege der Bewohner setzen:
	-- kleine Hindernisse entlang naher Wegpunkt-Paare (so verbindet Bewohner.weitereGruppe die Punkte)
	sicher("Wege freihalten", function()
		local wp = bau.wegpunkte
		for i = 1, #wp do
			for k = i + 1, #wp do
				local d = flach(wp[k] - wp[i])
				local laenge = d.Magnitude
				if laenge > 2 and laenge <= 36 then
					local n = math.ceil(laenge / 5)
					for s = 1, n - 1 do
						local p = wp[i] + d * (s / n)
						hindernis(p.X, p.Z, 2.5)
					end
				end
			end
		end
	end)

	print(string.format("[Wackelwald] %d Teile, %d Lichter", bau.teile, bau.lichter))
	return {
		Briefkaesten = bau.briefkaesten,
		Parkplaetze = {},
		Wegpunkte = bau.wegpunkte,
		Hindernisse = bau.hindernisse,
		Teile = bau.teile,
		Lichter = bau.lichter,
	}
end

return Wackelwald
