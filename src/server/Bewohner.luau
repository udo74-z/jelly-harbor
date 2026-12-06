-- Bewohner: Glibb-Nachbarn (NPCs), die durch die Stadt watscheln, plaudern und umplumpsen,
-- wenn man sie anrempelt.
--
-- So funktioniert es:
--   * Eine Grundfigur wird einmal mit Players:CreateHumanoidModelFromDescription gebaut und dann
--     für jeden Bewohner kopiert. Glibb.verwandle macht daraus einen Gelee-Glibb in Pastellfarbe.
--   * Jeder Bewohner gehört zu einer Gruppe mit eigenen Wegpunkten (Stadt, später z. B. Wackelhausen)
--     und läuft nur zwischen benachbarten Punkten seiner Gruppe hin und her. Die Stadt-Wegpunkte sind
--     ein Rundweg und werden der Reihe nach abgelaufen (vorwärts oder rückwärts).
--   * Eine einzige Schleife (alle 0,2 s) steuert alle Bewohner: laufen, Pause machen, plaudern,
--     nach dem Umfallen wieder aufstehen. Hängt einer fest, springt er oder sucht sich ein neues
--     Ziel; ist er ganz verloren (ins Wasser gefallen, weit weg), wird er zurückgesetzt.
--   * Der Server rechnet die Physik der Bewohner (SetNetworkOwner(nil)).
--
-- Öffentlich:
--   Bewohner.init(welt, Glibb, Ragdoll)                      Stadtbewohner auf welt.Wegpunkte
--       (welt.BewohnerAnzahl und welt.BewohnerGruppe sind optional, z. B. für die Lobby)
--   Bewohner.weitereGruppe(wegpunkte, anzahl, gruppenName?, rundweg?)
--       weitere Bewohner auf eigenen Wegpunkten (rundweg = true: der Reihe nach laufen)
--   Bewohner.anstossen(model, stoss)                         Bewohner plumpst um (z. B. von einer Zeitung)

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Kleidung = require(ReplicatedStorage.Shared.Kleidung)

local Bewohner = {}

----------------------------------------------------------------------
-- Einstellungen
----------------------------------------------------------------------

local MAX_BEWOHNER = 24 -- höchstens so viele Bewohner insgesamt (alle Gruppen)
local STADT_ANZAHL = 7 -- Bewohner der Hafenstadt
local TAKT = 0.2 -- Sekunden zwischen zwei Steuer-Schritten
local NACHBAR_RADIUS = 48 -- Wegpunkte, die so nah beieinander liegen, sind verbunden
local MAX_NACHBARN = 6
local SEITEN_ABSTAND = 1.0 -- halbe Körperbreite: so weit seitlich prüft freierWeg zusätzlich
local RAMPE_SCHWELLE = 14 -- ab dieser Aufprall-Geschwindigkeit (Studs/s) plumpst ein Bewohner um
local UMFALL_DAUER = 2.5
local VERLOREN_ABSTAND = 70 -- so weit weg vom nächsten eigenen Wegpunkt gilt man als verloren
local WIEDERKEHR_ZEIT = 8 -- Sekunden bis ein verschwundener Bewohner neu erscheint

-- Animationen (Roblox-Standard R15)
local ANIM_GEHEN = "rbxassetid://507777826"
local ANIM_STEHEN = "rbxassetid://507766388"

-- Pastellfarben (bewusst nicht das Spieler-Blau)
local FARBEN = {
	Color3.fromRGB(255, 160, 190), -- Erdbeer
	Color3.fromRGB(140, 220, 180), -- Minze
	Color3.fromRGB(196, 160, 255), -- Lavendel
	Color3.fromRGB(255, 196, 140), -- Pfirsich
	Color3.fromRGB(250, 226, 120), -- Zitrone
	Color3.fromRGB(255, 140, 150), -- Himbeere
	Color3.fromRGB(176, 226, 120), -- Pistazie
	Color3.fromRGB(236, 170, 236), -- Flieder
	Color3.fromRGB(255, 176, 120), -- Aprikose
	Color3.fromRGB(150, 214, 210), -- Salbei-Türkis
}

local NAMEN = {
	"Wabbelina",
	"Herr Glibber",
	"Puddi",
	"Quabbel",
	"Wackeline",
	"Gelli",
	"Zitterbert",
	"Bibber",
	"Plumpsi",
	"Frau Schlotter",
	"Waberich",
	"Glumpi",
}

-- Sätze für die Sprechblasen
local SAETZE = {
	"Schönes Wetter heute!",
	"Ich wackel mal weiter.",
	"Die Möwen sind heute frech!",
	"Perlen machen glücklich!",
	"Uff, mein Bauch wabbelt.",
	"Hast du die Post gesehen?",
	"Der Leuchtturm ist so hübsch!",
	"Heute gibt's Pudding!",
	"Wabbel, wabbel ...",
	"Im Hafen riecht's nach Fisch.",
	"Ich hab mich verlaufen. Glaub ich.",
	"Hihi, das kitzelt!",
}
local GRUESSE = {
	"Hallo, Nachbar!",
	"Hallihallo!",
	"Na, alles wackelig?",
	"Guten Tag!",
	"Huhu!",
	"Schön, dich zu sehen!",
}
local NACH_STURZ = {
	"Hey, pass doch auf!",
	"Hoppla!",
	"Uiii!",
	"Das war wackelig!",
	"Mein Pudding!",
	"Alles noch dran?",
}

----------------------------------------------------------------------
-- Zustand
----------------------------------------------------------------------

type Gruppe = {
	name: string,
	punkte: { Vector3 },
	nachbarn: { { number } },
	start: { number }, -- Punkte, auf denen Bewohner erscheinen (siehe startPunkte)
	anzahl: number,
	minY: number,
	nr: number,
}

