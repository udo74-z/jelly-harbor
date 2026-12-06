-- Kleiderschrank als Reiter "Kleider" im Shop-Fenster (ShopUi.luau): Hüte, Frisuren, Brillen, Oberteile,
-- Schuhe, Gelee-Sorten und Gesichter für Perlen kaufen und anziehen. Taste K öffnet den Shop direkt
-- bei den Kleidern und schließt ihn wieder; sonst über den Shop-Knopf und dort den Reiter.
--
-- Der Client schickt nur Wünsche über das Remote "Kleiderschrank", der Server prüft alles
-- (Kleiderschrank.luau) und antwortet mit dem aktuellen Stand (gekauft, angezogen, Perlen).
-- In der Lobby gibt es den Kleiderschrank nicht (dort wird nichts gespeichert).
--
-- Vorschau: Links neben den Karten dreht sich eine Kopie des eigenen Glibbs (ViewportFrame). Ein Klick
-- auf eine Karte (nicht auf ihren Knopf) zieht das Stück dort zur Probe an, ohne zu kaufen. Jede
-- Kleidungs-Karte zeigt das Stück selbst als kleines 3D-Bild (gebaut mit Kleidung.baueTeil wie am Server).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Kleidung = require(Shared:WaitForChild("Kleidung"))
local GlibbGesicht = require(Shared:WaitForChild("GlibbGesicht"))
local Spielmodus = require(Shared:WaitForChild("Spielmodus"))
local ShopUi = require(script.Parent.ShopUi)

local KleiderschrankUi = {}

local spieler = Players.LocalPlayer

local FARBE = {
	Tinte = Color3.fromRGB(62, 70, 118),
	TinteHell = Color3.fromRGB(120, 124, 170),
	Creme = Color3.fromRGB(255, 251, 243),
	Weiss = Color3.fromRGB(255, 255, 255),
	Rosa = Color3.fromRGB(255, 160, 190),
	RosaHell = Color3.fromRGB(255, 220, 232),
	Lavendel = Color3.fromRGB(184, 164, 255),
	Mint = Color3.fromRGB(120, 214, 178),
	MintHell = Color3.fromRGB(212, 246, 230),
	Gold = Color3.fromRGB(255, 200, 70),
	Grau = Color3.fromRGB(214, 210, 228),
}

-- Reiter: die Kleidungs-Kategorien, dann Farbe und Gesicht
local REITER = {}
for _, kat in Kleidung.KATEGORIEN do
	table.insert(REITER, { id = kat, name = Kleidung.KATEGORIE_NAMEN[kat] or kat })
end
table.insert(REITER, { id = "Sorte", name = "Gelee-Farbe" })
table.insert(REITER, { id = "Gesicht", name = "Gesicht" })

local BEREICH = "Kleider" -- id des Reiters im Shop-Fenster
local remote: RemoteEvent? = nil
local liste: ScrollingFrame? = nil
local reiterKnoepfe: { [string]: TextButton } = {}
local aktiverReiter = REITER[1].id
local stand: any = nil
local offen = false

-- Vorschau
local vorschau: ViewportFrame? = nil
local vorschauModell: Model? = nil
local anprobeText: TextLabel? = nil
local anprobe: { art: string, nr: number, kat: string? }? = nil -- nil = so, wie der Glibb gerade aussieht
local winkel = math.rad(-25)
local neuBauenGeplant = false

-- Mitte der Hüllen für die Karten-Bilder (in Figurhöhen H, Roblox-Richtungen, wie MASSE in Glibb.luau)
local KARTE_H = 4
local TRAEGER_MITTE = {
	Kopf = Vector3.new(0, 0.68, -0.02),
	Brust = Vector3.new(0, 0.575, -0.01),
	Bauch = Vector3.new(0, 0.42, 0),
}
local FUSS_MITTE = Vector3.new(0.15, 0.06, -0.05)
local GESICHT_ZEICHEN = { normal = "🙂", cool = "😎", frech = "😜" }

