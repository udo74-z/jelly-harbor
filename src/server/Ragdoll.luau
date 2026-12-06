-- Umfallen (Ragdoll): Die Gelenke der Figur werden kurz zu lockeren Kugelgelenken.
--
-- Ablauf: Der Server schaltet die Motor6D-Gelenke ab und die BallSocketConstraints an.
-- Spieler-Figuren: Der Client der Figur setzt den Humanoid auf "Physical", damit Roblox die Figur
-- nicht mehr aufrecht hält (der Client rechnet die Physik seiner eigenen Figur).
-- Bewohner (NPCs, gehören keinem Spieler): Hier rechnet der Server die Physik, deshalb setzt er den
-- Zustand selbst. Nach ein paar Sekunden läuft alles rückwärts und der Glibb steht auf.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Ragdoll = {}

local MAX_STOSS = 120 -- größte erlaubte Stoß-Geschwindigkeit (Studs/s), damit niemand ins All fliegt

type Gelenk = { motor: Motor6D, socket: BallSocketConstraint }
type Daten = {
	gelenke: { Gelenk },
	teile: { [BasePart]: boolean }, -- Körperteil -> ursprüngliches CanCollide
	aktiv: boolean,
	letzte: number,
	token: number,
	verbindungen: { RBXScriptConnection },
	halsAus: boolean, -- true: umfallen hat RequiresNeck abgeschaltet, aufstehen schaltet es wieder an
}

local daten: { [Model]: Daten } = {}
local remotes: any = nil

----------------------------------------------------------------------
-- Hilfsfunktionen
----------------------------------------------------------------------

-- Daten einer Figur vergessen (beim Zerstören oder wenn sie aus der Welt genommen wird)
local function vergiss(character: Model)
	local d = daten[character]
	if not d then
		return
	end
	daten[character] = nil
	for _, v in d.verbindungen do
		v:Disconnect()
	end
end

-- Bewohner-Figuren: Der Server soll die Physik aller Teile rechnen.
-- Nach dem Umfallen zerfällt die Figur in mehrere Baugruppen (die Kugelgelenke verbinden sie
-- nicht fest), deshalb wird das bei jedem Umfallen und Aufstehen neu gesetzt.
local function serverBesitz(character: Model)
	for _, teil in character:GetDescendants() do
		if teil:IsA("BasePart") and not teil.Anchored then
			pcall(function()
				if teil:CanSetNetworkOwnership() then
					teil:SetNetworkOwner(nil)
				end
			end)
		end
	end
end

-- Humanoid-Zustand für Figuren ohne Spieler direkt auf dem Server setzen
local function npcZustand(character: Model, umgefallen: boolean)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	pcall(function()
		if umgefallen then
			humanoid.AutoRotate = false
			humanoid:Move(Vector3.zero)
			humanoid:ChangeState(Enum.HumanoidStateType.Physical)
		else
			humanoid.AutoRotate = true
			humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end)
end

-- Stoß auf den Rumpf: stoss ist die Geschwindigkeit (Studs/s), die der Rumpf dazubekommt.
-- Wirkt sicher nur bei Figuren, deren Physik der Server rechnet (Bewohner).
local function stossen(character: Model, stoss: Vector3)
	local staerke = stoss.Magnitude
	if staerke ~= staerke or staerke == math.huge then
		return -- NaN oder unendlich (Unit wäre dann NaN und würde die Physik zerstören)
	end
	if staerke > MAX_STOSS then
		stoss = stoss.Unit * MAX_STOSS
	end
	for _, name in { "UpperTorso", "LowerTorso" } do
		local teil = character:FindFirstChild(name)
		if teil and teil:IsA("BasePart") then
			pcall(function()
				teil:ApplyImpulse(stoss * teil.AssemblyMass)
			end)
		end
	end
end

----------------------------------------------------------------------
-- Öffentliche Funktionen
----------------------------------------------------------------------

