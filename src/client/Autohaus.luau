-- Autohaus (Client): Infokarte eines Autos (Ansehen, Lackfarbe, Kaufen) und die Garage "Meine Autos".
--
--   * Im Showroom hat jedes Preisschild den Prompt "Ansehen" (Tag "AutohausPrompt", Attribut Fahrzeugtyp).
--     Löst man ihn aus, öffnet sich die Infokarte: drehende Vorschau, Werte als Balken, Lackfarben, Preis.
--   * Knopf "Meine Autos" oben rechts (unter dem Shop) oder Taste V: Liste der gekauften Autos mit
--     "Holen" und "Wegstellen". Über "Farbe" öffnet sich die Infokarte zum kostenlosen Umlackieren.
-- Alles Entscheidende prüft der Server (Server/Autohaus.luau). Hier wird nur angezeigt und gewünscht.
-- Gekaufte Autos stehen in den Spieler-Attributen Autos ("a,b"), AutoAktiv und Lack_<id>.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Automodelle = require(Shared:WaitForChild("Automodelle"))
local Fahrzeugtypen = require(Shared:WaitForChild("Fahrzeugtypen"))
local Klaenge = require(script.Parent.Klaenge)
local Navi = require(script.Parent.Navi)
local SchliessenX = require(script.Parent.SchliessenX)

local Autohaus = {}

local spieler = Players.LocalPlayer
local PROMPT_TAG = "AutohausPrompt"
local RAND = 16

local SCHRIFT = Enum.Font.FredokaOne
local SCHRIFT_KLEIN = Enum.Font.GothamBold
local FARBE = {
	Tinte = Color3.fromRGB(62, 70, 118),
	Creme = Color3.fromRGB(255, 251, 243),
	CremeUnten = Color3.fromRGB(244, 236, 255),
	Weiss = Color3.fromRGB(255, 255, 255),
	Blau = Color3.fromRGB(122, 176, 255),
	BlauHell = Color3.fromRGB(186, 218, 255),
	Rosa = Color3.fromRGB(255, 160, 190),
	Mint = Color3.fromRGB(110, 210, 170),
	MintHell = Color3.fromRGB(200, 244, 224),
	Grau = Color3.fromRGB(190, 190, 206),
	Gelb = Color3.fromRGB(255, 214, 110),
	Lavendel = Color3.fromRGB(190, 170, 255),
	Balken = Color3.fromRGB(232, 228, 246),
}

local remote: RemoteEvent? = nil
local gui: ScreenGui? = nil

----------------------------------------------------------------------
-- Hilfen
----------------------------------------------------------------------

local function neu(klasse: string, props: { [string]: any }, parent: Instance?): any
	local o = Instance.new(klasse)
	for k, v in props do
		(o :: any)[k] = v
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function ecken(g: GuiObject, r: number?)
	neu("UICorner", { CornerRadius = if r then UDim.new(0, r) else UDim.new(1, 0) }, g)
end

local function kontur(g: GuiObject, farbe: Color3, dicke: number)
	neu("UIStroke", { Color = farbe, Thickness = dicke, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, g)
end

local function text(parent: Instance, props: { [string]: any }): TextLabel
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

local function knopf(parent: Instance, beschriftung: string, farbe: Color3, props: { [string]: any }): TextButton
	local k = neu("TextButton", {
		BackgroundColor3 = farbe,
		AutoButtonColor = true,
		Font = SCHRIFT,
		Text = beschriftung,
		TextScaled = true,
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.55,
	})
	for key, v in props do
		(k :: any)[key] = v
	end
	ecken(k, 14)
	kontur(k, FARBE.Weiss, 3)
	neu("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
	}, k)
	k.Parent = parent
	return k
end

local function klang(name: string)
	pcall(Klaenge.spiele, name)
end

local function sende(daten: { [string]: any })
	local r = remote
	if r then
		r:FireServer(daten)
	end
end

local function perlen(): number
	local p = spieler:GetAttribute("Perlen")
	return if type(p) == "number" then p else 0
end

local function tausender(n: number): string
	local s = tostring(math.floor(n))
	local ergebnis = s:reverse():gsub("(%d%d%d)", "%1."):reverse()
	if ergebnis:sub(1, 1) == "." then
		ergebnis = ergebnis:sub(2)
	end
	return ergebnis
end

