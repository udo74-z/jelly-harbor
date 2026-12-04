-- Schatzsuche auf den Inseln: Metalldetektor-Bude am Hafen, versteckte Schätze und auftauchende Schatzkisten.
--
-- 1. An der Schatzsucher-Bude auf dem Hafenplatz gibt es den Metalldetektor (Config.Schatz.DetektorPreis).
--    Er wird gespeichert (PlayerData-Fortschritt "Detektor" = 1) und steht als Spieler-Attribut Detektor.
-- 2. Auf jeder Insel liegt für jeden Glibb mit Detektor ein eigener, unsichtbarer Schatz. Der Server schickt
--    seine Lage nur an diesen Spieler (Remote "Schatz", "Orte"); der Bildschirm piept damit (Schatzsuche.luau
--    im Client). Solange man auf einer Insel steht, hält der Glibb den Detektor in der Hand.
-- 3. Steht man direkt über dem Schatz (Config.Schatz.FundRadius), taucht eine Schatzkiste aus dem Sand auf
--    (der Server legt sie unter den Boden, jeder Bildschirm hebt sie hoch, Attribute Auftauchen und Ziel),
--    es gibt Config.Schatz.Lohn Perlen, und ein paar Sekunden später liegt woanders auf der Insel ein neuer Schatz.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local InselbootDaten = require(ReplicatedStorage.Shared.Inselboot)
local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)
local Perlenbucht = require(script.Parent.Zonen.Perlenbucht)

local Schatzsuche = {}

local F = Perlenbucht.Farben
local M = Enum.Material

local TAKT = 0.2
local KISTE_BLEIBT = 8 -- Sekunden, dann verschwindet die Kiste wieder
local TIEFE = 4.5 -- so tief liegt die Kiste, bevor sie auftaucht
local LOHN_NACH = 1.4 -- Sekunden: Perlen, wenn die Kiste oben ist
local BUDE = Vector3.new(-25, 8.45, 247) -- Mitte der Bude auf dem Hafenplatz (Boden)
local INSEL_RAND = 12 -- auch am Strand zählt man noch als "auf der Insel"

local function wert(name: string, standard: number): number
	local c = (Config :: any).Schatz
	local w = if type(c) == "table" then c[name] else nil
	return if type(w) == "number" and w == w then w else standard
end

type Spieler = {
	orte: { [string]: Vector3 }, -- Insel-Id -> Schatz (Boden)
	alt: { [string]: Vector3 }, -- letzter gefundener Schatz je Insel
	sperre: { [string]: number }, -- Insel-Id -> Serverzeit, ab dann gibt es einen neuen Schatz
	letzterFund: number,
	detektor: Model?,
}

local daten: { [Player]: Spieler } = {}
local remote: RemoteEvent? = nil
local kistenOrdner: Folder? = nil
local zufall = Random.new()
local gestartet = false

local function jetzt(): number
	return Workspace:GetServerTimeNow()
end

local function hatDetektor(player: Player): boolean
	return PlayerData.getFortschritt(player, "Detektor") > 0
end

local function zeige(player: Player)
	if player.Parent then
		player:SetAttribute("Detektor", hatDetektor(player))
	end
end

local function datenVon(player: Player): Spieler
	local d = daten[player]
	if not d then
		d = { orte = {}, alt = {}, sperre = {}, letzterFund = 0, detektor = nil }
		daten[player] = d
	end
	return d
end

local function sendeOrte(player: Player)
	local d = daten[player]
	if remote and d and player.Parent then
		pcall(remote.FireClient, remote, player, "Orte", d.orte)
	end
end

-- Abschnitt: Der Metalldetektor ------------------------------------------------------------------

