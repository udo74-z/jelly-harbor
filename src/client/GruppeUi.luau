-- Gruppen-Fenster: Freunde auf dem Server einladen und Jobs zusammen machen (Server: src/server/Gruppe.luau)
--
--   * Runder Knopf "🤝" oben rechts (links neben dem Zuhause-Knopf): öffnet das Fenster
--   * Fenster: wer in der Gruppe ist (mit "Hinführen" zu ihm), alle anderen Spieler mit "Einladen",
--     unten "Gruppe verlassen"
--   * Karte oben in der Mitte: Einladung ("Annehmen" / "Nein") und Mitmachen-Hinweis ("Hinführen")
--   * Über den Köpfen der Gruppenmitglieder schwebt ein kleines 🤝 (nur auf diesem Bildschirm)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Weltkarte = require(Shared:WaitForChild("Weltkarte"))
local Klaenge = require(script.Parent.Klaenge)
local Navi = require(script.Parent.Navi)
local SchliessenX = require(script.Parent.SchliessenX)

local GruppeUi = {}

local spieler = Players.LocalPlayer
local RAND = 16 -- wie Hud.luau
local SHOP_BREITE = 150 -- Shop-Knopf (Hud.luau)
local KNOPF = 52 -- wie der Zuhause-Knopf
local BREITE = 360
local KARTE_ZEIT = 30 -- Sekunden: so lange bleibt eine Einladung sichtbar
local MITMACHEN_ZEIT = 14 -- Sekunden: so lange bleibt der Mitmachen-Hinweis sichtbar
local SCHRIFT = Enum.Font.FredokaOne
local SCHRIFT_KLEIN = Enum.Font.GothamBold

local FARBE = {
	Flaeche = Color3.fromRGB(255, 251, 243),
	Rand = Color3.fromRGB(190, 170, 255),
	Tinte = Color3.fromRGB(62, 70, 118),
	Grau = Color3.fromRGB(120, 126, 160),
	Mint = Color3.fromRGB(140, 222, 190),
	MintDunkel = Color3.fromRGB(70, 170, 135),
	Rosa = Color3.fromRGB(255, 190, 210),
	Lila = Color3.fromRGB(206, 190, 255),
	Zeile = Color3.fromRGB(240, 236, 252),
	Weiss = Color3.fromRGB(255, 255, 255),
	Knopf = Color3.fromRGB(255, 226, 150),
}

-- Die Jobs mit Namen (wie Karte.luau)
local JOB_TITEL = {
	Kurier = "Bauch-Kurier",
	Kisten = "Kisten-Schicht",
	Beeren = "Beeren-Ernte",
	Zeitung = "Zeitungsrunde",
	Holz = "Holzfäller",
	Fisch = "Angeln",
	Liefer = "Gelee-Lieferjob",
	Erz = "Bergwerk",
}

local remote: RemoteEvent? = nil
local gui: ScreenGui? = nil
local knopf: TextButton? = nil
local knopfSkala: UIScale? = nil
local zahlSchild: TextLabel? = nil
local fenster: Frame? = nil
local fensterSkala: UIScale? = nil
local liste: ScrollingFrame? = nil
local verlassenKnopf: TextButton? = nil
local karte: Frame? = nil
local karteNr = 0
local schilder: { [Player]: BillboardGui } = {}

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

local function name(p: Player): string
	return if p.DisplayName ~= "" then p.DisplayName else p.Name
end

local function meineGruppe(): number?
	local id = spieler:GetAttribute("GruppeId")
	return if typeof(id) == "number" then id else nil
end

local function mitglieder(): { Player }
	local id = meineGruppe()
	local l = {}
	if not id then
		return l
	end
	for _, p in Players:GetPlayers() do
		if p ~= spieler and p:GetAttribute("GruppeId") == id then
			table.insert(l, p)
		end
	end
	table.sort(l, function(a, b)
		return name(a) < name(b)
	end)
	return l
