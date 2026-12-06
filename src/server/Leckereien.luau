-- Leckereien gegen Perlen: Cocktailbar an der Strandbar der Palmeninsel und Eisdiele "Glibberino" am Strand.
--
-- Die Stände selbst bauen Zonen/Inseln.luau (Strandbar mit Cocktailkarte, Tag "Cocktailbar") und
-- Zonen/Perlenbucht.luau (Eisdiele mit Eiskarte, Tag "Eisdiele"), jeweils mit dem Attribut Basis
-- (Boden-Lage, vorne = -Z). Dieses Modul stellt dazu:
--   * an der Cocktailbar einen Barkeeper-Glibb (orange, mit Strohhut und Fliege) und einen Shaker,
--   * den Prompt an der Theke: der Server schickt die Karte an den Bildschirm (Remote "Leckerei",
--     "Karte", ladenId), der Spieler wählt (Remote "Leckerei", "Bestellen", ladenId, id).
-- Bestellen kostet Perlen (Config.Cocktails.Karte bzw. Config.Eis.Karte). Dann hält der Glibb das Glas bzw.
-- die Eistüte (der Pegel sinkt, die Kugeln werden weniger) und hat eine Weile einen Effekt, den alle sehen.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Jobs = require(script.Parent.Jobs)
local PlayerData = require(script.Parent.PlayerData)

local Leckereien = {}

local ABSTAND = 14 -- so nah muss man an der Theke stehen
local ANFRAGE_PAUSE = 1
local MIX_ZEIT = 1.3 -- Sekunden Shaker schütteln
local BARKEEPER_FARBE = Color3.fromRGB(255, 160, 90)
local PARTIKEL_RAUCH = "rbxasset://textures/particles/smoke_main.dds"
local PARTIKEL_FUNKEN = "rbxasset://textures/particles/sparkles_main.dds"

-- Die Stände. theke = Lage der Theke relativ zu Basis; config = Abschnitt in Config.
type Laden = {
	id: string,
	config: string,
	aktion: string,
	person: string,
	theke: CFrame,
	ding: string,
	fertig: string,
	weg: string,
}
local LAEDEN: { Laden } = {
	{
		id = "Cocktailbar",
		config = "Cocktails",
		aktion = "Saft-Cocktail bestellen",
		person = "Barkeeper Lulu",
		theke = CFrame.new(0, 3.7, -3.7),
		ding = "Cocktailglas",
		fertig = "🍹 Fruchtig! %s: %s für %d Sekunden.",
		weg = "Ausgetrunken! Der Effekt hält noch eine Weile.",
	},
	{
		id = "Eisdiele",
		config = "Eis",
		aktion = "Eis kaufen",
		person = "Eisdiele Glibberino",
		theke = CFrame.new(0, 2.2, -1.4),
		ding = "Eistuete",
		fertig = "🍦 Lecker! %s (%s). Die Eiskristalle glitzern %d Sekunden.",
		weg = "Aufgegessen! Die Eiskristalle glitzern noch eine Weile.",
	},
}

type Bar = {
	laden: Laden,
	model: Model,
	basis: CFrame,
	theke: Vector3,
	shaker: BasePart?,
	keeper: Model?,
	beschaeftigt: boolean,
}
type Gast = { glas: Model?, fuss: CFrame, effekt: { Instance }, bis: number, nummer: number }

local bars: { Bar } = {}
local gaeste: { [Player]: Gast } = {}
local letzteAnfrage: { [Player]: number } = {}
local remote: RemoteEvent? = nil
local glibbModul: any = nil
local gestartet = false

local function jetzt(): number
	return Workspace:GetServerTimeNow()
end

local function karte(laden: Laden): { any }
	local c = (Config :: any)[laden.config]
	return if type(c) == "table" and type(c.Karte) == "table" then c.Karte else {}
end

local function wert(laden: Laden, name: string, standard: number): number
	local c = (Config :: any)[laden.config]
	local w = if type(c) == "table" then c[name] else nil
	return if type(w) == "number" and w == w then w else standard
end

local function eintrag(laden: Laden, id: any): any
	for _, k in karte(laden) do
		if k.id == id then
			return k
		end
	end
	return nil
