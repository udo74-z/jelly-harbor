-- Lässt alle Glibbs wackeln (Spieler und Bewohner), nur als Optik auf dem eigenen Bildschirm.
--
-- Jeder Glibb wird als Ganzes bewegt (alle Gelee-Teile eines Charakter-Models zusammen):
-- 1. Nachschwingen: Jedes Gelee-Teil hängt an einer Feder und bleibt bei Bewegung etwas zurück.
--    Der obere Teil des Tropfens schwingt stärker als der untere (Attribut "Gewicht" am Weld),
--    Ärmchen und Augen wackeln leicht mit. Dazu ein leichtes "Atmen".
-- 2. Quetschen: Beim harten Landen wird der ganze Tropfen platt gedrückt und federt zurück
--    (um den Boden als Drehpunkt, damit die Teile zusammenbleiben). Im schnellen Fall streckt er
--    sich etwas. Beim Laufen kleine rhythmische Gang-Hüpfer.
-- 3. Watschelgang: beim Laufen leichtes seitliches Kippen im Schrittrhythmus.
-- 4. Gesicht: Blinzeln alle 2–6 Sekunden. Beim Umplumpsen (Attribut "Ragdoll" am Model) und im
--    schnellen Fall ein erschrockenes "O"-Mündchen, große Augen und hochgezogene Brauen.
-- Nur Glibbs bis MAX_ABSTAND Studs von der Kamera werden bewegt, davon höchstens MAX_FIGUREN
-- (die nächsten, die eigene Figur immer). Glibbs weiter als NAH_ABSTAND rechnen nur jedes zweite Bild.
--
-- Der Server (src/server/Glibb.luau) markiert die Teile mit Tags:
--   GlibbWeld (Weld, Attribute BasisC0 und Gewicht), GlibbMesh (SpecialMesh, Attribut BasisScale),
--   GlibbAuge, GlibbMund, GlibbBraue (SpecialMesh, Attribut Seite = -1/1).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Wackeln = {}

-- Abschnitt: Einstellungen ----------------------------------------------------------------------

local MAX_ABSTAND = 90 -- weiter entfernte Glibbs bleiben ruhig (Leistung)
local MAX_FIGUREN = 12 -- höchstens so viele Glibbs wackeln gleichzeitig (die nächsten zur Kamera)
local NAH_ABSTAND = 50 -- weiter entfernte Glibbs wackeln nur jedes zweite Bild
local HALTE_BONUS = 5 -- Studs: wer schon wackelt, zählt etwas näher (kein Hin- und Herspringen)

-- Federn für das Nachschwingen
local STEIFHEIT = 140
local DAEMPFUNG = 9
local NACHHAENGEN = 0.022 -- wie weit das Gelee pro Stud/s Geschwindigkeit hinterherhängt
local MAX_VERSATZ = 0.7 -- Studs, bei Gewicht 1
local ATMEN = 0.04 -- Studs, bei Gewicht 1

-- Platt-Quetschen
local QUETSCH_STEIFHEIT = 260
local QUETSCH_DAEMPFUNG = 11
local QUETSCH_BREITE = 0.35 -- so viel breiter bei voller Quetschung
local QUETSCH_HOEHE = 0.45 -- so viel flacher bei voller Quetschung
local LANDE_FALL = -25 -- Fallgeschwindigkeit, ab der ein plötzlicher Stopp als Landung zählt
local LANDE_STOSS = 13 -- wie kräftig der Tropfen bei der Landung zusammengedrückt wird

-- Laufen: Watscheln und Gang-Hüpfer
local GEHEN_AB = 1.5 -- Studs/s, ab hier zählt es als Laufen
local GEHEN_VOLL = 14 -- Studs/s, ab hier volle Stärke
local SCHRITT_LAENGE = 4.5 -- Studs für einen Doppelschritt (links + rechts)
local KIPP_WINKEL = math.rad(5) -- seitliches Kippen beim Watscheln
local GANG_HUEPFER = 0.07 -- Quetschung bei jedem Schritt

