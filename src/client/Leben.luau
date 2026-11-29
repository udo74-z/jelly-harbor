-- Leben: kleine Bewegungen, die die Welt lebendig machen. Alles nur auf dem eigenen Bildschirm.
--
--   * Das Leuchtfeuer oben im Leuchtturm dreht sich, nachts mit zwei weichen Lichtkegeln.
--   * Boote und Bojen (Tag "Schwimmt") schaukeln sanft auf den Wellen.
--   * Möwen kreisen über dem Hafen, dem Strand und über Teilen mit dem Tag "Moewenplatz".
--   * Sprechblasen der Bewohner ploppen weich auf.
--
-- Mit StreamingEnabled kommen Teile erst, wenn man in der Nähe ist, und verschwinden wieder.
-- Deshalb wird nichts fest angenommen: Neue Teile werden aufgenommen, verschwundene vergessen.
-- Dinge mit dem Tag "Dreht" bewegt Drehteile.luau, nicht dieses Modul.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Leben = {}

----------------------------------------------------------------------
-- Einstellungen
----------------------------------------------------------------------

local FEUER_GRAD = 36 -- Grad pro Sekunde, die sich das Leuchtfeuer dreht
local SCHAUKEL_WEITE = 400 -- Studs um die Kamera, in denen Boote schaukeln
local SCHAUKEL_NAH = 160 -- näher als das: jedes Bild, sonst jedes zweite
local MOEWEN_WEITE = 700 -- Möwen weiter weg werden nicht bewegt
local MOEWENPLATZ_WEITE = 450 -- Moewenplatz-Teile bis zu dieser Entfernung bekommen Möwen
local MOEWEN_TEMPO = 40 -- so schnell fliegen Möwen zu einem neuen Platz (Studs/s)

-- Feste Möwenplätze der Hafenstadt: Mitte, Flughöhe, Radius
local FESTE_PLAETZE = {
	{ mitte = Vector3.new(0, 0, 292), hoehe = 28, rMin = 28, rMax = 56 }, -- Hafen
	{ mitte = Vector3.new(184, 0, -184), hoehe = 22, rMin = 24, rMax = 44 }, -- Strand
}
-- Wer fliegt wo: 1-3 Hafen, 4-5 Strand, 6-9 an Moewenplatz-Teilen (je zwei pro Platz)
local MOEWEN_FEST = { 1, 1, 1, 2, 2 }
local MOEWEN_FREI = 4

----------------------------------------------------------------------
-- Hilfsfunktionen
----------------------------------------------------------------------

-- Gemeinsame Uhr mit dem Server (alle Spieler sehen dieselbe Stellung)
local zeitGeht = true
local function serverZeit(): number
	if zeitGeht then
		local ok, t = pcall(function()
			return Workspace:GetServerTimeNow()
		end)
		if ok and type(t) == "number" then
			return t
		end
		zeitGeht = false
	end
	return os.clock()
end

-- Startlage jedes Teils, so wie der Server es gebaut hat.
-- "Schwache" Schlüssel: verschwindet ein Teil endgültig, vergisst Luau den Eintrag von selbst.
local startLage: { [Instance]: CFrame } = setmetatable({}, { __mode = "k" }) :: any

local function startLageVon(teil: BasePart): CFrame
	local cf = startLage[teil]
	if cf == nil then
		cf = teil.CFrame
		startLage[teil] = cf
	end
	return cf
end

-- workspace:BulkMoveTo bewegt viele Teile auf einmal. Gibt es das nicht, Teil für Teil.
local bulkMoveTo: any = nil
do
	local ok, f = pcall(function()
		return (Workspace :: any).BulkMoveTo
	end)
	if ok and type(f) == "function" then
		bulkMoveTo = f
	end
end
local bulkModus: any = nil
pcall(function()
	bulkModus = Enum.BulkMoveMode.FireCFrameChanged
end)

local bulkFehler = 0
local function setzeLagen(teile: { BasePart }, ziel: { CFrame })
	if #teile == 0 then
		return
	end
	if bulkMoveTo and bulkModus then
		local ok = pcall(bulkMoveTo, Workspace, teile, ziel, bulkModus)
		if ok then
			bulkFehler = 0
			return
		end
		-- Einzelne Fehlschläge (z. B. ein gerade verschwundenes Teil) sind kein Grund aufzugeben,
		-- erst fünf hintereinander
		bulkFehler += 1
		if bulkFehler >= 5 then
			bulkMoveTo = nil
			warn("[Leben] BulkMoveTo hat nicht geklappt, bewege Teile einzeln")
		end
	end
	for i, teil in teile do
		local cf = ziel[i]
		if cf and teil.Parent then
			teil.CFrame = cf
		end
	end
