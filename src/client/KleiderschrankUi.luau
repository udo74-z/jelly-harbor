-- Kleiderschrank-Fenster: Hüte, Frisuren, Brillen, Oberteile, Schuhe, Gelee-Sorten und Gesichter für
-- Perlen kaufen und anziehen. Öffnet mit der Taste K oder dem Knopf "Kleider" oben rechts (unter dem
-- Shop-Knopf). Schließt mit X, Escape oder K.
--
-- Der Client schickt nur Wünsche über das Remote "Kleiderschrank", der Server prüft alles
-- (Kleiderschrank.luau) und antwortet mit dem aktuellen Stand (gekauft, angezogen, Perlen).
-- In der Lobby gibt es den Kleiderschrank nicht (dort wird nichts gespeichert).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Kleidung = require(Shared:WaitForChild("Kleidung"))
local Spielmodus = require(Shared:WaitForChild("Spielmodus"))

local KleiderschrankUi = {}

local spieler = Players.LocalPlayer

local FARBE = {
	Tinte = Color3.fromRGB(62, 70, 118),
	TinteHell = Color3.fromRGB(120, 124, 170),
	Creme = Color3.fromRGB(255, 251, 243),
	Weiss = Color3.fromRGB(255, 255, 255),
	Rosa = Color3.fromRGB(255, 160, 190),
	RosaHell = Color3.fromRGB(255, 220, 232),
	Lavendel = Color3.fromRGB(184, 164, 255),
	Mint = Color3.fromRGB(120, 214, 178),
	MintHell = Color3.fromRGB(212, 246, 230),
	Gold = Color3.fromRGB(255, 200, 70),
	Grau = Color3.fromRGB(214, 210, 228),
}

-- Reiter: die Kleidungs-Kategorien, dann Farbe und Gesicht
local REITER = {}
for _, kat in Kleidung.KATEGORIEN do
	table.insert(REITER, { id = kat, name = Kleidung.KATEGORIE_NAMEN[kat] or kat })
end
table.insert(REITER, { id = "Sorte", name = "Gelee-Farbe" })
table.insert(REITER, { id = "Gesicht", name = "Gesicht" })

local remote: RemoteEvent? = nil
local gui: ScreenGui? = nil
local fenster: Frame? = nil
local liste: ScrollingFrame? = nil
local perlenText: TextLabel? = nil
local reiterKnoepfe: { [string]: TextButton } = {}
local aktiverReiter = REITER[1].id
local stand: any = nil
local offen = false

local function neu(klasse: string, eigenschaften: { [string]: any }, parent: Instance?): any
	local i = Instance.new(klasse)
	for k, v in eigenschaften do
		(i :: any)[k] = v
	end
	if parent then
		i.Parent = parent
	end
	return i
end

local function ecken(parent: Instance, r: number?)
	neu("UICorner", { CornerRadius = UDim.new(0, r or 12) }, parent)
end

local function text(parent: Instance, e: { [string]: any }): TextLabel
	local t = neu("TextLabel", {
		BackgroundTransparency = 1,
		Font = Enum.Font.FredokaOne,
		TextColor3 = FARBE.Tinte,
		TextScaled = true,
		Text = "",
	}, parent)
	for k, v in e do
		(t :: any)[k] = v
	end
	return t
end

local function knopf(parent: Instance, e: { [string]: any }): TextButton
	local k = neu("TextButton", {
		AutoButtonColor = true,
		BorderSizePixel = 0,
		Font = Enum.Font.FredokaOne,
		TextColor3 = FARBE.Weiss,
		TextScaled = true,
	}, parent)
	for kk, v in e do
		(k :: any)[kk] = v
	end
	ecken(k, 10)
	return k
end

local function sende(wunsch: { [string]: any })
	if remote then
		remote:FireServer(wunsch)
	end
end

local function enthaelt(t: { number }?, nr: number): boolean
	return t ~= nil and table.find(t, nr) ~= nil
end