end

local function ladenMit(id: any): Laden?
	for _, l in LAEDEN do
		if l.id == id then
			return l
		end
	end
	return nil
end

local function teil(eltern: Instance, name: string, groesse: Vector3, cf: CFrame, farbe: Color3, form: string?): Part
	local p = Instance.new("Part")
	p.Name = name
	if form == "Zylinder" then
		p.Shape = Enum.PartType.Cylinder
	elseif form == "Ball" then
		p.Shape = Enum.PartType.Ball
	end
	p.Size = groesse
	p.CFrame = cf
	p.Color = farbe
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = eltern
	return p
end

-- Abschnitt: Barkeeper ---------------------------------------------------------------------------

-- Sprechblase über dem Barkeeper (verschwindet nach ein paar Sekunden)
local function sagen(bar: Bar, text: string)
	local keeper = bar.keeper
	local kopf = keeper and keeper:FindFirstChild("Head")
	if not kopf then
		return
	end
	local alt = kopf:FindFirstChild("Sprechblase")
	if alt then
		alt:Destroy()
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "Sprechblase"
	gui.Size = UDim2.fromOffset(220, 54)
	gui.StudsOffset = Vector3.new(0, 3.4, 0)
	gui.MaxDistance = 60
	gui.AlwaysOnTop = false
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	l.TextColor3 = Color3.fromRGB(50, 50, 60)
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.Text = text
	l.Parent = gui
	local ecke = Instance.new("UICorner")
	ecke.CornerRadius = UDim.new(0, 14)
	ecke.Parent = l
	gui.Parent = kopf
	task.delay(3.5, function()
		if gui.Parent then
			gui:Destroy()
		end
	end)
end

local function baueBarkeeper(bar: Bar)
	local ok, figur = pcall(function()
		local d = Instance.new("HumanoidDescription")
		for _, f in { "HeadColor", "TorsoColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor" } do
			(d :: any)[f] = BARKEEPER_FARBE
		end
		d.HeightScale = 0.95
		d.BodyTypeScale = 0
		d.ProportionScale = 0
		return Players:CreateHumanoidModelFromDescription(d, Enum.HumanoidRigType.R15)
	end)
	if not ok or typeof(figur) ~= "Instance" or not figur:IsA("Model") then
		warn("[Leckereien] Barkeeper konnte nicht gebaut werden: " .. tostring(figur))
		return
	end
	local keeper = figur :: Model
	keeper.Name = "Barkeeper"
	local humanoid = keeper:FindFirstChildOfClass("Humanoid")
	local wurzel = keeper:FindFirstChild("HumanoidRootPart")
	if not (humanoid and wurzel and wurzel:IsA("BasePart")) then
		keeper:Destroy()
		return
	end
	humanoid.DisplayName = "Barkeeper Lulu"
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	humanoid.NameDisplayDistance = 40
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	keeper.PrimaryPart = wurzel
	wurzel.Anchored = true
	-- hinter der Theke (Theke bei z -3.6), Blick nach vorne
	local bodenAbstand = humanoid.HipHeight + wurzel.Size.Y / 2
	keeper:PivotTo(bar.basis * CFrame.new(0, bodenAbstand, -1.6))
	for _, t in keeper:GetDescendants() do
		if t:IsA("BasePart") then
			t.CanTouch = false
		end
	end
	keeper.Parent = bar.model
	bar.keeper = keeper
	if glibbModul and glibbModul.verwandle then
		local ok2, fehler = pcall(glibbModul.verwandle, keeper, BARKEEPER_FARBE)
		if not ok2 then
			warn("[Leckereien] Glibb: " .. tostring(fehler))
		end
	end
	-- Strohhut und Fliege: an die Gelee-Hülle angepasst (Maße aus der fertigen Figur)
	local lage, groesse = keeper:GetBoundingBox()
	local oben = (wurzel.CFrame:PointToObjectSpace(lage * Vector3.new(0, groesse.Y / 2, 0))).Y
	local deko = Instance.new("Model")
	deko.Name = "Barkeeper-Deko"
	local function anheften(p: BasePart, versatz: CFrame)
		p.Anchored = false
		p.Massless = true
		p.CFrame = wurzel.CFrame * versatz
		local w = Instance.new("Weld")
		w.Part0 = wurzel
		w.Part1 = p
		w.C0 = versatz
		w.Parent = p
	end
	local hutFarbe = Color3.fromRGB(236, 206, 130)
	anheften(
		teil(deko, "Hutkrempe", Vector3.new(0.18, 3.6, 3.6), CFrame.new(), hutFarbe, "Zylinder"),
		CFrame.new(0, oben - 0.35, 0) * CFrame.Angles(0, 0, math.pi / 2)
	)
	anheften(
		teil(deko, "Hutkopf", Vector3.new(0.9, 1.9, 1.9), CFrame.new(), hutFarbe, "Zylinder"),
		CFrame.new(0, oben + 0.05, 0) * CFrame.Angles(0, 0, math.pi / 2)
	)
	anheften(
		teil(deko, "Hutband", Vector3.new(0.3, 1.95, 1.95), CFrame.new(), Color3.fromRGB(230, 80, 120), "Zylinder"),
		CFrame.new(0, oben - 0.15, 0) * CFrame.Angles(0, 0, math.pi / 2)
	)
	local vorne = -groesse.Z / 2 * 0.92
	for _, s in { -1, 1 } do
		anheften(
			teil(deko, "Fliege", Vector3.new(0.6, 0.45, 0.2), CFrame.new(), Color3.fromRGB(200, 40, 60)),
			CFrame.new(s * 0.3, oben - 2.3, vorne) * CFrame.Angles(0, 0, s * math.rad(12))
		)
	end
	anheften(
		teil(deko, "FliegeKnoten", Vector3.new(0.25, 0.25, 0.25), CFrame.new(), Color3.fromRGB(160, 30, 50), "Ball"),
		CFrame.new(0, oben - 2.3, vorne - 0.05)
	)
	deko.Parent = keeper
