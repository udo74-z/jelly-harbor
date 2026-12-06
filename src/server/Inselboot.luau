-- Inselboot "Inselhüpfer": ein Boot im Stadthafen, das zu den drei Inseln im Süden fährt.
--
-- So geht es:
--   1. Am Boot "Einsteigen" (Prompt am Bug). Man setzt sich auf eine Bank.
--   2. Auf dem eigenen Bildschirm erscheint die Ziel-Auswahl (src/client/Inselboot.luau). Wer zuerst ein
--      Ziel wählt, bestimmt die Fahrt; nach ein paar Sekunden legt das Boot ab (Mitfahrer können noch
--      einsteigen).
--   3. Das Boot fährt (jeder Bildschirm bewegt es selbst, siehe src/shared/Inselboot.luau). Bei der Ankunft
--      stehen alle Fahrgäste auf dem Steg.
--   4. An jedem Anleger hängt eine Bootsglocke: "Boot rufen" holt das leere Boot dorthin.
--
-- Der Server bewegt das Boot nicht während der Fahrt. Er setzt am Model nur die Attribute
--   Ort (Haltestelle, an der es liegt, sonst nil), Von, Nach, Abfahrt (Server-Zeit, 0 = liegt),
--   Ziel (gewähltes Ziel vor dem Ablegen) und Ablegen (Server-Zeit des Ablegens).
-- Erst bei der Ankunft stellt er sein Boot an den neuen Liegeplatz (die Fahrgäste sitzen dabei noch,
-- darum wandern ihre Figuren auf dem Server mit) und lässt sie dann aussteigen.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local InselbootDaten = require(ReplicatedStorage.Shared.Inselboot)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)
local Perlenbucht = require(script.Parent.Zonen.Perlenbucht)

local Inselboot = {}

local F = Perlenbucht.Farben
local M = Enum.Material

local TAKT = 0.2
local ABLEGEN_NACH = 5 -- Sekunden nach der Ziel-Wahl
local LEER_ABLEGEN = 1.5 -- gerufenes, leeres Boot legt so schnell ab
local EINSTEIGEN_ABSTAND = 24
local ANFRAGE_PAUSE = 0.4

type Zustand = {
	ort: string?,
	von: string?,
	nach: string?,
	abfahrt: number,
	ziel: string?,
	ablegen: number,
	gerufen: boolean, -- das Ziel kommt von einer Glocke (dann fährt das Boot auch leer)
	rufe: { string },
}

local zustand: Zustand =
	{ ort = "Hafen", von = nil, nach = nil, abfahrt = 0, ziel = nil, ablegen = 0, gerufen = false, rufe = {} }
local boot: Model? = nil
local sitze: { Seat } = {}
local prompts: { ProximityPrompt } = {}
local remote: RemoteEvent? = nil
local letzteAnfrage: { [Player]: number } = {}
local absichtlich: { [Humanoid]: boolean } = {} -- Aussteigen, das der Server selbst auslöst
local gestartet = false

local function jetzt(): number
	return Workspace:GetServerTimeNow()
end

local function setze(name: string, wert: any)
	if boot then
		boot:SetAttribute(name, wert)
	end
end

local function zeigeZustand()
	setze("Ort", zustand.ort)
	setze("Von", zustand.von)
	setze("Nach", zustand.nach)
	setze("Abfahrt", zustand.abfahrt)
	setze("Ziel", zustand.ziel)
	setze("Ablegen", zustand.ablegen)
	-- Unterwegs kann niemand einsteigen (der Prompt bleibt an, ist aber nicht erreichbar)
	for _, p in prompts do
		p.MaxActivationDistance = if zustand.abfahrt > 0 then 0 else 12
	end
end

local function haltName(id: string?): string
	local h = id and InselbootDaten.halte(id)
	return if h then h.name else "?"
end

-- Abschnitt: Bauen -------------------------------------------------------------------------------

