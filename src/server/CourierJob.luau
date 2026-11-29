-- Job: Bauch-Kurier
--
-- 1. An der Post den Job annehmen. Der Glibb verschluckt ein Paket, es ist im Bauch zu sehen.
-- 2. Zum Briefkasten mit der angezeigten Hausnummer laufen (Stadt oder Festland).
-- 3. Wer unterwegs umplumpst, verliert das Paket. Es fliegt heraus und muss aufgehoben werden.
--    Mit der Fähigkeit "Gummi-Körper" bleibt es manchmal im Bauch.
-- 4. Am richtigen Briefkasten abliefern und Perlen kassieren. Weite Wege geben mehr Perlen und
--    mehr Zeit für den Tempo-Bonus.
--
-- Spieler-Attribute: JobHinweis (Text), JobZiel (HausNr), JobZielPos (Vector3 des Briefkastens).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Faehigkeiten = require(script.Parent.Faehigkeiten)
local PlayerData = require(script.Parent.PlayerData)

local CourierJob = {}

type Job = {
	ziel: BasePart,
	paket: Part?,
	start: number,
	verloren: boolean,
	entfernung: number, -- Luftlinie Postschalter -> Ziel (Studs)
	lohn: number,
	bonusZeit: number,
}

local jobs: { [Player]: Job } = {}
local letztesZiel: { [Player]: BasePart } = {}
local geliefert: { [Player]: number } = {} -- Lieferungen in dieser Sitzung
local kaesten: { BasePart } = {} -- alle bekannten Briefkästen (Stadt und Festland)
local bekannt: { [BasePart]: boolean } = {}
local welt
local remotes

-- Tags für den Client (Hud.luau): Briefkästen schnell finden, fremde Paket-Prompts ausblenden
local TAG_KASTEN = "Briefkasten"
local TAG_PAKET_PROMPT = "PaketPrompt"

local MIN_LIEFERZEIT = 4 -- Sekunden, schützt vor Teleport-Tricks
-- Lage des Pakets im Bauch (an LowerTorso): tief und vorne, ohne aus der Gelee-Hülle zu ragen
local PAKET_VERSATZ = CFrame.new(0, -0.2, -0.3) * CFrame.Angles(0.1, 0.3, 0.1)
-- Solange ein Paket im Bauch steckt, werden Bauch- und Brust-Hülle so durchsichtig, damit man es sieht
local BAUCH_FENSTER = 0.45
-- Schnellstes ehrliches Lauftempo in Studs/s: Grundtempo, alle Tempo-Stufen, Turbo und Booster, dazu
-- 20 % Luft (etwa 45). Schneller kann niemand liefern; wer es doch tut, hat seine Figur versetzt.
-- Wichtig: Kommen später fahrbare Fahrzeuge dazu, muss dieser Wert mit nach oben (z. B. auf deren Höchsttempo).
local function hoechstesTempo(): number
	local tempo = Config.Basis.Tempo
	for _, f in Config.Faehigkeiten do
		if f.id == "Tempo" then
			tempo += f.maxStufe * f.proStufe
		end
	end
	local robux = (Config :: any).Robux
	if type(robux) == "table" then
		tempo += (tonumber(robux.TurboBonus) or 0) + (tonumber(robux.BoosterBonus) or 0)
	end
	return tempo * 1.2
end
local MAX_TEMPO = hoechstesTempo()
local MAX_ABSTAND = 14 -- Studs zum Briefkasten beim Abliefern
local STADT_LIEFERUNGEN = 3 -- die ersten Lieferungen einer Sitzung gehen in die Stadt

-- Ortsnamen nach Hausnummer (Stadt 1-99 hat keinen Zusatz)
local ORTE = {
	{ von = 101, bis = 199, name = "Wackelhausen", wohin = "nach Wackelhausen" },
	{ von = 201, bis = 299, name = "Baumhausdorf", wohin = "ins Baumhausdorf" },
	{ von = 301, bis = 399, name = "Beerenhof", wohin = "zum Beerenhof" },
	{ von = 401, bis = 499, name = "Wabbel-Werke", wohin = "zu den Wabbel-Werken" },
	{ von = 501, bis = 599, name = "Perlenbucht", wohin = "in die Perlenbucht" },
	-- Nur die Muschelinsel hat einen Briefkasten (601). Kommen Briefkästen auf der Palmen- oder
	-- Schatzinsel dazu, bekommen sie später eigene Nummernbereiche.
	{ von = 601, bis = 699, name = "Muschelinsel", wohin = "zur Muschelinsel" },
}

local function meldung(player: Player, text: string)
	if remotes and remotes.Meldung then
		remotes.Meldung:FireClient(player, text)
	end
end

