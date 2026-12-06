-- Holzfäller-Axt aus Grundformen (Axt.luau)
--
-- Benutzt von HolzJob.luau (die getragene Axt), Zonen/Holzlager.luau (Deko-Äxte am Hackklotz und am
-- Axtbrett) und Holzfaeller.luau (Handgelenk-Drehung beim Hieb). Server und Client rechnen damit gleich.
--
-- Axt-Raum: Ursprung = Griffpunkt (dort hält der Fäustling), +Y = Stiel zum Kopf, +X = Schneide,
-- Z = Dicke. Nur Part (Block/Ball) und WedgePart, keine Asset-IDs.
--
-- Wer die Haltung ändern will (Axt kippt falsch, Schneide zeigt nach innen): nur die Zahlen in
-- GRIFF_RUHE, GRIFF_HIEB und RUECKEN ändern, der Rest passt sich an.

local Axt = {}

local FARBE = {
	Stiel = Color3.fromRGB(176, 124, 84),
	Griff = Color3.fromRGB(236, 112, 112), -- rosa-rotes Griffband: hier hält die Faust
	Kopf = Color3.fromRGB(178, 186, 202), -- hell-silbern, hebt sich vom blauen Glibb und vom Gras ab
	Schneide = Color3.fromRGB(246, 248, 252),
}

-- Keile (WedgePart: Boden bei -Y, hohe Fläche bei +Z, Schräge nach vorn oben).
-- Oberer Bart: rechts = -Z, oben = +Y; unterer Bart: rechts = +Z, oben = -Y.
-- Dann liegt die hohe Keilfläche an der Schneide und die Axt wird zur Schneide hin breiter.
local BART_OBEN = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, -1), Vector3.new(0, 1, 0))
local BART_UNTEN = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, 1), Vector3.new(0, -1, 0))

type TeilPlan = {
	name: string,
	klasse: string, -- "Part" oder "WedgePart"
	form: Enum.PartType?, -- nur bei "Part"
	mitte: Vector3, -- im Axt-Raum bei Maßstab 1
	drehung: CFrame,
	groesse: Vector3,
	farbe: Color3,
	material: Enum.Material,
}

local function plan(
	name: string,
	form: Enum.PartType?,
	mitte: Vector3,
	groesse: Vector3,
	farbe: Color3,
	material: Enum.Material,
	drehung: CFrame?
): TeilPlan
	return {
		name = name,
		klasse = if form then "Part" else "WedgePart",
		form = form,
		mitte = mitte,
		drehung = drehung or CFrame.identity,
		groesse = groesse,
		farbe = farbe,
		material = material,
	}
end

local BLOCK, BALL = Enum.PartType.Block, Enum.PartType.Ball
local HOLZ, PLASTIK, METALL = Enum.Material.Wood, Enum.Material.SmoothPlastic, Enum.Material.Metal

-- Die 9 Teile. Der Stiel steht zuerst: an ihm hängen später alle anderen (Weld "AxtTeil").
-- Gesamt 3,96 Studs lang, Kopf 1,82 breit und 1,70 hoch.
local TEILE: { TeilPlan } = {
	plan("Stiel", BLOCK, Vector3.new(0, 1, 0), Vector3.new(0.3, 3.5, 0.3), FARBE.Stiel, HOLZ),
	plan("Griffband", BLOCK, Vector3.new(0, -0.15, 0), Vector3.new(0.36, 1, 0.36), FARBE.Griff, PLASTIK),
	plan("Knauf", BALL, Vector3.new(0, -0.8, 0), Vector3.new(0.46, 0.46, 0.46), FARBE.Griff, PLASTIK),
	plan("Auge", BLOCK, Vector3.new(0.05, 2.25, 0), Vector3.new(0.62, 0.8, 0.46), FARBE.Kopf, METALL),
	plan("Nacken", BLOCK, Vector3.new(-0.4, 2.25, 0), Vector3.new(0.3, 0.6, 0.42), FARBE.Kopf, METALL),
	plan("Blatt", BLOCK, Vector3.new(0.735, 2.25, 0), Vector3.new(0.75, 0.8, 0.36), FARBE.Kopf, METALL),
	plan("BartOben", nil, Vector3.new(0.735, 2.85, 0), Vector3.new(0.36, 0.4, 0.75), FARBE.Kopf, METALL, BART_OBEN),
	plan("BartUnten", nil, Vector3.new(0.735, 1.6, 0), Vector3.new(0.36, 0.5, 0.75), FARBE.Kopf, METALL, BART_UNTEN),
	plan("Schneide", BLOCK, Vector3.new(1.19, 2.2, 0), Vector3.new(0.16, 1.7, 0.3), FARBE.Schneide, PLASTIK),
}

