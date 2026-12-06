-- Licht, Himmel und Tag-Nacht-Wechsel von Jelly Harbor (Server).
--
-- 1. Beim Start werden Himmel (Sonne, Mond, Sterne), Wolken, Dunst und die Bildeffekte (Leuchten,
--    Farbkorrektur, Sonnenstrahlen, ein Hauch Tiefenschärfe) eingestellt. Die Instanzen bekommen feste
--    Namen (siehe NAMEN). src/client/Stimmung.luau findet sie darüber und färbt sie auf jedem
--    Bildschirm passend zur Tageszeit um: Morgenrot, klarer Mittag, Abendrot, blaue Nacht.
-- 2. Das Gelände bekommt Pastellfarben, das Meer wird türkis, ein leichter Wind treibt die Wolken.
-- 3. Die Uhr läuft: Ein ganzer Tag dauert Config.TagLaenge Sekunden. In der tiefen Nacht läuft sie
--    doppelt so schnell, damit es nicht zu lange dunkel bleibt. Geschrieben wird nur alle 0,25 s.
-- 4. Abends gehen Laternen (Tag "Nachtlicht") und viele Fenster (Tag "Fensterlicht") an, morgens
--    wieder aus. Nicht alle auf einmal: Jede Lampe und jedes Fenster hat eine eigene, feste Schaltzeit.
--    Manche Fenster gehen vor Mitternacht aus, ein paar Frühaufsteher machen morgens früh Licht.
--    Geschrieben wird nur, wenn eine Lampe oder ein Fenster wirklich umschaltet.
--
-- Ausprobieren in Studio: Während "Play" oben auf die Server-Ansicht umschalten und bei Lighting die
-- Eigenschaft ClockTime ändern (z. B. 18 für Abendrot, 23 für Nacht). Die Uhr läuft von dort weiter.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local Atmosphaere = {}

-- Namen der Licht-Instanzen. src/client/Stimmung.luau sucht genau diese Namen: bei Änderung beide anpassen.
local NAMEN = {
	Himmel = "JellyHimmel", -- Sky (in Lighting)
	Atmosphaere = "JellyAtmosphaere", -- Atmosphere (in Lighting)
	Leuchten = "JellyLeuchten", -- BloomEffect (in Lighting)
	Farbe = "JellyFarbe", -- ColorCorrectionEffect (in Lighting)
	Sonnenstrahlen = "JellySonnenstrahlen", -- SunRaysEffect (in Lighting)
	Tiefe = "JellyTiefe", -- DepthOfFieldEffect (in Lighting)
	Wolken = "JellyWolken", -- Clouds (in Workspace.Terrain)
}

local TAG_LAMPE = "Nachtlicht"
local TAG_FENSTER = "Fensterlicht"

-- Uhr
local TAKT = 0.25 -- Sekunden zwischen zwei Uhr-Schritten (nicht jedes Frame, das spart Netzwerk)
local START_UHRZEIT = 9.5 -- Uhrzeit beim Serverstart: sonniger Vormittag
local NACHT_TEMPO = 2 -- so viel schneller läuft die Uhr in der tiefen Nacht ...
local SCHNELL_AB = 20 -- ... ab 20 Uhr ...
local SCHNELL_BIS = 4.5 -- ... bis 4:30 Uhr

-- Nacht: vor etwa 6:18 Uhr oder ab 18 Uhr (Attribut "Nacht" an Lighting)
local NACHT_AB = 18
local NACHT_BIS = 6.3

-- Laternen gehen zwischen 17:54 und 18:15 Uhr an und zwischen 6:06 und 6:27 Uhr aus
local LAMPE_AN = 17.9
local LAMPE_AUS = 6.1
local LAMPE_VERSATZ = 0.35 -- Stunden, je Lampe fest verschieden

