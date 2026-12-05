-- Startziele: kleine Zielkarte rechts oben für neue Spieler (Server: src/server/Startziele.luau).
--
-- Zeigt die Spieler-Attribute StartzielStufe/Text/Ort/Wert/Max:
--   * Überschrift "Ziel 1 von 4" und die Aufgabe
--   * Fortschrittsbalken (wenn StartzielMax gesetzt ist, z. B. Perlen für das erste Auto)
--   * Knopf "Hinführen" (wenn StartzielOrt gesetzt ist): startet die Navigation dorthin
--   * ✕: Karte für immer ausblenden (Remote "Startziel" -> "aus")
-- In Stufe 1 startet die Navigation zur Post einmal von selbst, damit ein neuer Spieler sofort weiß, wohin.
-- Platz: rechts unter dem Shop-Knopf und der Turbo-Anzeige (Hud.luau), y = 16 + 62 + 40.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Weltkarte = require(Shared:WaitForChild("Weltkarte"))
local Klaenge = require(script.Parent.Klaenge)
local SchliessenX = require(script.Parent.SchliessenX)
local Navi = require(script.Parent.Navi)

local Startziele = {}

local spieler = Players.LocalPlayer
local RAND = 16 -- wie Hud.luau
local OBEN = 118 + 40 + 8 -- unter Shop-Knopf, Turbo-Anzeige und Kleider-Knopf (KleiderschrankUi: y 118, 40 hoch)
local BREITE = 270
local STUFEN = 4
local AUTO_NAVI_NACH = 2.5 -- Sekunden nach dem Erscheinen: Navigation zur Post von selbst starten
local AUSBLENDEN_NACH = 20 -- Sekunden: so lange bleibt ein neues Ziel sichtbar, wenn man nicht auf Hinführen tippt
local SCHRIFT = Enum.Font.FredokaOne
local SCHRIFT_KLEIN = Enum.Font.GothamBold

local FARBE = {
	Oben = Color3.fromRGB(255, 251, 243),
	Unten = Color3.fromRGB(226, 214, 255),
	Rand = Color3.fromRGB(190, 170, 255),
	Tinte = Color3.fromRGB(62, 70, 118),
	Mint = Color3.fromRGB(140, 222, 190),
	MintDunkel = Color3.fromRGB(70, 170, 135),
	Balken = Color3.fromRGB(236, 232, 250),
	Gelb = Color3.fromRGB(255, 226, 130),
	Weiss = Color3.fromRGB(255, 255, 255),
}

local gruppe: Frame? = nil
local skala: UIScale? = nil
local titel: TextLabel? = nil
local text: TextLabel? = nil
local balkenRahmen: Frame? = nil
local balkenFuellung: Frame? = nil
local balkenText: TextLabel? = nil
local knopf: TextButton? = nil
local remote: RemoteEvent? = nil
local letzteStufe: number? = nil
local autoNaviErledigt = false
local angeklicktStufe: number? = nil -- bei diesem Ziel wurde Hinführen angetippt: Karte bleibt
local ausgeblendetStufe: number? = nil -- dieses Ziel ist nach 20 Sekunden verschwunden (Fortschritt bleibt)
local zeigeNr = 0 -- zählt die Einblendungen, damit ein alter Zeitgeber nichts mehr ausblendet

local function neu(klasse: string, props: { [string]: any }, parent: Instance?): any
	local i = Instance.new(klasse)
	for k, v in props do
		(i :: any)[k] = v
	end
	if parent then
		i.Parent = parent
	end
	return i
end

local function ecken(g: GuiObject, radius: number?)
	neu("UICorner", { CornerRadius = if radius then UDim.new(0, radius) else UDim.new(1, 0) }, g)
end

local function kontur(g: GuiObject, farbe: Color3, dicke: number)
	local s = neu("UIStroke", { Color = farbe, Thickness = dicke }, g)
	pcall(function()
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	end)
end

local function skalaWert(): number
	local kamera = Workspace.CurrentCamera
	local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
	return math.clamp(math.min(vp.X / 1100, vp.Y / 640), 0.6, 1)
end

-- Ort aus Weltkarte.Orte für die Navigation
local function ortVon(id: string): any
	for _, ort in Weltkarte.Orte do
		if ort.id == id then
			return ort
		end
	end
	return nil
end