local function neu(klasse: string, eigenschaften: { [string]: any }, parent: Instance?): any
	local i = Instance.new(klasse)
	for k, v in eigenschaften do
		(i :: any)[k] = v
	end
	if parent then
		i.Parent = parent
	end
	return i
end

local function ecken(parent: Instance, r: number?)
	neu("UICorner", { CornerRadius = UDim.new(0, r or 12) }, parent)
end

local function text(parent: Instance, e: { [string]: any }): TextLabel
	local t = neu("TextLabel", {
		BackgroundTransparency = 1,
		Font = Enum.Font.FredokaOne,
		TextColor3 = FARBE.Tinte,
		TextScaled = true,
		Text = "",
	}, parent)
	for k, v in e do
		(t :: any)[k] = v
	end
	return t
end

local function knopf(parent: Instance, e: { [string]: any }): TextButton
	local k = neu("TextButton", {
		AutoButtonColor = true,
		BorderSizePixel = 0,
		Font = Enum.Font.FredokaOne,
		TextColor3 = FARBE.Weiss,
		TextScaled = true,
	}, parent)
	for kk, v in e do
		(k :: any)[kk] = v
	end
	ecken(k, 10)
	return k
end

local function sende(wunsch: { [string]: any })
	if remote then
		remote:FireServer(wunsch)
	end
end

local function enthaelt(t: { number }?, nr: number): boolean
	return t ~= nil and table.find(t, nr) ~= nil
end

-- Kamera eines ViewportFrames so stellen, dass das Modell ganz zu sehen ist (schräg von vorne)
local function kameraAuf(vp: ViewportFrame, modell: Model, abstandFaktor: number?)
	local kamera = vp.CurrentCamera or neu("Camera", { FieldOfView = 30 }, vp)
	vp.CurrentCamera = kamera
	local cf, groesse = modell:GetBoundingBox()
	local radius = math.max(groesse.Magnitude / 2, 0.3)
	local abstand = radius / math.sin(math.rad(kamera.FieldOfView / 2)) * (abstandFaktor or 1.05)
	local mitte = cf.Position
	local richtung = Vector3.new(0.35, 0.28, -1).Unit -- vorne = -Z
	kamera.CFrame = CFrame.lookAt(mitte + richtung * abstand, mitte)
end

local function neuerViewport(parent: Instance, e: { [string]: any }): ViewportFrame
	local vp = neu("ViewportFrame", {
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(190, 190, 205),
		LightColor = Color3.fromRGB(255, 250, 240),
		LightDirection = Vector3.new(-0.4, -1, 0.6),
	}, parent)
	for k, v in e do
		(vp :: any)[k] = v
	end
	return vp
end

-- Ein Kleidungsstück allein als Modell (für das Karten-Bild)
local function stueckModell(s: Kleidung.Stueck): Model
	local m = Instance.new("Model")
	for _, t in s.teile do
		local orte: { any } = {} -- { Träger-Lage, Seite (nur Schuhe) }
		if t.an == "Fuss" then
			for _, seite in { -1, 1 } do
				local f = FUSS_MITTE * KARTE_H
				table.insert(orte, { CFrame.new(f.X * seite, f.Y, f.Z), seite })
			end
		else
			local mitte = TRAEGER_MITTE[t.an]
			if mitte then
				table.insert(orte, { CFrame.new(mitte * KARTE_H) })
			end
		end
		for _, o in orte do
			local p, versatz = Kleidung.baueTeil(t, KARTE_H, o[2])
			p.Anchored = true
			p.CFrame = o[1] * versatz
			p.Parent = m
		end
	end
	return m
end

-- Ein runder Gelee-Klecks in einer Farbe (Karten-Bild der Gelee-Sorten)
local function klecksModell(farbe: Color3): Model
	local m = Instance.new("Model")
	local p = neu("Part", {
		Anchored = true,
		Size = Vector3.new(1, 1, 1),
		Color = farbe,
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.1,
		CFrame = CFrame.new(),
	}, m)
	neu("SpecialMesh", { MeshType = Enum.MeshType.Sphere, Scale = Vector3.new(2, 1.8, 2) }, p)
	local glanz = neu("Part", {
		Anchored = true,
		Size = Vector3.new(1, 1, 1),
		Color = Color3.new(1, 1, 1),
		Transparency = 0.3,
		CFrame = CFrame.new(-0.45, 0.5, -0.55),
	}, m)
	neu("SpecialMesh", { MeshType = Enum.MeshType.Sphere, Scale = Vector3.new(0.4, 0.25, 0.2) }, glanz)
	return m
