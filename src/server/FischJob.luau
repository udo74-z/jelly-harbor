-- Job: Angeln am Fischmarkt
--
-- 1. An der Theke des Fischmarkts "Angel holen": Der Glibb bekommt eine Angel in die rechte Hand.
-- 2. Auf dem Angelsteg hinter dem Fischmarkt (Weltkarte.Angelsteg) an einem der 4 Angelplätze "Angel
--    auswerfen": Der Schwimmer landet im Wasser, die Leine hängt von der Rutenspitze herab.
-- 3. Nach Config.Fisch.BissWarten Sekunden beißt ein Fisch: Der Schwimmer taucht, ein "!" erscheint.
--    Jetzt innerhalb von BissFenster Sekunden "Einholen". Wer zu früh einholt, verscheucht den Fisch,
--    wer zu spät ist, verliert ihn. Dann einfach neu auswerfen.
-- 4. Gefangene Fische landen im Bauch (durch das Gelee zu sehen). Welche Art anbeißt, entscheidet der
--    Zufall (Config.Fisch.Arten, seltene Fische sind mehr wert).
-- 5. An der Theke "Fische verkaufen": Perlen je Fisch, mit vollem Bauch ein Bonus. Danach ist die
--    Runde vorbei (neue Runde: wieder "Angel holen").
-- 6. Wer umplumpst, verliert einen Fisch. Wer sich bei ausgeworfener Angel vom Platz entfernt, holt
--    die Leine automatisch ein.
--
-- Die Theke (Tag "FischTheke") und die Angelplätze (Tag "Angelplatz", Attribute Nr und Wurf) baut
-- WorldBuilder.luau. Jeder Spieler bekommt an jedem Angelplatz seinen eigenen Prompt (nur er sieht ihn).
-- An einem Platz angelt immer nur ein Glibb.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local FischJob = {}

local ART = "Fisch" -- Name dieses Jobs für Jobs.luau (Spieler-Attribut JobArt)
local TAG_THEKE = "FischTheke"
local TAG_PLATZ = "Angelplatz"

local PLATZ_REICHWEITE = 5 -- Studs: Reichweite des Prompts am Angelplatz
local PLATZ_ABSTAND = 8 -- Studs: so nah muss man beim Auswerfen und Einholen am Platz stehen
local WEGLAUF_ABSTAND = 11 -- Studs: wer sich weiter entfernt, holt die Leine automatisch ein
-- Reichweite der Prompts an Theke (10) und Platz: so viel kürzer ist der echte Laufweg als die Luftlinie
local PROMPT_REICHWEITE = 18

-- Die Angel im Angel-Raum: Ursprung = Griffpunkt (dort hält der Fäustling), +Y = Rute zur Spitze
local RUTE_LAENGE = 6.6
local RUTE_MITTE = CFrame.new(0, 0.9 + RUTE_LAENGE / 2, 0)
-- Haltung am rechten Fäustling: Rute schräg nach vorn oben (35 Grad über waagrecht), leicht nach außen
local HALTUNG = (function()
	local y = Vector3.new(0.12, math.sin(math.rad(35)), -math.cos(math.rad(35))).Unit
	local x = (Vector3.xAxis - y * y.X).Unit -- senkrecht zur Rute
	return CFrame.fromMatrix(Vector3.zero, x, y)
end)()
local AUFRECHT = CFrame.Angles(0, 0, math.rad(90)) -- Zylinder: Achse von X nach Y drehen

local FARBE = {
	Griff = Color3.fromRGB(196, 150, 104),
	Rute = Color3.fromRGB(70, 104, 176),
	Rolle = Color3.fromRGB(196, 202, 214),
	Schwimmer = Color3.fromRGB(240, 92, 96),
	Weiss = Color3.fromRGB(252, 250, 246),
	Leine = Color3.fromRGB(240, 240, 240),
}

type Fisch = { art: { [string]: any }, koerper: BasePart }

type Angler = {
	angel: Model?,
	bauch: { Fisch },
	prompts: { [BasePart]: ProximityPrompt },
	platz: BasePart?, -- Angelplatz mit ausgeworfener Leine
	zustand: string, -- "Bereit", "Wartet" (Leine draußen) oder "Biss"
	wurf: number, -- Nummer des aktuellen Wurfs (alte task.delay erkennen sich an einer anderen Nummer)
	schwimmer: Model?,
	letzteZeit: number, -- os.clock() beim letzten Fang (am Anfang: beim Start an der Theke)
	letzterOrt: Vector3, -- wo zuletzt gefangen wurde (am Anfang: die Theke)
}

local angler: { [Player]: Angler } = {}
local plaetze: { BasePart } = {}
local belegt: { [BasePart]: Player } = {}
local bekannt: { [Instance]: boolean } = {}
local theke: BasePart? = nil
local wurfZahl = 0
local welt

