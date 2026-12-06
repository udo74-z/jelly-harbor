-- Zeitungsrunde auf dem Client. Der Server entscheidet alles (ZeitungJob.luau), hier wird nur gezeigt
-- und die Wurf-Taste geschickt:
--   * Werfen mit F, Controller R2 oder dem Touch-Knopf "Werfen". Zum Server gehen nur der Kamera-Blick,
--     die Position und der Blick der Figur.
--   * Zielring mit 7 Bahn-Punkten: Dort landet die Zeitung (gold = Volltreffer, minz = zugestellt,
--     weiß = daneben). Gerechnet wird genau wie auf dem Server (Zeitungswurf.luau), nur mit den Teilen,
--     die dieser Bildschirm kennt.
--   * Runde 📰-Schilder über den Briefkästen der Runde (nur für dich).
--   * Fliegende Zeitungen aller Spieler (nur lokale Teile, Remote ZeitungFlug), dazu ein Arm-Schwung.
-- Knopf, Chip, Ring und Schilder gibt es nur, solange die eigene Zeitungsrunde läuft
-- (Spieler-Attribut JobArt = "Zeitung"). Fliegende Zeitungen anderer Spieler sieht man immer.

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Weltkarte = require(Shared:WaitForChild("Weltkarte"))
local Zeitungswurf = require(Shared:WaitForChild("Zeitungswurf"))
local Karte = require(script.Parent.Karte)
local Klaenge = require(script.Parent.Klaenge)
local ShopUi = require(script.Parent.ShopUi)

local ZeitungUi = {}

local spieler = Players.LocalPlayer

local ART = "Zeitung" -- JobArt dieses Jobs (wie in ZeitungJob.luau)
local AKTION = "ZeitungWerfen" -- Name der Aktion bei ContextActionService
local TAG_KASTEN = "Briefkasten" -- setzt CourierJob.luau auf dem Server
local SYMBOL = "📰"
local TAKT = 0.1 -- Sekunden zwischen zwei Vorschau-Rechnungen (dazwischen wird nur geglättet)
local VORSCHAU_NAH = 40 -- Studs: nur so nah an einem offenen Briefkasten zeigt sich der Ring
local PUNKTE = 7 -- Bahn-Punkte vor dem Ring
local GLAETTEN = 0.35 -- so viel rücken Ring und Punkte in jedem Bild zum neuen Ort
local MAX_FLUEGE = 12 -- so viele fliegende Zeitungen höchstens gleichzeitig
local FLUG_SICHT = 300 -- Studs: weiter weg von der Kamera wird kein Flug gezeigt
local FLUG_HOEREN = 40 -- Studs: so nah landende fremde Zeitungen machen ein leises "Flapp"
local SCHWUNG_SICHT = 80 -- Studs: so nah schwingt der Arm des Werfers sichtbar
local SCHWUNG_DAUER = 0.3 -- Sekunden für einen Arm-Schwung
local DREHUNG = math.rad(720) -- so schnell dreht sich eine fliegende Zeitung (pro Sekunde)
local ROLLE_GROESSE = Vector3.new(1.1, 0.42, 0.42) -- wie die liegende Zeitung des Servers
local ARTEN = { Volltreffer = true, Zugestellt = true, Daneben = true, Weg = true }

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local FARBE = {
	Tinte = rgb(62, 70, 118), -- Schrift und Schatten wie im Hud
	Weiss = rgb(255, 255, 255),
	Creme = rgb(255, 251, 243),
	Rosa = rgb(255, 160, 190),
	RosaHell = rgb(255, 208, 222),
	Pfirsich = rgb(255, 196, 150),
	Grau = rgb(176, 178, 196),
	GrauHell = rgb(222, 224, 236),
	Gold = rgb(255, 214, 92), -- Ring: Volltreffer
	Minz = rgb(84, 214, 170), -- Ring: zugestellt
	Papier = rgb(240, 236, 224),
}
local SCHRIFT = Enum.Font.FredokaOne

----------------------------------------------------------------------
-- Kleine Helfer (wie im Hud)
----------------------------------------------------------------------

local gemeldet: { [string]: boolean } = {}

-- Fehler werden einmal gewarnt, danach läuft der Rest weiter
local function geschuetzt(name: string, f: (...any) -> (), ...: any)
	local ok, fehler = pcall(f, ...)
	if not ok and not gemeldet[name] then
		gemeldet[name] = true
		warn("[Jelly Harbor] ZeitungUi (" .. name .. "): " .. tostring(fehler))
	end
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

local function ecken(objekt: GuiObject, radius: number?)
	neu("UICorner", { CornerRadius = if radius then UDim.new(0, radius) else UDim.new(1, 0) }, objekt)
end

local function kontur(objekt: GuiObject, farbe: Color3, dicke: number): UIStroke
	return neu("UIStroke", { Color = farbe, Thickness = dicke, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, objekt)
end

local function verlauf(objekt: GuiObject, oben: Color3, unten: Color3): UIGradient
	return neu("UIGradient", {
		Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, oben), ColorSequenceKeypoint.new(1, unten) }),
		Rotation = 90,
	}, objekt)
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

