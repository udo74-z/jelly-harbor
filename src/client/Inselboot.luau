-- Inselboot (Bildschirm-Teil): bewegt das Inselboot und zeigt den Fahrgästen die Ziel-Auswahl.
-- Server: src/server/Inselboot.luau, gemeinsame Rechnung: src/shared/Inselboot.luau.
--
-- 1. Bewegung: Jedes Bild stellt dieser Bildschirm das Boot (Tag "Inselboot") an die Stelle, die zu den
--    Attributen Ort/Von/Nach/Abfahrt und der Server-Zeit passt. Wer im Boot sitzt, fährt mit (die Figur ist
--    an den Sitz geschweißt). Das passiert vor der Kamera, damit nichts ruckelt. Am Liegeplatz schaukelt das
--    Boot leicht.
-- 2. Auswahl: Sitzt der eigene Glibb im Boot, erscheint unten ein Kästchen: Ziel-Knöpfe und "Aussteigen",
--    danach "Leinen los in ..." und während der Fahrt "Unterwegs zur ...".
-- 3. Während der Fahrt kann man nicht vom Sitz springen (sonst landet man mitten im Meer).

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InselbootDaten = require(Shared:WaitForChild("Inselboot"))
local Klaenge = require(script.Parent.Klaenge)

local Inselboot = {}

local spieler = Players.LocalPlayer
local TAG = "Inselboot"
local SCHRIFT = Enum.Font.FredokaOne
local FARBE = {
	Flaeche = Color3.fromRGB(255, 250, 236),
	Rand = Color3.fromRGB(110, 200, 210),
	Tinte = Color3.fromRGB(52, 58, 92),
	Knopf = Color3.fromRGB(110, 200, 210),
	KnopfText = Color3.fromRGB(255, 255, 255),
	Aussteigen = Color3.fromRGB(240, 150, 140),
}

local boote: { Model } = {}
local remote: RemoteEvent? = nil
local gui: ScreenGui? = nil
local kasten: Frame? = nil
local titel: TextLabel? = nil
local knopfLeiste: Frame? = nil
local knoepfe: { [string]: TextButton } = {}
local aussteigenKnopf: TextButton? = nil
local letzteAbfahrt: { [Model]: number } = {}
-- Lage jedes Teils relativ zum Drehpunkt des Boots (einmal gemerkt; so sammeln sich keine Rundungsfehler an)
local teilLagen: { [Model]: { teile: { BasePart }, lagen: { CFrame } } } = {}
local sprungGesperrt = false
local gestartet = false

local function serverZeit(): number
	local ok, t = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return if ok and type(t) == "number" then t else os.clock()
end

local function zahl(x: any): number
	return if type(x) == "number" then x else 0
end

local function text(x: any): string?
	return if type(x) == "string" and x ~= "" then x else nil
end

local function haltName(id: string?): string
	local h = id and InselbootDaten.halte(id)
	return if h then h.name else "?"
end

-- Sitzt der eigene Glibb in diesem Boot? Liefert das Boot oder nil.
local function meinBoot(): Model?
	local character = spieler.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local sitz = humanoid and humanoid.SeatPart
	if not sitz then
		return nil
	end
	for _, b in boote do
		if sitz:IsDescendantOf(b) then
			return b
		end
	end
	return nil
end

---------------------------------------------------------------- Bewegung

local function bewege(boot: Model, t: number)
	-- erst bewegen, wenn das Boot ganz angekommen ist (mit seinem Drehpunkt "Wurzel")
	if not boot.Parent or not boot.PrimaryPart then
		return
	end
	local abfahrt = zahl(boot:GetAttribute("Abfahrt"))
	local lage, faehrt = InselbootDaten.lageJetzt(
		text(boot:GetAttribute("Ort")),
		text(boot:GetAttribute("Von")),
		text(boot:GetAttribute("Nach")),
		abfahrt,
		t
	)
	if not lage then
		return
	end
	-- leichtes Schaukeln (am Liegeplatz etwas mehr als in voller Fahrt)
	local staerke = if faehrt then 0.5 else 1
	local schaukel = CFrame.new(0, math.sin(t * 1.3) * 0.12 * staerke, 0)
		* CFrame.Angles(math.sin(t * 0.9) * 0.012 * staerke, 0, math.sin(t * 1.1 + 1) * 0.02 * staerke)
	local merk = teilLagen[boot]
	if not merk then
		local basis = boot:GetPivot()
		merk = { teile = {}, lagen = {} }
		for _, teil in boot:GetDescendants() do
			if teil:IsA("BasePart") then
				table.insert(merk.teile, teil)
				table.insert(merk.lagen, basis:ToObjectSpace(teil.CFrame))
			end
		end
		teilLagen[boot] = merk
	end
	local ziel = lage * schaukel
	for i, teil in merk.teile do
		teil.CFrame = ziel * merk.lagen[i]
	end
	-- Horn beim Ablegen (nur wer in der Nähe ist)
	if abfahrt > 0 and letzteAbfahrt[boot] ~= abfahrt then
		local erstesMal = letzteAbfahrt[boot] == nil
		letzteAbfahrt[boot] = abfahrt
		local kamera = Workspace.CurrentCamera
		if not erstesMal and kamera and (kamera.Focus.Position - lage.Position).Magnitude < 160 and t - abfahrt < 3 then
			Klaenge.spiele("Bootshorn")
		end
	elseif abfahrt == 0 then
		letzteAbfahrt[boot] = 0
	end
