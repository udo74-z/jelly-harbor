-- Holzfäller auf dem Client: Fall der Bäume, Arm-Schwung, Splitter (Holzfaeller.luau)
--
-- Der Server (HolzJob.luau) bewegt die Job-Bäume nie. Er setzt nur Attribute am Baum-Modell (Tag HolzBaum):
--   Zustand ("Bereit", "Reserviert", "Faellt", "Waechst"), Besitzer (UserId), Hiebe, Basis (Vector3),
--   FallRichtung (Grad), FallStart (Serverzeit), LiegeCFrame (CFrame), Massstab
-- Dieses Modul spielt daraus auf jedem Bildschirm ab, was man sieht und hört:
--   * Hiebe steigt: der Hacker schwingt den Arm und dreht die Axt in der Faust in die Hieb-Lage (nur
--     AxtWeld.C0, lokal), der Baum wackelt, Splitter fliegen, Klang HolzHieb
--   * Zustand wird "Faellt": der Baum kippt (erst langsam, dann schnell), Klang HolzKnarz, beim
--     Aufschlag HolzRumms und die Krone zerstiebt in grüne Kugeln. Der Stamm landet genau auf
--     LiegeCFrame, dort legt der Server danach den echten Stamm hin (nichts springt).
--   * Massstab steigt (Nachwachsen): kleiner grüner "Plopp" an der Krone
--   * Der eigene markierte Baum und der eigene liegende Stamm bekommen einen orangen Umriss
--   * "Stamm abladen" ist nur erreichbar, solange man einen Stamm trägt (Spieler-Attribut HolzTraegt)
--   * Ein Stamm auf dem Holzplatz (Tag HolzStapel) bekommt Abholen (Serverzeit): er schrumpft 0,6 s zur Mitte,
--     Sägemehl pufft, gelbe Funken steigen, Klang StapelWeg. Ändert sich Platz (Nachrutschen): kleiner Staub-Puff.
-- Alles hier ist nur Optik auf dem eigenen Bildschirm. Es baut keine Oberfläche und belegt keine Taste.
-- Alle eigenen Teile liegen im Ordner workspace.HolzEffekte und kollidieren mit nichts.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Axt = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Axt"))
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Klaenge = require(script.Parent.Klaenge)

local Holzfaeller = {}

---------------------------------------------------------------- Einstellungen

local TAG_BAUM = "HolzBaum"
local TAG_STAMM = "HolzStamm"
local TAG_ABLAGE = "HolzAblage"
local TAG_STAPEL = "HolzStapel"

-- Arm-Schwung waagrecht wie beim echten Fällen: der Arm hebt sich nach vorn (Axt.ARM_NEIGUNG) und holt dabei
-- nach rechts hinten aus (ARM_AUSHOLEN), schlägt dann quer nach links in den Stamm (Treffer bei 0 Grad, gerade
-- vor dem Glibb) und schwingt etwas nach (ARM_NACH). Drehung um die senkrechte Schulter-Achse, + = nach links.
local ARM_AUSHOLEN = math.rad(-105)
local ARM_NACH = math.rad(12)
-- Vor dem Schwung stellt sich der eigene Glibb so vor den Baum, dass die Schneide beim Treffer genau an der
-- Rinde sitzt (gerechnet aus den Gelenken der eigenen Figur: passt für jede Avatar-Größe).
local STAMM_RADIUS = 0.8 -- halbe Breite des stehenden Stamms (Maßstab 1, wie STAMM_STEHEND)
local EINSCHNITT = 0.2 -- so tief sitzt die Schneide beim Treffer in der Rinde
local SCHRITT_TEMPO = 24 -- Studs pro Sekunde beim Hinstellen
local SCHRITT_MAX = 0.2 -- Sekunden: länger dauert das Hinstellen nie
local SCHRITT_WEIT = 9 -- weiter weg (Studs, waagrecht) stellt sich der Glibb nicht hin
local SCHWUNG_DAUER = 0.32 -- Sekunden für einen Schwung
local HIEB_SPERRE = 0.3 -- der eigene Glibb schwingt höchstens so oft (mit besserem Werkzeug; sonst seltener)

local NAEHE_HIEB = 80 -- Studs: weiter weg keine Hieb-Effekte
local NAEHE_KLANG_HIEB = 40 -- Studs: fremde Hiebe nur so weit hören
local NAEHE_FALL = 60 -- Studs: weiter weg keine Fall-Animation und kein Fall-Klang
local KLANG_FREMD_PAUSE = 0.25 -- Sekunden zwischen zwei fremden Hieb-Klängen (sonst wird es zu laut)
local KLANG_EIGEN_VORRANG = 0.6 -- so lange nach einem eigenen Hieb hört man fremde Hiebe nicht

local WACKEL_DAUER = 0.25
local FALL_ENDE = math.rad(88) -- so weit kippt der Baum in Phase 1
local GLEITEN = 0.3 -- Phase 2: so lange gleitet der Stamm auf seine Liegelage
local STAMM_STEHEND = Vector3.new(10.5, 1.6, 1.6) -- Größe des stehenden Stamms (Maßstab 1)
local STAMM_LIEGEND = Vector3.new(9, 1.5, 1.5) -- Größe des liegenden Stamms (wie HolzJob.luau)
local MAX_EFFEKTE = 60 -- höchstens so viele Splitter und Kugeln gleichzeitig
local MAX_UMRISSE = 2 -- Highlights sind teuer: höchstens Baum und Stamm
local ABHOL_ANIM = 0.6 -- Sekunden: so lange schrumpft ein abgeholter Stamm (HolzJob löscht ihn nach 0,7 s)
local NAEHE_ABHOLEN = 60 -- Studs: weiter weg kein Abhol-Effekt (wie NAEHE_FALL)

local FARBE_SPLITTER = Color3.fromRGB(226, 190, 140)
local FARBE_STAUB = Color3.fromRGB(200, 180, 150)
local FARBE_UMRISS = Color3.fromRGB(255, 140, 40)
local FARBE_FUNKE = Color3.fromRGB(255, 236, 150)
local KRONEN_GRUEN = {
	Color3.fromRGB(122, 192, 118),
	Color3.fromRGB(100, 172, 112),
	Color3.fromRGB(150, 206, 112),
}

---------------------------------------------------------------- Kleine Helfer

local spieler = Players.LocalPlayer