end

-- Kleine Zahl aus einer Position, damit jedes Boot/jede Möwe anders schwingt
local function phaseAus(p: Vector3): number
	local h = math.sin(p.X * 12.9898 + p.Z * 78.233) * 43758.5453
	return (h - math.floor(h)) * math.pi * 2
end

-- Nacht-Anteil 0 (Tag) .. 1 (Nacht), weich über die Dämmerung
local function nachtAnteil(): number
	local ok, uhr = pcall(function()
		return Lighting.ClockTime
	end)
	if not ok or type(uhr) ~= "number" then
		return 0
	end
	if uhr >= 19 or uhr <= 5.3 then
		return 1
	elseif uhr >= 17.6 then
		return (uhr - 17.6) / 1.4
	elseif uhr <= 6.7 then
		return (6.7 - uhr) / 1.4
	end
	return 0
end

-- Ordner für alles, was nur hier lokal entsteht (Möwen)
local lokalOrdner: Folder? = nil
local function holeLokalOrdner(): Folder
	if lokalOrdner and lokalOrdner.Parent then
		return lokalOrdner
	end
	local f = Instance.new("Folder")
	f.Name = "LebenLokal"
	f.Parent = Workspace
	lokalOrdner = f
	return f
end

-- Teil nur zur Optik: keine Kollision, keine Berührung, kein Strahltreffer
local function dekoTeil(name: string, farbe: Color3, masse: Vector3, parent: Instance): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(1, 1, 1)
	p.Color = farbe
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = masse
	mesh.Parent = p
	p.Parent = parent
	return p
end

----------------------------------------------------------------------
-- Leuchtfeuer
----------------------------------------------------------------------

type Feuer = {
	instanz: Instance,
	teile: { BasePart },
	basis: { CFrame },
	ziel: { CFrame },
	mitte: Vector3,
	strahlen: { Beam },
	letzteNacht: number,
}

local feuer: Feuer? = nil
local naechsteFeuerSuche = 0

-- Lichtkegel als Beam zwischen zwei lokalen Attachments im Leuchtfeuer
local function baueStrahl(teil: BasePart, richtung: Vector3, staerke: number): Beam?
	local ok, strahl = pcall(function()
		local a0 = Instance.new("Attachment")
		a0.Name = "LebenStrahlA"
		a0.Position = richtung * (math.min(teil.Size.X, teil.Size.Z) * 0.5)
		a0.Parent = teil
		local a1 = Instance.new("Attachment")
		a1.Name = "LebenStrahlB"
		a1.Position = richtung * 80 + Vector3.new(0, -6, 0)
		a1.Parent = teil
		local b = Instance.new("Beam")
		b.Name = "LebenStrahl"
		b.Attachment0 = a0
		b.Attachment1 = a1
		b.Color = ColorSequence.new(Color3.fromRGB(255, 244, 200), Color3.fromRGB(255, 226, 170))
		b.Transparency = NumberSequence.new(1)
		b.Width0 = 2.2
		b.Width1 = 24
		b.LightEmission = 1
		b.LightInfluence = 0
		b.FaceCamera = true
		b.Segments = 1
		b.Enabled = false
		b:SetAttribute("Staerke", staerke)
		b.Parent = teil
		return b
	end)
	if ok then
		return strahl
	end
	return nil
end

local function feuerTeile(inst: Instance): { BasePart }
	local teile = {}
	if inst:IsA("BasePart") then
		table.insert(teile, inst)
	end
	for _, d in inst:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(teile, d)
		end
	end
	return teile
end