-- Gesicht
local SCHRECK_FALL = 45 -- Fallgeschwindigkeit (Studs/s), ab der der Glibb erschrickt
local SCHRECK_NACHLAUF = 0.6 -- Sekunden, die der Schreck danach noch anhält
local BLINZEL_MIN = 2
local BLINZEL_MAX = 6
local BLINZEL_DAUER = 0.15
local BRAUE_HOCH = 0.45 -- Anteil der Brauenbreite, um den die Brauen beim Schreck hochgehen
local BRAUE_DREH = math.rad(14) -- innere Enden gehen beim Schreck hoch
local MUND_O = Vector3.new(0.62, 2.3, 1) -- Mund beim Schreck: schmaler und höher = "O"
local AUGEN_GROSS = Vector3.new(1.08, 1.15, 1) -- Augen beim Schreck

local EINS = Vector3.new(1, 1, 1)
local NULL = Vector3.new(0, 0, 0)

-- Abschnitt: Glibbs und Teile erfassen ----------------------------------------------------------

type Eintrag = {
	teil: BasePart,
	weld: Weld?,
	mesh: SpecialMesh?,
	basisC0: CFrame,
	basisScale: Vector3,
	gewicht: number,
	art: string?, -- "Auge", "Mund", "Braue" oder nil
	seite: number,
	pos: Vector3, -- Feder: aktueller Versatz (im Raum des Haft-Teils)
	vel: Vector3,
	traeger: Eintrag?, -- Gelee-Teil, an dem dieses Teil hängt (nil = hängt an R15-Teil)
	tiefe: number,
	vererbt: Vector3, -- Skalierung, die an angehängte Teile weitergegeben wird (Blinzeln)
	figur: Figur,
}

type Figur = {
	model: Model,
	wurzel: BasePart?,
	humanoid: Humanoid?,
	suchZeit: number,
	eintraege: { Eintrag },
	sortiert: boolean,
	ruht: boolean,
	kaputt: boolean,
	quetsch: number,
	quetschV: number,
	letzteVy: number,
	gehen: number, -- 0..1, wie sehr der Glibb gerade läuft
	gangPhase: number,
	atemPhase: number,
	schreck: number, -- 0..1
	schreckBis: number,
	blinzelStart: number,
	blinzelNaechst: number,
	abstand: number, -- Entfernung zur Kamera in diesem Bild (zum Sortieren)
	offenDt: number, -- Zeit seit dem letzten Rechnen (bei "nur jedes zweite Bild")
	takt: number, -- 0 oder 1: in welchem Bild ein ferner Glibb rechnet
}

local figuren: { [Model]: Figur } = {}
local nachTeil: { [BasePart]: Eintrag } = {}
local nachWeld: { [Instance]: Eintrag } = {}
local nachMesh: { [Instance]: Eintrag } = {}
local taktZaehler = 0 -- verteilt ferne Glibbs abwechselnd auf gerade und ungerade Bilder

local function neueFigur(model: Model): Figur
	local jetzt = os.clock()
	taktZaehler = (taktZaehler + 1) % 2
	return {
		model = model,
		wurzel = nil,
		humanoid = nil,
		suchZeit = 0,
		eintraege = {},
		sortiert = false,
		ruht = true,
		kaputt = false,
		quetsch = 0,
		quetschV = 0,
		letzteVy = 0,
		gehen = 0,
		gangPhase = 0,
		atemPhase = math.random() * math.pi * 2,
		schreck = 0,
		schreckBis = 0,
		blinzelStart = -10,
		blinzelNaechst = jetzt + BLINZEL_MIN + math.random() * (BLINZEL_MAX - BLINZEL_MIN),
		abstand = 0,
		offenDt = 0,
		takt = taktZaehler,
	}
end