end

---------------------------------------------------------------- Anzeige

local function knopf(
	eltern: Instance,
	name: string,
	beschriftung: string,
	farbe: Color3,
	reihenfolge: number
): TextButton
	local k = Instance.new("TextButton")
	k.Name = name
	k.Size = UDim2.fromOffset(150, 40)
	k.BackgroundColor3 = farbe
	k.BorderSizePixel = 0
	k.AutoButtonColor = true
	k.Font = SCHRIFT
	k.TextSize = 18
	k.TextColor3 = FARBE.KnopfText
	k.Text = beschriftung
	k.LayoutOrder = reihenfolge
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0, 12)
	ecke.Parent = k
	k.Parent = eltern
	return k
end

local function baueAnzeige()
	local g = Instance.new("ScreenGui")
	g.Name = "JellyInselboot"
	g.ResetOnSpawn = false
	g.DisplayOrder = 2
	local k = Instance.new("Frame")
	k.Name = "Kasten"
	k.AnchorPoint = Vector2.new(0.5, 1)
	k.Position = UDim2.new(0.5, 0, 1, -18)
	k.Size = UDim2.fromOffset(340, 60)
	k.AutomaticSize = Enum.AutomaticSize.Y
	k.BackgroundColor3 = FARBE.Flaeche
	k.BorderSizePixel = 0
	k.Visible = false
	k.Parent = g
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0, 16)
	ecke.Parent = k
	local rand = Instance.new("UIStroke")
	rand.Color = FARBE.Rand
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
	liste.Padding = UDim.new(0, 8)
	liste.SortOrder = Enum.SortOrder.LayoutOrder
	liste.Parent = k
	local t = Instance.new("TextLabel")
	t.Name = "Titel"
	t.Size = UDim2.new(1, 0, 0, 26)
	t.BackgroundTransparency = 1
	t.Font = SCHRIFT
	t.TextSize = 20
	t.TextColor3 = FARBE.Tinte
	t.Text = "⛵ Inselhüpfer"
	t.LayoutOrder = 1
	t.Parent = k
	local leiste = Instance.new("Frame")
	leiste.Name = "Knoepfe"
	leiste.BackgroundTransparency = 1
	leiste.Size = UDim2.new(1, 0, 0, 0)
	leiste.AutomaticSize = Enum.AutomaticSize.Y
	leiste.LayoutOrder = 2
	leiste.Parent = k
	local raster = Instance.new("UIGridLayout")
	raster.CellSize = UDim2.fromOffset(150, 40)
	raster.CellPadding = UDim2.fromOffset(8, 8)
	raster.HorizontalAlignment = Enum.HorizontalAlignment.Center
	raster.SortOrder = Enum.SortOrder.LayoutOrder
	raster.Parent = leiste
	for i, h in InselbootDaten.Haltestellen do
		local b = knopf(leiste, h.id, h.symbol .. " " .. h.name, FARBE.Knopf, i)
		b.Activated:Connect(function()
			if remote then
				remote:FireServer("Ziel", h.id)
				Klaenge.spiele("Klick")
			end
		end)
		knoepfe[h.id] = b
	end
	local aus = knopf(k, "Aussteigen", "Aussteigen", FARBE.Aussteigen, 3)
	aus.Activated:Connect(function()
		if remote then
			remote:FireServer("Aussteigen")
		end
	end)
	g.Parent = spieler:WaitForChild("PlayerGui")
	gui, kasten, titel, knopfLeiste, aussteigenKnopf = g, k, t, leiste, aus
