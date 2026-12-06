-- LocalScript in ReplicatedFirst: Kommt man über eine Fähre an (Teleport aus der Lobby ins Spiel oder
-- zurück), bringt Roblox den Fahrt-Bildschirm mit (LobbyUi gibt ihn an TeleportService:SetTeleportGui).
-- Dieses Skript zeigt ihn weiter, bis das Spiel geladen und die eigene Figur da ist (höchstens 20 s),
-- und blendet ihn dann sanft aus. Ohne ankommenden Bildschirm tut es nichts.

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local HOECHSTENS = 20 -- so lange warten wir höchstens auf Spiel und Figur (Sekunden)

local ok, bildschirm = pcall(function()
	return TeleportService:GetArrivingTeleportGui()
end)
if not ok or typeof(bildschirm) ~= "Instance" or not bildschirm:IsA("ScreenGui") then
	return -- normaler Spielstart: nichts zu tun
end
local gui = bildschirm :: ScreenGui

-- Transparenz wie in LobbyUi: Jedes Teil hat seine "volle" Transparenz als Attribut (a = 1: ganz sichtbar)
local function setzeDeckkraft(a: number)
	local liste = gui:GetDescendants()
	local function mix(basis: any): number
		local b = if typeof(basis) == "number" then basis else 0
		return 1 - (1 - b) * a
	end
	for _, o in liste do
		local hg = o:GetAttribute("BasisHg")
		if hg ~= nil then
			(o :: any).BackgroundTransparency = mix(hg)
			local tx = o:GetAttribute("BasisText")
			if tx ~= nil then
				(o :: any).TextTransparency = mix(tx);
				(o :: any).TextStrokeTransparency = mix(o:GetAttribute("BasisKontur"))
			end
		else
			local rand = o:GetAttribute("BasisRand")
			if rand ~= nil then
				(o :: any).Transparency = mix(rand)
			end
		end
	end
end

pcall(function()
	ReplicatedFirst:RemoveDefaultLoadingScreen()
end)
gui.Name = "JellyAnkunft"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 100
gui.Enabled = true
-- Falls der Bildschirm mitten im Einblenden mitgenommen wurde: ganz deckend zeigen
pcall(setzeDeckkraft, 1)

local spieler = Players.LocalPlayer
local playerGui = spieler:WaitForChild("PlayerGui", 10)
if not playerGui then
	gui:Destroy()
	return
end
gui.Parent = playerGui

-- Etwas Leben: Tropfen wippt, Wellen schaukeln, Punkte hüpfen (Namen wie in LobbyUi)
local tropfen = gui:FindFirstChild("Tropfen", true)
local wellen = {}
for i = 1, 3 do
	local w = gui:FindFirstChild("Welle" .. i, true)
	if w and w:IsA("GuiObject") then
		wellen[i] = { teil = w, y = w.Position.Y.Scale }
	end
end
local punkte = {}
for i = 1, 3 do
	local p = gui:FindFirstChild("Punkt" .. i, true)
	if p and p:IsA("GuiObject") then
		punkte[i] = { teil = p, x = p.Position.X.Offset, y = p.Position.Y.Offset }
	end
end
local tropfenX, tropfenY = 0, 0
if tropfen and tropfen:IsA("GuiObject") then
	tropfenX, tropfenY = tropfen.Position.X.Offset, tropfen.Position.Y.Offset
end
local start = os.clock()
local animation = RunService.RenderStepped:Connect(function()
	local t = os.clock() - start
	pcall(function()
		if tropfen and tropfen:IsA("GuiObject") then
			tropfen.Position = UDim2.fromOffset(tropfenX, tropfenY - 10 * math.sin(t * 2.6))
			tropfen.Rotation = math.sin(t * 2.2) * 5
		end
		for i, w in wellen do
			w.teil.Position = UDim2.fromScale(-0.1 + 0.035 * math.sin(t * (0.7 + 0.2 * i) + i * 1.7), w.y)
		end
		for i, p in punkte do
			local hupf = math.max(0, math.sin(t * 6 - i * 0.8))
			p.teil.Position = UDim2.fromOffset(p.x, p.y - 12 * hupf)
		end
	end)
end)

-- Warten, bis das Spiel geladen und die eigene Figur da ist
local function figurDa(): boolean
	local figur = spieler.Character
	return figur ~= nil and figur:FindFirstChild("HumanoidRootPart") ~= nil
end
while os.clock() - start < HOECHSTENS do
	if game:IsLoaded() and figurDa() then
		break
	end
	task.wait(0.1)
end
task.wait(0.4) -- kurz durchatmen, damit die Welt um die Figur schon steht

-- Sanft ausblenden und aufräumen
local ausStart = os.clock()
while true do
	local k = math.clamp((os.clock() - ausStart) / 0.7, 0, 1)
	pcall(setzeDeckkraft, 1 - k * k * (3 - 2 * k))
	if k >= 1 then
		break
	end
	task.wait(1 / 60)
end
animation:Disconnect()
gui:Destroy()
