-- JobUhr: Countdown der Runden (Holzfäller, Bergwerk) und Texte an den Werkbänken.
--
-- 1. Uhr: Solange das Spieler-Attribut JobEnde (Serverzeit, Jobs.uhrStarten) gesetzt ist, steht oben in der
--    Mitte unter dem Job-Hinweis eine Uhr "⏱ 2:59". In den letzten 10 Sekunden wird sie rot, hüpft und tickt
--    (Klang UhrTick). Hud.luau rückt die Booster-Anzeige darunter, solange die Uhr da ist.
-- 2. Werkbänke (Prompt "VerbessernPrompt", Attribut Werkzeug = "Axt" oder "Hacke", Werkzeuge.luau): Jeder Client
--    schreibt die nächste Stufe und ihren Preis hinein (Spieler-Attribut Werkzeug_Axt bzw. Werkzeug_Hacke).

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Klaenge = require(script.Parent.Klaenge)

local JobUhr = {}

local spieler = Players.LocalPlayer
local RAND = 16 -- wie Hud.luau
local HINWEIS_HOEHE = 46 + 10 -- Job-Hinweis (Hud.luau) samt Abstand
local SCHRIFT = Enum.Font.FredokaOne
local WARNEN_AB = 10 -- Sekunden: ab hier rot, hüpfend und tickend

local FARBE = {
	Flaeche = Color3.fromRGB(255, 250, 236),
	Rand = Color3.fromRGB(150, 200, 255),
	Tinte = Color3.fromRGB(52, 58, 92),
	Warnung = Color3.fromRGB(232, 64, 82),
	RandWarnung = Color3.fromRGB(255, 140, 150),
}

local gruppe: Frame? = nil
local text: TextLabel? = nil
local rand: UIStroke? = nil
local skala: UIScale? = nil
local letzteSekunde = -1
local gestartet = false

local function serverZeit(): number
	local ok, t = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return if ok and type(t) == "number" then t else os.clock()
end

-- Wie Hud.luau: auf kleinen Bildschirmen alles etwas kleiner (nie größer als 1)
local function skalaWert(): number
	local kamera = Workspace.CurrentCamera
	local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
	return math.clamp(math.min(vp.X / 1100, vp.Y / 640), 0.6, 1)
end

---------------------------------------------------------------- Uhr

local function baueUhr()
	local playerGui = spieler:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "JellyJobUhr"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.DisplayOrder = 1
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	local g = Instance.new("Frame")
	g.Name = "Uhr"
	g.AnchorPoint = Vector2.new(0.5, 0)
	g.Size = UDim2.fromOffset(150, 42)
	g.BackgroundColor3 = FARBE.Flaeche
	g.BorderSizePixel = 0
	g.Visible = false
	g.Parent = gui
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0, 21)
	ecke.Parent = g
	local r = Instance.new("UIStroke")
	r.Thickness = 3
	r.Color = FARBE.Rand
	r.Parent = g
	local s = Instance.new("UIScale")
	s.Scale = 1
	s.Parent = g
	local t = Instance.new("TextLabel")
	t.Name = "Zeit"
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Font = SCHRIFT
	t.TextSize = 26
	t.TextColor3 = FARBE.Tinte
	t.Text = "⏱ 3:00"
	t.Parent = g
	gui.Parent = playerGui
	gruppe, text, rand, skala = g, t, r, s
end

local function aktualisiereUhr()
	local g, t, r, s = gruppe, text, rand, skala
	if not g or not t or not r or not s then
		return
	end
	local ende = spieler:GetAttribute("JobEnde")
	if type(ende) ~= "number" then
		g.Visible = false
		letzteSekunde = -1
		return
	end
	local rest = math.max(0, ende - serverZeit())
	local sek = math.ceil(rest - 1e-3)
	local wert = skalaWert()
	g.Position = UDim2.new(0.5, 0, 0, RAND + math.floor(HINWEIS_HOEHE * wert + 0.5))
	if not g.Visible then
		g.Visible = true
		s.Scale = wert * 0.6
		TweenService:Create(s, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = wert }):Play()
	end
	if sek ~= letzteSekunde then
		letzteSekunde = sek
		t.Text = string.format("⏱ %d:%02d", math.floor(sek / 60), sek % 60)
		local warnen = sek <= WARNEN_AB
		t.TextColor3 = if warnen then FARBE.Warnung else FARBE.Tinte
		r.Color = if warnen then FARBE.RandWarnung else FARBE.Rand
		if warnen and sek > 0 then
			Klaenge.spiele("UhrTick", sek)
			s.Scale = wert * 1.15
			TweenService:Create(s, TweenInfo.new(0.3, Enum.EasingStyle.Quad), { Scale = wert }):Play()
		elseif not warnen then
			s.Scale = wert
		end
	end
end

---------------------------------------------------------------- Werkbänke

local NAME = { Axt = "Axt", Hacke = "Spitzhacke" }

local function schreibePrompt(prompt: ProximityPrompt)
	local art = prompt:GetAttribute("Werkzeug")
	if prompt.Name ~= "VerbessernPrompt" or (art ~= "Axt" and art ~= "Hacke") then
		return
	end
	local w = (Config :: any).Werkzeuge
	local liste = if type(w) == "table" then w[art] else nil
	if type(liste) ~= "table" or #liste == 0 then
		return
	end
	local stufe = spieler:GetAttribute("Werkzeug_" .. art)
	stufe = if type(stufe) == "number" then math.clamp(math.floor(stufe), 0, #liste - 1) else 0
	local jetzt = liste[stufe + 1]
	local naechste = liste[stufe + 2]
	if naechste then
		prompt.ActionText = string.format("%s: %d Perlen", tostring(naechste.name), tonumber(naechste.preis) or 0)
		prompt.ObjectText = string.format("%s verbessern (jetzt: %s)", NAME[art], tostring(jetzt and jetzt.name or ""))
	else
		prompt.ActionText = "Schon die beste " .. NAME[art]
		prompt.ObjectText = tostring(jetzt and jetzt.name or NAME[art])
	end
end

local sichtbar: { [ProximityPrompt]: boolean } = {}

local function alleAuffrischen()
	for prompt in sichtbar do
		if prompt.Parent then
			pcall(schreibePrompt, prompt)
		else
			sichtbar[prompt] = nil
		end
	end
end

---------------------------------------------------------------- Start

function JobUhr.start()
	if gestartet then
		return
	end
	gestartet = true
	baueUhr()
	local naechste = 0
	RunService.RenderStepped:Connect(function()
		local jetzt = os.clock()
		if jetzt < naechste then
			return
		end
		naechste = jetzt + 0.1
		local ok, fehler = pcall(aktualisiereUhr)
		if not ok then
			warn("[JobUhr] " .. tostring(fehler))
		end
	end)
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		if prompt.Name == "VerbessernPrompt" then
			sichtbar[prompt] = true
			pcall(schreibePrompt, prompt)
		end
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
		sichtbar[prompt] = nil
	end)
	for _, art in { "Axt", "Hacke" } do
		spieler:GetAttributeChangedSignal("Werkzeug_" .. art):Connect(alleAuffrischen)
	end
end

return JobUhr