function Ragdoll.vorbereiten(character: Model)
	if daten[character] then
		return -- schon vorbereitet (z. B. doppelt aufgerufen)
	end
	local gelenke = {}
	local teile = {}

	for _, motor in character:GetDescendants() do
		-- "Root" verbindet HumanoidRootPart und Rumpf und bleibt fest
		if motor:IsA("Motor6D") and motor.Name ~= "Root" and motor.Part0 and motor.Part1 then
			local a0 = Instance.new("Attachment")
			a0.Name = "RagdollA0"
			a0.CFrame = motor.C0
			a0.Parent = motor.Part0

			local a1 = Instance.new("Attachment")
			a1.Name = "RagdollA1"
			a1.CFrame = motor.C1
			a1.Parent = motor.Part1

			local socket = Instance.new("BallSocketConstraint")
			socket.Attachment0 = a0
			socket.Attachment1 = a1
			socket.LimitsEnabled = true
			socket.UpperAngle = 50
			socket.TwistLimitsEnabled = true
			socket.TwistLowerAngle = -40
			socket.TwistUpperAngle = 40
			socket.Enabled = false
			socket.Parent = motor.Parent

			table.insert(gelenke, { motor = motor, socket = socket })
			teile[motor.Part0 :: BasePart] = (motor.Part0 :: BasePart).CanCollide
			teile[motor.Part1 :: BasePart] = (motor.Part1 :: BasePart).CanCollide
		end
	end

	-- Bewohner (NPCs) brauchen nie einen Hals, damit sie beim Umfallen nicht sterben.
	-- Spieler behalten RequiresNeck = true: Nur so stirbt ihre Figur, wenn sie in die Leere fällt
	-- (Roblox entfernt dort Kopf und Hals) und bekommt eine neue. Beim Umfallen wird es kurz abgeschaltet.
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and Players:GetPlayerFromCharacter(character) == nil then
		pcall(function()
			humanoid.RequiresNeck = false
		end)
	end

	local d: Daten = {
		gelenke = gelenke,
		teile = teile,
		aktiv = false,
		letzte = 0,
		token = 0,
		verbindungen = {},
		halsAus = false,
	}
	daten[character] = d
	character:SetAttribute("Ragdoll", false)

	-- Kein Speicherleck: Daten vergessen, wenn die Figur zerstört oder aus der Welt genommen wird
	table.insert(
		d.verbindungen,
		character.Destroying:Connect(function()
			vergiss(character)
		end)
	)
	table.insert(
		d.verbindungen,
		character.AncestryChanged:Connect(function()
			if not character:IsDescendantOf(game) then
				vergiss(character)
			end
		end)
	)
end

function Ragdoll.aufstehen(character: Model)
	local d = daten[character]
	if not d or not d.aktiv then
		return
	end
	for _, g in d.gelenke do
		g.socket.Enabled = false
		g.motor.Enabled = true
	end
	-- Erst jetzt (Hals-Gelenk wieder an) darf Roblox wieder auf den Hals achten
	if d.halsAus then
		d.halsAus = false
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			pcall(function()
				humanoid.RequiresNeck = true
			end)
		end
	end
	for teil, kollision in d.teile do
		teil.CanCollide = kollision
	end
	d.aktiv = false
	d.letzte = os.clock()
	character:SetAttribute("Ragdoll", false)

	local player = Players:GetPlayerFromCharacter(character)
	if player then
		if remotes then
			remotes.Ragdoll:FireClient(player, false)
		end
	else
		npcZustand(character, false)
		serverBesitz(character)
	end
end

-- Lässt die Figur umfallen. Gibt true zurück, wenn es geklappt hat.
-- stoss (optional): Geschwindigkeit in Studs/s, die der Rumpf beim Umfallen mitbekommt.
function Ragdoll.umfallen(character: Model, dauer: number?, stoss: Vector3?): boolean
	local d = daten[character]
	if not d or d.aktiv then
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end
	if os.clock() - d.letzte < Config.Ragdoll.Abklingzeit then
		return false
	end

	d.aktiv = true
	d.token += 1
	local token = d.token

	-- Vor dem Lockern des Halses: Roblox soll die Figur nicht für tot halten
	if humanoid.RequiresNeck then
		pcall(function()
			humanoid.RequiresNeck = false
		end)
		d.halsAus = true
	end

	for _, g in d.gelenke do
		g.motor.Enabled = false
		g.socket.Enabled = true
	end
	for teil in d.teile do
		if teil.Name ~= "HumanoidRootPart" then
			teil.CanCollide = true
		end
	end
	character:SetAttribute("Ragdoll", true)

	local player = Players:GetPlayerFromCharacter(character)
	if player then
		if remotes then
			remotes.Ragdoll:FireClient(player, true)
		end
	else
		npcZustand(character, true)
		serverBesitz(character)
		-- Die Baugruppen zerfallen erst im nächsten Physik-Schritt: dann noch einmal setzen,
		-- damit kein Glied automatisch an einen nahen Spieler geht
		task.delay(0.1, function()
			local aktuell = daten[character]
			if aktuell and aktuell.token == token and aktuell.aktiv then
				serverBesitz(character)
			end
		end)
	end
	if typeof(stoss) == "Vector3" then
		stossen(character, stoss)
	end

	local wartezeit = if type(dauer) == "number" and dauer > 0 then dauer else Config.Ragdoll.Dauer
	task.delay(wartezeit, function()
		local aktuell = daten[character]
		if aktuell and aktuell.token == token then
			Ragdoll.aufstehen(character)
		end
	end)
	return true
end

-- Liegt die Figur gerade am Boden?
function Ragdoll.istUmgefallen(character: Model): boolean
	local d = daten[character]
	return d ~= nil and d.aktiv
end

function Ragdoll.init(r)
	remotes = r

	-- Der Client meldet: Taste R gedrückt oder hart gelandet
	remotes.RagdollAnfrage.OnServerEvent:Connect(function(player: Player, grund: any)
		if grund ~= "Taste" and grund ~= "Landung" then
			return
		end
		local character = player.Character
		if character then
			local dauer = Config.Ragdoll.Dauer
			if grund == "Landung" then
				dauer += 0.5
			end
			Ragdoll.umfallen(character, dauer)
		end
	end)
end

return Ragdoll
