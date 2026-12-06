-- Startmusik: Wer neu ins Spiel kommt, hört einmal die Jelly-Harbor-Titelmusik (Config.Musik).
--
-- * Nur beim echten Spielstart, nicht nach jeder Fährfahrt (Teleport zwischen Lobby und Spiel).
-- * Blendet weich ein und am Ende (oder spätestens nach Config.Musik.HoechstensSekunden) weich aus.
-- * Solange sie läuft, sitzt links am Rand ein runder Knopf mit Note: antippen = stumm / wieder an.
-- * Config.Musik.StartmusikId = 0: keine Musik, kein Knopf (so bleibt es, bis die Audio-ID eingetragen ist).
-- * Lädt die Audio nicht (zum Beispiel fehlt dem Spiel die Erlaubnis für die ID), bleibt es einfach still.
-- Alles ist mit pcall geschützt: Ein Fehler hier macht höchstens die Musik stumm, nie das Spiel kaputt.

local UserInputService = game:GetService("UserInputService")
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Startmusik = {}

local LADEN_HOECHSTENS = 15 -- so lange warten wir höchstens, bis die Audio geladen ist (Sekunden)

local function einstellung(name: string, standard: number): number
	local musik = (Config :: any).Musik
	local wert = musik and musik[name]
	if typeof(wert) ~= "number" or wert ~= wert then
		return standard
	end
	return wert
end

-- Kommt der Spieler gerade mit der Fähre an (Teleport)? Dann hat er die Musik schon gehört.
local function kommtPerFaehre(spieler: Player): boolean
	local ok, daten = pcall(function()
		return spieler:GetJoinData()
	end)
	if ok and typeof(daten) == "table" then
		local herkunft = daten.SourcePlaceId
		if typeof(herkunft) == "number" and herkunft ~= 0 then
			return true
		end
	end
	local ok2, bildschirm = pcall(function()
		return TeleportService:GetArrivingTeleportGui()
	end)
	return ok2 and bildschirm ~= nil
end

-- Lautstärke weich ändern; wartet, bis es fertig ist
local function blende(sound: Sound, ziel: number, sekunden: number)
	local ok, tween = pcall(function()
		return TweenService:Create(
			sound,
			TweenInfo.new(math.max(sekunden, 0.05), Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
			{ Volume = ziel }
		)
	end)
	if ok and tween then
		tween:Play()
		tween.Completed:Wait()
	else
		sound.Volume = ziel
	end
end

-- Runder Notenknopf links am Rand
local function baueKnopf(spieler: Player): (ScreenGui?, TextButton?)
	local playerGui = spieler:WaitForChild("PlayerGui", 10)
	if not playerGui then
		return nil, nil
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "JellyMusik"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5

	local knopf = Instance.new("TextButton")
	knopf.Name = "MusikKnopf"
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		-- Handy/Tablet: rechts am Rand zwischen "Meine Autos" und dem Plumps-Knopf (links oben liegt
		-- dort die Minikarte, links unten der Daumen-Stick)
		knopf.AnchorPoint = Vector2.new(1, 0.5)
		knopf.Position = UDim2.new(1, -12, 0.55, 0)
	else
		knopf.AnchorPoint = Vector2.new(0, 0.5)
		knopf.Position = UDim2.new(0, 12, 0.5, 0)
	end
	knopf.Size = UDim2.fromOffset(46, 46)
	knopf.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	knopf.BackgroundTransparency = 0.15
	knopf.BorderSizePixel = 0
	knopf.AutoButtonColor = true
	knopf.Font = Enum.Font.FredokaOne
	knopf.TextSize = 26
	knopf.TextColor3 = Color3.fromRGB(70, 130, 220)
	knopf.Text = "🎵"
	knopf.Parent = gui

	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(1, 0)
	ecke.Parent = knopf
	local rand = Instance.new("UIStroke")
	rand.Color = Color3.fromRGB(70, 130, 220)
	rand.Thickness = 2
	rand.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rand.Parent = knopf

	-- Querstrich, wenn stumm
	local strich = Instance.new("Frame")
	strich.Name = "Strich"
	strich.AnchorPoint = Vector2.new(0.5, 0.5)
	strich.Position = UDim2.fromScale(0.5, 0.5)
	strich.Size = UDim2.new(0.75, 0, 0, 3)
	strich.Rotation = -45
	strich.BackgroundColor3 = Color3.fromRGB(235, 90, 110)
	strich.BorderSizePixel = 0
	strich.Visible = false
	strich.Parent = knopf

	gui.Parent = playerGui
	return gui, knopf
end

local function spieleMusik()
	local id = einstellung("StartmusikId", 0)
	if id <= 0 then
		return -- noch keine Musik eingetragen
	end
	local spieler = Players.LocalPlayer
	if kommtPerFaehre(spieler) then
		return
	end
	local lautstaerke = math.clamp(einstellung("Lautstaerke", 0.5), 0, 1)
	local einblenden = einstellung("Einblenden", 1.5)
	local ausblenden = einstellung("Ausblenden", 2.5)
	local hoechstens = einstellung("HoechstensSekunden", 90)

	local gruppe = SoundService:FindFirstChild("JellyMusik")
	if not (gruppe and gruppe:IsA("SoundGroup")) then
		gruppe = Instance.new("SoundGroup")
		gruppe.Name = "JellyMusik"
		gruppe.Volume = 1
		gruppe.Parent = SoundService
	end

	local sound = Instance.new("Sound")
	sound.Name = "Startmusik"
	sound.SoundId = "rbxassetid://" .. string.format("%d", id)
	sound.Volume = 0
	sound.Looped = false
	sound.SoundGroup = gruppe :: SoundGroup
	sound.Parent = SoundService

	-- Laden (höchstens LADEN_HOECHSTENS Sekunden)
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ sound })
		end)
	end)
	local start = os.clock()
	while not sound.IsLoaded and os.clock() - start < LADEN_HOECHSTENS do
		task.wait(0.2)
	end
	if not sound.IsLoaded then
		warn(
			"[Jelly Harbor] Startmusik konnte nicht geladen werden (Audio-ID "
				.. tostring(id)
				.. ", Erlaubnis für dieses Spiel?)"
		)
		sound:Destroy()
		return
	end

	local gui, knopf = baueKnopf(spieler)
	local stumm = false
	local fertig = false

	local function aufraeumen()
		if fertig then
			return
		end
		fertig = true
		if gui then
			gui:Destroy()
		end
		sound:Destroy()
	end

	if knopf then
		knopf.Activated:Connect(function()
			if fertig then
				return
			end
			stumm = not stumm
			local strich = knopf:FindFirstChild("Strich")
			if strich and strich:IsA("GuiObject") then
				strich.Visible = stumm
			end
			if stumm then
				task.spawn(blende, sound, 0, 0.4)
			else
				task.spawn(blende, sound, lautstaerke, 0.4)
			end
		end)
	end

	sound.Ended:Connect(aufraeumen)
	sound:Play()
	task.spawn(blende, sound, lautstaerke, einblenden)

	-- Spätestens nach "hoechstens" Sekunden weich ausblenden (falls das Stück länger ist)
	task.delay(math.max(hoechstens - ausblenden, 1), function()
		if fertig then
			return
		end
		blende(sound, 0, ausblenden)
		aufraeumen()
	end)
end

function Startmusik.start()
	-- Nicht auf das Laden warten: Die anderen Systeme starten danach weiter
	task.spawn(function()
		local ok, fehler = pcall(spieleMusik)
		if not ok then
			warn("[Jelly Harbor] Startmusik: " .. tostring(fehler))
		end
	end)
end

return Startmusik
