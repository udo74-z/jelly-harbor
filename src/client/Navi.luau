-- Navi: Navigation zu einem Ziel, das man auf der großen Karte gewählt hat (Karte.luau).
--
-- Was man sieht (alles nur auf dem eigenen Bildschirm):
--   * Leuchtpfeile auf dem Boden: 9 Pfeile (">") zeigen vor dir die Route entlang, ein Lauflicht
--     wandert nach vorne. Die Route kommt vom Wegfinder (Wegfinder.luau) und führt über die Straßen.
--   * Zielsäule: eine hohe, durchsichtige Leuchtsäule am Ziel (in der Nähe blendet sie aus).
--   * Zielmarke: Schild "<Name> · <Rest>" mit rundem Symbol über dem Ziel (wie die Job-Marke im Hud).
--   * Randpfeil: Ist das Ziel nicht im Bild, zeigt eine runde Minz-Blase am Rand in seine Richtung.
--   * Die Karte (Karte.luau) zeichnet die Route und den Wegpunkt; sie liest dafür Navi.zustand().
--
-- Benutzung (andere Module):
--   Navi.start()                      -- einmal aus Main.client (nie auf dem Lobby-Server)
--   Navi.setzeZiel(ziel)              -- ziel = { art = "Job"|"Ort"|"Punkt"|"JobZiel", id, name, symbol, x, z }
--   Navi.beende(grund)                -- "abgebrochen" | "angekommen" | "jobEnde"
--   Navi.ziel()                       -- das aktuelle Ziel (nicht verändern!) oder nil
--   Navi.zustand()                    -- Route und Fortschritt (nur lesen!), siehe unten bei `zustand`
--   Navi.setzeSichtbar(an)            -- alles aus- oder einblenden, das Ziel bleibt
--   Navi.meterText(studs)             -- "35 m" bzw. "1,2 km" (wie im Hud)
--
-- Art "JobZiel": Das Ziel folgt dem Job-Ziel des Servers (Attribut JobZielPos). Marke, Säule und
-- Randpfeil zeigt dann schon das Hud, Navi zeichnet nur die Route und die Leuchtpfeile.
--
-- Alles ist mit pcall geschützt: Fehlt etwas (Figur, Kamera, Wegfinder, Weltkarte), bleibt es still.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Navi = {}

local spieler = Players.LocalPlayer

----------------------------------------------------------------------
-- Einstellungen (Studs und Sekunden)
----------------------------------------------------------------------

local EINSTELLUNG = {
	Fenster = 12, -- so viele Stücke der Route vor dem aktuellen werden beim Folgen geprüft
	AbseitsZuFuss = 30, -- weiter weg von der Route gilt man als "abseits" (zu Fuß)
	AbseitsSitzend = 45, -- dasselbe im Auto oder auf einem Sitz
	AbseitsZeit = 0.8, -- so lange abseits, dann wird neu gerechnet
	NeuFruehestens = 1.5, -- frühestens nach so vielen Sekunden wieder neu rechnen
	Sprung = 60, -- springt die Figur in einem Bild weiter (Teleport, Fähre), sofort neu rechnen
	AnkunftZuFuss = 14, -- so nah (waagrecht) am Ziel ist man angekommen
	AnkunftSitzend = 22,
	ZielSprung = 3, -- JobZielPos springt weiter: sofort neu rechnen
	PfeilZahl = 9, -- Leuchtpfeile auf dem Boden
	PfeilAbstand = 8, -- Abstand der Leuchtpfeile
	PfeilVorne = 5, -- der erste Pfeil liegt so weit vor dir
	PfeilUeberBoden = 0.45, -- so hoch über dem Boden (Gras ist etwa 0,7 hoch und weich)
	PfeilBewegen = 0.5, -- erst wenn du dich so weit bewegt hast, rücken die Pfeile nach
	PfeilAusRest = 12, -- ist der Rest kürzer, gibt es keine Pfeile mehr
	PfeilLaenge = 2.6, -- Länge eines Pfeil-Arms
	PfeilWinkel = 38, -- Öffnung des ">" (Grad je Seite)
	Strahl = true, -- Pfeile per Strahl nach unten auf den echten Boden setzen
	SaeuleHoehe = 90,
	SaeuleDicke = 2.5, -- Mindestdicke, in der Ferne wird sie dicker (bis 8)
	SaeuleAus = 40, -- näher als das blendet die Säule aus
	MarkeHoehe = 6, -- die Zielmarke schwebt so hoch über dem Boden
	MarkeAus = 7, -- näher als das verschwindet die Zielmarke
	RechenZeit = 0.004, -- Sekunden Rechenzeit pro Bild beim Bau des Straßennetzes
	-- Bergwerk: Wer über Tage so viel höher steht als das Mundloch-Stück der Route (Bohlen 12,25, Decke
	-- im Vorbau 24), steht auf dem Hang darüber, nicht davor (siehe naechstesStueck)
	UeberStollen = 10,
}

-- Farben (wie im Hud, dazu Minz-Grün für die Navigation)
local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local FARBE = {
	Tinte = rgb(62, 70, 118),
	Weiss = rgb(255, 255, 255),
	Mint = rgb(140, 222, 190),
	MintHell = rgb(200, 244, 224),
	MintSatt = rgb(86, 206, 166), -- Säule und Leuchtpfeile (Neon leuchtet ohnehin heller)
	Pfirsich = rgb(255, 196, 150),
}

local SCHRIFT = Enum.Font.FredokaOne
local STUD_IN_METER = 0.28

----------------------------------------------------------------------
-- Kleine Helfer (gleicher Stil wie Hud.luau und Karte.luau)
----------------------------------------------------------------------

-- Eigenschaft setzen, deren Schreibbarkeit/Existenz nicht ganz sicher ist
local function sicher(objekt: Instance, eigenschaft: string, wert: any)
	pcall(function()
		(objekt :: any)[eigenschaft] = wert
	end)
end

-- Neues Objekt mit Eigenschaften; Parent wird zuletzt gesetzt
local function neu(klasse: string, props: { [string]: any }?, parent: Instance?): any
	local objekt = Instance.new(klasse)
	if props then
		for k, v in props do
			(objekt :: any)[k] = v
		end
	end
	if parent then
		objekt.Parent = parent
	end
	return objekt
end

local function ecken(gui: GuiObject, radius: number?)
	neu("UICorner", { CornerRadius = if radius then UDim.new(0, radius) else UDim.new(1, 0) }, gui)
end

local function kontur(gui: GuiObject, farbe: Color3, dicke: number, transparenz: number?): UIStroke
	local s = neu("UIStroke", {
		Color = farbe,
		Thickness = dicke,
		Transparency = transparenz or 0,
	}, gui)
	sicher(s, "ApplyStrokeMode", Enum.ApplyStrokeMode.Border)
	return s
end

local function verlauf(gui: GuiObject, oben: Color3, unten: Color3)
	neu("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, oben),
			ColorSequenceKeypoint.new(1, unten),
		}),
		Rotation = 90,
	}, gui)
end

local function schrift(parent: Instance, props: { [string]: any }): TextLabel
	local l = neu("TextLabel", {
		BackgroundTransparency = 1,
		Font = SCHRIFT,
		TextColor3 = FARBE.Tinte,
		TextScaled = true,
		Text = "",
	})
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

local function textBreite(text: string, groesse: number): number
	local ok, masse = pcall(function()
		return TextService:GetTextSize(text, groesse, SCHRIFT, Vector2.new(4000, 200))
	end)
	if ok and typeof(masse) == "Vector2" then
		return masse.X
	end
	return #text * groesse * 0.55
end

