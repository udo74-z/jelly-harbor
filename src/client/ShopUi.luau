-- Shop-Fenster "Wabbel-Werkstatt": Fähigkeiten mit Perlen oder Robux verbessern, Speed-Booster
-- und Game Pass "Turbo-Glibb". Öffnet über das Remote ShopOeffnen (Ladentheke) oder den Shop-Knopf
-- der Anzeige. Schließt mit X, Escape oder der B-Taste am Controller.
-- Außerhalb der Lobby hat das Fenster Reiter: "Fähigkeiten" und "Kleider" (KleiderschrankUi.luau
-- meldet sich mit ShopUi.bereichAnmelden an, Taste K öffnet den Shop direkt bei den Kleidern).
--
-- Es wird nie etwas gekauft, ohne dass ein Knopf gedrückt wurde: Der Client schickt nur
-- `ShopAktion`, der Server prüft alles und öffnet ggf. den Roblox-Kaufdialog.

local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local ShopUi = {}

local spieler = Players.LocalPlayer

-- X im Schließen-Knopf (SchliessenX.luau). Fehlt das Modul, steht ein einfaches "X" darin.
local function zeichneX(knopf: any, optionen: { [string]: any }?)
	local ok = pcall(function()
		local modul = script.Parent:FindFirstChild("SchliessenX")
		assert(modul and modul:IsA("ModuleScript"))
		require(modul).zeichne(knopf, optionen)
	end)
	if not ok then
		knopf.Text = "X"
	end
end

-- Klänge (Klaenge.luau): Fehlt das Modul oder geht dort etwas schief, bleibt der Shop einfach still.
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
local function klang(name: string)
	local k = Klaenge
	if k and typeof(k.spiele) == "function" then
		pcall(k.spiele, name)
	end
end

----------------------------------------------------------------------
-- Farben und Maße
----------------------------------------------------------------------

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local FARBE = {
	Tinte = rgb(62, 70, 118),
	TinteHell = rgb(120, 124, 170),
	Creme = rgb(255, 251, 243),
	CremeUnten = rgb(242, 234, 255),
	Weiss = rgb(255, 255, 255),
	Rosa = rgb(255, 160, 190),
	RosaHell = rgb(255, 214, 228),
	Lavendel = rgb(184, 164, 255),
	LavendelHell = rgb(228, 218, 255),
	Mint = rgb(120, 214, 178),
	MintHell = rgb(204, 244, 226),
	MintDunkel = rgb(70, 170, 136),
	Gelb = rgb(255, 214, 110),
	GelbHell = rgb(255, 244, 200),
	Blau = rgb(130, 180, 255),
	BlauHell = rgb(208, 228, 255),
	Grau = rgb(214, 214, 226),
	GrauDunkel = rgb(150, 150, 170),
	Robux = rgb(98, 200, 120),
	RobuxHell = rgb(196, 242, 196),
}

-- Farbe und Symbol je Fähigkeit (unbekannte Fähigkeiten bekommen der Reihe nach eine Farbe)
local STIL = {
	Tempo = { farbe = FARBE.Mint, hell = FARBE.MintHell, symbol = "💨" },
	Sprung = { farbe = FARBE.Lavendel, hell = FARBE.LavendelHell, symbol = "🦘" },
	Gummi = { farbe = FARBE.Rosa, hell = FARBE.RosaHell, symbol = "🍮" },
}
local ERSATZ_STILE = {
	{ farbe = FARBE.Blau, hell = FARBE.BlauHell, symbol = "⭐" },
	{ farbe = FARBE.Gelb, hell = FARBE.GelbHell, symbol = "⭐" },
}

local SCHRIFT = Enum.Font.FredokaOne
local SCHRIFT_KLEIN = Enum.Font.GothamBold

local FENSTER_B, FENSTER_H = 780, 524
local KOPF_H = 84
local INNEN = 24 -- Innenabstand
local LUECKE = 16 -- Abstand zwischen Karten
local KARTE_H = 244
local UNTEN_H = 140

----------------------------------------------------------------------
-- Hilfsfunktionen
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

local function verlauf(gui: GuiObject, oben: Color3, unten: Color3, drehung: number?): UIGradient
	return neu("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, oben),
			ColorSequenceKeypoint.new(1, unten),
		}),
		Rotation = drehung or 90,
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

-- Größte Schriftgröße bei TextScaled begrenzen (sonst wirken kurze Texte riesig).
-- Nur eine Begrenzung pro Text: eine vorhandene wird angepasst statt eine zweite anzulegen.
local function maxSchrift(l: TextLabel | TextButton, groesse: number)
	local vorhanden = l:FindFirstChildOfClass("UITextSizeConstraint")
	if vorhanden then
		vorhanden.MaxTextSize = groesse
		return
	end
	neu("UITextSizeConstraint", { MaxTextSize = groesse, MinTextSize = 8 }, l)
end

local function tween(
	objekt: Instance,
	dauer: number,
	ziel: { [string]: any },
	stil: Enum.EasingStyle?,
	richtung: Enum.EasingDirection?
): Tween
	local t = TweenService:Create(
		objekt,
		TweenInfo.new(dauer, stil or Enum.EasingStyle.Quad, richtung or Enum.EasingDirection.Out),
		ziel
	)
	t:Play()
	return t
end

-- 8.4 -> "8,4", 20 -> "20"
local function zahlText(n: number): string
	if math.abs(n - math.floor(n + 0.5)) < 0.001 then
		return tostring(math.floor(n + 0.5))
	end
	return (string.gsub(string.format("%.1f", n), "%.", ","))
end

local function tausender(n: number): string
	local s = tostring(math.floor(math.abs(n) + 0.5))
	local teile = {}
	local erste = #s % 3
	if erste > 0 then
		table.insert(teile, string.sub(s, 1, erste))
	end
	for i = erste + 1, #s, 3 do
		table.insert(teile, string.sub(s, i, i + 2))
	end
	return (if n < 0 then "-" else "") .. table.concat(teile, ".")
end

