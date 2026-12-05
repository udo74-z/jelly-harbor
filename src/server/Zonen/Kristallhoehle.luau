--!strict
-- Kristallhöhle hinter der Vorhalle: Durchgang und Glitzerdom (Runde 4, Fassung rev2).
--
-- Reine Rechnung, keine Instanzen: nur Vector3, CFrame, Color3 und ein eigener Zufall (Park-Miller,
-- fester Startwert). Kristallhoehle.erzeuge() liefert jedes Teil der Höhle als Daten (Boden, Durchbruch,
-- Aderwände, Kristalle, Riesen, Kristallbaum, Boden-Drusen, Kristallsee, Funkelräume) plus Lichter,
-- Aderplätze, Wegpunkte, Büschel (für das Einrasten auf das echte Gelände) und Prüfwerte.
-- Zonen/Bergwerk.luau (bauGlitzerdom) macht daraus Instanzen; das Prüfwerkzeug kristall/lauf.luau schreibt
-- dieselben Daten als JSON für Renderer und Prüfungen.
--
-- Die Form der Höhle steht in Weltkarte.luau (Weltkarte.KristallForm, Weltkarte.formAbstand): ein
-- Abstandsfeld, negativ = Luft (Höhle), positiv = Fels. Gelaende.luau füllt jede Zelle in den Hohlraum-Kisten
-- "Durchgang" und "Glitzerdom" mit Fels-Anteil clamp(s / (4 * m), 0, 1) (s = Abstand der Zellmitte,
-- m = größter Betrag der Normalen-Komponenten), Roblox zeichnet die Wand dann bei Abstand 0.
-- Koordinaten: x = Osten, z = Süden (-z = Norden = in den Berg), y = oben.
--
-- Aufbau: S-Kurve mit Engstelle, Gelände-Boden = Lauffläche 12,25 (Bodenplatten unsichtbar), Kristallsee,
-- Kristallbaum als freistehende Fächer-Druse, Boden-Drusen, dichter Drusen-Teppich am unteren Wandgürtel,
-- Decke lichter mit großen Kristallen, Riesen ganz aus Neon (kein Glas), gesättigte Palette mit reinen
-- Farbzonen, Kränze um die Adern, Lichter dicht an den Kristallen, Einbettung 1,8 + 0,08 L.
--
-- API: Kristallhoehle.erzeuge(optionen?) -> { teile, lichter, adern, wegPunkte, laufStrecken, buendel, mitte,
--      zahlen, pruefung, form }. Optionen: seed, bodenSichtbar (Bodenplatten sichtbar), weltkarte (das Modul
--      Weltkarte, sonst aus ReplicatedStorage.Shared), pause (Funktion, wird zwischendurch aufgerufen:
--      Bergwerk.luau wartet dort einen Frame, damit der Server beim Rechnen nicht hängt).

local Kristallhoehle = {}

----------------------------------------------------------------------
-- Maße
----------------------------------------------------------------------

local BODEN = 12.25 -- Lauffläche: Gelände-Boden (Teil-Füllung) und unsichtbare Bodenplatten
local NORDWAND_HALLE = -757.8 -- Nordwand der Vorhalle (alte Halle), hier beginnt der Durchgang
local SEED = 20261201

-- Mitte des Doms (Wegende "Glitzerdom", Bezugspunkt der Aderplätze)
local MITTE = { x = -60, z = -810 }

-- Form der Höhle: Weltkarte.KristallForm, Abstand: Weltkarte.formAbstand. Beide setzt erzeuge() (lädt
-- Weltkarte erst dann, damit das Modul ohne Spiel-Dienste geladen werden kann).
local FORM: any = nil
local formAbstand: (any, number, number, number) -> number = function()
	return 0
end

----------------------------------------------------------------------
-- Abstandsfeld
----------------------------------------------------------------------

local function abstand(x: number, y: number, z: number): number
	return formAbstand(FORM, x, y, z)
end

-- Gradient (zeigt in den Fels), normiert
local function gradient(x: number, y: number, z: number): (number, number, number)
	local e = 0.05
	local gx = abstand(x + e, y, z) - abstand(x - e, y, z)
	local gy = abstand(x, y + e, z) - abstand(x, y - e, z)
	local gz = abstand(x, y, z + e) - abstand(x, y, z - e)
	local m = math.sqrt(gx * gx + gy * gy + gz * gz)
	if m < 1e-9 then
		return 0, 1, 0
	end
	return gx / m, gy / m, gz / m
end

-- Punkt auf die Wand ziehen (Newton-Schritte). Liefert Punkt und Abstand vom Start.
local function aufWand(x: number, y: number, z: number): (number, number, number, number)
	local sx, sy, sz = x, y, z
	for _ = 1, 8 do
		local d = abstand(x, y, z)
		if math.abs(d) < 0.01 then
			break
		end
		local gx, gy, gz = gradient(x, y, z)
		x, y, z = x - gx * d, y - gy * d, z - gz * d
	end
	return x, y, z, math.sqrt((x - sx) ^ 2 + (y - sy) ^ 2 + (z - sz) ^ 2)
end

----------------------------------------------------------------------
-- Zufall: Park-Miller (exakt in Gleitkomma, überall gleich)
----------------------------------------------------------------------

local function neuerZufall(startwert: number)
	local s = startwert % 2147483647
	if s <= 0 then
		s += 2147483646
	end
	local z = {}
	function z.zahl(): number -- 0 <= x < 1
		s = (s * 48271) % 2147483647
		return (s - 1) / 2147483646
	end
	function z.zwischen(a: number, b: number): number
		return a + (b - a) * z.zahl()
	end
	function z.ganz(a: number, b: number): number
		return math.min(b, a + math.floor((b - a + 1) * z.zahl()))
	end
	return z
end

----------------------------------------------------------------------
-- Farben (Gelee-Palette, gesättigt: Neon zeichnet Roblox heller als die Color3) und Farbzonen
----------------------------------------------------------------------

local RGB = Color3.fromRGB
local PALETTE = {
	rosa = { RGB(255, 50, 160), RGB(230, 30, 130), RGB(255, 90, 190) },
	cyan = { RGB(0, 190, 255), RGB(0, 150, 230), RGB(40, 215, 255) },
	violett = { RGB(140, 60, 255), RGB(110, 40, 230), RGB(165, 95, 255) },
	minze = { RGB(0, 235, 150), RGB(0, 200, 130), RGB(50, 245, 175) },
}
local HELL = { -- hellerer Ton derselben Farbe (Facetten der großen Kristalle und Riesen)
	rosa = RGB(255, 120, 205),
	cyan = RGB(90, 225, 255),
	violett = RGB(185, 130, 255),
	minze = RGB(90, 255, 195),
}
Kristallhoehle.PALETTE = PALETTE
local FARBNAMEN = { "rosa", "cyan", "violett", "minze" }
local WEISS = RGB(255, 255, 255)
local FELS_DUNKEL = RGB(46, 40, 62) -- Aderwände, Drusen-Sockel (Slate)
local BALKEN = RGB(150, 104, 70)
local SEE_LEUCHTEN = RGB(90, 50, 235)
local SEE_GELEE = RGB(150, 100, 255)

local KAMIN = { x = -64, z = -816 }

local function rampe(v: number, a: number, b: number): number -- 0 bei a, 1 bei b (linear, begrenzt)
	return math.clamp((v - a) / (b - a), 0, 1)
end

