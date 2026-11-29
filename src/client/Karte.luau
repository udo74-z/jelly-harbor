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
	Name = 12,
	Symbol = 13,
	Andere = 14,
	Stern = 15,
	Figur = 16,
}

local ebene: Frame? = nil -- die Weltebene
local zonenNamen: { TextLabel } = {} -- Schriftgröße hängt von der Karte ab
local nurGross: { GuiObject } = {} -- nur auf der großen Karte sichtbar (Ortsnamen)
local orteListe = {} -- { name, symbol, x, z } für die Legende

-- Wo steht der Name einer Zone? (Hafenstadt oben auf der Insel, sonst in der Mitte)
local NAMEN_VERSATZ = { Hafenstadt = { 0, -212 }, Gebirge = { 0, 30 } }

local function zonenMitte(zone): (number, number)
	if zone.art == "Rechteck" then
		return (zone.x0 + zone.x1) / 2, (zone.z0 + zone.z1) / 2
	end
	return zone.x or 0, zone.z or 0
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
		table.insert(ortPunkte, { ort.x, ort.z })
		table.insert(orteListe, { name = ort.name, symbol = ort.symbol, x = ort.x, z = ort.z })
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
		for _, p in ortPunkte do
			if (p[1] - x) ^ 2 + (p[2] - z) ^ 2 < 55 * 55 then
				unterSymbol = true
				x, z = p[1], p[2]
				break
			end
		end
		local name = schrift(e, {
			Name = "Name_" .. tostring(zone.id),
			AnchorPoint = Vector2.new(0.5, if unterSymbol then 0 else 0.5),
			Position = UDim2.new(anteilX(x), 0, anteilZ(z), if unterSymbol then 11 else 0),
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

-- Ansicht innerhalb der Welt halten
local function begrenzeAnsicht()
	ansicht.zoom = math.clamp(ansicht.zoom, minZoom(), MAX_ZOOM)
	local g = sichtGroesse()
	local halbX = math.min(g.X / 2 / ansicht.zoom, KARTE.groesse / 2)
	local halbZ = math.min(g.Y / 2 / ansicht.zoom, KARTE.groesse / 2)
	ansicht.x = math.clamp(ansicht.x, KARTE.x0 + halbX, KARTE.x0 + KARTE.groesse - halbX)
	ansicht.z = math.clamp(ansicht.z, KARTE.z0 + halbZ, KARTE.z0 + KARTE.groesse - halbZ)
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

-- Sanft zu einem Ort fliegen
local function fliegeZu(x: number, z: number, zoom: number?)
	ansicht.zielX, ansicht.zielZ = x, z
	ansicht.zielZoom = zoom or math.max(ansicht.zoom, 0.8)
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

	local zu = rundKnopf(p, "✕", FARBEN.Nord, 40)
	zu.Name = "Schliessen"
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

	local hilfe = schrift(s, {
		Name = "Hilfe",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -10),
		Size = UDim2.new(1, -80, 0, 18),
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTransparency = 0.05,
		Text = if istTouch
			then "Wischen: verschieben  ·  Zwei Finger: zoomen"
			else "Ziehen: verschieben  ·  Mausrad: zoomen  ·  M: schließen",
		ZIndex = 30,
	})
	kontur(hilfe, FARBEN.SchriftRand, 2, 0.1)

	-- Legende: alle Orte, ein Klick fliegt dorthin
	local l = neu("ScrollingFrame", {
		Name = "Legende",
		AnchorPoint = Vector2.new(1, 0),
		BorderSizePixel = 0,
		BackgroundColor3 = rgb(255, 255, 255),
		BackgroundTransparency = 0.15,
		Position = UDim2.new(1, -14, 0, 60),
		Size = UDim2.new(0, 210, 1, -74),
		CanvasSize = UDim2.fromOffset(0, 40 + #orteListe * 34),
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
	local kopf = schrift(l, {
		Size = UDim2.new(1, 0, 0, 26),
		TextSize = 20,
		TextColor3 = FARBEN.SchriftRand,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "📍 Orte",
		LayoutOrder = 0,
		ZIndex = 4,
	})
	kopf.Name = "Kopf"
	for i, ort in orteListe do
		local eintrag = neu("TextButton", {
			Name = "Eintrag",
			BackgroundColor3 = FARBEN.RahmenHell,
			Size = UDim2.new(1, 0, 0, 30),
			Text = "",
			AutoButtonColor = true,
			LayoutOrder = i,
			ZIndex = 4,
		}, l)
		rund(eintrag, UDim.new(0, 10))
		schrift(eintrag, {
			Position = UDim2.fromOffset(4, 3),
			Size = UDim2.fromOffset(24, 24),
			TextScaled = true,
			Text = tostring(ort.symbol or "•"),
			ZIndex = 5,
		})
		schrift(eintrag, {
			Position = UDim2.fromOffset(34, 0),
			Size = UDim2.new(1, -38, 1, 0),
			TextSize = 15,
			TextColor3 = FARBEN.SchriftRand,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = tostring(ort.name),
			ZIndex = 5,
		})
		eintrag.Activated:Connect(function()
			fliegeZu(ort.x, ort.z, nil)
		end)
	end

	-- Ziehen mit Maus oder Finger
	s.InputBegan:Connect(function(eingabe: InputObject)
		local t = eingabe.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			ziehen = eingabe
			letzteZiehPos = eingabe.Position
			ansicht.zielX, ansicht.zielZ, ansicht.zielZoom = nil, nil, nil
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
		local a = 1 - math.exp(-dt * 7)
		ansicht.x += (ansicht.zielX - ansicht.x) * a
		ansicht.z += (ansicht.zielZ - ansicht.z) * a
		if ansicht.zielZoom then
			ansicht.zoom += (ansicht.zielZoom - ansicht.zoom) * a
		end
		if math.abs(ansicht.zielX - ansicht.x) < 1 and math.abs(ansicht.zielZ - ansicht.z) < 1 then
			ansicht.zielX, ansicht.zielZ, ansicht.zielZoom = nil, nil, nil
		end
	end
	begrenzeAnsicht()
	local g = sichtGroesse()
	local zoom = ansicht.zoom
	legeEbene(
		KARTE.groesse * zoom,
		math.floor(g.X / 2 - (ansicht.x - KARTE.x0) * zoom + 0.5),
		math.floor(g.Y / 2 - (ansicht.z - KARTE.z0) * zoom + 0.5)
	)
end

local function aktualisiere(dt: number)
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
				local dx, dz = x - pos.X, z - pos.Z
				local d = math.sqrt(dx * dx + dz * dz)
				local r = KARTE.miniStuds / 2 * 0.82
				if d > r then
					x, z = pos.X + dx / d * r, pos.Z + dz / d * r
				end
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
	klang("KarteAuf") -- Papier-Rascheln
	dunkel.Visible = true
	if miniHalter then
		miniHalter.Visible = false
	end
	ordneGrosseKarteAn()
	e.Parent = s
	setzeModus(true)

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
	klang("KarteZu")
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
	end
	leseZiel()
	spieler:GetAttributeChangedSignal("JobZielPos"):Connect(leseZiel)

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
}

return Karte