local function holeEintrag(teil: Instance?): Eintrag?
	if not teil or not teil:IsA("BasePart") then
		return nil
	end
	local vorhanden = nachTeil[teil]
	if vorhanden then
		return vorhanden
	end
	local model = teil:FindFirstAncestorWhichIsA("Model")
	if not model then
		return nil
	end
	local figur = figuren[model]
	if not figur then
		figur = neueFigur(model)
		figuren[model] = figur
	end
	local e: Eintrag = {
		teil = teil,
		weld = nil,
		mesh = nil,
		basisC0 = CFrame.new(),
		basisScale = EINS,
		gewicht = 0,
		art = nil,
		seite = 1,
		pos = NULL,
		vel = NULL,
		traeger = nil,
		tiefe = 0,
		vererbt = EINS,
		figur = figur,
	}
	nachTeil[teil] = e
	table.insert(figur.eintraege, e)
	figur.sortiert = false
	return e
end

local function entferneFigur(figur: Figur)
	for _, e in figur.eintraege do
		nachTeil[e.teil] = nil
		if e.weld then
			nachWeld[e.weld] = nil
		end
		if e.mesh then
			nachMesh[e.mesh] = nil
		end
	end
	table.clear(figur.eintraege)
	if figuren[figur.model] == figur then
		figuren[figur.model] = nil
	end
end

-- Eintrag ohne Weld und Mesh wird nicht mehr gebraucht
local function pruefeLeer(e: Eintrag)
	if e.weld or e.mesh then
		return
	end
	local figur = e.figur
	nachTeil[e.teil] = nil
	local i = table.find(figur.eintraege, e)
	if i then
		table.remove(figur.eintraege, i)
	end
	figur.sortiert = false
	if #figur.eintraege == 0 and figuren[figur.model] == figur then
		figuren[figur.model] = nil
	end
end

local function weldDazu(w: Instance)
	if not w:IsA("Weld") then
		return
	end
	local e = holeEintrag(w.Parent)
	if not e then
		return
	end
	e.weld = w
	local basis = w:GetAttribute("BasisC0")
	e.basisC0 = if typeof(basis) == "CFrame" then basis else w.C0
	local gewicht = w:GetAttribute("Gewicht")
	e.gewicht = if typeof(gewicht) == "number" then gewicht else 1
	nachWeld[w] = e
	e.figur.sortiert = false
end

local function weldWeg(w: Instance)
	local e = nachWeld[w]
	if not e then
		return
	end
	nachWeld[w] = nil
	if e.weld == w then
		e.weld = nil
	end
	pruefeLeer(e)
end

local function meshDazu(m: Instance)
	if not m:IsA("SpecialMesh") then
		return
	end
	local e = holeEintrag(m.Parent)
	if not e then
		return
	end
	e.mesh = m
	local basis = m:GetAttribute("BasisScale")
	e.basisScale = if typeof(basis) == "Vector3" then basis else m.Scale
	nachMesh[m] = e
end

local function meshWeg(m: Instance)
	local e = nachMesh[m]
	if not e then
		return
	end
	nachMesh[m] = nil
	if e.mesh == m then
		e.mesh = nil
	end
	pruefeLeer(e)
end

-- Gesichtsteile: merkt sich die Art (Auge, Mund, Braue) und die Seite
local function artDazu(art: string): (Instance) -> ()
	return function(m: Instance)
		if not m:IsA("SpecialMesh") then
			return
		end
		local e = holeEintrag(m.Parent)
		if not e then
			return
		end
		e.art = art
		local seite = m:GetAttribute("Seite")
		e.seite = if typeof(seite) == "number" then seite else 1
	end
end

-- Teile, die an anderen Gelee-Teilen hängen, nach ihren Trägern bewegen
local function sortiere(figur: Figur)
	local alleGefunden = true
	for _, e in figur.eintraege do
		local haft = if e.weld then e.weld.Part0 else nil
		if e.weld and not haft then
			alleGefunden = false -- Part0 ist noch nicht repliziert
		end
		local traeger = if haft then nachTeil[haft] else nil
		e.traeger = if traeger and traeger ~= e and traeger.figur == figur then traeger else nil
	end
	for _, e in figur.eintraege do
		local t, n = e.traeger, 0
		while t and n < 8 do
			n += 1
			t = t.traeger
		end
		e.tiefe = n
	end
	table.sort(figur.eintraege, function(a, b)
		return a.tiefe < b.tiefe
	end)
	figur.sortiert = alleGefunden
