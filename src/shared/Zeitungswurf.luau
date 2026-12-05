-- Flugbahn und Zielhilfe der Zeitungsrunde (Server und Client)
--
-- Reine Rechnung ohne Dienste und ohne require: ZeitungJob.luau (Server) und ZeitungUi.luau (Client)
-- rechnen damit genau dieselbe Bahn. Was der Zielring auf dem Bildschirm zeigt, passiert auch.
--
-- So fliegt eine Zeitung:
--   1. Sie startet an der "Hand": 1 Stud über dem HumanoidRootPart, 0,8 Studs in Blickrichtung.
--   2. Die Zielhilfe sucht einen offenen Briefkasten (zuerst im Kamera-Blick, dann im Blick der Figur,
--      dann ganz in der Nähe). Die Weite stellt sich von selbst ein, nur der seitliche Fehler bleibt.
--   3. Die Bahn ist eine Parabel mit eigener, weicher Schwerkraft G. Sie wird in kurzen Stücken mit
--      Strahlen abgeflogen, bis sie etwas trifft.
-- Config.Zeitung wird als Tabelle übergeben (Zeitungswurf.einstellungen), nie direkt gelesen.

local Zeitungswurf = {}

Zeitungswurf.G = 80 -- Studs/s², eigene Wurf-Schwerkraft (weicher als workspace.Gravity 196,2)
Zeitungswurf.HAND = 1 -- Studs über dem HumanoidRootPart startet die Zeitung
Zeitungswurf.VOR = 0.8 -- Studs in Blickrichtung vor der Figur
Zeitungswurf.VOLL_RADIUS = 0.8 -- Vorhersage Volltreffer, wenn die Bahn so nah an der Kasten-Mitte endet
Zeitungswurf.SCHRITT = 0.05 -- Sekunden je Strahl-Stück der Bahn
Zeitungswurf.NACHLAUF = 1.6 -- so viel länger als die geplante Flugzeit wird weitergesucht ...
Zeitungswurf.MIN_SUCHE = 2.0 -- ... aber mindestens so viele Sekunden (Würfe einen Hang hinab)
-- Für die Auswertung (Server) und die Vorschau (Client) gleich:
Zeitungswurf.LIEFER_HOEHE = 5 -- Studs: so weit über oder unter dem Kasten zählt eine Landung noch als zugestellt
Zeitungswurf.FALL_TIEFE = 30 -- Studs: so weit sucht der Strahl senkrecht nach unten den Boden
Zeitungswurf.DACH_HOEHE = 6 -- Studs über Weltkarte.hoehe: höher liegende Zeitungen rollen in die Tasche zurück

-- Alle Werte aus Config.Zeitung, geprüft und begrenzt (siehe einstellungen)
export type Einstellungen = {
	Ziele: number,
	Zeitungen: number,
	LohnProZeitung: number,
	VolltrefferBonus: number,
	RundenBonus: number,
	MaxWeite: number,
	FreiWeite: number,
	ZielKegel: number,
	NahRadius: number,
	Zielhilfe: number,
	LieferRadius: number,
	VolltrefferMinWeite: number,
	WurfPause: number,
	Verlust: number,
	Liegezeit: number,
	SteckZeit: number,
	MaxAbstand: number,
}

-- Ein offener Briefkasten: Hausnummer, Mitte und Größe der Box
export type Ziel = { nr: number, pos: Vector3, groesse: Vector3 }

export type Plan = {
	nr: number?, -- Hausnummer des angepeilten Briefkastens (nil = freier Wurf)
	landung: Vector3, -- geplanter Endpunkt der Bahn
	weite: number, -- waagerechte Entfernung zum Endpunkt
	winkel: number, -- Grad zwischen Blick und Briefkasten (0 bei freiem Wurf)
	seitlich: number, -- Studs neben der Briefkasten-Mitte
	voll: boolean, -- Vorhersage: Volltreffer
	wie: string, -- "Blick" | "Figur" | "Nah" | "Frei"
	dauer: number, -- Flugzeit bis zum Endpunkt
	v: Vector3, -- Startgeschwindigkeit
}