local function istTouchGeraet(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

-- Ist das eine echte Zahl (nicht nil, nicht NaN, nicht unendlich)?
local function istZahl(v: any): boolean
	return typeof(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function easeOutBack(k: number): number
	local c1 = 1.70158
	local c3 = c1 + 1
	return 1 + c3 * (k - 1) ^ 3 + c1 * (k - 1) ^ 2
end

-- Entfernung als Text: unter 1000 m in Metern, sonst "1,2 km" (gleiche Regel wie Hud.luau)
function Navi.meterText(studs: number): string
	if not istZahl(studs) then
		return "0 m"
	end
	local m = math.floor(math.max(0, studs) * STUD_IN_METER + 0.5)
	if m < 1000 then
		return tostring(m) .. " m"
	end
	return (string.gsub(string.format("%.1f km", m / 1000), "%.", ","))
end

-- Andere Client-Module (Klaenge, Hud, Wegfinder) nur holen, wenn es sie gibt.
-- Klappt das nicht (z. B. in Tests), geht es ohne sie weiter.
local function holeModul(name: string): any
	local ok, ergebnis = pcall(function()
		local eltern = script.Parent
		local modul = eltern and eltern:FindFirstChild(name)
		return if modul and modul:IsA("ModuleScript") then require(modul) else nil
	end)
	return if ok and typeof(ergebnis) == "table" then ergebnis else nil
end

local Klaenge: any = nil
local Hud: any = nil
local Wegfinder: any = nil

local function klang(name: string)
	local k = Klaenge
	if k and typeof(k.spiele) == "function" then
		pcall(k.spiele, name)
	end
end

local function meldung(text: string)
	local h = Hud
	if h and typeof(h.meldung) == "function" then
		pcall(h.meldung, text)
	end
end

-- Fehler im Bild-Takt nur einmal melden statt in jedem Bild
local gemeldet: { [string]: boolean } = {}
local function geschuetzt(name: string, f: (...any) -> (), ...: any)
	local ok, fehler = pcall(f, ...)
	if not ok and not gemeldet[name] then
		gemeldet[name] = true
		warn("[Jelly Harbor] Navi (" .. name .. "): " .. tostring(fehler))
	end
end

----------------------------------------------------------------------
-- Zustand
----------------------------------------------------------------------

-- Das liest die Karte (Navi.zustand()). Nur lesen, nie ändern!
--   aktiv   = läuft gerade eine Navigation?
--   ziel    = das Ziel (wie bei setzeZiel; liegt ein Ort im Wasser, ist x/z aufs Trockene verschoben)
--   route   = Punkte { x, y, z, art } vom Start zum Ziel; art beschreibt das Stück bis zum nächsten
--             Punkt ("Strasse", "Gelaende" oder "Wasser")
--   version = zählt hoch, sobald es eine neue Route gibt (oder keine mehr)
--   index   = auf diesem Stück der Route bist du gerade (Stück i geht von Punkt i bis Punkt i + 1)
--   px, pz  = dein Fußpunkt auf der Route (dort beginnt das Stück `index` für die Karte)
--   rest    = Länge der Route ab dem Fußpunkt bis zum Ziel
--   luft    = Luftlinie (waagrecht) von dir zum Ziel
local zustand: any = {
	aktiv = false,
	ziel = nil,
	route = nil,
	version = 0,
	index = 1,
	px = nil,
	pz = nil,
	rest = nil,
	luft = nil,
	abseits = false, -- gerade weit weg von der Route?
	netzBereit = false, -- ist das Straßennetz fertig gebaut?
}

local W: any = nil -- Weltkarte (ReplicatedStorage.Shared.Weltkarte), kommt im Hintergrund
local netz: any = nil -- Straßennetz vom Wegfinder
local gestartet = false
local sichtbar = true -- Navi.setzeSichtbar
local inLobby = false -- Attribut "Bereich" = "Lobby" (Studio: man ist gerade am Fähranleger)
local jobZielPos: Vector3? = nil -- Attribut JobZielPos (für die Art "JobZiel")

-- Die Route als schnelle Zahlenlisten (Punkt i: rx[i], rz[i]; Stück i: laenge[i]; summe[i] = Weg bis
-- Punkt i). ry[i] = Höhe von Punkt i. rTief[i] = Punkt i liegt im Berg (Bergwerk, Weltkarte.imBerg; vom
-- Wegfinder). ebenen = die Route kennt das (Wegfinder mit Höhen), sonst zählt beim Folgen nur x und z.
local rx: { number } = {}
local rz: { number } = {}
local ry: { number } = {}
local rTief: { boolean } = {}
local ebenen = false
local laenge: { number } = {}
local summe: { number } = {}
local punktZahl = 0

-- Folgen und neu Rechnen
local folge = {
	zielNummer = 0, -- zählt bei jedem neuen Ziel hoch (alte Rechnungen werden dann verworfen)
	rechnet = false, -- läuft gerade eine Neu-Rechnung (über mehrere Bilder)?
	nochmal = false, -- danach gleich noch einmal rechnen (Wunsch kam während der Rechnung)
	letzteNeu = -math.huge, -- wann zuletzt neu gerechnet wurde
	abseitsSeit = nil :: number?, -- seit wann man abseits der Route ist
	letztePos = nil :: Vector3?, -- Position im letzten Bild (für Teleports)
	abstand = 0, -- Abstand zur Route im letzten Bild
	ankunft = EINSTELLUNG.AnkunftZuFuss, -- Ankunftsradius für dieses Ziel
	ankunftGebiet = nil :: any, -- muss man dafür in dieser Zone/auf dieser Insel sein?
	zielSeit = 0, -- wann das Ziel gesetzt wurde (Einblenden der Marke)
	zielY = nil :: number?, -- Bodenhöhe am Ziel
	selbstTief = nil :: boolean?, -- (Bergwerk) im letzten Bild selbst im Berg? (siehe selbstTief)
}

----------------------------------------------------------------------
-- Gelände (aus der Weltkarte, nie aus Teilen der Welt: die sind evtl. noch nicht gestreamt)
----------------------------------------------------------------------

-- Höhe des Bodens bzw. der Wasseroberfläche an (x, z) und ob dort Wasser ist.
-- Auf einem Gehweg aus Weltkarte.Wege (Steg, Werkhof, Hofweg) zählt dessen Oberkante (trocken).
-- hoehe (wahlweise): so hoch ist man ungefähr (math.huge = über Tage). Im Berg (Weltkarte.imBerg) gilt
-- dann der Weg unter Tage oder der Boden des Hohlraums, auf dem Hang über dem Stollen der Hang
-- (Weltkarte.wegGilt, wie im Wegfinder).
-- W.wasserspiegel meldet in der Stadt (r < STADT.schutz) nie Wasser; der Uferstreifen der Stadtinsel
-- liegt aber unter dem Meeresspiegel und steht voll Meer: Boden unter W.MEER gilt darum als Wasser.
local function bodenAn(x: number, z: number, hoehe: number?): (number?, boolean)
	local w = W
	if not w then
		return nil, false
	end
	if typeof(w.naechsterWeg) == "function" then
		local okWeg, weg, _, wegY = pcall(w.naechsterWeg, x, z, nil, hoehe)
		if okWeg and weg ~= nil and istZahl(wegY) then
			return wegY, false
		end
	end
	if hoehe ~= nil and typeof(w.imBerg) == "function" then
		local okBerg, hohlraum = pcall(w.imBerg, x, hoehe, z)
		if okBerg and typeof(hohlraum) == "table" and istZahl(hohlraum.boden) then
			return hohlraum.boden, false
		end
	end
	local ok, h = pcall(w.hoehe, x, z)
	if not ok or not istZahl(h) then
		return nil, false
	end
	local ok2, spiegel = pcall(w.wasserspiegel, x, z, h)
	if ok2 and istZahl(spiegel) and spiegel > h then
		return spiegel, true
	end
	if istZahl(w.MEER) and h < w.MEER then
		return w.MEER, true
	end
	return h, false
end

-- Liegt ein Ort im Wasser (Baumhausdorf im Teich, ein Ort am Ufer), den nächsten trockenen Punkt in
-- der Nähe nehmen. Ein Ort auf einem Steg (Hafen) ist trocken und bleibt, wo er ist: dorthin führt
-- der Wegfinder über den Steg.
local function trockenerPunkt(x: number, z: number): (number, number)
	local _, nass = bodenAn(x, z)
	if not nass then
		return x, z
	end
	for r = 4, 60, 4 do
		for k = 0, 15 do
			local winkel = k * math.pi / 8
			local nx, nz = x + math.cos(winkel) * r, z + math.sin(winkel) * r
			local y, nassHier = bodenAn(nx, nz)
			if y and not nassHier then
				return nx, nz
			end
		end
	end
	return x, z
end

-- Eigener Navi-Punkt eines Ortes (Feld `navi` in Weltkarte.Orte), z. B. der Parkplatz am Puddingvulkan
-- statt der Mitte des Gelee-Sees im Krater
local function naviPunktFuer(id: string?): (number?, number?)
	local w = W
	if not w or typeof(id) ~= "string" then
		return nil, nil
	end
	for _, ort in (if typeof(w.Orte) == "table" then w.Orte else {}) do
		if typeof(ort) == "table" and ort.id == id then
			local n = ort.navi
			if typeof(n) == "Vector3" then
				return n.X, n.Z
			elseif typeof(n) == "table" then
				local nx, nz = n.x or n[1], n.z or n[2]
				if istZahl(nx) and istZahl(nz) then
					return nx, nz
				end
			end
		end
	end
	-- Ohne Angabe: zum Puddingvulkan führt die Straße bis zum Parkplatz an der Gipfeltreppe
	local vulkan = if typeof(w.Vulkan) == "table" then w.Vulkan else nil
	local ende = vulkan and vulkan.strassenEnde
	if id == "Vulkangipfel" and typeof(ende) == "Vector3" then
		return ende.X, ende.Z
	end
	return nil, nil
end

-- Ab welcher Entfernung ist man da? Bei Inseln und Dörfern reicht es, drin und nah an der Mitte zu sein.
local function ankunftFuer(ziel: any): (number, any)
	local w = W
	if ziel.art ~= "Ort" or not w or typeof(ziel.id) ~= "string" then
		return EINSTELLUNG.AnkunftZuFuss, nil
	end
	for _, insel in (if typeof(w.Inseln) == "table" then w.Inseln else {}) do
		if insel.id == ziel.id and istZahl(insel.r) then
			return math.clamp(insel.r * 0.6, EINSTELLUNG.AnkunftZuFuss, 45), insel
		end
	end
	local ok, zone = pcall(function()
		return if typeof(w.zone) == "function" then w.zone(ziel.id) else nil
	end)
	if ok and typeof(zone) == "table" and zone.art == "Rechteck" then
		return 60, zone
	end
	return EINSTELLUNG.AnkunftZuFuss, nil
end

-- Ist (x, z) in dieser Zone bzw. auf dieser Insel?
local function imGebiet(gebiet: any, x: number, z: number): boolean
	local w = W
	if not w or typeof(w.zoneAn) ~= "function" then
		return true
	end
	local ok, hier = pcall(w.zoneAn, x, z)
	return ok and hier == gebiet
end

----------------------------------------------------------------------
-- Route
----------------------------------------------------------------------

-- Wo bin ich? Liefert die Position, ob es die echte Figur ist (sonst Kamera) und ob sie sitzt
local function eigenePosition(): (Vector3?, boolean, boolean)
	local character = spieler.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	if wurzel and wurzel:IsA("BasePart") then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local sitzt = humanoid ~= nil and humanoid.SeatPart ~= nil
		return wurzel.Position, true, sitzt
	end
	local kamera = Workspace.CurrentCamera
	return if kamera then kamera.Focus.Position else nil, false, false
end

-- Neue Route übernehmen: Zahlenlisten füllen, Version erhöhen
local function uebernehmeRoute(punkte: { any })
	table.clear(rx)
	table.clear(rz)
	table.clear(ry)
	table.clear(rTief)
	table.clear(laenge)
	table.clear(summe)
	punktZahl = #punkte
	ebenen = punkte[1] ~= nil and typeof(punkte[1].tief) == "boolean"
	for i, p in punkte do
		rx[i] = p.x
		rz[i] = p.z
		ry[i] = if istZahl(p.y) then p.y else math.huge
		rTief[i] = p.tief == true
	end
	summe[1] = 0
	for i = 1, punktZahl - 1 do
		local dx, dz = rx[i + 1] - rx[i], rz[i + 1] - rz[i]
		laenge[i] = math.sqrt(dx * dx + dz * dz)
		summe[i + 1] = summe[i] + laenge[i]
	end
	zustand.route = punkte
	zustand.version += 1
	zustand.index = 1
	zustand.px, zustand.pz = rx[1], rz[1]
	zustand.rest = summe[punktZahl]
	local letzter = punkte[punktZahl]
	folge.zielY = if letzter and istZahl(letzter.y) then letzter.y else folge.zielY
end

-- Ungefähre Höhe des Ziels (fürs Bergwerk, siehe bodenAn): beim Job-Ziel die Höhe aus JobZielPos
-- (eine Ader im Berg), sonst das Gelände: Ein Ort oder ein Punkt auf der Karte liegt über Tage, auf dem
-- Hang über dem Stollen also auf dem Hang. Im Vorbau ist der Hang weggeschnitten, dort zählt das
-- Gelände als im Vorbau (Weltkarte.imBerg), das Ziel liegt dann auf den Bohlen.
local function zielHoehe(ziel: any): number?
	local p = jobZielPos
	if ziel.art == "JobZiel" and p then
		return p.Y
	end
	local w = W
	if not w or typeof(w.hoehe) ~= "function" then
		return nil
	end
	local ok, h = pcall(w.hoehe, ziel.x, ziel.z)
	return if ok and istZahl(h) then h else nil
end

-- Gerade Linie (solange das Straßennetz noch nicht fertig ist).
-- hoeheA, hoeheB: ungefähre Höhe von Start und Ziel (oder nil, siehe bodenAn)
local function geradeRoute(
	ax: number,
	az: number,
	bx: number,
	bz: number,
	ersatzY: number,
	hoeheA: number?,
	hoeheB: number?
): { any }
	local ay, nassA = bodenAn(ax, az, hoeheA)
	local by, nassB = bodenAn(bx, bz, hoeheB)
	local _, nassMitte = bodenAn((ax + bx) / 2, (az + bz) / 2)
	local art = if nassMitte or (nassA and nassB) then "Wasser" else "Gelaende"
	return {
		{ x = ax, y = ay or ersatzY, z = az, art = art },
		{ x = bx, y = by or ay or ersatzY, z = bz, art = art },
	}
end

-- Pause für lange Rechnungen (Straßennetz, Neu-Rechnung einer Route): Nach EINSTELLUNG.RechenZeit
-- Sekunden Rechnen wird ein Bild abgegeben, so ruckelt das Spiel nicht.
local function neuePause(): () -> ()
	local letzte = os.clock()
	return function()
		if os.clock() - letzte > EINSTELLUNG.RechenZeit then
			task.wait()
			letzte = os.clock()
		end
	end
end

-- Route von der eigenen Position zum Ziel rechnen (Wegfinder, sonst gerade Linie).
-- pause (oder nil): darf zwischendurch warten. Hat sich das Ziel in der Zwischenzeit geändert
-- (neues Ziel, Job-Ziel weitergesprungen, Navigation beendet), wird das Ergebnis verworfen.
local function rechneRoute(pause: (() -> ())?): boolean
	local ziel = zustand.ziel
	if not ziel then
		return false
	end
	local pos = eigenePosition()
	if not pos then
		return false
	end
	local nummer, zx, zz = folge.zielNummer, ziel.x, ziel.z
	local zy = zielHoehe(ziel)
	local punkte = nil
	local n = netz
	if n then
		-- mit den Höhen: Wer auf dem Hang über dem Stollen steht, wird nicht durch den Berg geschickt
		local ok, route = pcall(n.route, n, pos.X, pos.Z, zx, zz, pause, pos.Y, zy)
		if ok and typeof(route) == "table" and typeof(route.punkte) == "table" and #route.punkte >= 2 then
			punkte = route.punkte
		end
	end
	if not zustand.aktiv or zustand.ziel ~= ziel or folge.zielNummer ~= nummer or ziel.x ~= zx or ziel.z ~= zz then
		return false -- veraltet
	end
	if not punkte then
		punkte = geradeRoute(pos.X, pos.Z, ziel.x, ziel.z, pos.Y - 3, pos.Y, zy)
	end
	uebernehmeRoute(punkte)
	folge.letzteNeu = os.clock()
	folge.abseitsSeit = nil
	folge.letztePos = pos
	return true
end

-- Neu rechnen, verteilt über mehrere Bilder: Eine Rechnung kann ein paar Millisekunden dauern (auf
-- dem Handy mehr), darum gibt sie nach EINSTELLUNG.RechenZeit ein Bild ab (neuePause). Die alte
-- Route bleibt, bis die neue fertig ist. Kommt während der Rechnung ein neuer Wunsch (das Job-Ziel
-- springt weiter), wird danach gleich noch einmal gerechnet.
local function neuRoutenSpaeter()
	folge.letzteNeu = os.clock()
	if folge.rechnet then
		folge.nochmal = true
		return
	end
	folge.rechnet = true
	task.defer(function()
		local pause = neuePause()
		repeat
			folge.nochmal = false
			if zustand.aktiv then
				geschuetzt("Route", rechneRoute, pause)
			end
		until not folge.nochmal
		folge.rechnet = false
	end)
end

-- Ist man selbst im Berg (Bergwerk, Weltkarte.imBerg)? nil, wenn die Route das nicht kennt.
local function selbstTief(pos: Vector3): boolean?
	local w = W
	if not ebenen or not w or typeof(w.imBerg) ~= "function" then
		return nil
	end
	local ok, hohlraum = pcall(w.imBerg, pos.X, pos.Y, pos.Z)
	return ok and hohlraum ~= nil
end

-- Liegt (x, z) im Grundriss eines Hohlraums (Weltkarte.Hohlraeume: Vorbau, Stollen, Erzgang, Halle)?
local function imGrundriss(x: number, z: number): boolean
	local w = W
	local liste = if w then w.Hohlraeume else nil
	if typeof(liste) ~= "table" then
		return false
	end
	for _, k in liste do
		if x >= k.x0 and x < k.x1 and z >= k.z0 and z < k.z1 then
			return true
		end
	end
	return false
end

-- Liegt (x, z) im Grundriss eines Hohlraums, über dem Fels liegt (Gelände über y1: Hauptstollen, Erzgang,
-- Kristallhöhle; nicht der offene Vorbau)?
local function unterFels(x: number, z: number): boolean
	local w = W
	local liste = if w then w.Hohlraeume else nil
	if typeof(liste) ~= "table" then
		return false
	end
	for _, k in liste do
		if x >= k.x0 and x < k.x1 and z >= k.z0 and z < k.z1 then
			local ok, h = pcall(w.hoehe, x, z)
			return ok and istZahl(h) and h >= k.y1
		end
	end
	return false
end

-- Nächster Punkt der Route zu (x, z) in den Stücken von..bis.
-- tief (wahlweise, selbstTief): Ein Stück zählt dann nur, wenn mindestens ein Ende auf derselben Seite
-- liegt (im Berg oder über Tage): Wer auf dem Hang über dem Stollen geht, ist nicht auf der Route durch
-- den Stollen, und wer im Stollen ist, nicht auf einer Route über den Hang. Das Stück durchs Mundloch
-- (ein Ende im Berg) zählt für wen über Tage nicht, wenn der Fußpunkt im Grundriss eines Hohlraums liegt
-- und man mehr als UeberStollen über der Route steht (hoehe = Wurzel der Figur; gemessen wird an den
-- Füßen, höchstens am Boden unter einem, damit ein Sprung nicht zählt): Das ist der Hang neben und
-- hinter dem Vorbau. Zählt kein Stück, ist der Abstand math.huge. Liefert Stück, Anteil im Stück
-- (0..1), Abstand und den Fußpunkt.
local function naechstesStueck(
	x: number,
	z: number,
	von: number,
	bis: number,
	tief: boolean?,
	hoehe: number?
): (number, number, number, number, number)
	local bestI, bestT, bestD2 = von, 0, math.huge
	local bestX, bestZ = rx[von] or x, rz[von] or z
	local fuss: number? = nil -- eigene Höhe an den Füßen (erst bei Bedarf gemessen)
	for i = von, bis do
		local ax, az = rx[i], rz[i]
		local dx, dz = rx[i + 1] - ax, rz[i + 1] - az
		local l2 = dx * dx + dz * dz
		local t = if l2 > 1e-9 then math.clamp(((x - ax) * dx + (z - az) * dz) / l2, 0, 1) else 0
		local qx, qz = ax + dx * t, az + dz * t
		local ex, ez = x - qx, z - qz
		local d2 = ex * ex + ez * ez
		if tief ~= nil and rTief[i] ~= tief and rTief[i + 1] ~= tief then
			d2 = math.huge -- andere Seite des Fels
		elseif tief == false and hoehe and rTief[i] ~= rTief[i + 1] and d2 < bestD2 then
			local y = ry[i] + (ry[i + 1] - ry[i]) * t
			if hoehe - 3 - y > EINSTELLUNG.UeberStollen and imGrundriss(qx, qz) then
				if not fuss then
					local boden = bodenAn(x, z, math.huge)
					fuss = if boden then math.min(hoehe - 3, boden) else hoehe - 3
				end
				if (fuss :: number) - y > EINSTELLUNG.UeberStollen then
					d2 = math.huge -- über dem Mundloch auf dem Hang
				end
			end
		end
		if d2 < bestD2 then
			bestI, bestT, bestD2, bestX, bestZ = i, t, d2, qx, qz
		end
	end
	return bestI, bestT, math.sqrt(bestD2), bestX, bestZ
end

-- Die eigene Position auf die Route legen: index, px/pz, rest. Liefert den Abstand zur Route.
-- tief (wahlweise): selbst im Berg, hoehe: die eigene Höhe (siehe naechstesStueck). Zählt kein Stück,
-- bleibt die Lage auf der Route, und der Abstand ist math.huge (abseits: es wird neu gerechnet).
local function projiziere(x: number, z: number, grenze: number, tief: boolean?, hoehe: number?): number
	if punktZahl < 2 then
		return 0
	end
	local letztes = punktZahl - 1
	local von = math.clamp(zustand.index - 1, 1, letztes)
	local bis = math.min(letztes, zustand.index + EINSTELLUNG.Fenster)
	local i, t, d, qx, qz = naechstesStueck(x, z, von, bis, tief, hoehe)
	if d > grenze and (von > 1 or bis < letztes) then
		-- weit weg vom erwarteten Stück: die ganze Route absuchen (z. B. eine Abkürzung genommen)
		local i2, t2, d2, qx2, qz2 = naechstesStueck(x, z, 1, letztes, tief, hoehe)
		if d2 < d then
			i, t, d, qx, qz = i2, t2, d2, qx2, qz2
		end
	end
	if d == math.huge then
		return d
	end
	zustand.index = i
	zustand.px, zustand.pz = qx, qz
	zustand.rest = math.max(0, summe[punktZahl] - (summe[i] + t * laenge[i]))
	return d
end

----------------------------------------------------------------------
-- Anzeige in der Welt: Ordner unter der Kamera mit Säule, Anker und Leuchtpfeilen
----------------------------------------------------------------------

local ordner: Folder? = nil -- "JellyNavi" unter Workspace.CurrentCamera
local saeule: Part? = nil
local anker: Part? = nil -- unsichtbar, trägt die Zielmarke
local pfeilTeile: { Part } = {} -- je Leuchtpfeil zwei Arme: 2k-1 links, 2k rechts
local pfeilLagen: { CFrame } = {}
local pfeilAn: { boolean } = {} -- liegt Leuchtpfeil k gerade auf der Route?
local pfeilDurchsicht: { number } = {} -- zuletzt gesetzte Transparenz je Arm
local pfeileGelegtBei: Vector2? = nil -- Fußpunkt, als die Pfeile zuletzt gelegt wurden
local pfeilVersion = -1 -- Routen-Version, mit der die Pfeile zuletzt gelegt wurden
local saeulenDicke = 0
local saeuleBei: Vector3? = nil -- Fußpunkt, an den die Säule zuletzt gestellt wurde
local saeuleDurchsicht = -1 -- zuletzt gesetzte Transparenz der Säule

-- Ein Teil, das nur leuchtet: keine Kollision, keine Treffer, kein Schatten
local function leuchtTeil(name: string, groesse: Vector3, parent: Instance): Part
	local teil = neu("Part", {
		Name = name,
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CastShadow = false,
		Material = Enum.Material.Neon,
		Color = FARBE.MintSatt,
		Size = groesse,
		Transparency = 1,
	})
	-- CanQuery = false wirkt nur zusammen mit CanCollide = false (darum danach setzen)
	sicher(teil, "CanQuery", false)
	teil.Parent = parent
	return teil
end

local function baueWeltTeile(kamera: Camera)
	local alt = ordner
	if alt then
		pcall(alt.Destroy, alt)
	end
	local o = neu("Folder", { Name = "JellyNavi" })
	-- Säule: Zylinder liegen in Roblox entlang der X-Achse, darum um 90 Grad aufgestellt
	saeule = leuchtTeil(
		"Zielsaeule",
		Vector3.new(EINSTELLUNG.SaeuleHoehe, EINSTELLUNG.SaeuleDicke, EINSTELLUNG.SaeuleDicke),
		o
	)
	sicher(saeule, "Shape", Enum.PartType.Cylinder)
	saeulenDicke = EINSTELLUNG.SaeuleDicke
	anker = neu("Part", {
		Name = "ZielAnker",
		Anchored = true,
		CanCollide = false,
		CanTouch = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.new(0.4, 0.4, 0.4),
	})
	sicher(anker, "CanQuery", false);
	(anker :: Part).Parent = o
	table.clear(pfeilTeile)
	table.clear(pfeilLagen)
	table.clear(pfeilAn)
	table.clear(pfeilDurchsicht)
	for k = 1, EINSTELLUNG.PfeilZahl do
		for seite = 1, 2 do
			local teil = leuchtTeil(
				"Leuchtpfeil" .. k .. (if seite == 1 then "L" else "R"),
				Vector3.new(0.42, 0.14, EINSTELLUNG.PfeilLaenge),
				o
			)
			table.insert(pfeilTeile, teil)
			table.insert(pfeilLagen, CFrame.new(0, -500, 0))
			table.insert(pfeilDurchsicht, 1)
		end
		pfeilAn[k] = false
	end
	o.Parent = kamera
	ordner = o
	pfeileGelegtBei = nil
	pfeilVersion = -1
	-- Die neue Säule steht noch im Ursprung und ist unsichtbar: beim nächsten Bild neu aufstellen
	saeuleBei = nil
	saeuleDurchsicht = 1
end

-- Ordner sicherstellen: neu bauen, wenn die Kamera wechselte und er dabei verschwand
local function sichereWelt(): boolean
	local kamera = Workspace.CurrentCamera
	if not kamera then
		return false
	end
	local o = ordner
	if o and o.Parent == kamera then
		return true
	end
	if o then
		-- neue Kamera: umhängen (klappt nicht, wenn der Ordner mit der alten Kamera zerstört wurde)
		local ok = pcall(function()
			o.Parent = kamera
		end)
		if ok and o.Parent == kamera then
			return true
		end
	end
	baueWeltTeile(kamera)
	return ordner ~= nil
end

-- Ordner aus der Welt nehmen (versteckt alle Teile auf einmal)
local function versteckeWelt()
	local o = ordner
	if o and o.Parent ~= nil then
		pcall(function()
			o.Parent = nil
		end)
	end
end

----------------------------------------------------------------------
-- Zielmarke (BillboardGui) und Randpfeil (ScreenGui), im Stil der Job-Marke im Hud
----------------------------------------------------------------------

local marke: BillboardGui? = nil
local markeText: TextLabel? = nil
local markeSchild: Frame? = nil
local markeSymbol: TextLabel? = nil
local markePuls: UIScale? = nil
local markeHalo: Frame? = nil
local markeHaloRand: UIStroke? = nil
local markeMeter = -1

local pfeilGui: ScreenGui? = nil
local pfeilHalter: Frame? = nil
local pfeilSkala: UIScale? = nil
local pfeilSpitze: Frame? = nil
local pfeilSymbol: TextLabel? = nil
local pfeilText: TextLabel? = nil
local pfeilMeter = -1
local skalaWert = 1
local insetOben = 0

local function playerGui(): Instance?
	return spieler:FindFirstChildOfClass("PlayerGui")
end

-- Symbol des aktuellen Ziels (Marke und Randpfeil werden erst im ersten Bild nach setzeZiel gebaut)
local function zielSymbol(): string
	local ziel = zustand.ziel
	local symbol = if ziel then ziel.symbol else nil
	return if typeof(symbol) == "string" and symbol ~= "" then symbol else "📍"
end

local function baueMarke()
	local pg = playerGui()
	if not pg then
		return
	end
	local bb = neu("BillboardGui", {
		Name = "NaviMarke",
		AlwaysOnTop = true,
		LightInfluence = 0,
		Size = UDim2.fromOffset(170, 112),
		ClipsDescendants = false,
		Enabled = false,
	})
	sicher(bb, "MaxDistance", math.huge)
	sicher(bb, "ZIndexBehavior", Enum.ZIndexBehavior.Sibling)
	-- Unterkante der Marke sitzt am Anker (die Spitze zeigt nach unten aufs Ziel)
	sicher(bb, "SizeOffset", Vector2.new(0, 0.5))
	sicher(bb, "ResetOnSpawn", false)

	-- Schild "Name · Rest"
	local schild = neu("Frame", {
		Name = "Schild",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(160, 28),
		BackgroundColor3 = FARBE.Weiss,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, bb)
	ecken(schild)
	kontur(schild, FARBE.Mint, 2.5)
	markeSchild = schild
	markeText = schrift(schild, {
		Name = "Text",
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -20, 1, -8),
		ZIndex = 3,
	})

	-- Pulsierender Kreis mit dem Symbol des Ziels und einer Spitze nach unten
	local puls = neu("Frame", {
		Name = "Puls",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 34),
		Size = UDim2.fromOffset(56, 56),
		BackgroundTransparency = 1,
		ZIndex = 2,
	}, bb)
	markePuls = neu("UIScale", { Scale = 1 }, puls)
	local halo = neu("Frame", {
		Name = "Halo",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(56, 56),
		BackgroundTransparency = 1,
		ZIndex = 1,
	}, puls)
	ecken(halo)
	markeHalo = halo
	markeHaloRand = kontur(halo, FARBE.Weiss, 3, 0.3)
	local spitze = neu("Frame", {
		Name = "Spitze",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 1, -3),
		Size = UDim2.fromOffset(20, 20),
		Rotation = 45,
		BackgroundColor3 = FARBE.Mint,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, puls)
	ecken(spitze, 4)
	local kreis = neu("Frame", {
		Name = "Kreis",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, puls)
	ecken(kreis)
	verlauf(kreis, FARBE.MintHell, FARBE.Mint)
	kontur(kreis, FARBE.Weiss, 3)
	markeSymbol = schrift(kreis, {
		Name = "Symbol",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.6, 0.6),
		Text = zielSymbol(),
		ZIndex = 4,
	})
	bb.Parent = pg
	marke = bb
	markeMeter = -1
end

-- Randpfeil: runde Minz-Blase mit Symbol und Entfernung, die Spitze zeigt zum Ziel
local function bauePfeil()
	local pg = playerGui()
	if not pg then
		return
	end
	local g = neu("ScreenGui", {
		Name = "JellyNaviPfeil",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 0,
	})
	sicher(g, "ZIndexBehavior", Enum.ZIndexBehavior.Sibling)
	local halter = neu("Frame", {
		Name = "Navipfeil",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(58, 58),
		BackgroundTransparency = 1,
		Visible = false,
	}, g)
	pfeilHalter = halter
	pfeilSkala = neu("UIScale", { Scale = 1 }, halter)
	local schatten = neu("Frame", {
		Name = "Schatten",
		Position = UDim2.fromOffset(0, 4),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = FARBE.Tinte,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
		ZIndex = 1,
	}, halter)
	ecken(schatten)
	local spitze = neu("Frame", {
		Name = "Spitze",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(24, 24),
		Rotation = 45,
		BackgroundColor3 = FARBE.Mint,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, halter)
	ecken(spitze, 5)
	kontur(spitze, FARBE.Weiss, 2.5)
	pfeilSpitze = spitze
	local kreis = neu("Frame", {
		Name = "Kreis",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, halter)
	ecken(kreis)
	verlauf(kreis, FARBE.MintHell, FARBE.Mint)
	kontur(kreis, FARBE.Weiss, 3)
	pfeilSymbol = schrift(kreis, {
		Name = "Symbol",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 7),
		Size = UDim2.fromOffset(24, 22),
		Text = zielSymbol(),
		ZIndex = 4,
	})
	pfeilText = schrift(kreis, {
		Name = "Entfernung",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -7),
		Size = UDim2.fromOffset(46, 15),
		ZIndex = 4,
	})
	g.Parent = pg
	pfeilGui = g
	pfeilMeter = -1
end

-- Marke und Pfeil sicherstellen (neu bauen, falls sie verschwanden)
local function sichereGui()
	local m = marke
	if not m or m.Parent == nil then
		if m then
			pcall(m.Destroy, m)
		end
		baueMarke()
	end
	local g = pfeilGui
	if not g or g.Parent == nil then
		if g then
			pcall(g.Destroy, g)
		end
		bauePfeil()
	end
end

-- Symbol und Breite des Schilds zum neuen Ziel passend machen
local function zeigeZielDaten(ziel: any)
	local symbol = if typeof(ziel.symbol) == "string" and ziel.symbol ~= "" then ziel.symbol else "📍"
	if markeSymbol then
		markeSymbol.Text = symbol
	end
	if pfeilSymbol then
		pfeilSymbol.Text = symbol
	end
	markeMeter = -1
	pfeilMeter = -1
end

local function versteckeGui()
	local m = marke
	if m and m.Enabled then
		m.Enabled = false
	end
	local h = pfeilHalter
	if h and h.Visible then
		h.Visible = false
	end
end

----------------------------------------------------------------------
-- Leuchtpfeile auf dem Boden
----------------------------------------------------------------------

local strahlParameter: RaycastParams? = nil
local strahlFigur: Instance? = nil
local strahlKamera: Instance? = nil

-- Strahl nach unten: trifft er in der Nähe eine ebene Fläche (Straße, Steg, Boden), dorthin legen.
-- Die eigene Figur und alles unter der Kamera (Navi- und Hud-Teile) zählen nicht.
local function echterBoden(x: number, y: number, z: number, ueberWasser: boolean): number
	if not EINSTELLUNG.Strahl then
		return y
	end
	local ok, ergebnis = pcall(function()
		local p = strahlParameter
		if not p then
			p = RaycastParams.new()
			p.FilterType = Enum.RaycastFilterType.Exclude
			p.IgnoreWater = true
			sicher(p :: any, "RespectCanCollide", true)
			strahlParameter = p
		end
		local figur, kamera = spieler.Character, Workspace.CurrentCamera
		if figur ~= strahlFigur or kamera ~= strahlKamera then
			strahlFigur, strahlKamera = figur, kamera
			local liste = {}
			for _, x in { figur, kamera } do
				if x then
					table.insert(liste, x)
				end
			end
			p.FilterDescendantsInstances = liste
		end
		-- Über Wasser von weiter oben suchen (Stege liegen ~8 Studs über dem Wasser)
		local oben = if ueberWasser then 10 else 3
		local tief = if ueberWasser then 11 else 6
		return Workspace:Raycast(Vector3.new(x, y + oben, z), Vector3.new(0, -tief, 0), p)
	end)
	if not ok or not ergebnis then
		return y
	end
	local treffer = ergebnis.Position.Y
	if ergebnis.Normal.Y < 0.7 then
		return y
	end
	if ueberWasser then
		-- nur Dinge über dem Wasser (Steg, Brücke), nicht den Grund im flachen Wasser
		return if treffer >= y + 0.3 then treffer else y
	end
	return if math.abs(treffer - y) <= 2.5 then treffer else y
end

-- Höhe der Route an der Stelle s (Weg ab dem Start) im Stück j. Ein Stück mit einem Ende im Berg
-- (Bergwerk) bleibt auf der Höhe der Route (der Wegfinder hat sie alle 10 Studs gemessen), über Tage
-- wird der Boden über Tage gefragt: Ein Stück über den Hang bleibt auf dem Hang, nie im Stollen.
local function hoeheAuf(j: number, f: number, x: number, z: number): number
	local route = zustand.route
	local a, b = route[j], route[j + 1] or route[j]
	local y = a.y + (b.y - a.y) * f
	if ebenen and (a.tief == true or b.tief == true) then
		return echterBoden(x, y, z, false)
	end
	local frage = if ebenen then math.huge else nil
	if a.art == "Gelaende" then
		local h = bodenAn(x, z, frage)
		y = h or y
		return echterBoden(x, y, z, false)
	elseif a.art == "Wasser" then
		local h, nass = bodenAn(x, z, frage)
		if h and nass then
			y = h
		end
		return echterBoden(x, y, z, true)
	end
	return echterBoden(x, y, z, false)
end

-- Die 9 Pfeile ab dem Fußpunkt entlang der Route legen (nur wenn man sich bewegt hat)
local function legePfeile()
	local n = punktZahl
	if n < 2 then
		return
	end
	local start = summe[n] - (zustand.rest or 0)
	local j = math.clamp(zustand.index, 1, n - 1)
	local winkel = math.rad(EINSTELLUNG.PfeilWinkel)
	local cw, sw = math.cos(winkel), math.sin(winkel)
	local halb = EINSTELLUNG.PfeilLaenge / 2 - 0.15
	-- (Bergwerk) Wer über Tage steht, sieht die Pfeile bis in den Vorbau, aber keine unter dem Fels (im
	-- Stollen unter dem Hang, auf dem man vielleicht gerade steht); die kommen, sobald man im Berg ist
	local verdeckt = false
	local oben = ebenen and folge.selbstTief == false
	for k = 1, EINSTELLUNG.PfeilZahl do
		local s = start + EINSTELLUNG.PfeilVorne + (k - 1) * EINSTELLUNG.PfeilAbstand
		if verdeckt or s > summe[n] - 1.5 then
			pfeilAn[k] = false
			continue
		end
		while j < n - 1 and summe[j + 1] < s do
			j += 1
		end
		local l = laenge[j]
		local f = if l > 1e-6 then math.clamp((s - summe[j]) / l, 0, 1) else 0
		local x = rx[j] + (rx[j + 1] - rx[j]) * f
		local z = rz[j] + (rz[j + 1] - rz[j]) * f
		if oben and (rTief[j] or rTief[j + 1]) and unterFels(x, z) then
			verdeckt = true
			pfeilAn[k] = false
			continue
		end
		local ux, uz = 0, 1
		if l > 1e-6 then
			ux, uz = (rx[j + 1] - rx[j]) / l, (rz[j + 1] - rz[j]) / l
		end
		local y = hoeheAuf(j, f, x, z) + EINSTELLUNG.PfeilUeberBoden
		-- Die Spitze liegt bei (x, z), die zwei Arme gehen schräg nach hinten
		for seite = 1, 2 do
			local v = if seite == 1 then sw else -sw
			local ax, az = -ux * cw - uz * v, -uz * cw + ux * v
			local mitte = Vector3.new(x + ax * halb, y, z + az * halb)
			pfeilLagen[2 * k - 2 + seite] = CFrame.lookAt(mitte, mitte + Vector3.new(ax, 0, az))
		end
		pfeilAn[k] = true
	end
	local ok = pcall(function()
		Workspace:BulkMoveTo(pfeilTeile, pfeilLagen)
	end)
	if not ok then
		for i, teil in pfeilTeile do
			teil.CFrame = pfeilLagen[i]
		end
	end
end

-- Durchsichtigkeit eines Arms nur setzen, wenn sie sich merklich ändert
local function setzeDurchsicht(i: number, wert: number)
	if math.abs(pfeilDurchsicht[i] - wert) > 0.02 or (wert >= 1 and pfeilDurchsicht[i] < 1) then
		pfeilDurchsicht[i] = wert
		pfeilTeile[i].Transparency = wert
	end
end

local function versteckePfeile()
	for i in pfeilTeile do
		setzeDurchsicht(i, 1)
	end
end

-- Pfeile nachrücken und das Lauflicht (eine helle Welle, die nach vorne wandert) zeigen
local function zeigePfeile(jetzt: number)
	if zustand.abseits or (zustand.rest or 0) < EINSTELLUNG.PfeilAusRest or punktZahl < 2 then
		versteckePfeile()
		return
	end
	local px, pz = zustand.px or 0, zustand.pz or 0
	local alt = pfeileGelegtBei
	local bewegt = not alt or math.abs(alt.X - px) + math.abs(alt.Y - pz) > EINSTELLUNG.PfeilBewegen
	if bewegt or pfeilVersion ~= zustand.version then
		pfeileGelegtBei = Vector2.new(px, pz)
		pfeilVersion = zustand.version
		legePfeile()
	end
	for k = 1, EINSTELLUNG.PfeilZahl do
		local wert = 1
		if pfeilAn[k] then
			local hell = 0.5 + 0.5 * math.cos(2 * math.pi * (jetzt * 0.9 - k * 0.13))
			wert = 0.12 + 0.58 * (1 - hell)
			if k == 1 then
				wert = math.max(wert, 0.35) -- der erste Pfeil direkt vor den Füßen ist etwas zarter
			end
		end
		setzeDurchsicht(2 * k - 1, wert)
		setzeDurchsicht(2 * k, wert)
	end
end

----------------------------------------------------------------------
-- Zielsäule, Zielmarke und Randpfeil
----------------------------------------------------------------------

local function zielBodenY(): number
	local ziel = zustand.ziel
	local y = folge.zielY
	if istZahl(y) then
		return y :: number
	end
	local h = bodenAn(ziel.x, ziel.z, zielHoehe(ziel))
	if h then
		folge.zielY = h
		return h
	end
	local pos = eigenePosition()
	return if pos then pos.Y - 3 else 0
end

local function zeigeSaeule(boden: number, luft: number)
	local s = saeule
	if not s then
		return
	end
	local ziel = zustand.ziel
	local fuss = Vector3.new(ziel.x, boden, ziel.z)
	if not saeuleBei or (saeuleBei - fuss).Magnitude > 0.05 then
		saeuleBei = fuss
		-- Zylinder-Achse ist X: um 90 Grad um Z drehen, dann steht die Säule aufrecht
		s.CFrame = CFrame.new(ziel.x, boden + EINSTELLUNG.SaeuleHoehe / 2, ziel.z) * CFrame.Angles(0, 0, math.rad(90))
	end
	-- In der Ferne dicker (sonst nur ein Strich), nur bei mehr als 10 % Änderung neu setzen
	local dicke = math.clamp(luft / 150, EINSTELLUNG.SaeuleDicke, 8)
	if math.abs(dicke - saeulenDicke) > saeulenDicke * 0.1 then
		saeulenDicke = dicke
		s.Size = Vector3.new(EINSTELLUNG.SaeuleHoehe, dicke, dicke)
	end
	-- Nah am Ziel ausblenden
	local wert = 1 - 0.45 * math.clamp((luft - 12) / (EINSTELLUNG.SaeuleAus - 12), 0, 1)
	if math.abs(wert - saeuleDurchsicht) > 0.02 then
		saeuleDurchsicht = wert
		s.Transparency = wert
	end
end

local function versteckeSaeule()
	local s = saeule
	if s and saeuleDurchsicht < 1 then
		saeuleDurchsicht = 1
		s.Transparency = 1
	end
end

local function zeigeMarke(ankerPos: Vector3, luft: number, puls: number)
	local a, m = anker, marke
	if not a or not m then
		return
	end
	if (a.Position - ankerPos).Magnitude > 0.05 then
		a.CFrame = CFrame.new(ankerPos)
	end
	if m.Adornee ~= a then
		m.Adornee = a
	end
	local zeigen = luft > EINSTELLUNG.MarkeAus
	if m.Enabled ~= zeigen then
		m.Enabled = zeigen
	end
	if markePuls then
		markePuls.Scale = puls
	end
	local halo, haloRand = markeHalo, markeHaloRand
	if halo and haloRand then
		local phase = (os.clock() % 1.8) / 1.8
		local d = math.floor(56 * (1 + 0.75 * phase))
		halo.Size = UDim2.fromOffset(d, d)
		haloRand.Transparency = 0.25 + 0.75 * phase
	end
	local rest = zustand.rest or luft
	local meter = math.floor(rest * STUD_IN_METER + 0.5)
	if meter ~= markeMeter and markeText then
		markeMeter = meter
		local text = tostring(zustand.ziel.name) .. "  ·  " .. Navi.meterText(rest)
		markeText.Text = text
		local breite = math.clamp(textBreite(text, 18) + 28, 120, 300)
		if markeSchild then
			markeSchild.Size = UDim2.fromOffset(breite, 28)
		end
		local groesse = UDim2.fromOffset(math.max(170, breite + 10), 112)
		if m.Size ~= groesse then
			m.Size = groesse
		end
	end
end

-- Hud-Werte für Bildschirmgröße und obere Leiste (wie Hud.skaliere)
local naechstesMessen = 0
local function miss(jetzt: number)
	if jetzt < naechstesMessen then
		return
	end
	naechstesMessen = jetzt + 1
	local kamera = Workspace.CurrentCamera
	local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
	skalaWert = math.clamp(math.min(vp.X / 1100, vp.Y / 640), 0.6, 1)
	local ok, oben = pcall(function()
		return (GuiService:GetGuiInset())
	end)
	insetOben = if ok and typeof(oben) == "Vector2" then oben.Y else 0
end

-- Flächen, auf die der Randpfeil nicht darf (Bildschirm-Pixel ab der oberen Ecke):
-- Minikarte und Navi-Pille (alles Sichtbare in KarteMini), Touch-Knöpfe, Daumen-Stick
local function sperrFlaechen(vp: Vector2): { { number } }
	local liste = {}
	local pg = playerGui()
	local mini = pg and pg:FindFirstChild("KarteMini")
	if mini and mini:IsA("ScreenGui") and mini.Enabled then
		-- KarteMini hat IgnoreGuiInset = false: AbsolutePosition zählt ab der Unterkante der Roblox-Leiste
		local verschub = if mini.IgnoreGuiInset then 0 else insetOben
		for _, kind in mini:GetChildren() do
			if kind:IsA("GuiObject") and kind.Visible then
				local p, g = kind.AbsolutePosition, kind.AbsoluteSize
				if g.X > 1 and g.Y > 1 then
					table.insert(liste, { p.X - 12, p.Y + verschub - 12, p.X + g.X + 12, p.Y + verschub + g.Y + 12 })
				end
			end
		end
	end
	if istTouchGeraet() then
		-- Sprung- und Plumps-Knopf (Maße wie im Hud) und der Daumen-Stick links unten
		local klein = math.min(vp.X, vp.Y) <= 500
		local knopfB, knopfH = if klein then 200 else 290, if klein then 110 else 240
		table.insert(liste, { vp.X - knopfB, vp.Y - knopfH, vp.X, vp.Y })
		table.insert(liste, { 0, vp.Y * 0.55, vp.X * 0.4, vp.Y })
	else
		-- unten links liegen Minikarte und Steuerungshilfe (wie im Hud)
		table.insert(liste, { 0, vp.Y - 300, 380, vp.Y })
	end
	return liste
end

-- Liegt (px, py) in einer der Sperrflächen? Liefert die Fläche oder nil.
local function inFlaeche(flaechen: { { number } }, px: number, py: number): { number }?
	for _, r in flaechen do
		if px > r[1] and px < r[3] and py > r[2] and py < r[4] then
			return r
		end
	end
	return nil
end

-- Nächster Punkt auf dem Rahmen (alle 4 px), der in keiner Sperrfläche liegt und, wenn hud angegeben
-- ist, mindestens abstand vom Hud-Pfeil entfernt ist. nil, wenn es keinen gibt.
local function freierRandpunkt(
	zuX: number,
	zuY: number,
	rahmen: { number },
	flaechen: { { number } },
	hud: { number }?,
	abstand: number
): (number?, number?)
	local links, rechts, oben, unten = rahmen[1], rahmen[2], rahmen[3], rahmen[4]
	local bestX, bestY, bestD = nil, nil, math.huge
	local function pruefe(px: number, py: number)
		local d = (px - zuX) ^ 2 + (py - zuY) ^ 2
		if d < bestD and not inFlaeche(flaechen, px, py) then
			if not hud or (px - hud[1]) ^ 2 + (py - hud[2]) ^ 2 >= abstand * abstand then
				bestX, bestY, bestD = px, py, d
			end
		end
	end
	local nx = math.max(1, math.ceil((rechts - links) / 4))
	for i = 0, nx do
		local px = links + (rechts - links) * i / nx
		pruefe(px, oben)
		pruefe(px, unten)
	end
	local ny = math.max(1, math.ceil((unten - oben) / 4))
	for i = 1, ny - 1 do
		local py = oben + (unten - oben) * i / ny
		pruefe(links, py)
		pruefe(rechts, py)
	end
	return bestX, bestY
end

-- Platz des Navi-Randpfeils. (x0, y0) ist der Punkt auf dem Rahmen in Richtung des Ziels, rahmen =
-- { links, rechts, oben, unten }, flaechen die Sperrflächen (Minikarte, Knöpfe, Stick), hud die Lage
-- des Job-Pfeils des Huds (oder nil), skala wie im Hud.
-- 1. Erst auf den Rahmen klemmen: Der Schnittpunkt mit dem Rand kann wegen Rundung ein Haar außerhalb
--    liegen (177.99999999999997 statt 178), und dann fiele jeder Ausweichplatz durch die Prüfung.
-- 2. Liegt der Punkt auf einer Sperrfläche, am Rand entlang daneben legen. Hilft das nicht (am linken
--    Rand eines Handys liegen Minikarte und Daumen-Stick fast übereinander), den nächsten freien
--    Randpunkt nehmen.
-- 3. Nicht auf den Job-Pfeil des Huds legen: zuerst ein Stück neben ihn am Rand entlang (auf die Seite,
--    auf der der Navi-Pfeil schon liegt, sonst die andere), sonst der nächste freie Randpunkt weit
--    genug weg von ihm.
local function randPlatz(
	x0: number,
	y0: number,
	rahmen: { number },
	flaechen: { { number } },
	hud: { number }?,
	skala: number
): (number, number)
	local links, rechts, oben, unten = rahmen[1], rahmen[2], rahmen[3], rahmen[4]
	local x, y = math.clamp(x0, links, rechts), math.clamp(y0, oben, unten)
	local zielX, zielY = x, y -- dorthin zeigt das Ziel wirklich
	local waagrecht = y <= oben + 1 or y >= unten - 1 -- liegt am oberen oder unteren Rand
	for _ = 1, 4 do
		local getroffen = inFlaeche(flaechen, x, y)
		if not getroffen then
			break
		end
		if waagrecht then
			x = if getroffen[3] + 1 <= rechts then getroffen[3] + 1 else getroffen[1] - 1
		else
			y = if getroffen[4] + 1 <= unten then getroffen[4] + 1 else getroffen[2] - 1
		end
		x, y = math.clamp(x, links, rechts), math.clamp(y, oben, unten)
	end
	if inFlaeche(flaechen, x, y) then
		local fx, fy = freierRandpunkt(zielX, zielY, rahmen, flaechen, nil, 0)
		if fx and fy then
			x, y = fx, fy
		end
	end
	if hud and math.sqrt((hud[1] - x) ^ 2 + (hud[2] - y) ^ 2) < 66 * skala then
		local hx, hy = hud[1], hud[2]
		local schub = 70 * skala
		waagrecht = y <= oben + 1 or y >= unten - 1
		local plaetze
		if waagrecht then
			local seite = if x >= hx then 1 else -1
			plaetze = { { hx + seite * schub, y }, { hx - seite * schub, y } }
		else
			local seite = if y >= hy then 1 else -1
			plaetze = { { x, hy + seite * schub }, { x, hy - seite * schub } }
		end
		local gefunden = false
		for _, platz in plaetze do
			-- 0,5 px Spiel: Rundungsfehler sollen keinen Platz kosten (danach wird ohnehin geklemmt)
			local px, py = platz[1], platz[2]
			if px >= links - 0.5 and px <= rechts + 0.5 and py >= oben - 0.5 and py <= unten + 0.5 then
				px, py = math.clamp(px, links, rechts), math.clamp(py, oben, unten)
				if not inFlaeche(flaechen, px, py) then
					x, y, gefunden = px, py, true
					break
				end
			end
		end
		if not gefunden then
			local fx, fy = freierRandpunkt(x, y, rahmen, flaechen, hud, schub)
			if fx and fy then
				x, y = fx, fy
			end
		end
	end
	return math.clamp(x, links, rechts), math.clamp(y, oben, unten)
end

local function zeigeRandpfeil(zielPunkt: Vector3, luft: number, puls: number)
	local halter, skala, spitze = pfeilHalter, pfeilSkala, pfeilSpitze
	local kamera = Workspace.CurrentCamera
	if not halter or not skala or not spitze or not kamera then
		return
	end
	local vp = kamera.ViewportSize
	local bildschirm = kamera:WorldToViewportPoint(zielPunkt)
	local rand = 64 * skalaWert
	local randOben = insetOben + 30 + 112 * skalaWert
	local imBild = bildschirm.Z > 0
		and bildschirm.X >= rand
		and bildschirm.X <= vp.X - rand
		and bildschirm.Y >= randOben
		and bildschirm.Y <= vp.Y - rand
	if imBild then
		if halter.Visible then
			halter.Visible = false
		end
		return
	end
	-- Richtung in Kamera-Koordinaten: x nach rechts, y nach oben, z nach hinten
	local lokal = kamera.CFrame:PointToObjectSpace(zielPunkt)
	local dx, dy = lokal.X, -lokal.Y
	if lokal.Z > 0 and math.abs(dx) + math.abs(dy) < 0.001 then
		dy = 1 -- genau hinter uns: nach unten zeigen
	end
	local lang = math.sqrt(dx * dx + dy * dy)
	if lang < 0.0001 then
		halter.Visible = false
		return
	end
	local ux, uy = dx / lang, dy / lang
	-- Derselbe Rahmen wie beim Hud-Pfeil (unter den oberen Leisten)
	local oben, unten = randOben, math.max(randOben, vp.Y - rand)
	local links, rechts = rand, math.max(rand, vp.X - rand)
	local cx, cy = vp.X / 2, (oben + unten) / 2
	local t = math.min(
		if math.abs(ux) > 0.0001 then math.max(10, vp.X / 2 - rand) / math.abs(ux) else math.huge,
		if math.abs(uy) > 0.0001 then math.max(10, (unten - oben) / 2) / math.abs(uy) else math.huge
	)
	-- Sperrflächen und der Job-Pfeil des Huds (der zeigt ein anderes Ziel)
	local flaechen = sperrFlaechen(vp)
	local pg = playerGui()
	local hudGui = pg and pg:FindFirstChild("JellyZielpfeil")
	local hudPfeil = hudGui and hudGui:FindFirstChild("Zielpfeil")
	local hud = nil
	if hudPfeil and hudPfeil:IsA("GuiObject") and hudPfeil.Visible then
		local hp = hudPfeil.Position
		hud = { hp.X.Offset, hp.Y.Offset }
	end
	local x, y = randPlatz(cx + ux * t, cy + uy * t, { links, rechts, oben, unten }, flaechen, hud, skalaWert)
	halter.Position = UDim2.fromOffset(x, y)
	if not halter.Visible then
		halter.Visible = true
	end
	skala.Scale = skalaWert * puls
	spitze.Position = UDim2.new(0.5, ux * 27, 0.5, uy * 27)
	spitze.Rotation = math.deg(math.atan2(uy, ux)) + 45
	local meter = math.floor(luft * STUD_IN_METER + 0.5)
	if meter ~= pfeilMeter and pfeilText then
		pfeilMeter = meter
		pfeilText.Text = Navi.meterText(luft)
	end
end

----------------------------------------------------------------------
-- Ende, Ankunft und der Schritt in jedem Bild
----------------------------------------------------------------------

local letzterGrund: string? = nil -- für Tests: warum die letzte Navigation endete

local function versteckeAlles()
	versteckeWelt()
	versteckeGui()
end

local function beendeIntern(grund: string?)
	if not zustand.aktiv then
		return
	end
	local g = if grund == "angekommen" or grund == "jobEnde" then grund else "abgebrochen"
	letzterGrund = g
	zustand.aktiv = false
	zustand.ziel = nil
	zustand.route = nil
	zustand.version += 1
	zustand.index = 1
	zustand.px, zustand.pz, zustand.rest, zustand.luft = nil, nil, nil, nil
	zustand.abseits = false
	punktZahl = 0
	folge.zielNummer += 1
	folge.abseitsSeit = nil
	saeuleBei = nil
	versteckeAlles()
	if g == "abgebrochen" then
		klang("NaviEnde")
	end
end

local function angekommen()
	local name = tostring(zustand.ziel.name)
	klang("NaviAngekommen")
	meldung("🧭 Angekommen: " .. name .. "!")
	beendeIntern("angekommen")
end

local function schritt()
	if not zustand.aktiv then
		return
	end
	local ziel = zustand.ziel
	if inLobby then
		-- In der Lobby (Studio) ruht die Navigation; nach der Fahrt geht es mit einer neuen Route weiter
		versteckeAlles()
		return
	end
	local jetzt = os.clock()
	local pos, echt, sitzt = eigenePosition()
	if not pos then
		versteckeAlles()
		return
	end

	-- Teleport, Fähre, Wiedereinstieg: sofort neu rechnen
	local alt = folge.letztePos
	folge.letztePos = pos
	if echt and alt and (pos - alt).Magnitude > EINSTELLUNG.Sprung and jetzt - folge.letzteNeu > 0.3 then
		neuRoutenSpaeter()
	elseif punktZahl < 2 and jetzt - folge.letzteNeu > 1 then
		neuRoutenSpaeter() -- noch keine Route (beim Setzen fehlte die Figur)
	end

	-- Auf die Route legen
	local grenze = if sitzt then EINSTELLUNG.AbseitsSitzend else EINSTELLUNG.AbseitsZuFuss
	local tief = selbstTief(pos)
	folge.selbstTief = tief
	local abstand = projiziere(pos.X, pos.Z, grenze, tief, pos.Y)
	folge.abstand = abstand
	local dx, dz = ziel.x - pos.X, ziel.z - pos.Z
	local luft = math.sqrt(dx * dx + dz * dz)
	zustand.luft = luft

	-- Angekommen? (nicht beim Job-Ziel: das endet, wenn der Server JobZielPos löscht)
	if echt and ziel.art ~= "JobZiel" then
		local radius = folge.ankunft
		if sitzt then
			radius = math.max(radius, EINSTELLUNG.AnkunftSitzend)
		end
		local gebiet = folge.ankunftGebiet
		-- im Stollen unter einem Ziel auf dem Hang (oder umgekehrt) ist man nicht angekommen
		local andereSeite = tief ~= nil and punktZahl >= 2 and rTief[punktZahl] ~= tief
		if luft < radius and (gebiet == nil or imGebiet(gebiet, pos.X, pos.Z)) and not andereSeite then
			angekommen()
			return
		end
	end

	-- Abseits der Route: nach kurzer Zeit neu rechnen (höchstens alle 1,5 s).
	-- Ohne Figur (nur Kamera, z. B. beim Wiedereinstieg) wird nicht neu gerechnet.
	if abstand > grenze and punktZahl >= 2 and echt then
		zustand.abseits = true
		local seit = folge.abseitsSeit or jetzt
		folge.abseitsSeit = seit
		if jetzt - seit >= EINSTELLUNG.AbseitsZeit and jetzt - folge.letzteNeu >= EINSTELLUNG.NeuFruehestens then
			neuRoutenSpaeter()
		end
	else
		zustand.abseits = false
		folge.abseitsSeit = nil
	end

	if not sichtbar then
		versteckeAlles()
		return
	end
	if not sichereWelt() then
		versteckeGui()
		return
	end
	sichereGui()
	miss(jetzt)
	zeigePfeile(jetzt)
	if ziel.art == "JobZiel" then
		-- Marke, Säule und Randpfeil zeigt das Hud
		versteckeSaeule()
		versteckeGui()
		return
	end
	local boden = zielBodenY()
	local einblend = 1
	local seit = jetzt - folge.zielSeit
	if seit < 0.6 then
		einblend = math.max(0.05, easeOutBack(seit / 0.6))
	end
	local puls = (1 + 0.05 * math.sin(jetzt * 3.2)) * einblend
	zeigeSaeule(boden, luft)
	local ankerPos = Vector3.new(ziel.x, boden + EINSTELLUNG.MarkeHoehe, ziel.z)
	zeigeMarke(ankerPos, luft, puls)
	zeigeRandpfeil(ankerPos, zustand.rest or luft, puls)
end

-- JobZielPos hat sich geändert (Art "JobZiel": mitgehen bzw. beenden)
local function jobZielGeaendert()
	local wert = spieler:GetAttribute("JobZielPos")
	jobZielPos = if typeof(wert) == "Vector3" then wert else nil
	local ziel = zustand.ziel
	if not zustand.aktiv or not ziel or ziel.art ~= "JobZiel" then
		return
	end
	local p = jobZielPos
	if not p then
		beendeIntern("jobEnde")
		return
	end
	local dx, dz = p.X - ziel.x, p.Z - ziel.z
	if dx * dx + dz * dz > EINSTELLUNG.ZielSprung * EINSTELLUNG.ZielSprung then
		ziel.x, ziel.z = p.X, p.Z
		folge.zielY = p.Y
		neuRoutenSpaeter() -- verteilt über ein paar Bilder; bis dahin bleibt die alte Route
	end
end

-- Lobby (Studio): Attribut "Bereich" vom Server
local function bereichGeaendert()
	inLobby = spieler:GetAttribute("Bereich") == "Lobby"
	if inLobby then
		versteckeAlles()
	end
end

----------------------------------------------------------------------
-- Öffentliche Funktionen
----------------------------------------------------------------------

local ARTEN = { Job = true, Ort = true, Punkt = true, JobZiel = true }
local STANDARD_NAME = { Job = "Job", Ort = "Ziel", Punkt = "Wegpunkt", JobZiel = "Job-Ziel" }

-- Neues Ziel setzen (ersetzt ein altes). Liefert true, wenn es geklappt hat.
function Navi.setzeZiel(neuesZiel: any): boolean
	if typeof(neuesZiel) ~= "table" or not ARTEN[neuesZiel.art] then
		return false
	end
	local art = neuesZiel.art
	local x, z = neuesZiel.x, neuesZiel.z
	if art == "JobZiel" then
		local wert = spieler:GetAttribute("JobZielPos")
		jobZielPos = if typeof(wert) == "Vector3" then wert else nil
		local p = jobZielPos
		if not p then
			return false -- kein Job-Ziel da
		end
		x, z = p.X, p.Z
	end
	if not istZahl(x) or not istZahl(z) then
		return false
	end
	local id = if typeof(neuesZiel.id) == "string" then neuesZiel.id else nil
	if art == "Ort" or art == "Job" then
		local nx, nz = naviPunktFuer(id)
		if nx and nz then
			x, z = nx, nz
		end
		x, z = trockenerPunkt(x, z)
	end
	local name = if typeof(neuesZiel.name) == "string" and neuesZiel.name ~= ""
		then neuesZiel.name
		else STANDARD_NAME[art]
	local symbol = if typeof(neuesZiel.symbol) == "string" and neuesZiel.symbol ~= "" then neuesZiel.symbol else "📍"
	local ziel = { art = art, id = id, name = name, symbol = symbol, x = x, z = z }

	zustand.ziel = ziel
	zustand.aktiv = true
	zustand.abseits = false
	zustand.luft = nil
	folge.zielNummer += 1
	folge.zielSeit = os.clock()
	folge.abseitsSeit = nil
	folge.zielY = if art == "JobZiel" and jobZielPos then (jobZielPos :: Vector3).Y else nil
	folge.ankunft, folge.ankunftGebiet = ankunftFuer(ziel)
	saeuleBei = nil
	zeigeZielDaten(ziel)
	local ok, geklappt = pcall(rechneRoute)
	if not ok or not geklappt then
		-- Noch keine Figur und keine Kamera: Route kommt im nächsten Bild
		punktZahl = 0
		zustand.route = nil
		zustand.version += 1
		folge.letzteNeu = -math.huge
	end
	klang("NaviStart")
	return true
end

-- Navigation beenden: "abgebrochen" (Standard, mit Ton), "angekommen" oder "jobEnde"
function Navi.beende(grund: string?)
	beendeIntern(grund)
end

-- Das aktuelle Ziel (nicht verändern!) oder nil
function Navi.ziel(): any
	return zustand.ziel
end

-- Route und Fortschritt (nur lesen!), siehe `zustand` oben
function Navi.zustand(): any
	return zustand
end

-- Alles aus- (false) oder einblenden (true). Das Ziel bleibt dabei erhalten.
function Navi.setzeSichtbar(an: boolean)
	sichtbar = an ~= false
	if not sichtbar then
		versteckeAlles()
	end
end

-- Straßennetz im Hintergrund bauen (über mehrere Bilder verteilt, wie die Karte)
local netzZeit: number? = nil
local function baueNetz()
	local shared = ReplicatedStorage:WaitForChild("Shared", 30)
	local modul = shared and shared:WaitForChild("Weltkarte", 30)
	if not modul or not modul:IsA("ModuleScript") then
		return -- ohne Weltkarte gibt es nur gerade Linien (die Karte meldet das schon)
	end
	local ok, w = pcall(require, modul)
	if not ok or typeof(w) ~= "table" then
		return
	end
	W = w
	local wf = Wegfinder
	if not wf or typeof(wf.neu) ~= "function" then
		return
	end
	local t0 = os.clock()
	local ok2, ergebnis = pcall(wf.neu, w, neuePause())
	if not ok2 or typeof(ergebnis) ~= "table" then
		warn("[Jelly Harbor] Navi: Straßennetz konnte nicht gebaut werden: " .. tostring(ergebnis))
		return
	end
	netz = ergebnis
	netzZeit = os.clock() - t0
	zustand.netzBereit = true
	-- Ein Ziel, das schon vorher gesetzt war, bekommt jetzt die richtige Route
	if zustand.aktiv then
		neuRoutenSpaeter()
	end
end

-- Startet die Navigation. Kehrt sofort zurück; das Straßennetz wird im Hintergrund gebaut.
function Navi.start()
	if gestartet then
		return
	end
	gestartet = true
	Klaenge = holeModul("Klaenge")
	Hud = holeModul("Hud")
	Wegfinder = holeModul("Wegfinder")

	geschuetzt("JobZiel", jobZielGeaendert)
	spieler:GetAttributeChangedSignal("JobZielPos"):Connect(function()
		geschuetzt("JobZiel", jobZielGeaendert)
	end)
	geschuetzt("Bereich", bereichGeaendert)
	spieler:GetAttributeChangedSignal("Bereich"):Connect(function()
		geschuetzt("Bereich", bereichGeaendert)
	end)
	RunService.RenderStepped:Connect(function()
		geschuetzt("Schritt", schritt)
	end)
	task.spawn(function()
		geschuetzt("Netz", baueNetz)
	end)
end

-- Für Tests
Navi._intern = {
	EINSTELLUNG = EINSTELLUNG,
	schritt = schritt,
	projiziere = projiziere,
	rechneRoute = rechneRoute,
	trockenerPunkt = trockenerPunkt,
	randPlatz = randPlatz,
	netz = function()
		return netz
	end,
	netzZeit = function()
		return netzZeit
	end,
	-- Netz austauschen (nil = wie vor dem Aufbau); mit einem Netz wird ein laufendes Ziel neu gerechnet
	setzeNetz = function(n: any)
		netz = n
		zustand.netzBereit = n ~= nil
		if n and zustand.aktiv then
			neuRoutenSpaeter()
		end
	end,
	teile = function()
		return { ordner = ordner, saeule = saeule, anker = anker, pfeile = pfeilTeile, pfeilAn = pfeilAn }
	end,
	gui = function()
		return { marke = marke, markeText = markeText, pfeil = pfeilHalter, pfeilText = pfeilText }
	end,
	folge = folge,
	letzterGrund = function()
		return letzterGrund
	end,
}

return Navi
