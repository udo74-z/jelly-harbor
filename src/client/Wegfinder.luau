-- Wegfinder: sucht eine Route über die Straßen der Welt (für die Navigation in Navi.luau).
--
-- Reines Luau ohne Roblox-Dienste: Alles wird nur aus den Daten von `Weltkarte` berechnet
-- (Strassen, Wege, hoehe, wasserspiegel, naechsteStrasse, naechsterWeg). Darum läuft das Modul
-- auch in Tests.
--
-- Benutzung:
--   local Wegfinder = require(script.Parent.Wegfinder)
--   local netz = Wegfinder.neu(W, pause)
--       W     = das Weltkarte-Modul
--       pause = Funktion oder nil. Sie wird beim Aufbau ab und zu aufgerufen und darf warten
--               (zum Beispiel task.wait()), damit das Spiel beim Rechnen nicht ruckelt.
--   local route = netz:route(ax, az, bx, bz, pause, ay, by)
--       Route vom Punkt (ax, az) zum Punkt (bx, bz), oder nil bei ungültigen Zahlen.
--       pause = Funktion oder nil (wie bei Wegfinder.neu): wird während der Suche ab und zu
--               aufgerufen, damit eine Neu-Rechnung im Spiel über mehrere Bilder verteilt läuft.
--       ay, by = Höhe von Start und Ziel oder nil (unbekannt). Nur fürs Bergwerk (Weltkarte.imBerg,
--               Weltkarte.wegGilt): Wer auf dem Hang über dem Stollen steht, steht nicht im Stollen,
--               und zwischen Stollen und Hang geht es nur durchs Mundloch, nicht durch den Fels.
--               Fehlt nur eine, gilt dort das Gelände (über Tage). Ohne beide Höhen gilt jeder Weg
--               (nur x und z zählen), wie früher.
--       route.punkte = { { x = number, y = number, z = number, art = string, tief = boolean? }, ... }
--       route.laenge = Länge der Route in Studs (waagrecht gemessen)
--
-- Was in route.punkte steht:
--   * Der erste Punkt ist genau (ax, az), der letzte genau (bx, bz).
--   * `art` eines Punktes beschreibt das Stück bis zum nächsten Punkt:
--       "Strasse"  = auf einer Straße oder einem Gehweg aus Weltkarte.Wege (y = Oberkante der
--                    Fahrbahn, des Hofs oder des Stegs, dazwischen gleichmäßig verlaufend)
--       "Gelaende" = quer über Land (y = Boden aus Weltkarte.hoehe)
--       "Wasser"   = über Wasser (y = Wasserspiegel)
--     Der letzte Punkt bekommt die Art des letzten Stücks.
--   * Liegt ein Punkt auf einer Straße, Brücke oder einem Steg, ist y deren Oberkante (nicht das
--     Wasser darunter).
--   * `tief` (nur mit Höhen): true = der Punkt liegt im Berg (Weltkarte.imBerg), false = über Tage.
--
-- Für Tests: netz.knotenZahl, netz.statistik (Zähler der Verknüpfungen), Wegfinder._intern.
--
-- So wird gerechnet:
--   1. Aufbau (einmal): Jede Straße aus Weltkarte.Strassen (auch die Stadtstraßen) und jeder Gehweg
--      aus Weltkarte.Wege (Werkhof, Hofweg, Stege) wird etwa alle 12 Studs mit einem Knoten belegt. Nachbarknoten einer Straße sind durch Kanten verbunden
--      (Kosten = Länge, Feldwege etwas teurer). An Kreuzungen bekommen beide Straßen einen
--      gemeinsamen Knoten, Straßenenden werden an die nächste andere Straße angeschlossen
--      (bis 16 Studs) und sehr nahe Knoten verschiedener Straßen verbunden (bis 9 Studs).
--      Sackgassen, die nahe beieinander enden (wie die vier Stadtstraßen am Marktplatz),
--      werden über den Platz verbunden. Freie Punkte (Weltkarte.Freipunkte, neben dem Vorbau am
--      Bergwerk) werden Knoten ohne Straße, querfeldein verbunden.
--   2. Suche (je Route): Steht Start oder Ziel auf einem Gehweg oder in dessen Fangbereich (zum
--      Beispiel im eingezäunten Beerenfeld, auf dem Steg, vor der Theke), wird er nur an Knoten
--      dieses Gehwegs angeschlossen, und es gibt keinen direkten Weg zu einem anderen Ort.
--      Sonst werden Start und Ziel querfeldein an bis zu 8 Knoten im Umkreis von
--      220 Studs angeschlossen (je Straße der nächste, dann gut verteilte weitere; ist nichts im
--      Umkreis, an die 3 nächsten Straßen; Knoten weit über oder unter dem Punkt nur zur Not).
--      Mit Höhe über Tage kommen die freien Punkte bis FreiFang dazu.
--      Querfeldein kostet auf Land 1,7-mal die Länge, über Wasser 6-mal, und steile Hänge kosten
--      je Höhen-Stud extra. Dazu kommt der direkte Weg Start -> Ziel (ist er länger als 220 Studs, nur
--      wenn er trocken bleibt, damit niemand neben einer Brücke durch den Kanal geschickt wird).
--      Dann sucht A* (Luftlinie als Schätzung, Binär-Heap) den billigsten Weg.
--   3. Ausgabe: Querfeldein-Stücke werden in etwa 10 Studs lange Teile geschnitten, dann wird die
--      Linie vereinfacht (Douglas-Peucker, nie über einen Wechsel der Art hinweg).

local Wegfinder = {}

local Netz = {}
Netz.__index = Netz

----------------------------------------------------------------------
-- Einstellungen (Studs)
----------------------------------------------------------------------

local EINSTELLUNG = {
	KnotenAbstand = 12, -- so dicht liegen die Knoten auf einer Straße
	EndeFang = 16, -- ein Straßenende wird an eine andere Straße in dieser Nähe angeschlossen
	KreuzFang = 9, -- Knoten verschiedener Straßen, die so nah sind, werden verbunden
	Verschmelzen = 0.75, -- Punkte, die so nah liegen, werden ein einziger Knoten
	HoehenFang = 3, -- mehr Höhenunterschied: keine Verbindung (Brücke über einer Straße)
	PlatzFang = 48, -- Sackgassen, die so nah beieinander enden, werden über den Platz verbunden
	AnschlussRadius = 220, -- Start und Ziel suchen Straßen in diesem Umkreis
	AnschlussZahl = 8, -- an höchstens so viele Knoten wird angeschlossen
	AnschlussStreuung = 60, -- weitere Anschlüsse an dieselbe Straße liegen so weit auseinander
	-- keine Straße im Umkreis: an so viele der nächsten Straßen. 5, weil die Badestelle hinter dem
	-- Fischmarkt (Wasser-Einstieg zur Palmeninsel) mit dem Strandweg sonst bei Zielen draußen im
	-- Osten (Muschelinsel, Briefkasten 601 des Kuriers) zwei Plätze belegt und der bessere Anschluss
	-- über die Südstraße fehlt (die Route liefe dann durch den Leuchtturm). Grenze: Die Notfall-Stücke
	-- sind gerade Linien und kennen keine Deko; zu freien Punkten im Meer nordwestlich der Stadt kann
	-- eine Route darum quer über den Fischmarkt laufen.
	AnschlussNotfall = 5,
	Gelaende = 1.7, -- Kostenfaktor querfeldein über Land
	Wasser = 6, -- Kostenfaktor über Wasser
	Probe = 12, -- Abstand der Wasser- und Höhen-Proben für die Kosten eines Querfeldein-Stücks
	Steil = 0.25, -- so steil (Höhe je Stud) darf ein Hang querfeldein sein, ohne dass er mehr kostet
	SteilKosten = 15, -- je Stud Höhe, die steiler ist, kommt so viel dazu (Vulkankegel: Straße nehmen)
	HoehenSprung = 12, -- angeschlossen werden nur Knoten, die höchstens so viel höher/tiefer liegen
	PauseAlle = 200, -- bei der Suche wird nach so vielen Schritten pause() aufgerufen
	WegAnschluss = 30, -- Punkt auf einem Gehweg: an dessen Knoten bis so weit (plus Abstand zum Weg)
	Stueck = 10, -- so lang sind die Teile eines Querfeldein-Stücks in der Ausgabe
	Vereinfachen = 1.5, -- erlaubte seitliche Abweichung beim Vereinfachen
	HoehenToleranz = 1, -- erlaubte Abweichung in der Höhe beim Vereinfachen
	-- Querfeldein zwischen dem Berg (Bergwerk) und über Tage nur bei so wenig Höhenunterschied: am
	-- Mundloch (Hof 12, Bohlen 12,25). Vom Hang in den Stollen ginge es sonst durch den Fels.
	StollenStufe = 4,
	-- Freie Punkte (Weltkarte.Freipunkte): untereinander und mit dem nächsten Knoten über Tage bis so weit
	-- verbunden; Start und Ziel mit Höhe über Tage schließen bis FreiFang an sie an
	FreiVerbinden = 30,
	FreiFang = 40,
}
Wegfinder.EINSTELLUNG = EINSTELLUNG