local function sitz(eltern: Instance, cf: CFrame, farbe: Color3): Seat
	local s = Instance.new("Seat")
	s.Name = "Sitz"
	s.Anchored = true
	s.Size = Vector3.new(2.4, 0.6, 2.2)
	s.CFrame = cf
	s.Color = farbe
	s.Material = M.SmoothPlastic
	s.TopSurface = Enum.SurfaceType.Smooth
	s.BottomSurface = Enum.SurfaceType.Smooth
	s.CanTouch = false -- niemand setzt sich aus Versehen, nur "Einsteigen"
	s.Parent = eltern
	return s
end

-- Baut das Boot an der Lage cf (Wasserlinie, Mitte, Bug = LookVector). Teile relativ zu cf:
-- lokal -Z = Bug, +Z = Heck, +X = Steuerbord.
local function baueBoot(eltern: Instance, cf: CFrame): Model
	local B = Perlenbucht.Bauer.neu(2)
	local m = Instance.new("Model")
	m.Name = "Inselboot"
	local function T(name, form, groesse, lage, farbe, material, kollision)
		return B:teil(m, name, form, groesse, cf * lage, farbe, material, kollision)
	end
	local tuerkis = Color3.fromRGB(110, 200, 210)
	local koralle = Color3.fromRGB(240, 120, 110)
	local wurzel = T("Wurzel", "Block", Vector3.new(1, 1, 1), CFrame.new(), F.weiss, nil, false)
	wurzel.Transparency = 1
	-- Rumpf: Mittelstück und spitzer Bug (ein um 45° gedrehter Block)
	T("Rumpf", "Block", Vector3.new(9, 3.2, 14), CFrame.new(0, 0.2, 2), F.weiss, nil, true)
	T(
		"Rumpf",
		"Block",
		Vector3.new(6.36, 3.2, 6.36),
		CFrame.new(0, 0.2, -5) * CFrame.Angles(0, math.rad(45), 0),
		F.weiss,
		nil,
		true
	)
	T("Streifen", "Block", Vector3.new(9.08, 0.7, 14.04), CFrame.new(0, 0.9, 2), tuerkis)
	T(
		"Streifen",
		"Block",
		Vector3.new(6.42, 0.7, 6.42),
		CFrame.new(0, 0.9, -5) * CFrame.Angles(0, math.rad(45), 0),
		tuerkis
	)
	T("Wasserlinie", "Block", Vector3.new(9.06, 0.35, 14.02), CFrame.new(0, -0.1, 2), koralle)
	T(
		"Wasserlinie",
		"Block",
		Vector3.new(6.4, 0.35, 6.4),
		CFrame.new(0, -0.1, -5) * CFrame.Angles(0, math.rad(45), 0),
		koralle
	)
	-- Deck
	T("Deck", "Block", Vector3.new(8.4, 0.3, 13.6), CFrame.new(0, 1.95, 2), F.holzHell, M.WoodPlanks, true)
	T(
		"Deck",
		"Block",
		Vector3.new(5.9, 0.3, 5.9),
		CFrame.new(0, 1.95, -5) * CFrame.Angles(0, math.rad(45), 0),
		F.holzHell,
		M.WoodPlanks,
		true
	)
	-- Reling: Seiten, Heck und die zwei Bugschrägen
	for _, s in { -1, 1 } do
		T("Reling", "Block", Vector3.new(0.3, 1.2, 14), CFrame.new(s * 4.35, 2.7, 2), F.weiss, nil, true)
		T("Relingkante", "Block", Vector3.new(0.5, 0.25, 14), CFrame.new(s * 4.35, 3.35, 2), tuerkis)
		local a = Vector3.new(s * 4.35, 2.7, -5)
		local b = Vector3.new(0, 2.7, -9.4)
		local mitte = (a + b) / 2
		local lage = CFrame.lookAt(mitte, b)
		T("Reling", "Block", Vector3.new(0.3, 1.2, (b - a).Magnitude + 0.3), lage, F.weiss, nil, true)
		T(
			"Relingkante",
			"Block",
			Vector3.new(0.5, 0.25, (b - a).Magnitude + 0.3),
			lage + Vector3.new(0, 0.65, 0),
			tuerkis
		)
	end
	T("Heckreling", "Block", Vector3.new(9, 1.2, 0.3), CFrame.new(0, 2.7, 8.85), F.weiss, nil, true)
	T("Relingkante", "Block", Vector3.new(9, 0.25, 0.5), CFrame.new(0, 3.35, 8.85), tuerkis)
	-- Bänke: drei Reihen mit je zwei Sitzen, Blick zum Bug
	local sitzFarben = { F.lachs, F.vanille, F.mint, F.himmel, F.lavendel, F.pistazie }
	local n = 0
	for _, z in { -1.6, 2, 5.6 } do
		T("Bankfuss", "Block", Vector3.new(7.4, 0.9, 1.6), CFrame.new(0, 2.55, z), F.holz, M.Wood, true)
		T("Lehne", "Block", Vector3.new(7.4, 1.6, 0.3), CFrame.new(0, 3.9, z + 1.15), F.holz, M.WoodPlanks, true)
		for _, x in { -1.9, 1.9 } do
			n += 1
			local s = sitz(m, cf * CFrame.new(x, 3.3, z), sitzFarben[n])
			table.insert(sitze, s)
		end
	end
	-- Sonnendach über den Bänken, gestreift
	for _, x in { -3.9, 3.9 } do
		for _, z in { -3, 7.4 } do
			T(
				"Dachstange",
				"Zylinder",
				Vector3.new(5.2, 0.3, 0.3),
				CFrame.new(x, 4.7, z) * CFrame.Angles(0, 0, math.pi / 2),
				F.weiss
			)
		end
	end
	for i = 0, 5 do
		local x = -3.75 + i * 1.5 + 0.0
		T(
			"Sonnendach",
			"Block",
			Vector3.new(1.5, 0.2, 11),
			CFrame.new(x, 7.4, 2.2),
			if i % 2 == 0 then tuerkis else F.weiss,
			M.Fabric
		)
	end
	-- Steuerpult mit Steuerrad und Hupe vorne
	T("Steuerpult", "Block", Vector3.new(2.6, 1.6, 1.2), CFrame.new(0, 2.9, -4.4), F.weiss, nil, true)
	T(
		"Steuerrad",
		"Zylinder",
		Vector3.new(0.25, 1.8, 1.8),
		CFrame.new(0, 4.1, -4.0) * CFrame.Angles(math.rad(-20), math.pi / 2, 0),
		F.holzDunkel,
		M.Wood
	)
	T("Radnabe", "Ball", Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, 4.1, -3.85), F.gold, M.Metal)
	T(
		"Hupe",
		"Zylinder",
		Vector3.new(0.9, 0.5, 0.5),
		CFrame.new(0.9, 4.0, -4.6) * CFrame.Angles(0, math.pi / 2, 0),
		F.gold,
		M.Metal
	)
	-- Laterne am Bug und Fahne am Heck
	local lampe =
		T("Buglampe", "Ball", Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, 3.6, -9.1), Color3.fromRGB(255, 238, 200))
	B:nachtlicht(lampe)
	B:licht(lampe, Color3.fromRGB(255, 222, 170), 18, 1)
	T(
		"Fahnenstange",
		"Zylinder",
		Vector3.new(5, 0.25, 0.25),
		CFrame.new(0, 5.3, 8.7) * CFrame.Angles(0, 0, math.pi / 2),
		F.weiss
	)
	T("Fahne", "Block", Vector3.new(0.08, 1.2, 2), CFrame.new(0, 7.1, 9.7), koralle, M.Fabric)
	-- Namen an beiden Seiten
	for _, s in { -1, 1 } do
		local schild = T("Namensschild", "Block", Vector3.new(0.1, 0.8, 5), CFrame.new(s * 4.55, 1.3, 3), F.weiss)
		B:schrift(schild, "Inselhüpfer", if s > 0 then Enum.NormalId.Right else Enum.NormalId.Left, F.dunkel, 30)
	end
	-- Einstieg: unsichtbares Teil am Bug mit dem Prompt
	local einstieg = T("Einstieg", "Block", Vector3.new(2, 1, 2), CFrame.new(0, 3, -6.5), F.weiss, nil, false)
	einstieg.Transparency = 1
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "EinsteigenPrompt"
	prompt.ActionText = "Einsteigen"
	prompt.ObjectText = "Inselboot"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = einstieg
	table.insert(prompts, prompt)
	m.PrimaryPart = wurzel
	Perlenbucht.markiere(m, "Inselboot") -- daran erkennen die Bildschirme das Boot (src/client/Inselboot.luau)
	m.Parent = eltern
	return m