Axt.TEILE_ZAHL = #TEILE -- 9
-- Stiel-Mitte im Axt-Raum. Am Weld: C1 = STIEL_MITTE:Inverse(), dann ist C0 die Lage des Griffpunkts.
Axt.STIEL_MITTE = CFrame.new(0, 1, 0)
-- Mitte der Schneide im Axt-Raum (zum Ausrichten der Deko-Axt im Hackklotz)
Axt.SCHNEIDE_MITTE = Vector3.new(1.19, 2.2, 0)

-- Lage aus Griffpunkt, Schneiden-Richtung und Stiel-Richtung (die Schneide wird senkrecht zum Stiel gemacht)
function Axt.lage(griff: Vector3, schneide: Vector3, stiel: Vector3): CFrame
	local y = stiel.Unit
	local x = (schneide - y * schneide:Dot(y)).Unit
	return CFrame.fromMatrix(griff, x, y)
end

local function grad(w: number): number
	return math.rad(w)
end

-- Halte-Lagen. GRIFF_* gelten am rechten Fäustling mit der Ausrichtung der Hand (in Ruhe = Wurzel):
-- HolzJob setzt Weld.C0 = CFrame.new(BasisC0.Position) * GRIFF_*. RUECKEN gilt relativ zu UpperTorso.
-- GRIFF_RUHE: Stiel steil hoch (12° nach außen, 7° nach vorn), Schneide nach außen, 25° nach vorn gedreht.
-- So steht der Kopf neben dem Kopf des Glibbs und ist von der Kamera hinter der Figur gut zu sehen.
Axt.GRIFF_RUHE = Axt.lage(
	Vector3.zero,
	Vector3.new(math.cos(grad(25)), 0, -math.sin(grad(25))),
	Vector3.new(math.sin(grad(12)), math.cos(grad(12)), -0.12)
)
-- ARM_NEIGUNG: so weit ist der Arm beim Treffer nach vorn gehoben (Drehung um die Schulter-X-Achse, 0 = hängt).
-- Der Schlag läuft waagrecht (Holzfaeller.luau dreht den Arm dabei um die senkrechte Schulter-Achse).
Axt.ARM_NEIGUNG = grad(50)
-- GRIFF_HIEB: Lage in der Faust beim Treffer. In der Welt (Arm um ARM_NEIGUNG gehoben, gerade nach vorn) zeigt
-- der Stiel fast waagrecht nach vorn und etwas nach innen, die Schneide nach links in Schlagrichtung.
-- So schlägt die Schneide waagrecht in den Stamm vor dem Glibb, etwa 2 Studs über dem Boden.
do
	local stielWelt = Vector3.new(-0.15, -0.25, -0.96)
	local schneideWelt = Vector3.new(-1, 0, 0)
	local arm = CFrame.Angles(Axt.ARM_NEIGUNG, 0, 0) -- Drehung der Hand gegenüber der Ruhe
	Axt.GRIFF_HIEB = Axt.lage(Vector3.zero, arm:VectorToObjectSpace(schneideWelt), arm:VectorToObjectSpace(stielWelt))
end
-- RUECKEN: schräg über den Rücken, 1,75 hinter dem Torso (außen auf der Hülle), Kopf unten rechts
Axt.RUECKEN = Axt.lage(Vector3.new(-0.45, 0.75, 1.75), Vector3.new(0.86, 0.5, 0), Vector3.new(0.5, -0.86, 0))