-- So oft schwingt der eigene Glibb höchstens: die Pause des eigenen Werkzeugs (Config.Werkzeuge.Axt, Stufe im
-- Spieler-Attribut Werkzeug_Axt), mindestens HIEB_SPERRE. Schnellere Hiebe zählt der Server ohnehin nicht.
local function hiebSperre(): number
	local w = (Config :: any).Werkzeuge
	local liste = if type(w) == "table" then w.Axt else nil
	if type(liste) ~= "table" then
		return HIEB_SPERRE
	end
	local stufe = spieler:GetAttribute("Werkzeug_Axt")
	local eintrag = liste[(if type(stufe) == "number" then math.floor(stufe) else 0) + 1] or liste[1]
	local pause = if type(eintrag) == "table" then eintrag.pause else nil
	return if type(pause) == "number" and pause == pause then math.max(HIEB_SPERRE, pause) else HIEB_SPERRE
end
local effektOrdner: Folder? = nil

-- Ordner für alle lokalen Effekt-Teile (workspace.HolzEffekte)
local function ordner(): Folder
	local f = effektOrdner
	if f and f.Parent then
		return f
	end
	local neu = Instance.new("Folder")
	neu.Name = "HolzEffekte"
	neu.Parent = Workspace
	effektOrdner = neu
	return neu
end

local function zahl(x: any, standard: number): number
	return if type(x) == "number" and x == x and math.abs(x) ~= math.huge then x else standard
end

-- Config.Holz.FallDauer bei jedem Gebrauch lesen (die Sim kürzt Zeiten zur Laufzeit)
local function fallDauer(): number
	local h = (Config :: any).Holz
	return math.max(0.2, zahl(if type(h) == "table" then h.FallDauer else nil, 1.4))
end

local function serverZeit(): number
	local ok, t = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return if ok and type(t) == "number" then t else os.clock()
end

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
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

---------------------------------------------------------------- Effekt-Teile (Splitter, Kugeln, Staub)

type Effekt = {
	teil: BasePart,
	start: number,
	dauer: number,
	von: Vector3,
	tempo: Vector3,
	schwer: number, -- Schwerkraft (Studs/s²)
	groesse: Vector3,
	schrumpfen: boolean,
}
local effekte: { Effekt } = {}

local starteSchleife: () -> () -- weiter unten (eine RenderStepped-Verbindung für alles)

local function effekt(
	form: Enum.PartType,
	groesse: Vector3,
	farbe: Color3,
	pos: Vector3,
	tempo: Vector3,
	dauer: number,
	schwer: number,
	schrumpfen: boolean
)
	if #effekte >= MAX_EFFEKTE then
		return
	end
	local p = Instance.new("Part")
	p.Name = "HolzEffekt"
	p.Shape = form
	p.Size = groesse
	p.Color = farbe
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.CFrame = CFrame.new(pos) * CFrame.Angles(math.random() * 3, math.random() * 3, 0)
	p.Parent = ordner()
	Debris:AddItem(p, dauer + 2) -- Sicherheitsnetz, falls die Schleife einmal nicht weiterläuft
	table.insert(effekte, {
		teil = p,
		start = os.clock(),
		dauer = dauer,
		von = pos,
		tempo = tempo,
		schwer = schwer,
		groesse = groesse,
		schrumpfen = schrumpfen,
	})
	starteSchleife()
end

-- Holzsplitter an der Hiebstelle, fliegen in einer Parabel zum Hacker hin und verblassen
local function splitter(pos: Vector3, zumHacker: Vector3)
	for _ = 1, 4 do
		local seitlich = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * 6
		local tempo = zumHacker * (5 + math.random() * 4) + seitlich + Vector3.new(0, 7 + math.random() * 4, 0)
		effekt(Enum.PartType.Block, Vector3.new(0.25, 0.15, 0.1), FARBE_SPLITTER, pos, tempo, 0.5, 40, false)
	end
end

