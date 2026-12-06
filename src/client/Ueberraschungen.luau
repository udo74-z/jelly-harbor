-- Überraschungen auf dem Bildschirm (Gegenstück zu src/server/Ueberraschungen.luau):
--   * Goldene Gelee-Bohnen schweben und drehen sich, gefundene sieht man selbst nicht mehr.
--   * Pudding-Trampolin (Tag "Trampolin"): hüpfen, mehrere Sprünge hintereinander werden höher.
--     Nach dem Hüpfen landet man weich (Spieler-Attribut WeichLandenBis, liest Main.client.luau).
--   * Töne der singenden Muscheln an ihrer Stelle in der Welt.
--   * Konfetti über den ganzen Bildschirm (geheimer Knopf, alle Bohnen gefunden).
--   * Nachts Glühwürmchen am Teich im Wackelwald.
-- Nur eingebaute Klänge und Texturen (rbxasset://), alles mit pcall geschützt.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Klaenge = require(script.Parent.Klaenge)

local Ueberraschungen = {}

local spieler = Players.LocalPlayer

-- Trampolin: Sprungtempo je Stufe (Studs/s). Höhe etwa v² / (2 * 196): 8, 13, 20, 26 Studs
local SPRUNG = { 56, 72, 88, 100 }
local KETTE_SEKUNDEN = 2.2 -- so schnell muss der nächste Sprung kommen, damit es höher geht
local WEICH_SEKUNDEN = 3.5 -- so lange nach dem letzten Sprung landet man weich
local SPRUNG_KLANG = "rbxasset://sounds/short spring sound.wav"
local TON_KLANG = "rbxasset://sounds/electronicpingshort.wav"
local TON_HOERWEITE = 140
local BOHNEN_SICHTWEITE = 260

local KONFETTI_FARBEN = {
	Color3.fromRGB(255, 170, 196),
	Color3.fromRGB(255, 218, 158),
	Color3.fromRGB(181, 234, 215),
	Color3.fromRGB(178, 221, 247),
	Color3.fromRGB(226, 194, 255),
	Color3.fromRGB(255, 241, 168),
	Color3.fromRGB(110, 170, 255),
}

local gefunden: { [number]: boolean } = {}
local bohnen: { [BasePart]: { mitte: Vector3, phase: number } } = {}
local trampoline: { BasePart } = {}
local stufe = 0
local letzterSprung = -math.huge

---------------------------------------------------------------- Klang an einer Stelle

local function klangBei(pos: Vector3, id: string, tempo: number, laut: number)
	local a = Instance.new("Attachment")
	a.WorldPosition = pos
	a.Parent = Workspace.Terrain
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = laut
	s.PlaybackSpeed = tempo
	s.RollOffMinDistance = 12
	s.RollOffMaxDistance = TON_HOERWEITE
	local g = Klaenge.gruppe("JellyEffekte")
	if g then
		s.SoundGroup = g
	end
	s.Parent = a
	s:Play()
	task.delay(3, function()
		a:Destroy()
	end)
end

---------------------------------------------------------------- Goldene Bohnen

local function bohneZeigen(b: BasePart, zeigen: boolean)
	b.LocalTransparencyModifier = if zeigen then 0 else 1
	for _, d in b:GetChildren() do
		if d:IsA("PointLight") or d:IsA("ParticleEmitter") then
			d.Enabled = zeigen
		end
	end
end

local function bohneDazu(b: Instance)
	if not b:IsA("BasePart") then
		return
	end
	local mitte = b:GetAttribute("Mitte")
	bohnen[b] = { mitte = if typeof(mitte) == "Vector3" then mitte else b.Position, phase = math.random() * 6.28 }
	local nr = b:GetAttribute("Nr")
	if typeof(nr) == "number" and gefunden[nr] then
		bohneZeigen(b, false)
	end
end

local function bohneMitNr(nr: number): BasePart?
	for b in bohnen do
		if b:GetAttribute("Nr") == nr then
			return b
		end
	end
	return nil
end

local function allesAusblenden()
	for b in bohnen do
		local nr = b:GetAttribute("Nr")
		bohneZeigen(b, not (typeof(nr) == "number" and gefunden[nr]))
	end
end

local function bohnenBewegen()
	local kamera = Workspace.CurrentCamera
	if not kamera then
		return
	end
	local t = os.clock()
	local auge = kamera.CFrame.Position
	local uhr = Lighting.ClockTime
	local nacht = uhr >= 18.5 or uhr < 6
	for b, d in bohnen do
		if not b.Parent then
			bohnen[b] = nil
			continue
		end
		if (d.mitte - auge).Magnitude > BOHNEN_SICHTWEITE then
			continue
		end
		local hoch = math.sin(t * 2 + d.phase) * 0.35
		b.CFrame = CFrame.new(d.mitte + Vector3.new(0, hoch, 0)) * CFrame.Angles(0, t * 1.6 + d.phase, math.rad(20))
		local licht = b:FindFirstChildOfClass("PointLight")
		if licht then
			licht.Brightness = if nacht then 2 else 0.8
			licht.Range = if nacht then 11 else 7
		end
	end
end

-- Kleiner Glitzer-Puff, wo die Bohne war (nur auf diesem Bildschirm)
local function puff(pos: Vector3)
	local a = Instance.new("Attachment")
	a.WorldPosition = pos
	a.Parent = Workspace.Terrain
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(255, 220, 110))
	e.LightEmission = 1
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	e.Lifetime = NumberRange.new(0.5, 0.9)
	e.Speed = NumberRange.new(6, 10)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rate = 0
	e.Parent = a
	e:Emit(30)
	task.delay(1.5, function()
		a:Destroy()
	end)