end

local function avatarFarbe(): Color3
	local a = spieler:GetAttribute("AvatarFarbe")
	return if typeof(a) == "Color3" then a else Color3.fromRGB(64, 140, 255)
end

----------------------------------------------------------------------
-- Große Vorschau: Kopie des eigenen Glibbs, dreht sich, zeigt die Anprobe
----------------------------------------------------------------------

local function nahe(a: Color3, b: Color3): boolean
	return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.02
end

-- Gesicht zur Probe: Augen, Pupillen und Brauen der Kopie so legen, wie der Server sie bauen würde
-- (gleiche Rechnung aus Shared/GlibbGesicht.luau), Sonnenbrille dazu oder weg
local function gesichtAnprobieren(m: Model, gesicht: string)
	local kopf = m:FindFirstChild("Kopf")
	local kopfMesh = kopf and kopf:FindFirstChildOfClass("SpecialMesh")
	local basis = kopfMesh and kopfMesh:GetAttribute("BasisScale")
	if not (kopf and kopf:IsA("BasePart") and typeof(basis) == "Vector3") then
		return
	end
	local H = basis.Y / 0.62 -- Kopf-Hülle ist 0,62 H hoch (MASSE in Glibb.luau)
	local ha = basis / 2
	local teile: { [string]: { [number]: BasePart } } = { Auge = {}, Pupille = {}, Augenglanz = {}, Braue = {} }
	local eigeneBrille = false
	for _, p in m:GetChildren() do
		if p:IsA("BasePart") then
			if p.Name == "Sonnenbrille" then
				p:Destroy()
			elseif teile[p.Name] then
				local x = kopf.CFrame:PointToObjectSpace(p.Position).X
				teile[p.Name][if x < 0 then -1 else 1] = p
			elseif p:GetAttribute("Kleidung") == "Brille" and p.Transparency < 1 then
				eigeneBrille = true
			end
		end
	end
	local function lege(p: BasePart?, cf: CFrame, groesse: Vector3)
		if not p then
			return
		end
		p.CFrame = cf
		local mesh = p:FindFirstChildOfClass("SpecialMesh")
		if mesh then
			mesh.Scale = groesse
		end
	end
	for _, l in GlibbGesicht.augen(ha, H, gesicht) do
		local auge = teile.Auge[l.seite]
		local pupille = teile.Pupille[l.seite]
		if not (auge and pupille) then
			continue
		end
		lege(auge, kopf.CFrame * l.auge.cf, l.auge.groesse)
		lege(pupille, auge.CFrame * l.pupille.cf, l.pupille.groesse)
		lege(teile.Augenglanz[l.seite], pupille.CFrame * l.glanz.cf, l.glanz.groesse)
		lege(teile.Braue[l.seite], kopf.CFrame * l.braue.cf, l.braue.groesse)
	end
	if not eigeneBrille then
		for _, l in GlibbGesicht.brille(ha, H, gesicht) do
			local p = Instance.new("Part")
			p.Name = "Sonnenbrille"
			p.Size = Vector3.new(1, 1, 1)
			p.Color = GlibbGesicht.MASSE.BrilleFarbe
			p.Material = Enum.Material.SmoothPlastic
			p.Reflectance = 0.25
			p.Anchored = true
			p.CanCollide = false
			p.CFrame = kopf.CFrame * l.cf
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Scale = l.groesse
			mesh.Parent = p
			p.Parent = m
		end
	end
end