-- Kostenfaktor je Straßenart
local FAKTOR = { Asphalt = 1, Stadt = 1, Bruecke = 1, Feldweg = 1.15, Weg = 1 }

-- Kantenarten im Netz
local KANTE_STRASSE = 1 -- entlang einer Straße oder Anschluss zwischen Straßen
local KANTE_PLATZ = 2 -- über einen Platz zwischen zwei Sackgassen (wird wie Gelände ausgegeben)

----------------------------------------------------------------------
-- Kleine Helfer
----------------------------------------------------------------------

local function abstand2D(ax: number, az: number, bx: number, bz: number): number
	local dx, dz = bx - ax, bz - az
	return math.sqrt(dx * dx + dz * dz)
end

-- Ist v eine echte, endliche Zahl? (nicht nil, nicht NaN, nicht unendlich)
local function istZahl(v: any): boolean
	return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

-- Kürzester Abstand von (px, pz) zur Strecke a-b. Liefert (Abstand, t) mit t von 0 bis 1.
local function streckenAbstand(px: number, pz: number, ax: number, az: number, bx: number, bz: number): (number, number)
	local vx, vz = bx - ax, bz - az
	local l2 = vx * vx + vz * vz
	local t = 0
	if l2 > 1e-9 then
		t = math.clamp(((px - ax) * vx + (pz - az) * vz) / l2, 0, 1)
	end
	return abstand2D(px, pz, ax + vx * t, az + vz * t), t
end

-- Schneiden sich die Strecken a-b und c-d? Liefert (t auf a-b, u auf c-d) oder nil.
local function schnitt(ax, az, bx, bz, cx, cz, dx, dz): (number?, number?)
	local rx, rz = bx - ax, bz - az
	local sx, sz = dx - cx, dz - cz
	local nenner = rx * sz - rz * sx
	if math.abs(nenner) < 1e-9 then
		return nil, nil
	end
	local t = ((cx - ax) * sz - (cz - az) * sx) / nenner
	local u = ((cx - ax) * rz - (cz - az) * rx) / nenner
	if t >= 0 and t <= 1 and u >= 0 and u <= 1 then
		return t, u
	end
	return nil, nil
end

----------------------------------------------------------------------
-- Räumliches Raster (Spatial Hash): findet schnell alles in der Nähe eines Punktes
----------------------------------------------------------------------

local ZELLE = 16

local function zelle(v: number): number
	return math.floor(v / ZELLE)
end

local function schluessel(cx: number, cz: number): number
	-- Die Welt reicht nur ein paar tausend Studs weit, also passt alles in eine Zahl.
	return (cx + 20000) * 65536 + (cz + 20000)
end

local function rasterRein(raster, x: number, z: number, wert: any)
	local k = schluessel(zelle(x), zelle(z))
	local liste = raster[k]
	if not liste then
		liste = {}
		raster[k] = liste
	end
	table.insert(liste, wert)
end

-- Ruft fn(wert) für alles auf, was in Zellen im Umkreis r um (x, z) liegt (grob, ohne Abstandstest).
local function rasterUmkreis(raster, x: number, z: number, r: number, fn: (any) -> ())
	local x0, x1 = zelle(x - r), zelle(x + r)
	local z0, z1 = zelle(z - r), zelle(z + r)
	for cx = x0, x1 do
		for cz = z0, z1 do
			local liste = raster[schluessel(cx, cz)]
			if liste then
				for _, wert in liste do
					fn(wert)
				end
			end
		end
	end
end

-- Trägt eine Strecke in alle Zellen ein, die ihr Rechteck (plus Rand) berührt.
local function rasterStrecke(raster, ax: number, az: number, bx: number, bz: number, rand: number, wert: any)
	for cx = zelle(math.min(ax, bx) - rand), zelle(math.max(ax, bx) + rand) do
		for cz = zelle(math.min(az, bz) - rand), zelle(math.max(az, bz) + rand) do
			local k = schluessel(cx, cz)
			local liste = raster[k]
			if not liste then
				liste = {}
				raster[k] = liste
			end
			table.insert(liste, wert)
		end
	end
end

----------------------------------------------------------------------
-- Boden unter einem Punkt
----------------------------------------------------------------------

-- Höhe und Art des Geländes an (x, z), ohne Straßen: (y, "Gelaende") oder (Wasserspiegel, "Wasser").
-- W.wasserspiegel meldet in der Stadt (r < STADT.schutz) nie Wasser; der Uferstreifen der Stadtinsel
-- (Meeresgrund unter 0) steht aber voll Meer. Darum gilt Boden unter dem Meeresspiegel hier als Wasser.
local function gelaendeAn(W, x: number, z: number): (number, string)
	local h = W.hoehe(x, z)
	local spiegel = W.wasserspiegel(x, z, h)
	if spiegel then
		return math.max(spiegel, h), "Wasser"
	end
	local meer = W.MEER
	if type(meer) == "number" and h < meer then
		return meer, "Wasser"
	end
	return h, "Gelaende"
end

-- Gilt ein Weg an (x, z) für wen in der Höhe hoehe? (Weltkarte.wegGilt: Wege unter Tage nicht auf dem
-- Hang darüber; fehlt die Funktion, etwa in einer Test-Welt, gilt jeder Weg)
local function wegGilt(W, weg, wegY: number, x: number, z: number, hoehe: number?): boolean
	if hoehe == nil or type(W.wegGilt) ~= "function" then
		return true
	end
	return W.wegGilt(weg, wegY, x, z, hoehe) == true
end

-- Liegt (x, y, z) im Berg (Weltkarte.imBerg)? Liefert den Hohlraum oder nil.
local function imBerg(W, x: number, y: number, z: number): any
	if type(W.imBerg) ~= "function" then
		return nil
	end
	return W.imBerg(x, y, z)
end

-- Berührt die Strecke a-b (ihr Rechteck) den Grundriss eines Hohlraums (Weltkarte.Hohlraeume)? Nur
-- dort kann ein Punkt im Berg liegen.
local function nahAmBerg(W, ax: number, az: number, bx: number, bz: number): boolean
	local liste = W.Hohlraeume
	if type(liste) ~= "table" then
		return false
	end
	local x0, x1, z0, z1 = math.min(ax, bx), math.max(ax, bx), math.min(az, bz), math.max(az, bz)
	for _, k in liste do
		if x1 >= k.x0 and x0 <= k.x1 and z1 >= k.z0 and z0 <= k.z1 then
			return true
		end
	end
	return false
end

-- Mit dieser Höhe fragen die Proben eines Querfeldein-Stücks nach dem Boden: Liegt ein Ende im Berg,
-- bleibt man unten (Stollen, Vorbau), sonst über Tage (Hang, auch über dem Vorbau). Ohne Höhen nil.
local UNTEN, OBEN = -math.huge, math.huge
local function frageHoehe(tiefA: boolean?, tiefB: boolean?): number?
	if tiefA == nil and tiefB == nil then
		return nil
	end
	return if tiefA or tiefB then UNTEN else OBEN
end

