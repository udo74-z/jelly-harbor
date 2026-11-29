-- Farbstimmung je nach Tageszeit, nur als Optik auf dem eigenen Bildschirm.
--
-- Der Server (src/server/Atmosphaere.luau) lässt die Uhr laufen und legt Dunst, Wolken und
-- Bildeffekte unter festen Namen an. Hier werden ihre Werte passend zur Uhrzeit weich überblendet:
-- Morgenrot und Abendrot warm-orange, mittags klar und frisch, nachts blau und etwas dunkler,
-- aber hell genug zum Spielen. Gerechnet wird nur, wenn sich die Uhrzeit wirklich ändert
-- (der Server stellt sie alle 0,25 s weiter), nicht in jedem Frame.
--
-- Eigene Stimmungen ausprobieren: unten in den Tabellen NACHT, MORGENROT, MITTAG usw. die Werte
-- ändern. In VERLAUF steht, um wie viel Uhr welche Stimmung erreicht ist.

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Stimmung = {}

-- Gleiche Namen wie in src/server/Atmosphaere.luau (Tabelle NAMEN)
local NAME_ATMOSPHAERE = "JellyAtmosphaere"
local NAME_LEUCHTEN = "JellyLeuchten"
local NAME_FARBE = "JellyFarbe"
local NAME_SONNENSTRAHLEN = "JellySonnenstrahlen"
local NAME_WOLKEN = "JellyWolken"

local MIN_AENDERUNG = 0.002 -- Stunden: kleinere Uhr-Schritte lösen keine Neuberechnung aus
local SPAETESTENS = 2 -- Sekunden: spätestens dann wird trotzdem neu gerechnet

