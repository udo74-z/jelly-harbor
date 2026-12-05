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
--      Im Glitzerdom (Weltkarte.KristallForm.hindernisse) gehen der direkte Weg und, wenn kein
--      Anschluss frei ist, die Anschlüsse über Punkte am Rand der Kreise um Kristallbaum, Drusen und
--      Pfosten herum; durch einen Kreis nur mit HindernisStrafe (zwischen Drusen eingeschlossen).
--      Kein Stück (auch nicht beim Vereinfachen) kommt dort der Höhlenwand oder einem Fels-Buckel einer
--      Aderwand (KristallForm.aderwaende) näher als WandRand, außer eines seiner Enden liegt schon näher.
--      Im Berg kreuzt kein Stück eine Wand aus Weltkarte.Hohlraeume.waende (Wände, Pfosten, Stützen, Lore) oder
--      streift sie (WandAbstand). Liegt Start oder Ziel in einer Wand und ist alles versperrt, rechnet die Route
--      von der nächsten Stelle davor; steht es neben einer Wand und ist die Route versperrt oder ein Umweg, auch
--      von Stellen vor deren Ecken (eckStellen). Über Tage geht kein Stück durch die Kiste des Vorbaus.
--   3. Ausgabe: Querfeldein-Stücke werden in etwa 10 Studs lange Teile geschnitten, dann wird die
--      Linie vereinfacht (Douglas-Peucker, nie über einen Wechsel der Art hinweg). In Vorhalle und S-Kurve
--      werden Ecken abgeschnitten, wo die Abkürzung frei ist (eckenAbschneiden).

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
	-- Start und Ziel auf zwei Wegen, die ein Verbindungsweg verknüpft (Vorhalle und Glitzerdom über den
	-- Durchbruch): Die Gerade gilt bis so weit, wenn sie frei ist (Netz:suche)
	VerbindungDirekt = 40,
	AnschlussStreuung = 60, -- weitere Anschlüsse an dieselbe Straße liegen so weit auseinander
	-- (Fix 9) im Berg (Start oder Ziel neben dem Bergwerkweg, etwa an der Ostwand des Vorbaus): Mit 60 hing der Punkt
	-- nur am nächsten Knoten des Wegs (-5,5, -718); zu fernen Zielen lief die Route dann über ihn (Haken bis 13 Studs)
	AnschlussStreuungBerg = 10,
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
	-- Freie Punkte (Weltkarte.Freipunkte): untereinander und mit den Knoten über Tage bis so weit verbunden (Fix 9:
	-- mit allen freien, vorher nur mit dem nächsten); Start und Ziel mit Höhe über Tage schließen bis FreiFang an sie
	-- an, auch auf einem Gehweg (Fix 9), oder bis zum eigenen fang des Punktes. 90 (Fix 8, vorher 40): Seit über
	-- Tage kein Stück mehr durch die Ecke des Vorbaus geht, lief die Route vom Hang 50 bis 70 Studs neben dem
	-- Vorbau sonst 100 bis 200 Studs um den Hügel
	FreiVerbinden = 30,
	FreiFang = 90,
	-- Umweg um Hindernisse im Glitzerdom (Kristallbaum, Drusen, Pfosten am Durchbruch; Weltkarte.KristallForm
	-- .hindernisse): Randpunkte so weit außerhalb der Kreise.
	-- Ein Stück durch den Rand eines Kreises kostet HindernisStrafe extra, dazu bis zu HindernisTiefe, je
	-- tiefer es in den Rand führt (nur wer zwischen Drusen eingeschlossen ist, nimmt es: dann mittig durch
	-- die Lücke). Der Kern (HindernisKern innerhalb des Kreises: Sockel und Kristalle) ist wie Fels.
	UmwegRand = 1,
	UmwegNah = 8, -- auch Kreise so weit neben der Geraden geben Randpunkte
	UmwegKante = 10, -- Randpunkte verschiedener Kreise bis so weit sind verbunden
	HindernisStrafe = 200,
	HindernisTiefe = 200,
	HindernisKern = 1.55,
	HindernisHinaus = 0.5, -- so viel näher an die Mitte als sein inneres Ende darf ein Stück aus dem Kreis
	-- Austrittsweg aus einem Kreis (Start oder Ziel an einer Druse): Raster und größte Weite (Studs), am Ende so
	-- weit weg von der Höhlenwand (2,5 über dem Boden, formAbstand) und WandRand von jedem Aderwand-Buckel
	AustrittRaster = 0.5,
	AustrittWeit = 15,
	AustrittWand = 2.2,
	-- So weit bleibt ein Stück in einer Naturhöhle von der Höhlenwand (formAbstand 2,5 und 4,5 über dem Boden:
	-- Körper des Glibbs) und vom Grundriss der Aderwand-Buckel, außer eines seiner Enden liegt schon näher (dann
	-- nicht näher als dieses Ende)
	WandRand = 1.55,
	-- Zugabe auf den Grundriss der Buckel (Ellipse quer x tief, der größte Schnitt in Körperhöhe): Die Wandregel
	-- lässt 0,05 unter WandRand zu, und gemessen wird der Buckel mit einem etwas größeren, umschließenden Netz
	BuckelZugabe = 0.1,
	-- Wände im Berg (Hohlraeume.waende, durchWand): So nah darf ein Stück einem Rechteck kommen, außer eines seiner
	-- Enden liegt schon näher; an so einem Ende zählt der Abstand erst WandEnde weiter. Liegt ein Ende im Rechteck,
	-- darf das Stück nur hinaus: über eine Kante höchstens WandHinaus weiter weg als die nächste.
	WandAbstand = 0.8,
	WandHinaus = 0.3,
	WandEnde = 1, -- an einem Ende, das schon näher als WandAbstand liegt, zählt der Abstand erst so weit davon weg
	WandSchraeg = 0.25, -- so viel näher als das Ende darf das Stück dort der Wand kommen
	-- (Fix 9) über Tage so weit von einer Wand, die aus dem Gelände ragt (Mundloch-Pfosten, Vorbau), außer ein Ende
	-- liegt schon näher
	WandOben = 0.5,
	-- (Fix 8) Steht Start oder Ziel im Berg näher als EckNah an einer Wand (Stütze, Pfosten) und ist die Route
	-- versperrt oder ein Umweg (länger als EckUmweg mal die Gerade plus EckUmwegPlus), auch über Stellen vor den
	-- Ecken rechnen: EckAbstand vor der Ecke, höchstens EckStellen je Ende und EckVersuche Paare.
	EckNah = 2.5,
	EckAbstand = 0.95,
	EckWeiter = 1.5, -- für den Umweg über eine Ecke auch so weit davor
	EckStellen = 6,
	EckVersuche = 16,
	EckUmweg = 1.2,
	EckUmwegPlus = 2,
	EckWeit = 40, -- den Umweg nur bis so weit Luftlinie prüfen (versperrt immer)
	-- (Fix 9) Anschlüsse über Stellen vor den Ecken der Wände (eckWege): Stellen bis so weit verbunden, je Knoten
	-- höchstens so viele letzte Stücke bepreisen
	EckNetzWeit = 60,
	EckBepreisen = 4,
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

-- Abstand von (px, pz) zum Rechteck w ({ x0, z0, x1, z1 }), 0 = drin oder auf dem Rand
local function rechteckAbstand(w, px: number, pz: number): number
	local dx = math.max(w.x0 - px, 0, px - w.x1)
	local dz = math.max(w.z0 - pz, 0, pz - w.z1)
	return math.sqrt(dx * dx + dz * dz)
end

-- kleinster Abstand von (x, z) zu den Wänden im Berg (Hohlraeume.waende), 0 in einer Wand
local function wandAbstandAn(W, x: number, z: number): number
	local d = math.huge
	for _, k in W.Hohlraeume or {} do
		for _, w in k.waende or {} do
			d = math.min(d, rechteckAbstand(w, x, z))
		end
	end
	return d
end

-- Wie tief liegt (px, pz) im Rechteck w (Abstand zum nächsten Rand)? 0 = draußen oder auf dem Rand
local function rechteckTiefe(w, px: number, pz: number): number
	return math.max(0, math.min(px - w.x0, w.x1 - px, pz - w.z0, w.z1 - pz))
end

-- Liegt ein Ende (px, pz) im Rechteck w, darf die Strecke nur hinaus: Sie verlässt das Rechteck an der Stelle
-- (ex, ez). Erlaubt, wenn diese Kante höchstens WandHinaus weiter vom Ende weg ist als die nächste Kante (also nicht
-- quer durch die Wand auf die andere Seite) und das Stück in der Wand höchstens doppelt so lang ist wie der Abstand
-- zu dieser Kante plus 0,2 (nicht flach an der Wand entlang: Zum Kartenpunkt 0,5 in der Stirnwand lief es 1,6 drin).
local function wandHinaus(w, px: number, pz: number, ex: number, ez: number): boolean
	local kante = math.huge
	if math.abs(ex - w.x0) < 1e-6 then
		kante = math.min(kante, px - w.x0)
	end
	if math.abs(ex - w.x1) < 1e-6 then
		kante = math.min(kante, w.x1 - px)
	end
	if math.abs(ez - w.z0) < 1e-6 then
		kante = math.min(kante, pz - w.z0)
	end
	if math.abs(ez - w.z1) < 1e-6 then
		kante = math.min(kante, w.z1 - pz)
	end
	return kante <= rechteckTiefe(w, px, pz) + EINSTELLUNG.WandHinaus and abstand2D(px, pz, ex, ez) <= 2 * kante + 0.2
end

-- Kreuzt die Strecke a-b eine Wand im Berg (Feld waende eines Hohlraums: Rechtecke { x0, z0, x1, z1 } im
-- Grundriss, Wände, Pfosten, Stützen, Lore)? Genau gerechnet (Liang-Barsky), nicht mit Proben: Auch ein schräges
-- Stück über eine Ecke zählt. Nur Berühren des Randes zählt nicht.
-- Liegt ein Ende im Rechteck (ein Kartenpunkt oder Ziel ein wenig in der Wand), darf das Stück nur hinaus
-- (wandHinaus). Sonst wäre jeder Anschluss dorthin versperrt, und die Route wurde zur Geraden durch die Wand.
-- Kreuzt das Stück nicht, kommt dem Rechteck aber näher als WandAbstand und als seine beiden Enden, zählt es auch
-- (Fix 8: Stücke streiften die Pfosten am Durchbruch mit 0,28, der Glibb blieb mit der Schulter hängen). Gemessen
-- wird ab WandEnde von den Enden: Sonst war ein Start 0,5 neben einer Stütze an keinen Knoten angeschlossen.
local function durchWand(W, ax: number, az: number, bx: number, bz: number): boolean
	local liste = W.Hohlraeume
	if type(liste) ~= "table" then
		return false
	end
	local dx, dz = bx - ax, bz - az
	local laenge = math.sqrt(dx * dx + dz * dz)
	local rand = EINSTELLUNG.WandAbstand
	local sx0, sx1 = math.min(ax, bx) - rand, math.max(ax, bx) + rand
	local sz0, sz1 = math.min(az, bz) - rand, math.max(az, bz) + rand
	for _, k in liste do
		for _, w in k.waende or {} do
			if sx1 > w.x0 and sx0 < w.x1 and sz1 > w.z0 and sz0 < w.z1 then
				-- je Achse den Teil [t0, t1] der Strecke zwischen den beiden Kanten; bleibt etwas übrig, liegt es drin
				local t0, t1 = 0, 1
				for achse = 1, 2 do
					local a, d, lo, hi = ax, dx, w.x0, w.x1
					if achse == 2 then
						a, d, lo, hi = az, dz, w.z0, w.z1
					end
					if math.abs(d) < 1e-9 then
						if a <= lo or a >= hi then
							t0, t1 = 1, 0
						end
					else
						local ta, tb = (lo - a) / d, (hi - a) / d
						t0, t1 = math.max(t0, math.min(ta, tb)), math.min(t1, math.max(ta, tb))
					end
				end
				if t0 < t1 then
					local tiefA, tiefB = rechteckTiefe(w, ax, az), rechteckTiefe(w, bx, bz)
					if tiefA > 0 and tiefB > 0 then
						return true
					elseif tiefA > 0 then
						if not wandHinaus(w, ax, az, ax + dx * t1, az + dz * t1) then
							return true
						end
					elseif tiefB > 0 then
						if not wandHinaus(w, bx, bz, ax + dx * t0, az + dz * t0) then
							return true
						end
					else
						return true
					end
				else
					-- kleinster Abstand zwischen dem inneren Teil der Strecke und dem Rechteck: an einem Ende des Teils
					-- oder an einer Ecke. Frei bleibt nur das erste Stück (WandEnde) an einem Ende, das selbst schon
					-- näher als WandAbstand an der Wand liegt: Wer neben einer Stütze steht und schräg losgeht, kommt
					-- ihr dort ein wenig näher. Ein Ende mit Abstand schneidet keine Ecke (Fix 8: Rückwand Durchgang).
					local abstA, abstB = rechteckAbstand(w, ax, az), rechteckAbstand(w, bx, bz)
					local fa = if abstA < rand - 0.05 then EINSTELLUNG.WandEnde / math.max(laenge, 1e-9) else 0
					local fb = if abstB < rand - 0.05 then EINSTELLUNG.WandEnde / math.max(laenge, 1e-9) else 0
					local function naechster(t0: number, t1: number): number
						local cx, cz, ex, ez = ax + dx * t0, az + dz * t0, ax + dx * t1, az + dz * t1
						local d = math.min(rechteckAbstand(w, cx, cz), rechteckAbstand(w, ex, ez))
						for _, ecke in { { w.x0, w.z0 }, { w.x1, w.z0 }, { w.x0, w.z1 }, { w.x1, w.z1 } } do
							d = math.min(d, (streckenAbstand(ecke[1], ecke[2], cx, cz, ex, ez)))
						end
						return d
					end
					if fa + fb < 1 then
						local dmin = naechster(fa, 1 - fb)
						if dmin < rand and dmin < math.min(abstA, abstB) - 0.01 then
							return true
						end
					end
					-- auch im freien Stück höchstens WandSchraeg näher als das Ende selbst
					if fa > 0 and naechster(0, math.min(fa, 1)) < abstA - EINSTELLUNG.WandSchraeg then
						return true
					elseif fb > 0 and naechster(math.max(1 - fb, 0), 1) < abstB - EINSTELLUNG.WandSchraeg then
						return true
					end
				end
			end
		end
	end
	return false
