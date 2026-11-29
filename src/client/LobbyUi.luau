-- Anzeige für die Lobby "Wackelkai":
--   * Willkommen beim ersten Betreten der Lobby (einmal pro Sitzung)
--   * Bord-Anzeige, solange man auf einer Fähre steht (Plätze, Countdown, "Jetzt ablegen" für den Kapitän)
--   * Fahrt-Bildschirm beim Ablegen (wird auch an den Teleport übergeben, siehe Ankunft.client.luau)
--   * Fähren-Animation: Boote mit dem Tag "LobbyFaehre" fahren auf dem Client hinaus und kommen zurück
--   * Hud und Karte passend zum Bereich (Lobby oder Spiel) umschalten
--
-- Der Server (Lobby.luau) schreibt Attribute an die Boote und an den Spieler und schickt Ereignisse
-- über ReplicatedStorage.Remotes.Lobby. Diese Datei liest nur und schickt höchstens "Ablegen".

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Hud = require(script.Parent.Hud)
local Karte = require(script.Parent.Karte)

local LobbyUi = {}

local spieler = Players.LocalPlayer

-- Klänge (Klaenge.luau): Fehlt das Modul oder geht dort etwas schief, bleibt die Lobby einfach still.
local Klaenge: any = nil
do
	local ok, ergebnis = pcall(function()
		local modul = script.Parent:FindFirstChild("Klaenge")
		return if modul and modul:IsA("ModuleScript") then require(modul) else nil
	end)
	if ok and typeof(ergebnis) == "table" then
		Klaenge = ergebnis
	end
end
local function klang(name: string, wert: number?)
	local k = Klaenge
	if k and typeof(k.spiele) == "function" then
		pcall(k.spiele, name, wert)
	end
end
local klangAnBord = false -- für den Ein- und Aussteige-Klang: waren wir eben noch an Bord?
local klangAbfahrtZeit = -math.huge -- wann der Abfahrts-Klang kam (danach kein Aussteige-Klang)

----------------------------------------------------------------------
-- Einstellungen (fehlt etwas in Config.Lobby, gilt der Wert hier)
----------------------------------------------------------------------

-- Gleiche Grenzen wie auf dem Server (Lobby.luau), damit Anzeige und Logik zusammenpassen
local GRENZEN: { [string]: { number } } = {
	FahrtDauer = { 3, 600 },
	MaxSpieler = { 1, 50 },
}

local function lobbyWert(name: string, standard: number): number
	local lobby = (Config :: any).Lobby
	local wert = if typeof(lobby) == "table" then lobby[name] else nil
	if typeof(wert) == "number" and wert == wert then
		local g = GRENZEN[name]
		return if g then math.clamp(wert, g[1], g[2]) else wert
	end
	return standard
end

local TAG = "LobbyFaehre"
local AUS_DAUER = 12 -- so lange fährt das Boot sichtbar hinaus (Sekunden)
local AUS_WEG = 260 -- so weit (Studs) fährt es dabei
local AUS_KURVE = 34 -- seitliche Kurve am Ende der Ausfahrt (Studs)
local AUSBLENDEN = 2.5 -- die letzten Sekunden der Ausfahrt verblasst das Boot
local RUECK_DAUER = 6 -- so lange gleitet es am Ende zurück an den Liegeplatz
local RUECK_WEG = 110 -- von so weit draußen kommt es zurück
local PARKEN = CFrame.new(0, -60, -4000) -- "unsichtbar weit weg" (relativ zum Liegeplatz)
local WILLKOMMEN_DAUER = 6
local SICHERHEITSNETZ = 25 -- so lange darf der Fahrt-Bildschirm höchstens ohne Antwort stehen

----------------------------------------------------------------------
-- Farben und Maße (wie Hud.luau und ShopUi.luau)
----------------------------------------------------------------------

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local FARBE = {
	Tinte = rgb(62, 70, 118),
	Creme = rgb(255, 251, 243),
	CremeUnten = rgb(244, 236, 255),
	Weiss = rgb(255, 255, 255),
	Blau = rgb(122, 176, 255),
	BlauHell = rgb(186, 218, 255),
	Rosa = rgb(255, 160, 190),
	RosaHell = rgb(255, 208, 222),
	Mint = rgb(140, 222, 190),
	MintHell = rgb(200, 244, 224),
	MintDunkel = rgb(84, 190, 152),
	Lavendel = rgb(190, 170, 255),
	LavendelHell = rgb(226, 214, 255),
	Gelb = rgb(255, 226, 130),
	GelbHell = rgb(255, 244, 196),
	Grau = rgb(200, 200, 214),
	MeerOben = rgb(150, 226, 246),
	MeerMitte = rgb(104, 180, 240),
	MeerUnten = rgb(70, 116, 214),
}

-- Glibbs sind immer blau (wie im Spiel, Config.Farben.Glibb)
local GLIBB_FARBE: Color3 = rgb(64, 140, 255)
do
	local farben = (Config :: any).Farben
	if type(farben) == "table" and typeof(farben.Glibb) == "Color3" then
		GLIBB_FARBE = farben.Glibb
	end
end

-- Fähren-Farben nach dem Namen (Erdbeer-Fähre usw.), sonst nach der Nummer
local FAEHREN_FARBEN = {
	{ "Erdbeer", rgb(255, 150, 186) },
	{ "Minz", rgb(124, 220, 182) },
	{ "Zitronen", rgb(255, 220, 96) },
	{ "Blaubeer", rgb(136, 168, 255) },
	{ "Pfirsich", rgb(255, 186, 140) },
	{ "Trauben", rgb(190, 160, 255) },
}

local SCHRIFT = Enum.Font.FredokaOne
local SCHRIFT_KLEIN = Enum.Font.GothamBold
local RAND = 16

----------------------------------------------------------------------
-- Hilfsfunktionen (gleiche Bauweise wie im Hud)
----------------------------------------------------------------------

local function sicher(objekt: Instance, eigenschaft: string, wert: any)
	pcall(function()
		(objekt :: any)[eigenschaft] = wert
	end)
end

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
	local s = neu("UIStroke", { Color = farbe, Thickness = dicke, Transparency = transparenz or 0 }, gui)
	sicher(s, "ApplyStrokeMode", Enum.ApplyStrokeMode.Border)
	return s
end

local function verlauf(gui: GuiObject, oben: Color3, unten: Color3, mitte: Color3?)
	local punkte = { ColorSequenceKeypoint.new(0, oben), ColorSequenceKeypoint.new(1, unten) }
	if mitte then
		table.insert(punkte, 2, ColorSequenceKeypoint.new(0.5, mitte))
	end
	return neu("UIGradient", { Color = ColorSequence.new(punkte), Rotation = 90 }, gui)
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

local function kreis(parent: Instance, name: string, groesse: UDim2, position: UDim2, farbe: Color3, z: number): Frame
	local f = neu("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		Size = groesse,
		BackgroundColor3 = farbe,
		BorderSizePixel = 0,
		ZIndex = z,
	}, parent)
	ecken(f)
	return f
end