end

local function aktualisiereAnzeige(t: number)
	local boot = meinBoot()
	if not (kasten and titel and knopfLeiste and aussteigenKnopf) then
		return
	end
	if not boot then
		kasten.Visible = false
		return
	end
	kasten.Visible = true
	local ort = text(boot:GetAttribute("Ort"))
	local abfahrt = zahl(boot:GetAttribute("Abfahrt"))
	local ziel = text(boot:GetAttribute("Ziel"))
	local ablegen = zahl(boot:GetAttribute("Ablegen"))
	if abfahrt > 0 then
		local nach = text(boot:GetAttribute("Nach"))
		local r = nach and InselbootDaten.route(text(boot:GetAttribute("Von")) or "", nach)
		local rest = if r then math.max(0, math.ceil(r.dauer - (t - abfahrt))) else 0
		titel.Text = string.format("⛵ Unterwegs zur %s ... noch %d s", haltName(nach), rest)
		knopfLeiste.Visible = false
		aussteigenKnopf.Visible = false
		return
	end
	aussteigenKnopf.Visible = true
	if ziel then
		local rest = math.max(0, math.ceil(ablegen - t))
		titel.Text = string.format("⛵ Zur %s! Leinen los in %d ...", haltName(ziel), rest)
	else
		titel.Text = "⛵ Wohin soll's gehen?"
	end
	knopfLeiste.Visible = true
	for id, b in knoepfe do
		b.Visible = id ~= ort
		b.BackgroundColor3 = if id == ziel then Color3.fromRGB(255, 196, 80) else FARBE.Knopf
	end
end

---------------------------------------------------------------- Kein Sprung vom fahrenden Boot

local function sprungSperren(an: boolean)
	if an == sprungGesperrt then
		return
	end
	sprungGesperrt = an
	if an then
		ContextActionService:BindActionAtPriority("InselbootKeinSprung", function()
			return Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value + 10, Enum.KeyCode.Space, Enum.KeyCode.ButtonA)
	else
		ContextActionService:UnbindAction("InselbootKeinSprung")
	end
end

local function pruefeSprung()
	local boot = meinBoot()
	local faehrt = boot ~= nil and zahl(boot:GetAttribute("Abfahrt")) > 0
	sprungSperren(faehrt)
	if faehrt then
		local character = spieler.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Jump then
			humanoid.Jump = false
		end
	end
end

---------------------------------------------------------------- Start

local function neuesBoot(inst: Instance)
	if inst:IsA("Model") and not table.find(boote, inst) then
		table.insert(boote, inst)
		-- kommt noch ein Teil dazu (oder geht eins), die Teil-Lagen neu merken
		inst.DescendantAdded:Connect(function()
			teilLagen[inst :: Model] = nil
		end)
		inst.DescendantRemoving:Connect(function()
			teilLagen[inst :: Model] = nil
		end)
	end
end

local function bootWeg(inst: Instance)
	local i = table.find(boote, inst :: any)
	if i then
		table.remove(boote, i)
	end
	letzteAbfahrt[inst :: any] = nil
	teilLagen[inst :: any] = nil
end

function Inselboot.start()
	if gestartet then
		return
	end
	gestartet = true
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	task.spawn(function()
		local r = remotes:WaitForChild("Inselboot", 30)
		if r and r:IsA("RemoteEvent") then
			remote = r
		end
	end)
	CollectionService:GetInstanceAddedSignal(TAG):Connect(neuesBoot)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(bootWeg)
	for _, b in CollectionService:GetTagged(TAG) do
		neuesBoot(b)
	end
	baueAnzeige()
	-- vor der Kamera bewegen, damit die Kamera schon die neue Lage der Figur sieht
	RunService:BindToRenderStep("InselbootBewegen", Enum.RenderPriority.Camera.Value - 2, function()
		local t = serverZeit()
		for _, b in boote do
			local ok, fehler = pcall(bewege, b, t)
			if not ok then
				warn("[Inselboot] " .. tostring(fehler))
			end
		end
	end)
	local warte = 0
	RunService.Heartbeat:Connect(function(dt)
		pruefeSprung()
		warte -= dt
		if warte <= 0 then
			warte = 0.2
			local ok, fehler = pcall(aktualisiereAnzeige, serverZeit())
			if not ok then
				warn("[Inselboot] Anzeige: " .. tostring(fehler))
			end
		end
	end)
end

return Inselboot
