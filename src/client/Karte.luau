-- Karte: runde Minikarte (unten links bzw. auf Touch oben links) und große Karte (Taste M).
--
-- Alles wird nur aus den Daten von `Weltkarte` gezeichnet (keine Teile der Welt lesen). Dadurch ist
-- es egal, ob der Server die Teile schon zu uns gestreamt hat.
--
-- Aufbau:
--   * Eine einzige "Weltebene" (Frame) enthält Land, Wasser, Straßen, Bach, Namen und Symbole.
--     Alle Kinder liegen in Anteilen (Scale) der Ebene. Ändert man die Größe der Ebene, zoomt die
--     ganze Karte mit. Die Ebene hängt normalerweise in der Minikarte und wird beim Öffnen der
--     großen Karte dorthin umgehängt (so gibt es jedes GUI-Objekt nur einmal).
--   * Land wird beim Start einmal als waagrechte Farbstreifen vorberechnet (über viele Frames
--     verteilt). Pro Frame wird danach nur die Position der Ebene und der Spielerfigur geändert.

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Karte = {}

-- X im Schließen-Knopf (SchliessenX.luau). Fehlt das Modul, steht ein einfaches "X" darin.
local function zeichneX(knopf: any, optionen: { [string]: any }?)
	local ok = pcall(function()
		local modul = script.Parent:FindFirstChild("SchliessenX")
		assert(modul and modul:IsA("ModuleScript"))
		require(modul).zeichne(knopf, optionen)
	end)
	if not ok then
		knopf.Text = "X"
	end
end

-- Klänge (Klaenge.luau): Fehlt das Modul oder geht dort etwas schief, bleibt die Karte einfach still.
local Klaenge: any = nil
do
	local ok, ergebnis = pcall(function()
		local modul = script.Parent:FindFirstChild("Klaenge")
		return if modul and modul:IsA("ModuleScript") then require(modul) else nil
	end)
	if ok and typeof(ergebnis) == "table" then
		Klaenge = ergebnis
	end
end
local function klang(name: string)
	local k = Klaenge
	if k and typeof(k.spiele) == "function" then
		pcall(k.spiele, name)
	end
end

-- Navigation (Navi.luau): wird erst beim ersten Gebrauch geholt (nicht schon beim Laden dieses
-- Moduls), damit es keine Rück-Abhängigkeit beim require gibt. Fehlt das Modul, funktioniert die
-- Karte wie vorher, nur ohne den Knopf "Hinführen".
local Navi: any = nil
local naviGeholt = false
local function holeNavi(): any
	if not naviGeholt then
		naviGeholt = true
		local ok, ergebnis = pcall(function()
			local eltern = script.Parent
			local modul = eltern and eltern:FindFirstChild("Navi")
			return if modul and modul:IsA("ModuleScript") then require(modul) else nil
		end)
		if ok and typeof(ergebnis) == "table" then
			Navi = ergebnis
		end
	end
	return Navi
end
-- Eine Funktion von Navi geschützt aufrufen. Liefert (true, Ergebnis) oder (false, nil).
local function naviRuf(name: string, ...: any): (boolean, any)
	local n = holeNavi()
	local f = if n then n[name] else nil
	if typeof(f) ~= "function" then
		return false, nil
	end
	return pcall(f, ...)
end

----------------------------------------------------------------------
-- Einstellungen und Farben
----------------------------------------------------------------------

-- Gezeigter Weltausschnitt (quadratisch, damit Drehungen in der Ebene nicht verzerren).
-- Links oben = Welt (x0, z0). X nach rechts (Osten), Z nach unten (Süden).
local KARTE = {
	x0 = -1300,
	z0 = -1650,
	groesse = 2600,
	zeile = 12, -- Höhe eines Landstreifens in Studs
	schritt = 10, -- Abtastabstand innerhalb einer Zeile
	genau = 1.25, -- so genau werden die Streifenränder gesucht
	miniStuds = 500, -- so viele Studs Durchmesser zeigt die Minikarte
	miniPixel = 180, -- Durchmesser der Minikarte in Pixeln (kleiner auf kleinen Bildschirmen)
	rechenZeit = 0.004, -- Sekunden Rechenzeit pro Frame beim Aufbau
	bauProFrame = 250, -- so viele GUI-Objekte pro Frame beim Aufbau
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- Pastell-Farben der Karte. Die Namen der Bodenarten kommen aus Weltkarte.bodenArt.
local FARBEN = {
	Tief = rgb(112, 172, 228), -- offenes Meer (Hintergrund)
	Mittel = rgb(138, 196, 240),
	Flach = rgb(172, 224, 248), -- flaches Wasser an der Küste
	Sand = rgb(252, 236, 192),
	Gras = rgb(168, 220, 142),
	Wiese = rgb(192, 230, 152),
	Wald = rgb(122, 188, 128),
	Fels = rgb(184, 178, 194),
	FelsHell = rgb(208, 203, 216),
	FelsDunkel = rgb(156, 150, 170),
	Schnee = rgb(246, 248, 255),
	SchneeHell = rgb(255, 255, 255),
	SchneeDunkel = rgb(214, 224, 242),
	Vulkan = rgb(238, 192, 146),
	VulkanHell = rgb(250, 212, 170),
	VulkanDunkel = rgb(218, 168, 126),
	Krater = rgb(214, 150, 128),
	Erde = rgb(208, 174, 128),
	Kies = rgb(206, 206, 196),
	Stadtwiese = rgb(176, 226, 150),
	Platz = rgb(236, 228, 214),
	-- Linien und Zeichen
	Asphalt = rgb(122, 126, 142),
	AsphaltRand = rgb(236, 238, 246),
	Gehweg = rgb(214, 214, 222),
	Feldweg = rgb(196, 156, 108),
	FeldwegRand = rgb(236, 214, 178),
	Bruecke = rgb(255, 170, 200),
	BrueckeRand = rgb(255, 232, 240),
	Bach = rgb(118, 182, 240),
	GeleeSee = rgb(255, 150, 200),
	Schrift = rgb(255, 255, 255),
	SchriftRand = rgb(52, 70, 120),
	Dunkel = rgb(28, 36, 64),
	RahmenBlau = rgb(132, 190, 255),
	RahmenHell = rgb(214, 236, 255),
	Glibb = rgb(84, 160, 255),
	GlibbHell = rgb(170, 214, 255),
	Stern = rgb(255, 214, 92),
	Nord = rgb(255, 128, 150),
	-- Jobs, Auswahl und Navigation
	Job = rgb(255, 176, 84), -- warmes Orange-Gold der Job-Abzeichen
	JobHell = rgb(255, 214, 150),
	JobDunkel = rgb(214, 112, 30), -- Pille "Job: …" auf der großen Karte
	Gruen = rgb(80, 196, 110), -- Häkchen "läuft gerade"
	Minze = rgb(84, 214, 170), -- Auswahl, Route, Wegpunkt
	MinzeHell = rgb(196, 250, 228),
	MinzeDunkel = rgb(36, 150, 116),
	RouteWasser = rgb(150, 214, 255), -- Stücke der Route, auf denen man schwimmt
	Beenden = rgb(255, 120, 150), -- Knopf "Navigation beenden"
	Text = rgb(52, 70, 120), -- dunkle Schrift auf hellen Karten
	TextGrau = rgb(96, 110, 150),
}

-- Die Jobs (Spieler-Attribut JobArt) mit Titel und Beschreibung für die Karte.
-- Der Lohn kommt aus Config (siehe ladeJobLohn); ohne Config fehlt die Lohn-Zeile einfach.
local JOB_INFO = {
	Kurier = {
		titel = "Bauch-Kurier",
		kurz = "Kurier",
		text = "Pakete im Bauch zu den Briefkästen bringen",
		lohn = nil :: string?,
	},
	Kisten = {
		titel = "Kisten-Schicht",
		kurz = "Kisten",
		text = "Kisten vom Förderband zur Laderampe tragen",
		lohn = nil :: string?,
	},
	Beeren = {
		titel = "Beeren-Ernte",
		kurz = "Beeren",
		text = "Reife Beeren pflücken und im Hofladen abgeben",
		lohn = nil :: string?,
	},
	Zeitung = {
		titel = "Zeitungsrunde",
		kurz = "Zeitung",
		text = "Zeitungen am Kiosk holen und in die Briefkästen werfen",
		lohn = nil :: string?,
	},
	Holz = {
		titel = "Holzfäller",
		kurz = "Holz",
		text = "3 Minuten lang Bäume fällen und die Stämme zum Holzplatz tragen",
		lohn = nil :: string?,
	},
	Fisch = {
		titel = "Angeln",
		kurz = "Angeln",
		text = "Am Angelsteg Fische angeln und am Fischmarkt verkaufen",
		lohn = nil :: string?,
	},
	Liefer = {
		titel = "Gelee-Lieferjob",
		kurz = "Liefern",
		text = "Vor jeder Tour eine Kisten-Schicht, dann mit dem Gelee-Express 5 Kisten ausliefern",
		lohn = nil :: string?,
	},
	Erz = {
		titel = "Bergwerk",
		kurz = "Erz",
		text = "3 Minuten lang im Bergwerk Erz hauen und zur Lore bringen",
		lohn = nil :: string?,
	},
}

-- Lohn-Zeilen aus ReplicatedStorage.Shared.Config lesen (geschützt: fehlt etwas, bleibt lohn leer)
local function ladeJobLohn()
	local ok, C = pcall(function()
		local shared = ReplicatedStorage:FindFirstChild("Shared")
		local modul = shared and shared:FindFirstChild("Config")
		return if modul and modul:IsA("ModuleScript") then require(modul) else nil
	end)
	if not ok or type(C) ~= "table" then
		return
	end
	local function zahl(tabelle: any, feld: string): number?
		local wert = if type(tabelle) == "table" then tabelle[feld] else nil
		return if type(wert) == "number" then wert else nil
	end
	local kurier = zahl(C.Kurier, "Lohn")
	if kurier then
		-- Für weite Wege gibt es mehr (Config.Kurier.ProStud), darum "ab"
		local ab = if zahl(C.Kurier, "ProStud") then "ab " else ""
		JOB_INFO.Kurier.lohn = string.format("%s%d Perlen pro Paket", ab, kurier)
	end
	local kiste = zahl(C.Kisten, "LohnProKiste")
	if kiste then
		local bonus = if zahl(C.Kisten, "SchichtBonus") then " + Schicht-Bonus" else ""
		JOB_INFO.Kisten.lohn = string.format("%d Perlen pro Kiste%s", kiste, bonus)
	end
	local liefer = zahl(C.Liefer, "LohnProKiste")
	if liefer then
		local bonus = if zahl(C.Liefer, "RueckgabeBonus") then " + Rückgabe-Bonus" else ""
		JOB_INFO.Liefer.lohn = string.format("ab %d Perlen pro Kiste%s", liefer, bonus)
	end
	local beere = zahl(C.Beeren, "LohnProBeere")
	if beere then
		local bonus = if zahl(C.Beeren, "VollBonus") then " + Bonus" else ""
		JOB_INFO.Beeren.lohn = string.format("%d Perlen pro Beere%s", beere, bonus)
	end
	local zeitung = zahl(C.Zeitung, "LohnProZeitung")
	if zeitung then
		local bonus = if zahl(C.Zeitung, "VolltrefferBonus") then " + Volltreffer-Bonus" else ""
		JOB_INFO.Zeitung.lohn = string.format("%d Perlen pro Zeitung%s", zeitung, bonus)
	end
	local stamm = zahl(C.Holz, "LohnProStamm")
	if stamm then
		local pyr = zahl(C.Holz, "PyramideBonus")
		local bonus = if pyr then string.format(" + %d Bonus für 15 Stämme", pyr) else ""
		JOB_INFO.Holz.lohn = string.format("%d Perlen pro Stamm%s", stamm, bonus)
	end
	-- Angeln: Preise je Fischart (Liste Config.Fisch.Arten), darum "10 bis 50 Perlen pro Fisch"
	local fische = if type(C.Fisch) == "table" and type(C.Fisch.Arten) == "table" then C.Fisch.Arten else nil
	if fische then
		local klein, gross = math.huge, -math.huge
		for _, a in fische do
			if type(a) == "table" and type(a.preis) == "number" then
				klein, gross = math.min(klein, a.preis), math.max(gross, a.preis)
			end
		end
		if klein <= gross then
			local bonus = if zahl(C.Fisch, "VollBonus") then " + Bonus" else ""
			local spanne = if klein == gross then tostring(klein) else string.format("%d bis %d", klein, gross)
			JOB_INFO.Fisch.lohn = string.format("%s Perlen pro Fisch%s", spanne, bonus)
		end
	end
	-- Bergwerk: Preise je Erzsorte (Tabelle), darum "12 bis 45 Perlen pro Erz"
	local preise = if type(C.Erz) == "table" and type(C.Erz.Preise) == "table" then C.Erz.Preise else nil
	if preise then
		local klein, gross = math.huge, -math.huge
		for _, p in preise do
			if type(p) == "number" then
				klein, gross = math.min(klein, p), math.max(gross, p)
			end
		end
		if klein <= gross then
			local bonus = if zahl(C.Erz, "RekordBonus") then " + Rekord-Bonus" else ""
			local spanne = if klein == gross then tostring(klein) else string.format("%d bis %d", klein, gross)
			JOB_INFO.Erz.lohn = string.format("%s Perlen pro Erz%s", spanne, bonus)
		end
	end
end

-- Grammatik für "im …": in welchem Gebiet liegt etwas? (Schlüssel = Name der Zone/Insel)
local IN_GEBIET = {
	Hafenstadt = "in der Hafenstadt",
	Wackelhausen = "in Wackelhausen",
	["Wabbel-Werke"] = "in den Wabbel-Werken",
	Beerenhof = "auf dem Beerenhof",
	Wackelwald = "im Wackelwald",
	Puddingvulkan = "am Puddingvulkan",
	Bergwerk = "am Puddingvulkan",
	Perlenbucht = "in der Perlenbucht",
	["Zuckerguss-Gipfel"] = "am Zuckerguss-Gipfel",
	Muschelinsel = "auf der Muschelinsel",
	Palmeninsel = "auf der Palmeninsel",
	Schatzinsel = "auf der Schatzinsel",
}

----------------------------------------------------------------------
-- Vorberechnung: Land als Farbstreifen (reine Rechnung, keine GUI)
----------------------------------------------------------------------

-- Welche Farbe hat die Karte an (x, z)? Liefert einen Schlüssel aus FARBEN, "Tief" (offenes Meer,
-- das zeichnet schon der Hintergrund) oder "Egal" (schmale Dinge wie Kies am Bach oder Erde am
-- Feldweg: die zeichnen Bach und Wege selbst, hier nimmt der Streifen die Farbe der Nachbarn an).
local function landArt(W, x: number, z: number): string
	-- Die Stadtinsel baut WorldBuilder: Platz, Wiese, Sandstrand
	local S = W.STADT
	local r2 = x * x + z * z
	if r2 < S.radius * S.radius then
		local r = math.sqrt(r2)
		if r <= 33 then
			return "Platz"
		elseif r <= 228 then
			return "Gras"
		end
		return "Sand"
	end

	local h = W.hoeheBasis(x, z)
	if h == 0 then
		-- Genau 0 liefert die Weltkarte im Meer rund um die fernen Hintergrund-Inseln
		-- (Rechteck-Rand der Inselberechnung). Das ist kein echtes Ufer, also offenes Meer.
		return "Tief"
	elseif h < 0.3 then
		if h > -5 then
			return "Flach"
		elseif h > -14 then
			return "Mittel"
		end
		return "Tief"
	end

	-- Steigung aus zwei Nachbarpunkten (für Fels und Schattierung der Berge)
	local d = 4
	local hx = (W.hoeheBasis(x + d, z) - h) / d
	local hz = (W.hoeheBasis(x, z + d) - h) / d
	local steigung = math.sqrt(hx * hx + hz * hz)
	local art = W.bodenArt(x, z, h, steigung)
	if art == "Meeresgrund" then
		return "Flach"
	elseif art == "Kies" or art == "Erde" then
		return "Egal"
	end
	local V = W.Vulkan
	local dvx, dvz = x - V.x, z - V.z
	local amVulkan = dvx * dvx + dvz * dvz < (V.rFuss * 0.72) ^ 2
	if amVulkan and (art == "Fels" or art == "Schnee" or art == "Vulkan") then
		art = "Vulkan"
	end
	if art == "Fels" or art == "Schnee" then
		if h > 60 then
			-- Gebirge in Höhenstufen wie auf einer gemalten Karte: oben Zuckerguss-Schnee.
			-- Die Höhe wird dafür über die Umgebung gemittelt, damit die Stufen ruhige Formen haben.
			local r = 14
			local hW, hO = W.hoeheBasis(x - r, z), W.hoeheBasis(x + r, z)
			local hN, hS = W.hoeheBasis(x, z - r), W.hoeheBasis(x, z + r)
			local hm = (h + hW + hO + hN + hS) / 5
			-- Schattenseite: Hang fällt nach Südosten ab (Licht von Nordwesten)
			local schatten = ((hO - hW) + (hS - hN)) / (2 * r) < -0.35
			if hm > 175 then
				return if schatten then "SchneeDunkel" else "Schnee"
			elseif hm > 110 then
				return if schatten then "Fels" else "FelsHell"
			end
			return if schatten then "FelsDunkel" else "Fels"
		end
	elseif art == "Vulkan" then
		-- Karamell-Kegel in Ringen, oben heller glasiert
		if h > 165 then
			return "VulkanHell"
		elseif h > 95 then
			return "Vulkan"
		end
		return "VulkanDunkel"
	end
	return art
end

-- Mindestlänge eines Streifens in Studs. Kürzere Stücke ("Sprenkel") verschwinden im längeren
-- Nachbarn. Das spart sehr viele GUI-Objekte und sieht ruhiger aus. Küste bleibt genau.
local MINDEST = {
	Egal = math.huge,
	Flach = 3,
	Mittel = 3,
	Tief = 3,
	Sand = 3,
	Platz = 3,
	Stadtwiese = 3,
	Krater = 10,
	Wiese = 64,
	Fels = 52,
	FelsDunkel = 52,
}
local MINDEST_STANDARD = 44

local function glaetteZeile(laeufe)
	while true do
		-- kürzesten zu kurzen Lauf suchen
		local bester, besterWert = nil, math.huge
		for i, l in laeufe do
			local laenge = l[2] - l[1]
			local mindest = MINDEST[l[3]] or MINDEST_STANDARD
			if laenge < mindest then
				local wert = if mindest == math.huge then -1 else laenge
				if wert < besterWert then
					bester, besterWert = i, wert
				end
			end
		end
		if not bester or #laeufe <= 1 then
			break
		end
		-- in den längeren Nachbarn aufgehen lassen
		local l = laeufe[bester]
		local links, rechts = laeufe[bester - 1], laeufe[bester + 1]
		local ziel
		if links and rechts then
			ziel = if (links[2] - links[1]) >= (rechts[2] - rechts[1]) then links else rechts
			if links[3] == "Egal" then
				ziel = rechts
			elseif rechts[3] == "Egal" then
				ziel = links
			end
		else
			ziel = links or rechts
		end
		if ziel == links then
			links[2] = l[2]
		else
			rechts[1] = l[1]
		end
		table.remove(laeufe, bester)
		-- gleiche Nachbarn zusammenfassen
		local i = 2
		while i <= #laeufe do
			if laeufe[i][3] == laeufe[i - 1][3] then
				laeufe[i - 1][2] = laeufe[i][2]
				table.remove(laeufe, i)
			else
				i += 1
			end
		end
	end
	return laeufe
end

-- Die Karte wird in Ebenen gemalt (unten zuerst): 1 mittleres Wasser, 2 flaches Wasser, 3 Sand (alles
-- Land), 4 Gras (Inland), 5 Besonderes (Wiese, Wald, Fels, Schnee, Vulkan, Platz). Jede Ebene deckt
-- auch alles ab, was "höher" liegt. So braucht z. B. der Sandstrand keinen eigenen Streifen links und
-- rechts, sondern nur einen unter dem ganzen Land. Das halbiert die Zahl der Streifen.
local EBENE = { Tief = 0, Egal = 4, Mittel = 1, Flach = 2, Sand = 3, Gras = 4, Stadtwiese = 4 }
local EBENEN_FARBE = { "Mittel", "Flach", "Sand", "Gras" }

-- Zusammenhängende Stücke einer Ebene in einer Zeile: { {von, bis, farbe} }
local function ebenenStuecke(laeufe, ebene: number)
	local ergebnis = {}
	local anfang, ende, farbe = nil, nil, nil
	for _, l in laeufe do
		local tiefe = EBENE[l[3]] or 5
		local passt = tiefe >= ebene
		if passt and ebene == 5 and anfang and farbe ~= l[3] then
			-- Besonderes in verschiedenen Farben grenzt direkt aneinander
			table.insert(ergebnis, { anfang, ende, farbe })
			anfang = nil
		end
		if passt then
			if not anfang then
				anfang = l[1]
				farbe = if ebene < 5 then EBENEN_FARBE[ebene] else l[3]
			end
			ende = l[2]
		elseif anfang then
			table.insert(ergebnis, { anfang, ende, farbe })
			anfang = nil
		end
	end
	if anfang then
		table.insert(ergebnis, { anfang, ende, farbe })
	end
	return ergebnis
end

-- Vereinigung zweier Listen von Stücken (überlappende werden eins)
local function vereinige(a, b)
	local alle = table.clone(a)
	for _, st in b do
		table.insert(alle, st)
	end
	table.sort(alle, function(p, q)
		return p[1] < q[1]
	end)
	local ergebnis = {}
	for _, st in alle do
		local letztes = ergebnis[#ergebnis]
		if letztes and st[1] <= letztes[2] + 0.01 then
			letztes[2] = math.max(letztes[2], st[2])
		else
			table.insert(ergebnis, { st[1], st[2], st[3] })
		end
	end
	return ergebnis
end

-- Rechnet die ganze Karte als waagrechte Streifen aus. Jede Zeile wird grob abgetastet, an jedem
-- Farbwechsel wird die genaue Grenze durch Halbieren gesucht (so werden Küsten glatt, ohne dass
-- mehr Streifen entstehen). `pause` (optional) wird nach jeder Zeile und alle 16 Spalten aufgerufen
-- und darf warten (Bergzeilen kosten ein Vielfaches einer flachen Zeile).
-- Ergebnis: Liste von { x0, x1, z0, z1, art, ebene } (ohne offenes Meer).
local function berechneLand(W, pause: (() -> ())?)
	local streifen = {}
	local x0, z0, groesse = KARTE.x0, KARTE.z0, KARTE.groesse
	local zeile, schritt, genau = KARTE.zeile, KARTE.schritt, KARTE.genau
	local zeilen = math.ceil(groesse / zeile)
	local spalten = math.ceil(groesse / schritt)
	local xEnde = x0 + groesse
	local wasserVorher = {}

	for j = 0, zeilen - 1 do
		local za = z0 + j * zeile
		local zm = za + zeile * 0.5
		local laeufe = {}
		local laufArt = landArt(W, x0 + schritt * 0.5, zm)
		local laufAnfang = x0
		local vorherX = x0 + schritt * 0.5
		for i = 1, spalten - 1 do
			local x = x0 + (i + 0.5) * schritt
			local art = landArt(W, x, zm)
			if art ~= laufArt then
				-- Grenze zwischen vorherX (laufArt) und x (art) genauer suchen
				local a, b = vorherX, x
				while b - a > genau do
					local m = (a + b) * 0.5
					if landArt(W, m, zm) == laufArt then
						a = m
					else
						b = m
					end
				end
				local grenze = (a + b) * 0.5
				table.insert(laeufe, { laufAnfang, grenze, laufArt })
				laufArt = art
				laufAnfang = grenze
			end
			vorherX = x
			if pause and i % 16 == 0 then
				pause()
			end
		end
		table.insert(laeufe, { laufAnfang, xEnde, laufArt })

		-- Ebenen übereinander: ein Streifen pro zusammenhängendem Stück jeder Ebene.
		-- Die beiden Wasser-Ebenen werden je zwei Zeilen zusammen gezeichnet (Vereinigung beider
		-- Zeilen, damit nichts frei bleibt). Das spart noch einmal viele Streifen.
		laeufe = glaetteZeile(laeufe)
		for ebene = 1, 5 do
			local stuecke = ebenenStuecke(laeufe, ebene)
			if ebene <= 2 then
				if j % 2 == 0 and j < zeilen - 1 then
					wasserVorher[ebene] = stuecke
				else
					local zAnfang = if j % 2 == 1 then za - zeile else za
					for _, st in vereinige(wasserVorher[ebene] or {}, stuecke) do
						table.insert(streifen, { st[1], st[2], zAnfang, za + zeile, EBENEN_FARBE[ebene], ebene })
					end
					wasserVorher[ebene] = nil
				end
			else
				for _, st in stuecke do
					table.insert(streifen, { st[1], st[2], za, za + zeile, st[3], ebene })
				end
			end
		end
		if pause then
			pause()
		end
	end
	return streifen
end

----------------------------------------------------------------------
-- Vorberechnung: Straßen, Bach (vereinfachte Linien)
----------------------------------------------------------------------

-- Linie vereinfachen (Douglas-Peucker): Punkte, die weniger als `toleranz` von der geraden
-- Verbindung abweichen, fallen weg. Aus Hunderten Straßenpunkten werden so wenige Abschnitte.
local function vereinfache(punkte: { { number } }, toleranz: number): { { number } }
	local n = #punkte
	if n <= 2 then
		return punkte
	end
	local behalten = table.create(n, false)
	behalten[1] = true
	behalten[n] = true
	local stapel = { { 1, n } }
	while #stapel > 0 do
		local bereich = table.remove(stapel)
		local a, b = bereich[1], bereich[2]
		local ax, az = punkte[a][1], punkte[a][2]
		local bx, bz = punkte[b][1], punkte[b][2]
		local vx, vz = bx - ax, bz - az
		local l2 = vx * vx + vz * vz
		local weitester, weitesterD = nil, toleranz * toleranz
		for i = a + 1, b - 1 do
			local px, pz = punkte[i][1], punkte[i][2]
			local t = if l2 > 1e-9 then math.clamp(((px - ax) * vx + (pz - az) * vz) / l2, 0, 1) else 0
			local qx, qz = ax + vx * t - px, az + vz * t - pz
			local d2 = qx * qx + qz * qz
			if d2 > weitesterD then
				weitester, weitesterD = i, d2
			end
		end
		if weitester then
			behalten[weitester] = true
			table.insert(stapel, { a, weitester })
			table.insert(stapel, { weitester, b })
		end
	end
	local ergebnis = {}
	for i = 1, n do
		if behalten[i] then
			table.insert(ergebnis, punkte[i])
		end
	end
	return ergebnis
end

-- Aussehen der Straßenarten: Füllfarbe, Randfarbe, Randbreite (Studs je Seite)
local STRASSEN_STIL = {
	Asphalt = { farbe = "Asphalt", rand = "AsphaltRand", randBreite = 2.5 },
	Stadt = { farbe = "Asphalt", rand = "AsphaltRand", randBreite = 2.5 },
	Feldweg = { farbe = "Feldweg", rand = "FeldwegRand", randBreite = 2 },
	Bruecke = { farbe = "Bruecke", rand = "BrueckeRand", randBreite = 3 },
}

-- Alle Linien der Karte: Straßen (inkl. Stadtstraßen nurKarte) und der Bach.
-- Ergebnis: Liste von { ax, az, bx, bz, breite, farbe, ebene, art }. ebene (= ZIndex): 7 = Bach,
-- 8 = Straßenränder, 9 = Straßen (Ränder liegen unter allen Straßen, so verschmelzen Kreuzungen).
local function berechneLinien(W)
	local linien = {}
	local function abschnitte(punkte, breite: number, farbe: string, ebene: number, art: string)
		for i = 1, #punkte - 1 do
			local a, b = punkte[i], punkte[i + 1]
			table.insert(linien, {
				ax = a[1],
				az = a[2],
				bx = b[1],
				bz = b[2],
				breite = breite,
				farbe = farbe,
				ebene = ebene,
				art = art,
			})
		end
	end

	-- Bach
	local bach = {}
	for _, p in W.Bach or {} do
		table.insert(bach, { p.X, p.Z })
	end
	if #bach >= 2 then
		abschnitte(vereinfache(bach, 2), (W.BACH and W.BACH.breite or 10) + 2, "Bach", 7, "Bach")
	end

	-- Straßen
	for _, s in W.Strassen or {} do
		local stil = STRASSEN_STIL[s.art] or STRASSEN_STIL.Asphalt
		local punkte = {}
		for _, p in s.punkte or {} do
			table.insert(punkte, { p.X, p.Z })
		end
		if #punkte >= 2 then
			local einfach = vereinfache(punkte, 1.5)
			local breite = s.breite or 16
			local randBreite = stil.randBreite
			if s.gehweg then
				-- Gehwege als breiter heller Rand
				randBreite = (W.STRASSE and W.STRASSE.gehwegBreite or 6)
			end
			local randFarbe = if s.gehweg and s.art ~= "Bruecke" then "Gehweg" else stil.rand
			abschnitte(einfach, breite + 2 * randBreite, randFarbe, 8, s.art)
			abschnitte(einfach, breite, stil.farbe, 9, s.art)
		end
	end
	return linien
end

----------------------------------------------------------------------
-- Kleine GUI-Helfer
----------------------------------------------------------------------

local spieler = Players.LocalPlayer
local guiZaehler = 0 -- wie viele GUI-Objekte die Karte erzeugt hat

-- Neues GUI-Objekt mit Eigenschaften; zählt mit.
local function neu(klasse: string, eigenschaften: { [string]: any }, parent: Instance?): any
	local obj = Instance.new(klasse)
	guiZaehler += 1
	for k, v in eigenschaften do
		(obj :: any)[k] = v
	end
	if parent then
		obj.Parent = parent
	end
	return obj
end

-- Eigenschaft setzen, die es evtl. (noch) nicht überall gibt
local function sicher(obj: Instance, k: string, v: any)
	pcall(function()
		(obj :: any)[k] = v
	end)
end

-- Runde Ecken (Standard: ganz rund = Kreis bzw. Pille)
local function rund(gui: GuiObject, radius: UDim?)
	return neu("UICorner", { CornerRadius = radius or UDim.new(0.5, 0) }, gui)
end

-- Umrandung. `rahmen = true`: um das Feld herum (bei Knöpfen/Text sonst um die Schrift).
local function kontur(gui: GuiObject, farbe: Color3, dicke: number, transparenz: number?, rahmen: boolean?)
	local k = neu("UIStroke", { Color = farbe, Thickness = dicke, Transparency = transparenz or 0 }, gui)
	if rahmen then
		sicher(k, "ApplyStrokeMode", Enum.ApplyStrokeMode.Border)
	end
	return k
end

-- Farbverlauf von oben nach unten. Roblox multipliziert die Verlaufsfarben mit BackgroundColor3,
-- darum wird der Grund weiß: so erscheinen genau die Farben `oben` und `unten`.
local function verlauf(gui: GuiObject, oben: Color3, unten: Color3)
	gui.BackgroundColor3 = Color3.new(1, 1, 1)
	return neu("UIGradient", {
		Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, oben), ColorSequenceKeypoint.new(1, unten) }),
		Rotation = 90,
	}, gui)
