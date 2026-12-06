-- Fahren: steuert das Auto, in dem der eigene Glibb am Steuer sitzt, und lässt bei allen Autos in der
-- Nähe die Räder rollen und einlenken. Dazu die Fahr-Anzeige (Tempo, Tasten, Hupe, Aussteigen).
--
-- Physik (siehe Server/Fahrzeuge.luau, dort stehen auch die Namen der Kräfte):
--   * Vier Strahlen nach unten (an den Rädern) finden den Boden. Eine Feder (VectorForce) hält das
--     Fahrgestell in Fahrhöhe "schwebe" darüber. Ohne Boden unter den Rädern fällt das Auto.
--   * Aus den vier Trefferpunkten ergibt sich die Neigung des Bodens: AlignOrientation dreht das Auto
--     dorthin und in die Fahrtrichtung, die wir mit der Lenkung selbst führen.
--   * LinearVelocity (nur waagerecht) setzt das Tempo. Prallt das Auto gegen etwas, holen wir das Soll-Tempo
--     an das echte Tempo heran (sonst würde es gegen die Wand drücken).
-- Der Server macht den Fahrer zum Netzwerk-Besitzer: Die Werte, die wir hier setzen, gelten.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Fahrzeugtypen = require(Shared:WaitForChild("Fahrzeugtypen"))

local Fahren = {}

local spieler = Players.LocalPlayer
local PHYSIK = Fahrzeugtypen.PHYSIK
local TAG = "JellyAuto"
local RAEDER = { "RadVL", "RadVR", "RadHL", "RadHR" }
local RAD_SICHTWEITE = 160 -- Studs um die Kamera, in denen Räder rollen
local EINSCHLAG = math.rad(26) -- so weit drehen die Vorderräder beim Lenken

local SCHRIFT = Enum.Font.FredokaOne
local FARBE = {
	Tinte = Color3.fromRGB(62, 70, 118),
	Weiss = Color3.fromRGB(255, 255, 255),
	Creme = Color3.fromRGB(255, 251, 243),
	Blau = Color3.fromRGB(122, 176, 255),
	BlauHell = Color3.fromRGB(186, 218, 255),
	Rosa = Color3.fromRGB(255, 160, 190),
	RosaHell = Color3.fromRGB(255, 208, 222),
	Gelb = Color3.fromRGB(255, 226, 130),
	GelbHell = Color3.fromRGB(255, 244, 196),
}

local remote: RemoteEvent? = nil

----------------------------------------------------------------------
-- Zustand der eigenen Fahrt
----------------------------------------------------------------------

type Fahrt = {
	model: Model,
	sitz: VehicleSeat,
	wurzel: BasePart,
	typ: { [string]: any },
	feder: VectorForce?,
	antrieb: LinearVelocity?,
	ausrichtung: AlignOrientation?,
	radPunkte: { Vector3 }, -- Lage der Räder im Fahrgestell (für die Boden-Strahlen)
	richtung: Vector3, -- waagerechte Fahrtrichtung (Einheitsvektor)
	oben: Vector3, -- geglättete Boden-Normale
	tempo: number, -- Soll-Tempo vorwärts (negativ = rückwärts)
	params: RaycastParams,
	paramsZeit: number,
}

local fahrt: Fahrt? = nil

