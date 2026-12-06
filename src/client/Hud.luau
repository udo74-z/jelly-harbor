-- Bildschirmanzeige: Perlen, Job-Hinweis, Booster, Shop-Knopf, Plumps-Knopf (Touch), Meldungen
-- und die Zielanzeige der Jobs (Highlight am Briefkasten, Zielmarke im Raum, Randpfeil).
--
-- Platz für die Minikarte (Karte.luau) bleibt frei:
--   * PC/Konsole: unten links ein Kreis von ~196 px (Unterkante 62 px über dem Bildschirmrand).
--     Darunter liegt nur die kleine Steuerungshilfe (16 px vom Rand, 22 px hoch).
--   * Touch: oben links ab y = 120 px. Die Perlen-Anzeige liegt darüber bei (16, 16), höchstens
--     52 px hoch, also Unterkante bei y = 68 px.

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local ShopUi = require(script.Parent.ShopUi)

local Hud = {}

local spieler = Players.LocalPlayer

----------------------------------------------------------------------
-- Farben und Maße
----------------------------------------------------------------------

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local FARBE = {
	Tinte = rgb(62, 70, 118), -- dunkles Blau-Lila für Schrift und Schatten
	Creme = rgb(255, 251, 243),
	CremeUnten = rgb(244, 236, 255),
	Weiss = rgb(255, 255, 255),
	Blau = rgb(122, 176, 255),
	BlauHell = rgb(186, 218, 255),
	Rosa = rgb(255, 160, 190),
	RosaHell = rgb(255, 208, 222),
	Pfirsich = rgb(255, 196, 150),
	Mint = rgb(140, 222, 190),
	MintHell = rgb(200, 244, 224),
	Lavendel = rgb(190, 170, 255),
	LavendelHell = rgb(226, 214, 255),
	Gelb = rgb(255, 226, 130),
	GelbHell = rgb(255, 244, 196),
	Perle = rgb(236, 244, 255),
}

local SCHRIFT = Enum.Font.FredokaOne
local SCHRIFT_KLEIN = Enum.Font.GothamBold

local RAND = 16 -- Abstand zum Bildschirmrand
local STUD_IN_METER = 0.28
local ZIEL_NAH = 260 -- bis zu dieser Entfernung (Studs) leuchtet der Briefkasten
local ZIEL_HIER = 7 -- so nah am Ziel wird die Zielmarke ausgeblendet

----------------------------------------------------------------------
-- Hilfsfunktionen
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
	-- Bei Textknöpfen soll der Rand am Rahmen sitzen, nicht an der Schrift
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

-- Panel mit weichem Schatten darunter. Liefert (gruppe, panel, skala):
-- die Gruppe trägt Position/Größe und eine UIScale, das Panel ist die sichtbare Fläche.
local function panel(
	parent: Instance,
	name: string,
	groesse: UDim2,
	position: UDim2,
	anker: Vector2,
	oben: Color3,
	unten: Color3,
	randFarbe: Color3,
	radius: number?
): (Frame, Frame, UIScale)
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
		Position = UDim2.fromOffset(0, 4),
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
	kontur(flaeche, randFarbe, 3)
	return gruppe, flaeche, skala
end

-- Kleiner weißer Glanzstreifen oben in einem Panel (wirkt wie Gelee)
local function glanz(flaeche: Frame, zIndex: number)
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

local function tween(
	objekt: Instance,
	dauer: number,
	ziel: { [string]: any },
	stil: Enum.EasingStyle?,
	richtung: Enum.EasingDirection?
)
	local t = TweenService:Create(
		objekt,
		TweenInfo.new(dauer, stil or Enum.EasingStyle.Quad, richtung or Enum.EasingDirection.Out),
		ziel
	)
	t:Play()
	return t
end

-- Zahl mit Tausenderpunkten: 12345 -> "12.345"
local function tausender(n: number): string
	local s = tostring(math.floor(math.abs(n) + 0.5))
	local teile = {}
	local laenge = #s
	local erste = laenge % 3
	if erste > 0 then
		table.insert(teile, string.sub(s, 1, erste))
	end
	for i = erste + 1, laenge, 3 do
		table.insert(teile, string.sub(s, i, i + 2))
	end
	local text = table.concat(teile, ".")
	if n < 0 then
		text = "-" .. text
	end
	return text
end

