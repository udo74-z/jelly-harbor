-- Automodelle: die fahrbaren Autos aus dem Autohaus, im Glibb-Stil.
--
-- Alle Autos sind offen (Cabrio, Buggy, Roadster): Der Glibb sitzt sichtbar darin, sein runder Kopf
-- passt unter kein Dach. Erkennungszeichen: große runde Scheinwerfer-Augen mit Pupillen.
--
-- Wie Fahrzeugmodelle.luau ist das ein reiner "Bauer" (Server und Client, wartet nie):
--   local auto = Automodelle.bauen("Troepfchen", farbe, CFrame.new(...), parent)
-- `cf` ist die Bodenmitte (Unterkante der Räder) und die Blickrichtung: vorne -Z, rechts +X, oben +Y.
--
-- Aufbau jedes Models (Server/Fahrzeuge.luau macht es fahrbar):
--   Fahrgestell          unsichtbar, PrimaryPart, genau auf `cf`
--     Fahrersitz         Attachment: Oberkante der Sitzfläche des Fahrers, Blick nach vorne
--     Beifahrer1 ...     Attachments weiterer Plätze (falls es welche gibt)
--   Karosserie           unsichtbarer Kollisions-Quader (der einzige mit CanCollide)
--   RadVL, RadVR, RadHL, RadHR   Reifen; Teile mit Namen "RadVL_..." gehören zum Rad und drehen mit
--   alles andere         Optik, ohne Kollision
-- Alle Teile sind verankert. Scheinwerfer und Rücklichter haben den Tag "Nachtlicht".

local CollectionService = game:GetService("CollectionService")

local Automodelle = {}

local V = Vector3.new
local function P(x: number, y: number, z: number): CFrame
	return CFrame.new(x, y, z)
end
local QUER = CFrame.new() -- Zylinder liegen in Roblox quer (Achse X): genau richtig für Räder
local LAENGS = CFrame.Angles(0, math.rad(90), 0) -- Zylinder-Achse längs (Z)

local F = {
	Reifen = Color3.fromRGB(58, 58, 72),
	Felge = Color3.fromRGB(246, 244, 236),
	Chrom = Color3.fromRGB(222, 226, 236),
	Glas = Color3.fromRGB(176, 218, 244),
	Dunkel = Color3.fromRGB(70, 72, 90),
	Auge = Color3.fromRGB(255, 252, 232),
	Pupille = Color3.fromRGB(34, 36, 56),
	Ruecklicht = Color3.fromRGB(240, 84, 100),
	Creme = Color3.fromRGB(255, 248, 232),
	Holz = Color3.fromRGB(198, 146, 98),
	HolzDunkel = Color3.fromRGB(150, 104, 70),
	Schild = Color3.fromRGB(252, 252, 255),
	SchildText = Color3.fromRGB(50, 56, 84),
	Neon = Color3.fromRGB(255, 236, 120),
	Weisswand = Color3.fromRGB(248, 248, 246),
	Stoff = Color3.fromRGB(236, 96, 104),
}

local function dunkler(c: Color3, f: number): Color3
	return Color3.new(c.R * f, c.G * f, c.B * f)
end

local function heller(c: Color3, t: number): Color3
	return Color3.new(c.R + (1 - c.R) * t, c.G + (1 - c.G) * t, c.B + (1 - c.B) * t)
end

type Bau = {
	m: Model,
	basis: CFrame,
	lack: Color3,
	sitze: { { name: string, lage: CFrame } },
}

-- Ein Optik-Teil. form: "Block", "Kugel", "Zylinder" (Achse X), "Ellipsoid", "Keil"
local function teil(
	b: Bau,
	name: string,
	form: string,
	groesse: Vector3,
	lokal: CFrame,
	farbe: Color3,
	material: Enum.Material?,
	transparenz: number?
): BasePart
	local p: BasePart
	if form == "Keil" then
		p = Instance.new("WedgePart")
	else
		local part = Instance.new("Part")
		if form == "Kugel" then
			part.Shape = Enum.PartType.Ball
		elseif form == "Zylinder" then
			part.Shape = Enum.PartType.Cylinder
		end
		p = part
	end
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = groesse
	p.CFrame = b.basis * lokal
	p.Color = farbe
	p.Material = material or Enum.Material.SmoothPlastic
	if transparenz then
		p.Transparency = transparenz
	end
	if math.max(groesse.X, groesse.Y, groesse.Z) < 1 then
		p.CastShadow = false
	end
	if form == "Ellipsoid" then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end
	p.Parent = b.m
	return p