local function hinweis(player: Player, text: string?)
	player:SetAttribute("JobHinweis", text)
end

local function nummer(kasten: BasePart): number
	local nr = kasten:GetAttribute("HausNr")
	return if type(nr) == "number" then nr else 0
end

local function zielNr(job: Job): number
	return nummer(job.ziel)
end

local function ortVon(nr: number): string?
	for _, ort in ORTE do
		if nr >= ort.von and nr <= ort.bis then
			return ort.name
		end
	end
	if nr >= 100 then
		return "Festland"
	end
	return nil
end

-- "nach Wackelhausen", "zur Muschelinsel" ... (nil in der Stadt)
local function wohinVon(nr: number): string?
	for _, ort in ORTE do
		if nr >= ort.von and nr <= ort.bis then
			return ort.wohin
		end
	end
	if nr >= 100 then
		return "aufs Festland"
	end
	return nil
end

local function adresse(nr: number): string
	local ort = ortVon(nr)
	if ort then
		return string.format("Haus Nr. %d (%s)", nr, ort)
	end
	return string.format("Haus Nr. %d", nr)
end

-- Bauch- und Brust-Hülle der Glibb-Figur durchsichtiger machen (offen = true) oder zurückstellen.
-- Die ursprüngliche Durchsichtigkeit merkt sich das Teil im Attribut BasisTransparenz.
local function bauchFenster(character: Model?, offen: boolean)
	local koerper = character and character:FindFirstChild("GlibbKoerper")
	if not koerper then
		return
	end
	for _, name in { "Bauch", "Brust" } do
		local teil = koerper:FindFirstChild(name)
		if teil and teil:IsA("BasePart") then
			local basis = teil:GetAttribute("BasisTransparenz")
			if typeof(basis) ~= "number" then
				basis = teil.Transparency
				teil:SetAttribute("BasisTransparenz", basis)
			end
			teil.Transparency = if offen then math.max(basis :: number, BAUCH_FENSTER) else basis :: number
		end
	end
end

local function beenden(player: Player)
	local job = jobs[player]
	if job and job.paket then
		local character = job.paket.Parent
		if character and character:IsA("Model") then
			bauchFenster(character, false)
		end
		job.paket:Destroy()
	end
	jobs[player] = nil
	hinweis(player, nil)
	player:SetAttribute("JobZiel", nil)
	player:SetAttribute("JobZielPos", nil)
end

-- Abschnitt: Paket ------------------------------------------------------------------------------

local function neuesPaket(): Part
	local p = Instance.new("Part")
	p.Name = "KurierPaket"
	p.Size = Vector3.new(1.4, 1.1, 1.4)
	p.Color = Config.Farben.Paket
	p.Material = Enum.Material.Cardboard
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

-- Paket in den Bauch des Glibbs stecken
local function verschlucken(player: Player, job: Job)
	local character = player.Character
	local bauch = character and character:FindFirstChild("LowerTorso")
	if not bauch or not bauch:IsA("BasePart") then
		return
	end

	local p = job.paket or neuesPaket()
	job.paket = p
	for _, kind in p:GetChildren() do
		if kind:IsA("Weld") or kind:IsA("ProximityPrompt") then
			kind:Destroy()
		end
	end

	local versatz = PAKET_VERSATZ
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CFrame = bauch.CFrame * versatz

	local weld = Instance.new("Weld")
	weld.Part0 = bauch
	weld.Part1 = p
	weld.C0 = versatz
	weld.Parent = p
	p.Parent = character
	bauchFenster(character, true)

	job.verloren = false
	hinweis(player, "Bring das Paket zu " .. adresse(zielNr(job)))
end

-- Paket fliegt beim Umplumpsen aus dem Bauch
local function verlieren(player: Player, job: Job)
	local p = job.paket
	if not p or job.verloren then
		return
	end

	-- Gummi-Körper: Manchmal bleibt das Paket drin
	local chance = Faehigkeiten.halteChance(player)
	if chance > 0 and math.random() < chance then
		meldung(player, "Gummi-Bauch hält das Paket!")
		return
	end

	job.verloren = true
	bauchFenster(player.Character, false)
	for _, kind in p:GetChildren() do
		if kind:IsA("Weld") then
			kind:Destroy()
		end
	end
	p.Parent = welt.Ordner
	p.Massless = false
	p.CanCollide = true
	p.CanQuery = true
	p.AssemblyLinearVelocity = Vector3.new(math.random(-18, 18), 38, math.random(-18, 18))
	p.AssemblyAngularVelocity = Vector3.new(math.random(-6, 6), math.random(-6, 6), math.random(-6, 6))

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Paket aufheben"
	prompt.ObjectText = "Haus Nr. " .. zielNr(job)
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	-- Nur der Besitzer soll den Prompt sehen: Hud.luau blendet Prompts mit fremdem Besitzer aus
	prompt:SetAttribute("Besitzer", player.UserId)
	CollectionService:AddTag(prompt, TAG_PAKET_PROMPT)
	prompt.Parent = p
	prompt.Triggered:Connect(function(wer)
		if wer == player and jobs[player] == job and job.verloren then
			verschlucken(player, job)
			meldung(player, "Schlupp! Paket wieder im Bauch.")
		end
	end)

	hinweis(player, "Paket verloren! Heb es wieder auf oder hol dir an der Post ein neues.")
	meldung(player, "Plopp! Das Paket ist rausgeflutscht.")