end

---------------------------------------------------------------- Trampolin

local function trampolinDazu(t: Instance)
	if t:IsA("BasePart") and not table.find(trampoline, t) then
		table.insert(trampoline, t)
	end
end

local function wackeln(t: BasePart)
	local normal = t:GetAttribute("NormalGroesse")
	if typeof(normal) ~= "Vector3" then
		normal = t.Size
		t:SetAttribute("NormalGroesse", normal)
	end
	local n = normal :: Vector3
	t.Size = Vector3.new(n.X * 0.65, n.Y * 1.04, n.Z * 1.04)
	TweenService:Create(t, TweenInfo.new(0.45, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), { Size = n }):Play()
end

local function trampolinPruefen()
	local figur = spieler.Character
	local humanoid = figur and figur:FindFirstChildOfClass("Humanoid")
	local wurzel = figur and figur:FindFirstChild("HumanoidRootPart")
	if not humanoid or not wurzel or not wurzel:IsA("BasePart") then
		return
	end
	if humanoid.Health <= 0 or humanoid.Sit or figur:GetAttribute("Ragdoll") == true then
		return
	end
	local jetzt = os.clock()
	if jetzt - letzterSprung < 0.3 then
		return
	end
	local pos = wurzel.Position
	local v = wurzel.AssemblyLinearVelocity
	if v.Y > 2 then
		return
	end
	for _, t in trampoline do
		if not t.Parent then
			continue
		end
		local oben = t:GetAttribute("Oben")
		local radius = t:GetAttribute("Radius")
		if typeof(oben) ~= "number" or typeof(radius) ~= "number" then
			continue
		end
		local dx, dz = pos.X - t.Position.X, pos.Z - t.Position.Z
		local ueber = pos.Y - oben
		if dx * dx + dz * dz < radius * radius and ueber > 0 and ueber < humanoid.HipHeight + 3.5 then
			stufe = if jetzt - letzterSprung < KETTE_SEKUNDEN then math.min(stufe + 1, #SPRUNG) else 1
			letzterSprung = jetzt
			spieler:SetAttribute("WeichLandenBis", jetzt + WEICH_SEKUNDEN + stufe * 0.6)
			humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			wurzel.AssemblyLinearVelocity = Vector3.new(v.X, SPRUNG[stufe], v.Z)
			klangBei(t.Position, SPRUNG_KLANG, 0.85 + stufe * 0.12, 0.45)
			wackeln(t)
			if stufe == #SPRUNG then
				puff(pos)
			end
			return
		end
	end
end

---------------------------------------------------------------- Konfetti

local function konfetti()
	local gui = spieler:FindFirstChildOfClass("PlayerGui")
	if not gui then
		return
	end
	local sg = Instance.new("ScreenGui")
	sg.Name = "Konfetti"
	sg.IgnoreGuiInset = true
	sg.ResetOnSpawn = false
	sg.DisplayOrder = 50
	sg.Parent = gui
	for _ = 1, 90 do
		local f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.BackgroundColor3 = KONFETTI_FARBEN[math.random(#KONFETTI_FARBEN)]
		f.Size = UDim2.fromOffset(math.random(8, 14), math.random(14, 22))
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		local x = math.random()
		f.Position = UDim2.fromScale(x, -0.05 - math.random() * 0.3)
		f.Rotation = math.random(0, 360)
		f.Parent = sg
		local dauer = 2.2 + math.random() * 1.6
		TweenService:Create(f, TweenInfo.new(dauer, Enum.EasingStyle.Sine, Enum.EasingDirection.In), {
			Position = UDim2.fromScale(x + (math.random() - 0.5) * 0.25, 1.08),
			Rotation = f.Rotation + math.random(-540, 540),
		}):Play()
	end
	Klaenge.spiele("Gekauft")
	task.delay(4.2, function()
		sg:Destroy()
	end)
end

---------------------------------------------------------------- Glühwürmchen am Teich

local function gluehwuermchenBauen(): { ParticleEmitter }
	local liste = {}
	local ok, Weltkarte = pcall(require, ReplicatedStorage.Shared.Weltkarte)
	if not ok or type(Weltkarte) ~= "table" or type(Weltkarte.Teich) ~= "table" then
		return liste
	end
	local T = Weltkarte.Teich
	local ordner = Instance.new("Folder")
	ordner.Name = "Gluehwuermchen"
	ordner.Parent = Workspace
	for i = 1, 8 do
		local w = i / 8 * math.pi * 2
		local r = T.r + 4 + (i % 3) * 5
		local x, z = T.x + math.cos(w) * r, T.z + math.sin(w) * r
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Transparency = 1
		p.Size = Vector3.new(14, 4, 14)
		p.CFrame = CFrame.new(x, Weltkarte.hoehe(x, z) + 3.5, z)
		p.Parent = ordner
		local e = Instance.new("ParticleEmitter")
		e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		e.Color = ColorSequence.new(Color3.fromRGB(220, 255, 140))
		e.LightEmission = 1
		e.LightInfluence = 0
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.3, 0.35),
			NumberSequenceKeypoint.new(0.7, 0.25),
			NumberSequenceKeypoint.new(1, 0),
		})
		e.Lifetime = NumberRange.new(3, 5)
		e.Rate = 2.5
		e.Speed = NumberRange.new(0.4, 1.2)
		e.SpreadAngle = Vector2.new(180, 180)
		e.Acceleration = Vector3.new(0, 0.3, 0)
		e.Enabled = false
		e.Parent = p
		table.insert(liste, e)
	end
	return liste