end

local function nachtlicht(p: BasePart)
	pcall(function()
		CollectionService:AddTag(p, "Nachtlicht")
	end)
end

-- Unsichtbarer Kollisions-Quader (der einzige Teil, an dem man anstößt)
local function karosserie(b: Bau, groesse: Vector3, mitteY: number, mitteZ: number?)
	local p = teil(b, "Karosserie", "Block", groesse, P(0, mitteY, mitteZ or 0), F.Dunkel)
	p.Transparency = 1
	p.CanCollide = true
	p.CanQuery = true
	p.CanTouch = true
	p.CastShadow = false
end

-- Ein Rad: Reifen (Name RadVL usw.), Felge und Nabe (Namen RadVL_Felge, RadVL_Nabe)
local function rad(
	b: Bau,
	name: string,
	x: number,
	z: number,
	r: number,
	breite: number,
	felge: Color3?,
	weisswand: boolean?
)
	teil(b, name, "Zylinder", V(breite, 2 * r, 2 * r), P(x, r, z) * QUER, F.Reifen)
	if weisswand then
		local d = 2 * r * 0.74
		teil(b, name .. "_Weisswand", "Zylinder", V(breite + 0.04, d, d), P(x, r, z) * QUER, F.Weisswand)
	end
	local d = 2 * r * (if weisswand then 0.46 else 0.56)
	teil(b, name .. "_Felge", "Zylinder", V(breite + 0.08, d, d), P(x, r, z) * QUER, felge or F.Felge)
	local n = d * 0.42
	teil(b, name .. "_Nabe", "Zylinder", V(breite + 0.14, n, n), P(x, r, z) * QUER, F.Chrom)
end

local function vierRaeder(
	b: Bau,
	x: number,
	zVorn: number,
	zHinten: number,
	r: number,
	breite: number,
	felge: Color3?,
	weisswand: boolean?
)
	rad(b, "RadVL", -x, zVorn, r, breite, felge, weisswand)
	rad(b, "RadVR", x, zVorn, r, breite, felge, weisswand)
	rad(b, "RadHL", -x, zHinten, r, breite, felge, weisswand)
	rad(b, "RadHR", x, zHinten, r, breite, felge, weisswand)
end

-- Zwei Scheinwerfer-Augen mit Pupille und Glanzpunkt. z = Mitte der Augen (vorne ist -Z).
local function augen(b: Bau, x: number, y: number, z: number, d: number, flach: number?)
	local h = d * (flach or 1)
	for _, sx in { -1, 1 } do
		local auge = teil(b, "Scheinwerfer", "Ellipsoid", V(d, h, d * 0.8), P(sx * x, y, z), F.Auge)
		nachtlicht(auge)
		local pd = d * 0.42
		teil(
			b,
			"Pupille",
			"Ellipsoid",
			V(pd, pd * (flach or 1), pd * 0.5),
			P(sx * x + sx * d * 0.06, y, z - d * 0.36),
			F.Pupille
		)
		local g = d * 0.14
		teil(
			b,
			"Glanz",
			"Ellipsoid",
			V(g, g, g),
			P(sx * x + sx * d * 0.02 - d * 0.1, y + h * 0.12, z - d * 0.44),
			F.Auge
		)
	end
end

local function ruecklichter(b: Bau, x: number, y: number, z: number, d: number)
	for _, sx in { -1, 1 } do
		nachtlicht(teil(b, "Ruecklicht", "Ellipsoid", V(d, d, d * 0.6), P(sx * x, y, z), F.Ruecklicht))
	end
end

-- Lächelnder Kühlergrill: ein flaches dunkles Oval
local function laecheln(b: Bau, y: number, z: number, breite: number)
	teil(b, "Grill", "Ellipsoid", V(breite, 0.42, 0.3), P(0, y, z), F.Dunkel)
end

local function stossstange(b: Bau, breite: number, y: number, z: number)
	teil(b, "Stossstange", "Zylinder", V(breite, 0.5, 0.5), P(0, y, z) * QUER, F.Chrom)
end