end

-- Bootsglocke an einer Haltestelle (fuss = Oberkante des Stegs)
local function baueGlocke(eltern: Instance, halte): ProximityPrompt
	local B = Perlenbucht.Bauer.neu(0)
	local m = Instance.new("Model")
	m.Name = "Bootsglocke_" .. halte.id
	m.Parent = eltern
	local fuss: Vector3 = halte.glocke
	B:teil(
		m,
		"Pfosten",
		"Block",
		Vector3.new(0.5, 5.2, 0.5),
		CFrame.new(fuss + Vector3.new(0, 2.6, 0)),
		F.holzDunkel,
		M.Wood,
		true
	)
	B:teil(
		m,
		"Galgen",
		"Block",
		Vector3.new(0.4, 0.4, 2.2),
		CFrame.new(fuss + Vector3.new(0, 5, 0.9)),
		F.holzDunkel,
		M.Wood
	)
	local glocke = B:teil(
		m,
		"Glocke",
		"Ei",
		Vector3.new(1.3, 1.5, 1.3),
		CFrame.new(fuss + Vector3.new(0, 4.1, 1.6)),
		F.gold,
		M.Metal
	)
	B:teil(
		m,
		"Glockenrand",
		"Zylinder",
		Vector3.new(0.2, 1.5, 1.5),
		CFrame.new(fuss + Vector3.new(0, 3.45, 1.6)) * CFrame.Angles(0, 0, math.pi / 2),
		F.gold,
		M.Metal
	)
	B:teil(m, "Kloeppel", "Ball", Vector3.new(0.4, 0.4, 0.4), CFrame.new(fuss + Vector3.new(0, 3.2, 1.6)), F.holzDunkel)
	local schild =
		B:teil(m, "Schild", "Block", Vector3.new(2.6, 1, 0.15), CFrame.new(fuss + Vector3.new(0, 2.2, -0.35)), F.creme)
	B:schrift(schild, "⛵ Boot rufen", Enum.NormalId.Front, F.dunkel, 40)
	B:schrift(schild, "⛵ Boot rufen", Enum.NormalId.Back, F.dunkel, 40)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RufenPrompt"
	prompt.ActionText = "Boot rufen"
	prompt.ObjectText = "Bootsglocke"
	prompt.HoldDuration = 0.4
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("Halte", halte.id)
	prompt.Parent = glocke
	return prompt