end

-- Textfeld im Stil der Anzeige (runde Schrift, weiß mit dunklem Rand)
local function schrift(parent: Instance?, eigenschaften: { [string]: any }): TextLabel
	local l = neu("TextLabel", {
		BackgroundTransparency = 1,
		Font = Enum.Font.FredokaOne,
		TextColor3 = FARBEN.Schrift,
		TextSize = 14,
		Text = "",
	}, nil)
	for k, v in eigenschaften do
		(l :: any)[k] = v
	end
	if parent then
		l.Parent = parent
	end
	return l
end

-- Breite eines Textes in Pixeln (FredokaOne): gemessen mit TextService. Klappt das nicht (z. B. in
-- Tests ohne TextService), geschätzt: Emoji sind etwa doppelt so breit wie Buchstaben, Leerzeichen
-- halb so breit. Die Job-Pillen bekommen zusätzlich AutomaticSize.
local textDienst: any = nil
local textDienstFehlt = false
local function textBreite(text: string, groesse: number): number
	if not textDienstFehlt then
		local ok, masse = pcall(function()
			textDienst = textDienst or game:GetService("TextService")
			return textDienst:GetTextSize(text, groesse, Enum.Font.FredokaOne, Vector2.new(4000, 200))
		end)
		if ok and typeof(masse) == "Vector2" then
			return masse.X
		end
		textDienstFehlt = textDienst == nil -- ohne den Dienst nicht jedes Mal neu versuchen
	end
	local breite = 0
	local okUtf8 = pcall(function()
		for _, zeichen in utf8.codes(text) do
			breite += if zeichen >= 0x2000 then 1.15 elseif zeichen == 32 then 0.3 else 0.56
		end
	end)
	if not okUtf8 then
		breite = #text * 0.56
	end
	return breite * groesse
end

-- Weltkoordinate -> Anteil der Weltebene (0..1)
local function anteilX(x: number): number
	return (x - KARTE.x0) / KARTE.groesse
end
local function anteilZ(z: number): number
	return (z - KARTE.z0) / KARTE.groesse
end

----------------------------------------------------------------------
-- Weltebene aufbauen (Land, Wasser, Straßen, Namen, Symbole)
----------------------------------------------------------------------

-- ZIndex der Dinge in der Weltebene (alle sind Geschwister, ZIndexBehavior = Sibling)
local Z = {
	Flaeche = 6, -- Ortsflächen (Wackelhausen, Werke, Hof)
	Teich = 7, -- Bach 7, Straßenränder 8, Straßen 9 (siehe berechneLinien)
	See = 10,
	RouteRand = 10, -- Navigations-Route: weißer Rand über den Straßen ...
	RouteKern = 11, -- ... und der Minz-Kern darüber
	Name = 12,
	Symbol = 13,
	Andere = 14,
	Auswahl = 12, -- Ring um das Angeklickte: unter Abzeichen und "JOB"-Tag, damit er sie nicht verdeckt
	Stern = 15,
	Pin = 15, -- Wegpunkt der Navigation
	Figur = 16,
}

local ebene: Frame? = nil -- die Weltebene
local zonenNamen: { TextLabel } = {} -- Schriftgröße hängt von der Karte ab
local nurGross: { GuiObject } = {} -- nur auf der großen Karte sichtbar (Ortsnamen)
-- Alle Orte für Legende und Klicks: { id, name, symbol, x, z, job (JobArt oder nil) }
local orteListe: { { id: string, name: string, symbol: string, x: number, z: number, job: string? } } = {}
-- Job-Abzeichen: Halo (pulsiert), Häkchen (läuft gerade), "JOB"-Tag und Pille je Job; ort = der
-- Eintrag aus orteListe (ein Klick auf Tag oder Pille wählt den Job)
type JobAbzeichen = {
	job: string,
	x: number,
	z: number,
	halo: Frame,
	haken: Frame,
	tag: GuiObject,
	pille: GuiObject,
	ort: any,
}
local jobAbzeichen: { JobAbzeichen } = {}
-- Pillen "Job: <Titel>": nur auf der großen Karte und erst ab diesem Zoom (Pixel pro Stud),
-- weit herausgezoomt würden sie sich mit den Ortsnamen und untereinander überdecken
local jobNamen: { GuiObject } = {}
local JOB_NAMEN_ZOOM = 0.4
local jobNamenAn = false

-- Wo steht der Name einer Zone? (Hafenstadt oben auf der Insel, sonst in der Mitte)
local NAMEN_VERSATZ = { Hafenstadt = { 0, -212 }, Gebirge = { 0, 30 } }

local function zonenMitte(zone): (number, number)
	if zone.art == "Rechteck" then
		return (zone.x0 + zone.x1) / 2, (zone.z0 + zone.z1) / 2
	end
	return zone.x or 0, zone.z or 0
end

-- Job-Abzeichen: größer als die Orte, warmes Orange-Gold mit weißem Ring und einem weichen Halo,
-- der sanft pulsiert. Auf der großen Karte stehen darunter "JOB" und daneben "Job: <Titel>".
-- Läuft der Job gerade, zeigt ein grünes Häkchen am Abzeichen das an.
local function baueJobAbzeichen(e: Frame, ort: any, jobId: string, eintrag: any)
	local jobInfo = JOB_INFO[jobId]
	local ax, az = anteilX(ort.x), anteilZ(ort.z)
	local halo = neu("Frame", {
		Name = "JobHalo",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.Job,
		BackgroundTransparency = 0.55,
		Position = UDim2.fromScale(ax, az),
		Size = UDim2.fromOffset(40, 40),
		ZIndex = Z.Name,
	}, e)
	rund(halo)
	local abzeichen = neu("Frame", {
		Name = "Job_" .. tostring(ort.id),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = FARBEN.Job,
		Position = UDim2.fromScale(ax, az),
		Size = UDim2.fromOffset(28, 28),
		ZIndex = Z.Symbol,
	}, e)
	rund(abzeichen)
	kontur(abzeichen, rgb(255, 255, 255), 2.5)
	schrift(abzeichen, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.74, 0.74),
		TextScaled = true,
		Text = tostring(ort.symbol or "💼"),
		ZIndex = Z.Symbol,
	})
	-- grünes Häkchen oben rechts (nur solange dieser Job läuft)
	local haken = neu("Frame", {
		Name = "Laeuft",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.Gruen,
		Position = UDim2.new(1, -2, 0, 2),
		Size = UDim2.fromOffset(14, 14),
		Visible = false,
		ZIndex = Z.Symbol,
	}, abzeichen)
	rund(haken)
	kontur(haken, rgb(255, 255, 255), 1.5)
	schrift(haken, {
		Size = UDim2.fromScale(1, 1),
		TextSize = 11,
		Text = "✓",
		ZIndex = Z.Symbol,
	})
	-- "JOB" unter dem Abzeichen (nur große Karte)
	local tag = schrift(e, {
		Name = "JobTag",
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = FARBEN.JobDunkel,
		BackgroundTransparency = 0,
		Position = UDim2.new(ax, 0, az, 16),
		Size = UDim2.fromOffset(32, 14),
		TextSize = 11,
		Text = "JOB",
		Visible = false,
		ZIndex = Z.Symbol,
	})
	rund(tag)
	table.insert(nurGross, tag)
	-- Pille "Job: <Titel>" rechts daneben (nur große Karte)
	local text = "Job: " .. jobInfo.titel
	local pille = schrift(e, {
		Name = "JobName",
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = FARBEN.JobDunkel,
		BackgroundTransparency = 0.05,
		Position = UDim2.new(ax, 20, az, 0),
		Size = UDim2.fromOffset(math.floor(textBreite(text, 14) + 18), 22),
		TextSize = 14,
		Text = text,
		Visible = false,
		ZIndex = Z.Name,
	})
	sicher(pille, "AutomaticSize", Enum.AutomaticSize.X)
	rund(pille)
	kontur(pille, rgb(255, 255, 255), 1.5, 0.1, true)
	neu("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, pille)
	table.insert(jobNamen, pille)
	table.insert(
		jobAbzeichen,
		{ job = jobId, x = ort.x, z = ort.z, halo = halo, haken = haken, tag = tag, pille = pille, ort = eintrag }
	)
end

-- Baut alle Kinder der Weltebene. `pause` darf zwischendurch warten.
local function baueEbene(W, streifen, linien, pause: () -> ()): Frame
	local G = KARTE.groesse
	local e = neu("Frame", {
		Name = "Weltebene",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(G * 0.36, G * 0.36),
		ZIndex = 2,
	}, nil)

	-- Land und Wasser: Streifen (1 Pixel Zugabe, damit keine Haarlinien zwischen Zeilen entstehen)
	local gebaut = 0
	for _, st in streifen do
		neu("Frame", {
			BorderSizePixel = 0,
			BackgroundColor3 = FARBEN[st[5]] or FARBEN.Gras,
			Position = UDim2.fromScale(anteilX(st[1]), anteilZ(st[3])),
			Size = UDim2.new((st[2] - st[1]) / G, 1, (st[4] - st[3]) / G, 1),
			ZIndex = st[6],
		}, e)
		gebaut += 1
		if gebaut % KARTE.bauProFrame == 0 then
			pause()
		end
	end

	-- Flächen der Orte (zarte Farbe mit runden Ecken)
	for _, zone in W.Zonen or {} do
		if zone.art == "Rechteck" and zone.farbe then
			local f = neu("Frame", {
				Name = "Flaeche_" .. tostring(zone.id),
				BorderSizePixel = 0,
				BackgroundColor3 = zone.farbe,
				BackgroundTransparency = 0.45,
				Position = UDim2.fromScale(anteilX(zone.x0), anteilZ(zone.z0)),
				Size = UDim2.fromScale((zone.x1 - zone.x0) / G, (zone.z1 - zone.z0) / G),
				ZIndex = Z.Flaeche,
			}, e)
			rund(f, UDim.new(0.08, 0))
		end
	end

	-- Teich im Wackelwald und Gelee-See im Vulkankrater
	local T = W.Teich
	if T and T.r then
		local teich = neu("Frame", {
			Name = "Teich",
			AnchorPoint = Vector2.new(0.5, 0.5),
			BorderSizePixel = 0,
			BackgroundColor3 = FARBEN.Bach,
			Position = UDim2.fromScale(anteilX(T.x), anteilZ(T.z)),
			Size = UDim2.fromScale(2 * T.r / G, 2 * T.r / G),
			ZIndex = Z.Teich,
		}, e)
		rund(teich)
	end
	local V = W.Vulkan
	if V and V.rKrater then
		local r = V.rKrater * 0.95
		local see = neu("Frame", {
			Name = "GeleeSee",
			AnchorPoint = Vector2.new(0.5, 0.5),
			BorderSizePixel = 0,
			BackgroundColor3 = FARBEN.GeleeSee,
			Position = UDim2.fromScale(anteilX(V.x), anteilZ(V.z)),
			Size = UDim2.fromScale(2 * r / G, 2 * r / G),
			ZIndex = Z.See,
		}, e)
		rund(see)
		kontur(see, rgb(255, 214, 232), 2, 0.1)
		verlauf(see, rgb(255, 196, 226), FARBEN.GeleeSee)
	end

	-- Straßen und Bach: gedrehte Rechtecke, an beiden Enden um die halbe Breite verlängert,
	-- damit Kurven ohne Lücken aneinanderstoßen
	for _, l in linien do
		local dx, dz = l.bx - l.ax, l.bz - l.az
		local laenge = math.sqrt(dx * dx + dz * dz)
		if laenge > 0.01 then
			local mindestPixel = if l.ebene == 8 then 3 else 2
			neu("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				BorderSizePixel = 0,
				BackgroundColor3 = FARBEN[l.farbe] or FARBEN.Asphalt,
				Position = UDim2.fromScale(anteilX((l.ax + l.bx) / 2), anteilZ((l.az + l.bz) / 2)),
				Size = UDim2.new((laenge + l.breite) / G, mindestPixel, l.breite / G, mindestPixel),
				Rotation = math.deg(math.atan2(dz, dx)),
				ZIndex = l.ebene,
			}, e)
			gebaut += 1
			if gebaut % KARTE.bauProFrame == 0 then
				pause()
			end
		end
	end

	-- Besondere Orte: rundes Abzeichen mit Symbol, auf der großen Karte mit Namen daneben
	local zonenNamenText = {}
	for _, zone in W.Zonen or {} do
		zonenNamenText[zone.name] = true
	end
	local ortPunkte = {}
	for _, ort in W.Orte or {} do
		local ortJob = if type(ort.job) == "string" and JOB_INFO[ort.job] then ort.job else nil
		-- unter einem Job-Abzeichen steht auf der großen Karte noch "JOB": Zonennamen weiter darunter
		table.insert(ortPunkte, { ort.x, ort.z, if ortJob then 30 else 11 })
		table.insert(orteListe, {
			id = tostring(ort.id),
			name = tostring(ort.name),
			symbol = tostring(ort.symbol or "•"),
			x = ort.x,
			z = ort.z,
			job = ortJob,
		})
		if ortJob then
			baueJobAbzeichen(e, ort, ortJob, orteListe[#orteListe])
			continue
		end
		local abzeichen = neu("Frame", {
			Name = "Ort_" .. tostring(ort.id),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = rgb(255, 255, 255),
			Position = UDim2.fromScale(anteilX(ort.x), anteilZ(ort.z)),
			Size = UDim2.fromOffset(20, 20),
			ZIndex = Z.Symbol,
		}, e)
		rund(abzeichen)
		kontur(abzeichen, FARBEN.RahmenBlau, 2)
		schrift(abzeichen, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.52),
			Size = UDim2.fromScale(0.78, 0.78),
			TextScaled = true,
			Text = tostring(ort.symbol or "•"),
			ZIndex = Z.Symbol,
		})
		if not zonenNamenText[ort.name] then
			local name = schrift(e, {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(anteilX(ort.x), 14, anteilZ(ort.z), 0),
				Size = UDim2.fromOffset(170, 18),
				TextSize = 15,
				TextXAlignment = Enum.TextXAlignment.Left,
				Text = tostring(ort.name),
				Visible = false,
				ZIndex = Z.Name,
			})
			kontur(name, FARBEN.SchriftRand, 2, 0.15)
			table.insert(nurGross, name)
		end
	end

	-- Namen der Zonen (Gebiete)
	for _, zone in W.Zonen or {} do
		local x, z = zonenMitte(zone)
		local versatz = NAMEN_VERSATZ[zone.id]
		if versatz then
			x += versatz[1]
			z += versatz[2]
		end
		-- Steht dort schon ein Symbol, kommt der Name darunter
		local unterSymbol = false
		local abstandUnten = 11
		for _, p in ortPunkte do
			if (p[1] - x) ^ 2 + (p[2] - z) ^ 2 < 55 * 55 then
				unterSymbol = true
				x, z = p[1], p[2]
				abstandUnten = p[3]
				break
			end
		end
		-- Steht ein Job-Abzeichen dicht daneben (Kisten-Schicht bei den Wabbel-Werken), kommt der
		-- Name über das Symbol, sonst deckt das Abzeichen die Schrift zu
		local ueberSymbol = false
		if unterSymbol then
			for _, j in jobAbzeichen do
				local d2 = (j.x - x) ^ 2 + (j.z - z) ^ 2
				if d2 > 1 and d2 < 130 * 130 then
					ueberSymbol = true
				end
			end
		end
		local name = schrift(e, {
			Name = "Name_" .. tostring(zone.id),
			AnchorPoint = Vector2.new(0.5, if ueberSymbol then 1 elseif unterSymbol then 0 else 0.5),
			Position = UDim2.new(
				anteilX(x),
				0,
				anteilZ(z),
				if ueberSymbol then -11 elseif unterSymbol then abstandUnten else 0
			),
			Size = UDim2.fromOffset(220, 20),
			TextSize = 13,
			Text = tostring(zone.name),
			ZIndex = Z.Name,
		})
		kontur(name, FARBEN.SchriftRand, 2, 0.1)
		table.insert(zonenNamen, name)
	end
	return e