end

-- Abschnitt: Bar ----------------------------------------------------------------------------------

local function neueBar(model: Instance, laden: Laden)
	if not model:IsA("Model") then
		return
	end
	local basis = model:GetAttribute("Basis")
	if typeof(basis) ~= "CFrame" then
		return
	end
	local bar: Bar = {
		laden = laden,
		model = model,
		basis = basis,
		theke = (basis * laden.theke).Position,
		shaker = nil,
		keeper = nil,
		beschaeftigt = false,
	}
	table.insert(bars, bar)
	local platte = model:FindFirstChild("Thekenplatte") or model:FindFirstChild("Theke")
	if platte and platte:IsA("BasePart") then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "LeckereiPrompt"
		prompt.ActionText = laden.aktion
		prompt.ObjectText = laden.person
		prompt.HoldDuration = 0.3
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = platte
		prompt.Triggered:Connect(function(player)
			if remote and Jobs.nahGenug(player, bar.theke, ABSTAND) then
				pcall(remote.FireClient, remote, player, "Karte", laden.id)
			end
		end)
	end
	if laden.id ~= "Cocktailbar" then
		return
	end
	bar.shaker = teil(
		model,
		"Shaker",
		Vector3.new(1.1, 0.55, 0.55),
		basis * CFrame.new(1.8, 4.3, -3.4) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(200, 204, 214),
		"Zylinder"
	)
	task.spawn(baueBarkeeper, bar)
end

-- Abschnitt: Glas und Effekt -----------------------------------------------------------------------

local function aufraeumen(g: Gast)
	if g.glas then
		g.glas:Destroy()
		g.glas = nil
	end
	for _, e in g.effekt do
		e:Destroy()
	end
	table.clear(g.effekt)
end

