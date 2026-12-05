-- Rennen (Client): schaltet die Start-Ampel der Rennbahn und zeigt dem Fahrer Countdown, Stoppuhr und Ergebnis.
--
-- Der Server (Server/Rennen.luau) schreibt den Zustand als Attribute an ReplicatedStorage.RennbahnZustand:
-- Phase, AmpelAn, GruenUm (Server-Zeiten), Bahn1..4 (Status) und Name1..4. Jeder Client schaltet die Lampen
-- (Tag "RennLicht", Attribute Bahn, Lampe, Farbe) zur selben Server-Zeit: Grün kommt bei allen gleichzeitig,
-- egal wie langsam die Leitung ist.
-- Am eigenen Spieler: RennBahn (Bahn-Nummer, solange er mitfährt) und RennStart (Server-Zeit an der Startlinie).
-- Das Ergebnis kommt über das Remote "Rennen" ({ art = "ergebnis", ... }).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rennbahn = require(Shared:WaitForChild("Rennbahn"))
local Klaenge = require(script.Parent.Klaenge)

local Rennen = {}

local R = Rennbahn
local spieler = Players.LocalPlayer
local SICHTWEITE = 450 -- so nah muss die Kamera an der Ampel sein, damit wir Lampen schalten
local HOERWEITE = 140 -- Zuschauer so nah an der Ampel hören die Töne
local ERGEBNIS_DAUER = 8
local AMPEL_POS = Vector3.new(R.AMPEL_X, R.OBEN + 10, (R.STREIFEN.z0 + R.STREIFEN.z1) / 2)

local SCHRIFT = Enum.Font.FredokaOne
local FARBE = {
	Tinte = Color3.fromRGB(62, 70, 118),
	Weiss = Color3.fromRGB(255, 255, 255),
	Creme = Color3.fromRGB(255, 251, 243),
	Rosa = Color3.fromRGB(255, 160, 190),
	Gelb = Color3.fromRGB(255, 196, 60),
	Gruen = Color3.fromRGB(90, 200, 120),
	Rot = Color3.fromRGB(240, 90, 100),
	Aus = Color3.fromRGB(120, 116, 140),
	Blau = Color3.fromRGB(110, 170, 250),
}

local zustand: Instance? = nil
local lampen: { BasePart } = {}
local gui: ScreenGui? = nil
local tafel: Frame? = nil
local titel: TextLabel? = nil
local unter: TextLabel? = nil
local kreise: { Frame } = {}
local karte: Frame? = nil
local karteText: TextLabel? = nil
local karteTitel: TextLabel? = nil
local karteBis = 0
local letzterTon = "" -- welcher Ampel-Ton zuletzt gespielt wurde (je Rennen)

----------------------------------------------------------------------
-- Zustand lesen
----------------------------------------------------------------------

local function attr(name: string): any
	local z = zustand
	return z and z:GetAttribute(name)
end

local function serverJetzt(): number
	return Workspace:GetServerTimeNow()
end

-- Sind Kamera oder eigener Glibb höchstens so weit von der Ampel weg?
local function nahAnDerAmpel(weite: number): boolean
	local kamera = Workspace.CurrentCamera
	if kamera and (kamera.CFrame.Position - AMPEL_POS).Magnitude <= weite then
		return true
	end
	local figur = spieler.Character
	local wurzel = figur and figur:FindFirstChild("HumanoidRootPart")
	return wurzel ~= nil and wurzel:IsA("BasePart") and (wurzel.Position - AMPEL_POS).Magnitude <= weite
end

