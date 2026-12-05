-- Schatzsuche (Bildschirm-Teil): Metalldetektor-Anzeige, Piepen und auftauchende Schatzkisten.
-- Server: src/server/Schatzsuche.luau.
--
-- 1. Detektor: Wer einen hat (Spieler-Attribut Detektor) und auf einer Insel steht, sieht unten ein Kästchen
--    mit fünf Signal-Balken. Der Server schickt die Lage der eigenen Schätze (Remote "Schatz", "Orte").
--    Je näher man dem nächsten Schatz der Insel kommt (höchstens 2 je Insel), desto schneller und höher
--    piept es, und das Lämpchen am Detektor blinkt mit. Ohne Detektor steht dort nur ein Hinweis auf die
--    Bude am Hafen.
-- 2. Kisten: Neue Schatzkisten (Ordner Workspace.Schatzkisten) liegen erst unter dem Sand. Dieser
--    Bildschirm hebt sie mit einer Sandwolke hoch und klappt den Deckel auf (Attribute Auftauchen, Ziel,
--    am Deckel Scharnier). Das sieht jeder in der Nähe.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local InselbootDaten = require(Shared:WaitForChild("Inselboot"))
local Klaenge = require(script.Parent.Klaenge)

local Schatzsuche = {}

local spieler = Players.LocalPlayer
local SCHRIFT = Enum.Font.FredokaOne
local INSEL_RAND = 12 -- wie im Server
local AUFTAUCHEN = 1.5 -- Sekunden, bis die Kiste oben ist
local DECKEL = 0.45 -- Sekunden für das Aufklappen
local FARBE = {
	Flaeche = Color3.fromRGB(255, 250, 236),
	Rand = Color3.fromRGB(255, 196, 80),
	Tinte = Color3.fromRGB(52, 58, 92),
	BalkenAus = Color3.fromRGB(220, 214, 200),
	BalkenAn = {
		Color3.fromRGB(120, 210, 160),
		Color3.fromRGB(170, 220, 110),
		Color3.fromRGB(250, 210, 90),
		Color3.fromRGB(250, 160, 80),
		Color3.fromRGB(240, 100, 100),
	},
	LampeAus = Color3.fromRGB(120, 230, 190),
	LampeAn = Color3.fromRGB(255, 90, 90),
}

local function wert(name: string, standard: number): number
	local c = (Config :: any).Schatz
	local w = if type(c) == "table" then c[name] else nil
	return if type(w) == "number" then w else standard
end

local orte: { [string]: { Vector3 } } = {} -- Insel-Id -> noch versteckte eigene Schätze
local leerBis: { [string]: number } = {} -- Insel-Id -> Serverzeit, ab dann gibt es dort neue Schätze
local kasten: Frame? = nil
local zeile: TextLabel? = nil
local balken: { Frame } = {}
local naechsterPiep = 0
local lampeBis = 0
local gestartet = false

local function serverZeit(): number
	local ok, t = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return if ok and type(t) == "number" then t else os.clock()
end

---------------------------------------------------------------- Anzeige

local function baueAnzeige()
	local g = Instance.new("ScreenGui")
	g.Name = "JellySchatzsuche"
	g.ResetOnSpawn = false
	g.DisplayOrder = 1
	local k = Instance.new("Frame")
	k.Name = "Detektor"
	k.AnchorPoint = Vector2.new(0.5, 1)
	k.Position = UDim2.new(0.5, 0, 1, -18)
	k.Size = UDim2.fromOffset(300, 74)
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
	local t = Instance.new("TextLabel")
	t.Name = "Text"
	t.Position = UDim2.fromOffset(12, 6)
	t.Size = UDim2.new(1, -24, 0, 26)
	t.BackgroundTransparency = 1
	t.Font = SCHRIFT
	t.TextSize = 18
	t.TextWrapped = true
	t.TextColor3 = FARBE.Tinte
	t.Text = "🔎 Metalldetektor"
	t.Parent = k
	for i = 1, 5 do
		local b = Instance.new("Frame")
		b.Name = "Balken" .. i
		b.AnchorPoint = Vector2.new(0, 1)
		b.Position = UDim2.new(0.5, -95 + (i - 1) * 40, 1, -8)
		b.Size = UDim2.fromOffset(30, 8 + i * 5)
		b.BackgroundColor3 = FARBE.BalkenAus
		b.BorderSizePixel = 0
		local e = Instance.new("UICorner")
		e.CornerRadius = UDim.new(0, 4)
		e.Parent = b
		b.Parent = k
		balken[i] = b
	end
	g.Parent = spieler:WaitForChild("PlayerGui")
	kasten, zeile = k, t
end

