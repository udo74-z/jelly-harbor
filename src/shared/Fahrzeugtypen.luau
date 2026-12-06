-- Fahrzeugtypen: alle fahrbaren Fahrzeuge mit ihren Fahrwerten (Server und Client lesen dieselbe Tabelle).
--
-- Ein Eintrag in TYPEN:
--   name           Anzeigename ("Tröpfchen")
--   modell         Name eines Modells aus Shared/Automodelle.luau  ODER
--   bauer          eigene Funktion (cf: CFrame, farbe: Color3?) -> Model. Das Model braucht ein PrimaryPart
--                  "Fahrgestell" mit einem Attachment "Fahrersitz" (dazu optional "Beifahrer1", "Beifahrer2" ...).
--                  Schweißen, Sitze, Prompts und Fahr-Kräfte macht Server/Fahrzeuge.luau (erzeugen).
--   tempo          Höchsttempo vorwärts (Studs/s; ein Glibb läuft 16)
--   rueckwaerts    Höchsttempo rückwärts (Studs/s)
--   beschleunigung Studs/s pro Sekunde beim Gasgeben (Bremsen ist 3-mal so stark)
--   lenkung        Grad pro Sekunde beim vollen Einschlag (bei Schrittgeschwindigkeit weniger)
--   schwebe        Fahrhöhe: so hoch über dem Boden schwebt die Bodenmitte (Unterkante der Räder). Klein lassen.
--   kante          so hohe Stufen (Bordstein, Treppenstufe) nimmt das Fahrzeug von selbst (Studs)
--   preis          Perlen im Autohaus (nil = gibt es nicht zu kaufen, z. B. Job-Fahrzeuge)
--   beschreibung   ein Satz für die Infokarte im Autohaus
--   farben         Lackfarben zur Auswahl (Liste von Color3); fehlt sie: LACKE
--
-- Werte für die Anzeige (Balken auf der Infokarte) rechnet Fahrzeugtypen.balken aus.

local Fahrzeugtypen = {}

-- Lackfarben im Autohaus (Pastell, dazu ein paar kräftigere Töne). Reihenfolge nicht ändern:
-- gespeichert wird nur die Nummer (Fortschritt "Lack_<id>").
Fahrzeugtypen.LACKE = {
	{ name = "Erdbeere", farbe = Color3.fromRGB(255, 150, 170) },
	{ name = "Minze", farbe = Color3.fromRGB(130, 214, 190) },
	{ name = "Himmel", farbe = Color3.fromRGB(130, 186, 244) },
	{ name = "Vanille", farbe = Color3.fromRGB(255, 220, 120) },
	{ name = "Flieder", farbe = Color3.fromRGB(186, 162, 238) },
	{ name = "Pfirsich", farbe = Color3.fromRGB(255, 178, 130) },
	{ name = "Pistazie", farbe = Color3.fromRGB(170, 218, 128) },
	{ name = "Koralle", farbe = Color3.fromRGB(250, 112, 112) },
	{ name = "Glibbblau", farbe = Color3.fromRGB(70, 140, 250) },
	{ name = "Lakritz", farbe = Color3.fromRGB(70, 66, 90) },
	{ name = "Wolke", farbe = Color3.fromRGB(244, 244, 250) },
	{ name = "Kaugummi", farbe = Color3.fromRGB(255, 110, 200) },
}