-- Teile des Detektors relativ zum Griff (lokal -Z = nach vorne, die Spule liegt vorne unten)
local DETEKTOR_TEILE = {
	{
		"Griff",
		"Zylinder",
		Vector3.new(0.9, 0.35, 0.35),
		CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(60, 60, 72),
		M.SmoothPlastic,
	},
	{
		"Armstuetze",
		"Block",
		Vector3.new(0.5, 0.15, 0.8),
		CFrame.new(0, 0.2, 0.55),
		Color3.fromRGB(60, 60, 72),
		M.SmoothPlastic,
	},
	{
		"Kasten",
		"Block",
		Vector3.new(0.6, 0.45, 0.7),
		CFrame.new(0, 0.05, -0.55),
		Color3.fromRGB(255, 196, 80),
		M.SmoothPlastic,
	},
	{
		"Anzeige",
		"Block",
		Vector3.new(0.42, 0.05, 0.42),
		CFrame.new(0, 0.29, -0.55),
		Color3.fromRGB(120, 230, 190),
		M.Neon,
	},
	{
		"Stange",
		"Zylinder",
		Vector3.new(3.3, 0.16, 0.16),
		CFrame.new(0, -1.3, -1.6) * CFrame.Angles(math.atan2(-2.6, -2.0), 0, 0) * CFrame.Angles(0, math.pi / 2, 0),
		Color3.fromRGB(200, 204, 214),
		M.Metal,
	},
	{
		"Spule",
		"Zylinder",
		Vector3.new(0.22, 1.8, 1.8),
		CFrame.new(0, -2.6, -2.4) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(110, 200, 210),
		M.SmoothPlastic,
	},
	{
		"Spulenring",
		"Zylinder",
		Vector3.new(0.26, 1.1, 1.1),
		CFrame.new(0, -2.6, -2.4) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(60, 60, 72),
		M.SmoothPlastic,
	},
}

local function detektorTeil(eintrag): Part
	local p = Instance.new("Part")
	p.Name = eintrag[1]
	if eintrag[2] == "Zylinder" then
		p.Shape = Enum.PartType.Cylinder
	end
	p.Size = eintrag[3]
	p.Color = eintrag[5]
	p.Material = eintrag[6]
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CastShadow = false
	return p
end

-- Verankerter Detektor als Deko (Griff bei cf)
local function detektorDeko(eltern: Instance, cf: CFrame): Model
	local m = Instance.new("Model")
	m.Name = "Metalldetektor"
	for _, e in DETEKTOR_TEILE do
		local p = detektorTeil(e)
		p.Anchored = true
		p.CanCollide = false
		p.CFrame = cf * e[4]
		p.Parent = m
	end
	m.Parent = eltern
	return m
end

-- Detektor in die Hand: an die HumanoidRootPart geschweißt (Weld mit festem C0, unabhängig von der Lage in der Welt)
local function detektorAnlegen(player: Player, d: Spieler)
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (wurzel and wurzel:IsA("BasePart") and humanoid) then
		return
	end
	if d.detektor and d.detektor.Parent == character then
		return
	end
	if d.detektor then
		d.detektor:Destroy()
	end
	local bodenAbstand = humanoid.HipHeight + wurzel.Size.Y / 2
	local griffLage = CFrame.new(-1.25, -bodenAbstand + 3.05, -0.9)
	local m = Instance.new("Model")
	m.Name = "Metalldetektor"
	local griffDrehung: CFrame = DETEKTOR_TEILE[1][4]
	local griff: Part? = nil
	for i, e in DETEKTOR_TEILE do
		local p = detektorTeil(e)
		p.Anchored = false
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.CFrame = wurzel.CFrame * griffLage * e[4]
		local w = Instance.new("Weld")
		w.Name = "Halt"
		if i == 1 then
			griff = p
			w.Part0 = wurzel
			w.C0 = griffLage * e[4]
		else
			w.Part0 = griff
			w.C0 = griffDrehung:Inverse() * e[4]
		end
		w.Part1 = p
		w.Parent = p
		p.Parent = m
	end
	m.Parent = character
	d.detektor = m
end

local function detektorWeg(d: Spieler)
	if d.detektor then
		d.detektor:Destroy()
		d.detektor = nil
	end
end

-- Abschnitt: Bude am Hafen -----------------------------------------------------------------------