-- Fenster
local FENSTER_LICHT = Color3.fromRGB(255, 214, 150) -- warmes Zimmerlicht
local FENSTER_LICHT_WAERMER = Color3.fromRGB(255, 198, 138) -- für etwas Abwechslung
local NACHT_GLAS = Color3.fromRGB(38, 50, 92) -- dahin werden Fenster ohne Licht nachts getönt
local FENSTER_DUNKEL_AB = 18.2
local FENSTER_DUNKEL_BIS = 6
local LICHT_TRANSPARENZ = 0.15 -- leuchtende Fenster höchstens so durchsichtig, damit sie satt leuchten

-- Pastellige Geländefarben (die Farbe wird mit der Gelände-Textur gemischt, wirkt also etwas dunkler)
local GELAENDE_FARBEN = {
	{ material = "Grass", farbe = Color3.fromRGB(132, 202, 110) }, -- frisches Pastellgrün
	{ material = "LeafyGrass", farbe = Color3.fromRGB(116, 188, 100) },
	{ material = "Sand", farbe = Color3.fromRGB(236, 216, 170) }, -- warmes Hellbeige
	{ material = "Rock", farbe = Color3.fromRGB(150, 146, 158) }, -- helles Grau mit einem Hauch Flieder
	{ material = "Basalt", farbe = Color3.fromRGB(104, 70, 56) }, -- Schokolade (Krater des Puddingvulkans)
	{ material = "Ground", farbe = Color3.fromRGB(156, 124, 92) },
	{ material = "Mud", farbe = Color3.fromRGB(124, 98, 78) },
	-- Slate gibt es im Gelände nur als Höhlenwand von Durchgang und Glitzerdom (Gelaende.luau, MAT_RINDE):
	-- dunkles Violett, damit die Kristalle davor leuchten
	{ material = "Slate", farbe = Color3.fromRGB(66, 58, 88) },
	{ material = "Sandstone", farbe = Color3.fromRGB(222, 160, 98) }, -- Karamell (Hänge des Puddingvulkans)
	{ material = "Limestone", farbe = Color3.fromRGB(232, 224, 206) },
	-- Kies im Bachbett: dunkel und moosig. Hell sah er unter dem klaren Wasser wie ein gepflasterter Weg aus,
	-- das Wasser darüber war (besonders nachts) kaum zu sehen.
	{ material = "Cobblestone", farbe = Color3.fromRGB(78, 96, 90) },
	{ material = "Snow", farbe = Color3.fromRGB(240, 246, 255) }, -- bläulich weiß (hohe Berghänge)
}

local WASSER = {
	WaterColor = Color3.fromRGB(46, 162, 172), -- ruhiges Türkis (vorher 40, 188, 198: zu grell)
	WaterTransparency = 0.55, -- 0.3 war zu deckend und zu grell
	WaterReflectance = 0.4,
	WaterWaveSize = 0.12,
	WaterWaveSpeed = 7,
}

type Lampe = {
	instanz: Instance,
	tagMaterial: Enum.Material?, -- nil, wenn das markierte Ding kein Teil ist (dann nur Lichter schalten)
	an: number,
	aus: number,
	zustand: boolean?, -- true = leuchtet, nil = noch nie geschaltet
}

type Fenster = {
	teil: BasePart,
	tagFarbe: Color3,
	nachtFarbe: Color3,
	lichtFarbe: Color3,
	tagMaterial: Enum.Material,
	tagTransparenz: number,
	machtLicht: boolean,
	an: number,
	aus: number,
	zustand: string?, -- "tag", "dunkel" oder "licht"
}

local lampen: { [Instance]: Lampe } = {}
local fenster: { [Instance]: Fenster } = {}

local aktuelleUhr = START_UHRZEIT
local geschrieben = START_UHRZEIT -- zuletzt in Lighting.ClockTime geschriebener Wert
local letzterSchritt = 0
local sekundenProStunde = 50 -- reale Sekunden pro Spielstunde am Tag, wird in init berechnet
local nachtJetzt: boolean? = nil
local gestartet = false
local fehlerZahl = 0

