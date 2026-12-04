-- Rennbahn: Maße und Regeln der Beschleunigungs-Rennbahn östlich von Wackelhausen.
-- Server (Zonen/Rennstrecke.luau baut sie, Rennen.luau misst die Zeiten) und Client (Rennen.luau: Ampel und
-- Anzeige) lesen dieselben Zahlen.
--
-- So liegt die Bahn (Blick von oben, Norden = -Z, Osten = +X):
--
--   z -512  +--------------------- Tribuene und Bestenliste ----------------------+
--   z -486  | Nordmauer                                                           |
--           | Vorstart | Box | Bahn 1  ------------------> | Ziel | Auslauf | Polster
--           |          | Box | Bahn 2  ------------------> |      |         |
--           |          | Box | Bahn 3  ------------------> |      |         |
--           |          | Box | Bahn 4  ------------------> |      |         |
--   z -428  |          |     Trennmauer ------------------------------+ Wende |
--   z -410  |          <----------------- Rueckfahrt <-----------------+       |
--   z -384  +-- Zufahrt (von den Wabbel-Werken) ----------------------------------+
--           x 560      x 606 (Start)               x 856 (Ziel)              x 940
--
-- Ablauf eines Rennens (Rennen.luau):
--   1. Wer mit seinem Auto in einer Startbox steht (fast still), ist "bereit".
--   2. Ab dem ersten bereiten Auto wartet die Bahn SAMMELN Sekunden auf Gegner.
--   3. Dann läuft die Ampel: drei Gelb im Abstand GELB_TAKT, danach Grün zur Server-Zeit "GruenUm".
--      Wer vor Grün über die Startlinie fährt: Frühstart.
--   4. Die Zeit läuft je Auto ab der Startlinie bis zur Ziellinie. Wer zuerst im Ziel ist, gewinnt.

local Rennbahn = {}

Rennbahn.BODEN = 10 -- ebener Boden der Zone (Weltkarte.Zonen "Rennbahn", hoehe)
Rennbahn.OBEN = 10.2 -- Oberkante des Asphalts

-- Ausdehnung der Zone (wie in Weltkarte.luau)
Rennbahn.ZONE = { x0 = 560, z0 = -512, x1 = 952, z1 = -384 }

-- Bahnen: Mitte in Z (Bahn 1 im Norden, an der Tribüne), Breite je Bahn
Rennbahn.BAHN_BREITE = 14
Rennbahn.BAHNEN = { -477, -463, -449, -435 }
Rennbahn.STREIFEN = { z0 = -484, z1 = -428 } -- Asphalt der vier Bahnen

-- Startbox: hier muss die Mitte des Autos (Fahrgestell) stehen, um "bereit" zu sein
Rennbahn.BOX_X0 = 594
Rennbahn.START_X = 606 -- Startlinie (ab hier läuft die Zeit)
Rennbahn.AMPEL_X = 630 -- Ampel-Brücke: ein Stück vor der Startlinie, damit die Fahrer sie vor sich sehen
Rennbahn.ZIEL_X = 856 -- Ziellinie: 250 Studs Rennstrecke
Rennbahn.POLSTER_X = 934 -- Gelee-Polster am Ende des Auslaufs (Westkante)
Rennbahn.WENDE_X = 900 -- hier endet die Trennmauer: Wende in die Rückfahrt

-- Rückfahrt (von Ost nach West) und Vorstart-Platz
Rennbahn.RUECK = { z0 = -426, z1 = -410 }
Rennbahn.VORSTART = { x0 = 562, x1 = 594, z0 = -484, z1 = -410 }
Rennbahn.ZUFAHRT = { x = 576, z = -384 } -- hier kommt die Straße an (Knoten RennbahnTor)

-- Zeiten (Sekunden)
Rennbahn.SAMMELN = 6 -- so lange wartet die Bahn nach dem ersten bereiten Auto auf Gegner
Rennbahn.GELB_TAKT = 0.6 -- Abstand der drei Gelb-Lichter und von Gelb 3 bis Grün
Rennbahn.VORLAUF = 1.2 -- von "Ampel an" (alle Bereit-Lichter leuchten) bis Gelb 1
Rennbahn.HOECHSTZEIT = 20 -- wer so lange nach Grün nicht im Ziel ist, scheidet aus
Rennbahn.NACHLAUF = 5 -- so lange zeigt die Ampel das Ergebnis, dann ist die Bahn wieder frei

-- Wann geht welches Licht an? (Sekunden vor Grün)
function Rennbahn.gelbVorGruen(nummer: number): number
	return (4 - nummer) * Rennbahn.GELB_TAKT -- Gelb 1: 1,8 s, Gelb 2: 1,2 s, Gelb 3: 0,6 s vor Grün
end

-- Toleranzen
Rennbahn.STILL = 4 -- Studs/s: langsamer gilt als "steht" (in der Startbox)
Rennbahn.SPUR = 8 -- so weit darf die Auto-Mitte seitlich von der Bahnmitte weg (sonst: Bahn verlassen)

-- Belohnung (Perlen)
Rennbahn.PERLEN_ZIEL = 10 -- jedes Auto, das ehrlich ins Ziel kommt
Rennbahn.PERLEN_SIEG = 20 -- dazu für den Sieger, wenn mindestens zwei Autos gestartet sind

-- In welcher Startbox steht dieser Punkt? (Bahn-Nummer oder nil)
function Rennbahn.boxBei(x: number, z: number): number?
	if x < Rennbahn.BOX_X0 or x > Rennbahn.START_X then
		return nil
	end
	for i, bz in Rennbahn.BAHNEN do
		if math.abs(z - bz) <= Rennbahn.BAHN_BREITE / 2 - 1.5 then
			return i
		end
	end
	return nil
end

-- Liegt der Punkt auf der Rennbahn (Startboxen, Strecke, Auslauf)?
function Rennbahn.aufStreifen(x: number, z: number): boolean
	local S = Rennbahn.STREIFEN
	return x >= Rennbahn.BOX_X0 - 4 and x <= Rennbahn.POLSTER_X and z >= S.z0 and z <= S.z1
end

-- Zeit als Text: 5.234 -> "5,23 s"
function Rennbahn.zeitText(sekunden: number?): string
	if type(sekunden) ~= "number" or sekunden ~= sekunden then
		return "–"
	end
	local hundertstel = math.floor(sekunden * 100 + 0.5)
	return string.format("%d,%02d s", hundertstel // 100, hundertstel % 100)
end

-- Fortschritt-Name für die Bestzeit eines Autotyps (gespeichert in Tausendstel Sekunden)
function Rennbahn.bestzeitName(typId: string): string
	return "Renn_" .. typId
end

-- Durchfahrt einer Linie bei x = linie zwischen zwei Messungen (Zeit t0/t1, Lage x0/x1): genaue Zeit
function Rennbahn.durchfahrt(linie: number, t0: number, x0: number, t1: number, x1: number): number?
	if x0 < linie and x1 >= linie and x1 > x0 then
		return t0 + (t1 - t0) * (linie - x0) / (x1 - x0)
	end
	return nil
end

return Rennbahn