local function minutenText(sekunden: number): string
	sekunden = math.max(0, math.floor(sekunden))
	return string.format("%d:%02d", sekunden // 60, sekunden % 60)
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

----------------------------------------------------------------------
-- Zustand
----------------------------------------------------------------------

local gestartet = false
local gui: ScreenGui
local meldungGui: ScreenGui
local pfeilGui: ScreenGui
local skalen: { UIScale } = {} -- UIScales der Panels (Bildschirmgröße)
local skalaWert = 1
local inLobby = false -- Hud.setzeLobby: in der Lobby kein Shop-Knopf und kein Zielpfeil

----------------------------------------------------------------------
-- Perlen (oben links, zählt animiert hoch)
----------------------------------------------------------------------

local perlenGruppe: Frame
local perlenText: TextLabel
local perlenIconSkala: UIScale
local perlenZiel: number? = nil -- Wert des Attributs (nil = noch nicht geladen)
local perlenAnzeige = 0 -- gerade angezeigter (gleitender) Wert
local perlenGezeigt = -1 -- zuletzt geschriebene ganze Zahl (spart Text-Updates)

local function baueFlieger(betrag: number)
	local positiv = betrag > 0
	local l = schrift(perlenGruppe, {
		Name = "Flieger",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(1, 10, 0.5, 0),
		Size = UDim2.fromOffset(110, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = if positiv then FARBE.Mint else FARBE.Rosa,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.35,
		Text = (if positiv then "+" else "-") .. tausender(math.abs(betrag)),
		ZIndex = 6,
	})
	tween(l, 1.2, {
		Position = UDim2.new(1, 18, 0.5, -30),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	task.delay(1.3, function()
		l:Destroy()
	end)
end

local function aktualisierePerlen()
	local wert = spieler:GetAttribute("Perlen")
	if typeof(wert) ~= "number" then
		return
	end
	local alt = perlenZiel
	perlenZiel = wert
	if alt == nil then
		-- erster Wert nach dem Laden: sofort anzeigen, nicht hochzählen
		perlenAnzeige = wert
		return
	end
	local diff = wert - alt
	if diff ~= 0 then
		baueFlieger(diff)
		if diff > 0 then
			perlenIconSkala.Scale = 1.35
			tween(perlenIconSkala, 0.45, { Scale = 1 }, Enum.EasingStyle.Back)
		end
	end
end

-- Jedes Frame: angezeigten Wert sanft zum Ziel bewegen
local function perlenSchritt(dt: number)
	local ziel = perlenZiel or 0
	if perlenAnzeige ~= ziel then
		local schritt = (ziel - perlenAnzeige) * math.min(1, dt * 7)
		if math.abs(schritt) < 1 then
			schritt = if ziel > perlenAnzeige
				then math.min(1, ziel - perlenAnzeige)
				else math.max(-1, ziel - perlenAnzeige)
		end
		perlenAnzeige += schritt
		if math.abs(ziel - perlenAnzeige) < 0.5 then
			perlenAnzeige = ziel
		end
	end
	local ganz = math.floor(perlenAnzeige + 0.5)
	if ganz ~= perlenGezeigt then
		perlenGezeigt = ganz
		perlenText.Text = tausender(ganz)
	end
end

local function bauePerlen()
	local gruppe, flaeche, skala = panel(
		gui,
		"Perlen",
		UDim2.fromOffset(214, 52),
		UDim2.fromOffset(RAND, RAND),
		Vector2.new(0, 0),
		FARBE.Creme,
		FARBE.CremeUnten,
		FARBE.BlauHell,
		18
	)
	perlenGruppe = gruppe
	table.insert(skalen, skala)
	glanz(flaeche, 3)

	-- Die Perle: runde, schimmernde Kugel mit Glanzpunkt
	local perle = neu("Frame", {
		Name = "Perle",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(30, 26),
		Size = UDim2.fromOffset(36, 36),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, flaeche)
	ecken(perle)
	neu("UIGradient", {
		Rotation = 45,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, FARBE.Weiss),
			ColorSequenceKeypoint.new(0.55, FARBE.Perle),
			ColorSequenceKeypoint.new(1, FARBE.LavendelHell),
		}),
	}, perle)
	kontur(perle, FARBE.Weiss, 2)
	perlenIconSkala = neu("UIScale", { Scale = 1 }, perle)
	local punkt = neu("Frame", {
		Name = "Glanzpunkt",
		Position = UDim2.fromOffset(8, 6),
		Size = UDim2.fromOffset(10, 8),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, perle)
	ecken(punkt)
	local rosa = neu("Frame", {
		Name = "Schimmer",
		Position = UDim2.fromOffset(20, 22),
		Size = UDim2.fromOffset(9, 7),
		BackgroundColor3 = FARBE.RosaHell,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, perle)
	ecken(rosa)

	perlenText = schrift(flaeche, {
		Name = "Anzahl",
		Position = UDim2.fromOffset(56, 9),
		Size = UDim2.new(1, -110, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "0",
		ZIndex = 4,
	})
	schrift(flaeche, {
		Name = "Einheit",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 2),
		Size = UDim2.fromOffset(52, 18),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = FARBE.Lavendel,
		Font = SCHRIFT_KLEIN,
		Text = "Perlen",
		ZIndex = 4,
	})
end

----------------------------------------------------------------------
-- Job-Hinweis (oben Mitte), Booster-Anzeige darunter, Turbo-Abzeichen
----------------------------------------------------------------------

local hinweisGruppe: Frame
local hinweisSkala: UIScale
local hinweisText: TextLabel
local hinweisInhalt = ""

local boosterGruppe: Frame
local boosterText: TextLabel
local boosterBalken: Frame
local boosterAktiv = false
local boosterLetzterText = ""

local turboGruppe: Frame

local function bildschirmGroesse(): Vector2
	local kamera = Workspace.CurrentCamera
	if kamera then
		return kamera.ViewportSize
	end
	return Vector2.new(1280, 720)
end

-- Breite und Lage der Leisten oben in der Mitte neu berechnen
local function ordneObenAn()
	if not hinweisGruppe then
		return
	end
	local vp = bildschirmGroesse()
	-- Platz zwischen Perlen-Anzeige (links) und Shop-Knopf (rechts), in unskalierten Pixeln
	local frei = vp.X / skalaWert - 2 * (RAND + 240)
	local maxBreite = math.max(200, math.min(560, frei))
	local breite = math.clamp(textBreite(hinweisInhalt, 22, SCHRIFT) + 78, 200, maxBreite)
	hinweisGruppe.Size = UDim2.fromOffset(breite, 46)

	local y = RAND
	if hinweisGruppe.Visible then
		y += math.floor((46 + 10) * skalaWert + 0.5)
	end
	-- Darunter steht während einer Runde mit Countdown die Uhr (JobUhr.luau, 42 hoch)
	if spieler:GetAttribute("JobEnde") ~= nil then
		y += math.floor((42 + 10) * skalaWert + 0.5)
	end
	boosterGruppe.Position = UDim2.new(0.5, 0, 0, y)
end

local function aktualisiereHinweis()
	local h = spieler:GetAttribute("JobHinweis")
	if typeof(h) == "string" and h ~= "" then
		local warSichtbar = hinweisGruppe.Visible
		hinweisInhalt = h
		hinweisText.Text = h
		hinweisGruppe.Visible = true
		if warSichtbar then
			hinweisSkala.Scale = skalaWert * 1.06
		else
			hinweisSkala.Scale = skalaWert * 0.6
		end
		tween(hinweisSkala, 0.4, { Scale = skalaWert }, Enum.EasingStyle.Back)
	else
		hinweisInhalt = ""
		hinweisGruppe.Visible = false
	end
	ordneObenAn()
end

local function baueHinweis()
	local gruppe, flaeche, skala = panel(
		gui,
		"JobHinweis",
		UDim2.fromOffset(420, 46),
		UDim2.new(0.5, 0, 0, RAND),
		Vector2.new(0.5, 0),
		FARBE.GelbHell,
		rgb(255, 222, 190),
		FARBE.Pfirsich,
		23
	)
	hinweisGruppe = gruppe
	hinweisSkala = skala
	table.insert(skalen, skala)
	gruppe.Visible = false
	glanz(flaeche, 3)

	local icon = neu("Frame", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 6, 0.5, 0),
		Size = UDim2.fromOffset(36, 36),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, flaeche)
	ecken(icon)
	kontur(icon, FARBE.Pfirsich, 2)
	schrift(icon, {
		Size = UDim2.fromScale(1, 1),
		Text = "📦",
		ZIndex = 5,
	})
	neu("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 6),
	}, icon)

	hinweisText = schrift(flaeche, {
		Name = "Text",
		Position = UDim2.fromOffset(50, 8),
		Size = UDim2.new(1, -62, 1, -16),
		ZIndex = 4,
	})
end

local function aktualisiereBooster()
	local bis = spieler:GetAttribute("BoosterBis")
	local rest = 0
	if typeof(bis) == "number" then
		rest = bis - Workspace:GetServerTimeNow()
	end
	local aktiv = rest > 0
	if aktiv ~= boosterAktiv then
		boosterAktiv = aktiv
		boosterGruppe.Visible = aktiv
		if aktiv then
			local skala = boosterGruppe:FindFirstChildOfClass("UIScale")
			if skala then
				skala.Scale = skalaWert * 0.6
				tween(skala, 0.4, { Scale = skalaWert }, Enum.EasingStyle.Back)
			end
		end
	end
	if not aktiv then
		return
	end
	local text = "Speed-Booster  " .. minutenText(rest)
	if text ~= boosterLetzterText then
		boosterLetzterText = text
		boosterText.Text = text
	end
	local gesamt = 600
	if typeof(Config.Robux) == "table" and typeof(Config.Robux.BoosterSekunden) == "number" then
		gesamt = math.max(1, Config.Robux.BoosterSekunden)
	end
	local anteil = math.clamp(rest / math.max(gesamt, rest), 0, 1)
	boosterBalken.Size = UDim2.new(anteil, 0, 1, 0)
end

local function baueBooster()
	local gruppe, flaeche, skala = panel(
		gui,
		"Booster",
		UDim2.fromOffset(236, 40),
		UDim2.new(0.5, 0, 0, RAND),
		Vector2.new(0.5, 0),
		FARBE.MintHell,
		rgb(170, 232, 206),
		FARBE.Weiss,
		20
	)
	boosterGruppe = gruppe
	table.insert(skalen, skala)
	gruppe.Visible = false
	glanz(flaeche, 3)

	schrift(flaeche, {
		Name = "Blitz",
		Position = UDim2.fromOffset(10, 6),
		Size = UDim2.fromOffset(26, 26),
		Text = "⚡",
		ZIndex = 4,
	})
	boosterText = schrift(flaeche, {
		Name = "Text",
		Position = UDim2.fromOffset(40, 5),
		Size = UDim2.new(1, -52, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 4,
	})
	-- Restzeit als kleiner Balken
	local schiene = neu("Frame", {
		Name = "Schiene",
		Position = UDim2.new(0, 40, 1, -11),
		Size = UDim2.new(1, -54, 0, 6),
		BackgroundColor3 = FARBE.Weiss,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, flaeche)
	ecken(schiene)
	boosterBalken = neu("Frame", {
		Name = "Balken",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = rgb(92, 196, 160),
		BorderSizePixel = 0,
		ZIndex = 5,
	}, schiene)
	ecken(boosterBalken)
end

local function aktualisiereTurbo()
	turboGruppe.Visible = spieler:GetAttribute("TurboPass") == true and not inLobby
end

local function baueTurbo()
	local gruppe, flaeche, skala = panel(
		gui,
		"Turbo",
		UDim2.fromOffset(150, 30),
		UDim2.new(1, -RAND, 0, RAND + 62),
		Vector2.new(1, 0),
		FARBE.LavendelHell,
		rgb(206, 190, 255),
		FARBE.Weiss,
		15
	)
	turboGruppe = gruppe
	table.insert(skalen, skala)
	gruppe.Visible = false
	schrift(flaeche, {
		Name = "Text",
		Position = UDim2.fromOffset(8, 5),
		Size = UDim2.new(1, -16, 1, -10),
		Text = "🚀 Turbo-Glibb",
		ZIndex = 4,
	})
end

----------------------------------------------------------------------
-- Meldungen (kurze Hinweise unten in der Mitte, bei offenem Shop oben)
----------------------------------------------------------------------

local meldungGruppe: Frame
local meldungFlaeche: Frame
local meldungSchatten: Frame
local meldungRand: UIStroke
local meldungText: TextLabel
local meldungSkala: UIScale
local meldungZaehler = 0
local meldungAusblenden: { Tween } = {} -- laufende Ausblend-Tweens der aktuellen Meldung
local MELDUNG_GROESSE = 22

local function shopIstOffen(): boolean
	local f = (ShopUi :: any).istOffen
	if typeof(f) == "function" then
		local ok, offen = pcall(f)
		return ok and offen == true
	end
	return false
end

local function setzeMeldungSichtbarkeit(t: number)
	-- t = 0: ganz sichtbar, 1: unsichtbar
	meldungFlaeche.BackgroundTransparency = t
	meldungSchatten.BackgroundTransparency = 0.78 + 0.22 * t
	meldungRand.Transparency = t
	meldungText.TextTransparency = t
end

local function baueMeldung()
	local gruppe, flaeche, skala = panel(
		meldungGui,
		"Meldung",
		UDim2.fromOffset(300, 46),
		UDim2.new(0.5, 0, 0.8, 0),
		Vector2.new(0.5, 0.5),
		FARBE.Creme,
		FARBE.CremeUnten,
		FARBE.Lavendel,
		23
	)
	meldungGruppe = gruppe
	meldungFlaeche = flaeche
	meldungSkala = skala
	meldungSchatten = gruppe:FindFirstChild("Schatten") :: Frame
	meldungRand = flaeche:FindFirstChildOfClass("UIStroke") :: UIStroke
	meldungText = schrift(flaeche, {
		Name = "Text",
		Position = UDim2.fromOffset(18, 8),
		Size = UDim2.new(1, -36, 1, -16),
		ZIndex = 4,
	})
	gruppe.Visible = false
end

-- Sichtbare Meldung nach oben bzw. unten schieben, wenn der Shop auf- oder zugeht
local function meldungPlatz()
	if not meldungGruppe.Visible then
		return
	end
	local y = if shopIstOffen() then 0.1 else 0.8
	if math.abs(meldungGruppe.Position.Y.Scale - y) > 0.01 then
		meldungGruppe.Position = UDim2.new(0.5, 0, y, 0)
	end
end

function Hud.meldung(nachricht: string)
	if not gestartet or not meldungGruppe then
		print("[Jelly Harbor] " .. tostring(nachricht))
		return
	end
	nachricht = tostring(nachricht)
	meldungZaehler += 1
	local nummer = meldungZaehler
	-- Ein laufendes Ausblenden der vorigen Meldung abbrechen, sonst macht es die neue unsichtbar
	for _, t in meldungAusblenden do
		t:Cancel()
	end
	table.clear(meldungAusblenden)

	-- Seitlich frei halten: PC Minikarte unten links (bis x = 212), Touch Plumps-Knopf unten rechts
	local vp = bildschirmGroesse()
	local seite = 228
	if istTouchGeraet() then
		seite = if math.min(vp.X, vp.Y) <= 500 then 187 else 288
	end
	local maxBreite = math.max(220, math.min(640, (vp.X - 2 * seite) / skalaWert))
	local breite = math.clamp(textBreite(nachricht, MELDUNG_GROESSE, SCHRIFT) + 44, 160, maxBreite)
	meldungGruppe.Size = UDim2.fromOffset(breite, 46)
	meldungText.Text = nachricht

	-- Bei offenem Shop-Fenster oben anzeigen, sonst verdeckt es die Meldung
	local y = if shopIstOffen() then 0.1 else 0.8
	meldungGruppe.Position = UDim2.new(0.5, 0, y, 12)
	meldungGruppe.Visible = true
	setzeMeldungSichtbarkeit(0)
	meldungSkala.Scale = skalaWert * 0.7
	tween(meldungSkala, 0.35, { Scale = skalaWert }, Enum.EasingStyle.Back)
	tween(meldungGruppe, 0.3, { Position = UDim2.new(0.5, 0, y, 0) }, Enum.EasingStyle.Back)

	task.delay(3.4, function()
		if meldungZaehler ~= nummer then
			return
		end
		local info = TweenInfo.new(0.5)
		for _, eintrag in
			{
				{ meldungFlaeche, { BackgroundTransparency = 1 } },
				{ meldungSchatten, { BackgroundTransparency = 1 } },
				{ meldungRand, { Transparency = 1 } },
				{ meldungText, { TextTransparency = 1 } },
			} :: { { any } }
		do
			local t = TweenService:Create(eintrag[1], info, eintrag[2])
			table.insert(meldungAusblenden, t)
			t:Play()
		end
		task.delay(0.55, function()
			if meldungZaehler == nummer then
				meldungGruppe.Visible = false
			end
		end)
	end)
end

----------------------------------------------------------------------
-- Knöpfe: Shop (oben rechts), Plumps (nur Touch), Steuerungshilfe (nur PC)
----------------------------------------------------------------------

local shopGruppe: Frame
local plumpsGruppe: Frame? = nil
local plumpsSkala: UIScale? = nil
local hilfeText: TextLabel? = nil
local ragdollAnfrage: RemoteEvent? = nil
local letztesPlumpsen = 0

-- Sanftes Größer-Werden beim Darüberfahren und Eindrücken beim Klicken
local function knopfEffekt(knopf: GuiButton, skala: UIScale, eigeneGroesse: boolean?)
	local function basis(): number
		return if eigeneGroesse then 1 else skalaWert
	end
	knopf.MouseEnter:Connect(function()
		tween(skala, 0.15, { Scale = basis() * 1.06 })
	end)
	knopf.MouseLeave:Connect(function()
		tween(skala, 0.15, { Scale = basis() })
	end)
	knopf.MouseButton1Down:Connect(function()
		tween(skala, 0.08, { Scale = basis() * 0.92 })
	end)
	knopf.MouseButton1Up:Connect(function()
		tween(skala, 0.25, { Scale = basis() }, Enum.EasingStyle.Back)
	end)
end

local function unsichtbarerKnopf(parent: Instance, name: string): TextButton
	local k = neu("TextButton", {
		Name = name,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 8,
	}, parent)
	return k
end

local function baueShopKnopf()
	local gruppe, flaeche, skala = panel(
		gui,
		"ShopKnopf",
		UDim2.fromOffset(150, 52),
		UDim2.new(1, -RAND, 0, RAND),
		Vector2.new(1, 0),
		rgb(255, 214, 230),
		FARBE.Lavendel,
		FARBE.Weiss,
		18
	)
	shopGruppe = gruppe
	table.insert(skalen, skala)
	glanz(flaeche, 3)
	local icon = neu("Frame", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 8, 0.5, 0),
		Size = UDim2.fromOffset(36, 36),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, flaeche)
	ecken(icon)
	schrift(icon, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(24, 24),
		Text = "⚡",
		ZIndex = 5,
	})
	schrift(flaeche, {
		Name = "Text",
		Position = UDim2.fromOffset(52, 10),
		Size = UDim2.new(1, -62, 1, -20),
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.55,
		Text = "Shop",
		ZIndex = 4,
	})

	local knopf = unsichtbarerKnopf(gruppe, "Klick")
	knopfEffekt(knopf, skala)
	knopf.Activated:Connect(function()
		local ok, fehler = pcall(function()
			local offen = shopIstOffen()
			if offen then
				ShopUi.schliessen()
			else
				ShopUi.oeffnen()
			end
		end)
		if not ok then
			warn("[Jelly Harbor] Shop-Knopf: " .. tostring(fehler))
		end
	end)
end

local function plumpsen()
	local jetzt = os.clock()
	if jetzt - letztesPlumpsen < 0.6 then
		return
	end
	letztesPlumpsen = jetzt
	local remote = ragdollAnfrage
	if remote then
		remote:FireServer("Taste")
	end
end

local function bauePlumpsKnopf()
	local gruppe = neu("Frame", {
		Name = "PlumpsKnopf",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(84, 84),
	}, gui)
	plumpsGruppe = gruppe
	local skala = neu("UIScale", { Scale = 1 }, gruppe)
	plumpsSkala = skala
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
	verlauf(flaeche, FARBE.RosaHell, FARBE.Rosa)
	kontur(flaeche, FARBE.Weiss, 3)
	glanz(flaeche, 3)
	schrift(flaeche, {
		Name = "Text",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.54),
		Size = UDim2.fromScale(0.78, 0.34),
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.5,
		Text = "Plumps!",
		ZIndex = 4,
	})
	local knopf = unsichtbarerKnopf(gruppe, "Klick")
	knopfEffekt(knopf, skala, true)
	knopf.Activated:Connect(plumpsen)
end

-- Plumps-Knopf links neben den Roblox-Sprungknopf legen (dessen Lage hängt von der Bildschirmgröße ab:
-- kleiner Bildschirm 70 px bei (1,-95, 1,-90), sonst 120 px bei (1,-170, 1,-210)).
local function ordneKnoepfeAn()
	local gruppe = plumpsGruppe
	if not gruppe then
		return
	end
	local vp = bildschirmGroesse()
	local klein = math.min(vp.X, vp.Y) <= 500
	if klein then
		gruppe.Size = UDim2.fromOffset(62, 62)
		-- Sprungknopf: x von -95 bis -25, Mitte y = -55
		gruppe.Position = UDim2.new(1, -95 - 14 - 31, 1, -55)
	else
		gruppe.Size = UDim2.fromOffset(84, 84)
		-- Sprungknopf: x von -170 bis -50, Mitte y = -150
		gruppe.Position = UDim2.new(1, -170 - 18 - 42, 1, -150)
	end
end

local function baueHilfe()
	hilfeText = schrift(gui, {
		Name = "Steuerung",
		AnchorPoint = Vector2.new(0, 1),
		Size = UDim2.fromOffset(330, 20),
		Position = UDim2.new(0, RAND, 1, -RAND),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.45,
		TextTransparency = 0.1,
		Text = "[R] Plumpsen    [E] Benutzen    [M] Karte",
	})
end

----------------------------------------------------------------------
-- Ziel der Jobs (Kurier, Kisten-Schicht, Beeren-Ernte)
--   * JobZiel (HausNr) und JobZielPos (Vector3) kommen als Spieler-Attribute vom Server.
--   * JobZielName (Text auf der Marke, z. B. "Laderampe") und JobSymbol (Emoji, z. B. "📦") setzen
--     die anderen Jobs. Fehlen sie, zeigt die Marke wie beim Kurier "Haus N" und "📮".
--   * Der Server markiert jeden Briefkasten mit dem Tag "Briefkasten". Beim Zielwechsel schauen wir
--     nur diese Liste durch (etwa 45 Stück) und danach bei GetInstanceAddedSignal (Streaming lädt
--     ihn eventuell erst später).
--   * Die Zielmarke hängt an einem eigenen, unsichtbaren Anker-Teil in der Kamera und funktioniert
--     daher auch, wenn der Briefkasten gar nicht geladen ist.
----------------------------------------------------------------------

local zielNr: number? = nil
local zielPosAttr: Vector3? = nil
local zielName: string? = nil -- JobZielName vom Server
local zielSymbol = "📮" -- JobSymbol vom Server (Standard: Briefkasten des Kuriers)
local markeSymbol: TextLabel? = nil
local pfeilSymbol: TextLabel? = nil
local zielSeit = 0 -- os.clock() beim letzten Zielwechsel (für die Einblend-Animation)
local kasten: BasePart? = nil
local TAG_KASTEN = "Briefkasten" -- setzt CourierJob.luau auf dem Server
local leuchten: Highlight? = nil

local anker: Part? = nil
local marke: BillboardGui? = nil
local markeText: TextLabel? = nil
local markePuls: UIScale? = nil
local markeHalo: Frame? = nil
local markeHaloRand: UIStroke? = nil
local letzteMeter = -1

local pfeilHalter: Frame
local pfeilSkala: UIScale
local pfeilSpitze: Frame
local pfeilText: TextLabel
local pfeilMeter = -1
local insetOben = 0 -- Höhe der Roblox-Leiste oben (für den Randpfeil)

local function zielIstAktiv(): boolean
	return zielNr ~= nil or zielPosAttr ~= nil
end

local function kastenGueltig(): boolean
	local k = kasten
	return k ~= nil and k.Parent ~= nil and k:IsDescendantOf(Workspace)
end

-- Ist das markierte Teil der gesuchte Briefkasten (richtige Hausnummer, noch in der Welt)?
local function alsKasten(d: Instance): BasePart?
	if zielNr == nil or not d:IsA("BasePart") or d:GetAttribute("HausNr") ~= zielNr then
		return nil
	end
	if not d:IsDescendantOf(Workspace) then
		return nil
	end
	return d
end

local function sucheKasten(): BasePart?
	if zielNr == nil then
		return nil
	end
	for _, d in CollectionService:GetTagged(TAG_KASTEN) do
		local k = alsKasten(d)
		if k then
			return k
		end
	end
	return nil
end

-- Später hereingestreamte Briefkästen bemerken
local function beobachteKaesten()
	CollectionService:GetInstanceAddedSignal(TAG_KASTEN):Connect(function(d)
		if zielNr ~= nil and not kastenGueltig() then
			local k = alsKasten(d)
			if k then
				kasten = k
			end
		end
	end)
	if zielNr ~= nil and not kastenGueltig() then
		kasten = sucheKasten()
	end
end

----------------------------------------------------------------------
-- Paket-Prompts anderer Spieler ausblenden
--   Ein verlorenes Paket hat einen Prompt "Paket aufheben" (Tag "PaketPrompt", Attribut Besitzer =
--   UserId). Nur der Besitzer kann ihn benutzen, also schalten wir fremde Prompts auf diesem
--   Bildschirm aus. Das wirkt nur hier, der Server und die anderen Spieler merken nichts davon.
--   Genauso alle anderen Prompts mit dem Tag "BesitzerPrompt" (Kiste aufheben, reife Beeren).
----------------------------------------------------------------------

local TAG_PAKET_PROMPT = "PaketPrompt"
local TAG_BESITZER_PROMPT = "BesitzerPrompt"
local paketPromptVerbindungen: { [Instance]: { RBXScriptConnection } } = {}
-- Prompts, die wir hier ausgeschaltet haben (nur die schalten wir für Gruppenmitglieder wieder ein)
local vonUnsAus: { [Instance]: boolean } = {}

-- Gruppen (Server/Gruppe.luau): Prompts mit dem Attribut GruppeDarf (Mithacken am Baum, Mithauen an der
-- Ader, Kisten aus dem Gelee-Express) darf auch nutzen, wer mit dem Besitzer in einer Gruppe ist. GruppeJob:
-- nur, solange dieser Job bei uns selbst läuft (mithacken nur mit Axt).
local function gruppeDarf(prompt: ProximityPrompt, besitzer: number): boolean
	if prompt:GetAttribute("GruppeDarf") ~= true then
		return false
	end
	local meine = spieler:GetAttribute("GruppeId")
	local andere = Players:GetPlayerByUserId(besitzer)
	if typeof(meine) ~= "number" or not andere or andere:GetAttribute("GruppeId") ~= meine then
		return false
	end
	local job = prompt:GetAttribute("GruppeJob")
	return typeof(job) ~= "string" or job == "" or spieler:GetAttribute("JobArt") == job
end

local function pruefePaketPrompt(prompt: Instance)
	if not prompt:IsA("ProximityPrompt") then
		return
	end
	local besitzer = prompt:GetAttribute("Besitzer")
	-- Ohne Besitzer-Attribut (kommt evtl. noch) erst einmal nichts ändern
	if typeof(besitzer) == "number" and besitzer ~= spieler.UserId and gruppeDarf(prompt, besitzer) then
		-- Gruppenmitglied: Prompt und Teil zeigen (falls wir sie vorher ausgeblendet hatten)
		if vonUnsAus[prompt] then
			vonUnsAus[prompt] = nil
			if not prompt.Enabled then
				prompt.Enabled = true
			end
			local teil = prompt.Parent
			if teil and teil:IsA("BasePart") and teil:GetAttribute("NurFuerBesitzer") == true then
				sicher(teil, "LocalTransparencyModifier", 0)
			end
		end
	elseif typeof(besitzer) == "number" and besitzer ~= spieler.UserId then
		vonUnsAus[prompt] = true
		if prompt.Enabled then
			prompt.Enabled = false
		end
		-- Manche Teile sind nur für ihren Besitzer da (z. B. reife Beeren): hier unsichtbar machen
		local teil = prompt.Parent
		if teil and teil:IsA("BasePart") and teil:GetAttribute("NurFuerBesitzer") == true then
			sicher(teil, "LocalTransparencyModifier", 1)
		end
	end
end

local function neuerPaketPrompt(prompt: Instance)
	if paketPromptVerbindungen[prompt] or not prompt:IsA("ProximityPrompt") then
		return
	end
	paketPromptVerbindungen[prompt] = {
		-- Attribut kann wegen Deferred Events erst nach dem Tag ankommen
		prompt:GetAttributeChangedSignal("Besitzer"):Connect(function()
			pruefePaketPrompt(prompt)
		end),
		-- Schaltet der Server den Prompt wieder ein, hier gleich wieder aus
		prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
			pruefePaketPrompt(prompt)
		end),
	}
	pruefePaketPrompt(prompt)