local function tween(objekt: Instance, dauer: number, ziel: { [string]: any }, stil: Enum.EasingStyle?)
	local t =
		TweenService:Create(objekt, TweenInfo.new(dauer, stil or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), ziel)
	t:Play()
	return t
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

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function istTouchGeraet(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function bildschirm(): Vector2
	local kamera = Workspace.CurrentCamera
	return if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
end

-- Config.Zeitung geschützt und begrenzt (bei jedem Gebrauch neu gelesen, wie auf dem Server)
local function einstellungen(): Zeitungswurf.Einstellungen
	return Zeitungswurf.einstellungen((Config :: any).Zeitung)
end

local function wurzel(): BasePart?
	local figur = spieler.Character
	local w = figur and figur:FindFirstChild("HumanoidRootPart")
	return if w and w:IsA("BasePart") then w else nil
end

-- Zeitungen in der Tasche (Attribut vom Server, 0 ohne Runde)
local function zeitungen(): number
	local n = spieler:GetAttribute("Zeitungen")
	return if type(n) == "number" then n else 0
end

-- Offene Hausnummern der Runde aus dem Attribut ZeitungZiele ("108,109,121")
local function zielNummern(): { number }
	local liste = {}
	local text = spieler:GetAttribute("ZeitungZiele")
	if type(text) == "string" then
		for _, teil in string.split(text, ",") do
			local nr = tonumber(teil)
			if nr then
				table.insert(liste, nr)
			end
		end
	end
	return liste
end

-- Ordner unter der Kamera: nur auf diesem Bildschirm zu sehen
local function kameraOrdner(name: string): Folder?
	local kamera = Workspace.CurrentCamera
	if not kamera then
		return nil
	end
	local f = kamera:FindFirstChild(name)
	if f and f:IsA("Folder") then
		return f
	end
	return neu("Folder", { Name = name }, kamera)
end

----------------------------------------------------------------------
-- Briefkästen (Tag "Briefkasten", Attribut HausNr), auch später hereingestreamte
----------------------------------------------------------------------

local kaesten: { [number]: BasePart } = {}
local letzteSuche = -math.huge

local function kastenGueltig(k: BasePart?): boolean
	return k ~= nil and k.Parent ~= nil and k:IsDescendantOf(Workspace)
end

local function merkeKasten(k: Instance)
	if not k:IsA("BasePart") or k:FindFirstAncestor("KioskWackelhausen") then
		return
	end
	local nr = k:GetAttribute("HausNr")
	if type(nr) == "number" and not kastenGueltig(kaesten[nr]) then
		kaesten[nr] = k
	end
end

local function kastenFuer(nr: number): BasePart?
	local k = kaesten[nr]
	if kastenGueltig(k) then
		return k
	end
	kaesten[nr] = nil
	-- Höchstens einmal pro Sekunde alle Kästen neu durchsehen (etwa 45 Stück)
	local jetzt = os.clock()
	if jetzt - letzteSuche >= 1 then
		letzteSuche = jetzt
		for _, d in CollectionService:GetTagged(TAG_KASTEN) do
			merkeKasten(d)
		end
	end
	return if kastenGueltig(kaesten[nr]) then kaesten[nr] else nil
end

----------------------------------------------------------------------
-- Knopf (Touch) und Chip (PC und Controller)
--   Eigene ScreenGui "JellyZeitung" mit DisplayOrder 3: über Hud (1) und Minikarte (2), unter der großen
--   Karte (10) und dem Shop (20). Ist ein Fenster offen, liegt es also über dem Knopf.
----------------------------------------------------------------------

local gui: ScreenGui? = nil
local chip: Frame? = nil
local chipText: TextLabel? = nil
local chipSkala: UIScale? = nil
local knopf: Frame? = nil
local knopfVerlauf: UIGradient? = nil
local knopfText: TextLabel? = nil
local knopfZahl: TextLabel? = nil
local knopfAbzeichen: Frame? = nil

local werfen -- wird weiter unten festgelegt (Knopf und Taste rufen es auf)

local function baueChip(parent: Instance)
	local c = neu("Frame", {
		Name = "WerfenChip",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -16, 1, -16),
		Size = UDim2.fromOffset(190, 34),
		BackgroundColor3 = FARBE.Creme,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
	}, parent)
	ecken(c)
	kontur(c, FARBE.Pfirsich, 2.5)
	chipSkala = neu("UIScale", { Scale = 1 }, c)
	chipText = schrift(c, {
		Name = "Text",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -24, 0, 20),
		TextScaled = false,
		TextSize = 18,
		Text = "",
	})
	chip = c
end