local function strahlParameter(model: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local liste: { Instance } = { model }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(liste, p.Character)
		end
	end
	params.FilterDescendantsInstances = liste
	params.IgnoreWater = false -- Autos schwimmen auf dem Wasser (langsam)
	pcall(function()
		params.RespectCanCollide = true
	end)
	return params
end

local function kraft(wurzel: BasePart, name: string, klasse: string): any
	local k = wurzel:FindFirstChild(name)
	if k and k:IsA(klasse) then
		return k
	end
	return nil
end

local function flach(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 0.001 then
		return Vector3.new(0, 0, -1)
	end
	return f.Unit
end

local function starteFahrt(model: Model, sitz: VehicleSeat)
	local wurzel = model.PrimaryPart
	if not wurzel then
		return
	end
	local typ = Fahrzeugtypen.get(model:GetAttribute("Fahrzeugtyp")) or Fahrzeugtypen.TYPEN.Troepfchen
	local punkte = {}
	for _, name in RAEDER do
		local rad = model:FindFirstChild(name)
		local gelenk = rad and rad:FindFirstChild("Radgelenk")
		local basis = gelenk and gelenk:GetAttribute("Basis")
		if typeof(basis) == "CFrame" then
			table.insert(punkte, Vector3.new(basis.Position.X, 0, basis.Position.Z))
		end
	end
	if #punkte < 4 then
		-- ohne Räder: Ecken des Fahrgestells
		local s = wurzel.Size
		punkte = {
			Vector3.new(-s.X / 2, 0, -s.Z / 2),
			Vector3.new(s.X / 2, 0, -s.Z / 2),
			Vector3.new(-s.X / 2, 0, s.Z / 2),
			Vector3.new(s.X / 2, 0, s.Z / 2),
		}
	end
	local f: Fahrt = {
		model = model,
		sitz = sitz,
		wurzel = wurzel,
		typ = typ,
		feder = kraft(wurzel, "Federkraft", "VectorForce"),
		antrieb = kraft(wurzel, "Antrieb", "LinearVelocity"),
		ausrichtung = kraft(wurzel, "Ausrichtung", "AlignOrientation"),
		radPunkte = punkte,
		richtung = flach(wurzel.CFrame.LookVector),
		oben = Vector3.yAxis,
		tempo = 0,
		params = strahlParameter(model),
		paramsZeit = os.clock(),
	}
	fahrt = f
end

local function beendeFahrt()
	local f = fahrt
	fahrt = nil
	if not f then
		return
	end
	pcall(function()
		if f.antrieb then
			f.antrieb.PlaneVelocity = Vector2.zero
		end
		if f.feder then
			f.feder.Enabled = false
		end
		if f.antrieb then
			f.antrieb.Enabled = false
		end
		if f.ausrichtung then
			f.ausrichtung.Enabled = false
		end
	end)
end

-- Ein Physik-Schritt für das eigene Auto
local function fahrSchritt(f: Fahrt, dt: number)
	local w = f.wurzel
	if not w.Parent or w.Anchored then
		return -- der Server hat das Auto noch nicht freigegeben
	end
	if os.clock() - f.paramsZeit > 1 then
		f.params = strahlParameter(f.model)
		f.paramsZeit = os.clock()
	end
	local typ = f.typ
	local schwebe = typ.schwebe or 0.05
	local cf = w.CFrame
	local masse = w.AssemblyMass
	local g = Workspace.Gravity

	-- 1. Boden unter den Rädern
	local laenge = PHYSIK.StrahlUeber + PHYSIK.Bodenfang + schwebe
	local treffer = 0
	local summe = 0
	local punkte: { Vector3? } = {}
	local wasser = false
	for i, p in f.radPunkte do
		local start = cf * Vector3.new(p.X, PHYSIK.StrahlUeber, p.Z)
		local r = Workspace:Raycast(start, Vector3.new(0, -laenge, 0), f.params)
		if r then
			treffer += 1
			summe += (start.Y - r.Position.Y) - PHYSIK.StrahlUeber
			punkte[i] = r.Position
			if r.Material == Enum.Material.Water then
				wasser = true
			end
		end
	end

	-- 2. Feder
	local federKraft = 0
	if treffer > 0 then
		local hoehe = summe / treffer
		local fehler = schwebe - hoehe
		local vy = w.AssemblyLinearVelocity.Y
		local om = PHYSIK.FederFrequenz
		federKraft = masse * (g + om * om * fehler - 2 * PHYSIK.FederDaempfung * om * vy)
		federKraft = math.clamp(federKraft, 0, masse * g * 5)
	end

	-- 3. Neigung des Bodens
	local oben = Vector3.yAxis
	local vl, vr, hl, hr = punkte[1], punkte[2], punkte[3], punkte[4]
	if vl and vr and hl and hr then
		local vor = (vl + vr) / 2 - (hl + hr) / 2
		local rechts = (vr + hr) / 2 - (vl + hl) / 2
		local n = rechts:Cross(vor)
		if n.Magnitude > 0.001 and n.Unit.Y > 0.3 then
			oben = n.Unit
		end
	end
	f.oben = f.oben:Lerp(oben, math.clamp(dt * 10, 0, 1)).Unit

	-- 4. Lenken
	local gas = f.sitz.ThrottleFloat
	local lenk = f.sitz.SteerFloat
	local tempo = f.tempo
	local hoechst = typ.tempo or 40
	local anteil = math.clamp(math.abs(tempo) / 6, 0, 1) * (1 - 0.35 * math.clamp(math.abs(tempo) / hoechst, 0, 1))
	local vorzeichen = if tempo < -0.1 then -1 else 1
	local winkel = -lenk * math.rad(typ.lenkung or 100) * anteil * vorzeichen * dt
	if math.abs(winkel) > 0 then
		f.richtung = (CFrame.Angles(0, winkel, 0) * f.richtung).Unit
	end
	-- Hat ein Stoß das Auto weit gedreht, folgt die Fahrtrichtung dem Auto
	local istRichtung = flach(cf.LookVector)
	if istRichtung:Dot(f.richtung) < 0.7 then
		f.richtung = istRichtung
	end

	-- 5. Tempo
	local besch = typ.beschleunigung or 20
	local amBoden = treffer > 0
	if amBoden then
		if gas > 0.05 then
			if tempo < -0.5 then
				tempo += besch * PHYSIK.Bremsfaktor * dt
			elseif tempo < hoechst * gas then
				tempo = math.min(tempo + besch * dt, hoechst * gas)
			else
				tempo = math.max(tempo - besch * PHYSIK.Rollen * dt, hoechst * gas)
			end
		elseif gas < -0.05 then
			if tempo > 0.5 then
				tempo -= besch * PHYSIK.Bremsfaktor * dt
			else
				tempo = math.max(tempo - besch * 0.8 * dt, -(typ.rueckwaerts or 15) * -gas)
			end
		else
			local weniger = besch * PHYSIK.Rollen * dt
			if math.abs(tempo) <= weniger then
				tempo = 0
			else
				tempo -= weniger * math.sign(tempo)
			end
		end
	end
	-- an echtes Tempo heranholen (Wand, Hang, Stoß)
	local ist = w.AssemblyLinearVelocity:Dot(f.richtung)
	if math.abs(tempo - ist) > 8 then
		tempo = ist + 8 * math.sign(tempo - ist)
	end
	if wasser then
		tempo = math.clamp(tempo, -PHYSIK.Wassertempo, PHYSIK.Wassertempo)
	end
	-- sehr steiler Hang bergauf: kaum noch Schub
	if f.oben.Y < PHYSIK.Steilhang and f.richtung:Dot(f.oben) * math.sign(tempo) < 0 then
		tempo = math.clamp(tempo, -6, 6)
	end
	f.tempo = tempo

	-- 6. Kräfte setzen
	local vor = f.richtung
	local ziel = vor - f.oben * vor:Dot(f.oben)
	if ziel.Magnitude < 0.01 then
		ziel = vor
	end
	ziel = ziel.Unit
	local rechts = ziel:Cross(f.oben).Unit
	local feder, antrieb, ausrichtung = f.feder, f.antrieb, f.ausrichtung
	if feder then
		feder.Enabled = true
		feder.Force = Vector3.new(0, federKraft, 0)
	end
	if antrieb then
		antrieb.Enabled = true
		antrieb.MaxForce = masse * 140
		antrieb.PlaneVelocity = Vector2.new(vor.X * tempo, vor.Z * tempo)
	end
	if ausrichtung then
		ausrichtung.Enabled = true
		ausrichtung.CFrame = CFrame.fromMatrix(Vector3.zero, rechts, f.oben)
	end
end

----------------------------------------------------------------------
-- Räder aller Autos in der Nähe
----------------------------------------------------------------------

type RadInfo = { weld: Weld, basis: CFrame, vorne: boolean, radius: number, winkel: number }
local radInfos: { [Model]: { RadInfo } } = setmetatable({}, { __mode = "k" }) :: any

local function raederVon(model: Model): { RadInfo }
	local liste = radInfos[model]
	if liste then
		return liste
	end
	liste = {}
	for _, name in RAEDER do
		local rad = model:FindFirstChild(name)
		local weld = rad and rad:FindFirstChild("Radgelenk")
		local basis = weld and weld:GetAttribute("Basis")
		if rad and rad:IsA("BasePart") and weld and weld:IsA("Weld") and typeof(basis) == "CFrame" then
			table.insert(liste, {
				weld = weld,
				basis = basis,
				vorne = string.sub(name, 4, 4) == "V",
				radius = rad.Size.Y / 2,
				winkel = 0,
			})
		end
	end
	if #liste > 0 then
		radInfos[model] = liste
	end
	return liste
end

local function raederSchritt(dt: number)
	local kamera = Workspace.CurrentCamera
	if not kamera then
		return
	end
	local kpos = kamera.CFrame.Position
	for _, model in CollectionService:GetTagged(TAG) do
		if not model:IsA("Model") then
			continue
		end
		local wurzel = model.PrimaryPart
		if not wurzel or (wurzel.Position - kpos).Magnitude > RAD_SICHTWEITE then
			continue
		end
		local sitz = model:FindFirstChild("Fahrersitz")
		local lenk = if sitz and sitz:IsA("VehicleSeat") then sitz.SteerFloat else 0
		local tempo = wurzel.AssemblyLinearVelocity:Dot(wurzel.CFrame.LookVector)
		if wurzel.Anchored then
			tempo = 0
		end
		for _, r in raederVon(model) do
			if r.weld.Parent == nil then
				continue
			end
			r.winkel = (r.winkel - tempo / math.max(r.radius, 0.3) * dt) % (2 * math.pi)
			local einschlag = if r.vorne then -lenk * EINSCHLAG else 0
			r.weld.C0 = r.basis * CFrame.Angles(0, einschlag, 0) * CFrame.Angles(r.winkel, 0, 0)
		end
	end
end

----------------------------------------------------------------------
-- Fahr-Anzeige
----------------------------------------------------------------------

local anzeige: Frame? = nil
local tempoText: TextLabel? = nil
local hilfeText: TextLabel? = nil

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

local function ecken(gui: GuiObject, r: number?)
	neu("UICorner", { CornerRadius = if r then UDim.new(0, r) else UDim.new(1, 0) }, gui)
end

local function rundKnopf(parent: Instance, text: string, farbe: Color3, x: number): TextButton
	local k = neu("TextButton", {
		Name = text,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, x, 0.5, 0),
		Size = UDim2.fromOffset(104, 44),
		BackgroundColor3 = farbe,
		AutoButtonColor = true,
		Font = SCHRIFT,
		Text = text,
		TextSize = 20,
		TextColor3 = FARBE.Weiss,
		TextStrokeColor3 = FARBE.Tinte,
		TextStrokeTransparency = 0.5,
	}, parent)
	ecken(k)
	neu("UIStroke", { Color = FARBE.Weiss, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, k)
	return k
end

local function hupen()
	local r = remote
	if r and fahrt then
		r:FireServer({ aktion = "hupe" })
	end
end

local function aussteigen()
	local r = remote
	if r then
		r:FireServer({ aktion = "aussteigen" })
	end
end

local function baueAnzeige()
	local gui = neu("ScreenGui", {
		Name = "JellyFahren",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, spieler:WaitForChild("PlayerGui"))
	local rahmen = neu("Frame", {
		Name = "Fahranzeige",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -18),
		Size = UDim2.fromOffset(420, 104),
		BackgroundColor3 = FARBE.Creme,
		BackgroundTransparency = 0.08,
		Visible = false,
	}, gui)
	ecken(rahmen, 22)
	neu("UIStroke", { Color = FARBE.Weiss, Thickness = 3 }, rahmen)
	neu("UIScale", { Scale = 1 }, rahmen)
	tempoText = neu("TextLabel", {
		Name = "Tempo",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(18, 8),
		Size = UDim2.fromOffset(150, 52),
		Font = SCHRIFT,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = FARBE.Tinte,
		Text = "0 km/h",
	}, rahmen)
	local hupe = rundKnopf(rahmen, "Hupe", FARBE.Gelb, 46)
	hupe.Position = UDim2.new(1, -176, 0, 34)
	hupe.Activated:Connect(hupen)
	local raus = rundKnopf(rahmen, "Aussteigen", FARBE.Rosa, 0)
	raus.Position = UDim2.new(1, -66, 0, 34)
	raus.Size = UDim2.fromOffset(116, 44)
	raus.Activated:Connect(aussteigen)
	hilfeText = neu("TextLabel", {
		Name = "Tasten",
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 18, 1, -34),
		Size = UDim2.new(1, -36, 0, 24),
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = FARBE.Tinte,
		TextTransparency = 0.25,
		Text = "[W] [S] Gas und Bremse   [A] [D] Lenken   [H] Hupe   [Leertaste] Aussteigen",
	}, rahmen)
	anzeige = rahmen

	local function passen()
		local kamera = Workspace.CurrentCamera
		local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
		local skala = rahmen:FindFirstChildOfClass("UIScale")
		if skala then
			skala.Scale = math.clamp(vp.X / 900, 0.62, 1)
		end
		local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		-- Auf dem Handy: schmale Leiste ganz unten zwischen Stick (links) und Sprungknopf (rechts), ohne
		-- Hilfetext. Vorher lag die Anzeige 150 Pixel hoch und verdeckte mitten im Bild die Straße.
		if hilfeText then
			hilfeText.Visible = not touch
			hilfeText.Text = "[W] [S] Gas und Bremse   [A] [D] Lenken   [H] Hupe   [Leertaste] Aussteigen"
		end
		local hoehe = if touch then 60 else 104
		local mitteY = if touch then 30 else 34
		rahmen.Size = UDim2.fromOffset(420, hoehe)
		hupe.Position = UDim2.new(1, -176, 0, mitteY)
		raus.Position = UDim2.new(1, -66, 0, mitteY)
		if tempoText then
			tempoText.Position = UDim2.fromOffset(18, if touch then 6 else 8)
			tempoText.Size = UDim2.fromOffset(150, if touch then 48 else 52)
		end
		rahmen.Position = if touch then UDim2.new(0.5, 0, 1, -6) else UDim2.new(0.5, 0, 1, -18)
	end
	passen()
	local kamera = Workspace.CurrentCamera
	if kamera then
		kamera:GetPropertyChangedSignal("ViewportSize"):Connect(passen)
	end
end

local letzteKmh = -1
local function anzeigeSchritt()
	local a = anzeige
	if not a then
		return
	end
	local f = fahrt
	if f and not a.Visible then
		a.Visible = true
		local skala = a:FindFirstChildOfClass("UIScale")
		if skala then
			local ziel = skala.Scale
			skala.Scale = ziel * 0.7
			TweenService:Create(skala, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = ziel }):Play()
		end
	elseif not f and a.Visible then
		a.Visible = false
	end
	if f and tempoText then
		local kmh = Fahrzeugtypen.kmh(f.wurzel.AssemblyLinearVelocity.Magnitude)
		if kmh ~= letzteKmh then
			letzteKmh = kmh
			tempoText.Text = tostring(kmh) .. " km/h"
		end
	end