-- Sucht Welt.Leuchtturm.Leuchtfeuer (kann wegen Streaming fehlen oder später kommen)
local function sucheFeuer()
	local welt = Workspace:FindFirstChild("Welt")
	local turm = welt and welt:FindFirstChild("Leuchtturm")
	local inst = turm and (turm:FindFirstChild("Leuchtfeuer") or turm:FindFirstChild("Leuchtfeuer", true))
	if not inst or not (inst:IsA("BasePart") or inst:IsA("Model")) then
		feuer = nil
		return
	end
	if CollectionService:HasTag(inst, "Dreht") then
		feuer = nil -- dreht schon Drehteile.luau
		return
	end
	if feuer and feuer.instanz == inst then
		-- Bei einem Model können Teile nachträglich kommen
		if inst:IsA("Model") then
			local teile = feuerTeile(inst)
			if #teile ~= #feuer.teile then
				feuer.teile = teile
				feuer.basis = {}
				feuer.ziel = {}
				for i, t in teile do
					feuer.basis[i] = startLageVon(t)
					feuer.ziel[i] = feuer.basis[i]
				end
			end
		end
		return
	end
	local teile = feuerTeile(inst)
	if #teile == 0 then
		feuer = nil
		return
	end
	local basis, ziel = {}, {}
	for i, t in teile do
		basis[i] = startLageVon(t)
		ziel[i] = basis[i]
	end
	local haupt = if inst:IsA("BasePart") then inst else teile[1]
	local mitte = startLageVon(haupt).Position

	-- Lichtkegel: in die Richtung des SpotLights (falls vorhanden) und genau gegenüber
	local strahlen = {}
	local richtung = Vector3.new(0, 0, -1)
	local spot = haupt:FindFirstChildWhichIsA("SpotLight")
	if spot then
		pcall(function()
			richtung = Vector3.FromNormalId((spot :: SpotLight).Face)
		end)
	end
	richtung = Vector3.new(richtung.X, 0, richtung.Z)
	if richtung.Magnitude < 0.1 then
		richtung = Vector3.new(0, 0, -1)
	end
	richtung = richtung.Unit
	for _, kind in haupt:GetChildren() do
		if kind:IsA("Beam") and kind.Name == "LebenStrahl" then
			table.insert(strahlen, kind)
		end
	end
	if #strahlen == 0 then
		for _, r in { { richtung, 1 }, { -richtung, 0.7 } } do
			local b = baueStrahl(haupt, r[1], r[2])
			if b then
				table.insert(strahlen, b)
			end
		end
	end

	feuer = {
		instanz = inst,
		teile = teile,
		basis = basis,
		ziel = ziel,
		mitte = mitte,
		strahlen = strahlen,
		letzteNacht = -1,
	}
end

local function dreheFeuer(jetzt: number)
	if os.clock() >= naechsteFeuerSuche then
		naechsteFeuerSuche = os.clock() + 1
		if not feuer or not feuer.instanz:IsDescendantOf(Workspace) then
			feuer = nil
		end
		sucheFeuer()
	end
	local f = feuer
	if not f then
		return
	end
	if not f.instanz.Parent then
		feuer = nil -- gerade herausgestreamt
		return
	end
	local winkel = math.rad((jetzt * FEUER_GRAD) % 360)
	local um = CFrame.new(f.mitte) * CFrame.Angles(0, winkel, 0) * CFrame.new(-f.mitte)
	for i, b in f.basis do
		f.ziel[i] = um * b
	end
	setzeLagen(f.teile, f.ziel)

	-- Lichtkegel nur in der Dämmerung und nachts (nur bei Änderung neu setzen)
	local nacht = math.floor(nachtAnteil() * 20 + 0.5) / 20
	if nacht ~= f.letzteNacht then
		f.letzteNacht = nacht
		for _, b in f.strahlen do
			if b.Parent then
				local staerke = (b:GetAttribute("Staerke") :: number?) or 1
				local an = nacht * staerke
				b.Enabled = an > 0.02
				if b.Enabled then
					local start = 1 - 0.5 * an
					b.Transparency = NumberSequence.new({
						NumberSequenceKeypoint.new(0, start),
						NumberSequenceKeypoint.new(0.6, 1 - 0.25 * an),
						NumberSequenceKeypoint.new(1, 1),
					})
				end
			end
		end
	end
end

----------------------------------------------------------------------
-- Schaukelnde Boote und Bojen (Tag "Schwimmt")
----------------------------------------------------------------------

type Boot = {
	instanz: Instance,
	teile: { BasePart },
	basis: { CFrame }, -- Startlage zu jedem Teil (gleicher Index)
	ziel: { CFrame }, -- wird jedes Bild neu befüllt (wiederverwendet)
	index: { [BasePart]: number },
	anker: CFrame, -- um diesen Punkt schaukelt das Boot
	ankerInv: CFrame,
	ankerFest: boolean, -- Anker kommt vom PrimaryPart (verlässlich)
	radius: number,
	phase: number,
	staerke: number, -- kleine Bojen schaukeln stärker als große Boote
	verbindungen: { RBXScriptConnection },
}

