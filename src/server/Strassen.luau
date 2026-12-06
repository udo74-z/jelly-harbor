-- Strassen: baut alle Straßen des Festlands nach dem Bauplan in Weltkarte.
--
-- Was hier entsteht (alles im Ordner "Strassen"):
--   Fahrbahnen aus Platten, Kreuzungsplatten, gestrichelte Mittellinien, Zebrastreifen,
--   Gehwege mit Bordstein, Laternen, Leitplanken, Leitpfosten, Begrenzungssteine,
--   die Brücken (Wackelbrücke, Ost- und Westbrücke, Bachbrücke) und alle Schilder.
--
-- Die Lage jeder Straße steht in Weltkarte.Strassen (Punkte alle 4 Studs, Y = Oberkante Fahrbahn).
-- Dieses Modul rechnet nur damit, es verändert keine anderen Dateien und kein Gelände.
--
-- Benutzung (macht der Integrator):
--   local ergebnis = Strassen.bauen(festlandOrdner)  --> { Wegpunkte = { Vector3 }, Teile = number }

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local GeleeLaterne = require(ReplicatedStorage.Shared.GeleeLaterne)

local Strassen = {}

----------------------------------------------------------------------
-- 1. Einstellungen
----------------------------------------------------------------------

local Q = Weltkarte.STRASSE
local GEHWEG = Q.gehwegBreite -- 6 Studs breit, direkt neben der Fahrbahn
local BORD = Q.bordHoehe -- Gehweg-Oberkante liegt so viel über der Fahrbahn
local DICKE = 1.2 -- Dicke der Fahrbahn- und Gehwegplatten
local VERSATZ = 0.03 -- kleiner Höhenversatz, damit sich überlappende Flächen nicht flackern
local VERSATZ_FAHRBAHN = 0.06 -- dasselbe für Fahrbahnen (in steilen Kurven nötig)
local PLATTEN_TIEFER = 0.1 -- Kreuzungsplatten liegen so viel tiefer als die Fahrbahn
local FUELL_TIEFER = 0.05 -- Füllstücke an geknickten Stoßstellen liegen so viel tiefer (die Platte davor ist geneigt)
local RING_UEBER = 0.06 -- Ausfahrten am Stadtring: so viel über Weltkarte.STADT.strasse (8,76)
local ENDSTUECK = 12 -- vor einem Tor (Straßenende eines Orts) liegt die Fahrbahn so lang eben auf Knotenhöhe
-- Besondere Tore: tiefer = so viel liegt das ebene Endstück unter der Knotenhöhe; schraeg = die Straße
-- kommt schräg an eine achsparallele Kante des Orts: das Endstück reicht über den Knoten hinaus, bis
-- es die Kante ganz abdeckt (sonst bliebe ein dreieckiges Loch).
local TOR_ANPASSUNG = {
	-- Die Rampe der Wabbel-Werke beginnt bei x = 600 genau auf Knotenhöhe (11) und steigt an.
	Werkstor = { tiefer = 0.04, schraeg = true },
	-- Der Strandparkplatz der Perlenbucht liegt 0,02 unter der Fahrbahn.
	Bucht = { tiefer = 0, schraeg = true },
}
local BORD_BREITE = 0.6 -- Bordsteinkante
local BORD_UEBER = 0.05 -- Bordstein steht so viel über dem Gehweg
local STRICH_LAENGE = 6 -- Mittellinie: Strich 6, Lücke 6
local STRICH_ABSTAND = 12
local MAX_LICHTER = 30 -- PointLights im ganzen Modul
local MAX_PLATTE = 160 -- längste zusammengefasste Platte

local FARBE = {
	Asphalt = Color3.fromRGB(96, 100, 114),
	Feldweg = Color3.fromRGB(176, 140, 98),
	Grasnarbe = Color3.fromRGB(146, 196, 116),
	Gehweg = Color3.fromRGB(205, 205, 210),
	Bordstein = Color3.fromRGB(232, 232, 238),
	Linie = Color3.fromRGB(250, 250, 244),
	Laterne = Color3.fromRGB(112, 128, 176),
	LaterneHell = Color3.fromRGB(198, 208, 238),
	Lampe = Color3.fromRGB(255, 232, 170),
	Weiss = Color3.fromRGB(250, 248, 244),
	Rot = Color3.fromRGB(230, 96, 104),
	Rosa = Color3.fromRGB(255, 182, 198),
	RosaHell = Color3.fromRGB(255, 214, 224),
	RosaDunkel = Color3.fromRGB(226, 122, 158),
	Creme = Color3.fromRGB(255, 244, 228),
	Stein = Color3.fromRGB(220, 212, 204),
	SteinDunkel = Color3.fromRGB(176, 168, 166),
	Holz = Color3.fromRGB(184, 136, 92),
	HolzDunkel = Color3.fromRGB(124, 92, 68),
	Metall = Color3.fromRGB(200, 204, 216),
	Schild = Color3.fromRGB(255, 248, 232),
	SchildText = Color3.fromRGB(64, 92, 150),
	Strassenschild = Color3.fromRGB(112, 150, 208),
	Ortsschild = Color3.fromRGB(255, 226, 120),
	Reflektor = Color3.fromRGB(255, 150, 70),
	Gold = Color3.fromRGB(255, 214, 120),
}

-- Farben der Bögen unter der Ost- und Westbrücke (jeder Bogen anders)
local BOGEN_FARBEN = {
	Color3.fromRGB(181, 234, 215), -- Mint
	Color3.fromRGB(199, 206, 234), -- Flieder
	Color3.fromRGB(255, 218, 158), -- Aprikose
	Color3.fromRGB(178, 221, 247), -- Himmelblau
	Color3.fromRGB(255, 241, 168), -- Vanille
	Color3.fromRGB(226, 194, 255), -- Lavendel
}

-- Lichterkette an den Tragseilen der Wackelbrücke
local KETTEN_FARBEN = {
	Color3.fromRGB(255, 214, 230),
	Color3.fromRGB(255, 240, 180),
	Color3.fromRGB(200, 240, 220),
	Color3.fromRGB(210, 220, 255),
}

-- Ziele auf den Wegweisern. knoten = über diese Knoten erreicht man das Ziel.
local ZIELE = {
	{ name = "Hafenstadt", symbol = "⚓", ort = Vector3.new(0, 0, 0), knoten = { "RingN", "RingO", "RingW" } },
	{
		name = "Wackelhausen",
		symbol = "🏡",
		ort = Vector3.new(340, 0, -570),
		knoten = { "HausenWest", "HausenSued" },
	},
	{ name = "Puddingvulkan", symbol = "🌋", ort = Vector3.new(-30, 0, -1010), knoten = { "VulkanEnde" } },
	{ name = "Baumhausdorf", symbol = "🌲", ort = Vector3.new(-575, 0, -665), knoten = { "Dorf" } },
	{ name = "Beerenhof", symbol = "🍓", ort = Vector3.new(-725, 0, -95), knoten = { "Hoftor", "HofNord" } },
	{ name = "Wabbel-Werke", symbol = "🏭", ort = Vector3.new(770, 0, -95), knoten = { "Werkstor" } },
	{ name = "Perlenbucht", symbol = "🎡", ort = Vector3.new(-640, 0, 268), knoten = { "Bucht" } },
}

-- An diesen Knoten steht ein Wegweiser
local WEGWEISER_KNOTEN = {
	"KreuzN",
	"KreuzO",
	"KreuzW",
	"VulkanFuss",
	"HausenWest",
	"HausenSued",
	"Dorf",
	"Hoftor",
	"Werkstor",
	"Bucht",
	"InselN",
	"InselO",
	"InselW",
}

----------------------------------------------------------------------
-- 2. Bau-Helfer
----------------------------------------------------------------------

local zaehler = { teile = 0, lichter = 0 }
local SENKRECHT = CFrame.Angles(0, 0, math.rad(90)) -- Zylinderachse (lokal X) zeigt dann nach oben
local OBEN = Vector3.new(0, 1, 0)

local function setze(inst: Instance, name: string, wert: any)
	pcall(function()
		(inst :: any)[name] = wert
	end)
end

local function markiere(inst: Instance, tag: string)
	pcall(function()
		CollectionService:AddTag(inst, tag)
	end)
end

-- Grundbaustein: verankertes Teil. deko = rein dekorativ (keine Kollision, keine Treffer).
local function neuesTeil(
	klasse: string,
	form: Enum.PartType?,
	name: string,
	groesse: Vector3,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	parent: Instance,
	deko: boolean?
): BasePart
	local p = Instance.new(klasse) :: any
	p.Name = name
	p.Anchored = true
	if form then
		p.Shape = form
	end
	p.Size = groesse
	p.CFrame = cf
	p.Color = farbe
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if deko then
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
	end
	if groesse.X * groesse.Y * groesse.Z < 1.5 then
		p.CastShadow = false
	end
	p.Parent = parent
	zaehler.teile += 1
	return p
end

local function block(name, groesse, cf, farbe, material, parent, deko): BasePart
	return neuesTeil("Part", nil, name, groesse, cf, farbe, material, parent, deko)
end

local function keil(name, groesse, cf, farbe, material, parent, deko): BasePart
	return neuesTeil("WedgePart", nil, name, groesse, cf, farbe, material, parent, deko)
end

local function kugel(name, durchmesser: number, pos: Vector3, farbe, material, parent, deko): BasePart
	local g = Vector3.new(durchmesser, durchmesser, durchmesser)
	return neuesTeil("Part", Enum.PartType.Ball, name, g, CFrame.new(pos), farbe, material, parent, deko)
end

-- Zylinder, dessen Achse die lokale X-Achse von cf ist
local function zylinder(name, laenge: number, durchmesser: number, cf: CFrame, farbe, material, parent, deko): BasePart
	local g = Vector3.new(laenge, durchmesser, durchmesser)
	return neuesTeil("Part", Enum.PartType.Cylinder, name, g, cf, farbe, material, parent, deko)
end

-- Stehender Zylinder, fuss = Mitte der Unterseite
local function saeule(name, fuss: Vector3, hoehe: number, durchmesser: number, farbe, material, parent, deko): BasePart
	local cf = CFrame.new(fuss + Vector3.new(0, hoehe / 2, 0)) * SENKRECHT
	return zylinder(name, hoehe, durchmesser, cf, farbe, material, parent, deko)
end

-- Zylinder von Punkt a nach Punkt b (ueber = so viel länger an jedem Ende)
local function stab(name, a: Vector3, b: Vector3, durchmesser: number, farbe, material, parent, deko, ueber: number?)
	local d = b - a
	local l = d.Magnitude
	if l < 0.05 then
		return nil
	end
	local u = d / l
	-- Rechte-Hand-System: X = Achse, Y senkrecht dazu
	local hilf = if math.abs(u.Y) > 0.95 then Vector3.new(1, 0, 0) else OBEN
	local z = u:Cross(hilf).Unit
	local y = z:Cross(u).Unit
	local cf = CFrame.fromMatrix((a + b) / 2, u, y, z)
	return zylinder(name, l + 2 * (ueber or 0), durchmesser, cf, farbe, material, parent, deko)
end

-- Quader von a nach b (Mittellinie der Oberseite), breite quer, dicke nach unten.
-- Die Oberkante liegt genau auf der Linie a-b. extA/extB verlängern an den Enden.
local function platte(
	name,
	a: Vector3,
	b: Vector3,
	breite: number,
	dicke: number,
	extA: number,
	extB: number,
	farbe,
	material,
	parent,
	deko
)
	local d = b - a
	local l = d.Magnitude
	if l + extA + extB < 0.05 then
		return nil
	end
	local u = d / l
	local mitte = (a + b) / 2
	local cf = CFrame.lookAt(mitte, mitte + u)
	local pos = mitte + cf.UpVector * (-dicke / 2) + u * ((extB - extA) / 2)
	cf = cf.Rotation + pos
	return block(name, Vector3.new(breite, dicke, l + extA + extB), cf, farbe, material, parent, deko)
end