-- Alle Materialien nach Namen, um gespeicherte Namen ohne Fehler zurückzuverwandeln
local materialNachName: { [string]: Enum.Material } = {}
for _, material in Enum.Material:GetEnumItems() do
	materialNachName[material.Name] = material
end

----------------------------------------------------------------------
-- Hilfsfunktionen
----------------------------------------------------------------------

local function melde(text: string)
	fehlerZahl += 1
	if fehlerZahl <= 8 then -- nicht die Ausgabe zuspammen
		warn("[Atmosphaere] " .. text)
	end
end

-- Setzt mehrere Eigenschaften. Klappt eine nicht, gibt es eine Warnung, der Rest wird trotzdem gesetzt.
local function setze(instanz: Instance, werte: { [string]: any })
	for eigenschaft, wert in werte do
		local ok, fehler = pcall(function()
			(instanz :: any)[eigenschaft] = wert
		end)
		if not ok then
			melde(instanz.Name .. "." .. eigenschaft .. ": " .. tostring(fehler))
		end
	end
end

-- Für Eigenschaften, die ein Skript evtl. nicht ändern darf: still versuchen.
local function versucheLeise(instanz: Instance, eigenschaft: string, wert: any)
	pcall(function()
		(instanz :: any)[eigenschaft] = wert
	end)
end

-- Holt die Instanz `name` der Klasse `klasse` aus `eltern`. Gibt es sie nicht, wird eine vorhandene
-- gleicher Klasse übernommen (z. B. "Bloom" aus der Baseplate-Vorlage) oder eine neue angelegt.
-- Weitere Instanzen derselben Klasse werden abgeschaltet oder entfernt, damit sich nichts doppelt
-- (zwei Bloom-Effekte würden sich addieren). Das betrifft nur das laufende Spiel, nicht den Ort in Studio.
local function hole(eltern: Instance, klasse: string, name: string): Instance
	local gefunden: Instance? = nil
	local mitName = eltern:FindFirstChild(name)
	if mitName and mitName.ClassName == klasse then
		gefunden = mitName
	else
		gefunden = eltern:FindFirstChildOfClass(klasse)
	end
	local instanz: Instance = if gefunden then gefunden else Instance.new(klasse)
	instanz.Name = name

	for _, kind in eltern:GetChildren() do
		if kind ~= instanz and kind.ClassName == klasse then
			if kind:IsA("PostEffect") then
				versucheLeise(kind, "Enabled", false)
			else
				kind:Destroy()
			end
		end
	end

	instanz.Parent = eltern
	return instanz
end

local function versuche(name: string, fn: () -> ())
	local ok, fehler = pcall(fn)
	if not ok then
		melde(name .. ": " .. tostring(fehler))
	end
end

-- Liegt die Uhrzeit im Zeitraum [von, bis)? Der Zeitraum darf über Mitternacht gehen (z. B. 18 bis 6).
local function zwischen(uhr: number, von: number, bis: number): boolean
	if von <= bis then
		return uhr >= von and uhr < bis
	end
	return uhr >= von or uhr < bis
end

-- Abstand zweier Uhrzeiten auf dem 24-Stunden-Kreis
local function kreisAbstand(a: number, b: number): number
	local d = math.abs(a - b) % 24
	return math.min(d, 24 - d)
end

-- Fester Pseudozufall 0..1 aus einer Position: gleiche Stelle, gleicher Wert (auf jedem Server gleich)
local function streuwert(pos: Vector3, salz: number): number
	local x = math.sin(pos.X * 12.9898 + pos.Y * 78.233 + pos.Z * 37.719 + salz * 4.1414) * 43758.5453
	return x - math.floor(x)
end

-- Material bei Tag. Wird beim ersten Mal im Attribut "TagMaterial" gemerkt, damit es auch nach
-- einem erneuten Markieren (womöglich nachts, wenn das Teil gerade Neon ist) stimmt.
local function tagMaterialVon(teil: BasePart, ersatz: Enum.Material): Enum.Material
	local gespeichert = teil:GetAttribute("TagMaterial")
	if typeof(gespeichert) == "string" and materialNachName[gespeichert] then
		return materialNachName[gespeichert]
	end
	local material = teil.Material
	if material == Enum.Material.Neon then
		material = ersatz
	end
	teil:SetAttribute("TagMaterial", material.Name)
	return material