end

local function senden(...: any)
	local r = remote
	if r then
		r:FireServer(...)
	end
end

local function textKnopf(parent: Instance, text: string, farbe: Color3, breite: number, hoehe: number): TextButton
	local k = neu("TextButton", {
		Size = UDim2.fromOffset(breite, hoehe),
		BackgroundColor3 = farbe,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = SCHRIFT,
		TextSize = 16,
		TextColor3 = FARBE.Tinte,
		Text = text,
	}, parent)
	ecken(k, 12)
	kontur(k, FARBE.Weiss, 2)
	return k
end

-- Navigation zu einem Gruppenmitglied (dorthin, wo es gerade steht)
local function hinZu(p: Player)
	local figur = p.Character
	local wurzel = figur and figur:FindFirstChild("HumanoidRootPart")
	if not wurzel or not wurzel:IsA("BasePart") then
		Klaenge.spiele("Klick")
		return
	end
	local pos = wurzel.Position
	pcall(Navi.setzeZiel, { art = "Punkt", name = name(p), symbol = "🤝", x = pos.X, z = pos.Z })
end

-- Navigation zum Ort eines Jobs (Weltkarte.Orte mit job = art)
local function hinZumJob(art: string)
	for _, ort in Weltkarte.Orte do
		if ort.job == art then
			pcall(Navi.setzeZiel, {
				art = "Job",
				id = art,
				name = ort.name,
				symbol = ort.symbol,
				x = ort.x,
				z = ort.z,
			})
			return
		end
	end
end

-- Abschnitt: Fenster -----------------------------------------------------------------------------

local function zeile(parent: Instance, reihe: number, text: string, knopfText: string?, beiKnopf: (() -> ())?)
	local z = neu("Frame", {
		Name = "Zeile",
		LayoutOrder = reihe,
		Size = UDim2.new(1, -8, 0, 40),
		BackgroundColor3 = FARBE.Zeile,
		BorderSizePixel = 0,
	}, parent)
	ecken(z, 10)
	neu("TextLabel", {
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -140, 1, 0),
		BackgroundTransparency = 1,
		Font = SCHRIFT,
		TextSize = 17,
		TextColor3 = FARBE.Tinte,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = text,
	}, z)
	if knopfText and beiKnopf then
		local k = textKnopf(z, knopfText, FARBE.Mint, 112, 30)
		k.AnchorPoint = Vector2.new(1, 0.5)
		k.Position = UDim2.new(1, -6, 0.5, 0)
		k.TextSize = 15
		k.Activated:Connect(function()
			Klaenge.spiele("Klick")
			beiKnopf()
		end)
	end
end

local function ueberschrift(parent: Instance, reihe: number, text: string)
	neu("TextLabel", {
		LayoutOrder = reihe,
		Size = UDim2.new(1, -8, 0, 24),
		BackgroundTransparency = 1,
		Font = SCHRIFT,
		TextSize = 16,
		TextColor3 = FARBE.Grau,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = text,
	}, parent)
end

local function hinweis(parent: Instance, reihe: number, text: string)
	neu("TextLabel", {
		LayoutOrder = reihe,
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = SCHRIFT_KLEIN,
		TextSize = 14,
		TextWrapped = true,
		TextColor3 = FARBE.Grau,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = text,
	}, parent)
end