-- C0 einer Hand-Lage zwischen Ruhe (a = 0) und Hieb (a = 1); ruheC0 = was der Server setzt.
-- Beide GRIFF-Lagen haben den Griffpunkt im Ursprung: nur die Drehung ändert sich, der Griff bleibt in der Faust.
function Axt.zwischenC0(ruheC0: CFrame, a: number): CFrame
	return ruheC0 * Axt.GRIFF_RUHE:Inverse() * Axt.GRIFF_RUHE:Lerp(Axt.GRIFF_HIEB, a)
end

-- Baut die Axt. massstab: Größe (1 = getragene Axt), verankert: true = Deko (verankert, ohne Welds),
-- sonst lose und masselos, alle Teile mit einem Weld "AxtTeil" am Stiel. lage: CFrame des Griffpunkts.
-- Kein Teil kollidiert, wird abgefragt oder berührt; keine Schatten (kleine Teile).
-- Warum Weld und kein WeldConstraint: Die Axt wird außerhalb der Welt gebaut. Ein WeldConstraint merkt sich
-- den Abstand erst, wenn die Axt in der Welt ist; setzt HolzJob vorher nur den Stiel an die Hand, bliebe der
-- Kopf am Ursprung hängen (die Axt war ein Stock). Ein Weld hat seinen Abstand fest im C0.
function Axt.baue(massstab: number?, verankert: boolean?, lage: CFrame?): Model
	local s = massstab or 1
	local fest = verankert == true
	local basis = lage or CFrame.identity
	local m = Instance.new("Model")
	m.Name = if fest then "DekoAxt" else "HolzAxt"
	local stiel: BasePart? = nil
	local stielLage = CFrame.identity -- Plan-Lage des Stiels (für den C0 der anderen Teile)
	for _, t in TEILE do
		-- feste Klassennamen aus der Liste oben ("Part" oder "WedgePart")
		local p = Instance.new(t.klasse) :: any
		if t.form then
			p.Shape = t.form
		end
		p.Name = t.name
		p.Size = t.groesse * s
		p.Color = t.farbe
		p.Material = t.material
		p.Reflectance = if t.material == METALL then 0.1 else 0
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Anchored = fest
		p.Massless = not fest
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		local teilLage = basis * CFrame.new(t.mitte * s) * t.drehung
		p.CFrame = teilLage
		p.Parent = m
		if not stiel then
			stiel = p -- das erste Teil der Liste
			stielLage = teilLage
		elseif not fest then
			-- Fester Abstand zum Stiel im C0 (C1 = Grundstellung). Nicht "GlibbWeld" nennen: Wackeln.luau
			-- verändert alle GlibbWelds. Der Weld hängt am Teil, nicht am Stiel (dort sucht man den AxtWeld).
			local w = Instance.new("Weld")
			w.Name = "AxtTeil"
			w.Part0 = stiel
			w.Part1 = p
			w.C0 = stielLage:Inverse() * teilLage
			w.C1 = CFrame.identity
			w.Parent = p
		end
	end
	return m
end

-- Färbt den Kopf einer Axt (Werkzeug-Stufe, Config.Werkzeuge.Axt): Kopf in der Farbe, die Schneide heller.
-- leuchtet = true: die Schneide leuchtet (beste Stufe).
local KOPF_TEILE = { "Auge", "Nacken", "Blatt", "BartOben", "BartUnten" }
function Axt.faerbe(m: Model, farbe: Color3, leuchtet: boolean?)
	for _, name in KOPF_TEILE do
		local p = m:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			p.Color = farbe
		end
	end
	local schneide = m:FindFirstChild("Schneide")
	if schneide and schneide:IsA("BasePart") then
		schneide.Color = farbe:Lerp(Color3.new(1, 1, 1), 0.6)
		schneide.Material = if leuchtet then Enum.Material.Neon else Enum.Material.SmoothPlastic
	end
end

return Axt
