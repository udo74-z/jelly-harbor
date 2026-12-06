-- Leckereien (Bildschirm-Teil): Cocktailkarte und Eiskarte zum Bestellen. Server: src/server/Leckereien.luau.
--
-- Am Prompt der Cocktailbar oder der Eisdiele schickt der Server "Karte" mit dem Stand (Remote "Leckerei").
-- Dann zeigt dieser Bildschirm die passende Karte aus Config.Cocktails bzw. Config.Eis mit Preis und
-- Beschreibung. Ein Klick bestellt ("Bestellen", Stand, id), ✕ schließt.
-- Wer sich von der Bar entfernt, sieht die Karte nicht mehr.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)

local SchliessenX = require(script.Parent.SchliessenX)

local Leckereien = {}

-- Stand -> Config-Abschnitt, Titel und Randfarbe
local STAENDE = {
	Cocktailbar = { config = "Cocktails", titel = "🍹 Saftbar (alkoholfrei)", rand = Color3.fromRGB(255, 150, 90) },
	Eisdiele = { config = "Eis", titel = "🍦 Eiskarte", rand = Color3.fromRGB(255, 140, 170) },
}

local SCHRIFT = Enum.Font.FredokaOne
local FARBE = {
	Flaeche = Color3.fromRGB(255, 250, 236),
	Tinte = Color3.fromRGB(52, 58, 92),
	KnopfText = Color3.fromRGB(255, 255, 255),
	Zu = Color3.fromRGB(240, 150, 140),
}
local WEG_ABSTAND = 16 -- so weit weg von der Stelle, an der die Karte aufging, schließt sie sich

local spieler = Players.LocalPlayer
local remote: RemoteEvent? = nil
local kaesten: { [string]: Frame } = {}
local offenBei: Vector3? = nil
local gestartet = false

local function karte(stand: string): { any }
	local c = (Config :: any)[STAENDE[stand].config]
	return if type(c) == "table" and type(c.Karte) == "table" then c.Karte else {}
end

local function wurzelPos(): Vector3?
	local f = spieler.Character
	local w = f and f:FindFirstChild("HumanoidRootPart")
	return if w and w:IsA("BasePart") then w.Position else nil
end

local function schliessen()
	offenBei = nil
	for _, k in kaesten do
		k.Visible = false
	end
end

local function oeffnen(stand: any)
	local k = kaesten[stand]
	if not k then
		return
	end
	schliessen()
	offenBei = wurzelPos()
	k.Visible = true
end

local function baueKarte(g: ScreenGui, stand: string)
	local info = STAENDE[stand]
	local k = Instance.new("Frame")
	k.Name = stand
	k.AnchorPoint = Vector2.new(0.5, 0.5)
	k.Position = UDim2.fromScale(0.5, 0.5)
	k.Size = UDim2.fromOffset(330, 60)
	k.AutomaticSize = Enum.AutomaticSize.Y
	k.BackgroundColor3 = FARBE.Flaeche
	k.BorderSizePixel = 0
	k.Visible = false
	k.Parent = g
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0, 16)
	ecke.Parent = k
	local rand = Instance.new("UIStroke")
	rand.Color = info.rand
	rand.Thickness = 3
	rand.Parent = k
	local abstand = Instance.new("UIPadding")
	for _, seite in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(abstand :: any)[seite] = UDim.new(0, 10)
	end
	abstand.Parent = k
	local liste = Instance.new("UIListLayout")
	liste.FillDirection = Enum.FillDirection.Vertical
	liste.HorizontalAlignment = Enum.HorizontalAlignment.Center
	liste.Padding = UDim.new(0, 6)
	liste.SortOrder = Enum.SortOrder.LayoutOrder
	liste.Parent = k
	local titel = Instance.new("TextLabel")
	titel.Name = "Titel"
	titel.Size = UDim2.new(1, 0, 0, 28)
	titel.BackgroundTransparency = 1
	titel.Font = SCHRIFT
	titel.TextSize = 22
	titel.TextColor3 = FARBE.Tinte
	titel.Text = info.titel
	titel.LayoutOrder = 0
	titel.Parent = k
	local zu = Instance.new("TextButton")
	zu.Name = "Zu"
	zu.AnchorPoint = Vector2.new(1, 0)
	zu.Position = UDim2.new(1, 0, 0, 0)
	zu.Size = UDim2.fromOffset(30, 30)
	zu.BackgroundColor3 = FARBE.Zu
	zu.BorderSizePixel = 0
	zu.Font = SCHRIFT
	zu.TextSize = 18
	zu.TextColor3 = FARBE.KnopfText
	zu.Text = ""
	local zuEcke = Instance.new("UICorner")
	zuEcke.CornerRadius = UDim.new(1, 0)
	zuEcke.Parent = zu
	zu.Parent = titel
	SchliessenX.zeichne(zu, { groesse = 13 })
	zu.Activated:Connect(schliessen)
	for i, c in karte(stand) do
		local b = Instance.new("TextButton")
		b.Name = "Eintrag_" .. tostring(c.id)
		b.Size = UDim2.new(1, 0, 0, 48)
		b.BackgroundColor3 = c.farbe
		b.BorderSizePixel = 0
		b.AutoButtonColor = true
		b.Font = SCHRIFT
		b.TextSize = 17
		b.RichText = true
		local hell = c.farbe.R * 0.3 + c.farbe.G * 0.59 + c.farbe.B * 0.11 > 0.7
		b.TextColor3 = if hell then FARBE.Tinte else FARBE.KnopfText
		b.Text = string.format('%s  ·  %d 💎<br/><font size="13">%s</font>', c.name, c.preis, c.text)
		b.LayoutOrder = i
		local e = Instance.new("UICorner")
		e.CornerRadius = UDim.new(0, 12)
		e.Parent = b
		b.Parent = k
		b.Activated:Connect(function()
			if remote then
				remote:FireServer("Bestellen", stand, c.id)
			end
			schliessen()
		end)
	end
	kaesten[stand] = k
end

function Leckereien.start()
	if gestartet then
		return
	end
	gestartet = true
	local g = Instance.new("ScreenGui")
	g.Name = "JellyLeckereien"
	g.ResetOnSpawn = false
	g.DisplayOrder = 3
	for stand in STAENDE do
		baueKarte(g, stand)
	end
	g.Parent = spieler:WaitForChild("PlayerGui")
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes")
		local r = remotes:WaitForChild("Leckerei", 30)
		if r and r:IsA("RemoteEvent") then
			remote = r
			r.OnClientEvent:Connect(function(art, stand)
				if art == "Karte" then
					oeffnen(stand)
				end
			end)
		end
	end)
	RunService.Heartbeat:Connect(function()
		if offenBei then
			local p = wurzelPos()
			if not p or (p - offenBei).Magnitude > WEG_ABSTAND then
				schliessen()
			end
		end
	end)
end

return Leckereien
