-- Überraschungen: kleine Gimmicks und Eastereggs, die man beim Herumlaufen entdeckt.
--
-- (Für Carsten: Spieler bekommen dazu keine Liste, sie sollen es selbst finden.)
--   1. Goldene Gelee-Bohnen: 12 Stück, über die ganze Welt versteckt (Liste BOHNEN). Jede zählt einmal
--      pro Spieler (+10 Perlen). Wer alle 12 hat, bekommt die Krone aus dem Kleiderschrank geschenkt
--      (hat er sie schon: 250 Perlen). Gefundene Bohnen sieht man selbst nicht mehr (Client blendet aus).
--   2. Wunschbrunnen am Marktplatz: 1 Perle hineinwerfen -> Glücksspruch und eine Minute Glitzerspur.
--      Beim 10. Wunsch zwinkert die Glibb-Statue auf dem Brunnen (einmalig +25 Perlen).
--   3. Pudding-Trampolin am Strand der Perlenbucht: hüpfen, jeder Sprung kurz nacheinander höher
--      (das Hüpfen selbst macht der Client, Ueberraschungen.luau im Client-Ordner).
--   4. Singende Muscheln auf der Muschelinsel: fünf Muscheln im Sand spielen Töne, wenn man darauf tritt.
--      Die große Ur-Muschel spielt eine Melodie vor ("Lauschen"). Wer sie nachspielt: einmalig +50 Perlen.
--   5. Geheimer Knopf "NICHT DRÜCKEN" hinter dem Leuchtturm: Konfetti für alle auf dem Server.
--   6. Glühwürmchen nachts am Teich im Wackelwald (nur Client).
--
-- Gespeichert wird im Fortschritt des Spielstands (PlayerData, ganze Zahlen):
--   Bohne1 .. Bohne12 = 1, BohnenFertig = 1, Kleid8 = 1 (Krone, wie aus dem Kleiderschrank),
--   Wuensche = Anzahl, WunschBonus = 1, MuschelLied = 1, GeheimKnopf = Anzahl.
--
-- Alles, was auf dem Festland und den Inseln steht, wird erst gebaut, wenn die Natur fertig ist. Jede Stelle
-- sucht sich dann in ihrer Nähe einen freien Platz (kein Baum, Haus, Zaun ...), damit nichts ineinander steckt.
-- Die gewählten Stellen stehen im Output ("[Ueberraschungen] ...").
--
-- Remote "Ueberraschung" (legt dieses Modul selbst an), Server -> Client:
--   { art = "Bohnen", gefunden = {nr...}, gesamt = 12 }        gefundene Bohnen beim Beitritt
--   { art = "Bohne", nr = nr, anzahl = n, gesamt = 12 }        eben gefunden
--   { art = "Ton", pos = Vector3, tempo = Zahl, laut = Zahl }  Muschel-Ton (alle in der Nähe hören ihn)
--   { art = "Konfetti", wer = Name }                           geheimer Knopf gedrückt (alle)
--   { art = "Zwinkern" }                                       Statue zwinkert (nur Klang beim Wünschenden)

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Weltkarte = require(ReplicatedStorage.Shared.Weltkarte)
local PlayerData = require(script.Parent.PlayerData)

local Ueberraschungen = {}

---------------------------------------------------------------- Einstellungen

local BOHNE_PERLEN = 10
local KRONE_NR = 8 -- Kleidungsstück "Krone" (KleidungDaten.luau)
local KRONE_ERSATZ = 250 -- Perlen, wenn man die Krone schon hat
local BOHNE_ABSTAND = 4.5 -- so nah muss man an eine Bohne kommen

local WUNSCH_PREIS = 1
local WUNSCH_BONUS_AB = 10
local WUNSCH_BONUS = 25
local WUNSCH_PAUSE = 2.5 -- Sekunden zwischen zwei Wünschen eines Spielers
local GLITZER_SEKUNDEN = 60

local MUSCHEL_PERLEN = 50
local KNOPF_PAUSE = 45 -- Sekunden, bis der geheime Knopf wieder geht (für alle)
local TON_HOERWEITE = 140

local NATUR_WARTEN = 300 -- so lange höchstens auf die Natur warten (Sekunden)

-- Die Bohnen: Zielpunkt (x, z), Suchradius r und Höhe hoch, ab der von oben auf den Boden geschaut wird
-- (über Weltkarte.hoehe). hoch muss über Stegen und Plattformen liegen, aber unter Dächern.
-- Ohne hoch darf der Boden höchstens 3 Studs über dem Gelände liegen (keine Dächer).
type BohnenStelle = { name: string, x: number, z: number, r: number, hoch: number? }
local BOHNEN: { BohnenStelle } = {
	{ name = "Marktplatz hinter dem Blumenbeet", x = -16, z = -16, r = 6 },
	{ name = "Hafen am Ende des Querstegs", x = 18, z = 338, r = 5, hoch = 12 },
	{ name = "Wackelhausen im Park", x = 330, z = -560, r = 30 },
	{ name = "Glibbwiese hinter den Gärten", x = -600, z = -330, r = 25 },
	{ name = "Baumhausdorf unter den Baumhäusern", x = -575, z = -650, r = 25 },
	{ name = "Beerenhof beim Ziehbrunnen", x = -720, z = -110, r = 30 },
	{ name = "Wabbel-Werke hinter den Hallen", x = 800, z = -30, r = 35 },
	{ name = "Bergwerk neben dem Stolleneingang", x = -20, z = -700, r = 20 },
	{ name = "Puddingvulkan am Parkplatz", x = 0, z = 0, r = 12, hoch = 4 }, -- Lage: Puddingvulkan.plan().park
	{ name = "Riesenrad-Plattform", x = -620, z = 390, r = 18, hoch = 14 },
	{ name = "Palmeninsel am Strand", x = -270, z = 670, r = 30 },
	{ name = "Schatzinsel bei der großen Kiste", x = 100, z = 800, r = 28 },
}