end

----------------------------------------------------------------------
-- Licht, Himmel, Effekte, Gelände
----------------------------------------------------------------------

-- Grundwerte = Mittagsstimmung. Stimmung.luau färbt sie auf jedem Bildschirm je nach Uhrzeit um.
local function stelleLichtEin()
	setze(Lighting, {
		Brightness = 2.7,
		Ambient = Color3.fromRGB(104, 106, 120),
		OutdoorAmbient = Color3.fromRGB(138, 146, 170),
		ColorShift_Top = Color3.fromRGB(16, 12, 4),
		ColorShift_Bottom = Color3.fromRGB(0, 0, 0),
		ExposureCompensation = 0,
		GeographicLatitude = 35,
		GlobalShadows = true,
	})
	-- Diese Werte stehen auch in default.project.json, dort setzt Rojo sie in Studio.
	-- Manche darf ein Skript nicht ändern (z. B. Technology), deshalb hier nur still versuchen.
	versucheLeise(Lighting, "Technology", Enum.Technology.Future)
	versucheLeise(Lighting, "EnvironmentDiffuseScale", 1)
	versucheLeise(Lighting, "EnvironmentSpecularScale", 1)
	versucheLeise(Lighting, "ShadowSoftness", 0.3)
end

local function baueHimmel()
	-- Standard-Himmel von Roblox, nur Sonne, Mond und Sterne werden angepasst
	setze(hole(Lighting, "Sky", NAMEN.Himmel), {
		CelestialBodiesShown = true,
		SunAngularSize = 18,
		MoonAngularSize = 14, -- ein schöner großer Mond
		StarCount = 3500,
	})

	-- Dunst: weiche, pastellige Ferne und ein heller Horizont
	setze(hole(Lighting, "Atmosphere", NAMEN.Atmosphaere), {
		Density = 0.27,
		Offset = 0.22,
		Color = Color3.fromRGB(200, 222, 255),
		Decay = Color3.fromRGB(140, 165, 220),
		Glare = 0.4,
		Haze = 1.3,
	})
end

local function baueWolken()
	setze(hole(Workspace.Terrain, "Clouds", NAMEN.Wolken), {
		Enabled = true,
		Cover = 0.5, -- lockere Schäfchenwolken mit viel blauem Himmel dazwischen
		Density = 0.4,
		Color = Color3.fromRGB(255, 255, 255),
	})
	-- Leichter Wind: Die Wolken ziehen langsam, das Gras wiegt sich
	versucheLeise(Workspace, "GlobalWind", Vector3.new(6, 0, 3))
end

local function baueEffekte()
	setze(hole(Lighting, "BloomEffect", NAMEN.Leuchten), {
		Enabled = true,
		Intensity = 0.4,
		Size = 24,
		Threshold = 1.9,
	})
	setze(hole(Lighting, "ColorCorrectionEffect", NAMEN.Farbe), {
		Enabled = true,
		Brightness = 0.02,
		Contrast = 0.08,
		Saturation = 0.1,
		TintColor = Color3.fromRGB(255, 253, 248),
	})
	setze(hole(Lighting, "SunRaysEffect", NAMEN.Sonnenstrahlen), {
		Enabled = true,
		Intensity = 0.06,
		Spread = 0.6,
	})
	-- Tiefenschärfe nur als Hauch: Weit Entferntes wird minimal weich, alles in der Nähe bleibt scharf
	setze(hole(Lighting, "DepthOfFieldEffect", NAMEN.Tiefe), {
		Enabled = true,
		FarIntensity = 0.06,
		FocusDistance = 40,
		InFocusRadius = 50,
		NearIntensity = 0,
	})
end

