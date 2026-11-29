-- Kamera: kleine Zusätze zur normalen Roblox-Kamera, nur auf dem eigenen Bildschirm.
--
-- 1. Sichtfeld (FieldOfView) wird mit der Geschwindigkeit sanft weiter (70 -> höchstens ~82).
-- 2. Kurzer, gedämpfter Wackler beim harten Landen und beim Umplumpsen, dazu ein weiches Nachfedern.
--
-- Die Standardkamera bleibt zuständig. Dieses Modul legt seinen Versatz nur obendrauf
-- (BindToRenderStep direkt nach der Kamera) und nimmt ihn vor dem nächsten Kamera-Schritt wieder
-- zurück, damit sich nichts aufsummiert. Ist die Kamera nicht auf die eigene Figur gerichtet
-- (z. B. CameraType Scriptable für eine Kamerafahrt), tut das Modul nichts.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Kamera = {}

---------------------------------------------------------------- Einstellungen

local SCHRITT_NAME = "GlibbKameraZusatz"
local ZURUECK_NAME = "GlibbKameraZurueck"

local FOV_ZUSATZ_MAX = 12 -- 70 + 12 = 82
local FOV_TEMPO_AB = 18 -- ab dieser Geschwindigkeit (Studs/s) wird das Sichtfeld weiter
local FOV_TEMPO_VOLL = 42 -- hier ist das volle Zusatz-Sichtfeld erreicht
local FOV_AUF = 2.2 -- wie schnell das Sichtfeld aufgeht (größer = schneller)
local FOV_ZU = 3.2 -- wie schnell es wieder zugeht

local LANDUNG_AB = 34 -- ab dieser Fallgeschwindigkeit federt die Kamera nach
local WACKEL_ABBAU = 1.7 -- "Erschütterung" pro Sekunde, die abklingt
local WACKEL_WINKEL = math.rad(2.8) -- größter Kippwinkel bei voller Erschütterung
local FEDER_STEIF = 150
local FEDER_DAEMPF = 13
local FEDER_MAX = 0.9 -- höchstens so viele Studs nach unten

---------------------------------------------------------------- Zustand

local spieler = Players.LocalPlayer

local figur: Model? = nil
local humanoid: Humanoid? = nil
local wurzel: BasePart? = nil
local figurVerbindungen: { RBXScriptConnection } = {}

local zustand: Enum.HumanoidStateType? = nil
local tiefsterFall = 0
local umgeplumpst = false

local erschuetterung = 0 -- 0..1, klingt ab
local federPos = 0 -- Versatz nach unten (negativ) in Studs
local federTempo = 0

local fovZusatz = 0
local fovBasis: number? = nil -- Sichtfeld ohne unseren Zusatz
local fovGeschrieben: number? = nil -- was wir zuletzt geschrieben haben

-- Für das Zurücknehmen des Versatzes vor dem nächsten Kamera-Schritt
local letzteKamera: Camera? = nil
local letzterVersatz: CFrame? = nil
local letzteKameraCf: CFrame? = nil

local warAktiv = false
local wackelZeit = 0 -- eigene Uhr für das Wackeln (läuft nur, solange das Modul aktiv ist)

---------------------------------------------------------------- Auslöser

-- staerke 0..1
local function stoss(wackeln: number, nachFedern: number)
	erschuetterung = math.clamp(erschuetterung + wackeln, 0, 1)
	federTempo -= nachFedern
end

local function landeSchwelle(): number
	local wert = spieler:GetAttribute("HarteLandung")
	if typeof(wert) == "number" then
		return wert
	end
	return Config.Ragdoll.HarteLandung
end

-- Landegeschwindigkeit eines normalen Sprungs auf ebenem Boden (JumpHeight 7,2 ergibt schon ~53 Studs/s)
local function sprungTempo(): number
	local h = humanoid
	if not h then
		return 0
	end
	local ok, wert = pcall(function()
		if h.UseJumpPower then
			return h.JumpPower
		end
		return math.sqrt(2 * workspace.Gravity * h.JumpHeight)
	end)
	return if ok and typeof(wert) == "number" then wert else 0
end

local function landung()
	local fall = -tiefsterFall
	tiefsterFall = 0
	-- Ein ganz normaler Sprung soll die Kamera weder federn noch wackeln lassen
	local sprung = sprungTempo()
	local ab = math.max(LANDUNG_AB, sprung * 1.15)
	if fall < ab then
		return
	end
	local staerke = math.clamp((fall - ab) / 60, 0, 1)
	-- Weiches Nachfedern bei jeder höheren Landung, richtiges Wackeln erst bei harter Landung
	local wackeln = 0
	if fall >= math.max(landeSchwelle() * 0.75, sprung * 1.3) then
		wackeln = 0.35 + 0.35 * staerke
	end
	stoss(wackeln, 3 + 7 * staerke)