local function minutenText(sekunden: number): string
	sekunden = math.max(0, math.floor(sekunden))
	return string.format("%d:%02d", sekunden // 60, sekunden % 60)
end

----------------------------------------------------------------------
-- Daten aus Config und Attributen (Config defensiv lesen: Felder können fehlen)
----------------------------------------------------------------------

type Faehigkeit = {
	id: string,
	name: string,
	beschreibung: string,
	maxStufe: number,
	proStufe: number,
}

local STANDARD_FAEHIGKEITEN: { Faehigkeit } = {
	{ id = "Tempo", name = "Tempo", beschreibung = "Schneller laufen", maxStufe = 5, proStufe = 2 },
	{ id = "Sprung", name = "Sprungkraft", beschreibung = "Höher springen", maxStufe = 5, proStufe = 1.2 },
	{
		id = "Gummi",
		name = "Gummi-Körper",
		beschreibung = "Seltener umplumpsen, Pakete bleiben öfter im Bauch",
		maxStufe = 5,
		proStufe = 15,
	},
}
local STANDARD_PREISE = { 100, 250, 500, 900, 1500 }

local function tabelle(wert: any): { [any]: any }?
	return if typeof(wert) == "table" then wert else nil
end

local function zahl(wert: any, ersatz: number): number
	return if typeof(wert) == "number" then wert else ersatz
end

-- Liste der Fähigkeiten, höchstens 3 Karten (mehr passt nicht ins Fenster)
local function faehigkeiten(): { Faehigkeit }
	local liste = tabelle(Config.Faehigkeiten)
	local ergebnis: { Faehigkeit } = {}
	if liste then
		for _, f in liste do
			if typeof(f) == "table" and typeof(f.id) == "string" then
				table.insert(ergebnis, {
					id = f.id,
					name = if typeof(f.name) == "string" then f.name else f.id,
					beschreibung = if typeof(f.beschreibung) == "string" then f.beschreibung else "",
					maxStufe = math.max(1, math.floor(zahl(f.maxStufe, 5))),
					proStufe = zahl(f.proStufe, 1),
				})
			end
			if #ergebnis >= 3 then
				break
			end
		end
	end
	if #ergebnis == 0 then
		return STANDARD_FAEHIGKEITEN
	end
	return ergebnis
end

local function upgradePreis(stufe: number): number?
	local preise = tabelle(Config.UpgradePreise) or STANDARD_PREISE
	local p = preise[stufe]
	return if typeof(p) == "number" then p else nil
end

local function robuxWert(name: string, ersatz: number): number
	local r = tabelle(Config.Robux)
	return if r then zahl(r[name], ersatz) else ersatz
end

local function upgradeProduktId(id: string): number
	local r = tabelle(Config.Robux)
	local ids = r and tabelle(r.UpgradeProduktIds)
	return if ids then zahl(ids[id], 0) else 0
end

local function perlen(): number
	return zahl(spieler:GetAttribute("Perlen"), 0)
end

local function stufe(id: string): number
	return math.max(0, math.floor(zahl(spieler:GetAttribute("Stufe_" .. id), 0)))
end

local function hatTurbo(): boolean
	return spieler:GetAttribute("TurboPass") == true
end

local function boosterRest(): number
	local bis = spieler:GetAttribute("BoosterBis")
	if typeof(bis) ~= "number" then
		return 0
	end
	return math.max(0, bis - Workspace:GetServerTimeNow())
end

-- Wirkung einer Stufe als kurzer Text (ohne Turbo/Booster, die zählen extra)
local function wirkung(f: Faehigkeit, s: number): string
	if f.id == "Tempo" then
		local basis = zahl(tabelle(Config.Basis) and Config.Basis.Tempo, 16)
		return zahlText(basis + f.proStufe * s)
	elseif f.id == "Sprung" then
		local basis = zahl(tabelle(Config.Basis) and Config.Basis.Sprung, 7.2)
		return zahlText(basis + f.proStufe * s)
	elseif f.id == "Gummi" then
		local chance = zahl(Config.GummiHalteChance, 0.15)
		return zahlText(math.min(100, chance * s * 100)) .. " %"
	end
	return "Stufe " .. tostring(s)
end

local function wirkungName(f: Faehigkeit): string
	if f.id == "Tempo" then
		return "Lauftempo"
	elseif f.id == "Sprung" then
		return "Sprunghöhe"
	elseif f.id == "Gummi" then
		return "Paket bleibt drin"
	end
	return f.name
end

----------------------------------------------------------------------
-- Robux-Preise (einmal über MarketplaceService:GetProductInfo holen, dann merken)
----------------------------------------------------------------------

local istStudio = false
do
	local ok, wert = pcall(function()
		return RunService:IsStudio()
	end)
	istStudio = ok and wert == true
end

local preise: { [string]: string } = {} -- Schlüssel -> "R$ 49"
local preisLaeuft: { [string]: boolean } = {}
local preisGewarnt: { [string]: boolean } = {}

-- Wird unten bei "Aktualisieren" festgelegt
local aktualisiere: () -> () = function() end

-- Text und Kaufbarkeit eines Robux-Knopfs
local function robuxAnzeige(schluessel: string, produktId: number): (string, boolean)
	if produktId == 0 then
		if istStudio then
			return "Test", true
		end
		return "bald", false
	end
	local p = preise[schluessel]
	if p then
		return p, p ~= "nicht im Verkauf" -- nicht kaufbare Artikel gar nicht erst anbieten
	end
	return "Robux", true
end

local function holePreis(schluessel: string, produktId: number, infoTyp: Enum.InfoType)
	if produktId == 0 or preise[schluessel] or preisLaeuft[schluessel] then
		return
	end
	preisLaeuft[schluessel] = true
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(produktId, infoTyp)
		end)
		preisLaeuft[schluessel] = nil
		if ok and typeof(info) == "table" then
			local preis = info.PriceInRobux
			if typeof(preis) == "number" then
				preise[schluessel] = "R$ " .. tausender(preis)
			elseif info.IsForSale == false then
				preise[schluessel] = "nicht im Verkauf"
			end
			aktualisiere()
		elseif not ok and not preisGewarnt[schluessel] then
			-- Beim nächsten Öffnen wird es erneut versucht; die Warnung kommt aber nur einmal
			preisGewarnt[schluessel] = true
			warn("[Jelly Harbor] Preis für " .. schluessel .. " nicht geladen: " .. tostring(info))
		end
	end)