-- Abschnitt: Einstellungen -----------------------------------------------------------------------

local function zahl(wert: any, standard: number): number
	return if type(wert) == "number" and wert == wert and math.abs(wert) < 1e9 then wert else standard
end

local function ganz(wert: any, standard: number, min: number, max: number): number
	return math.clamp(math.floor(zahl(wert, standard)), min, max)
end

-- Liest Config.Zeitung (oder eine Test-Tabelle) geschützt: fehlende oder kaputte Werte bekommen den
-- Standard, alles wird auf sinnvolle Grenzen gesetzt. Bei jedem Gebrauch neu aufrufen (die Sim kürzt
-- zum Beispiel Liegezeit und SteckZeit zur Laufzeit).
function Zeitungswurf.einstellungen(cfg: any): Einstellungen
	local c = if type(cfg) == "table" then cfg else {}
	local ziele = ganz(c.Ziele, 6, 1, 24)
	local zeitungen = math.max(ziele, ganz(c.Zeitungen, 8, 1, 30))
	local maxWeite = math.clamp(zahl(c.MaxWeite, 32), 8, 60)
	return {
		Ziele = ziele,
		Zeitungen = zeitungen,
		LohnProZeitung = ganz(c.LohnProZeitung, 6, 0, 1000),
		VolltrefferBonus = ganz(c.VolltrefferBonus, 3, 0, 1000),
		RundenBonus = ganz(c.RundenBonus, 12, 0, 10000),
		MaxWeite = maxWeite,
		FreiWeite = math.clamp(zahl(c.FreiWeite, 16), 2, maxWeite),
		ZielKegel = math.clamp(zahl(c.ZielKegel, 35), 5, 60),
		NahRadius = math.clamp(zahl(c.NahRadius, 8), 0, 12),
		Zielhilfe = math.clamp(zahl(c.Zielhilfe, 0.6), 0, 1),
		LieferRadius = math.clamp(zahl(c.LieferRadius, 4.5), 0.5, 12),
		VolltrefferMinWeite = math.clamp(zahl(c.VolltrefferMinWeite, 5), 0, maxWeite),
		WurfPause = math.clamp(zahl(c.WurfPause, 0.5), 0.1, 5),
		Verlust = ganz(c.Verlust, 2, 0, zeitungen),
		Liegezeit = math.clamp(zahl(c.Liegezeit, 40), 0.1, 600),
		SteckZeit = math.clamp(zahl(c.SteckZeit, 25), 0.1, 600),
		MaxAbstand = math.clamp(zahl(c.MaxAbstand, 12), 4, 40),
	}
end

-- Abschnitt: Prüfen ------------------------------------------------------------------------------

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function endlich(x: number): boolean
	return x == x and x > -1e6 and x < 1e6
end

-- Gültiger Vector3 ohne NaN und unendlich (alles, was vom Client kommt, geht hier durch)
function Zeitungswurf.gueltig(v: any): boolean
	return typeof(v) == "Vector3" and endlich(v.X) and endlich(v.Y) and endlich(v.Z)
end

-- Flache Einheits-Richtung aus einem Blick-Vektor (Kamera- oder Figur-LookVector).
-- nil, wenn ungültig, länger als 1,05 (kein Einheitsvektor: Trick-Client) oder fast senkrecht.
function Zeitungswurf.richtung(blick: any): Vector3?
	if not Zeitungswurf.gueltig(blick) or blick.Magnitude > 1.05 then
		return nil
	end
	local b = flach(blick)
	if b.Magnitude < 0.2 then
		return nil
	end
	return b.Unit
end

-- Wurf-Richtung aus Kamera-Blick und Figur-Blick, gleich für Server und Ring-Vorschau.
-- blick muss ein Einheitsvektor sein (sonst nil: Trick-Client). Schaut die Kamera fast senkrecht nach
-- unten (am Anschlag der Standard-Kamera), zählt stattdessen die Blickrichtung der Figur.
function Zeitungswurf.wurfRichtung(blick: any, blickFigur: any): Vector3?
	if not Zeitungswurf.gueltig(blick) or math.abs(blick.Magnitude - 1) > 0.05 then
		return nil
	end
	return Zeitungswurf.richtung(blick) or Zeitungswurf.richtung(blickFigur)