-- Abschnitt: Kleine Helfer -----------------------------------------------------------------------

local function cfg(): { [string]: any }
	local f = (Config :: any).Fisch
	return if type(f) == "table" then f else {}
end

local function zahl(wert: any, standard: number): number
	return if type(wert) == "number" and wert == wert then wert else standard
end

local function bauchPlatz(): number
	return math.max(1, math.floor(zahl(cfg().Bauch, 5)))
end

local function maxAbstand(): number
	return zahl(cfg().MaxAbstand, 12)
end

local function arten(): { { [string]: any } }
	local liste = {}
	if type(cfg().Arten) == "table" then
		for _, a in cfg().Arten do
			if type(a) == "table" and type(a.preis) == "number" then
				table.insert(liste, a)
			end
		end
	end
	if #liste == 0 then
		table.insert(liste, { id = "Sardine", name = "Glibbsardine", preis = 10, gewicht = 1 })
	end
	return liste
end

-- Zufällige Fischart nach Gewicht
local function zufallsArt(): { [string]: any }
	local liste = arten()
	local summe = 0
	for _, a in liste do
		summe += math.max(0, zahl(a.gewicht, 1))
	end
	local wurf = math.random() * summe
	for _, a in liste do
		wurf -= math.max(0, zahl(a.gewicht, 1))
		if wurf <= 0 then
			return a
		end
	end
	return liste[#liste]
end

-- Ist das die seltenste (teuerste) Art?
local function istSelten(art: { [string]: any }): boolean
	local hoechster = 0
	for _, a in arten() do
		hoechster = math.max(hoechster, a.preis)
	end
	return #arten() > 1 and art.preis >= hoechster
end

local function farbeVon(art: { [string]: any }): Color3
	return if typeof(art.farbe) == "Color3" then art.farbe else Color3.fromRGB(150, 200, 255)
end

local function gueltig(teil: Instance?): boolean
	return teil ~= nil and teil.Parent ~= nil and teil:IsDescendantOf(workspace)
end

local function wurfPunkt(platz: BasePart): Vector3
	local w = platz:GetAttribute("Wurf")
	if typeof(w) == "Vector3" then
		return w
	end
	return platz.Position + platz.CFrame.LookVector * 10 - Vector3.new(0, platz.Position.Y, 0)
end

local function neuesTeil(name: string, groesse: Vector3, farbe: Color3, form: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	if form then
		p.Shape = form
	end
	p.Size = groesse
	p.Color = farbe
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	return p
end

-- Fester Weld (C0 bleibt, egal wo die Teile beim Einhängen gerade sind)
local function schweisse(a: BasePart, b: BasePart, c0: CFrame, name: string?)
	local w = Instance.new("Weld")
	w.Name = name or "FischWeld"
	w.Part0 = a
	w.Part1 = b
	w.C0 = c0
	w.Parent = b
	return w
end

-- Abschnitt: Angel -------------------------------------------------------------------------------

-- BasisC0 des rechten Fäustlings (Glibb.luau: zwei Teile "Faeustling", gesucht ist der an RightHand)
local function faeustlingC0(character: Model, hand: BasePart): CFrame
	local koerper = character:FindFirstChild("GlibbKoerper")
	if koerper then
		for _, teil in koerper:GetChildren() do
			if teil.Name == "Faeustling" then
				for _, w in teil:GetChildren() do
					if w:IsA("Weld") and w.Name == "GlibbWeld" and w.Part0 == hand then
						local c0 = w:GetAttribute("BasisC0")
						if typeof(c0) == "CFrame" then
							return c0
						end
					end
				end
			end
		end
	end
	return CFrame.new()
end

-- Angel aus Griff (Korkfarbe), Rute, Rolle und Spitzen-Ring. Alle Teile hängen mit festen Welds am Griff.
-- Gibt das Modell und die Lagen der Teile im Angel-Raum zurück.
local function baueAngel(): (Model, { [BasePart]: CFrame })
	local m = Instance.new("Model")
	m.Name = "Angel"
	local lagen: { [BasePart]: CFrame } = {}
	local griff = neuesTeil("Griff", Vector3.new(1.4, 0.34, 0.34), FARBE.Griff, Enum.PartType.Cylinder)
	griff.Material = Enum.Material.Wood
	griff.Massless = true
	griff.Parent = m
	lagen[griff] = CFrame.new(0, 0.2, 0) * AUFRECHT
	local function dazu(teil: Part, lage: CFrame)
		teil.Massless = true
		teil.Parent = m
		lagen[teil] = lage
		schweisse(griff, teil, lagen[griff]:Inverse() * lage, "AngelTeil")
	end
	local rute = neuesTeil("Rute", Vector3.new(0.13, RUTE_LAENGE, 0.13), FARBE.Rute)
	dazu(rute, RUTE_MITTE)
	local rolle = neuesTeil("Rolle", Vector3.new(0.3, 0.6, 0.6), FARBE.Rolle, Enum.PartType.Cylinder)
	rolle.Material = Enum.Material.Metal
	dazu(rolle, CFrame.new(0.3, 0.75, 0))
	local ring = neuesTeil("Spitze", Vector3.new(0.22, 0.22, 0.22), FARBE.Weiss, Enum.PartType.Ball)
	dazu(ring, CFrame.new(0, 0.9 + RUTE_LAENGE, 0))
	local spitze = Instance.new("Attachment")
	spitze.Name = "LeineOben"
	spitze.Parent = ring
	m.PrimaryPart = griff
	return m, lagen
end

-- Angel in die rechte Hand (fehlt die Hand: an den Torso). Wie HolzJob.halteAxt: vor dem Einhängen alle
-- Teile an ihre Ziel-Lage setzen, dann hält der Weld am Griff alles fest.
local function gibAngel(player: Player, a: Angler)
	local character = player.Character
	if not character then
		return
	end
	local hand = character:FindFirstChild("RightHand")
	local torso = character:FindFirstChild("UpperTorso")
	local teil0: BasePart?, c0 = nil, CFrame.new()
	if hand and hand:IsA("BasePart") then
		teil0, c0 = hand, CFrame.new(faeustlingC0(character, hand).Position) * HALTUNG
	elseif torso and torso:IsA("BasePart") then
		teil0, c0 = torso, CFrame.new(0.9, 0, -0.8) * HALTUNG
	end
	if not teil0 then
		return
	end
	local angel, lagen = baueAngel()
	local griff = angel.PrimaryPart :: BasePart
	local ziel = teil0.CFrame * c0
	for p, l in lagen do
		p.CFrame = ziel * l
	end
	-- Nicht "GlibbWeld" nennen: Wackeln.luau verändert alle GlibbWelds und ließe die Angel mitwackeln
	local w = Instance.new("Weld")
	w.Name = "AngelWeld"
	w.Part0 = teil0
	w.Part1 = griff
	w.C0 = c0
	w.C1 = lagen[griff]:Inverse()
	w.Parent = griff
	angel.Parent = character
	a.angel = angel
end

-- Attachment an der Rutenspitze (nil = keine Angel)
local function spitze(a: Angler): Attachment?
	local ring = a.angel and a.angel:FindFirstChild("Spitze")
	local att = ring and ring:FindFirstChild("LeineOben")
	return if att and att:IsA("Attachment") then att else nil
end

-- Abschnitt: Prompts an den Angelplätzen ----------------------------------------------------------

-- Alle Prompts des Spielers in den Grundzustand (Auswerfen), oder nur den einen Platz zeigen (aktiv)
local function promptsStellen(a: Angler, aktiv: BasePart?, objekt: string?)
	for platz, prompt in a.prompts do
		if aktiv == nil then
			prompt.ActionText = "Angel auswerfen"
			prompt.ObjectText = "Angelplatz"
			prompt.MaxActivationDistance = PLATZ_REICHWEITE
		elseif platz == aktiv then
			prompt.ActionText = "Einholen"
			prompt.ObjectText = objekt or "Warte auf einen Biss …"
			prompt.MaxActivationDistance = PLATZ_REICHWEITE + 3
		else
			prompt.MaxActivationDistance = 0 -- unsichtbar, solange die Leine woanders draußen ist
		end
	end
end

local amPlatz -- wird weiter unten festgelegt (Prompt am Angelplatz)

local function platzPrompt(player: Player, a: Angler, platz: BasePart)
	if a.prompts[platz] or not gueltig(platz) then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "AngelPrompt"
	prompt.ActionText = "Angel auswerfen"
	prompt.ObjectText = "Angelplatz"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = PLATZ_REICHWEITE
	prompt.RequiresLineOfSight = false
	Jobs.besitzerPrompt(prompt, player) -- nur der Besitzer sieht den Prompt
	prompt.Parent = platz
	prompt.Triggered:Connect(function(wer)
		if wer == player then
			amPlatz(player, platz)
		end
	end)
	a.prompts[platz] = prompt
end

-- Abschnitt: Anzeige ------------------------------------------------------------------------------

local function stegZiel(): Vector3
	local A = Weltkarte.Angelsteg
	return Weltkarte.angelstegPunkt((A.kopfVon + A.kopfBis) / 2, 0, A.oben)
end

local function anzeige(player: Player, a: Angler)
	local n, voll = #a.bauch, bauchPlatz()
	if n >= voll then
		Jobs.hinweis(player, string.format("Bauch voll! Verkauf die Fische am Fischmarkt (%d/%d)", n, voll))
		if theke then
			Jobs.zielSetzen(player, { pos = theke.Position, name = "Fischmarkt", symbol = "🐟" })
		end
	else
		local text = if n > 0
			then string.format("Angle Fische auf dem Angelsteg: %d/%d (verkaufen am Fischmarkt)", n, voll)
			else string.format("Angle Fische auf dem Angelsteg: %d/%d", n, voll)
		Jobs.hinweis(player, text)
		Jobs.zielSetzen(player, { pos = stegZiel(), name = "Angelsteg", symbol = "🎣" })
	end
end

-- Abschnitt: Schwimmer und Leine ------------------------------------------------------------------

local function baueSchwimmer(a: Angler, wo: Vector3): Model
	local m = Instance.new("Model")
	m.Name = "Schwimmer"
	local unten = neuesTeil("Schwimmer", Vector3.new(0.8, 0.8, 0.8), FARBE.Schwimmer, Enum.PartType.Ball)
	unten.Anchored = true
	unten.CFrame = CFrame.new(wo + Vector3.new(0, 0.15, 0))
	unten.Parent = m
	local oben = neuesTeil("Kappe", Vector3.new(0.45, 0.45, 0.45), FARBE.Weiss, Enum.PartType.Ball)
	oben.Anchored = true
	oben.CFrame = unten.CFrame * CFrame.new(0, 0.42, 0)
	oben.Parent = m
	local att = Instance.new("Attachment")
	att.Name = "LeineUnten"
	att.Position = Vector3.new(0, 0.2, 0)
	att.Parent = oben
	local oben0 = spitze(a)
	if oben0 then
		local leine = Instance.new("Beam")
		leine.Name = "Leine"
		leine.Attachment0 = oben0
		leine.Attachment1 = att
		leine.Width0 = 0.06
		leine.Width1 = 0.06
		leine.FaceCamera = true
		leine.Segments = 1 -- gerade gespannt (eine Krümmung hinge von der Lage der Attachments ab)
		leine.Color = ColorSequence.new(FARBE.Leine)
		leine.LightInfluence = 0.5
		leine.Parent = oben
	end
	m.PrimaryPart = unten
	m.Parent = welt and welt.Ordner or workspace
	return m
end

-- "!" über dem Schwimmer (nur zum Anschauen)
local function ausrufezeichen(schwimmer: Model)
	local kappe = schwimmer:FindFirstChild("Kappe")
	if not kappe or not kappe:IsA("BasePart") then
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "Biss"
	gui.Size = UDim2.fromOffset(48, 48)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 2.2, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 120
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = "!"
	text.TextScaled = true
	text.Font = Enum.Font.FredokaOne
	text.TextColor3 = Color3.fromRGB(255, 214, 96)
	text.TextStrokeTransparency = 0.2
	text.Parent = gui
	gui.Parent = kappe
end

-- Schwimmer wippen lassen: tief = wie weit er untertaucht
local function schwimmerLage(schwimmer: Model?, basis: Vector3, tief: number)
	if not schwimmer or not schwimmer.Parent then
		return
	end
	local unten = schwimmer:FindFirstChild("Schwimmer")
	local oben = schwimmer:FindFirstChild("Kappe")
	if unten and unten:IsA("BasePart") and oben and oben:IsA("BasePart") then
		unten.CFrame = CFrame.new(basis + Vector3.new(0, 0.15 - tief, 0))
		oben.CFrame = unten.CFrame * CFrame.new(0, 0.42, 0)
	end
end

-- Leine einholen: Schwimmer weg, Platz frei, Prompts zurück auf "Angel auswerfen"
local function einholen(a: Angler)
	if a.schwimmer then
		a.schwimmer:Destroy()
		a.schwimmer = nil
	end
	local besetzt = if a.platz then belegt[a.platz] else nil
	if a.platz and besetzt and angler[besetzt] == a then
		belegt[a.platz] = nil
	end
	a.platz = nil
	a.zustand = "Bereit"
	wurfZahl += 1
	a.wurf = wurfZahl
	promptsStellen(a, nil)
end

-- Abschnitt: Fische im Bauch ----------------------------------------------------------------------

-- Fisch aus Körper (Ellipsoid) und Schwanzflosse. Kopf zeigt nach lokal -Z.
local function baueFisch(art: { [string]: any }, laenge: number): (BasePart, BasePart)
	local farbe = farbeVon(art)
	local koerper = neuesTeil("Fisch", Vector3.new(laenge * 0.36, laenge * 0.42, laenge), farbe)
	if istSelten(art) then
		koerper.Material = Enum.Material.Neon -- der Goldfisch glänzt
	end
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = koerper
	local flosse = Instance.new("WedgePart")
	flosse.Name = "Flosse"
	flosse.Size = Vector3.new(laenge * 0.08, laenge * 0.4, laenge * 0.3)
	flosse.Color = farbe:Lerp(Color3.new(0, 0, 0), 0.15)
	flosse.Material = Enum.Material.SmoothPlastic
	flosse.CanCollide = false
	flosse.CanQuery = false
	flosse.CanTouch = false
	flosse.CastShadow = false
	flosse.Massless = true
	koerper.Massless = true
	local versatz = CFrame.new(0, 0, laenge * 0.58)
	flosse.CFrame = koerper.CFrame * versatz
	schweisse(koerper, flosse, versatz, "Flossenweld")
	flosse.Parent = koerper
	return koerper, flosse
end

-- Kleiner Fisch in den Bauch (an LowerTorso, wie die Beeren), zufällig gedreht
local function inDenBauch(player: Player, a: Angler, art: { [string]: any }): boolean
	local character = player.Character
	local bauch = character and character:FindFirstChild("LowerTorso")
	if not bauch or not bauch:IsA("BasePart") then
		return false
	end
	local koerper = baueFisch(art, 0.62)
	local versatz = CFrame.new((math.random() - 0.5) * 0.6, -0.4 + math.random() * 0.45, -0.15 - math.random() * 0.3)
		* CFrame.Angles(0, math.random() * math.pi * 2, (math.random() - 0.5) * 0.6)
	local lage = bauch.CFrame * versatz
	local flosse = koerper:FindFirstChild("Flosse")
	koerper.CFrame = lage
	if flosse and flosse:IsA("BasePart") then
		flosse.CFrame = lage * CFrame.new(0, 0, 0.62 * 0.58)
	end
	koerper.Name = "BauchFisch"
	schweisse(bauch, koerper, versatz, "BauchWeld")
	koerper.Parent = character
	table.insert(a.bauch, { art = art, koerper = koerper })
	Jobs.bauchFenster(character, true)
	return true
end

-- Fisch springt aus dem Wasser zum Glibb (nur zum Anschauen)
local function fischFliegt(player: Player, art: { [string]: any }, von: Vector3)
	local character = player.Character
	local kopf = character and (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart"))
	if not kopf or not kopf:IsA("BasePart") then
		return
	end
	local koerper, flosse = baueFisch(art, 1.6)
	koerper.Name = "FliegenderFisch"
	koerper.Anchored = true -- die Flosse hängt am Weld und fliegt mit
	local start = CFrame.lookAt(von, kopf.Position)
	koerper.CFrame = start
	flosse.CFrame = start * CFrame.new(0, 0, 1.6 * 0.58)
	koerper.Parent = welt and welt.Ordner or workspace
	local ziel = CFrame.lookAt(
		kopf.Position + Vector3.new(0, 1, 0),
		kopf.Position + Vector3.new(0, 1, 0) + (kopf.Position - von)
	)
	local info = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	pcall(function()
		TweenService:Create(koerper, info, { CFrame = ziel }):Play()
	end)
	task.delay(0.55, function()
		koerper:Destroy()
	end)
end

-- Fisch fliegt beim Umplumpsen aus dem Bauch (nach 2 Sekunden weg)
local function herausfliegen(player: Player, f: Fisch)
	local character = player.Character
	local bauch = character and character:FindFirstChild("LowerTorso")
	local von = if bauch and bauch:IsA("BasePart") then bauch.Position else f.koerper.Position
	local koerper, flosse = baueFisch(f.art, 1.1)
	koerper.Name = "FlutschenderFisch"
	koerper.Massless = false
	flosse.Massless = true
	koerper.CanCollide = true
	koerper.CFrame = CFrame.new(von + Vector3.new(0, 0.5, 0))
	flosse.CFrame = koerper.CFrame * CFrame.new(0, 0, 1.1 * 0.58)
	koerper.Parent = welt and welt.Ordner or workspace
	koerper.AssemblyLinearVelocity = Vector3.new(math.random(-14, 14), math.random(22, 32), math.random(-14, 14))
	task.delay(2, function()
		koerper:Destroy()
	end)
end

-- Abschnitt: Ende ----------------------------------------------------------------------------------

local function beenden(player: Player)
	local a = angler[player]
	if a then
		einholen(a)
		local figur = nil
		for _, f in a.bauch do
			figur = figur or f.koerper.Parent
			f.koerper:Destroy()
		end
		table.clear(a.bauch)
		if a.angel then
			a.angel:Destroy()
			a.angel = nil
		end
		for _, prompt in a.prompts do
			prompt:Destroy()
		end
		table.clear(a.prompts)
		if player.Character then
			Jobs.bauchFenster(player.Character, false)
		end
		if figur and figur ~= player.Character and figur:IsA("Model") then
			Jobs.bauchFenster(figur, false)
		end
	end
	angler[player] = nil
	Jobs.anzeigeLoeschen(player)
	Jobs.beenden(player, ART)
end

-- Abschnitt: Auswerfen, Biss, Fang -----------------------------------------------------------------

local function entwischt(player: Player, nr: number)
	local a = angler[player]
	if not a or a.wurf ~= nr or a.zustand ~= "Biss" then
		return
	end
	einholen(a)
	Jobs.klang(player, "Nein")
	Jobs.meldung(player, "Zu langsam! Der Fisch hat sich den Köder geschnappt. Wirf nochmal aus!")
end

local function biss(player: Player, nr: number)
	local a = angler[player]
	if not a or a.wurf ~= nr or a.zustand ~= "Wartet" or not a.schwimmer or not a.platz then
		return
	end
	a.zustand = "Biss"
	promptsStellen(a, a.platz, "Biss! Schnell!")
	ausrufezeichen(a.schwimmer)
	Jobs.klang(player, "AngelBiss")
	local fenster = math.max(0.5, zahl(cfg().BissFenster, 1.5))
	local basis = wurfPunkt(a.platz)
	-- Schwimmer taucht ein paar Mal unter, solange der Fisch zieht
	task.spawn(function()
		local schritte = math.floor(fenster / 0.15)
		for i = 1, schritte do
			if a.wurf ~= nr or a.zustand ~= "Biss" then
				return
			end
			schwimmerLage(a.schwimmer, basis, if i % 3 == 1 then 0.55 elseif i % 3 == 2 then 0.25 else 0.4)
			task.wait(0.15)
		end
	end)
	task.delay(fenster, function()
		entwischt(player, nr)
	end)
end

local function auswerfen(player: Player, a: Angler, platz: BasePart)
	local besetzt = belegt[platz]
	if besetzt and besetzt ~= player and angler[besetzt] and angler[besetzt].platz == platz then
		Jobs.meldung(player, "Hier angelt schon jemand. Such dir einen anderen Platz auf dem Steg!")
		Jobs.klang(player, "Nein")
		return
	end
	if #a.bauch >= bauchPlatz() then
		Jobs.meldung(player, "Dein Bauch ist voll! Verkauf die Fische am Fischmarkt.")
		Jobs.klang(player, "Nein")
		return
	end
	if not a.angel or not a.angel.Parent then
		gibAngel(player, a)
	end
	belegt[platz] = player
	a.platz = platz
	a.zustand = "Wartet"
	wurfZahl += 1
	local nr = wurfZahl
	a.wurf = nr
	a.schwimmer = baueSchwimmer(a, wurfPunkt(platz))
	promptsStellen(a, platz)
	Jobs.klang(player, "AngelWurf")
	local warten = if type(cfg().BissWarten) == "table" then cfg().BissWarten else { 4, 8 }
	local von, bis = zahl(warten[1], 4), zahl(warten[2], 8)
	task.delay(von + math.random() * math.max(0, bis - von), function()
		biss(player, nr)
	end)
end

local function fangen(player: Player, a: Angler)
	local platz = a.platz
	if not platz then
		return
	end
	local von = wurfPunkt(platz)
	local art = zufallsArt()
	einholen(a)
	if not inDenBauch(player, a, art) then
		return
	end
	pcall(fischFliegt, player, art, von)
	a.letzteZeit = os.clock()
	a.letzterOrt = platz.Position
	local n, voll = #a.bauch, bauchPlatz()
	Jobs.klang(player, "FischRein", n)
	if istSelten(art) then
		Jobs.klang(player, "Bonus", art.preis)
		Jobs.meldung(player, string.format("Wow, ein %s! Der bringt %d Perlen. (%d/%d)", art.name, art.preis, n, voll))
	elseif n >= voll then
		Jobs.meldung(player, string.format("%s gefangen! Bauch voll: Ab zum Fischmarkt!", art.name))
	else
		Jobs.meldung(player, string.format("%s gefangen! (%d/%d)", art.name, n, voll))
	end
	anzeige(player, a)
end

-- Prompt am Angelplatz: Auswerfen, oder bei draußen hängender Leine Einholen
amPlatz = function(player: Player, platz: BasePart)
	local a = angler[player]
	if not a or not Jobs.lebt(player) then
		return
	end
	if not Jobs.nahGenug(player, platz.Position, PLATZ_ABSTAND) then
		return
	end
	if a.zustand == "Bereit" then
		auswerfen(player, a, platz)
	elseif a.platz ~= platz then
		return -- Leine hängt an einem anderen Platz draußen
	elseif a.zustand == "Wartet" then
		einholen(a)
		Jobs.klang(player, "Nein")
		Jobs.meldung(player, "Zu früh! Der Fisch hat sich erschreckt. Warte, bis der Schwimmer untertaucht.")
	elseif a.zustand == "Biss" then
		fangen(player, a)
	end
end

-- Abschnitt: Umplumpsen, Start, Verkauf ------------------------------------------------------------

-- Umplumpsen: ein Fisch flutscht heraus (Gummi-Körper hält ihn manchmal fest)
local function verlieren(player: Player, a: Angler)
	if #a.bauch == 0 then
		return
	end
	local chance = Faehigkeiten.halteChance(player)
	if chance > 0 and math.random() < chance then
		Jobs.meldung(player, "Gummi-Bauch hält die Fische!")
		return
	end
	local anzahl = math.clamp(math.floor(zahl(cfg().Verlust, 1)), 1, #a.bauch)
	for _ = 1, anzahl do
		local f = table.remove(a.bauch)
		if f then
			pcall(herausfliegen, player, f)
			f.koerper:Destroy()
		end
	end
	if #a.bauch == 0 then
		Jobs.bauchFenster(player.Character, false)
	end
	Jobs.klang(player, "Plopp")
	Jobs.meldung(
		player,
		if anzahl == 1
			then "Plopp! Ein Fisch ist rausgeflutscht und zurück ins Meer gehüpft."
			else string.format("Plopp! %d Fische sind rausgeflutscht.", anzahl)
	)
	anzeige(player, a)
end

-- Prompt "Angel holen" an der Theke: das Angeln beginnt
local function starten(player: Player, stelle: BasePart)
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, maxAbstand()) then
		return
	end
	if angler[player] then
		Jobs.meldung(player, "Du hast schon eine Angel! Der Angelsteg ist hinter dem Fischmarkt.")
		Jobs.klang(player, "Nein")
		return
	end
	if #plaetze == 0 then
		Jobs.meldung(player, "Der Angelsteg wird gerade noch gebaut. Schau gleich nochmal vorbei!")
		Jobs.klang(player, "Nein")
		return
	end
	-- Ein Job pro Spieler: läuft ein anderer, gibt es zuerst nur eine Warnung (siehe Jobs.luau)
	if not Jobs.beginnen(player, ART) then
		return
	end
	local a: Angler = {
		angel = nil,
		bauch = {},
		prompts = {},
		platz = nil,
		zustand = "Bereit",
		wurf = 0,
		schwimmer = nil,
		letzteZeit = os.clock(),
		letzterOrt = stelle.Position,
	}
	angler[player] = a
	gibAngel(player, a)
	for _, platz in plaetze do
		platzPrompt(player, a, platz)
	end
	Jobs.klang(player, "JobStart")
	anzeige(player, a)
	Jobs.meldung(player, "Angeln! Geh hinter dem Fischmarkt auf den Angelsteg und wirf die Angel aus.")
end

-- Prompt "Fische verkaufen" an der Theke
local function verkaufen(player: Player, stelle: BasePart)
	local a = angler[player]
	if not a then
		Jobs.meldung(player, 'Du angelst gerade nicht. Hol dir hier mit "Angel holen" eine Angel!')
		Jobs.klang(player, "Nein")
		return
	end
	local n = #a.bauch
	if n == 0 then
		Jobs.meldung(player, "Dein Bauch ist noch leer. Fang zuerst Fische auf dem Angelsteg!")
		Jobs.klang(player, "Nein")
		return
	end
	-- Schutz vor Tricks: nah genug dran und nicht schneller als ein ehrlicher Glibb laufen kann
	if not Jobs.lebt(player) or not Jobs.nahGenug(player, stelle.Position, maxAbstand()) then
		return
	end
	local weg = (stelle.Position - a.letzterOrt).Magnitude
	if os.clock() - a.letzteZeit < math.max(0, weg - PROMPT_REICHWEITE) / Jobs.MAX_TEMPO then
		Jobs.meldung(player, "Hoppla, zu schnell! Kurz verschnaufen und nochmal.")
		Jobs.klang(player, "Nein")
		return
	end
	local lohn = 0
	for _, f in a.bauch do
		lohn += math.floor(zahl(f.art.preis, 10))
	end
	local voll = n >= bauchPlatz()
	local bonus = if voll then math.floor(zahl(cfg().VollBonus, 20)) else 0
	PlayerData.addPerlen(player, lohn + bonus)
	Jobs.klang(player, "Abgeliefert", lohn + bonus)
	if bonus > 0 then
		Jobs.klang(player, "Bonus", bonus)
		Jobs.meldung(player, string.format("Voller Bauch! +%d Perlen (davon %d Voll-Bonus)", lohn + bonus, bonus))
	elseif n == 1 then
		Jobs.meldung(player, string.format("Danke für den Fisch! +%d Perlen", lohn))
	else
		Jobs.meldung(player, string.format("Danke für %d Fische! +%d Perlen", n, lohn))
	end
	beenden(player)
end

-- Abschnitt: Theke und Plätze finden ----------------------------------------------------------------

local function neueTheke(stelle: Instance)
	if bekannt[stelle] or not stelle:IsA("BasePart") then
		return
	end
	bekannt[stelle] = true
	theke = theke or stelle
	-- Zwei Prompts an derselben Theke: der Client zeigt "Angel holen" nur ohne laufenden Job und
	-- "Fische verkaufen" nur beim Angeln (siehe Jobs.jobPrompt und Hud.luau)
	local start = Instance.new("ProximityPrompt")
	start.Name = "AngelHolenPrompt"
	start.ActionText = "Angel holen"
	start.ObjectText = "Fischmarkt"
	start.HoldDuration = 0.3
	start.MaxActivationDistance = 10
	start.RequiresLineOfSight = false
	Jobs.jobPrompt(start, nil, ART)
	start.Parent = stelle
	start.Triggered:Connect(function(player)
		starten(player, stelle)
	end)

	local ab = Instance.new("ProximityPrompt")
	ab.Name = "VerkaufPrompt"
	ab.ActionText = "Fische verkaufen"
	ab.ObjectText = "Fischmarkt"
	ab.HoldDuration = 0.3
	ab.MaxActivationDistance = 10
	ab.RequiresLineOfSight = false
	Jobs.jobPrompt(ab, ART, nil)
	ab.Parent = stelle
	ab.Triggered:Connect(function(player)
		verkaufen(player, stelle)
	end)
end

local function neuerPlatz(platz: Instance)
	if bekannt[platz] or not platz:IsA("BasePart") then
		return
	end
	bekannt[platz] = true
	table.insert(plaetze, platz)
	table.sort(plaetze, function(x, y)
		return zahl(x:GetAttribute("Nr"), 0) < zahl(y:GetAttribute("Nr"), 0)
	end)
	-- Wer schon angelt (Steg kam erst später), bekommt den Prompt nachträglich
	for player, a in angler do
		platzPrompt(player, a, platz)
	end
end

local function beobachte(tag: string, fn: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(teil)
		local ok, fehler = pcall(fn, teil)
		if not ok then
			warn("[FischJob] " .. tag .. ": " .. tostring(fehler))
		end
	end)
	for _, teil in CollectionService:GetTagged(tag) do
		local ok, fehler = pcall(fn, teil)
		if not ok then
			warn("[FischJob] " .. tag .. ": " .. tostring(fehler))
		end
	end
end

-- Abschnitt: Figur, Verlassen, Aufpassen -----------------------------------------------------------

local function beiFigur(player: Player, character: Model)
	-- Neue Figur (z. B. nach Tod): das Angeln ist vorbei
	if angler[player] then
		beenden(player)
		Jobs.meldung(player, "Dein Angeln wurde abgebrochen.")
	end
	character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
		local a = angler[player]
		if a and character:GetAttribute("Ragdoll") == true and player.Character == character then
			verlieren(player, a)
		end
	end)
end

-- Zweimal pro Sekunde: Wer mit ausgeworfener Leine weggeht, holt sie ein
local function aufpassen()
	for player, a in angler do
		if a.platz and (not gueltig(a.platz) or not Jobs.nahGenug(player, a.platz.Position, WEGLAUF_ABSTAND)) then
			einholen(a)
			Jobs.meldung(player, "Du bist vom Angelplatz weggegangen. Die Leine ist eingeholt.")
		end
	end
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function FischJob.init(w, r, Glibb)
	welt = w
	Jobs.init(r)
	-- Bei Jobs.luau anmelden: wechselt der Spieler zu einem anderen Job, wird die Angel weggeräumt
	Jobs.registrieren(ART, {
		name = "Angeln",
		bei = "beim Angeln",
		wechsel = "zum Angeln",
		abbrechen = function(player: Player)
			beenden(player)
		end,
	})

	beobachte(TAG_THEKE, neueTheke)
	beobachte(TAG_PLATZ, neuerPlatz)

	Glibb.beimSpawnen(beiFigur)
	Players.PlayerRemoving:Connect(function(player)
		beenden(player)
	end)

	task.spawn(function()
		while true do
			task.wait(0.5)
			local ok, fehler = pcall(aufpassen)
			if not ok then
				warn("[FischJob] " .. tostring(fehler))
			end
		end
	end)
end

-- Nur für Tests in Studio (und der Cloud-Simulation): Zustand ansehen
FischJob._test = {
	angler = angler,
	belegt = belegt,
	plaetze = plaetze,
}

return FischJob
