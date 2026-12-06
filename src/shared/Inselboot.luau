-- Inselboot: Lage der Anleger und die Fahrtrouten des Inselboots "Inselhüpfer" (Hafen <-> drei Inseln).
--
-- Server (src/server/Inselboot.luau) und Clients (src/client/Inselboot.luau) rechnen mit genau diesen
-- Funktionen. Darum muss der Server nie Bewegungen schicken: Er setzt nur am Boot-Model die Attribute
-- Von, Nach und Abfahrt (Server-Zeit), und jeder Bildschirm stellt das Boot selbst an die richtige Stelle.
--
-- Eine Fahrt hat drei Teile:
--   1. Zurücksetzen: Das Boot liegt mit dem Bug zum Steg und fährt langsam rückwärts aus dem Liegeplatz.
--   2. Wenden: Es dreht sich auf der Stelle in Richtung des Ziels.
--   3. Fahrt: Eine geglättete Linie über Zwischenpunkte zum Anfahrpunkt des Ziels und von dort gerade
--      mit dem Bug voran an den Liegeplatz. Anfahren und Bremsen sind weich.
--
-- Die Stege auf den Inseln baut Zonen/Inseln.luau mit Inselboot.steg (gleiche Rechnung wie hier).

local Weltkarte = require(script.Parent.Weltkarte)

local Inselboot = {}

Inselboot.LAENGE = 20 -- Länge des Boots (Bug bis Heck)
Inselboot.BREITE = 9
Inselboot.INSEL_STEG_Y = 2.6 -- Oberkante der Inselstege (wie Zonen/Inseln.luau)
Inselboot.HAFEN_STEG_Y = 8.1 -- Oberkante der Stege im Stadthafen (WorldBuilder.luau)

local RUECKWAERTS = 28 -- so weit setzt das Boot aus dem Liegeplatz zurück
local ANFAHRT = 36 -- gerades Stück vor dem Liegeplatz
local TEMPO = 30 -- Studs/s auf freier Strecke
local TEMPO_RUECK = 6
local BESCHL = 9 -- Studs/s² beim Anfahren und Bremsen
local BESCHL_RUECK = 3
local DREH = math.rad(55) -- Wenden: Grad pro Sekunde
local ABSTAND = 2 -- Studs zwischen zwei Punkten der geglätteten Route

----------------------------------------------------------------------
-- Stege auf den Inseln
----------------------------------------------------------------------

-- Richtung der Stege (0 = Osten, 90 = Süden), jeweils grob zum Stadthafen
local STEG_RICHTUNG = {
	Muschelinsel = 215,
	Palmeninsel = 305,
	Schatzinsel = 262,
}
Inselboot.STEG_RICHTUNG = STEG_RICHTUNG

local function inselDaten(id: string)
	for _, insel in Weltkarte.Inseln do
		if insel.id == id then
			return insel
		end
	end
	return nil
end

-- Wie weit ist es von (cx, cz) in Richtung (dx, dz), bis der Boden unter `grenze` fällt?
local function abstandBis(cx: number, cz: number, dx: number, dz: number, grenze: number): number
	for r = 0, 250 do
		if Weltkarte.hoehe(cx + dx * r, cz + dz * r) < grenze then
			return r
		end
	end
	return 250
end

local stegCache = {}

