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
--
-- Im Bergwerk hinter der Kristallhöhle (Durchgang und Glitzerdom) kommt die Höhlenstimmung dazu
-- (Abschnitt "Höhlenstimmung"): dunkel, damit die Kristalle leuchten. In den Stollen der Mine ist es ganz
-- dunkel (Grubenstimmung). In beiden leuchtet die Helmlampe der eigenen Figur einen kleinen Umkreis aus.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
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

----------------------------------------------------------------------
-- Höhlenstimmung (Durchgang und Glitzerdom hinter der Kristallhöhle im Bergwerk)
----------------------------------------------------------------------
-- Steht die Kamera im Durchgang oder im Glitzerdom (Weltkarte.imBerg), mischt wendeAn die Tageswerte
-- weich (HOEHLE_UEBERGANG Sekunden) zu HOEHLE: dunkles Violett statt Himmelslicht, damit die Kristalle
-- leuchten. Dazu:
--   * Höhle erwacht: Die Lichter mit Tag GlitzerLicht leuchten mit 15 % ihrer Grundhelligkeit, bis man zum
--     ersten Mal (je Sitzung) im Glitzerdom ist; dann werden sie in 2 s hell und das Leuchten pulst einmal.
--   * Atmen: In der Höhle schwankt jedes Licht leicht (je Licht eigener Takt).
--   * Helmlampe: ein warmes Licht am Kopf des eigenen Glibbs, nur im Berg, nur für einen selbst (lokal).
-- Grubenstimmung (Hauptstollen, Erzgang, Vorhalle, Nordstollen, Tiefe Kammer): kein Himmels- und Umgebungslicht,
-- die Mine ist stockdunkel. Nur die eigene Helmlampe leuchtet einen kleinen Umkreis aus (GRUBE_LAMPE).
-- Geprüft wird höchstens 10-mal je Sekunde; ohne Figur, Kamera oder Lichter passiert einfach nichts.

local HOEHLE = {
	tint = rgb(246, 240, 255),
	helligkeit = 0,
	kontrast = 0.1,
	saettigung = 0.15,
	leuchten = 0.7,
	leuchtGroesse = 24,
	leuchtSchwelle = 1.3,
	umgebung = rgb(26, 20, 40),
	draussen = rgb(26, 20, 40),
	belichtung = 0,
	umweltGlanz = 0.2, -- Lighting.EnvironmentSpecularScale (keine Himmelsspiegelung im Berg)
	umweltLicht = 0.2, -- Lighting.EnvironmentDiffuseScale
	-- Atmosphere: Der Tages-Dunst färbt jede Fläche je nach Entfernung, auch im Berg (ferne Domwände würden
	-- milchig). Fast kein Dunst, dunkle Farbe wie das Höhlenlicht.
	dunstFarbe = rgb(26, 20, 40),
	dunstDichte = 0.05,
	dunst = 0,
	glanz = 0,
}
local HOEHLEN = { Durchgang = true, Glitzerdom = true } -- Ids aus Weltkarte.Hohlraeume
-- Grubenstimmung: stockdunkel, nur die Helmlampe leuchtet (gleiche Felder wie HOEHLE)
local GRUBE = {
	tint = rgb(255, 244, 230),
	helligkeit = 0,
	kontrast = 0.12,
	saettigung = -0.05,
	leuchten = 0.5,
	leuchtGroesse = 18,
	leuchtSchwelle = 1.6,
	umgebung = rgb(0, 0, 0),
	draussen = rgb(0, 0, 0),
	belichtung = -0.2,
	umweltGlanz = 0,
	umweltLicht = 0,
	dunstFarbe = rgb(0, 0, 0),
	dunstDichte = 0,
	dunst = 0,
	glanz = 0,
}
local GRUBEN = { Hauptstollen = true, Erzgang = true, Kristallhoehle = true, Nordstollen = true, TiefeKammer = true }
-- Helmlampe: in der Grube kräftig mit kleinem Umkreis und Schatten (scheint nicht durch Wände), in der Höhle
-- schwächer (dort leuchten die Kristalle)
local GRUBE_LAMPE = { reichweite = 11, staerke = 1.8, schatten = true }
local HOEHLE_LAMPE = { reichweite = 12, staerke = 0.8, schatten = false }
local HOEHLE_UEBERGANG = 1.2 -- Sekunden für den Wechsel hinein oder hinaus
local HOEHLE_TAKT = 0.1 -- Sekunden zwischen zwei Prüfungen (Kamera-Ort, Lichter, Laterne)
local TAG_LICHT = "GlitzerLicht"
local SCHLAF = 0.15 -- so hell sind die Lichter, bis die Höhle erwacht
local ERWACHEN = 2 -- Sekunden, bis sie ganz hell sind
local PULS_DAUER = 2.5 -- dabei pulst das Leuchten (Bloom) einmal auf und ab
-- Bloom beim Puls: Intensity geht in Roblox nur bis 1 (mehr wird abgeschnitten), darum leuchtet der Puls
-- vor allem über eine kleinere Schwelle (mehr Flächen glühen) und einen größeren Schein
local PULS_LEUCHTEN = 0.3 -- Intensity 0,7 -> 1,0 -> 0,7
local PULS_SCHWELLE = 0.5 -- Threshold 1,3 -> 0,8 -> 1,3
local PULS_GROESSE = 16 -- Size 24 -> 40 -> 24
local ATMEN = 0.12 -- Lichter schwanken um 12 %
local LATERNE_ORT = Vector3.new(0, 2.6, -0.6) -- Helmlampe: auf Kopfhöhe, etwas nach vorn (HumanoidRootPart)