type Werte = {
	-- Farbkorrektur (ColorCorrectionEffect)
	tint: Color3,
	helligkeit: number,
	kontrast: number,
	saettigung: number,
	-- Leuchten um helle Dinge (BloomEffect)
	leuchten: number,
	leuchtGroesse: number,
	leuchtSchwelle: number,
	-- Sonnenstrahlen (SunRaysEffect)
	strahlen: number,
	strahlenBreite: number,
	-- Dunst (Atmosphere)
	dunstFarbe: Color3,
	dunstFern: Color3,
	dunstDichte: number,
	dunst: number,
	glanz: number,
	-- Licht (Lighting)
	umgebung: Color3,
	draussen: Color3,
	sonnenTon: Color3,
	belichtung: number,
	lichtStaerke: number,
	-- Wolken (Clouds)
	wolken: Color3,
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

----------------------------------------------------------------------
-- Stimmungen
----------------------------------------------------------------------

-- Nacht: kühles Blau, Lampen und Fenster leuchten warm
local NACHT: Werte = {
	tint = rgb(214, 224, 255),
	helligkeit = 0.04,
	kontrast = 0.06,
	saettigung = 0,
	leuchten = 0.8,
	leuchtGroesse = 28,
	leuchtSchwelle = 1.3,
	strahlen = 0,
	strahlenBreite = 0.5,
	dunstFarbe = rgb(92, 112, 176),
	dunstFern = rgb(38, 50, 104),
	dunstDichte = 0.34,
	dunst = 1.2,
	glanz = 0,
	umgebung = rgb(66, 74, 112),
	draussen = rgb(104, 118, 172),
	sonnenTon = rgb(0, 6, 24),
	belichtung = 0.1,
	lichtStaerke = 2,
	wolken = rgb(112, 122, 165),
}

-- Kurz vor Sonnenaufgang: Flieder und Violett
local VORMORGEN: Werte = {
	tint = rgb(222, 216, 255),
	helligkeit = 0.04,
	kontrast = 0.06,
	saettigung = 0.02,
	leuchten = 0.72,
	leuchtGroesse = 28,
	leuchtSchwelle = 1.4,
	strahlen = 0.02,
	strahlenBreite = 0.6,
	dunstFarbe = rgb(160, 142, 205),
	dunstFern = rgb(86, 70, 140),
	dunstDichte = 0.33,
	dunst = 1.7,
	glanz = 0.3,
	umgebung = rgb(82, 78, 116),
	draussen = rgb(118, 114, 168),
	sonnenTon = rgb(16, 8, 30),
	belichtung = 0.1,
	lichtStaerke = 2.1,
	wolken = rgb(205, 172, 205),
}

-- Morgenrot: rosa-orange
local MORGENROT: Werte = {
	tint = rgb(255, 228, 214),
	helligkeit = 0.03,
	kontrast = 0.07,
	saettigung = 0.15,
	leuchten = 0.6,
	leuchtGroesse = 30,
	leuchtSchwelle = 1.6,
	strahlen = 0.16,
	strahlenBreite = 0.82,
	dunstFarbe = rgb(255, 192, 178),
	dunstFern = rgb(206, 124, 150),
	dunstDichte = 0.32,
	dunst = 2,
	glanz = 1.2,
	umgebung = rgb(112, 98, 110),
	draussen = rgb(162, 140, 150),
	sonnenTon = rgb(60, 28, 14),
	belichtung = 0.06,
	lichtStaerke = 2.3,
	wolken = rgb(255, 206, 198),
}

-- Vormittag: frisch und leicht warm
local VORMITTAG: Werte = {
	tint = rgb(255, 248, 240),
	helligkeit = 0.02,
	kontrast = 0.07,
	saettigung = 0.12,
	leuchten = 0.45,
	leuchtGroesse = 26,
	leuchtSchwelle = 1.85,
	strahlen = 0.1,
	strahlenBreite = 0.7,
	dunstFarbe = rgb(214, 226, 252),
	dunstFern = rgb(150, 166, 214),
	dunstDichte = 0.29,
	dunst = 1.5,
	glanz = 0.7,
	umgebung = rgb(104, 104, 118),
	draussen = rgb(140, 146, 168),
	sonnenTon = rgb(22, 14, 4),
	belichtung = 0.02,
	lichtStaerke = 2.55,
	wolken = rgb(255, 250, 246),
}

-- Mittag: klar, hell, weite Sicht (gleiche Werte wie die Grundwerte auf dem Server)
local MITTAG: Werte = {
	tint = rgb(255, 253, 248),
	helligkeit = 0.02,
	kontrast = 0.08,
	saettigung = 0.1,
	leuchten = 0.4,
	leuchtGroesse = 24,
	leuchtSchwelle = 1.9,
	strahlen = 0.06,
	strahlenBreite = 0.6,
	dunstFarbe = rgb(200, 222, 255),
	dunstFern = rgb(140, 165, 220),
	dunstDichte = 0.27,
	dunst = 1.3,
	glanz = 0.4,
	umgebung = rgb(104, 106, 120),
	draussen = rgb(138, 146, 170),
	sonnenTon = rgb(16, 12, 4),
	belichtung = 0,
	lichtStaerke = 2.7,
	wolken = rgb(255, 255, 255),
}

-- Nachmittag: goldener
local NACHMITTAG: Werte = {
	tint = rgb(255, 246, 232),
	helligkeit = 0.02,
	kontrast = 0.08,
	saettigung = 0.13,
	leuchten = 0.45,
	leuchtGroesse = 26,
	leuchtSchwelle = 1.8,
	strahlen = 0.1,
	strahlenBreite = 0.72,
	dunstFarbe = rgb(232, 222, 242),
	dunstFern = rgb(172, 160, 212),
	dunstDichte = 0.28,
	dunst = 1.6,
	glanz = 0.9,
	umgebung = rgb(110, 104, 116),
	draussen = rgb(150, 146, 162),
	sonnenTon = rgb(34, 20, 6),
	belichtung = 0.02,
	lichtStaerke = 2.55,
	wolken = rgb(255, 244, 234),
}

-- Abendrot: kräftiges Warm-Orange mit rosa Himmel
local ABENDROT: Werte = {
	tint = rgb(255, 220, 196),
	helligkeit = 0.03,
	kontrast = 0.09,
	saettigung = 0.18,
	leuchten = 0.62,
	leuchtGroesse = 32,
	leuchtSchwelle = 1.55,
	strahlen = 0.2,
	strahlenBreite = 0.9,
	dunstFarbe = rgb(255, 172, 144),
	dunstFern = rgb(212, 108, 132),
	dunstDichte = 0.32,
	dunst = 2.2,
	glanz = 1.5,
	umgebung = rgb(116, 94, 104),
	draussen = rgb(166, 132, 140),
	sonnenTon = rgb(78, 32, 8),
	belichtung = 0.06,
	lichtStaerke = 2.3,
	wolken = rgb(255, 186, 170),
}

-- Dämmerung: die "blaue Stunde" mit violettem Himmel
local DAEMMERUNG: Werte = {
	tint = rgb(228, 216, 255),
	helligkeit = 0.04,
	kontrast = 0.07,
	saettigung = 0.05,
	leuchten = 0.75,
	leuchtGroesse = 30,
	leuchtSchwelle = 1.4,
	strahlen = 0.03,
	strahlenBreite = 0.6,
	dunstFarbe = rgb(142, 120, 192),
	dunstFern = rgb(80, 60, 130),
	dunstDichte = 0.33,
	dunst = 1.7,
	glanz = 0.3,
	umgebung = rgb(80, 74, 112),
	draussen = rgb(114, 108, 164),
	sonnenTon = rgb(18, 8, 32),
	belichtung = 0.1,
	lichtStaerke = 2.05,
	wolken = rgb(176, 146, 196),
}

-- Um diese Uhrzeiten ist die jeweilige Stimmung ganz erreicht, dazwischen wird weich überblendet.
-- Sortiert nach Uhrzeit, der erste Eintrag muss bei 0 Uhr liegen.
local VERLAUF: { { zeit: number, werte: Werte } } = {
	{ zeit = 0, werte = NACHT },
	{ zeit = 4.4, werte = NACHT },
	{ zeit = 5.4, werte = VORMORGEN },
	{ zeit = 6.4, werte = MORGENROT },
	{ zeit = 8.2, werte = VORMITTAG },
	{ zeit = 11.5, werte = MITTAG },
	{ zeit = 14.5, werte = MITTAG },
	{ zeit = 16.4, werte = NACHMITTAG },
	{ zeit = 17.9, werte = ABENDROT },
	{ zeit = 19, werte = DAEMMERUNG },
	{ zeit = 20.3, werte = NACHT },
}

----------------------------------------------------------------------
-- Instanzen vom Server
----------------------------------------------------------------------

local atmosphaere: Atmosphere? = nil
local leuchten: BloomEffect? = nil
local farbe: ColorCorrectionEffect? = nil
local sonnenstrahlen: SunRaysEffect? = nil
local wolken: Clouds? = nil

local function kindMit(eltern: Instance?, name: string, klasse: string): Instance?
	if not eltern then
		return nil
	end
	local kind = eltern:FindFirstChild(name)
	if kind and kind:IsA(klasse) then
		return kind
	end
	return nil
end

-- Sucht nur, was noch fehlt (oder inzwischen entfernt wurde)
local function sucheInstanzen()
	if not (atmosphaere and atmosphaere.Parent == Lighting) then
		atmosphaere = kindMit(Lighting, NAME_ATMOSPHAERE, "Atmosphere") :: Atmosphere?
	end
	if not (leuchten and leuchten.Parent == Lighting) then
		leuchten = kindMit(Lighting, NAME_LEUCHTEN, "BloomEffect") :: BloomEffect?
	end
	if not (farbe and farbe.Parent == Lighting) then
		farbe = kindMit(Lighting, NAME_FARBE, "ColorCorrectionEffect") :: ColorCorrectionEffect?
	end
	if not (sonnenstrahlen and sonnenstrahlen.Parent == Lighting) then
		sonnenstrahlen = kindMit(Lighting, NAME_SONNENSTRAHLEN, "SunRaysEffect") :: SunRaysEffect?
	end
	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if not (wolken and terrain and wolken.Parent == terrain) then
		wolken = kindMit(terrain, NAME_WOLKEN, "Clouds") :: Clouds?
	end
end

----------------------------------------------------------------------
-- Überblenden
----------------------------------------------------------------------

local function zahl(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function kreisAbstand(a: number, b: number): number
	local d = math.abs(a - b) % 24
	return math.min(d, 24 - d)
end

-- Welche zwei Stimmungen gelten gerade, und wie weit ist es von der ersten zur zweiten (0..1)?
local function abschnitt(uhr: number): (Werte, Werte, number)
	local anzahl = #VERLAUF
	for i = anzahl, 1, -1 do
		local a = VERLAUF[i]
		if uhr >= a.zeit then
			local b = if i == anzahl then VERLAUF[1] else VERLAUF[i + 1]
			local ende = if i == anzahl then b.zeit + 24 else b.zeit
			local t = math.clamp((uhr - a.zeit) / math.max(ende - a.zeit, 0.001), 0, 1)
			return a.werte, b.werte, t * t * (3 - 2 * t) -- weich ein- und ausblenden
		end
	end
	return MITTAG, MITTAG, 0
end

local function wendeAn(uhr: number)
	sucheInstanzen()
	local a, b, t = abschnitt(uhr % 24)

	local cc = farbe
	if cc then
		cc.TintColor = a.tint:Lerp(b.tint, t)
		cc.Brightness = zahl(a.helligkeit, b.helligkeit, t)
		cc.Contrast = zahl(a.kontrast, b.kontrast, t)
		cc.Saturation = zahl(a.saettigung, b.saettigung, t)
	end

	local bloom = leuchten
	if bloom then
		bloom.Intensity = zahl(a.leuchten, b.leuchten, t)
		bloom.Size = zahl(a.leuchtGroesse, b.leuchtGroesse, t)
		bloom.Threshold = zahl(a.leuchtSchwelle, b.leuchtSchwelle, t)
	end

	local strahlen = sonnenstrahlen
	if strahlen then
		strahlen.Intensity = zahl(a.strahlen, b.strahlen, t)
		strahlen.Spread = zahl(a.strahlenBreite, b.strahlenBreite, t)
	end

	local dunst = atmosphaere
	if dunst then
		dunst.Color = a.dunstFarbe:Lerp(b.dunstFarbe, t)
		dunst.Decay = a.dunstFern:Lerp(b.dunstFern, t)
		dunst.Density = zahl(a.dunstDichte, b.dunstDichte, t)
		dunst.Haze = zahl(a.dunst, b.dunst, t)
		dunst.Glare = zahl(a.glanz, b.glanz, t)
	end

	local himmelWolken = wolken
	if himmelWolken then
		himmelWolken.Color = a.wolken:Lerp(b.wolken, t)
	end

	Lighting.Ambient = a.umgebung:Lerp(b.umgebung, t)
	Lighting.OutdoorAmbient = a.draussen:Lerp(b.draussen, t)
	Lighting.ColorShift_Top = a.sonnenTon:Lerp(b.sonnenTon, t)
	Lighting.ExposureCompensation = zahl(a.belichtung, b.belichtung, t)
	Lighting.Brightness = zahl(a.lichtStaerke, b.lichtStaerke, t)
end

local letzteUhr = -100
local naechstesMal = 0
local fehlerZahl = 0

local function schritt()
	local uhr = Lighting.ClockTime
	local jetzt = os.clock()
	if kreisAbstand(uhr, letzteUhr) < MIN_AENDERUNG and jetzt < naechstesMal then
		return -- nichts Neues: keine Arbeit, keine neuen Werte
	end
	letzteUhr = uhr
	naechstesMal = jetzt + SPAETESTENS

	local ok, fehler = pcall(wendeAn, uhr)
	if not ok then
		fehlerZahl += 1
		if fehlerZahl <= 3 then
			warn("[Stimmung] " .. tostring(fehler))
		end
	end
end

----------------------------------------------------------------------
-- Geländefarben (Sicherheitsnetz)
----------------------------------------------------------------------

-- Der Server färbt das Gelände und merkt sich die Farben als Attribute "Farbe_<Material>" am Terrain.
-- Hier werden sie zusätzlich lokal gesetzt, falls die Farben vom Server nicht ankommen sollten.
local materialNachName: { [string]: Enum.Material } = {}
for _, material in Enum.Material:GetEnumItems() do
	materialNachName[material.Name] = material
end

local function gelaendeFarbe(terrain: Terrain, attribut: string)
	if string.sub(attribut, 1, 6) ~= "Farbe_" then
		return
	end
	local wert = terrain:GetAttribute(attribut)
	local material = materialNachName[string.sub(attribut, 7)]
	if typeof(wert) ~= "Color3" or not material then
		return
	end
	pcall(function()
		if terrain:GetMaterialColor(material) ~= wert then
			terrain:SetMaterialColor(material, wert)
		end
	end)
end

-- Läuft in einem eigenen Thread: Das Terrain ist beim Start evtl. noch nicht angekommen
local function beobachteGelaende()
	local gefunden = Workspace:FindFirstChildOfClass("Terrain") or Workspace:WaitForChild("Terrain", 15)
	if not (gefunden and gefunden:IsA("Terrain")) then
		return
	end
	local terrain = gefunden :: Terrain
	for attribut in terrain:GetAttributes() do
		gelaendeFarbe(terrain, attribut)
	end
	terrain.AttributeChanged:Connect(function(attribut)
		gelaendeFarbe(terrain, attribut)
	end)
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

local gestartet = false

-- Wartet nie: Alles, was auf den Server warten muss, holt sich der Heartbeat später selbst.
function Stimmung.start()
	if gestartet then
		return
	end
	gestartet = true

	task.spawn(beobachteGelaende)
	RunService.Heartbeat:Connect(schritt)
end

return Stimmung