end

----------------------------------------------------------------------
-- "Mitfahren" nicht beim eigenen Auto zeigen
----------------------------------------------------------------------

local function pruefePrompt(p: Instance)
	if p:IsA("ProximityPrompt") and p.Name == "MitfahrenPrompt" then
		local nicht = p:GetAttribute("NichtFuer")
		if nicht == spieler.UserId then
			p.Enabled = false
		end
	end
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

local function aktuellerFahrersitz(): (Model?, VehicleSeat?)
	local character = spieler.Character
	local h = character and character:FindFirstChildOfClass("Humanoid")
	local sitz = h and h.SeatPart
	if sitz and sitz:IsA("VehicleSeat") and sitz.Name == "Fahrersitz" then
		local model = sitz.Parent
		if model and model:IsA("Model") and CollectionService:HasTag(model, TAG) then
			return model, sitz
		end
	end
	return nil, nil
end

-- Sitzt der eigene Glibb in einem Fahrzeug (als Fahrer oder Mitfahrer)? Dann blenden wir auf diesem
-- Bildschirm alle Prompts aus, sonst steht "Fahren" oder "Kiste ausladen" mitten über dem Wagen.
-- Aussteigen geht über den Knopf unten oder Springen; nach dem Aussteigen kommen die Prompts wieder.
local promptsAus = false
local function promptsImAuto()
	local character = spieler.Character
	local h = character and character:FindFirstChildOfClass("Humanoid")
	local sitz = h and h.SeatPart
	local imAuto = false
	local teil: Instance? = sitz
	while teil and teil ~= Workspace do
		if CollectionService:HasTag(teil, TAG) then
			imAuto = true
			break
		end
		teil = teil.Parent
	end
	if imAuto ~= promptsAus then
		promptsAus = imAuto
		ProximityPromptService.Enabled = not imAuto
	end
