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

-- Angelsteg hinter dem Fischmarkt (baut WorldBuilder.baueAngelsteg, benutzt FischJob.luau): ein Holzsteg
-- im Winkel grad (wie polar) vom Sand (r von) hinaus aufs Wasser, am Ende ein breiter Kopf (T-Form).
--   von, bis   Anfang und Ende des schmalen Stegs (Radius), breite = seine Breite
--   kopfVon/kopfBis/kopfBreite  der Kopf am Ende
--   oben       Oberkante der Bretter (wie die Stege im Stadthafen)
-- Die Badestelle (Weg zur Palmeninsel) liegt bei 113,5 Grad, der Steg weit genug daneben.
Weltkarte.Angelsteg = {
	grad = 119,
	von = 256,
	bis = 292,
	breite = 6,
	kopfVon = 292,
	kopfBis = 302,
	kopfBreite = 18,
	oben = 8.1,
}

-- Punkt am Angelsteg: r = Abstand zur Stadtmitte, quer = seitlich (positiv = gegen den Uhrzeigersinn,
-- also vom Hafen weg), y = Höhe
function Weltkarte.angelstegPunkt(r: number, quer: number, y: number): Vector3
	local w = math.rad(Weltkarte.Angelsteg.grad)
	local dx, dz = math.cos(w), math.sin(w)
	return Vector3.new(dx * r - dz * quer, y, dz * r + dx * quer)
end

-- Die 4 Angelplätze: stand = wo der Glibb steht (Oberkante Steg), wurf = wo der Schwimmer landet
-- (Wasserspiegel). Vorn zwei mit Blick aufs Meer, an den Kopf-Enden je einer mit Blick zur Seite.
function Weltkarte.angelplaetze(): { { stand: Vector3, wurf: Vector3 } }
	local A = Weltkarte.Angelsteg
	local P = Weltkarte.angelstegPunkt
	local rand = A.kopfBreite / 2 - 1
	local mitteKopf = (A.kopfVon + A.kopfBis) / 2
	return {
		{ stand = P(A.kopfBis - 1.2, -4.5, A.oben), wurf = P(A.kopfBis + 11, -6, Weltkarte.MEER) },
		{ stand = P(A.kopfBis - 1.2, 4.5, A.oben), wurf = P(A.kopfBis + 11, 6, Weltkarte.MEER) },
		{ stand = P(mitteKopf, -rand, A.oben), wurf = P(mitteKopf + 2, -rand - 11, Weltkarte.MEER) },
		{ stand = P(mitteKopf, rand, A.oben), wurf = P(mitteKopf + 2, rand + 11, Weltkarte.MEER) },
	}