-- Farbzonen (Gewichte rosa, cyan, violett, minze). Jede Zone hat eine Farbe; Übergänge laufen über
-- 8 .. 12 Studs. Grundgewicht aller anderen Farben 0,15.
--   Durchgang minze, Kamin cyan, Gewölbe violett, Westnische rosa, Ostnische cyan, Nordnische violett,
--   südliche Mitte (um die Mündung) minze.
local function bereichsGewichte(x: number, y: number, z: number): { [string]: number }
	local g = { rosa = 0.15, cyan = 0.15, violett = 0.15, minze = 0.15 }
	if z > -791 then
		g.minze += 4
		return g
	end
	local kaminNah = math.sqrt((x - KAMIN.x) ^ 2 + (z - KAMIN.z) ^ 2)
	local oben = rampe(y, 30, 38) -- 0 unten, 1 im Gewölbe
	local imKamin = oben * (1 - rampe(kaminNah, 11, 17))
	g.cyan += 4 * imKamin
	g.violett += 4 * (oben - imKamin)
	local unten = 1 - oben
	local west = rampe(-x, 68, 78) -- x < -78 voll
	local ost = rampe(x, -52, -42) * (1 - rampe(-z, 830, 838)) -- x > -42 voll, nicht in der Nordnische
	local nord = rampe(-z, 822, 832) * (1 - west) * (1 - ost)
	local sued = rampe(z, -806, -796) * (1 - west) * (1 - ost)
	local mitte = math.max(0, 1 - west - ost - nord - sued)
	g.rosa += 4 * unten * west
	g.cyan += 4 * unten * ost
	g.violett += 4 * unten * (nord + mitte * 0.5)
	g.minze += 4 * unten * sued
	g.rosa += 4 * unten * mitte * 0.5
	return g
end