-- Welche Lampe einer Bahn leuchtet gerade?
local function lampeAn(lampe: string, bahn: number, jetzt: number): boolean
	local phase = attr("Phase")
	local status = attr("Bahn" .. bahn)
	if not status or phase == "Frei" then
		return false
	end
	local gruen = attr("GruenUm") or 0
	local ampelLaeuft = phase == "Ampel" or phase == "Rennen"
	if lampe == "Rot" then
		return status == "fruehstart"
	elseif lampe == "Bereit" then
		return status == "bereit" or (ampelLaeuft and jetzt < gruen)
	elseif lampe == "Gruen" then
		return ampelLaeuft and jetzt >= gruen and status ~= "fruehstart" and status ~= "raus"
	end
	local nummer = tonumber(string.sub(lampe, 5))
	if nummer and ampelLaeuft and status ~= "fruehstart" then
		return jetzt >= gruen - R.gelbVorGruen(nummer) and jetzt < gruen
	end
	return false
end

----------------------------------------------------------------------
-- Ampel in der Welt
----------------------------------------------------------------------

local function lampenSchalten(jetzt: number)
	for _, p in lampen do
		if not p.Parent then
			continue
		end
		local bahn = p:GetAttribute("Bahn")
		local name = p:GetAttribute("Lampe")
		local farbe = p:GetAttribute("Farbe")
		if type(bahn) ~= "number" or type(name) ~= "string" or typeof(farbe) ~= "Color3" then
			continue
		end
		local an = lampeAn(name, bahn, jetzt)
		local soll = if an then farbe else farbe:Lerp(Color3.fromRGB(56, 58, 78), 0.75)
		if p.Color ~= soll then
			p.Color = soll
			p.Material = if an then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end
end

-- Piep bei jedem Gelb, hoher Ton bei Grün (für Fahrer und Zuschauer in der Nähe)
local function toene(jetzt: number)
	local phase = attr("Phase")
	if phase ~= "Ampel" and phase ~= "Rennen" then
		letzterTon = ""
		return
	end
	local gruen = attr("GruenUm") or 0
	local ton = ""
	if jetzt >= gruen then
		ton = "Gruen"
	else
		for k = 3, 1, -1 do
			if jetzt >= gruen - R.gelbVorGruen(k) then
				ton = "Gelb" .. k
				break
			end
		end
	end
	if ton == "" or ton == letzterTon then
		return
	end
	local vorher = letzterTon
	letzterTon = ton
	if vorher == "" and ton == "Gruen" and jetzt - gruen > 0.5 then
		return -- erst nach Grün angekommen: kein verspäteter Ton
	end
	if spieler:GetAttribute("RennBahn") ~= nil or nahAnDerAmpel(HOERWEITE) then
		Klaenge.spiele(if ton == "Gruen" then "AmpelLos" else "AmpelPiep")
	end
end

----------------------------------------------------------------------
-- Anzeige für den Fahrer
----------------------------------------------------------------------

local function neu(klasse: string, props: { [string]: any }, eltern: Instance?): any
	local o = Instance.new(klasse)
	for k, v in props do
		(o :: any)[k] = v
	end
	if eltern then
		o.Parent = eltern
	end
	return o
end

local function ecken(g: GuiObject, r: number?)
	neu("UICorner", { CornerRadius = if r then UDim.new(0, r) else UDim.new(1, 0) }, g)
end