local function meineAutos(): { string }
	local liste = {}
	local s = spieler:GetAttribute("Autos")
	if type(s) == "string" then
		for id in string.gmatch(s, "[^,]+") do
			if Fahrzeugtypen.get(id) then
				table.insert(liste, id)
			end
		end
	end
	-- in der Reihenfolge des Autohauses
	table.sort(liste, function(a, b)
		return (table.find(Fahrzeugtypen.AUTOHAUS, a) or 99) < (table.find(Fahrzeugtypen.AUTOHAUS, b) or 99)
	end)
	return liste
end

local function besitzt(id: string): boolean
	return table.find(meineAutos(), id) ~= nil
end

local function lackVon(id: string): number
	local n = spieler:GetAttribute("Lack_" .. id)
	if type(n) == "number" and Fahrzeugtypen.LACKE[n] then
		return n
	end
	local typ = Fahrzeugtypen.get(id)
	return typ and typ.standardLack or 1
end

local function imLobbyBereich(): boolean
	return spieler:GetAttribute("Bereich") == "Lobby"
end

-- Fenster sanft aufploppen lassen
local function aufploppen(rahmen: GuiObject)
	local skala = rahmen:FindFirstChildOfClass("UIScale")
	if not skala then
		return
	end
	local ziel = skala:GetAttribute("Ziel")
	if type(ziel) ~= "number" then
		ziel = 1
	end
	skala.Scale = (ziel :: number) * 0.85
	TweenService:Create(skala, TweenInfo.new(0.22, Enum.EasingStyle.Back), { Scale = ziel }):Play()
end

local function setzeSkala(rahmen: GuiObject, breite: number, hoehe: number)
	local skala = rahmen:FindFirstChildOfClass("UIScale")
	if not skala then
		return
	end
	local kamera = Workspace.CurrentCamera
	local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
	local s = math.clamp(math.min((vp.X - 24) / breite, (vp.Y - 90) / hoehe), 0.45, 1.15)
	skala:SetAttribute("Ziel", s)
	skala.Scale = s
end

----------------------------------------------------------------------
-- Infokarte
----------------------------------------------------------------------

local karte: Frame? = nil
local karteTeile: { [string]: any } = {}
local karteId: string? = nil
local karteLack = 1
local vorschauModell: Model? = nil
local vorschauWinkel = 0

local KARTE_B, KARTE_H = 640, 400

local function vorschauBauen()
	local vp = karteTeile.vorschau :: ViewportFrame?
	local welt = karteTeile.welt :: ViewportFrame?
	local id = karteId
	if not (vp and welt and id) then
		return
	end
	if vorschauModell then
		vorschauModell:Destroy()
		vorschauModell = nil
	end
	local typ = Fahrzeugtypen.get(id)
	if not typ or not typ.modell then
		return
	end
	local m = Automodelle.bauen(typ.modell, Fahrzeugtypen.lack(karteLack), CFrame.new(), welt)
	vorschauModell = m
	local kamera = karteTeile.kamera :: Camera
	local g = Automodelle.groesse(typ.modell)
	local abstand = math.max(g.Z, g.X * 1.4) * 1.25 + 4
	kamera.CFrame =
		CFrame.lookAt(Vector3.new(abstand * 0.75, g.Y * 0.95 + 3, -abstand * 0.75), Vector3.new(0, g.Y * 0.38, 0))
end

local function karteAktualisieren()
	local id = karteId
	local typ = id and Fahrzeugtypen.get(id)
	if not (id and typ) then
		return
	end
	local t = karteTeile
	t.name.Text = typ.name
	t.info.Text = typ.beschreibung or ""
	local balken = Fahrzeugtypen.balken(id)
	t.balkenTempo.Size = UDim2.fromScale(balken.tempo, 1)
	t.balkenBesch.Size = UDim2.fromScale(balken.beschleunigung, 1)
	t.balkenLenk.Size = UDim2.fromScale(balken.lenkung, 1)
	t.tempoWert.Text = tostring(Fahrzeugtypen.kmh(typ.tempo or 0)) .. " km/h"
	local lackEintrag = Fahrzeugtypen.LACKE[karteLack]
	t.lackName.Text = "Lack: " .. (if lackEintrag then lackEintrag.name else "")
	for i, punkt in t.punkte do
		local rand = punkt:FindFirstChildOfClass("UIStroke")
		if rand then
			rand.Thickness = if i == karteLack then 4 else 2
			rand.Color = if i == karteLack then FARBE.Tinte else FARBE.Weiss
		end
	end
	local haupt = t.haupt :: TextButton
	if besitzt(id) then
		local aktiv = spieler:GetAttribute("AutoAktiv") == id
		haupt.Text = if aktiv then "Neu hinstellen" else "Holen"
		haupt.BackgroundColor3 = FARBE.Blau
		t.preis.Text = "Gehört dir! Farbe ändern ist kostenlos."
	else
		local preis = typ.preis or 0
		local fehlt = preis - perlen()
		if fehlt > 0 then
			haupt.Text = "Dir fehlen " .. tausender(fehlt) .. " Perlen"
			haupt.BackgroundColor3 = FARBE.Grau
		else
			haupt.Text = "Kaufen"
			haupt.BackgroundColor3 = FARBE.Mint
		end
		t.preis.Text = "Preis: " .. tausender(preis) .. " Perlen"
	end
