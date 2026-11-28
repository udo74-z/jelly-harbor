-- Job: Bauch-Kurier
--
-- 1. An der Post den Job annehmen. Der Glibb verschluckt ein Paket, es ist im Bauch zu sehen.
-- 2. Zum Briefkasten mit der angezeigten Hausnummer laufen.
-- 3. Wer unterwegs umplumpst, verliert das Paket. Es fliegt heraus und muss aufgehoben werden.
-- 4. Am richtigen Briefkasten abliefern und Perlen kassieren. Schnelle Lieferung gibt Bonus.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local PlayerData = require(script.Parent.PlayerData)

local CourierJob = {}

type Job = {
	ziel: Part,
	paket: Part?,
	start: number,
	verloren: boolean,
}

local jobs: { [Player]: Job } = {}
local letztesZiel: { [Player]: Part } = {}
local welt
local remotes

local MIN_LIEFERZEIT = 4 -- Sekunden, schützt vor Teleport-Tricks
local MAX_ABSTAND = 14 -- Studs zum Briefkasten beim Abliefern

local function meldung(player: Player, text: string)
	remotes.Meldung:FireClient(player, text)
end

local function hinweis(player: Player, text: string?)
	player:SetAttribute("JobHinweis", text)
end

local function zielNr(job: Job): number
	return job.ziel:GetAttribute("HausNr") :: number
end

local function beenden(player: Player)
	local job = jobs[player]
	if job and job.paket then
		job.paket:Destroy()
	end
	jobs[player] = nil
	hinweis(player, nil)
	player:SetAttribute("JobZiel", nil)
end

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
	local bauch = character and character:FindFirstChild("LowerTorso") :: BasePart?
	if not bauch then
		return
	end

	local p = job.paket or neuesPaket()
	job.paket = p
	for _, kind in p:GetChildren() do
		if kind:IsA("Weld") or kind:IsA("ProximityPrompt") then
			kind:Destroy()
		end
	end

	local versatz = CFrame.new(0, 0.3, 0) * CFrame.Angles(0.3, 0.6, 0.2)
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

	job.verloren = false
	hinweis(player, string.format("Bring das Paket zu Haus Nr. %d", zielNr(job)))
end

-- Paket fliegt beim Umplumpsen aus dem Bauch
local function verlieren(player: Player, job: Job)
	local p = job.paket
	if not p or job.verloren then
		return
	end
	job.verloren = true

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
	prompt.Parent = p
	prompt.Triggered:Connect(function(wer)
		if wer == player and jobs[player] == job and job.verloren then
			verschlucken(player, job)
			meldung(player, "Schlupp! Paket wieder im Bauch.")
		end
	end)

	hinweis(player, "Paket verloren! Heb es wieder auf.")
	meldung(player, "Plopp! Das Paket ist rausgeflutscht.")
end

local function starten(player: Player)
	if jobs[player] then
		meldung(player, "Du hast schon ein Paket im Bauch!")
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local auswahl = {}
	for _, kasten in welt.Briefkaesten do
		if kasten ~= letztesZiel[player] then
			table.insert(auswahl, kasten)
		end
	end
	local ziel = auswahl[math.random(1, #auswahl)]
	letztesZiel[player] = ziel

	local job: Job = { ziel = ziel, paket = nil, start = os.clock(), verloren = false }
	jobs[player] = job
	player:SetAttribute("JobZiel", ziel:GetAttribute("HausNr"))
	verschlucken(player, job)
	meldung(player, "Paket verschluckt! Nicht umfallen, sonst flutscht es raus.")
end

local function abliefern(player: Player, kasten: Part)
	local job = jobs[player]
	if not job then
		meldung(player, "Du hast gerade kein Paket. Hol dir einen Job an der Post!")
		return
	end
	if kasten ~= job.ziel then
		meldung(player, string.format("Falsche Adresse! Gesucht ist Haus Nr. %d.", zielNr(job)))
		return
	end
	if job.verloren then
		meldung(player, "Dein Paket liegt noch irgendwo herum. Heb es zuerst auf!")
		return
	end

	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not wurzel or (wurzel.Position - kasten.Position).Magnitude > MAX_ABSTAND then
		return
	end

	local dauer = os.clock() - job.start
	if dauer < MIN_LIEFERZEIT then
		return
	end

	local lohn = Config.Kurier.Lohn
	local bonus = if dauer <= Config.Kurier.BonusZeit then Config.Kurier.Bonus else 0
	PlayerData.addPerlen(player, lohn + bonus)
	beenden(player)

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

function CourierJob.init(w, r, Glibb)
	welt = w
	remotes = r

	-- Job annehmen an der Post
	local start = Instance.new("ProximityPrompt")
	start.ActionText = "Job annehmen"
	start.ObjectText = "Bauch-Kurier"
	start.HoldDuration = 0.3
	start.MaxActivationDistance = 10
	start.RequiresLineOfSight = false
	start.Parent = welt.Postschalter
	start.Triggered:Connect(starten)

	-- Abliefern an jedem Briefkasten
	for _, kasten in welt.Briefkaesten do
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Paket abliefern"
		prompt.ObjectText = "Haus Nr. " .. tostring(kasten:GetAttribute("HausNr"))
		prompt.HoldDuration = 0.2
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = kasten
		prompt.Triggered:Connect(function(player)
			abliefern(player, kasten)
		end)
	end

	Glibb.beimSpawnen(beiFigur)
	Players.PlayerRemoving:Connect(function(player)
		beenden(player)
		letztesZiel[player] = nil
	end)

	-- Pakete, die ins Meer gefallen sind
	task.spawn(function()
		while true do
			task.wait(1)
			for player, job in jobs do
				local p = job.paket
				if job.verloren and p and p.Position.Y < -2 then
					beenden(player)
					meldung(player, "Blubb, das Paket ist im Meer versunken. Hol dir ein neues an der Post.")
				end
			end
		end
	end)
end

return CourierJob