local function baueAnzeige()
	local g = neu("ScreenGui", {
		Name = "JellyRennen",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
	}, spieler:WaitForChild("PlayerGui"))
	gui = g
	-- Tafel oben in der Mitte: Titel, kleine Ampel, Unterzeile
	local t = neu("Frame", {
		Name = "Rennanzeige",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 96),
		Size = UDim2.fromOffset(340, 118),
		BackgroundColor3 = FARBE.Creme,
		BackgroundTransparency = 0.06,
		Visible = false,
	}, g)
	ecken(t, 22)
	neu("UIStroke", { Color = FARBE.Weiss, Thickness = 3 }, t)
	tafel = t
	titel = neu("TextLabel", {
		Name = "Titel",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -24, 0, 40),
		Font = SCHRIFT,
		TextScaled = true,
		TextColor3 = FARBE.Tinte,
		Text = "",
	}, t)
	local reihe = neu("Frame", {
		Name = "Ampel",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 50),
		Size = UDim2.fromOffset(4 * 34 + 3 * 10, 34),
	}, t)
	for k = 1, 4 do
		local kreis = neu("Frame", {
			Name = if k == 4 then "Gruen" else "Gelb" .. k,
			Position = UDim2.fromOffset((k - 1) * 44, 0),
			Size = UDim2.fromOffset(34, 34),
			BackgroundColor3 = FARBE.Aus,
		}, reihe)
		ecken(kreis)
		neu("UIStroke", { Color = FARBE.Tinte, Thickness = 2 }, kreis)
		kreise[k] = kreis
	end
	unter = neu("TextLabel", {
		Name = "Unterzeile",
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 12, 1, -32),
		Size = UDim2.new(1, -24, 0, 26),
		Font = SCHRIFT,
		TextScaled = true,
		TextColor3 = FARBE.Tinte,
		Text = "",
	}, t)

	-- Ergebnis-Karte (etwas tiefer, bleibt ein paar Sekunden)
	local k = neu("Frame", {
		Name = "Ergebnis",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 96),
		Size = UDim2.fromOffset(360, 176),
		BackgroundColor3 = FARBE.Creme,
		BackgroundTransparency = 0.04,
		Visible = false,
	}, g)
	ecken(k, 22)
	neu("UIStroke", { Color = FARBE.Rosa, Thickness = 4 }, k)
	karte = k
	karteTitel = neu("TextLabel", {
		Name = "Titel",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 42),
		Font = SCHRIFT,
		TextScaled = true,
		TextColor3 = FARBE.Tinte,
		Text = "",
	}, k)
	karteText = neu("TextLabel", {
		Name = "Text",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(16, 54),
		Size = UDim2.new(1, -32, 1, -62),
		Font = SCHRIFT,
		TextSize = 20,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = FARBE.Tinte,
		Text = "",
	}, k)
end

local function kreiseSetzen(jetzt: number, gruen: number, fruehstart: boolean)
	for k = 1, 4 do
		local farbe = FARBE.Aus
		if fruehstart then
			farbe = FARBE.Rot
		elseif k == 4 then
			if jetzt >= gruen then
				farbe = FARBE.Gruen
			end
		elseif jetzt >= gruen - R.gelbVorGruen(k) and jetzt < gruen then
			farbe = FARBE.Gelb
		end
		if kreise[k] then
			kreise[k].BackgroundColor3 = farbe
		end
	end
end

local function anzeigeSchritt(jetzt: number)
	local t, ti, u = tafel, titel, unter
	if not t or not ti or not u then
		return
	end
	local k = karte
	if k then
		k.Visible = os.clock() < karteBis
	end
	local bahn = spieler:GetAttribute("RennBahn")
	if type(bahn) ~= "number" or (k and k.Visible) then
		t.Visible = false
		return
	end
	t.Visible = true
	local phase = attr("Phase")
	local status = attr("Bahn" .. bahn)
	local gruen = attr("GruenUm") or 0
	kreiseSetzen(jetzt, gruen, status == "fruehstart")
	if phase == "Sammeln" or phase == "Frei" then
		local rest = math.max(0, math.ceil((attr("SammelnBis") or jetzt) - jetzt))
		ti.Text = "Bahn " .. bahn .. ": bereit!"
		u.Text = string.format("Gleich geht's los (%d) – Gegner können noch kommen", rest)
		kreiseSetzen(jetzt, math.huge, false)
	elseif status == "fruehstart" then
		ti.Text = "Frühstart!"
		u.Text = "Zu früh über die Startlinie"
	elseif phase == "Ampel" or (phase == "Rennen" and jetzt < gruen) then
		ti.Text = "Achtung ..."
		u.Text = "Bei Grün Vollgas!"
	elseif status == "bereit" then
		ti.Text = "LOS!"
		u.Text = "Vollgas!"
	else
		local start = spieler:GetAttribute("RennStart")
		if type(start) == "number" then
			ti.Text = R.zeitText(math.max(0, jetzt - start))
			u.Text = string.format("Reaktion %s", R.zeitText(start - gruen))
		end
	end
end