end

-- Abschnitt: Briefkästen und Zielwahl -----------------------------------------------------------

local abliefern -- wird weiter unten festgelegt

-- Ein gültiger Briefkasten: BasePart mit Zahl-Attribut HausNr, im Spiel, noch nicht bekannt,
-- und keine Hausnummer doppelt
local function eintragen(kasten: any): boolean
	if typeof(kasten) ~= "Instance" or not kasten:IsA("BasePart") or bekannt[kasten] then
		return false
	end
	local nr = kasten:GetAttribute("HausNr")
	if type(nr) ~= "number" or nr ~= nr or nr < 1 then
		return false
	end
	for _, k in kaesten do
		if nummer(k) == nr then
			warn("[CourierJob] Hausnummer " .. nr .. " gibt es doppelt, Briefkasten wird ignoriert.")
			return false
		end
	end
	bekannt[kasten] = true
	table.insert(kaesten, kasten)
	CollectionService:AddTag(kasten, TAG_KASTEN) -- damit der Client ihn ohne lange Suche findet

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "AbliefernPrompt"
	prompt.ActionText = "Paket abliefern"
	prompt.ObjectText = "Haus Nr. " .. tostring(nr)
	prompt.HoldDuration = 0.2
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = kasten
	prompt.Triggered:Connect(function(player)
		abliefern(player, kasten)
	end)
	return true
end

-- Nur Briefkästen, die noch im Spiel sind
local function verfuegbar(kasten: BasePart): boolean
	return kasten.Parent ~= nil and kasten:IsDescendantOf(workspace)
end