end

-- Alles in die Ruhelage (wenn der Glibb zu weit weg ist)
local function zuruecksetzen(figur: Figur)
	for _, e in figur.eintraege do
		if e.weld then
			e.weld.C0 = e.basisC0
		end
		if e.mesh then
			e.mesh.Scale = e.basisScale
		end
		e.pos = NULL
		e.vel = NULL
		e.vererbt = EINS
	end
	figur.quetsch = 0
	figur.quetschV = 0
	figur.letzteVy = 0 -- sonst zählt das Wiederauftauchen nach einem Fall als Landung
	figur.schreck = 0
	figur.gehen = 0
end

-- Abschnitt: Bewegung eines Glibbs --------------------------------------------------------------

local function bewege(figur: Figur, wurzel: BasePart, dt: number, zeit: number)
	local wurzelCF = wurzel.CFrame
	local v = wurzel.AssemblyLinearVelocity
	local ragdoll = figur.model:GetAttribute("Ragdoll") == true

	-- Plötzlicher Stopp nach schnellem Fall = Landung: platt quetschen
	if figur.letzteVy < LANDE_FALL and v.Y > figur.letzteVy + 20 then
		figur.quetschV += math.clamp(-figur.letzteVy / 80, 0.3, 1.2) * LANDE_STOSS
	end
	figur.letzteVy = v.Y

	-- Laufen erkennen (waagerechtes Tempo, ungefähr am Boden)
	local tempo = Vector3.new(v.X, 0, v.Z).Magnitude
	local amBoden = not ragdoll and math.abs(v.Y) < 4
	local gehZiel = if amBoden then math.clamp((tempo - GEHEN_AB) / (GEHEN_VOLL - GEHEN_AB), 0, 1) else 0
	figur.gehen += (gehZiel - figur.gehen) * math.min(1, dt * 8)
	figur.gangPhase = (figur.gangPhase + dt * math.min(tempo, 40) / SCHRITT_LAENGE * 2 * math.pi) % (2 * math.pi)
	figur.atemPhase = (figur.atemPhase + dt * 2.2) % (2 * math.pi)

	-- Quetsch-Feder: Ruhe 0, im Fall gestreckt, beim Laufen kleine Hüpfer (zweimal pro Doppelschritt)
	local ruhe = 0
	if not ragdoll then
		local huepfer = 0.5 - 0.5 * math.cos(2 * figur.gangPhase)
		ruhe = math.clamp(v.Y / 200, -0.2, 0) + figur.gehen * GANG_HUEPFER * huepfer
	end
	local kraft = (ruhe - figur.quetsch) * QUETSCH_STEIFHEIT - figur.quetschV * QUETSCH_DAEMPFUNG
	figur.quetschV += kraft * dt
	figur.quetsch = math.clamp(figur.quetsch + figur.quetschV * dt, -0.5, 0.8)
	local s = figur.quetsch
	local S = Vector3.new(1 + QUETSCH_BREITE * s, 1 - QUETSCH_HOEHE * s, 1 + QUETSCH_BREITE * s)

	-- Watscheln: seitliches Kippen um den Boden unter der Figur
	local kippCF = CFrame.Angles(0, 0, figur.gehen * KIPP_WINKEL * math.sin(figur.gangPhase))

	-- Schreck: beim Umplumpsen und im schnellen Fall, danach zurück zum Lächeln
	if ragdoll or v.Y < -SCHRECK_FALL then
		figur.schreckBis = zeit + SCHRECK_NACHLAUF
	end
	local schreckZiel = if zeit < figur.schreckBis then 1 else 0
	figur.schreck += (schreckZiel - figur.schreck) * math.min(1, dt * 12)
	local schreck = figur.schreck

	-- Blinzeln: Augen kurz flach
	if zeit >= figur.blinzelNaechst then
		figur.blinzelStart = zeit
		figur.blinzelNaechst = zeit + BLINZEL_MIN + math.random() * (BLINZEL_MAX - BLINZEL_MIN)
	end
	local b = (zeit - figur.blinzelStart) / BLINZEL_DAUER
	local lid = if b >= 0 and b < 1 then 1 - 0.88 * math.sin(math.pi * b) else 1
	local augenFaktor = EINS:Lerp(AUGEN_GROSS, schreck) * Vector3.new(1, lid, 1)
	local mundFaktor = EINS:Lerp(MUND_O, schreck)

	-- Drehpunkt fürs Quetschen und Kippen: Boden unter dem HumanoidRootPart
	local humanoid = figur.humanoid
	local huefte = if humanoid and humanoid.Parent then humanoid.HipHeight else 2
	local drehpunkt = Vector3.new(0, -(huefte + wurzel.Size.Y / 2), 0)

	for _, e in figur.eintraege do
		local teil = e.teil
		if not teil.Parent then
			continue
		end
		local traeger = e.traeger
		local erbe = if traeger then traeger.vererbt else EINS
		if e.art == "Auge" then
			erbe = erbe * augenFaktor
		end
		e.vererbt = erbe

		local mesh = e.mesh
		if mesh then
			local faktor = S * erbe
			if e.art == "Mund" then
				faktor = faktor * mundFaktor
			end
			mesh.Scale = e.basisScale * faktor
		end

		local weld = e.weld
		local haft = if weld then weld.Part0 else nil
		if not (weld and haft) then
			continue
		end
		local basis = e.basisC0
		local pos: Vector3
		local dreh: CFrame
		if traeger then
			-- Hängt an einem Gelee-Teil: Versatz mitquetschen (und mitblinzeln)
			pos = basis.Position * (S * traeger.vererbt)
			dreh = basis.Rotation
			if e.art == "Braue" and schreck > 0.001 then
				pos += Vector3.new(0, BRAUE_HOCH * e.basisScale.X * schreck, 0)
				dreh = dreh * CFrame.Angles(0, 0, -e.seite * BRAUE_DREH * schreck)
			end
		else
			-- Hängt an einem R15-Teil: um den Boden quetschen und kippen (im Raum der Wurzel)
			local h = wurzelCF:ToObjectSpace(haft.CFrame)
			local p = h * basis.Position
			local rel = kippCF * ((p - drehpunkt) * S)
			pos = h:PointToObjectSpace(drehpunkt + rel)
			local hr = h.Rotation
			dreh = hr:Inverse() * kippCF * hr * basis.Rotation
		end

		-- Nachschwingen (Feder im Raum des Haft-Teils)
		local gewicht = e.gewicht
		if gewicht > 0 then
			local ziel = haft.CFrame:VectorToObjectSpace(-haft.AssemblyLinearVelocity) * (NACHHAENGEN * gewicht)
			local grenze = MAX_VERSATZ * math.min(1, gewicht)
			if ziel.Magnitude > grenze then
				ziel = ziel.Unit * grenze
			end
			local federKraft = (ziel - e.pos) * STEIFHEIT - e.vel * DAEMPFUNG
			e.vel += federKraft * dt
			e.pos += e.vel * dt
			-- Atmen: obere (schwerere) Teile etwas später, wie eine Welle nach oben
			local atmen = math.sin(figur.atemPhase - gewicht * 0.8) * ATMEN * gewicht
			pos += e.pos + Vector3.new(0, atmen, 0)
		end

		weld.C0 = CFrame.new(pos) * dreh
	end