end

local function paketPromptWeg(prompt: Instance)
	-- Hat der Prompt noch den anderen der beiden Tags, bleibt er beobachtet. Das gilt nur, solange er noch
	-- in der Welt ist: Verlässt er sie (Destroy, Herausstreamen), behält er seine Tags, wird aber aufgeräumt.
	if
		prompt:IsDescendantOf(game)
		and (
			CollectionService:HasTag(prompt, TAG_PAKET_PROMPT) or CollectionService:HasTag(prompt, TAG_BESITZER_PROMPT)
		)
	then
		return
	end
	local liste = paketPromptVerbindungen[prompt]
	if liste then
		for _, v in liste do
			v:Disconnect()
		end
		paketPromptVerbindungen[prompt] = nil
	end
	vonUnsAus[prompt] = nil
end

local function pruefeAllePaketPrompts()
	for prompt in paketPromptVerbindungen do
		pruefePaketPrompt(prompt)
	end
end

-- Gruppe oder eigener Job ändern sich: Prompts der Gruppenmitglieder neu prüfen
local function beobachteGruppe()
	local function spielerDa(p: Player)
		p:GetAttributeChangedSignal("GruppeId"):Connect(pruefeAllePaketPrompts)
	end
	Players.PlayerAdded:Connect(spielerDa)
	for _, p in Players:GetPlayers() do
		spielerDa(p)
	end
	spieler:GetAttributeChangedSignal("JobArt"):Connect(pruefeAllePaketPrompts)