-- Ein Schritt zwischen zwei Proben, der zwischen Berg und über Tage wechselt und dabei mehr als
-- StollenStufe hoch oder tief geht, führt durch den Fels (oder durch das Vorbau-Dach).
local function durchFels(tiefA: boolean?, tiefB: boolean?, dy: number): boolean
	return (tiefA == true) ~= (tiefB == true) and math.abs(dy) > EINSTELLUNG.StollenStufe
end

-- Boden über Tage an (x, z) (siehe bodenAn): Straße, Gehweg (Wege unter Tage nur, wo sie für hoehe
-- gelten) oder Gelände. Liefert (y, art).
local function bodenUeberTage(W, x: number, z: number, hoehe: number?): (number, string)
	if type(W.naechsteStrasse) == "function" then
		local strasse, d, y = W.naechsteStrasse(x, z, 30)
		if strasse and d and y then
			local halb = (strasse.breite or 0) / 2
			if d <= halb then
				return y, "Strasse"
			end
			-- Wer auf dem Brücken-Gehweg steht, steht nicht im Kanal darunter
			local q = W.STRASSE
			local gehweg = if strasse.gehweg == true and type(q) == "table" then q.gehwegBreite else nil
			if type(gehweg) == "number" and d <= halb + gehweg then
				local bord = if type(q.bordHoehe) == "number" then q.bordHoehe else 0
				return y + bord, "Strasse"
			end
		end
	end
	-- Gehwege (Weltkarte.Wege: Werkhof, Hofweg, Stege ...) zählen wie Straßen
	if type(W.naechsterWeg) == "function" then
		local weg, _, y = W.naechsterWeg(x, z, nil, hoehe)
		if weg and y then
			return y, "Strasse"
		end
	end
	return gelaendeAn(W, x, z)
end

-- Höhe und Art des Bodens an (x, z): auf einer Straße (oder Brücke) die Fahrbahn, auf dem Gehweg
-- neben der Fahrbahn (gehweg = true, z. B. auf den Kanalbrücken) dessen Oberkante, auf einem Gehweg
-- aus Weltkarte.Wege (Hof, Steg) dessen Oberkante, sonst das Gelände.
-- hoehe (wahlweise): so hoch ist man ungefähr (oder UNTEN/OBEN, siehe frageHoehe). Im Berg
-- (Weltkarte.imBerg) gilt dann der Weg unter Tage oder der Boden des Hohlraums, sonst zählt ein Weg
-- unter Tage nur, wo er offen liegt (Weltkarte.wegGilt). Ohne hoehe zählt jeder Weg.
-- Liefert (y, art, tief) mit art = "Strasse" | "Gelaende" | "Wasser" und tief = im Berg (nur mit
-- hoehe, sonst nil).
local function bodenAn(W, x: number, z: number, hoehe: number?): (number, string, boolean?)
	if hoehe ~= nil then
		local hohlraum = imBerg(W, x, hoehe, z)
		if hohlraum then
			local weg, _, y = W.naechsterWeg(x, z, nil, hoehe)
			if weg and y then
				return y, "Strasse", true
			end
			return hohlraum.boden, "Gelaende", true
		end
	end
	local y, art = bodenUeberTage(W, x, z, hoehe)
	return y, art, if hoehe ~= nil then false else nil
end

-- Art eines kurzen Querfeldein-Teils von a nach b: "Strasse" nur, wenn es ganz auf einer Straße
-- liegt (Anfang, Mitte und Ende), sonst entscheidet das Gelände in der Mitte.
-- hoehe (wahlweise): Frage-Höhe des Stücks (siehe frageHoehe und bodenAn).
local function teilArt(W, ax: number, az: number, bx: number, bz: number, hoehe: number?): string
	local mx, mz = (ax + bx) / 2, (az + bz) / 2
	local _, art = bodenAn(W, mx, mz, hoehe)
	if art == "Strasse" then
		local _, artA = bodenAn(W, ax, az, hoehe)
		local _, artB = bodenAn(W, bx, bz, hoehe)
		if artA == "Strasse" and artB == "Strasse" then
			return "Strasse"
		end
		local _, artMitte = gelaendeAn(W, mx, mz)
		return artMitte
	end
	return art
end

-- Kosten eines Querfeldein-Stücks von a nach b: Länge mal Faktor, Wasser-Anteil aus Proben.
-- Dazu kommen steile Hänge: Zwischen zwei Proben ist alles bis zur Steigung EINSTELLUNG.Steil frei,
-- jeder Stud Höhe darüber kostet EINSTELLUNG.SteilKosten (bergauf wie bergab). So führt die Route
-- die Vulkanspirale hinauf statt gerade den Kegel hoch; sanfte Hügel bleiben so billig wie vorher.
-- ay/by: Höhe an den Enden, wenn bekannt (Knoten einer Straße), sonst wird der Boden gemessen.
-- tiefA/tiefB (nur mit Höhen, sonst nil): Liegt das Ende im Berg (Weltkarte.imBerg)? Dann fragen alle
-- Proben mit frageHoehe: Ein Stück mit einem Ende im Stollen bleibt im Berg, eines ohne über Tage.
-- Ein Schritt durch den Fels (durchFels) macht das Stück unpassierbar (Kosten math.huge): Zwischen
-- Hang und Stollen geht es nur durchs Mundloch, wo Hof und Bohlen gleich hoch liegen.
-- Liefert (Kosten, nass) mit nass = true, wenn mindestens eine Probe im Wasser lag.
local function querfeldeinKosten(
	W,
	ax: number,
	az: number,
	bx: number,
	bz: number,
	ay: number?,
	by: number?,
	tiefA: boolean?,
	tiefB: boolean?
): (number, boolean)
	local laenge = abstand2D(ax, az, bx, bz)
	if laenge < 1e-6 then
		return 0, false
	end
	local proben = math.max(1, math.ceil(laenge / EINSTELLUNG.Probe))
	local stueck = laenge / proben
	local nass = 0
	local steil = 0 -- Höhen-Studs, die steiler als EINSTELLUNG.Steil liegen
	local frage = frageHoehe(tiefA, tiefB)
	local vorY = ay or (bodenAn(W, ax, az, frage))
	local vorTief = tiefA
	local vorAbstand = stueck / 2 -- vom Anfang bis zur ersten Probe ist es ein halber Abschnitt
	for i = 1, proben do
		local t = (i - 0.5) / proben -- Mitte jedes Abschnitts
		local x, z = ax + (bx - ax) * t, az + (bz - az) * t
		local y, art, tief = bodenAn(W, x, z, frage)
		if art == "Wasser" then
			nass += 1
		end
		if frage and (durchFels(vorTief, tief, y - vorY) or (not tief and imBerg(W, x, y, z))) then
			return math.huge, nass > 0
		end
		steil += math.max(0, math.abs(y - vorY) - EINSTELLUNG.Steil * vorAbstand)
		vorY, vorTief, vorAbstand = y, tief, stueck
	end
	local endY = by or (bodenAn(W, bx, bz, frage))
	if frage and durchFels(vorTief, tiefB, endY - vorY) then
		return math.huge, nass > 0
	end
	-- dieselbe Prüfung an den Stellen der Ausgabe (Netz:route schneidet in Teile von EINSTELLUNG.Stueck):
	-- Die Pfeile sollen nie durch den Fels oder über den Vorbau führen, auch nicht an einer Ecke
	if frage and nahAmBerg(W, ax, az, bx, bz) then
		local teile = math.max(1, math.ceil(laenge / EINSTELLUNG.Stueck))
		local y0, tief0 = ay or (bodenAn(W, ax, az, frage)), tiefA
		for k = 1, teile do
			local x, z = ax + (bx - ax) * k / teile, az + (bz - az) * k / teile
			local y, tief = endY, tiefB
			if k < teile then
				local yk, _, tk = bodenAn(W, x, z, frage)
				y, tief = yk, tk
				if not tief and imBerg(W, x, y, z) then
					return math.huge, nass > 0
				end
			end
			if durchFels(tief0, tief, y - y0) then
				return math.huge, nass > 0
			end
			y0, tief0 = y, tief
		end
	end
	steil += math.max(0, math.abs(endY - vorY) - EINSTELLUNG.Steil * stueck / 2)
	local anteil = nass / proben
	local preis = laenge * (EINSTELLUNG.Gelaende * (1 - anteil) + EINSTELLUNG.Wasser * anteil)
	return preis + EINSTELLUNG.SteilKosten * steil, nass > 0