end

local function umplumpsen()
	stoss(0.55, 6)
end

---------------------------------------------------------------- Figur

local function trenneFigur()
	for _, c in figurVerbindungen do
		c:Disconnect()
	end
	table.clear(figurVerbindungen)
	figur = nil
	humanoid = nil
	wurzel = nil
	zustand = nil
	tiefsterFall = 0
	umgeplumpst = false
	erschuetterung = 0
	federPos = 0
	federTempo = 0
end

local function beiFigur(character: Model)
	if figur == character then
		return -- dieselbe Figur doppelt gemeldet (z. B. verzögertes CharacterAdded nach dem Start)
	end
	trenneFigur()
	figur = character
	task.spawn(function()
		local h = character:WaitForChild("Humanoid", 15)
		local w = character:WaitForChild("HumanoidRootPart", 15)
		if figur ~= character then
			return
		end
		if not (h and h:IsA("Humanoid") and w and w:IsA("BasePart")) then
			return
		end
		humanoid = h
		wurzel = w
		zustand = h:GetState()
		umgeplumpst = character:GetAttribute("Ragdoll") == true
		table.insert(
			figurVerbindungen,
			h.StateChanged:Connect(function(_alt, neu)
				zustand = neu
				if neu == Enum.HumanoidStateType.Freefall then
					tiefsterFall = 0
				elseif neu == Enum.HumanoidStateType.Landed then
					landung()
				end
			end)
		)
		table.insert(
			figurVerbindungen,
			character:GetAttributeChangedSignal("Ragdoll"):Connect(function()
				local jetzt = character:GetAttribute("Ragdoll") == true
				if jetzt and not umgeplumpst then
					umplumpsen()
				end
				umgeplumpst = jetzt
			end)
		)
		table.insert(
			figurVerbindungen,
			h.Died:Connect(function()
				erschuetterung = 0
				federTempo = 0
			end)
		)
	end)
end

---------------------------------------------------------------- Kamera-Schritte

local function istAufEigenerFigur(kamera: Camera): boolean
	local typ = kamera.CameraType
	if typ ~= Enum.CameraType.Custom and typ ~= Enum.CameraType.Follow then
		return false -- z. B. Scriptable: jemand anderes steuert die Kamera
	end
	local f, h = figur, humanoid
	if not (f and h) or not f.Parent or h.Health <= 0 then
		return false
	end
	local subjekt = kamera.CameraSubject
	if subjekt == nil then
		return false
	end
	if subjekt == h then
		return true
	end
	return subjekt:IsA("BasePart") and subjekt:IsDescendantOf(f)
end

-- Läuft direkt VOR der Standardkamera: nimmt unseren Versatz vom letzten Frame zurück,
-- damit die Standardkamera mit ihrer eigenen Lage weiterrechnet und sich nichts aufsummiert.
local function zuruecknehmen()
	local versatz, kamera, gemerkt = letzterVersatz, letzteKamera, letzteKameraCf
	letzterVersatz = nil
	letzteKameraCf = nil
	if not (versatz and kamera and gemerkt) or workspace.CurrentCamera ~= kamera then
		return
	end
	local jetzt = kamera.CFrame
	-- Nur, wenn seitdem niemand sonst die Kamera bewegt hat
	if (jetzt.Position - gemerkt.Position).Magnitude > 0.01 or jetzt.LookVector:Dot(gemerkt.LookVector) < 0.99999 then
		return
	end
	kamera.CFrame = jetzt * versatz:Inverse()
end

local fovKamera: Camera? = nil