end

----------------------------------------------------------------------
-- Spielerfigur, andere Spieler, Kurier-Stern
----------------------------------------------------------------------

local figur: Frame? = nil -- kleiner Glibb, zeigt mit der Spitze in Blickrichtung
local figurPuls: Frame? = nil
local stern: TextLabel? = nil -- Kurier-Ziel
local sternRing: Frame? = nil
local andere: { [Player]: { punkt: Frame, name: TextLabel } } = {} -- Punkte der anderen Spieler

local ANDERE_FARBEN = {
	rgb(255, 160, 190),
	rgb(255, 204, 128),
	rgb(170, 230, 140),
	rgb(196, 170, 255),
	rgb(128, 220, 220),
	rgb(255, 236, 140),
}

-- Kreisförmiges Frame (Mittelpunkt relativ zur Mitte des Elternteils, Größe in Pixeln)
local function kreis(parent: Instance, groesse: number, farbe: Color3, dx: number, dy: number, zIndex: number)
	local k = neu("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = farbe,
		Position = UDim2.new(0.5, dx, 0.5, dy),
		Size = UDim2.fromOffset(groesse, groesse),
		ZIndex = zIndex,
	}, parent)
	rund(k)
	return k
end

-- Raute (um 45° gedrehtes Quadrat) mit halber Diagonale `halb`, Mitte bei (0, dy)
local function raute(parent: Instance, halb: number, farbe: Color3, dy: number, zIndex: number)
	local seite = halb * math.sqrt(2)
	return neu("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = farbe,
		Position = UDim2.new(0.5, 0, 0.5, dy),
		Size = UDim2.fromOffset(seite, seite),
		Rotation = 45,
		ZIndex = zIndex,
	}, parent)
end

-- Die eigene Figur als kleiner Gelee-Tropfen (Glibb) von oben: runder Körper, Spitze nach vorn,
-- weißer Rand, Glanzpunkt und zwei Glubschaugen, die nach vorn schauen.
local function baueFigur(e: Frame)
	local f = neu("Frame", {
		Name = "Figur",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(34, 34),
		ZIndex = Z.Figur,
	}, e)
	-- Leuchtring, der auf der großen Karte pulsiert
	local puls = kreis(f, 34, FARBEN.GlibbHell, 0, 0, 1)
	puls.BackgroundTransparency = 0.55
	figurPuls = puls
	-- Schatten
	local schatten = kreis(f, 24, FARBEN.Dunkel, 1, 3, 2)
	schatten.BackgroundTransparency = 0.7

	-- Tropfenform: Kreis + Raute, deren Kanten den Kreis berühren (Spitze = r * Wurzel 2 vor der Mitte)
	local rAussen, rInnen = 13.5, 11.5
	local hA, hI = rAussen / math.sqrt(2), rInnen / math.sqrt(2)
	raute(f, hA, rgb(255, 255, 255), -hA, 3)
	kreis(f, 2 * rAussen, rgb(255, 255, 255), 0, 0, 3)
	-- Spitze in der hellen Farbe, mit der der Verlauf des Körpers vorne beginnt (sonst sichtbare Kante)
	raute(f, hI, FARBEN.GlibbHell, -hI, 4)
	local koerper = kreis(f, 2 * rInnen, FARBEN.Glibb, 0, 0, 5)
	verlauf(koerper, FARBEN.GlibbHell, FARBEN.Glibb)

	-- Glanz
	local glanz = kreis(f, 6, rgb(255, 255, 255), -5, 4, 6)
	glanz.BackgroundTransparency = 0.35
	-- Glubschaugen mit Pupillen (schauen nach vorn = zur Spitze)
	for _, seite in { -1, 1 } do
		local auge = kreis(f, 8, rgb(255, 255, 255), seite * 4.5, -3, 6)
		local pupille = kreis(auge, 4, FARBEN.Dunkel, 0, -1.2, 7)
		pupille.Name = "Pupille"
	end
	figur = f
end

-- Kurier-Ziel: pulsierender Stern mit Ring
local function baueStern(e: Frame)
	local ring = neu("Frame", {
		Name = "SternRing",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(30, 30),
		Visible = false,
		ZIndex = Z.Stern,
	}, e)
	rund(ring)
	kontur(ring, FARBEN.Stern, 3, 0)
	sternRing = ring
	local s = schrift(e, {
		Name = "Stern",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(26, 26),
		TextScaled = true,
		Text = "⭐",
		Visible = false,
		ZIndex = Z.Stern,
	})
	stern = s
end

----------------------------------------------------------------------
-- Auswahl-Ring, Wegpunkt-Pin und Route (Navigation)
----------------------------------------------------------------------

local auswahlRing: Frame? = nil -- pulsiert um die Auswahl auf der großen Karte
local pin: Frame? = nil -- Wegpunkt der Navigation: Minz-Abzeichen mit Spitze nach unten
local pinSymbol: TextLabel? = nil
local pinSpitzen: { GuiObject } = {} -- die Spitze (zwei Rauten): fällt am Rand der Minikarte weg
local pinGeklemmt = false -- hält der Pin gerade am Rand der Minikarte fest?

local function baueAuswahlRing(e: Frame)
	local ring = neu("Frame", {
		Name = "AuswahlRing",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = FARBEN.MinzeHell,
		BackgroundTransparency = 0.7,
		Size = UDim2.fromOffset(40, 40),
		Visible = false,
		ZIndex = Z.Auswahl,
	}, e)
	rund(ring)
	kontur(ring, FARBEN.Minze, 3, 0)
	auswahlRing = ring
end

-- Der Pin steht mit der Spitze auf dem Ziel: AnchorPoint unten in der Mitte.
local function bauePin(e: Frame)
	local p = neu("Frame", {
		Name = "Wegpunkt",
		AnchorPoint = Vector2.new(0.5, 1),
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(32, 42),
		Visible = false,
		ZIndex = Z.Pin,
	}, e)
	-- Spitze: gedrehtes Quadrat unter dem Kreis (weißer Rand darunter, Minze darüber)
	local spitzeRand = neu("Frame", {
		Name = "SpitzeRand",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = rgb(255, 255, 255),
		Position = UDim2.new(0.5, 0, 1, -9),
		Size = UDim2.fromOffset(14, 14),
		Rotation = 45,
		ZIndex = 1,
	}, p)
	local kopf = kreis(p, 30, rgb(255, 255, 255), 0, -5, 2)
	kopf.Name = "Kopf"
	kopf.Position = UDim2.new(0.5, 0, 0, 15)
	local spitze = neu("Frame", {
		Name = "Spitze",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.Minze,
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.fromOffset(10, 10),
		Rotation = 45,
		ZIndex = 3,
	}, p)
	local innen = kreis(p, 25, FARBEN.Minze, 0, 0, 4)
	innen.Position = UDim2.new(0.5, 0, 0, 15)
	pinSymbol = schrift(innen, {
		Name = "Symbol",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.72, 0.72),
		TextScaled = true,
		Text = "📍",
		ZIndex = 5,
	})
	pinSpitzen = { spitzeRand, spitze }
	pin = p
end

-- Routen-Linien kommen aus einem Vorrat (Pool): erst bei der ersten Route angelegt, danach nur
-- wiederverwendet. Jedes Stück = weißer Rand + Minz-Kern (gedrehte Rechtecke wie die Straßen).
local ROUTE = {
	maxStuecke = 110, -- mehr Stücke werden vorher vereinfacht
	rand = 7, -- Dicke in Pixeln
	kern = 4,
}
local routenVorrat: { { rand: Frame, kern: Frame } } = {}
-- gezeichnete Stücke: von (ax, az) nach (bx, bz), i0/i1 = Punktnummern der Navi-Route
local routenStuecke: { { ax: number, az: number, bx: number, bz: number, i0: number, i1: number } } = {}
local routeVersion: number? = nil -- welche Navi-Version gerade gezeichnet ist
local routeAb = 0 -- so viele Stücke vorne sind ausgeblendet (schon gelaufen)
local routeStart = { x = math.huge, z = math.huge } -- Anfang des angeschnittenen Stücks

local function routenStueck(nummer: number): { rand: Frame, kern: Frame }?
	local vorhanden = routenVorrat[nummer]
	if vorhanden then
		return vorhanden
	end
	local e = ebene
	if not e then
		return nil
	end
	local rand = neu("Frame", {
		Name = "RouteRand",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = rgb(255, 255, 255),
		Visible = false,
		ZIndex = Z.RouteRand,
	}, e)
	local kern = neu("Frame", {
		Name = "RouteKern",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.Minze,
		Visible = false,
		ZIndex = Z.RouteKern,
	}, e)
	local stueck = { rand = rand, kern = kern }
	routenVorrat[nummer] = stueck
	return stueck
end

-- Ein Stück von (ax, az) nach (bx, bz) legen. Länge in Scale (zoomt mit), Dicke als Offset; die
-- Dicke kommt auch an die Länge dazu, damit sich die Stücke an den Ecken überlappen (keine Lücken).
local function legeRoutenStueck(stueck: { rand: Frame, kern: Frame }, ax: number, az: number, bx: number, bz: number)
	local G = KARTE.groesse
	local dx, dz = bx - ax, bz - az
	local laenge = math.sqrt(dx * dx + dz * dz)
	local mitte = UDim2.fromScale(anteilX((ax + bx) / 2), anteilZ((az + bz) / 2))
	local winkel = math.deg(math.atan2(dz, dx))
	stueck.rand.Position = mitte
	stueck.rand.Size = UDim2.new(laenge / G, ROUTE.rand, 0, ROUTE.rand)
	stueck.rand.Rotation = winkel
	stueck.kern.Position = mitte
	stueck.kern.Size = UDim2.new(laenge / G, ROUTE.kern, 0, ROUTE.kern)
	stueck.kern.Rotation = winkel
end

-- Punkt für einen anderen Spieler (mit Namen, der nur auf der großen Karte erscheint)
local function punktFuer(anderer: Player)
	local vorhanden = andere[anderer]
	if vorhanden then
		return vorhanden
	end
	local e = ebene
	if not e then
		return nil
	end
	local farbe = ANDERE_FARBEN[(anderer.UserId % #ANDERE_FARBEN) + 1]
	local p = neu("Frame", {
		Name = "Spieler",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = farbe,
		Size = UDim2.fromOffset(12, 12),
		Visible = false,
		ZIndex = Z.Andere,
	}, e)
	rund(p)
	kontur(p, rgb(255, 255, 255), 2)
	local name = schrift(p, {
		Name = "Name",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, -3),
		Size = UDim2.fromOffset(140, 16),
		TextSize = 13,
		Text = anderer.DisplayName,
		Visible = false,
		ZIndex = Z.Andere,
	})
	kontur(name, FARBEN.SchriftRand, 2, 0.2)
	local eintrag = { punkt = p, name = name }
	andere[anderer] = eintrag
	return eintrag
end

local function entferneAnderen(anderer: Player)
	local eintrag = andere[anderer]
	andere[anderer] = nil
	if eintrag then
		eintrag.punkt:Destroy()
	end
end

----------------------------------------------------------------------
-- Minikarte
----------------------------------------------------------------------

local RING = 8 -- Breite des blauen Rands um die Minikarte (Pixel)

local karteGui: ScreenGui? = nil
local sichtbar = true -- Karte.setzeSichtbar: in der Lobby ist die Karte aus
local miniHalter: Frame? = nil
local miniLeinwand: GuiObject? = nil -- runder Zuschnitt (CanvasGroup, sonst Frame)
local miniLaden: TextLabel? = nil
local zonenPille: TextLabel? = nil
local miniDurchmesser = KARTE.miniPixel
local istTouch = false

-- Wird beim Klick auf den Karten-Knopf aufgerufen (unten bei der großen Karte festgelegt)
local oeffneGrosseKarte: () -> () = function() end
-- Wählt auf der großen Karte das aktuelle Navi-Ziel aus (unten festgelegt)
local waehleNaviZiel: () -> () = function() end
-- Uhr der Karte (Summe der Frame-Zeiten): misst, wie lange ein Klick oder Tipp gedauert hat
local kartenUhr = 0
-- Tipp auf die Minikarte, der gerade läuft: { eingabe, x, y, zeit }
local miniTipp: { eingabe: InputObject, x: number, y: number, zeit: number }? = nil

local function baueMinikarte(gui: ScreenGui)
	local halter = neu("Frame", {
		Name = "Minikarte",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(miniDurchmesser + 2 * RING, miniDurchmesser + 2 * RING),
	}, gui)
	miniHalter = halter

	-- weicher Schatten unter der Karte
	local schatten = neu("Frame", {
		Name = "Schatten",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.Dunkel,
		BackgroundTransparency = 0.72,
		Position = UDim2.new(0.5, 0, 0.5, 5),
		Size = UDim2.new(1, 4, 1, 4),
		ZIndex = 1,
	}, halter)
	rund(schatten)

	-- dicker Rand in Pastellblau mit Glanz (heller oben)
	local ring = neu("Frame", {
		Name = "Rand",
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.RahmenBlau,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, halter)
	rund(ring)
	verlauf(ring, FARBEN.RahmenHell, FARBEN.RahmenBlau)
	kontur(ring, rgb(255, 255, 255), 2, 0.15)

	-- Runder Zuschnitt: CanvasGroup schneidet an den runden Ecken ab. Gibt es sie nicht, nimmt
	-- ein Frame mit ClipsDescendants (dann eckig zugeschnitten, aber ohne Fehler).
	local ok, leinwand = pcall(function()
		return Instance.new("CanvasGroup")
	end)
	if not ok or not leinwand then
		leinwand = Instance.new("Frame")
	end
	guiZaehler += 1
	leinwand.Name = "Leinwand"
	leinwand.AnchorPoint = Vector2.new(0.5, 0.5)
	leinwand.Position = UDim2.fromScale(0.5, 0.5)
	leinwand.Size = UDim2.new(1, -2 * RING, 1, -2 * RING)
	leinwand.BackgroundColor3 = FARBEN.Tief
	leinwand.BorderSizePixel = 0
	leinwand.ClipsDescendants = true
	leinwand.ZIndex = 3
	leinwand.Parent = halter
	rund(leinwand)
	miniLeinwand = leinwand

	-- Meer mit sanftem Verlauf
	local meer = neu("Frame", {
		Name = "Meer",
		BorderSizePixel = 0,
		BackgroundColor3 = rgb(255, 255, 255),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
	}, leinwand)
	verlauf(meer, rgb(132, 190, 238), FARBEN.Tief)

	-- innerer Schatten am Rand und Glanzbogen oben (liegen über der Karte). UIStroke zeichnet außen
	-- um den Rahmen: darum ist das Feld um die Strichbreite kleiner, sonst schneidet die Leinwand ihn weg.
	local innen = neu("Frame", {
		Name = "InnenSchatten",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -10, 1, -10),
		ZIndex = 20,
	}, leinwand)
	rund(innen)
	kontur(innen, FARBEN.Dunkel, 5, 0.78)
	local glanz = neu("Frame", {
		Name = "Glanz",
		AnchorPoint = Vector2.new(0.5, 0),
		BorderSizePixel = 0,
		BackgroundColor3 = rgb(255, 255, 255),
		BackgroundTransparency = 0.55,
		Position = UDim2.fromScale(0.5, 0.03),
		Size = UDim2.fromScale(0.78, 0.42),
		ZIndex = 21,
	}, leinwand)
	rund(glanz)
	neu("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(0.5, 0.92),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, glanz)

	miniLaden = schrift(leinwand, {
		Name = "Laden",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.9, 0.2),
		TextScaled = true,
		Text = "Karte wird gemalt …",
		ZIndex = 22,
	})

	-- Himmelsrichtungen: großes "N" oben, kleine Punkte für O, S, W
	local nord = neu("Frame", {
		Name = "Nord",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.Nord,
		Position = UDim2.new(0.5, 0, 0, RING / 2),
		Size = UDim2.fromOffset(24, 24),
		ZIndex = 6,
	}, halter)
	rund(nord)
	kontur(nord, rgb(255, 255, 255), 2)
	schrift(nord, {
		Size = UDim2.fromScale(1, 1),
		TextSize = 15,
		Text = "N",
		ZIndex = 7,
	})
	for _, p in { { 1, 0.5 }, { 0.5, 1 }, { 0, 0.5 } } do
		local punkt = neu("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			BorderSizePixel = 0,
			BackgroundColor3 = rgb(255, 255, 255),
			Position = UDim2.new(
				p[1],
				if p[1] == 1 then -RING / 2 elseif p[1] == 0 then RING / 2 else 0,
				p[2],
				if p[2] == 1 then -RING / 2 else 0
			),
			Size = UDim2.fromOffset(5, 5),
			ZIndex = 5,
		}, halter)
		rund(punkt)
	end

	-- Runder Knopf für die große Karte (unten rechts am Rand, gut mit dem Daumen zu treffen)
	local knopf = neu("TextButton", {
		Name = "KartenKnopf",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = rgb(255, 255, 255),
		Position = UDim2.fromScale(0.5 + 0.5 * 0.7071, 0.5 + 0.5 * 0.7071),
		Size = UDim2.fromOffset(34, 34),
		Font = Enum.Font.FredokaOne,
		Text = "🗺️",
		TextScaled = true,
		TextColor3 = FARBEN.Dunkel,
		AutoButtonColor = true,
		ZIndex = 9, -- über der Gebiet-Pille (auf kleinen Bildschirmen berühren sich beide)
	}, halter)
	rund(knopf)
	kontur(knopf, FARBEN.RahmenBlau, 2.5, 0, true)
	neu("UIPadding", {
		PaddingTop = UDim.new(0, 5),
		PaddingBottom = UDim.new(0, 5),
		PaddingLeft = UDim.new(0, 5),
		PaddingRight = UDim.new(0, 5),
	}, knopf)
	knopf.Activated:Connect(function()
		oeffneGrosseKarte()
	end)

	-- Pille mit dem Namen des Gebiets, in dem man gerade ist (hängt unten am Rand)
	local pille = schrift(halter, {
		Name = "Gebiet",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = FARBEN.Dunkel,
		BackgroundTransparency = 0.12,
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromOffset(40, 22),
		TextSize = 14,
		Text = "",
		Visible = false,
		ZIndex = 8,
	})
	sicher(pille, "AutomaticSize", Enum.AutomaticSize.X)
	rund(pille)
	kontur(pille, rgb(255, 255, 255), 1.5, 0.25, true)
	neu("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, pille)
	zonenPille = pille

	-- Tippen (oder Klicken) auf die Minikarte selbst öffnet auch die große Karte. Fertig wird der
	-- Tipp in verbindeEingaben (UserInputService.InputEnded), wenn er kurz war und kaum gewandert ist.
	halter.InputBegan:Connect(function(eingabe: InputObject)
		local t = eingabe.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			miniTipp = { eingabe = eingabe, x = eingabe.Position.X, y = eingabe.Position.Y, zeit = kartenUhr }
		end
	end)
end

-- Pille der Navigation neben der Minikarte: "🧭 <Name> · <Rest>". Ein Klick darauf öffnet die große
-- Karte, das ✕ daneben beendet die Navigation. ✕ ist ein eigener Knopf neben der Pille (nicht darin),
-- damit ein Tipp aufs ✕ nicht auch die Pille auslöst.
local naviPille: TextButton? = nil
local naviPilleText: TextLabel? = nil
local naviPilleZu: TextButton? = nil
local naviPilleBreite = 0 -- größte erlaubte Breite (hängt vom Bildschirm ab)

local function baueNaviPille(gui: ScreenGui)
	local p = neu("TextButton", {
		Name = "NaviPille",
		AnchorPoint = Vector2.new(0, 0),
		BackgroundColor3 = FARBEN.Dunkel,
		BackgroundTransparency = 0.1,
		Size = UDim2.fromOffset(160, 30),
		Text = "",
		AutoButtonColor = true,
		Visible = false,
		ZIndex = 10,
	}, gui)
	rund(p)
	kontur(p, FARBEN.Minze, 2, 0, true)
	naviPille = p
	-- Text mit Polster: so bleibt TextScaled höchstens so groß wie die Schrift der Gebiet-Pille
	local t = schrift(p, {
		Name = "Schrift",
		Size = UDim2.fromScale(1, 1),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
		ZIndex = 11,
	})
	neu("UIPadding", {
		PaddingTop = UDim.new(0, 7),
		PaddingBottom = UDim.new(0, 7),
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 34),
	}, t)
	naviPilleText = t
	-- ✕: unsichtbare 44-Pixel-Fläche (gut für Kinderfinger), darin ein kleiner Kreis
	local zu = neu("TextButton", {
		Name = "NaviZu",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(44, 44),
		Text = "",
		AutoButtonColor = false,
		Visible = false,
		ZIndex = 12,
	}, gui)
	local kreisZu = schrift(zu, {
		Name = "Zeichen",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = FARBEN.Beenden,
		BackgroundTransparency = 0,
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(22, 22),
		TextSize = 13,
		Text = "",
		ZIndex = 13,
	})
	rund(kreisZu)
	zeichneX(kreisZu, { groesse = 10, dicke = 2.5 })
	kontur(kreisZu, rgb(255, 255, 255), 1.5, 0, true)
	naviPilleZu = zu
	p.Activated:Connect(function()
		oeffneGrosseKarte()
		waehleNaviZiel()
	end)
	zu.Activated:Connect(function()
		naviRuf("beende", "abgebrochen") -- den Ton dazu spielt Navi
	end)