local function baueKnopf(parent: Instance)
	local gruppe = neu("Frame", {
		Name = "WerfenKnopf",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(76, 76),
		Visible = false,
	}, parent)
	local schatten = neu("Frame", {
		Name = "Schatten",
		BackgroundColor3 = FARBE.Tinte,
		BackgroundTransparency = 0.75,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 4),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
	}, gruppe)
	ecken(schatten)
	local flaeche = neu("Frame", {
		Name = "Flaeche",
		BackgroundColor3 = FARBE.Weiss,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, gruppe)
	ecken(flaeche)
	knopfVerlauf = verlauf(flaeche, FARBE.RosaHell, FARBE.Rosa)
	kontur(flaeche, FARBE.Weiss, 3)
	schrift(flaeche, {
		Name = "Symbol",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.38),
		Size = UDim2.fromScale(0.5, 0.42),
		Text = SYMBOL,
		ZIndex = 4,
	})
	knopfText = schrift(flaeche, {
		Name = "Text",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.75),
		Size = UDim2.fromScale(0.8, 0.24),
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.5,
		Text = "Werfen",
		ZIndex = 4,
	})
	-- Rundes Abzeichen oben rechts: so viele Zeitungen sind noch in der Tasche
	local abzeichen = neu("Frame", {
		Name = "Abzeichen",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -8, 0, 8),
		Size = UDim2.fromOffset(26, 26),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, gruppe)
	ecken(abzeichen)
	kontur(abzeichen, FARBE.Rosa, 2)
	knopfAbzeichen = abzeichen
	knopfZahl = schrift(abzeichen, {
		Name = "Zahl",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.7, 0.7),
		Text = "0",
		ZIndex = 6,
	})
	local klick = neu("TextButton", {
		Name = "Klick",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 8,
	}, gruppe)
	klick.Activated:Connect(function()
		geschuetzt("Knopf", function()
			werfen()
		end)
	end)
	knopf = gruppe
end

-- Knopf über den Plumps-Knopf des Hud legen (dessen Lage hängt von der Bildschirmgröße ab: klein 62 px
-- mit Mitte (1, -140, 1, -55), sonst 84 px mit Mitte (1, -230, 1, -150)), Chip mit der Hud-Skala
local function ordneAn()
	local vp = bildschirm()
	local k = knopf
	if k then
		if math.min(vp.X, vp.Y) <= 500 then
			k.Size = UDim2.fromOffset(58, 58)
			k.Position = UDim2.new(1, -140, 1, -55 - 31 - 12 - 29)
		else
			k.Size = UDim2.fromOffset(76, 76)
			k.Position = UDim2.new(1, -230, 1, -150 - 42 - 16 - 38)
		end
	end
	local s = chipSkala
	if s then
		s.Scale = math.clamp(math.min(vp.X / 1100, vp.Y / 640), 0.6, 1)
	end
end

local function mitController(): boolean
	local art = UserInputService:GetLastInputType()
	return string.sub(art.Name, 1, 7) == "Gamepad"
end

-- Zahl, Text und Farbe von Knopf und Chip
local function aktualisiereAnzeige(sichtbar: boolean)
	local n = zeitungen()
	local touch = istTouchGeraet()
	local c, t = chip, chipText
	if c and t then
		c.Visible = sichtbar and not touch
		local text = if n > 0
			then string.format("%s %d   [%s] Werfen", SYMBOL, n, if mitController() then "R2" else "F")
			else string.format("%s 0   Heb deine Zeitungen auf", SYMBOL)
		if t.Text ~= text then
			t.Text = text
			c.Size = UDim2.fromOffset(math.ceil(textBreite(text, 18)) + 32, 34)
		end
	end
	local k = knopf
	if k then
		k.Visible = sichtbar and touch
		if knopfZahl then
			knopfZahl.Text = tostring(n)
		end
		if knopfAbzeichen then
			knopfAbzeichen.Visible = n > 0
		end
		if knopfText then
			knopfText.Text = if n > 0 then "Werfen" else "Leer"
		end
		local v = knopfVerlauf
		if v then
			local oben, unten = FARBE.RosaHell, FARBE.Rosa
			if n <= 0 then
				oben, unten = FARBE.GrauHell, FARBE.Grau
			end
			v.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, oben), ColorSequenceKeypoint.new(1, unten) })
		end
	end
end

