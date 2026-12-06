-- Zeitungsrunde: welche Häuser, in welcher Reihenfolge (ZeitungPlan.luau)
--
-- Reine Rechnung ohne Dienste und ohne require, damit die Tests sie ohne Roblox prüfen können.
-- ZeitungJob.luau baut die Listen aus den echten Briefkästen und ruft diese beiden Funktionen auf:
--   waehleZiele    wählt zum Rundenstart die Häuser als kurze Kette (eine Straße nach der anderen)
--   naechstesZiel  sagt, auf welches offene Haus die Zielmarke gerade zeigen soll

local ZeitungPlan = {}

-- Studs: so viel näher muss ein anderes offenes Haus sein, damit die Zielmarke dorthin springt
-- (sonst springt sie zwischen zwei etwa gleich weiten Häusern hin und her)
local WECHSEL_VORSPRUNG = 10
-- Aus so vielen der kürzesten verschiedenen Ketten wird zufällig eine gewählt
local AUSWAHL = 6
-- Mit weniger Briefkästen gibt es keine Runde
local MIN_ZIELE = 3

ZeitungPlan.WECHSEL_VORSPRUNG = WECHSEL_VORSPRUNG

type Kasten = { nr: number, pos: Vector3 }
type Offen = { nr: number, gehweg: Vector3 }
type Kette = { nrn: { number }, laenge: number, start: number, schluessel: string }

-- Abstand entlang der Straßen: Wackelhausen ist ein Straßenraster, darum Manhattan statt Luftlinie
local function abstand(a: Vector3, b: Vector3): number
	return math.abs(a.X - b.X) + math.abs(a.Z - b.Z)
end

-- Schlüssel einer Menge von Hausnummern: sortiert und mit Komma, z. B. "101,102,110"
local function schluesselVon(nrn: { number }): string
	local sortiert = table.clone(nrn)
	table.sort(sortiert)
	local teile = {}
	for _, nr in sortiert do
		table.insert(teile, tostring(nr))
	end
	return table.concat(teile, ",")
end

-- Gierige Kette ab dem Kasten start: immer zum nächsten freien Kasten (bei Gleichstand die kleinere nr)
local function kette(kandidaten: { Kasten }, stand: Vector3, start: Kasten, n: number): Kette
	local nrn = { start.nr }
	local frei = {}
	for _, k in kandidaten do
		if k ~= start then
			table.insert(frei, k)
		end
	end
	local laenge = abstand(stand, start.pos)
	local letzter = start
	while #nrn < n and #frei > 0 do
		local besterIndex, besterAbstand = 1, math.huge
		for i, k in frei do
			local d = abstand(letzter.pos, k.pos)
			-- frei ist nach nr sortiert: bei Gleichstand bleibt die kleinere nr
			if d < besterAbstand then
				besterIndex, besterAbstand = i, d
			end
		end
		letzter = table.remove(frei, besterIndex) :: Kasten
		table.insert(nrn, letzter.nr)
		laenge += besterAbstand
	end
	return { nrn = nrn, laenge = laenge, start = start.nr, schluessel = schluesselVon(nrn) }
end

-- kaesten: { { nr, pos } }, stand: Position des Ständers, anzahl: Config.Zeitung.Ziele,
-- letzte: Schlüssel der letzten Auswahl dieses Spielers (oder nil), rng: Random (oder eine Tabelle mit
-- NextInteger). Liefert die Hausnummern IN KETTENREIHENFOLGE und den Schlüssel dieser Menge.
-- Zu wenige Briefkästen (unter 3): leere Liste und nil.
function ZeitungPlan.waehleZiele(
	kaesten: { Kasten },
	stand: Vector3,
	anzahl: number,
	letzte: string?,
	rng: any
): ({ number }, string?)
	local kandidaten = table.clone(kaesten)
	table.sort(kandidaten, function(a, b)
		return a.nr < b.nr
	end) -- gleiche Reihenfolge auf jedem Server
	local n = math.min(math.floor(anzahl), #kandidaten)
	if n < MIN_ZIELE then
		return {}, nil
	end

	local ketten: { Kette } = {}
	for _, s in kandidaten do
		table.insert(ketten, kette(kandidaten, stand, s, n))
	end
	table.sort(ketten, function(a, b)
		if a.laenge ~= b.laenge then
			return a.laenge < b.laenge
		end
		return a.start < b.start
	end)

	-- Jede Menge nur einmal (die kürzeste Kette dazu), davon die AUSWAHL kürzesten
	local gesehen = {}
	local beste: { Kette } = {}
	for _, k in ketten do
		if not gesehen[k.schluessel] then
			gesehen[k.schluessel] = true
			table.insert(beste, k)
			if #beste >= AUSWAHL then
				break
			end
		end
	end
	-- Nie zweimal hintereinander dieselben Häuser (außer es gibt keine andere Menge)
	local auswahl: { Kette } = {}
	for _, k in beste do
		if k.schluessel ~= letzte then
			table.insert(auswahl, k)
		end
	end
	if #auswahl == 0 then
		auswahl = beste
	end

	local gewaehlt = auswahl[rng:NextInteger(1, #auswahl)]
	return table.clone(gewaehlt.nrn), gewaehlt.schluessel
end

-- offene: { { nr, gehweg } } in Kettenreihenfolge, aktuell: HausNr, auf die die Zielmarke gerade
-- zeigt (oder nil), ich: Position der Figur. Liefert die HausNr, auf die JobZiel zeigen soll.
--   1. Das bisherige Ziel bleibt, solange es offen ist; sonst das erste offene der Kette.
--   2. Nur wenn ein anderes offenes Ziel (Manhattan-Abstand zum Gehweg-Punkt) mehr als
--      WECHSEL_VORSPRUNG Studs näher ist, springt die Marke dorthin (zum nächsten davon).
function ZeitungPlan.naechstesZiel(offene: { Offen }, aktuell: number?, ich: Vector3): number?
	if #offene == 0 then
		return nil
	end
	local ziel = offene[1]
	for _, o in offene do
		if o.nr == aktuell then
			ziel = o
			break
		end
	end
	local zielAbstand = abstand(ich, ziel.gehweg)
	local naechstes, naechsterAbstand = ziel, zielAbstand
	for _, o in offene do
		local d = abstand(ich, o.gehweg)
		if d < naechsterAbstand then
			naechstes, naechsterAbstand = o, d
		end
	end
	if zielAbstand - naechsterAbstand > WECHSEL_VORSPRUNG then
		return naechstes.nr
	end
	return ziel.nr
end

return ZeitungPlan