end

-- Schild am Hafen
local function baueHafenschild(eltern: Instance)
	local B = Perlenbucht.Bauer.neu(0)
	local m = Instance.new("Model")
	m.Name = "Inselboot_Schild"
	m.Parent = eltern
	local fuss = Vector3.new(-30.2, InselbootDaten.HAFEN_STEG_Y, 304.3)
	for _, x in { -1.8, 1.8 } do
		B:teil(
			m,
			"Pfosten",
			"Block",
			Vector3.new(0.35, 5.6, 0.35),
			CFrame.new(fuss + Vector3.new(x, 2.8, 0)),
			F.weiss,
			nil,
			true
		)
	end
	local tafel = B:teil(
		m,
		"Tafel",
		"Block",
		Vector3.new(4.6, 2.6, 0.2),
		CFrame.new(fuss + Vector3.new(0, 4.4, 0)),
		Color3.fromRGB(110, 200, 210)
	)
	B:schrift(tafel, "⛵ Inselboot\n🌴 💎 🐚", Enum.NormalId.Front, F.weiss, 40)
	B:schrift(tafel, "⛵ Inselboot\n🌴 💎 🐚", Enum.NormalId.Back, F.weiss, 40)
end

-- Abschnitt: Fahrgäste ---------------------------------------------------------------------------

