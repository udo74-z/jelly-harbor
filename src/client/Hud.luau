-- Bildschirmanzeige: Perlen, aktueller Job-Hinweis, kurze Meldungen und Zielmarkierung.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Hud = {}

local spieler = Players.LocalPlayer

local BLAU = Color3.fromRGB(64, 140, 255)
local DUNKEL = Color3.fromRGB(28, 36, 64)

local function ecken(gui: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = gui
end

local function text(parent: Instance, props): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = Color3.fromRGB(255, 255, 255)
	l.TextScaled = true
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

local gui: ScreenGui
local perlenText: TextLabel
local hinweisRahmen: Frame
local hinweisText: TextLabel
local meldungText: TextLabel
local meldungZaehler = 0

local zielMarke: BillboardGui? = nil
local zielLeuchten: Highlight? = nil
local zielText: TextLabel? = nil
local zielTeil: BasePart? = nil

local function aktualisierePerlen()
	local n = spieler:GetAttribute("Perlen")
	perlenText.Text = string.format("%d Perlen", tonumber(n) or 0)
end

local function aktualisiereHinweis()
	local h = spieler:GetAttribute("JobHinweis")
	if typeof(h) == "string" and h ~= "" then
		hinweisText.Text = h
		hinweisRahmen.Visible = true
	else
		hinweisRahmen.Visible = false
	end
end

local function findeBriefkasten(nr: number): BasePart?
	local welt = Workspace:FindFirstChild("Welt")
	local haeuser = welt and welt:FindFirstChild("Haeuser")
	if not haeuser then
		return nil
	end
	for _, d in haeuser:GetDescendants() do
		if d.Name == "Briefkasten" and d:IsA("BasePart") and d:GetAttribute("HausNr") == nr then
			return d
		end
	end
	return nil
end

local function aktualisiereZiel()
	if zielMarke then
		zielMarke:Destroy()
		zielMarke = nil
	end
	if zielLeuchten then
		zielLeuchten:Destroy()
		zielLeuchten = nil
	end
	zielText = nil
	zielTeil = nil

	local nr = spieler:GetAttribute("JobZiel")
	if typeof(nr) ~= "number" then
		return
	end
	local kasten = findeBriefkasten(nr)
	if not kasten then
		return
	end
	zielTeil = kasten

	local marke = Instance.new("BillboardGui")
	marke.Name = "Zielmarke"
	marke.Adornee = kasten
	marke.AlwaysOnTop = true
	marke.Size = UDim2.fromOffset(180, 56)
	marke.StudsOffset = Vector3.new(0, 5, 0)
	marke.LightInfluence = 0

	local rahmen = Instance.new("Frame")
	rahmen.Size = UDim2.fromScale(1, 1)
	rahmen.BackgroundColor3 = BLAU
	rahmen.BackgroundTransparency = 0.1
	rahmen.Parent = marke
	ecken(rahmen, 12)
	zielText = text(rahmen, {
		Size = UDim2.new(1, -12, 1, -8),
		Position = UDim2.fromOffset(6, 4),
		Text = "Haus Nr. " .. nr,
	})
	marke.Parent = gui
	zielMarke = marke

	local leuchten = Instance.new("Highlight")
	leuchten.FillColor = Color3.fromRGB(255, 230, 120)
	leuchten.OutlineColor = Color3.fromRGB(255, 255, 255)
	leuchten.FillTransparency = 0.3
	leuchten.Adornee = kasten
	leuchten.Parent = Workspace.CurrentCamera -- nur auf dem eigenen Bildschirm sichtbar
	zielLeuchten = leuchten
end

function Hud.meldung(nachricht: string)
	meldungZaehler += 1
	local nummer = meldungZaehler
	meldungText.Text = nachricht
	meldungText.TextTransparency = 0
	meldungText.TextStrokeTransparency = 0.2
	meldungText.Position = UDim2.new(0.5, 0, 0.78, 10)
	TweenService:Create(meldungText, TweenInfo.new(0.25, Enum.EasingStyle.Back), {
		Position = UDim2.new(0.5, 0, 0.78, 0),
	}):Play()

	task.delay(3.5, function()
		if meldungZaehler == nummer then
			TweenService:Create(meldungText, TweenInfo.new(0.6), {
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			}):Play()
		end
	end)
end

function Hud.start()
	gui = Instance.new("ScreenGui")
	gui.Name = "JellyHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.Parent = spieler:WaitForChild("PlayerGui")

	-- Perlen oben links
	local perlenRahmen = Instance.new("Frame")
	perlenRahmen.Size = UDim2.fromOffset(190, 46)
	perlenRahmen.Position = UDim2.fromOffset(16, 16)
	perlenRahmen.BackgroundColor3 = DUNKEL
	perlenRahmen.BackgroundTransparency = 0.2
	perlenRahmen.Parent = gui
	ecken(perlenRahmen, 14)

	local perle = Instance.new("Frame")
	perle.Size = UDim2.fromOffset(28, 28)
	perle.Position = UDim2.fromOffset(10, 9)
	perle.BackgroundColor3 = Color3.fromRGB(235, 245, 255)
	perle.Parent = perlenRahmen
	ecken(perle, 14)

	perlenText = text(perlenRahmen, {
		Size = UDim2.new(1, -56, 1, -14),
		Position = UDim2.fromOffset(46, 7),
		TextXAlignment = Enum.TextXAlignment.Left,
	})

	-- Job-Hinweis oben in der Mitte
	hinweisRahmen = Instance.new("Frame")
	hinweisRahmen.AnchorPoint = Vector2.new(0.5, 0)
	hinweisRahmen.Size = UDim2.fromOffset(420, 44)
	hinweisRahmen.Position = UDim2.new(0.5, 0, 0, 16)
	hinweisRahmen.BackgroundColor3 = BLAU
	hinweisRahmen.BackgroundTransparency = 0.1
	hinweisRahmen.Visible = false
	hinweisRahmen.Parent = gui
	ecken(hinweisRahmen, 14)
	hinweisText = text(hinweisRahmen, {
		Size = UDim2.new(1, -20, 1, -12),
		Position = UDim2.fromOffset(10, 6),
	})

	-- Kurze Meldungen unten in der Mitte
	meldungText = text(gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.new(0.7, 0, 0, 40),
		Position = UDim2.new(0.5, 0, 0.78, 0),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
		TextStrokeColor3 = DUNKEL,
		Text = "",
	})

	-- Steuerungshilfe unten links
	text(gui, {
		AnchorPoint = Vector2.new(0, 1),
		Size = UDim2.fromOffset(260, 22),
		Position = UDim2.new(0, 16, 1, -16),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTransparency = 0.25,
		TextStrokeTransparency = 0.5,
		Text = "[R] Plumpsen   [E] Benutzen",
	})

	aktualisierePerlen()
	aktualisiereHinweis()
	aktualisiereZiel()
	spieler:GetAttributeChangedSignal("Perlen"):Connect(aktualisierePerlen)
	spieler:GetAttributeChangedSignal("JobHinweis"):Connect(aktualisiereHinweis)
	spieler:GetAttributeChangedSignal("JobZiel"):Connect(aktualisiereZiel)

	-- Entfernung zum Ziel laufend anzeigen
	RunService.RenderStepped:Connect(function()
		local ziel = zielTeil
		local label = zielText
		local character = spieler.Character
		local wurzel = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if ziel and label and wurzel then
			local abstand = (ziel.Position - wurzel.Position).Magnitude
			label.Text =
				string.format("Haus Nr. %s  ·  %d", tostring(ziel:GetAttribute("HausNr")), math.floor(abstand))
		end
	end)
end

return Hud
