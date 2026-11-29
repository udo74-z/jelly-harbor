-- Weltkarte: der gemeinsame Bauplan der ganzen Welt (für Server und Client).
--
-- Hier steht, wo Land und Wasser sind, wie hoch der Boden an jeder Stelle ist und wo Straßen,
-- Brücken, der Bach, die Zonen und die besonderen Orte liegen. Dieses Modul erzeugt KEINE
-- Instanzen. Das Gelände (Gelaende.luau), die Straßen (Strassen.luau), die Zonen, die Natur und die
-- Karte (Karte.luau) lesen nur diese Daten. Dadurch passen alle Teile genau zusammen.
--
-- Koordinaten: X zeigt nach Osten, Z nach Süden (also -Z = Norden), Y nach oben.
-- Meeresspiegel ist Y = 0. Die Stadtinsel um (0, 0) baut WorldBuilder selbst, sie steht hier nur,
-- damit die Karte sie zeigen kann. Innerhalb von STADT.schutz verändert niemand sonst den Boden.
--
-- Wichtigste Funktionen:
--   Weltkarte.hoehe(x, z)          Oberkante des Bodens (mit Straßendämmen und Bachbett)
--   Weltkarte.hoeheBasis(x, z)     Boden ohne Straßen und Bach (Landschaft + Zonen-Plateaus)
--   Weltkarte.wasserspiegel(x, z)  Höhe der Wasseroberfläche, wenn dort Wasser über dem Boden steht
--   Weltkarte.bodenArt(x, z, h, steigung)  "Sand", "Gras", "Wald", "Fels", "Schnee", ... (Text)
--   Weltkarte.naechsteStrasse(x, z, maxAbstand)  nächste Straße mit Abstand und Fahrbahnhöhe
--   Weltkarte.zoneAn(x, z)         Zone an dieser Stelle (oder nil)
--   Weltkarte.istFrei(x, z, rand)  darf hier Natur stehen? (Land, keine Straße, keine Baufläche)

local Weltkarte = {}

----------------------------------------------------------------------
-- Grundwerte
----------------------------------------------------------------------

Weltkarte.MEER = 0 -- Wasserspiegel des Meeres
Weltkarte.GRUND = -24 -- Meeresboden weit draußen
Weltkarte.GRENZE = 2600 -- so weit reicht das Meer in X und Z um die Mitte (für das Gelände)

-- Die Stadtinsel (baut WorldBuilder): Sand bis Radius 262 (Oberkante 8), Stufen bis 274 (5,5) und
-- 285 (3). Fahrbahn der Stadtstraßen hat die Oberkante 8,7.
Weltkarte.STADT = { x = 0, z = 0, radius = 285, schutz = 296, boden = 8, strasse = 8.7, ring = 150 }

-- Straßenquerschnitt (für alle Straßen außerhalb der Stadt gleich)
Weltkarte.STRASSE = {
	schulter = 12, -- so breit wird das Gelände neben der Fahrbahn an die Straße angeglichen
	unterFahrbahn = 0.35, -- so weit liegt der Boden unter der Fahrbahn-Oberkante
	gehwegBreite = 6, -- Gehweg (falls die Straße einen hat), direkt an der Fahrbahn
	bordHoehe = 0.35, -- Gehweg-Oberkante liegt so viel über der Fahrbahn
	maxSteigung = 0.13,
}

----------------------------------------------------------------------
-- Kleine Rechenhelfer
----------------------------------------------------------------------

local function begrenze(v: number, a: number, b: number): number
	if v < a then
		return a
	elseif v > b then
		return b
	end
	return v
end