-- Anprobe auf das Vorschau-Modell anwenden (Teile im Raum des HumanoidRootPart, noch nicht gedreht)
local function anprobieren(m: Model)
	local a = anprobe
	if not a then
		return
	end
	if a.art == "Gesicht" then
		local g = Kleidung.gesicht(a.nr)
		if g then
			gesichtAnprobieren(m, g.id)
		end
		return
	end
	if a.art == "Sorte" then
		local so = Kleidung.sorte(a.nr)
		local neueFarbe = if so and so.farbe then so.farbe else avatarFarbe()
		local kopf = m:FindFirstChild("Kopf")
		local kern = m:FindFirstChild("KopfKern")
		if not (kopf and kopf:IsA("BasePart")) then
			return
		end
		local alt, altKern = kopf.Color, if kern and kern:IsA("BasePart") then kern.Color else nil
		local kernNeu = neueFarbe:Lerp(Color3.new(0, 0, 0), 0.3)
		for _, p in m:GetDescendants() do
			if p:IsA("BasePart") and p:GetAttribute("Kleidung") == nil then
				if nahe(p.Color, alt) then
					p.Color = neueFarbe
				elseif altKern and nahe(p.Color, altKern) then
					p.Color = kernNeu
				end
			end
		end
		return
	end
	if a.art ~= "Kleid" or not a.kat then
		return
	end
	-- was in dieser Kategorie schon getragen wird (auch Avatar-Schmuck), verschwindet
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") and p:GetAttribute("Kleidung") == a.kat then
			p.Transparency = 1
		end
	end
	local s = Kleidung.stueck(a.nr)
	if not s then
		return -- "Nichts": nur ausziehen
	end
	local kopf = m:FindFirstChild("Kopf")
	local mesh = kopf and kopf:FindFirstChildOfClass("SpecialMesh")
	local basis = mesh and mesh:GetAttribute("BasisScale")
	if not (kopf and kopf:IsA("BasePart") and typeof(basis) == "Vector3") then
		return
	end
	local H = basis.Y / 0.62 -- Kopf-Hülle ist 0,62 H hoch (MASSE in Glibb.luau)
	for _, was in s.verdeckt or {} do
		for _, p in m:GetDescendants() do
			if
				p:IsA("BasePart") and (p.Name == "Locke" and was == "Locke" or p.Name == "Braue" and was == "Brauen")
			then
				p.Transparency = 1
			end
		end
	end
	local fuesse = {}
	for _, p in m:GetChildren() do
		if p:IsA("BasePart") and p.Name == "Fuss" then
			table.insert(fuesse, p)
		end
	end
	for _, t in s.teile do
		if t.an == "Fuss" then
			for _, fuss in fuesse do
				local seite = if fuss.Position.X < 0 then -1 else 1
				local p, versatz = Kleidung.baueTeil(t, H, seite)
				p.Anchored = true
				p.CFrame = fuss.CFrame * versatz
				p.Parent = m
			end
		else
			local traeger = m:FindFirstChild(t.an)
			if traeger and traeger:IsA("BasePart") then
				local p, versatz = Kleidung.baueTeil(t, H)
				p.Anchored = true
				p.CFrame = traeger.CFrame * versatz
				p.Parent = m
			end
		end
	end
end