local function faerbeGelaende()
	local terrain = Workspace.Terrain
	for _, eintrag in GELAENDE_FARBEN do
		local material = materialNachName[eintrag.material]
		if material then
			local ok, fehler = pcall(function()
				terrain:SetMaterialColor(material, eintrag.farbe)
			end)
			if ok then
				-- Für die Clients merken: Stimmung.luau setzt die Farben zur Sicherheit auch selbst
				terrain:SetAttribute("Farbe_" .. eintrag.material, eintrag.farbe)
			else
				melde("Geländefarbe " .. eintrag.material .. ": " .. tostring(fehler))
			end
		end
	end

	setze(terrain, WASSER)
	versucheLeise(terrain, "Decoration", true) -- wehende Grashalme auf der Wiese
end

----------------------------------------------------------------------
-- Laternen und Fenster
----------------------------------------------------------------------

local function setzeLampe(info: Lampe, an: boolean)
	if info.zustand == an then
		return
	end
	info.zustand = an
	local instanz = info.instanz
	local material = info.tagMaterial
	if material and instanz:IsA("BasePart") then
		instanz.Material = if an then Enum.Material.Neon else material
	end
	for _, d in instanz:GetDescendants() do
		if d:IsA("Light") then
			d.Enabled = an
		end
	end
end

local function setzeFenster(info: Fenster, zustand: string)
	if info.zustand == zustand then
		return
	end
	info.zustand = zustand
	local teil = info.teil
	if zustand == "licht" then
		teil.Material = Enum.Material.Neon
		teil.Color = info.lichtFarbe
		teil.Transparency = math.min(info.tagTransparenz, LICHT_TRANSPARENZ)
	elseif zustand == "dunkel" then
		teil.Material = info.tagMaterial
		teil.Color = info.nachtFarbe
		teil.Transparency = info.tagTransparenz
	else
		teil.Material = info.tagMaterial
		teil.Color = info.tagFarbe
		teil.Transparency = info.tagTransparenz
	end
end

local function fensterZiel(info: Fenster, uhr: number, dunkel: boolean): string
	if info.machtLicht and zwischen(uhr, info.an, info.aus) then
		return "licht"
	elseif dunkel then
		return "dunkel"
	end
	return "tag"
end

local function lampeDazu(instanz: Instance)
	if lampen[instanz] then
		return
	end
	local pos = Vector3.zero
	local material: Enum.Material? = nil
	if instanz:IsA("BasePart") then
		pos = instanz.Position
		material = tagMaterialVon(instanz, Enum.Material.SmoothPlastic)
	elseif instanz:IsA("Model") then
		pos = instanz:GetPivot().Position
	end

	local info: Lampe = {
		instanz = instanz,
		tagMaterial = material,
		an = LAMPE_AN + streuwert(pos, 1) * LAMPE_VERSATZ,
		aus = LAMPE_AUS + streuwert(pos, 2) * LAMPE_VERSATZ,
		zustand = nil,
	}
	lampen[instanz] = info
	setzeLampe(info, zwischen(aktuelleUhr, info.an, info.aus))
end