local function waehleFarbe(zufall, x: number, y: number, z: number): (Color3, string)
	local g = bereichsGewichte(x, y, z)
	local summe = 0
	for _, name in FARBNAMEN do
		summe += g[name]
	end
	local w = zufall.zahl() * summe
	for _, name in FARBNAMEN do
		w -= g[name]
		if w <= 0 then
			local liste = PALETTE[name]
			return liste[zufall.ganz(1, #liste)], name
		end
	end
	return PALETTE.violett[1], "violett"
end

----------------------------------------------------------------------
-- Aderplätze, Riesen, Baum, Drusen, See, Lichter
----------------------------------------------------------------------

-- Richtung (Grad, 0 = Osten +x, 90 = Süden +z, -90 = Norden) vom Dom-Mittelpunkt, auf y 15
local ADER_RICHTUNGEN = {
	{ id = "K1", grad = 182 }, -- Westnische
	{ id = "K2", grad = -147 }, -- an der Rippe Nordwest
	{ id = "K3", grad = -113 }, -- Nordnische links
	{ id = "K4", grad = -63 }, -- Nordnische rechts
	{ id = "K5", grad = -10 }, -- Ostnische
	{ id = "K6", grad = 34 }, -- Südost
}
local ADER_Y = 15
local STAND_VOR_WAND = 3.4
local ADERWAND_VOR = 0.6 -- so weit steht die Aderwand (Fels-Buckel) vor der Felswand
local ADER_FREI = 3.0 -- kein normales Büschel näher am Aderplatz (seitlich und oben)

-- Riesen an Wand und Decke: Anker = erster Wandpunkt auf der Strecke von -> nach; Farbe bewusst als
-- Kontrast zur Zone (rosa Riese in der cyan Ostnische usw.)
local RIESEN = {
	-- Wächter links der Engstelle an der Dom-Südwand (rechts steht eine Boden-Druse; sieht man beim Umdrehen)
	{ von = { -61, 14, -797 }, nach = { -78, 14, -790 }, laenge = 13, breite = 2.6, farbe = "rosa", hoch = 0.75 },
	-- Westnische (rosa Zone): cyan Riese; Ostnische (cyan Zone): rosa Riese
	{ von = { -72, 14, -812 }, nach = { -100, 13, -803 }, laenge = 14, breite = 2.8, farbe = "cyan", hoch = 0.7 },
	{ von = { -72, 16, -812 }, nach = { -100, 22, -818 }, laenge = 9, breite = 2.0, farbe = "violett", hoch = 0.4 },
	{ von = { -48, 14, -814 }, nach = { -12, 13, -824 }, laenge = 14, breite = 2.8, farbe = "rosa", hoch = 0.7 },
	{ von = { -48, 16, -814 }, nach = { -12, 24, -808 }, laenge = 9, breite = 2.0, farbe = "minze", hoch = 0.4 },
	-- hängend aus Kamin (cyan Zone) und Gewölbe (violett Zone)
	{
		von = { -62, 40, -816 },
		nach = { -66, 80, -818 },
		laenge = 16,
		breite = 2.8,
		farbe = "violett",
		haengend = true,
	},
	{ von = { -62, 40, -816 }, nach = { -56, 80, -812 }, laenge = 12, breite = 2.2, farbe = "rosa", haengend = true },
	{ von = { -60, 30, -812 }, nach = { -78, 80, -806 }, laenge = 12, breite = 2.2, farbe = "cyan", haengend = true },
	{ von = { -60, 30, -812 }, nach = { -42, 80, -824 }, laenge = 12, breite = 2.2, farbe = "minze", haengend = true },
}

-- Kristallbaum: Fächer-Druse frei im Raum auf einer Felsinsel, 28° rechts der Blickachse aus der Engstelle,
-- 38 Studs entfernt (der Glibb verdeckt ihn nicht; Laufzonen mindestens 10 Studs weg). Äste: Länge,
-- Neigung zur Senkrechten (Grad), Richtung (Grad), Farbe. Der Baum hat das Schatten-Licht in seiner Mitte.
local BAUM = {
	x = -40,
	z = -824,
	sockel = Vector3.new(8, 2.4, 7),
	aeste = {
		{ laenge = 24, neig = 8, richtung = 180, breite = 3.6, farbe = "violett" },
		{ laenge = 19, neig = 20, richtung = 125, breite = 3.0, farbe = "cyan" },
		{ laenge = 17, neig = 24, richtung = 235, breite = 2.8, farbe = "rosa" },
		{ laenge = 14, neig = 30, richtung = 80, breite = 2.5, farbe = "violett" },
		{ laenge = 12, neig = 34, richtung = 290, breite = 2.2, farbe = "minze" },
		{ laenge = 11, neig = 38, richtung = 160, breite = 2.1, farbe = "cyan" },
		{ laenge = 9, neig = 42, richtung = 20, breite = 1.9, farbe = "rosa" },
		{ laenge = 8, neig = 40, richtung = 205, breite = 1.8, farbe = "violett" },
	},
}

local DRUSEN = {
	{ x = -66, z = -794, gross = 0.9 }, -- links neben der Engstelle (rahmt den Austritt)
	{ x = -52, z = -797, gross = 0.7 }, -- Insel rechts neben der Engstelle
	{ x = -35, z = -803, gross = 1.0 }, -- Südost-Bucht
	{ x = -90, z = -799, gross = 1.0 }, -- Südwest-Bucht
	{ x = -77, z = -794, gross = 0.9 }, -- Südwest-Bucht vorn
	{ x = -72, z = -802, gross = 0.9 }, -- Insel links der Blickachse
	{ x = -59, z = -833, gross = 1.0 }, -- Nordufer des Kristallsees
	{ x = -50, z = -818, gross = 0.7 }, -- Ostufer des Kristallsees
	{ x = -73, z = -824, gross = 1.0 }, -- Westufer des Kristallsees
	{ x = -58, z = -847, gross = 1.0 }, -- Nordnische hinten
	{ x = -27, z = -824, gross = 0.9 }, -- neben dem Kristallbaum (Ostnische)
	{ x = -91, z = -817, gross = 0.85 }, -- Westnische
}

-- Lichter (11 im Dom, Schatten nur am Baum; das 12. ist die Glibb-Laterne im Client, Stimmung.luau).
-- Ort = Startwert; der Generator schiebt jedes Licht entlang der Wandnormalen, bis es mindestens 3 Studs vor
-- der Felswand steht (nicht im Fels, kein Brennfleck).
local LICHTER = {
	{ name = "Durchgang", pos = { -67, 19, -775 }, farbe = { 110, 255, 200 }, range = 12, hell = 0.35 },
	{ name = "Muendung", pos = { -60, 18, -806 }, farbe = { 255, 120, 200 }, range = 18, hell = 0.6 },
	{ name = "Baum", pos = { -40, 20, -824 }, farbe = { 190, 150, 255 }, range = 26, hell = 0.9, schatten = true },
	{ name = "Kamin", pos = { -64, 47, -816 }, farbe = { 120, 220, 255 }, range = 20, hell = 0.7 },
	{ name = "Westnische", pos = { -93, 19, -806 }, farbe = { 255, 110, 200 }, range = 20, hell = 0.8 },
	{ name = "Ostnische", pos = { -27, 19, -813 }, farbe = { 140, 235, 255 }, range = 20, hell = 0.8 },
	{ name = "Nordnische", pos = { -60, 22, -845 }, farbe = { 170, 120, 255 }, range = 22, hell = 0.8 },
	{ name = "Nordwest", pos = { -82, 26, -826 }, farbe = { 200, 120, 255 }, range = 18, hell = 0.6 },
	{ name = "Suedwest", pos = { -84, 21, -795 }, farbe = { 255, 140, 220 }, range = 16, hell = 0.55 },
	{ name = "Suedost", pos = { -40, 21, -796 }, farbe = { 120, 220, 255 }, range = 16, hell = 0.55 },
	{ name = "See", pos = { -61, 14.8, -821 }, farbe = { 150, 110, 255 }, range = 14, hell = 0.7 },
}
local LICHT_VOR_WAND = 3.0

-- Funkelräume: unsichtbare Teile, in denen ParticleEmitter (Shape = Box, Volumen) Glitzerstaub erzeugen
local FUNKELRAEUME = {
	{ name = "FunkelDom", pos = { -60, 24, -814 }, size = { 30, 18, 30 } },
	{ name = "FunkelNord", pos = { -56, 22, -836 }, size = { 24, 16, 12 } },
	{ name = "FunkelWest", pos = { -84, 20, -808 }, size = { 18, 14, 18 } },
}

-- Laufzonen: hier darf unter BODEN + 6,8 kein Kristall hineinragen (Weg, Standplätze)
local LAUF_RADIUS = 2.6

----------------------------------------------------------------------
-- Hilfen: Teile als Daten
----------------------------------------------------------------------

export type TeilDaten = {
	name: string,
	klasse: string, -- "Part", "WedgePart", "CornerWedgePart"
	form: string?, -- Part.Shape ("Block", "Ball", "Cylinder")
	mesh: string?, -- SpecialMesh.MeshType (eingebaut, ohne Asset-ID), z. B. "Sphere"
	cframe: CFrame,
	size: Vector3,
	farbe: Color3,
	material: string, -- Enum.Material-Name
	transparenz: number,
	reflexion: number?,
	kollision: boolean, -- CanCollide (und CanQuery); false = reine Deko
	nurKollision: boolean?, -- unsichtbarer Kollisionskörper (CanTouch aus)
	schatten: boolean, -- CastShadow
	gruppe: string, -- Ordner
	buendel: number?, -- Nummer in `buendel` (Einrasten auf das Gelände in Roblox), nil = nicht einrasten
}

local function vek(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

-- Rahmen mit Up = richtung, gedreht um die Achse (spin in Grad)
local function rahmen(pos: Vector3, richtung: Vector3, spin: number): CFrame
	local up = richtung.Unit
	local hilf = if math.abs(up.Y) < 0.9 then vek(0, 1, 0) else vek(1, 0, 0)
	local rechts = hilf:Cross(up).Unit
	local vorn = up:Cross(rechts).Unit
	local a = math.rad(spin)
	local r2 = rechts * math.cos(a) + vorn * math.sin(a)
	return CFrame.fromMatrix(pos, r2, up)
end

local function streckenAbstand(p: Vector3, a: Vector3, b: Vector3): number -- 3D
	local ab = b - a
	local l2 = ab:Dot(ab)
	local t = if l2 > 0 then math.clamp((p - a):Dot(ab) / l2, 0, 1) else 0
	return (p - (a + ab * t)).Magnitude
end

----------------------------------------------------------------------
-- Erzeugen
----------------------------------------------------------------------

function Kristallhoehle.erzeuge(optionen: { [string]: any }?)
	local opt = optionen or {}
	local seed = opt.seed or SEED
	local W = opt.weltkarte
	if W == nil then
		W = require((game :: any):GetService("ReplicatedStorage").Shared.Weltkarte) :: any
	end
	FORM = W.KristallForm
	formAbstand = W.formAbstand
	local pause: () -> () = opt.pause or function() end
	local zufall = neuerZufall(seed)
	local teile: { TeilDaten } = {}
	local buendel = {} -- { punkt, normale, kranz } je Büschel (Einrasten)
	local zahlen = {
		kristalle = 0,
		spitzen = 0,
		gross = 0,
		buendel = 0,
		riesen = 0,
		verworfen = 0,
		zuTief = 0,
		inLaufzone = 0,
		imBlick = 0,
		bereich = { durchgang = 0, untenWand = 0, obenWand = 0, decke = 0, kraenze = 0, drusen = 0, baum = 0 },
		teileBereich = {},
	}
	local function teil(t: TeilDaten)
		table.insert(teile, t)
	end

	------------------------------------------------------------------ Aderplätze
	local adern = {}
	for _, a in ADER_RICHTUNGEN do
		local w = math.rad(a.grad)
		local rx, rz = math.cos(w), math.sin(w)
		local t0, t1 = 0, 80
		for _ = 1, 40 do
			local tm = (t0 + t1) / 2
			if abstand(MITTE.x + rx * tm, ADER_Y, MITTE.z + rz * tm) < 0 then
				t0 = tm
			else
				t1 = tm
			end
		end
		local wx, wz = MITTE.x + rx * t0, MITTE.z + rz * t0
		local gx, _, gz = gradient(wx, ADER_Y, wz)
		local m = math.sqrt(gx * gx + gz * gz)
		local nx, nz = -gx / m, -gz / m
		local fx, fz = wx + nx * ADERWAND_VOR, wz + nz * ADERWAND_VOR
		table.insert(adern, {
			id = a.id,
			wand = vek(fx, ADER_Y, fz),
			normale = vek(nx, 0, nz),
			stand = vek(fx + nx * STAND_VOR_WAND, BODEN, fz + nz * STAND_VOR_WAND),
			basis = vek(fx + nx * 0.4, ADER_Y, fz + nz * 0.4),
		})
	end

	------------------------------------------------------------------ Weg "Glitzerdom" (feste Höhe 12,25)
	-- beginnt am gemeinsamen Knoten mit dem Vorhalle-Weg (-60, -750), endet in der Dom-Mitte (im Navi sind es
	-- zwei Wege in Weltkarte.Wege: "Durchbruch" über die Schwelle bis (-60, -762), ab dort "Glitzerdom")
	local wegPunkte = {
		vek(-60, BODEN, -750),
		vek(-60, BODEN, -758),
		vek(-60, BODEN, -762),
		vek(-73, BODEN, -769),
		vek(-73, BODEN, -776),
		vek(-64, BODEN, -785),
		vek(-58, BODEN, -790),
		vek(-60, BODEN, -800),
		vek(MITTE.x, BODEN, MITTE.z),
	}
	local laufStrecken = {}
	for i = 2, #wegPunkte - 1 do
		table.insert(laufStrecken, { wegPunkte[i], wegPunkte[i + 1] })
	end
	local function naechsterWegpunkt(p: Vector3): Vector3
		local best, bestD = wegPunkte[2], math.huge
		for i = 2, #wegPunkte - 1 do
			local a, b = wegPunkte[i], wegPunkte[i + 1]
			local dx, dz = b.X - a.X, b.Z - a.Z
			local l2 = dx * dx + dz * dz
			local t = if l2 > 0 then math.clamp(((p.X - a.X) * dx + (p.Z - a.Z) * dz) / l2, 0, 1) else 0
			local q = vek(a.X + dx * t, BODEN, a.Z + dz * t)
			local d = (q - p).Magnitude
			if d < bestD then
				best, bestD = q, d
			end
		end
		return best
	end
	for _, a in adern do
		table.insert(laufStrecken, { vek(MITTE.x, BODEN, MITTE.z), a.stand })
		table.insert(laufStrecken, { naechsterWegpunkt(a.stand), a.stand })
	end
	local function abstandLauf(p: Vector3): number
		local best = math.huge
		for _, s in laufStrecken do
			local a, b = s[1], s[2]
			local dx, dz = b.X - a.X, b.Z - a.Z
			local l2 = dx * dx + dz * dz
			local t = if l2 > 0 then math.clamp(((p.X - a.X) * dx + (p.Z - a.Z) * dz) / l2, 0, 1) else 0
			local qx, qz = p.X - (a.X + dx * t), p.Z - (a.Z + dz * t)
			best = math.min(best, math.sqrt(qx * qx + qz * qz))
		end
		return best
	end
	local function stoertLauf(a: Vector3, b: Vector3): boolean
		for k = 0, 8 do
			local p = a:Lerp(b, k / 8)
			if p.Y < BODEN + 6.8 and abstandLauf(p) < LAUF_RADIUS then
				return true
			end
		end
		return false
	end
	-- Blickkegel: vom Kopf des Glibbs am Stand (3,5 über dem Boden) zur Ader bleibt frei (1,2 Studs)
	local blicke = {}
	for _, a in adern do
		table.insert(blicke, { a.stand + vek(0, 3.5, 0), a.basis })
	end
	local function stoertBlick(a: Vector3, b: Vector3): boolean
		for k = 0, 6 do
			local p = a:Lerp(b, k / 6)
			for _, s in blicke do
				if streckenAbstand(p, s[1], s[2]) < 1.2 then
					return true
				end
			end
		end
		return false
	end
	local function nahAder(x: number, y: number, z: number): number
		local best = math.huge
		for _, a in adern do
			local d = math.sqrt((x - a.wand.X) ^ 2 + (z - a.wand.Z) ^ 2 + (math.max(0, math.abs(y - ADER_Y) - 2.5)) ^ 2)
			best = math.min(best, d)
		end
		return best
	end

	------------------------------------------------------------------ Boden (Platten, Oberkante 12,25)
	pause()
	-- Gelände-Boden und Platten liegen gleich hoch; die Platten sind unsichtbar (Kollision, Weg-Prüfung,
	-- Navi), man sieht den Gelände-Slate ohne Naht. opt.bodenSichtbar = true: Platten sichtbar (Rückfall R2).
	do
		local Z0, Z1 = -852, -758
		local X0, X1 = -104, -16
		local nx, nz = (X1 - X0) / 2, (Z1 - Z0) / 2
		local voll = {}
		for i = 1, nx do
			voll[i] = {}
			for j = 1, nz do
				local x, z = X0 + (i - 1) * 2, Z0 + (j - 1) * 2
				local brauch = false
				for _, e in { { 0, 0 }, { 2, 0 }, { 0, 2 }, { 2, 2 }, { 1, 1 } } do
					-- über dem Kristallsee zählt die Lauffläche 12,25 (nicht der Grund der Mulde)
					if abstand(x + e[1], BODEN + 0.3, z + e[2]) < 1.2 then
						brauch = true
					end
				end
				voll[i][j] = brauch
			end
		end
		local belegt = {}
		for i = 1, nx do
			belegt[i] = {}
		end
		local platten = 0
		for j = 1, nz do
			for i = 1, nx do
				if voll[i][j] and not belegt[i][j] then
					local i2 = i
					while i2 + 1 <= nx and voll[i2 + 1][j] and not belegt[i2 + 1][j] do
						i2 += 1
					end
					local j2 = j
					local weiter = true
					while weiter and j2 + 1 <= nz do
						for ii = i, i2 do
							if not voll[ii][j2 + 1] or belegt[ii][j2 + 1] then
								weiter = false
								break
							end
						end
						if weiter then
							j2 += 1
						end
					end
					for ii = i, i2 do
						for jj = j, j2 do
							belegt[ii][jj] = true
						end
					end
					local xa, xb = X0 + (i - 1) * 2, X0 + i2 * 2
					local za, zb = Z0 + (j - 1) * 2, Z0 + j2 * 2
					if zb >= Z1 then
						zb = NORDWAND_HALLE
					end
					if zb > za then
						platten += 1
						teil({
							name = "Bodenplatte",
							klasse = "Part",
							form = "Block",
							cframe = CFrame.new((xa + xb) / 2, BODEN - 0.75, (za + zb) / 2),
							size = vek(xb - xa, 1.5, zb - za),
							farbe = FELS_DUNKEL,
							material = "Slate",
							transparenz = if opt.bodenSichtbar then 0 else 1,
							kollision = true,
							schatten = false,
							gruppe = "Boden",
						})
					end
				end
			end
		end
		zahlen.bodenplatten = platten
	end

	------------------------------------------------------------------ Durchbruch an der Vorhalle-Nordwand
	do
		local z = NORDWAND_HALLE - 0.6
		for _, x in { -65.4, -54.6 } do
			teil({
				name = "Pfosten",
				klasse = "Part",
				form = "Block",
				cframe = CFrame.new(x, (BODEN + 22) / 2, z),
				size = vek(1.2, 22 - BODEN, 1.2),
				farbe = BALKEN,
				material = "Wood",
				transparenz = 0,
				kollision = true,
				schatten = true,
				gruppe = "Durchbruch",
			})
		end
		teil({
			name = "Kappe",
			klasse = "Part",
			form = "Block",
			cframe = CFrame.new(-60, 22.6, z),
			size = vek(12.4, 1.2, 1.4),
			farbe = BALKEN,
			material = "Wood",
			transparenz = 0,
			kollision = true,
			schatten = true,
			gruppe = "Durchbruch",
		})
		teil({
			name = "SchildKristallhoehle",
			klasse = "Part",
			form = "Block",
			cframe = CFrame.new(-60, 24.6, NORDWAND_HALLE + 0.15),
			size = vek(9, 1.6, 0.25),
			farbe = RGB(255, 240, 214),
			material = "Wood",
			transparenz = 0,
			kollision = false,
			schatten = false,
			gruppe = "Durchbruch",
		})
	end

	------------------------------------------------------------------ Aderwände (Fels-Buckel hinter jeder Ader)
	-- Block mit SpecialMesh Sphere: sieht aus wie ein runder Fels-Buckel. Ohne Kollision: Der Quader stünde am Boden
	-- bis 1,5 vor der runden Felswand (unsichtbare Ecken). Der Buckel steht in Ader-Höhe ADERWAND_VOR (0,6) vor
	-- der Felswand, knapp über dem Boden bis 0,82 (K2, dort weicht die Wand zurück). Darum kollidiert eine
	-- unsichtbare Kugel ganz im Ellipsoid (Radius 2 = kurze Halbachse, gleiche Mitte): Ihre Vorderseite liegt in
	-- der Mitte genau auf der sichtbaren, sonst innen. Die Kugel deckt nur die Mitte des 7,2 breiten Buckels: An
	-- den Flanken (1,2 bis 1,7 neben der Mitte) steht der sichtbare Buckel in Körperhöhe bis 0,6 (K2), sonst etwa
	-- 0,4 vor Kugel und Fels. Dort läuft der Körper ein Stück hinein, bis das Gelände ihn stoppt (gemessen in
	-- Gegenprüfung 5, ader5.luau). Der Stand (3,4 vor der Wand) bleibt frei.
	-- Weltkarte.KristallForm.aderwaende führt die Grundrisse fürs Navi (gleiche Lage, geprüft in pruef-daten3).
	for _, a in adern do
		local n = a.normale
		local cf = CFrame.lookAt(a.wand - n * 2, a.wand - n * 2 + n) -- -Z (Look) zeigt in die Höhle
		teil({
			name = "Aderwand",
			klasse = "Part",
			form = "Block",
			mesh = "Sphere",
			cframe = cf * CFrame.new(0, 0.3, 0),
			size = vek(7.2, 7.4, 4),
			farbe = FELS_DUNKEL,
			material = "Slate",
			transparenz = 0,
			kollision = false,
			schatten = true,
			gruppe = "Aderwaende",
		})
		teil({
			name = "AderwandKern",
			klasse = "Part",
			form = "Ball",
			cframe = cf * CFrame.new(0, 0.3, 0),
			size = vek(4, 4, 4),
			farbe = FELS_DUNKEL,
			material = "Slate",
			transparenz = 1,
			kollision = true,
			nurKollision = true,
			schatten = false,
			gruppe = "Aderwaende",
		})
	end

	------------------------------------------------------------------ Kristalle
	-- L < 4,0: eine Spitze (CornerWedgePart). 4,0 .. 6,2: Säule + Spitze. ab 6,2: Säule + um 45° gedrehte
	-- Facette (heller, 0,75 breit) + Spitze. Riesen: Säule + Facette + Dach aus zwei WedgeParts. Alles Neon.
	local function kristall(
		basis: Vector3,
		richtung: Vector3,
		laenge: number,
		breite: number,
		farbe: Color3,
		farbname: string?,
		spin: number,
		art: string,
		bnr: number?
	)
		local d = richtung.Unit
		local gruppe = if art == "riese"
			then "Riesen"
			elseif art == "baum" then "Kristallbaum"
			elseif art == "druse" then "Drusen"
			else "Kristalle"
		local function stueck(name: string, klasse: string, cf: CFrame, size: Vector3, f: Color3)
			teil({
				name = name,
				klasse = klasse,
				form = if klasse == "Part" then "Block" else nil,
				cframe = cf,
				size = size,
				farbe = f,
				material = "Neon",
				transparenz = 0,
				kollision = false,
				schatten = false,
				gruppe = gruppe,
				buendel = bnr,
			})
		end
		local hell = if farbname then HELL[farbname] else farbe:Lerp(WEISS, 0.25)
		local spitzeFarbe = farbe:Lerp(WEISS, 0.1)
		if art == "riese" or art == "baum" then
			local lp, lt = laenge * 0.76, laenge * 0.24
			stueck("RieseSaeule", "Part", rahmen(basis + d * (lp / 2), d, spin), vek(breite, lp, breite), farbe)
			stueck(
				"RieseFacette",
				"Part",
				rahmen(basis + d * (lp * 0.46), d, spin + 45),
				vek(breite * 0.8, lp * 0.86, breite * 0.8),
				hell
			)
			local dach = rahmen(basis + d * (lp + lt / 2), d, spin)
			stueck(
				"RieseDach",
				"WedgePart",
				dach * CFrame.new(0, 0, -breite / 4),
				vek(breite, lt, breite / 2),
				spitzeFarbe
			)
			stueck(
				"RieseDach",
				"WedgePart",
				dach * CFrame.new(0, 0, breite / 4) * CFrame.Angles(0, math.pi, 0),
				vek(breite, lt, breite / 2),
				spitzeFarbe
			)
			zahlen.riesen += 1
		elseif laenge < 4.0 then
			stueck(
				"Kristall",
				"CornerWedgePart",
				rahmen(basis + d * (laenge / 2), d, spin),
				vek(breite, laenge, breite),
				farbe
			)
			zahlen.spitzen += 1
		elseif laenge >= 6.2 then
			local lp, lt = laenge * 0.7, laenge * 0.3
			stueck("Kristall", "Part", rahmen(basis + d * (lp / 2), d, spin), vek(breite, lp, breite), farbe)
			stueck(
				"KristallFacette",
				"Part",
				rahmen(basis + d * (lp * 0.45), d, spin + 45),
				vek(breite * 0.75, lp * 0.85, breite * 0.75),
				hell
			)
			stueck(
				"KristallSpitze",
				"CornerWedgePart",
				rahmen(basis + d * (lp + lt / 2), d, spin),
				vek(breite, lt, breite),
				spitzeFarbe
			)
			zahlen.gross += 1
		else
			local lp, lt = laenge * 0.68, laenge * 0.32
			stueck("Kristall", "Part", rahmen(basis + d * (lp / 2), d, spin), vek(breite, lp, breite), farbe)
			stueck(
				"KristallSpitze",
				"CornerWedgePart",
				rahmen(basis + d * (lp + lt / 2), d, spin),
				vek(breite, lt, breite),
				spitzeFarbe
			)
		end
		zahlen.kristalle += 1
	end

	-- Prüft einen Wand-Kristall: Basis >= 1,4 im Fels, Spitze <= -0,6 in der Luft, nicht in Laufzone/Blickkegel
	local pruefung = { minBasis = math.huge, maxSpitze = -math.huge }
	local letzterGrund = ""
	local function passt(basis: Vector3, d: Vector3, laenge: number, minBasis: number?): boolean
		local spitze = basis + d * laenge
		local sb = abstand(basis.X, basis.Y, basis.Z)
		local ss = abstand(spitze.X, spitze.Y, spitze.Z)
		if sb < (minBasis or 1.4) or ss > -0.6 then
			zahlen.zuTief += 1
			letzterGrund = string.format("Basis %.2f / Spitze %.2f", sb, ss)
			return false
		end
		if stoertLauf(basis, spitze) then
			zahlen.inLaufzone += 1
			letzterGrund = "Laufzone"
			return false
		end
		if stoertBlick(basis + d * (laenge * 0.4), spitze) then
			zahlen.imBlick += 1
			letzterGrund = "Blickkegel"
			return false
		end
		pruefung.minBasis = math.min(pruefung.minBasis, sb)
		pruefung.maxSpitze = math.max(pruefung.maxSpitze, ss)
		return true
	end

	-- kranz = true: Büschel im Kranz um eine Ader (rastet nicht ein, bleibt bei Ader und Aderwand)
	local function neuesBuendel(p: Vector3, n: Vector3, kranz: boolean?): number
		table.insert(buendel, { punkt = p, normale = n, kranz = kranz })
		return #buendel
	end

	------------------------------------------------------------------ Riesen an Wand und Decke
	pause()
	local riesenOrte = {}
	for i, r in RIESEN do
		local z = neuerZufall(seed + 7919 * i)
		local von = vek(r.von[1], r.von[2], r.von[3])
		local nach = vek(r.nach[1], r.nach[2], r.nach[3])
		local dir = (nach - von).Unit
		local t0, t1 = 0, (nach - von).Magnitude
		for _ = 1, 40 do
			local tm = (t0 + t1) / 2
			local p = von + dir * tm
			if abstand(p.X, p.Y, p.Z) < 0 then
				t0 = tm
			else
				t1 = tm
			end
		end
		local wand = von + dir * t0
		local gx, gy, gz = gradient(wand.X, wand.Y, wand.Z)
		local n = vek(-gx, -gy, -gz)
		local gelungen = false
		for _, lf in { 1, 0.9, 0.8, 0.7, 0.6 } do
			for _, dh in { 0, -0.1, 0.1, -0.2, -0.3, 0.2 } do
				local richtung
				if r.haengend then
					richtung = (n * (0.35 + dh) + vek(0, -1, 0)).Unit
				else
					local waag = vek(n.X, 0, n.Z)
					waag = if waag.Magnitude > 1e-3 then waag.Unit else vek(0, 0, 1)
					local hoch = math.clamp(r.hoch + dh, 0.15, 0.95)
					richtung = (waag * (1 - hoch) + vek(0, 1, 0) * hoch).Unit
				end
				local laenge = r.laenge * lf
				local einbett = 2.2 + 0.1 * laenge
				local basis = wand - richtung * einbett
				while abstand(basis.X, basis.Y, basis.Z) < 1.8 and einbett < 8 do
					einbett += 0.5
					basis = wand - richtung * einbett
				end
				if passt(basis, richtung, laenge + einbett, 1.8) then
					local bnr = neuesBuendel(wand, n)
					kristall(
						basis,
						richtung,
						laenge + einbett,
						r.breite * (0.6 + 0.4 * lf),
						PALETTE[r.farbe][1],
						r.farbe,
						z.zwischen(0, 90),
						"riese",
						bnr
					)
					table.insert(riesenOrte, wand)
					zahlen.riesenLaenge = (zahlen.riesenLaenge or "") .. string.format(" R%d %.0f", i, laenge)
					gelungen = true
					break
				end
			end
			if gelungen then
				break
			end
		end
		if not gelungen then
			zahlen.verworfen += 1
			zahlen.riesenGruende = (zahlen.riesenGruende or "") .. string.format(" R%d: %s;", i, letzterGrund)
		end
	end

	------------------------------------------------------------------ Sockel: sichtbar ohne Kollision, Zylinder fest
	-- Ein Sockel ist ein Block mit SpecialMesh Sphere (halbes Ellipsoid über dem Boden). Als Quader stünden seine
	-- Ecken bis 1,9 vor dem sichtbaren Fels (man stiege auf Luft). Darum kollidieren nur unsichtbare, stehende
	-- Zylinder ganz im Ellipsoid, als Stufen übereinander: Radius f der kurzen Halbachse, Höhe so, dass die obere
	-- Kante dort genau auf der Fläche liegt (sqrt(1 - f²) der Halbhöhe). Keiner ragt heraus.
	-- stufen: f je Stufe, z. B. { 0.85, 0.6, 0.3 } (Höhe 0,53 / 0,80 / 0,95 der Halbhöhe). Über jeder Stufe sinkt
	-- der Glibb höchstens bis zur Höhe der nächsten ein: Baum oben 0,06, an den Stufenrändern 0,18 und 0,33
	-- (mit nur der ersten Stufe oben 0,57); große Druse (g 1, zwei Stufen) oben 0,15, am Rand 0,2 (vorher 0,36).
	-- Außen (über 0,85 der Halbachse) bleibt flacher Fels zum Drüberlaufen.
	local function sockelKern(mitte: Vector3, groesse: Vector3, gruppe: string, stufen: { number })
		for _, f in stufen do
			local rad = math.min(groesse.X, groesse.Z) / 2 * f
			local hoch = groesse.Y / 2 * math.sqrt(1 - f * f)
			local unten = 0.3 -- etwas in den Boden hinein
			teil({
				name = "SockelKern",
				klasse = "Part",
				form = "Cylinder",
				cframe = CFrame.new(mitte + vek(0, (hoch - unten) / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2),
				size = vek(hoch + unten, rad * 2, rad * 2),
				farbe = FELS_DUNKEL,
				material = "Slate",
				transparenz = 1,
				kollision = true,
				nurKollision = true,
				schatten = false,
				gruppe = gruppe,
			})
		end
	end

	------------------------------------------------------------------ Kristallbaum (freistehende Fächer-Druse)
	do
		local z = neuerZufall(seed + 4242)
		local mitte = vek(BAUM.x, BODEN, BAUM.z)
		teil({
			name = "BaumSockel",
			klasse = "Part",
			form = "Block",
			mesh = "Sphere",
			cframe = CFrame.new(mitte) * CFrame.Angles(0, math.rad(20), 0),
			size = BAUM.sockel,
			farbe = FELS_DUNKEL,
			material = "Slate",
			transparenz = 0,
			kollision = false,
			schatten = true,
			gruppe = "Kristallbaum",
		})
		sockelKern(mitte, BAUM.sockel, "Kristallbaum", { 0.85, 0.6, 0.3 })
		for i, a in BAUM.aeste do
			local w, ng = math.rad(a.richtung), math.rad(a.neig)
			local d = vek(math.cos(w) * math.sin(ng), math.cos(ng), math.sin(w) * math.sin(ng))
			local versatz = vek(math.cos(w), 0, math.sin(w)) * (if i == 1 then 0 else 0.9)
			local basis = mitte + versatz - d * 1.4 + vek(0, 0.2, 0)
			-- Ast kürzen, bis die Spitze frei in der Luft steht (mind. 1,5 vor Wand/Decke) und keine Laufzone stört
			for _, lf in { 1, 0.9, 0.8, 0.7, 0.6, 0.5 } do
				local l = a.laenge * lf + 1.4
				local spitze = basis + d * l
				if abstand(spitze.X, spitze.Y, spitze.Z) < -1.5 and not stoertLauf(basis, spitze) then
					kristall(
						basis,
						d,
						l,
						a.breite * (0.7 + 0.3 * lf),
						PALETTE[a.farbe][1],
						a.farbe,
						z.zwischen(0, 90),
						"baum",
						nil
					)
					zahlen.bereich.baum += 1
					zahlen.baumLaengen = (zahlen.baumLaengen or "") .. string.format(" %.0f", l - 1.4)
					break
				end
			end
		end
		zahlen.baumLauf = abstandLauf(mitte)
	end

	------------------------------------------------------------------ Kristallsee (Mulde im Gelände)
	do
		local s = FORM.senken[1]
		local grund = BODEN - s.tiefe
		teil({
			name = "SeeLeuchten",
			klasse = "Part",
			form = "Cylinder",
			cframe = CFrame.new(s.x, grund + 0.15, s.z) * CFrame.Angles(0, 0, math.pi / 2),
			size = vek(0.2, s.r * 1.56, s.r * 1.56),
			farbe = SEE_LEUCHTEN,
			material = "Neon",
			transparenz = 0,
			kollision = false,
			schatten = false,
			gruppe = "See",
		})
		teil({
			name = "SeeGelee",
			klasse = "Part",
			form = "Cylinder",
			cframe = CFrame.new(s.x, BODEN - 0.25, s.z) * CFrame.Angles(0, 0, math.pi / 2),
			size = vek(0.4, s.r * 2, s.r * 2),
			farbe = SEE_GELEE,
			material = "Neon",
			transparenz = 0.55,
			kollision = false,
			schatten = false,
			gruppe = "See",
		})
		zahlen.seeLauf = abstandLauf(vek(s.x, BODEN, s.z))
	end

	------------------------------------------------------------------ Boden-Drusen
	zahlen.drusenLauf = math.huge
	for i, dr in DRUSEN do
		local z = neuerZufall(seed + 6007 * i)
		local g = dr.gross
		local mitte = vek(dr.x, BODEN, dr.z)
		zahlen.drusenLauf = math.min(zahlen.drusenLauf, abstandLauf(mitte) - 2.6 * g)
		teil({
			name = "DruseSockel",
			klasse = "Part",
			form = "Block",
			mesh = "Sphere",
			cframe = CFrame.new(mitte) * CFrame.Angles(0, z.zwischen(0, math.pi), 0),
			size = vek(5, 1.5, 4) * g,
			farbe = FELS_DUNKEL,
			material = "Slate",
			transparenz = 0,
			kollision = false,
			schatten = true,
			gruppe = "Drusen",
		})
		-- große Drusen (g ab 0,9) mit zweiter Stufe; kleine sind flach genug (oben höchstens 0,3 eingesunken)
		sockelKern(mitte, vek(5, 1.5, 4) * g, "Drusen", if g >= 0.9 then { 0.85, 0.6 } else { 0.85 })
		local farbe, fname = waehleFarbe(z, dr.x, 14, dr.z)
		local anzahl = z.ganz(5, 8)
		for k = 1, anzahl do
			local w = z.zwischen(0, math.pi * 2)
			local rad = if k == 1 then 0 else z.zwischen(0.5, 1.5) * g
			local p = mitte + vek(math.cos(w) * rad, -0.2, math.sin(w) * rad)
			local ng = math.rad(if k == 1 then z.zwischen(0, 10) else z.zwischen(15, 40))
			local d = vek(math.cos(w) * math.sin(ng), math.cos(ng), math.sin(w) * math.sin(ng))
			local l = (if k == 1 then z.zwischen(4.5, 6) else z.zwischen(2, 4.5)) * g
			local f = farbe
			if z.zahl() < 0.06 then
				f, fname = waehleFarbe(z, dr.x, 14, dr.z)
			end
			kristall(
				p - d * 0.6,
				d,
				l + 0.6,
				math.clamp(l * z.zwischen(0.34, 0.44), 0.5, 2.2),
				f,
				fname,
				z.zwischen(0, 90),
				"druse",
				nil
			)
			zahlen.bereich.drusen += 1
		end
	end

	------------------------------------------------------------------ Büschel-Bauer (Wand und Decke)
	-- p = Punkt auf der Wand, n = Wandnormale (in die Höhle). opt: anzahl {a, b}, laenge {a, b}, breite {a, b},
	-- streu {a, b} (Abstand der Nebenkristalle, × L/3,5), haengend, zur (Vector3: Spitzen dorthin neigen)
	local function baueBuendel(z, p: Vector3, n: Vector3, o): number
		local anzahl = z.ganz(o.anzahl[1], o.anzahl[2])
		local farbe, fname = waehleFarbe(z, p.X, p.Y, p.Z)
		local hilf = if math.abs(n.Y) < 0.9 then vek(0, 1, 0) else vek(1, 0, 0)
		local t1 = hilf:Cross(n).Unit
		local t2 = n:Cross(t1).Unit
		local haupt = z.zwischen(o.laenge[1], o.laenge[2])
		local neig0 = math.rad(z.zwischen(0, 15))
		local w0 = z.zwischen(0, math.pi * 2)
		local hauptDir = (n * math.cos(neig0) + (t1 * math.cos(w0) + t2 * math.sin(w0)) * math.sin(neig0)).Unit
		if o.haengend then
			hauptDir = (hauptDir * 0.45 + vek(0, -1, 0) * 0.55).Unit
		end
		if o.zur then
			local zu = o.zur - p
			zu = zu - n * zu:Dot(n)
			if zu.Magnitude > 1e-3 then
				hauptDir = (n * math.cos(math.rad(20)) + zu.Unit * math.sin(math.rad(20))).Unit
			end
		end
		local bnr = neuesBuendel(p, n, o.zur ~= nil)
		local gelegt = 0
		for k = 1, anzahl do
			local ox, oy = 0, 0
			if k > 1 then
				local w = z.zwischen(0, math.pi * 2)
				local rad = z.zwischen(o.streu[1], o.streu[2]) * math.clamp(haupt / 3.5, 0.8, 1.6)
				ox, oy = math.cos(w) * rad, math.sin(w) * rad
			end
			local qx, qy, qz =
				aufWand(p.X + t1.X * ox + t2.X * oy, p.Y + t1.Y * ox + t2.Y * oy, p.Z + t1.Z * ox + t2.Z * oy)
			local d = hauptDir
			if k > 1 and (ox ~= 0 or oy ~= 0) then
				local aussen = (t1 * ox + t2 * oy).Unit
				local neig = math.rad(z.zwischen(6, 22))
				d = (hauptDir * math.cos(neig) + aussen * math.sin(neig)).Unit
			end
			local l = if k == 1 then haupt else haupt * z.zwischen(0.45, 0.85)
			local breite = math.clamp(l * z.zwischen(o.breite[1], o.breite[2]), o.minBreite or 0.4, 2.4)
			local einbett = 1.8 + 0.08 * l
			local basis = vek(qx, qy, qz) - d * einbett
			local f, fn = farbe, fname
			if z.zahl() < 0.06 then
				f, fn = waehleFarbe(z, qx, qy, qz)
			end
			if passt(basis, d, l + einbett) then
				kristall(basis, d, l + einbett, breite, f, fn, z.zwischen(0, 90), "wand", bnr)
				gelegt += 1
			end
		end
		if gelegt > 0 then
			zahlen.buendel += 1
		end
		return gelegt
	end

	------------------------------------------------------------------ Kränze um die Adern (Bilderrahmen)
	pause()
	local kranzOrte = {}
	for ai, a in adern do
		local z = neuerZufall(seed + 8111 * ai)
		local n = a.normale
		local t = vek(-n.Z, 0, n.X)
		local fels = a.wand - n * ADERWAND_VOR
		for _, o in { { 4.4, 0.5 }, { -4.4, 0.5 }, { 2.8, 4.6 }, { -2.8, 4.6 } } do
			local start = fels + t * o[1] + vek(0, o[2], 0)
			local px, py, pz = aufWand(start.X, start.Y, start.Z)
			local gx, gy, gz = gradient(px, py, pz)
			local p = vek(px, py, pz)
			local vorher = #teile
			local gelegt = baueBuendel(z, p, vek(-gx, -gy, -gz), {
				anzahl = { 4, 6 },
				laenge = { 3.0, 5.0 },
				breite = { 0.36, 0.45 },
				streu = { 0.3, 0.8 },
				zur = a.basis,
				minBreite = 0.6,
			})
			zahlen.bereich.kraenze += gelegt
			zahlen.teileBereich.kraenze = (zahlen.teileBereich.kraenze or 0) + #teile - vorher
			table.insert(kranzOrte, p)
		end
	end

	------------------------------------------------------------------ Wand-Kandidaten
	local kandidaten = {}
	do
		local SCHRITT = 1.5
		for x = -104, -16, SCHRITT do
			pause()
			for z = -852, -758, SCHRITT do
				for y = 12.5, 58, SCHRITT do
					local d = abstand(x, y, z)
					if math.abs(d) < SCHRITT * 0.5 then
						local px, py, pz, weg = aufWand(x, y, z)
						-- nur Wände und Decke (nicht der Boden: Normale nicht steil nach oben)
						if weg < SCHRITT and py > BODEN + 0.4 and pz < -760.5 then
							local _, gy, _ = gradient(px, py, pz)
							if -gy < 0.8 then
								table.insert(kandidaten, { px, py, pz })
							end
						end
					end
				end
			end
		end
	end
	for i = #kandidaten, 2, -1 do
		local j = zufall.ganz(1, i)
		kandidaten[i], kandidaten[j] = kandidaten[j], kandidaten[i]
	end

	-- Bereich je Stelle: Durchgang, unterer Wandgürtel (bis y 26), obere Wand, Decke/Kamin
	local function bereichVon(x: number, y: number, z: number, ny: number): string
		if z > -791 then
			return "durchgang"
		end
		if ny < -0.45 or y > 36 then
			return "decke"
		end
		if y < 26 then
			return "untenWand"
		end
		return "obenWand"
	end
	local function rasterAbstand(bereich: string, x: number, y: number, z: number): number
		if bereich == "durchgang" then
			-- von dünn (Vorhalle) zu etwas dichter; die letzten 10 Studs vor dem Dom nur kleine Glimmer
			local t = math.clamp((z - -791) / (-760 - -791), 0, 1)
			return 4.5 + 5 * t
		elseif bereich == "decke" then
			local kaminNah = math.sqrt((x - KAMIN.x) ^ 2 + (z - KAMIN.z) ^ 2)
			return if kaminNah < 12 and y > 36 then 5.5 else 7.5
		elseif bereich == "untenWand" then
			return 2.5
		end
		return 4.4
	end
	local OPT = {
		durchgang = { anzahl = { 2, 4 }, laenge = { 1.0, 2.2 }, breite = { 0.3, 0.4 }, streu = { 0.4, 1.0 } },
		durchgangEnde = { anzahl = { 2, 3 }, laenge = { 0.7, 1.4 }, breite = { 0.3, 0.4 }, streu = { 0.4, 1.0 } },
		untenWand = {
			anzahl = { 4, 7 },
			laenge = { 2.0, 4.6 },
			breite = { 0.42, 0.55 },
			streu = { 0.3, 0.9 },
			minBreite = 0.55,
		},
		obenWand = {
			anzahl = { 3, 6 },
			laenge = { 3.0, 6.5 },
			breite = { 0.34, 0.45 },
			streu = { 0.35, 1.0 },
			minBreite = 0.6,
		},
		decke = {
			anzahl = { 3, 6 },
			laenge = { 3.5, 7.5 },
			breite = { 0.3, 0.42 },
			streu = { 0.4, 1.1 },
			minBreite = 0.6,
			haengend = true,
		},
		kamin = {
			anzahl = { 3, 6 },
			laenge = { 4.0, 8.5 },
			breite = { 0.3, 0.42 },
			streu = { 0.4, 1.1 },
			minBreite = 0.6,
			haengend = true,
		},
	}

	local raster = {}
	local function schluessel(ix: number, iy: number, iz: number): number
		return (ix + 512) * 1048576 + (iy + 512) * 1024 + (iz + 512)
	end
	local function frei(x: number, y: number, z: number, r: number): boolean
		local ix, iy, iz = math.floor(x / 4), math.floor(y / 4), math.floor(z / 4)
		local n = math.ceil(r / 4)
		for a = -n, n do
			for b = -n, n do
				for c = -n, n do
					local liste = raster[schluessel(ix + a, iy + b, iz + c)]
					if liste then
						for _, p in liste do
							if (p[1] - x) ^ 2 + (p[2] - y) ^ 2 + (p[3] - z) ^ 2 < r * r then
								return false
							end
						end
					end
				end
			end
		end
		return true
	end
	local function merke(x: number, y: number, z: number)
		local k = schluessel(math.floor(x / 4), math.floor(y / 4), math.floor(z / 4))
		raster[k] = raster[k] or {}
		table.insert(raster[k], { x, y, z })
	end
	for _, w in riesenOrte do
		merke(w.X, w.Y, w.Z)
	end
	for _, w in kranzOrte do
		merke(w.X, w.Y, w.Z)
	end

	local orte = {}
	for ci, c in kandidaten do
		if ci % 100 == 0 then
			pause()
		end
		local x, y, z = c[1], c[2], c[3]
		local gx, gy, gz = gradient(x, y, z)
		local ny = -gy
		local bereich = bereichVon(x, y, z, ny)
		local r = rasterAbstand(bereich, x, y, z)
		local ader = nahAder(x, y, z)
		local riesNah = false
		for _, w in riesenOrte do
			if (w.X - x) ^ 2 + (w.Y - y) ^ 2 + (w.Z - z) ^ 2 < 3.2 ^ 2 then
				riesNah = true
			end
		end
		if ader > ADER_FREI and not riesNah and frei(x, y, z, r) then
			merke(x, y, z)
			table.insert(orte, { x, y, z, -gx, -gy, -gz, bereich })
		end
	end

	for bi, b in orte do
		if bi % 10 == 0 then
			pause()
		end
		local z = neuerZufall(seed + 104729 * bi)
		local p = vek(b[1], b[2], b[3])
		local n = vek(b[4], b[5], b[6])
		local bereich = b[7]
		local o
		if bereich == "durchgang" then
			o = if p.Z < -780 then OPT.durchgangEnde else OPT.durchgang
		elseif bereich == "decke" then
			local kaminNah = math.sqrt((p.X - KAMIN.x) ^ 2 + (p.Z - KAMIN.z) ^ 2)
			o = if kaminNah < 12 and p.Y > 36 then OPT.kamin else OPT.decke
			if n.Y > -0.45 then
				-- steile obere Wand über y 36: nicht hängend
				o = table.clone(o)
				o.haengend = false
			end
		else
			o = OPT[bereich]
		end
		local vorher = #teile
		local gelegt = baueBuendel(z, p, n, o)
		zahlen.bereich[bereich] += gelegt
		zahlen.teileBereich[bereich] = (zahlen.teileBereich[bereich] or 0) + #teile - vorher
	end

	------------------------------------------------------------------ Lichter (vor die Wand schieben)
	local lichter = {}
	local lichtMin = math.huge
	for _, l in LICHTER do
		local p = vek(l.pos[1], l.pos[2], l.pos[3])
		for _ = 1, 80 do
			local s = abstand(p.X, p.Y, p.Z)
			if s <= -LICHT_VOR_WAND then
				break
			end
			local gx, gy, gz = gradient(p.X, p.Y, p.Z)
			p = p - vek(gx, gy, gz) * 0.25
		end
		local s = abstand(p.X, p.Y, p.Z)
		lichtMin = math.min(lichtMin, -s)
		table.insert(lichter, {
			name = l.name,
			pos = p,
			farbe = RGB(l.farbe[1], l.farbe[2], l.farbe[3]),
			range = l.range,
			helligkeit = l.hell,
			schatten = l.schatten == true,
			wandAbstand = -s,
		})
	end
	zahlen.lichtVorWand = lichtMin

	------------------------------------------------------------------ Funkelräume (unsichtbare Emitter-Teile)
	for _, f in FUNKELRAEUME do
		teil({
			name = f.name,
			klasse = "Part",
			form = "Block",
			cframe = CFrame.new(f.pos[1], f.pos[2], f.pos[3]),
			size = vek(f.size[1], f.size[2], f.size[3]),
			farbe = WEISS,
			material = "SmoothPlastic",
			transparenz = 1,
			kollision = false,
			schatten = false,
			gruppe = "Funkeln",
		})
	end

	zahlen.teile = #teile
	zahlen.kandidaten = #kandidaten
	return {
		teile = teile,
		lichter = lichter,
		adern = adern,
		wegPunkte = wegPunkte,
		laufStrecken = laufStrecken,
		buendel = buendel,
		mitte = vek(MITTE.x, BODEN, MITTE.z),
		zahlen = zahlen,
		pruefung = pruefung,
		form = FORM,
	}
end

return Kristallhoehle