end

-- Liegt (x, z) in einem Hindernis-Kreis der Form (Kristallbaum, Drusen, Pfosten)?
local function imHindernis(form, x: number, z: number): boolean
	for _, h in form.hindernisse or {} do
		if (x - h.x) ^ 2 + (z - h.z) ^ 2 < h.r * h.r then
			return true
		end
	end
	return false
end

-- Wie tief führt die Strecke a-b in den Kreis (Mitte hx/hz, Radius r)? 0 = gar nicht. Liegt ein Ende im
-- Kreis oder bis vorRand davor (man steht schon an einer Druse), darf die Strecke nur hinaus: Sie zählt erst,
-- wenn sie der Mitte mehr als HindernisHinaus näher kommt als ihr inneres Ende (also nie quer durch die Mitte
-- auf die andere Seite), und nie tiefer als r.
-- da, db: Abstand der Enden zur Mitte, dmin: kleinster Abstand der Strecke zur Mitte. vorRand: UmwegRand für
-- den Kreis (ein Start knapp davor darf auf dem Weg hinaus den Rand streifen), HindernisHinaus für den Kern.
local function kreisTiefe(r: number, da: number, db: number, dmin: number, vorRand: number): number
	local nah = r + vorRand
	local grenze = if da < nah or db < nah then math.min(r, math.min(da, db) - EINSTELLUNG.HindernisHinaus) else r
	return math.max(0, grenze - dmin)
end

-- Führt die Strecke a-b durch einen Hindernis-Kreis der Form (kreisTiefe)? Liefert (tiefe, kern): tiefe =
-- größte Tiefe im Rand (0 = frei), kern = die Strecke führt in den Kern eines Kreises (Sockel, Kristalle).
-- Beim Kern zählt ein Ende bis HindernisHinaus davor wie eines darin (höchstens HindernisHinaus tiefer als dieses
-- Ende, nur hinaus). Sonst spränge die Regel an der Kerngrenze um: Ein Start 0,05 vor dem Kern des Kristallbaums
-- (-32,875, -827,625) kam zwischen Kern und Druse (-27, -824) nicht hinaus, sein Nachbar 0,01 im Kern schon.
local function kreuztHindernis(form, ax: number, az: number, bx: number, bz: number): (number, boolean)
	local tiefe = 0
	for _, h in form.hindernisse or {} do
		local dmin = streckenAbstand(h.x, h.z, ax, az, bx, bz)
		if dmin < h.r then -- sonst bleibt die Strecke ganz draußen
			local da, db = abstand2D(ax, az, h.x, h.z), abstand2D(bx, bz, h.x, h.z)
			if kreisTiefe(h.r - EINSTELLUNG.HindernisKern, da, db, dmin, EINSTELLUNG.HindernisHinaus) > 0 then
				return tiefe, true
			end
			tiefe = math.max(tiefe, kreisTiefe(h.r, da, db, dmin, EINSTELLUNG.UmwegRand))
		end
	end
	return tiefe, false
end

-- Abstand von (px, pz) zum Rand einer Ellipse um den Nullpunkt (Halbachsen a in x, b in z), innen negativ.
-- Iteration nach der Evolute (vier Schritte reichen auf 0,001 genau).
local function ellipsenAbstand(px: number, pz: number, a: number, b: number): number
	local x, z = math.abs(px), math.abs(pz)
	local tx, tz = 0.70710678, 0.70710678
	for _ = 1, 4 do
		local ex = (a * a - b * b) * tx * tx * tx / a
		local ez = (b * b - a * a) * tz * tz * tz / b
		local rx, rz = a * tx - ex, b * tz - ez
		local qx, qz = x - ex, z - ez
		local r, q = math.sqrt(rx * rx + rz * rz), math.sqrt(qx * qx + qz * qz)
		if q < 1e-9 then
			break
		end
		tx = math.clamp((qx * r / q + ex) / a, 0, 1)
		tz = math.clamp((qz * r / q + ez) / b, 0, 1)
		local t = math.sqrt(tx * tx + tz * tz)
		tx, tz = tx / t, tz / t
	end
	local d = abstand2D(x, z, a * tx, b * tz)
	return if (x / a) ^ 2 + (z / b) ^ 2 < 1 then -d else d
end

-- Abstand zum Grundriss des nächsten Fels-Buckels einer Aderwand (form.aderwaende: Ellipse quer x tief, plus
-- BuckelZugabe), math.huge, wenn keiner nah ist (weiter als 2 Studs zählt nicht: WandRand ist kleiner).
local function buckelAbstand(form, x: number, z: number): number
	local liste = form.aderwaende
	if type(liste) ~= "table" then
		return math.huge
	end
	local quer, tief = form.aderwandQuer or 3.6, form.aderwandTief or 2
	local best = math.huge
	for _, b in liste do
		local dx, dz = x - b.x, z - b.z
		if dx * dx + dz * dz < (quer + 2) ^ 2 then
			local laengs = dx * b.nx + dz * b.nz -- in die Höhle (tief)
			local seit = dz * b.nx - dx * b.nz -- quer
			best = math.min(best, ellipsenAbstand(seit, laengs, quer, tief) - EINSTELLUNG.BuckelZugabe)
		end
	end
	return best
end

-- Abstand zur Höhlenwand einer Naturhöhle (formAbstand 2,5 und 4,5 über dem Boden; tiefer zählt der Boden
-- selbst) und zu den Aderwand-Buckeln (buckelAbstand), ohne formAbstand math.huge. Gemerkt auf einem Raster
-- von 1/64 Stud (Umwege fragen dieselben Stücke oft), der Fehler daraus ist höchstens 0,02.
-- Liefert (kleinerer der beiden, Höhlenwand, Buckel). Die Regel "nicht näher als das Ende" gilt für beide getrennt
-- (Fix 8): Ein Start 1,3 vor der Höhlenwand durfte sonst bis 1,3 an einen Buckel, obwohl er 1,7 davon stand.
local wandMerk, buckelMerk, wandMerkZahl, wandMerkForm = {}, {}, 0, nil
local function wandFrei(W, form, x: number, z: number): (number, number, number)
	if type(W.formAbstand) ~= "function" then
		return math.huge, math.huge, math.huge
	end
	local gx, gz = math.floor(x * 64 + 0.5), math.floor(z * 64 + 0.5)
	local merkName = gx * 1e7 + gz
	if wandMerkForm ~= form or wandMerkZahl > 40000 then
		table.clear(wandMerk)
		table.clear(buckelMerk)
		wandMerkZahl, wandMerkForm = 0, form
	end
	local w, b = wandMerk[merkName], buckelMerk[merkName]
	if w == nil then
		local rx, rz = gx / 64, gz / 64
		w = -math.max(W.formAbstand(form, rx, form.boden + 2.5, rz), W.formAbstand(form, rx, form.boden + 4.5, rz))
		b = buckelAbstand(form, rx, rz)
		wandMerk[merkName], buckelMerk[merkName] = w, b
		wandMerkZahl += 1
	end
	return math.min(w, b), w, b
end

-- Ist 1,5 über dem Boden (k: Kiste oder Form mit boden) an (x, z) Luft (Weltkarte.imHohlraum)? Gemerkt je
-- genauer Stelle (das Ergebnis bleibt also gleich): Anschlüsse, Umwege und Randpunkte fragen dieselben Stücke immer
-- wieder (gemessen etwa ein Drittel der Rechenzeit im Dom). Höchstens 40 000 Stellen, dann wird geleert.
local luftMerk, luftMerkZahl, luftMerkW = {}, 0, nil
local function luftAn(W, k, x: number, z: number): boolean
	if luftMerkW ~= W then
		table.clear(luftMerk)
		luftMerkZahl, luftMerkW = 0, W
	end
	local zeile = luftMerk[x]
	local w = zeile and zeile[z]
	if w == nil then
		if luftMerkZahl > 40000 then
			table.clear(luftMerk)
			luftMerkZahl = 0
		end
		w = W.imHohlraum(x, k.boden + 1.5, z) ~= nil
		zeile = luftMerk[x]
		if zeile == nil then
			zeile = {}
			luftMerk[x] = zeile
		end
		zeile[z] = w
		luftMerkZahl += 1
	end
	return w
end

-- Naturhöhle (Hohlraum mit form, Weltkarte.imHohlraum fragt die Form): Liegt ein Punkt der Strecke a-b
-- im Grundriss einer solchen Kiste im Fels (1,5 über dem Boden keine Luft)? Proben alle 0,5 Studs. Fels ist
-- es auch, wenn die Strecke der Höhlenwand näher kommt als WandRand und als ihre Enden (wandFrei), ebenso einem
-- Aderwand-Buckel (getrennt gezählt), und wenn sie eine Wand im Berg kreuzt oder streift (durchWand: In der Kiste der
-- Vorhalle ohne form sähen die Proben sie nicht).
-- Liefert (fels, tiefe): fels auch durch den Kern eines Hindernisses, tiefe = wie tief die Strecke in den
-- Rand eines Hindernis-Kreises führt (kreuztHindernis, 0 = frei). pause (wahlweise) alle 8 Proben: Ein langes
-- Anschluss-Stück im Dom brauchte am Stück bis 11 ms (Raster-Test, Grenze 10).
local function durchHoehlenFels(
	W,
	ax: number,
	az: number,
	bx: number,
	bz: number,
	pause: (() -> ())?
): (boolean, number)
	local liste = W.Hohlraeume
	if type(liste) ~= "table" or type(W.imHohlraum) ~= "function" then
		return false, 0
	end
	if durchWand(W, ax, az, bx, bz) then
		return true, 0
	end
	local tiefe = 0
	local formen = {} -- Formen, deren Kiste die Strecke berührt
	local n = math.max(1, math.ceil(abstand2D(ax, az, bx, bz) * 2))
	local wandA, wandB, wandMin = math.huge, math.huge, math.huge
	local buckelA, buckelB, buckelMin = math.huge, math.huge, math.huge
	for i = 0, n do
		if pause and i % 8 == 7 then
			pause()
		end
		local x, z = ax + (bx - ax) * i / n, az + (bz - az) * i / n
		for _, k in liste do
			if k.form and x >= k.x0 and x < k.x1 and z >= k.z0 and z < k.z1 then
				if not luftAn(W, k, x, z) then
					return true, 0
				end
				formen[k.form] = true
				local _, w, b = wandFrei(W, k.form, x, z)
				if i == 0 then
					wandA, buckelA = w, b
				elseif i == n then
					wandB, buckelB = w, b
				else
					wandMin, buckelMin = math.min(wandMin, w), math.min(buckelMin, b)
				end
				break
			end
		end
	end
	if
		wandMin < math.min(EINSTELLUNG.WandRand, wandA, wandB) - 0.05
		or buckelMin < math.min(EINSTELLUNG.WandRand, buckelA, buckelB) - 0.05
	then
		return true, 0
	end
	for form in formen do
		local t, kern = kreuztHindernis(form, ax, az, bx, bz)
		if kern then
			return true, 0
		end
		tiefe = math.max(tiefe, t)
	end
	return false, tiefe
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