end

local function karteSchliessen()
	local k = karte
	if k and k.Visible then
		k.Visible = false
		klang("FensterZu")
	end
	if vorschauModell then
		vorschauModell:Destroy()
		vorschauModell = nil
	end
	karteId = nil
end

local function hauptKnopf()
	local id = karteId
	if not id then
		return
	end
	if besitzt(id) then
		sende({ aktion = "holen", id = id, lack = karteLack })
		karteSchliessen()
		return
	end
	local typ = Fahrzeugtypen.get(id)
	if typ and (typ.preis or 0) > perlen() then
		klang("Nein")
		return
	end
	sende({ aktion = "kaufen", id = id, lack = karteLack })
	karteSchliessen()
end

local function baueKarte(parent: ScreenGui)
	local rahmen = neu("Frame", {
		Name = "Infokarte",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(KARTE_B, KARTE_H),
		BackgroundColor3 = FARBE.Creme,
		Visible = false,
		ZIndex = 20,
	}, parent)
	ecken(rahmen, 26)
	kontur(rahmen, FARBE.Weiss, 4)
	neu("UIGradient", {
		Color = ColorSequence.new(FARBE.Creme, FARBE.CremeUnten),
		Rotation = 90,
	}, rahmen)
	neu("UIScale", { Scale = 1 }, rahmen)

	-- Vorschau links
	local vp = neu("ViewportFrame", {
		Name = "Vorschau",
		Position = UDim2.fromOffset(18, 18),
		Size = UDim2.fromOffset(280, 300),
		BackgroundColor3 = FARBE.BlauHell,
		BackgroundTransparency = 0.2,
		Ambient = Color3.fromRGB(200, 200, 210),
		LightColor = Color3.fromRGB(255, 255, 255),
		LightDirection = Vector3.new(-0.5, -1, -0.3),
		ZIndex = 21,
	}, rahmen)
	ecken(vp, 20)
	-- Das Auto kommt direkt in den ViewportFrame (ein WorldModel braucht es nur für Physik)
	local welt = vp
	local kamera = neu("Camera", { FieldOfView = 40 }, vp)
	vp.CurrentCamera = kamera
	local boden = neu("Part", {
		Name = "Drehteller",
		Anchored = true,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.4, 15, 15),
		CFrame = CFrame.new(0, -0.2, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(255, 255, 255),
	}, welt)
	boden.Name = "Drehteller"

	local x0 = 318
	local name = text(rahmen, {
		Position = UDim2.fromOffset(x0, 18),
		Size = UDim2.fromOffset(KARTE_B - x0 - 70, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 21,
	})
	local info = text(rahmen, {
		Position = UDim2.fromOffset(x0, 60),
		Size = UDim2.fromOffset(KARTE_B - x0 - 20, 40),
		Font = SCHRIFT_KLEIN,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextTransparency = 0.15,
		ZIndex = 21,
	})

	-- drei Balken
	local function balkenZeile(y: number, titel: string, farbe: Color3): Frame
		text(rahmen, {
			Position = UDim2.fromOffset(x0, y),
			Size = UDim2.fromOffset(120, 18),
			Font = SCHRIFT_KLEIN,
			Text = titel,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 21,
		})
		local hinten = neu("Frame", {
			Position = UDim2.fromOffset(x0 + 124, y + 2),
			Size = UDim2.fromOffset(KARTE_B - x0 - 146, 14),
			BackgroundColor3 = FARBE.Balken,
			ZIndex = 21,
		}, rahmen)
		ecken(hinten)
		local vorn = neu("Frame", {
			Size = UDim2.fromScale(0.5, 1),
			BackgroundColor3 = farbe,
			ZIndex = 22,
		}, hinten)
		ecken(vorn)
		return vorn
	end
	local balkenTempo = balkenZeile(112, "Tempo", FARBE.Rosa)
	local balkenBesch = balkenZeile(138, "Beschleunigung", FARBE.Gelb)
	local balkenLenk = balkenZeile(164, "Wendigkeit", FARBE.Mint)
	local tempoWert = text(rahmen, {
		Position = UDim2.fromOffset(x0, 186),
		Size = UDim2.fromOffset(200, 18),
		Font = SCHRIFT_KLEIN,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTransparency = 0.3,
		ZIndex = 21,
	})

	-- Lackfarben: 12 Punkte in zwei Reihen
	local lackName = text(rahmen, {
		Position = UDim2.fromOffset(x0, 212),
		Size = UDim2.fromOffset(240, 20),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 21,
	})
	local punkte = {}
	for i, eintrag in Fahrzeugtypen.LACKE do
		local spalte = (i - 1) % 6
		local reihe = math.floor((i - 1) / 6)
		local p = neu("TextButton", {
			Name = "Lack" .. i,
			Position = UDim2.fromOffset(x0 + spalte * 48, 238 + reihe * 42),
			Size = UDim2.fromOffset(36, 36),
			BackgroundColor3 = eintrag.farbe,
			AutoButtonColor = true,
			Text = "",
			ZIndex = 21,
		}, rahmen)
		ecken(p)
		kontur(p, FARBE.Weiss, 2)
		p.Activated:Connect(function()
			if karteLack == i then
				return
			end
			karteLack = i
			klang("Klick")
			vorschauBauen()
			karteAktualisieren()
			local id = karteId
			if id and besitzt(id) then
				sende({ aktion = "lack", id = id, lack = i })
			end
		end)
		punkte[i] = p
	end

	local preis = text(rahmen, {
		Position = UDim2.fromOffset(18, KARTE_H - 70),
		Size = UDim2.fromOffset(280, 24),
		Font = SCHRIFT_KLEIN,
		TextScaled = true,
		ZIndex = 21,
	})
	local haupt = knopf(rahmen, "Kaufen", FARBE.Mint, {
		Name = "Haupt",
		Position = UDim2.fromOffset(x0, KARTE_H - 76),
		Size = UDim2.fromOffset(KARTE_B - x0 - 20, 56),
		ZIndex = 21,
	})
	haupt.Activated:Connect(hauptKnopf)

	local zu = knopf(rahmen, "", FARBE.Rosa, {
		Name = "Zu",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 14),
		Size = UDim2.fromOffset(46, 46),
		ZIndex = 23,
	})
	SchliessenX.zeichne(zu, { groesse = 20 })
	zu.Activated:Connect(karteSchliessen)

	karte = rahmen
	karteTeile = {
		vorschau = vp,
		welt = welt,
		kamera = kamera,
		name = name,
		info = info,
		balkenTempo = balkenTempo,
		balkenBesch = balkenBesch,
		balkenLenk = balkenLenk,
		tempoWert = tempoWert,
		lackName = lackName,
		punkte = punkte,
		preis = preis,
		haupt = haupt,
	}