local function setzeBalken(signal: number)
	local an = math.ceil(signal * 5 - 1e-6)
	for i, b in balken do
		b.BackgroundColor3 = if i <= an then FARBE.BalkenAn[i] else FARBE.BalkenAus
	end
end

-- Lämpchen am eigenen Detektor kurz rot blinken lassen
local function lampe(an: boolean)
	local character = spieler.Character
	local detektor = character and character:FindFirstChild("Metalldetektor")
	local anzeige = detektor and detektor:FindFirstChild("Anzeige")
	if anzeige and anzeige:IsA("BasePart") then
		anzeige.Color = if an then FARBE.LampeAn else FARBE.LampeAus
	end
end

local function schritt()
	if not (kasten and zeile) then
		return
	end
	local character = spieler.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (wurzel and wurzel:IsA("BasePart") and humanoid) or humanoid.SeatPart ~= nil then
		kasten.Visible = false
		return
	end
	local pos = wurzel.Position
	local insel = InselbootDaten.inselAn(pos.X, pos.Z, INSEL_RAND)
	if not insel then
		kasten.Visible = false
		return
	end
	kasten.Visible = true
	if spieler:GetAttribute("Detektor") ~= true then
		zeile.Text = "Hier liegen Schätze im Sand! Einen Metalldetektor gibt es am Hafen."
		zeile.Size = UDim2.new(1, -24, 0, 56)
		setzeBalken(0)
		for _, b in balken do
			b.Visible = false
		end
		return
	end
	zeile.Size = UDim2.new(1, -24, 0, 26)
	for _, b in balken do
		b.Visible = true
	end
	local jetzt = os.clock()
	if lampeBis > 0 and jetzt > lampeBis then
		lampeBis = 0
		lampe(false)
	end
	local liste = orte[insel.id]
	if not liste then
		zeile.Text = "🔎 Der Detektor sucht ..."
		setzeBalken(0)
		return
	end
	if #liste == 0 then
		local rest = math.max(0, (leerBis[insel.id] or 0) - serverZeit())
		zeile.Text = string.format(
			"🏝️ Alles ausgegraben! Neue Schätze in %d:%02d",
			math.floor(rest / 60),
			math.floor(rest % 60)
		)
		setzeBalken(0)
		return
	end
	-- der Detektor zeigt den nächsten Schatz
	local d = math.huge
	for _, schatz in liste do
		d = math.min(d, Vector3.new(pos.X - schatz.X, 0, pos.Z - schatz.Z).Magnitude)
	end
	local reichweite = wert("Reichweite", 45)
	local signal = math.clamp(1 - d / reichweite, 0, 1)
	setzeBalken(signal)
	if signal <= 0 then
		zeile.Text = string.format(
			"🔎 Kein Signal. Lauf herum! (%d %s hier)",
			#liste,
			if #liste == 1 then "Schatz" else "Schätze"
		)
		return
	elseif signal < 0.4 then
		zeile.Text = "🔎 Piep ... da ist was!"
	elseif signal < 0.7 then
		zeile.Text = "🔎 Wärmer!"
	elseif signal < 0.9 then
		zeile.Text = "🔥 Ganz heiß!"
	else
		zeile.Text = "💰 Genau hier!"
	end
	if jetzt >= naechsterPiep then
		local pause = 1.2 - 0.98 * (signal ^ 0.8) -- direkt über dem Schatz gut 4-mal pro Sekunde
		naechsterPiep = jetzt + pause
		Klaenge.spiele("DetektorPiep", 1 + math.floor(signal * 9))
		lampe(true)
		lampeBis = jetzt + math.min(0.08, pause * 0.5)
	end
end

---------------------------------------------------------------- Kisten

local function wolke(ort: Vector3, farbe: Color3, textur: string, anzahl: number, tempo: number)
	local p = Instance.new("Part")
	p.Name = "SchatzWolke"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(1, 1, 1)
	p.CFrame = CFrame.new(ort)
	local e = Instance.new("ParticleEmitter")
	e.Texture = textur
	e.Color = ColorSequence.new(farbe)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 2.6) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.8, 1.4)
	e.Speed = NumberRange.new(tempo * 0.5, tempo)
	e.SpreadAngle = Vector2.new(60, 60)
	e.Rate = 0
	e.Acceleration = Vector3.new(0, -6, 0)
	e.Parent = p
	p.Parent = Workspace
	e:Emit(anzahl)
	task.delay(2.5, function()
		p:Destroy()
	end)
end