end

-- Abschnitt: Bahn --------------------------------------------------------------------------------

-- Startpunkt der Zeitung: über der Figur, ein Stück in Blickrichtung (richtung = Ergebnis von richtung())
function Zeitungswurf.hand(wurzel: Vector3, richtung: Vector3): Vector3
	return wurzel + Vector3.new(0, Zeitungswurf.HAND, 0) + flach(richtung).Unit * Zeitungswurf.VOR
end

-- Flugzeit für eine waagerechte Weite: kurze Würfe flach, weite höher
function Zeitungswurf.flugzeit(weite: number): number
	return math.clamp(0.35 + weite / 60, 0.4, 0.9)
end

-- Startgeschwindigkeit, damit die Zeitung nach dauer Sekunden bei nach ist
function Zeitungswurf.startTempo(von: Vector3, nach: Vector3, dauer: number): Vector3
	local g = Vector3.new(0, -Zeitungswurf.G, 0)
	return (nach - von - g * (0.5 * dauer * dauer)) / dauer
end

-- Ort der Zeitung t Sekunden nach dem Abwurf
function Zeitungswurf.punkt(von: Vector3, v: Vector3, t: number): Vector3
	return von + v * t + Vector3.new(0, -0.5 * Zeitungswurf.G * t * t, 0)
end

-- Abschnitt: Zielhilfe ---------------------------------------------------------------------------

-- Vorzeichenbehafteter Winkel (Grad) von a nach b in der Ebene (beide flach)
local function winkelZwischen(a: Vector3, b: Vector3): number
	local kreuz = a.X * b.Z - a.Z * b.X
	local punkt = a.X * b.X + a.Z * b.Z
	return math.deg(math.atan2(kreuz, punkt))
end

-- Bestes Ziel im Kegel um die Richtung b (oder nil): kleiner Winkel und kurze Weite gewinnen
local function imKegel(von: Vector3, b: Vector3, ziele: { Ziel }, c: Einstellungen): (Ziel?, number, number)
	local beste, besterWert, besterWinkel, besteWeite = nil, math.huge, 0, 0
	for _, z in ziele do
		local d = flach(z.pos - von)
		local weite = d.Magnitude
		if weite <= c.MaxWeite then
			local w = if weite < 1.5 then 0 else winkelZwischen(b, d.Unit)
			if math.abs(w) <= c.ZielKegel then
				local wert = math.abs(w) + 0.5 * weite
				if wert < besterWert then
					beste, besterWert, besterWinkel, besteWeite = z, wert, w, weite
				end
			end
		end
	end
	return beste, besterWinkel, besteWeite
end

-- Nächstes Ziel bis NahRadius, egal in welcher Richtung. Der Winkel ist der kleinere der beiden
-- Blick-Winkel, begrenzt auf ZielKegel: aus der Nähe kommt die Zeitung so immer an.
local function inDerNaehe(von: Vector3, b1: Vector3?, b2: Vector3?, ziele: { Ziel }, c: Einstellungen)
	local beste, besteWeite = nil, c.NahRadius
	for _, z in ziele do
		local weite = flach(z.pos - von).Magnitude
		if weite <= besteWeite then
			beste, besteWeite = z, weite
		end
	end
	if not beste then
		return nil, 0, 0
	end
	local d = flach(beste.pos - von)
	local winkel = math.huge
	for _, r in { b1, b2 } do
		local w = if d.Magnitude < 1.5 then 0 else winkelZwischen(r, d.Unit)
		if math.abs(w) < math.abs(winkel) then
			winkel = w
		end
	end
	return beste, math.clamp(winkel, -c.ZielKegel, c.ZielKegel), besteWeite
end