Fahrzeugtypen.TYPEN = {
	Troepfchen = {
		name = "Tröpfchen",
		modell = "Troepfchen",
		-- Carsten 2026-12-06: billig (100 statt 300 Perlen), dafür langsamer (34 statt 42), damit jeder schnell
		-- ein erstes Auto hat. Immer noch gut doppelt so schnell wie zu Fuß (16).
		tempo = 34,
		rueckwaerts = 14,
		beschleunigung = 20,
		lenkung = 120,
		schwebe = 0.05,
		kante = 0.9,
		preis = 100,
		standardLack = 3,
		beschreibung = "Klein, rund und gemütlich. Das perfekte erste Auto für jeden Glibb.",
	},
	PicknickKombi = {
		name = "Picknick-Kombi",
		modell = "PicknickKombi",
		tempo = 46,
		rueckwaerts = 16,
		beschleunigung = 20,
		lenkung = 100,
		schwebe = 0.05,
		kante = 0.9,
		preis = 900,
		standardLack = 2,
		beschreibung = "Mit Rückbank für einen Freund und dem Picknickkorb auf dem Dachgepäckträger.",
	},
	HafenPickup = {
		name = "Hafen-Pickup",
		modell = "HafenPickup",
		tempo = 50,
		rueckwaerts = 18,
		beschleunigung = 22,
		lenkung = 92,
		schwebe = 0.05,
		kante = 1.2,
		preis = 1800,
		standardLack = 6,
		beschreibung = "Robust und hochbeinig. Ein Freund fährt hinten auf der Ladefläche mit.",
	},
	Strandbuggy = {
		name = "Strandbuggy",
		modell = "Strandbuggy",
		tempo = 56,
		rueckwaerts = 20,
		beschleunigung = 30,
		lenkung = 125,
		schwebe = 0.05,
		kante = 1.5,
		preis = 3500,
		standardLack = 4,
		beschreibung = "Riesenreifen und Überrollbügel: Sand, Wiese und Hügel sind kein Problem.",
	},
	MuschelRoadster = {
		name = "Muschel-Roadster",
		modell = "MuschelRoadster",
		tempo = 64,
		rueckwaerts = 18,
		beschleunigung = 28,
		lenkung = 98,
		schwebe = 0.05,
		kante = 0.9,
		preis = 6000,
		standardLack = 11,
		beschreibung = "Langer Bug, Weißwandreifen, Chrom: der elegante Klassiker für die Hafenpromenade.",
	},
	Blitzpudding = {
		name = "Blitzpudding",
		modell = "Blitzpudding",
		tempo = 74,
		rueckwaerts = 20,
		beschleunigung = 36,
		lenkung = 105,
		schwebe = 0.05,
		kante = 0.8,
		preis = 10000,
		standardLack = 8,
		beschreibung = "Flach, laut und blitzschnell. Das schnellste Auto auf der Insel.",
	},
}

-- Job-Fahrzeug des Gelee-Lieferjobs (Server/LieferJob.luau): der rosa Gelee-Express-Lieferwagen aus
-- Shared/Fahrzeugmodelle.luau, mit offener Fahrerkabine (ein Glibb-Kopf passt unter kein Dach).
-- Kein Preis: Man kann ihn nicht kaufen, es gibt ihn nur während des Jobs.
Fahrzeugtypen.GELEE_EXPRESS_LACK = Color3.fromRGB(255, 150, 170)

local function geleeExpressBauen(cf: CFrame, farbe: Color3?): Model
	local shared = script.Parent
	local Fahrzeugmodelle = require(shared:WaitForChild("Fahrzeugmodelle") :: ModuleScript) :: any
	local model: Model = Fahrzeugmodelle.bauen("Lieferwagen", farbe or Fahrzeugtypen.GELEE_EXPRESS_LACK, cf, nil)
	local basis = model.PrimaryPart or model:FindFirstChild("Fahrgestell") :: BasePart
	-- Kabine öffnen: Dach, Scheiben und Säulen weg, dafür eine niedrige Windschutzscheibe
	for _, kind in model:GetChildren() do
		if kind:IsA("BasePart") and (kind.Name == "Dach" or kind.Name == "Scheiben" or kind.Name == "Saeule") then
			kind:Destroy()
		end
	end
	local function teil(name: string, groesse: Vector3, lage: CFrame, farbe: Color3, material: Enum.Material?)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Size = groesse
		p.CFrame = basis.CFrame * lage
		p.Color = farbe
		p.Material = material or Enum.Material.SmoothPlastic
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = model
		return p
	end
	local glas = teil(
		"Windschutz",
		Vector3.new(5.2, 1.1, 0.12),
		CFrame.new(0, 3.85, -4.75) * CFrame.Angles(math.rad(-18), 0, 0),
		Color3.fromRGB(172, 214, 240),
		Enum.Material.Glass
	)
	glas.Transparency = 0.35
	teil("Windschutzrahmen", Vector3.new(5.4, 0.18, 0.22), CFrame.new(0, 4.42, -4.6), Color3.fromRGB(255, 250, 240))
	-- Felgen drehen mit ihrem Rad (Server/Fahrzeuge.luau: Teile "RadVL_..." gehören zum Rad)
	for _, kind in model:GetChildren() do
		local ecke = string.match(kind.Name, "^Felge(%u%u)$")
		if ecke and kind:IsA("BasePart") then
			kind.Name = "Rad" .. ecke .. "_Felge"
		end
	end
	-- Der Laderaum bleibt fest (sichtbar, mit Kollision); "Karosserie" wird ein unsichtbarer Quader
	-- unter dem Sitz, der den ganzen Wagen abdeckt (wie bei den Autohaus-Autos)
	local laderaum = model:FindFirstChild("Karosserie")
	if laderaum then
		laderaum.Name = "Laderaum"
	end
	local koerper = teil("Karosserie", Vector3.new(6.0, 2.3, 12.4), CFrame.new(0, 2.15, 0), Color3.new(0, 0, 0))
	koerper.Transparency = 1
	koerper.CanCollide = true
	koerper.CanQuery = true
	koerper.CanTouch = true
	-- Sitz etwas höher: oben auf der Sitzbank statt in ihr
	local sitz = basis:FindFirstChild("Fahrersitz")
	if sitz and sitz:IsA("Attachment") then
		sitz.CFrame = CFrame.new(-1.3, 4.0, -3.0)
		-- Beifahrerplatz rechts daneben auf derselben Bank (Gruppen: Mitfahren und Kisten ausliefern helfen)
		if not basis:FindFirstChild("Beifahrer1") then
			local bei = Instance.new("Attachment")
			bei.Name = "Beifahrer1"
			bei.CFrame = CFrame.new(1.3, 4.0, -3.0)
			bei.Parent = basis
		end
	end
	return model