end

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
	-- Rennbahn für Beschleunigungsrennen (Zonen/Rennstrecke.luau, Maße in Shared/Rennbahn.luau): vier gerade
	-- Bahnen von West nach Ost, Tribüne im Norden, Rückfahrt im Süden, Zufahrt von den Wabbel-Werken
	{
		id = "Rennbahn",
		name = "Rennbahn",
		art = "Rechteck",
		x0 = 560,
		z0 = -512,
		x1 = 952,
		z1 = -384,
		hoehe = 10,
		rand = 40,
		farbe = Color3.fromRGB(255, 196, 214),
		bauflaechen = { { x0 = 554, z0 = -518, x1 = 958, z1 = -380 } },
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
		-- Lichtung des Baumhausdorfs am Teich, dazu das Holzfäller-Lager (Zonen/Holzlager.luau)
		bauflaechen = {
			{ x0 = -640, z0 = -760, x1 = -500, z1 = -600 },
			{ x0 = -474, z0 = -636, x1 = -404, z1 = -562 }, -- Holzfäller-Lager: Fällgebiet, Hütte, Holzplatz
			{ x0 = -446, z0 = -562, x1 = -432, z1 = -548 }, -- Holzfäller-Lager: Zugang mit Tor
		},
	},
	-- Glibbwiese (Zonen/Glibbwiese.luau, Zuhause.luau): Siedlung mit 12 Grundstücken für die eigenen Häuser der
	-- Spieler, südlich der Waldstraße zwischen Wackelwald, Bach und Beerenhof. Straße "Wiesenweg" in der Mitte
	-- (x = -545). Der Bach fließt östlich vorbei (bei z -440 etwa x -440).
	{
		id = "Glibbwiese",
		name = "Glibbwiese",
		art = "Rechteck",
		x0 = -600,
		z0 = -440,
		x1 = -490,
		z1 = -290,
		hoehe = 9,
		rand = 50,
		farbe = Color3.fromRGB(196, 236, 180),
		bauflaechen = { { x0 = -602, z0 = -442, x1 = -488, z1 = -288 } },
	},
	-- Bergwerk am Südfuß des Puddingvulkans (Zonen/Bergwerk.luau): ebener Hof, dahinter die Felswand mit
	-- dem Mundloch. Steht vor dem Puddingvulkan, damit das Plateau vor dem Kegel greift.
	{
		id = "Bergwerk",
		name = "Bergwerk",
		art = "Rechteck",
		x0 = -22,
		z0 = -704,
		x1 = 22,
		z1 = -660,
		hoehe = 12,
		rand = 8, -- steile Felswand hinter dem Hof (wie ein Steinbruch), darin das Mundloch
		farbe = Color3.fromRGB(214, 188, 160),
		bauflaechen = {
			{ x0 = -26, z0 = -708, x1 = 26, z1 = -656 }, -- Hof mit Grubenhaus, Erzbunker und Mundloch
			{ x0 = -76, z0 = -674, x1 = -22, z1 = -666 }, -- Kiesweg (endet 8 Studs vor der Fahrbahnmitte)
			{ x0 = -14, z0 = -732, x1 = 14, z1 = -704 }, -- Hang über dem offenen Schnitt des Vorbaus
		},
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
knoten("RennbahnTor", 576, -384, 10)
knoten("Hoftor", -590, 0, 12)
knoten("HofNord", -720, -230, 12)
knoten("Bucht", -640, 240, 6)
knoten("Dorf", -560, -610, nil)
knoten("LindenKreuz", 280, -570, 14)
-- Glibbwiese: Abzweig von der Waldstraße, Einfahrt in die Siedlung, Ende des Wiesenwegs (Wendeplatz)
knoten("WiesenNord", -525, -579, nil) -- westlich der Bachbrücke der Waldstraße
knoten("WiesenTor", -545, -438, 9)
knoten("WiesenSued", -545, -296, 9)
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
		punkte = { "KreuzN", { -215, -486 }, { -305, -508 }, { -400, -522 }, { -490, -548 }, "WiesenNord", "Dorf" },
	},
	{
		id = "Werkstrasse",
		name = "Werkstraße",
		art = "Asphalt",
		breite = 18,
		punkte = { "KreuzO", { 530, -112 }, "Werkstor" },
	},
	{
		id = "Rennbahnstrasse",
		name = "Rennbahnstraße",
		art = "Asphalt",
		breite = 16,
		punkte = { "Werkstor", { 584, -170 }, { 578, -290 }, "RennbahnTor" },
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

	-- Glibbwiese: Zufahrt von der Waldstraße und der Wiesenweg zwischen den Grundstücken
	{
		id = "WiesenZufahrt",
		name = "Wiesenweg",
		art = "Asphalt",
		breite = 14,
		punkte = { "WiesenNord", { -540, -520 }, "WiesenTor" },
	},
	{
		id = "Wiesenweg",
		name = "Wiesenweg",
		art = "Asphalt",
		breite = 14,
		gehweg = true,
		gerade = true,
		punkte = { "WiesenTor", "WiesenSued" },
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
Weltkarte.BACH = {
	breite = 10, -- Wasserbreite
	ufer = 9, -- Uferböschung
	-- Wehr unterhalb des Teichs (Baumhausdorf): bis hier steht das Wasser mindestens auf stau (Runde 6)
	wehr = { x = -524, z = -610 },
	stau = 7, -- oberhalb des Wehrs (Teich und Bach im Dorf)
	stauUnten = 6, -- unterhalb des Wehrs bis dorthin, wo das Gelände abfällt (Runde 6, zweiter Anlauf)
	randOben = 0.3, -- so hoch liegt das Ufer direkt an der Wasserkante über dem Spiegel
}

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
	-- Runde 6: Am Baumhausdorf staut ein kleines Wehr unterhalb des Teichs (Weltkarte.BACH.wehr) den Bach auf
	-- BACH.stau. Sonst lag das Wasser dort 4 bis 5 Studs unter dem Ufer: Der Spiegel darf nur bergab gehen und
	-- blieb vom tiefsten Punkt weiter oben (3,8) an flach. Oberhalb des Wehrs steht das Wasser jetzt mindestens
	-- auf stau; wo das Ufer niedriger ist, schüttet das Gelände einen Uferdamm auf (Spiegel + 1,5). Unterhalb
	-- des Wehrs geht es wie vorher weiter (eine kleine Stufe am Wehr).
	do
		local B = Weltkarte.BACH
		local besterD, wehrI = math.huge, 0
		for i, p in fein do
			local d = (p[1] - B.wehr.x) ^ 2 + (p[2] - B.wehr.z) ^ 2
			if d < besterD then
				besterD, wehrI = d, i
			end
		end
		for i = 1, wehrI do
			werte[i] = math.max(werte[i], B.stau)
		end
		-- Unterhalb des Wehrs (durch den Hügel zur Waldstraße) lag das Wasser bis zu 8 unter dem Ufer: dort
		-- höchstens stauUnten und mindestens 1,2 unter dem Gelände, weiter nur bergab (bis es wieder tiefer liegt).
		local grenze = B.stauUnten
		for i = wehrI + 1, n do
			local p = fein[i]
			grenze = math.min(grenze, Weltkarte.hoeheBasis(p[1], p[2]) - 1.2)
			if grenze <= werte[i] then
				break
			end
			werte[i] = grenze
		end
		B.wehrIndex = wehrI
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
			h = spiegel - 4.5 + 3.5 * (db / halbW) ^ 2 -- 4,5 tief: Flaches Wasser war in Studio fast unsichtbar
		elseif db < halbW + 1.5 then
			-- Wasserkante: in 1,5 Studs vom Bett bis knapp über den Spiegel (Wasser steht bis an das Ufer)
			h = mische(spiegel - 1, spiegel + B.randOben, (db - halbW) / 1.5)
		elseif db < halbW + B.ufer then
			local oben = math.max(h, spiegel + 0.8)
			h = mische(spiegel + B.randOben, oben, glatt(0, B.ufer - 1.5, db - halbW - 1.5))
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
		elseif dt < T.r + 1.5 then
			-- Wasserkante wie am Bach: das Ufer liegt direkt am Wasser nur knapp darüber
			sohle = mische(T.spiegel - 1, T.spiegel + B.randOben, (dt - T.r) / 1.5)
		else
			sohle = mische(T.spiegel + B.randOben, math.max(h, T.spiegel + 0.8), glatt(0, 8.5, dt - T.r - 1.5))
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
	if spiegel and db <= Weltkarte.BACH.breite / 2 + 1.5 and h < spiegel then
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
		-- Post: Punkt vor dem Postschalter (dort startet der Bauch-Kurier), nicht die Gebäudemitte
		{ id = "Post", name = "Post", x = -49.9, z = -49.9, symbol = "📦", job = "Kurier" },
		{ id = "Werkstatt", name = "Wabbel-Werkstatt", x = -27, z = 90, symbol = "⚡" },
		{ id = "Autohaus", name = "Autohaus", x = -166.3, z = 96, symbol = "🚗" },
		{ id = "Leuchtturm", name = "Leuchtturm", x = 119, z = 206, symbol = "🗼" },
		{ id = "Hafen", name = "Hafen", x = 0, z = 300, symbol = "⚓" },
		-- Inselboot am Westende des Querstegs bei z 300 (Inselboot.luau), fährt zu den drei Inseln
		{ id = "Inselboot", name = "Inselboot", x = -27, z = 300, symbol = "⛵" },
		-- Fischmarkt: an der Theke beginnt das Angeln (FischJob.luau), geangelt wird am Angelsteg dahinter
		{ id = "Fischmarkt", name = "Fischmarkt", x = -86, z = 186, symbol = "🐟", job = "Fisch" },
		{ id = "Wackelhausen", name = "Wackelhausen", x = 340, z = -570, symbol = "🏡" },
		{ id = "Glibbwiese", name = "Glibbwiese", x = -545, z = -365, symbol = "🏠" },
		{ id = "Vulkangipfel", name = "Puddingvulkan", x = V.x, z = V.z, symbol = "🌋" },
		-- Gleitschirm-Start: Rampe an der Aussichtsplattform auf dem Kraterrand (Zonen/Puddingvulkan.luau rechnet
		-- die genaue Lage, das hier ist die Mitte der Rampe). Hingeführt wird wie zum Gipfel bis zum Parkplatz am
		-- Ende der Vulkanstraße, von dort geht es die Treppe hoch.
		{ id = "Gleitschirm", name = "Gleitschirm-Start", x = 76, z = -998, symbol = "🪂", navi = V.strassenEnde },
		{ id = "Baumhausdorf", name = "Baumhausdorf", x = -575, z = -665, symbol = "🌲" },
		{ id = "WabbelWerke", name = "Wabbel-Werke", x = 770, z = -95, symbol = "🏭" },
		{ id = "Beerenhof", name = "Beerenhof", x = -725, z = -95, symbol = "🍓" },
		-- Rennbahn: Mitte des Vorstart-Platzes, von dort geht es in die Startboxen
		{ id = "Rennbahn", name = "Rennbahn", x = 578, z = -440, symbol = "🏁" },
		-- Startplätze der Festland-Jobs (KistenJob.luau, BeerenJob.luau, ZeitungJob.luau, HolzJob.luau,
		-- BergbauJob.luau). job = Wert des Spieler-Attributs JobArt, solange dieser Job läuft (die Karte
		-- zeigt solche Orte als Job-Abzeichen).
		{ id = "KistenSchicht", name = "Kisten-Schicht", x = 855.6, z = -72, symbol = "🚚", job = "Kisten" },
		-- Gelee-Lieferjob (LieferJob.luau): Hof vor dem rosa Gelee-Express an Laderampe 2 (Tor 3)
		{ id = "GeleeExpress", name = "Gelee-Express", x = 837, z = -112, symbol = "🚐", job = "Liefer" },
		{ id = "BeerenErnte", name = "Beeren-Ernte", x = -616, z = 16.8, symbol = "🧺", job = "Beeren" },
		-- Zeitungsrunde: Punkt auf dem Kiosk-Vorplatz vor dem Zeitungsständer
		{ id = "Zeitungsrunde", name = "Zeitungsrunde", x = 378.8, z = -591, symbol = "📰", job = "Zeitung" },
		-- Holzfäller: auf dem Lagerplatz, 4,5 Studs vor dem Hackklotz (Richtung Weg)
		{ id = "HolzLager", name = "Holzfäller-Lager", x = -436, z = -611.5, symbol = "🪓", job = "Holz" },
		-- Bergwerk: auf dem Bergwerkshof, 5,2 Studs östlich vor dem Hackenbrett am Grubenhaus
		{ id = "Bergwerk", name = "Bergwerk", x = -5, z = -692, symbol = "⛏️", job = "Erz" },
		{ id = "Perlenbucht", name = "Perlenbucht", x = -640, z = 268, symbol = "🎡" },
		{ id = "Muschelinsel", name = "Muschelinsel", x = 360, z = 560, symbol = "🐚" },
		{ id = "Palmeninsel", name = "Palmeninsel", x = -250, z = 640, symbol = "🌴" },
		{ id = "Schatzinsel", name = "Schatzinsel", x = 90, z = 790, symbol = "💎" },
	}
end

----------------------------------------------------------------------
-- Gehwege für die Navigation (nur für Wegfinder und Navi, keine Instanzen, nicht auf der Karte)
----------------------------------------------------------------------
-- Die Straßen oben enden an den Toren der Zonen, am Hafenplatz und an den Stadtstraßen. Dahinter
-- liegen echte begehbare Flächen, die die Zonen und WorldBuilder selbst bauen: die Werkstraße im
-- Hof der Wabbel-Werke, Hofweg, Hofplatz und Feldweg auf dem Beerenhof, die Holzstege im
-- Stadthafen, der Pflasterring am Marktplatz, die Wege zu Post, Werkstatt, Autohaus, Fischmarkt
-- und Leuchtturm, der Scheibenweg ins Baumhausdorf. Ohne diese Linien zeigt die Navigation die
-- letzten Meter schnurgerade durch Gebäude, Zäune oder übers Wasser unter dem Steg.
-- Der Wegfinder behandelt jeden Weg wie eine Straße.
--
-- Jeder Weg:
--   id, name
--   breite  so breit ist die begehbare Fläche (für naechsterWeg: wer darauf steht, ist "auf dem Weg")
--   fang    (wahlweise) Start und Ziel bis zu diesem Abstand vom Weg gehören zu diesem Weg: Die Route
--           beginnt bzw. endet dann über diesen Weg und nicht quer durch die Umgebung (Beispiel: die
--           Theke vor dem Weg, der Tisch am Ende des Förderbands). Ohne Angabe: breite / 2.
--   flaeche (wahlweise) Rechteck { x0, z0, x1, z1 }: Start und Ziel darin gehören zu diesem Weg
--           (eingezäuntes Werksgelände, eingezäuntes Beerenfeld).
--   verbindung = true (wahlweise): Der Weg verbindet nur zwei andere im Netz. Start und Ziel gehören nie zu
--           ihm (Wegfinder, Netz:eigenerWeg), sondern zum Weg daneben (Beispiel: der Durchbruch zwischen
--           Vorhalle und Glitzerdom). Zwischen den Wegen an seinen beiden Enden gilt auch die Gerade, wenn sie
--           frei und kurz ist (Wegfinder, VerbindungDirekt).
--   anschluss = false (wahlweise): Von außerhalb (nicht auf dem Weg, nicht im Fang oder Rechteck)
--           darf niemand querfeldein an diesen Weg anschließen. Für Stege hoch über dem Wasser, Wege
--           hinter Zäunen und Wege, die vor einer Tür enden (sonst ginge es durch die Wand).
--   gerade = true (wahlweise): Die Fläche endet gerade abgeschnitten am ersten und letzten Punkt
--           (wie ein Steg aus Brettern), nicht rund. Sonst zählt naechsterWeg noch breite / 2 hinter
--           dem Ende als Weg, und ein Punkt im Wasser hinter dem Stegende gälte als trockener Steg.
--   ueberstand (wahlweise, nur mit gerade): So viele Studs reicht die Fläche über den letzten Punkt
--           hinaus, ohne dass der Weg dort weitergeht (Anleger: Die Planken gehen bis hinter den
--           Fährschalter, die Route endet davor).
--   punkte  Liste von Vector3. y ist die Oberkante der Fläche, wie sie gebaut ist (Hof, Steg,
--           Treppenstufe, Pflaster); zwischen zwei Punkten verläuft die Höhe gleichmäßig.
--   unterTage = true (wahlweise): Der Weg liegt im Berg (Bergwerk). Mit bekannter Höhe gilt er nur
--           im Berg (Weltkarte.imBerg) und dort, wo er offen liegt (Hof, Kiesweg), nicht für wen auf
--           dem Hang darüber und nicht im Fels neben dem Stollen (Weltkarte.wegGilt; naechsterWeg,
--           Navi und Wegfinder fragen dafür die Höhe mit).
-- Nachgeprüft im Gesamtsim mit der gebauten Welt (S/navi/wege/pruef.luau): alle 2 Studs steht nichts
-- in einer 2 x 4 x 2 großen Kiste auf dem Punkt, und der Boden darunter liegt höchstens 1 Stud von y.
do
	-- Punkt in der Stadt: Winkel (Grad, wie polar) und Abstand zur Mitte
	local function stadtPunkt(grad: number, r: number, y: number): Vector3
		local x, z = polar(grad, r)
		return Vector3.new(x, y, z)
	end
	local function winkelVon(x: number, z: number): number
		return math.deg(math.atan2(z, x))
	end
	-- Linie über das Gelände von a nach b (x, z): alle 4 Studs ein Punkt, y = Boden + ueber
	local function amBoden(ax: number, az: number, bx: number, bz: number, ueber: number): { Vector3 }
		local laenge = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
		local n = math.max(1, math.ceil(laenge / 4))
		local liste = {}
		for k = 0, n do
			local x, z = ax + (bx - ax) * k / n, az + (bz - az) * k / n
			table.insert(liste, Vector3.new(x, Weltkarte.hoehe(x, z) + ueber, z))
		end
		return liste
	end
	local function verbinde(...): { Vector3 }
		local alle = {}
		for _, teil in { ... } do
			for _, p in teil do
				local letzter = alle[#alle]
				if not letzter or (letzter - p).Magnitude > 0.01 then
					table.insert(alle, p)
				end
			end
		end
		return alle
	end

	-- Wabbel-Werke (WabbelWerke.luau): Werkstraße x 600..905, z -109..-91. Rampe x 600..624
	-- (11 -> 11,35), dann Hof-Oberkante 11,35. Förderband-Ende mit Kistenausgabe bei (855,6, -72),
	-- Laderampe 2 (x 828..864, z -137..-130, Oberkante 14,6) mit vier Stufen am Ostende.
	local HOF = 11.35
	local STUFE = (14.6 - HOF) / 4
	-- Beerenhof (Beerenhof.luau): Torplatz am Hoftor (Oberkante 11,95), Hofweg x -704..-592 und
	-- z -7..7 (12,3), Hofplatz x -800..-700, z -58..12 (12,28), Feldweg x -725..-715 bis z -232
	-- (12,26). Hofladen mit Theke bei (-616, 16,8), davor Wiese (12). Beerenfelder mit Ackerboden
	-- (12,2): Erdbeeren x -704..-618, z -214..-132 und Heidelbeeren x -800..-738, z -214..-146 mit
	-- Zäunen zum Feldweg und nach Süden (nach Norden offen), Himbeeren x -850..-772, z 18..36.
	local ACKER = 12.2
	-- Stadt (WorldBuilder.luau): Pflasterring des Marktplatzes (Oberkante 8,83), Stadtstraßen 8,76,
	-- Ring 8,7, Gehwege am Ring 8,95 (r 161 .. 162,8), Vorplätze und Zufahrten 8,38 .. 8,87.
	local RING, GEHWEG, PLATZ = 8.7, 8.95, 8.83
	-- Stadthafen (WorldBuilder.luau, LobbyBau.luau): Hafenplatz z 236..258 (8,45), Hauptsteg
	-- x -8..8 bis z 345, Querstege bei z 300 und z 338 (8,1), Rückfahrt-Anleger x 22..36.
	local STEG = 8.1

	-- Wege ins Haus: vom Ring über den Gehweg zum Vorplatz (Winkel, Ende, Höhe des Vorplatzes)
	local function vomRing(grad: number, rEnde: number, yVorplatz: number): { Vector3 }
		return {
			stadtPunkt(grad, 150, RING),
			stadtPunkt(grad, 160.5, RING),
			stadtPunkt(grad, 161.3, GEHWEG),
			stadtPunkt(grad, 162.6, GEHWEG),
			stadtPunkt(grad, 163.4, yVorplatz),
			stadtPunkt(grad, rEnde, yVorplatz),
		}
	end
	-- Pflasterring um den Brunnen. Bei 45, 135, 225 und 315 Grad stehen am Platzrand (r 30,5)
	-- Laternen: dort kein Eckpunkt, sonst führen Querfeldein-Anschlüsse genau an ihnen vorbei.
	local ringPunkte = {}
	for i = 0, 24 do
		if i % 6 ~= 3 then
			table.insert(ringPunkte, stadtPunkt(i * 15, 26.5, PLATZ))
		end
	end
	local LEUCHTTURM = winkelVon(119, 206)
	local FISCHMARKT = winkelVon(-86, 186)
	-- Punkt am Fischmarkt (WorldBuilder.baueFischmarkt: Mitte (-86, 186), Front zur Stadtmitte) in dessen
	-- eigenen Maßen: seitlich (nach Osten positiv) und tiefe (nach außen positiv, Front bei -8).
	-- Laternen an den vorderen Ecken (±12,4, -9,4), Fässer und Kisten an den Seiten (±14,6).
	local function marktPunkt(seitlich: number, tiefe: number, y: number): Vector3
		local l = math.sqrt(86 * 86 + 186 * 186)
		local ax, az = 86 / l, -186 / l -- Blick zur Stadtmitte
		return Vector3.new(-86 - az * seitlich - ax * tiefe, y, 186 + ax * seitlich - az * tiefe)
	end
	-- Baumhausdorf (Wackelwald.luau): Weg aus Holzscheiben vom Knoten Dorf Richtung Lagerfeuer
	-- (-600, -672), endet 8 Studs davor. Torbogen am Anfang, Laternen 3,2 Studs neben der Mitte.
	local dorf = Weltkarte.Knoten.Dorf
	local fx, fz = -600, -672
	local dl = math.sqrt((fx - dorf.x) ^ 2 + (fz - dorf.z) ^ 2)
	local dorfEndeX, dorfEndeZ = fx - (fx - dorf.x) / dl * 8, fz - (fz - dorf.z) / dl * 8
	local feuerRunde = {}
	for i = 0, 24 do
		local w = math.rad(i * 15)
		local x, z = fx + math.cos(w) * 9.5, fz + math.sin(w) * 9.5
		table.insert(feuerRunde, Vector3.new(x, Weltkarte.hoehe(x, z) + 0.12, z))
	end
	Weltkarte.Wege = {
		-- Kiosk-Vorplatz (ZeitungJob.luau): vom Zeitungsständer auf den Gehweg, damit die Navi-Linie
		-- zu den Briefkästen nicht quer über Kiosk und Spielplatz zeigt
		{
			id = "Kioskvorplatz",
			name = "Vorplatz am Kiosk",
			breite = 4,
			anschluss = false,
			punkte = { Vector3.new(378.8, 14.35, -591), Vector3.new(377.9, 14.35, -582) },
		},
		-- Wabbel-Werke
		{
			id = "Werkhof",
			name = "Werkstraße der Wabbel-Werke",
			breite = 18,
			-- innerhalb des Zauns (Tor nur im Westen bei z -114 .. -86)
			flaeche = { x0 = 606, z0 = -244, x1 = 934, z1 = 54 },
			anschluss = false,
			punkte = { Vector3.new(600, 11, -100), Vector3.new(624, HOF, -100), Vector3.new(900, HOF, -100) },
		},
		{
			id = "Bandende",
			name = "Weg zur Kistenausgabe am Förderband",
			breite = 4,
			fang = 8,
			anschluss = false,
			punkte = { Vector3.new(855, HOF, -100), Vector3.new(855, HOF, -77) },
		},
		{
			id = "Laderampe",
			name = "Treppe auf Laderampe 2",
			breite = 4,
			fang = 4,
			anschluss = false,
			punkte = {
				Vector3.new(871.5, HOF, -100),
				Vector3.new(871.5, HOF, -132.2),
				Vector3.new(870.2, HOF, -132.2),
				Vector3.new(868.9, HOF + STUFE, -132.2),
				Vector3.new(867.5, HOF + 2 * STUFE, -132.2),
				Vector3.new(866.1, HOF + 3 * STUFE, -132.2),
				Vector3.new(864.7, 14.6, -132.2),
				Vector3.new(848, 14.6, -132.4),
			},
		},
		-- Beerenhof
		{
			id = "Hofweg",
			name = "Hofweg und Feldweg des Beerenhofs",
			breite = 10,
			punkte = {
				Vector3.new(-590, 12, 0),
				Vector3.new(-604, 12.3, 0),
				Vector3.new(-708, 12.3, 0),
				Vector3.new(-720, 12.28, -12),
				Vector3.new(-720, 12.28, -58),
				Vector3.new(-720, 12.26, -230),
			},
		},
		{
			id = "Hofladen",
			name = "Weg zur Theke des Hofladens",
			breite = 4,
			fang = 6,
			anschluss = false,
			punkte = { Vector3.new(-616, 12.3, 0), Vector3.new(-616, 12.3, 7), Vector3.new(-616, 12, 12.5) },
		},
		{
			id = "Erdbeerfeld",
			name = "Weg ins Erdbeerfeld",
			breite = 4,
			-- Zäune im Westen, Osten und Süden: hinein nur von Norden
			flaeche = { x0 = -706, z0 = -214, x1 = -616, z1 = -130 },
			anschluss = false,
			punkte = { Vector3.new(-720, 12.26, -220), Vector3.new(-661, 12, -220), Vector3.new(-661, ACKER, -136) },
		},
		{
			id = "Heidelbeerfeld",
			name = "Weg ins Heidelbeerfeld",
			breite = 4,
			-- Zäune im Osten und Süden, nach Westen und Norden offen
			flaeche = { x0 = -800, z0 = -214, x1 = -736, z1 = -144 },
			punkte = { Vector3.new(-720, 12.26, -220), Vector3.new(-769, 12, -220), Vector3.new(-769, ACKER, -150) },
		},
		{
			id = "Himbeerfeld",
			name = "Weg am Himbeerfeld",
			breite = 4,
			fang = 24,
			punkte = {
				Vector3.new(-700, 12.3, 0),
				Vector3.new(-716, 12.28, 10),
				Vector3.new(-770, 12, 14),
				Vector3.new(-846, 12, 14),
			},
		},
		-- Stadt
		{
			id = "Marktplatz",
			name = "Pflasterring am Marktplatz",
			breite = 4,
			fang = 27,
			punkte = ringPunkte,
		},
		{
			id = "Postweg",
			name = "Postweg vom Marktplatz zum Postschalter",
			breite = 5,
			fang = 5,
			anschluss = false,
			-- vom Ring bei 210 Grad schräg auf den Postweg: bei 225 Grad steht am Platzrand eine Laterne.
			-- Der Knick liegt bei r 37, damit er mehr als 9 Studs vom Ringknoten bei 225 Grad entfernt ist
			-- (sonst entsteht eine Nah-Kante, die doch an der Laterne vorbeiführt).
			punkte = {
				stadtPunkt(210, 26.5, PLATZ),
				stadtPunkt(225, 37, 8.46),
				stadtPunkt(225, 62.6, 8.46),
				stadtPunkt(225, 63.4, 8.5),
				stadtPunkt(225, 67, 8.5),
			},
		},
		{
			id = "Werkstattweg",
			name = "Weg von der Hafenstraße zur Wabbel-Werkstatt",
			breite = 4,
			fang = 4,
			anschluss = false,
			punkte = {
				Vector3.new(0, 8.76, 90),
				Vector3.new(-8.6, 8.76, 90),
				Vector3.new(-9.4, 9.01, 90),
				Vector3.new(-11.8, 9.01, 90),
				Vector3.new(-12.6, 8.87, 90),
				Vector3.new(-14.6, 8.87, 90),
			},
		},
		{
			id = "Autohausweg",
			name = "Zufahrt zum Autohaus",
			breite = 6,
			anschluss = false,
			punkte = vomRing(150, 179, 8.38),
		},
		{
			id = "Fischmarktweg",
			name = "Marktweg zum Fischmarkt",
			breite = 4,
			anschluss = false,
			punkte = vomRing(FISCHMARKT, 194, 8.38),
		},
		-- Vom Ende des Marktwegs westlich um den Fischmarkt herum (zwischen Laterne und Fässern und
		-- dem Gebüsch weiter westlich hindurch) und über den Strand bis ans Wasser. Hier gehen die
		-- Routen zur Palmeninsel ins Wasser, statt querfeldein durch den Markt (Laterne, Kiste, Fass).
		-- Der Strand fällt in zwei Stufen ab (r 262: 8 -> 5,5, r 274: 5,5 -> 3), das Wasser beginnt
		-- bei r 285. Anschließen darf man nur am letzten Stück am Wasser (Badestelle): Sonst wäre ein
		-- Anschluss weiter oben (quer über den Strand oder durch den Markt) fast gleich teuer, und
		-- welcher gewinnt, hinge an den Wasserproben.
		{
			id = "Fischmarktstrand",
			name = "Strand hinter dem Fischmarkt",
			breite = 4,
			anschluss = false,
			punkte = {
				stadtPunkt(FISCHMARKT, 194, 8.38),
				marktPunkt(-19, -13, Weltkarte.STADT.boden),
				marktPunkt(-19, 9, Weltkarte.STADT.boden),
				stadtPunkt(114, 261.8, Weltkarte.STADT.boden),
				stadtPunkt(114, 262.2, 5.5),
				stadtPunkt(113.5, 273.8, 5.5),
				stadtPunkt(113.5, 274.2, 3),
			},
		},
		{
			id = "Badestelle",
			name = "Badestelle hinter dem Fischmarkt",
			breite = 4,
			punkte = { stadtPunkt(113.5, 274.2, 3), stadtPunkt(113, 283, 3) },
		},
		-- Vom Strandweg hinter dem Fischmarkt (bei 114 Grad, r 261,8) über den Sand zum Angelsteg und hinaus
		-- bis an den Kopf. Der Steg liegt hoch über dem Wasser: kein Anschluss von außen.
		{
			id = "Angelsteg",
			name = "Angelsteg hinter dem Fischmarkt",
			breite = 4,
			anschluss = false,
			punkte = {
				stadtPunkt(114, 261.8, Weltkarte.STADT.boden),
				stadtPunkt(Weltkarte.Angelsteg.grad, 259, Weltkarte.STADT.boden),
				Weltkarte.angelstegPunkt(262, 0, Weltkarte.Angelsteg.oben),
				Weltkarte.angelstegPunkt(Weltkarte.Angelsteg.kopfBis - 2, 0, Weltkarte.Angelsteg.oben),
			},
		},
		{
			id = "Leuchtturmweg",
			name = "Wiese vom Ring zum Leuchtturm",
			breite = 4,
			anschluss = false,
			punkte = verbinde(
				{ stadtPunkt(LEUCHTTURM, 150, RING), stadtPunkt(LEUCHTTURM, 160.5, RING) },
				{ stadtPunkt(LEUCHTTURM, 161.3, GEHWEG), stadtPunkt(LEUCHTTURM, 162.6, GEHWEG) },
				{ stadtPunkt(LEUCHTTURM, 163.4, Weltkarte.STADT.boden) },
				{ stadtPunkt(LEUCHTTURM, 222, Weltkarte.STADT.boden) }
			),
		},
		-- Perlenbucht (Zonen/Perlenbucht.luau): vom Straßenende "Bucht" (-640, 240, Fahrbahn 6) über den
		-- Strandparkplatz (5,98), die Treppe x -676..-664 hinunter (6 Stufen bis z 262) und auf der
		-- Holzpromenade (3) zum Ort. So nimmt die Route die Treppe statt der Böschung neben dem Parkplatz.
		{
			id = "Buchttreppe",
			name = "Treppe vom Strandparkplatz zur Promenade",
			breite = 4,
			punkte = {
				Vector3.new(-640, 6, 240),
				Vector3.new(-670, 5.98, 245),
				Vector3.new(-670, 5.98, 250),
				Vector3.new(-670, 3, 262),
				Vector3.new(-670, 3, 267),
				Vector3.new(-640, 3, 267),
			},
		},
		-- Stadthafen
		{
			id = "Hafensteg",
			name = "Hauptsteg im Stadthafen",
			breite = 16,
			anschluss = false,
			gerade = true,
			punkte = {
				Vector3.new(0, 8.45, 245),
				Vector3.new(0, 8.45, 257),
				Vector3.new(0, STEG, 259),
				Vector3.new(0, STEG, 345),
			},
		},
		{
			id = "Quersteg300",
			name = "Quersteg bei z 300",
			breite = 10,
			anschluss = false,
			gerade = true,
			punkte = { Vector3.new(-32, STEG, 300), Vector3.new(32, STEG, 300) },
		},
		-- Der Rückfahrt-Anleger (LobbyBau.rueckfahrt) verlängert den Quersteg nach Osten bis x 36,1; ab
		-- etwa x 33 steht darauf der Fährschalter, darum endet der Weg bei x 32. Die Planken daneben
		-- (dort stellen sich die Kinder an den Schalter) sind trotzdem Steg: ueberstand für die
		-- Fläche, flaeche, damit Start und Ziel dort zu diesem Weg gehören. Nach Westen (bis x -36)
		-- baut LobbyBau ihn nur, wenn der Platz im Osten belegt ist; das kommt in der heutigen Welt
		-- nicht vor, darum endet der Weg im Westen am gebauten Quersteg (x -22).
		{
			id = "Quersteg338",
			name = "Quersteg bei z 338 mit Fähranleger",
			breite = 10,
			anschluss = false,
			gerade = true,
			ueberstand = 4.1,
			flaeche = { x0 = 32, z0 = 333, x1 = 36.1, z1 = 343 },
			punkte = { Vector3.new(-22, STEG, 338), Vector3.new(32, STEG, 338) },
		},
		-- Wackelwald
		{
			id = "Dorfweg",
			name = "Scheibenweg ins Baumhausdorf",
			breite = 3,
			fang = 6,
			punkte = amBoden(dorf.x, dorf.z, dorfEndeX, dorfEndeZ, 0.12),
		},
		{
			id = "Feuerrunde",
			name = "Runde um das Lagerfeuer",
			breite = 3,
			-- Feuerschutz (unsichtbar, r 3,6) und Sitzstämme (bis r 7,2) liegen innen: so führen die
			-- Wege zu den Baumhäusern um die Feuerstelle herum statt hindurch
			punkte = feuerRunde,
		},
		{
			id = "Moosnestpfad",
			name = "Pfad vom Lagerfeuer zum Moosnest",
			breite = 3,
			fang = 10,
			-- zwischen Buchenhaus und Teichblick hindurch (deren Leitern zeigen zum Feuer), dann
			-- östlich am Eichenhaus vorbei bis vor den Briefkasten am Moosnest
			punkte = verbinde(
				amBoden(fx + math.cos(math.rad(240)) * 9.5, fz + math.sin(math.rad(240)) * 9.5, -609, -700, 0.12),
				amBoden(-609, -700, -600, -725, 0.12),
				amBoden(-600, -725, -579, -744, 0.12)
			),
		},
		-- Bergwerk (Zonen/Bergwerk.luau): vom Knoten VulkanFuss über den Kiesweg (Höhen = Kies-Platten) und den
		-- Hof (Gelände 12) um Erzbunker und Laterne herum ins Mundloch, im Vorbau westlich an der Lore vorbei,
		-- dann auf den Bohlen (Oberkante 12,25) bis zur Kreuzung. breite 20: Jeder Punkt im Vorbau (auch die
		-- Rutsche bei x 3,3) und im Stollen bekommt die Bohlen-Höhe und nicht den Hang darüber.
		{
			id = "Bergwerkweg",
			name = "Weg ins Bergwerk",
			breite = 20,
			fang = 8,
			unterTage = true,
			punkte = {
				Vector3.new(-84, 8.52, -670),
				Vector3.new(-76, 8.8, -670),
				Vector3.new(-62, 9.5, -670),
				Vector3.new(-48, 9.8, -670),
				Vector3.new(-34, 10.2, -670),
				Vector3.new(-22, 12, -670),
				Vector3.new(-7, 12, -680),
				Vector3.new(-6, 12, -702),
				Vector3.new(-5.5, 12.25, -706),
				Vector3.new(-5.5, 12.25, -722),
				Vector3.new(0, 12.25, -730),
				Vector3.new(0, 12.25, -752),
			},
		},
		-- Erzgang quer zum Hauptstollen; die Fläche reicht 3 Studs über das Ostende (Ader E11 an der Stirnwand)
		{
			id = "Erzgang",
			name = "Erzgang im Bergwerk",
			breite = 12,
			anschluss = false,
			gerade = true,
			ueberstand = 3,
			unterTage = true,
			punkte = { Vector3.new(-46, 12.25, -752), Vector3.new(38.9, 12.25, -752) },
		},
		-- Nordstollen von der Kreuzung bis an die Tiefe Kammer, dann quer durch die Kammer (zwischen den Adern
		-- an der Südwand und den Stützen). Start und Ziel in der ganzen Kammer gehören zum Kammer-Weg (flaeche).
		{
			id = "Nordstollen",
			name = "Nordstollen im Bergwerk",
			breite = 10,
			anschluss = false,
			gerade = true,
			unterTage = true,
			punkte = { Vector3.new(0, 12.25, -752), Vector3.new(0, 12.25, -760), Vector3.new(0, 2.25, -821) },
		},
		{
			id = "TiefeKammer",
			name = "Tiefe Kammer im Bergwerk",
			breite = 12,
			anschluss = false,
			gerade = true,
			ueberstand = 3,
			unterTage = true,
			flaeche = { x0 = -6, z0 = -848, x1 = 42, z1 = -820 },
			punkte = { Vector3.new(0, 2.25, -821), Vector3.new(0, 2.25, -827), Vector3.new(38, 2.25, -827) },
		},
		-- Kristallhöhle am Westende (die alte Halle, jetzt die Vorhalle): Start und Ziel in der Halle gehören zu
		-- diesem Weg (die Fläche reicht 3 Studs über das Ende hinaus). Am Knoten (-60, -750) beginnt der
		-- schmale Durchbruch-Weg, an dessen Ende (-60, -762) der Weg in den Glitzerdom.
		{
			id = "Kristallhoehle",
			name = "Kristallhöhle im Bergwerk",
			breite = 16,
			anschluss = false,
			gerade = true,
			ueberstand = 3,
			unterTage = true,
			flaeche = { x0 = -74, z0 = -758, x1 = -46, z1 = -742 },
			punkte = { Vector3.new(-46, 12.25, -750), Vector3.new(-60, 12.25, -750), Vector3.new(-70.9, 12.25, -750) },
		},
		-- Durchbruch: vom Knoten mitten in der Vorhalle über die Schwelle zwischen den Pfosten (z -757,8 bis
		-- -760,6) bis in den Gang dahinter. Nur Verbindung (verbindung): Punkte in der Vorhalle bleiben beim
		-- Vorhalle-Weg, auch auf der Achse x = -60 (sonst gingen kurze Routen von dort erst zum Knoten
		-- (-60, -750), bis +12 Studs). Mit der Breite des Dom-Wegs gehörte ein Streifen von 10 Studs mitten durch
		-- die Vorhalle zum Glitzerdom. Das Ende (-60, -762) liegt 1,4 hinter der Schwelle: Die Fläche des
		-- Glitzerdom-Wegs (5 um seinen Anfang) nimmt der Vorhalle so nur noch die Schwelle selbst (z -758 bis -760),
		-- nicht die Reihe davor. Endete er bei -760, ging eine kurze Route von z -757 erst über die Schwelle zurück
		-- (bis +16 Studs). Von der Schwelle in die Vorhalle gilt die freie Gerade, und der Wegfinder schließt sie
		-- auch an Knoten des Vorhalle-Wegs an (Netz.verbunden). Das Ende liegt weiter als EndeFang (16) vom Anfang
		-- des Erzgang-Wegs (-46, -752), 17,2: Bei (-60, -758) bekam es eine schräge Kante dorthin, knapp am Pfosten
		-- vorbei.
		{
			id = "Durchbruch",
			name = "Durchbruch zum Glitzerdom",
			breite = 2,
			anschluss = false,
			verbindung = true,
			unterTage = true,
			punkte = { Vector3.new(-60, 12.25, -750), Vector3.new(-60, 12.25, -762) },
		},
		-- Glitzerdom: vom Ende des Durchbruchs durch die S-Kurve und die Engstelle in die Dom-Mitte. Start und
		-- Ziel in der ganzen Höhle gehören zu diesem Weg (flaeche: Dom mit allen Nischen, fang: die S-Kurve bis
		-- an die Wände). Der Wegfinder führt dort nie durch die Felswand.
		{
			id = "Glitzerdom",
			name = "Kristallhöhle (Glitzerdom)",
			breite = 10,
			fang = 7,
			anschluss = false,
			unterTage = true,
			flaeche = { x0 = -104, z0 = -852, x1 = -16, z1 = -786 },
			punkte = {
				Vector3.new(-60, 12.25, -762),
				Vector3.new(-73, 12.25, -769),
				Vector3.new(-73, 12.25, -776),
				Vector3.new(-64, 12.25, -785),
				Vector3.new(-58, 12.25, -790),
				Vector3.new(-60, 12.25, -800),
				Vector3.new(-60, 12.25, -810),
			},
		},
		-- Rennbahn: Wiesenpfad vom Ende des Ahornwegs (Wackelhausen) auf den Vorstart-Platz, damit der Weg
		-- von Wackelhausen nicht quer durch die Gärten führt (kein gebauter Weg, nur Wiese)
		{
			id = "Rennbahnpfad",
			name = "Pfad zur Rennbahn",
			breite = 4,
			punkte = verbinde(amBoden(526, -570, 548, -520, 0), amBoden(548, -520, 570, -470, 0)),
		},
		-- Holzfäller-Lager (Zonen/Holzlager.luau): von der Mitte der Waldstraße (Fahrbahn-Oberkante
		-- gemessen 10,748 … 10,77) durch das Tor bis auf den Lagerplatz (endet 11,5 Studs neben dem Hackklotz)
		{
			id = "Holzweg",
			name = "Weg ins Holzfäller-Lager",
			breite = 4,
			fang = 8,
			punkte = verbinde({ Vector3.new(-439.5, 10.75, -531) }, amBoden(-439.5, -540, -440, -604, 0)),
		},
	}

	-- Eigene Navi-Ziele (Feld `navi`, liest Navi.luau): vor der Tür statt in der Gebäudemitte
	local naviPunkt = {
		-- Brunnen, Bänke und Beete stehen in der Platzmitte: Ziel ist der Pflasterring an der Hafenstraße
		Marktplatz = { x = 0, z = 26.5 },
		Werkstatt = { x = -14.6, z = 90 },
		Autohaus = { x = (stadtPunkt(150, 179, 0)).X, z = (stadtPunkt(150, 179, 0)).Z },
		Fischmarkt = { x = (stadtPunkt(FISCHMARKT, 194, 0)).X, z = (stadtPunkt(FISCHMARKT, 194, 0)).Z },
		Leuchtturm = { x = (stadtPunkt(LEUCHTTURM, 222, 0)).X, z = (stadtPunkt(LEUCHTTURM, 222, 0)).Z },
		-- Das Baumhausdorf steht in Orte mitten im Teich: Ziel ist das Ende des Scheibenwegs
		Baumhausdorf = { x = dorfEndeX, z = dorfEndeZ },
		-- Die Mitte der Palmeninsel liegt an der Rückwand der Strandbar, und vor der Bar stehen Palmen:
		-- Ziel ist der Nordstrand (zur Stadt hin), etwa 20 Studs hinter der Wasserlinie
		Palmeninsel = { x = -249, z = 605 },
	}
	for _, ort in Weltkarte.Orte do
		if naviPunkt[ort.id] and ort.navi == nil then
			ort.navi = naviPunkt[ort.id]
		end
	end

	-- Für schnelle Abfragen: Rechteck um jeden Weg (mit dem größeren von halber Breite und Fang als Rand)
	for _, weg in Weltkarte.Wege do
		local x0, z0, x1, z1 = math.huge, math.huge, -math.huge, -math.huge
		for _, p in weg.punkte do
			x0, z0 = math.min(x0, p.X), math.min(z0, p.Z)
			x1, z1 = math.max(x1, p.X), math.max(z1, p.Z)
		end
		local rand = math.max(weg.breite / 2, weg.fang or 0, weg.ueberstand or 0)
		weg.huelle = { x0 = x0 - rand, z0 = z0 - rand, x1 = x1 + rand, z1 = z1 + rand }
	end
end

-- Liegt der Punkt (x, y, z) im Berg, also im Grundriss eines Hohlraums (Weltkarte.Hohlraeume) unter
-- dessen Oberkante y1? Liefert den Hohlraum oder nil. Die einzige Stelle mit dieser Grenze; y darf
-- der Boden, die Füße oder die Körpermitte sein, das ergibt dasselbe: Im Berg kommt niemand bis y1
-- (Decke 24, in der Kristallhöhle 29,8; die Körpermitte springend höchstens etwa 27,5), und der Hang
-- über Hauptstollen, Erzgang und Kristallhöhle liegt höher (Gelände 34,8 bis 57,2 über y1 28 und 32).
-- Der Vorbau ist bis y1 40 offen: Wer auf seinem Dach steht, gehört auch zum Vorbau (Weltkarte.hoehe
-- meldet dort den weggeschnittenen Hang, 12 bis 35, auch das ist im Vorbau).
-- Hinter der Kristallhöhle: Durchgang y1 32 (Hang darüber mindestens 55,6), Glitzerdom y1 60 (Hang mindestens
-- 67,3). Auch dort zählt nur der Grundriss der Kiste, nicht die Form.
function Weltkarte.imBerg(x: number, y: number, z: number): { [string]: any }?
	for _, k in Weltkarte.Hohlraeume do
		if x >= k.x0 and x < k.x1 and z >= k.z0 and z < k.z1 then
			return if y < k.y1 then k else nil
		end
	end
	return nil
end

-- Außerhalb der Hohlräume liegt ein Weg unter Tage offen (Hof, Kiesweg, vor dem Mundloch), wenn das
-- Gelände höchstens so viel über seiner Fläche liegt. Höher liegt Fels darauf (der Bergwerkweg ist 20
-- breit, der Vorbau 24, der Hauptstollen nur 16) oder die Böschung neben dem Vorbau: gemessen auf Hof und
-- Kiesweg höchstens 2,4, an der Böschung bis 8, im Fels darüber bis 46.
local UNTER_TAGE_OFFEN = 3

-- Gilt der Weg weg (Fläche an dieser Stelle wegY hoch) an (x, z) für wen in der Höhe hoehe? Wege über
-- Tage gelten immer, ebenso jeder Weg ohne hoehe (unbekannt: nur x und z zählen). Ein Weg unter Tage
-- gilt im Grundriss eines Hohlraums nur im Berg (Weltkarte.imBerg, nicht auf dem Hang darüber),
-- außerhalb nur, wo er offen liegt (UNTER_TAGE_OFFEN). hoehe = -math.huge fragt "unten im Berg",
-- math.huge "über Tage".
function Weltkarte.wegGilt(weg: { [string]: any }, wegY: number, x: number, z: number, hoehe: number?): boolean
	if weg.unterTage ~= true or type(hoehe) ~= "number" then
		return true
	end
	for _, k in Weltkarte.Hohlraeume do
		if x >= k.x0 and x < k.x1 and z >= k.z0 and z < k.z1 then
			return Weltkarte.imBerg(x, hoehe, z) ~= nil
		end
	end
	return Weltkarte.hoehe(x, z) - wegY <= UNTER_TAGE_OFFEN
end

-- Nächster Weg aus Weltkarte.Wege, auf dessen Fläche (x, z) liegt (Abstand zur Mittellinie
-- höchstens breite / 2, oder höchstens maxAbstand, wenn angegeben). Liefert Weg, Abstand und
-- die Höhe der Fläche an der nächsten Stelle der Mittellinie, oder nil.
-- hoehe (wahlweise): so hoch ist der Punkt. Dann zählen Wege unter Tage nur, wo sie für ihn gelten
-- (Weltkarte.wegGilt: nicht auf dem Hang über dem Stollen). Ohne hoehe zählt jeder Weg (nur x und z).
function Weltkarte.naechsterWeg(x: number, z: number, maxAbstand: number?, hoehe: number?)
	local best, bestD, bestY = nil, math.huge, nil
	for _, weg in Weltkarte.Wege do
		local h = weg.huelle
		local rand = if maxAbstand then maxAbstand - weg.breite / 2 else 0
		if x >= h.x0 - rand and x <= h.x1 + rand and z >= h.z0 - rand and z <= h.z1 + rand then
			local grenze = maxAbstand or weg.breite / 2
			-- gerade Enden: hinter dem ersten und dem letzten Punkt ist kein Weg mehr (nur für die Fläche)
			local gerade = weg.gerade == true and maxAbstand == nil
			local p = weg.punkte
			for i = 1, #p - 1 do
				local a, b = p[i], p[i + 1]
				local bx, bz = b.X, b.Z
				-- Überstand: Die Fläche des letzten Stücks geht gerade weiter bis über das Ende hinaus
				local ueber = weg.ueberstand
				if gerade and i == #p - 1 and type(ueber) == "number" and ueber > 0 then
					local l = math.sqrt((bx - a.X) ^ 2 + (bz - a.Z) ^ 2)
					if l > 1e-6 then
						bx, bz = bx + (bx - a.X) / l * ueber, bz + (bz - a.Z) / l * ueber
					end
				end
				local d2, t = streckenAbstand2(x, z, a.X, a.Z, bx, bz)
				local d = math.sqrt(d2)
				local hinterEnde = false
				if gerade then
					local laengs = (x - a.X) * (bx - a.X) + (z - a.Z) * (bz - a.Z)
					local l2 = (bx - a.X) ^ 2 + (bz - a.Z) ^ 2
					hinterEnde = (i == 1 and laengs < 0) or (i == #p - 1 and laengs > l2)
				end
				if d <= grenze and d < bestD and not hinterEnde then
					local y = mische(a.Y, b.Y, t)
					if Weltkarte.wegGilt(weg, y, x, z, hoehe) then
						best, bestD, bestY = weg, d, y
					end
				end
			end
		end
	end
	if not best then
		return nil
	end
	return best, bestD, bestY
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

----------------------------------------------------------------------
-- Naturhöhle hinter der Kristallhöhle: Form als Abstandsfeld (Durchgang und Glitzerdom)
----------------------------------------------------------------------
-- Die einzige Quelle der Form: Gelaende.luau schneidet sie aus dem Berg, Zonen/Kristallhoehle.luau setzt
-- die Kristalle an ihre Wände, imHohlraum fragt sie. formAbstand < 0 ist Luft (Höhle), > 0 Fels.
--   roehren: Durchgang als S-Kurve (Strecke in x/z, Mitte y, Halbachsen rw waagerecht, rh senkrecht)
--   blasen:  Ellipsoide (Mitte, Halbachsen), weich vereinigt
--   felsen:  Ellipsoide, die als Fels-Nasen und Rippen wieder herausgenommen werden
--   senken:  runde Mulden im Boden (Kristallsee): Mitte, Radius r, Tiefe (flacher Grund bis 0,82 r)
--   glatt:   Rundung der Übergänge (weiches Minimum), boden: Lauffläche, darunter Fels
--   hindernisse: Kreise in x/z um Kristallbaum, Boden-Drusen und die Pfosten am Durchbruch
--            (Zonen/Kristallhoehle.luau: BAUM, DRUSEN, Pfosten) fürs Navi (Wegfinder): Sockel und Kristalle
--            bis 6,8 über dem Boden plus 1,55 Rand. Gehört nicht zur Form (formAbstand und Gelände fragen
--            sie nicht).
-- Die Reihenfolge der Listen gehört zur Form (weiches Minimum).
Weltkarte.KristallForm = {
	boden = 12.25,
	glatt = 4,
	senken = {
		{ x = -61, z = -821, r = 7.2, tiefe = 2.5 }, -- Kristallsee mitten im Dom
	},
	roehren = {
		-- S-Kurve: vom Durchbruch nach Norden, nach Westen versetzt, dann zurück zur Engstelle
		{ x0 = -60, z0 = -754, x1 = -60, z1 = -762, y = 11.5, rw = 6.0, rh = 13.5 },
		{ x0 = -60, z0 = -762, x1 = -73, z1 = -769, y = 11.5, rw = 5.4, rh = 13.5 },
		{ x0 = -73, z0 = -769, x1 = -73, z1 = -776, y = 11.5, rw = 5.6, rh = 13.5 },
		{ x0 = -73, z0 = -776, x1 = -64, z1 = -785, y = 11.5, rw = 5.0, rh = 12.5 },
		{ x0 = -64, z0 = -785, x1 = -58, z1 = -790, y = 11.5, rw = 4.0, rh = 10.5 }, -- Engstelle
	},
	blasen = {
		{ x = -60, y = 10, z = -812, rx = 31, ry = 38, rz = 25 }, -- Dom
		{ x = -86, y = 12, z = -808, rx = 12, ry = 17, rz = 13 }, -- Westnische
		{ x = -33, y = 12, z = -816, rx = 13, ry = 19, rz = 13 }, -- Ostnische
		{ x = -56, y = 12, z = -839, rx = 16, ry = 30, rz = 11 }, -- Nordnische
		{ x = -64, y = 40, z = -816, rx = 13, ry = 15, rz = 12 }, -- Kamin über dem Dom
		{ x = -42, y = 12, z = -796, rx = 10, ry = 14, rz = 9 }, -- Südost-Bucht
		{ x = -80, y = 12, z = -797, rx = 10, ry = 13, rz = 8 }, -- Südwest-Bucht
	},
	felsen = {
		{ x = -80, y = 22, z = -831, rx = 8, ry = 14, rz = 8 }, -- Rippe zwischen West- und Nordnische
		{ x = -36, y = 28, z = -800, rx = 7, ry = 10, rz = 7 }, -- Nase über der Südost-Bucht
		{ x = -48, y = 53, z = -806, rx = 10, ry = 8, rz = 10 }, -- Gewölberippe im Dach
		{ x = -71, y = 16, z = -789, rx = 5, ry = 10, rz = 3.5 }, -- Trennrippe S-Kurve / Südwest-Bucht
	},
	hindernisse = {
		{ x = -40, z = -824, r = 9.5 }, -- Kristallbaum auf der Felsinsel
		{ x = -66, z = -794, r = 5 }, -- Drusen in der Reihenfolge von DRUSEN
		{ x = -52, z = -797, r = 5 },
		{ x = -35, z = -803, r = 6 },
		{ x = -90, z = -799, r = 5.5 },
		{ x = -77, z = -794, r = 5 },
		{ x = -72, z = -802, r = 5.5 },
		{ x = -59, z = -833, r = 5 },
		{ x = -50, z = -818, r = 4 },
		{ x = -73, z = -824, r = 6 },
		{ x = -58, z = -847, r = 5 },
		{ x = -27, z = -824, r = 5.5 },
		{ x = -91, z = -817, r = 5.5 },
		{ x = -65.4, z = -758.4, r = 2.5 }, -- Pfosten am Durchbruch (1,2 × 1,2)
		{ x = -54.6, z = -758.4, r = 2.5 },
	},
	-- Fels-Buckel der Aderwände (Zonen/Kristallhoehle.luau: Ellipsoid ohne Kollision vor der Felswand, darin eine
	-- Kugel mit Kollision) fürs Navi (Wegfinder: Abstand wie zur Höhlenwand). Mitte in x/z, Richtung in die Höhle
	-- (nx, nz), Halbachsen quer und tief des größten Grundrisses (in Körperhöhe). Die Lage rechnet der Generator
	-- aus der Form (Aderplätze); pruef-daten3 vergleicht sie mit seinen Teilen.
	aderwandQuer = 3.6,
	aderwandTief = 2,
	aderwaende = {
		{ x = -98.77, z = -811.642, nx = 0.9708, nz = 0.2399 }, -- K1
		{ x = -81.83, z = -825.755, nx = -0.243, nz = 0.97 }, -- K2
		{ x = -73.315, z = -838.039, nx = 0.9998, nz = -0.022 }, -- K3
		{ x = -41.298, z = -845.556, nx = -0.753, nz = 0.658 }, -- K4
		{ x = -18.808, z = -817.128, nx = -0.9969, nz = 0.079 }, -- K5
		{ x = -32.088, z = -791.302, nx = -0.8693, nz = -0.4942 }, -- K6
	},
}

-- Ellipsoid (Schranke nach Inigo Quilez): genau auf der Fläche 0, innen negativ
local function ellipsoid(px: number, py: number, pz: number, b): number
	local qx, qy, qz = (px - b.x) / b.rx, (py - b.y) / b.ry, (pz - b.z) / b.rz
	local k0 = math.sqrt(qx * qx + qy * qy + qz * qz)
	local k1 = math.sqrt((qx / b.rx) ^ 2 + (qy / b.ry) ^ 2 + (qz / b.rz) ^ 2)
	if k1 < 1e-9 then
		return -math.min(b.rx, b.ry, b.rz)
	end
	return k0 * (k0 - 1) / k1
end

-- Röhre: Ellipsoid um den nächsten Punkt der Strecke (in x/z)
local function roehre(px: number, py: number, pz: number, r): number
	local dx, dz = r.x1 - r.x0, r.z1 - r.z0
	local l2 = dx * dx + dz * dz
	local t = if l2 > 0 then math.clamp(((px - r.x0) * dx + (pz - r.z0) * dz) / l2, 0, 1) else 0
	local cx, cz = r.x0 + dx * t, r.z0 + dz * t
	local qx, qy, qz = (px - cx) / r.rw, (py - r.y) / r.rh, (pz - cz) / r.rw
	local k0 = math.sqrt(qx * qx + qy * qy + qz * qz)
	local k1 = math.sqrt((qx / r.rw) ^ 2 + (qy / r.rh) ^ 2 + (qz / r.rw) ^ 2)
	if k1 < 1e-9 then
		return -math.min(r.rw, r.rh)
	end
	return k0 * (k0 - 1) / k1
end

local function weichMin(a: number, b: number, k: number): number
	local h = math.max(k - math.abs(a - b), 0) / k
	return math.min(a, b) - h * h * k * 0.25
end

-- Höhe der Lauffläche an (x, z): boden, in einer Senke tiefer (flacher Grund bis 0,82 r, dann Böschung)
function Weltkarte.bodenHoehe(form, x: number, z: number): number
	local y = form.boden
	for _, s in form.senken or {} do
		local e = ((x - s.x) ^ 2 + (z - s.z) ^ 2) / (s.r * s.r)
		if e < 1 then
			y -= s.tiefe * math.min(1, (1 - e) * 3)
		end
	end
	return y
end

-- Abstand zur Höhlenwand: < 0 Luft, > 0 Fels
function Weltkarte.formAbstand(form, x: number, y: number, z: number): number
	local k = form.glatt
	local d = math.huge
	for _, r in form.roehren do
		local s = roehre(x, y, z, r)
		d = if d == math.huge then s else weichMin(d, s, k)
	end
	for _, b in form.blasen do
		local s = ellipsoid(x, y, z, b)
		d = if d == math.huge then s else weichMin(d, s, k)
	end
	for _, f in form.felsen do
		-- weiches Maximum mit dem Inneren der Fels-Blase: Fels kommt dazu
		d = -weichMin(-d, ellipsoid(x, y, z, f), k)
	end
	return math.max(d, Weltkarte.bodenHoehe(form, x, z) - y)
end

----------------------------------------------------------------------
-- Hohlräume im Gelände (Bergwerk)
----------------------------------------------------------------------
-- Gelaende.luau lässt diese Zellen leer, Zonen/Bergwerk.luau kleidet sie mit Teilen aus (Bohlen-Oberkante
-- 12,25 = Feld boden). Achsparallele Kisten auf dem 4er-Raster; y0 = 8, damit der gezeichnete
-- Terrain-Boden (bei etwa 10) unter den Bohlen bleibt. Der Vorbau ist bis über den Hang offen (sein
-- Satteldach deckt ab), sonst bliebe dort nur eine dünne Gelände-Schicht. Weltkarte.hoehe bleibt die
-- Oberfläche des Hangs darüber.
-- Einträge mit `form` sind Naturhöhlen: Die Kiste ist nur Grundriss und Grenze für imBerg, Gelände und
-- imHohlraum fragen die Form (Weltkarte.formAbstand). "Kristallhoehle" ist die alte Halle (Vorhalle).
-- `eckenFrei` (wahlweise, fürs Navi): Fels und Wände sind dort für den Wegfinder vollständig bekannt (Form,
-- waende), er darf Ecken der Route abschneiden (Vorhalle, Durchgang; nicht im Glitzerdom: Dort halten erst die Knoten
-- des Netzes 1,55 Abstand zu den Kristallspitzen, die Hindernis-Kreise allein nicht).
-- `waende` (wahlweise, fürs Navi: Wegfinder, durchWand): Wände und Pfosten aus Teilen mit Kollision
-- (Zonen/Bergwerk.luau, Zonen/Kristallhoehle.luau), Rechtecke im Grundriss, auch über den Kistenrand hinaus. Nötig,
-- wo eine Gerade zwischen zwei begehbaren Stellen die Wand kreuzt, ohne die Kisten zu verlassen (sonst meldet der
-- Hang darüber den Fels): Die Kisten liegen auf dem 4er-Raster und sind breiter als die Gänge, ohne form zählt
-- alles darin als Luft. Jedes Rechteck so groß wie die Teile, größer nur nach hinten in den Fels: Ein zu großes
-- sperrt begehbaren Boden (Fix 8: die Schwelle hinter den Pfosten des Durchbruchs). Gelände und imHohlraum fragen
-- sie nicht. Der Wand-Test (navi/test-wand) prüft alle Wände aus bauAuskleidung und alle übrigen Teile mit
-- Kollision in Körperhöhe (Pfosten, Stützen, Lore, Rutsche).
Weltkarte.Hohlraeume = {
	{
		id = "Vorbau",
		x0 = -12,
		x1 = 12,
		y0 = 8,
		y1 = 40,
		z0 = -728,
		z1 = -704,
		boden = 12.25,
		waende = {
			-- Stirnwände (Stufe vom Vorbau in den Hauptstollen)
			{ x0 = -11, z0 = -727, x1 = -5.8, z1 = -725.8 },
			{ x0 = 5.8, z0 = -727, x1 = 11, z1 = -725.8 },
			-- Seitenwände bis zum Kistenrand (zwischen Wand und Rand ist kein Boden) und Mundloch-Pfosten. Ohne sie
			-- ging die Route vom Hof östlich vom Erzbunker quer durch die Ostwand in den Vorbau
			{ x0 = -12, z0 = -725.8, x1 = -9.8, z1 = -703.95 },
			{ x0 = 9.8, z0 = -725.8, x1 = 12, z1 = -703.95 },
			{ x0 = -10.8, z0 = -705.25, x1 = -9.5, z1 = -703.95 },
			{ x0 = 9.5, z0 = -705.25, x1 = 10.8, z1 = -703.95 },
			-- Türstock-Pfosten an den Seitenwänden (0,9 × 0,9)
			{ x0 = -9.8, z0 = -711.45, x1 = -8.9, z1 = -710.55 },
			{ x0 = 8.9, z0 = -711.45, x1 = 9.8, z1 = -710.55 },
			{ x0 = -9.8, z0 = -718.45, x1 = -8.9, z1 = -717.55 },
			{ x0 = 8.9, z0 = -718.45, x1 = 9.8, z1 = -717.55 },
			{ x0 = -9.8, z0 = -725.45, x1 = -8.9, z1 = -724.55 },
			{ x0 = 8.9, z0 = -725.45, x1 = 9.8, z1 = -724.55 },
			-- Lore (Kasten mit Rand 3,75 × 5,2) und die Rutsche mit ihrem Pfosten (Ladestelle östlich der Lore). Die
			-- Rutsche hängt 4,2 bis 5,6 über den Bohlen, zur Lore hin tiefer, als der Glibb hoch ist (etwa 4,8);
			-- zwischen ihr und dem Pfosten bleibt keine Lücke. Nördlich und südlich der Rutsche ist der Gang
			-- östlich der Lore frei (Fix 9: ein Rechteck um Lore und Rutsche sperrte ihn bis z -711,4 und -716,6)
			{ x0 = -1.875, z0 = -716.6, x1 = 1.875, z1 = -711.4 },
			{ x0 = 1.875, z0 = -714.81, x1 = 4.85, z1 = -713.19 },
		},
	},
	{
		id = "Hauptstollen",
		x0 = -8,
		x1 = 8,
		y0 = 8,
		y1 = 28,
		z0 = -744,
		z1 = -728,
		boden = 12.25,
		waende = {
			-- Seitenwände (der Grundriss ist 2,2 breiter als der Stollen)
			{ x0 = -7, z0 = -746.2, x1 = -5.8, z1 = -727 },
			{ x0 = 5.8, z0 = -746.2, x1 = 7, z1 = -727 },
			-- Türstock-Pfosten an den Seitenwänden
			{ x0 = -5.8, z0 = -732.45, x1 = -4.9, z1 = -731.55 },
			{ x0 = 4.9, z0 = -732.45, x1 = 5.8, z1 = -731.55 },
			{ x0 = -5.8, z0 = -739.45, x1 = -4.9, z1 = -738.55 },
			{ x0 = 4.9, z0 = -739.45, x1 = 5.8, z1 = -738.55 },
		},
	},
	{
		id = "Erzgang",
		x0 = -44,
		x1 = 44,
		y0 = 8,
		y1 = 28,
		z0 = -760,
		z1 = -744,
		boden = 12.25,
		-- Nordwand, Südwand (bis an den Stollen) und Ostende (Zonen/Bergwerk.luau: WandNordWest/-Ost, WandSuedWest,
		-- WandSuedOst, WandOstende; die Kiste reicht bis z -760 und -744) und die Türstock-Pfosten an Nord- und
		-- Südwand (0,9 × 0,9, x -44,4 / -28 / -6,6 / 6,6 / 28)
		waende = {
			-- Nordwand mit der Öffnung zum Nordstollen (x -5,8 .. 5,8)
			{ x0 = -46.2, z0 = -759, x1 = -5.8, z1 = -757.8 },
			{ x0 = 5.8, z0 = -759, x1 = 43, z1 = -757.8 },
			{ x0 = -46.2, z0 = -746.2, x1 = -5.8, z1 = -745 },
			{ x0 = 5.8, z0 = -746.2, x1 = 43, z1 = -745 },
			{ x0 = 41.8, z0 = -757.8, x1 = 43, z1 = -746.2 },
			{ x0 = -44.85, z0 = -757.8, x1 = -43.95, z1 = -756.9 },
			{ x0 = -44.85, z0 = -747.1, x1 = -43.95, z1 = -746.2 },
			{ x0 = -28.45, z0 = -757.8, x1 = -27.55, z1 = -756.9 },
			{ x0 = -28.45, z0 = -747.1, x1 = -27.55, z1 = -746.2 },
			{ x0 = -7.05, z0 = -757.8, x1 = -6.15, z1 = -756.9 },
			{ x0 = -7.05, z0 = -747.1, x1 = -6.15, z1 = -746.2 },
			{ x0 = 6.15, z0 = -757.8, x1 = 7.05, z1 = -756.9 },
			{ x0 = 6.15, z0 = -747.1, x1 = 7.05, z1 = -746.2 },
			{ x0 = 27.55, z0 = -757.8, x1 = 28.45, z1 = -756.9 },
			{ x0 = 27.55, z0 = -747.1, x1 = 28.45, z1 = -746.2 },
		},
	},
	-- Nordstollen: von der Kreuzung im Erzgang nach Norden in die Tiefe Kammer (Zonen/Bergwerk.luau bauTiefe).
	-- Runde 6: 60 Studs lang, ab z -760 fällt der Boden gleichmäßig von 12,25 auf 2,25 (bei z -820,2); die Kiste
	-- reicht darum bis y0 0. boden gilt nur, wo der Nordstollen-Weg nicht hinreicht (der Weg kennt das Gefälle).
	-- Seitenwände (die Westwand geht in die der Kammer über) und die Türstock-Pfosten (z -764, -775 … -808)
	{
		id = "Nordstollen",
		x0 = -8,
		x1 = 8,
		y0 = 0,
		y1 = 28,
		z0 = -820,
		z1 = -760,
		boden = 12.25,
		waende = {
			{ x0 = -7, z0 = -820.2, x1 = -5.8, z1 = -759 },
			{ x0 = 5.8, z0 = -821.4, x1 = 7, z1 = -759 },
			{ x0 = -5.8, z0 = -764.45, x1 = -4.9, z1 = -763.55 },
			{ x0 = 4.9, z0 = -764.45, x1 = 5.8, z1 = -763.55 },
			{ x0 = -5.8, z0 = -775.45, x1 = -4.9, z1 = -774.55 },
			{ x0 = 4.9, z0 = -775.45, x1 = 5.8, z1 = -774.55 },
			{ x0 = -5.8, z0 = -786.45, x1 = -4.9, z1 = -785.55 },
			{ x0 = 4.9, z0 = -786.45, x1 = 5.8, z1 = -785.55 },
			{ x0 = -5.8, z0 = -797.45, x1 = -4.9, z1 = -796.55 },
			{ x0 = 4.9, z0 = -797.45, x1 = 5.8, z1 = -796.55 },
			{ x0 = -5.8, z0 = -808.45, x1 = -4.9, z1 = -807.55 },
			{ x0 = 4.9, z0 = -808.45, x1 = 5.8, z1 = -807.55 },
		},
	},
	-- Tiefe Kammer am Ende des Nordstollens (Boden 2,25, Decke 19,8): vier Wände, zwei Stützen
	{
		id = "TiefeKammer",
		x0 = -8,
		x1 = 44,
		y0 = 0,
		y1 = 24,
		z0 = -852,
		z1 = -820,
		boden = 2.25,
		waende = {
			{ x0 = -7, z0 = -849, x1 = -5.8, z1 = -820.2 }, -- Westwand
			{ x0 = -7, z0 = -849, x1 = 43, z1 = -847.8 }, -- Nordwand
			{ x0 = 41.8, z0 = -849, x1 = 43, z1 = -819 }, -- Ostwand
			{ x0 = 5.8, z0 = -820.2, x1 = 43, z1 = -819 }, -- Südwand (östlich vom Stollen)
			{ x0 = 11.35, z0 = -834.65, x1 = 12.65, z1 = -833.35 }, -- Stützen
			{ x0 = 27.35, z0 = -834.65, x1 = 28.65, z1 = -833.35 },
		},
	},
	{
		id = "Kristallhoehle",
		x0 = -76,
		x1 = -44,
		y0 = 8,
		y1 = 32,
		z0 = -760,
		z1 = -740,
		boden = 12.25,
		eckenFrei = true,
		-- Nordwand mit Pfosten links und rechts vom Durchbruch (Zonen/Kristallhoehle.luau: Pfosten) und die
		-- Rückwand dahinter. Ohne sie ging die Gerade von der Vorhalle in die S-Kurve mitten durch die Wand. Die
		-- Rückwand reicht nur bis x -66 bzw. ab x -54: Hinter den Pfosten liegt die Schwelle (begehbar).
		waende = {
			{ x0 = -76, z0 = -759, x1 = -64.8, z1 = -757.8 },
			{ x0 = -76, z0 = -760.6, x1 = -66, z1 = -759 },
			{ x0 = -55.2, z0 = -759, x1 = -46.2, z1 = -757.8 },
			{ x0 = -54, z0 = -760.6, x1 = -46.2, z1 = -759 },
			{ x0 = -46.2, z0 = -746.2, x1 = -45, z1 = -742.2 }, -- Ostwand (Ecke zum Erzgang)
			{ x0 = -75, z0 = -757.8, x1 = -73.8, z1 = -741 }, -- Westwand
			{ x0 = -73.8, z0 = -742.2, x1 = -45, z1 = -741 }, -- Südwand
			-- Stützen (1,3 × 1,3, Zonen/Bergwerk.luau bauKristallhoehle)
			{ x0 = -69.65, z0 = -753.65, x1 = -68.35, z1 = -752.35 },
			{ x0 = -61.65, z0 = -745.65, x1 = -60.35, z1 = -744.35 },
		},
	},
	{
		id = "Durchgang",
		x0 = -84,
		x1 = -44,
		y0 = 8,
		y1 = 32,
		z0 = -784,
		z1 = -760,
		boden = 12.25,
		eckenFrei = true,
		form = Weltkarte.KristallForm,
	},
	{
		id = "Glitzerdom",
		x0 = -104,
		x1 = -16,
		y0 = 8,
		y1 = 60,
		z0 = -852,
		z1 = -784,
		boden = 12.25,
		form = Weltkarte.KristallForm,
	},
}

-- Freie Punkte fürs Navi (Wegfinder): kein Weg in der Welt, nur Knoten im Straßennetz, querfeldein
-- verbunden. Am Bergwerk führt jede gerade Linie vom Hang neben oder hinter dem Vorbau zum Hof über den
-- Vorbau (unpassierbar), und die Knoten im Hof liegen mehr als 12 tiefer (Wegfinder: HoehenSprung). Ohne
-- diese Punkte ging die Route vom Hang 30 Studs neben dem Mundloch bis 900 Studs um den Hügel. Darum:
-- je Seite ein Punkt am Fuß der Böschung vor der Vorderkante (Hof, Gelände 12; westlich hinter dem
-- Grubenhaus, das bei z -701 beginnt) und einer auf dem Hang neben der Rückseite (z -731, außerhalb von
-- Vorbau und Hauptstollen).
-- (Fix 9) Dazu einer mittig vor dem Mundloch: Aus dem Ostteil des Hofs ging es sonst erst zum Knoten (-7, -680) und
-- zurück (Wegfinder: je Straße ein Anschluss), vom Osthang zur Lore über den westlichen Punkt am Mundloch vorbei.
-- Er fängt Start und Ziel nur bis fang (sonst Wegfinder FreiFang): Vom Hang 40 Studs westlich lief die Route sonst
-- in einem langen Stück hinab bis vor das Mundloch und zurück (das lange Stück ist sanfter, also billiger).
Weltkarte.Freipunkte = {
	{ id = "VorbauOstVorn", x = 16, z = -703 },
	{ id = "VorbauOstHinten", x = 15, z = -731 },
	{ id = "VorbauWestVorn", x = -15, z = -703 },
	{ id = "VorbauWestHinten", x = -15, z = -731 },
	{ id = "MundlochVorn", x = 0, z = -700, fang = 30 },
}

-- Liegt der Punkt in einem Hohlraum? Liefert die Kiste oder nil (für Gelaende.luau und Prüfwerkzeuge)
-- Naturhöhle (Eintrag mit form): Luft laut Form; unter der Lauffläche (8 .. 12,25) zählt die Luft knapp darüber.
function Weltkarte.imHohlraum(x: number, y: number, z: number): { [string]: any }?
	for _, h in Weltkarte.Hohlraeume do
		if x >= h.x0 and x < h.x1 and y >= h.y0 and y < h.y1 and z >= h.z0 and z < h.z1 then
			if not h.form or Weltkarte.formAbstand(h.form, x, math.max(y, h.boden + 0.5), z) < 0 then
				return h
			end
		end
	end
	return nil
end

return Weltkarte