-- Grüne Kugeln, die auseinanderfliegen und schrumpfen (Krone zerstiebt, Nachwachs-Plopp)
local function gruenPuff(mitte: Vector3, anzahl: number, weite: number, dauer: number)
	for i = 1, anzahl do
		local w = (i / anzahl) * math.pi * 2 + math.random() * 0.6
		local richtung = Vector3.new(math.cos(w), 0.4 + math.random() * 0.6, math.sin(w))
		local d = 1 + math.random() * 0.6
		local farbe = KRONEN_GRUEN[(i % #KRONEN_GRUEN) + 1]
		effekt(Enum.PartType.Ball, Vector3.new(d, d, d), farbe, mitte, richtung * weite, dauer, 0, true)
	end
end

-- Staubkugeln am Boden entlang der Liegestrecke des Stamms
local function staub(liege: CFrame)
	local d = flach(liege.RightVector)
	d = if d.Magnitude > 1e-3 then d.Unit else Vector3.xAxis
	for i = 1, 5 do
		local pos = liege.Position + d * ((i - 3) * 2) - Vector3.new(0, 0.5, 0)
		local tempo = Vector3.new(math.random() - 0.5, 1.5 + math.random(), math.random() - 0.5) * 2
		effekt(Enum.PartType.Ball, Vector3.new(1.2, 1.2, 1.2), FARBE_STAUB, pos, tempo, 0.6, 0, true)
	end
end

-- Kleine gelbe Funken, die aufsteigen und schrumpfen (Stämme werden abgeholt)
local function funken(pos: Vector3)
	for i = 1, 6 do
		local w = (i / 6) * math.pi * 2
		local tempo = Vector3.new(math.cos(w) * 1.5, 6 + math.random() * 2, math.sin(w) * 1.5)
		effekt(Enum.PartType.Ball, Vector3.new(0.35, 0.35, 0.35), FARBE_FUNKE, pos, tempo, 0.6, 0, true)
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
	local pos = e.von + e.tempo * t - Vector3.new(0, 0.5 * e.schwer * t * t, 0)
	if e.schrumpfen then
		e.teil.Size = e.groesse * math.max(0.05, 1 - u)
	end
	e.teil.Transparency = u * u -- verblasst gegen Ende schneller
	return CFrame.new(pos) * e.teil.CFrame.Rotation
end

---------------------------------------------------------------- Arm-Schwung (RightShoulder)
-- Der Animator schreibt Motor6D.Transform jedes Bild neu (Laufen, Stehen). PreSimulation läuft danach,
-- darum drehen wir dort den Arm zusätzlich. Schreibt der Animator nichts (der Wert ist noch unserer
-- vom letzten Bild), rechnen wir von der gemerkten Lage vor dem Schwung, damit sich nichts aufsummiert.

type Schwung = {
	motor: Motor6D,
	figur: Model,
	start: number,
	basis: CFrame, -- Transform ohne unseren Schwung
	geschrieben: CFrame?, -- was wir zuletzt geschrieben haben
}
local schwuenge: { [Model]: Schwung } = {}
local schwungVerbindung: RBXScriptConnection? = nil
local letzterEigenerSchwung = -math.huge

local function gleich(a: CFrame, b: CFrame): boolean
	return (a.Position - b.Position).Magnitude < 1e-4
		and (a.LookVector - b.LookVector).Magnitude < 1e-4
		and (a.UpVector - b.UpVector).Magnitude < 1e-4
end

local function weich(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- Arm-Lage zum Fortschritt u (0..1): ausholen bis 0,45, zuschlagen bis 0,75 (Treffer bei Drehung 0, etwa
-- bei 0,73), nachschwingen und zurück bis 1. CFrame.Angles(w, 0, 0) hebt den hängenden Arm nach vorn
-- (-Z ist vorne), CFrame.Angles(0, d, 0) davor dreht ihn um die senkrechte Achse (+ = nach links).
local function armLage(u: number): CFrame
	local neigung, drehung
	if u < 0.45 then
		local x = weich(u / 0.45)
		neigung, drehung = Axt.ARM_NEIGUNG * x, ARM_AUSHOLEN * x
	elseif u < 0.75 then
		local x = (u - 0.45) / 0.3
		neigung, drehung = Axt.ARM_NEIGUNG, ARM_AUSHOLEN + (ARM_NACH - ARM_AUSHOLEN) * x * x -- schneller werdend
	else
		local x = weich((u - 0.75) / 0.25)
		neigung, drehung = Axt.ARM_NEIGUNG * (1 - x), ARM_NACH * (1 - x)
	end
	return CFrame.Angles(0, drehung, 0) * CFrame.Angles(neigung, 0, 0)
end

local function schwungEnde(figur: Model, s: Schwung)
	local g = s.geschrieben
	if g and s.motor.Parent and gleich(s.motor.Transform, g) then
		s.motor.Transform = s.basis -- unseren Schwung wieder wegnehmen
	end
	schwuenge[figur] = nil
end

local function schwungSchritt()
	local jetzt = os.clock()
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
		local neu = armLage(u) * basis
		s.motor.Transform = neu
		s.geschrieben = neu
	end
end

---------------------------------------------------------------- Handgelenk: Axt in der Faust drehen
-- Beim Schwung dreht die Axt von der Ruhe-Lage (Axt.GRIFF_RUHE, Stiel steil hoch) in die Hieb-Lage
-- (Axt.GRIFF_HIEB, Schneide führt den Schlag) und kurz nach dem Schwung zurück. Wir setzen dafür nur
-- AxtWeld.C0 auf dem eigenen Bildschirm (reine Optik wie Motor6D.Transform), nie ein CFrame an der Figur.
-- Der Server bekommt davon nichts mit, seine C0 bleibt die Ruhe-Lage.

local AXT_DREHEN = 0.1 -- Sekunden: so schnell dreht die Axt in die Hieb-Lage
local AXT_HALTEN = 0.1 -- so lange bleibt sie nach dem Schwung in der Hieb-Lage (kurz, sonst wirkt sie steif)
local AXT_ZURUECK = 0.25 -- so lange dreht sie danach zurück

type AxtDreh = {
	weld: Weld,
	hand: BasePart,
	basis: CFrame, -- C0 vom Server (Ruhe-Lage)
	geschrieben: CFrame?, -- was wir zuletzt geschrieben haben
	start: number, -- os.clock() beim Start der Drehung
}
local axtDrehungen: { [Model]: AxtDreh } = {}

-- Der Weld der Axt, solange sie in der rechten Hand hängt (sonst nil: auf dem Rücken nichts drehen)
local function axtWeldVon(figur: Model): (Weld?, BasePart?)
	local axt = figur:FindFirstChild("HolzAxt")
	local stiel = axt and axt:FindFirstChild("Stiel")
	local w = stiel and stiel:FindFirstChild("AxtWeld")
	local hand = figur:FindFirstChild("RightHand")
	if w and w:IsA("Weld") and hand and hand:IsA("BasePart") and w.Part0 == hand then
		return w, hand
	end
	return nil, nil
end

-- Wie weit gedreht (0 = Ruhe, 1 = Hieb), Zeit t seit dem Start:
-- 0 … 0,1 s hindrehen, bis 0,42 s halten (Schwung 0,32 s + 0,1 s), bis 0,67 s zurückdrehen
local function axtWert(d: AxtDreh, jetzt: number): number
	local t = jetzt - d.start
	if t < AXT_DREHEN then
		return t / AXT_DREHEN
	end
	t -= SCHWUNG_DAUER + AXT_HALTEN -- das Hindrehen läuft schon während des Schwungs
	if t < 0 then
		return 1
	end
	return 1 - t / AXT_ZURUECK
end

local function axtEnde(figur: Model, d: AxtDreh)
	local g = d.geschrieben
	if g and d.weld.Parent and gleich(d.weld.C0, g) then
		d.weld.C0 = d.basis -- Server-Lage wiederherstellen (nur, wenn der Server nichts Neues gesetzt hat)
	end
	axtDrehungen[figur] = nil
end

local function axtSchritt()
	local jetzt = os.clock()
	for figur, d in axtDrehungen do
		local w = d.weld
		local ist = w.C0
		-- Hat der Server umgehängt (Rücken, neue Lage) oder ist die Axt weg: nicht mehr anfassen
		local g = d.geschrieben
		local fremd = not (gleich(ist, d.basis) or (g ~= nil and gleich(ist, g)))
		if not w.Parent or w.Part0 ~= d.hand or fremd then
			axtDrehungen[figur] = nil -- gehört jetzt dem Server: nichts zurückschreiben
			continue
		end
		if figur:GetAttribute("Ragdoll") == true then
			axtEnde(figur, d) -- umgeplumpst: sofort zurück in die Ruhe-Lage
			continue
		end
		local a = axtWert(d, jetzt)
		-- a = 0 gibt es auch ganz am Anfang (im selben Bild wie der Hieb): dann noch nicht aufhören
		if a <= 0 and jetzt - d.start > AXT_DREHEN then
			axtEnde(figur, d)
			continue
		end
		a = math.clamp(a, 0, 1)
		local neu = Axt.zwischenC0(d.basis, a * a * (3 - 2 * a)) -- weich an- und auslaufen
		w.C0 = neu
		d.geschrieben = neu
	end
end

-- Handgelenk-Drehung für einen neuen Schwung starten oder (läuft sie noch) ohne Sprung weiterführen
local function axtDrehen(figur: Model)
	local w, hand = axtWeldVon(figur)
	if not w or not hand then
		return
	end
	local jetzt = os.clock()
	local d = axtDrehungen[figur]
	if d and d.weld == w then
		-- läuft noch: beim aktuellen Wert weitermachen (Start so zurückrechnen, dass nichts springt)
		local a = math.clamp(axtWert(d, jetzt), 0, 1)
		d.start = jetzt - a * AXT_DREHEN
	else
		axtDrehungen[figur] = { weld = w, hand = hand, basis = w.C0, geschrieben = nil, start = jetzt }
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

-- Schwung für eine Figur mit Axt starten (nicht, wenn sie gerade umgeplumpst ist)
local function schwinge(figur: Model?)
	if not figur or figur:GetAttribute("HolzAxt") ~= true or figur:GetAttribute("Ragdoll") == true then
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
	schwuenge[figur] = { motor = motor, figur = figur, start = os.clock(), basis = motor.Transform, geschrieben = nil }
	axtDrehen(figur)
	if not schwungVerbindung then
		schwungVerbindung = RunService.PreSimulation:Connect(function()
			local ok, fehler = pcall(schwungSchritt)
			if not ok then
				warn("[Holzfaeller] Schwung: " .. tostring(fehler))
				for f, s in schwuenge do
					schwungEnde(f, s)
				end
			end
			local okAxt, fehlerAxt = pcall(axtSchritt)
			if not okAxt then
				warn("[Holzfaeller] Axt drehen: " .. tostring(fehlerAxt))
				for f, d in axtDrehungen do
					axtEnde(f, d)
				end
			end
			-- Erst abschalten, wenn weder Arm noch Axt mehr etwas zu tun haben
			if next(schwuenge) == nil and next(axtDrehungen) == nil and schwungVerbindung then
				schwungVerbindung:Disconnect()
				schwungVerbindung = nil
			end
		end)
	end
end

-- Eigener Druck auf "Hacken": sofort schwingen (höchstens alle HIEB_SPERRE Sekunden)
local function eigenerHieb(): boolean
	local jetzt = os.clock()
	if jetzt - letzterEigenerSchwung < hiebSperre() then
		return false
	end
	local figur = spieler.Character
	if figur and figur:GetAttribute("HolzAxt") == true and figur:GetAttribute("Ragdoll") ~= true then
		letzterEigenerSchwung = jetzt
		schwinge(figur)
		return true
	end
	return false
end

---------------------------------------------------------------- Bäume: eine Animations-Lage pro Baum

type BaumAnim = {
	modell: Model,
	teile: { BasePart }, -- alle Teile außer Wurzel und Markierung
	ruhe: { CFrame }, -- Ruhe-Lagen der Teile (gleiche Reihenfolge), nur gelesen, wenn art == "ruhig"
	art: "ruhig" | "wackelt" | "faellt",
	fertig: boolean, -- Fall vorbei: der Stamm bleibt liegen, bis der Server das Modell austauscht
	start: number, -- os.clock() beim Start des Wackelns
	achse: Vector3, -- Dreh-Achse (Wackeln oder Fall)
	gelenk: Vector3, -- Drehpunkt (Basis)
	hiebe: number,
	massstab: number,
	fallStart: number, -- Serverzeit
	dauer: number, -- FallDauer
	liege: CFrame, -- LiegeCFrame
	stammGroesse: Vector3,
	gerummst: boolean,
	verbindungen: { RBXScriptConnection },
}
local anims: { [Model]: BaumAnim } = {}
local letzterFremderKlang = -math.huge
local letzterEigenerKlang = -math.huge

local pruefeUmrisse: () -> () -- weiter unten

local function basisVon(m: Model): Vector3
	local b = m:GetAttribute("Basis")
	return if typeof(b) == "Vector3" then b else m:GetPivot().Position
end

-- Ruhe-Lagen neu lesen (beim Ankommen und wenn der Server die Größe geändert hat), nie mitten im Wackeln
local function leseRuhe(a: BaumAnim)
	if a.art ~= "ruhig" then
		return
	end
	local teile, ruhe = {}, {}
	for _, k in a.modell:GetChildren() do
		if k:IsA("BasePart") and k.Name ~= "Wurzel" and k.Name ~= "Markierung" then
			table.insert(teile, k)
			table.insert(ruhe, k.CFrame)
		end
	end
	a.teile, a.ruhe = teile, ruhe
end

local function teilMitName(a: BaumAnim, name: string): (BasePart?, number)
	for i, p in a.teile do
		if p.Name == name then
			return p, i
		end
	end
	return nil, 0
end

-- Hiebe ist gestiegen: Arm-Schwung des Hackers, Wackeln, Splitter, Klang
local function beiHieb(a: BaumAnim)
	local m = a.modell
	local neu = zahl(m:GetAttribute("Hiebe"), 0)
	local alt = a.hiebe
	a.hiebe = neu
	if neu <= alt then
		return -- zurückgesetzt (Baum wieder frei) oder unverändert
	end
	-- Beim 6. Hieb steht oft schon "Faellt" da (der Server setzt beides im selben Schritt)
	local zustand = m:GetAttribute("Zustand")
	if zustand ~= "Reserviert" and zustand ~= "Faellt" then
		return
	end
	local basis = basisVon(m)
	local abstand = naehe(basis)
	if abstand >= NAEHE_HIEB then
		return
	end
	-- Wer zuletzt gehackt hat (in einer Gruppe kann das ein Helfer sein), sonst der Besitzer
	local hacker = spielerMitId(m:GetAttribute("LetzterHauer") or m:GetAttribute("Besitzer"))
	local figur = hacker and hacker.Character
	local eigen = hacker == spieler
	if eigen then
		-- Der eigene Schwung lief schon beim Drücken; nur nachholen, wenn er älter ist
		if os.clock() - letzterEigenerSchwung >= hiebSperre() then
			letzterEigenerSchwung = os.clock()
			schwinge(figur)
		end
	else
		schwinge(figur)
	end
	local wurzel = wurzelVon(figur) or eigeneWurzel()
	local zum = if wurzel then flach(wurzel.Position - basis) else Vector3.zero
	zum = if zum.Magnitude > 0.1 then zum.Unit else Vector3.xAxis
	if zustand == "Reserviert" and a.art ~= "faellt" and #a.teile > 0 then
		-- Wackeln quer zur Hiebrichtung; ein neuer Hieb startet einfach neu von der Ruhe-Lage
		a.art = "wackelt"
		a.start = os.clock()
		a.achse = Vector3.yAxis:Cross(-zum)
		a.gelenk = basis
		starteSchleife()
	end
	splitter(basis + Vector3.new(0, 2.2, 0) + zum * 0.8, zum)
	-- Eigene Hiebe immer; fremde nur in der Nähe, gedrosselt und nicht, während man selbst hackt
	local jetzt = os.clock()
	if eigen then
		letzterEigenerKlang = jetzt
		Klaenge.spiele("HolzHieb", neu)
	elseif
		abstand < NAEHE_KLANG_HIEB
		and jetzt - letzterFremderKlang >= KLANG_FREMD_PAUSE
		and jetzt - letzterEigenerKlang >= KLANG_EIGEN_VORRANG
	then
		letzterFremderKlang = jetzt
		Klaenge.spiele("HolzHieb", neu)
	end
end

-- Zustand ist "Faellt": Fall von der Ruhe-Lage aus starten (bricht ein Wackeln ab)
local function beiFall(a: BaumAnim)
	if a.art == "faellt" then
		return
	end
	local m = a.modell
	local start, grad, liege =
		m:GetAttribute("FallStart"), m:GetAttribute("FallRichtung"), m:GetAttribute("LiegeCFrame")
	if type(start) ~= "number" or type(grad) ~= "number" or typeof(liege) ~= "CFrame" then
		return
	end
	local dauer = fallDauer()
	if serverZeit() - start > dauer + 0.35 then
		return -- zu spät angekommen: der Server tauscht den Baum gleich aus
	end
	local basis = basisVon(m)
	if naehe(basis) > NAEHE_FALL or #a.teile == 0 then
		return -- weit weg: keine Animation, die Teile bleiben stehen
	end
	local w = math.rad(grad)
	local d = Vector3.new(math.cos(w), 0, math.sin(w))
	local stamm = teilMitName(a, "Stamm")
	a.art = "faellt"
	a.fertig = false
	a.achse = Vector3.yAxis:Cross(d) -- so kippt die Spitze nach d
	a.gelenk = basis + Vector3.new(0, 0.3, 0)
	a.fallStart = start
	a.dauer = dauer
	a.liege = liege
	a.stammGroesse = if stamm then stamm.Size else STAMM_STEHEND
	a.gerummst = false
	Klaenge.spiele("HolzKnarz")
	starteSchleife()
end

local function dreh(a: BaumAnim, winkel: number): CFrame
	return CFrame.new(a.gelenk) * CFrame.fromAxisAngle(a.achse, winkel) * CFrame.new(-a.gelenk)
end

-- Aufschlag (einmal): Rumms, die Krone zerstiebt in grüne Kugeln, Staub entlang des Stamms
local function aufschlag(a: BaumAnim)
	a.gerummst = true
	Klaenge.spiele("HolzRumms")
	local kronen = {}
	for _, p in a.teile do
		if string.sub(p.Name, 1, 5) == "Krone" then
			table.insert(kronen, p)
		end
	end
	for i, k in kronen do
		setzeSicher(k, "LocalTransparencyModifier", 1)
		gruenPuff(k.Position, if i == 1 then 4 else 2, 7, 0.6)
	end
	staub(a.liege)
end

-- Ein Bild eines animierten Baums: hängt bewegte Teile und Lagen an (für einen BulkMoveTo-Aufruf).
-- Gibt false zurück, wenn die Animation zu Ende ist.
local function baumSchritt(a: BaumAnim, jetzt: number, sJetzt: number, teile: { BasePart }, lagen: { CFrame }): boolean
	if a.art == "wackelt" then
		local t = jetzt - a.start
		local f = CFrame.identity
		if t < WACKEL_DAUER then
			f = dreh(a, 0.06 * math.sin(t * 40) * (1 - t / WACKEL_DAUER))
		end
		for i, p in a.teile do
			if p.Parent then
				table.insert(teile, p)
				table.insert(lagen, f * a.ruhe[i])
			end
		end
		if t >= WACKEL_DAUER then
			a.art = "ruhig" -- zurück auf die Ruhe-Lage (oben schon gesetzt)
			return false
		end
		return true
	elseif a.art ~= "faellt" or a.fertig then
		return false
	end

	local t = math.max(0, sJetzt - a.fallStart)
	local T = a.dauer
	if t < T then
		-- Phase 1: kippen, erst langsam, dann schnell (alle Teile außer der Wurzel)
		local f = dreh(a, FALL_ENDE * (t / T) ^ 2)
		for i, p in a.teile do
			if p.Parent then
				table.insert(teile, p)
				table.insert(lagen, f * a.ruhe[i])
			end
		end
		return true
	end
	-- Phase 2: der Stamm gleitet genau auf LiegeCFrame und federt dabei kurz hoch
	if not a.gerummst then
		aufschlag(a)
	end
	local stamm, i = teilMitName(a, "Stamm")
	local u = math.min((t - T) / GLEITEN, 1)
	local e = 1 - (1 - u) ^ 2
	if stamm and stamm.Parent then
		local von = dreh(a, FALL_ENDE) * a.ruhe[i]
		local cf = von:Lerp(a.liege, e) + Vector3.new(0, 0.25 * math.sin(u * math.pi), 0)
		-- Die Größe ändert sich nur hier auf dem Bildschirm (der Server legt gleich den echten Stamm hin)
		stamm.Size = a.stammGroesse:Lerp(STAMM_LIEGEND, e)
		table.insert(teile, stamm)
		table.insert(lagen, cf)
	end
	if u >= 1 then
		a.fertig = true -- nie auf die Ruhe-Lage zurück: der Stamm bleibt liegen
		return false
	end
	return true
end

---------------------------------------------------------------- Holzplatz: abgeholte Stämme schrumpfen
-- Der Server setzt am Stapel-Stamm (Tag HolzStapel) das Attribut Abholen und löscht ihn 0,7 s später.
-- Hier schrumpft er bis dahin zur Mitte, ohne sich zu bewegen (nur lokal, wie der Baum-Fall). So bleibt er
-- immer in seinem alten Platz und schiebt sich nie in einen Nachbarn; der Server lässt Stämme darüber sofort
-- nachrutschen.

type Abholung = {
	modell: Model,
	start: number, -- os.clock() beim Start (zurückgerechnet, falls er später einströmt)
	mitte: CFrame, -- Lage des Holzes beim Start
	teile: { BasePart },
	groessen: { Vector3 }, -- Größen beim Start
	rel: { CFrame }, -- Lagen der Teile relativ zur Mitte
}
local abholungen: { [Model]: Abholung } = {}
local stapelVerbindungen: { [Instance]: { RBXScriptConnection } } = {}
local letzterAbholKlang = -math.huge

-- Ein Bild weiter: false = fertig (Teile lokal ausgeblendet, bis der Server sie löscht)
local function abholSchritt(a: Abholung, jetzt: number, teile: { BasePart }, lagen: { CFrame }): boolean
	local u = (jetzt - a.start) / ABHOL_ANIM
	if u >= 1 or not a.modell.Parent then
		for _, p in a.teile do
			setzeSicher(p, "LocalTransparencyModifier", 1)
		end
		return false
	end
	local k = math.max(0.05, 1 - u * u) -- erst langsam, dann schnell kleiner
	for i, p in a.teile do
		setzeSicher(p, "Size", a.groessen[i] * k)
		table.insert(teile, p)
		table.insert(lagen, a.mitte * CFrame.new(a.rel[i].Position * k) * a.rel[i].Rotation)
	end
	return true
end

local function beiAbholen(m: Model)
	if abholungen[m] then
		return
	end
	local holz = m:FindFirstChild("Holz")
	local start = m:GetAttribute("Abholen")
	if not holz or not holz:IsA("BasePart") or type(start) ~= "number" then
		return
	end
	local schon = math.max(0, serverZeit() - start)
	if schon >= ABHOL_ANIM or naehe(holz.Position) > NAEHE_ABHOLEN then
		return -- zu spät eingeströmt oder zu weit weg: der Server löscht ihn gleich ohnehin
	end
	local a: Abholung =
		{ modell = m, start = os.clock() - schon, mitte = holz.CFrame, teile = {}, groessen = {}, rel = {} }
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			table.insert(a.teile, p)
			table.insert(a.groessen, p.Size)
			table.insert(a.rel, a.mitte:ToObjectSpace(p.CFrame))
		end
	end
	abholungen[m] = a
	staub(a.mitte)
	funken(a.mitte.Position + Vector3.new(0, 0.5, 0))
	-- ein Klang für alle Stämme eines Auftrags, nur in Hörweite
	if os.clock() - letzterAbholKlang > 0.3 and naehe(holz.Position) < NAEHE_KLANG_HIEB then
		letzterAbholKlang = os.clock()
		Klaenge.spiele("StapelWeg")
	end
	starteSchleife()
end

-- Platz geändert (nachgerutscht): kleiner Staub-Puff am neuen Platz
local function beiPlatz(m: Model)
	local holz = m:FindFirstChild("Holz")
	if holz and holz:IsA("BasePart") and m:GetAttribute("Abholen") == nil and naehe(holz.Position) < NAEHE_ABHOLEN then
		staub(holz.CFrame)
	end
end

local function neuerStapelStamm(inst: Instance)
	if stapelVerbindungen[inst] or not inst:IsA("Model") then
		return
	end
	local m = inst :: Model
	stapelVerbindungen[m] = {
		m:GetAttributeChangedSignal("Abholen"):Connect(function()
			beiAbholen(m)
		end),
		m:GetAttributeChangedSignal("Platz"):Connect(function()
			beiPlatz(m)
		end),
	}
	if m:GetAttribute("Abholen") ~= nil then
		beiAbholen(m)
	end
end

local function stapelStammWeg(inst: Instance)
	for _, v in stapelVerbindungen[inst] or {} do
		v:Disconnect()
	end
	stapelVerbindungen[inst] = nil
	abholungen[inst :: any] = nil
end

---------------------------------------------------------------- Eine Schleife pro Bild (nur solange etwas läuft)

local schleife: RBXScriptConnection? = nil

local function bild()
	local jetzt = os.clock()
	local sJetzt = serverZeit()
	local teile: { BasePart } = {}
	local lagen: { CFrame } = {}
	local laeuft = false
	for _, a in anims do
		if a.art ~= "ruhig" and not a.fertig then
			local ok, weiter = pcall(baumSchritt, a, jetzt, sJetzt, teile, lagen)
			if not ok then
				warn("[Holzfaeller] Baum: " .. tostring(weiter))
				a.fertig = true
			elseif weiter then
				laeuft = true
			end
		end
	end
	for m, a in abholungen do
		local ok, weiter = pcall(abholSchritt, a, jetzt, teile, lagen)
		if not ok then
			warn("[Holzfaeller] Abholen: " .. tostring(weiter))
			abholungen[m] = nil
		elseif not weiter then
			abholungen[m] = nil
		else
			laeuft = true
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
	schleife = RunService.RenderStepped:Connect(function()
		local ok, fehler = pcall(bild)
		if not ok then
			warn("[Holzfaeller] " .. tostring(fehler))
		end
	end)
end

---------------------------------------------------------------- Bäume kommen und gehen (Streaming)

local function vergiss(m: Instance)
	local a = anims[m :: any]
	if not a then
		return
	end
	for _, v in a.verbindungen do
		v:Disconnect()
	end
	anims[m :: any] = nil
	pruefeUmrisse()
end

-- Nachwachsen: neue Größe, neue Ruhe-Lagen, kleiner grüner Plopp an der Krone
local function beiMassstab(a: BaumAnim)
	local neu = zahl(a.modell:GetAttribute("Massstab"), 1)
	local alt = a.massstab
	a.massstab = neu
	leseRuhe(a)
	if neu > alt then
		local krone = teilMitName(a, "Krone1")
		if krone and naehe(krone.Position) < NAEHE_FALL then
			gruenPuff(krone.Position, 4, 4, 0.3)
		end
	end
end

local function neuerBaum(inst: Instance)
	if not inst:IsA("Model") or anims[inst] then
		return
	end
	local m = inst :: Model
	local a: BaumAnim = {
		modell = m,
		teile = {},
		ruhe = {},
		art = "ruhig",
		fertig = false,
		start = 0,
		achse = Vector3.xAxis,
		gelenk = Vector3.zero,
		hiebe = zahl(m:GetAttribute("Hiebe"), 0),
		massstab = zahl(m:GetAttribute("Massstab"), 1),
		fallStart = 0,
		dauer = 1.4,
		liege = CFrame.identity,
		stammGroesse = STAMM_STEHEND,
		gerummst = false,
		verbindungen = {},
	}
	anims[m] = a
	leseRuhe(a)
	local function sicher(fn: (BaumAnim) -> ())
		return function()
			local ok, fehler = pcall(fn, a)
			if not ok then
				warn("[Holzfaeller] " .. tostring(fehler))
			end
		end
	end
	local v = a.verbindungen
	table.insert(v, m:GetAttributeChangedSignal("Hiebe"):Connect(sicher(beiHieb)))
	table.insert(v, m:GetAttributeChangedSignal("Massstab"):Connect(sicher(beiMassstab)))
	table.insert(
		v,
		m:GetAttributeChangedSignal("Zustand"):Connect(sicher(function(b: BaumAnim)
			if b.modell:GetAttribute("Zustand") == "Faellt" then
				beiFall(b)
			end
			pruefeUmrisse()
		end))
	)
	table.insert(
		v,
		m:GetAttributeChangedSignal("Besitzer"):Connect(function()
			pruefeUmrisse()
		end)
	)
	-- Teile, die später einströmen, gehören auch dazu (nur in Ruhe)
	table.insert(v, m.ChildAdded:Connect(sicher(leseRuhe)))
	table.insert(
		v,
		m.AncestryChanged:Connect(function()
			if not m:IsDescendantOf(Workspace) then
				vergiss(m)
			end
		end)
	)
	if m:GetAttribute("Zustand") == "Faellt" then
		beiFall(a)
	end
	pruefeUmrisse()
end

---------------------------------------------------------------- Eigener Baum und eigener Stamm: oranger Umriss

local umrisse: { [Model]: Highlight } = {}

pruefeUmrisse = function()
	local soll: { Model } = {}
	for m in anims do
		if m:GetAttribute("Besitzer") == spieler.UserId and m:GetAttribute("Zustand") == "Reserviert" then
			table.insert(soll, m)
			break
		end
	end
	-- Der eigene Stamm nur, solange er irgendwo liegt (nicht auf der Schulter einer Figur)
	for _, s in CollectionService:GetTagged(TAG_STAMM) do
		if
			s:IsA("Model")
			and s:GetAttribute("Besitzer") == spieler.UserId
			and s:IsDescendantOf(Workspace)
			and Players:GetPlayerFromCharacter(s.Parent) == nil
		then
			table.insert(soll, s)
			break
		end
	end
	for m, h in umrisse do
		if not table.find(soll, m) or h.Parent ~= m then
			h:Destroy()
			umrisse[m] = nil
		end
	end
	for i, m in soll do
		if i <= MAX_UMRISSE and not umrisse[m] then
			local h = Instance.new("Highlight")
			h.Name = "HolzUmriss"
			h.FillTransparency = 1
			h.OutlineColor = FARBE_UMRISS
			h.OutlineTransparency = 0
			h.DepthMode = Enum.HighlightDepthMode.Occluded
			h.Parent = m
			umrisse[m] = h
		end
	end
end

-- Stämme beobachten: aufgehoben (Parent = Figur), hingelegt oder weg
local stammVerbindungen: { [Instance]: RBXScriptConnection } = {}

local function stammWeg(s: Instance)
	local v = stammVerbindungen[s]
	if v then
		v:Disconnect()
		stammVerbindungen[s] = nil
	end
	pruefeUmrisse()
end

local function neuerStamm(s: Instance)
	if stammVerbindungen[s] then
		return
	end
	stammVerbindungen[s] = s.AncestryChanged:Connect(function()
		if s:IsDescendantOf(game) then
			pruefeUmrisse()
		else
			stammWeg(s)
		end
	end)
	pruefeUmrisse()
end

---------------------------------------------------------------- "Stamm abladen" nur beim Tragen
-- Ohne Stamm ist der Prompt hier unerreichbar (MaxActivationDistance 0), damit er "Hacken" und
-- "Stamm tragen" nie verdeckt. Enabled gehört Hud.luau (NurBeiJob), das fassen wir nicht an.

local ablageVerbindungen: { [Instance]: RBXScriptConnection } = {}

local function abladenPruefen()
	local traegt = spieler:GetAttribute("HolzTraegt") == true
	for _, teil in CollectionService:GetTagged(TAG_ABLAGE) do
		local p = teil:FindFirstChild("AbladenPrompt")
		if p and p:IsA("ProximityPrompt") then
			local weite = if traegt then 11 else 0
			if p.MaxActivationDistance ~= weite then
				p.MaxActivationDistance = weite
			end
		end
	end
end

local function neueAblage(teil: Instance)
	if ablageVerbindungen[teil] then
		return
	end
	-- Der Prompt kann nach dem Teil ankommen (Streaming)
	ablageVerbindungen[teil] = teil.ChildAdded:Connect(function(kind)
		if kind.Name == "AbladenPrompt" then
			abladenPruefen()
		end
	end)
	abladenPruefen()
end

local function ablageWeg(teil: Instance)
	local v = ablageVerbindungen[teil]
	if v then
		v:Disconnect()
		ablageVerbindungen[teil] = nil
	end
end

---------------------------------------------------------------- Vor den Baum stellen (nur der eigene Glibb)
-- Beim eigenen Hieb dreht sich der Glibb zum Baum und rückt (in höchstens SCHRITT_MAX Sekunden) so weit heran
-- oder zurück, dass die Schneide beim Treffer in der Rinde sitzt. Wo die Schneide dann ist, rechnen wir aus den
-- Gelenken der eigenen Figur (Ruhe-Lagen der Motor6D, Schulter in der Treffer-Lage): das passt für jede
-- Avatar-Größe. Der eigene Client bewegt die eigene Figur ohnehin selbst, die anderen sehen es mit.

-- Lage eines Körperteils relativ zum HumanoidRootPart in Ruhe (Part1 = Part0 · C0 · Transform · C1⁻¹),
-- nur die rechte Schulter bekommt die Transform schulter. nil, wenn die Kette nicht bis zur Wurzel reicht.
local function ruheLage(teil: BasePart, wurzel: BasePart, schulter: CFrame, tiefe: number?): CFrame?
	if teil == wurzel then
		return CFrame.identity
	end
	if (tiefe or 0) > 8 then
		return nil
	end
	for _, m in teil:GetChildren() do
		if m:IsA("Motor6D") and m.Part1 == teil and m.Part0 then
			local davor = ruheLage(m.Part0, wurzel, schulter, (tiefe or 0) + 1)
			if not davor then
				return nil
			end
			local t = if m.Name == "RightShoulder" then schulter else CFrame.identity
			return davor * m.C0 * t * m.C1:Inverse()
		end
	end
	return nil
end

-- Mitte der Schneide im Raum des HumanoidRootPart im Moment des Treffers (Arm nach vorn, Axt in Hieb-Lage)
local function schneideBeimTreffer(figur: Model, wurzel: BasePart): Vector3?
	local w, hand = axtWeldVon(figur)
	local stiel = w and w.Part1
	local axt = figur:FindFirstChild("HolzAxt")
	local schneide = axt and axt:FindFirstChild("Schneide")
	if not w or not hand or not stiel or not schneide or not schneide:IsA("BasePart") then
		return nil
	end
	local handLage = ruheLage(hand, wurzel, CFrame.Angles(Axt.ARM_NEIGUNG, 0, 0))
	if not handLage then
		return nil
	end
	-- Die Ruhe-Lage vom Server: läuft schon eine Drehung, steht in C0 gerade unser eigener Wert
	local d = axtDrehungen[figur]
	local basisC0 = if d and d.weld == w then d.basis else w.C0
	local stielLage = handLage * Axt.zwischenC0(basisC0, 1) * w.C1:Inverse()
	return stielLage * stiel.CFrame:PointToObjectSpace(schneide.Position)
end

type Schritt = { wurzel: BasePart, start: number, dauer: number, von: CFrame, nach: CFrame }
local schritt: Schritt? = nil
local schrittVerbindung: RBXScriptConnection? = nil

local function schrittEnde()
	schritt = nil
	if schrittVerbindung then
		schrittVerbindung:Disconnect()
		schrittVerbindung = nil
	end
end

local function schrittBild()
	local s = schritt
	local figur = spieler.Character
	if not s or not s.wurzel.Parent or not figur or figur:GetAttribute("Ragdoll") == true then
		schrittEnde()
		return
	end
	local x = weich((os.clock() - s.start) / s.dauer)
	local lage = s.von:Lerp(s.nach, x) -- waagrechte Lage (y = 0) und Blickrichtung
	local w = s.wurzel
	w.CFrame = CFrame.new(lage.Position.X, w.Position.Y, lage.Position.Z) * lage.Rotation
	w.AssemblyLinearVelocity = Vector3.new(0, w.AssemblyLinearVelocity.Y, 0)
	if x >= 1 then
		schrittEnde()
	end
end

local function vorDenBaum(baum: Model)
	local figur = spieler.Character
	local wurzel = wurzelVon(figur)
	local humanoid = figur and figur:FindFirstChildOfClass("Humanoid")
	if not figur or not wurzel or not humanoid or humanoid.Sit or humanoid.FloorMaterial == Enum.Material.Air then
		return
	end
	local klinge = schneideBeimTreffer(figur, wurzel)
	if not klinge then
		return
	end
	local basis = basisVon(baum)
	local zum = flach(basis - wurzel.Position)
	if zum.Magnitude > SCHRITT_WEIT or zum.Magnitude < 0.05 then
		return
	end
	local blick = CFrame.lookAt(Vector3.zero, zum.Unit)
	local radius = STAMM_RADIUS * zahl(baum:GetAttribute("Massstab"), 1) - EINSCHNITT
	local mitte = flach(basis)
	-- Schneide (waagrecht) = Wurzel + blick · klinge  und  Schneide = Stamm-Mitte - Blickrichtung · radius
	local ziel = mitte - zum.Unit * radius - blick:VectorToWorldSpace(flach(klinge))
	if (ziel - mitte).Magnitude < radius + 1 then
		return -- die Schneide reicht kaum vor den Körper: lieber stehen bleiben als in den Stamm rutschen
	end
	local von = CFrame.new(flach(wurzel.Position))
		* CFrame.lookAt(Vector3.zero, flach(wurzel.CFrame.LookVector)).Rotation
	local nach = CFrame.new(ziel) * blick
	local weg = (ziel - von.Position).Magnitude
	if weg < 0.05 and von.LookVector:Dot(nach.LookVector) > 0.999 then
		return
	end
	schritt = {
		wurzel = wurzel,
		start = os.clock(),
		dauer = math.clamp(weg / SCHRITT_TEMPO, 0.08, SCHRITT_MAX),
		von = von,
		nach = nach,
	}
	if not schrittVerbindung then
		schrittVerbindung = RunService.PreSimulation:Connect(function()
			local ok, fehler = pcall(schrittBild)
			if not ok then
				warn("[Holzfaeller] Hinstellen: " .. tostring(fehler))
				schrittEnde()
			end
		end)
	end
end

---------------------------------------------------------------- Start

local gestartet = false

local function beobachte(tag: string, dazu: (Instance) -> (), weg: (Instance) -> ())
	local function sicher(fn: (Instance) -> ())
		return function(inst: Instance)
			local ok, fehler = pcall(fn, inst)
			if not ok then
				warn("[Holzfaeller] " .. tag .. ": " .. tostring(fehler))
			end
		end
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(sicher(dazu))
	CollectionService:GetInstanceRemovedSignal(tag):Connect(sicher(weg))
	for _, inst in CollectionService:GetTagged(tag) do
		sicher(dazu)(inst)
	end
end

function Holzfaeller.start()
	if gestartet then
		return
	end
	gestartet = true
	ordner()

	beobachte(TAG_BAUM, neuerBaum, vergiss)
	beobachte(TAG_STAMM, neuerStamm, stammWeg)
	beobachte(TAG_ABLAGE, neueAblage, ablageWeg)
	beobachte(TAG_STAPEL, neuerStapelStamm, stapelStammWeg)
	spieler:GetAttributeChangedSignal("HolzTraegt"):Connect(abladenPruefen)
	abladenPruefen()

	-- Eigener Druck auf "Hacken": der Arm schwingt sofort, nicht erst, wenn der Server zurückmeldet
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, wer: Player)
		if wer == spieler and prompt.Name == "HackenPrompt" and eigenerHieb() then
			-- Prompt sitzt am Ring "Markierung" im Baum-Modell
			local baum = prompt.Parent and prompt.Parent.Parent
			if baum and baum:IsA("Model") and CollectionService:HasTag(baum, TAG_BAUM) then
				local ok, fehler = pcall(vorDenBaum, baum)
				if not ok then
					warn("[Holzfaeller] Hinstellen: " .. tostring(fehler))
				end
			end
		end
	end)
end

return Holzfaeller