-- Steg einer Insel: a = Anfang am Strand, b = Ende im Wasser (beide auf Steghöhe), dx/dz = Richtung
-- nach außen, ende = CFrame am Ende mit Blick nach außen (lokal -Z = aufs Meer, +Z = zur Insel).
-- Am Ende liegt quer der Anleger (18 x 6, lokal z -6 .. 0).
function Inselboot.steg(id: string): { [string]: any }?
	if stegCache[id] then
		return stegCache[id]
	end
	local insel = inselDaten(id)
	local grad = STEG_RICHTUNG[id]
	if not insel or not grad then
		return nil
	end
	local w = math.rad(grad)
	local dx, dz = math.cos(w), math.sin(w)
	local cx, cz = insel.x, insel.z
	local rStart = abstandBis(cx, cz, dx, dz, 1.8)
	local rEnde = abstandBis(cx, cz, dx, dz, 0) + 26
	for _ = 1, 15 do
		if Weltkarte.hoehe(cx + dx * rEnde, cz + dz * rEnde) < -3 then
			break
		end
		rEnde += 2
	end
	local y = Inselboot.INSEL_STEG_Y
	local a = Vector3.new(cx + dx * rStart, y, cz + dz * rStart)
	local b = Vector3.new(cx + dx * rEnde, y, cz + dz * rEnde)
	local ergebnis = {
		a = a,
		b = b,
		dx = dx,
		dz = dz,
		ende = CFrame.lookAt(b, b + Vector3.new(dx, 0, dz)),
	}
	stegCache[id] = ergebnis
	return ergebnis
end

----------------------------------------------------------------------
-- Haltestellen
----------------------------------------------------------------------

-- liege   = CFrame des Boots am Liegeplatz (Wasserlinie, Mitte; LookVector = Bug zum Steg)
-- ausstieg = hier stehen die Fahrgäste nach der Ankunft (Mitte der Figur), blick = Blickrichtung
-- glocke  = Fuß der Bootsglocke ("Boot rufen")
-- aussen  = Zwischenpunkte auf dem Weg hinaus aufs Meer (in Fahrtrichtung vom Liegeplatz weg)
local HALTE: { { [string]: any } } = {}
local HALTE_NACH_ID: { [string]: { [string]: any } } = {}

local function neueHalte(h)
	table.insert(HALTE, h)
	HALTE_NACH_ID[h.id] = h
end

do
	-- Stadthafen: am Westende des Querstegs bei z 300 (Steg x -32 .. -8, z 295 .. 305), Bug nach Osten
	local y = Inselboot.HAFEN_STEG_Y
	local bugX = -32.8
	local mitte = Vector3.new(bugX - Inselboot.LAENGE / 2, 0, 300)
	neueHalte({
		id = "Hafen",
		name = "Hafen",
		symbol = "⚓",
		liege = CFrame.lookAt(mitte, mitte + Vector3.xAxis),
		ausstieg = Vector3.new(-26, y + 3, 300),
		blick = Vector3.xAxis,
		glocke = Vector3.new(-29.5, y, 296.2),
		aussen = { Vector3.new(-66, 0, 392) },
	})
end

local INSEL_SYMBOL = { Muschelinsel = "🐚", Palmeninsel = "🌴", Schatzinsel = "💎" }
for _, id in { "Palmeninsel", "Schatzinsel", "Muschelinsel" } do
	local s = Inselboot.steg(id)
	local insel = inselDaten(id)
	if s and insel then
		local raus = Vector3.new(s.dx, 0, s.dz)
		local mitte = Vector3.new(s.b.X, 0, s.b.Z) + raus * (6.8 + Inselboot.LAENGE / 2)
		local y = Inselboot.INSEL_STEG_Y
		neueHalte({
			id = id,
			name = insel.name,
			symbol = INSEL_SYMBOL[id] or "🏝️",
			liege = CFrame.lookAt(mitte, mitte - raus),
			ausstieg = (s.ende * Vector3.new(0, 0, -2.5)) + Vector3.new(0, 3, 0),
			blick = -raus,
			glocke = s.ende * Vector3.new(6.2, 0, -4.4),
			aussen = {},
		})
	end
end

Inselboot.Haltestellen = HALTE

function Inselboot.halte(id: string): { [string]: any }?
	return HALTE_NACH_ID[id]
end

----------------------------------------------------------------------
-- Routen
----------------------------------------------------------------------