local function fensterDazu(instanz: Instance)
	if fenster[instanz] or not instanz:IsA("BasePart") then
		return
	end
	local teil = instanz :: BasePart

	-- Tagesaussehen merken (bleibt am Teil, falls es später noch einmal markiert wird)
	local tagFarbe = teil:GetAttribute("TagFarbe")
	if typeof(tagFarbe) ~= "Color3" then
		tagFarbe = teil.Color
		teil:SetAttribute("TagFarbe", tagFarbe)
	end
	local tagTransparenz = teil:GetAttribute("TagTransparenz")
	if typeof(tagTransparenz) ~= "number" then
		tagTransparenz = teil.Transparency
		teil:SetAttribute("TagTransparenz", tagTransparenz)
	end

	-- Fester "Bewohner-Rhythmus" je Fenster, abhängig von seiner Position
	local pos = teil.Position
	local wurf = streuwert(pos, 3)
	local machtLicht = true
	local an = 17.7 + streuwert(pos, 4) * 1.3 -- abends zwischen 17:42 und 19:00 Uhr
	local aus = 5.8 + streuwert(pos, 5) * 0.7 -- morgens zwischen 5:48 und 6:30 Uhr
	if wurf < 0.42 then
		-- Licht brennt die ganze Nacht
	elseif wurf < 0.62 then
		aus = (22 + streuwert(pos, 5) * 3) % 24 -- geht zwischen 22 und 1 Uhr schlafen
	elseif wurf < 0.7 then
		an = 4.6 + streuwert(pos, 4) * 1.0 -- Frühaufsteher: Licht zwischen 4:36 und 5:36 Uhr an
		aus = 6.2 + streuwert(pos, 5) * 0.4
	else
		machtLicht = false -- hier wohnt gerade niemand, das Fenster bleibt dunkel
	end
	if (tagTransparenz :: number) >= 0.95 then
		machtLicht = false -- unsichtbare Teile sollen nachts nicht plötzlich auftauchen
	end

	local farbe = tagFarbe :: Color3
	local info: Fenster = {
		teil = teil,
		tagFarbe = farbe,
		nachtFarbe = farbe:Lerp(NACHT_GLAS, 0.5),
		lichtFarbe = FENSTER_LICHT:Lerp(FENSTER_LICHT_WAERMER, streuwert(pos, 6) * 0.6),
		tagMaterial = tagMaterialVon(teil, Enum.Material.Glass),
		tagTransparenz = tagTransparenz :: number,
		machtLicht = machtLicht,
		an = an,
		aus = aus,
		zustand = nil,
	}
	fenster[instanz] = info
	setzeFenster(info, fensterZiel(info, aktuelleUhr, zwischen(aktuelleUhr, FENSTER_DUNKEL_AB, FENSTER_DUNKEL_BIS)))
end

local function sicherDazu(fn: (Instance) -> (), instanz: Instance)
	local ok, fehler = pcall(fn, instanz)
	if not ok then
		melde(instanz:GetFullName() .. ": " .. tostring(fehler))
	end
end

-- Schaltet nur, was gerade wirklich umschalten muss
local function pruefeLichter(uhr: number)
	local nacht = zwischen(uhr, NACHT_AB, NACHT_BIS)
	if nacht ~= nachtJetzt then
		nachtJetzt = nacht
		Lighting:SetAttribute("Nacht", nacht)
	end

	for _, info in lampen do
		local soll = zwischen(uhr, info.an, info.aus)
		if soll ~= info.zustand then
			local ok, fehler = pcall(setzeLampe, info, soll)
			if not ok then
				melde("Lampe: " .. tostring(fehler))
			end
		end
	end

	local dunkel = zwischen(uhr, FENSTER_DUNKEL_AB, FENSTER_DUNKEL_BIS)
	for _, info in fenster do
		local soll = fensterZiel(info, uhr, dunkel)
		if soll ~= info.zustand then
			local ok, fehler = pcall(setzeFenster, info, soll)
			if not ok then
				melde("Fenster: " .. tostring(fehler))
			end
		end
	end
end