local function humanoidVon(player: Player): Humanoid?
	local character = player.Character
	local h = character and character:FindFirstChildOfClass("Humanoid")
	return if h and h.Health > 0 then h else nil
end

local function istBootSitz(teil: Instance?): boolean
	return teil ~= nil and table.find(sitze, teil :: any) ~= nil
end

local function fahrgaeste(): { Player }
	local liste = {}
	for _, s in sitze do
		local h = s.Occupant
		local p = h and Players:GetPlayerFromCharacter(h.Parent)
		if p then
			table.insert(liste, p)
		end
	end
	return liste
end

-- Stellt einen Spieler an den Ausstieg der Haltestelle (nummer verteilt mehrere nebeneinander)
local function aufDenSteg(player: Player, halteId: string, nummer: number?)
	local h = InselbootDaten.halte(halteId)
	local character = player.Character
	if not h or not character then
		return
	end
	local blick: Vector3 = h.blick
	local quer = Vector3.new(-blick.Z, 0, blick.X)
	local k = (nummer or 1) - 1
	local versatz = quer * ((k % 3) - 1) * 1.6 - blick * math.floor(k / 3) * 1.6
	local p: Vector3 = h.ausstieg + versatz
	local wurzel = character:FindFirstChild("HumanoidRootPart")
	if wurzel and wurzel:IsA("BasePart") then
		wurzel.AssemblyLinearVelocity = Vector3.zero
	end
	character:PivotTo(CFrame.lookAt(p, p + blick))
end

local function aussteigenLassen(player: Player, halteId: string?, nummer: number?)
	local h = humanoidVon(player)
	if h and istBootSitz(h.SeatPart) then
		absichtlich[h] = true
		local seat = h.SeatPart :: Seat
		h.Sit = false
		local weld = seat:FindFirstChild("SeatWeld")
		if weld then
			weld:Destroy()
		end
	end
	if halteId then
		-- einen Moment warten, bis die Sitz-Verbindung wirklich weg ist
		task.defer(aufDenSteg, player, halteId, nummer)
	end
end

local function einsteigen(player: Player)
	if not boot then
		return
	end
	local h = humanoidVon(player)
	if not h then
		return
	end
	if zustand.abfahrt > 0 then
		Jobs.meldung(player, "Das Inselboot ist gerade unterwegs. Ruf es mit der Glocke!")
		Jobs.klang(player, "Nein")
		return
	end
	local bug = (boot:GetPivot() * CFrame.new(0, 3, -6.5)).Position
	if not Jobs.nahGenug(player, bug, EINSTEIGEN_ABSTAND) then
		return
	end
	if istBootSitz(h.SeatPart) then
		return
	end
	for _, s in sitze do
		if s.Occupant == nil then
			s:Sit(h)
			Jobs.klang(player, "Plopp")
			return
		end
	end
	Jobs.meldung(player, "Das Inselboot ist voll. Warte auf die nächste Fahrt!")
	Jobs.klang(player, "Nein")
end

-- Abschnitt: Fahrt -------------------------------------------------------------------------------

local function losfahren(ziel: string)
	local von = zustand.ort
	if not von or von == ziel or not InselbootDaten.route(von, ziel) then
		zustand.ziel = nil
		zustand.ablegen = 0
		zeigeZustand()
		return
	end
	zustand.von = von
	zustand.nach = ziel
	zustand.ort = nil
	zustand.abfahrt = jetzt()
	zustand.ziel = nil
	zustand.ablegen = 0
	zeigeZustand()
	for _, p in fahrgaeste() do
		Jobs.klang(p, "JobStart")
	end
end