local function baueVorschau()
	neuBauenGeplant = false
	local vp = vorschau
	if not vp then
		return
	end
	if vorschauModell then
		vorschauModell:Destroy()
		vorschauModell = nil
	end
	local figur = spieler.Character
	local koerper = figur and figur:FindFirstChild("GlibbKoerper")
	local wurzel = figur and figur:FindFirstChild("HumanoidRootPart")
	if not (koerper and wurzel and wurzel:IsA("BasePart")) then
		return
	end
	local basis = wurzel.CFrame
	local m = Instance.new("Model")
	m.Name = "Vorschau"
	-- Kopie: nur die Teile, ohne Schweißnähte, im Raum des HumanoidRootPart
	for _, teil in koerper:GetChildren() do
		if teil:IsA("BasePart") and teil.Transparency < 1 then
			local ok, kopie = pcall(function()
				return teil:Clone()
			end)
			if ok and kopie then
				-- Tags weg (sonst würde Wackeln.luau die Kopie mitwackeln), Gelenke und Lichter weg
				for _, d in kopie:GetDescendants() do
					if d:IsA("JointInstance") or d:IsA("Light") or d:IsA("ParticleEmitter") then
						d:Destroy()
					else
						for _, tag in CollectionService:GetTags(d) do
							CollectionService:RemoveTag(d, tag)
						end
					end
				end
				for _, tag in CollectionService:GetTags(kopie) do
					CollectionService:RemoveTag(kopie, tag)
				end
				kopie.Anchored = true
				kopie.CFrame = basis:ToObjectSpace(teil.CFrame)
				kopie.Parent = m
			end
		end
	end
	anprobieren(m)
	m.WorldPivot = CFrame.new()
	m:PivotTo(CFrame.Angles(0, winkel, 0))
	m.Parent = vp
	vorschauModell = m
	-- Kamera nach der Figur ohne Drehung ausrichten (sonst wackelt der Ausschnitt)
	local kamera = vp.CurrentCamera or neu("Camera", { FieldOfView = 30 }, vp)
	vp.CurrentCamera = kamera
	local box, groesse = m:GetBoundingBox()
	local hoehe = math.max(groesse.Y, 2)
	local mitte = Vector3.new(0, box.Position.Y, 0)
	local abstand = hoehe * 0.62 / math.tan(math.rad(kamera.FieldOfView / 2))
	kamera.CFrame = CFrame.lookAt(mitte + Vector3.new(0, hoehe * 0.12, -abstand), mitte)
	if anprobeText then
		local a = anprobe
		local name = nil
		if a then
			if a.art == "Sorte" then
				local so = Kleidung.sorte(a.nr)
				name = so and so.name
			elseif a.art == "Kleid" then
				local st = Kleidung.stueck(a.nr)
				name = if st then st.name else "ohne"
			elseif a.art == "Gesicht" then
				local g = Kleidung.gesicht(a.nr)
				name = g and g.name
			end
		end
		anprobeText.Text = if name then "Anprobe: " .. name else "So siehst du aus"
	end
end

-- Nach einem Umziehen baut der Server die Figur neu: kurz warten, dann die Vorschau neu kopieren
local function vorschauSpaeter(sekunden: number?)
	if neuBauenGeplant then
		return
	end
	neuBauenGeplant = true
	task.delay(sekunden or 0.4, function()
		if offen then
			baueVorschau()
		else
			neuBauenGeplant = false
		end
	end)
end

local function setzeAnprobe(neueAnprobe)
	anprobe = neueAnprobe
	baueVorschau()
end

-- Eine Karte in der Liste: Bild, Name, Knopf (Kaufen / Anziehen / Trägst du)
local function karte(
	name: string,
	bild: Model | string,
	preis: number,
	besitzt: boolean,
	traegt: boolean,
	aktion: () -> (),
	probe: (() -> ())?
)
	local l = liste
	if not l then
		return
	end
	-- Die Karte selbst ist ein Knopf: antippen = zur Probe anziehen (Vorschau links)
	local k = neu("TextButton", {
		BackgroundColor3 = if traegt then FARBE.MintHell else FARBE.Weiss,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
	}, l)
	ecken(k, 14)
	neu("UIStroke", { Color = if traegt then FARBE.Mint else FARBE.Grau, Thickness = 2 }, k)
	if probe then
		k.Activated:Connect(probe)
	end
	if typeof(bild) == "Instance" then
		local vp = neuerViewport(k, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 6),
			Size = UDim2.new(1, -12, 0, 72),
		})
		bild.Parent = vp
		kameraAuf(vp, bild)
	else
		text(k, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 10),
			Size = UDim2.new(1, -12, 0, 60),
			Text = bild,
		})
	end
	text(k, { Position = UDim2.new(0, 6, 0, 80), Size = UDim2.new(1, -12, 0, 20), Text = name })
	local beschriftung, farbe
	if traegt then
		beschriftung, farbe = "Trägst du", FARBE.Mint
	elseif besitzt then
		beschriftung, farbe = "Anziehen", FARBE.Lavendel
	elseif stand and preis > (stand.perlen or 0) then
		-- zu wenig Perlen: grau, und gleich sagen, wie viele noch fehlen
		beschriftung, farbe = "Noch " .. (preis - (stand.perlen or 0)) .. " Perlen", FARBE.Grau
	else
		beschriftung, farbe = (if preis > 0 then preis .. " Perlen" else "Gratis"), FARBE.Rosa
	end
	local b = knopf(k, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8),
		Size = UDim2.new(1, -16, 0, 30),
		BackgroundColor3 = farbe,
		Text = beschriftung,
	})
	b.Activated:Connect(aktion)