local function nummernschild(b: Bau, y: number, z: number, text: string)
	local p = teil(b, "Nummernschild", "Block", V(1.6, 0.5, 0.1), P(0, y, z), F.Schild)
	pcall(function()
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Back
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 60
		gui.LightInfluence = 1
		local t = Instance.new("TextLabel")
		t.Size = UDim2.fromScale(1, 1)
		t.BackgroundTransparency = 1
		t.Font = Enum.Font.FredokaOne
		t.TextScaled = true
		t.TextColor3 = F.SchildText
		t.Text = text
		t.Parent = gui
		gui.Parent = p
	end)
end

-- Sitz: Polster und runde Lehne. y = Oberkante der Sitzfläche. name = Attachment-Name (Fahrersitz, Beifahrer1 ...)
local function sitz(b: Bau, name: string, x: number, y: number, z: number, breite: number, farbe: Color3)
	teil(b, "Sitzpolster", "Block", V(breite, 0.5, 2.0), P(x, y - 0.25, z), farbe, Enum.Material.Fabric)
	teil(b, "Lehne", "Ellipsoid", V(breite, 2.4, 0.8), P(x, y + 0.9, z + 1.05), farbe, Enum.Material.Fabric)
	table.insert(b.sitze, { name = name, lage = P(x, y, z) })
end

local function lenkrad(b: Bau, x: number, y: number, z: number)
	local achse = V(0, 0.55, 0.835)
	local hoch = V(0, 0.835, -0.55)
	teil(b, "Lenkrad", "Zylinder", V(0.16, 1.1, 1.1), CFrame.fromMatrix(V(x, y, z), achse, hoch), F.Dunkel)
	teil(
		b,
		"Lenksaeule",
		"Zylinder",
		V(1.0, 0.2, 0.2),
		CFrame.fromMatrix(V(x, y - 0.3, z - 0.4), achse, hoch),
		F.Dunkel
	)
end

-- Windschutzscheibe mit Chromrahmen, nach hinten geneigt. y = Unterkante, z = Lage
local function scheibe(b: Bau, breite: number, hoehe: number, y: number, z: number, neigung: number?)
	local kipp = CFrame.Angles(math.rad(neigung or 22), 0, 0)
	local mitte = P(0, y, z) * kipp * P(0, hoehe / 2, 0)
	teil(b, "Windschutz", "Block", V(breite, hoehe, 0.12), mitte, F.Glas, Enum.Material.Glass, 0.45)
	teil(b, "Scheibenrahmen", "Block", V(breite + 0.2, 0.18, 0.2), mitte * P(0, hoehe / 2, 0), F.Chrom)
	for _, sx in { -1, 1 } do
		teil(b, "Scheibenrahmen", "Block", V(0.18, hoehe, 0.2), mitte * P(sx * breite / 2, 0, 0), F.Chrom)
	end
end

-- Liegender Zylinder zwischen zwei lokalen Punkten (Rohre, Bügel)
local function rohr(b: Bau, a: Vector3, e: Vector3, d: number, farbe: Color3, name: string?)
	local mitte = (a + e) / 2
	local l = (e - a).Magnitude
	local richtung = (e - a).Unit
	local oben = if math.abs(richtung.Y) > 0.98 then Vector3.xAxis else Vector3.yAxis
	local cf = CFrame.lookAt(mitte, e, oben) * CFrame.Angles(0, math.rad(90), 0)
	teil(b, name or "Rohr", "Zylinder", V(l, d, d), cf, farbe)
	teil(b, (name or "Rohr") .. "Ende", "Kugel", V(d, d, d), CFrame.new(a), farbe)
	teil(b, (name or "Rohr") .. "Ende", "Kugel", V(d, d, d), CFrame.new(e), farbe)
end

----------------------------------------------------------------------
-- Die Modelle
----------------------------------------------------------------------