local function ergebnisZeigen(d: { [string]: any })
	local kt, kx = karteTitel, karteText
	if not kt or not kx then
		return
	end
	local zeilen = {}
	if d.status == "ziel" then
		if d.sieger then
			kt.Text = "🏆 Gewonnen!"
		elseif type(d.von) == "number" and d.von >= 2 and type(d.platz) == "number" then
			kt.Text = string.format("%d. Platz", d.platz)
		else
			kt.Text = "🏁 Im Ziel!"
		end
		table.insert(zeilen, string.format("Zeit %s  ·  %s km/h", R.zeitText(d.zeit), tostring(d.kmh or "–")))
		table.insert(zeilen, string.format("Reaktion %s  ·  %s", R.zeitText(d.reaktion), tostring(d.auto or "")))
		if d.neueBest then
			table.insert(zeilen, "⭐ Neue Bestzeit mit diesem Auto!")
		elseif type(d.alteBest) == "number" then
			table.insert(zeilen, "Deine Bestzeit: " .. R.zeitText(d.alteBest))
		end
		if type(d.perlen) == "number" and d.perlen > 0 then
			table.insert(zeilen, string.format("+%d Perlen", d.perlen))
		end
	elseif d.status == "fruehstart" then
		kt.Text = "🔴 Frühstart!"
		table.insert(zeilen, "Du bist vor Grün losgefahren.")
		table.insert(zeilen, "Warte auf das grüne Licht und versuch's nochmal!")
	else
		kt.Text = "Raus!"
		local grund = if type(d.grund) == "string" then d.grund else "nicht ins Ziel gekommen"
		table.insert(zeilen, "Grund: " .. grund)
		table.insert(zeilen, "Fahr zurück in eine Startbox für die nächste Runde.")
	end
	kx.Text = table.concat(zeilen, "\n")
	karteBis = os.clock() + ERGEBNIS_DAUER
	if karte then
		karte.Visible = true
	end
	if tafel then
		tafel.Visible = false
	end
	if d.sieger or d.neueBest then
		Klaenge.spiele("Bonus")
	elseif d.status ~= "ziel" then
		Klaenge.spiele("Nein")
	end
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

local function lampeDazu(p: Instance)
	if p:IsA("BasePart") and not table.find(lampen, p) then
		table.insert(lampen, p)
	end
end

local function lampeWeg(p: Instance)
	local i = table.find(lampen, p :: any)
	if i then
		table.remove(lampen, i)
	end
end

function Rennen.start()
	local ok, fehler = pcall(baueAnzeige)
	if not ok then
		warn("[Rennen] Anzeige: " .. tostring(fehler))
	end
	for _, p in CollectionService:GetTagged("RennLicht") do
		lampeDazu(p)
	end
	CollectionService:GetInstanceAddedSignal("RennLicht"):Connect(lampeDazu)
	CollectionService:GetInstanceRemovedSignal("RennLicht"):Connect(lampeWeg)

	-- nicht hier warten: die anderen Systeme starten erst nach uns
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes", 60)
		local remote = remotes and remotes:WaitForChild("Rennen", 30)
		if remote and remote:IsA("RemoteEvent") then
			remote.OnClientEvent:Connect(function(d)
				if type(d) == "table" and d.art == "ergebnis" then
					local okE, fehlerE = pcall(ergebnisZeigen, d)
					if not okE then
						warn("[Rennen] Ergebnis: " .. tostring(fehlerE))
					end
				end
			end)
		end
	end)
	task.spawn(function()
		zustand = ReplicatedStorage:WaitForChild("RennbahnZustand", 60)
	end)

	RunService.RenderStepped:Connect(function()
		if not zustand then
			return
		end
		local jetzt = serverJetzt()
		if #lampen > 0 and (nahAnDerAmpel(SICHTWEITE) or spieler:GetAttribute("RennBahn") ~= nil) then
			pcall(lampenSchalten, jetzt)
		end
		pcall(toene, jetzt)
		pcall(anzeigeSchritt, jetzt)
	end)
end

return Rennen
