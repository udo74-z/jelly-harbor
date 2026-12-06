-- Bergwerk auf dem Client: Hacken-Schwung, Funken, Adern, Lore-Fahrt (Bergbau.luau)
--
-- Der Server (BergbauJob.luau) bewegt hier nichts. Er setzt nur Attribute:
--   Ader-Modell (Tag ErzAder): Zustand ("Bereit", "Reserviert", "Leer", "Waechst"), Schlaege, LetzterHauer
--     (UserId), Art ("Kupfer", "Eisen", "Gold", "Kristall"), Stufe (1..3), Basis, Normale
--   Lore (Tag ErzLore): FahrtStart (Serverzeit oder nil), FahrtDauer, Fuellung
--   Figur: ErzHacke (true mit Spitzhacke). Spieler: ErzImBauch (Zahl der Erzbrocken im Bauch)
-- Dieses Modul spielt daraus auf jedem Bildschirm ab, was man sieht und hört:
--   * Schlaege steigt: der Hauer holt mit dem Arm aus und schlägt zu. Dabei dreht sich die Hacke im
--     Handgelenk in die Hieb-Lage (nur HackeWeld.C0, lokal). Beim Treffer sprühen Funken an der vorderen
--     Spitze, die Ader wackelt und man hört ErzSchlag.
--   * Zustand wird "Leer": ein Erzbrocken springt im Bogen zum Bauch des Hauers, grauer Staub
--   * Stufe steigt (Nachwachsen): die Erzbrocken ploppen auf; Zustand wird "Bereit": kleiner Glitzer
--   * FahrtStart: die Lore rollt aus dem Mundloch zum Erzbunker, kippt aus und rollt zurück (LoreRumpel)
--   * "Erz abladen" ist nur erreichbar, solange Erz im Bauch ist (Spieler-Attribut ErzImBauch)
-- Alles hier ist nur Optik auf dem eigenen Bildschirm. Es baut keine Oberfläche und belegt keine Taste.
-- Alle eigenen Teile liegen im Ordner workspace.BergbauEffekte und kollidieren mit nichts.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Klaenge = require(script.Parent.Klaenge)

local Bergbau = {}

---------------------------------------------------------------- Einstellungen

local TAG_ADER = "ErzAder"
local TAG_LORE = "ErzLore"
local TAG_ANNAHME = "ErzAnnahme"
local PROMPT_HAUEN = "ErzHauenPrompt"
local PROMPT_ABLADEN = "ErzAbladenPrompt"
local ABLADEN_WEITE = 10 -- so weit reicht "Erz abladen", solange Erz im Bauch ist (wie der Server)

-- Arm-Schwung: ausholen bis ARM_HOCH (Hacke über dem Kopf), zuschlagen bis ARM_SCHLAG (Arm fast
-- waagerecht, die Spitze trifft vorn die Ader). Positiver Winkel = Arm nach vorn und oben.
local ARM_HOCH = math.rad(130)
local ARM_SCHLAG = math.rad(10)
local SCHWUNG_DAUER = 0.32 -- Sekunden für einen Schwung
local HIEB_SPERRE = 0.3 -- der eigene Glibb schwingt höchstens so oft (mit besserem Werkzeug; sonst seltener)
local TREFFER = 0.7 -- in diesem Moment des Schwungs (Anteil 0..1) trifft die Spitze die Ader

-- Handgelenk: Kopien aus BergbauJob.luau (Ruhe-Griff) und spec-bergbau 4.3 (Hieb-Griff), relativ zum
-- Fäustling. Im Hieb-Griff zeigt die vordere Spitze beim Schlag nach unten zur Ader.
local HACKE_DREHUNG =
	CFrame.fromMatrix(Vector3.zero, Vector3.new(-0.307, -0.931, -0.198), Vector3.new(0.670, -0.063, -0.740))
local HACKE_HIEB =
	CFrame.fromMatrix(Vector3.zero, Vector3.new(0.360, -0.723, -0.589), Vector3.new(0.022, 0.638, -0.770))
local HACKE_STIEL = CFrame.new(0, 1.3, 0) -- die Faust sitzt 0,5 über dem Stielende
local HACKE_DREHEN = 0.1 -- Sekunden: so schnell dreht die Hacke in die Hieb-Lage (während des Ausholens)
local HACKE_HALTEN = 0.1 -- so lange bleibt sie nach dem Schwung in der Hieb-Lage
local HACKE_ZURUECK = 0.25 -- so lange dreht sie danach zurück

local NAEHE_HIEB = 80 -- Studs: weiter weg keine Effekte und kein Schwung an den Adern
local NAEHE_KLANG_HIEB = 40 -- Studs: fremde Schläge nur so weit hören
local KLANG_PAUSE = 0.25 -- je Ader höchstens alle so viele Sekunden ein ErzSchlag
local EIGEN_VORRANG = 0.6 -- so lange nach einem eigenen Schlag hört man fremde Schläge nicht
local NAEHE_LORE = 60 -- Studs: weiter weg kein Rumpeln der Lore

local WACKEL_DAUER = 0.25 -- so lange wackelt die Ader nach einem Treffer
local PLOPP_DAUER = 0.2 -- so lange ploppen nachwachsende Erzbrocken auf
local SPRUNG_DAUER = 0.45 -- so lange fliegt der Erzbrocken zum Bauch
local MAX_EFFEKTE = 60 -- höchstens so viele Funken, Splitter und Kugeln gleichzeitig (älteste gehen zuerst)

-- Lore-Fahrt (Lagen in der Welt, wie in Zonen/Bergwerk.luau gebaut)
local LORE_HINAUS_Z = -689.6 -- so weit rollt die Lore hinaus (vor den Prellbock)
local LORE_ACHSE_VORN = 1.5 -- die vordere Radachse liegt so weit vor der Lore-Mitte (Fahrtrichtung +Z)
local LORE_SINKEN_VON = -706 -- zwischen diesen z sinkt die Lore von den Bohlen (12,25) auf den Hof (12,0)
local LORE_SINKEN_BIS = -702
local LORE_SINKEN = 0.25
local LORE_KIPPEN = math.rad(35) -- so weit kippt sie nach vorn zum Erzbunker
local LORE_ACHSE_Y = 13.4 -- Radmitte in Ruhe (falls die Lore keine Räder hat)
local LORE_TOLERANZ = 0.05 -- so tief darf die eigene Figur in die ruhende Lore ragen (Anlehnen zählt nicht)
local BUNKER = Vector3.new(0, 14.4, -683) -- hier landen die ausgekippten Brocken (Erzbunker)
-- Anteile der Fahrtdauer: hinaus bis 0,375, kippen bis 0,55 (dann ist das Erz draußen), zurückkippen bis
-- 0,625, zurückrollen bis 1
local FAHRT_HINAUS, FAHRT_KIPPEN, FAHRT_ZURUECK = 0.375, 0.55, 0.625

local SORTE_FARBE = {
	Kupfer = Color3.fromRGB(255, 150, 90),
	Eisen = Color3.fromRGB(196, 208, 232),
	Gold = Color3.fromRGB(255, 214, 70),
	Kristall = Color3.fromRGB(255, 140, 214),
}
local FARBE_SPLITTER = Color3.fromRGB(104, 80, 76)
local FARBE_STAUB = Color3.fromRGB(176, 166, 156)

---------------------------------------------------------------- Kleine Helfer

local spieler = Players.LocalPlayer

-- So oft schwingt der eigene Glibb höchstens: die Pause des eigenen Werkzeugs (Config.Werkzeuge.Hacke, Stufe im
-- Spieler-Attribut Werkzeug_Hacke), mindestens HIEB_SPERRE. Schnellere Hiebe zählt der Server ohnehin nicht.
local function hiebSperre(): number
	local w = (Config :: any).Werkzeuge
	local liste = if type(w) == "table" then w.Hacke else nil
	if type(liste) ~= "table" then
		return HIEB_SPERRE
	end
	local stufe = spieler:GetAttribute("Werkzeug_Hacke")
	local eintrag = liste[(if type(stufe) == "number" then math.floor(stufe) else 0) + 1] or liste[1]
	local pause = if type(eintrag) == "table" then eintrag.pause else nil
	return if type(pause) == "number" and pause == pause then math.max(HIEB_SPERRE, pause) else HIEB_SPERRE
end
local effektOrdner: Folder? = nil

-- Ordner für alle lokalen Effekt-Teile (workspace.BergbauEffekte)
local function ordner(): Folder
	local f = effektOrdner
	if f and f.Parent then
		return f
	end
	local neu = Instance.new("Folder")
	neu.Name = "BergbauEffekte"
	neu.Parent = Workspace
	effektOrdner = neu
	return neu