-- Chaikin-Glättung (Anfang und Ende bleiben fest)
local function glaetten(punkte: { Vector3 }, runden: number): { Vector3 }
	local p = punkte
	for _ = 1, runden do
		local neu = { p[1] }
		for i = 1, #p - 1 do
			local a, b = p[i], p[i + 1]
			if i > 1 then
				table.insert(neu, a:Lerp(b, 0.25))
			end
			if i < #p - 1 then
				table.insert(neu, a:Lerp(b, 0.75))
			end
		end
		table.insert(neu, p[#p])
		p = neu
	end
	return p
end

-- In gleich lange Stücke teilen: Punkte und Weglänge bis zu jedem Punkt
local function abtasten(punkte: { Vector3 }): ({ Vector3 }, { number })
	local liste, laengen = { punkte[1] }, { 0 }
	local gesamt = 0
	for i = 1, #punkte - 1 do
		local a, b = punkte[i], punkte[i + 1]
		local d = (b - a).Magnitude
		local n = math.max(1, math.ceil(d / ABSTAND))
		for k = 1, n do
			local p = a:Lerp(b, k / n)
			gesamt += d / n
			table.insert(liste, p)
			table.insert(laengen, gesamt)
		end
	end
	return liste, laengen
end

-- Weglänge nach t Sekunden bei weichem Anfahren und Bremsen (Trapez-Profil). Liefert auch die Dauer.
local function profil(laenge: number, vmax: number, beschl: number): (number, (number) -> number)
	local dBeschl = vmax * vmax / (2 * beschl)
	if laenge <= 2 * dBeschl then
		local vSpitze = math.sqrt(laenge * beschl)
		local tHalb = vSpitze / beschl
		return 2 * tHalb,
			function(t)
				t = math.clamp(t, 0, 2 * tHalb)
				if t <= tHalb then
					return 0.5 * beschl * t * t
				end
				local r = 2 * tHalb - t
				return laenge - 0.5 * beschl * r * r
			end
	end
	local tBeschl = vmax / beschl
	local tGerade = (laenge - 2 * dBeschl) / vmax
	local dauer = 2 * tBeschl + tGerade
	return dauer,
		function(t)
			t = math.clamp(t, 0, dauer)
			if t <= tBeschl then
				return 0.5 * beschl * t * t
			elseif t <= tBeschl + tGerade then
				return dBeschl + (t - tBeschl) * vmax
			end
			local r = dauer - t
			return laenge - 0.5 * beschl * r * r
		end
end

local function winkelVon(v: Vector3): number
	return math.atan2(-v.X, -v.Z) -- CFrame.Angles(0, w, 0).LookVector = (-sin w, 0, -cos w)
end

local function winkelDiff(a: number, b: number): number
	local d = (b - a) % (2 * math.pi)
	if d > math.pi then
		d -= 2 * math.pi
	end
	return d
end

local function lage(p: Vector3, winkel: number): CFrame
	return CFrame.new(p.X, 0, p.Z) * CFrame.Angles(0, winkel, 0)
end

-- Punkt und Fahrtrichtung bei Weglänge s auf einer abgetasteten Linie
local function aufLinie(punkte: { Vector3 }, laengen: { number }, s: number): (Vector3, Vector3)
	local n = #punkte
	if s <= 0 then
		return punkte[1], (punkte[2] - punkte[1])
	end
	if s >= laengen[n] then
		return punkte[n], (punkte[n] - punkte[n - 1])
	end
	local lo, hi = 1, n
	while hi - lo > 1 do
		local mitte = (lo + hi) // 2
		if laengen[mitte] <= s then
			lo = mitte
		else
			hi = mitte
		end
	end
	local k = (s - laengen[lo]) / math.max(1e-6, laengen[hi] - laengen[lo])
	local p = punkte[lo]:Lerp(punkte[hi], k)
	-- Richtung etwas vor und hinter dem Punkt (ruhiger als nur das eine Stück)
	local von = math.max(1, lo - 2)
	local bis = math.min(n, hi + 2)
	return p, punkte[bis] - punkte[von]
end

local routenCache = {}

-- Route von einer Haltestelle zu einer anderen: { dauer, lage = function(t) -> CFrame, punkte }
function Inselboot.route(vonId: string, nachId: string): { [string]: any }?
	local schluessel = vonId .. ">" .. nachId
	if routenCache[schluessel] then
		return routenCache[schluessel]
	end
	local von, nach = HALTE_NACH_ID[vonId], HALTE_NACH_ID[nachId]
	if not von or not nach or von == nach then
		return nil
	end
	-- 1. zurücksetzen
	local start = von.liege.Position
	local bugVon = von.liege.LookVector
	local winkelStart = winkelVon(bugVon)
	local rueckEnde = start - bugVon * RUECKWAERTS
	local dauerRueck, wegRueck = profil(RUECKWAERTS, TEMPO_RUECK, BESCHL_RUECK)
	-- 3. Fahrt (zuerst die Linie, denn das Wenden richtet sich nach ihrem Anfang)
	local roh = { rueckEnde }
	for _, p in von.aussen do
		table.insert(roh, p)
	end
	for i = #nach.aussen, 1, -1 do
		table.insert(roh, nach.aussen[i])
	end
	local bugNach = nach.liege.LookVector
	local ziel = nach.liege.Position
	table.insert(roh, ziel - bugNach * ANFAHRT)
	table.insert(roh, ziel - bugNach * (ANFAHRT * 0.5))
	table.insert(roh, ziel)
	local punkte, laengen = abtasten(glaetten(roh, 4))
	local laenge = laengen[#laengen]
	local dauerFahrt, wegFahrt = profil(laenge, TEMPO, BESCHL)
	-- 2. wenden
	local _, richtungAnfang = aufLinie(punkte, laengen, 0)
	local winkelFahrt = winkelVon(richtungAnfang)
	local drehung = winkelDiff(winkelStart, winkelFahrt)
	local dauerWende = math.max(1, math.abs(drehung) / DREH)

	local t1 = dauerRueck
	local t2 = t1 + dauerWende
	local dauer = t2 + dauerFahrt
	local winkelEnde = winkelVon(bugNach)

	local route = {
		von = vonId,
		nach = nachId,
		dauer = dauer,
		punkte = punkte,
		laenge = laenge + RUECKWAERTS,
	}
	function route.lage(t: number): CFrame
		if t <= 0 then
			return von.liege
		end
		if t < t1 then
			return lage(start - bugVon * wegRueck(t), winkelStart)
		end
		if t < t2 then
			local k = (t - t1) / dauerWende
			k = k * k * (3 - 2 * k)
			return lage(rueckEnde, winkelStart + drehung * k)
		end
		if t >= dauer then
			return nach.liege
		end
		local s = wegFahrt(t - t2)
		local p, r = aufLinie(punkte, laengen, s)
		local w = if r.Magnitude > 1e-3 then winkelVon(r) else winkelEnde
		-- auf den letzten Studs genau auf die Richtung des Liegeplatzes
		local rest = laenge - s
		if rest < 6 then
			w = w + winkelDiff(w, winkelEnde) * (1 - rest / 6)
		end
		return lage(p, w)
	end
	routenCache[schluessel] = route
	return route
end

-- Wo ist das Boot jetzt? zustand = { ort, von, nach, abfahrt } (Attribute des Boot-Models), jetzt = Server-Zeit.
-- Liefert die Lage und ob das Boot gerade fährt.
function Inselboot.lageJetzt(
	ort: string?,
	von: string?,
	nach: string?,
	abfahrt: number?,
	jetzt: number
): (CFrame?, boolean)
	if type(abfahrt) == "number" and abfahrt > 0 and type(von) == "string" and type(nach) == "string" then
		local r = Inselboot.route(von, nach)
		if r then
			local t = jetzt - abfahrt
			return r.lage(t), t < r.dauer
		end
	end
	local h = if type(ort) == "string" then HALTE_NACH_ID[ort] else nil
	return if h then h.liege else nil, false
end

-- In welcher Insel-Nähe liegt (x, z)? Liefert den Eintrag aus Weltkarte.Inseln oder nil.
function Inselboot.inselAn(x: number, z: number, rand: number?): { [string]: any }?
	for _, insel in Weltkarte.Inseln do
		local dx, dz = x - insel.x, z - insel.z
		local r = insel.r + (rand or 0)
		if dx * dx + dz * dz < r * r then
			return insel
		end
	end
	return nil
end

return Inselboot