end

function Fahren.start()
	remote = ReplicatedStorage:WaitForChild("Remotes"):FindFirstChild("Fahrzeug") :: RemoteEvent?
	local ok, fehler = pcall(baueAnzeige)
	if not ok then
		warn("[Fahren] Anzeige: " .. tostring(fehler))
	end

	local function physik(dt: number)
		local model, sitz = aktuellerFahrersitz()
		local f = fahrt
		if f and (model ~= f.model or not f.model.Parent) then
			beendeFahrt()
			f = nil
		end
		if not f and model and sitz then
			starteFahrt(model, sitz)
			f = fahrt
		end
		if f then
			local okS, fehlerS = pcall(fahrSchritt, f, dt)
			if not okS then
				warn("[Fahren] " .. tostring(fehlerS))
			end
		end
	end
	local okP = pcall(function()
		(RunService :: any).PreSimulation:Connect(physik)
	end)
	if not okP then
		RunService.Stepped:Connect(function(_zeit, dt)
			physik(dt)
		end)
	end
	RunService.RenderStepped:Connect(function(dt)
		pcall(raederSchritt, dt)
		pcall(anzeigeSchritt)
		pcall(promptsImAuto)
	end)

	UserInputService.InputBegan:Connect(function(eingabe, vomSpiel)
		if vomSpiel then
			return
		end
		if eingabe.KeyCode == Enum.KeyCode.H or eingabe.KeyCode == Enum.KeyCode.ButtonL3 then
			hupen()
		end
	end)

	for _, p in Workspace:GetDescendants() do
		if p:IsA("ProximityPrompt") then
			pruefePrompt(p)
		end
	end
	Workspace.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") then
			task.defer(pruefePrompt, d)
		end
	end)
end

-- Fährt der eigene Glibb gerade? (für andere Module, z. B. Kamera oder Hinweise)
function Fahren.faehrt(): boolean
	return fahrt ~= nil
end

return Fahren