local function fuelleListe()
	local l = liste
	if not l then
		return
	end
	for _, kind in l:GetChildren() do
		if not kind:IsA("UIListLayout") then
			kind:Destroy()
		end
	end
	local reihe = 0
	local function naechste(): number
		reihe += 1
		return reihe
	end
	local drin = mitglieder()
	local id = meineGruppe()
	if id then
		ueberschrift(l, naechste(), "In Deiner Gruppe")
		zeile(l, naechste(), "⭐ " .. name(spieler) .. " (Du)")
		for _, p in drin do
			local job = p:GetAttribute("JobArt")
			local titel = if typeof(job) == "string" then JOB_TITEL[job] else nil
			zeile(l, naechste(), name(p) .. (if titel then " - " .. titel else ""), "📍 Hinführen", function()
				hinZu(p)
			end)
		end
	else
		hinweis(l, naechste(), "Du bist noch in keiner Gruppe. Lade jemanden ein!")
	end
	local andere = {}
	for _, p in Players:GetPlayers() do
		if p ~= spieler and not (id and p:GetAttribute("GruppeId") == id) then
			table.insert(andere, p)
		end
	end
	table.sort(andere, function(a, b)
		return name(a) < name(b)
	end)
	ueberschrift(l, naechste(), "Spieler auf diesem Server")
	if #andere == 0 then
		hinweis(l, naechste(), "Gerade ist niemand sonst hier. Lade Deine Freunde über Roblox ins Spiel ein!")
	end
	for _, p in andere do
		local schon = typeof(p:GetAttribute("GruppeId")) == "number"
		zeile(l, naechste(), name(p) .. (if schon then " (in einer Gruppe)" else ""), "Einladen", function()
			senden("Einladen", p.UserId)
		end)
	end
	hinweis(
		l,
		naechste(),
		"Macht Ihr denselben Job, teilt Ihr den Lohn und bekommt 10 % Teambonus. Am markierten Baum und an der Erzader könnt Ihr mithacken, im Gelee-Express mitfahren und Kisten ausliefern."
	)
	local v = verlassenKnopf
	if v then
		v.Visible = id ~= nil
	end
end

local function zeigeFenster(an: boolean)
	local f = fenster
	if not f then
		return
	end
	f.Visible = an
	if an then
		local s = fensterSkala
		if s then
			s.Scale = skalaWert()
		end
		fuelleListe()
	end
end

local function baueFenster(parent: ScreenGui)
	local f = neu("Frame", {
		Name = "GruppeFenster",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(BREITE, 420),
		BackgroundColor3 = FARBE.Flaeche,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 20,
	}, parent)
	ecken(f, 22)
	kontur(f, FARBE.Rand, 4)
	fensterSkala = neu("UIScale", {}, f)
	neu("TextLabel", {
		Position = UDim2.fromOffset(18, 10),
		Size = UDim2.new(1, -80, 0, 38),
		BackgroundTransparency = 1,
		Font = SCHRIFT,
		TextSize = 26,
		TextColor3 = FARBE.Tinte,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "🤝 Gruppe",
	}, f)
	local zu = neu("TextButton", {
		Name = "Schliessen",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12),
		Size = UDim2.fromOffset(36, 36),
		BackgroundColor3 = FARBE.Rosa,
		BorderSizePixel = 0,
		Text = "",
	}, f)
	ecken(zu)
	SchliessenX.zeichne(zu, { groesse = 16 })
	zu.Activated:Connect(function()
		Klaenge.spiele("Klick")
		zeigeFenster(false)
	end)
	local l = neu("ScrollingFrame", {
		Position = UDim2.fromOffset(14, 56),
		Size = UDim2.new(1, -28, 1, -118),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, f)
	neu("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, l)
	liste = l
	local v = textKnopf(f, "Gruppe verlassen", FARBE.Rosa, 180, 38)
	v.AnchorPoint = Vector2.new(0.5, 1)
	v.Position = UDim2.new(0.5, 0, 1, -12)
	v.Activated:Connect(function()
		Klaenge.spiele("Klick")
		senden("Verlassen")
	end)
	verlassenKnopf = v
	fenster = f
end

-- Abschnitt: Karte für Einladung und Mitmachen ---------------------------------------------------

local function karteWeg()
	local k = karte
	karte = nil
	if k then
		k:Destroy()
	end
end

-- Zeigt eine Karte oben in der Mitte mit Text und bis zu zwei Knöpfen
local function zeigeKarte(text: string, knoepfe: { { text: string, farbe: Color3, fn: () -> () } }, dauer: number)
	local g = gui
	if not g then
		return
	end
	karteWeg()
	karteNr += 1
	local nr = karteNr
	local k = neu("Frame", {
		Name = "GruppeKarte",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 96),
		Size = UDim2.fromOffset(380, 108),
		BackgroundColor3 = FARBE.Flaeche,
		BorderSizePixel = 0,
		ZIndex = 25,
	}, g)
	ecken(k, 18)
	kontur(k, FARBE.Rand, 3)
	neu("UIScale", { Scale = skalaWert() }, k)
	neu("TextLabel", {
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -28, 0, 48),
		BackgroundTransparency = 1,
		Font = SCHRIFT,
		TextSize = 18,
		TextWrapped = true,
		TextColor3 = FARBE.Tinte,
		Text = text,
	}, k)
	local reihe = neu("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.new(1, -28, 0, 36),
		BackgroundTransparency = 1,
	}, k)
	neu("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 12),
	}, reihe)
	for _, kn in knoepfe do
		local b = textKnopf(reihe, kn.text, kn.farbe, 140, 36)
		b.Activated:Connect(function()
			Klaenge.spiele("Klick")
			karteWeg()
			kn.fn()
		end)
	end
	karte = k
	task.delay(dauer, function()
		if karteNr == nr then
			karteWeg()
		end
	end)