-- Panel mit weichem Schatten (wie im Hud): Gruppe (Lage, UIScale) + Schatten + Fläche
local function panel(
	parent: Instance,
	name: string,
	groesse: UDim2,
	position: UDim2,
	anker: Vector2,
	oben: Color3,
	unten: Color3,
	randFarbe: Color3,
	radius: number
): (Frame, Frame, UIScale, UIStroke)
	local gruppe = neu("Frame", {
		Name = name,
		BackgroundTransparency = 1,
		Size = groesse,
		Position = position,
		AnchorPoint = anker,
	}, parent)
	local skala = neu("UIScale", { Scale = 1 }, gruppe)
	local schatten = neu("Frame", {
		Name = "Schatten",
		BackgroundColor3 = FARBE.Tinte,
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromOffset(0, 5),
		ZIndex = 1,
	}, gruppe)
	ecken(schatten, radius)
	local flaeche = neu("Frame", {
		Name = "Flaeche",
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, gruppe)
	ecken(flaeche, radius)
	verlauf(flaeche, oben, unten)
	local rand = kontur(flaeche, randFarbe, 3)
	return gruppe, flaeche, skala, rand
end

-- Weißer Glanzstreifen oben (wirkt wie Gelee)
local function glanz(flaeche: GuiObject, zIndex: number)
	local g = neu("Frame", {
		Name = "Glanz",
		BackgroundColor3 = FARBE.Weiss,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 4),
		Size = UDim2.new(1, -16, 0.32, 0),
		ZIndex = zIndex,
	}, flaeche)
	ecken(g)
	neu("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, g)
end

local function tween(objekt: Instance, dauer: number, ziel: { [string]: any }, stil: Enum.EasingStyle?)
	local t = TweenService:Create(objekt, TweenInfo.new(dauer, stil or Enum.EasingStyle.Quad), ziel)
	t:Play()
	return t
end

local function textBreite(text: string, groesse: number, font: Enum.Font): number
	local ok, masse = pcall(function()
		return TextService:GetTextSize(text, groesse, font, Vector2.new(4000, 200))
	end)
	if ok and typeof(masse) == "Vector2" then
		return masse.X
	end
	return #text * groesse * 0.55
end

local function istTouchGeraet(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function mitController(): boolean
	local ok, ja = pcall(function()
		return UserInputService.GamepadEnabled
	end)
	return ok and ja == true
end

local function bildschirmGroesse(): Vector2
	local kamera = Workspace.CurrentCamera
	return if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
end

-- Wie das Hud: auf kleinen Bildschirmen alles kleiner (nie größer als 1)
local function grundSkala(): number
	local vp = bildschirmGroesse()
	return math.clamp(math.min(vp.X / 1100, vp.Y / 640), 0.6, 1)
end

local function serverZeit(): number
	local ok, t = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return if ok and typeof(t) == "number" then t else os.clock()
end

-- Fehler in Takt-Funktionen nur einmal melden
local gemeldet: { [string]: boolean } = {}
local function geschuetzt(name: string, f: (...any) -> (), ...: any)
	local ok, fehler = pcall(f, ...)
	if not ok and not gemeldet[name] then
		gemeldet[name] = true
		warn("[Jelly Harbor] LobbyUi (" .. name .. "): " .. tostring(fehler))
	end
end

----------------------------------------------------------------------
-- Ganze Gruppen sanft ein- und ausblenden
--   Jedes Teil merkt sich seine "volle" Transparenz als Attribut (BasisHg, BasisText, ...).
--   So geht das auch nach dem Teleport noch (Ankunft.client.luau liest dieselben Attribute).
----------------------------------------------------------------------

local function merkeDeckkraft(wurzel: Instance)
	local liste = wurzel:GetDescendants()
	table.insert(liste, wurzel)
	for _, o in liste do
		if o:IsA("GuiObject") then
			o:SetAttribute("BasisHg", (o :: any).BackgroundTransparency)
			if o:IsA("TextLabel") or o:IsA("TextButton") then
				o:SetAttribute("BasisText", (o :: any).TextTransparency)
				o:SetAttribute("BasisKontur", (o :: any).TextStrokeTransparency)
			end
		elseif o:IsA("UIStroke") then
			o:SetAttribute("BasisRand", (o :: any).Transparency)
		end
	end
end

-- a = 1: ganz sichtbar, a = 0: unsichtbar
local function setzeDeckkraft(wurzel: Instance, a: number)
	local liste = wurzel:GetDescendants()
	table.insert(liste, wurzel)
	local function mix(basis: any): number
		local b = if typeof(basis) == "number" then basis else 0
		return 1 - (1 - b) * a
	end
	for _, o in liste do
		local hg = o:GetAttribute("BasisHg")
		if hg ~= nil then
			(o :: any).BackgroundTransparency = mix(hg)
			local tx = o:GetAttribute("BasisText")
			if tx ~= nil then
				(o :: any).TextTransparency = mix(tx);
				(o :: any).TextStrokeTransparency = mix(o:GetAttribute("BasisKontur"))
			end
		else
			local rand = o:GetAttribute("BasisRand")
			if rand ~= nil then
				(o :: any).Transparency = mix(rand)
			end
		end
	end
end

-- Blendet von "von" nach "bis" (Deckkraft) in "dauer" Sekunden. Ein neuer Aufruf für dieselbe
-- Wurzel bricht den alten ab. Läuft über Heartbeat und trennt sich am Ende wieder.
local blendNummer: { [Instance]: number } = {}
local function blende(wurzel: Instance, von: number, bis: number, dauer: number, fertig: (() -> ())?)
	local nummer = (blendNummer[wurzel] or 0) + 1
	blendNummer[wurzel] = nummer
	local start = os.clock()
	setzeDeckkraft(wurzel, von)
	local verbindung: RBXScriptConnection? = nil
	verbindung = RunService.Heartbeat:Connect(function()
		if blendNummer[wurzel] ~= nummer then
			if verbindung then
				verbindung:Disconnect()
			end
			return
		end
		local k = math.clamp((os.clock() - start) / math.max(dauer, 0.01), 0, 1)
		local e = k * k * (3 - 2 * k)
		geschuetzt("Blenden", setzeDeckkraft, wurzel, von + (bis - von) * e)
		if k >= 1 then
			if verbindung then
				verbindung:Disconnect()
			end
			if fertig then
				geschuetzt("Blenden", fertig)
			end
		end
	end)
end

----------------------------------------------------------------------
-- Fähren (Boote mit Tag "LobbyFaehre", auch nachgestreamte)
----------------------------------------------------------------------

type Boot = {
	model: Model,
	basis: CFrame,
	teile: { BasePart },
	versatz: { CFrame }, -- Lage jedes Teils relativ zum Boot (einmal gemessen, damit nichts verrutscht)
	aktuell: CFrame, -- wo das Boot gerade steht (Pivot)
	guis: { [Instance]: boolean }, -- SurfaceGui/BillboardGui -> war eingeschaltet
	phase: string, -- "Liegt", "Faehrt", "Parkt", "Kommt"
	verblasst: number,
	verbindungen: { RBXScriptConnection },
}

local boote: { [Model]: Boot } = {}
local eigeneFaehre: number? = nil -- Fähre der eigenen Gruppe (bleibt für uns liegen)
local eigeneFaehreSeit = 0
local letzteFaehre: number? = nil -- zuletzt gesetztes Spieler-Attribut "Faehre"
local animVerbindung: RBXScriptConnection? = nil
local pruefeAnimation: () -> () = function() end

local function zahlAttr(o: Instance, name: string): number
	local w = o:GetAttribute(name)
	return if typeof(w) == "number" and w == w then w else 0
end

local function bootNummer(m: Model): number
	return zahlAttr(m, "Nummer")
end

-- Seite der Kurve beim Hinausfahren (lokales X des Boots): Jede Fähre biegt von der Mitte des
-- Anlegers weg, damit sich Nachbarn, die gleichzeitig ablegen, nicht kreuzen. Fähre 1 liegt auf
-- der +X-Seite, die mittlere Fähre fährt mit ihr. Gleiche Anzahl wie in LobbyBau (1 bis 4).
local function ausfahrtSeite(nummer: number): number
	local n = math.clamp(math.floor(lobbyWert("Faehren", 3)), 1, 4)
	return if nummer > (n + 1) / 2 then -1 else 1
end

local function bootName(m: Model?, nummer: number?): string
	if m then
		local n = m:GetAttribute("Name")
		if typeof(n) == "string" and n ~= "" then
			return n
		end
	end
	return "Fähre " .. tostring(nummer or "")
end

local function faehrenFarbe(m: Model?, nummer: number?): Color3
	if m then
		local f = m:GetAttribute("Farbe")
		if typeof(f) == "Color3" then
			return f
		end
	end
	local name = bootName(m, nummer)
	for _, eintrag in FAEHREN_FARBEN do
		if string.find(name, eintrag[1], 1, true) then
			return eintrag[2]
		end
	end
	local n = nummer or (if m then bootNummer(m) else 0)
	if n >= 1 then
		return FAEHREN_FARBEN[(n - 1) % #FAEHREN_FARBEN + 1][2]
	end
	return FARBE.Blau
end

-- Boot zur Nummer (nil, wenn es gerade nicht geladen ist)
local function bootZuNummer(nummer: number?): Model?
	if not nummer then
		return nil
	end
	for m in boote do
		if bootNummer(m) == nummer then
			return m
		end
	end
	return nil
end

local function setzeVerblasst(b: Boot, wert: number)
	wert = math.floor(wert * 30 + 0.5) / 30 -- in kleinen Stufen: spart Schreibvorgänge
	if b.verblasst == wert then
		return
	end
	b.verblasst = wert
	for _, teil in b.teile do
		if teil.Parent then
			sicher(teil, "LocalTransparencyModifier", wert)
		end
	end
	-- Schilder (SurfaceGui) werden von der Transparenz nicht erfasst: ab halb verblasst aus
	for g, warAn in b.guis do
		if g.Parent then
			sicher(g, "Enabled", warAn and wert < 0.5)
		end
	end
end

-- Boot an eine Stelle setzen: jedes Teil = neue Lage * gemessener Versatz. So verrutscht auch nach
-- vielen Bildern nichts (ein PivotTo pro Bild würde kleine Rechenfehler aufsummieren).
-- BulkMoveTo setzt alle Teile auf einmal; geht das nicht, Teil für Teil.
local function setzeBootLage(b: Boot, cf: CFrame)
	b.aktuell = cf
	local teile, lagen = {}, {}
	for i, teil in b.teile do
		if teil.Parent then
			table.insert(teile, teil)
			table.insert(lagen, cf * b.versatz[i])
		end
	end
	local ok = pcall(function()
		Workspace:BulkMoveTo(teile, lagen, Enum.BulkMoveMode.FireCFrameChanged)
	end)
	if not ok then
		for i, teil in teile do
			teil.CFrame = lagen[i]
		end
	end
end

-- Wo steht das Boot gerade? (Lage, Verblassen, Phase)
local function bootLage(b: Boot, jetzt: number): (CFrame, number, string)
	local m = b.model
	local basis = b.basis
	local fahrt = zahlAttr(m, "Fahrt")
	if m:GetAttribute("Zustand") ~= "Unterwegs" or fahrt <= 0 or bootNummer(m) == eigeneFaehre then
		return basis, 0, "Liegt"
	end
	local gesamt = lobbyWert("FahrtDauer", 20)
	local t = jetzt - fahrt
	local aus = math.min(AUS_DAUER, gesamt * 0.6)
	local rueck = math.min(RUECK_DAUER, gesamt * 0.3)
	if gesamt > 0 and t < 0 and t > -10 then
		-- Unsere Uhr geht gegenüber dem Server etwas nach: Das Boot fährt gleich los.
		-- (Eigene Phase, damit der Takt weiterläuft und den Start nicht verpasst.)
		return basis, 0, "Gleich"
	end
	if gesamt <= 0 or t < 0 or t >= gesamt then
		return basis, 0, "Liegt"
	end
	-- leichtes Wellen-Wippen und Schaukeln
	local wippen = CFrame.new(0, math.sin(t * 2.1) * 0.35, 0)
		* CFrame.Angles(math.sin(t * 1.3) * 0.012, 0, math.sin(t * 1.7) * 0.03)
	if t < aus then
		-- langsam anfahren, dann zügig hinaus, am Ende eine sanfte Kurve
		local u = t / aus
		local strecke = AUS_WEG * aus / AUS_DAUER -- kurze FahrtDauer: kürzerer Weg, gleiches Tempo
		local weg = strecke * u * u * (2 - u)
		local seite = ausfahrtSeite(bootNummer(m))
		local quer = seite * AUS_KURVE * u * u * u
		local dWeg = strecke * (4 * u - 3 * u * u)
		local dQuer = seite * AUS_KURVE * 3 * u * u
		local drehung = -math.atan2(dQuer, math.max(dWeg, 0.001))
		local blende = math.min(AUSBLENDEN, aus * 0.4) -- bei kurzer FahrtDauer anteilig kürzer
		local verblasst = math.clamp((t - (aus - blende)) / blende, 0, 1)
		return basis * CFrame.new(quer, 0, -weg) * CFrame.Angles(0, drehung, 0) * wippen, verblasst, "Faehrt"
	elseif t < gesamt - rueck then
		return basis * PARKEN, 1, "Parkt"
	end
	-- zurück an den Liegeplatz gleiten (mit dem Heck voran, wird immer langsamer)
	local u = (t - (gesamt - rueck)) / rueck
	local weg = RUECK_WEG * rueck / RUECK_DAUER * (1 - u) ^ 3
	local daempfung = CFrame.new():Lerp(wippen, 1 - u)
	local verblasst = math.clamp(1 - (t - (gesamt - rueck)) / math.min(1.5, rueck * 0.5), 0, 1)
	return basis * CFrame.new(0, 0, -weg) * daempfung, verblasst, "Kommt"
end

-- Ein Schritt für alle Boote. Liefert true, solange noch etwas zu tun ist.
local function bootSchritt(): boolean
	local jetzt = serverZeit()
	local nochWas = false
	for _, b in boote do
		local cf, verblasst, phase = bootLage(b, jetzt)
		local bewegt = phase == "Faehrt" or phase == "Kommt"
		if bewegt or phase ~= b.phase then
			-- Parken und Liegen nur einmal setzen, Fahren in jedem Frame
			setzeBootLage(b, cf)
			setzeVerblasst(b, verblasst)
			b.phase = phase
		end
		if phase ~= "Liegt" then
			nochWas = true
		end
	end
	return nochWas
end

pruefeAnimation = function()
	if eigeneFaehre and os.clock() - eigeneFaehreSeit > lobbyWert("FahrtDauer", 20) + 10 then
		eigeneFaehre = nil -- Sicherheitsnetz, falls "Wartet" nie ankam
	end
	local nochWas = false
	geschuetzt("Boote", function()
		nochWas = bootSchritt()
	end)
	if nochWas and not animVerbindung then
		animVerbindung = RunService.Heartbeat:Connect(function()
			local weiter = false
			geschuetzt("Boote", function()
				weiter = bootSchritt()
			end)
			if not weiter and animVerbindung then
				animVerbindung:Disconnect()
				animVerbindung = nil
			end
		end)
	end
end

-- bezug = wo das Boot laut Server gerade steht (beim Anmelden: Pivot; später nachgeladene Teile
-- kommen immer mit ihrer Server-Lage am Liegeplatz an, also Basis)
local function sammleTeile(b: Boot, o: Instance, bezug: CFrame)
	if o:IsA("BasePart") then
		table.insert(b.teile, o)
		table.insert(b.versatz, bezug:Inverse() * o.CFrame)
	elseif o:IsA("SurfaceGui") or o:IsA("BillboardGui") then
		b.guis[o] = (o :: any).Enabled
	end
end

local function meldeBootAb(m: Instance)
	local b = boote[m :: Model]
	if not b then
		return
	end
	boote[m :: Model] = nil
	for _, v in b.verbindungen do
		v:Disconnect()
	end
end

local function meldeBootAn(o: Instance)
	if not o:IsA("Model") or boote[o] then
		return
	end
	local m = o :: Model
	local basis = m:GetAttribute("Basis")
	local b: Boot = {
		model = m,
		basis = if typeof(basis) == "CFrame" then basis else m:GetPivot(),
		teile = {},
		versatz = {},
		aktuell = m:GetPivot(),
		guis = {},
		phase = "Liegt",
		verblasst = 0,
		verbindungen = {},
	}
	for _, d in m:GetDescendants() do
		sammleTeile(b, d, b.aktuell)
	end
	boote[m] = b
	table.insert(
		b.verbindungen,
		m.DescendantAdded:Connect(function(d)
			if not (d:IsA("BasePart") or d:IsA("SurfaceGui") or d:IsA("BillboardGui")) then
				return
			end
			sammleTeile(b, d, b.basis)
			-- Nachgeladen, während das Boot unterwegs ist: gleich an die richtige Stelle und
			-- passend verblasst (beim nächsten Schritt alles neu setzen)
			if b.phase ~= "Liegt" then
				b.phase = ""
				b.verblasst = -1
				pruefeAnimation()
			end
		end)
	)
	table.insert(
		b.verbindungen,
		m:GetAttributeChangedSignal("Basis"):Connect(function()
			local neuBasis = m:GetAttribute("Basis")
			if typeof(neuBasis) == "CFrame" then
				b.basis = neuBasis
				b.phase = "" -- beim nächsten Schritt neu setzen
				pruefeAnimation()
			end
		end)
	)
	for _, name in { "Zustand", "Fahrt" } do
		table.insert(
			b.verbindungen,
			m:GetAttributeChangedSignal(name):Connect(function()
				if name == "Zustand" and m:GetAttribute("Zustand") == "Wartet" and bootNummer(m) == eigeneFaehre then
					eigeneFaehre = nil -- unsere Fähre ist wieder da
				end
				pruefeAnimation()
			end)
		)
	end
	-- Nachgestreamt mitten in der Fahrt? Dann gleich an die richtige Stelle.
	b.phase = ""
	pruefeAnimation()
end

----------------------------------------------------------------------
-- Glibb-Tropfen aus Frames (für Willkommen und Fahrt-Bildschirm)
--   Körper = Kreis, Spitze = gedrehtes Quadrat, dazu Glanz, Augen, Bäckchen und ein Lächeln.
--   Alle Maße sind Anteile am Halter: Wer den Halter staucht, staucht den ganzen Tropfen.
----------------------------------------------------------------------

local function baueGlibb(
	parent: Instance,
	name: string,
	groesse: UDim2,
	position: UDim2,
	farbe: Color3,
	z: number
): Frame
	local halter = neu("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		Size = groesse,
		BackgroundTransparency = 1,
		ZIndex = z,
	}, parent)
	local hell = farbe:Lerp(FARBE.Weiss, 0.45)
	-- weicher heller Schein dahinter, damit der Tropfen auf jedem Grund gut zu sehen ist
	local schein = kreis(halter, "Schein", UDim2.fromScale(1.22, 1.1), UDim2.fromScale(0.5, 0.56), FARBE.Weiss, z)
	schein.BackgroundTransparency = 0.72
	local spitze = neu("Frame", {
		Name = "Spitze",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
		Size = UDim2.fromScale(0.62, 0.555),
		Rotation = 45,
		BackgroundColor3 = farbe,
		BorderSizePixel = 0,
		ZIndex = z + 1,
	}, halter)
	neu("UICorner", { CornerRadius = UDim.new(0.22, 0) }, spitze)
	local koerper = kreis(halter, "Koerper", UDim2.fromScale(1, 0.893), UDim2.fromScale(0.5, 0.554), farbe, z + 1)
	-- etwas dunklerer Bauch unten (wirkt rund)
	local bauch = kreis(
		koerper,
		"Bauch",
		UDim2.fromScale(0.86, 0.5),
		UDim2.fromScale(0.5, 0.72),
		farbe:Lerp(FARBE.Tinte, 0.12),
		z + 2
	)
	bauch.BackgroundTransparency = 0.55
	-- Glanz oben links
	local glanzFleck =
		kreis(halter, "Glanz", UDim2.fromScale(0.3, 0.17), UDim2.fromScale(0.32, 0.36), FARBE.Weiss, z + 3)
	glanzFleck.BackgroundTransparency = 0.35
	glanzFleck.Rotation = -30
	local punkt = kreis(halter, "Glanzpunkt", UDim2.fromScale(0.08, 0.07), UDim2.fromScale(0.5, 0.27), hell, z + 3)
	punkt.BackgroundTransparency = 0.2
	-- Augen mit Glitzer
	for i, x in { 0.37, 0.63 } do
		local auge =
			kreis(halter, "Auge" .. i, UDim2.fromScale(0.11, 0.135), UDim2.fromScale(x, 0.58), FARBE.Tinte, z + 4)
		kreis(auge, "Glitzer", UDim2.fromScale(0.42, 0.36), UDim2.fromScale(0.66, 0.3), FARBE.Weiss, z + 5)
	end
	-- Bäckchen
	for i, x in { 0.25, 0.75 } do
		local backe =
			kreis(halter, "Backe" .. i, UDim2.fromScale(0.14, 0.07), UDim2.fromScale(x, 0.7), FARBE.Rosa, z + 4)
		backe.BackgroundTransparency = 0.3
	end
	-- Lächeln: Ring, von dem nur die untere Hälfte zu sehen ist
	local mund = neu("Frame", {
		Name = "Mund",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.66),
		Size = UDim2.fromScale(0.2, 0.09),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = z + 4,
	}, halter)
	local ring = neu("Frame", {
		Name = "Ring",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromScale(1, 2),
		BackgroundTransparency = 1,
		ZIndex = z + 4,
	}, mund)
	ecken(ring)
	local strich = kontur(ring, FARBE.Tinte, 3)
	-- Obere Hälfte des Rings unsichtbar machen. ClipsDescendants allein reicht nicht:
	-- Roblox schneidet nicht ab, sobald ein Eltern-Element gedreht ist (der Tropfen wippt).
	neu("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.55, 1),
			NumberSequenceKeypoint.new(0.6, 0),
			NumberSequenceKeypoint.new(1, 0),
		}),
	}, strich)
	return halter