-- Nächster Punkt des Rechtecks w zur Strecke a-b: (Abstand, x, z). Schneidet die Strecke das Rechteck, Abstand 0 und
-- die Mitte des Teils darin.
local function rechteckNaechster(w, ax: number, az: number, bx: number, bz: number): (number, number, number)
	local dx, dz = bx - ax, bz - az
	local t0, t1 = 0, 1
	for achse = 1, 2 do
		local a, d, lo, hi = ax, dx, w.x0, w.x1
		if achse == 2 then
			a, d, lo, hi = az, dz, w.z0, w.z1
		end
		if math.abs(d) < 1e-9 then
			if a < lo or a > hi then
				t0, t1 = 1, 0
			end
		else
			local ta, tb = (lo - a) / d, (hi - a) / d
			t0, t1 = math.max(t0, math.min(ta, tb)), math.min(t1, math.max(ta, tb))
		end
	end
	if t0 <= t1 then
		local t = (t0 + t1) / 2
		return 0, ax + dx * t, az + dz * t
	end
	local beste, qx, qz = math.huge, ax, az
	for _, p in { { ax, az }, { bx, bz } } do
		local d = rechteckAbstand(w, p[1], p[2])
		if d < beste then
			beste, qx, qz = d, math.clamp(p[1], w.x0, w.x1), math.clamp(p[2], w.z0, w.z1)
		end
	end
	for _, ecke in { { w.x0, w.z0 }, { w.x1, w.z0 }, { w.x0, w.z1 }, { w.x1, w.z1 } } do
		local d = streckenAbstand(ecke[1], ecke[2], ax, az, bx, bz)
		if d < beste then
			beste, qx, qz = d, ecke[1], ecke[2]
		end
	end
	return beste, qx, qz
end

-- (Fix 9) Kommt ein Stück über Tage einer Wand des Hohlraums k (waende) näher als WandOben und als seine beiden
-- Enden, und ragt die Wand dort aus dem Gelände (die nächste Stelle, in die Kiste gerückt, liegt mit dem Gelände
-- im Berg: Vorderseite des Vorbaus, nicht die Wände tief unter dem Hügel)?
local function obenAnWand(W, k, ax: number, az: number, bx: number, bz: number): boolean
	local rand = EINSTELLUNG.WandOben
	if
		math.max(ax, bx) < k.x0 - rand
		or math.min(ax, bx) > k.x1 + rand
		or math.max(az, bz) < k.z0 - rand
		or math.min(az, bz) > k.z1 + rand
	then
		return false
	end
	for _, w in k.waende or {} do
		local d, qx, qz = rechteckNaechster(w, ax, az, bx, bz)
		if d < rand and d < math.min(rechteckAbstand(w, ax, az), rechteckAbstand(w, bx, bz)) - 0.01 then
			local x, z = math.clamp(qx, k.x0 + 0.01, k.x1 - 0.01), math.clamp(qz, k.z0 + 0.01, k.z1 - 0.01)
			if imBerg(W, x, W.hoehe(x, z), z) then
				return true
			end
		end
	end
	return false
end