local function zufall(liste: { BasePart }): BasePart?
	if #liste == 0 then
		return nil
	end
	return liste[math.random(1, #liste)]
end

-- Ziel wählen: nie zweimal dasselbe hintereinander; die ersten Lieferungen in die Stadt,
-- danach halb Stadt, halb Festland (wenn es Festland-Briefkästen gibt)
local function waehleZiel(player: Player): BasePart?
	local stadt, festland = {}, {}
	local letztes = letztesZiel[player]
	for _, kasten in kaesten do
		if kasten ~= letztes and verfuegbar(kasten) then
			if nummer(kasten) >= 100 then
				table.insert(festland, kasten)
			else
				table.insert(stadt, kasten)
			end
		end
	end

	local zielFestland = (geliefert[player] or 0) >= STADT_LIEFERUNGEN and math.random() < 0.5
	local ziel
	if zielFestland then
		ziel = zufall(festland) or zufall(stadt)
	else
		ziel = zufall(stadt) or zufall(festland)
	end
	if not ziel and letztes and verfuegbar(letztes) then
		ziel = letztes -- es gibt nur einen einzigen Briefkasten
	end
	return ziel
end

-- Neue Briefkästen anmelden (z. B. vom Festland). Ungültige oder doppelte werden ignoriert.
function CourierJob.briefkaestenHinzufuegen(liste: { BasePart })
	if type(liste) ~= "table" then
		return
	end
	local neu = 0
	for _, kasten in liste do
		if eintragen(kasten) then
			neu += 1
		end
	end
	if neu > 0 then
		print(string.format("[CourierJob] %d Briefkästen dazu, jetzt %d Ziele", neu, #kaesten))
	end
end

-- Abschnitt: Starten und Abliefern --------------------------------------------------------------

local function starten(player: Player)
	local alt = jobs[player]
	local ersetzt = false
	if alt then
		if not alt.verloren then
			meldung(player, "Du hast schon ein Paket im Bauch!")
			return
		end
		-- Das alte Paket ist herausgeflutscht: wegräumen (Paket, Prompt, Attribute) und ein neues geben
		beenden(player)
		ersetzt = true
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local ziel = waehleZiel(player)
	if not ziel then
		meldung(player, "Gerade gibt es keine Pakete. Schau gleich nochmal vorbei!")
		return
	end
	letztesZiel[player] = ziel

	local entfernung = (ziel.Position - welt.Postschalter.Position).Magnitude
	local k = Config.Kurier
	local job: Job = {
		ziel = ziel,
		paket = nil,
		start = os.clock(),
		verloren = false,
		entfernung = entfernung,
		lohn = k.Lohn + math.floor((k.ProStud or 0) * entfernung + 0.5),
		bonusZeit = k.BonusZeit + (k.SekundenProStud or 0) * entfernung,
	}
	jobs[player] = job
	player:SetAttribute("JobZiel", nummer(ziel))
	player:SetAttribute("JobZielPos", ziel.Position)
	verschlucken(player, job)

	if job.paket == nil or job.paket.Parent ~= character then
		-- Figur hatte keinen Bauch (sollte nicht vorkommen): Job gleich wieder beenden
		beenden(player)
		return
	end

	local wohin = wohinVon(nummer(ziel))
	if ersetzt then
		meldung(player, "Dein altes Paket ist weg, hier ist ein neues!")
	elseif wohin then
		meldung(
			player,
			string.format("Paket verschluckt! Weite Reise %s (%d Perlen). Nicht umfallen!", wohin, job.lohn)
		)
	else
		meldung(player, "Paket verschluckt! Nicht umfallen, sonst flutscht es raus.")
	end
end

abliefern = function(player: Player, kasten: BasePart)
	local job = jobs[player]
	if not job then
		meldung(player, "Du hast gerade kein Paket. Hol dir einen Job an der Post!")
		return
	end
	if kasten ~= job.ziel then
		meldung(player, string.format("Falsche Adresse! Gesucht ist %s.", adresse(zielNr(job))))
		return
	end
	if job.verloren then
		meldung(player, "Dein Paket liegt noch irgendwo herum. Heb es zuerst auf!")
		return
	end

	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	if not wurzel or not wurzel:IsA("BasePart") or (wurzel.Position - kasten.Position).Magnitude > MAX_ABSTAND then
		return
	end

	local dauer = os.clock() - job.start
	if dauer < math.max(MIN_LIEFERZEIT, job.entfernung / MAX_TEMPO) then
		return
	end

	local lohn = job.lohn
	local bonus = if dauer <= job.bonusZeit then Config.Kurier.Bonus else 0
	PlayerData.addPerlen(player, lohn + bonus)
	beenden(player)
	geliefert[player] = (geliefert[player] or 0) + 1

	if bonus > 0 then
		meldung(
			player,
			string.format(
				"Geliefert in %d s! +%d Perlen (davon %d Tempo-Bonus)",
				math.floor(dauer),
				lohn + bonus,
				bonus
			)
		)
	else
		meldung(player, string.format("Geliefert! +%d Perlen", lohn))
	end
end

local function beiFigur(player: Player, character: Model)
	-- Neue Figur (z. B. nach Tod): laufender Job ist weg
	if jobs[player] then
		beenden(player)
		meldung(player, "Dein Kurier-Job wurde abgebrochen.")
	end

	character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
		local job = jobs[player]
		if job and character:GetAttribute("Ragdoll") == true and player.Character == character then
			verlieren(player, job)
		end
	end)
end

-- Abschnitt: Start ------------------------------------------------------------------------------

function CourierJob.init(w, r, Glibb)
	welt = w
	remotes = r

	-- Job annehmen an der Post
	local start = Instance.new("ProximityPrompt")
	start.Name = "JobPrompt"
	start.ActionText = "Job annehmen"
	start.ObjectText = "Bauch-Kurier"
	start.HoldDuration = 0.3
	start.MaxActivationDistance = 10
	start.RequiresLineOfSight = false
	start.Parent = welt.Postschalter
	start.Triggered:Connect(starten)

	-- Abliefern an jedem Briefkasten der Stadt (Festland kommt über briefkaestenHinzufuegen)
	CourierJob.briefkaestenHinzufuegen(welt.Briefkaesten or {})

	Glibb.beimSpawnen(beiFigur)
	Players.PlayerRemoving:Connect(function(player)
		beenden(player)
		letztesZiel[player] = nil
		geliefert[player] = nil
	end)

	-- Pakete, die ins Meer gefallen oder aus der Welt verschwunden sind
	task.spawn(function()
		while true do
			task.wait(1)
			for player, job in jobs do
				local p = job.paket
				if job.verloren and p and (p.Parent == nil or p.Position.Y < -2) then
					beenden(player)
					meldung(player, "Blubb, das Paket ist im Meer versunken. Hol dir ein neues an der Post.")
				elseif not verfuegbar(job.ziel) then
					beenden(player)
					meldung(player, "Den Briefkasten gibt es nicht mehr. Hol dir ein neues Paket an der Post.")
				end
			end
		end
	end)
end

return CourierJob