end

----------------------------------------------------------------------
-- Zustand der Anzeige
----------------------------------------------------------------------

local gui: ScreenGui? = nil -- Willkommen und Bord-Anzeige
local fahrtGui: ScreenGui? = nil -- Fahrt-Bildschirm
local lobbyRemote: RemoteEvent? = nil
local inLobby: boolean? = nil -- nil = noch nicht entschieden
local willkommenGezeigt = false
local fahrtSichtbar = false

local function anzeigeHoehe(): (number, number)
	local g = gui
	if g then
		local ok, groesse = pcall(function()
			return g.AbsoluteSize
		end)
		if ok and typeof(groesse) == "Vector2" and groesse.X > 0 and groesse.Y > 0 then
			return groesse.X, groesse.Y
		end
	end
	local vp = bildschirmGroesse()
	return vp.X, vp.Y
end

----------------------------------------------------------------------
-- Willkommen (einmal pro Sitzung, etwa 6 Sekunden)
----------------------------------------------------------------------

local function zeigeWillkommen()
	local g = gui
	if willkommenGezeigt or not g then
		return
	end
	willkommenGezeigt = true
	local s = grundSkala()
	local freunde = math.max(1, math.floor(lobbyWert("MaxSpieler", 5)) - 1)
	local gruppe, flaeche, skala = panel(
		g,
		"Willkommen",
		UDim2.fromOffset(600, 122),
		UDim2.new(0.5, 0, 0, RAND + 58),
		Vector2.new(0.5, 0),
		FARBE.Creme,
		FARBE.CremeUnten,
		FARBE.Lavendel,
		28
	)
	glanz(flaeche, 3)
	-- kleines "Ahoi!"-Fähnchen oben links
	local fahne = neu("Frame", {
		Name = "Ahoi",
		Position = UDim2.fromOffset(22, -15),
		Size = UDim2.fromOffset(96, 30),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, flaeche)
	ecken(fahne)
	verlauf(fahne, FARBE.MintHell, FARBE.Mint)
	kontur(fahne, FARBE.Weiss, 3)
	schrift(fahne, {
		Name = "Text",
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -20, 1, -8),
		Text = "Ahoi!",
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.5,
		ZIndex = 7,
	})
	-- Glibb links
	local rund = kreis(flaeche, "Bild", UDim2.fromOffset(84, 84), UDim2.fromOffset(62, 64), FARBE.RosaHell, 3)
	verlauf(rund, FARBE.RosaHell, FARBE.Rosa)
	kontur(rund, FARBE.Weiss, 3)
	baueGlibb(rund, "Glibb", UDim2.fromScale(0.56, 0.63), UDim2.fromScale(0.5, 0.53), GLIBB_FARBE, 4)
	schrift(flaeche, {
		Name = "Titel",
		Position = UDim2.fromOffset(120, 18),
		Size = UDim2.new(1, -144, 0, 44),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Willkommen am Wackelkai!",
		ZIndex = 4,
	})
	schrift(flaeche, {
		Name = "Text",
		Position = UDim2.fromOffset(120, 66),
		Size = UDim2.new(1, -144, 0, 42),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		Font = SCHRIFT_KLEIN,
		TextTransparency = 0.12,
		Text = "Steig in eine Fähre. Sie bringt dich und bis zu " .. freunde .. (if freunde == 1
			then " Freund"
			else " Freunde") .. " in euer eigenes Spiel.",
		ZIndex = 4,
	})
	merkeDeckkraft(gruppe)
	skala.Scale = s * 0.7
	tween(skala, 0.5, { Scale = s }, Enum.EasingStyle.Back)
	blende(gruppe, 0, 1, 0.45)
	task.delay(WILLKOMMEN_DAUER - 0.7, function()
		if not gruppe.Parent then
			return
		end
		tween(skala, 0.7, { Scale = s * 0.9 })
		blende(gruppe, 1, 0, 0.7, function()
			gruppe:Destroy()
		end)
	end)