local function kaufen(player: Player)
	if not Jobs.nahGenug(player, BUDE + Vector3.new(4, 3, 0), 16) then
		return
	end
	if not PlayerData.get(player) then
		Jobs.meldung(player, "Dein Spielstand lädt noch. Versuch es gleich nochmal!")
		Jobs.klang(player, "Nein")
		return
	end
	if hatDetektor(player) then
		Jobs.meldung(player, "Du hast schon einen Metalldetektor. Ab mit dem Inselboot zu den Inseln!")
		return
	end
	local preis = math.max(0, math.floor(wert("DetektorPreis", 150)))
	if not PlayerData.ausgeben(player, preis) then
		Jobs.meldung(
			player,
			string.format(
				"Der Metalldetektor kostet %d Perlen. Dir fehlen noch %d.",
				preis,
				preis - PlayerData.getPerlen(player)
			)
		)
		Jobs.klang(player, "Nein")
		return
	end
	PlayerData.setFortschritt(player, "Detektor", 1)
	zeige(player)
	Jobs.klang(player, "Gekauft")
	Jobs.meldung(player, "Dein Metalldetektor! Fahr mit dem Inselboot zu einer Insel und such nach Schätzen.")
end

local function baueBude(eltern: Instance)
	local B = Perlenbucht.Bauer.neu(1)
	local m = Instance.new("Model")
	m.Name = "Schatzsucherbude"
	m.Parent = eltern
	-- Die Bude schaut nach Osten (zum Hafentor). Lokal: -Z = vorne (Osten), +X = Süden.
	local cf = CFrame.lookAt(BUDE, BUDE + Vector3.xAxis)
	local function T(name, form, groesse, lage, farbe, material, kollision)
		return B:teil(m, name, form, groesse, cf * lage, farbe, material, kollision)
	end
	local tuerkis = Color3.fromRGB(110, 200, 210)
	local sand = Color3.fromRGB(240, 222, 178)
	T("Boden", "Block", Vector3.new(5, 0.3, 7), CFrame.new(0, 0.15, 0), F.holzHell, M.WoodPlanks, true)
	T("Rueckwand", "Block", Vector3.new(5, 6.4, 0.4), CFrame.new(0, 3.2, 3.3), F.holz, M.WoodPlanks, true)
	for _, x in { -2.3, 2.3 } do
		T("Seitenwand", "Block", Vector3.new(0.4, 6.4, 6.6), CFrame.new(x, 3.2, 0), F.holz, M.WoodPlanks, true)
	end
	-- Theke vorne
	T("Theke", "Block", Vector3.new(4.2, 2.6, 1.1), CFrame.new(0, 1.3, -3), sand, M.WoodPlanks, true)
	local platte =
		T("Thekenplatte", "Block", Vector3.new(4.8, 0.25, 1.5), CFrame.new(0, 2.72, -3), F.holzDunkel, M.Wood, true)
	-- gestreiftes Vordach, schräg nach vorne
	for i = 0, 4 do
		T(
			"Vordach",
			"Block",
			Vector3.new(1.05, 0.2, 4.6),
			CFrame.new(-2.1 + i * 1.05, 6.9, -2.6) * CFrame.Angles(math.rad(-14), 0, 0),
			if i % 2 == 0 then tuerkis else F.weiss,
			M.Fabric
		)
	end
	T("Dach", "Block", Vector3.new(5.4, 0.3, 4), CFrame.new(0, 6.55, 1.6), tuerkis)
	-- Schild oben
	local schild = T("Schild", "Block", Vector3.new(5.6, 1.4, 0.25), CFrame.new(0, 8.1, -0.6), F.creme)
	B:schrift(schild, "🔎 Schatzsucher-Bude", Enum.NormalId.Front, F.dunkel, 40)
	-- Preisschild an der Theke
	local preis = T("Preisschild", "Block", Vector3.new(3.4, 0.9, 0.1), CFrame.new(0, 1.6, -3.6), F.weiss)
	B:schrift(
		preis,
		string.format("Metalldetektor %d 💎", wert("DetektorPreis", 150)),
		Enum.NormalId.Front,
		F.dunkel,
		40
	)
	-- Schatzkarte an der Rückwand
	local karte = T(
		"Schatzkarte",
		"Block",
		Vector3.new(2.6, 1.8, 0.08),
		CFrame.new(0.6, 4.2, 3.06),
		Color3.fromRGB(245, 228, 190)
	)
	B:schrift(karte, "🗺️ ✖", Enum.NormalId.Front, F.rot, 40)
	-- zwei Detektoren zum Anschauen: einer auf der Theke, einer an der Wand
	detektorDeko(m, (platte.CFrame * CFrame.new(-1.1, 0.4, 0.2)) * CFrame.Angles(math.rad(-70), math.rad(30), 0))
	detektorDeko(m, cf * CFrame.new(-1.1, 4.8, 2.6))
	-- Schaufel in der Ecke
	B:stab(
		m,
		"Schaufelstiel",
		(cf * CFrame.new(1.6, 0.4, 2.4)).Position,
		(cf * CFrame.new(1.9, 3.6, 2.9)).Position,
		0.2,
		F.holz,
		M.Wood,
		"Zylinder"
	)
	T("Schaufelblatt", "Block", Vector3.new(0.9, 1, 0.1), CFrame.new(1.55, 0.7, 2.35), F.metall, M.Metal)
	-- Prompt an der Theke
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DetektorPrompt"
	prompt.ActionText = "Metalldetektor kaufen"
	prompt.ObjectText = string.format("%d Perlen", wert("DetektorPreis", 150))
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = platte
	prompt.Triggered:Connect(function(player)
		local ok, fehler = pcall(kaufen, player)
		if not ok then
			warn("[Schatzsuche] kaufen: " .. tostring(fehler))
		end
	end)