type Npc = {
	model: Model,
	humanoid: Humanoid,
	wurzel: BasePart,
	gruppe: Gruppe,
	name: string,
	farbe: Color3,
	tempo: number,
	zustand: string, -- "laufen" | "pause" | "liegt" | "aufstehen"
	ziel: number?,
	vorher: number?,
	zielSeit: number,
	letztesMoveTo: number,
	pauseBis: number,
	letztePos: Vector3,
	stillSeit: number,
	festCount: number,
	schwimmtSeit: number?,
	naechsterCheck: number,
	naechsteRede: number,
	letzterRempler: number,
	gehen: AnimationTrack?,
	stehen: AnimationTrack?,
	laeuftAnim: boolean?,
	blase: BillboardGui?,
	verbindungen: { RBXScriptConnection },
	weg: boolean,
	fehler: number,
}

local GlibbModul: any = nil
local RagdollModul: any = nil
local ordner: Instance? = nil
local gestartet = false
local wartendeGruppen: { { punkte: { Vector3 }, anzahl: number, name: string, rundweg: boolean? } } = {}
local gruppen: { Gruppe } = {}
local npcs: { Npc } = {}
local npcVonModel: { [Model]: Npc } = {}
local reserviert = 0 -- geplante Bewohner aller Gruppen
local vorlage: Model? = nil
local vorlageFehlschlaege = 0
local zufall = Random.new()
local nameNr = 0
local farbNr = 0
local schleifeLaeuft = false

----------------------------------------------------------------------
-- Hilfsfunktionen
----------------------------------------------------------------------