-- Tröpfchen: kleiner runder Knubbel, eine Person, Antenne mit Bommel
local function troepfchen(b: Bau)
	local lack = b.lack
	vierRaeder(b, 2.6, -2.8, 2.8, 1.05, 0.9)
	teil(b, "Rumpf", "Ellipsoid", V(5.6, 2.8, 8.4), P(0, 2.2, 0), lack)
	for _, sx in { -1, 1 } do
		for _, z in { -2.8, 2.8 } do
			teil(b, "Kotfluegel", "Ellipsoid", V(1.5, 1.5, 3.0), P(sx * 2.55, 2.0, z), lack)
		end
	end
	teil(b, "Zierstreifen", "Ellipsoid", V(5.66, 0.5, 8.46), P(0, 2.2, 0), heller(lack, 0.55))
	teil(b, "Cockpit", "Ellipsoid", V(3.5, 1.3, 3.8), P(0, 3.45, 0.9), dunkler(lack, 0.42))
	sitz(b, "Fahrersitz", 0, 3.0, 0.9, 2.6, F.Creme)
	lenkrad(b, 0, 3.75, -0.45)
	scheibe(b, 3.3, 1.0, 3.45, -1.25)
	augen(b, 1.3, 2.75, -3.15, 1.3)
	laecheln(b, 1.85, -3.95, 1.5)
	stossstange(b, 4.6, 1.15, -4.05)
	stossstange(b, 4.6, 1.15, 4.05)
	ruecklichter(b, 1.55, 2.5, 3.6, 0.6)
	nummernschild(b, 1.75, 4.02, "TRÖPF")
	rohr(b, V(1.9, 3.2, 3.0), V(2.1, 6.2, 3.4), 0.12, F.Chrom, "Antenne")
	teil(b, "Bommel", "Kugel", V(0.55, 0.55, 0.55), P(2.1, 6.35, 3.4), heller(lack, 0.35))
	karosserie(b, V(5.4, 2.3, 8.2), 2.1)
end

-- Picknick-Kombi: zwei Sitzreihen, Holzleiste, Picknickkorb auf dem Heck-Gepäckträger
local function picknickKombi(b: Bau)
	local lack = b.lack
	vierRaeder(b, 2.95, -3.6, 3.6, 1.2, 1.0)
	teil(b, "Rumpf", "Block", V(6.0, 2.4, 8.6), P(0, 2.15, 0), lack)
	teil(b, "Bug", "Zylinder", V(6.0, 2.4, 2.4), P(0, 2.15, -4.3), lack)
	teil(b, "Heck", "Zylinder", V(6.0, 2.4, 2.4), P(0, 2.15, 4.3), lack)
	for _, sx in { -1, 1 } do
		for _, z in { -3.6, 3.6 } do
			teil(b, "Kotfluegel", "Ellipsoid", V(1.0, 1.7, 3.3), P(sx * 2.95, 2.35, z), lack)
		end
	end
	teil(b, "Holzleiste", "Block", V(6.08, 0.7, 6.8), P(0, 2.5, 0.2), F.Holz, Enum.Material.WoodPlanks)
	teil(b, "Motorhaube", "Ellipsoid", V(5.0, 0.8, 3.2), P(0, 3.35, -3.4), lack)
	teil(b, "Innenraum", "Block", V(5.0, 0.12, 5.8), P(0, 3.37, 1.0), dunkler(lack, 0.4))
	sitz(b, "Fahrersitz", 0, 3.4, -0.4, 3.2, F.Creme)
	sitz(b, "Beifahrer1", 0, 3.4, 2.5, 3.2, F.Creme)
	lenkrad(b, 0, 4.1, -1.75)
	scheibe(b, 4.6, 1.1, 3.35, -2.35)
	augen(b, 1.75, 2.55, -5.15, 1.15)
	laecheln(b, 1.6, -5.45, 1.8)
	stossstange(b, 5.6, 1.25, -5.5)
	stossstange(b, 5.6, 1.25, 5.5)
	ruecklichter(b, 2.0, 2.6, 5.3, 0.6)
	nummernschild(b, 1.85, 5.52, "PICKNICK")
	-- Gepäckträger auf dem Heck und Picknickkorb mit karierter Decke
	for _, sx in { -1, 1 } do
		rohr(b, V(sx * 1.6, 3.5, 3.9), V(sx * 1.6, 3.5, 5.0), 0.16, F.Chrom, "Gepaecktraeger")
	end
	teil(b, "Korb", "Block", V(2.6, 1.0, 1.2), P(0, 4.05, 4.45), F.Holz, Enum.Material.WoodPlanks)
	teil(b, "Decke", "Block", V(2.7, 0.14, 1.3), P(0, 4.6, 4.45), F.Stoff, Enum.Material.Fabric)
	for i = -1, 1 do
		teil(b, "Karo", "Block", V(0.4, 0.15, 1.32), P(i * 0.9, 4.61, 4.45), F.Creme, Enum.Material.Fabric)
	end
	rohr(b, V(-0.9, 4.6, 4.45), V(-0.5, 5.4, 4.45), 0.14, F.HolzDunkel, "Henkel")
	rohr(b, V(-0.5, 5.4, 4.45), V(0.5, 5.4, 4.45), 0.14, F.HolzDunkel, "Henkel")
	rohr(b, V(0.5, 5.4, 4.45), V(0.9, 4.6, 4.45), 0.14, F.HolzDunkel, "Henkel")
	karosserie(b, V(5.8, 2.3, 10.8), 2.15)