end

-- Abschnitt: Schätze -----------------------------------------------------------------------------

local function bodenY(x: number, z: number): number
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Include
	p.FilterDescendantsInstances = { Workspace.Terrain }
	local ok, treffer = pcall(function()
		return Workspace:Raycast(Vector3.new(x, 80, z), Vector3.new(0, -140, 0), p)
	end)
	if ok and treffer then
		return treffer.Position.Y
	end
	return Weltkarte.hoehe(x, z)
end

-- Ist an (x, y, z) Platz für eine Kiste? (keine Palme, Hütte, kein Steg ...)
local function frei(pos: Vector3): boolean
	local o = OverlapParams.new()
	local ausnahmen = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ausnahmen, p.Character)
		end
	end
	o.FilterType = Enum.RaycastFilterType.Exclude
	o.FilterDescendantsInstances = ausnahmen
	local ok, teile = pcall(function()
		return Workspace:GetPartBoundsInBox(CFrame.new(pos + Vector3.new(0, 3, 0)), Vector3.new(7, 5.5, 7), o)
	end)
	if not ok then
		return true
	end
	for _, t in teile do
		if t ~= Workspace.Terrain and t.Transparency < 1 then
			return false
		end
	end
	return true
end

local function neuerSchatz(insel, alt: Vector3?): Vector3?
	local minAbstand = wert("MinAbstand", 22)
	for versuch = 1, 60 do
		local w = zufall:NextNumber(0, math.pi * 2)
		local r = math.sqrt(zufall:NextNumber()) * insel.r * 0.9
		local x, z = insel.x + math.cos(w) * r, insel.z + math.sin(w) * r
		if Weltkarte.hoehe(x, z) < 1.6 then
			continue
		end
		-- nicht unter der Deko-Schatzkiste in der Mitte der Schatzinsel
		if insel.id == "Schatzinsel" and (x - insel.x) ^ 2 + (z - insel.z) ^ 2 < 10 * 10 then
			continue
		end
		local a = if versuch < 40 then minAbstand else minAbstand * 0.5
		if alt and (Vector3.new(x, 0, z) - Vector3.new(alt.X, 0, alt.Z)).Magnitude < a then
			continue
		end
		local y = bodenY(x, z)
		if y < 1 then
			continue
		end
		local p = Vector3.new(x, y, z)
		if frei(p) then
			return p
		end
	end
	return nil
end