local function hinfuehren(mitTon: boolean): boolean
	local id = spieler:GetAttribute("StartzielOrt")
	local ort = if typeof(id) == "string" then ortVon(id) else nil
	if not ort then
		return false
	end
	local ok, erfolg = pcall(Navi.setzeZiel, {
		-- wie die große Karte (Karte.luau, Wahl.ausOrt): ein Job-Ort heißt "Job" mit der Job-id
		art = if ort.job then "Job" else "Ort",
		id = ort.job or ort.id,
		name = ort.name,
		symbol = ort.symbol,
		x = ort.x,
		z = ort.z,
	})
	if mitTon and not (ok and erfolg) then
		Klaenge.spiele("Klick")
	end
	return ok and erfolg == true
end

local function baue()
	local playerGui = spieler:WaitForChild("PlayerGui")
	local gui = neu("ScreenGui", {
		Name = "JellyStartziele",
		ResetOnSpawn = false,
		DisplayOrder = 2,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	local g = neu("Frame", {
		Name = "Zielkarte",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -RAND, 0, OBEN),
		Size = UDim2.fromOffset(BREITE, 100),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	skala = neu("UIScale", { Scale = skalaWert() }, g)
	local schatten = neu("Frame", {
		BackgroundColor3 = FARBE.Tinte,
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 4),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
	}, g)
	ecken(schatten, 16)
	local flaeche = neu("Frame", {
		Name = "Flaeche",
		BackgroundColor3 = FARBE.Weiss,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
	}, g)
	ecken(flaeche, 16)
	kontur(flaeche, FARBE.Rand, 3)
	neu("UIGradient", {
		Color = ColorSequence.new(FARBE.Oben, FARBE.Unten),
		Rotation = 90,
	}, flaeche)

	titel = neu("TextLabel", {
		Name = "Titel",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 7),
		Size = UDim2.new(1, -48, 0, 18),
		Font = SCHRIFT,
		TextColor3 = FARBE.MintDunkel,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "⭐ Dein Ziel",
		ZIndex = 3,
	}, flaeche)

	text = neu("TextLabel", {
		Name = "Aufgabe",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 27),
		Size = UDim2.new(1, -24, 0, 38),
		Font = SCHRIFT_KLEIN,
		TextColor3 = FARBE.Tinte,
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
		ZIndex = 3,
	}, flaeche)

	-- Fortschrittsbalken
	local rahmen = neu("Frame", {
		Name = "Balken",
		BackgroundColor3 = FARBE.Balken,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 12, 1, -30),
		Size = UDim2.new(1, -24, 0, 20),
		Visible = false,
		ZIndex = 3,
	}, flaeche)
	ecken(rahmen, 10)
	kontur(rahmen, FARBE.Rand, 2)
	balkenRahmen = rahmen
	local fuellung = neu("Frame", {
		BackgroundColor3 = FARBE.Mint,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 4,
	}, rahmen)
	ecken(fuellung, 10)
	balkenFuellung = fuellung
	balkenText = neu("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Font = SCHRIFT,
		TextColor3 = FARBE.Tinte,
		TextSize = 14,
		Text = "",
		ZIndex = 5,
	}, rahmen)

	-- Knopf "Hinführen"
	local k = neu("TextButton", {
		Name = "Hinfuehren",
		AutoButtonColor = true,
		BackgroundColor3 = FARBE.Gelb,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 12, 1, -34),
		Size = UDim2.new(1, -24, 0, 26),
		Font = SCHRIFT,
		TextColor3 = FARBE.Tinte,
		TextSize = 16,
		Text = "🧭 Hinführen",
		Visible = false,
		ZIndex = 3,
	}, flaeche)
	ecken(k, 13)
	kontur(k, FARBE.Weiss, 2)
	k.Activated:Connect(function()
		angeklicktStufe = letzteStufe
		if hinfuehren(true) then
			Klaenge.spiele("Klick")
		end
	end)
	knopf = k

	-- X: unsichtbare 36-Pixel-Fläche (gut für Kinderfinger), darin ein runder Punkt mit X
	local zu = neu("TextButton", {
		Name = "Zu",
		AnchorPoint = Vector2.new(1, 0),
		BackgroundTransparency = 1,
		Position = UDim2.new(1, -2, 0, 0),
		Size = UDim2.fromOffset(36, 32),
		Text = "",
		ZIndex = 4,
	}, flaeche)
	local zuPunkt = neu("Frame", {
		Name = "Punkt",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = FARBE.Rand,
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(24, 24),
		ZIndex = 5,
	}, zu)
	neu("UICorner", { CornerRadius = UDim.new(1, 0) }, zuPunkt)
	SchliessenX.zeichne(zuPunkt, { groesse = 11 })
	zu.Activated:Connect(function()
		Klaenge.spiele("Klick")
		g.Visible = false
		if remote then
			remote:FireServer("aus")
		end
	end)

	gruppe = g