end

-- Hafen-Pickup: hochbeinig, Überrollbügel mit Lichtleiste, Mitfahrer auf der Ladefläche
local function hafenPickup(b: Bau)
	local lack = b.lack
	vierRaeder(b, 3.0, -3.8, 3.6, 1.5, 1.2)
	teil(b, "Rumpf", "Block", V(6.2, 2.4, 9.6), P(0, 2.75, 0), lack)
	teil(b, "Bug", "Zylinder", V(6.2, 2.4, 2.4), P(0, 2.75, -4.8), lack)
	teil(b, "Heck", "Zylinder", V(6.2, 2.4, 2.4), P(0, 2.75, 4.8), dunkler(lack, 0.9))
	for _, sx in { -1, 1 } do
		teil(b, "Kotfluegel", "Ellipsoid", V(1.2, 2.0, 3.8), P(sx * 3.0, 3.0, -3.8), lack)
		teil(b, "Kotfluegel", "Ellipsoid", V(1.2, 2.0, 3.8), P(sx * 3.0, 3.0, 3.6), lack)
	end
	teil(b, "Zierstreifen", "Block", V(6.26, 0.35, 8.4), P(0, 3.3, 0), F.Creme)
	teil(b, "Motorhaube", "Ellipsoid", V(5.2, 0.9, 3.4), P(0, 3.95, -3.6), lack)
	teil(b, "Innenraum", "Block", V(5.2, 0.12, 2.8), P(0, 3.97, -0.6), dunkler(lack, 0.4))
	sitz(b, "Fahrersitz", 0, 4.0, -0.9, 3.4, F.Creme)
	lenkrad(b, 0, 4.7, -2.25)
	scheibe(b, 4.8, 1.1, 3.95, -2.75)
	-- Überrollbügel hinter dem Fahrer, oben die Lichtleiste
	rohr(b, V(-2.7, 3.9, 0.9), V(-2.7, 6.8, 0.9), 0.3, F.Chrom, "Buegel")
	rohr(b, V(2.7, 3.9, 0.9), V(2.7, 6.8, 0.9), 0.3, F.Chrom, "Buegel")
	rohr(b, V(-2.7, 6.8, 0.9), V(2.7, 6.8, 0.9), 0.3, F.Chrom, "Buegel")
	local leiste = teil(b, "Lichtleiste", "Block", V(3.4, 0.4, 0.5), P(0, 7.15, 0.85), F.Auge)
	nachtlicht(leiste)
	-- Ladefläche mit Bordwänden, Heckklappe und einer Kiste als Sitzbank
	teil(b, "Ladeboden", "Block", V(5.8, 0.2, 4.4), P(0, 3.97, 3.2), F.Holz, Enum.Material.WoodPlanks)
	for _, sx in { -1, 1 } do
		teil(b, "Bordwand", "Block", V(0.3, 1.0, 4.6), P(sx * 2.95, 4.45, 3.2), lack)
	end
	teil(b, "Heckklappe", "Block", V(6.2, 1.0, 0.3), P(0, 4.45, 5.55), dunkler(lack, 0.85))
	teil(b, "Sitzkiste", "Block", V(3.0, 0.8, 1.8), P(0, 4.45, 3.0), F.Holz, Enum.Material.WoodPlanks)
	table.insert(b.sitze, { name = "Beifahrer1", lage = P(0, 4.85, 3.0) })
	teil(b, "Rettungsring", "Zylinder", V(0.4, 1.3, 1.3), P(2.6, 4.9, 4.6) * QUER, F.Ruecklicht)
	augen(b, 1.85, 3.15, -5.75, 1.2)
	laecheln(b, 2.2, -6.05, 2.2)
	stossstange(b, 5.8, 1.85, -6.05)
	stossstange(b, 5.8, 1.85, 6.05)
	ruecklichter(b, 2.2, 3.3, 5.85, 0.6)
	nummernschild(b, 2.45, 6.0, "HAFEN")
	karosserie(b, V(6.0, 2.3, 11.8), 2.75)