-- Schatzkiste bauen (geschlossen). Der Deckel ist ein eigenes Model "Deckel" mit dem Attribut Scharnier.
local function baueKiste(eltern: Instance, cf: CFrame): Model
	local B = Perlenbucht.Bauer.neu(1)
	local m = Instance.new("Model")
	m.Name = "Schatzkiste"
	local braun = Color3.fromRGB(150, 100, 70)
	local function T(name, form, groesse, lage, farbe, material, kollision, eltern2)
		return B:teil(eltern2 or m, name, form, groesse, cf * lage, farbe, material, kollision)
	end
	local wurzel = T("Truhe", "Block", Vector3.new(4, 2.2, 2.8), CFrame.new(0, 1.1, 0), braun, M.WoodPlanks, true)
	for _, x in { -1.35, 1.35 } do
		T("Beschlag", "Block", Vector3.new(0.35, 2.26, 2.86), CFrame.new(x, 1.1, 0), F.gold, M.Metal)
	end
	-- Perlen und Münzen innen (sieht man, wenn der Deckel aufgeht)
	for ix = -1, 1 do
		T("Perle", "Ball", Vector3.new(0.8, 0.8, 0.8), CFrame.new(ix * 1.05, 2.15, -0.3), F.weiss, M.Neon)
		T(
			"Muenze",
			"Zylinder",
			Vector3.new(0.15, 0.7, 0.7),
			CFrame.new(ix * 1.05 + 0.4, 2.2, 0.5) * CFrame.Angles(0, ix, 0.3),
			F.gold,
			M.Metal
		)
	end
	local glanz = T(
		"Perlenglanz",
		"Ball",
		Vector3.new(1.1, 1.1, 1.1),
		CFrame.new(0, 2.35, 0.1),
		Color3.fromRGB(255, 230, 245),
		M.Neon
	)
	B:licht(glanz, Color3.fromRGB(255, 220, 160), 16, 1.6)
	local l = glanz:FindFirstChildOfClass("PointLight")
	if l then
		l.Enabled = true
	end
	-- Deckel: Scharnier an der oberen Hinterkante (lokal +Z = hinten)
	local deckel = Instance.new("Model")
	deckel.Name = "Deckel"
	deckel.Parent = m
	local scharnier = cf * CFrame.new(0, 2.2, 1.4)
	deckel:SetAttribute("Scharnier", scharnier)
	T("Deckel", "Block", Vector3.new(4, 0.5, 2.8), CFrame.new(0, 2.45, 0), braun, M.WoodPlanks, true, deckel)
	T("Deckelwoelbung", "Zylinder", Vector3.new(4, 1, 2.8), CFrame.new(0, 2.6, 0), braun, M.WoodPlanks, false, deckel)
	T(
		"Deckelbeschlag",
		"Block",
		Vector3.new(4.06, 0.56, 0.35),
		CFrame.new(0, 2.5, -1.25),
		F.gold,
		M.Metal,
		false,
		deckel
	)
	T("Schloss", "Block", Vector3.new(0.7, 0.8, 0.25), CFrame.new(0, 2.0, -1.5), F.gold, M.Metal, false, deckel)
	m.PrimaryPart = wurzel
	wurzel.PivotOffset = CFrame.new(0, -1.1, 0) -- Drehpunkt = Boden-Mitte (cf), nicht die Mitte der Truhe
	m.Parent = eltern
	return m
end

local function gefunden(player: Player, d: Spieler, inselId: string, schatz: Vector3)
	d.orte[inselId] = nil
	d.alt[inselId] = schatz
	d.sperre[inselId] = jetzt() + wert("NeuNach", 3)
	d.letzterFund = jetzt()
	sendeOrte(player)
	-- Kiste: liegt zuerst unter dem Sand, jeder Bildschirm hebt sie hoch (Attribute Auftauchen, Ziel).
	-- Sie kommt direkt vor dem Glibb hoch (nicht in seinem Bauch), mit der Vorderseite zu ihm.
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	local vorne = Vector3.xAxis
	local stand = schatz
	if wurzel and wurzel:IsA("BasePart") then
		local l = wurzel.CFrame.LookVector
		if Vector3.new(l.X, 0, l.Z).Magnitude > 0.1 then
			vorne = Vector3.new(l.X, 0, l.Z).Unit
		end
		stand = wurzel.Position
	end
	local x, z = stand.X + vorne.X * 3.4, stand.Z + vorne.Z * 3.4
	local y = bodenY(x, z) - 0.3
	local ziel = CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x, y, z) - vorne)
	if kistenOrdner then
		local kiste = baueKiste(kistenOrdner, ziel)
		kiste:SetAttribute("Ziel", ziel)
		kiste:SetAttribute("Auftauchen", jetzt())
		kiste:SetAttribute("Besitzer", player.UserId)
		kiste:PivotTo(ziel - Vector3.new(0, TIEFE, 0))
		task.delay(KISTE_BLEIBT, function()
			kiste:Destroy()
		end)
	end
	Jobs.klang(player, "SchatzAuf")
	task.delay(LOHN_NACH, function()
		if not player.Parent then
			return
		end
		local lohn = math.max(0, math.floor(wert("Lohn", 50)))
		PlayerData.addPerlen(player, lohn)
		local zahl = PlayerData.getFortschritt(player, "Schaetze") + 1
		PlayerData.setFortschritt(player, "Schaetze", zahl)
		player:SetAttribute("Schaetze", zahl)
		Jobs.klang(player, "Bonus", lohn)
		Jobs.meldung(player, string.format("💰 Schatz gefunden! +%d Perlen (dein %d. Schatz)", lohn, zahl))
	end)