local function baueGui()
	local playerGui = spieler:WaitForChild("PlayerGui")
	local g = neu("ScreenGui", {
		Name = "JellyZeitung",
		ResetOnSpawn = false,
		DisplayOrder = 3,
		Enabled = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	baueChip(g)
	baueKnopf(g)
	g.Parent = playerGui
	gui = g
	ordneAn()
end

----------------------------------------------------------------------
-- Werfen (F, R2, Touch-Knopf)
--   Gebunden ist die Taste nur, solange die eigene Runde läuft und Zeitungen in der Tasche sind.
--   Der Server prüft jeden Wurf selbst (Abstand, Tempo, Wurf-Pause).
----------------------------------------------------------------------

local remoteWurf: RemoteEvent? = nil
local aktiv = false
local gebunden = false
local letzterWurf = -math.huge

-- Liefert "geworfen", "gesperrt" (Wurf-Pause läuft noch) oder nil (gar nicht möglich)
werfen = function(): string?
	local remote = remoteWurf
	local w = wurzel()
	local kamera = Workspace.CurrentCamera
	if not aktiv or not remote or not w or not kamera or zeitungen() <= 0 then
		return nil
	end
	local figur = spieler.Character
	if figur and figur:GetAttribute("Ragdoll") == true then
		return nil
	end
	if ShopUi.istOffen() or Karte.istOffen() then
		return nil
	end
	-- Etwas länger als die Wurf-Pause des Servers (der lässt selbst noch 0,1 s Spielraum), damit kein Wurf
	-- unterwegs verloren geht
	local jetzt = os.clock()
	if jetzt - letzterWurf < einstellungen().WurfPause + 0.05 then
		return "gesperrt"
	end
	letzterWurf = jetzt
	remote:FireServer(kamera.CFrame.LookVector, w.Position, w.CFrame.LookVector)
	return "geworfen"
end

local function aktion(_name: string, zustand: Enum.UserInputState, _eingabe: InputObject): Enum.ContextActionResult
	if zustand ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	local ok, ergebnis = pcall(werfen)
	if ok and ergebnis ~= nil then
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end

local function binden(an: boolean)
	if an == gebunden then
		return
	end
	gebunden = an
	if an then
		ContextActionService:BindActionAtPriority(
			AKTION,
			aktion,
			false, -- kein Roblox-Touch-Knopf (der säße auf dem Plumps-Knopf), wir haben einen eigenen
			Enum.ContextActionPriority.Medium.Value,
			Enum.KeyCode.F,
			Enum.KeyCode.ButtonR2
		)
	else
		ContextActionService:UnbindAction(AKTION)
	end
end

----------------------------------------------------------------------
-- Vorschau: Ring am Aufprall und 7 Bahn-Punkte (lokale Teile unter der Kamera)
----------------------------------------------------------------------

local vorschauOrdner: Folder? = nil
local ring: Part? = nil
local punkte: { Part } = {}
local zielSchild: BillboardGui? = nil
local ringZiel: CFrame? = nil -- wohin der Ring geglättet wandert (nil = unsichtbar)
local punktZiele: { Vector3 } = {}
local ringNeu = true -- beim nächsten Bild direkt hinspringen statt zu gleiten
local naechsteRechnung = 0

local function vorschauTeil(name: string, groesse: Vector3, kugel: boolean): Part
	local p = neu("Part", {
		Name = name,
		Shape = if kugel then Enum.PartType.Ball else Enum.PartType.Cylinder,
		Size = groesse,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Material = Enum.Material.Neon,
		Color = FARBE.Weiss,
		Transparency = 1,
	})
	return p
end

local function baueVorschau()
	local ordner = kameraOrdner("ZeitungVorschau")
	if not ordner then
		return
	end
	vorschauOrdner = ordner
	local r = vorschauTeil("Zielring", Vector3.new(0.12, 3.2, 3.2), false)
	r.Parent = ordner
	ring = r
	punkte = {}
	for i = 1, PUNKTE do
		local p = vorschauTeil("Bahnpunkt" .. i, Vector3.new(0.28, 0.28, 0.28), true)
		p.Parent = ordner
		table.insert(punkte, p)
	end
	-- Kleines 🎯 über dem goldenen Ring
	local bb = neu("BillboardGui", {
		Name = "Volltreffer",
		Adornee = r,
		AlwaysOnTop = true,
		LightInfluence = 0,
		Size = UDim2.fromOffset(34, 34),
		StudsOffset = Vector3.new(0, 1.6, 0),
		Enabled = false,
	}, r)
	schrift(bb, { Size = UDim2.fromScale(1, 1), Text = "🎯" })
	zielSchild = bb
	ringZiel = nil
	ringNeu = true
end

local function vorschauWeg()
	if vorschauOrdner then
		vorschauOrdner:Destroy()
	end
	vorschauOrdner, ring, zielSchild, ringZiel = nil, nil, nil, nil
	punkte = {}
	punktZiele = {}
end

local function ringAus()
	ringZiel = nil
	ringNeu = true
	local r = ring
	if r then
		r.Transparency = 1
	end
	for _, p in punkte do
		p.Transparency = 1
	end
	if zielSchild then
		zielSchild.Enabled = false
	end
end

-- Strahl-Einstellungen wie auf dem Server (ZeitungJob.luau), dazu die eigenen lokalen Teile
local function strahlParams(extra: Instance?): RaycastParams
	local liste: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(liste, p.Character)
		end
	end
	for _, name in { "ZeitungVorschau", "ZeitungFluege" } do
		local kamera = Workspace.CurrentCamera
		local f = kamera and kamera:FindFirstChild(name)
		if f then
			table.insert(liste, f)
		end
	end
	local welt = Workspace:FindFirstChild("Welt")
	for _, name in { "Zeitungen", "Bewohner" } do
		local f = welt and welt:FindFirstChild(name)
		if f then
			table.insert(liste, f)
		end
	end
	if extra then
		table.insert(liste, extra)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = liste
	params.RespectCanCollide = true
	params.IgnoreWater = false
	return params
end

-- Wo bleibt eine daneben gegangene Zeitung liegen? Wie ruheOrt in ZeitungJob.luau:
-- flache Fläche: dort; Wand, Mast, Briefkasten: senkrecht darunter; Dach: Aufprall-Ort (sie rollt zurück).
local function ruheOrt(treffer: RaycastResult, params: RaycastParams): Vector3?
	local ort = treffer.Position
	local kasten = CollectionService:HasTag(treffer.Instance, TAG_KASTEN)
	local boden = ort
	if treffer.Normal.Y < 0.7 or kasten then
		local p2 = if kasten then strahlParams(treffer.Instance) else params
		local unten = Workspace:Raycast(ort + treffer.Normal * 0.5, Vector3.new(0, -Zeitungswurf.FALL_TIEFE, 0), p2)
		if not unten or unten.Material == Enum.Material.Water then
			return nil
		end
		boden = unten.Position
	end
	local ok, gelaende = pcall(Weltkarte.hoehe, boden.X, boden.Z)
	if ok and type(gelaende) == "number" and boden.Y > gelaende + Zeitungswurf.DACH_HOEHE then
		return ort
	end
	return boden
end

-- Plan und Bahn neu rechnen (alle TAKT Sekunden) und das Ziel für Ring und Punkte setzen
local function vorschauRechnen()
	local w = wurzel()
	local kamera = Workspace.CurrentCamera
	local r0, schild = ring, zielSchild
	if not w or not kamera or not r0 or not schild or zeitungen() <= 0 then
		ringAus()
		return
	end
	local c = einstellungen()
	-- Nur zeigen, wenn es hilft: ein offener Briefkasten der Runde ist in der Nähe
	local ziele: { Zeitungswurf.Ziel } = {}
	local teile: { BasePart } = {}
	local nah = false
	local reichweite = math.max(VORSCHAU_NAH, c.MaxWeite + 2)
	for _, nr in zielNummern() do
		local k = kastenFuer(nr)
		if k then
			table.insert(ziele, { nr = nr, pos = k.Position, groesse = k.Size })
			table.insert(teile, k)
			if flach(k.Position - w.Position).Magnitude <= reichweite then
				nah = true
			end
		end
	end
	-- Wie der Server: Kamera-Blick, am unteren Anschlag der Kamera der Blick der Figur
	local richtung = Zeitungswurf.wurfRichtung(kamera.CFrame.LookVector, w.CFrame.LookVector)
	if not nah or not richtung then
		ringAus()
		return
	end
	-- Genau wie der Server: Hand, Plan (Blick -> Figur -> Nah -> Frei) und Bahn mit Strahlen
	local hand = Zeitungswurf.hand(w.Position, richtung)
	local plan = Zeitungswurf.zielen(hand, richtung, ziele, c, w.CFrame.LookVector)
	if not plan then
		ringAus()
		return
	end
	local params = strahlParams(nil)
	local treffer, t, ort = Zeitungswurf.bahn(hand, plan.v, plan.dauer, function(a: Vector3, d: Vector3)
		return Workspace:Raycast(a, d, params)
	end)
	local farbe, durchsicht, ringOrt, voll = FARBE.Weiss, 0.6, nil, false
	if treffer and treffer.Material ~= Enum.Material.Water then
		for _, k in teile do
			if treffer.Instance == k then
				voll = flach(k.Position - hand).Magnitude >= c.VolltrefferMinWeite
				farbe, durchsicht, ringOrt = if voll then FARBE.Gold else FARBE.Minz, 0.35, ort
				break
			end
		end
		if not ringOrt then
			for _, k in teile do
				local d = flach(ort - k.Position).Magnitude
				if d <= c.LieferRadius and math.abs(ort.Y - k.Position.Y) <= Zeitungswurf.LIEFER_HOEHE then
					farbe, durchsicht, ringOrt = FARBE.Minz, 0.35, ort
					break
				end
			end
		end
		if not ringOrt then
			ringOrt = ruheOrt(treffer, params)
		end
	elseif treffer then
		ringOrt = treffer.Position -- Wasser: weiß auf der Oberfläche
	end
	if not ringOrt then
		ringAus() -- ins Leere
		return
	end
	ringZiel = CFrame.new(ringOrt + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90))
	r0.Color = farbe
	r0.Transparency = durchsicht
	schild.Enabled = voll
	for i, p in punkte do
		punktZiele[i] = Zeitungswurf.punkt(hand, plan.v, t * i / (PUNKTE + 1))
		p.Color = farbe
		p.Transparency = durchsicht
	end
end

----------------------------------------------------------------------
-- 📰-Schilder über den Briefkästen der Runde (nur auf diesem Bildschirm)
--   Jeder Briefkasten hat schon ein Schild "Nr. 108" (Mitte 2,6 Studs über dem Kasten, 46 px hoch).
--   Das neue Schild hat denselben Ankerpunkt, ist aber 150 px hoch und trägt den Kreis ganz oben:
--   So sitzt der Kreis bei jeder Entfernung direkt über der Nummer. Für das aktuelle Ziel (JobZiel)
--   gibt es keins, dort zeigt das Hud schon die große Zielmarke.
----------------------------------------------------------------------

type Schild = { bb: BillboardGui, kreis: Frame, skala: UIScale, phase: number }

local schildOrdner: Folder? = nil
local schilder: { [number]: Schild } = {}

local function schildWeg(nr: number, ploppen: boolean)
	local s = schilder[nr]
	if not s then
		return
	end
	schilder[nr] = nil
	if ploppen then
		-- beliefert: kurz größer ploppen, dann weg
		tween(s.skala, 0.15, { Scale = 1.25 }, Enum.EasingStyle.Back)
		task.delay(0.15, function()
			s.bb:Destroy()
		end)
	else
		s.bb:Destroy()
	end
end

local function neuesSchild(nr: number, kasten: BasePart)
	local ordner = schildOrdner
	if not ordner then
		return
	end
	local bb = neu("BillboardGui", {
		Name = "ZeitungSchild",
		Adornee = kasten,
		StudsOffset = Vector3.new(0, 2.6, 0),
		Size = UDim2.fromOffset(48, 150),
		AlwaysOnTop = true,
		MaxDistance = 250,
		LightInfluence = 0,
		ResetOnSpawn = false,
	})
	local kreis = neu("Frame", {
		Name = "Kreis",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 3),
		Size = UDim2.fromOffset(44, 44),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
	}, bb)
	ecken(kreis)
	kontur(kreis, FARBE.Pfirsich, 2.5)
	local skala = neu("UIScale", { Scale = 1 }, kreis)
	schrift(kreis, {
		Name = "Symbol",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		Text = SYMBOL,
	})
	bb.Parent = ordner
	schilder[nr] = { bb = bb, kreis = kreis, skala = skala, phase = (nr % 7) * 0.9 }