end

----------------------------------------------------------------------
-- Bord-Anzeige (unten in der Mitte, solange das Spieler-Attribut "Faehre" gesetzt ist)
----------------------------------------------------------------------

local BORD_B, BORD_H = 560, 112 -- Größe ohne Skala
local BORD_UEBERSTAND = 18 -- Namensschild ragt so weit nach oben heraus

type Bord = {
	gruppe: Frame,
	skala: UIScale,
	rand: UIStroke,
	namePille: Frame,
	nameVerlauf: UIGradient,
	nameText: TextLabel,
	kapitaen: Frame,
	plaetze: TextLabel,
	sitzReihe: Frame,
	countdown: TextLabel,
	countdownSkala: UIScale,
	hinweis: TextLabel,
	knopfGruppe: Frame,
	knopfSkala: UIScale,
	knopfVerlauf: UIGradient,
	knopfText: TextLabel,
	padZeichen: Frame,
	warten: Frame,
	wartenText: TextLabel,
}

local bord: Bord? = nil
local bordFaehre: number? = nil -- angezeigte Fähre (nil = Anzeige aus)
local bordNaechstes = 0 -- os.clock(), ab wann wieder geschrieben werden darf
local bordVerbindung: RBXScriptConnection? = nil
local gesperrtBis = 0 -- "Jetzt ablegen" nach dem Drücken 1 s gesperrt
local letzteSekunde = -1
local sitzAnzahl = -1
local sitzBelegt = -1
local sitzFarbe: Color3? = nil

local function farbVerlauf(oben: Color3, unten: Color3): ColorSequence
	return ColorSequence.new({ ColorSequenceKeypoint.new(0, oben), ColorSequenceKeypoint.new(1, unten) })
end

local function setzeText(label: TextLabel, text: string)
	if label.Text ~= text then
		label.Text = text
	end
end