end

local function pruefeSpieler(player: Player)
	local d = datenVon(player)
	if not hatDetektor(player) then
		detektorWeg(d)
		return
	end
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (wurzel and wurzel:IsA("BasePart") and humanoid and humanoid.Health > 0) then
		return
	end
	local pos = wurzel.Position
	local insel = InselbootDaten.inselAn(pos.X, pos.Z, INSEL_RAND)
	local sitzt = humanoid.SeatPart ~= nil
	if not insel or sitzt then
		detektorWeg(d)
		return
	end
	detektorAnlegen(player, d)
	local id = insel.id
	local schatz = d.orte[id]
	if not schatz then
		if (d.sperre[id] or 0) > jetzt() then
			return
		end
		schatz = neuerSchatz(insel, d.alt[id])
		if schatz then
			d.orte[id] = schatz
			sendeOrte(player)
		else
			d.sperre[id] = jetzt() + 5
		end
		return
	end
	local dx, dz = pos.X - schatz.X, pos.Z - schatz.Z
	local fundR = wert("FundRadius", 3.2)
	if dx * dx + dz * dz <= fundR * fundR and math.abs(pos.Y - schatz.Y) < 9 and jetzt() - d.letzterFund > 2 then
		gefunden(player, d, id, schatz)
	end
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function Schatzsuche.init(welt: any, remotes: { [string]: RemoteEvent })
	if gestartet then
		return
	end
	gestartet = true
	remote = remotes.Schatz
	local wurzel = if type(welt) == "table" and typeof(welt.Ordner) == "Instance" then welt.Ordner else Workspace
	local ok, fehler = pcall(baueBude, wurzel)
	if not ok then
		warn("[Schatzsuche] Bude: " .. tostring(fehler))
	end
	local ordner = Instance.new("Folder")
	ordner.Name = "Schatzkisten"
	ordner.Parent = Workspace
	kistenOrdner = ordner
	PlayerData.beimLaden(function(player)
		zeige(player)
		player:SetAttribute("Schaetze", PlayerData.getFortschritt(player, "Schaetze"))
	end)
	Players.PlayerRemoving:Connect(function(player)
		local d = daten[player]
		if d then
			detektorWeg(d)
		end
		daten[player] = nil
	end)
	-- Neue Figur: der alte Detektor ist mit der alten Figur weg, die Schätze bleiben
	Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function()
			local d = daten[player]
			if d then
				d.detektor = nil
			end
			sendeOrte(player)
		end)
	end)
	for _, player in Players:GetPlayers() do
		player.CharacterAdded:Connect(function()
			local d = daten[player]
			if d then
				d.detektor = nil
			end
		end)
	end
	task.spawn(function()
		while true do
			task.wait(TAKT)
			for _, player in Players:GetPlayers() do
				local ok2, fehler2 = pcall(pruefeSpieler, player)
				if not ok2 then
					warn("[Schatzsuche] " .. tostring(fehler2))
				end
			end
		end
	end)
	print("[Schatzsuche] bereit")
end

-- Nur für Tests (Studio): Detektor schenken, Schätze sehen
Schatzsuche._intern = {
	daten = daten,
	pruefe = pruefeSpieler,
	schenke = function(player: Player)
		PlayerData.setFortschritt(player, "Detektor", 1)
		zeige(player)
	end,
}

return Schatzsuche
