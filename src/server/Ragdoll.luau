-- Umfallen (Ragdoll): Die Gelenke der Figur werden kurz zu lockeren Kugelgelenken.
--
-- Ablauf: Der Server schaltet die Motor6D-Gelenke ab und die BallSocketConstraints an.
-- Der Client der Figur setzt den Humanoid auf "Physical", damit Roblox die Figur nicht
-- mehr aufrecht hält. Nach ein paar Sekunden läuft alles rückwärts und der Glibb steht auf.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Ragdoll = {}

type Gelenk = { motor: Motor6D, socket: BallSocketConstraint }
type Daten = {
	gelenke: { Gelenk },
	teile: { [BasePart]: boolean }, -- Körperteil -> ursprüngliches CanCollide
	aktiv: boolean,
	letzte: number,
	token: number,
}

local daten: { [Model]: Daten } = {}
local remotes

function Ragdoll.vorbereiten(character: Model)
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

	daten[character] = { gelenke = gelenke, teile = teile, aktiv = false, letzte = 0, token = 0 }
	character:SetAttribute("Ragdoll", false)
	character.Destroying:Connect(function()
		daten[character] = nil
	end)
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
	for teil, kollision in d.teile do
		teil.CanCollide = kollision
	end
	d.aktiv = false
	d.letzte = os.clock()
	character:SetAttribute("Ragdoll", false)

	local player = Players:GetPlayerFromCharacter(character)
	if player then
		remotes.Ragdoll:FireClient(player, false)
	end
end

-- Lässt die Figur umfallen. Gibt true zurück, wenn es geklappt hat.
function Ragdoll.umfallen(character: Model, dauer: number?): boolean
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
		remotes.Ragdoll:FireClient(player, true)
	end

	task.delay(dauer or Config.Ragdoll.Dauer, function()
		local aktuell = daten[character]
		if aktuell and aktuell.token == token then
			Ragdoll.aufstehen(character)
		end
	end)
	return true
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