local function kisteAuftauchen(kiste: Instance)
	if not kiste:IsA("Model") then
		return
	end
	local ziel = kiste:GetAttribute("Ziel")
	local start = kiste:GetAttribute("Auftauchen")
	if typeof(ziel) ~= "CFrame" or type(start) ~= "number" then
		return
	end
	local deckel = kiste:FindFirstChild("Deckel")
	local scharnier = deckel and deckel:GetAttribute("Scharnier")
	local deckelTeile: { { teil: BasePart, rel: CFrame } } = {}
	if deckel and typeof(scharnier) == "CFrame" then
		-- Lage der Deckelteile relativ zum Scharnier, wenn die Kiste oben ist
		local versatz = ziel * kiste:GetPivot():Inverse()
		for _, t in deckel:GetDescendants() do
			if t:IsA("BasePart") then
				table.insert(deckelTeile, { teil = t, rel = scharnier:Inverse() * (versatz * t.CFrame) })
			end
		end
	end
	local alt = serverZeit() - start
	if alt > AUFTAUCHEN + DECKEL + 0.5 then
		-- schon lange oben (z. B. gerade erst in die Nähe gekommen)
		kiste:PivotTo(ziel)
		for _, d in deckelTeile do
			d.teil.CFrame = (scharnier :: CFrame) * CFrame.Angles(math.rad(110), 0, 0) * d.rel
		end
		return
	end
	local kamera = Workspace.CurrentCamera
	local nah = kamera and (kamera.Focus.Position - ziel.Position).Magnitude < 120
	if nah then
		wolke(
			ziel.Position + Vector3.new(0, 0.5, 0),
			Color3.fromRGB(240, 222, 178),
			"rbxasset://textures/particles/smoke_main.dds",
			18,
			8
		)
	end
	local glitzer = false
	local verbindung
	verbindung = RunService.RenderStepped:Connect(function()
		if not kiste.Parent then
			verbindung:Disconnect()
			return
		end
		local t = serverZeit() - start
		local k = math.clamp(t / AUFTAUCHEN, 0, 1)
		local hoch = 1 - (1 - k) ^ 3
		local wackeln = if k < 1 then math.sin(t * 40) * 0.04 * (1 - k) else 0
		kiste:PivotTo(ziel * CFrame.new(0, -4.5 * (1 - hoch), 0) * CFrame.Angles(0, 0, wackeln))
		if t >= AUFTAUCHEN then
			local d = math.clamp((t - AUFTAUCHEN) / DECKEL, 0, 1)
			local winkel = math.rad(110) * (1 - (1 - d) ^ 2)
			for _, e in deckelTeile do
				e.teil.CFrame = (scharnier :: CFrame) * CFrame.Angles(winkel, 0, 0) * e.rel
			end
			if not glitzer then
				glitzer = true
				if nah then
					wolke(
						ziel.Position + Vector3.new(0, 2.6, 0),
						Color3.fromRGB(255, 226, 120),
						"rbxasset://textures/particles/sparkles_main.dds",
						30,
						12
					)
				end
			end
			if d >= 1 then
				verbindung:Disconnect()
			end
		end
	end)
end

---------------------------------------------------------------- Start

function Schatzsuche.start()
	if gestartet then
		return
	end
	gestartet = true
	baueAnzeige()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	task.spawn(function()
		local r = remotes:WaitForChild("Schatz", 30)
		if r and r:IsA("RemoteEvent") then
			r.OnClientEvent:Connect(function(art, daten, sperre)
				if art == "Orte" and type(daten) == "table" then
					local neu = {}
					for id, l in daten do
						if type(id) == "string" and type(l) == "table" then
							local liste = {}
							for _, p in l do
								if typeof(p) == "Vector3" then
									table.insert(liste, p)
								end
							end
							neu[id] = liste
						end
					end
					orte = neu
					local bis = {}
					if type(sperre) == "table" then
						for id, t in sperre do
							if type(id) == "string" and type(t) == "number" then
								bis[id] = t
							end
						end
					end
					leerBis = bis
				end
			end)
		end
	end)
	task.spawn(function()
		local ordner = Workspace:WaitForChild("Schatzkisten", 60)
		if not ordner then
			return
		end
		ordner.ChildAdded:Connect(function(kiste)
			-- Der Detektor schweigt, solange die Kiste auftaucht (sonst piept er in die Fanfare hinein)
			naechsterPiep = os.clock() + AUFTAUCHEN + 2
			-- Attribute kommen evtl. einen Moment später an
			task.defer(function()
				local ok, fehler = pcall(kisteAuftauchen, kiste)
				if not ok then
					warn("[Schatzsuche] Kiste: " .. tostring(fehler))
				end
			end)
		end)
		for _, kiste in ordner:GetChildren() do
			pcall(kisteAuftauchen, kiste)
		end
	end)
	local warte = 0
	RunService.Heartbeat:Connect(function(dt)
		warte -= dt
		if warte > 0 then
			return
		end
		warte = 0.05
		local ok, fehler = pcall(schritt)
		if not ok then
			warn("[Schatzsuche] " .. tostring(fehler))
		end
	end)
end

return Schatzsuche
