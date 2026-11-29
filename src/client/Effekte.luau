-- Effekte: kleine Partikel- und Gelee-Effekte, nur als Optik auf dem eigenen Bildschirm.
--
-- 1. Staubwolke beim Landen (stärker bei hohem Fall, Farbe passt zum Boden).
-- 2. "Plopp": Gelee-Spritzer in der Farbe des Glibbs, wenn ein Glibb in der Nähe umplumpst
--    (Charakter-Attribut "Ragdoll" wird true). Gilt für alle Glibbs, auch für Bewohner.
-- 3. Glitzer-Spur, solange der Speed-Booster läuft (Spieler-Attribut "BoosterBis") oder man den
--    Turbo-Glibb-Pass hat (Spieler-Attribut "TurboPass").
-- 4. Platsch beim Eintauchen ins Wasser.
--
-- Alle Effekt-Teile werden nur lokal erzeugt (Ordner "GlibbEffekte" in Workspace) und räumen sich
-- selbst wieder weg. Spur und Glitzer hängen am HumanoidRootPart, weil die sichtbaren Gelee-Teile
-- der Figur sich ändern können.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Effekte = {}

---------------------------------------------------------------- Einstellungen

local TEX_RAUCH = "rbxasset://textures/particles/smoke_main.dds"
local TEX_GLITZER = "rbxasset://textures/particles/sparkles_main.dds"
local TON_PLATSCH = "rbxasset://sounds/impact_water.mp3"
local TON_PLOPP = "rbxasset://sounds/splat.wav" -- saftiges Gelee-Platsch beim Umplumpsen

local STAUB_AB = 26 -- Fallgeschwindigkeit (Studs/s), ab der beim Landen Staub aufwirbelt
local STAUB_VOLL = 90 -- ab hier volle Staubwolke
local PLOPP_REICHWEITE = 140 -- Glibbs weiter weg von der Kamera bekommen keinen Plopp
local MAX_TROPFEN = 80 -- höchstens so viele Gelee-Tropfen gleichzeitig
local TROPFEN_SCHWERKRAFT = 95
local PLATSCH_SPERRE = 0.6 -- Sekunden zwischen zwei Platschern
local SPUR_PRUEFEN = 0.2 -- wie oft (Sekunden) Booster/Turbo geprüft werden

local WEISS = Color3.fromRGB(255, 255, 255)
local STAUB_STANDARD = Color3.fromRGB(236, 228, 216)
local WASSER_GISCHT = Color3.fromRGB(226, 247, 255)
local WASSER_TROPFEN = Color3.fromRGB(190, 236, 255)

-- Spur in weichen Pastell-Regenbogenfarben
local SPUR_FARBEN = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 196, 232)),
	ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 226, 170)),
	ColorSequenceKeypoint.new(0.7, Color3.fromRGB(176, 240, 214)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(176, 214, 255)),
})
local GLITZER_FARBEN = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 250, 214)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 214, 240)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(200, 236, 255)),
})

---------------------------------------------------------------- Hilfsfunktionen

local spieler = Players.LocalPlayer
local effektOrdner: Folder? = nil

local function ordner(): Folder
	local f = effektOrdner
	if f and f.Parent then
		return f
	end
	local neu = Instance.new("Folder")
	neu.Name = "GlibbEffekte"
	neu.Parent = workspace
	effektOrdner = neu
	return neu
end

local function setzeSicher(objekt: Instance, eigenschaft: string, wert: any)
	pcall(function()
		(objekt :: any)[eigenschaft] = wert
	end)
end

local function zahlenFolge(werte: { { number } }): NumberSequence
	local punkte = {}
	for _, w in werte do
		table.insert(punkte, NumberSequenceKeypoint.new(w[1], w[2]))
	end
	return NumberSequence.new(punkte)
end

-- Unsichtbares, verankertes Teil als Quelle für einen einmaligen Effekt.
-- Räumt sich nach "lebensdauer" Sekunden selbst weg.
local function ankerTeil(cframe: CFrame, groesse: Vector3, lebensdauer: number): Part
	local p = Instance.new("Part")
	p.Name = "EffektQuelle"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = groesse
	p.CFrame = cframe
	p.Parent = ordner()
	Debris:AddItem(p, lebensdauer)
	return p
end