local hoehle = 0 -- 0 = draußen, 1 = ganz in der Höhle (geht linear, gezeigt wird weich)
local grube = 0 -- 0 = draußen, 1 = ganz in der dunklen Grube
local erwachtAb: number? = nil -- os.clock(), als die Höhle erwacht ist (nil = schläft noch)
local naechsteHoehlenPruefung = 0
local letzteHoehlenPruefung = os.clock()
local lichter: { [Instance]: { grund: number, phase: number, takt: number } } = {}
local lichterAtmen = false -- standen die Lichter beim letzten Mal auf "atmen"?
local lichterFaktor = -1 -- zuletzt gesetzter Faktor ohne Atmen (-1 = noch nie)
local laterne: PointLight? = nil
local umweltBasis: { glanz: number, licht: number }? = nil -- Werte vor der Höhle (EnvironmentScale)

local weltkarte: any = nil
local weltkarteGesucht = false
-- Weltkarte erst bei Bedarf laden (wartet nie; fehlt sie, gibt es keine Höhlenstimmung)
local function holeWeltkarte(): any
	if weltkarteGesucht then
		return weltkarte
	end
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local modul = shared and shared:FindFirstChild("Weltkarte")
	if not modul then
		return nil -- später noch einmal versuchen
	end
	weltkarteGesucht = true
	local ok, w = pcall(require, modul)
	if ok and type(w) == "table" and type(w.imBerg) == "function" then
		weltkarte = w
	end
	return weltkarte
end

local function weich(t: number): number
	return t * t * (3 - 2 * t)
end

-- Wie hell sind die Glitzer-Lichter gerade (ohne Atmen)? 0,15 schlafend, dann in ERWACHEN Sekunden bis 1
local function erwachFaktor(jetzt: number): number
	local ab = erwachtAb
	if not ab then
		return SCHLAF
	end
	local t = math.clamp((jetzt - ab) / ERWACHEN, 0, 1)
	return zahl(SCHLAF, 1, weich(t))
end

-- Stärke des Leuchtens (Bloom) beim Erwachen: 0 -> 1 -> 0 in PULS_DAUER Sekunden
local function puls(jetzt: number): number
	local ab = erwachtAb
	if not ab or jetzt - ab >= PULS_DAUER then
		return 0
	end
	return math.sin(math.pi * (jetzt - ab) / PULS_DAUER)
end

-- Ein Licht mit Tag GlitzerLicht ist da (auch nachgestreamt): Grundhelligkeit merken und gleich dämpfen
local function lichtDazu(inst: Instance)
	if not inst:IsA("Light") or lichter[inst] then
		return
	end
	local licht = inst :: Light
	local grund = licht:GetAttribute("Grundhelligkeit")
	if type(grund) ~= "number" then
		grund = licht.Brightness
	end
	-- Takt und Versatz aus dem Namen des Ankers (jedes Licht atmet anders, aber immer gleich)
	local name = if licht.Parent then licht.Parent.Name else licht.Name
	local summe = 0
	for i = 1, #name do
		summe = (summe * 31 + string.byte(name, i)) % 100003
	end
	lichter[inst] = {
		grund = grund :: number,
		phase = (summe % 628) / 100,
		takt = 4 + (summe % 201) / 100,
	}
	licht.Brightness = (grund :: number) * erwachFaktor(os.clock())
end

local function lichtWeg(inst: Instance)
	lichter[inst] = nil
end

-- Lichter setzen: in der Höhle mit Atmen (jeder Takt), draußen nur, wenn sich der Faktor ändert
local function stelleLichter(jetzt: number)
	local faktor = erwachFaktor(jetzt)
	local atmen = hoehle > 0.5
	if not atmen and not lichterAtmen and math.abs(faktor - lichterFaktor) < 1e-4 then
		return
	end
	lichterAtmen = atmen
	lichterFaktor = faktor
	for inst, l in lichter do
		local wert = l.grund * faktor
		if atmen then
			wert *= 1 + ATMEN * math.sin(2 * math.pi * jetzt / l.takt + l.phase)
		end
		local licht = inst :: Light
		if licht.Parent and licht.Brightness ~= wert then
			licht.Brightness = wert
		end
	end