end

local function zahl(x: any, standard: number): number
	return if type(x) == "number" and x == x and math.abs(x) ~= math.huge then x else standard
end

-- Config.Erz bei jedem Gebrauch lesen (die Sim kürzt Zeiten zur Laufzeit)
local function erzWert(name: string, standard: number): number
	local e = (Config :: any).Erz
	return zahl(if type(e) == "table" then e[name] else nil, standard)
end

-- Schläge bis die Ader leer ist: setzt der Server beim Reservieren ans Modell (hängt von der Hacke ab)
local function schlaegeNoetig(m: Instance): number
	return math.max(1, math.floor(zahl(m:GetAttribute("SchlaegeNoetig"), 4)))
end

local function serverZeit(): number
	local ok, t = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return if ok and type(t) == "number" then t else os.clock()
end

-- weich an und aus (0..1 → 0..1)
local function glatt(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

local function wurzelVon(figur: Model?): BasePart?
	local w = figur and figur:FindFirstChild("HumanoidRootPart")
	return if w and w:IsA("BasePart") then w else nil
end

local function eigeneWurzel(): BasePart?
	return wurzelVon(spieler.Character)
end

-- Abstand von der eigenen Figur (ohne Figur: von der Kamera)
local function naehe(pos: Vector3): number
	local w = eigeneWurzel()
	if w then
		return (pos - w.Position).Magnitude
	end
	local kamera = Workspace.CurrentCamera
	return if kamera then (pos - kamera.CFrame.Position).Magnitude else math.huge
end

local function spielerMitId(id: any): Player?
	if type(id) ~= "number" or id == 0 then
		return nil
	end
	return Players:GetPlayerByUserId(id)
end

local function setzeSicher(objekt: Instance, eigenschaft: string, wert: any)
	pcall(function()
		(objekt :: any)[eigenschaft] = wert
	end)
end

local function gleich(a: CFrame, b: CFrame): boolean
	return (a.Position - b.Position).Magnitude < 1e-4
		and (a.LookVector - b.LookVector).Magnitude < 1e-4
		and (a.UpVector - b.UpVector).Magnitude < 1e-4
end

local function farbeVon(art: any): Color3
	return SORTE_FARBE[art] or SORTE_FARBE.Kupfer
end

-- Bildrate: unter 30 Bildern pro Sekunde gibt es nur die halbe Menge an Effekten
local bildDauer = 1 / 60
local function menge(n: number): number
	return if bildDauer > 1 / 30 then math.max(1, n // 2) else n
end

---------------------------------------------------------------- Effekt-Teile (Funken, Splitter, Staub, Brocken)

type Effekt = {
	teil: BasePart,
	start: number,
	dauer: number,
	von: Vector3,
	tempo: Vector3,
	schwer: number, -- Schwerkraft (Studs/s²)
	groesse: Vector3,
	schrumpfen: boolean,
	ziel: Vector3?, -- gesetzt: fliegt im Bogen dorthin (statt mit tempo)
	zielTeil: BasePart?, -- gesetzt: das Ziel wandert mit diesem Teil mit (Bauch des Hauers)
	bogen: number, -- Scheitelhöhe des Bogens
}
local effekte: { Effekt } = {}

local starteSchleife: () -> () -- weiter unten (eine RenderStepped-Verbindung für alles)

local function neuesEffektTeil(keil: boolean, form: Enum.PartType, groesse: Vector3, farbe: Color3): BasePart
	local p: BasePart
	if keil then
		p = Instance.new("WedgePart")
	else
		local teil = Instance.new("Part")
		teil.Shape = form
		p = teil
	end
	p.Name = "BergbauEffekt"
	p.Size = groesse
	p.Color = farbe
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	return p
end

-- Ein Effekt-Teil anlegen. Sind schon MAX_EFFEKTE unterwegs, verschwindet zuerst das älteste.
local function effekt(e: {
	keil: boolean?,
	form: Enum.PartType?,
	groesse: Vector3,
	farbe: Color3,
	neon: boolean?,
	pos: Vector3,
	tempo: Vector3?,
	dauer: number,
	schwer: number?,
	schrumpfen: boolean?,
	ziel: Vector3?,
	zielTeil: BasePart?,
	bogen: number?,
})
	while #effekte >= MAX_EFFEKTE do
		local alt = table.remove(effekte, 1)
		if alt then
			alt.teil:Destroy()
		end
	end
	local p = neuesEffektTeil(e.keil == true, e.form or Enum.PartType.Ball, e.groesse, e.farbe)
	if e.neon then
		p.Material = Enum.Material.Neon
	end
	p.CFrame = CFrame.new(e.pos) * CFrame.Angles(math.random() * 3, math.random() * 3, 0)
	p.Parent = ordner()
	Debris:AddItem(p, e.dauer + 2) -- Sicherheitsnetz, falls die Schleife einmal nicht weiterläuft
	table.insert(effekte, {
		teil = p,
		start = os.clock(),
		dauer = e.dauer,
		von = e.pos,
		tempo = e.tempo or Vector3.zero,
		schwer = e.schwer or 0,
		groesse = e.groesse,
		schrumpfen = e.schrumpfen == true,
		ziel = e.ziel,
		zielTeil = e.zielTeil,
		bogen = e.bogen or 0,
	})
	starteSchleife()
end

-- Richtung in einem Kegel um die Achse (Öffnung etwa 50°)
local function kegel(achse: Vector3): Vector3
	local quer = achse:Cross(Vector3.yAxis)
	if quer.Magnitude < 1e-3 then
		quer = Vector3.xAxis
	end
	quer = quer.Unit
	local hoch = quer:Cross(achse).Unit
	local w = math.random() * math.pi * 2
	local r = math.random() * 0.9
	return (achse + quer * (math.cos(w) * r) + hoch * (math.sin(w) * r)).Unit
end

-- Funken in der Erzfarbe und Steinsplitter am Treffpunkt, fliegen von der Wand weg und fallen
local function funken(pos: Vector3, normale: Vector3, farbe: Color3)
	for _ = 1, menge(6) do
		local tempo = kegel(normale) * (8 + math.random() * 6) + Vector3.new(0, 6, 0)
		local d = Vector3.new(0.15, 0.15, 0.15)
		effekt({ groesse = d, farbe = farbe, neon = true, pos = pos, tempo = tempo, dauer = 0.4, schwer = 60 })
	end
	for _ = 1, menge(3) do
		local tempo = kegel(normale) * (5 + math.random() * 4) + Vector3.new(0, 5, 0)
		local d = Vector3.new(0.25, 0.2, 0.25)
		effekt({ keil = true, groesse = d, farbe = FARBE_SPLITTER, pos = pos, tempo = tempo, dauer = 0.4, schwer = 60 })
	end
end

-- Grauer Staub: Kugeln, die langsam aufsteigen und schrumpfen
local function staub(pos: Vector3, anzahl: number)
	for i = 1, menge(anzahl) do
		local w = (i / anzahl) * math.pi * 2 + math.random() * 0.6
		local tempo = Vector3.new(math.cos(w) * 2, 1.5 + math.random(), math.sin(w) * 2)
		local d = 0.7 + math.random() * 0.4
		effekt({
			groesse = Vector3.new(d, d, d),
			farbe = FARBE_STAUB,
			pos = pos,
			tempo = tempo,
			dauer = 0.6,
			schrumpfen = true,
		})
	end
end

-- Glitzer an einer nachgewachsenen Ader: drei leuchtende Kugeln, die auseinanderfliegen
local function glitzer(pos: Vector3, farbe: Color3)
	for i = 1, 3 do
		local w = (i / 3) * math.pi * 2 + math.random() * 0.5
		local tempo = Vector3.new(math.cos(w) * 1.6, 1.2 + math.random() * 0.8, math.sin(w) * 1.6)
		local d = Vector3.new(0.25, 0.25, 0.25)
		effekt({ groesse = d, farbe = farbe, neon = true, pos = pos, tempo = tempo, dauer = 0.5, schrumpfen = true })
	end
end

-- Ein Bild weiter: gibt die neue Lage zurück (nil = fertig, Teil ist weg)
local function effektSchritt(e: Effekt, jetzt: number): CFrame?
	local t = jetzt - e.start
	if t >= e.dauer or not e.teil.Parent then
		e.teil:Destroy()
		return nil
	end
	local u = t / e.dauer
	local pos: Vector3
	local ziel = e.ziel
	if ziel then
		local zt = e.zielTeil
		if zt and zt.Parent then
			ziel = zt.Position
			e.ziel = ziel
		end
		pos = e.von:Lerp(ziel :: Vector3, u) + Vector3.new(0, e.bogen * 4 * u * (1 - u), 0)
	else
		pos = e.von + e.tempo * t - Vector3.new(0, 0.5 * e.schwer * t * t, 0)
		e.teil.Transparency = u * u -- verblasst gegen Ende schneller
	end
	if e.schrumpfen then
		e.teil.Size = e.groesse * math.max(0.05, 1 - u)
	end
	return CFrame.new(pos) * e.teil.CFrame.Rotation
end

---------------------------------------------------------------- Arm-Schwung (RightShoulder) und Handgelenk
-- Der Animator schreibt Motor6D.Transform jedes Bild neu (Laufen, Stehen). PreSimulation läuft danach,
-- darum drehen wir dort den Arm zusätzlich. Schreibt der Animator nichts (der Wert ist noch unserer
-- vom letzten Bild), rechnen wir von der gemerkten Lage vor dem Schwung, damit sich nichts aufsummiert.
-- Gleichzeitig dreht sich die Hacke in der Faust: nur HackeWeld.C0 wird lokal überblendet, nie ein CFrame
-- eines Teils an der Figur (der Server setzt C0 nur in der Ruhe-Lage).

type Schwung = {
	motor: Motor6D,
	figur: Model,
	start: number,
	basis: CFrame, -- Transform ohne unseren Schwung
	geschrieben: CFrame?, -- was wir zuletzt geschrieben haben
	treffer: { () -> () }, -- läuft, sobald der Schwung den Treffpunkt erreicht (Funken, Klang, Wackeln)
}
local schwuenge: { [Model]: Schwung } = {}

type HackeDreh = { weld: Weld, hand: BasePart, ruhe: CFrame, geschrieben: CFrame?, start: number }
local hackeDrehungen: { [Model]: HackeDreh } = {}

local schwungVerbindung: RBXScriptConnection? = nil
local letzterEigenerSchwung = -math.huge

-- Armwinkel zum Fortschritt u (0..1): ausholen bis 0,45, zuschlagen bis 0,7, zurück bis 1.
-- CFrame.Angles(w, 0, 0) dreht den hängenden Arm nach vorne und oben (-Z ist vorne).
local function armWinkel(u: number): number
	if u < 0.45 then
		return ARM_HOCH * (u / 0.45)
	elseif u < TREFFER then
		return ARM_HOCH + (ARM_SCHLAG - ARM_HOCH) * ((u - 0.45) / (TREFFER - 0.45))
	end
	return ARM_SCHLAG * (1 - (u - TREFFER) / (1 - TREFFER))
end

-- Hacke in der Faust: a = 0 Ruhe-Griff (vom Server), a = 1 Hieb-Griff
local function hackeC0(ruhe: CFrame, a: number): CFrame
	return ruhe * (HACKE_DREHUNG * HACKE_STIEL):Inverse() * HACKE_DREHUNG:Lerp(HACKE_HIEB, a) * HACKE_STIEL
end

-- Wie weit die Hacke gedreht ist (t = Sekunden seit dem Schwung-Beginn): erst hin, halten, dann zurück
local function hackeWert(t: number): number
	if t < HACKE_DREHEN then
		return t / HACKE_DREHEN
	end
	t -= SCHWUNG_DAUER + HACKE_HALTEN
	if t <= 0 then
		return 1
	end
	return math.max(0, 1 - t / HACKE_ZURUECK)
end

-- Die Weld der Spitzhacke, wenn sie in der rechten Hand hängt (auf dem Rücken: nichts drehen)
local function hackeWeldVon(figur: Model): (Weld?, BasePart?)
	local hacke = figur:FindFirstChild("Spitzhacke")
	local stiel = hacke and hacke:FindFirstChild("Stiel")
	local w = stiel and stiel:FindFirstChild("HackeWeld")
	local hand = figur:FindFirstChild("RightHand")
	if w and w:IsA("Weld") and hand and hand:IsA("BasePart") and w.Part0 == hand then
		return w, hand
	end
	return nil, nil
end

-- Wo die vordere Spitze der Hacke gerade ist (äußerste Kante des Keils), nil ohne Hacke
local function spitzeVon(figur: Model?): Vector3?
	local hacke = figur and figur:FindFirstChild("Spitzhacke")
	local spitze = hacke and hacke:FindFirstChild("SpitzeVorn")
	if spitze and spitze:IsA("BasePart") then
		return spitze.Position + spitze.CFrame.LookVector * (spitze.Size.Z / 2)
	end
	return nil
end

local function hackeEnde(figur: Model, d: HackeDreh)
	local g = d.geschrieben
	if g and d.weld.Parent and gleich(d.weld.C0, g) then
		d.weld.C0 = d.ruhe -- Server-Lage wiederherstellen (nur wenn der Server nichts Neues gesetzt hat)
	end
	hackeDrehungen[figur] = nil
end

local function hackeSchritt(jetzt: number)
	for figur, d in hackeDrehungen do
		local w = d.weld
		local ist = w.C0
		-- Hat der Server umgehängt (neue Figur, Rücken) oder ist die Hacke weg: nicht mehr anfassen
		local fremd = not (gleich(ist, d.ruhe) or (d.geschrieben ~= nil and gleich(ist, d.geschrieben :: CFrame)))
		if not w.Parent or w.Part0 ~= d.hand or fremd then
			hackeDrehungen[figur] = nil
			continue
		end
		if figur:GetAttribute("Ragdoll") == true then
			hackeEnde(figur, d) -- umgeplumpst: sofort zurück in die Ruhe-Lage
			continue
		end
		-- Erst nach Drehen, Halten und Zurückdrehen fertig (am Anfang ist der Wert auch 0)
		local t = jetzt - d.start
		if t >= SCHWUNG_DAUER + HACKE_HALTEN + HACKE_ZURUECK then
			hackeEnde(figur, d)
			continue
		end
		local a = hackeWert(t)
		local neu = hackeC0(d.ruhe, glatt(a))
		w.C0 = neu
		d.geschrieben = neu
	end
end

local function schwungEnde(figur: Model, s: Schwung)
	local g = s.geschrieben
	if g and s.motor.Parent and gleich(s.motor.Transform, g) then
		s.motor.Transform = s.basis -- unseren Schwung wieder wegnehmen
	end
	schwuenge[figur] = nil
	-- Ein Treffer, der noch aussteht (Schwung abgebrochen), kommt trotzdem
	for _, f in s.treffer do
		task.spawn(f)
	end
	table.clear(s.treffer)
end

local function schwungSchritt(jetzt: number): { () -> () }
	local faellig = {}
	for figur, s in schwuenge do
		local u = (jetzt - s.start) / SCHWUNG_DAUER
		if u >= 1 or not s.motor.Parent or figur:GetAttribute("Ragdoll") == true then
			schwungEnde(figur, s)
			continue
		end
		local ist = s.motor.Transform
		local g = s.geschrieben
		local basis = if g and gleich(ist, g) then s.basis else ist
		s.basis = basis
		local neu = CFrame.Angles(armWinkel(u), 0, 0) * basis
		s.motor.Transform = neu
		s.geschrieben = neu
		if u >= TREFFER and #s.treffer > 0 then
			for _, f in s.treffer do
				table.insert(faellig, f)
			end
			table.clear(s.treffer)
		end
	end
	return faellig
end

local function schwungBild()
	local jetzt = os.clock()
	local faellig = schwungSchritt(jetzt)
	hackeSchritt(jetzt)
	-- Treffer erst jetzt: Arm und Hacke stehen in der Schlag-Lage, die Spitze ist an der Ader
	for _, f in faellig do
		local ok, fehler = pcall(f)
		if not ok then
			warn("[Bergbau] Treffer: " .. tostring(fehler))
		end
	end
	if next(schwuenge) == nil and next(hackeDrehungen) == nil and schwungVerbindung then
		schwungVerbindung:Disconnect()
		schwungVerbindung = nil
	end
end

local function schultergelenk(figur: Model): Motor6D?
	local arm = figur:FindFirstChild("RightUpperArm")
	local m = arm and arm:FindFirstChild("RightShoulder")
	if not m then
		m = figur:FindFirstChild("RightShoulder", true)
	end
	return if m and m:IsA("Motor6D") then m else nil
end

-- Schwung für eine Figur mit Spitzhacke starten (nicht, wenn sie gerade umgeplumpst ist)
local function schwinge(figur: Model?)
	if not figur or figur:GetAttribute("ErzHacke") ~= true or figur:GetAttribute("Ragdoll") == true then
		return
	end
	local motor = schultergelenk(figur)
	if not motor then
		return
	end
	local alt = schwuenge[figur]
	if alt then
		schwungEnde(figur, alt)
	end
	local jetzt = os.clock()
	schwuenge[figur] = { motor = motor, figur = figur, start = jetzt, basis = motor.Transform, treffer = {} }
	-- Handgelenk: läuft die Drehung noch, beim aktuellen Wert weitermachen (nichts springt)
	local w, hand = hackeWeldVon(figur)
	if w and hand then
		local d = hackeDrehungen[figur]
		if d then
			local a = math.clamp(hackeWert(jetzt - d.start), 0, 1)
			d.start = jetzt - a * HACKE_DREHEN
		else
			hackeDrehungen[figur] = { weld = w, hand = hand, ruhe = w.C0, geschrieben = nil, start = jetzt }
		end
	end
	if not schwungVerbindung then
		schwungVerbindung = RunService.PreSimulation:Connect(function()
			local ok, fehler = pcall(schwungBild)
			if not ok then
				warn("[Bergbau] Schwung: " .. tostring(fehler))
				for f, s in schwuenge do
					schwungEnde(f, s)
				end
				for f, d in hackeDrehungen do
					hackeEnde(f, d)
				end
			end
		end)
	end
end

-- Eigener Druck auf "Hauen": sofort schwingen (höchstens alle HIEB_SPERRE Sekunden)
local function eigenerHieb()
	local jetzt = os.clock()
	if jetzt - letzterEigenerSchwung < hiebSperre() then
		return
	end
	local figur = spieler.Character
	if figur and figur:GetAttribute("ErzHacke") == true and figur:GetAttribute("Ragdoll") ~= true then
		letzterEigenerSchwung = jetzt
		schwinge(figur)
	end
end

---------------------------------------------------------------- Adern: eine Animations-Lage pro Ader

type Plopp = { teil: BasePart, soll: Vector3, geschrieben: Vector3? }
type AderAnim = {
	modell: Model,
	fels: BasePart?,
	mesh: SpecialMesh?,
	meshRuhe: Vector3, -- Mesh-Scale vom Server
	meshGeschrieben: Vector3?,
	erze: { BasePart }, -- Erz1..4
	erzRuhe: { CFrame }, -- Ruhe-Lagen der Erzbrocken (gleiche Reihenfolge)
	wackelStart: number?, -- os.clock() beim Treffer, nil = wackelt nicht
	plopp: { Plopp },
	ploppStart: number?,
	schlaege: number, -- zuletzt gesehener Wert des Attributs
	gezeigt: number, -- so viele Schläge seit dem Reservieren hat dieser Bildschirm schon gezeigt
	stufe: number,
	letzterKlang: number,
	verbindungen: { RBXScriptConnection },
	neuLesen: boolean, -- Teile kamen oder gingen (Streaming): beim nächsten Bild neu lesen
}
local adern: { [Model]: AderAnim } = {}
local letzterEigenerKlang = -math.huge

local function basisVon(m: Model): Vector3
	local b = m:GetAttribute("Basis")
	return if typeof(b) == "Vector3" then b else m:GetPivot().Position
end

local function normaleVon(m: Model): Vector3
	local n = m:GetAttribute("Normale")
	return if typeof(n) == "Vector3" and n.Magnitude > 1e-3 then n.Unit else -m:GetPivot().LookVector
end

-- Wackeln und Ploppen sofort beenden: alles zurück auf die Werte des Servers
local function aderRuhe(a: AderAnim)
	if a.wackelStart then
		a.wackelStart = nil
		local mesh = a.mesh
		local g = a.meshGeschrieben
		if mesh and mesh.Parent and g and mesh.Scale == g then
			mesh.Scale = a.meshRuhe
		end
		a.meshGeschrieben = nil
		local teile, lagen = {}, {}
		for i, erz in a.erze do
			if erz.Parent then
				table.insert(teile, erz)
				table.insert(lagen, a.erzRuhe[i])
			end
		end
		if #teile > 0 then
			Workspace:BulkMoveTo(teile, lagen, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end
	if a.ploppStart then
		a.ploppStart = nil
		for _, p in a.plopp do
			if p.teil.Parent and p.geschrieben and p.teil.Size == p.geschrieben then
				p.teil.Size = p.soll
			end
		end
		table.clear(a.plopp)
	end
end

-- Teile der Ader (neu) lesen: Fels mit Mesh und die vier Erzbrocken. Nie mitten im Wackeln.
local function leseAder(a: AderAnim)
	aderRuhe(a)
	a.neuLesen = false
	local fels = a.modell:FindFirstChild("Fels")
	a.fels = if fels and fels:IsA("BasePart") then fels else nil
	local mesh = a.fels and a.fels:FindFirstChildOfClass("SpecialMesh")
	a.mesh = mesh
	a.meshRuhe = if mesh then mesh.Scale else Vector3.one
	local erze, ruhe = {}, {}
	for i = 1, 8 do
		local erz = a.modell:FindFirstChild("Erz" .. i)
		if erz and erz:IsA("BasePart") then
			table.insert(erze, erz)
			table.insert(ruhe, erz.CFrame)
		end
	end
	a.erze, a.erzRuhe = erze, ruhe
end

-- Treffer an einer Ader (im Moment, in dem die Spitze trifft): Funken, Wackeln, Klang ErzSchlag
local function treffer(a: AderAnim, figur: Model?, wert: number, eigen: boolean)
	local m = a.modell
	if not m.Parent then
		return
	end
	local basis, normale = basisVon(m), normaleVon(m)
	local abstand = naehe(basis)
	if abstand >= NAEHE_HIEB then
		return
	end
	-- Funken an der echten Spitze, wenn sie an der Ader ist (sonst an der Oberfläche der Ader)
	local pos = spitzeVon(figur)
	if not pos or (pos - basis).Magnitude > 4 then
		pos = basis + normale * 0.8
	end
	funken(pos, normale, farbeVon(m:GetAttribute("Art")))
	if a.neuLesen then
		leseAder(a)
	end
	aderRuhe(a)
	a.wackelStart = os.clock()
	starteSchleife()
	-- Eigene Schläge immer; fremde nur in der Nähe, je Ader gedrosselt und nicht, während man selbst haut
	local jetzt = os.clock()
	if eigen then
		letzterEigenerKlang = jetzt
		a.letzterKlang = jetzt
		Klaenge.spiele("ErzSchlag", wert)
	elseif
		abstand < NAEHE_KLANG_HIEB
		and jetzt - a.letzterKlang >= KLANG_PAUSE
		and jetzt - letzterEigenerKlang >= EIGEN_VORRANG
	then
		a.letzterKlang = jetzt
		Klaenge.spiele("ErzSchlag", wert)
	end
end

-- Der Erzbrocken springt im Bogen in den Bauch des Hauers, an der Ader staubt es
local function sprung(a: AderAnim, figur: Model?, art: any)
	local m = a.modell
	local basis, normale = basisVon(m), normaleVon(m)
	if naehe(basis) >= NAEHE_HIEB then
		return
	end
	local von = basis + normale * 0.8
	local bauch = figur and figur:FindFirstChild("LowerTorso")
	local zielTeil = if bauch and bauch:IsA("BasePart") then bauch else nil
	local ziel = if zielTeil then zielTeil.Position else von + normale * 3
	effekt({
		groesse = Vector3.new(0.55, 0.55, 0.55),
		farbe = farbeVon(art),
		neon = art == "Gold" or art == "Kristall",
		pos = von,
		dauer = SPRUNG_DAUER,
		ziel = ziel,
		zielTeil = zielTeil,
		bogen = 3,
	})
	staub(von, 4)
end

-- Ein Schlag ist passiert (Attribut Schlaege oder, beim letzten Schlag, Zustand "Leer"):
-- der Hauer schwingt, im Treffpunkt kommen Funken und Klang
local function hieb(a: AderAnim, wert: number, letzter: boolean)
	local m = a.modell
	if naehe(basisVon(m)) >= NAEHE_HIEB then
		return
	end
	a.gezeigt += 1
	local hauer = spielerMitId(m:GetAttribute("LetzterHauer"))
	local figur = hauer and hauer.Character
	local eigen = hauer == spieler
	if eigen then
		-- Der eigene Schwung lief schon beim Drücken; nur nachholen, wenn er älter ist
		if os.clock() - letzterEigenerSchwung >= hiebSperre() then
			letzterEigenerSchwung = os.clock()
			schwinge(figur)
		end
	else
		schwinge(figur)
	end
	local art = m:GetAttribute("Art")
	local function trifft()
		treffer(a, figur, wert, eigen)
		if letzter then
			sprung(a, figur, art)
		end
	end
	local s = figur and schwuenge[figur]
	if s and (os.clock() - s.start) / SCHWUNG_DAUER < TREFFER then
		table.insert(s.treffer, trifft)
	else
		trifft()
	end
end

-- Schlaege ist gestiegen (0 heißt: die Ader ist wieder frei oder leer, das zeigt der Zustand)
local function beiSchlaege(a: AderAnim)
	local m = a.modell
	local neu = zahl(m:GetAttribute("Schlaege"), 0)
	local alt = a.schlaege
	a.schlaege = neu
	if neu <= alt or m:GetAttribute("Zustand") ~= "Reserviert" then
		return
	end
	hieb(a, neu, false)
end

-- Nachgewachsen: die Erzbrocken ploppen von 80 % auf ihre neue Größe auf (nur lokal, danach Server-Wert)
local function beiStufe(a: AderAnim)
	local m = a.modell
	local neu = zahl(m:GetAttribute("Stufe"), 3)
	local alt = a.stufe
	a.stufe = neu
	if neu <= alt or m:GetAttribute("Zustand") == "Leer" or naehe(basisVon(m)) >= NAEHE_HIEB then
		return
	end
	if a.neuLesen then
		leseAder(a)
	end
	aderRuhe(a)
	for _, erz in a.erze do
		if erz.Parent and erz.Transparency < 1 then
			table.insert(a.plopp, { teil = erz, soll = erz.Size, geschrieben = nil })
		end
	end
	if #a.plopp > 0 then
		a.ploppStart = os.clock()
		starteSchleife()
	end
end

local function beiZustand(a: AderAnim)
	local m = a.modell
	local zustand = m:GetAttribute("Zustand")
	if zustand == "Leer" then
		-- Den letzten Schlag hat der Server im selben Schritt schon auf 0 zurückgesetzt: hier nachholen
		if a.gezeigt < schlaegeNoetig(m) then
			hieb(a, schlaegeNoetig(m), true)
		else
			local hauer = spielerMitId(m:GetAttribute("LetzterHauer"))
			sprung(a, hauer and hauer.Character, m:GetAttribute("Art"))
		end
		a.gezeigt = 0
	elseif zustand == "Reserviert" then
		a.gezeigt = 0
	elseif zustand == "Bereit" then
		a.gezeigt = 0
		local basis = basisVon(m)
		if naehe(basis) < NAEHE_HIEB then
			glitzer(basis + normaleVon(m) * 1.2, farbeVon(m:GetAttribute("Art")))
		end
	end
end

-- Ein Bild einer Ader: Fels-Mesh pulsiert, Erzbrocken hüpfen nach außen, nachgewachsene ploppen auf.
-- Hängt bewegte Teile und Lagen an (für einen BulkMoveTo-Aufruf). false = nichts mehr zu tun.
local function aderSchritt(a: AderAnim, jetzt: number, teile: { BasePart }, lagen: { CFrame }): boolean
	local laeuft = false
	local w = a.wackelStart
	if w then
		local t = jetzt - w
		local mesh = a.mesh
		if t >= WACKEL_DAUER then
			aderRuhe(a)
		else
			local f = 1 + 0.08 * math.sin(t * 50) * (1 - t / WACKEL_DAUER)
			if mesh and mesh.Parent then
				local s = a.meshRuhe * f
				mesh.Scale = s
				a.meshGeschrieben = s
			end
			local hoch = 0.1 * math.sin(math.pi * t / WACKEL_DAUER)
			for i, erz in a.erze do
				if erz.Parent then
					table.insert(teile, erz)
					table.insert(lagen, a.erzRuhe[i] * CFrame.new(0, 0, -hoch)) -- -Z zeigt in den Gang
				end
			end
			laeuft = true
		end
	end
	local p0 = a.ploppStart
	if p0 then
		local u = (jetzt - p0) / PLOPP_DAUER
		for i = #a.plopp, 1, -1 do
			local p = a.plopp[i]
			local g = p.geschrieben
			-- Der Server hat die Größe inzwischen selbst geändert: diesen Brocken nicht mehr anfassen
			if not p.teil.Parent or (g ~= nil and p.teil.Size ~= g) then
				table.remove(a.plopp, i)
			elseif u >= 1 then
				p.teil.Size = p.soll
				table.remove(a.plopp, i)
			else
				local s = p.soll * (0.8 + 0.2 * glatt(u))
				p.teil.Size = s
				p.geschrieben = s
			end
		end
		if #a.plopp == 0 then
			a.ploppStart = nil
		else
			laeuft = true
		end
	end
	return laeuft
end

---------------------------------------------------------------- Lore: rollt hinaus, kippt aus, rollt zurück

type LoreAnim = {
	modell: Model,
	teile: { BasePart },
	ruhe: { CFrame }, -- Ruhe-Lagen (gleiche Reihenfolge wie teile)
	kollision: { boolean }, -- CanCollide vor der Fahrt (während der Fahrt lokal aus)
	ruheMitte: Vector3, -- Kasten um alle Teile in Ruhe (achsparallel): Mitte und halbe Größe
	ruheHalb: Vector3,
	-- Fahrt vorbei, aber die eigene Figur steht noch, wo die Lore ruht: CanCollide je Teil kommt erst zurück,
	-- wenn sie draußen ist (bild prüft jedes Bild)
	wartend: { [BasePart]: boolean }?,
	ruheZ: number, -- z der Lore-Mitte in Ruhe
	achseY: number, -- Höhe der Radachsen in Ruhe
	faehrt: boolean,
	start: number, -- Serverzeit
	dauer: number,
	gekippt: boolean, -- Brocken-Kopien schon losgeschickt
	versteckt: { BasePart }, -- echte Brocken, die beim Kippen lokal unsichtbar sind (die Kopien fliegen)
	zurueck: boolean, -- Rumpeln für den Rückweg schon gespielt
	neuLesen: boolean,
	verbindungen: { RBXScriptConnection },
}
local loren: { [Model]: LoreAnim } = {}

local function loreMitte(l: LoreAnim): Vector3
	local p = l.modell.PrimaryPart
	if p and p.Parent then
		local i = table.find(l.teile, p)
		if i then
			return l.ruhe[i].Position
		end
	end
	return l.modell:GetPivot().Position
end

-- Halbe Ausdehnung eines (gedrehten) Quaders entlang der Welt-Achsen
local function halbAchsen(cf: CFrame, groesse: Vector3): Vector3
	local r, o, v = cf.RightVector, cf.UpVector, cf.LookVector
	local h = groesse / 2
	return Vector3.new(
		math.abs(r.X) * h.X + math.abs(o.X) * h.Y + math.abs(v.X) * h.Z,
		math.abs(r.Y) * h.X + math.abs(o.Y) * h.Y + math.abs(v.Y) * h.Z,
		math.abs(r.Z) * h.X + math.abs(o.Z) * h.Y + math.abs(v.Z) * h.Z
	)
end

-- Ruhe-Lagen lesen (nur wenn die Lore steht)
local function leseLore(l: LoreAnim)
	l.neuLesen = false
	local teile, ruhe = {}, {}
	local radY, raeder = 0, 0
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, x in l.modell:GetDescendants() do
		if x:IsA("BasePart") then
			table.insert(teile, x)
			table.insert(ruhe, x.CFrame)
			if x.Name == "Rad" then
				radY += x.Position.Y
				raeder += 1
			end
			local h = halbAchsen(x.CFrame, x.Size)
			lo = lo:Min(x.Position - h)
			hi = hi:Max(x.Position + h)
		end
	end
	l.teile, l.ruhe = teile, ruhe
	if #teile > 0 then
		l.ruheMitte, l.ruheHalb = (lo + hi) / 2, (hi - lo) / 2
	else
		l.ruheMitte, l.ruheHalb = l.modell:GetPivot().Position, Vector3.zero
	end
	l.kollision = {}
	l.ruheZ = loreMitte(l).Z
	l.achseY = if raeder > 0 then radY / raeder else LORE_ACHSE_Y
end

-- Wie tief die Lore an dieser Stelle steht (Bohlen im Berg, Hof draußen 0,25 tiefer)
local function sinken(z: number): number
	return -LORE_SINKEN * math.clamp((z - LORE_SINKEN_VON) / (LORE_SINKEN_BIS - LORE_SINKEN_VON), 0, 1)
end

-- Bewegung der ganzen Lore zur Zeit t der Fahrt (relativ zur Ruhe-Lage, in Weltkoordinaten)
local function loreBewegung(l: LoreAnim, t: number): CFrame
	local D = l.dauer
	local weg = LORE_HINAUS_Z - l.ruheZ
	local function rollen(u: number): CFrame
		local dz = weg * u
		return CFrame.new(0, sinken(l.ruheZ + dz), dz)
	end
	if t < FAHRT_HINAUS * D then
		return rollen(glatt(t / (FAHRT_HINAUS * D)))
	elseif t < FAHRT_ZURUECK * D then
		local w
		if t < FAHRT_KIPPEN * D then
			w = LORE_KIPPEN * glatt((t - FAHRT_HINAUS * D) / ((FAHRT_KIPPEN - FAHRT_HINAUS) * D))
		else
			w = LORE_KIPPEN * (1 - glatt((t - FAHRT_KIPPEN * D) / ((FAHRT_ZURUECK - FAHRT_KIPPEN) * D)))
		end
		-- Kippen um die vordere Radachse (draußen, schon 0,25 tiefer): die Oberkante neigt sich nach +Z
		local achse = Vector3.new(0, l.achseY + sinken(LORE_HINAUS_Z), LORE_HINAUS_Z + LORE_ACHSE_VORN)
		return CFrame.new(achse) * CFrame.Angles(w, 0, 0) * CFrame.new(-achse) * rollen(1)
	end
	return rollen(1 - glatt((t - FAHRT_ZURUECK * D) / ((1 - FAHRT_ZURUECK) * D)))
end

local function rumpeln(l: LoreAnim)
	if naehe(l.modell:GetPivot().Position) < NAEHE_LORE then
		Klaenge.spiele("LoreRumpel")
	end
end

-- Beim Kippen rollen Kopien der sichtbaren Brocken in den Erzbunker. Die echten Brocken versteckt dieser
-- Bildschirm sofort (LocalTransparencyModifier), sonst lägen sie bis zum Ausleeren auf dem Server (0,55 · Dauer)
-- doppelt da: einmal fliegend, einmal noch in der gekippten Lore.
local LORE_KOPIEN = 12 -- höchstens so viele Kopien (bei wenig Bildern pro Sekunde die Hälfte)
local function auskippen(l: LoreAnim)
	local dauer = (FAHRT_KIPPEN - FAHRT_HINAUS) * l.dauer
	local n = 0
	for _, x in l.teile do
		if x.Parent and type(x:GetAttribute("Platz")) == "number" and x.Transparency < 1 then
			x.LocalTransparencyModifier = 1
			table.insert(l.versteckt, x)
			if n < menge(LORE_KOPIEN) then
				n += 1
				-- Ziele in einem Raster von 4 x 3 im Bunker (Boden x -4..4, z -686..-680)
				local spalte, reihe = (n - 1) % 4, (n - 1) // 4
				effekt({
					groesse = Vector3.new(0.8, 0.8, 0.8),
					farbe = x.Color,
					neon = x.Material == Enum.Material.Neon,
					pos = x.Position,
					dauer = math.max(0.1, dauer),
					ziel = BUNKER + Vector3.new((spalte - 1.5) * 1.1, 0, (reihe - 1) * 1.1),
					bogen = 1.5,
				})
			end
		end
	end
end

-- Versteckte Brocken wieder zeigen (der Server hat sie bis dahin ausgeleert oder neu gefüllt)
local function erzZeigen(l: LoreAnim)
	for _, x in l.versteckt do
		if x.Parent then
			x.LocalTransparencyModifier = 0
		end
	end
	l.versteckt = {}
end

-- Steht die eigene Figur da, wo die Lore ruht? Nur die eigene zählt: jede andere Figur bewegt ihr eigener
-- Bildschirm, und dort stand die Lore die ganze Zeit hier. Geprüft werden die Teile der Figur, die anstoßen
-- (CanCollide), und die Säule unter dem HumanoidRootPart bis zum Boden (dort sucht der Humanoid seinen Boden und
-- stellte sich sonst auf den Lore-Boden). Die Gelee-Hülle stößt nirgends an (Glibb.luau: CanCollide aus).
-- Es zählt nur echtes Überlappen (mehr als LORE_TOLERANZ): Wer nur an der Lore lehnt, wird nicht geschoben, und
-- mit Kollision kann er auch nicht hineinlaufen. Waagerecht ist das ein Trennachsen-Test in x/z: die Achsen der
-- Lore und die Senkrechten zu den Kanten des gedrehten Teils (eine schräg stehende Figur an einer Ecke ist frei).
-- Nach oben endet der Kasten am Lore-Rand: Wer auf der Rutsche steht, ist frei. Nur in der Luft (Sprung) zählt
-- alles darüber mit, sonst landete die Figur mitten in der Lore. Ohne Figur oder tot steht nichts im Weg.
local function figurImWeg(l: LoreAnim): boolean
	local figur = spieler.Character
	local wurzel = wurzelVon(figur)
	local humanoid = figur and figur:FindFirstChildOfClass("Humanoid")
	if not (figur and wurzel and humanoid and humanoid.Health > 0) or #l.teile == 0 then
		return false
	end
	local okBoden, boden = pcall(function()
		return humanoid.FloorMaterial
	end)
	local inDerLuft = okBoden and boden == Enum.Material.Air
	local m, g, t = l.ruheMitte, l.ruheHalb, LORE_TOLERANZ
	-- Teil (cf, groesse), unten um tiefer verlängert (Säule unter der Wurzel)
	local function trifft(cf: CFrame, groesse: Vector3, tiefer: number): boolean
		local p, h = cf.Position, groesse / 2
		local r, o, v = cf.RightVector, cf.UpVector, cf.LookVector
		local hy = halbAchsen(cf, groesse).Y
		if p.Y + hy <= m.Y - g.Y + t or (not inDerLuft and p.Y - hy - tiefer >= m.Y + g.Y - t) then
			return false
		end
		for _, a in { Vector3.xAxis, Vector3.zAxis, r, o, v } do
			local laenge = math.sqrt(a.X * a.X + a.Z * a.Z)
			if laenge > 1e-3 then
				local ax, az = -a.Z / laenge, a.X / laenge -- Senkrechte in x/z
				local teil = math.abs(r.X * ax + r.Z * az) * h.X
					+ math.abs(o.X * ax + o.Z * az) * h.Y
					+ math.abs(v.X * ax + v.Z * az) * h.Z
				local lore = math.abs(ax) * g.X + math.abs(az) * g.Z
				if math.abs((p.X - m.X) * ax + (p.Z - m.Z) * az) >= teil + lore - t then
					return false
				end
			end
		end
		return true
	end
	if trifft(wurzel.CFrame, wurzel.Size, math.max(0, humanoid.HipHeight)) then
		return true
	end
	for _, x in figur:GetDescendants() do
		if x:IsA("BasePart") and x.CanCollide and trifft(x.CFrame, x.Size, 0) then
			return true
		end
	end
	return false
end

-- CanCollide zurücksetzen (Teil → Wert vor der Fahrt)
local function kollisionZurueck(liste: { [BasePart]: boolean })
	for x, k in liste do
		if x.Parent and x.CanCollide ~= k then
			x.CanCollide = k
		end
	end
end

-- Wartet die Lore noch auf die eigene Figur: Kollision jetzt sofort zurück
local function wartenBeenden(l: LoreAnim)
	local w = l.wartend
	if w then
		l.wartend = nil
		kollisionZurueck(w)
	end
end

-- Fahrt beenden: alle Teile zurück in die Ruhe-Lage, Kollision wie vorher. Steht die eigene Figur gerade dort,
-- bleibt die Kollision aus, bis sie draußen ist: sonst schöbe Roblox sie zur Seite oder stellte sie in die Lore.
local function loreRuhe(l: LoreAnim)
	erzZeigen(l)
	if not l.faehrt then
		return
	end
	l.faehrt = false
	local teile, lagen = {}, {}
	local vorher: { [BasePart]: boolean } = {}
	for i, x in l.teile do
		if x.Parent then
			table.insert(teile, x)
			table.insert(lagen, l.ruhe[i])
			local k = l.kollision[i]
			if k ~= nil then
				vorher[x] = k
			end
		end
	end
	l.kollision = {}
	if #teile > 0 then
		Workspace:BulkMoveTo(teile, lagen, Enum.BulkMoveMode.FireCFrameChanged)
	end
	local ok, imWeg = pcall(figurImWeg, l)
	if ok and imWeg then
		l.wartend = vorher
		starteSchleife()
	else
		kollisionZurueck(vorher)
	end
end

-- FahrtStart hat sich geändert (oder die Lore ist gerade angekommen): Fahrt starten oder beenden.
-- Spät beitretende Bildschirme steigen mitten in der Fahrt ein.
local function beiFahrt(l: LoreAnim)
	local m = l.modell
	local start = m:GetAttribute("FahrtStart")
	local dauer = zahl(m:GetAttribute("FahrtDauer"), erzWert("FahrtDauer", 6))
	if type(start) ~= "number" or dauer <= 0 or serverZeit() - start >= dauer then
		loreRuhe(l)
		return
	end
	if l.faehrt and l.start == start then
		return
	end
	loreRuhe(l)
	-- Wartete die Lore noch auf die eigene Figur: erst die alte Kollision zurück, sonst merkte sie sich unten
	-- CanCollide = false als Wert von vorher und hätte danach nie wieder Kollision
	wartenBeenden(l)
	if l.neuLesen or #l.teile == 0 then
		leseLore(l)
	end
	l.faehrt = true
	l.start = start
	l.dauer = dauer
	l.gekippt = serverZeit() - start >= FAHRT_HINAUS * dauer -- zu spät für das Auskippen
	l.zurueck = serverZeit() - start >= FAHRT_ZURUECK * dauer
	-- Während der Fahrt lokal ohne Kollision: der Server sieht die Lore in Ruhe, Kinder sollen nicht
	-- von einer Lore geschubst werden, die nur auf diesem Bildschirm fährt
	l.kollision = {}
	for i, x in l.teile do
		l.kollision[i] = x.CanCollide
		if x.CanCollide then
			x.CanCollide = false
		end
	end
	if not l.zurueck and serverZeit() - start < FAHRT_HINAUS * dauer then
		rumpeln(l)
	end
	starteSchleife()
end

-- Ein Bild der Lore. false = die Fahrt ist vorbei.
local function loreSchritt(l: LoreAnim, sJetzt: number, teile: { BasePart }, lagen: { CFrame }): boolean
	if not l.faehrt then
		return false
	end
	local t = sJetzt - l.start
	if t >= l.dauer or not l.modell.Parent then
		loreRuhe(l)
		return false
	end
	if not l.gekippt and t >= FAHRT_HINAUS * l.dauer then
		l.gekippt = true
		auskippen(l)
	end
	if not l.zurueck and t >= FAHRT_ZURUECK * l.dauer then
		l.zurueck = true
		erzZeigen(l)
		rumpeln(l)
	end
	local f = loreBewegung(l, math.max(0, t))
	for i, x in l.teile do
		if x.Parent then
			table.insert(teile, x)
			table.insert(lagen, f * l.ruhe[i])
		end
	end
	return true
end

---------------------------------------------------------------- Eine Schleife pro Bild (nur solange etwas läuft)

local schleife: RBXScriptConnection? = nil

local function bild(dt: number)
	bildDauer = bildDauer * 0.9 + math.clamp(zahl(dt, 1 / 60), 0, 0.5) * 0.1
	local jetzt = os.clock()
	local sJetzt = serverZeit()
	local teile: { BasePart } = {}
	local lagen: { CFrame } = {}
	local laeuft = false
	for _, a in adern do
		if a.wackelStart or a.ploppStart then
			local ok, weiter = pcall(aderSchritt, a, jetzt, teile, lagen)
			if not ok then
				warn("[Bergbau] Ader: " .. tostring(weiter))
				a.wackelStart, a.ploppStart = nil, nil
			elseif weiter then
				laeuft = true
			end
		end
	end
	for _, l in loren do
		if l.faehrt then
			local ok, weiter = pcall(loreSchritt, l, sJetzt, teile, lagen)
			if not ok then
				warn("[Bergbau] Lore: " .. tostring(weiter))
				loreRuhe(l)
			elseif weiter then
				laeuft = true
			end
		end
		-- Nach der Fahrt: Kollision zurück, sobald die eigene Figur aus der Lore heraus ist
		if l.wartend and not l.faehrt then
			local ok, imWeg = pcall(figurImWeg, l)
			if ok and imWeg then
				laeuft = true
			else
				wartenBeenden(l)
			end
		end
	end
	for i = #effekte, 1, -1 do
		local e = effekte[i]
		local cf = effektSchritt(e, jetzt)
		if cf then
			table.insert(teile, e.teil)
			table.insert(lagen, cf)
		else
			table.remove(effekte, i)
		end
	end
	if #teile > 0 then
		Workspace:BulkMoveTo(teile, lagen, Enum.BulkMoveMode.FireCFrameChanged)
	end
	if not laeuft and #effekte == 0 and schleife then
		schleife:Disconnect()
		schleife = nil
	end
end

starteSchleife = function()
	if schleife then
		return
	end
	schleife = RunService.RenderStepped:Connect(function(dt)
		local ok, fehler = pcall(bild, dt)
		if not ok then
			warn("[Bergbau] " .. tostring(fehler))
		end
	end)
end

---------------------------------------------------------------- Adern und Lore kommen und gehen (Streaming)

local function sicher<T>(was: string, fn: (T) -> (), x: T)
	local ok, fehler = pcall(fn, x)
	if not ok then
		warn("[Bergbau] " .. was .. ": " .. tostring(fehler))
	end
end

local function vergissAder(m: Instance)
	local a = adern[m :: any]
	if not a then
		return
	end
	for _, v in a.verbindungen do
		v:Disconnect()
	end
	adern[m :: any] = nil
	aderRuhe(a)
end

-- Teile kamen oder gingen: im nächsten Schritt neu lesen (Ruhe-Lagen zuerst zurücksetzen)
local function aderTeileNeu(a: AderAnim)
	if a.neuLesen then
		return
	end
	a.neuLesen = true
	task.defer(function()
		if adern[a.modell] == a and a.neuLesen then
			sicher("Ader neu lesen", leseAder, a)
		end
	end)
end

local function neueAder(inst: Instance)
	if not inst:IsA("Model") or adern[inst] then
		return
	end
	local m = inst :: Model
	local a: AderAnim = {
		modell = m,
		fels = nil,
		mesh = nil,
		meshRuhe = Vector3.one,
		meshGeschrieben = nil,
		erze = {},
		erzRuhe = {},
		wackelStart = nil,
		plopp = {},
		ploppStart = nil,
		schlaege = zahl(m:GetAttribute("Schlaege"), 0),
		gezeigt = zahl(m:GetAttribute("Schlaege"), 0),
		stufe = zahl(m:GetAttribute("Stufe"), 3),
		letzterKlang = -math.huge,
		verbindungen = {},
		neuLesen = false,
	}
	adern[m] = a
	leseAder(a)
	local v = a.verbindungen
	local function bei(attribut: string, fn: (AderAnim) -> ())
		table.insert(
			v,
			m:GetAttributeChangedSignal(attribut):Connect(function()
				sicher(attribut, fn, a)
			end)
		)
	end
	bei("Schlaege", beiSchlaege)
	bei("Stufe", beiStufe)
	bei("Zustand", beiZustand)
	-- Atomic-Modelle kommen am Stück; trotzdem Teile neu lesen, wenn etwas kommt oder geht
	table.insert(
		v,
		m.DescendantAdded:Connect(function()
			aderTeileNeu(a)
		end)
	)
	table.insert(
		v,
		m.DescendantRemoving:Connect(function()
			aderTeileNeu(a)
		end)
	)
	table.insert(
		v,
		m.AncestryChanged:Connect(function()
			if not m:IsDescendantOf(Workspace) then
				vergissAder(m)
			end
		end)
	)
end

local function vergissLore(m: Instance)
	local l = loren[m :: any]
	if not l then
		return
	end
	for _, v in l.verbindungen do
		v:Disconnect()
	end
	loren[m :: any] = nil
	loreRuhe(l)
	wartenBeenden(l) -- ohne Eintrag in loren prüft bild nicht mehr weiter
end

local function loreTeileNeu(l: LoreAnim)
	if l.neuLesen then
		return
	end
	l.neuLesen = true
	task.defer(function()
		if loren[l.modell] ~= l or not l.neuLesen then
			return
		end
		-- Mitten in der Fahrt: erst zurück in die alte Ruhe-Lage, dann neu lesen und weiterfahren
		local fuhr = l.faehrt
		loreRuhe(l)
		sicher("Lore neu lesen", leseLore, l)
		if fuhr then
			sicher("Lore-Fahrt", beiFahrt, l)
		end
	end)
end

local function neueLore(inst: Instance)
	if not inst:IsA("Model") or loren[inst] then
		return
	end
	local m = inst :: Model
	local l: LoreAnim = {
		modell = m,
		teile = {},
		ruhe = {},
		kollision = {},
		ruheMitte = Vector3.zero,
		ruheHalb = Vector3.zero,
		wartend = nil,
		ruheZ = 0,
		achseY = LORE_ACHSE_Y,
		faehrt = false,
		start = 0,
		dauer = 6,
		gekippt = false,
		versteckt = {},
		zurueck = false,
		neuLesen = false,
		verbindungen = {},
	}
	loren[m] = l
	leseLore(l)
	local v = l.verbindungen
	local function fahrtPruefen()
		sicher("Lore-Fahrt", beiFahrt, l)
	end
	table.insert(v, m:GetAttributeChangedSignal("FahrtStart"):Connect(fahrtPruefen))
	table.insert(v, m:GetAttributeChangedSignal("FahrtDauer"):Connect(fahrtPruefen))
	table.insert(
		v,
		m.DescendantAdded:Connect(function()
			loreTeileNeu(l)
		end)
	)
	table.insert(
		v,
		m.DescendantRemoving:Connect(function()
			loreTeileNeu(l)
		end)
	)
	table.insert(
		v,
		m.AncestryChanged:Connect(function()
			if not m:IsDescendantOf(Workspace) then
				vergissLore(m)
			end
		end)
	)
	fahrtPruefen()
end

---------------------------------------------------------------- "Erz abladen" nur mit Erz im Bauch
-- Ohne Erz ist der Prompt hier unerreichbar (MaxActivationDistance 0), damit er "Hauen" und die Ader-Prompts
-- nie verdeckt. Enabled gehört Hud.luau (JobStatusPrompt), das fassen wir nicht an.

local annahmeVerbindungen: { [Instance]: RBXScriptConnection } = {}

local function abladenPruefen()
	local imBauch = zahl(spieler:GetAttribute("ErzImBauch"), 0)
	local weite = if imBauch > 0 then ABLADEN_WEITE else 0
	for _, teil in CollectionService:GetTagged(TAG_ANNAHME) do
		local p = teil:FindFirstChild(PROMPT_ABLADEN)
		if p and p:IsA("ProximityPrompt") and p.MaxActivationDistance ~= weite then
			p.MaxActivationDistance = weite
		end
	end
end

local function neueAnnahme(teil: Instance)
	if annahmeVerbindungen[teil] then
		return
	end
	-- Der Prompt kann nach dem Teil ankommen (Streaming)
	annahmeVerbindungen[teil] = teil.ChildAdded:Connect(function(kind)
		if kind.Name == PROMPT_ABLADEN then
			abladenPruefen()
		end
	end)
	abladenPruefen()
end

local function annahmeWeg(teil: Instance)
	local v = annahmeVerbindungen[teil]
	if v then
		v:Disconnect()
		annahmeVerbindungen[teil] = nil
	end
end

---------------------------------------------------------------- Start

local gestartet = false

local function beobachte(tag: string, dazu: (Instance) -> (), weg: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst)
		sicher(tag, dazu, inst)
	end)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(function(inst)
		sicher(tag, weg, inst)
	end)
	for _, inst in CollectionService:GetTagged(tag) do
		sicher(tag, dazu, inst)
	end
end

-- Abschnitt: Gitter vor der Kristallhöhle -------------------------------------------------------

-- Nur bei diesem Spieler (lokale Teile): Ein Gitter versperrt den Durchbruch in der Nordwand der Vorhalle
-- (x -66 .. -54, bis 23,2 offen; Zonen/Bergwerk.luau), bis das Spieler-Attribut ErzGesamt (Werkzeuge.luau)
-- Config.Erz.KristallAb erreicht. Das Schild zählt mit. Der Server markiert dort vorher auch keine Adern.
local GITTER_Z = -758.4
local gitter: Model? = nil
local gitterSchrift: TextLabel? = nil

local function baueGitter(): Model
	local m = Instance.new("Model")
	m.Name = "KristallGitter"
	local function stab(name: string, mitte: Vector3, groesse: Vector3, farbe: Color3, material: Enum.Material)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Size = groesse
		p.CFrame = CFrame.new(mitte)
		p.Color = farbe
		p.Material = material
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = m
		return p
	end
	local eisen = Color3.fromRGB(90, 92, 110)
	-- unsichtbare Sperre über die ganze Öffnung (nur sie hat Kollision)
	local sperre =
		stab("Sperre", Vector3.new(-60, 17.725, GITTER_Z), Vector3.new(12, 10.95, 0.6), eisen, Enum.Material.Metal)
	sperre.Transparency = 1
	sperre.CanCollide = true
	for x = -65.4, -54.5, 1.2 do
		stab("Stab", Vector3.new(x, 17.725, GITTER_Z), Vector3.new(0.25, 10.95, 0.25), eisen, Enum.Material.Metal)
	end
	for _, y in { 14, 18, 22.4 } do
		stab("Riegel", Vector3.new(-60, y, GITTER_Z), Vector3.new(12, 0.3, 0.3), eisen, Enum.Material.Metal)
	end
	local schild = stab(
		"Schild",
		Vector3.new(-60, 19.6, -757.95),
		Vector3.new(7.4, 1.8, 0.2),
		Color3.fromRGB(255, 240, 214),
		Enum.Material.Wood
	)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back -- nach Süden, in die Vorhalle
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.3
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(0.94, 0.86)
	t.Position = UDim2.fromScale(0.03, 0.07)
	t.BackgroundTransparency = 1
	t.TextScaled = true
	t.TextWrapped = true
	t.Font = Enum.Font.FredokaOne
	t.TextColor3 = Color3.fromRGB(92, 58, 34)
	t.Parent = gui
	gui.Parent = schild
	gitterSchrift = t
	m.Parent = Workspace
	return m
end

local function gitterPruefen()
	local ab = math.max(0, math.floor(erzWert("KristallAb", 20)))
	local wert = spieler:GetAttribute("ErzGesamt")
	local hat = if type(wert) == "number" then wert else -1
	if hat >= ab then
		if gitter then
			gitter:Destroy()
			gitter, gitterSchrift = nil, nil
		end
		return
	end
	if not gitter then
		gitter = baueGitter()
	end
	local t = gitterSchrift
	if t then
		t.Text = if hat < 0
			then string.format("Kristallhöhle: ab %d Erz", ab)
			else string.format("Kristallhöhle: ab %d Erz (du hast %d)", ab, hat)
	end
end

function Bergbau.start()
	if gestartet then
		return
	end
	gestartet = true
	ordner()
	gitterPruefen()
	spieler:GetAttributeChangedSignal("ErzGesamt"):Connect(gitterPruefen)

	beobachte(TAG_ADER, neueAder, vergissAder)
	beobachte(TAG_LORE, neueLore, vergissLore)
	beobachte(TAG_ANNAHME, neueAnnahme, annahmeWeg)
	spieler:GetAttributeChangedSignal("ErzImBauch"):Connect(abladenPruefen)
	abladenPruefen()

	-- Eigener Druck auf "Hauen": der Arm schwingt sofort, nicht erst, wenn der Server zurückmeldet
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, wer: Player)
		if wer == spieler and prompt.Name == PROMPT_HAUEN then
			eigenerHieb()
		end
	end)

	-- Klick oder Tippen mit der Spitzhacke in der Hand: zuschlagen. Steht man an einer Ader (ihr
	-- "Hauen" wird gerade angezeigt), zählt der Klick wie ein Druck auf "Hauen"; sonst schlägt der
	-- Glibb nur in die Luft (reine Optik, der Server zählt nichts).
	local gezeigtesHauen: ProximityPrompt? = nil
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		if prompt.Name == PROMPT_HAUEN then
			gezeigtesHauen = prompt
		end
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
		if prompt == gezeigtesHauen then
			gezeigtesHauen = nil
		end
	end)
	UserInputService.InputBegan:Connect(function(eingabe: InputObject, verbraucht: boolean)
		if verbraucht then
			return -- Knopf, Joystick oder Chat hat die Eingabe schon
		end
		local typ = eingabe.UserInputType
		if typ ~= Enum.UserInputType.MouseButton1 and typ ~= Enum.UserInputType.Touch then
			return
		end
		local figur = spieler.Character
		if not figur or figur:GetAttribute("ErzHacke") ~= true then
			return
		end
		local prompt = gezeigtesHauen
		if prompt and prompt.Parent and prompt.Enabled then
			if os.clock() - letzterEigenerSchwung < hiebSperre() then
				return -- zu schnell: wie beim Druck auf E
			end
			prompt:InputHoldBegin()
			prompt:InputHoldEnd()
		else
			eigenerHieb()
		end
	end)
end

return Bergbau