local function ankommen()
	local ziel = zustand.nach :: string
	local h = InselbootDaten.halte(ziel)
	if boot and h then
		boot:PivotTo(h.liege)
	end
	local gaeste = fahrgaeste()
	zustand.ort = ziel
	zustand.von = nil
	zustand.nach = nil
	zustand.abfahrt = 0
	zeigeZustand()
	local insel = ziel ~= "Hafen"
	for i, p in gaeste do
		aussteigenLassen(p, ziel, i)
		if insel then
			local hatDetektor = PlayerData.getFortschritt(p, "Detektor") > 0
			if hatDetektor then
				Jobs.meldung(
					p,
					"Willkommen auf der " .. haltName(ziel) .. "! Such mit deinem Metalldetektor nach Schätzen."
				)
			else
				Jobs.meldung(
					p,
					"Willkommen auf der "
						.. haltName(ziel)
						.. "! Hier liegen Schätze im Sand. Einen Metalldetektor gibt es am Hafen."
				)
			end
		else
			Jobs.meldung(p, "Zurück im Hafen!")
		end
	end
end

-- Gerufen? Dann fährt das leere Boot zur ersten gerufenen Haltestelle
local function rufeBearbeiten()
	while #zustand.rufe > 0 do
		local ziel = table.remove(zustand.rufe, 1)
		if ziel ~= zustand.ort then
			zustand.ziel = ziel
			zustand.gerufen = true
			zustand.ablegen = jetzt() + LEER_ABLEGEN
			zeigeZustand()
			return
		end
	end
end

local function takt()
	local t = jetzt()
	if zustand.abfahrt > 0 then
		local r = InselbootDaten.route(zustand.von :: string, zustand.nach :: string)
		if not r or t >= zustand.abfahrt + r.dauer then
			ankommen()
			rufeBearbeiten()
		end
		return
	end
	if zustand.ziel and zustand.ablegen > 0 and t >= zustand.ablegen then
		local ziel = zustand.ziel :: string
		if #fahrgaeste() == 0 and not zustand.gerufen then
			-- alle sind vor dem Ablegen wieder ausgestiegen
			zustand.ziel = nil
			zustand.ablegen = 0
			zeigeZustand()
			rufeBearbeiten()
			return
		end
		zustand.gerufen = false
		losfahren(ziel)
	end
end

local function rufen(player: Player, halteId: string)
	local h = InselbootDaten.halte(halteId)
	if not h or not Jobs.nahGenug(player, h.glocke, 16) then
		return
	end
	Jobs.klang(player, "Klingel")
	if zustand.ort == halteId and zustand.abfahrt == 0 then
		if zustand.ziel then
			Jobs.meldung(player, "Das Inselboot legt gleich ab. Schnell einsteigen!")
		else
			Jobs.meldung(player, "Das Inselboot liegt schon hier. Steig einfach ein!")
		end
		return
	end
	if zustand.nach == halteId then
		Jobs.meldung(player, "Das Inselboot ist schon auf dem Weg zu dir!")
		return
	end
	if zustand.abfahrt == 0 and not zustand.ziel and #fahrgaeste() == 0 then
		zustand.ziel = halteId
		zustand.gerufen = true
		zustand.ablegen = jetzt() + LEER_ABLEGEN
		zeigeZustand()
		Jobs.meldung(player, "Das Inselboot kommt! Warte am Steg.")
		return
	end
	if not table.find(zustand.rufe, halteId) then
		table.insert(zustand.rufe, halteId)
	end
	Jobs.meldung(player, "Das Inselboot ist gerade besetzt. Es kommt, sobald es frei ist.")
end

-- Wünsche vom Client: ("Ziel", id) oder ("Aussteigen")
local function anfrage(player: Player, art: any, id: any)
	local t = jetzt()
	if (letzteAnfrage[player] or 0) + ANFRAGE_PAUSE > t then
		return
	end
	letzteAnfrage[player] = t
	local h = humanoidVon(player)
	if not h or not istBootSitz(h.SeatPart) then
		return
	end
	if art == "Aussteigen" then
		if zustand.abfahrt == 0 and zustand.ort then
			aussteigenLassen(player, zustand.ort)
		end
		return
	end
	if art ~= "Ziel" or type(id) ~= "string" or not InselbootDaten.halte(id) then
		return
	end
	if zustand.abfahrt > 0 or not zustand.ort or id == zustand.ort then
		return
	end
	local neu = zustand.ziel ~= id
	if neu and zustand.gerufen and zustand.ziel and not table.find(zustand.rufe, zustand.ziel) then
		-- das Boot war gerufen worden: der Ruf kommt nach dieser Fahrt dran
		table.insert(zustand.rufe, zustand.ziel)
	end
	zustand.gerufen = false
	zustand.ziel = id
	if zustand.ablegen == 0 or zustand.ablegen < jetzt() + 2 then
		zustand.ablegen = jetzt() + ABLEGEN_NACH
	end
	zeigeZustand()
	if neu then
		for _, p in fahrgaeste() do
			Jobs.meldung(p, "Das Inselboot fährt gleich zur " .. haltName(id) .. "!")
		end
	end
