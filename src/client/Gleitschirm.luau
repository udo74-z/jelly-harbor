-- Gleitschirm (Bildschirm-Teil): fliegt den eigenen Glibb vom Puddingvulkan ins Tal.
-- Server: src/server/Gleitschirm.luau (Bezahlen, Schirm an der Figur, Start und Ende). Werte: Config.Gleitschirm.
--
-- Der Server schickt "Start" (Remote "Gleitschirm") mit der Startlage an der Rampe und der Startrichtung.
-- Dann hält hier ein LinearVelocity die Figur auf Kurs: vorwärts Tempo, nach unten Sinken. Gelenkt wird wie
-- beim Laufen: Humanoid.MoveDirection (Stick am Handy, W A S D am PC, Gamepad) gibt die Wunschrichtung,
-- der Schirm dreht sich mit höchstens Drehen Grad pro Sekunde dorthin und legt sich dabei etwas in die Kurve.
-- Ohne Eingabe fliegt er geradeaus.
--
-- Der Flug endet hier, sobald Boden oder Wasser knapp unter den Füßen ist ("Landung"/"Wasser"), vorne etwas
-- im Weg ist ("Hindernis") oder die Figur nicht mehr vorankommt. Dann meldet der Client "Ende" an den Server,
-- der den Schirm abnimmt. Beendet der Server den Flug (Job, Zeit, Umplumpsen ...), schickt er "Ende".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Klaenge = require(script.Parent.Klaenge)

local Gleitschirm = {}

local SCHRIFT = Enum.Font.FredokaOne
local ANLAUF = 0.6 -- Sekunden nach dem Start ohne Lande-Prüfung (man steht noch auf der Rampe)
local BODEN_LUFT = 2.5 -- so nah (Studs unter den Füßen) gilt der Boden als erreicht
local VORNE = 4 -- so weit voraus wird nach Hindernissen gesucht
local KURVEN_NEIGUNG = math.rad(22) -- so stark legt sich der Schirm höchstens in die Kurve
local STECKEN_TEMPO = 6 -- langsamer als das (waagrecht) gilt als festgesteckt ...
local STECKEN_ZEIT = 0.8 -- ... wenn es so lange anhält

type Flug = {
	figur: Model,
	humanoid: Humanoid,
	wurzel: BasePart,
	anker: Attachment,
	schub: LinearVelocity,
	lage: AlignOrientation,
	richtung: Vector3,
	neigung: number,
	beginn: number,
	steckt: number,
}

local spieler = Players.LocalPlayer
local remote: RemoteEvent? = nil
local flug: Flug? = nil
local hinweis: TextLabel? = nil
local gestartet = false

local function wert(name: string, standard: number): number
	local c = (Config :: any).Gleitschirm
	local w = c and c[name]
	return if type(w) == "number" then w else standard
end

local function flach(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function baueHinweis()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Gleitschirm"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	local l = Instance.new("TextLabel")
	l.Name = "Hinweis"
	l.AnchorPoint = Vector2.new(0.5, 1)
	l.Position = UDim2.new(0.5, 0, 1, -24)
	l.Size = UDim2.fromOffset(400, 40)
	l.BackgroundColor3 = Color3.fromRGB(255, 250, 236)
	l.BackgroundTransparency = 0.1
	l.TextColor3 = Color3.fromRGB(52, 58, 92)
	l.Font = SCHRIFT
	l.TextScaled = true
	l.Text = "🪂 Lenken wie beim Laufen · landen geht überall"
	l.Visible = false
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0, 14)
	ecke.Parent = l
	local rand = Instance.new("UIStroke")
	rand.Color = Color3.fromRGB(120, 200, 255)
	rand.Thickness = 2
	rand.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rand.Parent = l
	local abstand = Instance.new("UIPadding")
	abstand.PaddingLeft = UDim.new(0, 12)
	abstand.PaddingRight = UDim.new(0, 12)
	abstand.PaddingTop = UDim.new(0, 6)
	abstand.PaddingBottom = UDim.new(0, 6)
	abstand.Parent = l
	l.Parent = gui
	gui.Parent = spieler:WaitForChild("PlayerGui")
	hinweis = l
