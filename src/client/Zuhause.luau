-- Zuhause: runder Knopf "🏠" oben rechts neben dem Shop-Knopf (Server: src/server/Zuhause.luau).
-- Ein Tipp startet die Navigation zum eigenen Grundstück in der Glibbwiese (Spieler-Attribut ZuhausePos).
-- Läuft die Navigation schon dorthin, beendet ein zweiter Tipp sie. Ohne Grundstück ist der Knopf weg.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Klaenge = require(script.Parent.Klaenge)
local Navi = require(script.Parent.Navi)

local Zuhause = {}

local spieler = Players.LocalPlayer
local RAND = 16 -- wie Hud.luau
local SHOP_BREITE = 150 -- Shop-Knopf (Hud.luau)
local GROESSE = 52
local ZIEL_NAME = "Mein Zuhause"

local knopf: TextButton? = nil
local skala: UIScale? = nil

local function skalaWert(): number
	local kamera = Workspace.CurrentCamera
	local vp = if kamera then kamera.ViewportSize else Vector2.new(1280, 720)
	return math.clamp(math.min(vp.X / 1100, vp.Y / 640), 0.6, 1)
end

-- Der Knopf liegt links neben dem Shop-Knopf. Der ist mit UIScale verkleinert, darum mitrechnen.
local function platzieren()
	local k, s = knopf, skala
	if not k or not s then
		return
	end
	local w = skalaWert()
	s.Scale = w
	k.Position = UDim2.new(1, -RAND - math.floor((SHOP_BREITE + 10) * w + 0.5), 0, RAND)
end

local function istUnserZiel(): boolean
	local ok, ziel = pcall(Navi.ziel)
	return ok and typeof(ziel) == "table" and ziel.name == ZIEL_NAME
end

local function gedrueckt()
	local pos = spieler:GetAttribute("ZuhausePos")
	if typeof(pos) ~= "Vector3" then
		return
	end
	Klaenge.spiele("Klick")
	if istUnserZiel() then
		pcall(Navi.beende, "abgebrochen")
		return
	end
	pcall(Navi.setzeZiel, { art = "Punkt", name = ZIEL_NAME, symbol = "🏠", x = pos.X, z = pos.Z })
	if skala then
		local w = skalaWert()
		skala.Scale = w * 1.15
		TweenService:Create(skala, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = w }):Play()
	end
end

local function aktualisiere()
	if knopf then
		knopf.Visible = typeof(spieler:GetAttribute("ZuhausePos")) == "Vector3"
	end
end

function Zuhause.start()
	local playerGui = spieler:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "JellyZuhause"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	local k = Instance.new("TextButton")
	k.Name = "NachHause"
	k.AnchorPoint = Vector2.new(1, 0)
	k.Size = UDim2.fromOffset(GROESSE, GROESSE)
	k.BackgroundColor3 = Color3.fromRGB(200, 244, 224)
	k.BorderSizePixel = 0
	k.AutoButtonColor = true
	k.Font = Enum.Font.FredokaOne
	k.TextScaled = true
	k.Text = "🏠"
	k.Visible = false
	k.Parent = gui
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0, 18)
	ecke.Parent = k
	local rand = Instance.new("UIStroke")
	rand.Color = Color3.fromRGB(255, 255, 255)
	rand.Thickness = 3
	pcall(function()
		rand.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	end)
	rand.Parent = k
	local polster = Instance.new("UIPadding")
	for _, seite in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(polster :: any)[seite] = UDim.new(0, 9)
	end
	polster.Parent = k
	skala = Instance.new("UIScale")
	skala.Parent = k
	knopf = k
	k.Activated:Connect(gedrueckt)

	platzieren()
	local kamera = Workspace.CurrentCamera
	if kamera then
		kamera:GetPropertyChangedSignal("ViewportSize"):Connect(platzieren)
	end
	spieler:GetAttributeChangedSignal("ZuhausePos"):Connect(aktualisiere)
	aktualisiere()
end

return Zuhause