local boote: { [Instance]: Boot } = {}
local bootListe: { Boot } = {}

local function neuerRadius(b: Boot, teil: BasePart, basis: CFrame)
	local abstand = (basis.Position - b.anker.Position).Magnitude
		+ math.max(teil.Size.X, teil.Size.Y, teil.Size.Z) * 0.5
	if abstand > b.radius then
		b.radius = abstand
		b.staerke = math.clamp(7 / (b.radius + 3), 0.35, 1.2)
	end
end

local function bootTeilDazu(b: Boot, teil: BasePart)
	if b.index[teil] then
		return
	end
	-- Teile, die sich selbst bewegen (Tag "Dreht") oder lose sind, nicht anfassen
	if CollectionService:HasTag(teil, "Dreht") or not teil.Anchored then
		return
	end
	local basis = startLageVon(teil)
	-- Ohne PrimaryPart kann der Pivot weit weg liegen: dann um das erste Teil schaukeln
	if #b.teile == 0 and not b.ankerFest and (basis.Position - b.anker.Position).Magnitude > 40 then
		b.anker = CFrame.new(basis.Position) * b.anker.Rotation
		b.ankerInv = b.anker:Inverse()
		b.radius = 0
		b.phase = phaseAus(b.anker.Position)
		startLage[b.instanz] = b.anker
	end
	table.insert(b.teile, teil)
	table.insert(b.basis, basis)
	table.insert(b.ziel, basis)
	b.index[teil] = #b.teile
	neuerRadius(b, teil, basis)
end

local function bootTeilWeg(b: Boot, teil: Instance)
	local i = b.index[teil :: any]
	if not i then
		return
	end
	-- Lücke mit dem letzten Eintrag füllen (Reihenfolge ist egal)
	local n = #b.teile
	local letztes = b.teile[n]
	b.teile[i] = letztes
	b.basis[i] = b.basis[n]
	b.ziel[i] = b.ziel[n]
	b.index[letztes] = i
	b.teile[n] = nil
	b.basis[n] = nil
	b.ziel[n] = nil
	b.index[teil :: any] = nil
end