end

local function holeAllePreise()
	for _, f in faehigkeiten() do
		holePreis("Upgrade_" .. f.id, upgradeProduktId(f.id), Enum.InfoType.Product)
	end
	holePreis("Booster", robuxWert("BoosterProduktId", 0), Enum.InfoType.Product)
	holePreis("Turbo", robuxWert("TurboPassId", 0), Enum.InfoType.GamePass)
end

----------------------------------------------------------------------
-- Knöpfe
----------------------------------------------------------------------

type Knopf = {
	halter: Frame,
	knopf: TextButton,
	verlauf: UIGradient,
	skala: UIScale,
	aktiv: boolean,
	text: string,
	farbe: Color3?,
}

local shopAktion: RemoteEvent? = nil
local letzteAktion = 0

local function sendeAktion(aktion: { [string]: any })
	local jetzt = os.clock()
	if jetzt - letzteAktion < 0.4 then
		return
	end
	letzteAktion = jetzt
	local remote = shopAktion
	if not remote then
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local r = remotes and remotes:FindFirstChild("ShopAktion")
		if r and r:IsA("RemoteEvent") then
			remote = r
			shopAktion = r
		end
	end
	if remote then
		remote:FireServer(aktion)
	else
		warn("[Jelly Harbor] ShopAktion fehlt noch")
	end
end

local function baueKnopf(
	parent: Instance,
	name: string,
	position: UDim2,
	groesse: UDim2,
	farbe: Color3,
	beiKlick: () -> ()
): Knopf
	local halter = neu("Frame", {
		Name = name,
		BackgroundTransparency = 1,
		Position = position,
		Size = groesse,
		ZIndex = 4,
	}, parent)
	local skala = neu("UIScale", { Scale = 1 }, halter)
	local schatten = neu("Frame", {
		Name = "Schatten",
		BackgroundColor3 = FARBE.Tinte,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 3),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 4,
	}, halter)
	ecken(schatten, 12)
	local knopf = neu("TextButton", {
		Name = "Knopf",
		AutoButtonColor = false,
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Font = SCHRIFT,
		Text = "",
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.6,
		TextScaled = true,
		ZIndex = 5,
	}, halter)
	ecken(knopf, 12)
	kontur(knopf, FARBE.Weiss, 2)
	maxSchrift(knopf, 20)
	neu("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
	}, knopf)
	local grad = verlauf(knopf, farbe:Lerp(FARBE.Weiss, 0.35), farbe)

	local k: Knopf = {
		halter = halter,
		knopf = knopf,
		verlauf = grad,
		skala = skala,
		aktiv = true,
		text = "",
		farbe = farbe,
	}
	knopf.MouseEnter:Connect(function()
		if k.aktiv then
			tween(skala, 0.12, { Scale = 1.05 })
		end
	end)
	knopf.MouseLeave:Connect(function()
		tween(skala, 0.12, { Scale = 1 })
	end)
	knopf.MouseButton1Down:Connect(function()
		if k.aktiv then
			tween(skala, 0.07, { Scale = 0.93 })
		end
	end)
	knopf.MouseButton1Up:Connect(function()
		tween(skala, 0.25, { Scale = 1 }, Enum.EasingStyle.Back)
	end)
	knopf.Activated:Connect(function()
		if k.aktiv then
			beiKlick()
		else
			-- kleines "Nein"-Wackeln
			skala.Scale = 0.96
			tween(skala, 0.3, { Scale = 1 }, Enum.EasingStyle.Elastic)
		end
	end)
	return k
end

-- Text und Zustand setzen; Farben nur neu schreiben, wenn sich etwas ändert
local function setzeKnopf(k: Knopf, text: string, aktiv: boolean, farbe: Color3)
	if k.text ~= text then
		k.text = text
		k.knopf.Text = text
	end
	local zielFarbe = if aktiv then farbe else FARBE.Grau
	if k.aktiv ~= aktiv or k.farbe ~= zielFarbe then
		k.aktiv = aktiv
		k.farbe = zielFarbe
		k.verlauf.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, zielFarbe:Lerp(FARBE.Weiss, 0.35)),
			ColorSequenceKeypoint.new(1, zielFarbe),
		})
		k.knopf.TextColor3 = if aktiv then FARBE.Weiss else FARBE.GrauDunkel
		k.knopf.TextStrokeTransparency = if aktiv then 0.6 else 1
	end
end

----------------------------------------------------------------------
-- Fenster (Rahmen, Kopfzeile, Perlen, X-Knopf)
----------------------------------------------------------------------

local gui: ScreenGui? = nil
local dimmer: Frame
local halter: Frame
local fensterSkala: UIScale
local flaeche: Frame
local perlenText: TextLabel
local schliessKnopf: TextButton

local offen = false

-- Weitere Bereiche im Shop (z. B. "Kleider" aus KleiderschrankUi.luau): Reiter unter der Kopfzeile.
-- baue(rahmen) füllt den Bereich einmal, gezeigt(an) meldet, wann er sichtbar wird.
type Bereich = { id: string, titel: string, baue: (Frame) -> (), gezeigt: (boolean) -> () }
local bereiche: { Bereich } = {}
local FAEHIGKEITEN = "Faehigkeiten"
local aktiverBereich = FAEHIGKEITEN
local bereichRahmen: { [string]: Frame } = {}
local shopKartenTeile: { GuiObject } = {} -- die Fähigkeiten-Karten (im Bereich "Fähigkeiten")
local reiterKnoepfe: { [string]: TextButton } = {}
local REITER_H = 44
local gebautMitBereichen = 0
local function reiterHoehe(): number
	return if #bereiche > 0 then REITER_H else 0
end
local passend = 1 -- Skalierung, damit das Fenster auf den Bildschirm passt
local animWert = 0.85 -- 0.85 (zu) .. 1 (offen), wird getweent
local animObjekt: NumberValue? = nil