-- Melodie der Ur-Muschel: Nummern der Muscheln (1 = tiefster Ton)
local MELODIE = { 1, 3, 5, 3, 4, 2 }
-- Tonhöhen der fünf Muscheln (Pentatonik, Faktor auf die Abspielgeschwindigkeit)
local TOENE = { 0.84, 0.94, 1.06, 1.26, 1.41 }
local MUSCHEL_FARBEN = {
	Color3.fromRGB(255, 170, 196),
	Color3.fromRGB(255, 218, 158),
	Color3.fromRGB(181, 234, 215),
	Color3.fromRGB(178, 221, 247),
	Color3.fromRGB(226, 194, 255),
}

local WUENSCHE = {
	"Dein Wunsch blubbert davon. Heute wackelt alles ein bisschen fröhlicher!",
	"Der Brunnen sagt: Wer viel wackelt, fällt weich.",
	"Plopp! Irgendwo auf der Insel freut sich ein Glibb über dich.",
	"Dein Wunsch geht in Erfüllung. Vielleicht. Wahrscheinlich. Ganz bestimmt!",
	"Glück gehabt: Heute schmeckt jede Beere nach Erdbeere.",
	"Der Brunnen gluckst. Das heißt auf Gelee: viel Glück!",
	"Ein guter Wunsch! Die Möwen am Hafen nicken zustimmend.",
	"Wunsch notiert. Bitte etwas Geduld, die Wunschabteilung ist aus Wackelpudding.",
	"Heute ist ein guter Tag, um etwas Neues zu entdecken.",
	"Psst... Man sagt, irgendwo auf der Insel glänzen goldene Gelee-Bohnen.",
	"Psst... Auf der Muschelinsel soll eine Muschel singen.",
	"Dein Wunsch glitzert jetzt eine Minute lang hinter dir her!",
}

---------------------------------------------------------------- Zustand

local remote: RemoteEvent? = nil
local remotes: { [string]: RemoteEvent } = {}
local ordner: Folder? = nil
local gestartet = false
local bohnenTeile: { [number]: BasePart } = {}
local muscheln: { { teil: BasePart, nr: number } } = {}
local muschelMitte: Vector3? = nil
local trittAuf: { [Player]: number } = {} -- auf welcher Muschel der Spieler gerade steht
local gespielt: { [Player]: { number } } = {} -- zuletzt gespielte Muscheln
local letzterWunsch: { [Player]: number } = {}
local knopfFrei = 0
local zufall = Random.new()

---------------------------------------------------------------- Helfer

local function melde(text: string)
	print("[Ueberraschungen] " .. text)
end

local function meldung(player: Player, text: string)
	local r = remotes.Meldung
	if r then
		pcall(function()
			r:FireClient(player, text)
		end)
	end
end

local function klang(player: Player, name: string, wert: number?)
	local r = remotes.Klang
	if r then
		pcall(function()
			r:FireClient(player, name, wert)
		end)
	end
end

local function senden(player: Player?, daten: { [string]: any })
	local r = remote
	if not r then
		return
	end
	pcall(function()
		if player then
			r:FireClient(player, daten)
		else
			r:FireAllClients(daten)
		end
	end)
end

local function teil(
	eltern: Instance,
	name: string,
	groesse: Vector3,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	form: string?
): Part
	local p = Instance.new("Part")
	p.Name = name
	if form == "Ball" then
		p.Shape = Enum.PartType.Ball
	elseif form == "Zylinder" then
		p.Shape = Enum.PartType.Cylinder
	end
	p.Anchored = true
	p.Size = groesse
	p.CFrame = cf
	p.Color = farbe
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = eltern
	return p
end

-- Ei- oder Bohnenform: Block mit Kugel-Mesh (Ellipsoid in Teilgröße)
local function ei(
	eltern: Instance,
	name: string,
	groesse: Vector3,
	cf: CFrame,
	farbe: Color3,
	material: Enum.Material?
): Part
	local p = teil(eltern, name, groesse, cf, farbe, material)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

local function fein(p: BasePart)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
end

local function wurzelVon(player: Player): BasePart?
	local c = player.Character
	local w = c and c:FindFirstChild("HumanoidRootPart")
	return if w and w:IsA("BasePart") then w else nil
end

-- Alles, was nicht zur Welt gehört: Figuren und unsere eigenen Teile
local function ausnahmen(): { Instance }
	local liste: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(liste, p.Character)
		end
	end
	if ordner then
		table.insert(liste, ordner)
	end
	return liste
end

-- Ordner mit den Bäumen und Büschen (Welt > Festland > NaturFestland), einmal gesucht
local naturGefunden: Instance? = nil
local function naturOrdner(): Instance?
	if naturGefunden and naturGefunden.Parent then
		return naturGefunden
	end
	local welt = Workspace:FindFirstChild("Welt")
	local festland = welt and welt:FindFirstChild("Festland")
	naturGefunden = festland and festland:FindFirstChild("NaturFestland")
	return naturGefunden
end

-- Boden unter (x, z): erster Treffer von oben ab "oben" (Gelände oder Teil; Bäume und Büsche zählen nicht,
-- sonst läge die Bohne in einer Baumkrone). Ohne Treffer (z. B. im Test ohne Gelände): Weltkarte.hoehe.
local function boden(x: number, z: number, oben: number): (Vector3?, Instance?)
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	local liste = ausnahmen()
	local natur = naturOrdner()
	if natur then
		table.insert(liste, natur)
	end
	p.FilterDescendantsInstances = liste
	p.IgnoreWater = true
	local ok, treffer = pcall(function()
		return Workspace:Raycast(Vector3.new(x, oben, z), Vector3.new(0, -(oben + 40), 0), p)
	end)
	if ok and treffer then
		if treffer.Normal.Y < 0.75 then
			return nil, nil -- Hang, Dachschräge oder Wand
		end
		return treffer.Position, treffer.Instance
	end
	local h = Weltkarte.hoehe(x, z)
	return Vector3.new(x, h, z), nil