end

local garageSchliessen: () -> () = function() end

local function karteOeffnen(id: string)
	local k = karte
	if not k or not Fahrzeugtypen.get(id) then
		return
	end
	garageSchliessen()
	karteId = id
	karteLack = lackVon(id)
	setzeSkala(k, KARTE_B, KARTE_H)
	k.Visible = true
	aufploppen(k)
	klang("FensterAuf")
	vorschauBauen()
	karteAktualisieren()
end

----------------------------------------------------------------------
-- Garage "Meine Autos"
----------------------------------------------------------------------

local garage: Frame? = nil
local garageListe: ScrollingFrame? = nil
local garageLeer: Frame? = nil
local GARAGE_B, GARAGE_H = 520, 420

local function garageFuellen()
	local liste = garageListe
	local leer = garageLeer
	if not (liste and leer) then
		return
	end
	for _, k in liste:GetChildren() do
		if k:IsA("Frame") then
			k:Destroy()
		end
	end
	local autos = meineAutos()
	leer.Visible = #autos == 0
	local aktiv = spieler:GetAttribute("AutoAktiv")
	for i, id in autos do
		local typ = Fahrzeugtypen.get(id)
		if not typ then
			continue
		end
		local zeile = neu("Frame", {
			Name = id,
			LayoutOrder = i,
			Size = UDim2.new(1, -8, 0, 70),
			BackgroundColor3 = FARBE.Weiss,
			BackgroundTransparency = 0.15,
			ZIndex = 21,
		}, liste)
		ecken(zeile, 16)
		local punkt = neu("Frame", {
			Position = UDim2.fromOffset(12, 15),
			Size = UDim2.fromOffset(40, 40),
			BackgroundColor3 = Fahrzeugtypen.lack(lackVon(id)) or FARBE.Blau,
			ZIndex = 22,
		}, zeile)
		ecken(punkt)
		kontur(punkt, FARBE.Weiss, 3)
		text(zeile, {
			Position = UDim2.fromOffset(62, 10),
			Size = UDim2.new(1, -310, 0, 30),
			Text = typ.name,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 22,
		})
		text(zeile, {
			Position = UDim2.fromOffset(62, 42),
			Size = UDim2.new(1, -310, 0, 18),
			Font = SCHRIFT_KLEIN,
			Text = if aktiv == id
				then "Steht in der Welt bereit"
				else "Höchsttempo " .. tostring(Fahrzeugtypen.kmh(typ.tempo or 0)) .. " km/h",
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTransparency = 0.3,
			ZIndex = 22,
		})
		local farbe = knopf(zeile, "Farbe", FARBE.Lavendel, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -150, 0.5, 0),
			Size = UDim2.fromOffset(92, 44),
			ZIndex = 22,
		})
		farbe.Activated:Connect(function()
			karteOeffnen(id)
		end)
		local holen = knopf(
			zeile,
			if aktiv == id then "Wegstellen" else "Holen",
			if aktiv == id then FARBE.Rosa else FARBE.Mint,
			{
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -12, 0.5, 0),
				Size = UDim2.fromOffset(130, 44),
				ZIndex = 22,
			}
		)
		holen.Activated:Connect(function()
			if spieler:GetAttribute("AutoAktiv") == id then
				sende({ aktion = "wegstellen" })
			else
				sende({ aktion = "holen", id = id })
				garageSchliessen()
			end
		end)
	end