local function baueBord(g: ScreenGui): (Bord, TextButton)
	local gruppe, flaeche, skala, rand = panel(
		g,
		"Bord",
		UDim2.fromOffset(BORD_B, BORD_H),
		UDim2.new(0.5, 0, 1, -RAND),
		Vector2.new(0.5, 1),
		FARBE.Creme,
		FARBE.CremeUnten,
		FARBE.Rosa,
		28
	)
	gruppe.Visible = false
	glanz(flaeche, 3)

	-- Namensschild in der Farbe der Fähre
	local namePille = neu("Frame", {
		Name = "Name",
		Position = UDim2.fromOffset(20, -BORD_UEBERSTAND),
		Size = UDim2.fromOffset(200, 34),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, flaeche)
	ecken(namePille)
	local nameVerlauf = verlauf(namePille, FARBE.RosaHell, FARBE.Rosa)
	kontur(namePille, FARBE.Weiss, 3)
	local nameText = schrift(namePille, {
		Name = "Text",
		Position = UDim2.fromOffset(14, 5),
		Size = UDim2.new(1, -28, 1, -10),
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.45,
		ZIndex = 7,
	})
	local kapitaen = neu("Frame", {
		Name = "Kapitaen",
		Position = UDim2.fromOffset(230, -BORD_UEBERSTAND + 3),
		Size = UDim2.fromOffset(120, 28),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 6,
	}, flaeche)
	ecken(kapitaen)
	verlauf(kapitaen, FARBE.GelbHell, FARBE.Gelb)
	kontur(kapitaen, FARBE.Weiss, 3)
	schrift(kapitaen, {
		Name = "Text",
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -20, 1, -8),
		Text = "⚓ Kapitän",
		ZIndex = 7,
	})

	-- links: Plätze
	local plaetze = schrift(flaeche, {
		Name = "Plaetze",
		Position = UDim2.fromOffset(22, 20),
		Size = UDim2.fromOffset(128, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 4,
	})
	local sitzReihe = neu("Frame", {
		Name = "Sitze",
		Position = UDim2.fromOffset(22, 52),
		Size = UDim2.fromOffset(128, 24),
		BackgroundTransparency = 1,
		ZIndex = 4,
	}, flaeche)

	-- Trennstriche
	for i, x in { 160, 384 } do
		neu("Frame", {
			Name = "Strich" .. i,
			Position = UDim2.fromOffset(x, 16),
			Size = UDim2.fromOffset(2, 64),
			BackgroundColor3 = FARBE.Lavendel,
			BackgroundTransparency = 0.55,
			BorderSizePixel = 0,
			ZIndex = 3,
		}, flaeche)
	end

	-- Mitte: großer Countdown und Hinweis
	local countdown = schrift(flaeche, {
		Name = "Countdown",
		Position = UDim2.fromOffset(172, 14),
		Size = UDim2.fromOffset(200, 52),
		ZIndex = 4,
	})
	local countdownSkala = neu("UIScale", { Scale = 1 }, countdown)
	local hinweis = schrift(flaeche, {
		Name = "Hinweis",
		Position = UDim2.fromOffset(22, 86),
		Size = UDim2.new(1, -44, 0, 18),
		Font = SCHRIFT_KLEIN,
		TextTransparency = 0.3,
		Text = "Zum Aussteigen einfach von Bord gehen",
		ZIndex = 4,
	})

	-- rechts: "Jetzt ablegen" (nur Kapitän) oder ein freundlicher Hinweis
	local knopfGruppe = neu("Frame", {
		Name = "Ablegen",
		Position = UDim2.fromOffset(396, 16),
		Size = UDim2.fromOffset(148, 62),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 4,
	}, flaeche)
	local knopfSkala = neu("UIScale", { Scale = 1 }, knopfGruppe)
	local knopfSchatten = neu("Frame", {
		Name = "Schatten",
		Position = UDim2.fromOffset(0, 4),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = FARBE.Tinte,
		BackgroundTransparency = 0.75,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, knopfGruppe)
	ecken(knopfSchatten, 20)
	local knopfFlaeche = neu("Frame", {
		Name = "Flaeche",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, knopfGruppe)
	ecken(knopfFlaeche, 20)
	local knopfVerlauf = verlauf(knopfFlaeche, FARBE.MintHell, FARBE.MintDunkel)
	kontur(knopfFlaeche, FARBE.Weiss, 3)
	glanz(knopfFlaeche, 6)
	local knopfText = schrift(knopfFlaeche, {
		Name = "Text",
		Position = UDim2.fromOffset(12, 14),
		Size = UDim2.new(1, -24, 1, -28),
		Text = "Jetzt ablegen",
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.45,
		ZIndex = 7,
	})
	-- Controller: kleines X-Zeichen an der Ecke
	local padZeichen = kreis(knopfGruppe, "PadX", UDim2.fromOffset(28, 28), UDim2.fromOffset(4, 4), FARBE.Blau, 8)
	kontur(padZeichen, FARBE.Weiss, 2)
	schrift(padZeichen, {
		Name = "Text",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.6, 0.6),
		Text = "X",
		TextColor3 = FARBE.Weiss,
		ZIndex = 9,
	})
	padZeichen.Visible = false
	local knopf = neu("TextButton", {
		Name = "Klick",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 10,
	}, knopfGruppe)

	local warten = neu("Frame", {
		Name = "Warten",
		Position = UDim2.fromOffset(396, 14),
		Size = UDim2.fromOffset(148, 66),
		BackgroundColor3 = FARBE.LavendelHell,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, flaeche)
	ecken(warten, 18)
	local wartenText = schrift(warten, {
		Name = "Text",
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.new(1, -16, 1, -16),
		TextWrapped = true,
		Text = "Der Kapitän kann früher ablegen",
		ZIndex = 5,
	})

	local b: Bord = {
		gruppe = gruppe,
		skala = skala,
		rand = rand,
		namePille = namePille,
		nameVerlauf = nameVerlauf,
		nameText = nameText,
		kapitaen = kapitaen,
		plaetze = plaetze,
		sitzReihe = sitzReihe,
		countdown = countdown,
		countdownSkala = countdownSkala,
		hinweis = hinweis,
		knopfGruppe = knopfGruppe,
		knopfSkala = knopfSkala,
		knopfVerlauf = knopfVerlauf,
		knopfText = knopfText,
		padZeichen = padZeichen,
		warten = warten,
		wartenText = wartenText,
	}
	return b, knopf
end

-- Sitzplätze als kleine Kreise; belegte Plätze sind kleine Glibbs in der Farbe der Fähre
local function zeichneSitze(b: Bord, anzahl: number, belegt: number, farbe: Color3)
	anzahl = math.clamp(anzahl, 1, 8)
	belegt = math.clamp(belegt, 0, anzahl)
	if anzahl == sitzAnzahl and belegt == sitzBelegt and farbe == sitzFarbe then
		return
	end
	sitzAnzahl, sitzBelegt, sitzFarbe = anzahl, belegt, farbe
	b.sitzReihe:ClearAllChildren()
	local abstand = math.min(26, 128 / anzahl)
	for i = 1, anzahl do
		local voll = i <= belegt
		local sitz = kreis(
			b.sitzReihe,
			"Sitz" .. i,
			UDim2.fromOffset(22, 22),
			UDim2.fromOffset(11 + (i - 1) * abstand, 12),
			if voll then farbe else FARBE.Weiss,
			5
		)
		kontur(sitz, if voll then FARBE.Weiss else FARBE.Grau, 2)
		if voll then
			for j, x in { 0.36, 0.64 } do
				kreis(sitz, "Auge" .. j, UDim2.fromOffset(4, 5), UDim2.fromScale(x, 0.48), FARBE.Tinte, 6)
			end
		end
	end
end

-- Lage und Größe: unten in der Mitte, über Meldungen nicht drüber, nicht auf Touch-Knöpfe
local function ordneBordAn()
	local b = bord
	if not b then
		return
	end
	local breite, hoehe = anzeigeHoehe()
	local s0 = grundSkala()
	local unten = if istTouchGeraet() then 12 else RAND
	-- PC: Steuerungshilfe unten links frei lassen (in der Lobby nur "[R] Plumpsen", ~150 px breit)
	local hilfeBreite = if inLobby == false then 330 else 150
	if not istTouchGeraet() and breite / 2 - BORD_B / 2 * s0 < RAND + hilfeBreite + 12 then
		unten = RAND + 22 + 10
	end
	-- Meldungen des Hud stehen bei 80 % der Höhe (halbe Höhe 23 px): möglichst darunter bleiben
	local meldungUnten = 0.8 * hoehe + 23 * s0 + 6
	local platz = hoehe - unten - meldungUnten
	-- (auf kleinen Handys reicht der Platz nicht: dann lieber lesbar bleiben, die Meldung liegt darüber)
	local s = math.clamp(platz / (BORD_H + BORD_UEBERSTAND), math.min(s0, math.max(0.6, s0 * 0.7)), s0)
	b.skala.Scale = s
	local halb = BORD_B / 2 * s
	local mitteX = breite / 2
	if istTouchGeraet() then
		-- Sprung- und Plumps-Knopf unten rechts (Maße wie im Hud)
		local klein = math.min(breite, hoehe) <= 500
		local knopfB = if klein then 200 else 290
		mitteX = math.min(mitteX, breite - knopfB - 8 - halb)
		mitteX = math.max(mitteX, halb + 8)
	end
	b.gruppe.Position = UDim2.new(0, math.floor(mitteX + 0.5), 1, -unten)
end

local function boardDaten(): (Model?, string, number, number, boolean)
	local m = bootZuNummer(bordFaehre)
	if not m then
		return nil, "Einsteigen", 1, math.floor(lobbyWert("MaxSpieler", 5)), false
	end
	local zustand = m:GetAttribute("Zustand")
	local max = zahlAttr(m, "MaxPlaetze")
	if max <= 0 then
		max = math.floor(lobbyWert("MaxSpieler", 5))
	end
	local kapitaen = zahlAttr(m, "Kapitaen")
	return m,
		if typeof(zustand) == "string" then zustand else "Einsteigen",
		math.max(1, zahlAttr(m, "Plaetze")),
		max,
		kapitaen ~= 0 and kapitaen == spieler.UserId
end

local function aktualisiereBord()
	local b = bord
	local nummer = bordFaehre
	if not b or not nummer then
		return
	end
	bordNaechstes = os.clock() + 0.25
	local m, zustand, plaetze, max, binKapitaen = boardDaten()
	local farbe = faehrenFarbe(m, nummer)
	local name = bootName(m, nummer)

	-- Name und Farbe
	if b.nameText.Text ~= name then
		b.nameText.Text = name
		local w = math.clamp(textBreite(name, 22, SCHRIFT) + 40, 140, 300)
		b.namePille.Size = UDim2.fromOffset(w, 34)
		b.kapitaen.Position = UDim2.fromOffset(20 + w + 10, -BORD_UEBERSTAND + 3)
	end
	if b.rand.Color ~= farbe then
		b.rand.Color = farbe
		b.nameVerlauf.Color = farbVerlauf(farbe:Lerp(FARBE.Weiss, 0.45), farbe)
	end

	-- Plätze
	setzeText(b.plaetze, string.format("%d/%d an Bord", plaetze, max))
	zeichneSitze(b, max, plaetze, farbe)

	-- Countdown
	local abfahrt = if m then zahlAttr(m, "Abfahrt") else 0
	local text
	local rest = -1
	if zustand == "Ablegen" or zustand == "Unterwegs" then
		text = "Leinen los!"
	elseif abfahrt > 0 then
		rest = math.max(0, math.ceil(abfahrt - serverZeit()))
		if rest <= 0 then
			text = "Gleich geht's los!"
		elseif plaetze >= max then
			text = string.format("Voll! Ablegen in %d s", rest)
		else
			text = string.format("Ablegen in %d s", rest)
		end
	else
		text = "Gleich geht's los!"
	end
	if b.countdown.Text ~= text then
		b.countdown.Text = text
		-- in den letzten 5 Sekunden hüpft die Zahl
		if rest >= 1 and rest <= 5 and rest ~= letzteSekunde then
			b.countdownSkala.Scale = 1.18
			tween(b.countdownSkala, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
			-- die letzten drei Sekunden: leises Ticken (3, 2, 1)
			if rest <= 3 then
				klang("Countdown", rest)
			end
		end
		b.countdown.TextColor3 = if rest >= 1 and rest <= 5 then rgb(214, 84, 132) else FARBE.Tinte
	end
	letzteSekunde = rest

	-- Kapitän: Knopf, sonst Hinweis
	b.kapitaen.Visible = binKapitaen
	local knopfZeigen = binKapitaen and zustand == "Einsteigen" and m ~= nil
	b.knopfGruppe.Visible = knopfZeigen
	b.warten.Visible = not knopfZeigen
	if not knopfZeigen then
		local warteText = if zustand == "Ablegen" or zustand == "Unterwegs"
			then "Gute Fahrt!"
			else "Der Kapitän kann früher ablegen"
		setzeText(b.wartenText, warteText)
	else
		local gesperrt = os.clock() < gesperrtBis
		setzeText(b.knopfText, if gesperrt then "Leinen los ..." else "Jetzt ablegen")
		local oben, unten = FARBE.MintHell, FARBE.MintDunkel
		if gesperrt then
			oben, unten = FARBE.LavendelHell, FARBE.Grau
		end
		b.knopfVerlauf.Color = farbVerlauf(oben, unten)
		b.padZeichen.Visible = mitController() and not gesperrt
	end
end

-- Kapitän drückt "Jetzt ablegen" (Klick, Touch oder Controller-Taste X)
local function ablegenDruecken()
	local b = bord
	if not b or not bordFaehre or not b.knopfGruppe.Visible then
		return
	end
	if os.clock() < gesperrtBis then
		return
	end
	gesperrtBis = os.clock() + 1
	local remote = lobbyRemote
	if remote then
		remote:FireServer("Ablegen")
	end
	b.knopfSkala.Scale = 0.9
	tween(b.knopfSkala, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
	aktualisiereBord()
	task.delay(1.05, function()
		geschuetzt("Bord", aktualisiereBord)
	end)
end

local function setzeBordFaehre(nummer: number?)
	local b = bord
	if not b or nummer == bordFaehre then
		return
	end
	bordFaehre = nummer
	if nummer then
		letzteSekunde = -1
		b.nameText.Text = "" -- Namensschild neu ausmessen
		sitzAnzahl = -1
		ordneBordAn()
		aktualisiereBord()
		local s = b.skala.Scale
		b.gruppe.Visible = true
		b.skala.Scale = s * 0.6
		tween(b.skala, 0.4, { Scale = s }, Enum.EasingStyle.Back)
		if not bordVerbindung then
			-- 4-mal pro Sekunde nachsehen (Countdown, Plätze, Kapitän)
			bordVerbindung = RunService.Heartbeat:Connect(function()
				if os.clock() >= bordNaechstes then
					geschuetzt("Bord", aktualisiereBord)
				end
			end)
		end
	else
		-- kurz zusammenschrumpfen, dann weg (kommt gleich wieder eine Fähre, bleibt es sichtbar)
		tween(b.skala, 0.15, { Scale = b.skala.Scale * 0.75 })
		task.delay(0.16, function()
			if bordFaehre == nil then
				b.gruppe.Visible = false
			end
		end)
		if bordVerbindung then
			bordVerbindung:Disconnect()
			bordVerbindung = nil
		end
	end
end

----------------------------------------------------------------------
-- Fahrt-Bildschirm (ganzseitig, Meeresfarben, wippender Glibb-Tropfen, Wellen)
--   Dieselbe ScreenGui geht beim echten Teleport an TeleportService:SetTeleportGui.
--   Ankunft.client.luau findet die Teile dort über ihre Namen wieder (Tropfen, Welle1..3).
----------------------------------------------------------------------

local MITTE_B, MITTE_H = 600, 420

type Fahrt = {
	gui: ScreenGui,
	mitte: Frame,
	mitteSkala: UIScale,
	tropfenHalter: Frame,
	schatten: Frame,
	titel: TextLabel,
	text: TextLabel,
	tipp: TextLabel,
	punkte: { Frame },
	wellen: { Frame },
}

local fahrt: Fahrt? = nil
local fahrtNummer = 0
local fahrtStart = 0
local fahrtVerbindung: RBXScriptConnection? = nil
local fahrtFarbe: Color3 = FARBE.Rosa
local fahrtZurLobby = false
-- Letzte Meldung vom Server (Remotes.Meldung). Schickt der Server eine Meldung und gleich danach
-- "Abfahrt" (z. B. "Dieses Spiel ist voll ..."), läge die Meldung unter dem Fahrt-Bildschirm.
-- Darum steht sie dann unten auf dem Fahrt-Bildschirm statt eines Tipps.
local letzteMeldung = ""
local letzteMeldungZeit = -100
local MELDUNG_FRISCH = 1.5 -- Sekunden (der Server schickt beides direkt nacheinander)

local TIPPS_SPIEL = {
	"Tipp: Bring Pakete zu den Briefkästen, dann gibt es Perlen.",
	"Tipp: Im Shop machen Perlen deinen Glibb schneller und sprungstärker.",
	"Tipp: Umplumpsen ist nicht schlimm, nur lustig!",
	"Tipp: Am Hafen fährt eine Fähre zurück zum Wackelkai.",
}
local TIPPS_LOBBY = {
	"Tipp: Steigt zusammen in eine Fähre, dann spielt ihr gemeinsam.",
	"Tipp: Höchstens " .. math.floor(lobbyWert("MaxSpieler", 5)) .. " Glibbs passen auf eine Fähre.",
}

local function baueWellen(hintergrund: Frame): { Frame }
	local wellen = {}
	local farben = { rgb(134, 210, 250), rgb(100, 174, 242), rgb(76, 132, 226) }
	local hoehen = { 0.7, 0.79, 0.88 }
	for i = 1, 3 do
		local band = neu("Frame", {
			Name = "Welle" .. i,
			Position = UDim2.fromScale(-0.1, hoehen[i]),
			Size = UDim2.fromScale(1.2, 1.05 - hoehen[i]),
			BackgroundColor3 = farben[i],
			BackgroundTransparency = if i == 1 then 0.25 else 0,
			BorderSizePixel = 0,
			ZIndex = 2 + i,
		}, hintergrund)
		-- runde Wellenkämme an der Oberkante
		for j = 0, 14 do
			kreis(
				band,
				"Kamm" .. j,
				UDim2.new(0.1, 0, 0, 54),
				UDim2.new(j / 14 + (if i % 2 == 0 then 0.035 else 0), 0, 0, 8),
				farben[i],
				2 + i
			).BackgroundTransparency =
				band.BackgroundTransparency
		end
		-- heller Schaumstreifen
		local schaum = neu("Frame", {
			Name = "Schaum",
			Position = UDim2.new(0, 0, 0, 14),
			Size = UDim2.new(1, 0, 0, 4),
			BackgroundColor3 = FARBE.Weiss,
			BackgroundTransparency = 0.7,
			BorderSizePixel = 0,
			ZIndex = 2 + i,
		}, band)
		ecken(schaum)
		table.insert(wellen, band)
	end
	return wellen
end

local function baueFahrt(playerGui: Instance): Fahrt
	local g = neu("ScreenGui", {
		Name = "JellyFahrt",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 60,
		Enabled = false,
	})
	sicher(g, "ZIndexBehavior", Enum.ZIndexBehavior.Sibling)
	local hintergrund = neu("Frame", {
		Name = "Hintergrund",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		Active = true, -- Klicks gehen nicht ins Spiel darunter
		ZIndex = 1,
	}, g)
	verlauf(hintergrund, FARBE.MeerOben, FARBE.MeerUnten, FARBE.MeerMitte)

	-- Sonne mit Schein und zwei Wölkchen
	local schein =
		kreis(hintergrund, "Sonnenschein", UDim2.fromOffset(300, 300), UDim2.fromScale(0.84, 0.16), FARBE.GelbHell, 2)
	schein.BackgroundTransparency = 0.7
	kreis(hintergrund, "Sonne", UDim2.fromOffset(150, 150), UDim2.fromScale(0.84, 0.16), FARBE.Gelb, 2).BackgroundTransparency =
		0.1
	for w, lage in { { 0.18, 0.15 }, { 0.62, 0.09 } } do
		local wolke = neu("Frame", {
			Name = "Wolke" .. w,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(lage[1], lage[2]),
			Size = UDim2.fromOffset(180, 70),
			BackgroundTransparency = 1,
			ZIndex = 2,
		}, hintergrund)
		for k, teil in { { 0.28, 0.62, 70 }, { 0.52, 0.45, 90 }, { 0.75, 0.62, 64 } } do
			kreis(
				wolke,
				"Bausch" .. k,
				UDim2.fromOffset(teil[3], teil[3] * 0.8),
				UDim2.fromScale(teil[1], teil[2]),
				FARBE.Weiss,
				2
			).BackgroundTransparency =
				0.12
		end
	end

	local wellen = baueWellen(hintergrund)

	-- Mitte: Tropfen, Titel, Text, hüpfende Punkte (mit eigener Skala für kleine Bildschirme)
	local mitte = neu("Frame", {
		Name = "Mitte",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.69),
		Size = UDim2.fromOffset(MITTE_B, MITTE_H),
		BackgroundTransparency = 1,
		ZIndex = 10,
	}, hintergrund)
	local mitteSkala = neu("UIScale", { Scale = 1 }, mitte)
	local schatten = kreis(mitte, "Schatten", UDim2.fromOffset(150, 26), UDim2.fromOffset(300, 214), FARBE.Tinte, 10)
	schatten.BackgroundTransparency = 0.8
	local tropfenHalter =
		baueGlibb(mitte, "Tropfen", UDim2.fromOffset(170, 190), UDim2.fromOffset(300, 110), GLIBB_FARBE, 11)
	-- Der Glibb bleibt blau, der Schein dahinter leuchtet in der Farbe der Fähre
	local schein = tropfenHalter:FindFirstChild("Schein")
	if schein and schein:IsA("Frame") then
		schein.BackgroundColor3 = fahrtFarbe
		schein.BackgroundTransparency = 0.3
	end
	local titel = schrift(mitte, {
		Name = "Titel",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(300, 238),
		Size = UDim2.fromOffset(580, 66),
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.35,
		Text = "Leinen los!",
		ZIndex = 20,
	})
	local text = schrift(mitte, {
		Name = "Text",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(300, 308),
		Size = UDim2.fromOffset(580, 32),
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.5,
		ZIndex = 20,
	})
	local punkte = {}
	for i = 1, 3 do
		local p = kreis(
			mitte,
			"Punkt" .. i,
			UDim2.fromOffset(16, 16),
			UDim2.fromOffset(300 + (i - 2) * 30, 372),
			FARBE.Weiss,
			20
		)
		kontur(p, FARBE.Tinte, 2, 0.6)
		table.insert(punkte, p)
	end
	local tipp = schrift(hintergrund, {
		Name = "Tipp",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -22),
		Size = UDim2.new(0.86, 0, 0, 22),
		Font = SCHRIFT_KLEIN,
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.6,
		ZIndex = 20,
	})
	merkeDeckkraft(g)
	setzeDeckkraft(g, 0)
	g.Parent = playerGui
	return {
		gui = g,
		mitte = mitte,
		mitteSkala = mitteSkala,
		tropfenHalter = tropfenHalter,
		schatten = schatten,
		titel = titel,
		text = text,
		tipp = tipp,
		punkte = punkte,
		wellen = wellen,
	}
end

-- Schein hinter dem (immer blauen) Glibb in einer neuen Farbe (Farbe der Fähre)
local function faerbeTropfen(f: Fahrt, farbe: Color3)
	if farbe == fahrtFarbe then
		return
	end
	fahrtFarbe = farbe
	local schein = f.tropfenHalter:FindFirstChild("Schein")
	if schein and schein:IsA("Frame") then
		schein.BackgroundColor3 = farbe
	end
end

local function fahrtSchritt()
	local f = fahrt
	if not f then
		return
	end
	local t = os.clock() - fahrtStart
	local wippen = math.sin(t * 2.6)
	local quetsch = 1 + 0.05 * math.sin(t * 5.2)
	f.tropfenHalter.Position = UDim2.fromOffset(300, 110 - 10 * wippen)
	f.tropfenHalter.Rotation = math.sin(t * 2.2) * 5
	f.tropfenHalter.Size = UDim2.fromOffset(170 * quetsch, 190 / quetsch)
	f.schatten.Size = UDim2.fromOffset(150 * (1 - 0.12 * wippen), 26)
	for i, band in f.wellen do
		band.Position = UDim2.fromScale(-0.1 + 0.035 * math.sin(t * (0.7 + 0.2 * i) + i * 1.7), band.Position.Y.Scale)
	end
	for i, p in f.punkte do
		local hupf = math.max(0, math.sin(t * 6 - i * 0.8))
		p.Position = UDim2.fromOffset(300 + (i - 2) * 30, 372 - 12 * hupf)
	end
end

local function ordneFahrtAn()
	local f = fahrt
	if not f then
		return
	end
	-- Die Mitte steht unten auf den Wellen (70 % der Höhe) und bleibt unter der Roblox-Leiste oben
	local vp = bildschirmGroesse()
	local skala = math.min(vp.X / (MITTE_B + 80), (vp.Y * 0.69 - 70) / MITTE_H)
	f.mitteSkala.Scale = math.clamp(skala, 0.4, 1.1)
end

local function stoppeFahrtAnimation()
	if fahrtVerbindung then
		fahrtVerbindung:Disconnect()
		fahrtVerbindung = nil
	end
end

-- Fahrt-Bildschirm ausblenden (sofort = ohne Übergang, z. B. bei einem Fehler)
local function verbergeFahrt(sofort: boolean)
	local f = fahrt
	if not f or not fahrtSichtbar then
		return
	end
	fahrtSichtbar = false
	fahrtNummer += 1
	local nummer = fahrtNummer
	if sofort then
		blendNummer[f.gui] = (blendNummer[f.gui] or 0) + 1 -- laufendes Blenden abbrechen
		f.gui.Enabled = false
		setzeDeckkraft(f.gui, 0)
		stoppeFahrtAnimation()
		return
	end
	blende(f.gui, 1, 0, 0.6, function()
		if fahrtNummer == nummer then
			f.gui.Enabled = false
			stoppeFahrtAnimation()
		end
	end)
end

local function setzeTeleportBildschirm(g: ScreenGui)
	local ok, fehler = pcall(function()
		TeleportService:SetTeleportGui(g)
	end)
	if not ok then
		warn("[Jelly Harbor] LobbyUi: SetTeleportGui ging nicht: " .. tostring(fehler))
	end
end

local function zeigeFahrt(daten: { [string]: any })
	local f = fahrt
	if not f then
		return
	end
	local zurLobby = daten.ziel == "Lobby"
	local name = if typeof(daten.name) == "string" and daten.name ~= "" then daten.name else nil
	local nummer = spieler:GetAttribute("Faehre")
	if typeof(nummer) ~= "number" then
		nummer = letzteFaehre
	end
	if not zurLobby then
		-- Unsere Fähre bleibt für uns liegen (wir werden ja gerade hinübergebracht)
		eigeneFaehre = nummer
		eigeneFaehreSeit = os.clock()
		pruefeAnimation()
	end
	local boot = bootZuNummer(nummer)
	name = name or (if boot then bootName(boot, nummer) else nil)

	faerbeTropfen(f, if zurLobby then FARBE.Mint else faehrenFarbe(boot, nummer))
	setzeText(f.titel, if zurLobby then "Ahoi, Wackelkai!" else "Leinen los!")
	if zurLobby then
		setzeText(f.text, "Die Fähre bringt dich zurück zum Wackelkai ...")
	else
		setzeText(f.text, "Die " .. (name or "Fähre") .. " bringt euch nach Jelly Harbor ...")
	end
	local tipps = if zurLobby then TIPPS_LOBBY else TIPPS_SPIEL
	local frisch = os.clock() - letzteMeldungZeit < MELDUNG_FRISCH and letzteMeldung ~= ""
	setzeText(f.tipp, if zurLobby and frisch then letzteMeldung else tipps[math.random(1, #tipps)])
	fahrtZurLobby = zurLobby

	fahrtNummer += 1
	local meineNummer = fahrtNummer
	local warSichtbar = fahrtSichtbar
	fahrtSichtbar = true
	ordneFahrtAn()
	f.gui.Enabled = true
	if not warSichtbar then
		fahrtStart = os.clock()
		blende(f.gui, 0, 1, 0.45)
	else
		blende(f.gui, 1, 1, 0.01)
	end
	if not fahrtVerbindung then
		fahrtVerbindung = RunService.RenderStepped:Connect(function()
			geschuetzt("Fahrt", fahrtSchritt)
		end)
	end

	-- Echter Teleport: Roblox zeigt diesen Bildschirm während der Reise weiter an.
	-- Gleich jetzt (wie verlangt) und nach dem Einblenden noch einmal (dann ganz deckend).
	if daten.simuliert ~= true then
		setzeTeleportBildschirm(f.gui)
		task.delay(0.5, function()
			if fahrtNummer == meineNummer and fahrtSichtbar then
				setzeTeleportBildschirm(f.gui)
			end
		end)
	end

	-- Sicherheitsnetz: nach 25 s ohne Teleport/Ankunft von selbst ausblenden
	task.delay(SICHERHEITSNETZ, function()
		if fahrtNummer == meineNummer and fahrtSichtbar then
			verbergeFahrt(false)
		end
	end)
end

local function beiMeldung(text: any)
	if typeof(text) ~= "string" or text == "" then
		return
	end
	letzteMeldung = text
	letzteMeldungZeit = os.clock()
	-- Kam die Meldung erst kurz nach "Abfahrt" zur Lobby an: gleich unten auf den Bildschirm
	local f = fahrt
	if f and fahrtSichtbar and fahrtZurLobby and os.clock() - fahrtStart < MELDUNG_FRISCH then
		setzeText(f.tipp, text)
	end
end

local function beiLobbyEreignis(art: any, daten: any)
	if art == "Abfahrt" then
		klang("Abfahrt") -- Schiffsglocke und Horn
		klangAbfahrtZeit = os.clock()
		zeigeFahrt(if typeof(daten) == "table" then daten else {})
	elseif art == "Ankunft" then
		-- nachgespielt (Studio): wir stehen schon am Ziel
		local nummer = fahrtNummer
		task.delay(0.8, function()
			if fahrtNummer == nummer then
				verbergeFahrt(false)
				klang("Ankunft")
			end
		end)
	elseif art == "Fehler" then
		klang("Nein")
		verbergeFahrt(true)
		eigeneFaehre = nil -- wir sind doch noch hier: unsere Fähre ist mit den anderen unterwegs
		pruefeAnimation()
		local text = if typeof(daten) == "string" and daten ~= ""
			then daten
			else "Die Fähre konnte nicht ablegen. Versuch es gleich noch einmal!"
		pcall(Hud.meldung, text)
	end
end

----------------------------------------------------------------------
-- Bereich (Lobby oder Spiel): Hud und Karte umschalten, Willkommen zeigen
----------------------------------------------------------------------

-- Zeigt Ankunft.client.luau noch den mitgebrachten Fahrt-Bildschirm?
local function ankunftLaeuft(): boolean
	local playerGui = spieler:FindFirstChild("PlayerGui")
	return playerGui ~= nil and playerGui:FindFirstChild("JellyAnkunft") ~= nil
end

-- Mit der Fähre aus Jelly Harbor zurückgekommen? Dann kennt man den Wackelkai schon.
local function zurueckAusDemSpiel(): boolean
	local ok, daten = pcall(function()
		return TeleportService:GetLocalPlayerTeleportData()
	end)
	return ok and typeof(daten) == "table" and daten.von == "Jelly Harbor"
end

local function versucheWillkommen()
	if willkommenGezeigt or inLobby ~= true then
		return
	end
	if fahrtSichtbar or ankunftLaeuft() then
		task.delay(1, versucheWillkommen) -- erst, wenn der Fahrt-Bildschirm weg ist
		return
	end
	geschuetzt("Willkommen", zeigeWillkommen)
end

local function aktualisiereBereich()
	local bereich = spieler:GetAttribute("Bereich")
	local modus = Workspace:GetAttribute("Spielmodus")
	local lobby: boolean? = nil
	if bereich == "Lobby" then
		lobby = true
	elseif bereich == "Spiel" then
		lobby = false
	elseif modus == "Lobby" then
		lobby = true
	elseif modus == "Spiel" then
		lobby = false
	end
	-- Modus "Studio" ohne Bereich: noch offen (der Server setzt Bereich gleich beim Beitritt),
	-- sonst würde die Karte in der Lobby kurz auf- und wieder zugehen.
	if lobby == nil or lobby == inLobby then
		return
	end
	inLobby = lobby
	local ok, fehler = pcall(Hud.setzeLobby, lobby)
	if not ok then
		warn("[Jelly Harbor] LobbyUi: Hud.setzeLobby: " .. tostring(fehler))
	end
	ok, fehler = pcall(Karte.setzeSichtbar, not lobby)
	if not ok then
		warn("[Jelly Harbor] LobbyUi: Karte.setzeSichtbar: " .. tostring(fehler))
	end
	if lobby and not willkommenGezeigt then
		task.delay(1.2, versucheWillkommen)
	end
	geschuetzt("Lage", ordneBordAn) -- die Steuerungshilfe ist jetzt anders breit
end

local function aktualisiereFaehre()
	local n = spieler:GetAttribute("Faehre")
	-- Klang beim Einsteigen und beim Heruntergehen (nicht, wenn die Fähre gerade abgelegt hat)
	local anBord = typeof(n) == "number" and n >= 1
	if anBord and not klangAnBord then
		klang("Einsteigen")
	elseif not anBord and klangAnBord and not fahrtSichtbar and os.clock() - klangAbfahrtZeit > 20 then
		klang("Aussteigen")
	end
	klangAnBord = anBord
	if typeof(n) == "number" and n >= 1 then
		letzteFaehre = n
		setzeBordFaehre(n)
	else
		setzeBordFaehre(nil)
	end
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

local function knopfEffekt(knopf: GuiButton, skala: UIScale)
	knopf.MouseEnter:Connect(function()
		tween(skala, 0.15, { Scale = 1.06 })
	end)
	knopf.MouseLeave:Connect(function()
		tween(skala, 0.15, { Scale = 1 })
	end)
	knopf.MouseButton1Down:Connect(function()
		tween(skala, 0.08, { Scale = 0.92 })
	end)
	knopf.MouseButton1Up:Connect(function()
		tween(skala, 0.25, { Scale = 1 }, Enum.EasingStyle.Back)
	end)
end

local gestartet = false

-- Läuft in allen Modi (Lobby, Spiel, Studio) und zeigt nur, was gerade passt.
function LobbyUi.start()
	if gestartet then
		return
	end
	gestartet = true
	local playerGui = spieler:WaitForChild("PlayerGui")
	willkommenGezeigt = zurueckAusDemSpiel() -- Willkommen nur einmal (auch über Teleports hinweg)

	local g = neu("ScreenGui", {
		Name = "JellyLobby",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		DisplayOrder = 5,
	})
	sicher(g, "ZIndexBehavior", Enum.ZIndexBehavior.Sibling)
	g.Parent = playerGui
	gui = g
	local b, knopf = baueBord(g)
	bord = b
	knopfEffekt(knopf, b.knopfSkala)
	knopf.Activated:Connect(function()
		geschuetzt("Ablegen", ablegenDruecken)
	end)
	fahrt = baueFahrt(playerGui)

	-- Controller: Taste X = "Jetzt ablegen"
	UserInputService.InputBegan:Connect(function(eingabe, vomSpiel)
		-- vomSpiel: Roblox hat die Taste schon benutzt (z. B. Menü oder Textfeld offen)
		if eingabe.KeyCode == Enum.KeyCode.ButtonX and bordFaehre and not vomSpiel then
			geschuetzt("Ablegen", ablegenDruecken)
		end
	end)

	-- Bildschirmgröße
	local kameraVerbindung: RBXScriptConnection? = nil
	local function beobachteKamera()
		if kameraVerbindung then
			kameraVerbindung:Disconnect()
			kameraVerbindung = nil
		end
		local kamera = Workspace.CurrentCamera
		if kamera then
			kameraVerbindung = kamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
				geschuetzt("Lage", ordneBordAn)
				geschuetzt("Lage", ordneFahrtAn)
			end)
		end
		geschuetzt("Lage", ordneBordAn)
		geschuetzt("Lage", ordneFahrtAn)
	end
	beobachteKamera()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(beobachteKamera)

	-- Boote (auch solche, die erst später hereingestreamt werden)
	for _, o in CollectionService:GetTagged(TAG) do
		geschuetzt("Boote", meldeBootAn, o)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(function(o)
		geschuetzt("Boote", meldeBootAn, o)
	end)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(o)
		geschuetzt("Boote", meldeBootAb, o)
	end)

	-- Spieler-Attribute und Modus
	spieler:GetAttributeChangedSignal("Faehre"):Connect(function()
		geschuetzt("Faehre", aktualisiereFaehre)
	end)
	spieler:GetAttributeChangedSignal("Bereich"):Connect(function()
		geschuetzt("Bereich", aktualisiereBereich)
	end)
	Workspace:GetAttributeChangedSignal("Spielmodus"):Connect(function()
		geschuetzt("Bereich", aktualisiereBereich)
	end)
	geschuetzt("Faehre", aktualisiereFaehre)
	geschuetzt("Bereich", aktualisiereBereich)

	-- Remote "Lobby" (legt Main.server an; nicht blockieren, falls es fehlt)
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes", 60)
		local m = remotes and remotes:FindFirstChild("Meldung")
		if m and m:IsA("RemoteEvent") then
			m.OnClientEvent:Connect(function(text)
				geschuetzt("Meldung", beiMeldung, text)
			end)
		end
		local r = remotes and remotes:WaitForChild("Lobby", 30)
		if r and r:IsA("RemoteEvent") then
			lobbyRemote = r
			r.OnClientEvent:Connect(function(art, daten)
				geschuetzt("Ereignis", beiLobbyEreignis, art, daten)
			end)
		elseif Workspace:GetAttribute("Spielmodus") ~= "Spiel" then
			warn("[Jelly Harbor] LobbyUi: Remotes.Lobby fehlt")
		end
	end)
end

return LobbyUi