end

-- Steckt an pos ein Kasten der Größe groesse (Unterkante etwas über pos) in etwas Sichtbarem?
local function frei(pos: Vector3, groesse: Vector3): boolean
	local o = OverlapParams.new()
	o.FilterType = Enum.RaycastFilterType.Exclude
	o.FilterDescendantsInstances = ausnahmen()
	local mitte = pos + Vector3.new(0, 0.35 + groesse.Y / 2, 0)
	local ok, teile = pcall(function()
		return Workspace:GetPartBoundsInBox(CFrame.new(mitte), groesse, o)
	end)
	if not ok then
		return true
	end
	for _, t in teile do
		if t ~= Workspace.Terrain and t.Transparency < 0.95 then
			return false
		end
	end
	return true
end

-- Sucht in Spiralen um (x, z) einen freien Platz: Boden ohne Wasser, nichts im Weg. Liefert die Bodenlage.
-- hoch = Starthöhe des Strahls über Weltkarte.hoehe, oder absolut, wenn startY gesetzt ist.
-- maxUeber: höchstens so weit über Weltkarte.hoehe darf ein Teil-Boden liegen (sonst wäre es ein Dach).
local function freierPlatz(
	x: number,
	z: number,
	r: number,
	hoch: number,
	groesse: Vector3,
	minY: number?,
	startY: number?,
	maxUeber: number?
): Vector3?
	local schritte = math.max(1, math.floor(r / 2))
	local geprueft = 0
	for ring = 0, schritte do
		local radius = ring * r / schritte
		local anzahl = if ring == 0 then 1 else math.max(6, math.floor(radius * 1.2))
		local versatz = zufall:NextNumber(0, math.pi * 2)
		for i = 1, anzahl do
			-- zwischendurch Luft holen: viele Strahlen und Abfragen am Stück würden das Spiel ruckeln lassen
			geprueft += 1
			if geprueft % 12 == 0 then
				task.wait()
			end
			local w = versatz + i / anzahl * math.pi * 2
			local px, pz = x + math.cos(w) * radius, z + math.sin(w) * radius
			local gelaende = Weltkarte.hoehe(px, pz)
			local oben = startY or (math.max(gelaende, 0) + hoch)
			local pos, inst = boden(px, pz, oben)
			if not pos then
				continue
			end
			if maxUeber and inst and inst ~= Workspace.Terrain and pos.Y > math.max(gelaende, 0) + maxUeber then
				continue -- Dach, Mauer oder Kiste: da kommt man nicht hin
			end
			if pos.Y < (minY or 1.2) and not (inst and inst:IsA("BasePart")) then
				continue -- im Meer oder am Wasser
			end
			if inst == nil or inst == Workspace.Terrain then
				if Weltkarte.wasserspiegel(px, pz) then
					continue
				end
			end
			if frei(pos, groesse) then
				return pos
			end
		end
	end
	return nil
end

-- Partikel (nur eingebaute Texturen)
local function glitzer(eltern: Instance, farbe: Color3, rate: number, groesse: number): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Name = "Glitzer"
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(farbe)
	e.LightEmission = 0.8
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.4, groesse),
		NumberSequenceKeypoint.new(1, 0),
	})
	e.Lifetime = NumberRange.new(0.6, 1.2)
	e.Rate = rate
	e.Speed = NumberRange.new(0.5, 1.5)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Parent = eltern
	return e
end

local function schild(eltern: BasePart, text: string, farbe: Color3, seite: Enum.NormalId)
	local gui = Instance.new("SurfaceGui")
	gui.Face = seite
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.6
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = farbe
	l.Text = text
	l.Parent = gui
	gui.Parent = eltern
end

---------------------------------------------------------------- 1. Goldene Gelee-Bohnen

local function anzahlBohnen(player: Player): number
	local n = 0
	for nr = 1, #BOHNEN do
		if PlayerData.getFortschritt(player, "Bohne" .. nr) >= 1 then
			n += 1
		end
	end
	return n
end