local function fovSchritt(kamera: Camera, aktiv: boolean, dt: number)
	if kamera ~= fovKamera then
		fovKamera = kamera
		fovGeschrieben = nil
		fovZusatz = 0
	end
	local fov = kamera.FieldOfView
	local geschrieben = fovGeschrieben
	if geschrieben == nil or math.abs(fov - geschrieben) > 0.01 then
		-- Erster Durchlauf oder jemand anderes hat das Sichtfeld gesetzt: das ist die neue Basis
		fovBasis = fov
	end
	local basis = fovBasis or fov

	if not aktiv then
		-- Beim Abschalten einmal zurückstellen, danach nichts mehr anfassen
		if warAktiv and geschrieben ~= nil and math.abs(fov - geschrieben) <= 0.01 then
			kamera.FieldOfView = basis
		end
		fovZusatz = 0
		fovGeschrieben = nil
		return
	end

	local ziel = 0
	local w = wurzel
	if w and w.Parent then
		local v = w.AssemblyLinearVelocity
		local tempo = Vector3.new(v.X, 0, v.Z).Magnitude + math.max(-v.Y - 30, 0) * 0.3
		local k = math.clamp((tempo - FOV_TEMPO_AB) / (FOV_TEMPO_VOLL - FOV_TEMPO_AB), 0, 1)
		ziel = k * k * (3 - 2 * k) * FOV_ZUSATZ_MAX
		if umgeplumpst then
			ziel *= 0.35 -- beim Herumkugeln nicht hektisch zoomen
		end
	end
	local rate = if ziel > fovZusatz then FOV_AUF else FOV_ZU
	fovZusatz += (ziel - fovZusatz) * (1 - math.exp(-rate * dt))

	local neu = math.clamp(basis + fovZusatz, 1, 120)
	if math.abs(neu - fov) > 0.005 then
		kamera.FieldOfView = neu
	end
	fovGeschrieben = kamera.FieldOfView
end

-- Gedämpfter Wackler + Nachfedern als Versatz relativ zur Kamera (nil = nichts zu tun)
local function versatzSchritt(dt: number): CFrame?
	erschuetterung = math.max(erschuetterung - WACKEL_ABBAU * dt, 0)
	local kraft = -federPos * FEDER_STEIF - federTempo * FEDER_DAEMPF
	federTempo += kraft * dt
	federPos = math.clamp(federPos + federTempo * dt, -FEDER_MAX, FEDER_MAX * 0.5)

	local s = erschuetterung * erschuetterung
	if s < 1e-4 and math.abs(federPos) < 1e-3 and math.abs(federTempo) < 1e-2 then
		federPos = 0
		federTempo = 0
		return nil
	end
	wackelZeit += dt
	local t = wackelZeit
	local w = s * WACKEL_WINKEL * 0.66
	local nick = (math.sin(t * 21.3) + 0.5 * math.sin(t * 37.1 + 1.7)) * w
	local dreh = (math.sin(t * 17.9 + 2.3) + 0.5 * math.sin(t * 31.7 + 0.4)) * w * 0.6
	local roll = (math.sin(t * 13.1 + 0.9) + 0.5 * math.sin(t * 27.3 + 2.9)) * w * 0.8
	nick += federPos * 0.03 -- beim Nachfedern nickt die Kamera ein wenig mit
	return CFrame.new(0, federPos, 0) * CFrame.Angles(nick, dreh, roll)
end

-- Läuft direkt NACH der Standardkamera
local function schritt(dt: number)
	dt = math.clamp(dt, 0, 1 / 30)
	local kamera = workspace.CurrentCamera
	if not kamera then
		return
	end
	local w = wurzel
	if w and w.Parent and zustand == Enum.HumanoidStateType.Freefall then
		tiefsterFall = math.min(tiefsterFall, w.AssemblyLinearVelocity.Y)
	end

	local aktiv = istAufEigenerFigur(kamera)
	fovSchritt(kamera, aktiv, dt)
	warAktiv = aktiv
	if not aktiv then
		erschuetterung = 0
		federPos = 0
		federTempo = 0
		return
	end

	local versatz = versatzSchritt(dt)
	if versatz then
		kamera.CFrame = kamera.CFrame * versatz
		letzteKamera = kamera
		letzterVersatz = versatz
		letzteKameraCf = kamera.CFrame
	end
end

---------------------------------------------------------------- Start

local gestartet = false
local fehlerGemeldet = false

local function sicher(fn: (number) -> (), dt: number)
	local ok, fehler = pcall(fn, dt)
	if not ok and not fehlerGemeldet then
		fehlerGemeldet = true -- nur einmal melden, nicht jedes Frame
		warn("[Kamera] Fehler: " .. tostring(fehler))
	end
end

function Kamera.start()
	if gestartet then
		return
	end
	gestartet = true

	local kameraPrio = Enum.RenderPriority.Camera.Value
	RunService:BindToRenderStep(ZURUECK_NAME, kameraPrio - 1, function()
		sicher(zuruecknehmen :: any, 0)
	end)
	RunService:BindToRenderStep(SCHRITT_NAME, kameraPrio + 1, function(dt)
		sicher(schritt, dt)
	end)

	-- Bei jedem Spawn neu verbinden
	spieler.CharacterAdded:Connect(beiFigur)
	spieler.CharacterRemoving:Connect(function(character)
		if figur == character then
			trenneFigur()
		end
	end)
	if spieler.Character then
		beiFigur(spieler.Character)
	end
end

return Kamera