end

local function beobachtePaketPrompts()
	beobachteGruppe()
	-- GetInstanceAddedSignal greift auch, wenn ein Paket erst später hereingestreamt wird
	for _, tag in { TAG_PAKET_PROMPT, TAG_BESITZER_PROMPT } do
		CollectionService:GetInstanceAddedSignal(tag):Connect(neuerPaketPrompt)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(paketPromptWeg)
		for _, prompt in CollectionService:GetTagged(tag) do
			neuerPaketPrompt(prompt)
		end
	end
end

----------------------------------------------------------------------
-- Job-Prompts je nach laufendem Job zeigen
--   An der Theke des Beerenhofs hängen "Beeren pflücken" und "Beeren abgeben" am selben Teil. Roblox
--   zeigt pro Taste nur einen Prompt, darum blenden wir hier den unpassenden aus: Prompts mit dem Tag
--   "JobStatusPrompt" haben das Attribut NurBeiJob (nur zeigen, solange dieser Job läuft) oder
--   NichtBeiJob (nur zeigen, solange er nicht läuft). Der laufende Job steht im Attribut JobArt.
--   Auch das wirkt nur auf diesem Bildschirm, der Server prüft jede Aktion selbst.
----------------------------------------------------------------------

local TAG_JOB_PROMPT = "JobStatusPrompt"
local jobPromptVerbindungen: { [Instance]: { RBXScriptConnection } } = {}