end

local function einladung(userId: number, vonName: string)
	Klaenge.spiele("Klick")
	zeigeKarte("🤝 " .. vonName .. " lädt Dich in eine Gruppe ein. Zusammen jobben?", {
		{
			text = "Annehmen",
			farbe = FARBE.Mint,
			fn = function()
				senden("Annehmen", userId)
			end,
		},
		{
			text = "Nein",
			farbe = FARBE.Rosa,
			fn = function()
				senden("Ablehnen", userId)
			end,
		},
	}, KARTE_ZEIT)
end

local function mitmachen(vonName: string, art: string)
	local titel = JOB_TITEL[art] or "einen Job"
	zeigeKarte("🤝 " .. vonName .. " macht jetzt " .. titel .. ". Mitmachen?", {
		{
			text = "📍 Hinführen",
			farbe = FARBE.Mint,
			fn = function()
				hinZumJob(art)
			end,
		},
		{ text = "Später", farbe = FARBE.Lila, fn = function() end },
	}, MITMACHEN_ZEIT)
end

-- Abschnitt: Knopf und Schilder ------------------------------------------------------------------

local function platzieren()
	local k, s = knopf, knopfSkala
	if not k or not s then
		return
	end
	local w = skalaWert()
	s.Scale = w
	-- links neben dem Zuhause-Knopf (der liegt links neben dem Shop-Knopf)
	k.Position = UDim2.new(1, -RAND - math.floor((SHOP_BREITE + 10 + KNOPF + 10) * w + 0.5), 0, RAND)
end

local function aktualisiere()
	local n = #mitglieder()
	local z = zahlSchild
	if z then
		z.Visible = n > 0
		z.Text = tostring(n + 1)
	end
	if fenster and fenster.Visible then
		fuelleListe()
	end
end

-- Kleines 🤝 über den Köpfen der Gruppenmitglieder (BillboardGui nur auf diesem Bildschirm)
local function schilderPruefen()
	local g = gui
	if not g then
		return
	end
	local id = meineGruppe()
	local soll: { [Player]: BasePart } = {}
	if id then
		for _, p in mitglieder() do
			local figur = p.Character
			local kopf = figur and figur:FindFirstChild("Head")
			if kopf and kopf:IsA("BasePart") then
				soll[p] = kopf
			end
		end
	end
	for p, schild in schilder do
		if not soll[p] then
			schild:Destroy()
			schilder[p] = nil
		end
	end
	for p, kopf in soll do
		local schild = schilder[p]
		if not schild then
			schild = neu("BillboardGui", {
				Name = "GruppeSchild",
				Size = UDim2.fromOffset(34, 34),
				StudsOffset = Vector3.new(0, 3.4, 0),
				AlwaysOnTop = true,
				MaxDistance = 400,
				ResetOnSpawn = false,
			}, g)
			neu("TextLabel", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				TextScaled = true,
				Font = SCHRIFT,
				Text = "🤝",
			}, schild)
			schilder[p] = schild
		end
		local s = schild :: BillboardGui
		if s.Adornee ~= kopf then
			s.Adornee = kopf
		end
	end