end

local function garageOeffnen()
	local g = garage
	if not g or imLobbyBereich() then
		return
	end
	karteSchliessen()
	garageFuellen()
	setzeSkala(g, GARAGE_B, GARAGE_H)
	g.Visible = true
	aufploppen(g)
	klang("FensterAuf")
end

garageSchliessen = function()
	local g = garage
	if g and g.Visible then
		g.Visible = false
		klang("FensterZu")
	end
end

local function garageUmschalten()
	local g = garage
	if g and g.Visible then
		garageSchliessen()
	else
		garageOeffnen()
	end
end

local function baueGarage(parent: ScreenGui)
	local rahmen = neu("Frame", {
		Name = "Garage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(GARAGE_B, GARAGE_H),
		BackgroundColor3 = FARBE.Creme,
		Visible = false,
		ZIndex = 20,
	}, parent)
	ecken(rahmen, 26)
	kontur(rahmen, FARBE.Weiss, 4)
	neu("UIGradient", { Color = ColorSequence.new(FARBE.Creme, FARBE.CremeUnten), Rotation = 90 }, rahmen)
	neu("UIScale", { Scale = 1 }, rahmen)
	text(rahmen, {
		Position = UDim2.fromOffset(22, 16),
		Size = UDim2.fromOffset(300, 40),
		Text = "🚗 Meine Autos",
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 21,
	})
	local zu = knopf(rahmen, "", FARBE.Rosa, {
		Name = "Zu",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 14),
		Size = UDim2.fromOffset(46, 46),
		ZIndex = 23,
	})
	SchliessenX.zeichne(zu, { groesse = 20 })
	zu.Activated:Connect(garageSchliessen)

	local liste = neu("ScrollingFrame", {
		Name = "Liste",
		Position = UDim2.fromOffset(18, 72),
		Size = UDim2.new(1, -36, 1, -90),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ZIndex = 21,
	}, rahmen)
	neu("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, liste)
	garageListe = liste

	local leer = neu("Frame", {
		Name = "Leer",
		Position = UDim2.fromOffset(18, 90),
		Size = UDim2.new(1, -36, 0, 200),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 21,
	}, rahmen)
	text(leer, {
		Size = UDim2.new(1, 0, 0, 90),
		Font = SCHRIFT_KLEIN,
		TextWrapped = true,
		Text = "Du hast noch kein Auto.\nIm Glibb-Autohaus an der Ringstraße warten 6 Autos auf dich!",
		ZIndex = 22,
	})
	local hin = knopf(leer, "Zum Autohaus", FARBE.Blau, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 110),
		Size = UDim2.fromOffset(230, 54),
		ZIndex = 22,
	})
	hin.Activated:Connect(function()
		pcall(Navi.setzeZiel, { art = "Ort", id = "Autohaus", name = "Autohaus", symbol = "🚗", x = -166.3, z = 96 })
		garageSchliessen()
	end)
	garageLeer = leer
	garage = rahmen