end

local function aktualisiere()
	local g, t, tx = gruppe, titel, text
	if not g or not t or not tx then
		return
	end
	local stufe = spieler:GetAttribute("StartzielStufe")
	if typeof(stufe) ~= "number" then
		g.Visible = false
		letzteStufe = nil
		return
	end
	t.Text = "⭐ Ziel " .. math.clamp(math.floor(stufe), 1, STUFEN) .. " von " .. STUFEN
	local aufgabe = spieler:GetAttribute("StartzielText")
	tx.Text = if typeof(aufgabe) == "string" then aufgabe else ""

	local wert, max = spieler:GetAttribute("StartzielWert"), spieler:GetAttribute("StartzielMax")
	local mitBalken = typeof(wert) == "number" and typeof(max) == "number" and max > 0
	local ort = spieler:GetAttribute("StartzielOrt")
	local mitKnopf = typeof(ort) == "string" and ort ~= "" and not mitBalken
	if balkenRahmen and balkenFuellung and balkenText then
		balkenRahmen.Visible = mitBalken
		if mitBalken then
			local anteil = math.clamp(wert / max, 0, 1)
			TweenService:Create(balkenFuellung, TweenInfo.new(0.3), { Size = UDim2.fromScale(anteil, 1) }):Play()
			balkenText.Text = math.floor(wert) .. " / " .. math.floor(max) .. " Perlen"
		end
	end
	if knopf then
		knopf.Visible = mitKnopf
	end
	g.Size = UDim2.fromOffset(BREITE, if mitBalken or mitKnopf then 104 else 72)

	local neueStufe = stufe ~= letzteStufe
	letzteStufe = stufe
	if not neueStufe and ausgeblendetStufe == stufe then
		-- nach 20 Sekunden ausgeblendet: erst das nächste Ziel zeigt die Karte wieder
		g.Visible = false
		return
	end
	if neueStufe then
		zeigeNr += 1
		local nr = zeigeNr
		task.delay(AUSBLENDEN_NACH, function()
			if zeigeNr ~= nr or letzteStufe ~= stufe or angeklicktStufe == stufe or not g.Visible then
				return
			end
			ausgeblendetStufe = stufe
			local s = skalaWert()
			if skala then
				local tw = TweenService:Create(
					skala,
					TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.In),
					{ Scale = s * 0.6 }
				)
				tw.Completed:Connect(function()
					if ausgeblendetStufe == letzteStufe then
						g.Visible = false
					end
					if skala then
						skala.Scale = s
					end
				end)
				tw:Play()
			else
				g.Visible = false
			end
		end)
	end
	if neueStufe and skala then
		-- kleiner Hüpfer, wenn ein neues Ziel kommt
		local s = skalaWert()
		skala.Scale = s * (if g.Visible then 1.1 else 0.6)
		TweenService:Create(skala, TweenInfo.new(0.4, Enum.EasingStyle.Back), { Scale = s }):Play()
		if stufe > 1 then
			Klaenge.spiele("Bonus")
		end
	end
	g.Visible = true

	-- Stufe 1: Navigation zur Post einmal von selbst starten (nur wenn gerade keine andere läuft)
	if stufe == 1 and mitKnopf and not autoNaviErledigt then
		autoNaviErledigt = true
		task.delay(AUTO_NAVI_NACH, function()
			local laeuft = pcall(Navi.ziel) and Navi.ziel() ~= nil
			if spieler:GetAttribute("StartzielStufe") == 1 and not laeuft then
				hinfuehren(false)
			end
		end)
	end
end

function Startziele.start()
	baue()
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
		local r = remotes and remotes:WaitForChild("Startziel", 30)
		if r and r:IsA("RemoteEvent") then
			remote = r
		end
	end)
	for _, name in { "StartzielStufe", "StartzielText", "StartzielOrt", "StartzielWert", "StartzielMax" } do
		spieler:GetAttributeChangedSignal(name):Connect(function()
			local ok, fehler = pcall(aktualisiere)
			if not ok then
				warn("[Startziele] " .. tostring(fehler))
			end
		end)
	end
	local kamera = Workspace.CurrentCamera
	if kamera then
		kamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			if skala then
				skala.Scale = skalaWert()
			end
		end)
	end
	aktualisiere()
end

return Startziele