-- Über Tage durch den Grundriss eines Hohlraums? Ein kurzes Stück durch die Ecke einer Kiste trifft keine der Proben
-- von querfeldeinKosten (alle 10 bis 12 Studs). Darum dort jeden Stud: Liegt das Gelände unter der Decke der Kiste
-- (imBerg), führt das Stück durch Wand, Dach oder Mundloch-Pfosten (Vorbau: Dort meldet Weltkarte.hoehe nur den
-- weggeschnittenen Hang). (Fix 9) Dazu nie näher als WandOben an eine Wand, die dort aus dem Gelände ragt
-- (obenAnWand). Auch für das Vereinfachen der Route über Tage (Netz:route).
local function obenDurchBerg(W, ax: number, az: number, bx: number, bz: number, pause: (() -> ())?): boolean
	local laenge = abstand2D(ax, az, bx, bz)
	if laenge < 1e-6 then
		return false
	end
	for _, k in W.Hohlraeume or {} do
		local t0, t1 = 0, 1
		for achse = 1, 2 do
			local a, d, lo, hi = ax, bx - ax, k.x0, k.x1
			if achse == 2 then
				a, d, lo, hi = az, bz - az, k.z0, k.z1
			end
			if math.abs(d) < 1e-9 then
				if a < lo or a > hi then
					t0, t1 = 1, 0
				end
			else
				local ta, tb = (lo - a) / d, (hi - a) / d
				t0, t1 = math.max(t0, math.min(ta, tb)), math.min(t1, math.max(ta, tb))
			end
		end
		local drin = (t1 - t0) * laenge - 0.02 -- Strecke in der Kiste, ohne den Rand
		if drin > 0 then
			local n = math.max(1, math.ceil(drin))
			for i = 0, n do
				if pause and i % 8 == 7 then
					pause()
				end
				local t = t0 + (0.01 + drin * i / n) / laenge
				local x, z = ax + (bx - ax) * t, az + (bz - az) * t
				if imBerg(W, x, W.hoehe(x, z), z) then
					return true
				end
			end
		end
		-- Vom Osthang streifte die Route den Mundloch-Pfosten mit 0,08 (Gegenprüfung 8)
		if obenAnWand(W, k, ax, az, bx, bz) then
			return true
		end
	end
	return false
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
-- Liefert (Kosten, nass, versperrt) mit nass = true, wenn mindestens eine Probe im Wasser lag, und
-- versperrt = true, wenn das Stück durch ein Hindernis der Naturhöhle führt (Kosten mit HindernisStrafe).
-- pause (wahlweise, wie bei Netz:route): alle 8 Proben und in durchHoehlenFels.
local function querfeldeinKosten(
	W,
	ax: number,
	az: number,
	bx: number,
	bz: number,
	ay: number?,
	by: number?,
	tiefA: boolean?,
	tiefB: boolean?,
	pause: (() -> ())?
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
		if pause and i % 8 == 0 then
			pause()
		end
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
	-- im Berg: nie durch die Felswand einer Naturhöhle (Glitzerdom, Durchgang) oder den Kern von Kristallbaum
	-- und Drusen. Durch ihren Rand nur, wenn es nicht anders geht (eingesperrt zwischen Drusen): Strafe, je
	-- tiefer, desto teurer (also mittig durch die Lücke)
	local strafe = 0
	if frage == UNTEN then
		local fels, tiefe = durchHoehlenFels(W, ax, az, bx, bz, pause)
		if fels then
			return math.huge, nass > 0
		end
		if tiefe > 0 then
			strafe = EINSTELLUNG.HindernisStrafe
				+ EINSTELLUNG.HindernisTiefe * math.min(1, tiefe / EINSTELLUNG.HindernisKern)
		end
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
	-- über Tage nie durch die Kiste eines Hohlraums, wo sie im Gelände liegt, und nie zu nah an ihren Wänden
	-- (obenDurchBerg)
	if frage == OBEN and obenDurchBerg(W, ax, az, bx, bz, pause) then
		return math.huge, nass > 0
	end
	steil += math.max(0, math.abs(endY - vorY) - EINSTELLUNG.Steil * stueck / 2)
	local anteil = nass / proben
	local preis = laenge * (EINSTELLUNG.Gelaende * (1 - anteil) + EINSTELLUNG.Wasser * anteil)
	return preis + EINSTELLUNG.SteilKosten * steil + strafe, nass > 0, strafe > 0
end

-- (Fix 9) Ecken-Stellen im Berg (für eckWege): je Wand (Hohlraeume.waende) die Stellen EckAbstand schräg vor ihren
-- vier Ecken, die im Berg liegen und mindestens WandAbstand vor jeder Wand; verbunden, wo das Stück querfeldein frei
-- ist (keine Wand, kein Fels, kein Hindernis), bis EckNetzWeit. Keine Knoten des Netzes: Nur Anschlüsse, die eine
-- Wand versperrt, laufen über sie (Netz:anschluesse). Liefert { x, z, y, nachbar = { [i] = { { j, Kosten } } } }.
-- Erst beim ersten Gebrauch gebaut (Netz:eckNetz, etwa 60 ms, mit pause je Stelle): Im Aufbau des Netzes
-- verlängerte es den Aufbau von 11 auf 70 ms, obwohl die meisten Spieler nie im Vorbau navigieren.
local function eckenBauen(W, warte: (() -> ())?)
	local E = { x = {}, z = {}, y = {}, nachbar = {} }
	if type(W.Hohlraeume) ~= "table" then
		return E
	end
	local e = EINSTELLUNG.EckAbstand
	for _, h in W.Hohlraeume do
		local hy = (if istZahl(h.boden) then h.boden else h.y0) + 3
		for _, w in h.waende or {} do
			for _, c in
				{ { w.x0 - e, w.z0 - e }, { w.x1 + e, w.z0 - e }, { w.x0 - e, w.z1 + e }, { w.x1 + e, w.z1 + e } }
			do
				local cx, cz = c[1], c[2]
				local doppelt = false
				for i = 1, #E.x do
					if abstand2D(cx, cz, E.x[i], E.z[i]) < 0.3 then
						doppelt = true
						break
					end
				end
				if
					not doppelt
					and imBerg(W, cx, hy, cz) ~= nil
					and wandAbstandAn(W, cx, cz) >= EINSTELLUNG.WandAbstand
				then
					table.insert(E.x, cx)
					table.insert(E.z, cz)
					table.insert(E.y, (bodenAn(W, cx, cz, hy)))
					table.insert(E.nachbar, {})
				end
			end
			if warte then
				warte()
			end
		end
	end
	local n = #E.x
	for i = 1, n do
		for j = i + 1, n do
			if
				abstand2D(E.x[i], E.z[i], E.x[j], E.z[j]) <= EINSTELLUNG.EckNetzWeit
				and not durchWand(W, E.x[i], E.z[i], E.x[j], E.z[j])
			then
				local preis, _, versperrt =
					querfeldeinKosten(W, E.x[i], E.z[i], E.x[j], E.z[j], E.y[i], E.y[j], true, true, warte)
				if preis < math.huge and not versperrt then
					table.insert(E.nachbar[i], { j, preis })
					table.insert(E.nachbar[j], { i, preis })
				end
				if warte then
					warte()
				end
			end
		end
	end
	return E
end

-- (Fix 9) Wege über die Ecken-Stellen (eckenBauen) vom Punkt p im Berg: Ist das Stück von p zu einem Knoten im Berg
-- versperrt, weil eine Wand dazwischen steht (Lore, Rutsche, Stütze, Stirnwand), führt der Anschluss über eine oder
-- mehrere Stellen vor den Ecken (kürzester Weg). Die Stücke von p zur ersten und von der letzten Stelle zum Knoten
-- müssen querfeldein frei sein; bepreist werden davon höchstens EckBepreisen je Knoten (vorher nur durchWand).
-- Ohne das hing ein Punkt östlich der Lore nur über Tage am Netz (durchs Mundloch und 700 Studs um den Hügel), und
-- neben einer Stütze lief die Route bei Zielen weiter als 40 über einen fernen Knoten (Haken).
-- merker (wahlweise): Tabelle, in der die Wege je Punkt bleiben (Netz.eckMerker): Die Route rechnet für Stellen vor
-- der Wand bis 16 weitere Routen mit demselben Ziel (Netz:route), ohne Merker jede Suche neu (Vorhalle: doppelte Zeit).
-- Liefert eine Funktion (bx, bz, by, pause) -> ({ { x, z }, ... } von p zum Knoten, Kosten) oder (nil, math.huge).
local function eckWege(W, E, px: number, pz: number, py: number, pause: (() -> ())?, merker: { [string]: any }?)
	local merkName = string.format("%.3f %.3f %.2f", px, pz, py)
	local gemerkt = merker and merker[merkName]
	if gemerkt then
		return gemerkt
	end
	local n = #E.x
	local dist, vor, fertig = {}, {}, {}
	local weit = EINSTELLUNG.EckNetzWeit
	-- erste Stücke: frei von Wänden (durchWand), dann querfeldein bepreist
	for i = 1, n do
		if abstand2D(px, pz, E.x[i], E.z[i]) <= weit and not durchWand(W, px, pz, E.x[i], E.z[i]) then
			local preis, _, versperrt = querfeldeinKosten(W, px, pz, E.x[i], E.z[i], py, E.y[i], true, true, pause)
			if preis < math.huge and not versperrt then
				dist[i] = preis
			end
		end
	end
	if pause then
		pause()
	end
	-- Dijkstra über die Stellen (wenige: einfache Suche nach dem kleinsten Wert)
	while true do
		local u, du = nil, math.huge
		for i, d in dist do
			if not fertig[i] and d < du then
				u, du = i, d
			end
		end
		if not u then
			break
		end
		if pause then
			pause()
		end
		fertig[u] = true
		for _, kante in E.nachbar[u] do
			local v, d = kante[1], du + kante[2]
			if not fertig[v] and d < (dist[v] or math.huge) then
				dist[v], vor[v] = d, u
			end
		end
	end
	local function weg(bx: number, bz: number, by: number, pause: (() -> ())?): ({ { number } }?, number)
		local kandidaten = {}
		for i, d in dist do
			if abstand2D(E.x[i], E.z[i], bx, bz) > 0.05 then
				table.insert(kandidaten, { i, d + abstand2D(E.x[i], E.z[i], bx, bz) * EINSTELLUNG.Gelaende })
			end
		end
		table.sort(kandidaten, function(a, b)
			return a[2] < b[2]
		end)
		local bepreist = 0
		for _, c in kandidaten do
			if bepreist >= EINSTELLUNG.EckBepreisen then
				break
			end
			local i = c[1]
			if not durchWand(W, E.x[i], E.z[i], bx, bz) then
				bepreist += 1
				local preis, _, versperrt = querfeldeinKosten(W, E.x[i], E.z[i], bx, bz, E.y[i], by, true, true, pause)
				if preis < math.huge and not versperrt then
					local punkte = {}
					local k = i
					while k do
						table.insert(punkte, 1, { E.x[k], E.z[k] })
						k = vor[k]
					end
					return punkte, dist[i] + preis
				end
			end
		end
		return nil, math.huge
	end
	if merker then
		merker.zahl = (merker.zahl or 0) + 1
		if merker.zahl > 64 then
			table.clear(merker)
			merker.zahl = 1
		end
		merker[merkName] = weg
	end
	return weg
end

-- Austrittsweg aus den Kreisen, in denen (x, z) liegt (Start oder Ziel an einer Druse oder am Kristallbaum):
-- Breitensuche auf einem Raster (AustrittRaster, bis AustrittWeit) bis zur nächsten Stelle UmwegRand außerhalb
-- aller Kreise und AustrittWand vor der Höhlenwand (2,5 über dem Boden: darunter zählt der Boden selbst).
-- Unterwegs nie in einen fremden Kreis, im eigenen höchstens HindernisHinaus näher an die Mitte als (x, z) und
-- nicht in den Kern (außer (x, z) liegt darin oder weniger als HindernisHinaus davor), immer Luft 1,5 über dem
-- Boden und der Höhlenwand nie näher als WandRand oder (x, z) (wie durchHoehlenFels), ebenso einem Aderwand-Buckel
-- (getrennt gezählt). Außerhalb der eigenen Kreise mindestens WandRand von jedem Aderwand-Buckel (ab dort zählt der
-- volle Abstand). Die Kreis-Regeln
-- gelten für jedes Stück ganz (nächster Punkt zur Mitte), nicht nur für die Rasterpunkte. Der Weg wird gerade
-- gezogen (Stücke, deren Proben alle erlaubt sind).
-- Liefert (Punkte { { x, z }, ... } ohne (x, z), Länge) oder nil (eingeschlossen).
local function austrittAufRaster(
	W,
	form,
	x: number,
	z: number,
	g: number,
	pause: (() -> ())?
): ({ { number } }?, number)
	local eigene = {}
	for _, h in form.hindernisse do
		local d = abstand2D(x, z, h.x, h.z)
		if d < h.r then
			eigene[h] = d
		end
	end
	-- 0,03 Spiel: wandFrei ist auf 1/64 Stud gemerkt (Fehler bis 0,02), so bleibt der Weg sicher höchstens 0,05
	-- näher an der Wand als (x, z) (mit 0,05 Spiel kam (-37,125, -828,375) bis 0,7 bei Start 0,75)
	local _, startWand, startBuckel = wandFrei(W, form, x, z)
	local wandGrenze = math.min(EINSTELLUNG.WandRand, startWand) - 0.03
	local buckelGrenze = math.min(EINSTELLUNG.WandRand, startBuckel) - 0.03
	-- Wände im Berg: kein Rasterpunkt näher als WandAbstand (oder als der Start), sonst führte der Austritt bis 0,4
	-- an die Ecke der Rückwand am Durchgang (Fix 8)
	local rechteckGrenze = math.min(EINSTELLUNG.WandAbstand, wandAbstandAn(W, x, z)) - 0.03
	-- im eigenen Kreis: höchstens HindernisHinaus tiefer als (x, z), in den Kern nur, wenn (x, z) schon drin liegt
	-- oder weniger als HindernisHinaus davor (wie kreuztHindernis; d: Abstand des Punkts oder kleinster Abstand
	-- des Stücks zur Mitte)
	local function kreisErlaubt(h, d: number): boolean
		if d < h.r then
			local e = eigene[h]
			local kern = h.r - EINSTELLUNG.HindernisKern
			if e == nil or d < e - EINSTELLUNG.HindernisHinaus then
				return false
			elseif e >= kern + EINSTELLUNG.HindernisHinaus and d < kern then
				return false
			end
		end
		return true
	end
	local function erlaubt(px: number, pz: number): boolean
		local inEigenem = false
		for _, h in form.hindernisse do
			local d = abstand2D(px, pz, h.x, h.z)
			if not kreisErlaubt(h, d) then
				return false
			end
			inEigenem = inEigenem or (d < h.r and eigene[h] ~= nil)
		end
		if not inEigenem and buckelAbstand(form, px, pz) < EINSTELLUNG.WandRand then
			return false
		end
		if not luftAn(W, form, px, pz) then
			return false
		end
		if wandAbstandAn(W, px, pz) < rechteckGrenze then
			return false
		end
		local _, w, b = wandFrei(W, form, px, pz)
		return w >= wandGrenze and b >= buckelGrenze
	end
	-- das ganze Stück von (x0, z0) nach (x1, z1) gegen die Kreise und die Wände im Berg (durchWand: An den
	-- Pfosten des Durchbruchs zählt luftAn in der Kiste der Vorhalle auch die Nordwand als Luft)
	local function stueckErlaubt(x0: number, z0: number, x1: number, z1: number): boolean
		if durchWand(W, x0, z0, x1, z1) then
			return false
		end
		for _, h in form.hindernisse do
			if not kreisErlaubt(h, (streckenAbstand(h.x, h.z, x0, z0, x1, z1))) then
				return false
			end
		end
		return true
	end
	local function draussen(px: number, pz: number): boolean
		for _, h in form.hindernisse do
			if abstand2D(px, pz, h.x, h.z) < h.r + EINSTELLUNG.UmwegRand then
				return false
			end
		end
		return type(W.formAbstand) ~= "function"
			or W.formAbstand(form, px, form.boden + 2.5, pz) < -EINSTELLUNG.AustrittWand
	end
	local m = math.floor(EINSTELLUNG.AustrittWeit / g)
	local function lage(k: number): (number, number)
		return x + (k // 1000 - m) * g, z + (k % 1000 - m) * g
	end
	-- Breitensuche (Schlüssel (i + m) * 1000 + j + m)
	local start = m * 1000 + m
	local vor, liste, kopf, ende = { [start] = -1 }, { start }, 1, nil
	while kopf <= #liste do
		local k = liste[kopf]
		kopf += 1
		if pause then
			pause() -- billig (nur ein Uhrvergleich), so bleibt kein Stück lang ohne pause
		end
		local px, pz = lage(k)
		if k ~= start and draussen(px, pz) then
			ende = k
			break
		end
		local i, j = k // 1000, k % 1000
		for di = -1, 1 do
			for dj = -1, 1 do
				local ni, nj = i + di, j + dj
				local nk = ni * 1000 + nj
				if ni >= 0 and nj >= 0 and ni <= 2 * m and nj <= 2 * m and vor[nk] == nil then
					local qx, qz = lage(nk)
					if not erlaubt(qx, qz) then
						vor[nk] = false
					elseif stueckErlaubt(px, pz, qx, qz) then
						-- sonst offen lassen: von einer anderen Zelle aus geht es vielleicht
						vor[nk] = k
						table.insert(liste, nk)
					end
				end
			end
		end
	end
	if ende == nil then
		return nil, 0
	end
	local kette = {}
	local k = ende
	while k ~= -1 do
		table.insert(kette, 1, k)
		k = vor[k]
	end
	-- gerade ziehen: vom letzten Punkt aus der fernste der Kette, zu dem alle Proben (0,25) erlaubt sind
	local function frei(x0: number, z0: number, x1: number, z1: number): boolean
		if not stueckErlaubt(x0, z0, x1, z1) then
			return false
		end
		local n = math.max(1, math.ceil(abstand2D(x0, z0, x1, z1) / 0.25))
		for t = 1, n - 1 do
			if not erlaubt(x0 + (x1 - x0) * t / n, z0 + (z1 - z0) * t / n) then
				return false
			end
		end
		return true
	end
	local punkte, laenge = {}, 0
	local a = 1
	local ax, az = x, z
	while a < #kette do
		local b = a + 1
		for c = #kette, a + 2, -1 do
			local cx, cz = lage(kette[c])
			if pause then
				pause()
			end
			if frei(ax, az, cx, cz) then
				b = c
				break
			end
		end
		local bx, bz = lage(kette[b])
		laenge += abstand2D(ax, az, bx, bz)
		table.insert(punkte, { bx, bz })
		a, ax, az = b, bx, bz
	end
	return punkte, laenge
end

-- Austrittsweg auf dem Raster AustrittRaster; findet er keinen, noch einmal auf dem halben Raster. Zwischen
-- zwei Kreisen ist die erlaubte Gasse manchmal schmaler als ein Rasterschritt (Beispiel (-30,75, -825,25):
-- zwischen Kristallbaum, höchstens HindernisHinaus tiefer, und dem Kern der Druse (-27, -824) nur 0,22 breit).
local function austrittsweg(W, form, x: number, z: number, pause: (() -> ())?): ({ { number } }?, number)
	local g = EINSTELLUNG.AustrittRaster
	local punkte, laenge = austrittAufRaster(W, form, x, z, g, pause)
	if punkte == nil then
		punkte, laenge = austrittAufRaster(W, form, x, z, g / 2, pause)
	end
	return punkte, laenge
end

-- Die letzten Austrittswege (anschluesse rechnet für jeden versperrten Knoten einen Umweg vom selben Punkt)
local austrittMerk, austrittZahl = {}, 0
local function austrittGemerkt(W, form, x: number, z: number, pause: (() -> ())?): ({ { number } }?, number)
	local merkName = string.format("%.3f %.3f", x, z)
	local m = austrittMerk[merkName]
	if m and m.W == W and m.form == form then
		return m.punkte, m.laenge
	end
	local punkte, laenge = austrittsweg(W, form, x, z, pause)
	if austrittZahl >= 16 then
		table.clear(austrittMerk)
		austrittZahl = 0
	end
	austrittMerk[merkName] = { W = W, form = form, punkte = punkte, laenge = laenge }
	austrittZahl += 1
	return punkte, laenge
end

-- Umweg um Hindernisse der Naturhöhle (form.hindernisse: Kristallbaum, Drusen, Pfosten): Versperren Kreise die
-- Gerade a-b (beide Enden im Berg), sucht der Wegfinder einen Weg über Punkte am Rand der Kreise in der
-- Nähe der Geraden (UmwegNah; je 12 Richtungen, UmwegRand außerhalb). Start und Ziel sind mit allen
-- Randpunkten verbunden, ein Randpunkt mit seinen beiden Nachbarn am selben Kreis und mit den Randpunkten
-- anderer Kreise bis UmwegKante (durch die Lücke zwischen zwei Drusen). Liegt Start oder Ziel in einem Kreis,
-- geht es zuerst den Austrittsweg hinaus (austrittsweg). Kein Stück führt durch einen Kreis. Gibt es so keinen
-- Weg (eingeschlossen zwischen Drusen, deren Ränder sich überlappen) und ist mitRand gesetzt, dann ein zweites
-- Mal vom Start selbst mit Strafe durch den Rand, nie durch den Kern, mit Lückenpunkten mitten zwischen den
-- Kernen. Liefert (Punkte { { x, z }, ... }, Kosten) oder nil.
local function umwegUmHindernisse(
	W,
	ax: number,
	az: number,
	bx: number,
	bz: number,
	ay: number,
	by: number,
	pause: (() -> ())?,
	mitRand: boolean
)
	if type(W.Hohlraeume) ~= "table" then
		return nil
	end
	local rand = {} -- Randpunkte: { x, z, y, kreis, i, form }
	local luecken = {} -- Lückenpunkte (nur im zweiten Durchgang), wie Randpunkte
	local gesehen = {}
	local dieForm = nil -- die Form mit Hindernissen (Glitzerdom)
	for _, k in W.Hohlraeume do
		local form = k.form
		local drin = (ax >= k.x0 and ax < k.x1 and az >= k.z0 and az < k.z1)
			or (bx >= k.x0 and bx < k.x1 and bz >= k.z0 and bz < k.z1)
		if form and drin and not gesehen[form] and type(form.hindernisse) == "table" then
			gesehen[form] = true
			dieForm = dieForm or form
			local nah = {}
			for _, h in form.hindernisse do
				if (streckenAbstand(h.x, h.z, ax, az, bx, bz)) < h.r + EINSTELLUNG.UmwegNah then
					if pause then
						pause() -- je Kreis 12 Proben (Boden, Wand)
					end
					table.insert(nah, h)
					local r = h.r + EINSTELLUNG.UmwegRand
					for i = 0, 11 do
						local w = i * math.pi / 6
						local px, pz = h.x + math.cos(w) * r, h.z + math.sin(w) * r
						local py, _, pTief = bodenAn(W, px, pz, UNTEN)
						-- nicht im Kreis eines anderen Hindernisses: Randpunkte liegen draußen (ein Stück mit einem Ende
						-- im Kreis dürfte dort nur hinaus, siehe kreisTiefe)
						if
							pTief
							and not imHindernis(form, px, pz)
							and wandFrei(W, form, px, pz) >= EINSTELLUNG.WandRand
						then
							table.insert(rand, { x = px, z = pz, y = py, kreis = h, i = i, form = form })
						end
					end
				end
			end
			-- Lücke zwischen zwei Kreisen, deren Ränder sich überlappen, deren Kerne aber nicht: Punkt mitten
			-- zwischen den Kernen
			local kern = EINSTELLUNG.HindernisKern
			for i, h in nah do
				for j = i + 1, #nah do
					local g = nah[j]
					local d = abstand2D(h.x, h.z, g.x, g.z)
					local kh, kg = h.r - kern, g.r - kern
					if d < h.r + g.r and d > kh + kg then
						if pause then
							pause()
						end
						local t = (kh + (d - kh - kg) / 2) / d
						local px, pz = h.x + (g.x - h.x) * t, h.z + (g.z - h.z) * t
						local py, _, pTief = bodenAn(W, px, pz, UNTEN)
						if pTief and wandFrei(W, form, px, pz) >= EINSTELLUNG.WandRand then
							table.insert(luecken, { x = px, z = pz, y = py, kreis = {}, i = 0, form = form })
						end
					end
				end
			end
		end
	end
	-- Dijkstra über die Punkte (Knoten 1 .. n, Ziel n + 1) von s nach e. durchRand = false: Stücke durch einen
	-- Kreis zählen gar nicht (erst der Kreis-Test, er ist billig; dann die Proben gegen den Fels). durchRand =
	-- true: nur Stücke durch den Kern zählen nicht, der Rand kostet Strafe (querfeldeinKosten).
	-- tiefRegel (nur mit durchRand): { { kreis, grenze } }: Kein Stück kommt der Mitte des Kreises näher als
	-- grenze (Start und Ziel: höchstens HindernisHinaus tiefer als sie selbst, über die ganze Route).
	local function suche(
		punkte,
		durchRand: boolean,
		sx: number,
		sz: number,
		sy: number,
		ex: number,
		ez: number,
		ey: number,
		tiefRegel: { any }?
	)
		local n = #punkte
		local function preis(p, x0: number, z0: number, y0: number, x1: number, z1: number, y1: number): number
			local tiefe, kern = kreuztHindernis(p.form, x0, z0, x1, z1)
			if kern or (tiefe > 0 and not durchRand) then
				return math.huge
			end
			for _, tr in tiefRegel or {} do
				if (streckenAbstand(tr[1].x, tr[1].z, x0, z0, x1, z1)) < tr[2] then
					return math.huge
				end
			end
			if pause then
				pause()
			end
			return (querfeldeinKosten(W, x0, z0, x1, z1, y0, y1, true, true, pause))
		end
		local kosten, vor, fertig = {}, {}, {}
		for k, p in punkte do
			kosten[k], vor[k] = preis(p, sx, sz, sy, p.x, p.z, p.y), 0
		end
		-- gerade von s nach e (nach einem Austrittsweg oft frei)
		kosten[n + 1], vor[n + 1] = preis({ form = dieForm }, sx, sz, sy, ex, ez, ey), 0
		while true do
			local u, ku = nil, math.huge
			for k = 1, n + 1 do
				if not fertig[k] and kosten[k] < ku then
					u, ku = k, kosten[k]
				end
			end
			if u == nil or u == n + 1 then
				break
			end
			fertig[u] = true
			local p = punkte[u]
			local zuZiel = ku + preis(p, p.x, p.z, p.y, ex, ez, ey)
			if zuZiel < kosten[n + 1] then
				kosten[n + 1], vor[n + 1] = zuZiel, u
			end
			for k, q in punkte do
				local nachbar = if q.kreis == p.kreis
					then (q.i - p.i) % 12 == 1 or (p.i - q.i) % 12 == 1
					else abstand2D(p.x, p.z, q.x, q.z) <= EINSTELLUNG.UmwegKante
				if not fertig[k] and nachbar then
					local neu = ku + preis(p, p.x, p.z, p.y, q.x, q.z, q.y)
					if neu < kosten[k] then
						kosten[k], vor[k] = neu, u
					end
				end
			end
		end
		if kosten[n + 1] == math.huge then
			return nil
		end
		local weg = {}
		local k = vor[n + 1]
		while k ~= 0 do
			table.insert(weg, 1, { punkte[k].x, punkte[k].z })
			k = vor[k]
		end
		return weg, kosten[n + 1]
	end
	if dieForm == nil then
		return nil
	end
	-- Start oder Ziel in einem Kreis: erst den Austrittsweg hinaus
	local sx, sz, sy, ex, ez, ey = ax, az, ay, bx, bz, by
	local vorne, hinten, extra = {}, {}, 0
	if imHindernis(dieForm, ax, az) then
		local aus, laenge = austrittGemerkt(W, dieForm, ax, az, pause)
		if aus then
			vorne, extra = aus, extra + laenge * EINSTELLUNG.Gelaende
			sx, sz = aus[#aus][1], aus[#aus][2]
			sy = (bodenAn(W, sx, sz, UNTEN))
		end
	end
	if imHindernis(dieForm, bx, bz) then
		local aus, laenge = austrittGemerkt(W, dieForm, bx, bz, pause)
		if aus then
			for i = #aus - 1, 1, -1 do
				table.insert(hinten, aus[i])
			end
			table.insert(hinten, { bx, bz })
			extra += laenge * EINSTELLUNG.Gelaende
			ex, ez = aus[#aus][1], aus[#aus][2]
			ey = (bodenAn(W, ex, ez, UNTEN))
		end
	end
	local weg, preis = suche(rand, false, sx, sz, sy, ex, ez, ey)
	if weg then
		local punkte = table.clone(vorne)
		if #hinten > 0 then
			table.insert(weg, { ex, ez })
		end
		for _, p in weg do
			table.insert(punkte, p)
		end
		for i = 1, #hinten - 1 do
			table.insert(punkte, hinten[i])
		end
		return punkte, preis + extra
	end
	if not mitRand then
		return nil
	end
	for _, p in luecken do
		table.insert(rand, p)
	end
	-- erst so, dass die ganze Route keinem Kreis um Start oder Ziel tiefer kommt als HindernisHinaus unter
	-- Start bzw. Ziel (nur hinaus; je Kreis zählt das tiefere Ende); geht das nicht, wie bisher Stück für
	-- Stück (kreisTiefe)
	local tiefRegel = {}
	for _, h in dieForm.hindernisse do
		local d = math.min(abstand2D(ax, az, h.x, h.z), abstand2D(bx, bz, h.x, h.z))
		if d < h.r then
			table.insert(tiefRegel, { h, d - EINSTELLUNG.HindernisHinaus })
		end
	end
	if #tiefRegel > 0 then
		local weg, preis = suche(rand, true, ax, az, ay, bx, bz, by, tiefRegel)
		if weg then
			return weg, preis
		end
	end
	return suche(rand, true, ax, az, ay, bx, bz, by)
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

	-- Wege, die ein Verbindungsweg (weg.verbindung, der Durchbruch) verknüpft: an jedem Ende die Wege mit einem
	-- Eckpunkt dort (Vorhalle bei (-60, -750), Glitzerdom bei (-60, -762)). verbunden[li1][li2] = true für die
	-- Wege an verschiedenen Enden (Netz:suche, Netz:anschluesse). Sie schließen nicht über EndeFang aneinander an
	-- (2b): Sie hängen schon am Verbindungsweg, und vom Westende der Vorhalle (-70,9, -750) ginge die Kante zum
	-- Glitzerdom-Weg (-63,4, -763,9) 0,12 an der Ecke des Pfostens (-65,4, -758,4) vorbei.
	local verbunden = {}
	for _, v in linien do
		local vw = v.weg
		if vw and vw.verbindung then
			local an = { {}, {} }
			for e, ende in { vw.punkte[1], vw.punkte[#vw.punkte] } do
				for li, linie in linien do
					local w = linie.weg
					if w and w ~= vw then
						for _, p in w.punkte do
							if abstand2D(p.X, p.Z, ende.X, ende.Z) < 0.1 and math.abs(p.Y - ende.Y) < 1 then
								an[e][li] = true
							end
						end
					end
				end
			end
			for l1 in an[1] do
				for l2 in an[2] do
					if l1 ~= l2 then
						verbunden[l1] = verbunden[l1] or {}
						verbunden[l2] = verbunden[l2] or {}
						verbunden[l1][l2], verbunden[l2][l1] = true, true
					end
				end
			end
		end
	end

	-- 2b. Straßenenden: an die nächste Stelle jeder anderen Straße in der Nähe anschließen.
	--     Dort bekommt die andere Straße einen Punkt, später entsteht eine Kante Ende -> Punkt.
	local anschluesse = {}
	for li, linie in linien do
		for _, ende in { linie.punkte[1], linie.punkte[#linie.punkte] } do
			local beste = {} -- je andere Linie: { abstand, strecke, t }
			rasterUmkreis(streckenRaster, ende.x, ende.z, EINSTELLUNG.EndeFang, function(e)
				if e[1] == li or (verbunden[li] and verbunden[li][e[1]]) then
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
	--    über Tage verbunden mit den anderen freien Punkten bis FreiVerbinden und mit den Knoten über Tage in
	--    diesem Umkreis (ohne Fels, nicht über den Vorbau). Sie stehen nicht im Knoten-Raster: Nur
	--    Start und Ziel mit Höhe über Tage schließen an sie an (Netz:anschluesse), sonst bleibt alles gleich.
	local frei, istFrei, freiFang = {}, {}, {}
	if type(W.Freipunkte) == "table" then
		for _, f in W.Freipunkte do
			if istZahl(f.x) and istZahl(f.z) then
				local k = #kx + 1
				kx[k], ky[k], kz[k] = f.x, (bodenAn(W, f.x, f.z, OBEN)), f.z
				kStrassen[k] = {}
				nachbar[k], kosten[k], kantenArt[k] = {}, {}, {}
				nurWeg[k], kTief[k] = false, false
				table.insert(frei, k)
				istFrei[k] = true
				freiFang[k] = if istZahl(f.fang) then f.fang else EINSTELLUNG.FreiFang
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
		-- (Fix 9) mit jedem Knoten über Tage in diesem Umkreis, zu dem das Stück frei ist (vorher nur mit dem nächsten:
		-- Vom Freipunkt vor dem Mundloch ging es so nur zum Hof-Knoten (-7, -680) und von dort zurück)
		rasterUmkreis(knotenRaster, kx[a], kz[a], weit, function(k)
			if abstand2D(kx[a], kz[a], kx[k], kz[k]) <= weit and not nurWeg[k] and not kTief[k] then
				verbindeFrei(a, k)
			end
		end)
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
		verbunden = verbunden,
		nurWeg = nurWeg,
		frei = frei,
		istFrei = istFrei,
		freiFang = freiFang,
		ecken = nil, -- (Fix 9) Ecken-Stellen vor den Wänden im Berg: erst bei Bedarf (Netz:eckNetz)
		eckMerker = {},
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
-- Punkt am tiefsten liegt. Zu einem Weg mit verbindung = true (Durchbruch) gehört niemand.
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
		if weg and not weg.verbindung then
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

-- (Fix 9) Die Ecken-Stellen im Berg (eckenBauen), beim ersten Aufruf gebaut; pause wie bei Netz:route.
-- netz.statistik.eckStellen zählt sie danach (für Tests).
function Netz:eckNetz(pause: (() -> ())?)
	if not self.ecken then
		self.ecken = eckenBauen(self.W, pause)
		self.statistik.eckStellen = #self.ecken.x
	end
	return self.ecken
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
-- Im Glitzerdom (Punkt auf dem Gehweg im Berg): Ist kein Knoten frei zu erreichen, führen die Anschlüsse
-- um Kristallbaum und Drusen herum (umwegUmHindernisse); umwege[knoten] = Punkte vom Punkt zum Knoten.
-- Im Berg führt ein Anschluss, den eine Wand versperrt (Lore, Stütze, Stirnwand), über Stellen vor den Ecken der
-- Wände (eckWege).
-- Liefert ({ { knoten, kosten }, ... }, notfall: boolean, umwege).
function Netz:anschluesse(
	px: number,
	pz: number,
	wegLinie: number?,
	wegAbstand: number?,
	hoehe: number?,
	pause: (() -> ())?
): ({ { number } }, boolean, { [number]: { { number } } })
	local py, _, ptief = bodenAn(self.W, px, pz, hoehe)
	local umwege = {}
	local kTief = if ptief ~= nil then self.tief else nil -- nur mit Höhe
	local function jenseits(k: number): boolean -- Knoten auf der anderen Seite des Fels
		return kTief ~= nil and durchFels(ptief, kTief[k], self.y[k] - py)
	end
	-- Kosten bis zum Knoten k; dazu: versperrt (durch ein Hindernis oder im Berg durch den Fels)
	-- (Fix 9) Wege über die Ecken-Stellen, erst beim ersten versperrten Knoten gerechnet; nur in einem Hohlraum mit
	-- Wänden (Vorbau, Stollen, Erzgang, Vorhalle), nicht in Durchgang und Glitzerdom: Dort versperrt der Fels, und die
	-- Proben durch die Form wären teuer
	local eckWeg = nil
	local hohlraumP = if ptief == true and hoehe then imBerg(self.W, px, hoehe, pz) else nil
	local mitWaenden = hohlraumP ~= nil and hohlraumP.waende ~= nil
	local function kostenBis(k: number): (number, boolean)
		local kt = kTief and kTief[k]
		local preis, _, versperrt =
			querfeldeinKosten(self.W, px, pz, self.x[k], self.z[k], py, self.y[k], ptief, kt, pause)
		if pause then
			pause()
		end
		-- (Fix 9) im Berg von einer Wand versperrt (Lore, Rutsche, Stütze, Stirnwand): über Stellen vor den Ecken
		if preis == math.huge and ptief == true and kt == true and mitWaenden then
			eckWeg = eckWeg or eckWege(self.W, self:eckNetz(pause), px, pz, py, pause, self.eckMerker)
			local punkte, upreis = eckWeg(self.x[k], self.z[k], self.y[k], pause)
			if punkte then
				umwege[k] = punkte
				return upreis, false
			end
		end
		return preis, versperrt or (preis == math.huge and ptief == true and kt == true)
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
		local ergebnis, versperrt, frei = {}, {}, false
		for i = 1, math.min(#liste, EINSTELLUNG.AnschlussZahl) do
			local k = liste[i][1]
			local preis, zu = kostenBis(k)
			table.insert(ergebnis, { k, preis })
			if zu then
				table.insert(versperrt, ergebnis[#ergebnis])
			else
				frei = true
			end
		end
		-- Glitzerdom: Ist kein Knoten frei zu erreichen (zwischen Drusen, hinter dem Kristallbaum), dann um
		-- die Hindernisse herum (umwegUmHindernisse). Durch den Rand der Kreise (teuer) nur, wenn es zu keinem
		-- Knoten einen Umweg ohne gibt (eingeschlossen).
		if not frei and ptief then
			local gefunden = false
			for _, mitRand in { false, true } do
				if gefunden then
					break
				end
				for _, e in versperrt do
					local k = e[1]
					local punkte, upreis =
						umwegUmHindernisse(self.W, px, pz, self.x[k], self.z[k], py, self.y[k], pause, mitRand)
					if punkte and upreis and upreis < e[2] then
						e[2], umwege[k], gefunden = upreis, punkte, true
					end
					if pause then
						pause()
					end
				end
			end
		end
		-- Wege, die ein Verbindungsweg verknüpft (Netz.verbunden: Vorhalle und Glitzerdom): auch an deren
		-- Knoten bis VerbindungDirekt, aber nur frei (Gerade ohne Fels und Hindernis). Sonst ginge es von der
		-- Schwelle zum Glitzerdom (gehört zum Glitzerdom-Weg) zu jedem Ziel jenseits der Vorhalle erst zurück zum
		-- Anfang des Glitzerdom-Wegs (-60, -762) und durch den Durchbruch (bis +22 Studs).
		local nachbarWege = self.verbunden[wegLinie]
		if nachbarWege then
			local nah = {}
			rasterUmkreis(self.raster, px, pz, EINSTELLUNG.VerbindungDirekt, function(k)
				if self.strassen[k][wegLinie] then
					return -- schon oben
				end
				for li in self.strassen[k] do
					if nachbarWege[li] then
						local d = abstand2D(px, pz, self.x[k], self.z[k])
						if d <= EINSTELLUNG.VerbindungDirekt then
							table.insert(nah, { k, d })
						end
						return
					end
				end
			end)
			table.sort(nah, function(a, b)
				return a[2] < b[2]
			end)
			for i = 1, math.min(#nah, EINSTELLUNG.AnschlussZahl) do
				local k = nah[i][1]
				local preis, zu = kostenBis(k)
				if not zu and preis < math.huge then
					table.insert(ergebnis, { k, preis })
				end
			end
		end
		-- (Fix 9) über Tage auch hier die freien Punkte bis FreiFang (wie unten): Wer im Hof oder am Fuß der Böschung
		-- neben dem Vorbau auf dem Bergwerkweg steht, lief sonst erst zu einem Knoten des Wegs und zurück
		if ptief == false then
			for _, k in self.frei do
				if abstand2D(px, pz, self.x[k], self.z[k]) <= self.freiFang[k] then
					local preis = kostenBis(k)
					if preis < math.huge then
						table.insert(ergebnis, { k, preis })
					end
				end
			end
		end
		if #ergebnis > 0 then
			return ergebnis, false, umwege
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
			local streuung = if ptief then EINSTELLUNG.AnschlussStreuungBerg else EINSTELLUNG.AnschlussStreuung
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
			if not schon[k] and abstand2D(px, pz, self.x[k], self.z[k]) <= self.freiFang[k] then
				waehle(k)
			end
		end
	end
	return gewaehlt, notfall, umwege
end

-- A* vom Start (ax, az) zum Ziel (bx, bz). Liefert die Knotenfolge (0 = Start, -1 = Ziel)
-- und je Schritt die Kantenart (KANTE_STRASSE oder KANTE_PLATZ, 0 = querfeldein), dazu die Umwege und die Kosten
-- (math.huge: Jeder Anschluss war versperrt, die Folge geht trotzdem durch).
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
): ({ number }?, { number }?, { [number]: { { number } } }?)
	local function warte()
		if pause then
			pause()
		end
	end
	local START, ZIEL = 0, -1
	local startWeg, startAbstand = self:eigenerWeg(ax, az, ay)
	local zielWeg, zielAbstand = self:eigenerWeg(bx, bz, by)
	local startKanten, startNotfall, startUmwege = self:anschluesse(ax, az, startWeg, startAbstand, ay, pause)
	warte()
	local zielKanten, zielNotfall, zielUmwege = self:anschluesse(bx, bz, zielWeg, zielAbstand, by, pause)
	warte()
	local zielKosten = {} -- [Knoten] = Kosten vom Knoten zum Ziel
	for _, a in zielKanten do
		zielKosten[a[1]] = a[2]
	end
	-- Direkter Weg Start -> Ziel (Kosten wie die Anschlüsse). Ist er länger als AnschlussRadius und
	-- haben beide Punkte Straßen in der Nähe, gilt er nur, wenn er ganz trocken bleibt. Sonst wäre
	-- eine lange Luftlinie quer durch den Kanal manchmal billiger als der Weg über die Brücke.
	local direkt, umweg = nil, nil
	do
		-- mit bekannter Höhe den Boden an den Enden messen wie bei den Anschlüssen (Bergwerk)
		local startY, zielY, startTief, zielTief = nil, nil, nil, nil
		if ay and by then
			local sy, _, st = bodenAn(self.W, ax, az, ay)
			local zy, _z, zt = bodenAn(self.W, bx, bz, by)
			startY, zielY, startTief, zielTief = sy, zy, st, zt
		end
		local preis, nass, versperrt =
			querfeldeinKosten(self.W, ax, az, bx, bz, startY, zielY, startTief, zielTief, pause)
		local weit = abstand2D(ax, az, bx, bz) > EINSTELLUNG.AnschlussRadius
		-- Gehört Start oder Ziel zu einem Gehweg, gibt es den direkten Weg nur auf demselben Gehweg
		local gleicherWeg = startWeg == zielWeg
		-- oder auf zwei Wegen, die ein Verbindungsweg verknüpft, aber nur frei und kurz: Wer auf der Schwelle
		-- zum Glitzerdom steht (gehört zum Glitzerdom-Weg) und ein Ziel in der Vorhalle hat, ginge sonst erst
		-- zurück zum Anfang des Glitzerdom-Wegs (-60, -762) und über den Knoten (-60, -750) (bis +20 Studs)
		local verbunden = startWeg ~= nil and zielWeg ~= nil and (self.verbunden[startWeg] or {})[zielWeg] == true
		if
			not gleicherWeg
			and verbunden
			and not versperrt
			and preis < math.huge
			and abstand2D(ax, az, bx, bz) <= EINSTELLUNG.VerbindungDirekt
		then
			direkt = preis
		elseif gleicherWeg and not (weit and nass and not startNotfall and not zielNotfall) then
			direkt = preis
			-- im Glitzerdom versperren Kristallbaum oder Drusen die Gerade: Umweg am Rand der Kreise
			if (versperrt or (preis == math.huge and startTief and zielTief)) and startY and zielY then
				local punkte, upreis = umwegUmHindernisse(self.W, ax, az, bx, bz, startY, zielY, pause, true)
				if punkte and upreis and upreis < preis then
					direkt, umweg = upreis, punkte
				end
			end
		end
	end

	-- (Fix 9) Ohne Höhen nie über die freien Punkte: Sie gelten nur über Tage, und seit sie mit allen Knoten im
	-- Umkreis verbunden sind, lief sonst auch eine Route ohne Höhen quer über den Hof über sie
	local mitHoehe = ay ~= nil and by ~= nil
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
					if not fertig[n] and (mitHoehe or not self.istFrei[n]) then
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
	-- Umwege um Hindernisse: je Stück der Folge die Punkte dazwischen (Index i = Stück folge[i] -> folge[i + 1])
	local umwegeFolge = {}
	if #folge == 2 then
		umwegeFolge[1] = umweg
	else
		umwegeFolge[1] = startUmwege[folge[2]]
		local zu = zielUmwege[folge[#folge - 1]] -- vom Ziel zum Knoten gerechnet: umdrehen
		if zu then
			local r = {}
			for j = #zu, 1, -1 do
				table.insert(r, zu[j])
			end
			umwegeFolge[#folge - 1] = r
		end
	end
	return folge, arten, umwegeFolge, g[ZIEL]
end

----------------------------------------------------------------------
-- Ausgabe: Punkte zusammensetzen und vereinfachen
----------------------------------------------------------------------

-- Douglas-Peucker für einen Abschnitt gleicher Art (Index a bis e, beide bleiben).
-- Ein Punkt bleibt, wenn er seitlich mehr als Vereinfachen oder in der Höhe mehr als
-- HoehenToleranz von der Verbindungslinie abweicht. Markiert behaltene Punkte in `behalten`.
-- frei(p, q) = false: Die Abkürzung p-q ginge durch den Fels oder zu nah an die Höhlenwand (Engstelle), dann
-- bleibt der weiteste Punkt trotzdem.
local function vereinfache(punkte, a: number, e: number, behalten: { boolean }, frei: ((any, any) -> boolean)?)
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
		if ende - anfang >= 2 and not (weitester and weiteste > 1) and frei and not frei(p, q) then
			weitester, weiteste = weitester or (anfang + ende) // 2, math.huge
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

-- Liegt (x, z) im Grundriss eines Hohlraums mit eckenFrei (Weltkarte.Hohlraeume: Vorhalle, Durchgang)?
local function eckenFreiAn(W, x: number, z: number): boolean
	for _, k in W.Hohlraeume or {} do
		if k.eckenFrei and x >= k.x0 and x < k.x1 and z >= k.z0 and z < k.z1 then
			return true
		end
	end
	return false
end

-- Ecken abschneiden (Fix 8): Die Route folgt im Berg dem Weg von Knoten zu Knoten. Wo der Weg einen Bogen macht (die
-- S-Kurve hinter dem Durchbruch, die Achse x = -60 in der Vorhalle), ging der Pfeil bis an den Knoten und zurück,
-- bis 11 Studs Umweg. Darum an jedem Knick q zwischen p und r (alle drei im Berg und in einem Hohlraum mit eckenFrei,
-- dort kennt der Wegfinder Fels und Wände vollständig; nicht im Glitzerdom, siehe Weltkarte): q durch zwei Punkte
-- auf den beiden Stücken ersetzen (ein Viertel, die Hälfte oder das ganze Stück), wenn die Abkürzung frei ist
-- (durchHoehlenFels: kein Fels, keine Wand, nicht näher an Höhlenwand und Buckel als erlaubt, durch keinen
-- Hindernis-Kreis) und die neuen Punkte einer Wand im Berg nicht näher kommen als q. Die größte Ersparnis zuerst.
local ECKEN_TEILE = { { 1, 1 }, { 1, 0.5 }, { 0.5, 1 }, { 0.5, 0.5 }, { 1, 0.25 }, { 0.25, 1 }, { 0.25, 0.25 } }
local function eckenAbschneiden(W, punkte, pause: (() -> ())?)
	if #punkte < 3 or type(W.Hohlraeume) ~= "table" then
		return punkte
	end
	local neu = { punkte[1] }
	for i = 2, #punkte - 1 do
		local p, q, r = neu[#neu], punkte[i], punkte[i + 1]
		local geschnitten = false
		if p.tief and q.tief and r.tief and eckenFreiAn(W, q.x, q.z) then
			local lpq, lqr = abstand2D(p.x, p.z, q.x, q.z), abstand2D(q.x, q.z, r.x, r.z)
			-- die neuen Punkte nicht näher an eine Wand im Berg als q (höchstens WandAbstand): sonst schnitte die
			-- Route die Ecke einer Rückwand mit 0,4 Abstand (Fix 8, Gegenprüfung test-wand)
			local wandGrenze = math.min(EINSTELLUNG.WandAbstand, wandAbstandAn(W, q.x, q.z)) - 0.01
			local kandidaten = {}
			for _, f in ECKEN_TEILE do
				-- x auf q-p, y auf q-r
				local xx, xz = q.x + (p.x - q.x) * f[1], q.z + (p.z - q.z) * f[1]
				local yx, yz = q.x + (r.x - q.x) * f[2], q.z + (r.z - q.z) * f[2]
				local ersparnis = lpq * f[1] + lqr * f[2] - abstand2D(xx, xz, yx, yz)
				if
					ersparnis > 0.3
					and eckenFreiAn(W, xx, xz)
					and eckenFreiAn(W, yx, yz)
					and wandAbstandAn(W, xx, xz) >= wandGrenze
					and wandAbstandAn(W, yx, yz) >= wandGrenze
				then
					table.insert(kandidaten, { f[1], f[2], xx, xz, yx, yz, ersparnis })
				end
			end
			table.sort(kandidaten, function(a, b)
				return a[7] > b[7]
			end)
			for _, c in kandidaten do
				local fels, tiefe = durchHoehlenFels(W, c[3], c[4], c[5], c[6], pause)
				if not fels and tiefe == 0 then
					local art = if p.art == q.art then q.art else "Gelaende"
					if c[1] < 1 then
						local y = q.y + (p.y - q.y) * c[1]
						table.insert(neu, { x = c[3], y = y, z = c[4], art = art, tief = true })
					else
						p.art = art
					end
					if c[2] < 1 then
						local y = q.y + (r.y - q.y) * c[2]
						table.insert(neu, { x = c[5], y = y, z = c[6], art = q.art, tief = true })
					end
					geschnitten = true
					break
				end
			end
		end
		if not geschnitten then
			table.insert(neu, q)
		end
	end
	table.insert(neu, punkte[#punkte])
	return neu
end

-- Liegt (x, z) in einer Wand im Berg (Hohlraeume.waende)? Dann die Stellen knapp außerhalb (0,05 vor jeder Kante der
-- Wände, in denen der Punkt liegt, und in keiner Wand), die nächste zuerst. Sonst eine leere Liste.
local function stellenVorDerWand(W, x: number, z: number): { { number } }
	local drin = {}
	for _, k in W.Hohlraeume or {} do
		for _, w in k.waende or {} do
			if rechteckTiefe(w, x, z) > 0 then
				table.insert(drin, w)
			end
		end
	end
	local stellen = {}
	for _, w in drin do
		for _, s in { { w.x0 - 0.05, z }, { w.x1 + 0.05, z }, { x, w.z0 - 0.05 }, { x, w.z1 + 0.05 } } do
			local frei = true
			for _, k in W.Hohlraeume do
				for _, v in k.waende or {} do
					if rechteckTiefe(v, s[1], s[2]) > 0 then
						frei = false
					end
				end
			end
			if frei then
				table.insert(stellen, { s[1], s[2], abstand2D(x, z, s[1], s[2]) })
			end
		end
	end
	table.sort(stellen, function(a, b)
		return a[3] < b[3]
	end)
	return stellen
end

-- (Fix 8) Stellen schräg vor den Ecken und vor der nächsten Kante der Wände im Berg nahe (x, z) (näher als
-- EckNah): EckAbstand vor der Ecke in beiden Achsen, vor der Kante EckAbstand senkrecht davor. Nur Stellen im selben
-- Hohlraum, mindestens WandAbstand vor jeder Wand und von (x, z) aus frei zu erreichen (durchHoehlenFels), die
-- nächste zuerst, höchstens EckStellen viele. Liegt (x, z) in keinem Hohlraum, eine leere Liste.
local function eckStellen(W, x: number, z: number, y: number): { { number } }
	local hohlraum = imBerg(W, x, y, z)
	if not hohlraum then
		return {}
	end
	local e, nah = EINSTELLUNG.EckAbstand, EINSTELLUNG.EckNah
	local kandidaten = {}
	for _, k in W.Hohlraeume or {} do
		for _, w in k.waende or {} do
			if rechteckAbstand(w, x, z) < nah then
				for _, c in
					{ { w.x0 - e, w.z0 - e }, { w.x1 + e, w.z0 - e }, { w.x0 - e, w.z1 + e }, { w.x1 + e, w.z1 + e } }
				do
					table.insert(kandidaten, c)
				end
				-- vor der nächsten Kante: der nächste Punkt des Rechtecks, von dort senkrecht hinaus
				local nx, nz = math.clamp(x, w.x0, w.x1), math.clamp(z, w.z0, w.z1)
				local dx, dz = x - nx, z - nz
				local d = math.sqrt(dx * dx + dz * dz)
				if d > 1e-6 then
					table.insert(kandidaten, { nx + dx / d * e, nz + dz / d * e })
				end
			end
		end
	end
	local stellen = {}
	for _, c in kandidaten do
		if
			imBerg(W, c[1], y, c[2]) == hohlraum
			and wandAbstandAn(W, c[1], c[2]) >= EINSTELLUNG.WandAbstand
			and abstand2D(x, z, c[1], c[2]) > 0.05
		then
			local fels, tiefe = durchHoehlenFels(W, x, z, c[1], c[2])
			if not fels and tiefe == 0 then
				table.insert(stellen, { c[1], c[2], abstand2D(x, z, c[1], c[2]) })
			end
		end
	end
	table.sort(stellen, function(a, b)
		return a[3] < b[3]
	end)
	while #stellen > EINSTELLUNG.EckStellen do
		table.remove(stellen)
	end
	return stellen
end

-- (Fix 8) Umweg über eine Ecke: Liegt eine Wand im Berg nahe der Geraden a-b (näher als EckNah), die Gerade über
-- eine Stelle EckAbstand oder EckWeiter schräg vor einer ihrer Ecken (beide Stücke frei: durchHoehlenFels). Die
-- kürzeste; nil, wenn keine frei ist. Für kurze Routen, an denen eine Stütze zwischen Start und Ziel steht: Dort hat
-- das Netz keinen Knoten, die Route ging sonst über einen fernen (9,5 Studs Luftlinie, 15,3 Route).
local function ueberEcke(W, ax: number, az: number, bx: number, bz: number, y: number): (number?, number?, number)
	local hohlraum = imBerg(W, ax, y, az)
	if not hohlraum or imBerg(W, bx, y, bz) ~= hohlraum then
		return nil, nil, math.huge
	end
	local nah = EINSTELLUNG.EckNah
	local x0, x1 = math.min(ax, bx) - nah, math.max(ax, bx) + nah
	local z0, z1 = math.min(az, bz) - nah, math.max(az, bz) + nah
	local besteX, besteZ, beste = nil, nil, math.huge
	for _, k in W.Hohlraeume or {} do
		for _, w in k.waende or {} do
			if x1 > w.x0 and x0 < w.x1 and z1 > w.z0 and z0 < w.z1 then
				-- dicht vor der Ecke und weiter weg (von dort kommt das Stück an der Kante mit WandAbstand vorbei)
				for _, e in { EINSTELLUNG.EckAbstand, EINSTELLUNG.EckWeiter } do
					for _, c in
						{
							{ w.x0 - e, w.z0 - e },
							{ w.x1 + e, w.z0 - e },
							{ w.x0 - e, w.z1 + e },
							{ w.x1 + e, w.z1 + e },
						}
					do
						local l = abstand2D(ax, az, c[1], c[2]) + abstand2D(c[1], c[2], bx, bz)
						if
							l < beste
							and imBerg(W, c[1], y, c[2]) == hohlraum
							and wandAbstandAn(W, c[1], c[2]) >= EINSTELLUNG.WandAbstand
						then
							local fels1, tiefe1 = durchHoehlenFels(W, ax, az, c[1], c[2])
							if not fels1 and tiefe1 == 0 then
								local fels2, tiefe2 = durchHoehlenFels(W, c[1], c[2], bx, bz)
								if not fels2 and tiefe2 == 0 then
									besteX, besteZ, beste = c[1], c[2], l
								end
							end
						end
					end
				end
			end
		end
	end
	return besteX, besteZ, beste
end

-- (Fix 8) An eine Route von verschobenen Enden die kurzen Stücke vom echten Start (Länge ls) und zum echten Ziel
-- (Länge lz) anhängen (0 = nicht verschoben)
local function stueckeAnhaengen(r, ax, az, ay, aTief, ls: number, bx, bz, by, bTief, lz: number)
	local p = r.punkte
	if ls > 0 then
		table.insert(p, 1, { x = ax, y = ay, z = az, art = p[1].art, tief = aTief })
		r.laenge += ls
	end
	if lz > 0 then
		p[#p].art = p[#p - 1].art
		table.insert(p, { x = bx, y = by, z = bz, art = p[#p].art, tief = bTief })
		r.laenge += lz
	end
	return r
end

-- `geschoben` (nur intern): Start und Ziel nicht mehr verschieben (aus der Wand, vor die Ecken; siehe unten).
function Netz:route(
	ax: number,
	az: number,
	bx: number,
	bz: number,
	pause: (() -> ())?,
	ay: number?,
	by: number?,
	geschoben: boolean?
)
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
	local folge, arten, umwegeFolge, kosten = self:suche(ax, az, bx, bz, pause, ay, by)
	if not folge or not arten then
		return nil
	end
	-- Liegen Start oder Ziel im Berg in einer Wand (Kartenpunkt in der Stirnwand des Vorbaus) und ist jeder
	-- Anschluss versperrt, wäre die Route die Gerade, auch quer durch eine andere Wand und den Fels. Dann von einer
	-- Stelle knapp vor der Wand rechnen (die nächste mit freier Route) und das kurze Stück durch die Wand anhängen.
	-- (Fix 9) Liegt Start oder Ziel in einer Wand und führt sein Anschluss über Umweg-Punkte (eckWege), rechnet die
	-- Route das auch und nimmt die kürzere: Zum Kartenpunkt (-9, -726,5) in der Stirnwand hinter dem Türstock lief der
	-- Anschluss sonst 17 Studs schräg durch den Vorbau (51 statt 36 Studs). Ohne Umweg-Punkte nicht (Ziel in der Lore:
	-- doppelte Rechenzeit).
	local umStart = umwegeFolge ~= nil and umwegeFolge[1] ~= nil and next(umwegeFolge[1]) ~= nil
	local umZiel = umwegeFolge ~= nil and umwegeFolge[#folge - 1] ~= nil and next(umwegeFolge[#folge - 1]) ~= nil
	local wandWeg, wandKosten = nil, math.huge
	if not geschoben and ay and by then
		local startYG, _a, startTiefG = bodenAn(self.W, ax, az, ay)
		local zielYG, _b, zielTiefG = bodenAn(self.W, bx, bz, by)
		local starts = if startTiefG then stellenVorDerWand(self.W, ax, az) else {}
		local ziele = if zielTiefG then stellenVorDerWand(self.W, bx, bz) else {}
		if kosten == math.huge or (#starts > 0 and umStart) or (#ziele > 0 and umZiel) then
			table.insert(starts, 1, { ax, az, 0 })
			table.insert(ziele, 1, { bx, bz, 0 })
			local paare = {}
			for i, s in starts do
				for j, z in ziele do
					if i > 1 or j > 1 then
						table.insert(paare, { s, z, s[3] + z[3] })
					end
				end
			end
			table.sort(paare, function(a, b)
				return a[3] < b[3]
			end)
			for _, paar in paare do
				local s, z = paar[1], paar[2]
				local r, k2 = self:route(s[1], s[2], z[1], z[2], pause, ay, by, true)
				if r and k2 < math.huge then
					local rw = stueckeAnhaengen(r, ax, az, startYG, startTiefG, s[3], bx, bz, zielYG, zielTiefG, z[3])
					if kosten == math.huge then
						return rw, k2
					end
					wandWeg, wandKosten = rw, k2
					break
				end
			end
		end
	end
	-- die kürzere von r und der Route von der Stelle vor der Wand
	local function mitWand(r, k: number)
		if wandWeg and wandWeg.laenge < r.laenge - 0.5 then
			return wandWeg, wandKosten
		end
		return r, k
	end
	-- Umwege um Hindernisse (Netz:suche): Punkt j als Eintrag -1 - j in die Folge
	local umweg = {}
	if umwegeFolge and next(umwegeFolge) then
		local f, a = { folge[1] }, {}
		for i = 1, #folge - 1 do
			for _, p in umwegeFolge[i] or {} do
				table.insert(umweg, p)
				table.insert(f, -1 - #umweg)
				table.insert(a, arten[i])
			end
			table.insert(f, folge[i + 1])
			table.insert(a, arten[i])
		end
		folge, arten = f, a
	end

	-- Lage eines Eintrags der Knotenfolge (0 = Start, -1 = Ziel)
	local function lage(k: number): (number, number?, number)
		if k == 0 then
			return ax, nil, az
		elseif k == -1 then
			return bx, nil, bz
		elseif k <= -2 then
			local p = umweg[-1 - k]
			return p[1], nil, p[2]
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
		elseif k <= -2 then
			return true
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
	local umwegPunkt = {} -- Indizes der Umweg-Punkte in punkte: bleiben beim Vereinfachen erhalten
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
			if folge[i] <= -2 then
				umwegPunkt[#punkte] = true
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

	-- Vereinfachen, nie über einen Wechsel der Art (oder zwischen Berg und über Tage) hinweg und im Berg nie
	-- durch den Fels einer Naturhöhle oder zu nah an ihre Wand (durchHoehlenFels). Mit pause: Im Dom prüft das
	-- lange Abkürzungen (2 Proben je Stud) und brauchte nach der letzten pause der Suche bis 6 ms am Stück
	-- (Raster-Test achtel, Merker der Wand leer)
	local function abkuerzungFrei(p, q): boolean
		if p.tief == false and q.tief == false then
			-- (Fix 9) über Tage nicht durch die Kiste des Vorbaus und nicht zu nah an seine Pfosten (obenDurchBerg):
			-- Vom Osthang strich die vereinfachte Linie mit 0,26 am Mundloch-Pfosten vorbei
			return not obenDurchBerg(W, p.x, p.z, q.x, q.z, pause)
		end
		return not (p.tief and q.tief) or not (durchHoehlenFels(W, p.x, p.z, q.x, q.z, pause))
	end
	local behalten = { [1] = true, [#punkte] = true }
	local anfang = 1
	for i = 2, #punkte do
		local wechsel = punkte[i].art ~= punkte[anfang].art or punkte[i].tief ~= punkte[anfang].tief
		if i == #punkte or wechsel or umwegPunkt[i] then
			behalten[i] = true
			vereinfache(punkte, anfang, i, behalten, abkuerzungFrei)
			anfang = i
		end
	end
	local ergebnis = {}
	for i, p in punkte do
		if behalten[i] then
			table.insert(ergebnis, p)
		end
	end
	ergebnis = eckenAbschneiden(W, ergebnis, pause)
	local gesamt = 0
	for i = 2, #ergebnis do
		gesamt += abstand2D(ergebnis[i - 1].x, ergebnis[i - 1].z, ergebnis[i].x, ergebnis[i].z)
	end
	-- (Fix 8) Ecken der Wände im Berg: Dort hat das Netz nur die Knoten der Wege. Stand Start oder Ziel neben einer
	-- Stütze oder einem Pfosten, war jeder Anschluss versperrt (die Route wurde die Gerade durch die Stütze) oder die
	-- Route ging über einen fernen Knoten (3 Studs Luftlinie, 26 Studs Route). Dann die Gerade über eine Stelle vor
	-- der Ecke einer Wand nahe der Geraden (ueberEcke) und, ist das noch ein Umweg, auch von Stellen vor den Ecken
	-- der Wände nahe Start und Ziel rechnen (eckStellen) und das kurze Stück dorthin anhängen; die kürzeste gilt.
	-- (Fix 9) Führt der Anschluss von Start oder Ziel über Ecken-Stellen (eckWege), schon ab 0,5 über der Geraden die
	-- Ecke versuchen: Von (-72, -743) zur Stütze (-60, -744) in der Vorhalle lief er sonst um die Stütze herum (16,2
	-- statt 12,1), knapp unter der Umweg-Grenze.
	local direkt = abstand2D(ax, az, bx, bz)
	local grenze = if umStart or umZiel then direkt + 0.5 else direkt * EINSTELLUNG.EckUmweg + EINSTELLUNG.EckUmwegPlus
	local umweg = direkt <= EINSTELLUNG.EckWeit and gesamt > grenze
	if not geschoben and ay and by and (kosten == math.huge or umweg) then
		-- erst der Umweg über eine Ecke ohne Netz (kurz und billig), dann die Paare von Stellen vor den Ecken
		if startTief and zielTief and direkt <= EINSTELLUNG.EckWeit then
			local cx, cz, l = ueberEcke(W, ax, az, bx, bz, ay)
			if cx and cz and l < (if kosten == math.huge then math.huge else gesamt - 0.5) then
				local cy = bodenAn(W, cx, cz, ay)
				local frage = frageHoehe(true, true)
				local artAC, artCB = teilArt(W, ax, az, cx, cz, frage), teilArt(W, cx, cz, bx, bz, frage)
				ergebnis = {
					{ x = ax, y = startY, z = az, art = artAC, tief = true },
					{ x = cx, y = cy, z = cz, art = artCB, tief = true },
					{ x = bx, y = zielY, z = bz, art = artCB, tief = true },
				}
				gesamt = l
				if kosten == math.huge then
					kosten = l
				end
			end
		end
		-- gut genug (kein Umweg mehr): keine weiteren Routen rechnen
		local genug = kosten < math.huge and gesamt <= direkt * EINSTELLUNG.EckUmweg + EINSTELLUNG.EckUmwegPlus
		local starts = if startTief and not genug then eckStellen(W, ax, az, ay) else {}
		local ziele = if zielTief and not genug then eckStellen(W, bx, bz, by) else {}
		if #starts > 0 or #ziele > 0 then
			table.insert(starts, 1, { ax, az, 0 })
			table.insert(ziele, 1, { bx, bz, 0 })
			local paare = {}
			for i, st in starts do
				for j, zi in ziele do
					if i > 1 or j > 1 then
						table.insert(paare, { st, zi, st[3] + zi[3] })
					end
				end
			end
			table.sort(paare, function(p, q)
				return p[3] < q[3]
			end)
			local beste, besteKosten = nil, kosten
			local besteLaenge = if kosten == math.huge then math.huge else gesamt - 0.5
			for n, paar in paare do
				if n > EINSTELLUNG.EckVersuche then
					break
				end
				local st, zi = paar[1], paar[2]
				local r, k2 = self:route(st[1], st[2], zi[1], zi[2], pause, ay, by, true)
				if r and k2 < math.huge and r.laenge + paar[3] < besteLaenge then
					beste, besteKosten, besteLaenge = { r, st, zi }, k2, r.laenge + paar[3]
				end
			end
			if beste then
				local r, st, zi = beste[1], beste[2], beste[3]
				return mitWand(
					stueckeAnhaengen(r, ax, az, startY, startTief, st[3], bx, bz, zielY, zielTief, zi[3]),
					besteKosten
				)
			end
		end
	end
	-- (intern) die Kosten der Suche als zweiter Wert, für das Schieben aus der Wand
	return mitWand({ punkte = ergebnis, laenge = gesamt }, kosten)
end

Wegfinder._intern = {
	abtasten = abtasten,
	austrittsweg = austrittsweg,
	bodenAn = bodenAn,
	querfeldeinKosten = querfeldeinKosten,
	heapRein = heapRein,
	heapRaus = heapRaus,
}

return Wegfinder