end

local function schilderAktualisieren()
	if not aktiv then
		for nr in table.clone(schilder) do
			schildWeg(nr, false)
		end
		return
	end
	local offen: { [number]: boolean } = {}
	for _, nr in zielNummern() do
		offen[nr] = true
	end
	local jobZiel = spieler:GetAttribute("JobZiel")
	for nr, s in table.clone(schilder) do
		if not offen[nr] then
			schildWeg(nr, true)
		elseif nr == jobZiel or not kastenGueltig(s.bb.Adornee :: BasePart?) then
			schildWeg(nr, false)
		end
	end
	for nr in offen do
		if nr ~= jobZiel and not schilder[nr] then
			local k = kastenFuer(nr)
			if k then
				neuesSchild(nr, k)
			end
		end
	end
end

----------------------------------------------------------------------
-- Fliegende Zeitungen (alle Spieler, Remote ZeitungFlug)
--   Jede Zeitung ist genau 1 lokales Teil, eine gemeinsame RenderStepped-Verbindung setzt nur dessen
--   CFrame (und ist nur verbunden, solange etwas fliegt). Danach steckt bzw. liegt die echte Zeitung
--   des Servers da.
----------------------------------------------------------------------

type Flug = {
	teil: Part,
	von: Vector3,
	v: Vector3,
	dauer: number,
	art: string,
	endOrt: Vector3?,
	start: number,
	fremd: boolean, -- von einem anderen Spieler geworfen
}