-- Eistüte: Waffel (zwei Stufen als Spitze) und k.kugeln Kugeln in den Farben k.farben (von unten)
local function eisTeile(k: any): { any }
	local hoch = CFrame.Angles(0, 0, math.pi / 2)
	local waffel = Color3.fromRGB(222, 170, 110)
	local teile = {
		{
			"Spitze",
			Vector3.new(0.5, 0.32, 0.32),
			CFrame.new(0, 0.25, 0) * hoch,
			Color3.fromRGB(200, 146, 92),
			"Zylinder",
			0,
		},
		{ "Waffel", Vector3.new(0.75, 0.62, 0.62), CFrame.new(0, 0.85, 0) * hoch, waffel, "Zylinder", 0 },
		{ "Rand", Vector3.new(0.16, 0.8, 0.8), CFrame.new(0, 1.22, 0) * hoch, waffel, "Zylinder", 0 },
	}
	local farben = if type(k.farben) == "table" and #k.farben > 0 then k.farben else { k.farbe }
	local n = math.clamp(math.floor(tonumber(k.kugeln) or 1), 1, 3)
	for i = 1, n do
		table.insert(teile, {
			"Kugel" .. i,
			Vector3.new(0.95, 0.95, 0.95),
			CFrame.new(0, 1.5 + (i - 1) * 0.68, 0),
			farben[(i - 1) % #farben + 1],
			"Ball",
			0,
		})
	end
	return teile
end

local function inDieHand(player: Player, g: Gast, k: any, laden: Laden)
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (wurzel and wurzel:IsA("BasePart") and humanoid) then
		return
	end
	local bodenAbstand = humanoid.HipHeight + wurzel.Size.Y / 2
	-- Glas rechts vor dem Bauch (lokal: +X rechts, -Z vorne)
	local fuss = CFrame.new(1.35, -bodenAbstand + 2.0, -1.0)
	g.fuss = fuss
	local m = Instance.new("Model")
	m.Name = laden.ding
	local hoch = CFrame.Angles(0, 0, math.pi / 2) -- Zylinder-Achse senkrecht
	local teile = if laden.id == "Eisdiele"
		then eisTeile(k)
		else {
			{
				"Glas",
				Vector3.new(1.3, 0.85, 0.85),
				CFrame.new(0, 0.65, 0) * hoch,
				Color3.fromRGB(220, 240, 255),
				"Zylinder",
				0.55,
			},
			{ "Saft", Vector3.new(1.05, 0.72, 0.72), CFrame.new(0, 0.6, 0) * hoch, k.farbe, "Zylinder", 0 },
			{
				"Strohhalm",
				Vector3.new(1.6, 0.1, 0.1),
				CFrame.new(0.15, 1.3, 0) * CFrame.Angles(0, 0, math.rad(75)),
				Color3.fromRGB(255, 120, 160),
				nil,
				0,
			},
			{
				"Schirmchen",
				Vector3.new(0.12, 0.9, 0.9),
				CFrame.new(-0.25, 1.55, 0.1) * hoch,
				Color3.fromRGB(120, 210, 255),
				"Zylinder",
				0,
			},
			{
				"Scheibe",
				Vector3.new(0.12, 0.45, 0.45),
				CFrame.new(0.42, 1.25, -0.1),
				Color3.fromRGB(255, 220, 90),
				"Zylinder",
				0,
			},
		}
	for _, e in teile do
		local p = teil(m, e[1], e[2], wurzel.CFrame * fuss * e[3], e[4], e[5])
		p.Transparency = e[6]
		p.Anchored = false
		p.Massless = true
		local w = Instance.new("Weld")
		w.Name = "Halt"
		w.Part0 = wurzel
		w.Part1 = p
		w.C0 = fuss * e[3]
		w.Parent = p
	end
	m.Parent = character
	g.glas = m
end

local function effektAn(player: Player, g: Gast, k: any, laden: Laden)
	local character = player.Character
	local wurzel = character and character:FindFirstChild("HumanoidRootPart")
	if not (wurzel and wurzel:IsA("BasePart")) then
		return
	end
	local function emitter(
		textur: string,
		farbe: ColorSequence,
		rate: number,
		groesse: number,
		tempo: number
	): ParticleEmitter
		local e = Instance.new("ParticleEmitter")
		e.Name = "Leckerei"
		e.Texture = textur
		e.Color = farbe
		e.Rate = rate
		e.Lifetime = NumberRange.new(1.2, 2)
		e.Speed = NumberRange.new(tempo * 0.6, tempo)
		e.SpreadAngle = Vector2.new(35, 35)
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, groesse * 0.4),
			NumberSequenceKeypoint.new(0.4, groesse),
			NumberSequenceKeypoint.new(1, 0),
		})
		e.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		e.LightEmission = 0.4
		e.EmissionDirection = Enum.NormalId.Top
		e.Parent = wurzel
		table.insert(g.effekt, e)
		return e
	end
	local einfarbig = ColorSequence.new(k.farbe)
	if laden.id == "Eisdiele" then
		-- kühle Eiskristalle in der Farbe der Sorte, dazu ein paar weiße
		local e = emitter(PARTIKEL_FUNKEN, ColorSequence.new(k.farbe, Color3.fromRGB(235, 250, 255)), 8, 0.8, 2.5)
		e.Name = "Leckerei"
	elseif k.id == "Kokos" then
		emitter(PARTIKEL_RAUCH, ColorSequence.new(Color3.fromRGB(255, 255, 255)), 6, 2.2, 2)
	elseif k.id == "Mango" then
		emitter(PARTIKEL_FUNKEN, einfarbig, 10, 1.2, 4)
	elseif k.id == "Beere" then
		local e = emitter(PARTIKEL_RAUCH, einfarbig, 8, 0.9, 5)
		e.Transparency = NumberSequence.new(0.35, 1)
	elseif k.id == "Minze" then
		emitter(PARTIKEL_FUNKEN, einfarbig, 5, 0.9, 2)
		local licht = Instance.new("PointLight")
		licht.Name = "Leckerei"
		licht.Color = k.farbe
		licht.Range = 12
		licht.Brightness = 1.6
		licht.Parent = wurzel
		table.insert(g.effekt, licht)
	else
		emitter(
			PARTIKEL_FUNKEN,
			ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 90, 90)),
				ColorSequenceKeypoint.new(0.25, Color3.fromRGB(255, 210, 80)),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(110, 230, 140)),
				ColorSequenceKeypoint.new(0.75, Color3.fromRGB(100, 170, 255)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(200, 120, 255)),
			}),
			16,
			1.3,
			5
		)
	end