local function pruefeJobPrompt(prompt: Instance)
	if not prompt:IsA("ProximityPrompt") then
		return
	end
	local art = spieler:GetAttribute("JobArt")
	local nurBei = prompt:GetAttribute("NurBeiJob")
	local nichtBei = prompt:GetAttribute("NichtBeiJob")
	local zeigen = true
	if typeof(nurBei) == "string" and nurBei ~= "" then
		zeigen = art == nurBei
	end
	-- NichtBeiJob darf mehrere Jobs mit Komma enthalten, z. B. "Zeitung,Liefer"
	if typeof(nichtBei) == "string" and nichtBei ~= "" and typeof(art) == "string" then
		if table.find(string.split(nichtBei, ","), art) then
			zeigen = false
		end
	end
	if prompt.Enabled ~= zeigen then
		prompt.Enabled = zeigen
	end
end

local function pruefeAlleJobPrompts()
	for prompt in jobPromptVerbindungen do
		pruefeJobPrompt(prompt)
	end
end

local function neuerJobPrompt(prompt: Instance)
	if jobPromptVerbindungen[prompt] or not prompt:IsA("ProximityPrompt") then
		return
	end
	jobPromptVerbindungen[prompt] = {
		-- Attribute können wegen Deferred Events erst nach dem Tag ankommen
		prompt:GetAttributeChangedSignal("NurBeiJob"):Connect(function()
			pruefeJobPrompt(prompt)
		end),
		prompt:GetAttributeChangedSignal("NichtBeiJob"):Connect(function()
			pruefeJobPrompt(prompt)
		end),
	}
	pruefeJobPrompt(prompt)