end

local function baueKnopf(parent: ScreenGui)
	local k = neu("TextButton", {
		Name = "GruppeKnopf",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(KNOPF, KNOPF),
		BackgroundColor3 = FARBE.Knopf,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = SCHRIFT,
		TextScaled = true,
		Text = "🤝",
	}, parent)
	ecken(k, 18)
	kontur(k, FARBE.Weiss, 3)
	local polster = neu("UIPadding", {}, k)
	for _, seite in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(polster :: any)[seite] = UDim.new(0, 9)
	end
	knopfSkala = neu("UIScale", {}, k)
	-- Zahl der Glibbs in der Gruppe, unten rechts am Knopf
	local z = neu("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, 0, 1, 0),
		Size = UDim2.fromOffset(22, 22),
		BackgroundColor3 = FARBE.MintDunkel,
		BorderSizePixel = 0,
		Font = SCHRIFT,
		TextSize = 14,
		TextColor3 = FARBE.Weiss,
		Text = "",
		Visible = false,
	}, k)
	ecken(z)
	zahlSchild = z
	k.Activated:Connect(function()
		Klaenge.spiele("Klick")
		zeigeFenster(not (fenster and fenster.Visible))
	end)
	knopf = k
end

function GruppeUi.start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local r = remotes:WaitForChild("Gruppe", 5)
	if not r or not r:IsA("RemoteEvent") then
		return -- ohne Server-Teil (z. B. in der Lobby) gibt es keine Gruppen
	end
	remote = r
	local playerGui = spieler:WaitForChild("PlayerGui")
	local g = neu("ScreenGui", {
		Name = "JellyGruppe",
		ResetOnSpawn = false,
		DisplayOrder = 2,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)
	gui = g
	baueKnopf(g)
	baueFenster(g)
	platzieren()
	local kamera = Workspace.CurrentCamera
	if kamera then
		kamera:GetPropertyChangedSignal("ViewportSize"):Connect(platzieren)
	end

	r.OnClientEvent:Connect(function(art: any, userId: any, vonName: any, job: any)
		if art == "Einladung" and typeof(userId) == "number" and typeof(vonName) == "string" then
			einladung(userId, vonName)
		elseif art == "Mitmachen" and typeof(vonName) == "string" and typeof(job) == "string" then
			mitmachen(vonName, job)
		end
	end)

	local function spielerDa(p: Player)
		p:GetAttributeChangedSignal("GruppeId"):Connect(aktualisiere)
		p:GetAttributeChangedSignal("JobArt"):Connect(aktualisiere)
		aktualisiere()
	end
	Players.PlayerAdded:Connect(spielerDa)
	Players.PlayerRemoving:Connect(function(p)
		local schild = schilder[p]
		if schild then
			schild:Destroy()
			schilder[p] = nil
		end
		task.defer(aktualisiere)
	end)
	for _, p in Players:GetPlayers() do
		spielerDa(p)
	end
	task.spawn(function()
		while g.Parent do
			pcall(schilderPruefen)
			task.wait(0.5)
		end
	end)
end

-- Nur für Tests
GruppeUi._intern = {
	zeigeFenster = zeigeFenster,
	fuelleListe = fuelleListe,
	einladung = einladung,
	mitmachen = mitmachen,
}

return GruppeUi