local fluege: { Flug } = {}
local flugVerbindung: RBXScriptConnection? = nil

-- Lage im Flug: Achse quer zur Flugrichtung, dreht sich dabei um die Senkrechte
local function flugCFrame(f: Flug, t: number): CFrame
	local pos = Zeitungswurf.punkt(f.von, f.v, t)
	local vor = flach(f.v)
	if vor.Magnitude < 0.01 then
		vor = Vector3.new(0, 0, -1)
	end
	return CFrame.lookAt(pos, pos + vor) * CFrame.Angles(0, t * DREHUNG, 0)
end

local function flugEnde(f: Flug)
	local teil = f.teil
	local ende = flugCFrame(f, f.dauer)
	teil.CFrame = ende
	local ziel = f.endOrt
	if ziel and (f.art == "Volltreffer" or f.art == "Zugestellt") then
		-- kleiner Hüpfer in den Briefkasten
		tween(teil, 0.25, { CFrame = CFrame.new(ziel) * ende.Rotation })
		task.delay(0.27, function()
			teil:Destroy()
		end)
	elseif ziel and f.art == "Daneben" then
		-- fällt auf den Boden und liegt kurz, dann ersetzt sie die liegende Zeitung des Servers
		tween(teil, 0.2, { CFrame = CFrame.new(ziel + Vector3.new(0, 0.22, 0)) * CFrame.Angles(0, math.pi * 0.3, 0) })
		task.delay(0.4, function()
			teil:Destroy()
		end)
	else
		-- zurückgerollt oder weg: kleiner Platscher
		tween(teil, 0.2, { Size = ROLLE_GROESSE * 0.2, Transparency = 1 })
		task.delay(0.22, function()
			teil:Destroy()
		end)
	end
	-- Fremde Zeitungen in der Nähe machen leise "Flapp" (die eigenen schickt der Server als Klang)
	local kamera = Workspace.CurrentCamera
	if f.fremd and kamera and (ende.Position - kamera.CFrame.Position).Magnitude <= FLUG_HOEREN then
		Klaenge.spiele("ZeitungLand")
	end
end

local function flugSchritt()
	local jetzt = os.clock()
	for i = #fluege, 1, -1 do
		local f = fluege[i]
		local t = jetzt - f.start
		if f.teil.Parent == nil then
			table.remove(fluege, i)
		elseif t >= f.dauer then
			table.remove(fluege, i)
			flugEnde(f)
		else
			f.teil.CFrame = flugCFrame(f, t)
		end
	end
	if #fluege == 0 and flugVerbindung then
		flugVerbindung:Disconnect()
		flugVerbindung = nil
	end