end

-- Helmlampe am eigenen HumanoidRootPart (nur lokal, die anderen sehen sie nicht), an im Berg
local function stelleLaterne(an: boolean, werte: { reichweite: number, staerke: number, schatten: boolean }?)
	local spieler = Players.LocalPlayer
	local figur = spieler and spieler.Character
	local wurzel = figur and figur:FindFirstChild("HumanoidRootPart")
	local alt = laterne
	if alt and (not wurzel or not alt.Parent or alt.Parent.Parent ~= wurzel) then
		-- neue Figur (oder keine): die alte Laterne gehört nicht mehr dazu
		if alt.Parent then
			alt.Parent:Destroy()
		end
		laterne = nil
	end
	if not an or not wurzel or not wurzel:IsA("BasePart") then
		if laterne then
			laterne.Enabled = false
		end
		return
	end
	if not laterne then
		local halter = Instance.new("Attachment")
		halter.Name = "GlibbLaterne"
		halter.Position = LATERNE_ORT
		local licht = Instance.new("PointLight")
		licht.Range = HOEHLE_LAMPE.reichweite
		licht.Brightness = HOEHLE_LAMPE.staerke
		licht.Color = rgb(255, 236, 214)
		licht.Shadows = false
		licht.Parent = halter
		halter.Parent = wurzel
		laterne = licht
	end
	local licht = laterne :: PointLight
	local w = werte or HOEHLE_LAMPE
	if licht.Range ~= w.reichweite then
		licht.Range = w.reichweite
	end
	if licht.Brightness ~= w.staerke then
		licht.Brightness = w.staerke
	end
	if licht.Shadows ~= w.schatten then
		licht.Shadows = w.schatten
	end
	if not licht.Enabled then
		licht.Enabled = true
	end
end

-- Liegt der Punkt im Glitzerdom?
local function imDom(w: any, p: Vector3?): boolean
	if not p then
		return false
	end
	local k = w.imBerg(p.X, p.Y, p.Z)
	return k ~= nil and k.id == "Glitzerdom"
end

-- Prüfung (höchstens 10-mal je Sekunde). Liefert true, wenn sich die Stimmung sichtbar geändert hat.
local function hoehlenSchritt(jetzt: number): boolean
	local dt = math.min(jetzt - letzteHoehlenPruefung, 0.5)
	letzteHoehlenPruefung = jetzt
	local w = holeWeltkarte()
	local kamera = Workspace.CurrentCamera
	local ort = if kamera then kamera.CFrame.Position else nil
	local ziel, zielGrube = 0, 0
	if w and ort then
		local k = w.imBerg(ort.X, ort.Y, ort.Z)
		if k and HOEHLEN[k.id] then
			ziel = 1
		elseif k and GRUBEN[k.id] then
			zielGrube = 1
		end
	end
	local vorher, vorherGrube = hoehle, grube
	if hoehle < ziel then
		hoehle = math.min(ziel, hoehle + dt / HOEHLE_UEBERGANG)
	elseif hoehle > ziel then
		hoehle = math.max(ziel, hoehle - dt / HOEHLE_UEBERGANG)
	end
	if grube < zielGrube then
		grube = math.min(zielGrube, grube + dt / HOEHLE_UEBERGANG)
	elseif grube > zielGrube then
		grube = math.max(zielGrube, grube - dt / HOEHLE_UEBERGANG)
	end
	-- Erwachen: das erste Mal im Glitzerdom (Kamera oder eigener Glibb)
	if w and not erwachtAb then
		local spieler = Players.LocalPlayer
		local figur = spieler and spieler.Character
		local wurzel = figur and figur:FindFirstChild("HumanoidRootPart")
		local glibb = if wurzel and wurzel:IsA("BasePart") then wurzel.Position else nil
		if imDom(w, ort) or imDom(w, glibb) then
			erwachtAb = jetzt
		end
	end
	stelleLichter(jetzt)
	if hoehle > 0.5 or grube > 0.5 or laterne then
		stelleLaterne(hoehle > 0.5 or grube > 0.5, if grube > 0.5 then GRUBE_LAMPE else HOEHLE_LAMPE)
	end
	return math.abs(hoehle - vorher) > 0.01
		or (hoehle > 0 and puls(jetzt) > 0)
		or (vorher > 0 and hoehle == 0)
		or math.abs(grube - vorherGrube) > 0.01
		or (vorherGrube > 0 and grube == 0)