local function waehle<T>(liste: { T }): T
	return liste[zufall:NextInteger(1, #liste)]
end

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Der Server rechnet die Physik aller (nicht verankerten) Teile
local function serverBesitz(model: Model)
	for _, teil in model:GetDescendants() do
		if teil:IsA("BasePart") and not teil.Anchored then
			pcall(function()
				if teil:CanSetNetworkOwnership() then
					teil:SetNetworkOwner(nil)
				end
			end)
		end
	end
end

-- Kürzester Abstand (waagrecht) zu einer Spieler-Figur, und deren Wurzel-Teil
local function naechsterSpieler(pos: Vector3): (number, BasePart?)
	local bester, besterTeil = math.huge, nil
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local teil = character and character:FindFirstChild("HumanoidRootPart")
		if teil and teil:IsA("BasePart") then
			local d = flach(teil.Position - pos).Magnitude
			if d < bester then
				bester, besterTeil = d, teil
			end
		end
	end
	return bester, besterTeil
end

-- Liegt die Figur gerade am Boden (Ragdoll)?
local function liegt(npc: Npc): boolean
	return npc.model:GetAttribute("Ragdoll") == true
end

----------------------------------------------------------------------
-- Wegpunkt-Netz
----------------------------------------------------------------------

-- Ist der Weg von a nach b frei? Zwei Strahlen (Kniehöhe und Bauchhöhe) dürfen kein festes Teil
-- treffen. Gelände und Böden (Treffer von oben auf eine ansteigende Fläche) zählen nicht als
-- Hindernis, nicht-kollidierende Deko (Blumen, Schilder ...) auch nicht.
local function strahlFrei(start: Vector3, richtung: Vector3, params: RaycastParams, ausschluss: { Instance }): boolean
	params.FilterDescendantsInstances = ausschluss
	for _ = 1, 6 do
		local treffer = Workspace:Raycast(start, richtung, params)
		if not treffer then
			return true
		end
		local inst = treffer.Instance
		if inst:IsA("Terrain") then
			return true
		end
		if inst:IsA("BasePart") and inst.CanCollide and treffer.Normal.Y < 0.7 then
			return false
		end
		-- durch Deko und Böden hindurch weiter prüfen
		table.insert(ausschluss, inst)
		params.FilterDescendantsInstances = ausschluss
	end
	return true
end

-- Mittellinie und je eine Linie links und rechts (halbe Körperbreite daneben), jeweils in Knie- und
-- Bauchhöhe: So streifen die Bewohner nicht mit der Seite an Zaunpfosten, Briefkästen oder Autos.
local function freierWeg(a: Vector3, b: Vector3): boolean
	local ok, frei = pcall(function()
		local params = RaycastParams.new() -- Standard: die Liste unten wird ausgeschlossen
		local ausschluss: { Instance } = {}
		if ordner then
			table.insert(ausschluss, ordner)
		end
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(ausschluss, player.Character)
			end
		end
		params.FilterDescendantsInstances = ausschluss
		params.IgnoreWater = true
		local waagrecht = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
		local seite = if waagrecht.Magnitude > 0.01
			then Vector3.new(-waagrecht.Z, 0, waagrecht.X).Unit * SEITEN_ABSTAND
			else Vector3.zero
		for _, versatz in { Vector3.zero, seite, -seite } do
			for _, h in { 1.0, 2.4 } do
				local hoch = Vector3.new(0, h, 0) + versatz
				local start = a + hoch
				if not strahlFrei(start, (b + hoch) - start, params, table.clone(ausschluss)) then
					return false
				end
			end
		end
		return true
	end)
	return (not ok) or frei == true
end

-- Für jeden Wegpunkt die Nachbarn suchen (nah, ähnliche Höhe, freier Weg).
-- Ein Raster aus Zellen sorgt dafür, dass das auch bei tausenden Punkten schnell geht.
local function baueNetz(punkte: { Vector3 }): { { number } }
	local zellen: { [number]: { number } } = {}
	local function schluessel(cx: number, cz: number): number
		return (cx + 5000) * 10000 + (cz + 5000)
	end
	for i, p in punkte do
		local k = schluessel(math.floor(p.X / NACHBAR_RADIUS), math.floor(p.Z / NACHBAR_RADIUS))
		local zelle = zellen[k]
		if not zelle then
			zelle = {}
			zellen[k] = zelle
		end
		table.insert(zelle, i)
	end

	local nachbarn: { { number } } = {}
	for i, a in punkte do
		local cx, cz = math.floor(a.X / NACHBAR_RADIUS), math.floor(a.Z / NACHBAR_RADIUS)
		local kandidaten = {}
		for dx = -1, 1 do
			for dz = -1, 1 do
				local zelle = zellen[schluessel(cx + dx, cz + dz)]
				if zelle then
					for _, j in zelle do
						if j ~= i then
							local b = punkte[j]
							local d = flach(b - a).Magnitude
							if d > 2 and d <= NACHBAR_RADIUS and math.abs(b.Y - a.Y) < 6 then
								table.insert(kandidaten, { j = j, d = d })
							end
						end
					end
				end
			end
		end
		table.sort(kandidaten, function(x, y)
			return x.d < y.d
		end)
		local liste = {}
		for _, k in kandidaten do
			if #liste >= MAX_NACHBARN then
				break
			end
			if freierWeg(a, punkte[k.j]) then
				table.insert(liste, k.j)
			end
		end
		nachbarn[i] = liste
		if i % 150 == 0 then
			task.wait() -- bei sehr vielen Punkten den Server nicht anhalten
		end
	end
	return nachbarn
end

-- Nächster Wegpunkt einer Gruppe zu einer Position: Index und waagrechter Abstand
local function naechsterPunkt(g: Gruppe, pos: Vector3, ausser: number?): (number, number)
	local bester, besterAbstand = 1, math.huge
	for i, p in g.punkte do
		if i ~= ausser then
			local d = flach(p - pos).Magnitude
			if d < besterAbstand then
				bester, besterAbstand = i, d
			end
		end
	end
	return bester, besterAbstand
end

-- Rundweg (Stadt): Jeder Punkt ist nur mit dem vorigen und dem nächsten verbunden, denn nur diese
-- Strecken sind vom Erbauer als frei geprüft (sonst ginge es quer durch Gärten).
local function rundwegNetz(anzahl: number): { { number } }
	local nachbarn: { { number } } = {}
	for i = 1, anzahl do
		local vor = if i == 1 then anzahl else i - 1
		local nach = if i == anzahl then 1 else i + 1
		nachbarn[i] = if vor == nach then { vor } else { vor, nach }
	end
	return nachbarn
end

-- Punkte, auf denen Bewohner erscheinen dürfen: nur in Teilnetzen mit mindestens 3 Punkten.
-- Einzelne oder paarweise abgeschnittene Punkte (z. B. hinter einer Hecke) wären sonst eine Falle.
-- Gibt es kein solches Teilnetz, sind alle Punkte erlaubt.
local function startPunkte(nachbarn: { { number } }, anzahl: number): { number }
	local verbunden: { { number } } = {}
	for i = 1, anzahl do
		verbunden[i] = verbunden[i] or {}
		for _, j in nachbarn[i] or {} do
			table.insert(verbunden[i], j)
			verbunden[j] = verbunden[j] or {}
			table.insert(verbunden[j], i)
		end
	end
	local teilnetz: { [number]: number } = {}
	local groesse: { number } = {}
	for s = 1, anzahl do
		if not teilnetz[s] then
			local nr = #groesse + 1
			local stapel, n = { s }, 0
			teilnetz[s] = nr
			while #stapel > 0 do
				local i = table.remove(stapel) :: number
				n += 1
				for _, j in verbunden[i] do
					if not teilnetz[j] then
						teilnetz[j] = nr
						table.insert(stapel, j)
					end
				end
			end
			groesse[nr] = n
		end
	end
	local liste = {}
	for i = 1, anzahl do
		if groesse[teilnetz[i]] >= 3 then
			table.insert(liste, i)
		end
	end
	if #liste == 0 then
		for i = 1, anzahl do
			table.insert(liste, i)
		end
	end
	return liste
end

local function startPunkt(g: Gruppe): number
	if #g.start > 0 then
		return waehle(g.start)
	end
	return zufall:NextInteger(1, #g.punkte)
end

-- Nächstes Ziel: ein Nachbar des aktuellen Punkts, möglichst nicht der, von dem man kam
local function naechstesZiel(npc: Npc): number
	local g = npc.gruppe
	local aktuell = npc.ziel
	local liste = aktuell and g.nachbarn[aktuell]
	if liste and #liste > 0 then
		local auswahl = {}
		for _, j in liste do
			if j ~= npc.vorher then
				table.insert(auswahl, j)
			end
		end
		if #auswahl == 0 then
			return liste[1]
		end
		return waehle(auswahl)
	end
	-- kein Nachbar: zum nächstgelegenen anderen Punkt
	local i = naechsterPunkt(g, npc.wurzel.Position, aktuell)
	return i
end

----------------------------------------------------------------------
-- Figur erzeugen
----------------------------------------------------------------------

local function beschreibung(farbe: Color3): HumanoidDescription
	local d = Instance.new("HumanoidDescription")
	d.HeadColor = farbe
	d.TorsoColor = farbe
	d.LeftArmColor = farbe
	d.RightArmColor = farbe
	d.LeftLegColor = farbe
	d.RightLegColor = farbe
	d.HeightScale = 0.9
	d.BodyTypeScale = 0
	d.ProportionScale = 0
	return d
end

-- Grundfigur einmal bauen (das lädt bei Roblox Daten und kann kurz dauern), danach nur kopieren
local vorlageLaedt = false
local function holeVorlage(): Model?
	while vorlageLaedt do
		task.wait(0.1)
	end
	if vorlage then
		return vorlage
	end
	if vorlageFehlschlaege >= 5 then
		return nil
	end
	vorlageLaedt = true
	local ok, ergebnis = pcall(function()
		return Players:CreateHumanoidModelFromDescription(
			beschreibung(Color3.fromRGB(230, 230, 230)),
			Enum.HumanoidRigType.R15
		)
	end)
	vorlageLaedt = false
	if ok and typeof(ergebnis) == "Instance" and ergebnis:IsA("Model") then
		ergebnis.Archivable = true
		vorlage = ergebnis
		return ergebnis
	end
	vorlageFehlschlaege += 1
	warn("[Bewohner] Grundfigur konnte nicht gebaut werden: " .. tostring(ergebnis))
	return nil
end

-- Eine Animation auf dem Animator des Humanoids laden (Server-Animationen sehen alle Spieler)
local animWarnung = false
local function ladeAnimation(humanoid: Humanoid, id: string, prioritaet: string): AnimationTrack?
	local ok, track = pcall(function()
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if not animator then
			animator = Instance.new("Animator")
			animator.Parent = humanoid
		end
		local anim = Instance.new("Animation")
		anim.AnimationId = id
		local t = (animator :: Animator):LoadAnimation(anim)
		t.Looped = true
		pcall(function()
			t.Priority = (Enum.AnimationPriority :: any)[prioritaet]
		end)
		return t
	end)
	if ok and track then
		return track
	end
	if not animWarnung then
		animWarnung = true
		warn("[Bewohner] Animation konnte nicht geladen werden: " .. tostring(track))
	end
	return nil
end

-- Humanoid-Werte, die bei manchen Roblox-Versionen fehlen könnten, einzeln absichern
local function stelleHumanoidEin(humanoid: Humanoid, name: string, tempo: number)
	local function setze(fn: () -> ())
		pcall(fn)
	end
	setze(function()
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end)
	setze(function()
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end)
	setze(function()
		humanoid.DisplayName = name
	end)
	setze(function()
		humanoid.WalkSpeed = tempo
	end)
	setze(function()
		humanoid.UseJumpPower = false
		humanoid.JumpHeight = 5
	end)
	setze(function()
		humanoid.BreakJointsOnDeath = false
	end)
	setze(function()
		humanoid.RequiresNeck = false
	end)
	setze(function()
		-- Bewohner sollen nicht sterben können (z. B. beim Umfallen)
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	end)
	setze(function()
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	end)
end

local entfernen: (npc: Npc, neu: boolean) -> ()
local beruehrt: (npc: Npc, anderes: BasePart) -> ()

-- Richtet eine frisch kopierte Figur als Bewohner ein und stellt sie auf einen Wegpunkt der Gruppe.
local function richteEin(model: Model, gruppe: Gruppe): boolean
	nameNr += 1
	farbNr += 1
	local name = NAMEN[(nameNr - 1) % #NAMEN + 1]
	local farbe = FARBEN[(farbNr - 1) % #FARBEN + 1]
	local tempo = zufall:NextNumber(6.5, 9)
	model.Name = "Bewohner_" .. string.gsub(name, " ", "")
	model:SetAttribute("Bewohner", true)
	model:SetAttribute("BewohnerName", name)
	model:SetAttribute("Gruppe", gruppe.name)

	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local wurzel = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not (wurzel and wurzel:IsA("BasePart")) then
		model:Destroy()
		warn("[Bewohner] Grundfigur ohne Humanoid oder HumanoidRootPart")
		return false
	end

	-- Ein eventuell mitgeliefertes Animations-Skript entfernen, wir spielen die Animationen selbst
	local animate = model:FindFirstChild("Animate")
	if animate and animate:IsA("BaseScript") then
		animate:Destroy()
	end

	stelleHumanoidEin(humanoid, name, tempo)
	for _, teil in model:GetDescendants() do
		if teil:IsA("BasePart") and teil ~= wurzel then
			teil.Color = farbe
		end
	end

	-- Gelee-Glibb daraus machen
	if GlibbModul and type(GlibbModul.verwandle) == "function" then
		-- Bewohner tragen zufällig ein paar Sachen aus dem Kleiderschrank
		local ok, fehler = pcall(GlibbModul.verwandle, model, farbe, Kleidung.zufall(zufall))
		if not ok then
			warn("[Bewohner] Glibb.verwandle fehlgeschlagen: " .. tostring(fehler))
		end
	end

	-- Auf einen Wegpunkt stellen (Wegpunkte liegen 0,5 über dem Boden)
	local startIndex = startPunkt(gruppe)
	local p = gruppe.punkte[startIndex]
	local hoehe = humanoid.HipHeight + wurzel.Size.Y / 2 + 0.2
	if not model.PrimaryPart then
		model.PrimaryPart = wurzel
	end
	model:PivotTo(
		CFrame.new(p + Vector3.new(0, hoehe - 0.5, 0)) * CFrame.Angles(0, zufall:NextNumber(0, 2 * math.pi), 0)
	)
	pcall(function()
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
	model.Parent = ordner
	serverBesitz(model)

	if RagdollModul and type(RagdollModul.vorbereiten) == "function" then
		local ok, fehler = pcall(RagdollModul.vorbereiten, model)
		if not ok then
			warn("[Bewohner] Ragdoll.vorbereiten fehlgeschlagen: " .. tostring(fehler))
		end
	end

	local jetzt = os.clock()
	local npc: Npc = {
		model = model,
		humanoid = humanoid,
		wurzel = wurzel,
		gruppe = gruppe,
		name = name,
		farbe = farbe,
		tempo = tempo,
		zustand = "pause",
		ziel = startIndex,
		vorher = nil,
		zielSeit = jetzt,
		letztesMoveTo = 0,
		pauseBis = jetzt + zufall:NextNumber(0.5, 3),
		letztePos = wurzel.Position,
		stillSeit = jetzt,
		festCount = 0,
		schwimmtSeit = nil,
		naechsterCheck = jetzt + 2,
		naechsteRede = jetzt + zufall:NextNumber(6, 20),
		letzterRempler = 0,
		gehen = ladeAnimation(humanoid, ANIM_GEHEN, "Movement"),
		stehen = ladeAnimation(humanoid, ANIM_STEHEN, "Idle"),
		laeuftAnim = nil,
		blase = nil,
		verbindungen = {},
		weg = false,
		fehler = 0,
	}
	table.insert(npcs, npc)
	npcVonModel[model] = npc

	-- Anrempeln: an den großen Körperteilen horchen
	for _, teilName in { "HumanoidRootPart", "LowerTorso", "UpperTorso", "Head" } do
		local teil = model:FindFirstChild(teilName)
		if teil and teil:IsA("BasePart") then
			table.insert(
				npc.verbindungen,
				teil.Touched:Connect(function(anderes)
					beruehrt(npc, anderes)
				end)
			)
		end
	end
	-- Verschwindet die Figur, kommt nach einer Weile ein neuer Bewohner
	table.insert(
		npc.verbindungen,
		model.AncestryChanged:Connect(function()
			if not model:IsDescendantOf(Workspace) then
				entfernen(npc, true)
			end
		end)
	)
	table.insert(
		npc.verbindungen,
		humanoid.Died:Connect(function()
			task.delay(3, function()
				entfernen(npc, true)
			end)
		end)
	)
	return true
end

-- Baut einen neuen Bewohner. Geht beim Einrichten etwas schief, bleibt keine halbe Figur stehen.
local function erzeugeNpc(gruppe: Gruppe): boolean
	local basis = holeVorlage()
	if not basis or not ordner then
		return false
	end
	local model = basis:Clone()
	local ok, ergebnis = pcall(richteEin, model, gruppe)
	if ok and ergebnis then
		return true
	end
	local npc = npcVonModel[model]
	if npc then
		npc.weg = true
		for _, v in npc.verbindungen do
			v:Disconnect()
		end
		local i = table.find(npcs, npc)
		if i then
			table.remove(npcs, i)
		end
		npcVonModel[model] = nil
	end
	pcall(function()
		model:Destroy()
	end)
	if not ok then
		error(ergebnis, 0)
	end
	return false
end

-- Erzeugt einen Bewohner, bei Fehlern mit ein paar weiteren Versuchen (nach `warte` Sekunden)
local function erzeugeMitVersuchen(gruppe: Gruppe, warte: number)
	task.spawn(function()
		if warte > 0 then
			task.wait(warte)
		end
		for _ = 1, 3 do
			local ok, ergebnis = pcall(erzeugeNpc, gruppe)
			if ok and ergebnis then
				return
			end
			if not ok then
				warn("[Bewohner] Fehler beim Erzeugen: " .. tostring(ergebnis))
			end
			task.wait(5)
		end
		warn("[Bewohner] Ein Bewohner der Gruppe " .. gruppe.name .. " konnte nicht erzeugt werden")
	end)
end

entfernen = function(npc: Npc, neu: boolean)
	if npc.weg then
		return
	end
	npc.weg = true
	for _, v in npc.verbindungen do
		v:Disconnect()
	end
	table.clear(npc.verbindungen)
	local i = table.find(npcs, npc)
	if i then
		table.remove(npcs, i)
	end
	npcVonModel[npc.model] = nil
	npc.blase = nil
	pcall(function()
		npc.model:Destroy()
	end)
	if neu then
		erzeugeMitVersuchen(npc.gruppe, WIEDERKEHR_ZEIT)
	end
end

----------------------------------------------------------------------
-- Sprechblasen
----------------------------------------------------------------------

-- Zeigt über dem Kopf eine kleine Sprechblase. Der Client (Leben.luau) lässt sie aufploppen.
local function sage(npc: Npc, text: string, dauer: number?)
	if npc.blase then
		npc.blase:Destroy()
		npc.blase = nil
	end
	local kopf = npc.model:FindFirstChild("Head")
	if not (kopf and kopf:IsA("BasePart")) then
		return
	end
	local zeichen = utf8.len(text) or #text
	local breite = math.clamp(zeichen * 0.3 + 1.6, 4, 10)

	local gui = Instance.new("BillboardGui")
	gui.Name = "Sprechblase"
	gui.Adornee = kopf
	gui.Size = UDim2.new(breite, 0, 1.8, 0)
	gui.StudsOffset = Vector3.new(0, 3.4, 0)
	gui.MaxDistance = 80
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local rand = npc.farbe:Lerp(Color3.new(0, 0, 0), 0.3)

	-- Spitze unten (gedrehtes Quadrat hinter der Blase)
	local spitze = Instance.new("Frame")
	spitze.Name = "Spitze"
	spitze.AnchorPoint = Vector2.new(0.5, 0.5)
	spitze.Position = UDim2.new(0.5, 0, 0.74, 0)
	spitze.Size = UDim2.new(0, 16, 0, 16)
	spitze.Rotation = 45
	spitze.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	spitze.BorderSizePixel = 0
	spitze.ZIndex = 1
	local spitzeRand = Instance.new("UIStroke")
	spitzeRand.Color = rand
	spitzeRand.Thickness = 2.5
	spitzeRand.Parent = spitze
	spitze.Parent = gui

	local blase = Instance.new("Frame")
	blase.Name = "Blase"
	blase.Size = UDim2.new(1, 0, 0.74, 0)
	blase.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	blase.BorderSizePixel = 0
	blase.ZIndex = 2
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0.5, 0)
	ecke.Parent = blase
	local blasenRand = Instance.new("UIStroke")
	blasenRand.Color = rand
	blasenRand.Thickness = 2.5
	blasenRand.Parent = blase
	blase.Parent = gui

	local schrift = Instance.new("TextLabel")
	schrift.Name = "Text"
	schrift.AnchorPoint = Vector2.new(0.5, 0.5)
	schrift.Position = UDim2.new(0.5, 0, 0.5, 0)
	schrift.Size = UDim2.new(1, -14, 1, -8)
	schrift.BackgroundTransparency = 1
	schrift.Text = text
	schrift.TextScaled = true
	schrift.Font = Enum.Font.FredokaOne
	schrift.TextColor3 = Color3.fromRGB(72, 64, 98)
	schrift.ZIndex = 3
	local groesse = Instance.new("UITextSizeConstraint")
	groesse.MaxTextSize = 30
	groesse.Parent = schrift
	schrift.Parent = blase

	gui.Parent = kopf
	CollectionService:AddTag(gui, "Sprechblase")
	npc.blase = gui

	task.delay(dauer or 3.8, function()
		if npc.blase == gui then
			npc.blase = nil
		end
		gui:Destroy()
	end)
end

----------------------------------------------------------------------
-- Anrempeln
----------------------------------------------------------------------

local function animationenAus(npc: Npc)
	npc.laeuftAnim = nil
	pcall(function()
		if npc.gehen then
			npc.gehen:Stop(0.2)
		end
		if npc.stehen then
			npc.stehen:Stop(0.2)
		end
	end)
end

-- Ein Teil berührt den Bewohner. Kommt es schnell auf ihn zu (Spieler, später Fahrzeuge,
-- herumfliegende Dinge), plumpst er um. Andere Bewohner und feste Teile zählen nicht.
beruehrt = function(npc: Npc, anderes: BasePart)
	if npc.weg or npc.zustand == "liegt" or anderes.Anchored then
		return
	end
	local jetzt = os.clock()
	if jetzt - npc.letzterRempler < 0.15 then
		return
	end
	if anderes:IsDescendantOf(npc.model) then
		return
	end
	local fremd = anderes:FindFirstAncestorOfClass("Model")
	if fremd and npcVonModel[fremd] then
		return
	end
	npc.letzterRempler = jetzt

	local wurzel = npc.wurzel
	local relativ = anderes.AssemblyLinearVelocity - wurzel.AssemblyLinearVelocity
	local richtung = flach(wurzel.Position - anderes.Position)
	if richtung.Magnitude < 0.01 then
		richtung = flach(relativ)
	end
	if richtung.Magnitude < 0.01 then
		return
	end
	-- Nur die Geschwindigkeit, mit der das andere Teil auf den Bewohner zukommt. Läuft der
	-- Bewohner selbst in jemanden hinein, zählt das nicht (er weicht ja nur nicht aus).
	local r = richtung.Unit
	local eigen = wurzel.AssemblyLinearVelocity:Dot(r)
	local naehern = anderes.AssemblyLinearVelocity:Dot(r) - math.max(0, eigen)
	if naehern < RAMPE_SCHWELLE then
		return
	end
	if not (RagdollModul and type(RagdollModul.umfallen) == "function") then
		return
	end
	local stoss = flach(relativ) * 0.55 + Vector3.new(0, 14, 0)
	local ok, geklappt = pcall(RagdollModul.umfallen, npc.model, UMFALL_DAUER, stoss)
	if ok and geklappt then
		npc.zustand = "liegt"
		animationenAus(npc)
	end
end

-- Von außen anstoßen (z. B. eine Zeitung der Zeitungsrunde): Der Bewohner plumpst um.
-- Nur Bewohner, nie Spieler. true = er liegt jetzt.
function Bewohner.anstossen(model: Model, stoss: Vector3): boolean
	local npc = npcVonModel[model]
	if not npc or npc.weg or npc.zustand == "liegt" or typeof(stoss) ~= "Vector3" then
		return false
	end
	if not (RagdollModul and type(RagdollModul.umfallen) == "function") then
		return false
	end
	local ok, geklappt = pcall(RagdollModul.umfallen, npc.model, UMFALL_DAUER, stoss)
	if ok and geklappt then
		npc.zustand = "liegt"
		animationenAus(npc)
		return true
	end
	return false
end

----------------------------------------------------------------------
-- Verhalten (ein Steuer-Schritt pro Bewohner)
----------------------------------------------------------------------

-- Gehen- oder Stehen-Animation, je nachdem ob sich der Bewohner gerade bewegt
local function animation(npc: Npc, gehend: boolean)
	if npc.laeuftAnim == gehend then
		return
	end
	npc.laeuftAnim = gehend
	pcall(function()
		if gehend then
			if npc.stehen then
				npc.stehen:Stop(0.3)
			end
			if npc.gehen then
				-- Die Gehen-Animation passt zu etwa 5,8 Studs/s (bei Körpergröße 0,9)
				npc.gehen:Play(0.25, 1, math.clamp(npc.tempo / 5.8, 0.6, 2))
			end
		else
			if npc.gehen then
				npc.gehen:Stop(0.3)
			end
			if npc.stehen then
				npc.stehen:Play(0.3)
			end
		end
	end)
end

local function bewegeZu(npc: Npc, jetzt: number)
	local ziel = npc.ziel and npc.gruppe.punkte[npc.ziel]
	if ziel then
		npc.humanoid:MoveTo(ziel)
	end
	npc.letztesMoveTo = jetzt
end

local function starteLaufen(npc: Npc, jetzt: number)
	local neu = naechstesZiel(npc)
	npc.vorher = npc.ziel
	npc.ziel = neu
	npc.zielSeit = jetzt
	npc.zustand = "laufen"
	npc.letztePos = npc.wurzel.Position
	npc.stillSeit = jetzt
	bewegeZu(npc, jetzt)
end

-- Verlorene Bewohner (ins Wasser gefallen, weggeschubst, festgeklemmt) zurück auf einen Wegpunkt
local function zuruecksetzen(npc: Npc, jetzt: number)
	local g = npc.gruppe
	local i = startPunkt(g)
	local p = g.punkte[i]
	local hoehe = npc.humanoid.HipHeight + npc.wurzel.Size.Y / 2 + 0.2
	pcall(function()
		npc.model:PivotTo(CFrame.new(p + Vector3.new(0, hoehe - 0.5, 0)))
		npc.wurzel.AssemblyLinearVelocity = Vector3.zero
	end)
	npc.humanoid:Move(Vector3.zero)
	npc.ziel = i
	npc.vorher = nil
	npc.zustand = "pause"
	npc.pauseBis = jetzt + 1
	npc.festCount = 0
	npc.schwimmtSeit = nil
	npc.letztePos = npc.wurzel.Position
	npc.stillSeit = jetzt
end

local function istVerloren(npc: Npc, jetzt: number, pos: Vector3): boolean
	local g = npc.gruppe
	if npc.humanoid:GetState() == Enum.HumanoidStateType.Swimming then
		npc.schwimmtSeit = npc.schwimmtSeit or jetzt
	else
		npc.schwimmtSeit = nil
	end
	if pos.Y < g.minY - 25 then
		return true
	end
	if npc.schwimmtSeit and jetzt - npc.schwimmtSeit > 5 then
		return true
	end
	local zp = npc.ziel and g.punkte[npc.ziel]
	if zp and flach(zp - pos).Magnitude <= VERLOREN_ABSTAND then
		return false
	end
	local _, abstand = naechsterPunkt(g, pos)
	return abstand > VERLOREN_ABSTAND
end

-- Am Ziel angekommen: weiterlaufen oder kurz verschnaufen (und vielleicht jemanden grüßen)
local function angekommen(npc: Npc, jetzt: number, pos: Vector3)
	npc.festCount = 0
	if zufall:NextNumber() < 0.35 then
		npc.zustand = "pause"
		npc.pauseBis = jetzt + zufall:NextNumber(1.5, 5)
		npc.humanoid:Move(Vector3.zero)
		local abstand, spielerTeil = naechsterSpieler(pos)
		if spielerTeil and abstand < 16 then
			-- zum Spieler drehen und grüßen
			pcall(function()
				local blick = Vector3.new(spielerTeil.Position.X, pos.Y, spielerTeil.Position.Z)
				if flach(blick - pos).Magnitude > 0.5 then
					npc.wurzel.CFrame = CFrame.lookAt(pos, blick)
				end
			end)
			if zufall:NextNumber() < 0.6 then
				sage(npc, waehle(GRUESSE))
				npc.naechsteRede = jetzt + zufall:NextNumber(12, 24)
			end
		end
	else
		starteLaufen(npc, jetzt)
	end
end

local function schritt(npc: Npc, jetzt: number)
	local humanoid, wurzel = npc.humanoid, npc.wurzel
	if not wurzel.Parent or not humanoid.Parent or not npc.model.Parent then
		entfernen(npc, true)
		return
	end

	-- 1. Am Boden liegen und wieder aufstehen
	if liegt(npc) then
		if npc.zustand ~= "liegt" then
			npc.zustand = "liegt"
			animationenAus(npc)
		end
		return
	end
	if npc.zustand == "liegt" then
		npc.zustand = "aufstehen"
		npc.pauseBis = jetzt + 1.2
		if zufall:NextNumber() < 0.75 and naechsterSpieler(wurzel.Position) < 60 then
			sage(npc, waehle(NACH_STURZ), 2.6)
		end
		return
	end
	if npc.zustand == "aufstehen" then
		if jetzt < npc.pauseBis then
			return
		end
		npc.zustand = "pause"
		npc.pauseBis = jetzt + 0.4
		npc.naechsterCheck = 0 -- gleich prüfen, ob er weit weggeflogen ist
	end

	local pos = wurzel.Position

	-- 2. Verloren? (einmal pro Sekunde prüfen)
	if jetzt >= npc.naechsterCheck then
		npc.naechsterCheck = jetzt + 1
		if istVerloren(npc, jetzt, pos) then
			zuruecksetzen(npc, jetzt)
			return
		end
	end

	-- 3. Animation passend zur Bewegung
	animation(npc, flach(wurzel.AssemblyLinearVelocity).Magnitude > 1.2)

	-- 4. Laufen oder Pause
	if npc.zustand == "pause" then
		if jetzt >= npc.pauseBis then
			starteLaufen(npc, jetzt)
		end
	elseif npc.zustand == "laufen" then
		local ziel = npc.ziel and npc.gruppe.punkte[npc.ziel]
		if not ziel then
			starteLaufen(npc, jetzt)
			return
		end
		if flach(ziel - pos).Magnitude < 2.5 then
			angekommen(npc, jetzt, pos)
		else
			-- Roblox bricht MoveTo nach 8 s ab, deshalb regelmäßig erneuern
			if jetzt - npc.letztesMoveTo > 3 then
				bewegeZu(npc, jetzt)
			end
			-- Festgeklemmt? Erst hüpfen, dann umkehren, zuletzt zurücksetzen
			if (pos - npc.letztePos).Magnitude > 1.5 then
				npc.letztePos = pos
				npc.stillSeit = jetzt
			elseif jetzt - npc.stillSeit > 1.6 then
				npc.festCount += 1
				npc.stillSeit = jetzt
				if npc.festCount == 1 then
					humanoid.Jump = true
				elseif npc.festCount <= 3 then
					local zurueck = npc.vorher
					npc.vorher = npc.ziel
					npc.ziel = zurueck or naechstesZiel(npc)
					bewegeZu(npc, jetzt)
				else
					zuruecksetzen(npc, jetzt)
					return
				end
			end
		end
	end

	-- 5. Ab und zu plaudern (nur wenn jemand in der Nähe ist, der es sieht)
	if jetzt >= npc.naechsteRede then
		npc.naechsteRede = jetzt + zufall:NextNumber(14, 32)
		if naechsterSpieler(pos) < 45 then
			sage(npc, waehle(SAETZE))
		end
	end
end

-- Eine Schleife für alle Bewohner
local function starteSchleife()
	if schleifeLaeuft then
		return
	end
	schleifeLaeuft = true
	task.spawn(function()
		while true do
			task.wait(TAKT)
			local jetzt = os.clock()
			for i = #npcs, 1, -1 do
				local npc = npcs[i]
				if npc and not npc.weg then
					local ok, fehler = pcall(schritt, npc, jetzt)
					if not ok then
						npc.fehler += 1
						if npc.fehler == 1 then
							warn("[Bewohner] " .. npc.name .. ": " .. tostring(fehler))
						end
						if npc.fehler > 25 then
							entfernen(npc, true)
						end
					end
				end
			end
		end
	end)
end

----------------------------------------------------------------------
-- Gruppen und Start
----------------------------------------------------------------------

-- Wegpunkte prüfen, Netz bauen, Bewohner nach und nach erscheinen lassen.
-- Gibt zurück, wie viele Bewohner diese Gruppe bekommt.
local function gruppeStarten(punkte: { any }, anzahl: number, name: string, rundweg: boolean?): number
	local sauber: { Vector3 } = {}
	for _, p in punkte do
		if typeof(p) == "Vector3" and p.X == p.X and p.Y == p.Y and p.Z == p.Z then
			table.insert(sauber, p)
		end
	end
	if #sauber < 2 then
		warn("[Bewohner] Gruppe " .. name .. ": zu wenige Wegpunkte (" .. #sauber .. "), keine Bewohner")
		return 0
	end
	local frei = math.max(0, MAX_BEWOHNER - reserviert)
	local n = math.clamp(math.floor(anzahl), 0, frei)
	if n < math.floor(anzahl) then
		warn(
			"[Bewohner] Gruppe "
				.. name
				.. ": nur "
				.. n
				.. " statt "
				.. math.floor(anzahl)
				.. " Bewohner (höchstens "
				.. MAX_BEWOHNER
				.. " insgesamt)"
		)
	end
	if n <= 0 then
		return 0
	end
	reserviert += n

	local minY = math.huge
	for _, p in sauber do
		minY = math.min(minY, p.Y)
	end
	local g: Gruppe =
		{ name = name, punkte = sauber, nachbarn = {}, start = {}, anzahl = n, minY = minY, nr = #gruppen + 1 }
	table.insert(gruppen, g)

	task.spawn(function()
		local ok, netz = pcall(function()
			return if rundweg then rundwegNetz(#sauber) else baueNetz(sauber)
		end)
		if ok then
			g.nachbarn = netz
			g.start = startPunkte(netz, #sauber)
		else
			warn("[Bewohner] Wegnetz für " .. name .. " fehlgeschlagen: " .. tostring(netz))
		end
		for _ = 1, n do
			erzeugeMitVersuchen(g, 0)
			task.wait(0.4)
		end
	end)
	starteSchleife()
	return n
end

-- Weitere Bewohner auf eigenen Wegpunkten, z. B. in Wackelhausen.
-- Sie verhalten sich wie die Stadtbewohner und bleiben in der Nähe ihrer Wegpunkte.
-- Gibt die Zahl der Bewohner zurück, die diese Gruppe bekommt (begrenzt auf MAX_BEWOHNER insgesamt).
function Bewohner.weitereGruppe(wegpunkte: { Vector3 }, anzahl: number, gruppenName: string?, rundweg: boolean?): number
	if type(wegpunkte) ~= "table" then
		warn("[Bewohner] weitereGruppe: wegpunkte muss eine Liste von Vector3 sein")
		return 0
	end
	local n = if type(anzahl) == "number" and anzahl == anzahl then anzahl else 4
	local name = if type(gruppenName) == "string" and gruppenName ~= ""
		then gruppenName
		else "Gruppe" .. (#gruppen + #wartendeGruppen + 1)
	if not gestartet then
		-- init kommt noch: merken und dann starten (die Stadt hat Vorrang)
		local schonGeplant = STADT_ANZAHL
		for _, w in wartendeGruppen do
			schonGeplant += math.max(0, math.floor(w.anzahl))
		end
		table.insert(wartendeGruppen, { punkte = wegpunkte, anzahl = n, name = name, rundweg = rundweg == true })
		return math.clamp(math.floor(n), 0, math.max(0, MAX_BEWOHNER - schonGeplant)) -- Schätzung
	end
	local ok, ergebnis = pcall(gruppeStarten, wegpunkte, n, name, rundweg == true)
	if not ok then
		warn("[Bewohner] weitereGruppe " .. name .. " fehlgeschlagen: " .. tostring(ergebnis))
		return 0
	end
	return ergebnis
end

function Bewohner.init(welt, Glibb, Ragdoll)
	if gestartet then
		warn("[Bewohner] init wurde doppelt aufgerufen")
		return
	end
	gestartet = true
	GlibbModul = Glibb
	RagdollModul = Ragdoll
	if type(Glibb) ~= "table" or type(Glibb.verwandle) ~= "function" then
		warn("[Bewohner] Glibb.verwandle fehlt: Bewohner bleiben einfache Figuren")
	end
	if type(Ragdoll) ~= "table" or type(Ragdoll.umfallen) ~= "function" then
		warn("[Bewohner] Ragdoll fehlt: Bewohner können nicht umplumpsen")
	end

	-- Ordner Welt.Bewohner
	local weltOrdner: Instance = Workspace
	if type(welt) == "table" and typeof(welt.Ordner) == "Instance" then
		weltOrdner = welt.Ordner
	else
		weltOrdner = Workspace:FindFirstChild("Welt") or Workspace
	end
	local f = weltOrdner:FindFirstChild("Bewohner")
	if not f then
		f = Instance.new("Folder")
		f.Name = "Bewohner"
		f.Parent = weltOrdner
	end
	ordner = f

	local punkte = if type(welt) == "table" then welt.Wegpunkte else nil
	if type(punkte) == "table" and #punkte >= 2 then
		-- welt.Wegpunkte ist ein Rundweg: der Reihe nach laufen (vorwärts oder rückwärts)
		local anzahl = if type(welt.BewohnerAnzahl) == "number" then welt.BewohnerAnzahl else STADT_ANZAHL
		local gruppe = if type(welt.BewohnerGruppe) == "string" then welt.BewohnerGruppe else "Stadt"
		gruppeStarten(punkte, anzahl, gruppe, true)
	else
		warn("[Bewohner] welt.Wegpunkte fehlt oder ist leer: keine Stadtbewohner")
	end

	for _, w in wartendeGruppen do
		local ok, fehler = pcall(gruppeStarten, w.punkte, w.anzahl, w.name, w.rundweg)
		if not ok then
			warn("[Bewohner] Gruppe " .. w.name .. " fehlgeschlagen: " .. tostring(fehler))
		end
	end
	table.clear(wartendeGruppen)
end

return Bewohner