end

-- Wurfschwung: Der rechte Arm des Werfers schwingt 0,3 s nach vorn (rein lokal, über Motor6D.Transform).
-- Die Fäustlinge der Glibbs sind an UpperArm, LowerArm und Hand geschweißt und schwingen mit.
local function schwung(werfer: number)
	local p = Players:GetPlayerByUserId(werfer)
	local figur = p and p.Character
	local arm = figur and figur:FindFirstChild("RightUpperArm")
	local motor = arm and arm:FindFirstChild("RightShoulder")
	local w = figur and figur:FindFirstChild("HumanoidRootPart")
	local kamera = Workspace.CurrentCamera
	if not motor or not motor:IsA("Motor6D") or not w or not w:IsA("BasePart") or not kamera then
		return
	end
	if (w.Position - kamera.CFrame.Position).Magnitude > SCHWUNG_SICHT then
		return
	end
	local start = os.clock()
	local verbindung: RBXScriptConnection? = nil
	verbindung = RunService.Stepped:Connect(function()
		local k = (os.clock() - start) / SCHWUNG_DAUER
		if k >= 1 or motor.Parent == nil then
			if verbindung then
				verbindung:Disconnect()
			end
			return
		end
		-- Positive Drehung um X hebt den R15-Arm nach vorn (die Figur schaut entlang -Z)
		motor.Transform = CFrame.Angles(math.rad(110) * math.sin(math.pi * k), 0, 0)
	end)
end

local function gueltigeZahl(x: any, min: number, max: number): boolean
	return type(x) == "number" and x == x and x >= min and x <= max
end

-- Der Server meldet einen Wurf: werfer (UserId), Start, Startgeschwindigkeit, Flugzeit, Ergebnis, Endort
local function neuerFlug(werfer: any, von: any, v: any, dauer: any, art: any, endOrt: any)
	if not gueltigeZahl(werfer, -1e15, 1e15) or not Zeitungswurf.gueltig(von) or not Zeitungswurf.gueltig(v) then
		return
	end
	if v.Magnitude >= 200 or not gueltigeZahl(dauer, 0, 2.1) or type(art) ~= "string" or not ARTEN[art] then
		return
	end
	if endOrt ~= nil and not Zeitungswurf.gueltig(endOrt) then
		return
	end
	local kamera = Workspace.CurrentCamera
	if not kamera or (von - kamera.CFrame.Position).Magnitude > FLUG_SICHT then
		return
	end
	local ordner = kameraOrdner("ZeitungFluege")
	if not ordner then
		return
	end
	while #fluege >= MAX_FLUEGE do
		local alt = table.remove(fluege, 1)
		if alt then
			alt.teil:Destroy()
		end
	end
	local teil = neu("Part", {
		Name = "Zeitung",
		Shape = Enum.PartType.Cylinder,
		Size = ROLLE_GROESSE,
		Color = FARBE.Papier,
		Material = Enum.Material.SmoothPlastic,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	})
	local f: Flug = {
		teil = teil,
		von = von,
		v = v,
		dauer = dauer,
		art = art,
		endOrt = endOrt,
		start = os.clock(),
		fremd = werfer ~= spieler.UserId,
	}
	teil.CFrame = flugCFrame(f, 0)
	teil.Parent = ordner
	table.insert(fluege, f)
	if not flugVerbindung then
		flugVerbindung = RunService.RenderStepped:Connect(function()
			geschuetzt("Flug", flugSchritt)
		end)
	end
	geschuetzt("Schwung", schwung, werfer)
end

----------------------------------------------------------------------
-- Zustand: aktiv, solange die eigene Zeitungsrunde läuft (nicht in der Lobby, Figur lebt)
----------------------------------------------------------------------

local gestartet = false
local verbindungen: { RBXScriptConnection } = {} -- nur solange aktiv, beim Deaktivieren getrennt
local naechsteSchilder = 0

-- Jedes Bild: Ring und Punkte gleiten zum neuen Ort, alle TAKT Sekunden wird neu gerechnet
local function vorschauSchritt(jetzt: number)
	if jetzt >= naechsteRechnung then
		naechsteRechnung = jetzt + TAKT
		vorschauRechnen()
	end
	local r, ziel = ring, ringZiel
	if not r or not ziel then
		return
	end
	if ringNeu then
		ringNeu = false
		r.CFrame = ziel
		for i, p in punkte do
			if punktZiele[i] then
				p.CFrame = CFrame.new(punktZiele[i])
			end
		end
		return
	end
	r.CFrame = r.CFrame:Lerp(ziel, GLAETTEN)
	for i, p in punkte do
		if punktZiele[i] then
			p.CFrame = CFrame.new(p.Position:Lerp(punktZiele[i], GLAETTEN))
		end
	end
end

-- Schilder langsam auf und ab (nur die Lage des Kreises), ab und zu fehlende Kästen nachtragen
local function schilderSchritt(jetzt: number)
	for _, s in schilder do
		s.kreis.Position = UDim2.new(0.5, 0, 0, 3 + 3 * math.sin(jetzt * 2.4 + s.phase))
	end
	if jetzt >= naechsteSchilder then
		naechsteSchilder = jetzt + 0.5
		schilderAktualisieren()
	end