end

-- Der Pegel im Glas sinkt, dann ist es leer und verschwindet
local function trinken(player: Player, g: Gast, nummer: number, laden: Laden)
	local dauer = wert(laden, "TrinkZeit", 20)
	local schritte = 8
	for i = 1, schritte do
		task.wait(dauer / schritte)
		if g.nummer ~= nummer or not g.glas or not g.glas.Parent then
			return
		end
		local rest = 1 - i / schritte
		if laden.id == "Eisdiele" then
			-- von oben weg geschleckt: nur noch so viele Kugeln, wie übrig sind
			for _, kugel in g.glas:GetChildren() do
				local nr = tonumber(string.match(kugel.Name, "^Kugel(%d+)$"))
				if nr and kugel:IsA("BasePart") then
					local alle = #g.glas:GetChildren() - 3
					kugel.Transparency = if nr <= math.ceil(rest * alle - 1e-6) then 0 else 1
				end
			end
			continue
		end
		local saft = g.glas:FindFirstChild("Saft")
		local w = saft and saft:FindFirstChild("Halt")
		if saft and saft:IsA("BasePart") and w and w:IsA("Weld") then
			if rest <= 0 then
				saft.Transparency = 1
			else
				-- der Boden des Safts bleibt, wo er ist (0,075 über dem Glasfuß)
				local hoehe = 1.05 * rest
				saft.Size = Vector3.new(hoehe, saft.Size.Y, saft.Size.Z)
				w.C0 = g.fuss * CFrame.new(0, 0.075 + hoehe / 2, 0) * CFrame.Angles(0, 0, math.pi / 2)
			end
		end
	end
	if g.nummer == nummer and g.glas then
		g.glas:Destroy()
		g.glas = nil
		if player.Parent then
			Jobs.meldung(player, laden.weg)
		end
	end
end

