-- Gleitschirm-Start auf dem Puddingvulkan: Für Perlen (Config.Gleitschirm.Preis) vom Kraterrand ins Tal gleiten.
--
-- Die Rampe baut Zonen/Puddingvulkan.luau (Modell mit Tag "Gleitschirmstart", Attribute StartPunkt und Richtung,
-- unsichtbares Teil "Verleih" für den Prompt). Dieses Modul:
--   1. hängt den Prompt "Gleitschirm leihen" an die Rampe,
--   2. prüft beim Drücken alles (nah genug, nicht schon in der Luft, nicht sitzend, nicht umgeplumpst,
--      Spielstand geladen) und zieht die Perlen erst ab, wenn der Flug wirklich losgeht,
--   3. stellt den Glibb an die Startkante, schweißt ihm den Schirm an (eigene Welds mit festem C0, nichts
--      mit Kollision oder Masse) und sagt seinem Bildschirm "Start" (Remote "Gleitschirm"),
--   4. beendet den Flug sauber: Meldung vom Client (gelandet, Wasser, angestoßen), Job angenommen, Umplumpsen,
--      Hinsetzen, Tod, neue Figur, Verlassen oder Zeitgrenze (Config.Gleitschirm.MaxFlug).
-- Geflogen wird auf dem Bildschirm des Spielers (src/client/Gleitschirm.luau): Der Client rechnet die Physik
-- seiner eigenen Figur ohnehin selbst, so fliegt sie ohne Ruckeln.
--
-- Spieler-Attribut für den Client: Gleitschirm (true, solange der Flug läuft).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local Gleitschirm = {}

local TAG = "Gleitschirmstart"
local ABSTAND = 14 -- so nah muss man am Verleih stehen
local ANFRAGE_PAUSE = 1
local SCHIRM_FARBEN = {
	Color3.fromRGB(255, 120, 170),
	Color3.fromRGB(255, 200, 90),
	Color3.fromRGB(120, 200, 255),
	Color3.fromRGB(150, 225, 140),
	Color3.fromRGB(196, 170, 240),
}

type Flug = {
	nummer: number,
	schirm: Model?,
	jobBeimStart: string?,
	verbindungen: { RBXScriptConnection },
}

local fluege: { [Player]: Flug } = {}
local letzteAnfrage: { [Player]: number } = {}
local remote: RemoteEvent? = nil
local flugZahl = 0
local gestartet = false

local function einstellung(name: string, standard: number): number
	local c = (Config :: any).Gleitschirm
	local w = c and c[name]
	return if type(w) == "number" then w else standard
end

-- Abschnitt: Der Schirm an der Figur -----------------------------------------------------------------

-- Ein Teil des Schirms: an das HumanoidRootPart geschweißt (fester Versatz), ohne Masse und Kollision.
local function schirmTeil(
	m: Model,
	wurzel: BasePart,
	name: string,
	groesse: Vector3,
	versatz: CFrame,
	farbe: Color3,
	form: Enum.PartType?
)
	local p = Instance.new("Part")
	p.Name = name
	if form then
		p.Shape = form
	end
	p.Size = groesse
	p.Color = farbe
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = form == nil
	-- Weld mit festem C0: hängt nicht davon ab, wo das Teil beim Einfügen gerade steht
	p.CFrame = wurzel.CFrame * versatz
	local w = Instance.new("Weld")
	w.Name = "SchirmWeld"
	w.Part0 = wurzel
	w.Part1 = p
	w.C0 = versatz
	w.Parent = p
	p.Parent = m
	return p
end