end

-- Abschnitt: Jedes Frame ------------------------------------------------------------------------

-- Glibb in die Ruhelage bringen (nur einmal, danach bleibt er ruhig)
local function beruhige(figur: Figur)
	if not figur.ruht then
		zuruecksetzen(figur)
		figur.ruht = true
	end
	figur.offenDt = 0
end

local kandidaten: { Figur } = {} -- Glibbs in Reichweite, wird jedes Bild wiederverwendet
local bildNr = 0

local function naeherZuerst(a: Figur, b: Figur): boolean
	return a.abstand < b.abstand
end

local function schritt(dt: number)
	dt = math.min(dt, 1 / 30)
	local zeit = os.clock()
	local kamera = workspace.CurrentCamera
	if not kamera then
		return
	end
	local kameraPos = kamera.CFrame.Position
	bildNr += 1
	local spieler = Players.LocalPlayer
	local eigene = if spieler then spieler.Character else nil

	-- 1. Glibbs in Reichweite sammeln
	table.clear(kandidaten)
	for model, figur in figuren do
		if not model.Parent then
			entferneFigur(figur)
			continue
		end
		if figur.kaputt then
			continue
		end

		-- Wurzel und Humanoid suchen (höchstens zweimal pro Sekunde)
		local wurzel = figur.wurzel
		if not wurzel or wurzel.Parent ~= model then
			wurzel = nil
			if zeit >= figur.suchZeit then
				figur.suchZeit = zeit + 0.5
				local w = model:FindFirstChild("HumanoidRootPart")
				figur.wurzel = if w and w:IsA("BasePart") then w else nil
				figur.humanoid = model:FindFirstChildOfClass("Humanoid")
				wurzel = figur.wurzel
			end
			if not wurzel then
				continue
			end
		end

		local abstand = (wurzel.Position - kameraPos).Magnitude
		if eigene and model == eigene then
			abstand = -1 -- die eigene Figur wackelt immer, auch bei weit herausgezoomter Kamera
		elseif not (abstand <= MAX_ABSTAND) then -- so fällt auch ein ungültiger Wert (NaN) heraus
			beruhige(figur)
			continue
		end
		-- Wer schon wackelt, zählt beim Sortieren etwas näher
		figur.abstand = if figur.ruht then abstand else abstand - HALTE_BONUS
		table.insert(kandidaten, figur)
	end

	-- 2. Nur die nächsten MAX_FIGUREN bewegen, alle anderen in Ruhe
	table.sort(kandidaten, naeherZuerst)
	for i, figur in kandidaten do
		if i > MAX_FIGUREN then
			beruhige(figur)
			continue
		end
		figur.ruht = false

		-- Ferne Glibbs rechnen nur jedes zweite Bild, dann mit der Zeit beider Bilder
		figur.offenDt += dt
		local fern = figur.abstand > NAH_ABSTAND
		if fern and (bildNr + figur.takt) % 2 ~= 0 then
			continue
		end
		local schrittDt = math.min(figur.offenDt, 2 / 30)
		figur.offenDt = 0

		if not figur.sortiert then
			sortiere(figur)
		end
		local ok, fehler = pcall(bewege, figur, figur.wurzel :: BasePart, schrittDt, zeit)
		if not ok then
			-- Nur einmal melden und diesen Glibb danach in Ruhe lassen
			figur.kaputt = true
			warn("[Wackeln] Fehler bei " .. figur.model.Name .. ": " .. tostring(fehler))
		end
	end
	table.clear(kandidaten) -- keine Verweise auf alte Figuren festhalten
end

-- Abschnitt: Start ------------------------------------------------------------------------------

local function beobachteTag(tag: string, dazu: (Instance) -> (), weg: ((Instance) -> ())?)
	CollectionService:GetInstanceAddedSignal(tag):Connect(dazu)
	if weg then
		CollectionService:GetInstanceRemovedSignal(tag):Connect(weg)
	end
	for _, inst in CollectionService:GetTagged(tag) do
		dazu(inst)
	end
end

function Wackeln.start()
	beobachteTag("GlibbWeld", weldDazu, weldWeg)
	beobachteTag("GlibbMesh", meshDazu, meshWeg)
	beobachteTag("GlibbAuge", artDazu("Auge"))
	beobachteTag("GlibbMund", artDazu("Mund"))
	beobachteTag("GlibbBraue", artDazu("Braue"))
	RunService.RenderStepped:Connect(schritt)
end

return Wackeln