end

-- Breite der Navi-Pille setzen (begrenzt) und das ✕ an ihr rechtes Ende legen
local function setzeNaviPilleBreite(breite: number)
	local p, zu = naviPille, naviPilleZu
	if not (p and zu) then
		return
	end
	local b = math.floor(math.clamp(breite, 120, math.max(naviPilleBreite, 120)))
	if p.Size.X.Offset ~= b then
		p.Size = UDim2.fromOffset(b, 30)
	end
	local pos = p.Position
	local mitteY = pos.Y.Offset + math.floor((0.5 - p.AnchorPoint.Y) * 30)
	zu.Position = UDim2.new(0, pos.X.Offset + b - 17, pos.Y.Scale, mitteY)
end

-- Größe und Platz der Minikarte an den Bildschirm anpassen
local function platziereMinikarte()
	local halter = miniHalter
	if not halter then
		return
	end
	local kamera = Workspace.CurrentCamera
	local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
	local kurz = math.min(vp.X, vp.Y)
	miniDurchmesser = math.clamp(math.floor(kurz * 0.3), 110, KARTE.miniPixel)
	local gesamt = miniDurchmesser + 2 * RING
	halter.Size = UDim2.fromOffset(gesamt, gesamt)
	if istTouch then
		-- oben links unter der Perlen-Anzeige (links unten liegt der Daumen-Stick)
		halter.AnchorPoint = Vector2.new(0, 0)
		halter.Position = UDim2.fromOffset(16, 120)
	else
		-- unten links, über der Steuerungshilfe der Anzeige
		halter.AnchorPoint = Vector2.new(0, 1)
		halter.Position = UDim2.new(0, 16, 1, -62)
	end

	-- Navi-Pille rechts neben der Minikarte. PC: oben bündig mit der Karte (über dem "N" wäre der
	-- Platz, auf den die Anzeige ihren Zielpfeil ausweichen lässt). Touch: auf halber Höhe der Karte
	-- (unter der Gebiet-Pille liegen auf Handys die linken Randpfeile).
	local p, zu = naviPille, naviPilleZu
	if p and zu then
		local links = 16 + gesamt + 10
		-- höchstens 320 breit (rechts daneben ist auf beiden Geräten frei); so bleibt die Schrift auch
		-- bei langen Namen wie "Wabbel-Werkstatt · 1,2 km" etwa 15 px groß
		naviPilleBreite = 320
		if istTouch then
			p.AnchorPoint = Vector2.new(0, 0.5)
			p.Position = UDim2.fromOffset(links, 120 + math.floor(gesamt / 2))
		else
			p.AnchorPoint = Vector2.new(0, 0)
			p.Position = UDim2.new(0, links, 1, -62 - gesamt)
		end
		-- nie über den rechten Bildschirmrand
		naviPilleBreite = math.max(math.min(naviPilleBreite, vp.X - links - 16), 120)
		setzeNaviPilleBreite(p.Size.X.Offset)
	end
end

----------------------------------------------------------------------
-- Große Karte
----------------------------------------------------------------------

local grossGui: ScreenGui? = nil
local abdunkeln: Frame? = nil
local panel: Frame? = nil
local panelSkala: UIScale? = nil
local sicht: Frame? = nil -- Ausschnitt, in dem die Weltebene liegt
local legende: ScrollingFrame? = nil
local grossOffen = false
local wechselNummer = 0 -- verhindert, dass alte Tweens nach schnellem Umschalten etwas ändern

-- Ansicht der großen Karte: Mitte in Weltkoordinaten und Zoom in Pixel pro Stud
local ansicht =
	{ x = 0, z = -350, zoom = 0.3, zielX = nil :: number?, zielZ = nil :: number?, zielZoom = nil :: number? }
local MAX_ZOOM = 1.6
local ziehen: InputObject? = nil
local letzteZiehPos: Vector3? = nil
-- Ein Druck auf die Karte, der vielleicht ein Klick wird: Start (x, y), letzte Lage, Weg, Zeit
local klick: { eingabe: InputObject, x: number, y: number, lx: number, ly: number, weg: number, zeit: number }? = nil
local hilfe: TextLabel? = nil
local jobKnoepfe: { TextButton } = {} -- Job-Knöpfe in der Titelzeile (nur ohne Legende)
local pinchStartZoom = 0.3

-- Größe des Ausschnitts in Pixeln (ohne die Öffnen-Animation herausgerechnet)
local function sichtGroesse(): Vector2
	local s = sicht
	local g = if s then s.AbsoluteSize else Vector2.new(0, 0)
	if g.X < 10 or g.Y < 10 then
		local kamera = Workspace.CurrentCamera
		local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
		g = Vector2.new(math.max(vp.X - 60, 100), math.max(vp.Y - 110, 100))
	end
	local skala = if panelSkala then panelSkala.Scale else 1
	return g / math.max(skala, 0.1)
end

local function minZoom(): number
	local g = sichtGroesse()
	return math.max(math.min(g.X, g.Y) / KARTE.groesse, 0.05)
end

-- Wo darf die Mitte bei diesem Zoom liegen, damit nur die Welt zu sehen ist? (x von, x bis, z von,
-- z bis; ist die Welt schmaler als die Sicht, bleibt sie in der Mitte)
local function mittenGrenzen(zoom: number): (number, number, number, number)
	local zm = math.clamp(zoom, minZoom(), MAX_ZOOM)
	local g = sichtGroesse()
	local halbX = math.min(g.X / 2 / zm, KARTE.groesse / 2)
	local halbZ = math.min(g.Y / 2 / zm, KARTE.groesse / 2)
	return KARTE.x0 + halbX, KARTE.x0 + KARTE.groesse - halbX, KARTE.z0 + halbZ, KARTE.z0 + KARTE.groesse - halbZ
end

-- Mitte (x, z) so begrenzen, dass bei diesem Zoom nur die Welt zu sehen ist
local function begrenzteMitte(x: number, z: number, zoom: number): (number, number)
	local xa, xb, za, zb = mittenGrenzen(zoom)
	return math.clamp(x, xa, xb), math.clamp(z, za, zb)
end

-- Ansicht innerhalb der Welt halten
local function begrenzeAnsicht()
	ansicht.zoom = math.clamp(ansicht.zoom, minZoom(), MAX_ZOOM)
	ansicht.x, ansicht.z = begrenzteMitte(ansicht.x, ansicht.z, ansicht.zoom)
end

-- Zoomen um einen Bildschirmpunkt (der Punkt unter der Maus bleibt stehen)
local function zoomeUm(faktor: number, bildschirm: Vector2?)
	local s = sicht
	if not s then
		return
	end
	ansicht.zielX, ansicht.zielZ, ansicht.zielZoom = nil, nil, nil
	local alt = ansicht.zoom
	local neuZoom = math.clamp(alt * faktor, minZoom(), MAX_ZOOM)
	if bildschirm then
		local skala = if panelSkala then math.max(panelSkala.Scale, 0.1) else 1
		local rel = (bildschirm - s.AbsolutePosition - s.AbsoluteSize / 2) / skala
		-- Weltpunkt unter dem Zeiger vorher = nachher
		ansicht.x += rel.X / alt - rel.X / neuZoom
		ansicht.z += rel.Y / alt - rel.Y / neuZoom
	end
	ansicht.zoom = neuZoom
	begrenzeAnsicht()
end

-- Sanft zu einem Ort fliegen. Das Flugziel wird wie die Ansicht begrenzt (ein Ort am Weltrand
-- kann nicht in die Mitte rücken), sonst würde der Flug nie fertig.
local function fliegeZu(x: number, z: number, zoom: number?)
	local zielZoom = zoom or math.max(ansicht.zoom, 0.8)
	ansicht.zielX, ansicht.zielZ = begrenzteMitte(x, z, zielZoom)
	ansicht.zielZoom = zielZoom
end

-- Runder Knopf mit Zeichen
local function rundKnopf(parent: Instance, text: string, farbe: Color3, groesse: number): TextButton
	local k = neu("TextButton", {
		BackgroundColor3 = farbe,
		Size = UDim2.fromOffset(groesse, groesse),
		Font = Enum.Font.FredokaOne,
		Text = text,
		TextSize = math.floor(groesse * 0.55),
		TextColor3 = rgb(255, 255, 255),
		AutoButtonColor = true,
		ZIndex = 30,
	}, parent)
	rund(k)
	kontur(k, rgb(255, 255, 255), 2.5, 0, true)
	return k
end

-- Funktionen rund um die Auswahl auf der großen Karte. Sie stehen weiter unten (sie brauchen die
-- Lage des Spielers); Knöpfe und Legende rufen sie über diese Tabelle auf.
local Wahl: any = {}

-- Infokarte zur Auswahl: Abzeichen mit Symbol, Titel, ein bis zwei Zeilen, Entfernung, Knopf
-- "🧭 Hinführen" und ein kleines ✕. Die Lage setzt ordneInfokarteAn (je nach Bildschirm).
local info: any = nil

local function baueInfokarte(p: Frame)
	local rahmen = neu("Frame", {
		Name = "Infokarte",
		AnchorPoint = Vector2.new(0.5, 1),
		BackgroundColor3 = rgb(255, 255, 255),
		BackgroundTransparency = 0.04,
		Size = UDim2.fromOffset(380, 112),
		Active = true,
		Visible = false,
		ZIndex = 31,
	}, p)
	rund(rahmen, UDim.new(0, 16))
	kontur(rahmen, FARBEN.Minze, 3, 0, true)
	local abzeichen = neu("Frame", {
		Name = "Abzeichen",
		AnchorPoint = Vector2.new(0, 0),
		BackgroundColor3 = FARBEN.Job,
		Size = UDim2.fromOffset(44, 44),
		ZIndex = 32,
	}, rahmen)
	rund(abzeichen)
	local abzeichenRand = kontur(abzeichen, rgb(255, 255, 255), 2.5)
	local symbol = schrift(abzeichen, {
		Name = "Symbol",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.7, 0.7),
		TextScaled = true,
		Text = "📍",
		ZIndex = 33,
	})
	local tag = schrift(rahmen, {
		Name = "JobTag",
		BackgroundColor3 = FARBEN.JobDunkel,
		BackgroundTransparency = 0,
		Size = UDim2.fromOffset(34, 14),
		TextSize = 11,
		Text = "JOB",
		Visible = false,
		ZIndex = 33,
	})
	rund(tag)
	local function zeile(name: string, farbe: Color3): TextLabel
		return schrift(rahmen, {
			Name = name,
			TextScaled = true,
			TextColor3 = farbe,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = "",
			ZIndex = 32,
		})
	end
	local titel = zeile("Titel", FARBEN.Text)
	local zeile1 = zeile("Zeile1", FARBEN.TextGrau)
	local zeile2 = zeile("Zeile2", FARBEN.TextGrau)
	local abstand = zeile("Abstand", FARBEN.MinzeDunkel)

	-- Hauptknopf: Fläche ohne Text, die Schrift (weiß mit dunklem Rand) liegt als Kind darin
	local knopf = neu("TextButton", {
		Name = "Hinfuehren",
		BackgroundColor3 = FARBEN.Minze,
		Size = UDim2.fromOffset(160, 32),
		Text = "",
		AutoButtonColor = true,
		ZIndex = 33,
	}, rahmen)
	rund(knopf)
	kontur(knopf, rgb(255, 255, 255), 2, 0, true)
	local knopfText = schrift(knopf, {
		Name = "Schrift",
		Size = UDim2.fromScale(1, 1),
		TextSize = 16,
		Text = "🧭 Hinführen",
		ZIndex = 34,
	})
	kontur(knopfText, FARBEN.SchriftRand, 2, 0.1)
	knopf.Activated:Connect(function()
		Wahl.hinfuehren()
	end)

	-- ✕ mit unsichtbarer 44-Pixel-Fläche
	local zu = neu("TextButton", {
		Name = "Zu",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(44, 44),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 35,
	}, rahmen)
	local zeichen = schrift(zu, {
		Name = "Zeichen",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = FARBEN.RahmenHell,
		BackgroundTransparency = 0,
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(24, 24),
		TextSize = 14,
		TextColor3 = FARBEN.Text,
		Text = "",
		ZIndex = 36,
	})
	rund(zeichen)
	zeichneX(zeichen, { groesse = 11, dicke = 2.5, farbe = FARBEN.Text, randSichtbarkeit = 1 })
	zu.Activated:Connect(function()
		klang("Klick")
		Wahl.aufheben()
	end)

	info = {
		rahmen = rahmen,
		abzeichen = abzeichen,
		abzeichenRand = abzeichenRand,
		symbol = symbol,
		tag = tag,
		titel = titel,
		zeile1 = zeile1,
		zeile2 = zeile2,
		abstand = abstand,
		knopf = knopf,
		knopfText = knopfText,
		zu = zu,
		modus = "",
	}
end

-- Schrift einer Textzeile der Infokarte: feste Größe, solange der Text passt (TextScaled würde
-- kurze Texte riesig machen), sonst TextScaled, damit nichts abgeschnitten wird.
local INFO_SCHRIFT = { titel = 18, zeile1 = 14, zeile2 = 14, abstand = 15 }
local function passeInfoSchrift(label: TextLabel, groesse: number)
	local w, h = label.Size.X.Offset, label.Size.Y.Offset
	local g = math.min(groesse, h)
	local zeilen = 1
	if label.TextWrapped then
		zeilen = math.max(1, math.floor(h / (g * 1.2)))
	end
	local skaliert = textBreite(label.Text, g) > w * zeilen * 0.92
	if label.TextSize ~= g then
		label.TextSize = g
	end
	if label.TextScaled ~= skaliert then
		label.TextScaled = skaliert
	end
end

-- Lage der Teile in der Infokarte. modus: "unten" (normal, 380 breit), "seite" (anstelle der
-- Legende, hochkant) oder "kompakt" (niedrige Bildschirme ohne Legende, 76 hoch).
-- Kein UIListLayout: alles bekommt feste Plätze.
local function legeInfokarte(modus: string, breite: number, hoehe: number, mitKnopf: boolean, istJob: boolean)
	local k = info
	if not k then
		return
	end
	local B, H = breite, hoehe
	local function setze(obj: GuiObject, x: number, y: number, w: number, h: number)
		obj.Position = UDim2.fromOffset(x, y)
		obj.Size = UDim2.fromOffset(math.max(w, 1), math.max(h, 1))
	end
	k.rahmen.Size = UDim2.fromOffset(B, H)
	k.tag.Visible = istJob
	k.knopf.Visible = mitKnopf
	if modus == "seite" then
		setze(k.abzeichen, 10, 10, 40, 40)
		setze(k.titel, 58, 12, B - 58 - 34, 20)
		setze(k.tag, 58, 35, 34, 14)
		-- je zwei Zeilen zu 14 px; die zweite nur, wenn darunter noch Platz für Abstand und Knopf ist
		setze(k.zeile1, 10, 56, B - 20, 34)
		setze(k.zeile2, 10, 92, B - 20, 34)
		k.zeile1.TextWrapped = true
		k.zeile2.TextWrapped = true
		k.zeile2.Visible = H >= 200
		setze(k.abstand, 10, H - 12 - 34 - 24, B - 20, 18)
		setze(k.knopf, 10, H - 12 - 34, B - 20, 34)
		k.zu.Position = UDim2.fromOffset(B - 18, 18)
	elseif modus == "kompakt" then
		setze(k.abzeichen, 10, 8, 36, 36)
		setze(k.tag, 11, 47, 34, 14)
		setze(k.titel, 54, 6, B - 54 - 34, 20)
		setze(k.zeile1, 54, 26, B - 54 - 12, 13)
		k.zeile1.TextWrapped = false
		k.zeile2.Visible = false
		local knopfB = if mitKnopf then 148 else 0
		setze(k.abstand, 54, 47, B - 54 - 12 - knopfB, 16)
		setze(k.knopf, B - 10 - 140, H - 6 - 30, 140, 30)
		k.zu.Position = UDim2.fromOffset(B - 18, 18)
	else
		setze(k.abzeichen, 12, 10, 44, 44)
		setze(k.tag, 17, 58, 34, 14)
		setze(k.titel, 68, 9, B - 68 - 40, 24)
		setze(k.zeile1, 68, 34, B - 68 - 12, 16)
		setze(k.zeile2, 68, 51, B - 68 - 12, 16)
		k.zeile1.TextWrapped = false
		k.zeile2.TextWrapped = false
		k.zeile2.Visible = true
		local knopfB = if mitKnopf then 172 else 0
		setze(k.abstand, 68, H - 12 - 26, B - 68 - 12 - knopfB, 20)
		setze(k.knopf, B - 12 - 160, H - 12 - 32, 160, 32)
		k.zu.Position = UDim2.fromOffset(B - 20, 20)
	end
	for name, groesse in INFO_SCHRIFT do
		passeInfoSchrift(k[name], groesse)
	end
end