end

-- Mischt die Tageswerte (schon gesetzt) zur Höhlen- oder Grubenstimmung, Anteil m (0..1)
local function mischeHoehle(m: number, jetzt: number, ziel: typeof(HOEHLE)?)
	local werte = ziel or HOEHLE
	local cc = farbe
	if cc then
		cc.TintColor = cc.TintColor:Lerp(werte.tint, m)
		cc.Brightness = zahl(cc.Brightness, werte.helligkeit, m)
		cc.Contrast = zahl(cc.Contrast, werte.kontrast, m)
		cc.Saturation = zahl(cc.Saturation, werte.saettigung, m)
	end
	local bloom = leuchten
	if bloom then
		local p = puls(jetzt) * m
		bloom.Intensity = math.min(1, zahl(bloom.Intensity, werte.leuchten, m) + PULS_LEUCHTEN * p)
		bloom.Size = zahl(bloom.Size, werte.leuchtGroesse, m) + PULS_GROESSE * p
		bloom.Threshold = zahl(bloom.Threshold, werte.leuchtSchwelle, m) - PULS_SCHWELLE * p
	end
	Lighting.Ambient = Lighting.Ambient:Lerp(werte.umgebung, m)
	Lighting.OutdoorAmbient = Lighting.OutdoorAmbient:Lerp(werte.draussen, m)
	Lighting.ExposureCompensation = zahl(Lighting.ExposureCompensation, werte.belichtung, m)
	-- Dunst: wendeAn schreibt vorher die Tageswerte, beim Hinausgehen kommen sie also von selbst zurück
	local d = atmosphaere
	if d then
		d.Color = d.Color:Lerp(werte.dunstFarbe, m)
		d.Density = zahl(d.Density, werte.dunstDichte, m)
		d.Haze = zahl(d.Haze, werte.dunst, m)
		d.Glare = zahl(d.Glare, werte.glanz, m)
	end
	-- Umgebungs-Spiegelung: Werte von draußen merken und beim Hinausgehen zurückgeben
	local basis = umweltBasis
	if not basis then
		basis = { glanz = Lighting.EnvironmentSpecularScale, licht = Lighting.EnvironmentDiffuseScale }
		umweltBasis = basis
	end
	local b = basis :: { glanz: number, licht: number }
	Lighting.EnvironmentSpecularScale = zahl(b.glanz, werte.umweltGlanz, m)
	Lighting.EnvironmentDiffuseScale = zahl(b.licht, werte.umweltLicht, m)
end

local function umweltZurueck()
	local b = umweltBasis
	if b then
		Lighting.EnvironmentSpecularScale = b.glanz
		Lighting.EnvironmentDiffuseScale = b.licht
		umweltBasis = nil
	end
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

	-- Höhlen- und Grubenstimmung obendrauf (weich ein- und ausgeblendet)
	if grube > 0 then
		mischeHoehle(weich(grube), os.clock(), GRUBE)
	end
	if hoehle > 0 then
		mischeHoehle(weich(hoehle), os.clock())
	end
	if hoehle <= 0 and grube <= 0 then
		umweltZurueck()
	end
end

local letzteUhr = -100
local naechstesMal = 0
local fehlerZahl = 0

local function schritt()
	local uhr = Lighting.ClockTime
	local jetzt = os.clock()
	-- Höhle: höchstens 10-mal je Sekunde nachsehen; ändert sich die Stimmung, gleich neu mischen
	local hoehleNeu = false
	if jetzt >= naechsteHoehlenPruefung then
		naechsteHoehlenPruefung = jetzt + HOEHLE_TAKT
		local ok, ergebnis = pcall(hoehlenSchritt, jetzt)
		if ok then
			hoehleNeu = ergebnis == true
		else
			fehlerZahl += 1
			if fehlerZahl <= 3 then
				warn("[Stimmung] Höhle: " .. tostring(ergebnis))
			end
		end
	end
	if not hoehleNeu and kreisAbstand(uhr, letzteUhr) < MIN_AENDERUNG and jetzt < naechstesMal then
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
	-- Glitzer-Lichter der Höhle, auch die, die erst später ankommen (Streaming)
	local ok, fehler = pcall(function()
		CollectionService:GetInstanceAddedSignal(TAG_LICHT):Connect(lichtDazu)
		CollectionService:GetInstanceRemovedSignal(TAG_LICHT):Connect(lichtWeg)
		for _, inst in CollectionService:GetTagged(TAG_LICHT) do
			lichtDazu(inst)
		end
	end)
	if not ok then
		warn("[Stimmung] Glitzer-Lichter: " .. tostring(fehler))
	end
	RunService.Heartbeat:Connect(schritt)
end

return Stimmung