-- Schrift auf einer Seite eines Teils
local function schrift(p: BasePart, text: string, seite: Enum.NormalId, farbe: Color3, pixelProStud: number?)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Schrift"
	gui.Face = seite
	pcall(function()
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = pixelProStud or 50
	end)
	setze(gui, "LightInfluence", 0.4)
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(0.92, 0.8)
	label.Position = UDim2.fromScale(0.04, 0.1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = farbe
	label.Parent = gui
	gui.Parent = p
	return gui
end

-- Ordner-Helfer
local function ordnerNeu(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function modellNeu(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

-- Alle Lampenköpfe. PointLights werden am Ende sparsam verteilt (höchstens MAX_LICHTER).
local lampenKoepfe: { { teil: BasePart, gewicht: number } } = {}

-- Der Tag "Nachtlicht" wird erst ganz am Ende vergeben, wenn die PointLights schon drin sind
-- (die Atmosphäre schaltet beim Markieren alle Lichter im Teil gleich mit).
local function lampenKopf(p: BasePart, gewicht: number)
	table.insert(lampenKoepfe, { teil = p, gewicht = gewicht })
end

----------------------------------------------------------------------
-- 3. Geometrie: Linien, Knoten, Arme
----------------------------------------------------------------------
-- Eine "Linie" ist eine Straße aus der Weltkarte mit vorberechneten Längen und Richtungen.
-- Ein "Arm" ist das Stück einer Straße, das von einem Knoten wegführt. Eine Straße, die durch
-- eine Kreuzung hindurchläuft, hat dort zwei Arme.

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Rechts neben einer Fahrtrichtung (X-Z-Ebene, Y oben)
local function rechtsVon(d: Vector3): Vector3
	return Vector3.new(-d.Z, 0, d.X)
end

local function mische(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Glättet scharfe Knicke (über 25 Grad) einer Punktliste mit einer weichen Kurve.
-- (Am Beginn der Vulkan-Spirale hat der Bauplan eine kleine S-Schleife.)
-- Die Kurve ersetzt nur GLAETT_FENSTER Punkte vor und nach dem Knick: so bleibt die Straße nah an
-- der Linie der Weltkarte (dort ebnet das Gelände den Boden, und die Orte halten dort Abstand,
-- z. B. der Rastplatz am Knoten VulkanFuss).
local GLAETT_FENSTER = 5
local function glaetteKnicke(p: { Vector3 }, halb: number): number
	local n = #p
	local anzahl = 0
	local function winkelBei(i: number): number
		local a, b = flach(p[i] - p[i - 1]), flach(p[i + 1] - p[i])
		if a.Magnitude < 1e-6 or b.Magnitude < 1e-6 then
			return 0
		end
		return math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1))
	end
	local i = 2
	while i <= n - 1 do
		if winkelBei(i) > math.rad(25) then
			local letzter = i
			local j = i + 1
			while j <= n - 1 and j <= letzter + 3 do
				if winkelBei(j) > math.rad(10) then
					letzter = j
				end
				j += 1
			end
			local a = math.max(i - GLAETT_FENSTER, 1)
			local b = math.min(letzter + GLAETT_FENSTER, n)
			local A, B = p[a], p[b]
			local dA = flach(if a > 1 then p[a] - p[a - 1] else p[a + 1] - p[a])
			local dB = flach(if b < n then p[b + 1] - p[b] else p[b] - p[b - 1])
			-- Kubische Hermite-Kurve von A nach B, tangential an die Straße davor und dahinter. Die
			-- Tangenten sind 1,2-mal so lang wie die Sehne: so verteilt sich die Krümmung gleichmäßig
			-- (keine scharfen Knicke am Anfang der Kurve) und die Kurve bleibt nah an der alten Linie.
			local sehne = flach(B - A)
			local richtA = if dA.Magnitude > 1e-6 then dA.Unit else sehne.Unit
			local richtB = if dB.Magnitude > 1e-6 then dB.Unit else sehne.Unit
			local TA, TB = richtA * (1.2 * sehne.Magnitude), richtB * (1.2 * sehne.Magnitude)
			-- Kurve fein abtasten und die Punkte gleichmäßig (nach Bogenlänge) neu verteilen
			local fein, laengen = {}, { 0 }
			for k = 0, 60 do
				local t = k / 60
				local t2, t3 = t * t, t * t * t
				local q = A * (2 * t3 - 3 * t2 + 1) + TA * (t3 - 2 * t2 + t) + B * (-2 * t3 + 3 * t2) + TB * (t3 - t2)
				fein[k + 1] = Vector3.new(q.X, 0, q.Z)
				if k > 0 then
					laengen[k + 1] = laengen[k] + (fein[k + 1] - fein[k]).Magnitude
				end
			end
			local gesamt = laengen[#laengen]
			local f = 1
			local alt = table.move(p, a, b, 1, {}) -- die Punkte vor dem Glätten
			local neu = {}
			-- Höhe der alten Linie an der Stelle, die (x, z) am nächsten liegt
			local function hoeheAlt(x: number, z: number): number
				local bestD, bestY = math.huge, A.Y
				for m = 1, #alt - 1 do
					local o1, o2 = alt[m], alt[m + 1]
					local vx, vz = o2.X - o1.X, o2.Z - o1.Z
					local l2 = vx * vx + vz * vz
					local t = if l2 > 1e-9 then math.clamp(((x - o1.X) * vx + (z - o1.Z) * vz) / l2, 0, 1) else 0
					local d2 = (o1.X + vx * t - x) ^ 2 + (o1.Z + vz * t - z) ^ 2
					if d2 < bestD then
						bestD, bestY = d2, mische(o1.Y, o2.Y, t)
					end
				end
				return bestY
			end
			for k = a + 1, b - 1 do
				local anteil = (k - a) / (b - a)
				local ziel = anteil * gesamt
				while f < #fein - 1 and laengen[f + 1] < ziel do
					f += 1
				end
				local seg = laengen[f + 1] - laengen[f]
				local t = if seg > 1e-9 then (ziel - laengen[f]) / seg else 0
				local q = fein[f] + (fein[f + 1] - fein[f]) * t
				neu[k] = { q = q, y = mische(A.Y, B.Y, anteil) }
				-- Mitte und Ränder mindestens 0,3 über dem Gelände (das nach der alten Linie geebnet ist
				-- und neben der Schleife Stufen hat): Proben am Punkt und 1,5 Studs davor und dahinter
				local laengs = if seg > 1e-9 then (fein[f + 1] - fein[f]) / seg else richtA
				local quer = rechtsVon(laengs) * halb
				local boden = -math.huge
				for _, l in { -1.5, 0, 1.5 } do
					for _, sq in { -1, 0, 1 } do
						local c = q + laengs * l + quer * sq
						boden = math.max(boden, Weltkarte.hoehe(c.X, c.Z))
					end
				end
				neu[k].hoeher = math.max(0, hoeheAlt(q.X, q.Z) - neu[k].y, boden + 0.3 - neu[k].y)
			end
			-- Nie tiefer als die alte Linie daneben (nach ihr ebnet das Gelände den Boden ein) und nie
			-- zu nah am Gelände.
			-- Die nötige Anhebung wird weich verteilt (höchstens 0,03 je Punkt, auch auf die Punkte vor
			-- und hinter der Kurve), damit weder Knicke im Höhenverlauf noch flackernde Platten entstehen.
			local erhoeht = {}
			for k = math.max(1, a - 12), math.min(n, b + 12) do
				local heben = 0
				for j = a + 1, b - 1 do
					heben = math.max(heben, neu[j].hoeher - 0.03 * math.abs(k - j))
				end
				erhoeht[k] = heben
			end
			for k, heben in erhoeht do
				if k > a and k < b then
					p[k] = Vector3.new(neu[k].q.X, neu[k].y + heben, neu[k].q.Z)
				elseif heben > 0 then
					p[k] += Vector3.new(0, heben, 0)
				end
			end
			anzahl += 1
			i = b
		else
			i += 1
		end
	end
	return anzahl
end

local function neueLinie(s, prio: number)
	local p = table.clone(s.punkte)
	local geglaettet = if s.art == "Bruecke" then 0 else glaetteKnicke(p, s.breite / 2)
	local n = #p
	local bogen = table.create(n, 0)
	for i = 2, n do
		bogen[i] = bogen[i - 1] + flach(p[i] - p[i - 1]).Magnitude
	end
	local seg = {}
	for i = 1, n - 1 do
		local d = flach(p[i + 1] - p[i])
		seg[i] = if d.Magnitude > 1e-6 then d.Unit else (seg[i - 1] or Vector3.new(0, 0, 1))
	end
	if n < 2 then
		seg[1] = Vector3.new(0, 0, 1)
	end
	local richt = {}
	for i = 1, n do
		local a = seg[math.max(i - 1, 1)]
		local b = seg[math.min(i, math.max(n - 1, 1))]
		local m = a + b
		richt[i] = if m.Magnitude > 1e-6 then m.Unit else b
	end
	return {
		s = s,
		id = s.id,
		name = s.name,
		art = s.art,
		stil = s.stil,
		breite = s.breite,
		halb = s.breite / 2,
		gehweg = s.gehweg == true,
		p = p,
		bogen = bogen,
		laenge = bogen[n],
		seg = seg,
		richt = richt,
		n = n,
		prio = prio,
		geglaettet = geglaettet,
		stellen = {}, -- Knoten an dieser Linie: { info, arm }
	}
end

-- Segment und Anteil zu einer Bogenlänge s (außerhalb 0..laenge wird verlängert)
local function suche(L, s: number): (number, number)
	local n = L.n
	local b = L.bogen
	local i
	if s <= 0 then
		i = 1
	elseif s >= L.laenge then
		i = n - 1
	else
		local lo, hi = 1, n
		while hi - lo > 1 do
			local m = (lo + hi) // 2
			if b[m] <= s then
				lo = m
			else
				hi = m
			end
		end
		i = lo
	end
	local l = b[i + 1] - b[i]
	local t = if l > 1e-9 then (s - b[i]) / l else 0
	return i, t
end

-- Punkt auf der Mittellinie (Fahrbahn-Oberkante), Richtung und Rechts-Vektor bei Bogenlänge s
local function ort(L, s: number): (Vector3, Vector3, Vector3)
	local i, t = suche(L, s)
	local a, b = L.p[i], L.p[i + 1]
	local pos = a + (b - a) * t
	local r
	if t < 0 or t > 1 then
		r = L.seg[i]
	else
		local m = L.richt[i] * (1 - t) + L.richt[i + 1] * t
		r = if m.Magnitude > 1e-6 then m.Unit else L.seg[i]
	end
	return pos, r, rechtsVon(r)
end

-- Punktliste eines Streifens parallel zur Mittellinie (seitlich: + = rechts)
local function streifenPunkte(L, a: number, b: number, seitlich: number, hoch: number): { Vector3 }
	local liste = {}
	local function dazu(s: number)
		local pos, _, r = ort(L, s)
		table.insert(liste, pos + r * seitlich + Vector3.new(0, hoch, 0))
	end
	dazu(a)
	for i = 1, L.n do
		local s = L.bogen[i]
		if s > a + 0.05 and s < b - 0.05 then
			dazu(s)
		end
	end
	dazu(b)
	return liste
end

-- Passt die Strecke i..k als eine gerade Platte? (Zwischenpunkte nah genug an der Sehne)
local function passt(pk: { Vector3 }, i: number, k: number, tolSeite: number, tolHoehe: number): boolean
	local a, b = pk[i], pk[k]
	local d = flach(b - a)
	local l = d.Magnitude
	if l > MAX_PLATTE then
		return false
	end
	if l < 1e-6 then
		return true
	end
	local u = d / l
	for m = i + 1, k - 1 do
		local v = flach(pk[m] - a)
		local laengs = v:Dot(u)
		local quer = math.abs(v.X * u.Z - v.Z * u.X)
		if quer > tolSeite or laengs < -0.01 or laengs > l + 0.01 then
			return false
		end
		local y = a.Y + (b.Y - a.Y) * (laengs / l)
		if math.abs(pk[m].Y - y) > tolHoehe then
			return false
		end
	end
	return true
end

-- Zerlegt eine Punktliste in möglichst lange gerade Stücke { {i, k}, ... }
local function zerlege(pk: { Vector3 }, tolSeite: number, tolHoehe: number)
	local stuecke = {}
	local i = 1
	while i < #pk do
		local k = i + 1
		while k < #pk and passt(pk, i, k + 1, tolSeite, tolHoehe) do
			k += 1
		end
		table.insert(stuecke, { i, k })
		i = k
	end
	return stuecke
end

-- Knickwinkel (Bogenmaß) zwischen zwei Richtungen in der X-Z-Ebene
local function knick(a: Vector3, b: Vector3): number
	local fa, fb = flach(a), flach(b)
	if fa.Magnitude < 1e-6 or fb.Magnitude < 1e-6 then
		return 0
	end
	return math.acos(math.clamp(fa.Unit:Dot(fb.Unit), -1, 1))
end

-- Baut einen Streifen (Fahrbahn, Gehweg, Bordstein ...) als Folge gerader Platten.
-- In Kurven werden die Platten so verlängert, dass außen keine Lücke bleibt; jede zweite Platte
-- liegt VERSATZ tiefer, damit die Überlappungen nicht flackern.
-- opt: { breite, dicke, farbe, material, parent, name, extA, extB, tolSeite, tolHoehe,
--        paritaet (0/1 für die erste Platte), paritaetEnde, versatz, deko }
-- Liefert die Parität der ersten und der letzten Platte.
local function streifen(punkte: { Vector3 }, opt): (number, number)
	local stuecke = zerlege(punkte, opt.tolSeite or 0.1, opt.tolHoehe or 0.03)
	if opt.paritaet ~= nil and opt.paritaetEnde ~= nil and (opt.paritaet + #stuecke - 1) % 2 ~= opt.paritaetEnde then
		-- beide Enden sind vorgegeben: das längste teilbare Stück in zwei Platten teilen
		local bestNr, bestL = nil, 0
		for nr, st in stuecke do
			local l = (punkte[st[2]] - punkte[st[1]]).Magnitude
			if st[2] - st[1] >= 2 and l > bestL then
				bestNr, bestL = nr, l
			end
		end
		if bestNr then
			local st = stuecke[bestNr]
			local mitte = (st[1] + st[2]) // 2
			table.insert(stuecke, bestNr + 1, { mitte, st[2] })
			st[2] = mitte
		end
	end
	local anzahl = #stuecke
	local par = opt.paritaet or 0
	if opt.paritaet == nil and opt.paritaetEnde ~= nil then
		par = (opt.paritaetEnde - (anzahl - 1)) % 2
	end
	local halb = opt.breite / 2
	-- Steile Kurven: zwei geneigte Platten, die sich im Knick überlappen, können sich trotz
	-- Versatz kreuzen. Dort wird die tiefere Platte so weit abgesenkt, wie es die Neigung verlangt.
	local noetig = {}
	if opt.adaptiv then
		local function steigung(st)
			local a, b = punkte[st[1]], punkte[st[2]]
			local l = flach(b - a).Magnitude
			return if l > 1e-6 then (b.Y - a.Y) / l else 0
		end
		for nr = 1, anzahl - 1 do
			local s1, s2 = stuecke[nr], stuecke[nr + 1]
			local w = knick(punkte[s2[2]] - punkte[s2[1]], punkte[s1[2]] - punkte[s1[1]])
			local g1, g2 = steigung(s1), steigung(s2)
			local u = halb * math.tan(math.min(w, 1.2)) + 0.1 -- Länge der Überlappung
			local r = math.sqrt(halb * halb + u * u) -- größter Abstand vom Knick
			local g = math.max(math.abs(g1), math.abs(g2))
			noetig[nr] = math.min(0.03 + math.abs(g1 - g2) * u + g * 2 * math.sin(w / 2) * r, 0.14)
		end
	end
	for nr, st in stuecke do
		local a, b = punkte[st[1]], punkte[st[2]]
		local extA = if nr == 1 then (opt.extA or 0) else 0
		local extB = if nr == anzahl then (opt.extB or 0) else 0
		if nr > 1 then
			local v = stuecke[nr - 1]
			local w = knick(b - a, a - punkte[v[1]])
			extA = halb * math.tan(math.min(w, 1.2) / 2) + 0.02
		end
		if nr < anzahl then
			local v = stuecke[nr + 1]
			local w = knick(punkte[v[2]] - b, b - a)
			extB = halb * math.tan(math.min(w, 1.2) / 2) + 0.02
		end
		local tiefer = 0
		if (par + nr - 1) % 2 == 1 then
			tiefer = math.max(opt.versatz or VERSATZ, noetig[nr - 1] or 0, noetig[nr] or 0)
		end
		local unten = Vector3.new(0, -tiefer, 0)
		platte(
			opt.name,
			a + unten,
			b + unten,
			opt.breite,
			opt.dicke,
			extA,
			extB,
			opt.farbe,
			opt.material,
			opt.parent,
			opt.deko
		)
	end
	return par, (par + anzahl - 1) % 2
end

-- Kürzester Abstand Punkt-Strecke in X-Z, liefert (Abstand², t)
local function streckenAbstand2(px, pz, ax, az, bx, bz): (number, number)
	local vx, vz = bx - ax, bz - az
	local l2 = vx * vx + vz * vz
	local t = 0
	if l2 > 1e-9 then
		t = math.clamp(((px - ax) * vx + (pz - az) * vz) / l2, 0, 1)
	end
	local qx, qz = ax + vx * t - px, az + vz * t - pz
	return qx * qx + qz * qz, t
end

-- Winkel eines Vektors b, gemessen von a aus in Richtung der Seite w (0..360 Grad)
local function winkelZurSeite(a: Vector3, w: Vector3, b: Vector3): number
	local g = math.deg(math.atan2(b:Dot(w), b:Dot(a)))
	if g < 0 then
		g += 360
	end
	return g
end

-- Richtung eines Arms (vom Knoten weg), gemittelt über die ersten 12 Studs
local function armRichtung(L, sK: number, d: number): Vector3
	local laenge = math.max(math.min(12, if d == 1 then L.laenge - sK else sK), 1)
	local a = ort(L, sK)
	local b = ort(L, sK + d * laenge)
	local v = flach(b - a)
	if v.Magnitude < 1e-6 then
		local _, r = ort(L, sK)
		return r * d
	end
	return v.Unit
end

-- Sucht alle Knoten (und Stoßstellen ohne Knoten), ihre Arme und die Art des Knotens:
--   "Ende"      ein Arm (Sackgasse, Tor einer Zone, Stadtring)
--   "Uebergang" zwei Arme fast in einer Linie (Straße geht in Brücke über ...)
--   "Ecke"      zwei Arme im Winkel
--   "Kreuzung"  drei oder mehr Arme
-- Bei Ecke und Kreuzung gibt es eine Kreuzungsplatte ("eckig" oder "rund").
-- Straßenende vor dem Tor eines Orts? (Die Sackgassen in Wackelhausen enden an einer Absperrung.)
local function istTor(info): boolean
	if info.art ~= "Ende" or not info.echt then
		return false
	end
	local zone = Weltkarte.zoneAn(info.pos.X, info.pos.Z)
	return not (zone and zone.id == "Wackelhausen")
end

local function analysiereKnoten(linien)
	local kandidaten = {}
	for id, k in Weltkarte.Knoten do
		table.insert(kandidaten, { id = id, x = k.x, z = k.z, y = k.y, echt = true })
	end
	for _, L in linien do
		for _, ende in { L.p[1], L.p[L.n] } do
			local schonDa = false
			for _, c in kandidaten do
				if (c.x - ende.X) ^ 2 + (c.z - ende.Z) ^ 2 < 1 then
					schonDa = true
					break
				end
			end
			if not schonDa then
				local id = string.format("P%d_%d", math.round(ende.X), math.round(ende.Z))
				table.insert(kandidaten, { id = id, x = ende.X, z = ende.Z, y = ende.Y, echt = false })
			end
		end
	end
	table.sort(kandidaten, function(a, b)
		return a.id < b.id
	end)

	local infos, nachId = {}, {}
	for _, k in kandidaten do
		local info = { id = k.id, echt = k.echt, arme = {}, pos = Vector3.new(k.x, k.y or 0, k.z) }
		for _, L in linien do
			local bestD, bestS = math.huge, 0
			for i = 1, L.n - 1 do
				local a, b = L.p[i], L.p[i + 1]
				local d2, t = streckenAbstand2(k.x, k.z, a.X, a.Z, b.X, b.Z)
				if d2 < bestD then
					bestD = d2
					bestS = L.bogen[i] + t * (L.bogen[i + 1] - L.bogen[i])
				end
			end
			-- Eine geglättete Linie läuft bis zu 3 Studs neben ihrem Knoten aus der Weltkarte vorbei
			local grenze2 = if k.echt and L.geglaettet > 0 then 9 else 1
			if bestD < grenze2 then
				for _, d in { -1, 1 } do
					local frei = if d == 1 then L.laenge - bestS else bestS
					if frei > 0.5 then
						local arm = {
							L = L,
							sK = bestS,
							d = d,
							richtung = armRichtung(L, bestS, d),
							halb = L.halb,
							gehweg = L.gehweg,
							prio = L.prio,
							info = info,
							schnitt = 0,
							ext = 0,
						}
						table.insert(info.arme, arm)
						table.insert(L.stellen, { info = info, arm = arm })
					end
				end
			end
		end
		local arme = info.arme
		if #arme > 0 then
			local p = ort(arme[1].L, arme[1].sK)
			if flach(p - info.pos).Magnitude > 0.5 then
				info.pos = p -- Knoten neben einer geglätteten Linie: auf die Linie setzen
			elseif k.y == nil then
				info.pos = Vector3.new(k.x, p.Y, k.z)
			end
			if #arme == 1 then
				info.art = "Ende"
			elseif #arme == 2 then
				-- Läuft eine Straße durch den Knoten (VulkanFuss), geht sie dort einfach weiter.
				local gerade = arme[1].richtung:Dot(arme[2].richtung) < -0.94
				info.art = if gerade or arme[1].L == arme[2].L then "Uebergang" else "Ecke"
			else
				info.art = "Kreuzung"
			end
			table.insert(infos, info)
			nachId[info.id] = info
		end
	end

	for _, info in infos do
		local arme = info.arme
		if info.art == "Ecke" or info.art == "Kreuzung" then
			local hMax, hMin = 0, math.huge
			local eckig = true
			for i, a in arme do
				hMax = math.max(hMax, a.halb)
				hMin = math.min(hMin, a.halb)
				for j = i + 1, #arme do
					local b = arme[j]
					local c = math.abs(a.richtung:Dot(b.richtung))
					if not (c < 0.02 or c > 0.9998) or math.abs(a.halb - b.halb) > 0.01 then
						eckig = false
					end
				end
			end
			local haupt = arme[1]
			for _, a in arme do
				if a.prio < haupt.prio then
					haupt = a
				end
			end
			info.haupt = haupt
			if eckig then
				-- rechtwinklig und gleich breit (Wackelhausen): quadratische Platte
				info.platte = "eckig"
				info.radius = hMax * math.sqrt(2)
				for _, a in arme do
					a.schnitt = hMax
					a.ext = 0.1
				end
			else
				-- sonst runde Platte. Jeder Arm endet dort, wo sich sein Rand mit dem Rand eines
				-- Nachbararms schneidet; so überlappen sich zwei Arme nie (kein Flackern).
				-- Die Platte ist so groß, dass sie alle Arm-Enden erreicht (keine Lücke).
				local R = hMax
				for _, a in arme do
					local e = 0
					for _, b in arme do
						local w = knick(a.richtung, b.richtung)
						if b ~= a and w > 0.01 and w < math.pi - 0.01 then
							e = math.max(e, (b.halb + a.halb * math.cos(w)) / math.sin(w))
						end
					end
					a.schnitt = e + 0.2
					a.ext = 0.15
					R = math.max(R, math.sqrt(a.schnitt * a.schnitt + a.halb * a.halb) + 0.05)
				end
				info.platte = "rund"
				info.radius = R
			end
			-- Die Platte liegt so hoch wie die höchste Fahrbahn auf ihr (steile Arme an KreuzN und KreuzO).
			-- Sonst gäbe es am Armende eine Stufe, und das Gelände (Weltkarte) stäche durch die Platte.
			local kY = info.pos.Y
			local R = info.radius
			for _, a in arme do
				local L = a.L
				for i = 1, L.n do
					local e = a.d * (L.bogen[i] - a.sK)
					if e >= -0.01 and e <= R + 1 then
						kY = math.max(kY, L.p[i].Y)
					end
				end
			end
			info.pos = Vector3.new(info.pos.X, kY, info.pos.Z)
			-- Fahrbahn nahe der Platte nie tiefer als die Platte (sonst stünde die Platte heraus)
			for _, a in arme do
				local L = a.L
				for i = 1, L.n do
					local e = a.d * (L.bogen[i] - a.sK)
					if e >= -0.01 and e <= R + 9 then
						local p = L.p[i]
						local ziel = if e <= R + 1 then kY else mische(kY, p.Y, (e - R - 1) / 8)
						if ziel > p.Y then
							L.p[i] = Vector3.new(p.X, ziel, p.Z)
						end
					end
				end
			end
		elseif info.art == "Uebergang" and arme[1].L ~= arme[2].L then
			local a1, a2 = arme[1], arme[2]
			-- Stoßstelle zweier Straßen: beide enden genau am Knoten auf gleicher Höhe (bündig).
			-- Ein kleiner Knick wird von einem Füllstück unter der Stoßstelle geschlossen.
			a1.stoss = true
			a2.stoss = true
			-- echter Knick aus den Segmenten direkt am Knoten
			local function segment(a)
				local i = suche(a.L, a.sK + a.d * 0.5)
				return a.L.seg[i] * a.d
			end
			local w = knick(segment(a1), -segment(a2))
			if w > math.rad(1) then
				-- Die später gebaute Straße beginnt ein Stück hinter dem Knoten (keine Überlappung);
				-- ein etwas tieferes Füllstück schließt die keilförmige Lücke.
				if a2.prio < a1.prio then
					a1, a2 = a2, a1
				end
				a2.stossAbstand = a2.halb * math.tan(math.min(w, 1)) + 0.05
				info.knickWinkel = w
				info.stossVorne, info.stossHinten = a1, a2
			end
		elseif info.art == "Ende" and string.sub(info.id, 1, 4) == "Ring" then
			-- Am Stadtring liegt die Ausfahrt knapp über dem Ring-Asphalt der Stadt (Oberkante 8,70 und
			-- 8,73), damit die Flächen dort, wo sie sich überlappen, nicht flackern. Nach 4 Studs
			-- geht sie sanft (über 16 Studs) in den Höhenverlauf der Weltkarte über.
			local a = arme[1]
			local L = a.L
			local ziel = Weltkarte.STADT.strasse + RING_UEBER
			for i = 1, L.n do
				local e = a.d * (L.bogen[i] - a.sK)
				if e >= -0.01 and e <= 20 then
					local q = L.p[i]
					local y = if e <= 4 then ziel else mische(ziel, q.Y, (e - 4) / 16)
					if y > q.Y then
						L.p[i] = Vector3.new(q.X, y, q.Z)
					end
				end
			end
			info.pos = Vector3.new(info.pos.X, math.max(info.pos.Y, ziel), info.pos.Z)
		elseif istTor(info) then
			-- Tor eines Orts am Straßenende (Hoftor, Werkstor, Bucht ...): die letzten ENDSTUECK
			-- Studs liegen eben genau auf Knotenhöhe, davor 12 Studs sanfter Übergang. Dort schließen
			-- Torplätze, Rampen und Parkplätze der Orte knapp unter der Fahrbahn an.
			local a = arme[1]
			local L = a.L
			local anpassung = TOR_ANPASSUNG[info.id]
			local yK = info.pos.Y - (if anpassung then anpassung.tiefer else 0)
			for i = 1, L.n do
				local e = a.d * (L.bogen[i] - a.sK)
				if e >= -0.01 and e <= ENDSTUECK + 12 then
					local q = L.p[i]
					local y = if e <= ENDSTUECK then yK else mische(yK, q.Y, (e - ENDSTUECK) / 12)
					L.p[i] = Vector3.new(q.X, y, q.Z)
				end
			end
			info.torEnde = true
		end
	end
	return infos, nachId
end

-- Erlaubte Abschnitte einer Linie. grenze(arm) liefert (e, ext) oder nil:
--   e   = so weit vom Knoten entfernt beginnt der Abschnitt (negativ = über den Knoten hinaus)
--   ext = so weit darf die Platte am Rand in den gesperrten Bereich hineinragen
-- Ergebnis: { { a, b, extA, extB, armA, armB } } (armA/armB = Arm an diesem Rand oder nil)
local function abschnitte(L, grenze)
	local lo, loExt, loArm = 0, 0, nil
	local hi, hiExt, hiArm = L.laenge, 0, nil
	local loecher = {}
	for _, st in L.stellen do
		local arm = st.arm
		local e, ext = grenze(arm)
		if e then
			if arm.d == 1 and arm.sK < 0.5 then
				lo, loExt, loArm = arm.sK + e, ext or 0, arm
			elseif arm.d == -1 and arm.sK > L.laenge - 0.5 then
				hi, hiExt, hiArm = arm.sK - e, ext or 0, arm
			else
				local l = loecher[st.info]
				if not l then
					l = { a = arm.sK, b = arm.sK, extA = 0, extB = 0 }
					loecher[st.info] = l
				end
				if arm.d == 1 then
					l.b, l.extB, l.armB = arm.sK + e, ext or 0, arm
				else
					l.a, l.extA, l.armA = arm.sK - e, ext or 0, arm
				end
			end
		end
	end
	local liste = {}
	for _, l in loecher do
		table.insert(liste, l)
	end
	table.sort(liste, function(x, y)
		return x.a < y.a
	end)
	local ergebnis = {}
	local a, extA, armA = lo, loExt, loArm
	for _, l in liste do
		if l.a - a > 0.3 then
			table.insert(ergebnis, { a, l.a, extA, l.extA, armA, l.armA })
		end
		a, extA, armA = l.b, l.extB, l.armB
	end
	if hi - a > 0.3 then
		table.insert(ergebnis, { a, hi, extA, hiExt, armA, hiArm })
	end
	return ergebnis
end

----------------------------------------------------------------------
-- 4. Fahrbahnen und Kreuzungsplatten
----------------------------------------------------------------------

-- Flaches Dreieck (WedgePart, Dicke senkrecht). ecke = Ecke mit rechtem Winkel,
-- p1/p2 = die beiden anderen Ecken (waagrecht), oben = Höhe der Oberseite.
local function dreieck(name, ecke: Vector3, p1: Vector3, p2: Vector3, oben: number, farbe, material, parent)
	local l1, l2 = flach(p1 - ecke), flach(p2 - ecke)
	if l1.Magnitude < 0.06 or l2.Magnitude < 0.06 then
		return nil
	end
	local z = -l1.Unit
	local y = l2.Unit
	local x = y:Cross(z)
	local c = flach(ecke) + y * (l2.Magnitude / 2) - z * (l1.Magnitude / 2)
	c = Vector3.new(c.X, oben - DICKE / 2, c.Z)
	return keil(
		name,
		Vector3.new(DICKE, l2.Magnitude, l1.Magnitude),
		CFrame.fromMatrix(c, x, y, z),
		farbe,
		material,
		parent
	)
end

-- Außen an einer geknickten Stoßstelle bleibt zwischen den Enden der beiden Straßen ein Keil
-- (Knoten O, Außenecken A und B, Gehrungsspitze M). Zwei rechtwinklige Dreiecke füllen ihn genau.
local function fuellKeil(info, a1, a2, farbe, material, parent)
	local O = info.pos
	local _, r1 = ort(a1.L, a1.sK + a1.d * 0.3)
	local _, r2 = ort(a2.L, a2.sK + a2.d * 0.3)
	local d1 = flach(r1 * -a1.d).Unit -- Fahrtrichtung auf a1 zum Knoten hin
	local d2 = flach(r2 * a2.d).Unit -- Fahrtrichtung auf a2 vom Knoten weg
	local seite = if d2:Dot(rechtsVon(d1)) > 0 then -1 else 1 -- Außenseite des Knicks
	local A = O + rechtsVon(d1) * (seite * a1.halb)
	local B = O + rechtsVon(d2) * (seite * a2.halb)
	-- Schnitt der Außenränder: A + t*d1 = B - s*d2
	local det = d1.X * d2.Z - d1.Z * d2.X
	if math.abs(det) < 1e-4 then
		return
	end
	local q = B - A
	local t = (q.X * d2.Z - q.Z * d2.X) / det
	if t < 0 or t > 6 then
		return
	end
	local M = A + d1 * t
	local oben = O.Y - FUELL_TIEFER
	dreieck("Fahrbahn", A, O, M, oben, farbe, material, parent)
	dreieck("Fahrbahn", B, O, M, oben, farbe, material, parent)
end

local function istRing(info): boolean
	return info.art == "Ende" and string.sub(info.id, 1, 4) == "Ring"
end

-- Wo endet die Fahrbahn an einem Knoten? (Kreuzungsplatten füllen die Mitte)
local function fahrbahnGrenze(arm)
	local info = arm.info
	if info.platte then
		return arm.schnitt, arm.ext
	elseif arm.stoss then
		return arm.stossAbstand or 0, 0
	elseif info.art == "Ende" then
		return 0, 0 -- Straßenende: die Platte endet genau am Knoten (siehe vorgabe)
	end
	return nil
end

local function baueFahrbahnen(linien, infos, ordner: Instance)
	-- An Stoßstellen und Straßenenden liegt die Platte genau auf der Sollhöhe (Parität 0, nicht
	-- abgesenkt): dort schließen Brücken, Tore und Parkplätze der Orte bündig an.
	local function vorgabe(arm): number?
		if arm and (arm.stoss or arm.info.art == "Ende") then
			return 0
		end
		return nil
	end

	for _, L in linien do
		local feldweg = L.art == "Feldweg"
		local holz = L.stil == "Bachbruecke" -- kleine Holzbrücke: Bohlenbelag statt Asphalt
		local liste = abschnitte(L, fahrbahnGrenze)
		for _, ab in liste do
			local a, b, extA, extB, armA, armB = ab[1], ab[2], ab[3], ab[4], ab[5], ab[6]
			local opt = {
				name = "Fahrbahn",
				breite = L.breite,
				dicke = DICKE,
				farbe = if holz then FARBE.Holz elseif feldweg then FARBE.Feldweg else FARBE.Asphalt,
				material = if holz
					then Enum.Material.WoodPlanks
					elseif feldweg then Enum.Material.Ground
					else Enum.Material.Asphalt,
				parent = ordner,
				extA = extA,
				extB = extB,
				tolSeite = 0.03,
				tolHoehe = 0.03,
				versatz = VERSATZ_FAHRBAHN,
				adaptiv = true,
			}
			opt.paritaet = vorgabe(armA)
			opt.paritaetEnde = vorgabe(armB)
			-- Vor einem Tor: das letzte Stück (eben, siehe analysiereKnoten) ist eine einzige gerade
			-- Platte genau auf Knotenhöhe. Die Straße davor endet mit einer abgesenkten Platte.
			local sa, sb = a, b
			for _, ende in { { armA, 1 }, { armB, -1 } } do
				local arm, richtung = ende[1], ende[2]
				if arm and arm.info.torEnde and sb - sa > 2 * ENDSTUECK then
					local sE = arm.sK + arm.d * ENDSTUECK
					local pK = ort(L, arm.sK)
					local pE, rE = ort(L, sE)
					local w = knick(pK - pE, rE * -arm.d)
					local ueber = L.halb * math.tan(math.min(w, 1.2) / 2) + 0.3
					-- schräg an eine achsparallele Kante: so weit über den Knoten hinaus, bis sie bedeckt ist
					local vor = 0
					local anpassung = TOR_ANPASSUNG[arm.info.id]
					if anpassung and anpassung.schraeg then
						local u = flach(pK - pE).Unit
						local zurAchse = math.min(math.abs(u.X), math.abs(u.Z)) / math.max(math.abs(u.X), math.abs(u.Z))
						vor = L.halb * zurAchse + 0.1 -- halb * tan(Winkel zur nächsten Achse)
					end
					platte("Fahrbahn", pE, pK, L.breite, DICKE, ueber, vor, opt.farbe, opt.material, ordner)
					if richtung == 1 then
						sa, opt.paritaet, opt.extA = sE, 1, ueber
					else
						sb, opt.paritaetEnde, opt.extB = sE, 1, ueber
					end
				end
			end
			streifen(streifenPunkte(L, sa, sb, 0, 0), opt)
			-- Feldweg: schmaler Grasstreifen in der Mitte
			if feldweg and b - a > 8 then
				streifen(streifenPunkte(L, a + 3, b - 3, 0, 0.09), {
					name = "Grasnarbe",
					breite = 1.6,
					dicke = 0.3,
					farbe = FARBE.Grasnarbe,
					material = Enum.Material.Grass,
					parent = ordner,
					tolSeite = 0.12,
					tolHoehe = 0.03,
					deko = true,
				})
			end
		end

		-- Am Stadtring: kurzes Anschlussstück, das 3 Studs unter die Ringstraße der Stadt reicht.
		-- Es liegt unter dem Ring-Asphalt (Oberkante 8,70) und unter dem Anfang der Ausfahrt.
		for _, st in L.stellen do
			if istRing(st.info) then
				local arm = st.arm
				local unter = Vector3.new(0, Weltkarte.STADT.strasse - VERSATZ_FAHRBAHN, 0)
				local pA = flach(ort(L, arm.sK - arm.d * 3)) + unter
				local pB = flach(ort(L, arm.sK + arm.d * 0.3)) + unter
				platte("Fahrbahn", pA, pB, L.breite, DICKE, 0, 0, FARBE.Asphalt, Enum.Material.Asphalt, ordner)
			end
		end
	end

	-- Füllstücke an Stoßstellen mit Knick (etwas tiefer als die Fahrbahn, ohne Überlappung):
	--   * ein Stück unter dem Anfang der hinteren Straße (dort, wo sie zurückgesetzt beginnt)
	--   * zwei flache Dreiecke, die außen den Keil bis zur Gehrungsspitze füllen
	for _, info in infos do
		if info.knickWinkel then
			local a1, a2 = info.stossVorne, info.stossHinten
			local feld = a1.L.art == "Feldweg" and a2.L.art == "Feldweg"
			local farbe = if feld then FARBE.Feldweg else FARBE.Asphalt
			local material = if feld then Enum.Material.Ground else Enum.Material.Asphalt
			local tiefer = Vector3.new(0, -FUELL_TIEFER, 0)
			local pA = ort(a2.L, a2.sK)
			local pB = ort(a2.L, a2.sK + a2.d * (a2.stossAbstand + 0.4))
			platte("Fahrbahn", pA + tiefer, pB + tiefer, 2 * a2.halb, DICKE, 0, 0, farbe, material, ordner)
			fuellKeil(info, a1, a2, farbe, material, ordner)
		end
	end

	-- Kreuzungsplatten (etwas tiefer als die Fahrbahn, die Fahrbahnen ragen leicht darüber)
	for _, info in infos do
		if info.platte then
			local alleFeldweg = true
			for _, a in info.arme do
				if a.L.art ~= "Feldweg" then
					alleFeldweg = false
				end
			end
			local farbe = if alleFeldweg then FARBE.Feldweg else FARBE.Asphalt
			local material = if alleFeldweg then Enum.Material.Ground else Enum.Material.Asphalt
			local y = info.pos.Y - PLATTEN_TIEFER - DICKE / 2
			local mitte = Vector3.new(info.pos.X, y, info.pos.Z)
			if info.platte == "eckig" then
				local u = info.haupt.richtung
				local seite = 2 * info.haupt.halb
				local cf = CFrame.lookAt(mitte, mitte + u)
				block("Kreuzung", Vector3.new(seite, DICKE, seite), cf, farbe, material, ordner)
			else
				local d = 2 * info.radius
				zylinder("Kreuzung", DICKE, d, CFrame.new(mitte) * SENKRECHT, farbe, material, ordner)
			end
		end
	end
end

----------------------------------------------------------------------
-- 5. Markierungen (Mittellinie, Zebrastreifen)
----------------------------------------------------------------------

local function hatZebra(info): boolean
	if info.platte ~= "eckig" then
		return false
	end
	local zone = Weltkarte.zoneAn(info.pos.X, info.pos.Z)
	return zone ~= nil and zone.id == "Wackelhausen"
end

local function markierungGrenze(arm)
	local info = arm.info
	if info.platte then
		return arm.schnitt + (if hatZebra(info) then 7 else 4), 0
	elseif info.art == "Ende" then
		return 3, 0
	end
	return nil
end

-- Bogenlänge auf L am nächsten zu (x, z) und der Abstand dorthin
local function stationBei(L, x: number, z: number): (number, number)
	local bestD, bestS = math.huge, 0
	for i = 1, L.n - 1 do
		local a, b = L.p[i], L.p[i + 1]
		local vx, vz = b.X - a.X, b.Z - a.Z
		local l2 = vx * vx + vz * vz
		local t = if l2 > 1e-9 then math.clamp(((x - a.X) * vx + (z - a.Z) * vz) / l2, 0, 1) else 0
		local d2 = (a.X + vx * t - x) ^ 2 + (a.Z + vz * t - z) ^ 2
		if d2 < bestD then
			bestD, bestS = d2, L.bogen[i] + t * (L.bogen[i + 1] - L.bogen[i])
		end
	end
	return bestS, math.sqrt(bestD)
end

-- Zusätzliche Zebrastreifen vor den beiden Toren des Spielplatzes in Wackelhausen
local ZEBRA_TORE = {
	{ strasse = "Ahornweg", x = 326, z = -570 },
	{ strasse = "Lindenweg", x = 280, z = -637 },
}

local function baueMarkierungen(linien, infos, ordner: Instance)
	local heben = Vector3.new(0, 0.06, 0)
	-- Zebrastreifen { L, von, bis } (Bogenlängen; die Mittellinie spart sie aus)
	local zebras = {}
	for _, info in infos do
		if hatZebra(info) then
			for _, arm in info.arme do
				local von = arm.sK + arm.d * (arm.schnitt + 1)
				table.insert(zebras, { L = arm.L, von = von, bis = von + arm.d * 4, halb = arm.halb })
			end
		end
	end
	for _, tor in ZEBRA_TORE do
		for _, L in linien do
			if L.id == tor.strasse then
				local s, d = stationBei(L, tor.x, tor.z)
				if d < 1 and s > 12 and s < L.laenge - 12 then
					table.insert(zebras, { L = L, von = s - 2, bis = s + 2, halb = L.halb })
				end
			end
		end
	end
	local function aufZebra(L, a: number, b: number): boolean
		for _, zb in zebras do
			if
				zb.L == L
				and math.max(a, b) > math.min(zb.von, zb.bis) - 1
				and math.min(a, b) < math.max(zb.von, zb.bis) + 1
			then
				return true
			end
		end
		return false
	end

	for _, L in linien do
		if L.s.mittellinie and L.stil ~= "Bachbruecke" then
			for _, ab in abschnitte(L, markierungGrenze) do
				local a, b = ab[1], ab[2]
				local s = a + 1
				while s + STRICH_LAENGE <= b - 1 do
					if not aufZebra(L, s, s + STRICH_LAENGE) then
						local pA = ort(L, s)
						local pB = ort(L, s + STRICH_LAENGE)
						-- Wo die Fahrbahn unter dem Strich nach oben knickt (vor Kreuzungsplatten), liegt
						-- die gerade Sehne tiefer als die Straße: um so viel anheben
						local knickHoch = 0
						for k = 1, 5 do
							local t = k / 6
							local p = ort(L, s + STRICH_LAENGE * t)
							knickHoch = math.max(knickHoch, p.Y - mische(pA.Y, pB.Y, t))
						end
						local extra = math.min(knickHoch, 0.1)
						local h = heben + Vector3.new(0, extra, 0)
						-- um die Anhebung dicker, damit der Strich unten nicht über der Fahrbahn schwebt
						platte("Mittellinie", pA + h, pB + h, 0.5, 0.22 + extra, 0, 0, FARBE.Linie, nil, ordner, true)
					end
					s += STRICH_ABSTAND
				end
			end
		end
	end

	-- Zebrastreifen in Wackelhausen auf jedem Arm direkt hinter der Kreuzung (und an den Toren)
	for _, zb in zebras do
		local L = zb.L
		local anzahl = math.floor((2 * zb.halb - 1) / 3)
		local pA, _, rA = ort(L, zb.von)
		local pB, _, rB = ort(L, zb.bis)
		for k = 0, anzahl - 1 do
			local quer = -(anzahl - 1) * 1.5 + 3 * k
			platte(
				"Zebrastreifen",
				pA + rA * quer + heben,
				pB + rB * quer + heben,
				1.6,
				0.07,
				0,
				0,
				FARBE.Linie,
				nil,
				ordner,
				true
			)
		end
	end
end

----------------------------------------------------------------------
-- 5. Markierungen (Mittellinie, Zebrastreifen)
----------------------------------------------------------------------

----------------------------------------------------------------------
-- 6. Gehwege, Bordsteine und Wegpunkte
----------------------------------------------------------------------
-- Ein Gehweg (6 breit) liegt auf jeder Seite direkt neben der Fahrbahn, Oberkante +0,35.
-- Darauf liegt zur Fahrbahn hin die Bordsteinkante (0,6 breit, etwas höher und heller).
-- An Kreuzungen hören die Gehwege so auf, dass sie nie über eine Fahrbahn laufen:
--   * Neben einem rechtwinklig abzweigenden Arm endet der Gehweg an dessen Fahrbahnrand
--     (wichtigere Straße) oder am äußeren Rand von dessen Gehweg (weniger wichtige Straße).
--     So gehört jedes Eck-Quadrat genau einem Gehweg.
--   * Außen um eine Ecke (270 Grad) läuft der Gehweg der wichtigeren Straße bis zum Ende weiter.
--   * Endet ein Gehweg an einer Fahrbahn oder ins Leere, bekommt er eine Bordsteinkante quer.

-- Grenze eines Gehwegs an einem Knoten. seite = +1 (rechts der Linie) oder -1 (links).
-- Liefert { e = Gehweg-Anfang, eBord = Bordstein-Anfang, kante = Querkante nötig }
local function gehwegGrenze(arm, seite: number)
	local info = arm.info
	if istRing(info) then
		-- Am Stadtring: Der äußere Ring-Gehweg der Stadt (Oberkante 8,95/8,98) lässt an den
		-- Ausfahrten nur für die Fahrbahn eine Lücke (±9,1) und endet dort bei r ≈ 162,2 (bei ±15)
		-- bis 162,6 (bei ±9,2), weil die Ausfahrt auf einer Ecke des 32-Ecks liegt. Der Gehweg
		-- beginnt bei r ≈ 162,15 knapp auf dessen Kante (keine Lücke, 0,13 höher, kein Flackern);
		-- der Bordstein läuft bis an den Ring-Asphalt und schließt den Spalt zwischen Fahrbahn (±9)
		-- und Ring-Gehweg (±9,1).
		return { e = 1.15, eBord = 0, kante = false }
	end
	local _, _, r = ort(arm.L, arm.sK)
	local w = r * seite
	local bestW, nachbar = 400, nil
	for _, b in info.arme do
		if b ~= arm then
			local g = winkelZurSeite(arm.richtung, w, b.richtung)
			if g > 0.5 and g < bestW then
				bestW, nachbar = g, b
			end
		end
	end
	if not nachbar then
		return { e = 0, eBord = 0, kante = true } -- Sackgasse
	end
	local hB = nachbar.halb
	local gB = if nachbar.gehweg then GEHWEG else 0
	local wichtiger = arm.prio < nachbar.prio
	if bestW >= 60 and bestW <= 120 then
		if wichtiger or gB == 0 then
			return { e = hB, eBord = hB, kante = true }
		end
		return { e = hB + gB, eBord = hB + gB, kante = false }
	elseif bestW > 120 and bestW < 240 then
		if nachbar.gehweg then
			return { e = 0, eBord = 0, kante = false }
		end
		-- fast gerade weiter ohne Gehweg: bei einem Knick so weit zurück, dass der Gehweg
		-- nicht über die schräg ankommende Fahrbahn reicht
		local wi = math.rad(bestW)
		local e = math.max(0, (arm.halb + GEHWEG) * math.sin(wi) / -math.cos(wi) + 0.1)
		return { e = e, eBord = e, kante = true }
	elseif bestW >= 240 and bestW <= 300 then
		if gB > 0 and wichtiger then
			return { e = -(hB + gB), eBord = -(hB + BORD_BREITE), kante = false }
		end
		return { e = -hB, eBord = -hB, kante = false }
	elseif bestW < 180 then
		-- schräger Arm (kommt im Bauplan nicht vor): vorsichtig weit genug zurück
		local wi = math.rad(bestW)
		local e = (hB + gB + (arm.halb + GEHWEG) * math.abs(math.cos(wi))) / math.max(math.sin(wi), 0.2)
		return { e = e, eBord = e, kante = true }
	end
	return { e = 0, eBord = 0, kante = true }
end

local function baueGehwege(linien, ordner: Instance, wegpunkte: { Vector3 })
	for _, L in linien do
		if L.gehweg then
			local h = L.halb
			for _, seite in { 1, -1 } do
				local grenzen = {}
				local function grenzeVon(arm)
					local g = grenzen[arm]
					if not g then
						g = gehwegGrenze(arm, seite)
						grenzen[arm] = g
					end
					return g
				end

				-- Gehwegplatten
				local platten = abschnitte(L, function(arm)
					return grenzeVon(arm).e, 0
				end)
				for _, ab in platten do
					local a, b = ab[1], ab[2]
					streifen(streifenPunkte(L, a, b, seite * (h + GEHWEG / 2), BORD), {
						name = "Gehweg",
						breite = GEHWEG,
						dicke = DICKE,
						farbe = FARBE.Gehweg,
						material = Enum.Material.Concrete,
						parent = ordner,
						tolSeite = 0.08,
						tolHoehe = 0.03,
					})
					-- Wegpunkte für Bewohner in der Mitte des Gehwegs
					local s = a + 6
					while s <= b - 6 do
						local p, _, r = ort(L, s)
						table.insert(wegpunkte, p + r * (seite * (h + GEHWEG / 2)) + Vector3.new(0, BORD + 0.5, 0))
						s += 20
					end
				end

				-- Bordstein längs der Fahrbahn
				local borde = abschnitte(L, function(arm)
					return grenzeVon(arm).eBord, 0
				end)
				for _, ab in borde do
					streifen(streifenPunkte(L, ab[1], ab[2], seite * (h + BORD_BREITE / 2), BORD + BORD_UEBER), {
						name = "Bordstein",
						breite = BORD_BREITE,
						dicke = DICKE,
						farbe = FARBE.Bordstein,
						material = Enum.Material.SmoothPlastic,
						parent = ordner,
						tolSeite = 0.05,
						tolHoehe = 0.03,
					})
				end

				-- Querkanten, wo ein Gehweg an einer Fahrbahn oder ins Leere endet
				for _, st in L.stellen do
					local arm = st.arm
					local g = grenzeVon(arm)
					if g.kante then
						local s0 = arm.sK + arm.d * g.e
						local s1 = s0 + arm.d * BORD_BREITE
						local quer = seite * (h + BORD_BREITE + (GEHWEG - BORD_BREITE) / 2)
						local pA, _, rA = ort(L, s0)
						local pB, _, rB = ort(L, s1)
						local hoch = Vector3.new(0, BORD + BORD_UEBER, 0)
						platte(
							"Bordstein",
							pA + rA * quer + hoch,
							pB + rB * quer + hoch,
							GEHWEG - BORD_BREITE,
							DICKE,
							0,
							0,
							FARBE.Bordstein,
							Enum.Material.SmoothPlastic,
							ordner
						)
					end
				end
			end
		end
	end
end

----------------------------------------------------------------------
-- 7. Laternen, Leitplanken, Leitpfosten, Begrenzungssteine
----------------------------------------------------------------------

-- Liegt (x, z) in einer Baufläche einer Zone oder in der Stadt?
local function imBaugebiet(x: number, z: number, rand: number): boolean
	local S = Weltkarte.STADT
	if x * x + z * z < (S.schutz + rand) ^ 2 then
		return true
	end
	for _, zone in Weltkarte.Zonen do
		for _, f in zone.bauflaechen do
			if Weltkarte.hilfe.rechteckAbstand(x, z, f) < rand then
				return true
			end
		end
	end
	return false
end

-- Stünde etwas bei (x, z) auf einer anderen Fahrbahn oder im Wasser?
local function stoertBei(x: number, z: number, L, abstand: number): boolean
	local strasse, d = Weltkarte.naechsteStrasse(x, z, 30)
	if strasse and strasse.id ~= L.id then
		local halb = strasse.breite / 2 + (if strasse.gehweg then GEHWEG else 0)
		if d < halb + abstand then
			return true
		end
	end
	if Weltkarte.wasserspiegel(x, z) then
		return true
	end
	return false
end

-- Gelee-Laterne: schlanker weißer Mast, oben ein Gelee-Tropfen in Bonbonfarbe mit kleiner Perle darauf
-- (GeleeLaterne.luau). fuss = Boden, zurStrasse = waagrechte Richtung zur Straße.
local function laterne(fuss: Vector3, zurStrasse: Vector3, parent: Instance, gewicht: number, hoehe: number?)
	local m = modellNeu("Laterne", parent)
	local H = (hoehe or 10) - 1
	local u = flach(zurStrasse).Unit
	saeule("Sockel", fuss - Vector3.new(0, 0.4, 0), 1.1, 1.2, GeleeLaterne.MAST, nil, m)
	saeule("Mast", fuss + Vector3.new(0, 0.7, 0), H - 0.7, 0.4, GeleeLaterne.MAST, nil, m)
	-- Tropfen leicht zur Straße versetzt
	local kopf = kugel("Lampe", 1.7, fuss + Vector3.new(0, H + 0.95, 0) + u * 0.15, FARBE.Lampe, nil, m, true)
	local farbe = GeleeLaterne.kopf(kopf)
	kugel("Zierring", 0.7, fuss + Vector3.new(0, 3, 0), farbe, nil, m, true)
	local perle = kugel("Perle", 0.55, kopf.Position + Vector3.new(0, 1.2, 0), farbe, Enum.Material.Glass, m, true)
	perle.Transparency = GeleeLaterne.DURCHSICHT
	lampenKopf(kopf, gewicht)
	return m
end

local function lampenGrenze(arm)
	local info = arm.info
	if info.platte then
		return info.radius + 4, 0
	elseif info.art == "Ende" then
		return 6, 0
	elseif not info.echt then
		return 14, 0 -- Stoßstelle an einer Bachbrücke
	end
	return 4, 0
end

local function baueLaternen(linien, ordner: Instance, staender: { Vector3 })
	for _, L in linien do
		if L.s.laternen and L.art ~= "Bruecke" then
			local h = L.halb
			local nr = 0
			for _, ab in abschnitte(L, lampenGrenze) do
				local s = ab[1] + 8
				while s <= ab[2] - 2 do
					nr += 1
					local seite = if nr % 2 == 0 then 1 else -1
					local p, _, r = ort(L, s)
					local fuss
					if L.gehweg then
						fuss = p + r * (seite * (h + GEHWEG - 0.9)) + Vector3.new(0, BORD, 0)
					else
						local q = p + r * (seite * (h + 2.4))
						fuss = Vector3.new(q.X, Weltkarte.hoehe(q.X, q.Z) - 0.1, q.Z)
					end
					local frei = not stoertBei(fuss.X, fuss.Z, L, 1)
					if frei and not L.gehweg and imBaugebiet(fuss.X, fuss.Z, 2) then
						frei = false
					end
					if frei then
						laterne(fuss, -r * seite, ordner, 1)
						table.insert(staender, fuss)
					end
					s += 64
				end
			end
		end
	end
end

-- Leitplanke an der Talseite (Seite mit dem tieferen Gelände ohne Straße)
local function baueLeitplanken(linien, ordner: Instance, belegt)
	for _, L in linien do
		if L.s.leitplanke then
			local h = L.halb
			for _, ab in
				abschnitte(L, function(arm)
					return if arm.info.platte then arm.info.radius + 12 else 10, 0
				end)
			do
				local vorher = nil -- { seite, oben } des letzten Pfostens
				local s = ab[1]
				while s <= ab[2] do
					local p, _, r = ort(L, s)
					local links = p - r * (h + 4)
					local rechts = p + r * (h + 4)
					local hl = Weltkarte.hoeheBasis(links.X, links.Z)
					local hr = Weltkarte.hoeheBasis(rechts.X, rechts.Z)
					local seite = if hr < hl then 1 else -1
					local tal = math.min(hl, hr)
					local stelle = p + r * (seite * (h + 1.3))
					if p.Y - tal > 0.8 and not stoertBei(stelle.X, stelle.Z, L, 0.5) then
						local boden = Weltkarte.hoehe(stelle.X, stelle.Z)
						local unten = math.min(p.Y - 0.6, boden - 0.5)
						local oben = p.Y + 1.7
						local m = Vector3.new(stelle.X, (unten + oben) / 2, stelle.Z)
						local cf = CFrame.lookAt(m, m + flach(r))
						block("Pfosten", Vector3.new(0.35, oben - unten, 0.35), cf, FARBE.Weiss, nil, ordner)
						block(
							"Reflektor",
							Vector3.new(0.38, 0.35, 0.38),
							cf + Vector3.new(0, (oben - unten) / 2 - 0.3, 0),
							FARBE.Rot,
							nil,
							ordner,
							true
						)
						local holm = stelle + Vector3.new(0, 1.35, 0)
						if vorher and vorher.seite == seite then
							platte(
								"Leitplanke",
								vorher.holm,
								holm,
								0.25,
								0.55,
								0.15,
								0.15,
								FARBE.Metall,
								Enum.Material.Metal,
								ordner
							)
						end
						vorher = { seite = seite, holm = holm }
						table.insert(belegt, { x = stelle.X, z = stelle.Z, L = L, seite = seite, s = s })
					else
						vorher = nil
					end
					s += 12
				end
			end
		end
	end
end

-- Leitpfosten (weiß mit Reflektor) und Begrenzungssteine (Feldweg) außerhalb der Orte
local function baueLeitpfosten(linien, ordner: Instance, staender: { Vector3 }, belegt)
	local function nahAnStaender(x: number, z: number): boolean
		for _, q in staender do
			if (q.X - x) ^ 2 + (q.Z - z) ^ 2 < 36 then
				return true
			end
		end
		return false
	end
	local function leitplankeDa(L, seite: number, s: number): boolean
		for _, b in belegt do
			if b.L == L and b.seite == seite and math.abs(b.s - s) < 14 then
				return true
			end
		end
		return false
	end
	for _, L in linien do
		if not L.gehweg and L.art ~= "Bruecke" then
			local feldweg = L.art == "Feldweg"
			local abstand = if feldweg then 26 else 48
			local nr = 0
			for _, ab in abschnitte(L, lampenGrenze) do
				local s = ab[1] + 20
				while s <= ab[2] - 4 do
					nr += 1
					local seite = if nr % 2 == 0 then 1 else -1
					local p, _, r = ort(L, s)
					local q = p + r * (seite * (L.halb + (if feldweg then 0.9 else 1.6)))
					local ok = not imBaugebiet(q.X, q.Z, 3)
						and not stoertBei(q.X, q.Z, L, 0.5)
						and not nahAnStaender(q.X, q.Z)
						and not leitplankeDa(L, seite, s)
					if ok then
						local boden = Weltkarte.hoehe(q.X, q.Z)
						if feldweg then
							local fuss = Vector3.new(q.X, boden - 0.35, q.Z)
							saeule("Begrenzungsstein", fuss, 1.05, 0.85, FARBE.Stein, Enum.Material.Slate, ordner, true)
							saeule(
								"Steinkappe",
								fuss + Vector3.new(0, 1.05, 0),
								0.18,
								0.86,
								FARBE.Rot,
								nil,
								ordner,
								true
							)
						else
							local unten = boden - 0.4
							local hoehe = 1.6
							local m = Vector3.new(q.X, unten + hoehe / 2, q.Z)
							local cf = CFrame.lookAt(m, m - r * seite)
							block("Leitpfosten", Vector3.new(0.32, hoehe, 0.24), cf, FARBE.Weiss, nil, ordner, true)
							block(
								"Reflektor",
								Vector3.new(0.2, 0.32, 0.06),
								cf * CFrame.new(0, hoehe / 2 - 0.3, -0.13),
								FARBE.Reflektor,
								Enum.Material.SmoothPlastic,
								ordner,
								true
							)
						end
					end
					s += abstand
				end
			end
		end
	end
end

----------------------------------------------------------------------
-- 8. Brücken
----------------------------------------------------------------------
-- Fahrbahn, Gehwege und Bordsteine der Brücken baut der normale Straßenbau (Abschnitte 4 und 6).
-- Hier kommt alles dazu, was eine Brücke ausmacht: Träger, Pfeiler, Seile, Bögen, Geländer, Lampen.

-- Tiefster Punkt für Pfeiler: im Wasser bis unter den Meeresgrund, an Land 3 Studs in den Boden
local function pfeilerUnten(x: number, z: number): number
	local boden = Weltkarte.hoehe(x, z)
	if boden < 0 then
		return math.min(boden - 3, Weltkarte.GRUND - 2)
	end
	return boden - 3
end

-- Wo liegt Wasser unter der Brücke? Liefert erste und letzte Bogenlänge über Wasser (oder nil).
local function wasserBereich(L): (number?, number?)
	local u1, u2 = nil, nil
	local s = 0
	while s <= L.laenge do
		local p = ort(L, s)
		if Weltkarte.hoehe(p.X, p.Z) < -0.5 then
			u1 = u1 or s
			u2 = s
		end
		s += 2
	end
	return u1, u2
end

-- Unterzug (unter der ganzen Breite) und Randträger (außen an beiden Seiten)
local function brueckenTraeger(L, parent: Instance, rand: number, farbeUnterzug: Color3, farbeRand: Color3)
	local aussen = L.halb + (if L.gehweg then GEHWEG else 0)
	streifen(streifenPunkte(L, 0, L.laenge, 0, -DICKE + 0.05), {
		name = "Unterzug",
		breite = 2 * rand,
		dicke = 1.6,
		farbe = farbeUnterzug,
		material = Enum.Material.SmoothPlastic,
		parent = parent,
		tolSeite = 0.1,
		tolHoehe = 0.04,
	})
	local breite = rand - aussen
	for _, seite in { 1, -1 } do
		streifen(streifenPunkte(L, 0, L.laenge, seite * (aussen + breite / 2), 0.2), {
			name = "Randtraeger",
			breite = breite,
			dicke = 2,
			farbe = farbeRand,
			material = Enum.Material.SmoothPlastic,
			parent = parent,
			tolSeite = 0.1,
			tolHoehe = 0.04,
		})
	end
end

-- Brückenkopf (Widerlager): massiver Block unter dem Brückenende bis in den Boden
local function brueckenKopf(L, parent: Instance, s0: number, s1: number, rand: number)
	local yOben = -math.huge
	local yUnten = math.huge
	for k = 0, 4 do
		local s = mische(s0, s1, k / 4)
		local p, _, r = ort(L, s)
		yOben = math.max(yOben, p.Y - DICKE - 1.5)
		for _, q in { p, p + r * rand, p - r * rand } do
			yUnten = math.min(yUnten, pfeilerUnten(q.X, q.Z))
		end
	end
	local pA = ort(L, s0)
	local pB = ort(L, s1)
	local mitte = flach((pA + pB) / 2) + Vector3.new(0, (yOben + yUnten) / 2, 0)
	local richtung = flach(pB - pA).Unit
	local cf = CFrame.lookAt(mitte, mitte + richtung)
	block(
		"Brueckenkopf",
		Vector3.new(2 * rand, yOben - yUnten, math.abs(s1 - s0)),
		cf,
		FARBE.Stein,
		Enum.Material.Concrete,
		parent
	)
end

-- Geländer auf beiden Seiten. quer = Abstand von der Mitte, hoch = Höhe des Fußes über der Fahrbahn
local function gelaender(L, parent: Instance, quer: number, hoch: number, opt)
	local abstand = opt.abstand or 4
	local anzahl = math.max(1, math.floor((L.laenge - 1.2) / abstand + 0.5))
	local schritt = (L.laenge - 1.2) / anzahl
	local hoehe = opt.hoehe or 2.8
	for _, seite in { 1, -1 } do
		for k = 0, anzahl do
			local s = 0.6 + k * schritt
			local p, _, r = ort(L, s)
			local fuss = p + r * (seite * quer) + Vector3.new(0, hoch - 0.2, 0)
			local endPfosten = k == 0 or k == anzahl
			saeule(
				"Gelaenderpfosten",
				fuss,
				hoehe + (if endPfosten then 0.5 else 0),
				if endPfosten then 0.8 else 0.36,
				opt.farbePfosten,
				opt.material,
				parent
			)
			if endPfosten then
				kugel("Pfostenkugel", 1, fuss + Vector3.new(0, hoehe + 0.75, 0), opt.farbeHolm, nil, parent, true)
			end
		end
		streifen(streifenPunkte(L, 0.6, L.laenge - 0.6, seite * quer, hoch + hoehe - 0.05), {
			name = "Handlauf",
			breite = 0.5,
			dicke = 0.35,
			farbe = opt.farbeHolm,
			material = opt.material,
			parent = parent,
			tolSeite = 0.05,
			tolHoehe = 0.03,
		})
		streifen(streifenPunkte(L, 0.6, L.laenge - 0.6, seite * quer, hoch + hoehe * 0.5), {
			name = "Holm",
			breite = 0.24,
			dicke = 0.24,
			farbe = opt.farbeHolm,
			material = opt.material,
			parent = parent,
			tolSeite = 0.05,
			tolHoehe = 0.03,
		})
	end
end

-- Lampenpaare auf den Gehwegen einer Brücke (nicht zu nah an den Stellen in "meiden")
local function brueckenLampen(L, parent: Instance, abstand: number, gewicht: number, meiden: { number })
	local quer = L.halb + GEHWEG - 1.3
	local s = 14
	while s <= L.laenge - 12 do
		local frei = true
		for _, m in meiden do
			if math.abs(m - s) < 7 then
				frei = false
			end
		end
		if frei then
			local p, _, r = ort(L, s)
			for _, seite in { 1, -1 } do
				laterne(p + r * (seite * quer) + Vector3.new(0, BORD, 0), -r * seite, parent, gewicht, 9)
			end
		end
		s += abstand
	end
end

-- Die Wackelbrücke: Hängebrücke mit zwei rosa Pylonen, durchhängenden Tragseilen, Hängern,
-- Lichterkette, Schild und Lampen. Das Wahrzeichen der Welt.
local function baueHaengebruecke(L, parent: Instance)
	local m = modellNeu(L.name or "Wackelbruecke", parent)
	local aussen = L.halb + GEHWEG -- Außenkante Gehweg (15)
	local RAND = aussen + 3.3 -- Außenkante Randträger
	local SEIL = aussen + 1.8 -- Lage von Pylon und Tragseil
	local TURM = 34 -- Pylonhöhe über der Fahrbahn

	brueckenTraeger(L, m, RAND, FARBE.Creme, FARBE.Rosa)
	brueckenKopf(L, m, 0, 8, RAND)
	brueckenKopf(L, m, L.laenge - 8, L.laenge, RAND)
	gelaender(L, m, aussen - 0.35, BORD, {
		farbePfosten = FARBE.Weiss,
		farbeHolm = FARBE.RosaDunkel,
		material = Enum.Material.SmoothPlastic,
	})

	-- Lage der Pylone: kurz hinter den Ufern, symmetrisch zur Wassermitte
	local u1, u2 = wasserBereich(L)
	if not u1 or not u2 then
		u1, u2 = L.laenge * 0.25, L.laenge * 0.75
	end
	local mitteW = (u1 + u2) / 2
	local halbSpann = math.max((u2 - u1) / 2 - 6, L.laenge * 0.2)
	local sP = {
		math.clamp(mitteW - halbSpann, 16, L.laenge - 16),
		math.clamp(mitteW + halbSpann, 16, L.laenge - 16),
	}

	local deckY = function(s: number): number
		return (ort(L, s)).Y
	end
	local tY = { deckY(sP[1]) + TURM, deckY(sP[2]) + TURM }

	-- Pylone
	for nr, s in sP do
		local p, richtung, r = ort(L, s)
		for _, seite in { 1, -1 } do
			local c = flach(p + r * (seite * SEIL))
			local unten = pfeilerUnten(c.X, c.Z)
			local fuss = p.Y - DICKE - 1.6
			saeule("Pfeiler", c + Vector3.new(0, unten, 0), fuss - unten, 6.5, FARBE.Stein, Enum.Material.Concrete, m)
			if unten < -0.5 then
				saeule("Wasserring", c + Vector3.new(0, -0.7, 0), 1.2, 6.9, FARBE.RosaDunkel, nil, m, true)
			end
			-- Turm in drei Stufen, dazwischen helle Bänder
			local hoeheGesamt = tY[nr] - fuss
			local stufen = { { 3.8, 0.38 }, { 3.3, 0.33 }, { 2.8, 0.29 } }
			local y = fuss
			for i, st in stufen do
				local hoehe = hoeheGesamt * st[2]
				local mitte = c + Vector3.new(0, y + hoehe / 2, 0)
				local cf = CFrame.lookAt(mitte, mitte + richtung)
				block("Pylon", Vector3.new(st[1], hoehe, st[1]), cf, FARBE.Rosa, nil, m)
				if i < #stufen then
					local band = cf + Vector3.new(0, hoehe / 2, 0)
					block("Band", Vector3.new(st[1] + 0.4, 0.7, st[1] + 0.4), band, FARBE.Creme, nil, m, true)
				end
				y += hoehe
			end
			kugel("Kuppel", 3.9, c + Vector3.new(0, tY[nr] + 0.6, 0), FARBE.RosaHell, nil, m)
			saeule("Spitze", c + Vector3.new(0, tY[nr] + 2.3, 0), 2.2, 0.3, FARBE.Gold, nil, m, true)
			kugel("Spitzenkugel", 1.1, c + Vector3.new(0, tY[nr] + 4.6, 0), FARBE.Gold, nil, m, true)
		end
		-- zwei runde Querriegel und das Namensschild dazwischen
		local links = flach(p - r * SEIL)
		local rechts = flach(p + r * SEIL)
		for _, hoeheUeber in { 15, TURM - 5 } do
			local y = p.Y + hoeheUeber
			stab(
				"Querriegel",
				links + Vector3.new(0, y, 0),
				rechts + Vector3.new(0, y, 0),
				2.4,
				FARBE.RosaDunkel,
				nil,
				m,
				true
			)
		end
		local schildMitte = flach(p) + Vector3.new(0, p.Y + 22, 0)
		local cf = CFrame.fromMatrix(schildMitte, r, OBEN)
		block("Schildrand", Vector3.new(17, 4.6, 0.4), cf, FARBE.RosaDunkel, nil, m, true)
		local schild = block("Schild", Vector3.new(16, 3.8, 0.6), cf, FARBE.Creme, nil, m, true)
		schrift(schild, "Wackelbrücke", Enum.NormalId.Front, FARBE.RosaDunkel, 30)
		schrift(schild, "Wackelbrücke", Enum.NormalId.Back, FARBE.RosaDunkel, 30)
		for _, q in { -6, 6 } do
			local oben = schildMitte + r * q + Vector3.new(0, TURM - 5 - 22 - 1.2, 0)
			stab("Schildhalter", schildMitte + r * q + Vector3.new(0, 2.3, 0), oben, 0.25, FARBE.Weiss, nil, m, true)
		end
	end

	-- Tragseil-Höhe an der Stelle s (Ankerblöcke an beiden Enden)
	local ankerS = { 3, L.laenge - 3 }
	local ankerY = { deckY(ankerS[1]) + 2.2, deckY(ankerS[2]) + 2.2 }
	local tiefster = deckY((sP[1] + sP[2]) / 2) + 2.8
	local function seilY(s: number): number
		if s <= sP[1] then
			local t = (s - ankerS[1]) / (sP[1] - ankerS[1])
			return mische(ankerY[1], tY[1], t) - 1.2 * 4 * t * (1 - t)
		elseif s >= sP[2] then
			local t = (s - sP[2]) / (ankerS[2] - sP[2])
			return mische(tY[2], ankerY[2], t) - 1.2 * 4 * t * (1 - t)
		end
		local t = (s - sP[1]) / (sP[2] - sP[1])
		local gerade = mische(tY[1], tY[2], t)
		return gerade - (gerade - tiefster) * (1 - (2 * t - 1) ^ 2)
	end

	for _, seite in { 1, -1 } do
		-- Ankerblöcke
		for i, s in ankerS do
			local p, richtung, r = ort(L, s)
			local c = flach(p + r * (seite * SEIL))
			local mitte = c + Vector3.new(0, p.Y + 0.1, 0)
			block("Anker", Vector3.new(3.4, 4, 5), CFrame.lookAt(mitte, mitte + richtung), FARBE.RosaDunkel, nil, m)
			kugel("Ankerkugel", 2.2, c + Vector3.new(0, p.Y + 2.4, 0), FARBE.RosaHell, nil, m, true)
			ankerY[i] = p.Y + 2.2
		end
		-- Tragseil als Kette kleiner Zylinder, darauf eine Lichterkette
		local punkte = {}
		local s = ankerS[1]
		local knicke = { sP[1], sP[2], ankerS[2] }
		local k = 1
		while true do
			local p, _, r = ort(L, s)
			table.insert(punkte, flach(p + r * (seite * SEIL)) + Vector3.new(0, seilY(s), 0))
			if s >= ankerS[2] - 0.01 then
				break
			end
			local naechstes = s + 3.2
			if naechstes >= knicke[k] - 0.8 then
				naechstes = knicke[k]
				k = math.min(k + 1, #knicke)
			end
			s = naechstes
		end
		for i = 1, #punkte - 1 do
			stab("Tragseil", punkte[i], punkte[i + 1], 0.9, FARBE.RosaDunkel, nil, m, true, 0.2)
			if i % 2 == 0 then
				local birne = kugel(
					"Lichterkette",
					0.6,
					punkte[i] - Vector3.new(0, 0.55, 0),
					KETTEN_FARBEN[(i // 2) % #KETTEN_FARBEN + 1],
					nil,
					m,
					true
				)
				markiere(birne, "Nachtlicht")
			end
		end
		-- senkrechte Hänger vom Seil zum Randträger
		local sH = ankerS[1] + 6
		while sH < ankerS[2] - 4 do
			if math.abs(sH - sP[1]) > 3 and math.abs(sH - sP[2]) > 3 then
				local p, _, r = ort(L, sH)
				local c = flach(p + r * (seite * SEIL))
				local oben = seilY(sH) - 0.35
				local unten = p.Y + 0.2
				if oben - unten > 1.2 then
					stab(
						"Haenger",
						c + Vector3.new(0, unten, 0),
						c + Vector3.new(0, oben, 0),
						0.3,
						FARBE.Weiss,
						nil,
						m,
						true
					)
				end
			end
			sH += 6
		end
	end

	brueckenLampen(L, m, 30, 3, sP)
	return m
end

-- Ost- und Westbrücke: Deck auf mehreren bunten Bögen zwischen Pfeilern
local function baueBogenbruecke(L, parent: Instance, nr: number)
	local m = modellNeu(L.name or L.id, parent)
	local aussen = L.halb + GEHWEG
	local RAND = aussen + 1.6
	local farbeHolm = if nr % 2 == 1 then BOGEN_FARBEN[1] else BOGEN_FARBEN[3]

	brueckenTraeger(L, m, RAND, FARBE.Stein, FARBE.Creme)
	local KOPF = 6
	brueckenKopf(L, m, 0, KOPF, RAND)
	brueckenKopf(L, m, L.laenge - KOPF, L.laenge, RAND)
	gelaender(L, m, aussen - 0.35, BORD, {
		farbePfosten = FARBE.Weiss,
		farbeHolm = farbeHolm,
		material = Enum.Material.SmoothPlastic,
	})

	-- Stützen: Brückenköpfe an den Enden, dazwischen gleichmäßig verteilte Pfeiler
	local spannen = math.max(2, math.floor((L.laenge - 2 * KOPF) / 32 + 0.5))
	local stuetzen = {}
	for k = 0, spannen do
		table.insert(stuetzen, mische(KOPF, L.laenge - KOPF, k / spannen))
	end
	local PFEILER = 4 -- Dicke eines Pfeilers in Längsrichtung
	local function kaempfer(s: number): number -- Höhe, auf der ein Bogen am Pfeiler ansetzt
		local p = ort(L, s)
		return math.max(Weltkarte.hoehe(p.X, p.Z), 0) + 1.2
	end
	for k = 2, #stuetzen - 1 do
		local s = stuetzen[k]
		local p, richtung, r = ort(L, s)
		local unten = math.min(pfeilerUnten(p.X, p.Z), pfeilerUnten((p + r * RAND).X, (p + r * RAND).Z))
		local oben = p.Y - DICKE - 1.5
		local mitte = flach(p) + Vector3.new(0, (unten + oben) / 2, 0)
		local cf = CFrame.lookAt(mitte, mitte + richtung)
		block("Pfeiler", Vector3.new(2 * RAND - 3, oben - unten, PFEILER), cf, FARBE.Stein, Enum.Material.Concrete, m)
		for _, seite in { 1, -1 } do
			-- runde Pfeilerenden, unten im Wasser ein farbiger Ring
			local c = flach(p + r * (seite * (RAND - 1.5)))
			saeule(
				"Pfeilerende",
				c + Vector3.new(0, unten, 0),
				oben - unten,
				PFEILER,
				FARBE.Stein,
				Enum.Material.Concrete,
				m
			)
			kugel("Pfeilerkugel", PFEILER + 0.4, c + Vector3.new(0, oben - 0.4, 0), FARBE.Creme, nil, m, true)
		end
	end

	-- Bögen: zwei Bogenrippen je Feld aus kurzen geneigten Teilen, dazu senkrechte Stützen zum Deck
	for k = 1, #stuetzen - 1 do
		local a = stuetzen[k] + (if k == 1 then 0 else PFEILER / 2)
		local b = stuetzen[k + 1] - (if k == #stuetzen - 1 then 0 else PFEILER / 2)
		local ya, yb = kaempfer(a), kaempfer(b)
		local deckUnten = function(s: number): number
			return (ort(L, s)).Y - DICKE - 1.55
		end
		local f = deckUnten((a + b) / 2) - (ya + yb) / 2
		if f >= 1.5 and b - a > 6 then
			local farbe = BOGEN_FARBEN[(k + nr) % #BOGEN_FARBEN + 1]
			local teileBogen = 12
			for _, seite in { 1, -1 } do
				local quer = seite * (RAND - 1.5)
				local punkte = {}
				for j = 0, teileBogen do
					local t = j / teileBogen
					local s = mische(a, b, t)
					local p, _, r = ort(L, s)
					local y = math.min(mische(ya, yb, t) + f * 4 * t * (1 - t), deckUnten(s) + 0.05)
					table.insert(punkte, flach(p + r * quer) + Vector3.new(0, y, 0))
				end
				for j = 1, #punkte - 1 do
					platte("Bogen", punkte[j], punkte[j + 1], 2.2, 1.6, 0.25, 0.25, farbe, nil, m)
				end
				-- senkrechte Stützen zwischen Bogen und Deck
				local s = a + 3
				while s < b - 2 do
					local t = (s - a) / (b - a)
					local y = mische(ya, yb, t) + f * 4 * t * (1 - t)
					local oben = deckUnten(s)
					if oben - y > 1 then
						local p, _, r = ort(L, s)
						local c = flach(p + r * quer)
						saeule("Stuetze", c + Vector3.new(0, y - 0.6, 0), oben - y + 0.7, 0.9, FARBE.Creme, nil, m)
					end
					s += 4
				end
			end
		end
	end

	-- Ziersäulen mit Namensschild an beiden Enden
	for _, s in { 1.2, L.laenge - 1.2 } do
		local p, richtung, r = ort(L, s)
		for _, seite in { 1, -1 } do
			local c = flach(p + r * (seite * (aussen + 0.8))) + Vector3.new(0, p.Y - 1, 0)
			saeule("Ziersaeule", c, 5.2, 1.5, FARBE.Creme, nil, m)
			kugel("Zierkugel", 1.7, c + Vector3.new(0, 5.6, 0), farbeHolm, nil, m)
			if seite == 1 then
				local mitte = c + Vector3.new(0, 3.2, 0) - r * 0.8
				local cf = CFrame.lookAt(mitte, mitte - r)
				local tafel = block("Namenstafel", Vector3.new(1.45, 0.95, 0.12), cf, FARBE.Schild, nil, m, true)
				schrift(tafel, L.name or "", Enum.NormalId.Front, FARBE.SchildText, 80)
			end
		end
	end

	brueckenLampen(L, m, 40, 2, {})
	return m
end

-- Kleine Holzbrücke über den Bach: Holzbelag, Randbalken, Geländer, Stützen und Laternchen
local function baueBachbruecke(L, parent: Instance)
	local m = modellNeu(L.name .. " Bachbrücke", parent)
	local h = L.halb
	for _, seite in { 1, -1 } do
		streifen(streifenPunkte(L, 0, L.laenge, seite * (h + 0.6), 0.3), {
			name = "Randbalken",
			breite = 1.2,
			dicke = 1.9,
			farbe = FARBE.HolzDunkel,
			material = Enum.Material.Wood,
			parent = m,
			tolSeite = 0.1,
			tolHoehe = 0.03,
		})
	end
	gelaender(L, m, h + 0.6, 0.3, {
		farbePfosten = FARBE.Holz,
		farbeHolm = FARBE.Holz,
		material = Enum.Material.Wood,
		abstand = 3.6,
		hoehe = 2.5,
	})
	-- Stützenpaare mit Querbalken, wo der Boden unter der Brücke liegt (nicht im Wasser)
	local s = 3
	while s <= L.laenge - 3 do
		local p, richtung, r = ort(L, s)
		local unterDeck = p.Y - DICKE - 0.1
		if not Weltkarte.wasserspiegel(p.X, p.Z) then
			local boden = Weltkarte.hoehe(p.X, p.Z)
			if unterDeck - boden > 0.4 then
				for _, seite in { 1, -1 } do
					local c = flach(p + r * (seite * (h - 0.8)))
					local b = Weltkarte.hoehe(c.X, c.Z)
					if unterDeck - b < 0.3 then
						continue
					end
					saeule(
						"Stuetze",
						c + Vector3.new(0, b - 1, 0),
						unterDeck - b + 1,
						1.2,
						FARBE.HolzDunkel,
						Enum.Material.Wood,
						m
					)
				end
				local mitte = flach(p) + Vector3.new(0, unterDeck - 0.4, 0)
				block(
					"Querbalken",
					Vector3.new(2 * h, 0.8, 1),
					CFrame.lookAt(mitte, mitte + richtung),
					FARBE.Holz,
					Enum.Material.Wood,
					m
				)
			end
		end
		s += 8
	end
	-- Quert die Straße den Bach schräg, hängt die Fahrbahn neben der Brücke noch über Ufer und
	-- Wasser: dort tragen Steinpfeiler unter den Fahrbahnrändern die Straße.
	for _, st in L.stellen do
		for _, a in st.info.arme do
			if a.L ~= L and a.L.art ~= "Bruecke" then
				local frei = if a.d == 1 then a.L.laenge - a.sK else a.sK
				local e = 3
				while e <= math.min(36, frei - 2) do
					local p, _, r = ort(a.L, a.sK + a.d * e)
					local unterDeck = p.Y - DICKE
					for _, seite in { 1, -1 } do
						local c = flach(p + r * (seite * (a.halb - 0.9)))
						local b = Weltkarte.hoehe(c.X, c.Z)
						if unterDeck - b > 0.6 then
							saeule(
								"Pfeiler",
								c + Vector3.new(0, b - 1, 0),
								unterDeck - b + 1.05,
								1.4,
								FARBE.Stein,
								Enum.Material.Slate,
								m
							)
						end
					end
					e += 6
				end
			end
		end
	end
	-- Laternchen auf den vier Endpfosten
	for _, sEnde in { 0.6, L.laenge - 0.6 } do
		local p, _, r = ort(L, sEnde)
		for _, seite in { 1, -1 } do
			local c = p + r * (seite * (h + 0.6)) + Vector3.new(0, 3.8, 0)
			saeule("Laternenfuss", c, 0.3, 0.7, FARBE.HolzDunkel, nil, m, true)
			local kopf = kugel("Laternchen", 0.9, c + Vector3.new(0, 0.75, 0), FARBE.Lampe, nil, m, true)
			lampenKopf(kopf, 0)
			saeule("Laternenhut", c + Vector3.new(0, 1.15, 0), 0.25, 1.1, FARBE.HolzDunkel, nil, m, true)
		end
	end
	return m
end

local function baueBruecken(linien, ordner: Instance)
	local nr = 0
	for _, L in linien do
		if L.art == "Bruecke" then
			local ok, fehler = pcall(function()
				if L.stil == "Haengebruecke" then
					baueHaengebruecke(L, ordner)
				elseif L.stil == "Bogenbruecke" then
					nr += 1
					baueBogenbruecke(L, ordner, nr)
				else
					baueBachbruecke(L, ordner)
				end
			end)
			if not ok then
				warn("[Strassen] Brücke " .. tostring(L.id) .. " fehlgeschlagen: " .. tostring(fehler))
			end
		end
	end
end

----------------------------------------------------------------------
-- 9. Schilder (Wegweiser, Straßennamen, Ortsschilder, Absperrungen)
----------------------------------------------------------------------

-- Straßennetz als Graph: Knoten-Ids, Kanten mit Länge und dem Arm, auf dem man losfährt
local function baueGraph(linien, nachId)
	local kanten = {}
	local function kante(von: string, nach: string, laenge: number, arm)
		kanten[von] = kanten[von] or {}
		table.insert(kanten[von], { nach = nach, laenge = laenge, arm = arm })
	end
	for _, L in linien do
		local liste = {}
		for _, st in L.stellen do
			local eintrag = liste[st.info]
			if not eintrag then
				eintrag = { info = st.info, sK = st.arm.sK }
				liste[st.info] = eintrag
			end
			if st.arm.d == 1 then
				eintrag.vor = st.arm
			else
				eintrag.zurueck = st.arm
			end
		end
		local sortiert = {}
		for _, e in liste do
			table.insert(sortiert, e)
		end
		table.sort(sortiert, function(a, b)
			return a.sK < b.sK
		end)
		for i = 1, #sortiert - 1 do
			local a, b = sortiert[i], sortiert[i + 1]
			if a.vor and b.zurueck then
				kante(a.info.id, b.info.id, b.sK - a.sK, a.vor)
				kante(b.info.id, a.info.id, b.sK - a.sK, b.zurueck)
			end
		end
	end
	-- Die Ringstraße der Stadt verbindet die drei Ausfahrten
	local ring = { "RingN", "RingO", "RingW" }
	for _, a in ring do
		for _, b in ring do
			local ka, kb = nachId[a], nachId[b]
			if a ~= b and ka and kb then
				local wa = math.atan2(ka.pos.Z, ka.pos.X)
				local wb = math.atan2(kb.pos.Z, kb.pos.X)
				local dw = math.abs(wa - wb)
				dw = math.min(dw, 2 * math.pi - dw)
				kante(a, b, Weltkarte.STADT.ring * dw, nil)
			end
		end
	end
	return kanten
end

-- Kürzeste Wege ab einem Knoten (Dijkstra). Liefert Abstand und ersten Arm je Ziel-Knoten.
local function wegeAb(kanten, start: string)
	local abstand = { [start] = 0 }
	local ersterArm = {}
	local fertig = {}
	while true do
		local bester, bestD = nil, math.huge
		for id, d in abstand do
			if not fertig[id] and d < bestD then
				bester, bestD = id, d
			end
		end
		if not bester then
			break
		end
		fertig[bester] = true
		for _, k in kanten[bester] or {} do
			local neu = bestD + k.laenge
			if abstand[k.nach] == nil or neu < abstand[k.nach] then
				abstand[k.nach] = neu
				ersterArm[k.nach] = if bester == start then k.arm else ersterArm[bester]
			end
		end
	end
	return abstand, ersterArm
end

-- Liegt (x, z) in einer Baufläche eines Orts (ohne die Stadt)?
local function inBauflaeche(x: number, z: number, rand: number): boolean
	for _, zone in Weltkarte.Zonen do
		for _, f in zone.bauflaechen do
			if Weltkarte.hilfe.rechteckAbstand(x, z, f) < rand then
				return true
			end
		end
	end
	return false
end

-- Ist (x, z) frei für einen Pfosten? Nicht auf Fahrbahn oder Gehweg, nicht im Wasser, nicht zu
-- steil neben der Straße (Höhe yStrasse), nicht an einer Laterne oder einem anderen Pfosten.
local function pfostenFrei(q: Vector3, yStrasse: number, staender: { Vector3 }): boolean
	local strasse, d = Weltkarte.naechsteStrasse(q.X, q.Z, 40)
	if strasse then
		local halb = strasse.breite / 2 + (if strasse.gehweg then GEHWEG else 0)
		if d < halb + 1.8 then
			return false
		end
	end
	local boden = Weltkarte.hoehe(q.X, q.Z)
	if boden < 1 or Weltkarte.wasserspiegel(q.X, q.Z, boden) then
		return false
	end
	for _, s in staender do
		if (s.X - q.X) ^ 2 + (s.Z - q.Z) ^ 2 < 25 then
			return false
		end
	end
	return math.abs(boden - yStrasse) < 3
end

-- Wegweiser an einem Ortseingang (Tor, Ende oder Übergang in einer Baufläche): ein Stück vor
-- dem Ort an der Straße, die hinausführt, links für die Ankommenden (rechts steht das
-- Ortsschild). So steht er nicht auf Einfahrten, Plätzen, Rampen oder Parkplätzen der Orte.
-- Reicht die Baufläche weiter als 70 Studs (Perlenbucht), steht er 10 Studs vor dem Ende auf
-- der Seite weg von der Ortsmitte (an der Bucht nördlich der Straße, nicht am Strandparkplatz).
local function platzVorDemOrt(info, staender: { Vector3 }): Vector3?
	if info.art ~= "Ende" and info.art ~= "Uebergang" then
		return nil
	end
	local flaeche = nil
	for _, zone in Weltkarte.Zonen do
		for _, f in zone.bauflaechen do
			if Weltkarte.hilfe.rechteckAbstand(info.pos.X, info.pos.Z, f) < 0.5 then
				flaeche = f
			end
		end
	end
	if not flaeche then
		return nil
	end
	local mitte = Vector3.new((flaeche.x0 + flaeche.x1) / 2, 0, (flaeche.z0 + flaeche.z1) / 2)
	for durchgang = 1, 2 do
		for _, a in info.arme do
			local frei = if a.d == 1 then a.L.laenge - a.sK else a.sK -- Länge des Arms
			local e = 10
			while e <= math.min(70, frei - 4) do
				local p, r = ort(a.L, a.sK + a.d * e)
				local seite = rechtsVon(r * a.d) -- links für die, die zum Ort hin fahren
				if durchgang == 2 and seite:Dot(flach(p - mitte)) < 0 then
					seite = -seite
				end
				local q = p + seite * (a.halb + (if a.gehweg then GEHWEG else 0) + 2.6)
				local draussen = not inBauflaeche(q.X, q.Z, 2)
				if (draussen or durchgang == 2) and pfostenFrei(q, p.Y, staender) then
					return Vector3.new(q.X, Weltkarte.hoehe(q.X, q.Z), q.Z)
				end
				e += 2
			end
		end
	end
	return nil
end

-- Sucht einen freien Platz neben einem Knoten (nicht auf Fahrbahn, Gehweg oder im Wasser)
local function platzNeben(info, abstandExtra: number, staender: { Vector3 }): Vector3?
	local vorDemOrt = platzVorDemOrt(info, staender)
	if vorDemOrt then
		return vorDemOrt
	end
	local R = 0
	for _, a in info.arme do
		R = math.max(R, a.halb + (if a.gehweg then GEHWEG else 0))
	end
	R = math.max(R, info.radius or 0)
	-- zuerst die Mitten der Lücken zwischen den Armen ausprobieren
	local winkel = {}
	for _, a in info.arme do
		table.insert(winkel, math.atan2(a.richtung.Z, a.richtung.X))
	end
	table.sort(winkel)
	local versuche = {}
	for i = 1, #winkel do
		local w1 = winkel[i]
		local w2 = if i < #winkel then winkel[i + 1] else winkel[1] + 2 * math.pi
		table.insert(versuche, { mitte = (w1 + w2) / 2, groesse = w2 - w1 })
	end
	table.sort(versuche, function(a, b)
		return a.groesse > b.groesse
	end)
	local function frei(q: Vector3): boolean
		return pfostenFrei(q, info.pos.Y, staender)
	end
	-- die größte Lücke zuerst (außen an Kurven ist am meisten Platz; innen an der Kurve beim
	-- VulkanFuss liegt der Rastplatz), erst dann weiter weg
	for _, v in versuche do
		for _, extra in { 0, 4, 9 } do
			for _, dw in { 0, 0.35, -0.35, 0.7, -0.7 } do
				local w = v.mitte + dw
				local D = (R + 3 + abstandExtra + extra) / math.max(math.sin(math.min(v.groesse / 2, math.pi / 2)), 0.5)
				local q = info.pos + Vector3.new(math.cos(w) * D, 0, math.sin(w) * D)
				if frei(q) then
					return Vector3.new(q.X, Weltkarte.hoehe(q.X, q.Z), q.Z)
				end
			end
		end
	end
	return nil
end

-- Wegweiser: Holzpfahl mit Pfeilschildern. ziele = { { text, richtung, farbe } }
local function wegweiser(fuss: Vector3, ziele, parent: Instance)
	local m = modellNeu("Wegweiser", parent)
	local hoehe = 3.6 + 1.25 * #ziele
	saeule("Pfahl", fuss - Vector3.new(0, 0.6, 0), hoehe + 0.6, 0.55, FARBE.Holz, Enum.Material.Wood, m)
	kugel("Knauf", 0.9, fuss + Vector3.new(0, hoehe + 0.2, 0), FARBE.Rosa, nil, m, true)
	for i, z in ziele do
		local laenge = 2.4 + 0.5 * utf8.len(z.text)
		local y = hoehe - 0.7 - (i - 1) * 1.25
		local mitte = fuss + z.richtung * (0.35 + laenge / 2) + Vector3.new(0, y, 0)
		local cf = CFrame.fromMatrix(mitte, z.richtung, OBEN)
		local brett = block("Pfeil", Vector3.new(laenge, 1, 0.22), cf, FARBE.Schild, nil, m, true)
		block(
			"Pfeilspitze",
			Vector3.new(0.72, 0.72, 0.24),
			cf * CFrame.new(laenge / 2, 0, 0) * CFrame.Angles(0, 0, math.rad(45)),
			z.farbe,
			nil,
			m,
			true
		)
		block("Pfeilrand", Vector3.new(laenge, 0.16, 0.26), cf * CFrame.new(0, -0.5, 0), z.farbe, nil, m, true)
		schrift(brett, z.text, Enum.NormalId.Front, FARBE.SchildText, 40)
		schrift(brett, z.text, Enum.NormalId.Back, FARBE.SchildText, 40)
	end
	return m
end

-- staender: Füße von Laternen (Wegweiser halten Abstand; ihre Füße kommen dazu, damit die
-- Leitpfosten danach Abstand halten)
local function baueWegweiser(linien, infos, nachId, ordner: Instance, staender: { Vector3 })
	local kanten = baueGraph(linien, nachId)
	-- Das Ende der Vulkanstraße ist das Ziel "Puddingvulkan"
	local vulkanEnde = nil
	for _, L in linien do
		if L.id == "Vulkanstrasse" then
			for _, st in L.stellen do
				if st.arm.sK > L.laenge - 0.5 then
					vulkanEnde = st.info.id
				end
			end
		end
	end
	for _, id in WEGWEISER_KNOTEN do
		local info = nachId[id]
		if info then
			local ok, fehler = pcall(function()
				local abstand, ersterArm = wegeAb(kanten, id)
				local ziele = {}
				for nr, ziel in ZIELE do
					local bestD, bestArm, hier = math.huge, nil, false
					for _, k in ziel.knoten do
						local kid = if k == "VulkanEnde" then vulkanEnde else k
						if kid == id then
							hier = true
						elseif kid and abstand[kid] and abstand[kid] < bestD then
							bestD, bestArm = abstand[kid], ersterArm[kid]
						end
					end
					local richtung = nil
					if hier then
						local v = flach(ziel.ort - info.pos)
						richtung = if v.Magnitude > 1 then v.Unit else nil
					elseif bestArm then
						richtung = bestArm.richtung
					elseif bestD < math.huge then
						-- über die Ringstraße der Stadt: Richtung Stadtmitte
						richtung = flach(ziel.ort - info.pos).Unit
					end
					if richtung then
						table.insert(ziele, {
							text = ziel.symbol .. " " .. ziel.name,
							richtung = richtung,
							farbe = BOGEN_FARBEN[(nr - 1) % #BOGEN_FARBEN + 1],
						})
					end
				end
				local fuss = platzNeben(info, 0, staender)
				if fuss and #ziele > 0 then
					wegweiser(fuss, ziele, ordner)
					table.insert(staender, fuss)
				end
			end)
			if not ok then
				warn("[Strassen] Wegweiser " .. id .. ": " .. tostring(fehler))
			end
		end
	end
end

-- Blaues Straßenschild an einem Mast (zwei Namen über Eck)
local function strassenSchild(fuss: Vector3, namen, parent: Instance)
	local m = modellNeu("Strassenschild", parent)
	local hoehe = 7.2
	saeule("Mast", fuss - Vector3.new(0, 0.3, 0), hoehe + 0.3, 0.32, FARBE.Laterne, nil, m)
	kugel("Knauf", 0.5, fuss + Vector3.new(0, hoehe + 0.05, 0), FARBE.LaterneHell, nil, m, true)
	for i, n in namen do
		local laenge = 1.6 + 0.48 * utf8.len(n.text)
		local mitte = fuss + Vector3.new(0, hoehe - 0.65 - (i - 1) * 1.05, 0)
		local cf = CFrame.fromMatrix(mitte, n.richtung, OBEN)
		block("Rand", Vector3.new(laenge + 0.2, 1.0, 0.16), cf, FARBE.Weiss, nil, m, true)
		local brett = block("Namensschild", Vector3.new(laenge, 0.8, 0.2), cf, FARBE.Strassenschild, nil, m, true)
		schrift(brett, n.text, Enum.NormalId.Front, FARBE.Weiss, 50)
		schrift(brett, n.text, Enum.NormalId.Back, FARBE.Weiss, 50)
	end
	return m
end

-- Ortsschild auf zwei Pfosten. blick = Richtung, aus der die Ankommenden schauen.
local function ortsSchild(fuss: Vector3, blick: Vector3, vorne: string, hinten: string, parent: Instance)
	local m = modellNeu("Ortsschild", parent)
	local quer = rechtsVon(blick)
	for _, q in { -2.6, 2.6 } do
		saeule("Pfosten", fuss + quer * q - Vector3.new(0, 0.6, 0), 5.4, 0.3, FARBE.Metall, Enum.Material.Metal, m)
	end
	local mitte = fuss + Vector3.new(0, 3.6, 0)
	local cf = CFrame.lookAt(mitte, mitte + blick)
	block("Rand", Vector3.new(7.4, 2.9, 0.18), cf, FARBE.Weiss, nil, m, true)
	local tafel = block("Ortstafel", Vector3.new(7, 2.5, 0.24), cf, FARBE.Ortsschild, nil, m, true)
	schrift(tafel, vorne, Enum.NormalId.Front, Color3.fromRGB(70, 60, 50), 40)
	schrift(tafel, hinten, Enum.NormalId.Back, Color3.fromRGB(70, 60, 50), 40)
	return m
end

-- Absperrung am Ende einer Sackgasse (rot-weiß gestreift)
local function absperrung(mitte: Vector3, richtung: Vector3, breite: number, parent: Instance)
	local m = modellNeu("Absperrung", parent)
	local quer = rechtsVon(richtung)
	local anzahl = math.max(3, math.floor(breite / 2.4))
	local stueck = breite / anzahl
	for _, q in { -breite / 2 + 0.3, 0, breite / 2 - 0.3 } do
		local p = mitte + quer * q
		local boden = Weltkarte.hoehe(p.X, p.Z)
		saeule("Pfosten", Vector3.new(p.X, boden - 0.5, p.Z), 3.1, 0.4, FARBE.Weiss, nil, m)
	end
	local cf0 = CFrame.fromMatrix(mitte, quer, OBEN)
	for k = 0, anzahl - 1 do
		local q = -breite / 2 + (k + 0.5) * stueck
		local farbe = if k % 2 == 0 then FARBE.Rot else FARBE.Weiss
		local boden = Weltkarte.hoehe(mitte.X, mitte.Z)
		local cf = cf0 + quer * q + Vector3.new(0, boden - mitte.Y + 2.1, 0)
		block("Bake", Vector3.new(stueck, 0.7, 0.25), cf, farbe, nil, m)
	end
	return m
end

local function baueOrtsschilder(infos, ordner: Instance)
	for _, info in infos do
		local zone = Weltkarte.zoneAn(info.pos.X, info.pos.Z)
		local imOrt = zone ~= nil and zone.id == "Wackelhausen"
		if imOrt and (info.art == "Kreuzung" or info.art == "Ecke") then
			-- Straßenschild auf dem Eck-Gehweg zwischen zwei Armen verschiedener Straßen
			local a = info.arme[1]
			local b = nil
			for _, x in info.arme do
				if x.L ~= a.L and math.abs(x.richtung:Dot(a.richtung)) < 0.1 then
					b = x
					break
				end
			end
			if b and a.gehweg and b.gehweg then
				local e = a.halb + GEHWEG - 1.2
				local fuss = info.pos + (a.richtung + b.richtung) * e + Vector3.new(0, BORD, 0)
				strassenSchild(fuss, {
					{ text = a.L.name, richtung = a.richtung },
					{ text = b.L.name, richtung = b.richtung },
				}, ordner)
			end
		elseif imOrt and info.art == "Uebergang" then
			-- Ortseingang: Schild an der Straße, die von außen kommt
			for _, a in info.arme do
				if not a.gehweg then
					local s = a.sK + a.d * 16
					local p, _, _ = ort(a.L, s)
					local blick = a.richtung -- die Ankommenden schauen entgegen dieser Richtung auf das Schild
					local rechtsAnkommend = rechtsVon(-a.richtung)
					local q = p + rechtsAnkommend * (a.halb + 2.6)
					local fuss = Vector3.new(q.X, Weltkarte.hoehe(q.X, q.Z), q.Z)
					ortsSchild(
						fuss,
						blick,
						"Wackelhausen\nGemeinde der Glibbs",
						"Auf Wiedersehen!\nBis bald in Wackelhausen",
						ordner
					)
				end
			end
		elseif imOrt and info.art == "Ende" and info.echt then
			local a = info.arme[1]
			local breite = 2 * (a.halb + (if a.gehweg then GEHWEG else 0))
			local mitte = info.pos - a.richtung * 1.2
			absperrung(mitte, a.richtung, breite, ordner)
		end
	end
end

----------------------------------------------------------------------
-- 10. Alles bauen
----------------------------------------------------------------------

-- Verteilt die PointLights sparsam: Brückenlampen zuerst, dann gleichmäßig über die Straßen.
local function verteileLichter()
	local function licht(p: BasePart)
		local l = Instance.new("PointLight")
		l.Range = 24
		l.Brightness = 1.4
		l.Color = Color3.fromRGB(255, 214, 150)
		l.Shadows = false
		l.Enabled = false -- tagsüber aus, die Atmosphäre schaltet nachts ein
		l.Parent = p
		if p.Name == "Lampe" and p.Material == Enum.Material.Glass then
			GeleeLaterne.lichtFarbe(p) -- Gelee-Laterne: Licht in ihrer Farbe
		end
		zaehler.lichter += 1
	end
	local gruppen = { [3] = {}, [2] = {}, [1] = {} }
	for _, k in lampenKoepfe do
		local g = gruppen[k.gewicht]
		if g then
			table.insert(g, k.teil)
		end
	end
	local rest = MAX_LICHTER
	for _, eintrag in { { 3, 2, 8 }, { 2, 3, 6 } } do
		local liste, jede, hoechstens = gruppen[eintrag[1]], eintrag[2], eintrag[3]
		local n = 0
		for i, p in liste do
			if (i - 1) % jede == 0 and n < hoechstens and rest > 0 then
				licht(p)
				n += 1
				rest -= 1
			end
		end
	end
	local strasse = gruppen[1]
	if rest > 0 and #strasse > 0 then
		local schritt = math.max(1, math.ceil(#strasse / rest))
		for i = 1, #strasse, schritt do
			if rest <= 0 then
				break
			end
			licht(strasse[i])
			rest -= 1
		end
	end
end

-- Baut alle Straßen in einen Ordner "Strassen" unter ordner.
function Strassen.bauen(ordner: Instance): { Wegpunkte: { Vector3 }, Teile: number }
	local start = os.clock()
	zaehler.teile = 0
	zaehler.lichter = 0
	table.clear(lampenKoepfe)
	local wegpunkte: { Vector3 } = {}

	local wurzel = ordnerNeu("Strassen", ordner)

	local linien = {}
	for _, s in Weltkarte.Strassen do
		if s.nurKarte ~= true and s.punkte and #s.punkte >= 2 then
			table.insert(linien, neueLinie(s, #linien + 1))
		end
	end
	local ok, infos, nachId = pcall(analysiereKnoten, linien)
	if not ok then
		warn("[Strassen] Knoten-Analyse fehlgeschlagen: " .. tostring(infos))
		return { Wegpunkte = wegpunkte, Teile = 0 }
	end

	local function schritt(name: string, fn: () -> ())
		local fertig, fehler = pcall(fn)
		if not fertig then
			warn("[Strassen] " .. name .. " fehlgeschlagen: " .. tostring(fehler))
		end
	end

	local staender: { Vector3 } = {}
	local leitplanken = {}
	schritt("Fahrbahnen", function()
		baueFahrbahnen(linien, infos, ordnerNeu("Fahrbahnen", wurzel))
	end)
	schritt("Markierungen", function()
		baueMarkierungen(linien, infos, ordnerNeu("Markierungen", wurzel))
	end)
	schritt("Gehwege", function()
		baueGehwege(linien, ordnerNeu("Gehwege", wurzel), wegpunkte)
	end)
	schritt("Brücken", function()
		baueBruecken(linien, ordnerNeu("Bruecken", wurzel))
	end)
	schritt("Laternen", function()
		baueLaternen(linien, ordnerNeu("Laternen", wurzel), staender)
	end)
	-- Wegweiser vor Leitplanken und Leitpfosten: die halten dann Abstand zu ihnen
	local schilder = ordnerNeu("Schilder", wurzel)
	schritt("Wegweiser", function()
		baueWegweiser(linien, infos, nachId, schilder, staender)
	end)
	local rand = ordnerNeu("Strassenrand", wurzel)
	schritt("Leitplanken", function()
		baueLeitplanken(linien, rand, leitplanken)
	end)
	schritt("Leitpfosten", function()
		baueLeitpfosten(linien, rand, staender, leitplanken)
	end)
	schritt("Ortsschilder", function()
		baueOrtsschilder(infos, schilder)
	end)
	schritt("Lichter", verteileLichter)
	schritt("Nachtlicht-Tags", function()
		for _, k in lampenKoepfe do
			markiere(k.teil, "Nachtlicht")
		end
	end)

	-- für Tests und Fehlersuche
	Strassen.letzteAnalyse = { linien = linien, knoten = infos, lichter = zaehler.lichter }

	print(
		string.format(
			"[Strassen] %d Teile, %d Lichter, %d Wegpunkte in %.2f s",
			zaehler.teile,
			zaehler.lichter,
			#wegpunkte,
			os.clock() - start
		)
	)
	return { Wegpunkte = wegpunkte, Teile = zaehler.teile }
end

return Strassen