-- Leine (dünner Stab) von a nach b, beide im Raum des HumanoidRootPart
local function leine(m: Model, wurzel: BasePart, a: Vector3, b: Vector3)
	local d = b - a
	local laenge = d.Magnitude
	if laenge < 0.05 then
		return
	end
	local x = d / laenge
	local hilf = if math.abs(x.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
	local z = x:Cross(hilf).Unit
	local y = z:Cross(x).Unit
	schirmTeil(
		m,
		wurzel,
		"Leine",
		Vector3.new(laenge, 0.08, 0.08),
		CFrame.fromMatrix((a + b) / 2, x, y, z),
		Color3.fromRGB(245, 245, 245),
		Enum.PartType.Cylinder
	)
end

-- Bunter Schirm als Bogen über dem Glibb, Leinen zu den Schultern, kleines Gurtzeug
local function schirmAnlegen(character: Model, wurzel: BasePart): Model
	local alt = character:FindFirstChild("Gleitschirm")
	if alt then
		alt:Destroy()
	end
	local m = Instance.new("Model")
	m.Name = "Gleitschirm"
	m.Parent = character
	-- Bogen: 9 Zellen, Mitte 7,5 Studs über dem Rumpf, Spannweite etwa 15 (lokal: X = rechts, -Z = vorne)
	local zellen = 9
	local radius = 8.5
	local bogen = math.rad(110)
	local hoehe = 7.5 - radius -- Mittelpunkt des Bogens
	for i = 1, zellen do
		local w = -bogen / 2 + bogen * (i - 0.5) / zellen
		local pos = Vector3.new(math.sin(w) * radius, hoehe + math.cos(w) * radius, 0.4)
		local breite = 2 * radius * math.sin(bogen / zellen / 2) + 0.15
		local cf = CFrame.new(pos) * CFrame.Angles(0, 0, -w) * CFrame.Angles(math.rad(-8), 0, 0)
		schirmTeil(m, wurzel, "Zelle", Vector3.new(breite, 0.5, 4.2), cf, SCHIRM_FARBEN[(i - 1) % #SCHIRM_FARBEN + 1])
	end
	-- Leinen von den äußeren und mittleren Zellen zu den Schultern
	for _, seite in { -1, 1 } do
		local schulter = Vector3.new(seite * 0.9, 1.2, 0)
		for _, w in { bogen / 2 * 0.95, bogen / 2 * 0.45 } do
			local wi = w * seite
			local oben = Vector3.new(math.sin(wi) * (radius - 0.3), hoehe + math.cos(wi) * (radius - 0.3), 0.4)
			leine(m, wurzel, schulter, oben)
		end
	end
	-- Gurtzeug: Sitzbrett unter dem Glibb
	schirmTeil(m, wurzel, "Gurt", Vector3.new(2.2, 0.3, 1.4), CFrame.new(0, -1.6, 0.3), Color3.fromRGB(90, 96, 120))
	return m
end

-- Abschnitt: Flug ------------------------------------------------------------------------------

local MELDUNG_ENDE = {
	Landung = "Sanft gelandet! 🪂",
	Wasser = "Platsch! Du bist im Wasser gelandet. 🪂",
	Hindernis = "Uff, angestoßen! Der Flug ist vorbei.",
	Job = "Gleitflug beendet: Du hast einen Job angefangen.",
	Zeit = "Der Gleitflug ist vorbei.",
}

local function beenden(player: Player, grund: string)
	local f = fluege[player]
	if not f then
		return
	end
	fluege[player] = nil
	for _, v in f.verbindungen do
		v:Disconnect()
	end
	if f.schirm then
		f.schirm:Destroy()
	end
	if player.Parent then
		player:SetAttribute("Gleitschirm", nil)
		if remote then
			remote:FireClient(player, "Ende", grund)
		end
		local text = MELDUNG_ENDE[grund]
		if text then
			Jobs.meldung(player, text)
		end
	end
end

local function ablehnen(player: Player, text: string)
	Jobs.meldung(player, text)
	Jobs.klang(player, "Nein")
end

local function starten(player: Player, station: Model, verleih: BasePart)
	if fluege[player] then
		return
	end
	local jetzt = os.clock()
	if letzteAnfrage[player] and jetzt - letzteAnfrage[player] < ANFRAGE_PAUSE then
		return
	end
	letzteAnfrage[player] = jetzt
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	if not (character and humanoid and wurzel and wurzel:IsA("BasePart")) or not Jobs.lebt(player) then
		return
	end
	if not Jobs.nahGenug(player, verleih.Position, ABSTAND) then
		return
	end
	if humanoid.SeatPart ~= nil then
		ablehnen(player, "Steh erst auf, dann kannst du losfliegen.")
		return
	end
	if character:GetAttribute("Ragdoll") == true then
		ablehnen(player, "Erst wieder aufstehen, dann kannst du losfliegen.")
		return
	end
	local startPunkt = station:GetAttribute("StartPunkt")
	local richtung = station:GetAttribute("Richtung")
	if typeof(startPunkt) ~= "Vector3" or typeof(richtung) ~= "Vector3" then
		return
	end
	richtung = Vector3.new(richtung.X, 0, richtung.Z)
	if richtung.Magnitude < 0.01 then
		return
	end
	richtung = richtung.Unit
	if not PlayerData.get(player) then
		ablehnen(player, "Dein Spielstand lädt noch. Versuch es gleich nochmal!")
		return
	end
	local preis = math.max(0, math.floor(einstellung("Preis", 100)))
	-- Erst jetzt bezahlen: alles ist geprüft, der Flug startet sofort
	if not PlayerData.ausgeben(player, preis) then
		ablehnen(
			player,
			string.format(
				"Ein Gleitschirm-Flug kostet %d Perlen. Dir fehlen noch %d.",
				preis,
				preis - PlayerData.getPerlen(player)
			)
		)
		return
	end

	flugZahl += 1
	local f: Flug = { nummer = flugZahl, schirm = nil, jobBeimStart = Jobs.aktiv(player), verbindungen = {} }
	fluege[player] = f

	-- An die Startkante stellen (die Füße auf der Rampe, Blick in Startrichtung)
	local hoch = humanoid.HipHeight + wurzel.Size.Y / 2 + 0.3
	local start = CFrame.lookAt(startPunkt + Vector3.new(0, hoch, 0), startPunkt + Vector3.new(0, hoch, 0) + richtung)
	character:PivotTo(start)
	wurzel.AssemblyLinearVelocity = richtung * einstellung("Tempo", 36)
	f.schirm = schirmAnlegen(character, wurzel)
	player:SetAttribute("Gleitschirm", true)

	-- Sauber beenden, wenn etwas dazwischenkommt
	table.insert(
		f.verbindungen,
		humanoid.Died:Connect(function()
			beenden(player, "Ende")
		end)
	)
	table.insert(
		f.verbindungen,
		player.CharacterRemoving:Connect(function()
			beenden(player, "Ende")
		end)
	)
	table.insert(
		f.verbindungen,
		humanoid:GetPropertyChangedSignal("SeatPart"):Connect(function()
			if humanoid.SeatPart then
				beenden(player, "Ende")
			end
		end)
	)
	table.insert(
		f.verbindungen,
		character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
			if character:GetAttribute("Ragdoll") == true then
				beenden(player, "Ende")
			end
		end)
	)
	table.insert(
		f.verbindungen,
		player:GetAttributeChangedSignal("JobArt"):Connect(function()
			-- Nur ein neu angefangener Job beendet den Flug (eine ablaufende Job-Uhr nicht)
			local job = player:GetAttribute("JobArt")
			if job ~= nil and job ~= f.jobBeimStart then
				beenden(player, "Job")
			end
		end)
	)
	local nummer = f.nummer
	task.delay(einstellung("MaxFlug", 150), function()
		local jetzt2 = fluege[player]
		if jetzt2 and jetzt2.nummer == nummer then
			beenden(player, "Zeit")
		end
	end)

	Jobs.klang(player, "Gekauft")
	Jobs.meldung(player, "Los geht's! Lenk wie beim Laufen (Stick oder W A S D). Landen kannst du überall. 🪂")
	if remote then
		remote:FireClient(player, "Start", start, richtung)
	end
end

-- Abschnitt: Rampe ------------------------------------------------------------------------------

local function stationEinrichten(station: Instance)
	if not station:IsA("Model") or station:GetAttribute("GleitschirmBereit") then
		return
	end
	local verleih = station:FindFirstChild("Verleih")
	if not (verleih and verleih:IsA("BasePart")) then
		return
	end
	station:SetAttribute("GleitschirmBereit", true)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "GleitschirmPrompt"
	prompt.ActionText = "Gleitschirm fliegen"
	prompt.ObjectText = string.format("%d Perlen", math.floor(einstellung("Preis", 100)))
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = verleih
	prompt.Triggered:Connect(function(player)
		local ok, fehler = pcall(starten, player, station, verleih)
		if not ok then
			warn("[Gleitschirm] starten: " .. tostring(fehler))
			-- Ist der Flug halb angelaufen, sauber aufräumen (die Perlen sind dann schon bezahlt)
			if fluege[player] then
				beenden(player, "Ende")
			end
		end
	end)
end

-- Abschnitt: Start ------------------------------------------------------------------------------

function Gleitschirm.init(remotes)
	if gestartet then
		return
	end
	gestartet = true
	Jobs.init(remotes)
	remote = remotes and remotes.Gleitschirm
	if remote then
		remote.OnServerEvent:Connect(function(player, art, grund)
			if art == "Ende" and fluege[player] then
				local g = if grund == "Wasser" or grund == "Hindernis" then grund else "Landung"
				beenden(player, g)
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player)
		beenden(player, "Ende")
		letzteAnfrage[player] = nil
	end)
	-- Die Rampe entsteht erst mit dem Festland (im Hintergrund)
	CollectionService:GetInstanceAddedSignal(TAG):Connect(function(station)
		task.defer(stationEinrichten, station)
	end)
	for _, station in CollectionService:GetTagged(TAG) do
		stationEinrichten(station)
	end
end

-- Für Tests: läuft gerade ein Flug?
function Gleitschirm.fliegt(player: Player): boolean
	return fluege[player] ~= nil
end

return Gleitschirm