local function gefundeneSchicken(player: Player)
	local liste = {}
	for nr = 1, #BOHNEN do
		if PlayerData.getFortschritt(player, "Bohne" .. nr) >= 1 then
			table.insert(liste, nr)
		end
	end
	senden(player, { art = "Bohnen", gefunden = liste, gesamt = #BOHNEN })
end

local function alleBohnen(player: Player)
	if PlayerData.getFortschritt(player, "BohnenFertig") >= 1 then
		return
	end
	PlayerData.setFortschritt(player, "BohnenFertig", 1)
	if PlayerData.getFortschritt(player, "Kleid" .. KRONE_NR) >= 1 then
		PlayerData.addPerlen(player, KRONE_ERSATZ)
		meldung(
			player,
			"👑 Alle goldenen Gelee-Bohnen gefunden! Die Krone hast du schon, darum: +" .. KRONE_ERSATZ .. " Perlen!"
		)
	else
		PlayerData.setFortschritt(player, "Kleid" .. KRONE_NR, 1)
		meldung(
			player,
			"👑 Alle goldenen Gelee-Bohnen gefunden! Geschenk: die Krone. Zieh sie im Shop unter Kleider an!"
		)
	end
	klang(player, "Gekauft")
	senden(nil, { art = "Konfetti", wer = player.DisplayName, nurBei = player.UserId })
end

local function bohneFinden(player: Player, nr: number)
	if not PlayerData.get(player) or PlayerData.getFortschritt(player, "Bohne" .. nr) >= 1 then
		return
	end
	PlayerData.setFortschritt(player, "Bohne" .. nr, 1)
	PlayerData.addPerlen(player, BOHNE_PERLEN)
	local n = anzahlBohnen(player)
	senden(player, { art = "Bohne", nr = nr, anzahl = n, gesamt = #BOHNEN })
	klang(player, "Bonus")
	if n >= #BOHNEN then
		task.delay(1.5, alleBohnen, player)
	else
		meldung(
			player,
			string.format("✨ Goldene Gelee-Bohne gefunden! %d von %d (+%d Perlen)", n, #BOHNEN, BOHNE_PERLEN)
		)
	end
end

local function baueBohne(nr: number, pos: Vector3): BasePart
	local o = ordner :: Folder
	local gold = Color3.fromRGB(255, 205, 70)
	local b = ei(
		o,
		"GoldBohne",
		Vector3.new(1.7, 1.05, 1.05),
		CFrame.new(pos + Vector3.new(0, 2, 0)) * CFrame.Angles(0, 0, math.rad(20)),
		gold,
		Enum.Material.Glass
	)
	b.Reflectance = 0.25
	fein(b)
	b:SetAttribute("Nr", nr)
	b:SetAttribute("Mitte", b.Position)
	local licht = Instance.new("PointLight")
	licht.Color = Color3.fromRGB(255, 214, 110)
	licht.Range = 7
	licht.Brightness = 0.8
	licht.Shadows = false
	licht.Parent = b
	glitzer(b, Color3.fromRGB(255, 236, 160), 3, 0.35)
	CollectionService:AddTag(b, "GoldBohne")
	return b
end

local function bohnenBauen()
	-- Parkplatz am Ende der Vulkanstraße (liegt auf einer hohen Bastion, darum feste Starthöhe)
	local park = nil
	local okP, plan = pcall(function()
		return require(script.Parent.Zonen.Puddingvulkan).plan()
	end)
	if okP and type(plan) == "table" and type(plan.park) == "table" and typeof(plan.park.mitte) == "Vector3" then
		park = plan.park
	end
	for nr, s in BOHNEN do
		-- Die Platzsuche fragt viele Teile ab: zwischen den Bohnen kurz Luft holen,
		-- damit der Serverstart nicht stockt
		task.wait()
		local x, z = s.x, s.z
		local startY: number? = nil
		if s.name == "Puddingvulkan am Parkplatz" then
			if not park then
				warn("[Ueberraschungen] Bohne " .. nr .. ": Vulkan-Parkplatz unbekannt")
				continue
			end
			x, z = park.mitte.X, park.mitte.Z
			startY = park.mitte.Y + (s.hoch or 4)
		end
		local dach = if s.hoch then nil else 3
		local groesse = Vector3.new(3, 5.5, 3)
		local pos = freierPlatz(x, z, s.r, s.hoch or 9, groesse, nil, startY, dach)
		if not pos then
			-- nichts frei: etwas weiter weg suchen
			pos = freierPlatz(x, z, s.r * 2 + 10, s.hoch or 9, groesse, nil, startY, dach)
		end
		if pos then
			bohnenTeile[nr] = baueBohne(nr, pos)
			melde(string.format("Bohne %d (%s) bei %d, %d, %d", nr, s.name, pos.X, pos.Y, pos.Z))
		else
			warn(string.format("[Ueberraschungen] Bohne %d (%s): kein freier Platz", nr, s.name))
		end
	end
end

---------------------------------------------------------------- 2. Wunschbrunnen und zwinkernde Statue

local function statueZwinkern()
	local welt = Workspace:FindFirstChild("Welt")
	local statue = welt and welt:FindFirstChild("GlibbStatue", true)
	if not statue then
		return
	end
	-- linkes Auge (aus Sicht der Statue rechts im Bild): das mit dem größeren X
	local augen = {}
	for _, d in statue:GetChildren() do
		if d:IsA("BasePart") and (d.Name == "Auge" or d.Name == "Pupille" or d.Name == "Glanz") then
			table.insert(augen, d)
		end
	end
	local maxX = -math.huge
	for _, d in augen do
		maxX = math.max(maxX, d.Position.X)
	end
	local zu = {}
	local mitte: Vector3? = nil
	for _, d in augen do
		if d.Position.X > maxX - 0.9 then
			table.insert(zu, d)
			if d.Name == "Auge" then
				mitte = d.Position
			end
		end
	end
	if not mitte then
		return
	end
	local alt = {}
	for _, d in zu do
		alt[d] = d.Transparency
		d.Transparency = 1
	end
	local lid =
		ei(statue, "Zwinkerlid", Vector3.new(1.3, 0.22, 0.4), CFrame.new(mitte :: Vector3), Color3.fromRGB(70, 34, 56))
	fein(lid)
	task.delay(0.9, function()
		lid:Destroy()
		for d, t in alt do
			if d.Parent then
				d.Transparency = t
			end
		end
	end)
end

local function glitzerspur(player: Player)
	local w = wurzelVon(player)
	if not w then
		return
	end
	local alt = w:FindFirstChild("Wunschglitzer")
	if alt then
		alt:Destroy()
	end
	local a = Instance.new("Attachment")
	a.Name = "Wunschglitzer"
	a.Parent = w
	local e = glitzer(a, Color3.fromRGB(255, 200, 230), 14, 0.5)
	e.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 190, 220)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(190, 220, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 240, 170)),
	})
	e.Speed = NumberRange.new(0.2, 0.6)
	e.Lifetime = NumberRange.new(1, 1.6)
	e.Acceleration = Vector3.new(0, 1.5, 0)
	task.delay(GLITZER_SEKUNDEN, function()
		if a.Parent then
			a:Destroy()
		end
	end)
end

-- Eine Perle fliegt im Bogen vom Spieler ins Wasser
local function perleWerfen(von: Vector3, nach: Vector3)
	local o = ordner :: Folder
	local perle = teil(
		o,
		"Wunschperle",
		Vector3.new(0.6, 0.6, 0.6),
		CFrame.new(von),
		Color3.fromRGB(250, 246, 255),
		Enum.Material.SmoothPlastic,
		"Ball"
	)
	perle.Reflectance = 0.3
	fein(perle)
	local start = os.clock()
	local dauer = 0.55
	task.spawn(function()
		while true do
			local t = math.min((os.clock() - start) / dauer, 1)
			local p = von:Lerp(nach, t) + Vector3.new(0, math.sin(t * math.pi) * 4, 0)
			perle.CFrame = CFrame.new(p)
			if t >= 1 then
				break
			end
			task.wait()
		end
		perle.Transparency = 1
		local spritzer = glitzer(perle, Color3.fromRGB(190, 235, 255), 0, 0.5)
		spritzer.Speed = NumberRange.new(5, 8)
		spritzer.Acceleration = Vector3.new(0, -20, 0)
		spritzer:Emit(14)
		task.delay(1.5, function()
			perle:Destroy()
		end)
	end)
end

local function wuenschen(player: Player, brunnen: Vector3)
	local jetzt = os.clock()
	if (letzterWunsch[player] or 0) + WUNSCH_PAUSE > jetzt then
		return
	end
	letzterWunsch[player] = jetzt
	if not PlayerData.get(player) then
		return
	end
	if not PlayerData.ausgeben(player, WUNSCH_PREIS) then
		meldung(player, "Für einen Wunsch brauchst du eine Perle.")
		klang(player, "Nein")
		return
	end
	local w = wurzelVon(player)
	if w then
		perleWerfen(w.Position + Vector3.new(0, 1.5, 0), brunnen)
	end
	local zahl = PlayerData.getFortschritt(player, "Wuensche") + 1
	PlayerData.setFortschritt(player, "Wuensche", zahl)
	task.delay(0.6, function()
		klang(player, "Plopp")
		if zahl >= WUNSCH_BONUS_AB and PlayerData.getFortschritt(player, "WunschBonus") < 1 then
			PlayerData.setFortschritt(player, "WunschBonus", 1)
			PlayerData.addPerlen(player, WUNSCH_BONUS)
			statueZwinkern()
			senden(player, { art = "Zwinkern" })
			meldung(
				player,
				"😉 Die Brunnen-Statue zwinkert dir zu! Danke für so viele Wünsche: +" .. WUNSCH_BONUS .. " Perlen"
			)
		else
			meldung(player, "⛲ " .. WUENSCHE[zufall:NextInteger(1, #WUENSCHE)])
		end
		glitzerspur(player)
	end)
end

local function brunnenBauen()
	local welt = Workspace:FindFirstChild("Welt")
	local platz = welt and welt:FindFirstChild("Marktplatz", true)
	if not platz then
		warn("[Ueberraschungen] Marktplatz nicht gefunden, kein Wunschbrunnen")
		return
	end
	-- Unsichtbarer Griff am Beckenrand auf der Hafenseite (+Z), dort kommen die meisten vorbei
	local rand =
		teil(ordner :: Folder, "Wunschbrunnen", Vector3.new(4, 1, 1), CFrame.new(0, 11.4, 8.6), Color3.new(1, 1, 1))
	rand.Transparency = 1
	fein(rand)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "WunschPrompt"
	prompt.ActionText = "Perle hineinwerfen"
	prompt.ObjectText = "Wunschbrunnen (1 Perle)"
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.HoldDuration = 0
	prompt.Parent = rand
	local ziel = Vector3.new(zufall:NextNumber(-3, 3), 11.1, 4.5)
	prompt.Triggered:Connect(function(player)
		local ok, fehler = pcall(wuenschen, player, ziel)
		if not ok then
			warn("[Ueberraschungen] Wunsch: " .. tostring(fehler))
		end
	end)
end

---------------------------------------------------------------- 3. Pudding-Trampolin

local function trampolinBauen()
	-- Strand der Perlenbucht zwischen Promenade (Südkante z 272) und Wasser, nicht am Steg (x -646..-634)
	local groesse = Vector3.new(15, 5, 15)
	local pos: Vector3? = nil
	for _, x in { -580, -560, -600, -540, -700, -720, -680, -520 } do
		pos = freierPlatz(x, 282, 6, 8, groesse, 1.6, nil, 1.5)
		if pos then
			break
		end
	end
	if not pos then
		warn("[Ueberraschungen] Trampolin: kein freier Platz am Strand")
		return
	end
	local p = pos :: Vector3
	local m = Instance.new("Model")
	m.Name = "PuddingTrampolin"
	local cf = CFrame.new(p)
	local rosa = Color3.fromRGB(255, 150, 190)
	-- Sockel (Kuchenteller) und Pudding obendrauf; der Pudding ist die Sprungfläche
	local teller = teil(
		m,
		"Teller",
		Vector3.new(1.2, 13, 13),
		cf * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(250, 248, 244),
		Enum.Material.SmoothPlastic,
		"Zylinder"
	)
	teller.CanCollide = true
	local pudding = teil(
		m,
		"Pudding",
		Vector3.new(1.6, 11, 11),
		cf * CFrame.new(0, 1.6, 0) * CFrame.Angles(0, 0, math.rad(90)),
		rosa,
		Enum.Material.Glass,
		"Zylinder"
	)
	pudding.Transparency = 0.15
	pudding.Reflectance = 0.1
	pudding:SetAttribute("Oben", p.Y + 2.4)
	pudding:SetAttribute("Radius", 5.4)
	CollectionService:AddTag(pudding, "Trampolin")
	-- Sahnehäubchen-Tupfen am Rand und eine Kirsche (Deko, nicht im Weg)
	for i = 0, 7 do
		local w = i / 8 * math.pi * 2
		local tupf = ei(
			m,
			"Sahne",
			Vector3.new(1.4, 0.9, 1.4),
			cf * CFrame.new(math.cos(w) * 6, 1.25, math.sin(w) * 6),
			Color3.fromRGB(255, 252, 246)
		)
		fein(tupf)
	end
	local stiel = teil(
		m,
		"Kirschstiel",
		Vector3.new(0.15, 1.4, 0.15),
		cf * CFrame.new(5.6, 2.3, 5.6) * CFrame.Angles(0, 0, math.rad(15)),
		Color3.fromRGB(110, 170, 90)
	)
	fein(stiel)
	local kirsche = teil(
		m,
		"Kirsche",
		Vector3.new(1.1, 1.1, 1.1),
		cf * CFrame.new(5.6, 1.6, 5.6),
		Color3.fromRGB(232, 60, 90),
		Enum.Material.Glass,
		"Ball"
	)
	fein(kirsche)
	-- Schild
	local pfosten = teil(
		m,
		"Pfosten",
		Vector3.new(0.3, 4, 0.3),
		cf * CFrame.new(-7.6, 2, -6.6),
		Color3.fromRGB(196, 152, 112),
		Enum.Material.Wood
	)
	pfosten.CanCollide = true
	local tafel = teil(
		m,
		"Tafel",
		Vector3.new(4.4, 1.6, 0.25),
		cf * CFrame.new(-7.6, 4.2, -6.6),
		Color3.fromRGB(255, 246, 228),
		Enum.Material.Wood
	)
	schild(tafel, "Pudding-Trampolin 🍮", Color3.fromRGB(230, 110, 150), Enum.NormalId.Back)
	schild(tafel, "Pudding-Trampolin 🍮", Color3.fromRGB(230, 110, 150), Enum.NormalId.Front)
	m.Parent = ordner
	melde(string.format("Trampolin bei %d, %d, %d", p.X, p.Y, p.Z))
end

---------------------------------------------------------------- 4. Singende Muscheln

local function tonSpielen(pos: Vector3, nr: number)
	senden(nil, { art = "Ton", pos = pos, tempo = TOENE[nr] or 1, laut = 0.5 })
end

local function melodieVorspielen(pos: Vector3)
	for i, nr in MELODIE do
		task.delay((i - 1) * 0.55, function()
			tonSpielen(pos, nr)
			local m = muscheln[nr]
			if m and m.teil.Parent then
				local alt = m.teil.Color
				m.teil.Color = alt:Lerp(Color3.new(1, 1, 1), 0.6)
				task.delay(0.35, function()
					m.teil.Color = alt
				end)
			end
		end)
	end
end

local function muschelGetreten(player: Player, nr: number)
	local m = muscheln[nr]
	if not m then
		return
	end
	tonSpielen(m.teil.Position, nr)
	local liste = gespielt[player] or {}
	table.insert(liste, nr)
	while #liste > #MELODIE do
		table.remove(liste, 1)
	end
	gespielt[player] = liste
	if #liste < #MELODIE then
		return
	end
	for i, soll in MELODIE do
		if liste[i] ~= soll then
			return
		end
	end
	gespielt[player] = {}
	if PlayerData.get(player) and PlayerData.getFortschritt(player, "MuschelLied") < 1 then
		PlayerData.setFortschritt(player, "MuschelLied", 1)
		PlayerData.addPerlen(player, MUSCHEL_PERLEN)
		meldung(
			player,
			"🐚 Die Ur-Muschel singt mit! Du kennst das Lied der Muschelinsel: +" .. MUSCHEL_PERLEN .. " Perlen"
		)
	else
		meldung(player, "🐚 Wunderschön gespielt!")
	end
	klang(player, "Gekauft")
	if muschelMitte then
		task.delay(1.2, melodieVorspielen, muschelMitte)
	end
end

local function baueMuschel(eltern: Instance, cf: CFrame, farbe: Color3, groesse: number): BasePart
	-- flache Fächermuschel: Grundschale (Ei) und Rippen
	local schale = ei(
		eltern,
		"Muschel",
		Vector3.new(groesse, 0.7, groesse * 0.85),
		cf * CFrame.new(0, 0.25, 0),
		farbe,
		Enum.Material.SmoothPlastic
	)
	schale.CanCollide = false
	for i = -2, 2 do
		local rippe = teil(
			eltern,
			"Rippe",
			Vector3.new(0.18, 0.25, groesse * 0.8),
			cf * CFrame.new(0, 0.5, 0) * CFrame.Angles(0, math.rad(i * 18), 0) * CFrame.new(0, 0, -groesse * 0.05),
			farbe:Lerp(Color3.new(1, 1, 1), 0.45)
		)
		fein(rippe)
	end
	return schale
end

local function muschelnBauen()
	local insel = nil
	for _, i in Weltkarte.Inseln do
		if i.id == "Muschelinsel" then
			insel = i
		end
	end
	if not insel then
		return
	end
	-- Platz für einen Halbkreis aus fünf Muscheln und der Ur-Muschel (etwa 18 x 12 Studs)
	local mitte: Vector3? = nil
	for versuch = 1, 3 do
		mitte = freierPlatz(insel.x, insel.z, insel.r * 0.75, 10, Vector3.new(18, 5, 18), 1.8, nil, 1.5)
		if mitte then
			break
		end
		task.wait()
		if versuch == 3 then
			warn("[Ueberraschungen] Muscheln: kein freier Platz auf der Muschelinsel")
			return
		end
	end
	local c = mitte :: Vector3
	muschelMitte = c
	local m = Instance.new("Model")
	m.Name = "SingendeMuscheln"
	-- Blick zur Inselmitte, die Muscheln liegen im Halbkreis davor
	local blick = Vector3.new(insel.x - c.X, 0, insel.z - c.Z)
	if blick.Magnitude < 1 then
		blick = Vector3.new(0, 0, -1)
	end
	local basis = CFrame.lookAt(c, c + blick.Unit)
	-- Ur-Muschel (große rosa Schneckenmuschel auf einem Stein) in der Mitte hinten
	local hinten = basis * CFrame.new(0, 0, 5)
	local hy = Weltkarte.hoehe(hinten.Position.X, hinten.Position.Z)
	local steinCf = CFrame.new(hinten.Position.X, math.max(hy, c.Y) + 0.6, hinten.Position.Z) * basis.Rotation
	local stein =
		ei(m, "Stein", Vector3.new(4.2, 2.4, 3.4), steinCf, Color3.fromRGB(214, 206, 196), Enum.Material.Slate)
	stein.CanCollide = true
	local ur = ei(
		m,
		"UrMuschel",
		Vector3.new(3.2, 2.2, 2.2),
		steinCf * CFrame.new(0, 1.9, 0) * CFrame.Angles(0, 0, math.rad(-25)),
		Color3.fromRGB(255, 186, 200),
		Enum.Material.SmoothPlastic
	)
	ur.CanCollide = false
	local spitze = ei(
		m,
		"Spitze",
		Vector3.new(1.4, 1.2, 1.2),
		steinCf * CFrame.new(1.6, 2.7, 0) * CFrame.Angles(0, 0, math.rad(-35)),
		Color3.fromRGB(255, 220, 228)
	)
	fein(spitze)
	local oeffnung = ei(
		m,
		"Oeffnung",
		Vector3.new(0.9, 1.3, 0.5),
		steinCf * CFrame.new(-1.1, 1.8, -0.9),
		Color3.fromRGB(255, 120, 150)
	)
	fein(oeffnung)
	glitzer(ur, Color3.fromRGB(255, 230, 240), 1.5, 0.3)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Lauschen"
	prompt.ObjectText = "Ur-Muschel"
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = ur
	local zuletzt = 0
	prompt.Triggered:Connect(function()
		if os.clock() - zuletzt < #MELODIE * 0.55 + 0.5 then
			return
		end
		zuletzt = os.clock()
		melodieVorspielen(ur.Position)
	end)
	-- fünf Muscheln im Halbkreis (von links tief nach rechts hoch)
	for nr = 1, 5 do
		local w = math.rad(-150 + (nr - 1) * 30) -- -150 .. -30 Grad: vor der Ur-Muschel
		local lokal = Vector3.new(math.cos(w) * 7, 0, math.sin(w) * 7) -- z < 0: vorne
		local wp = (basis * CFrame.new(lokal)).Position
		local y = Weltkarte.hoehe(wp.X, wp.Z)
		local pos = Vector3.new(wp.X, math.max(y, c.Y - 1.5), wp.Z)
		local cf = CFrame.lookAt(pos, Vector3.new(c.X, pos.Y, c.Z))
		local schale = baueMuschel(m, cf, MUSCHEL_FARBEN[nr], 3.4)
		schale:SetAttribute("Nr", nr)
		table.insert(muscheln, { teil = schale, nr = nr })
	end
	m.Parent = ordner
	melde(string.format("Singende Muscheln bei %d, %d, %d", c.X, c.Y, c.Z))
end

-- Wer steht auf welcher Muschel? (10x pro Sekunde, nur in der Nähe der Muscheln)
local function muschelnPruefen()
	local mitte = muschelMitte
	if not mitte then
		return
	end
	for _, player in Players:GetPlayers() do
		local w = wurzelVon(player)
		local auf = 0
		if w and (w.Position - mitte).Magnitude < 25 then
			for _, m in muscheln do
				local d = w.Position - m.teil.Position
				if Vector2.new(d.X, d.Z).Magnitude < 2.1 and d.Y > -1 and d.Y < 5 then
					auf = m.nr
					break
				end
			end
		end
		if auf ~= (trittAuf[player] or 0) then
			trittAuf[player] = auf
			if auf > 0 then
				muschelGetreten(player, auf)
			end
		end
	end
end

---------------------------------------------------------------- 5. Geheimer Knopf

local function knopfDruecken(player: Player, knopf: BasePart)
	local jetzt = os.clock()
	if jetzt < knopfFrei then
		meldung(player, "Der Knopf klemmt noch... *klick* *klick*")
		klang(player, "Nein")
		return
	end
	knopfFrei = jetzt + KNOPF_PAUSE
	local zahl = PlayerData.getFortschritt(player, "GeheimKnopf") + 1
	PlayerData.setFortschritt(player, "GeheimKnopf", zahl)
	-- Knopf wird kurz eingedrückt
	local oben = knopf.CFrame
	knopf.CFrame = oben * CFrame.new(-0.25, 0, 0)
	task.delay(0.4, function()
		knopf.CFrame = oben
	end)
	senden(nil, { art = "Konfetti", wer = player.DisplayName })
	for _, p in Players:GetPlayers() do
		if p == player then
			meldung(
				p,
				if zahl == 1
					then "🎉 Hoppla! Du hast doch nicht etwa auf den Knopf gedrückt?"
					else "🎉 Schon wieder gedrückt!"
			)
		else
			meldung(p, "🎉 " .. player.DisplayName .. " hat den geheimen Knopf gedrückt!")
		end
	end
end

local function knopfBauen()
	local ort = nil
	for _, o in Weltkarte.Orte do
		if o.id == "Leuchtturm" then
			ort = o
		end
	end
	if not ort then
		return
	end
	-- auf der Rückseite des Leuchtturms (vom Marktplatz weg)
	local weg = Vector3.new(ort.x, 0, ort.z).Unit
	local ziel = Vector3.new(ort.x, 0, ort.z) + weg * 9
	local pos = freierPlatz(ziel.X, ziel.Z, 22, 8, Vector3.new(3, 4, 3), 1.6, nil, 2.5)
	if not pos then
		warn("[Ueberraschungen] Geheimer Knopf: kein freier Platz am Leuchtturm")
		return
	end
	local p = pos :: Vector3
	local m = Instance.new("Model")
	m.Name = "GeheimerKnopf"
	local blick = CFrame.lookAt(p, Vector3.new(ort.x, p.Y, ort.z)) * CFrame.Angles(0, math.pi, 0)
	local saeule = teil(
		m,
		"Saeule",
		Vector3.new(1.4, 2.6, 1.4),
		blick * CFrame.new(0, 1.3, 0),
		Color3.fromRGB(176, 168, 160),
		Enum.Material.Slate
	)
	saeule.CanCollide = true
	teil(
		m,
		"Deckel",
		Vector3.new(1.7, 0.2, 1.7),
		blick * CFrame.new(0, 2.7, 0),
		Color3.fromRGB(60, 60, 72),
		Enum.Material.Metal
	)
	local knopf = teil(
		m,
		"Knopf",
		Vector3.new(0.6, 1.1, 1.1),
		blick * CFrame.new(0, 3.05, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(232, 60, 70),
		Enum.Material.SmoothPlastic,
		"Zylinder"
	)
	knopf.CanCollide = false
	local tafel =
		teil(m, "Schild", Vector3.new(1.3, 0.7, 0.1), blick * CFrame.new(0, 1.9, -0.75), Color3.fromRGB(255, 230, 90))
	schild(tafel, "NICHT DRÜCKEN!", Color3.fromRGB(60, 40, 40), Enum.NormalId.Front)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Drücken"
	prompt.ObjectText = "Roter Knopf"
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Parent = knopf
	prompt.Triggered:Connect(function(player)
		local ok, fehler = pcall(knopfDruecken, player, knopf)
		if not ok then
			warn("[Ueberraschungen] Knopf: " .. tostring(fehler))
		end
	end)
	m.Parent = ordner
	melde(string.format("Geheimer Knopf bei %d, %d, %d", p.X, p.Y, p.Z))
end

---------------------------------------------------------------- Start

-- Wartet, bis die Natur auf Festland und Inseln steht (dann stehen auch Zonen und Gelände)
local function warteAufNatur()
	local ok, Natur = pcall(require, script.Parent.Natur)
	local start = os.clock()
	while os.clock() - start < NATUR_WARTEN do
		if
			ok
			and type(Natur) == "table"
			and type(Natur.festlandStandorte) == "table"
			and #Natur.festlandStandorte > 0
		then
			return true
		end
		task.wait(2)
	end
	return false
end

local function bohnenPruefen()
	for _, player in Players:GetPlayers() do
		local w = wurzelVon(player)
		if not w or not PlayerData.get(player) then
			continue
		end
		for nr, b in bohnenTeile do
			local mitte = b:GetAttribute("Mitte")
			if typeof(mitte) == "Vector3" and (w.Position - mitte).Magnitude < BOHNE_ABSTAND then
				bohneFinden(player, nr)
			end
		end
	end
end

function Ueberraschungen.init(r: { [string]: RemoteEvent })
	if gestartet then
		return
	end
	gestartet = true
	remotes = r or {}
	local remoteOrdner = ReplicatedStorage:FindFirstChild("Remotes")
	if remoteOrdner then
		local ev = remoteOrdner:FindFirstChild("Ueberraschung")
		if not ev then
			ev = Instance.new("RemoteEvent")
			ev.Name = "Ueberraschung"
			ev.Parent = remoteOrdner
		end
		remote = ev :: RemoteEvent
	end
	local f = Instance.new("Folder")
	f.Name = "Ueberraschungen"
	local welt = Workspace:FindFirstChild("Welt")
	f.Parent = welt or Workspace
	ordner = f

	PlayerData.beimLaden(gefundeneSchicken)
	Players.PlayerRemoving:Connect(function(player)
		trittAuf[player] = nil
		gespielt[player] = nil
		letzterWunsch[player] = nil
	end)

	-- Der Marktplatz steht schon (WorldBuilder), der Rest kommt nach der Natur
	local ok, fehler = pcall(brunnenBauen)
	if not ok then
		warn("[Ueberraschungen] Wunschbrunnen: " .. tostring(fehler))
	end
	task.spawn(function()
		if not warteAufNatur() then
			warn("[Ueberraschungen] Natur nicht rechtzeitig fertig, baue trotzdem")
		end
		for name, fn in
			{ Bohnen = bohnenBauen, Trampolin = trampolinBauen, Muscheln = muschelnBauen, Knopf = knopfBauen }
		do
			local okB, fehlerB = pcall(fn)
			if not okB then
				warn("[Ueberraschungen] " .. name .. ": " .. tostring(fehlerB))
			end
		end
		-- Wer schon da ist, bekommt jetzt seine gefundenen Bohnen (die Bohnen gibt es erst jetzt)
		for _, player in Players:GetPlayers() do
			if PlayerData.get(player) then
				gefundeneSchicken(player)
			end
		end
		while true do
			local okP, fehlerP = pcall(function()
				bohnenPruefen()
				muschelnPruefen()
			end)
			if not okP then
				warn("[Ueberraschungen] Prüfen: " .. tostring(fehlerP))
				task.wait(2)
			end
			task.wait(0.1)
		end
	end)
end

-- Für Tests in Studio und in der Simulation
Ueberraschungen._test = {
	BOHNEN = BOHNEN,
	MELODIE = MELODIE,
	bohnenTeile = bohnenTeile,
	muscheln = muscheln,
	muschelGetreten = muschelGetreten,
	bohneFinden = bohneFinden,
	wuenschen = wuenschen,
	knopfDruecken = knopfDruecken,
}

return Ueberraschungen