end

-- Flug hier beenden. melden = true: dem Server sagen, warum (sonst kam das Ende vom Server).
local function aufhoeren(grund: string, melden: boolean)
	local f = flug
	if not f then
		return
	end
	flug = nil
	pcall(function()
		f.schub:Destroy()
		f.lage:Destroy()
		f.anker:Destroy()
	end)
	if hinweis then
		hinweis.Visible = false
	end
	if f.wurzel.Parent and f.humanoid.Health > 0 then
		f.humanoid.AutoRotate = true
		-- sanft aufsetzen statt mit Flug-Tempo über den Boden zu rutschen
		if grund ~= "Ende" then
			f.wurzel.AssemblyLinearVelocity = f.richtung * 6 + Vector3.new(0, -wert("Sinken", 7), 0)
			Klaenge.spiele("SchirmLandung")
		end
	end
	if melden and remote then
		remote:FireServer("Ende", grund)
	end
end

local function strahl(von: Vector3, richtung: Vector3, figur: Model): RaycastResult?
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Exclude
	p.FilterDescendantsInstances = { figur }
	p.IgnoreWater = false
	return Workspace:Raycast(von, richtung, p)
end

local function schritt(dt: number)
	local f = flug
	if not f then
		return
	end
	local h, w = f.humanoid, f.wurzel
	if not w.Parent or h.Health <= 0 or f.figur ~= spieler.Character then
		aufhoeren("Ende", true)
		return
	end
	if h.SeatPart ~= nil or f.figur:GetAttribute("Ragdoll") == true then
		aufhoeren("Ende", true)
		return
	end

	-- Lenken: langsam zur Wunschrichtung drehen, dabei in die Kurve legen
	local wunsch = flach(h.MoveDirection)
	local zielNeigung = 0
	if wunsch.Magnitude > 0.1 then
		wunsch = wunsch.Unit
		local winkel = math.atan2(f.richtung:Cross(wunsch).Y, f.richtung:Dot(wunsch))
		local maxDreh = math.rad(wert("Drehen", 70)) * dt
		local dreh = math.clamp(winkel, -maxDreh, maxDreh)
		f.richtung = CFrame.Angles(0, dreh, 0):VectorToWorldSpace(f.richtung)
		f.richtung = flach(f.richtung).Unit
		zielNeigung = math.clamp(winkel / math.rad(45), -1, 1) * KURVEN_NEIGUNG
	end
	f.neigung += (zielNeigung - f.neigung) * math.min(1, dt * 4)
	f.schub.VectorVelocity = f.richtung * wert("Tempo", 36) + Vector3.new(0, -wert("Sinken", 7), 0)
	f.lage.CFrame = CFrame.lookAt(Vector3.zero, f.richtung) * CFrame.Angles(0, 0, f.neigung)

	local zeit = os.clock() - f.beginn
	if zeit < ANLAUF then
		return
	end
	if h:GetState() == Enum.HumanoidStateType.Swimming then
		aufhoeren("Wasser", true)
		return
	end
	-- Boden oder Wasser knapp unter den Füßen?
	local fussAbstand = h.HipHeight + w.Size.Y / 2
	local unten = strahl(w.Position, Vector3.new(0, -(fussAbstand + BODEN_LUFT), 0), f.figur)
	if unten then
		aufhoeren(if unten.Material == Enum.Material.Water then "Wasser" else "Landung", true)
		return
	end
	-- Vorne im Weg? Auf Rumpf- und auf Fußhöhe (dort zählt ein ansteigender Hang als Landung)
	local vorne = strahl(w.Position, f.richtung * VORNE, f.figur)
	if vorne then
		aufhoeren(if vorne.Normal.Y > 0.5 then "Landung" else "Hindernis", true)
		return
	end
	local fuss = w.Position - Vector3.new(0, fussAbstand - 0.5, 0)
	local vorneUnten = strahl(fuss, f.richtung * VORNE + Vector3.new(0, -1, 0), f.figur)
	if vorneUnten then
		local g = if vorneUnten.Material == Enum.Material.Water
			then "Wasser"
			elseif vorneUnten.Normal.Y > 0.5 then "Landung"
			else "Hindernis"
		aufhoeren(g, true)
		return
	end
	-- Festgesteckt (z. B. in einer Baumkrone)?
	if flach(w.AssemblyLinearVelocity).Magnitude < STECKEN_TEMPO then
		f.steckt += dt
		if f.steckt > STECKEN_ZEIT then
			aufhoeren("Hindernis", true)
		end
	else
		f.steckt = 0
	end