local function mische(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- weicher Übergang von 0 (v <= a) nach 1 (v >= b)
local function glatt(a: number, b: number, v: number): number
	local t = begrenze((v - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

-- weiches Maximum/Minimum (k = Breite der Rundung)
local function sanftMax(a: number, b: number, k: number): number
	local h = begrenze(0.5 + 0.5 * (a - b) / k, 0, 1)
	return mische(b, a, h) + k * h * (1 - h)
end

local function sanftMin(a: number, b: number, k: number): number
	local h = begrenze(0.5 + 0.5 * (b - a) / k, 0, 1)
	return mische(b, a, h) - k * h * (1 - h)
end

-- Rauschen mit mehreren Lagen, Ergebnis etwa -1..1 (immer gleich für gleiche Eingaben)
local function fbm(x: number, z: number, f: number, lagen: number, saat: number): number
	local summe, amp, norm = 0, 1, 0
	for i = 1, lagen do
		summe += amp * math.noise(
			x * f + saat * 3.17 + i * 0.71,
			z * f - saat * 1.73 + i * 1.37,
			saat * 0.37 + i * 0.53
		)
		norm += amp
		amp *= 0.5
		f *= 2.07
	end
	return begrenze(summe / norm * 1.6, -1, 1)
end

local function ellipseWert(x: number, z: number, f): number
	local dx, dz = (x - f.x) / f.rx, (z - f.z) / f.rz
	return (1 - math.sqrt(dx * dx + dz * dz)) * math.min(f.rx, f.rz)
end

local function kreisWert(x: number, z: number, f): number
	local dx, dz = x - f.x, z - f.z
	return f.r - math.sqrt(dx * dx + dz * dz)
end

local function formWert(x: number, z: number, f): number
	if f.rx then
		return ellipseWert(x, z, f)
	end
	return kreisWert(x, z, f)
end

local function rechteckAbstand(x: number, z: number, r): number
	local dx = math.max(r.x0 - x, 0, x - r.x1)
	local dz = math.max(r.z0 - z, 0, z - r.z1)
	return math.sqrt(dx * dx + dz * dz)
end

local function polar(grad: number, r: number): (number, number)
	local w = math.rad(grad)
	return math.cos(w) * r, math.sin(w) * r
end

Weltkarte.hilfe = {
	begrenze = begrenze,
	mische = mische,
	glatt = glatt,
	fbm = fbm,
	polar = polar,
	rechteckAbstand = rechteckAbstand,
}

----------------------------------------------------------------------
-- Land und Meer
----------------------------------------------------------------------

-- Das Festland liegt im Westen, Norden und Osten um die Stadtinsel herum, getrennt durch einen
-- Kanal. Im Süden ist offenes Meer mit kleinen Inseln.
local KONTINENT = {
	{ x = 0, z = -790, rx = 1100, rz = 650 }, -- Hauptland im Norden
	{ x = -650, z = -60, r = 390 }, -- Westarm
	{ x = 720, z = -80, r = 360 }, -- Ostarm
}
local KANAL_RADIUS = 395 -- Küste des Festlands gegenüber der Stadt (Abstand zur Mitte)

-- Runde Buchten, die ins Land geschnitten werden (Wasser innerhalb von r)
local BUCHTEN = {
	{ x = -640, z = 415, r = 135 }, -- Perlenbucht
}

-- Breite Sandstrände (Mitte, Radius): dort ist der Strand bis zu `faktor`-mal so breit
local BREITE_STRAENDE = {
	{ x = -640, z = 300, r = 260, faktor = 2.4 }, -- Perlenbucht
}

Weltkarte.Inseln = {
	{ id = "Muschelinsel", name = "Muschelinsel", x = 360, z = 560, r = 75 },
	{ id = "Palmeninsel", name = "Palmeninsel", x = -250, z = 640, r = 60 },
	{ id = "Schatzinsel", name = "Schatzinsel", x = 90, z = 790, r = 48 },
}

-- Ferne, unbewohnte Bergeninseln am Horizont (nur Gelände)
Weltkarte.Hintergrund = {
	{ x = -1550, z = 900, r = 300, hoehe = 140 },
	{ x = 1500, z = 980, r = 260, hoehe = 110 },
	{ x = -1950, z = -650, r = 330, hoehe = 170 },
	{ x = 1900, z = -600, r = 300, hoehe = 150 },
	{ x = 380, z = 1750, r = 230, hoehe = 90 },
	{ x = -760, z = 1680, r = 200, hoehe = 80 },
	{ x = 1180, z = 1620, r = 170, hoehe = 70 },
	{ x = -950, z = -1950, r = 320, hoehe = 200 },
	{ x = 950, z = -2000, r = 300, hoehe = 180 },
}

-- Gebirge am Nordrand und in den Nordecken ("Zuckerguss-Gipfel", oben Schnee)
local GEBIRGE = {
	{ x = 0, z = -1360, rx = 1300, rz = 230 },
	{ x = -1000, z = -830, r = 330 },
	{ x = 1000, z = -830, r = 330 },
}

-- Der Puddingvulkan
Weltkarte.Vulkan = {
	x = -30,
	z = -1010,
	rFuss = 380, -- hier beginnt der Kegel
	rRand = 92, -- Kraterrand (höchste Stelle)
	hRand = 225,
	rKrater = 58, -- flacher Kraterboden bis zu diesem Radius
	hKrater = 178,
	seeHoehe = 183, -- Oberfläche des Gelee-Sees im Krater (baut die Vulkan-Zone als Teil)
}

local function kontinentWert(x: number, z: number): number
	local w = formWert(x, z, KONTINENT[1])
	for i = 2, #KONTINENT do
		w = sanftMax(w, formWert(x, z, KONTINENT[i]), 160)
	end
	-- unregelmäßige Küste mit Buchten und Landzungen
	w += 45 * fbm(x, z, 1 / 320, 3, 1) + 14 * fbm(x, z, 1 / 95, 2, 2)
	return w
end

local function kanalWert(x: number, z: number): number
	local r = math.sqrt(x * x + z * z)
	if r < 1 then
		return -KANAL_RADIUS
	end
	local n = math.noise(x / r * 2.3 + 5.1, z / r * 2.3 + 2.7, 0.77) * 1.4
	return r - (KANAL_RADIUS + 18 * n)
end

-- Wie weit ist (x, z) im Land? Positiv = Land (ungefähr Abstand zur Küste), negativ = Meer.
-- Liefert außerdem, ob der Wert von einer Hintergrund-Insel stammt (dann deren Eintrag).
local function landWert(x: number, z: number): (number, any)
	local w = sanftMin(kontinentWert(x, z), kanalWert(x, z), 45)
	for _, b in BUCHTEN do
		local dx, dz = x - b.x, z - b.z
		if math.abs(dx) < b.r + 120 and math.abs(dz) < b.r + 120 then
			w = sanftMin(w, math.sqrt(dx * dx + dz * dz) - b.r + 8 * fbm(x, z, 1 / 50, 2, 8), 40)
		end
	end
	for _, insel in Weltkarte.Inseln do
		local dx, dz = x - insel.x, z - insel.z
		if math.abs(dx) < insel.r + 130 and math.abs(dz) < insel.r + 130 then
			local wi = insel.r - math.sqrt(dx * dx + dz * dz) + 10 * fbm(x, z, 1 / 40, 2, 5)
			if wi > w then
				w = wi
			end
		end
	end
	local quelle = nil
	for _, insel in Weltkarte.Hintergrund do
		local dx, dz = x - insel.x, z - insel.z
		if math.abs(dx) < insel.r + 200 and math.abs(dz) < insel.r + 200 then
			local wi = insel.r - math.sqrt(dx * dx + dz * dz) + 50 * fbm(x, z, 1 / 160, 3, 6)
			if wi > w then
				w = wi
				quelle = insel
			end
		end
	end
	return w, quelle
end
Weltkarte.landWert = function(x: number, z: number): number
	return (landWert(x, z))
end

----------------------------------------------------------------------
-- Zonen
----------------------------------------------------------------------

-- art "Kreis" (x, z, r) oder "Rechteck" (x0, z0, x1, z1).
-- hoehe + rand: das Gelände wird dort eben auf diese Höhe gebracht (rand = Übergangsbreite).
-- bauflaechen: hier baut die Zone selbst, allgemeine Natur bleibt draußen.
-- farbe: für die Karte.
Weltkarte.Zonen = {
	{
		id = "Hafenstadt",
		name = "Hafenstadt",
		art = "Kreis",
		x = 0,
		z = 0,
		r = 285,
		farbe = Color3.fromRGB(178, 221, 247),
		bauflaechen = {},
	},
	{
		id = "Wackelhausen",
		name = "Wackelhausen",
		art = "Rechteck",
		x0 = 160,
		z0 = -720,
		x1 = 520,
		z1 = -420,
		hoehe = 14,
		rand = 80,
		farbe = Color3.fromRGB(255, 218, 158),
		bauflaechen = { { x0 = 150, z0 = -730, x1 = 530, z1 = -410 } },
	},
	{
		id = "WabbelWerke",
		name = "Wabbel-Werke",
		art = "Rechteck",
		x0 = 600,
		z0 = -250,
		x1 = 940,
		z1 = 60,
		hoehe = 11,
		rand = 70,
		farbe = Color3.fromRGB(199, 206, 234),
		bauflaechen = { { x0 = 590, z0 = -260, x1 = 950, z1 = 70 } },
	},
	{
		id = "Beerenhof",
		name = "Beerenhof",
		art = "Rechteck",
		x0 = -860,
		z0 = -230,
		x1 = -590,
		z1 = 40,
		hoehe = 12,
		rand = 80,
		farbe = Color3.fromRGB(255, 183, 178),
		bauflaechen = { { x0 = -870, z0 = -240, x1 = -580, z1 = 50 } },
	},
	{
		id = "Wackelwald",
		name = "Wackelwald",
		art = "Kreis",
		x = -540,
		z = -690,
		r = 250,
		farbe = Color3.fromRGB(150, 205, 150),
		-- Lichtung des Baumhausdorfs am Teich
		bauflaechen = { { x0 = -640, z0 = -760, x1 = -500, z1 = -600 } },
	},
	{
		id = "Puddingvulkan",
		name = "Puddingvulkan",
		art = "Kreis",
		x = -30,
		z = -1010,
		r = 380,
		farbe = Color3.fromRGB(240, 190, 140),
		bauflaechen = {},
	},
	{
		id = "Perlenbucht",
		name = "Perlenbucht",
		art = "Kreis",
		x = -640,
		z = 290,
		r = 160,
		farbe = Color3.fromRGB(255, 241, 168),
		-- Strand, Promenade, Steg und Riesenrad
		bauflaechen = { { x0 = -790, z0 = 215, x1 = -490, z1 = 420 } },
	},
	{
		id = "Gebirge",
		name = "Zuckerguss-Gipfel",
		art = "Kreis",
		x = 0,
		z = -1380,
		r = 0, -- nur Beschriftung auf der Karte
		farbe = Color3.fromRGB(235, 240, 250),
		bauflaechen = {},
	},
}

local ZONE_NACH_ID = {}
for _, zone in Weltkarte.Zonen do
	ZONE_NACH_ID[zone.id] = zone
end
function Weltkarte.zone(id: string)
	return ZONE_NACH_ID[id]
end

local PLATEAUS = {}
for _, zone in Weltkarte.Zonen do
	if zone.hoehe then
		table.insert(PLATEAUS, zone)
	end
end

local function zonenAbstand(zone, x: number, z: number): number
	if zone.art == "Rechteck" then
		return rechteckAbstand(x, z, zone)
	end
	local dx, dz = x - zone.x, z - zone.z
	return math.max(0, math.sqrt(dx * dx + dz * dz) - zone.r)
end

function Weltkarte.zoneAn(x: number, z: number)
	for _, zone in Weltkarte.Zonen do
		if zone.r ~= 0 and zonenAbstand(zone, x, z) <= 0 then
			return zone
		end
	end
	for _, insel in Weltkarte.Inseln do
		local dx, dz = x - insel.x, z - insel.z
		if dx * dx + dz * dz <= (insel.r + 15) * (insel.r + 15) then
			return insel
		end
	end
	return nil
end

----------------------------------------------------------------------
-- Höhe der Landschaft (ohne Straßen und Bach)
----------------------------------------------------------------------

-- Wie viel breiter ist der Strand hier? (1 = normal)
local function strandFaktor(x: number, z: number): number
	local f = 1
	for _, b in BREITE_STRAENDE do
		local dx, dz = x - b.x, z - b.z
		local d = math.sqrt(dx * dx + dz * dz)
		if d < b.r then
			f = math.max(f, 1 + (b.faktor - 1) * (1 - glatt(b.r * 0.5, b.r, d)))
		end
	end
	return f
end

local function stadtHoehe(r: number): number
	if r <= 262 then
		return 8
	elseif r <= 274 then
		return 5.5
	elseif r <= 285 then
		return 3
	end
	return -4 - 20 * glatt(285, 330, r)
end

local function vulkanKegel(d: number): number?
	local V = Weltkarte.Vulkan
	if d >= V.rFuss then
		return nil
	end
	if d <= V.rRand then
		return mische(V.hKrater, V.hRand, glatt(V.rKrater, V.rRand, d))
	end
	local t = (d - V.rRand) / (V.rFuss - V.rRand)
	return V.hRand * (1 - t) ^ 1.7
end
Weltkarte.vulkanKegel = vulkanKegel

local function gebirgsMaske(x: number, z: number): number
	local g = formWert(x, z, GEBIRGE[1])
	for i = 2, #GEBIRGE do
		g = sanftMax(g, formWert(x, z, GEBIRGE[i]), 150)
	end
	if g <= -40 then
		return 0
	end
	local V = Weltkarte.Vulkan
	local dvx, dvz = x - V.x, z - V.z
	local dv = math.sqrt(dvx * dvx + dvz * dvz)
	return glatt(-40, 200, g) * glatt(V.rFuss + 20, V.rFuss + 230, dv)
end

function Weltkarte.hoeheBasis(x: number, z: number): number
	local S = Weltkarte.STADT
	local r = math.sqrt(x * x + z * z)
	if r < S.schutz then
		return stadtHoehe(r)
	end

	local L, hintergrund = landWert(x, z)
	local h
	if L < 0 then
		h = Weltkarte.GRUND * glatt(0, 120, -L)
	else
		local sb = strandFaktor(x, z)
		local strand = 4.5 * glatt(0, 45 * sb, L)
		local land = 10 + 8 * fbm(x, z, 1 / 380, 3, 3) + 3 * fbm(x, z, 1 / 110, 2, 4)
		h = mische(strand, math.max(land, 5), glatt(30 * sb, 110 * sb, L))
	end

	if hintergrund then
		-- Bergige Insel am Horizont (nur auf ihrem Land; ringsum bleibt Meer)
		if L > 0 then
			local berg = hintergrund.hoehe
				* glatt(0, hintergrund.r * 0.85, L) ^ 1.4
				* (0.75 + 0.35 * fbm(x, z, 1 / 120, 3, 9))
			h = math.max(h, berg)
		end
		return h
	end

	if L > 0 then
		-- Gebirge im Norden
		local m = gebirgsMaske(x, z)
		if m > 0 then
			local grat = 1 - math.abs(fbm(x, z, 1 / 300, 4, 7))
			h += m * glatt(0, 120, L) * (60 + 250 * grat ^ 1.5)
		end

		-- Vulkan
		local V = Weltkarte.Vulkan
		local dvx, dvz = x - V.x, z - V.z
		local dv = math.sqrt(dvx * dvx + dvz * dvz)
		local kegel = vulkanKegel(dv)
		if kegel then
			if dv > V.rRand then
				local t = (dv - V.rRand) / (V.rFuss - V.rRand)
				kegel += 5 * fbm(x, z, 1 / 60, 2, 11) * (1 - t) * glatt(0, 0.15, t)
			end
			h = sanftMax(h, kegel, 12)
		end

		-- Ebene Bauplätze der Zonen
		for _, zone in PLATEAUS do
			local d = zonenAbstand(zone, x, z)
			if d < zone.rand then
				h = mische(h, zone.hoehe, 1 - glatt(0, zone.rand, d))
			end
		end
	end
	return h
end

----------------------------------------------------------------------
-- Straßen
----------------------------------------------------------------------

-- Knoten = Kreuzungen, Brückenköpfe und Enden. y = feste Fahrbahnhöhe (sonst aus dem Gelände).
local KNOTEN = {}
local function knoten(id: string, x: number, z: number, y: number?)
	KNOTEN[id] = { id = id, x = x, z = z, y = y, strassen = {} }
end

-- Ausfahrten aus der Stadt: von der Ringstraße (Außenkante r = 161) über die Insel zur Brücke.
for _, a in { { "N", 255 }, { "O", 345 }, { "W", 165 } } do
	local name, grad = a[1], a[2]
	local x0, z0 = polar(grad, 161)
	local x1, z1 = polar(grad, 262)
	local x2, z2 = polar(grad, 428)
	local x3, z3 = polar(grad, 480)
	knoten("Ring" .. name, x0, z0, Weltkarte.STADT.strasse)
	knoten("Insel" .. name, x1, z1, Weltkarte.STADT.strasse)
	knoten("Land" .. name, x2, z2, 9.5)
	knoten("Kreuz" .. name, x3, z3, nil)
end

local VULKAN_START_GRAD = 100
local VULKAN_START_R = 350
do
	local V = Weltkarte.Vulkan
	local sx, sz = polar(VULKAN_START_GRAD, VULKAN_START_R)
	knoten("VulkanFuss", V.x + sx, V.z + sz, nil)
end
knoten("HausenWest", 160, -570, 14)
knoten("HausenSued", 420, -420, 14)
knoten("AhornOst", 520, -570, 14)
knoten("LindenSued", 280, -420, 14)
knoten("LindenNord", 280, -700, 14)
knoten("BirkenNord", 420, -700, 14)
knoten("Werkstor", 600, -100, 11)
knoten("Hoftor", -590, 0, 12)
knoten("HofNord", -720, -230, 12)
knoten("Bucht", -640, 240, 6)
knoten("Dorf", -560, -610, nil)
knoten("LindenKreuz", 280, -570, 14)
knoten("BirkenKreuz", 420, -570, 14)
Weltkarte.Knoten = KNOTEN

-- Straßenliste: Kontrollpunkte (x, z) werden mit einer weichen Kurve verbunden.
-- art: "Asphalt", "Feldweg", "Bruecke" (eigene Pfeiler, keine Geländeanpassung)
local STRASSEN_PLAN = {
	-- Stadtausfahrten und Kanalbrücken
	{
		id = "AusfahrtN",
		name = "Nordausfahrt",
		art = "Asphalt",
		breite = 18,
		gehweg = true,
		punkte = { "RingN", "InselN" },
	},
	{
		id = "AusfahrtO",
		name = "Ostausfahrt",
		art = "Asphalt",
		breite = 18,
		gehweg = true,
		punkte = { "RingO", "InselO" },
	},
	{
		id = "AusfahrtW",
		name = "Westausfahrt",
		art = "Asphalt",
		breite = 18,
		gehweg = true,
		punkte = { "RingW", "InselW" },
	},
	{
		id = "Nordbruecke",
		name = "Wackelbrücke",
		art = "Bruecke",
		stil = "Haengebruecke",
		bogen = 3,
		breite = 18,
		gehweg = true,
		punkte = { "InselN", "LandN" },
	},
	{
		id = "Ostbruecke",
		name = "Ostbrücke",
		art = "Bruecke",
		stil = "Bogenbruecke",
		bogen = 2.5,
		breite = 18,
		gehweg = true,
		punkte = { "InselO", "LandO" },
	},
	{
		id = "Westbruecke",
		name = "Westbrücke",
		art = "Bruecke",
		stil = "Bogenbruecke",
		bogen = 2.5,
		breite = 18,
		gehweg = true,
		punkte = { "InselW", "LandW" },
	},
	{ id = "ZufahrtN", name = "Nordzufahrt", art = "Asphalt", breite = 18, punkte = { "LandN", "KreuzN" } },
	{ id = "ZufahrtO", name = "Ostzufahrt", art = "Asphalt", breite = 18, punkte = { "LandO", "KreuzO" } },
	{ id = "ZufahrtW", name = "Westzufahrt", art = "Asphalt", breite = 18, punkte = { "LandW", "KreuzW" } },

	-- Festland
	{
		id = "Vulkanstrasse",
		name = "Vulkanstraße",
		art = "Asphalt",
		breite = 16,
		leitplanke = true,
		punkte = { "KreuzN", { -112, -560 }, "VulkanFuss", "SPIRALE" },
	},
	{
		id = "HausenerStrasse",
		name = "Hausener Straße",
		art = "Asphalt",
		breite = 18,
		punkte = { "KreuzN", { -30, -505 }, { 70, -548 }, "HausenWest" },
	},
	{
		id = "Waldstrasse",
		name = "Waldstraße",
		art = "Asphalt",
		breite = 16,
		punkte = { "KreuzN", { -215, -486 }, { -305, -508 }, { -400, -522 }, { -490, -548 }, "Dorf" },
	},
	{
		id = "Werkstrasse",
		name = "Werkstraße",
		art = "Asphalt",
		breite = 18,
		punkte = { "KreuzO", { 530, -112 }, "Werkstor" },
	},
	{
		id = "BirkenZufahrt",
		name = "Birkenallee",
		art = "Asphalt",
		breite = 18,
		punkte = { "KreuzO", { 445, -230 }, { 425, -340 }, "HausenSued" },
	},
	{
		id = "Hofstrasse",
		name = "Hofstraße",
		art = "Asphalt",
		breite = 16,
		punkte = { "KreuzW", { -530, 70 }, "Hoftor" },
	},
	{
		id = "Strandstrasse",
		name = "Strandstraße",
		art = "Asphalt",
		breite = 16,
		punkte = { "KreuzW", { -515, 168 }, { -575, 222 }, "Bucht" },
	},
	{
		id = "Feldweg",
		name = "Feldweg",
		art = "Feldweg",
		breite = 10,
		punkte = { "HofNord", { -705, -330 }, { -655, -430 }, { -600, -525 }, "Dorf" },
	},

	-- Wackelhausen (mit Gehwegen)
	{
		id = "Ahornweg",
		name = "Ahornweg",
		art = "Asphalt",
		breite = 18,
		gehweg = true,
		gerade = true,
		punkte = { "HausenWest", "LindenKreuz", "BirkenKreuz", "AhornOst" },
	},
	{
		id = "Lindenweg",
		name = "Lindenweg",
		art = "Asphalt",
		breite = 18,
		gehweg = true,
		gerade = true,
		punkte = { "LindenSued", "LindenKreuz", "LindenNord" },
	},
	{
		id = "Birkenweg",
		name = "Birkenweg",
		art = "Asphalt",
		breite = 18,
		gehweg = true,
		gerade = true,
		punkte = { "HausenSued", "BirkenKreuz", "BirkenNord" },
	},
	{
		id = "Kastanienweg",
		name = "Kastanienweg",
		art = "Asphalt",
		breite = 18,
		gehweg = true,
		gerade = true,
		punkte = { "LindenNord", "BirkenNord" },
	},
}

-- Nur für die Karte: die Straßen der Stadt (baut WorldBuilder)
local function stadtStrassenFuerKarte()
	local liste = {}
	local ring = {}
	for i = 0, 48 do
		local x, z = polar(i / 48 * 360, Weltkarte.STADT.ring)
		table.insert(ring, Vector3.new(x, Weltkarte.STADT.strasse, z))
	end
	table.insert(
		liste,
		{ id = "StadtRing", name = "Ringstraße", art = "Stadt", breite = 22, nurKarte = true, punkte = ring }
	)
	local y = Weltkarte.STADT.strasse
	for _, s in
		{
			{ "StadtNord", 0, -30, 0, -150 },
			{ "StadtSued", 0, 30, 0, 245 },
			{ "StadtOst", 30, 0, 150, 0 },
			{ "StadtWest", -30, 0, -150, 0 },
		}
	do
		table.insert(liste, {
			id = s[1],
			name = "Stadtstraße",
			art = "Stadt",
			breite = 18,
			nurKarte = true,
			punkte = { Vector3.new(s[2], y, s[3]), Vector3.new(s[4], y, s[5]) },
		})
	end
	return liste
end

-- Spirale auf den Vulkan: Halbmesser wird so verkleinert, dass die Steigung gleich bleibt.
local function vulkanSpirale(): { { number } }
	local V = Weltkarte.Vulkan
	local punkte = {}
	local winkel = math.rad(VULKAN_START_GRAD)
	local r = VULKAN_START_R
	local ziel = V.rRand + 22
	local schritt = 4
	local steigung = 0.105
	local schritte = 0
	while r > ziel and schritte < 4000 do
		schritte += 1
		winkel += schritt / r
		-- Neigung des Kegels an dieser Stelle (Ableitung der Höhe nach dem Radius)
		local h1 = vulkanKegel(r) or 0
		local h2 = vulkanKegel(r - 1) or 0
		local neigung = math.max(h2 - h1, 0.05)
		local dr = math.min(steigung * schritt / neigung, schritt * 0.6)
		r = math.max(r - dr, ziel)
		if schritte % 2 == 0 then
			table.insert(punkte, { V.x + math.cos(winkel) * r, V.z + math.sin(winkel) * r })
		end
	end
	return punkte
end

-- Weiche Kurve (Catmull-Rom) durch Kontrollpunkte, gleichmäßig alle `abstand` Studs abgetastet.
local function kurve(kontrolle: { { number } }, abstand: number, gerade: boolean): { { number } }
	local n = #kontrolle
	local fein = {}
	if gerade or n == 2 then
		for i = 1, n - 1 do
			local a, b = kontrolle[i], kontrolle[i + 1]
			local stuecke = math.max(1, math.ceil(math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2) / 2))
			for k = 0, stuecke - 1 do
				local t = k / stuecke
				table.insert(fein, { mische(a[1], b[1], t), mische(a[2], b[2], t) })
			end
		end
	else
		for i = 1, n - 1 do
			local p0 = kontrolle[math.max(i - 1, 1)]
			local p1 = kontrolle[i]
			local p2 = kontrolle[i + 1]
			local p3 = kontrolle[math.min(i + 2, n)]
			local laenge = math.sqrt((p2[1] - p1[1]) ^ 2 + (p2[2] - p1[2]) ^ 2)
			local stuecke = math.max(1, math.ceil(laenge / 2))
			for k = 0, stuecke - 1 do
				local t = k / stuecke
				local t2, t3 = t * t, t * t * t
				local function cr(a, b, c, d)
					return 0.5
						* (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
				end
				table.insert(fein, { cr(p0[1], p1[1], p2[1], p3[1]), cr(p0[2], p1[2], p2[2], p3[2]) })
			end
		end
	end
	table.insert(fein, { kontrolle[n][1], kontrolle[n][2] })

	-- gleichmäßig neu abtasten
	local ergebnis = { fein[1] }
	local rest = 0
	for i = 2, #fein do
		local a, b = fein[i - 1], fein[i]
		local seg = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
		local pos = abstand - rest
		while pos <= seg do
			local t = pos / seg
			table.insert(ergebnis, { mische(a[1], b[1], t), mische(a[2], b[2], t) })
			pos += abstand
		end
		rest = seg - (pos - abstand)
	end
	local letzter = fein[#fein]
	local vorher = ergebnis[#ergebnis]
	if (letzter[1] - vorher[1]) ^ 2 + (letzter[2] - vorher[2]) ^ 2 > (abstand * 0.3) ^ 2 then
		table.insert(ergebnis, letzter)
	else
		ergebnis[#ergebnis] = letzter
	end
	return ergebnis
end

local function knotenHoehe(k): number
	if k.y == nil then
		k.y = math.max(Weltkarte.hoeheBasis(k.x, k.z) + 0.6, 3)
	end
	return k.y
end

-- Höhenverlauf einer Straße: Gelände glätten, Steigung begrenzen, Enden an die Knoten heften.
local function hoehenVerlauf(fein: { { number } }, yAnfang: number?, yEnde: number?, abstand: number): { number }
	local n = #fein
	local roh = table.create(n)
	for i, p in fein do
		roh[i] = math.max(Weltkarte.hoeheBasis(p[1], p[2]) + 0.6, 2.5)
	end
	-- zweimal gleitender Mittelwert (±32 Studs)
	local fenster = math.max(1, math.floor(32 / abstand))
	for _ = 1, 2 do
		local neu = table.create(n)
		for i = 1, n do
			local s, c = 0, 0
			for k = math.max(1, i - fenster), math.min(n, i + fenster) do
				s += roh[k]
				c += 1
			end
			neu[i] = s / c
		end
		roh = neu
	end
	-- Enden anheften (linearer Ausgleich)
	local a = yAnfang or roh[1]
	local e = yEnde or roh[n]
	local da, de = a - roh[1], e - roh[n]
	for i = 1, n do
		local t = if n > 1 then (i - 1) / (n - 1) else 0
		roh[i] += mische(da, de, t)
	end
	-- Steigung begrenzen (vorwärts und rückwärts), Enden bleiben fest
	local maxD = Weltkarte.STRASSE.maxSteigung * abstand
	for _ = 1, 3 do
		for i = 2, n - 1 do
			roh[i] = begrenze(roh[i], roh[i - 1] - maxD, roh[i - 1] + maxD)
		end
		for i = n - 1, 2, -1 do
			roh[i] = begrenze(roh[i], roh[i + 1] - maxD, roh[i + 1] + maxD)
		end
	end
	return roh
end

local ABTAST = 4 -- Abstand der Straßenpunkte in Studs

local function baueStrasse(plan)
	-- Kontrollpunkte zusammensetzen
	local kontrolle = {}
	local knotenListe = {}
	for _, p in plan.punkte do
		if p == "SPIRALE" then
			for _, q in vulkanSpirale() do
				table.insert(kontrolle, q)
			end
		elseif type(p) == "string" then
			local k = KNOTEN[p]
			assert(k, "Unbekannter Knoten " .. p)
			table.insert(kontrolle, { k.x, k.z })
			table.insert(knotenListe, k)
		else
			table.insert(kontrolle, p)
		end
	end
	local fein = kurve(kontrolle, ABTAST, plan.gerade == true)

	local erster = type(plan.punkte[1]) == "string" and KNOTEN[plan.punkte[1]] or nil
	local letzterPlan = plan.punkte[#plan.punkte]
	local letzter = type(letzterPlan) == "string" and letzterPlan ~= "SPIRALE" and KNOTEN[letzterPlan] or nil
	local yA = erster and knotenHoehe(erster) or nil
	local yE = letzter and knotenHoehe(letzter) or nil

	local hoehen
	if plan.art == "Bruecke" then
		local weg = table.create(#fein)
		weg[1] = 0
		for i = 2, #fein do
			weg[i] = weg[i - 1] + math.sqrt((fein[i][1] - fein[i - 1][1]) ^ 2 + (fein[i][2] - fein[i - 1][2]) ^ 2)
		end
		local gesamt = math.max(weg[#fein], 1e-6)
		hoehen = table.create(#fein)
		for i = 1, #fein do
			local t = weg[i] / gesamt
			hoehen[i] = mische(yA or 9, yE or 9, t) + (plan.bogen or 0) * 4 * t * (1 - t)
		end
	else
		hoehen = hoehenVerlauf(fein, yA, yE, ABTAST)
	end

	local punkte = table.create(#fein)
	local laenge = 0
	for i, p in fein do
		punkte[i] = Vector3.new(p[1], hoehen[i], p[2])
		if i > 1 then
			laenge += math.sqrt((p[1] - fein[i - 1][1]) ^ 2 + (p[2] - fein[i - 1][2]) ^ 2)
		end
	end

	local strasse = {
		id = plan.id,
		name = plan.name,
		art = plan.art,
		stil = plan.stil,
		breite = plan.breite,
		gehweg = plan.gehweg == true,
		mittellinie = plan.art == "Asphalt" or plan.art == "Bruecke",
		laternen = plan.art ~= "Feldweg",
		leitplanke = plan.leitplanke == true,
		nurKarte = false,
		punkte = punkte,
		laenge = laenge,
		von = erster and erster.id or nil,
		nach = letzter and letzter.id or nil,
	}
	for _, k in knotenListe do
		table.insert(k.strassen, plan.id)
	end
	return strasse
end

----------------------------------------------------------------------
-- Bach und Teich (vom Vulkanfuß durch den Wackelwald in den Kanal)
----------------------------------------------------------------------

local BACH_PLAN = {
	{ -430, -1030 },
	{ -470, -900 },
	{ -520, -780 },
	{ -545, -690 },
	{ -520, -600 },
	{ -470, -520 },
	{ -400, -440 },
	{ -330, -370 },
	{ -285, -305 },
	{ -250, -265 },
}
Weltkarte.Teich = { x = -545, z = -690, r = 42 }
Weltkarte.BACH = { breite = 10, ufer = 9 } -- Wasserbreite und Uferböschung

----------------------------------------------------------------------
-- Räumliches Raster für schnelle Abstandsabfragen
----------------------------------------------------------------------

local ZELLE = 32
local function zellSchluessel(cx: number, cz: number): number
	return (cx + 1000) * 4096 + (cz + 1000)
end

local function rasterEinfuegen(raster, ax, az, bx, bz, rand, eintrag)
	local x0 = math.floor((math.min(ax, bx) - rand) / ZELLE)
	local x1 = math.floor((math.max(ax, bx) + rand) / ZELLE)
	local z0 = math.floor((math.min(az, bz) - rand) / ZELLE)
	local z1 = math.floor((math.max(az, bz) + rand) / ZELLE)
	for cx = x0, x1 do
		for cz = z0, z1 do
			local s = zellSchluessel(cx, cz)
			local liste = raster[s]
			if not liste then
				liste = {}
				raster[s] = liste
			end
			table.insert(liste, eintrag)
		end
	end
end

-- Abstand Punkt-Strecke, liefert (Abstand², t)
local function streckenAbstand2(px, pz, ax, az, bx, bz): (number, number)
	local vx, vz = bx - ax, bz - az
	local l2 = vx * vx + vz * vz
	local t = 0
	if l2 > 1e-9 then
		t = begrenze(((px - ax) * vx + (pz - az) * vz) / l2, 0, 1)
	end
	local qx, qz = ax + vx * t - px, az + vz * t - pz
	return qx * qx + qz * qz, t
end

----------------------------------------------------------------------
-- Aufbau beim Laden des Moduls
----------------------------------------------------------------------

-- Bach: Wasserspiegel folgt dem Gelände bergab (nie bergauf), endet im Kanal auf Meereshöhe.
Weltkarte.Bach = {}
local BACH_RASTER = {}
do
	local fein = kurve(BACH_PLAN, 4, false)
	local spiegel = math.huge
	local n = #fein
	local werte = table.create(n)
	for i, p in fein do
		local boden = Weltkarte.hoeheBasis(p[1], p[2])
		spiegel = math.min(spiegel, boden - 2.5)
		werte[i] = math.max(spiegel, 0)
	end
	-- sanft glätten, aber weiter nur bergab
	for _ = 1, 3 do
		for i = 2, n - 1 do
			werte[i] = math.min(werte[i - 1], (werte[i - 1] + werte[i] + werte[i + 1]) / 3)
		end
	end
	for i, p in fein do
		Weltkarte.Bach[i] = Vector3.new(p[1], werte[i], p[2])
	end
	local rand = Weltkarte.BACH.breite / 2 + Weltkarte.BACH.ufer + 2
	for i = 1, n - 1 do
		local a, b = Weltkarte.Bach[i], Weltkarte.Bach[i + 1]
		rasterEinfuegen(BACH_RASTER, a.X, a.Z, b.X, b.Z, rand, {
			ax = a.X,
			az = a.Z,
			ay = a.Y,
			bx = b.X,
			bz = b.Z,
			by = b.Y,
		})
	end
	-- Teich: Wasserspiegel = Bach an der nächsten Stelle
	local T = Weltkarte.Teich
	local besterD, besterY = math.huge, 0
	for _, p in Weltkarte.Bach do
		local d = (p.X - T.x) ^ 2 + (p.Z - T.z) ^ 2
		if d < besterD then
			besterD = d
			besterY = p.Y
		end
	end
	T.spiegel = besterY
end

-- Schneiden sich die Strecken a-b und c-d? Liefert den Anteil t auf a-b oder nil.
local function schnitt(ax, az, bx, bz, cx, cz, dx, dz): number?
	local rx, rz = bx - ax, bz - az
	local sx, sz = dx - cx, dz - cz
	local nenner = rx * sz - rz * sx
	if math.abs(nenner) < 1e-9 then
		return nil
	end
	local t = ((cx - ax) * sz - (cz - az) * sx) / nenner
	local u = ((cx - ax) * rz - (cz - az) * rx) / nenner
	if t >= 0 and t <= 1 and u >= 0 and u <= 1 then
		return t
	end
	return nil
end

-- Wo kreuzt eine Straße den Bach? Dort wird ein Stück zur kleinen Brücke.
local BRUECKEN_HALBLAENGE = 20
local function teileAmBach(s)
	if s.art == "Bruecke" then
		return { s }
	end
	local p = s.punkte
	local kreuzungen = {} -- Punkt-Indizes
	for i = 1, #p - 1 do
		local a, b = p[i], p[i + 1]
		for k = 1, #Weltkarte.Bach - 1 do
			local c, d = Weltkarte.Bach[k], Weltkarte.Bach[k + 1]
			if schnitt(a.X, a.Z, b.X, b.Z, c.X, c.Z, d.X, d.Z) then
				table.insert(kreuzungen, i)
				break
			end
		end
	end
	if #kreuzungen == 0 then
		return { s }
	end
	local schritte = math.ceil(BRUECKEN_HALBLAENGE / ABTAST)
	local stuecke = {}
	local anfang = 1
	local nr = 0
	local function stueck(von: number, bis: number, art: string, stil: string?)
		if bis <= von then
			return
		end
		nr += 1
		local punkte = {}
		local laenge = 0
		for i = von, bis do
			table.insert(punkte, p[i])
			if i > von then
				laenge += (Vector3.new(p[i].X, 0, p[i].Z) - Vector3.new(p[i - 1].X, 0, p[i - 1].Z)).Magnitude
			end
		end
		local neu = table.clone(s)
		neu.id = if nr == 1 then s.id else s.id .. "_" .. nr
		neu.art = art
		neu.stil = stil
		neu.punkte = punkte
		neu.laenge = laenge
		neu.von = if von == 1 then s.von else nil
		neu.nach = if bis == #p then s.nach else nil
		if art == "Bruecke" then
			neu.laternen = false
			neu.mittellinie = s.art == "Asphalt"
		end
		table.insert(stuecke, neu)
	end
	for _, k in kreuzungen do
		local b0 = math.max(anfang, k - schritte)
		local b1 = math.min(#p, k + 1 + schritte)
		stueck(anfang, b0, s.art, s.stil)
		stueck(b0, b1, "Bruecke", "Bachbruecke")
		anfang = b1
	end
	stueck(anfang, #p, s.art, s.stil)
	return stuecke
end

Weltkarte.Strassen = {}
local STRASSEN_RASTER = {}
local MAX_KORRIDOR = 30 -- größte halbe Breite + Schulter, die abgefragt wird

for _, plan in STRASSEN_PLAN do
	local ganz = baueStrasse(plan)
	if plan.id == "Vulkanstrasse" then
		-- hier endet die Spirale unterhalb des Kraterrands
		Weltkarte.Vulkan.strassenEnde = ganz.punkte[#ganz.punkte]
	end
	for _, s in teileAmBach(ganz) do
		table.insert(Weltkarte.Strassen, s)
		local p = s.punkte
		for i = 1, #p - 1 do
			local a, b = p[i], p[i + 1]
			rasterEinfuegen(STRASSEN_RASTER, a.X, a.Z, b.X, b.Z, MAX_KORRIDOR, {
				strasse = s,
				ax = a.X,
				az = a.Z,
				ay = a.Y,
				bx = b.X,
				bz = b.Z,
				by = b.Y,
			})
		end
	end
end
for _, s in stadtStrassenFuerKarte() do
	table.insert(Weltkarte.Strassen, s)
end

local STRASSE_NACH_ID = {}
for _, s in Weltkarte.Strassen do
	STRASSE_NACH_ID[s.id] = s
end
function Weltkarte.strasse(id: string)
	return STRASSE_NACH_ID[id]
end

----------------------------------------------------------------------
-- Abfragen
----------------------------------------------------------------------

-- Nächste Straße (ohne Brücken-Ausnahme). Liefert Straße, Abstand zur Mittellinie, Fahrbahnhöhe
-- an der nächsten Stelle und die Richtung (dx, dz) der Straße dort, oder nil.
function Weltkarte.naechsteStrasse(x: number, z: number, maxAbstand: number?)
	local liste = STRASSEN_RASTER[zellSchluessel(math.floor(x / ZELLE), math.floor(z / ZELLE))]
	if not liste then
		return nil
	end
	local grenze = maxAbstand or MAX_KORRIDOR
	local bestD2, best, bestT = grenze * grenze, nil, 0
	for _, e in liste do
		local d2, t = streckenAbstand2(x, z, e.ax, e.az, e.bx, e.bz)
		if d2 < bestD2 then
			bestD2, best, bestT = d2, e, t
		end
	end
	if not best then
		return nil
	end
	local laenge = math.sqrt((best.bx - best.ax) ^ 2 + (best.bz - best.az) ^ 2)
	local rx, rz = 0, 1
	if laenge > 1e-6 then
		rx, rz = (best.bx - best.ax) / laenge, (best.bz - best.az) / laenge
	end
	return best.strasse, math.sqrt(bestD2), mische(best.ay, best.by, bestT), rx, rz
end

local function bachAn(x: number, z: number): (number?, number)
	local liste = BACH_RASTER[zellSchluessel(math.floor(x / ZELLE), math.floor(z / ZELLE))]
	if not liste then
		return nil, math.huge
	end
	local bestD2, best, bestT = math.huge, nil, 0
	for _, e in liste do
		local d2, t = streckenAbstand2(x, z, e.ax, e.az, e.bx, e.bz)
		if d2 < bestD2 then
			bestD2, best, bestT = d2, e, t
		end
	end
	if not best then
		return nil, math.huge
	end
	return mische(best.ay, best.by, bestT), math.sqrt(bestD2)
end

-- Endgültige Bodenhöhe: Landschaft, darüber Straßendämme/-einschnitte, dann Bachbett und Teich.
function Weltkarte.hoehe(x: number, z: number): number
	local S = Weltkarte.STADT
	if x * x + z * z < S.schutz * S.schutz then
		return stadtHoehe(math.sqrt(x * x + z * z))
	end
	local h = Weltkarte.hoeheBasis(x, z)

	-- Straßen: Boden unter der Fahrbahn eben, daneben weicher Übergang
	local strasse, d, y = Weltkarte.naechsteStrasse(x, z)
	if strasse and strasse.art ~= "Bruecke" then
		local Q = Weltkarte.STRASSE
		local halb = strasse.breite / 2 + 1.5 + (if strasse.gehweg then Q.gehwegBreite else 0)
		local ziel = y - Q.unterFahrbahn
		if d <= halb then
			h = ziel
		elseif d < halb + Q.schulter then
			h = mische(ziel, h, glatt(0, Q.schulter, d - halb))
		end
	end

	-- Bach: Bett unter dem Wasserspiegel, Ufer steigen bis mindestens 1,5 über den Spiegel
	local B = Weltkarte.BACH
	local spiegel, db = bachAn(x, z)
	if spiegel then
		local halbW = B.breite / 2
		if db <= halbW then
			h = spiegel - 2.8 + 1.8 * (db / halbW) ^ 2
		elseif db < halbW + B.ufer then
			local oben = math.max(h, spiegel + 1.5)
			h = mische(spiegel - 1, oben, glatt(0, B.ufer, db - halbW))
		end
	end

	-- Teich
	local T = Weltkarte.Teich
	local dtx, dtz = x - T.x, z - T.z
	local dt = math.sqrt(dtx * dtx + dtz * dtz)
	if dt < T.r + 10 then
		local sohle
		if dt <= T.r then
			sohle = T.spiegel - 1 - 3 * (1 - (dt / T.r) ^ 2)
		else
			sohle = mische(T.spiegel - 1, math.max(h, T.spiegel + 1.5), glatt(0, 10, dt - T.r))
		end
		h = math.min(h, sohle)
	end
	return h
end

-- Höhe der Wasseroberfläche an (x, z), falls dort Wasser über dem Boden steht, sonst nil.
-- bodenHoehe kann mitgegeben werden (spart Rechenzeit), sonst wird sie berechnet.
function Weltkarte.wasserspiegel(x: number, z: number, bodenHoehe: number?): number?
	local S = Weltkarte.STADT
	if x * x + z * z < S.schutz * S.schutz then
		return nil
	end
	local h = bodenHoehe or Weltkarte.hoehe(x, z)
	local T = Weltkarte.Teich
	local dtx, dtz = x - T.x, z - T.z
	if dtx * dtx + dtz * dtz <= (T.r + 2) * (T.r + 2) and h < T.spiegel then
		return T.spiegel
	end
	local spiegel, db = bachAn(x, z)
	if spiegel and db <= Weltkarte.BACH.breite / 2 + 1 and h < spiegel then
		return spiegel
	end
	if h < Weltkarte.MEER then
		return Weltkarte.MEER
	end
	return nil
end

-- Bodenart als Text. Das Gelände-Modul ordnet jedem Text ein Terrain-Material zu.
-- "Sand", "Gras", "Wiese", "Wald", "Fels", "Schnee", "Vulkan", "Krater", "Erde", "Kies",
-- "Meeresgrund"
function Weltkarte.bodenArt(x: number, z: number, h: number?, steigung: number?): string
	local hoehe = h or Weltkarte.hoehe(x, z)
	local neigung = steigung or 0
	if hoehe < -1.5 then
		return "Meeresgrund"
	end
	local spiegel, db = bachAn(x, z)
	if spiegel and db <= Weltkarte.BACH.breite / 2 + 2 then
		return "Kies"
	end
	local V = Weltkarte.Vulkan
	local dvx, dvz = x - V.x, z - V.z
	local dv = math.sqrt(dvx * dvx + dvz * dvz)
	if dv < V.rRand - 4 then
		return "Krater"
	end
	if neigung > 1.1 then
		return "Fels"
	end
	if hoehe > 230 then
		return "Schnee"
	end
	if dv < V.rFuss * 0.62 and hoehe > 60 then
		return "Vulkan"
	end
	if hoehe > 150 then
		return if neigung > 0.6 then "Fels" else "Schnee"
	end
	local L = landWert(x, z)
	if L < 34 * strandFaktor(x, z) and hoehe < 6.5 then
		return "Sand"
	end
	if neigung > 0.75 then
		return "Fels"
	end
	local strasse, d = Weltkarte.naechsteStrasse(x, z)
	if strasse and strasse.art == "Feldweg" and d < strasse.breite / 2 + 1 then
		return "Erde"
	end
	local zone = Weltkarte.zoneAn(x, z)
	if zone and zone.id == "Wackelwald" then
		return "Wald"
	end
	if fbm(x, z, 1 / 140, 2, 13) > 0.35 then
		return "Wiese"
	end
	return "Gras"
end

-- Darf hier allgemeine Natur (Bäume, Büsche, Felsen) stehen?
-- rand = Mindestabstand zu Straßenrand, Bach und Bauflächen.
function Weltkarte.istFrei(x: number, z: number, rand: number?): boolean
	local abstand = rand or 4
	local S = Weltkarte.STADT
	if x * x + z * z < (S.schutz + 10) ^ 2 then
		return false
	end
	local h = Weltkarte.hoehe(x, z)
	if h < 1.5 or Weltkarte.wasserspiegel(x, z, h) then
		return false
	end
	local strasse, d = Weltkarte.naechsteStrasse(x, z, MAX_KORRIDOR)
	if strasse then
		local halb = strasse.breite / 2 + (if strasse.gehweg then Weltkarte.STRASSE.gehwegBreite else 0)
		if d < halb + abstand then
			return false
		end
	end
	local _, db = bachAn(x, z)
	if db < Weltkarte.BACH.breite / 2 + abstand then
		return false
	end
	local T = Weltkarte.Teich
	if (x - T.x) ^ 2 + (z - T.z) ^ 2 < (T.r + abstand) ^ 2 then
		return false
	end
	for _, zone in Weltkarte.Zonen do
		for _, f in zone.bauflaechen do
			if rechteckAbstand(x, z, f) < abstand then
				return false
			end
		end
	end
	return true
end

----------------------------------------------------------------------
-- Besondere Orte (für Karte, Schilder und Jobs)
----------------------------------------------------------------------

do
	local V = Weltkarte.Vulkan
	Weltkarte.Orte = {
		{ id = "Marktplatz", name = "Marktplatz", x = 0, z = 0, symbol = "⛲" },
		{ id = "Post", name = "Post", x = -60.1, z = -60.1, symbol = "📦" },
		{ id = "Werkstatt", name = "Wabbel-Werkstatt", x = -27, z = 90, symbol = "⚡" },
		{ id = "Autohaus", name = "Autohaus", x = -166.3, z = 96, symbol = "🚗" },
		{ id = "Leuchtturm", name = "Leuchtturm", x = 119, z = 206, symbol = "🗼" },
		{ id = "Hafen", name = "Hafen", x = 0, z = 300, symbol = "⚓" },
		{ id = "Fischmarkt", name = "Fischmarkt", x = -86, z = 186, symbol = "🐟" },
		{ id = "Wackelhausen", name = "Wackelhausen", x = 340, z = -570, symbol = "🏡" },
		{ id = "Vulkangipfel", name = "Puddingvulkan", x = V.x, z = V.z, symbol = "🌋" },
		{ id = "Baumhausdorf", name = "Baumhausdorf", x = -575, z = -665, symbol = "🌲" },
		{ id = "WabbelWerke", name = "Wabbel-Werke", x = 770, z = -95, symbol = "🏭" },
		{ id = "Beerenhof", name = "Beerenhof", x = -725, z = -95, symbol = "🍓" },
		-- Startplätze der Festland-Jobs (KistenJob.luau, BeerenJob.luau)
		{ id = "KistenSchicht", name = "Kisten-Schicht", x = 855.6, z = -72, symbol = "🚚" },
		{ id = "BeerenErnte", name = "Beeren-Ernte", x = -616, z = 16.8, symbol = "🧺" },
		{ id = "Perlenbucht", name = "Perlenbucht", x = -640, z = 268, symbol = "🎡" },
		{ id = "Muschelinsel", name = "Muschelinsel", x = 360, z = 560, symbol = "🐚" },
		{ id = "Palmeninsel", name = "Palmeninsel", x = -250, z = 640, symbol = "🌴" },
		{ id = "Schatzinsel", name = "Schatzinsel", x = 90, z = 790, symbol = "💎" },
	}
end

----------------------------------------------------------------------
-- Bereiche, in denen das Gelände-Modul arbeiten muss (achsparallele Rechtecke)
----------------------------------------------------------------------

do
	local bereiche = {}
	-- Festland samt Kanal (Kanal: Meeresboden zwischen Stadtinsel und Küste)
	table.insert(bereiche, { x0 = -1200, z0 = -1560, x1 = 1200, z1 = 520, name = "Festland" })
	for _, insel in Weltkarte.Inseln do
		local r = insel.r + 140
		table.insert(
			bereiche,
			{ x0 = insel.x - r, z0 = insel.z - r, x1 = insel.x + r, z1 = insel.z + r, name = insel.id }
		)
	end
	for i, insel in Weltkarte.Hintergrund do
		local r = insel.r + 200
		table.insert(
			bereiche,
			{ x0 = insel.x - r, z0 = insel.z - r, x1 = insel.x + r, z1 = insel.z + r, name = "Hintergrund" .. i }
		)
	end
	Weltkarte.GelaendeBereiche = bereiche
end

return Weltkarte