-- Ein Partikel-Sender ohne Dauerausstoß (Rate 0), der nur per :Emit() feuert.
-- Es werden nur altbekannte ParticleEmitter-Eigenschaften benutzt, deshalb direkt gesetzt.
local function sender(parent: Instance, eigenschaften: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.LockedToPart = false
	for name, wert in eigenschaften do
		(e :: any)[name] = wert
	end
	e.Parent = parent
	return e
end

-- Klänge laufen über die SoundGroup "JellyEffekte" aus Klaenge.luau (gleiche Lautstärke wie die
-- anderen Effekt-Klänge). Fehlt das Modul, klingt es trotzdem, nur ohne Gruppe.
local Klaenge: any = nil
do
	local ok, ergebnis = pcall(function()
		local modul = script.Parent:FindFirstChild("Klaenge")
		return if modul and modul:IsA("ModuleScript") then require(modul) else nil
	end)
	if ok and typeof(ergebnis) == "table" then
		Klaenge = ergebnis
	end
end
local function effektGruppe(): SoundGroup?
	local k = Klaenge
	if not (k and typeof(k.gruppe) == "function") then
		return nil
	end
	local ok, g = pcall(k.gruppe, "JellyEffekte")
	return if ok and typeof(g) == "Instance" and g:IsA("SoundGroup") then g else nil
end

local function ton(parent: Instance, id: string, lautstaerke: number, tempo: number)
	local s = Instance.new("Sound")
	s.Name = "EffektKlang"
	s.SoundId = id
	s.Volume = lautstaerke
	s.PlaybackSpeed = tempo
	setzeSicher(s, "SoundGroup", effektGruppe())
	setzeSicher(s, "RollOffMinDistance", 8)
	setzeSicher(s, "RollOffMaxDistance", 90)
	s.Parent = parent
	pcall(function()
		s:Play()
	end)
end

-- Strahl-Einstellungen: ignoriert die angegebenen Figuren und die Effekte selbst, trifft Wasser
local function strahlParams(ignorieren: { Instance }): RaycastParams
	local params = RaycastParams.new()
	local liste = table.clone(ignorieren)
	table.insert(liste, ordner())
	params.FilterDescendantsInstances = liste
	local ok = pcall(function()
		params.FilterType = Enum.RaycastFilterType.Exclude
	end)
	if not ok then
		pcall(function()
			params.FilterType = (Enum.RaycastFilterType :: any).Blacklist
		end)
	end
	params.IgnoreWater = false
	return params
end

-- Strahl senkrecht nach unten
local function bodenUnter(von: Vector3, laenge: number, params: RaycastParams): RaycastResult?
	local ergebnis: RaycastResult? = nil
	pcall(function()
		ergebnis = workspace:Raycast(von, Vector3.new(0, -laenge, 0), params)
	end)
	return ergebnis
end

local function istWasser(treffer: RaycastResult?): boolean
	return treffer ~= nil and treffer.Material == Enum.Material.Water
end

-- Wartet (höchstens "sekunden"), bis ein Model in Workspace hängt. true = ist drin.
local function warteAufWorkspace(model: Model, sekunden: number): boolean
	local start = os.clock()
	while not model:IsDescendantOf(workspace) do
		local vergangen = os.clock() - start
		-- zu lange gewartet, oder seit einer Sekunde ohne Parent (also wieder entfernt)
		if vergangen > sekunden or (model.Parent == nil and vergangen > 1) then
			return false
		end
		task.wait(0.1)
	end
	return true
end

local function kameraPosition(): Vector3?
	local kamera = workspace.CurrentCamera
	if kamera then
		return kamera.CFrame.Position
	end
	return nil
end

---------------------------------------------------------------- Animierte Teile (Tropfen, Wellenringe)

type Tropfen = {
	teil: Part,
	mesh: SpecialMesh,
	pos: Vector3,
	vel: Vector3,
	radius: number,
	alter: number,
	boden: number,
	wasser: boolean,
	gelandet: number?,
}

type Ring = {
	teil: Part,
	pos: Vector3,
	alter: number,
	dauer: number,
	start: number,
	ende: number,
	transparenz: number,
}

local tropfenListe: { Tropfen } = {}
local ringListe: { Ring } = {}

local AUFRECHT = CFrame.Angles(0, 0, math.pi / 2) -- Zylinder-Achse senkrecht stellen

local function weichAus(k: number): number
	return 1 - (1 - k) * (1 - k)
end

-- Ein kleiner Gelee-Tropfen, der im Bogen fliegt und am Boden zur Pfütze zerläuft
local function neuerTropfen(pos: Vector3, vel: Vector3, radius: number, farbe: Color3, boden: number, wasser: boolean)
	if #tropfenListe >= MAX_TROPFEN then
		return
	end
	local p = Instance.new("Part")
	p.Name = "GeleeTropfen"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = farbe
	p.Transparency = 0.12
	p.Reflectance = 0.12
	p.Size = Vector3.new(1, 1, 1)
	p.CFrame = CFrame.new(pos)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = Vector3.new(radius * 2, radius * 2, radius * 2)
	mesh.Parent = p
	p.Parent = ordner()
	-- Sicherheitsnetz, falls die Animation einmal nicht weiterläuft
	Debris:AddItem(p, 4)
	table.insert(tropfenListe, {
		teil = p,
		mesh = mesh,
		pos = pos,
		vel = vel,
		radius = radius,
		alter = 0,
		boden = boden,
		wasser = wasser,
		gelandet = nil,
	})
end

-- Flache Scheibe, die sich ausbreitet und verblasst (Welle auf dem Wasser, Gelee-Klecks)
local function neuerRing(pos: Vector3, farbe: Color3, start: number, ende: number, dauer: number, transparenz: number)
	local p = Instance.new("Part")
	p.Name = "EffektRing"
	p.Shape = Enum.PartType.Cylinder
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = farbe
	p.Transparency = transparenz
	p.Size = Vector3.new(0.08, start, start)
	p.CFrame = CFrame.new(pos) * AUFRECHT
	p.Parent = ordner()
	Debris:AddItem(p, dauer + 1)
	table.insert(ringListe, {
		teil = p,
		pos = pos,
		alter = 0,
		dauer = dauer,
		start = start,
		ende = ende,
		transparenz = transparenz,
	})
end

local function tropfenSchritt(t: Tropfen, dt: number): boolean
	t.alter += dt
	if not t.teil.Parent then
		return true
	end
	local d = t.radius * 2
	local gelandet = t.gelandet
	if gelandet == nil then
		t.vel -= Vector3.new(0, TROPFEN_SCHWERKRAFT * dt, 0)
		t.pos += t.vel * dt
		if t.vel.Y < 0 and t.pos.Y <= t.boden + t.radius * 0.5 then
			t.gelandet = t.alter
			t.pos = Vector3.new(t.pos.X, t.boden, t.pos.Z)
		end
		-- Im Flug leicht in die Länge gezogen
		local streck = math.clamp(math.abs(t.vel.Y) * 0.012, 0, 0.6)
		t.mesh.Scale = Vector3.new(d * (1 - streck * 0.35), d * (1 + streck), d * (1 - streck * 0.35))
		t.teil.CFrame = CFrame.new(t.pos)
		return t.alter > 2.5
	end

	local seit = t.alter - gelandet
	if t.wasser then
		-- Im Wasser versinkt der Tropfen einfach schnell
		local k = math.clamp(seit / 0.18, 0, 1)
		t.mesh.Scale = Vector3.new(d * (1 + k), d * (1 - k * 0.9), d * (1 + k))
		t.teil.Transparency = 0.12 + 0.88 * k
		return k >= 1
	end
	-- Pfütze: schnell breit platschen, nachwabbeln, dann schrumpfen und verblassen
	local breit = 1 + 1.3 * math.min(seit / 0.07, 1)
	local wabbel = math.sin(seit * 30) * math.exp(-seit * 7) * 0.22
	local schwund = math.clamp((seit - 0.45) / 0.75, 0, 1)
	local quer = d * (breit + wabbel) * (1 - schwund * 0.6)
	local hoch = d * 0.18 * (1 - wabbel)
	t.mesh.Scale = Vector3.new(quer, hoch, quer)
	t.teil.CFrame = CFrame.new(t.pos.X, t.boden + hoch * 0.5, t.pos.Z)
	t.teil.Transparency = 0.12 + 0.88 * schwund
	return seit > 1.2
end

local function ringSchritt(r: Ring, dt: number): boolean
	r.alter += dt
	if not r.teil.Parent then
		return true
	end
	local k = math.clamp(r.alter / r.dauer, 0, 1)
	local d = r.start + (r.ende - r.start) * weichAus(k)
	r.teil.Size = Vector3.new(0.08, d, d)
	r.teil.CFrame = CFrame.new(r.pos) * AUFRECHT
	r.teil.Transparency = r.transparenz + (1 - r.transparenz) * k
	return k >= 1
end

local function animationSchritt(dt: number)
	local i = 1
	while i <= #tropfenListe do
		local t = tropfenListe[i]
		if tropfenSchritt(t, dt) then
			t.teil:Destroy()
			tropfenListe[i] = tropfenListe[#tropfenListe]
			tropfenListe[#tropfenListe] = nil
		else
			i += 1
		end
	end
	i = 1
	while i <= #ringListe do
		local r = ringListe[i]
		if ringSchritt(r, dt) then
			r.teil:Destroy()
			ringListe[i] = ringListe[#ringListe]
			ringListe[#ringListe] = nil
		else
			i += 1
		end
	end
end

---------------------------------------------------------------- Staubwolke

-- Staubfarbe nach Untergrund: Bauteile färben den Staub, Gelände nach Material
local STAUB_FARBEN: { [EnumItem]: Color3 } = {}
for name, farbe in
	{
		Sand = Color3.fromRGB(242, 226, 190),
		Grass = Color3.fromRGB(224, 238, 206),
		Ground = Color3.fromRGB(226, 208, 182),
		Mud = Color3.fromRGB(208, 188, 164),
		Rock = Color3.fromRGB(228, 226, 224),
		Basalt = Color3.fromRGB(214, 212, 214),
		Asphalt = Color3.fromRGB(226, 226, 232),
		Concrete = Color3.fromRGB(232, 232, 236),
	}
do
	pcall(function()
		STAUB_FARBEN[(Enum.Material :: any)[name]] = farbe
	end)
end

local function staubFarbe(treffer: RaycastResult?): Color3
	if not treffer then
		return STAUB_STANDARD
	end
	local teil = treffer.Instance
	if teil and teil:IsA("BasePart") and not teil:IsA("Terrain") then
		return teil.Color:Lerp(WEISS, 0.55)
	end
	return STAUB_FARBEN[treffer.Material] or STAUB_STANDARD
end

-- staerke: 0 (kleiner Hopser) bis 1 (Sturz aus großer Höhe)
local function staubwolke(pos: Vector3, staerke: number, farbe: Color3)
	local breite = 2.4 + 2.6 * staerke
	local quelle = ankerTeil(CFrame.new(pos + Vector3.new(0, 0.3, 0)), Vector3.new(breite, 0.2, breite), 2.5)
	local e = sender(quelle, {
		Texture = TEX_RAUCH,
		Color = ColorSequence.new(farbe),
		Size = zahlenFolge({ { 0, 0.9 + 0.6 * staerke }, { 0.35, 2 + 1.6 * staerke }, { 1, 2.8 + 2.4 * staerke } }),
		Transparency = zahlenFolge({ { 0, 0.3 }, { 0.5, 0.6 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.45, 0.85 + 0.4 * staerke),
		Speed = NumberRange.new(5 + 6 * staerke, 9 + 13 * staerke),
		SpreadAngle = Vector2.new(85, 85),
		EmissionDirection = Enum.NormalId.Top,
		Acceleration = Vector3.new(0, 3, 0),
		Drag = 5,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-80, 80),
		LightInfluence = 0.7,
		LightEmission = 0.05,
		ZOffset = 0.2,
	})
	e:Emit(math.floor(8 + 16 * staerke))
	-- Bei richtig hohem Fall zusätzlich eine flache Druckwelle über den Boden
	if staerke > 0.55 then
		neuerRing(pos + Vector3.new(0, 0.06, 0), farbe, 1.5, 9 + 6 * staerke, 0.45, 0.6)
	end
end

---------------------------------------------------------------- Plopp (Gelee-Spritzer)

-- naehe: 1 = direkt bei der Kamera, 0 = am Rand der Reichweite (weniger Tropfen)
local function ploppAn(pos: Vector3, farbe: Color3, ignorieren: { Instance }, naehe: number)
	local treffer = bodenUnter(pos + Vector3.new(0, 1, 0), 14, strahlParams(ignorieren))
	-- Kein Boden in Reichweite (umgeplumpst in der Luft): Tropfen fallen einfach weg, keine Pfütze in der Luft
	local boden = if treffer then treffer.Position.Y else -math.huge
	local wasser = istWasser(treffer)
	local hell = farbe:Lerp(WEISS, 0.4)

	local anzahl = math.floor(6 + 8 * naehe)
	for i = 1, anzahl do
		local winkel = (i / anzahl) * math.pi * 2 + math.random() * 0.6
		local seitlich = 6 + math.random() * 9
		local hoch = 14 + math.random() * 14
		local richtung = Vector3.new(math.cos(winkel), 0.6, math.sin(winkel))
		local vel = Vector3.new(math.cos(winkel) * seitlich, hoch, math.sin(winkel) * seitlich)
		local radius = 0.16 + math.random() * 0.2
		local start = pos + Vector3.new(0, 0.6, 0) + richtung.Unit * 1.2
		neuerTropfen(start, vel, radius, if i % 3 == 0 then hell else farbe, boden, wasser)
	end

	-- Klecks am Boden, ein Hauch Glitzer und ein weiches "Plopp"
	if treffer and not wasser then
		neuerRing(Vector3.new(pos.X, boden + 0.05, pos.Z), farbe, 1, 4.5, 0.55, 0.4)
	end
	local quelle = ankerTeil(CFrame.new(pos + Vector3.new(0, 0.6, 0)), Vector3.new(1.5, 1.5, 1.5), 2.5)
	sender(quelle, {
		Texture = TEX_GLITZER,
		Color = ColorSequence.new(WEISS, hell),
		Size = zahlenFolge({ { 0, 0.6 }, { 1, 0 } }),
		Transparency = zahlenFolge({ { 0, 0 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.4, 0.7),
		Speed = NumberRange.new(6, 12),
		SpreadAngle = Vector2.new(180, 180),
		LightEmission = 0.8,
		Drag = 3,
	}):Emit(10)
	sender(quelle, {
		Texture = TEX_RAUCH,
		Color = ColorSequence.new(hell),
		Size = zahlenFolge({ { 0, 1 }, { 1, 3 } }),
		Transparency = zahlenFolge({ { 0, 0.55 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.3, 0.5),
		Speed = NumberRange.new(3, 5),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 4,
		LightInfluence = 0.6,
	}):Emit(5)
	ton(quelle, TON_PLOPP, 0.22 + 0.2 * naehe, 0.85 + math.random() * 0.3)
end

---------------------------------------------------------------- Platsch (Wasser)

-- pos liegt auf der Wasseroberfläche; staerke 0..1
local function platsch(pos: Vector3, staerke: number)
	local quelle = ankerTeil(CFrame.new(pos + Vector3.new(0, 0.2, 0)), Vector3.new(2.4, 0.2, 2.4), 2.5)
	sender(quelle, {
		Texture = TEX_RAUCH,
		Color = ColorSequence.new(WASSER_GISCHT),
		Size = zahlenFolge({ { 0, 0.7 }, { 0.5, 1.8 }, { 1, 2.6 } }),
		Transparency = zahlenFolge({ { 0, 0.2 }, { 0.6, 0.55 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.45, 0.8),
		Speed = NumberRange.new(7 + 8 * staerke, 12 + 12 * staerke),
		SpreadAngle = Vector2.new(22, 22),
		EmissionDirection = Enum.NormalId.Top,
		Acceleration = Vector3.new(0, -55, 0),
		Drag = 1.2,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-60, 60),
		LightInfluence = 0.5,
		LightEmission = 0.15,
	}):Emit(math.floor(8 + 12 * staerke))
	sender(quelle, {
		Texture = TEX_GLITZER,
		Color = ColorSequence.new(WASSER_TROPFEN, WEISS),
		Size = zahlenFolge({ { 0, 0.55 }, { 1, 0.15 } }),
		Transparency = zahlenFolge({ { 0, 0 }, { 0.8, 0.2 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.6, 1),
		Speed = NumberRange.new(9 + 6 * staerke, 15 + 12 * staerke),
		SpreadAngle = Vector2.new(40, 40),
		EmissionDirection = Enum.NormalId.Top,
		Acceleration = Vector3.new(0, -75, 0),
		LightEmission = 0.6,
	}):Emit(math.floor(12 + 16 * staerke))
	neuerRing(pos + Vector3.new(0, 0.05, 0), WASSER_GISCHT, 2, 8 + 6 * staerke, 0.7, 0.35)
	task.delay(0.14, function()
		neuerRing(pos + Vector3.new(0, 0.07, 0), WEISS, 1, 4.5 + 3 * staerke, 0.55, 0.5)
	end)
	ton(quelle, TON_PLATSCH, 0.2 + 0.3 * staerke, 0.95 + math.random() * 0.15)
end

---------------------------------------------------------------- Glitzer-Spur

type Spur = {
	wurzel: BasePart,
	trail: Trail,
	glitzer: ParticleEmitter,
	teile: { Instance },
	aktiv: boolean,
	rate: number,
}

local spur: Spur? = nil
local spurZeit = 0

local function anhaenger(name: string, wurzel: BasePart, pos: Vector3): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.Position = pos
	a.Parent = wurzel
	return a
end

-- Trail mit zwei Attachments am HumanoidRootPart (Band vom Bauch bis zur Brust, leicht hinten),
-- dazu ein Glitzer-Sender in der Mitte. Startet ausgeschaltet.
local function baueSpur(wurzel: BasePart): Spur
	local unten = anhaenger("GlibbSpurUnten", wurzel, Vector3.new(0, -1.5, 0.4))
	local oben = anhaenger("GlibbSpurOben", wurzel, Vector3.new(0, 0.3, 0.4))
	local mitte = anhaenger("GlibbGlitzer", wurzel, Vector3.new(0, -0.6, 0))

	local trail = Instance.new("Trail")
	trail.Name = "GlibbSpur"
	trail.Attachment0 = unten
	trail.Attachment1 = oben
	trail.Color = SPUR_FARBEN
	trail.Transparency = zahlenFolge({ { 0, 0.35 }, { 0.5, 0.65 }, { 1, 1 } })
	trail.Lifetime = 0.45
	trail.MinLength = 0.1
	trail.FaceCamera = false
	trail.LightEmission = 0.6
	trail.LightInfluence = 0.2
	setzeSicher(trail, "WidthScale", zahlenFolge({ { 0, 1 }, { 1, 0.25 } }))
	trail.Enabled = false
	trail.Parent = wurzel

	local glitzer = sender(mitte, {
		Texture = TEX_GLITZER,
		Color = GLITZER_FARBEN,
		Size = zahlenFolge({ { 0, 0.5 }, { 0.5, 0.35 }, { 1, 0 } }),
		Transparency = zahlenFolge({ { 0, 0 }, { 0.7, 0.2 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.5, 0.9),
		Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(180, 180),
		Acceleration = Vector3.new(0, -2, 0),
		Drag = 2,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-120, 120),
		LightEmission = 1,
		LightInfluence = 0,
	})

	return {
		wurzel = wurzel,
		trail = trail,
		glitzer = glitzer,
		teile = { trail, unten, oben, mitte },
		aktiv = false,
		rate = 0,
	}
end

local function entferneSpur()
	local s = spur
	spur = nil
	if s then
		for _, teil in s.teile do
			pcall(function()
				teil:Destroy()
			end)
		end
	end
end

local function spurSollAn(): boolean
	if spieler:GetAttribute("TurboPass") == true then
		return true
	end
	local bis = spieler:GetAttribute("BoosterBis")
	if typeof(bis) == "number" then
		local ok, jetzt = pcall(function()
			return workspace:GetServerTimeNow()
		end)
		if ok and typeof(jetzt) == "number" and bis > jetzt then
			return true
		end
	end
	return false
end

---------------------------------------------------------------- Eigene Figur beobachten

local figur: Model? = nil
local humanoid: Humanoid? = nil
local wurzel: BasePart? = nil
local figurParams: RaycastParams? = nil
local figurVerbindungen: { RBXScriptConnection } = {}
local zustand: Enum.HumanoidStateType? = nil
local tiefsterFall = 0 -- negativste Y-Geschwindigkeit im aktuellen Fall
local letzterPlatsch = -100
local tot = false

local beobachteGlibb: (Model) -> () -- weiter unten

local function trenneFigur()
	for _, c in figurVerbindungen do
		c:Disconnect()
	end
	table.clear(figurVerbindungen)
	entferneSpur()
	figur = nil
	humanoid = nil
	wurzel = nil
	figurParams = nil
	zustand = nil
	tiefsterFall = 0
end

-- Höhe der Fußsohlen, geschätzt aus HumanoidRootPart und HipHeight
local function fussHoehe(w: BasePart, h: Humanoid): number
	return w.Position.Y - w.Size.Y * 0.5 - h.HipHeight
end

local function versuchePlatsch(pos: Vector3, vy: number)
	local jetzt = os.clock()
	if jetzt - letzterPlatsch < PLATSCH_SPERRE then
		return
	end
	letzterPlatsch = jetzt
	platsch(pos, math.clamp((-vy - 4) / 60, 0, 1))
end

local function landung()
	local fall = -tiefsterFall
	tiefsterFall = 0
	local w, h, params = wurzel, humanoid, figurParams
	if fall < STAUB_AB or not (w and h and params) or not w.Parent then
		return
	end
	local staerke = math.clamp((fall - STAUB_AB) / (STAUB_VOLL - STAUB_AB), 0, 1)
	local treffer = bodenUnter(w.Position, w.Size.Y * 0.5 + h.HipHeight + 4, params)
	if istWasser(treffer) then
		return -- im Wasser gibt es einen Platsch statt Staub
	end
	local pos = if treffer then treffer.Position else Vector3.new(w.Position.X, fussHoehe(w, h), w.Position.Z)
	staubwolke(pos, staerke, staubFarbe(treffer))
end

-- Jedes Frame: Fallgeschwindigkeit merken und Eintauchen ins Wasser erkennen
local function figurSchritt(dt: number)
	local w, h, params = wurzel, humanoid, figurParams
	if not (w and h and params) or not w.Parent then
		return
	end
	local vy = w.AssemblyLinearVelocity.Y
	if zustand == Enum.HumanoidStateType.Freefall then
		tiefsterFall = math.min(tiefsterFall, vy)
	end
	-- Schnell nach unten unterwegs (auch umgeplumpst): kurzer Strahl unter die Füße
	if vy < -6 and zustand ~= Enum.HumanoidStateType.Swimming then
		local fuss = fussHoehe(w, h)
		local von = Vector3.new(w.Position.X, fuss + 0.6, w.Position.Z)
		local treffer = bodenUnter(von, 0.8 - vy * dt * 1.5, params)
		if istWasser(treffer) then
			versuchePlatsch((treffer :: RaycastResult).Position, vy)
		end
	end
end

local function zustandGeaendert(neu: Enum.HumanoidStateType)
	local alt = zustand
	zustand = neu
	if neu == Enum.HumanoidStateType.Freefall then
		tiefsterFall = 0
	elseif neu == Enum.HumanoidStateType.Landed then
		landung()
	elseif neu == Enum.HumanoidStateType.Swimming and alt ~= Enum.HumanoidStateType.Swimming then
		local w, h, params = wurzel, humanoid, figurParams
		if w and h and params then
			-- Oberfläche suchen: Strahl von oberhalb der Figur nach unten
			local treffer = bodenUnter(w.Position + Vector3.new(0, 4, 0), 4 + w.Size.Y + h.HipHeight + 4, params)
			local pos = if istWasser(treffer) then (treffer :: RaycastResult).Position else w.Position
			versuchePlatsch(pos, math.min(tiefsterFall, w.AssemblyLinearVelocity.Y))
		end
		tiefsterFall = 0
	end
end

local function beiFigur(character: Model)
	if figur == character then
		return -- dieselbe Figur doppelt gemeldet (z. B. verzögertes CharacterAdded nach dem Start)
	end
	trenneFigur()
	figur = character
	tot = false
	task.spawn(function()
		local h = character:WaitForChild("Humanoid", 15)
		local w = character:WaitForChild("HumanoidRootPart", 15)
		if figur ~= character then
			return -- inzwischen schon wieder neu gespawnt
		end
		if not (h and h:IsA("Humanoid") and w and w:IsA("BasePart")) then
			warn("[Effekte] Figur ohne Humanoid oder HumanoidRootPart, keine Effekte")
			return
		end
		humanoid = h
		wurzel = w
		figurParams = strahlParams({ character })
		zustand = h:GetState()
		table.insert(
			figurVerbindungen,
			h.StateChanged:Connect(function(_alt, neu)
				zustandGeaendert(neu)
			end)
		)
		table.insert(
			figurVerbindungen,
			h.Died:Connect(function()
				tot = true
			end)
		)
		spur = baueSpur(w)
		if warteAufWorkspace(character, 10) and figur == character then
			beobachteGlibb(character)
		end
	end)
end

---------------------------------------------------------------- Alle Glibbs in der Nähe beobachten (Plopp)

local beobachtet: { [Model]: { RBXScriptConnection } } = {}

local function vergiss(model: Model)
	local verbindungen = beobachtet[model]
	if verbindungen then
		beobachtet[model] = nil
		for _, c in verbindungen do
			c:Disconnect()
		end
	end
end

-- Nächstes Model über einem Teil, das einen Humanoid hat (die Figur selbst)
local function glibbModellVon(inst: Instance): Model?
	local m = inst:FindFirstAncestorWhichIsA("Model")
	while m do
		if m:FindFirstChildOfClass("Humanoid") then
			return m
		end
		m = m:FindFirstAncestorWhichIsA("Model")
	end
	return nil
end

-- Farbe des Glibbs: Attribut "GlibbFarbe" (falls gesetzt), sonst das größte sichtbare Gelee-Teil
local function farbeVon(model: Model): Color3
	local attr = model:GetAttribute("GlibbFarbe")
	if typeof(attr) == "Color3" then
		return attr
	end
	local beste: Color3? = nil
	local besteGroesse = 0
	for _, d in model:GetDescendants() do
		if d:IsA("SpecialMesh") and CollectionService:HasTag(d, "GlibbMesh") then
			local teil = d.Parent
			if teil and teil:IsA("BasePart") and teil.Transparency < 0.9 then
				local g = teil.Size * d.Scale
				local volumen = g.X * g.Y * g.Z
				if volumen > besteGroesse then
					besteGroesse = volumen
					beste = teil.Color
				end
			end
		end
	end
	return beste or Config.Farben.Glibb
end

local function ploppFuer(model: Model)
	local teil = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if not (teil and teil:IsA("BasePart")) then
		return -- noch nicht (oder nicht mehr) gestreamt
	end
	local kamera = kameraPosition()
	if not kamera then
		return
	end
	local abstand = (teil.Position - kamera).Magnitude
	if abstand > PLOPP_REICHWEITE then
		return
	end
	local naehe = 1 - math.clamp(abstand / PLOPP_REICHWEITE, 0, 1)
	ploppAn(teil.Position, farbeVon(model), { model }, naehe)
end

beobachteGlibb = function(model: Model)
	if beobachtet[model] or not model:IsDescendantOf(workspace) then
		return
	end
	if not model:FindFirstChildOfClass("Humanoid") then
		return
	end
	local verbindungen: { RBXScriptConnection } = {}
	beobachtet[model] = verbindungen
	local war = model:GetAttribute("Ragdoll") == true
	table.insert(
		verbindungen,
		model:GetAttributeChangedSignal("Ragdoll"):Connect(function()
			local jetzt = model:GetAttribute("Ragdoll") == true
			if jetzt and not war then
				local ok, fehler = pcall(ploppFuer, model)
				if not ok then
					warn("[Effekte] Plopp fehlgeschlagen: " .. tostring(fehler))
				end
			end
			war = jetzt
		end)
	)
	table.insert(
		verbindungen,
		model.AncestryChanged:Connect(function()
			if not model:IsDescendantOf(workspace) then
				vergiss(model)
			end
		end)
	)
end

local function geleeTeilDazu(inst: Instance)
	local model = glibbModellVon(inst)
	if model then
		beobachteGlibb(model)
	end
end

local function spielerDazu(p: Player)
	local function figurDazu(character: Model)
		task.spawn(function()
			character:WaitForChild("Humanoid", 10)
			if warteAufWorkspace(character, 10) then
				beobachteGlibb(character)
			end
		end)
	end
	if p.Character then
		figurDazu(p.Character)
	end
	p.CharacterAdded:Connect(figurDazu)
end

---------------------------------------------------------------- Start

local function spurSchritt()
	local s = spur
	if not s then
		return
	end
	if not s.wurzel.Parent then
		spur = nil
		return
	end
	local an = spurSollAn() and not tot
	if an ~= s.aktiv then
		s.aktiv = an
		s.trail.Enabled = an
		if an then
			s.glitzer:Emit(24) -- kleines "Wusch" beim Einschalten
		end
	end
	local v = s.wurzel.AssemblyLinearVelocity
	local tempo = Vector3.new(v.X, 0, v.Z).Magnitude
	local rate = if an and tempo > 3 then math.floor(10 + tempo * 0.8) else 0
	if rate ~= s.rate then
		s.rate = rate
		s.glitzer.Rate = rate
	end
end

local fehlerGemeldet = false
local function frame(dt: number)
	dt = math.min(dt, 0.1)
	animationSchritt(dt)
	figurSchritt(dt)
	spurZeit += dt
	if spurZeit >= SPUR_PRUEFEN then
		spurZeit = 0
		spurSchritt()
	end
end

local gestartet = false

function Effekte.start()
	if gestartet then
		return
	end
	gestartet = true
	ordner()

	RunService.Heartbeat:Connect(function(dt)
		local ok, fehler = pcall(frame, dt)
		if not ok and not fehlerGemeldet then
			fehlerGemeldet = true -- nur einmal melden, nicht jedes Frame
			warn("[Effekte] Fehler: " .. tostring(fehler))
		end
	end)

	-- Alle Glibbs (Spieler und Bewohner) über ihre Gelee-Teile finden, auch später gestreamte
	for _, m in CollectionService:GetTagged("GlibbMesh") do
		geleeTeilDazu(m)
	end
	CollectionService:GetInstanceAddedSignal("GlibbMesh"):Connect(geleeTeilDazu)
	for _, p in Players:GetPlayers() do
		if p ~= spieler then
			spielerDazu(p)
		end
	end
	Players.PlayerAdded:Connect(spielerDazu)

	-- Eigene Figur: bei jedem Spawn neu verbinden
	spieler.CharacterAdded:Connect(beiFigur)
	spieler.CharacterRemoving:Connect(function(character)
		if figur == character then
			trenneFigur()
		end
		vergiss(character)
	end)
	if spieler.Character then
		beiFigur(spieler.Character)
	end
end

return Effekte