local function bestellen(player: Player, ladenId: any, id: any)
	local t = jetzt()
	if (letzteAnfrage[player] or 0) + ANFRAGE_PAUSE > t then
		return
	end
	letzteAnfrage[player] = t
	local laden = ladenMit(ladenId)
	local k = laden and eintrag(laden, id)
	if not (laden and k) then
		return
	end
	local bar: Bar? = nil
	for _, b in bars do
		if b.laden == laden and Jobs.nahGenug(player, b.theke, ABSTAND) then
			bar = b
		end
	end
	if not bar then
		return
	end
	if not PlayerData.get(player) then
		Jobs.meldung(player, "Dein Spielstand lädt noch. Versuch es gleich nochmal!")
		return
	end
	local preis = math.max(0, math.floor(k.preis))
	if not PlayerData.ausgeben(player, preis) then
		Jobs.meldung(
			player,
			string.format(
				"%s kostet %d Perlen. Dir fehlen noch %d.",
				k.name,
				preis,
				preis - PlayerData.getPerlen(player)
			)
		)
		Jobs.klang(player, "Nein")
		return
	end
	local b = bar :: Bar
	sagen(b, string.format("Ein %s, kommt sofort! 🍹", k.name))
	local mix = if b.shaker then MIX_ZEIT else 0.4
	-- Shaker schütteln
	local shaker = b.shaker
	if shaker and not b.beschaeftigt then
		b.beschaeftigt = true
		task.spawn(function()
			local start = shaker.CFrame
			local hoch = start + Vector3.new(0, 1.2, 0)
			local n = 10
			for i = 1, n do
				shaker.CFrame = hoch * CFrame.Angles(0, 0, math.rad(if i % 2 == 0 then 18 else -18))
				task.wait(MIX_ZEIT / n)
			end
			shaker.CFrame = start
			b.beschaeftigt = false
		end)
	end
	local g = gaeste[player]
	if not g then
		g = { glas = nil, fuss = CFrame.new(), effekt = {}, bis = 0, nummer = 0 }
		gaeste[player] = g
	end
	local gast = g :: Gast
	gast.nummer += 1
	local nummer = gast.nummer
	task.delay(mix, function()
		if not player.Parent or gast.nummer ~= nummer then
			return
		end
		local dauer = wert(laden, "Dauer", 60)
		aufraeumen(gast)
		inDieHand(player, gast, k, laden)
		effektAn(player, gast, k, laden)
		gast.bis = jetzt() + dauer
		Jobs.klang(player, "Gekauft")
		Jobs.meldung(player, string.format(laden.fertig, k.name, k.text, dauer))
		task.spawn(trinken, player, gast, nummer, laden)
		task.delay(dauer, function()
			if gast.nummer == nummer then
				aufraeumen(gast)
			end
		end)
	end)
end

-- Abschnitt: Start ----------------------------------------------------------------------------------

function Leckereien.init(remotes: { [string]: RemoteEvent }, Glibb: any)
	if gestartet then
		return
	end
	gestartet = true
	remote = remotes.Leckerei
	glibbModul = Glibb
	for _, laden in LAEDEN do
		CollectionService:GetInstanceAddedSignal(laden.id):Connect(function(m)
			local ok, fehler = pcall(neueBar, m, laden)
			if not ok then
				warn("[Leckereien] " .. tostring(fehler))
			end
		end)
		for _, m in CollectionService:GetTagged(laden.id) do
			local ok, fehler = pcall(neueBar, m, laden)
			if not ok then
				warn("[Leckereien] " .. tostring(fehler))
			end
		end
	end
	if remote then
		remote.OnServerEvent:Connect(function(player, art, ladenId, id)
			if art == "Bestellen" then
				local ok, fehler = pcall(bestellen, player, ladenId, id)
				if not ok then
					warn("[Leckereien] bestellen: " .. tostring(fehler))
				end
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player)
		local g = gaeste[player]
		if g then
			aufraeumen(g)
		end
		gaeste[player] = nil
		letzteAnfrage[player] = nil
	end)
	-- Neue Figur: Glas und Effekt sind mit der alten Figur weg
	Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function()
			local g = gaeste[player]
			if g then
				g.nummer += 1
				g.glas = nil
				table.clear(g.effekt)
			end
		end)
	end)
end

-- Nur für Tests
Leckereien._intern = {
	bars = bars,
	gaeste = gaeste,
}

return Leckereien