local function beobachteNachtlichter()
	for _, instanz in CollectionService:GetTagged(TAG_LAMPE) do
		sicherDazu(lampeDazu, instanz)
	end
	for _, instanz in CollectionService:GetTagged(TAG_FENSTER) do
		sicherDazu(fensterDazu, instanz)
	end

	-- Später markierte Teile: erst kurz warten, bis sie fertig gebaut sind (Licht darin usw.)
	CollectionService:GetInstanceAddedSignal(TAG_LAMPE):Connect(function(instanz)
		task.defer(function()
			if instanz.Parent and CollectionService:HasTag(instanz, TAG_LAMPE) then
				sicherDazu(lampeDazu, instanz)
			end
		end)
	end)
	CollectionService:GetInstanceAddedSignal(TAG_FENSTER):Connect(function(instanz)
		task.defer(function()
			if instanz.Parent and CollectionService:HasTag(instanz, TAG_FENSTER) then
				sicherDazu(fensterDazu, instanz)
			end
		end)
	end)

	-- Nicht mehr markiert oder entfernt: vergessen und das Tagesaussehen zurückgeben
	CollectionService:GetInstanceRemovedSignal(TAG_LAMPE):Connect(function(instanz)
		local info = lampen[instanz]
		lampen[instanz] = nil
		local material = info and info.tagMaterial
		if material and instanz.Parent and instanz:IsA("BasePart") then
			pcall(function()
				instanz.Material = material
			end)
		end
	end)
	CollectionService:GetInstanceRemovedSignal(TAG_FENSTER):Connect(function(instanz)
		local info = fenster[instanz]
		fenster[instanz] = nil
		if info and instanz.Parent then
			pcall(setzeFenster, info, "tag")
		end
	end)
end

----------------------------------------------------------------------
-- Uhr
----------------------------------------------------------------------

local function stundenProSekunde(uhr: number): number
	if zwischen(uhr, SCHNELL_AB, SCHNELL_BIS) then
		return NACHT_TEMPO / sekundenProStunde
	end
	return 1 / sekundenProStunde
end

local function uhrSchritt()
	local jetzt = os.clock()
	local dt = math.clamp(jetzt - letzterSchritt, 0, 2)
	letzterSchritt = jetzt

	-- Wurde die Uhr von außen verstellt (z. B. in Studio)? Dann von dort weiterzählen.
	local gelesen = Lighting.ClockTime
	if kreisAbstand(gelesen, geschrieben) > 0.02 then
		aktuelleUhr = gelesen
	end

	aktuelleUhr = (aktuelleUhr + dt * stundenProSekunde(aktuelleUhr)) % 24
	Lighting.ClockTime = aktuelleUhr
	geschrieben = Lighting.ClockTime
	pruefeLichter(aktuelleUhr)
end

local function uhrLaeuft()
	letzterSchritt = os.clock()
	while true do
		task.wait(TAKT)
		local ok, fehler = pcall(uhrSchritt)
		if not ok then
			melde("Uhr: " .. tostring(fehler))
		end
	end
end

----------------------------------------------------------------------
-- Öffentlich
----------------------------------------------------------------------

function Atmosphaere.init()
	if gestartet then
		return
	end
	gestartet = true

	versuche("Licht", stelleLichtEin)
	versuche("Himmel", baueHimmel)
	versuche("Wolken", baueWolken)
	versuche("Bildeffekte", baueEffekte)
	versuche("Gelände", faerbeGelaende)

	-- Tageslänge: Die schnellen Nachtstunden zählen nur halb, damit ein ganzer Tag
	-- trotzdem genau Config.TagLaenge Sekunden dauert.
	local tagLaenge = Config.TagLaenge
	if typeof(tagLaenge) ~= "number" or tagLaenge <= 0 then
		tagLaenge = 20 * 60
	end
	local schnelleStunden = (SCHNELL_BIS - SCHNELL_AB) % 24
	sekundenProStunde = tagLaenge / ((24 - schnelleStunden) + schnelleStunden / NACHT_TEMPO)

	aktuelleUhr = START_UHRZEIT
	versuche("Uhrzeit", function()
		Lighting.ClockTime = aktuelleUhr
		geschrieben = Lighting.ClockTime
	end)

	versuche("Nachtlichter", function()
		beobachteNachtlichter()
		pruefeLichter(aktuelleUhr)
	end)

	task.spawn(uhrLaeuft)
end

-- Ist es gerade Nacht (vor etwa 6:18 Uhr oder ab 18 Uhr)? Steht auch als Attribut "Nacht" an Lighting.
function Atmosphaere.istNacht(): boolean
	return nachtJetzt == true
end

-- Aktuelle Uhrzeit in Stunden (0 bis 24)
function Atmosphaere.uhrzeit(): number
	return aktuelleUhr
end

return Atmosphaere