end

local function jobPromptWeg(prompt: Instance)
	local liste = jobPromptVerbindungen[prompt]
	if liste then
		for _, v in liste do
			v:Disconnect()
		end
		jobPromptVerbindungen[prompt] = nil
	end
end

local function beobachteJobPrompts()
	CollectionService:GetInstanceAddedSignal(TAG_JOB_PROMPT):Connect(neuerJobPrompt)
	CollectionService:GetInstanceRemovedSignal(TAG_JOB_PROMPT):Connect(jobPromptWeg)
	for _, prompt in CollectionService:GetTagged(TAG_JOB_PROMPT) do
		neuerJobPrompt(prompt)
	end
end

local function meterText(studs: number): string
	local m = math.floor(studs * STUD_IN_METER + 0.5)
	if m < 1000 then
		return tostring(m) .. " m"
	end
	return (string.gsub(string.format("%.1f km", m / 1000), "%.", ","))
end

local function zielTitel(): string
	if zielName ~= nil then
		return zielName
	end
	if zielNr ~= nil then
		return "Haus " .. tostring(zielNr)
	end
	return "Ziel"
end

local function baueMarke(teil: Part)
	local bb = neu("BillboardGui", {
		Name = "Zielmarke",
		Adornee = teil,
		AlwaysOnTop = true,
		LightInfluence = 0,
		Size = UDim2.fromOffset(160, 112),
		ClipsDescendants = false,
	})
	sicher(bb, "MaxDistance", math.huge)
	sicher(bb, "ZIndexBehavior", Enum.ZIndexBehavior.Sibling)
	-- Unterkante der Marke sitzt am Anker (die Spitze zeigt nach unten aufs Ziel)
	sicher(bb, "SizeOffset", Vector2.new(0, 0.5))
	sicher(bb, "ResetOnSpawn", false)

	-- Schild mit Hausnummer und Entfernung
	local schild = neu("Frame", {
		Name = "Schild",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(150, 28),
		BackgroundColor3 = FARBE.Weiss,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, bb)
	ecken(schild)
	kontur(schild, FARBE.Pfirsich, 2.5)
	markeText = schrift(schild, {
		Name = "Text",
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -20, 1, -8),
		Text = zielTitel(),
		ZIndex = 3,
	})

	-- Pulsierender Kreis mit Briefkasten-Symbol und Spitze nach unten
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
		BackgroundColor3 = FARBE.Pfirsich,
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
	verlauf(kreis, FARBE.RosaHell, FARBE.Pfirsich)
	kontur(kreis, FARBE.Weiss, 3)
	markeSymbol = schrift(kreis, {
		Name = "Symbol",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.6, 0.6),
		Text = zielSymbol,
		ZIndex = 4,
	})

	bb.Parent = if gui then gui.Parent else spieler:FindFirstChildOfClass("PlayerGui")
	marke = bb
	letzteMeter = -1
end

-- Anker-Teil (lokal, unsichtbar, verankert) in der Kamera; neu bauen, falls die Kamera wechselte
local function sichereAnker(): Part?
	local a = anker
	if not (a and a.Parent ~= nil and a:IsDescendantOf(Workspace)) then
		local kamera = Workspace.CurrentCamera
		if not kamera then
			return nil
		end
		if a then
			a:Destroy()
		end
		a = neu("Part", {
			Name = "JellyZielAnker",
			Anchored = true,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
			Transparency = 1,
			Size = Vector3.new(0.4, 0.4, 0.4),
		})
		a.Parent = kamera
		anker = a
	end
	-- Die Marke selbst liegt im PlayerGui (Adornee = Anker); neu bauen, falls sie verschwand
	local m = marke
	if not m or m.Parent == nil then
		if m then
			m:Destroy()
		end
		baueMarke(a :: Part)
		m = marke
	end
	if m and m.Adornee ~= a then
		m.Adornee = a
	end
	return a
end

local function sichereLeuchten(): Highlight?
	local kamera = Workspace.CurrentCamera
	if not kamera then
		return nil
	end
	local l = leuchten
	if l and l.Parent == kamera then
		return l
	end
	if l then
		l:Destroy()
	end
	l = neu("Highlight", {
		Name = "ZielLeuchten",
		FillColor = rgb(255, 230, 120),
		OutlineColor = FARBE.Weiss,
		FillTransparency = 0.35,
		OutlineTransparency = 0,
		Enabled = false,
	})
	l.Parent = kamera -- nur auf dem eigenen Bildschirm sichtbar
	leuchten = l
	return l
end

local ZIEL_SPRUNG = 3 -- springt JobZielPos weiter als das (Studs), poppt die Marke neu auf

local function aktualisiereZiel()
	local nr = spieler:GetAttribute("JobZiel")
	local pos = spieler:GetAttribute("JobZielPos")
	local name = spieler:GetAttribute("JobZielName")
	local symbol = spieler:GetAttribute("JobSymbol")
	local neueNr: number? = if typeof(nr) == "number" then nr else nil
	local altePos = zielPosAttr
	zielPosAttr = if typeof(pos) == "Vector3" then pos else nil
	-- Neues Ziel an einer anderen Stelle (z. B. nächste Beere, zurück zum Förderband): Einblenden neu
	local neuePos = zielPosAttr
	if neuePos and (altePos == nil or (neuePos - altePos).Magnitude > ZIEL_SPRUNG) then
		zielSeit = os.clock()
		letzteMeter = -1
		pfeilMeter = -1
	end
	-- Text und Symbol der Marke (ohne Angaben wie beim Kurier: "Haus N" bzw. "Ziel" und "📮")
	local neuerName: string? = if typeof(name) == "string" and name ~= "" then name else nil
	if neuerName ~= zielName then
		zielName = neuerName
		letzteMeter = -1
	end
	local neuesSymbol = if typeof(symbol) == "string" and symbol ~= "" then symbol else "📮"
	if neuesSymbol ~= zielSymbol then
		zielSymbol = neuesSymbol
		if markeSymbol then
			markeSymbol.Text = neuesSymbol
		end
		if pfeilSymbol then
			pfeilSymbol.Text = neuesSymbol
		end
	end
	if neueNr ~= zielNr then
		zielNr = neueNr
		kasten = nil
		if neueNr ~= nil then
			kasten = sucheKasten()
			zielSeit = os.clock()
		end
		letzteMeter = -1
		pfeilMeter = -1
	end
end