local function setzeSkala()
	if fensterSkala then
		fensterSkala.Scale = passend * animWert
	end
end

local mitteY = 0 -- Fenstermitte unter die Roblox-Leiste oben schieben

local function fensterPosition(extra: number): UDim2
	return UDim2.new(0.5, 0, 0.5, mitteY + extra)
end

local function berechnePassend()
	local kamera = Workspace.CurrentCamera
	local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
	local ok, obenLinks = pcall(function()
		return (GuiService:GetGuiInset())
	end)
	local inset = if ok and typeof(obenLinks) == "Vector2" then obenLinks.Y else 36
	mitteY = math.floor(inset / 2)
	passend = math.clamp(math.min((vp.X - 24) / FENSTER_B, (vp.Y - inset - 20) / FENSTER_H, 1), 0.35, 1)
	setzeSkala()
	if halter and not offen then
		halter.Position = fensterPosition(0)
	end
end

local function baueFenster(parent: Instance)
	if #bereiche > 0 then
		-- Platz für die Reiter und die breiteren Bereiche (Kleider: Liste, Vorschau, Karten)
		FENSTER_B, FENSTER_H = 920, 524 + REITER_H
	end
	local g = neu("ScreenGui", {
		Name = "JellyShop",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 20,
		Enabled = false,
	})
	sicher(g, "ZIndexBehavior", Enum.ZIndexBehavior.Sibling)
	gui = g

	dimmer = neu("Frame", {
		Name = "Abdunkeln",
		BackgroundColor3 = FARBE.Tinte,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
	}, g)

	halter = neu("Frame", {
		Name = "Fenster",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(FENSTER_B, FENSTER_H),
		ZIndex = 2,
	}, g)
	-- Klicks auf freie Stellen im Fenster nicht in die Welt durchlassen
	sicher(halter, "Active", true)
	fensterSkala = neu("UIScale", { Scale = 1 }, halter)

	local schatten = neu("Frame", {
		Name = "Schatten",
		BackgroundColor3 = FARBE.Tinte,
		BackgroundTransparency = 0.7,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 10),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
	}, halter)
	ecken(schatten, 30)

	flaeche = neu("Frame", {
		Name = "Flaeche",
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, halter)
	ecken(flaeche, 30)
	verlauf(flaeche, FARBE.Creme, FARBE.CremeUnten)
	kontur(flaeche, FARBE.Weiss, 4)

	-- Kopfzeile: oben rund, unten gerade (zweites Stück deckt die unteren Ecken ab)
	for i, teil in
		{
			{ UDim2.fromScale(0, 0), UDim2.new(1, 0, 0, KOPF_H) },
			{ UDim2.fromOffset(0, KOPF_H - 30), UDim2.new(1, 0, 0, 30) },
		}
	do
		local kopf = neu("Frame", {
			Name = if i == 1 then "Kopf" else "KopfUnten",
			BackgroundColor3 = FARBE.Weiss,
			BorderSizePixel = 0,
			Position = teil[1],
			Size = teil[2],
			ZIndex = 3,
		}, flaeche)
		if i == 1 then
			ecken(kopf, 30)
		end
		verlauf(kopf, rgb(196, 178, 255), rgb(255, 178, 206), 0)
	end
	-- Gelee-Bläschen als Deko in der Kopfzeile
	for _, b in { { 0.47, 18, 22 }, { 0.52, 50, 12 }, { 0.58, 22, 16 }, { 0.63, 56, 9 } } do
		local blase = neu("Frame", {
			Name = "Blase",
			BackgroundColor3 = FARBE.Weiss,
			BackgroundTransparency = 0.6,
			BorderSizePixel = 0,
			Position = UDim2.new(b[1], 0, 0, b[2]),
			Size = UDim2.fromOffset(b[3], b[3]),
			ZIndex = 4,
		}, flaeche)
		ecken(blase)
	end

	schrift(flaeche, {
		Name = "Titel",
		Position = UDim2.fromOffset(INNEN, 10),
		Size = UDim2.fromOffset(340, 42),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.45,
		Text = "Wabbel-Werkstatt",
		ZIndex = 5,
	})
	local unter = schrift(flaeche, {
		Name = "Untertitel",
		Position = UDim2.fromOffset(INNEN + 2, 52),
		Size = UDim2.fromOffset(380, 20),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = FARBE.Weiss,
		Font = SCHRIFT_KLEIN,
		Text = "Mach deinen Glibb flinker, sprungstärker und gummiger!",
		ZIndex = 5,
	})
	maxSchrift(unter, 15)

	-- Perlen-Pille
	local pille = neu("Frame", {
		Name = "Perlen",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -INNEN - 58, 0, KOPF_H / 2),
		Size = UDim2.fromOffset(176, 42),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, flaeche)
	ecken(pille)
	kontur(pille, FARBE.Lavendel, 2.5)
	local perle = neu("Frame", {
		Name = "Perle",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 7, 0.5, 0),
		Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, pille)
	ecken(perle)
	verlauf(perle, FARBE.Weiss, FARBE.LavendelHell, 45)
	kontur(perle, FARBE.LavendelHell, 2)
	local punkt = neu("Frame", {
		Position = UDim2.fromOffset(6, 5),
		Size = UDim2.fromOffset(8, 6),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, perle)
	ecken(punkt)
	perlenText = schrift(pille, {
		Name = "Anzahl",
		Position = UDim2.fromOffset(42, 8),
		Size = UDim2.new(1, -54, 1, -16),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "0 Perlen",
		ZIndex = 6,
	})

	-- X-Knopf
	schliessKnopf = neu("TextButton", {
		Name = "Schliessen",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -INNEN + 4, 0, KOPF_H / 2),
		Size = UDim2.fromOffset(46, 46),
		AutoButtonColor = false,
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		Font = SCHRIFT,
		Text = "X",
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.5,
		TextSize = 26,
		ZIndex = 6,
	}, flaeche)
	ecken(schliessKnopf)
	verlauf(schliessKnopf, FARBE.RosaHell, FARBE.Rosa)
	kontur(schliessKnopf, FARBE.Weiss, 3)
	-- Maus freigeben, auch in der Ich-Perspektive oder mit Shift-Lock
	sicher(schliessKnopf, "Modal", true)
	zeichneX(schliessKnopf, { groesse = 20 })
	local xSkala = neu("UIScale", { Scale = 1 }, schliessKnopf)
	schliessKnopf.MouseEnter:Connect(function()
		tween(xSkala, 0.12, { Scale = 1.1 })
	end)
	schliessKnopf.MouseLeave:Connect(function()
		tween(xSkala, 0.12, { Scale = 1 })
	end)
	schliessKnopf.Activated:Connect(function()
		ShopUi.schliessen()
	end)

	g.Parent = parent
end

----------------------------------------------------------------------
-- Karten
----------------------------------------------------------------------

type FaehigkeitKarte = {
	f: Faehigkeit,
	farbe: Color3,
	punkte: { Frame },
	punktSkalen: { UIScale },
	stufeText: TextLabel,
	wertText: TextLabel,
	perlenKnopf: Knopf,
	robuxKnopf: Knopf,
	kartenSkala: UIScale,
	letzteStufe: number,
}

local karten: { FaehigkeitKarte } = {}
local boosterStatus: TextLabel
local boosterKnopf: Knopf
local turboStatus: TextLabel
local turboKnopf: Knopf

local function stilFuer(id: string, index: number)
	return STIL[id] or ERSATZ_STILE[(index - 1) % #ERSATZ_STILE + 1]
end

-- Grundkarte mit Rahmen, Symbol und Titel
local function baueKartenRahmen(
	name: string,
	position: UDim2,
	groesse: UDim2,
	farbe: Color3,
	hell: Color3,
	symbol: string,
	titel: string,
	symbolGroesse: number
)
	local karte = neu("Frame", {
		Name = name,
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		Position = position,
		Size = groesse,
		ZIndex = 3,
	}, flaeche)
	ecken(karte, 22)
	verlauf(karte, FARBE.Weiss, hell)
	kontur(karte, farbe, 3)
	local skala = neu("UIScale", { Scale = 1 }, karte)

	local icon = neu("Frame", {
		Name = "Symbol",
		Position = UDim2.fromOffset(14, 14),
		Size = UDim2.fromOffset(symbolGroesse, symbolGroesse),
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, karte)
	ecken(icon)
	verlauf(icon, farbe:Lerp(FARBE.Weiss, 0.45), farbe)
	kontur(icon, FARBE.Weiss, 3)
	schrift(icon, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.62, 0.62),
		Text = symbol,
		ZIndex = 5,
	})
	local titelText = schrift(karte, {
		Name = "Titel",
		Position = UDim2.fromOffset(symbolGroesse + 26, 14),
		Size = UDim2.new(1, -(symbolGroesse + 40), 0, 28),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = titel,
		ZIndex = 4,
	})
	maxSchrift(titelText, 26)
	return karte, skala
end

local function baueFaehigkeitKarte(f: Faehigkeit, index: number, x: number, y: number, breite: number)
	local stil = stilFuer(f.id, index)
	local karte, skala = baueKartenRahmen(
		"Karte_" .. f.id,
		UDim2.fromOffset(x, y),
		UDim2.fromOffset(breite, KARTE_H),
		stil.farbe,
		stil.hell,
		stil.symbol,
		f.name,
		50
	)
	local stufeText = schrift(karte, {
		Name = "Stufe",
		Position = UDim2.fromOffset(76, 42),
		Size = UDim2.new(1, -90, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = FARBE.TinteHell,
		Font = SCHRIFT_KLEIN,
		Text = "",
		ZIndex = 4,
	})
	maxSchrift(stufeText, 14)
	local beschreibung = schrift(karte, {
		Name = "Beschreibung",
		Position = UDim2.fromOffset(14, 72),
		Size = UDim2.new(1, -28, 0, 36),
		TextWrapped = true,
		Font = SCHRIFT_KLEIN,
		Text = f.beschreibung,
		ZIndex = 4,
	})
	maxSchrift(beschreibung, 15)

	-- Stufen-Punkte
	local anzahl = math.min(f.maxStufe, 10)
	local d, abstand = 22, 8
	if anzahl > 6 then
		d, abstand = 16, 5
	end
	local gesamt = anzahl * d + (anzahl - 1) * abstand
	local punkte, punktSkalen = {}, {}
	for i = 1, anzahl do
		local p = neu("Frame", {
			Name = "Punkt" .. i,
			Position = UDim2.fromOffset((breite - gesamt) / 2 + (i - 1) * (d + abstand), 114),
			Size = UDim2.fromOffset(d, d),
			BackgroundColor3 = FARBE.Weiss,
			BorderSizePixel = 0,
			ZIndex = 4,
		}, karte)
		ecken(p)
		kontur(p, stil.farbe, 2.5)
		table.insert(punkte, p)
		table.insert(punktSkalen, neu("UIScale", { Scale = 1 }, p))
	end

	local wertText = schrift(karte, {
		Name = "Wert",
		Position = UDim2.fromOffset(14, 142),
		Size = UDim2.new(1, -28, 0, 22),
		Text = "",
		ZIndex = 4,
	})
	maxSchrift(wertText, 18)

	local perlenKnopf = baueKnopf(
		karte,
		"PerlenKnopf",
		UDim2.fromOffset(14, 170),
		UDim2.new(1, -28, 0, 36),
		FARBE.Mint,
		function()
			sendeAktion({ art = "Upgrade", faehigkeit = f.id, mit = "Perlen" })
		end
	)
	local robuxKnopf = baueKnopf(
		karte,
		"RobuxKnopf",
		UDim2.fromOffset(34, 212),
		UDim2.new(1, -68, 0, 24),
		FARBE.Robux,
		function()
			sendeAktion({ art = "Upgrade", faehigkeit = f.id, mit = "Robux" })
		end
	)
	maxSchrift(robuxKnopf.knopf, 15)

	table.insert(karten, {
		f = f,
		farbe = stil.farbe,
		punkte = punkte,
		punktSkalen = punktSkalen,
		stufeText = stufeText,
		wertText = wertText,
		perlenKnopf = perlenKnopf,
		robuxKnopf = robuxKnopf,
		kartenSkala = skala,
		letzteStufe = -1,
	})
end

local function baueBreiteKarte(
	name: string,
	x: number,
	y: number,
	breite: number,
	farbe: Color3,
	hell: Color3,
	symbol: string,
	titel: string,
	beschreibung: string,
	beiKlick: () -> ()
): (TextLabel, Knopf)
	local karte = baueKartenRahmen(
		name,
		UDim2.fromOffset(x, y),
		UDim2.fromOffset(breite, UNTEN_H),
		farbe,
		hell,
		symbol,
		titel,
		56
	)
	local text = schrift(karte, {
		Name = "Beschreibung",
		Position = UDim2.fromOffset(84, 44),
		Size = UDim2.new(1, -100, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		Font = SCHRIFT_KLEIN,
		Text = beschreibung,
		ZIndex = 4,
	})
	maxSchrift(text, 15)
	local status = schrift(karte, {
		Name = "Status",
		Position = UDim2.new(0, 16, 1, -46),
		Size = UDim2.new(1, -200, 0, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
		ZIndex = 4,
	})
	maxSchrift(status, 20)
	local knopf =
		baueKnopf(karte, "RobuxKnopf", UDim2.new(1, -176, 1, -52), UDim2.fromOffset(160, 38), FARBE.Robux, beiKlick)
	return status, knopf
end

local function baueKarten()
	local liste = faehigkeiten()
	local anzahl = #liste
	local y = KOPF_H + 16 + reiterHoehe()
	local breite = math.floor((FENSTER_B - 2 * INNEN - (anzahl - 1) * LUECKE) / anzahl)
	for i, f in liste do
		baueFaehigkeitKarte(f, i, INNEN + (i - 1) * (breite + LUECKE), y, breite)
	end

	local y2 = y + KARTE_H + LUECKE
	local halb = math.floor((FENSTER_B - 2 * INNEN - LUECKE) / 2)
	local bonus = zahlText(robuxWert("BoosterBonus", 8))
	local minuten = zahlText(robuxWert("BoosterSekunden", 600) / 60)
	boosterStatus, boosterKnopf = baueBreiteKarte(
		"Karte_Booster",
		INNEN,
		y2,
		halb,
		FARBE.Gelb,
		FARBE.GelbHell,
		"⚡",
		"Speed-Booster",
		"+" .. bonus .. " Tempo für " .. minuten .. " Minuten",
		function()
			sendeAktion({ art = "Booster" })
		end
	)
	turboStatus, turboKnopf = baueBreiteKarte(
		"Karte_Turbo",
		INNEN + halb + LUECKE,
		y2,
		halb,
		FARBE.Blau,
		FARBE.BlauHell,
		"🚀",
		"Turbo-Glibb",
		"Für immer +" .. zahlText(robuxWert("TurboBonus", 4)) .. " Tempo (Game Pass)",
		function()
			sendeAktion({ art = "Turbo" })
		end
	)
end

----------------------------------------------------------------------
-- Aktualisieren (aus den Spieler-Attributen)
----------------------------------------------------------------------

-- Beschriftung eines Robux-Knopfs: "R$ 49", in Studio ohne ID "Test", live ohne ID "bald"
local function robuxText(schluessel: string, produktId: number, vorne: string): (string, boolean)
	local text, kaufbar = robuxAnzeige(schluessel, produktId)
	if text == "Test" then
		return vorne .. "Test (Studio)", kaufbar
	elseif text == "bald" then
		return "Robux: bald", kaufbar
	end
	return vorne .. text, kaufbar
end

local function stufeGestiegen(k: FaehigkeitKarte, von: number, bis: number)
	-- (Den Kauf-Klang "Gekauft" schickt der Server, siehe Shop.luau)
	for i = math.max(1, von + 1), math.min(bis, #k.punktSkalen) do
		local s = k.punktSkalen[i]
		s.Scale = 1.7
		tween(s, 0.5, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	k.kartenSkala.Scale = 1.04
	tween(k.kartenSkala, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
end

aktualisiere = function()
	if not gui or not perlenText then
		return
	end
	local p = perlen()
	perlenText.Text = tausender(p) .. " Perlen"

	for _, k in karten do
		local f = k.f
		local s = math.min(stufe(f.id), f.maxStufe)
		local istMax = s >= f.maxStufe
		k.stufeText.Text = "Stufe " .. s .. " von " .. f.maxStufe
		for i, punkt in k.punkte do
			punkt.BackgroundColor3 = if i <= s then k.farbe else FARBE.Weiss
		end
		if k.letzteStufe >= 0 and s > k.letzteStufe then
			stufeGestiegen(k, k.letzteStufe, s)
		end
		k.letzteStufe = s

		if istMax then
			k.wertText.Text = wirkungName(f) .. " " .. wirkung(f, s) .. " (max.)"
			setzeKnopf(k.perlenKnopf, "Maximal verbessert!", false, FARBE.Mint)
			setzeKnopf(k.robuxKnopf, "Maximum erreicht", false, FARBE.Robux)
		else
			k.wertText.Text = wirkungName(f) .. " " .. wirkung(f, s) .. "  »  " .. wirkung(f, s + 1)
			local preis = upgradePreis(s + 1)
			if preis then
				setzeKnopf(k.perlenKnopf, "Verbessern: " .. tausender(preis) .. " Perlen", p >= preis, FARBE.Mint)
			else
				setzeKnopf(k.perlenKnopf, "Kein Preis festgelegt", false, FARBE.Mint)
			end
			local text, kaufbar = robuxText("Upgrade_" .. f.id, upgradeProduktId(f.id), "oder ")
			setzeKnopf(k.robuxKnopf, text, kaufbar, FARBE.Robux)
		end
	end

	if boosterStatus and boosterKnopf then
		local rest = boosterRest()
		if rest > 0 then
			boosterStatus.Text = "Aktiv: " .. minutenText(rest)
			boosterStatus.TextColor3 = FARBE.MintDunkel
		else
			boosterStatus.Text = "Nicht aktiv"
			boosterStatus.TextColor3 = FARBE.TinteHell
		end
		local text, kaufbar = robuxText("Booster", robuxWert("BoosterProduktId", 0), "Kaufen: ")
		setzeKnopf(boosterKnopf, text, kaufbar, FARBE.Robux)
	end

	if turboStatus and turboKnopf then
		if hatTurbo() then
			turboStatus.Text = "Besitzt du!"
			turboStatus.TextColor3 = FARBE.MintDunkel
			setzeKnopf(turboKnopf, "Freigeschaltet", false, FARBE.Robux)
		else
			turboStatus.Text = "Dauerhaft"
			turboStatus.TextColor3 = FARBE.TinteHell
			local text, kaufbar = robuxText("Turbo", robuxWert("TurboPassId", 0), "Kaufen: ")
			setzeKnopf(turboKnopf, text, kaufbar, FARBE.Robux)
		end
	end
end

-- Fehler beim Aktualisieren nur einmal melden (läuft bei offenem Fenster 4x pro Sekunde)
do
	local roh = aktualisiere
	local gewarnt = false
	aktualisiere = function()
		local ok, fehler = pcall(roh)
		if not ok and not gewarnt then
			gewarnt = true
			warn("[Jelly Harbor] ShopUi.aktualisiere: " .. tostring(fehler))
		end
	end
end

----------------------------------------------------------------------
-- Öffnen und Schließen
----------------------------------------------------------------------

local zuNummer = 0 -- verhindert, dass ein altes Schließen ein neues Öffnen abschaltet

-- Zwischen den Bereichen umschalten (Fähigkeiten-Karten oder ein angemeldeter Bereich)
local function zeigeBereich(id: string)
	if id ~= FAEHIGKEITEN and not bereichRahmen[id] then
		id = FAEHIGKEITEN
	end
	local vorher = aktiverBereich
	aktiverBereich = id
	for _, teil in shopKartenTeile do
		teil.Visible = id == FAEHIGKEITEN
	end
	for bid, rahmen in bereichRahmen do
		rahmen.Visible = bid == id
	end
	for rid, k in reiterKnoepfe do
		local an = rid == id
		k.BackgroundColor3 = if an then FARBE.Lavendel else FARBE.Weiss
		k.TextColor3 = if an then FARBE.Weiss else FARBE.Tinte
	end
	for _, b in bereiche do
		if b.id == vorher and vorher ~= id then
			task.spawn(b.gezeigt, false)
		end
		if b.id == id and offen then
			task.spawn(b.gezeigt, true)
		end
	end
end

-- Reiter-Leiste und Bereichs-Rahmen bauen (nur wenn Bereiche angemeldet sind)
local function baueBereiche()
	table.clear(bereichRahmen)
	table.clear(reiterKnoepfe)
	if #bereiche == 0 then
		return
	end
	local liste = { { id = FAEHIGKEITEN, titel = "⚡ Fähigkeiten" } }
	for _, b in bereiche do
		table.insert(liste, { id = b.id, titel = b.titel })
	end
	for i, r in liste do
		local k = neu("TextButton", {
			Name = "Reiter_" .. r.id,
			Position = UDim2.fromOffset(INNEN + (i - 1) * 196, KOPF_H + 8),
			Size = UDim2.fromOffset(184, REITER_H - 8),
			AutoButtonColor = true,
			BackgroundColor3 = FARBE.Weiss,
			BorderSizePixel = 0,
			Font = SCHRIFT,
			Text = r.titel,
			TextColor3 = FARBE.Tinte,
			TextSize = 20,
			ZIndex = 5,
		}, flaeche)
		ecken(k)
		kontur(k, FARBE.Lavendel, 2)
		reiterKnoepfe[r.id] = k
		k.Activated:Connect(function()
			klang("Klick")
			zeigeBereich(r.id)
		end)
	end
	local oben = KOPF_H + REITER_H + 14
	for _, b in bereiche do
		local rahmen = neu("Frame", {
			Name = "Bereich_" .. b.id,
			Position = UDim2.fromOffset(INNEN, oben),
			Size = UDim2.fromOffset(FENSTER_B - 2 * INNEN, FENSTER_H - oben - INNEN + 6),
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = 4,
		}, flaeche)
		bereichRahmen[b.id] = rahmen
		local ok, fehler = pcall(b.baue, rahmen)
		if not ok then
			warn("[Jelly Harbor] ShopUi: Bereich " .. b.id .. ": " .. tostring(fehler))
		end
	end
	zeigeBereich(aktiverBereich)
end

-- Fenster bei Bedarf bauen (oeffnen kann vor start aufgerufen werden)
local function sicherGebaut(): boolean
	local g = gui
	-- neu bauen, wenn inzwischen ein Bereich dazukam (aber nie, während das Fenster offen ist)
	if g and g.Parent ~= nil and (gebautMitBereichen == #bereiche or offen) then
		return true
	end
	if g then
		g:Destroy()
		gui = nil
		table.clear(karten)
	end
	local playerGui = spieler:FindFirstChildOfClass("PlayerGui") or spieler:WaitForChild("PlayerGui", 10)
	if not playerGui then
		warn("[Jelly Harbor] ShopUi: PlayerGui fehlt")
		return false
	end
	baueFenster(playerGui)
	gebautMitBereichen = #bereiche
	local vorher = {}
	for _, k in flaeche:GetChildren() do
		vorher[k] = true
	end
	baueKarten()
	table.clear(shopKartenTeile)
	for _, k in flaeche:GetChildren() do
		if not vorher[k] and k:IsA("GuiObject") then
			table.insert(shopKartenTeile, k)
		end
	end
	baueBereiche()
	local wert = neu("NumberValue", { Name = "Animation", Value = animWert })
	wert.Parent = gui
	wert:GetPropertyChangedSignal("Value"):Connect(function()
		animWert = wert.Value
		setzeSkala()
	end)
	animObjekt = wert
	berechnePassend()
	aktualisiere()
	return true
end

local function waehleFuerController()
	if not UserInputService.GamepadEnabled then
		return
	end
	local erste = karten[1]
	if erste then
		sicher(GuiService, "SelectedObject", erste.perlenKnopf.knopf)
	end
end

function ShopUi.istOffen(): boolean
	return offen
end

-- Welcher Reiter gerade gezeigt wird ("Faehigkeiten" oder die id eines angemeldeten Bereichs)
function ShopUi.aktiverBereich(): string
	return aktiverBereich
end

-- Einen Bereich als Reiter anmelden (KleiderschrankUi). Ist das Fenster schon gebaut, wird es neu
-- gebaut (nur solange es zu ist; sonst beim nächsten Öffnen, siehe sicherGebaut).
function ShopUi.bereichAnmelden(id: string, titel: string, baue: (Frame) -> (), gezeigt: (boolean) -> ())
	for _, b in bereiche do
		if b.id == id then
			return
		end
	end
	table.insert(bereiche, { id = id, titel = titel, baue = baue, gezeigt = gezeigt })
	if gui and not offen then
		sicherGebaut() -- baut alles mit Reitern neu
	end
end

-- bereich (optional): mit diesem Reiter öffnen, z. B. "Kleider". Ohne: die Fähigkeiten.
function ShopUi.oeffnen(bereich: string?)
	if not sicherGebaut() then
		return
	end
	local g = gui :: ScreenGui
	if offen then
		if bereich then
			zeigeBereich(bereich)
		end
		return
	end
	offen = true
	zeigeBereich(bereich or FAEHIGKEITEN)
	zuNummer += 1
	klang("FensterAuf")
	berechnePassend()
	aktualisiere()
	holeAllePreise()

	g.Enabled = true
	local wert = animObjekt
	if wert then
		wert.Value = 0.85
		tween(wert, 0.38, { Value = 1 }, Enum.EasingStyle.Back)
	end
	dimmer.BackgroundTransparency = 1
	tween(dimmer, 0.25, { BackgroundTransparency = 0.55 })
	halter.Position = fensterPosition(28)
	tween(halter, 0.38, { Position = fensterPosition(0) }, Enum.EasingStyle.Back)
	waehleFuerController()
end

function ShopUi.schliessen()
	if not offen then
		return
	end
	offen = false
	zuNummer += 1
	klang("FensterZu")
	for _, b in bereiche do
		if b.id == aktiverBereich then
			task.spawn(b.gezeigt, false)
		end
	end
	local nummer = zuNummer
	local wert = animObjekt
	if wert then
		tween(wert, 0.18, { Value = 0.85 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
	tween(dimmer, 0.18, { BackgroundTransparency = 1 })
	tween(halter, 0.18, { Position = fensterPosition(20) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	-- Controller-Auswahl aus dem Shop lösen
	local g = gui
	pcall(function()
		local gewaehlt = GuiService.SelectedObject
		if g and gewaehlt and gewaehlt:IsDescendantOf(g) then
			GuiService.SelectedObject = nil
		end
	end)

	task.delay(0.2, function()
		if not offen and zuNummer == nummer and gui then
			gui.Enabled = false
		end
	end)
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

local gestartet = false

function ShopUi.start()
	if gestartet then
		return
	end
	gestartet = true
	sicherGebaut()

	-- Live über die Spieler-Attribute aktualisieren
	for _, name in { "Perlen", "TurboPass", "BoosterBis" } do
		spieler:GetAttributeChangedSignal(name):Connect(aktualisiere)
	end
	for _, f in faehigkeiten() do
		spieler:GetAttributeChangedSignal("Stufe_" .. f.id):Connect(aktualisiere)
	end

	-- Remotes (nicht blockieren: start soll die anderen Systeme nicht aufhalten)
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes", 60)
		if not remotes then
			warn("[Jelly Harbor] ShopUi: Remotes fehlen")
			return
		end
		local aktion = remotes:WaitForChild("ShopAktion", 30)
		if aktion and aktion:IsA("RemoteEvent") then
			shopAktion = aktion
		end
		local oeffnenEvent = remotes:WaitForChild("ShopOeffnen", 30)
		if oeffnenEvent and oeffnenEvent:IsA("RemoteEvent") then
			oeffnenEvent.OnClientEvent:Connect(function()
				ShopUi.oeffnen()
			end)
		end
	end)

	-- Escape oder B am Controller schließt (auch wenn Roblox die Taste schon benutzt hat)
	UserInputService.InputBegan:Connect(function(eingabe, _vomSpielBenutzt)
		if offen and (eingabe.KeyCode == Enum.KeyCode.Escape or eingabe.KeyCode == Enum.KeyCode.ButtonB) then
			ShopUi.schliessen()
		end
	end)
	-- Escape öffnet das Roblox-Menü und erreicht InputBegan dann nicht immer: beim Öffnen des Menüs
	-- (Escape, Menü-Knopf, Start am Controller) deshalb ebenfalls schließen
	pcall(function()
		GuiService.MenuOpened:Connect(function()
			if offen then
				ShopUi.schliessen()
			end
		end)
	end)

	-- Restzeit des Boosters laufen lassen (nur bei offenem Fenster)
	local naechstes = 0
	RunService.Heartbeat:Connect(function()
		if not offen then
			return
		end
		local jetzt = os.clock()
		if jetzt >= naechstes then
			naechstes = jetzt + 0.25
			aktualisiere()
		end
	end)

	-- Fenstergröße an den Bildschirm anpassen
	local verbindung: RBXScriptConnection? = nil
	local function beobachteKamera()
		if verbindung then
			verbindung:Disconnect()
			verbindung = nil
		end
		local kamera = Workspace.CurrentCamera
		if kamera then
			verbindung = kamera:GetPropertyChangedSignal("ViewportSize"):Connect(berechnePassend)
		end
		berechnePassend()
	end
	beobachteKamera()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(beobachteKamera)
end

return ShopUi
