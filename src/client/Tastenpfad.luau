-- Tastenpfad: der eigene Bildschirm beim Tasten-Parcours im Baumhausdorf (Server: src/server/Tastenpfad.luau).
--
-- 1. Klick: Steht der eigene Glibb auf einer schwebenden Taste (Tag TastenTaste), klickt sie wie eine Tastatur
--    (Klang TasteKlick, jede Taste etwas höher; die Leertaste klingt breiter) und sinkt kurz ein.
--    Das passiert nur hier: Die anderen sehen und hören davon nichts, darum klickt es nie durcheinander.
--    Die Tasten klicken auch ohne laufenden Parcours, einfach zum Spaß.
-- 2. Stoppuhr: Solange das Spieler-Attribut TastenStart gesetzt ist, zeigt ein Kästchen oben die Zeit ("⌨ 0:42").

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Klaenge = require(script.Parent.Klaenge)

local Tastenpfad = {}

local spieler = Players.LocalPlayer
local TAG_TASTE = "TastenTaste"
local TAG_ZIEL = "TastenZiel"
local EINSINKEN = 0.28 -- Studs: so tief geht die Taste beim Klick hinunter
local RAND = 16 -- wie Hud.luau
local OBEN = 46 + 10 + 42 + 10 -- unter Job-Hinweis und Job-Uhr (JobUhr.luau)
local SCHRIFT = Enum.Font.FredokaOne

local FARBE = {
	Flaeche = Color3.fromRGB(255, 250, 236),
	Rand = Color3.fromRGB(255, 170, 205),
	Tinte = Color3.fromRGB(52, 58, 92),
}

local letzteTaste: BasePart? = nil
local ruhe: { [BasePart]: CFrame } = {} -- Lage der Tasten vor dem Einsinken
local laufend: { [BasePart]: Tween } = {} -- Taste kommt gerade wieder hoch
local strahl = RaycastParams.new()
strahl.FilterType = Enum.RaycastFilterType.Include
strahl.IgnoreWater = true

local uhr: Frame? = nil
local uhrText: TextLabel? = nil
local letzteZehntel = -1

local function serverZeit(): number
	local ok, t = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return if ok and type(t) == "number" then t else os.clock()
end

local function skalaWert(): number
	local kamera = Workspace.CurrentCamera
	local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
	return math.clamp(math.min(vp.X / 1100, vp.Y / 640), 0.6, 1)
end

---------------------------------------------------------------- Klick und Einsinken

local function einsinken(taste: BasePart)
	local alt = laufend[taste]
	if alt then
		alt:Cancel()
	end
	local kappe = taste:FindFirstChild("Kappe")
	local lage = ruhe[taste] or taste.CFrame
	ruhe[taste] = lage
	local unten = lage * CFrame.new(0, -EINSINKEN, 0)
	local versatz = if kappe and kappe:IsA("BasePart") then lage:ToObjectSpace(kappe.CFrame) else nil
	local function setze(cf: CFrame)
		taste.CFrame = cf
		if versatz and kappe and kappe:IsA("BasePart") then
			kappe.CFrame = cf * versatz
		end
	end
	setze(unten)
	-- nach einem Augenblick langsam wieder hoch (wie eine Tastatur-Taste)
	local wert = Instance.new("CFrameValue")
	wert.Value = unten
	wert.Changed:Connect(setze)
	local tw = TweenService:Create(
		wert,
		TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, false, 0.12),
		{ Value = lage }
	)
	laufend[taste] = tw
	tw.Completed:Connect(function(zustand)
		if zustand == Enum.PlaybackState.Completed then
			setze(lage)
		end
		if laufend[taste] == tw then
			laufend[taste] = nil
		end
		wert:Destroy()
	end)
	tw:Play()
end

local function pruefeBoden()
	local character = spieler.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not wurzel or not wurzel:IsA("BasePart") then
		letzteTaste = nil
		return
	end
	if humanoid.FloorMaterial == Enum.Material.Air then
		letzteTaste = nil -- in der Luft: Die nächste Landung klickt wieder, auch auf derselben Taste
		return
	end
	local tasten = CollectionService:GetTagged(TAG_TASTE)
	if #tasten == 0 then
		return
	end
	strahl.FilterDescendantsInstances = tasten
	local treffer = Workspace:Raycast(wurzel.Position, Vector3.new(0, -humanoid.HipHeight - 4, 0), strahl)
	local taste = treffer and treffer.Instance
	if not taste or not taste:IsA("BasePart") then
		letzteTaste = nil
		return
	end
	if taste == letzteTaste then
		return
	end
	letzteTaste = taste
	if CollectionService:HasTag(taste, TAG_ZIEL) then
		Klaenge.spiele("LeertasteKlick")
	else
		local nr = taste:GetAttribute("Nr")
		Klaenge.spiele("TasteKlick", if type(nr) == "number" then nr else 1)
	end
	einsinken(taste)
end

---------------------------------------------------------------- Stoppuhr

local function baueUhr()
	local gui = Instance.new("ScreenGui")
	gui.Name = "JellyTastenUhr"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1
	local g = Instance.new("Frame")
	g.Name = "Uhr"
	g.AnchorPoint = Vector2.new(0.5, 0)
	g.Size = UDim2.fromOffset(150, 38)
	g.BackgroundColor3 = FARBE.Flaeche
	g.BorderSizePixel = 0
	g.Visible = false
	g.Parent = gui
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0, 19)
	ecke.Parent = g
	local r = Instance.new("UIStroke")
	r.Thickness = 3
	r.Color = FARBE.Rand
	r.Parent = g
	local s = Instance.new("UIScale")
	s.Name = "Skala"
	s.Parent = g
	local t = Instance.new("TextLabel")
	t.Name = "Zeit"
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Font = SCHRIFT
	t.TextSize = 24
	t.TextColor3 = FARBE.Tinte
	t.Text = "⌨ 0:00,0"
	t.Parent = g
	gui.Parent = spieler:WaitForChild("PlayerGui")
	uhr, uhrText = g, t
end

local function aktualisiereUhr()
	local g, t = uhr, uhrText
	if not g or not t then
		return
	end
	local start = spieler:GetAttribute("TastenStart")
	if type(start) ~= "number" then
		g.Visible = false
		letzteZehntel = -1
		return
	end
	local wert = skalaWert()
	local skala = g:FindFirstChild("Skala")
	if skala and skala:IsA("UIScale") then
		skala.Scale = wert
	end
	g.Position = UDim2.new(0.5, 0, 0, RAND + math.floor(OBEN * wert + 0.5))
	g.Visible = true
	local zehntel = math.floor(math.max(0, serverZeit() - start) * 10)
	if zehntel ~= letzteZehntel then
		letzteZehntel = zehntel
		local sek = zehntel // 10
		t.Text = string.format("⌨ %d:%02d,%d", sek // 60, sek % 60, zehntel % 10)
	end
end

---------------------------------------------------------------- Start

function Tastenpfad.start()
	pcall(baueUhr)
	-- Eine weggeräumte Taste vergessen
	CollectionService:GetInstanceRemovedSignal(TAG_TASTE):Connect(function(inst)
		if inst:IsA("BasePart") then
			ruhe[inst] = nil
			laufend[inst] = nil
		end
	end)
	local warte = 0
	RunService.Heartbeat:Connect(function(dt)
		warte -= dt
		if warte > 0 then
			return
		end
		warte = 0.03
		local ok, fehler = pcall(pruefeBoden)
		if not ok then
			warn("[Tastenpfad] " .. tostring(fehler))
			warte = 2
		end
		pcall(aktualisiereUhr)
	end)
end

return Tastenpfad