end

-- Strandbuggy: Riesenreifen, Rohrrahmen, Reserverad hinten
local function strandbuggy(b: Bau)
	local lack = b.lack
	vierRaeder(b, 3.0, -3.3, 3.3, 1.7, 1.5, heller(lack, 0.4))
	teil(b, "Wanne", "Ellipsoid", V(5.0, 1.8, 8.8), P(0, 2.3, 0), lack)
	teil(b, "Nase", "Ellipsoid", V(4.0, 1.4, 3.0), P(0, 2.55, -3.6), lack)
	teil(b, "Unterfahrschutz", "Block", V(3.2, 0.3, 7.4), P(0, 1.45, 0), F.Dunkel)
	-- Kotflügel als flache Bögen über den Riesenreifen
	for _, sx in { -1, 1 } do
		for _, z in { -3.3, 3.3 } do
			teil(b, "Kotfluegel", "Ellipsoid", V(1.8, 0.6, 4.0), P(sx * 3.0, 3.55, z), heller(lack, 0.25))
		end
	end
	sitz(b, "Fahrersitz", 0, 2.95, 0.5, 2.8, F.Dunkel)
	lenkrad(b, 0, 3.8, -0.85)
	-- Rohrrahmen (Überrollkäfig) in Kontrastfarbe
	local rahmen = Color3.fromRGB(250, 250, 248)
	for _, sx in { -1, 1 } do
		rohr(b, V(sx * 2.2, 2.9, 1.9), V(sx * 2.0, 6.4, 1.9), 0.32, rahmen, "Kaefig")
		rohr(b, V(sx * 2.2, 2.9, -1.6), V(sx * 2.0, 5.6, -0.9), 0.32, rahmen, "Kaefig")
		rohr(b, V(sx * 2.0, 5.6, -0.9), V(sx * 2.0, 6.4, 1.9), 0.32, rahmen, "Kaefig")
	end
	rohr(b, V(-2.0, 6.4, 1.9), V(2.0, 6.4, 1.9), 0.32, rahmen, "Kaefig")
	rohr(b, V(-2.0, 5.6, -0.9), V(2.0, 5.6, -0.9), 0.32, rahmen, "Kaefig")
	-- Zusatzscheinwerfer oben auf dem Käfig und die großen Augen vorne
	for _, sx in { -1, 1 } do
		local l = teil(b, "Zusatzlicht", "Zylinder", V(0.4, 0.8, 0.8), P(sx * 0.9, 5.95, -0.95) * LAENGS, F.Auge)
		nachtlicht(l)
	end
	augen(b, 1.15, 2.85, -4.85, 1.1)
	laecheln(b, 2.05, -5.0, 1.4)
	-- Motor und Auspuff hinten, darüber das Reserverad
	teil(b, "Motor", "Block", V(2.6, 1.2, 1.6), P(0, 3.1, 3.6), F.Dunkel)
	for _, sx in { -1, 1 } do
		teil(b, "Auspuff", "Zylinder", V(1.4, 0.4, 0.4), P(sx * 0.7, 2.6, 4.6) * LAENGS, F.Chrom)
	end
	teil(b, "Reserverad", "Zylinder", V(0.9, 2.4, 2.4), P(0, 4.6, 4.3) * LAENGS, F.Reifen)
	teil(b, "Reservefelge", "Zylinder", V(0.95, 1.2, 1.2), P(0, 4.6, 4.3) * LAENGS, heller(lack, 0.4))
	ruecklichter(b, 1.6, 2.6, 4.25, 0.5)
	nummernschild(b, 1.9, 4.4, "BUGGY")
	karosserie(b, V(5.0, 1.6, 9.0), 2.3)
end