-- Randpfeil: runde Blase mit Entfernung und einer Spitze, die zum Ziel zeigt
local function bauePfeil()
	local halter = neu("Frame", {
		Name = "Zielpfeil",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(58, 58),
		BackgroundTransparency = 1,
		Visible = false,
	}, pfeilGui)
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
	pfeilSpitze = neu("Frame", {
		Name = "Spitze",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(24, 24),
		Rotation = 45,
		BackgroundColor3 = FARBE.Pfirsich,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, halter)
	ecken(pfeilSpitze, 5)
	kontur(pfeilSpitze, FARBE.Weiss, 2.5)
	local kreis = neu("Frame", {
		Name = "Kreis",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, halter)
	ecken(kreis)
	verlauf(kreis, FARBE.RosaHell, FARBE.Pfirsich)
	kontur(kreis, FARBE.Weiss, 3)
	pfeilSymbol = schrift(kreis, {
		Name = "Symbol",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 7),
		Size = UDim2.fromOffset(24, 22),
		Text = zielSymbol,
		ZIndex = 4,
	})
	pfeilText = schrift(kreis, {
		Name = "Entfernung",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -7),
		Size = UDim2.fromOffset(46, 15),
		Text = "",
		ZIndex = 4,
	})
end

local function easeOutBack(k: number): number
	local c1 = 1.70158
	local c3 = c1 + 1
	return 1 + c3 * (k - 1) ^ 3 + c1 * (k - 1) ^ 2
end

local function verbergeZiel()
	if marke then
		marke.Enabled = false
	end
	if leuchten then
		leuchten.Enabled = false
		leuchten.Adornee = nil
	end
	if pfeilHalter then
		pfeilHalter.Visible = false
	end
end

-- Wo bin ich? (Figur, sonst Kamera)
local function eigenePosition(): Vector3?
	local character = spieler.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	if wurzel and wurzel:IsA("BasePart") then
		return wurzel.Position
	end
	local kamera = Workspace.CurrentCamera
	return kamera and kamera.Focus.Position
end

local function zielSchritt(jetzt: number)
	if inLobby then
		return -- in der Lobby gibt es kein Ziel (Hud.setzeLobby hat alles versteckt)
	end
	if not zielIstAktiv() then
		verbergeZiel()
		return
	end
	-- Briefkasten wurde weggestreamt: vergessen (GetInstanceAddedSignal findet ihn wieder)
	if kasten and not kastenGueltig() then
		kasten = nil
	end
	local k = kasten
	local ziel: Vector3? = if k then k.Position else zielPosAttr
	local ich = eigenePosition()
	local kamera = Workspace.CurrentCamera
	if not ziel or not ich or not kamera then
		verbergeZiel()
		return
	end
	local abstand = (ziel - ich).Magnitude

	-- Highlight am Briefkasten, wenn geladen und nah
	local l = sichereLeuchten()
	if l then
		if k and abstand <= ZIEL_NAH then
			if l.Adornee ~= k then
				l.Adornee = k
			end
			l.Enabled = true
			l.FillTransparency = 0.38 + 0.14 * math.sin(jetzt * 3.2)
		elseif l.Enabled then
			l.Enabled = false
			l.Adornee = nil
		end
	end

	-- Einblenden nach einem Zielwechsel, danach sanftes Pulsieren
	local einblend = 1
	local seit = jetzt - zielSeit
	if seit < 0.6 then
		einblend = math.max(0.05, easeOutBack(seit / 0.6))
	end
	local puls = 1 + 0.05 * math.sin(jetzt * 3.2)
	local meter = math.floor(abstand * STUD_IN_METER + 0.5)

	-- Zielmarke im Raum
	local a = sichereAnker()
	local m = marke
	if a and m then
		local ankerPos = ziel + Vector3.new(0, if k then k.Size.Y / 2 + 1 else 3, 0)
		if (a.Position - ankerPos).Magnitude > 0.05 then
			a.CFrame = CFrame.new(ankerPos)
		end
		local zeigen = abstand > ZIEL_HIER
		if m.Enabled ~= zeigen then
			m.Enabled = zeigen
		end
		if markePuls then
			markePuls.Scale = puls * einblend
		end
		local halo, haloRand = markeHalo, markeHaloRand
		if halo and haloRand then
			local phase = (jetzt % 1.8) / 1.8
			local d = math.floor(56 * (1 + 0.75 * phase))
			halo.Size = UDim2.fromOffset(d, d)
			haloRand.Transparency = 0.25 + 0.75 * phase
		end
		if meter ~= letzteMeter and markeText then
			letzteMeter = meter
			markeText.Text = zielTitel() .. "  ·  " .. meterText(abstand)
		end
	end

	-- Randpfeil, wenn das Ziel nicht im Bild ist
	local vp = kamera.ViewportSize
	local bildschirm, _imBild = kamera:WorldToViewportPoint(ziel)
	local rand = 64 * skalaWert
	-- oben mehr Abstand: dort liegen Perlen, Job-Hinweis, Booster und Shop-Knopf
	local randOben = insetOben + 30 + 112 * skalaWert
	local sichtbar = bildschirm.Z > 0
		and bildschirm.X >= rand
		and bildschirm.X <= vp.X - rand
		and bildschirm.Y >= randOben
		and bildschirm.Y <= vp.Y - rand
	if sichtbar then
		pfeilHalter.Visible = false
		return
	end
	-- Richtung in Kamera-Koordinaten: x nach rechts, y nach oben, z nach hinten
	local lokal = kamera.CFrame:PointToObjectSpace(ziel)
	local dx, dy = lokal.X, -lokal.Y
	if lokal.Z > 0 and math.abs(dx) + math.abs(dy) < 0.001 then
		dy = 1 -- genau hinter uns: nach unten zeigen
	end
	local laenge = math.sqrt(dx * dx + dy * dy)
	if laenge < 0.0001 then
		pfeilHalter.Visible = false
		return
	end
	local ux, uy = dx / laenge, dy / laenge
	-- Der Pfeil läuft im selben Rahmen wie die Sichtbarkeitsprüfung oben (also unter den oberen Leisten)
	local oben, unten = randOben, math.max(randOben, vp.Y - rand)
	local cx, cy = vp.X / 2, (oben + unten) / 2
	local halbB = math.max(10, vp.X / 2 - rand)
	local halbH = math.max(10, (unten - oben) / 2)
	local t = math.min(
		if math.abs(ux) > 0.0001 then halbB / math.abs(ux) else math.huge,
		if math.abs(uy) > 0.0001 then halbH / math.abs(uy) else math.huge
	)
	local x, y = cx + ux * t, cy + uy * t
	-- Nicht auf Minikarte oder Touch-Knöpfe legen, sondern am Rand daneben
	-- (PC: Karte unten links; Touch: Karte oben links unter den Perlen, Knöpfe unten rechts)
	local amUnterrand = y >= unten - 1
	local amOberrand = y <= oben + 1
	if istTouchGeraet() then
		local kOben, kUnten = 100 + insetOben, 350 + insetOben
		if x < 260 and y > kOben and y < kUnten then
			if amOberrand then
				x = 290
			else
				y = kUnten
			end
		end
		-- Sprung- und Plumps-Knopf (Maße wie in ordneKnoepfeAn)
		local klein = math.min(vp.X, vp.Y) <= 500
		local knopfB, knopfH = if klein then 200 else 290, if klein then 110 else 240
		if x > vp.X - knopfB and y > vp.Y - knopfH then
			if amUnterrand then
				x = vp.X - knopfB - 20
			else
				y = vp.Y - knopfH - 20
			end
		end
	elseif x < 380 and y > vp.Y - 300 then
		-- unten links liegen Minikarte und Steuerungshilfe
		if amUnterrand then
			x = 400
		else
			y = vp.Y - 300
		end
	end
	-- Das Ausweichen darf den Pfeil nie aus dem Bild schieben (kleine Handys: Karte reicht fast bis unten)
	x = math.clamp(x, rand, math.max(rand, vp.X - rand))
	y = math.clamp(y, oben, unten)
	pfeilHalter.Position = UDim2.fromOffset(x, y)
	pfeilHalter.Visible = true
	pfeilSkala.Scale = skalaWert * puls * einblend
	pfeilSpitze.Position = UDim2.new(0.5, ux * 27, 0.5, uy * 27)
	pfeilSpitze.Rotation = math.deg(math.atan2(uy, ux)) + 45
	if meter ~= pfeilMeter then
		pfeilMeter = meter
		pfeilText.Text = meterText(abstand)
	end
