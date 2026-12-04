-- Mitfahren (Bildschirm-Teil): Riesenrad-Gondeln und andere Fahrgeschäfte mit Sitzen.
-- Server: src/server/Fahrgeschaefte.luau (Einsteigen), gebaut in src/server/Zonen/Perlenbucht.luau.
--
-- Die Sitze bewegt src/client/Drehteile.luau, die Figur ist an den Sitz geschweißt und fährt mit.
-- Hier passiert nur zweierlei, solange der eigene Glibb auf einem Sitz mit Tag "Mitfahrsitz" sitzt:
--   1. Hat der Sitz das Attribut SprungBisY und ist er gerade höher, ist Springen (= Aussteigen) gesperrt.
--      Sonst würde man aus der Riesenrad-Gondel 40 Studs tief fallen.
--   2. Unten in der Mitte steht ein kleiner Hinweis, wie man aussteigt.

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Mitfahren = {}

local spieler = Players.LocalPlayer
local TAG = "Mitfahrsitz"
local AKTION = "MitfahrenKeinSprung"
local SCHRIFT = Enum.Font.FredokaOne

local hinweis: TextLabel? = nil
local gesperrt = false
local gestartet = false

local function meinHumanoid(): Humanoid?
	local character = spieler.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

-- Der Sitz mit Tag "Mitfahrsitz", auf dem der eigene Glibb gerade sitzt (sonst nil)
local function meinSitz(): BasePart?
	local h = meinHumanoid()
	local sitz = h and h.SeatPart
	if sitz and CollectionService:HasTag(sitz, TAG) then
		return sitz
	end
	return nil
end

local function sperren(an: boolean)
	if an == gesperrt then
		return
	end
	gesperrt = an
	if an then
		ContextActionService:BindActionAtPriority(AKTION, function()
			return Enum.ContextActionResult.Sink
		end, false, Enum.ContextActionPriority.High.Value + 10, Enum.KeyCode.Space, Enum.KeyCode.ButtonA)
	else
		ContextActionService:UnbindAction(AKTION)
	end
end

local function baueHinweis()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Mitfahren"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.DisplayOrder = 5
	local l = Instance.new("TextLabel")
	l.Name = "Hinweis"
	l.AnchorPoint = Vector2.new(0.5, 1)
	l.Position = UDim2.new(0.5, 0, 1, -24)
	l.Size = UDim2.fromOffset(380, 40)
	l.BackgroundColor3 = Color3.fromRGB(255, 250, 236)
	l.BackgroundTransparency = 0.1
	l.TextColor3 = Color3.fromRGB(52, 58, 92)
	l.Font = SCHRIFT
	l.TextScaled = true
	l.Visible = false
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0, 14)
	ecke.Parent = l
	local rand = Instance.new("UIStroke")
	rand.Color = Color3.fromRGB(240, 150, 190)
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

-- Darf man von diesem Sitz gerade abspringen?
local function sprungErlaubt(sitz: BasePart): boolean
	local bis = sitz:GetAttribute("SprungBisY")
	return type(bis) ~= "number" or sitz.Position.Y <= bis
end

local function pruefe()
	local sitz = meinSitz()
	local sperre = sitz ~= nil and not sprungErlaubt(sitz)
	sperren(sperre)
	if sperre then
		-- auch den Sprung-Knopf auf Handy/Tablet abfangen (der setzt Humanoid.Jump direkt)
		local h = meinHumanoid()
		if h and h.Jump then
			h.Jump = false
		end
	end
	local l = hinweis
	if l then
		if sitz then
			l.Text = if sperre then "Aussteigen geht unten am Podest" else "Springen = Aussteigen"
			l.Visible = true
		else
			l.Visible = false
		end
	end
end

function Mitfahren.start()
	if gestartet then
		return
	end
	gestartet = true
	local ok, fehler = pcall(baueHinweis)
	if not ok then
		warn("[Mitfahren] Hinweis: " .. tostring(fehler))
	end
	-- vor der Physik prüfen, damit ein gedrückter Sprung gar nicht erst ankommt
	RunService.Stepped:Connect(function()
		local ok2, fehler2 = pcall(pruefe)
		if not ok2 then
			warn("[Mitfahren] " .. tostring(fehler2))
		end
	end)
end

return Mitfahren