-- Eine Karte in der Liste: Farbfleck, Name, Knopf (Kaufen / Anziehen / Trägst du)
local function karte(
	name: string,
	farben: { Color3 },
	preis: number,
	besitzt: boolean,
	traegt: boolean,
	aktion: () -> ()
)
	local l = liste
	if not l then
		return
	end
	local k = neu("Frame", {
		BackgroundColor3 = if traegt then FARBE.MintHell else FARBE.Weiss,
		BorderSizePixel = 0,
	}, l)
	ecken(k, 14)
	neu("UIStroke", { Color = if traegt then FARBE.Mint else FARBE.Grau, Thickness = 2 }, k)
	-- Farbflecken (Farben des Stücks)
	for i, c in farben do
		if i > 3 then
			break
		end
		local f = neu("Frame", {
			BackgroundColor3 = c,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, (i - (math.min(#farben, 3) + 1) / 2) * 30, 0, 10),
			Size = UDim2.fromOffset(34, 34),
		}, k)
		ecken(f, 17)
		neu("UIStroke", { Color = FARBE.Grau, Thickness = 1 }, f)
	end
	text(k, { Position = UDim2.new(0, 6, 0, 50), Size = UDim2.new(1, -12, 0, 20), Text = name })
	local beschriftung, farbe
	if traegt then
		beschriftung, farbe = "Trägst du", FARBE.Mint
	elseif besitzt then
		beschriftung, farbe = "Anziehen", FARBE.Lavendel
	else
		beschriftung, farbe = (if preis > 0 then preis .. " Perlen" else "Gratis"), FARBE.Rosa
	end
	local b = knopf(k, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8),
		Size = UDim2.new(1, -16, 0, 30),
		BackgroundColor3 = farbe,
		Text = beschriftung,
	})
	b.Activated:Connect(aktion)
end

local function zeichne()
	local l = liste
	if not l then
		return
	end
	for _, kind in l:GetChildren() do
		if kind:IsA("Frame") then
			kind:Destroy()
		end
	end
	for id, b in reiterKnoepfe do
		b.BackgroundColor3 = if id == aktiverReiter then FARBE.Lavendel else FARBE.TinteHell
	end
	if perlenText then
		perlenText.Text = if stand then "Perlen: " .. tostring(stand.perlen) else "lädt ..."
	end
	if not stand then
		return
	end

	if aktiverReiter == "Sorte" then
		for _, s in Kleidung.SORTEN do
			local besitzt = enthaelt(stand.sorte, s.nr)
			-- "Mein Avatar": Hautfarbe des eigenen Roblox-Avatars (setzt der Server als Attribut)
			local avatarFarbe = spieler:GetAttribute("AvatarFarbe")
			local farbe = s.farbe
				or (if typeof(avatarFarbe) == "Color3" then avatarFarbe else Color3.fromRGB(64, 140, 255))
			karte(s.name, { farbe }, s.preis, besitzt, stand.traegtSorte == s.nr, function()
				sende({ aktion = if besitzt then "anziehen" else "kaufen", art = "Sorte", nr = s.nr })
			end)
		end
		return
	end
	if aktiverReiter == "Gesicht" then
		for _, g in Kleidung.GESICHTER do
			local besitzt = enthaelt(stand.gesicht, g.nr)
			karte(g.name, { Color3.fromRGB(255, 255, 255) }, g.preis, besitzt, stand.traegtGesicht == g.nr, function()
				sende({ aktion = if besitzt then "anziehen" else "kaufen", art = "Gesicht", nr = g.nr })
			end)
		end
		return
	end

	-- Kleidung einer Kategorie, vorneweg "Nichts" (ausziehen)
	local kat = aktiverReiter
	local traegtNr = stand.traegt and stand.traegt[kat]
	karte("Nichts", { FARBE.Grau }, 0, true, traegtNr == nil, function()
		sende({ aktion = "ausziehen", kat = kat })
	end)
	for _, s in Kleidung.STUECKE do
		if s.kat == kat then
			local farben, gesehen = {}, {}
			for _, t in s.teile do
				if not gesehen[t.farbe] then
					gesehen[t.farbe] = true
					table.insert(farben, Kleidung.farbe(t.farbe))
				end
			end
			local besitzt = enthaelt(stand.kleid, s.nr)
			karte(s.name, farben, s.preis, besitzt, traegtNr == s.nr, function()
				sende({ aktion = if besitzt then "anziehen" else "kaufen", art = "Kleid", nr = s.nr })
			end)
		end
	end
end

local function baue()
	local g = neu("ScreenGui", {
		Name = "Kleiderschrank",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 20,
	}, spieler:WaitForChild("PlayerGui"))
	gui = g

	-- Knopf oben rechts, unter Shop-Knopf und Turbo-Anzeige (Hud.luau: 16..68 und 78..108)
	local k = knopf(g, {
		Name = "KleiderKnopf",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 118),
		Size = UDim2.fromOffset(150, 40),
		BackgroundColor3 = FARBE.Rosa,
		Text = "👕 Kleider (K)",
	})
	k.Activated:Connect(function()
		KleiderschrankUi.umschalten()
	end)

	local f = neu("Frame", {
		Name = "Fenster",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.9, 0, 0.82, 0),
		BackgroundColor3 = FARBE.Creme,
		BorderSizePixel = 0,
		Visible = false,
	}, g)
	neu("UISizeConstraint", { MaxSize = Vector2.new(820, 560) }, f)
	ecken(f, 22)
	neu("UIStroke", { Color = FARBE.Lavendel, Thickness = 4 }, f)
	fenster = f

	text(f, {
		Position = UDim2.fromOffset(20, 12),
		Size = UDim2.new(0.5, -20, 0, 38),
		Text = "Kleiderschrank",
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	perlenText = text(f, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -70, 0, 18),
		Size = UDim2.fromOffset(200, 28),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color3.fromRGB(210, 150, 30),
	})
	local zu = knopf(f, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 12),
		Size = UDim2.fromOffset(42, 42),
		BackgroundColor3 = FARBE.Rosa,
		Text = "X",
	})
	zu.Activated:Connect(function()
		KleiderschrankUi.schliessen()
	end)

	-- Reiter links
	local reiter = neu("ScrollingFrame", {
		Position = UDim2.fromOffset(14, 62),
		Size = UDim2.new(0, 190, 1, -76),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, f)
	neu("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, reiter)
	for i, r in REITER do
		local b = knopf(reiter, {
			LayoutOrder = i,
			Size = UDim2.new(1, -8, 0, 36),
			BackgroundColor3 = FARBE.TinteHell,
			Text = r.name,
		})
		reiterKnoepfe[r.id] = b
		b.Activated:Connect(function()
			aktiverReiter = r.id
			zeichne()
		end)
	end

	-- Karten rechts
	local l = neu("ScrollingFrame", {
		Position = UDim2.fromOffset(214, 62),
		Size = UDim2.new(1, -228, 1, -76),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, f)
	neu("UIGridLayout", {
		CellSize = UDim2.fromOffset(140, 122),
		CellPadding = UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, l)
	neu("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4) }, l)
	liste = l
end

function KleiderschrankUi.istOffen(): boolean
	return offen
end

function KleiderschrankUi.oeffnen()
	if not fenster then
		return
	end
	offen = true
	fenster.Visible = true
	sende({ aktion = "zeigen" })
	zeichne()
end

function KleiderschrankUi.schliessen()
	offen = false
	if fenster then
		fenster.Visible = false
	end
end

function KleiderschrankUi.umschalten()
	if offen then
		KleiderschrankUi.schliessen()
	else
		KleiderschrankUi.oeffnen()
	end
end

function KleiderschrankUi.start()
	if Spielmodus.get() == "Lobby" then
		return -- in der Lobby wird nichts gekauft
	end
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local r = remotes:WaitForChild("Kleiderschrank", 20)
	if not r or not r:IsA("RemoteEvent") then
		warn("[Kleiderschrank] Remote fehlt")
		return
	end
	remote = r
	baue()
	r.OnClientEvent:Connect(function(neuerStand)
		if type(neuerStand) == "table" then
			stand = neuerStand
			if offen then
				zeichne()
			end
		end
	end)
	UserInputService.InputBegan:Connect(function(eingabe, verarbeitet)
		if verarbeitet or UserInputService:GetFocusedTextBox() then
			return
		end
		if eingabe.KeyCode == Enum.KeyCode.K then
			KleiderschrankUi.umschalten()
		elseif eingabe.KeyCode == Enum.KeyCode.Escape and offen then
			KleiderschrankUi.schliessen()
		end
	end)
end

return KleiderschrankUi