end

----------------------------------------------------------------------
-- Skalierung und Start
----------------------------------------------------------------------

-- Auf kleinen Bildschirmen alles etwas kleiner (nie größer als 1)
local function skaliere()
	local vp = bildschirmGroesse()
	skalaWert = math.clamp(math.min(vp.X / 1100, vp.Y / 640), 0.6, 1)
	for _, s in skalen do
		s.Scale = skalaWert
	end
	if turboGruppe then
		turboGruppe.Position = UDim2.new(1, -RAND, 0, RAND + math.floor((52 + 8) * skalaWert + 0.5))
	end
	local ok, obenLinks = pcall(function()
		return (GuiService:GetGuiInset())
	end)
	insetOben = if ok and typeof(obenLinks) == "Vector2" then obenLinks.Y else 0
	ordneObenAn()
	ordneKnoepfeAn()
end

local kameraVerbindung: RBXScriptConnection? = nil
local function beobachteKamera()
	if kameraVerbindung then
		kameraVerbindung:Disconnect()
		kameraVerbindung = nil
	end
	local kamera = Workspace.CurrentCamera
	if kamera then
		kameraVerbindung = kamera:GetPropertyChangedSignal("ViewportSize"):Connect(skaliere)
	end
	skaliere()
end

-- Fehler im Frame-Takt nur einmal melden statt in jedem Frame
local gemeldet: { [string]: boolean } = {}
local function geschuetzt(name: string, f: (...any) -> (), ...: any)
	local ok, fehler = pcall(f, ...)
	if not ok and not gemeldet[name] then
		gemeldet[name] = true
		warn("[Jelly Harbor] Hud (" .. name .. "): " .. tostring(fehler))
	end
end

local function neueScreenGui(name: string, reihenfolge: number, ohneRand: boolean, parent: Instance): ScreenGui
	local g = neu("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = ohneRand,
		DisplayOrder = reihenfolge,
	})
	sicher(g, "ZIndexBehavior", Enum.ZIndexBehavior.Sibling)
	g.Parent = parent
	return g
end

-- Lobby-Zustand auf die Anzeige anwenden (siehe Hud.setzeLobby)
local HILFE_SPIEL = "[R] Plumpsen    [E] Benutzen    [M] Karte"
local HILFE_LOBBY = "[R] Plumpsen"
local function wendeLobbyAn()
	if not gestartet then
		return -- Hud.start ruft das später selbst auf
	end
	if shopGruppe then
		shopGruppe.Visible = not inLobby
	end
	if turboGruppe then
		aktualisiereTurbo()
	end
	if hilfeText then
		hilfeText.Text = if inLobby then HILFE_LOBBY else HILFE_SPIEL
	end
	if inLobby then
		verbergeZiel() -- Zielmarke, Leuchten am Briefkasten und Randpfeil weg
		if shopIstOffen() then
			pcall(ShopUi.schliessen)
		end
	end
end

-- In der Lobby (Wackelkai) gibt es keinen Shop und kein Kurier-Ziel: Shop-Knopf und Zielpfeil
-- verschwinden, die Steuerungshilfe zeigt nur "[R] Plumpsen". Mit false kommt alles zurück.
-- Darf vor und nach Hud.start() aufgerufen werden.
function Hud.setzeLobby(lobby: boolean)
	inLobby = lobby == true
	geschuetzt("Lobby", wendeLobbyAn)
end

function Hud.start()
	if gestartet then
		return
	end
	local playerGui = spieler:WaitForChild("PlayerGui")
	gui = neueScreenGui("JellyHud", 1, false, playerGui)
	pfeilGui = neueScreenGui("JellyZielpfeil", 0, true, playerGui)
	meldungGui = neueScreenGui("JellyMeldung", 30, false, playerGui)

	bauePerlen()
	baueHinweis()
	baueBooster()
	baueShopKnopf()
	baueTurbo()
	baueMeldung()
	bauePfeil()
	if istTouchGeraet() then
		bauePlumpsKnopf()
	else
		baueHilfe()
	end
	gestartet = true

	-- Remote für den Plumps-Knopf (nicht blockieren, falls es noch fehlt)
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
		local r = remotes and remotes:WaitForChild("RagdollAnfrage", 30)
		if r and r:IsA("RemoteEvent") then
			ragdollAnfrage = r
		end
	end)

	-- Briefkästen und Paket-Prompts über ihre Tags beobachten (auch beim Hereinstreamen)
	beobachteKaesten()
	beobachtePaketPrompts()
	beobachteJobPrompts()

	aktualisierePerlen()
	aktualisiereHinweis()
	aktualisiereZiel()
	aktualisiereTurbo()
	spieler:GetAttributeChangedSignal("Perlen"):Connect(function()
		geschuetzt("Perlen", aktualisierePerlen)
	end)
	spieler:GetAttributeChangedSignal("JobHinweis"):Connect(function()
		geschuetzt("Hinweis", aktualisiereHinweis)
	end)
	spieler:GetAttributeChangedSignal("JobZiel"):Connect(function()
		geschuetzt("Ziel", aktualisiereZiel)
	end)
	spieler:GetAttributeChangedSignal("JobZielPos"):Connect(function()
		geschuetzt("Ziel", aktualisiereZiel)
	end)
	spieler:GetAttributeChangedSignal("JobZielName"):Connect(function()
		geschuetzt("Ziel", aktualisiereZiel)
	end)
	spieler:GetAttributeChangedSignal("JobSymbol"):Connect(function()
		geschuetzt("Ziel", aktualisiereZiel)
	end)
	spieler:GetAttributeChangedSignal("JobEnde"):Connect(function()
		geschuetzt("Hinweis", ordneObenAn)
	end)
	spieler:GetAttributeChangedSignal("JobArt"):Connect(function()
		geschuetzt("JobPrompts", pruefeAlleJobPrompts)
	end)
	spieler:GetAttributeChangedSignal("TurboPass"):Connect(function()
		geschuetzt("Turbo", aktualisiereTurbo)
	end)
	spieler:GetAttributeChangedSignal("BoosterBis"):Connect(function()
		geschuetzt("Booster", aktualisiereBooster)
	end)

	beobachteKamera()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(beobachteKamera)
	geschuetzt("Lobby", wendeLobbyAn) -- falls Hud.setzeLobby schon vor dem Start kam

	local naechsterBooster = 0
	RunService.RenderStepped:Connect(function(dt)
		local jetzt = os.clock()
		geschuetzt("Perlen", perlenSchritt, dt)
		geschuetzt("Ziel", zielSchritt, jetzt)
		if jetzt >= naechsterBooster then
			naechsterBooster = jetzt + 0.25
			geschuetzt("Booster", aktualisiereBooster)
			geschuetzt("Meldung", meldungPlatz)
		end
	end)
end

return Hud