-- Plant einen Wurf. von = Hand, blick = Kamera-Blick, blickFigur = Blick der Figur (beide werden mit
-- richtung() geprüft), ziele = offene Briefkästen, c = einstellungen(Config.Zeitung).
-- Reihenfolge: 1. Kegel um den Kamera-Blick, 2. Kegel um den Figur-Blick, 3. nächstes Ziel bis
-- NahRadius, 4. freier Wurf. nil, wenn keine der beiden Richtungen brauchbar ist.
function Zeitungswurf.zielen(von: Vector3, blick: any, ziele: { Ziel }, c: Einstellungen, blickFigur: any?): Plan?
	local b1 = Zeitungswurf.richtung(blick)
	local b2 = Zeitungswurf.richtung(blickFigur)
	local b = b1 or b2
	if not b then
		return nil
	end
	local beste, besterWinkel, besteWeite, wie = nil, 0, 0, "Frei"
	if b1 then
		beste, besterWinkel, besteWeite = imKegel(von, b1, ziele, c)
		wie = "Blick"
	end
	if not beste and b2 then
		beste, besterWinkel, besteWeite = imKegel(von, b2, ziele, c)
		wie = "Figur"
	end
	if not beste then
		beste, besterWinkel, besteWeite = inDerNaehe(von, b1, b2, ziele, c)
		wie = if beste then "Nah" else "Frei"
	end
	local landung, nr, seitlich, weite, voll
	if beste then
		-- Endpunkt auf der Oberkante des Kastens, seitlich versetzt um den Rest-Fehler des Blicks
		local oben = beste.pos + Vector3.new(0, beste.groesse.Y / 2, 0)
		local d = flach(beste.pos - von)
		local quer = if d.Magnitude > 0.01 then Vector3.new(d.Z, 0, -d.X).Unit else Vector3.new(0, 0, 0)
		seitlich = besteWeite * math.sin(math.rad(besterWinkel)) * (1 - c.Zielhilfe)
		landung = oben + quer * seitlich
		nr = beste.nr
		weite = besteWeite
		voll = math.abs(seitlich) <= Zeitungswurf.VOLL_RADIUS and besteWeite >= c.VolltrefferMinWeite
	else
		-- Freier Wurf: FreiWeite nach vorn und etwas nach unten, danach fliegt die Bahn weiter
		landung = von + b * c.FreiWeite + Vector3.new(0, -4, 0)
		seitlich, weite, voll, besterWinkel = 0, c.FreiWeite, false, 0
	end
	local dauer = Zeitungswurf.flugzeit(weite)
	return {
		nr = nr,
		landung = landung,
		weite = weite,
		winkel = besterWinkel,
		seitlich = seitlich,
		voll = voll,
		wie = wie,
		dauer = dauer,
		v = Zeitungswurf.startTempo(von, landung, dauer),
	}
end

-- Fliegt die Bahn mit Strahl-Stücken ab. strahl(a, richtung) -> RaycastResult? (Workspace:Raycast mit
-- den passenden RaycastParams). Liefert Treffer (oder nil), Zeit und Ort des Aufpralls. Ohne Treffer:
-- nil, die ganze Suchzeit und der letzte Punkt der Bahn.
function Zeitungswurf.bahn(
	von: Vector3,
	v: Vector3,
	dauer: number,
	strahl: (Vector3, Vector3) -> any
): (any?, number, Vector3)
	local ende = math.max(dauer * Zeitungswurf.NACHLAUF, Zeitungswurf.MIN_SUCHE)
	local t, a = 0, von
	while t < ende do
		local t2 = math.min(ende, t + Zeitungswurf.SCHRITT)
		local b = Zeitungswurf.punkt(von, v, t2)
		local treffer = strahl(a, b - a)
		if treffer then
			local anteil = (treffer.Position - a).Magnitude / math.max(1e-6, (b - a).Magnitude)
			return treffer, t + (t2 - t) * math.clamp(anteil, 0, 1), treffer.Position
		end
		t, a = t2, b
	end
	return nil, ende, a
end

return Zeitungswurf