end

---------------------------------------------------------------- Nachrichten vom Server

local function nachricht(d: any)
	if type(d) ~= "table" then
		return
	end
	if d.art == "Bohnen" and type(d.gefunden) == "table" then
		for _, nr in d.gefunden do
			if typeof(nr) == "number" then
				gefunden[nr] = true
			end
		end
		allesAusblenden()
	elseif d.art == "Bohne" and typeof(d.nr) == "number" then
		gefunden[d.nr] = true
		local b = bohneMitNr(d.nr)
		if b then
			puff(b.Position)
			bohneZeigen(b, false)
		end
	elseif d.art == "Ton" and typeof(d.pos) == "Vector3" and typeof(d.tempo) == "number" then
		local kamera = Workspace.CurrentCamera
		if kamera and (kamera.CFrame.Position - d.pos).Magnitude < TON_HOERWEITE + 40 then
			klangBei(d.pos, TON_KLANG, math.clamp(d.tempo, 0.5, 2), if typeof(d.laut) == "number" then d.laut else 0.5)
		end
	elseif d.art == "Konfetti" then
		if d.nurBei == nil or d.nurBei == spieler.UserId then
			konfetti()
		end
	end
end

function Ueberraschungen.start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
	task.spawn(function()
		local r = remotes and remotes:WaitForChild("Ueberraschung", 60)
		if r and r:IsA("RemoteEvent") then
			r.OnClientEvent:Connect(function(d)
				local ok, fehler = pcall(nachricht, d)
				if not ok then
					warn("[Ueberraschungen] " .. tostring(fehler))
				end
			end)
		end
	end)

	for _, b in CollectionService:GetTagged("GoldBohne") do
		bohneDazu(b)
	end
	CollectionService:GetInstanceAddedSignal("GoldBohne"):Connect(bohneDazu)
	for _, t in CollectionService:GetTagged("Trampolin") do
		trampolinDazu(t)
	end
	CollectionService:GetInstanceAddedSignal("Trampolin"):Connect(trampolinDazu)

	local fehlerGemeldet = false
	RunService.Heartbeat:Connect(function()
		local ok, fehler = pcall(function()
			trampolinPruefen()
			bohnenBewegen()
		end)
		if not ok and not fehlerGemeldet then
			fehlerGemeldet = true
			warn("[Ueberraschungen] " .. tostring(fehler))
		end
	end)

	task.spawn(function()
		local ok, liste = pcall(gluehwuermchenBauen)
		if not ok then
			warn("[Ueberraschungen] Glühwürmchen: " .. tostring(liste))
			return
		end
		local an = nil
		while true do
			local uhr = Lighting.ClockTime
			local nacht = uhr >= 19.5 or uhr < 5.5
			if nacht ~= an then
				an = nacht
				for _, e in liste do
					e.Enabled = nacht
				end
			end
			task.wait(5)
		end
	end)
end

return Ueberraschungen