end

local function losfliegen(start: CFrame, richtung: Vector3)
	aufhoeren("Ende", false)
	local figur = spieler.Character
	local h = figur and figur:FindFirstChildOfClass("Humanoid")
	local w = figur and figur:FindFirstChild("HumanoidRootPart")
	if not (figur and h and w and w:IsA("BasePart")) or h.Health <= 0 then
		if remote then
			remote:FireServer("Ende", "Landung")
		end
		return
	end
	richtung = flach(richtung)
	richtung = if richtung.Magnitude > 0.01 then richtung.Unit else flach(w.CFrame.LookVector).Unit
	-- Die eigene Figur rechnet dieser Bildschirm: hier auch an die Startkante stellen (ohne Ruckeln)
	figur:PivotTo(start)

	local anker = Instance.new("Attachment")
	anker.Name = "GleitschirmAnker"
	anker.Parent = w
	local schub = Instance.new("LinearVelocity")
	schub.Name = "GleitschirmSchub"
	schub.Attachment0 = anker
	schub.RelativeTo = Enum.ActuatorRelativeTo.World
	schub.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	schub.MaxForce = 1e6
	schub.VectorVelocity = richtung * wert("Tempo", 36) + Vector3.new(0, -wert("Sinken", 7), 0)
	schub.Parent = w
	local lage = Instance.new("AlignOrientation")
	lage.Name = "GleitschirmLage"
	lage.Mode = Enum.OrientationAlignmentMode.OneAttachment
	lage.Attachment0 = anker
	lage.MaxTorque = 1e6
	lage.Responsiveness = 20
	lage.CFrame = CFrame.lookAt(Vector3.zero, richtung)
	lage.Parent = w
	h.AutoRotate = false

	flug = {
		figur = figur,
		humanoid = h,
		wurzel = w,
		anker = anker,
		schub = schub,
		lage = lage,
		richtung = richtung,
		neigung = 0,
		beginn = os.clock(),
		steckt = 0,
	}
	if hinweis then
		hinweis.Visible = true
	end
	Klaenge.spiele("SchirmAuf")
end

function Gleitschirm.start()
	if gestartet then
		return
	end
	gestartet = true
	local ok, fehler = pcall(baueHinweis)
	if not ok then
		warn("[Gleitschirm] Hinweis: " .. tostring(fehler))
	end
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes")
		local r = remotes:WaitForChild("Gleitschirm", 30)
		if not (r and r:IsA("RemoteEvent")) then
			return
		end
		remote = r
		r.OnClientEvent:Connect(function(art, a, b)
			if art == "Start" and typeof(a) == "CFrame" and typeof(b) == "Vector3" then
				local ok2, fehler2 = pcall(losfliegen, a, b)
				if not ok2 then
					warn("[Gleitschirm] Start: " .. tostring(fehler2))
					aufhoeren("Ende", true)
				end
			elseif art == "Ende" then
				aufhoeren(if typeof(a) == "string" then a else "Ende", false)
			end
		end)
	end)
	RunService.Heartbeat:Connect(function(dt)
		local ok2, fehler2 = pcall(schritt, dt)
		if not ok2 then
			warn("[Gleitschirm] " .. tostring(fehler2))
			aufhoeren("Landung", true)
		end
	end)
	spieler.CharacterAdded:Connect(function()
		aufhoeren("Ende", true)
	end)
end

-- Für Tests: fliegt der eigene Glibb gerade?
function Gleitschirm.fliegt(): boolean
	return flug ~= nil
end

return Gleitschirm