-- Muschel-Roadster: langer Bug, Weißwandreifen, Muschel-Fächer hinter dem Sitz
local function muschelRoadster(b: Bau)
	local lack = b.lack
	vierRaeder(b, 2.75, -3.9, 3.9, 1.25, 1.0, F.Chrom, true)
	teil(b, "Rumpf", "Ellipsoid", V(5.2, 2.1, 12.4), P(0, 2.05, 0), lack)
	for _, sx in { -1, 1 } do
		teil(b, "Kotfluegel", "Ellipsoid", V(1.9, 2.0, 3.9), P(sx * 2.6, 2.2, -3.9), lack)
		teil(b, "Kotfluegel", "Ellipsoid", V(1.9, 2.0, 3.9), P(sx * 2.6, 2.2, 3.9), lack)
		teil(b, "Trittbrett", "Block", V(0.9, 0.2, 4.0), P(sx * 2.6, 1.35, 0), F.Chrom)
	end
	teil(b, "Haubenleiste", "Block", V(0.2, 0.2, 5.4), P(0, 3.05, -2.9), F.Chrom)
	teil(b, "Cockpit", "Ellipsoid", V(3.6, 1.1, 3.6), P(0, 2.95, 1.6), dunkler(lack, 0.4))
	sitz(b, "Fahrersitz", 0, 2.65, 1.5, 2.8, F.Creme)
	lenkrad(b, 0, 3.35, 0.15)
	scheibe(b, 3.4, 0.8, 3.0, -0.3, 30)
	-- Muschel-Fächer: fünf schmale Ellipsoide hinter dem Sitz
	for i = -2, 2 do
		local w = math.rad(i * 22)
		local lage = P(0, 3.2, 3.2) * CFrame.Angles(0, 0, w) * P(0, 0.9, 0)
		teil(b, "Muschel", "Ellipsoid", V(0.75, 2.0, 0.5), lage, F.Creme)
	end
	-- Kühlergrill: Chrom-Oval mit Streben, Augen auf den vorderen Kotflügeln
	teil(b, "Grillrahmen", "Ellipsoid", V(2.0, 1.2, 0.4), P(0, 2.0, -6.05), F.Chrom)
	teil(b, "Grill", "Ellipsoid", V(1.6, 0.9, 0.4), P(0, 2.0, -6.12), F.Dunkel)
	augen(b, 2.55, 2.95, -5.35, 1.15)
	stossstange(b, 5.4, 1.2, -6.25)
	stossstange(b, 5.4, 1.2, 6.25)
	ruecklichter(b, 2.55, 2.6, 5.7, 0.55)
	nummernschild(b, 1.75, 6.2, "MUSCHEL")
	karosserie(b, V(5.2, 1.8, 12.2), 2.0)
end

-- Blitzpudding: flacher Sportwagen, Neon-Blitz auf der Haube, Heckflügel
local function blitzpudding(b: Bau)
	local lack = b.lack
	vierRaeder(b, 2.9, -3.8, 3.9, 1.15, 1.15, F.Dunkel)
	teil(b, "Rumpf", "Ellipsoid", V(6.0, 1.9, 12.0), P(0, 1.8, 0), lack)
	for _, sx in { -1, 1 } do
		teil(b, "Seitenkasten", "Ellipsoid", V(1.6, 1.5, 4.2), P(sx * 2.75, 1.95, -3.8), lack)
		teil(b, "Seitenkasten", "Ellipsoid", V(1.8, 1.7, 4.4), P(sx * 2.75, 2.0, 3.9), lack)
		teil(b, "Lufteinlass", "Ellipsoid", V(0.3, 0.6, 1.6), P(sx * 2.95, 1.9, 1.3), F.Dunkel)
	end
	teil(b, "Cockpit", "Ellipsoid", V(3.4, 1.0, 3.6), P(0, 2.6, 0.9), dunkler(lack, 0.35))
	sitz(b, "Fahrersitz", 0, 2.3, 1.0, 2.6, F.Dunkel)
	lenkrad(b, 0, 3.0, -0.35)
	scheibe(b, 3.4, 0.75, 2.6, -0.75, 40)
	-- Neon-Blitz auf der Haube (drei schräge Leuchtstreifen)
	local blitz = {
		{ P(0.35, 2.66, -4.6) * CFrame.Angles(0, math.rad(-30), 0), V(0.35, 0.1, 1.6) },
		{ P(0, 2.7, -3.55) * CFrame.Angles(0, math.rad(60), 0), V(0.35, 0.1, 1.2) },
		{ P(-0.3, 2.66, -2.5) * CFrame.Angles(0, math.rad(-30), 0), V(0.35, 0.1, 1.6) },
	}
	for _, s in blitz do
		teil(b, "Blitz", "Block", s[2], s[1], F.Neon, Enum.Material.Neon)
	end
	-- Heckflügel auf zwei Stützen
	for _, sx in { -1, 1 } do
		teil(b, "Fluegelstuetze", "Block", V(0.25, 1.1, 0.6), P(sx * 2.0, 2.95, 5.2), F.Dunkel)
	end
	teil(b, "Heckfluegel", "Block", V(6.2, 0.25, 1.3), P(0, 3.55, 5.3), dunkler(lack, 0.8))
	-- schmale, entschlossene Augen
	augen(b, 1.75, 2.2, -5.35, 1.3, 0.62)
	laecheln(b, 1.45, -5.85, 2.2)
	for _, sx in { -1, 1 } do
		teil(b, "Auspuff", "Zylinder", V(0.8, 0.45, 0.45), P(sx * 1.0, 1.3, 5.9) * LAENGS, F.Chrom)
	end
	ruecklichter(b, 2.1, 2.0, 5.7, 0.55)
	nummernschild(b, 1.55, 6.0, "BLITZ")
	karosserie(b, V(5.8, 1.5, 11.8), 1.85)