end

-- Abschnitt: Start -------------------------------------------------------------------------------

function Inselboot.init(welt: any, remotes: { [string]: RemoteEvent })
	if gestartet then
		return
	end
	gestartet = true
	remote = remotes.Inselboot
	local wurzel = if type(welt) == "table" and typeof(welt.Ordner) == "Instance" then welt.Ordner else Workspace
	local ordner = Instance.new("Folder")
	ordner.Name = "Inselboot"
	ordner.Parent = wurzel
	local start = InselbootDaten.halte("Hafen")
	if not start then
		warn("[Inselboot] Keine Haltestelle Hafen")
		return
	end
	boot = baueBoot(ordner, start.liege)
	baueHafenschild(ordner)
	for _, h in InselbootDaten.Haltestellen do
		local ok, prompt = pcall(baueGlocke, ordner, h)
		if ok then
			prompt.Triggered:Connect(function(player)
				local ok2, fehler = pcall(rufen, player, h.id)
				if not ok2 then
					warn("[Inselboot] rufen: " .. tostring(fehler))
				end
			end)
		else
			warn("[Inselboot] Glocke " .. h.id .. ": " .. tostring(prompt))
		end
	end
	for _, p in prompts do
		p.Triggered:Connect(function(player)
			local ok, fehler = pcall(einsteigen, player)
			if not ok then
				warn("[Inselboot] einsteigen: " .. tostring(fehler))
			end
		end)
	end
	-- Wer am Liegeplatz vom Sitz springt, landet auf dem Steg (nicht zwischen Boot und Steg im Wasser);
	-- wer unterwegs abspringt, sitzt sofort wieder
	for _, s in sitze do
		local letzter: Humanoid? = nil
		s:GetPropertyChangedSignal("Occupant"):Connect(function()
			local h = s.Occupant
			if h then
				letzter = h
				return
			end
			local war = letzter
			letzter = nil
			if not war then
				return
			end
			if absichtlich[war] then
				absichtlich[war] = nil
				return
			end
			local player = Players:GetPlayerFromCharacter(war.Parent)
			if not player or war.Health <= 0 then
				return
			end
			if zustand.abfahrt == 0 and zustand.ort then
				task.defer(aufDenSteg, player, zustand.ort)
			elseif zustand.abfahrt > 0 then
				-- unterwegs vom Sitz gesprungen (z. B. Sprung-Knopf am Handy): gleich wieder hinsetzen
				task.defer(function()
					if
						zustand.abfahrt > 0
						and s.Occupant == nil
						and war.Parent
						and war.Health > 0
						and not war.SeatPart
					then
						s:Sit(war)
					end
				end)
			end
		end)
	end
	if remote then
		remote.OnServerEvent:Connect(function(player, art, id)
			local ok, fehler = pcall(anfrage, player, art, id)
			if not ok then
				warn("[Inselboot] Anfrage: " .. tostring(fehler))
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player)
		letzteAnfrage[player] = nil
	end)
	zeigeZustand()
	task.spawn(function()
		while true do
			task.wait(TAKT)
			local ok, fehler = pcall(takt)
			if not ok then
				warn("[Inselboot] " .. tostring(fehler))
			end
		end
	end)
	print("[Inselboot] bereit am Hafen")
end

-- Nur für Tests
Inselboot._intern = {
	zustand = function()
		return zustand
	end,
	sitze = sitze,
	rufen = rufen,
	einsteigen = einsteigen,
	anfrage = anfrage,
	takt = takt,
}

return Inselboot