end

----------------------------------------------------------------------
-- Aufbau des Netzes
----------------------------------------------------------------------

-- Tastet eine Straße neu ab: Punkte etwa alle KnotenAbstand Studs, beide Enden bleiben.
-- Jeder Punkt: { x, y, z, s } mit s = Weg ab dem Anfang der Straße.
-- ecken = true (Gehwege): Die Eckpunkte der Linie bleiben zusätzlich erhalten. Gehwege sind von
-- Hand gesetzt, ihre Knicke und Höhenwechsel (Treppe, Stegkante) dürfen nicht verschwinden.
local function abtasten(punkte, ecken: boolean?): ({ any }, number)
	local n = #punkte
	local weg = table.create(n)
	weg[1] = 0
	for i = 2, n do
		weg[i] = weg[i - 1] + abstand2D(punkte[i - 1].X, punkte[i - 1].Z, punkte[i].X, punkte[i].Z)
	end
	local gesamt = weg[n]
	local stuecke = math.max(1, math.floor(gesamt / EINSTELLUNG.KnotenAbstand + 0.5))
	local stellen = table.create(stuecke + 1)
	for k = 0, stuecke do
		table.insert(stellen, if k == stuecke then gesamt else gesamt * k / stuecke)
	end
	if ecken then
		-- Eckpunkte dazu; gleichmäßige Stellen, die fast auf einer Ecke liegen, fallen weg
		local mitEcken = table.clone(weg)
		for _, s in stellen do
			local nah = false
			for _, e in weg do
				if math.abs(s - e) < 3 then
					nah = true
					break
				end
			end
			if not nah then
				table.insert(mitEcken, s)
			end
		end
		table.sort(mitEcken)
		stellen = {}
		for _, s in mitEcken do
			if #stellen == 0 or s - stellen[#stellen] > 0.05 then
				table.insert(stellen, s)
			end
		end
	end
	local liste = table.create(#stellen)
	local i = 1
	for _, s in stellen do
		while i < n - 1 and weg[i + 1] < s do
			i += 1
		end
		local a, b = punkte[i], punkte[math.min(i + 1, n)]
		local laenge = weg[math.min(i + 1, n)] - weg[i]
		local t = if laenge > 1e-9 then math.clamp((s - weg[i]) / laenge, 0, 1) else 0
		table.insert(liste, {
			x = a.X + (b.X - a.X) * t,
			y = a.Y + (b.Y - a.Y) * t,
			z = a.Z + (b.Z - a.Z) * t,
			s = s,
		})
	end
	return liste, gesamt
end

function Wegfinder.neu(W, pause: (() -> ())?)
	assert(type(W) == "table" and type(W.Strassen) == "table", "Wegfinder.neu braucht das Weltkarte-Modul")
	local function warte()
		if pause then
			pause()
		end
	end

	-- 1. Jede Straße neu abtasten. Die Gehwege aus Weltkarte.Wege (Werkhof, Hofweg, Stege ...)
	--    kommen genauso dazu: Sie verbinden die Straßenenden mit den Zielen in den Zonen.
	local linien = {}
	local alleLinien = table.clone(W.Strassen)
	if type(W.Wege) == "table" then
		for _, weg in W.Wege do
			table.insert(alleLinien, { id = weg.id, art = "Weg", breite = weg.breite, punkte = weg.punkte, weg = weg })
		end
	end
	for _, strasse in alleLinien do
		if type(strasse.punkte) == "table" and #strasse.punkte >= 2 then
			local punkte, laenge = abtasten(strasse.punkte, strasse.weg ~= nil)
			if laenge > 0.1 then
				table.insert(linien, {
					id = strasse.id,
					art = strasse.art,
					breite = strasse.breite or 0,
					weg = strasse.weg, -- der Gehweg aus Weltkarte.Wege (nil bei Straßen)
					faktor = FAKTOR[strasse.art] or 1,
					punkte = punkte,
					einfuegen = {}, -- zusätzliche Punkte (Kreuzungen, Anschlüsse), später einsortiert
				})
			end
		end
	end
	warte()

	-- Alle Strecken der neu abgetasteten Straßen in ein Raster (für Kreuzungen und Anschlüsse)
	local streckenRaster = {}
	for li, linie in linien do
		local p = linie.punkte
		for i = 1, #p - 1 do
			rasterStrecke(streckenRaster, p[i].x, p[i].z, p[i + 1].x, p[i + 1].z, 1, { li, i })
		end
	end

	-- Punkt auf Strecke i einer Linie, Anteil t
	local function punktAuf(linie, i: number, t: number)
		local a, b = linie.punkte[i], linie.punkte[i + 1]
		return {
			x = a.x + (b.x - a.x) * t,
			y = a.y + (b.y - a.y) * t,
			z = a.z + (b.z - a.z) * t,
			s = a.s + (b.s - a.s) * t,
		}
	end

	-- Zähler für Tests und Fehlersuche
	local statistik = { kreuzungen = 0, endAnschluesse = 0, nahKanten = 0, platzKanten = 0, freiKanten = 0 }

	-- 2a. Kreuzungen: wo sich Strecken verschiedener Straßen schneiden, bekommen beide Straßen
	--     dort einen Punkt (gleiche Lage, also später ein gemeinsamer Knoten).
	local geprueft = {}
	for _, liste in streckenRaster do
		for m = 1, #liste do
			local e1 = liste[m]
			for k = m + 1, #liste do
				local e2 = liste[k]
				local l1, l2 = e1[1], e2[1]
				if l1 ~= l2 then
					-- jedes Paar nur einmal prüfen (es kann in mehreren Zellen liegen)
					local a, b = if l1 < l2 then e1 else e2, if l1 < l2 then e2 else e1
					local paar = (a[1] * 4096 + a[2]) * 16777216 + (b[1] * 4096 + b[2])
					if not geprueft[paar] then
						geprueft[paar] = true
						local la, lb = linien[a[1]], linien[b[1]]
						local pa0, pa1 = la.punkte[a[2]], la.punkte[a[2] + 1]
						local pb0, pb1 = lb.punkte[b[2]], lb.punkte[b[2] + 1]
						local t, u = schnitt(pa0.x, pa0.z, pa1.x, pa1.z, pb0.x, pb0.z, pb1.x, pb1.z)
						if t and u then
							local qa, qb = punktAuf(la, a[2], t), punktAuf(lb, b[2], u)
							if math.abs(qa.y - qb.y) < EINSTELLUNG.HoehenFang then
								-- gemeinsame Lage, mittlere Höhe
								local y = (qa.y + qb.y) / 2
								qa.y, qb.y = y, y
								qb.x, qb.z = qa.x, qa.z
								table.insert(la.einfuegen, qa)
								statistik.kreuzungen += 1
								table.insert(lb.einfuegen, qb)
							end
						end
					end
				end
			end
		end
	end
	warte()

	-- 2b. Straßenenden: an die nächste Stelle jeder anderen Straße in der Nähe anschließen.
	--     Dort bekommt die andere Straße einen Punkt, später entsteht eine Kante Ende -> Punkt.
	local anschluesse = {}
	for li, linie in linien do
		for _, ende in { linie.punkte[1], linie.punkte[#linie.punkte] } do
			local beste = {} -- je andere Linie: { abstand, strecke, t }
			rasterUmkreis(streckenRaster, ende.x, ende.z, EINSTELLUNG.EndeFang, function(e)
				if e[1] == li then
					return
				end
				local andere = linien[e[1]]
				local p0, p1 = andere.punkte[e[2]], andere.punkte[e[2] + 1]
				local d, t = streckenAbstand(ende.x, ende.z, p0.x, p0.z, p1.x, p1.z)
				local alt = beste[e[1]]
				if d <= EINSTELLUNG.EndeFang and (not alt or d < alt[1]) then
					beste[e[1]] = { d, e[2], t }
				end
			end)
			for lj, b in beste do
				local q = punktAuf(linien[lj], b[2], b[3])
				if math.abs(q.y - ende.y) < EINSTELLUNG.HoehenFang then
					table.insert(linien[lj].einfuegen, q)
					table.insert(anschluesse, { ende, q })
					statistik.endAnschluesse += 1
				end
			end
		end
	end
	warte()

	-- 3. Knoten anlegen. Punkte an fast gleicher Stelle (und ähnlicher Höhe) werden ein Knoten.
	local kx, ky, kz = {}, {}, {} -- Lage der Knoten
	local kStrassen = {} -- je Knoten: { [Linien-Nummer] = true }
	local nachbar, kosten, kantenArt = {}, {}, {} -- je Knoten: Listen der Kanten
	local knotenRaster = {}

	local function knotenAn(x: number, y: number, z: number): number
		local gefunden, bestD = nil, EINSTELLUNG.Verschmelzen
		rasterUmkreis(knotenRaster, x, z, EINSTELLUNG.Verschmelzen, function(k)
			local d = abstand2D(x, z, kx[k], kz[k])
			if d <= bestD and math.abs(ky[k] - y) < EINSTELLUNG.HoehenFang then
				gefunden, bestD = k, d
			end
		end)
		if gefunden then
			return gefunden
		end
		local k = #kx + 1
		kx[k], ky[k], kz[k] = x, y, z
		kStrassen[k] = {}
		nachbar[k], kosten[k], kantenArt[k] = {}, {}, {}
		rasterRein(knotenRaster, x, z, k)
		return k
	end

	-- Kante in beide Richtungen; gibt es sie schon, gilt die billigere.
	local function kante(a: number, b: number, preis: number, art: number)
		if a == b then
			return
		end
		for i, n in nachbar[a] do
			if n == b then
				if preis < kosten[a][i] then
					kosten[a][i], kantenArt[a][i] = preis, art
					for j, m in nachbar[b] do
						if m == a then
							kosten[b][j], kantenArt[b][j] = preis, art
						end
					end
				end
				return
			end
		end
		table.insert(nachbar[a], b)
		table.insert(kosten[a], preis)
		table.insert(kantenArt[a], art)
		table.insert(nachbar[b], a)
		table.insert(kosten[b], preis)
		table.insert(kantenArt[b], art)
	end

	for li, linie in linien do
		-- Zusatzpunkte nach dem Weg einsortieren
		local alle = table.clone(linie.punkte)
		for _, q in linie.einfuegen do
			table.insert(alle, q)
		end
		table.sort(alle, function(a, b)
			return a.s < b.s
		end)
		local vorher = nil
		for _, p in alle do
			local k = knotenAn(p.x, p.y, p.z)
			kStrassen[k][li] = true
			if vorher and vorher ~= k then
				kante(vorher, k, abstand2D(kx[vorher], kz[vorher], kx[k], kz[k]) * linie.faktor, KANTE_STRASSE)
			end
			vorher = k
		end
	end
	for _, paar in anschluesse do
		local a = knotenAn(paar[1].x, paar[1].y, paar[1].z)
		local b = knotenAn(paar[2].x, paar[2].y, paar[2].z)
		kante(a, b, abstand2D(kx[a], kz[a], kx[b], kz[b]), KANTE_STRASSE)
	end
	warte()

	-- Haben zwei Knoten eine gemeinsame Straße?
	local function gemeinsameStrasse(a: number, b: number): boolean
		for li in kStrassen[a] do
			if kStrassen[b][li] then
				return true
			end
		end
		return false
	end
	local function sindNachbarn(a: number, b: number): boolean
		for _, n in nachbar[a] do
			if n == b then
				return true
			end
		end
		return false
	end

	-- 4. Sehr nahe Knoten verschiedener Straßen verbinden (Kreuzungen, Einmündungen)
	local knotenZahl = #kx
	-- Knoten, an die niemand querfeldein anschließen darf: Sie liegen nur auf Gehwegen mit
	-- anschluss = false (Stege hoch über dem Wasser, Wege hinter Zäunen, Wege bis vor eine Tür).
	-- Solche Wege erreicht man nur über das Netz oder von ihrem eigenen Fangbereich aus.
	local nurWeg = {}
	for k = 1, knotenZahl do
		local gesperrt = next(kStrassen[k]) ~= nil
		for li in kStrassen[k] do
			local weg = linien[li].weg
			if not weg or weg.anschluss ~= false then
				gesperrt = false
				break
			end
		end
		nurWeg[k] = gesperrt
	end
	for a = 1, knotenZahl do
		rasterUmkreis(knotenRaster, kx[a], kz[a], EINSTELLUNG.KreuzFang, function(b)
			if b > a and math.abs(ky[a] - ky[b]) < EINSTELLUNG.HoehenFang then
				local d = abstand2D(kx[a], kz[a], kx[b], kz[b])
				if d < EINSTELLUNG.KreuzFang and not gemeinsameStrasse(a, b) and not sindNachbarn(a, b) then
					kante(a, b, d, KANTE_STRASSE)
					statistik.nahKanten += 1
				end
			end
		end)
	end
	warte()

	-- 5. Sackgassen, die nahe beieinander enden, über den Platz verbinden (nicht über Wasser)
	-- (nur Straßen: Gehwege enden absichtlich vor Türen, Theken und am Stegende)
	local sackgassen = {}
	for k = 1, knotenZahl do
		local nurStrassen = true
		for li in kStrassen[k] do
			if linien[li].weg then
				nurStrassen = false
			end
		end
		if #nachbar[k] == 1 and nurStrassen then
			table.insert(sackgassen, k)
		end
	end
	for i = 1, #sackgassen do
		for j = i + 1, #sackgassen do
			local a, b = sackgassen[i], sackgassen[j]
			local d = abstand2D(kx[a], kz[a], kx[b], kz[b])
			if d <= EINSTELLUNG.PlatzFang and not gemeinsameStrasse(a, b) then
				local trocken = true
				local proben = math.max(1, math.ceil(d / 4))
				for p = 1, proben - 1 do
					local t = p / proben
					local _, art = bodenAn(W, kx[a] + (kx[b] - kx[a]) * t, kz[a] + (kz[b] - kz[a]) * t)
					if art == "Wasser" then
						trocken = false
						break
					end
				end
				if trocken then
					kante(a, b, d * EINSTELLUNG.Gelaende, KANTE_PLATZ)
					statistik.platzKanten += 1
				end
			end
		end
	end
	warte()

	-- Knoten im Berg (Bergwerk: Vorbau, Stollen, Erzgang, Kristallhöhle), für Routen mit Höhen
	local kTief = table.create(knotenZahl, false)
	for k = 1, knotenZahl do
		kTief[k] = imBerg(W, kx[k], ky[k], kz[k]) ~= nil
	end

	-- 6. Freie Punkte (Weltkarte.Freipunkte, Bergwerk: neben dem Vorbau): Knoten ohne Straße, querfeldein
	--    über Tage verbunden mit den anderen freien Punkten bis FreiVerbinden und mit dem nächsten Knoten über
	--    Tage in diesem Umkreis (ohne Fels, nicht über den Vorbau). Sie stehen nicht im Knoten-Raster: Nur
	--    Start und Ziel mit Höhe über Tage schließen an sie an (Netz:anschluesse), sonst bleibt alles gleich.
	local frei = {}
	if type(W.Freipunkte) == "table" then
		for _, f in W.Freipunkte do
			if istZahl(f.x) and istZahl(f.z) then
				local k = #kx + 1
				kx[k], ky[k], kz[k] = f.x, (bodenAn(W, f.x, f.z, OBEN)), f.z
				kStrassen[k] = {}
				nachbar[k], kosten[k], kantenArt[k] = {}, {}, {}
				nurWeg[k], kTief[k] = false, false
				table.insert(frei, k)
			end
		end
	end
	knotenZahl = #kx
	local weit = EINSTELLUNG.FreiVerbinden
	local function verbindeFrei(a: number, b: number): boolean
		local preis = querfeldeinKosten(W, kx[a], kz[a], kx[b], kz[b], ky[a], ky[b], false, kTief[b])
		if preis < math.huge then
			kante(a, b, preis, KANTE_PLATZ)
			statistik.freiKanten += 1
			return true
		end
		return false
	end
	for i, a in frei do
		for j = i + 1, #frei do
			local b = frei[j]
			if abstand2D(kx[a], kz[a], kx[b], kz[b]) <= weit then
				verbindeFrei(a, b)
			end
		end
		local nah = {}
		rasterUmkreis(knotenRaster, kx[a], kz[a], weit, function(k)
			local d = abstand2D(kx[a], kz[a], kx[k], kz[k])
			if d <= weit and not nurWeg[k] and not kTief[k] then
				table.insert(nah, { k, d })
			end
		end)
		table.sort(nah, function(p, q)
			return p[2] < q[2] or (p[2] == q[2] and p[1] < q[1])
		end)
		for _, c in nah do
			if verbindeFrei(a, c[1]) then
				break
			end
		end
	end
	warte()

	local netz = setmetatable({
		W = W,
		x = kx,
		y = ky,
		z = kz,
		tief = kTief,
		strassen = kStrassen,
		nachbar = nachbar,
		kosten = kosten,
		kantenArt = kantenArt,
		raster = knotenRaster,
		knotenZahl = knotenZahl,
		linienZahl = #linien,
		linien = linien,
		nurWeg = nurWeg,
		frei = frei,
		streckenRaster = streckenRaster,
		sackgassen = sackgassen,
		statistik = statistik,
	}, Netz)
	return netz
end

----------------------------------------------------------------------
-- Binär-Heap (kleinster Wert oben) für A*
----------------------------------------------------------------------

local function heapRein(werte: { number }, dinge: { number }, wert: number, ding: number)
	local i = #werte + 1
	werte[i], dinge[i] = wert, ding
	while i > 1 do
		local oben = i // 2
		if werte[oben] <= werte[i] then
			break
		end
		werte[oben], werte[i] = werte[i], werte[oben]
		dinge[oben], dinge[i] = dinge[i], dinge[oben]
		i = oben
	end
end

local function heapRaus(werte: { number }, dinge: { number }): (number, number)
	local wert, ding = werte[1], dinge[1]
	local n = #werte
	werte[1], dinge[1] = werte[n], dinge[n]
	werte[n], dinge[n] = nil, nil
	n -= 1
	local i = 1
	while true do
		local l, r = i * 2, i * 2 + 1
		local klein = i
		if l <= n and werte[l] < werte[klein] then
			klein = l
		end
		if r <= n and werte[r] < werte[klein] then
			klein = r
		end
		if klein == i then
			break
		end
		werte[klein], werte[i] = werte[i], werte[klein]
		dinge[klein], dinge[i] = dinge[i], dinge[klein]
		i = klein
	end
	return wert, ding
end

----------------------------------------------------------------------
-- Suche
----------------------------------------------------------------------

-- Zu welchem Gehweg (Weltkarte.Wege) gehört der Punkt? Liefert die Linien-Nummer im Netz und den
-- Abstand, oder nil. Wer auf einer Straße steht, gehört zu keinem Gehweg. Wer auf der Fläche eines
-- Gehwegs steht (breite / 2), gehört zu ihm; sonst der Gehweg, in dessen Fangbereich (fang) der
-- Punkt am tiefsten liegt.
-- py (wahlweise): Höhe des Punktes. Ein Weg unter Tage zählt nur, wo er für den Punkt gilt
-- (Weltkarte.wegGilt, mit der Fläche an der nächsten Stelle der Mittellinie): nicht auf dem Hang.
function Netz:eigenerWeg(px: number, pz: number, py: number?): (number?, number?)
	local aufStrasse = false
	-- (die Strecken stehen nur mit 1 Stud Rand im Raster, darum so weit suchen wie die halbe Breite)
	rasterUmkreis(self.streckenRaster, px, pz, 12, function(e)
		local linie = self.linien[e[1]]
		if not aufStrasse and not linie.weg then
			local a, b = linie.punkte[e[2]], linie.punkte[e[2] + 1]
			if streckenAbstand(px, pz, a.x, a.z, b.x, b.z) <= linie.breite / 2 then
				aufStrasse = true
			end
		end
	end)
	if aufStrasse then
		return nil, nil
	end
	-- Rang: 1 = auf der Fläche des Wegs, 2 = im Fangbereich (fang), 3 = im Rechteck (flaeche).
	-- Der kleinste Rang gewinnt, bei gleichem Rang der Weg, dem der Punkt am nächsten liegt.
	local besteLinie, besteD, besterRang, besterWert = nil, nil, 4, math.huge
	for li, linie in self.linien do
		local weg = linie.weg
		if weg then
			local d, wegY = math.huge, nil
			local p = weg.punkte
			for i = 1, #p - 1 do
				local di, t = streckenAbstand(px, pz, p[i].X, p[i].Z, p[i + 1].X, p[i + 1].Z)
				if di < d then
					d, wegY = di, p[i].Y + (p[i + 1].Y - p[i].Y) * t
				end
			end
			local f = weg.flaeche
			local rang, wert = nil, 0
			if wegY and not wegGilt(self.W, weg, wegY, px, pz, py) then
				rang = nil -- auf dem Hang über dem Stollen: gehört nicht zu diesem Weg im Berg
			elseif d <= weg.breite / 2 then
				rang, wert = 1, d / math.max(weg.breite / 2, 1e-6)
			elseif weg.fang and d <= weg.fang then
				rang, wert = 2, d / weg.fang
			elseif f and px >= f.x0 and px <= f.x1 and pz >= f.z0 and pz <= f.z1 then
				rang, wert = 3, d
			end
			if rang and (rang < besterRang or (rang == besterRang and wert < besterWert)) then
				besteLinie, besteD, besterRang, besterWert = li, d, rang, wert
			end
		end
	end
	return besteLinie, besteD
end

-- Anschlüsse eines Punktes ans Netz. Gehört er zu einem Gehweg (siehe eigenerWeg), nur an Knoten
-- dieses Gehwegs in der Nähe: Wer im Feld, auf dem Steg oder vor der Theke steht, folgt dem Weg.
-- Sonst zuerst je Straße der nächste Knoten (nächste Straßen
-- zuerst), dann weitere Knoten, die mindestens AnschlussStreuung von den schon gewählten Knoten
-- derselben Straße entfernt sind (so kann eine lange Straße, etwa die Vulkanspirale, an mehreren
-- Stellen erreicht werden). Höchstens AnschlussZahl Knoten im Umkreis AnschlussRadius.
-- Ist im Umkreis nichts (draußen auf dem Meer, Inseln), die AnschlussNotfall nächsten Straßen.
-- Knoten, die mehr als HoehenSprung über oder unter dem Boden am Punkt liegen (die untere Windung
-- der Vulkanspirale, eine Brücke hoch über dem Kanal), werden nur genommen, wenn es sonst keine gibt.
-- hoehe (wahlweise): Höhe des Punktes (Bergwerk, siehe bodenAn). Dann zählen Knoten auf der anderen
-- Seite des Fels (im Berg unter dem Hang, auf dem Hang über dem Stollen) gar nicht, auch nicht zur Not.
-- pause (wahlweise, wie bei Netz:route): wird nach jedem bepreisten Knoten aufgerufen. Am Bergwerk
-- werden viele Knoten verworfen und dafür weiter entfernte bepreist.
-- Liefert ({ { knoten, kosten }, ... }, notfall: boolean).
function Netz:anschluesse(
	px: number,
	pz: number,
	wegLinie: number?,
	wegAbstand: number?,
	hoehe: number?,
	pause: (() -> ())?
): ({ { number } }, boolean)
	local py, _, ptief = bodenAn(self.W, px, pz, hoehe)
	local kTief = if ptief ~= nil then self.tief else nil -- nur mit Höhe
	local function jenseits(k: number): boolean -- Knoten auf der anderen Seite des Fels
		return kTief ~= nil and durchFels(ptief, kTief[k], self.y[k] - py)
	end
	local function kostenBis(k: number): number
		local kt = kTief and kTief[k]
		local preis = querfeldeinKosten(self.W, px, pz, self.x[k], self.z[k], py, self.y[k], ptief, kt)
		if pause then
			pause()
		end
		return preis
	end
	if wegLinie then
		local liste = {}
		local radius = (wegAbstand or 0) + EINSTELLUNG.WegAnschluss
		rasterUmkreis(self.raster, px, pz, radius, function(k)
			local d = abstand2D(px, pz, self.x[k], self.z[k])
			if self.strassen[k][wegLinie] and d <= radius then
				table.insert(liste, { k, d })
			end
		end)
		table.sort(liste, function(a, b)
			return a[2] < b[2]
		end)
		local ergebnis = {}
		for i = 1, math.min(#liste, EINSTELLUNG.AnschlussZahl) do
			local k = liste[i][1]
			table.insert(ergebnis, { k, kostenBis(k) })
		end
		if #ergebnis > 0 then
			return ergebnis, false
		end
	end
	local r = EINSTELLUNG.AnschlussRadius
	local kandidaten = {} -- { knoten, abstand }
	local zuHochOderTief = {} -- dieselben, aber zu weit über oder unter dem Punkt
	rasterUmkreis(self.raster, px, pz, r, function(k)
		local d = abstand2D(px, pz, self.x[k], self.z[k])
		if d <= r and not self.nurWeg[k] and not jenseits(k) then
			if math.abs(self.y[k] - py) <= EINSTELLUNG.HoehenSprung then
				table.insert(kandidaten, { k, d })
			else
				table.insert(zuHochOderTief, { k, d })
			end
		end
	end)
	if #kandidaten == 0 then
		kandidaten = zuHochOderTief
	end
	local grenze = EINSTELLUNG.AnschlussZahl
	local notfall = #kandidaten == 0
	if notfall then
		for k = 1, self.knotenZahl do
			if not self.nurWeg[k] and not jenseits(k) then
				table.insert(kandidaten, { k, abstand2D(px, pz, self.x[k], self.z[k]) })
			end
		end
		grenze = EINSTELLUNG.AnschlussNotfall
	end
	table.sort(kandidaten, function(a, b)
		return a[2] < b[2]
	end)

	local gewaehlt, schon = {}, {} -- gewaehlt: { { knoten, kosten }, ... }
	local proStrasse = {} -- [Linie] = Liste der gewählten Knoten
	local function waehle(k: number)
		schon[k] = true
		local preis = kostenBis(k)
		if preis == math.huge then
			return -- (nur mit Höhe) durch den Fels oder über den Vorbau: kein Anschluss
		end
		table.insert(gewaehlt, { k, preis })
		for li in self.strassen[k] do
			proStrasse[li] = proStrasse[li] or {}
			table.insert(proStrasse[li], k)
		end
	end
	local function runden(liste)
		-- Runde 1: der nächste Knoten jeder Straße
		for _, c in liste do
			if #gewaehlt >= grenze then
				break
			end
			local neueStrasse = false
			for li in self.strassen[c[1]] do
				if not proStrasse[li] then
					neueStrasse = true
				end
			end
			if neueStrasse and not schon[c[1]] then
				waehle(c[1])
			end
		end
		-- Runde 2 (nicht im Notfall): weitere, gut verteilte Knoten
		if not notfall then
			local streuung = EINSTELLUNG.AnschlussStreuung
			for _, c in liste do
				if #gewaehlt >= grenze then
					break
				end
				local k = c[1]
				local frei = not schon[k]
				if frei then
					for li in self.strassen[k] do
						for _, m in proStrasse[li] or {} do
							if abstand2D(self.x[k], self.z[k], self.x[m], self.z[m]) < streuung then
								frei = false
								break
							end
						end
					end
				end
				if frei then
					waehle(k)
				end
			end
		end
	end
	runden(kandidaten)
	-- (nur mit Höhe) Ist keiner davon ohne Fels zu erreichen (Hang neben dem Vorbau), dann die Knoten,
	-- die höher oder tiefer liegen
	if #gewaehlt == 0 and kandidaten ~= zuHochOderTief and #zuHochOderTief > 0 then
		table.sort(zuHochOderTief, function(a, b)
			return a[2] < b[2]
		end)
		runden(zuHochOderTief)
	end
	-- (nur mit Höhe, über Tage) dazu die freien Punkte im Umkreis FreiFang, auch weit tiefer oder höher:
	-- Sie liegen auf dem Gelände, und die Kosten zählen den Hang mit. Vom Hang neben dem Vorbau führen
	-- sonst alle Linien zum Hof über den Vorbau.
	if ptief == false then
		for _, k in self.frei do
			if not schon[k] and abstand2D(px, pz, self.x[k], self.z[k]) <= EINSTELLUNG.FreiFang then
				waehle(k)
			end
		end
	end
	return gewaehlt, notfall
end

-- A* vom Start (ax, az) zum Ziel (bx, bz). Liefert die Knotenfolge (0 = Start, -1 = Ziel)
-- und je Schritt die Kantenart (KANTE_STRASSE oder KANTE_PLATZ, 0 = querfeldein).
-- pause (oder nil) wird ab und zu aufgerufen und darf warten (siehe Netz:route).
-- ay, by (wahlweise): Höhe von Start und Ziel (siehe Netz:route).
function Netz:suche(
	ax: number,
	az: number,
	bx: number,
	bz: number,
	pause: (() -> ())?,
	ay: number?,
	by: number?
): ({ number }?, { number }?)
	local function warte()
		if pause then
			pause()
		end
	end
	local START, ZIEL = 0, -1
	local startWeg, startAbstand = self:eigenerWeg(ax, az, ay)
	local zielWeg, zielAbstand = self:eigenerWeg(bx, bz, by)
	local startKanten, startNotfall = self:anschluesse(ax, az, startWeg, startAbstand, ay, pause)
	warte()
	local zielKanten, zielNotfall = self:anschluesse(bx, bz, zielWeg, zielAbstand, by, pause)
	warte()
	local zielKosten = {} -- [Knoten] = Kosten vom Knoten zum Ziel
	for _, a in zielKanten do
		zielKosten[a[1]] = a[2]
	end
	-- Direkter Weg Start -> Ziel (Kosten wie die Anschlüsse). Ist er länger als AnschlussRadius und
	-- haben beide Punkte Straßen in der Nähe, gilt er nur, wenn er ganz trocken bleibt. Sonst wäre
	-- eine lange Luftlinie quer durch den Kanal manchmal billiger als der Weg über die Brücke.
	local direkt = nil
	do
		-- mit bekannter Höhe den Boden an den Enden messen wie bei den Anschlüssen (Bergwerk)
		local startY, zielY, startTief, zielTief = nil, nil, nil, nil
		if ay and by then
			local sy, _, st = bodenAn(self.W, ax, az, ay)
			local zy, _z, zt = bodenAn(self.W, bx, bz, by)
			startY, zielY, startTief, zielTief = sy, zy, st, zt
		end
		local preis, nass = querfeldeinKosten(self.W, ax, az, bx, bz, startY, zielY, startTief, zielTief)
		local weit = abstand2D(ax, az, bx, bz) > EINSTELLUNG.AnschlussRadius
		-- Gehört Start oder Ziel zu einem Gehweg, gibt es den direkten Weg nur auf demselben Gehweg
		local gleicherWeg = startWeg == zielWeg
		if gleicherWeg and not (weit and nass and not startNotfall and not zielNotfall) then
			direkt = preis
		end
	end

	local g = { [START] = 0 } -- bisher billigste Kosten bis zum Knoten
	local von, wie = {}, {} -- Vorgänger und Kantenart dorthin
	local fertig = {}
	local werte, dinge = {}, {}
	local function schaetze(k: number): number
		if k == ZIEL then
			return 0
		elseif k == START then
			return abstand2D(ax, az, bx, bz)
		end
		return abstand2D(self.x[k], self.z[k], bx, bz)
	end
	local function besser(k: number, neu: number, vorgaenger: number, art: number)
		if g[k] == nil or neu < g[k] - 1e-9 then
			g[k] = neu
			von[k], wie[k] = vorgaenger, art
			heapRein(werte, dinge, neu + schaetze(k), k)
		end
	end
	heapRein(werte, dinge, schaetze(START), START)
	local schritte = 0
	while #werte > 0 do
		schritte += 1
		if schritte % EINSTELLUNG.PauseAlle == 0 then
			warte()
		end
		local _, u = heapRaus(werte, dinge)
		if not fertig[u] then
			fertig[u] = true
			if u == ZIEL then
				break
			end
			local gu = g[u]
			if u == START then
				for _, a in startKanten do
					besser(a[1], a[2], START, 0)
				end
				if direkt then
					besser(ZIEL, direkt, START, 0)
				end
			else
				local nachbarn, preise, arten = self.nachbar[u], self.kosten[u], self.kantenArt[u]
				for i, n in nachbarn do
					if not fertig[n] then
						besser(n, gu + preise[i], u, arten[i])
					end
				end
				local zk = zielKosten[u]
				if zk then
					besser(ZIEL, gu + zk, u, 0)
				end
			end
		end
	end
	if not fertig[ZIEL] then
		return nil, nil
	end
	local folge, arten = { ZIEL }, {}
	local k = ZIEL
	while k ~= START do
		table.insert(arten, 1, wie[k])
		k = von[k]
		table.insert(folge, 1, k)
	end
	return folge, arten
end

----------------------------------------------------------------------
-- Ausgabe: Punkte zusammensetzen und vereinfachen
----------------------------------------------------------------------

-- Douglas-Peucker für einen Abschnitt gleicher Art (Index a bis e, beide bleiben).
-- Ein Punkt bleibt, wenn er seitlich mehr als Vereinfachen oder in der Höhe mehr als
-- HoehenToleranz von der Verbindungslinie abweicht. Markiert behaltene Punkte in `behalten`.
local function vereinfache(punkte, a: number, e: number, behalten: { boolean })
	local stapel = { a, e }
	while #stapel > 0 do
		local ende = table.remove(stapel)
		local anfang = table.remove(stapel)
		local p, q = punkte[anfang], punkte[ende]
		local weitester, weiteste = nil, 0
		for i = anfang + 1, ende - 1 do
			local r = punkte[i]
			local d, t = streckenAbstand(r.x, r.z, p.x, p.z, q.x, q.z)
			local dy = math.abs(r.y - (p.y + (q.y - p.y) * t))
			-- beides auf einen Maßstab bringen: 1 = gerade noch erlaubt
			local wert = math.max(d / EINSTELLUNG.Vereinfachen, dy / EINSTELLUNG.HoehenToleranz)
			if wert > weiteste then
				weitester, weiteste = i, wert
			end
		end
		if weitester and weiteste > 1 then
			behalten[weitester] = true
			table.insert(stapel, anfang)
			table.insert(stapel, weitester)
			table.insert(stapel, weitester)
			table.insert(stapel, ende)
		end
	end
end

function Netz:route(ax: number, az: number, bx: number, bz: number, pause: (() -> ())?, ay: number?, by: number?)
	if not (istZahl(ax) and istZahl(az) and istZahl(bx) and istZahl(bz)) then
		return nil
	end
	if pause ~= nil and type(pause) ~= "function" then
		pause = nil
	end
	-- Höhen sind wahlweise: Was keine echte Zahl ist, gilt als unbekannt. Ist nur eine bekannt, gilt
	-- für die andere das Gelände: Ein Punkt ohne Höhe liegt über Tage (auf dem Hang, nicht im Stollen
	-- darunter; im Vorbau ist der Hang weggeschnitten, dort zählt er zum Vorbau).
	if not istZahl(ay) then
		ay = nil
	end
	if not istZahl(by) then
		by = nil
	end
	local W = self.W
	if ay and not by then
		by = (gelaendeAn(W, bx, bz))
	elseif by and not ay then
		ay = (gelaendeAn(W, ax, az))
	end
	local folge, arten = self:suche(ax, az, bx, bz, pause, ay, by)
	if not folge or not arten then
		return nil
	end

	-- Lage eines Eintrags der Knotenfolge (0 = Start, -1 = Ziel)
	local function lage(k: number): (number, number?, number)
		if k == 0 then
			return ax, nil, az
		elseif k == -1 then
			return bx, nil, bz
		end
		return self.x[k], self.y[k], self.z[k]
	end

	-- Mit Höhen: Boden und tief (im Berg) an Start und Ziel, tief der Knoten
	local startY, _, startTief = bodenAn(W, ax, az, ay)
	local zielY, _z, zielTief = bodenAn(W, bx, bz, by)
	local kTief = if ay then self.tief else nil
	local function tiefVon(k: number): boolean?
		if k == 0 then
			return startTief
		elseif k == -1 then
			return zielTief
		end
		return kTief and kTief[k]
	end

	local punkte = {}
	-- Hängt einen Punkt an. artDavor = Art des Stücks vom vorigen Punkt bis hierher.
	local function dazu(x: number, y: number, z: number, artDavor: string?, tief: boolean?)
		local letzter = punkte[#punkte]
		if letzter then
			letzter.art = artDavor or letzter.art
			if abstand2D(letzter.x, letzter.z, x, z) < 0.05 then
				return -- doppelter Punkt
			end
		end
		table.insert(punkte, { x = x, y = y, z = z, art = "Strasse", tief = tief })
	end

	local sx, _x, sz = lage(folge[1])
	dazu(sx, startY, sz, nil, startTief)
	for i = 2, #folge do
		if pause and i % 64 == 0 then
			pause()
		end
		local px, _p, pz = lage(folge[i - 1])
		local qx, qy, qz = lage(folge[i])
		local qTief = tiefVon(folge[i])
		if arten[i - 1] == KANTE_STRASSE then
			dazu(qx, qy :: number, qz, "Strasse", qTief)
		else
			-- querfeldein in kurze Teile schneiden, Art und Höhe aus dem Boden. Mit Höhen fragen alle
			-- Teile wie bei den Kosten (frageHoehe): Liegt ein Ende im Berg, bleibt das Stück im Berg,
			-- sonst über Tage (auch über dem Stollen und dem Vorbau).
			local frage = frageHoehe(tiefVon(folge[i - 1]), qTief)
			local laenge = abstand2D(px, pz, qx, qz)
			local teile = math.max(1, math.ceil(laenge / EINSTELLUNG.Stueck))
			for t = 1, teile do
				local f0, f = (t - 1) / teile, t / teile
				local x, z = px + (qx - px) * f, pz + (qz - pz) * f
				local art = teilArt(W, px + (qx - px) * f0, pz + (qz - pz) * f0, x, z, frage)
				if t == teile and qy then
					dazu(x, qy, z, art, qTief) -- Straßenknoten behält seine Höhe
				elseif t == teile and folge[i] == -1 then
					dazu(x, zielY, z, art, zielTief)
				else
					local y, _a, tief = bodenAn(W, x, z, frage)
					dazu(x, y, z, art, tief)
				end
			end
		end
	end
	if #punkte < 2 then
		-- Start und Ziel liegen aufeinander: trotzdem zwei Punkte liefern
		table.insert(punkte, { x = bx, y = zielY, z = bz, art = punkte[1].art, tief = zielTief })
	end
	-- Ende genau setzen (dazu() kann einen fast gleichen Punkt verschluckt haben)
	local letzter = punkte[#punkte]
	letzter.x, letzter.z = bx, bz
	if #punkte >= 2 then
		letzter.art = punkte[#punkte - 1].art
	end

	-- Vereinfachen, nie über einen Wechsel der Art (oder zwischen Berg und über Tage) hinweg
	local behalten = { [1] = true, [#punkte] = true }
	local anfang = 1
	for i = 2, #punkte do
		local wechsel = punkte[i].art ~= punkte[anfang].art or punkte[i].tief ~= punkte[anfang].tief
		if i == #punkte or wechsel then
			behalten[i] = true
			vereinfache(punkte, anfang, i, behalten)
			anfang = i
		end
	end
	local ergebnis = {}
	local gesamt = 0
	for i, p in punkte do
		if behalten[i] then
			local vor = ergebnis[#ergebnis]
			if vor then
				gesamt += abstand2D(vor.x, vor.z, p.x, p.z)
			end
			table.insert(ergebnis, p)
		end
	end
	return { punkte = ergebnis, laenge = gesamt }
end

Wegfinder._intern = {
	abtasten = abtasten,
	bodenAn = bodenAn,
	querfeldeinKosten = querfeldeinKosten,
	heapRein = heapRein,
	heapRaus = heapRaus,
}

return Wegfinder