local function baueGrosseKarte(gui: ScreenGui, schliessen: () -> ())
	local dunkel = neu("Frame", {
		Name = "Abdunkeln",
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.Dunkel,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Active = true,
		Visible = false,
	}, gui)
	abdunkeln = dunkel

	local p = neu("Frame", {
		Name = "Fenster",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.RahmenHell,
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -36, 1, -36),
		ZIndex = 2,
	}, dunkel)
	rund(p, UDim.new(0, 22))
	kontur(p, rgb(255, 255, 255), 3)
	verlauf(p, rgb(232, 244, 255), FARBEN.RahmenHell)
	panel = p
	panelSkala = neu("UIScale", { Scale = 0.85 }, p)

	local titel = schrift(p, {
		Name = "Titel",
		Position = UDim2.fromOffset(20, 10),
		Size = UDim2.new(1, -90, 0, 40),
		TextSize = 28,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "🗺️ Weltkarte",
		ZIndex = 3,
	})
	kontur(titel, FARBEN.SchriftRand, 2.5, 0)

	local zu = rundKnopf(p, "", FARBEN.Nord, 40)
	zu.Name = "Schliessen"
	zeichneX(zu, { groesse = 17 })
	zu.AnchorPoint = Vector2.new(1, 0)
	zu.Position = UDim2.new(1, -12, 0, 10)
	zu.Activated:Connect(schliessen)
	-- Solange die Karte offen ist, ist die Maus frei (auch in der Ich-Perspektive)
	sicher(zu, "Modal", true)

	-- Ausschnitt mit der Weltebene
	local s = neu("Frame", {
		Name = "Sicht",
		BorderSizePixel = 0,
		BackgroundColor3 = FARBEN.Tief,
		Position = UDim2.fromOffset(14, 60),
		Size = UDim2.new(1, -28, 1, -74),
		ClipsDescendants = true,
		Active = true,
		ZIndex = 3,
	}, p)
	kontur(s, rgb(255, 255, 255), 3)
	sicht = s
	local meer = neu("Frame", {
		Name = "Meer",
		BorderSizePixel = 0,
		BackgroundColor3 = rgb(255, 255, 255),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
	}, s)
	verlauf(meer, rgb(132, 190, 238), FARBEN.Tief)

	-- Zoom-Knöpfe und "zu mir"
	local knoepfe = neu("Frame", {
		Name = "Knoepfe",
		AnchorPoint = Vector2.new(1, 1),
		BackgroundTransparency = 1,
		Position = UDim2.new(1, -10, 1, -10),
		Size = UDim2.fromOffset(44, 144),
		ZIndex = 30,
	}, s)
	neu("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
	}, knoepfe)
	local plus = rundKnopf(knoepfe, "+", FARBEN.RahmenBlau, 42)
	plus.LayoutOrder = 1
	plus.Activated:Connect(function()
		zoomeUm(1.4, nil)
	end)
	local minus = rundKnopf(knoepfe, "−", FARBEN.RahmenBlau, 42)
	minus.LayoutOrder = 2
	minus.Activated:Connect(function()
		zoomeUm(1 / 1.4, nil)
	end)
	local ich = rundKnopf(knoepfe, "◎", FARBEN.Glibb, 42)
	ich.LayoutOrder = 3
	ich.Activated:Connect(function()
		local f = figur
		if f then
			local pos = f.Position
			fliegeZu(KARTE.x0 + pos.X.Scale * KARTE.groesse, KARTE.z0 + pos.Y.Scale * KARTE.groesse, 0.9)
		end
	end)

	local h = schrift(s, {
		Name = "Hilfe",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -10),
		Size = UDim2.new(1, -80, 0, 18),
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTransparency = 0.05,
		Text = if istTouch
			then "Tippen: Ziel wählen  ·  Wischen: verschieben  ·  Zwei Finger: zoomen"
			else "Klicken: Ziel wählen  ·  Ziehen: verschieben  ·  Mausrad: zoomen  ·  M: schließen",
		ZIndex = 30,
	})
	kontur(h, FARBEN.SchriftRand, 2, 0.1)
	hilfe = h

	-- Legende: oben die Jobs, darunter alle anderen Orte. Ein Klick fliegt dorthin und wählt aus.
	local jobs, orte = {}, {}
	for _, ort in orteListe do
		table.insert(if ort.job then jobs else orte, ort)
	end
	local l = neu("ScrollingFrame", {
		Name = "Legende",
		AnchorPoint = Vector2.new(1, 0),
		BorderSizePixel = 0,
		BackgroundColor3 = rgb(255, 255, 255),
		BackgroundTransparency = 0.15,
		Position = UDim2.new(1, -14, 0, 60),
		Size = UDim2.new(0, 210, 1, -74),
		-- 16 Polster + je Überschrift 26 + 4, je Eintrag 30 + 4 (+ 8 Abstand vor "Orte")
		CanvasSize = UDim2.fromOffset(0, 16 + (if #jobs > 0 then 30 + 8 else 0) + 30 + #orteListe * 34),
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = FARBEN.RahmenBlau,
		ZIndex = 3,
	}, p)
	rund(l, UDim.new(0, 14))
	legende = l
	neu("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, l)
	neu("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 12),
	}, l)
	local reihe = 0
	local function ueberschrift(text: string, abstandOben: number)
		reihe += 1
		local kopf = schrift(l, {
			Size = UDim2.new(1, 0, 0, 26 + abstandOben),
			TextSize = 20,
			TextColor3 = FARBEN.SchriftRand,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Bottom,
			Text = text,
			LayoutOrder = reihe,
			ZIndex = 4,
		})
		kopf.Name = "Kopf"
	end
	local function eintrag(ort)
		reihe += 1
		local istJob = ort.job ~= nil
		local knopf = neu("TextButton", {
			Name = "Eintrag",
			BackgroundColor3 = if istJob then FARBEN.JobHell else FARBEN.RahmenHell,
			Size = UDim2.new(1, 0, 0, 30),
			Text = "",
			AutoButtonColor = true,
			LayoutOrder = reihe,
			ZIndex = 4,
		}, l)
		rund(knopf, UDim.new(0, 10))
		schrift(knopf, {
			Position = UDim2.fromOffset(4, 3),
			Size = UDim2.fromOffset(24, 24),
			TextScaled = true,
			Text = ort.symbol,
			ZIndex = 5,
		})
		schrift(knopf, {
			Position = UDim2.fromOffset(34, 0),
			Size = UDim2.new(1, -38, 1, 0),
			TextSize = 15,
			TextColor3 = FARBEN.SchriftRand,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = if istJob then JOB_INFO[ort.job].titel else ort.name,
			ZIndex = 5,
		})
		knopf.Activated:Connect(function()
			fliegeZu(ort.x, ort.z, nil)
			Wahl.waehleOrt(ort)
		end)
	end
	if #jobs > 0 then
		ueberschrift("💼 Jobs", 0)
		for _, ort in jobs do
			eintrag(ort)
		end
	end
	ueberschrift("📍 Orte", if #jobs > 0 then 8 else 0)
	for _, ort in orte do
		eintrag(ort)
	end

	-- Job-Knöpfe in der Titelzeile: auf schmalen Bildschirmen fehlt die Legende, so findet man die
	-- Jobs trotzdem mit einem Tipp (fliegt hin und wählt aus). Lage: ordneGrosseKarteAn.
	for _, ort in jobs do
		local text = ort.symbol .. " " .. JOB_INFO[ort.job].kurz
		local chip = neu("TextButton", {
			Name = "JobChip",
			BackgroundColor3 = FARBEN.Job,
			Size = UDim2.fromOffset(math.floor(textBreite(text, 15) + 22), 34),
			Font = Enum.Font.FredokaOne,
			Text = text,
			TextSize = 15,
			TextColor3 = FARBEN.Dunkel,
			AutoButtonColor = true,
			Visible = false,
			ZIndex = 3,
		}, p)
		-- Langer und kurzer Text: Passen nicht alle Knöpfe mit Text, zeigen alle nur ihr Symbol (ordneGrosseKarteAn)
		chip:SetAttribute("TextLang", text)
		chip:SetAttribute("BreiteLang", math.floor(textBreite(text, 15) + 22))
		chip:SetAttribute("TextKurz", ort.symbol)
		rund(chip)
		kontur(chip, rgb(255, 255, 255), 2, 0, true)
		chip.Activated:Connect(function()
			fliegeZu(ort.x, ort.z, nil)
			Wahl.waehleOrt(ort)
		end)
		table.insert(jobKnoepfe, chip)
	end

	baueInfokarte(p)

	-- Ziehen mit Maus oder Finger; ein kurzer Druck ohne Bewegung ist ein Klick (Auswahl, siehe
	-- verbindeEingaben). Drücke auf den Knöpfen oder der Infokarte tun hier beides nicht. Das wird
	-- über die Rechtecke geprüft, weil Roblox Eingaben über Knöpfen nicht immer zurückhält.
	s.InputBegan:Connect(function(eingabe: InputObject)
		local t = eingabe.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			local x, y = eingabe.Position.X, eingabe.Position.Y
			if Wahl.istGesperrt(x, y) then
				return
			end
			local laufend = klick
			if
				laufend
				and laufend.eingabe ~= eingabe
				and t == Enum.UserInputType.Touch
				and laufend.eingabe.UserInputType == Enum.UserInputType.Touch
			then
				klick = nil -- zweiter Finger: Zoomen, kein Klick
			else
				klick = { eingabe = eingabe, x = x, y = y, lx = x, ly = y, weg = 0, zeit = kartenUhr }
			end
			ziehen = eingabe
			letzteZiehPos = eingabe.Position
			-- Das Kind übernimmt die Karte: kein Flug mehr und auch kein späteres Freischieben der
			-- Auswahl (machePlatz würde sonst gegen den Finger ziehen und nach dem Loslassen
			-- zurückspringen). Ein Klick wählt danach neu aus und prüft dabei selbst wieder.
			ansicht.zielX, ansicht.zielZ, ansicht.zielZoom = nil, nil, nil
			Wahl.platzPruefen = false
		end
	end)
end

-- Legende auf schmalen Bildschirmen ausblenden, damit die Karte Platz hat
local function ordneGrosseKarteAn()
	local s, l = sicht, legende
	if not (s and l) then
		return
	end
	local kamera = Workspace.CurrentCamera
	local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
	local breit = vp.X - 36 >= 700
	l.Visible = breit
	s.Size = if breit then UDim2.new(1, -28 - 224, 1, -74) else UDim2.new(1, -28, 1, -74)

	-- Hilfezeile: passt sie nicht in eine Zeile, wird die Schrift kleiner
	local h = hilfe
	if h then
		local platz = (vp.X - 36 - 28 - (if breit then 224 else 0)) - 80
		h.TextScaled = textBreite(h.Text, 14) > platz
	end

	-- Job-Knöpfe in der Titelzeile, nur ohne Legende und wenn rechts vom Titel genug Platz ist.
	-- Passen nicht alle mit Text, zeigen alle nur ihr Symbol (34 x 34).
	local x = 214
	local rechts = vp.X - 36 - 64
	local function breite(chip: TextButton): number
		local b = chip:GetAttribute("BreiteLang")
		return if type(b) == "number" then b else chip.Size.X.Offset
	end
	local summe = 0
	for _, chip in jobKnoepfe do
		summe += breite(chip) + 6
	end
	local kurz = x + summe - 6 > rechts
	for _, chip in jobKnoepfe do
		local b = if kurz then 34 else breite(chip)
		local text = chip:GetAttribute(if kurz then "TextKurz" else "TextLang")
		if type(text) == "string" then
			chip.Text = text
		end
		chip.Size = UDim2.fromOffset(b, 34)
		chip.Position = UDim2.fromOffset(x, 13)
		chip.Visible = not breit and x + b <= rechts
		x += b + 6
	end
end

----------------------------------------------------------------------
-- Pro Frame aktualisieren
----------------------------------------------------------------------

local Welt = nil -- das geladene Weltkarte-Modul
local bereit = false
local zielPos: Vector3? = nil -- Kurier-Ziel (Spieler-Attribut JobZielPos)
local letzteEbene = { x = math.huge, z = math.huge, groesse = -1 } -- zuletzt gesetzte Lage der Ebene
local zonenUhr = 0
local zonenName: string? = nil

-- Wo ist die eigene Figur und wohin schaut sie? (Fallback: Kamera, z. B. vor dem Spawnen)
local function spielerLage(): (Vector3?, Vector3?)
	local character = spieler.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	if wurzel and wurzel:IsA("BasePart") then
		return wurzel.Position, wurzel.CFrame.LookVector
	end
	local kamera = Workspace.CurrentCamera
	if kamera then
		return kamera.Focus.Position, kamera.CFrame.LookVector
	end
	return nil, nil
end

local function setzeInEbene(obj: GuiObject, x: number, z: number)
	obj.Position = UDim2.fromScale(anteilX(x), anteilZ(z))
end

-- Ebene nur verschieben, wenn sich wirklich etwas geändert hat (spart Neu-Layout)
local function legeEbene(groesse: number, x: number, z: number)
	local e = ebene
	if not e then
		return
	end
	if math.abs(groesse - letzteEbene.groesse) > 0.5 then
		e.Size = UDim2.fromOffset(groesse, groesse)
		letzteEbene.groesse = groesse
	end
	if math.abs(x - letzteEbene.x) >= 0.5 or math.abs(z - letzteEbene.z) >= 0.5 then
		e.Position = UDim2.fromOffset(x, z)
		letzteEbene.x, letzteEbene.z = x, z
	end
end

-- Auf der Minikarte am Rand festhalten: Liegt (x, z) weiter als `randPixel` Pixel von der Figur
-- entfernt, rückt der Punkt auf diesen Kreis. Gerechnet wird in Pixeln der Minikarte (auf dem Handy
-- ist sie kleiner), damit ein Abzeichen ganz im runden Ausschnitt bleibt.
-- Liefert die neue Lage und ob festgehalten wurde.
local function amMiniRand(x: number, z: number, pos: Vector3, randPixel: number): (number, number, boolean)
	local zoom = miniDurchmesser / KARTE.miniStuds
	local r = math.max(randPixel, 4) / math.max(zoom, 0.01)
	local dx, dz = x - pos.X, z - pos.Z
	local d = math.sqrt(dx * dx + dz * dz)
	if d > r then
		return pos.X + dx / d * r, pos.Z + dz / d * r, true
	end
	return x, z, false
end

-- Wegpunkt-Pin auf der Minikarte. Ohne Festhalten steht die Spitze auf dem Ziel, der runde Kopf
-- (Radius 15) mit dem Symbol 27 px darüber. Entschieden wird darum nach dem KOPF: Liegt er ganz im
-- Ausschnitt (innen vor dem Schattenrand), bleibt der Pin, wie er ist. Sonst rückt der Kopf auf
-- den Kreis, und die Spitze fällt weg. Damit er dabei nicht springt, beginnt er genau dort, wo der
-- freie Kopf gerade noch lag, und dreht sich auf den nächsten 27 Pixeln Entfernung in die echte
-- Richtung zum Ziel (sonst stünde er bei Zielen im Osten oder Westen merklich zu hoch).
-- Liefert die Lage (bei festgehaltenem Pin die Kopfmitte) und ob festgehalten wurde.
local PIN_KOPF = 27 -- Abstand Spitze - Kopfmitte in Pixeln (bauePin: 42 hoch, Kopf bei 15)
local function pinAmMiniRand(x: number, z: number, pos: Vector3): (number, number, boolean)
	local zoom = math.max(miniDurchmesser / KARTE.miniStuds, 0.01)
	local r = math.max(miniDurchmesser / 2 - 21, PIN_KOPF + 1)
	local px, pz = (x - pos.X) * zoom, (z - pos.Z) * zoom
	if px * px + (pz - PIN_KOPF) ^ 2 <= r * r then
		return x, z, false
	end
	local s = math.sqrt(px * px + pz * pz)
	local ux, uz = px / s, pz / s
	-- Entfernung (in Pixeln), bei der der freie Kopf in dieser Richtung den Kreis berührt:
	-- |(ux·s, uz·s - h)| = r  =>  s = h·uz + sqrt(h²·uz² - h² + r²)
	local h = PIN_KOPF
	local s0 = h * uz + math.sqrt(math.max(h * h * uz * uz - h * h + r * r, 0))
	local anteil = math.clamp(1 - (s - s0) / h, 0, 1)
	local kx, kz = px, pz - h * anteil
	local l = math.max(math.sqrt(kx * kx + kz * kz), 0.001)
	return pos.X + kx / l * r / zoom, pos.Z + kz / l * r / zoom, true
end

local function aktualisiereMini(pos: Vector3?)
	if not pos then
		return
	end
	local zoom = miniDurchmesser / KARTE.miniStuds
	local halb = miniDurchmesser / 2
	legeEbene(
		KARTE.groesse * zoom,
		math.floor(halb - (pos.X - KARTE.x0) * zoom + 0.5),
		math.floor(halb - (pos.Z - KARTE.z0) * zoom + 0.5)
	)
end

local function aktualisiereGross(dt: number)
	-- sanfter Flug zu einem Ort aus der Legende
	if ansicht.zielX and ansicht.zielZ then
		-- Ziel neu begrenzen (die Sicht kann sich während des Flugs ändern, z. B. beim Drehen). Auch den
		-- Ziel-Zoom: Wächst die Sicht, steigt minZoom, und ein Ziel-Zoom darunter wäre nie erreichbar
		-- (begrenzeAnsicht klemmt jedes Bild zurück), der Flug endete dann nie.
		if ansicht.zielZoom then
			ansicht.zielZoom = math.clamp(ansicht.zielZoom, minZoom(), MAX_ZOOM)
		end
		ansicht.zielX, ansicht.zielZ = begrenzteMitte(ansicht.zielX, ansicht.zielZ, ansicht.zielZoom or ansicht.zoom)
		local a = 1 - math.exp(-dt * 7)
		ansicht.x += (ansicht.zielX - ansicht.x) * a
		ansicht.z += (ansicht.zielZ - ansicht.z) * a
		if ansicht.zielZoom then
			ansicht.zoom += (ansicht.zielZoom - ansicht.zoom) * a
		end
		-- auch der Zoom muss angekommen sein (Flug zur selben Stelle mit anderem Zoom);
		-- ein Ziel außerhalb der Grenzen zählt als erreicht, sobald der Zoom an der Grenze steht
		-- Am Ende genau einrasten: zeigeBeide plant Ansichten, bei denen der Pin oft genau am Rand der
		-- Sicht oder der Infokarte steht. Ohne Einrasten blieben bis zu 0,3 % Zoom Rest, und Teile am Rand
		-- rückten 2 bis 3 px über die Kante. Der Rest ist so klein, dass der Sprung nicht auffällt.
		local zielZoom = ansicht.zielZoom
		local zoomFertig = zielZoom == nil or math.abs(zielZoom - ansicht.zoom) < 0.002 * zielZoom
		if math.abs(ansicht.zielX - ansicht.x) < 0.5 and math.abs(ansicht.zielZ - ansicht.z) < 0.5 and zoomFertig then
			ansicht.x, ansicht.z = ansicht.zielX, ansicht.zielZ
			if zielZoom then
				ansicht.zoom = zielZoom
			end
			ansicht.zielX, ansicht.zielZ, ansicht.zielZoom = nil, nil, nil
		end
	end
	begrenzeAnsicht()
	-- nicht, solange gezogen wird: dann bestimmt der Finger, wo die Karte steht
	if Wahl.platzPruefen and ansicht.zielX == nil and ziehen == nil then
		Wahl.platzPruefen = false
		Wahl.machePlatz()
	end
	local g = sichtGroesse()
	local zoom = ansicht.zoom
	local namenAn = zoom >= JOB_NAMEN_ZOOM
	if namenAn ~= jobNamenAn then
		jobNamenAn = namenAn
		for _, pille in jobNamen do
			pille.Visible = namenAn
		end
	end
	legeEbene(
		KARTE.groesse * zoom,
		math.floor(g.X / 2 - (ansicht.x - KARTE.x0) * zoom + 0.5),
		math.floor(g.Y / 2 - (ansicht.z - KARTE.z0) * zoom + 0.5)
	)
end

----------------------------------------------------------------------
-- Auswahl auf der großen Karte: Klick, Infokarte, "Hinführen"
----------------------------------------------------------------------

local auswahl: any = nil -- { art, id, name, symbol, x, z, job?, naviX?, naviZ?, zeile?, zeile2? }
local legendeVonKarteVersteckt = false -- Infokarte steht gerade anstelle der Legende
local jobArt: string? = nil -- Spieler-Attribut JobArt (welcher Job gerade läuft)
local infoTexte: { [string]: string } = {} -- zuletzt gesetzte Texte (nur Änderungen schreiben)

-- Entfernung als Text: wie Navi bzw. die Anzeige (0,28 m pro Stud, "1,2 km")
local function meterText(studs: number): string
	local ok, text = naviRuf("meterText", studs)
	if ok and type(text) == "string" then
		return text
	end
	local m = math.floor(studs * 0.28 + 0.5)
	if m < 1000 then
		return tostring(m) .. " m"
	end
	return (string.gsub(string.format("%.1f km", m / 1000), "%.", ","))
end

-- Bildschirmpunkt eines Weltpunkts auf der großen Karte (gleicher Raum wie InputObject.Position).
-- AbsolutePosition/-Size enthalten die UIScale der Öffnen-Animation, darum stimmt das auch dann.
local function bildPunkt(x: number, z: number): Vector2?
	local e = ebene
	if not e then
		return nil
	end
	local p, g = e.AbsolutePosition, e.AbsoluteSize
	return Vector2.new(p.X + anteilX(x) * g.X, p.Y + anteilZ(z) * g.Y)
end

-- Umkehrung: Weltpunkt unter einem Bildschirmpunkt (auf das Kartenquadrat begrenzt)
local function weltPunkt(px: number, py: number): (number, number)
	local e = ebene
	if not e then
		return 0, 0
	end
	local p, g = e.AbsolutePosition, e.AbsoluteSize
	local G = KARTE.groesse
	local x = KARTE.x0 + (px - p.X) / math.max(g.X, 1) * G
	local z = KARTE.z0 + (py - p.Y) / math.max(g.Y, 1) * G
	return math.clamp(x, KARTE.x0, KARTE.x0 + G), math.clamp(z, KARTE.z0, KARTE.z0 + G)
end

-- Liegt (x, y) auf einem sichtbaren GUI-Objekt (mit etwas Rand)?
local function liegtAuf(obj: GuiObject?, x: number, y: number, rand: number): boolean
	if not obj or not obj.Visible then
		return false
	end
	local p, g = obj.AbsolutePosition, obj.AbsoluteSize
	return x >= p.X - rand and x <= p.X + g.X + rand and y >= p.Y - rand and y <= p.Y + g.Y + rand
end

-- Drücke auf den Zoom-Knöpfen oder der Infokarte: weder ziehen noch auswählen
function Wahl.istGesperrt(x: number, y: number): boolean
	local s = sicht
	local knoepfe = if s then s:FindFirstChild("Knoepfe") else nil
	if liegtAuf(knoepfe :: GuiObject?, x, y, 4) then
		return true
	end
	return info ~= nil and liegtAuf(info.rahmen, x, y, 4)
end

-- Zone an (x, z) oder nil. naheSuchen: liegt der Punkt in keiner Zone (Hafen auf dem Steg vor der
-- Stadtinsel), die Zone in der Nähe nehmen (bis 64 Studs).
local function zoneBei(x: number, z: number, naheSuchen: boolean): any?
	local W = Welt
	if not W then
		return nil
	end
	local function zoneAn(px: number, pz: number): any?
		local ok, zone = pcall(W.zoneAn, px, pz)
		return if ok and type(zone) == "table" and type(zone.name) == "string" then zone else nil
	end
	local zone = zoneAn(x, z)
	if zone or not naheSuchen then
		return zone
	end
	for r = 8, 64, 8 do
		for k = 0, 15 do
			local w = k * math.pi / 8
			zone = zoneAn(x + math.cos(w) * r, z + math.sin(w) * r)
			if zone then
				return zone
			end
		end
	end
	return nil
end

-- Ist die Zone eine Insel (nur schwimmend erreichbar)?
local function istInsel(zone: any?): boolean
	local W = Welt
	if not (W and zone) then
		return false
	end
	for _, i in W.Inseln or {} do
		if i == zone then
			return true
		end
	end
	return false
end

-- Liegt (x, z) auf einem Gehweg aus Weltkarte.Wege (Steg, Hof)? Dort steht man trocken.
-- Ein Punkt auf der Karte liegt über Tage: gefragt wird mit der Geländehöhe, die Wege im Berg
-- (Bergwerk) unter dem Hang zählen dann nicht (im Vorbau schon, Weltkarte.wegGilt).
local function aufWeg(x: number, z: number): boolean
	local W = Welt
	if not (W and type(W.naechsterWeg) == "function") then
		return false
	end
	local okH, h = pcall(W.hoehe, x, z)
	local ok, weg = pcall(W.naechsterWeg, x, z, nil, if okH and type(h) == "number" then h else nil)
	return ok and weg ~= nil
end

-- Steht an (x, z) Wasser? W.wasserspiegel meldet in der Stadt nie Wasser, der Uferstreifen der
-- Stadtinsel liegt aber unter dem Meeresspiegel. Auf Stegen ist es trocken.
local function istWasser(x: number, z: number): boolean
	local W = Welt
	if not W or aufWeg(x, z) then
		return false
	end
	local okW, wasser = pcall(W.wasserspiegel, x, z)
	if okW and wasser ~= nil then
		return true
	end
	local okH, h = pcall(W.hoehe, x, z)
	return okH and type(h) == "number" and type(W.MEER) == "number" and h < W.MEER
end

-- In welchem Gebiet liegt (x, z)? Text für die Infokarte und ob man dorthin schwimmen muss.
local function gebietZeile(x: number, z: number): (string, boolean)
	local W = Welt
	if not W then
		return "Unterwegs", false
	end
	if istWasser(x, z) then
		return "auf dem Wasser", true
	end
	local zone = zoneBei(x, z, aufWeg(x, z))
	if zone then
		return IN_GEBIET[zone.name] or ("in " .. zone.name), istInsel(zone)
	end
	return "Unterwegs", false
end

local SCHWIMM_TEXT = "Schwimm hinüber! 🏊"

-- Steht der Spieler im selben Gebiet wie (x, z)? (dann braucht es keinen Schwimm-Hinweis)
local function spielerImGebiet(x: number, z: number): boolean
	local W = Welt
	local pos = spielerLage()
	if not W or not pos then
		return false
	end
	local ok1, a = pcall(W.zoneAn, x, z)
	local ok2, b = pcall(W.zoneAn, pos.X, pos.Z)
	return ok1 and ok2 and a ~= nil and a == b
end

-- Auswahl aus einem Ort der Legende bzw. Karte (Jobs werden zur Auswahl "Job")
function Wahl.ausOrt(ort: any): any
	if ort.job then
		local jobInfo = JOB_INFO[ort.job]
		return {
			art = "Job",
			id = ort.job,
			ortId = ort.id,
			name = jobInfo.titel,
			symbol = ort.symbol,
			x = ort.x,
			z = ort.z,
			job = ort.job,
		}
	end
	local a = { art = "Ort", id = ort.id, name = ort.name, symbol = ort.symbol, x = ort.x, z = ort.z }
	local W = Welt
	if ort.id == "Vulkangipfel" and W and W.Vulkan and typeof(W.Vulkan.strassenEnde) == "Vector3" then
		-- Die Mitte des Vulkans ist der Gelee-See im Krater: hingeführt wird zum Parkplatz am Ende
		-- der Vulkanstraße, von dort geht die Treppe hoch.
		local ende = W.Vulkan.strassenEnde
		a.naviX, a.naviZ = ende.X, ende.Z
		a.zeile = "Treppe hoch zum Kraterrand"
		return a
	end
	if ort.id == "Gleitschirm" and typeof(ort.navi) == "Vector3" then
		-- Die Rampe liegt oben an der Aussichtsplattform: hingeführt wird bis zum Parkplatz, dann die Treppe hoch
		a.naviX, a.naviZ = ort.navi.X, ort.navi.Z
		a.zeile = "Treppe hoch, dann an der Plattform zur Rampe"
		return a
	end
	-- Gebiet des Ortes (der Hafen liegt auf dem Steg vor der Stadtinsel: dann die Zone daneben).
	-- Ob Wasser unter der Ortsmarke steht, zählt nicht: Hafen und Baumhausdorf (Teich) erreicht man
	-- zu Fuß, Navi führt dorthin über Steg bzw. Scheibenweg.
	local zone = zoneBei(ort.x, ort.z, true)
	if zone and zone.name ~= ort.name then
		a.zeile = IN_GEBIET[zone.name] or ("in " .. zone.name)
	end
	-- Inseln: nur schwimmend erreichbar
	if istInsel(zone) and not spielerImGebiet(ort.x, ort.z) then
		if a.zeile then
			a.zeile2 = SCHWIMM_TEXT
		else
			a.zeile = SCHWIMM_TEXT
		end
	end
	return a
end

function Wahl.ausPunkt(x: number, z: number): any
	local text, schwimmen = gebietZeile(x, z)
	local a = { art = "Punkt", name = "Wegpunkt", symbol = "📍", x = x, z = z, zeile = text }
	if schwimmen and not spielerImGebiet(x, z) then
		a.zeile2 = SCHWIMM_TEXT
	end
	return a
end

function Wahl.ausJobZiel(): any?
	local ziel = zielPos
	if not ziel then
		return nil
	end
	local name = spieler:GetAttribute("JobZielName")
	local nr = spieler:GetAttribute("JobZiel")
	local symbol = spieler:GetAttribute("JobSymbol")
	local titel = if type(name) == "string" and name ~= ""
		then name
		elseif nr ~= nil then "Haus " .. tostring(nr)
		else "Job-Ziel"
	return {
		art = "JobZiel",
		name = titel,
		symbol = if type(symbol) == "string" and symbol ~= "" then symbol else "⭐",
		x = ziel.X,
		z = ziel.Z,
		zeile = "Ziel deines Jobs",
	}
end

-- Auswahl aus dem aktuellen Navi-Ziel (Pin oder Pille angeklickt)
function Wahl.ausZiel(z: any): any?
	if type(z) ~= "table" or type(z.x) ~= "number" or type(z.z) ~= "number" then
		return nil
	end
	if z.art == "JobZiel" then
		return Wahl.ausJobZiel()
	end
	for _, ort in orteListe do
		if (z.art == "Job" and ort.job ~= nil and ort.job == z.id) or (z.art == "Ort" and ort.id == z.id) then
			return Wahl.ausOrt(ort)
		end
	end
	local a = Wahl.ausPunkt(z.x, z.z)
	a.name = if type(z.name) == "string" then z.name else a.name
	a.symbol = if type(z.symbol) == "string" then z.symbol else a.symbol
	return a
end

-- Ist diese Auswahl das Ziel, zu dem Navi gerade führt?
function Wahl.istNaviZiel(a: any): boolean
	if not a then
		return false
	end
	local ok, z = naviRuf("ziel")
	if not ok or type(z) ~= "table" or z.art ~= a.art then
		return false
	end
	if a.art == "JobZiel" then
		return true
	end
	if a.id ~= nil then
		return z.id == a.id
	end
	local x, zz = a.naviX or a.x, a.naviZ or a.z
	return type(z.x) == "number" and type(z.z) == "number" and math.abs(z.x - x) < 2 and math.abs(z.z - zz) < 2
end

-- Text nur setzen, wenn er sich geändert hat
local function setzeText(schluessel: string, label: TextLabel, text: string)
	if infoTexte[schluessel] ~= text then
		infoTexte[schluessel] = text
		label.Text = text
		local groesse = INFO_SCHRIFT[schluessel]
		if groesse then
			passeInfoSchrift(label, groesse)
		end
	end
end

-- Infokarte unten über der Hilfezeile oder oben unter der Titelzeile (nicht als Seitenkarte).
-- ankerX und x: waagrechte Lage, meist mittig (0.5 und (0.5, versatz); mit Legende rückt sie nach
-- links), nach zeigeBeide auch am linken Rand (0 und (0, 22)).
local function infokarteLage(oben: boolean, ankerX: number, x: UDim): (Vector2, UDim2)
	if oben then
		return Vector2.new(ankerX, 0), UDim2.new(x.Scale, x.Offset, 0, 60 + 8)
	end
	return Vector2.new(ankerX, 1), UDim2.new(x.Scale, x.Offset, 1, -14 - 34)
end

-- Rechteck der Infokarte { links, oben, rechts, unten } in Pixeln der Sicht (ohne Skala), gerechnet
-- aus Anker, Lage und Größe statt aus AbsolutePosition: So stimmt es auch gleich nach dem Verschieben,
-- und zeigeBeide kann die andere Lage prüfen, ohne die Karte zu bewegen. Infokarte und Sicht liegen
-- beide im Fenster; die Sicht ist (1, -a, 1, -b) groß, das Fenster also um (a, b) größer als sie.
local function infokarteRechteck(anker: Vector2, lage: UDim2, groesse: UDim2): { number }?
	local s = sicht
	if not s then
		return nil
	end
	local g = sichtGroesse()
	local fw, fh = g.X - s.Size.X.Offset, g.Y - s.Size.Y.Offset
	local b, h = groesse.X.Offset, groesse.Y.Offset
	local l = lage.X.Scale * fw + lage.X.Offset - anker.X * b - s.Position.X.Offset
	local o = lage.Y.Scale * fh + lage.Y.Offset - anker.Y * h - s.Position.Y.Offset
	return { l, o, l + b, o + h }
end

-- Wo und wie groß steht die Infokarte? (siehe legeInfokarte)
function Wahl.ordneInfokarte()
	local k, l, a = info, legende, auswahl
	if not (k and a) then
		return
	end
	local g = sichtGroesse()
	local mitKnopf = holeNavi() ~= nil and typeof(Navi.setzeZiel) == "function"
	local legendeDa = (l ~= nil and l.Visible) or legendeVonKarteVersteckt
	local modus = if g.Y >= 300 then "unten" elseif legendeDa then "seite" else "kompakt"
	local r = k.rahmen
	if modus == "seite" then
		r.AnchorPoint = Vector2.new(1, 0)
		r.Position = UDim2.new(1, -14, 0, 60)
		legeInfokarte(modus, 210, math.floor(g.Y), mitKnopf, a.art == "Job")
		if l and l.Visible then
			l.Visible = false
			legendeVonKarteVersteckt = true
		end
	else
		local breite = math.floor(math.min(380, g.X - 132))
		local versatzX = if legendeDa then -112 else 0
		local oben = false
		if modus == "kompakt" then
			-- liegt die Auswahl in der unteren Hälfte, kommt die Karte nach oben
			local s = sicht
			local b = bildPunkt(a.x, a.z)
			if s and b then
				oben = b.Y > s.AbsolutePosition.Y + s.AbsoluteSize.Y / 2
			end
		end
		r.AnchorPoint, r.Position = infokarteLage(oben, 0.5, UDim.new(0.5, versatzX))
		legeInfokarte(modus, breite, if modus == "kompakt" then 76 else 112, mitKnopf, a.art == "Job")
		if legendeVonKarteVersteckt and l then
			l.Visible = true
			legendeVonKarteVersteckt = false
		end
	end
	k.modus = modus
end

-- Inhalt der Infokarte (Texte, Farben, Knopf). Läuft beim Auswählen und danach 10-mal pro Sekunde.
function Wahl.aktualisiereInfokarte()
	local k, a = info, auswahl
	if not (k and a) then
		return
	end
	local laeuft = Wahl.istNaviZiel(a)
	local zeile1, zeile2 = a.zeile or "", a.zeile2 or ""
	if a.art == "Job" then
		local jobInfo = JOB_INFO[a.job]
		zeile1 = jobInfo.text
		zeile2 = jobInfo.lohn or ""
		if jobArt == a.job then
			zeile2 = if jobInfo.lohn then "✓ Läuft gerade · " .. jobInfo.lohn else "✓ Läuft gerade"
		end
	end
	if laeuft then
		zeile1 = "🧭 Navigation läuft"
		zeile2 = "Schließ die Karte und folge den Pfeilen!"
	end
	-- Ohne Platz für Zeile 2 (kompakte Karte, schmale Seitenkarte) muss das Wichtige in Zeile 1:
	-- "✓ Läuft gerade" samt Lohn oder der Lohn allein ersetzt die Beschreibung, der Schwimm-Hinweis
	-- kommt dazu
	if k.modus == "kompakt" or (k.modus == "seite" and not k.zeile2.Visible) then
		if zeile2 == SCHWIMM_TEXT and zeile1 ~= SCHWIMM_TEXT then
			zeile1 = if zeile1 ~= "" then zeile1 .. " · " .. SCHWIMM_TEXT else SCHWIMM_TEXT
		elseif string.sub(zeile2, 1, #"✓") == "✓" then
			zeile1 = zeile2
		elseif a.art == "Job" and not laeuft and zeile2 ~= "" then
			-- Lohn statt Beschreibung: Was es gibt, ist für Kinder wichtiger als was zu tun ist
			-- (beides passt nicht in eine Zeile, und der Titel sagt schon, worum es geht)
			zeile1 = zeile2
		end
	end
	setzeText("titel", k.titel, a.name)
	setzeText("zeile1", k.zeile1, zeile1)
	setzeText("zeile2", k.zeile2, zeile2)
	setzeText("symbol", k.symbol, a.symbol or "📍")
	local pos = spielerLage()
	local abstand = ""
	if pos then
		local d = math.sqrt((a.x - pos.X) ^ 2 + (a.z - pos.Z) ^ 2)
		abstand = if d < 14 then "Du bist schon hier" else meterText(d) .. " entfernt"
	end
	setzeText("abstand", k.abstand, abstand)
	setzeText("knopf", k.knopfText, if laeuft then "Navigation beenden" else "🧭 Hinführen")
	local farbe = if laeuft then FARBEN.Beenden else FARBEN.Minze
	if k.knopf.BackgroundColor3 ~= farbe then
		k.knopf.BackgroundColor3 = farbe
	end
end

-- Farben des runden Abzeichens in der Infokarte je nach Art der Auswahl (Füllung, Ring)
local INFO_FARBEN = {
	Job = { FARBEN.Job, rgb(255, 255, 255) },
	Ort = { rgb(255, 255, 255), FARBEN.RahmenBlau },
	Punkt = { FARBEN.Minze, rgb(255, 255, 255) },
	JobZiel = { FARBEN.Stern, rgb(255, 255, 255) },
}

-- Etwas auswählen: Ring auf der Karte, Infokarte zeigen, leises Klicken
function Wahl.waehle(a: any)
	local k, ring = info, auswahlRing
	if not (a and k and ring and grossOffen) then
		return
	end
	auswahl = a
	infoTexte = {}
	ring.Visible = true
	setzeInEbene(ring, a.x, a.z)
	local farben = INFO_FARBEN[a.art] or INFO_FARBEN.Punkt
	k.abzeichen.BackgroundColor3 = farben[1]
	k.abzeichenRand.Color = farben[2]
	k.rahmen.Visible = true
	Wahl.ordneInfokarte()
	Wahl.aktualisiereInfokarte()
	-- liegt die Auswahl (nach einem laufenden Flug) unter der Infokarte, schiebt die Karte sie frei
	Wahl.platzPruefen = true
	klang("NaviAuswahl")
end

-- Auswahl unter der Infokarte? Dann die Karte senkrecht verschieben, bis sie in der Mitte des
-- größeren freien Streifens über oder unter der Infokarte liegt. Läuft einmal nach dem Auswählen,
-- sobald kein Flug mehr läuft (die Infokarte bleibt dabei, wo sie ist). Liegt die Auswahl ganz
-- außerhalb der Sicht (das Job-Ziel ist weitergesprungen; bei der Seitenkarte liegt "unter der
-- Karte" neben der Sicht), fliegt die Karte erst hin und prüft danach noch einmal.
function Wahl.machePlatz()
	local a, k, s, e = auswahl, info, sicht, ebene
	if not (a and k and s and e and k.rahmen.Visible) then
		return
	end
	local b = bildPunkt(a.x, a.z)
	local proStud = e.AbsoluteSize.X / KARTE.groesse
	if not b or proStud <= 0 then
		return
	end
	local rp, rg = k.rahmen.AbsolutePosition, k.rahmen.AbsoluteSize
	local sp, sg = s.AbsolutePosition, s.AbsoluteSize
	local rand = 26 * proStud / math.max(ansicht.zoom, 0.01) -- Ring-Radius in Bildschirm-Pixeln
	if b.X < sp.X or b.X > sp.X + sg.X or b.Y < sp.Y or b.Y > sp.Y + sg.Y then
		-- nur einmal: steht die Ansicht schon so nah wie möglich (Weltrand), nicht wieder fliegen
		local zx, zz = begrenzteMitte(a.x, a.z, ansicht.zoom)
		if math.abs(zx - ansicht.x) > 1 or math.abs(zz - ansicht.z) > 1 then
			fliegeZu(zx, zz, ansicht.zoom)
			Wahl.platzPruefen = true
		end
		return
	end
	if b.X < rp.X - rand or b.X > rp.X + rg.X + rand or b.Y < rp.Y - rand or b.Y > rp.Y + rg.Y + rand then
		return
	end
	local oben = rp.Y - sp.Y
	local unten = sp.Y + sg.Y - (rp.Y + rg.Y)
	local zielY = if oben >= unten then sp.Y + oben / 2 else rp.Y + rg.Y + unten / 2
	local zx, zz = begrenzteMitte(ansicht.x, ansicht.z - (zielY - b.Y) / proStud, ansicht.zoom)
	-- Am Weltrand kann die Karte nicht weit genug rücken (Schatzinsel ganz unten): dann kommt die
	-- Infokarte nach oben, wie auf kleinen Bildschirmen
	local neuY = b.Y - (zz - ansicht.z) * proStud
	if k.modus ~= "seite" and neuY >= rp.Y - rand and neuY <= rp.Y + rg.Y + rand then
		local r = k.rahmen
		if r.AnchorPoint.Y > 0.5 then
			r.AnchorPoint, r.Position = infokarteLage(true, r.AnchorPoint.X, r.Position.X)
		end
		return
	end
	fliegeZu(zx, zz, ansicht.zoom)
end

function Wahl.waehleOrt(ort: any)
	Wahl.waehle(Wahl.ausOrt(ort))
end

-- Auswahl aufheben: Ring und Infokarte weg, Legende wieder da
function Wahl.aufheben()
	auswahl = nil
	Wahl.platzPruefen = false
	if auswahlRing then
		auswahlRing.Visible = false
	end
	if info then
		info.rahmen.Visible = false
	end
	if legendeVonKarteVersteckt and legende then
		legende.Visible = true
	end
	legendeVonKarteVersteckt = false
end

-- Teile, die nach "Hinführen" zu sehen sein sollen: Weltpunkt und wie weit das Bild davon in
-- Pixeln nach links/rechts/oben/unten reicht (l, r, o, u). gewicht zählt, wenn es nicht ganz geht.
type SichtTeil = { x: number, z: number, l: number, r: number, o: number, u: number, gewicht: number }

-- Für eine Achse der Bereich der Ansichtsmitte, in dem alle Teile zwischen a und b (Pixel der Sicht)
-- liegen. Bildlage eines Weltpunkts p: halb + (p - mitte) * zoom. Ist der Bereich leer (von > bis),
-- passt der Inhalt bei diesem Zoom nicht; seine Mitte ist trotzdem die Lage, die ihn mittig zeigt.
local function mittenBereich(
	teile: { SichtTeil },
	alsX: boolean,
	a: number,
	b: number,
	halb: number,
	zoom: number
): (number, number)
	local von, bis = -math.huge, math.huge
	for _, t in teile do
		local p = if alsX then t.x else t.z
		local vor, nach = if alsX then t.l else t.o, if alsX then t.r else t.u
		bis = math.min(bis, p - (a + vor - halb) / zoom)
		von = math.max(von, p - (b - nach - halb) / zoom)
	end
	return von, bis
end

-- Freie Rechtecke ohne das Hindernis h (alle { links, oben, rechts, unten }): Ein Rechteck, das h
-- schneidet, zerfällt in die Teile links, rechts, über und unter h. Teile schmaler als minB oder
-- niedriger als minH fallen weg. zeigeBeide braucht zwei Listen: Für den Normalfall nur Rechtecke ab
-- 60x50 px (sonst gewinnt auf kleinen PC-Fenstern der hohe, schmale Streifen neben der Infokarte mit
-- seinem größeren Zoom, und die Route klebt am linken Rand). Für den Notfall zählen auch schmale
-- Streifen ab 12 px (ein Routenpunkt): wichtigeMitten legt den Spieler etwa in die 58 px links neben
-- der Infokarte oder knapp unter sie, wenn es anders nicht geht.
local function ohneHindernis(rechtecke: { { number } }, h: { number }, minB: number, minH: number): { { number } }
	local ergebnis = {}
	for _, f in rechtecke do
		if h[3] <= f[1] or h[1] >= f[3] or h[4] <= f[2] or h[2] >= f[4] then
			table.insert(ergebnis, f)
		else
			for _, t in
				{
					{ f[1], f[2], math.min(h[1], f[3]), f[4] },
					{ math.max(h[3], f[1]), f[2], f[3], f[4] },
					{ f[1], f[2], f[3], math.min(h[2], f[4]) },
					{ f[1], math.max(h[4], f[2]), f[3], f[4] },
				}
			do
				if t[3] - t[1] >= minB and t[4] - t[2] >= minH then
					table.insert(ergebnis, t)
				end
			end
		end
	end
	return ergebnis
end

-- Wie viel liegt bei dieser Ansicht unter einem Hindernis oder außerhalb der Sicht? Je Teil zählt der
-- verdeckte Anteil seines Bildes und, dreimal so viel, ob der Punkt selbst verdeckt ist. So gewinnt
-- im Notfall eine Ansicht, in der man Spieler und Ziel wenigstens noch sieht. Ist grenze angegeben,
-- hört die Rechnung auf, sobald die Summe darüber liegt (die Ansicht verliert dann sowieso).
local function verdeckt(
	teile: { SichtTeil },
	hindernisse: { { number } },
	mx: number,
	mz: number,
	zoom: number,
	g: Vector2,
	grenze: number?
): number
	-- (läuft im Notfall einige tausend Mal je Klick, darum ohne Hilfsfunktion und neue Tabellen)
	local gx, gy = g.X, g.Y
	local summe = 0
	for _, t in teile do
		local bx, by = gx / 2 + (t.x - mx) * zoom, gy / 2 + (t.z - mz) * zoom
		local l, r, o, u = bx - t.l, bx + t.r, by - t.o, by + t.u
		local flaeche = math.max((r - l) * (u - o), 1)
		-- was außerhalb der Sicht liegt
		local weg = flaeche
			- math.max(math.min(r, gx) - math.max(l, 0), 0) * math.max(math.min(u, gy) - math.max(o, 0), 0)
		local punktWeg = bx < 2 or by < 2 or bx > gx - 2 or by > gy - 2
		for _, h in hindernisse do
			local h1, h2, h3, h4 = h[1], h[2], h[3], h[4]
			if r > h1 and l < h3 and u > h2 and o < h4 then
				weg += (math.min(r, h3) - math.max(l, h1)) * (math.min(u, h4) - math.max(o, h2))
				punktWeg = punktWeg or (bx > h1 and bx < h3 and by > h2 and by < h4)
			end
		end
		summe += t.gewicht * (math.min(weg / flaeche, 1) + (if punktWeg then 3 else 0))
		if grenze and summe > grenze then
			return summe
		end
	end
	return summe
end

-- Lage der Infokarte mit ihren freien Rechtecken und Hindernissen (siehe zeigeBeide). frei: Rechtecke
-- ab 60x50 px für den Normalfall, freiKlein: auch schmale Streifen ab 12 px für den Notfall.
type SichtPlan = { lage: { any }, frei: { { number } }, freiKlein: { { number } }, hindernisse: { { number } } }

-- Mitten für den Notfall von zeigeBeide, wenn nicht alles in EIN freies Rechteck passt: Dann sollen
-- wenigstens die wichtigen Teile (wichtig, etwa Spieler, Ziel und Ring) ganz frei liegen, und zwar
-- jedes in irgendeinem freien Rechteck. Sie dürfen also auf verschiedenen Seiten der Infokarte
-- liegen, etwa der Spieler darüber und das Ziel daneben. Früher wurde nur die eine Mitte geprüft,
-- die den Inhalt mittig zeigt, und dabei lag oft gerade der Spieler unter der Infokarte, obwohl eine
-- andere Mitte beide frei gezeigt hätte. Für jede Lage der Infokarte und jeden Zoom ergeben sich
-- Kästen erlaubter Mitten { x von, x bis, z von, z bis } (Schnitt der Bereiche der einzelnen Teile
-- und der Weltgrenze). In jedem Kasten bekommt bewerte einige Mitten: Ecken, Kanten, die Mitte des
-- Kastens und die Lage, die dem mittig gezeigten Inhalt (teile) am nächsten ist.
local function wichtigeMitten(
	wichtig: { SichtTeil },
	teile: { SichtTeil },
	plaene: { SichtPlan },
	g: Vector2,
	kleinster: number,
	bewerte: (number, number, number, SichtPlan) -> ()
)
	local einzeln: { { SichtTeil } } = {}
	local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
	for _, t in wichtig do
		table.insert(einzeln, { t })
		x0, x1, z0, z1 = math.min(x0, t.x), math.max(x1, t.x), math.min(z0, t.z), math.max(z1, t.z)
	end
	if #einzeln == 0 then
		return
	end
	-- größer als so kann der Zoom nicht sein, wenn die wichtigen Teile alle zu sehen sein sollen
	local start = math.min(0.9, (g.X - 12) / math.max(x1 - x0, 1), (g.Y - 12) / math.max(z1 - z0, 1))
	start = math.max(start, kleinster)
	for _, plan in plaene do
		local zoom = start
		while true do
			local xa, xb, za, zb = mittenGrenzen(zoom)
			local kisten = { { xa, xb, za, zb } }
			for _, w in einzeln do
				local geschnitten = {}
				for _, f in plan.freiKlein do
					local lx, hx = mittenBereich(w, true, f[1], f[3], g.X / 2, zoom)
					local lz, hz = mittenBereich(w, false, f[2], f[4], g.Y / 2, zoom)
					for _, b in kisten do
						local k = { math.max(b[1], lx), math.min(b[2], hx), math.max(b[3], lz), math.min(b[4], hz) }
						local doppelt = k[1] > k[2] or k[3] > k[4]
						for _, n in geschnitten do
							if doppelt then
								break
							end
							-- schon in einem anderen Kasten enthalten (überlappende freie Rechtecke)
							doppelt = n[1] <= k[1] and n[2] >= k[2] and n[3] <= k[3] and n[4] >= k[4]
						end
						if not doppelt then
							table.insert(geschnitten, k)
						end
					end
				end
				kisten = geschnitten
				if #kisten == 0 then
					break
				end
			end
			if #kisten > 0 then
				-- die Mitte, die den ganzen Inhalt mittig in der Sicht zeigt
				local lx, hx = mittenBereich(teile, true, 0, g.X, g.X / 2, zoom)
				local lz, hz = mittenBereich(teile, false, 0, g.Y, g.Y / 2, zoom)
				local wx, wz = (lx + hx) / 2, (lz + hz) / 2
				for _, b in kisten do
					for _, mx in { math.clamp(wx, b[1], b[2]), b[1], (b[1] + b[2]) / 2, b[2] } do
						for _, mz in { math.clamp(wz, b[3], b[4]), b[3], (b[3] + b[4]) / 2, b[4] } do
							bewerte(mx, mz, zoom, plan)
						end
					end
				end
			end
			if zoom <= kleinster then
				break
			end
			zoom = math.max(zoom * 0.92, kleinster)
		end
	end
end

-- Ansicht so einpassen, dass Spieler, Ziel und die Route dazwischen zu sehen sind, und zwar weder
-- unter der Infokarte noch unter den Zoom-Knöpfen. Geprüft wird jeder freie Streifen um sie herum,
-- und zwar NACH dem Begrenzen auf die Welt: Am Weltrand kann die Karte nicht beliebig rücken, und
-- früher rutschte der Inhalt dann unter die Infokarte. Es gewinnt der größte Zoom, bei dem alles in
-- einen Streifen passt; dafür wird der Zoom bei Bedarf schrittweise kleiner. Die Infokarte darf dazu
-- die Seite wechseln (oben statt unten und umgekehrt, auch an den linken Rand); die jetzige Lage hat
-- etwas Vorrang, damit sie nicht grundlos springt. Passt es nirgends (lange Wege auf kleinen
-- Bildschirmen, wo die ganze Welt kaum höher als die Sicht ist), sollen wenigstens Spieler und Ziel
-- ganz frei liegen, auch auf verschiedenen Seiten der Infokarte, und dann möglichst viel von der
-- Route (Durchgang 2 mit wichtigeMitten).
local function zeigeBeide(x: number, z: number)
	local pos = spielerLage()
	if not pos then
		fliegeZu(x, z, nil)
		return
	end
	local teile: { SichtTeil } = {}
	local function teil(px: number, pz: number, quer: number, oben: number, unten: number, gewicht: number)
		table.insert(teile, { x = px, z = pz, l = quer, r = quer, o = oben, u = unten, gewicht = gewicht })
	end
	-- Spieler und Ziel zählen mehr als jede noch so lange Route (Gewicht 1 je Routenpunkt)
	teil(pos.X, pos.Z, 18, 18, 18, 1000) -- Figur (34 px)
	teil(x, z, 22, 44, 22, 1000) -- Pin (Kopf bis 42 px über dem Ziel) bzw. Stern, Auswahlring
	local a = auswahl
	local hatRing = a ~= nil and (math.abs(a.x - x) > 2 or math.abs(a.z - z) > 2)
	if a and hatRing then
		teil(a.x, a.z, 22, 22, 22, 500) -- Ring an der Auswahl, wenn Navi woanders hinführt (Vulkan)
	end
	-- die Route kann einen Bogen machen, z. B. über die Brücke
	local okZ, nz = naviRuf("zustand")
	if okZ and type(nz) == "table" and nz.aktiv == true and type(nz.route) == "table" then
		-- höchstens etwa 120 Punkte (gleichmäßig verteilt, mit dem letzten), damit die Suche unten
		-- auch bei langen Routen nur wenige Millisekunden braucht
		local n = #nz.route
		local schritt = math.max(1, math.ceil(n / 120))
		for i = 1, n, schritt do
			local p = nz.route[i]
			if type(p) == "table" and type(p.x) == "number" and type(p.z) == "number" then
				teil(p.x, p.z, 6, 6, 6, 1)
			end
		end
		local letzter = nz.route[n]
		if (n - 1) % schritt ~= 0 and type(letzter) == "table" and type(letzter.x) == "number" then
			if type(letzter.z) == "number" then
				teil(letzter.x, letzter.z, 6, 6, 6, 1)
			end
		end
	end
	local spanX, spanZ = 0, 0
	do
		local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
		for _, t in teile do
			x0, x1, z0, z1 = math.min(x0, t.x), math.max(x1, t.x), math.min(z0, t.z), math.max(z1, t.z)
		end
		spanX, spanZ = x1 - x0, z1 - z0
	end

	local g = sichtGroesse()
	local s, k = sicht, info
	local knoepfe = if s then s:FindFirstChild("Knoepfe") else nil
	local feste = {}
	if knoepfe and knoepfe:IsA("GuiObject") and knoepfe.Visible then
		-- unten rechts in der Sicht (baueGrosseKarte), 4 px Rand wie bei Wahl.istGesperrt
		local b, h = knoepfe.Size.X.Offset, knoepfe.Size.Y.Offset
		local r, u = g.X + knoepfe.Position.X.Offset, g.Y + knoepfe.Position.Y.Offset
		table.insert(feste, { r - b - 4, u - h - 4, r + 4, u + 4 })
	end

	-- Lagen der Infokarte, die in Frage kommen: { Anker, Lage, Vorrang, Wechsel, nur wenn nötig }
	local lagen = {}
	if k and k.rahmen.Visible then
		local r = k.rahmen
		local ax, px = r.AnchorPoint.X, r.Position.X
		local istOben = r.AnchorPoint.Y < 0.5
		table.insert(lagen, { r.AnchorPoint, r.Position, 1, false })
		if k.modus ~= "seite" then
			local anker, lage = infokarteLage(not istOben, ax, px)
			table.insert(lagen, { anker, lage, 1 / 1.15, true })
			-- Mittig lässt die Karte links und rechts nur schmale Streifen frei. An den linken Rand gerückt
			-- wird rechts ein breiter Streifen frei (dort stehen schon die Zoom-Knöpfe). Kompakt braucht
			-- es das oft. Am PC nur, wenn es mittig nicht ganz frei geht, etwa auf 800x600 vom Strand zum
			-- Vulkan, wo sonst der Spieler halb unter der Karte läge; sonst bliebe die Karte nicht an
			-- ihrer gewohnten Stelle. Zurück geht es dorthin (mit Legende wie in ordneInfokarte).
			local links = ax < 0.25
			local versatz = if k.modus == "unten" and legende and legende.Visible then -112 else 0
			local nax = if links then 0.5 else 0
			local npx = if links then UDim.new(0.5, versatz) else UDim.new(0, 14 + 8)
			local nurWennNoetig = k.modus == "unten" and not links
			for _, oben in { istOben, not istOben } do
				local anker, lage = infokarteLage(oben, nax, npx)
				table.insert(lagen, { anker, lage, 1 / 1.3, true, nurWennNoetig })
			end
		end
	else
		table.insert(lagen, { nil, nil, 1, false })
	end

	-- je Lage die freien Rechtecke und die Hindernisse (Infokarte mit 8 px Rand)
	local plaene = {}
	for _, lage in lagen do
		local hindernisse = table.clone(feste)
		local frei = { { 0, 0, g.X, g.Y } }
		local freiKlein = frei
		local karte = if lage[1] and k then infokarteRechteck(lage[1], lage[2], k.rahmen.Size) else nil
		if karte then
			table.insert(hindernisse, { karte[1] - 8, karte[2] - 8, karte[3] + 8, karte[4] + 8 })
		end
		for _, h in hindernisse do
			frei = ohneHindernis(frei, h, 60, 50)
			freiKlein = ohneHindernis(freiKlein, h, 12, 12)
		end
		table.insert(plaene, { lage = lage, frei = frei, freiKlein = freiKlein, hindernisse = hindernisse })
	end

	local kleinster = minZoom()
	local best = nil
	local besteWertung = -1
	-- Durchgang 1: Ansichten, in denen alles in einem freien Rechteck liegt (der größte Zoom gewinnt),
	-- zuerst ohne die Lagen, die nur wenn nötig in Frage kommen
	for runde = 1, 2 do
		if best then
			break
		end
		for _, plan in plaene do
			if (plan.lage[5] == true) ~= (runde == 2) then
				continue
			end
			for _, f in plan.frei do
				local w, h = f[3] - f[1], f[4] - f[2]
				-- größer als so kann der Zoom in diesem Rechteck sowieso nicht sein
				local zoom = math.min(0.9, (w - 12) / math.max(spanX, 1), (h - 12) / math.max(spanZ, 1))
				zoom = math.max(zoom, kleinster)
				while zoom * plan.lage[3] > besteWertung do
					local xa, xb, za, zb = mittenGrenzen(zoom)
					local lx, hx = mittenBereich(teile, true, f[1], f[3], g.X / 2, zoom)
					local lz, hz = mittenBereich(teile, false, f[2], f[4], g.Y / 2, zoom)
					local wx, wz = (lx + hx) / 2, (lz + hz) / 2 -- Inhalt mittig im Rechteck
					lx, hx, lz, hz = math.max(lx, xa), math.min(hx, xb), math.max(lz, za), math.min(hz, zb)
					if lx <= hx and lz <= hz then
						-- alles frei: das ist für dieses Rechteck der größte Zoom
						best = { math.clamp(wx, lx, hx), math.clamp(wz, lz, hz), zoom, plan.lage }
						besteWertung = zoom * plan.lage[3]
						break
					end
					if zoom <= kleinster then
						break
					end
					zoom = math.max(zoom * 0.92, kleinster)
				end
			end
		end
	end

	-- Durchgang 2 (Notfall, wenn nichts ganz frei passt). Jede Ansicht bekommt eine Stufe: 1, wenn
	-- Spieler, Ziel und Ring ganz frei liegen, 2, wenn Spieler und Ziel ganz frei liegen, sonst 3. Die
	-- kleinste Stufe gewinnt, darin die Ansicht mit den geringsten Kosten nach verdeckt (also am
	-- wenigsten Route verdeckt), bei gleichen Kosten der größere Zoom. Bewertet werden die Mitten von
	-- wichtigeMitten und je Rechteck und Zoom die Mitte, die den Inhalt im Rechteck mittig zeigt. Für
	-- Stufe 3 liefert wichtigeMitten außerdem knappe Ansichten, in denen nur die Punkte von Spieler und
	-- Ziel frei sind (6 px Rand wie ein Routenpunkt): Auf kleinen Handys ist bei langen Wegen manchmal
	-- kein Platz für die ganze Figur neben der Infokarte, und dann soll man sie lieber halb am Rand
	-- sehen als gar nicht. Dort entscheiden die Kosten, und mal ist eine knappe Ansicht besser, mal eine
	-- mittige (etwa die ganze Route zu sehen und nur ein Stück vom Pin-Kopf unter der Infokarte).
	if not best then
		local stufen: { { SichtTeil } } = { {}, {} }
		local knapp: { SichtTeil } = {}
		for _, t in teile do
			if t.gewicht >= 500 then
				table.insert(stufen[1], t)
			end
			if t.gewicht >= 1000 then
				table.insert(stufen[2], t)
				table.insert(knapp, { x = t.x, z = t.z, l = 6, r = 6, o = 6, u = 6, gewicht = t.gewicht })
			end
		end
		local besteStufe, besteKosten = math.huge, math.huge
		local function bewerte(mx: number, mz: number, zoom: number, plan: SichtPlan)
			local stufe = 3
			for i, wichtig in stufen do
				-- (nicht genau 0 wegen Rundung an den Rändern der freien Rechtecke)
				if verdeckt(wichtig, plan.hindernisse, mx, mz, zoom, g, 0.01) < 0.01 then
					stufe = i
					break
				end
			end
			if stufe > besteStufe then
				return
			end
			local grenze = if stufe == besteStufe then besteKosten else nil
			local kosten = verdeckt(teile, plan.hindernisse, mx, mz, zoom, g, grenze)
			local wertung = zoom * plan.lage[3]
			if stufe < besteStufe or kosten < besteKosten or (kosten == besteKosten and wertung > besteWertung) then
				best = { mx, mz, zoom, plan.lage }
				besteStufe, besteKosten, besteWertung = stufe, kosten, wertung
			end
		end
		-- zuerst die Mitten, bei denen die wichtigen Teile frei sind: Danach scheiden die anderen meist
		-- schon an der Stufe aus, ohne dass die ganze Route gerechnet wird
		wichtigeMitten(stufen[1], teile, plaene, g, kleinster, bewerte)
		if hatRing then
			wichtigeMitten(stufen[2], teile, plaene, g, kleinster, bewerte)
		end
		for _, plan in plaene do
			for _, f in plan.freiKlein do
				local zoom =
					math.min(0.9, (f[3] - f[1] - 12) / math.max(spanX, 1), (f[4] - f[2] - 12) / math.max(spanZ, 1))
				zoom = math.max(zoom, kleinster)
				while true do
					local xa, xb, za, zb = mittenGrenzen(zoom)
					local lx, hx = mittenBereich(teile, true, f[1], f[3], g.X / 2, zoom)
					local lz, hz = mittenBereich(teile, false, f[2], f[4], g.Y / 2, zoom)
					bewerte(math.clamp((lx + hx) / 2, xa, xb), math.clamp((lz + hz) / 2, za, zb), zoom, plan)
					if zoom <= kleinster then
						break
					end
					zoom = math.max(zoom * 0.92, kleinster)
				end
			end
		end
		if besteStufe > 2 then
			wichtigeMitten(knapp, teile, plaene, g, kleinster, bewerte)
		end
	end
	if not best then
		fliegeZu(x, z, nil)
		return
	end
	if best[4][4] and k then
		k.rahmen.AnchorPoint = best[4][1]
		k.rahmen.Position = best[4][2]
	end
	-- Die Ansicht ist schon so gewählt, dass die Auswahl frei liegt: machePlatz soll sie danach nicht
	-- mehr verschieben (das könnte den Spieler unter die Infokarte schieben)
	Wahl.platzPruefen = false
	fliegeZu(best[1], best[2], best[3])
end

-- Knopf "Hinführen" bzw. "Navigation beenden"
function Wahl.hinfuehren()
	local a = auswahl
	if not a then
		return
	end
	if Wahl.istNaviZiel(a) then
		naviRuf("beende", "abgebrochen")
	else
		local ziel = {
			art = a.art,
			id = a.id,
			name = a.name,
			symbol = a.symbol,
			x = a.naviX or a.x,
			z = a.naviZ or a.z,
		}
		local ok, erfolg = naviRuf("setzeZiel", ziel)
		if ok and erfolg ~= false then
			zeigeBeide(ziel.x, ziel.z)
		elseif ok and erfolg == false then
			-- Navi lehnt ab (z. B. das Job-Ziel ist inzwischen weg): Auswahl schließen statt nichts tun
			klang("Klick")
			Wahl.aufheben()
			return
		end
	end
	Wahl.aktualisiereInfokarte()
end

-- Was liegt unter dem Bildschirmpunkt (x, y)? Job- und Orts-Abzeichen, Job-Stern und Wegpunkt-Pin;
-- das nächste innerhalb des Trefferradius gewinnt. Sonst ein freier Wegpunkt.
function Wahl.treffer(x: number, y: number): any
	local radius = if istTouch then 30 else 24
	local bester, besterAbstand = nil, radius * radius
	local function pruefe(b: Vector2?, liefere: () -> any)
		if b then
			local d = (b.X - x) ^ 2 + (b.Y - y) ^ 2
			if d <= besterAbstand then
				bester, besterAbstand = liefere, d
			end
		end
	end
	for _, ort in orteListe do
		pruefe(bildPunkt(ort.x, ort.z), function()
			return Wahl.ausOrt(ort)
		end)
	end
	local s, ziel = stern, zielPos
	if s and s.Visible and ziel then
		pruefe(bildPunkt(ziel.X, ziel.Z), Wahl.ausJobZiel)
	end
	local p = pin
	if p and p.Visible then
		local ok, z = naviRuf("ziel")
		if ok and type(z) == "table" then
			local function ausPin()
				return Wahl.ausZiel(z)
			end
			-- Kopf und Spitze des Pins (der Kopf sitzt 15 von 42 Pixeln unter der Oberkante)
			local pp, pg = p.AbsolutePosition, p.AbsoluteSize
			pruefe(Vector2.new(pp.X + pg.X / 2, pp.Y + pg.Y * 15 / 42), ausPin)
			pruefe(Vector2.new(pp.X + pg.X / 2, pp.Y + pg.Y), ausPin)
		end
	end
	if bester then
		return bester()
	end
	-- "JOB"-Tag und Pille "Job: …" neben einem Abzeichen wählen den Job (sie liegen unter den
	-- Abzeichen, darum erst nach ihnen)
	for _, j in jobAbzeichen do
		if j.ort and (liegtAuf(j.pille, x, y, 2) or liegtAuf(j.tag, x, y, 2)) then
			return Wahl.ausOrt(j.ort)
		end
	end
	local wx, wz = weltPunkt(x, y)
	return Wahl.ausPunkt(wx, wz)
end

-- Ein Klick auf die große Karte (aus verbindeEingaben)
function Wahl.klickBei(x: number, y: number)
	if not grossOffen or not bereit then
		return
	end
	local a = Wahl.treffer(x, y)
	if a then
		Wahl.waehle(a)
	end
end

waehleNaviZiel = function()
	local ok, z = naviRuf("ziel")
	if ok and type(z) == "table" then
		local a = Wahl.ausZiel(z)
		if a then
			Wahl.waehle(a)
			zeigeBeide(a.naviX or a.x, a.naviZ or a.z)
		end
	end
end

----------------------------------------------------------------------
-- Navigation auf den Karten: Route, Wegpunkt-Pin, Navi-Pille (Daten aus Navi.zustand())
----------------------------------------------------------------------

-- Route vereinfachen, getrennt nach Land und Wasser (Wechselpunkte bleiben stehen).
-- punkte: { {x, z, nummer, wasser} } -> weniger Punkte derselben Art
local function vereinfacheRoute(punkte, toleranz: number)
	local ergebnis = { punkte[1] }
	local anfang = 1
	for j = 2, #punkte do
		if j == #punkte or punkte[j][4] ~= punkte[anfang][4] then
			local teil = table.move(punkte, anfang, j, 1, {})
			local einfach = vereinfache(teil, toleranz)
			for k = 2, #einfach do
				table.insert(ergebnis, einfach[k])
			end
			anfang = j
		end
	end
	return ergebnis
end

local function versteckeRoute()
	for _, stueck in routenVorrat do
		if stueck.rand.Visible then
			stueck.rand.Visible = false
			stueck.kern.Visible = false
		end
	end
	routenStuecke = {}
	routeVersion = nil
	routeAb = 0
end

-- Die ganze Route neu zeichnen (nur wenn Navi eine neue Version meldet)
local function zeichneRoute(route: { any })
	local punkte = {}
	for i, p in route do
		if type(p) == "table" and type(p.x) == "number" and type(p.z) == "number" then
			table.insert(punkte, { p.x, p.z, i, p.art == "Wasser" })
		end
	end
	local stuecke = {}
	if #punkte >= 2 then
		local einfach = vereinfacheRoute(punkte, 0.75)
		local toleranz = 1.5
		while #einfach - 1 > ROUTE.maxStuecke and toleranz < 400 do
			einfach = vereinfacheRoute(punkte, toleranz)
			toleranz *= 2
		end
		for j = 1, math.min(#einfach - 1, ROUTE.maxStuecke) do
			local a, b = einfach[j], einfach[j + 1]
			table.insert(stuecke, { ax = a[1], az = a[2], bx = b[1], bz = b[2], i0 = a[3], i1 = b[3], wasser = a[4] })
		end
	end
	for n, st in stuecke do
		local stueck = routenStueck(n)
		if stueck then
			legeRoutenStueck(stueck, st.ax, st.az, st.bx, st.bz)
			stueck.kern.BackgroundColor3 = if st.wasser then FARBEN.RouteWasser else FARBEN.Minze
			stueck.rand.Visible = true
			stueck.kern.Visible = true
		end
	end
	for n = #stuecke + 1, #routenVorrat do
		local stueck = routenVorrat[n]
		if stueck.rand.Visible then
			stueck.rand.Visible = false
			stueck.kern.Visible = false
		end
	end
	routenStuecke = stuecke
	routeAb = 0
	routeStart.x, routeStart.z = math.huge, math.huge
end

-- Schon gelaufene Stücke ausblenden, das aktuelle beginnt bei der Lage (px, pz) auf der Route.
-- index = Nummer des Routen-Punkts, hinter dem der Spieler gerade ist (Stück index -> index + 1).
local function kuerzeRoute(index: number, px: number?, pz: number?)
	local ab = 0 -- so viele gezeichnete Stücke sind ganz geschafft
	for n, st in routenStuecke do
		if st.i1 <= index then
			ab = n
		else
			break
		end
	end
	if ab ~= routeAb then
		for n, st in routenStuecke do
			local stueck = routenVorrat[n]
			local zeigen = n > ab
			if stueck and stueck.rand.Visible ~= zeigen then
				stueck.rand.Visible = zeigen
				stueck.kern.Visible = zeigen
				if zeigen then
					legeRoutenStueck(stueck, st.ax, st.az, st.bx, st.bz)
				end
			end
		end
		-- das vorher angeschnittene Stück wieder ganz zeichnen (es kann wieder vorne liegen)
		local vorher = routenStuecke[routeAb + 1]
		if vorher and routeAb + 1 > ab and routenVorrat[routeAb + 1] then
			legeRoutenStueck(routenVorrat[routeAb + 1], vorher.ax, vorher.az, vorher.bx, vorher.bz)
		end
		routeAb = ab
		routeStart.x, routeStart.z = math.huge, math.huge
	end
	local aktuell = routenStuecke[ab + 1]
	local stueck = routenVorrat[ab + 1]
	if aktuell and stueck and type(px) == "number" and type(pz) == "number" then
		if math.abs(px - routeStart.x) > 0.5 or math.abs(pz - routeStart.z) > 0.5 then
			routeStart.x, routeStart.z = px, pz
			legeRoutenStueck(stueck, px, pz, aktuell.bx, aktuell.bz)
		end
	end
end

local function naviZustand(): any
	local ok, z = naviRuf("zustand")
	if ok and type(z) == "table" then
		return z
	end
	return nil
end

local pinLage = { x = math.huge, z = math.huge }
local pilleText = ""

-- 10-mal pro Sekunde: Route, Pin und Pille an den Zustand der Navigation anpassen
local function aktualisiereNavi(pos: Vector3?, inMini: boolean)
	local z = naviZustand()
	local ziel = if z and z.aktiv == true and type(z.ziel) == "table" then z.ziel else nil
	local zx, zz = if ziel then tonumber(ziel.x) else nil, if ziel then tonumber(ziel.z) else nil
	if not (zx and zz) then
		ziel = nil
	end

	-- Route
	if ziel and type(z.route) == "table" and #z.route >= 2 then
		if z.version ~= routeVersion or #routenStuecke == 0 then
			zeichneRoute(z.route)
			routeVersion = z.version
		end
		kuerzeRoute(tonumber(z.index) or 1, z.px, z.pz)
	elseif routeVersion ~= nil or #routenStuecke > 0 then
		versteckeRoute()
	end

	-- Wegpunkt-Pin (nicht für das Job-Ziel: dort steht schon der Stern)
	local p = pin
	if p then
		if ziel and zx and zz and ziel.art ~= "JobZiel" then
			local x, zWelt = zx, zz
			local geklemmt = false
			if not grossOffen and inMini and pos then
				-- auf der Minikarte am Rand festhalten, sobald der Kopf sonst nicht mehr ganz im runden
				-- Ausschnitt läge (siehe pinAmMiniRand)
				x, zWelt, geklemmt = pinAmMiniRand(x, zWelt, pos)
			end
			if geklemmt ~= pinGeklemmt then
				pinGeklemmt = geklemmt
				p.AnchorPoint = if geklemmt then Vector2.new(0.5, 15 / 42) else Vector2.new(0.5, 1)
				for _, teil in pinSpitzen do
					teil.Visible = not geklemmt
				end
			end
			if math.abs(x - pinLage.x) > 0.5 or math.abs(zWelt - pinLage.z) > 0.5 then
				pinLage.x, pinLage.z = x, zWelt
				setzeInEbene(p, x, zWelt)
			end
			local symbol = if type(ziel.symbol) == "string" and ziel.symbol ~= "" then ziel.symbol else "📍"
			if pinSymbol and pinSymbol.Text ~= symbol then
				pinSymbol.Text = symbol
			end
			if not p.Visible then
				p.Visible = true
			end
		elseif p.Visible then
			p.Visible = false
			pinLage.x, pinLage.z = math.huge, math.huge
		end
	end

	-- Pille neben der Minikarte
	local pille, zu, label = naviPille, naviPilleZu, naviPilleText
	if pille and zu and label then
		local zeigen = ziel ~= nil and sichtbar and not grossOffen
		if zeigen and ziel then
			local name = if type(ziel.name) == "string" then ziel.name else "Ziel"
			local rest = tonumber(z.rest) or tonumber(z.luft)
			local text = "🧭 " .. name .. (if rest then " · " .. meterText(rest) else "")
			if text ~= pilleText then
				pilleText = text
				label.Text = text
				setzeNaviPilleBreite(textBreite(text, 15) + 48)
			end
		end
		if pille.Visible ~= zeigen then
			pille.Visible = zeigen
			zu.Visible = zeigen
		end
	end

	-- Infokarte: "Navigation läuft" und Entfernung aktuell halten
	if grossOffen and auswahl then
		Wahl.aktualisiereInfokarte()
	end
end

-- Halo der Job-Abzeichen: atmet sanft (genau eine Eigenschaft pro Abzeichen und Frame). Auf der
-- Minikarte (CanvasGroup zeichnet bei jeder Änderung alles neu) nur 10-mal pro Sekunde und nur
-- für Abzeichen, die man dort gerade sieht.
local function pulsiereJobs(jetzt: number, pos: Vector3?, aufMini: boolean)
	local welle = 0.5 + 0.5 * math.sin(jetzt * 3)
	local g = math.floor(34 + 12 * welle + 0.5)
	for _, j in jobAbzeichen do
		local zeigen = true
		if aufMini then
			zeigen = pos ~= nil and (j.x - pos.X) ^ 2 + (j.z - pos.Z) ^ 2 < (KARTE.miniStuds / 2 + 30) ^ 2
		end
		if zeigen and j.halo.Size.X.Offset ~= g then
			j.halo.Size = UDim2.fromOffset(g, g)
		end
	end
end

-- Häkchen am Abzeichen des laufenden Jobs
local function zeigeLaufendenJob()
	for _, j in jobAbzeichen do
		local an = j.job == jobArt
		if j.haken.Visible ~= an then
			j.haken.Visible = an
		end
	end
end

local naviUhr = 0
local miniPulsUhr = 0

local function aktualisiere(dt: number)
	kartenUhr += dt
	if not sichtbar then
		return -- ausgeblendet (Lobby): nichts rechnen
	end
	if not bereit or not ebene then
		return
	end
	local pos, blick = spielerLage()
	local jetzt = os.clock()
	-- Beim Schließen hängt die Ebene noch 0,2 s in der großen Karte (Animation): dann nichts umlegen
	local inMini = ebene ~= nil and ebene.Parent == miniLeinwand

	-- eigene Figur: Position und Blickrichtung (Norden = oben, Spitze zeigt nach vorn)
	local f = figur
	if f and pos then
		setzeInEbene(f, pos.X, pos.Z)
		if blick and (math.abs(blick.X) + math.abs(blick.Z)) > 0.01 then
			f.Rotation = math.deg(math.atan2(blick.X, -blick.Z))
		end
	end
	local puls = figurPuls
	if puls then
		if grossOffen then
			local t = (jetzt * 0.8) % 1
			local g = 30 + 28 * t
			puls.Visible = true
			puls.Size = UDim2.fromOffset(g, g)
			puls.BackgroundTransparency = 0.4 + 0.6 * t
		elseif puls.Visible then
			puls.Visible = false
		end
	end

	-- andere Spieler (nur sichtbar, wenn ihre Figur zu uns gestreamt ist)
	for anderer, eintrag in andere do
		local character = anderer.Character
		local wurzel = character and character:FindFirstChild("HumanoidRootPart")
		if wurzel and wurzel:IsA("BasePart") then
			local p = wurzel.Position
			setzeInEbene(eintrag.punkt, p.X, p.Z)
			eintrag.punkt.Visible = true
			eintrag.name.Visible = grossOffen
		else
			eintrag.punkt.Visible = false
		end
	end

	-- Kurier-Stern: pulsiert; auf der Minikarte am Rand festgehalten, wenn das Ziel weit weg ist
	local s, ring = stern, sternRing
	if s and ring then
		local ziel = zielPos
		if ziel then
			local x, z = ziel.X, ziel.Z
			if not grossOffen and inMini and pos then
				-- Stern höchstens 28 Pixel groß: ganz im Ausschnitt, innen vor dem Schattenrand
				x, z = amMiniRand(x, z, pos, miniDurchmesser / 2 - 19)
			end
			local welle = math.sin(jetzt * 5)
			local g = 24 + 4 * welle
			s.Size = UDim2.fromOffset(g, g)
			s.Rotation = 8 * welle
			setzeInEbene(s, x, z)
			local t = (jetzt * 0.9) % 1
			local rg = 18 + 26 * t
			ring.Size = UDim2.fromOffset(rg, rg)
			local strich = ring:FindFirstChildOfClass("UIStroke")
			if strich then
				strich.Transparency = t
			end
			setzeInEbene(ring, x, z)
			s.Visible = true
			ring.Visible = true
		elseif s.Visible then
			s.Visible = false
			ring.Visible = false
		end
	end

	if grossOffen then
		aktualisiereGross(dt)
	elseif inMini then
		aktualisiereMini(pos)
	end

	-- Job-Abzeichen atmen; der Auswahl-Ring pulsiert (nur auf der großen Karte)
	if grossOffen then
		pulsiereJobs(jetzt, pos, false)
		local ring = auswahlRing
		if ring and ring.Visible then
			local t = (jetzt * 1.2) % 1
			local rg = math.floor(30 + 18 * t + 0.5)
			ring.Size = UDim2.fromOffset(rg, rg)
			ring.BackgroundTransparency = 0.6 + 0.4 * t
		end
	else
		miniPulsUhr += dt
		if miniPulsUhr >= 0.1 then
			miniPulsUhr = 0
			pulsiereJobs(jetzt, pos, true)
		end
	end

	-- Navigation: Route, Pin und Pille höchstens 10-mal pro Sekunde
	naviUhr += dt
	if naviUhr >= 0.1 then
		naviUhr = 0
		aktualisiereNavi(pos, inMini)
	end

	-- Name des Gebiets zweimal pro Sekunde prüfen
	zonenUhr += dt
	local pille = zonenPille
	if pille and pos and Welt and zonenUhr > 0.5 then
		zonenUhr = 0
		local ok, zone = pcall(Welt.zoneAn, pos.X, pos.Z)
		local name = if ok and type(zone) == "table" and type(zone.name) == "string" then zone.name else "Unterwegs"
		if name ~= zonenName then
			zonenName = name
			pille.Text = "📍 " .. name
			pille.Visible = true
		end
	end
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

-- Schriftgrößen und Sichtbarkeit je nach Karte (Minikarte klein, große Karte mit Ortsnamen)
local function setzeModus(gross: boolean)
	for _, l in zonenNamen do
		l.TextSize = if gross then 19 else 12
	end
	for _, o in nurGross do
		o.Visible = gross
	end
	-- Job-Namen schaltet aktualisiereGross je nach Zoom ein
	for _, pille in jobNamen do
		pille.Visible = false
	end
	jobNamenAn = false
	for _, eintrag in andere do
		eintrag.name.Visible = gross
	end
	letzteEbene.groesse = -1
	letzteEbene.x, letzteEbene.z = math.huge, math.huge
end

local function mausrad(_: string, zustand: Enum.UserInputState, eingabe: InputObject)
	if not grossOffen then
		return Enum.ContextActionResult.Pass
	end
	if zustand == Enum.UserInputState.Change then
		local richtung = eingabe.Position.Z
		if richtung ~= 0 then
			zoomeUm(if richtung > 0 then 1.2 else 1 / 1.2, Vector2.new(eingabe.Position.X, eingabe.Position.Y))
		end
	end
	return Enum.ContextActionResult.Sink
end

local function oeffnen()
	local dunkel, s, e, skala = abdunkeln, sicht, ebene, panelSkala
	if not sichtbar or grossOffen or not bereit or not (dunkel and s and e and skala) then
		return
	end
	grossOffen = true
	wechselNummer += 1
	ziehen = nil
	klick = nil
	klang("KarteAuf") -- Papier-Rascheln
	dunkel.Visible = true
	if miniHalter then
		miniHalter.Visible = false
	end
	ordneGrosseKarteAn()
	e.Parent = s
	setzeModus(true)
	-- ohne Auswahl starten; die Navi-Pille gehört zur Minikarte
	Wahl.aufheben()
	if naviPille and naviPilleZu then
		naviPille.Visible = false
		naviPilleZu.Visible = false
	end
	naviUhr = 1 -- Pin und Route im nächsten Frame an die große Karte anpassen

	-- Start: eigene Figur in der Mitte, etwa 1300 Studs hoch sichtbar
	local pos = spielerLage()
	ansicht.x = if pos then pos.X else 0
	ansicht.z = if pos then pos.Z else -350
	ansicht.zielX, ansicht.zielZ, ansicht.zielZoom = nil, nil, nil
	skala.Scale = 0.85
	ansicht.zoom = sichtGroesse().Y / 1300
	begrenzeAnsicht()

	dunkel.BackgroundTransparency = 1
	TweenService:Create(dunkel, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 0.35,
	}):Play()
	TweenService:Create(skala, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1,
	}):Play()
	pcall(function()
		ContextActionService:BindActionAtPriority(
			"KarteMausrad",
			mausrad,
			false,
			Enum.ContextActionPriority.High.Value,
			Enum.UserInputType.MouseWheel
		)
	end)
end

local function schliessen()
	local dunkel, skala = abdunkeln, panelSkala
	if not grossOffen or not (dunkel and skala) then
		return
	end
	grossOffen = false
	wechselNummer += 1
	local nummer = wechselNummer
	ziehen = nil
	klick = nil
	klang("KarteZu")
	-- Infokarte und Auswahl-Ring sofort weg (nicht erst nach der Animation)
	Wahl.aufheben()
	naviUhr = 1
	pcall(function()
		ContextActionService:UnbindAction("KarteMausrad")
	end)
	TweenService:Create(dunkel, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		BackgroundTransparency = 1,
	}):Play()
	TweenService:Create(skala, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Scale = 0.85,
	}):Play()
	task.delay(0.2, function()
		if wechselNummer ~= nummer then
			return -- inzwischen wieder geöffnet
		end
		dunkel.Visible = false
		local e = ebene
		if e and miniLeinwand then
			e.Parent = miniLeinwand
		end
		setzeModus(false)
		if miniHalter then
			miniHalter.Visible = true
		end
	end)
end

local function umschalten()
	if grossOffen then
		schliessen()
	else
		oeffnen()
	end
end

Karte.oeffnen = oeffnen
Karte.schliessen = schliessen

-- Ist die große Karte gerade offen? (z. B. wirft F in der Zeitungsrunde dann keine Zeitung)
function Karte.istOffen(): boolean
	return grossOffen
end
oeffneGrosseKarte = oeffnen

-- Eingaben: M (öffnen/schließen), Escape (schließen), Ziehen, Pinch. WASD, Leertaste, R, B usw.
-- werden nie geschluckt; nur das Mausrad, solange die große Karte offen ist.
local function verbindeEingaben()
	UserInputService.InputBegan:Connect(function(eingabe: InputObject, vomSpiel: boolean)
		local taste = eingabe.KeyCode
		if taste == Enum.KeyCode.Escape then
			if grossOffen then
				schliessen()
			end
			return
		end
		if vomSpiel then
			return -- z. B. beim Tippen im Chat
		end
		if taste == Enum.KeyCode.M then
			umschalten()
		end
	end)

	-- Escape öffnet das Roblox-Menü und kommt dabei nicht immer bei InputBegan an.
	-- Darum schließt auch das Öffnen des Menüs die große Karte.
	pcall(function()
		GuiService.MenuOpened:Connect(function()
			if grossOffen then
				schliessen()
			end
		end)
	end)

	UserInputService.InputChanged:Connect(function(eingabe: InputObject)
		-- Weg eines möglichen Klicks aufsummieren (wer weiter wandert, zieht nur)
		local k = klick
		if k then
			local gleich = (k.eingabe.UserInputType == Enum.UserInputType.Touch and eingabe == k.eingabe)
				or (
					k.eingabe.UserInputType == Enum.UserInputType.MouseButton1
					and eingabe.UserInputType == Enum.UserInputType.MouseMovement
				)
			if gleich then
				local p = eingabe.Position
				k.weg += math.sqrt((p.X - k.lx) ^ 2 + (p.Y - k.ly) ^ 2)
				k.lx, k.ly = p.X, p.Y
			end
		end
		local z = ziehen
		local letzte = letzteZiehPos
		if not grossOffen or not z or not letzte then
			return
		end
		local passt = (z.UserInputType == Enum.UserInputType.Touch and eingabe == z)
			or (
				z.UserInputType == Enum.UserInputType.MouseButton1
				and eingabe.UserInputType == Enum.UserInputType.MouseMovement
			)
		if passt then
			local p = eingabe.Position
			local d = p - letzte
			letzteZiehPos = p
			local skala = if panelSkala then math.max(panelSkala.Scale, 0.1) else 1
			ansicht.x -= d.X / (ansicht.zoom * skala)
			ansicht.z -= d.Y / (ansicht.zoom * skala)
			begrenzeAnsicht()
		end
	end)

	UserInputService.InputEnded:Connect(function(eingabe: InputObject)
		-- Klick fertig? Kurz (< 0,6 s), kaum bewegt (Maus 8, Finger 12 Pixel), kein zweiter Finger
		local k = klick
		if k then
			local gleich = eingabe == k.eingabe
				or (
					k.eingabe.UserInputType == Enum.UserInputType.MouseButton1
					and eingabe.UserInputType == Enum.UserInputType.MouseButton1
				)
			if gleich then
				klick = nil
				local p = eingabe.Position
				local weg = math.max(k.weg, math.sqrt((p.X - k.x) ^ 2 + (p.Y - k.y) ^ 2))
				local grenze = if k.eingabe.UserInputType == Enum.UserInputType.Touch then 12 else 8
				if weg < grenze and kartenUhr - k.zeit < 0.6 then
					Wahl.klickBei(k.x, k.y)
				end
			end
		end
		-- Tipp auf die Minikarte: öffnet die große Karte
		local m = miniTipp
		if m then
			local gleich = eingabe == m.eingabe
				or (
					m.eingabe.UserInputType == Enum.UserInputType.MouseButton1
					and eingabe.UserInputType == Enum.UserInputType.MouseButton1
				)
			if gleich then
				miniTipp = nil
				local p = eingabe.Position
				local weg = math.sqrt((p.X - m.x) ^ 2 + (p.Y - m.y) ^ 2)
				if weg < 12 and kartenUhr - m.zeit < 0.6 and not grossOffen then
					oeffnen()
				end
			end
		end
		local z = ziehen
		if not z then
			return
		end
		if
			eingabe == z
			or (
				z.UserInputType == Enum.UserInputType.MouseButton1
				and eingabe.UserInputType == Enum.UserInputType.MouseButton1
			)
		then
			ziehen = nil
		end
	end)

	UserInputService.TouchPinch:Connect(function(_, skala: number, _, zustand: Enum.UserInputState)
		if not grossOffen then
			return
		end
		if zustand == Enum.UserInputState.Begin then
			pinchStartZoom = ansicht.zoom
			ziehen = nil
			klick = nil -- zwei Finger: zoomen, nicht auswählen
		elseif zustand == Enum.UserInputState.Change and type(skala) == "number" then
			ansicht.zielX, ansicht.zielZ, ansicht.zielZoom = nil, nil, nil
			ansicht.zoom = pinchStartZoom * skala
			begrenzeAnsicht()
		end
	end)
end

local function starteIntern()
	local startZeit = os.clock()
	local playerGui = spieler:WaitForChild("PlayerGui", 30)
	if not playerGui then
		warn("[Karte] PlayerGui nicht gefunden")
		return
	end
	istTouch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

	-- Minikarte sofort zeigen (mit "Karte wird gemalt …")
	local gui = neu("ScreenGui", {
		Name = "KarteMini",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 2,
	}, nil)
	karteGui = gui
	gui.Enabled = sichtbar
	baueMinikarte(gui)
	baueNaviPille(gui)
	platziereMinikarte()
	gui.Parent = playerGui
	local kamera = Workspace.CurrentCamera
	if kamera then
		kamera:GetPropertyChangedSignal("ViewportSize"):Connect(platziereMinikarte)
	end

	-- Bauplan der Welt laden
	local shared = ReplicatedStorage:WaitForChild("Shared", 30)
	local modul = shared and shared:WaitForChild("Weltkarte", 30)
	if not modul then
		if miniLaden then
			miniLaden.Text = "Keine Karte"
		end
		warn("[Karte] ReplicatedStorage.Shared.Weltkarte fehlt")
		return
	end
	local W = require(modul) :: any
	Welt = W
	ladeJobLohn()

	-- Land und Linien vorberechnen, über viele Frames verteilt
	local letzte = os.clock()
	local function rechenPause()
		if os.clock() - letzte > KARTE.rechenZeit then
			task.wait()
			letzte = os.clock()
		end
	end
	local streifen = berechneLand(W, rechenPause)
	local linien = berechneLinien(W)
	local e = baueEbene(W, streifen, linien, function()
		task.wait()
	end)
	baueStern(e)
	baueAuswahlRing(e)
	bauePin(e)
	baueFigur(e)
	ebene = e

	-- andere Spieler
	for _, p in Players:GetPlayers() do
		if p ~= spieler then
			punktFuer(p)
		end
	end
	Players.PlayerAdded:Connect(function(p)
		if p ~= spieler then
			punktFuer(p)
		end
	end)
	Players.PlayerRemoving:Connect(entferneAnderen)

	-- Kurier-Ziel
	local function leseZiel()
		local wert = spieler:GetAttribute("JobZielPos")
		zielPos = if typeof(wert) == "Vector3" then wert else nil
		-- Ist gerade der Job-Stern ausgewählt, folgt die Auswahl dem Ziel (nächstes Haus) oder
		-- verschwindet mit ihm (Job zu Ende)
		local a = auswahl
		if a and a.art == "JobZiel" and grossOffen then
			local neuA = if zielPos then Wahl.ausJobZiel() else nil
			if neuA then
				auswahl = neuA
				if auswahlRing then
					setzeInEbene(auswahlRing, neuA.x, neuA.z)
				end
				-- Das neue Ziel kann unter der Infokarte liegen: Infokarte neu ordnen (kompakt: oben
				-- oder unten) und danach wie beim Auswählen freischieben, nur ohne Klang. Zieht das
				-- Kind gerade, bleibt die Karte, wo der Finger sie hinschiebt.
				if ziehen == nil then
					Wahl.ordneInfokarte()
					Wahl.platzPruefen = true
				end
				Wahl.aktualisiereInfokarte()
			else
				Wahl.aufheben()
			end
		end
	end
	leseZiel()
	spieler:GetAttributeChangedSignal("JobZielPos"):Connect(leseZiel)

	-- Laufender Job: Häkchen am Abzeichen und "Läuft gerade" in der Infokarte
	local function leseJobArt()
		local wert = spieler:GetAttribute("JobArt")
		jobArt = if type(wert) == "string" then wert else nil
		zeigeLaufendenJob()
		if auswahl and grossOffen then
			Wahl.aktualisiereInfokarte()
		end
	end
	leseJobArt()
	spieler:GetAttributeChangedSignal("JobArt"):Connect(leseJobArt)

	-- große Karte
	local gross = neu("ScreenGui", {
		Name = "KarteGross",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 10,
	}, nil)
	grossGui = gross
	gross.Enabled = sichtbar
	baueGrosseKarte(gross, schliessen)
	gross.Parent = playerGui

	-- Ebene in die Minikarte hängen, fertig
	setzeModus(false)
	e.Parent = miniLeinwand
	if miniLaden then
		miniLaden:Destroy()
		miniLaden = nil
	end
	verbindeEingaben()
	RunService.RenderStepped:Connect(aktualisiere)
	bereit = true
	print(
		string.format(
			"[Karte] fertig: %d GUI-Objekte (%d Landstreifen, %d Linien) in %.1f s",
			guiZaehler,
			#streifen,
			#linien,
			os.clock() - startZeit
		)
	)
end

-- Minikarte und große Karte aus- (false) oder einblenden (true). Ausgeblendet reagiert die Karte
-- nicht auf die Taste M. Darf vor und nach Karte.start() aufgerufen werden.
function Karte.setzeSichtbar(neuSichtbar: boolean)
	sichtbar = neuSichtbar ~= false
	if not sichtbar and grossOffen then
		schliessen()
	end
	for _, g in { karteGui, grossGui } do
		if g then
			g.Enabled = sichtbar
		end
	end
	-- Route, Säule und Pfeile der Navigation gehören zur Karte: mit aus- bzw. einblenden
	naviRuf("setzeSichtbar", sichtbar)
end

local gestartet = false

-- Startet Minikarte und große Karte. Kehrt sofort zurück; der Aufbau läuft im Hintergrund.
function Karte.start()
	if gestartet then
		return
	end
	gestartet = true
	task.spawn(function()
		local ok, fehler = pcall(starteIntern)
		if not ok then
			warn("[Karte] Fehler beim Aufbau: " .. tostring(fehler))
		end
	end)
end

-- Für Tests ohne Roblox (reine Rechenfunktionen)
Karte._intern = {
	KARTE = KARTE,
	FARBEN = FARBEN,
	landArt = landArt,
	berechneLand = berechneLand,
	berechneLinien = berechneLinien,
	vereinfache = vereinfache,
	JOB_INFO = JOB_INFO,
	Wahl = Wahl,
	fliegeZu = fliegeZu,
	ansicht = ansicht,
	bildPunkt = bildPunkt,
	weltPunkt = weltPunkt,
	routenStuecke = function()
		return routenStuecke
	end,
	auswahl = function()
		return auswahl
	end,
}

return Karte