end

local function zeichne()
	local l = liste
	if not l then
		return
	end
	for _, kind in l:GetChildren() do
		if kind:IsA("GuiObject") then
			kind:Destroy()
		end
	end
	for id, b in reiterKnoepfe do
		b.BackgroundColor3 = if id == aktiverReiter then FARBE.Lavendel else FARBE.TinteHell
	end
	if not stand then
		return
	end

	if aktiverReiter == "Sorte" then
		for _, s in Kleidung.SORTEN do
			local besitzt = enthaelt(stand.sorte, s.nr)
			-- "Mein Avatar": Hautfarbe des eigenen Roblox-Avatars (setzt der Server als Attribut)
			local farbe = s.farbe or avatarFarbe()
			karte(s.name, klecksModell(farbe), s.preis, besitzt, stand.traegtSorte == s.nr, function()
				sende({ aktion = if besitzt then "anziehen" else "kaufen", art = "Sorte", nr = s.nr })
			end, function()
				setzeAnprobe({ art = "Sorte", nr = s.nr })
			end)
		end
		return
	end
	if aktiverReiter == "Gesicht" then
		for _, g in Kleidung.GESICHTER do
			local besitzt = enthaelt(stand.gesicht, g.nr)
			-- Karte antippen = Gesicht in der Vorschau anprobieren
			local zeichen = GESICHT_ZEICHEN[g.id] or "🙂"
			karte(g.name, zeichen, g.preis, besitzt, stand.traegtGesicht == g.nr, function()
				sende({ aktion = if besitzt then "anziehen" else "kaufen", art = "Gesicht", nr = g.nr })
			end, function()
				setzeAnprobe({ art = "Gesicht", nr = g.nr })
			end)
		end
		return
	end

	-- Kleidung einer Kategorie, vorneweg "Nichts" (ausziehen)
	local kat = aktiverReiter
	local traegtNr = stand.traegt and stand.traegt[kat]
	karte("Nichts", "✖", 0, true, traegtNr == nil, function()
		sende({ aktion = "ausziehen", kat = kat })
	end, function()
		setzeAnprobe({ art = "Kleid", nr = 0, kat = kat })
	end)
	for _, s in Kleidung.STUECKE do
		if s.kat == kat then
			local besitzt = enthaelt(stand.kleid, s.nr)
			karte(s.name, stueckModell(s), s.preis, besitzt, traegtNr == s.nr, function()
				sende({ aktion = if besitzt then "anziehen" else "kaufen", art = "Kleid", nr = s.nr })
			end, function()
				setzeAnprobe({ art = "Kleid", nr = s.nr, kat = kat })
			end)
		end
	end
end