end

local function sollAktiv(): boolean
	if remoteWurf == nil or spieler:GetAttribute("JobArt") ~= ART or spieler:GetAttribute("Bereich") == "Lobby" then
		return false
	end
	local figur = spieler.Character
	local humanoid = figur and figur:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0 and wurzel() ~= nil
end

local function aktivieren()
	aktiv = true
	baueVorschau()
	local playerGui = spieler:FindFirstChildOfClass("PlayerGui")
	if playerGui then
		schildOrdner = neu("Folder", { Name = "ZeitungSchilder" }, playerGui)
	end
	if gui then
		gui.Enabled = true
	end
	ordneAn()
	naechsteRechnung, naechsteSchilder = 0, 0
	table.insert(
		verbindungen,
		RunService.RenderStepped:Connect(function()
			local jetzt = os.clock()
			geschuetzt("Vorschau", vorschauSchritt, jetzt)
			geschuetzt("Schilder", schilderSchritt, jetzt)
		end)
	)
end

local function deaktivieren()
	aktiv = false
	binden(false)
	for _, v in verbindungen do
		v:Disconnect()
	end
	table.clear(verbindungen)
	vorschauWeg()
	schilderAktualisieren() -- räumt alle Schilder weg (aktiv ist false)
	if schildOrdner then
		schildOrdner:Destroy()
		schildOrdner = nil
	end
	if gui then
		gui.Enabled = false
	end
	aktualisiereAnzeige(false)
end

local function pruefeZustand()
	local soll = sollAktiv()
	if soll and not aktiv then
		aktivieren()
	elseif not soll and aktiv then
		deaktivieren()
	end
	if not aktiv then
		return
	end
	local voll = zeitungen() > 0
	aktualisiereAnzeige(true)
	binden(voll) -- leere Tasche: Taste frei, Knopf grau, Ring weg
	if not voll then
		ringAus()
	end
	schilderAktualisieren()
end

local function beiFigur(figur: Model)
	task.spawn(function()
		local humanoid = figur:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.Died:Connect(function()
				geschuetzt("Zustand", pruefeZustand)
			end)
		end
		geschuetzt("Zustand", pruefeZustand)
	end)
end

-- Neue Kamera: Vorschau dort neu anlegen, Bildschirmgröße beobachten
local kameraVerbindung: RBXScriptConnection? = nil
local function beobachteKamera()
	if kameraVerbindung then
		kameraVerbindung:Disconnect()
		kameraVerbindung = nil
	end
	local kamera = Workspace.CurrentCamera
	if kamera then
		kameraVerbindung = kamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			geschuetzt("Lage", ordneAn)
		end)
	end
	geschuetzt("Lage", ordneAn)
	if aktiv then
		vorschauWeg()
		geschuetzt("Vorschau", baueVorschau)
	end
end

function ZeitungUi.start()
	if gestartet then
		return
	end
	gestartet = true
	baueGui()

	-- Briefkästen über ihren Tag (auch beim Hereinstreamen)
	CollectionService:GetInstanceAddedSignal(TAG_KASTEN):Connect(function(k)
		geschuetzt("Kasten", merkeKasten, k)
	end)
	for _, k in CollectionService:GetTagged(TAG_KASTEN) do
		geschuetzt("Kasten", merkeKasten, k)
	end

	for _, name in { "JobArt", "Zeitungen", "ZeitungZiele", "JobZiel", "Bereich" } do
		spieler:GetAttributeChangedSignal(name):Connect(function()
			geschuetzt("Zustand", pruefeZustand)
		end)
	end
	spieler.CharacterAdded:Connect(beiFigur)
	spieler.CharacterRemoving:Connect(function()
		geschuetzt("Zustand", deaktivieren)
	end)
	if spieler.Character then
		beiFigur(spieler.Character)
	end
	UserInputService.LastInputTypeChanged:Connect(function()
		if aktiv then
			geschuetzt("Anzeige", aktualisiereAnzeige, true)
		end
	end)
	beobachteKamera()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(beobachteKamera)

	-- Remotes nicht blockierend holen. Fehlen sie, bleibt das Modul still (kein Knopf, kein Ring).
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
		local wurf = remotes and remotes:WaitForChild("ZeitungWurf", 30)
		local flug = remotes and remotes:WaitForChild("ZeitungFlug", 30)
		if wurf and wurf:IsA("RemoteEvent") then
			remoteWurf = wurf
		end
		if flug and flug:IsA("RemoteEvent") then
			flug.OnClientEvent:Connect(function(...)
				geschuetzt("Flug", neuerFlug, ...)
			end)
		end
		geschuetzt("Zustand", pruefeZustand)
	end)
end

-- Nur für Tests (Sim-Szenario): Zustand ansehen und den Wurf direkt auslösen
ZeitungUi._intern = {
	istAktiv = function(): boolean
		return aktiv
	end,
	istGebunden = function(): boolean
		return gebunden
	end,
	schilder = schilder,
	fluege = fluege,
	werfen = function(): string?
		return werfen()
	end,
}

return ZeitungUi