local function bootWeg(instanz: Instance)
	local b = boote[instanz]
	if not b then
		return
	end
	boote[instanz] = nil
	for _, v in b.verbindungen do
		v:Disconnect()
	end
	local i = table.find(bootListe, b)
	if i then
		bootListe[i] = bootListe[#bootListe]
		bootListe[#bootListe] = nil
	end
end

local function bootDazu(instanz: Instance)
	if boote[instanz] or not instanz:IsDescendantOf(Workspace) then
		return
	end
	if CollectionService:HasTag(instanz, "Dreht") then
		return -- dreht schon Drehteile.luau
	end
	-- Anker: Startlage des PrimaryPart, sonst der Pivot des Models
	local anker: CFrame? = nil
	local ankerFest = false
	if instanz:IsA("Model") then
		local pp = instanz.PrimaryPart
		if pp then
			anker = startLageVon(pp)
			ankerFest = true
		else
			local gemerkt = startLage[instanz]
			if gemerkt then
				anker = gemerkt
			else
				local ok, pivot = pcall(function()
					return instanz:GetPivot()
				end)
				if ok and typeof(pivot) == "CFrame" then
					anker = pivot
				end
			end
		end
	elseif instanz:IsA("BasePart") then
		anker = startLageVon(instanz)
		ankerFest = true
	end
	if not anker then
		return
	end
	startLage[instanz] = anker

	local b: Boot = {
		instanz = instanz,
		teile = {},
		basis = {},
		ziel = {},
		index = {},
		anker = anker,
		ankerInv = anker:Inverse(),
		ankerFest = ankerFest,
		radius = 0,
		phase = phaseAus(anker.Position),
		staerke = 1,
		verbindungen = {},
	}
	boote[instanz] = b
	table.insert(bootListe, b)

	if instanz:IsA("BasePart") then
		bootTeilDazu(b, instanz)
	end
	for _, d in instanz:GetDescendants() do
		if d:IsA("BasePart") then
			bootTeilDazu(b, d)
		end
	end

	-- später gestreamte Teile dazunehmen, weggefallene vergessen
	table.insert(
		b.verbindungen,
		instanz.DescendantAdded:Connect(function(d)
			if d:IsA("BasePart") and boote[instanz] == b then
				bootTeilDazu(b, d)
			end
		end)
	)
	table.insert(
		b.verbindungen,
		instanz.DescendantRemoving:Connect(function(d)
			if boote[instanz] == b then
				bootTeilWeg(b, d)
			end
		end)
	)
	-- Das ganze Model verschwindet (Streaming oder abgebaut)
	table.insert(
		b.verbindungen,
		instanz.AncestryChanged:Connect(function()
			if not instanz:IsDescendantOf(Workspace) then
				bootWeg(instanz)
			end
		end)
	)
end

local bildNr = 0
local function schaukle(b: Boot, t: number)
	local n = #b.teile
	if n == 0 then
		return
	end
	local p, s = b.phase, b.staerke
	local rollen = math.sin(t * 1.05 + p) * math.rad(3.2) * s
	local nicken = math.sin(t * 0.77 + p * 1.7) * math.rad(1.8) * s
	local gieren = math.sin(t * 0.23 + p * 0.5) * math.rad(1.2)
	local heben = math.sin(t * 1.35 + p * 0.6) * (0.12 + 0.12 * s)
	local um = b.anker * CFrame.new(0, heben, 0) * CFrame.fromEulerAnglesYXZ(nicken, gieren, rollen) * b.ankerInv
	local basis, ziel = b.basis, b.ziel
	for i = 1, n do
		ziel[i] = um * basis[i]
	end
	setzeLagen(b.teile, ziel)
end

local function schaukleAlle(t: number, kameraPos: Vector3)
	bildNr += 1
	for _, b in bootListe do
		local abstand = (b.anker.Position - kameraPos).Magnitude - b.radius
		if abstand < SCHAUKEL_WEITE then
			if abstand < SCHAUKEL_NAH or (bildNr + math.floor(b.phase * 10)) % 2 == 0 then
				local ok, fehler = pcall(schaukle, b, t)
				if not ok then
					warn("[Leben] Schaukeln: " .. tostring(fehler))
					b.staerke = 0
					table.clear(b.teile) -- dieses Boot nicht weiter versuchen
					table.clear(b.basis)
					table.clear(b.ziel)
					table.clear(b.index)
				end
			end
		end
	end
end

----------------------------------------------------------------------
-- Möwen
----------------------------------------------------------------------

type Platz = { mitte: Vector3, hoehe: number, rMin: number, rMax: number, teil: BasePart? }

type Moewe = {
	teile: { BasePart }, -- Koerper, Kopf, Schnabel, AugeL, AugeR, Schwanz, FluegelL, SpitzeL, FluegelR, SpitzeR
	mitte: Vector3, -- aktuelle Kreismitte (gleitet zur Zielmitte)
	zielMitte: Vector3,
	zielPlatz: Platz,
	radius: number,
	zielRadius: number,
	hoehe: number,
	winkel: number,
	richtung: number, -- 1 oder -1 (Kreis-Richtung)
	tempo: number,
	phase: number,
	aktiv: boolean,
}

local moewen: { Moewe } = {}
local moewenTeile: { BasePart } = {} -- alle Möwen-Teile in einer Liste (für BulkMoveTo)
local moewenZiele: { CFrame } = {}
local moewenplaetze: { [BasePart]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local freiePlaetze: { Platz } = {}
local naechstePlatzWahl = 0

-- Feste Lage der Teile im Möwen-Körper (vorne = -Z)
local WEISS = Color3.fromRGB(250, 250, 252)
local GRAU = Color3.fromRGB(196, 204, 218)
local SPITZE = Color3.fromRGB(92, 98, 116)
local SCHNABEL = Color3.fromRGB(255, 188, 76)
local SCHULTER = 0.42

local function baueMoewe(nr: number, parent: Instance): Moewe
	local m = Instance.new("Model")
	m.Name = "Moewe" .. nr
	local teile = {
		dekoTeil("Koerper", WEISS, Vector3.new(1.15, 1.05, 2.6), m),
		dekoTeil("Kopf", WEISS, Vector3.new(0.95, 0.92, 1.0), m),
		dekoTeil("Schnabel", SCHNABEL, Vector3.new(0.24, 0.22, 0.75), m),
		dekoTeil("AugeL", Color3.fromRGB(30, 30, 40), Vector3.new(0.17, 0.17, 0.17), m),
		dekoTeil("AugeR", Color3.fromRGB(30, 30, 40), Vector3.new(0.17, 0.17, 0.17), m),
		dekoTeil("Schwanz", GRAU, Vector3.new(0.9, 0.16, 0.9), m),
		dekoTeil("FluegelL", GRAU, Vector3.new(3.2, 0.14, 1.15), m),
		dekoTeil("SpitzeL", SPITZE, Vector3.new(1.2, 0.12, 0.8), m),
		dekoTeil("FluegelR", GRAU, Vector3.new(3.2, 0.14, 1.15), m),
		dekoTeil("SpitzeR", SPITZE, Vector3.new(1.2, 0.12, 0.8), m),
	}
	m.Parent = parent
	for _, t in teile do
		table.insert(moewenTeile, t)
		table.insert(moewenZiele, CFrame.new())
	end
	local platz = FESTE_PLAETZE[1]
	return {
		teile = teile,
		mitte = platz.mitte,
		zielMitte = platz.mitte,
		zielPlatz = platz,
		radius = platz.rMin,
		zielRadius = platz.rMin,
		hoehe = platz.hoehe,
		winkel = math.random() * math.pi * 2,
		richtung = if nr % 2 == 0 then 1 else -1,
		tempo = 9 + math.random() * 5,
		phase = math.random() * math.pi * 2,
		aktiv = true,
	}
end

-- Neuen Platz für eine Möwe festlegen (sie fliegt weich dorthin)
local function setzePlatz(m: Moewe, platz: Platz, nr: number)
	if m.zielPlatz == platz then
		return
	end
	m.zielPlatz = platz
	m.zielMitte = platz.mitte
	-- Radius und Höhe je Möwe etwas anders, damit sie sich nicht überlagern
	local anteil = ((nr * 0.618) % 1)
	m.zielRadius = platz.rMin + (platz.rMax - platz.rMin) * anteil
	m.hoehe = platz.hoehe + (anteil - 0.5) * 8
end

-- Einmal pro Sekunde: welche Moewenplatz-Teile sind nah genug für Möwen?
local function waehlePlaetze(kameraPos: Vector3)
	local kandidaten = {}
	for teil in moewenplaetze do
		if teil.Parent and teil:IsDescendantOf(Workspace) then
			local d = (teil.Position - kameraPos).Magnitude
			if d < MOEWENPLATZ_WEITE then
				table.insert(kandidaten, { teil = teil, d = d })
			end
		else
			moewenplaetze[teil] = nil
		end
	end
	table.sort(kandidaten, function(a, b)
		return a.d < b.d
	end)
	-- Platz-Tabellen wiederverwenden, solange das Teil gleich bleibt
	local neu = {}
	for i = 1, math.min(#kandidaten, MOEWEN_FREI // 2) do
		local teil = kandidaten[i].teil
		local alt: Platz? = nil
		for _, p in freiePlaetze do
			if p.teil == teil then
				alt = p
			end
		end
		table.insert(neu, alt or { teil = teil, mitte = teil.Position, hoehe = 14, rMin = 14, rMax = 30 })
	end
	freiePlaetze = neu

	-- Zuordnen: feste Möwen bleiben, freie Möwen an die nahen Plätze, sonst zum näheren festen Platz
	local naeherFest = FESTE_PLAETZE[1]
	if (FESTE_PLAETZE[2].mitte - kameraPos).Magnitude < (FESTE_PLAETZE[1].mitte - kameraPos).Magnitude then
		naeherFest = FESTE_PLAETZE[2]
	end
	for nr, m in moewen do
		local fest = MOEWEN_FEST[nr]
		if fest then
			setzePlatz(m, FESTE_PLAETZE[fest], nr)
		else
			-- 1 Platz: alle freien Möwen dort, 2 Plätze: je zwei
			local frei = if #freiePlaetze > 0 then freiePlaetze[(nr - #MOEWEN_FEST - 1) % #freiePlaetze + 1] else nil
			setzePlatz(m, frei or naeherFest, nr)
		end
	end
end

local function fliegeMoewe(m: Moewe, nr: number, t: number, dt: number, basisIndex: number)
	-- Zur Zielmitte gleiten (weit weg und ungesehen: sofort springen)
	local weg = m.zielMitte - m.mitte
	local laenge = weg.Magnitude
	if laenge > 0.01 then
		local schritt = MOEWEN_TEMPO * dt
		if laenge > 900 or schritt >= laenge then
			m.mitte = m.zielMitte
		else
			m.mitte += weg * (schritt / laenge)
		end
	end
	m.radius += (m.zielRadius - m.radius) * math.min(1, dt * 0.5)
	m.winkel += m.richtung * (m.tempo / math.max(m.radius, 5)) * dt

	local c, s = math.cos(m.winkel), math.sin(m.winkel)
	local hoehe = m.mitte.Y + m.hoehe + math.sin(t * 0.45 + m.phase) * 2.5
	local pos = Vector3.new(m.mitte.X + c * m.radius, hoehe, m.mitte.Z + s * m.radius)
	local vorwaerts = Vector3.new(-s, 0, c) * m.richtung
	-- leicht nach innen in die Kurve legen, beim Steigen/Sinken etwas nicken
	local neigung = -m.richtung * math.rad(16)
	local nicken = math.cos(t * 0.45 + m.phase) * math.rad(6)
	local koerper = CFrame.lookAt(pos, pos + vorwaerts) * CFrame.Angles(nicken, 0, neigung)

	-- Flügelschlag: mal kräftig flattern, mal gleiten
	local flattern = math.sin(t * 0.7 + m.phase * 3) > 0.1
	local fluegel
	if flattern then
		fluegel = math.rad(12) + math.sin(t * 10 + m.phase) * math.rad(34)
	else
		fluegel = math.rad(9) + math.sin(t * 2 + m.phase) * math.rad(3)
	end
	local knick = fluegel * 0.6

	local ziele = moewenZiele
	local i = basisIndex
	ziele[i] = koerper
	ziele[i + 1] = koerper * CFrame.new(0, 0.38, -1.25)
	ziele[i + 2] = koerper * CFrame.new(0, 0.3, -1.98)
	ziele[i + 3] = koerper * CFrame.new(-0.34, 0.52, -1.58)
	ziele[i + 4] = koerper * CFrame.new(0.34, 0.52, -1.58)
	ziele[i + 5] = koerper * CFrame.new(0, 0.12, 1.45) * CFrame.Angles(math.rad(-8), 0, 0)
	local schulterL = koerper * CFrame.new(-SCHULTER, 0.22, -0.2) * CFrame.Angles(0, 0, -fluegel)
	local schulterR = koerper * CFrame.new(SCHULTER, 0.22, -0.2) * CFrame.Angles(0, 0, fluegel)
	ziele[i + 6] = schulterL * CFrame.new(-1.55, 0, 0)
	ziele[i + 7] = schulterL * CFrame.new(-3.0, 0, 0) * CFrame.Angles(0, 0, -knick) * CFrame.new(-0.55, 0, 0.12)
	ziele[i + 8] = schulterR * CFrame.new(1.55, 0, 0)
	ziele[i + 9] = schulterR * CFrame.new(3.0, 0, 0) * CFrame.Angles(0, 0, knick) * CFrame.new(0.55, 0, 0.12)
end

local baueMoewen: () -> ()
local naechsterNeubau = 0
local function fliegeAlle(t: number, dt: number, kameraPos: Vector3)
	-- Hat jemand die lokalen Möwen gelöscht? Dann neu bauen (höchstens alle 5 s)
	local erstes = moewenTeile[1]
	if erstes and not erstes:IsDescendantOf(Workspace) then
		if os.clock() < naechsterNeubau then
			return
		end
		naechsterNeubau = os.clock() + 5
		table.clear(moewen)
		table.clear(moewenTeile)
		table.clear(moewenZiele)
		baueMoewen()
		return
	end
	if os.clock() >= naechstePlatzWahl then
		naechstePlatzWahl = os.clock() + 1
		waehlePlaetze(kameraPos)
	end
	local irgendwas = false
	for nr, m in moewen do
		local basisIndex = (nr - 1) * 10 + 1
		local nah = (m.mitte - kameraPos).Magnitude < MOEWEN_WEITE or (m.zielMitte - kameraPos).Magnitude < MOEWEN_WEITE
		if nah then
			fliegeMoewe(m, nr, t, dt, basisIndex)
			irgendwas = true
		elseif m.mitte ~= m.zielMitte then
			m.mitte = m.zielMitte -- ungesehen: gleich am neuen Platz sein
		end
	end
	if irgendwas then
		-- Alle Möwen auf einmal setzen (auch ferne behalten ihre letzte Lage im Feld)
		setzeLagen(moewenTeile, moewenZiele)
	end
end

baueMoewen = function()
	local ordner = holeLokalOrdner()
	local anzahl = #MOEWEN_FEST + MOEWEN_FREI
	for nr = 1, anzahl do
		local m = baueMoewe(nr, ordner)
		table.insert(moewen, m)
		local fest = MOEWEN_FEST[nr]
		local platz = FESTE_PLAETZE[fest or 1]
		setzePlatz(m, platz, nr)
		m.mitte = platz.mitte
		m.radius = m.zielRadius
	end
	-- Anfangslage setzen
	for nr, m in moewen do
		fliegeMoewe(m, nr, 0, 0, (nr - 1) * 10 + 1)
	end
	setzeLagen(moewenTeile, moewenZiele)
end

local function moewenplatzDazu(inst: Instance)
	if inst:IsA("BasePart") then
		moewenplaetze[inst] = true
	end
end

----------------------------------------------------------------------
-- Sprechblasen
----------------------------------------------------------------------

-- Eine neue Sprechblase (BillboardGui vom Server, Tag "Sprechblase") wächst federnd auf
local function blaseDazu(inst: Instance)
	if not inst:IsA("BillboardGui") then
		return
	end
	local gui = inst :: BillboardGui
	if gui:GetAttribute("Geploppt") then
		return
	end
	gui:SetAttribute("Geploppt", true)
	local voll = gui.Size
	local ok = pcall(function()
		gui.Size = UDim2.new(voll.X.Scale * 0.2, voll.X.Offset, voll.Y.Scale * 0.2, voll.Y.Offset)
		local info = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		TweenService:Create(gui, info, { Size = voll }):Play()
	end)
	if not ok then
		gui.Size = voll
	end
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

-- Führt fn bei jedem vorhandenen und jedem später (z. B. durch Streaming) markierten Objekt aus
local function beiTag(tag: string, dazu: (Instance) -> (), weg: ((Instance) -> ())?)
	local function sicher(inst: Instance)
		local ok, fehler = pcall(dazu, inst)
		if not ok then
			warn("[Leben] " .. tag .. ": " .. tostring(fehler))
		end
	end
	for _, inst in CollectionService:GetTagged(tag) do
		sicher(inst)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst)
		-- kurz warten, damit Kinder und Eigenschaften (PrimaryPart) sicher da sind
		task.defer(function()
			if inst.Parent and CollectionService:HasTag(inst, tag) then
				sicher(inst)
			end
		end)
	end)
	if weg then
		CollectionService:GetInstanceRemovedSignal(tag):Connect(function(inst)
			pcall(weg, inst)
		end)
	end
end

-- Fehler in einem Teil sollen die anderen nicht anhalten und nicht jedes Bild warnen
local fehlerZahl: { [string]: number } = {}
local function versuche(name: string, fn: (...any) -> (), ...: any)
	local ok, fehler = pcall(fn, ...)
	if not ok then
		local n = (fehlerZahl[name] or 0) + 1
		fehlerZahl[name] = n
		if n <= 3 then
			warn("[Leben] " .. name .. ": " .. tostring(fehler))
		end
	end
end

local gestartet = false

function Leben.start()
	if gestartet then
		return
	end
	gestartet = true

	versuche("Moewen bauen", baueMoewen)
	beiTag("Schwimmt", bootDazu, bootWeg)
	beiTag("Moewenplatz", moewenplatzDazu, function(inst)
		moewenplaetze[inst :: any] = nil
	end)
	beiTag("Sprechblase", blaseDazu)

	RunService.RenderStepped:Connect(function(dt)
		local kamera = Workspace.CurrentCamera
		if not kamera then
			return
		end
		local kameraPos = kamera.CFrame.Position
		local t = serverZeit()
		dt = math.min(dt, 0.1)
		versuche("Leuchtfeuer", dreheFeuer, t)
		versuche("Schaukeln", schaukleAlle, t, kameraPos)
		versuche("Moewen", fliegeAlle, t, dt, kameraPos)
	end)
end

return Leben