-- Inhalt des Reiters "Kleider" im Shop-Fenster bauen (rahmen kommt von ShopUi, ca. 872 x 410)
local function baueIn(rahmen: Frame)
	-- Kategorien links
	local reiter = neu("ScrollingFrame", {
		Name = "Kategorien",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(0, 136, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, rahmen)
	neu("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, reiter)
	for i, r in REITER do
		local b = knopf(reiter, {
			LayoutOrder = i,
			Size = UDim2.new(1, -8, 0, 36),
			BackgroundColor3 = FARBE.TinteHell,
			Text = r.name,
		})
		reiterKnoepfe[r.id] = b
		b.Activated:Connect(function()
			aktiverReiter = r.id
			anprobe = nil
			zeichne()
			baueVorschau()
		end)
	end

	-- Vorschau in der Mitte: der eigene Glibb dreht sich, darunter steht, was zur Probe an ist
	local feld = neu("Frame", {
		Name = "VorschauFeld",
		Position = UDim2.fromOffset(144, 0),
		Size = UDim2.new(0, 214, 1, 0),
		BackgroundColor3 = Color3.fromRGB(236, 232, 255),
		BorderSizePixel = 0,
	}, rahmen)
	ecken(feld, 18)
	vorschau = neuerViewport(feld, {
		Name = "Vorschau",
		Position = UDim2.fromOffset(6, 6),
		Size = UDim2.new(1, -12, 1, -62),
	})
	anprobeText = text(feld, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -30),
		Size = UDim2.new(1, -16, 0, 22),
		Text = "So siehst du aus",
	})
	text(feld, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.new(1, -16, 0, 16),
		TextColor3 = FARBE.TinteHell,
		Text = "Karte antippen = anprobieren",
	})

	-- Karten rechts
	local l = neu("ScrollingFrame", {
		Name = "Karten",
		Position = UDim2.fromOffset(368, 0),
		Size = UDim2.new(1, -368, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, rahmen)
	neu("UIGridLayout", {
		CellSize = UDim2.fromOffset(150, 146),
		CellPadding = UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, l)
	neu("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4) }, l)
	liste = l
	-- ein Neubau des Shop-Fensters baut auch diesen Bereich neu: alte Vorschau vergessen
	vorschauModell = nil
	if offen then
		zeichne()
		baueVorschau()
	end
end

-- ShopUi meldet, ob der Reiter "Kleider" gerade zu sehen ist
local function gezeigt(an: boolean)
	offen = an
	if an then
		anprobe = nil
		sende({ aktion = "zeigen" })
		zeichne()
		baueVorschau()
	end
end

function KleiderschrankUi.istOffen(): boolean
	return offen
end

function KleiderschrankUi.oeffnen()
	if remote then
		ShopUi.oeffnen(BEREICH)
	end
end

function KleiderschrankUi.schliessen()
	if offen then
		ShopUi.schliessen()
	end
end

function KleiderschrankUi.umschalten()
	if offen then
		KleiderschrankUi.schliessen()
	else
		KleiderschrankUi.oeffnen()
	end
end

function KleiderschrankUi.start()
	if Spielmodus.get() == "Lobby" then
		return -- in der Lobby wird nichts gekauft
	end
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local r = remotes:WaitForChild("Kleiderschrank", 20)
	if not r or not r:IsA("RemoteEvent") then
		warn("[Kleiderschrank] Remote fehlt")
		return
	end
	remote = r
	ShopUi.bereichAnmelden(BEREICH, "👕 Kleider", baueIn, gezeigt)
	r.OnClientEvent:Connect(function(neuerStand)
		if type(neuerStand) == "table" then
			stand = neuerStand
			if offen then
				zeichne()
				-- nach Kauf oder Anziehen: die echte Figur ist neu gebaut, Anprobe ist erledigt
				anprobe = nil
				vorschauSpaeter(0.5)
			end
		end
	end)
	-- Vorschau langsam drehen, solange das Fenster offen ist
	RunService.RenderStepped:Connect(function(dt)
		if offen and vorschauModell then
			winkel += dt * 0.7
			vorschauModell:PivotTo(CFrame.Angles(0, winkel, 0))
		end
	end)
	-- neue Figur (Respawn oder Neu-Einkleiden durch den Server): Vorschau neu kopieren
	local function beobachte(figur: Model)
		figur.ChildAdded:Connect(function(kind)
			if kind.Name == "GlibbKoerper" and offen then
				vorschauSpaeter(0.3)
			end
		end)
	end
	if spieler.Character then
		beobachte(spieler.Character)
	end
	spieler.CharacterAdded:Connect(beobachte)
	UserInputService.InputBegan:Connect(function(eingabe, verarbeitet)
		if verarbeitet or UserInputService:GetFocusedTextBox() then
			return
		end
		-- K: Shop bei den Kleidern öffnen oder wieder schließen (Escape und X erledigt der Shop)
		if eingabe.KeyCode == Enum.KeyCode.K then
			KleiderschrankUi.umschalten()
		end
	end)
end

return KleiderschrankUi