end

local BAUER: { [string]: (Bau) -> () } = {
	Troepfchen = troepfchen,
	PicknickKombi = picknickKombi,
	HafenPickup = hafenPickup,
	Strandbuggy = strandbuggy,
	MuschelRoadster = muschelRoadster,
	Blitzpudding = blitzpudding,
}

-- Äußere Maße (Breite X, Höhe Y, Länge Z), etwas aufgerundet: für Parkplätze und den Platz-Test beim Holen
local GROESSEN: { [string]: Vector3 } = {
	Troepfchen = V(6.2, 6.6, 8.6),
	PicknickKombi = V(6.8, 5.6, 11.2),
	HafenPickup = V(7.4, 7.5, 12.4),
	Strandbuggy = V(7.6, 6.7, 10.2),
	MuschelRoadster = V(6.4, 4.4, 12.8),
	Blitzpudding = V(6.8, 3.8, 12.4),
}

function Automodelle.gibtEs(name: any): boolean
	return type(name) == "string" and BAUER[name] ~= nil
end

function Automodelle.groesse(name: string): Vector3
	return GROESSEN[name] or V(7, 6, 12)
end

-- Baut ein Auto. farbe nil = Himmelblau. Gibt das Model zurück (oder nil bei unbekanntem Namen).
function Automodelle.bauen(name: string, farbe: Color3?, cf: CFrame, parent: Instance?): Model?
	local bauer = BAUER[name]
	if not bauer then
		warn("[Automodelle] Unbekanntes Modell " .. tostring(name))
		return nil
	end
	local m = Instance.new("Model")
	m.Name = name
	local g = Automodelle.groesse(name)
	local fahrgestell = Instance.new("Part")
	fahrgestell.Name = "Fahrgestell"
	fahrgestell.Anchored = true
	fahrgestell.CanCollide = false
	fahrgestell.CanTouch = false
	fahrgestell.CanQuery = false
	fahrgestell.CastShadow = false
	fahrgestell.Transparency = 1
	fahrgestell.Size = V(g.X * 0.6, 0.4, g.Z * 0.6)
	fahrgestell.CFrame = cf
	fahrgestell.Parent = m
	m.PrimaryPart = fahrgestell

	local b: Bau = {
		m = m,
		basis = cf,
		lack = if typeof(farbe) == "Color3" then farbe else Color3.fromRGB(130, 186, 244),
		sitze = {},
	}
	local ok, fehler = pcall(bauer, b)
	if not ok then
		warn("[Automodelle] Fehler beim Bau von " .. name .. ": " .. tostring(fehler))
	end
	if #b.sitze == 0 then
		table.insert(b.sitze, { name = "Fahrersitz", lage = P(0, 3, 0) })
	end
	for _, s in b.sitze do
		local a = Instance.new("Attachment")
		a.Name = s.name
		a.CFrame = s.lage
		a.Parent = fahrgestell
	end
	m:SetAttribute("Automodell", name)
	m:SetAttribute("Farbe", b.lack)
	pcall(function()
		m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
	if parent then
		m.Parent = parent
	end
	return m
end

return Automodelle