end

----------------------------------------------------------------------
-- Knopf "Meine Autos" oben rechts
----------------------------------------------------------------------

local function baueKnopf(parent: ScreenGui)
	local k = knopf(parent, "🚗 Meine Autos", FARBE.Blau, {
		Name = "MeineAutos",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -RAND, 0, RAND + 52 + 10),
		Size = UDim2.fromOffset(150, 44),
		ZIndex = 5,
	})
	neu("UIScale", { Scale = 1 }, k)
	k.Activated:Connect(garageUmschalten)
	local function sichtbar()
		k.Visible = not imLobbyBereich()
		if not k.Visible then
			garageSchliessen()
			karteSchliessen()
		end
	end
	sichtbar()
	spieler:GetAttributeChangedSignal("Bereich"):Connect(sichtbar)
	local function passen()
		local kamera = Workspace.CurrentCamera
		local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
		local skala = k:FindFirstChildOfClass("UIScale")
		if skala then
			skala.Scale = math.clamp(math.min(vp.X, vp.Y) / 720, 0.7, 1)
		end
	end
	passen()
	local kamera = Workspace.CurrentCamera
	if kamera then
		kamera:GetPropertyChangedSignal("ViewportSize"):Connect(passen)
	end
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

function Autohaus.start()
	remote = ReplicatedStorage:WaitForChild("Remotes"):FindFirstChild("Autohaus") :: RemoteEvent?
	local g = neu("ScreenGui", {
		Name = "JellyAutohaus",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 6,
	}, spieler:WaitForChild("PlayerGui"))
	gui = g
	baueKarte(g)
	baueGarage(g)
	baueKnopf(g)

	ProximityPromptService.PromptTriggered:Connect(function(prompt, wer)
		if wer ~= spieler or not CollectionService:HasTag(prompt, PROMPT_TAG) then
			return
		end
		local id = prompt:GetAttribute("Fahrzeugtyp")
		if type(id) == "string" then
			karteOeffnen(id)
		end
	end)

	UserInputService.InputBegan:Connect(function(eingabe, vomSpiel)
		if vomSpiel then
			return
		end
		if eingabe.KeyCode == Enum.KeyCode.V or eingabe.KeyCode == Enum.KeyCode.DPadUp then
			garageUmschalten()
		end
	end)

	local function neuZeichnen()
		local gg = garage
		if gg and gg.Visible then
			garageFuellen()
		end
		if karteId then
			karteAktualisieren()
		end
	end
	spieler:GetAttributeChangedSignal("Autos"):Connect(neuZeichnen)
	spieler:GetAttributeChangedSignal("AutoAktiv"):Connect(neuZeichnen)
	spieler:GetAttributeChangedSignal("Perlen"):Connect(function()
		if karteId then
			karteAktualisieren()
		end
	end)

	-- Vorschau langsam drehen
	RunService.RenderStepped:Connect(function(dt)
		local m = vorschauModell
		if m and m.Parent then
			vorschauWinkel = (vorschauWinkel + dt * 0.6) % (2 * math.pi)
			pcall(function()
				m:PivotTo(CFrame.Angles(0, vorschauWinkel, 0))
			end)
		end
	end)
end

function Autohaus.istOffen(): boolean
	return (karte ~= nil and karte.Visible) or (garage ~= nil and garage.Visible)
end

return Autohaus