end

Fahrzeugtypen.TYPEN.GeleeExpress = {
	name = "Gelee-Express",
	bauer = geleeExpressBauen,
	tempo = 44,
	rueckwaerts = 16,
	beschleunigung = 20,
	lenkung = 92,
	schwebe = 0.05,
	kante = 1.0,
	preis = nil, -- Job-Fahrzeug, nicht im Autohaus
	beschreibung = "Der rosa Lieferwagen der Wabbel-Werke. Schnell und wackelig.",
}

-- Reihenfolge im Autohaus (günstigstes zuerst)
Fahrzeugtypen.AUTOHAUS = {
	"Troepfchen",
	"PicknickKombi",
	"HafenPickup",
	"Strandbuggy",
	"MuschelRoadster",
	"Blitzpudding",
}

-- Feste Fahrphysik (für alle Typen gleich)
Fahrzeugtypen.PHYSIK = {
	FederFrequenz = 7, -- wie straff die Federung ist (1/s); höher = härter
	FederDaempfung = 0.9, -- 1 = kein Nachschwingen
	StrahlUeber = 3, -- so weit über der Bodenmitte beginnt jeder Boden-Strahl
	Bodenfang = 3.5, -- so weit unter der Bodenmitte zählt Boden noch als "Räder am Boden"
	Aufrichten = 22, -- wie schnell sich das Fahrzeug nach dem Boden ausrichtet (Responsiveness)
	Bremsfaktor = 3, -- Bremsen = so viel mal Beschleunigung
	Rollen = 0.7, -- ohne Gas: Abbremsen = so viel mal Beschleunigung
	Wassertempo = 10, -- im Wasser schwimmen Autos nur so schnell (Studs/s)
	Steilhang = 0.62, -- Boden steiler als das (Normale.Y kleiner): bergauf kaum noch Schub
}

local LEER = {}

-- Typ mit dieser id (nil, wenn es ihn nicht gibt)
function Fahrzeugtypen.get(id: any): { [string]: any }?
	if type(id) ~= "string" then
		return nil
	end
	return Fahrzeugtypen.TYPEN[id]
end

-- Lackfarbe Nummer i (1..#LACKE); ungültig: nil
function Fahrzeugtypen.lack(i: any): Color3?
	if type(i) ~= "number" or i ~= i then
		return nil
	end
	local eintrag = Fahrzeugtypen.LACKE[math.floor(i)]
	return eintrag and eintrag.farbe or nil
end

-- Höchsttempo aller Fahrzeuge (Jobs.hoechstesTempo nimmt das mit dazu)
function Fahrzeugtypen.hoechstesTempo(): number
	local max = 0
	for _, t in Fahrzeugtypen.TYPEN do
		if type(t.tempo) == "number" and t.tempo > max then
			max = t.tempo
		end
	end
	return max
end

-- Balken für die Infokarte: Tempo, Beschleunigung, Lenkung je 0..1
function Fahrzeugtypen.balken(id: string): { tempo: number, beschleunigung: number, lenkung: number }
	local t = Fahrzeugtypen.TYPEN[id] or LEER
	local function anteil(wert: any, von: number, bis: number): number
		if type(wert) ~= "number" then
			return 0
		end
		return math.clamp((wert - von) / (bis - von), 0.08, 1)
	end
	return {
		tempo = anteil(t.tempo, 30, 76),
		beschleunigung = anteil(t.beschleunigung, 14, 38),
		lenkung = anteil(t.lenkung, 70, 130),
	}
end

-- Tempo in km/h für die Anzeige (gefühlt passend: 1 Stud/s ≈ 1,8 km/h)
function Fahrzeugtypen.kmh(studsProSekunde: number): number
	return math.floor(math.abs(studsProSekunde) * 1.8 + 0.5)
end

return Fahrzeugtypen
